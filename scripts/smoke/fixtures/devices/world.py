#!/usr/bin/env python3
"""The sandbox's radios on its private system bus.

Usage: world.py ADDRESS
       world.py ADDRESS VERB ARG...

ADDRESS is the sandbox system bus, where scripts/smoke/devices.sh has
started python-dbusmock's bluez5 and networkmanager templates. With no
verb this waits up to 10 s for both names, then plants one Bluetooth
adapter with one paired, connected device, and one Wi-Fi device that sees
one access point. It prints `world=planted`, or `world=failed
reason=<key>` with status 1.

The verbs a Bluetooth row drives the planted adapter with, each printing
one line and exiting 1 with `world=failed reason=<key>` on a D-Bus error:
  add-device MAC NAME [held]  a nearby, unpaired device; with `held` its
                              Pair answers at once and pairs nothing, so the
                              bluetoothctl stand-in's transcript pairs it
                              once the agent's prompt is answered
                              (stand-in.py). Prints its path.
                              A failed method setup removes the new device.
                              If removal fails, the error names the MAC and
                              path with reason=add-device-rollback-unproved.
  discovery confirm|hold|refuse
                              Confirm StartDiscovery, hold its confirmation
                              until confirm, or refuse SetDiscoveryFilter.
  search                      Active senders' transports, or idle.
  search-owner                The one active sender's bus name.
  owner NAME                  Whether that name still owns a connection.
  adapter remove|plant        Remove hci0 with its devices, or replant it.
  jbl | jbl-clear             Plant the advertisements and arm the classic
                              response to bredr, or remove all four.
  update PATH IFACE JSON      set the properties of JSON, an object of
                              booleans, strings and Class/Appearance integers, on PATH and emit their
                              change, as BlueZ does. Prints `updated`.
  props PATH IFACE            the properties as one JSON object.
  calls PATH METHOD           how many times METHOD was called on PATH.
  add-nearby COUNT            plant COUNT named radios at 02:56:00:00:00:XX.
                              Prints `nearby=COUNT`.
  churn-nearby COUNT SECONDS [remove-tail|settled-name]
                              change Alias, Name and RSSI every 50 ms for
                              SECONDS. Prints JSON with rounds and seconds.
                              `remove-tail` removes the last radio after 2 s.
                              `settled-name` holds radio 12 at
                              `Settled Nearby Radio 12` after 2 s while
                              the other radios keep changing their names.
  remove-nearby COUNT         remove those radios. Prints `removed=COUNT`.
  remove-device MAC           remove one device. Prints `removed`.

The templates lack members Quickshell 0.3.1 reads, which the line
QS_DBUS_PROPERTY_BINDING names in src/bluetooth/adapter.hpp,
src/bluetooth/device.hpp and src/network/nm/*.hpp. A required property
missing from a GetAll answer logs `missing from property set` and leaves
the value unset, and NetworkManager's GetAllDevices is the call that
lists devices. Each gap is filled through dbusmock's own
org.freedesktop.DBus.Mock interface, AddProperty and AddMethod, so no
second fake owns any object.

The template's own Adapter1.StartDiscovery and StopDiscovery read a
DiscoveryFilter property no adapter has until SetDiscoveryFilter, and
fail; its Device1.Connect and Disconnect read a Python flag that its own
ConnectDevice never sets, so the planted device could not disconnect.
Each is replaced the same way, reading and writing the D-Bus properties.
"""

import json

import sys
import time

import dbus

BLUEZ = "org.bluez"
NM = "org.freedesktop.NetworkManager"
MOCK = "org.freedesktop.DBus.Mock"
ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
SMOKE = "org.vgs.Smoke"
NM_DEVICE = "org.freedesktop.NetworkManager.Device"
NM_WIRELESS = "org.freedesktop.NetworkManager.Device.Wireless"
NM_ACCESS_POINT = "org.freedesktop.NetworkManager.AccessPoint"
NM_DISCONNECTED = 30
NM_INFRA = 2
AP_SEC_KEY_MGMT_PSK = 0x100
# A WPA2-Personal access point's RSN flags, as NetworkManager's
# NM80211ApSecurityFlags spell them: PSK key management with a CCMP
# cipher. Quickshell reads a network's security from its access point
# before its saved profile, and a key management with no cipher it
# supports reads as Unknown security.
AP_SEC_WPA2_PSK = 0x8 | 0x80 | AP_SEC_KEY_MGMT_PSK

# What the row reads back: scripts/smoke/rows/device-fakes.sh.
ADAPTER_ID = "hci0"
ADAPTER_NAME = "VGS Smoke"
DEVICE_ADDRESS = "00:1B:66:AA:BB:01"
DEVICE_NAME = "Smoke Headphones"
WIFI_INTERFACE = "wlan0"
WIFI_SSID = "VGS Smoke Wi-Fi"


def refuse(reason):
    print(f"world=failed reason={reason}")
    sys.exit(1)


def wait_for(bus, names):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if all(bus.name_has_owner(name) for name in names):
            return
        time.sleep(0.05)
    refuse("names-absent names=" + ",".join(n for n in names if not bus.name_has_owner(n)))


# The methods the template gets wrong, as dbusmock code strings run with
# `self` the object (mockobject.DBusMockObject.mock_method).
# BlueZ 5.88 src/adapter.c associates filters and discovery with the unique
# sender. Disconnect releases even a pending start. dbusmock AddMethod
# builds a dbus-python method with **kwargs. Its lookup returns that method
# for both implementations, so service.py _message_cb can pass the sender
# through mock_method's **_ to the code string.
WATCH_DISCOVERY = """
for member in ("SetDiscoveryFilter", "StartDiscovery", "StopDiscovery"):
    self.methods["org.bluez.Adapter1"][member][3]._dbus_sender_keyword = "sender"
self.vgs_filters = {}
self.vgs_active = set()
self.vgs_mode = "confirm"
self.vgs_jbl = False
def departed(name, old, new, adapter=self):
    if new or name not in adapter.vgs_filters:
        return
    del adapter.vgs_filters[name]
    if name in adapter.vgs_active:
        adapter.vgs_active.remove(name)
        if not adapter.vgs_active:
            adapter.UpdateProperties("org.bluez.Adapter1", {"Discovering": dbus.Boolean(False)})
self.bus_name.get_bus().add_signal_receiver(departed, signal_name="NameOwnerChanged",
    dbus_interface="org.freedesktop.DBus", bus_name="org.freedesktop.DBus")
"""
SET_FILTER = """
if self.vgs_mode == "refuse":
    raise dbus.exceptions.DBusException("Filter refused", name="org.bluez.Error.Failed")
self.vgs_filters[_["sender"]] = args[0].get("Transport", "auto")
"""
START_DISCOVERY = """
sender = _["sender"]
transport = self.vgs_filters.setdefault(sender, "auto")
self.vgs_active.add(sender)
if self.vgs_jbl and transport == "bredr":
    self.vgs_jbl = False
    path = objects["/"].AddDevice("hci0", "C4:A9:B8:CB:8E:85", "JBL Vibe Beam 2")
    device = objects[path]
    device.AddProperty("org.bluez.Device1", "Connectable", dbus.Boolean(True))
    device.UpdateProperties("org.bluez.Device1", {
        "Class": dbus.UInt32(0x00240404), "Icon": dbus.String("audio-headset"),
        "AdvertisingFlags": dbus.Array([], signature="y")})
if self.vgs_mode == "confirm":
    self.UpdateProperties("org.bluez.Adapter1", {"Discovering": dbus.Boolean(True)})
"""
STOP_DISCOVERY = """
self.vgs_active.discard(_["sender"])
if not self.vgs_active:
    self.UpdateProperties("org.bluez.Adapter1", {"Discovering": dbus.Boolean(False)})
"""
DISCOVERY_MODE = """
self.vgs_mode = str(args[0])
if self.vgs_mode == "confirm":
    self.UpdateProperties("org.bluez.Adapter1", {"Discovering": dbus.Boolean(bool(self.vgs_active))})
"""
CONNECT = (
    'if self.props["org.bluez.Device1"]["Connected"]:\n'
    '    raise dbus.exceptions.DBusException("Already Connected", name="org.bluez.Error.AlreadyConnected")\n'
    'self.UpdateProperties("org.bluez.Device1", {"Connected": dbus.Boolean(True)})'
)
DISCONNECT = (
    'if not self.props["org.bluez.Device1"]["Connected"]:\n'
    '    raise dbus.exceptions.DBusException("Not Connected", name="org.bluez.Error.NotConnected")\n'
    'self.UpdateProperties("org.bluez.Device1", {"Connected": dbus.Boolean(False)})'
)
HELD_PAIR = (
    'if self.props["org.bluez.Device1"]["Paired"]:\n'
    '    raise dbus.exceptions.DBusException("Device already paired", name="org.bluez.Error.AlreadyExists")'
)


def fill_device(bus, path, held):
    device = dbus.Interface(bus.get_object(BLUEZ, path), MOCK)
    device.AddProperty(DEVICE, "Connectable", dbus.Boolean(True))
    # The template's empty array has element signature ay instead of y.
    device.UpdateProperties(DEVICE, {"AdvertisingFlags": dbus.Array([], signature="y")})
    device.AddMethod(DEVICE, "Connect", "", "", CONNECT)
    device.AddMethod(DEVICE, "Disconnect", "", "", DISCONNECT)
    if held:
        device.AddMethod(DEVICE, "Pair", "", "", HELD_PAIR)
    return device


def add_device(bus, root, adapter_path, address, name, held):
    path = root.AddDevice(ADAPTER_ID, address, name)
    try:
        fill_device(bus, path, held)
    except dbus.DBusException as error:
        # AddDevice has published this path. RemoveDevice removes the object
        # and emits InterfacesRemoved before it returns (dbusmock bluez5).
        try:
            adapter = dbus.Interface(bus.get_object(BLUEZ, adapter_path), ADAPTER)
            adapter.RemoveDevice(dbus.ObjectPath(path))
        except dbus.DBusException as rollback_error:
            refuse(f"add-device-rollback-unproved mac={address} path={path} "
                   f"error={error.get_dbus_name()} rollback-error={rollback_error.get_dbus_name()}")
        raise
    return str(path)


def plant_bluez(bus):
    root = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.bluez.Mock")
    adapter_path = root.AddAdapter(ADAPTER_ID, ADAPTER_NAME)
    adapter = dbus.Interface(bus.get_object(BLUEZ, adapter_path), MOCK)
    adapter.AddProperty(ADAPTER, "PowerState", dbus.String("on"))
    adapter.AddMethod(ADAPTER, "SetDiscoveryFilter", "a{sv}", "", SET_FILTER)
    adapter.AddMethod(ADAPTER, "StartDiscovery", "", "", START_DISCOVERY)
    adapter.AddMethod(ADAPTER, "StopDiscovery", "", "", STOP_DISCOVERY)
    adapter.AddMethod(SMOKE, "WatchDiscovery", "", "", WATCH_DISCOVERY)
    adapter.AddMethod(SMOKE, "DiscoveryMode", "s", "", DISCOVERY_MODE)
    # mock_method executes with separate globals and locals. A generator
    # expression would look up self in globals once a sender is active.
    adapter.AddMethod(SMOKE, "Search", "", "s",
                      'ret = ",".join(sorted(map(self.vgs_filters.__getitem__, self.vgs_active))) or "idle"')
    adapter.AddMethod(SMOKE, "SearchOwner", "", "s", 'ret, = self.vgs_active')
    adapter.AddMethod(SMOKE, "ArmJbl", "b", "", "self.vgs_jbl = bool(args[0])")
    dbus.Interface(bus.get_object(BLUEZ, adapter_path), SMOKE).WatchDiscovery()
    device_path = root.AddDevice(ADAPTER_ID, DEVICE_ADDRESS, DEVICE_NAME)
    root.PairDevice(ADAPTER_ID, DEVICE_ADDRESS)
    root.ConnectDevice(ADAPTER_ID, DEVICE_ADDRESS)
    device = fill_device(bus, device_path, False)
    device.AddProperty(DEVICE, "Bonded", dbus.Boolean(True))
    device.UpdateProperties(DEVICE, {"Icon": dbus.String("audio-headphones")})


def plant_network(bus):
    root = dbus.Interface(bus.get_object(NM, "/org/freedesktop"), MOCK)
    manager = dbus.Interface(bus.get_object(NM, "/org/freedesktop/NetworkManager"), MOCK)
    manager.AddMethod(NM, "GetAllDevices", "", "ao", 'ret = [k for k in objects.keys() if "/Devices/" in k]')
    manager.AddProperty(NM, "ConnectivityCheckAvailable", dbus.Boolean(False))
    manager.AddProperty(NM, "ConnectivityCheckEnabled", dbus.Boolean(False))
    device_path = root.AddWiFiDevice(WIFI_INTERFACE, WIFI_INTERFACE, dbus.Int32(NM_DISCONNECTED))
    device = dbus.Interface(bus.get_object(NM, device_path), MOCK)
    device.AddProperty(NM_DEVICE, "HwAddress", dbus.String("11:22:33:44:55:66"))
    device.AddProperty(NM_DEVICE, "Autoconnect", dbus.Boolean(True))
    device.AddProperty(NM_DEVICE, "InterfaceFlags", dbus.UInt32(0))
    device.AddProperty(NM_WIRELESS, "LastScan", dbus.Int64(-1))
    device.AddProperty(NM_WIRELESS, "ActiveAccessPoint", dbus.ObjectPath("/"))
    # dbusmock writes one value to WpaFlags and RsnFlags, and its saved
    # connection template reads WpaFlags as the bare PSK key management.
    ap_path = root.AddAccessPoint(device_path, "ap0", WIFI_SSID, "00:11:22:33:44:01", dbus.UInt32(NM_INFRA),
                                  dbus.UInt32(2437), dbus.UInt32(54000), dbus.Byte(82), dbus.UInt32(AP_SEC_KEY_MGMT_PSK))
    ap = dbus.Interface(bus.get_object(NM, ap_path), MOCK)
    ap.UpdateProperties(NM_ACCESS_POINT, {"RsnFlags": dbus.UInt32(AP_SEC_WPA2_PSK)})


def wire(value, key):
    if isinstance(value, bool):
        return dbus.Boolean(value)
    if isinstance(value, str):
        return dbus.String(value)
    if isinstance(value, int) and key in ("Class", "Appearance"):
        return dbus.UInt16(value) if key == "Appearance" else dbus.UInt32(value)
    refuse("update-value type=" + type(value).__name__)


# VGS-2938, Dec 28. The reading names one Harman service but does not
# identify which LE address carries it. The assignment, random addresses,
# flags and non-connectability are fixture assumptions.
JBL_ADVERTISEMENTS = (
    ("7F:5D:ED:D6:2C:A0", "GFP", "fe2c"),
    ("C5:A9:B8:CB:8E:86", "LE", "fddf"),
    ("5A:FA:4C:F6:61:5E", "LE", None),
)


def jbl(bus, adapter_path, plant):
    adapter = bus.get_object(BLUEZ, adapter_path)
    dbus.Interface(adapter, SMOKE).ArmJbl(plant)
    if not plant:
        objects = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.freedesktop.DBus.ObjectManager").GetManagedObjects()
        for address in [row[0] for row in JBL_ADVERTISEMENTS] + ["C4:A9:B8:CB:8E:85"]:
            path = adapter_path + "/dev_" + address.replace(":", "_")
            if path in objects:
                dbus.Interface(adapter, ADAPTER).RemoveDevice(dbus.ObjectPath(path))
        return "cleared"
    root = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.bluez.Mock")
    for address, suffix, service in JBL_ADVERTISEMENTS:
        path = add_device(bus, root, adapter_path, address, "JBL Vibe Beam 2-" + suffix, True)
        device = dbus.Interface(bus.get_object(BLUEZ, path), MOCK)
        uuids = ["0000" + service + "-0000-1000-8000-00805f9b34fb"] if service else []
        device.UpdateProperties(DEVICE, {
            "AddressType": dbus.String("random"), "Class": dbus.UInt32(0),
            "UUIDs": dbus.Array(uuids, signature="s"), "Connectable": dbus.Boolean(False),
            "AdvertisingFlags": dbus.Array([2], signature="y"),
        })
    return "jbl"


def drive(bus, verb, args):
    adapter_path = "/org/bluez/" + ADAPTER_ID
    if verb in ("jbl", "jbl-clear") and not args:
        return jbl(bus, adapter_path, verb == "jbl")
    if verb == "search" and not args:
        return dbus.Interface(bus.get_object(BLUEZ, adapter_path), SMOKE).Search()
    if verb == "search-owner" and not args:
        return dbus.Interface(bus.get_object(BLUEZ, adapter_path), SMOKE).SearchOwner()
    if verb == "owner" and len(args) == 1:
        return "present" if bus.name_has_owner(args[0]) else "gone"
    if verb == "adapter" and args == ["remove"]:
        dbus.Interface(bus.get_object(BLUEZ, "/"), "org.bluez.Mock").RemoveAdapterWithDevices(ADAPTER_ID)
        return "removed"
    if verb == "adapter" and args == ["plant"]:
        plant_bluez(bus)
        return "planted"
    if verb in ("add-nearby", "remove-nearby", "churn-nearby"):
        count = int(args[0])
        root = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.bluez.Mock")
        addresses = [f"02:56:00:00:00:{i:02X}" for i in range(count)]
        if verb == "add-nearby":
            for i, address in enumerate(addresses):
                add_device(bus, root, adapter_path, address, f"Nearby Radio {i:02d}", True)
            return f"nearby={count}"
        adapter = dbus.Interface(bus.get_object(BLUEZ, adapter_path), ADAPTER)
        paths = [adapter_path + "/dev_" + address.replace(":", "_") for address in addresses]
        if verb == "remove-nearby":
            objects = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.freedesktop.DBus.ObjectManager").GetManagedObjects()
            removed = 0
            for path in paths:
                if path in objects:
                    adapter.RemoveDevice(dbus.ObjectPath(path))
                    removed += 1
            return f"removed={removed}"
        targets = [dbus.Interface(bus.get_object(BLUEZ, path), MOCK) for path in paths]
        duration = float(args[1])
        started = time.monotonic()
        rounds = 0
        removed = False
        while time.monotonic() - started < duration:
            if args[2:] == ["remove-tail"] and not removed and time.monotonic() - started >= 2:
                adapter.RemoveDevice(dbus.ObjectPath(paths[-1]))
                removed = True
            # Name ranks alternate, while the phase increases so captures
            # one second apart cannot accidentally show the same labels.
            for i, target in enumerate(targets):
                if removed and i == count - 1:
                    continue
                rank = i if rounds % 2 else count - i
                label = f"{rank:02d} Nearby Radio {i:02d} phase {rounds:04d}"
                if args[2:] == ["settled-name"] and i == 12 and time.monotonic() - started >= 2:
                    label = "Settled Nearby Radio 12"
                target.UpdateProperties(DEVICE, {"Alias": dbus.String(label), "Name": dbus.String(label), "RSSI": dbus.Int16(-40 - rounds % 40)})
            rounds += 1
            time.sleep(0.05)
        return json.dumps({"rounds": rounds, "seconds": time.monotonic() - started})
    if verb == "remove-device" and len(args) == 1:
        path = adapter_path + "/dev_" + args[0].replace(":", "_")
        dbus.Interface(bus.get_object(BLUEZ, adapter_path), ADAPTER).RemoveDevice(dbus.ObjectPath(path))
        return "removed"
    if verb == "add-device" and len(args) in (2, 3) and args[2:] in ([], ["held"]):
        root = dbus.Interface(bus.get_object(BLUEZ, "/"), "org.bluez.Mock")
        return add_device(bus, root, adapter_path, args[0], args[1], args[2:] == ["held"])
    if verb == "discovery" and args in (["confirm"], ["hold"], ["refuse"]):
        dbus.Interface(bus.get_object(BLUEZ, adapter_path), SMOKE).DiscoveryMode(args[0])
        return args[0]
    if verb == "update" and len(args) == 3:
        values = json.loads(args[2])
        dbus.Interface(bus.get_object(BLUEZ, args[0]), MOCK).UpdateProperties(args[1], {k: wire(v, k) for k, v in values.items()})
        return "updated"
    if verb == "props" and len(args) == 2:
        props = dbus.Interface(bus.get_object(BLUEZ, args[0]), dbus.PROPERTIES_IFACE).GetAll(args[1])
        return json.dumps({str(k): (bool(v) if isinstance(v, dbus.Boolean) else str(v) if isinstance(v, (dbus.String, dbus.ObjectPath)) else None)
                           for k, v in props.items() if isinstance(v, (dbus.Boolean, dbus.String, dbus.ObjectPath))}, sort_keys=True)
    if verb == "calls" and len(args) == 2:
        return str(len(dbus.Interface(bus.get_object(BLUEZ, args[0]), MOCK).GetMethodCalls(args[1])))
    refuse("usage verb=" + verb)


def main():
    if len(sys.argv) < 2:
        refuse("usage")
    try:
        bus = dbus.bus.BusConnection(sys.argv[1])
    except dbus.DBusException as error:
        refuse(f"bus-unreachable error={error.get_dbus_name()}")
    if sys.argv[2:] == ["check"]:
        try:
            for name in (BLUEZ, NM):
                if not bus.name_has_owner(name):
                    refuse("stand-in-missing name=" + name)
        except dbus.DBusException as error:
            refuse(f"bus-unreachable error={error.get_dbus_name()}")
        print("world=ready")
        return
    if len(sys.argv) > 2:
        try:
            print(drive(bus, sys.argv[2], sys.argv[3:]))
        except dbus.DBusException as error:
            refuse(f"mock-call error={error.get_dbus_name()} message={error.get_dbus_message()!r}")
        return
    wait_for(bus, (BLUEZ, NM))
    try:
        plant_bluez(bus)
        plant_network(bus)
    except dbus.DBusException as error:
        refuse(f"mock-call error={error.get_dbus_name()} message={error.get_dbus_message()!r}")
    print("world=planted")


if __name__ == "__main__":
    main()
