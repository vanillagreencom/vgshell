# Sourced by scripts/sandbox-shots.sh.

scene_network_ships() { ships_plugin vgs.system vgs.network; }

scene_network_order() { echo 11; }

# network_shot_held_chrome: the shot chrome word, `clean` only while the
# first probe network_dns_first_begin armed is still held, so take_raw
# refuses a frame whose capture outlived the pre-report reading.
network_shot_held_chrome() {
  local chrome
  chrome="$(shot_chrome_read)" || chrome=unreadable
  if [[ $chrome == clean ]] && ! network_dns_first_phase held; then chrome=released; fi
  printf '%s\n' "$chrome"
}

# revealText returns the new contentY or a state word with the same exit code.
network_shot_dns_reveal() { # TRANSPORT TYPE LABEL
  local reply status=0
  reply="$("$1" smoke revealText window vgs.system "$2" "$3")" || status=$?
  [[ $status == 0 && $reply =~ ^[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$ ]] && return 0
  row_class=operation fail "DNS capture: revealText failed type=$2 label=[$3] reply=[$reply] status=$status"
  return 1
}

# network_shot_dns_pending MODE LABEL: the pre-report frame, which only a
# shell whose core has not yet reported can draw: a fresh shell whose first
# probe the fixture holds (network_dns_first_begin), its frame taken while
# that probe is held, and the same pane read again once the probe completes.
# The caller restores the profile and shell before any other frame.
network_shot_dns_pending() { # MODE LABEL
  local name="network-$1-dns-pending" reading chrome recorded status=0
  if network_dns_first_begin "$sandbox/network-shot-dns-first.log"; then
    if ! reading="$(network_dns_first_wait '["pending", "", -1, true, true]')"; then
      fail "DNS pending: the held first probe selects the shared field: got $reading"
      status=1
    elif ! network_shot_dns_reveal network_dns_first_ipc Field "$2"; then
      status=1
    else
      park_pointer
      if ! chrome="$(clean_shot_chrome)"; then
        fail "shot $name not taken: chrome $chrome"
        status=1
      else
        SHOT_CHROME_READER=network_shot_held_chrome SHOT_CHROME_REQUIRE=clean take_raw "$name"
        recorded="$(tail -n 1 -- "$SHOT_DIR/shots.tsv" 2>/dev/null | cut -f1)" || recorded=""
        [[ $recorded == "$name" ]] || { fail "DNS pending: $name was not recorded while the probe was held"; status=1; }
      fi
    fi
    network_dns_first_complete || status=1
  else
    status=1
  fi
  return "$status"
}

# The crop of items fully inside their own scroll viewport, in output
# coordinates. The probe reports all input boxes in window coordinates.
shot_scroll_crop() { # SURFACE VIEW_JSON WINDOW_BOX...
  local origin
  origin="$(surface_box "$1")" || return
  shift
  python3 -c 'import json,sys
origin, view, *items = map(json.loads, sys.argv[1:])
vx,vy,vw,vh = view["box"]
left = min(x for x,y,w,h in items)
top = min(y for x,y,w,h in items)
right = max(x+w for x,y,w,h in items)
bottom = max(y+h for x,y,w,h in items)
if any(w <= 0 or h <= 0 for x,y,w,h in items) or not (left >= vx-.5 and top >= vy-.5 and right <= vx+vw+.5 and bottom <= vy+vh+.5):
    sys.exit("item boxes outside the measured viewport: " + json.dumps({"view":view["box"],"items":items}))
print(json.dumps([origin[0]+left,origin[1]+top,right-left,bottom-top]))' "$origin" "$@"
}

network_shot_hotspot_fixture() {
  python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"
}

network_shot_hotspot_action() {
  ipc smoke readMatchingDescendant window vgs.network "$action_type" objectName network-hotspot-action "$1"
}

network_shot_hotspot_click() {
  local rect point
  rect="$(ipc smoke namedWindowGeometry window vgs.network "$action_type" network-hotspot-action)" || return 1
  point="$(at_centre "window:System Settings" "$rect")" || return 1
  click $point
}

network_shot_hotspot_frame() {
  ipc smoke revealText window vgs.system Field Hotspot >/dev/null || return 1
  take "network-$1-hotspot-$2"
}

network_shot_hotspot_focus() {
  if [[ $action_type == Switch ]]; then
    expect_poll "Hotspot setup focuses the $1 field" "network-hotspot-$1" ipc smoke networkHotspotFocus
  else
    expect_poll "Hotspot setup focuses the $1 field" true ipc smoke readMatchingDescendant window vgs.network TextField objectName "network-hotspot-$1" activeFocus
  fi
}

network_shot_hotspot_states() {
  local action_type=Button state_property=text off='"Set up"' on='"Stop"'
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-hotspot-dialog"'; then
    action_type=Switch
    state_property=checked
    off=false
    on=true
  fi
  expect_poll "the Hotspot control is available" true network_shot_hotspot_action enabled || return 1
  expect_poll "Hotspot starts off" "$off" network_shot_hotspot_action "$state_property" || return 1
  expect "the mock has no hotspot profile" '[0, false, false, 0, true]' network_shot_hotspot_fixture hotspot-reading || return 1
  network_shot_hotspot_frame "$1" off || return 1
  network_shot_hotspot_click || return 1
  network_shot_hotspot_focus name || return 1
  if [[ $action_type == Button ]]; then
    ipc smoke revealText window vgs.system Field Password >/dev/null || return 1
  fi
  park_pointer
  take_posed "network-$1-hotspot" || return 1
  type_keys 'VGS Smoke Hotspot' && type_keys -k Tab -k Tab || return 1
  network_shot_hotspot_focus password || return 1
  type_keys hotspot-smoke-fixture-password && type_keys -k Return || return 1
  expect_poll "the mock starts the saved hotspot" '[1, true, true, 1, true]' network_shot_hotspot_fixture hotspot-reading || return 1
  if [[ $action_type == Switch ]]; then
    expect_poll "Hotspot setup closes" 0 layer_count vgs:dialog || return 1
  else
    expect_poll "Hotspot setup closes" false ipc smoke readDescendant window vgs.network NetworkBody showHotspot || return 1
  fi
  expect_poll "Hotspot is on" "$on" network_shot_hotspot_action "$state_property" || return 1
  expect_poll "the Hotspot control can stop the profile" true network_shot_hotspot_action enabled || return 1
  network_shot_hotspot_frame "$1" on || return 1
  network_shot_hotspot_click || return 1
  expect_poll "the mock stops the saved hotspot" '[1, true, false, 1, true]' network_shot_hotspot_fixture hotspot-reading || return 1
  expect_poll "Hotspot is off" "$off" network_shot_hotspot_action "$state_property" || return 1
  expect_poll "the Hotspot control is available again" true network_shot_hotspot_action enabled || return 1
  if [[ $action_type == Switch ]]; then
    expect_poll "the saved name appears" '"VGS Smoke Hotspot"' ipc smoke readMatchingDescendant window vgs.network Field label Hotspot hint || return 1
  fi
  network_shot_hotspot_frame "$1" saved-off || return 1
  expect "turn Wi-Fi off" ok ipc vgs.network invoke action '{"kind":"radio"}' || return 1
  expect_poll "Wi-Fi is off" false ipc smoke readMatchingDescendant window vgs.network Switch objectName network-radio checked || return 1
  if [[ $action_type == Switch ]]; then
    expect_poll "Wi-Fi off disables the Hotspot switch" false network_shot_hotspot_action enabled || return 1
  fi
  expect_poll "the Hotspot warning appears" true ipc smoke readMatchingDescendant window vgs.network Label objectName network-hotspot-warning visible || return 1
  network_shot_hotspot_frame "$1" wifi-off
}

network_shot_hotspot() {
  local status=0 before=$failures
  expect "the mock has a station and an AP device" ok network_shot_hotspot_fixture hotspot-prepare || return 1
  [[ $failures == "$before" ]] || return 1
  device_reply iw 0 $'Interface wlan0
	type managed
	wiphy 0' dev wlan0 info
  device_reply iw 0 $'Interface vgs-ap0
	type AP
	wiphy 0' dev vgs-ap0 info
  device_reply iw 0 $'Connected to 00:11:22:33:44:01 (on wlan0)
	freq: 5180.0' dev wlan0 link
  system_status_fixture_set '{"wifi-hotspot":{"state":"ready","reason":"configured"}}' &&
    expect "the hotspot reads the configured card" ok ipc vgs.network invoke refresh "" &&
    network_shot_hotspot_states "$1" || status=1
  if [[ $(ipc smoke readMatchingDescendant window vgs.network Switch objectName network-radio checked) == false ]]; then
    expect "restore Wi-Fi" ok ipc vgs.network invoke action '{"kind":"radio"}' || status=1
    expect_poll "Wi-Fi is on again" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-radio checked || status=1
  fi
  device_reply_clear iw || status=1
  expect "the mock restores the station and removes the hotspot" ok network_shot_hotspot_fixture hotspot-clean || status=1
  network_dns_refresh default || status=1
  [[ $failures == "$before" ]] || status=1
  return "$status"
}

scene_network() { # MODE
  devices_ready network-shot || return 0
  source "$checkout/scripts/smoke/network-dns.sh"
  network_dns_setup
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "the network shot has a saved fake profile" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" prepare
  expect "the network shot has two wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" wired
  device_reply nmcli 0 $'GENERAL.DEVICE:enp10s0\nGENERAL.TYPE:ethernet\nGENERAL.STATE:100 (connected)\nIP4.ADDRESS[1]:192.0.2.10/24\nIP4.GATEWAY:192.0.2.1' -t device show enp10s0
  expect "Network enables for its shot" ok ipc shell setPluginEnabled vgs.network true
  expect "System enables for the network shot" ok ipc shell setPluginEnabled vgs.system true
  expect_poll "the station and Wi-Fi switch are ready before entry" True network_shot_wifi_ready
  expect "Network's pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect_poll "Network's pane is mounted" shown network_shot_shown
  expect_poll "Network's pane reads the saved mock" '[["VGS Smoke Wi-Fi", "Wpa2Psk", true]]' network_shot_names
  park_pointer
  take "network-$1-pane"
  network_shot_network_details "$1" pane window || return
  network_shot_hotspot "$1" || { fail "the hotspot frames did not complete"; return 1; }
  # An older tree names the device's section and row, and its address field,
  # in other words.
  local wifi_section='Wi-Fi device' wifi_row=wlan0 wifi_address='IPv4 address'
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'title: "Wi-Fi options"'; then
    wifi_section='Wi-Fi options' wifi_row='Wi-Fi device' wifi_address='IP4.ADDRESS[1]'
  fi
  expect "the Wi-Fi device details are closed" '""' ipc smoke readDescendant window vgs.network NetworkBody openDetails
  network_shot_wifi_take "$1" closed || return
  click_in 'window:System Settings' window vgs.network "$disclosure_row" "$wifi_row" || fail "the Wi-Fi device did not open"
  expect_poll "the Wi-Fi device details show their fake address" True network_shot_address window
  network_shot_wifi_take "$1" open || return
  click_in 'window:System Settings' window vgs.network "$disclosure_row" "$wifi_row" || fail "the Wi-Fi device did not close"
  expect_poll "the Wi-Fi device details close after the shot" '""' ipc smoke readDescendant window vgs.network NetworkBody openDetails
  local dns_case dns_want dns_state dns_reason dns_previous_hint
  local dns_notice dns_managed dns_before dns_label='DNS provider'
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'label: "Provider"'; then dns_label=Provider; fi
  while IFS='|' read -r dns_case dns_want dns_state dns_reason; do
    if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"'; then
      dns_before=$failures
      if [[ -n $dns_state ]]; then
        if ! dns_previous_hint="$(network_shot_dns_hint "$dns_label")" || [[ $dns_previous_hint != \"*\" ]]; then
          fail "DNS $dns_case: the previous provider hint could not be read"
          continue
        fi
      fi
      network_dns_refresh "$dns_case"
      # Unavailable cases share the field tuple. Wait for the core reason
      # and the mounted field's new hint before positioning the view.
      if [[ -n $dns_state ]]; then
        expect_poll "DNS $dns_case: the core reports $dns_state/$dns_reason" True network_dns_first_completed dns-cloudflare "$dns_state" "$dns_reason"
        expect_poll "DNS $dns_case: the mounted provider shows a new hint" true network_shot_dns_hint_changed "$dns_label" "$dns_previous_hint"
      fi
      expect_poll "DNS $dns_case: the captured probe selects the shared field" "$dns_want" network_dns_reading
      [[ $failures == "$dns_before" ]] || continue
      ipc smoke revealText window vgs.system Field "$dns_label" >/dev/null || fail "DNS $dns_case: the field did not scroll into view"
    else
      # The before revision has no DNS field. Frame the same bottom part
      # of Network, where the field is added above the Bar section.
      ipc smoke revealText window vgs.system Field 'Show icon when not connected' >/dev/null || fail "DNS before: Network's last field did not scroll into view"
    fi
    park_pointer
    take "network-$1-dns-$dns_case"
    # Every probe reading has the same before view, with no DNS field.
    # One observed frame is the baseline for all of its after readings.
    tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"' || break
  done <<'DNSCAPTURES'
default|["default", "default", 2, false, false]
cloudflare|["ready", "cloudflare", 0, false, false]
google|["ready", "google", 1, false, false]
custom|["ready", "custom", 3, false, false]
foreign|["foreign", "", -1, false, true]
partial|["partial", "", -1, false, true]
unknown|["unavailable", "", -1, true, true]|unknown|resolved-inactive
masked|["unavailable", "", -1, true, true]|unknown|resolved-inactive
missing|["unavailable", "", -1, true, true]|unknown|resolved-inactive
stopped-bypass|["unavailable", "", -1, true, true]|unknown|resolved-inactive
bypass|["unavailable", "", -1, true, true]|unknown|resolv-conf-not-stub
denied|["unavailable", "", -1, true, true]|denied|foreign-dropin
absent|["unavailable", "", -1, true, true]|absent|no-profile
nixos-default|["default", "default", 2, false, true]
nixos-foreign|["foreign", "", -1, false, true]
DNSCAPTURES
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"'; then
    # Each of its failures is already counted where it happened.
    network_shot_dns_pending "$1" "$dns_label" || :
    network_dns_first_end || return 1
    expect "DNS choices: Network's pane summons in the restored shell" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
    expect_poll "DNS choices: Network's pane is mounted in the restored shell" shown network_shot_shown
    network_dns_refresh default
    expect_poll "DNS choices: network default is selected" '["default", "default", 2, false, false]' network_dns_reading
    ipc smoke revealText window vgs.system Field "$dns_label" >/dev/null || fail "DNS choices: the field did not scroll into view"
    click_in 'window:System Settings' window vgs.network Select 'Network default' || fail "DNS choices: the list did not open"
    expect_poll "DNS choices: the list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen
    park_pointer
    take_posed "network-$1-dns-choices"
    type_keys -k Escape
    # The default choice on an unmatched reading explains the required
    # next step. Its notice is above the field, so capture it separately.
    # Even a regressed choice reaches only the stand-in terminal.
    terminal_stand_in
    capture_terminal_ready
    # The Linux notices show identical text. Place NixOS guidance between
    # them so each capture follows a visible change.
    for dns_case in foreign nixos-foreign partial; do
      dns_before=$failures
      expect "DNS $dns_case: the notice starts with a fresh pane" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
      network_dns_refresh "$dns_case"
      if [[ $dns_case == *foreign ]]; then dns_want='["foreign", "", -1, false, true]'; else dns_want='["partial", "", -1, false, true]'; fi
      if [[ $dns_case == nixos-foreign ]]; then dns_managed=true; else dns_managed=false; fi
      expect_poll "DNS $dns_case: the notice starts from an unmatched reading" "$dns_want" network_dns_reading
      # Both foreign readings share the field tuple, but choose different guidance.
      expect_poll "DNS $dns_case: the probe reports the matching configuration ownership" "$dns_managed" network_shot_dns_managed
      expect_poll "DNS $dns_case: the guidance is hidden before selection" false network_shot_dns_problem visible
      [[ $failures == "$dns_before" ]] || continue
      network_shot_dns_reveal ipc Field "$dns_label" || continue
      click_in 'window:System Settings' window vgs.network Select '' || fail "DNS $dns_case: the list did not open"
      expect_poll "DNS $dns_case: the notice choice list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen
      type_keys -k Home -k Down -k Down -k Return
      expect_poll "DNS $dns_case: the default choice shows guidance" true network_shot_dns_problem visible
      expect "DNS $dns_case: the notice has the danger tone" '"danger"' network_shot_dns_problem tone
      [[ $failures == "$dns_before" ]] || continue
      # revealText locates a visible item by the words it draws.
      if ! dns_notice="$(network_shot_dns_problem text)" || [[ $dns_notice != \"?*\" ]] ||
         ! dns_notice="$(py_reply 'import json,sys; print(json.load(sys.stdin))' <<<"$dns_notice")"; then
        row_class=operation fail "DNS $dns_case: the shown guidance text could not be read"
        continue
      fi
      network_shot_dns_reveal ipc Callout "$dns_notice" || continue
      park_pointer
      take "network-$1-dns-$dns_case-default-notice"
    done
  fi
  expect "Network's pane resets after DNS shots" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect "The other network form opens" opened network_shot_other_reveal
  expect_poll "the hidden PSK form takes focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
  type_keys 'Hidden office Wi-Fi'
  type_keys -k Tab
  type_keys -k Tab
  type_keys 'network-shot-synthetic-password'
  park_pointer
  take_posed "network-$1-other-psk"
  # Click the existing shared Select; Down chooses Enterprise without a popup.
  click_in 'window:System Settings' window vgs.network Select 'WPA/WPA2 Personal' || fail "the security choice did not open"
  type_keys -k Down -k Return
  expect_poll "the enterprise form is selected" true ipc smoke readDescendant window vgs.network NetworkJoin enterprise
  click_in 'window:System Settings' window vgs.network Select 'PEAP / MSCHAPv2' || fail "the enterprise method choice did not open"
  type_keys -k Down -k Return
  expect "the enterprise shot chooses TTLS" 1 ipc smoke readMatchingDescendant window vgs.network Select objectName network-join-method currentIndex
  type_keys -k Tab
  type_keys 'office.user'
  type_keys -k Tab
  type_keys 'auth.example.com'
  type_keys -k Tab
  type_keys 'network-shot-synthetic-password'
  park_pointer
  take_posed "network-$1-other-enterprise"
  expect "Cancel is revealed after the enterprise shot" scrolled network_shot_cancel_reveal
  click_in 'window:System Settings' window vgs.network Button Cancel || fail "the form did not close after its shot"
  expect_poll "the Other Network shot releases its form" absent ipc smoke readDescendant window vgs.network NetworkJoin result
  expect "enp10s0 scrolls into view" scrolled network_shot_reveal
  click_in "window:System Settings" window vgs.network "$disclosure_row" enp10s0 || fail "the click on enp10s0 failed"
  expect_poll "enp10s0's details draw" True network_shot_details
  park_pointer
  take "network-$1-pane-details"
  expect "the network System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.network || fail "the click on the network widget failed"
  expect_poll "the network widget opens its panel" shown network_shot_panel
  park_pointer
  take "network-$1-dropdown"
  network_shot_network_details "$1" dropdown panel || return
  # The saved profile's activation fails on its password, so the service
  # prompts, as the network row's net_reprompt drives it. A tree from
  # before the prompt's Dialog draws the password field in the list.
  expect "the network shot starts the saved profile" ok ipc vgs.network invoke action '{"kind":"connect","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the network shot's activation is pending" connect network_shot_action
  expect "the network shot's mock refuses the saved password" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" fail
  expect_poll "the network shot's service prompts" True network_shot_prompt
  expect "the network shot's failed activation is removed" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" drop-active
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-prompt"'; then
    expect_poll "the password dialog shows in the dropdown" true ipc smoke readMatchingDescendant panel vgs.network Dialog objectName network-prompt visible
    expect_poll "the password dialog focuses its empty masked field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
  else
    expect_poll "the password field shows in the dropdown's list" true ipc smoke readMatchingDescendant panel vgs.network TextField objectName network-password visible
  fi
  park_pointer
  take_posed "network-$1-dropdown-password"
  expect "the network shot cancels its prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
  expect_poll "the network shot's prompt ends" False network_shot_prompt
  expect "the network panel hides" ok ipc shell hide panel vgs.network
  expect "the network shot forgets its saved fake profile" ok ipc vgs.network invoke action '{"kind":"forget","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the network shot releases its saved fake profile" False network_shot_known
  expect "the network shot removes its wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" unwired
  expect "Network disables after its shot" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl
  network_dns_restore
}

network_shot_cancel_reveal() { ipc smoke revealText window vgs.system Button Cancel | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }

# network_shot_network_details MODE VIEW HOST: the joined network's Details,
# picked from its menu by keyboard, as the view shows it with no scrolling.
# An older tree opens them in the Wi-Fi options section, wherever that lies.
network_shot_network_details() {
  local uuid=f335780d-aa58-419e-89ac-2ec0bc473ed9
  local fields=GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CON-PATH,GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY,IP4.ROUTE,DHCP4.OPTION
  local lease="GENERAL.DEVICE:wlan0
GENERAL.TYPE:wifi
GENERAL.STATE:100 (connected)
GENERAL.CON-PATH:/org/freedesktop/NetworkManager/ActiveConnection/17
GENERAL.CON-UUID:$uuid
IP4.ADDRESS[1]:192.0.2.2/24
IP4.GATEWAY:
IP4.ROUTE[1]:dst = 192.0.2.0/24, nh = 0.0.0.0, mt = 600
IP4.ROUTE[2]:dst = 198.51.100.0/24, nh = 192.0.2.3, mt = 600
DHCP4.OPTION[1]:expiry = 1798000000
DHCP4.OPTION[2]:ip_address = 192.0.2.2
DHCP4.OPTION[3]:rfc3442_classless_static_routes = 198.51.100.0/24 192.0.2.3
DHCP4.OPTION[4]:routers = 192.0.2.1
GENERAL.DEVICE:enp10s0
GENERAL.TYPE:ethernet
GENERAL.STATE:100 (connected)
GENERAL.CON-PATH:/org/freedesktop/NetworkManager/ActiveConnection/18
GENERAL.CON-UUID:72238f35-f325-4209-9620-8044f4085423
IP4.ADDRESS[1]:192.0.2.10/24
IP4.GATEWAY:
GENERAL.DEVICE:enp11s0
GENERAL.TYPE:ethernet
GENERAL.STATE:20 (unavailable)
GENERAL.CON-PATH:
GENERAL.CON-UUID:"
  device_reply nmcli 0 "$lease" -t -f "$fields" device show
  device_reply nmcli 0 $'ipv4.never-default:no\nipv4.ignore-auto-routes:no' -t -f ipv4.never-default,ipv4.ignore-auto-routes connection show uuid "$uuid"
  device_reply nmcli 1 "" -t device show wlan0
  expect "the network shot joins its saved network" ok network_shot_connect
  expect_poll "the $2's network is joined" True network_shot_joined
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-router"'; then
    expect_poll "the $2 offers the ignored router" true ipc smoke readMatchingDescendant "$3" vgs.network Callout objectName network-router visible
    expect "the $2 offers the router action" '"Use it for the internet"' ipc smoke readMatchingDescendant "$3" vgs.network Callout objectName network-router linkText
  fi
  park_pointer
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-router"'; then
    expect_poll "the $2 shows the whole router notice" whole network_shot_router_view "$3" || return 1
  fi
  take "network-$1-$2-ignored-router"
  device_reply nmcli 0 "" -t -f "$fields" device show
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-router"'; then
    expect "the $2 reads the next lease" ok ipc vgs.network invoke action '{"kind":"check-connectivity"}'
    expect_poll "the $2 clears its router offer" false ipc smoke readMatchingDescendant "$3" vgs.network Callout objectName network-router visible
  fi
  if [[ $3 == window ]] && tree_has shell/plugins/vgs.network/NetworkBody.qml 'expanded && radio.visible && radio.enabled'; then
    expect_poll "the pane starts on the Wi-Fi switch" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-radio activeFocus
    network_shot_tab_to_list || { fail "Tab did not reach the Wi-Fi list"; return 1; }
  fi
  rest_pointer || { fail "the pointer did not leave the $2"; return 1; }
  type_keys -k Menu
  expect_poll "the $2's Wi-Fi menu reaches its end" '["Share QR code"]' network_shot_menu_end "$3"
  type_keys -k Up
  expect_poll "the $2's Wi-Fi menu selects Details" '["Details"]' network_shot_menu "$3"
  # As in net_pick_details, only the window hands its keyboard to the menu.
  if [[ $3 == window ]] && tree_has shell/plugins/vgs.network/NetworkBody.qml 'readonly property bool hasKeyboard:'; then
    expect_poll "the $2's open menu has the keyboard" false ipc smoke readDescendant "$3" vgs.network NetworkBody hasKeyboard
  fi
  type_keys -k Return
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-addresses-failed"'; then
    expect_poll "the $2 shows the failed address notice" True network_shot_failed_addresses "$3" Callout objectName network-addresses-failed
  else
    expect_poll "the $2 shows the failed address label" True network_shot_failed_addresses "$3" Label text 'The network addresses could not be read.'
  fi
  park_pointer
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'text: "Back to networks"'; then
    # take clears visual focus. Keep Back's keyboard ring through the retry
    # and give the scroll bar the same five seconds as clean_shot_chrome.
    smoke_poll_bound_ms=5000 expect_poll "only the $2's Back focus ring remains" focus-ring shot_chrome_read
    SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=focus-ring take_raw "network-$1-$2-addresses-failed"
  else
    take "network-$1-$2-addresses-failed"
  fi
  device_reply nmcli 0 $'GENERAL.DEVICE:wlan0\nGENERAL.TYPE:wifi\nGENERAL.HWADDR:02\\:00\\:5E\\:00\\:53\\:01\nGENERAL.STATE:100 (connected)\nGENERAL.CONNECTION:VGS Smoke Wi-Fi\nIP4.ADDRESS[1]:192.0.2.2/24\nIP4.GATEWAY:192.0.2.1\nIP4.DNS[1]:192.0.2.1\nIP4.DNS[2]:192.0.2.53\nIP6.ADDRESS[1]:fe80\\:\\:738c\\:84bc\\:7730\\:97e1/64' -t device show wlan0
  expect "the $2 retries the address read" ok ipc vgs.network invoke details wlan0
  expect_poll "the $2's network details show their fake address" True network_shot_address "$3"
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'text: "Back to networks"'; then
    expect_poll "the $2's Back holds the keyboard in view" '["Button","Back to networks",true,true,true]' ipc smoke focused "$3" vgs.network
    # The dropdown's card grows to the details, which overflow it, and its
    # Pane hides the scroll bar until the card lands (Pane.cardGrowing).
    # The shot chrome reads clean while the bar is hidden, so the capture
    # waits for the landed card; take then waits for the bar to settle.
    if [[ $3 == panel ]]; then
      expect_poll "the dropdown's card lands on its details" false ipc smoke readDescendant panel vgs.network Pane cardGrowing
    fi
  fi
  park_pointer
  take "network-$1-$2-wifi-details"
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'text: "Back to networks"'; then
    type_keys -k Return
    expect_poll "the $2's network details close after the shot" no-section ipc smoke networkDetails "$3"
  elif [[ $3 == window ]]; then
    ipc smoke revealText window vgs.system "$disclosure_row" 'Wi-Fi device' >/dev/null || fail "the older Wi-Fi details did not scroll into view"
    click_in 'window:System Settings' window vgs.network "$disclosure_row" 'Wi-Fi device' || fail "the older Wi-Fi details did not close"
  fi
  expect "the network shot leaves its joined network" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" drop-active
  expect_poll "the $2's network is left" False network_shot_joined
}

# The mock activates the saved profile at once, as a join that succeeded;
# its ActivateConnection holds a profile with no password in Connecting.
network_shot_connect() {
  python3 - "unix:path=$rt_dir/system-bus" <<'PYCONNECT'
import sys

import dbus

manager = "/org/freedesktop/NetworkManager"
bus = dbus.bus.BusConnection(sys.argv[1])
root = dbus.Interface(bus.get_object("org.freedesktop.NetworkManager", "/org/freedesktop"), "org.freedesktop.DBus.Mock")
root.AddActiveConnection([manager + "/Devices/wlan0"], manager + "/Settings/network_saved", manager + "/AccessPoint/ap0", "network_active", dbus.UInt32(2))
print("ok")
PYCONNECT
}

network_shot_joined() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(any(r["connected"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }

network_shot_wifi_ready() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; n=json.load(sys.stdin).get("network",{}); print(bool(n.get("hasWifi") and n.get("writable")))'; }

network_shot_menu() { ipc smoke menus "$1" vgs.network | py_reply 'import json,sys; print(json.dumps([m["current"] for m in json.load(sys.stdin) if m["opened"]]))'; }

# Menu.opened can precede its native keyboard focus; End is idempotent.
network_shot_menu_end() { type_keys -k End; network_shot_menu "$1"; }

# The hotspot switch can be disabled. Wait for each Tab to
# move the keyboard before sending another, stopping on the list scope.
network_shot_tab_to_list() {
  local at before stop poll
  at="$(ipc smoke activeFocusItem window vgs.network)" || return 1
  for ((stop = 0; stop < 8; stop++)); do
    [[ $at == '["QQuickFocusScope",'* ]] && return 0
    before="$at"
    type_keys -k Tab || return 1
    for ((poll = 0; poll < 10; poll++)); do
      at="$(ipc smoke activeFocusItem window vgs.network)" || return 1
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
    [[ $at != "$before" ]] || return 1
  done
  [[ $at == '["QQuickFocusScope",'* ]]
}

network_shot_router_view() {
  local notice box view fade owner=vgs.network
  notice="$(ipc smoke readMatchingDescendant "$1" vgs.network Callout objectName network-router text | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  [[ -n $notice ]] || return 1
  box="$(ipc smoke shownWindowGeometry "$1" vgs.network Callout "$notice")" || return 1
  # The pane's scroll area belongs to System, outside the Network instance.
  if [[ $1 == window ]]; then owner=vgs.system; fi
  view="$(ipc smoke viewHolding "$1" "$owner" "$notice")" || return 1
  fade="$(ipc smoke themeValue scrollArea.fadeHeight)" || return 1
  [[ $box == \[* && $view == \{* ]] || return 1
  python3 -c 'import json,sys
box, view, fade = map(json.loads, sys.argv[1:])
x, y, w, h = box
vx, vy, vw, vh = view["box"]
top = vy + (fade if view["contentY"] > 0 else 0)
bottom = vy + vh - (fade if view["contentY"] + vh < view["contentHeight"] else 0)
whole = w > 0 and h > 0 and vx <= x and x+w <= vx+vw and top <= y and y+h <= bottom
print("whole" if whole else "cut notice=%s view=%s" % (box, view))' "$box" "$view" "$fade"
}

network_shot_failed_addresses() {
  ipc smoke itemValues "$1" vgs.network "$2" "$3,visible" | py_reply 'import json,sys; print(any(r["visible"] and r[sys.argv[1]] == sys.argv[2] for r in json.load(sys.stdin)))' "$3" "$4"
}

network_shot_address() { ipc smoke networkDetails "$1" | py_reply 'import json,sys; s=sys.stdin.read(); d=json.loads(s) if s.startswith("{") else None; print(bool(d) and d["visible"] and any(value == "192.0.2.2/24" for label, value in d["rows"]))'; }

network_shot_wifi_take() { # MODE open|closed
  local name="network-$1-wifi-device-$2" surface='window:System Settings'
  local reveal view crop label
  local -a boxes=()
  # System Settings has separate navigation and content viewports. Reveal
  # the section heading in its own view, then read that view for the crop.
  if ! reveal="$(ipc smoke revealText window vgs.system SectionHeader "$wifi_section")" || [[ ! $reveal =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    fail "shot $name: $wifi_section did not scroll into view: ${reveal:-no reply}"
    return 1
  fi
  view="$(ipc smoke viewHolding window vgs.system "$wifi_section")" || { fail "shot $name: the Wi-Fi viewport was unreadable"; return 1; }
  boxes+=("$(ipc smoke shownWindowGeometry window vgs.network SectionHeader "$wifi_section")") || return 1
  boxes+=("$(ipc smoke shownWindowGeometry window vgs.network "$disclosure_row" "$wifi_row")") || return 1
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'secondaryActions: ['; then
    for label in 'Forget' 'Share QR code'; do
      boxes+=("$(ipc smoke shownWindowGeometry window vgs.network RowAction "$label")") || return 1
    done
  fi
  if [[ $2 == open ]]; then
    boxes+=("$(ipc smoke shownWindowGeometry window vgs.network Field "$wifi_address")") || return 1
  fi
  if [[ $view != \{* ]] || ! crop="$(shot_scroll_crop "$surface" "$view" "${boxes[@]}")"; then
    fail "shot $name: $wifi_section did not fit its viewport"
    return 1
  fi
  record_item "$name" "$crop"
  # At a tall viewport the closed pose can match the Network pane shot.
  # Take a fresh settled frame after verifying the target and its crop.
  if [[ $2 == closed ]]; then shot_last_hash="" take "$name"; else take "$name"; fi
}

network_shot_reveal() { ipc smoke revealText window vgs.system "$disclosure_row" enp10s0 | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }

network_shot_details() { ipc smoke networkDetails window | py_reply 'import json,sys; s=sys.stdin.read(); print(s.startswith("{") and len(json.loads(s)["rows"]) > 0)'; }

network_shot_dns_managed() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["network"]["dns"].get("configurationManaged")))'; }

network_shot_dns_hint() { ipc smoke readMatchingDescendant window vgs.network Field label "$1" hint; }

network_shot_dns_hint_changed() { # LABEL PREVIOUS_HINT
  local hint
  hint="$(network_shot_dns_hint "$1")" || return
  if [[ $hint == \"?*\" && $hint != "$2" ]]; then printf 'true\n'; else printf 'false\n'; fi
}

network_shot_dns_problem() { ipc smoke readMatchingDescendant window vgs.network Callout objectName network-problem "$1"; }

network_shot_action() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["action"]["kind"])'; }

network_shot_prompt() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(bool(json.load(sys.stdin)["network"]["prompt"]))'; }
