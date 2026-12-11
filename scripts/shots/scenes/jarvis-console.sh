# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-console_ships() { ships_plugin vgs.jarvis; }

# Jarvis Console over the scripted daemon fixture. It mutates only the
# sandbox copy of the daemon and engine, then restores them before leaving.
scene_jarvis-console() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local before_backend="$sandbox/jarvis-console-$1-jarvisd-before.js"
  local before_engine="$sandbox/jarvis-console-$1-engine-before.js"
  local before_config="$sandbox/jarvis-console-$1-config-before.json"
  local gates="$sandbox/jarvis-console-$1-gates" startup_gate="$sandbox/jarvis-console-$1-startup-gate"
  local startup_seen="$sandbox/jarvis-console-$1-startup-seen"
  cp -- "$backend" "$before_backend"
  cp -- "$engine" "$before_engine"
  cp -- "$home/.config/vgshell/shell.json" "$before_config"
  mkdir -p -- "$gates"
  jarvis_console_last() {
    ipc smoke jarvisProcess | py_reply '
import json,sys
s=json.load(sys.stdin)["status"].get("conversation", [])
print("none" if not s else s[-1]["role"]+":"+s[-1]["text"]+":"+s[-1]["stage"])
'
  }
  jarvis_console_lifetime() { ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["lifetime"]["kind"])'; }
  jarvis_console_approval() {
    ipc smoke jarvisProcess | py_reply '
import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else a["kind"])
'
  }
  jarvis_console_voice_mute() { ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["state"]["voiceMute"]["kind"])'; }
  jarvis_console_focused() {
    ipc smoke itemValues window vgs.jarvis TextArea activeFocus | py_reply '
import json,sys
print("true" if any(row.get("activeFocus") is True for row in json.load(sys.stdin)) else "false")
'
  }
  jarvis_console_field_text() { ipc smoke readShownDescendant window vgs.jarvis TextArea text; }
  jarvis_console_summon() {
    expect "the Jarvis console summons" ok ipc shell summon window vgs.jarvis '{}'
    expect_poll "the Jarvis console maps" 1 window_count Jarvis
    expect_poll "the Jarvis console text field has focus" true jarvis_console_focused
  }
  jarvis_setup_requirements
  "$node_bin" "$checkout/scripts/fixtures/jarvis/prepare.js" --gate-daemon "$backend" "$startup_gate" "$startup_seen"
  tree_rescan "the Jarvis gated daemon is scanned"
  expect "enabling vgs.jarvis for the not-ready console image is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis gated daemon starts" starting jarvis_console_lifetime
  jarvis_console_summon
  park_pointer
  take_posed "jarvis-console-$1-not-ready"
  expect "the Jarvis console hides after the not-ready image" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after the not-ready image is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the not-ready image" absent ipc smoke jarvisProcess
  jarvis_scripted_restore "$before_backend" "$before_engine"

  jarvis_asks_fixture "$checkout"
  expect "the package fixture Home is selected for console images" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$backend"
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --console-data "$backend"
  tree_rescan "the Jarvis scripted daemon is scanned"
  expect "enabling vgs.jarvis for console images is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis scripted daemon answers hello" ready jarvis_started
  jarvis_console_summon
  park_pointer
  take_posed "jarvis-console-$1-empty"
  type_keys "Draft message for Jarvis" || fail "typing a Jarvis console draft failed"
  expect_poll "the Jarvis console draft is shown" '"Draft message for Jarvis"' jarvis_console_field_text
  park_pointer
  take_posed "jarvis-console-$1-draft"
  type_keys -M ctrl a -m ctrl -k BackSpace || fail "clearing the Jarvis console draft failed"
  expect_poll "the Jarvis console draft clears" '""' jarvis_console_field_text
  expect "the Jarvis console IPC says a typed turn" ok ipc vgs.jarvis invoke say "typed from console"
  expect_poll "the Jarvis console shows the typed user line" "user:typed from console:final" jarvis_console_last
  park_pointer
  take_posed "jarvis-console-$1-thinking"
  : >"$gates/approve-action"
  expect_poll "the Jarvis console turn holds a drawn confirmation" drawn jarvis_console_approval
  park_pointer
  take_posed "jarvis-console-$1-confirming"
  expect "the Jarvis console confirmation stops" ok ipc vgs.jarvis invoke stop ''
  expect_poll "the stopped confirmation ends" none jarvis_console_approval
  # A refused say sends nothing, so the poll sends the turn once.
  expect_poll "the Jarvis console IPC says the typed turn again" ok ipc vgs.jarvis invoke say "typed from console"
  expect_poll "the Jarvis console shows the repeated typed line" "user:typed from console:final" jarvis_console_last
  : >"$gates/brain"
  expect_poll "the Jarvis console shows the scripted reply" "assistant:scripted utterance:partial" jarvis_console_last
  park_pointer
  take_posed "jarvis-console-$1-reply"
  jarvis_console_approved_sheets "$1"
  jarvis_console_long_card_sheet "$1"
  expect "the Jarvis console mutes Jarvis's voice" ok ipc vgs.jarvis invoke voice-mute ''
  expect_poll "muted Jarvis reaches the console" on jarvis_console_voice_mute
  # The README images are cut from this shot, so it waits for rest chrome:
  # the tour above leaves the scroll bar fading.
  take "jarvis-console-$1-muted"
  record_item "jarvis-console-$1-muted" "$(surface_box window:Jarvis)"
  jarvis_console_answered_sheet "$1"
  expect "the Jarvis console hides after its images" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after its console images is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after its console images" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  user_config_restore "$before_config"
  expect "the console capture restores the selected Home" ok ipc shell reloadConfig
  jarvis_restore_requirements
  jarvis_scripted_restore "$before_backend" "$before_engine"
  tree_rescan "the stock Jarvis files are scanned after console images"
  jarvis_notice_close
}

# These are production views: only the package command and scripted brain
# are fixtures. State poses are driven through the same canonical IPC that
# a user action uses; the smoke row separately owns dialog/keyboard paths.
jarvis_console_approved_sheets() { # MODE
  jarvis_console_ask_kind() { ipc smoke readInstance window vgs.jarvis activeAsks | py_reply 'import json,sys; v=next(r for r in json.load(sys.stdin) if r["what"]==sys.argv[1]); print(v["kind"]+":"+v["state"])' "$1"; }
  jarvis_asks_ready
  jarvis_console_view chat || fail "opening Chat for its image failed"
  park_pointer
  take_posed "jarvis-console-$1-now"
  jarvis_console_view needs || fail "opening Needs you for its image failed"
  expect_poll "the primary Needs you image has three canonical asks" '[3, 0]' jarvis_asks_read counts
  expect_poll "the bar badge shows the same three asks" 3 jarvis_asks_badge
  park_pointer
  take_posed "jarvis-console-$1-needs-you"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Restart px13 after its update" IconButton Snooze >/dev/null || fail "revealing the task row's actions failed"
  park_pointer
  take_posed "jarvis-console-$1-needs-you-bottom"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Review the console design" IconButton Snooze >/dev/null || fail "revealing the tracker-item ask failed"
  expect_poll "the tracker-item ask stands open at rest" tracker-item:open jarvis_console_ask_kind "Review the console design"
  # Every card's Snooze shares its tooltip, so the read asks whether any is open.
  jarvis_console_tip_open() { ipc smoke itemValues window vgs.jarvis Tooltip text,opened | py_reply 'import json,sys; print(str(any(r.get("text")==sys.argv[1] and r.get("opened") is True for r in json.load(sys.stdin))).lower())' "$1"; }
  point_item "scoped:Jarvis" window vgs.jarvis MessageRow "Review the console design" IconButton Snooze >/dev/null \
    || fail "resting the pointer on the tracker-item ask's Snooze failed"
  expect_poll "the tracker-item ask's Snooze says what it does" true jarvis_console_tip_open "Hide this question until a time you choose. Nothing is sent."
  take_posed "jarvis-console-$1-needs-you-tracker"
  park_pointer
  jarvis_console_needs_top || fail "returning Needs you to its top failed"
  jarvis_console_unread_sheet "$1"
  jarvis_console_ask_dialog_sheets "$1"
  jarvis_console_needs_top || fail "returning Needs you to its top after dialog images failed"
  jarvis_console_reply_sheets "$1"
  jarvis_console_refused_sheet "$1"
  jarvis_console_needs_top || fail "returning Needs you to its top after the reply images failed"
  jarvis_console_recovery_sheet "$1"
  jarvis_console_checking_sheet "$1"
  jarvis_asks_states
  expect_poll "the state image badge excludes its snoozed and checking asks" 1 jarvis_asks_badge
  expect_poll "the state image counts no ask that waits on its asker" absent jarvis_asks_needs_count
  click_item window:Jarvis window vgs.jarvis Checkbox "Show snoozed" || fail "opening the snoozed state for its image failed"
  expect_poll "the state image includes its snoozed asks" true ipc smoke readInstance window vgs.jarvis snoozedExpanded
  park_pointer
  take_posed "jarvis-console-$1-needs-you-states"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Review the console design" IconButton Snooze >/dev/null || fail "revealing the snoozed date and actions failed"
  expect_poll "the scrolled snoozed image retains count one" 1 jarvis_asks_badge
  park_pointer
  take_posed "jarvis-console-$1-needs-you-states-bottom"
  jarvis_console_view history || fail "opening History for its image failed"
  park_pointer
  take_posed "jarvis-console-$1-history"
  # The oldest coding task, the failed one, a third of the way down the
  # list, with the problems under it.
  [[ $(ipc smoke revealText window vgs.jarvis DisplayedText "Build the settings page") != absent ]] \
    || fail "revealing History's oldest task and the problems failed"
  park_pointer
  take_posed "jarvis-console-$1-history-bottom"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Check keyboard navigation" Button Stop >/dev/null || fail "revealing a History task row's actions failed"
  expect_poll "a running task's row shows its own Open and Stop" '["open", "stop"]' jarvis_console_task_actions "Check keyboard navigation"
  take "jarvis-console-$1-history-tasks"
  # The first problem row, whichever record is newest: its sentence, its
  # cause and the action its link takes.
  local problem_title="" problem_action=""
  { IFS= read -r problem_title && IFS= read -r problem_action; } < <(ipc smoke itemValues window vgs.jarvis MessageRow visible,sender,title,bodyText,linkText | py_reply '
import json,sys
row=[r for r in json.load(sys.stdin) if r.get("visible") and r.get("sender")=="Jarvis" and r.get("title") and r.get("linkText")][0]
assert row["bodyText"]
print(row["title"]); print(row["linkText"])
') || fail "the first History problem holds no sentence, cause and action"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "$problem_title" LinkText "$problem_action" >/dev/null || fail "revealing the first History problem failed"
  take "jarvis-console-$1-history-problems"
  jarvis_console_history_top || fail "returning History to its search and grouping failed"
  local filter_text
  filter_text="$(ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText | py_reply 'import json,sys; print(json.load(sys.stdin))')" \
    || fail "reading the result filter's choice failed"
  click_in window:Jarvis window vgs.jarvis ResultsFilter "$filter_text" || fail "opening the result filter for its image failed"
  expect_poll "History opens its result-type choices" true ipc smoke readShownDescendant window vgs.jarvis ResultsFilter listOpen
  park_pointer
  take_posed "jarvis-console-$1-history-filter-open"
  type_keys -k Escape || fail "closing the result filter after its image failed"
  expect_poll "History closes its result-type choices" false ipc smoke readShownDescendant window vgs.jarvis ResultsFilter listOpen
  jarvis_console_conversation_sheet "$1"
  jarvis_console_view chat || fail "returning to Chat after console images failed"
}

# Needs you at its top: the count line, which holds Show snoozed, a third
# of the way down a view it cannot scroll past.
jarvis_console_needs_top() {
  [[ $(ipc smoke revealText window vgs.jarvis Checkbox "Show snoozed") != absent ]]
}
# History's list at its top: under the search on a tabbed console, the
# History panel's first group, Today, otherwise.
jarvis_console_history_top() {
  local tabs
  tabs="$(jarvis_console_tabbed)" || return 1
  if [[ $tabs == 1 ]]; then
    ipc smoke scrollTo window vgs.jarvis 0 >/dev/null
  else
    [[ $(ipc smoke revealText window vgs.jarvis DisplayedText Today) != absent ]]
  fi
}

# The newest conversation opened from History, read-only: on a tabbed
# console in History, otherwise in Chat. Escape returns from it.
jarvis_console_conversation_sheet() { # MODE
  local tabs
  tabs="$(jarvis_console_tabbed)" || fail "reading whether the console has tabs failed"
  if [[ $tabs == 1 ]]; then
    click_item window:Jarvis window vgs.jarvis DeviceRow "typed from console" || fail "opening a conversation from History failed"
  else
    # The newest conversation's row is the first with Open: Chat's own turns
    # under the panel draw the same words.
    click_item window:Jarvis window vgs.jarvis LinkText Open || fail "opening a conversation from History failed"
  fi
  expect_poll "the conversation shows read-only" true ipc smoke readInstance window vgs.jarvis readingHistory
  park_pointer
  take_posed "jarvis-console-$1-history-conversation"
  type_keys -k Escape || fail "leaving the opened conversation failed"
  expect_poll "Escape leaves the opened conversation" false ipc smoke readInstance window vgs.jarvis readingHistory
}

# After every paired take, and only on a console whose History filter
# lists Answered, which the base revision's has not: one Reply through the
# package boundary, then History's Answered list.
jarvis_console_answered_sheet() { # MODE
  local answered
  jarvis_console_view history || fail "opening History for the answered image failed"
  answered="$(ipc smoke readShownDescendant window vgs.jarvis ResultsFilter model | py_reply 'import json,sys; print(str("Answered" in json.load(sys.stdin)).lower())')" \
    || fail "reading the History filter's choices failed"
  if [[ $answered != true ]]; then
    jarvis_console_view chat || fail "returning to Chat without an answered image failed"
    return 0
  fi
  expect "the answered image sends Reply through the package boundary" ok jarvis_asks_request reply jarvis-briefing "Keep the briefing at nine."
  expect_poll "the package accepts the answered image's Reply" accepted jarvis_asks_answer
  jarvis_history_filter Answered || fail "choosing Answered for its image failed"
  expect_poll "Answered lists the reply" shown jarvis_asks_row_shows "Choose the voice for tomorrow's briefing" Label "You replied: Keep the briefing at nine."
  park_pointer
  take_posed "jarvis-console-$1-history-answered"
  jarvis_console_view chat || fail "returning to Chat after the answered image failed"
}

jarvis_console_ask_dialog_sheets() { # MODE
  jarvis_asks_action "Choose the voice for tomorrow's briefing" Reply || fail "opening the Reply dialog for images failed"
  expect_poll "the Reply dialog gives its field keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
  expect "the empty Reply dialog explains its disabled Send" '"Write your reply first."' jarvis_asks_button_reason "Send reply"
  type_keys -k Tab || fail "reaching the disabled Send reply for its image failed"
  expect_poll "the disabled Send reply takes keyboard focus" true jarvis_asks_button_focus "Send reply"
  expect_poll "the disabled Reply reason is visible" true ipc smoke readMatchingDescendant window vgs.jarvis Tooltip text "Write your reply first." opened
  park_pointer
  take_posed "jarvis-console-$1-reply-empty"
  type_keys -M shift -k Tab -m shift || fail "returning to the Reply field failed"
  type_keys "Use the current voice for tomorrow's briefing." || fail "typing the Reply draft for its image failed"
  expect_poll "the Reply draft enables Send reply" '""' jarvis_asks_button_reason "Send reply"
  park_pointer
  take_posed "jarvis-console-$1-reply-draft"
  type_keys -k Tab -k Tab -k Return || fail "cancelling the Reply draft by keyboard failed"
  expect_poll "Cancel closes Reply without submitting it" closed jarvis_asks_editing
  expect "the cancelled Reply sends no package action" 0 jarvis_asks_calls reply count

  jarvis_asks_action "Review the console design" Snooze || fail "opening the Snooze dialog for images failed"
  expect_poll "the Later dialog opens its date editor" '"later"' jarvis_asks_editor
  expect_poll "the Later date field has keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Down || fail "opening the Later calendar for its image failed"
  expect_poll "the Later calendar is open" true jarvis_asks_picker_open
  park_pointer
  take_posed "jarvis-console-$1-later-calendar"
  type_keys -k Right -k Return || fail "choosing a future day for the Later image failed"
  expect_poll "the date choice closes the calendar" false jarvis_asks_picker_open
  expect_poll "the date choice returns focus to its field" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Tab -k Down || fail "choosing Noon for the Later image failed"
  expect_poll "the Later return time reads Noon" '"Noon"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
  park_pointer
  take_posed "jarvis-console-$1-later-selected"
  type_keys -k Tab -k Tab -k Return || fail "cancelling the Later choice by keyboard failed"
  expect_poll "Cancel closes Later without snoozing" closed jarvis_asks_editing
  expect "the cancelled Later sends no package action" 0 jarvis_asks_calls later count
  expect_poll "dialog images retain the three canonical active asks" '[3, 0]' jarvis_asks_read counts
}

# A Done whose receipt is lost: the package records it and answers nothing
# readable, so Needs you holds the request unconfirmed and shows it on the
# ask's card with Send again, which sends the same request once the
# package answers again, which confirms it from the recorded receipt.
jarvis_console_recovery_sheet() { # MODE
  jarvis_console_unconfirmed() { ipc smoke readInstance window vgs.jarvis unconfirmedRequest | py_reply 'import json,sys; v=json.load(sys.stdin); print("none" if v is None else v["action"]+":"+v["id"])'; }
  jarvis_console_recovery_shown() { ipc smoke readInstance window vgs.jarvis askRecoveryText | py_reply 'import json,sys; print(str(json.load(sys.stdin)!="").lower())'; }
  jarvis_asks_control --mode receipt-malformed || fail "losing the package receipt for the recovery image failed"
  expect "the recovery image sends Done through the package boundary" ok jarvis_asks_request done fleet-update "px13 is back after its restart."
  expect_poll "the lost receipt leaves Done unconfirmed" unknown jarvis_asks_answer
  expect_poll "Needs you holds the unconfirmed Done" done:fleet-update jarvis_console_unconfirmed
  expect_poll "Needs you shows its recovery line" true jarvis_console_recovery_shown
  take "jarvis-console-$1-needs-you-recovery"
  jarvis_asks_control --mode ready || fail "restoring the package receipt after the recovery image failed"
  click_item window:Jarvis window vgs.jarvis RowAction "Send again" || fail "sending the unconfirmed Done again failed"
  expect_poll "the retried Done is confirmed" accepted jarvis_asks_answer
  expect_poll "the confirmed Done leaves nothing to recover" none jarvis_console_unconfirmed
  expect_poll "the confirmed Done reads as checking" checking jarvis_asks_read row fleet-update
}

# A partial package read: one warning over the list, whose sources Details
# alone names. Ready mode restores the whole read.
jarvis_console_unread_sheet() { # MODE
  jarvis_asks_control --mode partial || fail "making the package read partial for the unread image failed"
  expect "the unread image refreshes the asks" ok jarvis_asks_refresh
  expect_poll "the unread image shows its one notice" true jarvis_asks_unread_notice
  expect "the unread image names no source outside Details" none jarvis_asks_raw_sources
  park_pointer
  take_posed "jarvis-console-$1-needs-you-unread"
  jarvis_asks_control --mode ready || fail "restoring the whole package read after the unread image failed"
  expect "the unread image's whole read is refreshed" ok jarvis_asks_refresh
  expect_poll "a whole read drops the unread notice" false jarvis_asks_unread_notice
}

# A Reply in flight on its card, then the same Reply confirmed: the card
# shows the person's words and waits for its asker. The package records the
# receipt and holds its answer until the command's deadline, so the console
# holds the Reply as sending, then unconfirmed; its Send again confirms it from
# the recorded receipt.
jarvis_console_reply_sheets() { # MODE
  local reply="Use the current voice for tomorrow's briefing."
  jarvis_console_sending() { ipc smoke readInstance window vgs.jarvis pendingAsk | py_reply 'import json,sys; print(str(json.load(sys.stdin)!="").lower())'; }
  jarvis_asks_control --mode receipt-timeout || fail "holding the package answer for the sending image failed"
  expect "the sending image sends Reply through the package boundary" ok jarvis_asks_request reply jarvis-briefing "$reply"
  expect_poll "Needs you holds the Reply in flight" true jarvis_console_sending
  park_pointer
  take_posed "jarvis-console-$1-needs-you-sending"
  expect_poll "the held Reply goes unconfirmed at its deadline" unknown jarvis_asks_answer
  jarvis_asks_control --mode ready || fail "restoring the package answer after the sending image failed"
  click_scoped_in window:Jarvis window vgs.jarvis MessageRow "Choose the voice for tomorrow's briefing" RowAction "Send again" \
    || fail "sending the unconfirmed Reply again failed"
  expect_poll "the retried Reply is confirmed" accepted jarvis_asks_answer
  expect_poll "the replied card shows the person's words" shown jarvis_asks_row_shows "Choose the voice for tomorrow's briefing" Label "You replied: $reply"
  expect_poll "the replied card waits for its asker" shown jarvis_asks_row_shows "Choose the voice for tomorrow's briefing" Badge "Waiting for Jarvis"
  park_pointer
  take_posed "jarvis-console-$1-needs-you-replied"
}

# The Done the recovery image confirmed: the task's card waits for its
# asker, as a replied card does.
jarvis_console_checking_sheet() { # MODE
  expect_poll "the checking card waits for its asker" shown jarvis_asks_row_shows "Restart px13 after its update" Badge "Waiting for the VGS overseer"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Restart px13 after its update" Badge "Waiting for the VGS overseer" >/dev/null \
    || fail "revealing the checking card failed"
  park_pointer
  take_posed "jarvis-console-$1-needs-you-checking"
  jarvis_console_needs_top || fail "returning Needs you to its top after the checking image failed"
}

# A Done the package refuses: the task's card shows the package's cause,
# and the person acts again from the same card.
jarvis_console_refused_sheet() { # MODE
  jarvis_asks_control --mode refuse || fail "making the package refuse for the refused image failed"
  expect "the refused image sends Done through the package boundary" ok jarvis_asks_request done fleet-update "px13 is back after its restart."
  expect_poll "the package refuses the Done" refused jarvis_asks_answer
  expect_poll "the task's card shows the refusal's cause" shown jarvis_asks_row_shows "Restart px13 after its update" Callout "This ask changed. Refresh before trying again."
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Restart px13 after its update" Callout "This ask changed. Refresh before trying again." >/dev/null \
    || fail "revealing the refused card failed"
  park_pointer
  take_posed "jarvis-console-$1-needs-you-refused"
  jarvis_asks_control --mode ready || fail "restoring the package answer after the refused image failed"
  jarvis_console_needs_top || fail "returning Needs you to its top after the refused image failed"
}

# A long Needs you ask, open, whose question is formatted text with each
# element the formatted-text rule sets (LinkText's markdown mode). The row
# is written into the fixture's own state, as its controls write it, and
# the package removes it after the image, so every other take reads the
# asks the tour left.
jarvis_console_long_card_sheet() { # MODE
  local first="Decision for you on the wallpaper download, when a download stops partway: with A the shell tries again by itself; with B you press Retry."
  local offset=absent dx dy
  python3 - "$jarvis_asks_home/.owner-asks-fixture.json" "$first" <<'PYLONGASK' || fail "adding the long ask for its image failed"
import json,sys
from pathlib import Path
path=Path(sys.argv[1]); state=json.loads(path.read_text())
question=sys.argv[2]+"""

**The setup (made up):** at 9:40 the theme Nord starts its wallpaper download. The network drops at 9:41 and the file stops at 60%. Today the background stays on the old picture and nothing says why.

# Two ways to recover

## A. Try again by itself

The shell tries again at 9:42, 9:44 and 9:48, then stops. Cost: a retry you never see.

## B. A Retry button

- A notice says the download stopped.
- **Retry** starts it again from 60%.
- Cost: one more notice to answer.

> The background never changes until the whole file is checked.

Both keep the part already downloaded in `wallpapers/nord.jpg.part`, as the log shows:

```
09:41 download stopped at 60%
09:42 retry 1 of 3: resumed at 60%
```

**Recommended:** A, because it needs nothing from you."""
row=dict(state["rows"][0], id="long-card", kind="jarvis-ask", what=question, state="open", snoozedUntil=None, revision="1",
    askedBy={"id":"overseer","name":"Shell overseer"}, link=None, threadRef="thread:long-card")
row.pop("statusText", None)
state["rows"].append(row); state["revision"]+=1
staged=path.with_name(path.name+".next"); staged.write_text(json.dumps(state)); staged.replace(path)
PYLONGASK
  expect "the long ask is refreshed" ok jarvis_asks_refresh
  expect_poll "the long ask reaches Needs you" open jarvis_asks_read row long-card
  jarvis_console_view needs || fail "opening Needs you for the long ask failed"
  # The question draws as Console.qml's AskText, a LinkText the probe's
  # exact type names do not match, so each read names the DisplayedText
  # query, which takes any LinkText whose text is TEXT (Probe.qml
  # matchesType, reads). A scope cannot find the card: a LinkText draws its
  # `plain`, which holds the More.. link after the first line.
  [[ $(ipc smoke revealText window vgs.jarvis DisplayedText "$first") != absent ]] || fail "revealing the long ask failed"
  # A Markdown text's spans hold their own line's top and height, which
  # click_link's line pitch does not read.
  smoke_poll_tries 100 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    offset="$(ipc smoke itemValues window vgs.jarvis DisplayedText visible,text,links,underlined | py_reply '
import json,sys
item=next((i for i in json.load(sys.stdin) if i["visible"] and i["text"]==sys.argv[1]), None)
index=None if item is None else next((n for n,l in enumerate(item["links"]) if l["words"]=="More.."), None)
span=None if index is None else next((s for s in item["underlined"] if s["index"]==index), None)
print("absent" if span is None else "%s %s" % ((span["left"]+span["right"])/2, span["top"]+span["height"]/2))' "$first")" || break
    [[ $offset != absent ]] && break
    sleep 0.1
  done
  [[ $offset != absent ]] || fail "the long ask draws no More.. link"
  read -r dx dy <<<"$offset" || fail "reading the long ask's More.. link failed"
  click_item window:Jarvis window vgs.jarvis DisplayedText "$first" "$dx" "$dy" || fail "opening the long ask failed"
  # Open, the card's question draws the whole ask in place of its first
  # line; every card holds a Show less, hidden while it is closed, so that
  # link names no card.
  jarvis_console_long_open() {
    ipc smoke itemValues window vgs.jarvis DisplayedText visible,text | py_reply '
import json,sys
texts=[i.get("text") for i in json.load(sys.stdin) if i.get("visible")]
print("open" if any(isinstance(t,str) and t.startswith(sys.argv[1]+"\n") for t in texts) else "closed")' "$first"
  }
  expect_poll "the long ask stands open" open jarvis_console_long_open
  park_pointer
  take_posed "jarvis-console-$1-needs-you-long"
  jarvis_asks_control --verify long-card || fail "removing the long ask failed"
  expect "the long ask's removal is refreshed" ok jarvis_asks_refresh
  expect_poll "the long ask leaves Needs you" absent jarvis_asks_read row long-card
  jarvis_console_view chat || fail "returning to Chat after the long ask failed"
}
