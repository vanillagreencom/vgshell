# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-shell-tools_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

scene_jarvis-shell-tools_plan() {
  need_setup bar settings jarvis-shell-tools
}

scene_jarvis-shell-tools() { # MODE
  jarvis_setup_requirements || return
  rescan "the shell-tools capture requirement stand-ins are scanned"
  expect "Jarvis enables for the shell-tools hint" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the shell-tools capture service answers" ready jarvis_started
  close_notices
  expect "Settings opens for the shell-tools hint" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the shell-tools hint" 1 settings_count
  expect "Settings opens the Jarvis page for the shell-tools hint" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for the shell-tools hint" '"vgs.jarvis"' settings_page
  page_details
  expect "the production shell-tools status handler publishes" true ipc smoke invokeInstanceArgs service vgs.jarvis shellStatus '{"args":[{"kind":"unavailable","reason":"public-runtime"}]}'
  jarvis_label_shot "jarvis-shell-tools-$1" "$(jarvis_status_label shell)" 96
  page_state_record "jarvis-shell-tools-$1" "$1" vgs.jarvis
  settings_close
  expect "Jarvis disables after the shell-tools hint" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the shell-tools capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}
