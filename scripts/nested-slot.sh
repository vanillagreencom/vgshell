#!/usr/bin/env bash
# Fleet slot for one foreground nested sandbox run.
# Usage: nested-slot.sh [--item ID] [--tests KEY] [--run-kind capture|validation] [--exclusive] [--owner-fault] -- COMMAND [ARG ...]
#        nested-slot.sh --check-slice   Check agents.slice without joining the queue.
# An ordinary caller can also pass COMMAND directly. The Home run-unit route
# supplies the item, a stable key for the selected tests (when known), and
# NESTED_SLOTS for the shared width. It marks bounded single-scene captures
# and scoped validations because their worlds and outputs can coexist.
# A standalone open-split run takes the exclusive slot. An ordinary run
# can park its slot for an exclusive open-split row. Cooperating smoke
# drivers yield at row boundaries while a window is pending.
# Only a fault the owner currently meets
# gets --owner-fault. Queue time and failed or interrupted runs do not train
# the duration estimate. The gate forwards TERM, INT and HUP as TERM and
# returns the foreground command's status, or 2 if the slot worker fails.
set -u
shopt -s nullglob

# Every test run stays in agents.slice (CPUWeight 25), below the owner's
# desktop in session.slice.
if ! grep -q '/agents\.slice/' /proc/self/cgroup; then
  printf 'nested-slot: refused cause=outside-agents-slice cgroup=%s fix=start the unit with systemd-run --user --slice=agents.slice\n' "$(cut -d: -f3 /proc/self/cgroup)" >&2
  exit 2
fi
if (( $# == 1 )) && [[ $1 == --check-slice ]]; then exit 0; fi

item= tests= kind=ordinary run_kind=
while (( $# )); do
  case "$1" in
    --item|--tests)
      if [[ -z ${2:-} || $2 == --* ]]; then
        printf 'nested-slot: missing value for %s\n' "$1" >&2
        exit 2
      fi
      if [[ $1 == --item ]]; then item=$2; else tests=$2; fi
      shift 2
      ;;
    --run-kind)
      case ${2:-} in
        capture|validation) run_kind=$2 ;;
        *) echo 'nested-slot: invalid run kind' >&2; exit 2 ;;
      esac
      shift 2
      ;;
    --exclusive) kind=exclusive; shift ;;
    --owner-fault) [[ $kind == exclusive ]] || kind=owner-fault; shift ;;
    --) shift; break ;;
    --*) printf 'nested-slot: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) break ;;
  esac
done
(( $# )) || { echo "nested-slot: no command" >&2; exit 2; }
# An outer run-unit gate already owns the slot for a nested validate caller.
if [[ ${NESTED_SLOT_HELD:-} == 1 ]]; then exec "$@"; fi

case "$tests" in
  rows:open-split|trace:open-split) kind=exclusive ;;
esac

dir=/home/method/dev/vgshell/tmp/nested-slots
q="$dir/queue"
durations="$dir/durations"
mkdir -p "$q" "$durations" || exit 2
n=${NESTED_SLOTS:-4}
if [[ ! $n =~ ^[1-9][0-9]{0,8}$ ]]; then
  printf 'nested-slot: invalid NESTED_SLOTS=%s\n' "$n" >&2
  exit 2
fi
# The caller enables this additional lock for runs with high memory needs.
full=0 full_lock=/dev/null
if [[ ${NESTED_FULL_LOCK:-} == 1 ]]; then
  full=1
  full_lock="$dir/full.lock"
fi

# Keys omit the run ID and log destination, which vary between runs of the
# same tests.
digest=
if [[ -n $tests ]]; then
  digest=$(printf '%s' "$tests" | sha256sum) || exit 2
  digest=${digest%% *}
fi
ticket_key=$digest
case $run_kind in
  capture) ticket_key=capture:$digest ;;
  validation) ticket_key=validation: ;;
  '')
    # A single named row can try the reserve on its first run.
    if [[ $tests =~ ^rows:[abcdefghijklmnopqrstuvwxyz0123456789-]+$ ]]; then
      ticket_key=rows:$digest
    fi
    ;;
esac

# Use the kernel's clock since boot so a wall-clock adjustment cannot
# change the elapsed duration or move a forecast.
clock() {
  local rest
  read -r uptime rest < /proc/uptime && [[ $uptime =~ ^[0-9]+[.][0-9]{2}$ ]] || {
    printf 'nested-slot: refused cause=clock-unread\n' >&2
    exit 2
  }
  now=${uptime%%.*}
}

clock
start=$now
exec {gate}>"$dir/admission.lock" || exit 2
flock "$gate" || exit 2
# Allocate the next sequence number under the same lock that grants starts.
tickets=("$q/"ticket-*)
next=1
if (( ${#tickets[@]} )); then
  last=${tickets[-1]##*-}
  next=$(( 10#$last + 1 ))
fi
printf -v ticket '%s/ticket-%012d' "$q" "$next"
parked="$q/parked-${ticket##*/}"
# A ticket number can be reused. The yielder's hard link binds its lease inode.
yielded="$q/yielded-${ticket##*/}"
if [[ -d $parked ]]; then rmdir -- "$parked" || exit 2; fi
rm -f -- "$yielded" || exit 2
warn= window_pid= window_control=
window_worker_end() {
  [[ -n $window_pid ]] || return 0
  local status=0 stopping_worker=0
  if window_is_child "$window_pid" "$BASHPID"; then
    if kill -USR1 "$window_pid" 2>/dev/null; then stopping_worker=1; fi
  fi
  while :; do
    wait "$window_pid"; status=$?
    window_is_child "$window_pid" "$BASHPID" || break
  done
  window_pid=
  # A fast foreground command can end before the worker installs its trap.
  if (( stopping_worker && status > 128 )) && [[ $(kill -l "$status") == USR1 ]]; then return 0; fi
  return "$status"
}
cleanup() {
  window_worker_end || true
  if [[ -n $warn ]]; then kill "$warn" 2>/dev/null; fi
  if flock "$gate"; then
    if [[ -n ${fd:-} ]]; then exec {fd}>&-; fi
    if [[ -n ${ffd:-} ]]; then exec {ffd}>&-; fi
    rm -f -- "$ticket" "$yielded"
    if [[ -d $parked ]]; then rmdir -- "$parked"; fi
    if [[ -n $window_control ]]; then
      rm -f -- "${window_control:?}/attempt" "$window_control/row-boundary"
      rmdir -- "$window_control"
    fi
  fi
}
trap cleanup EXIT
trap 'exit 143' TERM INT HUP
exec {lease}>"$ticket" || exit 2
flock "$lease" || exit 2
printf '%s\0' "$item" "$kind" "$full" "$ticket_key" "$PWD" >&"$lease" || exit 2
flock -u "$gate" || exit 2

# A warning measures waiting plus execution and never imposes a time limit.
expected=$(.agents/skills/orch/scripts/orch-env DEV_VALIDATE_EXPECTED_SECS "" 2>/dev/null) || expected=
if [[ $expected =~ ^[1-9][0-9]*$ ]]; then
  (
    trap 'kill "$s" 2>/dev/null; exit 0' TERM
    sleep "$expected" </dev/null >/dev/null 2>&1 & s=$!
    wait "$s" || exit 0
    clock
    printf 'nested-slot: warning run-time=over elapsed-secs=%s expected-secs=%s note="a time is a reading; do not drop or weaken a needed check to meet it"\n' \
      "$(( now - start ))" "$expected" >&2
  ) {gate}>&- {lease}>&- &
  warn=$!
fi

load_ready() {
  local load rest
  if ! read -r load rest < /proc/loadavg || [[ ! $load =~ ^[0-9]+[.][0-9]+$ ]]; then
    printf 'nested-slot: held cause=load-unread\n' >&2
    return 1
  fi
  if (( ${load%%.*} >= 8 )); then
    printf 'nested-slot: held cause=host-load load=%s limit=8\n' "$load" >&2
    return 1
  fi
  return 0
}

duration_for() {
  duration=0 short=0
  local key=${1##*:} reading
  [[ -n $key ]] || return 0
  if [[ -x $durations && ! -e $durations/$key ]]; then
    # The exclusive drain still needs a recorded finish forecast.
    case $1 in
      capture:*|rows:*) short=1 ;;
    esac
  elif [[ -f $durations/$key ]] && read -r reading < "$durations/$key" && [[ $reading =~ ^[1-9][0-9]{0,9}$ ]]; then
    duration=$reading
    short=$(( duration <= 600 ))
  else
    printf 'nested-slot: estimate=unavailable key=%s\n' "$key" >&2
  fi
}

# A ticket's lifetime lock distinguishes a dead wrapper even if its PID is reused.
live_ticket() { # TICKET, under admission
  local candidate=$1 probe status
  exec {probe}<"$candidate" || return 2
  if flock -n -E 75 "$probe"; then
    local marker="$q/parked-${candidate##*/}"
    if [[ -d $marker ]]; then rmdir -- "$marker" || return 2; fi
    rm -f -- "$candidate" "$q/yielded-${candidate##*/}" || return 2
    exec {probe}>&-
    return 1
  else
    status=$?
  fi
  exec {probe}>&-
  if (( status == 75 )); then return 0; fi
  printf 'nested-slot: cause=lease-probe-failed ticket=%s status=%s\n' "${candidate##*/}" "$status" >&2
  return 2
}

# Find the first runnable ticket for the first free slot under the grant lock.
select_ticket() {
  short_before=0
  local candidate status record_item record_kind record_full record_key cwd end first_exclusive=
  local active=0 active_full=0 longest_end=0 held=0 path allowed reserved item_state needs_short needs_forecast
  local -a record paths=() faults=() waiting=()
  local -A busy=()
  clock
  if [[ -e $dir/hold ]]; then
    held=1
    mapfile -t paths < "$dir/hold" || exit 2
  fi

  for candidate in "$q/"ticket-*; do
    status=0
    live_ticket "$candidate" || status=$?
    if (( status != 0 )); then
      (( status == 1 )) || exit 2
      continue
    fi

    mapfile -d '' -t record < "$candidate" || exit 2
    record_item=${record[0]}
    record_kind=${record[1]}
    record_full=${record[2]}
    record_key=${record[3]}
    cwd=${record[4]}
    if (( ${#record[@]} == 6 )); then
      # A parked run needs the slots to drain before it can finish.
      if [[ -d $q/parked-${candidate##*/} || $record_kind == exclusive ]]; then return 1; fi
      if [[ -n $record_item ]]; then
        if [[ $record_key == validation: && ! ${busy["$record_item"]+set} ]]; then
          busy["$record_item"]=validation
        else
          busy["$record_item"]=busy
        fi
      fi
      if (( record_full )); then active_full=1; fi
      (( active += 1 ))
      end=${record[5]}
      if (( end < 0 )); then
        # Runs admitted during a drain have a fixed forecast. They cannot
        # extend the drain after the running work they fit beside finishes.
        end=$(( -end ))
      elif (( end <= now )); then
        if [[ $record_key == validation: ]]; then
          duration_for validation
        else
          duration_for "$record_key"
        fi
        if (( duration )); then end=$(( now + duration )); fi
      fi
      if (( end > longest_end )); then longest_end=$end; fi
      continue
    fi

    if (( held )); then
      allowed=0
      for path in "${paths[@]}"; do
        if [[ $path == /* && $cwd/ == "$path"/* ]]; then allowed=1; break; fi
      done
      (( allowed )) || continue
    fi
    case "$record_kind" in
      exclusive) if [[ -z $first_exclusive ]]; then first_exclusive=$candidate; fi ;;
      owner-fault) faults+=("$candidate") ;;
      ordinary) waiting+=("$candidate") ;;
    esac
  done

  (( active < n )) || return 1
  for (( i = 1; i <= n; i++ )); do
    exec {fd}>"$dir/slot-$i.lock" || exit 2
    if flock -n "$fd"; then break; fi
    exec {fd}>&-
    unset fd
  done
  (( i <= n )) || return 1
  if [[ -n $first_exclusive ]] && (( active == 0 )); then
    [[ $ticket == "$first_exclusive" ]]
    return
  fi
  # Keep the other slots in queue order so short runs cannot crowd out long ones.
  reserved=$(( n > 1 && i == n ))
  for candidate in "${faults[@]}" "${waiting[@]}"; do
    mapfile -d '' -t record < "$candidate" || exit 2
    record_item=${record[0]} record_kind=${record[1]} record_full=${record[2]} record_key=${record[3]}
    if (( record_full && active_full )); then continue; fi
    needs_short=0 needs_forecast=0
    if [[ $record_kind != owner-fault ]]; then needs_short=$reserved; fi
    if [[ -n $first_exclusive && $record_kind != owner-fault ]]; then needs_forecast=1; fi
    if [[ -n $record_item ]]; then
      item_state=${busy["$record_item"]:-}
      if [[ -n $item_state ]]; then
        [[ $item_state == validation && $record_key == capture:* ]] || continue
        needs_short=1
      fi
    fi
    if (( needs_short || needs_forecast )); then
      duration_for "$record_key"
      (( ! needs_short || short )) || continue
      if (( needs_forecast )); then
        (( duration > 0 && now + duration < longest_end )) || continue
        short_before=$longest_end
      fi
    fi
    [[ $ticket == "$candidate" ]]
    return
  done
  return 1
}

while :; do
  flock "$gate" || exit 2
  delay=5
  if select_ticket; then
    exec {ffd}>"$full_lock" || exit 2
    if (( ! full )) || flock -n "$ffd"; then
      if load_ready; then
        clock
        got=$now
        duration_for "$digest"
        # The load check and lock acquisition can move a run across its deadline.
        if (( ! short_before || got + duration < short_before )); then
          if [[ -z $digest && $run_kind == validation ]]; then duration_for validation; fi
          end=0
          if (( duration )); then end=$(( got + duration )); fi
          if (( short_before )); then end=$(( -end )); fi
          printf '%s\0' "$end" >&"$lease" || exit 2
          break
        fi
      else
        delay=15
      fi
    fi
    exec {ffd}>&-
    unset ffd
  fi
  if [[ -n ${fd:-} ]]; then exec {fd}>&-; unset fd; fi
  flock -u "$gate" || exit 2
  sleep "$delay" {gate}>&- {lease}>&-
done
flock -u "$gate" || exit 2

printf 'nested-slot: slot=%s full=%s waited=%ss slot_wait=%ss load=%s at=%s pid=%s cwd=%s\n' \
  "$i" "$full" "$(( got - start ))" "$(( got - start ))" "$(cut -d' ' -f1 /proc/loadavg)" "$(date -u +%FT%TZ)" "$$" "$PWD" |
  tee -a "$dir/log" >&2

# Only the registered world can advance its request sequence. Wait between
# polls of that world, and handle each boundary and the one window in order.
window_loop() {
  local owner=$1 attempt= registered= served= admission heartbeat queued boundary= sequence=1 requested held granted
  local -a extra=()
  trap - EXIT
  # A unit stop reaches both the wrapper and its child. Keep the slots
  # through the child's teardown until the wrapper ends this worker.
  trap '' TERM INT HUP
  trap 'exit 0' USR1
  exec {admission}>"$dir/admission.lock" || return 2
  while window_is_child "$BASHPID" "$owner"; do
    if ! read -r attempt 2>/dev/null <"$window_control/attempt" || [[ -z $attempt ]]; then
      window_pause 0.2
      continue
    fi
    if [[ $attempt != "$registered" ]]; then
      registered=$attempt sequence=1
    fi
    heartbeat=$SECONDS queued=0
    if [[ -d $attempt/boundary-$sequence ]]; then
      boundary="$attempt/boundary-$sequence"
      window_retry boundary_probe || return 2
      mv -T -- "$boundary" "$boundary-ready" || return 2
      boundary=
      (( sequence += 1 ))
      continue
    fi
    if [[ $attempt == "$served" || ! -d $attempt/window-request ]]; then
      window_pause 0.2
      continue
    fi
    served=$attempt requested=${EPOCHREALTIME/./} held= granted=0
    window_retry window_probe || return 2
    if (( granted )); then
      if [[ ! -d $attempt/window-done ]]; then
        held=${EPOCHREALTIME/./}
        mkdir -- "$attempt/window-held" || return 2
        while [[ ! -d $attempt/window-done ]]; do window_wait || return 2; done
      fi
      window_retry window_release || return 2
    fi
    if [[ -n $held ]]; then
      printf 'nested-slot: window=open-split wait_ms=%s held_ms=%s\n' \
        "$(((held - requested) / 1000))" "$(((${EPOCHREALTIME/./} - held) / 1000))" >&2
    else
      printf 'nested-slot: window=open-split status=cancelled-before-grant\n' >&2
    fi
    mkdir -- "$attempt/window-released" || return 2
  done
}

window_lock() { # FD PATH
  local status
  flock -n -E 75 "$1" && return 0
  status=$?
  if (( status == 75 )); then return 75; fi
  printf 'nested-slot: window=open-split cause=lock-failed lock=%s status=%s\n' "$2" "$status" >&2
  return 2
}

window_retry() { # SLOT ACTION, while contended
  local status
  while :; do
    status=0
    window_lock "$admission" "$dir/admission.lock" || status=$?
    if (( status == 0 )); then
      "$1" || status=$?
      flock -u "$admission" || return 2
    fi
    case $status in
      0) return 0 ;;
      75) window_wait || return 2 ;;
      *) return 2 ;;
    esac
  done
}

window_park() { # under admission
  if (( ! queued )); then
    # Older selectors also honor this marker. Publish it and give up the
    # ordinary slot in one admission turn.
    local progress="$attempt/window-queued"
    mkdir -- "$parked" || return 2
    if [[ -n $boundary ]]; then
      ln -- "$ticket" "$yielded" || return 2
      progress="$boundary/queued"
    fi
    flock -u "$fd" || return 2
    mkdir -- "$progress" || return 2
    queued=1
  fi
}

window_demand() { # under admission
  local marker candidate status
  for marker in "$q/"parked-ticket-*; do
    candidate=${marker##*/}
    candidate="$q/${candidate#parked-}"
    if [[ ! -e $candidate ]]; then
      rmdir -- "$marker" || return 2
      continue
    fi
    status=0
    live_ticket "$candidate" || status=$?
    case $status in
      0) if [[ ! $candidate -ef $q/yielded-${candidate##*/} ]]; then return 0; fi ;;
      1) continue ;;
      *) return 2 ;;
    esac
  done
  return 1
}

boundary_probe() { # under admission
  local status=0
  window_demand || status=$?
  case $status in
    0)
      window_park || return 2
      return 75
      ;;
    1)
      window_lock "$fd" "$dir/slot-$i.lock" || return "$?"
      if (( queued )); then
        rm -f -- "$yielded" && rmdir -- "$parked" || return 2
      fi
      ;;
    *) return 2 ;;
  esac
}

window_probe() {
  local lock path slot_index status=0
  if [[ -d $attempt/window-done ]]; then
    if (( ! queued )); then return 0; fi
    # Give an abandoned request the same retake rules as a yielder.
    if [[ ! $ticket -ef $yielded ]]; then ln -- "$ticket" "$yielded" || return 2; fi
    boundary_probe
    return "$?"
  fi
  window_park || return 2
  for ((slot_index=1; slot_index<=n; slot_index++)); do
    [[ $slot_index != "$i" ]] || continue
    path="$dir/slot-$slot_index.lock"
    exec {lock}>"$path" || return 2
    window_lock "$lock" "$path" || status=$?
    if (( status != 0 )); then exec {lock}>&-; break; fi
    extra+=("$lock")
  done
  if (( status == 0 )); then
    window_lock "$fd" "$dir/slot-$i.lock" || status=$?
  fi
  if (( status != 0 )); then
    window_close_extra
    return "$status"
  fi
  granted=1
}

window_close_extra() {
  local lock
  for lock in "${extra[@]}"; do exec {lock}>&-; done
  extra=()
}

window_release() { # under admission
  window_close_extra
  rmdir -- "$parked"
}

# The world reports progress only while the live gate refreshes this marker.
window_wait() {
  window_is_child "$BASHPID" "$owner" || return 2
  if ((queued && SECONDS >= heartbeat)); then
    if [[ -n $boundary ]]; then
      touch -h -- "$boundary/queued" || return 2
    else
      touch -h -- "$attempt/window-queued" || return 2
    fi
    heartbeat=$((SECONDS + 2))
  fi
  window_pause 0.2
}

window_pause() (
  local lock
  for lock in "$fd" "$admission" "${extra[@]}"; do exec {lock}>&-; done
  exec /usr/bin/sleep "$1"
)

window_is_child() { # PID PARENT
  local fields=()
  read -r -a fields 2>/dev/null <"/proc/$1/stat" && [[ ${fields[3]-} == "$2" ]]
}

if [[ $kind != exclusive ]]; then
  window_control="$(mktemp -d "$dir/window.XXXXXXXX")" || exit 2
  # Validation controls start their own copies of the smoke driver. Only
  # this worktree's runner can speak for the slot at its row boundary.
  : >"$window_control/attempt" &&
    printf '%s\n' "$PWD/scripts/qml-smoke.sh" >"$window_control/row-boundary" || exit 2
  window_owner=$BASHPID
  window_loop "$window_owner" {gate}>&- {lease}>&- {ffd}>&- </dev/null &
  window_pid=$!
fi

# Close all locks in the child. The foreground wrapper owns teardown and
# keeps the slot until its command finishes, including after a stop signal.
stopped=0 child=
stop_child() {
  stopped=1
  if [[ -n $child ]] && window_is_child "$child" "$BASHPID"; then
    kill -TERM "$child" 2>/dev/null || true
  fi
}

stop_after_worker_loss() {
  if [[ -d $parked && ${1##*/} == orch-runtime && ${2-} == validate && ${3-} == entry ]]; then
    # The attached executor starts scripts/validate as its own process
    # group. Leave the executor alive to reap the command and its group.
    if ! python3 - "$child" "$BASHPID" "$PWD/scripts/validate" <<'PY'
import os
from pathlib import Path
import signal
import sys

controller, wrapper = map(int, sys.argv[1:3])
validator = Path(sys.argv[3])

def parent_and_group(pid):
    fields = (Path("/proc") / str(pid) / "stat").read_text().rsplit(") ", 1)[1].split()
    return tuple(map(int, fields[1:3]))

def children(pid):
    return map(int, Path(f"/proc/{pid}/task/{pid}/children").read_text().split())

def stop_validator(pid, parent, group):
    try:
        pidfd = os.pidfd_open(pid)
    except ProcessLookupError:
        return False
    try:
        path = Path("/proc") / str(pid)
        if parent_and_group(pid) != (parent, group) or not (path / "cwd").samefile(validator.parent.parent):
            return False
        argv = (path / "cmdline").read_bytes().split(b"\0")
        if len(argv) < 2 or not (path / "cwd" / os.fsdecode(argv[1])).samefile(validator):
            return False
        signal.pidfd_send_signal(pidfd, signal.SIGTERM)
        return True
    except (FileNotFoundError, ProcessLookupError):
        return False
    finally:
        os.close(pidfd)

try:
    if parent_and_group(controller)[0] == wrapper:
        for leader in children(controller):
            if parent_and_group(leader) != (controller, leader):
                continue
            if stop_validator(leader, controller, leader):
                sys.exit(0)
            # bash -c can still be the group leader when it forks its
            # final command instead of execing it.
            if any(stop_validator(pid, leader, leader) for pid in children(leader)):
                sys.exit(0)
except (FileNotFoundError, ProcessLookupError):
    pass
sys.exit(1)
PY
    then
      printf 'nested-slot: cause=attached-validator-unreadable pid=%s\n' "$child" >&2
    fi
  else
    stop_child
  fi
}
trap stop_child TERM INT HUP
env --default-signal=INT,QUIT NESTED_SLOT_HELD=1 NESTED_SLOT_WINDOW="$window_control" XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
  "$@" {fd}>&- {ffd}>&- {gate}>&- {lease}>&- <&0 &
child=$!
if (( stopped )); then stop_child; fi

worker_failure=0 child_waited=0
while [[ -n $window_pid ]]; do
  wait -n -p finished "$window_pid" "$child" 2>/dev/null
  status=$?
  case ${finished:-} in
    "$child") rc=$status child_waited=1; break ;;
    "$window_pid")
      window_pid=
      if (( status != 0 )) || [[ $ticket -ef $yielded ]]; then
        worker_failure=$status
        if (( ! worker_failure )); then worker_failure=2; fi
        stop_after_worker_loss "$@"
      fi
      ;;
    '') if (( status == 127 )); then break; fi ;;
  esac
done
while (( ! child_waited )); do
  wait "$child"; rc=$?
  window_is_child "$child" "$BASHPID" || break
done
child=
window_worker_end || worker_failure=$?
if (( worker_failure )); then
  printf 'nested-slot: cause=slot-worker-exited status=%s\n' "$worker_failure" >&2
  rc=2
fi
clock
elapsed=$(( now - got ))
if (( elapsed < 1 )); then elapsed=1; fi

save_duration() {
  local key=$1
  if ! printf '%s\n' "$elapsed" > "$durations/sample" || ! mv -f -- "$durations/sample" "$durations/$key"; then
    rm -f -- "$durations/sample"
    printf 'nested-slot: estimate=write-failed key=%s\n' "$key" >&2
  fi
}

flock "$gate" || exit 2
if (( rc == 0 && ! stopped )); then
  if [[ -n $digest ]]; then save_duration "$digest"; fi
  # Scoped validations have no test key. Keep the longest successful sample
  # so a short validation cannot erase the estimate for a longer one.
  if [[ $run_kind == validation ]]; then
    duration_for validation
    if (( elapsed > duration )); then save_duration validation; fi
  fi
fi
echo "nested-slot: slot=$i released rc=$rc secs=$(( now - got )) at=$(date -u +%FT%TZ) pid=$$" >> "$dir/log"
exit "$rc"
