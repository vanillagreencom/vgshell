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
# with More beside it; and the question near 5 seconds left with motion
# on, its running-out line drawn: jarvis-pill-MODE-bottom-timeout-SHAPE-
# glass-ON with rounded or square cards and glass on or off, and
# jarvis-pill-MODE-top-timeout in today's look. The scripted daemon, its
# gates and the talk helpers are jarvis-states's (scripts/sandbox-shots.sh).
scene_jarvis-pill() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/jarvis-pill-$1"
  local gates="$sandbox/jarvis-pill-$1-gates" mode="$1" place first=true shape glass
  local question="What is on my calendar today?"
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"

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
    approval="$(jarvis_capture_state approval)" || return 1
    left="$(jpill_hold_left)" || return 1
    if [[ $approval == held && $left =~ ^[0-9]+$ && $left -ge 1 && $left -le 10 ]]; then printf 'held\n'
    else printf 'approval=%s left=%s\n' "$approval" "$left"; fi
  }
  # `drawn` while the card's running-out line along its bottom border
  # (OverlayCard's timeRunOut, drawn only with motion on) shows with a
  # length, else what it reads.
  jpill_run_out() {
    ipc smoke layerItems vgs.jarvis QQuickItem objectName,visible,width | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["objectName"]=="timeRunOut"]
print("drawn" if len(rows)==1 and rows[0]["visible"] and rows[0]["width"] > 0 else "lines=%d %s" % (len(rows), json.dumps(rows)))'
  }
  # `on` while the theme's motion runs: the running-out line needs it.
  jpill_motion() {
    local scale
    scale="$(ipc smoke themeValue motion.scale)" || return 1
    if [[ $scale =~ ^[0-9.]+$ ]] && python3 -c 'import sys; sys.exit(0 if float(sys.argv[1]) > 0 else 1)' "$scale"; then echo on; else echo "scale=$scale"; fi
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
    jarvis_capture_say "$question"
    jarvis_capture_hold
    left="$(jpill_hold_left)" || left=unreadable
    if [[ $left =~ ^[0-9]+$ ]] && ((left > 8)); then sleep "$((left - 8))"; fi
    expect_poll "the held question has 7 seconds left" 7 jpill_hold_left
    SHOT_SETTLE_S=1 take "jarvis-pill-$mode-$place-$1"
    expect "the running-out line is drawn after the picture" drawn jpill_run_out
    expect "the question still holds in its last seconds after its picture" held jpill_hold_state
    jarvis_capture_stop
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
  # One place: each state's name with no other box open (listening before
  # words, a task once its question is answered, thinking after the task,
  # a spoken answer, rest, and the scripted brain's stream error, which
  # draws no step), then the question's last seconds with motion on: in
  # each card shape and glass choice at the bottom, in today's look at the
  # top. The scene sets only the card shape and glass, never motion.
  jpill_place() {
    local before="$failures"
    # A spoken answer opens no box only while Jarvis's voice is on.
    jarvis_capture_voice off
    jarvis_capture_listen
    jpill_pill listening Listening hover
    ((failures == before)) || return 1
    jarvis_capture_commit
    : >"$gates/hold-tool"
    jarvis_capture_hold
    jarvis_capture_confirm
    jpill_pill task Working
    jarvis_capture_release
    expect_poll "the turn thinks after its task" thinking jarvis_capture_state phase
    jpill_pill thinking Thinking
    jarvis_capture_answer
    jpill_pill speaking Speaking
    jarvis_capture_stop
    expect_poll "the conversation reaches idle" idle jarvis_capture_state phase
    jpill_pill idle Ready
    : >"$gates/fail-brain"
    jarvis_capture_say "$question"
    : >"$gates/brain"
    expect_poll "the scripted stream error reaches the fault" error jarvis_capture_state phase
    rm -f -- "${gates:?}/fail-brain"
    jpill_pill fault @fault
    # A fresh daemon clears the fault, as between places: a talk-down
    # while it stands leaves the capture closed and the orb red.
    jarvis_capture_restart
    expect_poll "the theme's motion runs for the running-out line" on jpill_motion
    if [[ $place != bottom ]]; then
      jpill_timeout timeout
    else
      for shape in rounded square; do
        jpill_set appearance cardShape "\"$shape\""
        expect_poll "the cards draw $shape" "\"$shape\"" ipc smoke themeValue cardShape
        for glass in on off; do
          if [[ $glass == on ]]; then jpill_set appearance glassEnabled -; else jpill_set appearance glassEnabled false; fi
          expect_poll "glass is $glass" "$glass" jpill_glass
          expect_poll "the theme's motion still runs" on jpill_motion
          jpill_timeout "timeout-$shape-glass-$glass"
        done
      done
    fi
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
    [[ $first == true ]] || jarvis_capture_restart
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
  jarvis_scripted_restore "$saved/daemon" "$saved/engine"
  user_config_restore "$saved/config"
  expect "the pill capture restores its configuration" ok ipc shell reloadConfig
  tree_rescan "the Jarvis pill sources are restored"
  jarvis_restore_requirements
}
