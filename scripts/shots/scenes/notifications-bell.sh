# Sourced by scripts/sandbox-shots.sh.

# The notifications' bell on the bar, and where the placement setting puts
# the banners and the inbox. Enabling vgs.notifications places the bell in
# its default section, the right. The bar shots, each with the bell's box
# recorded for an item crop: normal, sound off, Do Not Disturb, 3 unread
# and 11 unread, which the badge draws as 9+. The unread notifications
# arrive under Do Not Disturb, which keeps them off the screen, and Do Not
# Disturb then turns off, so the badge shots draw the plain bell with no
# banner. Then, over three unread rows, the bell moves to the bar's left,
# centre and right sections (`movePluginWidget`, as the bell row moves it)
# and its click opens the inbox there, one shot each with the inbox's box
# recorded: under the bell's section on code that places by it, at the
# Position corner on code before it. The right one is also the inbox just
# opened, before any pointer move or key, which shows no edge light. Then
# at placement top-right and bottom-left, one banner with the cards' box
# recorded, and the inbox the `inbox` handler SUPER+N runs opens at that
# Position, with its box and its cards' box recorded, so each card's gap to
# the screen edge reads from items.tsv: the stack hides under the open
# inbox (Stack.qml), so the banner and the inbox each take their own shot.
# A box that hangs past the screen edge, as the inbox's shadow room may,
# is recorded cut to the screen. Each mode ends with
# the user file it found, so the plugin's enablement and placement are as
# found, and Do Not Disturb and Sound as found, after a failed step too.
# The history the scene clears is not put back.

scene_notifications-bell_ships() { ships_plugin vgs.notifications && [[ -f $tree/shell/plugins/vgs.notifications/Widget.qml ]]; }

# The inbox's box is read by notification-limits' nl_panel_box: the summon
# layer covers the whole output (SummonLayer.qml), so only the plugin's
# own item shows where the placement put it.
scene_notifications-bell_plan() { scene_use notification-limits; }

# The bell as the first bar's widget draws it: its icon, whether it holds
# the bar's active colour, and its unread count, as `ICON HELD UNREAD`, or
# the probe's answers while there is no widget.
bell_shot_drawn() {
  local key view unread
  key="$(bar_key)" || return
  view="$(ipc smoke readInstance "$key" vgs.notifications view)" || return
  unread="$(ipc smoke readInstance "$key" vgs.notifications unread)" || return
  python3 -c 'import json,sys
try:
    v = json.loads(sys.argv[1])
    print(v["icon"], str(v["held"]).lower(), int(sys.argv[2]))
except (ValueError, TypeError, KeyError):
    print(sys.argv[1], sys.argv[2])' "$view" "$unread"
}

# Whether the notification store has read its file, so Do Not Disturb and
# Sound read as stored.
bell_shot_store_read() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["store"]["state"] != "pending").lower())'; }

# Do Not Disturb and Sound as `DND SOUND`, each `on` or `off`, the words
# the service's `silence` and `sound` handlers take.
bell_shot_switches() { notes status | py_reply 'import json,sys
s = json.load(sys.stdin)
print("on" if s["silence"] else "off", "on" if s["sound"] else "off")'; }

# bell_shot_corner BOX: the placement BOX, [x, y, w, h] on the output,
# sits at, judged by which edges it lies nearer, or BOX as read when it is
# not a box.
bell_shot_corner() {
  python3 -c 'import json,sys
t, w, h = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
try:
    x, y, bw, bh = json.loads(t)
except (ValueError, TypeError):
    print(t); sys.exit()
left, right = x, w - x - bw
side = "" if abs(left - right) <= 1 else "-left" if left < right else "-right"
print(("top" if y < h - y - bh else "bottom") + side)' "$1" "$mon_w" "$mon_h"
}

# bell_shot_bar NAME: one shot of the bar with the bell's box recorded.
bell_shot_bar() {
  local box
  take "$1"
  box="$(widget_box vgs.notifications)" || box=unreadable
  record_item "$1" "$box"
}

# bell_shot_unread COUNT FIRST LAST: notifications FIRST to LAST sent under
# Do Not Disturb, then Do Not Disturb off, with COUNT unread and no banner.
bell_shot_unread() {
  local n
  expect "Do Not Disturb turns on for the unread notifications" on notes silence on
  for n in $(seq "$2" "$3"); do
    notify smoke-app "Bell $n" "An unread notification" '[]' '{}' >/dev/null || { fail "unread notification $n could not be sent"; return 1; }
  done
  expect_poll "the bell counts $1 unread under Do Not Disturb" "bell-off true $1" bell_shot_drawn
  expect "Do Not Disturb turns off over $1 unread" off notes silence off
  expect_poll "the bell draws $1 unread without Do Not Disturb" "bell false $1" bell_shot_drawn
  expect_poll "no banner shows over $1 unread" 0 on_screen
}

# bell_shot_place PLACEMENT: the notifications' placement setting in the
# user file, delivered by a reload. A first-party plugin is enabled with no
# plugins[] row (PluginLogic.enablementRule), so a missing row is added
# holding the setting alone; two rows are refused, as the merge keeps the
# last (ConfigLogic.effectiveConfig).
bell_shot_place() {
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY' || { fail "placement $1 is not written"; return 1; }
import json, sys
path, placement = sys.argv[1:]
config = json.load(open(path))
plugins = config.setdefault("plugins", [])
rows = [r for r in plugins if r.get("id") == "vgs.notifications"]
if len(rows) > 1:
    sys.exit("bell_shot_place: rows=%d want=0..1 id=vgs.notifications" % len(rows))
if rows:
    rows[0]["placement"] = placement
else:
    plugins.append({"id": "vgs.notifications", "placement": placement})
json.dump(config, sys.stdout, indent=2)
print()
PY
  expect "placement $1 reloads" ok ipc shell reloadConfig
  expect_poll "the notifications read placement $1" "\"$1\"" ipc smoke readInstance service vgs.notifications placement
}

# bell_shot_clip BOX: BOX, `[x, y, w, h]` on the first output, cut to the
# output, or BOX as read when it is not a box.
bell_shot_clip() {
  python3 -c 'import json,sys
t, W, H = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
try:
    x, y, w, h = json.loads(t)
except (ValueError, TypeError):
    print(t); sys.exit()
x0, y0, x1, y1 = max(0, x), max(0, y), min(W, x + w), min(H, y + h)
print(json.dumps([x0, y0, x1 - x0, y1 - y0]) if x1 > x0 and y1 > y0 else "outside %s" % t)' "$1" "$mon_w" "$mon_h"
}

# bell_shot_inbox_cards: the box around the open inbox's visible cards on
# the output, or why there is none.
bell_shot_inbox_cards() {
  local layer items
  layer="$(surface_box "$(material_ns vgs:panel)")" || return 1
  items="$(ipc smoke descendantGeometry panel vgs.notifications)" || return 1
  py_dumps "$layer" "$items" <<'CARDS'
import json, sys
try:
    layer, items = json.loads(sys.argv[1]), json.loads(sys.argv[2])
except (ValueError, TypeError):
    print("unread"); sys.exit()
boxes = [i["box"] for i in items if i["type"] == "NotificationCard" and i["visible"] and i["box"][2] > 0 and i["box"][3] > 0]
if not boxes: print("absent"); sys.exit()
x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
x1, y1 = max(b[0] + b[2] for b in boxes), max(b[1] + b[3] for b in boxes)
print(json.dumps([layer[0] + x0, layer[1] + y0, x1 - x0, y1 - y0]))
CARDS
}

# bell_shot_section: the bar section the bell draws in.
bell_shot_section() {
  ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
found=[s["section"] for s in json.load(sys.stdin)["sections"] for e in s["entries"] if e["id"]=="vgs.notifications" and e["present"] and e["visible"]]
print(found[0] if len(found)==1 else "found=%d" % len(found))'
}

# bell_shot_zones MODE: the bell in the bar's left, centre and right
# sections, and the inbox its click opens in each, over three unread rows.
bell_shot_zones() {
  local zone box name before="$failures"
  bell_shot_unread 3 1 3 || return 1
  for zone in left center right; do
    expect "the bell moves to the bar's $zone section" ok ipc shell movePluginWidget vgs.notifications "$zone" 0
    expect_poll "the bell draws in the bar's $zone section" "$zone" bell_shot_section
    bar_widget_reveal vgs.notifications || { fail "the bell could not be revealed in the $zone section"; return 1; }
    park_pointer
    expect "the $zone bell's click opens the inbox" ok ipc smoke invokeInstanceArgs "$(bar_key)" vgs.notifications toggle '{"args":[]}'
    expect_poll "the inbox opened from the $zone bell" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
    summon_drawn panel vgs.notifications || fail "the inbox from the $zone bell never drew"
    expect_poll "the inbox from the $zone bell holds still" same nl_settled nl_panel_box
    [[ $failures == "$before" ]] || return 1
    box="$(bell_shot_clip "$(nl_panel_box)")" || box=unreadable
    name="notifications-bell-$1-zone-$zone"
    take "$name"
    record_item "$name" "$box"
    if [[ $zone == right ]]; then
      name="notifications-bell-$1-just-opened"
      take "$name"
      record_item "$name" "$box"
    fi
    expect "the $zone bell's second click closes the inbox" ok ipc smoke invokeInstanceArgs "$(bar_key)" vgs.notifications toggle '{"args":[]}'
    expect_poll "the inbox from the $zone bell closes" '""' ipc smoke readInstance service vgs.notifications panelMode
  done
  expect "marking the zone shots' rows read is allowed" ok notes mark-read
  expect "clearing the zone shots' rows is allowed" ok notes clear-history
}

# bell_shot_placed MODE PLACEMENT: a banner, then the inbox, at PLACEMENT.
bell_shot_placed() {
  local box name before="$failures"
  bell_shot_place "$2" || return 1
  [[ $failures == "$before" ]] || return 1
  notify smoke-build "Build finished" "vgs main is green in 2 min" '[]' '{}' >/dev/null || { fail "the banner at $2 could not be sent"; return 1; }
  expect_poll "a banner shows at $2" 1 on_screen
  expect_poll "the banner holds still at $2" same nl_settled nl_stack_box
  box="$(nl_stack_box)" || box=unreadable
  expect "the banner sits at $2" "$2" bell_shot_corner "$box"
  name="notifications-bell-$1-banner-$2"
  take "$name"
  record_item "$name" "$box"
  expect "the inbox handler opens the inbox at $2" ok notes inbox
  expect_poll "the inbox is open at $2" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  summon_drawn panel vgs.notifications || fail "the inbox never drew at $2"
  expect_poll "the inbox holds still at $2" same nl_settled nl_panel_box
  box="$(nl_panel_box)" || box=unreadable
  expect "the inbox sits at $2" "$2" bell_shot_corner "$box"
  name="notifications-bell-$1-inbox-$2"
  take "$name"
  record_item "$name" "$(bell_shot_clip "$box")"
  box="$(bell_shot_inbox_cards)" || box=unreadable
  record_item "notifications-bell-$1-inbox-cards-$2" "$box"
  expect "the inbox handler closes the inbox at $2" ok notes inbox
  expect_poll "the inbox is closed at $2" '""' ipc smoke readInstance service vgs.notifications panelMode
  notes dismiss-all >/dev/null || fail "dismissing the banner at $2 failed"
  expect_poll "the banner at $2 leaves" 0 on_screen
  expect "clearing the history after $2 is allowed" ok notes clear-history
}

bell_shot_shots() { # MODE
  local place before="$failures"
  expect "enabling the notifications for the bell shots is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "the notification service for the bell shots is built" True record_exists vgs.notifications
  expect_poll "the bell is on the first bar and reads the service's status" true ipc smoke readInstance "$(bar_key)" vgs.notifications published
  expect_poll "the notification store has read its file" true bell_shot_store_read
  [[ $failures == "$before" ]] || return 1
  bell_shot_found="$(bell_shot_switches)" || { fail "Do Not Disturb and Sound are unreadable before the bell shots"; return 1; }
  bar_widget_reveal vgs.notifications || { fail "the bell could not be revealed on the bar"; return 1; }
  notes dismiss-all >/dev/null || fail "dismissing the toasts before the bell shots failed"
  expect "Do Not Disturb starts off for the bell shots" off notes silence off
  expect "Sound starts on for the bell shots" on notes sound on
  expect "clearing the history before the bell shots is allowed" ok notes clear-history
  expect "marking everything read before the bell shots is allowed" ok notes mark-read
  expect_poll "the bell draws normal with nothing unread" "bell false 0" bell_shot_drawn
  bell_shot_bar "notifications-bell-$1-normal"

  expect "Sound turns off for its bell shot" off notes sound off
  expect_poll "the bell draws sound off" "volume-off true 0" bell_shot_drawn
  bell_shot_bar "notifications-bell-$1-sound-off"
  expect "Sound turns on after its bell shot" on notes sound on

  expect "Do Not Disturb turns on for its bell shot" on notes silence on
  expect_poll "the bell draws Do Not Disturb" "bell-off true 0" bell_shot_drawn
  bell_shot_bar "notifications-bell-$1-dnd"
  expect "Do Not Disturb turns off after its bell shot" off notes silence off

  bell_shot_unread 3 1 3 || return 1
  bell_shot_bar "notifications-bell-$1-badge-3"
  bell_shot_unread 11 4 11 || return 1
  bell_shot_bar "notifications-bell-$1-badge-9plus"
  expect "marking the unread notifications read is allowed" ok notes mark-read
  expect "clearing the unread notifications is allowed" ok notes clear-history
  expect_poll "the bell draws nothing unread before the zones" "bell false 0" bell_shot_drawn

  bell_shot_zones "$1" || return 1
  expect_poll "the bell draws nothing unread before the placements" "bell false 0" bell_shot_drawn

  for place in top-right bottom-left; do
    bell_shot_placed "$1" "$place" || return 1
  done
}

# bell_shot_restore SAVED FOUND: Do Not Disturb and Sound as the shots
# found them, then the user file SAVED, which puts the plugin's enablement,
# FOUND, and its placement back.
bell_shot_restore() {
  local dnd sound
  if [[ $(record_exists vgs.notifications) == True ]]; then
    if [[ $(ipc smoke readInstance service vgs.notifications panelMode) != '""' ]]; then
      expect "the inbox closes after the bell shots" ok notes close
    fi
    notes dismiss-all >/dev/null || fail "dismissing the toasts after the bell shots failed"
    expect "clearing the history after the bell shots is allowed" ok notes clear-history
    if [[ -n $bell_shot_found ]]; then
      read -r dnd sound <<<"$bell_shot_found"
      expect "Do Not Disturb is $dnd again after the bell shots" "$dnd" notes silence "$dnd"
      expect "Sound is $sound again after the bell shots" "$sound" notes sound "$sound"
    fi
  fi
  user_config_restore "$1" || fail "the user file from before the bell shots could not be put back"
  expect "the user file from before the bell shots reloads" ok ipc shell reloadConfig
  expect_poll "the restored settings settle after the bell shots" true ipc smoke configSettled
  expect_poll "the notifications are enabled as the bell shots found them" "$2" plugin_enabled vgs.notifications
  [[ $2 == True ]] || expect_poll "the notification service is gone after the bell shots" False record_exists vgs.notifications
}

scene_notifications-bell() { # MODE
  local saved="$sandbox/notifications-bell-$1-shell.json" found bell_shot_found=""
  found="$(plugin_enabled vgs.notifications)" || { fail "the notifications' enablement is unreadable before the bell shots"; return; }
  cp -p -- "$home/.config/vgshell/shell.json" "$saved" || { fail "the user file could not be kept before the bell shots"; return; }
  # A failed step ends the shots; bell_shot_restore runs either way.
  bell_shot_shots "$1" || :
  bell_shot_restore "$saved" "$found"
}
