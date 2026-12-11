# Shared production-console fixture and readers for smoke and capture.
# The package command is copied into a private Home; no mailbox is read.
set -euo pipefail

jarvis_asks_fixture() { # SOURCE_TREE
  # The shell and fixture daemon share the outer world's private HOME.
  # Its package Home survives each daemon's J09 world and cleanup; the
  # lease installs the actual command before starting the daemon.
  # The outer world owns this Home and its teardown. Keep each scene's
  # fixture separate without installing another EXIT trap over the harness.
  jarvis_asks_serial=$((${jarvis_asks_serial:-0} + 1))
  jarvis_asks_home="$home/jarvis-asks-$jarvis_asks_serial"
  mkdir -- "$jarvis_asks_home" || return 1
  local name="${jarvis_asks_home##*/}" world="$sandbox/jarvis-world"
  local scripts="$jarvis_asks_home/.agents/skills/jarvis/scripts"
  # A home Setup set up: the daemon writes nothing in a home (D126).
  "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3])' \
    "$1/scripts/fixtures/jarvis/home.js" "$jarvis_asks_home" "$1" || return 1
  mkdir -p -- "$scripts" || return 1
  cp -- "$1/scripts/fixtures/jarvis/owner-asks.js" "$scripts/jarvis-session" || return 1
  chmod 755 "$scripts/jarvis-session" || return 1
  "$node_bin" "$scripts/jarvis-session" --seed "$jarvis_asks_home" || return 1
  jarvis_asks_handoff="$world/owner-asks-home"
  jarvis_asks_lease_before="$sandbox/$name-lease-before"
  cp -- "$world/lease.sh" "$jarvis_asks_lease_before" || return 1
  rm -f -- "$jarvis_asks_handoff" || return 1
  cat >"$world/owner-asks-bootstrap.sh" <<'ASKBOOTSTRAP'
#!/bin/bash
set -euo pipefail
fixture_source="$1" fixture_name="$2" fixture_handoff="$3" fixture_user_home="$4"
shift 4
fixture_home="$fixture_user_home/$fixture_name"
fixture_command="$fixture_home/.agents/skills/jarvis/scripts/jarvis-session"
mkdir -p -- "${fixture_command%/*}"
cp -- "$fixture_source" "$fixture_command"
chmod 755 "$fixture_command"
if [[ ! -e $fixture_home/.owner-asks-fixture.json ]]; then
  node "$fixture_command" --seed "$fixture_home"
fi
printf '%s\n' "$fixture_home" >"$fixture_handoff.next"
mv -T -- "$fixture_handoff.next" "$fixture_handoff"
exec env HOME="$fixture_user_home" node "$@"
ASKBOOTSTRAP
  # Keep prepare.js's inherited pipe descriptor until the innermost shell
  # restores it; J09 starts its namespace supervisor asynchronously.
  python3 - "$world/lease.sh" "$world/owner-asks-bootstrap.sh" "$1/scripts/fixtures/jarvis/owner-asks.js" "$name" "$jarvis_asks_handoff" "$home" <<'ASKLEASE'
from pathlib import Path
import shlex,sys
Path(sys.argv[1]).write_text('#!/bin/bash\nset -euo pipefail\nexec 3<&0\n'
    'exec bash "$1" "$2" -- bash -c \'exec bash "$@" <&3 3<&-\' jarvis-lease '
    + shlex.join(sys.argv[2:]) + ' "$3" --tree "$4"\n')
ASKLEASE
  user_config_write python3 - "$home/.config/vgshell/shell.json" "~/$name" <<'PYASKHOME'
import json,sys
from pathlib import Path
value=json.loads(Path(sys.argv[1]).read_text())
row=next((row for row in value.setdefault("plugins", []) if row["id"]=="vgs.jarvis"), None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
row["home"]=sys.argv[2]
print(json.dumps(value))
PYASKHOME
}

jarvis_asks_restore() {
  cp -- "$jarvis_asks_lease_before" "$sandbox/jarvis-world/lease.sh"
  rm -f -- "$sandbox/jarvis-world/owner-asks-bootstrap.sh" "$jarvis_asks_handoff"
}

jarvis_asks_control() { # FIXTURE_VERB [ARGS...]
  "$node_bin" "$jarvis_asks_home/.agents/skills/jarvis/scripts/jarvis-session" "$1" "$jarvis_asks_home" "${@:2}"
}

jarvis_asks_read() { # FIELD [ROW_ID]
  ipc smoke jarvisProcess | py_reply '
import json,sys
v=json.load(sys.stdin).get("status", {}).get("ownerAsks")
field=sys.argv[1]
if not isinstance(v,dict): print("missing")
elif field=="kind": print(v.get("kind", "missing"))
elif v.get("kind")!="ready": print(v.get("kind", "missing"))
elif field=="counts": print(json.dumps([v.get("activeCount"),v.get("snoozedCount")]))
elif field=="row":
    row=next((r for r in v.get("active",[])+v.get("snoozed",[]) if r.get("id")==sys.argv[2]),None)
    print("absent" if row is None else row.get("state", "missing"))
elif field=="active": print(json.dumps([r.get("id") for r in v.get("active",[])]))
elif field=="snoozed": print(json.dumps([r.get("id") for r in v.get("snoozed",[])]))
else: print(json.dumps(v.get(field)))
' "$@"
}

jarvis_asks_ready() {
  expect_poll "the console reads canonical asks from the package" ready jarvis_asks_read kind
  # The ready snapshot follows bootstrap. Controls and receipts must use
  # this exact live daemon world's Home, never the shell's separate copy.
  read -r jarvis_asks_home <"$jarvis_asks_handoff" || return 1
  [[ -f $jarvis_asks_home/.owner-asks-fixture.json ]] || return 1
}
jarvis_asks_refresh() { ipc vgs.jarvis invoke owner-asks-refresh ''; }
# The console's Tabs, `1` on a console with tabs and `0` on one whose
# History and Needs you open as panels from its header. A screenshot
# baseline's before run drives the base revision's tabbed console with
# this scene file.
jarvis_console_tabbed() {
  ipc smoke itemValues window vgs.jarvis Tabs unreadCounts | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'
}
# Show Chat, or open the Needs you or History panel from its header icon
# and wait for it to come to rest; on a tabbed console, click the tab.
jarvis_console_view() { # chat|needs|history
  local tabs panel label
  case $1 in
    chat) label=Chat ;;
    needs) label="Needs you" ;;
    history) label=History ;;
    *) echo "jarvis_console_view: view=$1 unknown" >&2; return 1 ;;
  esac
  tabs="$(jarvis_console_tabbed)" || return 1
  if [[ $tabs == 1 ]]; then
    click_item window:Jarvis window vgs.jarvis QQuickTabButton "$label"
    return
  fi
  [[ $tabs == 0 ]] || { echo "jarvis_console_view: tabs=$tabs" >&2; return 1; }
  panel="$(ipc smoke readInstance window vgs.jarvis panel | py_reply 'import json,sys; print(json.load(sys.stdin) or "chat")')" || return 1
  [[ $panel != "$1" ]] || return 0
  # The open panel's scrim covers the header, so it closes first.
  if [[ $panel != chat ]]; then
    click_item window:Jarvis window vgs.jarvis IconButton Close || return 1
    expect_poll "the $panel panel closes" '""' ipc smoke readInstance window vgs.jarvis panel
  fi
  [[ $1 != chat ]] || return 0
  click_item window:Jarvis window vgs.jarvis IconButton "$label" || return 1
  expect_poll "the $label panel comes to rest" 1 ipc smoke readMatchingDescendant window vgs.jarvis SidePanel objectName "${1}Panel" progress
}
# An ask's actions are IconButtons the probe finds by their label.
jarvis_asks_action() { # QUESTION ACTION
  ipc smoke revealScopedText window vgs.jarvis MessageRow "$1" IconButton "$2" >/dev/null || return 1
  click_scoped_in window:Jarvis window vgs.jarvis MessageRow "$1" IconButton "$2"
}
# The partial read's one notice: `true` while exactly one shows.
jarvis_asks_unread_notice() {
  ipc smoke itemValues window vgs.jarvis Callout objectName,visible | py_reply 'import json,sys; print(str(sum(1 for r in json.load(sys.stdin) if r.get("objectName")=="askUnreadNotice" and r.get("visible"))==1).lower())'
}
# `none` while no text the console's pane draws holds an unread source
# summary of the partial fixture, else `shown`.
jarvis_asks_raw_sources() {
  ipc smoke itemTexts window vgs.jarvis Pane | py_reply 'import json,sys; texts=[t for row in json.load(sys.stdin) for t in row]; print("shown" if any("ssh:" in t or "more unread sources" in t for t in texts) else "none")'
}
jarvis_asks_list_calls_after() { # COUNT
  local now
  now="$(jarvis_asks_calls list count)" || return 1
  if (( now > $1 )); then echo more; else echo "$now"; fi
}
# `shown` while the shown ask row that draws QUESTION holds a shown TYPE
# reading TEXT, which the probe answers as its box, four numbers; else the
# reply's word, such as the probe's `absent` or py_reply's `empty`, and a
# reply that is neither fails the read. An ask row draws its question in
# its body and sets no title. The read scrolls nothing, so a poll can repeat it.
jarvis_asks_row_shows() { # QUESTION TYPE TEXT
  ipc smoke scopedWindowGeometry window vgs.jarvis MessageRow "$1" "$2" "$3" | py_reply '
import json,sys
box=json.load(sys.stdin)
assert isinstance(box,list) and len(box)==4 and all(type(v) in (int,float) for v in box), box
print("shown")'
}
jarvis_asks_badge() {
  ipc smoke itemValues "$(bar_key)" vgs.jarvis QQuickLoader objectName,active,item.text,item.displayedText | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("objectName")=="bar-item-count"]
if len(rows)!=1:
    print("count-loaders="+str(len(rows)))
elif not rows[0].get("active"):
    print("absent")
elif rows[0].get("item.text")!=rows[0].get("item.displayedText"):
    print("count-draw-mismatch")
else:
    print(rows[0].get("item.text"))
'
}
# The console's own count of the asks still on the person, as its header
# badge draws it, or `absent` while it shows none; on a tabbed console, the
# Needs you tab's count.
jarvis_asks_needs_count() {
  local tabs
  tabs="$(jarvis_console_tabbed)" || return 1
  if [[ $tabs == 1 ]]; then
    ipc smoke itemValues window vgs.jarvis Tabs unreadCounts | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["unreadCounts"].get("Needs you", "absent"))'
    return
  fi
  ipc smoke itemValues window vgs.jarvis Badge objectName,visible,text | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("objectName")=="needsCount"]
print("badges="+str(len(rows)) if len(rows)!=1 else rows[0]["text"] if rows[0].get("visible") else "absent")'
}
# The action ids the shown History task row for GOAL offers, its own Open
# and Stop, read from the row itself: no selection stands between them. A
# History panel row holds its task as `row`; a tabbed console's row is
# titled with the goal.
jarvis_console_task_actions() { # GOAL
  ipc smoke itemValues window vgs.jarvis MessageRow visible,title,row.goal,actions | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r.get("visible") and sys.argv[1] in (r.get("title"), r.get("row.goal"))]
print(json.dumps([a["id"] for a in rows[0]["actions"]]) if len(rows)==1 else "rows="+str(len(rows)))' "$1"
}

jarvis_history_filter() { # All|Conversations|Coding tasks|Problems|Answered
  local current
  current="$(ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
  click_in window:Jarvis window vgs.jarvis ResultsFilter "$current" || return 1
  expect_poll "the History filter opens" true ipc smoke readShownDescendant window vgs.jarvis ResultsFilter listOpen
  jarvis_console_list_click "$1" || return 1
  expect_poll "the History filter chooses $1" "\"$1\"" ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
}
# jarvis_console_list_click TEXT: one click on the open list's entry TEXT
# once it reports the pointer at two readings in a row at one box, as
# point_item settles. popupItemGeometry answers a popup of this toplevel in
# the Jarvis window's frame, which at_centre places with the window
# (settings.sh info_link_click). click_item's popup lookup adds no surface
# position (control_box), so on the console it aimed at window coordinates
# as screen ones: no entry was chosen and the open list kept the keyboard.
# The pointer moves one pixel apart each try, so each move is a motion.
jarvis_console_list_click() { # TEXT
  local rect="" seen="" x="" y="" held=0 i
  smoke_poll_tries 100
  for i in $(seq 1 "$smoke_poll_n"); do
    rect="$(ipc smoke popupItemGeometry window vgs.jarvis "" "" MenuItem "$1")" || return 1
    if [[ $rect != \[* ]]; then held=0; seen=""; sleep 0.1; continue; fi
    if [[ $rect != "$seen" ]]; then
      held=0; seen="$rect"
      read -r x y < <(at_centre window:Jarvis "$rect") || return 1
    fi
    hover "$((x + i % 2))" "$y" || return 1
    if [[ $(ipc smoke popupItemHovered window vgs.jarvis "" "" MenuItem "$1") == true ]]; then held=$((held + 1)); else held=0; fi
    if (( held >= 2 )) && [[ $(ipc smoke popupItemGeometry window vgs.jarvis "" "" MenuItem "$1") == "$seen" ]]; then click "$((x + i % 2))" "$y"; return; fi
    sleep 0.1
  done
  echo "jarvis_console_list_click: no hovered entry $1: $rect" >&2
  return 1
}

jarvis_asks_picker_open() { ipc smoke readShownDescendant window vgs.jarvis DateField pickerOpen; }
jarvis_asks_editor() { ipc smoke readInstance window vgs.jarvis editingAction; }
jarvis_asks_editing() { ipc smoke readInstance window vgs.jarvis editingAsk | py_reply 'import json,sys; print("closed" if json.load(sys.stdin) is None else "open")'; }
jarvis_asks_button_focus() { # LABEL
  ipc smoke itemValues window vgs.jarvis Button text,activeFocus | py_reply 'import json,sys; print(str(any(r.get("text")==sys.argv[1] and r.get("activeFocus") for r in json.load(sys.stdin))).lower())' "$1"
}
jarvis_asks_button_reason() { # LABEL
  ipc smoke itemValues window vgs.jarvis Button text,disabledReason | py_reply 'import json,sys; rows=[r for r in json.load(sys.stdin) if r.get("text")==sys.argv[1]]; print(json.dumps(rows[0].get("disabledReason")) if len(rows)==1 else "buttons="+str(len(rows)))' "$1"
}

# Cover real dialogs as well as the independent package-boundary checks.
# The Later path chooses with the existing calendar and time controls; it
# never types a command or requires the date library's storage format.
jarvis_asks_ui_path() {
  jarvis_console_view needs || fail "opening Needs you failed"
  expect_poll "Needs you shares the canonical bar count" 3 jarvis_asks_badge
  # The contract check's accepted Reply to the briefing ask stays in the
  # service's answered record, which outlives a page and the console
  # window, so the header leaves that ask out of the bar's count.
  expect_poll "the header count leaves out the ask already replied to" 2 jarvis_asks_needs_count
  jarvis_asks_action "Choose the voice for tomorrow's briefing" Reply || fail "opening the original ask's Reply failed"
  expect_poll "Reply gives its editor keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
  expect "an empty reply explains why Send reply is unavailable" '"Write your reply first."' jarvis_asks_button_reason "Send reply"
  type_keys -k Tab || fail "tabbing from the empty reply failed"
  expect_poll "the disabled Send reply remains reachable" true jarvis_asks_button_focus "Send reply"
  type_keys -k Tab || fail "tabbing to Reply Cancel failed"
  expect_poll "Reply Cancel is reachable" true jarvis_asks_button_focus Cancel
  type_keys -k Tab || fail "cycling Reply back to its editor failed"
  expect_poll "Reply cycles back to its editor" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
  type_keys "Answer from Needs you" || fail "typing the original-thread reply failed"
  expect_poll "a typed reply enables Send reply" '""' jarvis_asks_button_reason "Send reply"
  type_keys -k Tab -k Return || fail "sending the original-thread reply by keyboard failed"
  expect_poll "Reply closes only after its canonical answer" closed jarvis_asks_editing
  expect_poll "Reply reaches the package once" 1 jarvis_asks_calls reply count
  expect "Reply preserves its original-thread text through stdin" '"Answer from Needs you"' jarvis_asks_call_text reply
  jarvis_asks_action "Restart px13 after its update" "Mark done" || fail "claiming Mark done for the task failed"
  expect_poll "Done shows canonical checking" checking jarvis_asks_read row fleet-update
  expect_poll "the checking task leaves the bar count" 2 jarvis_asks_badge
  jarvis_asks_action "Review the console design" Snooze || fail "opening the tracker ask's Snooze failed"
  expect_poll "Later opens its date editor" '"later"' jarvis_asks_editor
  expect_poll "Later focuses its date field" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Down || fail "opening Later's calendar by keyboard failed"
  expect_poll "Later's calendar opens" true jarvis_asks_picker_open
  type_keys -k Right -k Return || fail "choosing a future calendar day failed"
  expect_poll "choosing a day closes the calendar" false jarvis_asks_picker_open
  expect_poll "the calendar returns focus to the date field" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Tab -k Down || fail "choosing Later's return time failed"
  expect_poll "Later chooses a readable return time" '"Noon"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
  type_keys -k Tab || fail "reaching Snooze from the return time failed"
  expect_poll "Later's Snooze button is reachable" true jarvis_asks_button_focus Snooze
  type_keys -k Return || fail "snoozing by keyboard failed"
  expect_poll "Snooze closes only after its canonical answer" closed jarvis_asks_editing
  expect_poll "Later publishes its snoozed row" snoozed jarvis_asks_read row tracker-design
  expect_poll "Later updates the canonical counts" '[2, 1]' jarvis_asks_read counts
  # The bar counts the replied ask, which the snapshot does not mark, and
  # leaves out the checking task and the snoozed ask.
  expect_poll "the bar badge excludes the snoozed and the checking asks" 1 jarvis_asks_badge
  # The replied ask and the checking task wait on their askers, so no
  # active ask is still on the person.
  expect_poll "the header count counts no ask that waits on its asker" absent jarvis_asks_needs_count
  click_item window:Jarvis window vgs.jarvis Checkbox "Show snoozed" || fail "showing the canonical snoozed asks failed"
  expect_poll "the snoozed asks show" true ipc smoke readInstance window vgs.jarvis snoozedExpanded
  expect_poll "the visible snoozed row uses the canonical state" shown jarvis_asks_row_shows "Review the console design" Badge Snoozed
  jarvis_asks_control --seed 3
  expect "the UI path restores its three asks" ok jarvis_asks_refresh
  expect_poll "the refresh publishes the restored counts" '[3, 0]' jarvis_asks_read counts
  jarvis_asks_control --mode partial
  expect "a partial read starts with a refresh" ok jarvis_asks_refresh
  expect_poll "the partial read carries its unread sources" 9 jarvis_asks_unread_count
  expect_poll "one notice says the list may be incomplete" true jarvis_asks_unread_notice
  expect "no unread source shows outside Details" none jarvis_asks_raw_sources
  local lists
  lists="$(jarvis_asks_calls list count)" || fail "reading the package's list calls failed"
  click_scoped_in window:Jarvis window vgs.jarvis Callout "Questions from vg-control and vg-build could not be loaded, so this list may be incomplete." RowAction Retry \
    || fail "pressing the partial notice's Retry failed"
  expect_poll "Retry reads the asks again" more jarvis_asks_list_calls_after "${lists:-0}"
  jarvis_asks_control --mode ready
  expect "the UI path clears its partial read" ok jarvis_asks_refresh
  expect_poll "a whole read drops the notice" false jarvis_asks_unread_notice
  jarvis_console_view chat || fail "returning to Chat after asks failed"
}
jarvis_asks_unread_count() { jarvis_asks_read unread | py_reply 'import json,sys; v=json.load(sys.stdin); print(len(v) if isinstance(v,list) else "none")'; }
jarvis_asks_calls() { # VERB FIELD
  python3 - "$jarvis_asks_home/.owner-asks-fixture-calls.jsonl" "$1" "$2" <<'PYASKCALLS'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
rows=[json.loads(line) for line in p.read_text().splitlines()] if p.exists() else []
rows=[row for row in rows if len(row.get("argv", []))>1 and row["argv"][1]==sys.argv[2]]
if sys.argv[3]=="count": print(len(rows))
elif not rows: print("absent")
else:
    row=rows[-1]
    print(json.dumps(row.get("input")))
PYASKCALLS
}

# Exercise the actual daemon/package boundary. These requests deliberately
# use the public IPC, not a fixture-only method on the production view.
jarvis_asks_request() { # ACTION ID TEXT [UNTIL]
  local request
  request="$(ipc smoke jarvisProcess | py_reply '
import json,sys,uuid
v=json.load(sys.stdin)["status"]["ownerAsks"]
row=next(r for r in v["active"]+v["snoozed"] if r["id"]==sys.argv[2])
print(json.dumps({"action":sys.argv[1],"id":row["id"],"requestId":"smoke-"+str(uuid.uuid4()),
    "expectedRevision":row["revision"],"text":sys.argv[3],"until":sys.argv[4] if len(sys.argv)>4 else None}))
' "$@")" || return 1
  # expect executes its command in a subshell; retain request identity in
  # the private fixture Home rather than relying on a shell assignment.
  printf '%s\n' "$request" >"$jarvis_asks_home/.owner-asks-smoke-request.json" || return 1
  ipc vgs.jarvis invoke owner-ask-action "$request"
}

jarvis_asks_answer() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
from pathlib import Path
v=json.load(sys.stdin).get("status",{}).get("ownerAskAnswer")
request=json.loads(Path(sys.argv[1]).read_text())
answer="waiting"
if isinstance(v,dict) and isinstance(v.get("request"),dict) and v["request"].get("requestId")==request["requestId"]:
    if v.get("kind") in ("unknown","not-sent"): answer=v["kind"]
    elif v.get("kind")=="answered" and isinstance(v.get("result"),dict) and v["result"].get("requestId")==request["requestId"]:
        answer=v["result"].get("kind","waiting")
print(answer)
' "$jarvis_asks_home/.owner-asks-smoke-request.json"
}

jarvis_asks_page() { # VIEW next|first
  local request
  request="$(ipc smoke jarvisProcess | py_reply '
import json,sys
v=json.load(sys.stdin)["status"]["ownerAsks"]
view=sys.argv[1]
print(json.dumps({"view":view,"cursor":v[view+"NextCursor"] if sys.argv[2]=="next" else None,"expectedRevision":v["revision"]}))
' "$@")" || return 1
  ipc vgs.jarvis invoke owner-asks-page "$request"
}

jarvis_asks_tomorrow() {
  python3 -c 'from datetime import datetime,timedelta,timezone; print((datetime.now(timezone.utc)+timedelta(days=1)).isoformat(timespec="seconds").replace("+00:00","Z"))'
}

jarvis_asks_states() {
  expect "Done sends evidence through the package boundary" ok jarvis_asks_request done fleet-update "px13 is back after its restart."
  expect_poll "the package accepts Done for this exact request" accepted jarvis_asks_answer
  expect_poll "Done stays checking until the package verifies it" checking jarvis_asks_read row fleet-update
  expect_poll "checking retains all three active asks" '[3, 0]' jarvis_asks_read counts
  local until
  until="$(jarvis_asks_tomorrow)" || return 1
  expect "Later sends the chosen date through the package boundary" ok jarvis_asks_request later tracker-design "" "$until"
  expect_poll "the package accepts Later for this exact request" accepted jarvis_asks_answer
  expect_poll "Later moves the ask into the canonical snoozed page" snoozed jarvis_asks_read row tracker-design
  expect_poll "the canonical count excludes the snoozed ask" '[2, 1]' jarvis_asks_read counts
}

jarvis_asks_contract_check() {
  jarvis_asks_ready
  expect_poll "the initial count comes from the package" '[3, 0]' jarvis_asks_read counts
  expect "Reply sends owner text through the package boundary" ok jarvis_asks_request reply jarvis-briefing $'Use the existing voice.\nKeep this reply in the briefing thread.'
  expect_poll "the package accepts Reply for this exact request" accepted jarvis_asks_answer
  jarvis_asks_ready
  expect "the package receives reply text through JSON stdin" $'"Use the existing voice.\\nKeep this reply in the briefing thread."' jarvis_asks_call_text reply
  jarvis_asks_states
  jarvis_asks_control --verify fleet-update
  expect "a package verification refresh is requested" ok jarvis_asks_refresh
  expect_poll "the package alone closes the verified ask" absent jarvis_asks_read row fleet-update
  expect_poll "verification changes the canonical active count" '[1, 1]' jarvis_asks_read counts

  jarvis_asks_control --seed 7
  expect "paging starts with a canonical refresh" ok jarvis_asks_refresh
  expect_poll "a backlog larger than one page stays available" '[7, 0]' jarvis_asks_read counts
  expect_poll "the first bounded page contains three asks" '["jarvis-briefing", "tracker-design", "fleet-update"]' jarvis_asks_read active
  expect "the next bounded page is requested" ok jarvis_asks_page active next
  expect_poll "the next page replaces the visible rows" '["ask-3", "ask-4", "ask-5"]' jarvis_asks_read active
  expect "paging preserves the full canonical count" '[7, 0]' jarvis_asks_read counts
  expect "the first bounded page is requested again" ok jarvis_asks_page active first
  expect_poll "returning to first restores its rows" '["jarvis-briefing", "tracker-design", "fleet-update"]' jarvis_asks_read active

  # This malformed source control is distinct from an empty successful list.
  # It returns exit 0 and therefore plants no process-error excuse.
  jarvis_asks_control --mode malformed
  expect "a malformed package response is refreshed" ok jarvis_asks_refresh
  expect_poll "an unreadable source is unavailable rather than zero asks" unavailable jarvis_asks_read kind
  jarvis_asks_control --seed 3
  expect "the capture fixture restores its original three asks" ok jarvis_asks_refresh
  jarvis_asks_ready
}

jarvis_asks_call_text() { # VERB
  jarvis_asks_calls "$1" input | python3 -c 'import json,sys; value=json.load(sys.stdin); print(json.dumps(value["text"]))'
}
