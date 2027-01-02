# A private Cast sender, the shipped picker and a real nested output.
# WAYLAND-1 offers 1920x1080@60 (VGS-2383-validate-20261108, as in
# displays-modes). The nested Wayland backend also takes the row's held
# 1600x1000 mode. Read geometry as soon as the picker returns, before the
# stand-in opens its first stream. No TV, encoded frame or audio is real.
# Polls use the harness's 200 ms interval and report world CPU pressure.
# loads: scripts/smoke/fixtures/mirroring.py bin/vgshell-share-picker bin/lib/owned-group.py bin/vgshell-display-guard -- loads past a process the row runs
# loads: shell/Core/MonitorState.qml shell/Core/MonitorLogic.js shell/Hosts/ServiceHost.qml shell/plugins/vgs.capture/* shell/plugins/vgs.screen-mirroring/* -- startup and picker files the row observes or copies
set -euo pipefail
devices_ready screen-mirroring-fill || return 0
source "$source_repo/scripts/smoke/fixtures/screen-mirroring/setup.sh"

local sl_dir="" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
local sm_pid="" sl_picker_pid="" sl_serial=0
local -a sl_streams=()
local sf_output sf_base sf_held=false
sf_output="$(first_name)"
sf_base="$(mode_scale_of "$sf_output")"
sl_save fill || return 1
sf_restore() {
  sl_restore || return
  if [[ $sf_held == true ]]; then
    release_mode "Restore the original output" "$sf_output" "${sf_base% scale=*}" "${sf_base##*scale=}"
    sf_held=false
  fi
}
smoke_row_abandon=(sf_restore)
hold_mode "The original aspect ratio is 16:10" "$sf_output" 1600x1000 1
[[ ${mode_hold[1]:-} == "1600x1000 scale=1" ]] || return 1
sf_held=true
sf_advertised() {
  hypr -j monitors | py_reply 'import json,sys
output=next(row for row in json.load(sys.stdin) if row["name"]==sys.argv[1])
print(any(mode.startswith("1920x1080@") for mode in output["availableModes"]))' "$sf_output"
}
expect "The held display offers the 16:9 mode" True sf_advertised
sl_portal_setup || return 1

sf_saved() {
  py_reply 'import json,sys
row=next((r for r in json.load(sys.stdin)["plugins"] if r["id"]=="vgs.screen-mirroring"), {})
print(row.get("fill"))' <"$home/.config/vgshell/shell.json"
}
sf_fill_ready() {
  local rect
  rect="$(ipc smoke scopedWindowGeometry "$@")" || return 1
  if [[ $rect == \[* ]]; then echo ready; else printf '%s\n' "$rect"; fi
}
# Opening Options animates the panel height and can move the switch after
# the first geometry read. Use click_item's stable box and hover checks,
# adding the position of the panel layer to the scoped switch's window box.
sf_press_fill() (
  local shown
  local -a target=(panel "$sm_id" Field "Fill the TV" Switch "")
  smoke_poll_scope=$((smoke_poll_scope + 1))
  expect_poll "The Fill switch has a box" ready sf_fill_ready "${target[@]}" || return 1
  shown="$(ipc smoke revealScopedText "${target[@]}")" || return 1
  if [[ $shown != unscrolled && ! $shown =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    printf 'sf_press_fill: reveal answered %q\n' "$shown" >&2
    return 1
  fi
  control_box() {
    local rect layer
    rect="$(ipc smoke scopedWindowGeometry "$2" "$3" "$4" "$5" "$6" "$7")" || return 1
    if [[ $rect == absent ]]; then echo absent; return; fi
    layer="$(surface_box "${1#scoped:}")" || return 1
    python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); left,top,_,_=json.loads(sys.argv[2]); print(json.dumps([left+x,top+y,w,h]))' "$rect" "$layer"
  }
  click_item "scoped:vgs:panel" "${target[@]}"
)
sf_status() {
  ipc smoke statusValues "$sm_id" | py_reply 'import json,sys; print(json.load(sys.stdin)["mirror"]["fill"])'
}
sf_lease() {
  py_reply 'import json,sys; d=json.load(sys.stdin); print(d["state"],d.get("reason",""))' \
    <"$home/.local/state/vgshell/display-leases/$signature.status.json"
}
sf_start() {
  sl_start
  sl_choose screen
  expect "The first Cast geometry is 16:9" "1920x1080 scale=1" mode_scale_of "$sf_output"
  expect "Fill is applied at delivery" applied sf_status
  sl_stream
  expect_poll "The stream is bound to the selected output" screen sl_choice_type
}
sf_restored() {
  expect_poll "The original mode returns" "1600x1000 scale=1" mode_scale_of "$sf_output"
}
sf_stop() {
  expect "Stop ends the mirror" ok ipc "$sm_id" invoke stop ''
  expect_poll "The sender stops" idle sl_phase
  sf_restored
}

expect "The panel opens over IPC" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
expect_poll "The Cast menu offers Fill" true sm_read panel fillVisible
sm_action toggleOptions >/dev/null
sf_press_fill || { fail "The pointer reaches the Fill switch"; return 1; }
expect_poll "Fill is enabled on disk" True sf_saved
expect "The panel closes" ok ipc shell hide panel "$sm_id"
expect_poll "Discovery ends before the first test" false sm_read service helperRunning

sl_start
sl_choose window
expect "A window keeps the original mode" "1600x1000 scale=1" mode_scale_of "$sf_output"
expect "The window shows Fill was skipped" skipped sf_status
sl_stream
expect_poll "The window source is proved" window sl_choice_type
sf_stop
sl_drop_streams

sf_start
sf_stop
sl_drop_streams

sf_start
touch "$sm_dir/lost"
expect_poll "Losing the TV ends mirroring" idle sl_phase
rm -- "$sm_dir/lost"
sf_restored
sl_drop_streams

sf_start
local sf_killed="$shell_qs_pid"
kill -KILL "$sf_killed"
adopt_shell "$sf_killed" || return 1
expect_poll "The detached guard restored the leased mode" "released restored" sf_lease
sf_restored
sl_drop_streams

# Hold the guard after apply, before it can announce success. A second
# request or Stop must win even when the compositor took the mode.
copy_tree mirror-fill-control
sl_tree="$sandbox/tree-mirror-fill-control"
python3 - "$sl_tree/bin/vgshell-display-guard" "$sl_dir" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
old = '                apply_fill(files, lock, plan["apply"], after)'
source = path.read_text()
assert source.count(old) == 1
pause = f'''
                control = Path({sys.argv[2]!r})
                if (control / "pause").exists():
                    (control / "applied").touch()
                    deadline = time.monotonic() + 20
                    while not (control / "continue").exists():
                        require(time.monotonic() < deadline, "fixture-timeout")
                        time.sleep(0.02)'''
path.write_text(source.replace(old, old + pause))
PY
stop_shell
sl_portal "$sl_tree"
start_shell "$sl_tree" "$sl_dir/control-shell.log"
expect_poll "The control's widget is presented" true sm_read service barPresented
expect_poll "The control has the configured picker" ok sl_picker_ready

sf_pause() {
  local request='{"id":"first","windows":[],"remember":false}'
  rm -f -- "$sl_dir/applied" "$sl_dir/continue"
  touch "$sl_dir/pause"
  sl_start
  expect "The first picker opens" ok ipc vgs.capture invoke share-begin "$request"
  expect "The first picker chooses the screen" ok ipc vgs.capture invoke share-choice \
    "{\"id\":\"first\",\"choice\":{\"type\":\"screen\",\"output\":\"$screen_name\",\"remember\":false}}"
  expect_poll "The guard has applied the mode" ready sf_applied
  expect "The picker holds its answer" pending ipc vgs.capture invoke share-result '{"id":"first"}'
}
sf_applied() { [[ -f $sl_dir/applied ]] && echo ready || echo waiting; }
sf_first_choice() {
  local answer
  answer="$(ipc vgs.capture invoke share-result '{"id":"first"}')" || return
  if [[ $answer == pending ]]; then echo pending; return; fi
  py_reply 'import json,sys; choice=json.load(sys.stdin)["choice"]; print(choice["type"],choice["output"])' <<<"$answer"
}
sf_pause
expect "The second picker is refused" "refused: share=busy" ipc vgs.capture invoke share-begin \
  '{"id":"second","windows":[],"remember":false}'
expect "The first answer still waits for rollback" pending ipc vgs.capture invoke share-result '{"id":"first"}'
touch "$sl_dir/continue"
expect_poll "The first picker delivers its original choice" "screen $screen_name" sf_first_choice
expect "The mode is already restored at delivery" "1600x1000 scale=1" mode_scale_of "$sf_output"
expect "The menu reports skipped Fill" skipped sf_status
sl_stream
sf_stop
sl_drop_streams

sf_pause
expect "The competing request revokes Fill before Stop" "refused: share=busy" ipc vgs.capture invoke share-begin \
  '{"id":"second","windows":[],"remember":false}'
expect "Stop cancels the pending Cast" ok ipc "$sm_id" invoke stop ''
expect "The pending answer is cancelled" cancelled ipc vgs.capture invoke share-result '{"id":"first"}'
touch "$sl_dir/continue"
expect_poll "The cancelled sender stops" idle sl_phase
sf_restored
expect "Rollback cannot deliver the cancelled choice" cancelled ipc vgs.capture invoke share-result '{"id":"first"}'
rm -- "$sl_dir/pause"

# Skip the restore in that disposable tree, keeping the terminal answer.
# The same compositor reading must reject its false success.
python3 - "$sl_tree/bin/vgshell-display-guard" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
old = 'eval_rule(files, lock, plan["restore"])'
source = path.read_text()
assert source.count(old) == 1
path.write_text(source.replace(old, 'return "restored"'))
PY
sf_start
(
  failures=0
  smoke_poll_control=true
  sf_stop >"$sl_dir/control.log"
  printf '%s\n' "$failures"
) >"$sl_dir/control.count"
control_output "$sl_dir/control.log"
expect "The skipped restore fails exactly once" 1 cat -- "$sl_dir/control.count"
expect "The failed assertion reads the mode" 1 grep -cF "FAIL  The original mode returns" "$sl_dir/control.log"
sf_restore
smoke_row_abandon=()
