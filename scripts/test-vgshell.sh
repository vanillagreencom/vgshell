#!/usr/bin/env bash
# Controls for bin/vgshell against a stub qs on PATH. Each row pins a reply,
# an exit status or a keyed refusal the header promises. `run` execs the
# stub, which records the identity and environment it was handed.
set -euo pipefail

# One row removes a directory's permission bits, which bind only a non-root
# uid; a run that could not measure it is not a pass.
if [[ $(id -u) == 0 ]]; then
  echo "test-vgshell: status=not-measured reason=euid-0"
  exit 77
fi
# shellcheck source=scripts/vgshell-rows.sh
source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"

started_pids=()
: >"$tmp/dispatched-runners"
base_env+=(STUB_RUNNER_LEDGER="$tmp/dispatched-runners")
cleanup_started_pids() {
  local pid
  for pid in "${started_pids[@]}"; do
    if [[ $'\n'$(jobs -pr)$'\n' == *$'\n'"$pid"$'\n'* ]]; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
    wait "$pid" 2>/dev/null || true
  done
  started_pids=()
  # Dispatched runners are outside Bash's jobs. Signal the supervisor
  # that owns the fixture writes and wait for its exit through a pidfd.
  "${base_env[@]}" python3 - "$tmp/dispatched-runners" <<'PY'
import os
from pathlib import Path
import selectors
import signal
import sys
import time

with selectors.DefaultSelector() as runners:
    for launch in Path(sys.argv[1]).read_text().splitlines():
        pid, start = map(int, launch.split())
        try:
            fd = os.pidfd_open(pid)
        except ProcessLookupError:
            continue
        try:
            stat = Path(f"/proc/{pid}/stat").read_text()
            if int(stat.rsplit(") ", 1)[1].split()[19]) == start:
                signal.pidfd_send_signal(fd, signal.SIGTERM)
                runners.register(fd, selectors.EVENT_READ, pid)
        except (FileNotFoundError, ProcessLookupError):
            pass
        finally:
            if fd not in runners.get_map():
                os.close(fd)

    deadline = time.monotonic() + 5
    while runners.get_map():
        exited = runners.select(max(0, deadline - time.monotonic()))
        if not exited:
            active = ", ".join(str(key.data) for key in runners.get_map().values())
            sys.exit(f"test-vgshell: runner-cleanup=timeout pids={active}")
        for key, _ in exited:
            runners.unregister(key.fd)
            os.close(key.fd)
PY
}
trap 'cleanup_started_pids || exit 1; rows_cleanup' EXIT
# A name no host's system bus lists: the bus rows below find it only on
# the suite's own.
bus_canary=org.vgs.test.SuiteBus
system_bus "$bus_canary"

# The stub answers `qs ipc ... call <target> <fn> ...` from STUB_REPLY and
# STUB_STATUS, prints STUB_NOISE on stdout before the reply (as qs does with
# its log) and STUB_STDERR on stderr after it. `qs --version` prints
# STUB_QS_STDERR on stderr, then STUB_QS_VERSION, and exits
# STUB_QS_VERSION_EXIT. Invoked as the shell (no
# `ipc` argument) it records its pid, VGSHELL_RUNNER_PID, the file-watcher
# environment, the first line of the lock file as it reads it while it
# runs and its arguments in STUB_RECORD. STUB_SHELL_HOLD keeps that
# process, the shell the runner waits on, alive for restart rows.
# STUB_LOCK_EMPTY empties the lock file while that shell still lives, so the
# file names the shell only while it is alive: too briefly to be read, or
# read alive.
cat >"$tmp/qs" <<'EOF2'
#!/usr/bin/env bash
if [[ ${1:-} == --version ]]; then
  [[ -n ${STUB_QS_STDERR:-} ]] && printf '%s\n' "$STUB_QS_STDERR" >&2
  printf '%s\n' "${STUB_QS_VERSION-Quickshell 0.3.1 (revision stub, distributed by VGS 5 (package: vgshell-quickshell))}"
  exit "${STUB_QS_VERSION_EXIT:-0}"
fi
if [[ ${1:-} != ipc && ${1:-} != log ]]; then
  lock_line=""
  [[ -r ${XDG_RUNTIME_DIR:?}/vgshell.lock ]] && IFS= read -r lock_line <"$XDG_RUNTIME_DIR/vgshell.lock"
  printf 'pid=%s runner=%s disable=%s no_popup=%s reconnect=%s startedAt=%s lock=%s args=%s\n' "$$" "${VGSHELL_RUNNER_PID:-unset}" "${QS_DISABLE_FILE_WATCHER:-unset}" "${QS_NO_RELOAD_POPUP:-unset}" "${QS_PIPEWIRE_IMMEDIATE_RECONNECT:-unset}" "${VGSHELL_STARTED_AT:-unset}" "${lock_line:-empty}" "$*" >"${STUB_RECORD:?}"
  [[ -n ${STUB_LOCK_EMPTY:-} ]] && : >"$XDG_RUNTIME_DIR/vgshell.lock"
  [[ -n ${STUB_SHELL_HOLD:-} ]] && exec sleep "$STUB_SHELL_HOLD"
  exit 0
fi
printf '%s\n' "$*" >"${STUB_ARGS:-/dev/null}"
[[ -n ${STUB_NOISE:-} ]] && printf '%s\n' "$STUB_NOISE"
reply="${STUB_REPLY:-ok}"
if [[ ${5:-} == shell && ${6:-} == locked && -n ${STUB_LOCK_DURING_ENGINE_CHECK:-} && -f $STUB_LOCK_DURING_ENGINE_CHECK ]]; then
  reply=true
fi
if [[ ${4:-} == call && ${5:-} == shell && ( ${6:-} == guarded || ${6:-} == startupShortcutsReady ) ]]; then
  reply="${STUB_GUARDED:-true}"
  if [[ -n ${STUB_GUARDED_FALSE_CALLS:-} ]]; then
    count=0
    [[ -r ${STUB_GUARDED_COUNT:?} ]] && IFS= read -r count <"$STUB_GUARDED_COUNT"
    count=$((count + 1))
    printf '%s\n' "$count" >"$STUB_GUARDED_COUNT"
    if (( count <= STUB_GUARDED_FALSE_CALLS )); then
      reply=false
    else
      reply=true
    fi
  fi
fi
case "${STUB_REPLY_FORM:-text}" in
  ansi-ipc-error) printf '\033[31m ERROR\033[97m quickshell.ipc\033[0m: Error occurred while waiting for response.\n' ;;
  empty) ;;
  function-not-found) printf 'Function not found.\n' ;;
  text) printf '%s\n' "$reply" ;;
  *) printf 'unexpected STUB_REPLY_FORM=%s\n' "$STUB_REPLY_FORM" >&2; exit 99 ;;
esac
[[ -n ${STUB_STDERR:-} ]] && printf '%s\n' "$STUB_STDERR" >&2
exit "${STUB_STATUS:-0}"
EOF2
chmod +x "$tmp/qs"

cat >"$tmp/hyprctl" <<'EOF2'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"${STUB_HYPR_CALLS:-/dev/null}"
if [[ -n ${STUB_REQUIRE_SIGNATURE:-} && ${1:-} != instances && ${HYPRLAND_INSTANCE_SIGNATURE:-} != sig-start ]]; then exit 78; fi
if [[ ${1:-} == -j && ${2:-} == version ]]; then
  printf '{\n    "branch": "stub",\n    "version": "%s",\n    "dirty": false\n}\n' "${STUB_HYPR_VERSION:-0.57.0}"
  exit "${STUB_HYPR_VERSION_EXIT:-0}"
fi
if [[ ${1:-} == -j && ${2:-} == status ]]; then
  status='{"configProvider":"lua"}'
  printf '%s\n' "${STUB_HYPR_STATUS:-$status}"
  exit "${STUB_HYPR_STATUS_EXIT:-0}"
fi
if [[ ${1:-} == instances && ${2:-} == -j ]]; then
  instances='[{"instance":"sig-start"}]'
  printf '%s\n' "${STUB_HYPR_INSTANCES:-$instances}"
  exit "${STUB_HYPR_INSTANCES_EXIT:-0}"
fi
if [[ ${1:-} == dispatch ]]; then
  printf '%s\n' "${2:-}" >>"${STUB_HYPR_DISPATCH:?}"
  reply="${STUB_HYPR_REPLY:-ok}"
  if [[ $reply == ok ]]; then
    # Register the supervisor before acknowledging dispatch, even when
    # the calling CLI subsequently fails or never sees a guarded shell.
    launch="$(setsid "$BASH" -c '
      read -r stat </proc/self/stat || exit 1
      read -r -a fields <<<"${stat##*) }"
      printf "%s %s\n" "$BASHPID" "${fields[19]}"
      exec "$1" run >/dev/null 2>&1
    ' runner "${STUB_HYPR_LAUNCH:?}" </dev/null 2>/dev/null &)"
    [[ -n $launch ]] || exit 1
    printf '%s\n' "$launch" >>"${STUB_RUNNER_LEDGER:?}" || exit 1
  fi
  printf '%s\n' "$reply"
  exit 0
fi
printf 'unexpected hyprctl args: %s\n' "$*" >&2
exit 1
EOF2
chmod +x "$tmp/hyprctl"

mkdir -p -- "$tmp/arch-engine/bin" "$tmp/no-package-manager"
cat >"$tmp/pacman" <<'SH'
#!/bin/sh
[ "$*" = "-Qql -- vgshell-quickshell" ] || exit 98
case "${STUB_ENGINE_QT:-absent}" in
  absent) printf "error: package 'vgshell-quickshell' was not found\n" >&2; exit 1 ;;
  unread) printf 'error: could not open the package database\n' >&2; exit 1 ;;
  match|mismatch)
    [ -z "${STUB_LOCK_DURING_ENGINE_CHECK:-}" ] || : >"$STUB_LOCK_DURING_ENGINE_CHECK"
    printf '%s\n' "$STUB_ENGINE_EXECUTABLE" ;;
  *) exit 99 ;;
esac
SH
cat >"$tmp/arch-engine/bin/quickshell" <<'SH'
#!/bin/sh
[ "$*" = --private-check-compat ] || exit 98
case "$STUB_ENGINE_QT" in
  match) exit 0 ;;
  mismatch)
    printf '\033[31mCOMPATIBILITY WARNING: Quickshell was built against Qt 6.12.0 but the system has updated to Qt 6.12.1 without rebuilding the package. This is likely to cause crashes, so you must rebuild the quickshell package.\n\033[0m'
    exit 1 ;;
  *) exit 99 ;;
esac
SH
chmod +x "$tmp/pacman" "$tmp/arch-engine/bin/quickshell"

# Every row runs with this environment and nothing else. The runtime dir
# holds the lock file; `live` names a lock file recording this process,
# which is alive, so the CLI addresses it.
rt_live="$tmp/rt-live"; mkdir -p "$rt_live"; printf '%s\n' "$$" >"$rt_live/vgshell.lock"

# rows: name | runtime dir | env | args | want stdout (last line) | want exit | want stderr (first line)
# A refusal row pins its keyed first line; a success row pins an empty stderr.
run_row() { # NAME RT ENVSTR ARGS WANT_OUT WANT_EXIT WANT_ERR
  local name="$1" rt="$2" envstr="$3" args="$4" want_out="$5" want_exit="$6" want_err="$7" out status err=""
  set +e
  # shellcheck disable=SC2086
  out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt" $envstr "$repo/bin/vgshell" $args 2>"$tmp/err")"
  status=$?
  set -e
  [[ -s $tmp/err ]] && IFS= read -r err <"$tmp/err"
  local last="${out##*$'\n'}"
  if [[ $status == "$want_exit" && $last == "$want_out" && $err == "$want_err" ]]; then ok "$name"; else fail "$name: exit=$status want=$want_exit last=[$last] want=[$want_out] stderr=[$err] want=[$want_err]"; fi
}

run_has_file_watcher_env() { # RECORD
  local record="$1" disable no_popup
  disable="${record#*disable=}"
  disable="${disable%% *}"
  no_popup="${record#*no_popup=}"
  no_popup="${no_popup%% *}"
  [[ $disable == 1 && $no_popup == 1 ]]
}

# run_lock_state RECORD RT: `running=` what the lock file named while the
# shell ran, `shell` for the recorded pid, and `exited=` whether the file
# names anything once the runner ended.
run_lock_state() { # RECORD RT
  local pid lock_line
  pid="${1#pid=}"; pid="${pid%% *}"
  lock_line="${1#*lock=}"; lock_line="${lock_line%% *}"
  printf 'running=%s exited=%s\n' "$([[ -n $pid && $lock_line == "$pid" ]] && echo shell || echo "other:$lock_line")" \
    "$([[ -s $2/vgshell.lock ]] && echo pid || echo empty)"
}

# record_reconnect RECORD: the QS_PIPEWIRE_IMMEDIATE_RECONNECT the shell
# was started with, `unset` for none.
record_reconnect() { # RECORD
  local reconnect="${1#*reconnect=}"
  printf '%s\n' "${reconnect%% *}"
}

record_runner() { # RECORD
  local record="$1" runner
  runner="${record#*runner=}"
  printf '%s\n' "${runner%% *}"
}

lock_live_pid() { # RUNTIME_DIR
  local pid
  [[ -r $1/vgshell.lock ]] || return 1
  IFS= read -r pid <"$1/vgshell.lock" || return 1
  [[ $pid =~ ^[0-9]+$ && -d /proc/$pid ]] || return 1
  printf '%s\n' "$pid"
}

wait_lock_pid() { # RUNTIME_DIR [OLD_PID]
  local rt="$1" old="${2:-}" pid
  for _ in $(seq 1 100); do
    if pid="$(lock_live_pid "$rt")" && [[ -z $old || $pid != "$old" ]]; then
      printf '%s\n' "$pid"
      return 0
    fi
    sleep 0.1
  done
  return 1
}

# Starts a runner in the background and sets fake_runner, its pid, and
# fake_pid, the shell's: the pid the lock file records, which must be the
# runner's child.
start_fake_shell() { # NAME RUNTIME_DIR RECORD
  local name="$1" rt="$2" record="$3" pid lock_pid parent=""
  mkdir -p -- "$rt"
  "${base_env[@]}" XDG_RUNTIME_DIR="$rt" STUB_RECORD="$record" STUB_SHELL_HOLD=60 "$repo/bin/vgshell" run &
  pid=$!
  fake_runner="$pid"
  fake_pid=""
  started_pids+=("$pid")
  if lock_pid="$(wait_lock_pid "$rt")" && parent="$(awk '$1 == "PPid:" { print $2 }' "/proc/$lock_pid/status")" && [[ $parent == "$pid" ]]; then
    fake_pid="$lock_pid"
    ok "$name"
  else
    fail "$name: runner=$pid lock=${lock_pid:-unreadable} parent=${parent:-unreadable}"
  fi
}

run_restart_capture() { # RUNTIME_DIR RECORD DISPATCH REPLY [ENV...]
  local rt="$1" record="$2" dispatch="$3" reply="$4" bin="${RESTART_BIN:-$repo/bin/vgshell}"
  local args=("${RESTART_VERB:-restart}")
  [[ ${RESTART_VERB:-restart} != reset ]] || args+=(--yes)
  shift 4
  set +e
  restart_out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt" STUB_RECORD="$record" STUB_SHELL_HOLD=60 STUB_HYPR_DISPATCH="$dispatch" STUB_HYPR_LAUNCH="$repo/bin/vgshell" STUB_REPLY="$reply" "$@" "$bin" "${args[@]}" 2>"$tmp/err")"
  restart_status=$?
  set -e
  restart_err=""
  [[ -s $tmp/err ]] && IFS= read -r restart_err <"$tmp/err"
  return 0
}

dead_pid="$(( $(cat /proc/sys/kernel/pid_max) + 1 ))"
ipc_error_line="$(printf '\033[31m ERROR\033[97m quickshell.ipc\033[0m: Error occurred while waiting for response.')" || { echo "test-vgshell: ipc-error-line=build-failed" >&2; exit 1; }

echo "=== public IPC streams ==="
# Script consumers parse the whole stdout stream. The stand-in also puts
# warnings on stdout, as Qt can, and preserves its own stderr and status.
if python3 - "$repo" "$tmp" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

repo, scratch = map(Path, sys.argv[1:])
world = scratch
# Reuse the suite's qs stand-in and live parent recorded in rt-live.
env = {"PATH": f"{world}:/usr/bin:/bin", "HOME": str(world / "home"),
       "XDG_RUNTIME_DIR": str(world / "rt-live"), "VGS_TEST_RUN": "1"}
for name in ("CONFIG", "DATA", "STATE", "CACHE"):
    env[f"XDG_{name}_HOME"] = str(world / name.lower())
cases = [
    (["call", "shell", "locked"], "false", 0, 0),
    (["call", "shell", "count"], "42", 0, 0),
    (["call", "shell", "data"], '{"value":"a b"}', 0, 0),
    (["call", "shell", "ping"], "ok", 3, 3),
    (["call", "shell", "missing"], "Function not found.", 0, 69),
    (["show", "shell"], "shell\n  ping()", 0, 0),
    ([], "shell\nother", 0, 0),
    (["show", "missing"], "detail\nfailed", 3, 3),
    ([], "Target required to send message.", 0, 69),
]

def check(cli, locale, noise, case):
    args, reply, status, want_status = case
    result = subprocess.run(["/usr/bin/bash", str(cli), "ipc", *args],
                            env={**env, "LC_ALL": locale, "STUB_NOISE": noise.rstrip("\n"),
                                 "STUB_REPLY": reply, "STUB_STATUS": str(status),
                                 "STUB_STDERR": "native warning"},
                            capture_output=True, text=True, timeout=10)
    call = bool(args and args[0] == "call")
    want_out = (reply + "\n" if reply else "") if call else noise + reply + "\n"
    want_err = "native warning\n" + (noise if call else "")
    assert result.returncode == want_status, (args, result.returncode, want_status)
    assert result.stdout == want_out, (args, result.stdout, want_out)
    if want_status == 69:
        assert result.stderr.startswith(want_err + "vgshell: refused:"), result.stderr
    else:
        assert result.stderr == want_err, (args, result.stderr, want_err)
    if call and reply in ("false", "42", '{"value":"a b"}'):
        assert json.loads(result.stdout) == json.loads(reply)

cli = repo / "bin/vgshell"
for locale in ("C", "C.UTF-8"):
    for noise in ("", "Qt warning one\nQt warning two\n"):
        for case in cases:
            check(cli, locale, noise, case)

copy = world / "copy/bin"
copy.mkdir(parents=True)
(copy / "lib").symlink_to(repo / "bin/lib", target_is_directory=True)
source = cli.read_text()
needle = '    if [[ ${1:-} == call ]]; then\n'
assert source.count(needle) == 1
mutated = source.replace(needle, '    if false; then\n')
assert mutated != source
(copy / "vgshell").write_text(mutated)
try:
    check(copy / "vgshell", "C", "Qt warning\n", cases[0])
except AssertionError:
    print("  ok    control: unfiltered public stdout fails the stream assertion")
else:
    raise AssertionError("public IPC stream control passed")
print("  ok    public calls parse in both locales; other IPC modes preserve streams and status")
PY
then
  ok "public IPC stream contract"
else
  fail "public IPC stream contract"
fi

run_row "enable prints ok" "$rt_live" "STUB_REPLY=ok" "plugin enable vgs.clock" "ok" 0 ""
run_row "raw ipc prints ok" "$rt_live" "STUB_REPLY=ok" "ipc call shell ping" "ok" 0 ""
run_row "reply is the last stdout line, log noise ahead of it is ignored" "$rt_live" "STUB_REPLY=ok STUB_NOISE=INFO:something" "plugin enable vgs.clock" "ok" 0 ""
run_row "stderr after the reply does not become the reply" "$rt_live" "STUB_REPLY=ok STUB_STDERR=WARN:late" "plugin enable vgs.clock" "ok" 0 "WARN:late"
run_row "raw ipc client failure exits 69" "$rt_live" "STUB_REPLY_FORM=ansi-ipc-error" "ipc call shell ping" "$ipc_error_line" 69 "vgshell: refused: ipc=shell.ping reason=client-error"
run_row "enable client failure exits 69" "$rt_live" "STUB_REPLY_FORM=ansi-ipc-error" "plugin enable vgs.clock" "" 69 "vgshell: refused: ipc=shell.setPluginEnabled reason=client-error"
run_row "enable empty IPC reply exits 69" "$rt_live" "STUB_REPLY_FORM=empty" "plugin enable vgs.clock" "" 69 "vgshell: refused: ipc=shell.setPluginEnabled reason=empty-reply"
run_row "raw ipc passes a failed qs status on when the reply is no failure" "$rt_live" "STUB_STATUS=3 STUB_REPLY=ok" "ipc call shell ping" "ok" 3 ""
run_row "raw ipc function-not-found exits 69" "$rt_live" "STUB_REPLY_FORM=function-not-found" "ipc call shell missing" "Function not found." 69 "vgshell: refused: ipc=shell.missing reason=function-not-found"
run_row "an unexpected reply is a refusal" "$rt_live" "STUB_REPLY=ok_hidden" "plugin disable vgs.bar" "" 1 "vgshell: refused: ok_hidden"
run_row "a guard refusal from the shell is a refusal with exit 1" "$rt_live" "STUB_REPLY=refused:_guard=unowned" "plugin enable vgs.clock" "" 1 "vgshell: refused: refused:_guard=unowned"
run_row "unknown id is a refusal with exit 1" "$rt_live" "STUB_REPLY=unknown:_x" "plugin enable x" "" 1 "vgshell: refused: unknown:_x"
run_row "an ipc failure exits 69 on enable" "$rt_live" "STUB_STATUS=1 STUB_REPLY=none" "plugin enable vgs.clock" "" 69 "vgshell: refused: shell=not-running pid=$$"
run_row "an ipc failure exits 69 on list" "$rt_live" "STUB_STATUS=1 STUB_REPLY=none" "plugin list" "" 69 "vgshell: refused: shell=not-running pid=$$"
run_row "no lock file exits 69 without calling qs" "$rt_empty" "STUB_REPLY=ok" "plugin enable vgs.clock" "" 69 "vgshell: refused: shell=not-running lock=$rt_empty/vgshell.lock"
run_row "no lock file exits 69 on ipc" "$rt_empty" "STUB_REPLY=ok" "ipc call shell ping" "" 69 "vgshell: refused: shell=not-running lock=$rt_empty/vgshell.lock"
run_row "pid prints the pid the lock file records" "$rt_live" "" "pid" "$$" 0 ""
run_row "pid with no lock file exits 69" "$rt_empty" "" "pid" "" 69 "vgshell: refused: shell=not-running lock=$rt_empty/vgshell.lock"
run_row "missing id is exit 2" "$rt_live" "" "plugin enable" "" 2 "vgshell: refused: id=missing"
run_row "unknown subcommand is exit 2" "$rt_live" "" "plugin frobnicate" "" 2 "vgshell: refused: plugin-subcommand=frobnicate"
run_row "unknown command is exit 2" "$rt_live" "" "frobnicate" "" 2 "vgshell: refused: command=frobnicate"
run_row "run refuses an argument" "$rt_live" "STUB_RECORD=$tmp/never" "run --daemonize" "" 2 "vgshell: refused: argument=--daemonize"
run_row "start refuses an argument" "$rt_live" "STUB_RECORD=$tmp/never" "start --foreground" "" 2 "vgshell: refused: argument=--foreground"
if [[ ! -e $tmp/never ]]; then ok "a refused run or start never started the shell"; else fail "a refused run or start started the shell"; fi

# The recorded pid must be a dead process for the not-running refusal, and
# a pid nothing can own is the one past the kernel's maximum.
rt_dead="$tmp/rt-dead"; mkdir -p "$rt_dead"; printf '%s\n' "$dead_pid" >"$rt_dead/vgshell.lock"
run_row "a lock file naming a dead pid exits 69" "$rt_dead" "STUB_REPLY=ok" "plugin list" "" 69 "vgshell: refused: shell=not-running pid=$dead_pid"
run_row "pid with a lock file naming a dead pid exits 69" "$rt_dead" "" "pid" "" 69 "vgshell: refused: shell=not-running pid=$dead_pid"
rt_junk="$tmp/rt-junk"; mkdir -p "$rt_junk"; printf 'x\n' >"$rt_junk/vgshell.lock"
run_row "a lock file holding no pid exits 69" "$rt_junk" "STUB_REPLY=ok" "plugin list" "" 69 "vgshell: refused: shell=not-running lock=$rt_junk/vgshell.lock"

# Every call addresses the recorded pid, never whichever instance qs picks.
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_live" STUB_ARGS="$tmp/args" STUB_REPLY=ok "$repo/bin/vgshell" plugin enable vgs.clock >/dev/null
if [[ "$(cat "$tmp/args")" == "ipc --pid $$ call shell setPluginEnabled vgs.clock true" ]]; then ok "a manager call names the shell's pid from the lock file"; else fail "manager call args: $(cat "$tmp/args")"; fi
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_live" STUB_ARGS="$tmp/args" STUB_REPLY=ok "$repo/bin/vgshell" ipc call shell ping >/dev/null
if [[ "$(cat "$tmp/args")" == "ipc --pid $$ call shell ping" ]]; then ok "a raw ipc call names the shell's pid from the lock file"; else fail "ipc args: $(cat "$tmp/args")"; fi

ipc_mutant="$tmp/ipc-mutant"; mkdir -p "$ipc_mutant/bin"
python3 - "$repo/bin/vgshell" "$ipc_mutant/bin/vgshell" <<'PY'
import pathlib
import sys

source = pathlib.Path(sys.argv[1]).read_text()
needle = 'reason="$(vgs_ipc_reply_failure "$line")" || status=$?'
replacement = needle + '; status=1'
count = source.count(needle)
if count != 1:
    raise SystemExit(f"ipc-judge-control: expected one match, found {count}")
changed = source.replace(needle, replacement)
if changed == source:
    raise SystemExit("ipc-judge-control: mutation changed nothing")
pathlib.Path(sys.argv[2]).write_text(changed)
PY
chmod +x "$ipc_mutant/bin/vgshell"; ln -s -- "$repo/bin/lib" "$ipc_mutant/bin/lib"
vgshell_copy_loads "$ipc_mutant/bin/vgshell" || fail "the IPC judge mutant does not load"
set +e
out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt_live" STUB_REPLY_FORM=ansi-ipc-error "$ipc_mutant/bin/vgshell" ipc call shell ping 2>"$tmp/err")"
status=$?
set -e
err=""; [[ -s $tmp/err ]] && IFS= read -r err <"$tmp/err"
# The mutant must load and pass the failure line on as a reply, exit 0, so
# a copy that cannot run never reads as a caught mutant.
if [[ $status == 0 && ${out##*$'\n'} == "$ipc_error_line" && -z $err ]]; then
  ok "the IPC judge mutant fails the raw ipc row"
else
  fail "the IPC judge mutant: exit=$status last=[${out##*$'\n'}] stderr=[$err]"
fi

# The hidden reply carries a space, which env cannot pass; call directly.
set +e
out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt_live" STUB_REPLY='ok hidden=vgs.clock,vgs.workspaces' "$repo/bin/vgshell" plugin disable vgs.bar 2>/dev/null)"
status=$?
set -e
if [[ $status == 0 && $out == $'ok hidden=vgs.clock,vgs.workspaces\nThese widgets stay enabled. Turn on a bar in the Plugins window to show them again.' ]]; then ok "disable prints the hidden widgets and the note"; else fail "hidden reply: exit=$status out=[$out]"; fi

# The instance lock. With no holder, run takes the lock and starts the
# shell as its child, which records its own pid and carries it as its
# identity; with a holder it exits 75 before any shell starts.
rt_run="$tmp/rt-run"; mkdir -p "$rt_run/vgshell-sources-1"; : >"$rt_run/vgshell-sources-1/x"
run_state="$tmp/home/.local/state/vgshell"
if [[ ! -e $run_state ]]; then ok "no state directory stands before run"; else fail "a row before run created $run_state"; fi
set +e
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_run" STUB_RECORD="$tmp/record" "$repo/bin/vgshell" run 2>"$tmp/err"
status=$?
set -e
if [[ $status == 0 && -f $tmp/record ]]; then
  record="$(cat "$tmp/record")"
  pid="${record#pid=}"; pid="${pid%% *}"
  runner="${record#*runner=}"; runner="${runner%% *}"
  args="${record#*args=}"
  if [[ $pid == "$runner" ]]; then ok "run hands the shell its own pid as the runner identity"; else fail "run identity: $record"; fi
  if run_has_file_watcher_env "$record"; then ok "run disables Quickshell's file watcher and reload popup"; else fail "run watcher env: $record"; fi
  if [[ $(record_reconnect "$record") == 1 ]]; then ok "run lets Quickshell connect to PipeWire once its socket appears"; else fail "run PipeWire reconnect env: $record"; fi
  if [[ $(run_lock_state "$record" "$rt_run") == "running=shell exited=empty" ]]; then ok "the lock file names the shell while it runs and nothing once the runner ended"; else fail "run lock file: $(run_lock_state "$record" "$rt_run")"; fi
  if [[ $args == "-p $repo/shell" ]]; then ok "run passes qs the shell path and nothing else"; else fail "run args: $args"; fi
  if [[ ! -e $rt_run/vgshell-sources-1 ]]; then ok "run removes the source snapshot roots dead shells left"; else fail "run left $rt_run/vgshell-sources-1"; fi
  if [[ -d $run_state ]]; then ok "run creates the state directory the shell watches"; else fail "run left no $run_state"; fi
  if [[ -d $rt_run/vgshell/tui ]]; then ok "run creates the TUI record directory the shell lists"; else fail "run left no $rt_run/vgshell/tui"; fi
else
  fail "unlocked run: exit=$status record=$([[ -f $tmp/record ]] && echo present || echo absent) stderr=$(head -n 1 "$tmp/err")"
fi

# The lock file's rules, each with a control on a copy of bin/vgshell whose
# run the row must not pass: the child writes its own pid, not the
# runner's, and the runner empties the file once the shell exited.
lock_mutant_state() { # NAME NEEDLE REPLACEMENT
  local dir="$tmp/lock-mutant-$1" record=""
  mkdir -p "$dir/bin" "$dir/shell" "$dir/rt"
  ln -s -- "$repo/bin/lib" "$dir/bin/lib"
  cp -- "$repo/VERSION" "$dir/VERSION"
  python3 - "$repo/bin/vgshell" "$dir/bin/vgshell" "$2" "$3" <<'PY' || { echo "edit-failed"; return; }
import sys
source, target, old, new = sys.argv[1:]
text = open(source).read()
if text.count(old) != 1:
    raise SystemExit(f"lock-file-control: expected one match, found {text.count(old)}")
open(target, "w").write(text.replace(old, new))
PY
  chmod +x "$dir/bin/vgshell"
  "${base_env[@]}" XDG_RUNTIME_DIR="$dir/rt" STUB_RECORD="$dir/record" "$dir/bin/vgshell" run 2>/dev/null || :
  [[ -f $dir/record ]] && record="$(cat "$dir/record")"
  run_lock_state "$record" "$dir/rt"
}
for control in "runner-pid|printf '%s\\n' \"\$BASHPID\" >&9|printf '%s\\n' \"\$\$\" >&9" \
  "file-kept|    truncate -s 0 -- \"\$lock\" 9>&-|    :"; do
  IFS='|' read -r name needle replacement <<<"$control"
  got="$(lock_mutant_state "$name" "$needle" "$replacement")"
  if [[ $got != "running=shell exited=empty" ]]; then ok "control $name: the lock file row fails ($got)"; else fail "control $name: the lock file row still holds"; fi
done

watcher_mutant="$tmp/watcher-mutant"; mkdir -p "$watcher_mutant/bin" "$watcher_mutant/shell"
cp -- "$repo/bin/vgshell" "$watcher_mutant/bin/vgshell"; chmod +x "$watcher_mutant/bin/vgshell"
ln -s -- "$repo/bin/lib" "$watcher_mutant/bin/lib"
cp -- "$repo/VERSION" "$watcher_mutant/VERSION"
python3 - "$watcher_mutant/bin/vgshell" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
old = 'VGSHELL_RUNNER_PID=$BASHPID QS_DISABLE_FILE_WATCHER=1 QS_NO_RELOAD_POPUP=1 exec setpriv'
new = 'VGSHELL_RUNNER_PID=$BASHPID exec setpriv'
count = text.count(old)
if count != 1:
    raise SystemExit(f"watcher-env-control: expected one match, found {count}")
changed = text.replace(old, new)
if changed == text:
    raise SystemExit("watcher-env-control: mutation changed nothing")
path.write_text(changed)
PY
rt_mutant="$tmp/rt-mutant"; mkdir -p "$rt_mutant"
set +e
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_mutant" STUB_RECORD="$tmp/record-mutant" "$watcher_mutant/bin/vgshell" run 2>"$tmp/err"
status=$?
set -e
mutant_record=""
[[ -f $tmp/record-mutant ]] && mutant_record="$(cat "$tmp/record-mutant")"
if [[ $status == 0 && -n $mutant_record ]] && ! run_has_file_watcher_env "$mutant_record"; then
  ok "a vgshell run without the watcher environment fails the assertion"
else
  fail "watcher env mutant: exit=$status record=${mutant_record:-absent}"
fi

# Control: a runner copy without the PipeWire reconnect export starts the
# shell without it.
reconnect_mutant="$tmp/reconnect-mutant"; mkdir -p "$reconnect_mutant/bin" "$reconnect_mutant/shell"
cp -- "$repo/bin/vgshell" "$reconnect_mutant/bin/vgshell"; chmod +x "$reconnect_mutant/bin/vgshell"
ln -s -- "$repo/bin/lib" "$reconnect_mutant/bin/lib"
cp -- "$repo/VERSION" "$reconnect_mutant/VERSION"
python3 - "$reconnect_mutant/bin/vgshell" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text()
old = '  export QS_PIPEWIRE_IMMEDIATE_RECONNECT=1\n'
count = text.count(old)
if count != 1:
    raise SystemExit(f"reconnect-env-control: expected one match, found {count}")
path.write_text(text.replace(old, ''))
PY
rt_reconnect="$tmp/rt-reconnect"; mkdir -p "$rt_reconnect"
set +e
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_reconnect" STUB_RECORD="$tmp/record-reconnect" "$reconnect_mutant/bin/vgshell" run 2>"$tmp/err"
status=$?
set -e
reconnect_record=""
[[ -f $tmp/record-reconnect ]] && reconnect_record="$(cat "$tmp/record-reconnect")"
if [[ $status == 0 && -n $reconnect_record && $(record_reconnect "$reconnect_record") == unset ]]; then
  ok "control: a runner without the reconnect export fails the assertion"
else
  fail "reconnect env mutant: exit=$status record=${reconnect_record:-absent}"
fi

rt_held="$tmp/rt-held"; mkdir -p "$rt_held/vgshell-sources-2"; : >"$rt_held/vgshell-sources-2/x"; printf '%s\n' "$$" >"$rt_held/vgshell.lock"
exec 8>>"$rt_held/vgshell.lock"
flock 8
set +e
"${base_env[@]}" XDG_RUNTIME_DIR="$rt_held" STUB_RECORD="$tmp/record-held" "$repo/bin/vgshell" run 2>"$tmp/err"
status=$?
set -e
exec 8>&-
if [[ $status == 75 && ! -e $tmp/record-held ]]; then ok "a held lock makes run exit 75 without starting the shell"; else fail "held lock: exit=$status record=$([[ -e $tmp/record-held ]] && echo present || echo absent) stderr=$(head -n 1 "$tmp/err")"; fi
if [[ "$(head -n 1 "$tmp/err")" == "vgshell: refused: lock=$rt_held/vgshell.lock" ]]; then ok "the lock refusal names the lock file"; else fail "lock refusal line: $(head -n 1 "$tmp/err")"; fi
if [[ "$(cat "$rt_held/vgshell.lock")" == "$$" ]]; then ok "a refused run leaves the holder's pid in the lock file"; else fail "lock file after refusal: $(cat "$rt_held/vgshell.lock")"; fi
if [[ -e $rt_held/vgshell-sources-2/x ]]; then ok "a refused run leaves the holder's source snapshot root alone"; else fail "a refused run removed $rt_held/vgshell-sources-2"; fi

# The preflight. A stub node answers --version with STUB_NODE_VERSION, the
# floor unless a row sets it, and hands every other call to the real node.
# A `no-<tool>` PATH holds only what a refused run reaches, bash, readlink,
# dirname, mktemp, rm and the probed tools, less <tool>.
mkdir -p "$tmp/pre-node"
printf '#!/usr/bin/env bash\nif [[ ${1:-} == --version ]]; then printf "%%s\\n" "${STUB_NODE_VERSION:-v18.0.0}"; exit 0; fi\nexec %q "$@"\n' "$node_bin" >"$tmp/pre-node/node"
chmod +x "$tmp/pre-node/node"
for missing in qs hyprctl node python3 git; do
  mkdir -p "$tmp/pre-no-$missing"
  for tool in bash readlink dirname mktemp rm qs hyprctl node python3 git; do
    [[ $tool == "$missing" ]] && continue
    case "$tool" in
      qs|hyprctl) tool_bin="$tmp/$tool" ;;
      node) tool_bin="$tmp/pre-node/node" ;;
      *) tool_bin="$(command -v "$tool")" || { echo "test-vgshell: status=not-measured missing=$tool"; exit 77; } ;;
    esac
    ln -s -- "$tool_bin" "$tmp/pre-no-$missing/$tool"
  done
done
pre_path() { # KIND: full, or no-<tool>
  if [[ $1 == full ]]; then printf '%s\n' "$tmp/pre-node:$base_path"; else printf '%s\n' "$tmp/pre-$1"; fi
}

# One `vgshell run` from BIN in a fresh runtime, configuration, state and
# scratch directory, the runtime one holding a snapshot root, with
# ASSIGNMENT (one VAR=value, or empty) added to the environment.
pre_case=0
pre_run() { # BIN KIND ASSIGNMENT
  local dir
  local -a extra=()
  pre_case=$((pre_case + 1))
  dir="$tmp/pre-case-$pre_case"
  pre_rt="$dir/rt"; pre_cfg="$dir/cfg"; pre_state="$dir/state"; pre_record="$dir/record"; pre_tmp="$dir/tmp"
  mkdir -p -- "$pre_rt/vgshell-sources-1" "$pre_tmp"; : >"$pre_rt/vgshell-sources-1/x"
  [[ -n $3 ]] && extra=("$3")
  set +e
  "${base_env[@]}" PATH="$(pre_path "$2")" TMPDIR="$pre_tmp" XDG_RUNTIME_DIR="$pre_rt" XDG_CONFIG_HOME="$pre_cfg" XDG_STATE_HOME="$pre_state" STUB_RECORD="$pre_record" "${extra[@]}" "$1" run 2>"$tmp/err" </dev/null
  pre_status=$?
  set -e
  pre_err=""
  [[ -s $tmp/err ]] && IFS= read -r pre_err <"$tmp/err"
  return 0
}
# True when the last pre_run exited WANT_EXIT with WANT_ERR first on stderr,
# left its scratch directory empty, and left what that outcome promises: a
# start ran the shell; a refusal started nothing, took no lock file,
# created no directory and left the snapshot root.
pre_held() { # WANT_EXIT WANT_ERR
  local left
  [[ $pre_status == "$1" && $pre_err == "$2" ]] || return 1
  left="$(find "$pre_tmp" -mindepth 1 -print -quit)" || return 1
  [[ -z $left ]] || return 1
  if [[ $1 == 0 ]]; then
    [[ -f $pre_record ]]
  else
    [[ ! -e $pre_record && ! -e $pre_rt/vgshell.lock && -e $pre_rt/vgshell-sources-1/x && ! -e $pre_cfg && ! -e $pre_state ]]
  fi
}

# The package owner carries the VGS release across distro epochs and rebuilds.
check "engine package release encodings" "${base_env[@]}" "$node_bin" - "$repo/bin/lib/engine.js" <<'JS'
const assert = require("node:assert/strict"), fs = require("node:fs"), vm = require("node:vm"), engine = require(process.argv[2]);
for (const [manager, text, want] of [
    ["pacman", `2:0.3.2.r7.g2b4501a-${engine.RELEASE}.1`, true],
    ["pacman", `9:0.3.2.r7.g2b4501a-${engine.RELEASE - 1}.9`, false],
    ["pacman", `0.3.2.r7.g2b4501a-${engine.RELEASE + 1}`, true],
    // pkgrel 5 is the VGS 4 build.
    ["pacman", "0.3.2.r7.g2b4501a-5", false],
    ["dnf", `1:0.3.2-${engine.RELEASE}.2b4501a.fc44`, true],
    ["dnf", `8:0.3.2-${engine.RELEASE - 1}.2b4501a.fc44`, false],
    ["dnf", `0.3.2-${engine.RELEASE + 1}.2b4501a.el10`, true],
    ["apt", `1:0.3.2+git2b4501a+vgs${engine.RELEASE}-1+b1`, true],
    ["apt", `2:0.3.2+git2b4501a+vgs${engine.RELEASE - 1}-99`, false],
    ["apt", `0.3.2+git2b4501a+vgs${engine.RELEASE + 1}-1`, true],
]) assert.equal(engine.packageCurrent(manager, text), want, manager + " " + text);
// An upstream adoption changes complete floors without changing RELEASE.
const source = fs.readFileSync(process.argv[2], "utf8"), candidate = { exports: {} };
const replacements = [
    [/pacman: `[^`]+`/g, `pacman: "0.3.3.r9.gabcdef0-${engine.RELEASE}.2"`],
    [/dnf: `[^`]+`/g, `dnf: "0.3.3-${engine.RELEASE}.abcdef0.fc44"`],
    [/const DEBIAN_VERSION = "[^"]+"/g, `const DEBIAN_VERSION = "0.3.3+gitabcdef0+vgs${engine.RELEASE}-2"`],
];
let changed = source;
for (const [pattern, replacement] of replacements) { assert.equal([...changed.matchAll(pattern)].length, 1); changed = changed.replace(pattern, replacement); }
vm.runInNewContext(changed, { module: candidate, require, process });
for (const [manager, text, want] of [
    ["pacman", engine.PACKAGE_FLOORS.pacman, false], ["dnf", engine.PACKAGE_FLOORS.dnf, false], ["apt", engine.DEBIAN_VERSION, false],
    ["pacman", `0.3.3.r8.gabcdef0-${engine.RELEASE}.2`, false],
    ["pacman", `0.3.3.r9.gabcdef0-${engine.RELEASE}.1`, false],
    ["pacman", `0.3.3.r9.gabcdef0-${engine.RELEASE}.3`, true],
    ["pacman", `1:0.3.2.r7.g2b4501a-${engine.RELEASE}`, true],
    ["dnf", `0.3.3-${engine.RELEASE}.abcdef0.fc43`, false],
    ["dnf", `0.3.3-${engine.RELEASE}.abcdef0.fc45`, true],
    ["apt", `0.3.3+gitabcdef0+vgs${engine.RELEASE}-1`, false],
    ["apt", `0.3.3+gitabcdef0+vgs${engine.RELEASE}-3`, true],
    ["apt", `0.3.4+gitabcdef0+vgs${engine.RELEASE}-1`, true],
]) assert.equal(candidate.exports.packageCurrent(manager, text), want, manager + " " + text);
for (const [manager, text] of [["pacman", "0.3.2"], ["dnf", "0.3.2-3"], ["apt", "0.3.2+vgs3-1"], ["apt", "0.3.2+gitBAD+vgs3-1"]]) assert.throws(() => engine.packageCurrent(manager, text));
JS

# rows: name | PATH kind | assignment | want exit | want stderr (first line)
while IFS='|' read -r name kind assignment want_exit want_err; do
  [[ -n $name ]] || continue
  pre_run "$repo/bin/vgshell" "$kind" "$assignment"
  if pre_held "$want_exit" "$want_err"; then ok "$name"; else fail "$name: exit=$pre_status want=$want_exit stderr=[$pre_err] want=[$want_err] record=$([[ -e $pre_record ]] && echo present || echo absent) lock=$([[ -e $pre_rt/vgshell.lock ]] && echo present || echo absent)"; fi
done <<'ROWS'
run starts the shell with every tool at or above its floor|full||0|
Quickshell 0.3.0 is below the floor|full|STUB_QS_VERSION=Quickshell 0.3.0 (revision x)|78|vgshell: refused: preflight=quickshell have=0.3.0 need=0.3.1
stock Quickshell at the upstream floor is refused|full|STUB_QS_VERSION=Quickshell 0.3.1|78|vgshell: refused: preflight=vgshell-quickshell have=stock need=5
newer stock Quickshell is refused|full|STUB_QS_VERSION=Quickshell 0.10.0|78|vgshell: refused: preflight=vgshell-quickshell have=stock need=5
Quickshell 0.10.0 meets 0.3.1: components compare as numbers|full|STUB_QS_VERSION=Quickshell 0.10.0 (revision x, distributed by VGS 5 (package: vgshell-quickshell))|0|
an old VGS distributor is below the engine release floor|full|STUB_QS_VERSION=Quickshell 0.3.2 (revision x, distributed by VGS (package: vgshell-quickshell))|78|vgshell: refused: preflight=vgshell-quickshell have=unknown need=5
a numbered old VGS distributor is below the engine release floor|full|STUB_QS_VERSION=Quickshell 0.3.2 (revision x, distributed by VGS 4 (package: vgshell-quickshell))|78|vgshell: refused: preflight=vgshell-quickshell have=4 need=5
the current VGS distributor meets the engine release floor|full|STUB_QS_VERSION=Quickshell 0.3.2 (revision x, distributed by VGS 5 (package: vgshell-quickshell))|0|
a future VGS distributor meets the engine release floor|full|STUB_QS_VERSION=Quickshell 0.3.2 (revision x, distributed by VGS 6 (package: vgshell-quickshell))|0|
a warning qs prints on stderr ahead of its version is not read|full|STUB_QS_STDERR=qt.qpa: warning|0|
a Quickshell version line with no number is unknown|full|STUB_QS_VERSION=Quickshell git|78|vgshell: refused: preflight=quickshell have=unknown need=0.3.1
a failed qs --version is unknown|full|STUB_QS_VERSION_EXIT=1|78|vgshell: refused: preflight=quickshell have=unknown need=0.3.1
no qs on PATH is none|no-qs||78|vgshell: refused: preflight=quickshell have=none need=0.3.1
Hyprland 0.56.2 is below the floor|full|STUB_HYPR_VERSION=0.56.2|78|vgshell: refused: preflight=hyprland have=0.56.2 need=0.57.0
Hyprland 0.57 meets 0.57.0: a missing component is 0|full|STUB_HYPR_VERSION=0.57|0|
a Hyprland that does not answer is unknown|full|STUB_HYPR_VERSION_EXIT=4|78|vgshell: refused: preflight=hyprland have=unknown need=0.57.0
no hyprctl on PATH is none|no-hyprctl||78|vgshell: refused: preflight=hyprland have=none need=0.57.0
node 17.9.1 is below the floor|full|STUB_NODE_VERSION=v17.9.1|78|vgshell: refused: preflight=node have=17.9.1 need=18
no node on PATH is none|no-node||78|vgshell: refused: preflight=node have=none need=18
no python3 on PATH is none|no-python3||78|vgshell: refused: preflight=python3 have=none need=present
no git on PATH is none|no-git||78|vgshell: refused: preflight=git have=none need=present
with Quickshell below its floor and no node, the refusal names the earlier row|no-node|STUB_QS_VERSION=Quickshell 0.3.0|78|vgshell: refused: preflight=quickshell have=0.3.0 need=0.3.1
with Hyprland below its floor and no git, the refusal names the earlier row|no-git|STUB_HYPR_VERSION=0.56.2|78|vgshell: refused: preflight=hyprland have=0.56.2 need=0.57.0
ROWS

# A scratch root mktemp cannot write in refuses before any probe starts.
pre_no_tmp="$tmp/pre-no-tmpdir"
pre_run "$repo/bin/vgshell" full "TMPDIR=$pre_no_tmp"
if pre_held 1 "vgshell: refused: scratch=$pre_no_tmp"; then ok "a scratch root mktemp cannot write in refuses the run"; else fail "absent scratch root: exit=$pre_status stderr=[$pre_err]"; fi

# Must-fail controls, one per rule of the preflight, each on a copy of
# bin/vgshell with each NEEDLE replaced once by its REPLACEMENT: the row the
# rule decides must no longer hold on the copy. pre_copy prints the copy.
# It runs in a command substitution, so each copy takes a fresh directory
# from mktemp rather than a counter the subshell would lose.
pre_copy() { # NEEDLE REPLACEMENT [NEEDLE REPLACEMENT...]
  local copy
  copy="$(mktemp -d "$tmp/pre-mutant.XXXXXX")" || return 1
  mkdir -p -- "$copy/bin" "$copy/shell"
  cp -- "$repo/bin/vgshell" "$copy/bin/vgshell"
  ln -s -- "$repo/bin/lib" "$copy/bin/lib"
  cp -- "$repo/VERSION" "$copy/VERSION"
  python3 - "$copy/bin/vgshell" "$@" <<'PY' || return 1
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = original = path.read_text()
pairs = sys.argv[2:]
for needle, replacement in zip(pairs[::2], pairs[1::2]):
    if text.count(needle) != 1:
        raise SystemExit(f"preflight-control: expected one match of {needle!r}, found {text.count(needle)}")
    text = text.replace(needle, replacement)
if text == original:
    raise SystemExit("preflight-control: mutation changed nothing")
path.write_text(text)
PY
  printf '%s\n' "$copy/bin/vgshell"
}
pre_control() { # NAME KIND ASSIGNMENT WANT_EXIT WANT_ERR NEEDLE REPLACEMENT [NEEDLE REPLACEMENT...]
  local name="$1" kind="$2" assignment="$3" want_exit="$4" want_err="$5" copy
  shift 5
  if ! copy="$(pre_copy "$@")"; then fail "the $name control could not edit its copy"; return 0; fi
  if ! vgshell_copy_loads "$copy"; then fail "the $name control's copy does not load"; return 0; fi
  pre_run "$copy" "$kind" "$assignment"
  if pre_held "$want_exit" "$want_err"; then fail "the $name control still holds: exit=$pre_status stderr=[$pre_err]"; else ok "the $name control fails its row"; fi
}

# The flake selects qs in the Nix store; managed NixOS curl roots link to
# that same executable. Remap only the fixed store/host marker in a disposable
# runner, so no test fixture or host override enters the shipped launcher.
nix_store="$tmp/nix-store"
nix_marker="$tmp/NIXOS"
mkdir -p "$nix_store/engine/bin" "$tmp/nix-link" "$tmp/nix-managers"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"$STUB_QS_CALLS"\nexit 99\n' >"$nix_store/engine/bin/qs"
chmod +x "$nix_store/engine/bin/qs"
ln -s -- "$nix_store/engine/bin/qs" "$tmp/nix-link/qs"
for manager in pacman dnf; do
  printf '#!/bin/sh\nexit 0\n' >"$tmp/nix-managers/$manager"
  chmod +x "$tmp/nix-managers/$manager"
done
printf -v nix_guard_line '  [[ $executable == %q/* && ! -e %q ]] || return 0' "$nix_store" "$nix_marker"
nix_copy="$(pre_copy '  [[ $executable == /nix/store/* && ! -e /etc/NIXOS ]] || return 0' "$nix_guard_line")"
ln -s -- "$repo/bin/vgshell-pkg" "${nix_copy%/*}/vgshell-pkg"
nix_host_rows() { # BIN [restart-reset]: refuse before engine or session discovery
  local bin="$1" mode os verb route status engine_path rt got first case_no=0
  local -a args
  while IFS='|' read -r mode os verb route; do
    if [[ $verb == restart || $verb == reset ]]; then
      [[ ${2:-launch} == restart-reset ]] || continue
    else
      [[ ${2:-launch} != restart-reset ]] || continue
    fi
    case_no=$((case_no + 1))
    rt="$tmp/nix-rt-${2:-launch}-$case_no"
    mkdir -p "$rt"
    args=("$verb")
    if [[ $verb == reset ]]; then
      args+=(--yes)
      printf '%s\n' "$$" >"$rt/vgshell.lock"
    fi
    printf 'ID=%s\n' "$os" >"$tmp/nix-os-release"
    if [[ $mode == direct ]]; then engine_path="$nix_store/engine/bin"; else engine_path="$tmp/nix-link"; fi
    rm -f -- "$tmp/nix-calls" "$tmp/nix-hypr-calls"
    status=0
    # bwrap applies filesystem options in the order given (bwrap(1),
    # bubblewrap 0.13.1), so each later bind overrides the read-only root.
    # --dev-bind gives /dev back its devices, since reset's shell_pid writes
    # /dev/null before the Nix refusal. --bind keeps the scratch root
    # writable: the stubs record into it without checking the write, so
    # under a read-only root a discovery or engine call would leave no
    # record and the calls and lock assertions could not see it.
    got="$("${base_env[@]}" PATH="$engine_path:$tmp/nix-managers:$base_path" XDG_RUNTIME_DIR="$rt" STUB_QS_CALLS="$tmp/nix-calls" STUB_HYPR_CALLS="$tmp/nix-hypr-calls" \
      bwrap --ro-bind / / --dev-bind /dev /dev --bind "$tmp" "$tmp" --ro-bind "$tmp/nix-os-release" /etc/os-release "$bin" "${args[@]}" 2>&1)" || status=$?
    first="${got%%$'\n'*}"
    # A failed case names what it read, so a red row shows which verb and
    # which reading broke.
    nix_row_failed() { printf 'nix-row: verb=%s status=%s first=%q calls=%s hypr-calls=%s lock=%q\n' "$verb" "$status" "$first" \
      "$([[ -e $tmp/nix-calls ]] && echo yes || echo no)" "$([[ -e $tmp/nix-hypr-calls ]] && echo yes || echo no)" "$(cat "$rt/vgshell.lock" 2>/dev/null || echo absent)" >&2; return 1; }
    [[ $status == 78 && $first == "vgshell: refused: install=nix host=unsupported route=$route" && ! -e $tmp/nix-calls && ! -e $tmp/nix-hypr-calls ]] || nix_row_failed || return 1
    if [[ $verb == reset ]]; then
      [[ $(cat "$rt/vgshell.lock") == "$$" ]] || nix_row_failed || return 1
    else
      [[ ! -e $rt/vgshell.lock ]] || nix_row_failed || return 1
    fi
  done <<'NIX_ROWS'
direct|arch|run|aur
direct|fedora|start|fedora
direct|debian|restart|curl
direct|debian|reset|curl
link|arch|run|aur
NIX_ROWS
}
check "Nix launches refuse unsupported hosts before any engine call" nix_host_rows "$nix_copy"
check "Nix restart and reset refuse unsupported hosts before session discovery" nix_host_rows "$nix_copy" restart-reset
# Restore the pre-fix entry order in the disposable runner: preflight
# still refuses Nix, but session discovery runs first for these two verbs.
nix_entry_mutant="$(pre_copy '  [[ $executable == /nix/store/* && ! -e /etc/NIXOS ]] || return 0' "$nix_guard_line" \
  $'select_hyprland_instance() {\n  nix_host_check\n' $'select_hyprland_instance() {\n')"
ln -s -- "$repo/bin/vgshell-pkg" "${nix_entry_mutant%/*}/vgshell-pkg"
if nix_host_rows "$nix_entry_mutant" restart-reset; then
  fail "control: pre-fix Nix restart/reset entry order passes"
else
  ok "control: pre-fix Nix restart/reset entry order fails before-discovery row"
fi
: >"$nix_marker"
nix_status=0
nix_out="$("${base_env[@]}" PATH="$nix_store/engine/bin:$base_path" STUB_QS_CALLS="$tmp/nix-calls" "$nix_copy" run 2>&1)" || nix_status=$?
if [[ $nix_status == 78 && ${nix_out%%$'\n'*} == 'vgshell: refused: preflight=quickshell have=unknown need=0.3.1' && -s $tmp/nix-calls ]]; then
  ok "NixOS reaches the engine preflight"
else fail "NixOS did not reach the engine preflight"; fi
rm -- "$nix_marker"
# Keep the producer selected and remove only the refusal's host condition.
nix_mutant="$(pre_copy '  [[ $executable == /nix/store/* && ! -e /etc/NIXOS ]] || return 0' '  return 0')"
if nix_host_rows "$nix_mutant"; then fail "control: unsupported Nix hosts reached the engine undetected"; else ok "control: removing the Nix host refusal fails its row"; fi

probe_line='"${argv[@]}" 1>&"${scratch_fds[i]}" 2>/dev/null </dev/null &'
pre_control "floor row" full STUB_HYPR_VERSION=0.56.2 78 "vgshell: refused: preflight=hyprland have=0.56.2 need=0.57.0" \
  'hyprland   0.57.0  "version"' 'hyprland   present "version"'
pre_control "numeric compare" full "STUB_QS_VERSION=Quickshell 0.10.0 (revision x, distributed by VGS 5 (package: vgshell-quickshell))" 0 "" \
  $'    ((h > w)) && return 0\n' ''
pre_control "failed probe" full STUB_HYPR_VERSION_EXIT=4 78 "vgshell: refused: preflight=hyprland have=unknown need=0.57.0" \
  '[[ ${statuses[i]} == 0 ]] ||' '[[ ${statuses[i]} == 0 ]] || true ||'
pre_control "stdout only" full "STUB_QS_STDERR=qt.qpa: warning" 0 "" \
  "$probe_line" '"${argv[@]}" 1>&"${scratch_fds[i]}" 2>&1 </dev/null &'
pre_control "VGS engine release" full "STUB_QS_VERSION=Quickshell 0.3.2 (revision x, distributed by VGS 4 (package: vgshell-quickshell))" 78 "vgshell: refused: preflight=vgshell-quickshell have=4 need=5" \
  'if [[ $engine_status != 0 ]]; then' 'if false; then'
pre_control "stock engine refusal" full "STUB_QS_VERSION=Quickshell 0.3.1" 78 "vgshell: refused: preflight=vgshell-quickshell have=stock need=5" \
  'if [[ $engine_status != 0 ]]; then' 'if false; then'
pre_control "unread version" full "STUB_QS_VERSION=Quickshell git" 78 "vgshell: refused: preflight=quickshell have=unknown need=0.3.1" \
  '[[ ${outs[i]} =~ $pattern ]] ||' '[[ ${outs[i]} =~ $pattern ]] || true ||'
pre_control "absent tool" no-git "" 78 "vgshell: refused: preflight=git have=none need=present" \
  '[[ -n ${pids[i]} ]] ||' '[[ -n ${pids[i]} ]] || true ||'
pre_control "preflight first" full STUB_HYPR_VERSION=0.56.2 78 "vgshell: refused: preflight=hyprland have=0.56.2 need=0.57.0" \
  $'    preflight\n    # Opened for append' '    # Opened for append' \
  $'  (\n    printf' $'  preflight\n  (\n    printf'
pre_control "table order" no-node "STUB_QS_VERSION=Quickshell 0.3.0" 78 "vgshell: refused: preflight=quickshell have=0.3.0 need=0.3.1" \
  $'  for i in "${!tools[@]}"; do\n    tool=' $'  for ((i = ${#tools[@]} - 1; i >= 0; i--)); do\n    tool='
pre_control "scratch refused" full "TMPDIR=$pre_no_tmp" 1 "vgshell: refused: scratch=$pre_no_tmp" \
  'scratch="$(mktemp -d 2>&1)" || refuse 1 "scratch=${TMPDIR:-/tmp}" "VGS cannot create a temporary folder. Check free space and temporary folder access, then try again." "$scratch"' 'scratch="$(mktemp -d 2>&1)" || true'
pre_control "scratch removed" full "" 0 "" \
  $'  rm -rf -- "$scratch" || refuse 1 "scratch=$scratch" "VGS cannot use its temporary folder. Check free space and folder access, then try again."\n' ''

# Start asks Hyprland to launch the runner and returns after the guarded shell answers.
start_capture() { # RUNTIME_DIR RECORD DISPATCH [ENV...]
  local rt="$1" record="$2" dispatch="$3" bin="${START_BIN:-$repo/bin/vgshell}"
  shift 3
  set +e
  start_out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt" HYPRLAND_INSTANCE_SIGNATURE=sig-start STUB_RECORD="$record" STUB_SHELL_HOLD=60 STUB_HYPR_CALLS="$rt/hyprctl.calls" STUB_HYPR_DISPATCH="$dispatch" STUB_HYPR_LAUNCH="$repo/bin/vgshell" STUB_REPLY=false "$@" "$bin" start 2>"$tmp/err")"
  start_status=$?
  set -e
  start_err=""
  [[ -s $tmp/err ]] && IFS= read -r start_err <"$tmp/err"
  return 0
}

rt_start="$tmp/rt-start"; dispatch="$tmp/dispatch-start"
mkdir -p "$rt_start"
start_capture "$rt_start" "$tmp/record-start" "$dispatch"
if [[ $start_status == 0 && $start_out =~ ^ok\ pid=([0-9]+)$ ]]; then start_pid="${BASH_REMATCH[1]}"; ok "start prints the launched pid"; else start_pid=""; fail "start: exit=$start_status out=[$start_out] stderr=[$start_err]"; fi
if [[ -n $start_pid && -d /proc/$start_pid ]]; then ok "start leaves the launched shell running"; else fail "start launched no live shell"; fi
if [[ -n $start_pid && $(cat "$rt_start/vgshell.lock") == "$start_pid" ]]; then ok "start records the launched shell in the lock"; else fail "start lock: $(cat "$rt_start/vgshell.lock" 2>/dev/null || echo absent)"; fi
if [[ -f $tmp/home/.local/state/vgshell/run.log ]]; then ok "start creates the run log before dispatch"; else fail "start created no run log"; fi

rt_start_running="$tmp/rt-start-running"; dispatch="$tmp/dispatch-start-running"
start_fake_shell "start running fixture starts a shell" "$rt_start_running" "$tmp/record-start-running"
running_pid="$fake_pid"
start_capture "$rt_start_running" "$tmp/record-start-running-new" "$dispatch"
if [[ $start_status == 0 && $start_out == "ok running pid=$running_pid" ]]; then ok "start returns the existing guarded shell"; else fail "start existing: exit=$start_status out=[$start_out] stderr=[$start_err]"; fi
if [[ ! -e $dispatch ]]; then ok "start dispatches nothing for an existing guarded shell"; else fail "start existing dispatched: $(cat "$dispatch")"; fi

# With no signature in its environment, start takes the one instance Hyprland lists and refuses a choice between two.
rt_start_two="$tmp/rt-start-two"; dispatch="$tmp/dispatch-start-two"
mkdir -p "$rt_start_two"
start_capture "$rt_start_two" "$tmp/record-start-two" "$dispatch" HYPRLAND_INSTANCE_SIGNATURE= 'STUB_HYPR_INSTANCES=[{"instance":"sig-a"},{"instance":"sig-b"}]'
if [[ $start_status == 1 && $start_err == "vgshell: refused: hyprland=ambiguous count=2" && ! -e $dispatch ]]; then ok "start refuses two Hyprland instances and dispatches nothing"; else fail "start two instances: exit=$start_status stderr=[$start_err] dispatched=$([[ -e $dispatch ]] && echo yes || echo no)"; fi
rt_start_none="$tmp/rt-start-none"; dispatch="$tmp/dispatch-start-none"
mkdir -p "$rt_start_none"
start_capture "$rt_start_none" "$tmp/record-start-none" "$dispatch" HYPRLAND_INSTANCE_SIGNATURE= 'STUB_HYPR_INSTANCES=[]'
if [[ $start_status == 69 && $start_err == "vgshell: refused: hyprland=unreachable" && ! -e $dispatch ]]; then ok "start refuses when Hyprland lists no instance"; else fail "start no instance: exit=$start_status stderr=[$start_err]"; fi

# Restart stops only the recorded pid, waits for the lock to free and asks
# Hyprland to launch the new runner so it inherits the session environment.
start_script="exec $(printf '%q' "$repo/bin/vgshell") run >$(printf '%q' "$tmp/home/.local/state/vgshell/run.log") 2>&1"
cmd="sh -c $(printf '%q' "$start_script")"
lua_cmd="${cmd//\\/\\\\}"
lua_cmd="${lua_cmd//\"/\\\"}"
lua_request="hl.dsp.exec_cmd(\"$lua_cmd\")"
classic_request="exec $cmd"

rt_restart_locked="$tmp/rt-restart-locked"; dispatch="$tmp/dispatch-locked"
start_fake_shell "restart locked fixture starts a shell" "$rt_restart_locked" "$tmp/record-locked"
locked_pid="$fake_pid"
run_restart_capture "$rt_restart_locked" "$tmp/record-locked-new" "$dispatch" true
if [[ $restart_status == 4 && -z $restart_out && $restart_err == "vgshell: refused: session=locked" ]]; then ok "restart refuses while the session is locked"; else fail "locked restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
if [[ -d /proc/$locked_pid ]]; then ok "a locked restart leaves the shell running"; else fail "locked restart stopped pid=$locked_pid"; fi
if [[ ! -e $dispatch ]]; then ok "a locked restart never dispatches a relaunch"; else fail "locked restart dispatched: $(cat "$dispatch")"; fi

rt_restart_locked_unanswered="$tmp/rt-restart-locked-unanswered"; dispatch="$tmp/dispatch-locked-unanswered"
start_fake_shell "restart locked-unanswered fixture starts a shell" "$rt_restart_locked_unanswered" "$tmp/record-locked-unanswered"
unanswered_pid="$fake_pid"
run_restart_capture "$rt_restart_locked_unanswered" "$tmp/record-locked-unanswered-new" "$dispatch" false STUB_STATUS=1
if [[ $restart_status == 1 && -z $restart_out && $restart_err == "vgshell: refused: locked=unanswered pid=$unanswered_pid" ]]; then ok "restart refuses when shell.locked is unanswered"; else fail "locked unanswered restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
if [[ -d /proc/$unanswered_pid ]]; then ok "a locked-unanswered restart leaves the shell running"; else fail "locked-unanswered restart stopped pid=$unanswered_pid"; fi
if [[ ! -e $dispatch ]]; then ok "a locked-unanswered restart never dispatches"; else fail "locked-unanswered restart dispatched: $(cat "$dispatch")"; fi

if no_manager="$("${base_env[@]}" PATH="$tmp/no-package-manager" "$node_bin" "$repo/bin/lib/engine.js" check-arch-qt --state)" && [[ $no_manager == absent ]]; then
  ok "an engine outside pacman's package ownership needs no Arch Qt check"
else
  fail "without pacman: engine state=[$no_manager]"
fi

restart_engine_holds() { # STATE BIN RUNTIME_DIR
  local state="$1" bin="$2" rt="$3" old="$fake_pid" dispatch="$3/dispatch-$1"
  RESTART_BIN="$bin" run_restart_capture "$rt" "$rt/record-$state" "$dispatch" false \
    STUB_ENGINE_QT="$state" STUB_ENGINE_EXECUTABLE="$tmp/arch-engine/bin/quickshell" STUB_HYPR_REPLY=nope
  [[ $restart_status == 78 && -z $restart_out && $restart_err == "vgshell: refused: engine-qt=$state" &&
    $(lock_live_pid "$rt") == "$old" && ! -e $dispatch ]]
}

rt_restart_engine="$tmp/rt-restart-engine"
start_fake_shell "restart engine fixture starts a shell" "$rt_restart_engine" "$rt_restart_engine/record-old"
for reading in mismatch unread; do
  check "restart with engine $reading keeps the old shell and dispatches nothing" \
    restart_engine_holds "$reading" "$repo/bin/vgshell" "$rt_restart_engine"
done
run_restart_capture "$rt_restart_engine" "$rt_restart_engine/record-locked-during-check" "$rt_restart_engine/dispatch-locked-during-check" false \
  STUB_ENGINE_QT=match STUB_ENGINE_EXECUTABLE="$tmp/arch-engine/bin/quickshell" STUB_LOCK_DURING_ENGINE_CHECK="$rt_restart_engine/locked"
if [[ $restart_status == 4 && -z $restart_out && $restart_err == "vgshell: refused: session=locked" &&
  $(lock_live_pid "$rt_restart_engine") == "$fake_pid" && ! -e $rt_restart_engine/dispatch-locked-during-check ]]; then
  ok "restart rechecks the lock after reading engine compatibility"
else
  fail "lock during compatibility check: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"
fi
if ! restart_engine_mutant="$(pre_copy '  engine_qt="$(node "$root/bin/lib/engine.js" check-arch-qt --state)" || engine_qt=unread' '  engine_qt=match')"; then
  fail "the restart engine control could not edit its copy"
elif ! vgshell_copy_loads "$restart_engine_mutant"; then
  fail "the restart engine control's copy does not load"
else
  rt_restart_engine_control="$tmp/rt-restart-engine-control"
  start_fake_shell "restart engine control starts a shell" "$rt_restart_engine_control" "$rt_restart_engine_control/record-old"
  if restart_engine_holds mismatch "$restart_engine_mutant" "$rt_restart_engine_control"; then
    fail "control: a mismatch still holds the restart without its guard"
  elif [[ -s $rt_restart_engine_control/dispatch-mismatch ]]; then
    ok "control: removing the compatibility guard dispatches despite the mismatch"
  else
    fail "control: removing the compatibility guard failed before dispatch"
  fi
fi

old_pid="$(lock_live_pid "$rt_restart_engine")" || old_pid=""
dispatch="$rt_restart_engine/dispatch-match"
run_restart_capture "$rt_restart_engine" "$rt_restart_engine/record-match" "$dispatch" false \
  STUB_ENGINE_QT=match STUB_ENGINE_EXECUTABLE="$tmp/arch-engine/bin/quickshell"
if [[ $restart_status == 0 && $restart_out =~ ^ok\ pid=([0-9]+)$ && -n $old_pid && ! -d /proc/$old_pid && -s $dispatch ]]; then
  ok "a compatible engine permits replacing the old shell"
  if ! flock -n "$rt_restart_engine/vgshell.lock" true && cleanup_started_pids &&
     flock -n "$rt_restart_engine/vgshell.lock" true; then
    ok "cleanup releases the replacement runner lock before removing fixtures"
  else
    fail "cleanup did not release the replacement runner lock"
  fi
else
  fail "compatible restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"
fi

rt_restart_lua="$tmp/rt-restart-lua"; dispatch="$tmp/dispatch-lua"
start_fake_shell "restart lua fixture starts a shell" "$rt_restart_lua" "$tmp/record-lua-old"
old_pid="$fake_pid"
run_restart_capture "$rt_restart_lua" "$tmp/record-lua-new" "$dispatch" false STUB_ARGS="$tmp/args-lua" HYPRLAND_INSTANCE_SIGNATURE= STUB_REQUIRE_SIGNATURE=1 STUB_HYPR_CALLS="$tmp/restart-discovery"
wait "$fake_runner" 2>/dev/null || true
if [[ $restart_status == 0 && $restart_out =~ ^ok\ pid=([0-9]+)$ ]]; then
  new_pid="${BASH_REMATCH[1]}"; ok "restart prints the relaunched pid"
else
  new_pid=""
  fail "lua restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"
fi
if [[ -n $new_pid && ! -d /proc/$old_pid && -d /proc/$new_pid ]]; then ok "restart stops the old pid and leaves the new pid running"; else fail "restart pids old_live=$([[ -d /proc/$old_pid ]] && echo yes || echo no) new=$new_pid"; fi
if [[ -n $new_pid && "$(cat "$rt_restart_lua/vgshell.lock")" == "$new_pid" ]]; then ok "restart records the new pid in the lock file"; else fail "restart lock holds [$(cat "$rt_restart_lua/vgshell.lock" 2>/dev/null || echo absent)] want $new_pid"; fi
if [[ "$(cat "$dispatch")" == "$lua_request" ]]; then ok "restart uses the Lua Hyprland exec dialect"; else fail "lua dispatch: $(cat "$dispatch")"; fi
if [[ -n $new_pid && "$(cat "$tmp/args-lua")" == "ipc --pid $new_pid call shell startupShortcutsReady" ]]; then ok "restart waits for startup shortcuts"; else fail "lua readiness check: $(cat "$tmp/args-lua" 2>/dev/null || echo absent)"; fi
new_record="$(cat "$tmp/record-lua-new")"
if [[ $(record_runner "$new_record") == "$new_pid" ]] && run_has_file_watcher_env "$new_record"; then ok "the relaunched shell gets the runner and watcher environment"; else fail "new shell record: $new_record"; fi
if [[ $new_record =~ startedAt=[1-9][0-9]{12} ]]; then ok "the shell receives its own start time for outcome expiry"; else fail "new shell start time: $new_record"; fi
if grep -qxF 'instances -j' "$tmp/restart-discovery"; then ok "restart discovers a desktop from an outside terminal"; else fail "restart did not discover its desktop"; fi

rt_reset_outside="$tmp/rt-reset-outside"; dispatch="$tmp/dispatch-reset-outside"
start_fake_shell "outside reset fixture starts a shell" "$rt_reset_outside" "$tmp/record-reset-old"
reset_runner="$fake_runner"; reset_old_pid="$fake_pid"
RESTART_VERB=reset run_restart_capture "$rt_reset_outside" "$tmp/record-reset-new" "$dispatch" false \
  HOME="$tmp/reset-home" XDG_CONFIG_HOME="$tmp/reset-home/.config" XDG_STATE_HOME="$tmp/reset-home/.local/state" XDG_DATA_HOME="$tmp/reset-home/.local/share" XDG_CACHE_HOME="$tmp/reset-home/.cache" \
  HYPRLAND_INSTANCE_SIGNATURE= STUB_REQUIRE_SIGNATURE=1 STUB_HYPR_CALLS="$tmp/reset-discovery"
wait "$reset_runner" 2>/dev/null || true
if [[ $restart_status == 0 && $restart_out =~ ok\ pid=([0-9]+) ]]; then
  reset_new_pid="${BASH_REMATCH[1]}"
  if [[ ! -d /proc/$reset_old_pid && -d /proc/$reset_new_pid ]] && grep -qxF 'instances -j' "$tmp/reset-discovery"; then ok "reset discovers the desktop and replaces its shell from an outside terminal"; else fail "outside reset did not replace the discovered desktop shell"; fi
else fail "outside reset: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi

# The outside-terminal probes must reject the pre-fix missing-selection
# behavior, at the Hyprland floor rather than a neighbouring refusal.
selection_mutant="$(pre_copy $'select_hyprland_instance() {\n' $'select_hyprland_instance() {\n  return 0\n')"
rt_selection_control="$tmp/rt-selection-control"
start_fake_shell "outside-terminal control starts a shell" "$rt_selection_control" "$rt_selection_control/record-old"
selection_old_pid="$fake_pid"
for verb in restart reset; do
  dispatch="$rt_selection_control/dispatch-$verb"
  RESTART_BIN="$selection_mutant" RESTART_VERB="$verb" run_restart_capture "$rt_selection_control" "$rt_selection_control/record-$verb" "$dispatch" false \
    HOME="$tmp/selection-home" XDG_CONFIG_HOME="$tmp/selection-home/.config" XDG_STATE_HOME="$tmp/selection-home/.local/state" XDG_DATA_HOME="$tmp/selection-home/.local/share" XDG_CACHE_HOME="$tmp/selection-home/.cache" \
    HYPRLAND_INSTANCE_SIGNATURE= STUB_REQUIRE_SIGNATURE=1
  if [[ $restart_status == 78 && $restart_err == 'vgshell: refused: preflight=hyprland have=unknown need=0.57.0' && -n $selection_old_pid && -d /proc/$selection_old_pid && ! -e $dispatch ]]; then
    ok "control: missing selection fails the $verb outside-terminal probe"
  else
    fail "missing-selection $verb: exit=$restart_status stderr=[$restart_err]"
  fi
done

rt_restart_guarded_retry="$tmp/rt-restart-guarded-retry"; dispatch="$tmp/dispatch-guarded-retry"; guarded_count="$tmp/guarded-count"
start_fake_shell "restart guarded-retry fixture starts a shell" "$rt_restart_guarded_retry" "$tmp/record-guarded-retry-old"
old_pid="$fake_pid"
run_restart_capture "$rt_restart_guarded_retry" "$tmp/record-guarded-retry-new" "$dispatch" false STUB_GUARDED_FALSE_CALLS=2 STUB_GUARDED_COUNT="$guarded_count"
wait "$fake_runner" 2>/dev/null || true
if [[ $restart_status == 0 && $restart_out =~ ^ok\ pid=([0-9]+)$ ]]; then ok "restart waits through pending shortcut replies"; else fail "readiness retry restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
guarded_calls=0; [[ -r $guarded_count ]] && IFS= read -r guarded_calls <"$guarded_count"
if (( guarded_calls >= 3 )); then ok "restart retries until startup shortcuts are registered"; else fail "readiness retry count: $guarded_calls"; fi

rt_restart_classic="$tmp/rt-restart-classic"; dispatch="$tmp/dispatch-classic"
start_fake_shell "restart classic fixture starts a shell" "$rt_restart_classic" "$tmp/record-classic-old"
old_pid="$fake_pid"
run_restart_capture "$rt_restart_classic" "$tmp/record-classic-new" "$dispatch" false 'STUB_HYPR_STATUS={"configProvider":"hyprlang"}' STUB_ARGS="$tmp/args-classic"
wait "$fake_runner" 2>/dev/null || true
if [[ $restart_status == 0 && $restart_out =~ ^ok\ pid=([0-9]+)$ ]]; then classic_pid="${BASH_REMATCH[1]}"; ok "restart succeeds with the classic Hyprland dialect"; else classic_pid=""; fail "classic restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
if [[ "$(cat "$dispatch")" == "$classic_request" ]]; then ok "restart uses the classic Hyprland exec dialect"; else fail "classic dispatch: $(cat "$dispatch")"; fi
if [[ -n $classic_pid && "$(cat "$tmp/args-classic")" == "ipc --pid $classic_pid call shell startupShortcutsReady" ]]; then ok "classic restart waits for startup shortcuts"; else fail "classic readiness check: $(cat "$tmp/args-classic" 2>/dev/null || echo absent)"; fi

rt_restart_unreachable="$tmp/rt-restart-unreachable"; dispatch="$tmp/dispatch-unreachable"
start_fake_shell "restart unreachable fixture starts a shell" "$rt_restart_unreachable" "$tmp/record-unreachable"
unreachable_pid="$fake_pid"
run_restart_capture "$rt_restart_unreachable" "$tmp/record-unreachable-new" "$dispatch" false STUB_HYPR_STATUS_EXIT=1
if [[ $restart_status == 69 && -z $restart_out && $restart_err == "vgshell: refused: hyprland=unreachable" ]]; then ok "restart refuses when Hyprland is unreachable"; else fail "unreachable restart: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
if [[ -d /proc/$unreachable_pid ]]; then ok "an unreachable Hyprland leaves the shell running"; else fail "unreachable restart stopped pid=$unreachable_pid"; fi
if [[ ! -e $dispatch ]]; then ok "an unreachable Hyprland never dispatches"; else fail "unreachable restart dispatched: $(cat "$dispatch")"; fi

# Below the floor restart refuses as run does, before it stops the shell.
# restart_below LABEL BIN sets below_pid and below_held; the control's copy
# of bin/vgshell has no preflight call in restart and must not hold.
restart_below() { # LABEL BIN
  local rt="$tmp/rt-restart-below-$1" dispatch
  dispatch="$rt/dispatch"
  start_fake_shell "restart below-floor fixture starts a shell" "$rt" "$rt/record-old"
  below_pid="$fake_pid"
  # A refused dispatch ends a restart that got past the floor at once,
  # rather than after its wait for a runner that refused to start.
  RESTART_BIN="$2" run_restart_capture "$rt" "$rt/record-new" "$dispatch" false STUB_HYPR_VERSION=0.56.2 STUB_HYPR_REPLY=nope
  below_held=false
  if [[ $restart_status == 78 && -z $restart_out && $restart_err == "vgshell: refused: preflight=hyprland have=0.56.2 need=0.57.0" && -d /proc/$below_pid && ! -e $dispatch ]]; then below_held=true; fi
}
restart_below real "$repo/bin/vgshell"
if [[ $below_held == true ]]; then ok "restart below the floor exits 78, leaves the shell running and never dispatches"; else fail "restart below floor: exit=$restart_status out=[$restart_out] stderr=[$restart_err] old_live=$([[ -d /proc/$below_pid ]] && echo yes || echo no)"; fi
if ! restart_copy="$(pre_copy $'    preflight\n    shell_restart\n' $'    shell_restart\n')"; then
  fail "the restart preflight control could not edit its copy"
elif ! vgshell_copy_loads "$restart_copy"; then
  fail "the restart preflight control's copy does not load"
else
  restart_below mutant "$restart_copy"
  if [[ $below_held == false ]]; then ok "the restart preflight control fails its row"; else fail "the restart preflight control still holds"; fi
fi

run_restart_capture "$rt_empty" "$tmp/record-not-running" "$tmp/dispatch-not-running" false
if [[ $restart_status == 69 && -z $restart_out && $restart_err == "vgshell: refused: shell=not-running lock=$rt_empty/vgshell.lock" ]]; then ok "restart with no shell exits 69"; else fail "restart not-running: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi

set +e
restart_out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt_empty" "$repo/bin/vgshell" restart again 2>"$tmp/err")"
restart_status=$?
set -e
restart_err=""; [[ -s $tmp/err ]] && IFS= read -r restart_err <"$tmp/err"
if [[ $restart_status == 2 && -z $restart_out && $restart_err == "vgshell: refused: argument=again" ]]; then ok "restart refuses an argument"; else fail "restart argument: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi

rt_restart_bad_reply="$tmp/rt-restart-bad-reply"; dispatch="$tmp/dispatch-bad-reply"
start_fake_shell "restart dispatch-failure fixture starts a shell" "$rt_restart_bad_reply" "$tmp/record-bad-reply-old"
old_pid="$fake_pid"
run_restart_capture "$rt_restart_bad_reply" "$tmp/record-bad-reply-new" "$dispatch" false STUB_HYPR_REPLY=nope
wait "$fake_runner" 2>/dev/null || true
if [[ $restart_status == 1 && -z $restart_out && $restart_err == "vgshell: refused: start=failed reply=nope" ]]; then ok "restart refuses a failed Hyprland dispatch reply"; else fail "restart bad dispatch: exit=$restart_status out=[$restart_out] stderr=[$restart_err]"; fi
if [[ ! -d /proc/$old_pid ]]; then ok "a failed relaunch reports that the old shell stopped"; else fail "failed relaunch left old pid=$old_pid"; fi

# A dispatched run that ends with no guarded shell: its shell exits 0 at
# once, or after HOLD seconds while it answers guarded=false. restart
# refuses start=exited once that run wrote the lock file and nothing holds
# the lock, naming the last pid the file named, `none` when it named one too
# briefly to be read; one that never reads the run's end answers
# start=timeout at its 30 s bound. exited_verdict LABEL BIN HOLD [ENV...]
# sets exited_got to the exit, the key and the pid's state; it runs in the
# suite's own shell, since its fixture records the pids the suite stops.
exited_verdict() { # LABEL BIN HOLD [ENV...]
  local rt="$tmp/rt-restart-exited-$1" pid_state
  start_fake_shell "restart $1 exited fixture starts a shell" "$rt" "$rt/record-old"
  RESTART_BIN="$2" run_restart_capture "$rt" "$rt/record-new" "$rt/dispatch" false STUB_SHELL_HOLD="$3" STUB_GUARDED=false "${@:4}"
  wait "$fake_runner" 2>/dev/null || true
  pid_state=unread
  if [[ $restart_err =~ ^vgshell:\ refused:\ start=exited\ pid=([0-9]+)$ ]]; then
    if [[ -d /proc/${BASH_REMATCH[1]} ]]; then pid_state=live; else pid_state=dead; fi
  elif [[ $restart_err == "vgshell: refused: start=exited pid=none" ]]; then
    pid_state=none
  fi
  printf -v exited_got 'exit=%s out=[%s] key=%s pid=%s' "$restart_status" "$restart_out" "${restart_err%% pid=*}" "$pid_state"
}
exited_verdict at-once "$repo/bin/vgshell" ""; got="$exited_got"
if [[ $got =~ ^exit=1\ out=\[\]\ key=vgshell:\ refused:\ start=exited\ pid=(dead|none)$ ]]; then ok "restart refuses a run whose shell exits at once: $got"; else fail "exited restart at once: $got"; fi
exited_want="exit=1 out=[] key=vgshell: refused: start=exited pid=dead"
exited_verdict unguarded "$repo/bin/vgshell" 0.6; got="$exited_got"
if [[ $got == "$exited_want" ]]; then ok "restart refuses a run whose shell never answers guarded, naming its dead pid"; else fail "exited restart unguarded: $got"; fi
# A run whose shell empties the lock file while it lives: the file never
# names a dead pid, so only the lock freeing reads that run's end. The shell
# lives 0.6 s past emptying the file, so a pid restart reads from it is
# alive when restart looks for it.
unnamed_want='^exit=1 out=\[\] key=vgshell: refused: start=exited pid=(dead|none)$'
exited_verdict unnamed "$repo/bin/vgshell" 0.6 STUB_LOCK_EMPTY=1; got="$exited_got"
if [[ $got =~ $unnamed_want ]]; then ok "restart refuses a run whose lock file stopped naming its shell, once the lock frees: $got"; else fail "exited restart unnamed: $got"; fi
# Controls: a copy that never reads the run's end through the lock, run on
# the unnamed run, which leaves it no dead pid to read, waits out its bound,
# shortened to 3 s here; a copy that refuses while the lock is still held
# refuses a run whose shell answers guarded on the third call.
if exited_copy="$(pre_copy '&& flock -n "$lock" true; then' '&& false; then' 'for _ in $(seq 1 300); do' 'for _ in $(seq 1 30); do')"; then
  exited_verdict unread "$exited_copy" 0.6 STUB_LOCK_EMPTY=1; got="$exited_got"
  if [[ ! $got =~ $unnamed_want ]]; then ok "control: a restart that never reads the run's end fails the row: $got"; else fail "control: the unread-end copy still holds"; fi
else
  fail "the unread-end control could not edit its copy"
fi
if held_copy="$(pre_copy '&& flock -n "$lock" true; then' '&& true; then')"; then
  rt_held_ctl="$tmp/rt-restart-held-control"
  start_fake_shell "restart held-control fixture starts a shell" "$rt_held_ctl" "$rt_held_ctl/record-old"
  RESTART_BIN="$held_copy" run_restart_capture "$rt_held_ctl" "$rt_held_ctl/record-new" "$rt_held_ctl/dispatch" false STUB_GUARDED_FALSE_CALLS=2 STUB_GUARDED_COUNT="$rt_held_ctl/guarded-count"
  wait "$fake_runner" 2>/dev/null || true
  if [[ $restart_status != 0 ]]; then ok "control: a restart that ignores the held lock refuses a live run: $restart_err"; else fail "control: the held-lock copy still restarts"; fi
else
  fail "the held-lock control could not edit its copy"
fi

# The rows read the suite's own system bus, never the host's. A fixture
# plugin requires $bus_canary on the system bus, a name only the suite's
# private bus lists, so a scan under base_env finds it present only on
# that bus; the same scan pointed at a socket that does not exist reports
# the failed probe, so the scan reads the address base_env hands it.
bus_plugins="$tmp/bus-plugins"; mkdir -p "$bus_plugins/canary"
printf '{ "requirements": [{ "dbus": { "bus": "system", "name": "%s" } }] }\n' "$bus_canary" >"$bus_plugins/canary/manifest.json"
bus_probe() { # [VAR=VALUE...]: `failed` when the scan reports a failed system bus probe, else `present` or `missing` for the canary
  local out
  out="$("${base_env[@]}" "$@" "$repo/bin/vgshell-scan" "$bus_plugins" 2>"$tmp/bus-err")" || { echo scan-failed; return 0; }
  if grep -q '^vgshell-scan: bus=system probe=failed ' "$tmp/bus-err"; then echo failed; return 0; fi
  python3 -c 'import json, sys; [e] = json.loads(sys.argv[1]); print("missing" if sys.argv[2] in e["missing"] else "present")' "$out" "$bus_canary"
}
check "a scan under base_env finds the canary name on the suite's own system bus" test "$(bus_probe)" == present
check "the same scan with the system bus at a missing socket reports the failed probe" test "$(bus_probe DBUS_SYSTEM_BUS_ADDRESS="unix:path=$tmp/missing-bus")" == failed

# Install, update and remove, with local bare repositories as the source,
# through the library's `g` and plugin source fixture.
source_repo probe "$(manifest acme.probe 0.1.0)"
source_repo broken "$(manifest acme.broken 0.1.0 ', "requires": []')"
source_repo taken "$(manifest vgs.bar 0.1.0)"

no_residue() { # CONFIG_HOME: nothing staged is left and no plugin landed
  local left
  left="$(find "$1/vgshell" -mindepth 1 -maxdepth 2 \( -name '.vgshell-add.*' -o -path "$1/vgshell/plugins/*" \) -print)" || return 1
  [[ -z $left ]]
}

# Git hooks are live for every git call from here on: the fixture home's
# global configuration points core.hooksPath at hooks that leave a marker
# beside themselves. A plain git call in the control checkout proves a hook
# fires under this isolation; a vgshell row must leave the marker absent.
hooks="$tmp/hooks"; mkdir -p "$hooks"
for hook in post-checkout post-merge; do
  printf '#!/bin/sh\nprintf "" >"$0.marker"\n' >"$hooks/$hook"
  chmod +x "$hooks/$hook"
done
g config --global core.hooksPath "$hooks"
control="$tmp/control"
g clone -q "$tmp/src/probe.git" "$control"
check "a plain clone under the fixture configuration runs the post-checkout hook" test -e "$hooks/post-checkout.marker"
rm -f -- "${hooks:?}/post-checkout.marker"

cfg="$tmp/cfg-add"; plugin="$cfg/vgshell/plugins/acme.probe"
inst "add installs the plugin and reports no running shell" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
check "add runs no post-checkout hook" test ! -e "$hooks/post-checkout.marker"
check "add names the plugin, its path and an unchanged configuration" test "$(head -n 1 "$tmp/out")" == "ok added=acme.probe path=$plugin config=unchanged lands=disabled"
check "add lands the plugin under the user plugin directory" json_is "$plugin/manifest.json" 'd["id"] == "acme.probe"'
check "add leaves no staging directory" test -z "$(find "$cfg/vgshell" -maxdepth 1 -name '.vgshell-add.*' -print)"
check "add writes no user file for a plugin the configuration does not enable" test ! -e "$cfg/vgshell/shell.json"

# The must-fail control: a copy of vgshell without the hook suppression lets
# the post-checkout hook fire on add. The copy resolves shell, config
# and its bin siblings, bin/lib among them, from its own location, so each
# is linked in.
mutant="$tmp/mutant"; mkdir -p "$mutant/bin"
suppression='-c core.hooksPath=/dev/null '
occurrences="$(grep -o -F -- "$suppression" "$repo/bin/vgshell" | wc -l)" || occurrences=0
check "the hook suppression occurs once in bin/vgshell" test "$occurrences" == 1
sed "s|$suppression||" "$repo/bin/vgshell" >"$mutant/bin/vgshell"
chmod +x "$mutant/bin/vgshell"
check "the mutant differs from bin/vgshell" test "$(cmp -s "$repo/bin/vgshell" "$mutant/bin/vgshell"; echo $?)" == 1
for sibling in shell config; do ln -s "$repo/$sibling" "$mutant/$sibling"; done
for tool in vgshell-scan vgshell-plugin-judge lib; do ln -s "$repo/bin/$tool" "$mutant/bin/$tool"; done
cfg="$tmp/cfg-mutant"
INST_BIN="$mutant/bin/vgshell" inst "the mutant add installs the plugin" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
check "the mutant add runs the post-checkout hook" test -e "$hooks/post-checkout.marker"
rm -f -- "${hooks:?}/post-checkout.marker"

cfg="$tmp/cfg-listed"; mkdir -p "$cfg/vgshell"
printf '{ "version": 2, "plugins": [ { "id": "acme.probe", "label": "kept" } ] }\n' >"$cfg/vgshell/shell.json"
inst "add of a plugin the configuration lists succeeds" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
check "add of a listed plugin reports the user file written" test "$(head -n 1 "$tmp/out")" == "ok added=acme.probe path=$cfg/vgshell/plugins/acme.probe config=written lands=disabled"
check "add lands a listed plugin disabled and keeps its settings row" json_is "$cfg/vgshell/shell.json" 'd["disabledPlugins"] == ["acme.probe"] and d["plugins"] == [{"id": "acme.probe", "label": "kept"}]'
# A user file a dotfile manager keeps as a link stays a link: the landing
# edits the file the link names.
cfg="$tmp/cfg-linked"; mkdir -p "$cfg/vgshell" "$tmp/dotfiles"
printf '{ "version": 2, "plugins": [ { "id": "acme.probe", "label": "kept" } ] }\n' >"$tmp/dotfiles/shell.json"
ln -s "$tmp/dotfiles/shell.json" "$cfg/vgshell/shell.json"
inst "add with a linked user file succeeds" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
check "add keeps a linked user file a link" test -L "$cfg/vgshell/shell.json"
check "add lands the plugin in the file the link names" json_is "$tmp/dotfiles/shell.json" 'd["disabledPlugins"] == ["acme.probe"] and d["plugins"] == [{"id": "acme.probe", "label": "kept"}]'

# A plugin with a bar widget lands shown: enabled, its widget at the end of
# its default section, a disabled entry an earlier install left unlisted.
# A plugin without one keeps landing disabled, above.
source_repo widget "$(manifest acme.widget 0.1.0 ', "kinds": ["service", "bar-widget"], "entryPoints": { "service": "Service.qml", "bar-widget": "Service.qml" }, "defaultSection": "right"')"
widget_shown() { # CONFIG_HOME
  json_is "$1/vgshell/shell.json" '[e["id"] for e in d["bar"]["layout"]["right"]][-1] == "acme.widget" and "acme.widget" not in d.get("disabledPlugins", [])'
}
cfg="$tmp/cfg-widget"
inst "add of a plugin with a bar widget succeeds" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/widget.git"
check "add of a plugin with a bar widget says it lands shown" test "$(head -n 1 "$tmp/out")" == "ok added=acme.widget path=$cfg/vgshell/plugins/acme.widget config=written lands=shown"
check "add places the widget in its default section" widget_shown "$cfg"
cfg="$tmp/cfg-widget-disabled"; mkdir -p "$cfg/vgshell"
printf '{ "version": 2, "disabledPlugins": [ "acme.widget" ] }\n' >"$cfg/vgshell/shell.json"
inst "add of a widget plugin an earlier install left disabled succeeds" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/widget.git"
check "add enables and places a widget plugin an earlier install left disabled" widget_shown "$cfg"
# A version 1 user file, whose layout entry holds a setting its plugin's
# row lacks, is written in the current format by the landing: the setting in the
# row, the entry holding its id alone.
version_one_user='{ "version": 1, "bar": { "id": "vgs.bar", "layout": { "left": [], "center": [], "right": [ { "id": "acme.other", "size": 3 } ] } } }'
config_version="$(python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["version"]))' "$repo/config/shell.json")"
migrated_on_add() { # CONFIG_HOME
  json_is "$1/vgshell/shell.json" 'd.get("version") == '"$config_version"' and {"id": "acme.other", "size": 3} in d.get("plugins", []) and [e for e in d["bar"]["layout"]["right"] if e["id"] == "acme.other"] == [{"id": "acme.other"}]'
}
cfg="$tmp/cfg-version-one"; mkdir -p "$cfg/vgshell"
printf '%s\n' "$version_one_user" >"$cfg/vgshell/shell.json"
inst "add over a version 1 user file succeeds" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/widget.git"
check "add writes a version 1 user file in the current format with the entry's setting in its row" migrated_on_add "$cfg"
check "add over a version 1 user file places the widget" widget_shown "$cfg"
printf '%s\n' "$version_one_user" >"$tmp/version-one-before"
check "add over a version 1 user file first saves its bytes as the pre-conversion copy" cmp -s -- "$tmp/version-one-before" "$tmp/home/.local/state/vgshell/shell-pre-conversion.json"
# The control: a judge copy whose user-config edit (judge-files.js) reads the user file unmigrated.
unmigrated="$tmp/unmigrated"; mkdir -p "$unmigrated/bin"
cp -- "$repo/bin/vgshell" "$unmigrated/bin/vgshell"
for sibling in shell config; do ln -s "$repo/$sibling" "$unmigrated/$sibling"; done
ln -s "$repo/bin/vgshell-scan" "$unmigrated/bin/vgshell-scan"
cp -- "$repo/bin/vgshell-plugin-judge" "$unmigrated/bin/vgshell-plugin-judge"
cp -R -- "$repo/bin/lib" "$unmigrated/bin/lib"
python3 -c '
import sys
src, dst, old, new = sys.argv[1:]
text = open(src).read()
if text.count(old) != 1: sys.exit("occurs %d times" % text.count(old))
open(dst, "w").write(text.replace(old, new))' "$repo/bin/lib/judge-files.js" "$unmigrated/bin/lib/judge-files.js" 'moved = migratedConfig(logic, parsedJson(text, file, key), file, key, shipped);' 'moved = { config: judgedConfig(logic, parsedJson(text, file, key), file, key), migrated: false };'
cfg="$tmp/cfg-version-one-mutant"; mkdir -p "$cfg/vgshell"
printf '%s\n' "$version_one_user" >"$cfg/vgshell/shell.json"
INST_BIN="$unmigrated/bin/vgshell" inst "the unmigrated mutant refuses the version 1 user file" "$cfg" "$rt_empty" 1 "$any_out" "$any_out" plugin add --yes "$tmp/src/widget.git"
if migrated_on_add "$cfg" 2>/dev/null; then fail "control: a judge that reads the user file unmigrated still writes the current format"; else ok "control: a judge that reads the user file unmigrated leaves the version 1 file"; fi
# A saved preference on an unplaced widget must not start a new service.
cfg="$tmp/cfg-widget-update"
source_repo widget-update "$(manifest acme.widget-update 0.1.0 ', "kinds": ["bar-widget"], "entryPoints": { "bar-widget": "Service.qml" }')"
inst "install a widget before its kind changes" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/widget-update.git"
python3 - "$cfg/vgshell/shell.json" <<'PY_WIDGET'
import json, sys
path = sys.argv[1]
with open(path) as stream:
    config = json.load(stream)
for section in config["bar"]["layout"].values():
    section[:] = [row for row in section if row["id"] != "acme.widget-update"]
config["plugins"] = [{"id": "acme.widget-update", "label": "kept"}]
with open(path, "w") as stream:
    json.dump(config, stream)
PY_WIDGET
source_commit widget-update "$(manifest acme.widget-update 0.2.0 ', "kinds": ["bar-widget", "service"], "entryPoints": { "bar-widget": "Service.qml", "service": "Missing.qml" }')"
inst "refuse an update with a missing service" "$cfg" "$rt_empty" 1 "$any_out" "$any_out" plugin update --yes acme.widget-update
check "the refused update leaves the widget free to start on placement" json_is "$cfg/vgshell/shell.json" '"acme.widget-update" not in d.get("disabledPlugins", [])'
source_commit widget-update "$(manifest acme.widget-update 0.2.0 ', "kinds": ["bar-widget", "service"], "entryPoints": { "bar-widget": "Service.qml", "service": "Service.qml" }')"
inst "update an unplaced widget to include a service" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin update --yes acme.widget-update
check "the new service stays off with the saved row" json_is "$cfg/vgshell/shell.json" '"acme.widget-update" in d["disabledPlugins"] and d["plugins"][0]["label"] == "kept"'

# The control: a judge copy that lands every plugin as a plugin without a
# widget leaves the widget out of the bar.
lands_mutant="$tmp/lands-mutant"; mkdir -p "$lands_mutant/bin"
cp -- "$repo/bin/vgshell" "$lands_mutant/bin/vgshell"
for sibling in shell config; do ln -s "$repo/$sibling" "$lands_mutant/$sibling"; done
for tool in vgshell-scan lib; do ln -s "$repo/bin/$tool" "$lands_mutant/bin/$tool"; done
python3 -c '
import sys
src, dst, old, new = sys.argv[1:]
text = open(src).read()
if text.count(old) != 1: sys.exit("occurs %d times" % text.count(old))
open(dst, "w").write(text.replace(old, new))' "$repo/bin/vgshell-plugin-judge" "$lands_mutant/bin/vgshell-plugin-judge" 'const shown = logic.landsShown(manifest);' 'const shown = false;'
chmod +x "$lands_mutant/bin/vgshell-plugin-judge"
cfg="$tmp/cfg-widget-mutant"
INST_BIN="$lands_mutant/bin/vgshell" inst "the lands-disabled mutant installs the widget plugin" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/widget.git"
if widget_shown "$cfg" 2>/dev/null; then fail "control: a judge that lands a widget plugin disabled still shows it"; else ok "control: a judge that lands a widget plugin disabled leaves it out of the bar"; fi

cfg="$tmp/cfg-live"
INST_REPLY="ok scan=1" inst "add rescans a running shell" "$cfg" "$rt_live" 0 "shell=rescan-started" "" plugin add --yes "$tmp/src/probe.git"
check "the rescan names the shell's pid from the lock file and the plugin add installed" test "$(cat "$tmp/args")" == "ipc --pid $$ call shell pluginInstalled acme.probe"
# The plugin landed before the rescan was asked for; a reply the runner does
# not know is a refusal that names it, after the landing line.
cfg="$tmp/cfg-weird"
INST_REPLY=weird inst "add refuses an unknown rescan reply after landing the plugin" "$cfg" "$rt_live" 1 "ok added=acme.probe path=$cfg/vgshell/plugins/acme.probe config=unchanged lands=disabled" "vgshell: refused: rescan=weird" plugin add --yes "$tmp/src/probe.git"
cfg="$tmp/cfg-refused"
inst "add refuses a manifest the judge refuses" "$cfg" "$rt_empty" 1 "" "vgshell: refused: manifest=$tmp/src/broken.git" plugin add --yes "$tmp/src/broken.git"
check "a refused manifest leaves no plugin and no staging directory" no_residue "$cfg"
inst "add refuses an id a bundled plugin owns" "$cfg" "$rt_empty" 1 "" "vgshell: refused: id-owned=vgs.bar owner=$repo/shell/plugins/vgs.bar" plugin add --yes "$tmp/src/taken.git"
check "a refused bundled id leaves no plugin and no staging directory" no_residue "$cfg"
inst "add refuses an unreachable source" "$cfg" "$rt_empty" 1 "" "vgshell: refused: clone=$tmp/src/absent.git" plugin add --yes "$tmp/src/absent.git"
check "a refused clone leaves no plugin and no staging directory" no_residue "$cfg"
inst "add without a url is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: url=missing" plugin add

cfg="$tmp/cfg-add"
inst "add refuses an id an installed plugin owns" "$cfg" "$rt_empty" 1 "" "vgshell: refused: id-owned=acme.probe owner=$plugin" plugin add --yes "$tmp/src/probe.git"
cfg="$tmp/cfg-occupied"; mkdir -p "$cfg/vgshell/plugins/acme.probe"
inst "add refuses a target directory that holds no plugin" "$cfg" "$rt_empty" 1 "" "vgshell: refused: exists=$cfg/vgshell/plugins/acme.probe" plugin add --yes "$tmp/src/probe.git"
# A plugin directory the scan cannot read may hold the id. Permission bits
# bind only a non-root uid.
if [[ $(id -u) != 0 ]]; then
  cfg="$tmp/cfg-locked"; mkdir -p "$cfg/vgshell/plugins/locked"; chmod 000 "$cfg/vgshell/plugins/locked"
  inst "add refuses when a plugin directory cannot be read" "$cfg" "$rt_empty" 1 "" "vgshell: refused: unreadable=$cfg/vgshell/plugins/locked error=cannot read manifest: Permission denied" plugin add --yes "$tmp/src/probe.git"
  chmod 700 "$cfg/vgshell/plugins/locked"
fi
cfg="$tmp/cfg-unparseable"; mkdir -p "$cfg/vgshell"; printf '{ nope\n' >"$cfg/vgshell/shell.json"
inst "add refuses while the user file does not parse" "$cfg" "$rt_empty" 1 "" "vgshell: refused: user-config=unparseable path=$cfg/vgshell/shell.json" plugin add --yes "$tmp/src/probe.git"
check "a refused user file leaves no plugin and no staging directory" no_residue "$cfg"
cfg="$tmp/cfg-malformed"; mkdir -p "$cfg/vgshell"; printf '{ "version": 2, "plugins": [ { "id": "acme.probe" }, "junk" ] }\n' >"$cfg/vgshell/shell.json"
inst "add refuses a user file the config judge refuses" "$cfg" "$rt_empty" 1 "" "vgshell: refused: user-config=malformed path=$cfg/vgshell/shell.json error=plugins.1 must be an object with a string id" plugin add --yes "$tmp/src/probe.git"
check "a malformed user file leaves no plugin and no staging directory" no_residue "$cfg"
check "a malformed user file is left as it was" grep -q '"junk"' "$cfg/vgshell/shell.json"

# Update against the plugin the first add row installed.
cfg="$tmp/cfg-add"
inst "update with nothing new is up to date" "$cfg" "$rt_empty" 0 "ok up-to-date=acme.probe" "" plugin update acme.probe
source_commit probe "$(manifest acme.probe 0.2.0)"
g -C "$control" fetch -q
g -C "$control" merge -q --ff-only '@{upstream}'
check "a plain fast-forward under the fixture configuration runs the post-merge hook" test -e "$hooks/post-merge.marker"
rm -f -- "${hooks:?}/post-merge.marker"
before="$(head_of "$plugin")"
inst "update without a terminal refuses after the diff" "$cfg" "$rt_empty" 1 "$any_out" "vgshell: refused: no-terminal=acme.probe" plugin update acme.probe
check "the unconfirmed update prints the incoming diff" grep -q '^+.*"version": "0.2.0"' "$tmp/out"
check "an update without a terminal leaves the checkout at its commit" test "$(head_of "$plugin")" == "$before"
on_terminal n plugin update acme.probe
check "an update declined on a terminal is refused" test "$term_status" == 1
check "the declined update asks its question and names its refusal" grep -qF "Update acme.probe with the changes above? [y/N] vgshell: refused: declined=acme.probe" "$tmp/out"
check "a declined update leaves the checkout at its commit" test "$(head_of "$plugin")" == "$before"
check "a declined update runs no post-merge hook" test ! -e "$hooks/post-merge.marker"

# The must-fail control: a copy of vgshell that never asks fast-forwards both
# without a terminal and on a terminal that answers no.
ask='      confirm_change update "$label" "Update $label with the changes above?" "VGS keeps the installed version. Open Update again when you are ready."'
check "the update asks once in bin/vgshell" test "$(grep -c -x -F -- "$ask" "$repo/bin/vgshell")" == 1
noask="$tmp/noask"; mkdir -p "$noask/bin"
grep -v -x -F -- "$ask" "$repo/bin/vgshell" >"$noask/bin/vgshell" || true
chmod +x "$noask/bin/vgshell"
check "the never-asking mutant differs from bin/vgshell" test "$(cmp -s "$repo/bin/vgshell" "$noask/bin/vgshell"; echo $?)" == 1
for sibling in shell config; do ln -s "$repo/$sibling" "$noask/$sibling"; done
for tool in vgshell-scan vgshell-plugin-judge lib; do ln -s "$repo/bin/$tool" "$noask/bin/$tool"; done
cfg="$tmp/cfg-noask"
inst "add installs a plugin for the never-asking control" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
g -C "$cfg/vgshell/plugins/acme.probe" reset -q --hard HEAD~1
INST_BIN="$noask/bin/vgshell" inst "the never-asking mutant updates without a terminal" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin update acme.probe
g -C "$cfg/vgshell/plugins/acme.probe" reset -q --hard HEAD~1
INST_BIN="$noask/bin/vgshell" on_terminal n plugin update acme.probe
check "the never-asking mutant updates on a terminal that answers no" test "$term_status" == 0
g -C "$cfg/vgshell/plugins/acme.probe" reset -q --hard HEAD~1
on_terminal yes plugin update acme.probe
check "an update confirmed on a terminal succeeds" test "$term_status" == 0
check "a confirmed update fast-forwards to the source" test "$(head_of "$cfg/vgshell/plugins/acme.probe")" == "$(head_of "$tmp/src/probe")"

cfg="$tmp/cfg-add"
inst "update --yes fast-forwards a new commit" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin update --yes acme.probe
check "update runs no post-merge hook" test ! -e "$hooks/post-merge.marker"
after="$(head_of "$plugin")"
check "update reports both commits" grep -qx "ok updated=acme.probe from=${before:0:12} to=${after:0:12}" "$tmp/out"
check "update prints the incoming diff" grep -q '^+.*"version": "0.2.0"' "$tmp/out"
check "update leaves the new version installed" json_is "$plugin/manifest.json" 'd["version"] == "0.2.0"'

printf 'local\n' >"$plugin/notes.txt"
inst "update refuses a checkout with an untracked file" "$cfg" "$rt_empty" 1 "" "vgshell: refused: modified=$plugin" plugin update acme.probe
rm -f -- "$plugin/notes.txt"

# A refused update still shows its diff first; its last line ends stdout.
diff_last() { local d; d="$(g -C "$tmp/src/probe" diff "$good" HEAD)" || return 1; printf '%s\n' "${d##*$'\n'}"; }
good="$(head_of "$plugin")"
source_commit probe "$(manifest acme.probe 0.3.0 ', "requires": []')"
inst "update refuses a new manifest the judge refuses" "$cfg" "$rt_empty" 1 "$(diff_last)" "vgshell: refused: manifest=acme.probe rolled-back=${good:0:12}" plugin update --yes acme.probe
check "a refused manifest rolls the checkout back" test "$(head_of "$plugin")" == "$good"
check "a refused manifest leaves the accepted version in place" json_is "$plugin/manifest.json" 'd["version"] == "0.2.0"'
source_commit probe "$(manifest acme.renamed 0.3.0)"
inst "update refuses a new manifest naming another id" "$cfg" "$rt_empty" 1 "$(diff_last)" "vgshell: refused: manifest-id=acme.renamed want=acme.probe rolled-back=${good:0:12}" plugin update --yes acme.probe
check "a renamed id rolls the checkout back" test "$(head_of "$plugin")" == "$good"

# Rewrite the installed commit itself, so the installed head is no ancestor.
g -C "$tmp/src/probe" reset -q --hard "$good"
g -C "$tmp/src/probe" commit -q --amend -m rewritten
g -C "$tmp/src/probe" push -q --force "$tmp/src/probe.git" main
inst "update refuses a source that rewrote its history" "$cfg" "$rt_empty" 1 "" "vgshell: refused: not-fast-forward=acme.probe" plugin update acme.probe
check "a refused rewrite leaves the checkout alone" test "$(head_of "$plugin")" == "$good"

cfg="$tmp/cfg-live"
source_commit probe "$(manifest acme.probe 0.4.0)"
INST_REPLY="ok scan=1" inst "update rescans a running shell" "$cfg" "$rt_live" 0 "shell=rescan-started" "" plugin update --yes acme.probe

# A checkout add did not make: no .git, or a branch with no upstream. Each
# refusal names git's own cause after its key.
cfg="$tmp/cfg-nogit"
inst "add installs a plugin to break" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
rm -rf -- "${cfg:?}/vgshell/plugins/acme.probe/.git"
inst "update refuses a plugin directory that is not a checkout" "$cfg" "$rt_empty" 1 "" "vgshell: refused: not-a-checkout=$cfg/vgshell/plugins/acme.probe" plugin update acme.probe
check "the not-a-checkout refusal carries git's cause" grep -q '^fatal: not a git repository' "$tmp/err"
cfg="$tmp/cfg-noupstream"
inst "add installs a plugin to detach" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin add --yes "$tmp/src/probe.git"
g -C "$cfg/vgshell/plugins/acme.probe" branch --unset-upstream
inst "update refuses a checkout with no upstream" "$cfg" "$rt_empty" 1 "" "vgshell: refused: upstream=missing path=$cfg/vgshell/plugins/acme.probe" plugin update acme.probe
check "the upstream refusal carries git's cause" grep -q '^fatal: no upstream configured' "$tmp/err"

# Remove.
cfg="$tmp/cfg-add"
inst "remove refuses a bundled id" "$cfg" "$rt_empty" 1 "" "vgshell: refused: bundled=vgs.bar" plugin remove vgs.bar
inst "update refuses a bundled id" "$cfg" "$rt_empty" 1 "" "vgshell: refused: bundled=vgs.bar" plugin update vgs.bar
inst "update refuses --yes after the id" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=--yes" plugin update acme.probe --yes
inst "remove refuses an unknown id" "$cfg" "$rt_empty" 1 "" "vgshell: refused: unknown=acme.absent" plugin remove acme.absent
inst "remove refuses a path that leaves the plugin directory" "$cfg" "$rt_empty" 1 "" "vgshell: refused: outside=$cfg/vgshell" plugin remove ..
inst "remove deletes the installed plugin" "$cfg" "$rt_empty" 0 "shell=not-running" "" plugin remove --yes acme.probe
check "remove leaves no plugin directory" test ! -e "$plugin"
cfg="$tmp/cfg-link"; mkdir -p "$cfg/vgshell/plugins" "$tmp/elsewhere/acme.probe"
manifest acme.probe 0.1.0 >"$tmp/elsewhere/acme.probe/manifest.json"
ln -s "$tmp/elsewhere/acme.probe" "$cfg/vgshell/plugins/acme.probe"
inst "remove refuses a symlinked plugin directory" "$cfg" "$rt_empty" 1 "" "vgshell: refused: symlink=$cfg/vgshell/plugins/acme.probe" plugin remove acme.probe
check "a refused symlink leaves its target" test -f "$tmp/elsewhere/acme.probe/manifest.json"
# A plugin present under the user directory but not the way add lands one: a
# directory named differently from its id owns the id and is not installed;
# a directory named for the id whose manifest names another id is refused.
cfg="$tmp/cfg-misnamed"; mkdir -p "$cfg/vgshell/plugins/elsewhere"
manifest acme.probe 0.1.0 >"$cfg/vgshell/plugins/elsewhere/manifest.json"
inst "remove refuses a plugin whose directory is not named for its id" "$cfg" "$rt_empty" 1 "" "vgshell: refused: not-installed=acme.probe owner=$cfg/vgshell/plugins/elsewhere" plugin remove acme.probe
cfg="$tmp/cfg-renamed"; mkdir -p "$cfg/vgshell/plugins/acme.probe"
manifest acme.other 0.1.0 >"$cfg/vgshell/plugins/acme.probe/manifest.json"
inst "remove refuses a directory whose manifest names another id" "$cfg" "$rt_empty" 1 "" "vgshell: refused: manifest-id=acme.other path=$cfg/vgshell/plugins/acme.probe" plugin remove acme.probe
check "a refused id mismatch leaves the directory" test -f "$cfg/vgshell/plugins/acme.probe/manifest.json"
cfg="$tmp/cfg-live"
INST_REPLY="ok scan=1" inst "remove rescans a running shell" "$cfg" "$rt_live" 0 "shell=rescan-started" "" plugin remove --yes acme.probe
INST_REPLY="busy scan=2" inst "add while a scan runs says the rescan is queued" "$cfg" "$rt_live" 0 "shell=rescan-queued" "" plugin add --yes "$tmp/src/probe.git"

# Theme list and apply, against the tree copy theme_tree makes, holding one
# more shipped package. The targets directory beside the shipped packages
# is no package: the exact package rows below list none for it. $stubs'
# commands record a run and exit 1: detection never runs one. No
# application of the host is found, and the tree holds foot alone of the
# shipped targets.
theme_tree foot
for stub in foot vgs-probe-app; do
  printf '#!/bin/sh\n: >"%s/ran-$(basename "$0")"\nexit 1\n' "$tmp" >"$stubs/$stub"
  chmod +x "$stubs/$stub"
done
cfg="$tmp/cfg-theme"; themes="$cfg/vgshell/themes"; file="$cfg/vgshell/theme.json"
theme_pkg "$tree/themes/dusk" '{ "schemaVersion": 1, "name": "dusk", "tokens": { "palette": { "accent": "#111111" } } }'
# Key order and whitespace no serialiser writes, so only a byte copy keeps them.
theme_pkg "$themes/dusk" $'{"tokens" :{"palette":{"accent":"#222222"}},\n\n    "name":"dusk",   "schemaVersion":1}\n\n'
theme_pkg "$themes/nord" '{ "schemaVersion": 1, "name": "nord", "tokens": {} }' "$(slots_json '#010203')"
theme_pkg "$themes/broken" '{ "schemaVersion": 1, "name": "other", "tokens": {} }'
theme_pkg "$themes/vgs" '{ "schemaVersion": 1, "name": "vgs", "tokens": { "palette": { "accent": "#333333" } } }'
# The shipped defaults sort last in every list here, with the table's palette.
vgs_row="theme=vgs source=shipped state=ok current=false palette=background:#000000ff,foreground:#d7d7d9ff,accent:#ff5a36ff,success:#b4c96fff,warning:#ffb000ff,danger:#f43f5eff,info:#74a7f7ff"

tinst "theme list succeeds with no theme file" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "theme list reports an absent theme file as unmodified" has_line "file path=$file state=absent name=- modified=false"
check "an installed package is listed with its resolved palette" has_prefix "theme=dusk source=installed state=ok current=false palette=background:#000000ff,foreground:#d7d7d9ff,accent:#222222ff,"
check "an installed package shadows the shipped package of its name" has_line "theme=dusk source=shipped state=shadowed current=false"
check "a refused package is listed with its reason" has_line "theme=broken source=installed state=refused reason=name-mismatch current=false"
check "an installed vgs is refused for its reserved name" has_line "theme=vgs source=installed state=refused reason=reserved-name current=false"
tinst "theme list --json succeeds" "$cfg" "$rt_empty" 0 "$any_out" "" theme list --json
tail -n 1 "$tmp/out" >"$tmp/list.json"
check "theme list --json carries the same rows" json_is "$tmp/list.json" 'd["file"] == {"path": "'"$file"'", "state": "absent", "name": None, "modified": False} and [(p["name"], p["source"], p["state"], p["reason"]) for p in d["packages"]] == [("broken", "installed", "refused", "name-mismatch"), ("dusk", "installed", "ok", None), ("dusk", "shipped", "shadowed", None), ("nord", "installed", "ok", None), ("vgs", "installed", "refused", "reserved-name"), ("vgs", "shipped", "ok", None)] and d["packages"][1]["palette"]["accent"] == "#222222ff" and d["packages"][2]["palette"] is None and [p["displayName"] for p in d["packages"]] == [None, None, None, None, None, "VGS"]'

tinst "theme apply takes the installed package over the shipped one" "$cfg" "$rt_empty" 0 "ok theme=dusk state=applied shell=applied" "" theme apply dusk
check "apply copies the package's theme.json to the theme file byte for byte" cmp -s "$themes/dusk/theme.json" "$file"
check "apply renders the package's theme.json into the state directory" cmp -s "$themes/dusk/theme.json" "$state/theme/theme.json"
check "a package without terminal.json takes the shipped vgs slots" cmp -s "$repo/themes/vgs/terminal.json" "$state/theme/terminal.json"
check "apply writes theme.name" test "$(cat "$state/theme.name")" == dusk
check "the swap leaves no next-theme/ behind" test ! -e "$state/next-theme"
tinst "theme list after an apply" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "the byte copy reads back as the named package, unmodified" has_line "file path=$file state=loaded name=dusk modified=false"
check "the applied package is the file's named theme" has_prefix "theme=dusk source=installed state=ok current=true "
tinst "applying the file's own package again changes nothing" "$cfg" "$rt_empty" 0 "ok theme=dusk state=unchanged shell=unchanged" "" theme apply dusk
printf '\n' >>"$file"
tinst "theme list after a hand edit" "$cfg" "$rt_empty" 0 "$any_out" "" theme list --json
tail -n 1 "$tmp/out" >"$tmp/list.json"
check "a hand edit of the theme file reports it modified" json_is "$tmp/list.json" 'd["file"]["state"] == "loaded" and d["file"]["name"] == "dusk" and d["file"]["modified"] is True'

tinst "theme apply --json prints the structured result" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply --json nord
check "the passing user apply includes an empty shortfall field" json_is "$tmp/out" 'd == {"state":"applied","shell":"applied","targets":[{"name":"foot","state":"skipped","reason":"not-detected","dropped":[]}],"theme":"nord","displayName":None,"reason":None,"readabilityShortfalls":[]}'
check "a package's own terminal.json is rendered as it is" cmp -s "$themes/nord/terminal.json" "$state/theme/terminal.json"

# A stage a crashed apply left behind is removed, never carried into theme/.
mkdir -p "$state/next-theme"; : >"$state/next-theme/stale"
tinst "theme apply vgs restores the shipped defaults over a reserved installed vgs" "$cfg" "$rt_empty" 0 "ok theme=vgs state=applied shell=applied" "" theme apply vgs
check "apply vgs writes the shipped defaults' bytes" cmp -s "$repo/themes/vgs/theme.json" "$file"
check "apply vgs writes theme.name vgs" test "$(cat "$state/theme.name")" == vgs
check "apply removes a stale next-theme/" test ! -e "$state/next-theme"
check "the state directory's theme/ holds the two rendered files and nothing stale" test "$(find "$state/theme" -mindepth 1 -printf '%f\n' | sort | tr '\n' ' ')" == "terminal.json theme.json "

tinst "theme apply refuses a refused package" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=broken reason=name-mismatch path=$themes/broken" theme apply broken
tinst "theme apply --json prints a refusal's result" "$cfg" "$rt_empty" 1 '{"state":"failed","shell":"unchanged","targets":[],"theme":"broken","reason":"name-mismatch"}' "vgshell: refused: theme=broken reason=name-mismatch path=$themes/broken" theme apply --json broken
tinst "theme apply refuses an unknown name" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=absent reason=unknown" theme apply absent
tinst "theme apply refuses a name that is no directory name" "$cfg" "$rt_empty" 1 "" 'vgshell: refused: theme="../dusk" reason=malformed-name' theme apply ../dusk
check "refused applies leave the theme file alone" cmp -s "$repo/themes/vgs/theme.json" "$file"
tinst "theme apply without a name is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: name=missing" theme apply
tinst "theme apply with a second name is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=nord" theme apply dusk nord
tinst "theme list with an argument is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=dusk" theme list dusk
tinst "an unknown theme subcommand is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: theme-subcommand=frobnicate" theme frobnicate

# The lock: held here the way a concurrent apply holds it.
lockfile="$cfg/vgshell/theme.lock"
check "apply leaves the theme lock file in place" test -f "$lockfile"
exec 7>>"$lockfile"
flock 7
tinst "a concurrent theme apply is refused as busy" "$cfg" "$rt_empty" 75 '{"state":"failed","shell":"unchanged","targets":[],"theme":"dusk","reason":"busy"}' "vgshell: refused: theme=dusk reason=busy" theme apply --json dusk
check "a busy apply leaves the theme file alone" cmp -s "$repo/themes/vgs/theme.json" "$file"
# The must-fail control: a copy of vgshell that never takes the lock applies
# under the held lock.
mutant="$tmp/tree-nolock"; cp -R -- "$tree" "$mutant"
take='flock "$@" -E 75 9 || status=$?'
check "the theme lock is taken once in bin/vgshell" test "$(grep -o -F -- "$take" "$repo/bin/vgshell" | wc -l)" == 1
sed -i "s/$take/true/" "$mutant/bin/vgshell"
check "the lockless mutant differs from bin/vgshell" test "$(cmp -s "$repo/bin/vgshell" "$mutant/bin/vgshell"; echo $?)" == 1
THEME_BIN="$mutant/bin/vgshell" tinst "the lockless mutant applies while the lock is held" "$cfg" "$rt_empty" 0 "ok theme=dusk state=applied shell=applied" "" theme apply dusk
exec 7>&-
cfg_ro="$tmp/cfg-theme-ro"; mkdir -p "$cfg_ro/vgshell"; chmod 500 "$cfg_ro/vgshell"
tinst "theme apply refuses when the lock file cannot be made" "$cfg_ro" "$rt_empty" 1 "" "vgshell: refused: theme=vgs reason=lock-failed path=$cfg_ro/vgshell/theme.lock" theme apply vgs
chmod 700 "$cfg_ro/vgshell"

# The byte copy's must-fail control: a judge copy that re-serialises the
# document reports its own apply as modified.
mutant="$tmp/tree-reserialise"; cp -R -- "$tree" "$mutant"
copy='replaceFile(file.path, row.files.theme, key);'
check "the theme file is written once in bin/vgshell-theme-judge" test "$(grep -o -F -- "$copy" "$repo/bin/vgshell-theme-judge" | wc -l)" == 1
sed -i "s/$copy/replaceFile(file.path, JSON.stringify(JSON.parse(row.files.theme)), key);/" "$mutant/bin/vgshell-theme-judge"
check "the re-serialising mutant differs from bin/vgshell-theme-judge" test "$(cmp -s "$repo/bin/vgshell-theme-judge" "$mutant/bin/vgshell-theme-judge"; echo $?)" == 1
cfg="$tmp/cfg-theme-mutant"; mkdir -p "$cfg/vgshell"; cp -R -- "$themes" "$cfg/vgshell/themes"
THEME_BIN="$mutant/bin/vgshell" tinst "the re-serialising mutant applies" "$cfg" "$rt_empty" 0 "ok theme=dusk state=applied shell=applied" "" theme apply dusk
tinst "theme list after the mutant's apply" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "the re-serialising mutant's apply reads back as modified" has_line "file path=$cfg/vgshell/theme.json state=loaded name=dusk modified=true"

# The file's state, read from disk with the shell's own judge.
cfg="$tmp/cfg-theme-file"; file="$cfg/vgshell/theme.json"; mkdir -p "$cfg/vgshell"
printf '{ "schemaVersion": 1, "name": "mine", "tokens": {} }\n' >"$file"
tinst "theme list with a file no package names" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "a file naming no package is loaded and modified" has_line "file path=$file state=loaded name=mine modified=true"
printf '{ "schemaVersion": 1, "name": "vgs", "tokens": { "palette": { "acent": "#fff" } } }\n' >"$file"
tinst "theme list with a refused file" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "a file the judge refuses is refused and modified" has_line "file path=$file state=refused name=- modified=true"
chmod 000 "$file"
tinst "theme list with an unreadable file" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "an unreadable file is unreadable and not compared" has_line "file path=$file state=unreadable name=- modified=null"
chmod 600 "$file"

# An installed vgs whose files cannot be read is still refused for its
# name, so it never hides the shipped defaults or their terminal slots.
cfg="$tmp/cfg-theme-locked"; themes="$cfg/vgshell/themes"; file="$cfg/vgshell/theme.json"
theme_pkg "$themes/vgs" '{ "schemaVersion": 1, "name": "vgs", "tokens": {} }'
theme_pkg "$themes/plain" '{ "schemaVersion": 1, "name": "plain", "tokens": {} }'
chmod 000 "$themes/vgs/theme.json"
tinst "theme list with an unreadable installed vgs" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "an unreadable installed vgs is refused for its reserved name" has_line "theme=vgs source=installed state=refused reason=reserved-name current=false"
tinst "theme apply plain beside an unreadable installed vgs" "$cfg" "$rt_empty" 0 "ok theme=plain state=applied shell=applied" "" theme apply plain
check "a package without terminal.json takes the shipped vgs slots beside an unreadable installed vgs" cmp -s "$repo/themes/vgs/terminal.json" "$state/theme/terminal.json"
tinst "theme apply vgs beside an unreadable installed vgs" "$cfg" "$rt_empty" 0 "ok theme=vgs state=applied shell=applied" "" theme apply vgs
check "apply vgs beside an unreadable installed vgs writes the shipped defaults' bytes" cmp -s "$repo/themes/vgs/theme.json" "$file"
chmod 600 "$themes/vgs/theme.json"

# A state directory apply cannot write refuses with the structured result
# and the keyed line, never an fs exception from the stage's cleanup. foot is
# disabled, so no carried file is read from theme/ before the stage.
printf '{ "disabledTargets": ["foot"] }\n' >"$cfg/vgshell/shell.json"
chmod 500 "$state"
tinst "theme apply --json refuses a state directory it cannot write" "$cfg" "$rt_empty" 1 '{"state":"failed","shell":"unchanged","targets":[],"theme":"plain","reason":"unwritable"}' "vgshell: refused: theme=plain reason=unwritable path=$state/next-theme error=EACCES" theme apply --json plain
chmod 700 "$state"
check "the unwritable refusal is its one stderr line" test "$(wc -l <"$tmp/err")" == 1
check "an unwritable state directory leaves the theme file alone" cmp -s "$repo/themes/vgs/theme.json" "$file"
# An undetected foot carries what it landed before, so a theme/ that cannot
# be listed refuses the apply before anything moves.
printf '{}\n' >"$cfg/vgshell/shell.json"
chmod 000 "$state/theme"
tinst "theme apply --json refuses a theme/ it cannot list for a carried target" "$cfg" "$rt_empty" 1 '{"state":"failed","shell":"unchanged","targets":[],"theme":"plain","reason":"unreadable"}' "vgshell: refused: theme=plain reason=unreadable path=$state/theme error=EACCES" theme apply --json plain
chmod 700 "$state/theme"

# Theme add, update and remove, from local bare repositories as the plugin
# rows install, against the tree copy, whose shipped `dusk` an installed
# package can shadow. The fixture home's hooks stay live.
unstaged() { test -z "$(find "$1/vgshell" -maxdepth 1 -name '.vgshell-theme-add.*' -print)"; }
src="$tmp/tsrc"
theme_source moss "$(doc moss)"
theme_source dusk "$(doc dusk '{ "palette": { "accent": "#444444" } }')"
theme_source fern "$(doc fern)"
theme_source faint "$(doc faint '{ "color": { "textFaint": "#000000" } }')"
theme_source slotty "$(doc slotty)" "$(slots_json '#nothex')"
theme_source reserved "$(doc vgs)"
theme_source targets "$(doc targets)"
theme_source catalog "$(doc catalog)"
theme_source spaced "$(doc 'My Theme')"
theme_source typo "$(doc typo '{ "palette": { "acent": "#ffffff" } }')"
theme_source bare ""

cfg="$tmp/cfg-theme-add"; themes="$cfg/vgshell/themes"; moss="$themes/moss"
tinst "theme add installs a package under its document's name" "$cfg" "$rt_empty" 0 "ok added=moss path=$moss" "" theme add "$src/moss.git"
check "theme add runs no post-checkout hook" test ! -e "$hooks/post-checkout.marker"
check "theme add lands the package's files" cmp -s "$src/moss/theme.json" "$moss/theme.json"
check "theme add leaves no staging directory" unstaged "$cfg"
tinst "theme list after an add" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "the added package is listed as installed and accepted" has_prefix "theme=moss source=installed state=ok current=false "
tinst "theme add of a shipped package's name shadows it" "$cfg" "$rt_empty" 0 "ok added=dusk path=$themes/dusk shadows=$tree/themes/dusk" "" theme add "$src/dusk.git"
tinst "theme list after a shadowing add" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "the shipped package an add shadows is listed shadowed" has_line "theme=dusk source=shipped state=shadowed current=false"
tinst "theme add refuses a name an installed package holds" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=moss reason=exists path=$moss" theme add "$src/moss.git"
check "a refused occupied name leaves no staging directory" unstaged "$cfg"

# Every refusal before landing leaves no staging directory and no package.
cfg="$tmp/cfg-theme-refused"
while IFS='|' read -r name source want; do
  tinst "theme add refuses $name" "$cfg" "$rt_empty" 1 "" "vgshell: refused: $want" theme add "$src/$source" </dev/null
  check "theme add of $name leaves nothing behind" test -z "$(find "$cfg/vgshell" -mindepth 1 -maxdepth 2 \( -name '.vgshell-theme-add.*' -o -path "$cfg/vgshell/themes/*" \) -print)"
done <<EOF
a package the judge refuses|slotty.git|package=$src/slotty.git reason=terminal-colour token=terminal.color0 value="#nothex"
a document the judge refuses|typo.git|package=$src/typo.git reason=unknown-token token=palette.acent
the reserved name vgs|reserved.git|package=$src/reserved.git reason=reserved-name name=vgs
the targets directory's name|targets.git|package=$src/targets.git reason=reserved-name name=targets
the catalog directory's name|catalog.git|package=$src/catalog.git reason=reserved-name name=catalog
a document name that is no directory name|spaced.git|package=$src/spaced.git reason=package-name got="My Theme"
a source without theme.json|bare.git|package=$src/bare.git reason=absent file=theme.json
an unreachable source|absent.git|clone=$src/absent.git
EOF
tinst "theme add without a url is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: url=missing" theme add
tinst "theme add with a second url is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: argument=x" theme add "$src/fern.git" x
tinst "theme add --json accepts a passing user theme" "$cfg" "$rt_empty" 0 "$any_out" "" theme add --json "$src/fern.git"
check "add prints one successful verdict with no shortfall" json_is "$tmp/out" 'd["state"] == "ok" and d["theme"] == "fern" and d["reason"] is None and d["readabilityShortfalls"] == []'

# With no shell, the terminal still names the weak text and the operation
# succeeds. A failed completion IPC is silent and preserves that success.
readability_cfg="$tmp/cfg-theme-readability"
terminal_readability() {
  python3 - "$tmp/out" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text()
rows = [line for line in text.splitlines() if "Faint text" in line]
readings = [re.fullmatch(r"Faint text on (.+): contrast (\d+\.\d{2}):1, needs 4\.5:1\.", row) for row in rows]
surfaces = [reading.group(1) for reading in readings if reading is not None]
sys.exit(0 if text.splitlines().count("faint: some text may be hard to read") == 1
         and all(readings) and surfaces == ["the main background", "panel backgrounds", "raised panel backgrounds", "inset panel backgrounds"]
         and rows[0] == "Faint text on the main background: contrast 1.00:1, needs 4.5:1."
         and all(1 <= float(reading.group(2)) < 4.5 for reading in readings) else 1)
PY
}
tinst "a faint user theme adds with no shell" "$readability_cfg" "$rt_empty" 0 "$any_out" "" theme add "$src/faint.git"
check "the add terminal names the faint text and ratio in user words" terminal_readability
check "the add keeps the faint user's bytes" cmp -s "$src/faint/theme.json" "$readability_cfg/vgshell/themes/faint/theme.json"
tinst "a faint user theme applies with no shell" "$readability_cfg" "$rt_empty" 0 "$any_out" "" theme apply faint
check "the apply terminal names the faint text and ratio in user words" terminal_readability
check "the apply keeps the faint user's bytes" cmp -s "$src/faint/theme.json" "$readability_cfg/vgshell/theme.json"
inst_env=(STUB_STATUS=1 STUB_STDERR=failed-completion)
THEME_PATH="$tmp:$theme_path" tinst "a failed completion IPC keeps the applied theme successful" "$readability_cfg" "$rt_live" 0 "$any_out" "" theme apply faint
check "the failed IPC sent a completion through the existing shell target" grep -q 'call shell themeCompleted apply ' "$tmp/args"
check "a failed completion IPC prints no diagnostic on success" test ! -s "$tmp/err"
inst_env=()

# Update against the package the first add row installed.
cfg="$tmp/cfg-theme-add"
tinst "theme update with nothing new is up to date" "$cfg" "$rt_empty" 0 "ok up-to-date=moss" "" theme update moss

# No git call inherits the theme lock's descriptor, since a gc git detaches
# would hold the lock after vgshell exits. A git first on PATH that records
# whether descriptor 9 is open stands in for that gc; the must-fail control
# is a vgshell copy whose git calls keep the descriptor.
spy="$tmp/git-spy"; mkdir -p "$spy"
real_git="$(command -v git)" || { fail "git resolves on PATH"; real_git=git; }
printf '#!/bin/sh\n: >"%s/ran"\n[ -e /proc/self/fd/9 ] && : >"%s/fd9-open"\nexec "%s" "$@"\n' "$spy" "$spy" "$real_git" >"$spy/git"
chmod +x "$spy/git"
spied_update() { # VGSHELL
  rm -f -- "$spy/ran" "$spy/fd9-open"
  "${base_env[@]}" PATH="$spy:$tmp:$(dirname -- "$node_bin"):$PATH" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty" "$1" theme update moss >/dev/null 2>&1
}
closing='"$@" 9>&-; }'
check "git calls close the lock descriptor once in bin/vgshell" test "$(grep -o -F -- "$closing" "$repo/bin/vgshell" | wc -l)" == 1
check "a spied update succeeds" spied_update "$tree/bin/vgshell"
check "the spied update ran git through the spy" test -e "$spy/ran"
check "no git call of an update holds descriptor 9" test ! -e "$spy/fd9-open"
mutant="$tmp/tree-git-keeps-lock"; cp -R -- "$tree" "$mutant"
sed -i "s/ 9>&-; }/; }/" "$mutant/bin/vgshell"
check "the descriptor-keeping mutant differs from bin/vgshell" test "$(cmp -s "$repo/bin/vgshell" "$mutant/bin/vgshell"; echo $?)" == 1
spied_update "$mutant/bin/vgshell" || true
check "the descriptor-keeping mutant's git holds descriptor 9" test -e "$spy/fd9-open"
before="$(head_of "$moss")"
theme_commit moss theme.json "$(doc moss '{ "palette": { "accent": "#123456" } }')"
after="$(head_of "$src/moss")"
tinst "theme update without a terminal refuses after the diff" "$cfg" "$rt_empty" 1 "$any_out" "vgshell: refused: no-terminal=moss" theme update moss
check "an unconfirmed theme update leaves the checkout at its commit" test "$(head_of "$moss")" == "$before"
tinst "theme update --yes fast-forwards a new commit" "$cfg" "$rt_empty" 0 "ok follow=none theme=- state=unchanged" "" theme update --yes moss
check "theme update reports both commits" has_line "ok updated=moss from=${before:0:12} to=${after:0:12}"
check "theme update runs no post-merge hook" test ! -e "$hooks/post-merge.marker"
check "theme update prints the incoming diff" grep -q '^+.*#123456' "$tmp/out"
check "theme update leaves the new version installed" cmp -s "$src/moss/theme.json" "$moss/theme.json"

printf 'local\n' >"$moss/notes.txt"
tinst "theme update refuses a checkout with an untracked file" "$cfg" "$rt_empty" 1 "" "vgshell: refused: modified=$moss" theme update moss
rm -f -- "$moss/notes.txt"
good="$(head_of "$moss")"
theme_commit moss terminal.json "$(slots_json '#nothex')"
tinst "theme update refuses a new version the judge refuses" "$cfg" "$rt_empty" 1 "$any_out" "vgshell: refused: theme=moss reason=terminal-colour token=terminal.color0 value=\"#nothex\" rolled-back=${good:0:12}" theme update --yes moss
check "a refused version rolls the checkout back" test "$(head_of "$moss")" == "$good"
check "a refused version leaves no file of it" test ! -e "$moss/terminal.json"
theme_commit moss terminal.json "$(slots_json '#010203')"
theme_commit moss theme.json "$(doc renamed)"
tinst "theme update refuses a new version naming another package" "$cfg" "$rt_empty" 1 "$any_out" "vgshell: refused: theme=moss reason=name-mismatch directory=moss document=renamed rolled-back=${good:0:12}" theme update --yes moss
check "a renamed package rolls the checkout back" test "$(head_of "$moss")" == "$good"
g -C "$src/moss" reset -q --hard "$good"
g -C "$src/moss" commit -q --amend -m rewritten
g -C "$src/moss" push -q --force "$src/moss.git" main
tinst "theme update refuses a source that rewrote its history" "$cfg" "$rt_empty" 1 "" "vgshell: refused: not-fast-forward=moss" theme update moss
check "a refused rewrite leaves the checkout alone" test "$(head_of "$moss")" == "$good"

tinst "theme update refuses a shipped package" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=vgs reason=shipped path=$tree/themes/vgs" theme update vgs
tinst "theme update refuses an unknown name" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=absent reason=unknown" theme update absent
tinst "theme update refuses a name that is no directory name" "$cfg" "$rt_empty" 1 "" 'vgshell: refused: theme="../moss" reason=malformed-name' theme update ../moss
tinst "theme update refuses the targets directory" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=targets reason=reserved-name" theme update targets
tinst "theme update refuses the catalog directory" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=catalog reason=reserved-name" theme update catalog
# The must-fail control: a judge copy that reserves only targets takes the
# catalog for an unknown package.
judge_control catalog-unreserved 'if (logic.RESERVED_DIRECTORIES.includes(name)) refuse(' 'if (name === TARGETS) refuse('
tinst "the catalog-unreserved mutant does not refuse the catalog as reserved" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=catalog reason=unknown" theme update catalog
unset THEME_BIN
tinst "theme update without a name is exit 2" "$cfg" "$rt_empty" 2 "" "vgshell: refused: name=missing" theme update

# The lock, held the way a running apply holds it: add, update and remove
# add and remove refuse at once; update refuses past its wait bound.
exec 7>>"$cfg/vgshell/theme.lock"
flock 7
tinst "theme add while the theme lock is held is refused as busy" "$cfg" "$rt_empty" 75 "" "vgshell: refused: theme=fern reason=busy" theme add "$src/fern.git"
check "a busy add lands nothing" test ! -e "$themes/fern"
check "a busy add leaves no staging directory" unstaged "$cfg"
tree_control update-wait-bound bin/vgshell 'theme_lock_wait_s=10' 'theme_lock_wait_s=1'
tinst "theme update past the lock wait bound is refused as busy" "$cfg" "$rt_empty" 75 "" "vgshell: refused: theme=moss reason=busy" theme update moss
unset THEME_BIN
tinst "theme remove while the theme lock is held is refused as busy" "$cfg" "$rt_empty" 75 "" "vgshell: refused: theme=moss reason=busy" theme remove moss
check "a busy remove leaves the package" test -f "$moss/theme.json"
# The must-fail control: a copy of vgshell whose install verbs never take the
# lock removes the package under the held lock.
mutant="$tmp/tree-install-nolock"; cp -R -- "$tree" "$mutant"
take='flock "${@:2}" -E 75 9 || rc=$?'
check "the install verbs take the theme lock once in bin/vgshell" test "$(grep -o -F -- "$take" "$repo/bin/vgshell" | wc -l)" == 1
sed -i "s/$take/true/" "$mutant/bin/vgshell"
check "the install lockless mutant differs from bin/vgshell" test "$(cmp -s "$repo/bin/vgshell" "$mutant/bin/vgshell"; echo $?)" == 1
cfg_mutant="$tmp/cfg-theme-install-mutant"; mkdir -p "$cfg_mutant/vgshell"; cp -R -- "$themes" "$cfg_mutant/vgshell/themes"
exec 6>>"$cfg_mutant/vgshell/theme.lock"
flock 6
THEME_BIN="$mutant/bin/vgshell" tinst "the install lockless mutant removes under the held lock" "$cfg_mutant" "$rt_empty" 0 "ok removed=moss" "" theme remove moss
exec 6>&-
exec 7>&-

# Remove.
cfg_link="$tmp/cfg-theme-link"; mkdir -p "$cfg_link/vgshell/themes" "$tmp/elsewhere-theme/moss"
doc moss >"$tmp/elsewhere-theme/moss/theme.json"
ln -s "$tmp/elsewhere-theme/moss" "$cfg_link/vgshell/themes/moss"
: >"$cfg_link/vgshell/themes/plain-file"
tinst "theme remove refuses a symlinked package directory" "$cfg_link" "$rt_empty" 1 "" "vgshell: refused: theme=moss reason=symlink path=$cfg_link/vgshell/themes/moss" theme remove moss
check "a refused symlink leaves its target" test -f "$tmp/elsewhere-theme/moss/theme.json"
tinst "theme remove refuses a file that is no package directory" "$cfg_link" "$rt_empty" 1 "" "vgshell: refused: theme=plain-file reason=not-a-directory path=$cfg_link/vgshell/themes/plain-file" theme remove plain-file
tinst "theme remove refuses a shipped package" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=vgs reason=shipped path=$tree/themes/vgs" theme remove vgs
tinst "theme remove deletes a shadowing package" "$cfg" "$rt_empty" 0 "ok removed=dusk" "" theme remove dusk
tinst "theme list after removing a shadowing package" "$cfg" "$rt_empty" 0 "$vgs_row" "" theme list
check "removing a shadowing package uncovers the shipped one" has_prefix "theme=dusk source=shipped state=ok current=false "
theme_pkg "$themes/vgs" "$(doc vgs)"
tinst "theme remove deletes an installed vgs, which hides nothing" "$cfg" "$rt_empty" 0 "ok removed=vgs" "" theme remove vgs
check "removing an installed vgs leaves the shipped defaults" test -f "$tree/themes/vgs/theme.json" -a ! -e "$themes/vgs"
tinst "theme remove deletes the installed package" "$cfg" "$rt_empty" 0 "ok removed=moss" "" theme remove moss
check "theme remove leaves no package directory" test ! -e "$moss"
tinst "theme remove refuses a removed package as unknown" "$cfg" "$rt_empty" 1 "" "vgshell: refused: theme=moss reason=unknown" theme remove moss

# Targets in the apply: the shipped foot target, detected, and fixture
# targets beside it in the tree copy. `fails` names no token, `off` is
# listed in disabledTargets and `probe` wires a file it never creates.
# `dusk` has no terminal.json, so every slot is the shipped vgs slot: color1 is #f43f5e.
cfg="$tmp/cfg-targets"; file="$cfg/vgshell/theme.json"; live="$state/theme"
mkdir -p "$cfg/vgshell"; cp -R -- "$tmp/cfg-theme/vgshell/themes" "$cfg/vgshell/themes"
printf '{ "disabledTargets": ["off"] }\n' >"$cfg/vgshell/shell.json"
target_dir probe "$(target_json probe hex8 '["vgs-probe-app"]' 'source = @{state}/probe.conf' false)" $'accent=@{palette.accent} slot1=@{terminal.color1}\n'
target_dir fails "$(target_json fails hex6 '[]' 'include=@{state}/fails.conf' true)" 'x=@{palette.nope}'
target_dir off "$(target_json off hex6 '[]' 'include=@{state}/off.conf' true)" 'x=@{palette.accent}'
with_stubs="$stubs:$theme_path"
foot_line="include=$live/foot.ini"

THEME_PATH="$with_stubs" tinst "an apply a target fails in is partial with exit 3" "$cfg" "$rt_empty" 3 "$any_out" 'vgshell: refused: target=fails reason=placeholder template=fails.conf placeholder="palette.nope"' theme apply --json dusk
check "the successful apply preserves its target verdicts and adds advice" json_is "$tmp/out" '{k:v for k,v in d.items() if k != "readabilityShortfalls"} == {"state":"partial","shell":"applied","targets":[{"name":"fails","state":"failed","reason":"placeholder","dropped":[]},{"name":"foot","state":"written","reason":None,"dropped":[]},{"name":"off","state":"skipped","reason":"disabled","dropped":[]},{"name":"probe","state":"skipped","reason":"wiring-file-absent","dropped":[]}],"theme":"dusk","displayName":None,"reason":None} and isinstance(d["readabilityShortfalls"], list)'
check "the partial apply's shell took the theme" cmp -s "$cfg/vgshell/themes/dusk/theme.json" "$file"
check "foot's file lands in the state directory with the hex6 encoder" grep -qxF 'urls=222222' "$live/foot.ini"
check "foot's file takes the shipped slots" grep -qxF 'regular1=f43f5e' "$live/foot.ini"
check "only the landed target's file is in theme/" test "$(find "$live" -mindepth 1 -printf '%f\n' | sort | tr '\n' ' ')" == "foot.ini terminal.json theme.json "
check "an absent foot.ini is created holding the include line" test "$(cat "$cfg/foot/foot.ini")" == "$foot_line"
check "a failed, disabled or unwired target writes no application file" test ! -e "$cfg/fails" -a ! -e "$cfg/off" -a ! -e "$cfg/probe"

# A dotfile manager's link: the configuration file is a symlink into another
# tree, and the edit goes through it.
mkdir -p "$tmp/dotfiles" "$cfg/probe"
printf '[general]\nx=1\n' >"$tmp/dotfiles/probe.conf"; chmod 640 "$tmp/dotfiles/probe.conf"
ln -s -- "$tmp/dotfiles/probe.conf" "$cfg/probe/probe.conf"
rm -r -- "$tree/themes/targets/fails"
THEME_PATH="$with_stubs" tinst "a wired probe lands and unchanged foot bytes stay unchanged" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply --json dusk
check "the successful apply preserves its target verdicts and adds advice" json_is "$tmp/out" '{k:v for k,v in d.items() if k != "readabilityShortfalls"} == {"state":"applied","shell":"unchanged","targets":[{"name":"foot","state":"unchanged","reason":None,"dropped":[]},{"name":"off","state":"skipped","reason":"disabled","dropped":[]},{"name":"probe","state":"written","reason":None,"dropped":[]}],"theme":"dusk","displayName":None,"reason":None} and isinstance(d["readabilityShortfalls"], list)'
check "the probe's file is rendered with the hex8 encoder" test "$(cat "$live/probe.conf")" == "accent=222222ff slot1=f43f5eff"
check "the wiring edits a symlinked file through its link" test -L "$cfg/probe/probe.conf"
check "the include line goes first and the file's own text is kept" test "$(cat "$tmp/dotfiles/probe.conf")" == "source = $live/probe.conf"$'\n[general]\nx=1'
check "the edited file keeps its mode" test "$(stat -c %a "$tmp/dotfiles/probe.conf")" == 640

# A hand edit that drops the include line is repaired though no byte of the
# theme changed.
printf '[main]\nfont=x\n' >"$cfg/foot/foot.ini"
THEME_PATH="$with_stubs" tinst "an apply with unchanged bytes is unchanged" "$cfg" "$rt_empty" 0 "ok theme=dusk state=unchanged shell=unchanged" "" theme apply dusk
check "text mode prints one line per target" has_line "target=foot state=unchanged"
check "the wiring is asserted on unchanged bytes" test "$(cat "$cfg/foot/foot.ini")" == "$foot_line"$'\n[main]\nfont=x'
THEME_PATH="$with_stubs" tinst "a wired file is not written again" "$cfg" "$rt_empty" 0 "ok theme=dusk state=unchanged shell=unchanged" "" theme apply dusk
check "the include line is kept once" test "$(grep -cxF -- "$foot_line" "$cfg/foot/foot.ini")" == 1
check "detection never ran a detected command" test -z "$(find "$tmp" -maxdepth 1 -name 'ran-*' -print)"

printf '{ "disabledTargets": "off" }\n' >"$cfg/vgshell/shell.json"
tinst "a user file the config judge refuses refuses the apply" "$cfg" "$rt_empty" 1 '{"state":"failed","shell":"unchanged","targets":[],"theme":"dusk","reason":"malformed"}' "vgshell: refused: theme=dusk reason=malformed path=$cfg/vgshell/shell.json error=disabledTargets must be a list" theme apply --json dusk
inst "plugin add refuses the same malformed user file" "$cfg" "$rt_empty" 1 "" "vgshell: refused: user-config=malformed path=$cfg/vgshell/shell.json error=disabledTargets must be a list" plugin add --yes "$tmp/src/probe.git"
printf '{ "disabledTargets": ["off"] }\n' >"$cfg/vgshell/shell.json"

# Must-fail controls: a copy of the shared file helper, bin/lib/judge-files.js,
# that replaces the symlink instead of the file it names, and a judge copy
# that wires written targets only.
ln -sfn -- "$tmp/dotfiles/probe.conf" "$cfg/probe/probe.conf"
tree_control symlink bin/lib/judge-files.js 'real = fs.realpathSync(file);' 'real = file;'
printf 'x=1\n' >"$tmp/dotfiles/probe.conf"
THEME_PATH="$with_stubs" tinst "the symlink-replacing mutant applies" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply dusk
check "the symlink-replacing mutant breaks the link" test ! -L "$cfg/probe/probe.conf"
printf '[main]\n' >"$cfg/foot/foot.ini"
judge_control written-only 'entry.state === "written" || entry.state === "unchanged" ? wire(' 'entry.state === "written" ? wire('
THEME_PATH="$with_stubs" tinst "the written-only mutant applies unchanged bytes" "$cfg" "$rt_empty" 0 "ok theme=dusk state=unchanged shell=unchanged" "" theme apply dusk
check "the written-only mutant leaves the dropped include line out" test "$(cat "$cfg/foot/foot.ini")" == "[main]"
unset THEME_BIN

# A landed target that then fails to render carries the file it landed, so
# its include line keeps naming a file; the apply is partial. nord's accent
# differs from dusk's, so a render would have changed the bytes.
probe_template=$'accent=@{palette.accent} slot1=@{terminal.color1}\n'
probe_error='vgshell: refused: target=probe reason=placeholder template=probe.conf placeholder="palette.nope"'
cp -- "$live/probe.conf" "$tmp/probe-landed"
printf 'x=@{palette.nope}' >"$tree/themes/targets/probe/probe.conf"
THEME_PATH="$with_stubs" tinst "a landed target that fails to render is partial" "$cfg" "$rt_empty" 3 "$any_out" "$probe_error" theme apply --json nord
tail -n 1 "$tmp/out" >"$tmp/apply.json"
check "the failing target is failed beside a written foot" json_is "$tmp/apply.json" 'd["state"] == "partial" and [(t["name"], t["state"], t["reason"]) for t in d["targets"]] == [("foot", "written", None), ("off", "skipped", "disabled"), ("probe", "failed", "placeholder")]'
check "the failing target's landed file is carried into theme/ byte for byte" cmp -s "$tmp/probe-landed" "$live/probe.conf"
check "the failing target's include line stays" grep -qxF "source = $live/probe.conf" "$cfg/probe/probe.conf"
# The must-fail control: a judge copy that carries nothing drops the file.
judge_control no-carry 'return Object.assign({}, entry, { files: landedFiles(live, entry.name, key) });' 'return entry;'
THEME_PATH="$with_stubs" tinst "the no-carry mutant applies" "$cfg" "$rt_empty" 3 "$any_out" "$probe_error" theme apply dusk
check "the no-carry mutant drops the failing target's landed file" test ! -e "$live/probe.conf"
unset THEME_BIN
printf '%s' "$probe_template" >"$tree/themes/targets/probe/probe.conf"

# A target disabled after it landed: its include line leaves the file in
# place, through a symlink with its mode, the rest kept byte for byte, and
# its file leaves theme/.
printf '# mine\n[main]\nfont=x' >"$tmp/dotfiles/foot.ini"; chmod 640 "$tmp/dotfiles/foot.ini"
cp -- "$tmp/dotfiles/foot.ini" "$tmp/foot-own"
ln -sfn -- "$tmp/dotfiles/foot.ini" "$cfg/foot/foot.ini"
disable_foot() { printf '{ "disabledTargets": [%s] }\n' "$1" >"$cfg/vgshell/shell.json"; }
THEME_PATH="$with_stubs" tinst "foot lands through a symlinked foot.ini" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply nord
check "the symlinked foot.ini takes the include line first" test "$(head -n 1 "$tmp/dotfiles/foot.ini")" == "$foot_line"
disable_foot '"off", "foot"'
THEME_PATH="$with_stubs" tinst "an apply with foot disabled after it landed" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply --json dusk
tail -n 1 "$tmp/out" >"$tmp/apply.json"
check "the disabled foot is skipped" json_is "$tmp/apply.json" '[t for t in d["targets"] if t["name"] == "foot"] == [{"name": "foot", "state": "skipped", "reason": "disabled", "dropped": []}]'
check "disabling foot removes its include line and keeps the rest byte for byte" cmp -s "$tmp/foot-own" "$tmp/dotfiles/foot.ini"
check "the unwired foot.ini stays a symlink" test -L "$cfg/foot/foot.ini"
check "the unwired foot.ini keeps its mode" test "$(stat -c %a "$tmp/dotfiles/foot.ini")" == 640
check "a disabled foot's file leaves theme/" test ! -e "$live/foot.ini"
# A removal that cannot be written keeps the line and carries the file.
disable_foot '"off"'
THEME_PATH="$with_stubs" tinst "foot lands again once enabled" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply nord
cp -- "$live/foot.ini" "$tmp/foot-landed"
disable_foot '"off", "foot"'
chmod 500 "$tmp/dotfiles"
THEME_PATH="$with_stubs" tinst "an unwritable removal fails the disabled target" "$cfg" "$rt_empty" 3 "$any_out" "vgshell: refused: target=foot reason=unwritable path=$tmp/dotfiles/foot.ini error=EACCES" theme apply --json dusk
chmod 700 "$tmp/dotfiles"
tail -n 1 "$tmp/out" >"$tmp/apply.json"
check "the unremoved target is failed unwritable" json_is "$tmp/apply.json" 'd["state"] == "partial" and [t for t in d["targets"] if t["name"] == "foot"] == [{"name": "foot", "state": "failed", "reason": "unwritable", "dropped": []}]'
check "an unremoved include line keeps its file in theme/" cmp -s "$tmp/foot-landed" "$live/foot.ini"
check "an unremoved include line stays" grep -qxF -- "$foot_line" "$tmp/dotfiles/foot.ini"
# The must-fail control: a judge copy that never removes the line leaves it
# naming the file the swap drops.
judge_control keeps-line 'editWiring(name, target, configHome, live, render.unwiredText)' 'null'
THEME_PATH="$with_stubs" tinst "the line-keeping mutant applies" "$cfg" "$rt_empty" 0 "$any_out" "" theme apply nord
check "the line-keeping mutant leaves the include line" grep -qxF -- "$foot_line" "$tmp/dotfiles/foot.ini"
check "the line-keeping mutant's line names a dropped file" test ! -e "$live/foot.ini"
unset THEME_BIN
disable_foot '"off"'

help_capture() { # BIN [ARGS...]
  local bin="$1"
  shift
  set +e
  help_out="$("${base_env[@]}" XDG_RUNTIME_DIR="$rt_empty" "$bin" "$@" 2>"$tmp/help-err")"
  help_status=$?
  set -e
  printf '%s\n' "$help_out" >"$tmp/help-out"
}

help_err_lines() { awk 'END { print NR }' "$tmp/help-err"; }
help_out_lines() { awk 'END { print NR }' "$tmp/help-out"; }
help_lines_fit() { awk 'length > 80 { exit 1 } END { exit NR <= 23 ? 0 : 1 }' "$tmp/help-out"; }

help_dispatch_commands() { # BIN
  awk '
    /^case "\$cmd" in$/ { in_case = 1; next }
    in_case && /^esac$/ { exit }
    in_case && /^  [^[:space:]#][^)]*\)/ {
      label = $0
      sub(/^  /, "", label)
      sub(/\).*/, "", label)
      n = split(label, parts, /\|/)
      for (i = 1; i <= n; i++) {
        if (parts[i] !~ /^-/ && parts[i] != "\"\"" && parts[i] != "*" && parts[i] != "help") {
          print parts[i]
        }
      }
    }
  ' "$1" | awk '!seen[$0]++'
}

help_row_names() { # OUT_FILE
  awk '/^  [^ ]/ { print $1 }' "$1"
}

help_other_commands() { # OUT_FILE
  awk '
    /^Other commands: / {
      sub(/^Other commands: /, "")
      gsub(/,/, "")
      for (i = 1; i <= NF; i++) print $i
    }
  ' "$1"
}

help_main_screen_fits() { # BIN
  help_capture "$1" || return 1
  [[ $help_status == 0 && ! -s $tmp/help-err ]] || return 1
  help_lines_fit
}

help_main_names_present() { # BIN
  local bin="$1" name rows
  help_capture "$bin" || return 1
  rows="$(help_row_names "$tmp/help-out")"
  for name in start run restart plugin theme doctor self reset lock pkg sudo system hypr tui; do
    grep -qxF -- "$name" <<<"$rows" || return 1
  done
}

help_inventory_covers_dispatch() { # BIN
  local bin="$1" command commands listed
  help_capture "$bin" || return 1
  commands="$(help_dispatch_commands "$bin")"
  [[ $(grep -c . <<<"$commands") -ge 13 ]] || return 1
  listed="$( { help_row_names "$tmp/help-out"; help_other_commands "$tmp/help-out"; } | awk '!seen[$0]++' )"
  while IFS= read -r command; do
    [[ -n $command ]] || continue
    grep -qxF -- "$command" <<<"$listed" || return 1
  done <<<"$commands"
}

help_entrypoints_match_main() { # BIN
  local bin="$1" main screen args
  help_capture "$bin" || return 1
  [[ $help_status == 0 && ! -s $tmp/help-err ]] || return 1
  main="$help_out"
  for args in "--help" "-h" "help"; do
    # shellcheck disable=SC2086
    help_capture "$bin" $args || return 1
    [[ $help_status == 0 && ! -s $tmp/help-err && $help_out == "$main" ]] || return 1
  done
}

help_per_command_blocks() { # BIN
  local bin="$1" main commands command command_help
  help_capture "$bin" || return 1
  main="$help_out"
  commands="$(help_dispatch_commands "$bin")"
  while IFS= read -r command; do
    [[ -n $command ]] || continue
    help_capture "$bin" "$command" --help || return 1
    [[ $help_status == 0 && ! -s $tmp/help-err ]] || return 1
    help_lines_fit || return 1
    [[ $help_out != "$main" && $help_out == *"vgshell $command"* ]] || return 1
    command_help="$help_out"
    help_capture "$bin" help "$command" || return 1
    [[ $help_status == 0 && ! -s $tmp/help-err && $help_out == "$command_help" ]] || return 1
  done <<<"$commands"
}

vgshell_help_contract() { # BIN
  help_main_screen_fits "$1" &&
    help_main_names_present "$1" &&
    help_inventory_covers_dispatch "$1" &&
    help_entrypoints_match_main "$1" &&
    help_per_command_blocks "$1"
}

help_copy_with() { # NAME NEEDLE REPLACEMENT
  local tree="$tmp/help-ctl/$1"
  mkdir -p "$tree/bin"
  copy_with "help-$1" "$repo/bin/vgshell" "$2" "$3"
  cp -- "$copy" "$tree/bin/vgshell"
  chmod +x "$tree/bin/vgshell"
  ln -s -- "$repo/bin/lib" "$tree/bin/lib"
  vgshell_copy_loads "$tree/bin/vgshell" || { echo "test-vgshell: control=$1 copy=not-loadable" >&2; exit 1; }
  control_bin="$tree/bin/vgshell"
}

help_copy_line_with() { # NAME LINE REPLACEMENT
  local tree="$tmp/help-ctl/$1" count
  mkdir -p "$tree/bin" "$tmp/copies"
  count="$(LINE="$2" python3 - "$repo/bin/vgshell" <<'PY'
import os, sys
line = os.environ["LINE"]
print(sum(1 for candidate in open(sys.argv[1]).read().splitlines() if candidate == line))
PY
)"
  [[ $count == 1 ]] || { echo "test-vgshell: control=help-$1 needle-count=$count" >&2; exit 1; }
  copy="$tmp/copies/help-$1"
  LINE="$2" REPLACEMENT="$3" python3 - "$repo/bin/vgshell" "$copy" <<'PY'
import os, sys
line = os.environ["LINE"]
replacement = os.environ["REPLACEMENT"].splitlines()
out = []
replaced = False
for candidate in open(sys.argv[1]).read().splitlines():
    if candidate == line and not replaced:
        out.extend(replacement)
        replaced = True
    else:
        out.append(candidate)
open(sys.argv[2], "w").write("\n".join(out) + "\n")
PY
  if cmp -s -- "$repo/bin/vgshell" "$copy"; then echo "test-vgshell: control=help-$1 unchanged" >&2; exit 1; fi
  cp -- "$copy" "$tree/bin/vgshell"
  chmod +x "$tree/bin/vgshell"
  ln -s -- "$repo/bin/lib" "$tree/bin/lib"
  vgshell_copy_loads "$tree/bin/vgshell" || { echo "test-vgshell: control=$1 copy=not-loadable" >&2; exit 1; }
  control_bin="$tree/bin/vgshell"
}

if vgshell_help_contract "$repo/bin/vgshell"; then ok "help screens follow the CLI contract"; else fail "help screens follow the CLI contract"; fi

help_capture "$repo/bin/vgshell" plugin frobnicate
refusal_first=""; IFS= read -r refusal_first <"$tmp/help-err" || true
if [[ $help_status == 2 && -z $help_out && $refusal_first == "vgshell: refused: plugin-subcommand=frobnicate" && $(help_err_lines) == 3 ]]; then
  ok "bad plugin invocation keeps its keyed refusal, owner sentence and one hint"
else
  fail "bad plugin invocation: exit=$help_status stdout=[$help_out] first=[$refusal_first] stderr-lines=$(help_err_lines)"
fi

help_copy_with fit \
  "Commands:" \
  $'Commands:\n  overflow-a\n  overflow-b\n  overflow-c'
if help_main_screen_fits "$control_bin"; then fail "fit control did not reject"; else ok "fit control rejected"; fi

help_copy_with names \
  "  start      Start the shell in the background" \
  ""
if help_main_names_present "$control_bin"; then fail "names control did not reject"; else ok "names control rejected"; fi

help_copy_line_with inventory \
  "  run)" \
  $'  frob)\n    ;;\n  run)'
if help_inventory_covers_dispatch "$control_bin"; then fail "inventory control did not reject"; else ok "inventory control rejected"; fi

help_copy_with per-command \
  "    restart) cat <<'EOF_HELP'" \
  "    restart) return 1 <<'EOF_HELP'"
if help_per_command_blocks "$control_bin"; then fail "per-command control did not reject"; else ok "per-command control rejected"; fi

# The selected release root supplies IPC and logs through the entry PATH.
selected_engine_ops() { # BIN
  local tree engine_data engine_root mode status
  local -a args
  tree="$(mktemp -d "$tmp/engine-tree.XXXXXX")" || return 1
  source_tree "$tree" 0.1.0
  cp "$1" "$tree/bin/vgshell"
  engine_data="$tree/data"; engine_root="$engine_data/vgshell/.engines/release-0.1.0"
  mkdir -p "$engine_root/bin" "$tree/runtime"
  printf '%s\n' "$$" >"$tree/runtime/vgshell.lock"
  cat >"$engine_root/bin/qs" <<EOF
#!/bin/bash
printf '%s\n' selected >"$tree/selected"
exec "$tmp/qs" "\$@"
EOF
  chmod +x "$engine_root/bin/qs"
  for mode in ipc log; do
    : >"$tree/selected"; status=0
    if [[ $mode == ipc ]]; then args=(ipc call shell version); else args=(log); fi
    "${base_env[@]}" XDG_DATA_HOME="$engine_data" XDG_RUNTIME_DIR="$tree/runtime" STUB_REPLY=ok \
      "$tree/bin/vgshell" "${args[@]}" >"$tree/out" 2>"$tree/err" || status=$?
    [[ $status == 0 && -s $tree/selected && $(cat "$tree/out") == ok ]] || return 1
  done
}
check "IPC and logs select the rooted wrapped engine" selected_engine_ops "$repo/bin/vgshell"
copy_with rooted-path "$repo/bin/vgshell" 'if [[ -n $engine_bin ]]; then' 'if false; then'
if selected_engine_ops "$copy"; then fail "control: an unused engine root passes selection"; else ok "control: an unused engine root fails selection"; fi

rows_done test-vgshell
