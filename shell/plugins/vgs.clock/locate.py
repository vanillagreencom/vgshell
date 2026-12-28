"""Clock's one-shot location lookup. Usage: python3 locate.py BIN_LIB VERSION.

Print a zone for Clock to check against the system list, or exit 1 with
map, scan, wifi, offline, unknown or ambiguous. Keep scan data and coordinates
in this process. The shell owns the process and the choice to start it.
"""
import ctypes
import http.client
import itertools
import json
import math
import os
import re
import signal
import struct
import sys
import time

NM = "org.freedesktop.NetworkManager"
PROPERTIES = "org.freedesktop.DBus.Properties"
AP = NM + ".AccessPoint"
MAX_AGE = 120  # Seconds since the last scan, including time spent asleep.
MAX_POINTS = 250  # BeaconDB's MAX_GEOLOCATE_AP in src/geolocate.rs.
MAX_REPLY = 4096


class Unavailable(Exception):
    pass


def properties(body):
    """Decode the AccessPoint GetAll a{sv} reply, including unused fields.

    Each dictionary entry aligns to eight bytes. Its value starts with a
    variant signature. See https://dbus.freedesktop.org/doc/dbus-specification.html
    and NetworkManager's gdbus-org.freedesktop.NetworkManager.AccessPoint.html.
    """
    size, = struct.unpack_from("<I", body)
    if size != len(body) - 8:
        raise ValueError("invalid properties length")
    offset = 8
    result = {}
    while offset < len(body):
        offset = (offset + 7) & ~7
        length, = struct.unpack_from("<I", body, offset)
        offset += 4
        key = body[offset:offset + length].decode("ascii")
        offset += length
        if body[offset] or key in result:
            raise ValueError("invalid property name")
        offset += 1
        length = body[offset]
        offset += 1
        kind = body[offset:offset + length]
        offset += length
        if body[offset]:
            raise ValueError("invalid variant signature")
        offset += 1
        if kind == b"y":
            value = body[offset]
            offset += 1
        else:
            offset = (offset + 3) & ~3
            if kind in (b"u", b"i"):
                value, = struct.unpack_from("<I" if kind == b"u" else "<i", body, offset)
                offset += 4
            elif kind in (b"s", b"ay"):
                length, = struct.unpack_from("<I", body, offset)
                offset += 4
                value = body[offset:offset + length]
                offset += length
                if kind == b"s":
                    if body[offset] or b"\0" in value:
                        raise ValueError("invalid property string")
                    offset += 1
                    value = value.decode("utf-8")
            else:
                raise ValueError("unsupported access point property")
        result[key] = (kind, value)
    if offset != len(body):
        raise ValueError("short property")
    return result


def access_points(wire):
    """Read cached visible APs only. GetDevices lists the adapters, and
    GetAccessPoints excludes hidden SSIDs. See NetworkManager's D-Bus API
    reference for Device, Device.Wireless and AccessPoint.
    """
    deadline = time.monotonic() + 3
    serial = itertools.count(2)
    with wire.connect("system", deadline) as sock:
        def call(path, interface, member, signature="", args=()):
            return wire.call(sock, next(serial), member, deadline, signature,
                             wire.pack_body(signature, args), NM, path, interface)

        # GetDevices and GetAccessPoints return ao, the same wire layout as as.
        devices = wire.parse_string_array(call("/org/freedesktop/NetworkManager", NM, "GetDevices"))
        points = []
        for device in devices:
            kind = call(device, PROPERTIES, "Get", "ss", (NM + ".Device", "DeviceType"))
            # Variant u, then NM_DEVICE_TYPE_WIFI (2).
            if len(kind) != 8 or kind[:3] != b"\x01u\0":
                raise ValueError("invalid device type")
            if wire.parse_uint(kind[4:]) != 2:
                continue
            paths = wire.parse_string_array(call(device, NM + ".Device.Wireless", "GetAccessPoints"))
            for path in paths:
                points.append(properties(call(path, PROPERTIES, "GetAll", "s", (AP,))))
        return points


def request_body(points, now):
    """Use LastSeen in CLOCK_BOOTTIME seconds, as defined by NetworkManager.

    A duplicate BSSID with a hidden or opted-out name rules out that address
    even if another adapter reports it under a different name.
    """
    eligible = set()
    excluded = set()
    for point in points:
        address = point.get("HwAddress")
        if not address or address[0] != b"s" or not re.fullmatch(
                r"[0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){5}", address[1]):
            continue
        mac = address[1].lower()
        if int(mac[:2], 16) & 3 or mac == "00:00:00:00:00:00":
            continue
        ssid = point.get("Ssid")
        if (not ssid or ssid[0] != b"ay" or not 1 <= len(ssid[1]) <= 32
                or not ssid[1].strip(b"\0") or ssid[1].lower().endswith(b"_nomap")):
            excluded.add(mac)
            continue
        seen = point.get("LastSeen")
        if seen and seen[0] == b"i" and seen[1] >= 0 and 0 <= now - seen[1] <= MAX_AGE:
            eligible.add(mac)
    addresses = sorted(eligible - excluded)[:MAX_POINTS]
    if len(addresses) < 2:
        raise Unavailable("wifi")
    return json.dumps({"wifiAccessPoints": [{"macAddress": mac} for mac in addresses],
                       "considerIp": False, "fallbacks": {"ipf": False}}).encode("ascii")


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError("duplicate JSON field")
    return fields


def position(data):
    """Only BeaconDB's Wi-Fi response has exactly location and accuracy.
    https://github.com/beacondb/beacondb/blob/main/src/geolocate.rs
    """
    try:
        result = json.loads(data.decode("utf-8"), object_pairs_hook=unique_fields)
        if type(result) is not dict or result.keys() != {"location", "accuracy"}:
            raise ValueError
        location = result["location"]
        if type(location) is not dict or location.keys() != {"lat", "lng"}:
            raise ValueError
        lat, lon, radius = location["lat"], location["lng"], result["accuracy"]
        if not all(type(value) in (int, float) for value in (lat, lon, radius)):
            raise ValueError
        if not (-90 <= lat <= 90 and -180 <= lon <= 180 and 0 < radius <= 1000):
            raise ValueError
        return lat, lon, radius
    except (ValueError, RecursionError):
        raise Unavailable("unknown") from None


def locate(body, version):
    # HTTPSConnection verifies the peer and never follows redirects.
    # https://beacondb.net/ documents this single fixed endpoint.
    connection = http.client.HTTPSConnection("api.beacondb.net", timeout=5)
    try:
        connection.request("POST", "/v1/geolocate", body, {
            "Content-Type": "application/json", "User-Agent": "VGS/" + version,
            "Cache-Control": "no-store",
        })
        with connection.getresponse() as response:
            if response.status != 200 or response.getheader("Content-Type", "").split(";")[0] != "application/json":
                raise Unavailable("unknown")
            data = response.read(MAX_REPLY + 1)
            if len(data) > MAX_REPLY or response.length:
                raise Unavailable("unknown")
            return position(data)
    except (OSError, http.client.HTTPException):
        raise Unavailable("offline") from None
    finally:
        connection.close()


def load_map():
    # KI18nLocaleData's exported KTimeZone::fromLocation(float, float).
    # https://github.com/KDE/ki18n/blob/master/src/localedata/ktimezone.h
    try:
        function = ctypes.CDLL("libKF6I18nLocaleData.so.6")._ZN9KTimeZone12fromLocationEff
    except (OSError, AttributeError):
        raise Unavailable("map") from None
    function.argtypes = [ctypes.c_float, ctypes.c_float]
    function.restype = ctypes.c_char_p
    return function


def zone_at(lookup, lat, lon, radius):
    """Sample the center and eight bearings at the reported accuracy.
    The map gives no boundary distance, so agreement is only an estimate.
    """
    center = lookup(lat, lon)
    if not center or not re.fullmatch(rb"[A-Za-z0-9_+./-]{1,255}", center):
        raise Unavailable("map")
    latitude, longitude = math.radians(lat), math.radians(lon)
    distance = radius / 6371000  # Mean Earth radius in meters.
    for index in range(8):
        bearing = index * math.pi / 4
        phi = math.asin(math.sin(latitude) * math.cos(distance)
                        + math.cos(latitude) * math.sin(distance) * math.cos(bearing))
        delta = math.atan2(math.sin(bearing) * math.sin(distance) * math.cos(latitude),
                           math.cos(distance) - math.sin(latitude) * math.sin(phi))
        meridian = (math.degrees(longitude + delta) + 180) % 360 - 180
        if lookup(math.degrees(phi), meridian) != center:
            raise Unavailable("ambiguous")
    return center.decode("ascii")


def main():
    if len(sys.argv) != 3:
        raise Unavailable("unknown")
    lib_dir, version = sys.argv[1:]
    # The smoke harness replaces this file before startup. Refuse a missed
    # substitution before loading the map or opening either connection.
    if "VGS_TEST_RUN" in os.environ or "VGSHELL_WORLD_ROOT" in os.environ:
        raise Unavailable("scan")
    if not os.path.isabs(lib_dir) or not re.fullmatch(r"[A-Za-z0-9._+-]{1,128}", version):
        raise Unavailable("unknown")
    # SIGALRM caps the whole lookup, including DNS and stalled TLS reads.
    # The caller owns the separate managed process deadline.
    stage = "map"

    def expired(_signal, _frame):
        raise Unavailable(stage)

    signal.signal(signal.SIGALRM, expired)
    signal.alarm(8)
    lookup = load_map()
    stage = "scan"
    sys.dont_write_bytecode = True
    sys.path.insert(0, lib_dir)
    try:
        import dbus_wire
        points = access_points(dbus_wire)
        body = request_body(points, int(time.clock_gettime(time.CLOCK_BOOTTIME)))
    except (ImportError, OSError, ValueError, IndexError, struct.error):
        raise Unavailable("scan") from None
    stage = "offline"
    position_fix = locate(body, version)
    stage = "map"
    return zone_at(lookup, *position_fix)


if __name__ == "__main__":
    try:
        print(main())
    except Unavailable as error:
        print(error)
        sys.exit(1)
