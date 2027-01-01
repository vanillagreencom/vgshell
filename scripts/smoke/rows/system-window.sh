# The System window, vgs.system: the holder of the exclusive `panes`
# capability (docs/architecture/overview.md § Hosts and capabilities), a Hyprland window titled System Settings. Over four
# copies of the acme.pane fixture, three enabled in two groups and one left
# disabled, the row reads the sidebar listing exactly the enabled sections
# under their groups in the capability's order; `{}` opening the first
# section, then the one shown last; a deep link mounting its section with
# the rest of the payload; an unknown id opening with a notice; the plugin's
# own open and toggle IPC; an own-pane summon; each switch destroying the
# section before it in the window host's build records; a click on Show in
# bar placing and removing the fixture widget, offered only to a section
# with one; a section taller than the room scrolling in the page and a
# shorter one filling it; the selection staying on its section as another
# joins and leaves; a disabled section leaving the sidebar while the window
# is open, the window showing the first section left in place of the shown
# one and a group with no section left losing its heading; the window read
# as every application window is (app_window_rows,
# scripts/smoke/app-window.sh); its edges within one pixel; and a keyboard
# path from SUPER+COMMA to every step and back out. Shell & Plugins hands
# the Settings summon command to a
# stand-in vgshell in the shell's own PATH directory, which records its argv
# and runs nothing.
#
# A hover in the sidebar moves its plate and not its selection, the row
# under the plate takes the accent while the shown section's text keeps it,
# and the plate returns to the shown section once the pointer leaves the
# list.
# A mounted section's SaveBar belongs to the holder's footer, stays at the
# bottom while the body scrolls, and receives Discard and Save through Tab.
# An unused section takes no footer room; the bar retains its room after
# an action's fade. A copy that exports no footer draws no bar.
#
# Controls: a copy of the window that keeps the list it read when it opened
# lists a section disabled while it is open and is titled with its own name,
# a copy that shows nothing in place of a section that leaves while shown
# mounts no section, a shell copy whose PaneHost hands the holder no pane
# height shows the tall section cut to the room. The row reads no latency.
# It starts with no other panes
# holder installed and every enabled shipped section set aside, so the
# sidebar lists its fixtures alone, and leaves the user file, vgs.system's
# and each shipped section's enablement, the plugins directory and the
# shell's PATH directory as it found them.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/plugins/vgs.motion/* shell/plugins/vgs.windows/* shell/plugins/vgs.ui/* shell/plugins/vgs.power/* shell/plugins/vgs.sounds/* shell/plugins/vgs.printers/* shell/plugins/vgs.fonts/* -- a run-time load by a computed name
# loads: config/shell.json shell/Hosts/PaneHost.qml shell/Hosts/AppWindow.qml -- a startup file the row observes
# loads: shell/plugins/*/manifest.json -- a catalog read of every plugin's manifest
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- loads past the mutation process the row runs
set -euo pipefail
expected_errors+=('system: no section acme[.]nope' 'summon host: vgs[.]system open[(][)] failed: payload ')

sys_file="$home/.config/vgshell/shell.json"
sys_saved="$sandbox/shell-before-system.json"
sys_calls="$sandbox/system-vgshell.calls"
cp -- "$sys_file" "$sys_saved"
rm -f -- "$sys_calls"
sys_shim_keep="$(mktemp -d "$sandbox/system-vgshell.XXXXXX")"
if [[ -e $shim/vgshell || -L $shim/vgshell ]]; then cp -a -- "$shim/vgshell" "$sys_shim_keep/incoming"; fi
sys_shim_active=false
sys_restore_shim() {
  [[ $sys_shim_active == true ]] || return 0
  if [[ -e $sys_shim_keep/incoming || -L $sys_shim_keep/incoming ]]; then
    mv -T -- "$sys_shim_keep/incoming" "$shim/vgshell" || return
  else
    rm -f -- "${shim:?}/vgshell" || return
  fi
  sys_shim_active=false
}
sys_restore_config() { cp -- "$sys_saved" "$sys_file.tmp" && mv -T -- "$sys_file.tmp" "$sys_file"; }
sys_control_id=
sys_control_source=
sys_release_window_control() {
  [[ -n $sys_control_source ]] || return 0
  release_plugin_control "$sys_control_id" "$sys_control_source" || return
  sys_control_id=
  sys_control_source=
}
sys_abandon() {
  local status=0
  sys_release_window_control || status=1
  sys_restore_shim || status=1
  sys_restore_config || status=1
  return "$status"
}
smoke_row_abandon=(sys_abandon)
cat >"$sys_shim_keep/stand-in" <<EOF
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$sys_calls"
EOF
chmod 755 "$sys_shim_keep/stand-in"
sys_shim_active=true
mv -T -- "$sys_shim_keep/stand-in" "$shim/vgshell"

# The sidebar as drawn, top to bottom: its group headings, then its rows'
# titles. A Repeater adds its rows after the items declared beside it, so
# tree order is not drawing order.
sys_sidebar() { # [ID]
  ipc smoke descendantGeometry window "${1:-vgs.system}" | py_reply '
import json, sys
rows = json.load(sys.stdin)
def shown(j):
    while j != -1:
        if not rows[j]["visible"]: return False
        j = rows[j]["parent"]
    return True
def under(j, kind):
    while j != -1:
        if rows[j]["type"] == kind: return j
        j = rows[j]["parent"]
    return -1
heads = sorted((r["box"][1], r["words"]) for i, r in enumerate(rows) if r["semanticLabel"] and r.get("role") == "eyebrow" and rows[r["parent"]]["type"] == "SectionHeader" and under(i, "Sidebar") != -1 and shown(i))
items = sorted((r["box"][1], r["text"]) for i, r in enumerate(rows) if r["type"] in ("NavigationRow", "ContentRow") and under(i, "Sidebar") != -1 and shown(i))
print(json.dumps([[t for _, t in heads], [t for _, t in items]], separators=(",", ":")))'
}
sys_read() { ipc smoke readInstance window vgs.system "$1"; }
sys_current() { ipc smoke readDescendant window vgs.system Sidebar current; }
sys_search() { ipc smoke readDescendant window vgs.system TextField text; }
# The label of the item that holds the window's keyboard focus: a text
# field's text, or its placeholder while it is empty.
sys_focus() { ipc smoke focused window vgs.system | py_reply 'import json,sys; r=json.load(sys.stdin); print(r[1] if isinstance(r, list) else r)'; }
# Whether the Show in bar switch the detail's Pane draws shows, and its state.
sys_switch() { ipc smoke readMatchingDescendant window vgs.system Switch objectName system-show-in-bar visible; }
sys_switch_checked() { ipc smoke readMatchingDescendant window vgs.system Switch objectName system-show-in-bar checked; }
sys_switch_click() {
  local rect x y
  rect="$(ipc smoke namedWindowGeometry window vgs.system Switch system-show-in-bar)" || return 1
  [[ $rect == \[* ]] || { echo "sys_switch_click: no Show in bar switch: $rect" >&2; return 1; }
  read -r x y < <(at_centre "window:System Settings" "$rect") || return 1
  hover "$((x + 1))" "$y" || return $?
  click "$x" "$y"
}
sys_payload() { ipc smoke readInstance window "$1" payload; }
# Real Item parent links from the mounted fixture up to its nearest Pane:
# the bar is in the footer when the Pane's child on that chain is its
# lowest Slot (the header slot sits above it; the body's chain passes the
# scroll area). Walking up keeps the reading true under any wrapper a slot
# lays its children in. The height and bottom are that slot's.
sys_footer_state() {
  ipc smoke descendantGeometry window vgs.system | py_reply '
import json, sys
rows = json.load(sys.stdin)
bars = [r for r in rows if r["type"] == "SaveBar"]
if len(bars) != 1: print("absent" if not bars else "multiple"); sys.exit()
bar = bars[0]
child, up = rows.index(bar), bar["parent"]
while up >= 0 and rows[up]["type"] != "Pane":
    child, up = up, rows[up]["parent"]
slot = rows[child] if up >= 0 else None
slots = [r for r in rows if up >= 0 and r["parent"] == up and r["type"] == "Slot"]
lowest = max(slots, key=lambda r: r["box"][1]) if slots else None
parent = "footer" if slot is not None and slot is lowest else "body"
print(json.dumps({"parent": parent, "height": slot["box"][3] if slot is not None else -1,
    "shown": bar["visible"], "bottom": bar["box"][1] + bar["box"][3]}))'
}
sys_footer_parent() { sys_footer_state | py_reply 'import json,sys; print(json.load(sys.stdin)["parent"])'; }
sys_footer_hidden() { sys_footer_state | py_reply 'import json,sys; r=json.load(sys.stdin); print(r["height"] == 0 and not r["shown"])'; }
sys_footer_shown() { sys_footer_state | py_reply 'import json,sys; r=json.load(sys.stdin); print(r["height"] > 0 and r["shown"])'; }
sys_footer_bottom() { sys_footer_state | py_reply 'import json,sys; print(json.load(sys.stdin)["bottom"])'; }
# Every argv the stand-in vgshell received, one JSON list per call.
sys_calls_all() { [[ -s $sys_calls ]] && python3 -c 'import json,sys; print(json.dumps([json.loads(l) for l in open(sys.argv[1])]))' "$sys_calls" || echo '[]'; }
widget_placed() { bar_widget_ids | py_reply 'import json,sys; print(any(sys.argv[1] in ids for ids in json.load(sys.stdin)))' "$1"; }
sys_binds() { hypr -j binds | py_reply 'import json,sys; print(json.dumps(sorted([b["modmask"], b["key"]] for b in json.load(sys.stdin) if b["description"] == "vgs.system:toggle" and b.get("submap", "") in ("", "default"))))'; }
sys_lent() { ipc shell lent | py_reply 'import json,sys; d=json.load(sys.stdin); print("vgs.system:toggle" in d["shortcuts"] and "vgs.system" in d["ipcTargets"])'; }
press_system() { type_keys -M logo -k comma -m logo; }
# `fits` when the mounted section ID's box is its implicit height tall, or
# the detail's room when that is more; else both. The room is the page's
# ScrollArea height less the focus ring's room above and below it.
sys_pane_fits() { # ID
  local box implicit rows ring ring_width ring_offset
  box="$(ipc smoke instanceGeometry window "$1")" && implicit="$(ipc smoke readInstance window "$1" implicitHeight)" && rows="$(ipc smoke descendantGeometry window vgs.system)" || return 1
  [[ $box == \[* && $rows == \[* ]] || { echo "pane=$box window=${rows:0:20}"; return; }
  ring_width="$(ipc smoke themeValue focusRing.width)" || return 1
  ring_offset="$(ipc smoke themeValue focusRing.offset)" || return 1
  ring=$((ring_width + ring_offset))
  py_dumps "$box" "$implicit" "$rows" "$ring" <<'PY'
import json, sys
box, implicit, rows, ring = json.loads(sys.argv[1]), float(sys.argv[2]), json.loads(sys.argv[3]), float(sys.argv[4])
side = [i for i, r in enumerate(rows) if r["type"] == "Sidebar"]
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
areas = [r for i, r in enumerate(rows) if r["type"] == "ScrollArea" and side and not inside(i, side[0]) and r["box"][0] < box[0] + 1 and r["box"][0] + r["box"][2] > box[0]]
if len(areas) < 1: print("areas=0"); sys.exit()
room = min(a["box"][3] for a in areas) - 2 * ring
want = max(room, implicit)
print("fits" if abs(box[3] - want) <= 1 else "height=%g want=%g implicit=%g room=%g" % (box[3], want, implicit, room))
PY
}

# Preconditions: no other holder of `panes` is installed, since panes is
# exclusive. vgs.system is enabled or not as the rows before left it, and
# the restore puts that back.
sys_was="$(plugin_enabled vgs.system)" || fail "vgs.system's enabled state is unreadable"
# The sidebar must list the fixture sections alone, so every enabled
# shipped section, such as vgs.displays from the default set, is set aside;
# the restore below puts each back.
sys_aside="$(shipped_panes_enabled)" || { fail "the enabled shipped sections are unreadable"; sys_aside='[]'; }
# Alternate holders need the exclusive panes capability. These disposable
# consumers release it.
python3 - "$repo/shell/plugins" "$home/.config/vgshell/plugins" <<'ALWAYSONFIXTURE'
import json, pathlib, shutil, sys
source, destination = map(pathlib.Path, sys.argv[1:])
for plugin in ['vgs.system', 'vgs.packages']:
    target = destination / plugin
    assert not target.exists(), f"fixture already exists: {target}"
    shutil.copytree(source / plugin, target)
    manifest = target / 'manifest.json'
    document = json.loads(manifest.read_text())
    document['alwaysOn'] = False
    manifest.write_text(json.dumps(document))
ALWAYSONFIXTURE
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.system' 'plugins: hidden by a higher-precedence plugin with the same id: vgs\.packages')
rescan "the disposable pane consumers are scanned"
expect "the disposable Packages section can be set aside" ok ipc shell setPluginEnabled vgs.packages false
set_aside_shipped_panes "$sys_aside"
expect "no fixture panes holder is installed" absent plugin_enabled acme.panehost

install_plugin_copy acme.pane acme.pane "Pane" 10
# Pane Alt sorts before Pane by order and after it by name.
install_plugin_copy acme.pane acme.pane-alt "Pane Alt" 5
install_plugin_copy acme.pane acme.pane-net "Pane Net" 10 Connectivity
install_plugin_copy acme.pane acme.pane-off "Pane Off" 1
# Pane Net has no bar widget and is taller than any room.
python3 - "$home/.config/vgshell/plugins/acme.pane-net" <<'PY'
import json, sys
from pathlib import Path

root = Path(sys.argv[1])
path = root / "manifest.json"
doc = json.loads(path.read_text())
doc["kinds"].remove("bar-widget")
del doc["entryPoints"]["bar-widget"]
del doc["defaultSection"]
with (root / "TallPane.qml").open("x") as fixture:
    fixture.write("""import qs.Commons

Pane {
    implicitHeight: Theme.size.control.lg * 60
}
""")
doc["entryPoints"]["pane"] = "TallPane.qml"
path.write_text(json.dumps(doc))
(root / "Widget.qml").unlink()
PY
rescan "rescan after adding the System fixtures answers ok"
# A copy with a bar widget is placed and enabled once it is discovered
# (PluginLogic.firstPresence); Pane Off is disabled so the sidebar leaves
# it out, and Pane Net, with no widget, waits for Enable below.
expect_poll "the last System fixture is discovered enabled" True plugin_enabled acme.pane-off
expect "disabling the last System fixture is allowed" ok ipc shell setPluginEnabled acme.pane-off false
expect "Pane Net, with no bar widget, is discovered disabled" False plugin_enabled acme.pane-net
for id in acme.pane acme.pane-alt acme.pane-net; do
  expect "enabling $id for the System window is allowed" ok ipc shell setPluginEnabled "$id" true
done
expect "enabling the System window is allowed" ok ipc shell setPluginEnabled vgs.system true
expect_poll "the System service registered its shortcut and IPC target" True sys_lent
expect_poll "the Hyprland layer binds SUPER+COMMA to the System shortcut" '[[64, "COMMA"]]' sys_binds

# `{}` with nothing remembered opens the first section, with the keyboard
# in the sidebar's search field.
expect "the IPC opens the System window" ok ipc shell summon window vgs.system '{}'
expect_poll "the sidebar lists exactly the enabled sections under their groups in order" '[["Connectivity","Fixtures"],["Pane Net","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar
expect_poll "{} with nothing remembered mounts the first section" '["acme.pane-net"]' window_panes
expect "the first section receives an empty payload" '"{}"' sys_payload acme.pane-net
expect_poll "{} opens with the keyboard in the search field" "Search sections" sys_focus
expect "a section with no bar widget offers no Show in bar" false sys_switch
geometry expect_poll "a section taller than the room grows the page, which scrolls it" fits sys_pane_fits acme.pane-net
app_window_rows "System Settings" vgs.system

# Deep links: the section named, with the rest of the payload; an id no
# section has, which opens the last section with a notice; and payloads
# open() refuses.
expect "a deep link opens the System window" ok ipc shell summon window vgs.system '{"pane":"acme.pane-alt","from":"link"}'
expect_poll "the deep link mounts its section alone" '["acme.pane-alt"]' window_panes
expect "the deep-linked section receives the payload without pane" '"{\"from\":\"link\"}"' sys_payload acme.pane-alt
expect_poll "the deep link puts the keyboard in the section" "Pane edit" sys_focus
expect "the sidebar selects the deep-linked section" 1 sys_current
expect "an unknown id answers ok" ok ipc shell summon window vgs.system '{"pane":"acme.nope"}'
expect_poll "an unknown id shows a plain notice" '"That section is not available."' sys_read notice
expect "an unknown id keeps the section shown last" '["acme.pane-alt"]' window_panes

# The plugin's own IPC: open shows a section and keeps an open window
# open; toggle closes it, then opens it on the section shown last.
expect "the plugin's IPC opens a section" ok ipc vgs.system invoke open '{"pane":"acme.pane-net"}'
expect_poll "the plugin's IPC open mounts its section" '["acme.pane-net"]' window_panes
expect "the plugin's IPC open again answers ok" ok ipc vgs.system invoke open '{"pane":"acme.pane-net"}'
expect "a second open keeps the System window open" 1 window_count "System Settings"
expect "the plugin's IPC toggle answers ok" ok ipc vgs.system invoke toggle ''
expect_poll "toggle closes the open System window" 0 window_count "System Settings"
expect "the plugin's IPC toggle again answers ok" ok ipc vgs.system invoke toggle ''
expect_poll "toggle opens the System window again" 1 window_count "System Settings"
expect_poll "toggle opens on the section shown last" '["acme.pane-net"]' window_panes

# Switching destroys the section before it.
expect "showing Pane through the window is allowed" ok ipc smoke invokeInstance window vgs.system enterPane acme.pane
expect_poll "switching to Pane destroys Pane Alt's build record" '["acme.pane"]' window_panes
expect_poll "the shown section clears the notice" '""' sys_read notice
geometry expect_poll "a section shorter than the room fills the room" fits sys_pane_fits acme.pane

expect_poll "a mounted section's SaveBar has the holder's footer as its parent" footer sys_footer_parent
expect_poll "the section's hidden footer takes no room" True sys_footer_hidden
expect "the fixture stages a pending change" ok ipc smoke invokeInstance window acme.pane stageChange ''
expect_poll "the pending footer is visible before keyboard input" True sys_footer_shown
type_keys -k Tab || fail "typing Tab to the footer's Discard failed"
expect_poll "Tab from the section's last control reaches Discard in the footer" Discard sys_focus
type_keys -k Tab || fail "typing Tab to the footer's Save failed"
expect_poll "the next Tab reaches Save in the footer" Save sys_focus
type_keys -k Return || fail "typing Return on Save failed"
expect_poll "Save in the footer reaches the mounted section's handler" 1 ipc smoke readInstance window acme.pane saves
expect_poll "saving hides the footer" false ipc smoke readDescendant window vgs.system SaveBar drawn
expect "the fixture stages a second pending change" ok ipc smoke invokeInstance window acme.pane stageChange ''
expect_poll "the second pending footer is visible before keyboard input" True sys_footer_shown
type_keys -k Tab -k Return || fail "typing Tab and Return on Discard failed"
expect_poll "Discard in the footer reaches the mounted section's handler" 1 ipc smoke readInstance window acme.pane discards
expect_poll "discarding hides the footer" false ipc smoke readDescendant window vgs.system SaveBar drawn
# Pane Net's body overflows. Its footer must keep the same bottom before
# and after the shared ScrollArea moves that body.
expect "the window opens the tall section for its footer" ok ipc smoke invokeInstance window vgs.system enterPane acme.pane-net
expect "the tall section stages a pending change" ok ipc smoke invokeInstance window acme.pane-net stageChange ''
expect_poll "the tall section exports its footer to the holder" footer sys_footer_parent
expect_poll "the tall section's pending footer is visible before its geometry is read" True sys_footer_shown
sys_pending_bottom="$(sys_footer_bottom)" || fail "reading the pending footer's bottom failed"
expect "the tall section's holder scrolls its body" 100 ipc smoke invokeInstance window acme.pane-net scrollBody ''
geometry expect_poll "the pending footer stays pinned while the body scrolls" "$sys_pending_bottom" sys_footer_bottom
expect "the window returns to the short section after the footer check" ok ipc smoke invokeInstance window vgs.system enterPane acme.pane
expect_poll "switching sections removes the previous pending footer" True sys_footer_hidden

# Hover in the sidebar, a navigation list: the plate follows the pointer to
# a section that is not shown while the selection stays on the shown one;
# the row under the plate takes the accent and the shown section's text
# keeps it; with the pointer off the list the plate is back on the shown
# section, whose text alone keeps the accent. The hovered reading is the
# contrast: the same reader sees the plate on another row.
# sys_plate_row: the title of the sidebar row the plate sits on, or none.
sys_plate_row() {
  ipc smoke descendantGeometry window vgs.system | py_reply '
import json, sys
rows = json.load(sys.stdin)
def under(j, kind):
    while j != -1:
        if rows[j]["type"] == kind: return j
        j = rows[j]["parent"]
    return -1
def shown(j):
    while j != -1:
        if not rows[j]["visible"]: return False
        j = rows[j]["parent"]
    return True
plates = [r for i, r in enumerate(rows) if r["type"] == "ListCursor" and under(i, "Sidebar") != -1 and shown(i)]
items = [r for i, r in enumerate(rows) if r["type"] in ("NavigationRow", "ContentRow") and under(i, "Sidebar") != -1 and shown(i)]
on = [r["text"] for p in plates for r in items if abs(r["box"][1] - p["box"][1]) < 1 and abs(r["box"][3] - p["box"][3]) < 1]
print(on[0] if len(on) == 1 else "none")'
}
# sys_accent_rows: the sidebar titles drawn in listItem.selectedForeground.
sys_accent_rows() {
  local accent
  accent="$(ipc smoke themeValue listItem.selectedForeground)" || return 1
  ipc smoke itemValues window vgs.system Label text,color,role | py_reply '
import json, sys
def norm(c):
    c = str(c).strip("\"").lower()
    return "#" + c[3:] if len(c) == 9 and c.startswith("#ff") else c
names = {"Pane Net", "Pane Alt", "Pane", "Shell & Plugins"}
want = norm(sys.argv[1])
print(json.dumps(sorted(r["text"] for r in json.load(sys.stdin) if r["role"] == "item" and r["text"] in names and norm(r["color"]) == want)))' "$accent"
}
sys_hover_box="$(ipc smoke windowGeometry window vgs.system NavigationRow "Pane Net")" || sys_hover_box=""
sys_box="$(surface_box "window:System Settings")" || sys_box=""
if read -r sys_hx sys_hy < <(at_centre "window:System Settings" "$sys_hover_box") && [[ $sys_box == \[* ]]; then
  expect_poll "before the hover the plate sits on the shown section" Pane sys_plate_row
  hover "$((sys_hx - 6))" "$sys_hy"; hover "$sys_hx" "$sys_hy"
  expect_poll "a hover puts the sidebar's plate on Pane Net" "Pane Net" sys_plate_row
  expect "the hover leaves the selection on the shown section" 2 sys_current
  expect "while Pane Net holds the plate its text and the shown section's take the accent" '["Pane", "Pane Net"]' sys_accent_rows
  read -r sys_ox sys_oy < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x + w - 40), int(y + h / 2))' "$sys_box")
  hover "$sys_ox" "$sys_oy" || fail "moving the pointer off the sidebar failed"
  expect_poll "with the pointer off the list the plate is back on the shown section" Pane sys_plate_row
  expect "with the pointer off the list only the shown section's text keeps the accent" '["Pane"]' sys_accent_rows
  rest_pointer || fail "resting the pointer after the sidebar hover failed"
else
  fail "the sidebar's Pane Net row is unplaced: ${sys_hover_box:-unread}"
fi

# The selection follows its section: a section that sorts before the
# selected one joins the list while the window is open, and the selection
# stays on Pane.
expect "Pane is selected before another section joins" 2 sys_current
expect "enabling Pane Off while the window is open is allowed" ok ipc shell setPluginEnabled acme.pane-off true
expect_poll "Pane Off joins the sidebar before Pane Alt" '[["Connectivity","Fixtures"],["Pane Net","Pane Off","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar
expect_poll "the selection stays on Pane as Pane Off joins" 3 sys_current
expect "disabling Pane Off again is allowed" ok ipc shell setPluginEnabled acme.pane-off false
expect_poll "the selection stays on Pane as Pane Off leaves" 2 sys_current

# Show in bar: offered to a section with a widget, a click on the drawn
# switch places and removes that widget through panes.setPlaced.
expect_poll "a section with a bar widget offers Show in bar" true sys_switch
expect_poll "the fixture widget starts in the bar" True widget_placed acme.pane
expect "Show in bar reads the widget placed" true sys_switch_checked
sys_switch_click || fail "the click on Show in bar failed"
expect_poll "the fixture widget leaves the bar" False widget_placed acme.pane
expect_poll "Show in bar follows the removal" false sys_switch_checked
expect "the fixture stays enabled once unplaced" True plugin_enabled acme.pane
sys_switch_click || fail "the second click on Show in bar failed"
expect_poll "the fixture widget returns to the bar" True widget_placed acme.pane
expect_poll "Show in bar follows the placement" true sys_switch_checked

# Edges: the sidebar's rows keep the pane inset, while its search field
# shares their content edges and its headings their icon column. The rule
# stands between the columns, and the section's icon, its Show in bar
# switch and the mounted section share the detail's.
sys_edges() {
  local rows inset pane extra
  rows="$(ipc smoke descendantGeometry window vgs.system)" && inset="$(ipc smoke themeValue inset.window)" && pane="$(ipc smoke instanceGeometry window acme.pane)" || return 1
  [[ $rows == \[* && $pane == \[* ]] || { echo "window=${rows:0:20} pane=$pane"; return; }
  extra="$(ipc smoke themeValue settingsPage.sideExtra)" || return
  py_dumps "$rows" "$inset" "$pane" "$extra" <<'PY'
import json, sys
rows, inset, pane, extra = (json.loads(a) for a in sys.argv[1:])
out = []
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
def shown(j):
    while j != -1:
        if not rows[j]["visible"]: return False
        j = rows[j]["parent"]
    return True
def right(r): return r["box"][0] + r["box"][2]
def check(name, got, want):
    if abs(got - want) > 1: out.append("%s=%.2f want=%.2f" % (name, got, want))
side = [i for i, r in enumerate(rows) if r["type"] == "Sidebar"]
rules = [i for i, r in enumerate(rows) if r["type"] == "Divider" and shown(i)]
if len(side) != 1 or len(rules) != 1: print(json.dumps(["sidebars=%d rules=%d" % (len(side), len(rules))])); sys.exit()
sb, rule, win = rows[side[0]], rows[rules[0]], rows[0]
under = lambda kind: [i for i, r in enumerate(rows) if r["type"] == kind and inside(i, side[0]) and shown(i)]
search, items = under("TextField"), sorted(under("NavigationRow") + under("ContentRow"))
headings = [i for i, r in enumerate(rows) if r["semanticLabel"] and r.get("role") == "eyebrow" and rows[r["parent"]]["type"] == "SectionHeader" and inside(i, side[0]) and shown(i)]
if len(search) != 1 or len(items) < 2 or not headings: print(json.dumps(["search=%d items=%d headings=%d" % (len(search), len(items), len(headings))])); sys.exit()
edge_l, edge_r = rows[items[0]]["box"][0], right(rows[items[0]])
check("sidebar.leftInset", edge_l - sb["box"][0], inset)
check("sidebar.rightInset", right(sb) - edge_r, inset)
icon_x = None
for n, i in enumerate(items):
    check("item%d.left" % n, rows[i]["box"][0], edge_l)
    check("item%d.right" % n, right(rows[i]), edge_r)
    icons = [j for j, r in enumerate(rows) if r["type"] == "Icon" and rows[r["parent"]]["parent"] == i]
    if len(icons) != 1: out.append("item%d icons=%d" % (n, len(icons))); continue
    content = rows[rows[icons[0]]["parent"]]
    check("search.item%d.content.left" % n, rows[search[0]]["box"][0], content["box"][0])
    check("search.item%d.content.right" % n, right(rows[search[0]]), right(content))
    if icon_x is None: icon_x = rows[icons[0]]["box"][0]
    check("item%d.icon.x" % n, rows[icons[0]]["box"][0], icon_x)
for n, i in enumerate(headings):
    check("heading%d.x" % n, rows[i]["box"][0], icon_x)
check("rule.x", rule["box"][0], right(sb))
check("rule.height", rule["box"][3], win["box"][3])
panes = [i for i, r in enumerate(rows) if r["type"] == "Pane" and not inside(i, side[0]) and r["box"][0] >= right(rule) - 1]
if not panes: print(json.dumps(out + ["detail=absent"])); sys.exit()
dp = max(panes, key=lambda i: rows[i]["box"][2])
check("detail.x", rows[dp]["box"][0], right(rule))
check("detail.right", right(rows[dp]), right(win))
head = [i for i, r in enumerate(rows) if r["type"] == "Icon" and inside(i, dp) and shown(i)]
switch = [i for i, r in enumerate(rows) if r["type"] == "Switch" and inside(i, dp) and shown(i)]
if len(head) < 1 or len(switch) != 1: print(json.dumps(out + ["head=%d switch=%d" % (len(head), len(switch))])); sys.exit()
inset += extra
left, end = rows[dp]["box"][0] + inset, right(rows[dp]) - inset
check("head.icon.x", rows[head[0]]["box"][0], left)
check("head.switch.right", right(rows[switch[0]]), end)
check("pane.left", pane[0], left)
check("pane.right", pane[0] + pane[2], end)
print(json.dumps(out))
PY
}
geometry expect_poll "the sidebar, the rule and the detail share their edges within one pixel" '[]' sys_edges

# A section disabled while the window is open leaves the sidebar, its
# mount goes with it, and the window shows the first section left. A group
# whose last section leaves loses its heading.
expect "showing Pane Alt before it is disabled is allowed" ok ipc smoke invokeInstance window vgs.system enterPane acme.pane-alt
expect_poll "Pane Alt is mounted before it is disabled" '["acme.pane-alt"]' window_panes
expect "disabling the shown section is allowed" ok ipc shell setPluginEnabled acme.pane-alt false
expect_poll "the sidebar lists exactly the sections still enabled" '[["Connectivity","Fixtures"],["Pane Net","Pane","Shell & Plugins"]]' sys_sidebar
expect_poll "disabling the shown section mounts the first section left in its place" '["acme.pane-net"]' window_panes
expect_poll "the window shows the first section left" '"acme.pane-net"' sys_read paneId
expect_poll "the window names the section that left" '"Pane Alt is no longer enabled."' sys_read notice
expect "disabling Pane Net, the last of its group, is allowed" ok ipc shell setPluginEnabled acme.pane-net false
expect_poll "an emptied group leaves the sidebar" '[["Fixtures"],["Pane","Shell & Plugins"]]' sys_sidebar
expect_poll "the window shows the first section left again" '["acme.pane"]' window_panes
expect "enabling Pane Alt again is allowed" ok ipc shell setPluginEnabled acme.pane-alt true
expect "enabling Pane Net again is allowed" ok ipc shell setPluginEnabled acme.pane-net true
expect_poll "Pane Alt and Pane Net return to the sidebar" '[["Connectivity","Fixtures"],["Pane Net","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar
expect "the returning sections leave the shown section mounted" '["acme.pane"]' window_panes

# A payload open() refuses closes the window.
expect "a payload that is no object is refused" "refused: open-failed=vgs.system" ipc shell summon window vgs.system '[1]'
expect "a payload key without pane is refused" "refused: open-failed=vgs.system" ipc shell summon window vgs.system '{"from":"x"}'
expect "a pane that is no string is refused" "refused: open-failed=vgs.system" ipc shell summon window vgs.system '{"pane":5}'
expect_poll "a refused payload leaves no System window" 0 window_count "System Settings"

# Own-pane summon: a section's own Settings link opens the window on it.
expect_poll "the System window is closed" 0 window_count "System Settings"
expect "a section's own-pane summon answers ok" ok ipc smoke invokeInstance service acme.pane summonPane ''
expect_poll "the own-pane summon mounts the caller's section" '["acme.pane"]' window_panes
expect "the caller's section receives its payload without pane" '"{\"from\":\"service\"}"' sys_payload acme.pane
expect "hiding the System window after the own-pane summon is allowed" ok ipc shell hide window vgs.system
expect_poll "hiding the System window drops the mounted section" '[]' window_panes

# Keyboard alone: SUPER+COMMA opens the section shown last with the keys
# in the search field; Up and Down move the selection and mount nothing;
# Return enters and mounts; Escape leaves the section for the search
# field; typed text filters, and Down from its reset selects a middle
# match; Right at the end of the query enters; Ctrl+End and Return on
# Shell & Plugins open Settings, which Right never does; Escape clears a
# query, then closes the window.
# wtype types with keycodes of its own, which a bind resolves only by
# keysym, so the row turns that on
# after the layer's line and puts hyprland.lua back after the path.
hypr_lua_save system-window
printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
expect "the nested instance reloads with binds resolved by keysym" ok hypr reload config-only
rest_pointer || fail "moving the pointer off the System window failed"
press_system || fail "typing SUPER+COMMA failed"
expect_poll "SUPER+COMMA opens the System window" 1 window_count "System Settings"
expect_poll "SUPER+COMMA opens the section shown last" '["acme.pane"]' window_panes
expect_poll "the keyboard starts in the search field" "Search sections" sys_focus
expect "the selection starts on the shown section" 2 sys_current
type_keys -k Up || fail "typing Up in the System search failed"
expect_poll "Up moves the selection to Pane Alt" 1 sys_current
expect "Up mounts nothing" '["acme.pane"]' window_panes
type_keys -k Return || fail "typing Return in the System search failed"
expect_poll "Return mounts the selected section in place of the shown one" '["acme.pane-alt"]' window_panes
expect_poll "Return puts the keyboard in the section" "Pane edit" sys_focus
type_keys -k Escape || fail "typing Escape in the section failed"
expect_poll "Escape in the section returns the keyboard to the search field" "Search sections" sys_focus
expect "Escape in the section keeps it mounted" '["acme.pane-alt"]' window_panes
type_keys net || fail "typing a query into the System search failed"
expect_poll "typing filters the sections" '[["Connectivity"],["Pane Net","Shell & Plugins"]]' sys_sidebar
type_keys -k BackSpace -k BackSpace -k BackSpace pane || fail "typing a wider query failed"
expect_poll "a query every section matches lists them all" '[["Connectivity","Fixtures"],["Pane Net","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar
expect_poll "a new query selects its first match" 0 sys_current
type_keys -k Down -k Down || fail "typing Down in the System search failed"
expect_poll "Down from the first match selects a middle row" 2 sys_current
type_keys -k Return || fail "typing Return on the searched row failed"
expect_poll "Return in the search field enters the selected match" '["acme.pane"]' window_panes
expect_poll "Return in the search field puts the keyboard in the section" "Pane edit" sys_focus
type_keys -k Escape || fail "typing Escape in the searched section failed"
expect_poll "Escape returns the keyboard to the search field, which holds the query" "pane" sys_focus
expect "the query stays after the section is left" '"pane"' sys_search
type_keys -k Up || fail "typing Up after the search failed"
expect_poll "Up selects Pane Alt again" 1 sys_current
type_keys -k Right || fail "typing Right at the end of the query failed"
expect_poll "Right at the end of the query enters the selected section" '["acme.pane-alt"]' window_panes
type_keys -k Escape || fail "typing Escape in the right-entered section failed"
expect_poll "Escape returns the keyboard to the search field again" "pane" sys_focus
type_keys -M ctrl -k End -m ctrl || fail "typing Ctrl+End in the System search failed"
expect_poll "Ctrl+End selects Shell & Plugins" 3 sys_current
type_keys -k Right -k Return || fail "typing Right and Return on Shell & Plugins failed"
expect_poll "Return on Shell & Plugins alone hands vgshell the Settings summon, Right before it none" '[["ipc", "call", "shell", "summon", "window", "vgs.settings", "{}"]]' sys_calls_all
type_keys zz || fail "typing into the System search failed"
expect_poll "typing filters every section out" '[[],["Shell & Plugins"]]' sys_sidebar
type_keys -k Escape || fail "typing Escape in the System search failed"
expect_poll "Escape with a query clears it" '""' sys_search
expect "Escape with a query keeps the window open" 1 window_count "System Settings"
type_keys -k Escape || fail "typing Escape in the empty System search failed"
expect_poll "Escape with no query closes the System window" 0 window_count "System Settings"
expect_poll "closing the window drops its section" '[]' window_panes
expect "vgshell still holds that one call once the window closed" '[["ipc", "call", "shell", "summon", "window", "vgs.settings", "{}"]]' sys_calls_all
press_system || fail "typing SUPER+COMMA again failed"
expect_poll "SUPER+COMMA reopens on the section shown last" '["acme.pane-alt"]' window_panes
expect_poll "the reopened window starts with an empty query" '""' sys_search
press_system || fail "typing SUPER+COMMA to close failed"
expect_poll "SUPER+COMMA closes the open System window" 0 window_count "System Settings"
hypr_lua_restore system-window || fail "hyprland.lua is put back after the System keyboard path"
expect "the nested instance reloads hyprland.lua as the row found it" ok hypr reload config-only

# Control: a copy of the window that keeps the list it read when it
# opened. A section disabled while it is open stays listed, and the
# sidebar reading names it.
sys_publish_window_control() { # MUTATION PLUGIN_ID TITLE
  local mutation="$1" id="$2" title="$3" source="$sandbox/tree-$1/shell/plugins/vgs.system"
  [[ -z $sys_control_source ]] || return 1
  copy_tree "$mutation" || return
  python3 -B "$repo/scripts/smoke/mutate.py" "$mutation" "$sandbox" || return
  python3 - "$source/manifest.json" "$id" "$title" <<'PY' || return
import json, pathlib, sys
path = pathlib.Path(sys.argv[1])
doc = json.loads(path.read_text())
doc["id"], doc["name"] = sys.argv[2:]
doc.pop("alwaysOn", None)
del doc["hyprland"]
path.write_text(json.dumps(doc))
PY
  ln -sT -- "$source" "$home/.config/vgshell/plugins/$id" || return
  sys_control_id="$id"
  sys_control_source="$source"
}
sys_publish_window_control system-stale-pane acme.system-stale "System Copy" || { fail "the stale-list control cannot be published"; return 1; }
expect "disabling vgs.system for the stale-list control is allowed" ok ipc shell setPluginEnabled vgs.system false
rescan "rescan after adding the stale-list copy answers ok"
expect_poll "the stale-list copy is discovered" False plugin_enabled acme.system-stale
expect "enabling the stale-list copy is allowed" ok ipc shell setPluginEnabled acme.system-stale true
expect "the stale-list copy opens" ok ipc shell summon window acme.system-stale '{}'
expect_poll "the stale-list copy lists the enabled sections when it opens" '[["Connectivity","Fixtures"],["Pane Net","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar acme.system-stale
expect_poll "control: the copy's window is titled with its own name" 1 window_count "System Copy"
expect "control: no window titled System Settings is open beside the copy" 0 window_count "System Settings"
expect "disabling Pane Alt under the stale-list copy is allowed" ok ipc shell setPluginEnabled acme.pane-alt false
expect_poll "control: a sidebar that keeps its first list still lists the disabled section" '[["Connectivity","Fixtures"],["Pane Net","Pane Alt","Pane","Shell & Plugins"]]' sys_sidebar acme.system-stale
expect "hiding the stale-list copy is allowed" ok ipc shell hide window acme.system-stale
expect "disabling the stale-list copy is allowed" ok ipc shell setPluginEnabled acme.system-stale false
sys_release_window_control || { fail "the stale-list control cannot be released"; return 1; }
rescan "rescan after removing the stale-list copy answers ok"
expect_poll "the stale-list copy is gone" absent plugin_enabled acme.system-stale
expect "enabling Pane Alt after the stale-list control is allowed" ok ipc shell setPluginEnabled acme.pane-alt true

# Control: a copy of the window that shows nothing in place of a section
# that leaves while shown. Disabling the shown section leaves no section
# mounted.
sys_publish_window_control system-blank-pane acme.system-blank "System Blank" || { fail "the blank control cannot be published"; return 1; }
rescan "rescan after adding the blank copy answers ok"
expect_poll "the blank copy is discovered" False plugin_enabled acme.system-blank
expect "enabling the blank copy is allowed" ok ipc shell setPluginEnabled acme.system-blank true
expect "the blank copy opens on Pane Alt" ok ipc shell summon window acme.system-blank '{"pane":"acme.pane-alt"}'
expect_poll "the blank copy mounts Pane Alt" '["acme.pane-alt"]' window_panes
expect "disabling Pane Alt under the blank copy is allowed" ok ipc shell setPluginEnabled acme.pane-alt false
expect_poll "control: a window that shows nothing in place of the section that left mounts no section" '[]' window_panes
expect "hiding the blank copy is allowed" ok ipc shell hide window acme.system-blank
expect "disabling the blank copy is allowed" ok ipc shell setPluginEnabled acme.system-blank false
sys_release_window_control || { fail "the blank control cannot be released"; return 1; }
rescan "rescan after removing the blank copy answers ok"
expect_poll "the blank copy is gone" absent plugin_enabled acme.system-blank
expect "enabling Pane Alt after the blank control is allowed" ok ipc shell setPluginEnabled acme.pane-alt true
expect "enabling vgs.system after the stale-list control is allowed" ok ipc shell setPluginEnabled vgs.system true

# Control: a shell copy whose PaneHost takes no implicit height from the
# pane, so the holder's container keeps the room alone and the tall
# section is cut to it.
if copy_tree system-pane-height \
  && python3 -B "$repo/scripts/smoke/mutate.py" system-pane-height "$sandbox"; then
  stop_shell
  start_shell "$sandbox/tree-system-pane-height" "$sandbox/qs-system-pane-height.log" || fail "the pane-height control shell starts"
  expect_poll "control: the pane-height shell knows vgs.system" True plugin_enabled vgs.system
  expect "control: the pane-height shell opens Pane Net" ok ipc shell summon window vgs.system '{"pane":"acme.pane-net"}'
  expect_poll "control: the pane-height shell mounts Pane Net" '["acme.pane-net"]' window_panes
  control_fit="$(sys_pane_fits acme.pane-net)" || control_fit="unreadable"
  expect "control: a holder handed no pane height cuts the tall section to the room" True python3 -c 'import sys; print(sys.argv[1].startswith("height="))' "$control_fit"
  stop_shell
  start_shell "$repo" "$sandbox/qs-restored-system.log" || fail "the shell starts again after the pane-height control"
else
  fail "the pane-height control could not prepare its copy"
fi
expect_poll "the restored shell knows vgs.system" True plugin_enabled vgs.system

# Control: the same mounted fixture and reader, with the host's footer
# export removed. The bar cannot reach the holder's footer.
if copy_tree system-pane-footer \
  && python3 -B "$repo/scripts/smoke/mutate.py" system-pane-footer "$sandbox"; then
  stop_shell
  start_shell "$sandbox/tree-system-pane-footer" "$sandbox/qs-system-pane-footer.log" || fail "the footer control shell starts"
  expect_poll "control: the footer shell knows vgs.system" True plugin_enabled vgs.system
  expect "control: the footer shell opens Pane" ok ipc shell summon window vgs.system '{"pane":"acme.pane"}'
  expect_poll "control: the footer shell mounts Pane" '["acme.pane"]' window_panes
  expect "control: the mounted fixture stages a change" ok ipc smoke invokeInstance window acme.pane stageChange ''
  expect_poll "control: removing the host export makes the parent reader see no bar" absent sys_footer_state
  stop_shell
  start_shell "$repo" "$sandbox/qs-restored-system-footer.log" || fail "the shell starts again after the footer control"
else
  fail "the footer control could not prepare its copy"
fi
expect_poll "the footer-restored shell knows vgs.system" True plugin_enabled vgs.system
expect "the restored shell opens Pane Net" ok ipc shell summon window vgs.system '{"pane":"acme.pane-net"}'
geometry expect_poll "the restored shell grows the page to the tall section" fits sys_pane_fits acme.pane-net
expect "hiding the System window after the controls is allowed" ok ipc shell hide window vgs.system
expect_poll "the System window is gone after the controls" 0 window_count "System Settings"

sys_restore_config
rm -rf -- "${home:?}/.config/vgshell/plugins/acme.pane" "${home:?}/.config/vgshell/plugins/acme.pane-alt" "${home:?}/.config/vgshell/plugins/acme.pane-net" "${home:?}/.config/vgshell/plugins/acme.pane-off"
sys_restore_shim
rm -rf -- "${home:?}/.config/vgshell/plugins/vgs.system" "${home:?}/.config/vgshell/plugins/vgs.packages"
rescan "rescan after removing the System fixtures answers ok"
expect_poll "the System fixtures are gone after restore" absent plugin_enabled acme.pane
expect_poll "vgs.system is enabled again as the row found it" "$sys_was" plugin_enabled vgs.system
expect_poll "each shipped section the row set aside is enabled again" "$sys_aside" shipped_panes_enabled

# Every shipped pane stays enabled while the holder visits each section.
# The fixture checks above exercise the host contract; this reads the
# assembled product. A disabled section and a closed window are the
# controls of the listing and mounted-content readers respectively.
if devices_ready system-window; then
  sys_family="$(python3 - "$repo/shell/plugins" <<'PY'
import glob, json, os, sys
ids = sorted(doc["id"] for path in glob.glob(os.path.join(sys.argv[1], "*", "manifest.json")) for doc in [json.load(open(path))] if "pane" in doc["kinds"])
required = {"vgs.sound", "vgs.displays", "vgs.bluetooth", "vgs.network", "vgs.tailscale", "vgs.vpn", "vgs.mouse", "vgs.keyboard"}
assert required <= set(ids), "shipped System sections are missing"
assert "vgs.system" not in ids, "the holder is not a section"
print(json.dumps(ids))
PY
  )" || { fail "the shipped System section inventory is incomplete"; return 1; }
  for id in $(python3 -c 'import json,sys; print(" ".join(json.loads(sys.argv[1])))' "$sys_family"); do
    expect "enabling the shipped section $id for integration is allowed" ok ipc shell setPluginEnabled "$id" true
  done
  expect "enabling the assembled System holder is allowed" ok ipc shell setPluginEnabled vgs.system true
  sys_family_list() {
    sys_read panes | py_reply 'import json,sys; print(json.dumps(sorted(p["id"] for p in json.load(sys.stdin))))'
  }
  sys_family_complete() { local listed; listed="$(sys_family_list)" || return 1; [[ $listed == "$sys_family" ]] && echo True || echo False; }
  sys_section_drawn() {
    local panes rows
    panes="$(window_panes)" && rows="$(ipc smoke descendantGeometry window "$1")" || return 1
    [[ $rows == \[* ]] || { echo False; return; }
    py_reply 'import json,sys
rows=json.load(sys.stdin)
panes=json.loads(sys.argv[1])
def shown(i):
    while i != -1:
        if not rows[i]["visible"]: return False
        i=rows[i]["parent"]
    return True
drawn=isinstance(rows,list) and len(rows)>1 and any(shown(i) and r["box"][2]>0 and r["box"][3]>0 for i,r in enumerate(rows) if i>0)
print(panes == [sys.argv[2]] and drawn)' "$panes" "$1" <<<"$rows"
  }
  for id in $(python3 -c 'import json,sys; print(" ".join(json.loads(sys.argv[1])))' "$sys_family"); do
    expect "the assembled System window opens $id" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "every shipped section is listed while $id is open" "$sys_family" sys_family_list
    expect_poll "$id mounts alone and has visible content with every section enabled" True sys_section_drawn "$id"
    expect "the assembled System window has no section notice for $id" '""' sys_read notice
  done
  expect "control: disabling Sound in the assembled System is allowed" ok ipc shell setPluginEnabled vgs.sound false
  expect_poll "control: the inventory reader rejects a missing Sound section" False sys_family_complete
  expect "Sound returns to the assembled System" ok ipc shell setPluginEnabled vgs.sound true
  expect_poll "the full shipped section inventory returns" "$sys_family" sys_family_list
  expect "closing the assembled System window is allowed" ok ipc shell hide window vgs.system
  expect_poll "closing the assembled System drops every pane" '[]' window_panes
  expect "control: the content reader rejects a closed System window" False sys_section_drawn vgs.vpn
  check_unexpected_log "the assembled System window's instance log" "$instance_log"
  sys_restore_config
  expect_poll "the shipped section enablement is restored after integration" "$sys_aside" shipped_panes_enabled
  expect_poll "the System holder enablement is restored after integration" "$sys_was" plugin_enabled vgs.system
fi
smoke_row_abandon=()
