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
  jarvis_console_sized_sheets "$1"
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
# a user action uses; the smoke row separately owns the keyboard paths.
jarvis_console_approved_sheets() { # MODE
  jarvis_asks_ready
  jarvis_console_view chat || fail "opening Chat for its image failed"
  park_pointer
  take_posed "jarvis-console-$1-now"
  jarvis_console_view tasks || fail "opening Owner Tasks for its image failed"
  expect_poll "the Owner Tasks image has three open tasks" '[3, 0]' jarvis_asks_read counts
  expect_poll "the bar badge shows the same three" 3 jarvis_asks_badge
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks"
  # Every task's Snooze shares its tooltip, so the read asks whether any is open.
  jarvis_console_tip_open() { ipc smoke itemValues window vgs.jarvis Tooltip text,opened | py_reply 'import json,sys; print(str(any(r.get("text")==sys.argv[1] and r.get("opened") is True for r in json.load(sys.stdin))).lower())' "$1"; }
  point_item "scoped:Jarvis" window vgs.jarvis MessageRow "Review the console design" IconButton Snooze >/dev/null \
    || fail "resting the pointer on the task's Snooze failed"
  local snooze_tip="Hides this until a time you choose. Nobody is told."
  ! tree_has shell/plugins/vgs.jarvis/OwnerTasks.qml "Hide this task until a time you choose." || snooze_tip="Hide this task until a time you choose. Nothing is sent."
  expect_poll "Snooze says what it does" true jarvis_console_tip_open "$snooze_tip"
  take_posed "jarvis-console-$1-owner-tasks-tooltip"
  park_pointer
  jarvis_console_unread_sheet "$1"
  jarvis_console_editor_sheets "$1"
  jarvis_console_refused_sheet "$1"
  jarvis_console_recovery_sheet "$1"
  jarvis_console_reply_sheets "$1"
  jarvis_console_section_sheets "$1"
  jarvis_console_many_sheets "$1"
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
  # cause and its action.
  local problem_title="" problem_action=""
  { IFS= read -r problem_title && IFS= read -r problem_action; } < <(ipc smoke itemValues window vgs.jarvis MessageRow visible,sender,title,bodyText,actions | py_reply '
import json,sys
row=[r for r in json.load(sys.stdin) if r.get("visible") and r.get("sender")=="Jarvis" and r.get("title") and r.get("actions")][0]
assert row["bodyText"]
print(row["title"]); print(row["actions"][0]["label"])
') || fail "the first History problem holds no sentence, cause and action"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "$problem_title" Button "$problem_action" >/dev/null || fail "revealing the first History problem failed"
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

# History's list at its top, its first group, Today.
jarvis_console_history_top() {
  [[ $(ipc smoke revealText window vgs.jarvis DisplayedText Today) != absent ]]
}

# The newest conversation opened from History, on a page of its own. Escape
# goes back to History.
jarvis_console_conversation_sheet() { # MODE
  local title
  title="$(ipc smoke itemValues window vgs.jarvis MessageRow visible,kind,title | py_reply 'import json,sys; print(next(r["title"] for r in json.load(sys.stdin) if r.get("visible") and r.get("kind")=="conversation"))')" \
    || fail "History shows no conversation"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "$title" Button Open >/dev/null || fail "revealing the conversation's Open failed"
  click_scoped_in window:Jarvis window vgs.jarvis MessageRow "$title" Button Open || fail "opening a conversation from History failed"
  expect_poll "the conversation shows on its page" conversation jarvis_console_page
  park_pointer
  take_posed "jarvis-console-$1-history-conversation"
  type_keys -k Escape || fail "leaving the opened conversation failed"
  expect_poll "Escape goes back to History" history jarvis_console_page
}

# The Reply page, empty and with a draft, and the Snooze page with its
# calendar and its choice. Neither sends: the back button leaves each.
jarvis_console_editor_sheets() { # MODE
  jarvis_asks_action "$jarvis_asks_fleet" Reply || fail "opening the Reply page for images failed"
  expect_poll "the Reply page opens" reply jarvis_console_page
  expect_poll "the Reply page gives its field keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
  local empty_reply='"Write something first."'
  ! tree_has shell/plugins/vgs.jarvis/TaskReply.qml "Write your reply first." || empty_reply='"Write your reply first."'
  expect "the empty Reply page explains its disabled Send" "$empty_reply" jarvis_asks_button_reason "Send reply"
  park_pointer
  take_posed "jarvis-console-$1-reply-empty"
  type_keys "px13 is back after its restart." || fail "typing the Reply draft for its image failed"
  expect_poll "the Reply draft enables Send reply" '""' jarvis_asks_button_reason "Send reply"
  park_pointer
  take_posed "jarvis-console-$1-reply-draft"
  click_item window:Jarvis window vgs.jarvis IconButton Back || fail "leaving the Reply page failed"
  expect_poll "back returns to Owner Tasks" tasks jarvis_console_page
  expect "the Reply page left sends no package action" 0 jarvis_asks_calls reply count

  jarvis_asks_action "Review the console design" Snooze || fail "opening the Snooze page for images failed"
  expect_poll "the Snooze page opens" snooze jarvis_console_page
  expect_poll "its date field has keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Down || fail "opening the calendar for its image failed"
  expect_poll "the calendar is open" true jarvis_asks_picker_open
  park_pointer
  take_posed "jarvis-console-$1-snooze-calendar"
  type_keys -k Right -k Return || fail "choosing a future day for the Snooze image failed"
  expect_poll "the date choice closes the calendar" false jarvis_asks_picker_open
  expect_poll "the date choice returns focus to its field" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  # The date field's own calendar button stands between the two.
  type_keys -k Tab -k Tab -k Down || fail "choosing Noon for the Snooze image failed"
  expect_poll "the return time reads Noon" '"Noon"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
  park_pointer
  take_posed "jarvis-console-$1-snooze"
  type_keys -k Escape || fail "leaving the Snooze page failed"
  expect_poll "Escape returns to Owner Tasks" tasks jarvis_console_page
  expect "the Snooze page left sends no package action" 0 jarvis_asks_calls later count
  # Escape gave the keys back to Snooze, which shows its tooltip and ring. A
  # click on the section's own segment takes them for the next pictures.
  jarvis_tasks_section Open || fail "taking the keys off the task's Snooze failed"
}

# A Done whose receipt is lost: the package records it and answers nothing
# readable, so Owner Tasks holds the request unconfirmed at its top with
# Send again, which sends the same request once the package answers again
# and confirms it from the recorded receipt.
jarvis_console_recovery_sheet() { # MODE
  # The notice is an inline type of OwnerTasks.qml, which the probe's exact
  # type names do not match, so it is read by its words.
  jarvis_console_unconfirmed() { ipc smoke itemTexts window vgs.jarvis DisplayedText | py_reply 'import json,sys; print(str(any("Jarvis could not confirm" in text for row in json.load(sys.stdin) for text in row)).lower())'; }
  jarvis_asks_control --mode receipt-malformed || fail "losing the package receipt for the recovery image failed"
  expect "the recovery image sends Done through the package boundary" ok jarvis_asks_request done fleet-update "px13 is back after its restart."
  expect_poll "the lost receipt leaves Done unconfirmed" unknown jarvis_asks_answer
  expect_poll "Owner Tasks says so at its top" true jarvis_console_unconfirmed
  take "jarvis-console-$1-owner-tasks-unconfirmed"
  jarvis_asks_control --mode ready || fail "restoring the package receipt after the recovery image failed"
  click_item window:Jarvis window vgs.jarvis RowAction "Send again" || fail "sending the unconfirmed Done again failed"
  expect_poll "the retried Done is confirmed" accepted jarvis_asks_answer
  expect_poll "the confirmed Done leaves nothing to say" false jarvis_console_unconfirmed
}

# A list that could not be read whole: the warning, its button's read running,
# and the same failure again. Ready mode restores the whole read.
jarvis_console_unread_sheet() { # MODE
  jarvis_console_reading() { ipc smoke itemValues window vgs.jarvis Callout objectName,visible,text | py_reply 'import json,sys; print(str(any(r.get("objectName")=="taskTrouble" and r.get("visible") and r.get("text", "").startswith("Reading ") for r in json.load(sys.stdin))).lower())'; }
  jarvis_asks_control --mode partial || fail "making the package read partial for the unread image failed"
  expect "the unread image refreshes the tasks" ok jarvis_asks_refresh
  expect_poll "the unread image shows its one notice" true jarvis_asks_unread_notice
  expect "the unread image names no source" none jarvis_asks_raw_sources
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-unread"
  jarvis_asks_control --mode partial-slow || fail "slowing the package read for the reading image failed"
  local read_again="Try again"
  ! tree_has shell/plugins/vgs.jarvis/OwnerTasks.qml '"Retry"' || read_again=Retry
  click_item window:Jarvis window vgs.jarvis RowAction "$read_again" || fail "pressing $read_again for the reading image failed"
  expect_poll "$read_again shows that a read runs" true jarvis_console_reading
  take_posed "jarvis-console-$1-owner-tasks-reading"
  expect_poll "a second read that failed says so" true jarvis_asks_tried_again
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-unread-again"
  jarvis_asks_control --mode ready || fail "restoring the whole package read after the unread image failed"
  expect "the unread image's whole read is refreshed" ok jarvis_asks_refresh
  expect_poll "a whole read drops the unread notice" false jarvis_asks_unread_notice
}

# A Reply in flight on its row, then one sent from its page: the package
# records the receipt and holds its answer until the command's deadline, so
# the console holds the Reply as sending, then unconfirmed; its Send again
# confirms it from the recorded receipt.
jarvis_console_reply_sheets() { # MODE
  jarvis_asks_control --mode receipt-timeout || fail "holding the package answer for the sending image failed"
  expect "the sending image sends Reply through the package boundary" ok jarvis_asks_request reply tracker-design "Keep the second one."
  expect_poll "the row holds the Reply in flight" shown jarvis_asks_row_shows "Review the console design" DisplayedText "Sending your reply…"
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-sending"
  expect_poll "the held Reply goes unconfirmed at its deadline" unknown jarvis_asks_answer
  jarvis_asks_control --mode ready || fail "restoring the package answer after the sending image failed"
  click_item window:Jarvis window vgs.jarvis RowAction "Send again" || fail "sending the unconfirmed Reply again failed"
  expect_poll "the retried Reply is confirmed" accepted jarvis_asks_answer
  jarvis_asks_action "Choose the voice for tomorrow's briefing" Reply || fail "opening Reply for the sent image failed"
  expect_poll "the Reply page opens for the sent image" reply jarvis_console_page
  type_keys "Use the current voice." || fail "typing the reply for the sent image failed"
  type_keys -k Tab -k Return || fail "sending the reply for the sent image failed"
  expect_poll "the sent reply returns to Owner Tasks" tasks jarvis_console_page
  # The task with an instruction line stays open under its answer.
  expect_poll "a task that only Slack settles keeps its answer in Open" shown jarvis_asks_row_shows "Review the console design" Label "Keep the second one."
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-sent"
}

# A Done the package refuses: the task's row says that nothing was sent,
# and the owner acts again from the same row.
jarvis_console_refused_sheet() { # MODE
  local cause="The list changed, so nothing was sent. Try again."
  jarvis_asks_control --mode refuse || fail "making the package refuse for the refused image failed"
  expect "the refused image sends Done through the package boundary" ok jarvis_asks_request done fleet-update "px13 is back after its restart."
  expect_poll "the package refuses the Done" refused jarvis_asks_answer
  expect_poll "the task's row shows the refusal's cause" shown jarvis_asks_row_shows "$jarvis_asks_fleet" DisplayedText "$cause"
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-refused"
  jarvis_asks_control --mode ready || fail "restoring the package answer after the refused image failed"
}

# Answered, with two answers their askers have not closed and two closed
# tasks, and Snoozed.
jarvis_console_section_sheets() { # MODE
  local until
  jarvis_tasks_section Answered || fail "opening Answered for its image failed"
  expect_poll "the Answered image holds its four tasks" '["jarvis-briefing", "fleet-update", "closed-slack", "closed-console"]' jarvis_asks_read answered
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-answered"
  until="$(jarvis_asks_tomorrow)" || return 1
  expect "the Snoozed image snoozes a task through the package boundary" ok jarvis_asks_request later tracker-design "" "$until"
  expect_poll "the package accepts the Snoozed image's Later" accepted jarvis_asks_answer
  jarvis_tasks_section Snoozed || fail "opening Snoozed for its image failed"
  expect_poll "the Snoozed image holds its task" '["tracker-design"]' jarvis_asks_read snoozed
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-snoozed"
  jarvis_tasks_section Open || fail "returning to Open failed"
}

# A count of two digits over a list longer than the page, the end of a list
# past its room, and an empty list. The tour's three tasks come back after.
jarvis_console_many_sheets() { # MODE
  jarvis_asks_control --seed 13
  expect "the thirteen tasks refresh" ok jarvis_asks_refresh
  expect_poll "the thirteen tasks are counted" '[13, 0]' jarvis_asks_read counts
  expect_poll "the header counts thirteen" 13 jarvis_asks_needs_count
  park_pointer
  take "jarvis-console-$1-owner-tasks-many"
  jarvis_asks_control --seed 130
  expect "the long backlog refreshes" ok jarvis_asks_refresh
  expect_poll "the long backlog is counted whole" '[130, 0]' jarvis_asks_read counts
  local hidden
  hidden="$(ipc smoke itemValues window vgs.jarvis Label objectName,visible,text | py_reply 'import json,sys; print(next((r["text"] for r in json.load(sys.stdin) if r.get("objectName")=="taskHidden" and r.get("visible")), "absent"))')" || return 1
  [[ $hidden == *" more tasks are not shown" ]] || fail "the long backlog does not say what it leaves out: $hidden"
  [[ $(ipc smoke revealText window vgs.jarvis Label "$hidden") != absent ]] || fail "revealing the end of the long backlog failed"
  park_pointer
  take "jarvis-console-$1-owner-tasks-hidden"
  jarvis_asks_control --seed 0
  expect "the empty list refreshes" ok jarvis_asks_refresh
  expect_poll "the empty list is counted" '[0, 0]' jarvis_asks_read counts
  park_pointer
  take "jarvis-console-$1-owner-tasks-empty"
  jarvis_asks_control --seed 3
  expect "the three tasks return" ok jarvis_asks_refresh
  expect_poll "the three tasks are counted again" '[3, 0]' jarvis_asks_read counts
}

# The scripted reply's playback and fault regions, as the console row reads them.
jarvis_console_region() {
  ipc smoke jarvisProcess | py_reply 'import json,sys
print(json.load(sys.stdin)["status"]["detail"]["state"][sys.argv[1]]["kind"])' "$1"
}

# The pages at the owner's console size.
jarvis_console_sized_sheets() { # MODE
  local address page width=600 height=1015 top=46
  if (( mon_w < width || mon_h < top + height )); then
    printf 'sandbox-shots: scene=jarvis-console mode=%s owner-size=skipped screen=%sx%s box=%sx%s top=%s does not fit\n' \
      "$1" "$mon_w" "$mon_h" "$width" "$height" "$top"
    return 0
  fi
  # Muting keeps playback running. The reply card over the page buttons
  # starts its hold only once the scripted reply settles.
  local before=$failures
  shots_baseline_safety expect "the scripted reply has no fault before release" none jarvis_console_region fault
  [[ $failures == "$before" ]] || return 0
  : >"$gates/played" || { fail "releasing the scripted playback failed"; return 0; }
  shots_baseline_safety expect_poll "the scripted reply finishes playing" idle jarvis_console_region playback
  shots_baseline_safety expect "the scripted reply finishes without a fault" none jarvis_console_region fault
  [[ $failures == "$before" ]] || return 0
  [[ ! -e $gates/played ]] || { fail "the scripted playback did not consume its gate"; return 0; }
  shots_baseline_safety expect_poll "the reply card clears the console's page buttons" null ipc smoke readInstance service vgs.jarvis replyShown
  [[ $failures == "$before" ]] || return 0
  local left=$(((mon_w - width) / 2))
  address="$(window_address Jarvis)" || return 1
  expect "the console floats for the owner's size" ok hypr dispatch "hl.dsp.window.float({ action = \"enable\", window = \"address:$address\" })"
  expect "the console takes the owner's size" ok hypr dispatch "hl.dsp.window.resize({ x = $width, y = $height, relative = false, window = \"address:$address\" })"
  expect "and stands clear of the bar" ok hypr dispatch "hl.dsp.window.move({ x = $left, y = $top, relative = false, window = \"address:$address\" })"
  expect_poll "the console has the owner's size" "[$left, $top, $width, $height]" surface_box window:Jarvis
  for page in chat tasks history; do
    jarvis_console_view "$page" || fail "opening $page at the owner's size failed"
    park_pointer
    take_posed "jarvis-console-$1-owner-size-$page"
  done
  jarvis_console_view tasks || fail "opening Owner Tasks for the Reply page at the owner's size failed"
  jarvis_asks_action "$jarvis_asks_fleet" Reply || fail "opening the Reply page at the owner's size failed"
  expect_poll "the Reply page opens at the owner's size" reply jarvis_console_page
  park_pointer
  take_posed "jarvis-console-$1-owner-size-reply"
  jarvis_console_view chat || fail "returning to Chat after the owner's size failed"
  expect "the console tiles again after the owner's size" ok hypr dispatch "hl.dsp.window.float({ action = \"disable\", window = \"address:$address\" })"
}

# A long task, open in place, whose text is formatted with each element the
# formatted-text rule sets (LinkText's markdown mode). The row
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
row=dict(state["rows"][0], id="long-card", kind="jarvis-ask", what=question, state="open", snoozedUntil=None,
    askedBy={"id":"overseer","name":"vgshell overseer"}, link=None, threadRef="thread:long-card")
state["rows"].append(row); state["revision"]+=1
staged=path.with_name(path.name+".next"); staged.write_text(json.dumps(state)); staged.replace(path)
PYLONGASK
  expect "the long ask is refreshed" ok jarvis_asks_refresh
  expect_poll "the long ask reaches Owner Tasks" open jarvis_asks_read row long-card
  jarvis_console_view tasks || fail "opening Owner Tasks for the long ask failed"
  # The task's text is an inline type of OwnerTasks.qml, a LinkText the probe's
  # exact type names do not match, so each read names the DisplayedText
  # query, which takes any LinkText whose text is TEXT (Probe.qml
  # matchesType, reads). A scope cannot find the card: a LinkText draws its
  # `plain`, which holds the More link after the first line.
  [[ $(ipc smoke revealText window vgs.jarvis DisplayedText "$first") != absent ]] || fail "revealing the long ask failed"
  # A Markdown text's spans hold their own line's top and height, which
  # click_link's line pitch does not read.
  smoke_poll_tries 100 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    offset="$(ipc smoke itemValues window vgs.jarvis DisplayedText visible,text,links,underlined | py_reply '
import json,sys
item=next((i for i in json.load(sys.stdin) if i["visible"] and i["text"]==sys.argv[1]), None)
index=None if item is None else next((n for n,l in enumerate(item["links"]) if l["words"]=="More"), None)
span=None if index is None else next((s for s in item["underlined"] if s["index"]==index), None)
print("absent" if span is None else "%s %s" % ((span["left"]+span["right"])/2, span["top"]+span["height"]/2))' "$first")" || break
    [[ $offset != absent ]] && break
    sleep 0.1
  done
  [[ $offset != absent ]] || fail "the long ask draws no More link"
  read -r dx dy <<<"$offset" || fail "reading the long ask's More link failed"
  click_item window:Jarvis window vgs.jarvis DisplayedText "$first" "$dx" "$dy" || fail "opening the long ask failed"
  # Open, the row draws the whole text in place of its first line.
  jarvis_console_long_open() {
    ipc smoke itemValues window vgs.jarvis DisplayedText visible,text | py_reply '
import json,sys
texts=[i.get("text") for i in json.load(sys.stdin) if i.get("visible")]
print("open" if any(isinstance(t,str) and t.startswith(sys.argv[1]+"\n") for t in texts) else "closed")' "$first"
  }
  expect_poll "the long ask stands open" open jarvis_console_long_open
  park_pointer
  take_posed "jarvis-console-$1-owner-tasks-long"
  jarvis_asks_control --verify long-card || fail "removing the long ask failed"
  expect "the long ask's removal is refreshed" ok jarvis_asks_refresh
  expect_poll "the long ask leaves Owner Tasks" absent jarvis_asks_read row long-card
  jarvis_console_view chat || fail "returning to Chat after the long ask failed"
}
