# Sourced by scripts/sandbox-shots.sh.

scene_bluetooth_ships() { ships_plugin vgs.system vgs.bluetooth; }

scene_bluetooth_order() { echo 14; }

scene_bluetooth_setup() {
      # The scene runs only once the fakes are up, the device guard reads
      # the shell inside the sandbox and the system steps probe the fakes'
      # system tree: enabling vgs.bluetooth starts those probes.
      bluetooth_tree=""
      if devices_ready bluetooth-shot && bluetooth_tree="$(devices_system_tree)"; then
        bluetooth_shot_ready=true
        expect "a nearby keyboard joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_04" bluez add-device 00:1B:66:AA:BB:04 "Desk Keyboard"
        # A second nearby device, so a row the selection is not on takes
        # the pointer.
        expect "a nearby mouse joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_05" bluez add-device 00:1B:66:AA:BB:05 "Travel Mouse"
        # A paired device that is not connected, and the connected
        # headphones' battery, so a shot holds every resting state.
        expect "a speaker joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_07" bluez add-device 00:1B:66:AA:BB:07 "Desk Speaker"
        expect "the speaker is paired and not connected" updated bluez update "$bluez_adapter_path/dev_00_1B_66_AA_BB_07" org.bluez.Device1 '{"Paired": true, "Icon": "audio-card"}'
        expect "the headphones report their battery" battery=72 bluetooth_shot_battery "$bluez_adapter_path/dev_00_1B_66_AA_BB_01" 72
      else
        fail "the Bluetooth shot is skipped: its fakes, the device guard or the fakes' system tree failed: ${bluetooth_tree:-unread}"
      fi
}

scene_bluetooth_init() {
  # The System sidebar's Shell & Plugins row is a ContentRow, or a ListItem in
  # an older tree.
  footer_row=ListItem
  tree_has shell/plugins/vgs.system/Sidebar.qml "ContentRow {" && footer_row=ContentRow
  # The System window's Bluetooth section over the device fakes: the
  # planted adapter, its connected headphones and a nearby keyboard the
  # setup adds. The service holds `system`, so the core's step probes run in
  # the fakes' system tree (devices_system_tree), never the host's; a setup
  # that could not make that tree, start the fakes or read the shell inside
  # the sandbox fails the run and enables nothing.
  bluetooth_shot_ready=false
  return 0
}

scene_bluetooth() { # MODE
  local footer_text="Shell & Plugins" footer_scroll
  [[ $bluetooth_shot_ready == true ]] || return 0
  expect "enabling vgs.bluetooth for its shot is allowed" ok ipc shell setPluginEnabled vgs.bluetooth true
  expect "enabling vgs.system for the Bluetooth shot is allowed" ok ipc shell setPluginEnabled vgs.system true
  # The notice for BlueZ, missed by a scan from before the fakes, shows only
  # once the package managers are detected, and would cover every picture. A
  # scan an earlier scene ran since then finds BlueZ and raises none.
  for _ in $(seq 1 50); do [[ $(notice_plugin) == '"vgs.bluetooth"' ]] && break; sleep 0.2; done
  close_notices
  expect "the Bluetooth section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.bluetooth"}'
  expect_poll "the Bluetooth section lists the nearby keyboard" 1 bluetooth_nearby
  park_pointer
  take "bluetooth-$1"
  # The row can have a box below the sidebar's visible area. Reveal it
  # without moving the sidebar selection before proving its hover.
  if footer_scroll="$(ipc smoke revealText window vgs.system "$footer_row" "$footer_text")" &&
      [[ $footer_scroll =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    hover_on "the pointer rests on the System sidebar's Shell & Plugins row" window vgs.system "$footer_row" "$footer_text" "window:System Settings" && take_posed "bluetooth-$1-sidebar-hover"
  else
    fail "the System sidebar's Shell & Plugins row could not be revealed: ${footer_scroll:-unreadable}"
  fi
  park_pointer
  expect "the System window hides" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone" hidden system_shown
  click_centre "$(bar_key)" vgs.bluetooth || fail "the click on the Bluetooth widget failed"
  expect_poll "the Bluetooth widget opens its dropdown" shown bluetooth_shot_panel
  park_pointer
  take "bluetooth-$1-dropdown"
  expect_poll "the dropdown lists the second nearby device" shown bluetooth_panel_row "Travel Mouse"
  hover_on "the pointer rests on the dropdown's Travel Mouse row" panel vgs.bluetooth DeviceRow "Travel Mouse" && take_posed "bluetooth-$1-dropdown-hover"
  park_pointer
  expect "the Bluetooth dropdown hides" ok ipc shell hide panel vgs.bluetooth
  expect_poll "the Bluetooth dropdown is gone" hidden bluetooth_shot_panel
  # The widget's menu, opened by the pointer, the pointer on its Readme
  # entry.
  widget_right_click vgs.bluetooth || fail "opening the Bluetooth widget menu failed"
  expect_poll "the Bluetooth widget menu is open for its shot" true ipc smoke readInstance "$(bar_key)" vgs.bluetooth frameMenuOpen
  if point_item "popup:$(bar_key)" vgs.bluetooth "" "" MenuItem Readme >/dev/null; then
    ok "the pointer rests on the Bluetooth widget menu's Readme entry"
    take_posed "bluetooth-$1-menu-hover"
  else
    fail "the pointer did not rest on the Bluetooth widget menu's Readme entry"
  fi
  type_keys -k Escape || fail "closing the Bluetooth widget menu failed"
  expect_poll "the Bluetooth widget menu is closed" false ipc smoke readInstance "$(bar_key)" vgs.bluetooth frameMenuOpen
  park_pointer
  expect "disabling vgs.bluetooth after its shot is allowed" ok ipc shell setPluginEnabled vgs.bluetooth false
}

# bluetooth_shot_battery PATH PERCENT: the mock's device at PATH takes the
# Battery1 interface BlueZ gives a device that reports its level.
# Quickshell 0.3.1 reads it from the device's interfaces as it lists them
# and, for a device it already holds, from InterfacesAdded
# (src/bluetooth/bluez.cpp onInterfacesAdded); python-dbusmock emits none
# for a property added later (mockobject.py AddProperty), so this does.
bluetooth_shot_battery() { # PATH PERCENT
  "${shell_env[@]}" python3 - "unix:path=$rt_dir/system-bus" "$1" "$2" <<'PY'
import sys

import dbus

bus_address, path, percent = sys.argv[1:]
bus = dbus.bus.BusConnection(bus_address)
mock = "org.freedesktop.DBus.Mock"
level = dbus.Dictionary({"Percentage": dbus.Byte(int(percent))}, signature="sv")
dbus.Interface(bus.get_object("org.bluez", path), mock).AddProperty("org.bluez.Battery1", "Percentage", level["Percentage"])
dbus.Interface(bus.get_object("org.bluez", "/"), mock).EmitSignal(
    "org.freedesktop.DBus.ObjectManager", "InterfacesAdded", "oa{sa{sv}}",
    [dbus.ObjectPath(path), {"org.bluez.Battery1": level}])
print("battery=" + percent)
PY
}

bluetooth_shot_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.bluetooth
}

# The rows the section's Nearby list draws for the keyboard the setup adds.
bluetooth_panel_row() {
  local box
  box="$(ipc smoke itemGeometry panel vgs.bluetooth DeviceRow "$1")" || return
  [[ $box == \[* ]] && echo shown || echo absent
}

bluetooth_nearby() { ipc smoke itemTexts window vgs.bluetooth Section | py_reply 'import json,sys; print(sum(t.count("Desk Keyboard") for t in json.load(sys.stdin) if t[:1] == ["Nearby"]))'; }
