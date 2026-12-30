# The VGS picker and the mirror service share a fresh Cast attempt. The
# private TV and the xdph-style PipeWire sources carry no video or audio.
# A whole screen survives lock until its proof disappears. Window, area,
# lost epoch, extra picker and unobserved choices end at lock. The planted
# copy exempts a window and has to fail the same lock assertion. The
# harness's state polls read every 200 ms with their world CPU pressure.
# loads: scripts/smoke/fixtures/mirroring.py bin/vgshell-share-picker bin/lib/owned-group.py -- loads past a process the row runs
# loads: shell/Core/Capabilities.qml shell/Hosts/ServiceHost.qml shell/plugins/vgs.capture/* shell/plugins/vgs.screen-mirroring/* -- startup and picker files the row observes or copies
set -euo pipefail
devices_ready screen-mirroring-lock || return 0
source "$source_repo/scripts/smoke/fixtures/screen-mirroring/setup.sh"

local sl_dir="" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
local sm_pid="" sl_picker_pid="" sl_serial=0
local -a sl_streams=()
sl_save lock || return 1
smoke_row_abandon=(sl_restore)
sl_portal_setup || return 1
if [[ $(plugin_enabled acme.probe) == True ]]; then
  expect "The capability fixture releases the lock" ok ipc shell setPluginEnabled acme.probe false
fi
expect "The lock plugin is enabled" ok ipc shell setPluginEnabled vgs.lock true
expect_poll "The lock service is ready" True record_exists vgs.lock

sl_lock_screens() {
  ipc smoke lockScreens vgs.lock | py_reply 'import json,sys
screens=json.load(sys.stdin)
print(sum(1 for view in screens if view["width"]>0 and view["height"]>0 and view["parts"].get("field")))'
}
sl_lock() {
  expect "The nested shell locks" ok ipc vgs.lock invoke lock ''
  expect_poll "The mirror reads the lock" true sm_read service locked
  expect_poll "The compositor confirms the lock" true ipc smoke readInstance service vgs.lock secure
  expect_poll "The lock has a screen on every output" "$monitors" sl_lock_screens
}
sl_unlock() {
  expect "The nested shell unlocks" ok ipc smoke sessionUnlock
  expect_poll "The mirror reads the unlock" false sm_read service locked
}
sl_lock_stops() {
  sl_lock
  expect_poll "The mirror stops at lock" idle sl_phase
  sl_unlock
}

sl_start
sl_choose screen
expect "Picker delivery alone proves nothing" unknown sl_choice_type
sl_stream
expect_poll "Capture proves the current whole screen" screen sl_choice_type
sl_lock
expect "The whole-screen Cast continues at lock" mirroring sl_phase
sl_stream second
expect_poll "A second stream revokes the lock exception" idle sl_phase
sl_unlock
sl_drop_streams

sl_start
sl_picker_open
local sl_id
sl_id="$(sl_request)"
touch "$sm_dir/lost"
expect_poll "TV loss while the picker waits ends the session" idle sl_phase
expect_poll "TV loss ends the Cast observation" false sl_attempt_end
rm -- "$sm_dir/lost"
sl_cancelled "$sl_id"

for sl_end in stop lock; do
  sl_start
  sl_picker_open
  sl_id="$(sl_request)"
  expect "A second picker cannot replace the first" "refused: share=busy" ipc vgs.capture invoke share-begin \
    '{"id":"second","windows":[],"remember":false}'
  expect "The competing request revokes observation" false sl_attempt_end
  expect "The original picker is still waiting" pending ipc vgs.capture invoke share-result "{\"id\":\"$sl_id\"}"
  if [[ $sl_end == lock ]]; then
    sl_lock_stops
  else
    expect "Stop ends a Cast with an unproved picker" ok ipc "$sm_id" invoke stop ''
    expect_poll "The sender ends after Stop" idle sl_phase
  fi
  sl_cancelled "$sl_id"
done

sl_start
sl_choose screen
sl_stream
expect_poll "Capture proves the stream before node loss" screen sl_choice_type
sl_lock
sl_drop_streams
expect_poll "Losing the stream ends the locked mirror" idle sl_phase
sl_unlock

for sl_type in window region; do
  sl_start
  sl_choose "$sl_type"
  expect "The $sl_type choice retains its observer" true sl_attempt_end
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

sl_start
sl_choose screen
sl_stream
expect_poll "The screen is proved before a portal restart" screen sl_choice_type
read -r _ sl_previous <"$sl_dir/epoch"
sl_epoch "$((sl_previous + 1))"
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
expect "The planted window exemption fails at the lock check" 1 grep -cF "FAIL  The mirror stops at lock" "$sl_dir/control.log"
expect "The control mirror stops" ok ipc "$sm_id" invoke stop ''
expect_poll "The control returns to idle" idle sl_phase
sl_restore
smoke_row_abandon=()
