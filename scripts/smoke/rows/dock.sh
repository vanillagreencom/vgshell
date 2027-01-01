# The dock (shell/plugins/vgs.dock), read back from the compositor's layer
# list, its windows and an observer the probe loads. The plugin is off in a
# new world and maps nothing until it is on. With nothing kept and nothing
# open it maps no window; under a window it leaves the strip, and set to
# Always it stands at the bottom. A right click opens the menu from a window
# that never takes the keyboard: the menu holds the keys, gives them back and
# runs its entries, by key and by pointer. A left click goes to an app and
# through its windows, a middle click starts the app's entry. While the dock
# is hidden the strip draws no frame, and a focus change asks Hyprland for no
# reading. State polls run every 200 ms and the idle window lasts 5 s; frames
# and readings are counted, never a time.
# loads: shell/Hosts/EdgeHost.qml -- a startup file the row observes
set -euo pipefail
cp -- "$home/.config/vgshell/shell.json" "$sandbox/dock-user-config.json"
mkdir -p -- "$home/.local/share/applications"
for dock_app in one two; do
  printf '[Desktop Entry]\nType=Application\nName=Dock %s\nExec=touch %s\n' "$dock_app" "$sandbox/dock-started-$dock_app" \
    >"$home/.local/share/applications/smoke.dock-$dock_app.desktop"
done
dock_observer="$sandbox/DockObserver.qml"
cat >"$dock_observer" <<'QML'
import QtQuick

QtObject {
    id: observer
    required property var reader
    required property var service
    property Item dock: null
    property QtObject strip: null
    property Item menu: null
    readonly property bool menuOpen: menu !== null && menu.opened
    readonly property bool atEdge: dock !== null && dock.atEdge
    readonly property var entries: menu === null ? [] : menu.items().filter(entry => entry.visible).map(entry => entry.text)
    readonly property string items: service.items.map(item => item.kind === "separator" ? "|" : item.key + "=" + item.mark).join(" ")
    readonly property int secondAppWindows: service.items.find(item => item.key === "app:smoke.dock-two")?.windows.length ?? 0
    // The centre of each item's icon, and the corner of the menu's place, in
    // the dock's window, as `look` found them.
    property var points: ({})
    property var place: []
    // The readings of Hyprland's windows, and the frames the strip's window
    // has swapped since it mapped.
    property int readings: 0
    property int frames: 0
    readonly property var stripWindow: strip === null ? null : strip.contentItem.Window.window
    onStripWindowChanged: frames = 0
    readonly property Connections swaps: Connections {
        target: observer.stripWindow
        function onFrameSwapped() { observer.frames += 1; }
    }
    readonly property Connections reads: Connections {
        target: observer.service
        function onMonitorsChanged() { observer.readings += 1; }
    }
    function watch(id) {
        dock = reader.layerContents(id)[0];
        strip = Array.from(dock.parent.data).find(child => child.objectName === "strip");
        menu = reader.descendants(dock).find(child => child.objectName === "dockMenu");
    }
    function look(unused) {
        const found = {};
        for (const item of reader.descendants(dock).filter(child => child.modelData !== undefined && child.iconTop !== undefined)) {
            const at = item.mapToItem(dock, item.width / 2, item.iconTop + item.iconSize / 2);
            found[item.modelData] = [at.x, at.y];
        }
        points = found;
        const corner = menu.parent.mapToItem(dock, 0, 0);
        place = [corner.x, corner.y];
    }
}
QML
dock_read() { ipc smoke popupRead dock "$1" | py_reply 'import json,sys; v=json.load(sys.stdin); print(v if isinstance(v, str) else json.dumps(v))'; }
# dock_box: `strip` or `out` for the one edge window the compositor lists at
# the bottom, centred within the pixel an odd remainder leaves, else the
# windows. Only the strip is 2 deep.
dock_box() {
  layers_of vgs:edge | py_reply '
import json, sys
boxes, w, h = json.load(sys.stdin), *map(int, sys.argv[1:])
if len(boxes) != 1: print(json.dumps(boxes)); sys.exit()
x, y, bw, bh = boxes[0]
print(("strip" if bh == 2 else "out") if y + bh == h and abs(2 * x + bw - w) <= 1 else json.dumps(boxes))' "$mon_w" "$mon_h"
}
# dock_at PROGRAM ARG: the layout position PROGRAM, a Python expression over
# the observer's `points` p, `place` q and ARG a, names in the dock's window.
dock_at() {
  local box points place
  ipc smoke popupCallWith dock look now >/dev/null || return 1
  box="$(layers_of vgs:edge)" && points="$(dock_read points)" && place="$(dock_read place)" || return 1
  python3 -c '
import json, sys
box, p, q, a = json.loads(sys.argv[2])[0], json.loads(sys.argv[3]), json.loads(sys.argv[4]), sys.argv[5]
x, y = eval(sys.argv[1])
print(int(box[0] + x), int(box[1] + y))' "$1" "$box" "$points" "$place" "$2"
}
dock_press() { # CLICK KEY
  local x y
  read -r x y < <(dock_at 'p[a]' "$2") || { fail "the dock has no item $2 to press"; return 0; }
  # A focus warp can leave Hyprland's last motion pixel at the icon. An
  # absolute move back to that pixel skips pointer refocus (updates.sh,
  # PointerController.cpp and InputManager.cpp in Hyprland 0.57.2).
  hover "$((x + 1))" "$y" && "$1" "$x" "$y" || fail "pressing $2 at $x,$y failed"
  printf '  dock-trace step=%s item=%s target=%s,%s cursor=%s atEdge=%s\n' "$1" "$2" "$x" "$y" "$(hypr cursorpos)" "$(dock_read atEdge)"
}
dock_set() { # KEY JSON
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" "$2" <<'PY'
import json, sys
config = json.load(open(sys.argv[1]))
next(row for row in config["plugins"] if row["id"] == "vgs.dock")[sys.argv[2]] = json.loads(sys.argv[3])
print(json.dumps(config))
PY
}
dock_kept() { ipc smoke readInstance service vgs.dock kept; }
dock_keys() { grep -c '^key .* pressed$' "$1" || true; }
dock_started() { if [[ -e $sandbox/dock-started-$1 ]]; then echo started; else echo absent; fi; }
dock_two_windows() {
  hypr -j clients | py_reply '
import json, sys
addresses = sorted(c["address"] for c in json.load(sys.stdin) if c["class"] == "smoke.dock-two" and c["mapped"])
print(" ".join(addresses))'
}

expect "the dock is off in a new world" False plugin_enabled vgs.dock
expect "no dock is built while it is off" False record_exists vgs.dock
expect "no window stands at an edge while the dock is off" 0 layer_count vgs:edge
hover "$((mon_w / 2))" "$((mon_h / 2))" || fail "parking the pointer failed"
expect "turning the dock on is allowed" ok ipc shell setPluginEnabled vgs.dock true
expect_poll "the dock's service is built" True record_exists vgs.dock
expect "the observer loads" ok ipc smoke popupLoad dock "$dock_observer" service vgs.dock '{"reader":"@reader","service":"@instance"}'
expect "the observer finds the dock" ok ipc smoke popupCallWith dock watch vgs.dock
expect "nothing kept and nothing open gives no item" "" dock_read items
expect "a dock with nothing in it maps no window" 0 layer_count vgs:edge

open_toplevel "$sandbox/dock-one.log" smoke.dock-one "First window" || { fail "the first app maps"; return 1; }
dock_one_pid="$toplevel_pid"
expect_poll "an open app shows as the one in use" "app:smoke.dock-one=in-use" dock_read items
geometry expect_poll "under a window the dock leaves its strip" strip dock_box
open_toplevel "$sandbox/dock-two.log" smoke.dock-two "Second window" || { fail "the second app maps"; return 1; }
dock_two_pid="$toplevel_pid"
expect_poll "the second app is in use beside the first" "app:smoke.dock-one=running app:smoke.dock-two=in-use" dock_read items

# The strip's first frames and the readings the windows asked for end first.
sleep 1
dock_cpu="$(cpu_some_us)" dock_start="$(now_ms)" dock_frames="$(dock_read frames)" dock_readings="$(dock_read readings)"
sleep 5
printf '  dock-hidden secs=5 frames_before=%s frames_after=%s cpu_some_pct=%s\n' "$dock_frames" "$(dock_read frames)" \
  "$(cpu_some_pct "$dock_cpu" "$(cpu_some_us)" $(($(now_ms) - dock_start)))"
expect "the hidden dock draws no frame in 5 s" "$dock_frames" dock_read frames
expect "the first app takes the focus" ok hypr dispatch "hl.dsp.focus({ window = \"address:$(toplevel_address "$dock_one_pid")\" })"
expect_poll "the dock hears the focus change" "app:smoke.dock-one=in-use app:smoke.dock-two=running" dock_read items
expect "a focus change asks for no reading" "$dock_readings" dock_read readings

expect "the dock is set to Always" "" dock_set when '"always"'
geometry expect_poll "the dock stands at the bottom" out dock_box

# The menu opens from a window that never takes the keyboard.
dock_press right_click app:smoke.dock-one
expect_poll "a right click opens the menu" true dock_read menuOpen
expect "the menu names what an open app takes" '["New window", "Keep in dock", "Close window"]' dock_read entries
dock_typed="$(dock_keys "$sandbox/dock-one.log")"
type_keys a || fail "typing with the menu open failed"
type_keys -k Escape || fail "Escape in the menu failed"
expect_poll "Escape closes the menu" false dock_read menuOpen
expect "no key reached the app under the menu" "$dock_typed" dock_keys "$sandbox/dock-one.log"
type_keys b || fail "typing after the menu failed"
expect_poll "the app has the keys again" "$((dock_typed + 1))" dock_keys "$sandbox/dock-one.log"
dock_press right_click app:smoke.dock-one
expect_poll "the menu opens again" true dock_read menuOpen
type_keys -k Down -k Down -k Return || fail "choosing Keep in dock by key failed"
expect_poll "Keep in dock keeps the app" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
expect_poll "the kept app stands before the others" "app:smoke.dock-one=in-use | app:smoke.dock-two=running" dock_read items
expect "the choice closes the menu" false dock_read menuOpen

dock_press click app:smoke.dock-two
expect_poll "a left click goes to the app" '["smoke.dock-two", "Second window"]' active_window
open_toplevel "$sandbox/dock-more.log" smoke.dock-two "Third window" || { fail "the second app opens a second window"; return 1; }
dock_more_pid="$toplevel_pid"
expect_poll "a new window has the focus" '["smoke.dock-two", "Third window"]' active_window
expect_poll "the dock sees both windows of the second app" 2 dock_read secondAppWindows
printf '  dock-trace step=second-window cursor=%s target=%s\n' "$(hypr cursorpos)" "$(dock_at 'p[a]' app:smoke.dock-two)"
dock_press click app:smoke.dock-two
expect_poll "a click on the app in use goes to its other window" '["smoke.dock-two", "Second window"]' active_window
expect "nothing started the second app's entry yet" absent dock_started two
dock_press middle_click app:smoke.dock-two
expect_poll "a middle click starts the app's entry" started dock_started two

# The menu's last entry by pointer: its middle stands the menu's inset and
# half an entry above the menu's foot, which stands on the menu's place.
# Hyprland can focus another app after a close. Read the mapped addresses
# instead (dock trace 1798769410-508433, events 249, 252 and 253).
dock_two_address="$(toplevel_address "$dock_two_pid")"
dock_more_address="$(toplevel_address "$dock_more_pid")"
expect "both windows are mapped before the menu opens" "$(printf '%s\n' "$dock_two_address" "$dock_more_address" | sort | paste -sd ' ')" dock_two_windows
printf '  dock-trace step=before-close second=%s third=%s\n' "$dock_two_address" "$dock_more_address"
dock_press right_click app:smoke.dock-two
expect_poll "the menu opens on the second app" true dock_read menuOpen
if read -r dock_x dock_y < <(dock_at '(q[0] + 40, q[1] - 25)' ""); then
  click "$dock_x" "$dock_y" || fail "clicking Close window at $dock_x,$dock_y failed"
else
  fail "the menu has no place"
fi
expect_poll "the click closes the menu" false dock_read menuOpen
expect_poll "Close window leaves only the third window of the second app" "$dock_more_address" dock_two_windows

for dock_pid in "$dock_one_pid" "$dock_two_pid" "$dock_more_pid"; do close_toplevel "$dock_pid" "a dock client is released" cleanup; done
expect_poll "a kept app stays once its window closed" "app:smoke.dock-one=none" dock_read items
expect "the observer detaches" ok ipc smoke popupDrop dock
expect "turning the dock off is allowed" ok ipc shell setPluginEnabled vgs.dock false
expect_poll "a dock that is off maps no window" 0 layer_count vgs:edge
expect "a dock that is off is not built" False record_exists vgs.dock
expect "the user file is put back" "" user_config_restore "$sandbox/dock-user-config.json"
