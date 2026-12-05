# Sourced by scripts/sandbox-shots.sh.

scene_vpn-nord_ships() { ships_plugin vgs.system vgs.vpn && [[ -f $tree/shell/plugins/vgs.vpn/NordSection.qml ]]; }
scene_vpn-nord_plan() { need_setup vpn-nord && scene_use vpn; }

# Both revisions use the same fixture. Only the before side may use the
# older manual-only picker, as observed from the running VPN service.
scene_vpn-nord() { # MODE
  local mode="$1" fixtures="$repo/scripts/fixtures/vpn" kept="$sandbox/vpn-nord-shot-curl"
  local curl_owned=false scanner_owned=false vpn_enabled=false settings_open=false panel_open=false status=0 automatic=true
  devices_ready vpn-nord-shot || return 0
  vpn_nord_shot_capture || status=$?
  if [[ $panel_open == true ]]; then ipc shell hide panel vgs.vpn >/dev/null || status=1; fi
  if [[ $settings_open == true ]]; then ipc shell hide window vgs.system >/dev/null || status=1; fi
  if [[ $vpn_enabled == true ]]; then ipc shell setPluginEnabled vgs.vpn false >/dev/null || status=1; fi
  if [[ -e $kept || -L $kept ]]; then mv -T -- "$kept" "$shim/curl" || status=1
  elif [[ $curl_owned == true ]]; then rm -f -- "${shim:?}/curl" || status=1
  fi
  if [[ $curl_owned == true ]]; then device_reply_clear curl || status=1; fi
  device_reply_clear nmcli || status=1
  if [[ $scanner_owned == true && -f $vpn_shot_scan_kept ]]; then
    cp -p -- "$vpn_shot_scan_kept" "$repo/bin/vgshell-scan" || status=1
    rm -rf -- "${vpn_shot_plugins:?}" || status=1
    tree_rescan "the scanner releases the Nord shot's plugin directories" || status=1
  fi
  return "$status"
}

vpn_nord_shot_capture() {
  local python list inventory recommendation settings_label observed
  local fetch=(-q --fail --silent --show-error --globoff --proto =https --connect-timeout 5 --max-time 10 --max-filesize 2097152)
  local recommend='https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp'
  vpn_shot_plant nord || { fail "the Nord shot's profiles are unreadable"; return 1; }
  scanner_owned=true
  vpn_shot_scanner || { fail "the Nord shot's plugin directories could not be planted"; return 1; }
  list="$(awk -F: -v home="$vpn_shot_home" -v lab="$vpn_shot_unlisted" -v OFS=: '
    $1 ~ /^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect|Lab tunnel)$/ {
      if ($2 == home) $4 = ""; else if ($2 == lab) $4 = "activated"; print
    }' "$fixtures/list.txt")" || return 1
  device_reply nmcli 0 "$list" -t -f NAME,UUID,TYPE,STATE connection show || return 1
  device_reply nmcli 0 $'GENERAL.STATE:activated\nIP4.ADDRESS[1]:10.30.0.2/24' \
    -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_shot_unlisted" || return 1
  devices_vpn_kill_tree needed
  python="$(command -v python3)" || return 1
  if [[ -e $shim/curl || -L $shim/curl ]]; then mv -T -- "$shim/curl" "$kept" || return 1; fi
  curl_owned=true
  printf '#!/usr/bin/env bash\nexec %q %q curl %q "$@"\n' "$python" "$devices_fixtures/stand-in.py" "$devices_dir" >"$shim/curl" || return 1
  chmod 755 "$shim/curl" || return 1
  device_reply curl 0 "curl fixture" --version || return 1
  device_reply curl 0 "$(<"$fixtures/nord-countries.json")" "${fetch[@]}" https://api.nordvpn.com/v1/servers/countries || return 1
  recommendation="$(cat -- "$fixtures/nord-recommendation-phoenix.json")" || return 1
  inventory="$(python3 -c 'import json,sys
s,=json.load(sys.stdin)
print(json.dumps({"servers":[{"station":s["station"],"ipv6_station":"2001:db8::1","hostname":s["hostname"],
    "location_ids":[loc["id"] for loc in s["locations"]]}],"locations":s["locations"]}))' <<<"$recommendation")" || return 1
  device_reply curl 0 "$inventory" "${fetch[@]}" \
    'https://api.nordvpn.com/v2/servers?limit=20000&fields%5Bstation%5D=1&fields%5Bipv6_station%5D=1&fields%5Bhostname%5D=1&fields%5Blocation_ids%5D=1&fields%5Blocations%5D=1' || return 1
  device_reply curl 0 "$recommendation" "${fetch[@]}" "$recommend&filters%5Bcountry_id%5D=228&limit=1" || return 1
  device_reply curl 0 "$recommendation" "${fetch[@]}" "$recommend&filters%5Bcountry_id%5D=228&filters%5Bcountry_subdivision_id%5D=44&limit=1" || return 1
  expect "VPN enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.vpn true
  vpn_enabled=true
  expect "System enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.system true
  tree_rescan "the Nord picker shots read their command stand-ins"
  expect_poll "Nord's five saved profiles are available" 5 vpn_shot_status count
  if [[ ${baseline_side:-} == before ]]; then
    observed="$(ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print("automatic" if "nordProfile" in json.load(sys.stdin) else "manual")')" || return 1
    case "$observed" in
      automatic) ;;
      manual) automatic=false ;;
      *) fail "the before VPN profile mode is unreadable"; return 1 ;;
    esac
    printf 'sandbox-shots: vpn-nord before profile-mode=%s\n' "$observed"
  fi
  if [[ $automatic == true ]]; then
    expect "Nord's picker shots use Automatic" ok ipc vgs.vpn invoke nord '{"kind":"profile","uuid":"automatic"}'
    settings_label='"Automatic: Lab tunnel"'
  else
    expect "Lab tunnel is designated for Nord's picker shots" ok ipc vgs.vpn invoke nord "{\"kind\":\"profile\",\"uuid\":\"$vpn_shot_unlisted\"}"
    settings_label='"Lab tunnel"'
  fi
  expect "System opens the real VPN section for Nord's picker" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  settings_open=true
  expect_poll "the Nord profile field shows Lab tunnel" "$settings_label" vpn_shot_read window Select vpn-nord-profile currentText
  if [[ $automatic == true ]]; then
    expect_poll "Settings shows the inferred Nord location" true vpn_nord_shot_location window
  fi
  ipc smoke revealText window vgs.system RowAction "Change location" >/dev/null || { fail "the Nord location action is unreadable"; return 1; }
  park_pointer
  vpn_shot_record "vpn-$mode-nord-profile" "$mode"
  take "vpn-$mode-nord-profile"
  click_item "window:System Settings" window vgs.vpn RowAction "Change location" || { fail "the Nord location action could not be pressed"; return 1; }
  expect_poll "Nord's real picker is open" true vpn_shot_read window Dialog vpn-nord-picker visible
  expect_poll "Nord's recorded catalog is ready" ready vpn_nord_shot_phase
  if [[ $automatic == true ]]; then
    expect "United States starts the country list" 228 vpn_nord_shot_first_country
    if [[ ${baseline_side:-} != before ]]; then
      shots_baseline_safety expect_poll "the picker starts on the current country" '"United States"' vpn_shot_read window Select vpn-nord-country currentText
      shots_baseline_safety expect_poll "the picker starts on the current city" '"Phoenix"' vpn_shot_read window Select vpn-nord-city currentText
    fi
    vpn_nord_shot_press vpn-nord-country || { fail "the country field could not be pressed"; return 1; }
    expect_poll "the searchable list opens" true vpn_shot_read window Select vpn-nord-country listOpen
    take "vpn-$mode-nord-country-list"
    type_keys "United Sta" || { fail "the country search could not be typed"; return 1; }
    expect_poll "country search receives the keyboard and leaves United States" '[0]' vpn_shot_read window Select vpn-nord-country searchRows
    take "vpn-$mode-nord-country-search"
    type_keys -k Return || { fail "the filtered country could not be chosen"; return 1; }
    expect_poll "the country recommendation fills Phoenix" '"Phoenix"' vpn_shot_read window Select vpn-nord-city currentText
  else
    vpn_nord_shot_choose "$mode" country 228 country-list || return 1
  fi
  vpn_nord_shot_choose "$mode" region 44 region-list || return
  vpn_nord_shot_choose "$mode" city 8741960 "" || return
  expect_poll "the city choice is ready" true vpn_shot_read window NordSection vpn-nord-section ready
  park_pointer
  vpn_shot_record "vpn-$mode-nord-city" "$mode"
  take "vpn-$mode-nord-city"
  type_keys -k Escape || fail "closing the Nord picker by Escape failed"
  vpn_nord_expect_picker_closed "the Nord picker closes without applying a city" || return 1
  shots_baseline_safety expect_poll "Change location remains visible after Escape" true vpn_shot_read window RowAction vpn-nord-location visible
  shots_baseline_safety expect_poll "focus returns to Change location after Escape" true vpn_shot_read window RowAction vpn-nord-location activeFocus
  expect "System closes before the Nord flyout shot" ok ipc shell hide window vgs.system
  settings_open=false
  click_centre "$(bar_key)" vgs.vpn || { fail "the VPN widget could not be pressed"; return 1; }
  panel_open=true
  expect_poll "the VPN flyout opens" shown vpn_shot_panel
  if [[ $automatic == true ]]; then
    expect_poll "the flyout shows the inferred Nord location" true vpn_nord_shot_location panel
    expect_poll "the flyout offers Change location" true vpn_shot_read panel RowAction vpn-nord-location visible
  else
    expect "the base flyout has no location action" false vpn_shot_read panel RowAction vpn-nord-location visible
  fi
  vpn_shot_record "vpn-$mode-nord-flyout" "$mode"
  take "vpn-$mode-nord-flyout"
  if [[ $automatic == true ]]; then
    expect "Nord's shots leave Automatic selected" ok ipc vgs.vpn invoke nord '{"kind":"profile","uuid":"automatic"}'
  else
    expect "the Nord shot releases its profile designation" ok ipc vgs.vpn invoke nord '{"kind":"profile","uuid":""}'
  fi
}

vpn_nord_picker_closed() { # [BEFORE_RECORD]
  local observed
  observed="$(vpn_shot_read window Dialog vpn-nord-picker visible)" || return 1
  if [[ $observed == absent || ( -n ${1:-} && $observed == false ) ]]; then
    if [[ -n ${1:-} ]]; then printf '%s\n' "$observed" >"$1" || return 1; fi
    echo closed
  else
    printf '%s\n' "$observed"
  fi
}

vpn_nord_expect_picker_closed() { # LABEL
  if [[ ${baseline_side:-} != before ]]; then
    shots_baseline_safety expect_poll "$1" closed vpn_nord_picker_closed
    return
  fi
  local record observed="" status=0
  record="$(mktemp "$sandbox/nord-close.XXXXXX")" || { fail "the before Nord picker close record could not be created"; return 1; }
  # The poll runs the reader in a subshell. Save that same successful
  # observation before it reports closed; never make a second IPC read.
  shots_baseline_safety expect_poll "$1" closed vpn_nord_picker_closed "$record" || status=$?
  IFS= read -r observed <"$record" || observed=""
  rm -f -- "$record" || status=1
  case "$observed" in
    absent|false)
      printf 'sandbox-shots: %s before picker-closed=%s\n' "$scene" "$observed" ||
        { fail "the before Nord picker close observation could not be logged"; return 1; } ;;
    *) fail "the before Nord picker close poll recorded no observation"; return 1 ;;
  esac
  return "$status"
}

vpn_nord_shot_phase() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("nordState"); print(v.get("phase", "unpublished") if isinstance(v,dict) else "unpublished")'; }
vpn_nord_shot_first_country() { vpn_shot_read window Select vpn-nord-country model | py_reply 'import json,sys; rows=json.load(sys.stdin); print(rows[0]["id"] if rows else "absent")'; }
vpn_nord_shot_location() {
  ipc smoke itemValues "$1" vgs.vpn Label visible,text | py_reply 'import json,sys; print(json.dumps(any(r["visible"] and r["text"]=="Phoenix, United States" for r in json.load(sys.stdin))))'
}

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
