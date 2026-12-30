#!/usr/bin/env bash
# Pins nested_input_check in scripts/smoke/harness.sh, the one display
# check every smoke and shot input helper runs before its tool, and each
# helper's call to it, including display clients. The check passes when shell_env
# starts from an empty environment and names the socket the harness
# started; any other shell_env gets the keyed refusal
# `nested-input: refused tool=TOOL ...` and no tool runs.
#
# Display-client controls name the host runtime directory in shell_env.
# The terminal control inherits it, then builds the final client environment
# from those inherited display values. The outer test has no live names.
# Each case runs code extracted from the real file in a clean bash whose
# environment carries no WAYLAND_DISPLAY, DISPLAY or HYPRLAND_INSTANCE_
# SIGNATURE, with recording stubs first on PATH (wtype, wl-copy) and at
# $sandbox/click, $sandbox/keyboard and $sandbox/keyboard-silent, so a
# guard the stub does not see reaches no display either. A helper's other
# commands that the case does not define succeed and print `10 20`
# (command_not_found_handle), a point every coordinate reader accepts, so
# only the guard stands between the helper and its tool. The rule cases
# run type_keys over the table of shell_env forms; the helper cases run
# each helper with shell_env naming the nested socket's name in the host
# runtime directory, as wayland-1 can on a live session. The controls at the end plant one defect per rule in a copy of
# the check and one per helper in a copy of that helper, and require the
# case each defect owns to go red.
#
# The first-question cases run start_shell and adopt_shell over a stand-in
# shell that asks its first question late and gives it the keyboard later
# still, both counted in reads of the shell, never in time. Each reads
# which surface took the start's key and which the row's next key.
#
# Exit 0 when every case and control holds, 1 otherwise.
set -euo pipefail
unset WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY HYPRLAND_INSTANCE_SIGNATURE

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"

tmp="$(mktemp -d)" || { echo "test-smoke-input-guard: scratch=mktemp-failed" >&2; exit 1; }
[[ -d $tmp && ! -L $tmp ]] || { echo "test-smoke-input-guard: scratch=not-a-directory value=[$tmp]" >&2; exit 1; }
tmp="$(cd -- "$tmp" && pwd -P)" || { echo "test-smoke-input-guard: scratch=resolve-failed" >&2; exit 1; }
trap 'rm -rf -- "${tmp:?}"' EXIT
# Case words split on spaces, so the paths they name hold none.
[[ $tmp != *[[:space:]]* ]] || { echo "test-smoke-input-guard: scratch=has-space value=[$tmp]" >&2; exit 1; }

failures=0
ok() { printf '  ok    %s\n' "$*"; }
fail() { failures=$((failures + 1)); printf '  FAIL  %s\n' "$*"; }

# extract FILE SPEC NEEDLE OUT: the unit SPEC names in FILE, written to OUT.
# fn:NAME is a function, at any indent; block:PREFIX runs from the line
# that starts with PREFIX to the `fi` at its indent; case:LINE is a case
# arm from that exact line to its first line ending `;;`, wrapped in a case
# that selects it.
# line:LINE extracts exactly that call, including a call in a planted row.
# The unit's anchor occurs once in FILE and the unit holds NEEDLE, the
# tool call the guard stands before.
extract() {
  python3 - "$@" <<'PY'
import re, sys
from pathlib import Path
path, spec, needle, out = sys.argv[1:]
lines = Path(path).read_text().split("\n")
kind, _, name = spec.partition(":")
if kind == "fn":
    hits = [i for i, l in enumerate(lines) if re.match(r"\s*" + re.escape(name) + r"\(\) \{", l)]
elif kind in ("block", "statement", "writer", "span"):
    hits = [i for i, l in enumerate(lines) if l.startswith(name)]
else:
    hits = [i for i, l in enumerate(lines) if l == name]
if len(hits) != 1:
    sys.exit("test-smoke-input-guard: extract=anchor-count value=%d spec=[%s] file=%s" % (len(hits), spec, path))
start = hits[0]
indent = lines[start][: len(lines[start]) - len(lines[start].lstrip())]
end = None
if kind == "statement":
    end = start
    if "=(" in lines[start]:
        while not lines[end].rstrip().endswith(")"):
            end += 1
    else:
        while lines[end].endswith("\\"):
            end += 1
elif kind == "writer":
    start = next(i for i in range(start - 1, -1, -1) if lines[i] == "  {")
    end = next(i for i in range(start + 1, len(lines)) if lines[i].startswith('  } >"$tui_terminal"'))
    if lines[end + 1] == '  chmod 755 "$tui_terminal"':
        end += 1
elif kind == "span":
    end = next(i for i in range(start, len(lines)) if needle in lines[i])
elif kind == "line" or (kind == "fn" and lines[start].rstrip().endswith("}")):
    end = start
else:
    close = {"fn": indent + "}", "block": indent + "fi"}.get(kind)
    heredoc = None
    for i in range(start + 1, len(lines)):
        if heredoc is not None:
            if lines[i] == heredoc:
                heredoc = None
            continue
        marker = re.search(r"<<-?['\"]?(\w+)['\"]?", lines[i])
        if marker:
            heredoc = marker.group(1)
            continue
        if (close is not None and lines[i] == close) or (kind == "case" and lines[i].endswith(";;")):
            end = i
            break
if end is None:
    sys.exit("test-smoke-input-guard: extract=no-end spec=[%s] file=%s" % (spec, path))
unit = "\n".join(lines[start : end + 1])
if needle not in unit:
    sys.exit("test-smoke-input-guard: extract=no-tool-call needle=[%s] spec=[%s]" % (needle, spec))
if kind == "writer":
    unit = "fixture_writer() {\n" + unit + "\n}"
if kind == "case":
    unit = "case %s in\n%s\nesac" % (name.strip()[:-1], unit)
Path(out).write_text(unit + "\n")
PY
}

units="$tmp/units"
mkdir -p -- "$units"
harness="$repo/scripts/smoke/harness.sh"
extract "$harness" fn:nested_input_check 'fail "nested-input: refused tool=$1 ' "$units/check.sh" || exit 1
extract "$harness" fn:type_keys '"${shell_env[@]}" wtype "$@"' "$units/type-keys.sh" || exit 1
extract "$harness" fn:smoke_failure_focus 'failure-focus' "$units/failure-focus.sh" || exit 1
{
  printf 'source "$SOURCE_REPO/scripts/smoke/verdict.sh"\n'
  cat -- "$units/failure-focus.sh" "$units/type-keys.sh"
} >"$units/focus-check.sh"
extract "$harness" fn:ipc_call_last 'ipc_timeout_log' "$units/ipc-read.sh" || exit 1
extract "$harness" fn:spawn_display 'spawn "$log" "${shell_env[@]}" "$@"' "$units/spawn-display.sh" || exit 1
extract "$harness" fn:spawn 'setsid "$@"' "$units/spawn.sh" || exit 1
extract "$harness" fn:write_display_client 'exec "${shell_env[@]}" "$@"' "$units/display-client.sh" || exit 1
# These are the real producer prefixes, with only fixture paths supplied below.
extract "$harness" statement:sandbox_env= 'VGS_TEST_RUN=1' "$units/sandbox-env.sh" || exit 1
extract "$harness" statement:shell_start_words= 'MALLOC_CONF=' "$units/start-words.sh" || exit 1
extract "$harness" 'statement:shell_env=("${sandbox_env[@]}"' 'HYPRLAND_INSTANCE_SIGNATURE=' "$units/shell-env.sh" || exit 1
extract "$repo/scripts/smoke/rows/greeter.sh" statement:greeter_env= 'XDG_STATE_HOME=' "$units/greeter-env.sh" || exit 1
extract "$repo/scripts/smoke/rows/share-picker.sh" statement:share_portal_env= 'PIPEWIRE_CONFIG_DIR=' "$units/share-env.sh" || exit 1
extract "$repo/scripts/smoke/rows/start.sh" statement:start_env= 'WAYLAND_DISPLAY=' "$units/start-env.sh" || exit 1

# make_world DIR: DIR/bin and DIR/sandbox, each tool a stub that records
# its name, arguments and display in DIR/calls.
make_world() {
  local dir="$1" tool
  mkdir -p -- "$dir/bin" "$dir/sandbox" "$dir/rt" "$dir/host" || return 1
  for tool in bin/wtype bin/wl-copy bin/wl-paste bin/qs bin/grim bin/bwrap bin/ghostty bin/kitty sandbox/backend-client sandbox/click sandbox/keyboard sandbox/keyboard-silent sandbox/toplevel sandbox/lock-client; do
    printf '#!%s\nprintf %q "${0##*/}" "$*" "${WAYLAND_DISPLAY:-}" "${XDG_RUNTIME_DIR:-}" >>%q\n' \
      "$BASH" 'tool=%s args=%s display=%s runtime=%s\n' "$dir/calls" >"$dir/$tool" || return 1
    printf 'printf "%%s\n" "${VGS_TEST_RUN:-}" >%q\n' "$dir/test-run" >>"$dir/$tool" || return 1
    printf 'printf "%%s\n" "instance=${HYPRLAND_INSTANCE_SIGNATURE:-} xdisplay=${DISPLAY:-} wayland-socket=${WAYLAND_SOCKET:-}" >%q\n' "$dir/client-env" >>"$dir/$tool" || return 1
    chmod 755 "$dir/$tool" || return 1
  done
  # The shader sampler is not a display client. Keep it off real devices
  # while the controls exercise the scene's display guard.
  printf '#!/bin/sh\nexit 127\n' >"$dir/bin/nvidia-smi" || return 1
  chmod 755 "$dir/bin/nvidia-smi" || return 1
  mkdir -p -- "$dir/sandbox/bin" "$dir/sandbox/plugin/tui" "$dir/sandbox/repo/bin" "$dir/sandbox/repo/shell/plugins/vgs.jarvis/tui" || return 1
  cp -- "$dir/sandbox/toplevel" "$dir/sandbox/bin/vgshell" || return 1
  cp -- "$dir/sandbox/toplevel" "$dir/sandbox/repo/bin/vgshell" || return 1
  : >"$dir/sandbox/plugin/tui/clone-voice.sh" || return 1
  : >"$dir/sandbox/repo/shell/plugins/vgs.jarvis/tui/clone-voice.sh" || return 1
  printf '#!%s\nfor ((i=0; i<100; i++)); do [[ ! -e %q ]] || exit 0; sleep 0.01; done\nexit 1\n' \
    "$BASH" "$dir/calls" >"$dir/bin/vgshell-tui" || return 1
  chmod 755 "$dir/bin/vgshell-tui"
}

# run_world DIR CHECK UNIT WORDS CALL [PREP]: CALL in a clean bash that has
# sourced CHECK and UNIT, with shell_env set from WORDS; fail appends to
# DIR/fails. Prints the exit status.
run_world() {
  local dir="$1" status=0
  env -i PATH="$dir/bin:$PATH" HOME="$dir" LC_ALL=C TMPDIR="$dir" \
    CASE_WORDS="$4" CASE_CALL="$5" CASE_PREP="${6:-:}" CASE_DIR="$dir" UNITS="$units" SOURCE_REPO="$repo" timeout 15 "$BASH" -c '
    set -euo pipefail
    # A held drag runs its tool in a coproc, which can outlive a helper
    # that returns early; the world waits for it, so its call is recorded
    # before the case reads the calls.
    trap wait EXIT
    fail() { printf "%s\n" "$*" >>"$CASE_DIR/fails"; }
    # It reads its input first, so a reader before it in a pipe ends whole.
    command_not_found_handle() { cat >/dev/null; echo 10 20; }
    # Exercise the real session spawn. The exit trap reaps it before the
    # outer case reads the stub record. Only controls use the bypass.
    pgids=()
    # loads: scripts/smoke/*.sh -- the case sources functions it extracts from the harness helpers
    source "$3"
    # loads: scripts/smoke/*.sh -- the case sources functions it extracts from the harness helpers
    source "$4"
    unguarded_display_spawn() {
      local log="$1"; shift
      local -a prefix=()
      while [[ $1 != -- ]]; do prefix+=("$1"); shift; done
      shift
      spawn "$log" "${prefix[@]}" "$@"
    }
    nested_socket=wayland-1 rt_dir="$CASE_DIR/rt" signature=nested-instance sandbox="$CASE_DIR/sandbox" home="$CASE_DIR"
    mon_w=100 mon_h=100 pointer_at="" failures=0
    layout_size() { echo 0 0 100 100; }
    dir="$sandbox" shader=fixture orb_style="" orb_reduced=0 base_path="$PATH"
    share_world="$sandbox" traffic_dir="$sandbox"
    tui_record="$sandbox/terminal.calls" tui_refused="$sandbox/refused" tui_fixtures="$sandbox/fixtures"
    tui_terminal="$sandbox/terminal" tui_terminal_written="$sandbox/terminal-written"
    repo="$sandbox/repo" checkout="$sandbox/repo" source_repo="$sandbox/repo"
    shim="$CASE_DIR/bin" node_bin="$CASE_DIR/bin/node" shell_start_path="$CASE_DIR/bin:$PATH" devices_env_words=()
    share_pipewire_dir="$rt_dir/share-pipewire" share_fixture="$sandbox/share-fixture"
    greeter_fixtures="$sandbox/greeter-fixtures" greeter_view="$sandbox/Greeter.qml" greeter_log="$sandbox/greeter.log"
    greeter_again_log="$sandbox/greeter-again.log" greetd_sock="$rt_dir/greetd.sock" outside="$sandbox/Outside.qml"
    greeter_installed_log="$sandbox/greeter-installed.log"
    share_mode=dark share_window_list=fixture pages_copy_config="$sandbox/pages-config" pages_copy="$sandbox/pages-copy"
    capture_real_grim="$CASE_DIR/bin/grim" capture_surface_box="1,1 10x10" capture_state="$sandbox"
    clip_image="$sandbox/image.png" shell_pids_started=() timeout_s=1
    tui_self="$CASE_DIR/bin/vgshell-tui" clone_world_tool="$sandbox/clone-world.py"
    kitty_bin="$CASE_DIR/bin/kitty" key=core/dictation-setup core_vgshell="$sandbox/bin/vgshell"
    voice="$sandbox/voice.sh" sp_class=smoke.pad start_err="$sandbox/start.err"
    cpu_some_us() { echo 0; }
    now_ms() { echo 0; }
    shell_ready() { :; }
    display_record_call() { :; }
    preview_tmux() { :; }
    ipc() {
      if [[ $1 == smoke && $2 == keyboardFocus ]]; then
        printf '\''{"status":"read","focused":true,"windows":["fixture"]}\n'\''
      else echo 10 20; fi
    }
    hypr() { if [[ $* == "-j activewindow" ]]; then printf "{}\n"; else echo 10 20; fi; }
    source "$UNITS/sandbox-env.sh"
    source "$UNITS/start-words.sh"
    source "$UNITS/start-env.sh"
    read -r -a shell_env <<<"$CASE_WORDS"
    source "$UNITS/greeter-env.sh"
    source "$UNITS/share-env.sh"
    # loads: scripts/smoke/*.sh -- the case sources functions it extracts from the harness helpers
    source "$1"
    # loads: scripts/smoke/*.sh -- the case sources functions it extracts from the harness helpers
    source "$5"
    write_display_client
    eval "$CASE_PREP"
    # loads: scripts/smoke/*.sh -- the case sources functions it extracts from the harness helpers
    source "$2"
    eval "$CASE_CALL"' _ "$2" "$3" "$units/spawn.sh" "$units/spawn-display.sh" "$units/display-client.sh" </dev/null >"$dir/output" 2>&1 || status=$?
  printf '%s\n' "$status"
}

# expand DIR TEXT: TEXT with @bin, @sandbox, @rt and @host made paths
# under DIR.
expand() {
  local text="$2"
  text="${text//@bin/$1/bin}"
  text="${text//@sandbox/$1/sandbox}"
  text="${text//@rt/$1/rt}"
  printf '%s\n' "${text//@host/$1/host}"
}

# refusals DIR TOOL: the refusal lines DIR/fails holds, and how many name
# another tool.
refusals() {
  local line count=0 other=0
  if [[ -e $1/fails ]]; then
    while IFS= read -r line; do
      [[ $line == "nested-input: refused tool="* ]] || continue
      count=$((count + 1))
      [[ $line == "nested-input: refused tool=$2 socket="* ]] || other=$((other + 1))
    done <"$1/fails"
  fi
  printf '%s %s\n' "$count" "$other"
}

# Rule cases: NAME|WANT|SHELL_ENV words. The nested socket is
# @rt/wayland-1; the host's is @host/wayland-1.
rule_cases=(
  "the nested socket by name in the sandbox runtime directory|accepted|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1"
  "the nested socket by absolute path|accepted|env -i PATH=@bin WAYLAND_DISPLAY=@rt/wayland-1"
  "the actual complete startup prefix|accepted|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=nested-instance VGS_TEST_RUN=1 MALLOC_CONF=junk:free PATH=@bin VGS_NOTIFICATIONS_SLACK_TEST_SECRET_TOOL_DIR=@bin"
  "an embedded command before later host assignments|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 /usr/bin/env XDG_RUNTIME_DIR=@host"
  "a supplied live Hyprland signature|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=host-instance"
  "an unowned X display|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 DISPLAY=:0"
  "an inherited Wayland descriptor|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 WAYLAND_SOCKET=0"
  "shell_env replaced by command|refused|command"
  "an empty shell_env|refused|"
  "env without -i, which keeps the caller's environment|refused|env PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1"
  "no WAYLAND_DISPLAY word|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt"
  "the nested socket's name in the host runtime directory|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1"
  "a later WAYLAND_DISPLAY word naming the host socket|refused|env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 WAYLAND_DISPLAY=@host/wayland-1"
)

# rule_case CHECK WANT WORDS: prints nothing when type_keys -k Escape under
# CHECK gives WANT, else the problems found.
rule_case() {
  local dir status count other problems=()
  dir="$(mktemp -d "$tmp/rule.XXXXXX")" || { echo "scratch=mktemp-failed"; return; }
  make_world "$dir" || { echo "make_world-failed"; return; }
  if ! status="$(run_world "$dir" "$1" "${4:-$units/type-keys.sh}" "$(expand "$dir" "$3")" "$(expand "$dir" "${5:-type_keys -k Escape}")")"; then echo "run_world-failed"; return; fi
  read -r count other < <(refusals "$dir" wtype)
  case $2 in
    accepted)
      [[ $status == 0 ]] || problems+=("status=$status")
      [[ $count == 0 ]] || problems+=("refusals=$count")
      [[ -e $dir/calls && $(<"$dir/calls") =~ ^tool=wtype\ args=-k\ Escape\ display=(.*)\ runtime=(.*)$ ]] || problems+=("calls=[$(cat -- "$dir/calls" 2>/dev/null)]")
      # The socket wtype reached, resolved as libwayland resolves it.
      local display="${BASH_REMATCH[1]:-}" runtime="${BASH_REMATCH[2]:-}"
      [[ $display == /* ]] || display="$runtime/$display"
      [[ $display == "$dir/rt/wayland-1" ]] || problems+=("wtype-socket=$display")
      ;;
    refused)
      [[ $status == 1 ]] || problems+=("status=$status")
      [[ $count == 1 && $other == 0 ]] || problems+=("refusals=$count other-tool=$other")
      [[ ! -e $dir/calls ]] || problems+=("calls=[$(<"$dir/calls")]")
      [[ ! -e $dir/client-env ]] || problems+=("client-env=[$(<"$dir/client-env")]")
      ;;
  esac
  if [[ ${6:-} == marker ]]; then
    local marker=missing
    [[ ! -f $dir/test-run ]] || marker="$(<"$dir/test-run")"
    [[ $marker == 1 ]] || problems+=("test-run=$marker")
  fi
  [[ ${#problems[@]} == 0 ]] || printf '%s\n' "${problems[*]}"
}

for row in "${rule_cases[@]}"; do
  IFS='|' read -r name want words <<<"$row"
  if found="$(rule_case "$units/check.sh" "$want" "$words")" && [[ -z $found ]]; then
    ok "rule: $want: $name"
  else
    fail "rule: $want: $name: ${found:-rule_case-failed}"
  fi
done

# A failed check records current focus once, without changing its tally
# or a later send. Missing reads retain their status, never no-focus.
focus_case() { # NAME SHELL_JSON SHELL_STATUS WINDOW_JSON WINDOW_STATUS UNIT [PREP [PREFIX [CALL]]]
  local name="$1" shell_read="$2" shell_status="$3" window_read="$4" window_status="$5" unit="$6" dir status prep call='fail fixture; type_keys -k Escape; [[ $failures == 1 && $behaviour_failures == 1 ]]'
  (( $# < 9 )) || call="$9"
  dir="$(mktemp -d "$tmp/focus-$name.XXXXXX")" || return 1
  make_world "$dir" || return 1
  printf -v prep 'ipc() { printf "%%s\\n" %q; return %q; }; hypr() { printf "%%s\\n" %q; return %q; }' \
    "$shell_read" "$shell_status" "$window_read" "$window_status"
  prep+="${7:-}"
  status="$(run_world "$dir" "$units/check.sh" "$unit" "$(expand "$dir" 'env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1')" "$call" "$prep")" || return 1
  [[ $status == 0 && ! -e $dir/fails && ! -e $dir/sandbox/required.ipc-timeout.log && ! -e $dir/sandbox/smoke-aborted ]] || return 1
  [[ -f $dir/calls && $(<"$dir/calls") == "tool=wtype args=-k Escape display=wayland-1 runtime=$dir/rt" ]] || return 1
  local expected
  printf -v expected 'qml-smoke: failure-focus shell-status=%s shell=%q window-status=%s window=%q' \
    "$shell_status" "$shell_read" "$window_status" "$window_read"
  [[ $(<"$dir/output") == $'  FAIL  fixture\n'"${8:-}$expected" ]] || return 1
}
focus_cases=(
  'none|{"status":"read","focused":false,"windows":[]}|0|{}|0'
  'shell-layer|{"status":"read","focused":true,"windows":["layer:fixture"]}|0|{}|0'
  'native-window|{"status":"read","focused":false,"windows":[]}|0|{"address":"0x1"}|0'
  'unavailable|{"status":"unavailable","focused":null,"windows":[]}|0|{}|0'
  'failed-reads|ipc-failed|1|compositor-unread|2'
)
for row in "${focus_cases[@]}"; do
  IFS='|' read -r name shell_read shell_status window_read window_status <<<"$row"
  if focus_case "$name" "$shell_read" "$shell_status" "$window_read" "$window_status" "$units/focus-check.sh"; then
    ok "focus: $name records both readings beside one failure and sends once"
  else
    fail "focus: $name lost its reading or changed sending"
  fi
done

# Exercise the real transport failure owners too: advisory reads must not
# poison the required IPC latch or signal the harness during diagnosis.
focus_transport_prep='; source "$UNITS/ipc-read.sh"; source "$SOURCE_REPO/scripts/smoke/hypr-call.sh";
ipc_timeout_log="$sandbox/required.ipc-timeout.log" ipc_call_bound_s=1;
mkdir "$sandbox/advisory-bin";
printf "#!/bin/sh\\nexit 124\\n" >"$sandbox/advisory-bin/timeout";
chmod 755 "$sandbox/advisory-bin/timeout";
shell_env+=(PATH="$sandbox/advisory-bin:$PATH");
ipc() { local status=0; ipc_call_last "$repo/bin/vgshell" "$@" || status=$?; printf "%s\\n" "$ipc_last_reply"; return "$status"; }'
if focus_case transport-timeout '' 124 '' 124 "$units/focus-check.sh" "$focus_transport_prep" $'ipc-timeout: target=smoke function=keyboardFocus bound_s=1\n'; then
  ok "focus: transport timeouts preserve failure tally and sending"
else
  fail "focus: an advisory transport timeout changed sending"
fi

# Startup and display refusal failures are observations only: no unsafe
# query, recursive failure or extra failure count.
if focus_case not-ready unavailable:not-ready 125 unavailable:not-ready 125 "$units/focus-check.sh" '; unset -f ipc hypr'; then
  ok "focus: a failure before readers exist remains one failure"
else
  fail "focus: unavailable startup readers change the failure"
fi
refused_prep='; diagnose() { local -a shell_env=(env -i "XDG_RUNTIME_DIR=$CASE_DIR/host" WAYLAND_DISPLAY=wayland-1); fail fixture; };'
if focus_case refused unavailable:nested-environment 125 unavailable:nested-environment 125 "$units/focus-check.sh" "$refused_prep" '' \
  'diagnose; type_keys -k Escape; [[ $failures == 1 && $behaviour_failures == 1 ]]'; then
  ok "focus: a refused display performs no diagnostic query or recursive failure"
else
  fail "focus: a refused display changes the failure or queries focus"
fi

# A successful send performs no diagnostic read, preserving action timing.
pass_dir="$(mktemp -d "$tmp/passing-send.XXXXXX")" || exit 1
make_world "$pass_dir" || exit 1
pass_status="$(run_world "$pass_dir" "$units/check.sh" "$units/focus-check.sh" \
  "$(expand "$pass_dir" 'env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1')" \
  'type_keys -k Escape' 'ipc() { : >"$CASE_DIR/read"; }; hypr() { : >"$CASE_DIR/read"; }')"
if [[ $pass_status == 0 && ! -e $pass_dir/read && ! -s $pass_dir/output && -f $pass_dir/calls ]]; then
  ok "focus: a passing send performs no diagnostic read"
else
  fail "focus: a passing send reads focus or changes sending"
fi

# The display boundary also starts its real session on the nested socket.
for row in "${rule_cases[@]}"; do
  IFS='|' read -r name want words <<<"$row"
  if found="$(rule_case "$units/check.sh" "$want" "$words" "$units/spawn-display.sh" 'spawn_display @sandbox/display.log "${shell_env[@]}" -- wtype -k Escape')" && [[ -z $found ]]; then
    ok "display rule: $want: $name"
  else
    fail "display rule: $want: $name: ${found:-rule_case-failed}"
  fi
done

# The generated launcher preserves the final nested display and forces isolation.
inherited_case() {
  rule_case "$units/check.sh" accepted 'env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1' "$1" \
    'write_display_client; env XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=nested-instance VGS_TEST_RUN=0 @sandbox/display-client @bin/wtype -k Escape' marker
}
if found="$(inherited_case "$units/display-client.sh")" && [[ -z $found ]]; then
  ok "inherited client preserves the nested display and forces the test-run marker"
else
  fail "inherited client: ${found:-inherited_case-failed}"
fi

# Helper cases: NAME|FILE|UNIT (extract's SPEC)|NEEDLE, the tool call the
# guard stands before|CALL (or PREP::CALL::CALL)|TOOL the refusal names|STATUS wanted: nonzero,
# or any for a block its refusal skips|GUARD changed by its control, default
# nested_input_check. Each runs with the host-socket
# shell_env below.
host_words="env -i PATH=@bin XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1"
# loads: scripts/smoke/harness.sh scripts/smoke/rows/start.sh scripts/smoke/rows/greeter.sh scripts/smoke/rows/share-picker.sh scripts/smoke/rows/capture.sh scripts/smoke/rows/clipboard.sh scripts/smoke/rows/launcher.sh scripts/shots/scenes/clipboard.sh scripts/shots/scenes/clone-voice.sh scripts/shots/scenes/dictation-setup.sh scripts/shots/scenes/greeter.sh scripts/shots/scenes/theme-previews.sh scripts/shader/measure-scene.sh scripts/smoke/rows/scratchpads.sh scripts/smoke/rows/lock.sh scripts/smoke/app-window.sh scripts/smoke/rows/hyprland.sh scripts/smoke/rows/traffic.sh scripts/smoke/rows/voice.sh scripts/smoke/rows/bar-controls.sh scripts/smoke/rows/placement.sh scripts/smoke/rows/notifications.sh -- the cases read each file the table lists and run what they extract
helpers=(

  'shell runner|scripts/smoke/harness.sh|fn:start_shell|spawn_display|start_shell @sandbox @sandbox/shell.log no-bar|@sandbox/bin/vgshell|nonzero|spawn_display'
  'shell runner startup runtime override|scripts/smoke/harness.sh|fn:start_shell|spawn_display|shell_env=("${sandbox_env[@]}" WAYLAND_DISPLAY=wayland-1); shell_start_words+=(XDG_RUNTIME_DIR=@host); start_shell @sandbox @sandbox/shell.log no-bar|@sandbox/bin/vgshell|nonzero|spawn_display'
  'shell runner trailing display override|scripts/smoke/harness.sh|fn:start_shell|spawn_display|shell_env=("${sandbox_env[@]}" WAYLAND_DISPLAY=wayland-1); start_shell @sandbox @sandbox/shell.log no-bar XDG_RUNTIME_DIR=@host|@sandbox/bin/vgshell|nonzero|spawn_display'
  'start runtime override|scripts/smoke/rows/start.sh|fn:vgshell_start_no_signature|nested_input_check|shell_start_words+=(XDG_RUNTIME_DIR=@host); source "$UNITS/start-env.sh"; vgshell_start_no_signature @sandbox|@sandbox/bin/vgshell|nonzero|nested_input_check'
  'start signature override|scripts/smoke/rows/start.sh|fn:vgshell_start_no_signature|nested_input_check|shell_start_words+=(HYPRLAND_INSTANCE_SIGNATURE=host-instance); source "$UNITS/start-env.sh"; vgshell_start_no_signature @sandbox|@sandbox/bin/vgshell|nonzero|nested_input_check'
  'greeter host|scripts/smoke/rows/greeter.sh|statement:spawn_display "$greeter_log"|spawn_display|:|@sandbox/repo/bin/vgshell|nonzero|spawn_display'
  'greeter fake greetd|scripts/smoke/rows/greeter.sh|statement:spawn_display "$greeter_again_log"|spawn_display|:|@sandbox/repo/bin/vgshell|nonzero|spawn_display'
  'greeter refused view|scripts/smoke/rows/greeter.sh|statement:spawn_display "$sandbox/greeter-outside.log"|spawn_display|:|@sandbox/repo/bin/vgshell|nonzero|spawn_display'
  'greeter installed-font control|scripts/smoke/rows/greeter.sh|statement:spawn_display "$greeter_installed_log"|spawn_display|:|qs|nonzero|spawn_display'
  'original share picker|scripts/smoke/rows/share-picker.sh|statement:  spawn_display "$share_world/$share_mode-before.log"|spawn_display|:|bwrap|nonzero|spawn_display'
  'share portal backend|scripts/smoke/rows/share-picker.sh|statement:spawn_display "$share_world/backend.log"|spawn_display|:|@sandbox/backend-client|nonzero|spawn_display'
  'capture reference|scripts/smoke/rows/capture.sh|fn:capture_reference|nested_input_check|capture_reference probe|@bin/grim|nonzero|nested_input_check'
  'clipboard text reader|scripts/smoke/rows/clipboard.sh|fn:clip_holds|nested_input_check|clip_holds|wl-paste|nonzero|nested_input_check'
  'clipboard image reader|scripts/smoke/rows/clipboard.sh|fn:clip_holds_image|nested_input_check|clip_holds_image|wl-paste|nonzero|nested_input_check'
  'launcher clipboard reader|scripts/smoke/rows/launcher.sh|fn:clip_text|nested_input_check|clip_text|wl-paste|nonzero|nested_input_check'
  'preview Ghostty|scripts/shots/scenes/theme-previews.sh|fn:preview_terminal_start|spawn_display|preview_terminal_start|ghostty|nonzero|spawn_display'
  'screenshot greeter|scripts/shots/scenes/greeter.sh|statement:  spawn_display "$dir/greeter.log"|spawn_display|:|qs|nonzero|spawn_display'
  'shader scene|scripts/shader/measure-scene.sh|fn:measure_scene|spawn_display|measure_scene 1 fixture @sandbox/shader|qs|nonzero|spawn_display'
  'scratchpad application|scripts/smoke/rows/scratchpads.sh|statement:sp_app=|$sandbox/display-client|env XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1 "$BASH" -c "$sp_app" 2>"$CASE_DIR/fails"|@sandbox/toplevel|nonzero|$sandbox/display-client '
  'clone kitty|scripts/shots/scenes/clone-voice.sh|writer:    printf '\''kitty=%q config=%q presenter=%q key=%q script=|"$display_client" "$kitty"|fixture_writer @bin/kitty @bin/gum; env XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1 "$tui_terminal" --app-id=smoke.clone --title=Clone -- @bin/vgshell-tui present --plugin vgs.jarvis --dir @sandbox/plugin --record vgs.jarvis/clone-voice -- tui/clone-voice.sh 2>"$CASE_DIR/fails"|@bin/kitty|nonzero|"$display_client" '
  'dictation kitty|scripts/shots/scenes/dictation-setup.sh|writer:    printf '\''kitty=%q config=%q presenter=%q key=%q core=|"$display_client" "$kitty"|fixture_writer; env XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1 "$tui_terminal" --app-id=smoke.dictation --title=Dictation -- @bin/vgshell-tui present --record core/dictation-setup -- @sandbox/bin/vgshell dictation setup 2>"$CASE_DIR/fails"|@bin/kitty|nonzero|"$display_client" '
  'display spawn boundary|scripts/smoke/harness.sh|fn:spawn_display|spawn "$log" "${shell_env[@]}"|spawn_display @sandbox/display.log "${shell_env[@]}" -- @sandbox/toplevel smoke.boundary|@sandbox/toplevel|nonzero|nested_input_check'
  'lock client|scripts/smoke/rows/lock.sh|fn:start_lock_client|spawn_display|start_lock_client probe|@sandbox/lock-client|nonzero|spawn_display'
  'application window|scripts/smoke/app-window.sh|fn:open_toplevel|spawn_display|open_toplevel @sandbox/app.log smoke.app App|@sandbox/toplevel|nonzero|spawn_display'
  'Hyprland window|scripts/smoke/rows/hyprland.sh|fn:open_tui|spawn_display|open_tui smoke.hyprland|@sandbox/toplevel|nonzero|spawn_display'
  'traffic window|scripts/smoke/rows/traffic.sh|line:spawn_display "$traffic_dir/other.log" "${shell_env[@]}" -- "$sandbox/toplevel" org.example.traffic Traffic-other|spawn_display|:|@sandbox/toplevel|nonzero|spawn_display'
  'share target|scripts/smoke/rows/share-picker.sh|line:spawn_display "$share_world/other.log" "${shell_env[@]}" -- "$sandbox/toplevel" --alternate-color smoke.share-other "Other share target"|spawn_display|:|@sandbox/toplevel|nonzero|spawn_display'
  'inherited display boundary|scripts/smoke/harness.sh|fn:write_display_client|exec "${shell_env[@]}" "$@"|write_display_client; env XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1 "$sandbox/display-client" "$sandbox/toplevel" 2>"$CASE_DIR/fails"|@sandbox/toplevel|nonzero|nested_input_check "$1"'
  'terminal window|scripts/smoke/harness.sh|fn:terminal_stand_in|"$display_client" "$toplevel"|terminal_stand_in; env XDG_RUNTIME_DIR=@host WAYLAND_DISPLAY=wayland-1 "$tui_terminal" --app-id=smoke.terminal --title=Terminal -- @bin/vgshell-tui present -- true 2>"$CASE_DIR/fails"|@sandbox/toplevel|nonzero|"$display_client" '
  'type_keys|scripts/smoke/harness.sh|fn:type_keys|"${shell_env[@]}" wtype|type_keys -k Escape|wtype|nonzero'
  'pointer_dispatch|scripts/smoke/harness.sh|fn:pointer_dispatch|"$sandbox/click" "$x" "$y"|pointer_dispatch 10 20|@sandbox/click|nonzero'
  'hold_start_keyboard keyboard|scripts/smoke/harness.sh|fn:hold_start_keyboard|spawn "$hold_keyboard_log" "${shell_env[@]}" "$2"|hold_start_keyboard probe @sandbox/keyboard us ""|@sandbox/keyboard|nonzero'
  'voice_start_keyboard|scripts/smoke/rows/voice.sh|fn:voice_start_keyboard|"${shell_env[@]}" "$sandbox/keyboard"|voice_start_keyboard|@sandbox/keyboard|nonzero'
  'zone_hold_press|scripts/smoke/rows/bar-controls.sh|fn:zone_hold_press|"${shell_env[@]}" "$sandbox/click"|zone_hold_press acme.probe 0 12|@sandbox/click|nonzero'
  'tiplink_drag|scripts/smoke/rows/bar-controls.sh|fn:tiplink_drag|"${shell_env[@]}" "$sandbox/click"|tiplink_drag acme.tiplink far|@sandbox/click|nonzero'
  'offbar_drag|scripts/smoke/rows/bar-controls.sh|fn:offbar_drag|"${shell_env[@]}" "$sandbox/click"|offbar_drag label acme.probe 1 2 3|@sandbox/click|nonzero'
  'offbar_repeat|scripts/smoke/rows/bar-controls.sh|fn:offbar_repeat|"${shell_env[@]}" "$sandbox/click"|offbar_key=bar:a offbar_release_x=1 offbar_far=2; ipc() { if [[ $2 == noticeFocused ]]; then printf "%s\\n" true; else printf "%s\\n" "10 20"; fi; }::CALL::offbar_repeat acme.probe 24 1|@sandbox/click|any'
  'placement_drag_escape|scripts/smoke/rows/placement.sh|fn:placement_drag_escape|"${shell_env[@]}" "$sandbox/click"|placement_drag_escape acme.probe 1 2 vgs:passthrough|@sandbox/click|nonzero'
  'placement_drag_path|scripts/smoke/rows/placement.sh|fn:placement_drag_path|"${shell_env[@]}" "$sandbox/click"|placement_drag_path acme.probe 1 2|@sandbox/click|nonzero'
  'placement_held_far|scripts/smoke/rows/placement.sh|fn:placement_held_far|"${shell_env[@]}" "$sandbox/click"|placement_held_far label want|@sandbox/click|nonzero'
  'placement_held_workspaces|scripts/smoke/rows/placement.sh|fn:placement_held_workspaces|"${shell_env[@]}" "$sandbox/click"|placement_held_workspaces stepped want slot label|@sandbox/click|nonzero'
  'placement_same_slot|scripts/smoke/rows/placement.sh|fn:placement_same_slot|"${shell_env[@]}" "$sandbox/click"|placement_file=@sandbox/shell.json; echo {\"bar\":{\"layout\":{\"right\":[0]}}} >"$placement_file"; placement_same_slot|@sandbox/click|nonzero'
  'placement_held_preview|scripts/smoke/rows/placement.sh|fn:placement_held_preview|"${shell_env[@]}" "$sandbox/click"|placement_held_preview moving|@sandbox/click|nonzero'
  'placement_edge_hold|scripts/smoke/rows/placement.sh|fn:placement_edge_hold|"${shell_env[@]}" "$sandbox/click"|placement_edge_tip_file=@sandbox/tips; placement_edge_hold 50|@sandbox/click|nonzero'
  'fade_pressed_card_pair|scripts/smoke/rows/notifications.sh|fn:fade_pressed_card_pair|"${shell_env[@]}" "$sandbox/click"|fade_pressed_card_pair prefix summary edge|@sandbox/click|nonzero'
  'clip_copy|scripts/smoke/rows/clipboard.sh|fn:clip_copy|"${shell_env[@]}" wl-copy|clip_copy "smoke text"|wl-copy|nonzero'
  'clip_copy_file|scripts/smoke/rows/clipboard.sh|fn:clip_copy_file|"${shell_env[@]}" wl-copy|: >@sandbox/image.png; clip_copy_file image/png @sandbox/image.png|wl-copy|nonzero'
  'clip_copy_secret|scripts/smoke/rows/clipboard.sh|fn:clip_copy_secret|"${shell_env[@]}" wl-copy|clip_copy_secret "smoke secret"|wl-copy|nonzero'
  'launcher paste block|scripts/smoke/rows/launcher.sh|block:if ! command -v wl-copy >/dev/null |"${shell_env[@]}" wl-copy|:|wl-copy|any'
  'sandbox-shots clipboard scene|scripts/shots/scenes/clipboard.sh|fn:scene_clipboard_setup|"${shell_env[@]}" wl-copy|: >@sandbox/shots-clipboard.png; scene_clipboard_setup|wl-copy|nonzero'
)

# helper_case UNIT CALL TOOL STATUS: prints nothing when UNIT, run with
# CALL in the host-socket world, refuses through nested_input_check naming
# TOOL and reaches no stub, else the problems found.
helper_case() {
  local dir status count other tool call="$2" prep=: problems=()
  dir="$(mktemp -d "$tmp/helper.XXXXXX")" || { echo "scratch=mktemp-failed"; return; }
  make_world "$dir" || { echo "make_world-failed"; return; }
  tool="$(expand "$dir" "$3")"
  if [[ $call == *'::CALL::'* ]]; then prep="${call%%::CALL::*}"; call="${call#*::CALL::}"; fi
  if ! status="$(run_world "$dir" "$units/check.sh" "$1" "$(expand "$dir" "$host_words")" "$(expand "$dir" "$call")" "$(expand "$dir" "$prep")")"; then echo "run_world-failed"; return; fi
  read -r count other < <(refusals "$dir" "$tool")
  [[ $4 == any || $status != 0 ]] || problems+=("status=$status")
  [[ $count -ge 1 && $other == 0 ]] || problems+=("refusals=$count other-tool=$other")
  [[ $count -ge 1 || -e $dir/calls || ! -s $dir/output ]] || problems+=("output=[$(<"$dir/output")]")
  [[ $count -ge 1 || -e $dir/calls || ! -s $dir/fails ]] || problems+=("diagnostic=[$(<"$dir/fails")]")
  [[ ! -e $dir/calls ]] || problems+=("calls=[$(<"$dir/calls")]")
  [[ ! -e $dir/client-env ]] || problems+=("client-env=[$(<"$dir/client-env")]")
  [[ ${#problems[@]} == 0 ]] || printf '%s\n' "${problems[*]}"
}

helper_unit() { printf '%s/helper-%s.sh\n' "$units" "$1"; }
for i in "${!helpers[@]}"; do
  IFS='|' read -r name file spec needle call tool want guard <<<"${helpers[i]}"
  if ! extract "$repo/$file" "$spec" "$needle" "$(helper_unit "$i")"; then
    fail "helper: $name: extract failed"
    continue
  fi
  # Exercise the real launch boundary while replacing this absolute daemon.
  # A planted bypass must never start the installed backend.
  if [[ $tool == @sandbox/backend-client ]]; then
    python3 - "$(helper_unit "$i")" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); source = p.read_text()
old = '/usr/lib/xdg-desktop-portal-hyprland'
assert source.count(old) == 1
p.write_text(source.replace(old, '"$sandbox/backend-client"'))
PY
  fi
  if found="$(helper_case "$(helper_unit "$i")" "$call" "$tool" "$want")" && [[ -z $found ]]; then
    ok "helper: $name refuses with no tool call"
  else
    fail "helper: $name: ${found:-helper_case-failed}"
  fi
done

# Accepted startup cases use the actual prefix producers. The fixture supplies
# only owned paths; no shell, terminal or compositor executable can be reached.
startup_cases=(
  'shell runner|source "$UNITS/shell-env.sh"; start_shell @sandbox @sandbox/shell.log no-bar PATH=@bin|nested-instance'
  'start runtime override|vgshell_start_no_signature @sandbox|'
)
for row in "${startup_cases[@]}"; do
  IFS='|' read -r name call instance <<<"$row"
  index=""
  for i in "${!helpers[@]}"; do [[ ${helpers[i]%%|*} != "$name" ]] || index="$i"; done
  [[ -n $index ]] || { fail "startup: no helper named $name"; continue; }
  dir="$(mktemp -d "$tmp/startup.XXXXXX")" || exit 1
  make_world "$dir" || exit 1
  if ! status="$(run_world "$dir" "$units/check.sh" "$(helper_unit "$index")" "$(expand "$dir" 'env -i PATH=@bin XDG_RUNTIME_DIR=@rt WAYLAND_DISPLAY=wayland-1')" "$(expand "$dir" "$call")")"; then
    fail "startup: $name: run_world-failed"
    continue
  fi
  if [[ $status == 0 && -e $dir/calls && $(<"$dir/calls") == "tool=vgshell args="*" display=wayland-1 runtime=$dir/rt" \
    && $(<"$dir/test-run") == 1 && $(<"$dir/client-env") == "instance=$instance xdisplay= wayland-socket=" ]]; then
    ok "startup: $name accepts its complete producer prefix and test-run marker"
  else
    fail "startup: $name: status=$status calls=[$(cat -- "$dir/calls" 2>/dev/null)] environment=[$(cat -- "$dir/client-env" 2>/dev/null)]"
  fi
done

# question_functions HARNESS OUT: the start's functions as HARNESS defines
# them. A name it lacks is left out, so a harness whose start settles no
# question fails the cases rather than the reading.
question_functions() {
  python3 - "$@" <<'PY'
import re, sys
from pathlib import Path
text, out = Path(sys.argv[1]).read_text(), []
for name in ("start_shell", "shell_ready", "adopt_shell", "first_question", "first_question_state", "hypr_consent_phase",
             "hypr_wire_count", "py_reply", "now_ms", "smoke_poll_tries", "reader_stderr", "expect_poll"):
    found = (re.findall(r"(?m)^" + name + r"\(\) \{.*\}\n", text)
             or re.findall(r"(?ms)^" + name + r"\(\) \{[^\n]*\n.*?^\}\n", text))
    if len(found) > 1 or (not found and name in ("start_shell", "adopt_shell")):
        sys.exit("test-smoke-input-guard: extract=anchor-count value=%d spec=[fn:%s] file=%s" % (len(found), name, sys.argv[1]))
    out += found
out += re.findall(r'(?m)^(?:: "\$\{hypr_question:=|hypr_layer=).*\n', text)
Path(sys.argv[2]).write_text("".join(out))
PY
}
# The stand-in shell. `ticks` counts the reads of its lending record since
# its start. The question is asked at ASKED and has the keyboard from
# FOCUSED, another notice holds the keyboard until FRONT, and END is where
# the consent phase goes at ASKED: asking, declined, or pending for ever.
# Return on the focused question wires the layer and marks the welcome seen.
cat >"$tmp/question-driver.sh" <<'SH'
set -euo pipefail
at="$1" question="$2" starts="$3" asked="$4" focused="$5" front="$6" end="$7" wired="$8"
home="$at/home" sandbox="$at" timeout_s=4 failures=0 row_class=behaviour ipc_timeout_log="$at/ipc-timeout"
smoke_poll_bound_ms=4000 smoke_control_poll_bound_ms=4000 shell_env=() shell_start_words=()
lua="$home/.config/hypr/hyprland.lua" seen="$home/.local/state/vgshell/welcome-seen"
mkdir -p -- "${lua%/*}" "${seen%/*}"
ok() { :; }
fail() { failures=$((failures + 1)); printf '%s\n' "$*" >>"$at/fails"; }
sleep() { :; }
cpu_some_us() { echo 0; }
host_cpu_some_us() { echo 0; }
display_record_call() { :; }
hypr_reload_errors() { echo '[]'; }
shell_answers() { :; }
launch() { echo 0 >"$at/ticks"; }
spawn_display() { launch; spawn_pid="$BASHPID"; }
relaunched_within() { launch; echo back; }
wire() { printf 'pcall(dofile, "%s")\n' "$home/.local/state/vgshell/hypr/vgs.lua" >"$lua"; : >"$seen"; }
unwire() { : >"$lua"; rm -f -- "${seen:?}"; }
# up: whether the question is asked and unanswered; holder: the surface a
# key reaches, `lost` while the question is up without the keyboard.
up() { [[ $end == asking && ! -e $seen ]] && (($(<"$at/ticks") >= asked)); }
holder() {
  local ticks
  ticks="$(<"$at/ticks")"
  if ((ticks < front)); then echo other
  elif ! up; then echo row
  elif ((ticks >= focused)); then echo question
  else echo lost; fi
}
layer_count() { if up; then echo 1; else echo 0; fi; }
type_keys() {
  local to
  to="$(holder)"
  printf '%s\n' "$to" >>"$at/keys"
  [[ $to != question || $* != '-k Return' ]] || wire
}
ipc() {
  local phase=pending consent=null state=unseen
  case "$*" in
    'shell lent')
      echo $(($(<"$at/ticks") + 1)) >"$at/ticks"
      if (($(<"$at/ticks") >= asked)); then phase="$end"; fi
      if [[ -e $seen ]]; then state=seen; [[ $phase != asking ]] || phase=wired; fi
      if up; then consent='{"title":"Welcome to VGS","failure":""}'; fi
      printf '{"notices":{"consent":%s,"consentState":{"phase":"%s"},"welcome":{"state":"%s"}}}\n' "$consent" "$phase" "$state" ;;
    'smoke noticeDrawn')
      case "$(holder)" in
        other) echo '{"title":"Voice needs one command","focused":"Install"}' ;;
        question) echo '{"title":"Welcome to VGS","focused":"Connect"}' ;;
        lost) echo '{"title":"Welcome to VGS","focused":null}' ;;
        row) echo absent ;;
      esac ;;
    *) return 1 ;;
  esac
}
# loads: scripts/smoke/harness.sh -- the case sources functions it extracts from the harness
source "$9"
[[ $question == default ]] || hypr_question="$question"
for start in $starts; do
  if [[ $wired == yes ]]; then wire; else unwire; fi
  [[ $end != declined ]] || : >"$seen"
  : >"$at/keys"
  : >"$ipc_timeout_log"
  status=0
  case "$start" in
    start) start_shell "$at/tree" "$at/shell.log" no-bar >/dev/null || status=$? ;;
    adopt) shell_tree="$at/tree" shell_log="$at/shell.log"; adopt_shell 1 || status=$? ;;
  esac
  sent="$(tr '\n' ',' <"$at/keys")" left="$(holder)"
  # The row works on, and by its key the shell has long asked.
  echo 1000 >"$at/ticks"
  printf '%s status=%s sent=%s left=%s row=%s\n' "$start" "$status" "${sent%,}" "$left" "$(holder)"
done
SH
# NAME|hypr_question|STARTS|ASKED|FOCUSED|FRONT|END|WIRED at the start|the
# reading of each start|what the failure names. FOCUSED 2000 is never.
question_cases=(
  'a late question is answered at the first start|default|start|5|9|0|asking|no|start status=0 sent=question left=row row=row|'
  'a late question is answered at each later start|default|start start adopt|5|9|0|asking|no|start status=0 sent=question left=row row=row;start status=0 sent=question left=row row=row;adopt status=0 sent=question left=row row=row|'
  'a question behind another notice waits for its own turn|default|start|3|8|8|asking|no|start status=0 sent=question left=row row=row|'
  'a question that never takes the keyboard gets no key|default|start|3|2000|0|asking|no|start status=1 sent= left=lost row=lost|asked title='
  'a kept question holds the keyboard as the start ends|keep|start adopt|5|9|0|asking|no|start status=0 sent= left=question row=question;adopt status=0 sent= left=question row=question|'
  'a question a copy cannot focus ends the start once asked|published|start|5|2000|0|asking|no|start status=0 sent= left=lost row=lost|'
  'a declined question is absent|default|start adopt|5|9|0|declined|no|start status=0 sent= left=row row=row;adopt status=0 sent= left=row row=row|'
  'a wired start is absent while its phase stays pending|default|start adopt|0|0|0|pending|yes|start status=0 sent= left=row row=row;adopt status=0 sent= left=row row=row|'
  'a phase that stays pending proves no absence|default|start|0|0|0|pending|no|start status=1 sent= left=row row=row|phase=pending'
)
question_functions "$harness" "$units/question.sh" || exit 1
for i in "${!question_cases[@]}"; do
  IFS='|' read -r name question starts asked focused front end wired want cause <<<"${question_cases[i]}"
  dir="$tmp/question-$i"
  mkdir -p -- "$dir"
  got="$(env -i PATH="$PATH" LC_ALL=C timeout 120 "$BASH" "$tmp/question-driver.sh" "$dir" "$question" "$starts" "$asked" "$focused" "$front" "$end" "$wired" "$units/question.sh" 2>"$dir/stderr")" || got+=" driver-exit=$?"
  got="${got//$'\n'/;}"
  fails="$(cat -- "$dir/fails" 2>/dev/null)" || fails=""
  if [[ $got == "$want" && ( -n $cause && $fails == *"$cause"* || -z $cause$fails ) ]]; then ok "first question: $name"
  else fail "first question: $name: got=[$got] fails=[$fails] stderr=[$(tail -n 3 -- "$dir/stderr")]"; fi
done

# plant FILE OLD NEW OUT: OUT is FILE with OLD, which occurs once, made NEW.
plant() {
  python3 - "$@" <<'PY'
from pathlib import Path
import sys
source, old, new, out = Path(sys.argv[1]).read_text(), sys.argv[2], sys.argv[3], Path(sys.argv[4])
if source.count(old) != 1:
    sys.exit("test-smoke-input-guard: control-edit=match-count value=%d old=[%s]" % (source.count(old), old))
out.write_text(source.replace(old, new, 1))
PY
}

focus_mutant="$tmp/focus-mutant.sh"
if plant "$units/focus-check.sh" "printf 'qml-smoke: failure-focus" ": 'qml-smoke: failure-focus" "$focus_mutant"; then
  if focus_case control '{"status":"read","focused":false,"windows":[]}' 0 '{}' 0 "$focus_mutant"; then
    fail "control: an unrecorded failure stays green"
  else
    ok "control: an unrecorded failure turns the no-focus case red"
  fi
else
  fail "control: the unrecorded failure could not be planted"
fi

# Rule controls: NAME|rule case it turns red|OLD|NEW, planted in a copy
# of nested_input_check; the case must go red with a wtype call. No cell
# holds a `|`.
rule_controls=(
  'embedded executable allowed|an embedded command before later host assignments|        *) prefix_ok=false ;;|        *) break ;;'
  'live signature allowed|a supplied live Hyprland signature|$instance != "${signature:-}"|false == true'
  'X display allowed|an unowned X display|DISPLAY=*) prefix_ok=false|DISPLAY=*) :'
  'inherited descriptor allowed|an inherited Wayland descriptor|WAYLAND_SOCKET=*) prefix_ok=false|WAYLAND_SOCKET=*) :'
  'no refusal|shell_env replaced by command|if [[ -z ${nested_socket:-} |if false && [[ -z ${nested_socket:-} '
  "no -i required|env without -i, which keeps the caller's environment|&& \${checked_env[1]:-} == -i ]]|]]"
  "the socket name alone compared|the nested socket's name in the host runtime directory|\$socket != \"\$rt_dir/\$nested_socket\"|\${socket##*/} != \"\$nested_socket\""
  'the first WAYLAND_DISPLAY word taken|a later WAYLAND_DISPLAY word naming the host socket|display="${word#*=}"|display="${display:-${word#*=}}"'
)
for i in "${!rule_controls[@]}"; do
  IFS='|' read -r name target old new <<<"${rule_controls[i]}"
  mutant="$tmp/rule-mutant-$i.sh"
  plant "$units/check.sh" "$old" "$new" "$mutant" || { fail "control: $name: the defect could not be planted"; continue; }
  row=""
  for candidate in "${rule_cases[@]}"; do [[ ${candidate%%|*} != "$target" ]] || row="$candidate"; done
  if [[ -z $row ]]; then fail "control: $name names no rule case \"$target\""; continue; fi
  IFS='|' read -r _ want words <<<"$row"
  if found="$(rule_case "$mutant" "$want" "$words")" && [[ $found == *calls=\[tool=wtype* ]]; then ok "control: $name turns \"$target\" red: $found"; else fail "control: $name leaves \"$target\" green"; fi
done

marker_mutant="$tmp/marker-mutant.sh"
if plant "$units/display-client.sh" 'shell_env+=(VGS_TEST_RUN=1)' ':' "$marker_mutant"; then
  if found="$(inherited_case "$marker_mutant")" && [[ $found == *test-run=* ]]; then
    ok "control: an inherited client without the test-run marker goes red: $found"
  else
    fail "control: a missing test-run marker stays green"
  fi
else
  fail "control: the missing test-run marker could not be planted"
fi

# Helper controls bypass the guard in each disposable unit. Display callers
# restore the old unguarded spawn with host shell_env. The generated terminal
# bypasses the shared check in its script body.
for i in "${!helpers[@]}"; do
  IFS='|' read -r name _ _ _ call tool want guard <<<"${helpers[i]}"
  mutant="$tmp/helper-mutant-$i.sh"
  [[ -e $(helper_unit "$i") ]] || { fail "control: $name: no unit was extracted"; continue; }
  replacement=:
  [[ ${guard:-nested_input_check} != spawn_display ]] || replacement=unguarded_display_spawn
  case $name in
    'terminal window'|'clone kitty'|'dictation kitty'|'scratchpad application') replacement="" ;;
  esac
  plant "$(helper_unit "$i")" "${guard:-nested_input_check}" "$replacement" "$mutant" || { fail "control: $name: the defect could not be planted"; continue; }
  if found="$(helper_case "$mutant" "$call" "$tool" "$want")" && [[ $found == *"calls=[tool=${tool##*/} "* ]]; then ok "control: $name without its guard goes red: $found"; else fail "control: $name without its guard stays green"; fi
  if [[ -n $guard && $name != 'start signature override' && $found != *"display=wayland-1 runtime="*"/host"* ]]; then
    fail "control: $name did not reach the host display fixture"
  fi
  if [[ $name == 'start signature override' && $found != *instance=host-instance* ]]; then
    fail "control: $name did not reach the supplied host signature"
  fi
done

if [[ $failures -gt 0 ]]; then echo "test-smoke-input-guard: failures=$failures"; exit 1; fi
echo "test-smoke-input-guard: ok"
