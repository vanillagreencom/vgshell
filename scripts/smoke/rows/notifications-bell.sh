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
# 9+ above it, and none again after Mark read. The widget's own toggle,
# the bar item's click handler, opens and closes the inbox through the
# service's `inbox` handler, which SUPER+N runs too. The row ends with the
# plugin disabled and the user file it found.
# The control: the badge reader reads the 9+ reading with its badge
# planted hidden as no badge.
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
expect "clearing the bell's history is allowed" ok notes clear-history
expect "disabling the notifications after the bell is allowed" ok ipc shell setPluginEnabled vgs.notifications false
smoke_row_abandon=()
bell_restore || fail "the bell row put its configuration back"
