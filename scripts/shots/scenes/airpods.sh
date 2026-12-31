# Sourced by scripts/sandbox-shots.sh.

# Connected AirPods in the Bluetooth flyout and on its System Settings page,
# over the AirPods stand-in (scripts/smoke/fixtures/devices/airpods.sh):
# AirPods Pro 3 in both, then AirPods Max and a plain pair of headphones in
# the flyout, which shows no block for the plain pair. A tree from before the
# block draws the same devices and battery without it. No other device joins,
# and the planted headphones leave unless the bluetooth scene, which shows
# them, runs too.
scene_airpods_ships() { ships_plugin vgs.system vgs.bluetooth; }

scene_airpods_plan() {
  # bluetooth_shot_battery, bluetooth_shot_panel and bluetooth_panel_row.
  scene_use bluetooth
  need_setup airpods
}

scene_airpods_setup() {
  local system_tree=""
  source "$checkout/scripts/smoke/fixtures/devices/airpods.sh"
  # As the bluetooth scene's: the fakes and their system tree come first,
  # since enabling vgs.bluetooth probes the system steps.
  if devices_ready airpods-shot && system_tree="$(devices_system_tree)" && airpods_up; then
    airpods_shot_ready=true
    tree_rescan "the scan reads the AirPods stand-in's helper"
    [[ " ${scenes[*]} " == *" bluetooth "* ]] ||
      expect "the planted headphones leave the mock" removed bluez remove-device 00:1B:66:AA:BB:01
  else
    fail "the AirPods shots are skipped: their fakes, the device guard, the fakes' system tree or the AirPods stand-in failed: ${system_tree:-unread}"
  fi
}

scene_airpods_init() {
  airpods_shot_ready=false
  airpods_shot_block=false
  tree_has shell/plugins/vgs.bluetooth/Service.qml airpods.py && airpods_shot_block=true
  return 0
}

# airpods_shot_texts HOST: the texts of the AirPods block, or `absent`.
airpods_shot_texts() {
  ipc smoke itemTexts "$1" vgs.bluetooth Section | py_reply 'import json,sys
print("|".join(next((t for t in json.load(sys.stdin) if "Listening mode" in t), ["absent"])))'
}

# airpods_shot_join MAC NAME PRODUCT PERCENT STATE_JSON
airpods_shot_join() {
  if "$airpods_shot_block"; then expect "$2 take a state" set airpods set "$5"; fi
  expect "$2 connect" updated airpods_add "$1" "$2" "$3"
  expect "$2 report their battery" "battery=$4" bluetooth_shot_battery "$bluez_adapter_path/dev_${1//:/_}" "$4"
}

# Whether the search's facts hold device MAC. No block can come before that.
airpods_shot_found() { # MAC
  ipc smoke statusValues vgs.bluetooth | py_reply 'import json,sys
print("found" if sys.argv[1] in (json.load(sys.stdin).get("bluetooth") or {}).get("facts", {}) else "absent")' "$1"
}

# airpods_shot_flyout SHOT MAC NAME BLOCK: BLOCK is what airpods_shot_texts
# prints on a tree with the block.
airpods_shot_flyout() {
  click_centre "$(bar_key)" vgs.bluetooth || fail "the click on the Bluetooth widget failed"
  expect_poll "the Bluetooth widget opens its flyout for $3" shown bluetooth_shot_panel
  expect_poll "the flyout lists $3" shown bluetooth_panel_row "$3"
  expect_poll "the search finds $3" found airpods_shot_found "$2"
  if "$airpods_shot_block"; then expect_poll "the flyout's block for $3" "$4" airpods_shot_texts panel; fi
  take "$1"
  expect "the Bluetooth flyout hides after $3" ok ipc shell hide panel vgs.bluetooth
  expect_poll "the Bluetooth flyout is gone after $3" hidden bluetooth_shot_panel
}

scene_airpods() { # MODE
  local pro=02:00:00:00:00:A1 max=02:00:00:00:00:A2 plain=02:00:00:00:00:A3 scroll
  local block="AirPods Pro|Listening mode|Adaptive|Left|77%|Right|72%|Case|100%"
  [[ $airpods_shot_ready == true ]] || return 0
  expect "enabling vgs.bluetooth for the AirPods shots is allowed" ok ipc shell setPluginEnabled vgs.bluetooth true
  expect "enabling vgs.system for the AirPods shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  # As the bluetooth scene: a notice for BlueZ, missed by a scan from
  # before the fakes, would cover the pictures.
  for _ in $(seq 1 50); do [[ $(notice_plugin) == '"vgs.bluetooth"' ]] && break; sleep 0.2; done
  close_notices

  airpods_shot_join "$pro" "AirPods Pro" 2027 72 '{"mode": "adaptive", "battery": {"left": 77, "right": 72, "case": 100}}'
  airpods_shot_flyout "airpods-$1-flyout" "$pro" "AirPods Pro" "$block"

  expect "the Bluetooth section summons for the AirPods" ok ipc shell summon window vgs.system '{"pane":"vgs.bluetooth"}'
  if "$airpods_shot_block"; then expect_poll "the section shows the AirPods block" "$block" airpods_shot_texts window; fi
  # The end of the section holds My devices, the block and Nearby.
  scroll="$(ipc smoke setViewY window vgs.system Nearby 10000)" || scroll=unread
  [[ $scroll =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "the end of the Bluetooth section could not be revealed: $scroll"
  take "airpods-$1-page"
  expect "the System window hides after the AirPods" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the AirPods" hidden system_shown
  expect "AirPods Pro leave the mock" removed bluez remove-device "$pro"

  airpods_shot_join "$max" "AirPods Max" 200A 64 '{"mode": "transparency", "battery": {"single": 64}}'
  airpods_shot_flyout "airpods-$1-max" "$max" "AirPods Max" "AirPods Max|Listening mode|Transparency"
  expect "AirPods Max leave the mock" removed bluez remove-device "$max"

  expect "plain headphones join the mock" "$bluez_adapter_path/dev_${plain//:/_}" bluez add-device "$plain" "Desk Headphones"
  expect "the plain headphones connect" updated bluez update "$bluez_adapter_path/dev_${plain//:/_}" org.bluez.Device1 \
    '{"Icon": "audio-headphones", "Paired": true, "Connected": true}'
  expect "the plain headphones report their battery" battery=72 bluetooth_shot_battery "$bluez_adapter_path/dev_${plain//:/_}" 72
  airpods_shot_flyout "airpods-$1-none" "$plain" "Desk Headphones" absent
  expect "the plain headphones leave the mock" removed bluez remove-device "$plain"
  expect "disabling vgs.bluetooth after the AirPods shots is allowed" ok ipc shell setPluginEnabled vgs.bluetooth false
}
