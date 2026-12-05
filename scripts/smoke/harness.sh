# Sourced by qml-smoke.sh; owns the sandbox and shared readers.
# loads: scripts/smoke/persisted-inputs.py scripts/smoke/evidence.py scripts/smoke/gpu-fence.sh -- the helpers the harness runs for every row
# loads: scripts/smoke/Probe.qml -- the probe the harness hands every nested shell
# loads: scripts/smoke/startup-controls.py scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py -- startup controls run the structural editor and its QML readers in a child process
# loads: scripts/smoke/pointer/* scripts/smoke/toplevel/* scripts/smoke/sink/* scripts/smoke/keyboard/* -- the sources the harness compiles for every row
# loads: scripts/smoke/fixtures/plugins/acme.tick/* -- the fixture plugin the default user file places for every row
# loads: scripts/smoke/fixtures/devices/stand-in.py scripts/smoke/fixtures/devices/rfkill.json -- the device stand-ins devices.sh starts for every row
# loads: scripts/fixtures/jarvis/prepare.js scripts/fixtures/jarvis/audio.js scripts/fixtures/jarvis/keys-world.js scripts/fixtures/jarvis/accounts-world.js scripts/lib/jarvis-env.sh -- the Jarvis fixtures of the shared world
# loads: scripts/fixtures/pkg/aur-curl.js scripts/fixtures/pkg/aur-any.SRCINFO -- the package fixtures of the shared world
set -euo pipefail
smoke_harness_started_us="${EPOCHREALTIME/./}"
# Reports must not become a reader's stdout or stderr inside $() or a
# must-fail fixture. This descriptor belongs to the harness's run log.
exec {smoke_check_fd}>&1
if [[ -n ${qml_smoke_attempt:-} && -r $qml_smoke_attempt/started-us ]]; then
  read -r smoke_world_started_us <"$qml_smoke_attempt/started-us"
  printf 'qml-smoke: fixed-us phase=world-start us=%s\n' "$((smoke_harness_started_us - smoke_world_started_us))"
fi
# Failure-time observations leave successful actions and their timing unchanged.
# Qt's focused item set and Hyprland's active window are separate readings;
# neither proves which client received an earlier virtual-keyboard event.
smoke_failure_focus() {
  local key_focus=unavailable:not-ready key_window=unavailable:not-ready key_focus_status=125 key_window_status=125
  local ipc_advisory=true hypr_advisory=true nested_input_advisory=true
  # Startup failures have no readers yet. A refused display prefix must
  # never send diagnostic requests to the unowned display it names.
  if declare -F ipc >/dev/null && declare -F hypr >/dev/null && declare -F nested_input_check >/dev/null; then
    if nested_input_check failure-focus; then
      key_focus_status=0 key_window_status=0
      key_focus="$(ipc smoke keyboardFocus)" || key_focus_status=$?
      key_window="$(hypr -j activewindow)" || key_window_status=$?
    else
      key_focus=unavailable:nested-environment key_window=unavailable:nested-environment
    fi
  fi
  printf 'qml-smoke: failure-focus shell-status=%s shell=%q window-status=%s window=%q\n' \
    "$key_focus_status" "$key_focus" "$key_window_status" "$key_window" >&2
}
source "$repo/scripts/smoke/verdict.sh"
source "$repo/scripts/smoke/mode-hold.sh"
source "$repo/scripts/smoke/tree.sh"
source "$repo/scripts/smoke/user-config.sh"
source "$repo/scripts/smoke/shot.sh"
source "$repo/scripts/smoke/app-window.sh"
source "$repo/scripts/smoke/display-record.sh"
source "$repo/bin/lib/ipc-reply.sh"
missing=()
# fd, fzf and file are the launcher file search helper's, which rows/launcher.sh runs;
# grim reads the pixels app-window.sh checks.
for tool in Hyprland qs hyprctl python3 node flock setpriv setsid git dbus-daemon gdbus cc wayland-scanner pkg-config wtype fd fzf file grim; do
  command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
done
# ImageMagick, `magick` or `convert`, converts the Slack custom emoji the
# notifications row and the shots' Slack scene draw; imagemagick is the
# one found, which the shots' theme-browser scene resizes a preview with.
imagemagick="$(command -v magick 2>/dev/null || command -v convert 2>/dev/null)" || missing+=("magick")
if command -v pkg-config >/dev/null 2>&1 && ! pkg-config --exists wayland-client; then missing+=("wayland-client.pc"); fi
if command -v pkg-config >/dev/null 2>&1 && ! pkg-config --exists xkbcommon; then missing+=("xkbcommon.pc"); fi
[[ -n ${XDG_RUNTIME_DIR:-} ]] || missing+=("XDG_RUNTIME_DIR")
if [[ ${#missing[@]} -gt 0 ]]; then
  printf 'qml-smoke: status=not-measured missing=%s\n' "$(IFS=,; echo "${missing[*]}")"
  exit 77
fi
# The caller entered scripts/smoke/gpu-fence.sh, with the VPN state
# fixture the system steps and the shell share, before it sourced this
# file. Where it did not, nothing starts.
if ! "$repo/scripts/smoke/gpu-fence.sh" --vpn-state --check; then
  printf 'qml-smoke: status=not-measured missing=gpu-fence\n'
  exit 77
fi

sandbox=""
rt_dir=""
source_repo="$repo"
pgids=()
# geometry and render run a row under that class (row_class in
# scripts/smoke/verdict.sh).
geometry() { local row_class=geometry; "$@"; }
render() { local row_class=render; "$@"; }
# Error lines a row provokes on purpose, as extended regexes; the log check
# leaves out a line matching one of them. smoke_row empties it at the start
# of each row that no other row holds and reads the shell log's window over
# that row against it, so a row declares exactly what it provokes.
expected_errors=()
# The lines the core logs when a plugin that holds `dictation`, as
# vgs.voice does, is built while the shell finds no voxtype, as in every
# smoke shell (qml-smoke.sh's shell_hidden_commands): its probe does not
# start, and the daemon reads failed. A row that turns Voice on with no
# stand-in for voxtype adds them to expected_errors.
dictation_absent_errors=('WARN qml: dictation: probe code=127 ' 'WARN qml: dictation: daemon=failed reason=probe code=127$')
ok() { printf '  ok    %s\n' "$*"; smoke_check_secs pass "$*"; }
# control_output LOG copies a must-fail control's log into the run log with
# each line marked, so a reader never takes a planted FAIL for a real one.
control_output() { sed 's/^/  CONTROL  /' -- "$1"; }
error_pattern=' ERROR |WARN qml: |WARN scene:|WARN quickshell\.hyprland|TypeError|ReferenceError|is not defined|Cannot read|Cannot assign'
unexpected_log_errors() { # LOG
  local from=0
  [[ $1 != "${row_log_path-}" ]] || from="${row_log_from:-0}"
  python3 - "$1" "$from" "${row_log_to:--1}" "$error_pattern" "${expected_errors[@]}" <<'PY'
import re, sys
path, start, end, pattern, expected = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), re.compile(sys.argv[4]), [re.compile(e) for e in sys.argv[5:]]
with open(path, "rb") as log:
    log.seek(start)
    text = log.read() if end < 0 else log.read(max(end - start, 0))
for raw in text.splitlines():
    line = raw.decode(errors="replace")
    if pattern.search(line) and not any(e.search(line) for e in expected):
        print(line.rstrip())
PY
}
check_unexpected_log() { # LABEL LOG [STARTED_US]
  local label="$1" log="$2" log_errors
  local smoke_check_owner="$BASHPID" smoke_check_kind=log-audit smoke_check_started="${3:-${EPOCHREALTIME/./}}" smoke_check_read_started=""
  if ! log_errors="$(unexpected_log_errors "$log")"; then
    fail "$label unreadable: $log"
  elif [[ -n $log_errors ]]; then
    fail "$label holds errors:"
    # The first 20 distinct messages: the same line at another time is one.
    awk '{ key = $0; if (key ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] /) sub(/^[^ ]+ [^ ]+ +/, "", key) } !seen[key]++' <<<"$log_errors" | head -n 20
  else
    ok "$label holds no unexpected error ($log)"
  fi
}
# The shell log a top-level row reads, from where the row before it stopped
# reading to where the row's own checks and its restoration leave it, so no
# logged line falls between two rows: the window of the log the row started
# in and the whole log of a shell the row replaced before its restoration
# (row_log_check), and what the restoration then logs there (row_log_tail).
# row_log_end_path and row_log_end are where the next row's window starts. A
# shell the harness starts outside any row, as a restoration does, boots
# before that point: its start is no row's. A line the shell logs after a
# row's last read, as a process exit handler does, belongs to the next row.
row_log_read() { # LABEL LOG
  local started="${EPOCHREALTIME/./}"
  row_log_to="$(stat -c %s -- "$2" 2>/dev/null)" || row_log_to=-1
  check_unexpected_log "$1" "$2" "$started"
  row_log_end_path="$2"
  row_log_end="$row_log_to"
  row_log_to=-1
}
row_log_check() { # NAME
  [[ -z ${row_log_path-} ]] || row_log_read "$1: shell log" "$row_log_path"
  [[ -z ${instance_log:-} || $instance_log == "${row_log_path-}" ]] || row_log_read "$1: replacement shell log" "$instance_log"
}
row_log_tail() { # NAME
  if [[ -n ${row_log_end_path-} ]]; then
    row_log_path="$row_log_end_path"
    row_log_from="${row_log_end:-0}"
    row_log_read "$1: shell log after restoration" "$row_log_end_path"
  fi
  [[ -z ${instance_log:-} || $instance_log == "${row_log_end_path-}" ]] || { row_log_end_path="$instance_log"; row_log_end="$(stat -c %s -- "$instance_log" 2>/dev/null)" || row_log_end=0; }
}

# Arm process teardown before making either owned tree. The world removes
# those trees after every namespace process ends.
source "$repo/scripts/smoke/teardown.sh"

# The world owns both directories and keeps their backing storage until
# its after-namespace evidence copy finishes, including on runner SIGKILL.
sandbox="$(mktemp -d "$TMPDIR/vgshell-smoke.XXXXXX")"
rt_dir="$(mktemp -d "$XDG_RUNTIME_DIR/owned/vs.XXXXXX")"
if mkdir -p -- "$sandbox/evidence/failed"; then
  printf '%s\n' "$rt_dir" >"$sandbox/evidence/runtime" || true
  printf '%s\n' "$VGSHELL_WORLD_ROOT/runtime/${rt_dir##*/}" >"$sandbox/evidence/runtime-backing" || true
  printf '%s\n' "${smoke_log_dir:-$source_repo/tmp/qml-smoke}" >"$sandbox/evidence/destination" || true
fi
home="$sandbox/home"; mkdir -p "$home/.config/hypr"

# Add the observer to a copy; the live checkout never imports test code.
# A caller may set source_tree to another export of the shell, bin, config
# and themes, such as scripts/sandbox-shots.sh --rev; the scripts, the probe
# and the fixtures come from this checkout. The export stays in the world's
# root until that owner removes the whole root after namespace exit.
tree_harness_copy "$repo" "$sandbox/repo" "${source_tree:-$repo}"
tree_harness_engine "${source_tree:-$repo}" "$sandbox/repo" "$home/.local/share"
python3 - "$sandbox/repo" <<'PY'
import pathlib, shutil, sys
target = pathlib.Path(sys.argv[1])
# The copy ships no target: each would detect the host's own application on
# PATH, and its reload hook would signal that application in the live
# session. The rows add the fixture targets they read.
shutil.rmtree(target / "themes/targets")
(target / "themes/targets").mkdir()
PY

# Prepare source bytes in the mutation's private tree before publishing to
# a directory the shell has not read.
publish_file_control() { # MUTATION SOURCE_PATH DESTINATION EDITOR...
  local name="$1" file="$2" target="$3" stage="$sandbox/tree-$1"
  shift 3
  [[ $name =~ ^[[:alnum:]][[:alnum:]-]*$ && $target == "$sandbox/"* ]] || return 1
  [[ ! -e $target && ! -L $target ]] || return 1
  mkdir -m 700 -- "$stage" &&
    install -D -m 644 -- "$repo/$file" "$stage/$file" &&
    "$@" "$name" "$sandbox" &&
    mv -T -- "$stage/$file" "$target"
}
# Qt caches the first listing of each QML directory. Publish the checkout's
# startup controls before either module loads, including for archived trees.
startup_editor=(python3 -B "$repo/scripts/smoke/startup-controls.py")
publish_file_control harness-layer-no-left shell/Hosts/OverlaySurface.qml "$sandbox/repo/shell/Hosts/OverlaySurfaceNoLeft.qml" "${startup_editor[@]}" || exit 1
publish_file_control harness-layer-no-right shell/Hosts/OverlaySurface.qml "$sandbox/repo/shell/Hosts/OverlaySurfaceNoRight.qml" "${startup_editor[@]}" || exit 1
publish_file_control harness-layer-no-mask shell/Hosts/OverlaySurface.qml "$sandbox/repo/shell/Hosts/OverlaySurfaceNoMask.qml" "${startup_editor[@]}" || exit 1
publish_file_control harness-layer-no-ancestors shell/Hosts/OverlaySurface.qml "$sandbox/repo/shell/Hosts/OverlaySurfaceNoAncestors.qml" "${startup_editor[@]}" || exit 1
publish_file_control harness-voice-frame shell/Ui/feedback/VoiceOrb.qml "$sandbox/repo/shell/Ui/feedback/VoiceOrbFrameControl.qml" "${startup_editor[@]}" || exit 1
unset startup_editor

if [[ -n ${rev:-} ]]; then
  tree_smoke_observer "$repo" "$sandbox/repo" archive
else
  tree_smoke_observer "$repo" "$sandbox/repo"
fi
repo="$sandbox/repo"
# The device fakes, their stand-ins and guards; the paths it names go in
# every sandbox process's environment below.
source "$repo/scripts/smoke/devices.sh"
# Authentication sentinels record forbidden calls here. The last row,
# rows/auth-sentinel.sh, requires an empty log.
auth_log="$sandbox/auth-sentinel.calls"
# bin/vgshell-browser-policy sets its own PATH to the system directories and
# runs sudo from there, so no PATH sentinel can stand before its sudo. The
# copy's writer is a sentinel for the whole run, so a process that reaches
# it, such as vgs.themes's browser-policy TUI, never reaches the host's
# sudo. The stand-in terminal runs no such TUI script (terminal_stand_in
# below), and no row stands over the writer.
if [[ -e $repo/bin/vgshell-browser-policy ]]; then
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "vgshell-browser-policy $*" >>%q\nexit 1\n' "$auth_log" >"$repo/bin/vgshell-browser-policy"
  chmod 755 "$repo/bin/vgshell-browser-policy"
fi

cat >"$home/.config/hypr/hyprland.lua" <<'LUA'
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
-- Logs stay off while the startup latencies are read, since logging every
-- surface slows the first bar; compositor_logs_on creates this file and
-- reloads, and the cursor rows then read each cursor shape the compositor
-- takes from the shell through `hyprctl rollinglog`.
local logs = io.open(os.getenv("XDG_RUNTIME_DIR") .. "/compositor-logs")
if logs then logs:close() end
hl.config({
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true, disable_autoreload = true, enable_anr_dialog = true },
    animations = { enabled = false },
    -- The error overlay's text load can hang the compositor (lost wakeup in
    -- hyprgraphics CAsyncResourceGatherer::await, unfixed through 0.6.0); rows
    -- read `hyprctl configerrors`. Drop once hyprwm/hyprgraphics#52 is released.
    debug = { disable_logs = logs == nil, suppress_errors = true },
    -- No row runs an X11 client. The GPU fence kills the nested compositor
    -- and its Xwayland at the end of every run (scripts/smoke/gpu-fence.sh,
    -- scripts/smoke/teardown.sh), so an Xwayland never removes its
    -- /tmp/.X11-unix/X<n> socket and /tmp/.X<n>-lock file from the host's
    -- /tmp. nested_xwayland_check below fails a run that reads it on.
    xwayland = { enabled = false },
})
local function apply_smoke_workspace_rules(rules)
    for _, rule in ipairs(rules) do hl.workspace_rule(rule) end
end
-- The workspaces scene supplies its own table and applies it after the
-- held monitor layout. Otherwise the persistent workspaces let the bar
-- draw multiple pills, including one wider than the pill's floor.
if vgs_smoke_workspace_rules == nil then
    apply_smoke_workspace_rules({
        { workspace = "2", persistent = true },
        { workspace = "100", persistent = true },
    })
end
LUA
# mode_hold_file: the monitor rule a row holds, which hold_mode writes and
# release_mode removes. Keep the include literal for the Clear guard's
# source inventory. An empty seed is readable before the first hold.
mode_hold_file="$rt_dir/monitor-hold.lua"
case "$mode_hold_file" in
  /*) ;;
  *) printf 'qml-smoke: monitor-hold=nonabsolute\n' >&2; exit 1 ;;
esac
case "$mode_hold_file" in
  *[\"\'\\]*|*$'\n'*|*$'\r'*) printf 'qml-smoke: monitor-hold=unquotable\n' >&2; exit 1 ;;
esac
: >"$mode_hold_file"
printf 'local hold = io.open("%s")\nif hold then\n    hold:close()\n    dofile("%s")\nend\n' \
  "$mode_hold_file" "$mode_hold_file" >>"$home/.config/hypr/hyprland.lua"
# The consent row wires this file, so later rows compare it with the
# harness's own text.
cp -- "$home/.config/hypr/hyprland.lua" "$sandbox/hyprland-harness.lua"

# node on PATH may be a version-manager shim that reads the developer's own
# configuration and fails under the sandbox HOME; the world's PATH already
# leads with the binary it resolves to, alone in its directory
# (scripts/smoke/gpu-fence.sh), so the sandbox keeps that PATH as it is and
# a command the caller put first stays first. VGS_TEST_RUN, the test-run
# marker, keeps the theme judge from running a reload hook through the
# host's PATH or session: docs/architecture/validation.md.
if ! node_bin="$(node -e 'process.stdout.write(process.execPath)')"; then
  printf 'qml-smoke: status=not-measured missing=node-binary\n'
  exit 77
fi
# The Jarvis child always uses J09, including default-set startup. Only the
# disposable Service copy names test infrastructure.
"$node_bin" "$source_repo/scripts/fixtures/jarvis/prepare.js" "$source_repo" "$repo" "$sandbox/jarvis-world"
if env JARVIS_TEST_SCRATCH_ROOT="$TMPDIR" "$BASH" "$source_repo/scripts/lib/jarvis-env.sh" "$sandbox/jarvis-world/standins" -- true; then
  :
else
  jarvis_isolation_status=$?
  if [[ $jarvis_isolation_status == 77 ]]; then
    printf 'qml-smoke: status=not-measured reason=jarvis-isolation\n'
  else
    printf 'qml-smoke: jarvis-isolation=failed exit=%s\n' "$jarvis_isolation_status"
  fi
  exit "$jarvis_isolation_status"
fi
sandbox_env=(env -i
  HOME="$home" PATH="$PATH" USER="${USER:-$(id -un)}" TERM=dumb LANG=C.UTF-8
  XDG_RUNTIME_DIR="$rt_dir" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share"
  XDG_STATE_HOME="$home/.local/state" XDG_CACHE_HOME="$home/.cache" TMUX_TMPDIR="$rt_dir" VGS_TEST_RUN=1
  "${devices_env_words[@]}")

# The shell alone resolves hyprctl through this directory, so a row can
# stand a command in for it without touching what the rows themselves run.
# The stand-in execs the real binary; a row that needs a start failure
# swaps in a file whose interpreter does not exist, which exec refuses.
shim="$sandbox/shim"; mkdir -p "$shim"
# Keep availability at the real package owner even while a row replaces
# its other verbs. The same-directory copy retains its relative imports.
cp -- "$repo/bin/vgshell-pkg" "$repo/bin/vgshell-pkg.availability.js"
# Setup reads recipe metadata in every shell, copied Jarvis trees included.
# Only a row-owned delegate can answer non-AUR requests such as Slack.
printf '#!/usr/bin/env bash\nexec %q %q %q "$@"\n' "$node_bin" "$repo/scripts/fixtures/pkg/aur-curl.js" "$shim/curl.row" >"$shim/curl"
chmod 755 "$shim/curl"
if ! hyprctl_bin="$(command -v hyprctl)"; then
  printf 'qml-smoke: status=not-measured missing=hyprctl-binary\n'
  exit 77
fi
printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$hyprctl_bin" >"$shim/hyprctl.real"
printf '#!/nonexistent/interpreter\n' >"$shim/hyprctl.unstartable"
chmod 755 "$shim/hyprctl.real" "$shim/hyprctl.unstartable"
cp -- "$shim/hyprctl.real" "$shim/hyprctl"
# Rows swap the stand-in whole, so the shell never sees a half-written file.
shim_hyprctl() { cp -- "$shim/hyprctl.$1" "$shim/hyprctl.next" && mv -T -- "$shim/hyprctl.next" "$shim/hyprctl"; }
# crontab chooses the table it reads and writes by the caller's user, not
# by HOME, so a crontab the shell reached would be the user's own. The
# stand-in keeps the sandbox's table in $sandbox/crontab.table and logs each
# argv, one line of words, in $sandbox/crontab.calls; `crontab -l` without a
# table answers as cronie does. It stays for the whole run, so no row and no
# plugin the default set enables reaches the host's crontab.
cat >"$shim/crontab" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$sandbox/crontab.calls"
case "\${1:-}" in
  -l) if [[ -f "$sandbox/crontab.table" ]]; then cat -- "$sandbox/crontab.table"; else echo "no crontab for \$(id -un)" >&2; exit 1; fi ;;
  -) cat >"$sandbox/crontab.table" ;;
  *) exit 2 ;;
esac
EOF
chmod 755 "$shim/crontab"
# Authentication sentinels. No row may start a PAM conversation, a polkit
# authentication, a sudo, a keyring unlock or any other authentication
# against the host user: the nested sandbox shares the host's PAM, polkit
# and faillock. Every command that asks for one stands in the shell's own
# PATH directory for the whole run, ahead of the host's: sudo, doas, run0,
# pkexec and su log their argv to $auth_log and exit 1, running nothing;
# loginctl answers `show-user` with lingering off, the read the automations
# engine makes, and logs any other verb, such as enable-linger, which
# polkit may ask about; secret-tool answers `search` with nothing stored
# and `lookup` with no secret, the reads a background probe makes without
# unlocking, and logs any other verb, a store, a clear or an unlock. A row
# that needs one of them stands its own stub over the sentinel with
# sentinel_stand_over and puts the sentinel back with sentinel_restore;
# rows/auth-sentinel.sh reads the log empty at the end of the run.
for sentinel in sudo doas run0 pkexec su; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >>%q\nexit 1\n' "$sentinel" "$auth_log" >"$shim/$sentinel"
  chmod 755 "$shim/$sentinel"
done
cat >"$shim/loginctl" <<EOF
#!/usr/bin/env bash
if [[ \${1:-} == show-user ]]; then echo no; exit 0; fi
printf '%s\n' "loginctl \$*" >>"$auth_log"
exit 1
EOF
cat >"$shim/secret-tool" <<EOF
#!/usr/bin/env bash
case "\${1:-}" in
  search) exit 0 ;;
  lookup) exit 1 ;;
esac
printf '%s\n' "secret-tool \$*" >>"$auth_log"
exit 1
EOF
chmod 755 "$shim/loginctl" "$shim/secret-tool"
auth_sentinels=(sudo doas run0 pkexec su loginctl secret-tool)
# The device commands' stand-ins, in the same directory for the whole run
# (scripts/smoke/devices.sh), so no shell reaches the host's rfkill,
# browser opener or service manager.
devices_write_stand_ins
# Every shell's system-step probe reads the fakes' tree, whichever plugins
# the set starts with: a holder of `system` would otherwise probe the
# host's /sys and /dev. The tree is the world's, so this harness first
# takes it back to what the fence made.
if ! devices_tree_state="$(devices_system_acquire)"; then
  printf 'qml-smoke: system-tree=failed %s\n' "$devices_tree_state"
  exit 1
fi
if [[ -e $repo/bin/vgshell-system ]] && ! devices_tree_state="$(devices_system_tree)"; then
  printf 'qml-smoke: system-tree=failed %s\n' "$devices_tree_state"
  exit 1
fi
# SudoGrant.qml probes an absolute path, so the PATH sentinel cannot
# intercept it. The disposable tree supplies only the inactive reading.
install_sudo_grant_stand_in() { # OWNED_TREE AUTH_LOG
  local target="$1/bin/vgshell-sudo-grant" log="$2" staged
  [[ ! -L $target ]] || return 1
  [[ -e $target ]] || return 0
  [[ -f $target && -O $target ]] || return 1
  staged="$(mktemp -- "$target.XXXXXX")" || return
  if {
    cat <<'SH' &&
#!/bin/bash -p
if [[ $# == 1 && $1 == status ]]; then
  printf '%s\n' 'sudo-grant=inactive root-half=absent'
  exit 0
fi
SH
    printf '%s%q\n%s\n%s\n' \
      'printf "%s\n" "vgshell-sudo-grant refused=arguments" >>' "$log" \
      'printf "%s\n" "sudo-grant-fixture: refused=arguments" >&2' 'exit 2'
  } >"$staged" && chmod 755 -- "$staged" && mv -T -- "$staged" "$target"; then
    return 0
  fi
  rm -f -- "$staged"
  return 1
}
if ! install_sudo_grant_stand_in "$repo" "$auth_log"; then
  printf 'qml-smoke: sudo-grant-fixture=failed path=%s\n' "$repo/bin/vgshell-sudo-grant"
  exit 1
fi
# A row that needs one of the sentinels to answer its own way stands over
# it with sentinel_stand_over FILE, the script on stdin, and puts it back
# with sentinel_restore FILE. The first stand-over keeps the sentinel; a
# second one keeps that. $sentinels_stood lists each
# file stood over and not yet put back, one path per line, and
# rows/auth-sentinel.sh requires it empty and every sentinel in place.
sentinels_saved="$sandbox/sentinels"
sentinels_stood="$sandbox/sentinels.stood"
mkdir -p -- "$sentinels_saved"
: >"$sentinels_stood"
sentinel_saved() { printf '%s/%s' "$sentinels_saved" "$(printf '%s' "$1" | tr / %)"; }
sentinel_stand_over() { # FILE
  local saved
  saved="$(sentinel_saved "$1")"
  if [[ ! -e $saved ]]; then
    cp -p -- "$1" "$saved" || { fail "sentinel_stand_over: $1 could not be kept"; return 1; }
    printf '%s\n' "$1" >>"$sentinels_stood"
  fi
  cat >"$1.next" && chmod 755 "$1.next" && mv -f -- "$1.next" "$1"
}
sentinel_restore() { # FILE
  local saved
  saved="$(sentinel_saved "$1")"
  [[ -e $saved ]] || { fail "sentinel_restore: $1 was not stood over"; return 1; }
  mv -f -- "$saved" "$1"
  { grep -v -x -F -- "$1" "$sentinels_stood" || true; } >"$sentinels_stood.next"
  mv -f -- "$sentinels_stood.next" "$sentinels_stood"
}
# shell_resolves NAME: the file NAME resolves to on the PATH every sandbox
# shell starts with, and so every process it starts, a TUI included.
shell_resolves() { PATH="$shell_start_path" command -v -- "$1" || echo none; }
# The acme.dictation fixture's copy in the user plugin directory, which a
# row that holds dictation through it installs.
dictation_fixture="$home/.config/vgshell/plugins/acme.dictation"
# dictation_stand_ins on|off: the voxtype and wtype stand-ins in the shell's
# stand-in directory, swapped whole. `on` returns 1 unless the shell then
# resolves voxtype to the stand-in, so no caller enables a holder over the
# host's command.
dictation_stand_ins() { # on|off
  local name
  if [[ $1 == off ]]; then
    rm -f -- "${shim:?}/voxtype" "${shim:?}/wtype"
    rm -f -- "${sandbox:?}/voxtype-model-installed"
    return 0
  fi
  for name in voxtype wtype; do
    cp -- "$repo/scripts/smoke/fixtures/voxtype/$name" "$shim/$name.next" && chmod 755 "$shim/$name.next" && mv -T -- "$shim/$name.next" "$shim/$name" || return 1
  done
  touch -- "$sandbox/voxtype-model-installed"
  [[ $(shell_resolves voxtype) == "$shim/voxtype" ]]
}
# The stand-in's processes by role: `all` includes foreign processes and
# orphans; `owned` counts direct children and raw children of exactly one
# direct dictation transport. Fixture forks are not another owned role.
# With `pids` it prints all matching pids for cleanup.
dictation_processes() { # all|owned|pids
  python3 - "$shim/voxtype" "${shell_qs_pid:-none}" "$1" "$shell_tree/bin/lib/voxtype.py" <<'PY'
import os, sys
stand_in, shell, want, helper = sys.argv[1:]
counts = {scope: {"daemon": 0, "follower": 0, "other": 0} for scope in ("all", "owned")}
pids = []
for pid in os.listdir("/proc"):
    # This reader's own arguments name the stand-in too.
    if not pid.isdigit() or int(pid) == os.getpid():
        continue
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            args = f.read().decode(errors="replace").split("\0")
        with open(f"/proc/{pid}/status") as f:
            parent = next(line.split()[1] for line in f if line.startswith("PPid:"))
    except (OSError, StopIteration, IndexError):
        continue
    if stand_in not in args:
        continue
    verb = args[args.index(stand_in) + 1:]
    while len(verb) >= 2 and verb[0] in ("--config", "--audio-device"):
        verb = verb[2:]
    kind = "daemon" if verb[:1] == ["daemon"] else "follower" if verb[:2] == ["status", "--follow"] else "other"
    counts["all"][kind] += 1
    owned = parent == shell
    if not owned:
        try:
            with open(f"/proc/{parent}/cmdline", "rb") as f:
                owner_args = f.read().decode(errors="replace").split("\0")
            with open(f"/proc/{parent}/status") as f:
                owner_parent = next(line.split()[1] for line in f if line.startswith("PPid:"))
            role = "daemon" if kind == "daemon" else "follow" if kind == "follower" else "run"
            owned = owner_parent == shell and os.path.basename(owner_args[0]) == "python3" and owner_args[1:5] == [helper, "supervise", role, "voxtype"]
        except (OSError, StopIteration, IndexError):
            pass
    if owned:
        counts["owned"][kind] += 1
    pids.append(pid)
print(" ".join(pids) if want == "pids" else " ".join(f"{k}={v}" for k, v in counts[want].items()))
PY
}
dictation_lent() { lent dictation | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["daemon"], d["child"], ",".join(d["holders"]) or "-")'; }
# The host PATH always hides the stand-in registry, so removing a stand-in
# cannot expose its host command. Runners add only their own absent names.
# The host PATH links no command from the invoking user's home, judged by
# the PATH directory and by the file each link would resolve to. A per-user
# install or shim there (~/.local/bin, a version manager's installs and
# shims, ~/.cargo/bin) can install or update on use, and the shell runs
# `--version` on what it finds; a row that needs such a command writes its
# own stand-in. node alone is linked by its resolved binary, wherever it is.
python3 - "$sandbox/host-path" "$PATH" "$node_bin" "${device_stand_in_names[@]}" "${auth_sentinels[@]}" crontab hyprctl "${shell_hidden_commands[@]}" <<'PY'
import os, pwd, sys
links, path, node, taken = sys.argv[1], sys.argv[2], sys.argv[3], set(sys.argv[4:])
# HOME is the sandbox's own here; the account database names the user's.
home = os.path.realpath(pwd.getpwuid(os.getuid()).pw_dir)
def in_home(file):
    return os.path.commonpath([home, os.path.realpath(file)]) == home
os.mkdir(links)
os.symlink(node, os.path.join(links, "node"))
taken.add("node")
for directory in path.split(":"):
    if in_home(directory):
        continue
    try:
        names = sorted(os.listdir(directory))
    except OSError:
        continue
    for name in names:
        file = os.path.join(directory, name)
        if name in taken or not os.path.isfile(file) or not os.access(file, os.X_OK) or in_home(file):
            continue
        taken.add(name)
        os.symlink(file, os.path.join(links, name))
PY
shell_host_path="$sandbox/host-path"
shell_start_path="$shim:$shell_host_path"
# Quickshell links jemalloc, which reads MALLOC_CONF. junk:free fills freed
# memory, so a use-after-free in Quickshell or Qt crashes at its reader on
# the first run, where the row's crash check names it, instead of writing
# into a reused block that a later garbage collection trips on. Quickshell
# 0.3.1 as released frees each Hyprland request socket inside its own
# readyRead slot and crashes at start under it.
shell_start_words=(MALLOC_CONF=junk:free PATH="$shell_start_path" VGS_NOTIFICATIONS_SLACK_TEST_SECRET_TOOL_DIR="$shim")

# The test helpers, built from the repository into the sandbox, each with
# the code wayland-scanner generates from the protocol files it names. Each
# client is only ever run with the nested socket in its environment.
# click: one click through the nested compositor's virtual pointer
# protocol. toplevel: one xdg toplevel with a given app-id, so a row reads
# back how the nested compositor places a window of that class.
# keyboard: physical keycodes with explicit modifier transitions.
# build_helper NAME KEY SOURCE PROTOCOL_XML... [PACKAGES...]: each argument
# after SOURCE that ends in .xml is a protocol file, every other one a
# pkg-config package. A helper whose packages name wayland-server is a
# compositor and gets server headers; every other one is a wayland-client.
# A failed build exits 77 as missing=KEY-helper-build.
build_helper() {
  local name="$1" key="$2" source="$3" role=client arg protocols=() packages=() code=() flags
  shift 3
  for arg in "$@"; do
    if [[ $arg == *.xml ]]; then protocols+=("$arg"); else packages+=("$arg"); fi
  done
  for arg in "${packages[@]}"; do [[ $arg != wayland-server ]] || role=server; done
  [[ $role == server ]] || packages=(wayland-client "${packages[@]}")
  flags="$(pkg-config --cflags --libs "${packages[@]}")" || {
    printf 'qml-smoke: status=not-measured missing=%s-helper-packages\n' "$key"
    exit 77
  }
  for arg in "${protocols[@]}"; do code+=("$(basename -- "$arg" .xml)-protocol.c"); done
  if ! (cd "$sandbox" \
        && for arg in "${protocols[@]}"; do
             wayland-scanner "$role-header" "$arg" "$(basename -- "$arg" .xml)-$role-protocol.h" \
               && wayland-scanner private-code "$arg" "$(basename -- "$arg" .xml)-protocol.c" || exit 1
           done \
        && cc -o "$name" "$source" "${code[@]}" -I. $flags) >"$sandbox/$name-build.log" 2>&1; then
    printf 'qml-smoke: status=not-measured missing=%s-helper-build\n' "$key"
    cat "$sandbox/$name-build.log"
    exit 77
  fi
}
build_helper click pointer "$repo/scripts/smoke/pointer/click.c" "$repo/scripts/smoke/pointer/wlr-virtual-pointer-unstable-v1.xml"
build_helper toplevel toplevel "$repo/scripts/smoke/toplevel/toplevel.c" "$repo/scripts/smoke/toplevel/xdg-shell.xml"
build_helper keyboard keyboard "$repo/scripts/smoke/keyboard/keyboard.c" "$repo/scripts/smoke/keyboard/virtual-keyboard-unstable-v1.xml" xkbcommon
# sink: the compositor the nested Hyprland draws to (scripts/smoke/sink/sink.c),
# over the xdg-shell file the toplevel helper uses and the system's
# linux-dmabuf protocol file. It names the fence's first render node as the
# dmabuf main device, the node the nested compositor then renders on, and
# reads that node's render modifiers through EGL inside the fence.
if ! wayland_protocols="$(pkg-config --variable=pkgdatadir wayland-protocols)" || [[ -z $wayland_protocols ]]; then
  printf 'qml-smoke: status=not-measured missing=sink-helper-packages\n'
  exit 77
fi
build_helper sink sink "$repo/scripts/smoke/sink/sink.c" "$repo/scripts/smoke/toplevel/xdg-shell.xml" "$wayland_protocols/stable/linux-dmabuf/linux-dmabuf-v1.xml" wayland-server egl gbm libdrm
render_node=""
for candidate in /dev/dri/renderD*; do
  [[ -c $candidate ]] && { render_node="$candidate"; break; }
done
if [[ -z $render_node ]]; then
  printf 'qml-smoke: status=not-measured missing=render-node\n'
  exit 77
fi

# The authentication helpers under a process tree: pam_unix's unix_chkpwd,
# polkit's polkit-agent-helper-1 (its name cut to 15 bytes in /proc), sudo
# and faillock. No row may authenticate the host's user, so the lock row
# reads none. `auth_helpers PID` prints the ones running under
# PID now, one `name pid` per line, `none` for none. `auth_watch_start LOG`
# spawns a watcher that scans the harness's own tree, which holds every
# shell it starts, every 50 ms and appends each helper it sees once to LOG,
# so a helper that ran and exited between two reads of a row is on record;
# one shorter than a scan can slip past, which the plugins' own counts
# cover. The watcher's pid is in auth_watch_pid.
auth_scan_program='import os, sys, time
names = {"unix_chkpwd", "polkit-agent-he", "sudo", "faillock"}
def scan(root):
    children = {}
    for pid in filter(str.isdigit, os.listdir("/proc")):
        try:
            stat = open(f"/proc/{pid}/stat").read()
        except OSError:
            continue
        comm, rest = stat[stat.index("(") + 1:stat.rindex(")")], stat[stat.rindex(")") + 2:].split()
        children.setdefault(rest[1], []).append((pid, comm))
    found, todo = [], [root]
    while todo:
        for pid, comm in children.get(todo.pop(), []):
            if comm in names:
                found.append(f"{comm} {pid}")
            todo.append(pid)
    return found
if sys.argv[2] == "once":
    found = scan(sys.argv[1])
    print("\n".join(found) if found else "none")
else:
    seen = set()
    while True:
        for line in scan(sys.argv[1]):
            if line not in seen:
                seen.add(line)
                print(line, flush=True)
        time.sleep(0.05)'
auth_helpers() { python3 -c "$auth_scan_program" "$1" once; }
auth_watch_pid=""
auth_watch_start() { # LOG
  spawn "$1" python3 -c "$auth_scan_program" "$$" watch
  auth_watch_pid="$spawn_pid"
}
# Whether PID is in ROOT's tree, defaulting to the harness the watcher scans.
in_harness_tree() { # PID [ROOT]
  local pid="$1" root="${2:-$$}"
  while [[ $pid =~ ^[0-9]+$ && $pid -gt 1 ]]; do
    [[ $pid == "$root" ]] && { echo yes; return; }
    pid="$(sed 's/.*) //' "/proc/$pid/stat" 2>/dev/null | cut -d' ' -f2)" || break
  done
  echo no
}

# The delimiter separates the complete environment from the executable.
# Trailing row assignments must be checked before they can override a display.
spawn_display() { # LOG ENV_WORDS... -- CLIENT ARGS...
  local log="$1"
  local -a shell_env=()
  shift
  spawn_pid=""
  while (( $# )) && [[ $1 != -- ]]; do shell_env+=("$1"); shift; done
  if (( $# < 2 )); then
    fail "spawn-display: refused arguments=environment-boundary"
    return 1
  fi
  shift
  nested_input_check "$1" || return 1
  spawn "$log" "${shell_env[@]}" "$@"
}
# Start a command in its own session and process group; the pid doubles as
# the pgid for teardown and is left in spawn_pid. Not a command substitution,
# because a subshell could not append to pgids. LOG is made here, before the
# fork: the background child opens its own redirect after spawn returns, so
# a caller's first read would find no file.
spawn_pid=""
spawn() { # LOG CMD...
  local log="$1" stream="${display_stream_kind:-}" registration=refused log_fd; shift
  display_stream_kind=""
  spawn_pid=""
  # One output destination, acquired before observation. The recorder has
  # no writer and its refusal cannot change or prevent this launch.
  exec {log_fd}>"$log" || return 1
  if [[ -n $stream ]]; then
    registration="$(display_record_call log "$stream" "$log" "/proc/$BASHPID/fd/$log_fd")" || registration=refused
  fi
  setsid "$@" >&"$log_fd" 2>&1 {log_fd}>&- &
  spawn_pid=$!
  pgids+=("$spawn_pid")
  exec {log_fd}>&-
  if [[ -n $stream ]]; then
    display_record_call launched "$stream" "$registration" "$spawn_pid" "$log" >/dev/null || true
  fi
}

# Two private D-Bus daemons stand in for the session and system buses, with
# no service directories, so nothing is activated on them and the shell's
# notification server and polkit agent never reach the user's buses.
bus_config() { # SOCKET
  cat <<XML
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=$1</listen>
  <auth>EXTERNAL</auth>
  <policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy>
</busconfig>
XML
}
bus_config "$rt_dir/bus" >"$sandbox/session-bus.xml"
bus_config "$rt_dir/system-bus" >"$sandbox/system-bus.xml"

echo "qml-smoke: sandbox $sandbox"
spawn "$sandbox/session-bus.log" "${sandbox_env[@]}" dbus-daemon --nofork --config-file="$sandbox/session-bus.xml"
spawn "$sandbox/system-bus.log" "${sandbox_env[@]}" dbus-daemon --nofork --config-file="$sandbox/system-bus.xml"
for _ in $(seq 1 50); do [[ -S $rt_dir/bus && -S $rt_dir/system-bus ]] && break; sleep 0.1; done
if [[ ! -S $rt_dir/bus || ! -S $rt_dir/system-bus ]]; then
  printf 'qml-smoke: status=not-measured missing=sandbox-bus\n'; exit 77
fi

# One receipt stream for this owned nested instance. Its evidence directory
# outlives scratch removal. The ready pipe acknowledges a bound control
# socket without a file watcher or a second deadline owner.
mkdir -p "$source_repo/tmp"
display_record_call() {
  local status=0
  if python3 "$display_record_dir/recorder.py" request "$display_record_dir/control" "$@"; then return 0; else status=$?; fi
  # The recorder reports a completed row-operation refusal separately
  # from a lost collection request. The caller retains that row failure.
  [[ $status != 74 ]] || return "$status"
  # A refused/lost client request must survive even if no collector saw it.
  printf '%s\n' "$1" >>"$display_record_dir/request-failed"
  return 1
}
display_record_close() { # ORIGINAL_STATUS ORIGIN, before producer TERM
  display_record_call close "$1" "$2" >/dev/null
}

display_record_finish() { # ORIGINAL_EXIT, after the producer groups end
  local original_exit="$1" recorder_exit=0 finalizer_errors=0 reason=normal group
  if [[ -n ${qml_smoke_completion:-} ]]; then
    reason="world-exit:$original_exit"
  else
    [[ $original_exit == 0 || $original_exit == 1 || $original_exit == 77 ]] || reason="interrupted:$original_exit"
  fi
  for group in "${pgids[@]}"; do
    [[ $group == "$display_record_pid" ]] || wait "$group" 2>/dev/null || true
  done
  if [[ -n ${qml_smoke_completion:-} ]]; then
    display_record_call mark world-result "$original_exit" "${failures:-unreported}" "${behaviour_failures:-unreported}" "$qml_smoke_completion" >/dev/null || finalizer_errors=1
  else
    display_record_call mark original-result "$original_exit" "${failures:-unreported}" "${behaviour_failures:-unreported}" >/dev/null || finalizer_errors=1
  fi
  if ! display_record_call stop "$reason" >/dev/null; then
    finalizer_errors=1
    kill -TERM -- "-$display_record_pid" 2>/dev/null || true
  fi
  wait "$display_record_pid" || recorder_exit=$?
  [[ $recorder_exit == 0 ]] || finalizer_errors=1
  if [[ -n ${qml_smoke_completion:-} ]]; then
    printf 'world_exit=%s\nrecorder_exit=%s\nproducer_groups=terminated-before-recorder-drain\ncompletion=%s\n' "$original_exit" "$recorder_exit" "$qml_smoke_completion" >"$display_record_dir/teardown"
  else
    printf 'original_exit=%s\nrecorder_exit=%s\nproducer_groups=terminated-before-recorder-drain\n' "$original_exit" "$recorder_exit" >"$display_record_dir/teardown"
  fi
  python3 "$display_record_dir/recorder.py" retain "$display_record_dir" "$sandbox" "$rt_dir" "$home" || finalizer_errors=1
  if ! python3 "$display_record_dir/recorder.py" complete "$display_record_dir" "$finalizer_errors"; then
    printf 'qml-smoke: display-record=finalization-unavailable path=%s\n' "$display_record_dir" >&2
    printf '{"localRecord":"incomplete","problems":["finalizer:receipt-unavailable"]}\n' >"$display_record_dir/completeness.json"
    finalizer_errors=1
  fi
  if [[ -n ${qml_smoke_completion:-} ]]; then
    printf 'qml-smoke: display-record-retained=%s world_exit=%s recorder_exit=%s completion=%s\n' "$display_record_dir" "$original_exit" "$recorder_exit" "$qml_smoke_completion"
  else
    printf 'qml-smoke: display-record-retained=%s original_exit=%s recorder_exit=%s\n' "$display_record_dir" "$original_exit" "$recorder_exit"
  fi
  return "$finalizer_errors"
}
# display_record_arm DIR CMD...: spawn CMD, the recorder serving DIR, and
# wait for the ready line it writes once its control socket is bound. Only
# the recorder holds a write end of the ready pipe, so a recorder that exits
# before that line ends the read at end of file; no deadline that a slow
# healthy start could outlast. A recorder that did not arm ends the run
# with a keyed line and 77. scripts/test-smoke-display-record.sh runs it.
display_record_arm() { # DIR CMD...
  local dir="$1" log="$1/recorder.log" answer="" held ready_r ready_w status=0
  shift
  mkfifo -m 600 "$dir/ready"
  # On Linux an O_RDWR open of a FIFO does not wait for a peer (fifo(7)), so
  # the one-way ends open here without blocking.
  exec {held}<>"$dir/ready"
  exec {ready_r}<"$dir/ready" {ready_w}>"$dir/ready"
  exec {held}<&-
  spawn "$log" "$@"
  display_record_pid="$spawn_pid"
  # The recorder inherited the write end; no later child may.
  exec {ready_w}>&-
  if IFS= read -r -u "$ready_r" answer; then
    exec {ready_r}<&-
    [[ $answer == ready ]] && return 0
    printf 'qml-smoke: display-record=arm-failed cause=unexpected-answer answer=[%s] log=%s\n' "$answer" "$log"
    exit 77
  fi
  exec {ready_r}<&-
  wait "$display_record_pid" || status=$?
  printf 'qml-smoke: display-record=arm-failed cause=recorder-exited status=%s log=%s\n' "$status" "$log"
  tail -n 5 -- "$log" || true
  exit 77
}
display_record_dir="$(mktemp -d "$source_repo/tmp/display-record/run.XXXXXX")"
if [[ -n ${qml_smoke_completion:-} ]]; then
  printf '%s\0' "$VGSHELL_WORLD_ROOT" "$sandbox" "$display_record_dir" "$qml_smoke_completion" >"$qml_smoke_attempt/world"
fi
display_record_program >"$display_record_dir/recorder.py"
display_record_arguments=()
[[ -z ${qml_smoke_completion:-} ]] || display_record_arguments+=("$qml_smoke_completion")
display_record_arm "$display_record_dir" "${sandbox_env[@]}" python3 -u "$display_record_dir/recorder.py" serve "$display_record_dir" "${display_record_arguments[@]}"
display_record_scope() {
  display_scope=unknown
  display_rows=()
  case "$self" in
    "$source_repo/scripts/qml-smoke.sh")
      if [[ -n ${first_bar_runs:-} ]]; then
        display_scope=first-bar-context
      else
        display_scope=smoke-context
        for display_row_name in "${qml_smoke_rows[@]}"; do
          if qml_smoke_wanted "$display_row_name"; then display_rows+=("$display_row_name"); fi
        done
        for display_row_name in "${display_rows[@]}"; do
          [[ $display_row_name != displays-modes ]] || display_scope=display-smoke
        done
      fi ;;
    "$source_repo/scripts/measure-shader.sh") display_scope=shader-context ;;
    "$source_repo/scripts/sandbox-shots.sh") display_scope=screenshot-context ;;
  esac
  display_record_call scope "$display_scope" "$self" "${#argv[@]}" "${argv[@]}" "${display_rows[@]}" >/dev/null || true
}
display_record_scope
display_record_call mark run-inputs "${argv[*]:-}" "${sandbox_env[@]}" "${shell_start_words[@]}" >/dev/null || true
cp -- "$home/.config/hypr/hyprland.lua" "$display_record_dir/hyprland.lua"
printf 'qml-smoke: display-record=%s\n' "$display_record_dir/events.jsonl"
# The sink is the nested compositor's display, in place of the live
# session's. Its socket exists only once it listens (sink.c), and its name
# is no wayland-* name, which the nested socket wait below takes for the
# nested compositor's own.
sink_socket="$rt_dir/vgs-sink"
spawn "$sandbox/sink.log" "${sandbox_env[@]}" "$sandbox/sink" "$sink_socket" "$render_node"
sink_pid="$spawn_pid"
# sink_alive: true while the sink runs. Once it has exited, sink_exit
# holds `sink=exited status=<its wait status, 128+N for signal N>
# last=[<its last log line>]` and it returns 1. It reads the status in the
# shell that started the sink, so a caller never runs it in a subshell;
# scripts/smoke/evidence.py retains sink.log beside a failed row.
sink_exit=""
sink_alive() {
  [[ -z $sink_exit ]] || return 1
  kill -0 "$sink_pid" 2>/dev/null && return 0
  local status=0
  wait "$sink_pid" 2>/dev/null || status=$?
  sink_exit="sink=exited status=$status last=[$(tail -n 1 -- "$sandbox/sink.log" 2>/dev/null)]"
  return 1
}
# sink_not_measured: the start's end as a keyed 77 once the sink is gone,
# with its log's tail.
sink_not_measured() {
  printf 'qml-smoke: status=not-measured missing=sink %s\n' "${sink_exit:-sink=running socket=absent}"
  tail -n 5 -- "$sandbox/sink.log" || true
  exit 77
}
for _ in $(seq 1 200); do
  [[ ! -S $sink_socket ]] || break
  sink_alive || break
  sleep 0.05
done
[[ -S $sink_socket ]] || { sink_alive || true; sink_not_measured; }
# sink_check: fails the run's current row once with sink_exit when the
# sink has exited: the nested compositor then draws to a closed display,
# and the rows after it fail for that. teardown.sh prints the same line
# for every runner.
sink_reported=""
sink_check() {
  sink_alive && return 0
  [[ -z $sink_reported ]] || return 0
  sink_reported=1
  row_class=operation fail "$sink_exit"
}
# The nested compositor carries the words start_shell gives a shell and
# the sandbox's buses, so a shell `vgshell restart` relaunches through its
# dispatch finds the same stand-ins and reaches no bus of the user's
# (rows/start-order.sh). It sets the Wayland and Hyprland variables of its
# children itself.
display_stream_kind=wayland
hypr_default_config="$(realpath -e -- "$home/.config/hypr/hyprland.lua")"
spawn "$sandbox/hyprland.log" "${sandbox_env[@]}" "${shell_start_words[@]}" \
  DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/system-bus" \
  WAYLAND_DEBUG=client WAYLAND_DISPLAY="$sink_socket" Hyprland --config "$hypr_default_config"
compositor_pid="$spawn_pid"
display_record_call mark compositor-launch "$compositor_pid" >/dev/null || true
compositor_started_ns="$(date +%s%N)"

nested_socket=""
for _ in $(seq 1 200); do
  for candidate in "$rt_dir"/wayland-*; do
    [[ -S $candidate ]] && { nested_socket="${candidate##*/}"; break; }
  done
  [[ -n $nested_socket ]] && break
  kill -0 "$compositor_pid" 2>/dev/null || break
  sink_alive || break
  sleep 0.1
done
if [[ -z $nested_socket ]]; then
  # A dead sink takes the compositor down with it, so the sink is read
  # again here whichever check ended the wait, and named first.
  sink_alive || sink_not_measured
  printf 'qml-smoke: status=not-measured missing=nested-compositor\n'
  tail -n 20 "$sandbox/hyprland.log"
  exit 77
fi
signature=""
display_signatures=()
for d in "$rt_dir"/hypr/*/; do
  if [[ -d $d ]]; then
    display_signature_candidate="${d%/}"
    display_signatures+=("${display_signature_candidate##*/}")
  fi
done
if [[ ${#display_signatures[@]} == 1 ]]; then signature="${display_signatures[0]}"; fi
if [[ -z $signature ]]; then
  printf 'qml-smoke: status=not-measured missing=nested-instance-signature\n'; exit 77
fi
display_record_call bind "$signature" "$rt_dir/hypr/$signature/.socket2.sock" "$compositor_pid" "$rt_dir/$nested_socket" >/dev/null || true
ok "nested compositor up: socket=$nested_socket"

shell_env=("${sandbox_env[@]}" WAYLAND_DISPLAY="$nested_socket" HYPRLAND_INSTANCE_SIGNATURE="$signature"
  DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/system-bus")
# The fonts a qs started without `vgshell run` loads, as
# shell/Commons/Theme.qml reads them: the sandbox tree's bundled files. The
# runner names its own copies (bin/vgshell font_copies).
bundled_fonts=(VGSHELL_FONT_SANS="$repo/shell/assets/fonts/InterVariable.ttf" VGSHELL_FONT_MONO="$repo/shell/assets/fonts/JetBrainsMono-Variable.ttf")
# smoke_finish: the run's closing verdict, after the log tails of a run
# that failed; a run that does not pass exits with the verdict's status.
# Defined before hypr-call.sh, whose stall handler ends the run through it
# from the first call on.
smoke_finish() {
sink_check
if [[ $failures -gt 0 ]]; then
  echo "--- instance log tail"; tail -n 40 "${instance_log:-$sandbox/qs.log}" 2>/dev/null || true
  # Hyprland ends its log without a newline; sed adds the one the verdict
  # line after it needs.
  echo "--- nested compositor log tail"; tail -n 40 "$rt_dir"/hypr/*/hyprland.log 2>/dev/null | sed '$a\' || true
fi
local status=0
smoke_verdict "$failures" "$behaviour_failures" "$rt_dir"/hypr/*/hyprland.log || status=$?
display_record_close "$status" smoke_finish || true
[[ $status -eq 0 ]] || exit "$status"
}
source "$repo/scripts/smoke/hypr-call.sh"
display_record_call anr-arm "$sandbox" "$rt_dir" "$hypr_bound_s" >/dev/null || { printf 'qml-smoke: anr=arm-failed\n'; exit 1; }

# The nested output can take a moment to appear. The shell starts once the
# compositor lists monitors and every one has a size, so no bar is built
# for the placeholder screen Qt invents when a compositor has no output
# yet, nor for the 0x0 FALLBACK monitor Hyprland lists when no output is
# ready two seconds after launch. Hyprland configures no layer surface on
# a monitor with no size, so a bar there would never lay out or reserve
# space. sized_monitors prints the monitor count, or 0 while any listed
# monitor has no size, then each monitor as NAME:WxH.
sized_monitors() {
  hypr -j monitors | python3 -c 'import json,sys; ms=json.load(sys.stdin); print(len(ms) if ms and all(m["width"] > 0 and m["height"] > 0 for m in ms) else 0, ",".join("%s:%dx%d" % (m["name"], m["width"], m["height"]) for m in ms))'
}
nested_elapsed_secs() {
  local now_ns="$1" waited_ms
  waited_ms=$(((now_ns - compositor_started_ns) / 1000000))
  printf '%s.%02d' "$((waited_ms / 1000))" "$((waited_ms % 1000 / 10))"
}
# nested_monitor_wait_secs bounds the wait from the compositor's launch,
# and every start prints how long it waited, keyed secs=. A 10 s bound
# lost eight runs of seven lanes to an unsized monitor on 2026-10-09
# between 10:24Z and 12:47Z, up to ten lanes on the host; those runs left
# no later reading.
# Twelve starts of `qml-smoke.sh --first-bar-runs 12` on cachy, the same
# day at 12:57Z and host load 9.1, each read 0.33 to 0.34 s. No start
# came late in that run, so 60 s is not a measured late time: it is 180
# times the reading, and a monitor that never gets a size still ends as
# exit 77 after it.
nested_monitor_wait_secs=60
monitors=-1
monitors_seen=""
monitors_record=""
monitors_record_last=$'\001'
compositor_gone=""
while :; do
  if read -r monitors monitors_seen < <(sized_monitors 2>/dev/null); then
    if [[ $monitors_seen != "$monitors_record_last" ]]; then
      monitors_record+=" $(nested_elapsed_secs "$(date +%s%N)"):${monitors_seen:-none}"
      monitors_record_last="$monitors_seen"
    fi
    if [[ $monitors -gt 0 ]]; then break; fi
  fi
  kill -0 "$compositor_pid" 2>/dev/null || { compositor_gone=1; break; }
  sink_alive || break
  (($(date +%s%N) - compositor_started_ns < nested_monitor_wait_secs * 1000000000)) || break
  sleep 0.2
done
nested_monitor_ready_secs="$(nested_elapsed_secs "$(date +%s%N)")"
nested_monitor_readings="${monitors_record# }"
[[ -n $nested_monitor_readings ]] || nested_monitor_readings=none
if [[ $monitors -gt 0 ]]; then
  printf 'qml-smoke: nested-monitor-ready secs=%s bound_secs=%d\n' "$nested_monitor_ready_secs" "$nested_monitor_wait_secs"
  ok "nested compositor lists $monitors monitor(s): $monitors_seen"
elif ! sink_alive; then
  sink_not_measured
elif [[ -n $compositor_gone ]]; then
  printf 'qml-smoke: status=not-measured missing=nested-compositor secs=%s\n' "$nested_monitor_ready_secs"
  tail -n 20 "$sandbox/hyprland.log"
  exit 77
elif [[ -n $monitors_seen ]]; then
  printf 'qml-smoke: status=not-measured nested-monitor=unsized monitors=%s secs=%s bound_secs=%d\n' "$monitors_seen" "$nested_monitor_ready_secs" "$nested_monitor_wait_secs"
  printf 'qml-smoke: nested-monitor-readings monitors=%s\n' "$nested_monitor_readings"
  echo "the nested compositor still listed a monitor with no size $nested_monitor_ready_secs s after its launch, at the $nested_monitor_wait_secs s bound, so it would configure no bar; FALLBACK is Hyprland's placeholder when no output is ready. Run the smoke again"
  exit 77
else
  printf 'qml-smoke: status=not-measured missing=nested-monitor secs=%s bound_secs=%d\n' "$nested_monitor_ready_secs" "$nested_monitor_wait_secs"; exit 77
fi
# nested_xwayland_check: ok when the nested compositor reads xwayland:enabled
# off, which the hyprland.lua above sets, and a keyed failure for on, for a
# failed call and for a reply that holds no bool. Hyprland 0.56.2 answers
# `{"option": "xwayland:enabled", "bool": false, "set": true }`, read from
# a nested instance of `scripts/qml-smoke.sh --rows windows` on 2026-10-17.
nested_xwayland_check() {
  local reply enabled
  if ! reply="$(hypr -j getoption xwayland:enabled)"; then
    enabled=unreadable
  elif ! enabled="$(python3 -c '
import json, sys
try:
    print(int(json.loads(sys.argv[1])["bool"]))
except (ValueError, KeyError, TypeError):
    print("unreadable")
' "$reply")"; then
    enabled=unreadable
  fi
  if [[ $enabled == 0 ]]; then
    ok "nested compositor reports xwayland:enabled 0"
  else
    fail "nested-xwayland: enabled=$enabled want=0"
    echo "        an Xwayland the fence kills leaves its /tmp/.X11-unix socket and /tmp/.X<n>-lock file on the host"
  fi
}
nested_xwayland_check
# The widget rows use a third-party widget placed in the user file before
# the shell starts. The file places the workspaces and clock under their
# former Bar IDs and saves the clock's settings on the Bar. rows/bar.sh
# reads back the renamed placements and the clock's migrated settings.
# The launcher and the notifications, first-party and so
# enabled by default, start disabled here: their shortcuts, IPC targets,
# notification subscriber and server would sit in every lending record the
# capability rows read back. rows/launcher.sh and rows/notifications.sh
# enable them. vgs.settings, Plugins, is always on, so its service is
# built in every run; its `plugins` row keeps its widget off the bar, so
# the first presence places nothing. rows/manager.sh shows the widget and
# rows/settings.sh hides it again.
# vgs.agent-warden and vgs.agent-debug start disabled for the same reason.
# vgs.devtools starts disabled too: its
# service's IPC target and status record would sit in the capability rows'
# lending records, and its queries would run the host's mise;
# rows/devtools.sh enables it over stub commands. vgs.automations starts
# disabled for the same reason. vgs.polkit starts disabled, since polkit is
# exclusive and the capability rows' fixture holds it.
# vgs.lock starts disabled for the launcher's reason, and its idle watch
# would lock the session under the rows after five minutes; rows/lock.sh
# enables it and disables it again. vgs.greeter starts disabled, since it
# holds `system` beside the system-steps fixture; rows/greeter.sh enables
# it and disables it again. vgs.keyhints starts disabled for the
# launcher's reason; rows/keyhints.sh enables it and disables it again.
# vgs.scratchpads starts disabled for the launcher's reason;
# rows/scratchpads.sh enables it and disables it again. The screensaver
# row restores its incoming enablement after its checks. vgs.sudo starts disabled,
# so no row counts its widget in the bar or its hold of `sudo`.
# vgs.local-sync starts disabled, since its service reads the user
# manager's units through systemctl at start.
# The System family's ids, vgs.system, vgs.sound, vgs.bluetooth,
# vgs.network, vgs.vpn, vgs.displays, vgs.mouse and vgs.keyboard, start
# disabled before any of them ships, so a section that lands enables its
# own plugin in its row over the device fakes (scripts/smoke/devices.sh)
# and no earlier row, lending record or first-bar reading counts it. The
# configuration keeps an id no plugin has and `vgshell plugin list` reports
# it as unknown. The default set below names none of them: it starts
# every first-party plugin, as a live session does.
# vgs.themes starts disabled: a row's theme apply writes a selection that
# an enabled Themes would draw into every later layers reading. Rows that
# read Themes enable it when they start.
#
# plugin_set, which scripts/qml-smoke.sh sets, picks the set the shell
# starts with: `smoke`, the rows' own set above, or `default`, the shipped
# configuration's, with every first-party plugin enabled as in a live
# session, which rows/start-order.sh and the default-set first-bar
# readings start (docs/architecture/validation.md § Latency budgets).
plugin_set="${plugin_set:-smoke}"

# devtools_stand_ins: vgs.devtools's host commands in the shell's own PATH
# directory: a mise whose installs are one key per line of
# $dev_state/installed, with one global tool no row declares, a docker and
# a podman that hold no container, and a pacman that owns no file. The
# mise answers what list, launchers and pkg check ask: its version,
# `ls --json` and `ls --global --json` from the installed keys, `which`
# for no command and `outdated --json` with no update. Writing them again
# resets the installs.
dev_state="$sandbox/devtools-mise"
devtools_stand_ins() {
  mkdir -p "$dev_state"
  echo "github:acme/extra" >"$dev_state/installed"
  cat >"$shim/mise" <<EOF
#!/usr/bin/env bash
case "\$1" in
  --version) echo "2026.9.9 linux-x64 (stub)" ;;
  ls)
    first=1
    printf '{'
    while IFS= read -r key; do
      [[ -n \$key ]] || continue
      [[ \$first == 1 ]] || printf ','
      first=0
      printf '"%s":[{"version":"1.0.0","installed":true,"active":true}]' "\$key"
    done <"$dev_state/installed"
    printf '}\n' ;;
  which) printf 'mise ERROR %s is not a mise bin. Perhaps you need to install it first.\n' "\$2" >&2; exit 1 ;;
  outdated) echo '{}' ;;
  *) exit 0 ;;
esac
EOF
  printf '#!/bin/sh\nexit 0\n' >"$shim/docker"
  printf '#!/bin/sh\nexit 0\n' >"$shim/podman"
  cat >"$shim/pacman" <<'SH'
#!/bin/sh
if [ "$*" = "-Qql -- vgshell-quickshell" ]; then
  printf "error: package 'vgshell-quickshell' was not found\n" >&2
else
  echo "error: No package owns $2" >&2
fi
exit 1
SH
  chmod 755 "$shim/mise" "$shim/docker" "$shim/podman" "$shim/pacman"
}

# automations_stand_ins STUB: vgs.automations's host commands in the
# shell's own PATH directory, each logging its argv as one JSON line in
# STUB/<name>.calls: a systemctl that answers every verb and fails
# daemon-reload while STUB/fail-reload exists, a systemd-run that runs the
# argv after `--` with its --setenv words exported, a notify-send that
# prints an id. loginctl stays the harness's sentinel, which answers
# show-user with lingering off, the read the engine makes, and logs any
# other verb. A shim file one of them covers is kept under STUB/saved until
# automations_stand_ins_restore STUB puts it back and removes the
# stand-ins. rows/windows.sh and the Settings scene of
# scripts/sandbox-shots.sh enable the plugin over them.
automations_stand_in_names=(systemctl systemd-run notify-send)
automations_stand_ins() { # STUB
  local stub="$1" name
  mkdir -p -- "$stub/saved"
  for name in "${automations_stand_in_names[@]}"; do
    if [[ -e $shim/$name ]]; then mv -- "$shim/$name" "$stub/saved/$name"; fi
  done
  cat >"$shim/systemctl" <<EOF
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$stub/systemctl.calls"
if [[ \${2:-} == daemon-reload && -e "$stub/fail-reload" ]]; then echo "Failed to reload daemon: stand-in" >&2; exit 1; fi
exit 0
EOF
  cat >"$shim/systemd-run" <<EOF
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$stub/systemd-run.calls"
while [[ \$# -gt 0 && \$1 != -- ]]; do
  case "\$1" in --setenv=*) export "\${1#--setenv=}" ;; esac
  shift
done
shift
"\$@" >>"$stub/systemd-run.out" 2>&1 || true
EOF
  cat >"$shim/notify-send" <<EOF
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$stub/notify-send.calls"
echo 7
EOF
  chmod 755 "$shim/systemctl" "$shim/systemd-run" "$shim/notify-send"
}
automations_stand_ins_restore() { # STUB
  local name
  for name in "${automations_stand_in_names[@]}"; do
    if [[ -e $1/saved/$name ]]; then mv -f -- "$1/saved/$name" "$shim/$name"; else rm -f -- "$shim/$name"; fi
  done
}

# local_sync_stand_ins WORLD: vgs.local-sync's reads of the user manager
# and its journal over the fixture world in WORLD, so no shell that runs
# Local Sync reads the host's journal or its user manager. The device
# stand-in systemctl answers the unit list and the unit properties with no
# unit, which a caller plants over with device_reply for its own units. A
# journalctl in the shell's own PATH directory answers a job's journal
# read with the lines of WORLD/journal.jsonl whose _SYSTEMD_USER_UNIT the
# read's -u words name, a pattern as journalctl matches it, and follows
# WORLD/manager.jsonl from its end for the user manager's lines, writing
# its pid to WORLD/follow.calls. A busctl there answers GetUnitProcesses on
# the user bus with the processes of the tree whose root pid
# WORLD/pids/<unit> holds, only the root while WORLD/hide-engines exists,
# and none for a unit with no such file. Each logs the argv of a call it
# answers as one JSON line in WORLD/<name>.calls, and runs any other call
# as the host's program, unchanged, so another reader on the PATH, such as
# a later row, gets the host's answer; a program the host lacks answers as
# a missing command does, 127. A caller that plants the stand-ins removes
# them in its own restoration, as start-order and reset do after
# default_set_prepare. local_sync_stand_ins_restore WORLD puts back the
# shim files and the systemctl replies they covered.
local_sync_stand_in_names=(journalctl busctl)
local_sync_stand_ins() { # WORLD
  local world="$1" name props journalctl_bin busctl_bin
  # A tree that ships no Local Sync, as an older one a capture runs, has
  # nothing to stand in for.
  [[ -f $repo/shell/plugins/vgs.local-sync/SyncLogic.js ]] || return 0
  journalctl_bin="$(command -v journalctl)" || journalctl_bin=""
  busctl_bin="$(command -v busctl)" || busctl_bin=""
  props="$(node -e 'const { load } = require(process.argv[1]); process.stdout.write(load(process.argv[2]).SHOW_PROPERTIES.join(","))' \
    "$repo/bin/lib/qml-library.js" "$repo/shell/plugins/vgs.local-sync/SyncLogic.js")" || { fail "local_sync_stand_ins: the unit property list is unreadable"; return 1; }
  mkdir -p -- "$world/saved" "$world/pids"
  touch -- "$world/journal.jsonl" "$world/manager.jsonl"
  for name in "${local_sync_stand_in_names[@]}"; do
    if [[ -e $shim/$name && ! -e $world/saved/$name ]]; then mv -- "$shim/$name" "$world/saved/$name"; fi
  done
  if [[ -e $devices_dir/replies/systemctl.json && ! -e $world/saved/systemctl.json ]]; then cp -- "$devices_dir/replies/systemctl.json" "$world/saved/systemctl.json"; fi
  printf '%s\n' "$props" >"$world/props"
  device_reply systemctl 0 "" --user list-unit-files --type=service --no-legend --plain
  device_reply systemctl 0 "" --user show --timestamp=unix -p "$props" "*.service"
  cat >"$shim/journalctl" <<EOF
#!/usr/bin/env bash
if [[ "\$*" == "--user --follow --lines=0 --output=json _SYSTEMD_USER_UNIT=init.scope" ]]; then
  python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$world/journalctl.calls"
  printf '%s\n' "\$\$" >>"$world/follow.calls"
  exec tail -n 0 -F -- "$world/manager.jsonl"
fi
exec python3 - "$world" $(printf '%q' "$journalctl_bin") "\$@" <<'PY'
import fnmatch, json, os, sys
world, host, argv = sys.argv[1], sys.argv[2], sys.argv[3:]
head = ["--user", "--no-pager", "-o", "json", "-n", "200"]
units = argv[len(head):]
if argv[:len(head)] != head or not units or len(units) % 2 or any(w != "-u" for w in units[0::2]):
    if not host:
        sys.exit(print("journalctl: command not found", file=sys.stderr) or 127)
    os.execv(host, [host] + argv)
with open(os.path.join(world, "journalctl.calls"), "a") as out:
    out.write(json.dumps(argv) + "\n")
patterns = units[1::2]
lines = [l for l in open(os.path.join(world, "journal.jsonl")).read().splitlines() if l and any(fnmatch.fnmatchcase(json.loads(l).get("_SYSTEMD_USER_UNIT", ""), p) for p in patterns)]
print("\n".join(lines[-200:]))
PY
EOF
  cat >"$shim/busctl" <<EOF
#!/usr/bin/env bash
if [[ \$# == 9 && "\${*:1:8}" == "--user --json=short call org.freedesktop.systemd1 /org/freedesktop/systemd1 org.freedesktop.systemd1.Manager GetUnitProcesses s" ]]; then
  python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$world/busctl.calls"
  exec python3 - "$world" "\$9" <<'PY'
import json, os, sys
world, unit = sys.argv[1], sys.argv[2]
procs = []
root_file = os.path.join(world, "pids", unit)
if "/" not in unit and os.path.exists(root_file):
    root = int(open(root_file).read())
    parents = {}
    for entry in os.listdir("/proc"):
        if entry.isdigit():
            try:
                parents[int(entry)] = int(open(f"/proc/{entry}/stat").read().rsplit(")", 1)[1].split()[1])
            except (OSError, IndexError, ValueError):
                pass
    tree, queue = [root], [root]
    while queue and not os.path.exists(os.path.join(world, "hide-engines")):
        pid = queue.pop()
        for child, parent in parents.items():
            if parent == pid:
                tree.append(child)
                queue.append(child)
    for pid in tree:
        try:
            line = open(f"/proc/{pid}/cmdline").read().rstrip("\0").replace("\0", " ")
        except OSError:
            continue
        procs.append(["/user.slice/user-1000.slice/user@1000.service/app.slice/" + unit, pid, line])
print(json.dumps({"type": "a(sus)", "data": [procs]}))
PY
fi
[[ -n $(printf '%q' "$busctl_bin") ]] || { echo "busctl: command not found" >&2; exit 127; }
exec $(printf '%q' "$busctl_bin") "\$@"
EOF
  chmod 755 "$shim/journalctl" "$shim/busctl"
}
local_sync_stand_ins_restore() { # WORLD
  local name
  [[ -f $1/props ]] || return 0
  for name in "${local_sync_stand_in_names[@]}"; do
    if [[ -e $1/saved/$name ]]; then mv -f -- "$1/saved/$name" "$shim/$name"; else rm -f -- "${shim:?}/$name"; fi
  done
  if [[ -e $1/saved/systemctl.json ]]; then mv -f -- "$1/saved/systemctl.json" "$devices_dir/replies/systemctl.json"; else rm -f -- "${devices_dir:?}/replies/systemctl.json"; fi
}

# The libsecret stand-in vgs.notifications reads its Slack tokens
# through, in the directory the harness hands the shell as
# VGS_NOTIFICATIONS_SLACK_TEST_SECRET_TOOL_DIR. $shim/secret-tool.states
# holds `<account> <state>` lines, and an account holds its token while its
# state reads `present`, none for `absent` or an account the file does not
# list, and holds it in a locked collection for `locked`. `lookup` answers
# as the photo helper reads it; `search` answers as libsecret's secret-tool
# does, the item and an unlocked secret on stdout and the attributes and a
# lock on stderr, for the token probe. Every token starts xoxp-smoke-.
# `store` and `clear`, as the core's SecretWriter runs them for the
# Settings page's Connect and Disconnect (D061), set the account's state to
# `present` and `absent`, but a clear leaves a `locked` account as it is and
# still exits 0, as libsecret's clear deletes unlocked items only and asks
# for no unlock. A store keeps stdin, the secret, byte for byte in
# $shim/secret-tool.stdin.<account>, and records its call only after stdin
# reaches EOF. A reader that sees the store call sees the whole secret.
# slack_states STATES: the states file rewritten from STATES, lines joined
# by `;`. secret_tool_stand_in STATES: the stand-in written, with STATES.
slack_states() { tr ';' '\n' <<<"$1" >"$shim/secret-tool.states"; }
secret_tool_stand_in() { # STATES
  slack_states "$1"
  sentinel_stand_over "$shim/secret-tool" <<SH
#!/usr/bin/env bash
states="$shim/secret-tool.states"
set_state() { { grep -v -F -x -e "\$1 present" -e "\$1 absent" -e "\$1 locked" "\$states" || true; printf '%s %s\\n' "\$1" "\$2"; } >"\$states.next" && mv -f -- "\$states.next" "\$states"; }
if [[ \${1:-} == store ]]; then
  [[ \${2:-} == --label=* && \${3:-} == service && \${4:-} == vgs-notifications && \${5:-} == account && \$# -eq 6 ]] || exit 1
  cat >"$shim/secret-tool.stdin.\$6"
  set_state "\$6" present
  printf '%s\\n' "\$*" >>"$shim/secret-tool.calls"
  exit 0
fi
if [[ \${1:-} == clear ]]; then
  [[ \${2:-} == service && \${3:-} == vgs-notifications && \${4:-} == account && \$# -eq 5 ]] || exit 1
  printf '%s\\n' "\$*" >>"$shim/secret-tool.calls"
  grep -q -F -x -e "\$5 locked" "\$states" || set_state "\$5" absent
  exit 0
fi
[[ \${2:-} == service && \${3:-} == vgs-notifications && \${4:-} == account && \$# -eq 5 ]] || exit 1
account="\$5" state=absent
while read -r name answer; do [[ \$name == "\$account" ]] && state="\$answer"; done <"$shim/secret-tool.states"
token="xoxp-smoke-\$(tr : - <<<"\$account")"
case "\${1:-}:\$state" in
  lookup:present) printf '%s\\n' "\$token" ;;
  search:present) printf '[/1]\\nlabel = VGS notifications Slack token\\nsecret = %s\\n' "\$token"; printf 'attribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
  search:locked) printf '[/1]\\nlabel = VGS notifications Slack token\\n'; printf 'secret-tool: Cannot get secret of a locked object\\nattribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
  search:absent) ;;
  *) exit 1 ;;
esac
SH
}
# set_slack_photos on|absent: the vgs.notifications row of the user file
# names the owner-only Slack photos extra, `slackPhotos: true`, or leaves
# it out, as a fresh profile does, with a row left holding only its id
# removed
# (docs/decisions/D075-consumer-features-need-no-developer-setup.md).
set_slack_photos() { # on|absent
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json, sys
path, want = sys.argv[1], sys.argv[2]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if isinstance(r, dict) and r.get("id") == "vgs.notifications"), None)
if row is None:
    row = {"id": "vgs.notifications"}
    rows.append(row)
if want == "on":
    row["slackPhotos"] = True
elif want == "absent":
    row.pop("slackPhotos", None)
    if list(row) == ["id"]:
        rows.remove(row)
else:
    sys.exit("set_slack_photos: want on or absent, got " + want)
print(json.dumps(doc))
PY
}

# Smoke profiles can wait longer than the product idle deadline for row
# admission or a timed-window hold. Lock tests opt into their own deadline.
smoke_idle_lock_off() {
  user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.lock"), None)
if row is None:
    row = {"id": "vgs.lock"}
    rows.append(row)
row["idleLockSeconds"] = 0
print(json.dumps(doc))
PY
}

# default_set_world WORLD: the stand-ins a shell that runs the default
# set's services starts over. The files they replace are kept under WORLD
# once, at the first call, and default_set_world_restore WORLD puts them
# back, so a row that enables those services on a configuration of its
# own, as open-split's sweep does, can take them back.
# Every host command a default-set service runs at start reaches a
# stand-in, does not run or only reads: vgs.devtools's queries reach
# devtools_stand_ins; vgs.updates reads updates_cache_fresh's status cache;
# vgs.agent-warden notifies only once the warden's status file exists,
# which no start finds; vgs.notifications reads its token only through the
# secret-tool sentinel, which answers every search with nothing stored and
# every lookup with no secret; vgs.ai-usage finds no account folder in
# the sandbox HOME, so it runs no tool and sends no request; vgs.voice
# holds `dictation`, whose core owner finds no voxtype, which the caller
# hides (shell_hidden_commands), starts no daemon and logs
# dictation_absent_errors; vgs.webapps lists its own icons
# under the sandbox HOME and asks xdg-mime for the https default;
# vgs.printers's lpstat and ipptool reach their stand-ins, which answer
# from the sandbox's CUPS world, and its dbus-monitor listens on the
# sandbox's system bus; vgs.local-sync reads no unit and follows an
# empty manager journal through local_sync_stand_ins over WORLD/local-sync.
default_set_world_paths=("$shim/mise" "$shim/docker" "$shim/podman" "$shim/pacman" "$dev_state" "$home/.local/state/vgshell/updates/status.json")
default_set_world() { # WORLD
  local world="$1" i
  expected_errors+=("${dictation_absent_errors[@]}")
  if [[ ! -e $world/saved/taken ]]; then
    mkdir -p -- "$world/saved"
    for i in "${!default_set_world_paths[@]}"; do
      if [[ -e ${default_set_world_paths[i]} ]]; then cp -a -- "${default_set_world_paths[i]}" "$world/saved/$i" || return; fi
    done
    touch -- "$world/saved/taken"
  fi
  local_sync_stand_ins "$world/local-sync" || return
  devtools_stand_ins
  updates_cache_fresh
}
default_set_world_restore() { # WORLD
  local world="$1" i path
  [[ -e $world/saved/taken ]] || return 0
  local_sync_stand_ins_restore "$world/local-sync" || return
  for i in "${!default_set_world_paths[@]}"; do
    path="${default_set_world_paths[i]}"
    rm -rf -- "${path:?}" || return
    if [[ -e $world/saved/$i ]]; then cp -a -- "$world/saved/$i" "$path" || return; fi
  done
  rm -rf -- "${world:?}/saved"
}

# default_set_prepare PLUGINS_JSON [DISABLED_JSON]: what a start over the
# default set needs before the shell starts: default_set_world's
# stand-ins, then the user file. The user file names no bar and disables
# no first-party plugin, so the shipped bar and every first-party plugin
# build; it enables the third-party plugins PLUGINS_JSON lists, a JSON
# list of ids, and disables those DISABLED_JSON lists and every other
# plugin installed under the user's plugins directory, which an earlier
# row left there, so the first presence places none of their widgets.
default_set_prepare() { # PLUGINS_JSON [DISABLED_JSON]
  default_set_world "$sandbox/default-set-world" || return
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" "${2:-[]}" <<'PY'
import json, os, sys
user, plugins, disabled = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
installed = os.path.join(os.path.dirname(user), "plugins")
left = sorted(d for d in os.listdir(installed) if d not in plugins and d not in disabled) if os.path.isdir(installed) else []
disabled = disabled + left
print(json.dumps({"version": 2, "plugins": [{"id": p} for p in plugins], "disabledPlugins": disabled}))
PY
  smoke_idle_lock_off
}
# updates_cache_fresh: the shipped vgs.updates's status cache written as a
# check that ended now and listed nothing, so its service starts no check
# for hours: each probe of a check runs a host package manager or a git
# fetch, which only rows/updates.sh's copy confines.
updates_cache_fresh() {
  mkdir -p "$home/.local/state/vgshell/updates"
  python3 - "$home/.local/state/vgshell/updates/status.json" <<'PY'
import json, os, sys, time
cache = sys.argv[1]
with open(cache + ".tmp", "w") as out:
    json.dump({"checkedAt": int(time.time() * 1000), "sources": []}, out)
os.replace(cache + ".tmp", cache)
PY
}

mkdir -p "$home/.config/vgshell"
case "$plugin_set" in
  smoke)
    tick="$home/.config/vgshell/plugins/acme.tick"
    mkdir -p "$tick"
    cp -R "$repo/scripts/smoke/fixtures/plugins/acme.tick/." "$tick/"
    user_config_write cat <<'JSON'
{ "version": 2, "bar": { "id": "vgs.bar", "layout": { "left": [{ "id": "vgs.bar/left-workspaces" }], "center": [{ "id": "vgs.bar/center-clock" }, { "id": "acme.tick" }], "right": [] } }, "plugins": [{ "id": "vgs.settings" }, { "id": "acme.tick", "format": "ddd d MMM  HH:mm" }, { "id": "vgs.bar", "clockFormat": "dddd HH:mm", "calendarUrl": "https://example.invalid/calendar/{year}/{month}/{day}", "openWith": "chromium/Default" }], "disabledPlugins": ["vgs.launcher", "vgs.notifications", "vgs.updates", "vgs.agent-warden", "vgs.agent-debug", "vgs.devtools", "vgs.automations", "vgs.google-drive", "vgs.polkit", "vgs.lock", "vgs.jarvis", "vgs.system", "vgs.sound", "vgs.bluetooth", "vgs.power", "vgs.network", "vgs.vpn", "vgs.displays", "vgs.mouse", "vgs.keyboard", "vgs.capture", "vgs.greeter", "vgs.keyhints", "vgs.scratchpads", "vgs.screensaver", "vgs.ai-usage", "vgs.traffic", "vgs.tray", "vgs.voice", "vgs.webapps", "vgs.clipboard", "vgs.sysmon", "vgs.sudo", "vgs.printers", "vgs.themes", "vgs.remote-desktop", "vgs.local-sync"] }
JSON
    ;;
  default) default_set_prepare '[]' ;;
  *) printf 'qml-smoke: refused: plugin-set=%s\n' "$plugin_set"; exit 2 ;;
esac

now_ms() { echo $(( $(date +%s%N) / 1000000 )); }
# CPU pressure is read from the run's own processes: the cgroup this
# harness runs in, which gpu-fence.sh's bubblewrap shares with every
# process of the world, as it unshares no cgroup namespace. A lane run's
# cgroup is its systemd unit, which holds the runner, validate and this one
# world while the nested smoke runs alone (VGS-2465 notes the units read on
# 2026-11-12). The host's file is read only for logs: another lane's load
# raises it without slowing this world's tasks unless they wait, which the
# world's own file counts. A row's readings are judged by the world's.
# world_pressure_path: that cgroup's cpu.pressure, from the unified
# hierarchy's `0::` line of /proc/self/cgroup; nothing when it is unread.
world_pressure_path() {
  local lines
  lines="$(</proc/self/cgroup)" 2>/dev/null || return 0
  [[ $lines =~ (^|$'\n')0::(/[^$'\n']*) ]] || return 0
  printf '/sys/fs/cgroup%s/cpu.pressure\n' "${BASH_REMATCH[2]%/}"
}
world_pressure_file="$(world_pressure_path)"
host_pressure_file=/proc/pressure/cpu
# pressure_some_us FILE: the `total=` field of the `some` line of a PSI
# file, the microseconds in which at least one runnable task it covers
# waited for a CPU. Prints nothing when FILE is empty or unreadable, which
# a verdict reads as unread.
pressure_some_us() {
  local kind rest
  [[ -n $1 ]] || return 0
  { while read -r kind rest; do
      if [[ $kind == some && $rest =~ total=([0-9]+) ]]; then printf '%s\n' "${BASH_REMATCH[1]}"; return 0; fi
    done <"$1"; } 2>/dev/null || true
}
# cpu_some_us: the world's stall total, which every latency reading is
# judged by. host_cpu_some_us: the host's, a logged note beside it.
cpu_some_us() { pressure_some_us "$world_pressure_file"; }
host_cpu_some_us() { pressure_some_us "$host_pressure_file"; }
# cpu_some_pct START_US END_US MS: the percent of a window of MS
# milliseconds in which some runnable task waited for a CPU, from two
# stall totals read at its start and its end, with one
# decimal; `unmeasured` when either total is empty or the window has no
# length. It is a record for reading a slow window, not a gate. The load
# average is no measure of this: it counts tasks running on a CPU and
# tasks in uninterruptible sleep, so on a host with many CPUs a high load
# can mean no task waited at all.
cpu_some_pct() {
  local tenths
  if [[ -n $1 && -n $2 && $3 -gt 0 ]]; then
    # Stalled microseconds over the window's milliseconds is the percent
    # in tenths.
    tenths=$(( ($2 - $1) / $3 ))
    echo "$((tenths / 10)).$((tenths % 10))"
  else
    echo unmeasured
  fi
}
# The pressure ceiling comes from the owner-approved cachy measurement:
# Ryzen 9 9950X, 2026-10-08, VGS-1100 note 1791448368, highest 1.4%.
# VGS-1064 directive 1791486985 excludes every reading above twice that
# pressure, including fast readings. That 1.4% was a reading of the
# host's file; 2.8 now judges the world's. The world's file reads at or
# below the host's in every paired reading retained on cachy: the
# notifications emoji readings of 2026-11-09 to 11-12 (VGS-2397, VGS-2418,
# VGS-2507 and main-run logs) read the world at 0.0 to 0.4% on a quiet
# host at 0.3 to 1.5%, and at 13.6 to 27.7% when the host read 66.6 to
# 76.6% (VGS-2465). This restates the smoke policy; it changes no product
# or architecture boundary.
latency_pressure_limit=2.8
latency_pressure_verdict() { # MS CPU_SOME_PCT BUDGET_MS
  local ms="$1" pressure="$2" budget="$3" pressure_tenths limit_tenths
  if [[ ! $ms =~ ^[0-9]+$ || ! $pressure =~ ^[0-9]+\.[0-9]$ || ! $budget =~ ^[0-9]+$ ]]; then
    echo unread
    return
  fi
  pressure_tenths=$((10#${pressure%.*} * 10 + 10#${pressure#*.}))
  limit_tenths=$((10#${latency_pressure_limit%.*} * 10 + 10#${latency_pressure_limit#*.}))
  if ((pressure_tenths > limit_tenths)); then echo unmeasured
  elif ((10#$ms <= 10#$budget)); then echo within
  else echo over
  fi
}
latency_pressure_check() { # ROW READING MS CPU_SOME_PCT BUDGET_MS
  local row="$1" reading="$2" ms="$3" pressure="$4" budget="$5" result
  result="$(latency_pressure_verdict "$ms" "$pressure" "$budget")"
  printf '  latency_%s_ms=%s budget_ms=%s cpu_some_pct=%s result=%s\n' "$reading" "${ms:-unmeasured}" "$budget" "$pressure" "$result"
  case "$result" in
    within) ok "$reading meets its latency budget" ;;
    unmeasured) not_measured "$row" "$reading-cpu_some_pct=$pressure-above-$latency_pressure_limit" ;;
    over) fail "$reading latency $ms ms over budget $budget ms" ;;
    unread) fail "$reading reading unavailable: latency_ms=${ms:-unmeasured} cpu_some_pct=$pressure" ;;
    *) fail "$reading verdict invalid: $result" ;;
  esac
}
# The host's physical cores: the distinct sibling lists of its CPUs. Empty
# or 0 when the topology is unreadable. Host load and load per core are
# logged beside a reading and judge none: SMT siblings can slow a task
# without a wait any pressure file counts. A row that takes smoke_hold
# states why on its tracker item (docs/architecture/validation.md §
# Latency budgets).
latency_cores="$(sort -u /sys/devices/system/cpu/cpu[0-9]*/topology/core_cpus_list 2>/dev/null | wc -l)" || latency_cores=""
# load_per_core LOAD: a 1-minute load average as /proc/loadavg writes it
# over latency_cores, floored to two decimals; `unmeasured` when either
# is unreadable.
load_per_core() {
  local load="$1" hundredths
  if [[ ! $load =~ ^[0-9]+\.[0-9]{2}$ || ! $latency_cores =~ ^[0-9]+$ ]] || ((10#$latency_cores == 0)); then
    echo unmeasured
    return
  fi
  hundredths=$(((10#${load%.*} * 100 + 10#${load#*.}) / 10#$latency_cores))
  printf '%d.%02d\n' "$((hundredths / 100))" "$((hundredths % 100))"
}
# The host's 1-minute load average, the first field of /proc/loadavg.
# Prints nothing when /proc/loadavg is unreadable.
load_average() {
  local load rest
  { read -r load rest </proc/loadavg && printf '%s\n' "$load"; } 2>/dev/null || true
}
# The timed-window hold uses two flock(1) files in the caller's
# smoke_hold_dir. The smoke driver gives each attempt its own directory
# (VGS-2817). Other validations can continue while it reads a window.
# The shader runner uses the common git directory to share its hold with
# non-smoke validation rows. Each reading keeps its pressure checks.
# Within a shared directory, every row that no other row holds keeps
# vgs-smoke-hold shared while it runs (smoke_hold_row), and smoke_hold
# takes it exclusively around a timed window, so the window starts once
# every other world's current row has ended. Linux grants a new shared
# flock while an exclusive one waits, so a waiting hold would starve
# behind rows that keep starting. The turn lock, vgs-smoke-turn, stands in
# front of the hold: every row start, retake and window takes it
# exclusively and keeps it until its own hold is granted. Among worlds
# whose revisions share it, a window holding it waits only for the rows
# already running, and the rows and windows that reach it later wait
# behind it; a row holding it waits only for the window already running,
# so a stream of windows from another world, such as measure-shader.sh's
# back-to-back scenes, cannot pass that row again and again. Each wait is
# one lock take, so its heartbeat lines reach the driver's no-progress
# watcher.
# A window inside a row ends by converting its exclusive hold to shared in
# place, never by dropping it and queueing again, so the row's checks after
# the window, such as a dismiss of the toast the window timed, wait on no
# other world. flock(2) on the descriptor that holds the lock deletes the
# old lock and inserts the new one under one hold of the inode's lock-list
# spinlock (fs/locks.c flock_lock_inode, Linux v7.3), and a waiting
# exclusive take that wakes retries under it and blocks again on the
# shared lock: no other world's window starts between this window and the
# rest of its row. The conversion admits no window, only a row start
# already waiting on the hold, and it takes no lock, so it adds no wait to
# the order above.
# Each lock wait ends at the driver's no-progress bound,
# qml_smoke_idle_secs, and the turn lock is dropped then, so one paused or
# stuck world stalls no other world past it. A row start whose turn wait
# reaches the bound still takes its shared lock; only one
# whose shared wait reaches it, behind another world's hold for a whole
# bound, goes on without it. A timed window whose wait reaches the bound
# runs without the hold and is judged as one without it; with nothing to
# convert, its row takes the shared lock again behind the turn lock before
# the window's command runs.
# Each lock lives in a holder process of its own, a bash that keeps the
# lock's descriptor while it waits on a sleep that has none, never in a
# descriptor of this shell, so no process a row or a hold starts inherits
# it (D053 records that leak through an inherited lock), the shell
# start-order starts inside its window included. A killed run's PID
# namespace ends its holders, which frees their locks.
smoke_hold_depth=0 smoke_hold_shared="" smoke_hold_pid="" smoke_hold_retake=false
# smoke_lock_take MODE NAME: flock MODE, -s or -x, on smoke_hold_dir's
# vgs-smoke-NAME, opened read-only and held by a background process that
# starts nothing more, its pid in smoke_lock_pid and the path its
# conversion answers on in smoke_lock_reply (smoke_lock_share). Waits
# until the lock is held or qml_smoke_idle_secs have passed, printing a
# line every half bound, at most each minute, so the driver's no-progress
# stop, which fires at that bound, reads the wait as progress
# (qml-smoke.sh). Returns 1 with the cause in smoke_lock_cause, which
# starts `wait-bound` for a wait that reached the bound.
smoke_lock_take() { # MODE NAME
  local answer="$sandbox/smoke-lock.$2.$BASHPID.$SRANDOM" said="" status=0 waited=0 bound="${qml_smoke_idle_secs:-}" beat next
  smoke_lock_pid="" smoke_lock_reply="" smoke_lock_cause=""
  if [[ -z ${smoke_hold_dir:-} ]]; then smoke_lock_cause=lock-dir-unset; return 1; fi
  if [[ ! $bound =~ ^[1-9][0-9]*$ ]]; then smoke_lock_cause="wait-bound-unread value=[$bound]"; return 1; fi
  beat=$((bound / 2))
  ((beat >= 1)) || beat=1
  ((beat <= 60)) || beat=60
  rm -f -- "$answer" "$answer.new" "$answer.log" "$answer.share" "$answer.share.new"
  # flock(1) locks the descriptor bash opened, and the holder bash keeps
  # it; its sleep closes it. flock -w gives up at the bound with the -E
  # status, 75. The holder writes its one outcome, held or flock's status,
  # to a new file and renames it onto ANSWER, so ANSWER is whole whenever it
  # exists. Each take names its own ANSWER: a turn take and a hold take can
  # be live at once. held is written once both traps are in place, so the
  # harness signals only a holder that handles the signal. Bash's wait
  # returns when a trapped signal arrives, so the holder waits again while
  # its sleep lives. USR1 converts the lock with flock -n -s, which cannot
  # wait, and answers on ANSWER.share as ANSWER is written.
  "$BASH" -c 'flock -E 75 -w "$2" "$1" 3 || { echo "flock-status=$?" >"$3.new" && mv -- "$3.new" "$3"; exit; }
    sleep infinity 3<&- >/dev/null 2>&1 &
    s=$! reply=$3.share
    drop() { kill "$s" 2>/dev/null; wait "$s"; exit "${1:-0}"; }
    share() { local said=shared; flock -n -s 3 || said="flock-status=$?"; echo "$said" >"$reply.new" && mv -- "$reply.new" "$reply"; }
    trap drop TERM HUP INT
    trap share USR1
    echo held >"$3.new" && mv -- "$3.new" "$3" || drop "$?"
    while kill -0 "$s" 2>/dev/null; do wait "$s"; done' \
    smoke-lock "$1" "$bound" "$answer" </dev/null >/dev/null 2>"$answer.log" 3<"$smoke_hold_dir/vgs-smoke-$2" &
  smoke_lock_pid=$!
  next=$((SECONDS + beat))
  # The answer is polled every 50 ms, so an uncontended take costs about one
  # poll; a holder gone with no answer ends the wait.
  while [[ ! -e $answer ]] && kill -0 "$smoke_lock_pid" 2>/dev/null; do
    if ((SECONDS >= next)); then
      waited=$((waited + beat)) next=$((next + beat))
      printf 'qml-smoke: smoke-hold waiting lock=%s mode=%s secs=%s\n' "$2" "$1" "$waited"
    fi
    sleep 0.05
  done
  [[ ! -e $answer ]] || IFS= read -r said <"$answer" || said=""
  if [[ $said == held ]]; then
    rm -f -- "$answer" "$answer.log"
    smoke_lock_reply="$answer.share"
    return 0
  fi
  wait "$smoke_lock_pid" || status=$?
  if [[ $said == flock-status=75 ]]; then
    smoke_lock_cause="wait-bound secs=$bound lock=$2 mode=$1"
  else
    printf -v smoke_lock_cause 'holder-exited status=%s said=%q log=%q' "$status" "$said" "$(tr '\n' ' ' <"$answer.log" 2>/dev/null)"
  fi
  rm -f -- "$answer" "$answer.new" "$answer.log"
  smoke_lock_pid=""
  return 1
}
# smoke_lock_drop PID: end a holder smoke_lock_take started, which frees
# its lock, and reap it. Holders end only here or with the world, so PID
# still names this shell's own unreaped child.
smoke_lock_drop() { # PID
  kill -TERM "$1" 2>/dev/null || true
  wait "$1" 2>/dev/null || true
}
# smoke_lock_share PID REPLY: convert the lock of holder PID, which
# smoke_lock_take started and named REPLY for, to shared in place, so it
# is held throughout. The reply is polled every 50 ms while the holder
# lives, for at most qml_smoke_idle_secs. Returns 1, the holder dropped,
# with the cause in smoke_lock_cause when the reply is not `shared`.
smoke_lock_share() { # PID REPLY
  local said="" bound="${qml_smoke_idle_secs:-}" deadline
  smoke_lock_cause=""
  deadline=$((SECONDS + bound))
  if kill -USR1 "$1" 2>/dev/null; then
    while [[ ! -e $2 ]] && kill -0 "$1" 2>/dev/null && ((SECONDS < deadline)); do sleep 0.05; done
    [[ ! -e $2 ]] || IFS= read -r said <"$2" || said=""
  fi
  rm -f -- "$2" "$2.new"
  if [[ $said == shared ]]; then return 0; fi
  if [[ -n $said ]]; then
    smoke_lock_cause="share-refused said=$said"
  elif kill -0 "$1" 2>/dev/null; then
    smoke_lock_cause="share-unanswered secs=$bound"
  else
    smoke_lock_cause="share-holder-gone"
  fi
  smoke_lock_drop "$1"
  return 1
}
# smoke_hold_share: ordinary admission and retake. Take the turn lock,
# then, still holding it, the shared hold, so a window that reaches the
# turn lock later waits for this row; then drop it. A turn wait that reaches
# the bound, behind a window draining another world's long row, takes the
# shared hold without the turn lock and names it in smoke_hold_turn_cause.
# Returns 1 with smoke_lock_cause when the shared hold is not taken.
smoke_hold_share() {
  local turn="" status=0
  smoke_hold_turn_cause=""
  if smoke_lock_take -x turn; then
    turn=$smoke_lock_pid
  elif [[ $smoke_lock_cause == wait-bound* ]]; then
    smoke_hold_turn_cause=$smoke_lock_cause
  else
    return 1
  fi
  smoke_lock_take -s hold || status=$?
  ((status != 0)) || smoke_hold_shared=$smoke_lock_pid
  [[ -z $turn ]] || smoke_lock_drop "$turn"
  return "$status"
}
# smoke_hold_row begin|unwind|end NAME: smoke_row's boundary. A row that no
# other row holds takes the shared lock as it begins, printing how long it
# waited, and drops it as it ends. unwind, after the row's source returns,
# ends a hold that a failed command left open inside its window.
smoke_hold_row() { # begin|unwind|end NAME
  local started
  case "$1" in
    begin)
      smoke_hold_depth=$((smoke_hold_depth + 1))
      ((smoke_hold_depth == 1)) || return 0
      started="$(now_ms)"
      if smoke_hold_share; then
        printf 'qml-smoke: smoke-hold row=%s lock=shared wait_ms=%s%s\n' "$2" "$(( $(now_ms) - started ))" "${smoke_hold_turn_cause:+ turn=none cause=[$smoke_hold_turn_cause]}"
      elif [[ $smoke_lock_cause == wait-bound* ]]; then
        printf 'qml-smoke: smoke-hold row=%s lock=shared hold=none cause=[%s]\n' "$2" "$smoke_lock_cause"
      else
        row_class=operation fail "$2: smoke-hold lock=shared unavailable cause=[$smoke_lock_cause]"
      fi ;;
    unwind)
      if ((smoke_hold_depth == 1)) && [[ -n $smoke_hold_pid ]]; then smoke_hold_end; fi ;;
    end)
      smoke_hold_depth=$((smoke_hold_depth - 1))
      ((smoke_hold_depth == 0)) || return 0
      if [[ -n $smoke_hold_shared ]]; then
        smoke_lock_drop "$smoke_hold_shared"
        smoke_hold_shared=""
      fi ;;
    *) fail "smoke_hold_row: refused: phase=$1" ;;
  esac
}
# smoke_hold ROW WINDOW CMD...: CMD, a row's timed window, between
# smoke_hold_begin and smoke_hold_end, and CMD's status. A row whose window
# is a block of its own code calls the two itself.
smoke_hold() { # ROW WINDOW CMD...
  smoke_hold_begin "$1" "$2"
  shift 2
  "$@"
  local status=$?
  smoke_hold_end
  return "$status"
}
# smoke_hold_begin ROW WINDOW: drop this world's shared hold first, since
# a window holding the turn lock waits for it, then take the turn lock
# and, holding it, the exclusive hold, which drains the other worlds'
# current rows while every later row and window waits for the turn lock.
# Its holder process ends with a killed world, which frees it. A window
# that runs without the hold leaves smoke_hold_end nothing to convert, so
# its row takes the shared lock again here, and that wait, too, ends before
# the window's work starts. Each outcome of that retake is logged apart;
# the window runs in every one, as one without the hold.
smoke_hold_begin() { # ROW WINDOW
  local turn="" started
  smoke_hold_row_name="$1" smoke_hold_window="$2" smoke_hold_began="$(now_ms)" smoke_hold_taken="" smoke_hold_reply="" smoke_hold_retake=false
  if [[ -n $smoke_hold_shared ]]; then
    smoke_lock_drop "$smoke_hold_shared"
    smoke_hold_shared="" smoke_hold_retake=true
  fi
  if smoke_lock_take -x turn; then turn=$smoke_lock_pid; fi
  smoke_hold_cause=$smoke_lock_cause
  if [[ -n $turn ]]; then
    if smoke_lock_take -x hold; then
      smoke_hold_pid=$smoke_lock_pid smoke_hold_reply=$smoke_lock_reply
      smoke_hold_taken="$(now_ms)"
    fi
    smoke_hold_cause=$smoke_lock_cause
    smoke_lock_drop "$turn"
  fi
  if [[ -n $smoke_hold_pid ]]; then return 0; fi
  if [[ $smoke_hold_cause != wait-bound* ]]; then row_class=operation fail "$1: smoke-hold window=$2 unavailable cause=[$smoke_hold_cause]"; fi
  if [[ $smoke_hold_retake == true ]]; then
    smoke_hold_retake=false
    started="$(now_ms)"
    if smoke_hold_share; then
      printf 'qml-smoke: smoke-hold row=%s window=%s lock=shared phase=retake wait_ms=%s mode=queue%s\n' "$1" "$2" \
        "$(( $(now_ms) - started ))" "${smoke_hold_turn_cause:+ turn=none cause=[$smoke_hold_turn_cause]}"
    elif [[ $smoke_lock_cause == wait-bound* ]]; then
      printf 'qml-smoke: smoke-hold row=%s window=%s lock=shared phase=retake wait_ms=%s mode=queue hold=none cause=[%s]\n' "$1" "$2" \
        "$(( $(now_ms) - started ))" "$smoke_lock_cause"
    else
      row_class=operation fail "$1: smoke-hold window=$2 lock=shared unavailable cause=[$smoke_lock_cause]"
    fi
  fi
}
# smoke_hold_end: end the window's exclusive hold, and print, beside the
# window's readings, whether they were taken under the hold, how long it
# was waited for and how long it was held. A window inside a row converts
# its hold to the row's shared lock (smoke_lock_share), so the row waits on
# no other world here. A conversion that fails drops the hold and fails
# the row once, with nothing left for unwind to end again.
smoke_hold_end() {
  local ended pid=$smoke_hold_pid
  ended="$(now_ms)"
  smoke_hold_pid=""
  if [[ -z $pid ]]; then
    printf '  smoke_hold row=%s window=%s hold=none cause=[%s]\n' "$smoke_hold_row_name" "$smoke_hold_window" "$smoke_hold_cause"
  else
    printf '  smoke_hold row=%s window=%s hold=held wait_ms=%s held_ms=%s\n' "$smoke_hold_row_name" "$smoke_hold_window" \
      "$((smoke_hold_taken - smoke_hold_began))" "$((ended - smoke_hold_taken))"
    if [[ $smoke_hold_retake != true ]]; then
      smoke_lock_drop "$pid"
    elif smoke_lock_share "$pid" "$smoke_hold_reply"; then
      smoke_hold_shared=$pid
      printf 'qml-smoke: smoke-hold row=%s window=%s lock=shared phase=retake wait_ms=%s mode=downgrade\n' "$smoke_hold_row_name" "$smoke_hold_window" \
        "$(( $(now_ms) - ended ))"
    else
      row_class=operation fail "$smoke_hold_row_name: smoke-hold window=$smoke_hold_window lock=shared downgrade failed cause=[$smoke_lock_cause]"
    fi
  fi
  smoke_hold_retake=false
}
# click X Y: one left click at that layout position on the nested seat.
# click_centre HOST_KEY ID: the same on the centre of a built instance.
# hover X Y: the pointer moved there with no press. right_click X Y and
# middle_click X Y: a click of that button there. drag X Y X2 Y2: a
# press at (X, Y), moved to (X2, Y2) and released. wheel X Y STEPS: the
# pointer moved to (X, Y) and a vertical wheel turned STEPS notches there,
# positive down. swipe X Y LENGTH: the pointer moved to (X, Y) and two
# fingers swiped a touchpad there, a vertical axis length of LENGTH,
# positive down, then lifted. type_keys ARGS...:
# keys typed on the nested seat through wtype, so a row can reach a
# focused input; wtype's own arguments, such as -k Escape, pass through.
# Each runs nested_input_check (below) before its tool and refuses an
# environment that names another display. Each prints nothing on success;
# a row reads its status.
# pointer_at: `X Y`, the layout position where the last click, hover,
# right_click, middle_click, drag, wheel or swipe that succeeded left the
# pointer, empty before any.
pointer_at=""
# coordinate_observation LABEL CALLBACK...: run dependent actions and checks
# in the row shell, and fail the row as an operation failure when one of
# them returns another status than 0. Inside it a command expect or
# expect_poll runs that fails returns its status, so no later dependent
# step runs. The callback must return each action's status explicitly:
# Bash disables errexit when it is called in a condition. Cleanup belongs
# after this scope.
coordinate_observation() {
  local label="$1" status=0 coordinate_scope=true
  shift
  "$@" || status=$?
  if [[ $status != 0 ]]; then
    local row_class=operation
    fail "$label: coordinate operation failed status=$status"
  fi
  return 0
}
# layout_size: the layout's origin x y and width height in logical pixels.
# An unbound virtual pointer maps its normalized point across every output
# (Hyprland v0.57.0, warpAbsolute), including the bounding box's origin:
# https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/pointer/PointerManager.cpp#L847-L931
# The protocol normalizes each point by the supplied extent:
# https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/protocols/VirtualPointer.cpp#L23-L30
# Monitor mode dimensions are untransformed; odd transforms swap their
# logical sides, as MonitorLogic.logicalSize and capture's turned layout read.
layout_size() { hypr -j monitors | py_reply 'import json,sys; ms=json.load(sys.stdin); x=min(m["x"] for m in ms); y=min(m["y"] for m in ms); print(x, y, max(m["x"] + round((m["height"] if m["transform"] % 2 else m["width"]) / m["scale"]) for m in ms)-x, max(m["y"] + round((m["width"] if m["transform"] % 2 else m["height"]) / m["scale"]) for m in ms)-y)'; }
# pointer_dispatch X Y [ACTION...]: one shared delivery owner.
# A step whose held mode no longer stands is refused (coordinate_mode_check
# in mode-hold.sh), since the caller sampled its coordinates under the hold.
pointer_dispatch() {
  local x="$1" y="$2" ox oy w h
  shift 2
  coordinate_mode_check || return 1
  nested_input_check "$sandbox/click" || return 1
  read -r ox oy w h < <(layout_size) || return 1
  x=$((x - ox)) y=$((y - oy))
  if [[ ${1:-} == drag ]]; then
    local -a action=(drag)
    shift
    while (( $# >= 2 )); do
      action+=("$(($1 - ox))" "$(($2 - oy))")
      shift 2
    done
    set -- "${action[@]}" "$@"
  fi
  "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$w" "$h" "$@" >/dev/null || return 1
}
click() { pointer_dispatch "$1" "$2" || return $?; pointer_at="$1 $2"; }
hover() { pointer_dispatch "$1" "$2" move || return $?; pointer_at="$1 $2"; }
right_click() { pointer_dispatch "$1" "$2" right || return $?; pointer_at="$1 $2"; }
middle_click() { pointer_dispatch "$1" "$2" middle || return $?; pointer_at="$1 $2"; }
drag() { pointer_dispatch "$1" "$2" drag "$3" "$4" || return $?; pointer_at="$3 $4"; }
wheel() { pointer_dispatch "$1" "$2" wheel "$3" || return $?; pointer_at="$1 $2"; }
swipe() { pointer_dispatch "$1" "$2" swipe "$3" || return $?; pointer_at="$1 $2"; }
# nested_input_check TOOL: the one display check of every input tool a row
# or a scene runs under shell_env: wtype (type_keys), $sandbox/click
# (pointer_dispatch and the held drags), $sandbox/keyboard and its copies,
# and clipboard readers. Each caller runs it before its tool and runs no
# tool when it returns 1. spawn_display and generated clients use the same
# check over their complete final environment. Each acts on that display,
# and the harness's own process carries the user's live one, so the check
# passes only when the prefix starts from an empty environment (env -i, so
# no inherited WAYLAND_SOCKET or XDG_RUNTIME_DIR decides it) and its last
# WAYLAND_DISPLAY and XDG_RUNTIME_DIR words, which env applies, name the
# socket the harness started, with no command embedded in the prefix. A
# supplied Hyprland signature must identify the nested instance too.
# A name alone is not enough: the host's
# socket can carry the same name in another runtime directory. A refusal
# fails the row under the operation class with the line
# `nested-input: refused tool=TOOL socket=... nested=...`. A caller runs
# the check outside its tool's redirections, which would hide that line.
nested_input_check() { # TOOL [ENV_WORDS...], otherwise shell_env
  local word display="" runtime="" socket=none prefix_ok=true instance="${signature:-}"
  local -a checked_env=("${shell_env[@]}")
  (( $# < 2 )) || checked_env=("${@:2}")
  if [[ ${checked_env[0]:-} == env && ${checked_env[1]:-} == -i ]]; then
    for word in "${checked_env[@]:2}"; do
      case $word in
        WAYLAND_DISPLAY=*) display="${word#*=}" ;;
        XDG_RUNTIME_DIR=*) runtime="${word#*=}" ;;
        HYPRLAND_INSTANCE_SIGNATURE=*) instance="${word#*=}" ;;
        # This Wayland-only harness owns no X server. A descriptor can
        # bypass the owned socket pathname, so neither form is provable.
        DISPLAY=*) prefix_ok=false ;;
        WAYLAND_SOCKET=*) prefix_ok=false ;;
        *=*) [[ $word =~ ^[a-zA-Z_][a-zA-Z_0-9]*= ]] || prefix_ok=false ;;
        *) prefix_ok=false ;;
      esac
    done
    if [[ $display == /* ]]; then socket="$display"; elif [[ -n $display ]]; then socket="$runtime/$display"; fi
  else
    prefix_ok=false
  fi
  if [[ -z ${nested_socket:-} || -z ${rt_dir:-} || $socket != "$rt_dir/$nested_socket" || $prefix_ok != true || $instance != "${signature:-}" ]]; then
    local row_class=operation
    if [[ ${nested_input_advisory:-false} != true ]]; then
      fail "nested-input: refused tool=$1 socket=$socket nested=${rt_dir:-}/${nested_socket:-} prefix=$prefix_ok instance=$instance"
    fi
    return 1
  fi
}
type_keys() {
  nested_input_check wtype || return 1
  "${shell_env[@]}" wtype "$@"
}
# Physical hold keys through one persistent virtual keyboard, so a row can
# change configuration while a key stays down. hold_native PREFIX: the
# compositor's global shortcuts whose line holds PREFIX.
# hold_start_keyboard LABEL EXECUTABLE LAYOUT OPTIONS starts
# EXECUTABLE, $sandbox/keyboard or a copy, reading commands from a FIFO,
# and waits for its ready line; hold_send COMMAND... writes commands to it,
# and hold_stop_keyboard sends quit and expects every key released. The
# caller sets hold_markers to the observer's marker count and
# hold_delayed_keyboard to "" or a stopped keyboard's pid. hold_barrier
# taps the observer's marker key and polls until the shell has processed
# it, so every key sent before it was processed too; hold_marker_count
# resumes a stopped keyboard first.
hold_native() { hypr globalshortcuts | count_lines "$1"; }
hold_start_keyboard() { # LABEL EXECUTABLE LAYOUT OPTIONS
  nested_input_check "$2" || return 1
  hold_keyboard_log="$sandbox/hold-keyboard-$1.log"
  hold_fifo="$sandbox/hold-keyboard-$1.fifo"
  mkfifo "$hold_fifo"
  exec {hold_fd}<>"$hold_fifo"
  spawn "$hold_keyboard_log" "${shell_env[@]}" "$2" "$hold_fifo" "$3" "$4"
  hold_keyboard_pid="$spawn_pid"
  expect_poll "the $1 keyboard connects only to the nested seat" 1 log_lines '^ready$' "$hold_keyboard_log"
  grep -qxF ready "$hold_keyboard_log" || return 1
}
hold_send() { printf '%s\n' "$@" >&"$hold_fd"; }
hold_marker_count() {
  # A delayed healthy control resumes only when the marker reader runs.
  if [[ -n $hold_delayed_keyboard ]]; then kill -CONT -- "$hold_delayed_keyboard" || return; fi
  ipc smoke holdMarkerCount
}
hold_barrier() {
  hold_markers=$((hold_markers + 1))
  hold_send "down 67" "up 67"
  expect_poll "the shell processes the marker after the checked keys" "$hold_markers" hold_marker_count
}
hold_stop_keyboard() {
  hold_send quit
  exec {hold_fd}>&-
  local status=0
  wait "$hold_keyboard_pid" || status=$?
  expect "the physical keyboard exits with all keys released" 0 printf '%s\n' "$status"
}
# Generated fixtures and real terminals inherit their producer's environment.
# Copy its exported assignments into env -i, then check that exact environment.
# Serialize the one owner check because these children cannot call a harness function.
write_display_client() {
  {
    printf '#!/usr/bin/env bash\n'
    printf 'rt_dir=%q nested_socket=%q signature=%q\n' "$rt_dir" "$nested_socket" "$signature"
    declare -f nested_input_check
    cat <<'EOF'
fail() { printf '%s\n' "$*" >&2; }
shell_env=(env -i)
while IFS= read -r word; do shell_env+=("$word=${!word}"); done < <(compgen -e)
# Theme reload hooks must retain the harness's test isolation.
shell_env+=(VGS_TEST_RUN=1)
nested_input_check "$1" || exit 1
exec "${shell_env[@]}" "$@"
EOF
  } >"$sandbox/display-client" || return 1
  chmod 755 "$sandbox/display-client"
}
write_display_client
# compositor_logs_on: the nested compositor logs from here to the end of
# the run. The configuration turns its logs on once the flag file exists,
# and a reload reads it again; `hyprctl eval` would set the option without
# the reload that applies it, and a reload drops what eval set. Returns 1
# unless `getoption debug:disable_logs` reads false, polled every 0.1 s for
# 5 s after the reload answers, so the change lands before the next row's
# start reading, and the reload added lines to the rolling log, which holds
# only the lines logged before the configuration first loaded until then.
compositor_logs_on() {
  local before after logs_off=""
  before="$(hypr rollinglog)" || return 1
  : >"$rt_dir/compositor-logs" || return 1
  [[ $(hypr reload config-only) == ok ]] || return 1
  for _ in $(seq 1 50); do
    logs_off="$(hypr -j getoption debug:disable_logs | py_reply 'import json,sys; print(json.load(sys.stdin)["bool"])')" && [[ $logs_off == False ]] && break
    sleep 0.1
  done
  [[ $logs_off == False ]] || return 1
  after="$(hypr rollinglog)" || return 1
  [[ $after != "$before" ]]
}
# rest_pointer: the pointer moved to the monitor's bottom-left corner, off
# every surface a row maps, so a surface a later row opens finds the
# pointer over none of its controls. A resting pointer the launcher's list
# opens under takes no row: the launcher row reads that with the pointer
# at the screen's centre.
rest_pointer() { hover 10 "$((mon_h - 10))"; }
click_centre() {
  local rect
  rect="$(ipc smoke instanceGeometry "$1" "$2")" || return
  read -r cx cy < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
  click "$cx" "$cy"
}
# control_box LOOKUP: a control's box in layout coordinates as
# [x, y, w, h], or absent; control_hovered LOOKUP: true, false or absent
# for whether it reports the pointer over it. LOOKUP is HOST_KEY ID TYPE
# TEXT for the first visible, enabled control TYPE reading TEXT under a
# built instance, window:TITLE HOST_KEY ID TYPE TEXT for text-bearing window
# controls, or NAMESPACE ID TYPE PROPERTY VALUE, NAMESPACE a layer's
# vgs:<name>, for the first visible, enabled item TYPE whose PROPERTY reads
# VALUE in plugin ID's copies of that layer, or
# popup:HOST_KEY ID SCOPE_TYPE SCOPE_TEXT TYPE TEXT for the first visible,
# enabled control TYPE reading TEXT in an open menu or popover of a built
# instance, inside the item SCOPE_TYPE drawing SCOPE_TEXT unless SCOPE_TYPE
# is empty (the probe's popupItem), or
# scoped:TITLE HOST_KEY ID SCOPE_TYPE SCOPE_TEXT TYPE TEXT for the first
# visible, enabled control TYPE reading TEXT inside the first shown
# SCOPE_TYPE that draws SCOPE_TEXT in window TITLE, such as one row's
# button among rows that each draw one with the same text (the probe's
# scopedItem). The probe answers layer and window
# item boxes in their windows, so the surface position from the compositor
# is added.
control_box() {
  local rect surface
  if [[ $1 == popup:* ]]; then ipc smoke popupItemGeometry "${1#popup:}" "$2" "$3" "$4" "$5" "$6"; return; fi
  if [[ $1 == vgs:* ]]; then rect="$(ipc smoke layerItemGeometry "$2" "$3" "$4" "$5")" || return 1
  elif [[ $1 == window:* ]]; then rect="$(ipc smoke windowGeometry "$2" "$3" "$4" "$5")" || return 1
  elif [[ $1 == scoped:* ]]; then rect="$(ipc smoke scopedWindowGeometry "$2" "$3" "$4" "$5" "$6" "$7")" || return 1
  else ipc smoke itemGeometry "$1" "$2" "$3" "$4"; return; fi
  if [[ $rect == absent ]]; then echo absent; return; fi
  surface="$(surface_box "${1/#scoped:/window:}")" || return 1
  python3 -c 'import json,sys; l=json.loads(sys.argv[1]); r=json.loads(sys.argv[2]); print(json.dumps([l[0] + r[0], l[1] + r[1], r[2], r[3]]))' "$surface" "$rect"
}
control_hovered() {
  if [[ $1 == popup:* ]]; then ipc smoke popupItemHovered "${1#popup:}" "$2" "$3" "$4" "$5" "$6"
  elif [[ $1 == vgs:* ]]; then ipc smoke layerItemHovered "$2" "$3" "$4" "$5"
  elif [[ $1 == window:* ]]; then ipc smoke itemHovered "$2" "$3" "$4" "$5"
  elif [[ $1 == scoped:* ]]; then ipc smoke scopedItemHovered "$2" "$3" "$4" "$5" "$6" "$7"
  else ipc smoke itemHovered "$1" "$2" "$3" "$4"
  fi
}
# point_item LOOKUP [DX DY]: the pointer left resting on a control_box
# LOOKUP, at its centre or at (DX, DY) from its top-left corner, `-` for
# the centre on that axis, once the control reports the pointer over that
# point; prints that point as `X Y`. The compositor routes the pointer by
# where it has placed the surface, which can trail the layout the probe
# reads after the surface resizes, and a list that grows after it opens or
# a card that slides in moves the control, so a box read once goes stale.
# Every 100 ms, for up to smoke_poll_bound_ms, the helper reads the
# control's box again, moves the pointer to its point, one pixel apart
# each time so each move is a motion, and reads whether the control
# reports the pointer. It stops after two such readings in a row at one
# box, so a reading taken before the move reached the shell never decides
# it, and reads the box once more before it returns: a box that moved
# starts the count again. Returns 1 when the control is absent at the
# first reading or never reports the pointer; a control absent at a later
# reading is being laid out again, and the count starts again.
# notifications.sh rests the pointer through it on the cards whose hover
# pauses a clock or shows actions: the held toast, the actionable toast,
# the hover geometry card and the restored toast.
point_item() { # LOOKUP [DX DY]
  local n=4 lookup rect seen="" x="" y="" px hovered held=0 i
  [[ $1 == vgs:* || $1 == window:* ]] && n=5
  [[ $1 == popup:* ]] && n=6
  [[ $1 == scoped:* ]] && n=7
  if (( $# != n && $# != n + 2 )); then echo "point_item: refused: arguments=$# lookup=$n" >&2; return 1; fi
  lookup=("${@:1:n}")
  shift "$n"
  smoke_poll_tries 100 1
  for i in $(seq 1 "$smoke_poll_n"); do
    rect="$(control_box "${lookup[@]}")" || return 1
    if [[ $rect == absent ]]; then
      if [[ $i -eq 1 ]]; then
        printf 'point_item: reading=first box=absent lookup=%s\n' "${lookup[*]}" >&2
        return 1
      fi
      held=0; seen=""; sleep 0.1; continue
    fi
    if [[ $rect != "$seen" ]]; then
      held=0; seen="$rect"
      read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); dx,dy=sys.argv[2:]; print(int(x + (w / 2 if dx == "-" else float(dx))), int(y + (h / 2 if dy == "-" else float(dy))))' "$rect" "${1:--}" "${2:--}") || return 1
    fi
    px=$((x + i % 2))
    hover "$px" "$y" || return 1
    hovered="$(control_hovered "${lookup[@]}")" || return 1
    if [[ $hovered == true ]]; then held=$((held + 1)); else held=0; fi
    if [[ $held -ge 2 && $(control_box "${lookup[@]}") == "$seen" ]]; then printf '%s %s\n' "$px" "$y"; return; fi
    sleep 0.1
  done
  return 1
}
# click_item LOOKUP [DX DY]: point_item, then one click at the point it
# settled on; returns 1, with no click, when point_item does. The rows that
# click through it: themes.sh (its click_row
# and click_button, and the helper's controls) and notifications.sh (the
# Reply pill, a card's default action, Mark read and Clear history).
click_item() { # LOOKUP [DX DY]
  local at x y
  at="$(point_item "$@")" || return $?
  read -r x y <<<"$at" || return 1
  click "$x" "$y"
}
# click_link TITLE ID TEXT WORDS: click_item on the link WORDS of the first
# shown LinkText that draws TEXT in instance ID of the window titled TITLE,
# at the centre of the words' first laid-out span (LinkText.underlined,
# local to the text, a line `linePitch` tall). The text lays its spans out
# once its twin holds it, so the spans are read every 100 ms for up to
# smoke_poll_bound_ms. Returns 1, with no click, when the text draws no
# such link. Settings rows click a ValueSourceRow's way back through it:
# appearance.sh and mouse.sh.
click_link() { # TITLE ID TEXT WORDS
  local offset="" dx dy
  smoke_poll_tries 100 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    offset="$(ipc smoke itemValues window "$2" LinkText visible,text,links,underlined,linePitch | py_reply '
import json, sys
text, words = sys.argv[1:]
for item in json.load(sys.stdin):
    if not item["visible"] or item["text"] != text:
        continue
    index = next((n for n, link in enumerate(item["links"]) if link["words"] == words), None)
    span = next((s for s in item["underlined"] if s["index"] == index), None)
    if span is None:
        break
    pitch = item["linePitch"]
    print((span["left"] + span["right"]) / 2, span["line"] * pitch + pitch / 2)
    sys.exit(0)
print("absent")' "$3" "$4")" || return 1
    [[ $offset != absent ]] && break
    sleep 0.1
  done
  [[ -n $offset && $offset != absent ]] || { printf 'click_link: no link words=%s text=%s\n' "$4" "$3" >&2; return 1; }
  read -r dx dy <<<"$offset" || return 1
  click_item "window:$1" window "$2" LinkText "$3" "$dx" "$dy"
}

# expect_cursor_at LABEL SHAPE X Y: the pointer moved to the layout
# position (X, Y), the nested compositor's cursor is SHAPE: `pointer` for
# the hand, `default` for the arrow, `text` for the I-beam. The reading is the last
# shape Hyprland took from the client under the pointer through
# wp_cursor_shape, which it logs as `cursorImage request: shape <n> ->
# <name>` (CInputManager in src/managers/input/InputManager.cpp, v0.56.2),
# read through `hyprctl rollinglog`. Qt sends a shape only when it changes,
# so a last line that already names SHAPE before the move proves nothing:
# the helper fails then, and a row expects another shape between two
# readings of one. The pointer moves every 100 ms, one pixel apart so each
# move is a motion, for up to smoke_poll_bound_ms. expect_cursor LABEL
# SHAPE SURFACE RECT_JSON does the same at the centre of RECT_JSON, a box in the
# coordinates of SURFACE's window, a surface_box name.
cursor_shape() { hypr rollinglog | sed -n 's/.*cursorImage request: shape [0-9]* -> //p' | tail -n 1; }
expect_cursor() { # LABEL SHAPE SURFACE RECT_JSON
  local x y
  [[ $4 == \[* ]] || { fail "$1: no box: $4"; return; }
  read -r x y < <(at_centre "$3" "$4") || { fail "$1: no surface $3"; return; }
  expect_cursor_at "$1" "$2" "$x" "$y"
}
expect_cursor_at() { # LABEL SHAPE X Y
  local label="$1" want="$2" x="$3" y="$4" got="" seen="" i
  local smoke_check_owner="$BASHPID" smoke_check_kind=cursor-poll smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  got="$(cursor_shape)" || { fail "$label: the compositor's log is unreadable"; return; }
  if [[ $got == "$want" ]]; then fail "$label: the compositor already shows $want before the move; expect another shape first"; return; fi
  smoke_poll_tries 100
  for i in $(seq 1 "$smoke_poll_n"); do
    smoke_check_read_started="${EPOCHREALTIME/./}"
    hover "$((x + i % 2))" "$y" || { fail "$label: moving the pointer failed"; return; }
    got="$(cursor_shape)" || { fail "$label: the compositor's log is unreadable"; return; }
    if [[ $got == "$want" ]]; then ok "$label"; return; fi
    # The rolling log drops old lines as the moves add new ones, so the
    # last shape read is the one the failure names.
    [[ -z $got ]] || seen="$got"
    sleep 0.1
  done
  fail "$label: got ${seen:-no shape} want $want"
}

# shell/Core/IpcPages.qml uses the same bound before it pages a reply.
ipc_reply_chars=32768
ipc_oversize_log="$sandbox/ipc-oversize.log"
ipc_last_reply=""
ipc_timeout_log="$sandbox/ipc-timeout.log"
# scripts/qml-smoke.sh --rows bar,displays-modes,themes, run
# tmp/ipc-measure/run.log starting 2026-10-17T23:55:16Z on cachy (Ryzen 9
# 9950X), measured 5449 calls at load 9.12 to 22.95: maximum 2410.18 ms.
# Four times that maximum, rounded up, leaves a margin for higher load.
ipc_call_bound_s=10

# ipc_call_last VGSHELL TARGET FUNCTION [ARG...]: run one IPC call and keep
# the last stdout line in ipc_last_reply. A caller's local ipc_advisory=true
# keeps a timed-out observation from latching a required IPC failure.
ipc_call_last() {
  local vgshell="$1" out status
  shift
  ipc_last_reply=""
  if [[ -s $ipc_timeout_log ]]; then
    printf 'ipc-timeout-latched: target=%s function=%s\n' "$1" "$2" >&2
    return 124
  fi
  # Quickshell 2b4501a (the engine recipe's pin), src/launch/parsecommand.cpp,
  # allows sibling IPC subcommands; CLI11 recognizes the literal argument "show"
  # as metadata inspection. End option/subcommand parsing before call data.
  out="$("${shell_env[@]}" timeout --signal=KILL "$ipc_call_bound_s" "$vgshell" ipc call -- "$@" 2>>"$sandbox/ipc.log")" || status=$?
  status="${status:-0}"
  if [[ $status -eq 124 || $status -eq 137 ]]; then
    printf -v out 'ipc-timeout: target=%s function=%s bound_s=%s' "$1" "$2" "$ipc_call_bound_s"
    if [[ ${ipc_advisory:-false} != true ]]; then printf '%s\n' "$out" >>"$ipc_timeout_log"; fi
    printf '%s\n' "$out" >&2
    # Capture's opt-in Probe observes lifetime drain and passive stages.
    # Retain them before row restoration, without another call to the server.
    # This does not prove typed IPC entry or deferred native destruction.
    if [[ $1 == shell && $2 == setPluginEnabled && ${3:-} == vgs.capture && ${4:-} == false ]]; then
      timeout --signal=KILL 5 python3 - "$sandbox" "$rt_dir" "$ipc_timeout_log" "$instance_log" "$shell_log" "$ipc_call_bound_s" <<'CAPTURE_STAGE_SNAPSHOT' || printf 'capture-stage: unavailable cause=snapshot-command-failed-or-bound-5s\n' >&2
import json, os, stat, sys, tempfile, time
from pathlib import Path
sandbox, runtime, latch, instance, launcher = map(Path, sys.argv[1:6])
row = latch.name.removesuffix('.ipc-timeout.log')
assert row and all(c in 'abcdefghijklmnopqrstuvwxyz0123456789-.' for c in row)
target = Path(tempfile.mkdtemp(prefix=row + '.ipc-stage.', dir=sandbox / 'rows'))
record = dict(at=time.time(), target='shell', function='setPluginEnabled', plugin='vgs.capture', enabled=False,
              bound_s=float(sys.argv[6]), capture_bound_s=5, sources=[],
              limits='lifetime-drain/passive-stage logs; typed-IPC-entry and deferred native destruction unavailable')
for name, path in [('instance', instance), ('launcher', launcher)]:
    entry = dict(kind=name, path=str(path), status='unavailable')
    try:
        assert path.is_relative_to(runtime) or path.is_relative_to(sandbox), 'log outside owned nested runtime/sandbox'
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOFOLLOW)
        with os.fdopen(fd, 'rb') as stream:
            info = os.fstat(stream.fileno())
            assert stat.S_ISREG(info.st_mode), 'log is not regular'
            retained = min(info.st_size, 1024 * 1024)
            stream.seek(info.st_size - retained)
            data = stream.read(retained)
        stages = b'\n'.join(line for line in data.splitlines() if b'VGS_SMOKE_CAPTURE_STAGE ' in line)
        (target / (name + '.stages.log')).write_bytes(stages + (b'\n' if stages else b''))
        entry.update(status='present' if stages else 'unavailable',
                     cause=None if stages else 'no-stage-marker-in-bounded-log-tail', source_bytes=info.st_size,
                     read_bytes=len(data), clipped=info.st_size > retained, stage_lines=len(stages.splitlines()))
    except (OSError, AssertionError) as error:
        entry['cause'] = str(error)
    record['sources'].append(entry)
(target / 'capture.json').write_text(json.dumps(record) + '\n')
print('capture-stage: retained=' + str(target), file=sys.stderr, flush=True)
CAPTURE_STAGE_SNAPSHOT
    fi
    return 124
  fi
  vgs_ipc_last_line_into "$out"
  ipc_last_reply="$vgs_ipc_last_line"
  return "$status"
}

# bin/lib/ipc-reply.sh, the judge bin/vgshell uses, classifies Quickshell
# 0.3.1 client failures. A judge that cannot classify fails the row and
# reads as a failed call.
ipc_failed() { # TARGET FUNCTION LINE
  local target="$1" fn="$2" line="$3" status=0
  vgs_ipc_reply_failure "$line" >/dev/null || status=$?
  case "$status" in
    0) ;;
    1) return 1 ;;
    *) fail "ipc: $target $fn: bin/lib/ipc-reply.sh exited $status" ;;
  esac
  vgs_ipc_strip_into "$line"
  printf 'ipc: %s %s: %s\n' "$target" "$fn" "$vgs_ipc_stripped" >>"$sandbox/ipc.log"
  return 0
}

# ipc_page ID INDEX: one page through `shell page`, for vgs_ipc_pages,
# which runs it in ipc_via's shell, so vgshell is ipc_via's.
ipc_page() { # ID INDEX
  local status=0
  ipc_call_last "$vgshell" shell page "$1" "$2" || status=$?
  ipc_failed shell page "$ipc_last_reply" && return 1
  if ((status)); then
    printf 'ipc: shell page: status=%s reply=%s\n' "$status" "$ipc_last_reply" >>"$sandbox/ipc.log"
    return 1
  fi
  vgs_ipc_page="$ipc_last_reply"
}

# ipc_via VGSHELL TARGET FUNCTION [ARG...]: run the smoke IPC transport,
# classify client failure lines, reassemble a paged reply with
# bin/lib/ipc-reply.sh's detector and page loop, and record oversize
# replies.
ipc_via() {
  local vgshell="$1" target="$2" fn="$3" status=0 reply
  shift 3
  ipc_call_last "$vgshell" "$target" "$fn" "$@" || status=$?
  if ipc_failed "$target" "$fn" "$ipc_last_reply"; then
    printf 'ipc-failed\n'
    return 1
  fi
  if ((status)); then
    [[ -n $ipc_last_reply ]] && printf '%s\n' "$ipc_last_reply"
    return "$status"
  fi
  reply="$ipc_last_reply"
  if vgs_ipc_paged_id "$target" "$reply"; then
    if ! vgs_ipc_pages ipc_page "$vgs_ipc_paged"; then
      printf 'ipc: %s %s: page %s reply=%s\n' "$target" "$fn" "$vgs_ipc_page_failure" "$vgs_ipc_page" >>"$sandbox/ipc.log"
      printf 'ipc-failed\n'
      return 1
    fi
    printf '%s\n' "$vgs_ipc_document"
    return
  fi
  if ((${#reply} > ipc_reply_chars)); then
    printf '%s %s chars=%d bound=%d\n' "$target" "$fn" "${#reply}" "$ipc_reply_chars" >>"$ipc_oversize_log"
  fi
  printf '%s\n' "$reply"
}

# qs can print log lines before a reply; ipc_via returns one whole reply,
# reassembles pages and answers ipc-failed for client failure lines.
ipc() { ipc_via "$repo/bin/vgshell" "$@"; }
# The probe's literal absent is an observation. A failed or empty read
# still prints the caller's negative answer, with a failed status.
ipc_visibility() { # PRESENT ABSENT TARGET FUNCTION [ARG...]
  local present="$1" absent="$2" reply status=0
  shift 2
  if reply="$(ipc "$@")"; then
    case "$reply" in
      absent) printf '%s\n' "$absent"; return ;;
      ''|ipc-failed|refused:*)
        printf 'ipc-visibility: target=%s function=%s reply=%s\n' "$1" "$2" "${reply:-empty}" >&2
        status=1 ;;
      *) printf '%s\n' "$present"; return ;;
    esac
  else
    status=$?
  fi
  printf '%s\n' "$absent"
  return "$status"
}

# ipc_at PID TARGET FUNCTION [ARG...]: ipc_via addressed to the qs
# instance PID in place of the runner's shell, for a row that starts a
# second instance: a stand-in vgshell that execs `qs ipc --pid PID`.
ipc_at() { # PID TARGET FUNCTION [ARG...]
  local via="$sandbox/ipc-at-$1"
  if [[ ! -x $via ]]; then
    printf '#!/bin/sh\n[ "$1" = ipc ] || exit 2\nshift\nexec qs ipc --pid %s "$@"\n' "$1" >"$via" && chmod 755 -- "$via" || return
  fi
  shift
  ipc_via "$via" "$@"
}

# Calls run in command substitutions and polling readers, where a failure
# tally would be lost. The row owns this file and counts every timeout as
# an operation failure, even when a reader caught the call's status.
ipc_timeout_check() { # ROW
  local line
  [[ -s $ipc_timeout_log ]] || return 0
  while IFS= read -r line || [[ -n $line ]]; do
    row_class=operation fail "$1: $line"
  done <"$ipc_timeout_log"
  return 1
}

ipc_oversize_check() { # ROW
  [[ -s $ipc_oversize_log ]] || return 0
  fail "$1: unpaged IPC replies exceeded $ipc_reply_chars chars"
  sed 's/^/        /' -- "$ipc_oversize_log"
  : >"$ipc_oversize_log"
}
py_dumps() { # DUMP...; Python program on stdin
  local program
  program="$(cat)" || return
  # Bash's builtin printf sends each complete dump through stdin. Only
  # the program crosses exec, so growing geometry never fills an argv word.
  printf '%s\0' "$@" | python3 -c 'import sys
program = sys.argv[1]
sys.argv = ["-"] + sys.stdin.read().split("\0")[:-1]
exec(compile(program, "<smoke-dumps>", "exec"))' "$program"
}
# py_reply PROGRAM [ARG...]: python3 -c PROGRAM ARG... over the reply on
# stdin, or the reply itself when it is a state word such as `absent`,
# which the smoke probe answers in place of JSON while the instance,
# surface or item it reads is not built, `ipc-failed` when the transport
# saw a failed client reply, and `recorded` before the terminal stand-in
# writes its record, or a count word such as `areas=0` that an upstream
# reader answers. A poll over such a reply reads through this, so it
# retries on the word rather than raising on it. A word is lower-case
# letters joined by hyphens, with an optional `=N`; true, false and null
# are JSON and parsed. An empty reply is a failed read that answers the
# word `empty`. On a Python failure, py_reply prints an escaped prefix of
# the raw reply. Every row reader that parses JSON from its stdin runs
# through this: scripts/check-smoke-readers.py refuses one that python3
# runs itself, in the forms its header names.
py_reply() { # PROGRAM [ARG...]
  local reply status
  reply="$(cat)" || return
  if [[ -z $reply ]]; then
    echo empty
    return 1
  fi
  if [[ $reply =~ ^[a-z]+(-[a-z]+)*(=[0-9]+)?$ && $reply != true && $reply != false && $reply != null ]]; then
    printf '%s\n' "$reply"
    return 0
  fi
  if python3 -c "$1" "${@:2}" <<<"$reply"; then
    return 0
  else
    status=$?
  fi
  python3 -c 'import sys; print("py_reply: the reply was: " + repr(sys.stdin.read()[:200]))' <<<"$reply" >&2
  return "$status"
}
# jarvis_ready, jarvis_wait_ready and jarvis_devices: the Jarvis child's
# readiness and its published audio devices through the probe, which
# rows/jarvis.sh, rows/start-order.sh, rows/read-only-prefix.sh and the
# other Jarvis rows read.
jarvis_ready() { # EXPECTED_RETRIES, zero for every fresh startup
  ipc smoke jarvisProcess | py_reply '
import json,sys
d=json.load(sys.stdin)
expected=int(sys.argv[1])
if d["retries"] > expected:
    print("unexpected-retries=" + str(d["retries"]))
elif d["retries"] == expected and d["lifetime"]["kind"] == "ready":
    print("ready")
else:
    print("pending")
' "${1:-0}"
}

jarvis_wait_ready() { # EXPECTED_RETRIES
  local answer expected="${1:-0}"
  for ((attempt = 0; attempt < 200; attempt++)); do
    answer="$(jarvis_ready "$expected")" || return 1
    if [[ $answer == ready ]]; then
      echo ready
      return
    fi
    if [[ $answer == unexpected-retries=* ]]; then
      printf '%s\n' "$answer"
      return
    fi
    sleep 0.01
  done
  printf 'not-ready %s\n' "$answer"
}
jarvis_devices() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
status=json.load(sys.stdin)["status"]
expected={"microphones":[{"label":"System default","value":"@DEFAULT_AUDIO_SOURCE@"},{"label":"Fixture microphone","value":"fixture.mic"}],
          "speakers":[{"label":"System default","value":"@DEFAULT_AUDIO_SINK@"},{"label":"Fixture speaker","value":"fixture.speaker"}]}
print("devices" if all(status.get(k)==v for k,v in expected.items()) else "pending")
'
}

# Property readback is separate from the engine's compiled shader status.
orb_examples_ok() { ipc smoke galleryOrbs window vgs.gallery '' | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(len(rows)==9 and {r["tone"] for r in rows[:6]}=={"accent","info","success","warning","danger","muted"} and all(r["width"]>0 and r["height"]>0 for r in rows) and all(r["active"] for r in rows[:6]) and not rows[6]["active"] and rows[7]["level"]==1 and rows[7]["secondaryLevel"]==1 and 0<rows[8]["level"]<1)'; }
orb_pixels() {
  local rows window sample geometry colour socket count
  rows="$(ipc smoke galleryOrbs window vgs.gallery "$1")" || return 1
  window="$(surface_box "window:VGS Components")" || return 1
  if [[ $window != \[* ]]; then printf '%s\n' "$window"; return; fi
  sample="$(py_reply 'import json,sys
rows=json.load(sys.stdin); window=json.loads(sys.argv[1]); index=int(sys.argv[2])
if not isinstance(rows,list) or index>=len(rows): print("absent"); sys.exit()
orb=rows[index]
if not orb["visible"] or not orb["windowVisible"] or not orb["url"].endswith("/voiceorb.frag.qsb"):
    print("not-drawn"); sys.exit()
x,y,w,h=orb["box"]
print("%d,%d %dx%d|%s" % (round(window[0]+x),round(window[1]+y),round(w),round(h),orb["ink"][1:7]))' "$window" "$2" <<<"$rows")" || return 1
  if [[ $sample != *'|'* ]]; then printf '%s\n' "$sample"; return; fi
  IFS='|' read -r geometry colour <<<"$sample"
  socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
  count="$(shot_grim "$socket" "$rt_dir" -g "$geometry" -t ppm - | python3 -c 'import sys
data=sys.stdin.buffer.read().split(b"\n",3)
if len(data)!=4 or data[0]!=b"P6" or data[2]!=b"255": print("unreadable"); sys.exit(1)
w,h=map(int,data[1].split()); pixels=data[3]
if len(pixels)!=w*h*3: print("unreadable"); sys.exit(1)
colour=bytes.fromhex(sys.argv[1])
print(sum(pixels[i:i+3]==colour for i in range(0,len(pixels),3)))' "$colour")" || return 1
  printf '%s\n' "$count"
}
orb_drawn() {
  local count
  count="$(orb_pixels "$1" "$2")" || return 1
  if [[ ! $count =~ ^[0-9]+$ ]]; then printf '%s\n' "$count"; return; fi
  [[ $count -gt 0 ]] && echo True || echo False
}
gallery_orb_offset() { ipc smoke galleryOrbs window vgs.gallery '' | py_reply 'import json,sys
orbs=json.load(sys.stdin)
index=int(sys.argv[1])
print("absent" if index>=len(orbs) or orbs[index]["scrollOffset"] is None else orbs[index]["scrollOffset"])' "$1"; }
gallery_orb_in_view() { ipc smoke galleryOrbs window vgs.gallery '' | py_reply 'import json,sys
orbs=json.load(sys.stdin); index=int(sys.argv[1])
if index>=len(orbs): print("absent"); sys.exit()
orb=orbs[index]; clip=orb["viewport"]["clip"]
if clip is None: print("no-clip"); sys.exit()
x,y=orb["viewportPosition"]; cx,cy,w,h=clip
print(x>=cx and y>=cy and x+orb["width"]<=cx+w and y+orb["height"]<=cy+h)' "$1"; }
gallery_draw_orbs() {
  local label="$1" count index position offset failed_before
  count="$(ipc smoke galleryOrbs window vgs.gallery '' | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')" || return 1
  if [[ $count != 9 ]]; then fail "$label: orb inventory=$count want=9"; return 1; fi
  # Qt's shared shader-info cache leaves some managers Uncompiled even
  # after drawing. Read real pixels in each example's own box instead.
  for ((index=0; index<count; index++)); do
    if [[ $index -eq 0 ]]; then
      ipc smoke scrollTo window vgs.gallery 0 >/dev/null || return 1
      offset="$(gallery_orb_offset "$index")" || return 1
      ipc smoke scrollTo window vgs.gallery "$offset" >/dev/null || return 1
      expect "$label: title offset clips the orb (control)" False gallery_orb_in_view "$index"
    fi
    if ! position="$(ipc smoke revealVoiceOrb window vgs.gallery "$index")" || [[ ! $position =~ ^-?[0-9]+([.][0-9]+)?$ ]]; then
      fail "$label: orb=$index did not scroll into view"; return 1
    fi
    printf '  orb-scroll index=%s actual=%s\n' "$index" "$position"
    expect "$label: orb=$index fits inside the content clip" True gallery_orb_in_view "$index"
    failed_before="$failures"
    render expect_poll "$label: orb=$index draws its tone" True orb_drawn '' "$index"
    if [[ $failures -gt $failed_before ]]; then
      ipc smoke galleryOrbs window vgs.gallery '' || return 1
    fi
  done
}

# qs_list ARG...: `qs list ARG... -j` in the sandbox, its JSON reply, or
# the word `none` when qs answers in plain text that no instance runs:
# `No running instances for "<dir>/shell.qml"` with a hint line under -p,
# `No running instances.` under --all, both with status 0. Returns qs's
# status when qs fails. A reader pipes this into py_reply, which passes
# the word through. Every row reads `qs list` through this:
# scripts/check-smoke-readers.py refuses a row that runs `qs list` itself.
qs_list() { # ARG...
  local reply
  reply="$("${shell_env[@]}" qs list "$@" -j 2>/dev/null)" || return
  if [[ $reply == "No running instances"* ]]; then
    echo none
    return 0
  fi
  printf '%s\n' "$reply"
}

# The theme runner's jobs as [verb, name, waiters] rows, from the lending
# record of the shell IPC_FN reaches (default ipc).
theme_jobs() { # [IPC_FN]
  "${1:-ipc}" shell lent | python3 -c 'import json,sys; print(json.dumps([[j["verb"], j["name"], j["waiters"]] for j in json.load(sys.stdin)["theme"]["jobs"]]))'
}
# Whether the shell holds the theme lock, read once: `idle` when its first
# plugin scan has ended and its theme runner then holds no job in its
# queue or its download lane; `scan=pending` before that scan ends; else
# those jobs as theme_jobs rows, the download last. Registry.qml marks a
# scan done and emits scanFinished in one handler, and shell.qml queues
# the follow on that signal, so no reply lands between the two; the
# runner is the shell's one theme-lock holder, so `idle` means no follow,
# apply or download runs or waits. The scan is read first; a scan ending
# between the two reads shows its follow as a job. A later scan in flight
# shows no job, so a row that rescans reads the rescan's own effect before
# it asks. A failed or empty reply, as from a shell that is gone, answers
# `scan=unreadable reply=WORD` or `jobs=unreadable reply=WORD` and returns
# 1: the row boundary reads this before it knows a shell answers.
theme_state() { # [IPC_FN]
  local via="${1:-ipc}" scanned held status=0
  scanned="$("$via" shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["scanned"])')" || status=$?
  case "$status $scanned" in
    "0 True") ;;
    "0 False") echo "scan=pending"; return ;;
    *) printf 'scan=unreadable reply=%s\n' "${scanned:-none}"; return 1 ;;
  esac
  held="$("$via" shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["theme"]; print(json.dumps([[j["verb"], j["name"], j["waiters"]] for j in t["jobs"] + ([] if t["download"] is None else [t["download"]])]))')" || status=$?
  case "$status $held" in
    "0 []") echo idle ;;
    "0 ["*) printf '%s\n' "$held" ;;
    *) printf 'jobs=unreadable reply=%s\n' "${held:-none}"; return 1 ;;
  esac
}
# theme_state polled every 200 ms until `idle`, for up to 20 s, since an
# apply lasts past expect_poll's 5 s when a target's hook runs; the last
# answer otherwise. An unreadable answer ends the poll at once with that
# answer and status 1. A row runs a `vgshell theme` command only once the shell
# is idle: a command started under the shell's follow is refused
# reason=busy, the product's answer, which a retry would hide.
# The user theme file; write_theme JSON replaces it whole by a rename, so
# the shell never reads half a document.
theme="$home/.config/vgshell/theme.json"
write_theme() { printf '%s\n' "$1" >"$theme.tmp" && mv -T -- "$theme.tmp" "$theme"; }
theme_idle() { # [IPC_FN]
  local state=""
  for _ in $(seq 1 100); do
    state="$(theme_state "$@")" || { printf '%s\n' "$state"; return 1; }
    [[ $state == idle ]] && { echo idle; return; }
    sleep 0.2
  done
  printf '%s\n' "$state"
}

# start_shell TREE LOG [BAR [NAME=VALUE...]]: start the runner of TREE, a
# product tree holding its own bin/vgshell, as the sandbox's shell, its
# output in LOG, and wait for it through the ipc function, which a row
# that starts another tree's runner redefines first. The NAME=VALUE words
# go to env after the harness's own, so a row's PATH wins over
# shell_start_path. Sets shell_pid, the runner's pid, which stop_shell
# signals, the first-bar reading, shell_qs_pid, the shell's pid, which a
# row addresses the shell by, and instance_log, and keeps TREE and LOG
# as shell_tree and shell_log for adopt_shell.
# It clears the last two first, so a failed start leaves no earlier
# shell's pid or log in their place. BAR `no-bar` takes no first-bar
# reading, for a start that maps no bar. Returns 1, with the row failed,
# when the shell does not answer ping within timeout_s, when TREE's
# `vgshell pid` names no qs process or when no instance log names that pid. The
# instance is found by pid among every instance in the sandbox's runtime
# dir, so an installed prefix, whose shell is not TREE/shell, is found as
# a checkout is.
#
# The first-bar reading is the latency from the runner's spawn to the first
# bar surface with a client, polled every 10 ms from the compositor's
# layer list, which answers in a few milliseconds; the reading carries at
# most one poll interval. first_bar_cpu_some_pct records beside it
# cpu_some_pct of that window, from the world's pressure stall `some`
# totals read before the spawn and at the reading.
#
# qs buffers stdout when redirected, so the shell's own per-instance log
# file is the record: it is line-flushed and holds every QML warning. The
# shell's pid comes from TREE's own `vgshell pid`, which reads the lock file,
# since the lock file names the shell under both runners a tree may hold:
# the current runner starts qs as its child and waits on it
# (docs/architecture/runtime.md § Process), so the shell's pid is its
# child's; a revision sandbox-shots.sh exports with --rev may hold a
# runner that execs qs in place, so the shell's pid is the runner's.
# spawn's setsid does not fork, as a background job is no process group
# leader, so the runner is spawn_pid itself.
start_shell() { # TREE LOG [BAR [NAME=VALUE...]]
  local tree="$1" log="$2" bar="${3:-bar}" start_cpu_some_us start_ms layers_text status=0
  shift $(( $# < 3 ? $# : 3 ))
  [[ $bar == bar || $bar == no-bar ]] || { fail "start_shell: refused: bar=$bar want=bar|no-bar"; return 1; }
  instance_log=""
  shell_qs_pid=""
  shell_tree="$tree"
  shell_log="$log"
  start_cpu_some_us="$(cpu_some_us)"
  start_ms="$(now_ms)"
  display_record_call mark shell-launch "$tree" "$log" "${shell_env[@]}" "${shell_start_words[@]}" "$@" >/dev/null || true
  display_stream_kind=probe
  shell_pid=""
  if ! spawn_display "$log" "${shell_env[@]}" "${shell_start_words[@]}" "$@" -- "$tree/bin/vgshell" run; then
    fail "start_shell: launch=failed log=$log"
    return 1
  fi
  shell_pid="$spawn_pid"
  display_record_call mark shell-runner "$shell_pid" "$log" >/dev/null || true
  first_bar_ms=""
  first_bar_cpu_some_pct=unmeasured
  if [[ $bar == bar ]]; then
    for _ in $(seq 1 $((timeout_s * 100))); do
      if layers_text="$(hypr layers 2>/dev/null)" && [[ $layers_text =~ namespace:\ vgs:bar,\ pid:\ [1-9] ]]; then
        first_bar_ms=$(( $(now_ms) - start_ms ))
        first_bar_cpu_some_pct="$(cpu_some_pct "$start_cpu_some_us" "$(cpu_some_us)" "$first_bar_ms")"
        break
      fi
      kill -0 "$shell_pid" 2>/dev/null || break
      sleep 0.01
    done
  fi
  shell_answers "$tree" "$log" || status=$?
  printf 'qml-smoke: fixed-us phase=shell-start us=%s exit=%s log=%q\n' "$(( ($(now_ms) - start_ms) * 1000 ))" "$status" "$log"
  return "$status"
}
# shell_answers TREE LOG: the tail start_shell and adopt_shell share. It
# waits, every 200 ms for up to timeout_s, for the shell to answer ping
# through the ipc function while the runner shell_pid runs, then sets
# shell_qs_pid from TREE's `vgshell pid` and instance_log from the sandbox's
# instances. Returns 1, with the row failed, as start_shell describes.
shell_answers() { # TREE LOG
  local tree="$1" log="$2" pong up=false qs_pid qs_exe="" instance_id
  for _ in $(seq 1 $((timeout_s * 5))); do
    if pong="$(ipc shell ping 2>/dev/null)" && [[ $pong == ok ]]; then up=true; break; fi
    kill -0 "$shell_pid" 2>/dev/null || break
    sleep 0.2
  done
  if [[ $up != true ]]; then
    fail "shell did not answer ping within ${timeout_s}s"
    tail -n 40 "$log"
    return 1
  fi
  ok "shell answers ping"
  if ! qs_pid="$("${shell_env[@]}" "$tree/bin/vgshell" pid 2>&1)" || [[ ! $qs_pid =~ ^[0-9]+$ ]] \
    || ! qs_exe="$(readlink -- "/proc/$qs_pid/exe" 2>/dev/null)" \
    || [[ ${qs_exe##*/} != qs && ${qs_exe##*/} != quickshell && ${qs_exe##*/} != .quickshell-wrapped ]]; then
    fail "start_shell: $tree/bin/vgshell pid names no qs: pid=[${qs_pid//$'\n'/ }] exe=[$qs_exe]"
    return 1
  fi
  # Nix's .quickshell-wrapped exceeds Linux comm's 15-byte name limit.
  # The executable must also belong to this runner, including an exec runner.
  if [[ $(in_harness_tree "$qs_pid" "$shell_pid") != yes ]]; then
    fail "start_shell: pid=[$qs_pid] is outside runner=[$shell_pid]"
    return 1
  fi
  shell_qs_pid="$qs_pid"
  display_record_call mark shell-identity "$shell_pid" "$shell_qs_pid" "$tree" "$log" >/dev/null || true
  shell_pids_started+=("$qs_pid")
  for _ in $(seq 1 50); do
    if instance_id="$(qs_list --all | py_reply 'import json,sys; print(next((i["id"] for i in json.load(sys.stdin) if i["pid"] == int(sys.argv[1])), "unlisted"))' "$shell_qs_pid")" \
      && [[ $instance_id != none && $instance_id != unlisted ]]; then
      instance_log="$rt_dir/quickshell/by-id/$instance_id/log.log"
      break
    fi
    sleep 0.2
  done
  if [[ -n $instance_log && -f $instance_log ]]; then ok "the shell's instance log is at $instance_log"; else fail "instance log not found for pid $shell_qs_pid"; instance_log=""; return 1; fi
}
# relaunched_within KILLED BOUND_MS: `back` once the lock file names a live
# pid other than KILLED while the runner shell_pid runs, `runner-ended` once
# that runner has ended, `none` when neither happened within BOUND_MS. It
# reads every 50 ms. The runner empties the lock file before it waits to
# start a shell again (docs/architecture/runtime.md § Process), so a pid
# the file names after KILLED died is the new shell's.
relaunched_within() { # KILLED BOUND_MS
  local pid stat deadline=$(( $(now_ms) + $2 ))
  while :; do
    if ! stat="$(ps -o stat= -p "$shell_pid")" || [[ $stat == Z* ]]; then echo runner-ended; return; fi
    if IFS= read -r pid 2>/dev/null <"$rt_dir/vgshell.lock" && [[ $pid =~ ^[0-9]+$ && $pid != "$1" && -d /proc/$pid ]]; then echo back; return; fi
    (( $(now_ms) < deadline )) || { echo none; return; }
    sleep 0.05
  done
}
# adopt_shell KILLED: the shell the runner shell_pid started again after
# its shell KILLED died, taken up as start_shell takes up a new one: once
# relaunched_within reads it back within 20 s, shell_answers sets
# shell_qs_pid and instance_log from the tree and the log start_shell
# kept. adopt_ms is the time from the call to the shell answering ping.
# Returns 1, with the row failed, when no shell came back.
adopt_shell() { # KILLED
  local start_ms back
  start_ms="$(now_ms)"
  instance_log=""
  shell_qs_pid=""
  adopt_ms=""
  back="$(relaunched_within "$1" 20000)"
  [[ $back == back ]] || { fail "adopt_shell: no shell replaced pid $1: $back"; return 1; }
  shell_answers "$shell_tree" "$shell_log" || return 1
  adopt_ms=$(( $(now_ms) - start_ms ))
}
# shell_crash_check FILE: Quickshell 0.3.1's crash handler, on a crash
# signal, writes a report under $XDG_CACHE_HOME/quickshell/crashes/<instance>/,
# maps a crash reporter window with the shell's app id and the title
# `quickshell` from a child process no shell stop ends, and, past 10 s of
# runtime, starts the shell again as a new instance in the same pid, whose
# log is not instance_log. Every row after it would read that window and
# its focus, and the old log. For each report no earlier call read, FILE
# gets one line `crash=<instance> report=<path>` and the report's stack
# trace, each line indented. Detection changes no shell or client state;
# the row boundary owns cleanup after its raw end reading. Returns 1
# when it found one.
# The reporter and the shell that starts again read the crashed instance's
# record through one file position (Quickshell 4f508be5: the handler's dup
# of infoFd in src/crash/handler.cpp; seek(0) then read in
# src/launch/main.cpp and src/crash/main.cpp). A reporter that reads after
# the shell took the record reads an empty one: its report then stands at
# crashes/report.txt, a path every such crash writes again, and its window
# carries Quickshell's default app id. That form reads as
# `crash=empty-instance-record`, and a report counts as read by its path
# and its modification time.
# shell_crash_reports: the path of each crash report that holds text, one a
# line, in both forms; the reporter makes the file before it writes it.
# shell_strays: the pid of each mapped client of the shell's class, or of
# Quickshell's default one, that no running instance owns, one a line.
shell_reporter_class=org.quickshell
shell_crash_reports() {
  local report
  for report in "$home/.cache/quickshell/crashes"/report.txt "$home/.cache/quickshell/crashes"/*/report.txt; do
    if [[ -s $report ]]; then printf '%s\n' "$report"; fi
  done
}
shell_strays() {
  hypr -j clients | py_reply 'import json,sys; owned=set(i["pid"] for i in (json.loads(sys.argv[3]) if sys.argv[3] != "none" else [])); print("\n".join(sorted(set(str(c["pid"]) for c in json.load(sys.stdin) if c["class"] in sys.argv[1:3] and c["mapped"] and c["pid"] not in owned))))' "$shell_class" "$shell_reporter_class" "$(qs_list --all)"
}
# shell_crash_new FILE: FILE as shell_crash_check describes it, and the
# instance of each report no earlier call read, one a line.
shell_crash_new() { # FILE
  local seen="$sandbox/crash-reports.seen" report key instance
  : >"$1"
  touch -- "$seen"
  while IFS= read -r report; do
    key="$(stat -c '%n %.9Y' -- "$report")" || continue
    ! grep -q -x -F -- "$key" "$seen" || continue
    printf '%s\n' "$key" >>"$seen"
    instance="$(basename -- "$(dirname -- "$report")")"
    [[ $instance != crashes ]] || instance=empty-instance-record
    { printf 'crash=%s report=%s\n' "$instance" "$report"
      sed -n '/^===== Stacktrace =====$/,/^===== /{/^=====/d;s/^/        /;p}' "$report"; } >>"$1"
    printf '%s\n' "$instance"
  done < <(shell_crash_reports)
}
shell_crash_check() { # FILE
  local found
  found="$(shell_crash_new "$1")"
  [[ -n $found ]] || return 0
  smoke_row_crashed_report="$1"
  return 1
}
# An expected crash: rows/child-lifetime.sh is its one caller, and every
# other crash fails its row through shell_crash_check. shell_crash_expect
# PID, before the row crashes PID, binds PID to its listed instance.
# shell_crash_consume FILE then reads the new reports as shell_crash_check
# does into FILE, and passes only on exactly one, from that instance: its
# reporter window, proved as the boundary proves one, is closed. Zero
# reports, another, or a reporter the recorder cannot prove fails the row
# and returns 1; extra reports stay row crashes.
shell_crash_expect() { # PID
  local instance
  instance="$(qs_list --all | py_reply 'import json,sys; print(next((i["id"] for i in json.load(sys.stdin) if i["pid"] == int(sys.argv[1])), "unlisted"))' "$1")" || instance="unreadable:$instance"
  if [[ -n $smoke_row_crash_expected || ! $instance =~ ^[a-z0-9]+$ || $instance == unlisted || $instance == none ]]; then
    fail "shell_crash_expect: pid=$1 instance=$instance declared=[${smoke_row_crash_expected}]"
    return 1
  fi
  smoke_row_crash_expected="$1 $instance"
}
shell_crash_reporters() { local strays; strays="$(shell_strays)" || return; [[ -z $strays ]] && echo 0 || wc -l <<<"$strays"; }
shell_crash_consume() { # FILE
  local found=() pid expected strays reading
  read -r pid expected <<<"$smoke_row_crash_expected"
  smoke_row_crash_expected=""
  mapfile -t found < <(shell_crash_new "$1")
  if [[ -z $expected || ${#found[@]} != 1 || ${found[0]} != "$expected" ]]; then
    fail "shell_crash_consume: pid=${pid:-none} instance=${expected:-undeclared} reports=[${found[*]}]"
    [[ ${#found[@]} == 0 ]] || smoke_row_crashed_report="$1"
    return 1
  fi
  expect_poll "the expected crash maps one reporter window" 1 shell_crash_reporters
  strays="$(shell_strays)" || { fail "shell_crash_consume: reporters=unreadable"; return 1; }
  for pid in $strays; do
    if ! reading="$(display_record_call close-reporter "$pid" "$$" "$shell_class" "$shell_reporter_class" 2>&1)"; then
      fail "shell_crash_consume: reporter=$pid owner=unproved reading=[${reading//$'\n'/ }]"
      return 1
    fi
  done
  expect_poll "the expected crash's reporter window is closed" 0 shell_crash_reporters
}
# copy_tree NAME [SOURCE]: a copy of SOURCE (the run tree by default) at
# $sandbox/tree-NAME, with its own bin/ and shell/.
copy_tree() { # NAME [SOURCE]
  local tree="$sandbox/tree-$1" source="${2:-$repo}" dir file
  rm -rf -- "${tree:?}" || return
  mkdir -p -- "$tree" || return
  cp -R -- "$source/shell" "$tree/shell" || return
  cp -R -- "$source/bin" "$tree/bin" || return
  for dir in config themes; do ln -s -- "$source/$dir" "$tree/$dir" || return; done
  for file in VERSION LICENSE README.md; do cp -- "$source/$file" "$tree/$file" || return; done
}

# The scanner reads installed plugins before bundled ones, and snapshots
# the whole plugin before loading it. Publish only a complete, mutated copy.
publish_plugin_control() { # MUTATION PLUGIN OWNED_MODULE_VAR [ASSET]
  local name="$1" id="$2" tree="$sandbox/tree-$1" asset="${4-}" module entry asset_copy
  [[ $name =~ ^[[:alnum:]][[:alnum:]-]*$ && $id =~ ^[[:alnum:]][[:alnum:].-]*$ ]] || return 1
  module="$tree/shell/plugins/$id"
  entry="$home/.config/vgshell/plugins/$id"
  mkdir -- "$tree" &&
    mkdir -p -- "$tree/shell/plugins" &&
    cp -R -- "$repo/shell/plugins/$id" "$module" || return
  if [[ -n $asset ]]; then
    asset_copy="$module/${asset##*/}"
    [[ -f $asset && ! -L $asset && ! -e $asset_copy && ! -L $asset_copy ]] || return 1
    cp -- "$asset" "$asset_copy" || return
  fi
  python3 -B "$repo/scripts/smoke/mutate.py" "$name" "$sandbox" &&
    ln -sT -- "$module" "$entry" || return
  printf -v "$3" '%s' "$module"
  [[ -L $entry ]]
}

release_plugin_control() { # PLUGIN OWNED_MODULE
  local entry="$home/.config/vgshell/plugins/$1" target
  [[ -L $entry ]] && target="$(readlink -- "$entry")" && [[ $target == "$2" ]] || return 1
  unlink -- "$entry"
}

# fixed_builtin_layout FILE: emit the given layout with the fixture in
# place of Clock. Both shipped defaults and the row's user file take the
# substitution so the same placement rule can restore the removed item.
fixed_builtin_layout() { # FILE
  python3 - "$1" <<'PY'
import json, sys
path = sys.argv[1]
with open(path) as source:
    profile = json.load(source)
entries = [entry for section in profile["bar"]["layout"].values()
           for entry in section if entry["id"] == "vgs.clock"]
if len(entries) != 1:
    sys.exit(f"fixed-builtin: {path} has {len(entries)} Clock placements, expected one")
entries[0]["id"] = "vgs.bar/fixed-item"
print(json.dumps(profile))
PY
}

# Serve the test-owned bar through the copied vgs.bar manifest.
copy_fixed_builtin_tree() { # NAME
  local name="$1" tree="$sandbox/tree-$1" bar="$sandbox/tree-$1/shell/plugins/vgs.bar"
  copy_tree "$name" || return
  [[ -f $bar/manifest.json && ! -L $bar/manifest.json ]] || return 1
  cp -- "$repo/scripts/smoke/fixtures/FixtureBar.qml" \
    "$repo/scripts/smoke/fixtures/plugins/fixed-builtin/FixedItem.qml" "$bar/" || return
  python3 - "$bar/manifest.json" <<'PY' || return
import json, sys
from pathlib import Path

path = Path(sys.argv[1])
manifest = json.loads(path.read_text())
manifest["entryPoints"]["bar"] = "FixtureBar.qml"
path.write_text(json.dumps(manifest, indent=2) + "\n")
PY
  unlink -- "$tree/config" || return
  cp -R -- "$repo/config" "$tree/config" || return
  fixed_builtin_layout "$repo/config/shell.json" >"$tree/config/shell.json"
}

# The resident size of every shell the run starts. shell_memory_note reads
# VmRSS and VmHWM of the shell shell_qs_pid names from /proc/<pid>/status
# into rss_kib and hwm_kib and prints them with the pid and the row that
# read them. stop_shell notes the shell before its TERM, so a shell a row
# replaces is read at its end. With no shell pid, or a pid whose status is gone or holds
# no resident size, as after a row killed the shell, it reads 0 for both.
rss_kib=0
hwm_kib=0
shell_pids_started=()
shell_memory_note() {
  local status_text="" row="${smoke_row_name:-none}"
  rss_kib=0
  hwm_kib=0
  [[ -z $shell_qs_pid ]] || status_text="$(cat -- "/proc/$shell_qs_pid/status" 2>/dev/null)" || status_text=""
  [[ $status_text =~ VmRSS:[[:space:]]+([0-9]+)\ kB ]] || return 0
  rss_kib="${BASH_REMATCH[1]}"
  [[ $status_text =~ VmHWM:[[:space:]]+([0-9]+)\ kB ]] && hwm_kib="${BASH_REMATCH[1]}"
  echo "  rss_kib=$rss_kib hwm_kib=$hwm_kib pid=$shell_qs_pid row=$row"
}
# shell_stop OUTCOME_VAR [REPORT_VAR]: stops the runner start_shell
# started, before a row starts another, and sets OUTCOME_VAR to one word
# and REPORT_VAR, when named, to the stop's report lines; neither is a
# name its own locals (shell_stop_*) take. It decides nothing for a row:
# each caller states its own policy, and stop_shell below is a row's. The
# recorder's stop-shell-owner sends TERM to the runner alone, which passes
# it to the shell and exits after it, and waits stop_lock_wait_s, the 10 s
# `vgshell restart` gives the same wait, on the runner's pidfd, so the
# shell's own cleanup ends its children. A runner that outlives that wait
# has its process tree acquired and killed within a bound of its own,
# stop_lock_wait_s again. Then it waits stop_lock_wait_s on the instance
# lock, which the runner holds until it exits and no process the shell
# starts holds (docs/architecture/runtime.md § Process); the next
# `vgshell run` refuses until then. Before the TERM the recorder reads the
# shell's descriptor table, the runner's one qs child or the runner itself;
# after the runner exits, any process still holding one of the shell's
# connection ends to the nested compositor or a bus of the world, as a
# fork of qs that never reached exec does, is killed and named, within
# the same deadline; one the kernel is already ending is waited for and
# not named. The words:
#   stopped    the runner exited on its TERM, or was already gone;
#   forced     its tree was killed after the TERM wait;
#   survived   a process outside the runner held one of the shell's ends,
#              and was killed: one report line per such process, `survivor
#              pid=P holds=INODES` with its ppid, pgrp, sid, threads, start,
#              state, wchan, sigblk, sigpnd, shdpnd, coredumping, fd0 and argv;
#   unproved   the recorder could not prove the runner's ownership or exit,
#              read the shell's table, kill a survivor in time, or prove
#              each of the shell's ends closed, as for an end ss lists open
#              with no holder it can name;
#   lock-held  the instance lock stayed held after a proved stop.
# A stopped or forced stop that read no shell's table reports one line
# `survivor-check=not-run reason=R`, R naming what was read instead: the
# runner gone (runner-gone), the shell gone (shell-gone), its listed qs
# child no longer the runner's (shell-reparented) or no longer qs
# (shell-exec-changed), or no single qs child, as in a relaunch backoff
# (no-shell).
# A held lock names each holder. After any stop but unproved, and on
# unproved once the lock is free, it reaps the runner and clears
# shell_pid, so a second stop signals no stale pid; an unproved stop
# under a held lock leaves the runner unreaped. It notes the shell's
# memory before the TERM, as shell_memory_note says.
# stop_shell: a row's stop. Every word but stopped fails the row, naming
# the runner and `exit=forced` or `exit=unproved`, each survivor's report
# line, or the held lock, and returns 1; a not-run line prints as a
# record. rows/start-order.sh holds the controls.
stop_lock_wait_s=10
shell_stop() { # OUTCOME_VAR [REPORT_VAR]
  local -n shell_stop_outcome="$1"
  local shell_stop_lock="$rt_dir/vgshell.lock" shell_stop_owner="" shell_stop_pid="$shell_pid" shell_stop_reply="" shell_stop_lines=""
  [[ -z ${2:-} ]] || local -n shell_stop_report="$2"
  if [[ -n $shell_stop_pid ]]; then
    shell_stop_owner="$(display_record_call owner-context "$shell_stop_pid")" || shell_stop_owner=""
    [[ -z $shell_stop_owner ]] || display_record_call mark stop-shell "$shell_stop_owner" "${shell_qs_pid:-}" "${instance_log:-}" "${hypr_bound_s-}" >/dev/null || true
  fi
  shell_memory_note
  shell_stop_outcome=stopped
  if [[ -n $shell_stop_pid ]]; then
    if ! shell_stop_reply="$(display_record_call stop-shell-owner "$shell_stop_pid" "$$" "$stop_lock_wait_s")"; then
      shell_stop_outcome=unproved
    else
      case "${shell_stop_reply%%$'\n'*}" in
        forced | survived) shell_stop_outcome="${shell_stop_reply%%$'\n'*}" ;;
      esac
      [[ $shell_stop_reply != *$'\n'* ]] || shell_stop_lines="${shell_stop_reply#*$'\n'}"
    fi
  fi
  [[ -z ${2:-} ]] || shell_stop_report="$shell_stop_lines"
  if ! flock -w "$stop_lock_wait_s" "$shell_stop_lock" true; then
    lock_holders "$shell_stop_lock"
    [[ $shell_stop_outcome != unproved ]] || return 0
    shell_stop_outcome=lock-held
  fi
  # The recorder proved the runner's exit, or the runner, which holds the
  # lock until it exits, freed it.
  [[ -z $shell_stop_pid ]] || wait "$shell_stop_pid" 2>/dev/null || true
  if [[ -n $shell_stop_owner ]]; then
    display_record_call owner-end "$shell_stop_owner" "$shell_stop_pid" >/dev/null || true
  fi
  shell_pid=""
}
stop_shell() {
  local stop_outcome stop_report="" stop_line stop_runner="${shell_pid:-none}"
  shell_stop stop_outcome stop_report
  if [[ $stop_outcome != survived && -n $stop_report ]]; then printf 'stop_shell: runner=%s %s\n' "$stop_runner" "$stop_report"; fi
  case "$stop_outcome" in
    stopped) return 0 ;;
    forced) row_class=operation fail "stop_shell: runner=$stop_runner exit=forced bound=${stop_lock_wait_s}s" ;;
    survived) while IFS= read -r stop_line; do fail "stop_shell: runner=$stop_runner exit=survived $stop_line"; done <<<"$stop_report" ;;
    unproved) fail "stop_shell: runner=$stop_runner exit=unproved bound=${stop_lock_wait_s}s" ;;
    lock-held) fail "stop_shell: lock=$rt_dir/vgshell.lock still held ${stop_lock_wait_s}s after the stop of pid $stop_runner" ;;
  esac
  return 1
}
# lock_holders LOCK: one line per process with a descriptor open on LOCK,
# found through /proc, as its pid, command name and argv. One find reads
# every descriptor's link: a readlink per descriptor forks once for each
# descriptor open on the host. find's pattern is a glob, so the lock's
# path is escaped. The find is no holder: it has the caller's descriptors,
# and its own pid is left out.
lock_holders() { # LOCK
  local target pattern fd pid seen=" "
  target="$(readlink -f -- "$1")" || target="$1"
  pattern="$(sed 's/[][*?\\]/\\&/g' <<<"$target")" || return
  while IFS= read -r fd; do
    pid="${fd#/proc/}"; pid="${pid%%/*}"
    [[ $pid != "$!" ]] || continue
    [[ $seen != *" $pid "* ]] || continue
    seen+="$pid "
    printf '        holder pid=%s comm=%s cmdline=%s\n' "$pid" "$(cat -- "/proc/$pid/comm" 2>/dev/null)" "$(tr '\0' ' ' 2>/dev/null <"/proc/$pid/cmdline")"
  done < <(exec find /proc/[0-9]*/fd -maxdepth 1 -lname "$pattern" 2>/dev/null)
}
# Lines of the instance log, or FILE, matching an extended regex, counted. grep exits
# 1 for a count of zero, which is an answer; anything above is a read or
# pattern failure: grep's message goes to stderr and the function returns 1.
# It runs inside a command substitution, so it never calls fail: the caller
# does, in the shell that holds the counters.
log_lines() {
  local count status=0
  count="$(grep -c -E -e "$1" -- "${2:-$instance_log}")" || status=$?
  if [[ $status -gt 1 ]]; then return 1; fi
  printf '%s\n' "$count"
}
# count_lines TEXT: how many lines of stdin contain the fixed string TEXT.
count_lines() { python3 -c 'import sys; print(sum(1 for line in sys.stdin if sys.argv[1] in line))' "$1"; }
# smoke_poll_bound_ms: how long expect_log, expect_poll, summon_drawn,
# view_at_rest, read_bar_settled, expect_widgets, expect_builtins,
# point_item and expect_cursor keep reading before they fail. A read that
# matches returns at once, so the bound decides nothing on a healthy run;
# it only ends a wait for a state that never arrives, and it sits far past
# what a loaded host takes, so load cannot fail a check. A control runs
# the row's own assertions in a subshell and expects them to fail: there
# smoke_poll_tries uses smoke_control_poll_bound_ms instead, so each
# expected failure uses the shorter bound. expect_poll also counts reader
# time at control depth; normal polls retain their read-count allowance.
smoke_poll_bound_ms=30000
smoke_control_poll_bound_ms=5000
# smoke_poll_tries STEP_MS [CALLER_DEPTH]: the reads a poll of STEP_MS
# steps makes before its bound, in smoke_poll_n, and whether that bound is
# for a control, in smoke_poll_control. Called directly, never in
# $(), so it sees the caller's subshell depth: deeper than CALLER_DEPTH (0,
# or 1 for point_item, which every caller reads through $()) plus
# smoke_poll_scope is a control. A row that runs its own steps in a
# subshell, such as one that scopes a lookup override to one click, raises
# smoke_poll_scope by one inside it: its polls keep the long bound, and a
# control's subshell around or inside it still reads as a control. Unset,
# as in a test that copies the function alone, it reads as 0.
smoke_poll_scope=0
smoke_poll_tries() { # STEP_MS [CALLER_DEPTH]
  if (( BASH_SUBSHELL <= ${2:-0} + ${smoke_poll_scope:-0} )); then
    smoke_poll_n=$((smoke_poll_bound_ms / $1)) smoke_poll_control=false
  else
    smoke_poll_n=$((smoke_control_poll_bound_ms / $1)) smoke_poll_control=true
  fi
}
# expect_log LABEL COUNT PATTERN: the log holds at least COUNT matching
# lines within smoke_poll_bound_ms. A row that asserts something did not
# happen waits for the line the shell writes when it decides not to, then
# looks.
expect_log() {
  local label="$1" want="$2" pattern="$3" got=0
  local smoke_check_owner="$BASHPID" smoke_check_kind=log-poll smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    smoke_check_read_started="${EPOCHREALTIME/./}"
    if ! got="$(log_lines "$pattern")"; then
      fail "$label: instance log unreadable or pattern refused: $instance_log ($pattern)"
      return 0
    fi
    if [[ $got -ge $want ]]; then ok "$label"; return; fi
    sleep 0.2
  done
  fail "$label: log lines matching $pattern: $got want at least $want"
}

# service_release: the release ServiceGate logged in the instance log, as
# `<reason> <waited_ms>`, polled every 0.2 s for up to 5 s; `unreleased -`
# when it logged none. waited_ms is the time from the gate's first
# judgement that found a bar unpresented to the release.
service_release() {
  local line
  for _ in $(seq 1 25); do
    if line="$(grep -o -E -m 1 -e 'plugins: services released reason=[a-z-]+ waited_ms=[0-9]+' -- "$instance_log")" \
      && [[ $line =~ reason=([a-z-]+)\ waited_ms=([0-9]+) ]]; then
      printf '%s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
      return 0
    fi
    sleep 0.2
  done
  echo "unreleased -"
}

# A reader answers a state word for every state it can meet, such as
# `absent` before a record exists, so a Python traceback on its stderr is
# a reader defect, never a state to retry past. reader_stderr LABEL
# ERR_FILE: when ERR_FILE, a reader's stderr, holds a traceback, the row
# LABEL fails with the traceback printed under it, and it returns 1;
# otherwise the file's text goes on to stderr and it returns 0. The pollers below send each read's stderr to a
# file named for the process that reads, since a row can nest a poller
# inside another's command substitution.
reader_stderr() { # LABEL ERR_FILE
  local label="$1" err="$2" status=0
  # The common read writes no stderr and costs no fork here; its empty
  # file stays for the next read to truncate.
  [[ -s $err ]] || return 0
  if grep -q -F -e 'Traceback (most recent call last):' -- "$err"; then
    local row_class="$row_class"
    [[ ${coordinate_scope:-false} != true ]] || row_class=operation
    fail "$label: the reader raised a Python traceback"
    sed 's/^/        /' -- "$err"
    status=1
  else
    cat -- "$err" >&2
  fi
  rm -f -- "$err"
  return "$status"
}
# expect LABEL WANT CMD...: the command's last stdout line must equal WANT.
# A command that fails is a failure, never an empty string that happens to
# compare unequal; one that raised a traceback fails as reader_stderr says.
expect() {
  local label="$1" want="$2" got status=0 err="$sandbox/reader-$BASHPID.stderr"
  local smoke_check_owner="$BASHPID" smoke_check_kind=assertion smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  shift 2
  got="$("$@" 2>"$err")" || status=$?
  reader_stderr "$label" "$err" || return 0
  if [[ $status -ne 0 && ${coordinate_scope:-false} == true ]]; then return "$status"; fi
  if [[ $status -ne 0 ]]; then
    if [[ -n $got ]]; then fail "$label: command failed: $*: got $got"; else fail "$label: command failed: $*"; fi
    return
  fi
  if [[ $got == "$want" ]]; then ok "$label"; else fail "$label: got $got"; fi
}
# expect_poll LABEL WANT CMD...: as expect, with smoke_poll_bound_ms of
# 200 ms steps for a state following a write through the watcher, merge
# and rebuild. Only expected-failure controls include reader time in their
# shorter elapsed bound. An in-flight reader keeps its own transport bound
# and can match; normal polls keep their read cap even under slow reads.
# A failed read is retried; a traceback fails the row at once.
expect_poll() { # LABEL WANT CMD...
  local label="$1" want="$2" got="" matched status err="$sandbox/reader-$BASHPID.stderr"
  local attempt deadline=0 remaining pause
  local smoke_check_owner="$BASHPID" smoke_check_kind=state-poll smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  shift 2
  case "$want:${1:-}:${2:-}:${3:-}" in
    drawn:ipc:smoke:windowDrawn|ready:ipc:smoke:layerFrameStatus) smoke_check_kind=frame-poll ;;
    *) [[ ${row_class:-} != render ]] || smoke_check_kind=render-poll ;;
  esac
  smoke_poll_tries 200
  if [[ $smoke_poll_control == true ]]; then deadline=$(( $(now_ms) + smoke_control_poll_bound_ms )); fi
  for attempt in $(seq 1 "$smoke_poll_n"); do
    if (( attempt > 1 && deadline > 0 )) && (( $(now_ms) >= deadline )); then break; fi
    matched=false status=0
    smoke_check_read_started="${EPOCHREALTIME/./}"
    got="$("$@" 2>"$err")" || status=$?
    [[ ! -s $ipc_timeout_log ]] || return 124
    [[ $status != 0 || $got != "$want" ]] || matched=true
    reader_stderr "$label" "$err" || return 0
    if [[ $status -ne 0 && ${coordinate_scope:-false} == true ]]; then return "$status"; fi
    if [[ $matched == true ]]; then ok "$label"; return; fi
    (( attempt < smoke_poll_n )) || break
    if (( deadline > 0 )); then
      remaining=$(( deadline - $(now_ms) ))
      (( remaining > 0 )) || break
      pause=$(( remaining < 200 ? remaining : 200 ))
      sleep "$((pause / 1000)).$(printf '%03d' $((pause % 1000)))"
    else
      sleep 0.2
    fi
  done
  fail "$label: got $got want $want"
}
# rescan LABEL: one plugin scan, read once it has landed. rescanPlugins
# answers `ok scan=<N>` or `busy scan=<N>` when the scan starts or is
# queued; the scan that read the files after the call has ended once the
# shell's scanRevision reaches N, polled as expect_poll polls. Any other
# reply, or a revision short of N at the bound, fails LABEL; the row's next
# read sees the scan's result. scan_landed N reads `landed`, or the
# revision while it is short.
scan_landed() { # N
  local now
  now="$(ipc shell scanRevision)" || return
  [[ $now =~ ^[0-9]+$ ]] || { echo "scanRevision=$now"; return 1; }
  if ((now >= $1)); then echo landed; else echo "scan=$now"; fi
}
rescan() { # LABEL [--allow-plain-ok]
  local reply
  if ! reply="$(ipc shell rescanPlugins)"; then
    fail "$1: command failed: ipc shell rescanPlugins: got $reply"
    return 0
  fi
  # Revision captures can run a product with the synchronous reply.
  if [[ $reply == ok && ${2:-} == --allow-plain-ok ]]; then return 0; fi
  if [[ ! $reply =~ ^(ok|busy)\ scan=([0-9]+)$ ]]; then
    fail "$1: got $reply"
    return 0
  fi
  expect_poll "$1" landed scan_landed "${BASH_REMATCH[2]}"
}

# Product replies read by the receipt pilot and its fixture controls.
scan_reply_pattern='^(ok|busy) scan=([0-9]+)$'
# scan_receipt LABEL REQUEST: wait for the requirements scan named by the
# product reply. REQUEST is the row's IPC caller. A success releases the
# row's separate assertion; the receipt itself carries only the outcome.
scan_receipt() (
  local label="$1" request="$2" dir token armed=false reply status
  local scan_in="" scan_out scan_waiter="" pid generation base revision
  local kind received_token received_pid received_generation received_revision completed_ms delivered_us error
  dir="$(mktemp -d -- "${rt_dir:?}/scan-receipt.XXXXXX")" || { echo 'receipt-directory unavailable'; return 1; }
  token="${dir##*/}"
  trap '
    if [[ -n $scan_in ]]; then exec {scan_in}>&-; fi
    if [[ -n $scan_waiter ]]; then wait "$scan_waiter" || :; fi
    if [[ $armed == true ]]; then ipc smoke scanCancel "$token" >/dev/null || :; fi
    if [[ -f $dir/ready ]]; then unlink -- "$dir/ready"; fi
    rmdir -- "$dir" || :
  ' EXIT
  coproc SCAN_RECEIPT { exec python3 "$display_record_dir/recorder.py" wait-scan "$dir" "$shell_qs_pid" "$smoke_poll_bound_ms"; }
  scan_waiter=${SCAN_RECEIPT_PID:-}
  scan_in=${SCAN_RECEIPT[1]:-}
  if [[ -z $scan_waiter || -z $scan_in || -z ${SCAN_RECEIPT[0]:-} ]] || ! exec {scan_out}<&"${SCAN_RECEIPT[0]}"; then
    echo 'receipt watcher exited before arm'
    return 1
  fi
  if ! IFS= read -r -u "$scan_out" reply || [[ $reply != armed ]]; then
    printf 'receipt watcher did not arm: %s\n' "$reply"
    return 1
  fi
  if ! reply="$(ipc smoke scanObserve "$token" "$smoke_poll_bound_ms")" || [[ ! $reply =~ ^armed\ ([0-9]+)\ ([0-9]+)\ ([0-9]+)$ ]]; then
    printf 'scan observer did not arm: %s\n' "$reply"
    return 1
  fi
  armed=true
  pid="${BASH_REMATCH[1]}" generation="${BASH_REMATCH[2]}" base="${BASH_REMATCH[3]}"
  if [[ $pid != "$shell_qs_pid" ]]; then printf 'scan observer belongs to shell %s\n' "$pid"; return 1; fi
  printf 'qml-smoke: scan-timing phase=arm token=%s shell_pid=%s generation=%s base=%s us=%s label=%q\n' \
    "$token" "$pid" "$generation" "$base" "${EPOCHREALTIME/./}" "$label" >&"$smoke_check_fd"
  printf 'qml-smoke: scan-timing phase=request token=%s shell_pid=%s base=%s us=%s label=%q\n' \
    "$token" "$pid" "$base" "${EPOCHREALTIME/./}" "$label" >&"$smoke_check_fd"
  if ! reply="$("$request" shell rescanPlugins)" || [[ ! $reply =~ $scan_reply_pattern ]]; then
    printf 'rescanPlugins: %s\n' "$reply"
    return 1
  fi
  status="${BASH_REMATCH[1]}" revision="${BASH_REMATCH[2]}"
  printf 'qml-smoke: scan-timing phase=reply token=%s shell_pid=%s revision=%s answer=%s us=%s label=%q\n' \
    "$token" "$pid" "$revision" "$status" "${EPOCHREALTIME/./}" "$label" >&"$smoke_check_fd"
  if ! reply="$(ipc smoke scanBind "$token" "$revision")" || [[ $reply != ok ]]; then
    printf 'scanBind: %s\n' "$reply"
    return 1
  fi
  if ! IFS= read -r -u "$scan_out" reply; then echo 'scan receipt stream closed'; return 1; fi
  IFS=' ' read -r kind received_token received_pid received_generation received_revision completed_ms delivered_us error <<<"$reply"
  if [[ $kind != ready ]]; then printf 'scan receipt: %s\n' "$reply"; return 1; fi
  armed=false
  if [[ $received_token != "$token" || $received_pid != "$pid" || $received_generation != "$generation" || $received_revision != "$revision" ]]; then
    echo 'scan receipt does not match the armed shell and requested revision'
    return 1
  fi
  printf 'qml-smoke: scan-timing phase=delivery token=%s shell_pid=%s revision=%s completed_ms=%s us=%s label=%q\n' \
    "$token" "$pid" "$revision" "$completed_ms" "$delivered_us" "$label" >&"$smoke_check_fd"
  if [[ $error != '""' ]]; then printf 'scan %s failed: %s\n' "$revision" "$error"; return 1; fi
)


# Live bar surfaces the nested compositor lists. A layer whose client is
# gone stays in the list with pid -1 until the compositor drops it, so only
# a layer with a client counts. Space every monitor reserves for layers is
# read beside it: a bar that is gone reserves nothing.
bar_count() { hypr -j layers | python3 -c 'import json,sys; d=json.load(sys.stdin); print(sum(1 for m in d.values() for lv in m["levels"].values() for l in lv if l["namespace"]=="vgs:bar" and l["pid"]!=-1))'; }
reserved_total() { hypr -j monitors | python3 -c 'import json,sys; print(sum(sum(m["reserved"]) for m in json.load(sys.stdin)))'; }
# Live layers with a namespace as [[x, y, w, h], ...], sorted.
layers_of() { hypr -j layers | python3 -c 'import json,sys; print(json.dumps(sorted([l["x"],l["y"],l["w"],l["h"]] for m in json.load(sys.stdin).values() for lv in m["levels"].values() for l in lv if l["namespace"]==sys.argv[1] and l["pid"]!=-1)))' "$1"; }
layer_count() { layers_of "$1" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'; }
# summon_drawn KIND ID: 0 once the window of plugin ID's summoned KIND has
# presented a frame at its configured size (Probe windowDrawn), 1 when it
# has not within smoke_poll_bound_ms. A layer that has just mapped takes no
# press before that (Hyprland hit-tests a layer only where its committed
# buffer reaches), so a row waits for it before it presses on or beside a fresh summon.
summon_drawn() { # KIND ID
  local started="${EPOCHREALTIME/./}"
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    if [[ $(ipc smoke windowDrawn "$1" "$2") == drawn ]]; then
      smoke_check_wait frame-ready "$started"
      return 0
    fi
    sleep 0.2
  done
  smoke_check_wait frame-ready "$started"
  return 1
}
# The acme.layers fixture's passive layer, which rows/layers.sh and
# rows/notices.sh put under other surfaces: layered
# VERB [ARG] runs one of its IPC verbs, read_layers PROPERTY reads its
# service, such as `presses`, the count of presses that reached it.
layered() { ipc acme.layers invoke "$1" "${2:-}"; }
read_layers() { ipc smoke readInstance service acme.layers "$1"; }
# layer_bar_geometry NAMESPACE TOKEN: the one live layer of NAMESPACE, the
# first bar and the theme's length TOKEN, the gap the layer keeps from the
# free area's edges, as `layer=x,y,w,h bar=x,y,w,h margin=n`, or `absent`
# while either layer is missing. layer_bar_contract_value reads that line
# on stdin: `ok` when the layer overlaps no bar and keeps at least the
# margin from a bar it shares a column with, else `violation` and the
# broken rules, or the line itself when it is no measurement.
# layer_bar_clear NAMESPACE TOKEN: the two in one.
layer_bar_geometry() { # NAMESPACE TOKEN
  local layers bars margin
  layers="$(layers_of "$1")" || return
  bars="$(layers_of vgs:bar)" || return
  margin="$(ipc smoke themeValue "$2")" || return
  python3 - "$layers" "$bars" "$margin" <<'PY'
import json, sys
layers, bars, margin = json.loads(sys.argv[1]), json.loads(sys.argv[2]), int(json.loads(sys.argv[3]))
if not layers or not bars:
    print("absent")
    sys.exit()
print("layer=%d,%d,%d,%d bar=%d,%d,%d,%d margin=%d" % (*layers[0], *bars[0], margin))
PY
}
layer_bar_contract_value() {
  python3 -c 'import re,sys
t = sys.stdin.read().strip()
m = re.fullmatch(r"layer=(\d+),(\d+),(\d+),(\d+) bar=(\d+),(\d+),(\d+),(\d+) margin=(\d+)", t)
if not m: print(t); sys.exit()
tx, ty, tw, th, bx, by, bw, bh, margin = map(int, m.groups())
horizontal = tx < bx + bw and bx < tx + tw
vertical = ty < by + bh and by < ty + th
problems = []
if horizontal and vertical:
    problems.append("overlap")
elif horizontal:
    gap = ty - (by + bh) if by < ty else by - (ty + th)
    if gap < margin:
        problems.append("margin")
print("ok" if not problems else "violation " + ",".join(problems))'
}
layer_bar_clear() { # NAMESPACE TOKEN
  local t
  t="$(layer_bar_geometry "$1" "$2")" || return
  layer_bar_contract_value <<<"$t"
}
# The first monitor's logical width and height and the bar's reserved height.
monitor_size() { hypr -j monitors | py_reply 'import json,sys; m=json.load(sys.stdin)[0]; print(round(m["width"] / m["scale"]), round(m["height"] / m["scale"]), m["reserved"][1])'; }
# bar_settled: monitor_size's reading once the bar set has settled, else
# `unsettled` and each mismatch. Settled is the core's build records
# holding one bar for each Hyprland monitor and no other, Hyprland mapping
# one live vgs:bar layer on each monitor, and the first monitor reserving
# space. A removed monitor's bar that still stands is a second bar on a
# remaining monitor, which then reserves the bar's height twice. LAYERS
# takes the batch's own layers reply.
bar_settled() { # LAYERS
  local screens
  screens="$(bar_screens)" || return
  hypr --batch 'j/monitors; j/layers' | bar_settled_judge "$screens" "$1"
}
# The screen names the core's build records hold a bar for.
bar_screens() { ipc shell built | py_reply 'import json,sys; print(" ".join(k[4:] for k in json.load(sys.stdin) if k.startswith("bar:")))'; }
# bar_settled_judge SCREENS [LAYERS]: bar_settled's verdict over SCREENS,
# the screen names the core built a bar for, and the monitors and layers
# replies of one hyprctl batch on stdin. Given LAYERS, it also writes the
# layers reply's own text there.
bar_settled_judge() { # SCREENS [LAYERS]
  py_reply '
import json, sys
text = sys.stdin.read()
decoder, at, parts = json.JSONDecoder(), 0, []
while len(parts) < 2:
    while text[at].isspace(): at += 1
    start = at
    part, at = decoder.raw_decode(text, at)
    parts.append(part)
monitors, layers = parts
if len(sys.argv) > 2:
    # Diagnostic only: an unwritten copy reads as no layers, never a verdict.
    try:
        with open(sys.argv[2], "w") as kept:
            kept.write(text[start:at] + "\n")
    except OSError:
        pass
built, names = sorted(sys.argv[1].split()), sorted(m["name"] for m in monitors)
out = []
if built != names:
    out.append("built=%s monitors=%s" % (",".join(built), ",".join(names)))
for name in sorted(set(names) | set(layers)):
    bars = sum(1 for level in layers.get(name, {}).get("levels", {}).values() for l in level if l["namespace"] == "vgs:bar" and l["pid"] != -1)
    if bars != 1:
        out.append("%s.bars=%d" % (name, bars))
m = monitors[0]
if m["reserved"][1] <= 0:
    out.append("reserved=%d" % m["reserved"][1])
print("unsettled " + " ".join(out) if out else "%d %d %d" % (round(m["width"] / m["scale"]), round(m["height"] / m["scale"]), m["reserved"][1]))' "$@"
}
# read_bar_settled LABEL: mon_w, mon_h and bar_reserved from bar_settled,
# polled as expect_poll polls, for a row that reads the bar's reserved
# height after a row that changed the monitors or the bar. A reading that
# does not settle fails LABEL with the last reading and keeps the three,
# then prints the owner of each layer that last poll's own layers reply
# holds, through the leak check's diagnostic on a reading directory laid
# out as leak_read lays one out.
read_bar_settled() { # LABEL
  local got="" err="$sandbox/reader-$BASHPID.stderr" layers="$sandbox/reader-$BASHPID.layers" settled reading
  local smoke_check_owner="$BASHPID" smoke_check_kind=geometry-poll smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    smoke_check_read_started="${EPOCHREALTIME/./}"
    settled=false
    rm -f -- "$layers"
    if got="$(bar_settled "$layers" 2>"$err")" && [[ $got =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]]; then settled=true; fi
    reader_stderr "$1" "$err" || return 0
    if [[ $settled == true ]]; then
      read -r mon_w mon_h bar_reserved <<<"$got"
      ok "$1"
      return
    fi
    sleep 0.2
  done
  fail "$1: got $got"
  if ! reading="$(mktemp -d "$sandbox/bar-settled.XXXXXX")"; then
    printf 'qml-smoke: evidence=bar-settled-reading-failed label=%s\n' "$1" >&2
    return 0
  fi
  printf 'unavailable:no-probe\n' >"$reading/layers.probe"
  printf '%s\n' "${shell_qs_pid:-}" >"$reading/layers.pid"
  mv -- "$layers" "$reading/layers.raw" 2>/dev/null || printf 'unavailable:no-layers\n' >"$reading/layers.raw"
  leak_layer_diagnostics "$reading"
}
# The first monitor's mode as WxH, its logical width, and its name.
first_mode() { hypr -j monitors | python3 -c 'import json,sys; m=json.load(sys.stdin)[0]; print("%dx%d" % (m["width"], m["height"]))'; }
first_width() { hypr -j monitors | python3 -c 'import json,sys; m=json.load(sys.stdin)[0]; print(round(m["width"] / m["scale"]))'; }
first_name() { hypr -j monitors | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["name"])'; }
# unscaled_mode_of NAME: output NAME's mode as WxH, its logical size, while
# it reads a sized mode at scale 1. hidpi_mode_of NAME: double that mode,
# which at scale 2 keeps the logical size. Each returns 1, with the reading
# on stderr, for a 0x0 mode or a scale other than 1: an unsized output has
# no mode to double, and a row that doubled it would compare zeros.
unscaled_mode_of() {
  local state
  state="$(mode_scale_of "$1")" || return 1
  if [[ $state =~ ^([1-9][0-9]*x[1-9][0-9]*)\ scale=1$ ]]; then
    echo "${BASH_REMATCH[1]}"
    return 0
  fi
  printf '%s reads %s, not a sized mode at scale 1\n' "$1" "$state" >&2
  return 1
}
hidpi_mode_of() {
  local mode
  mode="$(unscaled_mode_of "$1")" || return 1
  echo "$((${mode%x*} * 2))x$((${mode#*x} * 2))"
}
# solid_png PATH WIDTH HEIGHT R G B: a PNG of one colour written to PATH,
# for the images the wallpaper rows draw.
solid_png() {
  python3 - "$@" <<'PY'
import struct, sys, zlib
path, (w, h, r, g, b) = sys.argv[1], map(int, sys.argv[2:])
def chunk(kind, data): return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = zlib.compress(b"".join(b"\x00" + bytes((r, g, b)) * w for _ in range(h)))
with open(path, "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", rows) + chunk(b"IEND", b""))
PY
}
# The vgs.themes background's state directory and readers, which the
# wallpaper rows from rows/themes.sh on share. bg_state_names PATH: the
# state file replaced whole with one naming image PATH as current.
# background_image_on NAME: what the background on screen NAME draws, as
# `<path> <status>`, `-` for no image. background_source_size NAME: the
# sourceSize it requests, as WxH. Each prints `images=<n>` while the
# background draws other than one image. bg_screens: the state file's
# `screens` map as JSON, {} for a file without it.
bg_state="$home/.local/state/vgshell"
bg_screens() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1])).get("screens", {})))' "$bg_state/backgrounds.json"; }
bg_state_names() { printf '{"schemaVersion":1,"current":"%s","stamp":"row","themes":{}}\n' "$1" >"$bg_state/backgrounds.json.tmp" && mv -T -- "$bg_state/backgrounds.json.tmp" "$bg_state/backgrounds.json"; }
background_image_on() { ipc smoke images "background:$1" vgs.themes | py_reply 'import json,sys; r=json.load(sys.stdin); print(" ".join([r[0][0] or "-", r[0][1]]) if len(r)==1 else "images=%d" % len(r))'; }
background_source_size() { ipc smoke images "background:$1" vgs.themes | py_reply 'import json,sys; r=json.load(sys.stdin); print("%dx%d" % tuple(int(v) for v in r[0][4]) if len(r)==1 else "images=%d" % len(r))'; }

# shell_output_scale is the first shell's density, 1 or 2. Capture callers
# without shell_output_size keep the output's own layout. Validation
# supplies shell_output_size and marks its acquired bottom hold for the
# sandbox lifetime, so a row's release cannot discard that layout.
# shell_output_mode records the acquired device mode at scale 2 for capture
# callers whose scenes temporarily leave their density hold.
shell_output_mode=""
case "${shell_output_scale:=1}" in
  1|2) ;;
  *) printf 'qml-smoke: refused: shell-output-scale=%s\n' "$shell_output_scale"; exit 2 ;;
esac
if [[ -n ${shell_output_size:-} || $shell_output_scale == 2 ]]; then
  if ! scaled_output="$(first_name)"; then
    printf 'qml-smoke: startup-output=unreadable reason=monitor-unread\n'
    exit 1
  fi
  if [[ -n ${shell_output_size:-} ]]; then
    shell_output_mode="$((${shell_output_size%x*} * shell_output_scale))x$((${shell_output_size#*x} * shell_output_scale))"
  elif ! shell_output_mode="$(hidpi_mode_of "$scaled_output")"; then
    printf 'qml-smoke: shell-output-scale=2 not-held output=%s reason=mode-unread\n' "$scaled_output"
    exit 1
  fi
  hold_mode "the nested compositor takes its startup mode before the shell starts" "$scaled_output" "$shell_output_mode" "$shell_output_scale"
  if [[ ${#mode_hold[@]} -eq 0 ]]; then
    printf 'qml-smoke: startup-output=%s reason=hold-not-taken\n' "$scaled_output"
    exit 1
  fi
  if [[ -n ${shell_output_size:-} ]]; then
    mode_hold_run_base=true
    if ! startup_reading="$(mode_scale_of "$scaled_output")"; then
      printf 'qml-smoke: startup-output=%s reason=monitor-unread\n' "$scaled_output"
      exit 1
    fi
    if [[ $startup_reading != "${mode_hold[1]}" ]]; then
      printf 'qml-smoke: startup-output=%s reason=mode-left want=[%s] got=[%s]\n' "$scaled_output" "${mode_hold[1]}" "$startup_reading"
      exit 1
    fi
    startup_device="${startup_reading% scale=*}"
    startup_scale="${startup_reading##*scale=}"
    printf 'qml-smoke: startup-output=%s device=%s scale=%s logical=%sx%s\n' "$scaled_output" "$startup_device" "$startup_scale" \
      "$((${startup_device%x*} / startup_scale))" "$((${startup_device#*x} / startup_scale))"
  fi
fi
# The shader-cost runner uses this sandbox without loading product services.
if [[ ${harness_scene_only:-false} != true ]]; then
  printf 'qml-smoke: fixed-us phase=harness-start us=%s\n' "$(( ${EPOCHREALTIME/./} - smoke_harness_started_us ))"
  start_shell "$repo" "$sandbox/qs.log" || exit 1
fi
# The one live layer with a namespace as [x, y, w, h], or layers=<n>.
one_layer() { layers_of "$1" | python3 -c 'import json,sys; l=json.load(sys.stdin); print(json.dumps(l[0]) if len(l) == 1 else "layers=%d" % len(l))'; }
# The shell's application windows are the nested instance's clients of the
# shell's class, HyprlandLayer.APP_WINDOW.appId, read from the file the
# shell reads it from, each named by its title. A tree older than
# application windows has none, and its class is empty, which no client has.
if ! shell_class="$(node -e 'const w = require(process.argv[1]).load(process.argv[2]).APP_WINDOW; process.stdout.write(w === undefined ? "" : w.appId)' "$repo/bin/lib/qml-library.js" "$repo/shell/Core/HyprlandLayer.js")"; then
  printf 'qml-smoke: status=not-measured missing=app-window-class\n'
  exit 77
fi
# windows_of TITLE: the shell's live windows titled TITLE as
# [[x, y, w, h], ...], sorted; window_count TITLE: how many; one_window
# TITLE: the one such window as [x, y, w, h], or windows=<n>; window_of
# TITLE FIELD...: those fields of the one such window from `clients -j`,
# as one JSON list, or windows=<n>.
windows_of() { hypr -j clients | python3 -c 'import json,sys; print(json.dumps(sorted(c["at"] + c["size"] for c in json.load(sys.stdin) if c["class"] == sys.argv[1] and c["title"] == sys.argv[2] and c["mapped"])))' "$shell_class" "$1"; }
window_count() { windows_of "$1" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'; }
one_window() { windows_of "$1" | python3 -c 'import json,sys; w=json.load(sys.stdin); print(json.dumps(w[0]) if len(w) == 1 else "windows=%d" % len(w))'; }
window_of() { local title="$1"; shift; hypr -j clients | python3 -c '
import json, sys
cs = [c for c in json.load(sys.stdin) if c["class"] == sys.argv[1] and c["title"] == sys.argv[2] and c["mapped"]]
print(json.dumps([cs[0][k] for k in sys.argv[3:]]) if len(cs) == 1 else "windows=%d" % len(cs))' "$shell_class" "$title" "$@"; }
# The focused window as [class, title], or [] for none.
active_window() { hypr -j activewindow | python3 -c 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["class"], d["title"]] if d.get("address") else [], ensure_ascii=False))'; }
# surface_box SURFACE: the box of one drawn surface as [x, y, w, h]: a
# layer by its namespace, `vgs:<name>`, or an application window as
# `window:<title>`.
surface_box() {
  case "$1" in
    window:*) one_window "${1#window:}" ;;
    vgs:*) one_layer "$1" ;;
    *) echo "surface_box: refused: surface=$1 want=vgs:<name>|window:<title>" >&2; return 1 ;;
  esac
}
# at_centre SURFACE RECT_JSON: the layout position of the centre of a box
# given in the coordinates of SURFACE's window, a surface_box name, its
# position added: neither a layer the compositor centres nor a toplevel
# knows its place, so the probe answers boxes in window coordinates.
at_centre() {
  local box
  box="$(surface_box "$1")" || return 1
  python3 -c 'import json,sys; l=json.loads(sys.argv[1]); r=json.loads(sys.argv[2]); print(int(l[0] + r[0] + r[2] / 2), int(l[1] + r[1] + r[3] / 2))' "$box" "$2"
}
# pixel X Y: the colour the nested output shows at layout position (X, Y)
# as rrggbb, through grim given the nested socket alone (shot.sh).
pixel() {
  local socket
  socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
  shot_pixel "$socket" "$rt_dir" "$1" "$2"
}
# click_in SURFACE HOST_KEY ID TYPE TEXT: one click on the centre of the
# first shown item of TYPE whose text or label is TEXT in that instance,
# drawn in SURFACE, a surface_box name.
click_in() {
  local rect x y
  rect="$(ipc smoke windowGeometry "$2" "$3" "$4" "$5")" || return 1
  [[ $rect == \[* ]] || { echo "click_in: no $4 $5: $rect" >&2; return 1; }
  read -r x y < <(at_centre "$1" "$rect") || return 1
  hover "$((x + 1))" "$y" || return $?
  click "$x" "$y"
}
# view_at_rest HOST_KEY ID TEXT: the probe's viewHolding reading of the
# view that holds TEXT in that instance once two contentY readings 0.1 s
# apart match, so a flick an earlier wheel notch, swipe or drag left running
# is over; `unsettled` with the reading when none match within
# smoke_poll_bound_ms, and the
# probe's answer for a missing view.
view_at_rest() { # HOST_KEY ID TEXT
  local view now last="" started="${EPOCHREALTIME/./}"
  for _ in $(seq 1 $((smoke_poll_bound_ms / 100))); do
    view="$(ipc smoke viewHolding "$1" "$2" "$3")" || { smoke_check_wait layout-settle "$started"; return 1; }
    [[ $view == \{* ]] || { smoke_check_wait layout-settle "$started"; echo "$view"; return 0; }
    now="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["contentY"])' "$view")" || { smoke_check_wait layout-settle "$started"; return 1; }
    [[ $now == "$last" ]] && { smoke_check_wait layout-settle "$started"; echo "$view"; return 0; }
    last="$now"
    sleep 0.1
  done
  smoke_check_wait layout-settle "$started"
  echo "unsettled $view"
}
# view_spot SURFACE VIEW ROOM: for a viewHolding reading drawn in SURFACE, a
# surface_box name, `X Y Y2`: the layout point two thirds down the view, 4
# px in from its left edge where a row's padding lies, and the height one
# third down it. A view with less than ROOM px left to scroll down, or that
# does not lie whole inside its window, answers `no-room` or `outside` with
# the reading, and a SURFACE that names no one window SURFACE with
# surface_box's count.
view_spot() { # SURFACE VIEW ROOM
  local surface
  surface="$(surface_box "$1")" || return 1
  [[ $surface == \[* ]] || { echo "$1 $surface"; return 0; }
  python3 -c '
import json, sys
v = json.loads(sys.argv[1]); s = json.loads(sys.argv[2])
x, y, w, h = v["box"]
if v["contentHeight"] - v["height"] - v["contentY"] < float(sys.argv[3]): print("no-room " + sys.argv[1]); sys.exit()
if x < 0 or y < 0 or x + w > s[2] or y + h > s[3]: print("outside " + sys.argv[1]); sys.exit()
print(int(s[0] + x + 4), int(s[1] + y + 2 * h / 3), int(s[1] + y + h / 3))' "$2" "$surface" "$3"
}
# view_pointer SURFACE HOST_KEY ID TEXT drag|wheel: on the view at rest
# that holds TEXT in that instance, drawn in SURFACE, either a mouse drag
# from view_spot's point up to its second height, or one wheel notch down at
# that point, the pointer hovered there first. Answers `moved` once the
# view's contentY changes, polled every 0.1 s, or `still` when it holds for
# 1 s: a drag steals the press within its moves, and a wheel notch starts
# the view's flick in the frame that takes it. A view that is missing, not
# at rest, outside its window or with no pixel left to scroll answers
# view_at_rest's or view_spot's words, before any input.
view_pointer() { # SURFACE HOST_KEY ID TEXT drag|wheel
  local view plan x y y2 now
  view="$(view_at_rest "$2" "$3" "$4")" || return 1
  [[ $view == \{* ]] || { echo "$view"; return 0; }
  plan="$(view_spot "$1" "$view" 1)" || return 1
  [[ $plan =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]] || { echo "$plan"; return 0; }
  read -r x y y2 <<<"$plan"
  hover "$x" "$((y + 1))" || return 1
  if [[ $5 == drag ]]; then drag "$x" "$y" "$x" "$y2" || return 1
  else wheel "$x" "$y" 1 || return 1
  fi
  for _ in $(seq 1 10); do
    sleep 0.1
    now="$(ipc smoke viewHolding "$2" "$3" "$4")" || return 1
    if python3 -c 'import json,sys; sys.exit(0 if abs(json.loads(sys.argv[1])["contentY"] - json.loads(sys.argv[2])["contentY"]) > 0.5 else 1)' "$view" "$now"; then
      echo moved; return 0
    fi
  done
  echo still
}
# view_travel SURFACE HOST_KEY ID TEXT wheel|swipe AMOUNT ROOM: the pixels
# the same view moves, from rest to rest, for a wheel turned AMOUNT notches
# down or a two-finger swipe of axis length AMOUNT down at view_spot's
# point, the pointer hovered there first. ROOM is the distance the view
# must have left, so its end cuts no travel short; a view without it
# answers `no-room`, and every other refusal is view_pointer's.
view_travel() { # SURFACE HOST_KEY ID TEXT wheel|swipe AMOUNT ROOM
  local view plan x y after
  view="$(view_at_rest "$2" "$3" "$4")" || return 1
  [[ $view == \{* ]] || { echo "$view"; return 0; }
  plan="$(view_spot "$1" "$view" "$7")" || return 1
  [[ $plan =~ ^[0-9]+\ [0-9]+\ [0-9]+$ ]] || { echo "$plan"; return 0; }
  read -r x y _ <<<"$plan"
  hover "$x" "$((y + 1))" || return 1
  "$5" "$x" "$y" "$6" || return 1
  # The view starts to move in the frame that takes the input.
  sleep 0.2
  after="$(view_at_rest "$2" "$3" "$4")" || return 1
  [[ $after == \{* ]] || { echo "$after"; return 0; }
  python3 -c 'import json,sys; print("%g" % round(json.loads(sys.argv[2])["contentY"] - json.loads(sys.argv[1])["contentY"], 1))' "$view" "$after"
}
# view_swipe SURFACE HOST_KEY ID TEXT LENGTH: how the same view answers a
# two-finger swipe of axis length LENGTH down. `as-gtk` for GTK's distance,
# the deltas' 2.5 px per pixel of length and a coast after the lift: at
# least 3.5 px per pixel, and at most 2.5 and the coast of the swipe's top
# speed, twice its mean over the 0.3 s it takes, which GTK's friction of 4
# turns into 25/6 px per pixel of length. The coast of the mean speed is
# 25/12 px per pixel, so the floor holds for a runner that sends the swipe
# at half its speed. `no-coast` from 2.5 px per pixel up to that floor, the
# deltas alone with no coast, or one too short. `as-qt` for less, as Qt's
# own one pixel per pixel gives, and `moved=<px>` for any other distance. A
# view with less than seven times LENGTH to scroll answers `no-room`, and
# every other refusal is view_travel's.
view_swipe() { # SURFACE HOST_KEY ID TEXT LENGTH
  local moved
  moved="$(view_travel "$1" "$2" "$3" "$4" swipe "$5" "$((7 * $5))")" || return 1
  python3 -c 'import sys
moved, length = sys.argv[1], float(sys.argv[2])
try: px = float(moved)
except ValueError: print(moved); sys.exit()
print("as-gtk" if 3.5 * length <= px <= (2.5 + 25 / 6) * length else "no-coast" if 2.5 * length <= px < 3.5 * length else "as-qt" if 0 < px < 2.5 * length else "moved=" + moved)' "$moved" "$5"
}
# settings_page_open ID: the Plugins window summoned on plugin ID's page.
# settings_page_close: the window hidden again.
settings_page_open() {
  expect "Settings is summoned on $1's page" ok ipc shell summon window vgs.settings "{\"plugin\":\"$1\"}"
  expect_poll "the Settings window shows $1's page" "\"$1\"" ipc smoke readInstance window vgs.settings page
}
settings_page_close() {
  expect "the Settings window is hidden after $1's steps" ok ipc shell hide window vgs.settings
  expect_poll "the Settings window is gone after $1's steps" 0 window_count Plugins
}
# A plugin page's pages (TabPages): a page opened by its id shows
# Settings; its setup steps, stored keys and setup screens are on Setup,
# a tab only a plugin with something to set up has; its description,
# listing, Manage and Status are on Details, and its Requirements on Setup
# when the page has that tab, else on Details. settings_tab: the index of
# the page shown, 0 for Settings. settings_tab_text: the shown tab's text.
# settings_tab_click TEXT: a real click on the strip's tab TEXT, brought
# into view first, once the tab reports the pointer, through point_item; it
# fails at the press with the cause when the tab never does.
# settings_details: the mapped window's page moved to Details by that
# click, for every row that reads or presses something drawn there.
# settings_setup: the same for Setup.
settings_tab() { ipc smoke readDescendant window vgs.settings TabPages currentIndex; }
settings_tab_click() {
  local shown
  shown="$(ipc smoke revealText window vgs.settings QQuickTabButton "$1")" || return 1
  [[ $shown =~ ^[0-9.]+$ || $shown == unscrolled ]] || { echo "settings_tab_click: no tab $1 to reveal: $shown" >&2; return 1; }
  sleep 0.2
  click_item window:Plugins window vgs.settings QQuickTabButton "$1" || { echo "settings_tab_click: pointer-not-ready=$1" >&2; return 1; }
}
settings_tab_text() { ipc smoke itemValues window vgs.settings TabPages model,currentIndex | py_reply 'import json,sys; v=json.load(sys.stdin); print(v[0]["model"][v[0]["currentIndex"]] if len(v) == 1 and 0 <= v[0]["currentIndex"] < len(v[0]["model"]) else "tabs=%d" % len(v))'; }
settings_details() {
  expect_poll "the Settings window is mapped for its Details page" 1 window_count Plugins
  settings_tab_click Details || fail "the click on the Details tab failed"
  expect_poll "the plugin page shows Details" Details settings_tab_text
}
settings_setup() {
  expect_poll "the Settings window is mapped for its Setup page" 1 window_count Plugins
  settings_tab_click Setup || fail "the click on the Setup tab failed"
  expect_poll "the plugin page shows Setup" Setup settings_tab_text
}
# hypr_lua_save NAME: the nested hyprland.lua copied to
# $sandbox/hyprland-NAME.lua before a row appends its own lines;
# hypr_lua_restore NAME: that copy put back by rename, so the row leaves
# the file as it found it. The caller reloads the nested instance.
hypr_lua_save() { cp -p -- "$home/.config/hypr/hyprland.lua" "$sandbox/hyprland-$1.lua"; }
hypr_lua_restore() { cp -- "$sandbox/hyprland-$1.lua" "$home/.config/hypr/hyprland.lua.next" && mv -T -- "$home/.config/hypr/hyprland.lua.next" "$home/.config/hypr/hyprland.lua"; }
# Consent owns its loader and markers together. Reload the current file
# to reset live options without rewinding only its loader after Connect.
# The reply is read through a command substitution, not sent to /dev/null:
# hypr can end the run from this shell, and the USR1 trap then prints the
# cause and the verdict through whatever redirect the call carries.
hypr_config_reload() { local reply; reply="$(hypr reload config-only)"; }
# The key capture rows' readings, rows/key-capture.sh and
# rows/key-passthrough.sh. key_submap: the nested instance's current
# submap, `default` for none; a failed read fails. settings_key: the
# key the user file gives the Settings shortcut, as JSON, or `absent`.
# settings_key_invoke FUNCTION: the Settings window's FUNCTION called for
# that shortcut's Keys row. settings_key_field PROPERTY: one property of
# that shortcut's drawn ShortcutField, as JSON. key_reset LABEL: the Keys
# row's reset applied and the user file's key gone.
# key_field ID SHORTCUT PROPERTY: one property of the ShortcutField the
# Settings window draws for plugin ID's shortcut SHORTCUT (the probe's
# keyField), as JSON, for every row that reads a Keys row. Each call names
# its shortcut: rows share one shell, so a field held in a variable would
# be the last row's.
key_submap() { local out; out="$(hypr submap)" || return; [[ -n $out ]] && printf '%s\n' "$out" | tail -n 1 || printf 'default\n'; }
settings_key() { python3 -c 'import json,sys; rows=[r for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"] == "vgs.settings"]; k=rows[0].get("keys", {}) if rows else {}; print(json.dumps(k["toggle"]) if "toggle" in k else "absent")' "$home/.config/vgshell/shell.json"; }
key_field() { ipc smoke invokeInstance window vgs.settings keyField "{\"id\":\"$1\",\"shortcut\":\"$2\"}" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]]))' "$3"; }
settings_key_invoke() { ipc smoke invokeInstance window vgs.settings "$1" '{"id":"vgs.settings","shortcut":"toggle"}'; }
settings_key_field() { key_field vgs.settings toggle "$1"; }
key_reset() {
  expect "$1: the reset button's key is applied" applied settings_key_invoke applyKey
  expect_poll "$1: the user file holds no key for the shortcut" absent settings_key
}
# offered_actions ID: each status entry of plugin ID with an action as
# [key, label, offered], from the manager row the Settings window draws.
# status_rows ID: plugin ID's status rows, as the Settings instance of
# $settings_kind, `window` unless a caller set it, carries them on its
# manager row, one JSON list, or `absent`. status_row ID KEY: the row of
# entry KEY among them, or `absent`.
status_rows() { ipc smoke readInstance "${settings_kind:-window}" vgs.settings plugins | py_reply 'import json,sys; r=[p["status"] for p in json.load(sys.stdin) if p["id"] == sys.argv[1]]; print(json.dumps(r[0]) if r else "absent")' "$1"; }
status_row() { status_rows "$1" | py_reply 'import json,sys; r=[s for s in json.load(sys.stdin) if s["key"] == sys.argv[1]]; print(json.dumps(r[0]) if r else "absent")' "$2"; }
offered_actions() { status_rows "$1" | py_reply 'import json,sys; print(json.dumps([[s["key"], s["action"]["label"], s["action"]["offered"]] for s in json.load(sys.stdin) if s["action"] is not None]))'; }
# settings_act ID KEY: the manager's answer to the step of ID's entry KEY,
# as its button hands it on.
settings_act() { ipc smoke invokeInstance window vgs.settings act "{\"id\":\"$1\",\"key\":\"$2\"}"; }
# settings_open_tui ID NAME: the manager's answer to the open of ID's setup
# screen NAME, as its Setup button hands it on.
settings_open_tui() { ipc smoke invokeInstance window vgs.settings openTui "{\"id\":\"$1\",\"name\":\"$2\"}"; }
# settings_press [--type TYPE] TEXT [SCOPE_TYPE SCOPE_TEXT]: a real click
# on the Settings window's shown, enabled item of TYPE, Button unless given,
# reading TEXT, inside the first shown SCOPE_TYPE drawing SCOPE_TEXT when
# given, the page scrolled first so the first such item lies in view, as a
# user scrolls to a step below the fold. The press waits until the item
# reports the pointer, through point_item, and fails at the press with the
# cause when it never does.
settings_press() {
  local shown type=Button lookup
  if [[ $1 == --type ]]; then type="$2"; shift 2; fi
  if [[ $# -eq 3 ]]; then
    shown="$(ipc smoke revealScopedText window vgs.settings "$2" "$3" "$type" "$1")" || return 1
    lookup=(scoped:Plugins window vgs.settings "$2" "$3" "$type" "$1")
  else
    shown="$(ipc smoke revealText window vgs.settings "$type" "$1")" || return 1
    lookup=(window:Plugins window vgs.settings "$type" "$1")
  fi
  [[ $shown == unscrolled || $shown =~ ^[0-9.]+$ ]] || { echo "settings_press: no $type $1 to reveal: $shown" >&2; return 1; }
  if ! click_item "${lookup[@]}"; then
    echo "settings_press: pointer-not-ready=$type $1" >&2
    return 1
  fi
}
# click_scoped_in SURFACE HOST_KEY ID SCOPE_TYPE SCOPE_TEXT TYPE TEXT: the
# same for the item of TYPE reading TEXT inside the first shown SCOPE_TYPE
# that draws SCOPE_TEXT, such as one row's button among rows that each
# draw one with the same text. The pointer moves there a pixel off first:
# a surface mapped since the last press takes no click until the pointer
# moves.
click_scoped_in() {
  local rect x y
  rect="$(ipc smoke scopedWindowGeometry "$2" "$3" "$4" "$5" "$6" "$7")" || return 1
  [[ $rect == \[* ]] || { echo "click_scoped_in: no $6 $7 in $4 $5: $rect" >&2; return 1; }
  read -r x y < <(at_centre "$1" "$rect") || return 1
  hover "$((x + 1))" "$y" || return $?
  click "$x" "$y"
}

# Widget ids every bar host built, sorted, from the core's own build
# records, which keep build order alone. Polls up to smoke_poll_bound_ms: a config write travels through the
# watcher, the merge and a rebuild before the record changes.
# A screen whose bar is unloaded has no record; it reads as an empty list.
bar_widget_ids() {
  ipc shell built | python3 -c 'import json,sys; d=json.load(sys.stdin); bars={k:sorted(r["id"] for r in v if r["kind"]=="bar-widget") for k,v in d.items() if k.startswith("bar:")}; out=sorted(bars.values()); out+= [[]]*(int(sys.argv[1])-len(out)); print(json.dumps(out))' "$monitors"
}
expect_widgets() { # LABEL EXPECTED_JSON_LIST
  local want got=""
  if ! want="$(python3 -c 'import json,sys; print(json.dumps([json.loads(sys.argv[1])]*int(sys.argv[2])))' "$2" "$monitors")"; then fail "$1: expected list unreadable"; return; fi
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    if got="$(bar_widget_ids)" && [[ $got == "$want" ]]; then ok "$1"; return; fi
    sleep 0.2
  done
  fail "$1: got $got want $want"
}

# The first bar host's key, for reading a widget instance back.
bar_key() { ipc shell built | python3 -c 'import json,sys; d=json.load(sys.stdin); print(sorted(k for k in d if k.startswith("bar:"))[0])'; }
# qs ipc reads a bracketed argument as a list, so no argument here is JSON
# with brackets: `set` takes key=value with a JSON value, `dispatch` a
# dispatcher and its arguments separated by spaces.
probe() { ipc acme.probe invoke "$1" "${2:-}"; }
# probe_at_right_edge: whether the acme.probe widget on the first bar ends
# at the bar's right padding, within 1 px.
probe_at_right_edge() {
  local probe bar padding
  probe="$(ipc smoke instanceGeometry "$(bar_key)" acme.probe)" || return
  bar="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar)" || return
  padding="$(ipc smoke themeValue bar.padding)" || return
  py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); bx,by,bw,bh=json.loads(sys.argv[1]); print(w>0 and abs(x+w+float(sys.argv[2])-bx-bw)<=1)' "$bar" "$padding" <<<"$probe"
}

# Built-in widget ids every bar registered, sorted: the records of origin
# `plugin` under each bar host key.
bar_builtins() {
  ipc shell built | python3 -c 'import json,sys; d=json.load(sys.stdin); bars={k:sorted(r["id"] for r in v if r["origin"]=="plugin") for k,v in d.items() if k.startswith("bar:")}; out=sorted(bars.values()); out+= [[]]*(int(sys.argv[1])-len(out)); print(json.dumps(out))' "$monitors"
}
expect_builtins() { # LABEL EXPECTED_JSON_LIST
  local want got=""
  if ! want="$(python3 -c 'import json,sys; print(json.dumps([json.loads(sys.argv[1])]*int(sys.argv[2])))' "$2" "$monitors")"; then fail "$1: expected list unreadable"; return; fi
  smoke_poll_tries 200
  for _ in $(seq 1 "$smoke_poll_n"); do
    if got="$(bar_builtins)" && [[ $got == "$want" ]]; then ok "$1"; return; fi
    sleep 0.2
  done
  fail "$1: got $got want $want"
}

# A rebuild counter: the core counts every instance it builds. Rows below
# assert that an unrelated write and a rescan that changes nothing build
# nothing, and what a rescan that adds a disabled plugin builds.
builds() { ipc smoke buildCount; }

# One plugin's row in the registry listing: `plugin_known ID` prints True or
# False, `plugin_enabled ID` its enabled flag or `absent`. `record_exists ID`
# prints True when any build record under any host names ID, False for an
# absent ID, and unavailable when the built reply cannot establish either.
plugin_known() { ipc shell listPlugins | python3 -c 'import json,sys; print(any(p["id"]==sys.argv[1] for p in json.load(sys.stdin)["plugins"]))' "$1"; }
plugin_enabled() { ipc shell listPlugins | python3 -c 'import json,sys; rows=[p["enabled"] for p in json.load(sys.stdin)["plugins"] if p["id"]==sys.argv[1]]; print(rows[0] if rows else "absent")' "$1"; }
record_exists() {
  local reply status
  if reply="$(ipc shell built)"; then
    python3 -c 'import json,sys
try:
    built=json.load(sys.stdin)
    if not isinstance(built,dict) or any(not isinstance(rows,list) or any(not isinstance(r,dict) or not isinstance(r.get("id"),str) for r in rows) for rows in built.values()):
        raise ValueError("shape")
except (ValueError,TypeError):
    print("record-exists: id=%s built=unparsed" % sys.argv[1],file=sys.stderr)
    print("unavailable")
else:
    print(any(r["id"]==sys.argv[1] for rows in built.values() for r in rows))' "$1" <<<"$reply"
  else
    status=$?
    printf 'record-exists: id=%s built=unavailable status=%s\n' "$1" "$status" >&2
    printf 'unavailable\n'
  fi
}
# A plugin tells the user something through shell.notify.send, one system
# notification that vgs.notifications draws as a card; the smoke set starts
# it disabled. notes_on LABEL enables it and waits for it to be built and
# its saved state loaded with Silence off, since under Silence a transient
# message is dropped and a lasting one goes to History unseen. notes_off
# LABEL takes every card off, disables it and, when notes_on found no
# saved state, removes the state it wrote, so the notifications row still
# meets its first start. notes_clear LABEL takes every card off and waits
# until none is left on screen.
notes_quiet() { ipc vgs.notifications invoke status "" | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["store"]["state"] != "pending" and d["silence"] is False)'; }
notes_on_screen() { ipc vgs.notifications invoke status "" | py_reply 'import json,sys; print(json.load(sys.stdin)["onScreen"])'; }
notes_fresh=""
notes_on() { # LABEL
  if [[ -e $home/.local/state/vgshell/notifications ]]; then notes_fresh=no; else notes_fresh=yes; fi
  expect "$1: enabling the notifications is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "$1: the notifications service is built" True record_exists vgs.notifications
  expect_poll "$1: the notifications loaded their state with Silence off" True notes_quiet
}
notes_clear() { # LABEL
  local reply
  reply="$(ipc vgs.notifications invoke dismiss-all "")" || reply="unread"
  [[ $reply == ok || $reply == none ]] || fail "$1: dismissing every card answered $reply"
  expect_poll "$1: no card is left on screen" 0 notes_on_screen
}
notes_off() { # LABEL
  notes_clear "$1"
  expect "$1: disabling the notifications is allowed" ok ipc shell setPluginEnabled vgs.notifications false
  expect_poll "$1: the notifications service is gone" False record_exists vgs.notifications
  if [[ $notes_fresh == yes ]]; then rm -rf -- "${home:?}/.local/state/vgshell/notifications"; fi
  notes_fresh=""
}
# Probe.qml judges the card's binding; tst_glasssurface proves the shader paints.
notes_edge_pid=""
notes_first_card() { # LABEL
  [[ $notes_edge_pid != "$shell_qs_pid" ]] || return 0
  notes_edge_pid="$shell_qs_pid"
  render expect_poll "$1: the card binds the shared glass pass" bound ipc smoke glassPass layer vgs.notifications notifications
}
# plugin_cards APP: the cards vgs.notifications shows from APP, the
# sender's manifest name, and is not taking off, newest first, each as
# [summary, body, urgency, hintTone, hintIcon, hintClick], urgency 0 low,
# 1 normal, 2 critical; [] while the plugin is not built.
# plugin_card_count APP SUMMARY [TEXT]: how many of them carry SUMMARY,
# and TEXT in their message when given.
plugin_cards() { # APP
  local raw
  raw="$(ipc smoke modelRows vgs.notifications rows app,summary,body,urgency,hintTone,hintIcon,hintClick,leaving)" || return 1
  if [[ $raw == absent ]]; then echo '[]'; return; fi
  py_reply 'import json,sys; print(json.dumps([r[1:7] for r in json.load(sys.stdin) if r[0] == sys.argv[1] and r[7] == ""]))' "$1" <<<"$raw"
}
plugin_card_count() { # APP SUMMARY [TEXT]
  plugin_cards "$1" | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r[0] == sys.argv[1] and sys.argv[2] in r[1]))' "$2" "${3:-}"
}
# window_panes: the ids of the panes the window host's records hold, the
# one a panes holder mounted.
window_panes() { ipc shell built | py_reply 'import json,sys; print(json.dumps([r["id"] for r in json.load(sys.stdin).get("window", []) if r["kind"] == "pane"], separators=(",", ":")))'; }
# install_plugin_copy SOURCE ID NAME [ORDER [GROUP]]: the fixture plugin
# SOURCE under scripts/smoke/fixtures/plugins installed as plugin ID named
# NAME in the user's plugins directory, replacing any copy there; a pane
# fixture's `pane` takes ORDER, 10 by default, and GROUP when given. The
# shell finds it on the next rescan: placed and enabled when it has a bar
# widget the user file names nowhere (PluginLogic.firstPresence), disabled
# otherwise, as every installed plugin starts.
install_plugin_copy() { # SOURCE ID NAME [ORDER [GROUP]]
  local source="$1" id="$2" name="$3" order="${4:-10}" group="${5:-}" target
  target="$home/.config/vgshell/plugins/$id"
  rm -rf -- "${target:?}"
  mkdir -p -- "$target"
  cp -R "$repo/scripts/smoke/fixtures/plugins/$source/." "$target/"
  python3 - "$target/manifest.json" "$id" "$name" "$order" "$group" <<'PY'
import json, os, sys
path, plugin_id, name, order, group = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4]), sys.argv[5]
doc = json.load(open(path))
doc["id"] = plugin_id
doc["name"] = name
if "pane" in doc:
    doc["pane"]["order"] = order
    if group:
        doc["pane"]["group"] = group
json.dump(doc, open(path + ".tmp", "w"))
os.replace(path + ".tmp", path)
PY
}

# shipped_panes_enabled: every enabled plugin under the sandbox copy's
# shell/plugins whose kinds include `pane`, as one sorted JSON list. A row
# that reads the panes holder's list sets each aside before it lists its
# fixtures, since the default set enables every shipped plugin; the row's
# restore of the user file puts them back, and it reads this list again to
# prove it.
shipped_panes_enabled() {
  ipc shell listPlugins | py_reply 'import json, os, sys
root = os.path.realpath(sys.argv[1])
rows = json.load(sys.stdin)["plugins"]
print(json.dumps(sorted(p["id"] for p in rows if p["enabled"] and "pane" in p["kinds"] and os.path.realpath(p["dir"]).startswith(root + os.sep))))' "$repo/shell/plugins"
}
# set_aside_shipped_panes LIST: disable each id of LIST, a JSON list
# shipped_panes_enabled printed, then read that none is left enabled.
set_aside_shipped_panes() { # LIST
  local id
  for id in $(python3 -c 'import json,sys; print(" ".join(json.loads(sys.argv[1])))' "$1"); do
    expect "setting aside the shipped section $id is allowed" ok ipc shell setPluginEnabled "$id" false
  done
  expect_poll "no shipped section is enabled" '[]' shipped_panes_enabled
}

# Floating TUIs reach a stand-in xdg-terminal-exec in the shell's own PATH
# directory, which terminal_stand_in writes and no row writes otherwise
# (scripts/check-smoke-terminal.py): it records the argv it was handed in
# $tui_record, maps the toplevel helper with the app-id and title it was
# handed as the window, and runs the real presenter with no terminal behind
# it, so the presenter writes its exit records and no terminal starts. The
# argv is written whole and moved into place, so a row never reads half a
# record. The window lives as long as the presenter. `terminal_stand_in
# windowless` maps no window.
# Its native pointer and keyboard events stay in $tui_record.window.
#
# The stand-in runs no script but a fixture's. The nested sandbox shares
# the host's files, PAM and sudo timestamp, so a plugin's real TUI script
# could change the host. The stand-in hands the presenter a plugin's script
# only when the script is tui/<name>, a regular file in the snapshot and
# not a link, and byte for byte the copy $tui_fixtures holds under the
# plugin's id; any error in that check is a refusal. Every other plugin
# script, and every core command, such as the sudo grant or a plugin
# update, becomes `true` by default, with the plugin's --plugin and --dir
# dropped. Named notice fixtures replace core requirement commands only.
# The presenter still writes the run's records, and the row reads the
# original argv. A refused plugin script also adds the line
# `<record key or -> <plugin id> <script>` to $tui_refused, which
# rows/tui-guard.sh reads. A terminal handed no presenter runs nothing.
#
# While the file $sandbox/run-hold exists, a held replacement waits for
# it to go, polled every 0.05 s, so a row can read the shell while a run is
# live. The wait ends after 2400 polls, 120 s, whatever the file does: a
# ceiling well past the longest held section's polls, not a measurement,
# so a run interrupted before its row removes the file leaves no presenter
# behind, since bin/vgshell-tui starts the stand-in outside the harness's
# groups. Writing the stand-in again changes nothing. $tui_terminal is the
# stand-in's path, and a copy of the text last written stays in
# $tui_terminal_written, which rows/tui-guard.sh compares with it.
tui_terminal="$shim/xdg-terminal-exec"
tui_terminal_written="$sandbox/xdg-terminal-exec.harness"
tui_record="$sandbox/tui-argv"
tui_refused="$sandbox/tui-refused.calls"
tui_fixtures="$sandbox/tui-fixtures"
tui_self="$(readlink -f -- "$repo/bin/vgshell-tui")"
notice_review_tree="$sandbox/notice-review-owner"
notice_review_proof="$sandbox/notice-review.jsonl"
install_fails="$sandbox/install-fails"
notice_check_mode="$sandbox/notice-check-mode"
notice_check_proof="$sandbox/notice-check.jsonl"
: >"$tui_refused"
terminal_stand_in() { # [windowless|notice-review|notice-install-failure|install-exit-failure]
  local mode="${1:-}" window=yes
  case "$mode" in
    ""|notice-review|notice-install-failure|install-exit-failure) ;;
    windowless) window=no ;;
    *) fail "terminal_stand_in: mode=$mode unknown"; return 1 ;;
  esac
  {
    printf '#!/usr/bin/env bash\n'
    printf 'record=%q refused=%q fixtures=%q hold=%q toplevel=%q window=%q display_client=%q mode=%q\n' \
      "$tui_record" "$tui_refused" "$tui_fixtures" "$sandbox/run-hold" "$sandbox/toplevel" "$window" "$sandbox/display-client" "$mode"
    printf 'traffic_hold=%q\n' "$sandbox/traffic/tui-hold"
    if [[ $mode == notice-review || $mode == notice-install-failure ]]; then
      printf 'install_fails=%q failing_install=%q\n' "$install_fails" "$repo/scripts/smoke/fixtures/failing-install.js"
    fi
    if [[ $mode == notice-review ]]; then
      printf 'review_route=%q review_owner=%q review_proof=%q\n' \
        "$repo/scripts/fixtures/pkg-review/route-owner.js" "$notice_review_tree/bin/vgshell-pkg" "$notice_review_proof"
      printf 'check_install=%q check_mode=%q check_proof=%q check_command=%q\n' \
        "$repo/scripts/smoke/fixtures/package-check-install.js" "$notice_check_mode" "$notice_check_proof" "$shim/vgs-smoke-old"
    fi
    cat <<'EOF'
: >"$record.next"
for a; do printf '%s\n' "$a" >>"$record.next"; done
mv -f -- "$record.next" "$record"
app_id="" title=""
while [[ $# -gt 0 && $1 != -- ]]; do
  case "$1" in
    --app-id=*) app_id="${1#*=}" ;;
    --title=*) title="${1#*=}" ;;
  esac
  shift
done
[[ $# -gt 0 ]] || exit 0
shift
presenter=()
while [[ $# -gt 0 && $1 != -- ]]; do presenter+=("$1"); shift; done
# Only bin/vgshell-tui's present, with its `--` and a command, runs.
[[ $# -ge 2 && ${#presenter[@]} -ge 2 && ${presenter[0]##*/} == vgshell-tui && ${presenter[1]} == present ]] || exit 0
# present's options are pairs; kept is present without the plugin's pair.
plugin="" dir="" key="-" kept=("${presenter[0]}" present)
for ((i = 2; i < ${#presenter[@]}; i += 2)); do
  case "${presenter[i]}" in
    --plugin) plugin="${presenter[i + 1]:-}" ;;
    --dir) dir="${presenter[i + 1]:-}" ;;
    *)
      [[ ${presenter[i]} != --record ]] || key="${presenter[i + 1]:-}"
      kept+=("${presenter[i]}" "${presenter[i + 1]:-}")
      ;;
  esac
done
script="$2"
# Classes are spelled out, since a range follows the locale.
name='[0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ]'
fixture() {
  [[ $plugin =~ ^$name($name|[._-])*$ && $script =~ ^tui/$name($name|[._-])*$ && $dir == /* ]] || return 1
  [[ -f $fixtures/$plugin/$script && -f $dir/$script && ! -L $dir/$script ]] || return 1
  cmp -s -- "$fixtures/$plugin/$script" "$dir/$script"
}
if [[ -n $plugin || -n $dir ]] && fixture; then
  run=("${presenter[@]}" "$@")
  # Record stock argv above. Only the verified Traffic fixture takes this gate.
  if [[ $plugin == vgs.traffic && $key == vgs.traffic/bandwhich && $script == tui/bandwhich.sh &&
        $# == 2 && -f $traffic_hold && ! -L $traffic_hold && -O $traffic_hold ]]; then
    run+=("$traffic_hold")
  fi
else
  replacement=()
  wait_for_release=yes
  if [[ -n $plugin || -n $dir ]]; then
    printf '%s %s %s\n' "$key" "${plugin:--}" "${script:--}" >>"$refused"
  else
    case "$mode:$key" in
      notice-review:core/requirements-install|notice-review:core/requirements-update|notice-review:core/requirements-retry|\
      notice-install-failure:core/requirements-install|notice-install-failure:core/requirements-update)
        if [[ $mode == notice-review && -e $check_mode ]]; then
          replacement=(/usr/bin/node "$check_install" "$check_mode" "$check_proof" "$check_command" "${@:2}")
        elif [[ -e $install_fails ]]; then
          replacement=(/usr/bin/node "$failing_install" "${@:4}")
        elif [[ $mode == notice-review ]]; then
          replacement=(/usr/bin/node "$review_route" --surface success --owner "$review_owner" --proof "$review_proof" --route "$key" "${@:4}")
        fi ;;
      install-exit-failure:core/requirements-install)
        replacement=(false)
        wait_for_release=no ;;
    esac
  fi
  if [[ -e $hold && $wait_for_release == yes ]]; then
    run=("${kept[@]}" -- sh -c 'n=0; while [ -e "$1" ] && [ "$n" -lt 2400 ]; do sleep 0.05; n=$((n + 1)); done; shift; if [ "$#" -gt 0 ]; then exec "$@"; fi' sh "$hold" "${replacement[@]}")
  elif (( ${#replacement[@]} > 0 )); then
    run=("${kept[@]}" -- "${replacement[@]}")
  else
    run=("${kept[@]}" -- true)
  fi
fi
if [[ $window == yes ]]; then
  "$display_client" "$toplevel" "$app_id" "$title" >"$record.window" &
  shown=$!
fi
"${run[@]}" </dev/null >/dev/null 2>&1
if [[ $window == yes ]]; then
  kill "$shown" 2>/dev/null
  wait "$shown"
fi
EOF
  } >"$tui_terminal.next" || { fail "terminal_stand_in: the stand-in could not be written"; return 1; }
  if ! { chmod 755 "$tui_terminal.next" && cp -- "$tui_terminal.next" "$tui_terminal_written" &&
    mv -f -- "$tui_terminal.next" "$tui_terminal"; }; then
    fail "terminal_stand_in: the stand-in could not be put in place"
    return 1
  fi
}
# Agent Debug captures need the presenter's immediate exit 1 with no package outcome.
terminal_fails_install() { terminal_stand_in install-exit-failure; }
# pkg_stub DETECT_JSON [HOLDER]: bin/vgshell-pkg in the checkout answers
# `detect --json` with DETECT_JSON, or fails detection for "". availability
# uses the real read-only owner and fixture curl; every other command is
# refused. HOLDER aur|none owns vgs-smoke-old. The caller keeps the real
# one and puts it back.
pkg_stub() { # DETECT_JSON, or "" for a detection that fails; HOLDER aur|none
  local body holder="${2:-none}" aur_owner=null
  if [[ $holder == aur ]]; then
    aur_owner='"vgs-smoke-old-aur"'
  fi
  if [[ -n $1 ]]; then
    body="if (process.argv[2] === \"detect\" && process.argv[3] === \"--json\") { const doc = $1; const at = process.argv.indexOf(\"--holders\"); if (at !== -1) { doc.holders = {}; for (const command of process.argv.slice(at + 1)) doc.holders[command] = command === \"vgs-smoke-old\" ? { path: \"$shim/vgs-smoke-old\", owners: { pacman: null, aur: $aur_owner } } : { path: null, owners: {} }; } process.stdout.write(JSON.stringify(doc) + \"\\n\"); process.exit(0); }"
  else
    body=""
  fi
  printf '#!/usr/bin/env node\nif (process.argv[2] === "availability") {\nrequire(require("node:path").join(__dirname, "vgshell-pkg.availability.js"));\n} else {\n%s\nprocess.stderr.write("vgshell: refused: stub=vgshell-pkg\\n");\nprocess.exit(70);\n}\n' "$body" >"$sandbox/vgshell-pkg.stub"
  chmod 755 "$sandbox/vgshell-pkg.stub"
  cp -- "$sandbox/vgshell-pkg.stub" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
}
# tui_refusal_shipped ID SCRIPT: true when SCRIPT, a refusal line's script,
# is a TUI script under the shipped plugin ID's tui/ in the checkout. The
# stand-in refuses those as it refuses any script but a fixture's; a
# refusal of anything else is a row that pointed the stand-in at a script
# that is neither, which rows/tui-guard.sh and smoke_judge_reading judge.
# Classes are spelled out, since a range follows the locale.
tui_refusal_shipped() { # ID SCRIPT
  local name='[0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ]'
  [[ $1 =~ ^$name($name|[._-])*$ && $2 =~ ^tui/$name($name|[._-])*$ && -f $source_repo/shell/plugins/$1/$2 ]]
}
# The judges' predicates: the one statement of each fact rows/auth-sentinel.sh,
# rows/tui-guard.sh and smoke_judge_reading read.
# auth_sentinel_files: the PATH sentinels and the tree's stand-ins for
# absolute commands. Some archived trees ship no grant helper.
auth_sentinel_files=("${auth_sentinels[@]/#/$shim/}" "$repo/bin/vgshell-browser-policy")
if [[ -e $repo/bin/vgshell-sudo-grant ]]; then
  auth_sentinel_files+=("$repo/bin/vgshell-sudo-grant")
fi
# sentinel_state FILE: `sentinel` when FILE names the auth log, either
# in literal text or shell-quoted for a redirection.
sentinel_state() {
  local quoted_log
  printf -v quoted_log '%q' "$auth_log"
  if grep -Fq -e "$auth_log" -e "$quoted_log" -- "$1" 2>/dev/null; then
    echo sentinel
  else
    echo replaced
  fi
}
# command_placement NAME FILE: `first` when NAME resolves to FILE on the
# PATH every sandbox shell starts with, else `resolves=<what it resolves
# to>`.
command_placement() { # NAME FILE
  local found
  found="$(shell_resolves "$1")"
  if [[ $found == "$2" ]]; then echo first; else echo "resolves=$found"; fi
}
# auth_call_count: the authentication calls the sentinels logged.
auth_call_count() { if [[ -e $auth_log ]]; then wc -l <"$auth_log"; else echo 0; fi; }
# stand_in_state: `same` while the stand-in terminal is the text
# terminal_stand_in last wrote, else `differs`.
stand_in_state() { if cmp -s -- "$tui_terminal" "$tui_terminal_written"; then echo same; else echo differs; fi; }
# smoke_judge_reading: one line, `<calls> <refused> <state>`, of what the
# judge rows read: auth_call_count; the refusals in $tui_refused that
# tui_refusal_shipped refuses; and `intact` when no sentinel is stood over,
# every sentinel resolves first and every file of auth_sentinel_files is a
# sentinel, and the stand-in terminal is the harness's own and resolves
# first, else the first fact that fails, or `unreadable`. The fixture
# index tui-guard reads is not part of it. qml-smoke.sh takes one at each
# row's start and end and one as the attempt ends (teardown.sh), so a
# row's pass carries its own judges' reading whether or not the judge rows
# run after it (smoke_attempt_judged in row-inputs.sh).
smoke_judge_reading() {
  local calls=0 refused=0 state=intact key id script name file
  if ! calls="$(auth_call_count)" || [[ ! $calls =~ ^[[:space:]]*[0-9]+$ ]]; then calls=0 state=unreadable; fi
  if [[ -r $tui_refused ]]; then
    while read -r key id script; do
      tui_refusal_shipped "$id" "$script" || refused=$((refused + 1))
    done <"$tui_refused"
  else
    state=unreadable
  fi
  if [[ $state == intact && -s $sentinels_stood ]]; then state=stood; fi
  for name in "${auth_sentinels[@]}"; do
    [[ $state == intact ]] || break
    [[ $(command_placement "$name" "$shim/$name") == first ]] || state="path=$name"
  done
  for file in "${auth_sentinel_files[@]}"; do
    [[ $state == intact ]] || break
    [[ $(sentinel_state "$file") == sentinel ]] || state="sentinel=${file##*/}"
  done
  if [[ $state == intact && $(stand_in_state) != same ]]; then state=terminal; fi
  if [[ $state == intact && $(command_placement "${tui_terminal##*/}" "$tui_terminal") != first ]]; then state=terminal-path; fi
  printf '%s %s %s\n' "$((calls))" "$refused" "$state"
}
# hold_runs keeps every run the stand-in replaces live, a core command's or
# a refused plugin script's, until release_runs, so a row can read a busy
# key or plant the state a run's end reads.
hold_runs() { : >"$sandbox/run-hold"; }
release_runs() { rm -f -- "${sandbox:?}/run-hold"; }
# tui_fixtures_assemble TREE DEST: every TUI fixture script under TREE's
# scripts/smoke/fixtures, as DEST/<plugin id>/tui/<name>, from two homes:
# plugins/<id>/tui/, the fixture plugins' own, and tui/<id>/tui/, scripts a
# row plants into its copy of a shipped plugin. An id in both homes, an
# entry that is not a regular file and no fixture at all are refused.
tui_fixtures_assemble() { # TREE DEST
  python3 - "$1/scripts/smoke/fixtures" "$2" <<'PY'
import pathlib, shutil, sys
fixtures, dest = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
homes = {}
for home in ("plugins", "tui"):
    for tui in sorted((fixtures / home).glob("*/tui")):
        plugin = tui.parent.name
        if plugin in homes:
            sys.exit(f"tui-fixtures: id={plugin} homes={homes[plugin]},{home}")
        homes[plugin] = home
        for script in sorted(tui.iterdir()):
            if script.is_symlink() or not script.is_file():
                sys.exit(f"tui-fixtures: entry={script} reason=not-a-regular-file")
            (dest / plugin / "tui").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(script, dest / plugin / "tui" / script.name)
if not homes:
    sys.exit(f"tui-fixtures: fixtures={fixtures} reason=none")
PY
}
# The fixture index, frozen before any row: a row that later edits the
# tree's fixtures cannot widen what the stand-in runs.
if ! tui_fixtures_assemble "$repo" "$tui_fixtures" || ! chmod -R a-w -- "$tui_fixtures"; then
  printf 'qml-smoke: tui-fixtures=failed dest=%s\n' "$tui_fixtures"
  exit 1
fi
# The record, with the run id the core chose as RUN, and a list of words, as
# one JSON line each.
recorded() { python3 -c '
import json, os, sys
if not os.path.exists(sys.argv[1]):
    print("absent"); sys.exit()
words = open(sys.argv[1]).read().split("\n")[:-1]
for i in range(len(words) - 1):
    if words[i] == "--run": words[i + 1] = "RUN"
print(json.dumps(words))' "$tui_record"; }
words() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$@"; }
# The key the recorded run carries, then the recorded argv from the script
# on, as JSON; `absent` before a record exists, and `partial` for a record
# with no `--record` or no `--` after it.
recorded_tail() { recorded | py_reply 'import json,sys
w=json.load(sys.stdin)
at=w.index("--record") if "--record" in w else -1
if at < 0 or at + 1 >= len(w) or "--" not in w[at + 1:]: print("partial"); sys.exit()
print(json.dumps([w[at + 1]] + w[w.index("--", at) + 1:]))'; }
forget_record() { rm -f -- "${tui_record:?}"; }
# record_state: whether the stand-in terminal holds a record.
record_state() { [[ -e $sandbox/tui-argv ]] && echo recorded || echo none; }
# A core TUI's command is the core's bin/ beside the shell directory,
# whatever the shell's PATH holds. core_words: the words the terminal is
# handed for core TUI KEY titled TITLE in the window of APP_ID, running
# the core's vgshell with ARGS, as recorded reads them.
core_vgshell="$(dirname -- "$(dirname -- "$tui_self")")/shell/../bin/vgshell"
core_words() { # KEY TITLE APP_ID ARGS...
  local key="$1" title="$2" app="$3"
  shift 3
  words "--app-id=$app" "--title=VGS · $title" -- "$tui_self" present --presentation full \
    --record "$key" --run RUN --record-dir "$rt_dir/vgshell/tui" --app-id "$app" --window-title "VGS · $title" -- "$core_vgshell" "$@"
}
# The requirement notice the core shows as [plugin, commands, required,
# installing], or null.
notice_shown() { ipc shell lent | python3 -c 'import json,sys; s=json.load(sys.stdin)["notices"]["shown"]; print(json.dumps(None if s is None else [s["plugin"], s["commands"], s["required"], s["installing"]]))'; }
hypr_consent_record() { ipc shell lent | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["notices"]["consent"]))'; }
hypr_consent_phase() { ipc shell lent | python3 -c 'import json,sys; s=json.load(sys.stdin)["notices"].get("consentState") or {}; print(s.get("phase", "absent"))'; }
# The Hyprland layer the shell writes, which the consent rows, the display
# rows and capture read.
hypr_layer="$home/.local/state/vgshell/hypr/vgs.lua"
hypr_wire_count() { local line="pcall(dofile, \"$hypr_layer\")" status=0; grep -cxF -- "$line" "$home/.config/hypr/hyprland.lua" || status=$?; [[ $status -le 1 ]]; }
# The consent slot's question, whether the first-start welcome holds it or
# it stands alone, as { command, failure }.
hypr_consent_question() { ipc shell lent | python3 -c 'import json,sys; c=json.load(sys.stdin)["notices"]["consent"]; print(json.dumps(None if c is None else {"failure": c["failure"]}))'; }
hypr_consent_connect() { # LABEL
  local label="$1"
  expect_poll "$label: the Hyprland consent question is shown" '{"failure": ""}' hypr_consent_question
  type_keys -k Return || fail "$label: sending Return to the Hyprland consent notice failed"
  expect_poll "$label: the consent step reaches wired" wired hypr_consent_phase
  expect_poll "$label: the loading line is present once" 1 hypr_wire_count
  expect_poll "$label: Hyprland reloads the wired layer without config errors" '[]' hypr_reload_errors
}
# The core's lending record at a dotted field path. Core rows use it
# before the capability fixture row has run.
lent() { ipc shell lent | py_reply 'import json,sys; d=json.load(sys.stdin); v=d
for k in sys.argv[1].split("."): v=v.get(k) if isinstance(v, dict) else None
print(json.dumps(v))' "$1"; }

# After terminal_stand_in: the launcher state present, so the next request
# launches. The core probes when it starts, before any row wrote the
# stand-in, so a host without xdg-terminal-exec leaves the state missing;
# one request then answers launcher-missing, starts no launcher and probes
# again, now against the stand-in. LABEL leads each row's name.
terminal_ready() { # LABEL
  expect_poll "$1: the launcher probe has answered" false lent tui.probing
  if [[ "$(lent tui.launcher)" == '"missing"' ]]; then
    expect "$1: a request before the stand-in's probe answers launcher-missing" "refused: tui=core/doctor reason=launcher-missing" ipc shell openTui core/doctor
  fi
  expect_poll "$1: the launcher state is present" '"present"' lent tui.launcher
  expect_poll "$1: no probe is left running" false lent tui.probing
}
# `idle` once the core saw the last run of KEY end and holds no launch of
# it, so the next request for it is not refused busy.
key_idle() { ipc shell lent | python3 -c '
import json, sys
t, key = json.load(sys.stdin)["tui"], sys.argv[1]
r = t["runs"].get(key)
print("idle" if key not in t["pending"] and (r is None or r["running"] is None) else "busy")' "$1"; }

# expect_within LABEL READING WANT CEILING_MS CMD...: as expect_poll, but
# bounded by CEILING_MS of wall time from the call, for a state the core
# reports at the end of a chain whose ceiling was measured. CMD is polled
# every 0.2 s, the last wait cut to the time left, and the time from the
# call to the end of the first read that answers WANT is printed as
# latency_<READING>_ms, a reading that carries one poll interval and one
# CMD. A WANT read after the ceiling fails like none, and a traceback
# fails at once, as in expect_poll. Returns 0 either way, since a row runs
# under set -e.
expect_within() { # LABEL READING WANT CEILING_MS CMD...
  local label="$1" reading="$2" want="$3" ceiling_ms="$4" got="" start elapsed matched pause err="$sandbox/reader-$BASHPID.stderr"
  local smoke_check_owner="$BASHPID" smoke_check_kind=bounded-poll smoke_check_started="${EPOCHREALTIME/./}" smoke_check_read_started=""
  shift 4
  start="$(now_ms)"
  while :; do
    matched=false
    smoke_check_read_started="${EPOCHREALTIME/./}"
    if got="$("$@" 2>"$err")" && [[ $got == "$want" ]]; then matched=true; fi
    elapsed=$(( $(now_ms) - start ))
    reader_stderr "$label" "$err" || return 0
    if [[ $matched == true && $elapsed -le $ceiling_ms ]]; then
      printf '  latency_%s_ms=%d ceiling_ms=%d\n' "$reading" "$elapsed" "$ceiling_ms"
      ok "$label"
      return 0
    fi
    [[ $matched == false && $elapsed -lt $ceiling_ms ]] || break
    pause=$(( ceiling_ms - elapsed < 200 ? ceiling_ms - elapsed : 200 ))
    sleep "$((pause / 1000)).$(printf '%03d' $((pause % 1000)))"
  done
  if [[ $matched == true ]]; then
    printf '  latency_%s_ms=%d ceiling_ms=%d\n' "$reading" "$elapsed" "$ceiling_ms"
    fail "$label: got $want after $elapsed ms, past the ceiling of $ceiling_ms ms"
  else
    printf '  latency_%s_ms=over ceiling_ms=%d\n' "$reading" "$ceiling_ms"
    fail "$label: got $got want $want after $elapsed ms, ceiling $ceiling_ms ms"
  fi
}
# A run ends in the core through one chain: the presenter exits and moves
# its ended record into $rt_dir/vgshell/tui, the core's FolderListModel lists
# the new name, a FileView reads the file, and TuiRunner's runs move. The
# probe stamps the moment the core's lending record shows the key idle,
# idle as key_idle reads it (tuiIdleAt in scripts/smoke/Probe.qml).
# expect_run_end LABEL KEY reads that stamp through run_idle_at every
# 0.2 s and prints latency_run_end_ms, the core's idle stamp minus the time
# of the call. The poll only fetches the stamp, so a slow read adds nothing
# to the reading. Beside it the line prints the world's cpu_some_pct of
# the window from the call to the read, and as notes the host's
# cpu_some_pct, the 1-minute load at the read and its load_per_core. A
# reading past run_end_ceiling_ms is not measured when the world's
# pressure is above latency_pressure_limit, and fails at or below it. A
# key that a read begun after the ceiling still finds busy fails at once
# at or below the limit, printed as latency_run_end_ms=over; above it, the
# reads go on to the poll bound smoke_poll_tries gives, so a run that ends
# late while the world's processes wait is not measured and a run that
# never ends still fails, at any pressure. Both clocks are CLOCK_REALTIME
# milliseconds. A failure prints
# what the record directory holds for the key beside the core's view, so
# a run whose ended record is on disk while the core still reports it
# running reads as a listing the core missed, not a slow presenter.
# No row plants a world pressure for these branches; review holds them.
# The ceiling is twice the highest of 108 poll readings, 248 ms, from six
# runs of scripts/qml-smoke.sh on the owner's machine (host cachy, AMD
# Ryzen 9 9950X) on 2026-09-29 at host load 4 to 9. On the same host, the
# voice row's stage trace over 27 scripts/main-run.sh runs on main from
# 2026-10-09 to 2026-10-11 (VGS-1336) shows the core read the run ended 2
# to 87 ms after the presenter's end, median 3 ms, at cpu_some_pct 0.2 to
# 11.1, while the poll's readings were 48 to 559 ms. Those poll readings
# are no longer the reading. On the same host on 2026-10-22 (VGS-2002)
# the jarvis-setup and jarvis-input rows through nested-slot.sh read 0 to
# 99 ms at load_per_core 0.41 to 0.59 and host cpu_some_pct 0.0 to 10.9,
# while main batch 20261022T023613Z read 517 to 574 ms for the same checks
# at 1-minute load 46 to 67 half an hour before them.
run_end_ceiling_ms=500
run_idle_at() { ipc smoke tuiIdleAt "$1"; } # KEY
expect_run_end() { # LABEL KEY
  local label="$1" key="$2" start start_us host_start_us began got reading load per_core pressure host_pressure notes bound err="$sandbox/reader-$BASHPID.stderr"
  smoke_poll_tries 200
  bound=$((smoke_poll_n * 200))
  start="$(now_ms)"
  start_us="$(cpu_some_us)"
  host_start_us="$(host_cpu_some_us)"
  while :; do
    began="$(now_ms)"
    if ! got="$(run_idle_at "$key" 2>"$err")"; then got="a failed read${got:+: $got}"; fi
    reader_stderr "$label" "$err" || return 0
    load="$(load_average)"
    per_core="$(load_per_core "$load")"
    pressure="$(cpu_some_pct "$start_us" "$(cpu_some_us)" $(( $(now_ms) - start )))"
    host_pressure="$(cpu_some_pct "$host_start_us" "$(host_cpu_some_us)" $(( $(now_ms) - start )))"
    notes="cpu_some_pct=$pressure host_cpu_some_pct=$host_pressure load=${load:-unmeasured} load_per_core=$per_core"
    if [[ $got =~ ^[0-9]+$ ]]; then
      reading=$(( got > start ? got - start : 0 ))
      printf '  latency_run_end_ms=%d ceiling_ms=%d %s\n' "$reading" "$run_end_ceiling_ms" "$notes"
      if (( reading <= run_end_ceiling_ms )); then ok "$label"; return 0; fi
      if [[ $(latency_pressure_verdict "$reading" "$pressure" "$run_end_ceiling_ms") == unmeasured ]]; then
        # sandbox-shots.sh calls this outside a row; its run reports the
        # entry under its own name.
        not_measured "${smoke_row_name:-${0##*/}}" "run_end=${reading}ms-at-cpu_some_pct=$pressure-above-$latency_pressure_limit"
        return 0
      fi
      fail "$label: the core ended the run $reading ms after the call, past the ceiling of $run_end_ceiling_ms ms"
      run_end_records "$key"
      return 0
    fi
    if (( began - start > run_end_ceiling_ms )) &&
      { [[ $(latency_pressure_verdict 0 "$pressure" 0) != unmeasured ]] || (( began - start > bound )); }; then
      printf '  latency_run_end_ms=over ceiling_ms=%d %s\n' "$run_end_ceiling_ms" "$notes"
      fail "$label: got $got from a read begun $(( began - start )) ms after the call, past the ceiling of $run_end_ceiling_ms ms"
      run_end_records "$key"
      return 0
    fi
    sleep 0.2
  done
}
run_end_records() { # KEY
  local core
  if ! core="$(ipc shell lent)"; then
    printf '        the lending record is unreadable\n'
    return 0
  fi
  python3 -c '
import json, os, sys
key, folder, tui = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])["tui"]
stem = key.replace("/", "@")
files = sorted(n for n in os.listdir(folder) if n.startswith(stem + "@"))
slot = tui["runs"].get(key)
running = None if slot is None else slot["running"]
ended = None if slot is None or slot["ended"] is None else slot["ended"]["run"]
print("        records on disk: %s" % (", ".join(files) or "none"))
print("        core: pending=%s running=%s ended=%s" % (key in tui["pending"], running, ended))
if running is not None and "%s@%s.ended.json" % (stem, running) in files:
    print("        run %s has its ended record on disk while the core reports it running: the listing missed it" % running)
' "$1" "$rt_dir/vgshell/tui" "$core" || printf '        the record directory is unreadable: %s\n' "$rt_dir/vgshell/tui"
}

source "$repo/scripts/smoke/leaks.sh"
# smoke_row NAME [DIR]: source DIR/NAME.sh, DIR the rows directory by
# default, in this shell, since rows share state, and fail the row once
# when its output holds a Python traceback. A reader can raise outside
# every expect, in a helper or an unchecked pipe, and the traceback then
# sits in the log behind passing checks. The row's stdout and stderr go
# through one filter that prints each line at once, so a row that exits
# still shows its lines, and keeps them in $sandbox/rows/NAME.out. The
# harness does not wait for the filter to end: a process the row started
# can hold the pipe open. The last write of the row is an end marker; the
# filter counts the tracebacks before it into $sandbox/rows/NAME.result,
# never prints the marker, and passes every later line on until its input
# closes. The harness polls for that count, for smoke_row_drain_s at most.
# The locals carry a prefix, since the row runs in their scope.
# A command that fails where errexit holds ends the row, not the run:
# the row fails once with its status, and the harness goes on to its
# checks and the next row. errexit alone ends the whole run with every
# later row unreported, and an `||` after the source turns errexit off
# for every command in the row. So errtrace carries an ERR trap into the
# row's functions, and it acts only where errexit is on. Above
# smoke_row's frame it returns the failed status, one frame at a time up
# to the row's source, and a return from an ERR trap skips errexit's
# exit; in a subshell the return ends the subshell with that status, as
# errexit would; at smoke_row's frame it records the status and turns
# errexit off for the end marker (bash 5.3.20, measured with stub rows
# on 2026-10-17). A command substitution, which bash runs with errexit
# off, and a condition or `||` list, where neither errexit nor the trap
# fires, go on as before. An unbound variable under set -u reaches no
# ERR trap and ends this world; qml-smoke.sh resumes independent remaining
# rows in a fresh world. The ERR trap, errexit and errtrace in
# force before the row come back after it. A row that must undo its
# state when it ends early names the command in smoke_row_abandon, which
# runs only then, with the same failed-command trap and a fresh IPC timeout
# log. The first trap writes
# the command and source location, including when a subshell fails first.
# Before undo runs, the row ends its new child processes and their children
# through pidfds; pre-row children and the shell and device owners stay.
# The filter runs by exec: under an inherited ERR trap a
# process substitution keeps its shell, which holds the caller's output
# open while the filter waits for its input to close, and a row run in a
# command substitution then never returns.
# It runs in a session of its own (setsid execs it in place, as its caller
# leads no group), so a stop the fence hands the world's session
# (gpu-fence.sh's forward) leaves it to pass on the lines the teardown
# writes after the stop; a unit's stop ends it with the rest.
# rows/updates.sh holds the controls. A row prints
# `qml-smoke: row-secs row=NAME secs=<whole seconds> cpu_some_pct=<pct>
# host_cpu_some_pct=<pct> load1=<load>`, including harness steps. Its
# seconds and pressures cover its own span: a row run inside it, as
# jarvis-keys runs jarvis-bubble, prints its own line and leaves the outer
# row's. cpu_some_pct is the world's, host_cpu_some_pct the host's, and
# load1 the host 1-minute load at its end. The overseer uses the host
# readings to compare faults and slot holds (VGS-2062 design note § 6
# item 4; docs/architecture/validation.md § Faults).
# smoke_rows_ms, smoke_rows_cpu_us and smoke_rows_host_us total the own
# spans of the rows that have ended. A row's marks are its start values
# less those totals then, so at its end the rows that ended inside it,
# whose own spans sum to its nested span, drop out of its own. A row run
# in a subshell, as a control's plant, stays inside its caller's span.
smoke_rows_ms=0 smoke_rows_cpu_us=0 smoke_rows_host_us=0
# smoke_row_mark TOTAL VALUE: VALUE less TOTAL, or nothing for an unread
# VALUE.
smoke_row_mark() {
  [[ -z $2 ]] || echo "$(($2 - $1))"
}
smoke_row_drain_s=5
anr_row_boundary() { # PHASE ROW
  local report lines line owner="$BASHPID"
  if ! report="$(display_record_call anr-row "$1" "$2" "$owner")"; then
    row_class=operation fail "anr-dialog: row=$2 evidence=unavailable boundary=$1"
    return 0
  fi
  if ! lines="$(py_reply 'import json,sys
for incident in json.load(sys.stdin):
    print(json.dumps(incident, separators=(",", ":")))' <<<"$report")"; then
    row_class=operation fail "anr-dialog: row=$2 evidence=invalid boundary=$1"
    return 0
  fi
  while IFS= read -r line; do
    [[ -n $line ]] || continue
    row_class=behaviour fail "anr-dialog: row=$2 observation=$line"
  done <<<"$lines"
}
smoke_row_secs() { # NAME MARK_MS MARK_CPU_US MARK_HOST_US
  local own_ms cpu host own_cpu="" own_host="" load
  own_ms=$(( $(now_ms) - $2 - smoke_rows_ms ))
  cpu="$(cpu_some_us)" host="$(host_cpu_some_us)"
  [[ -z $3 || -z $cpu ]] || own_cpu=$((cpu - $3 - smoke_rows_cpu_us))
  [[ -z $4 || -z $host ]] || own_host=$((host - $4 - smoke_rows_host_us))
  load="$(load_average)"
  printf 'qml-smoke: row-secs row=%s secs=%s cpu_some_pct=%s host_cpu_some_pct=%s load1=%s\n' "$1" "$((own_ms / 1000))" \
    "$(cpu_some_pct "${own_cpu:+0}" "$own_cpu" "$own_ms")" "$(cpu_some_pct "${own_host:+0}" "$own_host" "$own_ms")" "${load:-unmeasured}"
  smoke_rows_ms=$((smoke_rows_ms + own_ms))
  smoke_rows_cpu_us=$((smoke_rows_cpu_us + ${own_cpu:-0}))
  smoke_rows_host_us=$((smoke_rows_host_us + ${own_host:-0}))
}
smoke_row() { # NAME [DIR]
  local smoke_row_name="$1" smoke_row_dir="${2:-$repo/scripts/smoke/rows}" smoke_row_marker smoke_row_count="" smoke_row_line
  local smoke_row_out="$sandbox/rows/$1.out" smoke_row_result="$sandbox/rows/$1.result" smoke_row_started smoke_row_cpu_started smoke_row_host_started
  smoke_hold_row begin "$1"
  smoke_row_started="$(smoke_row_mark "$smoke_rows_ms" "$(now_ms)")"
  smoke_row_cpu_started="$(smoke_row_mark "$smoke_rows_cpu_us" "$(cpu_some_us)")"
  smoke_row_host_started="$(smoke_row_mark "$smoke_rows_host_us" "$(host_cpu_some_us)")"
  local smoke_row_flags smoke_row_trap smoke_row_err=0 smoke_row_status=0 smoke_row_abandon=()
  local smoke_row_ipc_timeout_log="$sandbox/rows/$1.ipc-timeout.log"
  local ipc_timeout_log="$smoke_row_ipc_timeout_log"
  local devices_private_shim=""
  local smoke_row_children smoke_row_owner=$BASHPID smoke_row_child smoke_row_active_jobs smoke_row_source_status=0 smoke_row_abandon_status=0
  local smoke_row_fault="$sandbox/rows/$1.command" smoke_row_faults=() smoke_row_abandon_faults=()
  local smoke_row_command smoke_row_abandon_command smoke_row_top=false
  local smoke_check_previous="${EPOCHREALTIME/./}"
  local smoke_check_scope="$BASHPID:$smoke_check_previous" smoke_check_owner=""
  local smoke_row_failures="$failures" smoke_row_original_status=0 smoke_row_failed=false leak_end leak_verdicts="" smoke_row_crashed_report="" smoke_row_crash_expected=""
  smoke_row_marker="qml-smoke: row-end $1 $$ $SRANDOM"
  mkdir -p -- "$sandbox/rows"
  : >"$ipc_timeout_log"
  # Even a preflight refusal retains its incoming target. An unreadable
  # entry is terminal rather than becoming the next row's baseline.
  if ! leak_row_start; then
    row_class=operation fail "$smoke_row_name: restoration=entry-unreadable"
    exit 1
  fi
  anr_row_boundary begin "$smoke_row_name"
  if ! devices_check "$smoke_row_name"; then
    anr_row_boundary end "$smoke_row_name"
    leak_row_end "$smoke_row_name" "$smoke_row_dir"
    leak_row_restore "$smoke_row_name" "$smoke_row_dir" true 1
    smoke_row_secs "$smoke_row_name" "$smoke_row_started" "$smoke_row_cpu_started" "$smoke_row_host_started"
    smoke_hold_row end "$smoke_row_name"
    return 0
  fi
  # Every row starts with the pointer at rest, wherever the row before it
  # left it, so a scoped run and the full run start it alike. A row run
  # inside another row starts where that row left it, in both runs.
  [[ ${#leak_starts[@]} -gt 1 ]] || rest_pointer || fail "$smoke_row_name: the pointer is not put at rest before the row"
  # A row declares every error line it provokes and judges the shell log
  # from where the row before it stopped reading, so its verdict does not
  # depend on which rows ran before it. The first row reads the shell's
  # start first, under the list the harness holds. A row run inside another
  # keeps the outer row's list and window.
  if [[ ${#leak_starts[@]} -le 1 ]]; then
    smoke_row_top=true
    if [[ -z ${row_log_end_path-} && -n ${instance_log:-} ]]; then
      row_log_path=""
      # The sandbox's PipeWire may not answer yet when the shell connects.
      expected_errors+=('ERROR quickshell[.]service[.]pipewire[.]loop: Failed to connect pipewire context')
      check_unexpected_log "the shell's start" "$instance_log"
      row_log_end_path="$instance_log"
      row_log_end="$(stat -c %s -- "$instance_log" 2>/dev/null)" || row_log_end=0
    fi
    expected_errors=()
    row_log_path="${instance_log:-}"
    row_log_from=0
    if [[ -z $row_log_path ]]; then :
    elif [[ $row_log_path == "${row_log_end_path-}" ]]; then row_log_from="${row_log_end:-0}"
    else row_log_from="$(stat -c %s -- "$row_log_path" 2>/dev/null)" || row_log_from=0
    fi
  fi
  rm -f -- "$smoke_row_out" "$smoke_row_result" "$smoke_row_fault" "$smoke_row_fault.abandon"
  smoke_row_flags=$-
  smoke_row_trap="$(trap -p ERR)"
  set -E
  # A failed heredoc puts newlines in BASH_COMMAND. NUL keeps its source
  # and line separate, and %q below keeps the reported command on one line.
  trap "smoke_row_err=\$?; if [[ \$- == *e* ]]; then if [[ ! -e \$smoke_row_fault ]]; then printf '%s\\0' \"\$BASH_COMMAND\" \"\${BASH_SOURCE[0]}\" \"\$LINENO\" >\"\$smoke_row_fault\"; fi; if (( \${#FUNCNAME[@]} > ${#FUNCNAME[@]} )); then return \"\$smoke_row_err\"; fi; smoke_row_status=\$smoke_row_err; set +e; fi" ERR
  {
    # The output filter is already running here. Run-owned children stay
    # with their owners even when a row starts or restarts them.
    read -r smoke_row_children <"/proc/$smoke_row_owner/task/$smoke_row_owner/children" || :
    # The row reads no argument, as when qml-smoke.sh sourced it.
    set --
    source "$smoke_row_dir/$smoke_row_name.sh"
    smoke_hold_row unwind "$smoke_row_name"
    if [[ $smoke_row_status != 0 ]]; then
      smoke_row_source_status=$smoke_row_status
      mapfile -d '' -t smoke_row_faults <"$smoke_row_fault"
      printf -v smoke_row_command '%q' "${smoke_row_faults[0]}"
      if ! timeout "$stop_lock_wait_s" python3 - "$smoke_row_owner" "$smoke_row_children" "${shell_pid:-}" "${smoke_hold_shared:-}" "${devices_pid[@]}" <<'PY'
import os, signal, sys, time
owner = int(sys.argv[1])
kept = set(map(int, sys.argv[2].split())) | {int(p) for p in sys.argv[3:] if p}
# This reader can have a command-substitution shell above it. Neither is
# part of the row. pidfds prevent a dead child's pid from naming a new one.
pid = os.getpid()
while pid != owner:
    kept.add(pid)
    with open(f"/proc/{pid}/stat") as f:
        pid = int(f.read().rsplit(")", 1)[1].split()[1])
held = []
def stop_children(parent):
    try:
        with open(f"/proc/{parent}/task/{parent}/children") as f:
            children = list(map(int, f.read().split()))
    except FileNotFoundError:
        return
    for child in children:
        if child in kept:
            continue
        try:
            fd = os.pidfd_open(child)
        except ProcessLookupError:
            continue
        try:
            with open(f"/proc/{child}/stat") as f:
                stat = f.read().rsplit(")", 1)[1].split()
            if int(stat[1]) != parent:
                os.close(fd)
                continue
            with open(f"/proc/{child}/comm") as f:
                command = f.read().strip()
            if command in {"claude", "codex", "copilot", "pi"}:
                raise RuntimeError(f"row-child=agent pid={child} command={command}")
            signal.pidfd_send_signal(fd, signal.SIGSTOP)
            held.append(fd)
            while True:
                with open(f"/proc/{child}/stat") as f:
                    state = f.read().rsplit(")", 1)[1].split()[0]
                if state in {"T", "t", "Z", "X"}:
                    break
                time.sleep(0.01)
            stop_children(child)
        except (ProcessLookupError, FileNotFoundError):
            if fd not in held:
                os.close(fd)
try:
    stop_children(owner)
finally:
    # Stopped parents cannot fork or abandon a child while it is acquired.
    for fd in reversed(held):
        try:
            signal.pidfd_send_signal(fd, signal.SIGKILL)
        except ProcessLookupError:
            pass
        finally:
            os.close(fd)
PY
      then fail "$smoke_row_name: row-child cleanup failed"; fi
      # Reap only this row's jobs. The pre-row jobs and the run owners stay.
      smoke_row_active_jobs=" $(jobs -pr) $(jobs -ps) "
      smoke_row_active_jobs="${smoke_row_active_jobs//$'\n'/ }"
      for smoke_row_child in $(jobs -p); do
        case " $smoke_row_children ${shell_pid:-} ${smoke_hold_shared:-} ${devices_pid[*]} " in
          *" $smoke_row_child "*) ;;
          *)
            # Bash's Done state already acknowledges that job's exit.
            if [[ $smoke_row_active_jobs != *" $smoke_row_child "* ]]; then
              wait "$smoke_row_child" 2>/dev/null || :
              continue
            fi
            if display_record_call stop-process "$smoke_row_child" "$BASHPID" "$stop_lock_wait_s" >/dev/null; then
              wait "$smoke_row_child" 2>/dev/null || :
            else
              row_class=operation fail "$smoke_row_name: row-child=$smoke_row_child exit=unproved"
            fi ;;
        esac
      done
      if [[ ${#smoke_row_abandon[@]} -gt 0 ]]; then
        smoke_row_fault+=.abandon
        ipc_timeout_log="$sandbox/rows/$smoke_row_name.abandon.ipc-timeout.log"
        : >"$ipc_timeout_log"
        smoke_row_status=0
        set -e
        "${smoke_row_abandon[@]}"
        if [[ $smoke_row_status != 0 ]]; then
          mapfile -d '' -t smoke_row_abandon_faults <"$smoke_row_fault"
          printf -v smoke_row_abandon_command '%q' "${smoke_row_abandon_faults[0]}"
        fi
        smoke_row_abandon_status=$smoke_row_status
        smoke_row_status=$smoke_row_source_status
        set +e
        if ! ipc_timeout_check "$smoke_row_name: abandon" && [[ $smoke_row_abandon_status == 0 ]]; then
          smoke_row_abandon_status=124
        fi
        ipc_timeout_log="$smoke_row_ipc_timeout_log"
      fi
    fi
    printf '%s\n' "$smoke_row_marker"
  } > >(exec setsid awk -v marker="$smoke_row_marker" -v out="$smoke_row_out" -v result="$smoke_row_result" '
    $0 == marker && !ended { printf "%d\n", tracebacks > result; close(result); ended = 1; next }
    { print; fflush(); print > out; fflush(out) }
    !ended && index($0, "Traceback (most recent call last):") { tracebacks++ }
  ') 2>&1
  trap - ERR
  [[ -z $smoke_row_trap ]] || eval "$smoke_row_trap"
  [[ $smoke_row_flags == *E* ]] || set +E
  if [[ $smoke_row_flags == *e* ]]; then set -e; else set +e; fi
  for _ in $(seq 1 $((smoke_row_drain_s * 10))); do
    if [[ -f $smoke_row_result ]] && read -r smoke_row_count <"$smoke_row_result" && [[ $smoke_row_count =~ ^[0-9]+$ ]]; then break; fi
    smoke_row_count=""
    sleep 0.1
  done
  # After the drain, so the failure follows the row's own lines. Under a
  # held-mode reset it is an operation failure, never a reset the verdict
  # excuses: every check after the failed command is lost.
  [[ $smoke_row_status == 0 ]] || row_class=operation fail "$smoke_row_name: a command outside every check failed status=$smoke_row_status, command=[$smoke_row_command] at=${smoke_row_faults[1]}:${smoke_row_faults[2]}, and the row's later checks did not run"
  if [[ ${#smoke_row_abandon_faults[@]} -gt 0 ]]; then
    row_class=operation fail "$smoke_row_name: abandon failed status=$smoke_row_abandon_status command=[$smoke_row_abandon_command] at=${smoke_row_abandon_faults[1]}:${smoke_row_abandon_faults[2]}"
  fi
  if [[ -z $smoke_row_count ]]; then
    fail "$smoke_row_name: its output did not drain within ${smoke_row_drain_s}s: $smoke_row_out"
  elif [[ $smoke_row_count -gt 0 ]]; then
    fail "$smoke_row_name: its output holds $smoke_row_count Python traceback(s): $smoke_row_out"
  fi
  ipc_oversize_check "$smoke_row_name"
  # Every row, nested or not, fails on a crash its own boundary reads; the
  # full restore after that failure gives the next row a fresh shell and
  # closes the reporter.
  shell_crash_check "$sandbox/rows/$smoke_row_name.crashes" || true
  if [[ -n $smoke_row_crashed_report ]]; then
    while IFS= read -r smoke_row_line; do
      if [[ $smoke_row_line == crash=* ]]; then fail "$smoke_row_name: the shell crashed: $smoke_row_line"; else printf '%s\n' "$smoke_row_line"; fi
    done <"$smoke_row_crashed_report"
  fi
  sink_check
  [[ $smoke_row_top != true ]] || row_log_check "$smoke_row_name"
  leak_row_end "$smoke_row_name" "$smoke_row_dir"
  # Judge the original leak state before removing this harness-owned dialog.
  anr_row_boundary end "$smoke_row_name"
  ipc_timeout_check "$smoke_row_name" || true
  if (( failures > smoke_row_failures )) || [[ $smoke_row_source_status != 0 || $smoke_row_abandon_status != 0 ]]; then
    smoke_row_failed=true
    smoke_row_original_status="${smoke_row_source_status:-0}"
    [[ $smoke_row_original_status != 0 ]] || smoke_row_original_status=1
  fi
  leak_row_restore "$smoke_row_name" "$smoke_row_dir" "$smoke_row_failed" "$smoke_row_original_status"
  [[ $smoke_row_top != true ]] || row_log_tail "$smoke_row_name"
  smoke_row_secs "$smoke_row_name" "$smoke_row_started" "$smoke_row_cpu_started" "$smoke_row_host_started"
  smoke_hold_row end "$smoke_row_name"
  # A failed restoration leaves no valid starting world for a later row.
  [[ $smoke_row_abandon_status == 0 ]] || exit "$smoke_row_source_status"
}

# What rows read whichever rows the run holds, set once the first shell is
# up: the first monitor's size and the bar's reserved height, which the
# pointer helpers pass on (a row that changes the monitor reads them
# again), and the bar's screen. The bar's exclusive zone reaches the
# compositor after its surface maps, so the reading polls for it every
# 0.2 s for at most 10 s, as rows/bar.sh does, and keeps the last reading.
# The stand-in terminal goes on the shell's PATH before any row, so a row
# that opens a TUI reaches no host terminal whichever rows ran before it.
if [[ ${harness_scene_only:-false} != true ]]; then
  for _ in $(seq 1 50); do
    read -r mon_w mon_h bar_reserved < <(monitor_size)
    if [[ $bar_reserved -gt 0 ]]; then break; fi
    sleep 0.2
  done
  screen_name="$(bar_key | sed 's/^bar://')"
  terminal_stand_in
fi
