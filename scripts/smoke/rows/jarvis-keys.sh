# Physical Jarvis keys against private scripted Session ports. No audio,
# account, provider or network runs. No latency ceiling is measured.
# State/effect reads poll once per nested IPC round trip. Fixture callback
# gates poll at 10 ms; hold barriers use the shell's native marker.
# Each shell that takes a Talk holds the sandbox bus's notification name
# from before its first Talk to after its last. One Service lifetime of many
# conversations must give one microphone notice, counted from toasts and
# History together, so a card that has left still counts.
# loads: scripts/smoke/rows/plugins.sh scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/plugins/vgs.notifications/* shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: shell/Hosts/AppWindow.qml shell/Hosts/SummonHost.qml shell/Hosts/BarHost.qml -- a startup file the row observes
# loads: scripts/fixtures/jarvis/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py shell/plugins/vgs.jarvis/Service.qml shell/plugins/vgs.jarvis/backend/jarvisd.js -- the mutation process reads these copied controls
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
# Jarvis holds `dictation`, and the shell finds no voxtype: the core's
# probe does not start at each enable.
expected_errors+=("${dictation_absent_errors[@]}")
# The key row runs the Jarvis fixtures, and the nested jarvis-bubble row reads
# this row's log window too, so it declares the set jarvis.sh does.
expected_errors+=("${jarvis_provoked_errors[@]}")

jarvis_key_config="$home/.config/vgshell/shell.json"
jarvis_key_lua="$home/.config/hypr/hyprland.lua"
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local hold_fd="" hold_keyboard_pid="" jarvis_requirement_standins=()
local jarvis_key_entry_runner="${shell_pid:-}" jarvis_key_config_saved=false jarvis_key_lua_saved=false
local jarvis_key_requirement_dir=""
jarvis_key_restore_inputs() {
  local result=0
  if [[ $jarvis_key_config_saved == true ]]; then
    user_config_restore "$sandbox/jarvis-key-config-before.json" &&
      cmp -s -- "$sandbox/jarvis-key-config-before.json" "$jarvis_key_config" ||
      { fail "jarvis-keys: shell.json restoration differs"; result=1; }
  fi
  if [[ $jarvis_key_lua_saved == true ]]; then
    hypr_lua_restore jarvis-keys &&
      cmp -s -- "$sandbox/hyprland-jarvis-keys.lua" "$jarvis_key_lua" ||
      { fail "jarvis-keys: hyprland.lua restoration differs"; result=1; }
  fi
  return "$result"
}
jarvis_key_drop_requirements() {
  local directory="$jarvis_key_requirement_dir" command result=0
  [[ -n $directory ]] || return 0
  # The nested Bubble row can select a different shell. The command
  # directory saved before it starts still belongs to Keys.
  [[ ${directory%/*} == "$sandbox" && ${directory##*/} == tree-*.commands &&
     -d $directory && ! -L $directory && -O $directory ]] || return 1
  for command in "${jarvis_requirement_standins[@]}"; do
    if [[ ! $command =~ ^[[:alnum:]_.+-]+$ || $command == . || $command == .. ]]; then
      result=1
      continue
    fi
    rm -f -- "$directory/$command" || result=1
  done
  return "$result"
}
jarvis_key_abandon() {
  local result=0
  # smoke_row already stops and reaps the row's keyboard child.
  if [[ -n $hold_fd ]]; then exec {hold_fd}>&- || result=1; fi
  if [[ -n ${shell_pid:-} && $shell_pid != "$jarvis_key_entry_runner" ]]; then
    [[ -z ${instance_log:-} ]] || row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
    stop_shell || result=1
    # notes_off never ran, so the state its notes_on began is still there.
    if [[ $notes_fresh == yes ]]; then rm -rf -- "${home:?}/.local/state/vgshell/notifications" || result=1; fi
    notes_fresh=""
  fi
  jarvis_key_drop_requirements || { fail "jarvis-keys: private requirement restoration failed"; result=1; }
  jarvis_key_restore_inputs || result=1
  return "$result"
}
smoke_row_abandon=(jarvis_key_abandon)
cp -- "$jarvis_key_config" "$sandbox/jarvis-key-config-before.json"
jarvis_key_config_saved=true
hypr_lua_save jarvis-keys
jarvis_key_lua_saved=true
jarvis_fixture_begin
jarvis_key_backend="$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js"
jarvis_key_gates="$sandbox/jarvis-key-gates"
expect "the key row starts with Jarvis disabled" absent ipc smoke jarvisProcess
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" "$jarvis_key_backend" "$jarvis_key_gates" --mapped-indicator
jarvis_key_downs="$jarvis_key_gates/reducer-downs.jsonl"
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-key-records "$jarvis_key_backend"
jarvis_gate="$sandbox/jarvis-key-startup-gate"
jarvis_seen="$sandbox/jarvis-key-startup-seen"
"$node_bin" "$source_repo/scripts/fixtures/jarvis/prepare.js" --gate-daemon "$jarvis_key_backend" "$jarvis_gate" "$jarvis_seen"
jarvis_fixture_copy jarvis-keys-input "$jarvis_fixture_tree" "$jarvis_fixture_shim"
jarvis_key_select() {
  jarvis_fixture_begin "$sandbox/tree-jarvis-keys-input" "$sandbox/tree-jarvis-keys-input.commands"
}
jarvis_rescan

jarvis_key_state() { # FIELD
  ipc smoke jarvisProcess | py_reply '
import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None:
    print("pending")
elif sys.argv[1] == "phase":
    print(d["phase"])
elif sys.argv[1] == "stale":
    print(d["state"]["stale"])
elif sys.argv[1] == "holdToTalk":
    print(str(d["state"]["settings"]["holdToTalk"]).lower())
elif sys.argv[1] == "gate":
    gate=d["state"]["gate"]
    print(gate["kind"] if gate["kind"]=="up" else gate["reason"])
else:
    print(d["state"][sys.argv[1]]["kind"])
' "$1"
}
jarvis_key_effects() { # KIND
  python3 - "$jarvis_key_gates/effects.jsonl" "$1" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
print(sum(json.loads(line)["kind"] == sys.argv[2] for line in p.read_text().splitlines()) if p.exists() else 0)
PY
}
jarvis_key_intents="$jarvis_key_gates/received-intents.jsonl"
jarvis_key_received() { # count|START_INDEX
  python3 - "$jarvis_key_intents" "$1" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
rows=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
print(len(rows) if sys.argv[2]=='count' else json.dumps(rows[int(sys.argv[2]):]))
PY
}
jarvis_key_gate() { : >"$jarvis_key_gates/$1"; }
# notes_on for a shell about to take a Talk, once that shell owns the name.
# After its notes_off the shell still owns the name with nothing to draw a
# notice (NotificationHub.holdsName), so no Talk may follow in that shell.
jarvis_key_notes_on() { # LABEL
  notes_on "$1"
  leak_name_wait org.freedesktop.Notifications shell || { fail "$1: this shell does not own the notification name"; return 1; }
}
# The microphone notices the server has taken since its saved History began.
# With its panel closed, panel-state lists each toast on screen and each
# History entry once, and a toast enters History as it expires or is
# dismissed, a transient one too (rows/notifications.sh, Brief transient).
jarvis_key_mic_notices() {
  ipc vgs.notifications invoke panel-state '' | py_reply '
import json,sys
print(sum(r["app"]=="Jarvis" and r["summary"]=="Jarvis Voice" and "It does not hear you while it speaks" in r["body"]
          for r in json.load(sys.stdin)["rows"]))
'
}
# Jarvis hands over a notice in the turn that publishes the Talk's state, and
# notify-send ends only once the server has answered. So with no send
# running, every notice of a Talk the row has read is in the count.
jarvis_key_expect_mic_notices() { # LABEL COUNT
  expect_poll "$1: every notice send has ended" 0 ipc smoke themeNoticeRuns
  expect "$1" "$2" jarvis_key_mic_notices
}
jarvis_key_hold() { # true|false
  user_config_write python3 - "$jarvis_key_config" "$1" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1]); value=json.loads(p.read_text())
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
row["holdToTalk"]=json.loads(sys.argv[2])
print(json.dumps(value))
PY
  expect "deliver the Jarvis hold setting" ok ipc shell reloadConfig
  expect_poll "the running daemon receives Hold to talk" "$1" jarvis_key_state holdToTalk
}
# Sleep until MS milliseconds have passed since AT, a now_ms reading.
jarvis_key_wait_past() { # AT MS
  local left=$(( $1 + $2 - $(now_ms) ))
  (( left <= 0 )) || sleep "$((left / 1000)).$(printf '%03d' $((left % 1000)))"
}
# Every independent press starts after the reducer's repeat interval. The
# explicit repeat inputs below use the physical sender directly.
jarvis_key_spacing="$("$node_bin" -e '
const [library, file] = process.argv.slice(1);
const ms = require(library).load(file).TOGGLE_DEBOUNCE_MS;
if (!Number.isSafeInteger(ms) || ms <= 0) throw new Error("jarvis-keys: invalid Session debounce");
console.log(ms / 1000);' "$repo/bin/lib/qml-library.js" "$repo/shell/plugins/vgs.jarvis/Session.js")"
jarvis_key_talk_down() {
  sleep "$jarvis_key_spacing"
  hold_send "down 133" "down 44"
  jarvis_key_down_at="$(now_ms)"
}
jarvis_key_talk_up() { hold_send "up 44" "up 133"; }
jarvis_key_tap() { jarvis_key_talk_down; jarvis_key_talk_up; }
jarvis_key_down_count() { wc -l <"$jarvis_key_downs"; }
jarvis_key_lock() {
  expect "Lock takes the nested session" ok ipc vgs.lock invoke lock ''
  expect_poll "the compositor confirms the lock" true ipc smoke readInstance service vgs.lock secure
  expect "the shell reads locked" true ipc shell locked
  expect_poll "the daemon's locked hello retires Talk" locked jarvis_key_state gate
  expect "the lock ends the hold" released jarvis_key_state input
  expect_poll "the lock closes capture" closed jarvis_key_state capture
}
jarvis_key_after_unlock() { # delegate|ordinary
  local opens downs start elapsed cpu host
  opens="$(jarvis_key_effects capture-open)"
  downs="$(jarvis_key_down_count)"
  if [[ $1 == delegate ]]; then
    expect "the delegate gets temporary access" ok ipc vgs.lock invoke delegate-unlock '{"seconds":60}'
  else
    # The Probe takes the successful authentication path at SessionLock.unlock.
    expect "the ordinary unlock releases the session" ok ipc smoke sessionUnlock
  fi
  expect_poll "$1 unlock reaches Jarvis's session reader" false ipc smoke readInstance service vgs.jarvis locked
  cpu="$(cpu_some_us)"
  host="$(host_cpu_some_us)"
  start="$(now_ms)"
  # Match the reported 2–4 s gap. The daemon's answer must not gate the press.
  jarvis_key_wait_past "$start" 2500
  jarvis_key_talk_down
  elapsed=$((jarvis_key_down_at - start))
  printf 'jarvis-keys: unlock=%s press_ms=%s cpu_some_pct=%s %s\n' "$1" "$elapsed" \
    "$(cpu_some_pct "$cpu" "$(cpu_some_us)" "$elapsed")" "$(host_notes "$host" "$elapsed")"
  hold_barrier
  expect "$1 unlock: the daemon's hello opens the gate" up jarvis_key_state gate
  expect_poll "$1 unlock: the first press starts listening" listening jarvis_key_state phase
  expect "$1 unlock: the first press reaches Session" "$((downs + 1))" jarvis_key_down_count
  expect "$1 unlock: the first press opens one capture" "$((opens + 1))" jarvis_key_effects capture-open
  expect "$1 unlock: the orb is shown" shown jarvis_key_state indicator
}
jarvis_key_check_pair() { # distinct|inside
  expect_poll "both $1 physical presses reach the Session reducer" 2 jarvis_key_down_count
  if python3 - "$jarvis_key_downs" "$1" <<'PY'
import json,sys
from pathlib import Path
rows=[json.loads(line) for line in Path(sys.argv[1]).read_text().splitlines()]
if len(rows)!=2:
    raise SystemExit("jarvis-keys: down receipt count="+str(len(rows)))
first,second=rows
delta=second["at"]-first["at"]
bound=first["bound"]
pair=sys.argv[2]
print("jarvis-keys: reducer-pair="+pair+" "+json.dumps(
    {"source":"Session.reduce event.at","first":first,"second":second,"delta_ms":delta,"bound_ms":bound}), flush=True)

def check(first, second, pair):
    if first["bound"] != second["bound"] or not first["accepted"] or first["ignored"]:
        raise ValueError("first physical down was not accepted under the same bound")
    elapsed = second["at"] - first["at"]
    inside = 0 <= elapsed < first["bound"]
    if elapsed < 0 or inside != (pair == "inside"):
        raise ValueError("physical down timing differed")
    if second["accepted"] == inside or second["ignored"] != inside:
        raise ValueError("second physical down outcome differed")

check(first, second, pair)
if pair == "inside":
    try:
        check(first, {**second, "accepted": True, "ignored": False}, pair)
    except ValueError as error:
        if str(error) != "second physical down outcome differed":
            raise
        print("jarvis-keys: control=inside-bound-accepted rejected by reducer outcome check")
    else:
        raise SystemExit("accepted inside-bound down escaped the receipt checker")
PY
  then ok "$1 presses have the required receipt times and reducer outcomes"
  else fail "$1 presses have the wrong receipt times or reducer outcomes"
  fi
}
jarvis_key_stop() { hold_send "down 133" "down 37" "down 53" "up 53" "up 37" "up 133"; }
jarvis_key_commit() { expect_poll "release commits the scripted utterance" thinking jarvis_key_state phase; }
jarvis_key_commit_control() {
  (failures=0 behaviour_failures=0
   jarvis_key_commit >"$sandbox/jarvis-key-release-control.log"
   echo "$failures")
}
jarvis_key_expiry_assertion() {
  expect_poll "the missing release retires the conversation" ended jarvis_key_state conversation
}
jarvis_key_expiry_control() {
  (failures=0 behaviour_failures=0
   jarvis_key_expiry_assertion >"$sandbox/jarvis-key-expiry-control.log"
   echo "$failures")
}
jarvis_key_dispatch() {
  jarvis_key_initial_opens="$(jarvis_key_effects capture-open)"
  expect "Hyprland accepts a bare Talk dispatch" ok hypr dispatch 'hl.dsp.global("vgs.jarvis:talk")'
  expect_poll "a bare Talk dispatch opens one scripted capture" "$((jarvis_key_initial_opens + 1))" jarvis_key_effects capture-open
}
jarvis_key_expiry_effects() { # START_INDEX
  python3 - "$jarvis_key_gates/effects.jsonl" "$1" <<'PY'
import json,sys
from pathlib import Path
rows=[json.loads(line) for line in Path(sys.argv[1]).read_text().splitlines()[int(sys.argv[2]):]]
print(" ".join(row["kind"]+":"+row["mode"] if row["kind"]=="speech-close" else row["kind"]
               for row in rows if row["kind"] in ("speech-close", "capture-close", "brain-send")))
PY
}
jarvis_key_bind_counts() {
  hypr -j binds | py_reply '
import collections,json,sys
counts=collections.Counter(row.get("description") for row in json.load(sys.stdin))
print(" ".join(f"{name}={counts[name]}" for name in ("vgs.jarvis:talk", "vgs.jarvis:talk.release")))
'
}
jarvis_key_request_restart() { # TREE
  local reply
  if ! reply="$("${shell_env[@]}" "$1/bin/vgshell" restart)" ||
    [[ ! $reply =~ ^ok\ pid=([0-9]+)$ || ${BASH_REMATCH[1]} == "$shell_qs_pid" ]]; then
    fail "vgshell restart did not return a replacement shell: $reply"
    return 1
  fi
  jarvis_key_restarted_qs="${BASH_REMATCH[1]}"
}
jarvis_key_adopt_restart() { # TREE
  local runner
  runner="$(awk '$1 == "PPid:" { print $2 }' "/proc/$jarvis_key_restarted_qs/status")"
  if [[ ! $runner =~ ^[0-9]+$ || $(in_harness_tree "$runner" "$compositor_pid") != yes ]]; then
    fail "the restarted shell's runner does not belong to the nested compositor"
    return 1
  fi
  wait "$shell_pid" || :
  shell_pid="$runner"
  shell_log="$home/.local/state/vgshell/run.log"
  shell_ready "$1" "$shell_log"
}
jarvis_shortcuts() {
  hypr globalshortcuts | python3 -c 'import json,re,sys; print(json.dumps(sorted(set(re.findall(r"vgs\.jarvis:[A-Za-z0-9_.-]+", sys.stdin.read())))))'
}
# Compare the exact shipped binding and menu shortcut IDs at their owner.
jarvis_shipped_shortcuts() {
  python3 - "$repo/shell/plugins/vgs.jarvis/manifest.json" <<'PYSHORTCUTS'
import json,sys
manifest=json.load(open(sys.argv[1]))
binds=manifest["hyprland"]["binds"]
names={bind["shortcut"] for bind in binds}
names.update(bind["shortcut"]+".release" for bind in binds if bind.get("hold") is True)
names.update(row["shortcut"] for row in manifest["menu"].values())
print(json.dumps(sorted(manifest["id"]+":"+name for name in names)))
PYSHORTCUTS
}
jarvis_shortcut_assertion() {
  expect_poll "Jarvis registers exactly its shipped binding and menu shortcuts" "$(jarvis_shipped_shortcuts)" jarvis_shortcuts
}
jarvis_shortcut_control() {
  (failures=0 behaviour_failures=0
   jarvis_shortcut_assertion >"$sandbox/jarvis-home-shortcut-control.log"
   echo "$failures")
}
jarvis_key_launcher() { ipc smoke jarvisProcess | jarvis_launcher_pid; }
jarvis_key_kind() { ipc smoke readInstance service vgs.jarvis lifetime | py_reply 'import json,sys; print(json.load(sys.stdin)["kind"])'; }
# A daemon start that never comes: a launcher this row starts, with no
# daemon below it, held past the bound or ended after 0.5 s. The daemon
# read waits its whole bound, or ends when the launcher does, then names
# the cause and returns, so the caller decides; it ends no run.
jarvis_daemon_wait_control() { # held|ended
  local standin started got status=0 elapsed floor=met
  if [[ $1 == held ]]; then sleep 30 </dev/null >/dev/null 2>&1 & else sleep 0.5 </dev/null >/dev/null 2>&1 & fi
  standin=$!
  started="$(now_ms)"
  got="$(jarvis_descendants "$standin" 2>&1)" || status=$?
  elapsed=$(( $(now_ms) - started ))
  # Only the held stand-in still runs: the ended one exited before the read
  # returned, and its number is no longer this row's to signal.
  [[ $1 != held ]] || kill "$standin" 2>/dev/null || true
  wait "$standin" || true
  if [[ $1 == held ]] && (( elapsed < jarvis_daemon_bound_ms )); then floor="early:${elapsed}ms"; fi
  printf 'status=%s floor=%s cause=%s\n' "$status" "$floor" "${got% launcher=*}"
}
jarvis_key_stopped() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
d=json.load(sys.stdin)["status"].get("detail")
s=d["state"] if d is not None else None
ok=s is not None and d["phase"]=="idle" and all(s[k]["kind"]==v for k,v in
    {"conversation":"active","capture":"closed","playback":"idle","turn":"none"}.items())
print("stopped" if ok else "pending")
'
}
jarvis_key_stop_assertion() { expect_poll "active physical Stop cancels the turn and keeps the conversation" stopped jarvis_key_stopped; }
jarvis_key_stop_control() {
  (failures=0 behaviour_failures=0
   jarvis_key_stop_assertion >"$sandbox/jarvis-key-stop-$1-control.log"
   echo "$failures")
}
jarvis_key_turn() { # PHASE
  jarvis_key_talk_down
  expect_poll "the physical Stop case starts capture" listening jarvis_key_state phase
  jarvis_key_talk_up
  jarvis_key_commit
  if [[ $1 == speaking ]]; then
    local starts
    starts="$(jarvis_key_effects playback-start)"
    jarvis_key_gate brain
    expect_poll "the physical Stop case starts speaking" speaking jarvis_key_state phase
    expect_poll "the scripted playback actually starts" "$((starts + 1))" jarvis_key_effects playback-start
  fi
}
jarvis_key_active_stop() { # PHASE
  local effect late stale before starts
  jarvis_key_turn "$1"
  if [[ $1 == thinking ]]; then effect=brain-cancel; late=late-brain; else effect=playback-flush; late=late-played; fi
  before="$(jarvis_key_effects "$effect")"
  starts="$(jarvis_key_effects playback-start)"
  jarvis_key_stop
  jarvis_key_stop_assertion
  expect "active physical Stop delivers $effect" "$((before + 1))" jarvis_key_effects "$effect"
  read_count stale "jarvis-keys: stale callbacks before" jarvis_key_state stale
  jarvis_key_gate "$late"
  # The scripted fixture emits transcript, play and brain-done callbacks for
  # the late brain; the speech path waits only for its late playback callback.
  if [[ $1 == thinking ]]; then stale=$((stale + 3)); else stale=$((stale + 1)); fi
  expect_poll "the prior turn's callback is received and discarded" "$stale" jarvis_key_state stale
  jarvis_key_stop_assertion
  expect "a stale callback starts no new playback" "$starts" jarvis_key_effects playback-start
}
# The inner row can replace the Probe that owns this registration/counter.
jarvis_key_resume_marker() {
  local reply
  reply="$(ipc smoke holdMarkerStart)" || { fail "jarvis-keys: marker reacquisition failed"; return 1; }
  if [[ $reply != ok && $reply != held ]]; then
    fail "jarvis-keys: marker reacquisition reply=$reply"
    return 1
  fi
  expect_poll "the observer's native ordering marker is registered after the bubble" 1 hold_native smoke:hold-marker
  read_count hold_markers "jarvis-keys: ordering markers after the bubble" ipc smoke holdMarkerCount
}
jarvis_key_startup() {
  rm -f -- "$jarvis_gate" "$jarvis_seen"
  expect "the gated key service enables" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the startup daemon consumes hello" seen jarvis_seen_hello
}
jarvis_key_unavailable_stop_assertion() {
  expect "an unavailable physical Stop leaves startup running" '{"kind":"starting"}' ipc smoke readInstance service vgs.jarvis lifetime
}
jarvis_key_unavailable_stop_control() {
  (failures=0 behaviour_failures=0
   jarvis_key_unavailable_stop_assertion >"$sandbox/jarvis-key-unavailable-stop-control.log"
   echo "$failures")
}

# Remove only the new home registration. The manifest still offers it.
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control jarvis-keys-no-home "$jarvis_fixture_tree"
jarvis_rescan
# A seen file an earlier start left would answer before this daemon exists.
rm -f -- "$jarvis_seen"
expect "the missing-home shortcut control enables" ok ipc shell setPluginEnabled vgs.jarvis true
expect_poll "the shortcut control's daemon consumes hello" seen jarvis_seen_hello
expect "removing the home registration breaks the shipped shortcut assertion" 1 jarvis_shortcut_control
jarvis_disable
jarvis_key_select
jarvis_rescan

# A disable issued during a daemon start: with no gate the daemon's hello
# answer is held, the service can report no launcher yet, and a launcher
# can exist before its daemon does.
rm -f -- "$jarvis_gate" "$jarvis_seen"
expect "the held start enables" ok ipc shell setPluginEnabled vgs.jarvis true
expect_poll "the disable comes while the service is starting" starting jarvis_key_kind
jarvis_disable
expect "a launcher whose daemon never starts fails the daemon read with its named cause" \
  "status=1 floor=met cause=jarvis-row: daemon-wait=timeout daemon-count=0 bound_ms=$jarvis_daemon_bound_ms" jarvis_daemon_wait_control held
expect "a launcher that ends before its daemon starts ends the daemon read with its named cause" \
  "status=1 floor=met cause=jarvis-row: daemon-wait=launcher-ended daemon-count=0" jarvis_daemon_wait_control ended
# A disable with no start: the launcher wait passes its bound. The row
# fails with the named cause and goes on; under the row's set -e a return
# 1 would end the subshell before it writes its result.
set +e
(set -e; failures=0 behaviour_failures=0
 jarvis_disable >"$sandbox/jarvis-disable-control.log" 2>&1
 echo "$failures" >"$sandbox/jarvis-disable-control.failures")
jarvis_disable_control_status=$?
set -e
expect "a disable with no start fails the row with its named cause and ends no run" \
  "status=0 row=failed cause=launcher-wait=timeout" python3 -c '
import os, re, sys
log = open(sys.argv[1]).read()
failures = open(sys.argv[2]).read().strip() if os.path.exists(sys.argv[2]) else "unwritten"
row = "failed" if failures.isdigit() and int(failures) > 0 else failures
cause = re.search(r"FAIL  the Jarvis launcher is unreadable before disable: jarvis-row: (launcher-wait=[a-z]+)", log)
print("status=%s row=%s cause=%s" % (sys.argv[3], row, cause.group(1) if cause else "none"))
' "$sandbox/jarvis-disable-control.log" "$sandbox/jarvis-disable-control.failures" "$jarvis_disable_control_status"

printf '%s\n' \
  'hl.config({ input = { resolve_binds_by_sym = false } })' \
  'hl.bind("code:67", hl.dsp.global("smoke:hold-marker"), { description = "smoke:hold-marker", ignore_mods = true })' >>"$jarvis_key_lua"
expect "Jarvis keys use the physical evdev map" ok hypr reload config-only
expect "the observer provides the key ordering marker" ok ipc smoke holdMarkerStart
hold_markers="$(ipc smoke holdMarkerCount)"
hold_delayed_keyboard=""
hold_start_keyboard jarvis "$sandbox/keyboard" us ""

# Restore the previous unavailable Stop behavior in the disposable plugin.
# Only the lifetime assertion runs against this copy.
notes_on "the unavailable Stop control"
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control jarvis-keys-unavailable-stop "$jarvis_fixture_tree"
jarvis_rescan
jarvis_key_startup
jarvis_key_stop
hold_barrier
expect "previous unavailable Stop behavior fails the startup lifetime assertion" 1 jarvis_key_unavailable_stop_control
jarvis_disable
notes_off "the unavailable Stop control"
jarvis_key_select
jarvis_rescan
jarvis_key_resume_marker

jarvis_key_notes_on "the active Stop cases"
jarvis_key_startup
jarvis_key_stop_launcher="$(ipc smoke jarvisProcess | jarvis_launcher_pid)"
jarvis_key_stop_daemon="$(jarvis_descendants "$jarvis_key_stop_launcher")"
jarvis_key_stop
hold_barrier
jarvis_key_unavailable_stop_assertion
expect "an unavailable Close leaves startup running" 'refused: jarvis=not-ready' ipc vgs.jarvis invoke close ''
: >"$jarvis_gate"
expect_poll "ready acknowledges the startup" '{"kind":"ready"}' ipc smoke readInstance service vgs.jarvis lifetime
expect "the original launcher reaches ready" "$jarvis_key_stop_launcher" jarvis_key_launcher
expect "the original child reaches ready" "$jarvis_key_stop_daemon" jarvis_descendants "$jarvis_key_stop_launcher"
jarvis_shortcut_assertion
expect_poll "the service reads the effective default key map" \
  '{"talk":"SUPER+code:44","voice-mute":"SUPER+CTRL+M","stop":"SUPER+CTRL+X","close":null,"confirm":"SUPER+CTRL+Y","confirm-always":"SUPER+CTRL+SHIFT+Y","deny":null,"console":"SUPER+ALT+C"}' \
  ipc smoke readInstance service vgs.jarvis effectiveKeys
jarvis_key_hold true
jarvis_key_active_stop thinking
jarvis_key_active_stop speaking
# A restart can restore files and flags, not an in-memory conversation.
# Close the held conversation before the nested row captures its baseline.
jarvis_key_gate silent-capture
jarvis_key_tap
expect_poll "the bubble boundary has no retained active conversation" ended jarvis_key_state conversation
expect_poll "the bubble boundary has released capture" closed jarvis_key_state capture
notes_off "the active Stop cases"
expect_poll "the bubble boundary has no incoming orb layer" 0 layer_count vgs:layer
rm -f -- "$jarvis_key_gates/silent-capture"
# This shell owns the notification name until it exits. The nested row
# starts from a shell that does not, with Jarvis ready.
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
start_shell "$jarvis_fixture_tree" "$smoke_log_dir/jarvis-keys-boundary.log" bar PATH="$jarvis_fixture_shim:$shim:$shell_host_path"
expect_poll "the bubble boundary has a ready Jarvis daemon" ready jarvis_wait_ready
# The bubble's requirement stand-ins span its row boundary: the scan closes
# Jarvis's enable-time notice before the nested row captures its baseline.
jarvis_key_requirement_dir="$jarvis_fixture_shim"
jarvis_setup_requirements "$jarvis_fixture_shim"
rescan "the bubble requirement stand-ins are ready before its boundary"
expect_poll "no requirement notice enters the bubble row" null notice_shown
jarvis_key_resume_tree="$jarvis_fixture_tree"
jarvis_key_resume_shim="$jarvis_fixture_shim"
smoke_row jarvis-bubble
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
start_shell "$jarvis_key_resume_tree" "$smoke_log_dir/jarvis-keys-resumed.log" bar PATH="$jarvis_key_resume_shim:$shim:$shell_host_path"
jarvis_enable
jarvis_key_hold true
jarvis_key_before_binds="$(jarvis_key_bind_counts)"
printf 'jarvis-keys: before fixture restart %s\n' "$jarvis_key_before_binds"
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
jarvis_key_request_restart "$jarvis_key_resume_tree"
jarvis_key_adopt_restart "$jarvis_key_resume_tree"
expect_poll "the restarted scripted Jarvis daemon answers hello" ready jarvis_wait_ready
jarvis_restore_requirements "$jarvis_fixture_shim"
jarvis_key_requirement_dir=""
jarvis_key_resume_marker
jarvis_key_notes_on "the restarted keys"
read_count jarvis_key_notices_before "jarvis-keys: microphone notices before the first Talk" jarvis_key_mic_notices
jarvis_key_initial_opens="$(jarvis_key_effects capture-open)"
jarvis_key_talk_down
expect_poll "the physical talk key starts listening" listening jarvis_key_state phase
jarvis_key_after_binds="$(jarvis_key_bind_counts)"
printf 'jarvis-keys: after fixture restart %s\n' "$jarvis_key_after_binds"
expect "one key press opens one scripted capture" "$((jarvis_key_initial_opens + 1))" jarvis_key_effects capture-open
jarvis_key_received_before="$(jarvis_key_received count)"
hold_send "down 44" "down 44"
hold_barrier
expect "physical repeat opens no second capture" "$((jarvis_key_initial_opens + 1))" jarvis_key_effects capture-open
jarvis_key_talk_up
jarvis_key_commit
expect "physical repeat sends only the release intent" "$((jarvis_key_received_before + 1))" jarvis_key_received count
jarvis_key_gate brain
expect_poll "the scripted brain starts speaking" speaking jarvis_key_state phase
jarvis_key_gate played
expect_poll "scripted playback returns to idle" idle jarvis_key_state phase

# The checked hold leaves the conversation open after the reply. A silent
# short tap closes it using the engine's explicit final-empty outcome.
expect "the held reply keeps its conversation" active jarvis_key_state conversation
: >"$jarvis_key_downs"
jarvis_key_gate silent-capture
jarvis_key_tap
expect_poll "a silent short tap closes the conversation" ended jarvis_key_state conversation
expect_poll "a silent tap releases capture" closed jarvis_key_state capture
expect "silence is no fault" none jarvis_key_state fault
rm -f -- "$jarvis_key_gates/silent-capture"

# Cross the old 600 ms tap boundary on the same silent port, using the
# actual key-down timestamp so time already spent admitting capture counts.
jarvis_key_gate silent-capture
jarvis_key_talk_down
expect_poll "a long silent hold first acquires capture" open jarvis_key_state capture
jarvis_key_check_pair distinct
jarvis_key_wait_past "$jarvis_key_down_at" 800
jarvis_key_talk_up
expect_poll "a long silent release ends the call" ended jarvis_key_state conversation
expect_poll "a long silent release retires its recorder" closed jarvis_key_state capture

# A separate pair comes from the same physical keyboard, with no spacing
# inside it. Its second press must reach Session and leave it unchanged.
: >"$jarvis_key_downs"
jarvis_key_talk_log='jarvis: stderr=jarvis: info talk='
jarvis_key_log_before="$(log_lines "$jarvis_key_talk_log")"
jarvis_key_started_log="${jarvis_key_talk_log}started time=[0-9T:.-]+Z$"
jarvis_key_refused_log="${jarvis_key_talk_log}refused reason=debounce time=[0-9T:.-]+Z$"
jarvis_key_started_before="$(log_lines "$jarvis_key_started_log")"
jarvis_key_refused_before="$(log_lines "$jarvis_key_refused_log")"
jarvis_key_gate silent-capture
jarvis_key_tap
hold_send "down 133" "down 44" "up 44" "up 133"
jarvis_key_check_pair inside
expect_poll "the inside-bound pair leaves a closed conversation" ended jarvis_key_state conversation
expect_log "the ignored press logs its fixed reason" "$((jarvis_key_refused_before + 1))" "$jarvis_key_refused_log"
expect "the earlier press logs a start" "$((jarvis_key_started_before + 1))" log_lines "$jarvis_key_started_log"
expect "the pair logs exactly one outcome per press" "$((jarvis_key_log_before + 2))" log_lines "$jarvis_key_talk_log"
jarvis_key_hold false
jarvis_key_talk_down
expect_poll "default Talk opens a conversation" listening jarvis_key_state phase
jarvis_key_talk_up
hold_barrier
expect "default release keeps listening" conversation jarvis_key_state input
jarvis_key_gate final
expect_poll "the turn detector commits speech" thinking jarvis_key_state phase
jarvis_key_gate brain
expect_poll "the answer speaks" speaking jarvis_key_state phase
jarvis_key_gate played
expect_poll "default Talk listens after its answer" listening jarvis_key_state phase
jarvis_key_talk_down
jarvis_key_talk_up
expect_poll "the next press commits confirmed empty input and closes its conversation" ended jarvis_key_state conversation
expect_poll "closing releases capture" closed jarvis_key_state capture
expect "closing leaves no fault" none jarvis_key_state fault

jarvis_key_talk_down
jarvis_key_talk_up
expect_poll "a new default conversation listens" listening jarvis_key_state phase
jarvis_key_gate final
expect_poll "the next default turn commits" thinking jarvis_key_state phase
jarvis_key_gate brain
expect_poll "the next default answer speaks" speaking jarvis_key_state phase
jarvis_key_stop
expect_poll "default Stop resumes listening" listening jarvis_key_state phase
expect "default Stop keeps its conversation" active jarvis_key_state conversation
expect "default Stop flushes playback" idle jarvis_key_state playback
jarvis_key_gate final
expect_poll "speech after Stop commits in the same conversation" thinking jarvis_key_state phase
jarvis_key_gate brain
expect_poll "the answer after Stop speaks" speaking jarvis_key_state phase
jarvis_key_talk_down
jarvis_key_talk_up
expect_poll "default Talk also closes during a reply" ended jarvis_key_state conversation
expect_poll "closing during a reply releases capture" closed jarvis_key_state capture
expect_poll "closing during a reply flushes playback" idle jarvis_key_state playback
expect "closing during a reply is no fault" none jarvis_key_state fault
jarvis_key_expect_mic_notices "many conversations give exactly one microphone notice" "$((jarvis_key_notices_before + 1))"

# The fixture holds the exclusive lock capability. Keep the sleep hook off
# before enabling Lock, and restore the saved configuration after the probes.
cp -- "$jarvis_key_config" "$sandbox/jarvis-key-before-lock.json"
jarvis_key_probe_before="$(plugin_enabled acme.probe)"
case "$jarvis_key_probe_before" in
  True) expect "the fixture releases the lock capability" ok ipc shell setPluginEnabled acme.probe false ;;
  False|absent) ;;
  *) fail "the lock fixture's enablement is unreadable"; return 1 ;;
esac
user_config_write python3 - "$jarvis_key_config" <<'PY'
import json,sys
config=json.load(open(sys.argv[1]))
rows=config.setdefault("plugins", [])
row=next((r for r in rows if r["id"]=="vgs.lock"),None)
if row is None:
    row={"id":"vgs.lock"}
    rows.append(row)
row.update(idleLockSeconds=0, lockBeforeSleep=False, allowDelegateUnlock=True)
print(json.dumps(config))
PY
expect "load the private lock settings" ok ipc shell reloadConfig
leak_name_wait org.freedesktop.Notifications shell || { fail "the lock notice has no notification server"; return 1; }
expect "enable the nested lock" ok ipc shell setPluginEnabled vgs.lock true
expect_poll "the lock allows delegate access" true ipc smoke readInstance service vgs.lock delegateAllowed
jarvis_key_hold true
jarvis_key_lock
jarvis_key_after_unlock delegate
# Relock before key-up. The next stroke must work even when Hyprland
# drops the physical release behind the lock.
jarvis_key_lock
jarvis_key_releases="$(log_lines '^up 133$' "$hold_keyboard_log")"
jarvis_key_received_before="$(jarvis_key_received count)"
jarvis_key_talk_up
expect_poll "the physical release lands under the lock" "$((jarvis_key_releases + 1))" log_lines '^up 133$' "$hold_keyboard_log"
expect "the locked release sends no intent to Jarvis" "$jarvis_key_received_before" jarvis_key_received count
jarvis_key_after_unlock ordinary
jarvis_key_talk_up
hold_barrier
expect "disable the nested lock" ok ipc shell setPluginEnabled vgs.lock false
notes_clear "the temporary unlock notice"
user_config_restore "$sandbox/jarvis-key-before-lock.json"
expect "restore the configuration before the Stop controls" ok ipc shell reloadConfig
expect_poll "restore the fixture's enablement" "$jarvis_key_probe_before" plugin_enabled acme.probe

# Preserve both registration and wire dispatch. Misroute only Stop.
jarvis_disable
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control jarvis-keys-stop-to-talk-up "$jarvis_fixture_tree"
jarvis_rescan
for jarvis_key_phase in thinking speaking; do
  jarvis_enable
  jarvis_key_hold true
  jarvis_key_turn "$jarvis_key_phase"
  jarvis_key_stop
  hold_barrier
  expect "Stop-to-talk-up fails the same active $jarvis_key_phase assertion" 1 jarvis_key_stop_control "$jarvis_key_phase"
  jarvis_disable
done
# Each of the two enables above built a new Service, whose own one notice is
# due. The first Service's card was dismissed after the lock probes, so a
# reader that missed a repeat or a gone card fails here.
jarvis_key_expect_mic_notices "control: two rebuilt services add one counted notice each" "$((jarvis_key_notices_before + 3))"
notes_off "the restarted keys"
jarvis_key_select
jarvis_key_resume_marker

# Preserve the registration and its pressed behavior. Drop only delivery of
# the release callback; the same commit assertion must fail once.
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control jarvis-keys-no-release "$jarvis_fixture_tree"
jarvis_rescan
jarvis_key_notes_on "the release control"
jarvis_enable
jarvis_key_hold true
jarvis_key_talk_down
expect_poll "the release control retains actual key-down delivery" listening jarvis_key_state phase
jarvis_key_talk_up
hold_barrier
expect "dropping release delivery breaks the real phase assertion" 1 jarvis_key_commit_control
jarvis_disable
notes_off "the release control"
rescan "the release control is disabled without another source edit"

# Use private duplex ports to check connection teardown before audio close.
# Only the disposable Probe adjusts the live deadline, after Talk arms it.
jarvis_fixture_copy jarvis-keys-deadline "$repo" "$sandbox/tree-jarvis-keys-input.commands"
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" \
  "$sandbox/tree-jarvis-keys-deadline/shell/plugins/vgs.jarvis/backend/jarvisd.js" "$jarvis_key_gates" --mapped-indicator --duplex
jarvis_fixture_begin "$sandbox/tree-jarvis-keys-deadline" "$sandbox/tree-jarvis-keys-deadline.commands"
jarvis_key_notes_on "the stopped deadline"
jarvis_enable
jarvis_key_hold true
jarvis_key_dispatch
expect "the control stops Talk's armed deadline" stopped ipc smoke jarvisTalkDeadline true
expect "a stopped deadline fails the expiry assertion" 1 jarvis_key_expiry_control
expect "the control keeps its conversation" active jarvis_key_state conversation
expect "the control keeps its capture" open jarvis_key_state capture
jarvis_disable
notes_off "the stopped deadline"

jarvis_fixture_begin "$sandbox/tree-jarvis-keys-deadline" "$sandbox/tree-jarvis-keys-deadline.commands"
jarvis_key_resume_marker
jarvis_key_notes_on "the missing release"
jarvis_enable
jarvis_key_hold true
jarvis_key_effect_start="$(wc -l <"$jarvis_key_gates/effects.jsonl")"
jarvis_key_dispatch
expect "the Probe shortens Talk's armed deadline" accelerated ipc smoke jarvisTalkDeadline false
jarvis_key_expiry_assertion
expect_log "the real deadline reports a missing release" 1 'shortcuts: global=vgs[.]jarvis:talk hold=release-timeout$'
expect_poll "the missing release closes capture" closed jarvis_key_state capture
expect "duplex abort precedes capture close" 'speech-close:abort capture-close' jarvis_key_expiry_effects "$jarvis_key_effect_start"
jarvis_key_gate silent-capture
jarvis_key_talk_down
expect_poll "physical Talk after a missing release opens one new capture" "$((jarvis_key_initial_opens + 2))" jarvis_key_effects capture-open
jarvis_key_talk_up
expect_poll "physical Talk closes the new capture on release" ended jarvis_key_state conversation
jarvis_disable
notes_off "the missing release"
expect_poll "disable unregisters every Jarvis key" 0 hold_native vgs.jarvis:
hold_barrier
hold_stop_keyboard
hold_fd=""
expect "the observer releases its ordering marker" ok ipc smoke holdMarkerStop
expect_poll "the key row leaves no ordering marker" 0 hold_native smoke:hold-marker
jarvis_key_restore_inputs
expect "restore the Jarvis key configuration" ok ipc shell reloadConfig
expect "restore the nested keyboard configuration" ok hypr reload config-only
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
start_shell "$repo" "$smoke_log_dir/jarvis-keys-return.log" bar PATH="$jarvis_fixture_shim:$shim:$shell_host_path"
jarvis_enable
expect_poll "the restored stock daemon remains unconfigured" session jarvis_session unconfigured
expect "Jarvis starts the restart with its console closed" 0 window_count Jarvis
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
jarvis_key_request_restart "$repo"
expect "Hyprland accepts the Jarvis console dispatch as soon as restart returns" ok hypr dispatch 'hl.dsp.global("vgs.jarvis:console")'
jarvis_key_adopt_restart "$repo"
jarvis_shortcut_assertion
expect_poll "the dispatched global opens the Jarvis console after restart" 1 window_count Jarvis
expect "close the console opened by the global" ok ipc shell hide window vgs.jarvis
expect "the restored nested keys have no configuration errors" '[]' hypr_reload_errors
jarvis_disable
jarvis_key_requirement_dir="$jarvis_fixture_shim"
jarvis_notice_close "$jarvis_fixture_shim"
jarvis_key_requirement_dir=""
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
jarvis_key_restore_inputs
start_shell "$repo" "$smoke_log_dir/jarvis-keys-stock.log"
smoke_row_abandon=()
