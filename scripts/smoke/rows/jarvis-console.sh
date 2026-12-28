# Jarvis console window. Scripted daemon fixtures only: no audio, account,
# provider or network runs. Under a voice that takes speech only (a duplex
# engine) Chat locks its message box, which keeps the keys, shows no Send
# and one notice over it; while Jarvis speaks Stop takes Send's place, and
# voice mute keeps Send available. The row has no latency ceiling. It polls once
# per nested IPC round trip; fixture callback gates poll at 10 ms.
# loads: scripts/smoke/rows/windows.sh scripts/smoke/rows/plugins.sh scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: .agents/skills/jarvis/* -- a load past a process the row runs, or a copy
# loads: shell/Commons/Nmcli.js shell/Commons/TextList.js shell/Commons/Workspaces.qml shell/Hosts/AppWindow.qml shell/Hosts/PluginSlot.qml shell/Hosts/SummonHost.qml -- a startup file the row observes
# loads: scripts/fixtures/jarvis/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py shell/plugins/vgs.jarvis/Console.qml shell/plugins/vgs.jarvis/ConsoleHistory.qml shell/plugins/vgs.jarvis/Service.qml -- the mutation process reads these copied controls
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
source "$source_repo/scripts/smoke/jarvis-console.sh"
# The Jarvis fixtures log the set jarvis.sh declares.
expected_errors+=("${jarvis_provoked_errors[@]}")

jarvis_console_config="$home/.config/vgshell/shell.json"
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_key_config="$jarvis_console_config"
jarvis_console_lua="$home/.config/hypr/hyprland.lua"
# shellcheck disable=SC2168 # The callback runs inside the sourcing smoke_row.
local hold_fd="" hold_keyboard_pid="" jarvis_requirement_standins=()
local jarvis_console_entry_runner="${shell_pid:-}" jarvis_console_config_saved=false jarvis_console_lua_saved=false
local jarvis_console_stock_saved=false jarvis_console_requirement_dir=""
local jarvis_console_world="$sandbox/jarvis-world" jarvis_console_lease="$sandbox/jarvis-console-lease-before"
local jarvis_console_asks_owned=false jarvis_console_lease_identity=""
jarvis_console_restore_inputs() {
  local result=0
  if [[ $jarvis_console_config_saved == true ]]; then
    user_config_restore "$sandbox/jarvis-console-config-before.json" &&
      cmp -s -- "$sandbox/jarvis-console-config-before.json" "$jarvis_console_config" ||
      { fail "jarvis-console: shell.json restoration differs"; result=1; }
  fi
  if [[ $jarvis_console_lua_saved == true ]]; then
    hypr_lua_restore jarvis-console &&
      cmp -s -- "$sandbox/hyprland-jarvis-console.lua" "$jarvis_console_lua" ||
      { fail "jarvis-console: hyprland.lua restoration differs"; result=1; }
  fi
  return "$result"
}
jarvis_console_restore_asks() {
  [[ $jarvis_console_asks_owned == true ]] || return 0
  local jarvis_asks_lease_before="$jarvis_console_lease" jarvis_asks_handoff="$jarvis_console_world/owner-asks-home" identity
  [[ -d $jarvis_console_world && ! -L $jarvis_console_world && -O $jarvis_console_world &&
     -f $jarvis_asks_lease_before && ! -L $jarvis_asks_lease_before &&
     -f $jarvis_console_world/lease.sh && ! -L $jarvis_console_world/lease.sh ]] || return 1
  identity="$(stat -c '%d:%i' -- "$jarvis_console_world/lease.sh")" || return 1
  [[ $identity == "$jarvis_console_lease_identity" ]] || return 1
  jarvis_asks_restore || return 1
  rm -f -- "$jarvis_asks_handoff.next" || return 1
  cmp -s -- "$jarvis_asks_lease_before" "$jarvis_console_world/lease.sh" || return 1
  jarvis_console_asks_owned=false
}
jarvis_console_stock_sources() {
  local file plugin=shell/plugins/vgs.jarvis
  for file in Console.qml ConsoleHistory.qml Service.qml backend/jarvisd.js backend/ChainedEngine.js; do
    if ! cmp -s -- "$sandbox/tree-jarvis-console-stock/$plugin/$file" "$repo/$plugin/$file"; then
      printf 'different=%s\n' "$file"
      return 1
    fi
  done
  [[ ! -e $repo/$plugin/backend/scripted-fixture.js && ! -L $repo/$plugin/backend/scripted-fixture.js ]] || return 1
  printf 'same\n'
}
jarvis_console_drop_requirements() { # PRIVATE_COMMAND_DIR...
  local directory command result=0
  for directory in "$@"; do
    [[ -n $directory ]] || continue
    if [[ ${directory%/*} != "$sandbox" || ${directory##*/} != tree-*.commands ||
          ! -d $directory || -L $directory || ! -O $directory ]]; then
      result=1
      continue
    fi
    for command in "${jarvis_requirement_standins[@]}"; do
      if [[ ! $command =~ ^[[:alnum:]_.+-]+$ || $command == . || $command == .. ]]; then result=1; continue; fi
      rm -f -- "$directory/$command" || result=1
    done
  done
  return "$result"
}
jarvis_console_abandon() {
  local result=0
  # smoke_row already stops and reaps the row's keyboard child.
  if [[ -n $hold_fd ]]; then exec {hold_fd}>&- || result=1; fi
  if [[ -n ${shell_pid:-} && $shell_pid != "$jarvis_console_entry_runner" ]]; then
    [[ -z ${instance_log:-} ]] || row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
    stop_shell || result=1
  fi
  jarvis_console_restore_asks || { fail "jarvis-console: asks lease restoration failed"; result=1; }
  if [[ -n $jarvis_console_requirement_dir ]]; then
    jarvis_console_drop_requirements "$jarvis_console_requirement_dir" "$jarvis_fixture_shim" ||
      { fail "jarvis-console: private requirement restoration failed"; result=1; }
  fi
  jarvis_console_restore_inputs || result=1
  if [[ $jarvis_console_stock_saved == true ]]; then jarvis_console_stock_sources || result=1; fi
  return "$result"
}
smoke_row_abandon=(jarvis_console_abandon)
cp -- "$jarvis_console_config" "$sandbox/jarvis-console-config-before.json"
jarvis_console_config_saved=true
hypr_lua_save jarvis-console
jarvis_console_lua_saved=true
jarvis_fixture_begin
jarvis_console_select() { # INPUT
  jarvis_fixture_begin "$sandbox/tree-$1" "$sandbox/tree-$1.commands"
  jarvis_key_resume_marker
}
jarvis_console_backend="$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js"
jarvis_console_gates="$sandbox/jarvis-console-gates"
jarvis_key_gates="$jarvis_console_gates"
jarvis_fixture_copy jarvis-console-stock "$jarvis_fixture_tree" "$jarvis_fixture_shim"
jarvis_console_stock_saved=true
jarvis_console_resolve_binds_by_sym() { hypr -j getoption input:resolve_binds_by_sym | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v.get("bool"), v["set"]]))'; }
jarvis_console_option_before="$(jarvis_console_resolve_binds_by_sym)"
jarvis_console_keyboards() {
  hypr -j devices | py_reply 'import json,sys; print(json.dumps(sorted(k["name"] for k in json.load(sys.stdin)["keyboards"])))'
}
jarvis_console_keyboards_before="$(jarvis_console_keyboards)"
jarvis_console_keyboard_check() {
  expect_poll "the console row restores its starting keyboard devices" "$jarvis_console_keyboards_before" jarvis_console_keyboards
}
jarvis_console_keyboard_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_keyboard_check >"$sandbox/jarvis-console-keyboard-control.log"
   echo "$failures")
}

jarvis_console_state() { # FIELD
  ipc smoke jarvisProcess | py_reply '
import json,sys
s=json.load(sys.stdin)["status"].get("conversation", [])
if sys.argv[1] == "count": print(len(s))
elif sys.argv[1] == "last": print("none" if not s else s[-1]["role"]+":"+s[-1]["text"]+":"+s[-1]["stage"])
elif sys.argv[1] == "text": print("\n".join(row["role"]+":"+row["text"] for row in s))
' "$1"
}
jarvis_console_open() { hold_send "down 133" "down 64" "down 54" "up 54" "up 64" "up 133"; }
jarvis_console_client_count() { window_count Jarvis; }
jarvis_console_say_count() {
  python3 - "$jarvis_console_gates/effects.jsonl" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
print(sum(json.loads(line).get("kind")=="brain-send" and json.loads(line).get("text")=="typed from console" for line in p.read_text().splitlines()) if p.exists() else 0)
PY
}
jarvis_console_composer_focused() {
  ipc smoke itemValues window vgs.jarvis TextArea activeFocus | py_reply '
import json,sys
rows=json.load(sys.stdin)
print("true" if any(row.get("activeFocus") is True for row in rows) else "false")
'
}
jarvis_console_field_text() { ipc smoke readShownDescendant window vgs.jarvis TextArea text; }
jarvis_console_hint_has() { # TEXT
  ipc smoke itemTexts window vgs.jarvis DisplayedText | py_reply '
import json,sys
print("shown" if any(sys.argv[1] in row for row in json.load(sys.stdin)) else "missing")
' "$1"
}
# Send's disabledReason, or `absent` while no Send button is drawn.
jarvis_console_send_reason() {
  ipc smoke itemValues window vgs.jarvis IconButton label,disabledReason,visible | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("label")=="Send message" and r.get("visible")]
print(json.dumps(rows[0].get("disabledReason")) if rows else "absent")
'
}
# How many Stop buttons the message box shows.
jarvis_console_stop_shown() {
  ipc smoke itemValues window vgs.jarvis IconButton label,visible | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r.get("visible") and r.get("label")=="Stop Jarvis"))'
}
jarvis_console_send_shown() {
  ipc smoke itemValues window vgs.jarvis IconButton label,visible | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r.get("visible") and r.get("label")=="Send message"))'
}
# `locked` while the shown message box gives a reason for typing off.
jarvis_console_box_lock() {
  ipc smoke itemValues window vgs.jarvis TextArea placeholderText,disabledReason,visible | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("visible") and r.get("placeholderText")=="Message Jarvis"]
print("missing" if not rows else "locked" if rows[0].get("disabledReason") else "open")
'
}
jarvis_console_speech_line() {
  ipc smoke itemTexts window vgs.jarvis DisplayedText | py_reply '
import json,sys
print("shown" if any(text.endswith(" takes speech only. Press Super+J to talk, then press again to finish speaking.") for row in json.load(sys.stdin) for text in row) else "missing")
'
}
jarvis_console_engine_kind() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; d=json.load(sys.stdin)["status"].get("detail") or {}; print(json.dumps(((d.get("state") or {}).get("engine") or {}).get("kind")))'
}
jarvis_console_speech_only_check() {
  expect_poll "a duplex voice shows the speech-only line" shown jarvis_console_speech_line
  expect "a duplex voice locks the message box" locked jarvis_console_box_lock
  expect "a duplex voice shows no Send" 0 jarvis_console_send_shown
}
jarvis_console_speech_only_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_speech_only_check >"$sandbox/jarvis-console-speech-only-control.log"
   echo "$failures")
}
jarvis_console_send_drop_control() {
  (failures=0 behaviour_failures=0
   expect_poll "the console sends typed text to the daemon" "$1" jarvis_console_say_count >"$sandbox/jarvis-console-send-control.log"
   echo "$failures")
}
jarvis_console_open_control() {
  (failures=0 behaviour_failures=0
   expect_poll "the console key opens one Jarvis window" 1 jarvis_console_client_count >"$sandbox/jarvis-console-open-control.log"
   echo "$failures")
}
jarvis_console_focus_control() {
  (failures=0 behaviour_failures=0
   expect_poll "the console text field has focus" true jarvis_console_composer_focused >"$sandbox/jarvis-console-focus-control.log"
   echo "$failures")
}
jarvis_console_history_shown() { ipc smoke readInstance window vgs.jarvis historyShown; }
jarvis_console_focus() { ipc smoke activeFocusItem window vgs.jarvis; }
# A page's list is its scroll area's one Tab stop, before the rows' own
# controls. QQuickControl is Qt's concrete template type for it.
jarvis_console_body_focused() {
  ipc smoke itemValues window vgs.jarvis QQuickControl activeFocus | py_reply 'import json,sys; print(str(any(r.get("activeFocus") for r in json.load(sys.stdin))).lower())'
}
jarvis_console_fixture_task() { # INDEX
  ipc smoke jarvisProcess | py_reply 'import json,sys; rows=json.load(sys.stdin)["status"].get("taskList", []); i=int(sys.argv[1]); print(rows[i]["id"] if len(rows)>i else "missing")' "$1"
}
jarvis_console_intent() { # INTENT
  python3 - "$jarvis_console_gates/effects.jsonl" "$1" <<'PY_INTENT'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
rows=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
print(next((row['task'] for row in reversed(rows) if row.get('kind')=='console-intent' and row.get('intent')==sys.argv[2]), 'none'))
PY_INTENT
}
jarvis_console_intent_count() { # INTENT
  python3 - "$jarvis_console_gates/effects.jsonl" "$1" <<'PY_COUNT'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
print(sum(row.get('kind')=='console-intent' and row.get('intent')==sys.argv[2] for row in [json.loads(line) for line in p.read_text().splitlines()]) if p.exists() else 0)
PY_COUNT
}
jarvis_console_audit() {
  ipc smoke itemTexts window vgs.jarvis DisplayedText | py_reply 'import json,sys; print("shown" if any("Deleting a file was refused." in row for row in json.load(sys.stdin)) else "missing")'
}
jarvis_console_tasks_tab_check() { expect_poll "the History icon opens History" true jarvis_console_history_shown; }
jarvis_console_stop_check() { expect_poll "Stop on the second task's row sends its fixture id" "$1" jarvis_console_intent task-stop; }
jarvis_console_audit_check() { expect_poll "History draws a plain problem sentence" shown jarvis_console_audit; }
# A failed voice stream's record draws its cause after its result, as a
# withheld one draws its refusal.
jarvis_console_audit_cause() {
  ipc smoke itemTexts window vgs.jarvis DisplayedText | py_reply 'import json,sys; print("shown" if any("The voice service stopped before finishing." in row for row in json.load(sys.stdin)) else "missing")'
}
jarvis_console_audit_cause_check() { expect_poll "History draws the failed stream's cause" shown jarvis_console_audit_cause; }
# With Problems selected, only the Earlier group's three-row GroupList
# draws separators.
jarvis_console_audit_groups() {
  ipc smoke itemValues window vgs.jarvis GroupList visible,hairlines | py_reply 'import json,sys; rows=json.load(sys.stdin); print(json.dumps([len(r.get("hairlines") or []) for r in rows if r.get("visible")]))'
}
jarvis_console_audit_groups_check() { expect_poll "History groups its problems with shared separators" '[2]' jarvis_console_audit_groups; }
# Backtab from the message box reaches Settings, and four more the header's
# History icon, which Return opens.
jarvis_console_history_keys() {
  type_keys -M shift -k Tab -k Tab -k Tab -k Tab -k Tab -m shift -k Return
}
jarvis_console_tasks_path() {
  expect_poll "Chat has composer focus before History opens" true jarvis_console_composer_focused
  jarvis_console_history_keys || fail "opening History by keyboard failed"
  jarvis_console_tasks_tab_check
  expect_poll "History focuses its search" true ipc smoke activeFocusWithin window vgs.jarvis TextField
  jarvis_history_filter "Coding tasks" || fail "filtering History to tasks failed"
  type_keys -k Tab || fail "reaching the coding tasks by keyboard failed"
  expect_poll "History tasks take keyboard focus" true jarvis_console_body_focused
}
# Each task row carries its own Open and Stop, and Tab walks them in row
# order from the list: the first row's Open and Stop, then the second's.
jarvis_console_stop_path() {
  local intents_before
  expect_poll "the second task's row offers its own Open and Stop" '["open", "stop"]' jarvis_console_task_actions "Check keyboard navigation"
  intents_before="$(jarvis_console_intent_count task-stop)"
  type_keys -k Tab -k Tab -k Tab -k Tab || fail "reaching the second task's Stop by keyboard failed"
  expect_poll "four Tabs from the list reach a row's Stop" '["Button","Stop"]' jarvis_console_focus
  type_keys -k Return || fail "stopping the second task by keyboard failed"
  expect_poll "Stop records a new console intent" "$((intents_before + 1))" jarvis_console_intent_count task-stop
}
jarvis_console_history_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_tasks_tab_check >"$sandbox/jarvis-console-history-control.log"
   echo "$failures")
}
jarvis_console_stop_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_stop_check "$1" >"$sandbox/jarvis-console-stop-control.log"
   echo "$failures")
}
jarvis_console_audit_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_audit_check >"$sandbox/jarvis-console-audit-control.log"
   echo "$failures")
}
jarvis_console_groups_control() {
  (failures=0 behaviour_failures=0
   jarvis_console_audit_groups_check >"$sandbox/jarvis-console-groups-control.log"
   echo "$failures")
}
jarvis_console_requirement_shims() {
  python3 - "$jarvis_fixture_shim" "${jarvis_requirement_standins[@]}" <<'PY'
import json, pathlib, sys
shim = pathlib.Path(sys.argv[1])
print(json.dumps([name for name in sys.argv[2:] if (shim / name).exists()]))
PY
}
printf '%s\n' \
  'hl.config({ input = { resolve_binds_by_sym = true } })' \
  'hl.bind("code:67", hl.dsp.global("smoke:hold-marker"), { description = "smoke:hold-marker", ignore_mods = true })' >>"$jarvis_console_lua"
expect "Jarvis console keys use the physical evdev map" ok hypr reload config-only
expect "the console row creates its ordering marker" ok ipc smoke holdMarkerStart
expect_poll "the console row ordering marker is registered" 1 hold_native smoke:hold-marker
hold_markers="$(ipc smoke holdMarkerCount)"
hold_delayed_keyboard=""
hold_start_keyboard jarvis-console "$sandbox/keyboard" us ""
jarvis_console_requirement_dir="$jarvis_fixture_shim"
jarvis_setup_requirements "$jarvis_fixture_shim"
[[ -d $jarvis_console_world && ! -L $jarvis_console_world && -O $jarvis_console_world &&
   -f $jarvis_console_world/lease.sh && ! -L $jarvis_console_world/lease.sh ]]
for jarvis_console_ask_path in owner-asks-bootstrap.sh owner-asks-home owner-asks-home.next; do
  [[ ! -e $jarvis_console_world/$jarvis_console_ask_path && ! -L $jarvis_console_world/$jarvis_console_ask_path ]]
done
# The fixture can fail after replacing the lease and before returning.
jarvis_console_lease_identity="$(stat -c '%d:%i' -- "$jarvis_console_world/lease.sh")"
cp -p -- "$jarvis_console_world/lease.sh" "$jarvis_console_lease"
jarvis_console_asks_owned=true
jarvis_asks_fixture "$source_repo"
expect "the console row selects its private package Home" ok ipc shell reloadConfig
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" "$jarvis_console_backend" "$jarvis_console_gates" --mapped-indicator
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" --console-data "$jarvis_console_backend"
jarvis_fixture_copy jarvis-console-typed "$jarvis_fixture_tree" "$jarvis_fixture_shim"
jarvis_rescan
jarvis_enable
# Typed-turn cancellation requires manual capture. Automatic conversation
# input intentionally starts a fresh collection after ordinary Stop.
jarvis_key_hold true
jarvis_shortcut_assertion
# The first event from the row's virtual keyboard can be dropped by the
# nested compositor; warm it with an unbound key before testing the shortcut.
hold_send "down 30" "up 30"
hold_barrier
jarvis_console_open
hold_barrier
expect_poll "the console key opens one Jarvis window" 1 jarvis_console_client_count
jarvis_console_open
hold_barrier
# The core window host's single-instance rule is owned by rows/windows.sh:
# its bundled-window loop opens one client for each window plugin, and its
# Themes panel control proves non-window surfaces do not count as clients.
expect "a second console key press keeps one Jarvis window" 1 jarvis_console_client_count
expect_poll "the console text field has focus" true jarvis_console_composer_focused
jarvis_asks_contract_check
jarvis_asks_ui_path
# Back from Owner Tasks gives the keys to the header icon that opened it,
# so a click puts them in the message box.
click_item window:Jarvis window vgs.jarvis TextArea "" || fail "reaching the message box after Owner Tasks failed"
expect_poll "Chat has composer focus after Owner Tasks closes" true jarvis_console_composer_focused
say_before="$(jarvis_console_say_count)"
type_keys "typed from console" || fail "typing into the console failed"
type_keys -k Return || fail "pressing Enter in the console failed"
expect_poll "the console sends typed text to the daemon" "$((say_before + 1))" jarvis_console_say_count
expect_poll "the console shows the typed user line" "user:typed from console:final" jarvis_console_state last
jarvis_key_gate brain
expect_poll "the console shows the scripted Jarvis reply" "assistant:scripted utterance:partial" jarvis_console_state last
expect "voice mute reaches the daemon" ok ipc vgs.jarvis invoke voice-mute ""
expect_poll "the console sees independent voice mute" on jarvis_key_state voiceMute
expect_poll "the preceding reply is still playing" playing jarvis_key_state playback
type_keys "typed from console" || fail "typing under voice mute failed"
type_keys -k Return || fail "pressing Enter during playback failed"
expect_poll "playback refusal reaches the composer" shown jarvis_console_hint_has "Jarvis is speaking. Wait for it to finish, or press Stop."
expect "Stop takes Send's place while Jarvis speaks" absent jarvis_console_send_reason
expect "the message box shows Stop while Jarvis speaks" 1 jarvis_console_stop_shown
expect "playback refusal keeps the typed text" '"typed from console"' jarvis_console_field_text
expect "playback refusal leaves daemon send count unchanged" "$((say_before + 1))" jarvis_console_say_count
jarvis_key_gate played
expect_poll "the preceding reply finishes before the next typed input" idle jarvis_key_state playback
expect_poll "the previous typed turn completes" none jarvis_key_state turn
expect_poll "voice mute leaves Send available" '""' jarvis_console_send_reason
type_keys -k Return || fail "sending under voice mute failed"
expect_poll "voice mute permits typed input" "$((say_before + 2))" jarvis_console_say_count
expect "the typed-input case stops its pending reply" ok ipc vgs.jarvis invoke stop ""
expect_poll "the typed-input case releases its pending turn" none jarvis_key_state turn
expect "voice mute toggles off" ok ipc vgs.jarvis invoke voice-mute ""
expect_poll "the console controls leave voice mute off" off jarvis_key_state voiceMute
type_keys -k Escape || fail "typing Escape into the console failed"
expect_poll "Escape closes the console" 0 jarvis_console_client_count
jarvis_console_open
hold_barrier
jarvis_console_tasks_path
second_task="$(jarvis_console_fixture_task 1)"
first_task="$(jarvis_console_fixture_task 0)"
jarvis_console_stop_path
jarvis_console_stop_check "$second_task"
# Stop returns the keyboard to the list before the stopped row drops its
# actions, so one Tab reaches the first row's Open.
expect_poll "the stopped task's row offers no action" '[]' jarvis_console_task_actions "Check keyboard navigation"
expect_poll "Stop returns the keyboard to the task list" true jarvis_console_body_focused
type_keys -k Tab || fail "reaching the first task's Open by keyboard failed"
expect_poll "Tab from the list reaches a row's Open" '["Button","Open"]' jarvis_console_focus
type_keys -k Return || fail "opening the first task by keyboard failed"
expect_poll "Open on the first task's row opens its alive fixture" "$first_task" jarvis_console_intent task-open
type_keys -k Escape || fail "Escape from Tasks failed"
expect_poll "Escape goes back to Chat" chat jarvis_console_page
type_keys -k Escape || fail "Escape from Chat failed"
expect_poll "Escape from Chat closes the console" 0 jarvis_console_client_count
jarvis_console_open
hold_barrier
jarvis_console_tasks_path
# Escape gives the keys back to the History icon; Tab reaches Owner Tasks,
# whose sections Return opens with the keys, and Escape and Backtab return
# to History.
type_keys -k Escape -k Tab -k Return || fail "opening Owner Tasks from History's icon failed"
expect_poll "Owner Tasks opens" tasks jarvis_console_page
expect_poll "Owner Tasks takes keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis SegmentedControl
type_keys -k Escape -M shift -k Tab -m shift -k Return || fail "returning to History failed"
expect_poll "the console returns to History" history jarvis_console_page
expect_poll "History returns focus to its search" true ipc smoke activeFocusWithin window vgs.jarvis TextField
jarvis_history_filter Problems || fail "filtering History to problems failed"
jarvis_console_audit_check
jarvis_console_audit_cause_check
jarvis_console_audit_groups_check
click_item window:Jarvis window vgs.jarvis TextField "" || fail "reaching the History search failed"
type_keys "voice" || fail "searching History problems failed"
jarvis_console_problem_titles() {
  ipc smoke itemValues window vgs.jarvis MessageRow title,visible | py_reply 'import json,sys; print(json.dumps([r["title"] for r in json.load(sys.stdin) if r.get("visible") and r.get("title")]))'
}
expect_poll "History search filters the visible problem sentences" '["Voice stopped."]' jarvis_console_problem_titles
type_keys -M ctrl a -m ctrl -k BackSpace || fail "clearing History search failed"
jarvis_console_audit_groups_check
# Search and its filter precede the selected result's keyboard owner.
type_keys -k Tab || fail "reaching the History filter from search failed"
type_keys -k Tab || fail "reaching Problems by keyboard failed"
expect_poll "Problems take keyboard focus" true jarvis_console_body_focused
type_keys -k Page_Down -k Page_Up -M shift -k Tab -m shift || fail "History scrolling or Backtab failed"
expect_poll "History Backtab returns to its filter" true ipc smoke activeFocusWithin window vgs.jarvis ResultsFilter
type_keys -k Escape || fail "Escape from History failed"
expect_poll "Escape goes back to Chat from the filter" chat jarvis_console_page
type_keys -k Escape || fail "Escape from Chat failed"
expect_poll "Escape from Chat closes the console" 0 jarvis_console_client_count
# The window host gives the keys to the first control of the page a summons
# shows, in a window it opens and in one that is open: a restart notice's
# History takes what the person types, and a forwarded answer scrolls.
for jarvis_console_summons in opened reused; do
  expect "the restart notice summons the $jarvis_console_summons console" ok ipc shell summon window vgs.jarvis '{"problems":true}'
  expect_poll "the $jarvis_console_summons console shows History" history jarvis_console_page
  expect_poll "the $jarvis_console_summons console holds the keyboard" true ipc smoke windowFocused window vgs.jarvis
  type_keys "voice" || fail "typing into the $jarvis_console_summons console failed"
  expect_poll "the keys reach the History search of the $jarvis_console_summons console" '"voice"' ipc smoke readShownDescendant window vgs.jarvis TextField text
done
type_keys -M ctrl a -m ctrl -k BackSpace || fail "clearing the summoned History search failed"
expect "a forwarded answer summons the open console" ok ipc shell summon window vgs.jarvis '{"forwardedAnswer":"An answer from the main."}'
expect_poll "the answer shows on its page" conversation jarvis_console_page
expect_poll "the answer's page has the keys" true jarvis_console_body_focused
type_keys -k Escape || fail "Escape from the forwarded answer failed"
expect_poll "Escape goes back to Chat from the answer" chat jarvis_console_page
type_keys -k Escape || fail "Escape from Chat after the answer failed"
expect_poll "Escape from Chat closes the summoned console" 0 jarvis_console_client_count
jarvis_console_open
hold_barrier
expect_poll "the console window is open before disable" 1 jarvis_console_client_count
jarvis_disable
expect_poll "disabling Jarvis closes the console window" 0 jarvis_console_client_count
expect "the task list logged its planted failures alone" "$jarvis_asks_planted" jarvis_asks_logged

jarvis_console_select jarvis-console-typed
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control "jarvis-console-no-summon" "$jarvis_fixture_tree"
jarvis_rescan
jarvis_enable
jarvis_console_open
hold_barrier
expect "control: dropping the summon path breaks the open assertion" 1 jarvis_console_open_control
jarvis_disable
jarvis_console_select jarvis-console-typed
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control "jarvis-console-no-send" "$jarvis_fixture_tree"
jarvis_rescan
jarvis_enable
jarvis_console_open
hold_barrier
say_before="$(jarvis_console_say_count)"
type_keys "typed from console" || fail "typing into the send control failed"
type_keys -k Return || fail "pressing Enter in the send control failed"
expect "control: dropping say delivery breaks the daemon assertion" 1 jarvis_console_send_drop_control "$((say_before + 1))"
jarvis_disable
jarvis_console_select jarvis-console-typed
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control "jarvis-console-focus" "$jarvis_fixture_tree"
jarvis_rescan
jarvis_enable
jarvis_console_open
hold_barrier
expect "control: moving focus off the field breaks the keyboard-path assertion" 1 jarvis_console_focus_control
jarvis_disable
for jarvis_console_mutant in history stop audit groups; do
  jarvis_console_select jarvis-console-typed
  python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control "jarvis-console-$jarvis_console_mutant" "$jarvis_fixture_tree"
  jarvis_rescan
  jarvis_enable
  jarvis_console_open
  hold_barrier
  expect_poll "the mutant Chat has composer focus before History opens" true jarvis_console_composer_focused
  if [[ $jarvis_console_mutant == history ]]; then
    jarvis_console_history_keys || fail "opening the mutant History failed"
    expect "control: a History page that never shows breaks the History assertion" 1 jarvis_console_history_control
  else
    jarvis_console_tasks_path
    case "$jarvis_console_mutant" in
      stop)
        second_task="$(jarvis_console_fixture_task 1)"
        jarvis_console_stop_path
        expect "control: Stop sending the first task's id breaks the second row's Stop assertion" 1 jarvis_console_stop_control "$second_task"
        ;;
      audit|groups)
        jarvis_history_filter Problems || fail "filtering the mutant History to problems failed"
        if [[ "$jarvis_console_mutant" == audit ]]; then
          expect "control: empty problem data breaks the sentence assertion" 1 jarvis_console_audit_control
        else
          jarvis_console_audit_check
          expect "control: a plain Column breaks the GroupList assertion" 1 jarvis_console_groups_control
        fi
        ;;
    esac
  fi
  jarvis_disable
done
# A duplex voice: the scripted daemon again, its engine snapshotted as
# duplex, then the same with a Console copy that keeps typing on.
jarvis_console_duplex() { # LABEL
  jarvis_rescan
  jarvis_enable
  # Both duplex fixtures own the Press-mode guidance, independently of
  # the typed fixture's manual-capture premise.
  jarvis_key_hold false
  expect_poll "$1: the scripted engine reads duplex" '"duplex"' jarvis_console_engine_kind
  jarvis_console_open
  hold_barrier
  expect_poll "$1: the console key opens one Jarvis window" 1 jarvis_console_client_count
}
jarvis_fixture_begin "$sandbox/tree-jarvis-console-stock" "$sandbox/tree-jarvis-console-typed.commands"
jarvis_console_backend="$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js"
jarvis_key_resume_marker
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" "$jarvis_console_backend" "$jarvis_console_gates" --mapped-indicator --duplex
jarvis_fixture_copy jarvis-console-duplex "$jarvis_fixture_tree" "$jarvis_fixture_shim"
jarvis_console_duplex "duplex"
jarvis_console_speech_only_check
expect_poll "a duplex voice gives the locked message box the keyboard" true jarvis_console_composer_focused
type_keys -k Escape || fail "Escape on the duplex console failed"
expect_poll "Escape closes the duplex console" 0 jarvis_console_client_count
jarvis_disable
jarvis_console_select jarvis-console-duplex
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control jarvis-console-duplex "$jarvis_fixture_tree"
jarvis_console_duplex "duplex control"
expect "control: typing on under a duplex voice fails the line, lock and Send assertions" 3 jarvis_console_speech_only_control
jarvis_disable
jarvis_console_restore_asks
jarvis_console_restore_inputs
expect "restore the Jarvis console shell configuration" ok ipc shell reloadConfig
expect "restore the Jarvis console keyboard configuration" ok hypr reload config-only
expect "the console row restores symbolic bind resolution" "$jarvis_console_option_before" jarvis_console_resolve_binds_by_sym
if [[ $jarvis_console_requirement_dir != "$jarvis_fixture_shim" ]]; then
  jarvis_console_drop_requirements "$jarvis_console_requirement_dir"
fi
jarvis_restore_requirements "$jarvis_fixture_shim"
expect "the console row removes its requirement shims" '[]' jarvis_console_requirement_shims
jarvis_console_requirement_dir=""
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
start_shell "$repo" "$smoke_log_dir/jarvis-console-return.log" bar PATH="$jarvis_fixture_shim:$shim:$shell_host_path"
jarvis_fixture_tree="$repo"
jarvis_key_resume_marker
jarvis_enable
expect_poll "the restored stock daemon remains unconfigured" session jarvis_session unconfigured
expect "the console row returns to the stock source" same jarvis_console_stock_sources

jarvis_disable
jarvis_console_requirement_dir="$jarvis_fixture_shim"
jarvis_notice_close "$jarvis_fixture_shim"
jarvis_console_requirement_dir=""
# Rows share the harness process. Waiting for EXIT keeps this keyboard
# alive in later rows and replaces the harness's sandbox teardown.
expect "control: retaining the console keyboard fails the device cleanup check" 1 jarvis_console_keyboard_control
sed 's/^/  CONTROL  /' "$sandbox/jarvis-console-keyboard-control.log"
hold_stop_keyboard
hold_fd=""
expect "the console row releases its ordering marker" ok ipc smoke holdMarkerStop
expect_poll "the console row leaves no ordering marker" 0 hold_native smoke:hold-marker
jarvis_console_keyboard_check
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
jarvis_console_restore_inputs
start_shell "$repo" "$smoke_log_dir/jarvis-console-stock.log"
smoke_row_abandon=()
