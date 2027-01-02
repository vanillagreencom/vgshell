# NetworkManager-only network views against S08's private NM mock. The
# device guard checks the running shell before it reads Networking. The
# existing stand-ins record systemctl/nmcli argv; fixtures/devices/network.py
# extends only the NM mock. Each kind reads its own delivered status.
# No latency budget is measured. Polls use expect_poll's IPC round trip.
# The production reprompt control suppresses the password prompt in a
# sandbox plugin copy. The secret reader's control plants a synthetic log.
# The password prompt's control plants the field in the body, outside the
# dialog, and drops the prompt's reading of its scrolled view, in a sandbox
# plugin copy. Its focus controls, in another copy, drop the hand-off to the
# dialog when it shows and leave the page enabled behind it. The scrim's
# control, in another copy, parents the Scrim back to the body, so it
# leaves the dropdown's header and footer undimmed and a click on the
# Wi-Fi switch turns Wi-Fi off. Hotspot drives the native NM settings and
# active connection methods from both views against a second Wi-Fi device.
# loads: scripts/smoke/rows/device-fakes.sh scripts/smoke/rows/start-order.sh scripts/smoke/rows/overlay-capture.sh -- state another row leaves
# loads: bin/vgshell-scan bin/vgshell-plugin-judge bin/lib/check-manifests.js bin/lib/dbus_wire.py -- a load past a process the row runs, or a copy
# loads: shell/Core/* shell/Hosts/* shell/Commons/AccountDirectories.js shell/Commons/Duration.js shell/Commons/SessionLockState.js shell/Commons/TextList.js shell/Commons/Timestamp.js shell/Commons/Workspaces.qml shell/shell.qml config/shell.json -- a startup file the row observes
# loads: scripts/smoke/fixtures/devices/cups.py scripts/smoke/fixtures/devices/hid-fake.py scripts/smoke/fixtures/devices/hid-world.json scripts/smoke/fixtures/devices/pipewire/pipewire.conf scripts/smoke/fixtures/devices/wireplumber/90-vgs-smoke.conf scripts/smoke/fixtures/devices/world.py -- a fixture a harness function the row calls starts or reads
# loads: scripts/qml_controls.py scripts/qml_source.py shell/plugins/vgs.network/* -- the mutation process reads the private Network copies
set -euo pipefail
expected_errors+=('NetworkBody[.]qml.*(Unable to assign [[]undefined[]] to QString|TypeError: Cannot read property .width. of null)' 'plugins: hidden by a higher-precedence plugin with the same id: vgs[.]network')
devices_ready network || return 0
net_fixture() { python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"; }
net_expect_fixture() { # LABEL ACTION
  local reply status=0
  reply="$(net_fixture "$2" 2>&1)" || status=$?
  if [[ $status -ne 0 || $reply != ok ]]; then
    fail "network: fixture=$2 status=$status $reply"
    return 1
  fi
  ok "$1"
}
net_expect_fixture "the mock has a saved Wi-Fi profile" prepare || return 0
net_saved="$sandbox/network-shell-before.json"
cp -- "$home/.config/vgshell/shell.json" "$net_saved"
# Sharing stands over only the two CLI readers it owns. Every other nmcli
# call still reaches S08's recorded stand-in, never the host command.
net_qr_dir="$sandbox/network-qr"
mkdir -p -- "$net_qr_dir"
cp -- "$repo/scripts/smoke/fixtures/devices/network-qr-tools.py" "$net_qr_dir/nmcli"
cp -- "$repo/scripts/smoke/fixtures/devices/network-qr-tools.py" "$net_qr_dir/qrencode"
net_qr_world() { python3 - "$net_qr_dir/world.json" "$1" <<'PYWORLD'
import hashlib,json,pathlib,sys
payload=b"WIFI:T:WPA;S:VGS Smoke Wi-Fi;P:network-share-fixture-secret;;"
pathlib.Path(sys.argv[1]).write_text(json.dumps({"active":"--", "profiles":[{"uuid":"profile-smoke", "ssid":"VGS Smoke Wi-Fi", "key_management":"wpa-psk", "hidden":"no", "secret_codes":[110,101,116,119,111,114,107,45,115,104,97,114,101,45,102,105,120,116,117,114,101,45,115,101,99,114,101,116]}], "payload_digest":hashlib.sha256(payload).hexdigest(), "hold":sys.argv[2]=="hold"}))
PYWORLD
}
net_qr_world ready
net_join_dir="$sandbox/network-join"
mkdir -p -- "$net_join_dir"
net_join_world() { python3 - "$net_join_dir/world.json" "$1" "$2" <<'PYJOINWORLD'
import hashlib,json,pathlib,sys
secret="network-smoke-joined-secret"
pathlib.Path(sys.argv[1]).write_text(json.dumps({"secret_codes":list(map(ord,secret)), "stdin_digest":hashlib.sha256((sys.argv[2]+":"+secret+"\n").encode()).hexdigest(), "fail":{"up":"refused"} if sys.argv[3]=="refused" else {"up":"failed"}, "hold":"up" if sys.argv[3]=="hold" else None}))
PYJOINWORLD
}
net_join_world 802-11-wireless-security.psk refused
# A details read waits while $net_hold exists, so the row sees its loading state.
net_hold="$sandbox/network-details-hold"
net_connectivity_dir="$sandbox/network-connectivity"
mkdir -p -- "$net_connectivity_dir"
cat >"$net_connectivity_dir/PollObserver.qml" <<'QMLPOLL'
import QtQuick
QtObject {
    property var service: null
    readonly property var timer: service === null ? null : Array.from(service.resources).find(resource => resource.objectName === "network-connectivity-poll") || null
    readonly property var reading: timer === null ? null : ({ interval: timer.interval, running: timer.running })
}
QMLPOLL
cat >"$net_connectivity_dir/check.py" <<'PYNMCHECK'
import pathlib,sys,time
import dbus
address,folder=sys.argv[1:]
root=pathlib.Path(folder)
(root/"ready").touch()
while (root/"hold").exists(): time.sleep(0.05)
if (root/"skip-call").exists():
    print("portal")
else:
    manager=dbus.Interface(dbus.bus.BusConnection(address).get_object("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager"), "org.freedesktop.NetworkManager")
    print({0:"unknown",1:"none",2:"portal",3:"limited",4:"full"}[int(manager.CheckConnectivity())])
PYNMCHECK
net_shim_names=()
net_shim_originals="$(mktemp -d -- "$sandbox/network-shims.XXXXXX")" || return 1
net_qr_seed="$net_shim_originals/qrencode-seed"
net_qr_restored_identity=""
net_dns_fixture_active=false
net_hotspot_fixture_active=false
net_replies_active=false
net_portal_reply_active=false
net_plugin_overlay="$home/.config/vgshell/plugins/vgs.network"
net_plugin_identity=""
net_close_first="$repo/shell/Hosts/SummonPopupCloseFirst.qml"
net_close_first_identity=""
net_close_observer=""
net_motion_theme="$home/.config/vgshell/theme.json"
net_motion_dir=""
net_motion_identity=""
net_motion_published=false

net_copy_plugin() {
  local parent="${net_plugin_overlay%/*}" resolved
  [[ $home == "$sandbox/home" && -z $net_plugin_identity ]] || return 1
  resolved="$(realpath -m -- "$parent")" || return 1
  [[ $resolved == "$parent" ]] || return 1
  mkdir -p -- "$parent" || return 1
  mkdir -- "$net_plugin_overlay" || return 1
  net_plugin_identity="$(stat -c '%d:%i' -- "$net_plugin_overlay")" || return 1
  cp -R -- "$repo/shell/plugins/vgs.network/." "$net_plugin_overlay/"
}

net_drop_plugin_copy() {
  local identity
  [[ -n $net_plugin_identity ]] || return 0
  [[ -d $net_plugin_overlay && ! -L $net_plugin_overlay && -O $net_plugin_overlay ]] || return 1
  identity="$(stat -c '%d:%i' -- "$net_plugin_overlay")" || return 1
  [[ $identity == "$net_plugin_identity" ]] || return 1
  rm -rf -- "${net_plugin_overlay:?}" || return 1
  net_plugin_identity=""
}

net_control() { python3 -B "$repo/scripts/smoke/mutate.py" --network-control "$1" "$sandbox"; }

net_prepare_motion_theme() {
  net_motion_dir="$(mktemp -d -- "${net_motion_theme%/*}/.network-motion.XXXXXX")" || return 1
  if [[ -e $net_motion_theme || -L $net_motion_theme ]]; then
    [[ -f $net_motion_theme && ! -L $net_motion_theme && -O $net_motion_theme ]] || return 1
    cp -p -- "$net_motion_theme" "$net_motion_dir/original" || return 1
  fi
  printf '%s\n' '{"schemaVersion":1,"name":"network-motion","tokens":{"motion":{"scale":4}}}' >"$net_motion_dir/next" || return 1
  net_motion_identity="$(stat -c '%d:%i' -- "$net_motion_dir/next")" || return 1
  mv -T -- "$net_motion_dir/next" "$net_motion_theme" || return 1
  net_motion_published=true
}

net_restore_motion_theme() {
  local identity
  [[ -n $net_motion_dir ]] || return 0
  if [[ $net_motion_published == true ]]; then
    [[ -f $net_motion_theme && ! -L $net_motion_theme && -O $net_motion_theme ]] || return 1
    identity="$(stat -c '%d:%i' -- "$net_motion_theme")" || return 1
    [[ $identity == "$net_motion_identity" ]] || return 1
    if [[ -f $net_motion_dir/original ]]; then
      mv -T -- "$net_motion_dir/original" "$net_motion_theme" || return 1
    else
      rm -- "${net_motion_theme:?}" || return 1
    fi
    net_motion_published=false
  fi
  rm -f -- "${net_motion_dir:?}/next" "${net_motion_dir:?}/original" && rmdir -- "$net_motion_dir" || return 1
  net_motion_dir=""
}

net_release_close_popup() {
  local reply identity status=0
  if [[ -n $net_close_observer ]]; then
    if reply="$(ipc smoke popupDrop "$net_close_observer")" && [[ $reply == ok || $reply == absent ]]; then
      net_close_observer=""
    else
      status=1
    fi
  fi
  if [[ -n $net_close_first_identity ]]; then
    [[ -f $net_close_first && ! -L $net_close_first && -O $net_close_first ]] || return 1
    identity="$(stat -c '%d:%i' -- "$net_close_first")" || return 1
    [[ $identity == "$net_close_first_identity" ]] || return 1
    rm -- "${net_close_first:?}" || return 1
    net_close_first_identity=""
  fi
  return "$status"
}

net_keep_shim() { # NAME
  local target="$shim/$1" saved
  saved="$(sentinel_saved "$target")" || return
  if [[ -e $saved || -L $saved || -e $target.next || -L $target.next || -L $target ]]; then
    fail "network: incoming shim ownership is ambiguous for $1"
    return 1
  fi
  if [[ -e $target ]]; then
    [[ -f $target && -O $target ]] || return 1
    cp -p -- "$target" "$net_shim_originals/$1" || return
  elif [[ $1 != qrencode ]]; then
    fail "network: the harness stand-in for $1 is absent"
    return 1
  fi
  net_shim_names+=("$1")
}

net_restore_shim() { # NAME
  local target="$shim/$1" original="$net_shim_originals/$1" saved identity
  saved="$(sentinel_saved "$target")" || return
  if [[ -L $target || ( -e $target && ( ! -f $target || ! -O $target ) ) ||
        -L $saved || ( -e $saved && ( ! -f $saved || ! -O $saved ) ) ]]; then
    fail "network: shim type changed for $1"
    return 1
  fi
  if [[ -f $saved ]]; then
    if [[ ! -e $original && $1 == qrencode ]]; then
      original="$net_qr_seed"
      net_qr_restored_identity="$(stat -c '%d:%i' -- "$saved")" || return
    fi
    cmp -s -- "$original" "$saved" && sentinel_restore "$target" || return
  fi
  if [[ -f $net_shim_originals/$1 ]]; then
    cmp -s -- "$net_shim_originals/$1" "$target" || return
  elif [[ -e $target ]]; then
    identity="$(stat -c '%d:%i' -- "$target")" || return
    [[ $target -ef $net_qr_seed || $identity == "$net_qr_restored_identity" ]] || return 1
    cmp -s -- "$net_qr_seed" "$target" && unlink -- "$target" || return
  fi
  if grep -Fqx -- "$target" "$sentinels_stood"; then
    fail "network: $1 still appears in sentinel ownership"
    return 1
  fi
  if [[ -e $target.next || -L $target.next ]]; then unlink -- "$target.next" || return; fi
}

net_hotspot_restore() {
  [[ $net_hotspot_fixture_active == true ]] || return 0
  device_reply_clear iw || return 1
  net_expect_fixture "the mock restores the station and removes the hotspot" hotspot-clean || return 1
  net_hotspot_fixture_active=false
}

net_release_inputs() {
  local status=0 name remaining=()
  touch "$devices_dir/network-route-release" || status=1
  rm -f -- "$net_hold" "$net_connectivity_dir/active" "$net_connectivity_dir/hold" || status=1
  net_hotspot_restore || status=1
  if [[ $net_portal_reply_active == true ]]; then
    if device_reply_clear xdg-open; then net_portal_reply_active=false; else status=1; fi
  fi
  if [[ $net_replies_active == true ]]; then
    if device_reply_clear nmcli && device_reply_clear systemctl; then net_replies_active=false; else status=1; fi
  fi
  for name in "${net_shim_names[@]}"; do
    if ! net_restore_shim "$name"; then remaining+=("$name"); status=1; fi
  done
  net_shim_names=("${remaining[@]}")
  return "$status"
}

net_abandon() {
  local status=0
  # A held first probe's shell stops before its plugin copy goes.
  if [[ $net_dns_fixture_active == true ]]; then
    network_dns_restore || return 1
    net_dns_fixture_active=false
  fi
  net_release_close_popup || { fail "network: the close-frame popup could not be released"; status=1; }
  net_restore_motion_theme || { fail "network: the close-frame theme could not be restored"; status=1; }
  net_drop_plugin_copy || { fail "network: the plugin override could not be restored"; status=1; }
  user_config_restore "$net_saved" || status=1
  net_release_inputs || status=1
  return "$status"
}
smoke_row_abandon=(net_abandon)
net_keep_shim nmcli || return 1
net_keep_shim qrencode || return 1
printf '#!/usr/bin/env bash\nif [[ " $* " == *" --get-values "* ]]; then\n  export NETWORK_QR_WORLD=%q NETWORK_QR_CALLS=%q NETWORK_QR_READY=%q\n  exec python3 %q "$@"\nfi\nif [[ " $* " == *" connection add "* || " $* " == *" connection up "* || " $* " == *" connection delete "* ]]; then exec python3 %q %q %q %q "$@"; fi\nif [[ " $* " == *" networking connectivity check "* && -e %q ]]; then exec python3 %q %q %q; fi\nif [[ " $* " == *" device show "* ]]; then while [[ -e %q ]]; do sleep 0.05; done; fi\nexec %q "$@"\n' "$net_qr_dir/world.json" "$net_qr_dir/calls" "$net_qr_dir/ready" "$net_qr_dir/nmcli" "$repo/scripts/smoke/fixtures/devices/network-join-nmcli.py" "$net_join_dir/world.json" "$net_join_dir/calls" "$net_join_dir/ready" "$net_connectivity_dir/active" "$net_connectivity_dir/check.py" "unix:path=$rt_dir/system-bus" "$net_connectivity_dir" "$net_hold" "$(sentinel_saved "$shim/nmcli")" | sentinel_stand_over "$shim/nmcli"
if [[ ! -e $net_shim_originals/qrencode ]]; then
  printf '#!/usr/bin/env bash\nexit 1\n' >"$net_qr_seed"
  ln -T -- "$net_qr_seed" "$shim/qrencode" || return 1
fi
printf '#!/usr/bin/env bash\nexport NETWORK_QR_WORLD=%q NETWORK_QR_CALLS=%q NETWORK_QR_READY=%q\nexec python3 %q "$@"\n' "$net_qr_dir/world.json" "$net_qr_dir/calls" "$net_qr_dir/ready" "$net_qr_dir/qrencode" | sentinel_stand_over "$shim/qrencode"
net_qr_calls() { python3 - "$net_qr_dir/calls" <<'PYCALLS'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1]);calls=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
print("private" if any(tool=="nmcli" and "--show-secrets" in args for tool,args in calls) else "public")
PYCALLS
}
net_qr_state() { ipc smoke networkShare "$1" | py_reply 'import json,sys; s=sys.stdin.read().strip(); r=json.loads(s) if s.startswith("{") else None; print("ready" if r and r["state"]=="ready" and r["side"]==3 and r["visible"] and r["moduleSize"]>0 and int(r["moduleSize"])==r["moduleSize"] else s)'; }
# Network shares a Wi-Fi QR image. It opens no screen-capture session.
net_qr_owner_count() { ipc smoke readDescendant panel vgs.network NetworkBody shareTarget | py_reply 'import json,sys; s=sys.stdin.read().strip(); print(0 if s=="absent" else int(json.loads(s) is not None))'; }
net_qr_released() {
  expect_poll "$1: Wi-Fi sharing releases its QR owner" 0 net_qr_owner_count
  printf 'network-lifetime: case=%s qrOwners=%s\n' "$1" "$(net_qr_owner_count)"
}
net_qr_encoder_ready() { if [[ -f $net_qr_dir/ready ]]; then echo yes; else echo no; fi; }
net_menu_selection() { ipc smoke menus "${1:-panel}" vgs.network | py_reply 'import json,sys; print(json.dumps([m["current"] for m in json.load(sys.stdin) if m["opened"]]))'; }
# Menu.opened can precede its native keyboard focus. End is idempotent:
# every poll delivers a real key and observes the last action before Enter.
net_menu_end() { type_keys -k End; net_menu_selection "${1:-panel}"; }
# net_pick_details LABEL HOST LAST ROWS [away]: Details from the menu of the
# selected network, by keyboard: LAST is the menu's last entry it can reach,
# and the block draws ROWS. With `away` the pointer rests off every window
# and Return waits until HOST's window reads no keyboard: with the pointer
# over that window it can hold the keyboard while its menu is open, and
# Back then takes the focus with nothing left to take its ring.
net_pick_details() {
  [[ -z ${5:-} ]] || rest_pointer || fail "$1: the pointer did not leave the window"
  type_keys -k Menu
  expect_poll "$1: the Details menu starts at $3" "[\"$3\"]" net_menu_end "$2"
  if [[ $3 != Details ]]; then
    type_keys -k Up
    expect_poll "$1: the Wi-Fi menu selects Details" '["Details"]' net_menu_selection "$2"
  fi
  [[ -z ${5:-} ]] || expect_poll "$1: the open menu has the keyboard" false ipc smoke readDescendant "$2" vgs.network NetworkBody hasKeyboard
  type_keys -k Return
  expect_poll "$1: the network's details draw under plain labels" "{\"visible\":true,\"rows\":[$4]}" ipc smoke networkDetails "$2"
}
# net_open_details LABEL HOST NETWORK LAST ROWS [away]: net_pick_details on
# NETWORK, the selected one, with its details under its row and Back holding
# the keyboard in view with its ring.
net_open_details() {
  net_pick_details "$1" "$2" "$4" "$5" "${6:-}"
  expect_poll "$1: Back holds the keyboard in view" '["Button","Back to networks",true,true,true]' ipc smoke focused "$2" vgs.network
  expect_poll "$1: the details stand under their network's row" under net_details_place "$2" "$3"
}
# net_click_entry TEXT: a click on the entry TEXT of the menu open in System.
# popupItemGeometry answers in System's own frame, since a toplevel does not
# know its place, so the offset click_item adds carries that place.
net_click_entry() {
  local window entry dx dy
  window="$(surface_box 'window:System Settings')" || return 1
  entry="$(ipc smoke popupItemGeometry window vgs.network "" "" MenuItem "$1")" || return 1
  [[ $window == \[* && $entry == \[* ]] || return 1
  read -r dx dy < <(python3 -c 'import json,sys; w,e=map(json.loads,sys.argv[1:]); print(w[0]+e[2]/2, w[1]+e[3]/2)' "$window" "$entry") || return 1
  click_item popup:window vgs.network "" "" MenuItem "$1" "$dx" "$dy"
}
# net_details_place HOST NETWORK: `under` while the details title starts
# within one row's height of the bottom of NETWORK's row, else the two boxes.
net_details_place() {
  local row title
  row="$(ipc smoke shownWindowGeometry "$1" vgs.network DeviceRow "$2")" || return 1
  title="$(ipc smoke shownWindowGeometry "$1" vgs.network Label 'Connection details')" || return 1
  [[ $row == \[* && $title == \[* ]] || { echo "absent row=$row title=$title"; return 0; }
  python3 -c 'import json,sys; r,t=map(json.loads,sys.argv[1:]); gap=t[1]-r[1]-r[3]; print("under" if 0 <= gap < r[3] else "apart row=%s title=%s" % (r,t))' "$row" "$title"
}
net_details_side() { local place; place="$(net_details_place "$@")" || return 1; printf '%s\n' "${place%% *}"; }
# net_row_view HOST NETWORK: `whole` while all of NETWORK's row stands in its
# view, clear of the band that fades at each edge, else `cut` and the boxes.
net_row_view() {
  local row view fade
  row="$(ipc smoke shownWindowGeometry "$1" vgs.network DeviceRow "$2")" || return 1
  view="$(ipc smoke viewHolding "$1" vgs.network "$2")" || return 1
  fade="$(ipc smoke themeValue scrollArea.fadeHeight)" || return 1
  [[ $row == \[* && $view == \{* ]] || return 1
  python3 -c 'import json,sys; r,v,fade=map(json.loads,sys.argv[1:]); box=v["box"]; print("whole" if r[1] >= box[1]+fade and r[1]+r[3] <= box[1]+box[3]-fade else "cut row=%s view=%s" % (r,box))' "$row" "$view" "$fade"
}
net_row_shown() { local shown; shown="$(net_row_view "$@")" || return 1; printf '%s\n' "${shown%% *}"; }
# The Hotspot reveal targets a third of the view, which can leave a
# fractional offset. Qt rounds that offset on relayout (offscreen Network
# pane, Qt 6.12.1), so start on a whole pixel. The saved page loses the
# addresses and can clamp the offset at its new end.
net_scroll_away() {
  local target actual
  target="$(ipc smoke revealText window vgs.system Field Hotspot)" || return 1
  [[ $target =~ ^[0-9]+([.][0-9]+)?$ ]] || return 1
  net_away="${target%%.*}"
  [[ $net_away != 0 ]] || return 1
  actual="$(ipc smoke setViewY window vgs.system 'VGS Smoke Wi-Fi' "$net_away")" || return 1
  [[ $actual == "$net_away" ]] || return 1
  net_scroll_at away || return 1
  net_away_extent="$net_extent"
  [[ $net_y == "$net_away" ]]
}
net_scroll_at() {
  local view position
  view="$(ipc smoke viewHolding window vgs.system 'VGS Smoke Wi-Fi')" || return 1
  net_extent="$(ipc smoke readDescendant window vgs.network NetworkBody recoveryExtent)" || return 1
  printf 'network: scroll %s %s recovery=%s\n' "$1" "$view" "$net_extent"
  [[ $view == \{* ]] || return 1
  position="$(python3 -c 'import json,sys
v=json.loads(sys.argv[1])
y, height, page = (v[k] for k in ("contentY", "height", "contentHeight"))
if any(type(n) not in (int, float) for n in (y, height, page)): sys.exit(1)
if not (0 <= y <= page-height and height > 0): sys.exit(1)
offset = int(sys.argv[2]) + float(sys.argv[3]) - float(sys.argv[4])
print(format(y, ".17g"), format(min(offset, page-height), ".17g"))' "$view" "$net_away" "$net_extent" "${net_away_extent:-$net_extent}")" || return 1
  net_y="${position%% *}"
  net_limit="${position#* }"
}
net_scrolled() {
  net_scroll_at joined >&2 || return 1
  # The offer above the details can come or go. Compare the same page
  # position below it, allowing only its measured height and the end clamp.
  python3 -c 'import sys
y, saved, extent, previous = map(float, sys.argv[1:])
print("kept" if y == saved + extent - previous else "moved")' "$net_y" "$net_saved_y" "$net_extent" "$net_saved_extent"
}
# net_list_height HOST: the Wi-Fi list's height. A state word fails, so two
# absent lists never read as the same height.
net_list_height() {
  local height
  height="$(ipc smoke readMatchingDescendant "$1" vgs.network Section title 'Wi-Fi networks' height)" || return 1
  [[ $height =~ ^[0-9]+([.][0-9]+)?$ ]] || return 1
  printf '%s\n' "$height"
}
# net_address_reply ADDRESS: the details tool answers wlan0 with ADDRESS.
net_address_reply() { device_reply nmcli 0 $'GENERAL.DEVICE:wlan0\nGENERAL.HWADDR:02\\:00\\:5E\\:00\\:53\\:01\nIP4.ADDRESS[1]:'"$1"$'/24\nIP4.GATEWAY:192.0.2.1\nIP4.DNS[1]:192.0.2.1\nIP4.DNS[2]:192.0.2.53\nIP6.ADDRESS[1]:fe80\\:\\:738c\\:84bc\\:7730\\:97e1/64' -t device show wlan0; }
# net_list_end HOST: the selected network after End, which every poll sends
# again, since the closing menu's window can still hold the keyboard.
net_list_end() { type_keys -k End; ipc smoke readDescendant "$1" vgs.network NetworkBody currentKey; }
net_qr_child_stopped() { python3 - "$net_qr_dir/ready" <<'PYSTOP'
import os,pathlib,sys
p=pathlib.Path(sys.argv[1])
if not p.exists():
    print("not-started")
else:
    try: os.kill(int(p.read_text()),0)
    except ProcessLookupError: print("stopped")
    else: print("running")
PYSTOP
}
net_unit() { device_reply systemctl 0 "$1" show --property=LoadState --property=ActiveState NetworkManager.service; }
net_permission() { device_reply nmcli 0 "org.freedesktop.NetworkManager.network-control:$1" -t -f PERMISSION,VALUE general permissions; }
net_state() { ipc smoke readInstance service vgs.network state; }
net_snapshot() { ipc smoke statusValues vgs.network; }
net_prompt() { net_snapshot | py_reply 'import json,sys; print("prompt" if json.load(sys.stdin)["network"]["prompt"] else "none")'; }
net_joined() { net_snapshot | py_reply 'import json,sys; print(any(r["connected"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }
net_known() { net_snapshot | py_reply 'import json,sys; print(any(r["known"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }
net_action() { net_snapshot | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["action"]["kind"])'; }
net_changing() { net_snapshot | py_reply 'import json,sys; print(any(r["changing"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }
net_problem() { ipc smoke readInstance service vgs.network problem; }
net_radio() { net_snapshot | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["wifiEnabled"])'; }
net_shown() {
  ipc_visibility shown hidden smoke instanceGeometry "$1" vgs.network
}
net_rows() { ipc smoke readDescendant "$1" vgs.network NetworkBody rows | py_reply 'import json,sys; print(json.dumps([[r["name"],r["strength"],r["known"],r["connected"]] for r in json.load(sys.stdin)]))'; }
net_header() { ipc smoke paneHeader panel vgs.network | py_reply 'import json,sys
h=json.load(sys.stdin)
if h=="absent":
    print("absent"); raise SystemExit
s=h["switchBox"]; t=h["titleBox"]; g=h["gearBox"]
right = (g[0] - h["inlineGap"]) if g else h["contentRight"]
ok = h["title"] == "Network" and t is not None and s is not None and abs(t[0] - h["contentLeft"]) < 0.5 and abs(s[0] + s[2] - right) < 0.5 and abs(s[1] + s[3] / 2 - h["titleCenterY"]) <= 0.5
print(json.dumps({"placed": ok, "checked": h["switchChecked"], "enabled": h["switchEnabled"]}, sort_keys=True))'; }
net_wifi_field_absent() { ipc smoke itemValues panel vgs.network Field label,visible | py_reply 'import json,sys; print("absent" if all(not (r.get("label") == "Wi-Fi" and r.get("visible")) for r in json.load(sys.stdin)) else "visible")'; }
net_placed() { bar_widget_ids | py_reply 'import json,sys; print(any("vgs.network" in ids for ids in json.load(sys.stdin)))'; }
net_do() { ipc vgs.network invoke action "{\"kind\":\"$1\",\"key\":\"[\\\"wlan0\\\",\\\"VGS Smoke Wi-Fi\\\"]\"}"; }
net_refresh() { ipc vgs.network invoke refresh ""; }
net_widget_click() { rest_pointer && click_centre "$(bar_key)" vgs.network; }

net_hotspot_view() { # HOST TYPE OBJECT PROPERTY
  ipc smoke readMatchingDescendant "$1" vgs.network "$2" objectName "network-hotspot-$3" "$4"
}
net_hotspot_checked() { net_hotspot_view panel Switch toggle checked; }
net_hotspot_has_reason() {
  net_snapshot | py_reply 'import json,sys; print(bool(json.load(sys.stdin).get("network", {}).get("hotspot", {}).get(sys.argv[1])))' "$1"
}
net_hotspot_step() { # STATE REASON
  system_status_fixture_set "{\"wifi-hotspot\":{\"state\":\"$1\",\"reason\":\"$2\"}}" && net_refresh
}
net_hotspot_no_secret() {
  local snapshot
  snapshot="$(net_snapshot)" || return 1
  printf '%s' "$snapshot" | py_reply 'import pathlib,sys
files = (pathlib.Path(p) for p in sys.argv[1:])
entries = [sys.stdin.read(), *(p.read_text(errors="replace") for p in files if p.is_file())]
print("leaked" if any("hotspot-smoke-fixture-password" in entry for entry in entries) else "clean")' \
    "$home/.config/vgshell/shell.json" "$instance_log" "$shell_log" "$sandbox/ipc.log" "$devices_dir/network.log" "$devices_dir/calls/iw.calls"
}
net_hotspot_exercise() {
  expect "the hotspot uses the prepared interface reading" ok net_hotspot_step ready configured
  net_widget_click || { fail "the hotspot flyout did not open"; return 1; }
  expect_poll "the Hotspot switch starts off" false net_hotspot_checked
  expect_poll "the Hotspot switch can open Settings" true net_hotspot_view panel Switch toggle enabled
  net_switch_click network-hotspot-toggle || { fail "the Hotspot switch could not be pressed"; return 1; }
  expect_poll "the switch with no saved profile opens the name field" network-hotspot-name ipc smoke networkHotspotFocus || return 1
  expect "opening the Hotspot group without credentials starts nothing" '[0, false, false, 0, true]' net_fixture hotspot-reading
  [[ $(ipc smoke networkHotspotFocus) == network-hotspot-name ]] || return 1
  type_keys -M shift -k Tab -m shift || return 1
  expect_poll "Backtab reaches the name help" network-hotspot-name-help ipc smoke networkHotspotFocus || return 1
  type_keys -k Tab || return 1
  expect_poll "Tab returns to the name field" network-hotspot-name ipc smoke networkHotspotFocus || return 1
  type_keys 'VGS Smoke Hotspot' && type_keys -k Tab || return 1
  expect_poll "Tab reaches the password help" network-hotspot-password-help ipc smoke networkHotspotFocus || return 1
  type_keys -k Tab || return 1
  expect_poll "Tab reaches the masked password field" network-hotspot-password ipc smoke networkHotspotFocus || return 1
  [[ $(ipc smoke networkHotspotFocus) == network-hotspot-password ]] || return 1
  type_keys hotspot-smoke-fixture-password || return 1
  type_keys -k Return || { fail "the Hotspot form could not be submitted"; return 1; }
  expect_poll "settings saves and activates one WPA2 AP profile with shared IPv4 on the station channel" '[1, true, true, 1, true]' net_fixture hotspot-reading
  expect_poll "the settings switch reads the active hotspot" true net_hotspot_view window Switch action checked
  expect_poll "the Hotspot dialog closes on submission" 0 layer_count vgs:dialog
  expect "the Hotspot password stays out of status, configuration, command records and logs" clean net_hotspot_no_secret

  net_widget_click || { fail "the hotspot flyout did not reopen"; return 1; }
  expect_poll "the flyout reads the hotspot started in settings" true net_hotspot_checked
  net_switch_click network-hotspot-toggle || { fail "the active Hotspot switch could not be pressed"; return 1; }
  expect_poll "the switch stops only the hotspot profile" '[1, true, false, 1, true]' net_fixture hotspot-reading
  expect_poll "the switch reads the stopped hotspot" false net_hotspot_checked
  expect_poll "the stopped Hotspot switch can use the saved credentials" true net_hotspot_view panel Switch toggle enabled
  net_switch_click network-hotspot-toggle || { fail "the saved Hotspot switch could not be pressed"; return 1; }
  expect_poll "the switch starts the same saved profile" '[1, true, true, 2, true]' net_fixture hotspot-reading
  expect_poll "the switch reads the restarted hotspot" true net_hotspot_checked
  net_expect_fixture "NetworkManager stops the hotspot outside the shell" hotspot-drop || return 1
  expect_poll "the switch follows an external NetworkManager stop" false net_hotspot_checked
  expect_poll "the settings switch follows NetworkManager's stop" false net_hotspot_view window Switch action checked
  expect "the hotspot sees a single-radio card" ok net_hotspot_step ready single-radio
  expect_poll "the station drop warning is available before start" True net_hotspot_has_reason warning
  expect_poll "the Settings group shows the station drop warning" true net_hotspot_view window Label warning visible
  expect_poll "the flyout shows the station drop warning" true net_hotspot_view panel Label warning visible
  expect "the hotspot sees active UFW on a single-radio card" ok net_hotspot_step denied single-radio-firewall
  expect_poll "the refusal explains the firewall restriction" True net_hotspot_has_reason disabledReason
  expect_poll "the Settings group shows the firewall restriction" true net_hotspot_view window Label warning visible
  expect_poll "the flyout shows the firewall restriction" true net_hotspot_view panel Label warning visible
  expect_poll "the Settings switch is disabled for the firewall refusal" false net_hotspot_view window Switch action enabled
  expect_poll "the flyout switch is disabled for the firewall refusal" false net_hotspot_view panel Switch toggle enabled
  expect "the firewall refusal keeps the hotspot stopped" '[1, true, false, 2, true]' net_fixture hotspot-reading
}
# The password prompt of the view HOST holds: whether its dialog shows,
# whether the dialog names the prompted network, and its top in the body.
net_dialog() { ipc smoke readMatchingDescendant "$1" vgs.network Dialog objectName network-prompt visible; }
net_dialog_names() { ipc smoke readMatchingDescendant "$1" vgs.network DisplayedText objectName network-prompt-name text | py_reply 'import json,sys; print("VGS Smoke Wi-Fi" in json.load(sys.stdin))'; }
net_reason_matches() {
  local reason
  reason="$(ipc smoke readMatchingDescendant "$1" vgs.network DisplayedText objectName network-prompt-reason text)" || return 1
  net_snapshot | py_reply 'import json,sys; problem=json.load(sys.stdin)["network"]["problem"]; print("same" if problem and json.loads(sys.argv[1])==problem else "different")' "$reason"
}
net_saved_reason() { expect "$1: the dialog draws the service failure reason" same net_reason_matches panel; }
net_hint_suppressed() { expect "$1: the list hint is hidden under the dialog" false ipc smoke readMatchingDescendant panel vgs.network Callout objectName network-problem visible; }
# net_dialog_focus HOST: [whether the dialog holds the focus, whether the
# body holds it].
net_dialog_focus() { printf '[%s, %s]\n' "$(ipc smoke activeFocusWithin "$1" vgs.network Dialog)" "$(ipc smoke activeFocusIn "$1" vgs.network)"; }
net_dialog_y() { ipc smoke itemValues "$1" vgs.network Dialog objectName,y | py_reply 'import json,sys; print(next(r["y"] for r in json.load(sys.stdin) if r["objectName"]=="network-prompt"))'; }
# net_dropdown_click READER TYPE TEXT: one real click on the centre of the
# dropdown item the probe's READER, itemGeometry or labelledGeometry, finds.
net_dropdown_click() {
  local rect x y
  rect="$(ipc smoke "$1" panel vgs.network "$2" "$3")" || return 1
  [[ $rect == \[* ]] || { echo "net_dropdown_click: no $2 $3: $rect" >&2; return 1; }
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x + w / 2), int(y + h / 2))' "$rect") || return 1
  hover "$((x + 1))" "$y" && click "$x" "$y"
}
net_dropdown_button() { net_dropdown_click itemGeometry Button "$1"; }
# net_switch_click NAME: press the dropdown's header switch whose objectName
# is NAME; Hotspot and Wi-Fi are both Switches with no text of their own.
net_switch_click() { net_dropdown_click namedGeometry Switch "$1"; }
# net_scrim_covers: `covers` while the shown Scrim's box is the dropdown
# Surface's, its header and footer included, else `partial` with both boxes.
net_scrim_covers() { ipc smoke descendantGeometry panel vgs.network | py_reply 'import json,sys
items=json.load(sys.stdin); box=lambda t: next((i["box"] for i in items if i["type"]==t and i["visible"]), None)
print("covers" if box("Scrim") is not None and box("Scrim")==box("Surface") else "partial scrim=%s surface=%s" % (box("Scrim"), box("Surface")))'; }
# net_scrim_click LABEL CLICK ARGS...: Tab moves the dialog's focus to
# Cancel, then a real click on that dropdown control lands on the scrim,
# which hands the focus back to the field: the click arrived, and the
# control under it changed nothing and took no focus.
net_scrim_click() {
  type_keys -k Tab
  expect_poll "$1: Tab moves the focus to Cancel" '{"masked":true,"length":7,"focused":false}' ipc smoke networkField panel
  "${@:2}" || fail "$1: the click failed"
  expect_poll "$1: the scrim hands the focus back to the field" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
  expect "$1: the dialog keeps the focus" '[true, true]' net_dialog_focus panel
  expect "$1: Wi-Fi stays on" True net_radio
  expect "$1: no radio action starts" idle net_action
  expect "$1: the dropdown stays open" shown net_shown panel
}
# net_reprompt LABEL: the saved profile's activation fails on its password,
# so the service prompts, and the failed activation is removed.
net_reprompt() {
  expect "$1: the saved profile starts" ok net_do connect
  expect_poll "$1: the activation is pending" connect net_action
  net_expect_fixture "$1: the mock refuses the saved password" fail || return 1
  expect_poll "$1: the service prompts" prompt net_prompt
  net_expect_fixture "$1: the failed activation is removed" drop-active || return 1
}
# The QR view can be gone before the popup window gets the keyboard back.
# A focused item alone is insufficient while the menu still owns the keys.
net_share_keyboard() {
  [[ $(ipc smoke readDescendant panel vgs.network NetworkBody hasKeyboard) == true ]] &&
    [[ $(ipc smoke activeFocusWithin panel vgs.network NetworkBody) == true ]] &&
    [[ $(ipc smoke readDescendant panel vgs.network NetworkBody currentKey) == '"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"' ]] &&
    echo ready
}
# net_share_prompt LABEL: in the dropdown, whose list holds the keyboard,
# Share QR code opens, the saved profile's password fails behind it, and
# Close QR code closes Share over the prompt that waited.
net_share_prompt() {
  expect_poll "$1: the saved network holds the keyboard" ready net_share_keyboard || return 1
  type_keys -k Menu
  expect_poll "$1: the sharing menu opens" true ipc smoke readDescendant panel vgs.network Menu opened
  expect_poll "$1: the sharing menu selects Share QR code" '["Share QR code"]' net_menu_end
  type_keys -k Return
  expect_poll "$1: Share opens" ready net_qr_state panel
  net_reprompt "$1" || return 1
  expect "$1: the prompt waits behind Share" false net_dialog panel
  type_keys -k Return
  expect_poll "$1: Close QR code closes Share" closed ipc smoke networkShare panel
  expect_poll "$1: the prompt that waited opens its dialog" true net_dialog panel
}
# net_search_click: one real click on the System sidebar's search, found by
# the query it holds. The password field holds typed text first, so no
# empty field reads as an empty query.
net_search_click() {
  local query
  query="$(ipc smoke readDescendant window vgs.system Sidebar query | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  click_in 'window:System Settings' window vgs.system TextField "$query"
}
# net_tab_to_body: Tab from the focused System search, one stop at a time,
# until a stop inside the network body holds the focus. Each Tab waits up
# to 2 s, polled every 0.2 s, for the body to take the focus before the
# next one, over at most six stops; 1 when none reaches the body. The
# System window's scroll areas take Tab stops before the pane.
net_tab_to_body() {
  local stop poll
  for ((stop = 0; stop < 6; stop++)); do
    type_keys -k Tab || return 1
    for ((poll = 0; poll < 10; poll++)); do
      [[ $(ipc smoke activeFocusIn window vgs.network) == true ]] && return 0
      sleep 0.2
    done
  done
  return 1
}
# The enabled hotspot controls between Wi-Fi and the list vary with setup.
net_tab_to_list() {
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
# A short nested System window gives the prompt a page that really scrolls,
# even when hiding the list's reason line lets the normal window fit it.
net_follow_size() { window_of 'System Settings' size | py_reply 'import json,sys; s=sys.stdin.read().strip(); r=json.loads(s) if s.startswith("[") else []; print(json.dumps(r[0]) if r else "unreadable")'; }
net_follow_overflow() { ipc smoke viewHolding window vgs.system Cancel | py_reply 'import json,sys; s=sys.stdin.read().strip(); r=json.loads(s) if s.startswith("{") else {}; print("yes" if r.get("contentHeight",0)>r.get("height",0)>0 else "no")'; }
net_follow_shorten() {
  local layout
  layout="$(window_of 'System Settings' address size | py_reply 'import json,sys; s=sys.stdin.read().strip(); r=json.loads(s) if s.startswith("[") else []; print("%s %s %s" % (r[0],r[1][0],r[1][1]) if len(r)==2 else "unreadable")')" || return 1
  read -r net_follow_address net_follow_width net_follow_height <<<"$layout"
  [[ $net_follow_address =~ ^0x[[:xdigit:]]+$ && $net_follow_width =~ ^[0-9]+$ && $net_follow_height =~ ^[0-9]+$ ]] || return 1
  net_follow_short_height=$((net_follow_height / 2))
  expect "the scroll check shortens the nested System window" ok hypr dispatch "hl.dsp.window.resize({ x = $net_follow_width, y = $net_follow_short_height, relative = false, window = \"address:$net_follow_address\" })"
  expect_poll "the shorter System window reads back its size" "[$net_follow_width, $net_follow_short_height]" net_follow_size
  expect_poll "the prompt's page has real overflow" yes net_follow_overflow
}
net_follow_restore() {
  expect "the scroll check restores the nested System window" ok hypr dispatch "hl.dsp.window.resize({ x = $net_follow_width, y = $net_follow_height, relative = false, window = \"address:$net_follow_address\" })"
  expect_poll "System reads back its original size" "[$net_follow_width, $net_follow_height]" net_follow_size
}
# net_dialog_follows HOST: the dialog follows a measured increase in the
# page's scroll. Its enabled title first moves to the view's top third,
# then Cancel moves there. The disabled page behind it takes no focus.
net_dialog_follows() {
  local before after prior scrolled
  ipc smoke revealText "$1" vgs.system DisplayedText 'Wi-Fi password' >/dev/null || return 1
  before="$(net_dialog_y "$1")" || return 1
  prior="$(ipc smoke viewHolding "$1" vgs.system Cancel | py_reply 'import json,sys; s=sys.stdin.read().strip(); r=json.loads(s) if s.startswith("{") else {}; print(r.get("contentY","unreadable"))')" || return 1
  scrolled="$(ipc smoke revealText "$1" vgs.system Button Cancel)" || return 1
  after="$(net_dialog_y "$1")" || return 1
  python3 -c 'import sys; b,a,p,s=sys.argv[1:]; moved=all(v.replace(".","",1).isdigit() for v in (b,a,p,s)) and float(s)>float(p); result="follows" if moved and float(a)>float(b) else "fixed" if moved else "unscrolled"; print(result if result=="follows" else "%s before=%s after=%s prior=%s scrolled=%s" % (result,b,a,p,s))' "$before" "$after" "$prior" "$scrolled"
}
net_replies_active=true
net_unit $'LoadState=loaded\nActiveState=active'
net_permission yes
net_route_argv=(-t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CON-PATH,GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY,IP4.ROUTE,DHCP4.OPTION device show)
net_route_reply() { device_reply nmcli 0 "$1" "${net_route_argv[@]}"; }
net_route_reply ""
source "$repo/scripts/smoke/network-dns.sh"
net_dns_fixture_active=true
network_dns_setup
rescan "the private sharing commands are discovered"
expect "Network enables over the private mock" ok ipc shell setPluginEnabled vgs.network true
expect_poll "Network's service is built" True record_exists vgs.network
# start-order already enabled the service before these command replies existed.
# Refresh its real probes and observe their results rather than rebuilding it.
expect "Network refreshes the planted backend replies" ok net_refresh
expect_poll "Network observes the running private service" '"running"' ipc smoke readInstance service vgs.network serviceState
expect_poll "Network observes the allowed private permission" '"allowed"' ipc smoke readInstance service vgs.network access
expect_poll "Network publishes disconnected state" '"offline"' net_state
expect_poll "Network's widget reads the shared state" '"Not connected"' ipc smoke readDescendant "$(bar_key)" vgs.network BarItem tooltip
expect_poll "Network's widget is placed" True net_placed
expect "System enables for the network pane" ok ipc shell setPluginEnabled vgs.system true
expect "the network pane opens in System" ok ipc shell summon window vgs.system '{"pane":"vgs.network","source":"smoke"}'
expect_poll "Network's pane is mounted" shown net_shown window
net_recovery_read() {
  ipc smoke readInstance service vgs.network dnsSteps | py_reply 'import json,sys; step=json.load(sys.stdin).get("vpn-kill-switch", {}); print(step.get("reason","unread"))'
}
net_recovery_visibility() { # HOST
  local connectivity button hint
  connectivity="$(net_snapshot | py_reply 'import json,sys; network=json.load(sys.stdin)["network"]; print("offline" if network["state"]=="offline" else network["connectivity"])')" || return 1
  button="$(ipc smoke readMatchingDescendant "$1" vgs.network Button objectName vpn-kill-switch-off visible)" || return 1
  hint="$(ipc smoke readMatchingDescendant "$1" vgs.network Label text 'If the VPN kill switch blocks your internet, turn it off here.' visible)" || return 1
  printf '%s %s %s\n' "$connectivity" "$button" "$hint"
}
net_recovery_step() { # STATE REASON CONNECTIVITY VISIBLE
  system_status_fixture_set "{\"vpn-kill-switch\":{\"state\":\"$1\",\"reason\":\"$2\"}}" || return 1
  expect "Network refreshes $2" ok net_refresh
  expect_poll "Network reads $2" "$2" net_recovery_read
  expect_poll "recovery visibility for $2 with $3 connectivity" "$3 $4 $4" net_recovery_visibility window
}
expect "the VPN service is absent" False record_exists vgs.vpn
net_recovery_step needed never-set-up offline false
net_recovery_step unknown setup-unreadable offline true
net_recovery_step needed not-set-up offline true
net_recovery_step ready granted offline true
click_item 'window:System Settings' window vgs.network Button 'Turn off the VPN kill switch' || fail "the recovery button could not be pressed"
expect_poll "Network asks before releasing protection" true ipc smoke readMatchingDescendant window vgs.network Dialog objectName vpn-kill-switch-confirm visible
expect_poll "Cancel takes focus first" '["Button","Cancel"]' ipc smoke activeFocusItem window vgs.network
type_keys -k Escape || fail "the release question could not be canceled"
expect_poll "Network closes the question" false ipc smoke readMatchingDescendant window vgs.network Dialog objectName vpn-kill-switch-confirm visible
network_dns_refresh default
expect "the pane receives its payload" '{"source":"smoke"}' ipc smoke readInstance window vgs.network payload
expect_poll "the pane owns one scan lease" '{"leases":1,"device":"wlan0","scanning":true}' ipc smoke networkScan

# The saved network's menu writes the mock device while details stay closed.
net_wifi_autojoin() { net_snapshot | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["network"]["wifiAutoconnect"]))'; }
net_wifi_autojoin_click() {
  click_item 'scoped:System Settings' window vgs.network DeviceRow 'VGS Smoke Wi-Fi' IconButton 'More actions' || return 1
  expect_poll "the saved network menu opens" '[null]' net_menu_selection window || return 1
  net_click_entry 'Auto-join networks'
}
if net_autojoin="$(net_wifi_autojoin)" && [[ $net_autojoin == true || $net_autojoin == false ]]; then
  if [[ $net_autojoin == true ]]; then net_inverted=false; else net_inverted=true; fi
  ipc smoke revealText window vgs.system DeviceRow 'VGS Smoke Wi-Fi' >/dev/null || fail "The saved network did not scroll into view"
  expect "the device has no duplicate Auto-join switch" false ipc smoke readMatchingDescendant window vgs.network Switch objectName network-autojoin visible
  net_wifi_autojoin_click || fail "The saved network menu has no Auto-join action"
  expect_poll "Auto-join writes the Wi-Fi device" "$net_inverted" net_wifi_autojoin
  expect "Auto-join leaves the details closed" '""' ipc smoke readDescendant window vgs.network NetworkBody openDetails
  net_wifi_autojoin_click || fail "the Auto-join setting could not be restored"
  expect_poll "Auto-join is restored" "$net_autojoin" net_wifi_autojoin
else
  fail "the Wi-Fi device did not report its Auto-join setting"
fi

# The table reads the actual core probe -> service status -> shared Select
# path. The terminal stands in for every requested system operation.
net_dns_undo_offer() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; value=json.load(sys.stdin).get("dnsDefault"); print("unreported" if value is None else value.get("action", "inactive"))'; }
net_dns_start_offer() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(str(json.load(sys.stdin)["dnsResolver"].get("action", False)).lower())'; }
net_dns_core_state() { ipc smoke readInstance service vgs.network dnsSteps | py_reply 'import json,sys; print(json.load(sys.stdin)["dns-cloudflare"]["state"])'; }
net_dns_configuration_managed() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(str(json.load(sys.stdin)["network"]["dns"].get("configurationManaged",False)).lower())'; }
while IFS='|' read -r net_dns_case net_dns_want; do
  network_dns_refresh "$net_dns_case"
  expect_poll "DNS $net_dns_case: the probe selects the field and its availability" "$net_dns_want" network_dns_reading
  case "$net_dns_case" in
    cloudflare|google|custom) net_dns_undo_want="$net_dns_case" ;;
    *) net_dns_undo_want=inactive ;;
  esac
  expect_poll "DNS $net_dns_case: undo is offered only for a ready provider" "$net_dns_undo_want" net_dns_undo_offer
  case "$net_dns_case" in nixos-*) net_dns_managed_want=true ;; *) net_dns_managed_want=false ;; esac
  expect_poll "DNS $net_dns_case: configuration ownership follows the core reading" "$net_dns_managed_want" net_dns_configuration_managed
  net_dns_start_want=false
  if [[ $net_dns_case == unknown ]]; then net_dns_start_want=true; fi
  expect_poll "DNS $net_dns_case: only a stopped resolver with its stub link offers a start" "$net_dns_start_want" ipc smoke readMatchingDescendant window vgs.network Button objectName network-dns-start visible
  expect_poll "DNS $net_dns_case: the published action follows the offer" "$net_dns_start_want" net_dns_start_offer
done <<'DNSREADINGS'
default|["default", "default", 2, false, false]
cloudflare|["ready", "cloudflare", 0, false, false]
google|["ready", "google", 1, false, false]
custom|["ready", "custom", 3, false, false]
foreign|["foreign", "", -1, false, true]
partial|["partial", "", -1, false, true]
unknown|["unavailable", "", -1, true, true]
missing|["unavailable", "", -1, true, true]
masked|["unavailable", "", -1, true, true]
stopped-bypass|["unavailable", "", -1, true, true]
bypass|["unavailable", "", -1, true, true]
denied|["unavailable", "", -1, true, true]
absent|["unavailable", "", -1, true, true]
nixos-default|["default", "default", 2, false, true]
nixos-foreign|["foreign", "", -1, false, true]
nixos-unknown|["default", "default", 2, false, true]
DNSREADINGS
terminal_stand_in
terminal_ready "network DNS"
network_dns_refresh unknown
expect_poll "DNS service: the stopped resolver offers a start" true ipc smoke readMatchingDescendant window vgs.network Button objectName network-dns-start visible
forget_record
hold_runs
ipc smoke revealText window vgs.system Button 'Start DNS service' >/dev/null || fail "DNS service: the button did not scroll into view"
click_in 'window:System Settings' window vgs.network Button 'Start DNS service' || fail "DNS service: the button did not open setup"
expect_poll "DNS service: the terminal receives only the service step" "$(core_words core/system 'System setup' org.vgs.tui system apply service-resolved)" recorded
network_dns_set default
release_runs
expect_run_end "DNS service: the attended start ends" core/system
expect_poll "DNS service: the completed terminal refreshes the provider" '["default", "default", 2, false, false]' network_dns_reading
expect "DNS service: the start is gone" false ipc smoke readMatchingDescendant window vgs.network Button objectName network-dns-start visible
expect_poll "DNS service: the action is withdrawn after the terminal closes" false net_dns_start_offer
net_dns_choose() { # CURRENT_TEXT INDEX
  expect "DNS choice: the field scrolls into view" scrolled net_dns_reveal "$1" || return 1
  click_in 'window:System Settings' window vgs.network Select "$1" || return
  expect_poll "DNS choice: the provider list opens before its choice keys" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen || return 1
  type_keys -k Home || return
  local i
  for ((i = 0; i < $2; i++)); do type_keys -k Down || return; done
  type_keys -k Return
}
net_dns_reveal() { ipc smoke revealText window vgs.system Select "$1" | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
# A following Tab acknowledgement proves the preceding keys were handled
# in order. status.act synchronously adds an accepted TUI to pending before
# returning (TuiRunner.start). Holding the stand-in keeps any accepted run
# busy, even before its asynchronous terminal record appears.
net_dns_focus() { ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider activeFocus; }
net_dns_no_run() { printf '%s/%s\n' "$(key_idle core/system)" "$(recorded)"; }
net_dns_arrow_input() {
  expect "DNS navigation: the field scrolls into view" scrolled net_dns_reveal 'Network default' || return 1
  click_in 'window:System Settings' window vgs.network Select 'Network default' || return
  expect_poll "DNS navigation: the list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen || return 1
  type_keys -k Escape || return
  expect_poll "DNS navigation: the list closes" false ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen || return 1
  expect_poll "DNS navigation: the field holds the arrow input" true net_dns_focus || return 1
  type_keys -k Down -k Tab || return
  expect_poll "DNS navigation: Tab after the arrow leaves the field" false net_dns_focus
}
network_dns_refresh default
expect_poll "DNS navigation: the field reads network default" '["default", "default", 2, false, false]' network_dns_reading
forget_record
hold_runs
net_dns_arrow_input || fail "DNS navigation: the input was not acknowledged"
expect "DNS navigation: an arrow preserves the probe's selection" '["default", "default", 2, false, false]' network_dns_reading
expect "DNS navigation: an arrow starts no system operation" idle/absent net_dns_no_run
release_runs
while IFS='|' read -r net_dns_provider net_dns_index net_dns_text; do
  network_dns_refresh default
  expect_poll "DNS $net_dns_provider: the default field is ready" '["default", "default", 2, false, false]' network_dns_reading
  forget_record
  hold_runs
  net_dns_choose 'Network default' "$net_dns_index" || fail "DNS $net_dns_provider: the choice failed"
  expect_poll "DNS $net_dns_provider: the provider requests its core apply argv" "$(core_words core/system 'System setup' org.vgs.tui system apply "dns-$net_dns_provider")" recorded
  release_runs
  expect_run_end "DNS $net_dns_provider: the stand-in apply ends" core/system
  network_dns_refresh "$net_dns_provider"
  expect_poll "DNS $net_dns_provider: the ready provider is selected" "[\"ready\", \"$net_dns_provider\", $net_dns_index, false, false]" network_dns_reading
  forget_record
  hold_runs
  net_dns_choose "$net_dns_text" 2 || fail "DNS $net_dns_provider: default choice failed"
  expect_poll "DNS $net_dns_provider: default requests the ready row's core undo argv" "$(core_words core/system 'System setup' org.vgs.tui system undo "dns-$net_dns_provider")" recorded
  release_runs
  expect_run_end "DNS $net_dns_provider: the stand-in undo ends" core/system
done <<'DNSACTIONS'
cloudflare|0|Cloudflare
google|1|Google
custom|3|Your own servers
DNSACTIONS
# Non-ready readings offer guidance and never request an undo. On NixOS,
# setup prints configuration instructions and creates no VGS DNS record.
net_dns_default_notice() { ipc smoke readMatchingDescendant window vgs.network Callout objectName network-problem text | py_reply 'import json,sys; print(str(bool(json.load(sys.stdin))).lower())'; }
while IFS='|' read -r net_dns_case net_dns_want; do
  expect "DNS $net_dns_case: default guidance starts with a fresh pane" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  network_dns_refresh "$net_dns_case"
  expect_poll "DNS $net_dns_case: default guidance reads the non-ready choice" "$net_dns_want" network_dns_reading
  forget_record
  hold_runs
  net_dns_choose '' 2 || fail "DNS $net_dns_case: choosing default failed"
  expect_poll "DNS $net_dns_case: default explains its next step" true net_dns_default_notice
  expect "DNS $net_dns_case: the notice has the danger tone" '"danger"' ipc smoke readMatchingDescendant window vgs.network Callout objectName network-problem tone
  type_keys -k Tab
  expect_poll "DNS $net_dns_case: Tab acknowledges the default choice" false net_dns_focus
  expect "DNS $net_dns_case: a non-ready default starts no system operation" idle/absent net_dns_no_run
  release_runs
done <<'DNSDEFAULTS'
foreign|["foreign", "", -1, false, true]
partial|["partial", "", -1, false, true]
nixos-foreign|["foreign", "", -1, false, true]
DNSDEFAULTS
network_dns_refresh custom
expect_poll "DNS custom: the current custom choice is ready" '["ready", "custom", 3, false, false]' network_dns_reading
forget_record
hold_runs
net_dns_choose 'Your own servers' 3 || fail "DNS custom: choosing it again failed"
expect_poll "DNS custom: choosing it again asks for servers in the core terminal" "$(core_words core/system 'System setup' org.vgs.tui system apply dns-custom)" recorded
release_runs
expect_run_end "DNS custom: the stand-in edit ends" core/system
network_dns_refresh unknown
expect_poll "DNS unknown: the choice is locked with a reason" '["unavailable", "", -1, true, true]' network_dns_reading
forget_record
hold_runs
expect "DNS unknown: the disabled field scrolls into view" scrolled net_dns_reveal ''
click_in 'window:System Settings' window vgs.network Select '' || fail "DNS unknown: the disabled field was not found"
if expect_poll "DNS unknown: the disabled field holds the key input" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider activeFocus; then
  type_keys -k Return -k Home -k Return -k Tab
  expect_poll "DNS unknown: Tab after the disabled keys leaves the field" false net_dns_focus
fi
expect "DNS unknown: the disabled control starts no terminal" idle/absent net_dns_no_run
release_runs

# Suppress classification and publish an invalid inactive action in a
# disposable plugin copy. The field and undo-offer assertions must each fail.
network_dns_refresh cloudflare
expect_poll "the DNS control starts with a reported undo offer" cloudflare net_dns_undo_offer
network_dns_set unknown
net_dns_copy="$home/.config/vgshell/plugins/vgs.network"
net_copy_plugin
net_control dns-classification
rescan "the DNS classification control is discovered"
expect "the DNS control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
network_dns_refresh unknown
expect_poll "the DNS control still receives the unknown core probe" unknown net_dns_core_state
expect_poll "the DNS classification control draws" '["default", "default", 2, false, false]' network_dns_reading
net_dns_control() { (failures=0 behaviour_failures=0; expect "DNS unknown: the choice is locked with a reason" '["unavailable", "", -1, true, true]' network_dns_reading >"$sandbox/network-dns-control.log"; echo "$failures"); }
expect "control: losing the probe classification fails the field assertion" 1 net_dns_control
control_output "$sandbox/network-dns-control.log"
net_dns_inactive_control() { (failures=0 behaviour_failures=0; expect "DNS unknown: undo is offered only for a ready provider" inactive net_dns_undo_offer >"$sandbox/network-dns-inactive-control.log"; echo "$failures"); }
expect "control: an invalid inactive action fails the undo-offer assertion" 1 net_dns_inactive_control
control_output "$sandbox/network-dns-inactive-control.log"
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_dns_copy/Service.qml"
net_control dns-action
rescan "the DNS action control is discovered"
expect "the DNS action control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
network_dns_refresh default
expect_poll "the DNS action control is ready" '["default", "default", 2, false, false]' network_dns_reading
forget_record
hold_runs
net_dns_choose 'Network default' 0 || fail "DNS action control: the choice failed"
expect_poll "control: the wrong DNS route reaches the terminal" "$(core_words core/system 'System setup' org.vgs.tui system apply dns-custom)" recorded
net_dns_action_control() { (failures=0 behaviour_failures=0; expect "DNS cloudflare: the provider requests its core apply argv" "$(core_words core/system 'System setup' org.vgs.tui system apply dns-cloudflare)" recorded >"$sandbox/network-dns-action-control.log"; echo "$failures"); }
expect "control: the wrong DNS route fails the argv assertion" 1 net_dns_action_control
control_output "$sandbox/network-dns-action-control.log"
release_runs
expect_run_end "the DNS action control's stand-in ends" core/system
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_dns_copy/NetworkBody.qml"
net_control dns-arrow
rescan "the closed-list DNS arrow control is discovered"
expect "the DNS arrow control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
network_dns_refresh default
expect_poll "the DNS arrow control is ready" '["default", "default", 2, false, false]' network_dns_reading
forget_record
hold_runs
net_dns_arrow_input || fail "DNS arrow control: the input was not acknowledged"
expect_poll "control: the closed arrow requests a core operation" busy key_idle core/system
expect_poll "control: the closed arrow reaches the terminal" "$(core_words core/system 'System setup' org.vgs.tui system apply dns-custom)" recorded
net_dns_arrow_control() { (failures=0 behaviour_failures=0; expect "DNS navigation: an arrow starts no system operation" idle/absent net_dns_no_run >"$sandbox/network-dns-arrow-control.log"; echo "$failures"); }
expect "control: dropping the open-list guard fails the arrow assertion" 1 net_dns_arrow_control
control_output "$sandbox/network-dns-arrow-control.log"
release_runs
expect_run_end "the DNS arrow control's stand-in ends" core/system
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_dns_copy/NetworkBody.qml"
net_control dns-nixos
rescan "the NixOS DNS admission control is discovered"
expect "the NixOS DNS control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
network_dns_refresh nixos-default
expect_poll "the NixOS control receives the actual converted core state" nixos net_dns_core_state
expect_poll "the NixOS admission control draws its refusal" '["unavailable", "", -1, true, true]' network_dns_reading
net_dns_nix_control() { (failures=0 behaviour_failures=0; expect "DNS nixos-default: the probe selects the field and its availability" '["default", "default", 2, false, true]' network_dns_reading >"$sandbox/network-dns-nixos-control.log"; echo "$failures"); }
expect "control: rejecting NixOS fails the field assertion" 1 net_dns_nix_control
control_output "$sandbox/network-dns-nixos-control.log"
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_dns_copy/Service.qml"
net_control dns-managed
rescan "the NixOS DNS configuration-ownership control is discovered"
expect "the NixOS configuration-ownership control pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
network_dns_refresh nixos-foreign
expect_poll "the configuration-ownership control receives the converted core state" nixos net_dns_core_state
expect_poll "the configuration-ownership control drops the typed ownership" false net_dns_configuration_managed
net_dns_managed_control() { (failures=0 behaviour_failures=0; expect "DNS nixos-foreign: configuration ownership follows the core reading" true net_dns_configuration_managed >"$sandbox/network-dns-managed-control.log"; echo "$failures"); }
expect "control: losing configuration ownership fails the typed reading assertion" 1 net_dns_managed_control
control_output "$sandbox/network-dns-managed-control.log"
net_drop_plugin_copy
# The pre-report reading exists only before the core's first report, so it
# is read in a fresh shell whose first probe the fixture holds
# (network_dns_first_begin), then once that same probe completes.
net_dns_pending='["pending", "", -1, true, true]'
if network_dns_first_begin "$sandbox/network-dns-first.log"; then
  if net_dns_held="$(network_dns_first_wait "$net_dns_pending")"; then
    ok "DNS pending: the held first probe selects the field and its availability"
  else
    fail "DNS pending: the held first probe selects the field and its availability: got $net_dns_held"
  fi
  network_dns_first_complete || fail "DNS pending: the released first probe completes in the same pane"
fi
network_dns_first_end || return 1
# Its control, in another fresh shell: a Network copy that reads a missing
# report as a failure. The same handshake and a held reading come first,
# so the stock assertion fails against a real pre-report frame.
net_dns_pending_control() { net_copy_plugin && net_control dns-pending; }
if network_dns_first_begin "$sandbox/network-dns-first-control.log" net_dns_pending_control net_drop_plugin_copy; then
  if net_dns_held="$(network_dns_first_wait '["unavailable", "", -1, true, true]')"; then
    ok "the pre-report failure control draws while the first probe is held"
    net_dns_wait_control() { (failures=0 behaviour_failures=0; expect "DNS pending: the held first probe selects the field and its availability" "$net_dns_pending" printf '%s\n' "$1" >"$sandbox/network-dns-pending-control.log"; echo "$failures"); }
    expect "control: treating a pending report as failure fails the field assertion" 1 net_dns_wait_control "$net_dns_held"
    control_output "$sandbox/network-dns-pending-control.log"
  else
    fail "the pre-report failure control draws while the first probe is held: got $net_dns_held"
  fi
  network_dns_first_complete || fail "the pre-report failure control's first probe completes in the same pane"
fi
network_dns_restore || return 1
net_dns_fixture_active=false
rescan "the shipped DNS plugin and probes are restored"
network_dns_setup || return 1
net_dns_fixture_active=true
net_hotspot_fixture_active=true
net_expect_fixture "the mock has a connected station and a separate AP device" hotspot-prepare || return 1
device_reply iw 0 $'Interface wlan0\n\ttype managed\n\twiphy 0' dev wlan0 info
device_reply iw 0 $'Interface vgs-ap0\n\ttype AP\n\twiphy 0' dev vgs-ap0 info
# iw 6.17 link.c prints the MHz with its kHz offset.
device_reply iw 0 $'Connected to 00:11:22:33:44:01 (on wlan0)\n\tfreq: 5180.0' dev wlan0 link
if [[ $(net_shown window) == shown ]]; then
  expect "System closes before the empty hotspot switch opens it" ok ipc shell hide window vgs.system
fi
net_hotspot_exercise || fail "the hotspot interaction did not complete"
expect "the hotspot flyout closes after its checks" ok ipc shell hide panel vgs.network
# The interaction opens System Settings; an abort part way leaves it open.
if [[ $(net_shown window) == shown ]]; then
  expect "System closes after the hotspot checks" ok ipc shell hide window vgs.system
fi
net_hotspot_restore || return 1
network_dns_restore || return 1
net_dns_fixture_active=false
expect "the network pane reopens after DNS controls" ok ipc shell summon window vgs.system '{"pane":"vgs.network","source":"smoke"}'
expect_poll "the network pane is mounted after DNS controls" shown net_shown window
net_join_result() {
  local reply
  reply="$(ipc smoke readDescendant window vgs.network NetworkJoin result)" || return
  if [[ $reply == absent ]]; then echo closed
  else py_reply 'import json,sys; r=json.load(sys.stdin); print("closed" if r=="absent" else r["kind"])' <<<"$reply"
  fi
}
net_other_reveal() { ipc smoke revealText window vgs.system Button 'Other network…' | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
net_join_cancel_reveal() { ipc smoke revealText window vgs.system Button Cancel | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
net_join_record() { python3 - "$net_join_dir/calls" "$net_join_dir/world.json" "${1:-Hidden smoke Wi-Fi}" "${2:-yes}" "${3:-psk}" "${4:-}" "${5:-}" <<'PYJOINCALLS'
import json,pathlib,sys,uuid
p=pathlib.Path(sys.argv[1]); rows=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
up=next((r for r in rows if r["operation"]=="up"),None)
if up is None:
    print("pending")
else:
    add=rows[0]["argv"]; profile=add[add.index("connection.uuid")+1]
    valid=all(not r["argv_secret"] and not r["helper_argv_secret"] for r in rows)
    valid=valid and up["stdin_ok"] and up["argv"]==["--wait","120","connection","up","uuid",profile,"passwd-file","/dev/stdin"]
    valid=valid and str(uuid.UUID(profile))==profile
    valid=valid and up["helper_argv"][2:]==["wlan0"]+sys.argv[3:]
    valid=valid and add[add.index("ssid")+1]==sys.argv[3] and add[add.index("ifname")+1]=="wlan0"
    valid=valid and add[add.index("802-11-wireless.hidden")+1]==sys.argv[4]
    valid=valid and add[add.index("802-11-wireless-security.key-mgmt")+1]==("wpa-psk" if sys.argv[5]=="psk" else "wpa-eap")
    if sys.argv[5]!="psk":
        valid=valid and add[add.index("802-1x.eap")+1]==sys.argv[5]
        valid=valid and add[add.index("802-1x.phase2-auth")+1]==("mschapv2" if sys.argv[5]=="peap" else "pap")
        valid=valid and add[add.index("802-1x.identity")+1]==sys.argv[6] and add[add.index("802-1x.domain-suffix-match")+1]==sys.argv[7]
    valid=valid and rows[-1]["argv"]==["--wait","1","connection","delete","uuid",profile]
    valid=valid and profile not in json.loads(pathlib.Path(sys.argv[2]).read_text()).get("profiles", [])
    print("private-cleaned" if valid else "invalid")
PYJOINCALLS
}
expect "Other Network scrolls into view" scrolled net_other_reveal
click_in 'window:System Settings' window vgs.network Button 'Other network…' || fail "Other Network could not be opened"
expect_poll "Other Network opens its hidden form" idle net_join_result
expect "the hidden password field is masked" 2 ipc smoke readMatchingDescendant window vgs.network TextField objectName network-join-password echoMode
expect "the hidden form selects personal security" false ipc smoke readDescendant window vgs.network NetworkJoin enterprise
type_keys 'Hidden smoke Wi-Fi'
type_keys -k Tab
type_keys -k Tab
type_keys network-smoke-joined-secret
type_keys -k Return
expect_poll "a refused hidden connection reports its typed result" refused net_join_result
expect "the helper receives no secret argument and cleans its UUID" private-cleaned net_join_record
expect "the submitted hidden form needs a new password" false ipc smoke readDescendant window vgs.network NetworkJoin canSubmit
click_in 'window:System Settings' window vgs.network Button Cancel || fail "Other Network could not be canceled"
expect_poll "Cancel releases the hidden form" closed net_join_result
expect "the hidden operation releases its shared owner" idle net_action
net_join_child_stopped() { python3 - "$net_join_dir/ready" <<'PYJOINSTOP'
import os,pathlib,sys
p=pathlib.Path(sys.argv[1])
if not p.exists(): print("not-started")
else:
    try: os.kill(int(p.read_text()),0)
    except ProcessLookupError: print("stopped")
    else: print("running")
PYJOINSTOP
}
# The held command acknowledges activation before each real removal path.
net_join_close_test() { # RECORD OPERATION [form|device|disable|rebuild]
rm -f -- "${net_join_dir:?}/calls" "${net_join_dir:?}/ready"
net_join_world 802-11-wireless-security.psk hold
expect "Other Network is revealed for its close test" scrolled net_other_reveal
click_in 'window:System Settings' window vgs.network Button 'Other network…' || fail "the close test form could not open"
expect_poll "the close test takes focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
type_keys 'Hidden smoke Wi-Fi'
type_keys -k Tab
type_keys -k Tab
type_keys network-smoke-joined-secret
type_keys -k Return
net_join_held() { python3 - "$net_join_dir/ready" "$net_join_dir/world.json" "$net_join_dir/calls" <<'PYJOINHELD'
import json,pathlib,sys
ready,world,calls=map(pathlib.Path,sys.argv[1:])
rows=[json.loads(line) for line in calls.read_text().splitlines()] if calls.exists() else []
add=next((r for r in rows if r["operation"]=="add"),None)
profile=add["argv"][add["argv"].index("connection.uuid")+1] if add else None
print("held" if ready.exists() and profile in json.loads(world.read_text()).get("profiles", []) else "pending")
PYJOINHELD
}
expect_poll "the real helper reaches held activation" held net_join_held
expect "the pending helper holds the service operation" join net_action
expect "the pending form retains its original adapter" '"wlan0"' ipc smoke readDescendant window vgs.network NetworkJoin interfaceName
case ${3:-form} in
form)
expect "Cancel is visible during activation" scrolled net_join_cancel_reveal
click_in 'window:System Settings' window vgs.network Button Cancel || fail "the pending form could not close"
;;
device) net_expect_fixture "the join adapter is replaced" replace || return 1 ;;
disable)
expect "Network disables during held activation" ok ipc shell setPluginEnabled vgs.network false
expect_poll "disabling destroys the service" False record_exists vgs.network
;;
rebuild)
printf '\n' >>"$net_copy/Service.qml"
rescan "source replacement destroys the pending service"
;;
esac
expect_poll "closing during activation releases the form" closed net_join_result
expect_poll "closing during activation reads cleanup ownership" "$1" net_join_record
if [[ ${3:-form} != disable ]]; then expect_poll "closing during activation reads the shared operation" "$2" net_action; fi
if [[ $1 == private-cleaned ]]; then expect_poll "cancellation reaps the network command" stopped net_join_child_stopped; fi
case ${3:-form} in
device)
net_expect_fixture "the join adapter returns" restore || return 1
expect_poll "the restored adapter is selected" '{"leases":1,"device":"wlan0","scanning":true}' ipc smoke networkScan
;;
disable)
expect "Network enables after held activation cleanup" ok ipc shell setPluginEnabled vgs.network true
expect_poll "the service returns after cleanup" True record_exists vgs.network
expect "System remounts Network" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the pane returns after service removal" shown net_shown window
;;
esac
if [[ ${3:-form} != form ]]; then expect_poll "the replacement service is ready" '"offline"' net_state; fi
}
net_join_close_test private-cleaned idle || return 1
net_join_close_test private-cleaned idle device || return 1
net_join_close_test private-cleaned idle disable || return 1
net_expect_fixture "the mock adds a scanned enterprise network" enterprise || return 1
net_enterprise_seen() { net_snapshot | py_reply 'import json,sys; print(any(r["name"]=="VGS Enterprise Wi-Fi" and r["security"]=="Wpa2Eap" for r in json.load(sys.stdin)["network"]["wifi"]))'; }
net_enterprise_reveal() { ipc smoke revealText window vgs.system DeviceRow 'VGS Enterprise Wi-Fi' | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
expect_poll "the scanned enterprise row uses its security kind" True net_enterprise_seen
net_join_submitted() { python3 - "$net_join_dir/calls" <<'PYSUBMITTED'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1]);rows=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
print("submitted" if any(r["operation"]=="up" for r in rows) else "pending")
PYSUBMITTED
}
# net_join_choose TEXT FIELD [KEY...]: a click on the join form's Select
# reading TEXT, objectName network-join-FIELD, then KEY... and Return in
# its list once the list is open, so no key reaches the form before the
# list, and 0 once Return closed it, so the next key reaches the form, not
# the list. 1, with a failure and no key typed, when the list does not
# open.
net_join_choose() {
  local text=$1 field=$2 before=$failures
  shift 2
  click_in 'window:System Settings' window vgs.network Select "$text" || { fail "the enterprise $field choice could not open"; return 1; }
  expect_poll "the enterprise $field list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName "network-join-$field" listOpen
  (( failures == before )) || return 1
  type_keys "$@" -k Return
  expect_poll "Return closes the enterprise $field list" false ipc smoke readMatchingDescendant window vgs.network Select objectName "network-join-$field" listOpen
}
# A step that fails ends the case through net_enterprise_abandon: keys
# typed on would act on whatever holds them, the network list's Return
# connecting its selected network into the checks after this one. It
# closes an open list, whose catcher would take the press on Cancel
# (DismissScope), then the form.
net_enterprise_abandon() {
  local field
  [[ $(net_join_result) != closed ]] || return 0
  for field in security method; do
    [[ $(ipc smoke readMatchingDescendant window vgs.network Select objectName "network-join-$field" listOpen) != true ]] || type_keys -k Escape
  done
  expect "the abandoned enterprise form's Cancel scrolls into view" scrolled net_join_cancel_reveal
  click_in 'window:System Settings' window vgs.network Button Cancel || fail "the abandoned enterprise form could not be canceled"
  expect_poll "Cancel releases the abandoned enterprise form" closed net_join_result
}
net_enterprise_submit_test() { # HIDDEN METHOD RECORD
local net_enterprise_hidden=$1 net_enterprise_method=$2 net_enterprise_name net_enterprise_before=$failures
rm -f -- "${net_join_dir:?}/calls" "${net_join_dir:?}/ready"
net_join_world 802-1x.password failed
if [[ $net_enterprise_hidden == no ]]; then
net_enterprise_name='VGS Enterprise Wi-Fi'
expect "the enterprise row is revealed" scrolled net_enterprise_reveal
expect_poll "the scanned enterprise row is mounted and enabled" true ipc smoke readMatchingDescendant window vgs.network DeviceRow text "$net_enterprise_name" enabled
click_item 'window:System Settings' window vgs.network DeviceRow "$net_enterprise_name" || fail "the enterprise row could not be opened"
else
net_enterprise_name='Hidden enterprise Wi-Fi'
expect "Other Network is revealed for enterprise input" scrolled net_other_reveal
click_in 'window:System Settings' window vgs.network Button 'Other network…' || fail "the hidden enterprise form could not open"
expect_poll "the hidden enterprise form takes focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
type_keys "$net_enterprise_name"
net_join_choose 'WPA/WPA2 Personal' security -k Down || { net_enterprise_abandon; return 0; }
fi
expect_poll "enterprise input uses the shared form" idle net_join_result
expect "the form selects enterprise security" true ipc smoke readDescendant window vgs.network NetworkJoin enterprise
(( failures == net_enterprise_before )) || { net_enterprise_abandon; return 0; }
expect "the enterprise password field is masked" 2 ipc smoke readMatchingDescendant window vgs.network TextField objectName network-join-password echoMode
local -a net_enterprise_step=()
[[ $net_enterprise_method != ttls ]] || net_enterprise_step=(-k Down)
net_join_choose 'PEAP / MSCHAPv2' method "${net_enterprise_step[@]}" || { net_enterprise_abandon; return 0; }
type_keys -k Tab
type_keys 'enterprise.user'
type_keys -k Tab
type_keys 'auth.example.test'
type_keys -k Tab
type_keys network-smoke-joined-secret
type_keys -k Return
expect_poll "enterprise submission reports its typed result" failed net_join_result
expect_poll "enterprise input reaches helper activation" submitted net_join_submitted
expect "enterprise submission maps public fields and privately cleans its UUID" "$3" net_join_record "$net_enterprise_name" "$net_enterprise_hidden" "$net_enterprise_method" enterprise.user auth.example.test
expect "the enterprise Cancel button scrolls into view" scrolled net_join_cancel_reveal
click_in 'window:System Settings' window vgs.network Button Cancel || fail "the enterprise form could not be canceled"
expect_poll "Cancel releases the enterprise form" closed net_join_result
}
for net_enterprise_hidden in no yes; do
for net_enterprise_method in peap ttls; do
net_enterprise_submit_test "$net_enterprise_hidden" "$net_enterprise_method" private-cleaned
done
done
net_expect_fixture "the mock removes its scanned enterprise network" unenterprise || return 1
expect "the flyout opens over the pane" ok ipc shell summon panel vgs.network '{"source":"smoke"}'
expect_poll "Network's flyout is shown" shown net_shown panel
expect "the flyout receives its payload" '{"source":"smoke"}' ipc smoke readInstance panel vgs.network payload
expect_poll "both open views hold the scanner" '{"leases":2,"device":"wlan0","scanning":true}' ipc smoke networkScan
expect_poll "the shared Wi-Fi header switch reads on and sits beside the gear" '{"checked": true, "enabled": true, "placed": true}' net_header
expect "the old Wi-Fi Field row is absent from the dropdown" absent net_wifi_field_absent
expect "the pane reads the network and strength" '[["VGS Smoke Wi-Fi", 82, true, false]]' net_rows window
expect "the flyout reads the same network and strength" '[["VGS Smoke Wi-Fi", 82, true, false]]' net_rows panel
expect "opening Network reads no saved secret" public net_qr_calls
type_keys -k Menu
expect_poll "the saved-network sharing menu opens" true ipc smoke readDescendant panel vgs.network Menu opened
expect_poll "the sharing menu selects Share QR code" '["Share QR code"]' net_menu_end
type_keys -k Return
expect_poll "Share draws whole QR modules for a saved disconnected network" ready net_qr_state panel
expect "Share reads only after the explicit menu action" private net_qr_calls
expect "the QR lifetime observer retains the view" ok ipc smoke networkRememberShare panel
type_keys -k Return
expect_poll "Close QR code removes the matrix owner" closed ipc smoke networkShare panel
expect_poll "closing Share destroys its collector and view" false ipc smoke networkRememberedShareAlive
net_qr_released finished
# Read only the visible reason and the matrix's public geometry. Never send
# the matrix or the command collectors to the smoke reader.
net_qr_failure() {
  ipc smoke readMatchingDescendant panel vgs.network Label objectName network-share-message text | py_reply 'import json,sys
message=json.load(sys.stdin)
print("matched" if message.startswith(sys.argv[1]) else "waiting")' "$1"
}
net_qr_empty() {
  ipc smoke networkShare panel | py_reply 'import json,sys
result=json.load(sys.stdin)
print("yes" if result["state"]=="failed" and result["side"]==0 and not result["visible"] else "no")'
}
for net_qr_case in no-password missing bad-list invalid; do
  case "$net_qr_case" in
    no-password) net_qr_prefix="VGS could not read the saved password" ;;
    missing) net_qr_prefix="VGS could not find a saved profile" ;;
    bad-list) net_qr_prefix="VGS could not read your saved networks" ;;
    invalid) net_qr_prefix="The QR encoder returned an invalid code" ;;
  esac
  net_qr_world ready
  python3 - "$net_qr_dir/world.json" "$net_qr_case" <<'PYQRFAILURE'
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
world = json.loads(path.read_text())
if sys.argv[2] == "missing":
    world["profiles"] = []
else:
    world[sys.argv[2]] = True
path.write_text(json.dumps(world))
PYQRFAILURE
  expect_poll "$net_qr_case: the saved network holds the keyboard" ready net_share_keyboard || return 1
  type_keys -k Menu
  expect_poll "$net_qr_case: the sharing menu opens" true ipc smoke readDescendant panel vgs.network Menu opened
  expect_poll "$net_qr_case: the sharing menu selects Share QR code" '["Share QR code"]' net_menu_end
  type_keys -k Return
  expect_poll "$net_qr_case: Share explains the failure" matched net_qr_failure "$net_qr_prefix"
  expect "$net_qr_case: the failed view holds no QR code" yes net_qr_empty
  type_keys -k Return
  expect_poll "$net_qr_case: Close QR code releases the view" closed ipc smoke networkShare panel
done
# Stop a real shipped helper while the private encoder holds its output.
net_qr_world hold
rm -f -- "$net_qr_dir/ready"
expect_poll "the saved network holds the keyboard before pending Share" ready net_share_keyboard || return 1
type_keys -k Menu
expect_poll "the pending sharing menu opens" true ipc smoke readDescendant panel vgs.network Menu opened
expect_poll "the pending sharing menu selects Share QR code" '["Share QR code"]' net_menu_end
type_keys -k Return
expect_poll "the encoder reaches its private pipe" yes net_qr_encoder_ready
expect "the pending QR lifetime observer retains the view" ok ipc smoke networkRememberShare panel
type_keys -k Return
expect_poll "closing during encoding destroys the pending owner" false ipc smoke networkRememberedShareAlive
expect_poll "closing Share stops its owned encoder" stopped net_qr_child_stopped
net_qr_released cancelled
expect "buffered output cannot reopen Share" closed ipc smoke networkShare panel
net_qr_world ready
net_address_reply 192.0.2.2
net_saved_facts='["Status","Saved"],["Security","WPA2"],["Signal strength","82%"]'
net_joined_facts='["Status","Connected"],["Security","WPA2"],["Signal strength","82%"],["Hardware address","02:00:5E:00:53:01"],["IPv4 address","192.0.2.2/24"],["IPv4 gateway","192.0.2.1"],["IPv4 DNS servers","192.0.2.1\n192.0.2.53"],["IPv6 address","fe80::738c:84bc:7730:97e1/64"]'
# The weaker second network lists below the saved one, so the details of
# each tell their own row from the other row and from the list's end.
net_expect_fixture "the details list gains a second network" enterprise || return 1
expect_poll "the details list shows its second network" True net_enterprise_seen
net_open_details "Saved network" panel 'VGS Smoke Wi-Fi' 'Share QR code' "$net_saved_facts"
# Back is inside the list, whose Delete forgets the selected network.
type_keys -k Delete -k Return
expect_poll "Back closes the details" no-section ipc smoke networkDetails panel
expect "Delete on Back forgets no network" True net_known
expect "Delete on Back starts no operation" idle net_action
type_keys -k Menu
expect_poll "Back returns the keyboard to the network's row" '["Share QR code"]' net_menu_end
type_keys -k Escape
expect_poll "the returned row's menu closes" false ipc smoke readDescendant panel vgs.network Menu opened
expect_poll "End selects the second network" '"[\"wlan0\",\"VGS Enterprise Wi-Fi\"]"' net_list_end panel
net_closed_height="$(net_list_height panel)" || net_closed_height=unread
net_open_details "Second network" panel 'VGS Enterprise Wi-Fi' Details '["Status","Not connected"],["Security","WPA2 Enterprise"],["Signal strength","70%"]'
type_keys -k Return
expect_poll "Back closes the second network's details" no-section ipc smoke networkDetails panel
type_keys -k Menu
expect_poll "Back returns the keyboard to the second network's row" '["Details"]' net_menu_end
expect "Back returns the list to its height" "$net_closed_height" net_list_height panel
type_keys -k Escape
expect_poll "the second row's menu closes" '[]' net_menu_selection
net_expect_fixture "the details list loses its second network" unenterprise || return 1
expect_poll "the details list shows the saved network alone" False net_enterprise_seen
expect "the flyout closes" ok ipc shell hide panel vgs.network
expect_poll "closing the flyout keeps the pane's scan" '{"leases":1,"device":"wlan0","scanning":true}' ipc smoke networkScan
expect "the scanner observer retains the first fake device" ok ipc smoke networkRememberDevice
net_expect_fixture "the mock replaces the Wi-Fi device" replace || return 1
expect_poll "the lease moves to the replacement" '{"leases":1,"device":"wlan1","scanning":true}' ipc smoke networkScan
expect "the replaced device stops scanning" false ipc smoke networkRememberedScanning
net_expect_fixture "the mock restores the first device" restore || return 1
expect_poll "the lease returns to the restored device" '{"leases":1,"device":"wlan0","scanning":true}' ipc smoke networkScan
expect "System closes the pane" ok ipc shell hide window vgs.system
expect_poll "both closed views release the scanner" '{"leases":0,"device":null,"scanning":false}' ipc smoke networkScan

# Native methods can refuse with no frontend failure signal. The sandbox
# probe only shortens the real service watchdog; its triggered handler runs.
net_expect_fixture "the connect refusal is installed" refuse-connect || return 1
expect "a refused connect starts one operation" ok net_do connect
expect "the operation has a bounded running watchdog" '{"running":true,"bounded":true}' ipc smoke networkWatchdog false
expect "the sandbox advances the connect watchdog" ok ipc smoke networkWatchdog true
expect_poll "a silent connect refusal releases the operation" idle net_action
expect "a silent refusal has a retry message" '"NetworkManager did not confirm the change in time. Check the network before trying again."' net_problem
net_expect_fixture "normal network requests are restored" normal || return 1
expect "connect can retry after refusal" ok net_do connect
expect_poll "the retry reaches a native transition" True net_changing
net_expect_fixture "a noncredentials terminal failure removes activation" drop-active || return 1
expect_poll "terminal connect failure releases the operation" idle net_action
expect "terminal failure can retry" ok net_do connect
expect_poll "the retry is connecting before radio cancellation" True net_changing
expect "radio off cancels the pending operation" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "radio cancellation releases the operation" idle net_action
net_expect_fixture "the canceled mock activation is removed" drop-active || return 1
expect "radio on restores the connection path" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect "connect retries after radio cancellation" ok net_do connect
expect_poll "the source-loss request is connecting" True net_changing
net_expect_fixture "the pending source is replaced" replace || return 1
expect_poll "device loss releases the operation" idle net_action
net_expect_fixture "the pending source is restored" restore || return 1
net_expect_fixture "the source-loss activation is removed" drop-active || return 1

# The password prompt in the real dropdown, a popup that holds the seat
# grab: the dropdown stays open under its prompt, the prompt keeps the keys
# and the presses, and each way out clears the typed text.
net_widget_click || fail "the click on the Network widget for the prompt failed"
expect_poll "the prompt's dropdown opens" shown net_shown panel
summon_drawn panel vgs.network || fail "the prompt's dropdown never drew a frame"
net_reprompt "Prompt" || return 1
expect_poll "a network that needs a password opens the dialog" true net_dialog panel
expect "the dropdown stays open under its dialog" shown net_shown panel
expect "the dialog is drawn in the dropdown, on no layer of its own" 0 layer_count vgs:dialog
expect "the dialog names the network" True net_dialog_names panel
net_saved_reason "Saved password"
net_hint_suppressed "Saved password"
expect_poll "the dialog focuses its masked field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
expect "the focused field is the dialog's own" true ipc smoke activeFocusWithin panel vgs.network Dialog
type_keys partial
expect_poll "the dialog's field takes the typed text" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
expect "the dim layer covers the whole dropdown, header and footer included" covers net_scrim_covers
net_scrim_click "Wi-Fi switch" net_switch_click network-wifi-switch
net_scrim_click "Settings gear" net_dropdown_click labelledGeometry IconButton Settings
net_scrim_click "Network settings" net_dropdown_click itemGeometry Button "Network settings"
expect "the header switch stays checked under the dialog" '{"checked": true, "enabled": true, "placed": true}' net_header
expect "no click under the dialog opens System" hidden net_shown window
net_expect_fixture "the list gains a network under the dialog" enterprise || return 1
expect_poll "the list refreshes under the dialog" True net_enterprise_seen
expect "a list refresh keeps the dialog" true net_dialog panel
expect "a list refresh keeps the typed text and the focus" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
net_expect_fixture "the added network leaves the list" unenterprise || return 1
# One Tab leaves the field for Cancel, and two more pass Join and come back
# to the field. With the field empty Join is disabled, so one Tab rests on
# Cancel, where Delete would forget the profile if the list behind took the
# key. The text typed after Delete shows the shell has handled Delete.
type_keys -k Tab
expect_poll "Tab moves the focus off the field" '{"masked":true,"length":7,"focused":false}' ipc smoke networkField panel
type_keys -k Tab -k Tab
expect_poll "Tab wraps inside the dialog, back to its field" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
type_keys -M ctrl -k a -m ctrl -k BackSpace
expect_poll "the field empties before the list check" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
type_keys -k Tab
expect_poll "Tab rests on the dialog's Cancel" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
expect "the focus on Cancel is inside the dialog" '[true, true]' net_dialog_focus panel
type_keys -k Delete -M shift -k Tab -m shift
type_keys partial
expect_poll "Shift+Tab returns to the field" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
expect "the list behind the dialog takes no key" idle net_action
expect "the profile stays saved under the dialog" True net_known
type_keys -k Escape
expect_poll "Escape cancels the prompt" none net_prompt
expect_poll "Escape closes the dialog" false net_dialog panel
expect "Escape clears the typed text" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
expect "Escape keeps the dropdown open" shown net_shown panel
expect_poll "the focus returns to the dropdown, outside the dialog" '[false, true]' net_dialog_focus panel
net_reprompt "Cancel" || return 1
expect_poll "the prompt opens the dialog again" true net_dialog panel
expect_poll "the reopened dialog focuses its field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
type_keys partial
expect_poll "the reopened field takes the typed text" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
net_dropdown_button Cancel || fail "the click on the dialog's Cancel failed"
expect_poll "Cancel cancels the prompt" none net_prompt
expect_poll "Cancel closes the dialog" false net_dialog panel
expect "Cancel clears the typed text" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
net_reprompt "Vanish" || return 1
expect_poll "the dialog opens before its network vanishes" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
type_keys partial
expect_poll "the field holds text before its network vanishes" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
net_expect_fixture "the prompted network's device is replaced" replace || return 1
expect_poll "a vanished network ends the prompt" none net_prompt
expect_poll "a vanished network closes the dialog" false net_dialog panel
expect "a vanished network clears the typed text" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
net_expect_fixture "the prompted network's device returns" restore || return 1
expect_poll "the returned device is scanned for the dropdown" '{"leases":1,"device":"wlan0","scanning":true}' ipc smoke networkScan
expect_poll "the returned network is listed" '[["VGS Smoke Wi-Fi", 82, true, false]]' net_rows panel
# A prompt that arrives while Share shows opens once Share closes, and
# takes the keys there.
net_share_prompt "Share" || return 1
expect_poll "the dialog that waited behind Share holds the keyboard" '[true, true]' net_dialog_focus panel
expect_poll "the dialog that waited behind Share focuses its field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
type_keys partial
expect_poll "the field takes the text typed after Share" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
expect "the profile stays saved under the dialog after Share" True net_known
type_keys -k Escape
expect_poll "Escape cancels the prompt that waited behind Share" none net_prompt
expect_poll "Escape closes the dialog that waited behind Share" false net_dialog panel
expect "Escape clears the text typed after Share" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
net_reprompt "Close" || return 1
expect_poll "the dialog opens before the dropdown closes" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
type_keys partial
expect_poll "the field holds text before the dropdown closes" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField panel
expect "the dropdown closes over its prompt" ok ipc shell hide panel vgs.network
expect_poll "closing the dropdown leaves no password field" absent ipc smoke networkField panel
net_closed_prompt() { expect "$1: the service holds no prompt after close" none net_prompt; }
net_closed_prompt "Dropdown"
expect "the dropdown reopens after canceling its prompt" ok ipc shell summon panel vgs.network '{}'
expect_poll "the reopened dropdown is mounted" shown net_shown panel
expect_poll "the prompt does not return on reopen" false net_dialog panel
expect "the dropdown closes after its reopen check" ok ipc shell hide panel vgs.network

# First-time NoSecrets uses the mock's existing new-profile verb, held in
# Connecting like its saved-profile verb, then the same native failure signal.
net_new_profile_mode() { python3 - "unix:path=$rt_dir/system-bus" "$1" <<'PYNEWPROFILE'
import dbus,sys
bus=dbus.bus.BusConnection(sys.argv[1]);nm="org.freedesktop.NetworkManager"
manager=dbus.Interface(bus.get_object(nm,"/org/freedesktop/NetworkManager"),"org.freedesktop.DBus.Mock")
code='ret = self.add_and_activate_connection(self, args[0], args[1], args[2])'
if sys.argv[2]=="hold":
    code='''
root=objects["/org/freedesktop"]
profile=dbus.ObjectPath(root.AddWiFiConnection(args[1], "network_saved", "VGS Smoke Wi-Fi", "wpa-psk"))
objects[profile].log=lambda msg: None
active=dbus.ObjectPath(root.AddActiveConnection([args[1]], profile, args[2], "network_active", 1))
objects[active].log=lambda msg: None
ret=(profile, active)
'''
manager.AddMethod(nm,"AddAndActivateConnection","a{sa{sv}}oo","oo",code)
print("ok")
PYNEWPROFILE
}
expect "the first-time case forgets its saved profile" ok net_do forget
expect_poll "the first-time network has no saved profile" False net_known
expect "the new-profile mock holds activation" ok net_new_profile_mode hold
expect "the first-time password case opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the first-time password case is mounted" shown net_shown panel
expect_poll "the first-time network is listed without a saved profile" '[["VGS Smoke Wi-Fi", 82, false, false]]' net_rows panel
net_reprompt "First-time password" || return 1
expect_poll "the first-time password dialog shows" true net_dialog panel
expect "the first-time dialog has no failure reason line" false ipc smoke readMatchingDescendant panel vgs.network DisplayedText objectName network-prompt-reason visible
expect "the first-time dialog still names its network" True net_dialog_names panel
expect "the first-time password view closes" ok ipc shell hide panel vgs.network
expect_poll "closing the first-time view cancels its prompt" none net_prompt
expect "the first-time case removes its new profile" ok net_do forget
expect_poll "the first-time profile is removed" False net_known
expect "the new-profile mock restores its normal activation" ok net_new_profile_mode normal
net_expect_fixture "the saved profile returns for the keyboard case" prepare || return 1

# Keyboard-only join and forget, through the actual NM failure signal.
hypr_lua_save network
printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
expect "the nested keyboard uses symbol bindings" ok hypr reload config-only
rest_pointer || fail "moving the pointer off System failed"
type_keys -M logo -k comma -m logo
expect_poll "the System shortcut opens the keyboard path" shown net_shown window
expect_poll "System starts the keyboard path in search" '["TextField",""]' ipc smoke activeFocusItem window vgs.system
type_keys Network
expect_poll "the keyboard search names Network" '"Network"' ipc smoke readDescendant window vgs.system Sidebar query
type_keys -k Return
expect_poll "Enter focuses Network in System" true ipc smoke activeFocusWithin window vgs.network NetworkBody
expect_poll "Settings starts on the Wi-Fi switch" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-radio activeFocus
net_tab_to_list || { fail "Tab did not reach the Wi-Fi list"; return 1; }
type_keys -k Return
expect_poll "Enter starts the saved profile" connect net_action
expect "an unrelated network failure is ignored" ok ipc smoke networkBackgroundFailure true
expect "the unrelated failure keeps the matching operation" connect net_action
net_expect_fixture "the mock emits a wrong saved password failure" fail || return 1
expect_poll "a wrong saved password reprompts" prompt net_prompt
expect_poll "the reprompt is a masked focused field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField window
expect "a failed saved password uses the same dialog" true net_dialog window
expect "the System dialog names the network" True net_dialog_names window
expect "the System dialog holds the focused field" true ipc smoke activeFocusWithin window vgs.network Dialog
net_follow_shorten || return 1
expect "the dialog follows the scrolled System page" follows net_dialog_follows window
net_follow_restore
net_expect_fixture "the failed activation is removed before retry" drop-active || return 1
type_keys partial
expect "an idle background failure is ignored" ok ipc smoke networkBackgroundFailure false
expect "the password prompt keeps its typed value" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField window
# A click on the System search takes the keyboard off the dialog, and Tab
# from there enters the dialog, never the page behind its scrim.
net_search_click || fail "the click on the System search failed"
expect_poll "a click takes the keyboard to the System search" '[false, false]' net_dialog_focus window
net_tab_to_body || fail "Tab from the System search never reached the network body"
expect_poll "Tab from the search enters the dialog, not the page behind it" '[true, true]' net_dialog_focus window
type_keys -k Delete
expect "the page behind the dialog takes no Delete" True net_known
type_keys -M shift -k Tab -m shift
expect_poll "Shift+Tab returns to the dialog's field" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField window
type_keys -M ctrl -k a -m ctrl -k BackSpace
net_expect_fixture "the PSK update refusal is installed" refuse-psk || return 1
type_keys network-smoke-joined-secret
click_in 'window:System Settings' window vgs.network Button Join || fail "the click on the dialog's Join failed"
expect_poll "Join closes the dialog" false net_dialog window
expect "the sandbox advances the PSK watchdog" ok ipc smoke networkWatchdog true
expect_poll "a refused PSK update releases the operation" idle net_action
expect "the field clears after the refused PSK update" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField window
net_expect_fixture "normal PSK requests are restored" normal || return 1
type_keys -k Return
expect_poll "connect retries after a refused PSK" connect net_action
net_expect_fixture "the retry requests a password again" fail || return 1
expect_poll "the retry reprompts for the password" prompt net_prompt
net_expect_fixture "the retry activation is removed" drop-active || return 1
expect_poll "the retry's dialog focuses its field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField window
type_keys network-smoke-joined-secret
type_keys -k Return
expect_poll "Enter in the dialog joins the network" True net_joined
expect "Enter closes the dialog" false net_dialog window
expect "the field clears its PSK" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField window
net_no_secret() {
  local status
  status="$(net_snapshot)" || return 1
  python3 - "$status" "$home/.config/vgshell/shell.json" "$instance_log" "$devices_dir/network.log" <<'PY'
import pathlib,sys
texts=[sys.argv[1]]+[pathlib.Path(p).read_text(errors="replace") for p in sys.argv[2:]]
print("clean" if all("network-smoke-joined-secret" not in t for t in texts) else "leaked")
PY
}
net_qr_no_secret() {
  local status
  status="$(net_snapshot)" || return 1
  python3 - "$status" "$home" "$instance_log" "$devices_dir/network.log" "$net_qr_dir" <<'PYPRIVATE'
import pathlib,sys
texts=[sys.argv[1]]+[pathlib.Path(p).read_text(errors="replace") for p in sys.argv[3:5]]
for directory in (sys.argv[2],sys.argv[5]):
    texts.extend(p.read_text(errors="replace") for p in pathlib.Path(directory).rglob("*") if p.is_file())
print("clean" if all("network-share-fixture-secret" not in t for t in texts) else "leaked")
PYPRIVATE
}
expect "the PSK is absent from status, configuration and logs" clean net_no_secret
expect "the shared password is absent from status, configuration, logs and scratch files" clean net_qr_no_secret
net_secret_control="$sandbox/network-secret-control.log"
printf '%s\n' network-smoke-joined-secret >"$net_secret_control"
net_real_log="$instance_log"
instance_log="$net_secret_control"
expect "control: the leak reader catches a PSK in a log" leaked net_no_secret
instance_log="$net_real_log"
rm -f -- "${net_secret_control:?}"
net_expect_fixture "the disconnect refusal is installed" refuse-disconnect || return 1
expect "a refused disconnect starts one operation" ok net_do disconnect
expect "the sandbox advances the disconnect watchdog" ok ipc smoke networkWatchdog true
expect_poll "a refused disconnect releases the operation" idle net_action
expect "the joined network remains after refused disconnect" True net_joined
net_expect_fixture "normal disconnect requests are restored" normal || return 1
expect "disconnect retries after refusal" ok net_do disconnect
expect_poll "the disconnect retry completes" False net_joined
expect_poll "the successful disconnect releases the operation" idle net_action
expect "the saved exact PSK can reconnect" ok net_do connect
expect_poll "the exact saved PSK reconnects" True net_joined
expect_poll "the reconnect releases the operation" idle net_action
net_open_details "Joined network" window 'VGS Smoke Wi-Fi' 'Share QR code' "$net_joined_facts" away
net_scroll_away || fail "the joined network's page did not scroll away from its details"
expect "the joined network leaves under its details" ok net_do disconnect
expect_poll "a disconnect drops the connection's addresses" "{\"visible\":true,\"rows\":[$net_saved_facts]}" ipc smoke networkDetails window
expect_poll "the disconnect releases the operation" idle net_action
net_scroll_at saved || return 1
expect "the saved page keeps the scroll position up to its new end" "$net_limit" printf '%s\n' "$net_y"
net_saved_y="$net_y"
net_saved_extent="$net_extent"
# The new connection has its own address, so the old reading cannot pass.
net_address_reply 192.0.2.3
expect "the network joins again under its details" ok net_do connect
expect_poll "the new connection's addresses are read" "{\"visible\":true,\"rows\":[${net_joined_facts/192.0.2.2/192.0.2.3}]}" ipc smoke networkDetails window
expect_poll "the join releases the operation" idle net_action
expect "a page scrolled away from the details stays there" kept net_scrolled
type_keys -k Escape
expect_poll "Escape closes the details" no-section ipc smoke networkDetails window
expect "Escape in the details keeps System open" shown net_shown window
click_item 'scoped:System Settings' window vgs.network DeviceRow 'VGS Smoke Wi-Fi' IconButton 'More actions' || fail "the network's menu button could not be clicked"
expect_poll "the clicked menu opens with no entry selected" '[null]' net_menu_selection window
net_click_entry Details || fail "the network's Details could not be clicked"
expect_poll "a click on Details gives Back the keyboard with no ring" '["Button","Back to networks",false,false,true]' ipc smoke focused window vgs.network
type_keys -k Escape
expect_poll "Escape closes the clicked details" no-section ipc smoke networkDetails window
net_expect_fixture "the forget refusal is installed" refuse-forget || return 1
expect "a refused forget starts one operation" ok net_do forget
expect "the sandbox advances the forget watchdog" ok ipc smoke networkWatchdog true
expect_poll "a refused forget releases the operation" idle net_action
expect "the saved profile remains after refused forget" True net_known
net_expect_fixture "normal forgetting is restored" normal || return 1
type_keys -k Delete
expect_poll "Delete forgets the Wi-Fi profile" False net_known
net_expect_fixture "the joined activation disconnects after forget" drop-active || return 1
expect_poll "the device offers Auto-join without a saved network" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-autojoin visible
expect "radio off uses the in-process control" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "the radio is off" False net_radio
expect_poll "radio-off has its own state" '"radio-off"' net_state
expect_poll "the Wi-Fi device offers Auto-join with the radio off" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-autojoin visible
net_autojoin="$(net_wifi_autojoin)" || return 1
if [[ $net_autojoin == true ]]; then net_inverted=false; else net_inverted=true; fi
ipc smoke revealScopedText window vgs.system NavigationRow wlan0 Switch 'Auto-join networks' >/dev/null || fail "the device setting did not scroll into view"
click_scoped_in 'window:System Settings' window vgs.network NavigationRow wlan0 Switch 'Auto-join networks' || fail "the device switch did not take the click"
expect_poll "the device switch writes Auto-join with Wi-Fi off" "$net_inverted" net_wifi_autojoin
click_scoped_in 'window:System Settings' window vgs.network NavigationRow wlan0 Switch 'Auto-join networks' || fail "the device switch could not be restored"
expect_poll "the device switch restores Auto-join" "$net_autojoin" net_wifi_autojoin
expect "radio on restores the fake radio" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "the radio is on" True net_radio
type_keys -k Escape
type_keys -k Escape
type_keys -k Escape
expect_poll "Escape closes System after the keyboard path" hidden net_shown window
hypr_lua_restore network || fail "hyprland.lua is put back after the Network keyboard path"
expect "the nested instance reloads hyprland.lua as the row found it" ok hypr reload config-only

device_reply systemctl 1 "" show --property=LoadState --property=ActiveState NetworkManager.service
expect "the failed service probe refreshes" ok net_refresh
expect_poll "the failed service probe reports unavailable" '"unavailable"' net_state
expect "Network opens with the service unavailable" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the disconnected icon field stays visible" true ipc smoke readMatchingDescendant window vgs.network Field label "Show icon when not connected" visible
ipc smoke revealText window vgs.system Field "Show icon when not connected" >/dev/null || fail "the disconnected icon setting did not scroll into view"
click_scoped_in 'window:System Settings' window vgs.network Field "Show icon when not connected" Switch "" || fail "the disconnected icon switch did not take the click"
expect_poll "the disconnected icon setting changes without NetworkManager" false ipc smoke readMatchingDescendant window vgs.network Switch objectName network-show-disconnected checked
click_scoped_in 'window:System Settings' window vgs.network Field "Show icon when not connected" Switch "" || fail "the disconnected icon switch could not be restored"
expect_poll "the disconnected icon setting is restored" true ipc smoke readMatchingDescendant window vgs.network Switch objectName network-show-disconnected checked
expect "System closes after the failed probe" ok ipc shell hide window vgs.system
net_unit $'LoadState=not-found\nActiveState=inactive'
expect "the absence probe refreshes" ok net_refresh
expect_poll "absent is distinct from stopped" '"absent"' net_state
net_unit $'LoadState=loaded\nActiveState=inactive'
expect "the stopped probe refreshes" ok net_refresh
expect_poll "stopped does not claim another manager" '"stopped"' net_state
net_unit $'LoadState=loaded\nActiveState=active'
net_permission no
expect "permission refusal refreshes" ok net_refresh
expect_poll "access denied has its own state" '"denied"' net_state
net_permission auth
expect "authorization refreshes" ok net_refresh
expect_poll "authorization has its own state" '"auth"' net_state
expect "a required authorization blocks a radio change" 'refused: network=auth' ipc vgs.network invoke action '{"kind":"radio"}'
net_permission yes
expect "permissions recover" ok net_refresh
expect_poll "permissions allow changes again" '"offline"' net_state

device_reply nmcli 1 '' -t -f PERMISSION,VALUE general permissions
expect "the failed optional permissions probe refreshes" ok net_refresh
expect "Network opens to show the failed probe" ok ipc shell summon panel vgs.network '{}'
expect_poll "a failed permission check draws an explicit notice" '{"visible":true,"text":"NetworkManager did not report your permissions. Close and reopen Network to check again."}' ipc smoke networkPermissionNotice panel
expect "the failed optional probe keeps native controls available" '"offline"' net_state
expect "the sandbox supplies the missing optional tool capability" ok ipc smoke networkPermissionsTool false
expect_poll "the missing optional tool is recorded" false ipc smoke readInstance service vgs.network nmcliPresent
expect_poll "the missing optional tool draws its explicit notice" '{"visible":true,"text":"To read your network permissions, VGS needs nmcli. Use the installation notice to add it."}' ipc smoke networkPermissionNotice panel
expect "the missing optional tool keeps native controls available" '"offline"' net_state
expect "the missing optional tool permits a native radio change" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "the radio changes without the optional tool" False net_radio
expect_poll "the shared Wi-Fi header switch follows radio off" '{"checked": false, "enabled": true, "placed": true}' net_header
expect "the old Wi-Fi Field row remains absent from the dropdown" absent net_wifi_field_absent
expect "the native radio restores without the optional tool" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "the radio is restored without the optional tool" True net_radio
expect_poll "the shared Wi-Fi header switch follows radio on" '{"checked": true, "enabled": true, "placed": true}' net_header
expect "the original optional tool capability is restored" ok ipc smoke networkPermissionsTool true
net_permission yes
expect "the working optional permissions probe refreshes" ok net_refresh
expect_poll "the successful permission probe clears the notice" '""' ipc smoke readDescendant panel vgs.network NetworkBody permissionNotice
expect "the permission-notice flyout closes" ok ipc shell hide panel vgs.network

# The dropdown and Details over two wired fakes on the sandbox bus:
# enp10s0 connected with its cable in, enp11s0 with no cable.
net_wired() { net_snapshot | py_reply 'import json,sys; print(json.dumps([[r["name"],r["state"]] for r in json.load(sys.stdin)["network"]["ethernet"]]))'; }
net_wired_text() { node -e 'const { load } = require(process.argv[1] + "/bin/lib/qml-library.js"); console.log(load(process.argv[1] + "/shell/plugins/vgs.network/NetworkLogic.js", { "qs.Commons 1.0": { Nmcli: load(process.argv[1] + "/shell/Commons/Nmcli.js") } }).ethernetText(process.argv[2]));' "$repo" "$1"; }
net_wired_rows() { ipc smoke itemValues "$1" vgs.network NavigationRow text,secondary | py_reply 'import json,sys; print(json.dumps([[r["text"],r["secondary"]] for r in json.load(sys.stdin) if r["text"].startswith("enp")]))'; }
net_wired_listed() { net_wired_rows "$1" | py_reply 'import json,sys; print(json.dumps([[t, s != ""] for t,s in json.load(sys.stdin)]))'; }
# The System window's ScrollArea holds the pane, so its instance reveals.
net_reveal() { ipc smoke revealText window vgs.system NavigationRow enp10s0 | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
# To a tenth of a pixel: a row still ending its entrance (ListEntrance)
# reads a fraction of a pixel off its place.
net_below() { ipc smoke itemGeometry window vgs.network NavigationRow enp11s0 | py_reply 'import json,sys; print(round(json.load(sys.stdin)[1], 1))'; }
# net_settled_below: net_below once two reads 0.2 s apart agree, so the
# row has ended its entrance and the reveal's scroll. A failed read is
# retried as expect_poll retries; with no two agreeing reads within
# smoke_poll_bound_ms it prints `unsettled:` and the last read and fails.
net_settled_below() {
  local last=unread now
  smoke_poll_tries 200 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    now="$(net_below)" || now=unread
    [[ ! -s $ipc_timeout_log ]] || break
    if [[ $now != unread && $now == "$last" ]]; then printf '%s\n' "$now"; return 0; fi
    last="$now"
    sleep 0.2
  done
  printf 'unsettled:%s\n' "$last"
  return 1
}
net_spinners() { ipc smoke itemValues window vgs.network Spinner visible | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r["visible"]))'; }
net_detail_state() { net_snapshot | py_reply 'import json,sys; d=json.load(sys.stdin)["network"]["details"].get(sys.argv[1]); print(d["state"] if d else "unread")' "$1"; }
# net_details_layout LABEL: opens enp10s0's Details in System while its
# read is held and sets net_layout to `steady` when the enp11s0 row stays
# put during the read and moves once the rows draw, else to
# `moved-while-loading`, `never-moved` or `unread` with the readings.
net_details_layout() {
  local before during after
  net_layout=unread
  expect "$1: System opens the Network pane" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect_poll "$1: the pane is mounted" shown net_shown window
  expect_poll "$1: the pane lists the wired devices" '[["enp10s0", true], ["enp11s0", true]]' net_wired_listed window
  expect "$1: enp10s0 scrolls into view" scrolled net_reveal
  before="$(net_settled_below)" || true
  touch -- "$net_hold"
  click_in "window:System Settings" window vgs.network NavigationRow enp10s0 || fail "$1: the click on enp10s0 failed"
  expect_poll "$1: the held read is loading" loading net_detail_state enp10s0
  expect_poll "$1: the expanded row shows one spinner" 1 net_spinners
  during="$(net_below)" || during=unread
  rm -f -- "$net_hold"
  expect_poll "$1: Details draws the device's rows" '{"visible":true,"rows":[["IPv4 address","192.0.2.10/24"]]}' ipc smoke networkDetails window
  expect "$1: the spinner stops once the rows draw" 0 net_spinners
  after="$(net_below)" || after=unread
  expect "$1: System closes the pane" ok ipc shell hide window vgs.system
  expect_poll "$1: the pane is gone" hidden net_shown window
  if [[ $before == unread || $before == unsettled:* || $during == unread || $after == unread ]]; then net_layout="unread before=$before during=$during after=$after"
  elif [[ $during != "$before" ]]; then net_layout="moved-while-loading before=$before during=$during after=$after"
  elif [[ $after == "$before" ]]; then net_layout="never-moved before=$before after=$after"
  else net_layout=steady; fi
}
net_expect_fixture "the mock adds two Ethernet devices" wired || return 1
expect_poll "Network publishes each wired device's state" '[["enp10s0", "connected"], ["enp11s0", "no-cable"]]' net_wired
expect_poll "the connected wired device connects the computer" '"connected"' net_state
net_portal_url='http://captive.apple.com/hotspot-detect.html'
net_portal_reply_active=true
device_reply xdg-open 0 ""
net_portal_calls_before="$(device_calls xdg-open | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')"
net_portal_calls() { device_calls xdg-open | py_reply 'import json,sys; calls=json.load(sys.stdin)[int(sys.argv[1]):]; print(json.dumps([[arg.split("?",1)[0] for arg in call] for call in calls]))' "$net_portal_calls_before"; }
net_portal_available() { net_snapshot | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["portalAvailable"])'; }
net_native_checks() { python3 - "unix:path=$rt_dir/system-bus" <<'PYNMCOUNT'
import sys,dbus
manager=dbus.Interface(dbus.bus.BusConnection(sys.argv[1]).get_object("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager"), "org.freedesktop.DBus.Mock")
print(len(manager.GetMethodCalls("CheckConnectivity")))
PYNMCOUNT
}
net_probe_held() { [[ -f $net_connectivity_dir/ready ]] && echo held || echo waiting; }
net_probe_running() { ipc smoke readInstance service vgs.network connectivityRequest | py_reply 'import json,sys; print(str(json.load(sys.stdin) is not None).lower())'; }
net_poll() {
  local reading
  ipc smoke popupLoad network-poll-observer "$net_connectivity_dir/PollObserver.qml" service vgs.network '{"service":"@instance"}' >/dev/null || return 1
  reading="$(ipc smoke popupRead network-poll-observer reading)" || return 1
  ipc smoke popupDrop network-poll-observer >/dev/null || return 1
  printf '%s\n' "$reading"
}
net_slow_poll() { expect "$1: a closed limited network backs off" '{"interval":300000,"running":true}' net_poll; }
net_known_portal() { expect "$1: the native known portal offers Sign in before the check returns" True net_portal_available; }
net_check_progress() { local after; after="$(net_native_checks)" || return 1; [[ $after -gt $net_checks_before ]] && echo yes || echo no; }
net_check_called() { expect "$1: CheckConnectivity reaches the private NetworkManager" yes net_check_progress; }
touch "$net_connectivity_dir/hold" "$net_connectivity_dir/active"
net_checks_before="$(net_native_checks)"
net_expect_fixture "the network already requires browser sign-in" portal || return 1
expect_poll "the fresh CLI probe reaches its fixture barrier" held net_probe_held
expect_poll "Network follows the native portal before the held check completes" '"portal"' net_state
net_known_portal "Native follow"
# Rebuild while NM reports Portal and the CLI result remains held.
net_connectivity_copy="$home/.config/vgshell/plugins/vgs.network"
net_copy_plugin
rescan "the known-portal seed check rebuilds Network"
expect_poll "the rebuilt Network seeds the known portal" '"portal"' net_state
net_known_portal "Native seed"
expect "portal detection waits for the user to open the browser" '[]' net_portal_calls
expect "the sign-in dropdown opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the sign-in dropdown is mounted" shown net_shown panel
click_in vgs:panel panel vgs.network RowAction 'Sign in' || fail "network: sign-in action was not clickable"
expect_poll "Sign in opens the fixed HTTP page through the browser stand-in" "[[\"$net_portal_url\"]]" net_portal_calls
rm -f -- "${net_connectivity_dir:?}/hold"
expect_poll "the fresh check returns from the private mock" false net_probe_running
net_check_called "Fresh check"
net_expect_fixture "the portal grants internet access" full || return 1
expect_poll "successful sign-in clears the portal result" '"connected"' net_state
expect_poll "successful sign-in removes the sign-in actions" False net_portal_available
net_expect_fixture "an inconclusive check reports limited access" limited || return 1
expect_poll "Network follows limited access" '"limited"' net_state
expect "an open Network view keeps its fast check" '{"interval":10000,"running":true}' net_poll
expect "limited access does not claim browser sign-in is needed" False net_portal_available
expect "limited access refuses an unrelated sign-in request" 'refused: portal=unavailable' ipc vgs.network invoke action '{"kind":"sign-in"}'
expect "limited access opens no browser" "[[\"$net_portal_url\"]]" net_portal_calls
expect "the portal test closes the dropdown" ok ipc shell hide panel vgs.network
expect_poll "the closed limited view releases its scan lease" '{"leases":0,"device":null,"scanning":false}' ipc smoke networkScan
net_slow_poll "Limited state"
# Control: preserve limited state but replace its backoff with fast polling.
net_control connectivity-poll
rescan "the limited fast-poll control is discovered"
expect_poll "the poll control reports the same limited state" '"limited"' net_state
net_poll_control() { (failures=0 behaviour_failures=0; net_slow_poll control >"$net_connectivity_dir/poll-control.log"; echo "$failures"); }
expect "control: fast polling fails the same closed-limited assertion" 1 net_poll_control
control_output "$net_connectivity_dir/poll-control.log"
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_connectivity_copy/Service.qml"
# Control: discard native seed and follow while the CLI reply stays held.
touch "$net_connectivity_dir/hold"
rm -f -- "${net_connectivity_dir:?}/ready"
net_expect_fixture "the native-off control starts with a known portal" portal || return 1
net_control connectivity-seed
rescan "the native seed and follow control is discovered"
expect_poll "the native-off control reaches its held fresh check" held net_probe_held
expect_poll "without native seed the held check leaves Connected" '"connected"' net_state
net_seed_control() { (failures=0 behaviour_failures=0; net_known_portal control >"$net_connectivity_dir/seed-control.log"; echo "$failures"); }
expect "control: discarded native connectivity fails the same immediate Sign in assertion" 1 net_seed_control
control_output "$net_connectivity_dir/seed-control.log"
# Control: a CLI-looking result without CheckConnectivity fails the call check.
touch "$net_connectivity_dir/skip-call"
net_checks_before="$(net_native_checks)"
rm -f -- "${net_connectivity_dir:?}/hold"
expect_poll "the no-call CLI control returns" false net_probe_running
net_call_control() { (failures=0 behaviour_failures=0; net_check_called control >"$net_connectivity_dir/call-control.log"; echo "$failures"); }
expect "control: a CLI result without the mock method fails the same CheckConnectivity assertion" 1 net_call_control
control_output "$net_connectivity_dir/call-control.log"
rm -f -- "${net_connectivity_dir:?}/skip-call"
net_drop_plugin_copy
rescan "the shipped connectivity service is restored"
expect_poll "the restored service reports its known portal" '"portal"' net_state
expect_poll "the restored probe finishes before the manual check" false net_probe_running
net_checks_before="$(net_native_checks)"
expect "the user can request a fresh connectivity check" ok ipc vgs.network invoke action '{"kind":"check-connectivity"}'
expect_poll "the manual check reaches CheckConnectivity" yes net_check_progress
# The private plugin copy used for the seed and polling controls cannot
# release the firewall. Only the bundled Network receives that capability.
system_status_fixture_setup '{"vpn-kill-switch":{"state":"ready","reason":"granted"}}' || return 1
net_dns_fixture_active=true
expect "the bundled Network panel opens for recovery" ok ipc shell summon panel vgs.network '{}'
expect_poll "the recovery panel is mounted" shown net_shown panel
expect "Network refreshes the granted kill switch" ok net_refresh
expect_poll "Network reads the granted kill switch" granted net_recovery_read
net_expect_fixture "the connection has full access" full || return 1
expect_poll "full connectivity hides the recovery line and button" "Full false false" net_recovery_visibility panel
net_expect_fixture "the connection loses full access" limited || return 1
expect_poll "limited connectivity offers the recovery line and button" "Limited true true" net_recovery_visibility panel
expect "the recovery panel closes" ok ipc shell hide panel vgs.network
expect_poll "the recovery panel releases its scan lease" '{"leases":0,"device":null,"scanning":false}' ipc smoke networkScan
network_dns_restore || return 1
net_dns_fixture_active=false
expect "Network refreshes the restored system status" ok net_refresh
net_expect_fixture "the portal test restores disabled checks" checks-off || return 1
expect_poll "the portal test restores the connected result" '"connected"' net_state
expect "a full connection refuses an unrelated sign-in request" 'refused: portal=unavailable' ipc vgs.network invoke action '{"kind":"sign-in"}'
device_reply_clear xdg-open
net_portal_reply_active=false
net_widget_click || fail "the click on the Network widget failed"
expect_poll "a click on the widget opens the dropdown" shown net_shown panel
summon_drawn panel vgs.network || fail "the dropdown never drew a frame"
expect "the dropdown is a popup under the widget, not a centred layer" 0 layer_count vgs:panel
expect_poll "the dropdown lists both wired devices with their states" "[[\"enp10s0\", \"$(net_wired_text connected)\"], [\"enp11s0\", \"$(net_wired_text no-cable)\"]]" net_wired_rows panel
click 40 "$((mon_h - 40))" || fail "the press outside the dropdown failed"
expect_poll "a press outside closes the dropdown" hidden net_shown panel
# The dropdown keeps its content through its close motion. A SummonPopup
# copy under the widget closes with the motion slowed, and the scan lease
# and the Wi-Fi rows are read at the close frame. Control: a copy that
# closes the plugin before the motion.
net_prepare_motion_theme || return 1
expect_poll "the flyout motion is slowed for the close-frame check" 400 ipc smoke themeValue motion.flyout.travel.duration
net_close_first_identity="$(net_control popup-close-first)" || return 1
net_leases() { ipc smoke networkScan | py_reply 'import json,sys; print(json.load(sys.stdin)["leases"])'; }
net_close_state() {
  local scan rows
  scan="$(ipc smoke networkScan)" || return 1
  rows="$(net_rows panel)" || return 1
  printf '%s rows=%s\n' "$scan" "$rows"
}
# net_close_frame LABEL NAME FILE: opens the dropdown in the SummonPopup
# copy FILE under the widget, starts its close and sets net_close to `kept`
# when the close frame reads as the open card did, `changed` with both
# readings when it does not, or `late` when the motion ended first.
net_close_frame() {
  local before during progress leases reply
  leases="$(net_leases)"
  [[ -z $net_close_observer && $(ipc smoke popupRead "$2" visible) == absent ]] || return 1
  net_close_observer="$2"
  expect "$1: the probe builds the popup copy" ok ipc smoke popupLoad "$2" "$3" "$(bar_key)" vgs.network '{"pluginId":"vgs.network","kind":"panel","request":{"anchor":"@instance","anchored":true,"payloadJson":"{}"}}'
  expect "$1: the copy's dropdown opens" '' ipc smoke invokeInstance panel vgs.network open '{}'
  expect_poll "$1: the copy's dropdown comes to rest" 1 ipc smoke popupRead "$2" motionProgress
  before="$(net_close_state)" || before=unread
  ipc smoke popupCall "$2" requestDismiss >/dev/null
  during="$(net_close_state)" || during=unread
  progress="$(ipc smoke popupRead "$2" motionProgress)" || progress=unread
  if ! python3 -c 'import sys; sys.exit(0 if 0 < float(sys.argv[1]) < 1 else 1)' "$progress" 2>/dev/null; then net_close="late progress=$progress"
  elif [[ $before == unread || $during != "$before" ]]; then net_close="changed before=$before during=$during"
  else net_close=kept; fi
  expect_poll "$1: the copy releases its popup after closing" false ipc smoke popupRead "$2" visible
  expect_poll "$1: the plugin heard close() when the motion ended" "$leases" net_leases
  reply="$(ipc smoke popupDrop "$2")" || return 1
  if [[ $reply == ok || $reply == absent ]]; then net_close_observer=""; fi
  expect "$1: the probe drops the copy" ok printf '%s\n' "$reply"
  expect_poll "$1: the copy's dropdown leaves the build records" absent ipc smoke readInstance panel vgs.network payload
}
net_close_frame "Close frame" network-close "$repo/shell/Hosts/SummonPopup.qml"
expect "the dropdown keeps its scan and rows at the close frame" kept printf '%s\n' "$net_close"
net_close_frame "Close-first control" network-close-first "$net_close_first"
expect "control: closing the plugin before the motion changes the close frame" changed printf '%s\n' "${net_close%% *}"
net_release_close_popup || return 1
net_restore_motion_theme || return 1
expect_poll "the flyout motion returns after the close-frame check" 100 ipc smoke themeValue motion.flyout.travel.duration
device_reply nmcli 0 $'GENERAL.DEVICE:enp10s0\nIP4.ADDRESS[1]:192.0.2.10/24' -t device show enp10s0
net_details_layout "Details"
expect "Details expands with a stable layout" steady printf '%s\n' "$net_layout"
device_reply nmcli 1 "" -t device show enp10s0
expect "System opens the failed address read" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the pane is mounted for the failed read" shown net_shown window
expect "the device scrolls into view for the failed read" scrolled net_reveal
click_in "window:System Settings" window vgs.network NavigationRow enp10s0 || fail "the failed read's device did not open"
expect_poll "the Ethernet address read failed" failed net_detail_state enp10s0
net_failed_addresses() {
  ipc smoke itemValues window vgs.network Callout objectName,visible | py_reply 'import json,sys; print(any(r["visible"] and r["objectName"] == "network-addresses-failed" for r in json.load(sys.stdin)))'
}
expect_poll "the failed read draws a notice" True net_failed_addresses
expect "System closes the failed read" ok ipc shell hide window vgs.system
expect_poll "the failed read's pane is gone" hidden net_shown window
device_reply nmcli 0 $'GENERAL.DEVICE:enp10s0\nIP4.ADDRESS[1]:192.0.2.10/24' -t device show enp10s0
# net_activate: the mock activates the saved profile at once, with the
# activation drop-active ends; its ActivateConnection holds a profile with
# no password in Connecting.
net_activate() { python3 - "unix:path=$rt_dir/system-bus" <<'PYACTIVATE'
import sys

import dbus

manager = "/org/freedesktop/NetworkManager"
bus = dbus.bus.BusConnection(sys.argv[1])
root = dbus.Interface(bus.get_object("org.freedesktop.NetworkManager", "/org/freedesktop"), "org.freedesktop.DBus.Mock")
root.AddActiveConnection([manager + "/Devices/wlan0"], manager + "/Settings/network_saved", manager + "/AccessPoint/ap0", "network_active", dbus.UInt32(2))
print("ok")
PYACTIVATE
}
# Joined, the details with the two wired rows overflow the dropdown, whose
# body is short until its card lands on them.
net_expect_fixture "the tall details restore a saved profile" prepare || return 1
expect "the tall details join the saved network" ok net_activate
expect_poll "the tall details' network is joined" True net_joined
net_address_reply 192.0.2.2
net_widget_click || fail "the click on the widget for the tall details failed"
expect_poll "the tall details' dropdown opens" shown net_shown panel
expect_poll "the tall details' list takes the keyboard" true ipc smoke activeFocusWithin panel vgs.network NetworkBody
net_open_details "Tall details" panel 'VGS Smoke Wi-Fi' 'Share QR code' "$net_joined_facts"
expect_poll "the dropdown's card lands on the tall details" false ipc smoke readDescendant panel vgs.network Pane cardGrowing
expect "the whole row of the chosen network stands in the dropdown's view" whole net_row_shown panel 'VGS Smoke Wi-Fi'
expect "the tall details' dropdown closes" ok ipc shell hide panel vgs.network
expect_poll "the tall details' dropdown is gone" hidden net_shown panel

# The nmcli stand-in holds the write after recording its argv. The row
# changes the reply to the subsequent device read before releasing it.
net_route_uuid=f335780d-aa58-419e-89ac-2ec0bc473ed9
net_route_lease="GENERAL.DEVICE:wlan0
GENERAL.TYPE:wifi
GENERAL.STATE:100 (connected)
GENERAL.CON-PATH:/org/freedesktop/NetworkManager/ActiveConnection/17
GENERAL.CON-UUID:$net_route_uuid
IP4.ADDRESS[1]:10.110.0.73/24
IP4.GATEWAY:
IP4.ROUTE[1]:dst = 10.110.0.0/24, nh = 0.0.0.0, mt = 600
IP4.ROUTE[2]:dst = 192.0.2.0/24, nh = 10.110.0.2, mt = 600
DHCP4.OPTION[1]:expiry = 1798000000
DHCP4.OPTION[2]:ip_address = 10.110.0.73
DHCP4.OPTION[3]:rfc3442_classless_static_routes = 192.0.2.0/24 10.110.0.2
DHCP4.OPTION[4]:routers = 10.110.0.1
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
net_route_after="${net_route_lease/IP4.GATEWAY:/IP4.GATEWAY:10.110.0.1}"
net_route_after="${net_route_after%%DHCP4.*}IP4.ROUTE[3]:dst = 0.0.0.0/0, nh = 10.110.0.1, mt = 600
DHCP4.${net_route_after#*DHCP4.}"
net_route_modify=(device modify wlan0 +ipv4.routes '0.0.0.0/0 10.110.0.1')
device_reply nmcli 0 $'ipv4.never-default:no\nipv4.ignore-auto-routes:no' -t -f ipv4.never-default,ipv4.ignore-auto-routes connection show uuid "$net_route_uuid"
net_route_offer() { ipc smoke readMatchingDescendant panel vgs.network Callout objectName network-router "$1"; }
net_route_ready() { net_snapshot | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["routerReady"])'; }
net_route_calls() {
  device_calls nmcli | py_reply 'import json,sys
calls = json.load(sys.stdin)[int(sys.argv[1]):]
print(json.dumps([c for c in calls if c[:2] in (["device","modify"],["device","reapply"],["connection","modify"])]))' "$net_route_start"
}
net_route_waiting() { [[ -e $devices_dir/network-route-release.waiting ]] && echo held || echo waiting; }
net_route_press() {
  rm -f -- "$devices_dir/network-route-release" "$devices_dir/network-route-release.waiting"
  device_reply nmcli 0 "" "${net_route_modify[@]}"
  python3 - "$devices_dir/replies/nmcli.json" "${net_route_modify[@]}" <<'PYROUTE'
import json, os, sys
path, argv = sys.argv[1], sys.argv[2:]
rows = json.load(open(path))
next(row for row in rows if row["argv"] == argv)["wait"] = "network-route-release"
json.dump(rows, open(path + ".next", "w"))
os.replace(path + ".next", path)
PYROUTE
  net_route_start="$(device_calls nmcli | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')" || return 1
  expect_poll "$1: the router is offered" true net_route_offer visible
  expect_poll "$1: the action is ready" true net_route_offer enabled
  click_in vgs:panel panel vgs.network RowAction 'Use it for the internet' || { fail "$1: the router action could not be pressed"; return 1; }
  expect_poll "$1: the write reaches the barrier" held net_route_waiting || return 1
  expect "$1: only the active route is added" '[["device", "modify", "wlan0", "+ipv4.routes", "0.0.0.0/0 10.110.0.1"]]' net_route_calls
}
net_route_open() {
  expect "$1: the panel opens" ok ipc shell summon panel vgs.network '{}' || return 1
  expect_poll "$1: the panel is mounted" shown net_shown panel || return 1
  expect_poll "$1: the centred layer is ready for the click" 1 layer_count vgs:panel || return 1
  summon_drawn panel vgs.network || { fail "$1: the panel never drew a frame"; return 1; }
  expect_poll "$1: the lease is read" true net_route_offer visible
}
net_route_close() {
  expect "$1: the panel closes" ok ipc shell hide panel vgs.network
  expect_poll "$1: the last scan lease ends" 0 net_leases
}
net_route_reply "$net_route_lease"
net_route_open "Disabled connectivity checks" || return 1
expect "the notice says that the network is not used for the internet" '"This network is connected, but this computer does not use it for the internet."' net_route_offer text
expect "the notice offers one action" '"Use it for the internet"' net_route_offer linkText
net_expect_fixture "the router action can check connectivity" full || return 1
expect_poll "the earlier connectivity check ends" false net_probe_running
net_route_press "Use it for the internet" || return 1
net_checks_before="$(net_native_checks)"
net_route_reply "$net_route_after"
touch "$devices_dir/network-route-release"
expect_poll "the route readback completes" True net_route_ready
expect "the restored route clears the notice" false net_route_offer visible
expect "a working router shows no diagnosis" '""' net_route_offer text
expect "a working router offers no action" '""' net_route_offer linkText
expect_poll "the route triggers a fresh connectivity check" yes net_check_progress
expect "a working router leaves the connection online" '"connected"' net_state
expect "the saved profile and other routes stay untouched" '[["device", "modify", "wlan0", "+ipv4.routes", "0.0.0.0/0 10.110.0.1"]]' net_route_calls
net_expect_fixture "the router cases restore disabled checks" checks-off || return 1
net_route_reply "${net_route_lease/routers = 10.110.0.1/requested_routers = 1}"
expect "the user requests a new reading without a router" ok ipc vgs.network invoke action '{"kind":"check-connectivity"}'
expect_poll "the missing router read completes" True net_route_ready
expect "no router offers no action" '""' net_route_offer linkText
expect "no router shows no diagnosis" '""' net_route_offer text
expect "the action refuses a supplied router" 'refused: router=unavailable' ipc vgs.network invoke action '{"kind":"use-router","router":"10.110.0.1"}'
net_expect_fixture "the Wi-Fi disconnects" drop-active || return 1
expect_poll "the Wi-Fi is disconnected" False net_joined
net_route_reply "${net_route_lease/ActiveConnection\/17/ActiveConnection\/19}"
expect "the same Wi-Fi reconnects" ok net_activate
expect_poll "the new visit offers the router again" true net_route_offer visible
device_reply nmcli 0 "" device reapply wlan0
net_route_press "Switch during the write" || return 1
net_route_reply "${net_route_after/ActiveConnection\/17/ActiveConnection\/20}"
touch "$devices_dir/network-route-release"
expect_poll "the changed activation restores its saved settings" '[["device", "modify", "wlan0", "+ipv4.routes", "0.0.0.0/0 10.110.0.1"], ["device", "reapply", "wlan0"]]' net_route_calls
expect_poll "the switch still reports the failed change" true ipc smoke readMatchingDescendant panel vgs.network Callout objectName network-problem visible
net_route_reply "$net_route_lease"
expect "the next visit reads the ignored router" ok ipc vgs.network invoke action '{"kind":"check-connectivity"}'
device_reply nmcli 1 "" device reapply wlan0
net_route_press "Failed restoration" || return 1
net_route_close "Failed restoration"
touch "$devices_dir/network-route-release"
expect_poll "the closed view still restores the device" '[["device", "modify", "wlan0", "+ipv4.routes", "0.0.0.0/0 10.110.0.1"], ["device", "reapply", "wlan0"]]' net_route_calls
expect_poll "the failed restoration is reported" '"VGS could no longer confirm the router change. NetworkManager could not reapply the saved settings. Reconnect to restore them."' net_problem
net_route_reply ""
expect "the router cases clear their notice" ok ipc vgs.network invoke action '{"kind":"cancel"}'
# Controls: a widget that toggles without its anchor opens the centred
# layer, and a body that draws a line while loading moves the row under it.
# The same copy holds the details controls, read after these.
net_copy="$home/.config/vgshell/plugins/vgs.network"
net_copy_plugin
net_control wired
net_control details
rescan "the dropdown and layout controls are discovered"
expect_poll "the controls' service publishes the wired devices" '[["enp10s0", "connected"], ["enp11s0", "no-cable"]]' net_wired
net_widget_click || fail "the click on the control widget failed"
expect_poll "the control widget opens its panel" shown net_shown panel
expect_poll "control: a widget without its anchor opens the centred layer" 1 layer_count vgs:panel
expect "the control's panel closes" ok ipc shell hide panel vgs.network
expect_poll "the control's panel is gone" hidden net_shown panel
net_details_layout "Details control"
expect "control: a line drawn while loading moves the row under it" moved-while-loading printf '%s\n' "${net_layout%% *}"
# The details controls: an address read for a device that is not listed, a
# row revealed before its details, details apart from their row, Back
# without the keyboard's second hand-off, a layout that reveals the details
# wherever the user scrolled, a Wi-Fi reading that outlives its connection,
# and closed details that keep their height.
expect "System opens the returned-device control" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the returned-device control lists the wired devices" '[["enp10s0", true], ["enp11s0", true]]' net_wired_listed window
expect "the returned-device control scrolls to enp10s0" scrolled net_reveal
click_in "window:System Settings" window vgs.network NavigationRow enp10s0 || fail "the click on the returned-device control failed"
expect_poll "the returned-device control draws its details" '{"visible":true,"rows":[["IPv4 address","192.0.2.10/24"]]}' ipc smoke networkDetails window
net_expect_fixture "the control's device leaves under its details" unwired || return 1
expect_poll "the control's details leave with their device" no-section ipc smoke networkDetails window
net_expect_fixture "the control's device returns" wired || return 1
expect_poll "the returned-device control lists the devices again" '[["enp10s0", true], ["enp11s0", true]]' net_wired_listed window
# The service reads one device at a time, in the order asked, so this
# answer follows that of any read the returned device asked for.
device_reply nmcli 0 'GENERAL.DEVICE:enp11s0' -t device show enp11s0
expect "a later read is asked for" ok ipc vgs.network invoke details enp11s0
expect_poll "the later read answers" ready net_detail_state enp11s0
expect "with an unlisted device read, the returned device is not asked for" unread net_detail_state enp10s0
net_returned_control() { (failures=0 behaviour_failures=0; expect "the returned device's details are read again" '{"visible":true,"rows":[["IPv4 address","192.0.2.10/24"]]}' ipc smoke networkDetails window >"$sandbox/network-returned-control.log"; echo "$failures"); }
expect "control: with an unlisted device read, the returned device's details assertion fails" 1 net_returned_control
control_output "$sandbox/network-returned-control.log"
expect "System closes the returned-device control" ok ipc shell hide window vgs.system
expect_poll "the returned-device control's pane is gone" hidden net_shown window
expect_poll "the details controls' network is joined" True net_joined
expect "the reveal control's flyout opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the reveal control's list takes the keyboard" true ipc smoke activeFocusWithin panel vgs.network NetworkBody
net_pick_details "Reveal control" panel 'Share QR code' "$net_joined_facts"
expect_poll "the reveal control's card lands" false ipc smoke readDescendant panel vgs.network Pane cardGrowing
expect_poll "control: a row revealed before its details is cut" cut net_row_shown panel 'VGS Smoke Wi-Fi'
expect "the reveal control's flyout closes" ok ipc shell hide panel vgs.network
expect_poll "the reveal control's flyout is gone" hidden net_shown panel
expect "System opens the details controls" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the details controls list the joined network" '[["VGS Smoke Wi-Fi", 82, true, true]]' net_rows window
net_tab_to_list || { fail "Tab did not reach the details controls' Wi-Fi list"; return 1; }
net_pick_details "Details controls" window 'Share QR code' "$net_joined_facts" away
# The body records whether its window lacked the keyboard as Back took the
# focus, and the control's copy never clears that record.
expect "the details controls' Back took the focus before the keyboard returned" true ipc smoke readDescendant window vgs.network NetworkBody backWaits
expect_poll "control: without the second hand-off Back holds the keyboard with no ring" '["Button","Back to networks",false,false,true]' ipc smoke focused window vgs.network
expect_poll "the details controls' addresses are read again" ready net_detail_state wlan0
expect "control: details apart from their network's row do not stand under it" apart net_details_side window 'VGS Smoke Wi-Fi'
net_open_height="$(net_list_height window)" || net_open_height=unread
net_scroll_away || fail "the details controls' page did not scroll away from its details"
net_expect_fixture "the details controls' network is left" drop-active || return 1
expect_poll "the details controls draw the left network's facts" "{\"visible\":true,\"rows\":[$net_saved_facts]}" ipc smoke networkDetails window
net_scroll_at saved || return 1
net_saved_y="$net_y"
net_saved_extent="$net_extent"
net_address_reply 192.0.2.3
expect "the details controls join the network again" ok net_activate
expect_poll "control: a reading that outlives its connection draws the old address" "{\"visible\":true,\"rows\":[$net_joined_facts]}" ipc smoke networkDetails window
expect_poll "control: a layout that always reveals the details pulls the page back" moved net_scrolled
type_keys -k Escape
expect_poll "Escape closes the details controls' details" no-section ipc smoke networkDetails window
net_expect_fixture "the details controls end their connection" drop-active || return 1
expect_poll "the details controls' network is disconnected" False net_joined
expect "the details controls forget their profile" ok net_do forget
expect_poll "the details controls' profile is gone" False net_known
expect "control: closed details that keep their height leave the list as tall as with them open" "$net_open_height" net_list_height window
expect "System closes the details controls" ok ipc shell hide window vgs.system
expect_poll "the details controls' pane is gone" hidden net_shown window
net_drop_plugin_copy
rescan "the shipped plugin is restored after the dropdown controls"
expect_poll "the restored service publishes the wired devices" '[["enp10s0", "connected"], ["enp11s0", "no-cable"]]' net_wired
touch -- "$net_hold"
expect "a wired device's details are asked for" ok ipc vgs.network invoke details enp10s0
expect "Wi-Fi details are taken during that read" ok ipc vgs.network invoke details wlan0
expect "the Wi-Fi read waits for the wired one" loading net_detail_state wlan0
rm -f -- "${net_hold:?}"
expect_poll "the wired read answers" ready net_detail_state enp10s0
expect_poll "the waiting Wi-Fi read answers" ready net_detail_state wlan0
expect "System opens for a device that leaves" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the leaving device's pane is mounted" shown net_shown window
expect_poll "the leaving device's pane lists it" '[["enp10s0", true], ["enp11s0", true]]' net_wired_listed window
expect "the leaving device scrolls into view" scrolled net_reveal
click_in "window:System Settings" window vgs.network NavigationRow enp10s0 || fail "the leaving device's row could not be clicked"
expect_poll "the leaving device's details draw" '{"visible":true,"rows":[["IPv4 address","192.0.2.10/24"]]}' ipc smoke networkDetails window
net_expect_fixture "the device leaves under its details" unwired || return 1
expect_poll "the details leave with their device" no-section ipc smoke networkDetails window
net_expect_fixture "the device returns" wired || return 1
expect_poll "the returned device's details are read again" '{"visible":true,"rows":[["IPv4 address","192.0.2.10/24"]]}' ipc smoke networkDetails window
expect "System closes after the device returned" ok ipc shell hide window vgs.system
expect_poll "the returned device's pane is gone" hidden net_shown window
net_expect_fixture "the mock removes the Ethernet devices" unwired || return 1
expect_poll "Network lists no wired device" '[]' net_wired
expect_poll "Network is disconnected again" '"offline"' net_state

net_copy="$home/.config/vgshell/plugins/vgs.network"
net_copy_plugin
rescan "the disposable service source is discovered"
expect_poll "the disposable service is ready" '"offline"' net_state
net_expect_fixture "the reason controls restore a saved profile without a password" prepare || return 1
net_control prompt-reason
rescan "the missing dialog reason control is discovered"
expect_poll "the dialog reason control is ready" '"offline"' net_state
expect "the dialog reason control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the dialog reason control is mounted" shown net_shown panel
net_reprompt "Missing reason control" || return 1
net_reason_control() { (failures=0 behaviour_failures=0; net_saved_reason control >"$sandbox/network-reason-control.log"; echo "$failures"); }
expect "control: the missing message fails the same dialog reason assertion" 1 net_reason_control
control_output "$sandbox/network-reason-control.log"
expect "the dialog reason control closes" ok ipc shell hide panel vgs.network
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control duplicate-hint
rescan "the duplicate list hint control is discovered"
expect_poll "the list hint control is ready" '"offline"' net_state
expect "the list hint control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the list hint control is mounted" shown net_shown panel
net_reprompt "Duplicate hint control" || return 1
net_hint_control() { (failures=0 behaviour_failures=0; net_hint_suppressed control >"$sandbox/network-hint-control.log"; echo "$failures"); }
expect "control: the duplicate hint fails the same single-reason assertion" 1 net_hint_control
control_output "$sandbox/network-hint-control.log"
expect "the list hint control closes" ok ipc shell hide panel vgs.network
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control close-prompt
rescan "the prompt-close cancellation control is discovered"
expect_poll "the prompt-close control is ready" '"offline"' net_state
expect "the prompt-close control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the prompt-close control is mounted" shown net_shown panel
net_reprompt "Close cancellation control" || return 1
expect "the prompt-close control closes" ok ipc shell hide panel vgs.network
expect_poll "the prompt-close control destroys its view" absent ipc smoke networkField panel
net_close_prompt_control() { (failures=0 behaviour_failures=0; net_closed_prompt control >"$sandbox/network-close-prompt-control.log"; echo "$failures"); }
expect "control: skipped cancellation fails the same null-prompt assertion" 1 net_close_prompt_control
control_output "$sandbox/network-close-prompt-control.log"
expect "the prompt-close control reopens" ok ipc shell summon panel vgs.network '{}'
expect_poll "control: the retained service prompt returns on reopen" true net_dialog panel
expect "the row cancels the control prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
expect "the prompt-close control closes after cleanup" ok ipc shell hide panel vgs.network
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
rescan "the shipped prompt cancellation is restored"
expect_poll "the restored prompt service is ready" '"offline"' net_state
expect "System opens the rebuild cancellation test" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the rebuild cancellation pane is mounted" shown net_shown window
net_join_close_test private-cleaned idle rebuild || return 1
net_control join-identity
rescan "the enterprise field mapping control is discovered"
expect_poll "the enterprise mapping control is ready" '"offline"' net_state
expect "System remounts the enterprise mapping control" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the enterprise mapping control pane is mounted" shown net_shown window
net_expect_fixture "the control adds scanned enterprise input" enterprise || return 1
expect_poll "the control sees the scanned enterprise network" True net_enterprise_seen
net_enterprise_submit_test no peap invalid
net_expect_fixture "the control removes its enterprise input" unenterprise || return 1
cp -- "$repo/shell/plugins/vgs.network/NetworkJoin.qml" "$net_copy/NetworkJoin.qml"
net_control join-cancel
rescan "the form cancellation control is discovered"
expect_poll "the cancellation control finishes its backend probes" '"offline"' net_state
expect "System opens the cancellation control" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the cancellation control pane is mounted" shown net_shown window
net_join_close_test invalid join || return 1
# Releasing the fake's barrier lets its failed activation finish normally.
python3 - "$net_join_dir/world.json" <<'PYJOINRELEASE'
import json,pathlib,sys,tempfile
p=pathlib.Path(sys.argv[1]);world=json.loads(p.read_text());world["hold"]=None
with tempfile.NamedTemporaryFile("w",dir=p.parent,delete=False) as updated:
    json.dump(world,updated)
pathlib.Path(updated.name).replace(p)
PYJOINRELEASE
expect_poll "the released control cleans its UUID" private-cleaned net_join_record
expect_poll "the released control ends its operation" idle net_action
expect "System closes the cancellation control" ok ipc shell hide window vgs.system
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_copy/Service.qml"
net_control reprompt
rescan "the reprompt control is discovered"
expect_poll "the control's service is built" True record_exists vgs.network
expect_poll "the reprompt control retains the saved profile" True net_known
expect "the control's flyout opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the control's flyout is shown" shown net_shown panel
expect_poll "the reprompt control lists its saved disconnected network" '[["VGS Smoke Wi-Fi", 82, true, false]]' net_rows panel
expect_poll "the reprompt control finishes its backend probes" '"offline"' net_state
expect "the control connects the saved profile" ok net_do connect
expect_poll "the control has an activation to fail" connect net_action
net_expect_fixture "the control emits the wrong password failure" fail || return 1
expect_poll "control: a bare retry provides no password prompt" none net_prompt
expect "the control closes" ok ipc shell hide panel vgs.network
net_expect_fixture "the failed control activation is removed" drop-active || return 1
# An empty submitted PSK must not satisfy the mock's exact secret check.
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_copy/Service.qml"
net_control empty-psk
rescan "the empty-PSK control is discovered"
expect "the empty-PSK control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the empty-PSK control finishes its backend probes" '"offline"' net_state
expect "the empty-PSK control first uses the saved profile" ok net_do connect
expect_poll "the empty-PSK control reaches Connecting" True net_changing
net_expect_fixture "the empty-PSK control needs a password" fail || return 1
expect_poll "the empty-PSK control has a password field" prompt net_prompt
net_expect_fixture "the empty-PSK control removes its failed activation" drop-active || return 1
type_keys network-smoke-joined-secret
type_keys -k Return
expect_poll "control: an empty submitted PSK stays Connecting" True net_changing
expect "control: an empty PSK does not join" False net_joined
net_expect_fixture "the empty-PSK control ends its failed request" fail || return 1
net_expect_fixture "the empty-PSK control removes the activation" drop-active || return 1
expect "the empty-PSK control cancels its prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
expect "the empty-PSK control closes" ok ipc shell hide panel vgs.network
# The prompt's controls, in one copy: the password field planted in the
# body, outside the dialog, and a prompt that reads no scrolled view.
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control prompt-outside
rescan "the prompt controls are discovered"
expect_poll "the prompt controls finish their backend probes" '"offline"' net_state
expect "System opens the prompt controls" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the prompt controls' pane is mounted" shown net_shown window
net_reprompt "Prompt controls" || return 1
expect_poll "the prompt controls focus the planted field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField window
expect "control: a field outside the dialog is not the dialog's own" false ipc smoke activeFocusWithin window vgs.network Dialog
net_follow_shorten || return 1
net_follows_control="$(net_dialog_follows window)" || net_follows_control=unread
expect "control: a prompt that reads no view stays put on a scrolled page" fixed printf '%s\n' "${net_follows_control%% *}"
net_follow_restore
expect "the prompt controls cancel their prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
expect_poll "the prompt controls hold no prompt" none net_prompt
expect "System closes the prompt controls" ok ipc shell hide window vgs.system
expect_poll "the prompt controls' pane is gone" hidden net_shown window
# The focus controls, in one copy: no hand-off to the dialog when it shows,
# and the page left enabled behind it.
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control prompt-focus
rescan "the focus controls are discovered"
expect_poll "the focus controls finish their backend probes" '"offline"' net_state
expect "the focus controls' dropdown opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the focus controls' list takes the keyboard" true ipc smoke activeFocusWithin panel vgs.network NetworkBody
net_share_prompt "Focus controls" || return 1
type_keys partial
expect "control: with no hand-off the text typed after Share misses the field" '{"masked":true,"length":0,"focused":false}' ipc smoke networkField panel
expect "the focus controls cancel the dropdown's prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
expect_poll "the focus controls' dropdown holds no prompt" none net_prompt
expect "the focus controls' dropdown closes" ok ipc shell hide panel vgs.network
expect "System opens the focus controls" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
expect_poll "the focus controls' pane is mounted" shown net_shown window
net_reprompt "Focus controls in System" || return 1
expect_poll "the focus controls' System dialog shows" true net_dialog window
# The prompt Dialog draws its title; the Hotspot group's empty fields come
# first on the page.
click_scoped_in 'window:System Settings' window vgs.network Dialog 'Wi-Fi password' TextField "" || fail "the click on the focus controls' field failed"
type_keys partial
expect_poll "the focus controls' field takes the typed text" '{"masked":true,"length":7,"focused":true}' ipc smoke networkField window
net_search_click || fail "the click on the focus controls' System search failed"
expect_poll "the focus controls' search takes the keyboard" '[false, false]' net_dialog_focus window
net_tab_to_body || fail "Tab from the focus controls' System search never reached the network body"
expect_poll "control: Tab from the search reaches a page left enabled behind the dialog" '[false, true]' net_dialog_focus window
expect "the focus controls cancel the System prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
expect_poll "the focus controls hold no prompt" none net_prompt
expect "System closes the focus controls" ok ipc shell hide window vgs.system
expect_poll "the focus controls' pane is gone" hidden net_shown window
# The scrim's control: the Scrim parented back to the body.
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control prompt-scrim
rescan "the scrim control is discovered"
expect_poll "the scrim control finishes its backend probes" '"offline"' net_state
net_widget_click || fail "the click on the Network widget for the scrim control failed"
expect_poll "the scrim control's dropdown opens" shown net_shown panel
summon_drawn panel vgs.network || fail "the scrim control's dropdown never drew a frame"
net_reprompt "Scrim control" || return 1
expect_poll "the scrim control's dialog shows" true net_dialog panel
net_scrim_control="$(net_scrim_covers)" || net_scrim_control=unread
expect "control: a scrim in the body leaves the header and footer undimmed" partial printf '%s\n' "${net_scrim_control%% *}"
net_switch_click network-wifi-switch || fail "the click on the scrim control's Wi-Fi switch failed"
expect_poll "control: the Wi-Fi switch over a body scrim turns Wi-Fi off" False net_radio
expect "the scrim control restores Wi-Fi" ok ipc vgs.network invoke action '{"kind":"radio"}'
expect_poll "the scrim control's Wi-Fi is back on" True net_radio
expect_poll "the scrim control lists the saved network again" True net_known
expect "the scrim control closes" ok ipc shell hide panel vgs.network
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
# These mutations make the production scanner and keyboard checks red.
net_control scanner-keyboard
rescan "the scanner and keyboard controls are discovered"
expect_poll "the keyboard control finishes its backend probes" '"offline"' net_state
expect "the keyboard control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the keyboard control takes focus" true ipc smoke activeFocusWithin panel vgs.network NetworkBody
type_keys -k Return
expect_poll "control: the disabled keyboard route consumes Enter" '"Keyboard control consumed Enter."' ipc smoke readDescendant panel vgs.network NetworkBody localProblem
expect "control: Enter without activation leaves the connection idle" idle net_action
expect "the scanner control closes" ok ipc shell hide panel vgs.network
expect_poll "control: a scanner left enabled is observable after close" '{"leases":0,"device":null,"scanning":true}' ipc smoke networkScan
# Restoring all other code makes the owner-retention control independent.
cp -- "$repo/shell/plugins/vgs.network/Service.qml" "$net_copy/Service.qml"
cp -- "$repo/shell/plugins/vgs.network/NetworkBody.qml" "$net_copy/NetworkBody.qml"
net_control retain-qr
rescan "the QR owner-retention control is discovered"
expect "the QR control opens" ok ipc shell summon panel vgs.network '{}'
expect_poll "the QR control takes list focus" true ipc smoke activeFocusWithin panel vgs.network NetworkBody
type_keys -k Menu
expect_poll "the QR control's menu opens" true ipc smoke readDescendant panel vgs.network Menu opened
expect_poll "the QR control's menu selects Share QR code" '["Share QR code"]' net_menu_end
type_keys -k Return
expect_poll "the QR control reaches the same ready state" ready net_qr_state panel
expect "the QR control observer retains its view" ok ipc smoke networkRememberShare panel
type_keys -k Return
expect_poll "control: a closed QR view stays retained" true ipc smoke networkRememberedShareAlive
expect "control: the retained QR owner fails the zero-owner reading" 1 net_qr_owner_count
net_qr_retained_control() { (failures=0 behaviour_failures=0; net_qr_released retained >"$net_qr_dir/retained-control.log"; echo "$failures"); }
expect "control: the retained QR owner fails the same release check" 1 net_qr_retained_control
control_output "$net_qr_dir/retained-control.log"
expect "the retained QR control closes its flyout" ok ipc shell hide panel vgs.network
net_drop_plugin_copy
rescan "the shipped plugin is restored"
expect "Network disables after its row" ok ipc shell setPluginEnabled vgs.network false
expect_poll "Network releases its service build record" False record_exists vgs.network
user_config_restore "$net_saved"
expect "the row restores the configuration" ok ipc shell reloadConfig
net_release_inputs || { fail "network: the shared fixture inputs could not be restored"; return 1; }
smoke_row_abandon=()
