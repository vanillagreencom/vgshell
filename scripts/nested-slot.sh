#!/usr/bin/env bash
# Fleet slot for one foreground nested sandbox run.
# Usage: nested-slot.sh [--item ID] [--tests KEY] [--run-kind capture|validation] [--exclusive] [--owner-fault] -- COMMAND [ARG ...]
#        nested-slot.sh --check-slice   Check agents.slice without joining the queue.
# An ordinary caller can also pass COMMAND directly. The Home run-unit route
# supplies the item and a stable key for the selected tests (when known). It
# marks bounded single-scene captures and scoped validations because their
# worlds and outputs can coexist. NESTED_SLOTS overrides the shared width.
# Only a fault the owner currently meets
# gets --owner-fault. Queue time and failed or interrupted runs do not train
# the duration estimate. The gate forwards TERM, INT and HUP as TERM and
# returns the foreground command's status.
# While a command group drains, cause=group-still-running reports its
# remaining PIDs (up to 32, then the omitted count) every 60 seconds.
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

dir=/home/method/dev/vgshell/tmp/nested-slots
q="$dir/queue"
durations="$dir/durations"
mkdir -p "$q" "$durations" || exit 2
# Four full runs and the place kept for a short one, which an owner-fault run
# of any length may take.
n=${NESTED_SLOTS:-5}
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
    # A single named row or a trace of any row set can try the reserve on its
    # first run. Without it a first trace waits hours for a full run's place.
    if [[ $tests =~ ^(rows:[abcdefghijklmnopqrstuvwxyz0123456789-]+|trace:.+)$ ]]; then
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
warn=
cleanup() {
  if [[ -n $warn ]]; then kill "$warn" 2>/dev/null; fi
  if flock "$gate"; then
    if [[ -n ${fd:-} ]]; then exec {fd}>&-; fi
    if [[ -n ${ffd:-} ]]; then exec {ffd}>&-; fi
    rm -f -- "$ticket"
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

# The first hold of this ticket per cause also goes to the queue log, so a
# long wait does not fill it.
declare -A logged=()
report_hold() { # CAUSE [FIELD=VALUE ...]
  delay=15
  local line
  line="nested-slot: held cause=$* at=$(date -u +%FT%TZ) pid=$$ cwd=$PWD"
  printf '%s\n' "$line" >&2
  [[ -z ${logged["$1"]:-} ]] || return 0
  logged["$1"]=1
  printf '%s\n' "$line" >> "$dir/log"
}

# Ask the installed shell once per try. Only a clean `true` is locked, so a
# failed, slow or odd answer can only hold a run. The reply goes to a file and
# the child holds no lock: a process it leaves behind cannot stall the queue.
desk_locked() {
  if [[ -z $locked ]]; then
    locked=no
    if (
      exec {gate}>&- {lease}>&- {fd}>&-
      if [[ -n ${ffd:-} ]]; then exec {ffd}>&-; fi
      WAYLAND_DISPLAY=wayland-1 exec timeout -k 1 5 /usr/bin/vgshell ipc call shell locked
    ) </dev/null >"$dir/desk-reply" 2>/dev/null && [[ $(<"$dir/desk-reply") == true ]]; then
      locked=yes
    fi
  fi
  [[ $locked == yes ]]
}

# The share of the last minute in which some task waited for a processor, the
# kernel's `some` avg60, says whether a new run would wait too. A run starts
# under the limit, 5 with the desk in use and 20 with it locked.
# Not avg10, which jumps with each row that starts: in one burst on 2026-12-28
# it went 0.08 to 24.0 in 10 s while avg60 peaked at 7.1. That burst kept avg60
# at 5 or more for 40 s, 12 s longer than avg10. From a steady 23, avg60 falls
# under 5 in about 90 s with no new pressure.
# 5: of the 45 rows of a minute or more in the VGS-2894, VGS-2944 and VGS-2906
# logs of that day, 43 had a mean host pressure of 3.3 or less (median 0.4);
# the other two had 8.7 and 23.1. Live avg60 was 0.03 to 0.10 at a load of 7
# to 9.
# 20: stands on one row only. The displays row had a mean of 23.1 over 98 s at
# load 16.75, in a run that ended ok.
pressure_ready() {
  local line rest
  limit=5
  if ! read -r line _ pressure rest < /proc/pressure/cpu ||
      [[ $line != some || ! $pressure =~ ^avg60=[0-9]{1,3}[.][0-9]{2}$ ]]; then
    report_hold pressure-unread
    return 1
  fi
  pressure=${pressure#avg60=}
  if (( 10#${pressure%.*} < limit )); then return 0; fi
  if desk_locked; then limit=20; fi
  if (( 10#${pressure%.*} >= limit )); then
    report_hold cpu-pressure "pressure=$pressure" "limit=$limit"
    return 1
  fi
}

# A key that names no tests can select every row, so its run can keep many
# cores busy for hours. The desk in use has room for two of these, an
# owner-fault run included: a third is one more at the owner's desk. With it
# locked the free slots bound them, and an owner-fault run may be a fifth.
is_full_run() { [[ -z $1 || $1 == validation: ]]; } # KEY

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
    rm -f -- "$candidate" || return 2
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
  local active=0 active_full=0 full_runs=0 longest_end=0 held=0 path allowed reserved item_state needs_short needs_forecast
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
      if [[ $record_kind == exclusive ]]; then return 1; fi
      if [[ -n $record_item ]]; then
        if [[ $record_key == validation: && ! ${busy["$record_item"]+set} ]]; then
          busy["$record_item"]=validation
        else
          busy["$record_item"]=busy
        fi
      fi
      if (( record_full )); then active_full=1; fi
      if is_full_run "$record_key"; then (( full_runs += 1 )); fi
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
    if (( full_runs >= 2 )) && is_full_run "$record_key"; then
      if [[ $ticket != "$candidate" ]]; then
        # Its own process asks. A short run passes it, a full run waits behind it.
        if is_full_run "$ticket_key"; then return 1; fi
        continue
      fi
      if ! desk_locked; then
        report_hold full-runs "active=$full_runs" limit=2
        return 1
      fi
    fi
    [[ $ticket == "$candidate" ]]
    return
  done
  return 1
}

# The admission lock grants one start at a time and the free slots bound the
# rest, so two runs that start on one low reading need no extra delay.
while :; do
  flock "$gate" || exit 2
  delay=5 locked=
  if select_ticket; then
    exec {ffd}>"$full_lock" || exit 2
    if (( ! full )) || flock -n "$ffd"; then
      if pressure_ready; then
        clock
        got=$now
        duration_for "$digest"
        # The pressure check and lock acquisition can move a run across its deadline.
        if (( ! short_before || got + duration < short_before )); then
          if [[ -z $digest && $run_kind == validation ]]; then duration_for validation; fi
          end=0
          if (( duration )); then end=$(( got + duration )); fi
          if (( short_before )); then end=$(( -end )); fi
          printf '%s\0' "$end" >&"$lease" || exit 2
          break
        fi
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

printf 'nested-slot: slot=%s full=%s waited=%ss slot_wait=%ss pressure=%s limit=%s at=%s pid=%s cwd=%s\n' \
  "$i" "$full" "$(( got - start ))" "$(( got - start ))" "$pressure" "$limit" "$(date -u +%FT%TZ)" "$$" "$PWD" |
  tee -a "$dir/log" >&2

is_child() { # PID PARENT
  local stat ppid
  read -r stat 2>/dev/null <"/proc/$1/stat" &&
    read -r _ ppid _ <<<"${stat##*) }" && [[ $ppid == "$2" ]]
}

# Close all locks in the child. A logging launcher can exit on TERM before
# its validator has finished teardown, so the wrapper owns the whole group.
stopped=0 child='' stop_sent=0
wait_child_group() {
  local last_report=$SECONDS pids
  while kill -0 -- "-$child" 2>/dev/null; do
    if (( SECONDS - last_report >= 60 )); then
      last_report=$SECONDS
      pids=$(set -o pipefail; ps -e -o pid= -o pgid= | awk -v group="$child" '
        $2 == group && ++count <= 32 { printf "%s%s", count == 1 ? "" : ",", $1 }
        END { if (count > 32) printf ",+%d", count - 32 }
      ') || pids=
      printf 'nested-slot: cause=group-still-running pids=%s\n' "${pids:-unavailable}" >&2
    fi
    /usr/bin/sleep 0.1
  done
}

stop_child() {
  [[ -n $child ]] && (( ! stop_sent )) || return 0
  stop_sent=1
  if is_child "$child" "$BASHPID"; then
    kill -TERM -- "-$child" 2>/dev/null || true
  fi
  wait_child_group
}
trap 'stopped=1; stop_child' TERM INT HUP
# Keep the gate in the foreground group so keyboard interrupts take its trap.
set -m
env --default-signal=INT,QUIT NESTED_SLOT_HELD=1 \
  XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
  "$@" {fd}>&- {ffd}>&- {gate}>&- {lease}>&- <&0 &
child=$!
set +m
if (( stopped )); then stop_child; fi

# A trapped stop ends a wait before the child does: wait again for the
# child's own status, which -p names it with. 127 is no child to wait for.
while :; do
  wait -n -p finished "$child" 2>/dev/null
  rc=$?
  [[ ${finished-} != "$child" && $rc != 127 ]] || break
done
wait_child_group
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
