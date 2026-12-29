# The same Settings search shows the old empty list and the new plugin.
# Both pictures include the bar. Only the new tree has a menu to open.
scene_screen-mirroring_ships() {
  ships_plugin vgs.screen-mirroring || [[ $baseline_side == before ]]
}

scene_screen-mirroring() {
  local prefix="screen-mirroring-$1" available=false
  if ships_plugin vgs.screen-mirroring; then
    available=true
    # loads: scripts/smoke/fixtures/mirroring.py -- a fixture a harness function the row calls starts or reads
    source "$checkout/scripts/smoke/fixtures/screen-mirroring/setup.sh"
    devices_ready screen-mirroring || return
    sm_setup "$checkout" || return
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
