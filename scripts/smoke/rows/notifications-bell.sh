# The notifications' bell on the bar, vgs.notifications' bar widget.
# Enabling the plugin places the bell in its default section, the right.
# The service publishes the `bell` status, and the widget on the first
# bar reads it back as the view it derives: its icon, whether it draws in
# the bar's active colour, and its accessible name. The row drives
# Do Not Disturb and Sound through the service's `silence` and `sound`
# handlers: normal, Do Not Disturb on, both on, sound off alone and
# normal again. With Do Not Disturb on, synthetic normal notifications go
# to the Inbox without showing on screen. The bell's unread count and
# its drawn corner badge follow them: none at zero, the number up to 9,
# 9+ above it, and none again after Mark read.
# Pointer clicks on the bell: one opens the inbox, the next closes it, and
# a click that follows a closing click with no read between them opens it
# again; each click is a toggle the summon host decides and logs. The
# inbox is a layer panel, which the host drops at once on hide, so the
# host has no closing phase for it: the click pair reads two clicks in a
# row, not a click during a close motion. Before each click the run log
# gets what the click finds: the service's panel state, the host's and the
# host's toggle lines so far.
# An inbox just opened, by the bell or by the `inbox` handler SUPER+N
# runs, shows no edge light on its header or any row; the row under the
# pointer shows it alone; Tab out of the list lights no card and Shift+Tab
# back lights the selected one; a toast arriving on screen shows it.
# With the bell in the bar's left, centre and right sections, a bell click
# opens the inbox at the top left, top centre and top right of the
# screen, its header and cards the banners' gap from the top and the side;
# the `inbox` handler opens it where Position puts it.
# The widget's own toggle, the bar item's click handler, opens and closes
# the inbox. The row ends with the plugin disabled and the user file it
# found.
# On the code before VGS-2886's fix these assertions read the fault: the
# count of host toggle lines (the bell went through the service's own
# open flag and no host toggle), the left and right zone corners (the
# inbox sat where Position put it), the inbox's edge gap (8 px host margin
# plus 40 px shadow room) and the edge light on open (the header and the
# first card lit). The two-click pair and the centre corner hold on it.
# The controls: the badge reader reads the 9+ reading with its badge
# planted hidden as no badge; the edge-light reader reads a lit header
# beside a lit row, and glass that does not draw as not drawn; the corner
# reader reads planted boxes at the left, centred and at the foot on the
# right.
# No latency is measured; each reading polls every 200 ms for up to 5 s.
set -euo pipefail

bell_row_config="$sandbox/notifications-bell-shell.json"
cp -p -- "$home/.config/vgshell/shell.json" "$bell_row_config"
# Put the user file back and wait for the plugin to go, after an early end
# as at the end.
bell_restore() {
  local status=0
  cp -p -- "$bell_row_config" "$home/.config/vgshell/shell.json.next" &&
    mv -T -- "$home/.config/vgshell/shell.json.next" "$home/.config/vgshell/shell.json" || status=1
  expect "the bell row restores its configuration" ok ipc shell reloadConfig || status=1
  expect_poll "the bell row leaves the notifications disabled" False record_exists vgs.notifications || status=1
  return "$status"
}
smoke_row_abandon=(bell_restore)
# Do Not Disturb mutes app sounds through a WirePlumber rule the sandbox
# never loads, so the mute that outlasts its grace says so.
expected_errors+=('WARN qml: notifications: app sounds: rule=not-loaded ')

bell_read() { ipc smoke readInstance "$(bar_key)" vgs.notifications "$1"; }
# The view the widget derives, as [icon, held, accessible name], or the
# probe's answer while there is no widget.
bell_view() {
  bell_read view | py_reply 'import json,sys
raw=sys.stdin.read().strip()
try: v=json.loads(raw)
except json.JSONDecodeError: print(raw); sys.exit()
print(json.dumps([v["icon"], v["held"], v["label"]]))'
}
# The text the bell's corner badge draws, read from the widget's items as
# descendantGeometry gives them: the shown Badge's Label, `none` while no
# Badge shows, `absent` with no widget.
bell_badge_verdict() { # ITEMS_FILE
  python3 - "$1" <<'PY'
import json, sys

raw = open(sys.argv[1]).read().strip()
if raw == "absent":
    print("absent")
    sys.exit()
items = json.loads(raw)
badges = [i for i, item in enumerate(items) if item["type"] == "Badge" and item["visible"]]
texts = [item["text"] for item in items if item["parent"] in badges and item["type"] == "Label"]
print(json.dumps(texts) if texts else "none")
PY
}
bell_badge() {
  ipc smoke descendantGeometry "$(bar_key)" vgs.notifications >"$sandbox/bell-items.json" || return
  bell_badge_verdict "$sandbox/bell-items.json"
}
bell_toggle() { ipc smoke invokeInstanceArgs "$(bar_key)" vgs.notifications toggle '{"args":[]}'; }

expect "enabling the notifications for the bell is allowed" ok ipc shell setPluginEnabled vgs.notifications true
expect_poll "the notification service for the bell is built" True record_exists vgs.notifications
expect_poll "the bell is on the first bar and reads the service's status" true bell_read published
expect "Do Not Disturb starts off for the bell" off notes silence off
expect "Sound starts on for the bell" on notes sound on
notes dismiss-all >/dev/null # `none` when no toast is on screen
expect "clearing the history before the bell is allowed" ok notes clear-history
expect "marking everything read before the bell is allowed" ok notes mark-read
expect_poll "the bell draws normal with nothing unread" '["bell", false, "Notifications"]' bell_view
expect_poll "the bell draws no badge with nothing unread" none bell_badge

expect "Do Not Disturb turns on for the bell" on notes silence on
expect_poll "the bell draws Do Not Disturb" '["bell-off", true, "Notifications, Do Not Disturb on"]' bell_view
expect "Sound turns off beside Do Not Disturb" off notes sound off
expect_poll "Do Not Disturb wins the icon and the name says both" '["bell-off", true, "Notifications, Do Not Disturb on, sound off"]' bell_view
expect "Do Not Disturb turns off with Sound still off" off notes silence off
expect_poll "the bell draws sound off" '["volume-off", true, "Notifications, sound off"]' bell_view
expect "Sound turns on again" on notes sound on
expect_poll "the bell draws normal again" '["bell", false, "Notifications"]' bell_view

expect "Do Not Disturb turns on for the unread notifications" on notes silence on
for n in 1 2 3; do
  notify smoke-app 0 "Bell $n" "An unread notification" '[]' '{}' 0 >/dev/null
done
expect_poll "the bell counts three unread" 3 bell_read unread
expect_poll "the bell's badge reads 3" '["3"]' bell_badge
expect_poll "the bell's name says the count" '["bell-off", true, "Notifications, Do Not Disturb on, 3 unread"]' bell_view
for n in $(seq 4 11); do
  notify smoke-app 0 "Bell $n" "An unread notification" '[]' '{}' 0 >/dev/null
done
expect_poll "the bell counts eleven unread" 11 bell_read unread
expect_poll "the bell's badge reads 9+ above nine" '["9+"]' bell_badge
cp -p -- "$sandbox/bell-items.json" "$sandbox/bell-items-shown.json"

# The inbox as the user sees it, the summon host's state: open with one
# panel layer and a panel instance, closed with neither, or the readings
# between.
bell_inbox() {
  local layers box
  layers="$(layer_count vgs:panel)" || return
  box="$(ipc smoke instanceGeometry panel vgs.notifications)" || return
  case "$layers" in
    1) [[ $box == \[* ]] && echo open || echo "between layers=1 instance=$box" ;;
    0) [[ $box == absent ]] && echo closed || echo "between layers=0 instance=$box" ;;
    *) echo "between layers=$layers instance=$box" ;;
  esac
}
# What a click on the bell finds, printed to the run log before the click:
# the service's own panel state, the host's and the host's toggle lines so
# far, so a click that leaves the wrong state names what it decided from.
bell_click_seen() { # LABEL
  printf '  info  %s: service panel=%s host=%s host-toggles=%s\n' "$1" "$(note_status panel)" "$(bell_inbox)" "$(log_lines 'summon host: toggle vgs\.notifications ')"
}
bell_click() { click_centre "$(bar_key)" vgs.notifications; }

# One click opens the inbox, the next closes it, and a click that follows
# a closing click with no read between them opens it again: the third
# click follows the second as fast as the click tool runs, while the old
# panel's teardown can still be pending.
rest_pointer || fail "resting the pointer before the bell clicks failed"
expect "the inbox is closed before the bell clicks" closed bell_inbox
bell_toggles="$(log_lines 'summon host: toggle vgs\.notifications ')" || fail "the instance log is unreadable before the bell clicks"
bell_click_seen "the first bell click"
bell_click || fail "the first bell click failed"
expect_poll "the first bell click opens the inbox" open bell_inbox
expect_poll "the service knows the inbox the first click opened" '"inbox"' note_status panel
bell_click_seen "the second bell click"
bell_click || fail "the second bell click failed"
expect_poll "the second bell click closes the inbox" closed bell_inbox
bell_click || fail "the bell click that opens the inbox before the click pair failed"
expect_poll "a bell click opens the inbox again" open bell_inbox
bell_click_seen "the closing click of the pair"
{ bell_click && bell_click; } || fail "the bell click pair failed"
bell_click_seen "after the bell click pair"
expect_poll "a bell click right after a closing click opens the inbox again" open bell_inbox
expect_poll "the service knows the inbox the click pair opened" '"inbox"' note_status panel
# Each bell click is decided by the summon host's own toggle, which logs
# the branch it takes (SummonHost.toggle).
expect_poll "each of the five bell clicks is a toggle the summon host decides" "$((bell_toggles + 5))" log_lines 'summon host: toggle vgs\.notifications '
bell_click || fail "the bell click that closes the inbox after the click pair failed"
expect_poll "the bell click after the click pair closes the inbox" closed bell_inbox

# The shimmer: an inbox just opened, by the bell or by the `inbox` handler
# SUPER+N runs, shows no edge light on its header or any row; one row the
# pointer rests on shows it alone. The reading lists every glass in the
# open inbox whose edge light shows (GlassSurface.lightsShown), as the
# header or the row's summary, and fails as unlit while no glass draws, so
# glass that is off cannot pass it.
bell_lit_verdict() { # ITEMS_FILE
  python3 - "$1" <<'PY'
import json, sys

raw = open(sys.argv[1]).read().strip()
if raw == "absent":
    print("absent")
    sys.exit()
glasses = json.loads(raw)
if not any(g.get("drawn") is True for g in glasses):
    print("glass-not-drawn")
    sys.exit()
lit = []
for g in glasses:
    if g.get("lightsShown") is not True:
        continue
    if isinstance(g.get("parent.history"), bool):
        lit.append("header")
    elif isinstance(g.get("parent.summary"), str):
        lit.append(g["parent.summary"])
    else:
        lit.append("other")
print(json.dumps(sorted(lit)))
PY
}
bell_lit() {
  ipc smoke itemValues panel vgs.notifications GlassSurface 'drawn,lightsShown,parent.summary,parent.history' >"$sandbox/bell-glass.json" || return
  bell_lit_verdict "$sandbox/bell-glass.json"
}
# The inbox's rows; the list builds cards only near its view.
bell_rows_listed() { ipc smoke readInstance panel vgs.notifications rowCount; }
# The centre of the inbox's row at INDEX, in the list's order, on the
# output, and its summary, as `X Y SUMMARY`.
bell_row_point() { # INDEX
  local layer items values
  layer="$(surface_box vgs:panel)" || return
  items="$(ipc smoke descendantGeometry panel vgs.notifications)" || return
  values="$(ipc smoke itemValues panel vgs.notifications CardFace summary)" || return
  py_dumps "$layer" "$items" "$values" "$1" <<'PY'
import json, sys
layer, items, values = (json.loads(a) for a in sys.argv[1:4])
faces = [i for i in items if i["type"] == "CardFace"]
at = int(sys.argv[4])
if len(faces) != len(values) or at >= len(faces):
    print("faces=%d summaries=%d" % (len(faces), len(values)))
    sys.exit()
x, y, w, h = faces[at]["box"]
print(int(layer[0] + x + w / 2), int(layer[1] + y + h / 2), values[at]["summary"])
PY
}
# Each way in starts from the pointer resting off the inbox.
rest_pointer || fail "resting the pointer before the bell's shimmer check failed"
bell_click || fail "the bell click that opens the inbox for the shimmer check failed"
expect_poll "the bell opens the inbox for the shimmer check" open bell_inbox
expect_poll "the inbox the bell opened lists the eleven unread" 11 bell_rows_listed
expect "the inbox the bell opened shows no edge light" '[]' bell_lit
bell_click || fail "the bell click that closes the inbox after the shimmer check failed"
expect_poll "the bell closes the inbox after the shimmer check" closed bell_inbox
rest_pointer || fail "resting the pointer before the shortcut's shimmer check failed"
expect "the inbox handler SUPER+N runs opens the inbox" ok notes inbox
expect_poll "the inbox handler opens the inbox for the shimmer check" open bell_inbox
expect_poll "the inbox the handler opened lists the eleven unread" 11 bell_rows_listed
expect "the inbox the handler opened shows no edge light" '[]' bell_lit
bell_hover="$(bell_row_point 1)" || bell_hover=unreadable
if [[ $bell_hover =~ ^([0-9]+)\ ([0-9]+)\ (.+)$ ]]; then
  bell_hover_summary="${BASH_REMATCH[3]}"
  hover "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" || fail "hovering the inbox's second row failed"
  expect_poll "only the row under the pointer shows the edge light" "[\"$bell_hover_summary\"]" bell_lit
else
  fail "the inbox's second row has no point to hover: $bell_hover"
fi
rest_pointer || fail "resting the pointer after the shimmer check failed"
# The keyboard's way back: Tab leaves the list for the header, which lights
# no card, and Shift+Tab returns to the list, whose selected card, the
# first, lights as its focus indicator.
bell_first="$(bell_row_point 0)" || bell_first=unreadable
if [[ $bell_first =~ ^[0-9]+\ [0-9]+\ (.+)$ ]]; then
  bell_first_summary="${BASH_REMATCH[1]}"
  type_keys -k Tab || fail "typing Tab in the inbox failed"
  expect_poll "Tab out of the inbox's list lights no card" '[]' bell_lit
  type_keys -M shift -k Tab -m shift || fail "typing Shift+Tab in the inbox failed"
  expect_poll "Shift+Tab back to the inbox's list lights its selected card" "[\"$bell_first_summary\"]" bell_lit
else
  fail "the inbox's first row is unreadable: $bell_first"
fi
expect "the inbox handler closes the inbox after the shimmer check" ok notes inbox
expect_poll "the inbox closes after the shimmer check" closed bell_inbox
# The controls: a header lit beside a lit row reads both, and a reading
# whose glass does not draw reads as such, not as unlit.
python3 -c 'import json,sys
print(json.dumps([{"drawn": True, "lightsShown": True, "parent.history": False},
                  {"drawn": True, "lightsShown": True, "parent.summary": "Bell 11"},
                  {"drawn": True, "lightsShown": False, "parent.summary": "Bell 10"}]))' >"$sandbox/bell-glass-lit.json"
expect "control: a lit header and a lit row both read" '["Bell 11", "header"]' bell_lit_verdict "$sandbox/bell-glass-lit.json"
python3 -c 'import json,sys
print(json.dumps([{"drawn": False, "lightsShown": False, "parent.history": False}]))' >"$sandbox/bell-glass-off.json"
expect "control: glass that does not draw reads as not drawn" glass-not-drawn bell_lit_verdict "$sandbox/bell-glass-off.json"

# Placement: a bell click opens the inbox at the top of the screen on the
# side of the bar the bell sits in, left, centre or right, while the
# `inbox` handler SUPER+N runs keeps the Position setting. The reading is
# where the inbox's box lies in the panel layer, which covers the screen's
# free room: its vertical edge, then its side, as Position names them.
bell_corner_verdict() { # LAYER_BOX INSTANCE_BOX
  python3 - "$1" "$2" <<'PY'
import json, sys
try:
    layer, box = json.loads(sys.argv[1]), json.loads(sys.argv[2])
    lw, lh = layer[2], layer[3]
    x, y, w, h = box
except (ValueError, TypeError, IndexError):
    print("unreadable layer=%s box=%s" % (sys.argv[1], sys.argv[2]))
    sys.exit()
left, right, top, bottom = x, lw - x - w, y, lh - y - h
vertical = "top" if top < bottom else "bottom"
side = "" if abs(left - right) <= 2 else "-left" if left < right else "-right"
print(vertical + side)
PY
}
bell_corner() {
  local layer box
  layer="$(surface_box vgs:panel)" || return
  box="$(ipc smoke instanceGeometry panel vgs.notifications)" || return
  bell_corner_verdict "$layer" "$box"
}
# The inbox's edge gap at PLACEMENT, against the banners': its header's
# top and its cards' side edge stand the banners' gap (stack.edge plus
# card.gap, which notifications.sh reads the banners at) from the panel
# layer's top and from the side PLACEMENT names; `placed`, or the edges
# that miss by more than 1 px with their gaps.
bell_inbox_gap() { # PLACEMENT
  local layer edge gap
  layer="$(surface_box vgs:panel)" || return
  edge="$(look_at stack.edge)" && gap="$(look_at card.gap)" || return
  ipc smoke descendantGeometry panel vgs.notifications >"$sandbox/bell-inbox-items.json" || return
  python3 - "$1" "$layer" "$edge" "$gap" "$sandbox/bell-inbox-items.json" <<'PY'
import json, sys
want, layer = sys.argv[1], json.loads(sys.argv[2])
gap = float(sys.argv[3]) + float(sys.argv[4])
items = json.load(open(sys.argv[5]))
width = layer[2]
headers = [i["box"] for i in items if i["type"] == "InboxHeader" and i["visible"]]
cards = [i["box"] for i in items if i["type"] == "NotificationCard" and i["visible"]]
if len(headers) != 1 or not cards:
    print("unread headers=%d cards=%d" % (len(headers), len(cards)))
    sys.exit()
bad = []
top = headers[0][1]
if abs(top - gap) > 1:
    bad.append("top=%g" % top)
side = want.partition("-")[2]
x, _, w, _ = cards[0]
if side == "left" and abs(x - gap) > 1:
    bad.append("left=%g" % x)
if side == "right" and abs(width - x - w - gap) > 1:
    bad.append("right=%g" % (width - x - w))
print(" ".join(bad) or "placed")
PY
}
bell_section() {
  ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
found=[s["section"] for s in json.load(sys.stdin)["sections"] for e in s["entries"] if e["id"]=="vgs.notifications" and e["present"] and e["visible"]]
print(found[0] if len(found)==1 else "found=%d" % len(found))'
}
bell_position() { # PLACEMENT
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY' || return
import json, sys
doc = json.load(open(sys.argv[1]))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if isinstance(r, dict) and r.get("id") == "vgs.notifications"), None)
if row is None:
    row = {"id": "vgs.notifications"}
    rows.append(row)
row["placement"] = sys.argv[2]
print(json.dumps(doc))
PY
  echo ok
}
for bell_zone in left center right; do
  case "$bell_zone" in
    left) bell_want=top-left ;;
    center) bell_want=top ;;
    right) bell_want=top-right ;;
  esac
  expect "the bell moves to the bar's $bell_zone section" ok ipc shell movePluginWidget vgs.notifications "$bell_zone" 0
  expect_poll "the bell draws in the bar's $bell_zone section" "$bell_zone" bell_section
  rest_pointer || fail "resting the pointer before the $bell_zone bell click failed"
  bell_click || fail "the $bell_zone bell click failed"
  expect_poll "the $bell_zone bell click opens the inbox" open bell_inbox
  geometry expect_poll "the $bell_zone bell opens the inbox at the $bell_want of the screen" "$bell_want" bell_corner
  geometry expect_poll "the $bell_zone bell's inbox stands the banners' gap from the screen edges" placed bell_inbox_gap "$bell_want"
  bell_click || fail "the $bell_zone bell's closing click failed"
  expect_poll "the $bell_zone bell's second click closes the inbox" closed bell_inbox
done
expect "Position moves to the bottom left" ok bell_position bottom-left
expect "the shell reads the bottom-left Position" ok ipc shell reloadConfig
expect_poll "the service reads the bottom-left Position" '"bottom-left"' read_notes placement
expect "the inbox handler opens the inbox at Position" ok notes inbox
expect_poll "the inbox handler opens the inbox" open bell_inbox
geometry expect_poll "the inbox handler's inbox follows Position to the bottom left" bottom-left bell_corner
expect "the inbox handler closes the inbox at Position" ok notes inbox
expect_poll "the inbox handler closes the inbox" closed bell_inbox
expect "Position returns to the top centre" ok bell_position top
expect "the shell reads the top-centre Position" ok ipc shell reloadConfig
expect_poll "the service reads the top-centre Position" '"top"' read_notes placement
# The controls: a box on the left of the room reads top-left, one centred
# within 2 px reads top, and one at the room's foot on the right reads
# bottom-right.
expect "control: a box at the left reads top-left" top-left bell_corner_verdict '[0, 0, 1920, 1040]' '[12, 8, 500, 400]'
expect "control: a box centred within 2 px reads top" top bell_corner_verdict '[0, 0, 1920, 1040]' '[711, 8, 500, 400]'
expect "control: a box at the foot on the right reads bottom-right" bottom-right bell_corner_verdict '[0, 0, 1920, 1040]' '[1408, 632, 500, 400]'

expect "the bell's click opens the inbox" ok bell_toggle
expect_poll "the inbox is open" '"inbox"' note_status panel
expect "the bell's second click closes the inbox" ok bell_toggle
expect_poll "the inbox is closed" '""' note_status panel
expect "marking everything read from the bell's count is allowed" ok notes mark-read
expect_poll "the bell counts none after Mark read" 0 bell_read unread
expect_poll "the bell draws no badge after Mark read" none bell_badge

# The control: the 9+ reading with its badge hidden.
expect "the kept 9+ reading reads 9+" '["9+"]' bell_badge_verdict "$sandbox/bell-items-shown.json"
python3 -c 'import json,sys
items=json.load(open(sys.argv[1]))
for item in items:
    if item["type"] == "Badge": item["visible"] = False
print(json.dumps(items))' "$sandbox/bell-items-shown.json" >"$sandbox/bell-items-hidden.json" || fail "planting a hidden badge failed"
expect "control: a hidden badge reads as no badge" none bell_badge_verdict "$sandbox/bell-items-hidden.json"

expect "Do Not Disturb turns off after the bell" off notes silence off
# A notification that arrives on screen shows its edge light as it comes.
bell_toast_lit() {
  ipc smoke layerItems vgs.notifications GlassSurface drawn,lightsShown,parent.summary | py_reply 'import json,sys
rows=[v for _, _, v in json.load(sys.stdin) if v.get("parent.summary") == sys.argv[1]]
print("absent" if not rows else "glass-not-drawn" if not any(v.get("drawn") is True for v in rows) else str(any(v.get("lightsShown") is True for v in rows)).lower())' "$1"
}
rest_pointer || fail "resting the pointer before the arriving toast failed"
notify smoke-app 0 "Bell arrival" "A notification arriving on screen" '[]' '{}' 0 >/dev/null
expect_poll "an arriving toast shows its edge light" true bell_toast_lit "Bell arrival"
notes dismiss-all >/dev/null
expect "clearing the bell's history is allowed" ok notes clear-history
expect "disabling the notifications after the bell is allowed" ok ipc shell setPluginEnabled vgs.notifications false
smoke_row_abandon=()
bell_restore || fail "the bell row put its configuration back"
