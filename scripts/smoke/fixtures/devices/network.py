#!/usr/bin/env python3
"""Network row operations on S08's existing NetworkManager mock.

Usage: network.py SANDBOX_BUS prepare|fail|drop-active|replace|restore|wired|unmanage|unwired|wifi-up|wifi-down|wired-up|wired-down|calls

hotspot-prepare adds an AP device beside the connected station and extends
the mock Settings API with native persistent profile calls. hotspot-reading
reports only profile count, validity, live state and activation count.
hotspot-drop models a NetworkManager stop outside VGS. hotspot-clean
removes the hotspot fixture and restores the station's disconnected state.

prepare makes the existing Wi-Fi saved and makes saved-profile activation
stay Connecting until fail emits NetworkManager's NoSecrets failure. An
updated PSK activates normally. No secret is printed or supplied in argv.
The mock's own D-Bus argument log is disabled before it receives a PSK;
method counts remain available through GetMethodCalls. replace adds wlan1
and removes wlan0 from the manager's list while keeping the old fake object
alive so the row can read that its scanner was released. restore returns
wlan0 and removes wlan1. wired adds two Ethernet devices, enp10s0 activated
with its cable in and enp11s0 with no cable; unmanage marks both as
devices NetworkManager does not manage; unwired removes both. wifi-up
and wifi-down set wlan0's State property to activated or disconnected,
the world's own, as NetworkManager's PropertiesChanged carries a joined
or a left network, and wired-up and wired-down set enp10s0's State the
same way, a cable that connects again; vpn.sh reads its Connect
automatically through them.
No operation contacts the host's bus or devices.
"""
import json
import pathlib
import sys

import dbus

NM = "org.freedesktop.NetworkManager"
MOCK = "org.freedesktop.DBus.Mock"
DEV = NM + ".Device"
WIFI = DEV + ".Wireless"
ACTIVE = NM + ".Connection.Active"
SETTINGS = NM + ".Settings"
CONNECTION = SETTINGS + ".Connection"
ROOT = "/org/freedesktop"
MANAGER = ROOT + "/NetworkManager"
DEVICE = MANAGER + "/Devices/wlan0"
PROFILE = MANAGER + "/Settings/network_saved"
AP = MANAGER + "/AccessPoint/ap0"
WIRED = {"enp10s0": (100, True), "enp11s0": (20, False)}
HOTSPOT_UUID = "efaf3517-4292-44f6-9de7-6df763eca19b"
HOTSPOT_IFACE = "vgs-ap0"
HOTSPOT_DEVICE = MANAGER + "/Devices/vgs_ap0"
HOTSPOT_ACTIVE = MANAGER + "/ActiveConnection/vgs_hotspot"
HOTSPOT_STATION_ACTIVE = MANAGER + "/ActiveConnection/vgs_hotspot_station"
HOTSPOT_PSK_SHA256 = "96b447555394cc45fd07dfbcdb9c84029f6ac8f8f002f8484ce7a60b662e1c91"


def prepare_hotspot(root, manager, bus):
    # The password crosses only the NM settings call. Do not duplicate it in
    # dbusmock logs, call exports or the generic MethodCalled diagnostic.
    settings_path = MANAGER + "/Settings"
    settings = dbus.Interface(bus.get_object(NM, settings_path), MOCK)
    root.AddMethod(MOCK, "VgsHotspotPrepare", "", "", f'''
settings = objects["{settings_path}"]
settings.hotspot_starts = 0
settings.MethodCalled = lambda name, args: None
self.AddWiFiDevice("vgs_ap0", "{HOTSPOT_IFACE}", 30)
device = objects["{HOTSPOT_DEVICE}"]
device.AddProperty("{DEV}", "Autoconnect", dbus.Boolean(False))
device.AddProperty("{DEV}", "InterfaceFlags", dbus.UInt32(0))
device.AddProperty("{WIFI}", "LastScan", dbus.Int64(-1))
device.AddProperty("{WIFI}", "ActiveAccessPoint", dbus.ObjectPath("/"))
device.Set("{WIFI}", "Mode", dbus.UInt32(3))
self.AddActiveConnection(["{DEVICE}"], "{PROFILE}", "{AP}", "vgs_hotspot_station", 2)
objects["{DEVICE}"].Set("{WIFI}", "ActiveAccessPoint", dbus.ObjectPath("{AP}"))
objects["{AP}"].Set("{NM}.AccessPoint", "Frequency", dbus.UInt32(5180))
''')
    root.VgsHotspotPrepare()
    root.NetworkQuiet()
    # python-dbusmock supplies SettingsAddConnection but not AddConnection2.
    # NM GetSettings omits the PSK. GetSecrets refuses, so a saved start
    # that read the PSK back would fail its row.
    settings.AddMethod(SETTINGS, "AddConnection2", "a{sa{sv}}ua{sv}", "oa{sv}", f'''
self.call_log.pop()
if args[0]["connection"]["uuid"] != "{HOTSPOT_UUID}" or not int(args[1]) & 1:
    raise dbus.exceptions.DBusException("invalid hotspot profile", name="{SETTINGS}.InvalidConnection")
if any(objects[path].settings["connection"]["uuid"] == "{HOTSPOT_UUID}" for path in self.ListConnections()):
    raise dbus.exceptions.DBusException("duplicate hotspot profile", name="{SETTINGS}.InvalidConnection")
path = self.SettingsAddConnection(args[0])
profile = objects[path]
profile.log = lambda msg: None
profile.MethodCalled = lambda name, args: None
profile.AddProperty("{CONNECTION}", "VersionId", dbus.UInt64(1))
profile.AddMethod("{CONNECTION}", "GetSettings", "", "a{{sa{{sv}}}}", 'ret = {{key: {{k: v for k, v in value.items() if k != "psk"}} for key, value in self.settings.items()}}')
profile.AddMethod("{CONNECTION}", "GetSecrets", "s", "a{{sa{{sv}}}}", 'raise dbus.exceptions.DBusException("secret readback", name="org.freedesktop.DBus.Error.AccessDenied")')
profile.AddMethod("{CONNECTION}", "Update2", "a{{sa{{sv}}}}ua{{sv}}", "a{{sv}}", """
self.call_log.pop()
version = self.Get("{CONNECTION}", "VersionId")
if args[2].get("version-id") != version:
    raise dbus.exceptions.DBusException("wrong profile version", name="{SETTINGS}.VersionIdMismatch")
self.ConnectionUpdate(self, args[0])
self.Set("{CONNECTION}", "VersionId", dbus.UInt64(version + 1))
ret = dbus.Dictionary({{}}, signature="sv")
""")
ret = (dbus.ObjectPath(path), dbus.Dictionary({{}}, signature="sv"))
''')
    settings.AddMethod(SETTINGS, "GetConnectionByUuid", "s", "o", f'''
if args[0] == "{HOTSPOT_UUID}":
    ret = next((path for path in self.ListConnections() if objects[path].settings["connection"]["uuid"] == "{HOTSPOT_UUID}"), None)
    if ret is None:
        raise dbus.exceptions.DBusException("hotspot profile absent", name="{SETTINGS}.InvalidConnection")
else:
    ret = self.SettingsGetConnectionByUuid(args[0])
''')
    manager.AddMethod(NM, "ActivateConnection", "ooo", "o", f'''
if args[1] != "{HOTSPOT_DEVICE}" or objects[args[0]].settings["connection"]["uuid"] != "{HOTSPOT_UUID}":
    raise dbus.exceptions.DBusException("wrong hotspot profile or device", name="{NM}.PermissionDenied")
objects["{settings_path}"].hotspot_starts += 1
ret = dbus.ObjectPath(objects["{ROOT}"].AddActiveConnection([args[1]], args[0], args[2], "vgs_hotspot", 2))
''')
    manager.AddMethod(NM, "DeactivateConnection", "o", "", f'''
if args[0] != "{HOTSPOT_ACTIVE}":
    raise dbus.exceptions.DBusException("wrong hotspot activation", name="{NM}.PermissionDenied")
objects["{ROOT}"].RemoveActiveConnection("{HOTSPOT_DEVICE}", "{HOTSPOT_ACTIVE}")
''')
    settings.AddMethod(MOCK, "VgsHotspotReading", "", "s", f'''
profiles = [objects[path].settings for path in self.ListConnections() if objects[path].settings["connection"]["uuid"] == "{HOTSPOT_UUID}"]
valid = False
if len(profiles) == 1:
    profile = profiles[0]
    wifi = profile["802-11-wireless"]
    security = profile["802-11-wireless-security"]
    addresses = profile["ipv4"].get("address-data", [])
    valid = (bytes(wifi["ssid"]) == b"VGS Smoke Hotspot" and wifi["mode"] == "ap"
             and wifi["band"] == "a" and wifi["channel"] == 36
             and not profile["connection"]["autoconnect"] and profile["ipv4"]["method"] == "shared"
             and len(addresses) == 1 and addresses[0]["address"] == "10.42.230.1" and addresses[0]["prefix"] == 24
             and profile["ipv6"]["method"] == "disabled" and security["key-mgmt"] == "wpa-psk"
             and list(security["proto"]) == ["rsn"]
             and __import__("hashlib").sha256(security["psk"].encode()).hexdigest() == "{HOTSPOT_PSK_SHA256}")
active = objects["{MANAGER}"].Get("{NM}", "ActiveConnections")
ret = __import__("json").dumps([len(profiles), bool(valid), "{HOTSPOT_ACTIVE}" in active, self.hotspot_starts,
                               "{HOTSPOT_STATION_ACTIVE}" in active])
''')


# Each step checks its own state, so a row that aborts after any step of
# hotspot-prepare or of the interaction, or a clean that stopped part way,
# still ends in the station's disconnected world.
def clean_hotspot(root, manager, device, bus):
    props = dbus.Interface(bus.get_object(NM, MANAGER), dbus.PROPERTIES_IFACE)
    active = props.Get(NM, "ActiveConnections")
    if HOTSPOT_ACTIVE in active:
        root.RemoveActiveConnection(HOTSPOT_DEVICE, HOTSPOT_ACTIVE)
    if HOTSPOT_STATION_ACTIVE in active:
        root.RemoveActiveConnection(DEVICE, HOTSPOT_STATION_ACTIVE)
    # dbusmock 0.38.1's UpdateProperties cannot wrap an ObjectPath for its
    # signal (mockobject.py _wrap_in_dbus_variant); Properties.Set sets and
    # signals it.
    station = dbus.Interface(bus.get_object(NM, DEVICE), dbus.PROPERTIES_IFACE)
    if station.Get(WIFI, "ActiveAccessPoint") != "/":
        station.Set(WIFI, "ActiveAccessPoint", dbus.ObjectPath("/"))
    access_point = dbus.Interface(bus.get_object(NM, AP), dbus.PROPERTIES_IFACE)
    if access_point.Get(NM + ".AccessPoint", "Frequency") != 2437:
        access_point.Set(NM + ".AccessPoint", "Frequency", dbus.UInt32(2437))
    settings = dbus.Interface(bus.get_object(NM, MANAGER + "/Settings"), SETTINGS)
    for path in settings.ListConnections():
        connection = dbus.Interface(bus.get_object(NM, path), CONNECTION)
        if connection.GetSettings()["connection"]["uuid"] == HOTSPOT_UUID:
            connection.Delete()
    claimed = props.Get(NM, "Devices")
    if HOTSPOT_DEVICE in claimed:
        claimed.remove(HOTSPOT_DEVICE)
        manager.UpdateProperties(NM, {"Devices": dbus.Array(claimed, signature="o")})
        manager.EmitSignal(NM, "DeviceRemoved", "o", [dbus.ObjectPath(HOTSPOT_DEVICE)])
    try:
        root.RemoveObject(HOTSPOT_DEVICE)
    except dbus.DBusException as error:
        if error.get_dbus_name() != "org.freedesktop.DBus.Mock.NameError":
            raise
    configure(root, manager, device, bus, "normal")
    manager.AddMethod(NM, "DeactivateConnection", "o", "", "self.deactivate_connection(self, args[0])")


def configure(root, manager, device, bus, mode):
    profile = dbus.Interface(bus.get_object(NM, PROFILE), MOCK)
    manager.AddMethod(NM, "ActivateConnection", "ooo", "o", f'''
root = objects["{ROOT}"]
connection = objects[args[0]]
updated = __import__("hashlib").sha256(str(connection.settings.get("802-11-wireless-security", {{}}).get("psk", "")).encode()).hexdigest() == "d568e2f90f1f59614030a38f74cc51eb287c5b471a5f36bbfcc3614d72607bba"
ret = dbus.ObjectPath(root.AddActiveConnection([args[1]], args[0], "{AP}", "network_active", 2 if updated else 1))
objects[ret].log = lambda msg: None
''')
    refused = 'raise dbus.exceptions.DBusException("fixture refused", name="org.freedesktop.NetworkManager.PermissionDenied")'
    if mode == "refuse-connect": manager.AddMethod(NM, "ActivateConnection", "ooo", "o", refused)
    device.AddMethod(DEV, "Disconnect", "", "", refused if mode == "refuse-disconnect" else f'objects["{ROOT}"].RemoveActiveConnection("{DEVICE}", "{MANAGER}/ActiveConnection/network_active")')
    profile.AddMethod(NM + ".Settings.Connection", "Update", "a{sa{sv}}", "", refused if mode == "refuse-psk" else "self.ConnectionUpdate(self, args[0])")
    profile.AddMethod(NM + ".Settings.Connection", "Delete", "", "", refused if mode == "refuse-forget" else "self.ConnectionDelete(self)")


def main():
    address, action = sys.argv[1:]
    if not address.startswith("unix:path=") or pathlib.Path(address[len("unix:path="):]).name != "system-bus" or not pathlib.Path(address[len("unix:path="):]).parent.name.startswith("vs."):
        raise ValueError("network fixture requires the sandbox bus")
    bus = dbus.bus.BusConnection(address)
    if not bus.name_has_owner(NM):
        print("network-fixture=unavailable stand-in=" + NM)
        sys.exit(69)
    root = dbus.Interface(bus.get_object(NM, ROOT), MOCK)
    manager = dbus.Interface(bus.get_object(NM, MANAGER), MOCK)
    device = dbus.Interface(bus.get_object(NM, DEVICE), MOCK)
    if action == "prepare":
        # dbusmock logs method arguments by default. NetworkManager owns
        # PSKs, so the fake must also keep those arguments off disk.
        root.AddMethod(MOCK, "NetworkQuiet", "", "", "\nfor obj in objects.values():\n    obj.log = lambda msg: None")
        root.NetworkQuiet()
        root.AddMethod(MOCK, "NetworkSaved", "", "", f'''
self.AddWiFiConnection("{DEVICE}", "network_saved", "VGS Smoke Wi-Fi", "wpa-psk")
profile = objects["{PROFILE}"]
profile.settings["802-11-wireless-security"] = dict(profile.settings["802-11-wireless-security"])
profile.settings["802-11-wireless-security"].pop("psk", None)
profile.log = lambda msg: None
''')
        root.NetworkSaved()
        configure(root, manager, device, bus, "normal")
        # The template's Delete drops the connection object and device list.
        # Its log would contain the PSK after Update, so quiet this new object.
        root.NetworkQuiet()
    elif action == "hotspot-prepare":
        prepare_hotspot(root, manager, bus)
    elif action == "hotspot-reading":
        settings = dbus.Interface(bus.get_object(NM, MANAGER + "/Settings"), MOCK)
        print(settings.VgsHotspotReading())
        return
    elif action == "hotspot-drop":
        root.RemoveActiveConnection(HOTSPOT_DEVICE, HOTSPOT_ACTIVE)
    elif action == "hotspot-clean":
        clean_hotspot(root, manager, device, bus)
    elif action in ("normal", "refuse-connect", "refuse-psk", "refuse-disconnect", "refuse-forget"):
        configure(root, manager, device, bus, action)
    elif action == "fail":
        device.UpdateProperties(DEV, dbus.Dictionary({"StateReason": dbus.Struct((dbus.UInt32(120), dbus.UInt32(7)), signature="uu")}, signature="sv"))
        device.EmitSignal(DEV, "StateChanged", "uuu", [dbus.UInt32(120), dbus.UInt32(100), dbus.UInt32(7)])
        active = dbus.Interface(bus.get_object(NM, MANAGER + "/ActiveConnection/network_active"), MOCK)
        active.UpdateProperties(ACTIVE, dbus.Dictionary({"State": dbus.UInt32(4)}, signature="sv"))
        active.EmitSignal(ACTIVE, "StateChanged", "uu", [dbus.UInt32(4), dbus.UInt32(3)])
    elif action == "drop-active":
        root.RemoveActiveConnection(DEVICE, MANAGER + "/ActiveConnection/network_active")
    elif action == "enterprise":
        root.AddAccessPoint(DEVICE, "enterprise", "VGS Enterprise Wi-Fi", "00:11:22:33:44:02",
                            dbus.UInt32(2), dbus.UInt32(2437), dbus.UInt32(54000), dbus.Byte(70), dbus.UInt32(0x288))
        root.NetworkQuiet()
    elif action == "unenterprise":
        root.RemoveAccessPoint(DEVICE, MANAGER + "/AccessPoint/enterprise")
    elif action == "replace":
        root.AddMethod(MOCK, "NetworkReplace", "", "s", f'''
ret = self.AddWiFiDevice("wlan1", "wlan1", 30)
next_device = objects[ret]
next_device.log = lambda msg: None
next_device.AddProperty("{DEV}", "HwAddress", dbus.String("11:22:33:44:55:77"))
next_device.AddProperty("{DEV}", "Autoconnect", dbus.Boolean(True))
next_device.AddProperty("{DEV}", "InterfaceFlags", dbus.UInt32(0))
next_device.AddProperty("{WIFI}", "LastScan", dbus.Int64(-1))
next_device.AddProperty("{WIFI}", "ActiveAccessPoint", dbus.ObjectPath("/"))
''')
        replacement = root.NetworkReplace()
        manager.UpdateProperties(NM, dbus.Dictionary({"Devices": dbus.Array([dbus.ObjectPath(replacement)], signature="o")}, signature="sv"))
        manager.EmitSignal(NM, "DeviceRemoved", "o", [dbus.ObjectPath(DEVICE)])
    elif action == "restore":
        manager.UpdateProperties(NM, dbus.Dictionary({"Devices": dbus.Array([dbus.ObjectPath(DEVICE)], signature="o")}, signature="sv"))
        manager.EmitSignal(NM, "DeviceRemoved", "o", [dbus.ObjectPath(MANAGER + "/Devices/wlan1")])
        manager.EmitSignal(NM, "DeviceAdded", "o", [dbus.ObjectPath(DEVICE)])
        root.RemoveObject(MANAGER + "/Devices/wlan1")
    elif action == "wired":
        for name, (state, carrier) in WIRED.items():
            path = root.AddEthernetDevice(name, name, dbus.Int32(state))
            wired = dbus.Interface(bus.get_object(NM, path), MOCK)
            wired.AddProperty(DEV, "Autoconnect", dbus.Boolean(True))
            # NM_DEVICE_INTERFACE_FLAG_CARRIER is 0x10000.
            wired.AddProperty(DEV, "InterfaceFlags", dbus.UInt32(0x10000 if carrier else 0))
            wired.UpdateProperties(DEV + ".Wired", dbus.Dictionary({"Carrier": dbus.Boolean(carrier)}, signature="sv"))
    elif action == "unmanage":
        for name in WIRED:
            device = dbus.Interface(bus.get_object(NM, MANAGER + "/Devices/" + name), MOCK)
            device.UpdateProperties(DEV, dbus.Dictionary({"Managed": dbus.Boolean(False)}, signature="sv"))
    elif action == "unwired":
        paths = [MANAGER + "/Devices/" + name for name in WIRED]
        kept = [path for path in dbus.Interface(bus.get_object(NM, MANAGER), "org.freedesktop.DBus.Properties").Get(NM, "Devices") if str(path) not in paths]
        manager.UpdateProperties(NM, dbus.Dictionary({"Devices": dbus.Array(kept, signature="o")}, signature="sv"))
        for path in paths:
            manager.EmitSignal(NM, "DeviceRemoved", "o", [dbus.ObjectPath(path)])
            root.RemoveObject(path)
    elif action in ("wifi-up", "wifi-down", "wired-up", "wired-down"):
        # NMDeviceState: 100 activated, 30 disconnected.
        if action.startswith("wired"):
            device = dbus.Interface(bus.get_object(NM, MANAGER + "/Devices/enp10s0"), MOCK)
        device.UpdateProperties(DEV, dbus.Dictionary({"State": dbus.UInt32(100 if action.endswith("-up") else 30)}, signature="sv"))
    elif action in ("portal", "limited", "full", "checks-off"):
        value = {"portal": 2, "limited": 3, "full": 4, "checks-off": 4}[action]
        manager.AddMethod(NM, "CheckConnectivity", "", "u", 'ret = self.props["org.freedesktop.NetworkManager"]["Connectivity"]')
        manager.UpdateProperties(NM, dbus.Dictionary({
            "Connectivity": dbus.UInt32(value),
            "ConnectivityCheckAvailable": dbus.Boolean(action != "checks-off"),
            "ConnectivityCheckEnabled": dbus.Boolean(action != "checks-off"),
        }, signature="sv"))
    elif action == "calls":
        print(json.dumps({"connect": len(manager.GetMethodCalls("ActivateConnection")), "new": len(manager.GetMethodCalls("AddAndActivateConnection"))}))
        return
    else:
        raise ValueError("unknown network fixture action")
    print("ok")


if __name__ == "__main__":
    try:
        main()
    except dbus.DBusException as error:
        print("network-fixture=unavailable stand-in=" + NM + " error=" + error.get_dbus_name())
        sys.exit(69)
