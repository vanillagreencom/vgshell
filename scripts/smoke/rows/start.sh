# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034,SC2016
# `vgshell start` launches the runner through nested Hyprland, not through
# the row's process tree, waits for the guarded shell, writes run.log and
# shows the first-start welcome. A second start sees the guarded shell and
# dispatches nothing. A private dispatch stand-in runs the runner in the
# foreground past the ceiling. A copy without the running-shell check
# does not answer `ok running` on the second start.
# The version contract reads the startup log and IPC answer. Its control
# changes only the IPC value in the existing skip-running copy.
# loads: shell/shell.qml -- a startup file the row observes
# loads: scripts/qml_controls.py scripts/qml_source.py scripts/shell_source.py -- loads past the mutation process the row runs
set -euo pipefail

# Ceiling on latency_start_ms, the wall time from `vgshell start` to its
# `ok pid=<pid>` reply, read once per start with no polling of its own;
# start itself polls the lock file and the shell every 100 ms, so the
# reading carries at most 100 ms of polling. Twice the highest of six
# readings, two per run of `scripts/qml-smoke.sh --rows start` on host
# cachy on 2026-10-06 at load average 16 to 17: 273 to 353 ms.
# Readings above the harness's shared CPU pressure limit are unmeasured.
start_budget_ms=706

start_log="$home/.local/state/vgshell/run.log"
welcome_seen="$home/.local/state/vgshell/welcome-seen"
start_env=("${sandbox_env[@]}" "${shell_start_words[@]}" WAYLAND_DISPLAY="$nested_socket"
  DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/system-bus")
parent_of() { awk '$1 == "PPid:" { print $2 }' "/proc/$1/status"; } # PID
start_reply=""
start_status=0
start_err="$sandbox/start.err"

vgshell_start_no_signature() { # TREE
  start_reply="" start_status=1
  nested_input_check "$1/bin/vgshell" "${start_env[@]}" || return 1
  set +e
  start_reply="$("${start_env[@]}" "$1/bin/vgshell" start 2>"$start_err")"
  start_status=$?
  set -e
  printf '%s\n' "$start_reply"
}
start_ok() { # TREE
  local out
  out="$(vgshell_start_no_signature "$1")"
  [[ $start_status == 0 && $out =~ ^ok\ pid=[0-9]+$ ]] && echo ok || echo "exit=$start_status out=$out err=$(cat "$start_err" 2>/dev/null || :)"
}
start_return_check() { # LABEL STATUS REPLY MS CPU_SOME_PCT
  if [[ $2 == 0 && $3 =~ ^ok\ pid=[0-9]+$ ]]; then
    ok "$1"
    latency_pressure_check start start "$4" "$5" "$start_budget_ms"
  else
    fail "$1: exit=$2 reply=$3 err=$(cat "$start_err" 2>/dev/null || :)"
  fi
}
start_and_check() { # LABEL TREE
  local label="$1" tree="$2" started elapsed cpu_before pressure
  cpu_before="$(cpu_some_us)"
  started="$(now_ms)"
  vgshell_start_no_signature "$tree" >/dev/null
  elapsed=$(( $(now_ms) - started ))
  pressure="$(cpu_some_pct "$cpu_before" "$(cpu_some_us)" "$elapsed")"
  start_return_check "$label" "$start_status" "$start_reply" "$elapsed" "$pressure"
}
running_start() { # TREE
  local out
  out="$(vgshell_start_no_signature "$1")"
  [[ $start_status == 0 ]] && printf '%s\n' "$out" || printf 'exit=%s out=%s err=%s\n' "$start_status" "$out" "$(cat "$start_err" 2>/dev/null || :)"
}
runner_count() {
  python3 - "$compositor_pid" "$repo/bin/vgshell" <<'PY'
import os, sys
parent, exe = sys.argv[1:]
count = 0
for pid in filter(str.isdigit, os.listdir("/proc")):
    try:
        stat = open(f"/proc/{pid}/stat").read()
        ppid = stat[stat.rindex(")") + 2:].split()[1]
        cmd = open(f"/proc/{pid}/cmdline", "rb").read().split(b"\0")
    except OSError:
        continue
    words = [part.decode(errors="ignore") for part in cmd if part]
    if ppid == parent and exe in words and "run" in words:
        count += 1
print(count)
PY
}
welcome_record() { ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["notices"]["welcome"], sort_keys=True))'; }
welcome_state() { welcome_record | py_reply 'import json,sys; print(json.load(sys.stdin)["state"])'; }
consent_title() { ipc shell lent | py_reply 'import json,sys; c=json.load(sys.stdin)["notices"]["consent"]; print(None if c is None else c["title"])'; }
file_exists() { [[ -f $1 ]] && echo true || echo false; }
start_version_log() { awk 'index($0, "shell: version=") { print substr($0, index($0, "shell: version=") + length("shell: version=")) }' "$instance_log"; }
start_version_contract() { # TREE
  local version log="$sandbox/start-version-${1##*/}-assertion.log"
  version="$("${shell_env[@]}" "$1/bin/vgshell" --version)" || return
  version="${version#vgshell }"
  (failures=0 behaviour_failures=0
   expect "the IPC version is the tree loaded at start" "$version" ipc shell version >"$log"
   expect "the startup log names that version once" "$version" start_version_log >>"$log"
   echo "$failures")
}

welcome_found=absent
[[ -e $welcome_seen ]] && welcome_found=present
notice_found="$(consent_title)"
start_slow_control() {
  (failures=0 behaviour_failures=0
   start_return_check control 0 'ok pid=1' "$((start_budget_ms + 1))" 0.0 >"$sandbox/start-slow-control.log"
   echo "$failures")
}
expect "control: a slow start at low pressure fails its return ceiling" 1 start_slow_control
start_restore() {
  rm -f -- "${welcome_seen:?}"
  [[ $welcome_found == absent ]] || : >"$welcome_seen"
  stop_shell || return 1
  start_shell "$repo" "$sandbox/start-qs.log" || return 1
  expect_poll "the restored shell shows the notice the row found" "$notice_found" consent_title
}
stop_shell || :
rm -f -- "${welcome_seen:?}" "$start_log"
start_and_check "start returns after the guarded shell answers" "$repo"
if [[ $start_reply =~ ^ok\ pid=([0-9]+)$ ]]; then
  shell_qs_pid="${BASH_REMATCH[1]}"
  shell_pid="$(parent_of "$shell_qs_pid")"
  shell_tree="$repo"
  shell_log="$start_log"
  shell_answers "$repo" "$start_log" || :
  expect "the runner is the shell's parent" "$shell_pid" parent_of "$shell_qs_pid"
  expect "the runner is Hyprland's child" "$compositor_pid" parent_of "$shell_pid"
fi
expect "start writes the run log" true file_exists "$start_log"
expect "the shell's startup log and IPC name its loaded version" 0 start_version_contract "$repo"
expect_poll "start shows the welcome state as unseen" unseen welcome_state
expect_poll "start shows the welcome consent title" "Welcome to VGS" consent_title
expect "one runner belongs to Hyprland after start" 1 runner_count
second="$(running_start "$repo")"
if [[ $second == "ok running pid=$shell_qs_pid" ]]; then ok "a second start returns the running shell"; else fail "a second start answered $second"; fi
expect "the second start dispatches no second runner" 1 runner_count

start_foreground_env="$sandbox/start-foreground.bash"
start_foreground_ready="$(mktemp -- "$sandbox/start-foreground.ready.XXXXXX")" || return
if {
  printf 'fixture_runner=%q\nfixture_signature=%q\nfixture_ready=%q\n' \
    "$repo/bin/vgshell" "$signature" "$start_foreground_ready"
  declare -f parent_of
  cat <<'BASH'
unset BASH_ENV
hyprctl() {
  if [[ $# == 2 && $1 == dispatch && ${HYPRLAND_INSTANCE_SIGNATURE:-} == "$fixture_signature" &&
        ( $2 == 'hl.dsp.exec_cmd('* || $2 == 'exec '* ) ]]; then
    # This dispatch subshell becomes the runner. Its observer shares the
    # timeout and accepts only the runner's own lock-listed qs child.
    local runner="$BASHPID" pid reply
    (
      observer="$BASHPID"
      while [[ $(parent_of "$observer") == "$runner" ]]; do
        if pid="$("$fixture_runner" pid)" &&
            [[ $(parent_of "$pid") == "$runner" ]] &&
            reply="$(qs ipc --pid "$pid" call shell guarded)" &&
            vgs_ipc_last_line_into "$reply" &&
            [[ $vgs_ipc_last_line == true && $("$fixture_runner" pid) == "$pid" &&
               $(parent_of "$pid") == "$runner" ]]; then
          printf '%s\n' "$pid" >"$fixture_ready"
          break
        fi
        sleep 0.02
      done
    ) >/dev/null 2>&1 &
    exec "$fixture_runner" run
  else
    command hyprctl "$@"
  fi
}
BASH
} >"$start_foreground_env"; then
  stop_shell || :
  start_foreground_words=("${start_env[@]}" "BASH_ENV=$start_foreground_env")
  nested_input_check "$repo/bin/vgshell" "${start_foreground_words[@]}" || return 1
  control_status=0
  control_out="$(timeout "$(( (start_budget_ms + 999) / 1000 ))" \
    "${start_foreground_words[@]}" "$repo/bin/vgshell" start 2>&1)" || control_status=$?
  if [[ $control_status == 124 && -s $start_foreground_ready ]] &&
      read -r control_pid <"$start_foreground_ready" && [[ $control_pid =~ ^[0-9]+$ ]]; then
    ok "control: the foreground runner's guarded shell answered before its start exceeded the return ceiling"
  else
    fail "control: foreground start needs a guarded reply before its timeout: exit=$control_status out=$control_out"
  fi
  if start_restore; then
    expect "control: the restored stock shell answers after the foreground timeout" ok ipc shell ping
  fi
else
  fail "the foreground dispatch stand-in could not be prepared"
fi

if copy_tree skip-running \
  && python3 -B "$repo/scripts/smoke/mutate.py" skip-running "$sandbox"; then
  stop_shell || :
  start_and_check "control setup starts the skip-running copy" "$sandbox/tree-skip-running"
  if [[ $start_reply =~ ^ok\ pid=([0-9]+)$ ]]; then
    shell_qs_pid="${BASH_REMATCH[1]}"
    shell_pid="$(parent_of "$shell_qs_pid")"
    shell_tree="$sandbox/tree-skip-running"
    shell_log="$home/.local/state/vgshell/run.log"
    shell_answers "$sandbox/tree-skip-running" "$shell_log" || :
    expect "control: a changed IPC version fails the startup contract" 1 start_version_contract "$sandbox/tree-skip-running"
  fi
  skipped="$(running_start "$sandbox/tree-skip-running")"
  if [[ $skipped != ok\ running* ]]; then ok "control: skipping the running check does not answer ok running"; else fail "control: skipping the running check answered $skipped"; fi
else
  fail "the skip-running control could not prepare its copy"
fi

# A missing shell stops a row before any dependent check runs.
stop_shell || :
mkdir -p -- "$sandbox/start-row-control"
printf '%s\n' ': >"$sandbox/start-row-entered"' >"$sandbox/start-row-control/start-missing.sh"
start_missing_control() {
  local status=0
  (failures=0 behaviour_failures=0
   trap 'printf "%s\n" "$failures" >"$sandbox/start-missing.failures"' EXIT
   smoke_row start-missing "$sandbox/start-row-control" >"$sandbox/start-missing-control.log") || status=$?
  if [[ $status == 1 ]]; then cat -- "$sandbox/start-missing.failures"; else printf 'status=%s\n' "$status"; fi
}
expect "control: an unreadable incoming shell terminates once before the row" 1 start_missing_control
expect "control: no dependent check runs without the shell" false file_exists "$sandbox/start-row-entered"
start_restore || :
