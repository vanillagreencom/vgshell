# Settings edits and the dispatch queue. The Settings window opens from a
# real click on the gear, so the compositor gives its window the keyboard,
# and a click on a text field gives that field keyboard focus. A write is
# published once: its own file notification is read and found identical.
# An unrelated change keeps an edit in progress: the same drawn field, its
# focus, its text and its cursor. The plug leaves the bar again at the
# end, as the harness started it. A plugin's page opens on Settings, and its tab strip shows
# Details and returns by the pointer and by the keyboard; a copy that opens
# on Details is the control. Settings opens with Needs attention, which
# holds the required steps and tools that need the user and draws nothing
# without one; an extra stands beside its setting or in Extras, and facts
# stay in Details. The list counts that work, and every page
# opens on Settings. A summonable plugin's page draws Open, which
# opens the plugin's window or panel through the manager. A mouse drag leaves a page where it was, while a wheel notch and
# Tab scroll it, and a two-finger swipe moves it as far as GTK moves a list. The
# first action of Needs attention is the page's one filled button, and a
# step whose screen lacks a command it needs still
# offers it, whose press asks for the command. Dispatches asked for back to back run in order behind one
# process, the queue has a bound, and a process that cannot start does not
# stop the queue.
# A setting description's link opens its address through the desktop open
# route, by the pointer and by Return, into a stand-in that records it.
# A page reference in a description opens the page and tab it names; a
# Settings copy whose window opens no page for one is the control.
# A page reference after prose in a setting's info dialog closes the
# dialog and opens Sounds in the System window. A summon that names a tab
# opens the plugin page on that tab. A Settings copy that drops both is
# the control.
# A step's reference on the plugin being edited waits for the unsaved edit
# prompt. Cancel keeps the draft and the warning's exact retry destination.
# The Bar's Open with select reads the browser profiles when it opens, and
# a calendar day opens in the profile chosen.
# The disabled Jarvis page's Home folder field, fed by the homes Jarvis
# publishes, draws no control and says once why, and its Voice
# field retains its attached guidance while voices are unreported. Its Voice
# provider field offers ElevenLabs in words.
# The window takes the shown page's height on each page or tab change at
# its top-left corner, and every listed plugin's Details ends inside it or
# shows the scroll area's bottom edge cue; a page past the cap holds the
# window at the cap and scrolls.
# The plugin list, the tallest page, maps with its top at the pinned top
# and its height at the cap, its frame inside the work area under the bar,
# which a box the room gave without the reserved area, the control, does
# not. The window keeps that top at each tab of a plugin page, read from
# Hyprland at each tab and during each change and in the frames the nested
# output draws through each change with slowed window animations; the same
# change sent as two requests, the control, draws a frame with the top
# moved.
# Boxed inputs on every listed plugin's Settings page and the safely
# mounted Sounds pane use FormRow's allocation. Shortcut tools stay on the
# first line beyond the keys. The Plugins shortcut takes focus so its tools
# show. Caps stay inside the actual box. Controls plant defects in those real
# geometry readings to prove the judge refuses them.
# loads: bin/vgshell-tui -- a load past a process the row runs, or a copy
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- a load past a process the row runs, or a copy
# loads: shell/Hosts/SummonHost.qml shell/Hosts/SummonLayer.qml shell/Hosts/AppWindow.qml shell/Hosts/PaneHost.qml shell/Hosts/PluginSlot.qml shell/shell.qml -- a startup file the row observes
# loads: shell/plugins/*/manifest.json -- a catalog read of every plugin's manifest
# loads: scripts/smoke/fixtures/browsers/* -- a fixture a harness function the row calls starts or reads
set -euo pipefail
leak_plugin_setup acme.status false acme.probe true acme.bare true vgs.themes true || { fail "settings: fixture precondition failed"; return 1; }
expect_poll "the shared fixture is built before its dependent reads" True record_exists acme.probe
click_centre "$(bar_key)" vgs.settings || fail "the click on the gear failed"
expect_poll "the gear's click opens the Settings window" open settings_open

# Read actual boxes in their nearest FormRow coordinates; composite input
# internals are measured only through their outer owner by Probe.qml.
settings_inputs_judge() {
  py_reply '
import json,sys
rows=json.load(sys.stdin)
minimum=int(sys.argv[1]); defect=sys.argv[2]
if not isinstance(rows,list) or len(rows) < minimum:
    print("coverage-missing")
    sys.exit(0)
if defect:
    candidates=[r for r in rows if not defect.startswith("tool") or r["tools"]]
    if not candidates:
        print("control-unreached")
        sys.exit(0)
    row=candidates[0]
    if defect == "box": row["box"][2] += 1
    elif defect == "tool":
        row["tools"][0][0]=row["box"][0]
        row["tools"][0][1]=row["box"][1]
    elif defect == "cap":
        candidates=[r for r in rows if r["caps"]]
        if not candidates:
            print("control-unreached")
            sys.exit(0)
        candidates[0]["caps"][0][0]=candidates[0]["box"][0]-1
close=lambda a,b: abs(a-b) <= 0.5
for row in rows:
    x,y,w,h=row["box"]
    if not close(x,row["start"]) or not close(w,row["allocation"]) or w <= 0 or h <= 0:
        print("box-misaligned")
        break
    # The tools stay inside the first line, beyond the keys.
    keys_end=max([cx+cw for cx,cy,cw,ch in row["caps"]], default=x)
    if any(tx < keys_end-0.5 or tx+tw > x+w+0.5 or ty < y-0.5 or ty+th > y+h+0.5 for tx,ty,tw,th in row["tools"]):
        print("tool-overlap")
        break
    if any(cx < x-0.5 or cy < y-0.5 or cx+cw > x+w+0.5 or cy+ch > y+h+0.5 for cx,cy,cw,ch in row["caps"]):
        print("cap-overflow")
        break
else:
    print("aligned")' "${1:-0}" "${2:-}"
}
settings_inputs_read() {
  local reading
  reading="$(ipc smoke settingsInputGeometry "$1" "$2")" || return
  [[ $reading == \[* ]] || { printf 'unread=%s\n' "$reading"; return; }
  printf '%s\n' "$reading" >"$smoke_log_dir/settings-inputs-${4:-$2}.json" || return
  printf '%s\n' "$reading" | settings_inputs_judge "${3:-0}" "${5:-}"
}

# The window opens on the plugin list, the tallest page, which the window
# host maps at the cap, `size.window.tallHeightShare` of the monitor's
# height, or the room under the pinned top when that is less
# (OverlayState.windowRoom). The layer's window rule maps it with its top
# at `size.window.topShare` of the monitor's height, so the window's frame
# stays below the bar and above the bottom edge. The control hands the
# judge the box the room gave before it read the reserved area: the
# monitor's height less the gutter a side, centred on the work area, which
# draws its frame under the bar.
# plugins_monitor: the Plugins window's monitor in logical pixels, as
# {"y", "height", "top", "bottom"}: its position, its height (the mode's
# width on an odd transform) and its reserved top and bottom edges.
plugins_monitor() {
  local monitor
  monitor="$(window_of Plugins monitor)" || return
  [[ $monitor == \[* ]] || { printf 'monitor-%s\n' "$monitor"; return; }
  hypr -j monitors | py_reply 'import json,sys; m=[m for m in json.load(sys.stdin) if m["id"] == json.loads(sys.argv[1])[0]]; print(json.dumps({"y": m[0]["y"], "height": (m[0]["width"] if m[0]["transform"] % 2 == 1 else m[0]["height"]) / m[0]["scale"], "top": m[0]["reserved"][1], "bottom": m[0]["reserved"][3]}) if len(m) == 1 else "monitors=%d" % len(m))' "$monitor"
}
# frame_room [BOX]: `inside` when the Plugins window's frame, its box grown
# by the border Hyprland draws on each side, lies at or below its monitor's
# work-area top and at or above the monitor's bottom edge less the reserved
# bottom, else `under-bar` when the frame's top is above the work-area top,
# else `past-bottom`. BOX, as [x, y, w, h], stands in for the client's box,
# for the control.
frame_room() {
  local box mon border
  if [[ $# -gt 0 ]]; then box="$1"; else box="$(one_window Plugins)" || return; fi
  [[ $box == \[* ]] || { printf 'client-%s\n' "$box"; return; }
  mon="$(plugins_monitor)" || return
  [[ $mon == \{* ]] || { printf '%s\n' "$mon"; return; }
  border="$(hypr -j getoption general:border_size | py_reply 'import json,sys; print(json.load(sys.stdin)["int"])')" || return
  [[ $border =~ ^[0-9]+$ ]] || { printf 'border-%s\n' "$border"; return; }
  printf '%s\n' "$box" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); m=json.loads(sys.argv[1]); b=int(sys.argv[2]); top=m["y"] + m["top"]; print("inside" if y - b >= top and y + h + b <= m["y"] + m["height"] - m["bottom"] else "under-bar" if y - b < top else "past-bottom")' "$mon" "$border"
}
# old_room_box: the Plugins client's x and width, at the height the room
# gave without the reserved area, the monitor's height less the gutter a
# side, centred on the work area's middle as Hyprland's `center` rule
# places a window.
old_room_box() {
  local box mon gutter
  box="$(one_window Plugins)" || return
  [[ $box == \[* ]] || { printf 'client-%s\n' "$box"; return; }
  mon="$(plugins_monitor)" || return
  [[ $mon == \{* ]] || { printf '%s\n' "$mon"; return; }
  gutter="$(ipc smoke themeValue size.window.gutter)" || return
  [[ $gutter =~ ^[0-9]+$ ]] || { printf 'gutter-%s\n' "$gutter"; return; }
  printf '%s\n' "$box" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); m=json.loads(sys.argv[1]); g=int(sys.argv[2]); tall=m["height"] - 2 * g; middle=m["y"] + m["top"] + (m["height"] - m["top"] - m["bottom"]) / 2; print(json.dumps([x, middle - tall / 2, w, tall]))' "$mon" "$gutter"
}
# pinned_box: the Plugins window's [top, height] wanted on its monitor,
# from the tokens and j/monitors apart from OverlayState: the top at
# `size.window.topShare` of the monitor's height, rounded half up as the
# window rule's `rint` rounds it, and at most `size.window.tallHeightShare`
# of that height, or the room from the top to the monitor's bottom less
# the reserved bottom and the gutter when that is less; else a state word.
pinned_box() {
  local mon top cap gutter
  mon="$(plugins_monitor)" || return
  [[ $mon == \{* ]] || { printf '%s\n' "$mon"; return; }
  top="$(ipc smoke themeValue size.window.topShare)" || return
  cap="$(ipc smoke themeValue size.window.tallHeightShare)" || return
  gutter="$(ipc smoke themeValue size.window.gutter)" || return
  printf '%s\n' "$mon" | py_reply 'import json,math,sys; m=json.load(sys.stdin); s,c,g=float(sys.argv[1]),float(sys.argv[2]),int(sys.argv[3]); top=math.floor(s * m["height"] + 0.5); print(json.dumps([top, min(math.floor(c * m["height"]), math.floor(m["height"] - m["bottom"] - g) - top)]))' "$top" "$cap" "$gutter"
}
# pinned_now: the Plugins client's [top, height], its top in its
# monitor's logical pixels, as Hyprland holds them now.
pinned_now() {
  local box mon
  box="$(one_window Plugins)" || return
  [[ $box == \[* ]] || { printf 'client-%s\n' "$box"; return; }
  mon="$(plugins_monitor)" || return
  [[ $mon == \{* ]] || { printf '%s\n' "$mon"; return; }
  printf '%s\n' "$box" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); m=json.loads(sys.argv[1]); print(json.dumps([y - m["y"], h]))' "$mon"
}
plugins_monitor_reserves_top() { plugins_monitor | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["top"] > 0))'; }
# pinned_match: `pinned` once the Plugins client holds pinned_box's top
# and height, else both readings.
pinned_match() {
  local want now
  want="$(pinned_box)" || return
  now="$(pinned_now)" || return
  [[ $now == "$want" ]] && echo pinned || echo "now=$now want=$want"
}
expect_poll "the plugin list maps at the pinned top, at the cap" pinned pinned_match
pinned_list="$(pinned_box)" || pinned_list=unread
[[ $pinned_list == \[* ]] || fail "the Plugins window's pinned top and cap: got $pinned_list"
expect "the plugin list maps with its frame below the bar and above the bottom edge" inside frame_room
expect "the bar reserves a top edge on the window's monitor" true plugins_monitor_reserves_top
old_box="$(old_room_box)" || old_box=unread
expect "control: the list sized without the reserved area draws its frame under the bar" under-bar frame_room "$old_box"
expect "the window opens the fixture's page" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "the page draws the fixture's fields again" '[9, 0]' page_fields

# A setting description's link opens its address through the desktop open
# route by the pointer and by Return. `gio open` reaches the device fakes'
# stand-in (scripts/smoke/devices.sh), which records its argv, so no
# browser starts and nothing leaves the sandbox; the row reads the calls
# made since it began. The description line spans the field's
# value column while its words, the link's alone, start at its left edge,
# so the pointer goes 8 px into the line and clicks once the link reads
# it on its words. Two Tabs from the Gap field's editor, focused with its
# own value so no edit begins, pass the Compact switch to the link.
expect "the shell resolves gio to the device stand-in" "$shim/gio" shell_resolves gio
link_before="$(device_calls gio | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')" || link_before=0
device_reply gio 0 "" open https://example.invalid/compact
link_opens() { device_calls gio | py_reply 'import json,sys; print(json.dumps([" ".join(c) for c in json.load(sys.stdin)[int(sys.argv[1]):]]))' "$link_before"; }
link_focus() { ipc smoke focused window vgs.settings | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[:2]))'; }
link_click() {
  local rect last="" x y
  # The opened page slides in, so the link's box is read until two reads
  # 100 ms apart agree.
  for _ in $(seq 1 50); do
    rect="$(ipc smoke windowGeometry window vgs.settings LinkText "$1")" || return 1
    [[ $rect == \[* && $rect == "$last" ]] && break
    last="$rect"
    sleep 0.1
  done
  [[ $rect == \[* && $rect == "$last" ]] || { echo "link_click: no still link $1: $rect" >&2; return 1; }
  rect="$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps([r[0], r[1], 16, r[3]]))' "$rect")" || return 1
  read -r x y < <(at_centre window:Plugins "$rect") || return 1
  hover "$((x + 1))" "$y" || return 1
  expect_poll "the pointer on the $1 link reaches its words" true ipc smoke readMatchingDescendant window vgs.settings LinkText text "$1" hoveredLink
  click "$x" "$y"
}
link_click "Compact guide" || fail "the click on the Compact guide link failed"
expect_poll "a click on a description link opens its address" '["open https://example.invalid/compact"]' link_opens
gap_rect="$(ipc smoke invokeInstance window vgs.settings holdField '{"id":"acme.probe","key":"gap","text":"4"}')" || gap_rect=unread
[[ $gap_rect == \[* ]] || fail "the Gap field's editor takes the keyboard: got $gap_rect"
type_keys -k Tab -k Tab || fail "tabbing from the Gap field to the Compact guide link failed"
expect_poll "the Compact guide link is the Tab stop after the Compact switch" '["LinkText", "Compact guide"]' link_focus
type_keys -k Return || fail "pressing Return on the Compact guide link failed"
expect_poll "Return on a description link opens its address" '["open https://example.invalid/compact", "open https://example.invalid/compact"]' link_opens

# A page reference in a setting's description (LinkText) opens the page it
# names on the tab it names. A disposable fixture's one field carries the
# reference at its description's start, to the bare fixture's Details, so
# link_click reaches its words. The control, at the row's end, is the
# Settings copy whose window opens no page for a reference: the same click
# leaves the fixture's page shown. It is read after the pointer has left
# the link, a motion the window takes after the click.
page_link_fixture="$home/.config/vgshell/plugins/acme.page-link"
page_link_text='[Bare page](page:acme.bare/Details) holds the rest'
page_info_text='The cue is set on the [Sounds page](page:vgs.sounds).'
page_step_text='[Check step](page:acme.status/Settings/check) needs the user'
page_fact_text='[Note row](page:acme.status/Details/note) is a Details row'
page_keys_text='[Plugins keys](page:vgs.settings/Settings/Keys) are its shortcuts'
page_link_add() {
  mkdir -- "$page_link_fixture" || return 1
  cp -- "$repo/scripts/smoke/fixtures/plugins/acme.bare/Service.qml" "$page_link_fixture/Service.qml" || return 1
  python3 - "$repo/scripts/smoke/fixtures/plugins/acme.bare/manifest.json" "$page_link_fixture/manifest.json" "$page_link_text" "$page_info_text" "$page_step_text" "$page_fact_text" "$page_keys_text" <<'PYLINK'
import json,sys
from pathlib import Path
manifest=json.loads(Path(sys.argv[1]).read_text())
manifest.update(id="acme.page-link",name="Page link fixture",requirements=[],settings={"on":False,"step":False,"fact":False,"shortcuts":False},
    schema={"on":{"type":"boolean","label":"On","description":sys.argv[3],"info":sys.argv[4]},
        "step":{"type":"boolean","label":"Step","description":sys.argv[5]},
        "fact":{"type":"boolean","label":"Fact","description":sys.argv[6]},
        "shortcuts":{"type":"boolean","label":"Shortcuts","description":sys.argv[7]}})
with Path(sys.argv[2]).open("x") as file:
    json.dump(manifest,file)
PYLINK
}
page_link_add || fail "the page link fixture could not be written"
rescan "a rescan picks the page link fixture"
expect "the window opens the page link fixture" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "the page link fixture's page shows" '"acme.page-link"' settings_page
link_click "$page_link_text" || fail "the click on the page reference failed"
expect_poll "a click on a page reference opens the page it names" '"acme.bare"' settings_page
expect_poll "a page reference opens the tab it names" Details settings_tab_text
# A row reference marks the destination label. Opening the same page
# without a row clears the mark. The status fixture, which rows/status.sh
# left disabled, publishes both rows for it and is disabled again after.
reveal_key() { ipc smoke readDescendant window vgs.settings PluginPage revealing; }
reveal_mark() {
  ipc smoke itemValues window vgs.settings InfoButton text,visible,referenced |
    jq -c --arg text "$1" '[.[] | select(.visible and .text == $text) | .referenced]'
}
expect "enabling the status fixture for its row references is allowed" ok ipc shell setPluginEnabled acme.status true
expect_poll "the status fixture's service answers for its row references" '"ok"' ipc smoke readInstance service acme.status startReply
expect "the fixture publishes a step that needs the user" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Needs setup","action":true}'
expect "the fixture publishes its note" ok ipc acme.status invoke set 'note="A note"'
# reveal_step KEY: the row of setup work KEY and whether its label alone is
# marked. reveal_field: the labels of the page's marked rows.
reveal_step() { ipc smoke setupWarningDestination vgs.settings "$1" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
reveal_field() { ipc smoke itemValues window vgs.settings Field label,visible,referenced | py_reply 'import json,sys; print(json.dumps([r["label"] for r in json.load(sys.stdin) if r["visible"] and r["referenced"]]))'; }
expect "the window opens the page link fixture for its step reference" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "the page link fixture's page shows again" '"acme.page-link"' settings_page
link_click "$page_step_text" || fail "the click on the step reference failed"
expect_poll "a step reference opens its plugin's page" '"acme.status"' settings_page
expect_poll "a step reference opens Settings" Settings settings_tab_text
expect_poll "the page shows the step the reference names" '"check"' reveal_key
expect_poll "the step's label in Needs attention is marked" '{"key": "check", "referenced": true}' reveal_step check
expect "the window opens the page link fixture for its Details row reference" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "the page link fixture's page shows once more" '"acme.page-link"' settings_page
link_click "$page_fact_text" || fail "the click on the Details row reference failed"
expect_poll "a Details row reference opens its plugin's page" '"acme.status"' settings_page
expect_poll "a Details row reference opens Details" Details settings_tab_text
expect_poll "the page shows the Details row the reference names" '"note"' reveal_key
expect_poll "the Details row's label is marked" '["Note"]' reveal_field
expect "disabling the status fixture after its row references is allowed" ok ipc shell setPluginEnabled acme.status false
# The always-on Plugins service registers its toggle even when the other
# plugins are off, so the link reaches a live shortcut.
expect "the window opens the page link fixture for its Keys reference" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "the page link fixture's page shows for the Keys reference" '"acme.page-link"' settings_page
link_click "$page_keys_text" || fail "the click on the Keys reference failed"
expect_poll "a Keys reference opens its plugin's page" '"vgs.settings"' settings_page
expect_poll "a Keys reference opens Settings" Settings settings_tab_text
expect_poll "the page shows the Keys section the reference names" '"Keys"' reveal_key
expect_poll "the Keys heading is marked" '[true]' reveal_mark Keys
expect_poll "the Keys section shows the registered Plugins shortcut" '"Open or close Plugins"' ipc smoke scopedItemRead window vgs.settings Section Keys KeyField label
expect "the page opens again with no row named" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.settings
expect_poll "an open without a row shows none" '""' reveal_key
expect_poll "the Keys heading returns to its resting state" '[false]' reveal_mark Keys

# A page reference after prose in a setting's info dialog opens the Sounds
# pane in the System window, and the dialog closes. Settings keeps the
# fixture page. The control, at the row's end, is the Settings copy whose
# field drops the dialog's link. The System holder starts disabled in the
# sandbox, so both proofs enable it and restore its state afterwards.
# settings_shown: the window's shownPage, the page and its tab.
settings_shown() { ipc smoke readInstance window vgs.settings shownPage; }
# Open the displayed semantic label, not its accessible "About" name.
settings_help_open() { settings_press --type SemanticLabel "$1" "${2:-SettingField}" "${3:-$1}"; }
# info_link_shown TITLE PAGE: whether the label's current modal draws the
# unique paragraph whose parsed destination is PAGE.
info_link_shown() { ipc smoke helpParagraphGeometry window vgs.settings "$1" "$2" | py_reply 'import sys; value=sys.stdin.read().strip(); print("shown" if value.startswith("[") else "absent" if value == "absent" else value)'; }
# info_link_click TITLE PAGE: click the actual popup's
# link words only after their box settles and they report the pointer.
info_link_click() {
  local title="$1" page="$2"
  local paragraph box linked rect="" last="" settled=false point x y failed_before="$failures"
  # helpParagraphGeometry gives the whole paragraph in the modal window's
  # frame, which at_centre places with its compositor layer.
  # linkBox is local to LinkText. Add its origin once and keep its size.
  # A link the dialog wraps holds a gap at its box's centre, so the click
  # aims at its first laid-out span (LinkText.underlined) on its line.
  local spans pitch
  for _ in $(seq 1 50); do
    paragraph="$(ipc smoke helpParagraphGeometry window vgs.settings "$title" "$page")" || return 1
    linked="$(ipc smoke helpParagraphRead window vgs.settings "$title" "$page" linked)" || return 1
    box="$(ipc smoke helpParagraphRead window vgs.settings "$title" "$page" linkBox)" || return 1
    spans="$(ipc smoke helpParagraphRead window vgs.settings "$title" "$page" underlined)" || return 1
    pitch="$(ipc smoke helpParagraphRead window vgs.settings "$title" "$page" linePitch)" || return 1
    if [[ $linked == true && $paragraph == \[* && $box == \{* ]]; then
      rect="$(printf '%s\n' "$paragraph" | py_reply '
import json,sys
r=json.load(sys.stdin); b=json.loads(sys.argv[1])
try: spans, pitch = json.loads(sys.argv[2]), float(sys.argv[3])
except (ValueError, TypeError): spans, pitch = [], 0
if spans and pitch > 0 and spans[0]["right"] > spans[0]["left"]:
    s=spans[0]; print(json.dumps([r[0] + s["left"], r[1] + s["line"] * pitch, s["right"] - s["left"], pitch]))
else:
    print(json.dumps([r[0] + b["x"], r[1] + b["y"], b["width"], b["height"]]) if b["width"] > 0 and b["height"] > 0 else "empty-link")' "$box" "$spans" "$pitch")" || return 1
    else
      rect="$linked/$paragraph/$box"
    fi
    [[ $rect == \[* && $rect == "$last" ]] && { settled=true; break; }
    last="$rect"
    sleep 0.1
  done
  [[ $settled == true ]] || { echo "info_link_click: no still link in the info dialog: $rect" >&2; return 1; }
  point="$(at_centre vgs:dialog "$rect")" || return 1
  read -r x y <<<"$point" || return 1
  hover "$x" "$y" || return 1
  expect_poll "the info dialog's paragraph reports a link" true ipc smoke helpParagraphRead window vgs.settings "$title" "$page" linked || return 1
  [[ $failures -eq $failed_before ]] || return 1
  expect_poll "the pointer reaches the info dialog's link words" true ipc smoke helpParagraphRead window vgs.settings "$title" "$page" hoveredLink || return 1
  [[ $failures -eq $failed_before ]] || return 1
  click "$x" "$y"
}
# Sounds lists enabled event producers. This passive fixture declares the
# input measured here; no play or test action is invoked.
settings_info_sounds_fixture="$home/.config/vgshell/plugins/acme.sounds"
settings_info_sounds_config="$sandbox/rows/settings-info-sounds-config.json"
settings_info_sounds_installed=false
settings_info_sounds_was="$(plugin_enabled acme.sounds)" || { fail "the info link sound fixture's enablement is unreadable"; return 1; }
[[ $settings_info_sounds_was == True || $settings_info_sounds_was == False || $settings_info_sounds_was == absent ]] || { fail "the info link sound fixture's enablement is invalid"; return 1; }
cp -- "$home/.config/vgshell/shell.json" "$settings_info_sounds_config" || { fail "the info link sound fixture's configuration could not be retained"; return 1; }
if [[ $settings_info_sounds_was == absent ]]; then
  [[ ! -e $settings_info_sounds_fixture && ! -L $settings_info_sounds_fixture ]] || { fail "the unlisted info link sound fixture already has a directory"; return 1; }
  install_plugin_copy acme.sounds acme.sounds "Acme sounds" || { fail "the info link sound fixture could not be installed"; return 1; }
  settings_info_sounds_installed=true
  rescan "a rescan discovers the passive info link sound fixture"
  expect_poll "the passive info link sound fixture is listed" True plugin_known acme.sounds
fi
leak_plugin_setup acme.sounds true || { fail "the passive info link sound fixture could not be enabled"; return 1; }
expect_poll "the passive info link sound fixture builds" True record_exists acme.sounds
settings_info_sound_event() { ipc smoke readInstance service acme.sounds events | py_reply 'import json,sys; rows=json.load(sys.stdin); print(isinstance(rows,list) and any(row["id"] == "acme.sounds" and row["event"] == "ping" for row in rows))'; }
expect_poll "the passive fixture contributes its declared Ping event" True settings_info_sound_event
settings_info_system_was="$(plugin_enabled vgs.system)" || { fail "the info link fixture's System enabled state is unreadable"; return 1; }
[[ $settings_info_system_was == True || $settings_info_system_was == False ]] || { fail "the info link fixture's System enabled state is not boolean"; return 1; }
expect "enabling the System window for the info link is allowed" ok ipc shell setPluginEnabled vgs.system true
expect_poll "the System window is enabled for the info link" True plugin_enabled vgs.system
expect "the window opens the page link fixture for its info dialog" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "the page link fixture's page shows for its info dialog" '"acme.page-link/Settings"' settings_shown
settings_help_open On || fail "the click on the On field's help label failed"
expect_poll "the On field's info dialog draws its page reference after prose" shown info_link_shown On vgs.sounds
expect_poll "no pane is mounted before the info dialog's Sounds link click" '[]' window_panes
info_link_click On vgs.sounds || fail "the click on the info dialog's page reference failed"
expect_poll "a page reference in an info dialog closes the dialog" absent info_link_shown On vgs.sounds
expect_poll "a page reference in an info dialog opens the Sounds pane" '["vgs.sounds"]' window_panes
expect_poll "Sounds boxed inputs share their row allocation" aligned settings_inputs_read window vgs.system 1 sounds-info-link
expect "opening the Sounds pane keeps the fixture's Settings page" '"acme.page-link/Settings"' settings_shown
expect "the System window hides after the info dialog's Sounds link" ok ipc shell hide window vgs.system
expect_poll "the System window is gone after the info dialog's Sounds link" 0 window_count 'System Settings'
expect_poll "no pane remains after hiding the info dialog's Sounds destination" '[]' window_panes
if [[ $settings_info_system_was == True ]]; then settings_info_system_want=true; else settings_info_system_want=false; fi
expect "the info link restores the System window's enablement" ok ipc shell setPluginEnabled vgs.system "$settings_info_system_want"
expect_poll "the System window's enablement is as the info link found it" "$settings_info_system_was" plugin_enabled vgs.system
if [[ $settings_info_sounds_was == True ]]; then settings_info_sounds_want=true; else settings_info_sounds_want=false; fi
leak_plugin_setup acme.sounds "$settings_info_sounds_want" || { fail "the info link sound fixture's enablement could not be restored"; return 1; }
user_config_restore "$settings_info_sounds_config" || { fail "the info link sound fixture's configuration could not be restored"; return 1; }
expect "the configuration before the passive sound fixture is restored" ok ipc shell reloadConfig
if [[ $settings_info_sounds_installed == true ]]; then
  rm -rf -- "${settings_info_sounds_fixture:?}"
  rescan "a rescan removes the temporary info link sound fixture"
  expect_poll "the temporary info link sound fixture is absent again" False plugin_known acme.sounds
else
  expect_poll "the sound fixture's enablement is as the info link found it" "$settings_info_sounds_was" plugin_enabled acme.sounds
fi

# A summon that names a tab opens the page on that tab, and on Settings
# when the page has no such tab; a summon of the page shown switches its
# tab. A tab without a plugin, or one that is not text, refuses the
# summon, read at the row's end with the window hidden, since a refused
# summon drops the window (SummonHost.summon). The control, at the row's
# end, is the Settings copy whose open() drops the tab.
expect "the window opens the bare fixture's page before the tab summons" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.bare
expect_poll "the bare fixture's page shows before the tab summons" '"acme.bare/Settings"' settings_shown
expect "a summon that names a tab is accepted" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe","tab":"Details"}'
expect_poll "a summon that names a tab shows the page on that tab" '"acme.probe/Details"' settings_shown
expect "the window shows the fixture's page on Settings" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "the fixture's page shows on Settings" '"acme.probe/Settings"' settings_shown
expect "a summon of the page shown that names a tab is accepted" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe","tab":"Details"}'
expect_poll "a summon of the page shown switches to the tab it names" '"acme.probe/Details"' settings_shown
expect "a summon that names a tab the page lacks is accepted" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe","tab":"Setup"}'
expect_poll "a tab the page lacks opens Settings" '"acme.probe/Settings"' settings_shown
rm -rf -- "${page_link_fixture:?}"
rescan "a rescan drops the page link fixture"
expect "the window opens the fixture's page after the page reference" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "the fixture's page shows after the page reference" '"acme.probe"' settings_page

# The plugin page's two pages (TabPages): an opened page shows Settings and
# draws nothing of Details. A click on the Details tab shows Details alone
# and a click on the Settings tab returns. On the keyboard Ctrl+Tab steps
# the page from the back button, which keeps the keyboard, and the strip is
# the Tab stop after the title: Right and Left on it change the page, Tab
# from it enters the shown page, and Ctrl+Tab from a control there steps the
# page and hands the strip the keyboard with its ring, so no hidden control
# keeps the keys. A change of the manager's rows keeps the page, another
# plugin's page opens on Settings, where a plugin with one optional tool to
# add draws that tool's row and no line that it has no settings, on or off,
# and a page change returns the body to
# its top. A disposable fixture supplies both pages' content, independent
# of requirements or accounts on the host.
# The control, at the row's end, is a copy of the page that opens on
# Details, keeps its place and forwards no key to its pages, read by the
# same readers.
# page_shown: the page's index, then whether it draws the first field of
# Settings and the Author line of Details, the installed fixture's.
page_shown() {
  local index field listing
  index="$(settings_tab)" || return
  field="$(settings_label Label)" || return
  listing="$(settings_label Author)" || return
  printf '%s %s %s\n' "$index" "$field" "$listing"
}
page_focus() { ipc smoke focused window vgs.settings; }
focus_type() { page_focus | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
strip_focused='["Tabs","",true,true,true]'
page_top() { scroll_value contentY; }
# page_scrolled Y: reject insufficient fixture content as a setup error
# before judging scroll return. Probe.scrollTo reports the clamped position
# and both heights from the same scroll operation.
page_scrolled() {
  ipc smoke scrollTo window vgs.settings "$1" | py_reply '
import json,sys
d=json.load(sys.stdin)
wanted=int(sys.argv[1])
if not isinstance(d,list) or len(d)!=3:
    print(json.dumps({"setupError":"scroll-unavailable","reading":d}))
    sys.exit(2)
y,content,view=d
print("settings-scroll: requested=%s contentHeight=%s height=%s contentY=%s" % (wanted,content,view,y), file=sys.stderr)
if content-view < wanted:
    print(json.dumps({"setupError":"short-page","requested":wanted,"contentHeight":content,"height":view,"contentY":y}))
    sys.exit(2)
print(y)' "$1"
}
# Tab and plugin changes publish their index before Qt positions a Column's
# children. Wait on the fixture's measured range before its scroll assertion.
page_scroll_ready() {
  scroll_value contentHeight height | py_reply 'import json,sys; d=json.load(sys.stdin); print(d[0]-d[1] >= int(sys.argv[1]))' "$1"
}
# The short-page control consumes the setup category and its nonzero status.
page_scroll_short_control() {
  local got status=0
  got="$(page_scrolled 300)" || status=$?
  if [[ $status -ne 2 ]]; then printf 'unexpected-status=%s reading=%s\n' "$status" "$got"; return; fi
  printf '%s\n' "$got" | py_reply 'import json,sys; print(json.load(sys.stdin).get("setupError", "missing-category"))'
}
expect_poll "an opened page shows Settings and nothing of Details" "0 drawn absent" page_shown
expect "a plugin with settings draws no line that it has none" absent settings_label "This plugin has no settings."
settings_details
expect_poll "a click on the Details tab shows Details and nothing of Settings" "1 absent drawn" page_shown
settings_tab_click Settings || fail "the click on the Settings tab failed"
expect_poll "a click on the Settings tab returns to Settings" "0 drawn absent" page_shown
expect "the window opens the fixture's page as a key opens it" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "a page a key opens holds the keyboard on its back button" IconButton focus_type
type_keys -M ctrl -k Tab -m ctrl || fail "sending Ctrl+Tab to the back button failed"
expect_poll "Ctrl+Tab from the back button shows Details" "1 absent drawn" page_shown
expect "the back button keeps the keyboard across the page change" IconButton focus_type
type_keys -M ctrl -k Tab -m ctrl || fail "sending a second Ctrl+Tab to the back button failed"
expect_poll "Ctrl+Tab from the back button steps round to Settings" "0 drawn absent" page_shown
type_keys -k Tab -k Tab || fail "tabbing from the back button to the strip failed"
expect_poll "the strip is the Tab stop after the title, with its ring" "$strip_focused" page_focus
type_keys -k Right || fail "sending Right to the strip failed"
expect_poll "Right on the strip shows Details" "1 absent drawn" page_shown
type_keys -k Left || fail "sending Left to the strip failed"
expect_poll "Left on the strip returns to Settings" "0 drawn absent" page_shown
type_keys -k Tab || fail "tabbing from the strip into the page failed"
expect_poll "Tab from the strip enters the shown page at its first field" Select focus_type
type_keys -M ctrl -k Tab -m ctrl || fail "sending Ctrl+Tab to the page failed"
expect_poll "Ctrl+Tab from a control of the page shows Details" "1 absent drawn" page_shown
expect_poll "the strip takes the keyboard from the page that hid, with its ring" "$strip_focused" page_focus
expect "the window toggles the bare fixture off under Details" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", false]}'
expect_poll "the window's rows show the bare fixture disabled" '{"acme.bare": false, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "a change of the rows that keeps the plugin keeps its Details page" "1 absent drawn" page_shown
expect "the window toggles the bare fixture back on under Details" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", true]}'
expect_poll "the window's rows show the bare fixture enabled again" '{"acme.bare": true, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "the window opens the bare fixture's page from Details" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.bare
expect_poll "another plugin's page opens on Settings" 0 settings_tab
expect_poll "a plugin with one optional tool to add draws its row" drawn settings_label vgs-smoke-absent
expect "and no line that it has no settings" absent settings_label "This plugin has no settings."
expect "the window toggles the bare fixture off on its own page" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", false]}'
expect_poll "the window's rows show the bare fixture disabled on its page" '{"acme.bare": false, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "the disabled bare fixture's page keeps the row" drawn settings_label vgs-smoke-absent
expect "the window toggles the bare fixture back on from its page" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", true]}'
expect_poll "the window's rows show the bare fixture enabled after its page's readings" '{"acme.bare": true, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "the window opens the Jarvis page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.jarvis
expect_poll "the Jarvis page opens on Settings" 0 settings_tab
# The Jarvis Home folder field: a Select fed by the homes Jarvis publishes.
home_field() { ipc smoke invokeInstance window vgs.settings fieldChoice "{\"id\":\"vgs.jarvis\",\"key\":\"$1\"}"; }
home_off_model() { home_field home | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["model"]))'; }
expect_poll "the disabled Jarvis page keeps the custom Home folder choice" '[{"label": "Custom\u2026", "custom": true}]' home_off_model
expect "control: a field the Jarvis page lacks reads absent" absent home_field homeFolder
# Voice hides with no voices reported: its ElevenLabs guidance is a Details fact.
expect "the disabled Jarvis page hides Voice with no voices reported" absent home_field voice
# The provider Select offers all four providers, including ElevenLabs,
# whatever provider is stored.
# The fixture sets the provider on disk and restores the original file.
voice_provider() { home_field voiceProvider | py_reply 'import json,sys; print(json.dumps([o["label"] for o in json.load(sys.stdin)["model"] if o["value"] == sys.argv[1]]))' "$1"; }
cp -- "$home/.config/vgshell/shell.json" "$sandbox/settings-voice-config.json"
user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PYVOICE' || fail "the cloud voice could not be stored"
import json,sys
from pathlib import Path
value=json.loads(Path(sys.argv[1]).read_text())
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
row["voiceProvider"]="realtime"
print(json.dumps(value))
PYVOICE
expect "the stored cloud voice reaches the shell" ok ipc shell reloadConfig
expect_poll "the Jarvis page's Voice service field offers ElevenLabs in words, not as its stored value" '["ElevenLabs"]' voice_provider elevenlabs
user_config_restore "$sandbox/settings-voice-config.json" || fail "the Voice service setting could not be put back"
expect "the put-back setting reaches the shell" ok ipc shell reloadConfig
expect_poll "the provider Select keeps ElevenLabs after the saved value returns" '["ElevenLabs"]' voice_provider elevenlabs
# The short fixture reaches the same scroll reader, which must refuse it
# as setup rather than report a product failure or accept a clamped zero.
expect "the window opens the short page control" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.bare
expect_poll "the short page control opens on Settings" 0 settings_tab
expect_poll "the short page control has insufficient scroll range" False page_scroll_ready 300
expect "control: insufficient page content is a setup error" short-page page_scroll_short_control

# The declared manager producer owns the long fixture for both pages.
leak_plugin_setup acme.settings-scroll false || { fail "settings: fixture precondition failed"; return 1; }
expect "the window opens the scroll fixture" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
expect_poll "the scroll fixture opens on Settings" 0 settings_tab
type_keys -k Tab -k Tab || fail "tabbing to the scroll fixture's strip failed"
expect_poll "the scroll fixture's strip holds the keyboard" "$strip_focused" page_focus
expect_poll "the fixture's Settings take the row's scroll: fixture content is ready" True page_scroll_ready 300
expect "the fixture's Settings take the row's scroll" 300 page_scrolled 300
type_keys -k Right || fail "sending Right to the scrolled page's strip failed"
expect_poll "Right shows the fixture's Details" 1 settings_tab
expect_poll "a page change returns the body to its top" '[0]' page_top
expect_poll "the fixture's Details take the row's scroll: fixture content is ready" True page_scroll_ready 300
expect "the fixture's Details take the row's scroll" 300 page_scrolled 300
type_keys -k Left || fail "sending Left to the scrolled page's strip failed"
expect_poll "Left shows the fixture's Settings" 0 settings_tab
expect_poll "the page change back returns the body to its top" '[0]' page_top

# The window follows the shown page (VGS-1156): once it shows, a page or a
# tab change resizes its Hyprland client to the page's height, at its width
# and its top-left corner, and the window's content takes the client's
# height, so no part of it is blank. VPN's window takes each tab's height
# up to the cap, the window's implicitHeight, and returns on Settings. Then every plugin the manager lists is judged on
# Details by one judge: its last row ends inside the window, or the scroll
# area's bottom edge cue shows. The shared scroll fixture's description
# deliberately exceeds the room. The bare fixture's short description,
# metadata and single optional tool fit without a cue, so the cue reads both
# ways. The control gives the judge a client one pixel shorter than its
# measured last row, without a cue: the judge reads it cut.
# fit_settled SNAPSHOT: read the Plugins client, its target height and
# where the shown page ends. Keep the reading for the geometry judge
# only once the client, target and content heights agree.
fit_settled() {
  local client target
  client="$(one_window Plugins)" || return
  [[ $client == \[* ]] || { printf 'client-%s\n' "$client"; return; }
  target="$(ipc smoke readInstance window vgs.settings implicitHeight)" || return
  [[ $target =~ ^[0-9]+$ ]] || { printf 'target-%s\n' "$target"; return; }
  ipc smoke paneEnd window vgs.settings | py_reply '
import json, pathlib, sys
client, target, end = json.loads(sys.argv[1]), int(sys.argv[2]), json.load(sys.stdin)
h, content = client[3], end["height"]
if h == target == content:
    pathlib.Path(sys.argv[3]).write_text(json.dumps({"client": client, "target": target, "end": end}))
    print("settled")
else:
    print(json.dumps([h, target, content]))' "$client" "$target" "$1"
}
fit_poll() { # LABEL, sets fit_reading
  local snapshot="$sandbox/settings-fit.json" before="$failures"
  fit_reading=unread
  : >"$snapshot" || { fail "$1: the settled reading file could not be prepared"; return; }
  expect_poll "$1" settled fit_settled "$snapshot" || return
  if [[ $failures == "$before" && -s $snapshot ]]; then fit_reading="$(<"$snapshot")"; fi
}
# fit_judge READING [HEIGHT CUE]: one plugin's settled Details reading
# READING: `fits` when its last row ends inside the window's height, `cued`
# when it ends below it and the bottom cue shows, else `cut`. HEIGHT and
# CUE stand in for the window's height and its cue, for the control.
fit_judge() {
  printf '%s\n' "$1" | py_reply '
import json,sys
d=json.load(sys.stdin)
height=d["client"][3] if len(sys.argv) < 3 else float(sys.argv[1])
cue=d["end"]["cueBelow"] if len(sys.argv) < 3 else sys.argv[2] == "true"
print("fits" if d["end"]["lastRowBottom"] <= height else "cued" if cue else "cut")' "${@:2}"
}
fit_field() { printf '%s\n' "$1" | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps(d[sys.argv[1]][sys.argv[2]] if sys.argv[1] == "end" else d["client"][int(sys.argv[2])]))' "$2" "$3"; }
# fit_change BEFORE AFTER: [same top-left, same width, target height] from
# BEFORE's client to AFTER's, independent of which tab is taller.
fit_change() { printf '%s\n' "$2" | py_reply 'import json,sys; a=json.loads(sys.argv[1])["client"]; d=json.load(sys.stdin); b=d["client"]; print(json.dumps([a[:2] == b[:2], a[2] == b[2], b[3] == d["target"]]))' "$1"; }
fit_client() { printf '%s\n' "$1" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["client"]))'; }
for vpn_page in vgs.tailscale vgs.vpn; do
expect "the window opens the VPN page" ok ipc smoke invokeInstance window vgs.settings openPlugin "$vpn_page"
expect_poll "the VPN page opens on Settings" 0 settings_tab
fit_poll "the window takes the VPN Settings height"
vpn_settings="$fit_reading"
[[ $vpn_settings == \{* ]] || fail "the window's VPN Settings reading: got $vpn_settings"
settings_details
fit_poll "the window takes the VPN Details height"
vpn_details="$fit_reading"
[[ $vpn_details == \{* ]] || fail "the window's VPN Details reading: got $vpn_details"
expect "VPN Details takes its target height at the same top-left and width" '[true, true, true]' fit_change "$vpn_settings" "$vpn_details"
vpn_cut_height="$(printf '%s\n' "$vpn_details" | py_reply 'import json,sys; print(json.load(sys.stdin)["end"]["lastRowBottom"] - 1)')" || vpn_cut_height=unread
expect "control: VPN Details in a client shorter than its last row without a cue is cut" cut fit_judge "$vpn_details" "$vpn_cut_height" false
settings_tab_click Settings || fail "the click on VPN's Settings tab failed"
expect_poll "VPN's Settings tab shows again" 0 settings_tab
fit_poll "the window takes the VPN Settings height again"
vpn_settings_box="$(fit_client "$vpn_settings")" || vpn_settings_box=unread
expect "the window returns to the VPN Settings box" "$vpn_settings_box" fit_client "$fit_reading"
done
fit_ids="$(settings_rows | py_reply 'import json,sys; print(" ".join(r["id"] for r in json.load(sys.stdin)))')" || fit_ids=""
[[ " $fit_ids " == *" vgs.windows "* && " $fit_ids " == *" acme.bare "* && " $fit_ids " == *" acme.settings-scroll "* && " $fit_ids " == *" acme.probe "* && " $fit_ids " == *" vgs.settings "* ]] || { fail "the manager's geometry inventory lacks a required plugin: got $fit_ids"; return 1; }
overflow_details=unread
bare_details=unread
for fit_id in $fit_ids; do
  expect "the window opens $fit_id's page for the Details judge" ok ipc smoke invokeInstance window vgs.settings openPlugin "$fit_id"
  expect_poll "$fit_id opens on Settings before its inputs are measured" "\"$fit_id/Settings\"" settings_shown
  settings_inputs_minimum=0
  [[ $fit_id != acme.probe && $fit_id != vgs.settings ]] || settings_inputs_minimum=1
  expect_poll "$fit_id boxed inputs share their row allocation" aligned settings_inputs_read window vgs.settings "$settings_inputs_minimum" "$fit_id"
  if [[ $fit_id == vgs.settings ]]; then
    expect_poll "the Plugins shortcut takes focus for the tool reading" focused settings_key_invoke focusKeyField
    expect_poll "control: a shortcut tool over a key is refused" tool-overlap settings_inputs_read window vgs.settings 1 control-vgs.settings tool
    expect "the focused shortcut keeps its tools clear of the keys" aligned settings_inputs_judge 1 <"$smoke_log_dir/settings-inputs-control-vgs.settings.json"
  elif [[ $fit_id == acme.probe ]]; then
    cp -- "$smoke_log_dir/settings-inputs-$fit_id.json" "$smoke_log_dir/settings-inputs-control-$fit_id.json" || { fail "the settings input control reading could not be retained"; return 1; }
  fi
  settings_details
  fit_poll "the window takes $fit_id's Details height"
  [[ $fit_id == acme.settings-scroll ]] && overflow_details="$fit_reading"
  [[ $fit_id == acme.bare ]] && bare_details="$fit_reading"
  fit_verdict="$(fit_judge "$fit_reading")" || fit_verdict=unread
  case $fit_verdict in
    fits|cued) ok "$fit_id Details ends inside the window or shows the bottom cue: $fit_verdict" ;;
    *) fail "$fit_id Details ends inside the window or shows the bottom cue: $fit_verdict reading=$fit_reading" ;;
  esac
done
expect "control: a caller width leaves the shared box allocation" box-misaligned settings_inputs_judge 1 box <"$smoke_log_dir/settings-inputs-control-acme.probe.json"
expect "control: a shortcut cap outside the box is refused" cap-overflow settings_inputs_judge 1 cap <"$smoke_log_dir/settings-inputs-control-vgs.settings.json"
expect "the deliberate scroll fixture's Details exceed the window and show the bottom cue" cued fit_judge "$overflow_details"
# overflow_height READING: the client's height in READING against the cap
# pinned_box reads, as [height, cap].
overflow_height() { printf '%s\n' "$1" | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["client"][3], json.loads(sys.argv[1])[1]]))' "$pinned_list"; }
expect "the window holds the deliberate fixture's Details at the cap" "$(printf '%s\n' "$pinned_list" | py_reply 'import json,sys; c=json.load(sys.stdin)[1]; print(json.dumps([c, c]))')" overflow_height "$overflow_details"
expect "the deliberate scroll fixture's Details show the bottom cue" true fit_field "$overflow_details" end cueBelow
overflow_cut_height="$(fit_field "$overflow_details" client 3)" || overflow_cut_height=unread
expect "control: the same overflowing fixture without its bottom cue is cut" cut fit_judge "$overflow_details" "$overflow_cut_height" false
expect "the bare fixture's Details ends inside the window" fits fit_judge "$bare_details"
expect "the bare fixture's Details that fits shows no bottom cue" false fit_field "$bare_details" end cueBelow

open_rows() { settings_rows | py_reply 'import json,sys; ids=("acme.probe","vgs.gallery","vgs.devtools","vgs.themes"); print(json.dumps({r["id"]: r["opens"] for r in json.load(sys.stdin) if r["id"] in ids}, sort_keys=True))'; }
open_button() { ipc smoke windowGeometry window vgs.settings RowAction Open | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
shown_open_button() { ipc smoke shownWindowGeometry window vgs.settings RowAction Open | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
themes_panel_open() {
  local geometry
  geometry="$(ipc smoke instanceGeometry panel vgs.themes)" || return
  [[ $geometry != absent ]] && echo open || echo closed
}
# open_click: a real click on the shown page's Open in the header, which no
# scroll reaches, the pointer moved there a pixel off first.
open_click() {
  local rect x y
  rect="$(ipc smoke windowGeometry window vgs.settings RowAction Open)" || return 1
  [[ $rect == \[* ]] || { echo "open_click: no Open: $rect" >&2; return 1; }
  read -r x y < <(at_centre window:Plugins "$rect") || return 1
  hover "$((x + 1))" "$y" || return 1
  click "$x" "$y"
}
# Open by keyboard first, while Settings holds the keyboard the strip rows
# left it; the pointer needs no keyboard, so no focus dispatch is sent.
expect "manager rows name each plugin's summonable surface" '{"acme.probe": "", "vgs.devtools": "window", "vgs.gallery": "window", "vgs.themes": "panel"}' open_rows
expect "the window opens the fixture's page for the Open control" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect "control: the fixture page without a window or panel draws no Open" absent open_button
expect "the window opens the bare fixture's page for the Open control" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.bare
expect_poll "control: the bare fixture page draws no Open" absent open_button
expect "the window opens the Gallery page as a key opens it for Open" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.gallery
expect_poll "the Gallery page draws Open" drawn open_button
expect_poll "the Gallery page's back button holds the keyboard before Open" IconButton focus_type
type_keys -k Tab -k Tab || fail "tabbing to Gallery Open failed"
expect_poll "Open is the Tab stop after the title" RowAction focus_type
type_keys -k Return || fail "pressing Gallery Open with Return failed"
expect_poll "Open maps the Gallery window by keyboard" 1 window_count "VGS Components"
expect "hiding the Gallery window after the keyboard Open is allowed" ok ipc shell hide window vgs.gallery
expect_poll "the Gallery window is gone after the keyboard Open" 0 window_count "VGS Components"
open_click || fail "the click on Gallery Open failed"
expect_poll "Open maps the Gallery window by pointer" 1 window_count "VGS Components"
expect "hiding the Gallery window after the pointer Open is allowed" ok ipc shell hide window vgs.gallery
expect_poll "the Gallery window is gone after the pointer Open" 0 window_count "VGS Components"
expect "the window opens the Themes page for the Open control" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.themes
expect_poll "the Themes page draws Open" drawn open_button
open_click || fail "the click on Themes Open failed"
expect_poll "Open maps the Themes panel" open themes_panel_open
expect "hiding the Themes panel after Open is allowed" ok ipc shell hide panel vgs.themes
expect_poll "the Themes panel is gone after Open" closed themes_panel_open
expect "the window opens the Dev Tools page for the Open control" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.devtools
expect_poll "the Dev Tools page draws Open" drawn shown_open_button
expect "the disabled Dev Tools Open gives its reason" '"Turn on this plugin first."' ipc smoke readShownDescendant window vgs.settings RowAction disabledReason
expect "the window opens the fixture's page again for the edit rows" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.probe
expect_poll "the fixture's page opens on Settings for the edit rows" "0 drawn absent" page_shown
held_rect="$(ipc smoke invokeInstance window vgs.settings holdField '{"id":"acme.probe","key":"label","text":"draft"}')" || fail "holdField failed"
if [[ $held_rect == \[* ]]; then ok "an edit begins in the fixture's label field"; else fail "an edit begins in the fixture's label field: got $held_rect"; fi
read -r field_cx field_cy < <(at_centre window:Plugins "$held_rect")
click "$field_cx" "$field_cy" || fail "the click on the held field failed"
held_state() { ipc smoke invokeInstance window vgs.settings heldFieldState ''; }
# The click also puts the cursor where it landed; the state read after it
# is what the unrelated changes must preserve.
held_focused() { held_state | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["same"] and d["focus"] and d["activeFocus"] and d["text"] == "draft")'; }
expect_poll "the clicked field holds keyboard focus with its draft" True held_focused
held_before="$(held_state)" || fail "held field state unreadable"
expect "the window toggles the bare fixture off around the edit" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", false]}'
expect_poll "the window shows the bare fixture disabled" '{"acme.bare": false, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "the edit in progress survives the unrelated change" "$held_before" held_state
expect "the window toggles the bare fixture back on" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.bare", true]}'
expect_poll "the window shows the bare fixture enabled" '{"acme.bare": true, "acme.probe": true, "vgs.bar": true}' manager_rows
expect "the edit in progress survives the second unrelated change" "$held_before" held_state

config_changes() { ipc smoke configChanges; }
user_loads() { ipc smoke configUserLoads; }
user_label() { python3 -c 'import json,sys; print([e.get("label") for e in json.load(open(sys.argv[1])).get("plugins", []) if e["id"]=="acme.probe"][0])' "$home/.config/vgshell/shell.json"; }
if changes_before="$(config_changes)" && loads_before="$(user_loads)"; then
  expect "the window writes the fixture's setting" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"published-once"}'
  expect_poll "the write's own file notification was read" "$((loads_before + 1))" user_loads
  expect "the user file holds the written setting" published-once user_label
  expect "one write is published once" "$((changes_before + 1))" config_changes
  expect_poll "the running service received the written setting" '"published-once"' read_service label
else
  fail "configuration counters unreadable before the write rows"
fi
# Two writes back to back: each lands before it answers, and the later one wins.
if changes_before="$(config_changes)"; then
  expect "the first of two rapid writes is accepted" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"rapid-first"}'
  expect "the second of two rapid writes is accepted" ok ipc smoke invokeInstance window vgs.settings applySetting '{"id":"acme.probe","key":"label","value":"rapid-second"}'
  expect_poll "the user file holds the later of two rapid writes" rapid-second user_label
  expect "each rapid write is published once" "$((changes_before + 2))" config_changes
  expect "the running service holds the later rapid write" '"rapid-second"' read_service label
else
  fail "configuration counters unreadable before the rapid write rows"
fi
# Status rows, D037: a page draws each status entry its manifest does not
# keep from Settings, read-only, with its label, its value in the tone of
# its type and its hint, the entries without a group first; `data` and
# hidden entries and those nothing published are not drawn. A required step
# draws in Needs attention while it needs the user and Details draws none:
# the present token has no row, the absent one draws Set up token, and a
# disabled plugin draws no such group. The status fixture,
# which rows/status.sh left disabled, publishes; the notifications, which
# the harness starts disabled, have published nothing.
# step_drawn LABEL: the shown tab's one row of setup work labelled LABEL
# (the probe's setupRows): its label, its kind in Needs attention, its tags,
# its actions and its hint or last refusal. token_drawn: the Token step's.
step_drawn() { ipc smoke setupRows window vgs.settings | py_reply 'import json,sys; r=[r for r in json.load(sys.stdin) if r["label"] == sys.argv[1]]; print(json.dumps([r[0]["label"], r[0]["kind"]] + [c[0] for c in r[0]["chips"]] + [b["text"] for b in r[0]["buttons"]] + r[0]["lines"] if len(r) == 1 else "rows=%d" % len(r)))' "$1"; }
token_drawn() { step_drawn Token; }
status_of() { settings_rows | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin) if p["id"] == sys.argv[1]][0]["status"]; print(json.dumps([[s["label"], s["report"], s["value"], s["tone"]] for s in r]))' "$1"; }
drawn_status() { ipc smoke itemTexts window vgs.settings StatusRow | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
page_fields_of() { ipc smoke drawnFields window vgs.settings | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d[sys.argv[1]], sum(v for k, v in d.items() if k != sys.argv[1])]))' "$1"; }
# The drawn rows with the `Last check` value replaced by `time` when it
# draws the fixture's moment as a local date and time: it names that
# moment's hour and minute, in the 24-hour or the 12-hour form, and not the
# raw milliseconds. A row then compares the rows whatever the locale's date
# order, and a page that draws the number itself fails.
fixture_time=1790650695194
drawn_status_timeless() { drawn_status | py_reply '
import datetime, json, sys
moment = datetime.datetime.fromtimestamp(int(sys.argv[1]) / 1000)
clocks = ("%02d:%02d" % (moment.hour, moment.minute), "%d:%02d" % ((moment.hour - 1) % 12 + 1, moment.minute))
def shown(t): return "time" if sys.argv[1][:10] not in t and any(c in t for c in clocks) else t
print(json.dumps([[shown(t) for t in r] if r[0] == "Last check" else r for r in json.load(sys.stdin)]))' "$fixture_time"; }
expect "enabling the status fixture for its Status rows is allowed" ok ipc shell setPluginEnabled acme.status true
expect_poll "the status fixture's service published its first value" '"ok"' ipc smoke readInstance service acme.status startReply
expect "the fixture publishes a state" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Two sources failed"}'
expect "the fixture publishes a count" ok ipc acme.status invoke set 'pending=3'
expect "the fixture publishes a time" ok ipc acme.status invoke set "lastCheck=$fixture_time"
expect "the fixture publishes data" ok ipc acme.status invoke detail ''
expect "the window opens the status fixture's page" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.status
expect_poll "Settings heads the work that needs the user and the extras, and leaves the ungrouped setting unheaded" '["Needs attention", "Extras"]' section_names
settings_details
expect_poll "the manager row lists each drawn entry in manifest order, with its value and tone" "$(python3 -c 'import json,sys; print(json.dumps([["Token", "reported", "present", "success"], ["Check", "reported", {"tone": "warning", "text": "Two sources failed"}, "warning"], ["Pending", "reported", 3, ""], ["Last check", "reported", int(sys.argv[1]), ""], ["Note", "unreported", None, ""]]))' "$fixture_time")" status_of acme.status
expect_poll "Details draws the ungrouped entries that declare no action, then each group's, read-only" '[["Last check", "time"], ["Pending", "3"]]' drawn_status_timeless
expect_poll "Details holds the facts and the plugin's own lines" '["Status", "Sync", "About"]' section_names
# page_tabs: the texts of the shown page's tab strip, in order.
page_tabs() { ipc smoke readDescendant window vgs.settings TabPages model | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
expect "a plugin with steps and a missing tool has Settings and Details alone" '["Settings", "Details"]' page_tabs
settings_settings
expect_poll "Needs attention draws the Check with no action" '["Check", "todo", "Two sources failed"]' step_drawn Check
expect "Settings shows no Status row: the rows of Details draw nothing while Settings shows" '[[], []]' drawn_status
settings_details
expect "Details draws no step: a click on its tab leaves no Check row" '"rows=0"' step_drawn Check
expect "no Status row takes an edit" '[[],[]]' ipc smoke statusRowInputs window vgs.settings
expect "Details draws no Settings editor" '[0, 0]' page_fields_of acme.status
settings_tab_click Settings || fail "the click on the status fixture's Settings tab failed"
expect_poll "the status fixture shows Settings for its field count" Settings settings_tab_text
expect_poll "Settings draws the choices setting only" '[1, 0]' page_fields_of acme.status

# The pinned top (VGS-1891). The status fixture's page has two tabs of
# two heights. Each change between them keeps the window's top at the
# pinned top, `size.window.topShare` of the monitor's height, and moves
# only its bottom edge: Hyprland reads that top at each tab and in reads
# polled through each change, and so does every frame the nested output
# draws through each change. Hyprland reports goal positions alone, so the
# drawn top is read from frames: window animations on, slowed to two
# seconds (`speed = 20`, in tenths of a second), and the app-window rows'
# 4 px border with no rounding, a column one pixel wide two pixels inside
# the window's left border captured with grim through each change, the
# border's run in each frame giving the drawn top and height. Ten such
# captures took 298 ms in the nested sandbox on cachy, AMD Ryzen 9 9950X,
# on 2026-10-18 at a 1-minute load of 14, so a two-second change yields
# dozens of frames; a change's frames must include one drawn between its
# two heights, so the reading saw the animation. Frames that miss the
# in-between heights fail, as a captured frame with no border run and a
# frame that draws the top moved do; the CPU pressure of the window they
# were captured in prints beside them and judges nothing. The control sends
# the same change as two requests, a resize and then a move back,
# Settings' code before VGS-1891: a frame between them draws the top
# moved, which the same reading must see. An odd height change through
# one batch draws exactly the height asked, at the top. The block
# restores hyprland.lua and Hyprland's animations by a reload, and leaves
# the page on Settings at its height.
pin_socket="$(shot_socket "$rt_dir" "$nested_socket")" || fail "the nested socket for the pinned-top frames is unresolved"
hypr_animations() { hypr -j getoption animations:enabled | py_reply 'import json,sys; print(int(json.load(sys.stdin)["bool"]))'; }
# pin_batch REQUEST: Hyprland's replies to one `hyprctl --batch` REQUEST,
# joined by commas.
pin_batch() { hypr --batch "$1" | py_reply 'import sys; print(",".join(p.strip() for p in sys.stdin.read().split("\n\n\n")))'; }
# pin_frames_start DIR: two loops into DIR until DIR/stop exists, each
# bounded so a failed row never leaves one running: grim captures of the
# one-pixel column at layout x PIN_X from the monitor's top, PIN_Y, PIN_H
# tall, one file a frame, and the Plugins client's box from j/clients, one
# line a read. pin_frames_stop DIR ends both and sets pin_frames_pressure
# to the cpu_some_pct of the window between them.
pin_frames_start() { # DIR
  mkdir -p -- "$1"
  pin_frames_cpu_us="$(cpu_some_us)"
  pin_frames_ms="$(now_ms)"
  (
    n=0
    while [[ ! -e $1/stop && $n -lt 1200 ]]; do
      shot_grim "$pin_socket" "$rt_dir" -g "$pin_x,$pin_y 1x$pin_h" -t ppm "$1/frame-$(printf '%05d' "$n").ppm" 2>/dev/null || true
      n=$((n + 1))
    done
  ) &
  pin_frames_pid=$!
  (
    n=0
    while [[ ! -e $1/stop && $n -lt 1200 ]]; do
      one_window Plugins >>"$1/goals" 2>/dev/null || true
      n=$((n + 1))
    done
  ) &
  pin_goals_pid=$!
}
pin_frames_stop() { # DIR
  : >"$1/stop"
  wait "$pin_frames_pid" "$pin_goals_pid" || true
  pin_frames_pressure="$(cpu_some_pct "$pin_frames_cpu_us" "$(cpu_some_us)" "$(($(now_ms) - pin_frames_ms))")"
}
# pin_read DIR [ALL]: the drawn [top, height] of the newest whole frame in
# DIR, its top from the monitor's top, or with ALL every frame's in order,
# and the goal reads, as {"frames": [...], "goals": [[top, height], ...]}.
# A frame with no border run reads null. The border run is the longest run
# of the border's red or blue in the column; Hyprland draws the 4 px border
# outside the window's box, so the box's top is the run's first row plus 4
# and its height the run's length less 8.
pin_read() { # DIR [ALL]
  python3 - "$1" "${2:-}" "$pin_y" <<'PY'
import glob, json, os, sys
folder, every, origin = sys.argv[1], sys.argv[2] == "all", int(sys.argv[3])
def drawn(path):
    try:
        data = open(path, "rb").read()
    except OSError:
        return None
    head = data.split(b"\n", 3)
    if len(head) != 4 or head[0] != b"P6" or head[2] != b"255":
        return None
    width, height = (int(v) for v in head[1].split())
    pixels = head[3]
    if width != 1 or len(pixels) != 3 * height:
        return None
    best, start = (0, -1), None
    for row in range(height + 1):
        border = row < height and pixels[3 * row:3 * row + 3] in (b"\xff\x00\x00", b"\x00\x00\xff")
        if border and start is None:
            start = row
        elif not border and start is not None:
            if row - start > best[0]:
                best = (row - start, start)
            start = None
    return None if best[0] <= 8 else [best[1] + 4, best[0] - 8]
frames = sorted(glob.glob(os.path.join(folder, "frame-*.ppm")))
if not every:
    print(json.dumps(drawn(frames[-2]) if len(frames) >= 2 else "frames=%d" % len(frames)))
    sys.exit()
goals = []
if os.path.exists(os.path.join(folder, "goals")):
    for line in open(os.path.join(folder, "goals")):
        try:
            x, y, w, h = json.loads(line)
            goals.append([y - origin, h])
        except (ValueError, TypeError):
            pass
print(json.dumps({"frames": [drawn(f) for f in frames], "goals": goals}))
PY
}
# pin_judge READING TOP BEFORE AFTER: one change's frames and goal reads
# from pin_read ... all, against the pinned TOP and the heights BEFORE and
# AFTER the change, as {"frames": n, "unread": frames with no border run,
# "between": frames drawn at a height between BEFORE and AFTER, "moved":
# the first three frame tops other than TOP, "goals": n, "goalsMoved": the
# first three goal tops other than TOP}.
pin_judge() { # READING TOP BEFORE AFTER
  printf '%s\n' "$1" | py_reply '
import json, sys
d = json.load(sys.stdin)
top, before, after = (int(v) for v in sys.argv[1:4])
low, high = min(before, after), max(before, after)
frames = [f for f in d["frames"] if f is not None]
print(json.dumps({"frames": len(d["frames"]), "unread": len(d["frames"]) - len(frames),
    "between": sum(1 for f in frames if low < f[1] < high),
    "moved": [f[0] for f in frames if f[0] != top][:3],
    "goals": len(d["goals"]), "goalsMoved": [g[0] for g in d["goals"] if g[0] != top][:3]}))' "$2" "$3" "$4"
}
pin_field() { printf '%s\n' "$1" | py_reply 'import json,sys; v=json.load(sys.stdin)[sys.argv[1]]; print(json.dumps(v))' "$2"; }
pin_some() { printf '%s\n' "$1" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]] > 0))' "$2"; }
# pin_frames_check NAME VERDICT: one window's frames, judged from
# pin_judge's VERDICT. A frame that draws the top off the pinned top, a
# captured frame with no border run (the window unmapped, doubled, shifted
# or covered in its column), and frames that include none drawn between
# the two heights, which stop short of the change, each fail.
pin_frames_check() { # NAME VERDICT
  local counts unread between
  expect "$1: every frame drawn through the change draws the top at the pinned top" '[]' pin_field "$2" moved
  counts="$(printf '%s\n' "$2" | py_reply '
import json, sys
d = json.load(sys.stdin)
counts = [d.get("unread"), d.get("between")]
if all(type(n) is int for n in counts):
    print(*counts)
else:
    print("unreadable")')" || counts=unreadable
  if [[ ! $counts =~ ^[0-9]+\ [0-9]+$ ]]; then
    fail "$1: the frame verdict is unreadable: $2"
    return
  fi
  read -r unread between <<<"$counts"
  if ((unread == 0)); then
    ok "$1: every captured frame reads the window's border run"
  else
    fail "$1: $unread frames read no border run"
  fi
  if ((between != 0)); then
    ok "$1: frames were drawn between the two heights"
  else
    fail "$1: no frame was drawn between the two heights"
  fi
}
# pin_settled DIR [HEIGHT]: `settled` once Hyprland holds the client at
# the pinned top at HEIGHT, the window's implicitHeight without it, and
# the newest frame draws it there, else the three readings.
pin_settled() { # DIR [HEIGHT]
  local goal frame want="${2:-}"
  [[ -n $want ]] || want="$(ipc smoke readInstance window vgs.settings implicitHeight)" || return
  goal="$(pinned_now)" || return
  frame="$(pin_read "$1")" || return
  python3 -c 'import json,sys; g,f,want=json.loads(sys.argv[1]),json.loads(sys.argv[2]),[int(sys.argv[3]),int(sys.argv[4])]; print("settled" if g == want and f == want else json.dumps([g, f, want]))' "$goal" "$frame" "$pin_top" "$want"
}
pin_top_now() { pinned_now | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
pin_height() { pinned_now | py_reply 'import json,sys; print(json.load(sys.stdin)[1])'; }
# pin_change NAME TO_TAB: one tab change watched from start to rest: the
# frames and goal reads through it judged against the pinned top, the
# height before and the shown tab's height after.
pin_change() { # NAME TO_TAB
  local dir="$sandbox/pinned-frames/$1" before after reading verdict
  before="$(pin_height)" || before=unread
  pin_frames_start "$dir"
  expect_poll "$1: the frame reader reads the window at rest before the change" "[$pin_top, $before]" pin_read "$dir"
  settings_tab_click "$2" || fail "$1: the click on the $2 tab failed"
  expect_poll "$1: the page shows $2" "$2" settings_tab_text
  expect_poll "$1: Hyprland holds and the output draws the window at the pinned top at $2's height" settled pin_settled "$dir"
  pin_frames_stop "$dir"
  after="$(pin_height)" || after=unread
  reading="$(pin_read "$dir" all)" || reading='{"frames": [], "goals": []}'
  verdict="$(pin_judge "$reading" "$pin_top" "$before" "$after")" || verdict='{}'
  printf '  pinned  %s: before=%s after=%s cpu_some_pct=%s %s\n' "$1" "$before" "$after" "$pin_frames_pressure" "$verdict"
  expect "$1: the window changes height" true python3 -c 'import sys; print("true" if sys.argv[1] != sys.argv[2] else "false")' "$before" "$after"
  pin_frames_check "$1" "$verdict"
  expect "$1: every Hyprland read through the change holds the pinned top" '[]' pin_field "$verdict" goalsMoved
  expect "$1: Hyprland was read through the change" true pin_some "$verdict" goals
}
expect "the status fixture's page shows Settings for the pinned top" Settings settings_tab_text
pin_box_top() { pinned_box | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
read_count pin_top "the pinned top's reading" pin_box_top
expect_poll "the window holds the pinned top on Settings" "$pin_top" pin_top_now
window_border_on
pin_client="$(one_window Plugins)" || pin_client=unread
read -r pin_x pin_y pin_h < <(python3 -c 'import json,sys; c=json.loads(sys.argv[1]); m=json.loads(sys.argv[2]); print(c[0] - 2, m["y"], int(m["height"]))' "$pin_client" "$(plugins_monitor)") || fail "the frame column is unreadable: client=$pin_client"
expect "window animations are on for the pinned-top frames" ok hypr eval 'hl.config({ animations = { enabled = true } })'
expect "window animations take two seconds for the pinned-top frames" ok hypr eval 'hl.animation({ leaf = "windows", enabled = true, speed = 20, bezier = "default" })'
expect "Hyprland's window animations are on" 1 hypr_animations
pin_change "Settings to Details" Details
read_count pin_details "Details' height" pin_height
pin_change "Details to Settings" Settings
read_count pin_settings "Settings' height" pin_height
# The control: Details' height as two requests from Settings' box, a
# resize and, once a frame draws the top moved, the move back.
pin_address="$(window_address Plugins)" || pin_address=unread
pin_left="$(one_window Plugins | py_reply 'import json,sys; print(json.load(sys.stdin)[0])')" || pin_left=unread
pin_global_top=$((pin_y + pin_top))
pin_control="$sandbox/pinned-frames/control"
pin_frames_start "$pin_control"
expect_poll "control: the frame reader reads the window at rest" "[$pin_top, $pin_settings]" pin_read "$pin_control"
pin_moved() { pin_read "$pin_control" | py_reply 'import json,sys; f=json.load(sys.stdin); print("moved" if isinstance(f, list) and f[0] != int(sys.argv[1]) else json.dumps(f))' "$pin_top"; }
pin_width="$(one_window Plugins | py_reply 'import json,sys; print(json.load(sys.stdin)[2])')" || pin_width=unread
expect "control: the resize alone answers ok" ok hypr dispatch "hl.dsp.window.resize({ x = $pin_width, y = $pin_details, relative = false, window = \"address:$pin_address\" })"
expect_poll "control: a frame after the resize alone draws the top moved" moved pin_moved
expect "control: the move back answers ok" ok hypr dispatch "hl.dsp.window.move({ x = $pin_left, y = $pin_global_top, relative = false, window = \"address:$pin_address\" })"
expect_poll "control: the window comes to rest at the pinned top" settled pin_settled "$pin_control" "$pin_details"
pin_frames_stop "$pin_control"
pin_control_verdict="$(pin_judge "$(pin_read "$pin_control" all)" "$pin_top" "$pin_settings" "$pin_details")" || pin_control_verdict='{}'
printf '  pinned  control: %s\n' "$pin_control_verdict"
expect "control: the two requests draw frames with the top moved" true python3 -c 'import json,sys; print("true" if json.loads(sys.argv[1]).get("moved") else "false")' "$pin_control_verdict"
# An odd height change through one batch, as placeWindow sends it: Hyprland
# holds, Qt lays out and the output draws exactly the height asked, at the
# pinned top; the batch back to Settings' height keeps the top too.
# The first batch starts at Details' height. Keep the odd step clear of
# both resting heights so each leg has room for intermediate frames.
pin_odd=$((pin_details + 101))
if ((pin_odd <= pin_settings + 1)); then
  pin_odd=$((pin_settings + 101 + (pin_settings - pin_details) % 2))
fi
pin_odd_dir="$sandbox/pinned-frames/odd"
pin_frames_start "$pin_odd_dir"
expect_poll "odd: the frame reader reads the window at rest" "[$pin_top, $pin_details]" pin_read "$pin_odd_dir"
expect "odd: one batch resizes by an odd step and moves back" ok,ok pin_batch "dispatch hl.dsp.window.resize({ x = $pin_width, y = $pin_odd, relative = false, window = \"address:$pin_address\" }) ; dispatch hl.dsp.window.move({ x = $pin_left, y = $pin_global_top, relative = false, window = \"address:$pin_address\" })"
expect_poll "odd: Hyprland holds and the output draws the asked height at the pinned top" settled pin_settled "$pin_odd_dir" "$pin_odd"
pin_content() { ipc smoke paneEnd window vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["height"])'; }
expect_poll "odd: the window's content takes the asked height" "$pin_odd" pin_content
expect "odd: the batch back to Settings' height answers ok twice" ok,ok pin_batch "dispatch hl.dsp.window.resize({ x = $pin_width, y = $pin_settings, relative = false, window = \"address:$pin_address\" }) ; dispatch hl.dsp.window.move({ x = $pin_left, y = $pin_global_top, relative = false, window = \"address:$pin_address\" })"
expect_poll "odd: the window comes to rest at Settings' height" settled pin_settled "$pin_odd_dir" "$pin_settings"
pin_frames_stop "$pin_odd_dir"
pin_odd_verdict="$(pin_judge "$(pin_read "$pin_odd_dir" all)" "$pin_top" "$pin_details" "$pin_odd")" || pin_odd_verdict='{}'
printf '  pinned  odd: cpu_some_pct=%s %s\n' "$pin_frames_pressure" "$pin_odd_verdict"
pin_frames_check odd "$pin_odd_verdict"
# Planted verdicts: frames that miss the in-between heights, a moved top,
# a frame with no border run and an unreadable verdict each fail.
pin_frames_check_cases() {
  local verdict expected
  while IFS='|' read -r verdict expected; do
    [[ $(failures=0; behaviour_failures=0
         pin_frames_check planted "$verdict" >"$sandbox/pinned-frames-control.log" 2>&1
         printf '%s' "$failures") == "$expected" ]] || { printf '%s\n' "$verdict"; return; }
  done <<'CASES'
{"unread": 0, "between": 5, "moved": []}|0
{"unread": 2, "between": 5, "moved": []}|1
{"unread": 2, "between": 0, "moved": []}|2
{"unread": 0, "between": 0, "moved": []}|1
{"unread": 0, "between": 5, "moved": [30]}|1
{}|2
CASES
  echo ok
}
expect "control: frames that miss the in-between heights, a moved top and unread frames fail" ok pin_frames_check_cases
window_border_off
expect_poll "Hyprland's window animations are off again after the reload" 0 hypr_animations

# The direct resize controls above opt this native window out of fitting.
# The remaining cases exercise the normal, untouched window lifetime.
expect "the manually resized Settings window closes" ok ipc shell hide window vgs.settings
expect_poll "the resized Settings client is gone" 0 window_count Plugins
settings_page_open acme.status
expect_poll "the fresh Settings window maps" 1 window_count Plugins
expect_poll "the fresh Settings window has the keyboard" true window_keyboard vgs.settings

# Required status actions are buttons on their row. The control values
# withhold the action. The manager refuses them and starts no terminal.
# Offered values then launch the fixture TUI and clear the refusal.
expected_errors+=('settings: acme\.status/(token|check) refused: action=(token|check) reason=not-offered')
terminal_stand_in
terminal_ready "the status actions"
settings_settings
expect_poll "values that do not call for them offer no action" '[["token", "Set up token", false], ["check", "Check again", false]]' offered_actions acme.status
expect_poll "a present token leaves Needs attention" '"rows=0"' token_drawn
forget_record
expect "the manager refuses an act the token does not call for" "refused: action=token reason=not-offered" settings_act acme.status token
expect "the manager refuses an act the check does not call for" "refused: action=check reason=not-offered" settings_act acme.status check
expect "the refused acts started no terminal" absent recorded
expect "the refused acts raised no notice" null notice_shown
expect "the fixture publishes its token absent" ok ipc acme.status invoke set 'token="absent"'
expect_poll "an absent token offers Set up token and the check offers nothing" '[["token", "Set up token", true], ["check", "Check again", false]]' offered_actions acme.status
expect_poll "the Token row draws its action, with the last refusal in its hint's place" '["Token", "todo", "Set up token", "This setup step is not needed now."]' token_drawn
settings_press --type Button "Set up token" || fail "the click on Set up token failed"
expect_poll "Set up token hands the terminal the fixture's setup TUI" "$(words acme.status/setup tui/setup.sh)" recorded_tail
expect_poll "the step that ran clears the Token line's refusal" '["Token", "todo", "Set up token", "Needed for the fixture'"'"'s sync, which its manifest declares"]' token_drawn
expect_run_end "the setup TUI's run ends" acme.status/setup
expect_poll "the setup TUI's terminal closes" 0 tui_windows
expect "the check publishes that it can run again" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Check failed","action":true}'
expect_poll "the check offers Check again" '[["token", "Set up token", true], ["check", "Check again", true]]' offered_actions acme.status
forget_record
settings_press --type Button "Check again" || fail "the click on Check again failed"
expect_poll "Check again hands the terminal the fixture's setup TUI" "$(words acme.status/setup tui/setup.sh)" recorded_tail
expect_run_end "the check's TUI run ends" acme.status/setup
expect_poll "the check's TUI terminal closes" 0 tui_windows


# A status step whose screen lacks a required command still offers its
# button, whose press raises the requirement notice for that screen's
# command and starts no terminal; Install on a required tool's row of Needs
# attention raises it for every missing one. The copy also
# lists the setup script as a Settings screen for the later control.
status_manifest="$status_dir/manifest.json"
cp -- "$status_manifest" "$sandbox/status-action-manifest"
python3 - "$status_manifest" <<'PYTHON'
from pathlib import Path
import json, sys
path=Path(sys.argv[1])
assert not path.is_symlink()
manifest=json.loads(path.read_text())
requirement=next(row for row in manifest["requirements"] if row["command"]=="vgs-smoke-absent")
assert requirement["optional"] is True
requirement["optional"]=False
setup=manifest["tui"]["setup"]
assert "entry" not in setup
setup["entry"]={"label":"Token setup","icon":"key-round","group":"Smoke","settings":True}
path.write_text(json.dumps(manifest))
PYTHON
rescan "the fixture now declares its missing command required"
expect "the fixture republishes an absent token" ok ipc acme.status invoke set 'token="absent"'
expect "the restarted fixture republishes its offered check" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Check failed","action":true}'
expect_poll "Settings offers the steps whose screen lacks the required command" '[["token", "Set up token", true], ["check", "Check again", true]]' offered_actions acme.status
settings_settings
expect_poll "the Token line draws its step beside its own hint" '["Token", "todo", "Set up token", "Needed for the fixture'"'"'s sync, which its manifest declares"]' token_drawn
forget_record
settings_press --type Button "Set up token" || fail "the click on Set up token failed"
expect_poll "Set up token asks for the command its screen lacks" '["acme.status", ["vgs-smoke-absent"], ["vgs-smoke-absent"], false]' notice_shown
expect "the held step starts no setup terminal" absent recorded
expect_poll "the held step's notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "sending Escape to the held step's notice failed"
expect_poll "Escape closes the held step's notice" null notice_shown
# Shared with the later windows row. A keyboard failure must not leave a
# notice over unrelated checks; its own cancel button still takes a press.
window_close_notice_if_shown() { # CONTEXT
  local shown rect at x y
  shown="$(notice_shown)" || { fail "$1: reading the notice before cleanup failed"; return 1; }
  [[ $shown != null ]] || return 0
  rect="$(ipc smoke noticeWindowGeometry dismiss)" && [[ $rect == \[* ]] \
    && at="$(at_centre vgs:notice "$rect")" && read -r x y <<<"$at" \
    || { fail "$1: the notice's dismiss control is unreadable"; return 1; }
  hover "$((x + 1))" "$y" && click "$x" "$y" || { fail "$1: pressing the notice's dismiss control failed"; return 1; }
  expect_poll "$1: no notice remains after pointer cleanup" null notice_shown
}
window_close_notice_if_shown "the held step"

# No Escape is sent to this notice, on any compositor version. The copy
# without its pointer press must fail the same no-notice assertion.
# A key the notice did not receive can pop the Settings page instead.
settings_page_open acme.status
settings_press --type Button "Set up token" || fail "the cleanup control's Set up token press failed"
expect_poll "control: the notice is deliberately left open" '["acme.status", ["vgs-smoke-absent"], ["vgs-smoke-absent"], false]' notice_shown
mkdir -p "$sandbox/rows/settings.notice-cleanup-control"
declare -f window_close_notice_if_shown >"$sandbox/notice-cleanup-control.sh"
python3 - "$sandbox/notice-cleanup-control.sh" <<'PY_NOTICE_CLEANUP'
from pathlib import Path
import sys
path = Path(sys.argv[1])
text = path.read_text()
needle = 'hover "$((x + 1))" "$y" && click "$x" "$y"'
assert text.count(needle) == 1
path.write_text(text.replace(needle, ":"))
PY_NOTICE_CLEANUP
settings_notice_cleanup_control() {
  (failures=0 behaviour_failures=0
   source "$sandbox/notice-cleanup-control.sh"
   window_close_notice_if_shown "control: missing pointer press" >"$sandbox/rows/settings.notice-cleanup-control/log"
   echo "$failures")
}
expect "control: missing pointer cleanup fails the no-notice assertion" 1 settings_notice_cleanup_control
window_close_notice_if_shown "the deliberately open notice"
expect "control: pointer cleanup closed the deliberately open notice" null notice_shown
rm -- "$sandbox/notice-cleanup-control.sh"
# settings_install_drawn: how many buttons of the page read Install.
settings_install_drawn() { ipc smoke itemTexts window vgs.settings Button | py_reply 'import json,sys; print(sum(1 for b in json.load(sys.stdin) if b == ["Install"]))'; }
settings_settings
expect_poll "the page draws Install once, on the missing tool's row" 1 settings_install_drawn
forget_record
settings_press --type Button Install || fail "the click on Install failed"
expect_poll "Install opens the requirement notice" '["acme.status", ["vgs-smoke-absent"], ["vgs-smoke-absent"], false]' notice_shown
expect "a missing requirement starts no setup terminal" absent recorded
# No install button is pressed. Escape dismisses the requirement notice.
expect_poll "the Install notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "sending Escape to the Install notice failed"
expect_poll "Escape closes the Install notice" null notice_shown
window_close_notice_if_shown "Install"
settings_page_open acme.status

# Jarvis's full required list exceeds the explicit-choice notice bound.
# Prefix the fixture's commands so host programs cannot satisfy them.
large_notice="$(node - "$status_manifest" "$repo/shell/plugins/vgs.jarvis/manifest.json" "$repo" <<'JS' | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'
const fs = require("fs");
const path = require("path");
const [fixture, jarvisFile, repo] = process.argv.slice(2);
const logic = require(path.join(repo, "bin/lib/qml-library.js")).load(path.join(repo, "shell/Core/PluginLogic.js"));
if (fs.lstatSync(fixture).isSymbolicLink()) throw new Error("fixture manifest is a symlink");
const manifest = JSON.parse(fs.readFileSync(fixture, "utf8"));
const jarvis = logic.validateManifest(JSON.parse(fs.readFileSync(jarvisFile, "utf8")), path.dirname(jarvisFile));
if (!jarvis.ok) throw new Error(jarvis.error);
const required = jarvis.manifest.requirements.filter(row => !row.optional);
if (required.length <= logic.NOTICE_OFFER_MAX) throw new Error("Jarvis list does not reach the notice subset bound");
manifest.requirements.push(...required.map(row => ({ command: "vgs-smoke-required-" + row.name, packages: row.packages, optional: row.optional, purpose: row.purpose })));
const judged = logic.validateManifest(manifest, path.dirname(fixture));
if (!judged.ok) throw new Error(judged.error);
fs.writeFileSync(fixture, JSON.stringify(manifest));
const missing = manifest.requirements.map(row => row.command || row.dbus.name);
process.stdout.write(JSON.stringify([manifest.id, missing, missing, false]));
JS
)" || fail "the full-required-list fixture could not be prepared"
large_commands="$(printf '%s\n' "$large_notice" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[1]))')" || fail "the full-required-list commands could not be read"
rescan "the status fixture carries Jarvis's full required list as absent stand-ins"
expect "the large-list fixture republishes an absent token" ok ipc acme.status invoke set 'token="absent"'
expect "the restarted fixture republishes its offered check" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Check failed","action":true}'
expect_poll "the large-list fixture offers the setup steps" '[["token", "Set up token", true], ["check", "Check again", true]]' offered_actions acme.status
forget_record
settings_press --type Button Install || fail "the large-list Install could not be pressed"
expect_poll "Install opens the notice for the full missing list" "$large_notice" notice_shown
expect "the full missing list starts no setup terminal" absent recorded
expect_poll "the full-list notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "closing the large-list notice failed"
expect_poll "the full-list notice closes" null notice_shown
window_close_notice_if_shown "the full list"
settings_page_open acme.status

# Run copies of the real TUI owner against the same registered fixture.
# Its setup declares no `requires`, so the notice for its own commands holds
# every required one, past the explicit-choice bound. The control sends the
# full list through the bounded explicit choice.
settings_create_source_controls() { # PARENT PREFIX FILE NAME:MUTATION...
  local parent="$1" prefix="$2" file="$3" spec
  shift 3
  settings_source_names=()
  settings_source_dir="$(mktemp -d "$parent/$prefix.XXXXXX")" || return
  smoke_row_abandon=(settings_remove_source_controls abandon)
  for spec; do
    settings_source_names+=("${spec%%:*}")
    publish_file_control "${spec#*:}" "$file" "$settings_source_dir/${spec%%:*}.qml" \
      python3 -B "$repo/scripts/smoke/mutate.py" || return
  done
}

settings_remove_source_controls() {
  local mode="${1-}" name result status=0
  [[ -n $settings_source_dir ]] || return 0
  for name in "${settings_source_names[@]}"; do
    if ! result="$(ipc smoke popupDrop "$name")" ||
      [[ $result != ok && ( $mode != abandon || $result != absent ) ]]; then
      status=1
    fi
    rm -f -- "${settings_source_dir:?}/$name.qml" || status=1
  done
  rmdir -- "$settings_source_dir" || return
  settings_source_dir=
  return "$status"
}

# loads: shell/Core/TuiRunner.qml -- the private TUI controls start from this component
settings_create_source_controls "$repo/shell/Core" TuiInstallControls shell/Core/TuiRunner.qml \
  TuiInstallGood:settings-tui-install-observe TuiInstallChosen:settings-tui-install-chosen ||
  { fail "the TUI install controls could not be written"; return 1; }
for control in "${settings_source_names[@]}"; do
  expect "the probe builds $control" ok ipc smoke popupLoad "$control" "$settings_source_dir/$control.qml" window vgs.settings '{"notificationHub":null}'
done
expect "the unchanged TUI owner runs the full-list request" ok ipc smoke popupCall TuiInstallGood smokeRun
expect "the unchanged owner accepts the full-list installation notice" '"ok"' ipc smoke popupRead TuiInstallGood smokeAnswer
expect_poll "the unchanged owner opens the full-list notice" "$large_notice" notice_shown
expect "the unchanged owner starts no terminal" absent recorded
expect_poll "the unchanged owner's notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "closing the unchanged owner's notice failed"
expect_poll "the unchanged owner's notice closes" null notice_shown
window_close_notice_if_shown "the unchanged owner"
settings_page_open acme.status
install_control_missing() { ipc smoke popupRead TuiInstallChosen smokeMissing | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
expect "the explicit-choice control reaches the same request" ok ipc smoke popupCall TuiInstallChosen smokeRun
expect "control: the explicit choice receives the full declared missing array" "$large_commands" install_control_missing
expect "control: the explicit-choice route rejects the full list" '"refused: requirements=malformed"' ipc smoke popupRead TuiInstallChosen smokeAnswer
expect "control: the rejected route opens no installation notice" null notice_shown
expect "control: the rejected route starts no terminal" absent recorded
settings_remove_source_controls || { fail "removing the TUI install controls failed"; return 1; }
smoke_row_abandon=()
# A screen a status entry declares draws only on that entry's row: the
# token's row offers Set up token while its value calls for it, whatever
# command its screen lacks, and no other row draws the
# screen beside it. With the token's and the
# check's actions taken out of the manifest, the screen belongs to no
# entry and draws as a More settings link of the Settings tab, which takes
# its press; the two readings are each other's control.
# The large-list fixture still lacks every command. Each has its own row
# with Install, and only the first action is filled. Compare the row keys
# too, so duplicating one tool cannot hide a missing tool or a stray step.
setup_buttons() {
  ipc smoke setupRows window vgs.settings | py_reply '
import json,sys
try:
    rows = json.load(sys.stdin)
    actions = [[row["key"], button["text"], button["filled"], button["enabled"],
                any("vgs-smoke-absent" in line for line in row["lines"])]
               for row in rows for button in row["buttons"]]
except (ValueError, TypeError, KeyError):
    print("unreadable")
else:
    print(json.dumps(actions))'
}
expected_setup_buttons() {
  printf '%s\n' "$large_commands" | py_reply '
import json,sys
actions = [["tool:" + name, "Install", index == 0, True, False]
           for index, name in enumerate(json.load(sys.stdin))]
if "token" in sys.argv[1:]:
    actions.append(["token", "Set up token", False, True, False])
if "check" in sys.argv[1:]:
    actions.append(["check", "Check again", False, True, False])
print(json.dumps(actions))' "$@"
}
settings_settings
both_steps="$(expected_setup_buttons token check)" || fail "the tool and step expectations are unreadable"
expect_poll "each missing tool and then both steps draw, with only the first Install filled" "$both_steps" setup_buttons
expect "the fixture republishes a present token, which offers no step" ok ipc acme.status invoke set 'token="present"'
check_step="$(expected_setup_buttons check)" || fail "the tool and check expectations are unreadable"
expect_poll "all missing tools and the check remain once the token leaves" "$check_step" setup_buttons
python3 - "$status_manifest" <<'PYTHON'
from pathlib import Path
import json, sys
path=Path(sys.argv[1])
assert not path.is_symlink()
manifest=json.loads(path.read_text())
for key in ("token", "check"):
    assert manifest["status"][key].pop("action")["tui"] == "setup"
path.write_text(json.dumps(manifest))
PYTHON
rescan "the fixture's token and check declare no screen"
settings_tab_click Settings || fail "the click on Settings for the unclaimed screen failed"
settings_unclaimed_screen() { ipc smoke itemTexts window vgs.settings Field | py_reply 'import json,sys; rows=[r for r in json.load(sys.stdin) if r and r[0] == "More settings"]; print(json.dumps([len(rows) == 1, len(rows) == 1 and "Token setup" in rows[0], len(rows) == 1 and any("vgs-smoke-absent" in text for text in rows[0])]))'; }
expect_poll "an unclaimed settings screen keeps its Settings path and names no missing tool, since its press asks for it" '[true, true, false]' settings_unclaimed_screen
expect "the fixture republishes the absent token" ok ipc acme.status invoke set 'token="absent"'
tools_only="$(expected_setup_buttons)" || fail "the tools-only expectations are unreadable"
expect_poll "an unclaimed screen leaves only the missing tools' Install actions in Needs attention" "$tools_only" setup_buttons
cp -- "$sandbox/status-action-manifest" "$status_manifest"
rescan "the fixture restores its optional requirement"


# The editor reads the service's choices, writes stable values rather than
# labels, and never writes on a status refresh. The fixture's Device takes
# a custom value: Custom… follows the offers, a configured value no offer
# holds stays stored and shows under Custom… with its text in the custom
# editor, and a typed value saves on Enter. Node judge controls pin the
# shape, distinct ids, list and text bounds, empty-string reservation and
# retained values.
settings_tab_click Settings || fail "the click back to the status fixture's Settings failed"
expect_poll "the status fixture's page shows Settings for its editor" 0 settings_tab

# The fixture publishes status only. The warning opens a real modal and
# follows a page reference without ever activating the step's action.
setup_warning_modal() { ipc smoke setupWarningModal window vgs.settings Device; }
setup_warning_read() {
  setup_warning_modal | py_reply 'import json,sys; v=sys.stdin.read().strip(); print(v if v=="absent" else ("refused" if json.loads(v)["refused"] else "linked" if any(r[2]>0 and r[3]>0 for r in json.loads(v)["links"]) else "open"))'
}
setup_warning_focus() {
  ipc smoke activeFocusItem window vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin) == ["IconButton", "Setup needed for Device"])'
}
setup_warning_has_keyboard() {
  ipc smoke keyboardFocus | jq -c 'any(.windows[]; startswith("OverlaySurface:vgs:dialog:"))'
}
setup_warning_destination() {
  ipc smoke setupWarningDestination vgs.settings check | py_reply 'import json,sys; print(json.load(sys.stdin) == {"key":"check","referenced":True})'
}
setup_warning_follow() {
  local rect point x y
  rect="$(setup_warning_modal | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["links"][0]))')" || return 1
  point="$(at_centre vgs:dialog "$rect")" || return 1
  read -r x y <<<"$point"
  click "$x" "$y"
}
expect "the fixture publishes unfinished setup" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Needs setup","action":true}'
setup_listing() { ipc smoke setupLifecycleRead acme.status; }
setup_listing_count() { setup_listing | jq -r .catalogChanges; }
setup_lifecycle_agrees() { setup_listing | jq -c '.manager == .scoped and .manager.startState == "running"'; }
expect_poll "the scoped and catalog lifecycles agree for the built service" true setup_lifecycle_agrees
setup_catalog_before="$(setup_listing_count)"
expect "the fixture panel can open independently of the service" ok ipc shell summon panel acme.status '{}'
expect "the fixture panel can close independently of the service" ok ipc shell hide panel acme.status
expect "panel open and close do not republish the manager catalog" "$setup_catalog_before" setup_listing_count
settings_press --type IconButton "Setup needed for Device" SettingField Device || fail "the field warning could not be clicked"
expect_poll "pointer opens a native warning with an exact setup link" linked setup_warning_read
expect "the Plugins summon can replace the field page with its list" ok ipc shell summon window vgs.settings '{}'
expect_poll "leaving the owning field page unmaps the warning without Escape" absent setup_warning_read
# Reopen inside the focused window. A second summon queues another native
# activation of Plugins, which can overlap the warning's keyboard handoff.
expect "the Plugins window reopens the fixture page" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.status
expect_poll "the fixture's Settings page is shown again" '"acme.status/Settings"' settings_shown
settings_press --type IconButton "Setup needed for Device" SettingField Device || fail "the field warning could not reopen"
expect_poll "the field warning reopens on its visible row" linked setup_warning_read
expect_poll "the warning takes the keyboard before Escape" true setup_warning_has_keyboard
type_keys -k Escape || fail "Escape did not reach the warning"
expect_poll "Escape unmaps the warning modal" absent setup_warning_read
expect_poll "Escape returns to the available warning icon" True setup_warning_focus
type_keys -k Return || fail "Return did not reach the warning icon"
expect_poll "Return opens the same warning" linked setup_warning_read
expect "the fixture completes while the warning is open" ok ipc acme.status invoke set 'check={"tone":"ok","text":"Ready"}'
expect_poll "completion hides the icon without closing its modal" false ipc smoke readMatchingDescendant window vgs.settings IconButton objectName setupWarningIcon:Device visible
setup_warning_follow || fail "the stale warning link could not be clicked"
expect_poll "the stale link refuses in the still-mapped modal" refused setup_warning_read
expect_poll "the stale warning holds the keyboard before Escape" true setup_warning_has_keyboard
type_keys -k Escape || fail "Escape did not reach the stale warning"
expect_poll "Escape closes that modal too" absent setup_warning_read
expect_poll "Escape returns to the editor after the icon disappears" true ipc smoke activeFocusWithin window vgs.settings Select
expect "the fixture publishes unfinished setup again" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Needs setup","action":true}'
type_keys -M shift -k Tab -m shift || fail "the preceding warning could not be focused"
expect_poll "the warning is in the editor's keyboard path" True setup_warning_focus
type_keys -k space || fail "Space did not reach the warning icon"
expect_poll "Space opens the same warning" linked setup_warning_read
setup_warning_follow || fail "the current warning link could not be clicked"
expect_poll "following the link unmaps the modal" absent setup_warning_read
expect "the link stays on the fixture's Settings" '"acme.status/Settings"' settings_shown
expect_poll "the visible Check row is marked by the reveal" True setup_warning_destination

device_field() { ipc smoke invokeInstance window vgs.settings fieldChoice '{"id":"acme.status","key":"device"}'; }
device_state() { device_field | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["index"],d["text"],d["value"],d["enabled"]]))'; }
device_model() { device_field | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["model"]))'; }
choose_device() { ipc smoke invokeInstance window vgs.settings chooseField "{\"id\":\"acme.status\",\"key\":\"device\",\"index\":$1}"; }
device_custom() { ipc smoke invokeInstance window vgs.settings fieldCustom '{"id":"acme.status","key":"device"}' | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["visible"], d["text"]]))'; }
edit_device_custom() { ipc smoke invokeInstance window vgs.settings editFieldCustom "$(python3 -c 'import json,sys; print(json.dumps({"id":"acme.status","key":"device","text":sys.argv[1]}))' "$1")"; }
device_custom_state() { echo "[$(device_state), $(device_custom)]"; }
device_listed() { device_field | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["list"]["open"], d["list"]["entries"], [c["label"] for c in d["model"]]]))'; }
# Space on the select, focused as Tab focuses it, opens its list.
device_open() {
  [[ $(ipc smoke invokeInstance window vgs.settings focusField '{"id":"acme.status","key":"device"}') == focused ]] || { echo unfocused; return; }
  type_keys -k space && echo ok
}
user_device() { python3 -c 'import json,sys; print(json.dumps(next(r["device"] for r in json.load(open(sys.argv[1]))["plugins"] if r["id"]=="acme.status")))' "$home/.config/vgshell/shell.json"; }
expect_poll "unreported choices draw an empty Select" '[-1, "", "", true]' device_state
expect "unreported choices offer Custom… alone" '[{"label": "Custom\u2026", "custom": true}]' device_model
expect "the unset value opens no custom editor" '[false, ""]' device_custom
expect "the fixture offers labeled device ids" ok ipc acme.status invoke set 'devices=[{"label":"Alpha","value":"a"},{"label":"Beta","value":"b"}]'
expect_poll "the Select reads the unset value as the first offer and keeps it empty" '[0, "Alpha", "", true]' device_state
expect "the Select lists each offer once, the first standing for the unset value, then Custom…" '[{"label": "Alpha", "value": ""}, {"label": "Beta", "value": "b"}, {"label": "Custom\u2026", "custom": true}]' device_model
expect "choosing the second offered device is allowed" chosen choose_device 1
expect_poll "the file stores the stable id, not its label" '"b"' user_device
expect_poll "the service receives the chosen id" '"b"' ipc smoke readInstance service acme.status configuredDevice
choices_changes="$(config_changes)" || fail "configuration counter unreadable before choices refresh"
expect "the fixture removes the chosen id" ok ipc acme.status invoke set 'devices=[{"label":"Alpha","value":"a"}]'
expect_poll "the removed id reads as Custom…" '[1, "Custom\u2026", "b", true]' device_state
expect "the removed id is no offer" '[{"label": "Alpha", "value": ""}, {"label": "Custom\u2026", "custom": true}]' device_model
expect "the custom editor holds the removed id" '[true, "b"]' device_custom
expect "the removed id stays in the user file" '"b"' user_device
expect "removing a choice writes no configuration" "$choices_changes" config_changes
expect "the fixture offers the configured id again, with a new label and order" ok ipc acme.status invoke set 'devices=[{"label":"Beta renamed","value":"b"},{"label":"Alpha","value":"a"}]'
expect_poll "the existing value follows its id rather than its old index" '[0, "Beta renamed", "b", true]' device_state
expect "a pinned first offer keeps its id" '[{"label": "Beta renamed", "value": "b"}, {"label": "Alpha", "value": "a"}, {"label": "Custom\u2026", "custom": true}]' device_model
expect "an offered id closes the custom editor" '[false, ""]' device_custom
expect "a label and order refresh writes no configuration" "$choices_changes" config_changes
expect "the fixture publishes an empty choices list" ok ipc acme.status invoke set 'devices=[]'
expect_poll "an empty list reads the configured id as Custom…" '[0, "Custom\u2026", "b", true]' device_state
expect "the custom editor holds the configured id" '[true, "b"]' device_custom
expect "an empty list writes no configuration" "$choices_changes" config_changes
expect "the fixture offers devices again, the pinned one second" ok ipc acme.status invoke set 'devices=[{"label":"Alpha","value":"a"},{"label":"Beta renamed","value":"b"}]'
expect_poll "the pinned device stays chosen" '[1, "Beta renamed", "b", true]' device_state
expect "the first offer stands for the unset value again" '[{"label": "Alpha", "value": ""}, {"label": "Beta renamed", "value": "b"}, {"label": "Custom\u2026", "custom": true}]' device_model
expect "the user can return to automatic selection" chosen choose_device 0
expect_poll "automatic selection stores empty string, not the first id" '""' user_device
expect "the fixture offers a new first device" ok ipc acme.status invoke set 'devices=[{"label":"Beta renamed","value":"b"},{"label":"Alpha","value":"a"}]'
expect_poll "automatic selection displays the new first offer without storing it" '[0, "Beta renamed", "", true]' device_state
expect "the empty string stays in the file" '""' user_device
expect "Space opens the Device list" ok device_open
expect_poll "the Device list opens with its published choices and then Custom…" '[true, 3, ["Beta renamed", "Alpha", "Custom\u2026"]]' device_listed
device_changes="$(config_changes)" || fail "configuration counter unreadable before Device Custom"
expect "choosing the Device's Custom… is allowed" chosen choose_device 2
expect_poll "choosing Custom… closes the Device list" '[false, 3, ["Beta renamed", "Alpha", "Custom\u2026"]]' device_listed
expect "choosing the Device's Custom… writes no configuration" "$device_changes" config_changes
expect_poll "the Device's custom editor opens on the unset value" '[true, ""]' device_custom
expect "a custom device is typed into the editor" edited edit_device_custom "hw:2"
expect "a typed custom device is not written before Enter" "$device_changes" config_changes
expect "the real summon host accepts an unsaved Setup navigation with bare ok" ok \
  ipc smoke setupNavigation acme.bare Attention
expect "a pending summon has not completed" '' ipc smoke setupNavigationReply
expect "cancelling the prompt takes no immediate reply" '' \
  ipc smoke invokeInstance window vgs.settings answer cancel
expect_poll "the original Setup caller receives cancellation" 'refused: page-open=cancelled' ipc smoke setupNavigationReply
expect "the editor stays on the source Settings page" '"acme.status/Settings"' settings_shown
type_keys -k Return || fail "sending Return to the custom device failed"
expect_poll "the typed custom device saves" '"hw:2"' user_device
expect_poll "the saved custom device reads as Custom… with its text in the editor" '[[2, "Custom\u2026", "hw:2", true], [true, "hw:2"]]' device_custom_state
expect "the user can return to automatic selection from a custom device" chosen choose_device 0
expect_poll "automatic selection stores the empty string again" '""' user_device

setup_edit_prompt() { ipc smoke dialogCard window vgs.settings | jq -c .shown; }
setup_retry_links() {
  ipc smoke itemValues window vgs.settings LinkText visible,text,links | jq -c '[
    .[] | select(.visible) | .text as $text | .links[]
    | select(.page == "acme.status" and .tab == "Settings/check") | [$text, .words]
  ]'
}
setup_retry_count() { setup_retry_links | jq length; }
setup_retry_press() {
  local link line words shown
  link="$(setup_retry_links | jq -er 'if length == 1 then .[0] | @tsv else empty end')" || return 1
  IFS=$'\t' read -r line words <<<"$link" || return 1
  # Focusing the Device draft can scroll the page-head reply out of view.
  shown="$(ipc smoke revealText window vgs.settings LinkText "$line")" || return 1
  [[ $shown == unscrolled || $shown =~ ^[0-9.]+$ ]] || return 1
  click_link Plugins vgs.settings "$line" "$words"
}

# The summon callback belongs to the request that the edit prompt holds.
device_changes="$(config_changes)" || fail "configuration counter unreadable before the Setup navigation checks"
expect "Custom opens for the Setup summon draft" chosen choose_device 2
expect "the Device editor holds a draft for the Setup summon" edited edit_device_custom "hw:3"
expect "the same-plugin Setup summon is accepted" ok ipc smoke setupNavigation acme.status check
expect "the same-plugin Setup summon has no completion before the answer" '' ipc smoke setupNavigationReply
expect_poll "the same-plugin Setup summon shows the edit prompt" true setup_edit_prompt
expect "the Setup summon waits on the source Settings tab" '"acme.status/Settings"' settings_shown
expect "the summon prompt takes the Cancel answer" '' ipc smoke invokeInstance window vgs.settings answer cancel
expect_poll "the same-plugin Setup caller receives cancellation" 'refused: page-open=cancelled' ipc smoke setupNavigationReply
expect_poll "Cancel closes the summon prompt" false setup_edit_prompt
expect "the same-plugin summon leaves the Device draft in place on Cancel" '[true, "hw:3"]' device_custom
expect "the same Setup summon is accepted again" ok ipc smoke setupNavigation acme.status check
expect "the retry also waits for the answer" '' ipc smoke setupNavigationReply
expect_poll "the retry shows the edit prompt again" true setup_edit_prompt
expect "the summon prompt takes the Discard answer" '' ipc smoke invokeInstance window vgs.settings answer discard
expect_poll "the retried Setup caller receives success after Discard" ok ipc smoke setupNavigationReply
expect_poll "the retried summon reveals the exact Check row" True setup_warning_destination
expect "Discard in the summon prompt writes no configuration" "$device_changes" config_changes

# The warning uses the page's own link route. Its refusal keeps a real link
# that can retry the original target after the user cancels the prompt.
expect "Custom opens for the warning link draft" chosen choose_device 2
expect "the Device editor holds a draft for the warning link" edited edit_device_custom "hw:4"
settings_press --type IconButton "Setup needed for Device" SettingField Device || fail "the warning could not be reopened with a draft"
expect_poll "the warning draws its Setup link over the draft" linked setup_warning_read
setup_warning_follow || fail "the warning's Setup link could not be clicked with a draft"
expect_poll "handing off to the edit prompt unmaps the warning" absent setup_warning_read
expect_poll "the warning's Setup link opens the edit prompt" true setup_edit_prompt
expect "the warning's link waits on Settings" '"acme.status/Settings"' settings_shown
expected_errors+=('settings: acme\.status/action:row-link refused: page-open=cancelled')
expect_poll "the edit prompt receives the keyboard from the warning" true ipc smoke activeFocusWithin window vgs.settings Dialog
type_keys -k Escape || fail "sending Escape to the warning link's edit prompt failed"
expect_poll "Escape closes the warning link's edit prompt" false setup_edit_prompt
expect_poll "the page shows a retry link to the Check row" 1 setup_retry_count
expect "the warning's link leaves the Device draft in place on Cancel" '[true, "hw:4"]' device_custom
expect "the Device draft takes focus for saving" edited edit_device_custom "hw:4"
type_keys -k Return || fail "sending Return to save the Device draft failed"
expect_poll "saving commits the Device draft" '"hw:4"' user_device
expect "saving the draft keeps the Setup retry available" 1 setup_retry_count
device_changes="$(config_changes)" || fail "configuration counter unreadable before retrying Setup"
expect "the Device editor holds another draft for the retry link" edited edit_device_custom "hw:5"
setup_retry_press || { fail "the exact Setup retry link could not be clicked"; return 1; }
expect_poll "the retry link opens the edit prompt again" true setup_edit_prompt
click_scoped_in window:Plugins window vgs.settings Dialog "Save your changes?" Button Discard || fail "the click on Discard for the retry link failed"
expect_poll "the retry link reveals the exact Check row after Discard" True setup_warning_destination
expect_poll "the retry link disappears after reaching the row" 0 setup_retry_count
expect "Discard from the warning link writes no configuration" "$device_changes" config_changes
expect "the user restores the automatic Device selection after the Setup checks" chosen choose_device 0
expect_poll "the restored Device setting stores the empty string" '""' user_device

# Preset fields: the Clock format is a datetime preset Select with a
# trailing Custom… entry. Presets write their stable format string. Custom…
# opens the custom row without writing, invalid datetime formats show the
# shared problem text and do not write, and a valid custom format writes
# once Enter is pressed in its field.
clock_field() { ipc smoke invokeInstance window vgs.settings fieldChoice '{"id":"vgs.clock","key":"clockFormat"}'; }
clock_state() { clock_field | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([len(d["model"]), d["model"][-1]["label"], d["enabled"]]))'; }
clock_model() { clock_field | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["model"]))'; }
clock_model_edges() { clock_model | py_reply 'import json,sys; m=json.load(sys.stdin); print(json.dumps([m[0]["value"], m[-1]["label"]]))'; }
clock_previews() { ipc smoke invokeInstance window vgs.settings fieldPresetPreviews '{"id":"vgs.clock","key":"clockFormat"}'; }
clock_custom() { ipc smoke invokeInstance window vgs.settings fieldCustom '{"id":"vgs.clock","key":"clockFormat"}'; }
clock_custom_state() { clock_custom | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["visible"], d["text"], d["error"], d["preview"] == d["formatted"], d["previewBox"][2] > 0]))'; }
choose_clock() { ipc smoke invokeInstance window vgs.settings chooseField "{\"id\":\"vgs.clock\",\"key\":\"clockFormat\",\"index\":$1}"; }
edit_clock_custom() { ipc smoke invokeInstance window vgs.settings editFieldCustom "$(python3 -c 'import json,sys; print(json.dumps({"id":"vgs.clock","key":"clockFormat","text":sys.argv[1]}))' "$1")"; }
user_clock() { python3 -c 'import json,sys; print(json.dumps(next(r["clockFormat"] for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"]=="vgs.clock")))' "$home/.config/vgshell/shell.json"; }
clock_settings_reply() { ipc smoke readInstance window vgs.settings replies | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("vgs.clock", "")))'; }
expect "the window opens the Clock page for preset field checks" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.clock
expect_poll "the clock format Select has every preset and Custom last" '[9, "Custom\u2026", true]' clock_state
expect "the clock preset model carries the current default first and Custom last" '["ddd d MMM  HH:mm", "Custom\u2026"]' clock_model_edges
expect_poll "every clock preset previews with Qt.formatDateTime" '[]' clock_previews
expect "choosing a clock preset is accepted" chosen choose_clock 4
expect_poll "the chosen clock preset writes its format" '"HH:mm"' user_clock
clock_changes="$(config_changes)" || fail "configuration counter unreadable before clock Custom"
expect "choosing Custom opens the row" chosen choose_clock 8
expect "choosing Custom writes no configuration" "$clock_changes" config_changes
expect_poll "the Custom row opens with the configured format and a drawn preview" '[true, "HH:mm", "", true, true]' clock_custom_state
expect "an invalid custom clock edit is typed into the editor" edited edit_clock_custom "'abc"
type_keys -k Return || fail "sending Return to the invalid custom clock format failed"
expect_poll "the invalid custom clock format shows the shared problem" '[true, "'\''abc", "Close the quoted text.", true, false]' clock_custom_state
expect "the invalid custom clock format writes nothing" "$clock_changes" config_changes
expect "the invalid custom clock format raises no manager refusal" '""' clock_settings_reply
expect "a valid custom clock edit is typed into the editor" edited edit_clock_custom "yyyy-MM-dd HH:mm:ss"
expect "a typed custom clock format is not written before Enter" "$clock_changes" config_changes
type_keys -k Return || fail "sending Return to the valid custom clock format failed"
expect_poll "the valid custom clock format writes" '"yyyy-MM-dd HH:mm:ss"' user_clock

# A disposable SettingField keeps the same editor and observes apply.
# Each mutation keeps the code it tests and removes one guarantee.
choice_plugin="$repo/shell/plugins/vgs.settings"
choice_source_revision() {
  "$repo/bin/vgshell-scan" --require-base "$repo/shell/plugins" |
    py_reply 'import json,sys; print(next(entry["revision"] for entry in json.load(sys.stdin) if entry["dir"] == sys.argv[1]))' "$choice_plugin"
}
choice_revision_before="$(choice_source_revision)" || fail "the Settings source revision is unreadable before the controls"
# loads: shell/Ui/controls/SettingField.qml -- the private choice controls start from the shipped field
settings_create_source_controls "$choice_plugin" smoke-choices shell/Ui/controls/SettingField.qml \
  ChoicesGood:settings-choice-observe ChoicesNoModel:settings-choice-no-model \
  ChoicesWriteLabel:settings-choice-applies-label ||
  { fail "the choice controls could not be written"; return 1; }
choice_props='{"spec":{"type":"string","label":"Device","optionsFrom":"devices"},"value":"","choices":[{"label":"Alpha","value":""},{"label":"Beta","value":"b"}]}'
for control in "${settings_source_names[@]}"; do
  expect "the probe builds $control" ok ipc smoke popupLoad "$control" "$settings_source_dir/$control.qml" window vgs.settings "$choice_props"
done
expect "the unchanged field copy draws the model" 2 ipc smoke popupRead ChoicesGood smokeCount
expect "the control without the status model draws no choices" 0 ipc smoke popupRead ChoicesNoModel smokeCount
expect "the unchanged copy chooses an offered item" ok ipc smoke popupCall ChoicesGood smokeChoose
expect "the unchanged copy applies the stable value" '"b"' ipc smoke popupRead ChoicesGood smokeApplied
expect "the unchanged copy restores the configured index after an unsaved choice" 0 ipc smoke popupRead ChoicesGood smokeIndex
expect "the label-writing control chooses the same item" ok ipc smoke popupCall ChoicesWriteLabel smokeChoose
expect "the label-writing control breaks stable-value readback" '"Beta"' ipc smoke popupRead ChoicesWriteLabel smokeApplied
choice_revision_with_controls="$(choice_source_revision)" || fail "the Settings source revision is unreadable with the controls"
if [[ $choice_revision_with_controls != "$choice_revision_before" ]]; then
  ok "control: leaving generated copies changes the Settings source revision"
else
  fail "control: generated copies did not change the Settings source revision"
fi
settings_remove_source_controls || { fail "removing the choice controls failed"; return 1; }
smoke_row_abandon=()
expect "dropping the controls restores the Settings source revision" "$choice_revision_before" choice_source_revision
# Work that needs the user alone marks the list, with its count. A required
# tool leaves the page once it is installed. An optional tool marks nothing.
for setup_id in vgs.jarvis vgs.google-drive vgs.voice; do
  expect "the window opens $setup_id's page for its tabs" ok ipc smoke invokeInstance window vgs.settings openPlugin "$setup_id"
  expect_poll "$setup_id, whose required steps are open, has Settings and Details alone" '["Settings", "Details"]' page_tabs
done
bare_mark() { ipc smoke scopedWindowGeometry window vgs.settings NavigationRow Bare "$1" "$2" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
bare_requirement() { settings_rows | py_reply 'import json,sys; r=[q["state"] for p in json.load(sys.stdin) if p["id"] == "acme.bare" for q in p["requirements"] if q["name"] == "vgs-smoke-absent"]; print(r[0] if r else "unlisted")'; }
bare_list() {
  expect "the window shows its list for the fixture" '' ipc smoke invokeInstance window vgs.settings showList ''
  expect_poll "the list shows" '""' settings_page
}
bare_manifest="$home/.config/vgshell/plugins/acme.bare/manifest.json"
[[ -f $bare_manifest && ! -L $bare_manifest ]] || { fail "the bare fixture's manifest is absent or a symlink"; return 1; }
bare_list
expect_poll "the fixture's list row resolves by its chevron" drawn bare_mark Icon chevron-right
expect_poll "a missing optional tool draws no list mark" absent bare_mark Badge 1
settings_click NavigationRow Bare || fail "the click on the fixture failed"
expect_poll "the row opens the fixture" '"acme.bare"' settings_page
expect_poll "no required work opens Settings" Settings settings_tab_text
expect_poll "the optional tool is the only row and needs no group title" '[]' section_names
expect "the optional tool offers its install" '["vgs-smoke-absent", "", "Install", "A command no sandbox has"]' step_drawn vgs-smoke-absent
cp -- "$bare_manifest" "$sandbox/bare-setup-manifest"
settings_optional_owned=false
settings_restore_optional_tool() {
  local status=0
  if [[ $settings_optional_owned == true ]]; then
    if rm -f -- "${shim:?}/vgs-smoke-absent"; then settings_optional_owned=false; else status=1; fi
  fi
  cp -- "$sandbox/bare-setup-manifest" "$bare_manifest" || status=1
  return "$status"
}
smoke_row_abandon=(settings_restore_optional_tool)
python3 - "$bare_manifest" <<'PYTHON'
from pathlib import Path
import json, sys
path=Path(sys.argv[1])
assert not path.is_symlink()
manifest=json.loads(path.read_text())
requirement=next(row for row in manifest["requirements"] if row["command"]=="vgs-smoke-absent")
assert requirement["optional"] is True
requirement["optional"]=False
path.write_text(json.dumps(manifest))
PYTHON
rescan "the fixture now requires its missing tool"
expect_poll "the required tool is missing" missing bare_requirement
bare_list
expect_poll "required work draws its count" drawn bare_mark Badge 1
settings_click NavigationRow Bare || fail "the click on required work failed"
expect_poll "required work opens Settings" Settings settings_tab_text
expect_poll "the missing tool stands in Needs attention with its install" '["vgs-smoke-absent", "todo", "Install", "A command no sandbox has"]' step_drawn vgs-smoke-absent
if [[ -e $shim/vgs-smoke-absent || -L $shim/vgs-smoke-absent ]]; then
  fail "settings: the optional tool's stand-in is already present"
  return 1
fi
settings_optional_owned=true
printf '#!/bin/sh\nexit 0\n' >"$shim/vgs-smoke-absent"
chmod 755 "$shim/vgs-smoke-absent"
rescan "the required tool is supplied"
expect_poll "the scan finds the required tool present" present bare_requirement
expect_poll "an installed tool leaves Needs attention, which goes with it" '[]' section_names
expect "a deep link opens Settings" ok ipc shell summon window vgs.settings '{"plugin":"acme.bare"}'
expect_poll "the deep link shows Settings" Settings settings_tab_text
settings_restore_optional_tool
smoke_row_abandon=()
rescan "the fixture restores its optional tool"
expect_poll "the restored optional tool is missing" missing bare_requirement
bare_list
expect_poll "the restored fixture's list row resolves by its chevron" drawn bare_mark Icon chevron-right
expect_poll "the restored optional tool marks nothing" absent bare_mark Badge 1
expect "the window opens the status fixture's page again" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.status
expect "disabling the status fixture from its page is allowed" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.status", false]}'
expect_poll "the off Device field offers a custom value" '[{"label": "Custom\u2026", "custom": true}]' device_model
settings_details
expect_poll "a disabled plugin's Details draws no reading" '[]' drawn_status
settings_settings
expect_poll "a disabled plugin draws no Needs attention, and keeps its extras" '["Extras"]' section_names
expect "the off fixture has no setup step on Settings" '"rows=0"' token_drawn
expect "enabling the status fixture from its page is allowed" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.status", true]}'
expect_poll "the enabled fixture's service has its status capability again" '"ok"' ipc smoke readInstance service acme.status startReply
expect "the enabled fixture offers devices again" ok ipc acme.status invoke set 'devices=[{"label":"Alpha","value":"a"},{"label":"Beta","value":"b"}]'
expect_poll "the Device select returns with the plugin" '[0, "Alpha", "", true]' device_state
expect "the returned select lists the published choices, then Custom…" '[{"label": "Alpha", "value": ""}, {"label": "Beta", "value": "b"}, {"label": "Custom\u2026", "custom": true}]' device_model
expect "disabling the status fixture again is allowed" ok ipc smoke invokeInstanceArgs window vgs.settings setEnabled '{"args":["acme.status", false]}'
expect_poll "the Device select keeps its custom choice" '[{"label": "Custom\u2026", "custom": true}]' device_model
expect "the window opens the notifications' page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.notifications
expect_poll "the notifications' page opens on its Settings tab" 0 settings_tab
# The workspace key list stands beside its Settings choice when photos are
# off. A disabled plugin reports no account state and offers no token
# edit: the list draws no head and no key, only one sentence of its own in
# their place, neither the list's label nor its hint.
slack_list_unreported="$(python3 -c 'import json,sys
status=json.load(open(sys.argv[1]))["status"]
print(json.dumps([[status[key]["label"], "unreported", None, ""] for key in ("soundRuleSetup", "slackTokens")]))' "$repo/shell/plugins/vgs.notifications/manifest.json")"
# slack_list_drawn: `one-sentence` while the page draws one row of one text
# that is neither the list's label nor its hint and names the plugin, else
# the rows it draws. Of the sentences a list with no key reads
# (Steps.keyListView), only the off one names the plugin: the starting one
# names the list alone.
slack_list_drawn() { ipc smoke itemTexts window vgs.settings StatusRow | py_reply 'import json,sys
manifest = json.load(open(sys.argv[1]))
entry = manifest["status"]["slackTokens"]
rows = json.load(sys.stdin)
one = len(rows) == 1 and len(rows[0]) == 1 and rows[0][0] not in ("", entry["label"], entry["hint"]) and manifest["name"] in rows[0][0]
print("one-sentence" if one else json.dumps(rows))' "$repo/shell/plugins/vgs.notifications/manifest.json"; }
expect_poll "with Slack photos off the disabled notifications list the workspace keys unreported" "$slack_list_unreported" status_of vgs.notifications
expect_poll "Settings draws the off sentence in place of the workspace keys while photos are off" one-sentence slack_list_drawn
# Changing the photos setting keeps the same supported connection path.
set_slack_photos on
expect_poll "the disabled notifications list the workspace keys unreported" "$slack_list_unreported" status_of vgs.notifications
expect_poll "Settings draws the off sentence and no line per account" one-sentence slack_list_drawn
expect "no workspace key line takes an edit" '[[]]' ipc smoke statusRowInputs window vgs.settings
set_slack_photos absent
expect_poll "turning photos off again keeps the workspace keys unreported" "$slack_list_unreported" status_of vgs.notifications

# Pointer scrolling (docs/architecture/design-system.md § Pointer): a mouse drag on the page
# leaves it where it was, a wheel notch scrolls it, and Tab still scrolls
# each focused
# row into view. The control gives the same page Qt's left-button drag back
# through the probe, and the same drag then scrolls it.
swipe_text="Fixture field 0"
settings_view() { ipc smoke viewHolding window vgs.settings "$swipe_text"; }
settings_view_y() { settings_view | py_reply 'import json,sys; print(json.load(sys.stdin)["contentY"])'; }
settings_view_kind() { settings_view | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v["type"], v["acceptedButtons"]]))'; }
expect "the window opens the fixture's page for the scroll rows" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
expect_poll "the page draws the fixture's fields for the scroll rows" '[40, 0]' scroll_fixture_fields
expect "the page scrolls in a ScrollArea that takes no mouse button" '["ScrollArea", 0]' settings_view_kind
expect "a mouse drag on the page leaves it where it was" still view_pointer window:Plugins window vgs.settings "$swipe_text" drag
expect "a wheel notch on the page scrolls it" moved view_pointer window:Plugins window vgs.settings "$swipe_text" wheel
expect "control: the probe gives the page Qt's left-button drag" 0 ipc smoke setViewButtons window vgs.settings "$swipe_text" 1
expect "control: the same drag then scrolls the page" moved view_pointer window:Plugins window vgs.settings "$swipe_text" drag
expect "the page takes no mouse button again" 1 ipc smoke setViewButtons window vgs.settings "$swipe_text" 0
# Touchpad scrolling (docs/architecture/design-system.md § Pointer): a two-finger swipe of
# 40 px of axis length moves the page as far as GTK moves a list, and a
# wheel notch still
# moves it Qt's own step, 72 px. The control turns the page's touchpad
# scroll off through the probe, and the same swipe then moves the page Qt's
# one pixel per pixel. Each starts from the page's top, which a long swipe
# up reaches. They run on the row's scroll fixture, whose forty fields
# leave the swipe the room view_swipe asks for, seven times its length, at
# the window's screen cap. The Tab row reads this same long page.
expect "the window opens the scroll fixture for the touchpad rows" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
swipe_view_kind() { ipc smoke viewHolding window vgs.settings "$swipe_text" | py_reply 'import json,sys; print(json.load(sys.stdin)["type"])'; }
expect_poll "the scroll fixture's first field lies in the page's ScrollArea for the touchpad rows" ScrollArea swipe_view_kind
settings_travel() {
  view_travel window:Plugins window vgs.settings "$swipe_text" swipe -2000 0 >/dev/null || return 1
  "$@"
}
settings_swipe() { settings_travel view_swipe window:Plugins window vgs.settings "$swipe_text" 40; }
expect "a two-finger swipe moves the page as far as it moves a GTK list" as-gtk settings_swipe
expect "control: the probe turns the page's touchpad scroll off" true ipc smoke setViewTouchpad window vgs.settings "$swipe_text" false
expect "control: the same swipe then moves the page one pixel per pixel" as-qt settings_swipe
expect "the page's touchpad scroll is on again" false ipc smoke setViewTouchpad window vgs.settings "$swipe_text" true
expect "a wheel notch moves the page Qt's step" 72 settings_travel view_travel window:Plugins window vgs.settings "$swipe_text" wheel 1 80
expect "the window opens the long fixture again for the Tab row" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
expect_poll "the page draws the long fixture's fields again for the Tab row" '[40, 0]' scroll_fixture_fields
scroll_first_enabled() { ipc smoke invokeInstance window vgs.settings fieldBoolean '{"id":"acme.settings-scroll","key":"field0"}' | py_reply 'import json,sys; print(json.load(sys.stdin)["enabled"])'; }
expect "the unlisted long fixture has editable fields while off" True scroll_first_enabled
expect "the fixture is still off" False plugin_enabled acme.settings-scroll
expect "the inert long fixture enables for keyboard scrolling" ok ipc shell setPluginEnabled acme.settings-scroll true
expect_poll "the long fixture is now on" True plugin_enabled acme.settings-scroll
expect_poll "the long fixture's first field can take the keyboard" True scroll_first_enabled
expect "the Tab fixture starts at the top" 0 page_scrolled 0
# Tab until the page scrolls, each focused item read in view. The control's
# drag can leave a flick running, so the page first holds one position for
# two readings 0.1 s apart, for up to 3 s.
settings_tab_reveal() {
  local before last focus now
  before="$(settings_view_y)" || return 1
  for _ in $(seq 1 30); do
    sleep 0.1
    last="$before"
    before="$(settings_view_y)" || return 1
    [[ $before == "$last" ]] && break
  done
  [[ $before == "$last" ]] || { printf 'unsettled contentY=%s\n' "$before"; return 0; }
  [[ $before == 0 ]] || { printf 'setup-not-at-top contentY=%s\n' "$before"; return 0; }
  for _ in $(seq 1 40); do
    type_keys -k Tab || return 1
    focus="$(ipc smoke focused window vgs.settings)" || return 1
    python3 -c 'import json,sys; r=json.loads(sys.argv[1]); sys.exit(0 if isinstance(r, list) and len(r) == 5 and r[4] else 1)' "$focus" 2>/dev/null || { printf 'out-of-view=%s\n' "$focus"; return 0; }
    now="$(settings_view_y)" || return 1
    if [[ $now != "$before" ]]; then printf 'ok\n'; return 0; fi
  done
  printf 'not-scrolled contentY=%s\n' "$before"
}
expect "Tab scrolls the page to bring each focused row into view" ok settings_tab_reveal
rest_pointer || fail "moving the pointer off the Settings window failed"

# Open with, on the Clock page: the select offers the default browser and
# each profile of the Chromium-family browsers, which Clock's service
# reads from each browser's `Local State` when the list opens. The fixture
# configurations (scripts/smoke/fixtures/browsers/) are planted under the
# sandbox's configuration only after the service's first read, so only a
# read at the open can list them, and removed after. Every browser command
# resolves to the device fakes' stand-in (scripts/smoke/devices.sh), which
# records its argv, so the day the calendar opens in the chosen profile
# starts no browser. The control is a copy of Clock whose service answers
# the open without a read: the same listing then misses the profiles.
open_with_field() { ipc smoke invokeInstance window vgs.settings fieldChoice '{"id":"vgs.clock","key":"openWith"}'; }
open_with_listed() { open_with_field | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["list"]["open"], [c["label"] for c in d["model"]]]))'; }
open_with_model() { open_with_field | py_reply 'import json,sys; print(json.dumps([[c["label"], c["value"]] for c in json.load(sys.stdin)["model"]]))'; }
# Space on the select, focused as Tab focuses it, opens its list.
open_with_open() {
  [[ $(ipc smoke invokeInstance window vgs.settings focusField '{"id":"vgs.clock","key":"openWith"}') == focused ]] || { echo unfocused; return; }
  type_keys -k space && echo ok
}
settings_fit_acknowledged() { window_fit vgs.settings Plugins; }
# window_fit_judge (scripts/smoke/app-window.sh) on planted readings; it prints the first it gets wrong. The
# placing one is what the host holds when no placement reaches Hyprland.
settings_fit_cases() {
  local name want phase confirmed handled page native client got
  while IFS='|' read -r name want phase confirmed handled page native client; do
    got="$(window_fit_judge "{\"phase\":\"$phase\",\"confirmed\":$confirmed,\"handledContent\":$handled,\"contentHeight\":$page}" "[0,0,600,$native]" "[[600,$client]]")" || got=failed
    [[ $got == fitted ]] || got=refused
    [[ $got == "$want" ]] || { printf '%s=%s\n' "$name" "$got"; return; }
  done <<'CASES'
exact|fitted|ready|true|559|559|559|559
mapped-at-its-height|fitted|initial|false|null|559|559|559
mapped-one-pixel-taller|refused|initial|false|null|559|560|560
one-pixel-taller|fitted|ready|true|559|559|560|560
one-pixel-shorter|refused|ready|true|559|559|558|558
two-pixels-taller|refused|ready|true|559|559|561|561
placing|refused|placing|false|null|559|420|420
unconfirmed|refused|ready|false|559|559|560|560
stale-page|refused|ready|true|420|559|560|560
qt-behind-hyprland|refused|ready|true|559|559|559|560
CASES
  echo judged
}
choose_open_with() { ipc smoke invokeInstance window vgs.settings chooseField "{\"id\":\"vgs.clock\",\"key\":\"openWith\",\"index\":$1}"; }
user_open_with() { python3 -c 'import json,sys; print(json.dumps(next((r.get("openWith", "absent") for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"]=="vgs.clock"), "absent")))' "$home/.config/vgshell/shell.json"; }
plant_browsers() { cp -R -- "$repo/scripts/smoke/fixtures/browsers/." "$home/.config/"; }
remove_browsers() { rm -rf -- "${home:?}/.config/chromium" "${home:?}/.config/BraveSoftware"; }
open_with_profiles='[true, ["Default browser", "Chromium: Person 1", "Chromium: Work", "Brave: Home"]]'
expect "the fit check takes a window one pixel taller than its page and refuses a shorter, a taller and an unplaced one" judged settings_fit_cases
# The rounding above, read from the product's own fit. The plugin list is
# longer than the window's cap, so the cap is its page's height, and a theme
# that sets the cap moves the page by a chosen step. With the window's top
# on its monitor's top edge the centred box of any growth starts above the
# origin: the odd growth must end one pixel taller than the page and the
# even one exact. The shrink between them starts below it and is exact. The
# window is opened again after, so the rows below meet it where it maps.
settings_fit_theme="$sandbox/settings-fit-theme.json"
settings_fit_saved=false
if [[ -e $theme ]]; then cp -p -- "$theme" "$settings_fit_theme"; settings_fit_saved=true; fi
settings_fit_cap() { # HEIGHT
  local height
  height="$(plugins_monitor | py_reply 'import json,sys; print(json.load(sys.stdin)["height"])')" || return
  write_theme "$(python3 -c 'import json,sys; print(json.dumps({"schemaVersion": 1, "name": "settings-fit", "tokens": {"size": {"window": {"tallHeightShare": (int(sys.argv[1]) + 0.5) / float(sys.argv[2])}}}}))' "$1" "$height")" && echo ok
}
# The page's height, how much taller the window is, and the check's answer.
settings_fit_reading() {
  local page client
  page="$(ipc smoke windowFitState window vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["contentHeight"])')" || return
  client="$(pinned_now | py_reply 'import json,sys; print(json.load(sys.stdin)[1])')" || return
  printf 'page=%s extra=%s %s\n' "$page" "$((client - page))" "$(settings_fit_acknowledged)"
}
settings_fit_top() { pinned_now | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
settings_fit_raise() {
  local address box mon
  address="$(window_address Plugins)" && box="$(one_window Plugins)" && mon="$(plugins_monitor)" || return
  hypr dispatch "$(python3 -c 'import json,sys; print("hl.dsp.window.move({ x = %d, y = %d, relative = false, window = \"address:%s\" })" % (json.loads(sys.argv[1])[0], json.loads(sys.argv[2])["y"], sys.argv[3]))' "$box" "$mon" "$address")"
}
settings_fit_restore() {
  local status=0
  if [[ $settings_fit_saved == true ]]; then write_theme "$(<"$settings_fit_theme")" || status=1; else rm -f -- "${theme:?}" || status=1; fi
  return "$status"
}
smoke_row_abandon=(settings_fit_restore)
expect "the plugin list shows for the fit's rounding" ok ipc shell summon window vgs.settings '{}'
expect_poll "the plugin list is the shown page" '""' ipc smoke readInstance window vgs.settings page
expect "the cap takes the list to 600 pixels" ok settings_fit_cap 600
geometry expect_poll "the window follows the list to 600 pixels exactly" "page=600 extra=0 fitted" settings_fit_reading
expect "the window's top goes to the monitor's top edge" ok settings_fit_raise
geometry expect_poll "the window's top is on the monitor's top edge" 0 settings_fit_top
expect "the cap takes the list to 701 pixels" ok settings_fit_cap 701
geometry expect_poll "an odd growth past the origin ends one pixel taller than the page" "page=701 extra=1 fitted" settings_fit_reading
expect "the cap takes the list back to 600 pixels" ok settings_fit_cap 600
geometry expect_poll "an odd shrink ends exact" "page=600 extra=0 fitted" settings_fit_reading
expect "the cap takes the list to 700 pixels" ok settings_fit_cap 700
geometry expect_poll "an even growth past the origin ends exact" "page=700 extra=0 fitted" settings_fit_reading
settings_fit_restore || fail "the theme is put back after the fit's rounding"
expect_poll "the cap is the theme's own again" "$pinned_list" pinned_box
smoke_row_abandon=()
expect "the window closes after the fit's rounding" ok ipc shell hide window vgs.settings
expect_poll "the window is gone after the fit's rounding" 0 window_count Plugins
expect "the window opens again after the fit's rounding" ok ipc shell summon window vgs.settings '{}'
expect_poll "the window maps again at the pinned top" pinned pinned_match
settings_abandon_open_with() {
  local status=0
  [[ $(ipc shell hide window vgs.settings) == ok ]] || status=1
  [[ $(ipc shell setPluginPlaced vgs.settings false) == ok ]] || status=1
  return "$status"
}
smoke_row_abandon=(settings_abandon_open_with)
expect "the window opens the Clock page for Open with" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.clock
geometry expect_poll "the untouched Settings window fits the Clock page" fitted settings_fit_acknowledged
expect_poll "before any open the select shows the default browser and the unavailable saved choice" '[false, ["Default browser", "Saved choice"]]' open_with_listed
plant_browsers
expect "the closed select keeps the saved choice without listing profiles from disk" '[["Default browser", ""], ["Saved choice", "chromium/Default"]]' open_with_model
expect "Space opens the Open with list" ok open_with_open
expect_poll "the open list reads each fixture profile, the default browser first" "$open_with_profiles" open_with_listed
expect "each profile offers its browser and directory, the default browser the unset value" '[["Default browser", ""], ["Chromium: Person 1", "chromium/Default"], ["Chromium: Work", "chromium/Profile 1"], ["Brave: Home", "brave/Profile 2"]]' open_with_model
expect "choosing Brave: Home is allowed" chosen choose_open_with 3
expect_poll "the file stores the browser and its profile directory" '"brave/Profile 2"' user_open_with
# Open a day of this month at the address from the migrated Bar settings.
expect "the shell resolves brave to the device stand-in" "$shim/brave" shell_resolves brave
read -r open_with_day open_with_url < <(python3 -c 'import datetime
t=datetime.date.today(); d=14 if t.day==15 else 15
print(d, "https://example.invalid/calendar/%d/%d/%d" % (t.year, t.month, d))')
open_with_before="$(device_calls brave | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')"
open_with_calls() { device_calls brave | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[int(sys.argv[1]):]))' "$open_with_before"; }
device_reply brave 0 "" "--profile-directory=Profile 2" "$open_with_url"
expect "the calendar opens for a day in the chosen profile" ok calendar_summon
expect_poll "the calendar shows this month" "$(calendar_want 0)" calendar_read
expect "day $open_with_day is pressed" ok calendar_day "$open_with_day"
expect_poll "day $open_with_day opens in Brave with its Home profile" "$(python3 -c 'import json,sys; print(json.dumps([["--profile-directory=Profile 2", sys.argv[1]]]))' "$open_with_url")" open_with_calls
expect_poll "the calendar closes once the day opened" closed calendar_read
device_reply_clear brave
expect "choosing the default browser again is allowed" chosen choose_open_with 0
expect_poll "the default browser stores the empty string" '""' user_open_with
remove_browsers
expect "Space opens the Open with list with no browser profile on disk" ok open_with_open
expect_poll "with no Chromium-family profile the open list offers the default browser alone" '[true, ["Default browser"]]' open_with_listed
type_keys -k Escape || fail "closing the Open with list failed"
expect_poll "Escape closes the Open with list" '[false, ["Default browser"]]' open_with_listed
expected_errors+=(
  'plugins: hidden by a higher-precedence plugin with the same id: vgs\.clock'
  'plugins: former id claim ignored id=vgs\.clock reason=installed formerIds=vgs\.bar/center-clock$'
)
settings_control_source=
settings_release_control() {
  [[ -n $settings_control_source ]] || return 0
  release_plugin_control "$settings_control_id" "$settings_control_source" || return
  settings_control_source=
}
settings_abandon_control() {
  [[ -n $settings_control_source ]] || return 0
  settings_release_control || return
  rescan "a rescan drops the abandoned $settings_control_id control"
}
settings_control_id=vgs.clock
settings_abandon_open_with_control() {
  local status=0
  settings_abandon_control || status=1
  remove_browsers || status=1
  settings_abandon_open_with || status=1
  return "$status"
}
smoke_row_abandon=(settings_abandon_open_with_control)
publish_plugin_control settings-clock-no-profiles vgs.clock settings_control_source ||
  { fail "could not publish the settings-clock-no-profiles control"; return 1; }
ok "the Open with control answers the open without a read"
rescan "a rescan picks the Open with control"
expect_poll "control: the copy's service publishes the default browser at its start" '[false, ["Default browser"]]' open_with_listed
plant_browsers
expect "control: Space opens the copy's Open with list" ok open_with_open
expect_log "control: the copy's service answers the open" 1 'vgs\.clock: profiles read=off'
expect "control: with the read off the open list misses the fixture profiles" '[true, ["Default browser"]]' open_with_listed
type_keys -k Escape || fail "control: closing the Open with list failed"
remove_browsers
settings_release_control
rescan "a rescan drops the Open with control"
smoke_row_abandon=(settings_abandon_open_with)

expect "the gear closes the Settings window after the edit rows" ok ipc smoke invokeInstance "$(bar_key)" vgs.settings toggle ''
expect_poll "the Settings window is gone after the edit rows" 0 window_count Plugins
expect "taking the Settings plug off the bar after the edit rows is allowed" ok ipc shell setPluginPlaced vgs.settings false
expect_poll "the Settings plug left every bar" True gear_gone
smoke_row_abandon=()

# Control of the page rows: a copy of the Settings plugin whose page opens
# on Details, drops the return to the top and forwards no key to its
# pages. The same readers read the fixture's page open on Details, Ctrl+Tab
# from the back button leave the scroll fixture where it was, and that page
# keep the scroll the row gave it across a page change.
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.settings')
settings_control_id=vgs.settings
smoke_row_abandon=(settings_abandon_control)
publish_plugin_control settings-page-navigation vgs.settings settings_control_source ||
  { fail "could not publish the settings-page-navigation control"; return 1; }
ok "the page control opens on Details, drops the return to the top and forwards no key"
ok "the page control's window opens no page for a page reference"
page_link_add || fail "the page link fixture could not be written for the control"
rescan "a rescan picks the page control"
settings_page_open acme.probe
expect_poll "control: a page copy that opens on Details reads Details" "1 absent drawn" page_shown
expect "control: the copy opens the scroll fixture" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.settings-scroll
expect_poll "control: the copy's scroll fixture opens on Details too" 1 settings_tab
type_keys -M ctrl -k Tab -m ctrl || fail "control: sending Ctrl+Tab to the copy's back button failed"
type_keys -k Tab -k Tab || fail "control: tabbing to the copy's strip failed"
expect_poll "control: the copy's strip holds the keyboard" "$strip_focused" page_focus
expect "control: a page that forwards no key leaves Ctrl+Tab from the back button unanswered" 1 settings_tab
# Use the same Settings to Details switch as the first real scroll check.
# On the way back the hidden FirstView briefly has no height. Flickable
# then clamps the shared scroll position even with the reset removed.
type_keys -k Left || fail "control: opening the copy's Settings failed"
expect_poll "control: the copy shows Settings before scrolling" 0 settings_tab
expect_poll "control: the copy draws all Settings fields before scrolling" '[40, 0]' scroll_fixture_fields
expect_poll "control: the copy's Settings have room for the scroll" True page_scroll_ready 300
expect "control: the copy's Settings take the row's scroll" 300 page_scrolled 300
type_keys -k Right || fail "control: sending Right to the copy's strip failed"
expect_poll "control: Right shows the copy's Details" 1 settings_tab
expect_poll "control: the copy's Details content is ready" True page_scroll_ready 300
expect "control: a page that drops the return keeps its scroll across the page change" '[300]' page_top
expect "control: the copy opens the page link fixture" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "control: the copy shows the page link fixture's page" '"acme.page-link"' settings_page
settings_tab_click Settings || fail "control: the click on the page link fixture's Settings tab failed"
expect_poll "control: the copy shows the page link fixture's Settings" 0 settings_tab
link_click "$page_link_text" || fail "control: the click on the page reference failed"
read -r page_link_x page_link_y <<<"$pointer_at"
hover "$page_link_x" "$((page_link_y - 60))" || fail "control: moving the pointer off the page reference failed"
expect_poll "control: the pointer has left the page reference" false ipc smoke readMatchingDescendant window vgs.settings LinkText text "$page_link_text" hoveredLink
expect "control: a window that opens no page for a page reference keeps its page" '"acme.page-link"' settings_page
settings_page_close acme.probe
expected_errors+=('summon host: vgs\.settings open\(\) failed: payload tab must be')
expect "a tab without a plugin refuses the summon" "refused: open-failed=vgs.settings" ipc shell summon window vgs.settings '{"tab":"Details"}'
expect "a tab that is not text refuses the summon" "refused: open-failed=vgs.settings" ipc shell summon window vgs.settings '{"plugin":"acme.probe","tab":1}'
expect_poll "a refused tab summon leaves no window" 0 window_count Plugins

# Control of the tab summon and the info dialog's page reference: a copy
# of the Settings plugin whose open() drops the tab and whose field drops
# the info dialog's page reference.
settings_release_control
smoke_row_abandon=()
settings_page_system_want=
settings_abandon_page_control() {
  local status=0
  if [[ -n $settings_page_system_want ]]; then
    [[ $(ipc shell setPluginEnabled vgs.system "$settings_page_system_want") == ok ]] || status=1
  fi
  settings_abandon_control || status=1
  return "$status"
}
smoke_row_abandon=(settings_abandon_page_control)
publish_plugin_control settings-tab-and-info-control vgs.settings settings_control_source "$repo/shell/Ui/controls/SettingField.qml" ||
  { fail "the tab control could not be written"; return 1; }
ok "the tab control drops the summon's tab and the info dialog's page reference"
rescan "a rescan picks the tab control"
settings_info_system_was="$(plugin_enabled vgs.system)" || { fail "the info link control's System enabled state is unreadable"; return 1; }
[[ $settings_info_system_was == True || $settings_info_system_was == False ]] || { fail "the info link control's System enabled state is not boolean"; return 1; }
settings_page_system_want="${settings_info_system_was,,}"
expect "control: enabling the System window for the info link is allowed" ok ipc shell setPluginEnabled vgs.system true
expect_poll "control: the System window is enabled for the info link" True plugin_enabled vgs.system
settings_page_open acme.page-link
expect "control: the copy takes a summon that names a tab" ok ipc shell summon window vgs.settings '{"plugin":"acme.probe","tab":"Details"}'
expect_poll "control: an open() that drops the tab shows Settings" '"acme.probe/Settings"' settings_shown
expect "control: the copy opens the page link fixture for its info dialog" ok ipc smoke invokeInstance window vgs.settings openPlugin acme.page-link
expect_poll "control: the copy shows the page link fixture's page" '"acme.page-link/Settings"' settings_shown
settings_help_open On || fail "control: the click on the On field's help label failed"
expect_poll "control: the copy's info dialog draws its page reference after prose" shown info_link_shown On vgs.sounds
expect_poll "control: no pane is mounted before the info dialog's Sounds link click" '[]' window_panes
expect "control: no System window is open before the info dialog's Sounds link click" 0 window_count 'System Settings'
info_link_click On vgs.sounds || fail "control: the click on the info dialog's page reference failed"
expect_poll "control: the page reference closes the copy's info dialog" absent info_link_shown On vgs.sounds
expect "control: a field that drops the info dialog's page reference opens no pane" '[]' window_panes
expect "control: a field that drops the info dialog's page reference opens no System window" 0 window_count 'System Settings'
expect "control: a field that drops the info dialog's page reference keeps its page" '"acme.page-link/Settings"' settings_shown
expect "control: the info link restores the System window's enablement" ok ipc shell setPluginEnabled vgs.system "$settings_page_system_want"
expect_poll "control: the System window's enablement is as the info link found it" "$settings_info_system_was" plugin_enabled vgs.system
[[ $(plugin_enabled vgs.system) == "$settings_info_system_was" ]] || return 1
settings_page_system_want=
settings_page_close acme.page-link
settings_release_control || return
smoke_row_abandon=()
rm -rf -- "${page_link_fixture:?}"
rm -rf -- "${scroll_fixture:?}"
rescan "a rescan drops the page control and scroll fixture"

# Real Quickshell ScriptModel keeps an unchanged credential editor while
# its required connection enters Needs attention above it and its key list
# changes and moves down together. The unit
# model rebuilds delegates, so this proof uses the running sandbox shell.
# The fixture publishes fake presence only. Replace opens the masked
# editor; this proof never saves a key or calls a secret service.
credential_manifest="$status_dir/manifest.json"
credential_saved_manifest="$sandbox/settings-credentials-manifest.json"
credential_saved_config="$sandbox/settings-credentials-config.json"
credential_enabled="$(ipc shell listPlugins | py_reply 'import json,sys; rows=[r for r in json.load(sys.stdin)["plugins"] if r["id"] == "acme.status"]; assert len(rows) == 1 and type(rows[0]["enabled"]) is bool; print(str(rows[0]["enabled"]).lower())')" || { fail "the credential fixture's enabled state is unreadable"; return 1; }
[[ $credential_enabled == true || $credential_enabled == false ]] || { fail "the credential fixture's enabled state is not boolean"; return 1; }
cp -- "$home/.config/vgshell/shell.json" "$credential_saved_config"
credential_original_widgets="$(bar_widget_ids)" || { fail "the credential fixture's original bar widgets are unreadable"; return 1; }
[[ $credential_original_widgets == \[* ]] || { fail "the credential fixture's original bar widgets are not listed"; return 1; }
expect "the probe saves the fixture's status record" ok ipc smoke settingsCredentialBegin
cp -- "$credential_manifest" "$credential_saved_manifest"
python3 - "$credential_manifest" <<'PYCREDENTIAL'
import json, sys
from pathlib import Path
path=Path(sys.argv[1])
assert not path.is_symlink()
manifest=json.loads(path.read_text())
assert "secrets" not in manifest and "secrets" not in manifest["capabilities"]
manifest["capabilities"].append("secrets")
manifest["secrets"]={"service":"acme-status-keys","label":"Fixture key"}
for key in ("connection","credentials","other"):
    assert key not in manifest["status"]
manifest["status"].update({
    "connection":{"type":"state","label":"Connection","setup":True,"settings":True,"group":"Account","action":{"label":"Change","tui":"setup"}},
    "credentials":{"type":"presenceList","label":"Credentials","settings":True,"group":"Account"},
    "other":{"type":"state","label":"Other step","setup":True}})
path.write_text(json.dumps(manifest))
PYCREDENTIAL
rescan "a rescan adds the fixture's required connection and credentials"
expect "the credential fixture is enabled" ok ipc shell setPluginEnabled acme.status true
expect_poll "the fixture's service has its status capability" '"ok"' ipc smoke readInstance service acme.status startReply
expect "the unrelated fixture check is complete" ok ipc acme.status invoke set 'check={"tone":"ok","text":"Ready"}'
expect "secret-tool remains behind the sandbox stand-in" "$shim/secret-tool" shell_resolves secret-tool
credential_initial='{"connection":{"tone":"ok","text":"Connected"},"credentials":[{"label":"Client ID","value":"present","secret":"acme:id"},{"label":"Client secret","value":"present","secret":"acme:secret"}],"other":{"tone":"warning","text":"Another step is pending"}}'
credential_changed='{"connection":{"tone":"warning","text":"Connection needs credentials"},"credentials":[{"label":"Client ID","value":"present","secret":"acme:id"},{"label":"Client secret","value":"absent","secret":"acme:secret"}],"other":{"tone":"warning","text":"Another step is pending"}}'
credential_state() { ipc smoke settingsCredentialState window vgs.settings; }
credential_initial_state() { credential_state | py_reply 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.startswith("{") else None; print(t.strip() if d is None else json.dumps([d["order"],d["chips"],d["idEditorOpen"],d["secretEditorClosed"]]))'; }
credential_id_editor() { credential_state | py_reply 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.startswith("{") else None; print(t.strip() if d is None else json.dumps(d["idEditorOpen"]))'; }
credential_edit_state() { credential_state | py_reply 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.startswith("{") else None; print(t.strip() if d is None else json.dumps([d["order"],d["chips"],d["idEditorOpen"],d["secretEditorClosed"],d["sameEditor"],d["sameDraft"]]))'; }
credential_result() { credential_state | py_reply 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.startswith("{") else None; print(t.strip() if d is None else json.dumps([d["order"],d["chips"],d["secretActions"],d["secretEditorClosed"],d["sameEditor"],d["sameDraft"]]))'; }
credential_stale() { credential_state | py_reply 'import json,sys; t=sys.stdin.read(); d=json.loads(t) if t.startswith("{") else None; print(t.strip() if d is None else "stale" if d["order"] == ["Connection","Other step","Client ID"] and d["chips"] == ["Saved","Saved"] and d["secretActions"] == ["Save","Cancel"] and not d["secretEditorClosed"] and d["sameEditor"] and d["sameDraft"] else "different-state")'; }
credential_press() {
  local shown box area reading previous=""
  # An editor grows its row within the current window. Reveal again after
  # that layout changes, until the exact action and its scroll area agree
  # on two readings. A transient editor does not resize the window.
  smoke_poll_tries 100 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    shown="$(ipc smoke revealScopedText window vgs.settings StatusLine "$1" RowAction Replace)" || return 1
    [[ $shown =~ ^[0-9.]+$ ]] || { echo "credential_press: no Replace in $1 to reveal: $shown" >&2; return 1; }
    box="$(ipc smoke scopedWindowGeometry window vgs.settings StatusLine "$1" RowAction Replace)" || return 1
    area="$(page_scroll)" || return 1
    [[ $box == \[* && $area == \{* ]] || { echo "credential_press: no action box or scroll area in $1" >&2; return 1; }
    reading="$box/$area"
    if [[ $reading == "$previous" ]]; then
      click_item scoped:Plugins window vgs.settings StatusLine "$1" RowAction Replace
      return
    fi
    previous="$reading"
    sleep 0.1
  done
  echo "credential_press: the action and scroll layout in $1 did not settle" >&2
  return 1
}
credential_case() {
  local label="$1" failed_before="$failures"
  expect "$label: initial fixture values publish in one record" ok ipc smoke settingsCredentialPublish "$credential_initial"
  settings_page_open acme.status
  expect_poll "$label: the pending step precedes the complete connection and its keys with both editors closed" '[["Other step", "Connection", "Client ID"], ["Saved", "Saved"], false, true]' credential_initial_state
  [[ $failures -eq $failed_before ]] || return 1
  credential_press "Client ID" || { fail "$label: Client ID Replace did not open"; return 1; }
  expect_poll "$label: the real Client ID masked editor is laid out" true credential_id_editor
  [[ $failures -eq $failed_before ]] || return 1
  credential_press "Client secret" || { fail "$label: Client secret Replace did not open"; return 1; }
  expect_poll "$label: both real masked editors hold synthetic drafts" held ipc smoke settingsCredentialHold window vgs.settings
  expect_poll "$label: the complete connection and both drafts pass before the changed publication" '[["Other step", "Connection", "Client ID"], ["Saved", "Saved"], true, false, true, true]' credential_edit_state
  # A failed baseline cannot publish the fault's input or count as a
  # successful must-fail control. The existing failure remains recorded.
  [[ $failures -eq $failed_before ]] || return 1
  expect "$label: changed presence and connection publish together" ok ipc smoke settingsCredentialPublish "$credential_changed"
  [[ $failures -eq $failed_before ]]
}
if credential_case "required credentials"; then
  expect_poll "the changed key updates, its editor closes, and the unchanged key keeps its actual editor and draft after the move" '[["Connection", "Other step", "Client ID"], ["Saved", ""], ["Add key"], true, true, true]' credential_result
fi
settings_page_close acme.status
expect "the fixture resets before the old-binding control loads" ok ipc smoke settingsCredentialPublish "$credential_initial"
# Qt 6.12 updates the old modelData.entry binding when the key list moves.
# Assign its initial entry at completion to retain the stale snapshot
# while the row still moves.
settings_control_id=vgs.settings
smoke_row_abandon=(settings_abandon_control)
publish_plugin_control settings-stale-required-entry vgs.settings settings_control_source ||
  { fail "could not publish the settings-stale-required-entry control"; return 1; }
rescan "a rescan loads the existing source-copy control with the old key binding"
if credential_case "control: retained key entry"; then
  expect_poll "control: the old binding keeps the removed credential Saved with its old editor on the moved row" stale credential_stale
fi
settings_page_close acme.status
settings_release_control
smoke_row_abandon=()
cp -- "$credential_saved_manifest" "$credential_manifest"
rescan "a rescan restores the shipped Settings source and the original status fixture"
expect "the fixture's enabled state is restored" ok ipc shell setPluginEnabled acme.status "$credential_enabled"
cp -- "$credential_saved_config" "$home/.config/vgshell/shell.json.next"
mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json"
credential_config_restored() { if cmp -s "$credential_saved_config" "$home/.config/vgshell/shell.json"; then echo unchanged; else echo changed; fi; }
expect "the credential fixture restores the exact original user config" unchanged credential_config_restored
expect_poll "the credential fixture restores the original mounted bar widgets" "$credential_original_widgets" bar_widget_ids
expect "the probe restores the original fixture record and drops its editor references" ok ipc smoke settingsCredentialRestore
rm -- "$credential_saved_manifest" "$credential_saved_config"

# The settings owner distinguishes invalid JSON from a parsed but invalid
# file. Both notices hand the keyboard to the fixed editor and come back
# until dismissed or the last working bytes return.
settings_file_saved="$sandbox/settings-file-before-error.json"
cp -- "$home/.config/vgshell/shell.json" "$settings_file_saved"
expected_errors+=('config: .*shell[.]json does not parse:' 'config: .*shell[.]json malformed:')
settings_file_state() { ipc shell listPlugins | py_reply 'import json,sys; print(json.load(sys.stdin)["config"]["user"])'; }
settings_file_notice() {
  ipc smoke noticeDrawn | py_reply 'import json,sys; text=sys.stdin.read().strip()
if text == "absent": print(text)
else:
    dialog = json.loads(text)
    print(json.dumps([dialog["message"],dialog["actions"],dialog["focused"]]))'
}
settings_file_expected='["Not saved. Your settings file has an error, so VGS keeps the last working settings.", ["Open settings file", "Close"], "Open settings file"]'
terminal_stand_in
terminal_ready "the settings file editor"
for settings_file_error in unparseable malformed; do
  if [[ $settings_file_error == unparseable ]]; then
    user_config_write printf '%s\n' '{'
  else
    user_config_write python3 - "$settings_file_saved" <<'PY_SETTINGS_FILE'
import json, sys
with open(sys.argv[1]) as source:
    config = json.load(source)
config["plugins"] = 42
print(json.dumps(config))
PY_SETTINGS_FILE
  fi
  expect_poll "the owner reads $settings_file_error" "$settings_file_error" settings_file_state
  expect_poll "$settings_file_error shows the exact explanation and action" "$settings_file_expected" settings_file_notice
  expect_poll "$settings_file_error takes the keyboard" true ipc smoke noticeFocused
  hold_runs
  forget_record
  type_keys -k Return || fail "the settings file action did not take Return"
  expect_poll "$settings_file_error opens only the user settings file" "$(words core/edit "$core_vgshell" edit vgshell/shell.json)" recorded_tail
  expect_poll "the notice yields while the editor is open" absent ipc smoke noticeKeyboardMode
  release_runs
  expect_run_end "the settings file editor ends" core/edit
  expect_poll "the unanswered settings notice returns" true ipc smoke noticeFocused
  type_keys -k Escape || fail "the settings notice did not dismiss"
  expect_poll "the settings notice closes" absent ipc smoke noticeKeyboardMode
  expect "the editor fixture changed no bytes" "$settings_file_error" settings_file_state
  user_config_restore "$settings_file_saved"
  expect_poll "restoring the file clears the error" loaded settings_file_state
done

# The dispatch queue, driven through the fixture's compositor capability.
# Every queue row ends on workspace 2 and is reset to workspace 1 without
# a row of its own; the reset is the same dispatch the row just proved.
reset_workspace() { probe dispatch "focusWorkspace 1" >/dev/null && expect_poll "the compositor is back on the first workspace" 1 active_ws; }
expect "two workspace requests are accepted back to back" "ok,ok" probe batch "focusWorkspace 2;focusWorkspace 1"
expect_poll "the compositor ends on the later of two queued requests" 1 active_ws
expect "two workspace requests in the other order are accepted" "ok,ok" probe batch "focusWorkspace 1;focusWorkspace 2"
expect_poll "the compositor ends on the later request in that order too" 2 active_ws
reset_workspace
if queue_limit="$(node -e 'process.stdout.write(String(require("./bin/lib/qml-library.js").load("shell/Core/Dispatch.js").QUEUE_LIMIT))')"; then
  expected_errors+=('compositor: refused: dispatch-queue=full ')
  overflow() { probe flood "$((queue_limit + 2)) focusWorkspace 1" | sed 's/ request=.*//'; }
  expect "the request past the queue bound is refused" "refused: dispatch-queue=full limit=$queue_limit" overflow
  # The overflow leaves the queue full until the request running at the
  # time finishes, and a request refused as full is not queued, so the
  # request is repeated until one is accepted. Under 40 busy loops on the
  # owner's machine (host cachy, AMD Ryzen 9 9950X, 32 threads) on
  # 2026-09-27, eleven runs of an instrumented copy of this row under
  # scripts/qml-smoke.sh saw acceptance within 187 ms after at most one
  # refusal, and the queue drain behind it within 1693 ms; expect_poll
  # polls both at 0.2 s for up to 5 s.
  expect_poll "a request after the overflow is accepted" ok probe dispatch "focusWorkspace 2"
  expect_poll "the queue drains after the overflow" 2 active_ws
  reset_workspace
else
  fail "Dispatch.QUEUE_LIMIT unreadable"
fi
# A hyprctl that cannot start: the request is logged as a failed start and
# the next request runs.
expected_errors+=('compositor: dispatch-start=failed ')
shim_hyprctl unstartable
expect "a request whose process cannot start is accepted" ok probe dispatch "focusWorkspace 2"
expect_log "the failed start is logged with its request" 1 'compositor: dispatch-start=failed request='
shim_hyprctl real
expect "a request after the failed start is accepted" ok probe dispatch "focusWorkspace 2"
expect_poll "the queue runs again after a failed start" 2 active_ws
reset_workspace
