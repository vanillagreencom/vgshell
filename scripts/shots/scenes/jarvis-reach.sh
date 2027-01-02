# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-reach_ships() { ships_plugin vgs.jarvis vgs.tailscale; }

# Read the visible forwarding notice and the destinations published by
# its inline links or trailing page actions.
jarvis_reach_drawn() { # [copy]
  local properties=objectName,visible,tone,reach.cause,firstStop.visible,firstStop.enabled,firstStop.text,firstStop.width,firstStop.height
  properties+=,leadLine.visible,leadLine.contentWidth,leadLine.contentHeight,leadLine.text
  properties+=,leadLine.labelItem.visible,leadLine.labelItem.contentWidth,leadLine.labelItem.contentHeight,leadLine.links,message.actions
  ipc smoke itemValues window vgs.jarvis Callout "$properties" | py_reply 'import json,sys
rows = [row for row in json.load(sys.stdin) if row["objectName"] == "mainReachNotice"]
if len(rows) != 1:
    print("absent")
else:
    row = rows[0]
    painted = any(row.get(line + ".visible") and row.get(line + ".contentWidth", 0) > 0
                  and row.get(line + ".contentHeight", 0) > 0
                  for line in ("leadLine", "leadLine.labelItem"))
    actionable = (row.get("firstStop.visible") and row.get("firstStop.enabled")
                  and row.get("firstStop.width", 0) > 0 and row.get("firstStop.height", 0) > 0)
    if not (row["visible"] and row["tone"] == "warning" and painted):
        print("not-drawn")
    elif sys.argv[1:] == ["copy"]:
        action = (row.get("firstStop.text", "") if actionable else
                  "not-actionable" if row.get("firstStop.visible") else "")
        print(json.dumps([row["reach.cause"], row["leadLine.text"], action]))
    elif not actionable:
        print("not-drawn")
    else:
        links = row["leadLine.links"] + row["message.actions"]
        print(json.dumps([row["reach.cause"], [[link["page"], link["tab"]] for link in links]]))' "$@"
}

jarvis_reach_capture() { # NAME CAUSE TAB
  local before="$failures"
  shots_baseline_safety expect_poll "the Jarvis console draws the $2 warning with its recovery link" \
    "[\"$2\", [[\"vgs.jarvis\", \"$3\"]]]" jarvis_reach_drawn
  [[ $failures == "$before" ]] || return 0
  park_pointer
  take_posed "$1"
}

jarvis_reach_tailscale_setup() {
  local status accounts
  if ! status="$(cat -- "$(tailscale_fixture stopped.json)")" ||
     ! accounts="$(cat -- "$(tailscale_fixture accounts.json)")" ||
     ! device_reply tailscale 0 '1.104.1' --version ||
     ! device_reply tailscale 0 "$status" status --json ||
     ! device_reply tailscale 0 "$accounts" switch --list --json; then
    fail "the Jarvis reach scene could not set the stopped Tailscale stand-in"
    return 1
  fi
  shots_baseline_safety expect "Tailscale enables for the Jarvis reach warning" ok ipc shell setPluginEnabled vgs.tailscale true
  tree_rescan "the Jarvis reach scene reads the Tailscale stand-in"
  shots_baseline_safety expect_poll "Tailscale reports stopped for the Jarvis reach warning" '"stopped"' tailscale_flyout_published state
}

jarvis_reach_tailscale_capture() { # NAME
  local before="$failures" box expected
  local route="Some requests go to" stopped="Tailscale is off, so requests for your main computer wait here."
  if tree_has shell/plugins/vgs.jarvis/Console.qml "Requests that need your main Jarvis go to "; then
    route="Requests that need your main Jarvis go to" stopped="Tailscale is off. Requests for your main Jarvis wait here."
  fi
  if [[ $baseline_side == before ]] || { [[ -z $baseline_side ]] && ! tree_has shell/plugins/vgs.tailscale/manifest.json '"handoffs":'; }; then
    expected='["main-unreachable", "'"$route"' fixture-main. It did not answer. Requests wait here.", ""]'
  else
    expected='["main-unreachable", "'"$stopped"'", "Turn on Tailscale"]'
  fi
  shots_baseline_safety expect "the main computer reports unreachable" ok ipc smoke heldStatusSet mainReach \
    '{"kind":"satellite","host":"fixture-main","reachable":false,"cause":"main-unreachable","checkedAt":null}'
  shots_baseline_safety expect_poll "the Jarvis callout draws the reach warning for this revision" "$expected" jarvis_reach_drawn copy
  [[ $failures == "$before" ]] || return 0
  box="$(surface_box window:Jarvis)" || { fail "the Jarvis reach window box is unreadable"; return 1; }
  park_pointer
  take_posed "$1"
  record_item "$1" "$box"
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
  local before="$failures"
  if devices_ready jarvis-reach; then
    if jarvis_reach_tailscale_setup && [[ $failures == "$before" ]]; then
      jarvis_reach_tailscale_capture "jarvis-reach-$1-tailscale-off"
    fi
    shots_baseline_safety expect "Tailscale disables after the Jarvis reach warning" ok ipc shell setPluginEnabled vgs.tailscale false
    device_reply_clear tailscale
  fi
  expect "the Jarvis console hides after the forwarding warning" ok ipc shell hide window vgs.jarvis
  expect "Jarvis disables after the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after the forwarding warning" absent ipc smoke jarvisProcess
}
