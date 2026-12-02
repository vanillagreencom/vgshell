# Sourced by scripts/sandbox-shots.sh.

scene_displays-primary_ships() { ships_plugin vgs.system vgs.displays; }

# The login screen: the core's greeter host over vgs.greeter's view
# (docs/decisions/D101-greeter-host-and-greeter-system-step.md), with the smoke's fixture sessions, the
# mode's theme file and one fixture account.
scene_displays-primary() { # MODE
  # This scene keeps both outputs in nonnegative layout coordinates,
  # which the capture harness's pointer-parking contract requires.
  local primary=VGS-PRIMARY first_output tree_state
  devices_ready displays-primary-shot || return 1
  tree_state="$(devices_system_tree)" || { fail "the primary shot's fake system tree is unavailable"; return 1; }
  expect "the primary shot enables Displays" ok ipc shell setPluginEnabled vgs.displays true
  expect "the primary shot enables System Settings" ok ipc shell setPluginEnabled vgs.system true
  expect_poll "the primary shot lists its brightness fixtures" 3 displays_listed
  expect "the primary shot adds its second output" ok create_output "$primary"
  first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || return 1
  expect "the primary shot assigns the XDR" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
  expect "the primary shot opens Displays" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
  expect_poll "the primary shot mounts Displays" '["vgs.displays"]' window_panes
  if grep -q -F -- '"primaryOutput"' "$repo/shell/plugins/vgs.displays/manifest.json"; then
    expect "the Displays pane saves its primary selection" ok ipc smoke invokeInstance window vgs.displays setPrimaryOutput "$primary"
  fi
  park_pointer
  take "displays-primary-$1"
  expect "the primary shot closes System Settings" ok ipc shell hide window vgs.system
  expect_poll "the primary shot closes its window" hidden system_shown
  expect "the primary shot removes its second output" ok hypr output remove "$primary"
}
