# Sourced by scripts/sandbox-shots.sh.
# loads: scripts/fixtures/tailscale/sheet.json scripts/fixtures/vpn/up-failed.txt scripts/smoke/fixtures/devices/network.py -- scene reads product-tree fixtures at run time
# loads: shell/plugins/vgs.launcher/manifest.json shell/plugins/vgs.updates/manifest.json -- the fixture command lists come from the selected product tree

scene_notice-banners_ships() {
  ships_plugin vgs.settings vgs.launcher vgs.keyhints vgs.voice vgs.system vgs.packages vgs.network vgs.vpn vgs.tailscale vgs.bluetooth vgs.updates vgs.glass
}

scene_notice-banners_plan() {
  scene_use updates-flyout vpn
}

notice_banner_text() { # HOST ID PROPERTY VALUE
  ipc smoke itemValues "$1" "$2" Callout "visible,$3" | py_reply '
import json, sys
key, value = sys.argv[1:]
print(str(any(row.get("visible") is True and row.get(key) == value for row in json.load(sys.stdin))).lower())' "$3" "$4"
}

notice_banner_take() { # NAME SURFACE
  local box
  take "notice-banners-$mode-$1"
  box="$(surface_box "$2")" || { fail "$1: capture surface is unreadable"; return 1; }
  record_item "notice-banners-$mode-$1" "$box"
}

notice_banner_show() { # NAME HOST ID TEXT SURFACE
  local before="$failures"
  expect_poll "the $1 banner draws its message" true notice_banner_text "$2" "$3" text "$4"
  [[ $failures == "$before" ]] || return 1
  notice_banner_take "$1" "$5"
}

notice_banner_enable() { # ID
  expect "enabling $1 for its banner is accepted" ok ipc shell setPluginEnabled "$1" true
  close_notices
}

notice_banner_settings() { # PAYLOAD
  expect "Plugins opens for its banner" ok ipc shell summon window vgs.settings "$1"
  expect_poll "the Plugins window maps" 1 settings_count
}

notice_banner_pane() { # ID
  expect "System Settings opens $1" ok ipc shell summon window vgs.system "{\"pane\":\"$1\"}"
  expect_poll "System Settings mounts $1" "[\"$1\"]" window_panes
}

notice_banner_settings_conflict() {
  local holder="Keyboard Shortcuts"
  ! tree_has shell/plugins/vgs.keyhints/manifest.json '"name": "Key Hints"' || holder="Key Hints"
  ipc smoke itemValues window vgs.settings Callout visible,text | py_reply '
import json, re, sys
rows = json.load(sys.stdin)
pattern = re.escape(sys.argv[1]) + r" already uses [^\n]+\.\n\[Change shortcut\]\(page:vgs\.launcher/Settings/Keys\)"
print(str(any(row["visible"] and re.fullmatch(pattern, row["text"]) for row in rows)).lower())' "$holder"
}

notice_banner_tools() { # PLUGIN
  local commands command found
  commands="$(python3 -c 'import json,sys; print("\n".join(row["command"] for row in json.load(open(sys.argv[1]))["requirements"] if "command" in row))' "$repo/shell/plugins/$1/manifest.json")" || return 1
  while IFS= read -r command; do
    [[ $command =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]*$ ]] || return 1
    found="$(shell_resolves "$command")" || return 1
    [[ $found == none ]] || continue
    [[ ! -e $shim/$command && ! -L $shim/$command ]] || return 1
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || return 1
    notice_banner_shim_tools+=("$command")
  done <<<"$commands"
  tree_rescan "the $1 tool fixtures are scanned"
}

notice_banner_settings_shots() {
  local before="$failures"
  notice_banner_tools vgs.launcher || { fail "the Launcher tool fixtures could not be prepared"; return 1; }
  notice_banner_enable vgs.launcher
  notice_banner_enable vgs.keyhints
  notice_banner_settings '{"plugin":"vgs.launcher","tab":"Settings"}'
  expect "Launcher asks for Key Hints’ shortcut" ok ipc smoke invokeInstanceArgs window vgs.settings writeKey '{"args":["vgs.launcher","toggle","SUPER+SLASH"]}'
  expect_poll "Launcher draws the shortcut conflict and links back to its keys" true notice_banner_settings_conflict
  [[ $failures == "$before" ]] || return 1
  notice_banner_take plugin-problem "$settings_surface"

  expect "Launcher resets its shortcut" ok ipc smoke invokeInstanceArgs window vgs.settings writeKey '{"args":["vgs.launcher","toggle"]}'
  expect_poll "the reset clears the Launcher conflict banner" false notice_banner_settings_conflict
  expect "Launcher refuses an undeclared setting" 'refused: setting=missing-setting undeclared' ipc smoke invokeInstanceArgs window vgs.settings writeSetting '{"args":["vgs.launcher","missing-setting",false]}'
  if tree_has shell/plugins/vgs.settings/Window.qml 'function installRequirements(id, commands)'; then
    expect "Launcher refuses an install when all tools are present" 'refused: requirements=vgs.launcher reason=satisfied' \
      ipc smoke invokeInstanceArgs window vgs.settings installRequirements '{"args":["vgs.launcher",["fzf"]]}'
  else
    expect "Launcher refuses an install when all tools are present" 'refused: requirements=vgs.launcher reason=satisfied' \
      ipc smoke invokeInstance window vgs.settings installRequirements vgs.launcher
  fi
  expect "Launcher refuses to retry a setup that never failed" 'refused: install=vgs.launcher reason=no-failure' ipc smoke invokeInstance window vgs.settings retryInstall vgs.launcher
  expect_poll "the tool-install refusal is visible" true notice_banner_text window vgs.settings text 'All the requested programs are up to date.'
  expect_poll "the retry refusal is visible" true notice_banner_text window vgs.settings text 'VGS could not complete this action. Close Plugins and open it again to retry.'
  [[ $failures == "$before" ]] || return 1
  notice_banner_show plugin-refusals window vgs.settings 'This setting is no longer available. Close Plugins and open it again.' "$settings_surface"
  settings_close

  notice_banner_settings '{"plugin":"Calendar"}'
  notice_banner_show plugin-list window vgs.settings 'No plugin named Calendar is available.' "$settings_surface"
  settings_close

  expect "Voice is off for its disabled page" ok ipc shell setPluginEnabled vgs.voice false
  notice_banner_settings '{"plugin":"vgs.voice"}'
  page_setup
  before="$failures"
  if "$has_setup_tab"; then
    expect_poll "the disabled Voice banner is visible" true notice_banner_text window vgs.settings title 'Turn on Voice to continue setup'
  else
    expect_poll "the Voice page is disabled" false ipc smoke readShownDescendant window vgs.settings PluginPage live
    expect_poll "the disabled page has no Needs attention group" absent ipc smoke sectionSpan window vgs.settings "Needs attention"
  fi
  [[ $failures == "$before" ]] || return 1
  notice_banner_take disabled-setup "$settings_surface"
  settings_close
}

notice_banner_system_shots() {
  expect "System Settings accepts a request for an unavailable section" ok ipc shell summon window vgs.system '{"pane":"acme.unavailable"}'
  local missing_page="That page is not among the enabled pages. Choose one in the sidebar or check Plugins."
  ! tree_has shell/plugins/vgs.system/Window.qml 'That section is not available.' || missing_page="That section is not available."
  notice_banner_show system window vgs.system "$missing_page" 'window:System Settings'
  expect "System Settings closes after its notice" ok ipc shell hide window vgs.system

  # Use an undeclared setting to exercise the refusal banner.
  expect "Updates is disabled for the Packages refusal" ok ipc shell setPluginEnabled vgs.updates false
  notice_banner_pane vgs.packages
  expect "Packages’ update setting is refused" 'refused: setting=missing-setting undeclared' ipc smoke invokeInstanceArgs window vgs.packages changeUpdate '{"args":["missing-setting",24]}'
  notice_banner_show packages window vgs.packages 'Could not save this change. Try again.' 'window:System Settings'
  expect "System Settings closes after the Packages refusal" ok ipc shell hide window vgs.system
}

notice_banner_network_mock() {
  python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"
}

notice_banner_network() {
  local wifi='{"kind":"connect","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}' before="$failures"
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  if [[ ${notice_banner_network_prepared:-false} == false ]]; then
    expect "the network fixture advertises a saved connection" ok notice_banner_network_mock prepare
    [[ $failures == "$before" ]] || return 1
    notice_banner_network_prepared=true
  fi
  expect "the network fixture refuses that connection" ok notice_banner_network_mock refuse-connect
  notice_banner_enable vgs.network
  # The saved list can draw before the service and permission probes finish.
  expect "Network refreshes its private service readings" ok ipc vgs.network invoke refresh ''
  expect_poll "Network reads its allowed permission" '"allowed"' ipc smoke readInstance service vgs.network access
  expect_poll "Network reads its running private service" '"running"' ipc smoke readInstance service vgs.network serviceState
  [[ $failures == "$before" ]] || return 1
  notice_banner_pane vgs.network
  expect_poll "the saved Wi-Fi connection is listed" '[["VGS Smoke Wi-Fi", "Wpa2Psk", true]]' network_shot_names
  expect "Network attempts the saved connection" ok ipc vgs.network invoke action "$wifi"
  expect "the refused activation leaves a bounded watchdog" '{"running":true,"bounded":true}' ipc smoke networkWatchdog false
  expect "the sandbox advances the network watchdog" ok ipc smoke networkWatchdog true
  notice_banner_show network window vgs.network 'NetworkManager did not confirm the change in time. Check the network before trying again.' 'window:System Settings'
  expect "System Settings closes after the Network refusal" ok ipc shell hide window vgs.system
}

notice_banner_reveal() { # HOST ID TYPE TEXT
  local reply
  reply="$(ipc smoke revealText "$@")" && [[ $reply == unscrolled || $reply =~ ^[0-9]+([.][0-9]+)?$ ]]
}

notice_banner_vpn_ready() {
  vpn_shot_status rows | py_reply '
import json, sys
reply = sys.stdin.read().strip()
rows = [] if reply == "unpublished" else json.loads(reply)
print(str(any(row["uuid"] == sys.argv[1] and row["details"] == "available" for row in rows)).lower())' "$vpn_shot_travel"
}

notice_banner_vpn() {
  local message='NetworkManager could not connect Travel L2TP.'
  local before="$failures" deletes
  vpn_shot_plant || { fail "the VPN profile fixture is unreadable"; return 1; }
  device_reply nmcli 4 "$(<"$repo/scripts/fixtures/vpn/up-failed.txt")" connection up uuid "$vpn_shot_travel" || return 1
  notice_banner_enable vgs.vpn
  expect_poll "VPN reads the fixture profile details" true notice_banner_vpn_ready
  [[ $failures == "$before" ]] || return 1
  notice_banner_pane vgs.vpn
  expect "VPN attempts the fixture connection" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_travel\"}"
  notice_banner_show vpn window vgs.vpn "$message" 'window:System Settings' || return 1

  deletes="$(vpn_shot_deletes)" || { fail "the VPN fixture's delete calls are unreadable"; return 1; }
  vpn_shot_expand window 'window:System Settings' 'Office VPN' "$vpn_shot_office" true || return 1
  click_item 'window:System Settings' window vgs.vpn RowAction "$vpn_shot_remove" || { fail "the profile removal action could not be pressed"; return 1; }
  expect_poll "VPN's removal confirmation is visible" true vpn_shot_read window Dialog vpn-remove-confirm visible
  expect_poll "the removal confirmation focuses Cancel" '["Button", "Cancel"]' vpn_shot_focus
  [[ $failures == "$before" ]] || return 1
  notice_banner_show vpn-dialog window vgs.vpn "$message" 'window:System Settings' || return 1
  type_keys -k Escape || { fail "Escape did not close the removal confirmation"; return 1; }
  shots_baseline_safety expect_poll "Escape closes the VPN removal confirmation" false vpn_shot_read window Dialog vpn-remove-confirm visible
  shots_baseline_safety expect_poll "focus returns to the profile removal action" true vpn_shot_read window RowAction "vpn-remove:$vpn_shot_office" activeFocus
  expect "Escape leaves the saved profile alone" "$deletes" vpn_shot_deletes
  expect_poll "the VPN banner remains after Escape" true notice_banner_text window vgs.vpn text "$message"
  expect "System Settings closes after the VPN notices" ok ipc shell hide window vgs.system
}

notice_banner_tailscale_state() {
  ipc smoke statusValues vgs.tailscale | py_reply '
import json, sys
state = json.load(sys.stdin).get("tailscale")
print("ready" if isinstance(state, dict) and state.get("state") == "running" and state.get("writable") is True else "pending")'
}

notice_banner_offline_exit() {
  ipc smoke itemValues panel vgs.tailscale DeviceRow visible,text,secondary | py_reply '
import json, sys
rows = json.load(sys.stdin)
print(str(any(row.get("visible") is True and row.get("text") == "attic-nas" and row.get("secondary") == "Offline"
              for row in rows)).lower())'
}

notice_banner_tailscale() {
  local status
  devices_require_system_tree || return 1
  device_reply tailscale 0 '1.104.1' --version || return 1
  device_reply systemctl 0 loaded show --property=LoadState --value tailscaled.service || return 1
  ln -sfn -- "$shim/tailscale" "$devices_system_root/usr/bin/tailscale" || return 1
  tailscale_shot_prepare || return 1
  status="$(python3 - "$repo/scripts/fixtures/tailscale/sheet.json" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    status = json.load(source)
node, = (peer for peer in status["Peer"].values() if peer["HostName"] == "attic-nas")
node["Online"] = False
print(json.dumps(status))
PY
)" || { fail "the offline exit-node fixture is unreadable"; return 1; }
  device_reply tailscale 0 "$status" status --json
  device_reply --stderr 'access denied' tailscale 1 "" down
  expect "Tailscale refreshes its fixture tailnet" ok ipc vgs.tailscale invoke refresh ''
  notice_banner_pane vgs.tailscale
  expect_poll "Tailscale can send changes to its fixture" ready notice_banner_tailscale_state
  expect "Tailscale attempts to disconnect the fixture" ok ipc vgs.tailscale invoke action '{"kind":"disconnect"}'
  notice_banner_show tailscale window vgs.tailscale 'Tailscale refused the change for this account. Check the Tailscale service and try again.' 'window:System Settings'
  expect "System Settings closes after the Tailscale failure" ok ipc shell hide window vgs.system

  expect "Tailscale opens its panel" ok ipc shell summon panel vgs.tailscale '{}'
  expect_poll "the Tailscale panel maps" shown tailscale_shot_panel
  expect_poll "the Tailscale panel can change its exit node" ready notice_banner_tailscale_state
  ipc smoke invokeInstance panel vgs.tailscale showExitNodes '' >/dev/null || { fail "the Tailscale exit chooser did not open"; return 1; }
  expect_poll "the offline fixture appears in the exit chooser" true notice_banner_offline_exit
  notice_banner_reveal panel vgs.tailscale DeviceRow attic-nas || { fail "the offline exit node could not be revealed"; return 1; }
  click_in vgs:panel panel vgs.tailscale DeviceRow attic-nas || { fail "the offline exit node could not be selected"; return 1; }
  notice_banner_show tailscale-exit panel vgs.tailscale 'This exit node is offline. Choose another exit node.' vgs:panel
  expect "Tailscale closes the exit chooser" ok ipc shell hide panel vgs.tailscale
}

notice_banner_bluetooth() {
  device_reply systemctl 0 "" is-active --quiet bluetooth.service
  # The existing rfkill stand-in emits this value through its normal JSON
  # protocol. The Bluetooth service rejects the invalid soft-block state.
  python3 - "$devices_dir/rfkill.json" <<'PY'
import json, os, sys
name = sys.argv[1]
with open(name) as source:
    state = json.load(source)
for device in state["devices"]:
    if device["type"] == "bluetooth":
        device["soft"] = "unreadable"
staged = name + ".notice-banners"
with open(staged, "w") as output:
    json.dump(state, output)
os.replace(staged, name)
PY
  expect "Bluetooth is restarted for its power reading" ok ipc shell setPluginEnabled vgs.bluetooth false
  notice_banner_enable vgs.bluetooth
  expect "Bluetooth opens its panel" ok ipc shell summon panel vgs.bluetooth '{}'
  notice_banner_show bluetooth panel vgs.bluetooth 'VGS could not read the Bluetooth switch.' vgs:panel
  expect "Bluetooth closes after its error notice" ok ipc shell hide panel vgs.bluetooth
}

notice_banner_updates_outcome() { # ENDED TITLE TEXT
  local path="$home/.local/state/vgshell/updates/outcome.json"
  python3 - "$path" "$@" <<'PY'
import json, os, sys, time
name, ended, title, text = sys.argv[1:]
staged = name + ".notice-banners"
with open(staged, "w") as output:
    json.dump({"version": 1, "ended": ended, "title": title, "text": text,
               "remedy": "", "endedAt": int(time.time() * 1000)}, output)
os.replace(staged, name)
PY
}

# A stopped run with nothing left to do draws no banner, so only the failed
# run has one to show.
notice_banner_updates() {
  local title='System packages failed' message='VGS could not find the cause. Update again.' before="$failures"
  notice_banner_tools vgs.updates || { fail "the Updates tool fixtures could not be prepared"; return 1; }
  updates_snapshot_plant
  notice_banner_enable vgs.updates
  expect_poll "Updates reads its fresh snapshot" 6 updates_pending
  # The offline helper republishes through the held provider. The scene
  # may have inherited another plugin's hold or an earlier Updates instance.
  shots_baseline_safety expect "the Updates provider is held for its failed banner" held ipc smoke holdStatus service vgs.updates
  [[ $failures == "$before" ]] || return 1
  shots_baseline_safety updates_flyout_open_offline || return 1
  expect_poll "the Updates window maps" open updates_window
  notice_banner_updates_outcome failed "$title" "$message" || { fail "the failed update outcome could not be written"; return 1; }
  ipc smoke invokeInstance service vgs.updates readOutcome '' >/dev/null || { fail "Updates could not read its outcome"; return 1; }
  expect_poll "the failed update banner draws its title" true notice_banner_text window vgs.updates title "$title"
  [[ $failures == "$before" ]] || return 1
  notice_banner_show updates-failed window vgs.updates "$message" window:Updates
  expect "Updates closes after its outcome notice" ok ipc shell hide window vgs.updates
}

notice_banner_glass() {
  local message='The plugin is paused. Rebuild it for this Hyprland version.'
  local renamed='Lens effect is paused until it is rebuilt for your version of Hyprland. Choose Rebuild.'
  ! tree_has shell/Core/HyprlandState.js "$renamed" || message="$renamed"
  # Only the shell sees this hyprctl shim. Every other read goes to the
  # normal nested compositor, and there is no plugin load or rebuild.
  {
    printf '#!/usr/bin/env bash\nreal=%q\n' "$shim/hyprctl.real"
    cat <<'SH'
if [[ $# == 3 && $1 == -j && $2 == plugin && $3 == list ]]; then
  printf '%s\n' '[{"name":"hyprglass","author":"fixture","handle":"","version":"1.1.1","description":"Paused (fixture)"}]'
else
  exec "$real" "$@"
fi
SH
  } >"$shim/hyprctl.notice-banners" &&
    chmod 755 "$shim/hyprctl.notice-banners" &&
    shim_hyprctl notice-banners || { fail "the layer-glass fixture could not be written"; return 1; }
  notice_banner_enable vgs.glass
  notice_banner_pane vgs.glass
  expect_poll "the Glass pane observes a paused plugin" true notice_banner_text window vgs.glass text "$message"
  notice_banner_reveal window vgs.system Callout "$message" || { fail "the layer-glass banner is unreadable"; return 1; }
  notice_banner_show glass window vgs.glass "$message" 'window:System Settings'
  expect "System Settings closes after the layer-glass notice" ok ipc shell hide window vgs.system
}

notice_banner_shots() {
  notice_banner_settings_shots &&
    notice_banner_system_shots &&
    notice_banner_network &&
    notice_banner_vpn &&
    notice_banner_tailscale &&
    notice_banner_bluetooth &&
    notice_banner_updates &&
    notice_banner_glass
}

scene_notice-banners() { # MODE
  local mode="$1" keep result=0 before="$failures"
  local -a notice_banner_shim_tools=()
  local config="$home/.config/vgshell/shell.json" updates_dir="$home/.local/state/vgshell/updates"
  local fixtures=("$devices_dir/replies/"{nmcli,systemctl,tailscale}".json" "$devices_dir/rfkill.json"
    "$shim/"{hyprctl,ss} "$updates_dir/"{outcome,status}".json" "$devices_system_root/usr/bin/tailscale")
  devices_ready notice-banners || return 0
  keep="$(mktemp -d "$sandbox/notice-banners.XXXXXX")" &&
    cp -- "$config" "$keep/shell.json" &&
    device_fixture_keep "$keep" "${fixtures[@]}" ||
    { fail "the Notice Banners fixture snapshot could not be made"; return 1; }

  notice_banner_enable vgs.settings
  notice_banner_enable vgs.system
  notice_banner_shots || result=$?

  if ((result != 0 || failures != before)); then
    result=1
    expect "Plugins closes after a failed capture" ok ipc shell hide window vgs.settings
    expect "System Settings closes after a failed capture" ok ipc shell hide window vgs.system
    expect "Updates closes after a failed capture" ok ipc shell hide window vgs.updates
    expect "Tailscale closes after a failed capture" ok ipc shell hide panel vgs.tailscale
    expect "Bluetooth closes after a failed capture" ok ipc shell hide panel vgs.bluetooth
    close_notices
  fi
  if [[ ${notice_banner_network_prepared:-false} == true ]]; then
    expect "the network fixture is restored" ok notice_banner_network_mock normal
  fi
  device_fixture_restore "$keep" "${fixtures[@]}" ||
    { fail "the Notice Banners device fixtures could not be restored"; return 1; }
  local tool
  for tool in "${notice_banner_shim_tools[@]}"; do
    rm -f -- "${shim:?}/$tool" || { fail "the $tool fixture could not be removed"; return 1; }
  done
  user_config_restore "$keep/shell.json" || { fail "the Notice Banners shell settings could not be restored"; return 1; }
  expect "the shell rereads the restored settings" ok ipc shell reloadConfig
  expect_poll "the restored settings settle" true ipc smoke configSettled
  return "$result"
}
