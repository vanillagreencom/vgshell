# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-states_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis vgs.settings vgs.bar; }

# Production views, with the same private Session ports as jarvis-console.
# State transitions use Service.intent and the shipped say/stop IPC. The
# microphone status comes from the private audio server.
#
# One talk's states, once per orb place: a tree with the Orb place setting
# takes the bottom and then the top place, named
# jarvis-states-MODE-PLACE-STATE; an older tree takes its one place under
# jarvis-states-MODE-STATE. Each state image appends `PLACE STATE BOX` to
# jarvis-orb-boxes-MODE.txt in the output folder, BOX being the orb's
# [x, y, w, h] in logical pixels or `absent`, so a reader compares the orb's
# centre across one place's states. The bottom place also takes the bar's
# tooltips, menus, the hidden orb and the asks count. In the dark mode a
# film of the whole flow per place follows the images, as
# jarvis-states-dark-PLACE-flow.mp4, with each step's time in events.tsv.
scene_jarvis-states() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/jarvis-states-$1"
  local gates="$sandbox/jarvis-states-$1-gates" hide_show=false x y box
  local mode="$1" place=bottom placed=false skydive=false places=(bottom) recorder=""
  local boxes="$SHOT_DIR/jarvis-orb-boxes-$1.txt"
  local question="What is on my calendar today?"
  local answer="You have three things today. The design review is at ten, lunch with Sam is at noon, and the dentist is at half past four."
  local screen_task='{"name":"Fill in the expense form","phase":"working","sharedWith":"OpenAI"}'
  tree_has shell/plugins/vgs.jarvis/WidgetView.js '"Hide Jarvis"' && hide_show=true
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"orbPlace"'; then placed=true; places=(bottom top); fi
  # PluginStatus refuses an undeclared key, so Skydive's task can pose only
  # on a tree whose manifest declares the screenTask status.
  tree_has shell/plugins/vgs.jarvis/manifest.json '"screenTask"' && skydive=true
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  if [[ -f $home/.local/state/vgshell/jarvis/hidden.json ]]; then
    cp -p -- "$home/.local/state/vgshell/jarvis/hidden.json" "$saved/hidden"
  fi
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Hold keeps each capture open until the scene's Stop, on either saved
  # settings interface. The separate key scene retains the actual defaults.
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
  expect "the state capture selects its fixture Home and Hold setting" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$plugin/backend/jarvisd.js"
  # The sandbox's copy of the scripted ear and the held request, in a
  # person's words, as the VGS-2939 comparison wrote them.
  python3 - "$plugin/backend/scripted-fixture.js" "$question" <<'PYWORDS' || fail "the scripted words are not written"
import json,sys
path, question = sys.argv[1:]
text = open(path).read()
for old, new in (('silent ? "" : "scripted utterance"', 'silent ? "" : ' + json.dumps(question)),
                 ('done("final", "scripted utterance")', 'done("final", ' + json.dumps(question) + ')'),
                 ('"/home/fixture/draft.txt"', '"/home/sam/Documents/old-notes.txt"')):
    assert text.count(old) == 1, old
    text = text.replace(old, new)
open(path, "w").write(text)
PYWORDS
  tree_rescan "the Jarvis state capture fixtures are scanned"
  expect "Jarvis enables for state images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for state images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis state capture daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready" '[0, 0]' jarvis_asks_read counts
  # The scripted brain answers with these words (scripted.js reply-text).
  printf '%s\n' "$answer" >"$gates/reply-text"
  jarvis_capture_state() { # phase|gateReason|approvalDrawn|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="gateReason": print(d["state"]["gate"].get("reason", "none"))
elif sys.argv[1]=="approvalDrawn":
    a=d["state"]["approval"]
    print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
else: print(d["state"][sys.argv[1]]["kind"])' "$1"
  }
  jarvis_capture_look() {
    ipc smoke layerItems vgs.jarvis ParticleOrb active,phase | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["active"]]
print(rows[0]["phase"] if len(rows)==1 else "absent")'
  }
  # `heard` once the published caption is the user's words of this talk.
  jarvis_capture_caption() {
    ipc smoke statusValues vgs.jarvis | py_reply 'import json,sys
t=json.load(sys.stdin).get("transcript")
print("heard" if t is not None and t["role"]=="user" and t["text"]==sys.argv[1] else "none" if t is None else t["role"])' "$question"
  }
  # `settled` once a drawn Words view has revealed all the reply's words.
  jarvis_capture_words() {
    ipc smoke layerItems vgs.jarvis Words settled,visible | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["visible"]]
print("none" if not rows else "settled" if all(r["settled"] for r in rows) else "progressing")'
  }
  # The status line the card draws, after its delay: the first line of the
  # one Bubble's statusKey, `none` with no card.
  jarvis_capture_status() {
    ipc smoke layerItems vgs.jarvis Bubble statusKey | py_reply 'import json,sys
keys=[r[2]["statusKey"] for r in json.load(sys.stdin) if r[2]["statusKey"]]
print("none" if not keys else keys[0].split("\n")[0] if len(keys)==1 else "cards=%d" % len(keys))'
  }
  # `top` or `bottom`: the screen half that holds the orb's centre.
  jarvis_capture_half() {
    local reading
    reading="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
    python3 -c 'import json,sys
t=sys.argv[1]; r=json.loads(t) if t.startswith("[") else None
print("absent" if r is None else "top" if r[1] + r[3] / 2 < int(sys.argv[2]) / 2 else "bottom")' "$reading" "$mon_h"
  }
  jarvis_capture_microphone() {
    local reading
    reading="$(ipc smoke readInstance service vgs.jarvis microphoneMute)" || return
    if [[ $reading == undefined ]]; then printf 'unsupported\n'; return; fi
    py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v["muted"]) if v["kind"]=="ready" else v["kind"])' <<<"$reading"
  }
  jarvis_capture_microphone_ready() {
    local reading
    reading="$(jarvis_capture_microphone)" || return
    case "$reading" in
      true|false) printf 'ready\n' ;;
      *) printf '%s\n' "$reading" ;;
    esac
  }
  jarvis_capture_muted_tip() { # MODE
    local incoming reply before="$failures" status=0
    incoming="$(jarvis_capture_microphone)" || return
    [[ $incoming != unsupported ]] || return 0
    devices_ready jarvis-states-shot || return 0
    expect_poll "the private microphone is ready" ready jarvis_capture_microphone_ready || return
    ((failures == before)) || return 1
    incoming="$(jarvis_capture_microphone)" || return
    [[ $incoming == true || $incoming == false ]] || return 1
    if [[ $incoming == false ]]; then
      reply="$(ipc vgs.jarvis invoke microphone-mute '')" && [[ $reply == ok ]] || status=1
    fi
    if ((status == 0 && failures == before)); then
      expect_poll "the real service reads the private microphone muted" true jarvis_capture_microphone || status=1
      expect_poll "the orb reads the muted microphone" 1 ipc smoke layerItemsWith vgs.jarvis Bubble micMuted true || status=1
    fi
    if ((status == 0 && failures == before)); then
      jarvis_capture_tip "$1-microphone-muted" || status=1
    fi
    if [[ $incoming == false ]]; then
      "${shell_env[@]}" wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0 || status=1
      expect_poll "the private microphone's incoming mute is restored" false jarvis_capture_microphone || status=1
    fi
    return "$status"
  }
  jarvis_capture_tip() { # NAME
    hover_widget "Jarvis's state tooltip is reached" vgs.jarvis || return 1
    expect_poll "Jarvis's state tooltip opens" true tooltip_opened vgs.jarvis
    take_posed "jarvis-states-$1"
    park_pointer
    expect_poll "Jarvis's state tooltip closes" false tooltip_opened vgs.jarvis
  }
  jarvis_capture_intent() { # INTENT
    expect "Jarvis receives $1 for its image" "" ipc smoke invokeInstance service vgs.jarvis intent "$1"
  }
  jarvis_capture_stop() {
    expect "Jarvis stops the posed turn" ok ipc vgs.jarvis invoke stop ''
    expect_poll "Jarvis's posed capture closes" closed jarvis_capture_state capture
    expect_poll "Jarvis's posed turn ends" none jarvis_capture_state turn
    expect_poll "Jarvis's posed playback ends" idle jarvis_capture_state playback
    expect_poll "Jarvis's posed request ends" none jarvis_capture_state approval
  }
  jarvis_capture_menu_read() { # bar|orb open|entries
    if [[ $1 == bar ]]; then
      local property=frameMenuEntries
      [[ $2 != open ]] || property=frameMenuOpen
      ipc smoke readInstance "$(bar_key)" vgs.jarvis "$property"
    else
      ipc smoke layerItems vgs.jarvis Bubble menuOpened,menuTexts | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["menuOpened"]]
print(json.dumps(bool(rows) if sys.argv[1]=="open" else rows[0]["menuTexts"] if len(rows)==1 else []))' "$2"
    fi
  }
  jarvis_capture_menu() { # bar|orb LABEL [IMAGE]
    local owner="$1" label="$2" image="${3:-}" point x y entries index step
    if [[ $owner == bar ]]; then
      bar_widget_reveal vgs.jarvis || return 1
      widget_right_click vgs.jarvis || return 1
    else
      point="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
      point="$(centre_of "$point")" || return 1
      [[ $point != none ]] || { fail "the Jarvis menu has no orb target"; return 1; }
      read -r x y <<<"$point"
      hover "$((x - 1))" "$y" && right_click "$x" "$y" || return 1
    fi
    expect_poll "the real $owner Jarvis menu opens" true jarvis_capture_menu_read "$owner" open
    entries="$(jarvis_capture_menu_read "$owner" entries)" || return 1
    index="$(py_reply 'import json,sys; rows=json.load(sys.stdin); print(rows.index(sys.argv[1]) if sys.argv[1] in rows else "absent")' "$label" <<<"$entries")" || return 1
    [[ $index =~ ^[0-9]+$ ]] || { fail "the $owner Jarvis menu has no $label"; return 1; }
    [[ -z $image ]] || take_posed "jarvis-states-$image"
    type_keys -k Home || return 1
    for ((step = 0; step < index; step++)); do type_keys -k Down || return 1; done
    type_keys -k Return || return 1
    expect_poll "the $label menu action closes" false jarvis_capture_menu_read "$owner" open
    park_pointer
  }
  jarvis_capture_hidden() {
    expect_poll "the real menu publishes the hidden choice" hidden jarvis_capture_state visibility
    expect_poll "the hidden overlay draws no orb" 0 ipc smoke layerItemsWith vgs.jarvis ParticleOrb visible true
    expect_poll "the hidden overlay draws no assistant words" 0 ipc smoke layerItemsWith vgs.jarvis Words visible true
    expect_poll "the widget draws its hidden J" '"vgs-letter-j-hidden"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem iconName
  }
  jarvis_capture_shown() {
    expect_poll "Show publishes the shown choice" shown jarvis_capture_state visibility
    expect_poll "Show restores the ordinary J" '"vgs-letter-j"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem iconName
  }

  # The image name of STATE at the current place.
  jarvis_capture_name() { # STATE
    if [[ $placed == true ]]; then printf 'jarvis-states-%s-%s-%s\n' "$mode" "$place" "$1"
    else printf 'jarvis-states-%s-%s\n' "$mode" "$1"; fi
  }
  # One state's image, then the orb's box beside it, read after the image
  # so the orb's open motion has ended.
  jarvis_capture_take() { # STATE
    local reading
    take "$(jarvis_capture_name "$1")"
    if reading="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)"; then
      printf '%s %s %s\n' "$place" "$1" "$reading" >>"$boxes"
    else
      printf '%s %s unreadable\n' "$place" "$1" >>"$boxes"
      fail "the orb's box beside the $place $1 image is unreadable"
    fi
  }
  # The card's status line waits about a third of a second before it names
  # a new state (VGS-2949 design, overseer change 4), so an image taken at
  # once would show the state before.
  jarvis_capture_settle() { sleep 0.5; }
  jarvis_capture_voice() { # on|off: Jarvis's voice mute
    if [[ $(jarvis_capture_state voiceMute) != "$1" ]]; then
      expect "Jarvis's voice mute turns $1" ok ipc vgs.jarvis invoke voice-mute ''
    fi
    expect_poll "Jarvis's voice mute reads $1" "$1" jarvis_capture_state voiceMute
  }
  jarvis_capture_listen() {
    jarvis_capture_intent talk-down
    expect_poll "the scripted capture opens after presentation" open jarvis_capture_state capture
    expect_poll "the listening orb draws" listening jarvis_capture_look
  }
  # The scripted ear's final words end the capture and start the turn.
  jarvis_capture_commit() {
    : >"$gates/final"
    expect_poll "the heard turn thinks" thinking jarvis_capture_state phase
  }
  jarvis_capture_say() { # TEXT
    expect "the real typed-turn entry starts thinking" ok ipc vgs.jarvis invoke say "$1"
    expect_poll "the typed turn thinks" thinking jarvis_capture_state phase
  }
  # The turn's held request, drawn on a presented frame.
  jarvis_capture_hold() {
    : >"$gates/approve-action"
    expect_poll "the scripted request is held" held jarvis_capture_state approval
    expect_poll "the real held-request view draws" confirming jarvis_capture_look
    expect_poll "the held-request frame is acknowledged" drawn jarvis_capture_state approvalDrawn
  }
  # The card's Allow, through the call its button makes
  # (Service.confirmApproval with source "button"), so the scene does not
  # depend on how the card draws its answers.
  jarvis_capture_confirm() {
    local hold
    hold="$(ipc smoke jarvisProcess | py_reply 'import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print(json.dumps({"args": [{"gen": a["gen"], "id": a["id"], "digest": a["digest"]}, "button"]}))')" ||
      { fail "the held request is unreadable"; return 1; }
    # Session refuses an answer within APPROVAL_DRAW_MS (700 ms) of the
    # presented frame that drew the request.
    sleep 1
    expect "the card's Allow answers the held request" "" ipc smoke invokeInstanceArgs service vgs.jarvis confirmApproval "$hold"
    expect_poll "the allowed task runs" acting jarvis_capture_state phase
  }
  # The running action that hold-tool kept open completes.
  jarvis_capture_release() {
    rm -f -- "${gates:?}/hold-tool"
    : >"$gates/tool"
    expect_poll "the task ends" none jarvis_capture_state action
  }
  jarvis_capture_answer() {
    : >"$gates/brain"
    expect_poll "the scripted reply speaks" speaking jarvis_capture_state phase
    expect_poll "the speaking orb draws" speaking jarvis_capture_look
  }
  # The held request's seconds left as the card counts them, `none` with
  # none counted.
  jarvis_capture_hold_left() {
    ipc smoke layerItems vgs.jarvis Bubble holdLeft | py_reply 'import json,sys
rows=[r[2]["holdLeft"] for r in json.load(sys.stdin) if r[2]["holdLeft"] > 0]
print(rows[0] if len(rows)==1 else "none" if not rows else "cards=%d" % len(rows))'
  }
  # The words of the one open box, `none` with none: the hover pill draws
  # in the overlay's box, so its open box's line is the pill's word.
  jarvis_capture_pill_word() {
    ipc smoke layerItems vgs.jarvis OverlayCard visible,open,content.status | py_reply 'import json,sys
rows=[r[2]["content.status"] for r in json.load(sys.stdin) if r[2]["visible"] and r[2]["open"]]
print("none" if not rows else rows[0] or "no-line" if len(rows)==1 else "boxes=%d" % len(rows))'
  }
  # The pointer resting on the orb's middle until its pill names STATE's
  # WORD, past the shared hover delay; then the pointer parks and the pill
  # goes.
  jarvis_capture_pill() { # STATE WORD
    local point x y
    point="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || point=none
    [[ $point == none || $point == absent ]] || point="$(centre_of "$point")" || point=none
    if [[ $point == none || $point == absent ]]; then fail "the orb has no middle for the $1 pill"; return 1; fi
    read -r x y <<<"$point"
    if ! { hover "$((x - 1))" "$y" && hover "$x" "$y"; }; then fail "the pointer does not reach the orb for the $1 pill"; return 1; fi
    local word="$2"
    # A red orb names its fault's title, which the bubble holds.
    if [[ $word == @fault ]]; then
      word="$(ipc smoke layerItems vgs.jarvis Bubble fault.title | py_reply 'import json,sys
titles=[r[2]["fault.title"] for r in json.load(sys.stdin) if r[2]["fault.title"]]
print(titles[0] if len(titles)==1 else "titles=%d" % len(titles))')" || word=unreadable
    fi
    expect_poll "the pointer on the orb shows $word" "$word" jarvis_capture_pill_word
    take_posed "$(jarvis_capture_name "pill-$1")"
    park_pointer
    expect_poll "the $1 pill goes with the pointer" none jarvis_capture_pill_word
  }
  # `held` while a request holds and the card counts 1 to 10 seconds
  # left, else what holds instead.
  jarvis_capture_hold_state() {
    local approval left
    approval="$(jarvis_capture_state approval)" || return 1
    left="$(jarvis_capture_hold_left)" || return 1
    if [[ $approval == held && $left =~ ^[0-9]+$ && $left -ge 1 && $left -le 10 ]]; then printf 'held\n'
    else printf 'approval=%s left=%s\n' "$approval" "$left"; fi
  }
  # The question in its last seconds, NAME taken while it still holds. The
  # card counts Session.APPROVAL_TIMEOUT_MS (60 s) from the request's
  # arrival on its own clock (Bubble.countHold), and Session's deadline is
  # the same fixed interval: no daemon message moves either, and a new
  # request restarts both, so nothing the fixture sends can hold the count.
  # A changing frame never settles, so the take runs with a 1 s settle
  # (shot.sh keeps the last new capture once SHOT_SETTLE_S passes): it
  # starts at 7 seconds left so the picture lands near 5, and the request
  # is read again after it, still held with 1 to 10 seconds left.
  jarvis_capture_timeout_take() { # NAME
    local left
    left="$(jarvis_capture_hold_left)" || left=unreadable
    if [[ $left =~ ^[0-9]+$ ]] && ((left > 8)); then sleep "$((left - 8))"; fi
    expect_poll "the held question has 7 seconds left" 7 jarvis_capture_hold_left
    SHOT_SETTLE_S=1 jarvis_capture_take "$1"
    expect "the question still holds in its last seconds after its picture" held jarvis_capture_hold_state
  }
  jarvis_capture_skydive() { # on|off
    if [[ $1 == on ]]; then
      expect "the Jarvis status provider is held for Skydive's task" held ipc smoke holdStatus service vgs.jarvis
      expect "Skydive's task publishes" ok ipc smoke heldStatusSet screenTask "$screen_task"
    else
      expect "Skydive's task clears" ok ipc smoke heldStatusSet screenTask null
    fi
  }
  jarvis_capture_place() { # PLACE
    [[ $placed == true ]] || return 0
    user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PYPLACE'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")["orbPlace"] = sys.argv[2]
print(json.dumps(value))
PYPLACE
    expect "the orb takes the $1 place" ok ipc shell reloadConfig
  }
  # A fresh daemon: a fault holds until a new talk, and the scripted
  # capture holds a lost device, so each place and film starts from a new
  # daemon with no gate left from the last.
  jarvis_capture_restart() {
    expect "Jarvis stops before the next place" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "the last place's daemon is gone" absent ipc smoke jarvisProcess
    rm -f -- "${gates:?}"/{device-gone,device-lost,device-back,final,brain,played,tool,hold-tool,approve-action,no-answer,screen-task,fail-brain}
    expect "Jarvis starts for the next place" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the next place's daemon answers" ready jarvis_started
    close_notices
  }

  # The bar's tooltips, menus, hidden orb and asks count, at the bottom
  # place, between a talk's states and its fault.
  jarvis_capture_extras() { # MODE
    jarvis_capture_tip "$1-ready"
    jarvis_asks_control --seed 3
    expect "the three-ask fixture refreshes" ok jarvis_asks_refresh
    expect_poll "the three-ask publication is ready" '[3, 0]' jarvis_asks_read counts
    expect "the real console opens beside the count" ok ipc shell summon window vgs.jarvis '{}'
    expect_poll "the real console maps beside the count" 1 window_count Jarvis
    jarvis_console_view tasks || return 1
    expect_poll "the console's Owner Tasks counts the same three" 3 jarvis_asks_needs_count
    take "jarvis-states-$1-asks"
    jarvis_console_view chat || return 1
    expect "the count comparison console hides" ok ipc shell hide window vgs.jarvis
    expect_poll "the count comparison console is gone" 0 window_count Jarvis
    jarvis_capture_listen
    # The listening orb while its capture finds no pause in the input. A
    # tree that reports it draws the report's line; an older tree draws the
    # orb alone.
    if tree_has shell/plugins/vgs.jarvis/Session.js '"input-unbroken"'; then
      : >"$gates/input-unbroken"
      expect_poll "the scripted capture reports an input with no pause" unbroken jarvis_capture_state sound
      expect_poll "the overlay draws the report's line" 1 ipc smoke layerItemsWith vgs.jarvis LinkText visible true
    fi
    take "jarvis-states-$1-unbroken"
    if tree_has shell/plugins/vgs.jarvis/Session.js '"input-unbroken"'; then
      : >"$gates/input-sound"
      expect_poll "the scripted pause ends the report" none jarvis_capture_state sound
    fi
    box="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
    box="$(centre_of "$box")" || return 1
    [[ $box != none ]] || { fail "the Jarvis orb has no hover point"; return 1; }
    read -r x y <<<"$box"
    hover "$x" "$y" || return 1
    # Close moved into More with the Orb place design; an older row holds it.
    if [[ $placed == true ]]; then
      expect_poll "the orb hover shows More" 1 ipc smoke layerItemsWith vgs.jarvis RowButton label More
    else
      expect_poll "the orb hover shows its icon row" 1 ipc smoke layerItemsWith vgs.jarvis RowButton label "Close Jarvis"
    fi
    take_posed "jarvis-states-$1-hover"
    park_pointer
    if [[ $hide_show == true ]]; then
      expect_poll "the focused-output host has presented the current listening badge" '"listening"' ipc smoke readInstance service vgs.jarvis barIndicator
      jarvis_capture_menu orb "Hide Jarvis" "$1-hide-menu"
      jarvis_capture_hidden
      # The Service's barIndicator is derived from core-owned
      # polish/sync/swap records on the focused output. No scene writes an
      # indicator message.
      expect_poll "hidden capture retains its real host-frame admission" '"listening"' ipc smoke readInstance service vgs.jarvis barIndicator
      expect_poll "hidden listening keeps the existing capture open" open jarvis_capture_state capture
      expect_poll "hidden listening retains the shared dot" '"success"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem stateDot
      expect_poll "hidden listening retains the shared asks count" '"3"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem count
      jarvis_capture_tip "$1-hidden-listening"
      jarvis_capture_menu bar "Show Jarvis" "$1-show-menu"
      jarvis_capture_shown
      expect_poll "Show restores the listening orb" listening jarvis_capture_look
      take "jarvis-states-$1-shown"
    fi
    jarvis_capture_muted_tip "$1" || fail "the private microphone state could not be captured or restored"
    jarvis_capture_commit
    jarvis_capture_stop
    expect_poll "the conversation reaches idle" idle jarvis_capture_state phase
    if [[ $hide_show == true ]]; then
      jarvis_capture_menu bar "Hide Jarvis"
      jarvis_capture_hidden
      jarvis_capture_tip "$1-hidden-idle"
      jarvis_capture_menu bar "Show Jarvis"
      jarvis_capture_shown
      jarvis_capture_voice on
      jarvis_capture_say "Show the capture example"
      jarvis_capture_answer
      jarvis_capture_menu orb "Hide Jarvis"
      jarvis_capture_hidden
      expect_poll "the hidden reply remains speaking" speaking jarvis_capture_state phase
      jarvis_capture_tip "$1-hidden-speaking"
      jarvis_capture_menu bar "Show Jarvis"
      jarvis_capture_shown
      jarvis_capture_stop
      jarvis_capture_voice off
      jarvis_capture_say "Show a confirmation"
      jarvis_capture_hold
      jarvis_capture_menu bar "Hide Jarvis"
      jarvis_capture_hidden
      expect_poll "the hidden request retains its acknowledged frame" drawn jarvis_capture_state approvalDrawn
      take "jarvis-states-$1-hidden-held"
      jarvis_capture_menu bar "Show Jarvis"
      jarvis_capture_shown
      jarvis_capture_stop
    fi
    jarvis_asks_control --seed 0
    expect "the empty asks fixture returns" ok jarvis_asks_refresh
    expect_poll "the empty asks publication returns" '[0, 0]' jarvis_asks_read counts
  }

  # One place's talk, in the design's order, then the console and a muted
  # answer, then its fault. The bottom place's first images (words, the
  # permission question, the task, Skydive, idle and the console) come
  # within its first minute.
  jarvis_capture_pass() { # MODE EXTRAS
    local before="$failures"
    jarvis_capture_voice off
    jarvis_capture_listen
    if [[ $placed == true ]]; then
      expect_poll "the orb stands at the $place place" "$place" jarvis_capture_half
    fi
    jarvis_capture_take listening
    ((failures == before)) || return 1
    jarvis_capture_commit
    expect_poll "the caption carries the user's words" heard jarvis_capture_caption
    jarvis_capture_take words
    jarvis_capture_settle
    jarvis_capture_take thinking
    : >"$gates/hold-tool"
    jarvis_capture_hold
    if [[ -n $hyprglass ]]; then
      shots_baseline_safety expect_poll "the held card maps in its own material layer" 1 layer_count vgs:layer-glass
      shots_baseline_safety expect_poll "the orb stays in the regular Jarvis layer" 1 layer_count vgs:layer
    fi
    jarvis_capture_take permission
    jarvis_capture_confirm
    ((failures == before)) || return 1
    jarvis_capture_settle
    jarvis_capture_take task
    if [[ $skydive == true ]]; then
      jarvis_capture_skydive on
      jarvis_capture_settle
      jarvis_capture_take skydive
      jarvis_capture_skydive off
    elif [[ $placed == true ]]; then
      fail "the Skydive image needs a screenTask status in the vgs.jarvis manifest"
    fi
    jarvis_capture_release
    jarvis_capture_answer
    jarvis_capture_settle
    jarvis_capture_take speaking
    jarvis_capture_stop
    # Older trees unmap the idle conversation. Capture that actual absence,
    # not a replacement orb, beside the branch's persistent idle orb.
    expect_poll "the conversation reaches idle" idle jarvis_capture_state phase
    jarvis_capture_take idle
    # A task whose turn ends with nothing to say; Done stands for 3 s. A
    # tree where the orb alone shows the state draws no Done.
    if tree_has shell/plugins/vgs.jarvis/WidgetView.js '"Done"'; then
      jarvis_capture_say "$question"
      : >"$gates/hold-tool"
      jarvis_capture_hold
      jarvis_capture_confirm
      jarvis_capture_release
      : >"$gates/no-answer"
      : >"$gates/brain"
      expect_poll "the task's turn ends with no answer" idle jarvis_capture_state phase
      if tree_has shell/plugins/vgs.jarvis/Bubble.qml "property string statusKey"; then
        expect_poll "the card's status line reads Done" Done jarvis_capture_status
      else
        jarvis_capture_settle
      fi
      jarvis_capture_take "done"
    fi
    # Skydive's own question, on a tree whose tools hold the screen task.
    if tree_has shell/plugins/vgs.jarvis/backend/Tools.js '"screen.task"'; then
      jarvis_capture_say "$question"
      : >"$gates/screen-task"
      jarvis_capture_hold
      jarvis_capture_take skydive-permission
      jarvis_capture_stop
    fi
    jarvis_capture_listen
    expect "the real console opens while Jarvis listens" ok ipc shell summon window vgs.jarvis '{}'
    expect_poll "the real console maps over the orb's place" 1 window_count Jarvis
    jarvis_console_view chat || fail "the console's Chat is not shown"
    jarvis_capture_take console
    jarvis_capture_commit
    jarvis_capture_hold
    jarvis_capture_take console-permission
    jarvis_capture_stop
    expect "the console hides after its images" ok ipc shell hide window vgs.jarvis
    expect_poll "the console is gone" 0 window_count Jarvis
    jarvis_capture_voice on
    jarvis_capture_say "$question"
    jarvis_capture_answer
    if tree_has shell/plugins/vgs.jarvis/Words.qml "property bool settled"; then
      expect_poll "the muted reply's words are drawn" settled jarvis_capture_words
    fi
    jarvis_capture_take muted
    jarvis_capture_stop
    jarvis_capture_voice off
    # The question with 5 seconds left: its last ten seconds draw the count.
    if tree_has shell/plugins/vgs.jarvis/Bubble.qml "property int holdLeft"; then
      jarvis_capture_say "$question"
      jarvis_capture_hold
      jarvis_capture_timeout_take permission-5s
      jarvis_capture_stop
    fi
    # The state's name the pointer on the orb shows, in each state where no
    # other box stands: listening before any words, a task once the
    # question is answered (it closes his words), thinking after the task,
    # a spoken answer, rest, and a fault a new talk repairs (the scripted
    # brain's stream error, which draws no step).
    if [[ -f $tree/shell/plugins/vgs.jarvis/OverlayCard.qml ]]; then
      jarvis_capture_listen
      jarvis_capture_pill listening Listening
      jarvis_capture_commit
      : >"$gates/hold-tool"
      jarvis_capture_hold
      jarvis_capture_confirm
      jarvis_capture_pill task Working
      jarvis_capture_release
      expect_poll "the turn thinks after its task" thinking jarvis_capture_state phase
      jarvis_capture_pill thinking Thinking
      jarvis_capture_answer
      jarvis_capture_pill speaking Speaking
      jarvis_capture_stop
      expect_poll "the conversation reaches idle" idle jarvis_capture_state phase
      jarvis_capture_pill idle Ready
      : >"$gates/fail-brain"
      jarvis_capture_say "$question"
      : >"$gates/brain"
      expect_poll "the scripted stream error reaches the fault" error jarvis_capture_state phase
      rm -f -- "${gates:?}/fail-brain"
      jarvis_capture_pill fault @fault
      # A new talk repairs the fault, so the next images start from rest.
      jarvis_capture_listen
      jarvis_capture_commit
      jarvis_capture_stop
    fi
    if [[ $2 == true ]]; then jarvis_capture_extras "$1" || fail "the bar, menu and hidden images were not captured whole"; fi
    jarvis_capture_listen
    : >"$gates/device-lost"
    expect_poll "the scripted device loss reaches the fault view" error jarvis_capture_state phase
    expect_poll "the fault orb draws" error jarvis_capture_look
    jarvis_capture_take fault
    if [[ $2 == true && $hide_show == true ]]; then
      jarvis_capture_menu bar "Hide Jarvis"
      jarvis_capture_hidden
      expect_poll "the hidden fault remains active" error jarvis_capture_state phase
      jarvis_capture_tip "$1-hidden-fault"
      jarvis_capture_menu bar "Show Jarvis"
      jarvis_capture_shown
    fi
    ((failures == before))
  }

  # The VGS-2939 comparison's recorder: the output's middle strip on the
  # orb's side, from the nested display.
  jarvis_capture_mark() { printf '%s\t%s\t%s\n' "$1" "$2" "$(now_ms)" >>"$SHOT_DIR/events.tsv"; }
  jarvis_capture_film() { # PLACE
    local name="jarvis-states-$mode-$1-flow" file width height left top=0 i
    file="$SHOT_DIR/$name.mp4"
    # yuv420p, for players at large, takes even sides.
    width=$((mon_w < 960 ? mon_w : 960)); height=$((mon_h < 640 ? mon_h : 640))
    width=$((width / 2 * 2)); height=$((height / 2 * 2))
    left=$(((mon_w - width) / 2))
    [[ $1 == top ]] || top=$((mon_h - height))
    # The answer's words show only while Jarvis's voice is muted.
    jarvis_capture_voice on
    spawn_display "$SHOT_DIR/$name.log" "${shell_env[@]}" -- wf-recorder -y --no-dmabuf -c libx264 -x yuv420p \
      -p preset=ultrafast -p crf=18 -g "$left,$top ${width}x$height" -f "$file" || { fail "the film $name did not start"; return 1; }
    recorder="$spawn_pid"
    for ((i = 0; i < 50; i++)); do [[ -s $file ]] && break; sleep 0.1; done
    [[ -s $file ]] || fail "the film $name did not start"
    jarvis_capture_mark "$name" recording
    # Each pause holds a state long enough to read in the film.
    sleep 1
    jarvis_capture_mark "$name" listening
    jarvis_capture_listen
    sleep 1.5
    jarvis_capture_mark "$name" words
    jarvis_capture_commit
    sleep 1.5
    jarvis_capture_mark "$name" permission
    : >"$gates/hold-tool"
    jarvis_capture_hold
    sleep 1.5
    jarvis_capture_mark "$name" task
    jarvis_capture_confirm
    sleep 2
    if [[ $skydive == true ]]; then
      jarvis_capture_mark "$name" skydive
      jarvis_capture_skydive on
      sleep 2.5
    fi
    jarvis_capture_release
    # Skydive's task ends as the answer starts, so the film shows the small
    # orb return to its size as Jarvis speaks.
    jarvis_capture_mark "$name" answer
    if [[ $skydive == true ]]; then jarvis_capture_skydive off; fi
    jarvis_capture_answer
    sleep 3
    jarvis_capture_mark "$name" ended
    : >"$gates/played"
    # The muted words fade 3 s after the answer ends.
    sleep 4.5
    jarvis_capture_mark "$name" end
    kill -INT "$recorder" || fail "the film $name ended early"
    wait "$recorder" || true
    recorder=""
    [[ -s $file ]] || fail "the film $name is empty"
    expect_poll "the filmed talk reaches idle" idle jarvis_capture_state phase
    jarvis_capture_voice off
  }

  local first=true
  for place in "${places[@]}"; do
    [[ $first == true ]] || jarvis_capture_restart
    first=false
    jarvis_capture_place "$place"
    local extras=false
    [[ $place != bottom ]] || extras=true
    if ! jarvis_capture_pass "$1" "$extras"; then fail "the Jarvis $place states were not captured whole"; fi
  done
  if [[ $1 == dark ]]; then
    for place in "${places[@]}"; do
      jarvis_capture_place "$place"
      jarvis_capture_restart
      if ! jarvis_capture_film "$place"; then fail "the Jarvis $place film was not recorded whole"; fi
    done
  fi
  place=bottom
  expect "Jarvis disables after state images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the state capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  rm -f -- "$plugin/backend/scripted-fixture.js" "$home/.local/state/vgshell/jarvis/voice-mute.json"
  if [[ $hide_show == true ]]; then
    if [[ -f $saved/hidden ]]; then
      cp -p -- "$saved/hidden" "$home/.local/state/vgshell/jarvis/hidden.json"
    else
      rm -f -- "$home/.local/state/vgshell/jarvis/hidden.json"
    fi
  fi
  user_config_restore "$saved/config"
  expect "the state capture restores its configuration" ok ipc shell reloadConfig
  tree_rescan "the Jarvis state capture sources are restored"
  expect "the stock daemon enables for its not-set-up view" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the stock daemon answers for its not-set-up view" ready jarvis_started
  close_notices
  expect_poll "the stock daemon reports its unconfigured gate" unconfigured jarvis_capture_state gateReason
  jarvis_capture_tip "$1-not-set-up"
  expect "Jarvis disables after its not-set-up view" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the stock capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}
