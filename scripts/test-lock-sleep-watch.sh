#!/usr/bin/env bash
# Controls for vgs.lock's before-sleep hook, shell/plugins/vgs.lock/bin/
# sleep-watch: the budget it derives from logind's InhibitDelayMaxUSec, the
# lines it prints, a preparation already under way when it subscribes, the
# release on `secure`, `refused`, the budget's end and a closed stdin, the
# hook kept without ready when preparation is unknown or unreadable and
# its ready once a later read is false, its
# refusals when dbus-monitor stays silent, ends, or ends at once before the
# hook reads its pipe, and TERM ending its
# dbus-monitor with it. Stand-in busctl and
# dbus-monitor, first on PATH, answer from STUB_WINDOW and STUB_PREPARING;
# the monitor prints the bus's NameAcquired, then one PrepareForSleep
# unless STUB_NO_SIGNAL or STUB_QUIET is set, nothing with STUB_SILENT, and
# exits 4 at once with STUB_EXIT_AT_ONCE. No
# row reaches logind or the system bus. Expected values are computed by
# hand from the budget rule below.
set -euo pipefail

TMP_ROOT="$(mktemp -d)" || { echo "test-lock-sleep-watch: scratch=mktemp-failed" >&2; exit 1; }
[[ -d $TMP_ROOT && ! -L $TMP_ROOT ]] || { echo "test-lock-sleep-watch: scratch=not-a-directory value=[$TMP_ROOT]" >&2; exit 1; }
TMP_ROOT="$(cd -- "$TMP_ROOT" && pwd -P)" || { echo "test-lock-sleep-watch: scratch=resolve-failed" >&2; exit 1; }
trap 'rm -rf -- "${TMP_ROOT:?}"' EXIT

repo="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd)"
script="$repo/shell/plugins/vgs.lock/bin/sleep-watch"
stub="$TMP_ROOT/stub"
mkdir -p "$stub"
cat >"$stub/busctl" <<'SH'
#!/usr/bin/env bash
case "${5:-}" in
  InhibitDelayMaxUSec) [[ -n ${STUB_WINDOW:-} ]] || exit 1; echo "t $STUB_WINDOW" ;;
  PreparingForSleep)
    [[ -z ${STUB_PREPARING_UNREADABLE:-} ]] || exit 1
    # STUB_PREPARING_LATER: unreadable on the first read, false after it.
    if [[ -n ${STUB_PREPARING_LATER:-} && ! -e $STUB_PREPARING_LATER ]]; then : >"$STUB_PREPARING_LATER"; exit 1; fi
    echo "b ${STUB_PREPARING:-false}" ;;
  *) exit 1 ;;
esac
SH
cat >"$stub/dbus-monitor" <<'SH'
#!/usr/bin/env bash
[[ -n ${STUB_SILENT:-} ]] && exec sleep 3
[[ -n ${STUB_EXIT_AT_ONCE:-} ]] && exit 4
echo "signal time=1 sender=org.freedesktop.DBus -> destination=:1.9 serial=4294967295 path=/org/freedesktop/DBus; interface=org.freedesktop.DBus; member=NameAcquired"
# A resume, PrepareForSleep(false), is no sleep.
[[ -n ${STUB_QUIET:-} ]] && { echo "   boolean false"; exit 3; }
[[ -n ${STUB_NO_SIGNAL:-} ]] && exec sleep 30
# STUB_SIGNAL_AFTER: the PrepareForSleep comes that many seconds late.
[[ -n ${STUB_SIGNAL_AFTER:-} ]] && sleep "$STUB_SIGNAL_AFTER"
echo "signal time=2 sender=:1.1 member=PrepareForSleep"
echo "   boolean true"
exec sleep 30
SH
chmod 755 "$stub/busctl" "$stub/dbus-monitor"

failures=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }
now_ms() { printf '%s\n' $(( $(date +%s%N) / 1000000 )); }
wait_file_match() {
  local file="$1" pattern="$2" deadline
  deadline=$(( $(now_ms) + 5000 ))
  while true; do
    [[ -f $file ]] && grep -q -- "$pattern" "$file" && return 0
    (( $(now_ms) < deadline )) || return 1
    sleep 0.02
  done
}
wait_pid_waitable() {
  local pid="$1" timeout_ms="${2:-5000}" deadline state
  deadline=$(( $(now_ms) + timeout_ms ))
  while true; do
    state="$(ps -o stat= -p "$pid" 2>/dev/null || true)"
    [[ -z $state || $state == Z* ]] && return 0
    (( $(now_ms) < deadline )) || return 1
    sleep 0.02
  done
}

# watch_row NAME WANT_EXIT WANT_STDOUT WANT_STDERR STDIN [NAME=VALUE...]: the
# script's stdout lines joined by `|`. STDIN `secure` or `other` is written
# once the script announces the sleep; `closed` closes stdin at once;
# `silent` holds it open and writes nothing.
run_watch() { # SCRIPT STDIN [NAME=VALUE...]
  local path="$1" input="$2" fifo out err pid status=0 feed_fd
  shift 2
  out="$TMP_ROOT/run-$BASHPID.out"
  err="$TMP_ROOT/run-$BASHPID.err"
  case "$input" in
    closed)
      env -i PATH="$stub:/usr/bin:/bin" "$@" "$path" </dev/null
      ;;
    *)
      fifo="$TMP_ROOT/in-$BASHPID"
      mkfifo -- "$fifo"
      set +e
      env -i PATH="$stub:/usr/bin:/bin" "$@" "$path" <"$fifo" >"$out" 2>"$err" &
      pid=$!
      set -e
      exec {feed_fd}>"$fifo"
      if wait_file_match "$out" '^sleep budget_ms='; then
        if [[ $input != silent ]]; then
          printf '%s\n' "$input" >&"$feed_fd"
          exec {feed_fd}>&-
        elif ! wait_pid_waitable "$pid" 2000; then
          exec {feed_fd}>&-
        fi
      else
        exec {feed_fd}>&-
      fi
      wait "$pid" || status=$?
      [[ $input == silent ]] && exec {feed_fd}>&- 2>/dev/null || :
      cat -- "$out"
      cat -- "$err" >&2
      return "$status"
      ;;
  esac
}
watch_row() {
  local name="$1" want_exit="$2" want_out="$3" want_err="$4" input="$5" status=0 out err=""
  shift 5
  out="$(run_watch "${WATCH_SCRIPT:-$script}" "$input" "$@" 2>"$TMP_ROOT/err")" || status=$?
  out="${out//$'\n'/|}"
  [[ -s $TMP_ROOT/err ]] && IFS= read -r err <"$TMP_ROOT/err"
  if [[ $status == "$want_exit" && $out == "$want_out" && $err == "$want_err" ]]; then ok "$name"; else fail "$name: exit=$status want=$want_exit out=[$out] want=[$want_out] err=[$err] want=[$want_err]"; fi
}

# The budget rule: the window less a fifth of it, at least 1000 ms, capped at
# 12000 ms, 5 s when unreadable. A row's writer answers half a second after
# the script starts, once it announced the sleep; a silent one holds stdin
# open past the budget.
watch_row "logind's 5 s default leaves 4000 ms" 0 "ready budget_ms=4000|sleep budget_ms=4000|released reason=secure" "" secure STUB_WINDOW=5000000
watch_row "a 15 s window leaves 12000 ms" 0 "ready budget_ms=12000|sleep budget_ms=12000|released reason=secure" "" secure STUB_WINDOW=15000000
watch_row "a 30 s window is capped at 12000 ms" 0 "ready budget_ms=12000|sleep budget_ms=12000|released reason=secure" "" secure STUB_WINDOW=30000000
watch_row "a 2 s window keeps a second for logind" 0 "ready budget_ms=1000|sleep budget_ms=1000|released reason=secure" "" secure STUB_WINDOW=2000000
watch_row "an unreadable window reads as 5 s" 0 "ready budget_ms=4000|sleep budget_ms=4000|released reason=secure" "" secure
watch_row "a refusal releases the sleep as refused" 0 "ready budget_ms=4000|sleep budget_ms=4000|released reason=refused" "" refused STUB_WINDOW=5000000
watch_row "a preparation under way starts sleep without ready" 0 "sleep budget_ms=4000|released reason=secure" "" secure STUB_WINDOW=5000000 STUB_PREPARING=true STUB_NO_SIGNAL=1
# An unknown state keeps the inhibitor and the listener: the next sleep is
# still announced and waits for the lock.
watch_row "unknown preparation keeps the hook without ready" 0 "unconfirmed budget_ms=4000|sleep budget_ms=4000|released reason=secure" "" secure STUB_WINDOW=5000000 STUB_PREPARING=unknown
watch_row "an unreadable preparation keeps the hook without ready" 0 "unconfirmed budget_ms=4000|sleep budget_ms=4000|released reason=secure" "" secure STUB_WINDOW=5000000 STUB_PREPARING_UNREADABLE=1
# A state that turns readable is read again after recheck_s, 10 s, with no
# bus line, and a false then announces ready; the sleep 12 s in follows it.
watch_row "a preparation readable later announces ready" 0 "unconfirmed budget_ms=4000|ready budget_ms=4000|sleep budget_ms=4000|released reason=closed" "" closed STUB_WINDOW=5000000 STUB_PREPARING_LATER="$TMP_ROOT/later-row" STUB_SIGNAL_AFTER=12
watch_row "a silent dbus-monitor is refused" 1 "" "sleep-watch: refused: monitor=silent" closed STUB_WINDOW=5000000 STUB_SILENT=1
watch_row "a line other than secure is no confirmation" 0 "ready budget_ms=4000|sleep budget_ms=4000|released reason=timeout" "" other STUB_WINDOW=5000000
watch_row "the budget's end releases the sleep" 0 "ready budget_ms=250|sleep budget_ms=250|released reason=timeout" "" silent STUB_WINDOW=1250000
watch_row "a closed stdin releases the sleep" 0 "ready budget_ms=4000|sleep budget_ms=4000|released reason=closed" "" closed STUB_WINDOW=5000000
watch_row "dbus-monitor ending is refused" 1 "ready budget_ms=4000" "sleep-watch: refused: monitor=exited status=3" closed STUB_WINDOW=5000000 STUB_QUIET=1

# A dbus-monitor that ends at once, before the hook's first read of the
# coprocess's variables: a launcher sources the hook with a DEBUG trap
# that holds that read until the hook's child has ended, or 2 s, so the
# load-dependent order is forced. Prints `<exit>|<first stderr line>`.
late_reader_row() { # SCRIPT
  local launcher="$TMP_ROOT/late-reader" status=0 err=""
  cat >"$launcher" <<SH
#!/usr/bin/env bash
set -T
late_held=""
hold_late() {
  local pid=\$1 n=0 state
  while ((n < 100)); do
    state="\$(ps -o stat= -p "\$pid" 2>/dev/null || :)"
    [[ -z \$state || \$state == Z* ]] && return 0
    sleep 0.02
    n=\$((n + 1))
  done
}
trap '[[ \$BASHPID == "\$\$" && -z \$late_held && \$BASH_COMMAND == *MONITOR* ]] && { late_held=1; hold_late "\${MONITOR_PID:-0}"; }; :' DEBUG
. $(printf '%q' "$1")
SH
  chmod 755 "$launcher"
  env -i PATH="$stub:/usr/bin:/bin" STUB_WINDOW=5000000 STUB_EXIT_AT_ONCE=1 "$launcher" </dev/null >/dev/null 2>"$TMP_ROOT/late.err" || status=$?
  [[ -s $TMP_ROOT/late.err ]] && IFS= read -r err <"$TMP_ROOT/late.err"
  echo "$status|$err"
}
want_late="1|sleep-watch: refused: monitor=exited status=4"
got="$(late_reader_row "$script")"
if [[ $got == "$want_late" ]]; then ok "dbus-monitor ending at once is refused"; else fail "dbus-monitor ending at once is refused: got [$got] want [$want_late]"; fi

# TERM to the hook, as setpriv delivers when systemd-inhibit is stopped,
# ends its dbus-monitor with it: `gone`, or `alive` when the monitor
# outlived it. The monitor is found as the hook's child by its pid.
term_row() { # SCRIPT
  local path="$1" pid child="" state fifo="$TMP_ROOT/term.in" feed_fd
  rm -f -- "$fifo"
  mkfifo -- "$fifo"
  env -i PATH="$stub:/usr/bin:/bin" STUB_WINDOW=5000000 STUB_NO_SIGNAL=1 "$path" <"$fifo" >"$TMP_ROOT/term.out" 2>/dev/null &
  pid=$!
  exec {feed_fd}>"$fifo"
  wait_file_match "$TMP_ROOT/term.out" '^ready ' || :
  read -r child < <(ps -o pid= --ppid "$pid" || :)
  child="${child//[[:space:]]/}"
  kill -TERM "$pid" 2>/dev/null || :
  wait "$pid" 2>/dev/null || :
  exec {feed_fd}>&-
  if [[ -z $child ]]; then
    state=no-monitor
  elif wait_pid_waitable "$child"; then
    state=gone
  else
    state=alive
    kill -TERM "$child" 2>/dev/null || :
  fi
  echo "$state"
}
got="$(term_row "$script")"
if [[ $got == gone ]]; then ok "TERM ends the hook's dbus-monitor"; else fail "TERM ends the hook's dbus-monitor: got $got"; fi

# Must-fail controls, one per rule, each on a copy of the script.
control() { # NAME NEEDLE REPLACEMENT
  local copy="$TMP_ROOT/control-$1"
  python3 - "$script" "$copy" "$2" "$3" <<'PY'
import sys
source, target, needle, replacement = sys.argv[1:]
text = open(source).read()
assert text.count(needle) == 1, "control needle must occur once: " + needle
open(target, "w").write(text.replace(needle, replacement))
PY
  chmod 755 "$copy"
  WATCH_CONTROL="$copy"
}
control_row() { # NAME WANT_STDOUT STDIN [NAME=VALUE...]: passes when the copy misses WANT_STDOUT
  local name="$1" want_out="$2" input="$3" out
  shift 3
  out="$(run_watch "$WATCH_CONTROL" "$input" "$@" 2>/dev/null)" || true
  out="${out//$'\n'/|}"
  if [[ $out != "$want_out" ]]; then ok "control: $name"; else fail "control: $name passed the row"; fi
}
control no-cap 'if ((window < budget_cap_ms)); then echo "$window"; else echo "$budget_cap_ms"; fi' 'echo "$window"'
control_row "a copy with no cap" "ready budget_ms=12000|sleep budget_ms=12000|released reason=secure" secure STUB_WINDOW=30000000
control no-reserve 'window=$((window - (window / 5 > 1000 ? window / 5 : 1000)))' 'window=$((window - window / 5))'
control_row "a copy that keeps no second for logind" "ready budget_ms=1000|sleep budget_ms=1000|released reason=secure" secure STUB_WINDOW=2000000
control no-default '|| window=5000000' '|| window=1000000'
control_row "a copy with another default window" "ready budget_ms=4000|sleep budget_ms=4000|released reason=secure" secure
control any-reply '      *) echo "released reason=timeout" ;;' '      *) echo "released reason=secure" ;;'
control_row "a copy that takes any line for the confirmation" "ready budget_ms=4000|sleep budget_ms=4000|released reason=timeout" other STUB_WINDOW=5000000
control no-bound 'IFS= read -r -t "$budget_s" reply' 'IFS= read -r reply'
control_row "a copy with no bound on the wait" "ready budget_ms=250|sleep budget_ms=250|released reason=timeout" silent STUB_WINDOW=1250000
control no-preparing $'case "$preparing" in\n  "b true") sleep_once ;;' $'case "$preparing" in\n  "b true") ;;'
control_row "a copy that ignores a preparation under way" "sleep budget_ms=4000|released reason=closed" closed STUB_WINDOW=5000000 STUB_PREPARING=true STUB_QUIET=1
control early-ready $'case "$preparing" in\n  "b true") sleep_once ;;' $'case "$preparing" in\n  "b true") echo "ready budget_ms=$budget_ms"; sleep_once ;;'
control_row "a copy that announces ready before handling preparation" "sleep budget_ms=4000|released reason=secure" secure STUB_WINDOW=5000000 STUB_PREPARING=true STUB_NO_SIGNAL=1
control unknown-ready '  *) unconfirmed=true; echo "unconfirmed budget_ms=$budget_ms" ;;' '  *) echo "ready budget_ms=$budget_ms" ;;'
control_row "a copy that announces ready on unknown preparation" "unconfirmed budget_ms=4000|sleep budget_ms=4000|released reason=secure" secure STUB_WINDOW=5000000 STUB_PREPARING=unknown
control unknown-exit '  *) unconfirmed=true; echo "unconfirmed budget_ms=$budget_ms" ;;' '  *) exit 1 ;;'
control_row "a copy that drops the inhibitor on unknown preparation" "unconfirmed budget_ms=4000|sleep budget_ms=4000|released reason=secure" secure STUB_WINDOW=5000000 STUB_PREPARING=unknown
control no-recheck '      "b false") unconfirmed=false; echo "ready budget_ms=$budget_ms" ;;' '      "b false") ;;'
control_row "a copy that never reads an unconfirmed state again" "unconfirmed budget_ms=4000|ready budget_ms=4000|sleep budget_ms=4000|released reason=closed" closed STUB_WINDOW=5000000 STUB_PREPARING_LATER="$TMP_ROOT/later-control" STUB_SIGNAL_AFTER=12
control no-subscribe-wait 'IFS= read -r -t 2 line <&"$monitor_fd" || status=$?' ':'
control_row "a copy that reports ready before the listener answers" "" closed STUB_WINDOW=5000000 STUB_SILENT=1
control no-refused '      refused) echo "released reason=refused" ;;' '      refused) echo "released reason=timeout" ;;'
control_row "a copy that takes a refusal for a timeout" "ready budget_ms=4000|sleep budget_ms=4000|released reason=refused" refused STUB_WINDOW=5000000
control any-signal '[[ $line == *"boolean true"* ]] || continue' ':'
control_row "a copy that takes any bus line for a sleep" "ready budget_ms=4000" closed STUB_WINDOW=5000000 STUB_QUIET=1
control no-exit-trap "trap 'builtin kill -TERM -- %+ 2>/dev/null || :' EXIT" ':'
got="$(term_row "$WATCH_CONTROL")"
if [[ $got == alive ]]; then ok "control: a copy whose monitor outlives TERM"; else fail "control: a copy whose monitor outlives TERM got $got"; fi

control watcher-race 'coproc MONITOR { IFS= read -r _ || :; exec dbus-monitor' 'coproc MONITOR { exec dbus-monitor'
got="$(late_reader_row "$WATCH_CONTROL")"
if [[ $got != "$want_late" ]]; then ok "control: a copy whose dbus-monitor starts before the hook holds its pipe"; else fail "control: a copy whose dbus-monitor starts before the hook holds its pipe passed the row"; fi

if ((failures > 0)); then echo "test-lock-sleep-watch: failed=$failures"; exit 1; fi
echo "test-lock-sleep-watch: ok"
