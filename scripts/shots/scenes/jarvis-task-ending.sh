# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-task-ending_ships() { ships_plugin vgs.jarvis vgs.bar vgs.notifications; }

# Present only Service.taskAnswer's notification for a synthetic result.
# This calls no task stop, lookup, open, wire request or session command.
scene_jarvis-task-ending() { # MODE
  local shot_name="jarvis-task-ending-$1"
  jarvis_setup_requirements || return
  rescan "the task-ending capture requirement stand-ins are scanned"
  notes_on "Jarvis task-ending notice"
  expect "Jarvis enables for its task-ending notice" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the task-ending notice service answers" ready jarvis_started
  close_notices
  notes_clear "Jarvis task-ending notice"
  jarvis_task_ending_cards() {
    ipc smoke layerItems vgs.notifications NotificationCard summary,body | py_reply 'import json,sys
rows=[row for row in json.load(sys.stdin) if row[2].get("summary")=="Coding task not stopped"]
print(len(rows) if all(isinstance(row[2].get("body"),str) and row[2]["body"] for row in rows) else "unreadable")'
  }
  expect "the production task-answer notice handler is called" "" ipc smoke invokeInstanceArgs service vgs.jarvis taskAnswer '{"args":[{"answer":"daemon-ending","task":"fixture"}]}'
  expect_poll "the production task-ending notice is drawn" 1 jarvis_task_ending_cards
  ipc smoke layerItems vgs.notifications NotificationCard summary,body >"$SHOT_DIR/$shot_name-state.json" || return
  take "$shot_name"
  expect "Jarvis disables after its task-ending notice" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the task-ending capture daemon is gone" absent ipc smoke jarvisProcess
  notes_off "Jarvis task-ending notice"
  jarvis_restore_requirements
}
