# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-reach_ships() { ships_plugin vgs.jarvis; }

# Read the visible forwarding notice and the destinations published by
# its inline links or trailing page actions.
jarvis_reach_drawn() {
  local properties=objectName,visible,tone,reach.cause,firstStop.visible,firstStop.enabled
  properties+=,leadLine.labelItem.visible,leadLine.labelItem.contentWidth,leadLine.labelItem.contentHeight,leadLine.links,message.actions
  ipc smoke itemValues window vgs.jarvis Callout "$properties" | py_reply 'import json,sys
rows = [row for row in json.load(sys.stdin) if row["objectName"] == "mainReachNotice"]
if len(rows) != 1:
    print("absent")
else:
    row = rows[0]
    painted = (row.get("leadLine.labelItem.visible") and row.get("leadLine.labelItem.contentWidth", 0) > 0
               and row.get("leadLine.labelItem.contentHeight", 0) > 0)
    actionable = row.get("firstStop.visible") and row.get("firstStop.enabled")
    if not (row["visible"] and row["tone"] == "warning" and painted and actionable):
        print("not-drawn")
    else:
        links = row["leadLine.links"] + row["message.actions"]
        print(json.dumps([row["reach.cause"], [[link["page"], link["tab"]] for link in links]]))'
}

jarvis_reach_capture() { # NAME CAUSE TAB
  local before="$failures"
  shots_baseline_safety expect_poll "the Jarvis console draws the $2 warning with its recovery link" \
    "[\"$2\", [[\"vgs.jarvis\", \"$3\"]]]" jarvis_reach_drawn
  [[ $failures == "$before" ]] || return 0
  park_pointer
  take_posed "$1"
}

scene_jarvis-reach() { # MODE
  expect "Jarvis enables for the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers for the forwarding warning" ready jarvis_started
  expect "the Jarvis status provider is held for the forwarding warning" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "the unavailable route publishes" ok ipc smoke heldStatusSet mainReach '{"kind":"unavailable","host":"","cause":"no-home"}'
  expect "the Jarvis console summons for the forwarding warning" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps for the forwarding warning" 1 window_count Jarvis
  jarvis_reach_capture "jarvis-reach-$1-unavailable" no-home Settings/home
  expect "the unreadable main computer publishes" ok ipc smoke heldStatusSet mainReach '{"kind":"satellite","host":"not a host","reachable":null,"cause":"setting-invalid","checkedAt":null}'
  local main_tab=Settings
  if "$has_setup_tab"; then main_tab=Setup; fi
  jarvis_reach_capture "jarvis-reach-$1-setting-invalid" setting-invalid "$main_tab/jarvisMain"
  expect "the Jarvis console hides after the forwarding warning" ok ipc shell hide window vgs.jarvis
  expect "Jarvis disables after the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after the forwarding warning" absent ipc smoke jarvisProcess
}
