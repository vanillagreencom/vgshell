# The baseline pair includes the Settings search and menu. An active
# retake uses the shipped picker and the same private graph as the lock row.
scene_screen-mirroring_ships() {
  ships_plugin vgs.screen-mirroring || [[ $baseline_side == before ]]
}

sm_active_shot() { # PREFIX TYPE CONTINUES
  sl_start
  sl_choose "$2"
  sl_stream
  expect_poll "Capture proves the $2 source" "$2" sl_choice_type
  expect_poll "The $2 session reports its lock behavior" "$3" sm_read service survivesLock
  expect "The active mirror panel opens" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The active mirror has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  # The visible notice is the result under review. Record both variants
  # alongside their screenshots and the independently read lock verdict.
  local notice
  notice="$(ipc smoke readDescendant panel "$sm_id" MirrorBody sharingNotice)" || return
  printf 'screen-mirroring: source=%s survivesLock=%s notice=%s\n' "$2" "$3" "$notice"
  take "$1"
  expect "Stop ends the active mirror" ok ipc "$sm_id" invoke stop ''
  expect_poll "The mirror stops" idle sl_phase
  expect "The active panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The active panel is gone" absent sm_read panel optionsOpen
  sl_drop_streams
}

sm_active_retake() {
  local sl_dir="" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
  local sm_pid="" sl_picker_pid="" sl_serial=0 screen_name
  local -a sl_streams=()
  screen_name="$(first_name)" || return
  sl_save "active-$1" || return
  sl_portal_setup 8 || return
  sm_active_shot "screen-mirroring-$1-active" window false
  sm_active_shot "screen-mirroring-$1-active-screen" screen true
  sl_restore
}

scene_screen-mirroring() {
  local prefix="screen-mirroring-$1" available=false
  if ships_plugin vgs.screen-mirroring; then
    available=true
    # loads: scripts/smoke/fixtures/mirroring.py -- a fixture a harness function the row calls starts or reads
    source "$checkout/scripts/smoke/fixtures/screen-mirroring/setup.sh"
    devices_ready screen-mirroring || return
    if [[ -z $rev && -z $baseline_side ]]; then
      sm_active_retake "$1"
      return
    fi
    # Both trees see the same protocol 8 receivers. The protocol 9
    # combined AirPlay/DLNA row is exercised by the smoke runner.
    sm_setup "$checkout" 8 || return
  fi
  expect "Settings opens on the plugin list" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "The plugin list maps" 1 settings_count
  expect_poll "The search takes keyboard input" true ipc smoke activeFocusIn "$settings_kind" vgs.settings
  type_keys "Screen mirroring" || { fail "Typing the plugin search failed"; return 1; }
  expect_poll "The search contains the plugin name" '"Screen mirroring"' \
    ipc smoke readShownDescendant "$settings_kind" vgs.settings TextField text
  if [[ $available == true ]]; then
    expect_poll "The search finds Screen mirroring" '"Screen mirroring"' \
      ipc smoke readShownDescendant "$settings_kind" vgs.settings NavigationRow text
  else
    expect_poll "The old list has no match" true \
      ipc smoke readShownDescendant "$settings_kind" vgs.settings EmptyState visible
  fi
  take "$prefix-settings"
  settings_close
  [[ $available == true ]] || return 0
  take "$prefix-bar"
  sm_open
  expect "Options starts closed" false sm_read panel optionsOpen
  take "$prefix-panel"
  sm_action toggleOptions >/dev/null
  expect_poll "The menu opens Options" true sm_read panel optionsOpen
  expect_poll "Options has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  if [[ $baseline_side == after && $shot_size == 1600x1000 && $scale == 1 ]]; then
    expect_poll "The 16:10 screen offers Fill the TV" true sm_read panel fillVisible
  fi
  take "$prefix-options"
  expect "The dual TV accepts a Cast start" true sm_action choose chromecast:abc
  expect_poll "The service mirrors" '"mirroring"' sm_read service phase
  expect_poll "The mirroring panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  take "$prefix-active"
  expect "The mirror stops" ok ipc "$sm_id" invoke stop ''
  expect_poll "The service returns to idle" '"idle"' sm_read service phase
  expect "The panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The helper exits" false sm_read service helperRunning
  expect "The widget leaves the bar" ok ipc shell setPluginPlaced "$sm_id" false
  expect "The plugin stops" ok ipc shell setPluginEnabled "$sm_id" false
  sm_cleanup
}
