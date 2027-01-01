# Sourced by scripts/sandbox-shots.sh.
scene_plugin-settings-off_ships() { ships_plugin vgs.settings vgs.dock vgs.devtools vgs.power vgs.system vgs.lock; }

plugin_settings_reason() {
  ipc smoke itemValues window vgs.settings Tooltip objectName,shown,anchorItem.text | py_reply '
import json, sys
print(any(tip["objectName"] == "disabledReasonTip" and tip.get("anchorItem.text") == "Open" and tip["shown"]
          for tip in json.load(sys.stdin)))'
}

scene_plugin-settings-off() { # MODE
  local box
  expect "the Dock is off" ok ipc shell setPluginEnabled vgs.dock false
  expect "the Dock page opens" ok ipc shell summon window vgs.settings '{"plugin":"vgs.dock"}'
  expect_poll "the Dock page is shown" '"vgs.dock"' settings_page
  expect_poll "the page shows the All apps button" true ipc smoke readShownDescendant window vgs.settings SettingField visible
  take "plugin-settings-off-$mode-dock"
  box="$(surface_box "$settings_surface")" || return 1
  record_item "plugin-settings-off-$mode-dock" "$box"
  if tree_has shell/plugins/vgs.settings/PluginPage.qml 'readonly property string offReason:'; then
    expect "Dev Tools is off" ok ipc shell setPluginEnabled vgs.devtools false
    expect "the Dev Tools page opens" ok ipc shell summon window vgs.settings '{"plugin":"vgs.devtools"}'
    expect_poll "the Dev Tools page is shown" '"vgs.devtools"' settings_page
    expect_poll "Open has a reason" '"Turn on this plugin first."' ipc smoke readShownDescendant window vgs.settings RowAction disabledReason
    click_in "$settings_surface" window vgs.settings RowAction Open || return 1
    expect_poll "the click shows the reason" True plugin_settings_reason
    take_posed "plugin-settings-off-$mode-reason"
    box="$(surface_box "$settings_surface")" || return 1
    record_item "plugin-settings-off-$mode-reason" "$box"
  fi
  settings_close
  expect "Power is enabled" ok ipc shell setPluginEnabled vgs.power true
  expect "System Settings is enabled" ok ipc shell setPluginEnabled vgs.system true
  expect "Lock is off" ok ipc shell setPluginEnabled vgs.lock false
  close_notices
  expect "Power opens" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's Lock editor offers Turn on" '"Turn on"' ipc smoke readMatchingDescendant window vgs.power IdleTimeField label "Lock after" hintLink
  take "plugin-settings-off-$mode-power"
  box="$(surface_box 'window:System Settings')" || return 1
  record_item "plugin-settings-off-$mode-power" "$box"
  expect "System Settings closes" ok ipc shell hide window vgs.system
}
