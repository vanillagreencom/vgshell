# Sourced by scripts/sandbox-shots.sh.

scene_focus_ships() { ships_plugin vgs.gallery vgs.settings; }

scene_focus_order() { echo 3; }

scene_focus_plan() {
  need_setup settings
}

scene_focus_prelaunch() {
  scene_settings_prelaunch
}

scene_focus() { # MODE
  local start surfaces focus_box
  expect "the gallery summons for focus shots" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps for focus shots" 1 surface_count "$gallery_surface"
  expect_poll "the gallery focus examples are complete" '[]' ipc smoke galleryFocusMissing "$gallery_kind" vgs.gallery
  start="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery SectionHeader Focus)" || start=""
  if [[ $start == \[* ]]; then
    ipc smoke scrollTo "$gallery_kind" vgs.gallery "$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 80))' "$start")" >/dev/null || fail "the gallery did not scroll to the Focus section"
    take_posed "focus-$1-gallery"
  else
    fail "the Gallery Focus section is unreadable: ${start:-}"
  fi
  expect "the gallery hides after focus shots" ok ipc shell hide "$gallery_kind" vgs.gallery
  expect_poll "the gallery focus window is gone" 0 surface_count "$gallery_surface"

  expect "the Settings window opens for focus shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings focus window maps" 1 settings_count
  expect_poll "the Settings search holds the keyboard" true ipc smoke activeFocusIn "$settings_kind" vgs.settings
  type_keys -k Tab || fail "sending Tab to Settings for focus shots failed"
  focus_box="$(ipc smoke focused "$settings_kind" vgs.settings)" || focus_box=""
  if [[ $(python3 -c 'import json,sys; row=json.loads(sys.argv[1]); print(len(row) >= 4 and row[3] is True)' "$focus_box" 2>/dev/null || echo False) == True ]]; then
    take_posed "focus-$1-settings-ring"
  else
    fail "the Settings focused control has no focus ring: ${focus_box:-}"
  fi
  type_keys -k Down || fail "moving the Settings list cursor for focus shots failed"
  expect_poll "the Settings list cursor is shown after keys" true ipc smoke readShownDescendant "$settings_kind" vgs.settings ListCursor shown
  take_posed "focus-$1-settings-list-cursor"
  settings_close
}
