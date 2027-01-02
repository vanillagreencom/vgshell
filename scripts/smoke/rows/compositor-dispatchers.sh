# The compositor provider's window, monitor and pointer operations, sent
# through the existing acme.probe dispatch handle. Read each effect from
# Hyprland, not from the queue's `ok`. Before each effect, a hyprctl copy
# answers `ok` without dispatching: the same state assertion must fail
# once. The control logs stay in the sandbox. State polls use the shared
# expect_poll interval of 200 ms; no latency budget is measured here.
# Fullscreen is focused-window-only in both dialects. Move and resize are
# absolute layout coordinates and size, respectively.
# Repeated sets wait for a distinct pointer move queued behind them before
# reading the already-matching state. A toggle control uses that same read.
# Hyprland reports a group's lock only to Lua, so the fixture's group lock
# read reads each lock effect; it waits in the dispatch queue behind the
# request before it, and the harness's own Lua read agrees with it once.
# A shim that holds each dispatch for a second shows that a read asked in
# the lock's own turn waits for it.
# The rule identity and its window property must both disappear on a reload,
# including the reload caused by a theme's change to the wired VGS layer.
# loads: scripts/smoke/rows/hyprland-consent.sh -- the row wires the layer this theme change reloads
# loads: shell/Core/Dispatch.js bin/lib/qml-library.js -- the rule producer and reader loaded by Node
set -euo pipefail
leak_plugin_setup acme.probe true || { fail "compositor-dispatchers: fixture precondition failed"; return 1; }
expect_poll "the shared fixture is built before its dependent reads" True record_exists acme.probe

dispatch_client() { # ADDRESS FIELD
  hypr -j clients | py_reply 'import json,sys
c = next((c for c in json.load(sys.stdin) if c["address"] == sys.argv[1]), None)
print("absent" if c is None else json.dumps(c[sys.argv[2]]))' "$1" "$2"
}
dispatch_capture_hidden() { hypr getprop "address:$1" no_screen_share; }
dispatch_rule_program() {
  node -e '
const root = process.argv[1];
const dispatch = require(root + "/bin/lib/qml-library.js").load(root + "/shell/Core/Dispatch.js");
if (process.argv[2] === "read") console.log(dispatch.CAPTURE_RULES_READ.join("\n"));
else {
    const r = dispatch.captureRulesRequest(["other"], process.argv[2], true);
    if (!r.ok) throw new Error(r.error);
    console.log(r.argv[2]);
}' "$source_repo" "$1"
}
dispatch_rule_set() {
  local lua
  lua="$(dispatch_rule_program "$1")" || return
  hypr eval "$lua"
}
dispatch_rule_identity() { hypr "${dispatch_rule_read[@]}"; }
dispatch_theme_reset_read() {
  [[ -s $hypr_layer ]] && ! cmp -s -- "$hypr_layer" "$dispatch_keep/layer" || return 1
  dispatch_rule_identity
}
dispatch_theme_restored() { cmp -s -- "$hypr_layer" "$dispatch_keep/layer" && printf 'yes\n'; }
dispatch_monitor() {
  hypr -j monitors | py_reply 'import json,sys
print(next((m["name"] for m in json.load(sys.stdin) if m["focused"]), "absent"))'
}
dispatch_power() { # true|false: every nested output has this status
  hypr -j monitors | py_reply 'import json,sys
ms = json.load(sys.stdin)
print(bool(ms) and all(m["dpmsStatus"] is (sys.argv[1] == "true") for m in ms))' "$1"
}
dispatch_cursor() {
  hypr -j cursorpos | py_reply 'import json,sys
p = json.load(sys.stdin); print(json.dumps([p["x"], p["y"]]))'
}
dispatch_plan() { # ADDRESS: sentinel1 sentinel2 move1 move2 size1 size2 cursor1 cursor2, or refused:...
  hypr --batch 'j/monitors; j/clients; j/getoption general:float_gaps' | py_reply '
import json, math, sys
text = sys.stdin.read()
decoder, at, parts = json.JSONDecoder(), 0, []
while len(parts) < 3:
    while at < len(text) and text[at].isspace(): at += 1
    part, at = decoder.raw_decode(text, at)
    parts.append(part)
monitors, clients, gaps = parts
cs = [c for c in clients if c["address"] == sys.argv[1]]
if len(cs) != 1:
    print("refused: dispatch target windows=%d" % len(cs)); sys.exit()
c = cs[0]
ms = [m for m in monitors if m["id"] == c["monitor"]]
if len(ms) != 1:
    print("refused: dispatch monitor id=%s absent" % c["monitor"]); sys.exit()
m = ms[0]
mx, my = math.ceil(m["x"]), math.ceil(m["y"])
mw, mh = math.floor(m["width"] / m["scale"]), math.floor(m["height"] / m["scale"])
if mw < 4 or mh < 2:
    print("refused: dispatch logical-monitor=%dx%d" % (mw, mh)); sys.exit()
sx = mx + max(0, min(mw - 2, mw // 5))
sy = my + max(0, min(mh - 1, mh // 5))
sentinel2_x = sx + 1
cx0 = mx + max(0, min(mw - 1, mw // 4))
cy0 = my + max(0, min(mh - 1, mh // 4))
cx1 = mx + max(0, min(mw - 1, (mw * 3) // 5))
cy1 = my + max(0, min(mh - 1, (mh * 3) // 5))
if (cx0, cy0) == (cx1, cy1):
    cx1 = min(mx + mw - 1, cx0 + 1)
top, right, bottom, left = (int(v) for v in gaps["css"].split())
rl, rt, rr, rb = m["reserved"]
area_x = math.ceil(m["x"] + rl + left)
area_y = math.ceil(m["y"] + rt + top)
area_w = math.floor(m["width"] / m["scale"] - rl - rr - left - right)
area_h = math.floor(m["height"] / m["scale"] - rt - rb - top - bottom)
cw, ch = c["size"]
if area_w < cw + 2 or area_h < ch + 2:
    print("refused: dispatch work-area=%dx%d current=%dx%d" % (area_w, area_h, cw, ch)); sys.exit()
move1_x = area_x + max(0, (area_w - cw) // 5)
move1_y = area_y + max(0, (area_h - ch) // 5)
move2_x = area_x + max(0, ((area_w - cw) * 2) // 5)
move2_y = area_y + max(0, ((area_h - ch) * 2) // 5)
if (move1_x, move1_y) == (move2_x, move2_y):
    print("refused: dispatch work-area=%dx%d current=%dx%d no-second-position" % (area_w, area_h, cw, ch)); sys.exit()
if area_w < 2 or area_h < 2:
    print("refused: dispatch work-area=%dx%d no-second-size" % (area_w, area_h)); sys.exit()
w1, h1 = max(1, area_w // 2), max(1, area_h // 2)
w2, h2 = max(1, (area_w * 3) // 5), max(1, (area_h * 3) // 5)
if w1 == w2:
    w2 = w2 + 1 if w2 < area_w else w1 - 1
if h1 == h2:
    h2 = h2 + 1 if h2 < area_h else h1 - 1
if w2 <= 0 or h2 <= 0:
    print("refused: dispatch work-area=%dx%d no-positive-second-size" % (area_w, area_h)); sys.exit()
print(sx, sy, sentinel2_x, sy, move1_x, move1_y, move2_x, move2_y, w1, h1, w2, h2, cx0, cy0, cx1, cy1)' "$1"
}

dispatch_keep="$(mktemp -d "$sandbox/dispatch-shim.XXXXXX")"
cp -a -- "$shim/hyprctl" "$dispatch_keep/hyprctl"
for dispatch_shim in hyprctl.dispatch-noop hyprctl.dispatch-slow hyprctl.power-trace hyprctl.next; do
  if [[ -e $shim/$dispatch_shim || -L $shim/$dispatch_shim ]]; then
    fail "compositor-dispatchers: stand-in path is already occupied: $dispatch_shim"
    return 1
  fi
done
dispatch_config_saved=false
dispatch_output_owned=false
dispatch_theme_changed=false
dispatch_restore_theme() {
  if [[ -f $dispatch_keep/theme.json ]]; then
    cp -- "$dispatch_keep/theme.json" "$theme.tmp" && mv -T -- "$theme.tmp" "$theme"
  else
    rm -f -- "$theme"
  fi
}
dispatch_restore_config() {
  local reply
  cp -- "$sandbox/hyprland-before-dispatch.lua" "$dispatch_config.next" || return
  mv -T -- "$dispatch_config.next" "$dispatch_config" || return
  reply="$(hypr reload config-only)" || return
  printf '%s\n' "$reply"
  [[ $reply == ok ]] || return 1
}
dispatch_restore_shim() {
  cp -a -- "$dispatch_keep/hyprctl" "$dispatch_keep/hyprctl.next" || return
  mv -T -- "$dispatch_keep/hyprctl.next" "$shim/hyprctl" || return
  rm -f -- "${shim:?}/hyprctl.next" "$shim/hyprctl.dispatch-noop" "$shim/hyprctl.dispatch-slow" "$shim/hyprctl.power-trace"
}
dispatch_abandon() {
  local status=0
  dispatch_restore_shim || status=1
  if [[ $dispatch_output_owned == true ]]; then create_output_remove "$dispatch_output" || status=1; fi
  if [[ $dispatch_config_saved == true ]]; then dispatch_restore_config || status=1; fi
  if [[ $dispatch_theme_changed == true ]]; then dispatch_restore_theme || status=1; fi
  return "$status"
}
smoke_row_abandon=(dispatch_abandon)
cat >"$shim/hyprctl.dispatch-noop" <<EOF
#!/usr/bin/env bash
if [[ \${1:-} == dispatch ]]; then
  printf '%s\n' "\$2" >>"$sandbox/dispatch-dropped.log"
  echo ok
else
  exec "$hyprctl_bin" "\$@"
fi
EOF
chmod 755 "$shim/hyprctl.dispatch-noop"
: >"$sandbox/dispatch-dropped.log"
dispatch_drops() { wc -l <"$sandbox/dispatch-dropped.log"; }
# A fake successful transport must fail the effect's real assertion. The
# assertion runs in a subshell so only its controlled failure is counted.
dispatch_noop_control() { # REQUEST WANT READER [ARGS...]
  local request="$1" want="$2" log="$sandbox/dispatch-control-${1%% *}.log" count before
  shift 2
  before="$(dispatch_drops)"
  shim_hyprctl dispatch-noop
  expect "control: the queue accepts $request with a dropped transport" ok probe dispatch "$request"
  expect_poll "control: the transport drops $request" "$((before + 1))" dispatch_drops
  (
    failures=0
    row_class=behaviour
    expect "the dropped dispatch has no requested effect" "$want" "$@"
    printf 'control-failures=%s\n' "$failures"
  ) >"$log"
  count="$(sed -n 's/^control-failures=//p' "$log")"
  expect "control: dropping ${request%% *} fails its readback once" 1 printf '%s' "$count"
  shim_hyprctl real
}

# The queue serializes requests. A new pointer position proves the request
# ahead of it completed, even when that request should leave state alone.
dispatch_completed_state() { # LABEL REQUEST WANT READER [ARGS...]
  local label="$1" request="$2" want="$3"
  shift 3
  expect "$label: the completion sentinel resets" ok probe dispatch "moveCursor $dispatch_sentinel_x $dispatch_sentinel_y"
  expect_poll "$label: the completion sentinel starts elsewhere" "[$dispatch_sentinel_x, $dispatch_sentinel_y]" dispatch_cursor
  expect "$label: the request and completion sentinel are queued" 'ok,ok' probe batch "$request;moveCursor $dispatch_sentinel2_x $dispatch_sentinel2_y"
  expect_poll "$label: the queued request completes before readback" "[$dispatch_sentinel2_x, $dispatch_sentinel2_y]" dispatch_cursor
  expect "$label" "$want" "$@"
}

dispatch_toggle_control() { # NAME SET_REQUEST WANT FIELD
  local name="$1" request="$2" want="$3" field="$4" log="$sandbox/dispatch-repeat-$1-control.log" count
  (
    failures=0
    row_class=behaviour
    dispatch_completed_state "a repeated $name set keeps its state" "${request% set} toggle" "$want" dispatch_client "$dispatch_target" "$field"
    printf 'control-failures=%s\n' "$failures"
  ) >"$log"
  count="$(sed -n 's/^control-failures=//p' "$log")"
  expect "control: toggling a repeated $name set fails its completed readback once" 1 printf '%s' "$count"
  expect "the $name state is restored after the toggle control" ok probe dispatch "$request"
  expect_poll "the restored $name state is read back" "$want" dispatch_client "$dispatch_target" "$field"
}

# How many times the fixture's group lock callback has run.
dispatch_group_lock_reads() { probe group-lock-state | py_reply 'import json,sys; print(json.load(sys.stdin)["reads"])'; }
# The fixture's group lock read, asked once: the state its callback took,
# the refusal it took, or what the ask returned when it was refused.
dispatch_group_lock() {
  local before answer
  before="$(dispatch_group_lock_reads)" || return
  answer="$(probe group-lock-read)" || return
  [[ $answer == ok ]] || { printf '%s\n' "$answer"; return 0; }
  dispatch_group_lock_answer "$before"
}
# The same read asked in the turn of a lockActiveGroup ACTION, after it.
dispatch_group_lock_after() { # ACTION
  local before answer
  before="$(dispatch_group_lock_reads)" || return
  answer="$(probe group-lock-after "$1")" || return
  [[ $answer == ok,ok ]] || { printf '%s\n' "$answer"; return 0; }
  dispatch_group_lock_answer "$before"
}
# What the callback took once it has run more than BEFORE times, polled
# at the 200 ms expect_poll interval.
dispatch_group_lock_answer() { # BEFORE
  local answer
  smoke_poll_tries 200 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    answer="$(probe group-lock-state | py_reply 'import json,sys
r = json.load(sys.stdin)
if r["reads"] <= int(sys.argv[1]): print("unanswered")
elif r["answer"]["ok"]: print(r["answer"]["state"])
else: print(r["answer"]["error"])' "$1")" || return
    [[ $answer == unanswered ]] || { printf '%s\n' "$answer"; return 0; }
    sleep 0.2
  done
  echo unanswered
}

# A toggle in place of the repeated set must fail the locked read once;
# a set then restores the lock.
dispatch_group_lock_toggle_control() {
  local log="$sandbox/dispatch-repeat-group-lock-control.log" count
  expect "control: a toggle in place of the repeated group lock set is accepted" ok probe dispatch "lockActiveGroup toggle"
  (
    failures=0
    row_class=behaviour
    expect "a repeated group lock set keeps the group locked" locked dispatch_group_lock
    printf 'control-failures=%s\n' "$failures"
  ) >"$log"
  count="$(sed -n 's/^control-failures=//p' "$log")"
  expect "control: toggling a repeated group lock set fails its read once" 1 printf '%s' "$count"
  expect "the group lock is restored after the toggle control" ok probe dispatch "lockActiveGroup set"
  expect "the restored group lock is read back" locked dispatch_group_lock
}

# Each dispatch is held one second before it reaches Hyprland, so a read
# that ran beside the queue rather than behind the dispatch would answer
# the state before it.
cat >"$shim/hyprctl.dispatch-slow" <<EOF
#!/usr/bin/env bash
[[ \${1:-} != dispatch ]] || sleep 1
exec "$hyprctl_bin" "\$@"
EOF
chmod 755 "$shim/hyprctl.dispatch-slow"

cat >"$shim/hyprctl.power-trace" <<EOF
#!/usr/bin/env bash
if [[ \${1:-} == dispatch && \${2:-} == *dpms* ]]; then
  printf '%s\n' "\$2" >>"$sandbox/power-dispatched.log"
fi
exec "$hyprctl_bin" "\$@"
EOF
chmod 755 "$shim/hyprctl.power-trace"
: >"$sandbox/power-dispatched.log"
dispatch_power_calls() { wc -l <"$sandbox/power-dispatched.log"; }
expect "all nested outputs start powered on" True dispatch_power true
dispatch_noop_control "displayPower off" True dispatch_power false
expect "one request turns off all nested outputs" ok probe dispatch "displayPower off"
expect_poll "every nested output confirms power off" True dispatch_power false
type_keys -k Shift_L || fail "the nested wake key could not be sent"
expect_poll "a nested key wakes every output through Hyprland" True dispatch_power true

if open_toplevel "$sandbox/dispatch-target.log" smoke.dispatch target; then
  dispatch_target_pid="$toplevel_pid"
  dispatch_target="$(toplevel_address "$dispatch_target_pid")"
  if open_toplevel "$sandbox/dispatch-other.log" smoke.dispatch other; then
    dispatch_other_pid="$toplevel_pid"
    dispatch_other="$(toplevel_address "$dispatch_other_pid")"
    dispatch_plan_line="$(dispatch_plan "$dispatch_target")" || dispatch_plan_line="refused: dispatch plan unreadable"
    if [[ $dispatch_plan_line == refused:* ]]; then
      geometry fail "$dispatch_plan_line"
      dispatch_plan_line="0 0 1 0 0 0 1 1 1 1 2 2 0 0 1 1"
    fi
    read -r dispatch_sentinel_x dispatch_sentinel_y dispatch_sentinel2_x dispatch_sentinel2_y \
      dispatch_move_start_x dispatch_move_start_y dispatch_move_x dispatch_move_y \
      dispatch_resize_start_w dispatch_resize_start_h dispatch_resize_w dispatch_resize_h \
      dispatch_cursor_start_x dispatch_cursor_start_y dispatch_cursor_x dispatch_cursor_y <<<"$dispatch_plan_line"
    # A distinct cursor request behind on proves the queue-owned monitor
    # read has completed before we assert no DPMS was sent.
    shim_hyprctl power-trace
    dispatch_completed_state "on while every output is on sends no power dispatch" "displayPower on" True dispatch_power true
    expect "redundant on never reaches the transport" 0 dispatch_power_calls
    shim_hyprctl real
    expect "the other dispatch window regains focus after the sentinel" ok probe dispatch "focusWindow $dispatch_other"
    expect_poll "the other window is focused before addressed operations" '["smoke.dispatch", "other"]' active_window
    expect_poll "the target starts tiled" false dispatch_client "$dispatch_target" floating
    dispatch_noop_control "floatWindow $dispatch_target set" true dispatch_client "$dispatch_target" floating
    expect "float addresses the target, not the active window" ok probe dispatch "floatWindow $dispatch_target set"
    expect_poll "float makes the addressed window floating" true dispatch_client "$dispatch_target" floating
    expect "float leaves the active window tiled" false dispatch_client "$dispatch_other" floating
    dispatch_completed_state "a repeated float set keeps its state" "floatWindow $dispatch_target set" true dispatch_client "$dispatch_target" floating
    dispatch_toggle_control float "floatWindow $dispatch_target set" true floating
    expect "float unset is accepted" ok probe dispatch "floatWindow $dispatch_target unset"
    expect_poll "float unset tiles the target" false dispatch_client "$dispatch_target" floating
    expect "float toggle is accepted" ok probe dispatch "floatWindow $dispatch_target toggle"
    expect_poll "float toggle floats the target again" true dispatch_client "$dispatch_target" floating

    expect "the target starts visible to captures" false dispatch_capture_hidden "$dispatch_target"
    dispatch_noop_control "hideFromCapture $dispatch_target set" true dispatch_capture_hidden "$dispatch_target"
    expect "hiding from captures is accepted" ok probe dispatch "hideFromCapture $dispatch_target set"
    expect_poll "the addressed window is hidden from captures" true dispatch_capture_hidden "$dispatch_target"
    expect "the other window stays visible to captures" false dispatch_capture_hidden "$dispatch_other"
    expect "showing to captures again is accepted" ok probe dispatch "hideFromCapture $dispatch_target unset"
    expect_poll "the addressed window is visible to captures again" false dispatch_capture_hidden "$dispatch_target"

    dispatch_read_program="$(dispatch_rule_program read)"
    mapfile -t dispatch_rule_read <<<"$dispatch_read_program"
    dispatch_first_identity=00112233445566778899aabbccddeeff
    dispatch_second_identity=ffeeddccbbaa99887766554433221100
    expect "the capture rules set is accepted" ok dispatch_rule_set "$dispatch_first_identity"
    expect "the rule set identity is readable" "$dispatch_first_identity" dispatch_rule_identity
    expect_poll "the same set hides the matched window" true dispatch_capture_hidden "$dispatch_other"
    expect "the nested compositor accepts a full reload" ok hypr reload
    expect_poll "a full reload forgets the capture rules identity" nil dispatch_rule_identity
    expect_poll "the matched window is visible after a full reload" false dispatch_capture_hidden "$dispatch_other"

    expect "a new capture rules set is accepted" ok dispatch_rule_set "$dispatch_second_identity"
    expect "the new identity is readable before the theme change" "$dispatch_second_identity" dispatch_rule_identity
    expect_poll "the new rules hide the matched window" true dispatch_capture_hidden "$dispatch_other"
    cp -- "$hypr_layer" "$dispatch_keep/layer"
    if [[ -f $theme ]]; then cp -- "$theme" "$dispatch_keep/theme.json"; fi
    dispatch_theme_changed=true
    write_theme '{ "schemaVersion": 1, "name": "capture-rule-test", "tokens": { "palette": { "accent": "#a8330a" } } }'
    expect_poll "the changed theme layer reload forgets the capture rules identity" nil dispatch_theme_reset_read
    expect_poll "the matched window is visible after the theme reload" false dispatch_capture_hidden "$dispatch_other"
    dispatch_restore_theme
    expect_poll "the theme layer is restored" yes dispatch_theme_restored
    dispatch_theme_changed=false

    expect "the target gets a known starting position" ok probe dispatch "moveWindow $dispatch_target $dispatch_move_start_x $dispatch_move_start_y"
    geometry expect_poll "the starting position is read back" "[$dispatch_move_start_x, $dispatch_move_start_y]" dispatch_client "$dispatch_target" at
    dispatch_noop_control "moveWindow $dispatch_target $dispatch_move_x $dispatch_move_y" "[$dispatch_move_x, $dispatch_move_y]" dispatch_client "$dispatch_target" at
    expect "an absolute move is accepted" ok probe dispatch "moveWindow $dispatch_target $dispatch_move_x $dispatch_move_y"
    geometry expect_poll "move puts the addressed window at the requested position" "[$dispatch_move_x, $dispatch_move_y]" dispatch_client "$dispatch_target" at
    expect "the target gets a known starting size" ok probe dispatch "resizeWindow $dispatch_target $dispatch_resize_start_w $dispatch_resize_start_h"
    geometry expect_poll "the starting size is read back" "[$dispatch_resize_start_w, $dispatch_resize_start_h]" dispatch_client "$dispatch_target" size
    dispatch_noop_control "resizeWindow $dispatch_target $dispatch_resize_w $dispatch_resize_h" "[$dispatch_resize_w, $dispatch_resize_h]" dispatch_client "$dispatch_target" size
    expect "an absolute resize is accepted" ok probe dispatch "resizeWindow $dispatch_target $dispatch_resize_w $dispatch_resize_h"
    geometry expect_poll "resize gives the addressed window the requested size" "[$dispatch_resize_w, $dispatch_resize_h]" dispatch_client "$dispatch_target" size
    expect "move and resize leave the other window focused" '["smoke.dispatch", "other"]' active_window

    expect "the target is focused for fullscreen" ok probe dispatch "focusWindow $dispatch_target"
    expect_poll "the target has the focus for fullscreen" '["smoke.dispatch", "target"]' active_window
    expect "the target starts without fullscreen" 0 dispatch_client "$dispatch_target" fullscreen
    dispatch_noop_control "fullscreenWindow fullscreen set" 2 dispatch_client "$dispatch_target" fullscreen
    expect "fullscreen set is accepted" ok probe dispatch "fullscreenWindow fullscreen set"
    expect_poll "fullscreen sets the focused window's state" 2 dispatch_client "$dispatch_target" fullscreen
    dispatch_completed_state "a repeated fullscreen set keeps its state" "fullscreenWindow fullscreen set" 2 dispatch_client "$dispatch_target" fullscreen
    dispatch_toggle_control fullscreen "fullscreenWindow fullscreen set" 2 fullscreen
    expect "fullscreen unset is accepted" ok probe dispatch "fullscreenWindow fullscreen unset"
    expect_poll "fullscreen unset restores the window" 0 dispatch_client "$dispatch_target" fullscreen
    expect "maximized toggle is accepted" ok probe dispatch "fullscreenWindow maximized toggle"
    expect_poll "maximized mode is distinct from fullscreen" 1 dispatch_client "$dispatch_target" fullscreen
    expect "maximized unset is accepted" ok probe dispatch "fullscreenWindow maximized unset"
    expect_poll "maximized unset restores the window" 0 dispatch_client "$dispatch_target" fullscreen
    expect "fullscreen leaves the other window unchanged" 0 dispatch_client "$dispatch_other" fullscreen

    expect "the target is focused for the group lock" ok probe dispatch "focusWindow $dispatch_target"
    expect_poll "the target has the focus for the group lock" '["smoke.dispatch", "target"]' active_window
    expect "the plugin reads the target in no group" ungrouped dispatch_group_lock
    expect "the harness groups the target" ok hypr dispatch 'hl.dsp.group.toggle()'
    expect_poll "the target's new group starts unlocked" unlocked dispatch_group_lock
    dispatch_noop_control "lockActiveGroup set" locked dispatch_group_lock
    expect "group lock set is accepted" ok probe dispatch "lockActiveGroup set"
    expect "group lock set locks the focused group" locked dispatch_group_lock
    expect "a repeated group lock set is accepted" ok probe dispatch "lockActiveGroup set"
    expect "a repeated group lock set keeps the group locked" locked dispatch_group_lock
    dispatch_group_lock_toggle_control
    expect "group lock unset is accepted" ok probe dispatch "lockActiveGroup unset"
    expect "group lock unset unlocks the group" unlocked dispatch_group_lock
    expect "a repeated group lock unset is accepted" ok probe dispatch "lockActiveGroup unset"
    expect "a repeated group lock unset keeps the group unlocked" unlocked dispatch_group_lock
    expect "group lock toggle is accepted" ok probe dispatch "lockActiveGroup toggle"
    expect "group lock toggle locks the group" locked dispatch_group_lock
    expect "a second group lock toggle is accepted" ok probe dispatch "lockActiveGroup toggle"
    expect "a second group lock toggle unlocks the group" unlocked dispatch_group_lock
    shim_hyprctl dispatch-slow
    expect "a read asked in the lock's own turn reads the held lock's effect" locked dispatch_group_lock_after set
    shim_hyprctl real
    expected_errors+=('ERROR qml: compositor: callback=threw for=\["hyprctl","repl",.* error=Error: planted')
    expect "a read whose callback throws and a lock queued behind it are accepted" ok,ok probe group-lock-throws unset
    expect_poll "the lock queued behind the throwing callback still lands" false hypr repl 'return tostring(hl.get_active_window().group.locked)'
    expect "a read without a callback is refused" "refused: group-lock=callback" probe group-lock-no-callback
    expected_errors+=('ERROR qml: compositor: refused: dispatcher=lockActiveGroup argument=0 value="lock"')
    expect "Hyprland's own lock word, which toggles, is refused" 'refused: dispatcher=lockActiveGroup argument=0 value="lock"' probe dispatch "lockActiveGroup lock"
    expect "the harness's own Lua read agrees the group is unlocked" false hypr repl 'return tostring(hl.get_active_window().group.locked)'
    # Remeasure the action grammar used by Dispatch.lockActiveGroup when
    # raising the compositor floor: `lock` and `unlock` still toggle on
    # 0.57.0, whereas enable/disable are idempotent. Start each at unlocked.
    while read -r dispatch_lock_word dispatch_lock_first dispatch_lock_second; do
      expect "reset before the $dispatch_lock_word action measurement" ok probe dispatch "lockActiveGroup unset"
      expect "the $dispatch_lock_word measurement starts unlocked" unlocked dispatch_group_lock
      expect "the first $dispatch_lock_word action is accepted" ok hypr dispatch "hl.dsp.group.lock({ action = \"$dispatch_lock_word\" })"
      expect "the first $dispatch_lock_word action reads its effect" "$dispatch_lock_first" dispatch_group_lock
      expect "the second $dispatch_lock_word action is accepted" ok hypr dispatch "hl.dsp.group.lock({ action = \"$dispatch_lock_word\" })"
      expect "the second $dispatch_lock_word action reads its effect" "$dispatch_lock_second" dispatch_group_lock
    done <<'ACTIONS'
enable locked locked
disable unlocked unlocked
toggle locked unlocked
lock locked unlocked
unlock locked unlocked
ACTIONS
    expect "the harness ungroups the target" ok hypr dispatch 'hl.dsp.group.toggle()'
    expect_poll "the plugin reads the target in no group again" ungrouped dispatch_group_lock

    expect "the pointer gets a known starting position" ok probe dispatch "moveCursor $dispatch_cursor_start_x $dispatch_cursor_start_y"
    geometry expect_poll "the starting pointer position is read back" "[$dispatch_cursor_start_x, $dispatch_cursor_start_y]" dispatch_cursor
    dispatch_noop_control "moveCursor $dispatch_cursor_x $dispatch_cursor_y" "[$dispatch_cursor_x, $dispatch_cursor_y]" dispatch_cursor
    expect "cursor move is accepted" ok probe dispatch "moveCursor $dispatch_cursor_x $dispatch_cursor_y"
    geometry expect_poll "cursor move changes the compositor's pointer position" "[$dispatch_cursor_x, $dispatch_cursor_y]" dispatch_cursor

    # Suppress mouse focus and warps in this nested configuration alone
    # so pointer movement cannot replace the explicit monitor focus.
    dispatch_config="$home/.config/hypr/hyprland.lua"
    cp -- "$dispatch_config" "$sandbox/hyprland-before-dispatch.lua"
    dispatch_config_saved=true
    printf '%s\n' 'hl.config({ input = { follow_mouse = 0 }, cursor = { no_warps = true }, misc = { mouse_move_focuses_monitor = false } })' >>"$dispatch_config"
    expect "the nested configuration holds explicit monitor focus" ok hypr reload config-only
    dispatch_first_monitor="$(dispatch_monitor)"
    dispatch_output=SMOKE-DISPATCH
    dispatch_output_created="$(create_output "$dispatch_output")"
    dispatch_output_owned=true
    expect "the nested compositor adds the focus target monitor" ok printf '%s' "$dispatch_output_created"
    dispatch_noop_control "focusMonitor $dispatch_output" "$dispatch_output" dispatch_monitor
    expect "monitor focus is accepted" ok probe dispatch "focusMonitor $dispatch_output"
    expect_poll "monitor focus changes Hyprland's focused monitor" "$dispatch_output" dispatch_monitor
    expect "monitor focus returns to the original monitor" ok probe dispatch "focusMonitor $dispatch_first_monitor"
    expect_poll "the original monitor has the focus again" "$dispatch_first_monitor" dispatch_monitor
    create_output_remove "$dispatch_output"
    dispatch_output_owned=false
    ok "the nested compositor removes the focus target monitor"
    dispatch_reloaded="$(dispatch_restore_config)"
    dispatch_config_saved=false
    expect "the nested configuration restores its mouse focus settings" ok printf '%s' "$dispatch_reloaded"

    close_toplevel "$dispatch_other_pid" "the other dispatch window exits"
  else
    fail "the other dispatch window maps"
  fi
  close_toplevel "$dispatch_target_pid" "the target dispatch window exits"
else
  fail "the target dispatch window maps"
fi
expect "the dispatch row returns to workspace 1" ok probe dispatch "focusWorkspace 1"
dispatch_restore_shim
smoke_row_abandon=()
