#!/usr/bin/env bash
# Drive scripts/smoke/hypr-call.sh, the nested smoke's one hyprctl caller,
# its bound and the run's end when the compositor stops answering. Each
# case starts a child bash that sources scripts/smoke/verdict.sh and the
# file the way harness.sh does, with a sandbox under this suite's scratch
# directory, a stand-in hyprctl first on the PATH that shell_env hands the
# call, a bound of 1 s, a fault log the verdict reads, and a row whose
# lines run after the call only if the run did not end. The stand-in never
# answers, answers only once the bound's kill arrives, prints hyprctl's
# read-timeout lines and exits 6, exits 6 without them, or answers at once.
# It answers `-j monitors all`, the read a reload's check sends first, from
# the case's listing: a lit output, FALLBACK alone or beside one, a reply
# that does not parse, or a failed read; in the FALLBACK and failure modes
# it says RELOAD-REACHED on stderr when a reload reaches it. Each case pins
# the child's exit status, the lines it prints and does not print, and the
# most calls that may reach the stand-in. A child still running at hang_s
# fails as a hang; no case judges how long its child took. The controls at
# the end plant one defect per rule in a copy of the file and require the
# case that rule owns to go red.
#
# The child gets an explicit environment and stdin from /dev/null. Nothing
# here starts Hyprland; the suite signals only processes it started.
# The shell_answers cases execute the harness's start_shell identity check
# against owned sleep executables, including Nix's full wrapper name.
#
# Exit 0 when every case and control holds, 1 otherwise.
set -euo pipefail
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
hypr_call="$repo/scripts/smoke/hypr-call.sh"
verdict="$repo/scripts/smoke/verdict.sh"

# The EXIT trap is armed only on the directory mktemp made: an empty or
# non-directory answer never reaches rm -rf.
tmp="$(mktemp -d)" || { echo "test-smoke-hypr-bound: scratch=mktemp-failed" >&2; exit 1; }
[[ -d $tmp && ! -L $tmp ]] || { echo "test-smoke-hypr-bound: scratch=not-a-directory value=[$tmp]" >&2; exit 1; }
tmp="$(cd -- "$tmp" && pwd -P)"
trap 'rm -rf -- "${tmp:?}"' EXIT
failures=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }

# The stand-in hyprctl logs its argv and acts as its case's mode file says.
mkdir -p -- "$tmp/home"
# A reload's check runs node. node on PATH may be a version-manager shim
# that fails under the case's HOME, so the child's PATH leads with the
# binary it resolves to, as the harness's world PATH does.
node_bin="$(node -e 'process.stdout.write(process.execPath)')" || { echo "test-smoke-hypr-bound: node=unresolved" >&2; exit 1; }
mkdir -p -- "$tmp/node"
ln -s -- "$node_bin" "$tmp/node/node"
cat >"$tmp/hyprctl" <<'SH'
#!/usr/bin/env bash
dir="${0%/*}/.."
printf '%s\n' "$*" >>"$dir/calls"
mode="$(<"$dir/mode")"
if [[ $* == "-i test -j monitors all" ]]; then
  [[ $mode != monitors-failed ]] || exit 3
  cat -- "$dir/monitors"
  exit 0
fi
case "$mode" in
  fallback-alone|fallback-beside|monitors-unparsed|monitors-failed)
    printf 'RELOAD-REACHED\n' >&2; printf 'ok\n' ;;
  silent) exec sleep infinity ;;
  deaf) trap '' TERM; while :; do sleep 1; done ;;
  read-timeout) printf "Hyprland IPC didn't respond in time\nCouldn't read (6)\n"; exit 6 ;;
  refused) printf 'Couldn'\''t connect to the socket\n'; exit 6 ;;
  answer) printf 'ok\n\n\n[]\n\n'; printf 'stand-in stderr\n' >&2 ;;
  *) exit 99 ;;
esac
SH
chmod 755 "$tmp/hyprctl"

# The child: what harness.sh sets up before its first hypr call, then the
# case's row, then the verdict. The minimal smoke_finish is harness.sh's
# without the log tails it prints first. `subshell` sources it all inside
# ( ... ), as scripts/qml-smoke.sh --first-bar-runs does, and the parent
# goes on after it.
cat >"$tmp/child.sh" <<'SH'
set -euo pipefail
case_dir="$1" hypr_call="$2" verdict="$3" row="$4" shape="$5" repo="$6"
run() {
  source "$verdict"
  sandbox="$case_dir/sandbox"
  shell_env=(env PATH="$case_dir/bin:$PATH")
  signature=test
  ok() { printf '  ok    %s\n' "$*"; }
  expect() {
    local label="$1" want="$2" got status=0
    shift 2
    got="$("$@")" || status=$?
    if [[ $status -ne 0 ]]; then fail "$label: command failed: $*"
    elif [[ $got == "$want" ]]; then ok "$label"
    else fail "$label: got $got"; fi
  }
  smoke_finish() {
    local status=0
    smoke_verdict "$failures" "$behaviour_failures" "$sandbox/hyprland.log" || status=$?
    exit "$status"
  }
  source "$hypr_call"
  hypr_bound_s=1
  source "$row"
  smoke_finish
}
if [[ $shape == subshell ]]; then
  set +e
  ( run )
  status=$?
  set -e
  echo "PARENT-CONTINUED status=$status"
  exit 0
fi
run
SH

# The rows. The verdict's fault log is planted in every case, so a stall
# the verdict excused as a sandbox fault would read not-measured.
mkdir -p -- "$tmp/rows"
fault='ERR from aquamarine ]: Output WAYLAND-1: pending state rejected: swapchain failed reconfiguring'
cat >"$tmp/rows/expect.sh" <<'SH'
expect "the nested instance reloads" ok hypr reload config-only
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/answer.sh" <<'SH'
status=0
hypr --batch 'reload config-only ; j/configerrors' >"$case_dir/got" 2>"$case_dir/err" || status=$?
echo "hypr-status=$status"
if cmp -s -- "$case_dir/got" "$case_dir/want"; then echo BYTE-EXACT; fi
if [[ "$(<"$case_dir/err")" == "stand-in stderr" ]]; then echo STDERR-PASSED; fi
if [[ ! -e $sandbox/smoke-aborted ]]; then echo NO-STALL; fi
if ! compgen -G "$sandbox/hypr-*.out" >/dev/null; then echo NO-CAPTURE-LEFT; fi
while IFS= read -r call; do echo "CALLED $call"; done <"$case_dir/calls"
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/reload.sh" <<'SH'
status=0
reply="$(hypr reload config-only)" || status=$?
echo "hypr-status=$status"
if grep -qxF -- '-i test reload config-only' "$case_dir/calls"; then echo RELOAD-SENT; fi
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/batch-reload.sh" <<'SH'
reply="$(hypr --batch 'j/version ; reload config-only')" || true
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/refused.sh" <<'SH'
status=0
hypr version >/dev/null || status=$?
echo "hypr-status=$status"
if [[ ! -e $sandbox/smoke-aborted ]]; then echo NO-STALL; fi
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/substitution.sh" <<'SH'
got="$(for _ in 1 2 3 4 5 6 7 8; do hypr -j monitors || true; done)" || true
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/pipeline.sh" <<'SH'
hypr -j monitors | cat >/dev/null || true
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/process.sh" <<'SH'
read -r got < <(hypr -j monitors) || true
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/geometry.sh" <<'SH'
row_class=geometry
expect "the nested instance reloads" ok hypr reload config-only
echo ROW-KEPT-RUNNING
SH
cat >"$tmp/rows/operation.sh" <<'SH'
got="$(smoke_abort 'output-create: cleanup=unproved output=SMOKE-TEST')" || true
echo ROW-KEPT-RUNNING
SH

stall_line() { printf '  FAIL  the nested compositor stopped answering: hyprctl %s: %s; the run ends here' "$1" "$2"; }
refusal_line() { printf '  FAIL  hypr-reload: refused cause=%s request=[%s]; the run ends here' "$1" "$2"; }
fallback_line="$(refusal_line '[fallback=listed]' 'reload config-only')"
batch_fallback_line="$(refusal_line '[fallback=listed]' '--batch j/version ; reload config-only')"
read_failed_line="$(refusal_line 'monitors-read status=3' 'reload config-only')"
# monitor NAME WIDTH DISABLED: one output as `hyprctl -j monitors all`
# prints the fields MonitorLogic.parseOutputs reads.
monitor() {
  printf '{"id":0,"name":"%s","description":"","make":"","model":"","serial":"","width":%s,"height":%s,"refreshRate":60.0,"x":0,"y":0,"scale":1,"transform":0,"vrr":false,"disabled":%s,"currentFormat":"XRGB8888","mirrorOf":"none","availableModes":[],"colorManagementPreset":"srgb","sdrBrightness":1,"sdrSaturation":1}' "$1" "$2" "$2" "$3"
}
silent_line="$(stall_line 'reload config-only' 'no answer within 1s')"
monitors_line="$(stall_line '-j monitors' 'no answer within 1s')"
read_line="$(stall_line 'reload config-only' 'hyprctl read timed out after 5s')"

# A child whose call has no bound never ends. This one stops it, well past
# the 1 s bound and its 2 s kill-after, even for the eight bounds in a row
# of the substitution control.
hang_s=30

# run_case FILE ROW: true when the child, sourcing the copy FILE of
# hypr-call.sh, ends with the row's status and no more hyprctl calls than the
# row allows, prints each wanted line and no line holding a refused text. It
# prints why not.
run_case() {
  local file="$1" label mode row shape want_status max_calls wants refuses
  IFS='|' read -r label mode row shape want_status max_calls wants refuses <<<"$2"
  local dir out status=0 calls line reasons=() want=() refuse=()
  dir="$(mktemp -d "$tmp/case.XXXXXX")"
  mkdir -p -- "$dir/bin" "$dir/sandbox"
  cp -- "$tmp/hyprctl" "$dir/bin/hyprctl"
  printf '%s\n' "$mode" >"$dir/mode"
  case "$mode" in
    fallback-alone) printf '[%s,%s]\n' "$(monitor WAYLAND-1 1080 true)" "$(monitor FALLBACK 0 false)" ;;
    fallback-beside) printf '[%s,%s]\n' "$(monitor WAYLAND-1 1080 false)" "$(monitor FALLBACK 0 false)" ;;
    monitors-unparsed) printf 'unread\n' ;;
    *) printf '[%s]\n' "$(monitor WAYLAND-1 1080 false)" ;;
  esac >"$dir/monitors"
  printf '%s\n' "$fault" >"$dir/sandbox/hyprland.log"
  printf 'ok\n\n\n[]\n\n' >"$dir/want"
  : >"$dir/calls"
  out="$(timeout -k 1 "$hang_s" env -i PATH="$tmp/node:$PATH" HOME="$tmp/home" LC_ALL=C \
    "$BASH" "$tmp/child.sh" "$dir" "$file" "$verdict" "$tmp/rows/$row.sh" "$shape" "$repo" </dev/null 2>&1)" || status=$?
  if [[ $status -eq 124 || $status -eq 137 ]]; then
    reasons+=("hang: the child still ran after ${hang_s}s")
  elif [[ $status -ne $want_status ]]; then
    reasons+=("status=$status want=$want_status")
  fi
  calls="$(wc -l <"$dir/calls")"
  [[ $calls -le $max_calls ]] || reasons+=("calls=$calls max=$max_calls")
  IFS='~' read -r -a want <<<"$wants"
  IFS='~' read -r -a refuse <<<"$refuses"
  for line in "${want[@]}"; do
    grep -qxF -- "$line" <<<"$out" || reasons+=("missing line: [$line]")
  done
  for line in "${refuse[@]}"; do
    [[ $out != *"$line"* ]] || reasons+=("refused text printed: [$line]")
  done
  [[ ${#reasons[@]} -eq 0 ]] && return 0
  printf '%s:' "$label"
  printf ' %s;' "${reasons[@]}"
  printf '\n'
  return 1
}

# Rows: label | stand-in mode | row | `plain` or `subshell` | status |
# the most hyprctl calls that may reach the stand-in | wanted lines,
# `~`-delimited | refused texts, `~`-delimited. A reload is two calls, its
# monitors read first. The count is a maximum, since on a loaded host the
# 1 s bound can end a call before the stand-in logged it.
cases=(
  "a call that never returns ends the run|silent|expect|plain|1|2|$silent_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~status=not-measured"
  "a call that outlives the bound's TERM ends the run|deaf|expect|plain|1|2|$silent_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~status=not-measured"
  "hyprctl's own read timeout ends the run|read-timeout|expect|plain|1|2|$read_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~status=not-measured"
  "an answer is copied byte for byte and the row goes on|answer|answer|plain|0|2|hypr-status=0~BYTE-EXACT~STDERR-PASSED~NO-STALL~NO-CAPTURE-LEFT~CALLED -i test -j monitors all~CALLED -i test --batch reload config-only ; j/configerrors~ROW-KEPT-RUNNING~qml-smoke: ok|FAIL"
  "exit 6 without the read-timeout line is no stall|refused|refused|plain|0|1|hypr-status=6~NO-STALL~ROW-KEPT-RUNNING~qml-smoke: ok|FAIL"
  "a stall in a command substitution ends the run and later calls never reach hyprctl|silent|substitution|plain|1|1|$monitors_line~qml-smoke: failed=1|ROW-KEPT-RUNNING"
  "a stall in a pipeline ends the run|silent|pipeline|plain|1|1|$monitors_line~qml-smoke: failed=1|ROW-KEPT-RUNNING"
  "a stall in a process substitution ends the run|silent|process|plain|1|1|$monitors_line~qml-smoke: failed=1|ROW-KEPT-RUNNING"
  "a stall in a geometry row is a behaviour failure|silent|geometry|plain|1|2|$silent_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~status=not-measured"
  "a stall in a harness sourced inside a subshell ends the subshell only|silent|expect|subshell|0|2|$silent_line~qml-smoke: failed=1~PARENT-CONTINUED status=1|ROW-KEPT-RUNNING"
  "an unproved fixture release ends the run from a command substitution|answer|operation|plain|1|0|qml-smoke: failed=1|ROW-KEPT-RUNNING~status=not-measured"
  "a reload while FALLBACK is listed alone ends the run before it is sent|fallback-alone|reload|plain|1|1|$fallback_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~RELOAD-REACHED~status=not-measured"
  "a reload while FALLBACK stays beside a lit output ends the run before it is sent|fallback-beside|reload|plain|1|1|$fallback_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~RELOAD-REACHED~status=not-measured"
  "a batch that holds a reload while FALLBACK is listed ends the run before it is sent|fallback-alone|batch-reload|plain|1|1|$batch_fallback_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~RELOAD-REACHED~status=not-measured"
  "a failed monitors read refuses the reload|monitors-failed|reload|plain|1|1|$read_failed_line~qml-smoke: failed=1|ROW-KEPT-RUNNING~RELOAD-REACHED~status=not-measured"
  "a monitors reply that does not parse refuses the reload|monitors-unparsed|reload|plain|1|1|qml-smoke: failed=1|ROW-KEPT-RUNNING~RELOAD-REACHED~status=not-measured"
  "a reload with a lit output and no FALLBACK is sent|answer|reload|plain|0|2|hypr-status=0~RELOAD-SENT~ROW-KEPT-RUNNING~qml-smoke: ok|FAIL"
)
for row in "${cases[@]}"; do
  if detail="$(run_case "$hypr_call" "$row")"; then ok "${row%%|*}"; else fail "${row%%|*}"; printf '        %s\n' "$detail"; fi
done

# mutate OLD NEW OUT: a copy of hypr-call.sh with OLD, which must occur
# once, replaced by NEW.
mutate() {
  local text rest count
  text="$(<"$hypr_call")"
  rest="${text//"$1"/}"
  count=$(( (${#text} - ${#rest}) / ${#1} ))
  if [[ $count -ne 1 ]]; then
    printf '        mutation matched %s times: %s\n' "$count" "$1"
    return 1
  fi
  printf '%s\n' "${text/"$1"/"$2"}" >"$3"
  cmp -s -- "$hypr_call" "$3" && { printf '        mutation left the file unchanged: %s\n' "$1"; return 1; }
  return 0
}

# Rows: label @ text @ replacement @ the case label that must go red. A
# field holds no `@`, the separator.
controls=(
  "the call is unbounded@timeout -k 2 \"\$hypr_bound_s\" hyprctl@hyprctl@a call that never returns ends the run"
  "a stall does not signal the harness shell@kill -USR1 -- \"\$harness_pid\"@:@a call that never returns ends the run"
  "a stall keeps the row's class@  row_class=behaviour@  :@a stall in a geometry row is a behaviour failure"
  "the harness shell is named by \$\$@harness_pid=\$BASHPID@harness_pid=\$\$@a stall in a harness sourced inside a subshell ends the subshell only"
  "a call after a stall reaches hyprctl@[[ ! -e \$sandbox/smoke-aborted ]] || return 1@:@a stall in a command substitution ends the run and later calls never reach hyprctl"
  "the bound's kill is no stall@\$status -eq 124 || \$status -eq 137@\$status -eq 124@a call that outlives the bound's TERM ends the run"
  "hyprctl's read timeout is no stall@grep -qF \"Hyprland IPC didn't respond in time\"@grep -qF \"no such line\"@hyprctl's own read timeout ends the run"
  "every exit 6 is a stall@\$status -eq 6 ]] && grep@\$status -eq 6 ]] || grep@exit 6 without the read-timeout line is no stall"
  "a reload goes unchecked@&& ! hypr_reload_clear \"\$*\"; then return 1; fi@&& false; then return 1; fi@a reload while FALLBACK is listed alone ends the run before it is sent"
  "a batch's reload goes unchecked@      --batch) batch=true ;;@      --batch) ;;@a batch that holds a reload while FALLBACK is listed ends the run before it is sent"
  "a failed monitors read lets the reload through@  if [[ \$status -ne 0 ]]; then@  if false; then@a failed monitors read refuses the reload"
  "the answer is not copied byte for byte@  cat -- \"\$out\" || copied=\$?@  printf '%s\\n' \"\$(<\"\$out\")\" || copied=\$?@an answer is copied byte for byte and the row goes on"
)
for i in "${!controls[@]}"; do
  IFS='@' read -r label old new target <<<"${controls[i]}"
  mutant="$tmp/mutant-$i.sh"
  if ! mutate "$old" "$new" "$mutant"; then fail "control: $label"; continue; fi
  row=""
  for candidate in "${cases[@]}"; do [[ ${candidate%%|*} == "$target" ]] && row="$candidate"; done
  if [[ -z $row ]]; then fail "control: $label names no case: $target"; continue; fi
  if detail="$(run_case "$mutant" "$row")"; then
    fail "control: $label left '$target' green"
  else
    ok "control: $label"
    printf '  CONTROL  %s\n' "$detail"
  fi
done

# Read the production function without starting the sandbox it lives in.
identity="$tmp/identity"
mkdir -p "$identity/tree/bin" "$identity/runtime/quickshell/by-id/fixture"
sed -n -e '/^in_harness_tree() {/,/^}/p' -e '/^shell_answers() {/,/^}/p' \
  "$repo/scripts/smoke/harness.sh" >"$identity/functions.sh"
for name in in_harness_tree shell_answers; do
  [[ $(grep -c "^$name() {" "$identity/functions.sh") == 1 ]] || { fail "$name extraction"; exit 1; }
done
cat >"$identity/tree/bin/vgshell" <<'SH'
#!/usr/bin/env bash
[[ $1 == pid ]] || exit 2
printf '%s\n' "$FIXTURE_PID"
SH
chmod 755 "$identity/tree/bin/vgshell"
touch "$identity/runtime/quickshell/by-id/fixture/log.log"
for name in qs quickshell .quickshell-wrapped unrelated; do
  cp -- "$(command -v sleep)" "$identity/$name"
done
cat >"$identity/driver.sh" <<'SH'
set -euo pipefail
functions="$1" root="$2" name="$3" relation="$4" want="$5"
fixture_pid="" other_pid=""
cleanup() {
  local pid
  for pid in "$fixture_pid" "$other_pid"; do
    [[ -n $pid ]] || continue
    kill -- "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
}
trap cleanup EXIT
"$root/$name" infinity &
fixture_pid=$!
ready=false
for _ in {1..100}; do
  if [[ $(readlink "/proc/$fixture_pid/exe") == "$root/$name" ]]; then ready=true; break; fi
  sleep 0.01
done
[[ $ready == true ]] || exit 2
shell_pid=$BASHPID
case "$relation" in
  exec) shell_pid="$fixture_pid" ;;
  other) "$root/qs" infinity & other_pid=$!; shell_pid="$other_pid" ;;
esac
shell_env=(env FIXTURE_PID="$fixture_pid")
timeout_s=1 rt_dir="$root/runtime" shell_qs_pid="" instance_log="" identity_failures=0
shell_pids_started=()
ipc() { echo ok; }
qs_list() { printf '[{"pid":%s,"id":"fixture"}]\n' "$fixture_pid"; }
py_reply() { python3 -c "$@"; }
display_record_call() { :; }
ok() { :; }
fail() { identity_failures=$((identity_failures + 1)); }
source "$functions"
status=0
shell_answers "$root/tree" /dev/null || status=$?
[[ $status == "$want" ]] || { echo "identity=$name relation=$relation status=$status want=$want"; exit 1; }
if [[ $want == 0 ]]; then
  [[ $shell_qs_pid == "$fixture_pid" && $identity_failures == 0 && ${shell_pids_started[*]} == "$fixture_pid" ]]
else
  [[ -z $shell_qs_pid && $identity_failures == 1 && ${#shell_pids_started[@]} == 0 ]]
fi
SH
identity_case() {
  env -i PATH="$identity/tree/bin:$PATH" HOME="$tmp/home" LC_ALL=C \
    "$BASH" "$identity/driver.sh" "$1" "$identity" "$2" "$3" "$4" </dev/null
}
identity_cases=(
  'qs|child|0'
  'quickshell|child|0'
  '.quickshell-wrapped|child|0'
  '.quickshell-wrapped|exec|0'
  'unrelated|child|1'
  'qs|other|1'
)
for row in "${identity_cases[@]}"; do
  IFS='|' read -r name relation want <<<"$row"
  if identity_case "$identity/functions.sh" "$name" "$relation" "$want"; then
    ok "shell identity: $name $relation"
  else
    fail "shell identity: $name $relation"
  fi
done

# Restore the faulty comm read in the disposable function, keeping the
# full accepted names: Linux truncates the wrapper name before the check.
old='readlink -- "/proc/$qs_pid/exe"'
new='cat -- "/proc/$qs_pid/comm"'
text="$(<"$identity/functions.sh")"
rest="${text//"$old"/}"
if (( (${#text} - ${#rest}) / ${#old} != 1 )); then
  fail 'shell identity control: mutation match count'
else
  printf '%s\n' "${text/"$old"/"$new"}" >"$identity/mutant.sh"
  if identity_case "$identity/mutant.sh" .quickshell-wrapped child 0; then
    fail 'shell identity control: truncated comm accepted'
  else
    ok 'shell identity control: truncated comm rejected the Nix wrapper'
  fi
fi

if [[ $failures -gt 0 ]]; then
  echo "test-smoke-hypr-bound: failed=$failures"
  exit 1
fi
echo "test-smoke-hypr-bound: ok"
