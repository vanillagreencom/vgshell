# Sourced by scripts/sandbox-shots.sh.

scene_keyhints_ships() { ships_plugin vgs.keyhints vgs.launcher vgs.settings vgs.themes; }

scene_keyhints_setup() {
      for id in vgs.launcher vgs.keyhints; do
        expect "enabling $id for the Key Hints image is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the Key Hints image" True record_exists "$id"
      done
}

# The Key Hints window, with the pointer parked.
scene_keyhints() { # MODE
  local title="Keyboard Shortcuts"
  ! tree_has shell/plugins/vgs.keyhints/manifest.json '"name": "Key Hints"' || title="Key Hints"
  expect "the Key Hints window summons" ok ipc shell summon window vgs.keyhints '{}'
  expect_poll "the Key Hints window maps" 1 window_count "$title"
  expect "the Key Hints window's root takes the focus" focused ipc smoke invokeInstance window vgs.keyhints focusInstance ""
  park_pointer
  take "keyhints-$1"
  expect "the Key Hints window hides" ok ipc shell hide window vgs.keyhints
  expect_poll "the Key Hints window is gone" 0 window_count "$title"
}
