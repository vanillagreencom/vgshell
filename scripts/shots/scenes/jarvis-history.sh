# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-history_ships() { ships_plugin vgs.jarvis; }

scene_jarvis-history() { # MODE
  local backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local saved="$sandbox/jarvis-history-$1" control size rejected
  cp -- "$backend" "$saved-backend"
  cp -- "$engine" "$saved-engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved-config"
  jarvis_asks_fixture "$checkout"
  expect "the History capture selects its private package Home" ok ipc shell reloadConfig
  # `history` while History shows: its tab on a tabbed console, its
  # panel otherwise.
  jarvis_history_shown() {
    if [[ $(jarvis_console_tabbed) == 1 ]]; then
      ipc smoke itemValues window vgs.jarvis Tabs currentIndex | py_reply 'import json,sys; print("history" if [r.get("currentIndex") for r in json.load(sys.stdin)]==[2] else "other")'
    else
      ipc smoke readInstance window vgs.jarvis panel | py_reply 'import json,sys; print(json.load(sys.stdin) or "chat")'
    fi
  }
  jarvis_history_entries() {
    ipc smoke itemValues window vgs.jarvis Label text,visible | py_reply '
import json,sys
rows=json.load(sys.stdin)
problems=[r.get("text") for r in rows if r.get("visible") and r.get("text") in ["Deleting a file was refused.", "Sending content was withheld.", "Voice stopped."]]
print(json.dumps(sorted(problems)))
'
  }
  jarvis_history_check() {
    local before="$failures"
    expect_poll "History shows" history jarvis_history_shown
    expect_poll "History draws all three planted entries" '["Deleting a file was refused.", "Sending content was withheld.", "Voice stopped."]' jarvis_history_entries
    [[ $failures == "$before" ]]
  }
  jarvis_setup_requirements
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$saved-gates" --mapped-indicator
  # The console fixture's three records draw a list with more than one separator.
  for control in empty planted; do
    if [[ $control == planted ]]; then
      "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --console-data "$backend"
    fi
    tree_rescan "the History $control fixture is scanned"
    expect "Jarvis enables for History $control" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the History daemon answers hello" ready jarvis_started
    close_notices
    for size in default narrow; do
      [[ $size != narrow ]] || narrow_begin
      expect "the History console summons" ok ipc shell summon window vgs.jarvis '{}'
      expect_poll "the History console maps" 1 window_count Jarvis
      expect_poll "the History console composer has focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
      jarvis_console_view history || fail "selecting History failed"
      expect_poll "History shows" history jarvis_history_shown
      jarvis_history_filter Problems || fail "selecting only History problems failed"
      if [[ $control == empty ]]; then
        rejected="$(
          failures=0 behaviour_failures=0
          jarvis_history_check >"$saved-control.log" || true
          echo "$failures"
        )"
        expect "control: no planted log fails the History scene" 1 echo "$rejected"
        sed 's/^/  CONTROL  /' "$saved-control.log"
      else
        if jarvis_history_check; then
          park_pointer
          take_posed "jarvis-history-$1-$size"
        fi
      fi
      expect "the History console hides" ok ipc shell hide window vgs.jarvis
      [[ $size != narrow ]] || narrow_end
      [[ $control != empty ]] || break
    done
    expect "Jarvis disables after History $control" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "the History daemon is gone" absent ipc smoke jarvisProcess
  done
  cp -- "$saved-backend" "$backend"
  cp -- "$saved-engine" "$engine"
  rm -f -- "$repo/shell/plugins/vgs.jarvis/backend/scripted-fixture.js"
  jarvis_asks_restore
  user_config_restore "$saved-config"
  expect "the History capture restores its selected Home" ok ipc shell reloadConfig
  jarvis_restore_requirements
  tree_rescan "the stock Jarvis files are scanned after History images"
  jarvis_notice_close
}
