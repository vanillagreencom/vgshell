# The Settings plugin, vgs.settings, the plugin manager's user interface.
# Always on, it binds SUPER+PERIOD and refuses every disable; shown here, its
# plug sits last in every bar and opens a Hyprland window centred across
# its monitor with its top at the pinned top, growing for its titled
# content up to the cap, and `size.window.width` wide or clamped on a
# narrower monitor, which takes the keyboard. The pointer shows the hand over the
# list's controls, the I-beam over its search field and the arrow over its
# heading. The window lists every plugin, itself included, and opens a page
# per plugin whose settings, keys and enablement it writes through the
# manager capability; the title's menu jumps between pages, the back button
# and Escape return, a deep link opens one page, and the page's scroll bar
# drags. An installed plugin's Update and Remove buttons, on its Details
# page, where the keyboard's Right on the tab strip and a click on its tab
# lead, the list's Add
# plugin button and a missing requirement's Install button each open the
# manager's core floating TUI for that plugin, read back from the stand-in
# terminal's recorded argv, which runs none of them, and the window stays
# open behind the terminal, which Hyprland focuses; a bundled plugin's
# page draws neither button, and each requirement row reads back with its
# state and purpose. rows/settings.sh continues with the same window and
# takes the plug off the bar again.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: config/shell.json shell/Hosts/AppWindow.qml -- a startup file the row observes
# loads: scripts/smoke/fixtures/FixtureBar.qml scripts/smoke/fixtures/plugins/fixed-builtin/FixedItem.qml -- copy_fixed_builtin_tree supplies the fixed bar and its member
set -euo pipefail
leak_plugin_setup acme.probe true acme.bare true || { fail "manager: fixture precondition failed"; return 1; }
expect_poll "the shared fixture is built before its dependent reads" True record_exists acme.probe
# rows/status.sh removes a monitor just before this row, and its bar's
# layer can outlive the removal, so the reading waits for the settled set.
geometry read_bar_settled "the bar set has settled before the row reads the bar's reserved height"
# Controls for that reading: the live replies with one defect planted on
# the first monitor each, which bar_settled_judge must refuse. `second-bar`
# is the removed monitor's bar still standing there, its layer twice and
# the bar's height reserved twice; `no-reserve` is its bar with no space
# reserved yet.
planted_batch() { # DEFECT
  hypr --batch 'j/monitors; j/layers' | py_reply '
import copy, json, sys
text = sys.stdin.read()
decoder, at, parts = json.JSONDecoder(), 0, []
while len(parts) < 2:
    while text[at].isspace(): at += 1
    part, at = decoder.raw_decode(text, at)
    parts.append(part)
monitors, layers = parts
m = monitors[0]
if sys.argv[1] == "second-bar":
    for level in layers[m["name"]]["levels"].values():
        level.extend([copy.deepcopy(l) for l in level if l["namespace"] == "vgs:bar" and l["pid"] != -1])
    m["reserved"][1] *= 2
else:
    m["reserved"][1] = 0
print(json.dumps(monitors))
print(json.dumps(layers))' "$1"
}
monitor_names="$(hypr -j monitors | py_reply 'import json,sys; print(",".join(sorted(m["name"] for m in json.load(sys.stdin))))')"
expect "control: the removed monitor's bar still standing leaves the bar set unsettled" "unsettled $(first_name).bars=2" bar_settled_judge "$(bar_screens)" < <(planted_batch second-bar)
expect "control: a bar the core holds for a screen Hyprland dropped leaves the bar set unsettled" "unsettled built=$monitor_names,ZZ-GONE monitors=$monitor_names" bar_settled_judge "$(bar_screens) ZZ-GONE" < <(hypr --batch 'j/monitors; j/layers')
expect "control: a bar with no reserved space leaves the bar set unsettled" "unsettled reserved=0" bar_settled_judge "$(bar_screens)" < <(planted_batch no-reserve)

# settings_geometry: the Settings window's descendant geometry, written to
# a file whose path it prints. With every plugin listed the reply is past
# the kernel's limit for one argument, so a reader takes it as a file.
settings_geometry() {
  ipc smoke descendantGeometry window vgs.settings >"$sandbox/rows/manager.settings-geometry.json" || return
  printf '%s\n' "$sandbox/rows/manager.settings-geometry.json"
}
settings_rows() { ipc smoke readInstance window vgs.settings plugins; }
settings_page() { ipc smoke readInstance window vgs.settings page; }
settings_open() { [[ $(ipc smoke instanceGeometry window vgs.settings) != absent ]] && echo open || echo closed; }
settings_layer() { one_window Plugins; }
settings_click() { click_in window:Plugins window vgs.settings "$1" "$2"; }
user_file="$home/.config/vgshell/shell.json"
# The key the user file gives vgs.settings' shortcut: its value as JSON, or
# `absent` when the row holds no entry.
user_key() { python3 -c 'import json,sys; rows=[r for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"] == "vgs.settings"]; k=rows[0].get("keys", {}) if rows else {}; print(json.dumps(k["toggle"]) if "toggle" in k else "absent")' "$user_file"; }
# The binds Hyprland holds for the Settings shortcut, as [modmask, key].
settings_binds() { hypr -j binds | py_reply 'import json,sys; print(json.dumps(sorted([b["modmask"], b["key"]] for b in json.load(sys.stdin) if b["description"] == "vgs.settings:toggle" and b.get("submap", "") in ("", "default"))))'; }
# window_fits MONITOR [MODE]: [] when the Settings window on MONITOR is
# min(size.window.width, the monitor's width less the edges Hyprland
# reserves and size.window.gutter a side) wide, as tall as its titled Pane
# content up to the cap, `size.window.tallHeightShare` of the monitor's
# height or the room from the pinned top to the monitor's bottom less the
# reserved bottom and the gutter when that is less, centred across the
# monitor and with its top at `size.window.topShare` of the monitor's
# height, each rounded half up as the window rule's `rint` rounds it,
# within one pixel; else the misfits. The monitor and the clients come
# from one batched request, which the compositor answers from one state.
# Given MODE, the mode a row holds, a monitor at another mode reads
# ["mode=<WxH> want=<MODE>"] and no window is measured against it.
window_fits() {
  local width share top gutter panes
  width="$(ipc smoke themeValue size.window.width)" || return
  share="$(ipc smoke themeValue size.window.tallHeightShare)" || return
  top="$(ipc smoke themeValue size.window.topShare)" || return
  gutter="$(ipc smoke themeValue size.window.gutter)" || return
  panes="$(ipc smoke titledPaneContent window vgs.settings)" || return
  hypr --batch 'j/monitors; j/clients' | py_reply '
import json, math, sys
text = sys.stdin.read()
decoder, at, parts = json.JSONDecoder(), 0, []
while len(parts) < 2:
    while text[at].isspace(): at += 1
    part, at = decoder.raw_decode(text, at)
    parts.append(part)
monitors, clients = parts
name, held, klass, (width, share, top_share, gutter) = sys.argv[1], sys.argv[2], sys.argv[3], (json.loads(a) for a in sys.argv[4:8])
panes = json.loads(sys.argv[8])
requests = [p["requestedHeight"] for p in panes if p["container"] == "window"]
if not requests:
    print(json.dumps(["titled window Pane absent"])); sys.exit()
mon = [m for m in monitors if m["name"] == name]
if len(mon) != 1:
    print(json.dumps(["monitor=%s absent" % name])); sys.exit()
m = mon[0]
mode = "%dx%d" % (m["width"], m["height"])
if held and mode != held:
    print(json.dumps(["mode=%s want=%s" % (mode, held)])); sys.exit()
mw, mh = m["width"] / m["scale"], m["height"] / m["scale"]
boxes = [c["at"] + c["size"] for c in clients if c["class"] == klass and c["title"] == "Plugins" and c["mapped"] and c["monitor"] == m["id"]]
if len(boxes) != 1:
    print(json.dumps(["windows=%d" % len(boxes)])); sys.exit()
x, y, w, h = boxes[0]
rl, rt, rr, rb = m["reserved"]
top = math.floor(top_share * mh + 0.5)
want_w = math.floor(min(width, mw - rl - rr - 2 * gutter))
want_h = min(math.floor(min(share * mh, mh - rb - gutter - top)), math.ceil(max(requests)))
out = []
for key, got, want in (("w", w, want_w), ("h", h, want_h), ("x", x, m["x"] + math.floor((mw - want_w) / 2 + 0.5)), ("y", y, m["y"] + top)):
    if abs(got - want) > 1: out.append("%s=%s want=%s" % (key, got, want))
print(json.dumps(out))' "$1" "${2:-}" "$shell_class" "$width" "$share" "$top" "$gutter" "$panes"
}
first_monitor() { hypr -j monitors | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["name"])'; }

# Plugins is always on: the service holds its shortcut and IPC target
# from the start and the Hyprland layer binds SUPER+PERIOD. The harness keeps
# its plug off the bar; shown, it joins every bar's right section last.
expect_poll "listPlugins reads the Settings plugin enabled" True plugin_enabled vgs.settings
# Build records retain creation order; the plug is last in the drawn bar
# when its right edge reaches the bar's right padding on every screen.
gear_placed() {
  local keys key gear bar padding rows=""
  keys="$(ipc shell built | py_reply 'import json,sys; print("\n".join(k for k in json.load(sys.stdin) if k.startswith("bar:")))')" || return
  padding="$(ipc smoke themeValue bar.padding)" || return
  for key in $keys; do
    gear="$(ipc smoke instanceGeometry "$key" vgs.settings)" || return
    bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" || return
    [[ $gear == \[* && $bar == \[* ]] || { echo False; return; }
    rows+="[$gear,$bar]"$'\n'
  done
  py_reply 'import json,sys; rows=[json.loads(line) for line in sys.stdin if line.strip()]; padding=float(sys.argv[1]); print(bool(rows) and all(g[2]>0 and abs(g[0]+g[2]+padding-b[0]-b[2])<=1 for g,b in rows))' "$padding" <<<"$rows"
}
gear_gone() { bar_widget_ids | py_reply 'import json,sys; print(all("vgs.settings" not in ids for ids in json.load(sys.stdin)))'; }
expect "the harness starts with the plug off every bar" True gear_gone
expect "showing the Settings plug in the bar is allowed" ok ipc shell setPluginPlaced vgs.settings true
geometry expect_poll "showing places the plug last in every bar" True gear_placed
settings_lent() { ipc shell lent | py_reply 'import json,sys; d=json.load(sys.stdin); print("vgs.settings:toggle" in d["shortcuts"] and "vgs.settings" in d["ipcTargets"])'; }
expect_poll "the Settings service registered its shortcut and IPC target" True settings_lent
expect_poll "the Hyprland layer binds SUPER+PERIOD to the Settings shortcut" '[[64, "PERIOD"]]' settings_binds
# The gear draws like the other bar icons: its button and its icon on the
# bar's vertical centre, within one pixel.
gear_centred() {
  local key bar_box gear
  key="$(bar_key)" || return
  bar_box="$(ipc smoke instanceGeometry "$key" vgs.bar)" || return
  gear="$(ipc smoke descendantGeometry "$key" vgs.settings)" || return
  py_dumps "$bar_box" "$gear" <<'PY'
import json, sys
bar, rows = (json.loads(a) for a in sys.argv[1:])
centre = bar[1] + bar[3] / 2
out = []
for kind in ("BarItem", "Icon"):
    found = [r for r in rows if r["type"] == kind]
    if len(found) != 1: out.append("%s=%d" % (kind, len(found)))
    for r in found:
        mid = r["box"][1] + r["box"][3] / 2
        if abs(mid - centre) > 1: out.append("%s.y=%.2f want=%.2f" % (kind, mid, centre))
print(json.dumps(out))
PY
}
geometry expect_poll "the gear and its icon sit on the bar's vertical centre" '[]' gear_centred

# The gear opens the window on its bar's monitor, the focused one, centred
# across it at the pinned top, and the window takes the keyboard: typed letters reach
# its search field.
click_centre "$(bar_key)" vgs.settings || fail "the click on the gear failed"
expect_poll "the gear opens the Settings window" open settings_open
expect_poll "the Settings window is one window" 1 window_count Plugins
main_monitor="$(first_monitor)" || fail "the first monitor's name is unreadable"
geometry expect_poll "the window is the token width, grows for its titled content up to the cap, centred across at the pinned top" '[]' window_fits "$main_monitor"
expect_poll "the window takes the keyboard when it opens" true ipc smoke activeFocusIn window vgs.settings
# itemTexts returns an empty list for each hidden row.
listed_names() { ipc smoke itemTexts window vgs.settings NavigationRow | py_reply 'import json,sys; print(json.dumps([t[0] for t in json.load(sys.stdin) if t]))'; }
type_keys probe || fail "typing into the Settings search failed"
expect_poll "typing filters the list to the matching plugin" '["Probe"]' listed_names
type_keys -k BackSpace -k BackSpace -k BackSpace -k BackSpace -k BackSpace || fail "clearing the Settings search failed"
list_complete() {
  local plugins
  plugins="$(ipc shell listPlugins | py_reply 'import json,sys; print(len(json.load(sys.stdin)["plugins"]))')" && [[ $plugins =~ ^[0-9]+$ ]] || { echo "$plugins"; return 1; }
  listed_names | py_reply 'import json,sys; print(len(json.load(sys.stdin)) == int(sys.argv[1]))' "$plugins"
}
expect_poll "the cleared search lists every plugin again" True list_complete

# Keyboard-only path: printable text reaches the search field from the
# list page, Return opens the highlighted plugin, the back button takes the
# keyboard focus, and Escape returns to the list. A query with no row is
# the control: Return must not open a page.
type_keys probe || fail "typing the keyboard path filter failed"
expect_poll "the keyboard path filters to the probe plugin" '["Probe"]' listed_names
type_keys -k Return || fail "Return on the filtered Settings list failed"
expect_poll "Return opens the highlighted plugin page" '"acme.probe"' settings_page
expect_poll "Back takes the keyboard without a ring after search and Return" '["IconButton","Back to the plugin list",true,false,true]' ipc smoke focused window vgs.settings
manager_tab_after_back() {
  ipc smoke focused window vgs.settings | py_reply 'import json,sys
row = json.load(sys.stdin)
print(isinstance(row, list) and len(row) == 5 and row[1] != "Back to the plugin list" and row[2:] == [True, True, True])'
}
type_keys -k Tab || fail "Tab from the page back button failed"
expect_poll "Tab moves on from Back and shows the next control's ring" True manager_tab_after_back
type_keys -M shift -k Tab -m shift || fail "Shift+Tab to the page back button failed"
expect_poll "Shift+Tab gives Back its ring" '["IconButton","Back to the plugin list",true,true,true]' ipc smoke focused window vgs.settings
type_keys -k Escape || fail "Escape from the keyboard-opened page failed"
expect_poll "Escape returns from the keyboard-opened page" '""' settings_page
type_keys -k BackSpace -k BackSpace -k BackSpace -k BackSpace -k BackSpace || fail "clearing the keyboard path filter failed"
type_keys zzzzz -k Return || fail "typing the empty keyboard path control failed"
expect_poll "the empty Settings search has no listed rows" '[]' listed_names
expect "control: Return on an empty Settings result opens no page" '""' settings_page
type_keys -k BackSpace -k BackSpace -k BackSpace -k BackSpace -k BackSpace || fail "clearing the empty keyboard path control failed"
# The list page: the content box's left and right insets match
# `inset.window`; every row spans that content box, and the search field
# stops at its token maximum; the scroll bar is in the right inset; the placeholder and
# typed text are vertically centred; and each row's lines centre on its
# icon. Unit mutations in tst_pane, tst_scroll, tst_textfield and
# tst_layout are the controls for these geometry rules. `[]` is the pass.
list_alignment() {
  local rows pad inset maximum gap
  rows="$(settings_geometry)" || return
  pad="$(ipc smoke themeValue row.paddingX)" || return
  inset="$(ipc smoke themeValue inset.window)" || return
  maximum="$(ipc smoke themeValue control.maxWidth)" || return
  gap="$(ipc smoke themeValue textField.gap)" || return
  python3 - "$rows" "$pad" "$inset" "$maximum" "$gap" <<'PY'
import json, sys
sys.argv[1] = open(sys.argv[1]).read()
rows, pad, inset, maximum, gap = (json.loads(a) for a in sys.argv[1:])
out = []
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
def visible(j):
    while j != -1:
        if not rows[j].get("visible", True): return False
        j = rows[j]["parent"]
    return True
def right(r): return r["box"][0] + r["box"][2]
def mid_y(r): return r["box"][1] + r["box"][3] / 2
def check(name, got, want):
    if abs(got - want) > 1: out.append("%s=%.2f want=%.2f" % (name, got, want))
page = [i for i, r in enumerate(rows) if r["type"] == "ListPage"]
if len(page) != 1: print(json.dumps(["pages=%d" % len(page)])); sys.exit()
under = lambda kind: [i for i, r in enumerate(rows) if r["type"] == kind and inside(i, page[0])]
search, areas, items = under("TextField"), under("ScrollArea"), under("NavigationRow")
heading = [i for i, r in enumerate(rows) if r["displayedOwner"] and r.get("role") == "windowTitle" and inside(i, page[0]) and visible(i)]
if len(search) != 1 or len(areas) != 1 or len(heading) != 1 or len(items) < 3:
    print(json.dumps(["search=%d areas=%d heading=%d items=%d" % (len(search), len(areas), len(heading), len(items))])); sys.exit()
edge_l, edge_r = rows[page[0]]["box"][0] + inset, right(rows[areas[0]]) - inset
check("content.rightInset", right(rows[page[0]]) - edge_r, inset)
check("search.width", rows[search[0]]["box"][2], edge_r - edge_l)
check("heading.x", rows[heading[0]]["box"][0], edge_l)
placeholders = [j for j, r in enumerate(rows) if r["displayedOwner"] and r["words"] == "Search plugins" and inside(j, search[0])]
if len(placeholders) != 1: out.append("placeholder=%d" % len(placeholders))
else:
    check("search.placeholder.y", mid_y(rows[placeholders[0]]), mid_y(rows[search[0]]))
    icons = [j for j, r in enumerate(rows) if r["type"] == "Icon" and inside(j, search[0]) and visible(j)]
    if len(icons) != 1: out.append("search.icons=%d" % len(icons))
    else:
        check("search.icon.x", rows[icons[0]]["box"][0], edge_l)
        check("search.placeholder.x", rows[placeholders[0]]["box"][0], right(rows[icons[0]]) + gap)
        if rows[search[0]]["box"][0] < rows[page[0]]["box"][0] - 1 or rows[search[0]]["box"][0] > edge_l + 1 or right(rows[search[0]]) > edge_r + 1:
            out.append("search.hitBounds")
for n, i in enumerate(items):
    item = rows[i]
    check("item%d.left" % n, item["box"][0], edge_l)
    check("item%d.right" % n, right(item), edge_r)
    icons = [j for j, r in enumerate(rows) if r["type"] == "Icon" and inside(j, i) and rows[r["parent"]]["parent"] == i]
    lines = [j for j, r in enumerate(rows) if r["displayedOwner"] and r.get("role") in ("item", "itemHint") and inside(j, i) and r["box"][3] > 0]
    if len(icons) != 1 or not lines: out.append("item%d icons=%d lines=%d" % (n, len(icons), len(lines))); continue
    icon = rows[icons[0]]
    check("item%d.icon.x" % n, icon["box"][0], edge_l + pad)
    check("item%d.icon.y" % n, mid_y(icon), mid_y(item))
    top = min(rows[j]["box"][1] for j in lines)
    bottom = max(rows[j]["box"][1] + rows[j]["box"][3] for j in lines)
    check("item%d.lines.y" % n, (top + bottom) / 2, mid_y(icon))
print(json.dumps(out))
PY
}
geometry expect_poll "the list's heading and rows share its edges, its search fills the available width, each row's lines on its icon" '[]' list_alignment
page_header_height() {
  local rows
  rows="$(settings_geometry)" || return
  python3 - "$rows" "$1" <<'PY'
import json, sys
sys.argv[1] = open(sys.argv[1]).read()
rows, page_type = json.loads(sys.argv[1]), sys.argv[2]
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
pages = [i for i, r in enumerate(rows) if r["type"] == page_type and r["box"][2] > 0 and r["box"][3] > 0]
if len(pages) != 1:
    print("pages=%d" % len(pages)); sys.exit()
headers = [rows[i] for i, r in enumerate(rows) if r["type"] == "PageHeader" and inside(i, pages[0]) and r["box"][2] > 0 and r["box"][3] > 0]
print(json.dumps(headers[0]["box"][3]) if len(headers) == 1 else "headers=%d" % len(headers))
PY
}
list_header_height="$(page_header_height ListPage)" || fail "the list page header row is unreadable"
[[ $list_header_height != *=* ]] || fail "the list page header row is unreadable: $list_header_height"
# The keyboard reaches the shown page alone: twelve steps of Tab and of
# Shift+Tab from the focused item stay on it, and a real Tab moves focus on
# it; the page slid out is hidden, not merely offscreen.
focus_pages() { ipc smoke focusChain window vgs.settings "$1" | py_reply 'import json,sys; t=sys.stdin.read(); print(json.dumps(sorted(set(json.loads(t)))) if t.startswith("[") else t.strip())'; }
expect_poll "Tab from the search field stays on the list" '["ListPage"]' focus_pages 12
expect_poll "Shift+Tab from the search field stays on the list" '["ListPage"]' focus_pages -12

# The list: one row per discovered plugin, the Settings plugin itself
# included, with its icon, source, capabilities, keys and errors.
rows_match() {
  local enabled
  enabled="$(ipc shell listPlugins | py_reply 'import json,sys; print(json.dumps({p["id"]: p["enabled"] for p in json.load(sys.stdin)["plugins"]}))')" && [[ $enabled == \{* ]] || { echo "$enabled"; return 1; }
  settings_rows | py_reply 'import json,sys; enabled, rows = json.loads(sys.argv[1]), json.load(sys.stdin); print(sorted(enabled) == [r["id"] for r in rows] and all(r["enabled"] == enabled[r["id"]] for r in rows))' "$enabled"
}
expect "the window lists every plugin listPlugins lists, with its state" True rows_match
row_of() { settings_rows | py_reply 'import json,sys; r=[r for r in json.load(sys.stdin) if r["id"] == sys.argv[1]][0]; print(json.dumps([r[k] for k in sys.argv[2:]]))' "$@"; }
settings_self_listing() { row_of vgs.settings icon source capabilities binds errors | py_reply 'import json,sys; icon, source, capabilities, binds, errors = json.load(sys.stdin); print(json.dumps([icon, source, capabilities, [{k: b[k] for k in ("shortcut", "key", "keys", "default")} for b in binds], errors]))'; }
expect "the Settings plugin lists itself, bundled, with its icon, capabilities and key" '["plug", "bundled", ["ipc", "manager", "run", "screens", "shortcut", "surfaces", "tui"], [{"shortcut": "toggle", "key": "SUPER+PERIOD", "keys": ["SUPER+PERIOD"], "default": "SUPER+PERIOD"}], []]' settings_self_listing
expect "an installed fixture is listed as installed with its manifest icon" '["Probe", "flask-conical", "installed", "acme"]' row_of acme.probe name icon source author
expect "a plugin without a manifest icon is listed with the package icon" '["package"]' row_of acme.bare icon
expect "a manager row carries each requirement with its state and placement" '[[{"name": "sh", "title": "sh", "bus": null, "packages": {"pacman": "bash"}, "optional": false, "purpose": "A command every sandbox has", "floor": null, "onRequest": false, "drmDriver": null, "requestOnly": false, "setting": "", "group": "", "state": "present", "badge": {"text": "Installed", "tone": "success"}}, {"name": "vgs-smoke-absent", "title": "vgs-smoke-absent", "bus": null, "packages": {}, "optional": true, "purpose": "A command no sandbox has", "floor": null, "onRequest": false, "drmDriver": null, "requestOnly": false, "setting": "", "group": "", "state": "missing", "badge": {"text": "Optional", "tone": "info"}}]]' row_of acme.bare requirements

# The cursor over the list: the hand over each control that takes a click,
# the Add plugin button, a row, the switch in it and its chevron, which
# the row's click owns; the I-beam over the search field and the arrow over
# the heading, the controls that read no hand. Each shape differs from the
# reading before it, so each is a request the shell sent.
settings_box() { ipc smoke windowGeometry window vgs.settings "$1" "$2"; }
probe_row_box() { ipc smoke scopedWindowGeometry window vgs.settings NavigationRow Probe "$1" "$2"; }
expect_cursor "the search field shows the I-beam" text window:Plugins "$(settings_box TextField "")"
expect_cursor "Add plugin shows the hand" pointer window:Plugins "$(settings_box Button "Add plugin")"
expect_cursor "the list's heading shows the arrow" default window:Plugins "$(settings_box DisplayedText Plugins)"
expect_cursor "a plugin's row shows the hand" pointer window:Plugins "$(settings_box NavigationRow Probe)"
expect_cursor "the search field shows the I-beam again" text window:Plugins "$(settings_box TextField "")"
expect_cursor "the row's switch shows the hand" pointer window:Plugins "$(probe_row_box Switch "")"
expect_cursor "the heading shows the arrow again" default window:Plugins "$(settings_box DisplayedText Plugins)"
expect_cursor "the row's chevron shows the hand" pointer window:Plugins "$(probe_row_box Icon chevron-right)"

# A page: a click on a row opens it, drawn from the manifest alone; its
# schema's groups are its sections, in manifest order after the entries
# without one, and a bounded number is a slider. The list can still move
# under a slow run, so the click waits for the Probe row itself to report
# the pointer at a box that holds still (click_item).
click_item window:Plugins window vgs.settings NavigationRow Probe || fail "the click on the fixture's row failed"
expect_poll "a click on a row opens that plugin's page" '"acme.probe"' settings_page
expect_poll "Tab from the pushed page stays on it" '["PluginPage"]' focus_pages 12
expect_poll "Shift+Tab from the pushed page stays on it" '["PluginPage"]' focus_pages -12
type_keys -k Tab || fail "sending Tab to the page failed"
expect_poll "a real Tab keeps the focus on the page" '["PluginPage"]' focus_pages 0
header_height_pair() {
  local page_height
  page_height="$(page_header_height PluginPage)" || return
  python3 - "$1" "$page_height" <<'PY'
import json, sys
print(json.dumps([json.loads(sys.argv[1]), json.loads(sys.argv[2])]))
PY
}
geometry expect_poll "the list page and plugin page header rows share one measured height" "[$list_header_height, $list_header_height]" header_height_pair "$list_header_height"
section_names() { ipc smoke itemTexts window vgs.settings SectionHeader | py_reply 'import json,sys; print(json.dumps([t[0] for t in json.load(sys.stdin) if t]))'; }
expect_poll "the page heads each named schema group and leaves ungrouped fields unheaded" '["Layout", "Behaviour", "Look"]' section_names
page_fields() { ipc smoke drawnFields window vgs.settings | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["acme.probe"], sum(v for k, v in d.items() if k != "acme.probe")]))'; }
expect_poll "the page draws one field per schema entry and no other plugin's" '[9, 0]' page_fields
sliders() { ipc smoke descendantGeometry window vgs.settings | py_reply 'import json,sys; rows=json.load(sys.stdin)
def shown(i):
    while i != -1:
        if not rows[i].get("visible", True): return False
        i = rows[i]["parent"]
    return True
print(sum(1 for i,r in enumerate(rows) if r["type"] == "Slider" and shown(i)))'; }
expect "the two bounded numbers draw sliders" 2 sliders
# page_alignment SETTINGS KEYS: [] when the shown page draws SETTINGS
# setting fields and KEYS key rows and every inline field it shows
# leaves equal insets around the content box, starts a field label on its
# left edge, ends its
# control on the right, gives each list and text field the one column
# `field.maxWidth` wide, puts
# section headers on the content edge and leaves the scroll bar inside
# the whole column's right inset. Unit mutations in tst_pane, tst_scroll
# and tst_spacing are the controls for these geometry rules. `[]` is the pass.
page_alignment() {
  local rows label_gap inset ring_width ring_offset max_width extra
  rows="$(settings_geometry)" || return
  label_gap="$(ipc smoke themeValue field.labelGap)" || return
  inset="$(ipc smoke themeValue inset.window)" || return
  extra="$(ipc smoke themeValue settingsPage.sideExtra)" || return
  inset=$((inset + extra))
  ring_width="$(ipc smoke themeValue focusRing.width)" || return
  ring_offset="$(ipc smoke themeValue focusRing.offset)" || return
  max_width="$(ipc smoke themeValue field.maxWidth)" || return
  ring=$((ring_width + ring_offset))
  python3 - "$rows" "$label_gap" "$inset" "$1" "$2" "$ring" "$max_width" "${3:-}" <<'PY'
import json, sys
sys.argv[1] = open(sys.argv[1]).read()
rows, label_gap, inset, want_settings, want_keys, ring, max_width = (json.loads(a) for a in sys.argv[1:8])
plant = sys.argv[8] == "plant"
out = []
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
def visible(j):
    while j != -1:
        if not rows[j].get("visible", True): return False
        j = rows[j]["parent"]
    return True
def right(r): return r["box"][0] + r["box"][2]
def first_centre(r): return r.get("firstLineCentre", r["box"][1] + r["box"][3] / 2)
def check(name, got, want):
    if abs(got - want) > 1: out.append("%s=%.2f want=%.2f" % (name, got, want))
def field_label(r):
    return r["semanticLabel"] and r.get("role") == "label"
def slider_label(j):
    r = rows[j]
    # Displayed owners exclude the help label's painted child.
    return r["displayedOwner"] and not r["semanticLabel"] and r.get("role") == "value"
page = [i for i, r in enumerate(rows) if r["type"] == "PluginPage"]
areas = [i for i, r in enumerate(rows) if r["type"] == "ScrollArea" and page and inside(i, page[0])]
if len(page) != 1 or len(areas) != 1:
    print(json.dumps(["pages=%d areas=%d" % (len(page), len(areas))])); sys.exit()
if plant:
    slider_planted = False
    select_planted = False
    for j, r in enumerate(rows):
        if r["type"] == "Slider" and inside(j, page[0]) and not slider_planted:
            labels_after = [q for q, row in enumerate(rows) if slider_label(q) and row["box"][0] > right(r) and inside(q, page[0]) and visible(q)]
            if labels_after:
                rows[labels_after[0]] = dict(rows[labels_after[0]], box=[right(r) + label_gap - 8] + rows[labels_after[0]]["box"][1:])
                slider_planted = True
        if r["type"] == "Select" and inside(j, page[0]) and not select_planted:
            rows[j] = dict(r, box=r["box"][:2] + [r["box"][2] + 8, r["box"][3]])
            select_planted = True
    # A control slot moved under its label leaves the label with no control;
    # the field moved holds neither control planted above.
    first = next(i for i, r in enumerate(rows) if r["type"] in ("BindField", "Field", "KeyField") and inside(i, page[0]) and visible(i) and not any(c["type"] in ("Slider", "Select") and inside(j, i) for j, c in enumerate(rows)))
    line = next(j for j, r in enumerate(rows) if r.get("name") == "fieldRow" and r["parent"] == first)
    label_box = next(r["box"] for r in rows if r["parent"] == line and field_label(r))
    for j, r in enumerate(rows):
        if r["parent"] == line and r["type"] == "QQuickItem":
            rows[j] = dict(r, box=[r["box"][0], label_box[1] + label_box[3] + 1] + r["box"][2:])
area = rows[areas[0]]
column_right = right(area) - inset
# Pane's viewport starts a focus ring's room left of the content edge.
content_left = area["box"][0] + ring
row_left, row_right = content_left, column_right
check("content.leftInset", content_left - rows[page[0]]["box"][0], inset)
check("content.rightInset", right(rows[page[0]]) - column_right, inset)
headers = [i for i, r in enumerate(rows) if r["type"] == "SectionHeader" and inside(i, page[0])]
for n, i in enumerate(headers):
    labels = [j for j, r in enumerate(rows) if r["semanticLabel"] and r["parent"] == i and r.get("role") == "eyebrow"]
    if len(labels) != 1: out.append("section%d labels=%d" % (n, len(labels))); continue
    check("section%d.x" % n, rows[labels[0]]["box"][0], content_left)
setting_roots = [i for i, r in enumerate(rows) if r["type"] == "SettingField" and inside(i, page[0]) and visible(i)]
key_roots = [i for i, r in enumerate(rows) if r["type"] == "KeyField" and inside(i, page[0]) and visible(i)]
fields = [i for i, r in enumerate(rows) if r["type"] in ("BindField", "Field", "KeyField") and inside(i, page[0]) and visible(i)]
counts = [len(setting_roots), len(key_roots)]
if counts != [want_settings, want_keys]: out.append("settings,keys=%s want=%s" % (counts, [want_settings, want_keys]))
for n, i in enumerate(fields):
    name = "%s%d" % (rows[i]["type"], n)
    left = rows[i]["box"][0]
    lines = [j for j, r in enumerate(rows) if r.get("name") == "fieldRow" and r["parent"] == i]
    if len(lines) != 1: out.append("%s rows=%d" % (name, len(lines))); continue
    labels = [j for j, r in enumerate(rows) if r["parent"] == lines[0] and field_label(r)]
    if len(labels) != 1: out.append("%s labels=%d" % (name, len(labels))); continue
    label = rows[labels[0]]
    # The control slot is the shown item the label sits beside; the row's
    # other items, such as the message's action, sit under the row box or
    # are hidden.
    slots = [j for j, r in enumerate(rows) if r["parent"] == lines[0] and r["type"] == "QQuickItem" and visible(j) and r["box"][1] < label["box"][1] + label["box"][3] and r["box"][1] + r["box"][3] > label["box"][1]]
    if len(slots) != 1: out.append("%s slots=%d" % (name, len(slots))); continue
    values = [r for r in rows if r["parent"] == slots[0]]
    if len(values) != 1: out.append("%s values=%d" % (name, len(values))); continue
    check(name + ".left", left, row_left)
    check(name + ".label.x", label["box"][0], row_left)
    check(name + ".control.right", right(values[0]), row_right)
    # A message stands under the label, and the two centre on the row as one.
    message = [r for j, r in enumerate(rows) if r["parent"] == lines[0] and r["type"] == "LinkText" and visible(j)]
    if label["words"] and not message: check(name + ".label.y", first_centre(label), first_centre(values[0]))
    for j, r in enumerate(rows):
        if r["type"] in ("TextField", "DraftField", "Select") and inside(j, i) and visible(j):
            check(name + "." + r["type"] + ".right", right(r), row_right)
            check(name + "." + r["type"] + ".width", r["box"][2], max_width)
        if r["type"] == "Slider" and inside(j, i):
            labels_after = [q for q, row in enumerate(rows) if slider_label(q) and row["box"][0] > right(r) and inside(q, i)]
            if labels_after: check(name + ".slider.gap", rows[labels_after[0]]["box"][0] - right(r), label_gap)
print(json.dumps(out))
PY
}
geometry expect_poll "the page's fields share one label edge, one right edge and one control column, each label on its control" '[]' page_alignment 9 0
page_alignment_planted() { page_alignment 9 0 plant | py_reply 'import json,sys; o=json.load(sys.stdin); print(any(".slider.gap=" in e for e in o) and any(".Select.right=" in e for e in o) and any(e.endswith(" slots=0") for e in o))'; }
expect "control: overlapping the slider value, stretching a Select and moving a control under its label are each refused" True page_alignment_planted

# This producer owns the long fixture that Settings also reads. Both pages
# get their length from its manifest, without capabilities or host data.
scroll_fixture="$home/.config/vgshell/plugins/acme.settings-scroll"
mkdir -- "$scroll_fixture"
cp -- "$repo/scripts/smoke/fixtures/plugins/acme.bare/Service.qml" "$scroll_fixture/Service.qml"
python3 - "$repo/scripts/smoke/fixtures/plugins/acme.bare/manifest.json" "$scroll_fixture/manifest.json" <<'PYSCROLL'
import json,sys
from pathlib import Path
manifest=json.loads(Path(sys.argv[1]).read_text())
manifest.update(id="acme.settings-scroll",name="Scroll fixture",
    description="\n".join("Details fixture line %s\nDetails fixture continuation %s" % (n,n) for n in range(40)),
    requirements=[],settings={"field%s" % n:False for n in range(40)},
    schema={"field%s" % n:{"type":"boolean","label":"Fixture field %s" % n} for n in range(40)})
with Path(sys.argv[2]).open("x") as file:
    json.dump(manifest,file)
PYSCROLL
rescan "a rescan picks the shared scroll fixture"
expect "the window opens the long fixture for its scroll bar" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
expect_poll "the long fixture opens before scrolling" '"acme.settings-scroll"' settings_page
scroll_fixture_fields() { ipc smoke drawnFields window vgs.settings | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d.get("acme.settings-scroll", 0), sum(v for k,v in d.items() if k != "acme.settings-scroll")]))'; }
expect_poll "the long fixture draws its forty fields alone" '[40, 0]' scroll_fixture_fields

# The page scrolls under its bar: a drag on the thumb moves the content
# with it, and a press on the track under the thumb pages one view down.
page_scroll() { ipc smoke scrollAreas window vgs.settings | py_reply 'import json,sys; a=json.load(sys.stdin); print(json.dumps(a[0]) if len(a) == 1 else "areas=%d" % len(a))'; }
scroll_value() { page_scroll | py_reply 'import json,sys; t=sys.stdin.read(); a=json.loads(t) if t.startswith("{") else None; print(json.dumps([a[k] for k in sys.argv[1:]]) if a else t.strip())' "$@"; }
overflowing() { page_scroll | py_reply 'import json,sys; a=json.loads(sys.stdin.read()); print(json.dumps([a["contentHeight"] > a["height"], a["barVisible"], a["contentWidth"] < a["width"]]))'; }
expect_poll "the fixture's page overflows, shows its bar and leaves it a gutter" '[true, true, true]' overflowing
if area="$(page_scroll)" && [[ $area == \{* ]]; then
  read -r tx ty < <(at_centre window:Plugins "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])["thumb"]))' "$area")")
  thumb_top_before="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["thumb"][1])' "$area")"
  thumb_drag="$(python3 -c 'import json,sys; a=json.loads(sys.argv[1]); print(max(1, round((a["bar"][3] - a["thumb"][3]) / 4)))' "$area")" || fail "the drag travel for the page's thumb is unreadable"
  drag "$tx" "$ty" "$tx" "$((ty + thumb_drag))" || fail "the drag on the page's thumb failed"
  dragged() { page_scroll | py_reply 'import json,sys; a=json.loads(sys.stdin.read()); moved=a["thumb"][1]-float(sys.argv[1]); travel=a["bar"][3]-a["thumb"][3]; want=moved/travel*(a["contentHeight"]-a["height"]) if travel > 0 else -1; print(a["contentY"] > 0 and abs(moved - float(sys.argv[2])) <= 2 and abs(a["contentY"] - want) <= 2)' "$thumb_top_before" "$thumb_drag"; }
  geometry expect_poll "a drag on the thumb moves it and scrolls the content with it" True dragged
  y_before="$(scroll_value contentY | py_reply 'import json,sys; print(json.load(sys.stdin)[0])')"
  area="$(page_scroll)"
  read -r bx by < <(at_centre window:Plugins "$(python3 -c 'import json,sys; a=json.loads(sys.argv[1]); b=a["bar"]; t=a["thumb"]; y=t[1]+t[3]; print(json.dumps([b[0], y, b[2], max(1, b[1]+b[3]-y)]))' "$area")")
  click "$bx" "$by" || fail "the press on the page's track failed"
  paged() { page_scroll | py_reply 'import json,sys; a=json.loads(sys.stdin.read()); y=float(sys.argv[1]); print(abs(a["contentY"] - min(y + a["height"], a["contentHeight"] - a["height"])) <= 1)' "$y_before"; }
  geometry expect_poll "a press on the track under the thumb pages one view down" True paged
else
  fail "the fixture's page scroll area is unreadable: ${area:-}"
fi

# Update and Remove: an installed plugin's buttons open the manager's core
# TUIs for its id, the update wide for its diff and with no --yes, so each
# question stays a question on the terminal. The terminal is a newer
# window, which Hyprland focuses and stacks over the Settings window, and
# the Settings window stays open behind it; a held run keeps the terminal
# mapped while the row reads that. The stand-in terminal records the argv
# and runs none of it, so the plugin stays installed.
terminal_stand_in
terminal_ready "Settings' TUIs"
# settings_button TEXT [TYPE]: whether the window draws a shown control of
# TYPE, Button unless given, reading TEXT.
# settings_label TEXT: the same for displayed words.
settings_button() { ipc smoke windowGeometry window vgs.settings "${2:-Button}" "$1" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
settings_label() { ipc smoke windowGeometry window vgs.settings DisplayedText "$1" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
# How many floating TUI windows the nested instance maps.
tui_windows() { hypr -j clients | py_reply 'import json,sys; print(sum(1 for c in json.load(sys.stdin) if c["class"].startswith("org.vgs.tui")))'; }
settings_focused="[\"$shell_class\", \"Plugins\"]"
# settings_show PAGE: the Settings window open on PAGE, "" for the list,
# whose slide has ended once the list's Add plugin button is hidden. A
# closed window is opened by the gear on its bar's monitor, the one the
# pointer reaches: a summon over IPC would open it on the focused monitor,
# which a floating terminal can have moved.
settings_show() {
  if [[ $(window_count Plugins) == 0 ]]; then
    click_centre "$(bar_key)" vgs.settings || fail "the click on the gear failed"
    expect_poll "the gear opens the window again for ${1:-the list}" 1 window_count Plugins
  fi
  if [[ -z $1 ]]; then
    expect "the window shows its list" '' ipc smoke invokeInstance window vgs.settings showList ''
    expect_poll "the window shows the list" '""' settings_page
    return 0
  fi
  expect "a row opens the page of $1" ok ipc smoke invokeInstance window vgs.settings openPlugin "$1"
  expect_poll "the window shows $1 again" "\"$1\"" settings_page
  expect_poll "the page of $1 has slid in" absent settings_button "Add plugin"
}
# The rows above scrolled the page; a new window opens it at its top.
expect "the scrolled window hides" ok ipc shell hide window vgs.settings
expect_poll "the scrolled window is gone" 0 window_count Plugins
settings_show acme.probe
settings_keyboard_update() {
  local focus label shown seen=()
  for _ in $(seq 1 80); do
    type_keys -k Tab || return 1
    focus="$(ipc smoke focused window vgs.settings)" || return 1
    if [[ $focus != \[* ]]; then printf 'focus=%s\n' "$focus"; return; fi
    # The strip is one Tab stop; Right on it shows Details, where Update is.
    if [[ $focus == '["Tabs",'* ]]; then
      type_keys -k Right || return 1
      smoke_poll_tries 200
      for _ in $(seq 1 "$smoke_poll_n"); do
        shown="$(settings_tab)" || return 1
        [[ $shown == 1 ]] && break
        sleep 0.2
      done
      [[ $shown == 1 ]] || { printf 'strip-right page=%s\n' "$shown"; return; }
    fi
    if ! python3 - "$focus" <<'PY'
import json, sys
row = json.loads(sys.argv[1])
if len(row) != 5 or not (row[2] and row[3] and row[4]):
    print("bad-focus=" + json.dumps(row))
    sys.exit(1)
PY
    then return 1; fi
    label="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[1])' "$focus")" || return 1
    seen+=("$label")
    if [[ $label == Update ]]; then
      type_keys -k Return || return 1
      printf 'ok\n'
      return 0
    fi
  done
  printf 'missing-update seen=%s\n' "$(IFS=,; echo "${seen[*]}")"
}
forget_record
hold_runs
expect "the Settings Tab tour reaches the strip, whose Right shows Details, then Update with its ring in view, and Return runs it" ok settings_keyboard_update
expect_poll "Return opens vgshell plugin update for the plugin in the wide floating TUI" \
  "$(core_words core/plugin-update "Update a plugin" org.vgs.tui.wide plugin update acme.probe)" recorded
expect "the keyboard Update leaves the Settings window open behind the terminal" 1 window_count Plugins
release_runs
expect_run_end "the keyboard update's run ends" core/plugin-update
expect_poll "the keyboard update's terminal closes" 0 tui_windows
expect_poll "the Settings window takes the focus back after keyboard Update" "$settings_focused" active_window
settings_show acme.probe
manager_update_control=""
manager_restore_update_control() {
  [[ -n $manager_update_control ]] || return 0
  rm -r -- "$manager_update_control" || return
  manager_update_control=""
}
smoke_row_abandon=(manager_restore_update_control)
mkdir -- "$repo/shell/Core/DisabledUpdateControl"
manager_update_control="$repo/shell/Core/DisabledUpdateControl"
cat >"$repo/shell/Core/DisabledUpdateControl/Item.qml" <<'QML'
import QtQuick
import qs.Ui

Item {
    id: root
    width: 200
    height: 140
    Column {
        anchors.fill: parent
        RowAction {
            property string focusExample: "Before disabled Update"
            text: "Before"
        }
        RowAction {
            property string focusExample: "Disabled Update"
            text: "Update"
            enabled: false
        }
        RowAction {
            property string focusExample: "After disabled Update"
            text: "After"
        }
    }
}
QML
expect "the disabled Update control builds" ok ipc smoke popupLoad settings-disabled-update "$repo/shell/Core/DisabledUpdateControl/Item.qml" window vgs.settings '{}'
expect "the enabled button before disabled Update takes focus" focused ipc smoke popupFocusExample settings-disabled-update "Before disabled Update"
type_keys -k Tab || fail "Tab from the enabled button before disabled Update failed"
expect "control: Tab skips a disabled Update button" '["RowAction","After disabled Update",true,true,true]' ipc smoke focused window vgs.settings
forget_record
type_keys -k Return || fail "Return on the disabled Update control path failed"
expect "control: Return on a disabled Update button runs no TUI" absent recorded
expect "the disabled Update control is released" ok ipc smoke popupDrop settings-disabled-update
manager_restore_update_control || { fail "removing the disabled Update control failed"; return 1; }
mkdir -- "$repo/shell/Core/EnabledUpdateControl"
manager_update_control="$repo/shell/Core/EnabledUpdateControl"
cat >"$repo/shell/Core/EnabledUpdateControl/Item.qml" <<'QML'
import QtQuick
import qs.Ui

Item {
    id: root
    width: 200
    height: 140
    Column {
        anchors.fill: parent
        RowAction {
            property string focusExample: "Before enabled Update"
            text: "Before"
        }
        RowAction {
            text: "Update"
        }
        RowAction {
            text: "After"
        }
    }
}
QML
expect "the enabled Update control builds" ok ipc smoke popupLoad settings-enabled-update "$repo/shell/Core/EnabledUpdateControl/Item.qml" window vgs.settings '{}'
expect "the enabled control starts before Update" focused ipc smoke popupFocusExample settings-enabled-update "Before enabled Update"
type_keys -k Tab || fail "Tab from the enabled button before enabled Update failed"
expect "control: the same row reaches an enabled Update button" '["RowAction","Update",true,true,true]' ipc smoke focused window vgs.settings
expect "the enabled Update control is released" ok ipc smoke popupDrop settings-enabled-update
manager_restore_update_control || { fail "removing the enabled Update control failed"; return 1; }
smoke_row_abandon=()
settings_show acme.probe
settings_details
forget_record
hold_runs
settings_click RowAction Update || fail "the click on Update failed"
expect_poll "Update opens vgshell plugin update for the plugin in the wide floating TUI" \
  "$(core_words core/plugin-update "Update a plugin" org.vgs.tui.wide plugin update acme.probe)" recorded
expect_poll "the update's terminal is focused over the Settings window" '["org.vgs.tui.wide", "VGS · Update a plugin"]' active_window
expect "Update leaves the Settings window open behind the terminal" 1 window_count Plugins
release_runs
expect_run_end "the update's run ends" core/plugin-update
expect_poll "the update's terminal closes" 0 tui_windows
expect_poll "the Settings window takes the focus back" "$settings_focused" active_window
expect "the window still shows the plugin's page" '"acme.probe"' settings_page
forget_record
settings_click RowAction Remove || fail "the click on Remove failed"
expect_poll "Remove opens vgshell plugin remove for the plugin in the floating TUI" \
  "$(core_words core/plugin-remove "Remove a plugin" org.vgs.tui plugin remove acme.probe)" recorded
expect "Remove leaves the Settings window open" 1 window_count Plugins
expect_run_end "the remove's run ends" core/plugin-remove
expect_poll "the remove's terminal closes" 0 tui_windows
expect "the stand-in's run left the plugin installed" True plugin_known acme.probe
expect_poll "the Settings window has the focus after the remove" "$settings_focused" active_window

# A plugin that leaves the rows while its page is shown, as a removal's
# rescan takes it: the window returns to the list with a notice naming it.
# The plugin is a directory the row writes and removes; installed, it is
# listed and never enabled. Control: a change of the rows that keeps the
# plugin, another plugin's setting written and put back, keeps its page and
# shows no notice, so the return reads the plugin leaving and not a change
# of the rows.
gone_dir="$home/.config/vgshell/plugins/acme.gone"
mkdir -p -- "$gone_dir"
printf '%s\n' '{ "schemaVersion": 1, "id": "acme.gone", "name": "Gone", "version": "0.1.0", "author": "acme", "description": "a plugin the Settings rows remove", "kinds": ["service"], "entryPoints": { "service": "Service.qml" } }' >"$gone_dir/manifest.json"
printf '%s\n' 'import QtQuick' 'Item { property var shell: null }' >"$gone_dir/Service.qml"
settings_notice() { ipc smoke readInstance window vgs.settings notice; }
settings_notice_mentions() { settings_notice | py_reply 'import json,sys; print(sys.argv[1] in json.load(sys.stdin))' "$1"; }
rescan "a rescan finds the plugin the row adds"
expect_poll "the added plugin is listed" True plugin_known acme.gone
settings_lists() { settings_rows | py_reply 'import json,sys; print(any(r["id"] == sys.argv[1] for r in json.load(sys.stdin)))' "$1"; }
expect_poll "the window lists the added plugin" True settings_lists acme.gone
settings_show acme.gone
probe_label() { row_of acme.probe settings | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[0]["label"]))'; }
label_before="$(probe_label)" || fail "the fixture's label is unreadable"
expect "control: writing another plugin's setting is allowed" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"rows-change"}'
expect_poll "control: the window's rows show the other plugin's setting" '"rows-change"' probe_label
expect "control: a change of the rows that keeps the plugin keeps its page" '"acme.gone"' settings_page
expect "control: a change of the rows that keeps the plugin shows no notice" '""' settings_notice
expect "control: putting the setting back is allowed" ok ipc smoke invokeInstance window vgs.settings applySetting "{\"id\":\"acme.probe\",\"key\":\"label\",\"value\":$label_before}"
expect_poll "control: the window's rows show the setting put back" "$label_before" probe_label
rm -r -- "$gone_dir"
rescan "a rescan after the plugin's directory goes is allowed"
expect_poll "the removed plugin leaves the rows" False plugin_known acme.gone
expect_poll "the window returns to the list when the shown plugin leaves" '""' settings_page
expect_poll "the list notice identifies the plugin that left" True settings_notice_mentions acme.gone
settings_show acme.probe
expect "the window hides after the removed-plugin notice" ok ipc shell hide window vgs.settings
expect_poll "the window is gone after the removed-plugin notice" 0 window_count Plugins
expect "the fixture's page opens again after the removed-plugin notice" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe"}'
expect_poll "the window opens again after the removed-plugin notice" 1 window_count Plugins
expect_poll "the fixture's page is open again after the removed-plugin notice" '"acme.probe"' settings_page

# The title's menu lists every plugin with the current one checked, scrolls
# past its maximum height under its own bar, and typed letters then Enter
# jump to another plugin's page, which opens on Settings whatever page the
# one left showed: the row opens the menu from Details.
settings_details
title_menu() { ipc smoke menus window vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(json.dumps([m[0][k] for k in sys.argv[1:]]) if len(m) == 1 else "menus=%d" % len(m))' "$@"; }
settings_click TitleButton Probe || fail "the click on the page's title failed"
expect_poll "a click on the title opens its menu with the current plugin checked and no entry highlighted" '[true, ["Probe"], null]' title_menu opened checked current
expect "the title's menu anchors to the title button" '["TitleButton"]' title_menu anchorType
menu_lists_all() {
  local names
  names="$(settings_rows | py_reply 'import json,sys; print(json.dumps([r["name"] for r in json.load(sys.stdin)]))')" && [[ $names == \[* ]] || { echo "$names"; return 1; }
  title_menu entries | py_reply 'import json,sys; print(json.load(sys.stdin)[0] == json.loads(sys.argv[1]))' "$names"
}
expect "the title's menu lists every plugin by name" True menu_lists_all
expect "the long menu scrolls under its own bar" '[true, true]' title_menu overflowing barVisible
type_keys plu || fail "typing into the title's menu failed"
expect_poll "typed letters highlight the plugin whose name starts with them" '["Plugins"]' title_menu current
type_keys -k Return || fail "sending Return to the title's menu failed"
expect_poll "Enter jumps to that plugin's page" '"vgs.settings"' settings_page
expect_poll "the jump from a page on Details opens the other page on Settings" 0 settings_tab
geometry expect_poll "the Settings page's key row ends on the settings fields' right edge, its label on its field" '[]' page_alignment 0 1
expect_poll "the jump closes the menu" '[false]' title_menu opened
settings_details
expect "a bundled plugin's Details draw no Update action" absent settings_button Update RowAction
expect "a bundled plugin's Details draw no Remove action" absent settings_button Remove RowAction

# Keys: the Settings plugin's own page edits its shortcut's key. A key
# rebinds, an emptied field unbinds, the reset button returns to the
# manifest's key, each written to its shell.json keys and reaching the
# Hyprland layer; a malformed key is refused and shown on the page.
expect "a key typed in the Keys row is applied" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.settings","shortcut":"toggle","key":"shift+super+m"}'
expect_poll "the rebind reaches shell.json keys, normalised" '"SUPER+SHIFT+M"' user_key
expect_poll "the rebind reaches the Hyprland layer" '[[65, "M"]]' settings_binds
settings_bind_summary() { row_of vgs.settings binds | py_reply 'import json,sys; binds=json.load(sys.stdin)[0]; print(json.dumps([{k: b[k] for k in ("shortcut", "key", "keys", "default")} for b in binds]))'; }
expect_poll "the page's Keys row shows the key in effect beside its default" '[{"shortcut": "toggle", "key": "SUPER+SHIFT+M", "keys": ["SUPER+SHIFT+M"], "default": "SUPER+PERIOD"}]' settings_bind_summary
expect "an emptied key unbinds the shortcut" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.settings","shortcut":"toggle","key":null}'
expect_poll "the unbind reaches shell.json keys as null" null user_key
expect_poll "the unbind leaves Hyprland no Settings bind" '[]' settings_binds
expect "the reset button returns the shortcut to the manifest's key" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.settings","shortcut":"toggle"}'
expect_poll "the reset removes the shell.json entry" absent user_key
expect_poll "the reset binds SUPER+PERIOD again" '[[64, "PERIOD"]]' settings_binds
expected_errors+=('settings: vgs\.settings refused: key=toggle has an empty part')
expect "a malformed key typed in the Keys row is sent" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.settings","shortcut":"toggle","key":"SUPER+"}'
settings_reply_keys() { ipc smoke readInstance window vgs.settings replies | py_reply 'import json,sys; print(json.dumps(sorted(json.load(sys.stdin))))'; }
expect "the page records the key's refusal for the plugin" '["vgs.settings"]' settings_reply_keys
expect "the refused key left shell.json alone" absent user_key
# The refused key returns to the row's text entry as an unsaved edit: the
# Settings tab shows it over the save bar, whose Discard drops it.
settings_tab_click Settings || fail "the click back to the Settings tab failed"
expect_poll "the refused key returns to the Keys row's text entry" true settings_key_field typing
discard_refused_key() {
  for _ in $(seq 1 3); do
    click_scoped_in window:Plugins window vgs.settings SaveBar "Unsaved changes" Button Discard || return 1
    sleep 0.2
    [[ $(settings_key_field typing) == false ]] && return 0
  done
  return 1
}
discard_refused_key || fail "the click on Discard for the refused key failed"
expect "Discard drops the refused key" false settings_key_field typing
expect "a reset after the refusal is applied" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.settings","shortcut":"toggle"}'
expect "the accepted key clears the page's refusal" '{}' ipc smoke readInstance window vgs.settings replies
# A problem the Hyprland layer reports for a plugin, a `keys` name its
# manifest binds nothing under, is among that plugin's errors on its row,
# as in listPlugins, and the list's badge counts it.
settings_keys_row() { # JSON object: the Settings row's keys, replaced whole
  python3 - "$user_file" "$1" <<'PY'
import json, os, sys
path, keys = sys.argv[1], json.loads(sys.argv[2])
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = [r for r in rows if r["id"] == "vgs.settings"]
if not row:
    rows.append({"id": "vgs.settings"})
    row = rows[-1:]
if keys: row[0]["keys"] = keys
else: row[0].pop("keys", None)
json.dump(doc, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
PY
}
listed_problem() { ipc shell listPlugins | py_reply 'import json,sys; print(json.dumps([e["error"] for e in json.load(sys.stdin)["errors"] if "vgs.settings" in e["error"]]))'; }
settings_keys_row '{"nope": "SUPER+F9"}'
expect_poll "a keys name no bind declares is among the plugin's errors" '[["hyprland: shell.json keys.nope names no bind of vgs.settings"]]' row_of vgs.settings errors
expect "listPlugins reads the same problem" '["hyprland: shell.json keys.nope names no bind of vgs.settings"]' listed_problem

# Back: the back button and Escape pop the page; Escape on the list hides
# the window.
settings_click IconButton "Back to the plugin list" || fail "the click on the back button failed"
expect_poll "the back button returns to the list" '""' settings_page
expect_poll "Tab after the pop stays on the list" '["ListPage"]' focus_pages 12
settings_keys_row '{}'
expect_poll "the plugin's errors clear with the problem" '[[]]' row_of vgs.settings errors

# Add plugin: the list's button opens the core's plugin add, which asks for
# the git URL on the terminal. A held run leaves the key busy, and a second
# Add plugin from the focused Settings window focuses the live terminal
# through the shared shown answer. The terminal covers the window, so the
# second request is the window's own call, as its button makes it.
forget_record
hold_runs
settings_click Button "Add plugin" || fail "the click on Add plugin failed"
expect_poll "Add plugin opens vgshell plugin add in the floating TUI" "$(core_words core/plugin-add "Add a plugin" org.vgs.tui plugin add)" recorded
expect_poll "the add's terminal is focused over the Settings window" '["org.vgs.tui", "VGS · Add a plugin"]' active_window
expect "Add plugin leaves the Settings window open" 1 window_count Plugins
# The colour at the Settings window's centre: the stand-in terminal, the
# toplevel helper, fills its window with 336699.
settings_centre_pixel() {
  local box x y
  box="$(one_window Plugins)" && [[ $box == \[* ]] || { echo "$box"; return; }
  read -r x y < <(python3 -c 'import json,sys; b=json.loads(sys.argv[1]); print(b[0] + b[2] // 2, b[1] + b[3] // 2)' "$box")
  pixel "$x" "$y"
}
render expect_poll "the add's terminal draws over the Settings window" 336699 settings_centre_pixel
expect_poll "the add's run is live under the hold" busy key_idle core/plugin-add
if settings_address="$(window_of Plugins address)" && [[ $settings_address == \[\"0x* ]]; then
  settings_address="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[0])' "$settings_address")"
  expect "a focus dispatch gives the Settings window the focus over the live terminal" ok hypr dispatch "hl.dsp.focus({ window = \"address:$settings_address\" })"
  expect_poll "the Settings window is focused over the live terminal" "$settings_focused" active_window
else
  fail "the Settings window's address is unreadable: ${settings_address:-}"
fi
expect "busy Add plugin answers ok" ok ipc smoke invokeInstance window vgs.settings addPlugin ''
expect_poll "busy Add plugin focuses the live terminal" '["org.vgs.tui", "VGS · Add a plugin"]' active_window
expect "busy Add plugin leaves the Settings window open" 1 window_count Plugins
expect_poll "the add's run stays live until release" busy key_idle core/plugin-add
release_runs
expect_run_end "the add's run ends" core/plugin-add
expect_poll "the add's terminal closes" 0 tui_windows

# A missing optional tool has a row of its own on Settings with Install,
# and a present required one none. A
# temporary manifest makes that tool required and adds two required
# actionless steps, so Needs attention holds three rows. The real rows
# supply the spacing proof and controls.
# Install opens the existing requirement notice over Settings.
settings_show acme.bare
settings_settings
# manager_work: the page's setup work, each row as its label, its kind in
# Needs attention, its actions and its lines.
manager_work() { ipc smoke setupRows window vgs.settings | py_reply 'import json,sys; print(json.dumps([[row["label"], row["kind"], [b["text"] for b in row["buttons"]], row["lines"]] for row in json.load(sys.stdin)]))'; }
expect_poll "the missing optional tool alone has a row, with its purpose and its install" '[["vgs-smoke-absent", "", ["Install"], ["A command no sandbox has"]]]' manager_work
manager_required_manifest="$bare/manifest.json"
manager_required_saved="$sandbox/manager-required-manifest.json"
cp -- "$manager_required_manifest" "$manager_required_saved"
python3 - "$manager_required_manifest" <<'PYREQUIRED'
import json,sys
from pathlib import Path
path=Path(sys.argv[1])
assert not path.is_symlink()
manifest=json.loads(path.read_text())
requirement=next(row for row in manifest["requirements"] if row["command"] == "vgs-smoke-absent")
assert requirement["optional"] is True
requirement["optional"] = False
assert "status" not in manifest
assert manifest.get("capabilities", []) == []
manifest["capabilities"] = ["status"]
manifest["status"] = {
    "first": {"type":"state", "label":"First step", "setup":True},
    "second": {"type":"state", "label":"Second step", "setup":True}}
path.write_text(json.dumps(manifest))
PYREQUIRED
rescan "a rescan loads the fixture's required steps and required missing tool"
expect_poll "the temporary fixture declares the capability its status entries need" '[["status"]]' row_of acme.bare capabilities
manager_required_status() { settings_rows | py_reply 'import json,sys; rows=[row for row in json.load(sys.stdin) if row["id"] == "acme.bare"]; print(json.dumps([[entry["key"], entry["setup"], entry["report"]] for entry in rows[0]["status"]]) if len(rows) == 1 else "fixture-absent")'; }
expect_poll "the current manager row holds both required unreported steps" '[["first", "required", "unreported"], ["second", "required", "unreported"]]' manager_required_status
settings_show acme.bare
settings_settings
expect_poll "Needs attention holds the required tool and both steps VGS still checks" '[["vgs-smoke-absent", "todo", ["Install"], ["A command no sandbox has"]], ["First step", "waiting", [], ["Checking\u2026"]], ["Second step", "waiting", [], ["Checking\u2026"]]]' manager_work
# Its rows are the groups of one list (GroupList): two shown groups
# keep their box padding and have equal ink room beside a second line.
# tst_grouplist.qml checks the drawing. One control plants a copy of the
# same reading with the second group 8 px lower, one with the first
# hairline gone and one with it 20 px low, inside the next group, which
# the check refuses on each rule. `[]` is the pass.
group_geometry() { # [gap|line|low]
  local rows room pad row_height
  rows="$(settings_geometry)" || return
  room="$(ipc smoke themeValue groupList.dividerRoom)" || return
  pad="$(ipc smoke themeValue groupList.paddingY)" || return
  row_height="$(ipc smoke themeValue row.height)" || return
  python3 - "$rows" "$room" "$pad" "$row_height" "${1:-}" <<'PY'
import json, re, sys
sys.argv[1] = open(sys.argv[1]).read()
words = [a for a in sys.argv[1:5] if not re.match(r"^(\[|-?[0-9])", a)]
if words:
    print(json.dumps(["unread=%s" % ",".join(words)])); sys.exit()
rows, room, pad, row_height = (json.loads(a) for a in sys.argv[1:5])
plant = sys.argv[5]
out = []
def shown(i):
    while i != -1:
        if not rows[i]["visible"]: return False
        i = rows[i]["parent"]
    return True
def sized(i): return rows[i]["box"][2] > 0 and rows[i]["box"][3] > 0
def kids(i): return [j for j, r in enumerate(rows) if r["parent"] == i]
lists = [i for i, r in enumerate(rows) if r["type"] == "GroupList" and shown(i) and sized(i)]
if not lists: print(json.dumps(["group-lists=0"])); sys.exit()
checked = 0
for n, i in enumerate(lists):
    # The probe names the plain Item that holds the groups by its C++
    # type; the list's other children are its hairlines and their Repeater.
    columns = [j for j in kids(i) if rows[j]["type"] == "QQuickItem"]
    if len(columns) != 1: out.append("list%d.columns=%d" % (n, len(columns))); continue
    groups = [dict(rows[j]) for j in kids(columns[0]) if shown(j) and sized(j)]
    groups.sort(key=lambda g: g["box"][1])
    lines = sorted((rows[j] for j in kids(i) if rows[j]["type"] == "Divider" and shown(j)), key=lambda d: d["box"][1])
    if plant == "gap" and len(groups) > 1:
        groups[1]["box"] = [groups[1]["box"][0], groups[1]["box"][1] + 8] + groups[1]["box"][2:]
    if plant == "line": lines = lines[1:]
    if plant == "low" and lines: lines[0] = dict(lines[0], box=[lines[0]["box"][0], lines[0]["box"][1] + 20] + lines[0]["box"][2:])
    if len(lines) != len(groups) - 1: out.append("list%d.hairlines=%d groups=%d" % (n, len(lines), len(groups))); continue
    for k in range(1, len(groups)):
        top = groups[k - 1]["box"][1] + groups[k - 1]["box"][3]
        start = groups[k]["box"][1]
        line_top, line_height = lines[k - 1]["box"][1], lines[k - 1]["box"][3]
        below, above = groups[k - 1]["inkInsets"][1], groups[k]["inkInsets"][0]
        gaps = [line_top - top, start - line_top - line_height]
        if max(groups[k - 1]["box"][3], groups[k]["box"][3]) > row_height:
            room_with_padding = max(room, below + pad, above + pad)
            want = [room_with_padding - below, room_with_padding - above]
        else:
            want = [pad, pad]
        if any(abs(gap - expected) > 1 for gap, expected in zip(gaps, want)): out.append("list%d.gap%d=%s want=%s" % (n, k, gaps, want))
        if line_top < top or line_top + line_height > start: out.append("list%d.hairline%d=%.2f outside %.2f to %.2f" % (n, k, line_top, top, start))
        checked += 1
if checked == 0 and not out: out.append("gaps=0")
print(json.dumps(out))
PY
}
geometry expect_poll "the rows of Needs attention are groups a gap apart with a hairline in it" '[]' group_geometry
group_planted() { group_geometry "$1" | py_reply 'import json,sys; o=json.load(sys.stdin); print(any(sys.argv[1] in e for e in o))' "$2"; }
expect "control: a second group 8 px lower is refused" True group_planted gap .gap1=
expect "control: a missing hairline is refused" True group_planted line .hairlines=
expect "control: a hairline inside the next group is refused" True group_planted low .hairline1=
settings_press --type Button Install || fail "the click on Install failed"
expect_poll "Install shows the requirement notice with the required command" '["acme.bare", ["vgs-smoke-absent"], ["vgs-smoke-absent"], false]' notice_shown
expect "Install leaves the Settings window open under the notice" 1 window_count Plugins
expect_poll "the Settings request's notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "sending Escape to the notice failed"
expect_poll "Escape closes the Settings request's notice" null notice_shown
cp -- "$manager_required_saved" "$manager_required_manifest"
rm -- "$manager_required_saved"
rescan "a rescan restores the original required and optional tools fixture"
expect_poll "the restored fixture has no temporary status capability" '[[]]' row_of acme.bare capabilities
expect_poll "the restored fixture has no temporary required status steps" '[]' manager_required_status
settings_show ""
expect "a row opens its page by name" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "the page is open again" '"acme.probe"' settings_page
settings_details
# page_alignment reads the shown page alone, so the listing rows and Manage
# take their own reading here, on Details, which draws no setting or key.
geometry expect_poll "the Details page's rows share the Settings fields' label edge, control edge and right edge" '[]' page_alignment 0 0
# The plugin page's header and metadata, on its Details page. The header row is at least
# `size.control.md` tall; the back button's glyph, not its box, sits on the
# content edge the page's intro starts at; the title's capital centre sits
# on the row's centre; each read-only metadata row (Author, Version)
# uses `row.height`. A row with a hint grows to fit the label, hint and
# field gap. The hidden Settings tab keeps its own boxes. Each check holds
# within one pixel and reads containment, so a larger theme font passes.
# The control plants a copy of the same reading with the back button 8 px
# right, the title 8 px down and the first key/value row 8 px taller,
# which the check refuses on each rule. `[]` is the pass.
page_geometry() { # [PLANT]
  local rows md row_height gap glyph cap
  rows="$(settings_geometry)" || return
  md="$(ipc smoke themeValue size.control.md)" || return
  row_height="$(ipc smoke themeValue row.height)" || return
  gap="$(ipc smoke themeValue field.gap)" || return
  glyph="$(ipc smoke readShownDescendant window vgs.settings IconButton glyphStart)" || return
  cap="$(ipc smoke readShownDescendant window vgs.settings TitleButton capCentre)" || return
  python3 - "$rows" "$md" "$row_height" "$gap" "$glyph" "$cap" "${1:-}" <<'PY'
import json, re, sys
sys.argv[1] = open(sys.argv[1]).read()
# A failure word from the probe is the answer, never a traceback.
words = [a for a in sys.argv[1:7] if not re.match(r"^(\[|-?[0-9])", a)]
if words:
    print(json.dumps(["unread=%s" % ",".join(words)])); sys.exit()
rows, md, row_height, gap, glyph, cap = (json.loads(a) for a in sys.argv[1:7])
plant = sys.argv[7] == "shift"
out = []
def inside(j, i):
    while j != -1:
        if j == i: return True
        j = rows[j]["parent"]
    return False
def shown(r): return r["visible"] and r["box"][2] > 0 and r["box"][3] > 0
def check(name, got, want):
    if abs(got - want) > 1: out.append("%s=%.2f want=%.2f" % (name, got, want))
pages = [i for i, r in enumerate(rows) if r["type"] == "PluginPage" and shown(r)]
if len(pages) != 1: print(json.dumps(["pages=%d" % len(pages)])); sys.exit()
under = lambda kind: [i for i, r in enumerate(rows) if r["type"] == kind and inside(i, pages[0]) and shown(r)]
headers, backs, titles = under("PageHeader"), under("IconButton"), under("TitleButton")
intro = [i for i, r in enumerate(rows) if r["displayedOwner"] and r.get("role") == "body" and inside(i, pages[0]) and shown(r)
    and headers and r["box"][1] >= rows[headers[0]]["box"][1] + rows[headers[0]]["box"][3]]
if len(headers) != 1 or not backs or len(titles) != 1 or not intro:
    print(json.dumps(["headers=%d backs=%d titles=%d intro=%d" % (len(headers), len(backs), len(titles), len(intro))])); sys.exit()
header, back, title = rows[headers[0]], rows[backs[0]], rows[titles[0]]
if plant:
    back = dict(back, box=[back["box"][0] + 8] + back["box"][1:])
    title = dict(title, box=[title["box"][0], title["box"][1] + 8] + title["box"][2:])
if header["box"][3] < md - 1: out.append("header.height=%.2f min=%d" % (header["box"][3], md))
check("back.glyph.x", back["box"][0] + glyph, rows[intro[0]]["box"][0])
check("title.capCentre", title["box"][1] + cap, header["box"][1] + header["box"][3] / 2)
field_rows = [i for i, r in enumerate(rows) if r.get("name") == "fieldRow" and inside(i, pages[0]) and shown(r)]
if plant and field_rows:
    rows[field_rows[0]]["box"][3] += 8
if not field_rows:
    out.append("fieldRows=0")
for n, i in enumerate(field_rows):
    lines = [r for r in rows if r["parent"] == i and r["displayedOwner"] and shown(r)]
    height = max(row_height, sum(r["box"][3] for r in lines) + gap * (len(lines) - 1))
    check("fieldRow%d.height" % n, rows[i]["box"][3], height)
print(json.dumps(out))
PY
}
geometry expect_poll "the back glyph meets the content edge, the title centres on the header and each Details row fits its text" '[]' page_geometry
page_planted() { page_geometry shift | py_reply 'import json,sys; o=json.load(sys.stdin); print(all(any(e.startswith(p) for e in o) for p in ("back.glyph.x=", "title.capCentre=", "fieldRow0.height=")))'; }
expect "control: a shifted back glyph, a lowered title and a taller key/value row are each refused" True page_planted
type_keys -k Escape || fail "sending Escape to the page failed"
expect_poll "Escape pops the page" '""' settings_page
type_keys -k Escape || fail "sending Escape to the list failed"
expect_poll "Escape on the list hides the window" 0 window_count Plugins

# Deep links: a summon's payload opens one plugin's page, an unknown id
# opens the list with a notice naming it, and any other key refuses the
# summon. The shortcut and the plugin's IPC open it too.
expect "a deep link summons the Settings window" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe"}'
expect_poll "the deep link opens that plugin's page" '"acme.probe"' settings_page
expect "a deep link to an id no plugin has is accepted" ok ipc shell summon window vgs.settings '{"plugin":"acme.nowhere"}'
expect_poll "an unknown id opens the list" '""' settings_page
notice_names() { ipc smoke readInstance window vgs.settings notice | py_reply 'import json,sys; print("acme.nowhere" in json.load(sys.stdin))'; }
expect "the list's notice names the unknown id" True notice_names
expected_errors+=('summon host: vgs\.settings open\(\) failed: payload key "page" unknown')
expect "a payload key other than plugin refuses the summon" "refused: open-failed=vgs.settings" ipc shell summon window vgs.settings '{"page":"x"}'
expect_poll "the refused summon leaves no window" 0 window_count Plugins
expect "the plugin's IPC opens a page" ok ipc vgs.settings invoke open '{"plugin":"vgs.bar"}'
expect_poll "the IPC deep link opens that page" '"vgs.bar"' settings_page
expect "the compositor's shortcut toggles the window closed" ok hypr dispatch 'hl.dsp.global("vgs.settings:toggle")'
expect_poll "the shortcut closed the window" 0 window_count Plugins
expect "the compositor's shortcut toggles the window open" ok hypr dispatch 'hl.dsp.global("vgs.settings:toggle")'
expect_poll "the shortcut opened the window" open settings_open
geometry expect_poll "the shortcut's window fits the focused monitor" '[]' window_fits "$main_monitor"
expect "the shortcut toggles it closed again" ok hypr dispatch 'hl.dsp.global("vgs.settings:toggle")'
expect_poll "the window is gone after the shortcut" 0 window_count Plugins

# A monitor narrower than the window's width token: the nested output
# holds a mode derived from the current logical output size and the window
# width token, and the window keeps `size.window.gutter` a side
# and the tall share of the monitor's height, centred on it; the mode it had is then
# restored, so later rows meet the monitor they read at the start. The
# window check reads the mode with the window and names a monitor that left
# the held mode rather than measuring the window against it.
width="$(ipc smoke themeValue size.window.width)" || fail "the width token is unreadable"
gutter="$(ipc smoke themeValue size.window.gutter)" || fail "the gutter token is unreadable"
main_state="$(base_mode_scale "$main_monitor")" || fail "the monitor's base mode and scale are unreadable"
main_mode="${main_state% scale=*}"
main_scale="${main_state##*scale=}"
narrow_state="$(printf '%s\n' "$main_state" | py_reply '
import json, math, sys
mode, scale = sys.stdin.read().strip().split(" scale=")
mode_w, mode_h = (int(v) for v in mode.split("x"))
width, gutter = (int(json.loads(v)) for v in sys.argv[1:3])
scale = float(scale)
logical_w, logical_h = mode_w / scale, mode_h / scale
target_w = min(width - 1, max(2 * gutter + 1, math.floor(width / 2), math.floor(logical_w / 3)))
target_h = max(1, min(round(logical_h), round(target_w * 3 / 2)))
mode_w, mode_h = max(1, round(target_w * scale)), max(1, round(target_h * scale))
print("%dx%d %g %d %d" % (mode_w, mode_h, scale, round(mode_w / scale), round(logical_w)))
' "$width" "$gutter")" || fail "the narrow monitor size is unreadable"
read -r narrow_mode narrow_scale narrow_width first_logical_width <<<"$narrow_state"
hold_mode "the nested compositor makes its monitor narrower than the window" "$main_monitor" "$narrow_mode" "$narrow_scale"
expect_poll "the monitor has the derived narrow logical width" "$narrow_width" first_width
bar_width() { one_layer vgs:bar | py_reply 'import json,sys; print(json.load(sys.stdin)[2])'; }
expect_poll "the bar follows the narrow monitor" "$narrow_width" bar_width
expect "the gear opens the window on the narrow monitor" ok ipc smoke invokeInstance "$(bar_key)" vgs.settings toggle ''
expect_poll "the window maps on the narrow monitor" 1 window_count Plugins
geometry expect_poll "a monitor narrower than the width token keeps the gutters, grows up to the cap and centres across at the pinned top" '[]' window_fits "$main_monitor" "$narrow_mode"
clamped_width() { settings_layer | py_reply 'import json,sys; print(json.load(sys.stdin)[2])'; }
geometry expect "the clamped window is the monitor's width less two gutters" "$((narrow_width - 2 * gutter))" clamped_width
# Control: the monitor's own mode comes back under the held row. The window
# check names the reset instead of measuring the window against the monitor
# it now reads, and the hold reads reset.
expect "the monitor's own mode comes back under the held row" ok output_mode "$main_monitor" "$main_mode" "$main_scale"
expect_poll "the window check names the mode reset under the held row" "[\"mode=$main_mode want=$narrow_mode\"]" window_fits "$main_monitor" "$narrow_mode"
expect "the hold reads the reset" reset held_mode_state
release_mode "the nested compositor restores its monitor's mode" "$main_monitor" "$main_mode" "$main_scale"
expect "the gear closes the window" ok ipc smoke invokeInstance "$(bar_key)" vgs.settings toggle ''
expect_poll "the window is gone" 0 window_count Plugins
expect_poll "the monitor has its width back" "$first_logical_width" first_width

# The Dock starts off without needing any running instance for its saved
# fields. Read the disk choice before deliberately enabling the service.
local manager_dock_config="$sandbox/rows/manager.dock-config.json"
cp -- "$user_file" "$manager_dock_config"
expect "the dock starts off" False plugin_enabled vgs.dock
expect "the deep link opens the dock's settings" ok ipc shell summon window vgs.settings '{"plugin":"vgs.dock"}'
expect_poll "the dock's page is open" '"vgs.dock"' settings_page
manager_dock_value() {
  row_of vgs.dock settings | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[0]["allApps"]))'
}
expect_poll "the dock's saved switch starts on" true manager_dock_value
settings_press --type Switch "" SettingField "All apps button" || fail "the Dock switch could not be clicked with the Dock off"
expect_poll "clicking the Dock switch while off saves the new value" false manager_dock_value
manager_dock_disk() {
  "${shell_env[@]}" "$repo/bin/vgshell" plugin settings vgs.dock | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["allApps"]))'
}
expect "the command line reads the saved value while the Dock is off" false manager_dock_disk
expect "editing the switch leaves the Dock off" False plugin_enabled vgs.dock
expect "editing the switch builds no Dock instance" False record_exists vgs.dock
manager_dock_key() {
  ipc smoke invokeInstance window vgs.settings keyField '{"id":"vgs.dock","shortcut":"minimize"}' | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["key"]))'
}
manager_dock_bind() {
  hypr -j binds | py_reply 'import json,sys; print(json.dumps([[b["modmask"], b["key"]] for b in json.load(sys.stdin) if b["description"] == "vgs.dock:minimize" and b.get("submap", "") in ("", "default")]))'
}
expect_poll "the off Dock page presents its Minimize shortcut" '"SUPER+Z"' manager_dock_key
expect "the window saves the replacement shortcut while the Dock is off" applied ipc smoke invokeInstance window vgs.settings applyKey '{"id":"vgs.dock","shortcut":"minimize","key":"SUPER+CTRL+F10"}'
expect_poll "the off Dock page reads the saved shortcut" '"SUPER+CTRL+F10"' manager_dock_key
expect "saving the shortcut while the Dock is off adds no Hyprland bind" '[]' manager_dock_bind
expect "enabling the Dock is a separate action" ok ipc shell setPluginEnabled vgs.dock true
manager_dock_running_value() {
  ipc smoke readInstance service vgs.dock settings | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["allApps"]))'
}
expect_poll "the newly started Dock receives the choice saved while off" false manager_dock_running_value
expect_poll "the new shortcut takes effect when the Dock starts" '[[68, "F10"]]' manager_dock_bind
expect "turning the Dock off again is allowed" ok ipc shell setPluginEnabled vgs.dock false
expect_poll "the Dock service stops again" False record_exists vgs.dock
expect_poll "turning the Dock off again releases its shortcut" '[]' manager_dock_bind
expect "turning the Dock off again keeps its setting" false manager_dock_value
cp -- "$manager_dock_config" "$user_file.manager-dock"
mv -T -- "$user_file.manager-dock" "$user_file"
expect "the manager row restores the original Dock settings" ok ipc shell reloadConfig
expect_poll "the original Dock switch value is back" true manager_dock_value

# Enable and disable, and a setting, through the page.
expect "the deep link reopens the fixture's page" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe"}'
expect_poll "the fixture's page is open" '"acme.probe"' settings_page
manager_rows() { settings_rows | py_reply 'import json,sys; rows=json.load(sys.stdin); print(json.dumps({r["id"]: r["enabled"] for r in rows if r["id"] in ("acme.probe", "acme.bare", "vgs.bar")}, sort_keys=True))'; }
expect "the window toggles the fixture off" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.probe", false]}'
expect_poll "listPlugins reads the fixture disabled" False plugin_enabled acme.probe
expect_poll "the window shows the fixture disabled" '{"acme.bare": true, "acme.probe": false, "vgs.bar": true}' manager_rows
# The window logs each refusal it shows on a page.
expected_errors+=('settings: acme\.probe refused: setting=absent undeclared' 'settings: acme\.probe refused: setting=tags want=list' 'settings: acme\.probe refused: setting=size want=at-most:40')
expect "the window saves a setting for the disabled fixture" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"saved-while-off"}'
expect "saving the fixture's setting leaves it off" False plugin_enabled acme.probe
expect "saving the fixture's setting does not show an error" '{}' ipc smoke readInstance window vgs.settings replies
expect "the window toggles the fixture back on" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.probe", true]}'
expect_poll "listPlugins reads the fixture enabled" True plugin_enabled acme.probe
expect_poll "the fixture starts with the setting saved while off" '"saved-while-off"' read_service label
expect "the window writes the fixture's setting" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"via-manager"}'
expect_poll "the running service received the window's setting" '"via-manager"' read_service label
expect_poll "the running widget received the window's setting" '"via-manager"' read_widget label
manager_label() { settings_rows | py_reply 'import json,sys; print(json.dumps([r["settings"]["label"] for r in json.load(sys.stdin) if r["id"]=="acme.probe"][0]))'; }
expect "the fixture's drawn label field applies an edit" applied ipc smoke invokeInstance window vgs.settings applyField '{"id":"acme.probe","key":"label","value":"via-field"}'
expect_poll "the window reads back the setting the field wrote" '"via-field"' manager_label
manager_size() { settings_rows | py_reply 'import json,sys; print(json.dumps([r["settings"]["size"] for r in json.load(sys.stdin) if r["id"]=="acme.probe"][0]))'; }
expect "the fixture's drawn slider applies a value" applied ipc smoke invokeInstance window vgs.settings applyField '{"id":"acme.probe","key":"size","value":20}'
expect_poll "the window reads back the slider's value" 20 manager_size
expect "a number past its max is refused" "refused: setting=size want=at-most:40" ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"size","value":41}'
expect "the window refuses a setting the manifest does not declare" "refused: setting=absent undeclared" ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"absent","value":"x"}'
expect "the window refuses another type for a setting with no schema entry" "refused: setting=tags want=list" ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"tags","value":"x"}'
expect "a later write clears the refusal" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"size","value":12}'

# Plugins is always on (its manifest's `alwaysOn`): its own page draws no
# Enabled switch, and the core refuses its disable from the window, the IPC,
# the command line and a `disabledPlugins` row alike, so it stays enabled
# with its window open and its plug in the bar. The fixture, which sets no
# `alwaysOn`, is the control: the same window toggle, IPC call, command and
# row disable it.
expect "the window opens its own page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.settings
expect_poll "its own page is open" '"vgs.settings"' settings_page
enabled_switch() { ipc smoke namedWindowGeometry window vgs.settings Switch settings-enabled | py_reply 'import sys; print("drawn" if sys.stdin.read().startswith("[") else "absent")'; }
expect_poll "its own page draws no Enabled switch" absent enabled_switch
expected_errors+=('settings: vgs\.settings/action:enable refused: enabled=vgs\.settings reason=always-on')
expect "the window's toggle is refused for its own plugin" "refused: enabled=vgs.settings reason=always-on" ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["vgs.settings", false]}'
expect "the IPC refuses to disable the Settings plugin" "refused: enabled=vgs.settings reason=always-on" ipc shell setPluginEnabled vgs.settings false
cli_disable() { local out status=0; out="$("${shell_env[@]}" "$repo/bin/vgshell" plugin disable "$1" 2>&1)" || status=$?; printf '%s exit=%s\n' "${out%%$'\n'*}" "$status"; }
expect "vgshell plugin disable refuses the Settings plugin" "vgshell: refused: refused: enabled=vgs.settings reason=always-on exit=1" cli_disable vgs.settings
disabled_row() { # IDS...: the user file's disabledPlugins, written as given
  python3 - "$user_file" "$@" <<'PY'
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
d["disabledPlugins"] = [i for i in d.get("disabledPlugins", []) if i not in ("vgs.settings", "acme.probe")] + sys.argv[2:]
json.dump(d, open(p + ".tmp", "w"), indent=2)
os.replace(p + ".tmp", p)
PY
}
expect_poll "listPlugins reads the Settings plugin enabled after the refusals" True plugin_enabled vgs.settings
expect "the Settings window stays open after the refusals" 1 window_count Plugins
geometry expect_poll "the plug stays in every bar after the refusals" True gear_placed
expect "the window toggles the fixture off, the control" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.probe", false]}'
expect_poll "control: the window's toggle disables the fixture" False plugin_enabled acme.probe
expect "the window toggles the fixture back on" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.probe", true]}'
expect "control: the IPC disables the fixture" ok ipc shell setPluginEnabled acme.probe false
expect_poll "control: listPlugins reads the fixture disabled by the IPC" False plugin_enabled acme.probe
expect "the IPC enables the fixture again" ok ipc shell setPluginEnabled acme.probe true
expect "control: vgshell plugin disable disables the fixture" "ok exit=0" cli_disable acme.probe
expect_poll "control: listPlugins reads the fixture disabled by the command" False plugin_enabled acme.probe
expect "the IPC enables the fixture after the command" ok ipc shell setPluginEnabled acme.probe true
expect_poll "listPlugins reads the fixture enabled before the row" True plugin_enabled acme.probe
disabled_row vgs.settings acme.probe
expect_poll "control: a disabledPlugins row naming both disables the fixture" False plugin_enabled acme.probe
expect "the same disabledPlugins row leaves the Settings plugin enabled" True plugin_enabled vgs.settings
expect "the Settings window stays open beside the row" 1 window_count Plugins
disabled_row
expect_poll "the fixture is enabled again once the row is gone" True plugin_enabled acme.probe
expect_poll "the fixture's service is built again" True record_exists acme.probe
expect "the Settings window hides after the refusals" ok ipc shell hide window vgs.settings
expect_poll "the Settings window is gone after the refusals" 0 window_count Plugins

# The last checks use a disposable Bar with a fixed builtin. Restore the
# user file and stock tree after its move and cleanup cycles.
local manager_builtin_entry="$sandbox/shell-manager-builtin-entry.json"
manager_builtin_services() {
  ipc shell built | py_reply 'import json,sys; print(json.dumps(sorted(r["id"] for r in json.load(sys.stdin).get("service", []))))'
}
local manager_services_before
manager_services_before="$(manager_builtin_services)" || { fail "manager: the built services could not be read"; return 1; }
cp -- "$user_file" "$manager_builtin_entry"
copy_fixed_builtin_tree manager-builtin || { fail "manager: fixed builtin tree could not be prepared"; return 1; }
stop_shell || return 1
user_config_write fixed_builtin_layout "$user_file" || { fail "manager: fixed builtin profile could not be written"; return 1; }
start_shell "$sandbox/tree-manager-builtin" "$sandbox/manager-builtin.log" || return 1
expect_builtins "the disposable bar registers the fixed item" '["vgs.bar/fixed-item"]'
geometry read_bar_settled "the fixed-item bar maps and reserves its top space"
expect_poll "the disposable shell has built the same services before cleanup checks" "$manager_services_before" manager_builtin_services

# Builtin presence is the ordinary layout entry. Test writes use the same
# section lists as external configuration edits and preserve plugin entries.
bar_builtin_present() { # ID true|false SECTION
  python3 - "$home/.config/vgshell/shell.json" "$1" "$2" "$3" <<'PYREAD'
import json, os, sys
path, ident, present, section = sys.argv[1:]
doc = json.load(open(path))
layout = doc["bar"]["layout"]
for key in ("left", "center", "right"):
    layout[key] = [entry for entry in layout[key] if entry["id"] != ident]
if present == "true": layout[section].insert(0, {"id": ident})
with open(path + ".tmp", "w") as out: json.dump(doc, out)
os.replace(path + ".tmp", path)
PYREAD
}
expect "a foreign builtin ID cannot move" "unknown: other.bar/fixed-item" ipc shell movePluginWidget other.bar/fixed-item left 0
expect "an unadvertised builtin ID cannot move" "unknown: vgs.bar/unknown" ipc shell movePluginWidget vgs.bar/unknown left 0
expect "the fixed item can move through the ordinary API" ok ipc shell movePluginWidget vgs.bar/fixed-item left 0
expect_builtins "moving the fixed item keeps its registration ID" '["vgs.bar/fixed-item"]'
expect "the moved fixed item still displays its catalogue label" '"Fixed item"' ipc smoke readDescendant "$(bar_key)" vgs.bar/fixed-item BarItem text
expect "the fixed item returns to center through the ordinary API" ok ipc shell movePluginWidget vgs.bar/fixed-item center 0

# Each bar stays alive while its built-ins change. The pending callbacks
# must describe only its current capability holds and live built-ins.
bar_cleanup_balanced() {
  ipc shell built | py_reply 'import json,sys; d=json.load(sys.stdin); bars=[rows for key,rows in d.items() if key.startswith("bar:")]; print(len(bars)==int(sys.argv[1]) and all(len([r for r in rows if r["id"]=="vgs.bar"])==1 and all(r["pendingCleanups"]==len(r["capabilities"])+sum(b["origin"]=="plugin" for b in rows) for r in rows if r["id"]=="vgs.bar") for rows in bars))' "$monitors"
}
builtin_builds_before="$(builds)"
for builtin_cycle in {1..12}; do
  bar_builtin_present vgs.bar/fixed-item false center
  expect_builtins "built-in cleanup cycle $builtin_cycle removes the fixed item" '[]'
  expect_poll "built-in cleanup cycle $builtin_cycle keeps only live callbacks" True bar_cleanup_balanced
  bar_builtin_present vgs.bar/fixed-item true center
  expect_builtins "built-in cleanup cycle $builtin_cycle restores the fixed item" '["vgs.bar/fixed-item"]'
  expect_poll "built-in cleanup cycle $builtin_cycle forgets released callbacks" True bar_cleanup_balanced
  expect "built-in cleanup cycle $builtin_cycle preserves the bar lifetime" "$builtin_builds_before" builds
done
# A layout change can remap the fixture bar. Wait for its last remap
# before restoring the stock configuration and shell.
expect_poll "every monitor holds its bar surface again after the cleanup cycles" "$monitors" bar_count
stop_shell || return 1
user_config_restore "$manager_builtin_entry" || { fail "manager: the stock profile could not be restored"; return 1; }
start_shell "$repo" "$sandbox/manager-builtin-stock-restored.log" || return 1
expect_poll "every monitor holds its stock bar surface again" "$monitors" bar_count
