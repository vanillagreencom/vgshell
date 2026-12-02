# Sourced by scripts/sandbox-shots.sh.

scene_capture_ships() { ships_plugin vgs.capture; }

scene_capture_setup() {
      expect "enabling Capture for its image is allowed" ok ipc shell setPluginEnabled vgs.capture true
      expect "Capture is hidden from the baseline image" ok ipc shell setPluginPlaced vgs.capture false
      expect_poll "Capture is built for its image" True record_exists vgs.capture
}

# Capture's idle widget, options window in each mode and Settings page
# Recording section.
# No action or recorder is started.
scene_capture() { # MODE
  local found
  found="$(capture_shot_state)" || found="unreadable: $found"
  capture_shot_known "$found" || { fail "Capture's state is unreadable before its scene: $found"; return; }
  capture_shot_set "Capture is placed for its widget image" Placed vgs.capture true || { capture_shot_return "$found"; return; }
  expect_poll "Capture's widget is built for its image" false ipc smoke readInstance "$(bar_key)" vgs.capture recording
  park_pointer
  take "capture-$1-widget"
  click_centre "$(bar_key)" vgs.capture || fail "opening Capture from its widget failed"
  expect_poll "Capture opens its options window" false ipc smoke readDescendant window vgs.capture Options recording
  expect_poll "Capture's options window has the keyboard" "[\"$shell_class\", \"Capture\"]" active_window
  park_pointer
  take "capture-$1-options"
  # Record and Text, chosen on the mode switch by keys.
  type_keys -M shift -k Tab -m shift || fail "the first Shift+Tab to Capture's tiles failed"
  type_keys -M shift -k Tab -m shift || fail "the second Shift+Tab to Capture's mode switch failed"
  expect_poll "Shift+Tab reaches Capture's mode switch" true ipc smoke readShownDescendant window vgs.capture Tabs activeFocus
  type_keys -k Right || fail "Right to Capture's Record failed"
  expect_poll "Capture shows its Record options" 1 ipc smoke readShownDescendant window vgs.capture Tabs currentIndex
  park_pointer
  take "capture-$1-options-record"
  type_keys -k Right || fail "Right to Capture's Text failed"
  expect_poll "Capture shows its Text options" 2 ipc smoke readShownDescendant window vgs.capture Tabs currentIndex
  park_pointer
  take "capture-$1-options-text"
  expect "Capture's options window hides" ok ipc shell hide window vgs.capture
  expect "the Settings window opens for the Capture page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Capture page" 1 settings_count
  expect "the window opens the Capture page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.capture
  expect_poll "the Capture page is shown" '"vgs.capture"' settings_page
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Capture page shows Settings" 0 settings_tab
  jarvis_anchor_shot "capture-settings-$1-recording" SectionHeader Recording
  settings_close
  capture_shot_return "$found"
}
