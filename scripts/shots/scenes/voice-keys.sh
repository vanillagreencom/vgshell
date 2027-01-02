# Sourced by scripts/sandbox-shots.sh.

scene_voice-keys_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.voice; }

scene_voice-keys_init() {
  # Voice's Keys section on its Settings page, with Voice on so each row
  # reads the description its shortcut registered; voxtype stays absent, so
  # nothing records. The first key's underlined label opens its help dialog.
  voice_keys_first="Start or stop dictation"
  return 0
}

voice_keys_section() {
  local held="Hold a key to dictate"
  ! tree_has shell/plugins/vgs.voice/Service.qml '"Dictate while held"' || held="Dictate while held"
  settings_section Keys KeyField "$held"
}

voice_key_shown() {
  local box
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings KeyField "$voice_keys_first")" || return
  [[ $box == \[* ]] && echo shown || echo absent
}

scene_voice-keys() { # MODE
  local section start
  expect "enabling vgs.voice for its keys is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "vgs.voice is built for its keys" True record_exists vgs.voice
  for _ in $(seq 1 10); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for Voice's keys" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Voice's keys" 1 settings_count
  expect "the window opens the Voice page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.voice
  expect_poll "the Voice page is shown" '"vgs.voice"' settings_page
  expect_poll "the Voice page's first key reads its description" shown voice_key_shown
  if section="$(voice_keys_section)"; then
    read -r start _ _ <<<"$section"
    settings_scroll_to "$((start - 16))" || fail "the scroll to Voice's Keys section failed"
    take "voice-keys-$1"
  else
    fail "Voice's Keys section is unreadable: $section"
  fi
  if settings_press --type SemanticLabel "$voice_keys_first" KeyField "$voice_keys_first"; then
    shots_baseline_safety expect_poll "the first key's help opens" shown info_dialog_shown "$voice_keys_first"
    take "voice-keys-$1-info"
    info_close_click "$voice_keys_first" || fail "the first key's help Close failed"
    shots_baseline_safety expect_poll "the first key's help closes" absent info_dialog_shown "$voice_keys_first"
  else
    fail "the first key's help label could not be pressed"
  fi
  park_pointer
  settings_close
  expect "disabling vgs.voice after its keys is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "vgs.voice is gone after its keys" False record_exists vgs.voice
}
