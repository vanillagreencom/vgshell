# The baseline pair includes the Settings search, the menu and Extend. A run
# without a side takes the closed menu, which scripts/readme-shots.sh crops
# for the README, and the active states. An active retake and a running
# Extend use the shipped picker and the same private graph as the lock and
# Extend rows. A tree without Extend takes the matching Mirror states under
# the Extend names.
scene_screen-mirroring_ships() {
  ships_plugin vgs.screen-mirroring || [[ $baseline_side == before ]]
}

sm_panel_shot() { # PREFIX
  sm_open
  expect "Options starts closed" false sm_read panel optionsOpen
  take "$1-panel"
}
sm_menu_close() {
  expect "The panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The panel is gone" absent sm_read panel optionsOpen
  expect_poll "The helper exits" false sm_read service helperRunning
}
sm_receiver_shots() { # PREFIX
  expect_poll "AirPlay can start on the private network" true sm_receiver_ready
  expect "The menu opens for AirPlay" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The menu has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "AirPlay starts off" false sm_receiver_switch
  expect_poll "The TV list settles above the switch" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' sm_read_devices
  sm_receiver_click || { fail "The AirPlay switch did not take the click"; return 1; }
  expect_poll "The private receiver has started" on sm_receiver_phase
  expect_poll "The switch shows AirPlay on" true sm_receiver_switch
  expect_poll "The bar draws the AirPlay dot" '"success"' ipc smoke readDescendant "$(bar_key)" "$sm_id" BarItem stateDot
  expect_poll "The receiver name has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  take "$1-airplay-on"
  sm_menu_close
  take "$1-airplay-bar"
  # Only the private UxPlay stand-in can answer the marker. Read visibility
  # alone and leave the synthetic digits in the picture, never the log.
  touch -- "$sm_dir/receiver-pin" || return
  expect_poll "A pairing request opens the menu" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "The code is visible" true sm_receiver_code
  take "$1-airplay-code"
  touch -- "$sm_dir/receiver-crash" || return
  expect_poll "The stopped receiver clears the code" false sm_receiver_code
  expect_poll "The switch shows AirPlay off" false sm_receiver_switch
  expect_poll "The receiver has ended" ended sm_receiver_phase
  expect_poll "The ended state has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  take "$1-airplay-ended"
  sm_menu_close
}

sm_setup_shot() { # PREFIX
  expect "Settings opens for the setup steps" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the setup steps" 1 settings_count
  expect "The plugin page opens" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$sm_id"
  expect_poll "The plugin page has drawn" "\"$sm_id\"" settings_page
  page_setup || return
  take "$1-setup"
  settings_close
}

sm_plugin_off() {
  expect "The widget leaves the bar" ok ipc shell setPluginPlaced "$sm_id" false
  expect "The plugin stops" ok ipc shell setPluginEnabled "$sm_id" false
  sm_cleanup
}
sm_panel_retake() { # MODE
  sm_setup "$checkout" 8 || return
  sm_panel_shot "screen-mirroring-$1"
  expect "The pictured menu has Mirror chosen" false sm_read panel extend
  sm_menu_close
  sm_plugin_off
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

sm_outputs() {
  hypr -j monitors all | py_reply 'import json,sys; print(",".join(sorted(row["name"] for row in json.load(sys.stdin))))'
}
sm_lease_left() {
  [[ -e $home/.local/state/vgshell/display-leases/$signature.journal.json ]] && echo held || echo none
}
# The caller owns the portal fixture. Its sl_restore stops the shell, which
# also ends a lease that a failed step here leaves.
sm_extend_shot() { # NAME
  # sl_choose shares the output this names.
  local screen_name
  # Capture can ask for its tools when it turns on, over every surface.
  close_notices
  sl_start extend || return
  screen_name="$(sm_read service extendOutput | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return
  [[ $screen_name == VGS-EXTEND-* ]] || { fail "Extend started without a screen for the TV: $screen_name"; return 1; }
  sl_choose screen || return
  sl_stream || return
  expect_poll "Capture proves the TV's own screen" screen sl_choice_type
  expect "The Extend panel opens" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The Extend panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  take "$1"
  expect "Stop ends Extend" ok ipc "$sm_id" invoke stop ''
  expect_poll "Extend stops" idle sl_phase
  expect_poll "Only the original screen is left" "$main_name" sm_outputs
  expect_poll "The display lease has ended" none sm_lease_left
  expect "The Extend panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The Extend panel is gone" absent sm_read panel optionsOpen
  sl_drop_streams
}

sm_extend_active() { # MODE
  local sl_dir="" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
  local sm_pid="" sl_picker_pid="" sl_serial=0 failed=false
  local -a sl_streams=()
  sl_save "extend-$1" || return
  sl_portal_setup 8 || return
  sm_extend_shot "screen-mirroring-$1-extend-active" || failed=true
  sl_restore || return
  [[ $failed == false ]]
}

# Extend needs the picker that Capture offers. Capture's own widget stays
# out of the pictures, so the bar matches the other menu states.
sm_extend_menu_open() { # PREFIX
  local found
  found="$(capture_shot_state)" || found="unreadable: $found"
  capture_shot_known "$found" || { fail "Capture's state is unreadable before the Extend menu: $found"; return 1; }
  if [[ $found == False* ]]; then
    sm_capture_on || return
    expect "Capture's widget stays out of the pictures" ok ipc shell setPluginPlaced vgs.capture false
    close_notices
  fi
  sm_extend_menu "$1" true
  capture_shot_return "$found"
  # The portal fixture after this writes the same file.
  if [[ $found == False* ]]; then expect_poll "Capture gives the picker back" released sm_capture_picker; fi
}

sm_extend_menu() { # PREFIX EXTEND
  expect "The panel opens for Extend" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The Extend menu lists both TVs" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' sm_read_devices
  if [[ $2 == true ]]; then
    sm_segment_click Extend
    expect_poll "The menu shows Extend" true sm_read panel extend
    expect_poll "Extend can use the Google Cast TV" '[["Living Room TV", true], ["Hotel Roku", false]]' sm_tvs
  fi
  expect_poll "The Extend menu has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect "The Extend menu starts with Options closed" false sm_read panel optionsOpen
  take "$1-extend-panel"
  sm_action toggleOptions >/dev/null
  expect_poll "The Extend menu opens Options" true sm_read panel optionsOpen
  expect_poll "The Extend options have drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  if [[ $2 == true ]]; then expect "Extend offers no Fill" false sm_read panel fillVisible; fi
  take "$1-extend-options"
  if [[ $2 == true ]]; then
    sm_segment_click Mirror
    expect_poll "The menu returns to Mirror" false sm_read panel extend
  else
    expect "The matching mirror starts" true sm_action choose chromecast:abc
    expect_poll "The matching mirror runs" '"mirroring"' sm_read service phase
    expect_poll "The matching panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
    take "$1-extend-active"
    expect "The matching mirror stops" ok ipc "$sm_id" invoke stop ''
    expect_poll "The matching mirror has ended" '"idle"' sm_read service phase
  fi
  expect "The Extend menu closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The Extend menu is gone" absent sm_read panel optionsOpen
  expect_poll "The Extend menu's helper exits" false sm_read service helperRunning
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
  sl_restore || return
  sm_extend_active "$1"
}

scene_screen-mirroring() {
  local prefix="screen-mirroring-$1" available=false extend=false
  if ships_plugin vgs.screen-mirroring; then
    available=true
    # loads: scripts/smoke/fixtures/mirroring.py -- a fixture a harness function the row calls starts or reads
    source "$checkout/scripts/smoke/fixtures/screen-mirroring/setup.sh"
    devices_ready screen-mirroring || return
    if [[ -z $rev && -z $baseline_side ]]; then
      sm_panel_retake "$1" || return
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
  sm_panel_shot "$prefix"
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
  sm_menu_close
  if tree_has shell/plugins/vgs.screen-mirroring/manifest.json '"airplay-ports"'; then
    sm_receiver_network up || return
    local receiver_failed=false
    sm_receiver_shots "$prefix" || receiver_failed=true
    sm_receiver_network down || return
    [[ $receiver_failed == false ]] || return 1
  fi
  sm_setup_shot "$prefix" || return
  if tree_has shell/plugins/vgs.screen-mirroring/manifest.json '"extendBestFor"'; then
    extend=true
    sm_extend_menu_open "$prefix" || return
  else
    sm_extend_menu "$prefix" false
  fi
  sm_plugin_off || return
  if [[ $extend == true ]]; then sm_extend_active "$1"; fi
}
