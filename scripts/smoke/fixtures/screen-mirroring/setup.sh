# The row and scene use the same private receiver and discovery process.
sm_id=vgs.screen-mirroring
sm_dir="$shim/mirroring"
sm_acquired=false
sm_tools=(cast-helper avahi-browse doubletake uxplay)
sm_read() { ipc smoke readInstance "$1" "$sm_id" "$2"; }
sm_action() { ipc smoke invokeInstance panel "$sm_id" "$1" "${2:-}"; }
sm_file() { [[ -s $sm_dir/$1 ]] && echo ready || echo waiting; }
sm_receiver_phase() {
  ipc smoke statusValues "$sm_id" | py_reply 'import json,sys; print((json.load(sys.stdin).get("receiver") or {}).get("phase", "absent"))'
}
sm_receiver_switch() { ipc smoke readMatchingDescendant panel "$sm_id" Switch objectName airplay-receiver checked; }
sm_receiver_code() { ipc smoke readMatchingDescendant panel "$sm_id" Label objectName airplay-code visible; }
sm_receiver_ready() {
  local block
  block="$(sm_read service receiverBlock)" || return
  if [[ $block == '""' ]]; then echo true; else echo false; fi
}
sm_receiver_network() { # up|down
  [[ $1 == up || $1 == down ]] || return 1
  "${shell_env[@]}" python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "wifi-$1"
}

# UxPlay 1.73.7's uxplay.cpp banner, legacy ports, device ID and client
# registration, httpd.c's listener result and raop_handlers.h's pairing.
# Receiver markers live in the private shim tree shared with the Node test.
sm_install_receiver() { # SHIM
  local dir="$1/mirroring"
  cat >"$dir/uxplay" <<'PY' || return
#!/usr/bin/python3 -I
import fcntl
import os
from pathlib import Path
import signal
import sys
import time

root = Path(__file__).parent / "mirroring"
args = sys.argv[1:]
if args in (["--version"], ["-v"]):
    print('UxPlay version 1.73.7; for help, use option "-h"')
    sys.exit(0)
if (len(args) != 11 or args[:1] != ["-rc"] or args[2] != "-n"
        or args[4:6] != ["-nh", "-reg"] or args[7] != "-key"
        or args[9:] != ["-pin", "-p"] or Path(args[1]).read_bytes() != b"pin\np\n"):
    sys.exit(2)
lock = (root / "receiver-lock").open("w")
fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
for path in (args[6], args[8]):
    Path(path).touch()

def stop(_signal, _frame):
    (root / "receiver-stop").touch()
    sys.exit(0)

signal.signal(signal.SIGTERM, signal.SIG_IGN if (root / "receiver-stall").exists() else stop)
(root / "receiver-args").write_text("\n".join(args))
(root / "receiver-start").write_text(str(os.getpid()))
print("UxPlay 1.73.7: An Open-Source AirPlay mirroring and audio-streaming server.")
print("using network ports UDP 7011 6001 6000 TCP 7100 7000 7001")
print("using system MAC address 02:10:20:30:40:50")
if (root / "receiver-bind-fail").exists():
    print("*** ERROR: Error initialising socket 98")
elif (root / "receiver-listen-fail").exists():
    print("*** ERROR: Error listening to IPv4 socket")
else:
    print("Initialized server socket(s)")
print("private receiver stderr 0421", file=sys.stderr)
while True:
    if (root / "receiver-pin").exists():
        (root / "receiver-pin").unlink()
        print('*** CLIENT MUST NOW ENTER PIN = "0123" AS AIRPLAY PASSWORD')
        print("client sent PAIR-PIN-START request")
        print("private receiver stdout 0421")
        print('*** CLIENT MUST NOW ENTER PIN = "123" AS AIRPLAY PASSWORD')
        print('*** CLIENT MUST NOW ENTER PIN = "0421" AS AIRPLAY PASSWORD extra')
        print('x' * 6000 + '*** CLIENT MUST NOW ENTER PIN = "0421" AS AIRPLAY PASSWORD')
        print('*** CLIENT MUST NOW ENTER PIN = "0421" AS AIRPLAY PASSWORD')
    if (root / "receiver-clear").exists():
        (root / "receiver-clear").unlink()
        print("registered new client: private device DeviceID = private PK = \nprivate key")
    if (root / "receiver-crash").exists():
        (root / "receiver-crash").unlink()
        print("private crash 0421", file=sys.stderr)
        os._exit(17)
    time.sleep(0.02)
PY
  chmod 700 -- "$dir/uxplay" || return
  ln -- "$dir/uxplay" "$1/uxplay"
}

sm_setup() {
  local tool fixture
  for tool in "${sm_tools[@]}"; do
    if [[ $(shell_resolves "$tool") != none || -e $shim/$tool || -L $shim/$tool ]]; then
      fail "Mirror: a host command would be reachable for $tool"
      return 1
    fi
  done
  mkdir -m 700 -- "$sm_dir" || return
  sm_acquired=true
  sm_install_receiver "$shim" || return
  if [[ ${2:-9} == 8 ]]; then touch "$sm_dir/protocol8"; fi
  install -m 700 -- "$1/scripts/smoke/fixtures/mirroring.py" "$sm_dir/mirroring.py" || return
  spawn "$sm_dir/receiver.log" "${shell_env[@]}" "$sm_dir/mirroring.py" || return
  sm_pid="$spawn_pid"
  expect_poll "The private TV accepts loopback connections" ready sm_file port
  [[ -s $sm_dir/port ]] || return 1
  for tool in "${sm_tools[@]}"; do
    fixture="$sm_dir/mirroring.py"
    if [[ $tool == uxplay ]]; then fixture="$sm_dir/uxplay"; fi
    if [[ $(shell_resolves "$tool") != "$shim/$tool" || ! $shim/$tool -ef $fixture ]]; then
      fail "Mirror: $tool does not resolve to the stand-in"
      return 1
    fi
  done
  device_reply systemctl 0 "" is-active --quiet avahi-daemon.service || return
  device_reply systemctl 3 inactive is-active -- firewalld.service || return
  rescan "The shell reads the four stand-ins" --allow-plain-ok
  expect "Screen mirroring is enabled" ok ipc shell setPluginEnabled "$sm_id" true
  expect_poll "The mirroring service is built" True record_exists "$sm_id"
  expect "The mirroring widget is placed" ok ipc shell setPluginPlaced "$sm_id" true
  expect_poll "The bar draws the widget" true sm_read service barPresented
  expect_poll "The service has no idle helper" false sm_read service helperRunning
}

sm_open() {
  click_centre "$(bar_key)" "$sm_id" || { fail "The mirroring widget did not open"; return 1; }
  expect_poll "The panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "The panel lists the dual TV and the Roku" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' \
    sm_read_devices
}
sm_read_devices() {
  sm_read panel devices | py_reply 'import json,sys; print(json.dumps([x["id"] for x in json.load(sys.stdin)]))'
}
# Each TV the open menu draws, with whether a press on it can start.
sm_tvs() {
  ipc smoke itemValues panel "$sm_id" DeviceRow visible,text,clickable | py_reply 'import json,sys
print(json.dumps([[row["text"],row["clickable"]] for row in json.load(sys.stdin) if row["visible"]]))'
}
# The unanchored panel is a layer. As in themes.sh, use its compositor
# position with the window-local box and let point_item settle the hover.
sm_segment_box() {
  local rect layer
  rect="$(ipc smoke windowGeometry panel "$sm_id" "${2:-QQuickButton}" "$1")" || return 1
  if [[ $rect == absent ]]; then echo absent; return; fi
  layer="$(surface_box vgs:panel)" || return 1
  python3 -c 'import json,sys; l,r=map(json.loads,sys.argv[1:]); print(json.dumps([l[0]+r[0],l[1]+r[1],r[2],r[3]]))' "$layer" "$rect"
}
sm_segment_ready() {
  sm_segment_box "$1" | py_reply 'import sys; print(sys.stdin.read().startswith("["))'
}
sm_receiver_click() {
  local shown
  shown="$(ipc smoke revealText panel "$sm_id" Switch "")" || return
  [[ $shown == unscrolled || $shown =~ ^[0-9]+([.][0-9]+)?$ ]] || return 1
  (
    smoke_poll_scope=$((smoke_poll_scope + 1))
    control_box() { sm_segment_box "$4" Switch; }
    click_item panel "$sm_id" Switch ""
  )
}
sm_segment_click() {
  expect_poll "The $1 segment appears" True sm_segment_ready "$1"
  (
    smoke_poll_scope=$((smoke_poll_scope + 1))
    control_box() { sm_segment_box "$4"; }
    click_item panel "$sm_id" QQuickButton "$1" && exit 0
    printf 'Mirror: refused segment=%s box=%s hovered=%s pointer=[%s]\n' "$1" \
      "$(sm_segment_box "$1")" "$(control_hovered panel "$sm_id" QQuickButton "$1")" "$(hypr cursorpos)" >&2
    exit 1
  )
}

sm_cleanup() {
  local tool fixture
  [[ $sm_acquired == true ]] || return 0
  if [[ -n ${sm_pid:-} ]]; then
    display_record_call stop-process "$sm_pid" "$BASHPID" "$stop_lock_wait_s" >/dev/null || return
    wait "$sm_pid" 2>/dev/null || :
    sm_pid=""
  fi
  for tool in "${sm_tools[@]}"; do
    fixture="$sm_dir/mirroring.py"
    if [[ $tool == uxplay ]]; then fixture="$sm_dir/uxplay"; fi
    if [[ $shim/$tool -ef $fixture ]]; then
      rm -- "$shim/$tool" || return
    fi
    if [[ $(shell_resolves "$tool") != none ]]; then
      fail "Mirror: $tool leaked through the private search path"
      return 1
    fi
  done
  device_reply_clear systemctl || return
  rm -rf -- "${sm_dir:?}"
  sm_acquired=false
}

# The lock, Fill and Extend rows use the real picker with the same isolated portal
# epoch and PipeWire sources. The caller owns the sandbox paths and cleanup.
sl_save() {
  local file
  sl_dir="$sandbox/mirror-picker-$1"
  mkdir -- "$sl_dir"
  cp -- "$home/.config/vgshell/shell.json" "$sl_dir/shell.saved"
  for file in "$sl_config" "$shim/busctl" "$devices_dir/replies/systemctl.json"; do
    if [[ -L $file || ( -e $file && ! -f $file ) ]]; then
      fail "Mirror picker: fixture path is not an ordinary file: $file"
      return 1
    fi
    if [[ -f $file ]]; then cp -p -- "$file" "$sl_dir/${file##*/}.saved"; fi
  done
}

sl_drop_streams() {
  local name
  [[ ${#sl_streams[@]} -gt 0 ]] || return 0
  for name in "${sl_streams[@]}"; do
    "${shell_env[@]}" pw-cli destroy "$name" >/dev/null || return
  done
  expect_poll "All private Cast nodes have left the graph" 0 sl_node_count
  sl_streams=()
}
sl_node_count() {
  "${shell_env[@]}" pw-dump | py_reply 'import json,sys
print(sum(1 for node in json.load(sys.stdin) if node.get("type") == "PipeWire:Interface:Node"
          and (node["info"].get("props") or {}).get("node.name") in sys.argv[1:]))' "${sl_streams[@]}"
}
sl_restore() {
  local file previous
  if [[ -n $sl_picker_pid ]]; then
    display_record_call stop-process "$sl_picker_pid" "$BASHPID" "$stop_lock_wait_s" >/dev/null || return
    wait "$sl_picker_pid" 2>/dev/null || :
    sl_picker_pid=""
  fi
  sl_drop_streams || return
  ipc smoke sessionUnlock >/dev/null || :
  stop_shell || return
  sm_cleanup || return
  for file in "$sl_config" "$shim/busctl" "$devices_dir/replies/systemctl.json"; do
    previous="$sl_dir/${file##*/}.saved"
    if [[ -f $previous ]]; then cp -p -- "$previous" "$file" || return
    else rm -f -- "$file" || return
    fi
  done
  user_config_restore "$sl_dir/shell.saved" || return
  start_shell "$repo" "$sandbox/mirror-picker-restored.log"
}

sl_epoch() {
  printf 't %s\n' "$1" >"$sl_dir/epoch.next" &&
    mv -T -- "$sl_dir/epoch.next" "$sl_dir/epoch"
}
sl_portal() { # TREE
  local picker
  picker="$(realpath -- "$1/bin/vgshell-share-picker")" || return
  printf 'screencopy {\n    custom_picker_binary = %s\n}\n' "$picker" >"$sl_dir/xdph.conf.next" &&
    mv -T -- "$sl_dir/xdph.conf.next" "$sl_config" &&
    sl_epoch "$(python3 -c 'import time; print(time.time_ns() // 1000 + 1000000)')"
}
sl_portal_setup() {
  cat >"$sl_dir/busctl.next" <<EOF
#!/usr/bin/env bash
[[ \$# == 6 && \$1 == --user && \$2 == get-property && \$3 == org.freedesktop.systemd1 &&
   \$4 == /org/freedesktop/systemd1/unit/xdg_2ddesktop_2dportal_2dhyprland_2eservice &&
   \$5 == org.freedesktop.systemd1.Service && \$6 == ExecMainStartTimestamp ]] || exit 2
cat -- "$sl_dir/epoch"
EOF
  chmod 755 -- "$sl_dir/busctl.next"
  mv -T -- "$sl_dir/busctl.next" "$shim/busctl"
  expect "The epoch read resolves to the private fixture" "$shim/busctl" shell_resolves busctl
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' --user show --property=LoadState --property=ActiveState xdg-desktop-portal-hyprland.service
  sl_portal "$sl_tree"
  sm_setup "$source_repo" "${1:-9}" || return
  expect "Capture is enabled" ok ipc shell setPluginEnabled vgs.capture true
  expect_poll "Capture has the configured picker" ok sl_picker_ready
}

# Capture alone, for the menu. No portal runs here, so its picker setup ends
# in a warning, and turning Capture off again finds no portal to restart and
# leaves no process that waits for one (bin/vgshell-share-picker, release).
# Capture asks for its tools, and the caller answers that notice.
sm_capture_on() {
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=inactive' --user show --property=LoadState --property=ActiveState xdg-desktop-portal-hyprland.service || return
  expect "Capture turns on" ok ipc shell setPluginEnabled vgs.capture true
  expect_poll "Capture has tried its picker setup" warning sl_picker_ready
}
sm_capture_picker() {
  grep -qs custom_picker_binary -- "$home/.config/hypr/xdph.conf" && echo held || echo released
}

# A plugin's tools notice takes the keyboard from every window. Capture
# always raises one when it turns on, since qml-smoke.sh hides tesseract,
# and Lock can raise one after a restart. sm_tools_notices answers each
# with Escape. The scene uses sandbox-shots.sh's close_notices.
# sm_notice prints the notice on the screen, `none`, or `unsettled`.
sm_notice() {
  local shown layers
  shown="$(notice_shown)" && layers="$(layer_count vgs:notice)" || return
  if [[ $layers == 1 && $shown != null ]]; then printf '%s\n' "$shown"
  elif [[ $layers == 0 && $shown == null ]]; then echo none
  else printf 'unsettled shown=%s layers=%s\n' "$shown" "$layers"
  fi
}
sm_notice_after() { # ANSWERED
  local now
  now="$(sm_notice)" || return
  if [[ $now == unsettled* || $now == "$1" ]]; then printf '%s\n' "$now"; else echo settled; fi
}
sm_tools_notices() {
  local answered=""
  # Capture, Lock and Displays can each hold one.
  for _ in 1 2 3 4; do
    expect_poll "The tools notices have settled" settled sm_notice_after "$answered"
    [[ $(sm_notice_after "$answered") == settled ]] || return 1
    answered="$(sm_notice)" || return
    [[ $answered != none ]] || return 0
    expect_poll "The tools notice holds the keyboard" true ipc smoke noticeFocused
    [[ $(ipc smoke noticeFocused) == true ]] || return 1
    type_keys -k Escape || return
  done
  fail "A tools notice still shows after three answers"
  return 1
}

sl_picker_ready() {
  ipc smoke statusValues vgs.capture | py_reply 'import json,sys; print((json.load(sys.stdin).get("sharing") or {}).get("tone"))'
}

sl_phase() {
  ipc smoke statusValues "$sm_id" | py_reply 'import json,sys; print((json.load(sys.stdin).get("mirror") or {}).get("phase"))'
}
sl_choice_type() {
  sm_read service castSource | py_reply 'import json,sys; print((json.load(sys.stdin) or {}).get("type", "unknown"))'
}
sl_request() {
  ipc smoke readDescendant service vgs.capture ShareSession session | py_reply 'import json,sys; print((json.load(sys.stdin) or {}).get("request", {}).get("id", ""))'
}
sl_request_ready() { local id; id="$(sl_request)" && [[ -n $id ]] && echo ready; }
sl_attempt_end() {
  ipc smoke readDescendant service vgs.capture ShareSession sourceObserving
}
sl_picker_open() {
  local log
  sl_serial=$((sl_serial + 1))
  log="$sl_dir/picker-$sl_serial.log"
  spawn "$log" "${shell_env[@]}" PATH="$shell_start_path" \
    XDPH_WINDOW_SHARING_LIST='42[HC>]smoke[HT>]Window[HE>]0[HA>]' timeout 30 "$sl_tree/bin/vgshell-share-picker"
  sl_picker_pid="$spawn_pid"
  expect_poll "The VGS picker asks Capture" ready sl_request_ready
  expect_poll "The picker has drawn" drawn ipc smoke windowDrawn window vgs.capture
}

sl_cancelled() {
  local code=0
  expect "The first picker is cancelled" cancelled ipc vgs.capture invoke share-result "{\"id\":\"$1\"}"
  wait "$sl_picker_pid" || code=$?
  sl_picker_pid=""
  expect "The picker exits without a selection" 1 printf '%s\n' "$code"
}

sl_choose() { # TYPE
  local id choice line log
  sl_picker_open
  log="$sl_dir/picker-$sl_serial.log"
  id="$(sl_request)" || return
  [[ -n $id ]] || return 1
  case "$1" in
    screen) choice="{\"type\":\"screen\",\"output\":\"$screen_name\",\"remember\":false}"; line="[SELECTION]/screen:$screen_name" ;;
    window) choice='{"type":"window","id":"42","remember":false}'; line='[SELECTION]/window:42' ;;
    region) choice="{\"type\":\"region\",\"output\":\"$screen_name\",\"x\":0,\"y\":0,\"width\":64,\"height\":64,\"remember\":false}"; line="[SELECTION]/region:$screen_name@0,0,64,64" ;;
  esac
  expect "Capture sends the $1 selection" ok ipc vgs.capture invoke share-choice "{\"id\":\"$id\",\"choice\":$choice}"
  if ! wait "$sl_picker_pid"; then
    sl_picker_pid=""
    fail "Mirror picker: the picker did not deliver its choice"
    return 1
  fi
  sl_picker_pid=""
  expect "The picker delivers the $1 choice to its caller" "$line" cat -- "$log"
}
sl_node() { # MEDIA_NAME
  sl_serial=$((sl_serial + 1))
  local name="vgs-smoke-mirror-picker-$sl_serial"
  "${shell_env[@]}" pw-cli create-node adapter "{
    factory.name = support.null-audio-sink
    node.name = $name
    media.name = $1-$sl_serial
    media.class = Video/Source
    object.linger = true
  }" >/dev/null || return
  sl_streams+=("$name")
}
sl_stream() {
  sl_node xdph-streaming-smoke-lock || return
  if [[ ${1:-} == second ]]; then return; fi
  # The stand-in only declares casting once its first source is present.
  touch "$sm_dir/frame"
  expect_poll "The private sender is mirroring" mirroring sl_phase
}
sl_start() {
  sm_open
  rm -f -- "$sm_dir/frame" "$sm_dir/cast-start"
  touch "$sm_dir/picker"
  if [[ ${1:-} == extend ]]; then
    expect "The Cast TV accepts Extend" true ipc smoke invokeInstanceArgs service "$sm_id" choose \
      '{"args":["chromecast:abc","extend"]}'
  else
    expect "The Cast TV accepts a start" true sm_action choose chromecast:abc
  fi
  expect_poll "The helper received the start" ready sm_file cast-start
  expect "Capture is observing before the picker opens" true sl_attempt_end
  expect_poll "The sender waits for the picker" connecting sl_phase
  expect "Starting Cast without a source proves nothing" unknown sl_choice_type
  expect "The panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "Discovery stops while the sender stays open" off tail -n 1 -- "$sm_dir/discovery"
}
