# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-continuation_ships() { ships_plugin vgs.jarvis vgs.bar vgs.notifications; }

scene_jarvis-continuation() { # MODE
  local backend="$repo/shell/plugins/vgs.jarvis/backend" saved="$sandbox/$scene-$1"
  local gates="$sandbox/$scene-$1-gates" shot_name="$scene-$1" continued=false
  local summary="Jarvis used what you said in an earlier call"
  tree_has shell/plugins/vgs.jarvis/WidgetView.js 'function continuedNotice(' && continued=true
  mkdir -- "$saved"
  cp -- "$backend/jarvisd.js" "$saved/daemon"
  cp -- "$backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  expect "the continuation capture selects its fixture Home" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend/jarvisd.js" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --chained-engine "$backend/ChainedEngine.js"
  # Keep the engine's completion handler between the scripted player and
  # Session. Only a finished reply can leave words for the next call.
  python3 -I -B - "$backend/jarvisd.js" <<'PYPLAY' || return 1
from pathlib import Path
import sys
daemon = Path(sys.argv[1])
source = daemon.read_text()
port = "playback: scripted.playback"
assert source.count(port) == 1
daemon.write_text(source.replace(port, "playback: engine.playback(scripted.playback)"))
PYPLAY
  printf '%s\n' '{"reply":"You have a meeting at ten."}' >"$backend/scripted-fixture.json"
  tree_rescan "the continuation capture fixtures are scanned"
  notes_on "Jarvis continuation"
  expect "Jarvis enables for the continuation capture" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for the continuation capture" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the scripted Jarvis daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready" '[0, 0]' jarvis_asks_read counts
  notes_clear "Jarvis continuation"

  # The first answer finishes before Close. Hold the second answer at the
  # driver's reply gate on both trees, while the real engine sends its notice.
  jarvis_capture_say "What is on my calendar on Monday?"
  : >"$gates/reply"
  expect_poll "the first answer plays" speaking jarvis_capture_state phase
  : >"$gates/played"
  expect_poll "the first reply finishes" idle jarvis_capture_state phase
  expect "Close ends the first call" ok ipc vgs.jarvis invoke close ''
  expect_poll "the first call ends" ended jarvis_capture_state conversation
  expect "the first call shows no continuation" 0 notes_on_screen
  jarvis_capture_say "And what about Tuesday?"
  expect_poll "the second call's orb draws" thinking jarvis_capture_look
  if [[ $continued == true ]]; then
    jarvis_continuation_cards() {
      ipc smoke layerItems vgs.notifications NotificationCard summary,body | py_reply 'import json,sys
cards=[v for _,_,v in json.load(sys.stdin) if v["summary"]==sys.argv[1]]
print(len(cards) if all(v["body"]=="Say “New conversation” to start fresh." for v in cards) else "wrong body")' "$summary"
    }
    expect_poll "the second call draws one continuation notice" 1 jarvis_continuation_cards
  else
    expect "the earlier build shows no card on the second call" 0 notes_on_screen
  fi
  ipc smoke layerItems vgs.notifications NotificationCard summary,body >"$SHOT_DIR/$shot_name-state.json" || return
  take "$shot_name"
  if [[ $continued == true ]]; then
    nl_hover_shot "$shot_name-action" "$summary"
    expect "one press on New conversation runs its action" ok notes invoke-latest
    expect_poll "the action resets the conversation" reset jarvis_capture_state history
  fi

  expect "Jarvis disables after the continuation capture" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the scripted daemon is gone" absent ipc smoke jarvisProcess
  notes_off "Jarvis continuation"
  jarvis_asks_restore
  jarvis_scripted_restore "$saved/daemon" "$saved/engine"
  rm -f -- "$backend/scripted-fixture.json"
  user_config_restore "$saved/config"
  expect "the continuation capture restores its configuration" ok ipc shell reloadConfig
  jarvis_restore_requirements
  tree_rescan "the stock Jarvis files are scanned after the continuation capture"
  jarvis_notice_close
}
