# Sourced by scripts/sandbox-shots.sh.

scene_dialog_ships() { [[ -f $tree/shell/Hosts/NoticeHost.qml ]]; }

scene_dialog_order() { echo 16; }

scene_dialog_setup() {
      mkdir -p "$home/.config/vgshell/plugins/acme.needs"
      cp -R -- "$fixtures/acme.needs/." "$home/.config/vgshell/plugins/acme.needs/"
      tree_rescan "the needs fixture is scanned"
      expect_poll "the needs fixture is listed" True plugin_known acme.needs
}

scene_dialog() { # MODE
  expect "enabling acme.needs is allowed" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the notice shows for acme.needs" '"acme.needs"' notice_plugin
  expect_poll "the notice maps its surface" 1 layer_count vgs:notice
  park_pointer
  take "dialog-$1"
  type_keys -k Escape || fail "sending Escape to the notice failed"
  expect_poll "Escape closes the notice" 0 layer_count vgs:notice
  expect "disabling acme.needs is allowed" ok ipc shell setPluginEnabled acme.needs false
}
