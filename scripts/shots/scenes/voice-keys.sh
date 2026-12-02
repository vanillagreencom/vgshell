# Sourced by scripts/sandbox-shots.sh.

scene_voice-keys_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.voice; }

scene_voice-keys_init() {
  # Voice's Keys section on its Settings page, with Voice on so each row
  # reads the description its shortcut registered; voxtype stays absent, so
  # nothing records. Then the pointer on the first key's info icon, on a
  # tree whose Keys rows draw one: a form row's info icon opens no tooltip,
  # and an older tree's has the tooltip delay to open in.
  voice_keys_first="Start or stop dictation"
  return 0
}

voice_keys_section() { settings_section Keys KeyField "Dictate while held"; }

voice_key_shown() {
  local box
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings KeyField "$voice_keys_first")" || return
  [[ $box == \[* ]] && echo shown || echo absent
}

scene_voice-keys() { # MODE
  local section start x y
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
  # The icon draws no text, so hover_on's text reading cannot find it; the
  # pointer goes to its centre.
  if [[ $(ipc smoke windowGeometry "$settings_kind" vgs.settings InfoButton "About $voice_keys_first") == \[* ]]; then
    if read -r x y < <(window_point "$settings_surface" "$settings_kind" vgs.settings InfoButton "About $voice_keys_first") && hover "$((x - 4))" "$y" && hover "$x" "$y"; then
      for _ in $(seq 1 10); do [[ $(shot_chrome_read) == tooltip ]] && break; sleep 0.2; done
      take_posed "voice-keys-$1-info"
    else
      fail "the pointer could not reach the first key's info icon"
    fi
  else
    ok "the tree draws no info icon on Voice's keys"
  fi
  park_pointer
  settings_close
  expect "disabling vgs.voice after its keys is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "vgs.voice is gone after its keys" False record_exists vgs.voice
}
