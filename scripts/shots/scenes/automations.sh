# Sourced by scripts/sandbox-shots.sh.

scene_automations_ships() { ships_plugin vgs.automations; }

scene_automations_order() { echo 20; }

scene_automations() { # MODE
  local auto_stub="$sandbox/shots-automations"
  local auto_found notif_found
  auto_found="$(plugin_enabled vgs.automations)" || auto_found=unread
  notif_found="$(plugin_enabled vgs.notifications)" || notif_found=unread
  [[ $auto_found == True || $auto_found == False ]] || fail "vgs.automations' enablement is unreadable before the Automations scene: $auto_found"
  [[ $notif_found == True || $notif_found == False ]] || fail "vgs.notifications' enablement is unreadable before the Automations scene: $notif_found"
  automations_stand_ins "$auto_stub"
  if [[ -e $shim/systemd-analyze ]]; then mv -- "$shim/systemd-analyze" "$auto_stub/saved/systemd-analyze"; fi
  printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/systemd-analyze"
  chmod 755 "$shim/systemd-analyze"
  terminal_stand_in
  local auto_engine="$repo/shell/plugins/vgs.automations/bin/automations"
  local shell_path
  shell_path="$(tr '\0' '\n' <"/proc/$shell_qs_pid/environ" | sed -n 's/^PATH=//p')"
  automations_shot() { "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" "$@"; }
  automation_list_has() { ipc smoke itemTexts window vgs.automations AutomationRow | py_reply 'import json,sys; print(any(row and row[0] == sys.argv[1] for row in json.load(sys.stdin)))' "$1"; }
  automation_list_empty() { ipc smoke itemTexts window vgs.automations AutomationRow | py_reply 'import json,sys; rows=json.load(sys.stdin); print(len(rows) == 0)'; }
  automation_history_count() { automations_shot history "$1" --json | py_reply 'import json,sys; print(len(json.load(sys.stdin)["rows"]))'; }
  # A control below the fold: its scroll area moves, as a wheel would,
  # until it lies in view (the probe's revealText).
  automation_reveal() { local at; at="$(ipc smoke revealText window vgs.automations "$1" "$2")" && [[ -n $at && $at != absent ]]; }
  local auto_network="Needs the internet"
  ! tree_has shell/plugins/vgs.automations/AutomationEditorPage.qml 'label: "Network"' || auto_network=Network
  automation_click() { automation_reveal "$1" "$2" && click_in window:Automations window vgs.automations "$1" "$2"; }
  automation_read() { ipc smoke readInstance window vgs.automations "$1"; }
  # A tree whose judge has every-N-minutes rules draws an every-10-minutes
  # editor; an older tree's engine refuses that rule, so it has no such shot.
  local has_interval_rules=false
  grep -qF -- '"minutely"' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && has_interval_rules=true
  # A new automation needs the network where the tree has the requirement;
  # these local commands turn it off.
  local local_net=''
  grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && local_net='"requiresNetwork":false,'
  local success='{"name":"Shot success","command":"echo success",'"$local_net"'"notifyEveryRun":true,"schedule":{"frequency":"weekly","interval":1,"weekdays":["mon"],"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
  local failure='{"name":"Shot failure","command":"echo nope >&2; exit 3",'"$local_net"'"notifyEveryRun":true,"schedule":{"frequency":"weekly","interval":1,"weekdays":["fri"],"times":["17:30"],"start":"2026-01-09","end":{"type":"never"}}}'
  local custom='{"name":"Shot custom","command":"printf custom",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"weekly","interval":3,"weekdays":["mon","wed"],"times":["08:30","16:45"],"start":"2026-01-05","end":{"type":"never"}}}'
  automations_shot add --definition "$success" >/dev/null
  automations_shot add --definition "$failure" >/dev/null
  automations_shot add --definition "$custom" >/dev/null
  expect "enabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations true
  expect_poll "vgs.automations is built" True record_exists vgs.automations
  automation_active_count() { ipc vgs.automations invoke status "" | py_reply 'import json,sys; print(json.load(sys.stdin).get("active", "unset"))'; }
  expect_poll "the service lists the seeded automations" 3 automation_active_count
  expect "the automations window opens" ok ipc shell summon window vgs.automations '{}'
  expect_poll "the automations window maps" 1 window_count Automations
  expect_poll "the automations list shows Shot success" True automation_list_has "Shot success"
  take "automations-$1-list"
  click_in window:Automations window vgs.automations AutomationRow "Shot success" || fail "selecting the success automation failed"
  auto_shot_preview_ready() { ipc smoke readInstance window vgs.automations previewFirst | py_reply 'import json,sys; print(str(json.load(sys.stdin)).isdigit())'; }
  expect_poll "the preset preview has a first occurrence" True auto_shot_preview_ready
  expect "the Automations window's root takes the focus for the preset image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-editor-preset-next"
  if grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js"; then
    automation_reveal Field "$auto_network" || fail "revealing the network requirement failed"
    take "automations-$1-editor-network-off"
  fi
  automation_click Button "Test run" || fail "starting a test run from the editor failed"
  expect_poll "the editor test run reaches history" 1 automation_history_count shot-success
  auto_shot_transcript_ready() { ipc smoke readInstance window vgs.automations testTranscript | py_reply 'import json,sys; print(json.load(sys.stdin) != "")'; }
  expect_poll "the editor shows the test run transcript" True auto_shot_transcript_ready
  expect "the Automations window's root takes the focus for the transcript image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-test-run-transcript"
  automation_click IconButton "Back to automations" || fail "returning to the automations list failed"
  click_in window:Automations window vgs.automations AutomationRow "Shot custom" || fail "selecting the custom automation failed"
  expect_poll "the custom preview has a first occurrence" True auto_shot_preview_ready
  expect "the Automations window's root takes the focus for the custom image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-editor-custom-next"
  # Repeat every's list open under Custom's Every field.
  automation_select_open() { ipc smoke itemValues window vgs.automations Select listOpen | py_reply 'import json,sys; print(str(any(r["listOpen"] for r in json.load(sys.stdin))).lower())'; }
  ipc smoke revealScopedText window vgs.automations Field Every Select weeks >/dev/null || fail "revealing Repeat every failed"
  click_scoped_in window:Automations window vgs.automations Field Every Select weeks || fail "opening Repeat every failed"
  expect_poll "the Repeat every list opens" true automation_select_open
  take_posed "automations-$1-repeat-every-list"
  type_keys -k Escape || fail "closing the Repeat every list failed"
  expect_poll "the Repeat every list closes" false automation_select_open
  automation_click Radio On || fail "showing the end date field failed"
  local date_picker_label="Pick date"
  if tree_has shell/Ui/controls/DateField.qml 'label: "Open calendar"'; then
    date_picker_label="Open calendar"
  fi
  ipc smoke revealScopedText window vgs.automations Field Ends IconButton "$date_picker_label" >/dev/null || fail "revealing the end date's picker failed"
  click_scoped_in window:Automations window vgs.automations Field Ends IconButton "$date_picker_label" || fail "opening the date picker failed"
  automation_date_open() { ipc smoke itemValues window vgs.automations DateField pickerOpen | py_reply 'import json,sys; print(str(any(r["pickerOpen"] for r in json.load(sys.stdin))).lower())'; }
  expect_poll "the date picker opens" true automation_date_open
  take_posed "automations-$1-date-picker"
  type_keys -k Escape || fail "closing the date picker failed"
  expect_poll "the date picker closes" false automation_date_open
  if "$has_interval_rules"; then
    # A tree whose judge has rests gives the rule one of 30 seconds, so its
    # list row and editor draw the rest; an older tree's engine refuses the key.
    local ten_rest=''
    grep -qF -- 'REST_MAX' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && ten_rest=',"rest":30'
    local ten='{"name":"Shot every 10 minutes","command":"printf ten",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"minutely","interval":10'"$ten_rest"',"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$ten" >/dev/null || fail "adding the every-10-minutes automation failed"
    automation_click IconButton "Back to automations" || fail "returning to the list for the every-10-minutes rule failed"
    expect_poll "the automations list shows the every-10-minutes rule" True automation_list_has "Shot every 10 minutes"
    expect "the Automations window's root takes the focus for the every-10-minutes list image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-list-every-10-minutes"
    click_in window:Automations window vgs.automations AutomationRow "Shot every 10 minutes" || fail "selecting the every-10-minutes automation failed"
    expect_poll "the every-10-minutes preview has a first occurrence" True auto_shot_preview_ready
    auto_ten_summary_drawn() { automation_read previewSummary | py_reply 'import json,sys; print(str(json.load(sys.stdin)).startswith("Every 10 minutes"))'; }
    expect_poll "the every-10-minutes summary is drawn" True auto_ten_summary_drawn
    # The editor in two parts: the rule, whose Every field lists steps,
    # then its preview.
    automation_reveal Select 10 || fail "revealing the every-10-minutes rule failed"
    expect "the Automations window's root takes the focus for the every-10-minutes rule image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-editor-every-10-minutes-rule"
    # The preview's summary Label reads the whole rule, its rest included.
    local ten_summary
    ten_summary="$(automation_read previewSummary | py_reply 'import json,sys; print(json.load(sys.stdin))')" || fail "the every-10-minutes summary is unreadable"
    automation_reveal Label "$ten_summary" || fail "revealing the every-10-minutes preview failed"
    expect "the Automations window's root takes the focus for the every-10-minutes preview image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-editor-every-10-minutes-preview"
  fi
  automations_shot run-now shot-success >/dev/null
  automations_shot run-now shot-failure >/dev/null
  # One run skipped for the network beside the failed one: the records the
  # runner writes for a scheduled run whose names did not resolve yet.
  local auto_skip_runs
  auto_skip_runs="$(automations_shot list --json | py_reply 'import json,sys; print(json.load(sys.stdin)["runsDir"])')" || fail "the runs folder is unreadable for the skipped run"
  python3 - "$auto_skip_runs" <<'PYSKIP' || fail "planting the skipped run failed"
import json, os, sys, time
runs = sys.argv[1]
at = int(time.time() * 1000) - 60000
run = "%d-%d" % (at, os.getpid())
log = os.path.join(runs, "shot-failure@%s.log" % run)
with open(log, "w") as f:
    f.write("# outcome: skipped exit=128 reason=network-dns\n")
rec = {"version": 1, "automation": "shot-failure", "run": run, "name": "Shot failure", "command": "echo nope >&2; exit 3", "directory": os.path.dirname(runs),
       "trigger": "scheduled", "slot": at, "startedAt": at, "transcript": log}
ended = {"endedAt": at + 900, "durationMs": 900, "outcome": "skipped", "exitCode": 128, "signal": None, "reason": "network-dns", "transcriptBytes": os.path.getsize(log),
         "truncated": False, "snippet": "fatal: unable to access 'https://github.com/x/y/': Could not resolve host: github.com"}
for kind, fields in (("started", rec), ("ended", dict(rec, **ended))):
    with open(os.path.join(runs, "shot-failure@%s.%s.json" % (run, kind)), "w") as f:
        json.dump(fields, f)
PYSKIP
  automation_click Label History || fail "opening history failed"
  take "automations-$1-history"
  automation_click Button "Clear history" || fail "asking to clear history failed"
  expect_poll "the clear question shows" '"clear"' automation_read confirmAction
  take "automations-$1-confirm-dialog"
  click_in window:Automations window vgs.automations Button Confirm || fail "confirming history clear failed"
  expect_poll "the history is cleared" 0 automation_history_count shot-success
  take "automations-$1-history-empty-state"
  automations_shot remove shot-success >/dev/null
  automations_shot remove shot-failure >/dev/null
  automations_shot remove shot-custom >/dev/null
  if "$has_interval_rules"; then automations_shot remove shot-every-10-minutes >/dev/null; fi
  expect "the Automations window hides before the empty shot" ok ipc shell hide window vgs.automations
  expect_poll "the Automations window is hidden before the empty shot" 0 window_count Automations
  expect "the empty Automations window opens" ok ipc shell summon window vgs.automations '{}'
  expect_poll "the empty Automations window maps" 1 window_count Automations
  expect_poll "the automations list is empty" True automation_list_empty
  take "automations-$1-empty-state"
  # The production runner owns these waits. Connectivity changes only on
  # the existing private mock; an unavailable attempt uses the sandbox's
  # own session bus, which has no NetworkManager name. No host bus is read.
  if grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js"; then
    devices_ready automations-shot || return 1
    local auto_nm_found auto_runs auto_guard auto_due
    auto_nm_found="$("${shell_env[@]}" busctl --system --json=short get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Connectivity | py_reply 'import json,sys; print(json.load(sys.stdin)["data"])')" || fail "the fixture Connectivity is unreadable"
    automation_connectivity() {
      "${shell_env[@]}" busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.DBus.Mock UpdateProperties 'sa{sv}' org.freedesktop.NetworkManager 1 Connectivity u "$1"
    }
    automation_pending_state() {
      ipc smoke readInstance window vgs.automations automations | py_reply 'import json,sys; rows=[r for r in json.load(sys.stdin) if r["id"]==sys.argv[1]]; r=rows[0] if rows else {}; p=r.get("pending"); print("none" if p is None else r["state"]+" "+p["trigger"]+" "+p["diagnostic"])' "$1"
    }
    automation_wait_record() {
      ipc smoke readInstance window vgs.automations automations >"$SHOT_DIR/automations-$1-$2-state.json" || fail "the waiting image state is unreadable"
    }
    automation_editor_trigger() { ipc smoke readInstance window vgs.automations draftPending | py_reply 'import json,sys; p=json.load(sys.stdin); print(p["trigger"] if p is not None else "none")'; }
    automation_connectivity 1 || fail "the private mock did not become offline"
    local waiting='{"name":"Shot waiting","command":"printf waiting","requiresNetwork":true,"catchUp":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"count","count":1}}}'
    local manual='{"name":"Shot manual","command":"printf manual","requiresNetwork":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$waiting" >/dev/null || fail "the waiting fixture could not be added"
    automations_shot add --definition "$manual" >/dev/null || fail "the manual fixture could not be added"
    auto_runs="$(automations_shot list --json | py_reply 'import json,sys; print(json.load(sys.stdin)["runsDir"])')" || fail "the waiting fixtures runs folder is unreadable"
    auto_guard="${auto_runs%/runs}/guard"
    printf '{"handledThrough":0}\n' >"$auto_guard/shot-waiting.json"
    spawn "$sandbox/automations-shot-scheduled.log" "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" run --scheduled shot-waiting
    spawn "$sandbox/automations-shot-manual.log" "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" run --manual shot-manual
    expect_poll "the scheduled waiting row is visible" 'waiting scheduled grace' automation_pending_state shot-waiting
    expect_poll "the manual waiting row is visible" 'waiting manual grace' automation_pending_state shot-manual
    auto_due="$(ipc smoke readInstance window vgs.automations automations | py_reply 'import json,sys; print(next(r["pending"]["dueAt"] for r in json.load(sys.stdin) if r["id"]=="shot-waiting"))')" || fail "the original due time is unreadable"
    automation_wait_record "$1" waiting
    take "automations-$1-waiting-list"
    click_in window:Automations window vgs.automations AutomationRow "Shot manual" || fail "the waiting manual editor did not open"
    expect_poll "the editor reads the manual pending attempt" manual automation_editor_trigger
    take "automations-$1-waiting-editor"
    automation_reveal Field "$auto_network" || fail "the enabled network requirement was not revealed"
    take "automations-$1-editor-network-on"
    automation_reveal RowAction "Cancel waiting run" || fail "the manual Cancel action was not revealed"
    automation_click RowAction "Cancel waiting run" || fail "the manual waiting run was not cancelled"
    expect_poll "the manual waiting row clears after Cancel" none automation_pending_state shot-manual
    automation_click IconButton "Back to automations" || fail "returning after manual Cancel failed"
    take "automations-$1-cancelled-list"
    automations_shot add --definition "$success" >/dev/null || fail "adding the surrounding success history fixture failed"
    automations_shot add --definition "$failure" >/dev/null || fail "adding the surrounding failure history fixture failed"
    automations_shot run-now shot-success >/dev/null || fail "starting the surrounding success history fixture failed"
    automations_shot run-now shot-failure >/dev/null || fail "starting the surrounding failure history fixture failed"
    automation_click Label History || fail "opening the cancelled run's history failed"
    automation_history_outcomes() {
      ipc smoke itemValues window vgs.automations HistoryRow row.automation,row.outcome | py_reply 'import json,sys; print(json.dumps(sorted([[r["row.automation"],r["row.outcome"]] for r in json.load(sys.stdin)])))'
    }
    expect_poll "History draws the cancelled run with the surrounding finished runs" '[["shot-failure", "failed"], ["shot-manual", "skipped"], ["shot-success", "succeeded"]]' automation_history_outcomes
    automation_read historyRows >"$SHOT_DIR/automations-$1-history-skipped-state.json" || fail "the skipped history image state is unreadable"
    take "automations-$1-history-skipped"
    automation_click Label Automations || fail "returning from the cancelled run's history failed"
    automations_shot remove shot-success >/dev/null || fail "removing the surrounding success history fixture failed"
    automations_shot remove shot-failure >/dev/null || fail "removing the surrounding failure history fixture failed"
    automations_shot cancel shot-waiting >/dev/null || fail "the scheduled fixture was not cancelled"
    automations_shot remove shot-waiting >/dev/null || fail "the scheduled fixture was not removed"
    automations_shot remove shot-manual >/dev/null || fail "the manual fixture was not removed"
    local unavailable='{"name":"Shot unavailable","command":"printf unavailable","requiresNetwork":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$unavailable" >/dev/null || fail "the unavailable fixture could not be added"
    spawn "$sandbox/automations-shot-unavailable.log" "${shell_env[@]}" PATH="$shell_path" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/bus" "$auto_engine" --tree "$repo" run --manual shot-unavailable
    expect_poll "the unavailable manual row is visible" 'waiting manual unavailable' automation_pending_state shot-unavailable
    click_in window:Automations window vgs.automations AutomationRow "Shot unavailable" || fail "the unavailable editor did not open to clear the prior notice"
    automation_click IconButton "Back to automations" || fail "returning to the unavailable list failed"
    automation_wait_record "$1" unavailable
    take "automations-$1-unavailable-list"
    click_in window:Automations window vgs.automations AutomationRow "Shot unavailable" || fail "the unavailable editor did not open"
    take "automations-$1-unavailable-editor-wait"
    automation_reveal Field "$auto_network" || fail "the unavailable network explanation was not revealed"
    take "automations-$1-unavailable-editor-network"
    automation_click RowAction "Cancel waiting run" || fail "the unavailable wait was not cancelled"
    expect_poll "the unavailable row clears after Cancel" none automation_pending_state shot-unavailable
    automation_click IconButton "Back to automations" || fail "returning after unavailable Cancel failed"
    automations_shot remove shot-unavailable >/dev/null || fail "the unavailable fixture was not removed"
    automation_connectivity "$auto_nm_found" || fail "the private mock Connectivity was not restored"
    printf 'sandbox-shots: automations-wait source=%s mode=%s original-due=%s unavailable=private-bus-with-no-NetworkManager\n' "$capture_source" "$1" "$auto_due"
  fi
  expect "enabling vgs.notifications is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "vgs.notifications is built" True record_exists vgs.notifications
  local ids=()
  ids+=("$(notify Automations "Shot success finished" "Finished in 0 s" '["default", "Open"]' '{"x-vgs-icon": <"circle-check">, "x-vgs-tone": <"success">, "x-vgs-click": <"open">}')")
  ids+=("$(notify Automations "Shot failure failed" "Exit code 3" '["default", "Open"]' '{"x-vgs-icon": <"circle-x">, "x-vgs-tone": <"danger">, "x-vgs-click": <"open">}')")
  expect_poll "automation notifications are on screen" 2 on_screen
  take "automations-$1-notifications"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing automation notification $id failed"
  done
  expect "the automation notification history clears" ok notes clear-history
  expect "the Automations window hides after its scene" ok ipc shell hide window vgs.automations
  expect_poll "the Automations window is gone after its scene" 0 window_count Automations
  if [[ $auto_found == False ]]; then
    expect "disabling vgs.automations after its scene is allowed" ok ipc shell setPluginEnabled vgs.automations false
    expect_poll "vgs.automations is gone after its scene" False record_exists vgs.automations
  fi
  if [[ $notif_found == False ]]; then
    expect "disabling vgs.notifications after the Automations scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the Automations scene" False record_exists vgs.notifications
  fi
  if [[ -e $auto_stub/saved/systemd-analyze ]]; then mv -f -- "$auto_stub/saved/systemd-analyze" "$shim/systemd-analyze"; else rm -f -- "$shim/systemd-analyze"; fi
  automations_stand_ins_restore "$auto_stub"
}
