# Sourced by scripts/sandbox-shots.sh.

scene_vpn-nord_ships() { ships_plugin vgs.system vgs.vpn && [[ -f $tree/shell/plugins/vgs.vpn/NordSection.qml ]]; }

# Nord's after-only picker shots use the real dialog and its shared Select
# keyboard paths. The public catalog is a recorded reply; no city is applied.
scene_vpn-nord() { # MODE
  local mode="$1" fixtures="$repo/scripts/fixtures/vpn" kept="$sandbox/vpn-nord-shot-curl" had=false python
  devices_ready vpn-nord-shot || return 0
  vpn_shot_plant nord || { fail "the Nord shot's profiles are unreadable"; return; }
  vpn_shot_scanner || { fail "the Nord shot's plugin directories could not be planted"; return; }
  devices_vpn_kill_tree needed
  python="$(command -v python3)" || return 1
  if [[ -e $shim/curl || -L $shim/curl ]]; then mv -T -- "$shim/curl" "$kept"; had=true; fi
  printf '#!/usr/bin/env bash\nexec %q %q curl %q "$@"\n' "$python" "$devices_fixtures/stand-in.py" "$devices_dir" >"$shim/curl"
  chmod 755 "$shim/curl"
  device_reply curl 0 "curl fixture" --version
  device_reply curl 0 "$(<"$fixtures/nord-countries.json")" -q --fail --silent --show-error --globoff --proto =https --connect-timeout 5 --max-time 10 --max-filesize 2097152 https://api.nordvpn.com/v1/servers/countries
  expect "VPN enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.vpn true
  expect "System enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.system true
  tree_rescan "the Nord picker shots read their command stand-ins"
  expect_poll "Nord's five saved profiles are available" 5 vpn_shot_status count
  expect "Lab tunnel is designated for Nord's picker shots" ok ipc vgs.vpn invoke nord "{\"kind\":\"profile\",\"uuid\":\"$vpn_shot_unlisted\"}"
  expect "System opens the real VPN section for Nord's picker" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "the Nord profile field shows Lab tunnel" '"Lab tunnel"' vpn_shot_read window Select vpn-nord-profile currentText
  ipc smoke revealText window vgs.system RowAction "Change location" >/dev/null || { fail "the Nord location action is unreadable"; return; }
  park_pointer
  vpn_shot_record "vpn-$mode-nord-profile" "$mode"
  take "vpn-$mode-nord-profile"
  click_item "window:System Settings" window vgs.vpn RowAction "Change location" || { fail "the Nord location action could not be pressed"; return; }
  expect_poll "Nord's real picker is open" true vpn_shot_read window Dialog vpn-nord-picker visible
  expect_poll "Nord's recorded catalog is ready" ready vpn_nord_shot_phase
  vpn_nord_shot_choose "$mode" country 228 country-list || return
  vpn_nord_shot_choose "$mode" region 44 region-list || return
  vpn_nord_shot_choose "$mode" city 8741960 "" || return
  expect_poll "the city choice is ready" true vpn_shot_read window NordSection vpn-nord-section ready
  park_pointer
  vpn_shot_record "vpn-$mode-nord-city" "$mode"
  take "vpn-$mode-nord-city"
  type_keys -k Escape || fail "closing the Nord picker by Escape failed"
  expect_poll "the Nord picker closes without applying a city" false vpn_shot_read window Dialog vpn-nord-picker visible
  expect "the Nord shot releases its profile designation" ok ipc vgs.vpn invoke nord '{"kind":"profile","uuid":""}'
  expect "System closes after the Nord shots" ok ipc shell hide window vgs.system
  expect "VPN disables after the Nord shots" ok ipc shell setPluginEnabled vgs.vpn false
  if [[ $had == true ]]; then mv -T -- "$kept" "$shim/curl"; else rm -f -- "$shim/curl"; fi
  device_reply_clear curl
  device_reply_clear nmcli
  cp -p -- "$vpn_shot_scan_kept" "$repo/bin/vgshell-scan"
  rm -rf -- "${vpn_shot_plugins:?}"
  tree_rescan "the scanner releases the Nord shot's plugin directories"
}

vpn_nord_shot_phase() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("nordState"); print(v.get("phase", "unpublished") if isinstance(v,dict) else "unpublished")'; }

# The shared field-scoped lookup adds the compositor's window origin and
# waits for the actual Select to report the pointer before one press.
vpn_nord_shot_press() { # NAME
  local field
  case "$1" in
    vpn-nord-country) field="Country" ;;
    vpn-nord-region) field="Region or state" ;;
    vpn-nord-city) field="City" ;;
    *) return 1 ;;
  esac
  click_item "scoped:System Settings" window vgs.vpn Field "$field" Select ""
}

vpn_nord_shot_choose() { # MODE FIELD ID LIST_SHOT
  local name="vpn-nord-$2" choice index label key keys=(-k Home)
  choice="$(vpn_shot_read window Select "$name" model | py_reply 'import json,sys; rows=json.load(sys.stdin); found=[(i,r["name"]) for i,r in enumerate(rows) if r["id"]==int(sys.argv[1])]; print(str(found[0][0])+"\n"+json.dumps(found[0][1]) if len(found)==1 else "absent")' "$3")" || return 1
  [[ -n $choice && $choice != absent ]] || { fail "Nord's $2 fixture choice is absent"; return 1; }
  index="${choice%%$'\n'*}" label="${choice#*$'\n'}"
  vpn_nord_shot_press "$name" || { fail "Nord's $2 field could not be pressed"; return 1; }
  expect_poll "Nord's $2 list opens" true vpn_shot_read window Select "$name" listOpen
  if [[ -n $4 ]]; then park_pointer; take "vpn-$1-nord-$4"; fi
  for ((key=0; key<index; key++)); do keys+=(-k Down); done
  keys+=(-k Return)
  type_keys "${keys[@]}" || { fail "Nord's $2 choice could not be typed"; return 1; }
  expect_poll "Nord's $2 field shows its chosen location" "$label" vpn_shot_read window Select "$name" currentText
}
