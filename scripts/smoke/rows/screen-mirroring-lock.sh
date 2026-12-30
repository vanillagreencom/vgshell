# The VGS picker and the mirror service share a fresh Cast attempt. The
# private TV and the xdph-style PipeWire sources carry no video or audio.
# A whole screen survives lock until its proof disappears. Window, area,
# lost epoch, extra picker and unobserved choices end at lock. The planted
# copy exempts a window and has to fail the same lock assertion.
# loads: scripts/smoke/fixtures/mirroring.py bin/vgshell-share-picker bin/lib/owned-group.py -- loads past a process the row runs
# loads: shell/Core/Capabilities.qml shell/Hosts/ServiceHost.qml shell/plugins/vgs.capture/* shell/plugins/vgs.screen-mirroring/* -- startup and picker files the row observes or copies
set -euo pipefail
devices_ready screen-mirroring-lock || return 0
source "$source_repo/scripts/smoke/fixtures/screen-mirroring/setup.sh"

local sl_dir="$sandbox/mirror-lock" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
local sm_pid="" sl_picker_pid="" sl_serial=0
local -a sl_streams=()
mkdir -- "$sl_dir"
cp -- "$home/.config/vgshell/shell.json" "$sl_dir/shell.saved"
for sl_file in "$sl_config" "$shim/busctl" "$devices_dir/replies/systemctl.json"; do
  if [[ -L $sl_file || ( -e $sl_file && ! -f $sl_file ) ]]; then
    fail "Mirror lock: fixture path is not an ordinary file: $sl_file"
    return 1
  fi
  if [[ -f $sl_file ]]; then cp -p -- "$sl_file" "$sl_dir/${sl_file##*/}.saved"; fi
done

sl_drop_streams() {
  local name
  for name in "${sl_streams[@]}"; do
    "${shell_env[@]}" pw-cli destroy "$name" >/dev/null || return
  done
  sl_streams=()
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
  start_shell "$repo" "$sandbox/mirror-lock-restored.log"
}
smoke_row_abandon=(sl_restore)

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
sm_setup "$source_repo" || return
expect "Capture is enabled" ok ipc shell setPluginEnabled vgs.capture true
sl_picker_ready() {
  ipc smoke statusValues vgs.capture | py_reply 'import json,sys; print((json.load(sys.stdin).get("sharing") or {}).get("tone"))'
}
expect_poll "Capture has the configured picker" ok sl_picker_ready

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
sl_choose() { # TYPE
  local id choice line log
  sl_serial=$((sl_serial + 1))
  log="$sl_dir/picker-$sl_serial.log"
  spawn "$log" "${shell_env[@]}" PATH="$shell_start_path" \
    XDPH_WINDOW_SHARING_LIST='42[HC>]smoke[HT>]Window[HE>]0[HA>]' timeout 30 "$sl_tree/bin/vgshell-share-picker"
  sl_picker_pid="$spawn_pid"
  expect_poll "The VGS picker asks Capture" ready sl_request_ready
  expect_poll "The picker has drawn" drawn ipc smoke windowDrawn window vgs.capture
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
    fail "Mirror lock: the picker did not deliver its choice"
    return 1
  fi
  sl_picker_pid=""
  expect "The picker delivers the $1 choice to its caller" "$line" cat -- "$log"
}
sl_stream() {
  sl_serial=$((sl_serial + 1))
  local name="vgs-smoke-mirror-lock-$sl_serial"
  "${shell_env[@]}" pw-cli create-node adapter "{
    factory.name = support.null-audio-sink
    node.name = $name
    media.name = xdph-streaming-smoke-lock-$sl_serial
    media.class = Video/Source
    object.linger = true
  }" >/dev/null || return
  sl_streams+=("$name")
}
sl_start() {
  sm_open
  expect "The Cast TV accepts a start" true sm_action choose chromecast:abc
  expect_poll "The private sender is mirroring" mirroring sl_phase
  expect "Starting Cast without a source proves nothing" unknown sl_choice_type
  expect "The panel closes" ok ipc shell hide panel "$sm_id"
}
sl_lock() {
  expect "The nested shell locks" ok ipc smoke sessionLockBare
  expect_poll "The mirror reads the lock" true sm_read service locked
}
sl_unlock() {
  expect "The nested shell unlocks" ok ipc smoke sessionUnlock
  expect_poll "The mirror reads the unlock" false sm_read service locked
}
sl_lock_stops() {
  sl_lock
  expect_poll "An unproved whole screen stops at lock" idle sl_phase
  sl_unlock
}

sl_start
sl_choose screen
expect "Picker delivery alone proves nothing" unknown sl_choice_type
sl_stream
expect_poll "Capture proves the current whole screen" screen sl_choice_type
sl_lock
expect "The whole-screen Cast continues at lock" mirroring sl_phase
sl_stream
expect_poll "A second stream revokes the lock exception" idle sl_phase
sl_unlock
sl_drop_streams

for sl_type in window region; do
  sl_start
  sl_choose "$sl_type"
  sl_stream
  expect_poll "Capture reads the $sl_type source" "$sl_type" sl_choice_type
  sl_lock_stops
  sl_drop_streams
done

sl_start
sl_stream
expect_poll "A stream without a picker loses source proof" false sl_attempt_end
sl_lock_stops
sl_drop_streams

sl_start
sl_choose screen
sl_choose screen
expect_poll "A second picker loses source proof" false sl_attempt_end
sl_stream
sl_lock_stops
sl_drop_streams

sl_start
sl_choose screen
read -r _ sl_previous <"$sl_dir/epoch"
sl_epoch "$((sl_previous + 1))"
sl_stream
expect_poll "A changed portal epoch loses source proof" false sl_attempt_end
sl_lock_stops
sl_drop_streams

# The disposable copy changes only the source admitted by the lock gate.
copy_tree mirror-lock-control
sl_tree="$sandbox/tree-mirror-lock-control"
python3 - "$sl_tree/shell/plugins/$sm_id/Service.qml" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
old = "Logic.survivesLock(phase, castSource?.type)"
new = 'Logic.survivesLock(phase, castSource?.type === "window" ? "screen" : castSource?.type)'
source = path.read_text()
assert source.count(old) == 1
path.write_text(source.replace(old, new))
PY
stop_shell
sl_portal "$sl_tree"
start_shell "$sl_tree" "$sl_dir/control-shell.log"
expect_poll "The control's widget is presented" true sm_read service barPresented
expect_poll "The control has the configured picker" ok sl_picker_ready
sl_start
sl_choose window
sl_stream
expect_poll "The control receives a window source" window sl_choice_type
(
  failures=0
  smoke_poll_control=true
  sl_lock_stops >"$sl_dir/control.log"
  printf '%s\n' "$failures"
) >"$sl_dir/control.count"
control_output "$sl_dir/control.log"
expect "The planted window exemption fails exactly once" 1 cat -- "$sl_dir/control.count"
expect "The planted window exemption fails at the lock check" 1 grep -cF "FAIL  An unproved whole screen stops at lock" "$sl_dir/control.log"
expect "The control mirror stops" ok ipc "$sm_id" invoke stop ''
expect_poll "The control returns to idle" idle sl_phase
sl_restore
smoke_row_abandon=()
