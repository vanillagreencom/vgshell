# Runs inside jarvis-keys' private scripted ports and physical keyboard.
# Its engine copy selects the scripted chained plan, so each thinking turn
# runs through the real chained engine and its words are the engine's own
# captions. No real audio, provider, authentication or network runs.
# Presentation and state poll once per IPC round trip; the open's start,
# below, is the row's one latency budget. The motion readings count the
# layer window's swapped frames after the look settles: each moving
# state swaps one within 0.2 s, read again until it does (the motion
# model), and at motion scale 0, which
# stills every state, the fault's look swaps none over 3 s, counted once
# a requested Qt frame is acknowledged and the layer is quiet, and none
# within the moving states' 0.2 s, so a reader that counts nothing fails
# the moving states and a still state
# fails them. The quiet wait reads the moving fault as swapped, and a
# redraw planted after it fails the still reading.
# The waiting orb swaps at most its look's frame rate over 2 s, and
# speaking, which draws every frame, swaps more in the same reader.
# The open and close motion: Probe.qml's recorder times each open and
# close from the overlay's `wanted` change, its layer's map request and
# window, its first listening phase, first frame and every swap through
# the move, at GUI-thread delivery with no poll, and, unjudged, where the
# GUI thread's time went over the move: each frame it started, each
# service state change and when its turn ended, each Jarvis status write
# and the status's size, with glass off and on and
# the Gallery drawing and not. Each record goes to the row log and to
# jarvis-orb-motion.jsonl in the row's logs, and every open and close must
# be read whole. Each open with the Gallery hidden must draw `rest` above
# 0 on its window's first or second frame, the value each frame drew
# (Probe.qml pairs each polish with its sync). Each open's largest gap
# between its swaps through the move and its window's first-frame time
# print beside it with the world CPU pressure over that open's talk-down
# to its read, unjudged: the first-frame time is the per-open window
# build, VGS-2676's. docs/architecture/validation.md § Latency budgets
# gives the reasoning. Home's render-loop diagnostic at 18a930c60 read the
# move starting a timer step after the first frame in 9 of 10 opens. With
# the Gallery shown a close's warm window also misses frames, so those
# opens are read and printed, not judged.
# The leak check runs twelve opens and closes, every other one a call
# whose console read a hyprctl stand-in fails, so it is never placed and
# must map no layer. They must leave the compositor's vgs:layer count at
# its base and no Jarvis layer shown. A copy that keeps its layer after
# the call ends must fail both layer readings. The shell's VmRSS prints
# after each cycle and is not judged: on Home it fell 106 MB over the
# cycles as the shell released the motion reading's memory, so no
# two-point bound there can tell a per-open leak.
# Jarvis's words are read as the bubble hands them to Words, published at
# once, so the reveal's restart cannot hide a user's line. More shows only
# while the pointer rests on the active orb, so a click on it hovers the
# orb first; Stop shows while work can be stopped; the mutes and Close are
# More's menu entries.
# The orb's centre stays in one place: the layer's middle, layout.bottom
# past the orb's drawn reach from the bottom edge, read in each
# state, with Stop shown, under a covering console and while Skydive works.
# The orb keeps its diameter over the console and during Skydive.
# While Skydive works the overlay takes the pointer on Stop's own button
# alone, beside the orb: a fast move and press on it, with no rest,
# stops the turn in each of 20 tries, and a click on the orb and on its
# line reaches the client below. At motion scale 0 the card names the
# listening state.
# Hidden capture reads the core host's completed badge frames and the
# Session observation at the scripted capture port's actual open call.
# Widget removal, bar unmapping and a widget on only the unfocused output
# must withdraw capture. These are state/order probes, not timing budgets.
# loads: scripts/qml_controls.py scripts/qml_source.py -- the row's mutation process reads these source locators
# loads: shell/plugins/vgs.jarvis/Widget.qml shell/plugins/vgs.jarvis/Bubble.qml shell/plugins/vgs.jarvis/OverlayCard.qml shell/plugins/vgs.jarvis/Service.qml shell/plugins/vgs.jarvis/Words.qml shell/plugins/vgs.jarvis/ParticleOrb.qml -- the mutation process reads these copied components
# loads: shell/plugins/vgs.jarvis/backend/jarvisd.js shell/plugins/vgs.jarvis/backend/ChainedEngine.js -- the scripted fixture prepares these copied inputs
# loads: shell/Hosts/LayerHost.qml -- a run-time load: the row observes the host that presents the lent plates
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_parent_tree="$jarvis_fixture_tree" jarvis_fixture_parent_shim="$jarvis_fixture_shim"
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_bubble_parent_gates="$jarvis_key_gates" jarvis_bubble_parent_intents="$jarvis_key_intents"
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
jarvis_fixture_begin "$jarvis_fixture_parent_tree" "$jarvis_fixture_parent_shim"
jarvis_key_resume_marker
jarvis_bubble_snapshots="$(mktemp -d "$sandbox/jarvis-bubble-snapshots.XXXXXX")"
jarvis_bubble_row_config="$jarvis_bubble_snapshots/shell.json"
jarvis_bubble_focus_output=false
jarvis_bubble_client=""
jarvis_bubble_row_focus="$(hypr -j activewindow | py_reply 'import json,sys; print(json.load(sys.stdin).get("address", ""))')"
cp -p -- "$home/.config/vgshell/shell.json" "$jarvis_bubble_row_config"
jarvis_bubble_probe_before="$(plugin_enabled acme.probe)"
case "$jarvis_bubble_probe_before" in
  True) jarvis_bubble_probe_before=true ;;
  False) jarvis_bubble_probe_before=false ;;
  *) fail "the bubble's compositor fixture enablement is unreadable: $jarvis_bubble_probe_before"; return 0 ;;
esac
jarvis_bubble_restore_probe() {
  expect "the bubble row restores its compositor fixture" ok ipc shell setPluginEnabled acme.probe "$jarvis_bubble_probe_before"
}
jarvis_bubble_close_client() { # [cleanup]
  [[ -n $jarvis_bubble_client ]] || return 0
  close_toplevel "$jarvis_bubble_client" "the client below Jarvis exits" "${1:-}" || return 1
  jarvis_bubble_client=""
}
jarvis_bubble_abandon() {
  jarvis_key_talk_up
  jarvis_key_stop
  # A fixture selection starts disabled. Abandonment restores that state,
  # rather than requiring a launcher from a start the failed step never made.
  expect "the bubble row disables Jarvis during abandonment" ok ipc shell setPluginEnabled vgs.jarvis false
  expect "abandonment drops the Jarvis service" absent ipc smoke jarvisProcess
  ipc shell hide window vgs.jarvis >/dev/null
  # The motion reading's idle source, and the leak check's stand-in.
  ipc shell hide window vgs.gallery >/dev/null
  shim_hyprctl real
  rm -f -- "${shim:?}/hyprctl.unplaced"
  if [[ -f $jarvis_bubble_snapshots/focus ]]; then
    cp -- "$jarvis_bubble_snapshots/focus" "$home/.config/hypr/hyprland.lua"
    if [[ $jarvis_bubble_focus_output == true ]]; then
      expect "the bubble row removes its extra focus output" ok hypr output remove SMOKE-JARVIS
    fi
    expect "the bubble row restores its focus rules" ok hypr reload config-only
  fi
  cp -p -- "$jarvis_bubble_row_config" "$home/.config/vgshell/shell.json.next"
  mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json"
  expect "the bubble row restores its configuration" ok ipc shell reloadConfig
  # Voice mute persists in its own record; the row leaves it off.
  rm -f -- "${home:?}/.local/state/vgshell/jarvis/voice-mute.json"
  rm -f -- "${home:?}/.local/state/vgshell/jarvis/hidden.json"
  expect "the bubble row reveals its temporarily hidden bar" ok ipc vgs.bar invoke reveal ''
  rescan "the bubble row rescans after its configuration cleanup"
  jarvis_enable
  jarvis_bubble_close_client cleanup
  if [[ -n $jarvis_bubble_row_focus ]]; then
    expect "the bubble row restores its previous focus" ok hypr dispatch "hl.dsp.focus({ window = \"address:$jarvis_bubble_row_focus\" })"
  fi
  jarvis_bubble_restore_probe
  jarvis_key_gates="$jarvis_bubble_parent_gates"
  jarvis_key_intents="$jarvis_bubble_parent_intents"
}
smoke_row_abandon=(jarvis_bubble_abandon)
expect "the bubble row enables its compositor dispatch fixture" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the bubble's compositor fixture answers before positioning" bubble probe echo bubble
leak_notifications_setup || { fail "the bubble's notification holder cannot be acquired"; return 1; }
leak_name_wait org.freedesktop.Notifications shell || { fail "the bubble's notification name is not owned by this shell"; return 1; }

jarvis_bubble_required_box() { # TYPE PROPERTY VALUE
  local box namespace=vgs:layer
  # Text and controls below or beside the orb live on the lent plate layer.
  case "$1" in Answer|DisplayedText|Label|RowButton|Words) namespace=vgs:layer-glass ;; esac
  box="$(control_box "$namespace" vgs.jarvis "$@")" || { echo unreadable; return 1; }
  [[ $box == \[* ]] || { printf '%s\n' "$box"; return 1; }
  printf '%s\n' "$box"
}
jarvis_bubble_box_control() { # BOX STATUS
  (
    local reply="$1" transport_status="$2"
    control_box() { printf '%s\n' "$reply"; return "$transport_status"; }
    local box status=0
    # Replace only the geometry transport; the reader still runs unchanged.
    box="$(jarvis_bubble_required_box "$1" "$2")" || status=$?
    printf 'status=%s box=%s\n' "$status" "$box"
  )
}
expect "absent bubble geometry is a failed reading" 'status=1 box=absent' jarvis_bubble_box_control absent 0
expect "failed bubble geometry transport is a failed reading" 'status=1 box=unreadable' jarvis_bubble_box_control absent 1
expect "present bubble geometry remains readable" 'status=0 box=[1, 2, 3, 4]' jarvis_bubble_box_control '[1, 2, 3, 4]' 0

jarvis_bubble_state() {
  ipc smoke layerWindows vgs.jarvis | py_reply '
import json,sys
rows=json.load(sys.stdin)
shown=[r for r in rows if r["visible"] and r["presented"] and r["width"]>0 and r["height"]>0]
print("presented" if len(shown)==1 else "not-presented")
'
}
jarvis_bubble_widgets() {
  ipc shell built | py_reply '
import json,sys
bars=[r for host,rows in json.load(sys.stdin).items() if host.startswith("bar:") for r in rows]
if not any(r["id"]=="acme.tick" for r in bars):
    sys.exit("jarvis-bubble: bar-reader=missing-tick")
print(sum(r["id"]=="vgs.jarvis" for r in bars))
'
}
jarvis_bubble_hide_bar() {
  local answer
  answer="$(ipc shell setPluginEnabled vgs.bar false)" || return 1
  case "$answer" in
    ok|ok\ hidden=*) echo ok ;;
    *) printf '%s\n' "$answer" ;;
  esac
}
# A value of the overlay's own look (Appearance.js), as JSON, read from the
# bubble that binds it.
jarvis_bubble_look_value() { # DOTTED_PATH
  ipc smoke layerItems vgs.jarvis Bubble look | py_reply '
import json,sys
rows=json.load(sys.stdin)
if not rows: sys.exit("jarvis-bubble: look=absent")
value=rows[0][2]["look"]
for key in sys.argv[1].split("."): value=value[key]
print(json.dumps(value))
' "$1"
}
jarvis_bubble_geometry() {
  local box window margin
  box="$(control_box vgs:layer vgs.jarvis QQuickItem objectName overlay)" &&
    window="$(surface_box vgs:layer)" &&
    margin="$(jarvis_bubble_look_value layout.bottom)" || return 1
  [[ $box == \[* && $window == \[* ]] || { echo absent; return; }
  python3 -c '
import json,sys
b,w=map(json.loads,sys.argv[1:3]); margin=float(sys.argv[3])
ok=(b[2]>0 and b[3]>0 and b[0]>=w[0] and b[1]>=w[1]
    and b[0]+b[2]<=w[0]+w[2] and b[1]+b[3]<=w[1]+w[3]
    and abs((b[0]+b[2]/2)-(w[0]+w[2]/2))<=1
    and abs((w[1]+w[3])-(b[1]+b[3])-margin)<=1)
print("bottom-centre" if ok else "wrong-geometry")
' "$box" "$window" "$margin"
}
# The orb's core, the square inside its ring, against the colour most of
# its pixels hold: `drawn` when at least 2% of them differ from it by more
# than 48 in a channel sum, `blank` when under 0.1% do, `faint` between.
# Under a hidden shader the core holds only what lies below the layer.
jarvis_bubble_pixels() {
  local box socket geometry verdict
  box="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" &&
    socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
  [[ $box == \[* ]] || { echo absent; return; }
  geometry="$(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); s=round(w*0.4); print("%d,%d %dx%d"%(x+w/2-s/2,y+h/2-s/2,s,s))' "$box")" || return 1
  verdict="$(shot_grim "$socket" "$rt_dir" -g "$geometry" -t ppm - | python3 -c '
import sys
from collections import Counter
d=sys.stdin.buffer.read().split(b"\n",3)
if len(d)!=4 or d[0]!=b"P6" or d[2]!=b"255": sys.exit("jarvis-bubble: pixels=unreadable")
w,h=map(int,d[1].split()); pixels=d[3]
if len(pixels)!=w*h*3 or w*h==0: sys.exit("jarvis-bubble: pixels=incomplete")
cells=[pixels[i:i+3] for i in range(0,len(pixels),3)]
base=Counter(cells).most_common(1)[0][0]
off=sum(sum(abs(a-b) for a,b in zip(c,base))>48 for c in cells)/len(cells)
print("drawn" if off>=0.02 else "blank" if off<0.001 else "faint")
')" || return 1
  printf '%s\n' "$verdict"
}
# Jarvis's words as the bubble draws them while its voice is muted: one
# visible Words view whose revealed words are the whole caption and whose
# reveal has ended, longer than the look's line count. Its drawn lines are
# the displayed owners inside its box, each line's words read left to right
# and the lines top to bottom. Words stand above the window, so its top
# line opens with an ellipsis and may give up its first words to fit
# (Words.qml ledByEllipsis). `latest-lines` when exactly the look's line
# count draws, the top one led by the ellipsis, and, read in order after
# it, they are the caption's last words; `unbounded` when another count
# draws; `wrong-order` otherwise; `progressing` while words still appear.
jarvis_bubble_words() {
  local views labels lines
  views="$(ipc smoke layerItems vgs.jarvis Words shown,settled,lineCount,visible)" &&
    labels="$(ipc smoke layerItems vgs.jarvis DisplayedText @display.words,visible)" || return 1
  [[ $views == \[* && $labels == \[* ]] || { printf 'jarvis-bubble: words-reader=unreadable views=%s labels=%s\n' "$views" "$labels" >&2; return 1; }
  if [[ $views == '[]' ]]; then echo absent; return; fi
  lines="$(jarvis_bubble_look_value words.lines)" || return 1
  python3 -c '
import json,sys
views,labels=map(json.loads,sys.argv[1:3]); lines=int(json.loads(sys.argv[3])); text=" ".join(sys.argv[4].split())
shown=[(s,b,v) for s,b,v in views if v["visible"]]
if not shown: print("absent"); sys.exit()
if len(shown)!=1: print("unbounded"); sys.exit()
screen,(x,y,w,h),view=shown[0]
if not view["settled"] or view["shown"]!=text: print("progressing"); sys.exit()
if view["lineCount"]<=lines: print("short"); sys.exit()
# Boxes are rounded apart, so an edge may stand one pixel out.
drawn={}
for s,b,v in labels:
    if s==screen and v["visible"] and v["@display.words"]!="" and b[2]>0 and b[0]>=x-1 and b[0]+b[2]<=x+w+1 and b[1]>=y-1 and b[1]+b[3]<=y+h+1:
        drawn.setdefault(b[1],[]).append((b[0],v["@display.words"]))
if len(drawn)!=lines: print("unbounded"); sys.exit()
rows=[" ".join(t for _,t in sorted(drawn[top])) for top in sorted(drawn)]
lead="\u2026 "
if not rows[0].startswith(lead): print("wrong-order"); sys.exit()
rows[0]=rows[0][len(lead):]
print("latest-lines" if text.endswith(" "+" ".join(rows)) else "wrong-order")
' "$views" "$labels" "$lines" "$jarvis_bubble_reply"
}
# PHASE draws its own look: the probe's orbEased reads the orb in PHASE
# with every eased value at its target, the state the look waits on, and
# then one look reading judges it. A look bound to another phase settles
# too, on that phase's values, so its failure needs no poll bound.
jarvis_bubble_look_drawn() { # PHASE
  expect_poll "the orb settles in the $1 look" "$1:settled" ipc smoke orbEased vgs.jarvis
  expect "$1 draws its own look" "$1" jarvis_bubble_look
}
# The phase whose look the shown orb draws: the orb's phase once each
# uniform of its shader holds what that phase's look in the shipped table
# (Appearance.js, read through the shell's library loader) sets: the six
# palette stops, the tone (interior, rim, saturation, presence) and the
# radius and brightness, which a driving level and a throb move only
# within the look's own drive and throb depth. Else the phase and the
# uniforms still easing toward it, or `uniforms=unreadable`.
jarvis_bubble_look() {
  local orbs shaders
  orbs="$(ipc smoke layerItems vgs.jarvis ParticleOrb phase,active)" &&
    shaders="$(ipc smoke layerItems vgs.jarvis QQuickShaderEffect uTop,uUpper,uLower,uBottom,uCore,uHot,uShape,uTone,uExtra)" || return 1
  "$node_bin" - "$orbs" "$shaders" "$repo/bin/lib/qml-library.js" "$repo/shell/plugins/vgs.jarvis/Appearance.js" <<'JS'
const [rawOrbs, rawShaders, library, table] = process.argv.slice(2);
const looks = require(library).load(table).TOKENS.state;
const orbs = JSON.parse(rawOrbs).filter(([, , value]) => value.active);
if (orbs.length !== 1) { console.log("orbs=" + orbs.length); process.exit(0); }
const [screen, box, orb] = orbs[0];
const effects = JSON.parse(rawShaders).filter(([at, place]) => at === screen && JSON.stringify(place) === JSON.stringify(box));
if (effects.length !== 1) { console.log("shaders=" + effects.length); process.exit(0); }
const want = looks[orb.phase];
if (want === undefined) { console.log("unknown=" + orb.phase); process.exit(0); }
const u = effects[0][2];
// A vector4d reads as its x, y, z and w, or as Qt's QVector4D(...) text.
const vector = value => {
    if (value !== null && typeof value === "object" && ["x", "y", "z", "w"].every(k => typeof value[k] === "number"))
        return [value.x, value.y, value.z, value.w];
    const text = typeof value === "string" ? /^QVector4D\(([^)]*)\)$/.exec(value) : null;
    const parts = text === null ? [] : text[1].split(",").map(Number);
    return parts.length === 4 && parts.every(Number.isFinite) ? parts : null;
};
const [shape, tone, extra] = [u.uShape, u.uTone, u.uExtra].map(vector);
if (shape === null || tone === null || extra === null) { console.log("uniforms=unreadable"); process.exit(0); }
const v = key => want[key].value;
const near = (a, b) => Math.abs(a - b) <= 1e-3;
const within = (a, low, high) => a >= low - 1e-3 && a <= high + 1e-3;
const easing = ["top", "upper", "lower", "bottom", "core", "hot"].filter(stop =>
    u["u" + stop[0].toUpperCase() + stop.slice(1)].toLowerCase().slice(-6) !== v(stop).toLowerCase().slice(1, 7));
["interior", "rim", "saturation", "presence"].forEach((key, i) => { if (!near(tone[i], v(key))) easing.push(key); });
if (!within(shape[0], v("radius"), v("radius") * (1 + v("driveRadius")))) easing.push("radius");
if (!within(extra[0], v("brightness") - v("throbDepth"), v("brightness") + v("driveBright") + v("throbDepth"))) easing.push("brightness");
console.log(easing.length === 0 ? orb.phase : orb.phase + ":easing=" + easing.join(","));
JS
}
# `quiet` when the Jarvis layer window the probe watches swaps no frame
# over 3 s, after acknowledging a requested Qt frame and then finding the
# window quiet: two reads 0.1 s apart that agree, within 20 such reads.
# A change that just
# happened, such as a font change, redraws the layer a few times however
# short its scaled transition is, so the count waits for those swaps
# rather than for a duration. `swapped` when the window swaps inside the
# 3 s or never goes quiet within the 20 reads. At motion scale 0 every
# state reads `quiet`. A PLANT command runs between the quiet wait and the
# count, where the control plants a redraw.
jarvis_bubble_still() { # [PLANT...]
  local before after reads request quiet=false failures=0 behaviour_failures=0
  # expect reads this helper in a subshell; its admission keeps the normal
  # poll bound, while a control's additional subshell keeps the short bound.
  local smoke_poll_scope=$((smoke_poll_scope + 1))
  request="$(ipc smoke layerFrameRequest)" || return 1
  [[ $request =~ ^pending:([1-9][0-9]*)$ ]] || { printf 'frame-admission=%s\n' "$request"; return 1; }
  # Probe owns the fresh Qt-frame acknowledgement. Its passive status poll
  # requests no further frame, so only the admission drives a redraw.
  expect_poll "the watched Jarvis layer acknowledges its requested Qt frame" ready ipc smoke layerFrameStatus "${BASH_REMATCH[1]}" >&2 || return 1
  ((failures == 0)) || return 1
  before="$(ipc smoke layerFrames)" || return 1
  for reads in $(seq 1 20); do
    sleep 0.1
    after="$(ipc smoke layerFrames)" || return 1
    [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]] || { echo "unreadable before=$before after=$after"; return; }
    if ((after == before)); then quiet=true; break; fi
    before="$after"
  done
  if [[ $quiet != true ]]; then
    printf '        jarvis_layer_quiet=none reads=%s last=%s\n' "$reads" "$after" >&2
    echo swapped
    return
  fi
  if (($# > 0)); then "$@" || return 1; fi
  # The acceptance interval is a real 3 s presentation observation.
  sleep 3
  after="$(ipc smoke layerFrames)" || return 1
  [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]] || { echo "unreadable before=$before after=$after"; return; }
  printf '        jarvis_layer_frames_before=%s after=%s interval_s=3\n' "$before" "$after" >&2
  if ((after == before)); then echo quiet; else echo swapped; fi
}
jarvis_bubble_disconnected_still_control() {
  local reading status=0
  reading="$(jarvis_bubble_still)" || status=$?
  printf 'status=%s reading=%s\n' "$status" "$reading"
}
# `advancing` when the Jarvis layer window the probe watches swaps a frame
# within 0.2 s, read after the look's transition and two frames at 60 Hz,
# as voice.sh's voice_frames_advancing reads; `stopped` otherwise.
jarvis_bubble_advancing() {
  local transition before after
  transition="$(jarvis_bubble_look_value orb.transition)" || return 1
  sleep "$(python3 -c 'import sys; print((int(sys.argv[1]) + 34) / 1000)' "$transition")"
  before="$(ipc smoke layerFrames)" || return 1
  sleep 0.2
  after="$(ipc smoke layerFrames)" || return 1
  [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]] || { echo "unreadable before=$before after=$after"; return; }
  if ((after > before)); then echo advancing; else echo stopped; fi
}
# `paced` when the Jarvis layer window the probe watches swaps at most
# 15% over RATE frames a second across 2 s, read after the look's
# transition; `unpaced` otherwise. RATE is the waiting look's
# `frameRate`, which the waiting orb must hold and the speaking orb, which
# draws every frame of the nested output's 60, must pass. The rate prints
# to stderr.
jarvis_bubble_paced() { # RATE
  local transition before after
  transition="$(jarvis_bubble_look_value orb.transition)" || return 1
  sleep "$(python3 -c 'import sys; print((int(sys.argv[1]) + 34) / 1000)' "$transition")"
  before="$(ipc smoke layerFrames)" || return 1
  # The reading is a real 2 s of presented frames.
  sleep 2
  after="$(ipc smoke layerFrames)" || return 1
  [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ && $1 =~ ^[1-9][0-9]*$ ]] || { echo "unreadable before=$before after=$after rate=$1"; return; }
  printf '        jarvis_layer_frames_per_s=%s rate=%s interval_s=2\n' "$(((after - before) / 2))" "$1" >&2
  if (((after - before) * 100 <= $1 * 2 * 115)); then echo paced; else echo unpaced; fi
}
# Plant a redraw of the watched Jarvis layer window itself, through the
# probe's own frame request. The bubble's text stands on the lent plate
# layer (Bubble.qml `plateLayer`), which the host may map in another
# window, so a change to the text need not redraw the counted one.
jarvis_bubble_plant_redraw() {
  local request
  request="$(ipc smoke layerFrameRequest)" || return 1
  [[ $request =~ ^pending:[1-9][0-9]*$ ]] || { printf 'planted-frame=%s\n' "$request" >&2; return 1; }
}
jarvis_bubble_voice_key() { hold_send "down 133" "down 37" "down 58" "up 58" "up 37" "up 133"; }
jarvis_bubble_buttons() { ipc smoke layerItemsWith vgs.jarvis RowButton label "$1"; }
# LayerHost sizes the plate window from Bubble.plateBounds. Wait for its
# compositor rectangle before moving from the orb to a button on that layer.
jarvis_bubble_plate_ready() {
  local bounds main plate
  bounds="$(ipc smoke layerItems vgs.jarvis Bubble shown,plateBounds.x,plateBounds.y,plateBounds.width,plateBounds.height)" &&
    main="$(surface_box vgs:layer)" && plate="$(surface_box vgs:layer-glass)" || return 1
  [[ $main == \[* && $plate == \[* ]] || { echo absent; return; }
  python3 -c '
import json,sys
rows,main,plate=map(json.loads,sys.argv[1:])
shown=[v for _,_,v in rows if v["shown"]]
if len(shown)!=1: print("pending"); sys.exit()
x,y,w,h=[shown[0]["plateBounds."+k] for k in ("x","y","width","height")]
want=[main[0]+x,main[1]+y,w,h]
print("ready" if w>0 and h>0 and plate==want else "plate=%s want=%s" % (plate,want))
' "$bounds" "$main" "$plate"
}
# The bridge starts inside the hit square and reaches the capsule on the
# other layer. Its full height meets the capsule, with no gap between them.
jarvis_bubble_pointer_path() {
  local hit bridge pill
  hit="$(jarvis_bubble_required_box QQuickItem objectName orbHit)" &&
    bridge="$(jarvis_bubble_required_box QQuickItem objectName iconBridge)" &&
    pill="$(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName iconPill)" || return 1
  [[ $pill == \[* ]] || { echo absent; return; }
  python3 -c '
import json,sys
hit,bridge,pill=map(json.loads,sys.argv[1:])
print("jarvis-bubble: hit=%s bridge=%s capsule=%s" % (hit,bridge,pill),file=sys.stderr)
hx,hy,hw,hh=hit; bx,by,bw,bh=bridge; px,py,pw,ph=pill
ok=(min(hw,hh,bw,bh,pw,ph)>0 and hx<bx<hx+hw and by<hy+hh and by+bh>hy
    and abs(bx+bw-px)<=1 and abs(by-py)<=1 and abs(bh-ph)<=1)
print("connected" if ok else "separated")
' "$hit" "$bridge" "$pill"
}
# The words a visible Words view has revealed, `none` with none shown.
jarvis_bubble_shown() {
  ipc smoke layerItems vgs.jarvis Words shown,settled,visible | py_reply '
import json,sys
rows=[v for _,_,v in json.load(sys.stdin) if v["visible"]]
print("none" if not rows else rows[0]["shown"] if rows[0]["settled"] else "progressing")
'
}
jarvis_bubble_caption() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
s=json.load(sys.stdin)["status"]; t=s.get("transcript")
print("none" if t is None else "current" if t["gen"]==s["detail"]["state"]["gen"] and t["role"]=="assistant" else "stale")
'
}
# The words each bubble hands its Words view, which Words publishes at once
# while its reveal starts over: with PHRASE, `handed` when a bubble hands
# words holding it and `absent` when none does; with none, `empty` when
# every bubble hands none and `words` otherwise. `no-words` when no Words
# view is read.
jarvis_bubble_handed() { # [PHRASE]
  ipc smoke layerItems vgs.jarvis Words text | py_reply '
import json,sys
texts=[v["text"] for _,_,v in json.load(sys.stdin)]
phrase=sys.argv[1]
if not texts: print("no-words")
elif phrase: print("handed" if any((" "+t+" ").find(" "+phrase+" ")!=-1 for t in texts) else "absent")
else: print("empty" if all(t.strip()=="" for t in texts) else "words")
' "${1:-}"
}
# The committed words of the current conversation as Session publishes
# them on each chained request, a role-user caption, written through the
# held status writer so no assistant line can come first.
jarvis_bubble_user_caption() {
  local gen
  gen="$(ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["state"]["gen"])')" ||
    { fail "the current conversation is readable"; return 0; }
  expect "the service status writer is held for the user caption" held ipc smoke holdStatus service vgs.jarvis
  expect "the user's committed words reach the caption" ok ipc smoke heldStatusSet transcript \
    "{\"gen\": $gen, \"role\": \"user\", \"text\": \"scripted utterance\", \"stage\": \"final\", \"rev\": 1}"
}
# Whether the user's caption cleared Jarvis's words. The caption reaches
# Words inside the heldStatusSet call that writes it: PluginStatus.set
# stores the record, and the bubble's caption and words bindings
# (Bubble.qml) re-evaluate in that turn, so the call's `ok` is the state
# this waits on and one reading judges it.
jarvis_bubble_user_cleared() { expect "a caption of the user's words clears Jarvis's words" empty jarvis_bubble_handed; }
# What the scripted voice was asked to say since record FROM, each sentence
# named: the long request's two stated steps, its answer, and any other line,
# an acknowledgement, which these words make none of.
jarvis_bubble_said() { # FROM|count
  python3 - "$jarvis_key_gates/effects.jsonl" "$1" <<'PY'
import json,sys
try:
    rows=[json.loads(line) for line in open(sys.argv[1]) if line.strip()]
except (OSError, ValueError):
    rows=[]
said=[row.get("text","") for row in rows if row.get("kind")=="speech-speak"]
if sys.argv[2]=="count":
    print(len(said))
    sys.exit(0)
names=[]
for text in said[int(sys.argv[2]):]:
    if "Reading the Fidelity pages" in text: names.append("step1")
    elif "Searching records" in text: names.append("step2")
    elif "The balance is ready" in text: names.append("answer")
    else: names.append("ack")
print(",".join(names) or "none")
PY
}
# Re-publish a real caption from the ended conversation to test the generation
# consumer after the next turn has supplied its own authoritative user text.
jarvis_bubble_old_caption() {
  expect "the service status writer is held for the old-caption control" held ipc smoke holdStatus service vgs.jarvis
  expect "the earlier caption reaches the existing status input" ok ipc smoke heldStatusSet transcript "$jarvis_bubble_earlier"
}
# After jarvis_bubble_begin: one thinking turn; on request, the engine's
# scripted reply releases its words.
jarvis_bubble_think() { # [caption]
  jarvis_key_talk_up
  jarvis_key_commit
  [[ ${1-} == caption ]] || return 0
  jarvis_key_gate reply
  expect_poll "the service publishes this conversation's assistant caption" current jarvis_bubble_caption
}
jarvis_bubble_no_capture() {
  expect_poll "an unavailable indicator releases capture" closed jarvis_key_state capture
  expect "the daemon records indicator gone" gone jarvis_key_state indicator
}
jarvis_bubble_monitor() {
  hypr -j monitors | py_reply 'import json,sys; print(next((m["name"] for m in json.load(sys.stdin) if m["focused"]), ""))'
}
jarvis_bubble_focused() { # EXPECTED_OUTPUT
  local rows
  rows="$(ipc smoke layerWindows vgs.jarvis)" || return 1
  py_reply '
import json,sys
shown=[r for r in json.load(sys.stdin) if r["shown"] or r["visible"]]
if not shown:
    print("pending")
else:
    print("focused" if all(r["screen"]==sys.argv[1] for r in shown) else "wrong-output")
' "$1" <<<"$rows"
}
jarvis_bubble_loss_control() {
  (failures=0 behaviour_failures=0
   jarvis_bubble_no_capture >"$sandbox/jarvis-bubble-loss-control.log"
   echo "$failures")
}
jarvis_bubble_pass() { # X Y
  local down up
  down="$(other_events '^button 272 pressed$')" &&
    up="$(other_events '^button 272 released$')" || return 1
  hover "$1" "$2" && click "$1" "$2" || return 1
  expect_poll "a decorative point delivers press to the client below" "$((down + 1))" other_events '^button 272 pressed$'
  expect_poll "a decorative point delivers release to the client below" "$((up + 1))" other_events '^button 272 released$'
  rest_pointer || fail "the pointer returns to rest after a decorative click"
}
# The active orb's centre, where the pointer shows the icon row and a
# right click opens the Jarvis menu: "X Y", or a failed reading.
jarvis_bubble_orb_centre() {
  local box
  box="$(jarvis_bubble_required_box ParticleOrb active true)" || return 1
  python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2), round(y+h/2))' "$box"
}
# Read the displayed size of the active orb in output coordinates.
jarvis_bubble_orb_diameter() {
  local box
  box="$(jarvis_bubble_required_box ParticleOrb active true)" || return 1
  python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(w) if w>0 and w==h else "invalid")' "$box"
}
# Both answers must be drawn without a shortcut or a hint.
jarvis_bubble_answer_keys() {
  ipc smoke layerItems vgs.jarvis Answer shortcut,hint,visible | py_reply '
import json,sys
rows=[v for _,_,v in json.load(sys.stdin) if v["visible"]]
print("unnamed" if len(rows)==2 and all(not v.get("hint") and not v.get("shortcut") for v in rows) else "unexpected")
'
}
# The drawn orb's centre against its one place: the layer's middle, the
# look's layout.bottom past the orb's drawn reach from the layer's
# bottom edge, whatever the orb draws at: `fixed`, or `moved` with both.
jarvis_bubble_centre() {
  local orb window margin size reach
  orb="$(jarvis_bubble_required_box ParticleOrb active true)" && window="$(surface_box vgs:layer)" &&
    margin="$(jarvis_bubble_look_value layout.bottom)" && size="$(jarvis_bubble_look_value orb.size)" &&
    reach="$(jarvis_bubble_look_value orb.reach)" || return 1
  [[ $window == \[* ]] || return 1
  python3 -c '
import json,math,sys
o,w=map(json.loads,sys.argv[1:3]); margin,size,reach=map(float,sys.argv[3:6])
radius=size/2-math.floor((1-reach)*size/2+0.5)
x,y=o[0]+o[2]/2,o[1]+o[3]/2
ex,ey=w[0]+w[2]/2,w[1]+w[3]-margin-radius
print("fixed" if abs(x-ex)<=1 and abs(y-ey)<=1 else "moved %.1f,%.1f want %.1f,%.1f" % (x,y,ex,ey))
' "$orb" "$window" "$margin" "$size" "$reach"
}
# Whether the overlay's menu entries hold every LABEL: `holds` or the
# missing ones. More's menu and a right click draw these entries.
jarvis_bubble_menu_holds() { # LABEL...
  ipc smoke layerItems vgs.jarvis Bubble menuEntries | py_reply '
import json,sys
labels=[e["label"] for _,_,v in json.load(sys.stdin) for e in v["menuEntries"]]
missing=[l for l in sys.argv[1:] if l not in labels]
print("holds" if not missing else "missing " + ",".join(missing))
' "$@"
}
# Whether the open menu draws every LABEL: `shows`, or `closed`.
jarvis_bubble_menu_shows() { # LABEL...
  jarvis_bubble_menu | py_reply '
import json,sys
rows=json.load(sys.stdin)
print("closed" if not isinstance(rows,list) or not rows else "shows" if all(l in rows for l in sys.argv[1:]) else "missing")
' "$@"
}
# The first line of the status line the card draws, "" for none.
jarvis_bubble_status() {
  ipc smoke layerItems vgs.jarvis Bubble statusKey | py_reply '
import json,sys
rows=[v["statusKey"] for _,_,v in json.load(sys.stdin) if v["statusKey"]]
print(rows[0].split("\n")[0] if rows else "none")
'
}
# More's menu entry LABEL, chosen through More on the capsule.
jarvis_bubble_more_choose() { # LABEL
  jarvis_bubble_click "More"
  expect_poll "More opens its menu" true jarvis_bubble_menu_open
  type_keys -k Escape || return 1
  expect_poll "Escape closes More's menu" '[]' jarvis_bubble_menu
  jarvis_bubble_menu_choose "$1"
}
# The open Jarvis menu's entries, [] while it is closed.
jarvis_bubble_menu() {
  ipc smoke layerItems vgs.jarvis Bubble menuTexts | py_reply '
import json,sys
rows=[v["menuTexts"] for _,_,v in json.load(sys.stdin) if v["menuTexts"]]
print(json.dumps(rows[0] if len(rows)==1 else [] if not rows else "menus=%d" % len(rows)))
'
}
jarvis_bubble_menu_open() {
  ipc smoke layerItems vgs.jarvis Bubble menuOpened | py_reply 'import json,sys; print(str(any(v["menuOpened"] for _,_,v in json.load(sys.stdin))).lower())'
}
jarvis_bubble_menu_choose() { # LABEL [TYPE PROPERTY VALUE]
  local point box x y index step
  if (($# == 1)); then point="$(jarvis_bubble_orb_centre)" || return 1
  else
    box="$(jarvis_bubble_required_box "$2" "$3" "$4")" || return 1
    point="$(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$box")" || return 1
  fi
  read -r x y <<<"$point" || return 1
  right_click "$x" "$y" || return 1
  expect_poll "the overlay opens its shared menu" true jarvis_bubble_menu_open
  index="$(jarvis_bubble_menu | py_reply 'import json,sys; rows=json.load(sys.stdin); print(rows.index(sys.argv[1]) if sys.argv[1] in rows else "absent")' "$1")" || return 1
  [[ $index =~ ^[0-9]+$ ]] || { fail "the overlay menu has no $1: $index"; return 1; }
  type_keys -k Home || return 1
  for ((step = 0; step < index; step++)); do type_keys -k Down || return 1; done
  type_keys -k Return || return 1
  expect_poll "$1 closes the overlay menu" '[]' jarvis_bubble_menu
  rest_pointer
}
# The observation is the service's read-only, scoped core publication, not
# the widget's requested key or a configured placement.
jarvis_bubble_bar_frame() { # present|listening|other-output
  local frames focus process
  frames="$(ipc smoke readInstance service vgs.jarvis barPresentations)" &&
    focus="$(ipc smoke readInstance service vgs.jarvis focusedOutput)" &&
    process="$(ipc smoke jarvisProcess)" || return 1
  py_reply '
import json,sys
rows=json.load(sys.stdin); focus=json.loads(sys.argv[1])
s=json.loads(sys.argv[2])["status"]["detail"]["state"]; want=sys.argv[3]
current=[r for r in rows if r["key"] in (str(s["gen"])+":present",str(s["gen"])+":listening")]
focused=[r for r in current if r["output"]==focus]
if want=="other-output":
    ok=not focused and any(r["output"]!=focus and r["key"]==str(s["gen"])+":listening" and r["dot"]=="success" for r in current)
elif want=="listening":
    ok=any(r["key"]==str(s["gen"])+":listening" and r["dot"]=="success" for r in focused)
else: ok=bool(focused)
print(want if ok else "pending")
' "$focus" "$process" "$1" <<<"$frames"
}
jarvis_bubble_hide_blocked() {
  ipc smoke layerItems vgs.jarvis Bubble menuEntries | py_reply '
import json,sys
rows=json.load(sys.stdin)
entries=[e for _,_,v in rows for e in v["menuEntries"] if e.get("intent")=="hide"]
print("blocked" if entries and all(e.get("disabledReason") for e in entries) else "unavailable")
'
}
# Read all built copies, including the unmapped ones: hidden ordinary
# content must not hand Words a caption or retain the card or the icon
# capsule; required text keeps its card alone.
jarvis_bubble_hidden() { # quiet|required
  local bubbles orbs plates
  bubbles="$(ipc smoke layerItems vgs.jarvis Bubble hidden,answerText,capturePresented,iconsShown,presented,shown)" &&
    orbs="$(ipc smoke layerItems vgs.jarvis ParticleOrb visible,active)" &&
    plates="$(ipc smoke layerItems vgs.jarvis GlassSurface objectName,visible)" || return 1
  py_reply '
import json,sys
rows=json.load(sys.stdin); orbs=json.loads(sys.argv[1]); plates=json.loads(sys.argv[2]); required=sys.argv[3]=="required"
names={"iconPill","textCard"}
built={v["objectName"] for _,_,v in plates}
if not names<=built: sys.exit("jarvis-bubble: plates-reader=missing " + ",".join(sorted(names-built)))
shown=sorted(v["objectName"] for _,_,v in plates if v["visible"] and v["objectName"] in names)
ok=bool(rows) and bool(orbs) and all(v["hidden"] and v["answerText"]=="" and not v["capturePresented"] and not v["iconsShown"] for _,_,v in rows)
ok=ok and all(not v["visible"] and not v["active"] for _,_,v in orbs)
if required: ok=ok and any(v["shown"] and v["presented"] for _,_,v in rows) and shown==["textCard"]
else: ok=ok and shown==[] and all(not v["shown"] for _,_,v in rows)
print("required" if ok and required else "quiet" if ok else "wrong-content")
' "$orbs" "$plates" "$1" <<<"$bubbles"
}
jarvis_bubble_hidden_loss() {
  expect_poll "loss of the focused bar badge retires capture" closed jarvis_key_state capture
  expect_poll "the daemon observes the bar indicator withdrawn" gone jarvis_key_state barIndicator
  expect "hidden required text grants no orb indicator" gone jarvis_key_state indicator
  expect "indicator withdrawal preserves the hidden choice" hidden jarvis_key_state visibility
}
# The fixture records Session's state before calling the capture port.
# Require at least one hidden open, and no hidden open before its own
# generation's listening observation or with an orb observation.
jarvis_bubble_hidden_opens() {
  python3 - "$jarvis_key_gates/effects.jsonl" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1])
try: rows=[json.loads(line) for line in p.read_text().splitlines()]
except (OSError,ValueError): print("unreadable"); sys.exit()
if not all(isinstance(r,dict) for r in rows): print("unaccepted"); sys.exit()
opens=[r for r in rows if r.get("kind")=="capture-open" and r.get("visibility",{}).get("kind")=="hidden"]
ok=bool(opens) and all(r.get("barIndicator")=={"kind":"listening","gen":r.get("gen")} and r.get("indicator")=={"kind":"gone"} for r in opens)
print("framed-before-open" if ok else "unframed")
PY
}
jarvis_bubble_point() { # LABEL
  local lookup=(vgs:layer-glass vgs.jarvis RowButton label "$1")
  local box previous="" hovered point x y i
  smoke_poll_tries 100 1
  for ((i = 1; i <= smoke_poll_n; i++)); do
    box="$(control_box "${lookup[@]}")" || return 1
    if [[ $box == absent ]]; then
      # A missed move can let the capsule hide. Only the orb can show it again.
      previous=""
      point="$(jarvis_bubble_orb_centre)" || return 1
      read -r x y <<<"$point" || return 1
      hover "$x" "$y" || return 1
    else
      point="$(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box")" || return 1
      read -r x y <<<"$point" || return 1
      x=$((x + i % 2))
      hover "$x" "$y" || return 1
      hovered="$(control_hovered "${lookup[@]}")" || return 1
      if [[ $hovered == true && $previous == "$box" ]]; then
        point="$(control_box "${lookup[@]}")" || return 1
        if [[ $point == "$box" ]]; then
          printf '%s %s\n' "$x" "$y"
          return 0
        fi
      fi
      previous=""
      if [[ $hovered == true ]]; then previous="$box"; fi
    fi
    sleep 0.1
  done
  return 1
}
jarvis_bubble_click() { # LABEL
  local point x y
  if ! point="$(jarvis_bubble_orb_centre)"; then
    fail "the orb under the $1 button is readable"
    return 0
  fi
  read -r x y <<<"$point"
  hover "$x" "$y" || { fail "the pointer reaches the orb under the $1 button"; return 0; }
  expect_poll "the pointer on the orb shows the $1 button" 1 jarvis_bubble_buttons "$1"
  if ! point="$(jarvis_bubble_point "$1")"; then
    fail "the labelled $1 button reports hover before click"
    printf 'jarvis-bubble: pointer-not-ready=%s\n' "$1"
    ipc smoke layerItems vgs.jarvis RowButton label,hovered,visible >&2 || true
    ipc smoke layerWindows vgs.jarvis >&2 || true
    return 0
  fi
  read -r x y <<<"$point" || { fail "the labelled $1 button point is unreadable"; return 0; }
  click "$x" "$y" || fail "the labelled $1 button click is not delivered"
}
jarvis_bubble_begin() {
  if [[ $(jarvis_key_state conversation) != ended ]]; then
    jarvis_key_talk_up
    expect "Close retires the prior call" ok ipc vgs.jarvis invoke close ''
    expect_poll "the prior call is ended" ended jarvis_key_state conversation
  fi
  jarvis_key_talk_down
  expect_poll "capture waits for its selected indicator then listens" listening jarvis_key_state phase
  if [[ $(jarvis_key_state visibility) == hidden ]]; then
    expect_poll "hidden listening has a focused host-framed badge" listening jarvis_bubble_bar_frame listening
    expect_poll "hidden listening draws no ordinary overlay" quiet jarvis_bubble_hidden quiet
  else
    expect_poll "the listening bubble has presented on its own host" presented jarvis_bubble_state
  fi
}

# The real service acknowledges the frame, then Session applies its draw
# interval. Repeated physical presses exercise that interval without a sleep.
jarvis_bubble_approval() { # action|release
  jarvis_bubble_begin
  jarvis_bubble_think
  jarvis_key_gate "approve-$1"
  expect_poll "the scripted request reaches the held region" held jarvis_key_state approval
}
jarvis_bubble_acknowledged() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
'
}
jarvis_bubble_request() {
  local state buttons clips fields
  state="$(ipc smoke jarvisProcess)" &&
    buttons="$(ipc smoke layerItems vgs.jarvis Answer variant,visible,text)" &&
    clips="$(ipc smoke layerItems vgs.jarvis Words text)" &&
    fields="$(ipc smoke layerItems vgs.jarvis DisplayedText role,visible)" || return 1
  "$node_bin" - "$state" "$buttons" "$clips" "$fields" "$jarvis_key_gates/effects.jsonl" "$repo/shell/plugins/vgs.jarvis/backend/ToolRouter.js" <<'JS'
const [rawState, rawButtons, rawClips, rawFields, effects, file] = process.argv.slice(2);
const fs = require("node:fs"), assert = require("node:assert/strict"), crypto = require("node:crypto");
const status = JSON.parse(rawState).status, state = status.detail.state, held = state.approval;
const calls = fs.readFileSync(effects, "utf8").trim().split("\n").map(JSON.parse);
const canonical = require("node:vm").runInNewContext(fs.readFileSync(file, "utf8") + "\ncanonical",
    { require: require("node:module").createRequire(file), module: { exports: {} }, Buffer });
try {
    assert.equal(held.kind, "held");
    assert.notEqual(held.shownAt, null);
    if (state.voiceMute.kind === "on") assert.equal(status.replyCard ?? null, null, "the actionable card owns the held question");
    const call = calls.find(row => row.kind === "approval-call" && row.id === held.id);
    assert.ok(call);
    assert.equal(call.gen, state.gen);
    assert.equal(call.op, held.brain);
    assert.equal(call.purpose, held.purpose);
    if (held.purpose === "action") {
        assert.deepEqual(call.call, { id: "files.delete", args: { path: "/home/fixture/draft.txt" } });
        assert.equal(held.tool, "files.delete");
        assert.equal(held.physical, true);
        assert.equal(held.digest, crypto.createHash("sha256").update(call.call.id + "\n" + canonical(call.call.args)).digest("hex"));
    } else {
        assert.equal(held.purpose, "release");
        assert.equal(call.call, null);
        assert.equal(held.tool, "fixture");
        assert.equal(held.physical, false);
    }
    const buttons = JSON.parse(rawButtons).filter(([, , value]) => value.visible).sort((a, b) => a[1][0] - b[1][0]);
    assert.deepEqual(buttons.map(([, , value]) => [value.text, value.variant]),
        held.purpose === "action" ? [["Cancel", "ghost"], ["Delete", "danger"]] : [["No", "ghost"], ["Yes", "secondary"]]);
    const [left, right] = buttons.map(([, box]) => box);
    assert.ok(left[2] > 0 && right[2] > 0 && left[0] + left[2] < right[0]);
    assert.equal(left[1], right[1]);
    const labels = JSON.parse(rawFields);
    const fields = labels.filter(([, , value]) => value.visible);
    const questions = fields.filter(([, box, value]) => value.role === "bodyStrong" && box[1] < left[1]);
    assert.equal(questions.length, 1);
    assert.ok(questions[0][1][2] > 0 && questions[0][1][3] > 0);
    if (held.purpose === "action") {
        const paths = fields.filter(([, box, value]) => value.role === "hint" && box[1] >= questions[0][1][1] + questions[0][1][3] && box[1] < left[1]);
        assert.ok(paths.length > 0);
        paths.sort((a, b) => a[1][1] - b[1][1]);
        assert.ok(paths[0][1][2] > 0 && paths[0][1][3] > 0);
    }
    // Jarvis's words, which voice mute draws above the orb, give way to
    // the held question: no bubble hands its Words view a word beside it.
    // The handed text, not the revealed words: Words reveals one word each
    // `words.step` and is hidden until the first, so a read of `shown`
    // can land before a word that would draw.
    const clips = JSON.parse(rawClips);
    assert.ok(clips.length > 0);
    assert.deepEqual(clips.filter(([, , value]) => value.text.trim() !== "").map(([, , value]) => value.text), []);
    console.log(1);
} catch (error) {
    if (!(error instanceof assert.AssertionError)) throw error;
    console.error("jarvis-bubble: held-contract=" + error.message);
    console.log(0);
}
JS
}
jarvis_bubble_confirm_key() {
  hold_send "down 133" "down 37" "down 29" "up 29" "up 37" "up 133"
  jarvis_key_state approval
}
jarvis_bubble_answer_button() { # BUTTON
  local point x y
  point="$(point_item vgs:layer-glass vgs.jarvis Answer text "$1")" || return 1
  read -r x y <<<"$point" || return 1
  click "$x" "$y" || return 1
  jarvis_key_state approval
}
jarvis_bubble_accept() { # key|BUTTON EFFECT EXPECTED
  if [[ $1 == key ]]; then
    expect_poll "the effective key confirms the drawn request" none jarvis_bubble_confirm_key
  else
    expect_poll "the bubble button answers its drawn request" none jarvis_bubble_answer_button "$1"
  fi
  expect "the answer reaches the request owner exactly once" "$3" jarvis_key_effects "$2"
}
# The console's message field against the bubble's card, in layout
# pixels: `clear` when the card does not meet it and it lies whole inside
# the focused output, `overlap` or `outside` otherwise. The field is the
# console's empty message TextArea: no draft is typed.
jarvis_bubble_console() {
  local field orb card output reach
  field="$(control_box window:Jarvis window vgs.jarvis TextArea '')" &&
    orb="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" &&
    card="$(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName textCard)" &&
    reach="$(jarvis_bubble_look_value orb.reach)" &&
    output="$(hypr -j monitors | py_reply 'import json,sys; m=next(m for m in json.load(sys.stdin) if m["focused"]); print(json.dumps([m["x"], m["y"], m["width"] / m["scale"], m["height"] / m["scale"]]))')" || return 1
  [[ $field == \[* && $orb == \[* ]] || { echo absent; return; }
  # The orb draws nothing past its reach; the card counts only while drawn.
  python3 -c '
import json,math,sys
field,orb,out=map(json.loads,sys.argv[1:4]); card=sys.argv[4]; reach=float(sys.argv[5])
inset=math.floor((1-reach)*orb[2]/2+0.5)
drawn=[orb[0]+inset,orb[1]+inset,orb[2]-2*inset,orb[3]-2*inset]
boxes=[drawn]+([json.loads(card)] if card.startswith("[") else [])
inside=lambda r: r[0]>=out[0] and r[1]>=out[1] and r[0]+r[2]<=out[0]+out[2] and r[1]+r[3]<=out[1]+out[3]
meets=lambda a,b: a[0]<b[0]+b[2] and b[0]<a[0]+a[2] and a[1]<b[1]+b[3] and b[1]<a[1]+a[3]
print("outside" if not inside(field) else "overlap" if any(meets(b,field) for b in boxes) else "clear")
' "$field" "$orb" "$output" "$card" "$reach"
}
# The console's address and the position that puts its bottom edge on its
# output's work-area bottom and centres it on the work area, so it covers
# the orb's place at the bottom centre (Bubble.qml `covered`), whatever
# size the nested output has: `ADDRESS X Y`. With "clear", keep its left
# edge on that same output, beyond the centred overlay.
jarvis_bubble_console_low() {
  local client monitors
  client="$(window_of Jarvis address at size monitor)" && monitors="$(hypr -j monitors)" || return 1
  python3 -c '
import json,sys
(address,at,size,monitor),ms=map(json.loads,sys.argv[1:3])
m=next(m for m in ms if m["id"]==monitor)
right = m["x"] + m["width"] / m["scale"] - m["reserved"][2]
left = int(right - 16) if sys.argv[3] == "clear" else int((m["x"] + m["reserved"][0] + right - size[0]) / 2)
print(address, left, int(m["y"] + m["height"] / m["scale"] - m["reserved"][3] - size[1]))
' "$client" "$monitors" "${1:-}"
}
jarvis_bubble_console_hold() {
  local address x y
  expect "the Jarvis console summons over the bubble's client" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps" 1 window_count Jarvis
  # The drag needs a floating console. Read its geometry after the float.
  address="$(window_address Jarvis)" || { fail "the console's address is readable"; return 0; }
  expect "the console accepts the float request" ok probe dispatch "floatWindow $address set"
  expect_poll "the console floats before the drag" '[true]' window_of Jarvis floating
  read -r address x y < <(jarvis_bubble_console_low) || { fail "the console's low position is readable"; return 0; }
  expect "the console moves into the bubble's bottom band" ok probe dispatch "moveWindow $address $x $y"
  geometry expect_poll "the console's low position is read back" "[[$x, $y]]" window_of Jarvis at
  jarvis_bubble_approval action
  expect_poll "the held request over the console is drawn" drawn jarvis_bubble_acknowledged
}
# The held card lifts above the console's message field and returns to
# the plates' gap above the drawn orb once the console moves clear.
# Read both boxes in output coordinates across the two layers.
jarvis_bubble_card_gap() {
  local orb card reach gap
  orb="$(jarvis_bubble_required_box ParticleOrb active true)" &&
    card="$(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName textCard)" &&
    reach="$(jarvis_bubble_look_value orb.reach)" &&
    gap="$(jarvis_bubble_look_value plate.gap)" || return 1
  [[ $card == \[* ]] || { echo absent; return; }
  python3 -c '
import json,math,sys
orb,card=map(json.loads,sys.argv[1:3]); reach,gap=map(float,sys.argv[3:5])
inset=math.floor((1-reach)*orb[2]/2+0.5)
actual=orb[1]+inset-card[1]-card[3]
print("returned" if abs(actual-gap)<=1 else "lifted" if actual>gap+1 else "gap %.1f want %.1f" % (actual,gap))
' "$orb" "$card" "$reach" "$gap"
}
# A floating drag within this workspace produces no workspace event. Read
# back both the compositor's client and the actual layer after each move.
jarvis_bubble_move_clear() {
  local address x y
  read -r address x y < <(jarvis_bubble_console_low clear) || { fail "the console's clear position is readable"; return; }
  expect "move the floating console clear of the held card" ok probe dispatch "moveWindow $address $x $y"
  geometry expect_poll "the compositor reports the console clear of the band" "[[$x, $y]]" window_of Jarvis at
  geometry expect_poll "the orb keeps its diameter once the console leaves its place" "$(jarvis_bubble_look_value orb.size)" jarvis_bubble_orb_diameter
  geometry expect_poll "the held card returns to the orb after the console moves clear" returned jarvis_bubble_card_gap
}
jarvis_bubble_console_drag() {
  local address x y
  read -r address x y < <(jarvis_bubble_console_low) || { fail "the overlapped console's position is readable"; return; }
  jarvis_bubble_move_clear
  expect "move the same floating console back into the band" ok probe dispatch "moveWindow $address $x $y"
  geometry expect_poll "the compositor reports the console back in the band" "[[$x, $y]]" window_of Jarvis at
  geometry expect_poll "the console back over the orb's place keeps its field clear" clear jarvis_bubble_console
  geometry expect_poll "the returning console lifts the card again" lifted jarvis_bubble_card_gap
}
jarvis_bubble_console_unmap() {
  expect "the Jarvis console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the Jarvis console unmaps" 0 window_count Jarvis
}
jarvis_bubble_console_return() {
  geometry expect_poll "closing the console leaves the orb in its place" fixed jarvis_bubble_centre
}
jarvis_bubble_console_close() {
  jarvis_bubble_console_unmap
  jarvis_bubble_console_return
  jarvis_key_stop
  jarvis_key_stop_assertion
}

jarvis_disable
jarvis_key_gates="$sandbox/jarvis-bubble-gates"
jarvis_key_intents="$jarvis_key_gates/received-intents.jsonl"
mkdir -p -- "$jarvis_key_gates"
# Each disposable daemon has its own command inputs. Preserve its cumulative
# call accounts, but never deliver a predecessor's unconsumed gate to it.
python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-bubble-routes \
  "$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js" "$jarvis_bubble_parent_gates" "$jarvis_key_gates"
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" --held-approvals "$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/jarvisd.js"
"$node_bin" "$source_repo/scripts/fixtures/jarvis/scripted.js" --chained-engine "$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
# Distinct alphabetic words wrap beyond the last three lines at the widest
# bubble without clipping a word. Fewer words take fewer real reveal steps.
jarvis_bubble_reply='scripted reply adventurous conservationists photograph multicolored hummingbirds alongside endangered butterflies '
jarvis_bubble_reply+='while documenting speckled caterpillars transparent dragonflies and iridescent damselflies near windswept headlands '
jarvis_bubble_reply+='overlooking sheltered waterways between mountainous archipelagos before thunderstorms gather overhead'
# The private scripted module reads these inputs when its daemon starts.
jarvis_bubble_scenario() { # [APPROVAL_CONTROL]
  python3 - "$jarvis_fixture_tree/shell/plugins/vgs.jarvis/backend" "$jarvis_bubble_reply" "${1:-}" <<'PY'
import json, os, sys, tempfile
from pathlib import Path
backend, reply, approval = sys.argv[1:]
with tempfile.NamedTemporaryFile(mode="w", dir=backend, prefix="scripted-fixture.", delete=False) as stage:
    json.dump({"reply": reply, "traceCapture": True, "approval": approval}, stage)
try:
    os.replace(stage.name, Path(backend) / "scripted-fixture.json")
finally:
    Path(stage.name).unlink(missing_ok=True)
PY
}
jarvis_bubble_scenario
jarvis_fixture_copy jarvis-bubble-input "$jarvis_fixture_tree" "$jarvis_fixture_shim"
jarvis_bubble_select() {
  jarvis_key_talk_up
  if [[ $(ipc smoke jarvisProcess) != absent ]]; then jarvis_disable; fi
  find "$jarvis_key_gates" -maxdepth 1 -type f ! -name '*.jsonl' -delete
  jarvis_fixture_begin "$sandbox/tree-jarvis-bubble-input" "$sandbox/tree-jarvis-bubble-input.commands"
  jarvis_key_resume_marker
}
jarvis_bubble_control() { # CONTROL
  python3 -B "$source_repo/scripts/smoke/mutate.py" --jarvis-row-control "jarvis-bubble-$1" "$jarvis_fixture_tree"
}
jarvis_rescan
jarvis_enable
expect_poll "no requirement notice stands over the bubble's client" null notice_shown
expect_poll "ready idle maps no bubble" 0 layer_count vgs:layer
expect "the Jarvis widget unplaces without disabling its service" ok ipc shell setPluginPlaced vgs.jarvis false
expect "the build contains no Jarvis bar widget" 0 jarvis_bubble_widgets
expect "the console opens for the first call" ok ipc shell summon window vgs.jarvis '{}'
expect_poll "the console maps tiled" '[false]' window_of Jarvis floating
jarvis_bubble_begin
geometry expect_poll "the listening orb keeps its centre over the lone tile" fixed jarvis_bubble_centre
geometry expect_poll "the orb keeps its diameter over the lone tile" "$(jarvis_bubble_look_value orb.size)" jarvis_bubble_orb_diameter
if ! open_other "$sandbox/toplevel-jarvis-bubble.log"; then fail "the client below Jarvis maps"; return 1; fi
jarvis_bubble_client="$other_pid"
expect_poll "the client below Jarvis has keyboard focus" '["smoke.other", "Other window"]' active_window
geometry expect_poll "the orb keeps its centre as the console takes half the width" fixed jarvis_bubble_centre
expect "the tile change keeps capture live" open jarvis_key_state capture
jarvis_bubble_console_unmap
geometry expect_poll "the bubble clears reserved space and sits at bottom centre" bottom-centre jarvis_bubble_geometry
jarvis_bubble_look_drawn listening
expect "the bubble takes no keyboard focus" '["smoke.other", "Other window"]' active_window
geometry expect_poll "the orb draws without a Jarvis bar widget" drawn jarvis_bubble_pixels
expect "control: hide only the bubble's shader" ok ipc smoke layerShaderSet vgs.jarvis ParticleOrb false
geometry expect_poll "control: the same pixel reader sees the hidden shader" blank jarvis_bubble_pixels
expect "the shader is restored" ok ipc smoke layerShaderSet vgs.jarvis ParticleOrb true
geometry expect_poll "the restored orb draws" drawn jarvis_bubble_pixels
expect "the bar disables independently of Jarvis" ok jarvis_bubble_hide_bar
expect_poll "the orb still presents without any bar" presented jarvis_bubble_state
geometry expect_poll "the bubble follows the free area without a bar" bottom-centre jarvis_bubble_geometry
expect "the bar returns without restarting Jarvis" ok ipc shell setPluginEnabled vgs.bar true
expect_poll "the bubble follows the restored reserved space" presented jarvis_bubble_state
expect_poll "Hide explains the missing focused bar widget" blocked jarvis_bubble_hide_blocked
expect "Hide refuses without a presented widget" 'refused: hide=indicator' ipc vgs.jarvis invoke hide ''
expect "a refused Hide leaves the orb choice shown" shown jarvis_key_state visibility

geometry expect_poll "the listening orb stands in its place" fixed jarvis_bubble_centre
expect "More hides while the pointer is away from the orb" 0 jarvis_bubble_buttons "More"
if ! orb_box="$(jarvis_bubble_required_box ParticleOrb active true)"; then
  fail "the bubble's orb is unreadable: $orb_box"
  jarvis_bubble_abandon
  return 0
fi
# Bash arithmetic takes whole numbers.
read -r orb_x orb_y orb_w orb_h < <(python3 -c 'import json,sys; print(*map(round, json.loads(sys.argv[1])))' "$orb_box")
# The listening orb takes the pointer on its centre alone: its canvas left
# of the ring is decorative.
jarvis_bubble_pass "$((orb_x + orb_w / 20))" "$((orb_y + orb_h / 2))"
hover "$((orb_x + orb_w / 2))" "$((orb_y + orb_h / 2))" || fail "the pointer reaches the listening orb's centre"
expect_poll "the pointer on the listening orb shows More" 1 jarvis_bubble_buttons "More"
geometry expect_poll "the listening capsule's plate window fits its requested bounds" ready jarvis_bubble_plate_ready
geometry expect_poll "the hit square reaches More's capsule across the bridge" connected jarvis_bubble_pointer_path
expect "the listening orb has no square Stop action" 0 jarvis_bubble_buttons "Stop Jarvis"
if ! mute_box="$(jarvis_bubble_required_box RowButton label 'More')"; then
  fail "the shown icon row is unreadable: $mute_box"
  jarvis_bubble_abandon
  return 0
fi
read -r mute_x mute_y mute_w mute_h < <(python3 -c 'import json,sys; print(*map(round, json.loads(sys.argv[1])))' "$mute_box")
# The canvas's empty rim above and left of the capsule passes clicks
# through. Use the visible hit square, which the orb's drawn reach caps.
if hit_box="$(jarvis_bubble_required_box QQuickItem objectName orbHit)"; then
  read -r hit_x hit_y hit_w hit_h < <(python3 -c 'import json,sys; print(*map(round, json.loads(sys.argv[1])))' "$hit_box")
  if ((hit_x + hit_w < mute_x && hit_y > orb_y)); then
    jarvis_bubble_pass "$((hit_x + hit_w + (mute_x - hit_x - hit_w) / 2))" "$((orb_y + (hit_y - orb_y) / 2))"
  else
    fail "the icon capsule reaches the decorative point: hit=$hit_box mute=$mute_box"
  fi
else
  fail "the orb's hit square is unreadable: $hit_box"
fi
expect_poll "More hides once the pointer leaves the orb" 0 jarvis_bubble_buttons "More"
# A right click on the listening orb's centre opens the Jarvis menu at the
# click, with its visibility action. Escape dismisses it.
right_click "$((orb_x + orb_w / 2))" "$((orb_y + orb_h / 2))" || fail "the right click on the listening orb is not delivered"
expect_poll "a right click on the listening orb opens the menu with the mutes, Close and Hide" shows jarvis_bubble_menu_shows "Mute Jarvis's voice" "Mute microphone" "Close Jarvis" "Hide Jarvis"
type_keys -k Escape || fail "Escape on the Jarvis menu failed"
expect_poll "Escape closes the Jarvis menu" "[]" jarvis_bubble_menu
rest_pointer || fail "the pointer returns to rest after the Jarvis menu"
expect "decorative clicks and the menu keep capture live" open jarvis_key_state capture
jarvis_bubble_click "More"
expect_poll "More opens the same entries" shows jarvis_bubble_menu_shows "Mute Jarvis's voice" "Mute microphone" "Close Jarvis" "Hide Jarvis"
type_keys -k Escape || fail "Escape on More's menu failed"
expect_poll "Escape closes More's menu" "[]" jarvis_bubble_menu
expect "the menu keeps capture live" open jarvis_key_state capture
geometry expect_poll "the orb keeps its centre after the menu closes" fixed jarvis_bubble_centre
geometry expect_poll "the orb keeps its diameter after the menu closes" "$orb_w" jarvis_bubble_orb_diameter
jarvis_bubble_think
expect_poll "Stop shows beside the thinking orb with no hover" 1 jarvis_bubble_buttons "Stop Jarvis"
geometry expect_poll "the orb keeps its centre while Stop shows" fixed jarvis_bubble_centre
jarvis_bubble_click "Stop Jarvis"
jarvis_key_stop_assertion
expect_poll "Stop keeps the open conversation visible" presented jarvis_bubble_state
jarvis_key_stop
hold_barrier
expect "another physical Stop leaves the idle call open" active jarvis_key_state conversation
# Skydive at work: the orb keeps its diameter and centre, its line names the
# task, and Stop, while work can be stopped, stands alone beside the orb,
# whose button is the overlay's one input. Each try starts a turn, rests
# the pointer away and presses Stop with one move and press, as Skydive's
# pointer or a quick hand does; the first try first clicks under the
# orb and under the line, which reach the client below and leave the turn
# running.
expect "the service status writer is held for the screen task" held ipc smoke holdStatus service vgs.jarvis
expect "a running screen task reaches the overlay" ok ipc smoke heldStatusSet screenTask '{"name": "Fill in the expense form", "phase": "working", "sharedWith": "OpenAI"}'
expect_poll "the screen task's line names the task" "Fill in the expense form" jarvis_bubble_status
geometry expect_poll "the orb keeps its diameter while Skydive works" "$(jarvis_bubble_look_value orb.size)" jarvis_bubble_orb_diameter
geometry expect_poll "the orb keeps its centre while Skydive works" fixed jarvis_bubble_centre
expect_poll "no Stop stands beside the orb while nothing can be stopped" 0 jarvis_bubble_buttons "Stop Jarvis"
for ((skydive_try = 1; skydive_try <= 20; skydive_try++)); do
  jarvis_key_talk_down
  expect_poll "Skydive try $skydive_try: capture listens" listening jarvis_key_state phase
  jarvis_bubble_think
  expect_poll "Skydive try $skydive_try: Stop stands beside the orb" 1 jarvis_bubble_buttons "Stop Jarvis"
  if ((skydive_try == 1)); then
    read -r skydive_x skydive_y < <(jarvis_bubble_orb_centre) || fail "the orb's centre is readable"
    jarvis_bubble_pass "$skydive_x" "$skydive_y"
    if skydive_line="$(jarvis_bubble_required_box Label objectName statusLine)"; then
      read -r skydive_x skydive_y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$skydive_line")
      jarvis_bubble_pass "$skydive_x" "$skydive_y"
    else
      fail "the screen task's line is readable: $skydive_line"
    fi
    expect "the clicks below leave the turn running" pending jarvis_key_stopped
  fi
  rest_pointer || fail "Skydive try $skydive_try: the pointer rests away from Stop"
  if skydive_stop="$(jarvis_bubble_required_box RowButton label "Stop Jarvis")"; then
    read -r skydive_x skydive_y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$skydive_stop")
    click "$skydive_x" "$skydive_y" || fail "Skydive try $skydive_try: the press on Stop is not delivered"
    expect_poll "Skydive try $skydive_try: one move and press on Stop stops the turn" stopped jarvis_key_stopped
  else
    fail "Skydive try $skydive_try: Stop's box is readable: $skydive_stop"
  fi
done
expect "the screen task ends" ok ipc smoke heldStatusSet screenTask null
geometry expect_poll "the orb keeps its diameter after Skydive" "$orb_w" jarvis_bubble_orb_diameter
read -r orb_x orb_y < <(jarvis_bubble_orb_centre)
hover "$orb_x" "$orb_y" || fail "the pointer reaches the idle orb"
expect_poll "the idle orb's menu holds Close" holds jarvis_bubble_menu_holds "Close Jarvis"
expect_poll "the idle controls hide Stop" 0 jarvis_bubble_buttons "Stop Jarvis"
jarvis_bubble_more_choose "Close Jarvis" || fail "Close from More's menu is not delivered"
expect_poll "Close ends the idle call" ended jarvis_key_state conversation
expect_poll "Close releases its overlay" 0 layer_count vgs:layer

# Voice mute stays on from here through the mutation controls, so Jarvis's
# words draw; the words section turns it off and on again.
jarvis_bubble_begin
jarvis_bubble_more_choose "Mute Jarvis's voice" || fail "voice mute from More's menu is not delivered"
expect_poll "More's voice entry mutes Jarvis's voice" on jarvis_key_state voiceMute
expect_poll "More's voice entry names its next action" holds jarvis_bubble_menu_holds "Unmute Jarvis's voice"
expect "voice mute keeps capture live" open jarvis_key_state capture
jarvis_key_talk_up
jarvis_key_stop
jarvis_key_stop_assertion

for jarvis_bubble_answer in key Delete Cancel Yes No; do
  jarvis_bubble_purpose=action
  case "$jarvis_bubble_answer" in Yes|No) jarvis_bubble_purpose=release ;; esac
  jarvis_bubble_effect=tool-start
  case "$jarvis_bubble_answer" in Cancel|No) jarvis_bubble_effect=approval-ended ;; Yes) jarvis_bubble_effect=release-confirmed ;; esac
  jarvis_bubble_before="$(jarvis_key_effects "$jarvis_bubble_effect")"
  jarvis_bubble_approval "$jarvis_bubble_purpose"
  expect_poll "the held request receives a drawn-frame acknowledgment" drawn jarvis_bubble_acknowledged
  expect_poll "a held request draws the confirming look" confirming jarvis_bubble_look
  geometry expect "the held request leaves the orb in its place" fixed jarvis_bubble_centre
  expect "Stop steps aside for the held request's own Cancel" 0 jarvis_bubble_buttons "Stop Jarvis"
  expect "neither answer names a key" unnamed jarvis_bubble_answer_keys
  expect "the request's card draws no status line" none jarvis_bubble_status
  expect "the drawn hold binds its typed call and ordered button roles without a duplicate caption" 1 jarvis_bubble_request
  expect "drawing a hold starts no request" "$jarvis_bubble_before" jarvis_key_effects "$jarvis_bubble_effect"
  expect "approval keeps the application's keyboard focus" '["smoke.other", "Other window"]' active_window
  geometry expect_poll "the held request stays inside its surface" bottom-centre jarvis_bubble_geometry
  # A confirmed action runs until the tool gate, so its look is read.
  [[ $jarvis_bubble_answer != Delete ]] || jarvis_key_gate hold-tool
  jarvis_bubble_accept "$jarvis_bubble_answer" "$jarvis_bubble_effect" "$((jarvis_bubble_before + 1))"
  if [[ $jarvis_bubble_answer == Delete ]]; then
    expect_poll "the confirmed action runs" acting jarvis_key_state phase
    expect_poll "a running action draws the acting look" acting jarvis_bubble_look
    rm -- "${jarvis_key_gates:?}/hold-tool"
    jarvis_key_gate tool
    expect_poll "the held action completes" none jarvis_key_state action
  fi
  jarvis_key_stop
  jarvis_key_stop_assertion
done
jarvis_bubble_console_hold
geometry expect_poll "a held request leaves the console's message field whole" clear jarvis_bubble_console
geometry expect_poll "the console lifts the held card above its usual gap" lifted jarvis_bubble_card_gap
jarvis_bubble_console_drag
jarvis_bubble_console_close
expect_poll "the client below Jarvis has keyboard focus again" '["smoke.other", "Other window"]' active_window

# The chained engine says no filler before "scripted utterance"'s reply, so
# the caption carries the reply alone.
jarvis_bubble_begin
jarvis_key_gate partial
expect_poll "a partial leaves the utterance collecting" collecting jarvis_key_state turn
expect "the user's partial words are not drawn" absent jarvis_bubble_handed 'scripted draft'
jarvis_bubble_think
expect "the user's committed words are not drawn while the brain thinks" absent jarvis_bubble_handed 'scripted utterance'
jarvis_bubble_look_drawn thinking
expect "nothing draws as Jarvis's words before the reply" none jarvis_bubble_shown
jarvis_key_gate reply
expect_poll "the reply draws the latest lines of Jarvis's words" latest-lines jarvis_bubble_words
jarvis_bubble_earlier="$(ipc smoke statusValues vgs.jarvis | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["transcript"]))')"
jarvis_bubble_user_caption
jarvis_bubble_user_cleared
expect "Jarvis's caption returns to the status" ok ipc smoke heldStatusSet transcript "$jarvis_bubble_earlier"
expect_poll "the restored caption draws its latest lines" latest-lines jarvis_bubble_words
geometry expect_poll "the restored words' plate window fits its requested bounds" ready jarvis_bubble_plate_ready
# Jarvis's words draw only while its voice is muted: the button turns the
# voice on and the words go, the key mutes it again and they return.
jarvis_bubble_more_choose "Unmute Jarvis's voice" || fail "voice unmute from More's menu is not delivered"
expect_poll "More's voice entry turns Jarvis's voice on" off jarvis_key_state voiceMute
expect_poll "with its voice on, Jarvis's words are not drawn" absent jarvis_bubble_words
jarvis_bubble_voice_key
expect_poll "the Voice mute key mutes Jarvis's voice" on jarvis_key_state voiceMute
expect_poll "with its voice muted, Jarvis's words draw again" latest-lines jarvis_bubble_words
jarvis_key_stop
jarvis_key_stop_assertion
jarvis_bubble_begin
jarvis_bubble_think caption
expect_poll "the bubble draws the latest three lines of Jarvis's words" latest-lines jarvis_bubble_words
expect "the worded bubble keeps its presented indicator" presented jarvis_bubble_state
geometry expect_poll "the worded bubble stays at bottom centre" bottom-centre jarvis_bubble_geometry
geometry expect_poll "the orb keeps its centre while its words show" fixed jarvis_bubble_centre
if ! words_box="$(jarvis_bubble_required_box Words visible true)"; then
  fail "the bubble's words target is unreadable: got $words_box"
  jarvis_bubble_abandon
  return 0
fi
read -r words_x words_y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$words_box")
# Jarvis's words take the pointer while they show in an active state: a
# right click on them opens the Jarvis menu.
hover "$words_x" "$words_y" && right_click "$words_x" "$words_y" || fail "the right click on Jarvis's words is not delivered"
expect_poll "a right click on Jarvis's words opens the menu" shows jarvis_bubble_menu_shows "Unmute Jarvis's voice" "Close Jarvis" "Hide Jarvis"
type_keys -k Escape || fail "Escape on the Jarvis menu over the words failed"
expect_poll "Escape closes the Jarvis menu over the words" "[]" jarvis_bubble_menu
rest_pointer || fail "the pointer returns to rest after the words' menu"
# Motion uses the active reply, the open quiet conversation and a fault.
# Motion scale 0 must still the same fault look.
expect_poll "the reply speaks behind the played gate" speaking jarvis_key_state phase
jarvis_bubble_look_drawn speaking
expect "observe the Jarvis layer's own window" ok ipc smoke watchLayerFrames vgs.jarvis
expect_poll "speaking swaps frames" advancing jarvis_bubble_advancing
jarvis_bubble_rate="$(jarvis_bubble_look_value state.idle.frameRate)" || fail "the waiting look's frame rate is unreadable"
expect "control: speaking swaps faster than the waiting look's rate" unpaced jarvis_bubble_paced "$jarvis_bubble_rate"
jarvis_key_stop
jarvis_key_stop_assertion
expect_poll "the open conversation keeps its bubble" presented jarvis_bubble_state
expect_poll "the quiet conversation draws the idle look" idle jarvis_bubble_look
expect "observe the quiet conversation's own window" ok ipc smoke watchLayerFrames vgs.jarvis
expect_poll "the quiet orb swaps frames" advancing jarvis_bubble_advancing
expect "the quiet orb swaps at most its look's rate" paced jarvis_bubble_paced "$jarvis_bubble_rate"
jarvis_bubble_begin
jarvis_key_gate device-lost
expect_poll "device loss shows the fault" error jarvis_key_state fault
expect_poll "the fault draws the error look" error jarvis_bubble_look
expect "observe the Jarvis layer's own window" ok ipc smoke watchLayerFrames vgs.jarvis
expect_poll "the fault's orb swaps frames" advancing jarvis_bubble_advancing
expect "control: the quiet wait reads the moving fault's orb as swapped" swapped jarvis_bubble_still
# Motion scale 0 stills every state: the same reading over the same look
# swaps nothing, the planted still state the readings above must tell
# from a moving one.
jarvis_bubble_motion="$(ipc smoke themeValue motion.scale)" || fail "the theme's motion scale is unreadable before the motion-off reading"
jarvis_bubble_had_theme=false
if [[ -f ${home:?}/.config/vgshell/theme.json ]]; then
  cp -- "${home:?}/.config/vgshell/theme.json" "$sandbox/jarvis-bubble-theme.json"
  jarvis_bubble_had_theme=true
fi
printf '%s\n' '{"schemaVersion":1,"name":"jarvis-bubble-motion-off","tokens":{"motion":{"scale":0}}}' >"${home:?}/.config/vgshell/theme.json.tmp"
mv -T -- "${home:?}/.config/vgshell/theme.json.tmp" "${home:?}/.config/vgshell/theme.json"
expect_poll "the theme stills motion for the motion-off reading" 0 ipc smoke themeValue motion.scale
# The fault reply-card hold's expiry swaps this window with unchanged orb
# uniforms and text (VGS-2452, trace-base on 3a8982e8d). Await that service
# lifecycle before attributing swaps to motion; tolerate none in the count.
expect_poll "the fault reply-card hold ends before the motion-only reading" null ipc smoke readInstance service vgs.jarvis replyShown
expect "observe the Jarvis layer's own window" ok ipc smoke watchLayerFrames vgs.jarvis
expect "control: disconnect the Jarvis layer observer before admission" ok ipc smoke layerFrameListening false
expect "control: the still reader refuses a disconnected observer" 'status=1 reading=frame-admission=refused:disconnected' jarvis_bubble_disconnected_still_control
expect "restore the Jarvis layer observer before the still reading" ok ipc smoke layerFrameListening true
expect "control: at motion scale 0 the fault's orb swaps no frame over 3 s" quiet jarvis_bubble_still
expect "control: at motion scale 0 the advancing reader reads stopped over the fault's look" stopped jarvis_bubble_advancing
expect "control: a redraw after the quiet wait fails the same still reader" swapped jarvis_bubble_still jarvis_bubble_plant_redraw
if [[ $jarvis_bubble_had_theme == true ]]; then
  cp -- "$sandbox/jarvis-bubble-theme.json" "${home:?}/.config/vgshell/theme.json.tmp"
  mv -T -- "${home:?}/.config/vgshell/theme.json.tmp" "${home:?}/.config/vgshell/theme.json"
else
  rm -f -- "${home:?}/.config/vgshell/theme.json"
fi
expect_poll "the theme's motion returns after the motion-off reading" "$jarvis_bubble_motion" ipc smoke themeValue motion.scale
jarvis_bubble_more_choose "Close Jarvis" || fail "Close from More's menu is not delivered"
expect_poll "Close dismisses the device fault" none jarvis_key_state fault
jarvis_key_gate device-back
jarvis_key_talk_up
rm -f -- "${jarvis_key_gates:?}/device-gone" "${jarvis_key_gates:?}/device-back"
# At motion scale 0 the still orb's card names its state; with motion on
# the orb alone shows it.
jarvis_bubble_had_theme=false
if [[ -f ${home:?}/.config/vgshell/theme.json ]]; then
  cp -- "${home:?}/.config/vgshell/theme.json" "$sandbox/jarvis-bubble-theme.json"
  jarvis_bubble_had_theme=true
fi
printf '%s\n' '{"schemaVersion":1,"name":"jarvis-bubble-motion-off","tokens":{"motion":{"scale":0}}}' >"${home:?}/.config/vgshell/theme.json.tmp"
mv -T -- "${home:?}/.config/vgshell/theme.json.tmp" "${home:?}/.config/vgshell/theme.json"
expect_poll "the theme stills motion for the state name" 0 ipc smoke themeValue motion.scale
jarvis_bubble_begin
expect_poll "the still orb's card names listening" Listening jarvis_bubble_status
if [[ $jarvis_bubble_had_theme == true ]]; then
  cp -- "$sandbox/jarvis-bubble-theme.json" "${home:?}/.config/vgshell/theme.json.tmp"
  mv -T -- "${home:?}/.config/vgshell/theme.json.tmp" "${home:?}/.config/vgshell/theme.json"
else
  rm -f -- "${home:?}/.config/vgshell/theme.json"
fi
expect_poll "the theme's motion returns after the state name" "$jarvis_bubble_motion" ipc smoke themeValue motion.scale
expect_poll "with motion on the orb alone shows listening" none jarvis_bubble_status
jarvis_key_talk_up
jarvis_key_stop
# The open and close motion reading (VGS-2660), five opens and closes per
# condition: glass off and on, each with the Gallery hidden and shown at
# its first scroll, where its off-screen examples keep drawing (VGS-2659).
# The screensaver cover, VGS-2659's other drawing source, ends on the key
# that opens Jarvis, so no reading pairs it with an open.
jarvis_bubble_motion_opens=5
jarvis_bubble_motion_hidden() {
  ipc smoke layerWindows vgs.jarvis | py_reply 'import json,sys; print("shown" if any(r["shown"] for r in json.load(sys.stdin)) else "hidden")'
}
jarvis_bubble_motion_last() {
  ipc smoke orbMotionTrace | py_reply '
import json,sys
rows=json.load(sys.stdin)
last=rows[-1] if rows else None
if last is None: print("none")
elif last["phase"]=="open": print("open" if last["done"] else "opening")
else: print("close" if last["hidden"] is not None else "closing")'
}
jarvis_bubble_motion_pressure=()
jarvis_bubble_motion_cycle() {
  local start_ms start_us
  start_ms="$(now_ms)" start_us="$(cpu_some_us)"
  jarvis_key_talk_down
  expect_poll "the overlay opens for the motion reading" listening jarvis_key_state phase
  expect_poll "the recorder reads the open past its move" open jarvis_bubble_motion_last
  jarvis_bubble_motion_pressure+=("$(cpu_some_pct "$start_us" "$(cpu_some_us)" $(( $(now_ms) - start_ms )))")
  jarvis_key_talk_up
  expect "Close ends the call for the motion reading" ok ipc vgs.jarvis invoke close ''
  expect_poll "the call ends for the motion reading" ended jarvis_key_state conversation
  expect_poll "the recorder reads the close to its hide" close jarvis_bubble_motion_last
}
# Print each record of one condition to the row log and append them to
# the row's jsonl; `whole` when the records are the condition's opens and
# closes in turn, each with the condition's glass, a first swap and the
# move's end, an open with its first polish and a close with its hide.
jarvis_bubble_motion_read() { # GLASS IDLE
  ipc smoke orbMotionTrace | py_reply '
import json,sys
rows=json.load(sys.stdin)
glass,idle,opens,out=sys.argv[1],sys.argv[2],int(sys.argv[3]),sys.argv[4]
with open(out,"a") as f:
    f.write(json.dumps({"glass":glass,"idle":idle,"records":rows})+"\n")
for r in rows:
    times=[t for t,_ in r["swaps"]]
    gaps=[b-a for a,b in zip(times,times[1:])]
    fields=["glass="+glass,"idle="+idle,"phase="+r["phase"]]
    fields+=["%s=%s"%(k,json.dumps(r[k])) for k in ("map","window","listening","polish","restPolish","swap","restSwap","presented","end","hidden")]
    fields+=["swaps=%d"%len(times),"max_gap=%s"%(max(gaps) if gaps else None),"gaps="+",".join(map(str,gaps))]
    fields+=["bytes=%s"%json.dumps(r["bytes"]),"ticks="+",".join(map(str,r["ticks"])),
             "states="+",".join("%s:%s:%s"%tuple(s) for s in r["states"]),"writes="+",".join(map(str,r["writes"]))]
    print("        jarvis_orb_motion "+" ".join(fields),file=sys.stderr)
phases=[r["phase"] for r in rows]
if phases!=["open","close"]*opens:
    print("phases="+",".join(phases) if phases else "phases=none")
    sys.exit()
bad=[str(i) for i,r in enumerate(rows) if r["glass"]!=(glass=="on") or r["swap"] is None or r["end"] is None
     or (r["phase"]=="open" and r["polish"] is None) or (r["phase"]=="close" and r["hidden"] is None)]
print("unread="+",".join(bad) if bad else "whole")
' "$1" "$2" "$jarvis_bubble_motion_opens" "$smoke_log_dir/jarvis-orb-motion.jsonl"
}
# Each open's readings, one line `N MOVED STALL FIRST` per open in order:
# MOVED 1 or 2, the first of its first two swaps whose drawn `rest` is
# above 0, `late` when both drew 0, or `unread` when a drawn value it
# needs was not recorded; STALL the
# largest ms between two of its swaps from the first through the one after
# the move's end, FIRST the ms from `wanted` to its first swap, each
# `unread` when its swaps do not show it. The trace is TRACE when given,
# else the recorder's.
jarvis_bubble_motion_open_readings() { # [TRACE]
  { if (($#)); then printf '%s\n' "$1"; else ipc smoke orbMotionTrace; fi; } | py_reply '
import json,sys
opens=[r for r in json.load(sys.stdin) if r["phase"]=="open"]
for n,r in enumerate(opens,1):
    times=[t for t,_ in r["swaps"]]
    drawn=[rest for _,rest in r["swaps"][:2]]+[None,None]
    moved="unread"
    if drawn[0] is not None and drawn[0]>0: moved=1
    elif drawn[0]==0 and drawn[1] is not None: moved=2 if drawn[1]>0 else "late"
    gaps=[b-a for a,b in zip(times,times[1:])]
    print(n,moved,max(gaps) if gaps else "unread",times[0] if times else "unread")'
}
# `first-frames` when an open drew `rest` above 0 on its window's first
# or second frame, else `late` or `unread`.
jarvis_bubble_motion_moved() { # MOVED
  case "$1" in
    1|2) echo first-frames ;;
    late) echo late ;;
    *) echo "unread moved=$1" ;;
  esac
}
# The first-frames check's control: an open shaped like the render-loop
# diagnostic's pre-fix opens, whose first two frames drew `rest` 0.
jarvis_bubble_motion_moved_control() {
  local readings n moved stall first
  readings="$(jarvis_bubble_motion_open_readings '[{"phase":"open","swaps":[[46,0],[47,0],[70,0.162],[72,0.162],[88,0.314]]}]')" || return 1
  read -r n moved stall first <<<"$readings"
  jarvis_bubble_motion_moved "$moved"
}
# Judge one condition's opens by the first-frames check; with the Gallery
# shown, print them.
jarvis_bubble_motion_limits() { # GLASS IDLE
  local readings n moved stall first pressure count=0
  readings="$(jarvis_bubble_motion_open_readings)" ||
    { fail "the open readings with glass $1 and $2 are unreadable: $readings"; return 0; }
  while read -r n moved stall first; do
    [[ $n =~ ^[1-9][0-9]*$ ]] || { fail "the open readings with glass $1 and $2 read $n $moved $stall $first"; return 0; }
    count=$((count + 1))
    pressure="${jarvis_bubble_motion_pressure[n - 1]-unmeasured}"
    printf '        jarvis_orb_open glass=%s idle=%s n=%s moved_swap=%s stall_ms=%s first_frame_ms=%s cpu_some_pct=%s\n' "$1" "$2" "$n" "$moved" "$stall" "$first" "$pressure"
    [[ $2 == gallery-hidden ]] || continue
    expect "open $n with glass $1 draws its move on its window's first or second frame" first-frames jarvis_bubble_motion_moved "$moved"
  done <<<"$readings"
  ((count == jarvis_bubble_motion_opens)) || fail "the open readings with glass $1 and $2 count $count opens, not $jarvis_bubble_motion_opens"
}
jarvis_bubble_motion_glass() { # on|off
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json,os,sys
path,value=sys.argv[1:]
with open(path) as f: data=json.load(f)
appearance=data.setdefault("appearance",{})
appearance["glassEnabled"]=value=="on"
appearance.setdefault("glassSurfaces",{}).update(jarvis="on",flyouts="on")
with open(path+".next","w") as f: json.dump(data,f,indent=2); f.write("\n")
os.replace(path+".next",path)
print("ok")
PY
}
# The generated shell layer rule carries both blur flags (HyprlandLayer.js
# surfaceBlurLines). The global popup option belongs to the Windows row.
jarvis_bubble_motion_rule_name='^[[:space:]]*hl\.layer_rule\(\{ name = "vgs:glass", '
jarvis_bubble_motion_layer() { # [LAYER FILE]
  local rule status=0
  local expected="${jarvis_bubble_motion_rule_name}"'match = \{ namespace = "\^vgs:\(panel\|menu\|overlay\|layer\|edge\|notice\|dialog\)\$" \}, blur = true, blur_popups = true, ignore_alpha = 0\.7 \}\)$'
  rule="$(grep -E -- "$jarvis_bubble_motion_rule_name" "${1:-$hypr_layer}")" || status=$?
  case "$status" in
    0) if [[ $rule =~ $expected ]]; then echo on; else echo "invalid rule: $rule"; fi ;;
    1) echo off ;;
    *) return "$status" ;;
  esac
}
jarvis_bubble_motion_layer_control() {
  local stripped="$jarvis_bubble_snapshots/motion-no-layer-blur.lua" failures=0 behaviour_failures=0
  local log="$jarvis_bubble_snapshots/motion-no-layer-blur.log"
  sed -E "/$jarvis_bubble_motion_rule_name/d" "$hypr_layer" >"$stripped" || return 1
  expect "the shell's layer rule blurs layers and popups" on jarvis_bubble_motion_layer "$stripped" >"$log"
  grep -Fqx -- "  FAIL  the shell's layer rule blurs layers and popups: got off" "$log" || return 1
  printf '%s\n' "$failures"
}
# Swaps of a window over 1 s; each read asks the window for one frame.
jarvis_bubble_motion_rate() { # HOST ID
  local before after
  before="$(ipc smoke windowFrames "$1" "$2")" || return 1
  sleep 1
  after="$(ipc smoke windowFrames "$1" "$2")" || return 1
  [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]] || { printf 'before=%s after=%s\n' "$before" "$after"; return 1; }
  echo $((after - before))
}
if [[ $(jarvis_key_state conversation) != ended ]]; then
  expect "Close ends the call before the motion reading" ok ipc vgs.jarvis invoke close ''
  expect_poll "the call is ended before the motion reading" ended jarvis_key_state conversation
fi
expect_poll "the overlay is hidden before the motion reading" hidden jarvis_bubble_motion_hidden
jarvis_bubble_motion_config="$jarvis_bubble_snapshots/motion-shell.json"
cp -p -- "$home/.config/vgshell/shell.json" "$jarvis_bubble_motion_config"
jarvis_bubble_motion_layer_was="$(jarvis_bubble_motion_layer)"
for jarvis_bubble_motion_glass_value in off on; do
  expect "the motion reading writes glass $jarvis_bubble_motion_glass_value" ok jarvis_bubble_motion_glass "$jarvis_bubble_motion_glass_value"
  expect "the shell reloads glass $jarvis_bubble_motion_glass_value" ok ipc shell reloadConfig
  expect_poll "the shell's layer and popup blur follows glass $jarvis_bubble_motion_glass_value" "$jarvis_bubble_motion_glass_value" jarvis_bubble_motion_layer
  if [[ $jarvis_bubble_motion_glass_value == on ]]; then
    expect "Hyprland takes the glass-on layer without configuration errors" '[]' hypr_reload_errors
    expect "control: an omitted rule fails the layer and popup blur check" 1 jarvis_bubble_motion_layer_control
  fi
  for jarvis_bubble_motion_idle in hidden shown; do
    if [[ $jarvis_bubble_motion_idle == shown ]]; then
      expect "the Gallery summons for the motion reading" ok ipc shell summon window vgs.gallery '{}'
      expect_poll "the Gallery maps one window for the motion reading" 1 window_count "VGS Components"
      printf '        jarvis_orb_motion_gallery_swaps_per_s=%s\n' "$(jarvis_bubble_motion_rate window vgs.gallery)"
    fi
    expect "the motion recorder watches the Jarvis layer" ok ipc smoke orbMotionWatch vgs.jarvis
    jarvis_bubble_motion_pressure=()
    for ((jarvis_bubble_motion_n = 0; jarvis_bubble_motion_n < jarvis_bubble_motion_opens; jarvis_bubble_motion_n++)); do
      jarvis_bubble_motion_cycle
    done
    expect "the motion reading reads every open and close with glass $jarvis_bubble_motion_glass_value and the Gallery $jarvis_bubble_motion_idle" whole jarvis_bubble_motion_read "$jarvis_bubble_motion_glass_value" "gallery-$jarvis_bubble_motion_idle"
    jarvis_bubble_motion_limits "$jarvis_bubble_motion_glass_value" "gallery-$jarvis_bubble_motion_idle"
    if [[ $jarvis_bubble_motion_idle == shown ]]; then
      expect "the Gallery hides after the motion reading" ok ipc shell hide window vgs.gallery
      expect_poll "the Gallery unmaps after the motion reading" 0 window_count "VGS Components"
    fi
  done
done
expect "the motion recorder stops" ok ipc smoke orbMotionWatch ''
expect "control: an open whose first two frames drew rest 0 fails the first-frames check" late jarvis_bubble_motion_moved_control
cp -p -- "$jarvis_bubble_motion_config" "$home/.config/vgshell/shell.json.next"
mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json"
expect "the shell reloads its glass after the motion reading" ok ipc shell reloadConfig
expect_poll "the shell's Hyprland layer returns after the motion reading" "$jarvis_bubble_motion_layer_was" jarvis_bubble_motion_layer
# The leak check (VGS-2660): twelve opens and closes, every other one a
# call the console read never places, which must map no layer, must
# leave the compositor's vgs:layer count where it began and no Jarvis
# layer shown. A stand-in for the shell's hyprctl fails only the
# window-state read (Dispatch.js WINDOW_STATE_REQUEST, the batch of
# j/clients), which leaves the call unplaced; the row removes it after the
# cycles. Each cycle prints the shell's VmRSS, unjudged (the header says
# why).
jarvis_bubble_leak_cycles=12
# shellcheck disable=SC2016 # the stand-in's own arguments, expanded when it runs
printf '#!/usr/bin/env bash\n[[ $# == 2 && $1 == --batch && $2 == *j/clients* ]] && exit 1\nexec %q "$@"\n' "$hyprctl_bin" >"$shim/hyprctl.unplaced"
chmod 755 "$shim/hyprctl.unplaced"
expected_errors+=('jarvis: console-box=refused: windows=read-failed windows=failed status=1')
# The Jarvis layer: `presented`, `mapped` while shown and presenting
# nothing, `unmapped`, or `rows=N` for more than one shown.
jarvis_bubble_leak_state() {
  ipc smoke layerWindows vgs.jarvis | py_reply '
import json,sys
rows=[r for r in json.load(sys.stdin) if r["shown"] or r["visible"]]
print("unmapped" if not rows else "rows=%d"%len(rows) if len(rows)>1 else "presented" if rows[0]["presented"] else "mapped")'
}
# `clean` when the compositor maps BASE vgs:layer surfaces, else the
# difference.
jarvis_bubble_leak_layers() { # BASE
  local count
  count="$(layer_count vgs:layer)" || return 1
  [[ $count =~ ^[0-9]+$ ]] || { echo "count=$count"; return 0; }
  if ((count == $1)); then echo clean; else echo "layers=$((count - $1))"; fi
}
# One open and close, placed or unplaced; `wait` waits for the layer to
# unmap after the close, which the planted hold below never does. A
# placed call stays open past its talk key, so Close ends it. An unplaced
# call never opens capture, so releasing the key ends it as an empty call,
# and a Close sent while it ends is refused.
jarvis_bubble_leak_cycle() { # placed|unplaced wait|nowait
  if [[ $1 == placed ]]; then shim_hyprctl real; else shim_hyprctl unplaced; fi
  jarvis_key_talk_down
  if [[ $1 == placed ]]; then
    expect_poll "the leak check's placed call presents its overlay" presented jarvis_bubble_leak_state
    jarvis_key_talk_up
    expect "Close ends the leak check's call" ok ipc vgs.jarvis invoke close ''
  else
    expect_poll "the leak check's unplaced call fails its console read" \
      '"refused: windows=read-failed windows=failed status=1"' ipc smoke readInstance service vgs.jarvis consoleFailure
    expect "a call the console read never places maps no layer" unmapped jarvis_bubble_leak_state
    jarvis_key_talk_up
  fi
  expect_poll "the leak check's call ends" ended jarvis_key_state conversation
  shim_hyprctl real
  [[ $2 == nowait ]] || expect_poll "the leak check's layer unmaps after its close" hidden jarvis_bubble_motion_hidden
}
jarvis_bubble_leak_check() { # BASE
  expect_poll "opens and closes leave no extra layer surface" clean jarvis_bubble_leak_layers "$1"
  expect "opens and closes leave no Jarvis layer shown" hidden jarvis_bubble_motion_hidden
}
jarvis_bubble_leak_count() { # COUNT
  if [[ $1 =~ ^[0-9]+$ ]]; then echo ok; else echo "count=$1"; fi
}
jarvis_bubble_leak_control() { # BASE
  (failures=0 behaviour_failures=0
   jarvis_bubble_leak_check "$1" >"$sandbox/jarvis-bubble-leak-control.log" 2>&1
   echo "$failures")
}
jarvis_bubble_leak_base="$(layer_count vgs:layer)" || jarvis_bubble_leak_base=""
expect "the leak check reads its base layer count" ok jarvis_bubble_leak_count "$jarvis_bubble_leak_base"
for ((jarvis_bubble_leak_n = 1; jarvis_bubble_leak_n <= jarvis_bubble_leak_cycles; jarvis_bubble_leak_n++)); do
  if ((jarvis_bubble_leak_n % 2)); then jarvis_bubble_leak_cycle placed wait; else jarvis_bubble_leak_cycle unplaced wait; fi
  shell_memory_note
done
rm -f -- "${shim:?}/hyprctl.unplaced"
jarvis_bubble_leak_check "$jarvis_bubble_leak_base"
jarvis_bubble_begin
# One long request: the scripted brain states a step at once, a second step
# behind its gate and the answer behind the reply gate. Each line's playback
# ends at the played gate. The first step waits for the engine's progress
# threshold, so it polls past it; a step is spoken once, and the answer
# follows the lines.
said_from="$(jarvis_bubble_said count)"
touch "$jarvis_key_gates/long-request"
jarvis_bubble_think
expect_poll "past the threshold the long request speaks its stated step" step1 jarvis_bubble_said "$said_from"
jarvis_key_gate second-step
jarvis_key_gate played
expect_poll "a changed step is spoken once" step1,step2 jarvis_bubble_said "$said_from"
jarvis_key_gate reply
jarvis_key_gate played
expect_poll "the answer follows the progress lines with no line repeated" step1,step2,answer jarvis_bubble_said "$said_from"
rm -f -- "${jarvis_key_gates:?}/long-request"
jarvis_key_stop
jarvis_key_stop_assertion
jarvis_bubble_begin
jarvis_bubble_think
jarvis_bubble_old_caption
expect "the status still holds the ended conversation's caption" stale jarvis_bubble_caption
expect "a new conversation draws none of the last one's words" absent jarvis_bubble_words
jarvis_key_stop
jarvis_key_stop_assertion

jarvis_bubble_begin
jarvis_bubble_launcher="$(ipc smoke jarvisProcess | jarvis_launcher_pid)" || exit 1
jarvis_bubble_daemon="$(jarvis_descendants "$jarvis_bubble_launcher")" || exit 1
kill -KILL "$jarvis_bubble_daemon"
expect_poll "daemon death immediately removes its listening visual" 0 layer_count vgs:layer
expect "the service recovers through its existing allowance" ready jarvis_wait_ready 1
expect_poll "the recovered daemon has no capture demand" closed jarvis_key_state capture
jarvis_key_talk_up
jarvis_key_stop
jarvis_disable
jarvis_enable

jarvis_bubble_begin
jarvis_bubble_lua="$home/.config/hypr/hyprland.lua"
cp -- "$jarvis_bubble_lua" "$jarvis_bubble_snapshots/focus.next"
mv -T -- "$jarvis_bubble_snapshots/focus.next" "$jarvis_bubble_snapshots/focus"
jarvis_bubble_first="$(jarvis_bubble_monitor)" || return 1
[[ -n $jarvis_bubble_first ]] || { fail "the focus fixture has no focused monitor"; return 1; }
printf '%s\n' 'hl.config({ input = { follow_mouse = 0 }, cursor = { no_warps = true }, misc = { mouse_move_focuses_monitor = false } })' >>"$jarvis_bubble_lua"
expect "the nested configuration holds monitor focus" ok hypr reload config-only
expect "the nested compositor adds another focus target" ok create_output SMOKE-JARVIS
jarvis_bubble_focus_output=true
expect "the focus request for SMOKE-JARVIS is queued" ok probe dispatch "focusMonitor SMOKE-JARVIS"
expect_poll "Hyprland reports focus on SMOKE-JARVIS" SMOKE-JARVIS jarvis_bubble_monitor
expect_poll "the service observes the other focused output" '"SMOKE-JARVIS"' ipc smoke readInstance service vgs.jarvis focusedOutput
expect_poll "only SMOKE-JARVIS shows a bubble" focused jarvis_bubble_focused SMOKE-JARVIS
expect "the focus request for $jarvis_bubble_first is queued" ok probe dispatch "focusMonitor $jarvis_bubble_first"
expect_poll "Hyprland reports restored focus on $jarvis_bubble_first" "$jarvis_bubble_first" jarvis_bubble_monitor
expect_poll "the service observes restored monitor focus" "\"$jarvis_bubble_first\"" ipc smoke readInstance service vgs.jarvis focusedOutput
expect_poll "the restored focused output owns the visual" focused jarvis_bubble_focused "$jarvis_bubble_first"

# Give this fixture a real widget only on the first output. Core still
# owns its frame observation; neither Service nor Session is patched.
jarvis_key_talk_up
jarvis_key_stop
jarvis_key_stop_assertion
jarvis_disable
jarvis_bubble_select
jarvis_bubble_control one-output
jarvis_rescan
jarvis_enable
expect "the indicator fixture places the real Jarvis widget" ok ipc shell setPluginPlaced vgs.jarvis true
expect_poll "the focused host completes the widget frame before Hide" present jarvis_bubble_bar_frame present
expect "the placed widget's bar hides before the refusal check" ok ipc vgs.bar invoke hide ''
expect_poll "an unmapped bar withdraws the placed widget's observation" gone jarvis_key_state barIndicator
expect "the hidden bar retains the actual widget instance" '"vgs.jarvis"' ipc smoke readInstance "bar:$jarvis_bubble_first" vgs.jarvis moduleName
expect_poll "Hide explains why a built but unmapped widget is insufficient" blocked jarvis_bubble_hide_blocked
expect "Hide refuses a built but unmapped bar widget" 'refused: hide=indicator' ipc vgs.jarvis invoke hide ''
expect "the refusal keeps the shown choice" shown jarvis_key_state visibility
expect "the placed widget's bar reveals after the refusal check" ok ipc vgs.bar invoke reveal ''
expect_poll "the focused host completes the revealed widget frame" present jarvis_bubble_bar_frame present
jarvis_bubble_begin
expect_poll "the focused host completes the listening badge before Hide" listening jarvis_bubble_bar_frame listening
jarvis_bubble_before="$(jarvis_key_received count)"
jarvis_bubble_menu_choose "Hide Jarvis" || fail "the overlay Hide menu action is delivered"
expect_poll "the overlay Hide route stores the hidden choice" hidden jarvis_key_state visibility
expect "the overlay menu sends only the direct Hide intent" '["hide"]' jarvis_key_received "$jarvis_bubble_before"
expect_poll "hidden listening keeps the real focused badge" listening jarvis_bubble_bar_frame listening
expect_poll "Hide withdraws the orb observation" gone jarvis_key_state indicator
expect_poll "Hide leaves capture open behind that badge" open jarvis_key_state capture
expect_poll "hidden listening removes orb, words, controls and field" quiet jarvis_bubble_hidden quiet
jarvis_key_talk_up
jarvis_key_stop
jarvis_key_stop_assertion
expect "Stop keeps the hidden choice" hidden jarvis_key_state visibility

# Bootstrap with capture closed and an unmapped bar. Demand must draw the
# listening dot without a microphone, then the host's swap admits capture.
expect "the bar hides before hidden capture is requested" ok ipc vgs.bar invoke hide ''
expect_poll "the hidden bar withdraws its observation" gone jarvis_key_state barIndicator
jarvis_bubble_initial_opens="$(jarvis_key_effects capture-open)"
jarvis_key_talk_down
expect_poll "hidden demand selects the listening badge before capture" '"success"' ipc smoke readDescendant "bar:$jarvis_bubble_first" vgs.jarvis BarItem stateDot
expect "an unmapped badge opens no microphone" closed jarvis_key_state capture
expect "capture has not reached its scripted open port" "$jarvis_bubble_initial_opens" jarvis_key_effects capture-open
expect "the unmapped bar reveals without changing Jarvis's choice" ok ipc vgs.bar invoke reveal ''
expect_poll "the real focused listening frame reaches the service" listening jarvis_bubble_bar_frame listening
expect_poll "that frame admits hidden capture" open jarvis_key_state capture
expect "the admitted port observes the same generation's badge first" framed-before-open jarvis_bubble_hidden_opens

# Returning a badge cannot bypass an outstanding close acknowledgment.
jarvis_key_gate hold-close
jarvis_key_gate silent-capture
expect "removing the actual widget withdraws the hidden indicator" ok ipc shell setPluginPlaced vgs.jarvis false
expect_poll "widget removal starts resource retirement" closing jarvis_key_state capture
expect_poll "widget removal reaches Session as gone" gone jarvis_key_state barIndicator
jarvis_bubble_initial_opens="$(jarvis_key_effects capture-open)"
expect "the widget returns while the old resource is retiring" ok ipc shell setPluginPlaced vgs.jarvis true
expect_poll "the returned widget completes a listening frame" listening jarvis_bubble_bar_frame listening
expect "a returned frame cannot bypass close acknowledgment" closing jarvis_key_state capture
expect "a returned frame starts no replacement capture early" "$jarvis_bubble_initial_opens" jarvis_key_effects capture-open
jarvis_key_gate close
expect_poll "matching close acknowledgment permits replacement capture" open jarvis_key_state capture
expect "only one replacement reaches the capture port" "$((jarvis_bubble_initial_opens + 1))" jarvis_key_effects capture-open
rm -f -- "$jarvis_key_gates/hold-close"
jarvis_key_gate silent-capture
expect "the mapped bar hides during hidden capture" ok ipc vgs.bar invoke hide ''
jarvis_bubble_hidden_loss
expect "the bar reveals after hidden capture withdrawal" ok ipc vgs.bar invoke reveal ''
expect_poll "the revealed host presents the listening badge" listening jarvis_bubble_bar_frame listening
expect_poll "the revealed badge permits capture again" open jarvis_key_state capture

jarvis_key_gate silent-capture
expect "focus leaves the only presented Jarvis widget" ok probe dispatch "focusMonitor SMOKE-JARVIS"
expect_poll "Service observes focus on the widgetless output" '"SMOKE-JARVIS"' ipc smoke readInstance service vgs.jarvis focusedOutput
expect_poll "the original output still presents the actual listening badge" other-output jarvis_bubble_bar_frame other-output
jarvis_bubble_hidden_loss
expect "focus returns to the presented badge" ok probe dispatch "focusMonitor $jarvis_bubble_first"
expect_poll "the focused badge permits capture after output mismatch" open jarvis_key_state capture
jarvis_key_gate silent-capture
expect "removing the widget again leaves Show as a recovery route" ok ipc shell setPluginPlaced vgs.jarvis false
jarvis_bubble_hidden_loss
expect "Show needs no bar widget" ok ipc vgs.jarvis invoke show ''
expect_poll "Show restores the orb's own host presentation" presented jarvis_bubble_state
expect_poll "Show restores orb capture admission without a widget" open jarvis_key_state capture
expect "Show keeps the independent voice mute" on jarvis_key_state voiceMute
jarvis_key_talk_up
jarvis_key_stop
jarvis_key_stop_assertion

# The retained required content uses the same approval/frame and menu
# routes, but never substitutes for the hidden capture indicator.
expect "the widget returns for another explicit Hide" ok ipc shell setPluginPlaced vgs.jarvis true
expect_poll "the idle widget has a presented frame" present jarvis_bubble_bar_frame present
jarvis_bubble_menu_choose "Hide Jarvis" || fail "the second overlay Hide reaches its owner"
jarvis_bubble_approval action
expect_poll "the hidden held request receives its real frame acknowledgment" drawn jarvis_bubble_acknowledged
expect_poll "the hidden held request keeps only required content" required jarvis_bubble_hidden required
expect "the hidden hold retains its typed call and ordered answer buttons" 1 jarvis_bubble_request
jarvis_bubble_before="$(jarvis_key_effects approval-ended)"
jarvis_bubble_accept Cancel approval-ended "$((jarvis_bubble_before + 1))"
expect_poll "answering the hidden hold removes its required content" quiet jarvis_bubble_hidden quiet
expect "answering the hidden hold never shows the orb" hidden jarvis_key_state visibility
jarvis_key_stop
jarvis_key_stop_assertion
jarvis_bubble_begin
jarvis_bubble_before="$(jarvis_key_effects playback-start)"
jarvis_bubble_think caption
expect_poll "hidden Jarvis still reaches reply playback" speaking jarvis_key_state phase
expect_poll "the hidden reply reaches the scripted playback port" "$((jarvis_bubble_before + 1))" jarvis_key_effects playback-start
expect "hidden speaking keeps independent voice mute" on jarvis_key_state voiceMute
expect_poll "an assistant caption and playback draw no hidden words or orb" quiet jarvis_bubble_hidden quiet
jarvis_key_stop
jarvis_key_stop_assertion
jarvis_bubble_begin
jarvis_key_gate device-lost
expect_poll "hidden device loss shows the fault" error jarvis_key_state fault
# The reply card under the J shows the fault first, and the overlay's
# hidden-orb fault line steps aside until the card's hold ends (VGS-2339).
expect_poll "the reply card holds the hidden fault, so the overlay stays quiet" quiet jarvis_bubble_hidden quiet
expect_poll "the hidden fault keeps its required text and field once the card hides" required jarvis_bubble_hidden required
jarvis_bubble_before="$(jarvis_key_received count)"
jarvis_bubble_menu_choose "Show Jarvis" DisplayedText role body || fail "the hidden fault's menu Show is delivered"
expect_poll "Show from the required fault restores the orb choice" shown jarvis_key_state visibility
expect "the hidden fault menu sends only the direct Show intent" '["show"]' jarvis_key_received "$jarvis_bubble_before"
expect_poll "Show restores the fault's orb" error jarvis_bubble_look
jarvis_bubble_more_choose "Close Jarvis" || fail "Close from More's menu is not delivered"
expect_poll "Close dismisses the recovered visible fault" none jarvis_key_state fault
jarvis_key_gate device-back
jarvis_key_talk_up
rm -f -- "$jarvis_key_gates/device-gone" "$jarvis_key_gates/device-back"
expect "every hidden capture opened behind its own listening frame" framed-before-open jarvis_bubble_hidden_opens
jarvis_disable
jarvis_bubble_select
jarvis_rescan
jarvis_enable
expect "the visible-orb controls start without a bar widget" ok ipc shell setPluginPlaced vgs.jarvis false
expect "the hidden scenario leaves the persisted choice shown" shown jarvis_key_state visibility
expect "the nested compositor removes the focus target" ok hypr output remove SMOKE-JARVIS
jarvis_bubble_focus_output=false
cp -- "$jarvis_bubble_snapshots/focus" "$jarvis_bubble_lua"
expect "the nested pointer configuration is restored" ok hypr reload config-only
jarvis_key_talk_up
jarvis_key_stop

jarvis_bubble_begin
expect "losing the mapped host hides the indicator" ok ipc smoke withdrawPresentedLayer vgs.jarvis visible
jarvis_bubble_no_capture
jarvis_key_talk_up
jarvis_key_stop
jarvis_disable
expect_poll "disable destroys the bubble registration" '[]' ipc smoke layerWindows vgs.jarvis
jarvis_enable
jarvis_bubble_begin
expect "a screen loss reaches the content binding" ok ipc smoke withdrawPresentedLayer vgs.jarvis screen
jarvis_bubble_no_capture
expect_poll "no screen maps no bubble surface" 0 layer_count vgs:layer
jarvis_key_talk_up
jarvis_key_stop
jarvis_disable

# Retain the actual host and key. Ignore only mapping/presentation in a
# disposable plugin copy; the same lost-host assertion must turn red. The
# words controls keep the caption on the wire and break one bubble rule each.
# Row.layoutDirection reverses rendered positions (Qt Quick Row reference).
# The position reader must reject that reversal, regardless of button copy.
for jarvis_bubble_mutant in geometry console console-drag focus words role lines head generation look idle-stop approval-key approval-button approval-cancel approval-shown approval-caption approval-kind approval-path approval-role approval-order; do
  jarvis_bubble_select
  case "$jarvis_bubble_mutant" in
    approval-kind|approval-path)
      jarvis_bubble_scenario "$jarvis_bubble_mutant"
      ;;
    *) jarvis_bubble_control "$jarvis_bubble_mutant" ;;
  esac
  jarvis_rescan
  jarvis_enable
  case "$jarvis_bubble_mutant" in
    console)
      jarvis_bubble_console_hold
      geometry expect_poll "control: today's bottom placement fails the same console reader" overlap jarvis_bubble_console
      jarvis_bubble_console_close
      jarvis_disable
      continue ;;
    console-drag)
      jarvis_bubble_console_hold
      geometry expect_poll "control: the held request over the console leaves its field clear" clear jarvis_bubble_console
      geometry expect_poll "control: the console first lifts the card" lifted jarvis_bubble_card_gap
      jarvis_bubble_failures="$(
        failures=0 behaviour_failures=0
        jarvis_bubble_move_clear >"$sandbox/$jarvis_bubble_mutant.log"
        echo "$failures"
      )"
      expect "control: ignoring the floating drag fails the same return check" 1 printf '%s\n' "$jarvis_bubble_failures"
      geometry expect "control: the card stays lifted after the missed drag" lifted jarvis_bubble_card_gap
      jarvis_bubble_console_unmap
      jarvis_key_stop
      jarvis_key_stop_assertion
      jarvis_disable
      continue ;;
    approval-*)
      jarvis_bubble_approval action
      case "$jarvis_bubble_mutant" in
        approval-caption|approval-kind|approval-path|approval-role|approval-order)
          expect_poll "control: the held request frame is acknowledged" drawn jarvis_bubble_acknowledged
          # Words draw only under voice mute, so the caption control needs it.
          [[ $jarvis_bubble_mutant != approval-caption ]] ||
            expect "control: voice mute is on while the request is held" on jarvis_key_state voiceMute
          jarvis_bubble_failures="$(
            failures=0 behaviour_failures=0
            expect "the drawn hold binds its typed call and ordered button roles without a duplicate caption" 1 jarvis_bubble_request >"$sandbox/$jarvis_bubble_mutant.log"
            echo "$failures"
          )"
          expect "control: $jarvis_bubble_mutant fails the same held contract" 1 printf '%s\n' "$jarvis_bubble_failures" ;;
        approval-shown)
          jarvis_bubble_failures="$(
            failures=0 behaviour_failures=0
            expect_poll "the held request receives a drawn-frame acknowledgment" drawn jarvis_bubble_acknowledged >"$sandbox/$jarvis_bubble_mutant.log"
            echo "$failures"
          )"
          expect "control: a dropped acknowledgment fails the same presented-frame assertion" 1 printf '%s\n' "$jarvis_bubble_failures" ;;
        *)
          expect_poll "control: the retained frame acknowledgment reaches Session" drawn jarvis_bubble_acknowledged
          jarvis_bubble_before="$(jarvis_key_effects tool-start)"
          jarvis_bubble_answer=Delete
          jarvis_bubble_effect=tool-start
          [[ $jarvis_bubble_mutant != approval-key ]] || jarvis_bubble_answer=key
          if [[ $jarvis_bubble_mutant == approval-cancel ]]; then
            jarvis_bubble_answer=Cancel
            jarvis_bubble_effect=approval-ended
            jarvis_bubble_before="$(jarvis_key_effects "$jarvis_bubble_effect")"
          fi
          jarvis_bubble_failures="$(
            failures=0 behaviour_failures=0
            jarvis_bubble_accept "$jarvis_bubble_answer" "$jarvis_bubble_effect" "$((jarvis_bubble_before + 1))" >"$sandbox/$jarvis_bubble_mutant.log"
            echo "$failures"
          )"
          expect "control: dropping the confirmation path fails the same approval assertion" 2 printf '%s\n' "$jarvis_bubble_failures" ;;
      esac
      jarvis_key_stop
      jarvis_disable
      continue ;;
  esac
  jarvis_bubble_begin
  case "$jarvis_bubble_mutant" in
    geometry)
      expect "control: a wrong bottom margin fails the same geometry reader" wrong-geometry jarvis_bubble_geometry
      jarvis_key_talk_up ;;
    focus)
      expect "control: add another output without changing focus" ok create_output SMOKE-JARVIS
      jarvis_bubble_focus_output=true
      expect_poll "control: ignoring focus fails the same output reader" wrong-output jarvis_bubble_focused "$jarvis_bubble_first"
      expect "control: remove the second output" ok hypr output remove SMOKE-JARVIS
      jarvis_bubble_focus_output=false
      jarvis_key_talk_up ;;
    words)
      jarvis_bubble_think caption
      expect "control: dropping the consumer fails the same words reader" absent jarvis_bubble_words ;;
    role)
      jarvis_bubble_think caption
      # The card holds a new shape the look's `lines.settle` before the
      # words reach Words, so the user's caption lands on drawn words, as
      # it does in the reading above.
      expect_poll "control: the reply draws Jarvis's words before the user's caption" latest-lines jarvis_bubble_words
      jarvis_bubble_user_caption
      jarvis_bubble_failures="$(
        failures=0 behaviour_failures=0
        jarvis_bubble_user_cleared >"$sandbox/$jarvis_bubble_mutant.log"
        echo "$failures"
      )"
      expect "control: dropping the role check fails the same words assertion" 1 printf '%s\n' "$jarvis_bubble_failures" ;;
    idle-stop)
      read -r x y < <(jarvis_bubble_orb_centre)
      hover "$x" "$y" || fail "the pointer reaches the listening orb in the always-Stop control"
      expect_poll "control: always showing Stop exposes the square while listening" 1 jarvis_bubble_buttons "Stop Jarvis"
      jarvis_key_talk_up ;;
    look)
      jarvis_bubble_failures="$(
        failures=0 behaviour_failures=0
        jarvis_bubble_look_drawn listening >"$sandbox/$jarvis_bubble_mutant.log"
        echo "$failures"
      )"
      expect "control: a look bound to another state fails the same look reader" 1 printf '%s\n' "$jarvis_bubble_failures"
      jarvis_key_talk_up ;;
    lines)
      jarvis_bubble_think caption
      expect_poll "control: a fourth line fails the same words reader" unbounded jarvis_bubble_words ;;
    head)
      jarvis_bubble_think caption
      expect_poll "control: the newest line on top fails the same words reader" wrong-order jarvis_bubble_words ;;
    generation)
      jarvis_bubble_think caption
      jarvis_bubble_earlier="$(ipc smoke statusValues vgs.jarvis | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["transcript"]))')"
      jarvis_key_stop
      jarvis_key_stop_assertion
      jarvis_bubble_begin
      jarvis_bubble_think
      jarvis_bubble_old_caption
      expect_poll "control: ignoring the conversation fails the same words reader" latest-lines jarvis_bubble_words ;;
  esac
  jarvis_key_stop
  jarvis_disable
done
# Restore the independent bindings in one disposable source copy. Clearing
# its hold must make the shell log check fail. Only that copy's source URI
# is excused after the control; the normal bubble remains subject to the row.
check_unexpected_log "the bubble before the binding control" "$instance_log"
jarvis_bubble_select
jarvis_bubble_control approval-bindings
jarvis_rescan
jarvis_enable
jarvis_bubble_approval action
expect_poll "control: the two-binding request is drawn" drawn jarvis_bubble_acknowledged
jarvis_key_stop
expect_poll "control: clearing the two-binding hold ends approval" none jarvis_key_state approval
unexpected_log_errors "$instance_log" >"$sandbox/jarvis-bubble-bindings-errors.log"
jarvis_bubble_warning_pattern() { # LOG
  python3 - "$1" <<'PY'
import re,sys
try:
    rows=open(sys.argv[1]).read().splitlines()
except OSError:
    print("unreadable"); sys.exit()
if not rows:
    print("missing"); sys.exit()
uris=[]
for row in rows:
    match=re.search(r' WARN scene: (file://[^ ]+/OverlayCard\.qml)\[[0-9]+:[0-9]+\]:',row)
    if not match:
        print("unexpected"); sys.exit()
    uris.append(match[1])
if len(set(uris))!=1:
    print("ambiguous"); sys.exit()
print(re.escape(uris[0])+r'\[[0-9]+:[0-9]+\]:')
PY
}
jarvis_bubble_control_pattern="$(jarvis_bubble_warning_pattern "$sandbox/jarvis-bubble-bindings-errors.log")"
if [[ $jarvis_bubble_control_pattern == file://* ]]; then
cp -- "$sandbox/jarvis-bubble-bindings-errors.log" "$sandbox/jarvis-bubble-unexpected.log"
printf '%s\n' ' WARN quickshell.hyprland.ipc: Got removal for monitor "SMOKE-VOICE" which was not previously tracked.' >>"$sandbox/jarvis-bubble-unexpected.log"
expect "control: an unrelated warning answers a state without raising" unexpected jarvis_bubble_warning_pattern "$sandbox/jarvis-bubble-unexpected.log"
# This reader consumes check_unexpected_log's failure block. Other
# other failures do not change whether it holds this copy's warning.
jarvis_bubble_binding_failure() { # DIAGNOSTICS_LOG WARNING_PATTERN
  python3 - "$1" "$2" <<'PYREAD'
from pathlib import Path
import re,sys
warning=re.compile(r" WARN scene: " + sys.argv[2])
failed=False
for line in Path(sys.argv[1]).read_text().splitlines():
    if line.startswith("  FAIL  "): failed=True
    elif line.startswith(("  ok    ","  SKIP  ")): failed=False
    if failed and warning.search(line):
        print("rejected")
        break
else:
    print("missing")
PYREAD
}
jarvis_bubble_binding_dir="$(mktemp -d "$sandbox/jarvis-bubble-bindings.XXXXXX")"
(
  failures=0 behaviour_failures=0
  sandbox="$jarvis_bubble_binding_dir"
  check_unexpected_log "shell log" "$instance_log"
) >"$jarvis_bubble_binding_dir/diagnostics.log"
expect "control: the two-binding warning is among the diagnostics failures" rejected jarvis_bubble_binding_failure "$jarvis_bubble_binding_dir/diagnostics.log" "$jarvis_bubble_control_pattern"
# Remove only the injected warning from the real log check output. The
# same assertion must then fail.
python3 - "$jarvis_bubble_binding_dir/diagnostics.log" "$jarvis_bubble_binding_dir/no-binding.log" "$jarvis_bubble_control_pattern" <<'PYFILTER'
from pathlib import Path
import re,sys
source,target=map(Path,sys.argv[1:3])
warning=re.compile(r" WARN scene: " + sys.argv[3])
rows=source.read_text().splitlines(keepends=True)
kept=[row for row in rows if not warning.search(row)]
assert len(kept)<len(rows)
target.write_text("".join(kept))
PYFILTER
jarvis_bubble_binding_control="$(
  failures=0 behaviour_failures=0
  expect "the injected binding warning is rejected" rejected jarvis_bubble_binding_failure "$jarvis_bubble_binding_dir/no-binding.log" "$jarvis_bubble_control_pattern" >"$jarvis_bubble_binding_dir/missing-warning.log"
  echo "$failures"
)"
expect "control: unrelated failures cannot stand in for the binding warning" 1 printf '%s\n' "$jarvis_bubble_binding_control"
expected_errors+=("$jarvis_bubble_control_pattern")
else
  fail "the binding control warning pattern is $jarvis_bubble_control_pattern"
fi
jarvis_disable
jarvis_bubble_select
jarvis_bubble_control lost-host
jarvis_rescan
jarvis_enable
jarvis_bubble_begin
expect "control: the same host disappears after acquisition" ok ipc smoke withdrawPresentedLayer vgs.jarvis visible
expect "control: ignoring presentation fails lost-host capture teardown" 2 jarvis_bubble_loss_control
jarvis_key_talk_up
jarvis_key_stop
jarvis_disable
# The leak check's control: a disposable copy whose overlay, once it has
# moved, keeps its layer after the call ends. The same check must turn
# red on both its readings.
jarvis_bubble_select
jarvis_bubble_control held-layer
jarvis_rescan
jarvis_enable
jarvis_bubble_leak_base="$(layer_count vgs:layer)" || jarvis_bubble_leak_base=""
jarvis_bubble_leak_cycle placed nowait
expect "control: a planted hold fails both leak readings" 2 jarvis_bubble_leak_control "$jarvis_bubble_leak_base"
jarvis_key_talk_up
jarvis_disable
rm -f -- "${home:?}/.local/state/vgshell/jarvis/voice-mute.json"
rm -f -- "${home:?}/.local/state/vgshell/jarvis/hidden.json"
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
jarvis_key_gates="$jarvis_bubble_parent_gates"
jarvis_key_intents="$jarvis_bubble_parent_intents"
start_shell "$jarvis_fixture_parent_tree" "$smoke_log_dir/jarvis-bubble-parent.log" bar PATH="$jarvis_fixture_parent_shim:$shim:$shell_host_path"
jarvis_enable
jarvis_key_hold true
jarvis_bubble_close_client
jarvis_bubble_restore_probe
