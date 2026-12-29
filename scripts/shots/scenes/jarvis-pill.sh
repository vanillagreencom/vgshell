# Sourced by scripts/sandbox-shots.sh.

# The state's name on hover and the question's last seconds need the Orb
# place setting and the card's count.
scene_jarvis-pill_ships() {
  [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis &&
    tree_has shell/plugins/vgs.jarvis/manifest.json '"orbPlace"' &&
    tree_has shell/plugins/vgs.jarvis/Bubble.qml "property int holdLeft"
}

# The pointer's state name and the question's last seconds, at the bottom
# and the top place, for one mode: jarvis-pill-MODE-PLACE-pill-STATE for
# Ready, Listening, Thinking, Working, Speaking and a red orb's fault
# title; jarvis-pill-MODE-PLACE-hover, the pointer on the listening orb
# with More beside it; and jarvis-pill-MODE-PLACE-timeout-SHAPE-glass-ON,
# the question near 5 seconds left with rounded or square cards and glass
# on or off. The scripted daemon and its gates are jarvis-states's.
scene_jarvis-pill() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/jarvis-pill-$1"
  local gates="$sandbox/jarvis-pill-$1-gates" mode="$1" place first=true shape glass
  local question="What is on my calendar today?"
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"

  jpill_state() { # phase|approvalDrawn|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="approvalDrawn":
    a=d["state"]["approval"]
    print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
else: print(d["state"][sys.argv[1]]["kind"])' "$1"
  }
  jpill_look() {
    ipc smoke layerItems vgs.jarvis ParticleOrb active,phase | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["active"]]
print(rows[0]["phase"] if len(rows)==1 else "absent")'
  }
  jpill_listen() {
    expect "Jarvis receives talk-down" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
    expect_poll "the scripted capture opens" open jpill_state capture
    expect_poll "the listening orb draws" listening jpill_look
  }
  # The scripted ear's final words end the capture and start the turn.
  jpill_commit() {
    : >"$gates/final"
    expect_poll "the heard turn thinks" thinking jpill_state phase
  }
  jpill_say() {
    expect "the typed turn starts" ok ipc vgs.jarvis invoke say "$question"
    expect_poll "the typed turn thinks" thinking jpill_state phase
  }
  jpill_hold() {
    : >"$gates/approve-action"
    expect_poll "the scripted request is held" held jpill_state approval
    expect_poll "the held-request frame is acknowledged" drawn jpill_state approvalDrawn
  }
  # The card's answer, through the call its button makes
  # (Service.confirmApproval with source "button").
  jpill_confirm() {
    local hold
    hold="$(ipc smoke jarvisProcess | py_reply 'import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print(json.dumps({"args": [{"gen": a["gen"], "id": a["id"], "digest": a["digest"]}, "button"]}))')" ||
      { fail "the held request is unreadable"; return 1; }
    # Session refuses an answer within APPROVAL_DRAW_MS (700 ms) of the
    # presented frame that drew the request.
    sleep 1
    expect "the card's answer allows the held request" "" ipc smoke invokeInstanceArgs service vgs.jarvis confirmApproval "$hold"
    expect_poll "the allowed task runs" acting jpill_state phase
  }
  jpill_stop() {
    expect "Jarvis stops the posed turn" ok ipc vgs.jarvis invoke stop ''
    expect_poll "Jarvis's posed capture closes" closed jpill_state capture
    expect_poll "Jarvis's posed turn ends" none jpill_state turn
    expect_poll "Jarvis's posed playback ends" idle jpill_state playback
    expect_poll "Jarvis's posed request ends" none jpill_state approval
  }
  # The words of the one open box, `none` with none: the state's name on
  # hover draws in the overlay's box.
  jpill_word() {
    ipc smoke layerItems vgs.jarvis OverlayCard visible,open,content.status | py_reply 'import json,sys
rows=[r[2]["content.status"] for r in json.load(sys.stdin) if r[2]["visible"] and r[2]["open"]]
print("none" if not rows else rows[0] or "no-line" if len(rows)==1 else "boxes=%d" % len(rows))'
  }
  # The pointer resting on the orb's middle until the box names STATE's
  # WORD (`@fault`: the red orb's fault title), past the shared hover
  # delay; with HOVER, also that picture once More stands beside the orb.
  # Then the pointer parks and the name goes.
  jpill_pill() { # STATE WORD [HOVER]
    local point x y word="$2"
    point="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || point=none
    [[ $point == none || $point == absent ]] || point="$(centre_of "$point")" || point=none
    if [[ $point == none || $point == absent ]]; then fail "the orb has no middle for the $1 name"; return 1; fi
    read -r x y <<<"$point"
    if [[ $word == @fault ]]; then
      word="$(ipc smoke layerItems vgs.jarvis Bubble fault.title | py_reply 'import json,sys
titles=[r[2]["fault.title"] for r in json.load(sys.stdin) if r[2]["fault.title"]]
print(titles[0] if len(titles)==1 else "titles=%d" % len(titles))')" || word=unreadable
    fi
    if ! { hover "$((x - 1))" "$y" && hover "$x" "$y"; }; then fail "the pointer does not reach the orb for the $1 name"; return 1; fi
    expect_poll "the pointer on the orb shows $word" "$word" jpill_word
    take_posed "jarvis-pill-$mode-$place-pill-$1"
    if [[ -n ${3:-} ]]; then
      expect_poll "More stands beside the orb" 1 ipc smoke layerItemsWith vgs.jarvis RowButton label More
      take_posed "jarvis-pill-$mode-$place-$3"
    fi
    park_pointer
    expect_poll "the $1 name goes with the pointer" none jpill_word
  }
  jpill_hold_left() {
    ipc smoke layerItems vgs.jarvis Bubble holdLeft | py_reply 'import json,sys
rows=[r[2]["holdLeft"] for r in json.load(sys.stdin) if r[2]["holdLeft"] > 0]
print(rows[0] if len(rows)==1 else "none" if not rows else "cards=%d" % len(rows))'
  }
  jpill_hold_state() {
    local approval left
    approval="$(jpill_state approval)" || return 1
    left="$(jpill_hold_left)" || return 1
    if [[ $approval == held && $left =~ ^[0-9]+$ && $left -ge 1 && $left -le 10 ]]; then printf 'held\n'
    else printf 'approval=%s left=%s\n' "$approval" "$left"; fi
  }
  # NAME, the held question in its last seconds, taken while it still
  # holds. The card counts Session.APPROVAL_TIMEOUT_MS (60 s) from the
  # request's arrival on its own clock (Bubble.countHold) and Session's
  # deadline is the same fixed interval: no daemon message moves either,
  # and a new request restarts both. A changing frame never settles, so the
  # take runs with a 1 s settle (shot.sh keeps the last new capture once
  # SHOT_SETTLE_S passes) from 7 seconds left, and the request is read
  # again after it, still held with 1 to 10 seconds left.
  jpill_timeout() { # NAME
    local left
    jpill_say
    jpill_hold
    left="$(jpill_hold_left)" || left=unreadable
    if [[ $left =~ ^[0-9]+$ ]] && ((left > 8)); then sleep "$((left - 8))"; fi
    expect_poll "the held question has 7 seconds left" 7 jpill_hold_left
    SHOT_SETTLE_S=1 take "jarvis-pill-$mode-$place-$1"
    expect "the question still holds in its last seconds after its picture" held jpill_hold_state
    jpill_stop
  }
  # The configuration with KEY set to VALUE in ROW (`plugin`: the Jarvis
  # row; `appearance`), `-` removing it.
  jpill_set() { # ROW KEY VALUE_JSON|-
    user_config_write python3 - "$home/.config/vgshell/shell.json" "$@" <<'PYSET' || { fail "the $2 setting is not written"; return 1; }
import json, sys
path, row, key, value = sys.argv[1:]
doc = json.load(open(path))
target = next(r for r in doc["plugins"] if r["id"] == "vgs.jarvis") if row == "plugin" else doc.setdefault("appearance", {})
if value == "-": target.pop(key, None)
else: target[key] = json.loads(value)
print(json.dumps(doc))
PYSET
    expect "the $2 setting reloads" ok ipc shell reloadConfig
  }
  # `on` unless the user's glass choice is off.
  jpill_glass() {
    local value
    value="$(ipc smoke themeValue appearanceState.values.glassEnabled)" || return 1
    if [[ $value == false ]]; then echo off; else echo on; fi
  }
  # A fresh daemon for the next place, as jarvis-states starts each place.
  jpill_restart() {
    expect "Jarvis stops before the next place" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "the last place's daemon is gone" absent ipc smoke jarvisProcess
    rm -f -- "${gates:?}"/{final,brain,played,tool,hold-tool,approve-action,fail-brain}
    expect "Jarvis starts for the next place" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the next place's daemon answers" ready jarvis_started
    close_notices
  }
  # One place: each state's name with no other box open (listening before
  # words, a task once its question is answered, thinking after the task,
  # a spoken answer, rest, and the scripted brain's stream error, which
  # draws no step), then the question's last seconds in each look.
  jpill_place() {
    local before="$failures"
    # A spoken answer opens no box only while Jarvis's voice is on.
    if [[ $(jpill_state voiceMute) == on ]]; then
      expect "Jarvis's voice turns on" ok ipc vgs.jarvis invoke voice-mute ''
    fi
    expect_poll "Jarvis's voice is on" off jpill_state voiceMute
    jpill_listen
    jpill_pill listening Listening hover
    ((failures == before)) || return 1
    jpill_commit
    : >"$gates/hold-tool"
    jpill_hold
    jpill_confirm
    jpill_pill task Working
    rm -f -- "${gates:?}/hold-tool"
    : >"$gates/tool"
    expect_poll "the task ends" none jpill_state action
    expect_poll "the turn thinks after its task" thinking jpill_state phase
    jpill_pill thinking Thinking
    : >"$gates/brain"
    expect_poll "the scripted reply speaks" speaking jpill_state phase
    jpill_pill speaking Speaking
    jpill_stop
    expect_poll "the conversation reaches idle" idle jpill_state phase
    jpill_pill idle Ready
    : >"$gates/fail-brain"
    jpill_say
    : >"$gates/brain"
    expect_poll "the scripted stream error reaches the fault" error jpill_state phase
    rm -f -- "${gates:?}/fail-brain"
    jpill_pill fault @fault
    # A new talk repairs the fault.
    jpill_listen
    jpill_commit
    jpill_stop
    for shape in rounded square; do
      jpill_set appearance cardShape "\"$shape\""
      expect_poll "the cards draw $shape" "\"$shape\"" ipc smoke themeValue cardShape
      for glass in on off; do
        if [[ $glass == on ]]; then jpill_set appearance glassEnabled -; else jpill_set appearance glassEnabled false; fi
        expect_poll "glass is $glass" "$glass" jpill_glass
        jpill_timeout "timeout-$shape-glass-$glass"
      done
    done
    ((failures == before))
  }

  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Hold keeps each posed turn open until the scene's Stop.
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$plugin/manifest.json" <<'PYHOLD'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
manifest = json.loads(Path(sys.argv[2]).read_text())
row = next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")
if "holdToTalk" in manifest["settings"]: row["holdToTalk"] = True
else: row["mode"] = "hold"
print(json.dumps(value))
PYHOLD
  expect "the pill capture selects its Hold setting" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$plugin/backend/jarvisd.js"
  tree_rescan "the Jarvis pill fixtures are scanned"
  expect "Jarvis enables for pill images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for pill images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis pill daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready" '[0, 0]' jarvis_asks_read counts

  for place in bottom top; do
    [[ $first == true ]] || jpill_restart
    first=false
    jpill_set plugin orbPlace "\"$place\""
    cp -- "$home/.config/vgshell/shell.json" "$saved/place-config"
    if ! jpill_place; then fail "the Jarvis $place pill and last-seconds images were not captured whole"; fi
    user_config_restore "$saved/place-config"
    expect "the place's look returns" ok ipc shell reloadConfig
  done

  expect "Jarvis disables after pill images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the pill daemon is gone" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  rm -f -- "$plugin/backend/scripted-fixture.js" "$home/.local/state/vgshell/jarvis/voice-mute.json"
  user_config_restore "$saved/config"
  expect "the pill capture restores its configuration" ok ipc shell reloadConfig
  tree_rescan "the Jarvis pill sources are restored"
  jarvis_restore_requirements
}
