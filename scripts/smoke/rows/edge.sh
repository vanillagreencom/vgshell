# The windows at a screen edge (shell/Hosts/EdgeHost.qml), drawn by the
# fixture service through `shell.layers.showEdge` and read back from the
# compositor's layer list, the fixture and an observer the probe loads. The
# strip a hidden window leaves draws one frame when it maps and none while it
# stands idle, at each display scale; its two logical pixels catch the
# pointer at each edge and scale, over an application window, and the pixel
# beside them does not. State polls run every 200 ms and an idle window lasts
# 5 s, or 2 s at each further scale; frame counts are judged, never a time.
# loads: shell/Hosts/EdgeHost.qml -- a startup file the row observes
set -euo pipefail
edge_dir="$home/.config/vgshell/plugins/acme.edge"
mkdir -p "$edge_dir"
cp -R "$repo/scripts/smoke/fixtures/plugins/acme.edge/." "$edge_dir/"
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
        strip = content === undefined ? null
            : Array.from(content.parent.data).find(child => child.objectName === "strip") || null;
    }
    // The control: one frame asked for on the watched strip.
    function draw(unused) { if (window !== null) window.update(); }
}
QML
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
# edge_box EDGE DEPTH: `ok` when the one edge window the compositor lists is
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
print("ok" if size and touch and abs(off) <= 1 else json.dumps(boxes))' "$1" "$2" "$mon_w" "$mon_h" "$bar_reserved"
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
expect "the fixture registers its content" ok edged draw
expect "content that is neither shown nor leaves a strip maps no window" 0 layer_count vgs:edge
expect "the strip observer loads" ok ipc smoke popupLoad edge-strip "$strip_observer" service acme.edge '{"reader":"@reader"}'
expect "the observer finds the strip before it maps" ok ipc smoke popupCallWith edge-strip watch acme.edge
expect "the unmapped strip has no window" unmapped strip_frames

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

expect "the strip observer detaches" ok ipc smoke popupDrop edge-strip
expect "the fixture takes the bottom edge again" ok edged edge bottom
expect "the fixture shows its window before the release" ok edged shown 1
expect_poll "the window is out before the release" 1 layer_count vgs:edge
expect "the disposer is accepted" ok edged undraw
expect_poll "the disposer leaves no edge window" 0 layer_count vgs:edge
close_other "the client below the edge windows exits 0 on SIGTERM"
expect "disabling the edge fixture is allowed" ok ipc shell setPluginEnabled acme.edge false
expect_poll "a disabled fixture holds no edge window" 0 layer_count vgs:edge
