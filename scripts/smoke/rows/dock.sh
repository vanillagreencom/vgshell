# The dock (shell/plugins/vgs.dock), read back from the compositor's layer
# list, its windows and an observer the probe loads. The plugin is off in a
# new world and maps nothing until it is on. The All apps button works on
# an empty dock. The grid takes keys, launches the selected app, and saves
# a keyboard pin and a dragged app in order across a restart. Dock drags
# reorder apps without changing pins and unpin on leaving. The motion
# checks read actual icon sizes, bounce state and the dock window's swaps
# under the pointer, away from it and with motion off. Hidden leaves
# the strip, and Always show puts the dock at the bottom.
# A right click opens the menu from a window
# that never takes the keyboard: the menu holds the keys, gives them back and
# runs its entries, by key and by pointer. A left click goes to an app and
# through its windows, a middle click starts the app's entry. While the dock
# is out, the menu and shortcut minimize separate windows. A click and the
# menu bring them back one at a time. The user's own shortcut wins. Turning
# off the dock brings back its hidden window and releases the shortcut.
# On the other three edges a pointer reaches the actual icons, and the
# grid and the dock both drop apps into the correct slot.
# The Settings page keeps and removes apps through the shared list. Its
# position and size changes reach the mapped dock on all four edges.
# A direct terminal program takes its desktop entry's dock item without
# changing the native window. A program below a shell leaves the terminal.
# A second click hides a special workspace. An app with a profile
# suffix takes the named site's local PNG at the dock's grown size.
# While the dock is hidden the strip draws no frame, and a focus change asks Hyprland for no
# reading. State polls run every 200 ms and the idle window lasts 5 s; frames
# and readings are counted, never a time.
# loads: shell/Hosts/EdgeHost.qml -- a startup file the row observes
set -euo pipefail
dock_ghostty="$shell_host_path/ghostty"
if [[ ! -x $dock_ghostty || ! -r /usr/share/applications/com.mitchellh.ghostty.desktop ]]; then
  printf 'qml-smoke: status=not-measured missing=ghostty-terminal-fixture\n'
  return 77
fi
cp -- "$home/.config/vgshell/shell.json" "$sandbox/dock-user-config.json"
mkdir -p -- "$home/.local/share/applications"
for dock_app in one two zz; do
  printf '[Desktop Entry]\nType=Application\nName=Zx Dock %s\nIcon=firefox\nExec=touch %s\n' "$dock_app" "$sandbox/dock-started-$dock_app" \
    >"$home/.local/share/applications/smoke.dock-$dock_app.desktop"
done
cat >"$home/.local/share/applications/smoke.dock-sleep.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Terminal Dock Sleep
Exec=/usr/bin/sleep 60
Icon=firefox
Terminal=true
DESKTOP
printf '[Desktop Entry]\nType=Application\nName=Dock site\nStartupWMClass=chrome-dock.example\nExec=true\nIcon=%s\n' \
  "$sandbox/dock-site.png" >"$home/.local/share/applications/smoke.dock-site.desktop"
# A local 256 × 256 PNG, independent of the machine's icon theme.
python3 - "$sandbox/dock-site.png" <<'PY'
import pathlib, struct, sys, zlib
def chunk(name, body):
    return struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
header = struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0)
pixels = (b"\0" + b"\x28\x7a\xdb" * 256) * 256
pathlib.Path(sys.argv[1]).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b""))
PY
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
    readonly property var framed: dock === null ? [] : reader.descendants(dock)
        .filter(child => child.objectName === "dockWindowFrame" && child.visible)
        .map(child => child.parent.modelData)
    readonly property bool atEdge: dock !== null && dock.atEdge
    readonly property string edge: dock === null ? "" : dock.edge
    readonly property int iconSize: dock === null ? 0 : dock.iconSize
    readonly property int duration: dock === null ? -1 : dock.duration
    readonly property bool background: dock !== null && reader.descendants(dock).some(child => child.surface === "dock" && child.span !== undefined && child.visible)
    readonly property var settings: [service.settings.when, service.settings.grow]
    readonly property var entries: menu === null ? [] : menu.items().filter(entry => entry.visible).map(entry => entry.text)
    readonly property var checked: menu === null ? [] : menu.items().filter(entry => entry.visible && entry.checked).map(entry => entry.text)
    readonly property string items: service.items.map(item => item.kind === "separator" ? "|" : item.kind === "window" ? item.key : item.key + "=" + item.mark).join(" ")
    readonly property int secondAppWindows: service.items.find(item => item.key === "app:smoke.dock-two")?.windows.length ?? 0
    // The centre of each item's icon, and the corner of the menu's place, in
    // the dock's window, as `look` found them.
    property var points: ({})
    property var hits: []
    property var place: []
    property int barX: -1
    // The centre widgets can change width between rows. Use the bar's own
    // hit test at both heights of the pointer path, inside the live strip.
    function findFreeBarPoint(host) {
        const bar = reader.instance(host, "vgs.bar");
        barX = -1;
        if (!bar || !dock) return;
        const left = Math.ceil((bar.width - dock.length) / 2);
        const right = Math.floor((bar.width + dock.length) / 2);
        let start = left;
        let widest = 0;
        for (let x = left; x <= right; x++) {
            if (x < right && !bar.overWidget(x, 0) && !bar.overWidget(x, Math.floor(bar.height / 2))) continue;
            if (x - start > widest) {
                widest = x - start;
                barX = Math.floor((start + x) / 2);
            }
            start = x + 1;
        }
    }
    // The readings of Hyprland's windows, and the frames the strip's window
    // has swapped since it mapped.
    property int readings: 0
    property int frames: 0
    readonly property real growth: dock === null ? 0 : dock.growth
    readonly property bool bouncing: dock !== null && reader.descendants(dock).some(child => child.bouncing === true)
    readonly property var dockWindow: dock === null ? null : dock.Window.window
    property int dockFrames: 0
    property var icons: []
    property var requests: []
    readonly property var sizes: icons.filter(icon => icon).map(icon => [icon.sourceSize.width, icon.sourceSize.height])
    property int passFrames: 0
    function beginPass(unused) {
        const items = reader.descendants(dock).filter(child => child.modelData === "app:smoke.dock-one" || child.modelData === "app:smoke.dock-two");
        icons = items.map(item => reader.descendants(item).find(child => child.visible && child.sourceSize !== undefined));
        requests = [sizes];
        passFrames = dockFrames;
    }
    onSizesChanged: if (requests.length) requests = requests.concat([sizes])
    readonly property Connections dockSwaps: Connections {
        target: observer.dockWindow
        function onFrameSwapped() { observer.dockFrames += 1; }
    }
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
        dock = reader.layerContents(id)[0] || null;
        if (dock === null) return;
        strip = Array.from(dock.parent.data).find(child => child.objectName === "strip");
        menu = reader.descendants(dock).find(child => child.objectName === "dockMenu");
    }
    function look(unused) {
        const found = {};
        const targets = [];
        const button = reader.descendants(dock).find(child => child.objectName === "dockAllApps");
        const centre = button.mapToItem(dock, button.width / 2, button.height / 2);
        found.apps = [centre.x, centre.y];
        const first = reader.descendants(dock).find(child => child.objectName === "dockFirstDrop" && child.visible);
        if (first) {
            const at = first.mapToItem(dock, first.width / 2, first.height / 2);
            found.first = [at.x, at.y];
        }
        for (const item of reader.descendants(dock).filter(child => child.modelData !== undefined && child.iconTop !== undefined)) {
            const centre = item.iconTop + item.iconSize / 2;
            const at = item.mapToItem(dock, item.vertical ? centre : item.width / 2, item.vertical ? item.height / 2 : centre);
            found[item.modelData] = [at.x, at.y];
            const hit = item.children.find(child => child.acceptedButtons !== undefined);
            if (hit && hit.visible && hit.enabled && hit.contains(hit.mapFromItem(dock, at.x, at.y)))
                targets.push(item.modelData);
        }
        points = found;
        hits = targets;
        const corner = menu.parent.mapToItem(dock, 0, 0);
        place = [corner.x, corner.y];
    }
}
QML
dock_read() { ipc smoke popupRead dock "$1" | py_reply 'import json,sys; v=json.load(sys.stdin); print(v if isinstance(v, str) else json.dumps(v))'; }
dock_target() { # KEY: the observer and the live delegate agree on the enabled hit area
  local box points hits
  ipc smoke popupCallWith dock look now >/dev/null || return 1
  box="$(ipc smoke layerItemGeometry vgs.dock DockItem modelData "$1")" || return 1
  points="$(dock_read points)" && hits="$(dock_read hits)" || return 1
  python3 -c '
import json, sys
key, raw, points, hits = sys.argv[1:]
if raw == "absent": print("missing delegate"); sys.exit()
x, y, w, h = json.loads(raw)
point = json.loads(points).get(key)
if not point: print("missing observer point"); sys.exit()
px, py = point
print("ready" if x <= px < x+w and y <= py < y+h and key in json.loads(hits) else "outside hit area")' "$1" "$box" "$points" "$hits"
}
# dock_box: `strip` or `out` for the one edge window the compositor lists at
# the bottom, centred within the pixel an odd remainder leaves, else the
# windows. Only the strip is 2 deep.
dock_box() {
  layers_of vgs:dock | py_reply '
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
  box="$(layers_of vgs:dock)" && points="$(dock_read points)" && place="$(dock_read place)" || return 1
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
dock_drag() { # SOURCE TARGET-EXPRESSION TARGET-KEY
  local x y tx ty
  read -r x y < <(dock_at 'p[a]' "$1") && read -r tx ty < <(dock_at "$2" "$3") ||
    { fail "the dock has no drag point for $1"; return; }
  drag "$x" "$y" "$tx" "$ty" || fail "dragging $1 to $tx,$ty failed"
}
dock_edge_box() {
  layers_of vgs:dock | py_reply '
import json, sys
boxes = json.load(sys.stdin)
edge = sys.argv[1]
w, h, top = map(int, sys.argv[2:])
if len(boxes) != 1: print(boxes); sys.exit()
x, y, bw, bh = boxes[0]
touches = {"top": y == top, "left": x == 0, "right": x + bw == w}[edge]
centred = abs(2 * x + bw - w) <= 1 if edge == "top" else abs(2 * y + bh - h - top) <= 1
print("out" if touches and centred and min(bw, bh) > 2 else boxes)' "$1" "$mon_w" "$mon_h" "$bar_reserved"
}
dock_top_reveal() {
  local x
  expect "hide the dock before moving it to the top" "" dock_set when '"edge"'
  geometry expect_poll "the bottom dock is hidden before the move" strip dock_box
  expect "place the hidden dock above the workspace" "" dock_set position '"top"'
  geometry expect_poll "the hidden strip stands below the bar" ready dock_top_strip
  expect "observe the hidden top dock" ok ipc smoke popupCallWith dock watch vgs.dock
  expect "find the free part of the bar" ok ipc smoke popupCallWith dock findFreeBarPoint "$(bar_key)"
  x="$(dock_read barX)" || return 1
  if [[ ! $x =~ ^[0-9]+$ ]]; then
    fail "no free part of the bar lies above the dock strip"
    return 1
  fi
  hover "$x" "$((bar_reserved / 2))" || return 1
  sleep 0.3
  geometry expect "the middle of the bar alone leaves the dock hidden" ready dock_top_strip
  hover "$x" 0 || return 1
  geometry expect_poll "the free outer edge of the bar reveals the dock" out dock_edge_box top
  hover "$x" "$((bar_reserved / 2))" || return 1
  sleep 0.3
  geometry expect "the dock stays out while crossing the bar" out dock_edge_box top
  hover "$x" "$((bar_reserved + 5))" || return 1
  geometry expect_poll "the pointer passes into the top dock" out dock_edge_box top
  hover "$((mon_w / 2))" "$((mon_h / 2))" || return 1
  geometry expect_poll "the dock goes back to the strip" ready dock_top_strip
  expect "restore the bottom edge" "" dock_set position '"bottom"'
  expect "restore the visible dock" "" dock_set when '"always"'
  geometry expect_poll "the bottom dock returns" out dock_box
}
dock_top_strip() {
  layers_of vgs:dock | py_reply 'import json,sys
boxes=json.load(sys.stdin)
print("ready" if len(boxes)==1 and boxes[0][1]==int(sys.argv[1]) and boxes[0][3]==2 else boxes)' "$bar_reserved"
}
dock_other_edges() {
  local edge target fx fy tx ty
  geometry read_bar_settled "the bar is settled before moving the dock"
  # The Settings row leaves the long date and time format on the centre
  # clock. Give this two-app dock room beside it for the bar crossing.
  expect "use large icons for the crossing beside the clock" "" dock_set size 80
  expect_poll "the larger icons reach the dock" 80 dock_read iconSize
  dock_top_reveal || return 1
  expect "restore the usual icon size after crossing" "" dock_set size 48
  for edge in top left right; do
    expect "move the dock to the $edge" "" dock_set position "\"$edge\""
    geometry expect_poll "the dock stands at the $edge beside the bar" out dock_edge_box "$edge"
    expect "the observer finds the rebuilt $edge dock" ok ipc smoke popupCallWith dock watch vgs.dock
    expect "the dock uses the $edge" "$edge" dock_read edge
    expect "turn on growth at the $edge" "" dock_set grow true
    dock_press hover app:smoke.dock-one
    expect_poll "the first icon grows most at the $edge" True dock_grown
    expect "use fixed drop targets at the $edge" "" dock_set grow false
    expect_poll "the icons settle at the $edge" 0 dock_read growth
    dock_press right_click app:smoke.dock-two
    expect_poll "the menu opens at the $edge" true dock_read menuOpen
    type_keys -k Escape || fail "closing the $edge menu failed"
    expect_poll "the menu closes at the $edge" false dock_read menuOpen
    dock_press click apps
    dock_ready "the grid opens at the $edge" || return 1
    dock_search
    target='(p[a][0], p[a][1] - 12)'
    if [[ $edge == top ]]; then target='(p[a][0] - 12, p[a][1])'; fi
    if read -r fx fy < <(dock_grid_point smoke.dock-two) && read -r tx ty < <(dock_at "$target" app:smoke.dock-one); then
      drag "$fx" "$fy" "$tx" "$ty" || fail "dragging from the grid to the $edge failed"
    else
      fail "the grid or $edge dock has no drag point"
    fi
    expect_poll "the grid drop goes before the first app at the $edge" '[{"name":"app-2","app":"smoke.dock-two"},{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
    type_keys -k Escape || fail "closing the grid at the $edge failed"
    dock_grid_closed "the $edge grid drop" || return 1
    dock_drag app:smoke.dock-one "$target" app:smoke.dock-two
    expect_poll "the dock drag changes order at the $edge" '[{"name":"app-1","app":"smoke.dock-one"},{"name":"app-2","app":"smoke.dock-two"}]' dock_kept
    dock_press right_click app:smoke.dock-two
    expect_poll "the kept app menu opens at the $edge" true dock_read menuOpen
    type_keys -k Down -k Down -k Return || fail "removing the second pin at the $edge failed"
    expect_poll "only the first pin stays at the $edge" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
  done
  expect "restore the bottom edge" "" dock_set position '"bottom"'
  geometry expect_poll "the dock returns to the bottom" out dock_box
  expect "the observer finds the rebuilt bottom dock" ok ipc smoke popupCallWith dock watch vgs.dock
}
dock_grown() {
  ipc smoke layerItems vgs.dock DockItem modelData,drawnSize,iconSize | py_reply '
import json, sys
icons = {v["modelData"]: v for _, _, v in json.load(sys.stdin)}
first, second = (icons["app:smoke.dock-" + name] for name in ("one", "two"))
print(first["drawnSize"] > second["drawnSize"] > second["iconSize"])'
}
dock_pass_advanced() {
  local frames start
  frames="$(dock_read dockFrames)" && start="$(dock_read passFrames)" || return 1
  if (( frames > start )); then echo advanced; else echo stopped; fi
}
dock_requests_stable() {
  dock_read requests | py_reply '
import json, sys
requests = json.load(sys.stdin)
print(bool(requests and len(requests[0]) == 2 and all(w > 0 and h > 0 for w, h in requests[0])
           and all(sizes == requests[0] for sizes in requests)))'
}
dock_still() { # LABEL
  local before after pressure started
  # Let the last hover and tooltip frames finish before measuring the hold.
  sleep 1
  pressure="$(cpu_some_us)" started="$(now_ms)" before="$(dock_read dockFrames)"
  sleep 5
  after="$(dock_read dockFrames)"
  printf '  dock-still state=%s secs=5 frames_before=%s frames_after=%s cpu_some_pct=%s\n' "$1" "$before" "$after" \
    "$(cpu_some_pct "$pressure" "$(cpu_some_us)" $(($(now_ms) - started)))"
  expect "$1 draws no frame at rest" "$before" printf '%s\n' "$after"
}
dock_motion() { # JSON OVERRIDES
  local file="$home/.config/vgshell/theme.json" name
  name="$(ipc smoke themeValue name)" || return 1
  if [[ -f $file ]]; then cp -- "$file" "$sandbox/dock-theme-before" || return 1; fi
  python3 - "$file" "$name" "$1" <<'PY'
import json, os, sys
path, name, overrides = sys.argv[1:]
theme = json.load(open(path)) if os.path.exists(path) else {"schemaVersion": 1, "name": json.loads(name)}
theme.setdefault("tokens", {}).setdefault("motion", {}).update(json.loads(overrides))
with open(path + ".tmp", "w") as f:
    json.dump(theme, f)
os.replace(path + ".tmp", path)
PY
}
dock_motion_restore() {
  if [[ -f $sandbox/dock-theme-before ]]; then
    mv -T -- "$sandbox/dock-theme-before" "$home/.config/vgshell/theme.json"
  else
    rm -f -- "$home/.config/vgshell/theme.json"
  fi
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
dock_grid() { ipc smoke readInstance overlay vgs.dock selectedId; }
dock_bind() {
  hypr -j binds | py_reply '
import json, sys
print(json.dumps([[b["modmask"], b["key"]] for b in json.load(sys.stdin)
                  if b["description"] == sys.argv[1] and b.get("submap", "") in ("", "default")]))' "${1:-vgs.dock:all-apps}"
}
dock_hidden_windows() {
  hypr -j clients | py_reply '
import json, sys
print(" ".join(sorted(c["address"] for c in json.load(sys.stdin)
                      if c["mapped"] and c["workspace"]["name"] == "special:vgs-away")))'
}
dock_visibility_menu() {
  local x y
  read -r x y < <(dock_at '((p["apps"][0] + p[a][0]) / 2, p[a][1])' app:smoke.dock-one) || return 1
  hover "$x" "$y" && right_click "$x" "$y" || return 1
  expect_poll "the gap opens the dock menu" true dock_read menuOpen
  expect "the dock menu offers the page and both modes" '["Dock settings", "Always show", "Hidden"]' dock_read entries
  expect "Always show is marked" '["Always show"]' dock_read checked
  type_keys -k End -k Return || return 1
  expect_poll "Hidden changes the dock setting" '["edge", false]' dock_read settings
  hover "$((mon_w / 2))" "$((mon_h / 2))" || return 1
  geometry expect_poll "Hidden leaves the strip" strip dock_box
  hover "$x" "$((mon_h - 1))" || return 1
  geometry expect_poll "the edge reveals the dock" out dock_box
  hover "$x" "$y" && right_click "$x" "$y" || return 1
  expect_poll "the dock menu opens again" true dock_read menuOpen
  expect "Hidden is marked" '["Hidden"]' dock_read checked
  type_keys -k Home -k Down -k Return || return 1
  expect_poll "Always show restores the dock setting" '["always", false]' dock_read settings
  hover "$x" "$y" && right_click "$x" "$y" || return 1
  expect_poll "the gap opens the menu for Settings" true dock_read menuOpen
  type_keys -k Home -k Return || return 1
  expect_poll "the menu opens Dock settings" '"vgs.dock/Settings"' ipc smoke readInstance window vgs.settings shownPage
  expect "close the Dock page" ok ipc shell hide window vgs.settings
  expect_poll "the dock menu closes" false dock_read menuOpen
}
dock_minimize_checks() {
  local first second
  first="$(toplevel_address "$dock_one_pid")" && second="$(toplevel_address "$dock_two_pid")" || return 1
  expect_poll "Super+Z is the dock shortcut" '[[64, "Z"]]' dock_bind vgs.dock:minimize
  printf '%s\n' 'hl.bind("SUPER + Z", hl.dsp.focus({ direction = "left" }), { description = "Smoke dock user" })' >>"$home/.config/hypr/hyprland.lua" || return 1
  expect "reload with a user shortcut" ok hypr reload config-only
  expect_poll "the user holds Super+Z" '[[64, "Z"]]' dock_bind "Smoke dock user"
  expect_poll "the dock gives up its default" '[]' dock_bind vgs.dock:minimize
  hypr_lua_restore dock || return 1
  printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua" || return 1
  expect "reload with keysym matching for wtype" ok hypr reload config-only
  expect_poll "the dock regains Super+Z" '[[64, "Z"]]' dock_bind vgs.dock:minimize
  dock_press right_click app:smoke.dock-two
  expect_poll "the second app offers Minimize" true dock_read menuOpen
  expect "Minimize follows the two app actions" '["New window", "Pin to dock", "Minimize window", "Close window"]' dock_read entries
  type_keys -k Down -k Down -k Down -k Return || fail "choosing Minimize window failed"
  expect_poll "only the second window goes away" "$second" dock_hidden_windows
  expect_poll "the second window has a separate place" "app:smoke.dock-one=in-use | window:$second" dock_read items
  type_keys -M logo -k z -m logo || fail "typing Super+Z failed"
  expect_poll "the focused window goes away too" "window:$second window:$first" dock_read items
  expect_poll "each minimized window has a frame" "[\"window:$second\", \"window:$first\"]" dock_read framed
  expect_poll "the minimized slot has a live hit area" ready dock_target "window:$first"
  expect_poll "both windows are hidden" "$(printf '%s\n' "$first" "$second" | sort | paste -sd ' ')" dock_hidden_windows
  dock_press click "window:$first"
  expect_poll "a click brings the first window back" '["smoke.dock-one", "First window"]' active_window
  expect_poll "its sibling stays hidden" "$second" dock_hidden_windows
  dock_press right_click "window:$second"
  expect_poll "the minimized window opens its menu" true dock_read menuOpen
  expect "the minimized window offers Restore window and Close" '["Restore window", "Close window"]' dock_read entries
  type_keys -k Down -k Return || fail "choosing Restore window failed"
  expect_poll "the menu brings the second window back" '["smoke.dock-two", "Second window"]' active_window
  expect_poll "the hidden workspace is empty" "" dock_hidden_windows
  type_keys -M logo -k z -m logo || fail "minimizing before disable failed"
  expect_poll "the second window waits before disable" "$second" dock_hidden_windows
  expect "the observer detaches before disable" ok ipc smoke popupDrop dock
  expect "disable with a window minimized" ok ipc shell setPluginEnabled vgs.dock false
  expect_poll "disable returns the minimized window" "" dock_hidden_windows
  expect_poll "disable releases the shortcut" 0 hold_native vgs.dock:minimize
  expect_poll "disable releases the dock" 0 layer_count vgs:dock
  expect_poll "disable keeps the active window in front" '["smoke.dock-one", "First window"]' active_window
  expect "enable again with both windows open" ok ipc shell setPluginEnabled vgs.dock true
  expect_poll "the dock is rebuilt" True record_exists vgs.dock
  expect_poll "the shortcut is registered again" 1 hold_native vgs.dock:minimize
  expect "the observer loads again" ok ipc smoke popupLoad dock "$dock_observer" service vgs.dock '{"reader":"@reader","service":"@instance"}'
  expect "the observer finds the rebuilt dock" ok ipc smoke popupCallWith dock watch vgs.dock
  expect "the dock keeps its settings across disable" '["always", false]' dock_read settings
  expect_poll "the rebuilt dock sees both running apps" "app:smoke.dock-one=in-use app:smoke.dock-two=running" dock_running
  geometry expect_poll "the rebuilt dock is out" out dock_box
}
dock_running() { dock_read items | py_reply 'import sys; print(" ".join(sorted(sys.stdin.read().split())))'; }
dock_order() { dock_read items | py_reply 'import sys; print(" ".join(item.split("=")[0] for item in sys.stdin.read().split()))'; }
dock_minimize() {
  local status=0
  hypr_lua_save dock || return 1
  dock_minimize_checks || status=$?
  hypr_lua_restore dock || return 1
  expect "restore the original configuration" ok hypr reload config-only
  return "$status"
}
dock_ready() {
  local before=$failures
  expect_poll "$1 holds the keyboard" true ipc smoke activeFocusIn overlay vgs.dock
  (( failures == before ))
}
dock_shortcut() {
  local before=$failures original bound line count
  local pattern='summon host: toggle vgs.dock '
  line="$(grep -F -- 'vgs.dock:all-apps' "$hypr_layer")" || { fail "the generated All apps binding is missing"; return 1; }
  expect_poll "the original All apps bind is present: layer=$line" '[[72, "SPACE"]]' dock_bind
  original="$(dock_bind)" || return 1
  printf '  dock-shortcut before=%s layer=%s\n' "$original" "$line"
  (( failures == before )) || return 1
  # wtype uses its own keycodes. Resolve the nested bind by keysym for
  # this press alone, as in the Hyprland and Scratchpads rows.
  hypr_lua_save dock || return 1
  printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
  expect "the nested compositor reloads without errors" '[]' hypr_reload_errors
  expect_poll "the All apps bind survives the reload: before=$original layer=$line" '[[72, "SPACE"]]' dock_bind
  if bound="$(dock_bind)" && line="$(grep -F -- 'vgs.dock:all-apps' "$hypr_layer")" && count="$(log_lines "$pattern")"; then
    printf '  dock-shortcut after=%s layer=%s toggles_before=%s\n' "$bound" "$line" "$count"
    if (( failures == before )); then
      if type_keys -M logo -M alt -k space -m alt -m logo; then
        expect_poll "Super+Alt+Space opens the grid: before=$original after=$bound layer=$line" true ipc smoke activeFocusIn overlay vgs.dock
        expect "one shortcut press toggles once: before=$original after=$bound layer=$line" "$((count + 1))" log_lines "$pattern"
      else
        fail "typing Super+Alt+Space failed: before=$original after=$bound layer=$line"
      fi
    fi
  else
    fail "the All apps bind or toggle log is unreadable: before=$original after=${bound:-unreadable} layer=$line"
  fi
  hypr_lua_restore dock || return 1
  expect "the nested compositor restores its original configuration" ok hypr reload config-only
  (( failures == before ))
}
dock_grid_closed() {
  local before=$failures
  expect_poll "$1 releases the grid" absent dock_grid
  (( failures == before )) || return 1
  expect_poll "$1 releases its window" 0 layer_count vgs:overlay
  expect_poll "$1 releases its glass window" 0 layer_count vgs:overlay-glass
  (( failures == before ))
}
dock_search_box() {
  ipc smoke descendantGeometry overlay vgs.dock | py_reply '
import json, sys
print(json.dumps(next(r["box"] for r in json.load(sys.stdin) if r["name"] == "dockSearch" and r["visible"])))'
}
dock_first_marked() {
  ipc smoke descendantGeometry overlay vgs.dock | py_reply '
import json, sys
rows = json.load(sys.stdin)
first = next((r for r in rows if r["name"] == "dockApp:smoke.dock-one" and r["visible"]), None)
print(bool(first and all(v > 0 for v in first["box"][2:]) and
           any(r["type"] == "QQuickRectangle" and r["visible"] and r["box"] == first["box"] for r in rows)))'
}
dock_search() {
  expect "an empty search has no selection" '""' dock_grid
  type_keys zx || fail "typing two letters in the grid failed"
  expect_poll "the first matching app is selected" '"smoke.dock-one"' dock_grid
  expect_poll "the selection plate covers the first tile" True dock_first_marked
}
dock_grid_point() {
  ipc smoke descendantGeometry overlay vgs.dock | py_reply '
import json, sys
x, y, w, h = next(row["box"] for row in json.load(sys.stdin)
                  if row["name"] == "dockApp:" + sys.argv[1] and row["visible"])
print(int(x + w / 2), int(y + h / 2))' "$1"
}
dock_keys() { grep -c '^key .* pressed$' "$1" || true; }
dock_started() { if [[ -e $sandbox/dock-started-$1 ]]; then echo started; else echo absent; fi; }
dock_special() {
  hypr -j monitors | py_reply 'import json,sys
print("shown" if any(m["specialWorkspace"]["name"] == "special:dock-test" for m in json.load(sys.stdin)) else "hidden")'
}
dock_special_click() {
  local address normal started
  address="$(toplevel_address "$dock_one_pid")" || return 1
  normal="$(hypr -j activeworkspace | py_reply 'import json,sys; print(json.load(sys.stdin)["id"])')" || return 1
  started="$(stat -c %y -- "$sandbox/dock-started-one")" || return 1
  expect "keep the second app in front" ok hypr dispatch "hl.dsp.focus({ window = \"address:$(toplevel_address "$dock_two_pid")\" })"
  expect "put the first app on a special workspace" ok hypr dispatch "hl.dsp.window.move({ workspace = \"special:dock-test\", window = \"address:$address\", follow = false })"
  expect_poll "the special workspace starts hidden" hidden dock_special
  expect_poll "the hidden app is still running" "app:smoke.dock-one=running app:smoke.dock-two=in-use" dock_read items
  dock_press click app:smoke.dock-one
  expect_poll "the first click shows the special workspace" shown dock_special
  expect_poll "the app in front is marked in use" "app:smoke.dock-one=in-use app:smoke.dock-two=running" dock_read items
  dock_press click app:smoke.dock-one
  expect_poll "the second click puts the special workspace away" hidden dock_special
  expect_poll "the app stays running" "app:smoke.dock-one=running app:smoke.dock-two=in-use" dock_read items
  expect "the click did not launch another copy" "$started" stat -c %y -- "$sandbox/dock-started-one"
  expect "return the first app to its workspace" ok hypr dispatch "hl.dsp.window.move({ workspace = \"$normal\", window = \"address:$address\", follow = false })"
  expect "the first app takes focus again" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
  expect_poll "the first app is in use again" "app:smoke.dock-one=in-use app:smoke.dock-two=running" dock_read items
}
dock_two_windows() {
  hypr -j clients | py_reply '
import json, sys
addresses = sorted(c["address"] for c in json.load(sys.stdin) if c["class"] == "smoke.dock-two" and c["mapped"])
print(" ".join(addresses))'
}

dock_terminal_window() { # OWNED PID
  hypr -j clients | py_reply '
import json, sys
rows = [row for row in json.load(sys.stdin) if row["mapped"] and row["pid"] == int(sys.argv[1])]
print(json.dumps([rows[0]["class"], rows[0]["title"]]) if len(rows) == 1 else "clients=%d" % len(rows))' "$1"
}
dock_terminal_sample() { # ADDRESS
  ipc smoke readInstance service vgs.dock terminalPrograms | py_reply '
import json, sys
sample = next((row for row in json.load(sys.stdin) if row["address"] == sys.argv[1]), None)
print("pending" if sample is None else json.dumps(sample["entry"]))' "$1"
}
dock_terminal_item() { # ADDRESS
  ipc smoke readInstance service vgs.dock items | py_reply '
import json, sys
hits = [row for row in json.load(sys.stdin) if sys.argv[1] in row.get("windows", [])]
print(json.dumps([[row["entry"], row["name"], row["kept"]] for row in hits]))' "$1"
}
dock_terminal_icon() {
  ipc smoke layerItems vgs.dock DockItem modelData,source | py_reply '
import json, sys
print(any(row["modelData"] == "app:smoke.dock-sleep" and "firefox" in row["source"]
          for _, _, row in json.load(sys.stdin)))'
}
dock_site_icon() {
  ipc smoke layerItems vgs.dock DockItem modelData,source,imageSize,drawnSize | py_reply '
import json,sys
items = [row for _,_,row in json.load(sys.stdin) if row["modelData"] == "app:smoke.dock-site"]
print(len(items) == 1 and items[0]["source"] == "file://" + sys.argv[1] and items[0]["imageSize"] >= items[0]["drawnSize"])' "$sandbox/dock-site.png"
}
dock_site_case() {
  local pid address
  open_toplevel "$sandbox/dock-site.log" chrome-dock.example__-Scratch "Dock site fixture" || return 1
  pid="$toplevel_pid"
  address="$(toplevel_address "$pid")" || return 1
  expect_poll "the profile window takes the site's entry" '[["smoke.dock-site", "Dock site", false]]' dock_terminal_item "$address"
  expect_poll "the site takes its local PNG at grown size" True dock_site_icon
  close_toplevel "$pid" "the site fixture exits" cleanup || return 1
  expect_poll "the profile window closes" clients=0 toplevel_address "$pid"
}
dock_terminal_shell_ready() {
  if [[ -f $sandbox/dock-terminal-shell.ready ]]; then cat -- "$sandbox/dock-terminal-shell.ready"; else echo waiting; fi
}
dock_terminal_launch() { # CASE TITLE PROGRAM...
  local title="$2" log="$sandbox/dock-terminal-$1.log"
  shift 2
  spawn_display "$log" "${shell_env[@]}" PATH="$shell_host_path" GDK_BACKEND=wayland TERM=xterm-256color -- \
    "$dock_ghostty" --gtk-single-instance=false --shell-integration=none --confirm-close-surface=false --title="$title" -e "$@" || return 1
  dock_terminal_pid="$spawn_pid"
  acquire_toplevel "$dock_terminal_pid" "$log"
}
dock_terminal_cases() {
  local mode title window address dock_terminal_pid
  for mode in direct shell; do
    title="Dock $mode fixture"
    window="[\"com.mitchellh.ghostty\", \"$title\"]"
    if [[ $mode == direct ]]; then
      dock_terminal_launch "$mode" "$title" /usr/bin/sleep 60 || { fail "the direct terminal fixture starts"; return 1; }
    else
      dock_terminal_launch "$mode" "$title" /usr/bin/bash --noprofile --norc -c '/usr/bin/sleep 60 & printf ready >"$1"; wait' _ "$sandbox/dock-terminal-shell.ready" ||
        { fail "the shell terminal fixture starts"; return 1; }
    fi
    expect_poll "the $mode fixture has Ghostty's class and its original title" "$window" dock_terminal_window "$dock_terminal_pid"
    address="$(toplevel_address "$dock_terminal_pid")" || address=""
    if [[ $address =~ ^0x[0-9a-f]+$ ]]; then
      if [[ $mode == direct ]]; then
        expect_poll "the direct program receives its desktop entry" '"smoke.dock-sleep"' dock_terminal_sample "$address"
        expect_poll "the running terminal window stands under the program" '[["smoke.dock-sleep", "Terminal Dock Sleep", false]]' dock_terminal_item "$address"
        expect_poll "the item draws the terminal program's desktop icon" True dock_terminal_icon
        expect "the running program can be kept" "" dock_set kept '[{"name":"app-1","app":"smoke.dock-one"},{"name":"app-2","app":"smoke.dock-sleep"}]'
        expect_poll "the same window moves into its kept app item" '[["smoke.dock-sleep", "Terminal Dock Sleep", true]]' dock_terminal_item "$address"
      else
        expect_poll "the shell starts the nested program" ready dock_terminal_shell_ready
        expect_poll "the shell window was checked without matching the nested program" '""' dock_terminal_sample "$address"
        expect_poll "the shell window stays under Ghostty even with a pin for its program" '[["com.mitchellh.ghostty", "Ghostty", false]]' dock_terminal_item "$address"
      fi
      expect "the dock reading leaves the $mode window class and title alone" "$window" dock_terminal_window "$dock_terminal_pid"
    else
      fail "the owned $mode terminal has no window address: ${address:-unreadable}"
    fi
    close_toplevel "$dock_terminal_pid" "the owned $mode terminal exits" cleanup || return 1
    expect_poll "the $mode terminal window closes" clients=0 toplevel_address "$dock_terminal_pid"
    if [[ $address =~ ^0x[0-9a-f]+$ ]]; then
      expect_poll "closing the $mode terminal drops its identity reading" pending dock_terminal_sample "$address"
    fi
  done
}

dock_page_control() { # FIELD PROBE [INDEX]
  ipc smoke invokeInstance window vgs.settings "$2" "{\"id\":\"vgs.dock\",\"key\":\"$1\",\"index\":${3:-0}}"
}
dock_page_choices() {
  dock_page_control "$1" fieldChoice | py_reply 'import json,sys; print(" ".join(row["value"] for row in json.load(sys.stdin)["model"]))'
}
dock_page_apply() { # FIELD JSON
  ipc smoke invokeInstance window vgs.settings applySetting "{\"id\":\"vgs.dock\",\"key\":\"$1\",\"value\":$2}"
}
dock_page_pin() {
  dock_read items | py_reply 'import sys; print(any(item == "app:smoke.dock-one=none" for item in sys.stdin.read().split()))'
}
dock_page_labels() {
  status_row vgs.dock keptApps | py_reply 'import json,sys
raw = sys.stdin.read().strip()
entry = None if raw == "absent" else json.loads(raw)
print(json.dumps([row["label"] for row in entry["value"]]) if entry and entry["report"] == "reported" else "unreported")'
}
dock_saved_apps() {
  python3 -c 'import json,sys
row = next(row for row in json.load(open(sys.argv[1]))["plugins"] if row["id"] == "vgs.dock")
print(json.dumps(row.get("kept", [])))' "$home/.config/vgshell/shell.json"
}
dock_page() {
  local index size edge speed
  local -a positions=(bottom left right top)
  local -a speeds=(slow normal fast)
  expect "Dock's Settings page opens" ok ipc shell summon window vgs.settings '{"plugin":"vgs.dock","tab":"Settings"}'
  expect_poll "Visibility offers two live modes" 'always edge' dock_page_choices when
  expect_poll "Always show keeps the dock out beside the Settings window" out dock_box
  expect_poll "Position offers the four edges" 'bottom left right top' dock_page_choices position
  expect_poll "Size is shown as a slider" 48 ipc smoke scopedItemRead window vgs.settings NumberSettingField "Icon size (px)" Slider value
  geometry read_bar_settled "the bar is settled before moving the dock through Settings"
  for index in 1 2 3 0; do
    edge="${positions[index]}"
    expect "select $edge on the Settings page" chosen dock_page_control position chooseField "$index"
    if [[ $edge == bottom ]]; then
      geometry expect_poll "the dock returns to the bottom through Settings" out dock_box
    else
      geometry expect_poll "the dock reaches $edge through Settings" out dock_edge_box "$edge"
    fi
    expect "observe the dock at $edge" ok ipc smoke popupCallWith dock watch vgs.dock
    expect "the live dock uses the new edge" "$edge" dock_read edge
    for size in 32 80; do
      expect "write size $size on the Settings page at $edge" ok dock_page_apply size "$size"
      expect_poll "the live icon becomes size $size at $edge" "$size" dock_read iconSize
    done
  done
  expect "the Settings background switch turns off" ok dock_page_apply background false
  expect_poll "the dock plate goes away at once" false dock_read background
  expect "the Settings background switch turns on" ok dock_page_apply background true
  expect_poll "the dock plate returns at once" true dock_read background
  expect "restore the usual icon size" ok dock_page_apply size 48
  expect_poll "the Motion group offers all three speeds" 'slow normal fast' dock_page_choices speed
  for index in 0 2 1; do
    speed="${speeds[index]}"
    expect "select $speed on the Dock page" chosen dock_page_control speed chooseField "$index"
    expect_poll "the dock uses the theme's $speed duration" "$(ipc smoke themeValue "motion.duration.$speed")" dock_read duration
  done

  expect "hide the All apps button before adding from Settings" ok dock_page_apply allApps false
  settings_press --type NavigationRow "Add app" || { fail "the pinned apps list has no Add app control"; return 1; }
  dock_ready "Add app opens a picker from Settings" || return 1
  dock_search
  type_keys -k Return || fail "choosing an app to keep failed"
  dock_grid_closed "the app was chosen" || return 1
  expect "the picker did not start the app" absent dock_started one
  expect_poll "the chosen app is kept in the running dock" True dock_page_pin
  expect_poll "the Settings page keeps the keyboard once the picker closes" true ipc smoke activeFocusIn window vgs.settings
  expect_poll "the kept list shows the chosen app" '["Zx Dock one"]' dock_page_labels
  expect_poll "the app is saved before the click" '[{"name": "app-1", "app": "smoke.dock-one"}]' dock_saved_apps
  # EntryList uses ContentRow for these rows. Its remove action is an IconButton.
  settings_press --type IconButton "Remove Zx Dock one" || { fail "the app's Remove control did not respond"; return 1; }
  expect_poll "one click removes the app from the list" '[]' dock_page_labels
  expect_poll "the running dock removes the app at once" False dock_page_pin
  expect_poll "the removal clears the saved pin" '[]' dock_saved_apps
  expect "restore the All apps button" ok dock_page_apply allApps true
  expect "Hidden can be selected in Settings" chosen dock_page_control when chooseField 1
  expect "hide the Settings window to empty the workspace" ok ipc shell hide window vgs.settings
  hover "$((mon_w / 2))" "$((mon_h / 2))" || fail "moving away from the dock failed"
  geometry expect_poll "Hidden leaves a strip on an empty workspace" strip dock_box
  expect "the Dock page can be opened again" ok ipc shell summon window vgs.settings '{"plugin":"vgs.dock","tab":"Settings"}'
  expect_poll "the reopened page has the Visibility control" 'always edge' dock_page_choices when
  expect "select Always show in Settings" chosen dock_page_control when chooseField 0
  expect "hide the Settings window after the page checks" ok ipc shell hide window vgs.settings
  geometry expect_poll "the default mode brings the dock out on an empty workspace" out dock_box
  expect "the observer finds the dock after closing Settings" ok ipc smoke popupCallWith dock watch vgs.dock
}

expect "the dock is off in a new world" False plugin_enabled vgs.dock
expect "no dock is built while it is off" False record_exists vgs.dock
expect "no window stands at an edge while the dock is off" 0 layer_count vgs:dock
hover "$((mon_w / 2))" "$((mon_h / 2))" || fail "parking the pointer failed"
expect "turning the dock on is allowed" ok ipc shell setPluginEnabled vgs.dock true
expect_poll "the dock's service is built" True record_exists vgs.dock
expect "the observer loads" ok ipc smoke popupLoad dock "$dock_observer" service vgs.dock '{"reader":"@reader","service":"@instance"}'
expect "the observer finds the dock" ok ipc smoke popupCallWith dock watch vgs.dock
expect "the first dock has the default edge" bottom dock_read edge
expect "nothing kept and nothing open gives no item" "" dock_read items
geometry expect_poll "the button alone brings out the dock" out dock_box
dock_page || return 1
dock_press click apps
dock_ready "the All apps button opens the grid" || return 1
dock_field="$(dock_search_box)" || return 1
dock_search
expect "the search field stays in place after two letters" "$dock_field" dock_search_box
type_keys qxv || fail "typing a query with no matches failed"
expect_poll "the grid has no matches" '[]' ipc smoke readInstance overlay vgs.dock results
expect "the search field stays in place with no matches" "$dock_field" dock_search_box
type_keys -k BackSpace -k BackSpace -k BackSpace || fail "restoring the two-letter search failed"
expect_poll "the first matching app is selected again" '"smoke.dock-one"' dock_grid
type_keys -k Right || fail "moving to the next app failed"
expect_poll "Right selects the second app" '"smoke.dock-two"' dock_grid
type_keys -k Left || fail "moving back to the first app failed"
expect_poll "Left returns to the first app" '"smoke.dock-one"' dock_grid
type_keys -k Escape || fail "Escape in the grid failed"
dock_grid_closed Escape || return 1

expect_poll "the compositor has the All apps shortcut" 1 hold_native 'vgs.dock:all-apps'
dock_shortcut || return 1
dock_search
type_keys -k Return || fail "launching the selected app failed"
expect_poll "Enter starts the first app" started dock_started one
dock_grid_closed Enter || return 1

dock_press click apps
dock_ready "the grid for a pointer launch" || return 1
dock_search
if read -r dock_x dock_y < <(dock_grid_point smoke.dock-zz); then
  click "$dock_x" "$dock_y" || fail "clicking an app in the grid failed"
else
  fail "the grid has no third app to click"
fi
expect_poll "a click starts the app under the pointer" started dock_started zz
dock_grid_closed "a click" || return 1

dock_press click apps
dock_ready "the grid for a keyboard pin" || return 1
dock_search
type_keys -k Menu || fail "opening the grid menu by key failed"
expect_poll "the selected app's menu is open" true ipc smoke readShownDescendant overlay vgs.dock Menu opened
type_keys -k Return || fail "keeping the selected app by key failed"
expect_poll "the grid menu keeps the app" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
expect_poll "the first app has a dock slot" "app:smoke.dock-one=none" dock_read items
type_keys -k Escape || fail "closing the grid after keeping failed"
dock_grid_closed "keeping by key" || return 1

dock_press click apps
dock_ready "the grid for a drag" || return 1
dock_search
if read -r dock_from_x dock_from_y < <(dock_grid_point smoke.dock-two) &&
   read -r dock_to_x dock_to_y < <(dock_at '(p[a][0] - 12, p[a][1])' app:smoke.dock-one); then
  drag "$dock_from_x" "$dock_from_y" "$dock_to_x" "$dock_to_y" || fail "dragging to the first slot failed"
else
  fail "the grid or the dock has no drag point"
fi
expect_poll "the dropped app precedes the first one" "app:smoke.dock-two=none app:smoke.dock-one=none" dock_read items
type_keys -k Escape || fail "closing the grid after dropping failed"
dock_grid_closed "dropping the app" || return 1
expect "turn growth off for fixed drag targets" "" dock_set grow false
dock_drag app:smoke.dock-two '(p[a][0] + 12, p[a][1])' app:smoke.dock-one
expect_poll "a dock drag moves the second app to the end" "app:smoke.dock-one=none app:smoke.dock-two=none" dock_read items
dock_press right_click app:smoke.dock-one
expect_poll "the first pin opens its menu" true dock_read menuOpen
expect "the first pin can move right" '["New window", "Unpin from dock", "Move right"]' dock_read entries
type_keys -k End -k Return || return 1
expect_poll "the menu moves the pin on screen" "app:smoke.dock-two=none app:smoke.dock-one=none" dock_read items
expect_poll "the menu saves that order" '[{"name":"app-2","app":"smoke.dock-two"},{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
dock_press click apps
dock_ready "the grid for moving an existing pin" || return 1
dock_search
if read -r dock_from_x dock_from_y < <(dock_grid_point smoke.dock-one) &&
   read -r dock_to_x dock_to_y < <(dock_at '(p[a][0] - 12, p[a][1])' app:smoke.dock-two); then
  drag "$dock_from_x" "$dock_from_y" "$dock_to_x" "$dock_to_y" || return 1
else
  fail "the grid or the dock has no drag point for the existing pin"
fi
expect_poll "the grid moves the existing pin on screen" "app:smoke.dock-one=none app:smoke.dock-two=none" dock_read items
expect_poll "the grid saves the existing pin's new place" '[{"name":"app-1","app":"smoke.dock-one"},{"name":"app-2","app":"smoke.dock-two"}]' dock_kept
type_keys -k Escape || return 1
dock_grid_closed "moving an existing pin" || return 1
expect "restore growth" "" dock_set grow true
expect "the observer detaches for restart" ok ipc smoke popupDrop dock
stop_shell || return 1
start_shell "$repo" "$smoke_log_dir/dock-restart.log" || return 1
expect_poll "the dock restores the drag order" '[{"name":"app-1","app":"smoke.dock-one"},{"name":"app-2","app":"smoke.dock-two"}]' dock_kept
expect "the observer loads again" ok ipc smoke popupLoad dock "$dock_observer" service vgs.dock '{"reader":"@reader","service":"@instance"}'
expect "the observer finds the new dock" ok ipc smoke popupCallWith dock watch vgs.dock
expect_poll "the restored pins stand in saved order" "app:smoke.dock-one=none app:smoke.dock-two=none" dock_read items
expect "the first drop starts with no kept apps" "" dock_set kept '[]'
expect_poll "the dock is empty again" "" dock_read items
expect "hide the All apps button" "" dock_set allApps false
expect_poll "the empty dock has no window without the button" 0 layer_count vgs:dock
dock_shortcut || return 1
dock_search
geometry expect_poll "the grid reveals a first drop slot" out dock_box
type_keys -k Escape || fail "closing the grid without a drop failed"
dock_grid_closed Escape || return 1
expect_poll "closing the grid removes the unused slot" 0 layer_count vgs:dock
dock_shortcut || return 1
dock_search
geometry expect_poll "the first slot comes back" out dock_box
if read -r dock_from_x dock_from_y < <(dock_grid_point smoke.dock-one) &&
   read -r dock_to_x dock_to_y < <(dock_at 'p[a]' first); then
  drag "$dock_from_x" "$dock_from_y" "$dock_to_x" "$dock_to_y" || fail "dragging the first app failed"
else
  fail "the grid or the empty dock has no drag point"
fi
expect_poll "the first drop keeps the app without the button" "app:smoke.dock-one=none" dock_read items
type_keys -k Escape || fail "closing the grid after the first drop failed"
dock_grid_closed "the first drop" || return 1
geometry expect_poll "the kept app stays on screen" out dock_box
expect "restore the All apps button" "" dock_set allApps true
expect "the remaining checks start with no kept apps" "" dock_set kept '[]'
expect_poll "the dock is empty again" "" dock_read items
hover "$((mon_w / 2))" "$((mon_h / 2))" || fail "parking after the grid failed"

open_toplevel "$sandbox/dock-one.log" smoke.dock-one "First window" || { fail "the first app maps"; return 1; }
dock_one_pid="$toplevel_pid"
expect_poll "an open app shows as the one in use" "app:smoke.dock-one=in-use" dock_read items
geometry expect_poll "Always show keeps the dock out with a window open" out dock_box
expect "set the dock to Hidden" "" dock_set when '"edge"'
geometry expect_poll "Hidden leaves its strip with a window open" strip dock_box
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

expect "the dock is set to Always show" "" dock_set when '"always"'
geometry expect_poll "the dock stands at the bottom" out dock_box
dock_special_click || return 1
expect "ask for larger icons" "" dock_set grownSize 150
expect "watch both icon requests before moving the pointer" ok ipc smoke popupCallWith dock beginPass now
dock_press hover app:smoke.dock-one
expect_poll "the hovered icon grows more than its neighbour" True dock_grown
expect_poll "growth presents a new frame" advanced dock_pass_advanced
dock_still hovered
hover "$((mon_w / 2))" "$((mon_h / 2))" || fail "moving away from the dock failed"
expect_poll "leaving the dock restores its size" 0 dock_read growth
printf '  dock-icon-requests sizes=%s\n' "$(dock_read requests)"
expect "each icon keeps its source size through the pointer pass" True dock_requests_stable
dock_still away
expect "turn off growth" "" dock_set grow false
dock_press hover app:smoke.dock-one
expect "the growth switch keeps icons small" 0 dock_read growth
expect "turn off bounce" "" dock_set bounce false
dock_press middle_click app:smoke.dock-one
expect "the bounce switch keeps the icon still" false dock_read bouncing
expect "restore growth" "" dock_set grow true
expect "restore bounce" "" dock_set bounce true
expect "request reduced motion" "" dock_motion '{"scale":0}'
expect_poll "the theme disables motion" 0 ipc smoke themeValue motion.scale
expect_poll "motion off makes the dock immediate" 0 dock_read duration
dock_press middle_click app:smoke.dock-one
expect "reduced motion prevents growth" 0 dock_read growth
expect "reduced motion prevents bounce" false dock_read bouncing
expect "restore motion" "" dock_motion_restore
expect_poll "the theme restores motion" 1 ipc smoke themeValue motion.scale
expect "keep drag targets still for menu and drag checks" "" dock_set grow false
dock_minimize || return 1
dock_visibility_menu || return 1

# The menu opens from a window that never takes the keyboard.
dock_press right_click app:smoke.dock-one
expect_poll "a right click opens the menu" true dock_read menuOpen
expect "the menu names what an open app takes" '["New window", "Pin to dock", "Minimize window", "Close window"]' dock_read entries
dock_typed="$(dock_keys "$sandbox/dock-one.log")"
type_keys a || fail "typing with the menu open failed"
type_keys -k Escape || fail "Escape in the menu failed"
expect_poll "Escape closes the menu" false dock_read menuOpen
expect "no key reached the app under the menu" "$dock_typed" dock_keys "$sandbox/dock-one.log"
type_keys b || fail "typing after the menu failed"
expect_poll "the app has the keys again" "$((dock_typed + 1))" dock_keys "$sandbox/dock-one.log"
dock_press right_click app:smoke.dock-one
expect_poll "the menu opens again" true dock_read menuOpen
type_keys -k Down -k Down -k Return || fail "choosing Pin to dock by key failed"
expect_poll "Pin to dock keeps the app" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
expect_poll "the pinned app keeps its place" "app:smoke.dock-one=in-use app:smoke.dock-two=running" dock_read items
expect "the choice closes the menu" false dock_read menuOpen

dock_press click app:smoke.dock-two
expect_poll "a left click goes to the app" '["smoke.dock-two", "Second window"]' active_window
expect "nothing started the second app's entry yet" absent dock_started two
dock_press middle_click app:smoke.dock-two
expect_poll "a middle click starts the app's entry" started dock_started two
expect_poll "the app bounces as it starts" true dock_read bouncing
open_toplevel "$sandbox/dock-more.log" smoke.dock-two "Third window" || { fail "the second app opens a second window"; return 1; }
dock_more_pid="$toplevel_pid"
expect_poll "a new window has the focus" '["smoke.dock-two", "Third window"]' active_window
expect_poll "the dock sees both windows of the second app" 2 dock_read secondAppWindows
expect_poll "the new window stops the bounce" false dock_read bouncing
printf '  dock-trace step=second-window cursor=%s target=%s\n' "$(hypr cursorpos)" "$(dock_at 'p[a]' app:smoke.dock-two)"
dock_press click app:smoke.dock-two
expect_poll "a click on the app in use goes to its other window" '["smoke.dock-two", "Second window"]' active_window
# The theme scales its 3000 ms token to 12000 ms. Without the independent
# launch timeout, even the first round trip would outlast the normal bounce.
dock_slow="$(ipc smoke themeValue motion.duration.slow)"
expect "request the slow theme" "" dock_motion '{"scale":4,"duration":{"slow":3000}}'
expect_poll "the slow duration reaches the dock" 12000 ipc smoke themeValue motion.duration.slow
dock_press middle_click app:smoke.dock-two
expect_poll "the app bounces for another launch" true dock_read bouncing
expect_poll "the launch timeout stops the bounce under the slow theme" false dock_read bouncing
expect "no new window ended the bounce" 2 dock_read secondAppWindows
expect "restore the original theme" "" dock_motion_restore
expect_poll "the normal duration returns" "$dock_slow" ipc smoke themeValue motion.duration.slow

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

dock_drag app:smoke.dock-two '(p[a][0] - 12, p[a][1])' app:smoke.dock-one
expect_poll "the running app moves before the pinned app" "app:smoke.dock-two app:smoke.dock-one" dock_order
expect "moving a running app leaves it unpinned" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
dock_press right_click app:smoke.dock-two
expect_poll "the running app opens its menu" true dock_read menuOpen
type_keys -k Down -k Down -k Return || return 1
expect_poll "the new pin takes its place in the saved order" '[{"name":"app-2","app":"smoke.dock-two"},{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
dock_drag app:smoke.dock-two '(p[a][0], p[a][1] - 180)' app:smoke.dock-two
expect_poll "dragging out unpins the app without closing it" '[{"name":"app-1","app":"smoke.dock-one"}]' dock_kept
expect "the running app still has its window" "$dock_more_address" dock_two_windows
dock_other_edges || return 1

for dock_pid in "$dock_one_pid" "$dock_two_pid" "$dock_more_pid"; do close_toplevel "$dock_pid" "a dock client is released" cleanup; done
expect_poll "a kept app stays once its window closed" "app:smoke.dock-one=none" dock_read items
dock_terminal_cases || fail "the terminal fixtures did not complete"
dock_site_case || fail "the site fixture did not complete"
expect "the observer detaches" ok ipc smoke popupDrop dock
expect "turning the dock off is allowed" ok ipc shell setPluginEnabled vgs.dock false
expect_poll "a dock that is off maps no window" 0 layer_count vgs:dock
expect "a dock that is off is not built" False record_exists vgs.dock
expect "the user file is put back" "" user_config_restore "$sandbox/dock-user-config.json"
