# The windows at a screen edge (shell/Hosts/EdgeHost.qml), drawn by the
# fixture service through `shell.layers.showEdge` and read back from the
# compositor's layer list, the fixture and an observer the probe loads. The
# strip a hidden window leaves draws one frame when it maps at scale 1, and
# none at each display scale while the shell is still; an animation that
# starts elsewhere in the shell is not read here and draws one
# (EdgeHost.qml). Its two logical pixels catch the pointer at each edge and
# scale, over an application window, and the pixel beside them does not. A
# pointer that rests on the strip brings the window out and passes to it.
# The layers fixture's content stands clear of a shown window at each edge,
# once, and comes back when the window goes in or is released. A reserving
# window at each edge moves the passive surface itself. The bar keeps its
# place and width when it comes back beside the window. A fullscreen window leaves nothing
# mapped until it ends or closes, a maximized one does not. A monitor added
# or removed gains or loses its window. Both windows stay mapped, undrawn,
# while the bar's calendar holds the keyboard grab, so the calendar's keys
# stay in it. State polls run every 200 ms and an idle window lasts 5 s, or
# 2 s at each further scale; frame counts are judged, never a time.
# loads: shell/Hosts/EdgeHost.qml shell/Hosts/LayerHost.qml -- a startup file the row observes
set -euo pipefail
edge_dir="$home/.config/vgshell/plugins/acme.edge"
mkdir -p "$edge_dir"
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.edge/." "$edge_dir/"
mkdir -p "$home/.config/vgshell/plugins/acme.layers"
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.layers/." "$home/.config/vgshell/plugins/acme.layers/"
edged() { ipc acme.edge invoke "$1" "${2:-}"; }
at_edge() { ipc smoke readInstance service acme.edge atEdge; }
# The strip on the first screen, and the frames its window has swapped since
# it last mapped. EdgeHost holds the strip as a child of the content's
# window, whose content item stands while that window is unmapped. Quickshell
# 0.3.1 makes a new window on every show (WlrLayershell::deleteOnInvisible),
# so an observer that found the strip before it maps counts from its first
# frame.
strip_observer="$sandbox/EdgeStripObserver.qml"
cat >"$strip_observer" <<'QML'
import QtQuick

QtObject {
    id: observer
    required property var reader
    property QtObject strip: null
    readonly property var window: strip === null ? null : strip.contentItem.Window.window
    property int frames: 0
    readonly property string reading: strip === null ? "absent" : window === null ? "unmapped" : String(frames)
    onWindowChanged: frames = 0
    readonly property Connections swaps: Connections {
        target: observer.window
        function onFrameSwapped() { observer.frames += 1; }
    }

    function watch(id) {
        const content = reader.layerContents(id)[0];
        screenName = content === undefined || content.screen === null ? "" : content.screen.name;
        strip = content === undefined ? null
            : Array.from(content.parent.data).find(child => child.objectName === "strip") || null;
    }
    property string screenName: ""
    // The box a passive layer's content takes in its window.
    property Item layer: null
    readonly property string layerBox: layer === null ? "absent" : [layer.x, layer.y, layer.width, layer.height].join(" ")
    function watchLayer(id) { layer = reader.layerContents(id)[0] || null; }
    // The control: one frame asked for on the watched strip.
    function draw(unused) { if (window !== null) window.update(); }
}
QML
edge_registrations() { ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["layers"]))'; }
strip_frames() { ipc smoke popupRead edge-strip reading | py_reply 'import json,sys; print(json.load(sys.stdin))'; }
strip_drawn() { local n; n="$(strip_frames)" || return 1; if [[ $n =~ ^[1-9][0-9]*$ ]]; then echo drawn; else echo "$n"; fi; }
# strip_idle SECONDS: the frames the strip draws in a window of SECONDS,
# with the world's CPU pressure over it left in strip_pressure.
strip_idle() {
  local before after cpu start
  cpu="$(cpu_some_us)" start="$(now_ms)"
  before="$(strip_frames)" && sleep "$1" && after="$(strip_frames)" || return 1
  [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]] || { echo "before=$before after=$after"; return 0; }
  printf '  edge-strip-idle secs=%s before=%s after=%s cpu_some_pct=%s\n' "$1" "$before" "$after" \
    "$(cpu_some_pct "$cpu" "$(cpu_some_us)" $(($(now_ms) - start)))" >&2
  echo $((after - before))
}
# edge_box EDGE DEPTH [TOP]: `ok` when the one edge window the compositor lists is
# DEPTH deep and 400 long, touches EDGE of the area the bar leaves, and is
# centred on it within the pixel an odd remainder leaves; else the windows.
edge_box() {
  layers_of vgs:edge | py_reply '
import json, sys
boxes = json.load(sys.stdin)
edge, depth, w, h, top = sys.argv[1], *map(int, sys.argv[2:])
if len(boxes) != 1: print(json.dumps(boxes)); sys.exit()
x, y, bw, bh = boxes[0]
flat = edge in ("bottom", "top")
size = (bw, bh) == ((400, depth) if flat else (depth, 400))
touch = {"bottom": y + bh == h, "top": y == top, "left": x == 0, "right": x + bw == w}[edge]
off = 2 * x + bw - w if flat else 2 * y + bh - (h + top)
print("ok" if size and touch and abs(off) <= 1 else json.dumps(boxes))' "$1" "$2" "$mon_w" "$mon_h" "${3:-$bar_reserved}"
}
# edge_points EDGE: `in X Y` for each of the strip two pixels, then `out X Y`
# for the pixel beside them. The virtual pointer sends a position as a share
# of the layout (pointer_dispatch), and the compositor multiplies it back:
# a pixel that comes back below itself would land on its neighbour, so it
# is named `inexact` and not pressed into use.
edge_points() {
  python3 -c '
import sys
edge, w, h, top = sys.argv[1], *map(int, sys.argv[2:])
flat = edge in ("bottom", "top")
start, step, extent = {"bottom": (h - 1, -1, h), "top": (top, 1, h), "left": (0, 1, w), "right": (w - 1, -1, w)}[edge]
middle = w // 2 if flat else (h + top) // 2
for index in range(3):
    at = start + step * index
    kind = "out" if index == 2 else "in"
    if at / extent * extent < at: kind = "inexact"
    print(kind, *((middle, at) if flat else (at, middle)))' "$1" "$mon_w" "$mon_h" "$bar_reserved"
}
park() { hover "$((mon_w / 2))" "$((mon_h / 2))"; }

rescan "rescan after adding the edge fixture answers ok"
expect_poll "the edge fixture is discovered" True plugin_known acme.edge
expect "enabling the edge fixture is allowed" ok ipc shell setPluginEnabled acme.edge true
expect_poll "the edge fixture's service is built" True record_exists acme.edge
if ! open_other "$sandbox/toplevel-edge.log"; then fail "the client below the edge windows maps"; exit 1; fi
expect "no edge window exists before a registration" 0 layer_count vgs:edge
expect "no registration is recorded before the fixture draws" '[]' edge_registrations
expect "the fixture registers its content" ok edged draw
expect "content that is neither shown nor leaves a strip maps no window" 0 layer_count vgs:edge
expect "the strip observer loads" ok ipc smoke popupLoad edge-strip "$strip_observer" service acme.edge '{"reader":"@reader"}'
expect "the observer finds the strip before it maps" ok ipc smoke popupCallWith edge-strip watch acme.edge
expect "the unmapped strip has no window" unmapped strip_frames
expect "the content received its screen" "\"$(first_name)\"" ipc smoke popupRead edge-strip screenName

edge_output="$(first_name)"
edge_base="$(base_mode_scale "$edge_output")"
for edge_scale in 1 1.25 1.5 2; do
  hold_mode "the monitor takes scale $edge_scale for the edge windows" "$edge_output" 1920x1080 "$edge_scale"
  # hold_mode has failed the row; a reading here would name another scale.
  if [[ $(mode_scale_of "$edge_output") != "1920x1080 scale=$edge_scale" ]]; then
    printf '  edge-strip scale=%s status=not-measured\n' "$edge_scale"
    continue
  fi
  geometry read_bar_settled "the bar has settled at scale $edge_scale"
  if [[ $edge_scale == 1 ]]; then
    expect "the fixture shows its window" ok edged shown 1
    geometry expect_poll "the shown window stands at the bottom edge" ok edge_box bottom 60
    expect "the fixture hides its window" ok edged shown 0
    expect_poll "the hidden window is unmapped" 0 layer_count vgs:edge
  fi
  park || fail "parking the pointer at scale $edge_scale failed"
  for edge in bottom left right top; do
    expect "the strip goes before the $edge edge at scale $edge_scale" ok edged strip 0
    expect_poll "no strip is mapped before the $edge edge at scale $edge_scale" 0 layer_count vgs:edge
    expect "the fixture takes the $edge edge at scale $edge_scale" ok edged edge "$edge"
    expect "the strip stands at the $edge edge at scale $edge_scale" ok edged strip 1
    geometry expect_poll "the $edge strip is 2 logical pixels at scale $edge_scale" ok edge_box "$edge" 2
    expect_poll "the $edge strip draws its first frame at scale $edge_scale" drawn strip_drawn
    if [[ $edge == bottom ]]; then
      if [[ $edge_scale == 1 ]]; then
        expect "the idle strip draws no frame in 5 s" 0 strip_idle 5
        expect "the strip has drawn one frame since it mapped" 1 strip_frames
        expect "control: the observer asks the strip for a frame" ok ipc smoke popupCallWith edge-strip draw once
        expect_poll "control: the counter reads that frame" 2 strip_frames
      else
        # The compositor names a fractional scale after the surface maps, so
        # the map itself may take more than one frame here.
        sleep 1
        expect "the idle strip draws no frame in 2 s at scale $edge_scale" 0 strip_idle 2
      fi
    fi
    edge_mapped="$(strip_frames)"
    mapfile -t edge_list < <(edge_points "$edge")
    expect "the $edge strip has three points to read at scale $edge_scale" 3 echo "${#edge_list[@]}"
    for edge_point in "${edge_list[@]}"; do
      read -r edge_kind edge_x edge_y <<<"$edge_point"
      if [[ $edge_kind == inexact ]]; then
        printf '  edge-strip scale=%s edge=%s point=%s,%s status=not-measured cause=pointer-share-inexact\n' "$edge_scale" "$edge" "$edge_x" "$edge_y"
        continue
      fi
      if [[ $edge_kind == in ]]; then
        park || fail "parking the pointer failed"
        expect_poll "the pointer starts off the $edge strip at scale $edge_scale" 0 at_edge
      fi
      hover "$edge_x" "$edge_y" || fail "moving the pointer to $edge_x,$edge_y failed"
      if [[ $edge_kind == in ]]; then
        expect_poll "the $edge strip catches the pointer at $edge_x,$edge_y at scale $edge_scale" 1 at_edge
      else
        expect_poll "the pixel beside the $edge strip, $edge_x,$edge_y, drops the pointer at scale $edge_scale" 0 at_edge
      fi
    done
    printf '  edge-strip scale=%s edge=%s box=%s frames_mapped=%s frames_after_pointer=%s\n' "$edge_scale" "$edge" "$(layers_of vgs:edge)" "$edge_mapped" "$(strip_frames)"
  done
  expect "the strip goes before the next scale" ok edged strip 0
  expect_poll "no strip is mapped before the next scale" 0 layer_count vgs:edge
  release_mode "the monitor returns to its mode after scale $edge_scale" "$edge_output" "${edge_base% scale=*}" "${edge_base##*scale=}"
done
geometry read_bar_settled "the bar has settled at the monitor's own mode"


# A resting pointer brings the window out, passes to it as the strip goes, and
# takes it back in by leaving. One box in the list proves the strip is gone.
client_focused='["smoke.other", "Other window"]'
expect "the client below has the keyboard" "$client_focused" active_window
expect "the fixture follows the pointer" ok edged follow 1
for edge in bottom left right top; do
  expect "the fixture takes the $edge edge for the pointer" ok edged edge "$edge"
  expect "the strip stands at the $edge edge for the pointer" ok edged strip 1
  geometry expect_poll "the $edge strip stands before the pointer comes" ok edge_box "$edge" 2
  read -r _ edge_x edge_y < <(edge_points "$edge")
  hover "$edge_x" "$edge_y" || fail "moving the pointer onto the $edge strip failed"
  geometry expect_poll "the $edge window comes out alone under the pointer" ok edge_box "$edge" 60
  sleep 1
  geometry expect "the $edge window stays out under a resting pointer" ok edge_box "$edge" 60
  expect "the content still reads the pointer at the $edge edge" 1 at_edge
  expect "the $edge window leaves the keyboard on the client" "$client_focused" active_window
  park || fail "moving the pointer off the $edge window failed"
  geometry expect_poll "the $edge window goes in once the pointer leaves" ok edge_box "$edge" 2
  expect "the content reads no pointer after the $edge edge" 0 at_edge
  expect "the strip goes after the $edge edge" ok edged strip 0
  expect_poll "no $edge strip is mapped" 0 layer_count vgs:edge
done
expect "the fixture stops following the pointer" ok edged follow 0

# The passive layers keep clear, once.
layer_box() { ipc smoke popupRead edge-strip layerBox | py_reply 'import json,sys; print(json.load(sys.stdin))'; }
reserved_edges() { hypr -j monitors | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["reserved"])'; }
edge_level() { hypr -j layers | py_reply 'import json,sys; print(sorted({k for m in json.load(sys.stdin).values() for k, v in m["levels"].items() for l in v if l["namespace"] == "vgs:edge" and l["pid"] != -1}))'; }
expect "enabling the layers fixture beside the edge is allowed" ok ipc shell setPluginEnabled acme.layers true
expect_poll "the layers fixture's service is built beside the edge" True record_exists acme.layers
expect "the layers fixture draws beside the edge" ok layered draw
free_h=$((mon_h - bar_reserved))
expect_poll "the passive layer maps beside the edge" "[[0, $bar_reserved, $mon_w, $free_h]]" layers_of vgs:layer
expect "the observer finds the passive layer" ok ipc smoke popupCallWith edge-strip watchLayer acme.layers
expect "the passive layer fills its surface with no edge window" "0 0 $mon_w $free_h" layer_box
for clearance in "bottom 0 0 $mon_w $((free_h - 60))" "left 60 0 $((mon_w - 60)) $free_h" "right 0 0 $((mon_w - 60)) $free_h" "top 0 60 $mon_w $((free_h - 60))"; do
  read -r edge want <<<"$clearance"
  expect "the fixture takes the $edge edge for the clearance" ok edged edge "$edge"
  expect "the $edge window comes out for the clearance" ok edged shown 1
  geometry expect_poll "the $edge window is out for the clearance" ok edge_box "$edge" 60
  expect "the $edge window stands above the applications and below the overlay" "['2']" edge_level
  expect "the passive layer keeps clear of the $edge window" "$want" layer_box
  expect "the passive surface keeps its box beside the $edge window" "[[0, $bar_reserved, $mon_w, $free_h]]" layers_of vgs:layer
  expect "the $edge window goes in after the clearance" ok edged shown 0
  expect "the passive layer comes back from the $edge edge" "0 0 $mon_w $free_h" layer_box
  expect_poll "no $edge window is mapped after the clearance" 0 layer_count vgs:edge
done
expect "the bottom window comes out before its release" ok edged edge bottom
expect "the window is shown before its release" ok edged shown 1
expect "the passive layer keeps clear before the release" "0 0 $mon_w $((free_h - 60))" layer_box
expect "the fixture releases its window while it is out" ok edged undraw
expect "the passive layer comes back from a released window" "0 0 $mon_w $free_h" layer_box
expect_poll "the released window is gone" 0 layer_count vgs:edge
expect "the fixture registers its content again" ok edged draw
expect "the fixture hides the new window" ok edged shown 0

# Reserved space moves the passive surface itself, so the content adds no
# clearance of its own. The bar takes its place first even when it comes
# back after the window mapped (HyprlandLayer's vgs:bar-order rule).
expect "the fixture reserves its space" ok edged reserve 1
bar_box="$(layers_of vgs:bar)"
for clearance in "bottom 0 0 0 60" "left 60 0 0 0" "right 0 0 60 0" "top 0 60 0 0"; do
  read -r edge left top right bottom <<<"$clearance"
  width=$((mon_w - left - right))
  height=$((free_h - top - bottom))
  expect "the fixture reserves at the $edge edge" ok edged edge "$edge"
  expect "the reserving $edge window comes out" ok edged shown 1
  geometry expect_poll "the $edge window stands beside the bar" ok edge_box "$edge" 60
  expect_poll "the $edge window reserves its depth" "[$left, $((bar_reserved + top)), $right, $bottom]" reserved_edges
  expect_poll "the passive surface clears the $edge window" "[[$left, $((bar_reserved + top)), $width, $height]]" layers_of vgs:layer
  expect_poll "the passive content fills that surface" "0 0 $width $height" layer_box
  expect "the bar hides beside the $edge window" ok ipc vgs.bar invoke hide ''
  expect_poll "the bar goes away" '[]' layers_of vgs:bar
  geometry expect_poll "the $edge window uses the area without the bar" ok edge_box "$edge" 60 0
  expect "the bar comes back beside the $edge window" ok ipc vgs.bar invoke reveal ''
  geometry expect_poll "the bar returns to its full box beside the $edge window" "$bar_box" layers_of vgs:bar
  geometry expect_poll "the $edge window clears the returning bar" ok edge_box "$edge" 60
  expect "the reserving $edge window goes in" ok edged shown 0
  expect_poll "the hidden $edge window reserves nothing" "[0, $bar_reserved, 0, 0]" reserved_edges
  expect_poll "no $edge window is mapped" 0 layer_count vgs:edge
done
expect "the fixture stops reserving" ok edged reserve 0

# A fullscreen window takes the whole screen; a maximized one leaves the edge.
edge_client="$(other_address)"
expect "the fixture takes the bottom edge under the client" ok edged edge bottom
expect "the strip stands under the client" ok edged strip 1
expect_poll "the strip is mapped before the fullscreen" 1 layer_count vgs:edge
expect "the client has the focus before the fullscreen" ok hypr dispatch "hl.dsp.focus({ window = \"address:$edge_client\" })"
expect "the client goes fullscreen" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\", window = \"address:$edge_client\" })"
expect_poll "no strip is mapped with a fullscreen window" 0 layer_count vgs:edge
expect "the content asks for its window under the fullscreen one" ok edged shown 1
expect "the passive layer keeps its place with a fullscreen window" "0 0 $mon_w $free_h" layer_box
expect "no window is mapped with a fullscreen window" 0 layer_count vgs:edge
expect "the client leaves the fullscreen" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"unset\", window = \"address:$edge_client\" })"
geometry expect_poll "the window is out after the fullscreen" ok edge_box bottom 60
expect "the client is maximized" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"set\", window = \"address:$edge_client\" })"
client_fullscreen() { hypr -j clients | py_reply 'import json,sys; print(next(c["fullscreen"] for c in json.load(sys.stdin) if c["address"] == sys.argv[1]))' "$edge_client"; }
expect_poll "the client reads maximized" 1 client_fullscreen
geometry expect "the window stays out over a maximized window" ok edge_box bottom 60
expect "the client is restored" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"unset\", window = \"address:$edge_client\" })"

# Quickshell can keep a closed window's entry, so a fullscreen window that
# closes must free the edge too.
geometry expect_poll "the window is out before a fullscreen window closes" ok edge_box bottom 60
if open_toplevel "$sandbox/toplevel-edge-full.log" smoke.full "Full window"; then
  edge_full_pid="$toplevel_pid"
  edge_full="$(toplevel_address "$edge_full_pid")"
  expect "the second client goes fullscreen" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\", window = \"address:$edge_full\" })"
  expect_poll "no window is mapped under the second client" 0 layer_count vgs:edge
  close_toplevel "$edge_full_pid" "the fullscreen client exits 0 on SIGTERM"
  geometry expect_poll "the window is out once the fullscreen client closed" ok edge_box bottom 60
else
  fail "the second client maps"
fi

# A screen that comes gains its own window; one that goes takes it along.
edge_second=SMOKE-EDGE
expect "the nested compositor adds a monitor for the edge" ok create_output "$edge_second"
expect_poll "the new monitor gets its own edge window" "$((monitors + 1))" layer_count vgs:edge
expect "the nested compositor removes that monitor" ok hypr output remove "$edge_second"
expect_poll "the removed monitor's edge window is gone" "$monitors" layer_count vgs:edge

# An unmap under the calendar's grab would send its keys to the main window
# (PopupHold.qml). The window is out as the grab begins; the strip maps
# during it.
edge_calendar() { ipc smoke readMatchingDescendant panel vgs.clock DisplayedText objectName calendarTitle text; }
edge_calendar_open() { local title; title="$(edge_calendar)" || return 1; [[ $title == \"* ]] && echo open || echo "$title"; }
edge_calendar_moved() { local title; title="$(edge_calendar)" || return 1; [[ $title != "$edge_month" && $title != absent ]] && echo moved || echo "still $title"; }
edge_clock_point() { ipc smoke descendantGeometry "$(bar_key)" vgs.clock | py_reply 'import json,sys; x,y,w,h=next(r["box"] for r in json.load(sys.stdin) if r["type"] == "BarItem"); print(int(x + w / 2), int(y + h / 2))'; }
if read -r edge_x edge_y < <(edge_clock_point); then
  click "$edge_x" "$edge_y" || fail "clicking the bar's clock beside the edge failed"
else
  fail "the bar's clock has no box beside the edge"
fi
expect_poll "the calendar opens beside the edge" open edge_calendar_open
edge_month="$(edge_calendar)"
expect "the window goes in while the calendar grabs" ok edged strip 0
expect "the content hides while the calendar grabs" ok edged shown 0
expect "the passive layer comes back while the window is held" "0 0 $mon_w $free_h" layer_box
expect "the strip stands during the grab" ok edged strip 1
expect_poll "the held window and the strip are both mapped" 2 layer_count vgs:edge
expect "the strip goes during the grab" ok edged strip 0
sleep 1
expect "both windows stay mapped while the calendar grabs" 2 layer_count vgs:edge
type_keys -k Right || fail "Right in the calendar beside the edge failed"
expect_poll "Right reaches the calendar after both windows went" moved edge_calendar_moved
type_keys -k Escape || fail "Escape in the calendar beside the edge failed"
expect_poll "Escape closes the calendar beside the edge" absent edge_calendar
expect_poll "both windows unmap once the calendar closes" 0 layer_count vgs:edge
park || fail "parking the pointer after the calendar failed"

expect "the layers fixture releases its layer" ok layered undraw
expect "disabling the layers fixture beside the edge is allowed" ok ipc shell setPluginEnabled acme.layers false
expect "the strip observer detaches" ok ipc smoke popupDrop edge-strip
expect "the fixture shows its window before the release" ok edged shown 1
expect_poll "the window is out before the release" 1 layer_count vgs:edge
expect "the disposer is accepted" ok edged undraw
expect_poll "the disposer leaves no edge window" 0 layer_count vgs:edge
expect "the fixture draws again before its disable" ok edged draw
expect_poll "the window is out again before the disable" 1 layer_count vgs:edge
close_other "the client below the edge windows exits 0 on SIGTERM"
expect "disabling the edge fixture is allowed" ok ipc shell setPluginEnabled acme.edge false
expect_poll "a disabled fixture holds no edge window" 0 layer_count vgs:edge
expect "a disabled fixture holds no registration" '[]' edge_registrations
