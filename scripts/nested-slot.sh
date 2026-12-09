#!/usr/bin/env bash
# Fleet slot for one foreground nested sandbox run.
# Usage: nested-slot.sh [--item ID] [--tests KEY] [--run-kind capture|validation] [--exclusive] [--owner-fault] -- COMMAND [ARG ...]
#        nested-slot.sh --check-slice   Check agents.slice without joining the queue.
# An ordinary caller can also pass COMMAND directly. The Home run-unit route
# supplies the item, a stable key for the selected tests (when known), and
# NESTED_SLOTS for the shared width. It marks bounded single-scene captures
# and scoped validations because their worlds and outputs can coexist.
# A standalone open-split run takes the exclusive slot. An ordinary run
# can park its slot for an exclusive open-split row.
# Only a fault the owner currently meets
# gets --owner-fault. Queue time and failed or interrupted runs do not train
# the duration estimate. The gate forwards TERM, INT and HUP as TERM and
# returns the foreground command's status.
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
if [[ -d $parked ]]; then rmdir -- "$parked" || exit 2; fi
warn= window_pid= window_control=
cleanup() {
  if [[ -n $window_pid ]]; then
    if window_is_child "$window_pid" "$BASHPID"; then
      kill -USR1 "$window_pid" 2>/dev/null || true
    fi
    wait "$window_pid" 2>/dev/null || true
  fi
  if [[ -n $warn ]]; then kill "$warn" 2>/dev/null; fi
  if flock "$gate"; then
    if [[ -n ${fd:-} ]]; then exec {fd}>&-; fi
    if [[ -n ${ffd:-} ]]; then exec {ffd}>&-; fi
    rm -f -- "$ticket"
    if [[ -d $parked ]]; then rmdir -- "$parked"; fi
    if [[ -n $window_control ]]; then
      rm -f -- "${window_control:?}/attempt"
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

# Find the first runnable ticket for the first free slot under the grant lock.
# A ticket's lifetime lock distinguishes a dead wrapper even if its PID is reused.
select_ticket() {
  short_before=0
  local candidate probe status record_item record_kind record_full record_key cwd end first_exclusive=
  local active=0 active_full=0 longest_end=0 held=0 path allowed reserved item_state needs_short needs_forecast
  local -a record paths=() faults=() waiting=()
  local -A busy=()
  clock
  if [[ -e $dir/hold ]]; then
    held=1
    mapfile -t paths < "$dir/hold" || exit 2
  fi

  for candidate in "$q/"ticket-*; do
    exec {probe}<"$candidate" || exit 2
    if flock -n -E 75 "$probe"; then
      if [[ -d $q/parked-${candidate##*/} ]]; then rmdir -- "$q/parked-${candidate##*/}" || exit 2; fi
      rm -f -- "$candidate" || exit 2
      exec {probe}>&-
      continue
    else
      status=$?
    fi
    exec {probe}>&-
    (( status == 75 )) || exit 2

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

# The host driver registers the attempt. Its world requests the window and
# waits for a grant before running the row. Park the ordinary slot before
# probing so concurrent upgrades can drain one another. Probe all slots
# without waiting under the admission lock. A missed probe gives the
# partial locks back before the other window workers can probe.
window_loop() {
  local owner=$1 attempt= served= lock admission status requested held heartbeat queued
  local -a extra=()
  trap - EXIT
  # A unit stop reaches both the wrapper and its child. Keep the slots
  # through the child's teardown until the wrapper ends this worker.
  trap '' TERM INT HUP
  trap 'exit 0' USR1
  exec {admission}>"$dir/admission.lock" || return 2
  while window_is_child "$BASHPID" "$owner"; do
    if ! read -r attempt 2>/dev/null <"$window_control/attempt" ||
       [[ $attempt == "$served" || ! -d $attempt/window-request ]]; then
      window_pause 0.2
      continue
    fi
    served=$attempt requested=${EPOCHREALTIME/./} heartbeat=$SECONDS queued=0
    until window_probe; do
      status=$?
      (( status == 75 )) || return 2
      window_wait || return 2
    done
    held=
    if [[ ! -d $attempt/window-done ]]; then
      held=${EPOCHREALTIME/./}
      mkdir -- "$attempt/window-held" || return 2
      while [[ ! -d $attempt/window-done ]]; do window_wait || return 2; done
    fi
    rmdir -- "$parked" || return 2
    for lock in "${extra[@]}"; do exec {lock}>&-; done
    extra=()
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

window_probe() {
  local lock path slot_index status=0
  window_lock "$admission" "$dir/admission.lock" || return "$?"
  if (( ! queued )); then
    # Publish the drain and give up the slot in one admission turn so
    # no new run can claim the slot between those two operations.
    mkdir -- "$parked" || return 2
    flock -u "$fd" || return 2
    mkdir -- "$attempt/window-queued" || return 2
    queued=1
  fi
  # An abandoned row only needs its ordinary slot back.
  if [[ ! -d $attempt/window-done ]]; then
    for ((slot_index=1; slot_index<=n; slot_index++)); do
      [[ $slot_index != "$i" ]] || continue
      path="$dir/slot-$slot_index.lock"
      exec {lock}>"$path" || return 2
      window_lock "$lock" "$path" || status=$?
      if (( status != 0 )); then exec {lock}>&-; break; fi
      extra+=("$lock")
    done
  fi
  if (( status == 0 )); then
    window_lock "$fd" "$dir/slot-$i.lock" || status=$?
  fi
  if (( status != 0 )); then
    for lock in "${extra[@]}"; do exec {lock}>&-; done
    extra=()
  fi
  flock -u "$admission" || return 2
  return "$status"
}

# The world reports progress only while the live gate refreshes this marker.
window_wait() {
  window_is_child "$BASHPID" "$owner" || return 2
  if ((queued && SECONDS >= heartbeat)); then
    touch -h -- "$attempt/window-queued" || return 2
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
  : >"$window_control/attempt" || exit 2
  window_owner=$BASHPID
  window_loop "$window_owner" {gate}>&- {lease}>&- {ffd}>&- </dev/null &
  window_pid=$!
fi

# Close all locks in the child. The foreground wrapper owns teardown and
# keeps the slot until its command finishes, including after a stop signal.
stopped=0 child=
trap 'stopped=1; if [[ -n $child ]]; then kill -TERM "$child" 2>/dev/null; fi' TERM INT HUP
env --default-signal=INT,QUIT NESTED_SLOT_HELD=1 NESTED_SLOT_WINDOW="$window_control" XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
  "$@" {fd}>&- {ffd}>&- {gate}>&- {lease}>&- <&0 &
child=$!
if (( stopped )); then kill -TERM "$child" 2>/dev/null; fi
wait "$child"; rc=$?
while kill -0 "$child" 2>/dev/null; do wait "$child"; rc=$?; done
child=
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
