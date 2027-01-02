# Sourced by scripts/sandbox-shots.sh.

scene_by-hand_ships() { [[ -f $tree/shell/Hosts/NoticeHost.qml ]]; }

scene_by-hand_plan() {
  scene_use dialog
  need_setup by-hand
}

scene_by-hand_prelaunch() {
  shell_hidden_commands+=(pacman paru yay apt-get dnf5 dnf nix flatpak mise sudo doas run0)
}

scene_by-hand_setup() {
  scene_dialog_setup
}

notice_message_hold() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(str(sys.argv[1] in json.load(sys.stdin)["message"]).lower())' "$1"; }

scene_by-hand() { # MODE
  expect "enabling acme.needs for the by-hand notice is allowed" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the by-hand notice shows for acme.needs" '"acme.needs"' notice_plugin
  expect_poll "the by-hand notice maps its surface" 1 layer_count vgs:notice
  expect "the by-hand notice offers Close alone" '["Close"]' notice_drawn_key actions
  expect "the notice says to check for packages" true notice_message_hold "VGS could not find packages for these programs. Check whether your system offers them."
  park_pointer
  take "by-hand-$1"
  type_keys -k Escape || fail "sending Escape to the by-hand notice failed"
  expect_poll "Escape closes the by-hand notice" 0 layer_count vgs:notice
  expect "disabling acme.needs after the by-hand shot is allowed" ok ipc shell setPluginEnabled acme.needs false
}
