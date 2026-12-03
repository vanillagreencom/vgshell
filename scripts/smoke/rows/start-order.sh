# Start order, D047. The row stops any running shell and starts the
# sandbox's tree again over the default set, every first-party plugin
# enabled as in a live session (harness.sh's default_set_prepare), plus
# two fixtures that name the lock: acme.contention, a background, and
# acme.locker, a service. The compiled QML cache is cleared first, so the
# start compiles as the first start of the run did. It reads:
# - the first bar within the default set's budget, printed as
#   latency_first_bar_ms with first_bar_plugin_set=default; readings above
#   harness.sh's shared CPU pressure limit are unmeasured; the start runs
#   under harness.sh's quiet-host hold, smoke_hold, since other lanes'
#   SMT contention read it over budget at low world pressure (VGS-2530
#   holds the readings);
# - ServiceGate's release, reason first-frame, and in the probe's start
#   order every bar window's first frame before the first service the core
#   built;
# - the lock held by the background and the service not built: at start
#   every surface plugin claims before any service;
# - the theme follow of the start's scan queued in the turn that scan
#   ended, so it never waits on the service gate, which releases on a bar
#   frame in a later turn, and one more follow for a rescan.
# - the user config watcher enters a read and reports its successful
#   completion on a reload of unchanged bytes, with no effective change.
# Three controls start the same state over a mutant copy of the tree, each
# holding its own bin/ and shell/ with config/ and themes/ linked, as
# rows/notices-control.sh does: a service host with no gate builds its
# services in the scan's turn, before the first frame; a background host
# that waits for a built service leaves the lock with the service; a
# follow moved onto the gate's release is queued after its scan's turn; a
# follow that runs only while the services are held queues none for a
# rescan. Before the restart with no bar, the row reads the instance
# lock, D053, with a planted process that outlives the shell and stands in
# for a download: the shell holds no descriptor on the lock; `vgshell
# restart` during that process brings a guarded shell back; after a
# SIGKILL to the shell the same runner starts a new shell, D069, and
# holds the lock while the planted process holds none; and harness.sh's
# stop_shell returns with a relaunched runner's lock free.
# Its controls are a copy of the tree whose runner execs qs with the
# lock's descriptor open, whose restart refuses stop=timeout and after
# whose crash the planted process holds the lock and `vgshell run` exits 75;
# a stop with no
# lock wait, which returns with the lock held while the shell is stopped
# with SIGSTOP; a stop that times out on the lock, which fails and names
# the runner among its holders; and a restart whose engine check refuses,
# which fails once and leaves the shell running. The row restores the incoming
# plugin set and stand-ins before starting the sandbox's own tree again.
# Otherwise the default set's VPN readers can add subprocess calls while
# a later row checks that its widget actions start none.
# loads: scripts/smoke/rows/device-fakes.sh -- state another row leaves
# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: shell/shell.qml shell/Core/ServiceGate.qml shell/Hosts/ServiceHost.qml shell/Hosts/BackgroundHost.qml shell/Hosts/BarHost.qml shell/plugins/* -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py scripts/shell_source.py bin/vgshell-scan -- loads past the mutation process the row runs
set -euo pipefail
start_order_saved="$(mktemp -d "$sandbox/start-order-saved.XXXXXX")"
start_order_paths=(
  "$home/.config/vgshell/shell.json"
  "$home/.config/vgshell/plugins/acme.locker"
  "$home/.config/vgshell/plugins/acme.contention"
  "$shim/mise" "$shim/docker" "$shim/podman" "$shim/pacman"
  "$shim/journalctl" "$shim/busctl"
  "$dev_state" "$home/.local/state/vgshell/updates/status.json"
)
for i in "${!start_order_paths[@]}"; do
  if [[ -e ${start_order_paths[i]} || -L ${start_order_paths[i]} ]]; then
    cp -a -- "${start_order_paths[i]}" "$start_order_saved/$i"
  fi
done
start_order_tailscale_before="$(record_exists vgs.tailscale)"
start_order_vpn_before="$(record_exists vgs.vpn)"
# Stop the default-set readers before restoring their files. Restoration
# gets its own bounded transport; the failed row's IPC latch stays sticky.
start_order_restore_started=false
start_order_restore() {
  [[ $start_order_restore_started == false ]] || return 1
  start_order_restore_started=true
  local ipc_timeout_log="$sandbox/rows/start-order.restore.ipc-timeout.log" i
  local start_order_restore_failures=$failures
  : >"$ipc_timeout_log"
  stop_shell || return
  for i in "${!start_order_paths[@]}"; do
    rm -rf -- "${start_order_paths[i]}" || return
    if [[ -e $start_order_saved/$i || -L $start_order_saved/$i ]]; then
      cp -a -- "$start_order_saved/$i" "${start_order_paths[i]}" || return
    fi
  done
  cmp -s -- "$start_order_saved/0" "${start_order_paths[0]}" || return
  ok "the row restores its incoming configuration"
  start_shell "$repo" "$sandbox/start-order-final-qs.log" || return
  expect_poll "the row restores its incoming Tailscale service enablement" "$start_order_tailscale_before" record_exists vgs.tailscale
  expect_poll "the row restores its incoming VPN service enablement" "$start_order_vpn_before" record_exists vgs.vpn
  expect "the row leaves the sandbox's own guarded shell" true ipc shell guarded
  [[ $failures == "$start_order_restore_failures" && ! -s $ipc_timeout_log ]] || return 1
  rm -rf -- "$start_order_saved"
}
smoke_row_abandon=(start_order_restore)
for fixture in acme.locker acme.contention; do
  rm -rf -- "$home/.config/vgshell/plugins/$fixture"
  mkdir -p -- "$home/.config/vgshell/plugins/$fixture"
  cp -R -- "$repo/scripts/smoke/fixtures/plugins/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
done

# restart_over TREE LOG [DISABLED_JSON BAR [NAME=VALUE...]]: the running shell stopped
# and TREE's runner started over the default set and the two fixtures,
# with the plugins DISABLED_JSON lists disabled and no compiled QML cache;
# start_shell's readings follow, BAR and environment passed on. Returns 1 when the stop
# or the start failed.
restart_over() { # TREE LOG [DISABLED_JSON BAR [NAME=VALUE...]]
  stop_shell || return 1
  default_set_prepare '["acme.locker", "acme.contention"]' "${3:-[]}"
  rm -rf -- "$home/.cache/quickshell/qmlcache"
  start_shell "$1" "$2" "${4:-bar}" "${@:5}"
}

# The probe's start order, judged. services_order: `bars-first` when every
# bar window, one per monitor, presented its first frame before the first
# service the core built; `services-first` when a service came earlier;
# otherwise what is missing. follow_order: `in-scan-turn` when the first
# follow was queued in the turn the first scan ended, before the event
# loop ran on, `late` otherwise, or what is missing. order_count KIND: the
# entries of that kind.
start_order() { ipc smoke startOrder; }
services_order() {
  start_order | py_reply '
import json, sys
order, bars = json.load(sys.stdin), int(sys.argv[1])
presented = next((i for i, e in enumerate(order) if e[0] == "frame" and e[1] >= bars), None)
service = next((i for i, e in enumerate(order) if e[0] == "service"), None)
if service is None: print("no-service")
elif presented is None or service < presented: print("services-first")
else: print("bars-first")' "$monitors"
}
follow_order() {
  start_order | py_reply '
import json, sys
order = json.load(sys.stdin)
turn_end = next((i for i, e in enumerate(order) if e[0] == "scan-turn-end"), None)
follow = next((i for i, e in enumerate(order) if e[0] == "follow"), None)
if follow is None: print("no-follow")
elif turn_end is None: print("no-scan")
else: print("in-scan-turn" if follow < turn_end else "late")'
}
order_count() { start_order | py_reply 'import json,sys; print(sum(1 for e in json.load(sys.stdin) if e[0] == sys.argv[1]))' "$1"; }
gate_release_state() {
  start_order | py_reply '
import json, sys
order = json.load(sys.stdin)
releases = [e[1] for e in order if e[0] == "release"]
if releases: print(releases[-1])
elif any(e[0] == "scan-turn-end" for e in order): print("unreleased")
else: print("pending")'
}
# The follows the probe noted for one rescan, started once the theme
# runner is idle. A scan's revision, its note and its follow come in one
# turn, so the count read once the scan has landed (scan_landed) is final.
rescan_follows() {
  local follows reply scan
  [[ $(theme_idle) == idle ]] || { echo theme-busy; return; }
  follows="$(order_count follow)" || return
  reply="$(ipc shell rescanPlugins)" || return
  [[ $reply =~ ^ok\ scan=([0-9]+)$ ]] || { echo "rescan-refused reply=$reply"; return; }
  scan="${BASH_REMATCH[1]}"
  for _ in $(seq 1 25); do
    if [[ $(scan_landed "$scan") == landed ]]; then echo $(( $(order_count follow) - follows )); return; fi
    sleep 0.2
  done
  echo scan-pending
}
release_reason() { gate_release_state; }

start_order_config_reload() { # BEFORE
  ipc smoke configWatchState | py_reply '
import json, sys
before = json.loads(sys.argv[1])
after = json.load(sys.stdin)
if after["changes"] != before["changes"]: print("changed")
elif after["busy"]: print("busy")
elif after["readStarts"] <= before["readStarts"]: print("no-read")
elif after["successfulLoads"] <= before["successfulLoads"]: print("no-load")
else: print("settled")' "$1"
}

if smoke_hold start-order first_bar restart_over "$repo" "$sandbox/start-order-qs.log"; then
  expect "default-set Jarvis starts without spending recovery allowance" ready jarvis_wait_ready
  echo "  first_bar_plugin_set=default"
  latency_pressure_check start-order first_bar "${first_bar_ms:-}" "$first_bar_cpu_some_pct" "$default_first_bar_budget_ms"
  expect_poll "the gate released the services on the first bar frame" first-frame release_reason
  expect "every bar presented its first frame before the core built a service" bars-first services_order
  # The service's build, if the gate's lending snapshot let one through,
  # is refused on the live hold.
  expected_errors+=('plugins: acme\.locker refused: capability=lock held-by=acme\.contention')
  expect_poll "the background holds the lock at start" '["acme.contention"]' lent holders.lock
  expect "the service naming the lock is not built" False record_exists acme.locker
  expect "the start's follow was queued in the turn its scan ended" in-scan-turn follow_order
  expect "a rescan queues one follow" 1 rescan_follows
  expect_poll "the user config watcher is idle before reload" true ipc smoke configSettled
  start_order_user_file="$home/.config/vgshell/shell.json"
  if start_order_watch_before="$(ipc smoke configWatchState)" && [[ $start_order_watch_before == \{* ]] \
    && start_order_bytes_before="$(sha256sum -- "$start_order_user_file")"; then
    expect "an unchanged config reload is accepted" ok ipc shell reloadConfig
    expect_poll "the user config read starts and completes without an effective change" settled start_order_config_reload "$start_order_watch_before"
    expect "the reload keeps the user config bytes" "$start_order_bytes_before" sha256sum -- "$start_order_user_file"
  else
    fail "the user config watcher or bytes could not be read before reload"
  fi
  check_unexpected_log "the default-set shell's log" "$instance_log"
fi

# The service host with no gate: services build in the scan's turn, before
# any bar frame.
if copy_tree ungated \
  && python3 -B "$repo/scripts/smoke/mutate.py" ungated "$sandbox" \
  && restart_over "$sandbox/tree-ungated" "$sandbox/start-order-ungated-qs.log"; then
  expect "control: with no gate a service is built before the first bar frame" services-first services_order
else
  fail "the ungated service control could not start its copy"
fi

# The backgrounds held until a service is built: acme.locker, first in id
# order, claims the lock before the background builds. The tree with no
# gate is no control here: its services build in the scan's turn, and the
# background host, whose binding the scan reaches first, still claims
# first.
if copy_tree backgrounds-late \
  && python3 -B "$repo/scripts/smoke/mutate.py" backgrounds-late "$sandbox" \
  && restart_over "$sandbox/tree-backgrounds-late" "$sandbox/start-order-backgrounds-late-qs.log"; then
  expect_poll "control: a background built after the services leaves the lock with the service" '["acme.locker"]' lent holders.lock
else
  fail "the late-background control could not start its copy"
fi

# The follow moved onto the gate's release.
if copy_tree follow-on-release \
  && python3 -B "$repo/scripts/smoke/mutate.py" follow-on-release "$sandbox" \
  && restart_over "$sandbox/tree-follow-on-release" "$sandbox/start-order-follow-on-release-qs.log"; then
  expect "control: a follow on the release is queued after its scan's turn" late follow_order
else
  fail "the follow-on-release control could not start its copy"
fi

# The follow run only while the services are held.
if copy_tree follow-held \
  && python3 -B "$repo/scripts/smoke/mutate.py" follow-held "$sandbox" \
  && restart_over "$sandbox/tree-follow-held" "$sandbox/start-order-follow-held-qs.log"; then
  expect "control: a follow held to the gate queues none for a rescan" 0 rescan_follows
else
  fail "the follow-held control could not start its copy"
fi

# The instance lock (D053): the runner holds it and waits on the shell,
# and no process the shell starts holds it. The probe's holdUntil plants a
# detached process that stands in for a long child of the shell, such as a
# download: it runs until a gate file the row makes, for
# stop_holder_bound_s at most, so a holder whose gate the row never makes
# still ends within the row, and no reading depends on how fast the shell
# exits. lock_state answers `free` or `held`, from a lock taken and
# dropped at once; holder_state whether the planted process for a gate
# still runs; pid_state whether a process runs, a zombie counting as
# ended.
stop_holder_bound_s=30
lock_state() {
  local status=0
  flock -n -E 75 "$rt_dir/vgshell.lock" true || status=$?
  case "$status" in
    0) echo free ;;
    75) echo held ;;
    *) echo "unreadable status=$status" ;;
  esac
}
holder_state() { if pgrep -f -- "$1" >/dev/null; then echo running; else echo ended; fi; } # GATE
pid_state() { # PID
  local stat
  if stat="$(ps -o stat= -p "$1")" && [[ $stat != Z* ]]; then echo running; else echo ended; fi
}
# plant NAME: a new gate under the sandbox, its path in gate, and the
# process that waits for it.
plant() { # NAME
  gate="$sandbox/lock-$1.gate"
  rm -f -- "$gate"
  expect "the probe plants a process that outlives the shell ($1)" ok ipc smoke holdUntil "$gate" "$stop_holder_bound_s"
  expect_poll "the planted process runs ($1)" running holder_state "$gate"
}
# How many lines of harness.sh's /proc scan of the lock's holders name PID.
holders_named() { lock_holders "$rt_dir/vgshell.lock" | grep -c -F -- "holder pid=$1 comm=" || :; } # PID
# Whether a process that waits for the gate plant made holds the lock.
planted_holds() {
  local holders
  holders="$(lock_holders "$rt_dir/vgshell.lock")" || return
  if grep -q -F -- "$gate" <<<"$holders"; then echo yes; else echo no; fi
}

# An unregistered stand-in owns no instance lock and cannot stand in for
# its runner. The stop refuses once and names the actual lock holder.
# The shell itself holds no descriptor on the instance lock.
stop_timeout_log="$sandbox/stop-timeout-control.log"
stop_timeout_control() {
  (
    failures=0 behaviour_failures=0 stop_lock_wait_s=1
    sleep 30 >/dev/null 2>&1 &
    shell_pid=$!
    stop_shell >"$stop_timeout_log" || :
    display_record_call stop-process "$shell_pid" "$$" "$stop_lock_wait_s" >/dev/null || exit 1
    wait "$shell_pid" 2>/dev/null || :
    echo "$failures"
  )
}
expect "control: a stop targeting an unregistered non-holder refuses once" 1 stop_timeout_control
expect "control: the timed-out stop names the runner as a lock holder" 1 grep -c -F -- "holder pid=$shell_pid comm=" "$stop_timeout_log"
expect "the shell holds no descriptor on the instance lock" 0 holders_named "$shell_qs_pid"

# `vgshell restart`, the real command, while a stand-in download runs: it
# stops the shell, the lock frees with the planted process still running,
# and the shell the nested Hyprland's dispatch relaunches answers as the
# guarded instance. That runner is no child of the harness, so its process
# group joins the teardown's, and stop_shell stops it by the lock.
# A relaunched runner has no harness launch registration. The private
# lock descriptor binds its stop owner. A stopped shell must still exit
# within the stop bound; only then may stop_shell reap a child runner.
# restart_live BIN [ENV_WORDS...]: restart, observe the guarded instance,
# stop its acquired generation and read back the freed lock.
restart_err="$sandbox/restart.err"
restart_live() {
  local restart_status=0 restart_out restarted=false pgid restart_stop
  restart_out="$("${shell_env[@]}" "${@:2}" "$1" restart 2>"$restart_err")" || restart_status=$?
  if [[ $restart_status == 0 && $restart_out =~ ^ok\ pid=([0-9]+)$ && ${BASH_REMATCH[1]} != "$shell_qs_pid" ]]; then
    ok "vgshell restart during a live child brings the shell back: $restart_out"
    restarted=true
    shell_qs_pid="${BASH_REMATCH[1]}"
    shell_pid="$(awk '$1 == "PPid:" { print $2 }' "/proc/$shell_qs_pid/status")" || shell_pid=""
    if [[ $shell_pid =~ ^[0-9]+$ ]] && pgid="$(ps -o pgid= -p "$shell_pid")"; then pgids+=("${pgid// /}"); else fail "the relaunched shell's runner is unreadable: [$shell_pid]"; fi
    expect "the relaunched shell answers as the guarded instance" true ipc shell guarded
  else
    fail "vgshell restart during a live child: exit=$restart_status out=[$restart_out] stderr=[$(head -n 1 -- "$restart_err")]"
  fi
  expect "the planted process still runs after the restart" running holder_state "$gate"
  [[ $restarted == true ]] || return 0
  kill -STOP "$shell_qs_pid"
  # The stopped shell cannot act on its TERM, so only the forced step ends
  # it: this row's policy expects exactly that outcome.
  shell_stop restart_stop
  expect "a stopped relaunched runner is stopped by the forced step" forced printf '%s\n' "$restart_stop"
  if [[ $restart_stop == forced ]]; then
    expect "stop_shell frees a stopped relaunched runner's lock within its bound" free lock_state
    expect "stop_shell records the acknowledged shell and compositor layer result" true py_reply 'import json,sys
events=[json.loads(line) for line in sys.stdin]; pid=sys.argv[1]
ends=[e["data"].get("layerStop",{}) for e in events if e["kind"] in ("local-owner-end","unobserved-adoption-end")]
print(str(any(s.get("instance",{}).get("pid")==pid and s["instance"].get("instanceLog") is None and s["instance"].get("instanceLogStatus")=="unavailable" and s["instance"].get("instanceLogReason") and s.get("stop","").startswith("owner-") and (type(s.get("stillListed")) is bool or s.get("stillListed")=="unreadable") for s in ends)).lower())' "$shell_qs_pid" <"$display_record_dir/events.jsonl"
  fi
}
# A restart whose engine probe prints no version fails once and leaves the
# shell running. The runner can prepend a managed engine path, so bind
# the probe in Bash before the runner resolves its command array.
refused_restart_log="$sandbox/refused-restart-control.log"
no_version_env="$sandbox/start-order-no-version.bash"
refused_restart_control() {
  local counted
  nested_input_check "$repo/bin/vgshell" "${shell_env[@]}" "BASH_ENV=$no_version_env" || return 1
  counted="$(
    failures=0 behaviour_failures=0
    restart_live "$repo/bin/vgshell" "BASH_ENV=$no_version_env" >"$refused_restart_log"
    echo "$failures"
  )" || return
  printf '%s %s\n' "$counted" "$(pid_state "$shell_qs_pid")"
}
if cat >"$no_version_env" <<'BASH'
unset BASH_ENV
qs() {
  if [[ $# == 1 && $1 == --version ]]; then return 0; fi
  command qs "$@"
}
BASH
then
  plant restart
  expect "control: a restart the engine check refuses fails once and leaves the shell running" "1 running" refused_restart_control
  expect "control: the refused restart's failure names the engine check" 1 grep -c -F -- "preflight=quickshell have=unknown" "$refused_restart_log"
else
  fail "the no-version engine control could not be prepared"
fi
restart_live "$repo/bin/vgshell"
: >"$gate"

# The controls start a copy of the tree whose runner execs qs with the
# lock's descriptor open, the runner before D053, so every process the
# shell starts holds the lock. start_inherited stops the running shell
# and starts the copy through start_shell, whose runner's pid is its
# shell's.
inherited_bin="$sandbox/tree-inherited/bin/vgshell"
start_inherited() { stop_shell && start_shell "$sandbox/tree-inherited" "$1"; } # LOG
restart_refusal() { printf '%s %s\n' "$restart_status" "$(head -n 1 -- "$restart_err")"; }
# The status of `vgshell run` from BIN, its output in LOG, or `running` when
# it did not end within 5 s; a run that started is stopped.
run_status() { # BIN LOG
  local pid status=0
  "${shell_env[@]}" "${shell_start_words[@]}" "$1" run >"$2" 2>&1 &
  pid=$!
  for _ in $(seq 1 50); do
    if [[ $(pid_state "$pid") == ended ]]; then wait "$pid" || status=$?; echo "$status"; return; fi
    sleep 0.1
  done
  kill -TERM "$pid" 2>/dev/null || :
  echo running
}
if copy_tree inherited && python3 -B "$repo/scripts/smoke/mutate.py" inherited "$sandbox"; then
  # The copy's restart during a live child stops the shell, then times out
  # on the lock the planted process keeps and starts none.
  if start_inherited "$sandbox/start-order-inherited-qs.log"; then
    plant inherited-restart
    restart_status=0
    "${shell_env[@]}" "$inherited_bin" restart >/dev/null 2>"$restart_err" || restart_status=$?
    expect "control: the inherited-lock copy's restart refuses on the lock a live child keeps" "1 vgshell: refused: stop=timeout pid=$shell_qs_pid" restart_refusal
    : >"$gate"
  fi
  # After a crash, the planted process keeps the lock the copy's runner
  # handed it, so `vgshell run` refuses while it runs.
  if start_inherited "$sandbox/start-order-inherited-crash-qs.log"; then
    plant inherited-crash
    kill -KILL "$shell_qs_pid"
    wait "$shell_pid" 2>/dev/null || :
    expect "control: after the inherited-lock copy's crash the planted process holds the lock" yes planted_holds
    expect "control: the inherited-lock copy's run after a crash refuses on the lock a live child keeps" 75 \
      run_status "$inherited_bin" "$sandbox/start-order-inherited-run.log"
    : >"$gate"
  fi
else
  fail "the inherited-lock control could not prepare its copy"
fi

# A crash with a live child: SIGKILL to the shell's qs, by pid. The same
# runner starts a new shell (D069) while the planted process still runs,
# the runner holds the lock and the planted process holds none.
crash_state() { printf '%s %s\n' "$(lock_state)" "$(holder_state "$gate")"; }
if restart_over "$repo" "$sandbox/start-order-crash-qs.log"; then
  plant crash
  crashed="$shell_qs_pid"
  crash_runner="$shell_pid"
  kill -KILL "$crashed"
  if adopt_shell "$crashed"; then
    ok "the runner started a new shell after the crash of pid $crashed"
    expect "the new shell is the same runner's child" "$crash_runner" awk '$1 == "PPid:" { print $2 }' "/proc/$shell_qs_pid/status"
    expect "after the crash the lock is held while the planted process runs" "held running" crash_state
    expect "the runner holds the lock" 1 holders_named "$crash_runner"
    expect "the planted process holds no descriptor on the lock" no planted_holds
    expect "the new shell answers as the guarded instance" true ipc shell guarded
  fi
  : >"$gate"
fi

# No bar: the default set with the bar disabled builds none, and the gate
# releases at once. Its control is a gate that waits for a bar however
# many were built: it never releases.
if restart_over "$repo" "$sandbox/start-order-no-bar-qs.log" '["vgs.bar"]' no-bar; then
  expect_poll "with the bar disabled the gate releases with no bar to wait for" no-bar release_reason
  expect_poll "with the bar disabled the services are built" True record_exists vgs.themes
fi
if copy_tree no-bar-held \
  && python3 -B "$repo/scripts/smoke/mutate.py" no-bar-held "$sandbox" \
  && restart_over "$sandbox/tree-no-bar-held" "$sandbox/start-order-no-bar-held-qs.log" '["vgs.bar"]' no-bar; then
  expect_log "control: the no-bar gate made its no-release decision" 1 'smoke: service-gate-no-bar-held'
  expect "control: a gate that waits when no bar is built never releases" unreleased release_reason
else
  fail "the no-bar control could not prepare or start its copy"
fi

# A bar that never presents, as on a monitor the compositor configures no
# surface for: a copy whose bar window is never shown. The gate releases
# at its deadline and its one warning names the bar host. Its control
# adds a gate that never starts the deadline: it never releases.
bar_hidden() { # NAME
  copy_tree "$1" && python3 -B "$repo/scripts/smoke/mutate.py" "$1" "$sandbox"
}
deadline_warnings() { log_lines 'WARN qml: plugins: services released reason=deadline waited_ms=[0-9]+ unpresented=bar:'; }
if bar_hidden bar-hidden && restart_over "$sandbox/tree-bar-hidden" "$sandbox/start-order-bar-hidden-qs.log" '[]' no-bar; then
  expect_poll "a bar that never presents holds the services until the deadline" deadline release_reason
  expect "the deadline's one warning names the bar host" 1 deadline_warnings
  expect_poll "past the deadline the services are built" True record_exists vgs.themes
else
  fail "the hidden-bar control could not start its copy"
fi
if bar_hidden no-deadline \
  && restart_over "$sandbox/tree-no-deadline" "$sandbox/start-order-no-deadline-qs.log" '[]' no-bar; then
  expect_log "control: the deadline timer fires in the no-release copy" 1 'smoke: service-gate-deadline-fired'
  expect "control: a gate with no deadline never releases past a bar that never presents" unreleased release_reason
else
  fail "the no-release control could not start its copy"
fi

# A process outside the runner's tree that holds one of the stopped
# shell's connection ends, as a fork of qs that never reaches exec does.
# The stand-in connects to the nested compositor's socket without
# close-on-exec before it execs qs, so qs and a sleeper that setsid
# detaches, and whose parent exits, share that end; the pid file names the
# sleeper before qs starts. stop_shell fails once, naming the sleeper as a
# survivor, and the sleeper has ended after it. A sleeper the stop misses
# ends on its own within twice stop_holder_bound_s. The stop runs inside
# expect's subshell, so this row's next stop reaps the stopped runner.
IFS= read -r -d '' survivor_program <<'PY' || :
import os, socket, sys
path, record, seconds, *shell = sys.argv[1:]
end = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
end.connect(path)
os.set_inheritable(end.fileno(), True)
child = os.fork()
if child == 0:
    os.setsid()
    sleeper = os.fork()
    if sleeper == 0:
        null = os.open(os.devnull, os.O_RDWR)
        for fd in (0, 1, 2):
            os.dup2(null, fd)
        os.execvp("sleep", ["sleep", seconds])
    with open(record, "w") as out:
        out.write(f"{sleeper}\n")
    os._exit(0)
os.waitpid(child, 0)
os.execvp(shell[0], shell)
PY
survivor_record="$sandbox/start-order-survivor.pid"
survivor_log="$sandbox/stop-survivor-control.log"
survivor_env="$sandbox/start-order-survivor.bash"
survivor_setpriv="$sandbox/start-order-survivor-setpriv"
prepare_survivor_launch() {
  # A Bash function cannot be the operand of exec. The trailing space in
  # the exec alias binds only the named executable without replacing exec.
  printf 'unset BASH_ENV\nshopt -s expand_aliases\nalias exec=%q\nalias setpriv=%q\n' \
    'exec ' "$(printf '%q' "$survivor_setpriv")" >"$survivor_env" || return 1
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf 'shell_dir=%q\nprogram=%q\nsocket=%q\nrecord=%q\nseconds=%q\n' \
      "$repo/shell" "$survivor_program" "$rt_dir/$nested_socket" "$survivor_record" \
      "$((2 * stop_holder_bound_s))"
    cat <<'BASH'
if [[ $# == 6 && $1 == --pdeathsig && $2 == TERM && $3 == -- && $4 == qs &&
      $5 == -p && $6 == "$shell_dir" ]]; then
  exec python3 -c "$program" "$socket" "$record" "$seconds" setpriv "$@"
fi
exec setpriv "$@"
BASH
  } >"$survivor_setpriv" && chmod 700 -- "$survivor_setpriv"
}
survivor_control() {
  (
    failures=0 behaviour_failures=0
    stop_shell >"$survivor_log" || :
    echo "$failures"
  )
}
rm -f -- "$survivor_record"
if prepare_survivor_launch \
  && restart_over "$repo" "$sandbox/start-order-survivor-qs.log" '[]' no-bar "BASH_ENV=$survivor_env"; then
  if IFS= read -r survivor_pid <"$survivor_record" && [[ $survivor_pid =~ ^[1-9][0-9]*$ ]]; then
    expect "control: the planted sleeper runs before the stop" running pid_state "$survivor_pid"
    # expect's subshell takes the stop's memory note with it.
    shell_memory_note
    expect "control: a stop whose shell shares a connection end with a detached process fails once" 1 survivor_control
    expect "control: the failed stop names the planted sleeper as a survivor" 1 grep -c -F -- " survivor pid=$survivor_pid " "$survivor_log"
    expect "control: the stop leaves the planted sleeper ended" ended pid_state "$survivor_pid"
  else
    fail "control: the survivor launch recorded no sleeper: [$(head -c 200 -- "$survivor_record" 2>&1)]"
  fi
else
  fail "the survivor launch could not be prepared or started"
fi

start_order_restore
smoke_row_abandon=()
