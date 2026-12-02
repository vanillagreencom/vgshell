# Sourced by scripts/sandbox-shots.sh.

scene_focus-open_ships() { ships_plugin vgs.settings vgs.network vgs.system; }

scene_focus-open_setup() {
      mkdir -p "$home/.config/vgshell/plugins/acme.probe"
      cp -R -- "$fixtures/acme.probe/." "$home/.config/vgshell/plugins/acme.probe/"
      tree_rescan "the comparison fixture is scanned"
      expect_poll "the comparison fixture is listed" True plugin_known acme.probe
      for id in acme.probe vgs.settings; do
        expect "enabling $id for the comparison is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the comparison" True record_exists "$id"
      done
}

# Initial focus and the title block on a Settings dialog, an anchored
# Network panel and the join form. Posed shots preserve the keyboard ring
# before and after Tab, including when --rev reads the old focus policy.
scene_focus-open() { # MODE
  expect "Settings opens for the title and focus comparison" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the comparison" 1 settings_count
  expect "the comparison opens its fixture page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the comparison fixture page is shown" '"acme.probe"' settings_page
  local edit_box
  edit_box="$(ipc smoke invokeInstance "$settings_kind" vgs.settings holdField '{"id":"acme.probe","key":"gap","text":"12"}')" || edit_box="unread"
  [[ $edit_box == \[* ]] || fail "the comparison Gap field took no edit: $edit_box"
  expect "Back raises the comparison dialog" "refused: unsaved=acme.probe" ipc smoke invokeInstance "$settings_kind" vgs.settings back ''
  expect_poll "the comparison dialog is shown" True focus_open_settings_dialog
  park_pointer
  take_posed "focus-open-$1-settings-dialog-opened"
  type_keys -k Tab || fail "Tab in the Settings comparison dialog failed"
  park_pointer
  take_posed "focus-open-$1-settings-dialog-tab"
  ipc smoke invokeInstance "$settings_kind" vgs.settings answer discard >/dev/null || fail "the comparison dialog could not discard its synthetic edit"
  settings_close

  devices_ready focus-open-shot || return 0
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "the comparison prepares fake Wi-Fi" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" prepare
  expect "Network enables for the comparison" ok ipc shell setPluginEnabled vgs.network true
  expect "Network refreshes its comparison replies" ok ipc vgs.network invoke refresh ''
  expect_poll "Network has comparison permission" '"allowed"' ipc smoke readInstance service vgs.network access
  expect_poll "Network has its comparison service" '"running"' ipc smoke readInstance service vgs.network serviceState
  expect "System enables for the comparison" ok ipc shell setPluginEnabled vgs.system true
  expect "Network is placed for the anchored comparison" ok ipc shell setPluginPlaced vgs.network true
  expect_poll "the network widget is built for the comparison" True record_exists vgs.network
  click_centre "$(bar_key)" vgs.network || fail "the comparison network widget did not open its panel"
  expect_poll "the comparison network panel is shown" shown network_shot_panel
  park_pointer
  take_posed "focus-open-$1-network-panel-opened"
  type_keys -k Tab || fail "Tab in the network comparison panel failed"
  park_pointer
  take_posed "focus-open-$1-network-panel-tab"
  expect "the comparison network panel closes" ok ipc shell hide panel vgs.network

  expect "the comparison opens Network in System" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect_poll "the comparison Network pane mounts" shown network_shot_shown
  expect_poll "the comparison Network pane reads the saved mock" '[["VGS Smoke Wi-Fi", "Wpa2Psk", true]]' network_shot_names
  expect "the comparison reveals Other Network" scrolled network_shot_other_reveal
  click_in 'window:System Settings' window vgs.network Button 'Other Network…' || fail "the comparison Other Network form did not open"
  expect_poll "the comparison join input owns focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
  park_pointer
  take_posed "focus-open-$1-network-join-opened"
  type_keys -k Tab || fail "Tab in the network join comparison failed"
  park_pointer
  take_posed "focus-open-$1-network-join-tab"
  expect "the comparison System window closes" ok ipc shell hide window vgs.system
  expect "the comparison forgets its saved fake profile" ok ipc vgs.network invoke action '{"kind":"forget","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the comparison releases its saved fake profile" False network_shot_known
  expect "Network disables after the comparison" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl
}

focus_open_settings_dialog() { ipc smoke dialogCard "$settings_kind" vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["shown"])'; }
