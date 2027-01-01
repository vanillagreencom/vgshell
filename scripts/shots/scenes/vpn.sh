# Sourced by scripts/sandbox-shots.sh.

scene_vpn_ships() { ships_plugin vgs.system vgs.vpn; }

# A before archive can predate the NordVPN stand-in. Exclude the host
# command on either side, while the current world still supplies its shim.
scene_vpn_prelaunch() { shell_hidden_commands+=(nordvpn); }

# An unfiltered checkout capture includes VPN where both plugins ship.
scene_vpn_fence() {
  if [[ " ${scenes[*]} " == *" vpn "* ]] ||
     { [[ ${#scenes[@]} -eq 0 && -z $rev ]] && scene_vpn_ships; }; then
    world_check+=(--vpn-resolver)
  fi
}

scene_vpn_order() { echo 13; }

scene_vpn_init() {
  # Connect automatically's world: Fixture Wi-Fi, connected, from the
  # fixtures' list, and Hotel Wi-Fi, saved and not connected, beside the
  # four profiles. A tree that ships Trusted networks has Home tunnel chosen
  # and Fixture Wi-Fi trusted, so nothing connects by itself; a tree
  # without it takes the same frames at the same step.
  vpn_shot_hotel=7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
  vpn_shot_wifi=0f3e2d1c-4b5a-4968-8776-5a4b3c2d1e0f
  vpn_shot_auto=false
  tree_has shell/plugins/vgs.vpn/manifest.json '"trustedNetworks"' && vpn_shot_auto=true
  vpn_kill_state="$devices_vpn_kill_root/vpn/state"
  return 0
}

scene_vpn() { # MODE
  local fixtures="$repo/scripts/fixtures/vpn" scroll
  devices_ready vpn-shot || return 0
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  vpn_shot_scanner || { fail "the VPN shot's plugin directories could not be planted"; return; }
  devices_vpn_kill_tree needed
  expect "VPN enables for its shot" ok ipc shell setPluginEnabled vgs.vpn true
  tree_rescan "the VPN shot reads the nmcli stand-in"
  expect_poll "the OpenVPN plugin reads installed" present vpn_shot_openvpn
  expect_poll "VPN reads its stand-in profiles" '[["Home tunnel", "activated", "wireguard", "203.0.113.10:51820", "10.20.0.2", ""], ["Office VPN", "", "openvpn", "vpn.example.com", "", ""], ["Travel L2TP", "", "l2tp", "l2tp.example.net", "", ""], ["Campus AnyConnect", "", "openconnect", "vpn.example.edu", "", ""]]' vpn_shot_rows
  backend_widget_shots vpn "$1"

  device_reply nmcli 4 "$(<"$fixtures/up-secrets-password.txt")" connection up uuid "$vpn_shot_travel"
  expect "Travel L2TP is asked to connect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_travel\"}"
  expect_poll "Travel L2TP needs its password" needs-password vpn_shot_failure "$vpn_shot_travel"
  expect_poll "the VPN widget warns" '["shield-alert", false]' vpn_shot_icon
  park_pointer
  take "vpn-$1-bar-alert"

  rm -f -- "${devices_dir:?}/vpn-shot-connect" "${devices_dir:?}/vpn-shot-connect.waiting"
  vpn_shot_held_reply vpn-shot-connect 0 "Connection successfully activated" connection up uuid "$vpn_shot_office"
  expect "Office VPN is asked to connect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_office\"}"
  expect_poll "the VPN widget spins while Office VPN connects" '["shield", true]' vpn_shot_icon
  park_pointer
  take "vpn-$1-bar-connecting"
  : >"$devices_dir/vpn-shot-connect"
  expect_poll "the held connect ends with no problem line" '[null, ""]' vpn_shot_action

  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" true
  expect_poll "the flyout shows Home tunnel's address" '"10.20.0.2"' vpn_shot_read panel Label "vpn-address:$vpn_shot_home" text
  vpn_shot_check
  expect_poll "the flyout draws no Remove VPN" false vpn_shot_read panel RowAction "vpn-remove:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown"
  vpn_shot_leak "$1"
  # Home tunnel's open row, with its leak check, would push Travel L2TP's
  # switch past the flyout's height.
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  vpn_shot_dropdown_password "$1"
  expect "the VPN flyout hides" ok ipc shell hide panel vgs.vpn

  expect "System enables for the VPN shot" ok ipc shell setPluginEnabled vgs.system true
  expect "VPN's pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted" shown vpn_shot_shown
  vpn_shot_expand window "window:System Settings" "Office VPN" "$vpn_shot_office" true
  expect_poll "Office VPN ends its details with Remove VPN" true vpn_shot_read window RowAction "vpn-remove:$vpn_shot_office" visible
  expect_poll "Office VPN offers its connection editor" true vpn_shot_read window RowAction "vpn-edit:$vpn_shot_office" visible
  park_pointer
  vpn_shot_record "vpn-$1-pane" "$1"
  take "vpn-$1-pane"
  click_item "window:System Settings" window vgs.vpn RowAction "$vpn_shot_remove" || fail "the click on $vpn_shot_remove failed"
  expect_poll "the remove confirmation shows" true vpn_shot_read window Dialog vpn-remove-confirm visible
  expect_poll "Cancel holds the focus" '["Button", "Cancel"]' vpn_shot_focus
  park_pointer
  vpn_shot_record "vpn-$1-pane-confirm" "$1"
  take_posed "vpn-$1-pane-confirm"
  click_item "window:System Settings" window vgs.vpn Button "Cancel" || fail "the click on Cancel failed"
  expect_poll "the remove confirmation closes" false vpn_shot_read window Dialog vpn-remove-confirm visible
  expect "no profile was removed" '[]' vpn_shot_deletes
  vpn_shot_pane_password "$1"
  vpn_shot_auto_plant || return
  scroll="$(vpn_shot_end)" || { fail "the VPN pane end is unreadable"; return; }
  case "$scroll" in
    moved) park_pointer; vpn_shot_record "vpn-$1-pane-end" "$1"; take "vpn-$1-pane-end" ;;
    fits) ok "the complete VPN pane fits its first frame" ;;
    *) fail "the VPN pane end is unreadable: $scroll" ;;
  esac
  vpn_shot_auto_page "$1"
  # A tree without the kill switch takes the setup frames at this step
  # too, the before side of their pair.
  if tree_has shell/plugins/vgs.vpn/VpnBody.qml "KillSwitch {"; then vpn_kill_shots "$1"; else vpn_kill_take setup "$1"; fi
  vpn_kill_problem_shots "$1"
  expect "VPN's pane summons again after the kill switch shots" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted again" shown vpn_shot_shown

  device_reply nmcli 4 "$(sed 's/NetworkManager\.vpnc/NetworkManager.openvpn/' "$fixtures/up-service-missing.txt")" connection up uuid "$vpn_shot_office"
  expect "Office VPN is asked to connect without its plugin" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_office\"}"
  expect_poll "Office VPN needs the OpenVPN plugin" plugin-needed vpn_shot_failure "$vpn_shot_office"
  # A declared OpenVPN profile's switch follows the scanner's reading of
  # the plugin, not the failure (VpnLogic.rowView).
  rm -f -- "$vpn_shot_plugins/lib/nm-openvpn-service.name"
  tree_rescan "a scan finds the OpenVPN plugin gone"
  expect_poll "the OpenVPN plugin reads missing" missing vpn_shot_openvpn
  expect_poll "Office VPN's switch says why it cannot connect" true vpn_shot_blocked window "$vpn_shot_office"
  expect "the VPN pane scrolls back to its list heading" shown vpn_shot_top
  park_pointer
  vpn_shot_record "vpn-$1-pane-plugin" "$1"
  take "vpn-$1-pane-plugin"
  expect "the VPN System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  vpn_shot_expand panel "" "Office VPN" "$vpn_shot_office" true
  expect_poll "the flyout's Office VPN switch says why it cannot connect" true vpn_shot_blocked panel "$vpn_shot_office"
  park_pointer
  # The click can leave the row hovered while the flyout fits its expanded
  # contents. Wait for the pointer leave before checking the scroll bar and
  # focus ring. The last read observes chrome without clearing focus again.
  shots_baseline_safety expect_poll "the pointer leaves Office VPN" false control_hovered panel vgs.vpn "$disclosure_row" "Office VPN"
  shots_baseline_safety expect_poll "the expanded VPN flyout draws at its current size" drawn ipc smoke windowDrawn panel vgs.vpn
  shots_baseline_safety expect_poll "the VPN flyout clears its chrome" clean shot_chrome_clear
  shots_baseline_safety expect_poll "the VPN flyout stays clear" clean shot_chrome_read
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "vpn-$1-dropdown-plugin"
  expect "the VPN flyout hides" ok ipc shell hide panel vgs.vpn

  vpn_shot_portal "$1" || return
  devices_vpn_kill_tree remove
  device_reply nmcli 0 "" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads no profile" ok ipc vgs.vpn invoke refresh ""
  expect_poll "VPN lists no profile" 0 vpn_shot_status count
  expect_poll "the gone profile takes its problem line" '[null, ""]' vpn_shot_action
  expect "VPN's pane summons with no profile" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "the pane shows the no-profile state" true vpn_shot_read window EmptyState vpn-empty visible
  local editor_action=RowAction
  if tree_has shell/plugins/vgs.vpn/VpnBody.qml 'id: importAction' && tree_has shell/plugins/vgs.vpn/VpnBody.qml 'variant: "secondary"'; then editor_action=Button; fi
  expect_poll "the empty pane offers its connection editor" true vpn_shot_read window "$editor_action" vpn-editor-add-empty visible
  expect_poll "the VPN widget hides with no profile" false ipc smoke readInstance "$(bar_key)" vgs.vpn visible
  park_pointer
  vpn_shot_record "vpn-$1-pane-empty" "$1"
  take "vpn-$1-pane-empty"
  device_reply nmcli 1 "" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN retries the list" ok ipc vgs.vpn invoke refresh ""
  expect_poll "NetworkManager does not answer" '"no-answer"' vpn_shot_status state
  if tree_has shell/plugins/vgs.vpn/VpnBody.qml 'readonly property bool retry:'; then
    expect_poll "The retry action is visible" true vpn_shot_read window Callout vpn-problem visible
  else
    expect_poll "The empty state shows the failed read" true vpn_shot_read window EmptyState vpn-empty visible
  fi
  park_pointer
  take "vpn-$1-pane-no-answer"
  expect "the VPN System window closes" ok ipc shell hide window vgs.system
  expect "VPN disables after its shot" ok ipc shell setPluginEnabled vgs.vpn false
  device_reply_clear nmcli
  cp -p -- "$vpn_shot_scan_kept" "$repo/bin/vgshell-scan"
  rm -rf -- "${vpn_shot_plugins:?}"
  tree_rescan "the scanner reads NetworkManager's plugin directories after the VPN shot"
}

# vpn_shot_openvpn: the OpenVPN plugin requirement's state as the scan
# read it.
vpn_shot_openvpn() { ipc shell listPlugins | py_reply 'import json,sys; print(next((r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.vpn" for r in p["requirements"] if r["name"] == "org.freedesktop.NetworkManager.openvpn"), "absent"))'; }

vpn_shot_networks() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("networks"); print("unpublished" if v is None else json.dumps([r["name"] for r in v["rows"]]))'; }

# vpn_shot_auto_set JSON: the vgs.vpn row's keys, a null removing one.
vpn_shot_auto_set() { # JSON
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PYAUTO' || { fail "the VPN Connect automatically settings could not be written"; return 1; }
import json, os, sys
path, keys = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.vpn"), None)
if row is None:
    row = {"id": "vgs.vpn"}
    rows.append(row)
for key, value in json.loads(keys).items():
    if value is None:
        row.pop(key, None)
    else:
        row[key] = value
with open(path + ".next", "w") as out:
    json.dump(config, out)
os.replace(path + ".next", path)
PYAUTO
  expect "VPN's Connect automatically settings reload" ok ipc shell reloadConfig
  expect_poll "the shell has read VPN's Connect automatically settings" true ipc smoke configSettled
}

# vpn_shot_auto_plant: the saved Wi-Fi profiles listed and, on a tree
# with Trusted networks, the settings read back in the shown section.
vpn_shot_auto_plant() {
  local list
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect|Fixture Wi-Fi):' "$repo/scripts/fixtures/vpn/list.txt")" || { fail "the VPN stand-in list is unreadable"; return 1; }
  device_reply nmcli 0 "$list"$'\n'"Hotel Wi-Fi:$vpn_shot_hotel:802-11-wireless:" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads the saved Wi-Fi profiles" ok ipc vgs.vpn invoke refresh ""
  [[ $vpn_shot_auto == true ]] || return 0
  expect_poll "VPN lists Fixture Wi-Fi and Hotel Wi-Fi" '["Fixture Wi-Fi", "Hotel Wi-Fi"]' vpn_shot_networks
  vpn_shot_auto_set "{\"autoConnect\": \"$vpn_shot_home\", \"trustedNetworks\": [{\"name\": \"1\", \"network\": \"$vpn_shot_wifi\"}]}" || return 1
  expect_poll "Connect automatically shows Home tunnel" '"Home tunnel"' vpn_shot_read window Select vpn-auto-connect currentText
  expect_poll "Fixture Wi-Fi reads trusted" true vpn_shot_read window Switch "vpn-trusted:$vpn_shot_wifi" checked
  expect_poll "Hotel Wi-Fi reads not trusted" false vpn_shot_read window Switch "vpn-trusted:$vpn_shot_hotel" checked
}

# vpn_shot_auto_page MODE: every screen of the plugin's Settings page over
# that world, then the settings and the Wi-Fi profiles taken away again.
vpn_shot_auto_page() { # MODE
  expect "the VPN System window closes for the Settings page" ok ipc shell hide window vgs.system
  expect "the Settings window opens for the VPN page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the VPN page" 1 settings_count
  plugin_page_shots "$1" vgs.vpn "vpn-$1-settings" settings
  settings_close
  [[ $vpn_shot_auto == false ]] || vpn_shot_auto_set '{"autoConnect": null, "trustedNetworks": null}' || return
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads no saved Wi-Fi profile" ok ipc vgs.vpn invoke refresh ""
  [[ $vpn_shot_auto == false ]] || expect_poll "VPN lists no saved Wi-Fi profile" '[]' vpn_shot_networks
}

# vpn_kill_status LINE: the line the vgs-kill-switch stand-in prints for
# `status`, as the root script's status verb does.
vpn_kill_status() { device_reply vgs-kill-switch 0 "$1" status; }

# vpn_kill_read KEY: a key of the published killSwitchState, as JSON.
vpn_kill_read() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState"); k=sys.argv[1]; print("unpublished" if v is None else json.dumps(v["status"]["state"] if k == "status" and v["status"] else v.get(k)))' "$1"; }

# vpn_kill_failed: whether the kill switch row carries its problem line.
vpn_kill_failed() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState") or {}; print(json.dumps(v.get("problem", "") != ""))'; }

# vpn_kill_file: the state file's bytes, or `absent`.
vpn_kill_file() { if [[ -f $vpn_kill_state ]]; then python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' "$vpn_kill_state"; else echo absent; fi; }

vpn_kill_text() { python3 -c 'import json,sys; print(json.dumps("version=1\nmeant-on=%s\nkill-switch=%s\nportal-until=%s\n" % tuple(sys.argv[1:])))' "$@"; } # MEANT MODE PORTAL

# vpn_kill_take NAME MODE [ROW]: the end of the VPN section, revealed at
# its Delay field, and the end of the flyout, where the kill switch row
# sits. A tree without the row takes the same frames at the same step,
# so `setup` is a before and after pair; ROW `row` also holds the row
# drawn.
vpn_kill_take() { # NAME MODE [row]
  local scrolled
  expect "VPN's pane summons for the kill switch shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the kill switch shot" shown vpn_shot_shown
  [[ ${3:-} != row ]] || expect_poll "the section draws the kill switch row" true vpn_shot_read window KillSwitch vpn-kill-switch visible
  scrolled="$(vpn_shot_end)" || { fail "the VPN pane end is unreadable"; return; }
  [[ $scrolled == moved || $scrolled == fits ]] || fail "the VPN pane end is unreadable: $scrolled"
  park_pointer
  vpn_shot_record "vpn-$2-pane-kill-$1" "$2"
  take "vpn-$2-pane-kill-$1"
  expect "the VPN System window closes after the kill switch shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  [[ ${3:-} != row ]] || expect_poll "the flyout draws the kill switch row" true vpn_shot_read panel KillSwitch vpn-kill-switch visible
  scrolled="$(ipc smoke scrollTo panel vgs.vpn 100000)" || { fail "the VPN flyout end is unreadable"; return; }
  [[ $scrolled == \[* ]] || fail "the VPN flyout end is unreadable: $scrolled"
  park_pointer
  take "vpn-$2-dropdown-kill-$1"
  expect "the VPN flyout hides after the kill switch shot" ok ipc shell hide panel vgs.vpn
}

# vpn_kill_shots MODE: the kill switch row with the step not set up, then
# set up and off, on, a failed status read, on with Allow local network,
# naming a profile the root half cannot use, on and naming a profile
# with no rule in place, and the block holding (vpn_kill_holding). The
# state file and the status line are planted; rows/vpn.sh holds the
# writes and the arm wait.
vpn_kill_shots() { # MODE
  expect_poll "the kill switch step reads not set up" '"setup"' vpn_kill_read step
  vpn_kill_take setup "$1" row

  devices_vpn_kill_tree ready
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  tree_rescan "a scan probes the kill switch step set up"
  expect_poll "the kill switch step reads set up" '"ready"' vpn_kill_read step
  expect_poll "no state file reads off" '"off"' vpn_kill_read mode
  vpn_kill_take off "$1" row

  vpn_kill_plant "$vpn_shot_home" block 1794203888 "state=passing reason=tunnel-up blocked=0 tunnel=wg-home profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" passing
  vpn_kill_take on "$1" row

  device_reply vgs-kill-switch 1 "" status
  expect "VPN reads a failed status read" ok ipc vgs.vpn invoke refresh ""
  expect_poll "the row reads the status unreachable" '"unreachable"' vpn_kill_read status
  vpn_kill_take unknown "$1" row

  vpn_kill_plant "$vpn_shot_home" block-lan 1794203888 "state=passing reason=tunnel-up blocked=0 tunnel=wg-home profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" passing
  vpn_kill_take lan "$1" row

  vpn_kill_plant "$vpn_shot_office" block 0 "state=unavailable reason=profile-not-wireguard blocked=12 tunnel= profile=$vpn_shot_office peers=" unavailable
  vpn_kill_take unsupported "$1" row

  vpn_kill_plant "$vpn_shot_home" block 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" off
  vpn_kill_take disarmed "$1" row
  vpn_kill_holding "$1"
  devices_vpn_kill_tree needed
  tree_rescan "a scan probes the kill switch step not set up again"
  expect_poll "the kill switch step reads not set up again" '"setup"' vpn_kill_read step
}

# vpn_kill_holding MODE: the block holding for Home tunnel after
# NetworkManager dropped it: the file names it with the switch on, the
# stand-in lists it off and the status line says holding. A tree with the
# blocked-traffic notice draws it at the top of the section and the
# flyout, and its Turn VPN off clears the file's profile; on a tree whose
# off writes autoconnect no it then asks for the down, which finds
# nothing active (D135), and on an earlier tree it runs no nmcli. A tree
# without the notice takes the same frames, the before side of their
# pair. The kill switch row in that state follows, at the ends of
# the section and the flyout, the held row expanded (vpn_kill_heldrow),
# then the bar with no other alert, at rest
# and with its tooltip, and the plugin's Details page with its Connection
# reading. Travel L2TP's failure from the password shots is forgotten
# first, as an editor handoff forgets it, so no alert outranks the drop.
# Last, the block holding for a profile no longer listed.
vpn_kill_holding() { # MODE
  local list downs notice="" dot=""
  tree_has shell/plugins/vgs.vpn/VpnBody.qml 'objectName: "vpn-blocked"' && notice=vpn-blocked
  tree_has shell/plugins/vgs.vpn/Widget.qml "stateDot: widget.view.stateDot" && dot=danger
  expect "VPN forgets Travel L2TP's failure for the holding shots" ok ipc vgs.vpn invoke refresh "$vpn_shot_travel"
  expect_poll "Travel L2TP reads no failure" "" vpn_shot_failure "$vpn_shot_travel"
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect):' "$repo/scripts/fixtures/vpn/list.txt" | sed "s/:$vpn_shot_home:wireguard:activated\$/:$vpn_shot_home:wireguard:/")" || { fail "the VPN stand-in list is unreadable"; return; }
  device_reply nmcli 0 "$list" -t -f NAME,UUID,TYPE,STATE connection show
  vpn_kill_plant "$vpn_shot_home" block 0 "state=holding reason=tunnel-down blocked=214 tunnel= profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" holding
  expect_poll "Home tunnel reads dropped" '"off"' vpn_shot_state "$vpn_shot_home"
  vpn_kill_top holding "$1" "$notice"
  vpn_kill_take holding-row "$1" row
  vpn_kill_heldrow "$1"

  expect_poll "the VPN widget shows no alert for the drop" '["shield-off", false]' vpn_shot_icon
  [[ -z $dot ]] || expect_poll "the VPN widget carries the danger dot" '"danger"' ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem stateDot
  park_pointer
  take "vpn-$1-bar-held"
  hover_widget "the pointer rests on the VPN widget while the block holds" vgs.vpn || return
  expect_poll "the VPN tooltip opens while the block holds" true tooltip_opened vgs.vpn
  take_posed "vpn-$1-bar-held-tooltip"
  park_pointer
  expect_poll "the VPN tooltip closes" false tooltip_opened vgs.vpn
  expect "Settings opens on VPN's page while the block holds" ok ipc shell summon window vgs.settings '{"plugin":"vgs.vpn"}'
  expect_poll "the VPN page is shown while the block holds" '"vgs.vpn"' settings_page
  page_details
  park_pointer
  take "vpn-$1-details-held"
  expect "the Settings window closes after the Details shot" ok ipc shell hide window vgs.settings
  if [[ -n $notice ]]; then
    downs="$(vpn_kill_downs)" || { fail "the nmcli stand-in's calls are unreadable"; return; }
    if tree_has shell/plugins/vgs.vpn/VpnLogic.js "function downOutcome"; then
      device_reply nmcli 0 "" connection modify uuid "$vpn_shot_home" connection.autoconnect no
      device_reply nmcli 10 "" connection down uuid "$vpn_shot_home"
      downs="$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1]) + [["connection", "down", "uuid", sys.argv[2]]]))' "$downs" "$vpn_shot_home")"
    fi
    expect "Turn VPN off asks for the dropped profile's disconnect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-down\",\"id\":\"$vpn_shot_home\"}"
    expect_poll "the disconnect clears the file's profile" "$(vpn_kill_text "" block 0)" vpn_kill_file
    expect_poll "the disconnect ends" null vpn_shot_in_flight
    expect "the disconnect of a dropped profile runs the downs its tree plans" "$downs" vpn_kill_downs
  fi
  vpn_kill_plant "$vpn_shot_unlisted" block 0 "state=holding reason=tunnel-down blocked=3 tunnel= profile=$vpn_shot_unlisted peers=203.0.113.10:51820,[2001:db8::2]:51820" holding
  vpn_kill_top unlisted "$1" "$notice"
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads Home tunnel connected after the holding shot" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads connected after the holding shot" '"activated"' vpn_shot_state "$vpn_shot_home"
}

# vpn_kill_heldrow MODE: Home tunnel's row expanded while the block holds
# for it, at the top of the section and the flyout, then collapsed again.
# A tree with Reconnect draws it in that row.
vpn_kill_heldrow() { # MODE
  local reconnect=false
  tree_has shell/plugins/vgs.vpn/ProfileRow.qml '"vpn-reconnect:"' && reconnect=true
  expect "VPN's pane summons for the held row shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the held row shot" shown vpn_shot_shown
  vpn_shot_expand window "window:System Settings" "Home tunnel" "$vpn_shot_home" true || return
  [[ $reconnect == false ]] || expect_poll "the section's held row offers Reconnect" true vpn_shot_read window RowAction "vpn-reconnect:$vpn_shot_home" visible
  expect "the VPN pane shows its list heading for the held row" shown vpn_shot_top
  park_pointer
  take "vpn-$1-pane-kill-heldrow"
  vpn_shot_expand window "window:System Settings" "Home tunnel" "$vpn_shot_home" false
  expect "the VPN System window closes after the held row shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout for the held row" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" true || return
  [[ $reconnect == false ]] || expect_poll "the flyout's held row offers Reconnect" true vpn_shot_read panel RowAction "vpn-reconnect:$vpn_shot_home" visible
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  park_pointer
  take "vpn-$1-dropdown-kill-heldrow"
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  expect "the VPN flyout hides after the held row shot" ok ipc shell hide panel vgs.vpn
}

vpn_kill_downs() { device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin) if c[:2] == ["connection", "down"]]))'; }

# vpn_kill_plant MEANT MODE PORTAL LINE STATE: the state file and the
# status line planted, read by the service until the row reads STATE.
vpn_kill_plant() { # MEANT MODE PORTAL LINE STATE
  vpn_kill_text "$1" "$2" "$3" | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
  vpn_kill_status "$4"
  expect "VPN reads the planted kill switch" ok ipc vgs.vpn invoke refresh ""
  expect_poll "the row reads mode $2" "\"$2\"" vpn_kill_read mode
  expect_poll "the row reads the table $5" "\"$5\"" vpn_kill_read status
}

# vpn_kill_problem_shots MODE: the profiles with the switch on, where a
# profile that is not WireGuard says why it cannot connect, and the
# problem line a connect behind the kill switch leaves, at the top of the
# section and the flyout, at one step on every tree: Home tunnel off and
# the step's world set up. With every
# status read failing, a tree with the kill switch says it could not
# check; with the table never arming and the rollback's write refused, by
# a state directory made read-only once the connect's write landed, it
# says it could not clear the profile; with the units disabled while it
# waits, the fresh probe reads the step needed and the line points to Set
# up. With Home tunnel meant on and off, the switch turned on with the
# table never arming leaves the switch's own failure line on the row. A
# tree without it connects through the nmcli stand-in, which then lists
# Home tunnel connected, the before side of each pair.
vpn_kill_problem_shots() { # MODE
  local kill=false arm=false list unit
  tree_has shell/plugins/vgs.vpn/VpnBody.qml "KillSwitch {" && kill=true
  tree_has shell/plugins/vgs.vpn/VpnLogic.js "function switchArm(" && arm=true
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect):' "$repo/scripts/fixtures/vpn/list.txt" | sed "s/:$vpn_shot_home:wireguard:activated\$/:$vpn_shot_home:wireguard:/")" || { fail "the VPN stand-in list is unreadable"; return; }
  device_reply nmcli 0 "Connection successfully activated" connection up uuid "$vpn_shot_home"
  devices_vpn_kill_tree ready
  tree_rescan "a scan probes the kill switch step for the problem shots"
  [[ $kill == false ]] || expect_poll "the kill switch step reads set up for the problem shots" '"ready"' vpn_kill_read step
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  vpn_kill_home_off "the WireGuard-only shot" "$list"
  [[ $kill == false ]] || expect_poll "the row reads the switch on" '"block"' vpn_kill_read mode
  vpn_kill_top wireguard-only "$1"

  vpn_kill_home_off "the no-status-read connect" "$list"
  device_reply vgs-kill-switch 1 "" status
  expect "Home tunnel is asked to connect with no status read" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "the connect with no status read ends" null vpn_shot_in_flight
  vpn_kill_home_connected "$kill"
  vpn_kill_top unchecked "$1"

  vpn_kill_home_off "the no-rule connect" "$list"
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  expect "Home tunnel is asked to connect with no rule arming" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  if [[ $kill == true ]]; then
    expect_poll "the connect's write names Home tunnel" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    chmod 0555 -- "$devices_vpn_kill_root/vpn"
  fi
  expect_poll "the connect with no rule arming ends" null vpn_shot_in_flight
  chmod 0755 -- "$devices_vpn_kill_root/vpn"
  vpn_kill_home_connected "$kill"
  vpn_kill_top unrestored "$1"
  # After the next poll the row makes no second claim: Home tunnel is not
  # connected, so it draws no line, neither a hint nor a danger line.
  if [[ $kill == true ]]; then
    expect "VPN's pane summons to read the row after a poll" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
    expect_poll "VPN's pane is mounted to read the row" shown vpn_shot_shown
    expect_poll "the grace after the rollback ends" false vpn_kill_read settling
    expect_poll "after a poll the row draws no line beside the problem" '["", ""]' vpn_kill_lines window
    expect "the VPN System window closes after the row read" ok ipc shell hide window vgs.system
  fi

  # The switch turned on with Home tunnel meant on and off, and the table
  # never arming, as when the sync service cannot start: a tree with the
  # switch's arm wait draws the failure under the switch once the wait
  # ends; an earlier tree draws the row with no line at the same step.
  if [[ $kill == true ]]; then
    vpn_kill_text "$vpn_shot_home" off 0 | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
    vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
    expect "VPN reads Home tunnel meant on with the switch off" ok ipc vgs.vpn invoke refresh ""
    expect_poll "the row reads the switch off before the failed arm" '"off"' vpn_kill_read mode
    expect "the switch's IPC turns the kill switch on with no table arming" ok ipc vgs.vpn invoke kill-switch block
    expect_poll "the switch's write names Home tunnel with the switch on" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    expect_poll "the switch's change ends" false vpn_kill_read busy
    [[ $arm == false ]] || expect_poll "the row reads the failed arm" true vpn_kill_failed
    vpn_kill_take unarmed "$1" row
  else
    vpn_kill_take unarmed "$1"
  fi

  vpn_kill_home_off "the units' failure" "$list"
  expect "Home tunnel is asked to connect while the units fail" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  if [[ $kill == true ]]; then
    expect_poll "the connect's write names Home tunnel before the units fail" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    for unit in vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch.service; do
      device_reply systemctl 1 "" is-enabled --quiet "$unit"
    done
  fi
  expect_poll "the connect while the units fail ends" null vpn_shot_in_flight
  [[ $kill == false ]] || expect_poll "the fresh probe reads the step needed" '"setup"' vpn_kill_read step
  vpn_kill_home_connected "$kill"
  vpn_kill_top again "$1"

  vpn_shot_plant || fail "the VPN stand-in profiles are unreadable"
  expect "VPN reads Home tunnel connected again" ok ipc vgs.vpn invoke refresh ""
  devices_vpn_kill_tree needed
  tree_rescan "a scan probes the kill switch step after the problem shots"
}

# vpn_kill_home_off LABEL LIST: the state file on with no profile named,
# and LIST, the stand-in profiles with Home tunnel off, read.
vpn_kill_home_off() { # LABEL LIST
  vpn_kill_text "" block 0 | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
  device_reply nmcli 0 "$2" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads Home tunnel off for $1" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads off for $1" '"off"' vpn_shot_state "$vpn_shot_home"
}

# vpn_kill_home_connected KILL: on a tree without the kill switch, where
# the connect ran, the stand-in lists Home tunnel connected, as
# NetworkManager would after it.
vpn_kill_home_connected() { # KILL
  [[ $1 == false ]] || return 0
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads Home tunnel connected after the connect" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads connected after the connect" '"activated"' vpn_shot_state "$vpn_shot_home"
}

# vpn_kill_lines HOST: the kill switch row's hint and danger line as drawn.
vpn_kill_lines() { # HOST
  local hint error
  hint="$(vpn_shot_read "$1" Field vpn-kill-switch-field hint)" || return 1
  error="$(vpn_shot_read "$1" Field vpn-kill-switch-field error)" || return 1
  printf '[%s, %s]\n' "$hint" "$error"
}

# vpn_kill_top NAME MODE: the top of the VPN section, revealed at its
# list heading, and of the flyout, where the problem line sits.
# vpn_kill_top NAME MODE [NOTICE]: the top of the section and the flyout;
# NOTICE names a Callout each must draw.
vpn_kill_top() { # NAME MODE [NOTICE]
  expect "VPN's pane summons for the problem shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the problem shot" shown vpn_shot_shown
  expect "the VPN pane shows its list heading" shown vpn_shot_top
  [[ -z ${3:-} ]] || expect_poll "the section draws $3" true vpn_shot_read window Callout "$3" visible
  park_pointer
  vpn_shot_record "vpn-$2-pane-kill-$1" "$2"
  take "vpn-$2-pane-kill-$1"
  expect "the VPN System window closes after the problem shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  [[ -z ${3:-} ]] || expect_poll "the flyout draws $3" true vpn_shot_read panel Callout "$3" visible
  park_pointer
  take "vpn-$2-dropdown-kill-$1"
  expect "the VPN flyout hides after the problem shot" ok ipc shell hide panel vgs.vpn
}

vpn_shot_portal_event() { python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"; }

vpn_shot_portal_wifi() { # up|down
  python3 - "unix:path=$rt_dir/system-bus" "$1" <<'PYVPNLINK'
import sys

import dbus

manager = "/org/freedesktop/NetworkManager"
device = manager + "/Devices/wlan0"
name = "vpn_shot_portal"
nm = "org.freedesktop.NetworkManager"
bus = dbus.bus.BusConnection(sys.argv[1])
root = dbus.Interface(bus.get_object(nm, "/org/freedesktop"), "org.freedesktop.DBus.Mock")
if sys.argv[2] == "up":
    profile = root.AddWiFiConnection(device, name, "VGS Smoke Wi-Fi", "wpa-psk")
    root.AddActiveConnection([device], profile, manager + "/AccessPoint/ap0", name, dbus.UInt32(2))
else:
    root.RemoveActiveConnection(device, manager + "/ActiveConnection/" + name)
    profile = bus.get_object(nm, manager + "/Settings/" + name)
    dbus.Interface(profile, nm + ".Settings.Connection").Delete()
print("ok")
PYVPNLINK
}

vpn_shot_portal_list() { # WIFI_STATE
  local details
  details="$(awk -v uuid="$vpn_shot_home" 'BEGIN { RS = "" } index($0, "connection.uuid:" uuid "\n") == 1' "$repo/scripts/fixtures/vpn/details.txt")" || return 1
  [[ -n $details ]] || { fail "the paused VPN shot's Home tunnel details are unreadable"; return 1; }
  device_reply nmcli 0 "Home tunnel:$vpn_shot_home:wireguard:"$'\n'"VGS Smoke Wi-Fi:$vpn_shot_wifi:802-11-wireless:$1" \
    -t -f NAME,UUID,TYPE,STATE connection show
  device_reply nmcli 0 "$details" -t -f connection.uuid,vpn.service-type,vpn.data,wireguard.peers connection show uuid "$vpn_shot_home"
}

# Use the same System pane and framing for the state before and after.
# The older pane reads a planted managed pause, while the current pane's
# NordVPN pause goes through its command runner and two connectivity reads.
vpn_shot_portal() { # MODE
  tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function pausedProfile(' || return 0
  local name="vpn-$1-pane-paused" provider=managed box origin crop
  local check=(--wait 10 networking connectivity check)
  vpn_shot_portal_list "" || return 1
  expect "VPN reads one profile for its paused shot" ok ipc vgs.vpn invoke refresh ""
  expect_poll "the paused shot lists only Home tunnel" 1 vpn_shot_status count
  devices_vpn_kill_tree ready
  tree_rescan "the kill switch step is set up for the paused shot"
  if tree_has shell/plugins/vgs.vpn/manifest.json '"nordvpn"'; then
    provider=nord
    [[ $(command_placement nordvpn "$shim/nordvpn") == first ]] || {
      fail "the paused shot's shell does not resolve the NordVPN stand-in"
      return 1
    }
    vpn_kill_plant "" off 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" off
    device_reply nordvpn 0 'NordVPN Version 6.1.1 (outdated)' --version
    device_reply nordvpn 0 'Status: Connected' status
    device_reply nordvpn 0 'Kill Switch: disabled' settings
    vpn_shot_wait_reply nordvpn vpn-shot-pause 0 'Connection paused for 5m.' pause 5m
    tree_rescan "VPN finds the NordVPN stand-in for the paused shot"
    device_reply nmcli 0 limited "${check[@]}"
    expect "the paused shot has no full connectivity before joining" ok vpn_shot_portal_event limited
    vpn_shot_portal_list activated || return 1
    expect "a new Wi-Fi connection starts the paused shot" ok vpn_shot_portal_wifi up
    expect "VPN reads that Wi-Fi profile as active" ok ipc vgs.vpn invoke refresh ""
    expect_poll "the app's five-minute pause was requested" waiting vpn_shot_portal_waiting
    device_reply nmcli 0 portal "${check[@]}"
    # The app's status change belongs to the end of the scene. Hold any
    # background status read until the fixture's owner cancels the pause.
    vpn_shot_wait_reply nordvpn vpn-shot-cancel 0 'Status: Disconnected' status
    expect "the paused shot's sign-in network appears" ok vpn_shot_portal_event portal
    : >"$devices_dir/vpn-shot-pause"
    expect_poll "the app stays paused on a confirmed portal" '"paused"' vpn_shot_status portal
  else
    vpn_kill_plant "$vpn_shot_home" block "$((EPOCHSECONDS + 300))" \
      "state=holding reason=portal-open blocked=0 tunnel=wg-home profile=$vpn_shot_home peers=203.0.113.10:51820" holding
  fi

  expect "VPN's pane summons for its paused shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for its paused shot" shown vpn_shot_shown
  if [[ $provider == nord ]]; then
    expect_poll "the paused line is drawn in the VPN section" true vpn_shot_read window Callout vpn-problem visible
    [[ $(vpn_shot_status portal) == '"paused"' ]] || { fail "the app is no longer paused"; return 1; }
  else
    expect_poll "Home tunnel is drawn as paused in the VPN section" paused vpn_shot_row_key "$vpn_shot_home"
    [[ $(vpn_shot_row_key "$vpn_shot_home") == paused ]] || { fail "Home tunnel is no longer paused"; return 1; }
  fi
  expect_poll "the paused shot has the list heading" shown vpn_shot_top
  expect "the VPN section scrolls to its first row" 0 ipc smoke setViewY window vgs.system "$vpn_shot_heading" 0
  box="$(ipc smoke viewHolding window vgs.system "$vpn_shot_heading")" || return 1
  origin="$(surface_box "window:System Settings")" || return 1
  crop="$(py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin)["box"]; ox,oy,*_=json.loads(sys.argv[1]); print(json.dumps([ox+x,oy+y,w,h]))' "$origin" <<<"$box")" || return 1
  record_item "$name" "$crop"
  vpn_shot_record "$name" "$1"
  take "$name"
  if [[ $provider == nord ]]; then
    [[ $(vpn_shot_status portal) == '"paused"' ]] || { fail "the app's pause ended during its shot"; return 1; }
  fi
  expect "the VPN System window closes after its paused shot" ok ipc shell hide window vgs.system

  if [[ $provider == nord ]]; then
    device_reply nordvpn 0 'Status: Disconnected' status
    : >"$devices_dir/vpn-shot-cancel"
    expect "the paused shot's owner cancels the pause" ok vpn_shot_portal_event full
    expect_poll "the paused shot's app settles" '"idle"' vpn_shot_status portal
    expect "the paused shot switches off connectivity checks" ok vpn_shot_portal_event checks-off
    expect "the paused shot leaves the private Wi-Fi" ok vpn_shot_portal_wifi down
    device_reply_clear nordvpn
    rm -f -- "${devices_dir:?}"/vpn-shot-{pause,cancel}{,.waiting}
  fi
}

vpn_shot_portal_waiting() { if [[ -f $devices_dir/vpn-shot-pause.waiting ]]; then echo waiting; else echo pending; fi; }
vpn_shot_row_key() { vpn_shot_read window ProfileRow "vpn-profile:$1" view | py_reply 'import json,sys; print(json.load(sys.stdin)["key"])'; }

vpn_shot_state() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {"rows": []}; s=next((r["state"] for r in v["rows"] if r["uuid"] == sys.argv[1]), None); print(json.dumps(None if s is None else s or "off"))' "$1"; }

vpn_shot_in_flight() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print(json.dumps((json.load(sys.stdin).get("profiles") or {}).get("action")))'; }

# vpn_shot_dropdown_password MODE: in the open flyout, Travel L2TP's
# switch opens the password prompt over the flyout's Pane; its field
# empty, then holding typed text, then, after a password connect the
# stand-in answers with Unknown reason, the prompt opened again with its
# retry line. Escape closes it.
vpn_shot_dropdown_password() { # MODE
  vpn_shot_switch "$vpn_shot_travel" || { fail "the click on Travel L2TP's flyout switch failed"; return; }
  expect_poll "the switch opens the password prompt in the flyout" true vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
  expect_poll "the flyout prompt's field holds the keys" true vpn_shot_read panel TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-dropdown-password"
  type_keys vpn-shot-typed
  expect_poll "the flyout prompt's field takes the typed text" 14 vpn_shot_read panel TextField vpn-password length
  park_pointer
  take_posed "vpn-$1-dropdown-password-typed"
  device_reply nmcli 4 "$(<"$repo/scripts/fixtures/vpn/up-failed.txt")" connection up uuid "$vpn_shot_travel" passwd-file /dev/stdin
  type_keys -k Return
  expect_poll "the failed password connect leaves Travel L2TP asking again" password-tried vpn_shot_failure "$vpn_shot_travel"
  expect_poll "the failed password connect opens the prompt again" true vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
  expect "the reopened prompt shows its retry line" true vpn_shot_read panel Label vpn-password-retry visible
  expect_poll "the reopened prompt's field holds the keys" true vpn_shot_read panel TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-dropdown-password-retry"
  type_keys -k Escape
  expect_poll "Escape closes the flyout prompt" false vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
}

# vpn_shot_pane_password MODE: a plain connect leaves Travel L2TP needing
# its password again, and its section switch opens the prompt beside it.
vpn_shot_pane_password() { # MODE
  device_reply nmcli 4 "$(<"$repo/scripts/fixtures/vpn/up-secrets-password.txt")" connection up uuid "$vpn_shot_travel"
  expect "Travel L2TP is asked to connect again" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_travel\"}"
  expect_poll "Travel L2TP needs its password again" needs-password vpn_shot_failure "$vpn_shot_travel"
  click_item "scoped:System Settings" window vgs.vpn ProfileRow "Travel L2TP" Switch "" || { fail "the click on Travel L2TP's section switch failed"; return; }
  expect_poll "the switch opens the password prompt in the section" true vpn_shot_read window ConnectPrompt vpn-connect-prompt visible
  expect_poll "the section prompt's field holds the keys" true vpn_shot_read window TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-pane-password"
  type_keys -k Escape
  expect_poll "Escape closes the section prompt" false vpn_shot_read window ConnectPrompt vpn-connect-prompt visible
}

# vpn_shot_switch UUID: one click on the centre of profile UUID's switch
# in the open flyout, found by its objectName, which the probe reads in
# output coordinates for the flyout's popup.
vpn_shot_switch() { # UUID
  local rect x y
  rect="$(ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys; r=[i["box"] for i in json.load(sys.stdin) if i["name"] == sys.argv[1] and i["visible"]]; print(json.dumps(r[0]) if r else "absent")' "vpn-profile-toggle:$1")" || return 1
  [[ $rect == \[* ]] || { echo "vpn_shot_switch: no switch for $1: $rect" >&2; return 1; }
  read -r x y < <(centre_of "$rect") || return 1
  [[ $x != none ]] || return 1
  hover "$((x + 1))" "$y" && click "$x" "$y"
}

# vpn_shot_check: where the tree ships the leak check, Home tunnel's
# Check over the readings of scripts/fixtures/vpn/: its interface from the
# nmcli stand-in, the kill switch's status line, off, from its stand-in,
# a route of each family from replies planted on the ip stand-in, and
# systemd-resolved's settings and the provider's answer from stand-ins
# this scene writes into the shim directory (vpn_shot_readers), so no
# reading reaches the host and no request leaves it. vpn_shot_leak
# removes them.
vpn_shot_check() {
  tree_has shell/plugins/vgs.vpn/VpnLogic.js '"profile-check"' || return 0
  local name
  for name in varlinkctl curl.row; do
    [[ ! -e $shim/$name ]] || { fail "the VPN check's $name stand-in would replace one already in the shim directory"; return 1; }
  done
  device_reply nmcli 0 "$(<"$repo/scripts/fixtures/vpn/link.txt")" -t -f GENERAL.STATE,GENERAL.IP-IFACE connection show uuid "$vpn_shot_home"
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  vpn_shot_readers route-none.txt dns-tunnel.json
  expect "Home tunnel's Check starts" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows its public address" '"198.51.100.7"' vpn_shot_read panel Label "vpn-public:$vpn_shot_home" text
  expect_poll "Home tunnel's check shows DNS in the VPN" '"In the VPN"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
  expect_poll "Home tunnel's check draws no kill switch line while it is off" false vpn_shot_read panel Label "vpn-check-kill:$vpn_shot_home" visible
}

# vpn_shot_readers IPV6 DNS: the ip stand-in's two route answers, IPv4
# through the tunnel and IPv6 from fixture IPV6 (route-none.txt, no route:
# exit 2 with its RTNETLINK line on stderr, the only form routeRead in
# VpnLogic.js reads as no route; or a route's JSON), and the varlinkctl
# and curl stand-ins: DNS from fixture DNS and the provider's answer, each
# call to curl marked in $devices_dir/vpn-shot-curl.
vpn_shot_readers() { # IPV6 DNS
  local fixtures="$repo/scripts/fixtures/vpn"
  device_reply ip 0 "$(<"$fixtures/route-tunnel.json")" -j -4 route get 192.0.2.1
  if [[ $1 == route-none.txt ]]; then device_reply --stderr "$(<"$fixtures/$1")" ip 2 "" -j -6 route get 2001:db8::1
  else device_reply ip 0 "$(<"$fixtures/$1")" -j -6 route get 2001:db8::1; fi
  cat >"$shim/varlinkctl" <<SH
#!/usr/bin/env bash
[[ "\$*" == "--json=short call /run/systemd/resolve/io.systemd.Resolve io.systemd.Resolve.DumpDNSConfiguration {}" ]] && exec cat -- $(printf %q "$fixtures/$2")
echo "vpn-shot: varlinkctl refused \$*" >&2
exit 70
SH
  cat >"$shim/curl.row" <<SH
#!/usr/bin/env bash
: >>$(printf %q "$devices_dir/vpn-shot-curl")
[[ "\${!#}" == https://api.nordvpn.com./v1/helpers/ips/insights ]] && exec cat -- $(printf %q "$fixtures/insights.json")
echo "vpn-shot: curl refused \$*" >&2
exit 70
SH
  chmod 755 "$shim/varlinkctl" "$shim/curl.row"
}

# vpn_shot_leak MODE: where the tree ships the leak check, Home tunnel's
# Check again over an IPv6 route out of the Wi-Fi and the Wi-Fi holding the
# DNS default route beside a tunnel with no DNS server
# (dns-wifi-route.json): IPv6 and DNS leak, and the provider is not asked,
# so the public address reads Not checked with its reason; then over a
# resolv.conf systemd-resolved does not manage.
# The flyout scrolls so the lines and Check show, Check near its bottom.
vpn_shot_leak() { # MODE
  tree_has shell/plugins/vgs.vpn/VpnLogic.js '"profile-check"' || return 0
  local revealed height
  rm -f -- "${devices_dir:?}/vpn-shot-curl"
  vpn_shot_readers route-wlan0.json dns-wifi-route.json
  expect "Home tunnel's Check starts over the leaking readings" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows the DNS leak" '"Leaks"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
  expect_poll "Home tunnel's check shows the IPv6 leak" '"Leaks"' vpn_shot_read panel Label "vpn-ipv6:$vpn_shot_home" text
  expect_poll "Home tunnel's check does not ask for the public address" '"Not checked"' vpn_shot_read panel Label "vpn-public:$vpn_shot_home" text
  expect "the check asked no outside service while lookups can leave" absent vpn_shot_curl_called
  revealed="$(ipc smoke revealText panel vgs.vpn RowAction Check)" || { fail "the VPN flyout's Check is unreadable"; return; }
  height="$(ipc smoke scrollTo panel vgs.vpn "$revealed" | py_reply 'import json,sys; v=json.load(sys.stdin); print(int(v[2]) if type(v) is list and len(v) == 3 else "unreadable")')"
  if [[ $revealed =~ ^[0-9.]+$ && $height =~ ^[0-9]+$ ]]; then
    ipc smoke scrollTo panel vgs.vpn "$(awk -v top="$revealed" -v view="$height" 'BEGIN { y = top - 0.52 * view; print (y < 0 ? 0 : int(y + 0.5)) }')" >/dev/null \
      || fail "the VPN flyout does not scroll to Check"
  else
    fail "the VPN flyout's scroll is unreadable: revealed=$revealed height=$height"
  fi
  expect_poll "the flyout shows Check" true vpn_shot_read panel RowAction "vpn-check-run:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown-leak"
  # Over a resolver file systemd-resolved does not manage, both listed
  # servers and resolved's scopes use the tunnel.
  vpn_shot_readers route-none.txt dns-foreign.json
  if tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function dnsServerRoutes('; then
    device_reply ip 0 "$(<"$repo/scripts/fixtures/vpn/route-tunnel.json")" -j -4 route get 10.20.0.1
    device_reply ip 0 "$(<"$repo/scripts/fixtures/vpn/route-tunnel.json")" -j -6 route get 2001:db8::53
  fi
  expect "Home tunnel's Check starts over a resolv.conf resolved does not manage" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows IPv6 not used" '"Not used"' vpn_shot_read panel Label "vpn-ipv6:$vpn_shot_home" text
  if tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function dnsServerRoutes('; then
    expect_poll "Home tunnel's check shows DNS in the VPN with listed servers" '"In the VPN"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
    expect_poll "Home tunnel's check shows the exit location" '"Amsterdam, Netherlands"' vpn_shot_read panel Label "vpn-place:$vpn_shot_home" text
    expect "the check asked the VPN provider for the exit location" called vpn_shot_curl_called
  else
    expect_poll "Home tunnel's check could not check DNS" '"Could not check"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
    expect "the check asked no outside service while lookups are unknown" absent vpn_shot_curl_called
  fi
  expect_poll "the flyout shows Check" true vpn_shot_read panel RowAction "vpn-check-run:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown-dns-foreign"
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  device_reply_clear ip
  rm -f -- "${shim:?}/varlinkctl" "${shim:?}/curl.row" "${devices_dir:?}/vpn-shot-curl"
}

vpn_shot_curl_called() { [[ -e $devices_dir/vpn-shot-curl ]] && echo called || echo absent; }

# vpn_shot_held_reply MARKER STATUS STDOUT ARGV...: device_reply whose
# answer waits for STATE/MARKER (stand-in.py's "wait"), so the call stays
# in flight until the scene writes the marker.
vpn_shot_held_reply() { vpn_shot_wait_reply nmcli "$@"; }
vpn_shot_wait_reply() { # COMMAND MARKER STATUS STDOUT ARGV...
  python3 - "$devices_dir/replies/$1.json" "${@:2}" <<'PY'
import json, os, sys
path, marker, status, stdout, argv = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5:]
rows = json.load(open(path)) if os.path.exists(path) else []
rows = [row for row in rows if row["argv"] != argv]
rows.append({"argv": argv, "stdout": stdout + "\n", "status": status, "wait": marker})
with open(path + ".next", "w") as out:
    json.dump(rows, out)
os.replace(path + ".next", path)
PY
}

# vpn_shot_expand HOST LOOKUP_SURFACE NAME UUID OPEN: the profile row NAME
# clicked until its Disclosure reads OPEN; a row already there is left.
vpn_shot_expand() {
  local lookup=("$1" vgs.vpn "$disclosure_row" "$3")
  [[ -n $2 ]] && lookup=("$2" "${lookup[@]}")
  [[ $(vpn_shot_read "$1" ProfileRow "vpn-profile:$4" expanded) == "$5" ]] && return 0
  click_item "${lookup[@]}" || { fail "the click on $3 failed"; return 1; }
  expect_poll "$3 reads expanded=$5" "$5" vpn_shot_read "$1" ProfileRow "vpn-profile:$4" expanded
}

vpn_shot_blocked() { vpn_shot_read "$1" Switch "vpn-profile-toggle:$2" disabledReason | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin) != ""))'; } # HOST UUID

vpn_shot_rows() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); print("unpublished" if v is None else json.dumps([[r["name"], r["state"], r["service"] or r["type"], r["server"], r["address"], r["failure"]] for r in v["rows"]]))'; }

vpn_shot_failure() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {"rows": []}; print(next((r["failure"] for r in v["rows"] if r["uuid"] == sys.argv[1]), "absent"))' "$1"; }

vpn_shot_action() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {}; print(json.dumps([v.get("action"), v.get("problem")]))'; }

vpn_shot_icon() {
  local icon spinning
  icon="$(ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem iconName)" || return 1
  spinning="$(ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem spinning)" || return 1
  printf '[%s, %s]\n' "$icon" "$spinning"
}

vpn_shot_focus() { ipc smoke activeFocusItem window vgs.vpn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }

vpn_shot_deletes() { device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin) if c[:2] == ["connection", "delete"]]))'; }

vpn_shot_top() { ipc smoke revealText window vgs.system SectionHeader "$vpn_shot_heading" | py_reply 'import json,sys; value=json.load(sys.stdin); print("shown" if type(value) in (int,float) else value)'; }

vpn_shot_end() { ipc smoke revealText window vgs.system Field "$vpn_shot_poll" | py_reply 'import json,sys; value=json.load(sys.stdin); print(("moved" if value > 0 else "fits") if type(value) in (int,float) else value)'; }

vpn_shot_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.vpn
}

vpn_shot_shown() {
  ipc_visibility shown hidden smoke instanceGeometry window vgs.vpn
}
