# Sourced by scripts/sandbox-shots.sh.

scene_agent-debug_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.agent-debug vgs.notifications; }

scene_agent-debug_prelaunch() {
  shell_hidden_commands+=(claude codex copilot pi opencode)
}

# Agent Debug, vgs.agent-debug, the real plugin on the branch, each moment
# the approved VGS-2260 sheets draw: its Settings tab with no agent, with
# the Agent select open, with Claude Code, with two muted programs and the
# pointer on an Unmute, and off; the missing gum row in Needs attention; its
# Details tab watching and stopped, with the Crash watch info; a crash
# toast at rest and on hover, a failed setup task's toast above it at rest
# and with the pointer on it, and the Inbox with both; and its crash
# Diagnose, task Diagnose and Unmute terminals in kitty. Then the Diagnose
# dialog of a Jarvis error with no agent set, its Agent list open, the same
# dialog with Claude Code chosen, and the dialog with no agent installed.
# A tree whose dialog has no Agent field gives the first alone: it draws the
# same dialog with no agent installed, which `shot` refuses as stale.
# A stand-in journalctl in the shell's own PATH directory follows an empty
# journal the scene writes one crash line to, which the service tells
# through the sandbox's notification server. The failed task is a copy of
# the acme.needs fixture whose three missing commands map to the sheet's
# printer packages: a stand-in bin/vgshell-pkg answers detection with
# pacman, and the stand-in terminal ends the install with code 1, so no
# package step runs. claude and codex on the shell's PATH are empty
# stand-ins the scan finds, and the Diagnose terminal's claude is a
# stand-in that prints the prompt the script hands it. No real agent,
# crash, journal read or install runs.
agent_debug_status() { ipc smoke statusValues vgs.agent-debug | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v.get(sys.argv[1])))' "$1"; }

agent_debug_watch() { agent_debug_status watch | py_reply 'import json,sys; v=json.load(sys.stdin); print(v["text"] if v else "unpublished")'; }

agent_debug_gum() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
tools=[tool for plugin in json.load(sys.stdin) if plugin["id"]=="vgs.agent-debug" for tool in plugin["requirements"] if tool["name"]=="gum"]
print(tools[0]["state"] if len(tools)==1 else "unreadable")'
}

agent_debug_muted_count() { agent_debug_status muted | py_reply 'import json,sys; print(len(json.load(sys.stdin) or []))'; }

agent_debug_select_open() { ipc smoke itemValues "$settings_kind" vgs.settings Select listOpen | py_reply 'import json,sys; print(any(v.get("listOpen") is True for v in json.load(sys.stdin)))'; }

agent_debug_dialog() { ipc smoke popupItemGeometry window vgs.settings Dialog "$1" Button Close | py_reply 'import sys; text=sys.stdin.read().strip(); print("shown" if text.startswith("[") else text)'; }

# The ended record of acme.needs' failed install, as the core lends it, or
# `absent`.
agent_debug_record() { ipc shell lent | py_reply 'import json,sys; f=json.load(sys.stdin)["notices"]["failures"].get("acme.needs"); print(f["path"] if f and f["path"] else "absent")'; }

# The waiting draft's agent, "" for none, or `none` with no draft.
agent_debug_draft_agent() { ipc vgs.agent-debug invoke draft "" | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps(d["agent"]) if d["facts"] else "none")'; }

agent_debug_draft_list_open() { ipc smoke itemValues window vgs.agent-debug Select listOpen | py_reply 'import json,sys; print(any(v["listOpen"] for v in json.load(sys.stdin)))'; }

# agent_debug_draft_choose TEXT: a click on the open Agent list's entry TEXT.
# control_box answers a window's popup in that window's frame, where
# click_item wants the screen's, so the offset it takes from the entry's
# corner carries the window's position too.
agent_debug_draft_choose() { # TEXT
  local entry=(popup:window vgs.agent-debug "" "" MenuItem "$1") rect x y dx dy
  rect="$(control_box "${entry[@]}")" && [[ $rect == \[* ]] || { echo "agent_debug_draft_choose: no entry $1: ${rect:-unread}" >&2; return 1; }
  read -r x y < <(at_centre "window:Agent Debug" "$rect") || return 1
  read -r dx dy < <(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(int(sys.argv[2]) - r[0], int(sys.argv[3]) - r[1])' "$rect" "$x" "$y") || return 1
  click_item "${entry[@]}" "$dx" "$dy"
}

# Whether the draft's Run takes a press.
agent_debug_draft_run() { ipc smoke itemValues window vgs.agent-debug Button text,disabledReason | py_reply 'import json,sys; print([v["disabledReason"] == "" for v in json.load(sys.stdin) if v["text"] == "Run"])'; }

# agent_debug_draft_open WHEN: the dialog on the Jarvis error of the owner's
# report, handed to the service as its Diagnose receiver gets it.
agent_debug_draft_open() { # WHEN
  ipc smoke invokeInstance service vgs.agent-debug handed '{"kind":"jarvis","cause":"brain=harness-line-limit","title":"The AI model did not answer","at":1793742000123}' >/dev/null \
    || fail "the Jarvis error could not be handed over $1"
  expect_poll "the Diagnose dialog opens $1" 1 window_count "Agent Debug"
  expect_poll "the Diagnose dialog has no agent $1" '""' agent_debug_draft_agent
}

agent_debug_draft_close() { # WHEN
  expect "the Diagnose dialog closes $1" ok ipc shell hide window vgs.agent-debug
  expect_poll "the Diagnose dialog is gone $1" 0 window_count "Agent Debug"
}

# agent_debug_unset_agent: the `agent` setting taken out of the plugin's
# row in the user file, since the Settings window is closed by then, so the
# next mode starts with no agent.
agent_debug_unset_agent() {
  python3 - "$home/.config/vgshell/shell.json" <<'ADUNSET'
import json, os, sys
path = sys.argv[1]
data = json.load(open(path))
for row in data.get("plugins", []):
    if isinstance(row, dict) and row.get("id") == "vgs.agent-debug":
        row.pop("agent", None)
json.dump(data, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
ADUNSET
}

# agent_debug_toast_shots NAME TITLE: the toasts as they show, shot as NAME,
# then with the pointer on the card titled TITLE, shot as NAME-hover.
agent_debug_toast_shots() { # NAME TITLE
  local at
  take "$1"
  at="$(card_centre "$2")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the $2 toast failed"
    expect_poll "the $2 toast reports the pointer" True card_hovered "$2"
    take_posed "$1-hover"
  else
    fail "the $2 toast has no card"
  fi
  park_pointer
}

scene_agent-debug() { # MODE
  local mode="$1" world="$sandbox/agent-debug-$1" follower field x y needs="$home/.config/vgshell/plugins/acme.needs" pkg_real record chooses=false
  terminal_world_style "$world" || { fail "the Agent Debug terminal colours could not be rendered"; return; }
  : >"$world/journal.jsonl"
  : >"$world/journalctl.calls"
  cat >"$shim/journalctl" <<EOF
#!/usr/bin/env bash
: >"$world/journal.jsonl"
printf '%s\n' "\$\$" >>"$world/journalctl.calls"
exec tail -n +1 -F -- "$world/journal.jsonl"
EOF
  for agent in claude codex; do printf '#!/bin/sh\nexit 0\n' >"$shim/$agent"; done
  # The Diagnose terminal's agent: its name as a header, then the prompt,
  # its last argument, and the shot marker.
  cat >"$world/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '\033[H\033[2J\033[1mClaude Code\033[0m\n\n'
first=1
while IFS= read -r line; do
  if (( first )); then printf '> %s\n' "$line"; first=0; else printf '  %s\n' "$line"; fi
done <<<"${!#}"
: >"$TERMINAL_SHOT_READY"
read -r -s -n 1 _ || true
EOF
  chmod 755 "$shim/journalctl" "$shim/claude" "$shim/codex" "$world/bin/claude"
  terminal_world_gum "$world" confirm || return
  # The failed task: acme.needs under its own id, its three missing
  # commands mapped to the sheet's packages.
  install_plugin_copy acme.needs acme.needs "Acme Sync"
  python3 - "$needs/manifest.json" <<'ADNEEDS'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
doc["requirements"] = [{"command": "vgs-smoke-" + name, "packages": {"pacman": name}, "purpose": "A command the fixture runs"}
                       for name in ("cups", "cups-pk-helper", "system-config-printer")]
json.dump(doc, open(path, "w"))
ADNEEDS
  pkg_real="$world/vgshell-pkg.real"
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[],"sources":[]}'
  terminal_stand_in
  terminal_fails_install
  tree_rescan "the Agent Debug stand-ins and acme.needs are scanned"
  expect "Settings enables for the Agent Debug shots" ok ipc shell setPluginEnabled vgs.settings true
  # Off and on again, so each mode's service starts with no crash in its
  # one-a-minute window.
  expect "Agent Debug turns off before its shots" ok ipc shell setPluginEnabled vgs.agent-debug false
  expect_poll "Agent Debug is gone before its shots" False record_exists vgs.agent-debug
  expect "Agent Debug is on for its shots" ok ipc shell setPluginEnabled vgs.agent-debug true
  expect_poll "Agent Debug is built" True record_exists vgs.agent-debug
  notes_on "the Agent Debug shots"
  expect "the Settings window opens for Agent Debug" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Agent Debug" 1 settings_count
  expect_poll "Crash watch reads Off with no agent" Off agent_debug_watch
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-unset" settings
  # The Agent select open on the found agents.
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"vgs.agent-debug","key":"agent"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Agent select opens its list" True agent_debug_select_open
    take_posed "agent-debug-$mode-settings-select-open"
    type_keys -k Escape || fail "sending Escape to the Agent select failed"
    expect_poll "the Agent select closes its list" False agent_debug_select_open
  else
    fail "the Agent field is unreadable: ${field:-}"
  fi
  park_pointer
  expect "Claude Code is chosen" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.agent-debug","key":"agent","value":"claude"}'
  expect_poll "Crash watch reads Watching" Watching agent_debug_watch
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-claude" settings
  expect "firefox is muted" ok ipc vgs.agent-debug invoke mute firefox
  expect "Web Content is muted" ok ipc vgs.agent-debug invoke mute "Web Content"
  expect_poll "two muted programs are published" 2 agent_debug_muted_count
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-muted" settings
  # Unmute is the cross at its program's end; a before tree draws a small
  # button under the program.
  local unmute=(Button Unmute)
  [[ ! -f $tree/shell/Ui/layout/EntryList.qml ]] || unmute=(IconButton "Unmute firefox")
  hover_on "the pointer rests on the Unmute button" "$settings_kind" vgs.settings "${unmute[@]}" "$settings_surface" \
    && take_posed "agent-debug-$mode-settings-muted-unmute-hover"
  park_pointer
  local tab=settings
  if "$has_setup_tab"; then
    tab=setup
    plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-setup" setup
  fi
  # With gum missing, the sandbox shell's gum is the device stand-in
  # in $shim (scripts/smoke/devices.sh), and the stand-in registry keeps the
  # host's gum off its PATH, so moving the stand-in aside for one scan makes
  # gum missing; it goes back before the terminals.
  if [[ -f $shim/gum ]]; then
    mv -- "$shim/gum" "$world/gum.aside"
    tree_rescan "gum leaves the shell's PATH for the Tools step"
    expect_poll "the page reports gum missing" missing agent_debug_gum
    plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-$tab-gum-missing" "$tab"
    mv -- "$world/gum.aside" "$shim/gum"
    tree_rescan "gum is back on the shell's PATH"
    expect_poll "the page reports gum restored" present agent_debug_gum
  else
    fail "the shell's PATH holds no gum stand-in to take away"
  fi
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-details-watching" details
  # The follower's end: Crash watch reads Stopped.
  follower="$(tail -n 1 -- "$world/journalctl.calls")"
  if [[ $follower =~ ^[0-9]+$ ]] && tr '\0' ' ' <"/proc/$follower/cmdline" 2>/dev/null | grep -q -F -- "$world/journal.jsonl"; then
    kill "$follower"
    expect_poll "Crash watch reads Stopped" Stopped agent_debug_watch
  else
    fail "the follower's tail is unreadable: ${follower:-none}"
  fi
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-details-stopped" details
  local watch_label="Watching for crashes"
  ! tree_has shell/plugins/vgs.agent-debug/manifest.json '"label": "Crash watch"' || watch_label="Crash watch"
  if settings_press --type SemanticLabel "$watch_label" Field "$watch_label"; then
    expect_poll "the Crash watch info opens" shown agent_debug_dialog "$watch_label"
    take "agent-debug-$mode-details-stopped-info"
    info_close_click "$watch_label" || fail "the click on the Crash watch info's Close failed"
    expect_poll "the Crash watch info closes" absent agent_debug_dialog "$watch_label"
  else
    fail "the Crash watch label could not be pressed"
  fi
  # The page of a plugin that is off, as the core draws it.
  expect "Agent Debug turns off for its off page" ok ipc shell setPluginEnabled vgs.agent-debug false
  expect_poll "Agent Debug is gone for its off page" False record_exists vgs.agent-debug
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-off" settings
  expect "Agent Debug turns on again" ok ipc shell setPluginEnabled vgs.agent-debug true
  expect_poll "Crash watch reads Watching again" Watching agent_debug_watch
  settings_close
  expect "the history is empty before the toasts" ok notes clear-history
  expect "toasts are not silenced" off notes silence off
  # A crash of a program that is not muted, whose critical toast stays,
  # then the failed setup task's toast above it, then both in the Inbox.
  printf '%s\n' '{"COREDUMP_COMM":"code","COREDUMP_PID":"48213","COREDUMP_EXE":"/usr/lib/code/code","COREDUMP_SIGNAL_NAME":"SIGSEGV","COREDUMP_TIMESTAMP":"1793742000123456"}' >>"$world/journal.jsonl"
  expect_poll "the crash toast is on screen" 1 on_screen
  agent_debug_toast_shots "agent-debug-$mode-crash-toast" "code crashed"
  expect "enabling acme.needs raises its notice" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the acme.needs notice holds the keyboard" true ipc smoke noticeFocused
  type_keys -k Return || fail "sending Return to the acme.needs notice failed"
  expect_poll "the failed install's toast is on screen above the crash's" 2 on_screen
  agent_debug_toast_shots "agent-debug-$mode-task-toast" "Could not install tools"
  expect "the Inbox opens on both notifications" ok notes inbox
  expect_poll "the panel is the Inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "agent-debug-$mode-inbox"
  expect "the Inbox closes" ok notes close
  notes_clear "the Agent Debug toasts"
  expect "the Agent Debug history clears" ok notes clear-history
  record="$(agent_debug_record)" || record=absent
  [[ -n $record && $record != absent ]] || fail "the failed install's ended record is not lent"
  local ask="Find out why"
  ! tree_has shell/plugins/vgs.agent-debug/manifest.json '"title": "Diagnose"' || ask=Diagnose
  terminal_shot "$world" "agent-debug-$mode-diagnose" org.vgs.tui.wide "VGS · $ask" \
    "$repo/bin/vgshell-tui" present --presentation plain --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/diagnose.sh claude crash code 48213 SIGSEGV "$(date -d @1793742000 +%Y-%m-%dT%H:%M:%S%:z)" /usr/lib/code/code
  terminal_shot "$world" "agent-debug-$mode-diagnose-task" org.vgs.tui.wide "VGS · $ask" \
    "$repo/bin/vgshell-tui" present --presentation plain --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/diagnose.sh claude task acme.needs install pacman "cups, cups-pk-helper, system-config-printer" "$(date +%Y-%m-%dT%H:%M:%S%:z)" "$record"
  terminal_shot "$world" "agent-debug-$mode-unmute" org.vgs.tui "VGS · Unmute a program" \
    "$repo/bin/vgshell-tui" present --presentation full --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/unmute.sh firefox
  expect "acme.needs turns off after the shots" ok ipc shell setPluginEnabled acme.needs false
  terminal_stand_in
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  expect "firefox is unmuted" ok ipc vgs.agent-debug invoke unmute firefox
  expect "Web Content is unmuted" ok ipc vgs.agent-debug invoke unmute "Web Content"
  agent_debug_unset_agent
  expect_poll "Crash watch reads Off again" Off agent_debug_watch
  agent_debug_draft_open "with no agent set"
  take "agent-debug-$mode-jarvis-draft-unset"
  if tree_has shell/plugins/vgs.agent-debug/DiagnoseDraft.qml "Select {"; then chooses=true; fi
  if "$chooses"; then
    click_item "window:Agent Debug" window vgs.agent-debug Select "" || fail "the click on the dialog's Agent list failed"
    expect_poll "the dialog's Agent list opens" True agent_debug_draft_list_open
    take_posed "agent-debug-$mode-jarvis-draft-select-open"
    agent_debug_draft_choose "Claude Code" || fail "the click on Claude Code failed"
    expect_poll "the dialog's Agent list closes" False agent_debug_draft_list_open
    expect_poll "the waiting draft has Claude Code" '"Claude Code"' agent_debug_draft_agent
    expect_poll "Run takes a press" "[True]" agent_debug_draft_run
    take "agent-debug-$mode-jarvis-draft-chosen"
  fi
  agent_debug_draft_close "after the choice"
  agent_debug_unset_agent
  expect_poll "Crash watch reads Off after the dialog" Off agent_debug_watch
  rm -f -- "${shim:?}/journalctl" "${shim:?}/claude" "${shim:?}/codex"
  tree_rescan "the Agent Debug stand-ins leave the scan"
  if "$chooses"; then
    agent_debug_draft_open "with no agent installed"
    take "agent-debug-$mode-jarvis-draft-none"
    agent_debug_draft_close "with no agent installed"
  fi
}
