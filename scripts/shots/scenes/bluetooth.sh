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
        bluetooth_shot_devices
      else
        fail "the Bluetooth shot is skipped: its fakes, the device guard or the fakes' system tree failed: ${bluetooth_tree:-unread}"
      fi
}

bluetooth_shot_devices() {
  expect "a nearby keyboard joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_04" bluez add-device 00:1B:66:AA:BB:04 "Desk Keyboard"
  # A second nearby device, so a row the selection is not on takes
  # the pointer.
  expect "a nearby mouse joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_05" bluez add-device 00:1B:66:AA:BB:05 "Travel Mouse"
  # A paired device that is not connected, and the connected
  # headphones' battery, so a shot holds every resting state.
  expect "a speaker joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_07" bluez add-device 00:1B:66:AA:BB:07 "Desk Speaker"
  expect "the speaker is paired and not connected" updated bluez update "$bluez_adapter_path/dev_00_1B_66_AA_BB_07" org.bluez.Device1 '{"Paired": true, "Icon": "audio-card"}'
  expect "the headphones report their battery" battery=72 bluetooth_shot_battery "$bluez_adapter_path/dev_00_1B_66_AA_BB_01" 72
}

scene_bluetooth_init() {
  # The System sidebar's Plugins row is a ContentRow, or a ListItem in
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
  local footer_text="Plugins" footer_scroll
  ! tree_has shell/plugins/vgs.system/Sidebar.qml 'text: "Shell & Plugins"' || footer_text="Shell & Plugins"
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
    hover_on "the pointer rests on the System sidebar's Plugins row" window vgs.system "$footer_row" "$footer_text" "window:System Settings" && take_posed "bluetooth-$1-sidebar-hover"
  else
    fail "the System sidebar's Plugins row could not be revealed: ${footer_scroll:-unreadable}"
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
  bluetooth_shot_earbuds "$1"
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
  bluetooth_shot_service_off "$1"
  expect "disabling vgs.bluetooth after its shot is allowed" ok ipc shell setPluginEnabled vgs.bluetooth false
}

# Both revisions must see the same stopped service with no adapter. Restore
# the mock's devices for the next theme and the other scenes in this world.
bluetooth_shot_service_off() { # MODE
  device_reply systemctl 3 "" is-active --quiet bluetooth.service
  device_reply systemctl 0 loaded show --property=LoadState --value bluetooth.service
  expect "the Bluetooth mock loses its adapter" removed bluez adapter remove
  tree_rescan "the Bluetooth probe reads the stopped service"
  expect_poll "Bluetooth needs its service" service-needed bluetooth_shot_power
  expect_poll "the stopped service offers its action" true bluetooth_shot_action

  expect "the stopped Bluetooth service's section opens" ok ipc shell summon window vgs.system '{"pane":"vgs.bluetooth"}'
  expect_poll "the stopped Bluetooth section mounts" '["vgs.bluetooth"]' window_panes
  expect_poll "the section reads the stopped service" true bluetooth_shot_step window
  park_pointer
  take "bluetooth-$1-service-off"
  expect "the stopped Bluetooth section closes" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone" hidden system_shown

  expect "the stopped Bluetooth service's panel opens" ok ipc shell summon panel vgs.bluetooth '{}'
  expect_poll "the stopped Bluetooth panel maps" shown bluetooth_shot_panel
  expect_poll "the panel reads the stopped service" true bluetooth_shot_step panel
  park_pointer
  take "bluetooth-$1-service-off-dropdown"
  expect "the stopped Bluetooth panel closes" ok ipc shell hide panel vgs.bluetooth
  expect_poll "the Bluetooth panel is gone" hidden bluetooth_shot_panel

  device_reply systemctl 0 "" is-active --quiet bluetooth.service
  expect "the Bluetooth mock restores the adapter" planted bluez adapter plant
  bluetooth_shot_devices
  tree_rescan "the Bluetooth probe reads the running service again"
  expect_poll "the Bluetooth service is running again" on bluetooth_shot_power
}

bluetooth_shot_power() {
  ipc smoke readInstance service vgs.bluetooth view | py_reply 'import json,sys; print(json.load(sys.stdin)["key"])'
}

bluetooth_shot_action() {
  ipc smoke statusValues vgs.bluetooth | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("service", {}).get("action")))'
}

bluetooth_shot_step() { # HOST
  if tree_has shell/plugins/vgs.bluetooth/ServiceStep.qml "NeedsAttention {"; then
    ipc smoke readDescendant "$1" vgs.bluetooth ServiceStep visible
  else
    ipc smoke readDescendant "$1" vgs.bluetooth DeviceSections visible
  fi
}

# VGS-2938: both trees use the caller's mock. Open a fresh section so the
# first search sees the three advertisements and only bredr reveals the
# classic device. Check the drawn names before taking the picture.
bluetooth_shot_earbuds() { # MODE
  local names="JBL Vibe Beam 2-GFP|JBL Vibe Beam 2-LE|JBL Vibe Beam 2-LE" scroll
  if tree_has shell/plugins/vgs.bluetooth/Service.qml "search.py"; then
    names="JBL Vibe Beam 2"
  fi
  expect "the earbuds advertise in the mock" jbl bluez jbl
  expect "the Bluetooth section opens for the earbuds" ok ipc shell summon window vgs.system '{"pane":"vgs.bluetooth"}'
  expect_poll "Nearby draws the earbuds" "$names" bluetooth_shot_earbud_names
  # Clamp to the end of the view holding the last name. Both LE rows
  # share that name, so revealing its first match can clip the second.
  scroll="$(ipc smoke setViewY window vgs.system "${names##*|}" 10000)" || return 1
  if [[ ! $scroll =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    fail "Nearby could not be revealed: $scroll"
    return 1
  fi
  expect_poll "the whole of each earbud row fits in the viewport" "$names" bluetooth_shot_visible_earbuds
  take "bluetooth-$1-earbuds"
  expect "the Bluetooth section closes after the earbuds shot" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the earbuds shot" hidden system_shown
  expect "the earbuds leave the mock" cleared bluez jbl-clear
}

bluetooth_shot_visible_earbuds() {
  ipc smoke descendantGeometry window vgs.system | py_reply 'import json,sys
items = json.load(sys.stdin)
names = []
for row in items:
    if row["type"] != "DeviceRow" or not row["visible"] or not row["text"].startswith("JBL Vibe Beam 2"):
        continue
    parent = row["parent"]
    while parent >= 0 and items[parent]["type"] != "ScrollArea":
        parent = items[parent]["parent"]
    if parent < 0:
        continue
    x,y,w,h = row["box"]
    left,top,width,height = items[parent]["box"]
    if w > 0 and h > 0 and left <= x and x+w <= left+width and top <= y and y+h <= top+height:
        names.append(row["text"])
print("|".join(sorted(names)))'
}

bluetooth_shot_earbud_names() {
  ipc smoke itemTexts window vgs.bluetooth Section | py_reply 'import json,sys
names = [text for section in json.load(sys.stdin) if section[:1] == ["Nearby"]
         for text in section if text.startswith("JBL Vibe Beam 2")]
print("|".join(sorted(names)))'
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
