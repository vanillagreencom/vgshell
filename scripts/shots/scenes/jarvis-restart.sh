# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-restart_ships() { ships_plugin vgs.jarvis vgs.bar vgs.notifications; }

scene_jarvis-restart() { # MODE [SPEECH_FAULT]
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/$scene-$1"
  local gates="$sandbox/$scene-$1-gates" restarts=false problems=false speech_fault="${2:-}" flags=()
  tree_has shell/plugins/vgs.jarvis/WidgetView.js 'function restartNotice(' && restarts=true
  tree_has shell/plugins/vgs.jarvis/Console.qml 'payload.problems === true' && problems=true
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  # Each mode's Problems list holds only its own faults: the audit log
  # outlives the shell, so an earlier mode's rows are set aside.
  if [[ -d $home/.local/state/vgshell/jarvis/audit ]]; then
    mv -- "$home/.local/state/vgshell/jarvis/audit" "$saved/audit"
  fi
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Talk opens a conversation that listens between turns.
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$plugin/manifest.json" <<'PYOPEN'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
manifest = json.loads(Path(sys.argv[2]).read_text())
assert "holdToTalk" in manifest["settings"]
next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")["holdToTalk"] = False
print(json.dumps(value))
PYOPEN
  expect "the restart capture selects its fixture Home and open conversations" ok ipc shell reloadConfig
  [[ -z $speech_fault ]] || flags+=(--duplex)
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator "${flags[@]}"
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --chained-engine "$plugin/backend/ChainedEngine.js"
  tree_rescan "the Jarvis restart capture fixtures are scanned"
  notes_on "Jarvis restart shots"
  expect "Jarvis enables for restart images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for restart images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis restart capture daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes for restart images" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready for restart images" '[0, 0]' jarvis_asks_read counts
  jarvis_restart_state() { # phase|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="fault": print(d["state"]["fault"]["kind"]+":"+d["state"]["fault"].get("category", "none"))
else: print(d["state"].get(sys.argv[1], {}).get("kind", "absent"))' "$1"
  }
  jarvis_restart_problems() {
    ipc smoke itemValues window vgs.jarvis Label text,visible | py_reply 'import json,sys
print(json.dumps(sorted(r.get("text") for r in json.load(sys.stdin) if r.get("visible") and r.get("text") == "The reply from the AI model stopped too early.")))'
  }
  # The restart's notification card is drawn once its layer holds it.
  jarvis_restart_card_drawn() {
    ipc smoke layerItems vgs.notifications NotificationCard summary | py_reply 'import json,sys
print(sum(v["summary"] == "VGS restarted Jarvis" for _, _, v in json.load(sys.stdin)) == 1 and "true" or "false")'
  }
  jarvis_restart_tip() { # NAME
    hover_widget "Jarvis's restart tooltip is reached" vgs.jarvis || return 1
    expect_poll "Jarvis's restart tooltip opens" true tooltip_opened vgs.jarvis
    take_posed "jarvis-restart-$1"
    park_pointer
    expect_poll "Jarvis's restart tooltip closes" false tooltip_opened vgs.jarvis
  }
  # jarvis_restart_fail ORDINAL: one user turn in the listening
  # conversation, whose reply stream then breaks off.
  jarvis_restart_fail() {
    expect_poll "the $1 turn's capture is open" open jarvis_restart_state capture
    : >"$gates/final"
    expect_poll "the $1 turn thinks" thinking jarvis_restart_state phase
    : >"$gates/stream-failed"
  }
  expect "Jarvis receives Talk for the restart images" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
  if [[ -n $speech_fault ]]; then
    expect_poll "the scripted voice opens" open jarvis_restart_state speech
    : >"$gates/speech-$speech_fault"
    expect_poll "the voice failure stops the conversation" error jarvis_restart_state phase
    expect_poll "the voice failure keeps its origin and category" "voice-connection:$speech_fault" jarvis_restart_state fault
    expect "the voice failure does not restart" none jarvis_restart_state restart
    ipc smoke jarvisProcess >"$SHOT_DIR/$scene-$1-state.json" || return
    record_item "$scene-$1" "$(control_box vgs:layer vgs.jarvis GlassSurface objectName textCard)"
    take "$scene-$1"
  else
    jarvis_restart_fail first
    if [[ $restarts == true ]]; then
      expect_poll "the first failure restarts Jarvis" restarted jarvis_restart_state restart
      expect_poll "the restarted conversation listens again" open jarvis_restart_state capture
      # The card is shot and acted on while its timed toast shows.
      expect_poll "the restart notification's card is drawn" true jarvis_restart_card_drawn
      take "jarvis-restart-$1-card"
      expect "the restart notification's action runs" ok notes invoke-latest
      expect_poll "the restart notification leaves" 0 notes_on_screen
      if [[ $problems == true ]]; then
        expect_poll "the action opens the console" 1 window_count Jarvis
        expect_poll "the console shows only its Problems list" '"Problems"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
        expect_poll "the Problems list holds the restart's record" '["The reply from the AI model stopped too early."]' jarvis_restart_problems
        park_pointer
        take_posed "jarvis-restart-$1-problems"
        expect "the restart console hides" ok ipc shell hide window vgs.jarvis
        expect_poll "the restart console is gone" 0 window_count Jarvis
      fi
    else
      expect_poll "the first failure shows its fault" error jarvis_restart_state phase
    fi
    take "jarvis-restart-$1-first"
    jarvis_restart_tip "$1-first-tooltip"
    if [[ $restarts != true ]]; then
      # The fault holds until a Talk press, which starts the next conversation.
      expect "Jarvis receives the Talk press that clears the fault" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
    fi
    jarvis_restart_fail second
    expect_poll "the second failure shows its fault" error jarvis_restart_state phase
    [[ $restarts != true ]] || expect_poll "the second failure spends the restart" spent jarvis_restart_state restart
    take "jarvis-restart-$1-second"
    jarvis_restart_tip "$1-second-tooltip"
  fi
  expect "Jarvis disables after restart images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the restart capture daemon is gone" absent ipc smoke jarvisProcess
  notes_off "Jarvis restart shots"
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  rm -f -- "${plugin:?}/backend/scripted-fixture.js"
  rm -rf -- "${home:?}/.local/state/vgshell/jarvis/audit"
  if [[ -d $saved/audit ]]; then
    mv -- "$saved/audit" "$home/.local/state/vgshell/jarvis/audit"
  fi
  user_config_restore "$saved/config"
  expect "the restart capture restores its configuration" ok ipc shell reloadConfig
  jarvis_restore_requirements
  tree_rescan "the stock Jarvis files are scanned after restart images"
  jarvis_notice_close
}
