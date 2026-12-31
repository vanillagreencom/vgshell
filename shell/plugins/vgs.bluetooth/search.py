"""Service.qml's discovery lease. One bus sender owns both filters and the scan."""
import ctypes
import itertools
import json
import os
import re
import select
import signal
import subprocess
import sys
import time

sys.path.insert(0, sys.argv[1])
import dbus_wire as wire

ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
FIELDS = {"Address": "s", "AddressType": "s", "Class": "u", "UUIDs": "as",
          "AdvertisingFlags": "ay", "Connectable": "b"}
# Only HID and Fast Pair affect Nearby. Omit unrelated UUIDs so the
# 256-device snapshot fits the plugin's 64 KiB status even for a device
# with a long list of services.
SERVICES = {"00001812-0000-1000-8000-00805f9b34fb",
            "0000fe2c-0000-1000-8000-00805f9b34fb"}


def devices(adapter):
    # Single-threaded helper. Linux PR_SET_PDEATHSIG covers the child even
    # if the helper dies during a read. Recheck PPID for the fork race.
    parent = os.getpid()
    libc = ctypes.CDLL(None)

    def guard():
        if libc.prctl(1, signal.SIGKILL, 0, 0, 0) or os.getppid() != parent:
            os._exit(1)

    if select.select([sys.stdin], [], [], 0)[0]:
        sys.exit(0)
    raw = subprocess.check_output([
        "busctl", "--system", "--json=short", "--timeout=750ms", "call", "org.bluez", "/",
        "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"
    ], timeout=1, stderr=subprocess.DEVNULL, preexec_fn=guard)
    # systemd src/libsystemd/sd-bus/bus-dump-json.c wraps the return
    # arguments in an array, dictionaries in objects and variants in type/data.
    reply = json.loads(raw)
    if reply["type"] != "a{oa{sa{sv}}}":
        raise ValueError("invalid GetManagedObjects type")
    objects, = reply["data"]
    result = {}
    for path, interfaces in objects.items():
        if len(result) >= 256:
            break
        if not path.startswith(adapter + "/dev_") or DEVICE not in interfaces:
            continue
        values = interfaces[DEVICE]
        props = {key: values[key]["data"] for key, kind in FIELDS.items()
                 if key in values and values[key]["type"] == kind}
        address = props.pop("Address")
        if not re.fullmatch(r"(?:[0-9A-F]{2}:){5}[0-9A-F]{2}", address):
            raise ValueError("invalid Device1 address")
        if "AddressType" in props and props["AddressType"] not in ("random", "public"):
            raise ValueError("invalid Device1 address type")
        if "UUIDs" in props:
            props["UUIDs"] = sorted(SERVICES.intersection(u.lower() for u in props["UUIDs"]))
        if "AdvertisingFlags" in props:
            props["AdvertisingFlags"] = props["AdvertisingFlags"][:1]
        # Apple's vendor id. Only its AirPods need the model and the adapter's
        # address, and the status has no room for them on every device.
        model = values.get("Modalias", {"data": ""})["data"]
        if model.startswith("bluetooth:v004C"):
            props["Modalias"] = model
            props["Local"] = objects[adapter][ADAPTER]["Address"]["data"]
        result[address] = props
    return result


def search(adapter):
    serial = itertools.count(2)
    with wire.connect("system", time.monotonic() + 3) as sock:
        def call(member, signature="", body=b""):
            if select.select([sys.stdin], [], [], 0)[0]:
                sys.exit(0)
            return wire.call(sock, next(serial), member, time.monotonic() + 3,
                              signature, body, "org.bluez", adapter, ADAPTER)

        # Change the filter in place. BlueZ 5.88 src/adapter.c updates active
        # discovery on SetDiscoveryFilter and releases it on sender disconnect.
        def set_filter(transport):
            entry = wire.pack_string("Transport") + wire.pack_signature("s")
            entry += bytes(wire.align(len(entry), 4)) + wire.pack_string(transport)
            call("SetDiscoveryFilter", "a{sv}", wire.pack_body("u", [len(entry)]) + bytes(4) + entry)

        set_filter("bredr")
        call("StartDiscovery")
        previous = None
        failures = 0
        # Allow a full inquiry, including the 14 s observed in VGS-2938.
        end = time.monotonic() + 15
        transports = itertools.cycle(("le", "bredr"))
        while True:
            if time.monotonic() >= end:
                set_filter(next(transports))
                end = time.monotonic() + 15
            try:
                current = devices(adapter)
            except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError, AttributeError):
                # A missed read leaves Nearby intact. Three in a row end the search.
                failures += 1
                if failures == 3:
                    raise
            else:
                failures = 0
                if current != previous:
                    print(json.dumps(current, separators=(",", ":")), flush=True)
                    previous = current
            if select.select([sys.stdin], [], [], 1)[0]:
                return


if __name__ == "__main__":
    search("/org/bluez/" + sys.argv[2])
