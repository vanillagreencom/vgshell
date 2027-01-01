# Bringing a window into view: the compositor capability's `reveal`
# (shell/Core/Compositor.qml, shell/Core/Dispatch.js), driven through the
# fixture's `reveal` handle on windows of the toplevel helper: one on
# another workspace, the one focused last seen from an empty workspace,
# one in a hidden special workspace, one under another window's
# fullscreen, one in a background group tab, one on a second monitor, one
# of several windows of one application, and an application that raises
# its own window while the reveal waits for it. Each case starts from the
# other window focused on workspace 1, or from the empty workspace, and
# first reads its target out of view, so `in view` cannot pass on the
# state before the reveal. Hyprland v0.56.2's focus dispatcher already
# shows the workspace, the special workspace, the group tab and the
# monitor of the window it focuses, and ends a fullscreen over it, so the
# old path, that
# dispatcher alone on the first window of the application, fails only
# where the reveal decides something: whether the window already shows,
# which of several windows, and whether to move at all when the
# application moved first. Those three cases carry the old path or the old
# rule as their control. The row also reads what a move to a hidden special
# workspace and back does to a grouped, a pinned and a fullscreen window,
# each step printed as an `away step=` line. The row ends with its windows closed, its monitor
# removed and workspace 1 focused.
set -euo pipefail
leak_plugin_setup acme.probe true || { fail "compositor-reveal: fixture precondition failed"; return 1; }
expect_poll "the shared fixture is built before its dependent reads" True record_exists acme.probe
reveal_keep="$(mktemp -d "$sandbox/reveal-shim.XXXXXX")"
cp -a -- "$shim/hyprctl" "$reveal_keep/hyprctl"
for reveal_shim in hyprctl.focus-close hyprctl.next; do
  if [[ -e $shim/$reveal_shim || -L $shim/$reveal_shim ]]; then
    fail "compositor-reveal: stand-in path is already occupied: $reveal_shim"
    return 1
  fi
done
reveal_focus_active=false
reveal_restore_shim() {
  [[ $reveal_focus_active == true ]] || return 0
  cp -a -- "$reveal_keep/hyprctl" "$reveal_keep/hyprctl.next" || return
  mv -T -- "$reveal_keep/hyprctl.next" "$shim/hyprctl" || return
  rm -f -- "${shim:?}/hyprctl.focus-close" "$shim/hyprctl.next" || return
  reveal_focus_active=false
}
smoke_row_abandon=(reveal_restore_shim)
reveal_events="$sandbox/reveal-events.log"
# Every line of Hyprland's event socket, as it arrives.
spawn "$reveal_events" python3 -u -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
buf = b""
while True:
    data = s.recv(4096)
    if not data: break
    buf += data
    while b"\n" in buf:
        line, buf = buf.split(b"\n", 1)
        print(line.decode(errors="replace"), flush=True)
' "$rt_dir/hypr/$signature/.socket2.sock"
reveal_events_pid="$spawn_pid"
event_lines() { wc -l <"$reveal_events"; }
# How many workspace switches Hyprland reported after line N of the log.
switches_since() { tail -n "+$(($1 + 1))" -- "$reveal_events" | grep -c '^workspacev2>>' || true; }
# in_view ADDRESS: `shown` when ADDRESS is the active window, drawn (a
# background group tab is not) and on a workspace its monitor shows, a
# special one or a regular one no special workspace covers; else what
# differs.
in_view() {
  local clients monitors active
  clients="$(hypr -j clients)" && monitors="$(hypr -j monitors)" && active="$(hypr -j activewindow)" || return 1
  python3 -c '
import json, sys
clients, monitors, active = (json.loads(a) for a in sys.argv[1:4])
c = next((c for c in clients if c["address"] == sys.argv[4]), None)
if c is None: print("absent"); sys.exit()
ws = c["workspace"]["name"]
if ws.startswith("special:"): shown = any(m["specialWorkspace"]["name"] == ws for m in monitors)
# 0.57.0 omits an empty special workspace id: scripts/fixtures/capture/hyprland-workspaces.json.
else: shown = any(m["activeWorkspace"]["id"] == c["workspace"]["id"] and not m["specialWorkspace"]["name"] for m in monitors)
problems = [k for k, bad in (("inactive", active.get("address") != c["address"]), ("undrawn", not c["visible"]), ("workspace-hidden", not shown)) if bad]
print("shown" if not problems else " ".join(problems))' "$clients" "$monitors" "$active" "$1"
}
# `out` for a window in_view does not read as shown, else `shown`.
out_of_view() { local v; v="$(in_view "$1")" || return 1; if [[ $v == shown ]]; then echo shown; else echo out; fi; }
# Whether Hyprland draws the window: False for a background group tab.
window_drawn() { hypr -j clients | py_reply 'import json,sys; print(next(c["visible"] for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$1"; }
reveal_other() {
  expect "the other window takes the focus before the $1 case" ok hypr dispatch "hl.dsp.focus({ window = \"address:$reveal_other_window\" })"
  expect_poll "the other window has the focus before the $1 case" '["smoke.other", "Other window"]' active_window
}
# open_reveal NAME: a toplevel helper of class smoke.reveal titled NAME;
# its pid and address are left in reveal_pid and reveal_window.
open_reveal() {
  open_toplevel "$sandbox/toplevel-reveal-$1.log" smoke.reveal "$1" || return 1
  reveal_pid="$toplevel_pid"
  reveal_window="$(toplevel_address "$reveal_pid")" && [[ $reveal_window == 0x* ]]
}
move_to() { hypr dispatch "hl.dsp.window.move({ workspace = \"$2\", window = \"address:$1\", follow = false })"; }

if open_other "$sandbox/toplevel-reveal-other.log"; then
  reveal_other_window="$(other_address)"

  # Another workspace, with the wait for the application, which raises
  # nothing, so the shell reveals once the wait ends.
  if open_reveal elsewhere; then
    expect "the window moves to workspace 3" ok move_to "$reveal_window" 3
    reveal_other "other-workspace"
    expect "a window on another workspace starts out of view" out out_of_view "$reveal_window"
    expect "the reveal of a window on another workspace is accepted" ok probe reveal "$reveal_window sender"
    expect_poll "the reveal shows the other workspace and focuses the window" shown in_view "$reveal_window"
    expect_log "the reveal waited for the application, then focused the window itself" 1 "compositor: reveal=shell address=$reveal_window"
    close_toplevel "$reveal_pid" "the other-workspace window's helper exits 0 on SIGTERM"
  else
    fail "the other-workspace window maps"
  fi

  # The window focused last, from an empty workspace: no window has the
  # focus there, yet Hyprland's focus history still ranks that window first
  # (focusHistoryID 0). The control reads the old rule, which took position
  # 0 for the focus and moved nothing, off the same clients list.
  if open_reveal last; then
    expect "the window is focused" ok hypr dispatch "hl.dsp.focus({ window = \"address:$reveal_window\" })"
    expect_poll "the window has the focus" '["smoke.reveal", "last"]' active_window
    expect "the compositor switches to an empty workspace" ok hypr dispatch 'hl.dsp.focus({ workspace = "6" })'
    expect_poll "no window has the focus on the empty workspace" '[]' active_window
    expect "the window focused last starts out of view" out out_of_view "$reveal_window"
    history_first() { hypr -j clients | py_reply 'import json,sys; print(next(c["focusHistoryID"] for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$1"; }
    expect "control: the old rule would have read the window as focused and moved nothing" 0 history_first "$reveal_window"
    expect "the reveal of the window focused last is accepted" ok probe reveal "$reveal_window"
    expect_poll "the reveal shows its workspace and focuses it" shown in_view "$reveal_window"
    expect_log "the reveal focused it rather than reading it as shown" 1 "compositor: reveal=shell address=$reveal_window"
    close_toplevel "$reveal_pid" "the last-focused window's helper exits 0 on SIGTERM"
  else
    fail "the last-focused window maps"
  fi

  # A hidden special workspace.
  if open_reveal scratch; then
    expect "the window moves to a special workspace" ok move_to "$reveal_window" special:reveal
    reveal_other "special-workspace"
    expect "a window in a hidden special workspace starts out of view" out out_of_view "$reveal_window"
    expect "the reveal of a window in a special workspace is accepted" ok probe reveal "$reveal_window"
    expect_poll "the reveal shows the special workspace and focuses the window" shown in_view "$reveal_window"
    close_toplevel "$reveal_pid" "the special-workspace window's helper exits 0 on SIGTERM"
  else
    fail "the special-workspace window maps"
  fi

  # A window under another window's fullscreen on another workspace: the
  # focus ends the fullscreen (misc:on_focus_under_fullscreen, 2 by
  # default), so the window shows.
  if open_reveal full && full_pid="$reveal_pid" && full="$reveal_window" && open_reveal under; then
    under_pid="$reveal_pid"
    under="$reveal_window"
    expect "the fullscreen window moves to workspace 3" ok move_to "$full" 3
    expect "the window under it moves to workspace 3" ok move_to "$under" 3
    expect "the first window is focused on workspace 3" ok hypr dispatch "hl.dsp.focus({ window = \"address:$full\" })"
    expect "the first window goes fullscreen" ok hypr dispatch "hl.dsp.window.fullscreen({ window = \"address:$full\" })"
    fullscreen_of() { hypr -j clients | py_reply 'import json,sys; print(next(c["fullscreen"] for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$1"; }
    expect_poll "the first window is fullscreen" 2 fullscreen_of "$full"
    reveal_other "under-fullscreen"
    expect "a window under a fullscreen one elsewhere starts out of view" out out_of_view "$under"
    expect "the reveal of a window under a fullscreen one is accepted" ok probe reveal "$under"
    expect_poll "the reveal shows the workspace and focuses the window" shown in_view "$under"
    expect_poll "the fullscreen ended" 0 fullscreen_of "$full"
    close_toplevel "$under_pid" "the window under the fullscreen one exits 0 on SIGTERM"
    close_toplevel "$full_pid" "the fullscreen window's helper exits 0 on SIGTERM"
  else
    fail "the fullscreen windows map"
  fi

  # A background group tab: the first window becomes a group while it has
  # the focus, and the second opens into it (group:auto_group, on by
  # default), as its current tab, so the first is the hidden one.
  if open_reveal tab-one && tab_one_pid="$reveal_pid" && tab_one="$reveal_window" &&
    expect "the first window becomes a group" ok hypr dispatch "hl.dsp.group.toggle({ window = \"address:$tab_one\" })" &&
    open_reveal tab-two; then
    tab_two_pid="$reveal_pid"
    tab_two="$reveal_window"
    grouped() { hypr -j clients | py_reply 'import json,sys; print(next(len(c["grouped"]) for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$tab_one"; }
    expect_poll "the group holds both windows" 2 grouped
    expect "the second window is the group's current tab" ok hypr dispatch "hl.dsp.focus({ window = \"address:$tab_two\" })"
    reveal_other "group-tab"
    expect "a background group tab starts out of view" out out_of_view "$tab_one"
    expect "a background group tab is not drawn" False window_drawn "$tab_one"
    expect "the reveal of a background group tab is accepted" ok probe reveal "$tab_one"
    expect_poll "the reveal makes the tab current and focuses it" shown in_view "$tab_one"
    close_toplevel "$tab_two_pid" "the second tab's helper exits 0 on SIGTERM"
    close_toplevel "$tab_one_pid" "the first tab's helper exits 0 on SIGTERM"
  else
    fail "the group-tab windows map"
  fi

  # What a move to a hidden special workspace and back to the workspace in
  # front does to a grouped, a pinned and a fullscreen window, through the
  # capability's moveWindowToWorkspace. Hyprland 0.57.2
  # (CGlobalWindowController::moveWindowToWorkspace) moves a group whole,
  # sets a fullscreen again after the move, and leaves a pinned window
  # where it is while the request still answers ok.
  away=special:vgs-away
  # away_state ADDRESS: `hidden` on the special workspace while no monitor
  # shows it, `front` on its monitor's own workspace, else the workspace's
  # name; then the group's size, pinned and fullscreen.
  away_state() {
    local clients monitors
    clients="$(hypr -j clients)" && monitors="$(hypr -j monitors)" || return 1
    python3 -c '
import json, sys
clients, monitors = json.loads(sys.argv[1]), json.loads(sys.argv[2])
c = next((c for c in clients if c["address"] == sys.argv[3]), None)
if c is None: print("absent"); sys.exit()
name = c["workspace"]["name"]
where = name
if name == sys.argv[4] and not any(m["specialWorkspace"]["name"] == name for m in monitors): where = "hidden"
elif any(m["id"] == c["monitor"] and m["activeWorkspace"]["name"] == name for m in monitors): where = "front"
print("%s group=%d pinned=%s fullscreen=%d" % (where, len(c["grouped"]), c["pinned"], c["fullscreen"]))' "$clients" "$monitors" "$1" "$away"
  }
  # away_note STEP ADDRESS: the window's whole placement, for the log.
  away_note() {
    local state box
    state="$(away_state "$2")" && box="$(hypr -j clients | py_reply 'import json,sys; print(next(("at=%s size=%s floating=%s" % (c["at"], c["size"], c["floating"]) for c in json.load(sys.stdin) if c["address"] == sys.argv[1]), "absent"))' "$2")" || { fail "the $1 placement is readable"; return 0; }
    printf '  away step=%s %s %s active=%s\n' "$1" "$state" "$box" "$(active_window)"
  }
  # away_queue_done WORKSPACE LABEL: the capability's requests run in order,
  # so the workspace switch shows only once the move before it was judged.
  away_queue_done() {
    expect "the workspace $1 request follows $2" ok probe dispatch "focusWorkspace $1"
    expect_poll "workspace $1 is in front after $2" "$1" active_ws
  }
  if open_reveal away-group-one && away_one_pid="$reveal_pid" && away_one="$reveal_window" &&
    expect "the away group forms" ok hypr dispatch "hl.dsp.group.toggle({ window = \"address:$away_one\" })" &&
    open_reveal away-group-two; then
    away_two_pid="$reveal_pid"
    away_two="$reveal_window"
    expect_poll "the away group holds both windows" "front group=2 pinned=False fullscreen=0" away_state "$away_two"
    away_note group-before "$away_two"
    expect "the grouped window's move away is accepted" ok probe dispatch "moveWindowToWorkspace $away_two $away"
    expect_poll "the grouped window is hidden, still grouped" "hidden group=2 pinned=False fullscreen=0" away_state "$away_two"
    expect "its group's other window went with it" "hidden group=2 pinned=False fullscreen=0" away_state "$away_one"
    away_note group-hidden "$away_two"
    away_queue_done 4 "the group's move away"
    expect "the grouped window's move back is accepted" ok probe dispatch "moveWindowToWorkspace $away_two 4"
    expect_poll "the grouped window is on the workspace in front, still grouped" "front group=2 pinned=False fullscreen=0" away_state "$away_two"
    expect "its group's other window came back with it" "front group=2 pinned=False fullscreen=0" away_state "$away_one"
    away_note group-back "$away_two"
    close_toplevel "$away_two_pid" "the away group's second helper exits 0 on SIGTERM"
    close_toplevel "$away_one_pid" "the away group's first helper exits 0 on SIGTERM"
  else
    fail "the away group maps"
  fi
  away_queue_done 1 "the away group"

  if open_reveal away-pinned; then
    away_pid="$reveal_pid"
    away_window="$reveal_window"
    expect "the pinned window floats first" ok hypr dispatch "hl.dsp.window.float({ action = \"enable\", window = \"address:$away_window\" })"
    expect "the window is pinned" ok hypr dispatch "hl.dsp.window.pin({ action = \"enable\", window = \"address:$away_window\" })"
    expect_poll "the window reads pinned" "front group=0 pinned=True fullscreen=0" away_state "$away_window"
    away_note pinned-before "$away_window"
    expect "the pinned window's move away is accepted" ok probe dispatch "moveWindowToWorkspace $away_window $away"
    away_queue_done 4 "the pinned window's move away"
    expect "the pinned window did not hide" "front group=0 pinned=True fullscreen=0" away_state "$away_window"
    away_note pinned-stays "$away_window"
    expect "the window is unpinned" ok hypr dispatch "hl.dsp.window.pin({ action = \"disable\", window = \"address:$away_window\" })"
    expect "the unpinned window's move away is accepted" ok probe dispatch "moveWindowToWorkspace $away_window $away"
    expect_poll "the unpinned window hides" "hidden group=0 pinned=False fullscreen=0" away_state "$away_window"
    expect "the unpinned window's move back is accepted" ok probe dispatch "moveWindowToWorkspace $away_window 4"
    expect_poll "the unpinned window is on the workspace in front" "front group=0 pinned=False fullscreen=0" away_state "$away_window"
    away_note unpinned-back "$away_window"
    close_toplevel "$away_pid" "the away pinned window's helper exits 0 on SIGTERM"
  else
    fail "the away pinned window maps"
  fi
  away_queue_done 1 "the pinned window"

  if open_reveal away-full; then
    away_pid="$reveal_pid"
    away_window="$reveal_window"
    expect "the away window goes fullscreen" ok hypr dispatch "hl.dsp.window.fullscreen({ window = \"address:$away_window\" })"
    expect_poll "the away window reads fullscreen" "front group=0 pinned=False fullscreen=2" away_state "$away_window"
    away_note full-before "$away_window"
    expect "the fullscreen window's move away is accepted" ok probe dispatch "moveWindowToWorkspace $away_window $away"
    expect_poll "the fullscreen window is hidden, still fullscreen" "hidden group=0 pinned=False fullscreen=2" away_state "$away_window"
    away_note full-hidden "$away_window"
    away_queue_done 4 "the fullscreen window's move away"
    expect "the fullscreen window's move back is accepted" ok probe dispatch "moveWindowToWorkspace $away_window 4"
    expect_poll "the fullscreen window is on the workspace in front, still fullscreen" "front group=0 pinned=False fullscreen=2" away_state "$away_window"
    away_note full-back "$away_window"
    close_toplevel "$away_pid" "the away fullscreen window's helper exits 0 on SIGTERM"
  else
    fail "the away fullscreen window maps"
  fi
  away_queue_done 1 "the fullscreen window"

  # A second monitor: the reveal must focus the window and show its
  # workspace on that monitor.
  reveal_output=SMOKE-REVEAL
  expect "the nested compositor adds a monitor for the reveal rows" ok create_output "$reveal_output"
  if open_reveal far; then
    expect "the window moves to the second monitor" ok hypr dispatch "hl.dsp.window.move({ monitor = \"$reveal_output\", window = \"address:$reveal_window\", follow = false })"
    on_monitor() { hypr -j clients | py_reply 'import json,sys; print(next(c["monitor"] for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$reveal_window"; }
    expect_poll "the window is on the second monitor" 1 on_monitor
    reveal_other "second-monitor"
    expect "a window on the second monitor starts out of the focus" out out_of_view "$reveal_window"
    expect "the reveal of a window on the second monitor is accepted" ok probe reveal "$reveal_window"
    expect_poll "the reveal focuses the window on its monitor's shown workspace" shown in_view "$reveal_window"
    expect "the second-screen window moves to the minimized workspace" ok move_to "$reveal_window" "$away"
    expect_poll "the second-screen window hides" "hidden group=0 pinned=False fullscreen=0" away_state "$reveal_window"
    reveal_other "minimized on the second monitor"
    expect "bring back follows the focused monitor" ok probe reveal "$reveal_window"
    expect_poll "the window returns to the first monitor" 0 on_monitor
    expect_poll "the restored window is in view" shown in_view "$reveal_window"
    expect "the window moves away again" ok move_to "$reveal_window" "$away"
    expect_poll "the window hides again" "hidden group=0 pinned=False fullscreen=0" away_state "$reveal_window"
    reveal_other "direct focus of a minimized window"
    expect "the shell accepts direct focus" pending ipc shell focusWindow "$reveal_window"
    expect_poll "direct focus confirms the returned window" ok ipc shell focusWindow "$reveal_window"
    expect_poll "direct focus returns the window to the workspace in front" "front group=0 pinned=False fullscreen=0" away_state "$reveal_window"
    expect "the window moves away for a self-raise" ok move_to "$reveal_window" "$away"
    expect_poll "the window is hidden before it raises itself" "hidden group=0 pinned=False fullscreen=0" away_state "$reveal_window"
    reveal_other "minimized self-raise"
    expect "a reveal waits for the minimized sender" ok probe reveal "$reveal_window sender"
    expect "the sender opens the hidden workspace" ok hypr dispatch "hl.dsp.focus({ window = \"address:$reveal_window\" })"
    expect_poll "the sender is back on the workspace in front" "front group=0 pinned=False fullscreen=0" away_state "$reveal_window"
    expect_poll "the sender has focus with the special workspace closed" shown in_view "$reveal_window"
    close_toplevel "$reveal_pid" "the second-monitor window's helper exits 0 on SIGTERM"
  else
    fail "the second-monitor window maps"
  fi
  expect "the nested compositor removes the reveal monitor" ok hypr output remove "$reveal_output"

  # Several windows of one application: the one focused last, not the
  # first named. The control is the old path, the focus dispatcher on the
  # first window, which leaves the window focused last out of view.
  if open_reveal many-one && many_one_pid="$reveal_pid" && many_one="$reveal_window" && open_reveal many-two; then
    many_two_pid="$reveal_pid"
    many_two="$reveal_window"
    expect "the first window moves to workspace 3" ok move_to "$many_one" 3
    expect "the second window moves to workspace 4" ok move_to "$many_two" 4
    expect "the second window is focused" ok hypr dispatch "hl.dsp.focus({ window = \"address:$many_two\" })"
    expect "then the first window, the one focused last" ok hypr dispatch "hl.dsp.focus({ window = \"address:$many_one\" })"
    reveal_other "several-windows"
    expect "the reveal of the application's windows, the other named first, is accepted" ok probe reveal "$many_two,$many_one"
    expect_poll "the reveal shows the window focused last" shown in_view "$many_one"
    reveal_other "several-windows control"
    expect "control: the old path focuses the first window named" ok probe dispatch "focusWindow $many_two"
    expect_poll "control: the old path shows the first window named" shown in_view "$many_two"
    expect "control: the old path leaves the window focused last out of view" out out_of_view "$many_one"
    close_toplevel "$many_two_pid" "the second of several windows' helper exits 0 on SIGTERM"
    close_toplevel "$many_one_pid" "the first of several windows' helper exits 0 on SIGTERM"
  else
    fail "the several windows map"
  fi

  # An application that raises its own window while the reveal waits for
  # it: the view switches once, to that window, and the shell moves
  # nothing. The window the user focused last is the other one, on
  # another workspace, so a reveal that did not wait would switch there
  # first. The control is the old path, which does not wait: the focus
  # dispatcher, then the application's raise, switch twice.
  if open_reveal raised && raised_pid="$reveal_pid" && raised="$reveal_window" && open_reveal recent; then
    recent_pid="$reveal_pid"
    recent="$reveal_window"
    expect "the window the application raises moves to workspace 3" ok move_to "$raised" 3
    expect "the window focused last moves to workspace 4" ok move_to "$recent" 4
    expect "the window focused last is focused" ok hypr dispatch "hl.dsp.focus({ window = \"address:$recent\" })"
    reveal_other "self-raise"
    before="$(event_lines)"
    expect "a reveal awaiting the application is accepted" ok probe reveal "$raised,$recent sender"
    expect "the application raises its own window" ok hypr dispatch "hl.dsp.focus({ window = \"address:$raised\" })"
    expect_poll "the application's own window is in view" shown in_view "$raised"
    expect_log "the reveal ended on the application's own focus" 1 "compositor: reveal=sender address=$raised"
    expect "the view switched once" 1 switches_since "$before"
    reveal_other "self-raise control"
    before="$(event_lines)"
    expect "control: the old path focuses the window focused last" ok probe dispatch "focusWindow $recent"
    expect_poll "control: the old path shows the window focused last" shown in_view "$recent"
    expect "control: the application raises its own window" ok hypr dispatch "hl.dsp.focus({ window = \"address:$raised\" })"
    expect_poll "control: the application's own window ends in view" shown in_view "$raised"
    expect_poll "control: the old path switched twice" 2 switches_since "$before"
    close_toplevel "$recent_pid" "the recently focused window's helper exits 0 on SIGTERM"
    close_toplevel "$raised_pid" "the self-raising window's helper exits 0 on SIGTERM"
  else
    fail "the self-raise windows map"
  fi

  # The client snapshot sees a mapped target. The transport barrier holds
  # only its subsequent focus, so closing the helper proves the address
  # became stale after stateRead selected it. Removing the guard from that
  # request must produce the original error; the shipped request must not.
  for focus_mode in guarded unguarded; do
    if open_reveal "close-$focus_mode"; then
      focus_race_pid="$reveal_pid"
      focus_race_address="$reveal_window"
      reveal_other "close-$focus_mode"
      focus_gate="$sandbox/focus-$focus_mode"
      mkfifo "$focus_gate.release"
      reveal_focus_active=true
      cat >"$shim/hyprctl.focus-close" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ \${1:-} == dispatch && \${2:-} == *'address:$focus_race_address'* ]]; then
  exec 3<>"$focus_gate.release"
  printf '%s\n' "\$2" >"$focus_gate.request"
  read -r -t 30 release <&3
  if [[ $focus_mode == unguarded ]]; then
    set -- dispatch 'hl.dsp.focus({ window = "address:$focus_race_address" })'
  fi
fi
exec "$hyprctl_bin" "\$@"
EOF
      chmod 755 "$shim/hyprctl.focus-close"
      shim_hyprctl focus-close
      expect "the $focus_mode reveal starts from a live target" ok probe reveal "$focus_race_address"
      focus_request_seen() { [[ -s $focus_gate.request ]] && echo held || echo pending; }
      expect_poll "the $focus_mode focus waits after the clients snapshot" held focus_request_seen
      # expect_poll records a failure without returning it. A state-read
      # failure can end the reveal before it starts the focus child.
      if [[ ! -s $focus_gate.request ]]; then
        shim_hyprctl real
        close_toplevel "$focus_race_pid" "the $focus_mode target closes after the missing request"
        continue
      fi
      close_toplevel "$focus_race_pid" "the $focus_mode target closes before focus"
      expect_poll "the $focus_mode address has left Hyprland's clients" absent in_view "$focus_race_address"
      # The child's timed read can end before this release. Neither the
      # FIFO open nor the write may wait when its reader has gone.
      if ! python3 - "$focus_gate.release" <<'PY'
import os, sys
try:
    fd = os.open(sys.argv[1], os.O_WRONLY | os.O_NONBLOCK)
    try:
        os.write(fd, b"release\n")
    finally:
        os.close(fd)
except OSError:
    sys.exit(1)
PY
      then
        fail "the $focus_mode focus release has no waiting reader"
        shim_hyprctl real
        continue
      fi
      shim_hyprctl real
      # The queue starts the next request only after it judged the held
      # focus's reply. A distinct workspace proves that completion.
      expect "the completion request follows the $focus_mode focus" ok probe dispatch 'focusWorkspace 6'
      expect_poll "the $focus_mode focus finishes before its log is read" 6 active_ws
      focus_pattern="ERROR qml: compositor: request .*address:$focus_race_address.* answered "
      if [[ $focus_mode == guarded ]]; then
        expect "a window closed after the snapshot logs no focus error" 0 log_lines "$focus_pattern"
      else
        expected_errors+=("$focus_pattern")
        expect_log "control: removing the guard logs the stale-address failure" 1 "$focus_pattern"
        expect "control: the stale focus logs exactly one reply error" 1 log_lines "$focus_pattern"
      fi
    else
      fail "the $focus_mode close-control window maps"
    fi
  done

  # No close occurs in this control. A direct request for an address that
  # never existed still reaches the compositor's refusal and logs it.
  focus_unknown=0x0
  expect "the must-fail address is absent before the focus" absent in_view "$focus_unknown"
  expected_errors+=("ERROR qml: compositor: request .*address:$focus_unknown.* answered ")
  expect "the unknown direct focus reaches the queue" ok probe dispatch "focusWindow $focus_unknown"
  expect_log "an unknown address with no close still logs an error" 1 "ERROR qml: compositor: request .*address:$focus_unknown.* answered "

  # A live target's other dispatcher failure must pass through the guarded
  # callback. Hyprland returns hl.dispatch's failure value to the caller.
  if open_reveal refused; then
    focus_refused_pid="$reveal_pid"
    focus_refused_address="$reveal_window"
    reveal_other "other-focus-failure"
    expect "the nested focus control installs a failing dispatcher" ok hypr eval "hl.__vgs_focus_control_saved = hl.dsp.focus; hl.dsp.focus = function(a) if a.window == \"address:$focus_refused_address\" then return function() error(\"vgs-focus-control\") end end return hl.__vgs_focus_control_saved(a) end"
    expected_errors+=("ERROR qml: compositor: request .*address:$focus_refused_address.* answered .*vgs-focus-control")
    # A Lua error exits hyprctl 7, which the queue logs beside the reply; a
    # missing window is a warning that exits 0 (Hyprland v0.56.2).
    expected_errors+=("ERROR qml: compositor: hyprctl exited 7 for .*address:$focus_refused_address")
    expect "the live target's failing reveal reaches the queue" ok probe reveal "$focus_refused_address"
    expect_log "a failure other than window closure still logs an error" 1 "ERROR qml: compositor: request .*address:$focus_refused_address.* answered .*vgs-focus-control"
    expect_log "that failure logs its exit status" 1 "ERROR qml: compositor: hyprctl exited 7 for .*address:$focus_refused_address"
    expect "that failure logs its exit status exactly once" 1 log_lines "ERROR qml: compositor: hyprctl exited 7 for .*address:$focus_refused_address"
    expect "the nested focus dispatcher is restored" ok hypr eval 'hl.dsp.focus = hl.__vgs_focus_control_saved; hl.__vgs_focus_control_saved = nil'
    close_toplevel "$focus_refused_pid" "the other-failure control window closes"
  else
    fail "the other-failure control window maps"
  fi
  reveal_restore_shim

  close_other "the reveal rows' other window exits 0 on SIGTERM"
else
  fail "the reveal rows' other window maps"
fi
expect "workspace 1 is focused after the reveal rows" ok probe dispatch "focusWorkspace 1"
expect_poll "the compositor is on workspace 1 after the reveal rows" 1 active_ws
# A row that checks the shell log later (launcher, diagnostics) reads this
# shell's whole log when no row between them restarts the shell, so a line
# this row provokes and does not expect is reported here, in its own row.
check_unexpected_log "reveal shell log" "$instance_log"
kill -TERM -- "$reveal_events_pid" 2>/dev/null || true
smoke_row_abandon=()
