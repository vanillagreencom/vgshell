# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: bin/lib/anchored.js bin/lib/codex-account.js bin/lib/account-folders.js bin/lib/qml-library.js -- a load past a process the row runs, or a copy
# loads: shell/Hosts/BarHost.qml shell/Hosts/SummonPopup.qml shell/Hosts/NoticeHost.qml shell/Core/HyprlandLayer.qml -- a startup file the row observes
# loads: shell/plugins/*/manifest.json -- a catalog read of every plugin's manifest
# loads: scripts/smoke/fixtures/devices/hid-world.json scripts/smoke/fixtures/devices/hid-fake.py -- a fixture a harness function the row calls starts or reads
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan bin/lib/dbus_wire.py shell/plugins/vgs.bar/Service.qml shell/plugins/vgs.bar/Bar.qml shell/plugins/vgs.bar/Builtin.qml shell/plugins/vgs.clock/Calendar.qml shell/plugins/vgs.clock/Widget.qml -- loads past the mutation process the row runs
# loads: shell/Core/Plugins.qml shell/Core/PluginLogic.js -- loads past the mutation process the row runs
# The service starts the AI Usage backend; its Node imports need explicit inputs.
# The first-start welcome must remain unanswered for hyprland-consent.
set -euo pipefail

bar_font_family() { ipc smoke readInstance "$(bar_key)" vgs.bar fontFamily; }
# Compare every left press with the result on its own plugin. A held
# button's recovery may finish after another press has reached the bar.
bc_accounting() { # LOG
  python3 - "$1" <<'PY'
from collections import Counter
import re,sys
presses, results = Counter(), Counter()
with open(sys.argv[1]) as log:
    for line in log:
        match = re.search(r"bar: (press|clicked|missed|drag|empty|unowned) plugin=(\S+)", line)
        if not match: continue
        kind, plugin = match.groups()
        (presses if kind == "press" else results)[plugin] += 1
print("balanced" if presses and presses == results else "unbalanced")
PY
}
bc_accounting_controls() { # RESULT_PATTERNS...
  local pattern log="$sandbox/bar-accounting-control.log"
  expect "each bar press has one result" balanced bc_accounting "$instance_log"
  for pattern in "$@"; do
    # Lose one real result, leaving the corresponding press in the log.
    awk -v pattern="$pattern" '!removed && $0 ~ pattern { removed=1; next } { print } END { if (!removed) exit 1 }' "$instance_log" >"$log" || return 1
    expect "control: a missing $pattern result leaves a press unanswered" unbalanced bc_accounting "$log"
  done
}
bc_motion='downMs=[0-9]+ dx=[0-9]+ dy=[0-9]+'
bc_measures="$bc_motion bx=[0-9]+ by=[0-9]+ dw=-?[0-9]+$"
expect "the bar API names the family of the bar role" '"JetBrains Mono"' bar_font_family
# A click on Clock opens the calendar panel on
# this month, Left and Right and its month buttons switch the month, a
# click on a day opens it at the saved calendar address and closes it,
# and Escape or a second click on the clock closes it. The reading is the
# drawn title, the count of day buttons and the days whose button takes
# the primary fill: Qt's month grid holds 42 days for every month, so the
# calendar keeps one height, and today is marked in its own month alone.
# calendar_off counts the day buttons off the bar's screen. calendar_want
# names the reading for the month OFFSET from this one, with today's day
# unless a second argument replaces it. The sandbox runs in the C locale,
# whose month names are English.
calendar_off() {
  local rows bar_box
  rows="$(ipc smoke descendantGeometry panel vgs.clock)" || return
  bar_box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar)" || return
  py_dumps "$rows" "$bar_box" <<'PY'
import json, sys
if sys.argv[1] == "absent":
    print("closed")
    sys.exit()
rows, bar = (json.loads(a) for a in sys.argv[1:])
print(len([1 for r in rows if r["type"] == "Button" and (r["box"][0] < bar[0] or r["box"][0] + r["box"][2] > bar[0] + bar[2] or r["box"][1] < bar[1])]))
PY
}
calendar_keys() { type_keys "$@" && echo ok; }
# Each day's number sits at its square's centre both ways, one digit or
# two: the ink box of the number inside each day button against the
# button's box, within 1 px. The reading lists the off-centre numbers as
# [text, dx, dy], so [] is the pass; a button with no number in it reads
# as missing.
calendar_off_centre() {
  local rows inks
  rows="$(ipc smoke descendantGeometry panel vgs.clock)" || return
  inks="$(ipc smoke textInk panel vgs.clock Label)" || return
  py_dumps "$rows" "$inks" <<'PY'
import json, sys
if "absent" in sys.argv[1:]:
    print("closed")
    sys.exit()
rows, inks = (json.loads(a) for a in sys.argv[1:])
out = []
for button in (r for r in rows if r["type"] == "Button"):
    x, y, w, h = button["box"]
    inside = [i for i in inks if i["text"] == button["text"] and x <= i["ink"][0] + i["ink"][2] / 2 <= x + w and y <= i["ink"][1] + i["ink"][3] / 2 <= y + h]
    if len(inside) != 1:
        out.append([button["text"], "missing"])
        continue
    ix, iy, iw, ih = inside[0]["ink"]
    dx, dy = round(ix + iw / 2 - (x + w / 2), 2), round(iy + ih / 2 - (y + h / 2), 2)
    if abs(dx) > 1 or abs(dy) > 1:
        out.append([button["text"], dx, dy])
print(json.dumps(out))
PY
}
# The off-centre numbers a control planted: True once a one-digit and a
# two-digit number both read off centre on AXIS (0 across, 1 down).
calendar_off_axis() { # AXIS
  calendar_off_centre | py_reply 'import json,sys
t=sys.stdin.read().strip(); rows=[] if t=="closed" else json.loads(t); axis=int(sys.argv[1])
off={r[0] for r in rows if r[1]!="missing" and abs(r[1+axis])>1}
print(any(len(n)==1 for n in off) and any(len(n)==2 for n in off))' "$1"
}
# The controls run on a shell just started, whose bar can take a click
# before the compositor maps it, so they build the same Calendar.qml through
# the core's summon, unanchored in the layer host, not under the clock.
# A key press can be lost before the new layer has the keyboard, so the
# control presses Left again, each press given 3 s, only while the title
# still names this month: a second press never runs after the first moved
# the month.
calendar_back() {
  local this _ i
  this="$(calendar_want 0 | cut -d' ' -f1,2)"
  for _ in 1 2 3 4 5; do
    calendar_keys -k Left >/dev/null || return
    for i in $(seq 1 15); do
      [[ $(calendar_read | cut -d' ' -f1,2) == "$this" ]] || { echo ok; return; }
      sleep 0.2
    done
  done
  echo unmoved
}
# The calendar's month row draws no gear because Clock has a settings
# entry in its widget menu. Previous and Next month sit
# on the pane's edges at its padding token, within 1 px of each other, the
# month's ink centred across the pane and the middle of its ink top and
# its baseline, its capitals' centre within the height a lowercase
# ascender adds, level with both buttons' centres within 1 px. calendar_header prints the measures, calendar_header_off the ones
# that miss, so [] is the pass.
calendar_header() {
  local rows prev next gear labels inks padding
  rows="$(ipc smoke descendantGeometry panel vgs.clock)" || return
  prev="$(ipc smoke labelledGeometry panel vgs.clock IconButton "Previous month")" || return
  next="$(ipc smoke labelledGeometry panel vgs.clock IconButton "Next month")" || return
  gear="$(ipc smoke labelledGeometry panel vgs.clock IconButton Settings)" || return
  labels="$(ipc smoke itemValues panel vgs.clock Label objectName,text,baselineOffset)" || return
  inks="$(ipc smoke textInk panel vgs.clock Label)" || return
  padding="$(ipc smoke themeValue surface.padding)" || return
  py_dumps "$rows" "$prev" "$next" "$gear" "$labels" "$inks" "$padding" <<'PY2'
import json, sys
rows, prev, next_, gear, labels, inks, padding = sys.argv[1:]
if "absent" in (rows, prev, next_, labels, inks):
    print("closed")
    sys.exit()
rows, prev, next_, labels, inks = (json.loads(a) for a in (rows, prev, next_, labels, inks))
pane = next(r["box"] for r in rows if r["type"] == "Pane")
title = next(r for r in rows if r["name"] == "calendarTitle")
text = next(l["text"] for l in labels if l["objectName"] == "calendarTitle")
baseline = title["box"][1] + next(l["baselineOffset"] for l in labels if l["objectName"] == "calendarTitle")
ink = next(i["ink"] for i in inks if i["text"] == text)
title_mid = (ink[1] + baseline) / 2
print(json.dumps({
    "gear": gear != "absent",
    "padding": float(padding),
    "left": round(prev[0] - pane[0], 2),
    "right": round(pane[0] + pane[2] - next_[0] - next_[2], 2),
    "titleDx": round(ink[0] + ink[2] / 2 - (pane[0] + pane[2] / 2), 2),
    "previousDy": round(prev[1] + prev[3] / 2 - title_mid, 2),
    "nextDy": round(next_[1] + next_[3] / 2 - title_mid, 2),
}))
PY2
}
calendar_header_off() {
  calendar_header | py_reply 'import json,sys
t=sys.stdin.read().strip()
if t=="closed": print("closed"); sys.exit()
m=json.loads(t); out=[]
if m["gear"]: out.append("gear")
if abs(m["left"]-m["right"])>1: out.append(["left-right", m["left"], m["right"]])
for side in ("left","right"):
    if abs(m[side]-m["padding"])>1: out.append([side, m[side], m["padding"]])
for key in ("titleDx","previousDy","nextDy"):
    if abs(m[key])>1: out.append([key, m[key]])
print(json.dumps(out))'
}
calendar_button() { calendar_click_box "$(ipc smoke labelledGeometry panel vgs.clock IconButton "$1")"; }
expect "a click on the clock reaches it" ok bar_clock_click
expect_poll "the calendar opens on this month with today marked" "$(calendar_want 0)" calendar_read
geometry expect_poll "every day's number sits at its square's centre both ways" '[]' calendar_off_centre
geometry expect_poll "the month row holds no gear, its buttons on the pane's padding and the month centred between them" '[]' calendar_header_off
expect "Right reaches the calendar" ok calendar_keys -k Right
expect_poll "Right shows the next month with no day marked" "$(calendar_want 1)" calendar_read
expect "Left twice reaches the calendar" ok calendar_keys -k Left -k Left
expect_poll "Left twice shows the previous month with no day marked" "$(calendar_want -1)" calendar_read
expect "Next month is pressed" ok calendar_button "Next month"
expect_poll "Next month returns to this month with today marked" "$(calendar_want 0)" calendar_read
expect "Previous month is pressed" ok calendar_button "Previous month"
expect_poll "Previous month shows the previous month" "$(calendar_want -1)" calendar_read
expect "a second click on the clock reaches it" ok bar_clock_click
expect_poll "a second click on the clock closes the calendar" closed calendar_read
expect "a third click on the clock reaches it" ok bar_clock_click
expect_poll "the calendar opens on this month again" "$(calendar_want 0)" calendar_read
expect "Escape reaches the calendar" ok calendar_keys -k Escape
expect_poll "Escape closes the calendar" closed calendar_read
# The migrated address and browser profile reach the browser stand-in
# (scripts/smoke/devices.sh). Require both possible commands to resolve to
# the fakes so a broken migration also starts no browser.
# The day is in the next month and its number is not today's, so neither
# today's month nor today's day stands in for the one clicked.
expect "the shell resolves gio to the device stand-in" "$shim/gio" shell_resolves gio
expect "the shell resolves chromium to the device stand-in" "$shim/chromium" shell_resolves chromium
if calendar_gio="$(shell_resolves gio)" && calendar_browser="$(shell_resolves chromium)" \
  && [[ $calendar_gio == "$shim/gio" && $calendar_browser == "$shim/chromium" ]]; then
  calendar_browser_before="$(device_calls chromium | py_reply 'import json,sys; print(len(json.load(sys.stdin)))')"
  read -r calendar_pick calendar_day_want < <(python3 -c 'import datetime,json
t=datetime.date.today(); n=t.year*12+t.month; d=14 if t.day==15 else 15
print(d, json.dumps([["--profile-directory=Default", "https://example.invalid/calendar/%d/%d/%d" % (n//12, n%12+1, d)]]))')
  calendar_browser_since() { device_calls chromium | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[int(sys.argv[1]):]))' "$calendar_browser_before"; }
  device_reply chromium 0 "" "--profile-directory=Default" "$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[0][1])' "$calendar_day_want")"
  expect "a click on the clock opens the calendar for a day" ok bar_clock_click
  expect_poll "the calendar is open on this month for a day" "$(calendar_want 0)" calendar_read
  expect "Right reaches the calendar for a day" ok calendar_keys -k Right
  expect_poll "the calendar shows the next month for a day" "$(calendar_want 1)" calendar_read
  expect "day $calendar_pick of the next month is pressed" ok calendar_day "$calendar_pick"
  expect_poll "the next month's day uses the migrated address and Chromium profile" "$calendar_day_want" calendar_browser_since
  expect_poll "a day that opened closes the calendar" closed calendar_read
  device_reply_clear chromium
fi
# The clock at the left and at the right end of the bar, written into the
# user file as the Settings layout editor writes a move; the file is put
# back after. The calendar centres under the clock and slides to stay on
# the screen.
calendar_saved="$sandbox/calendar-shell.json"
cp -- "$home/.config/vgshell/shell.json" "$calendar_saved"
calendar_place() { # left|right
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json, os, sys
path, section = sys.argv[1:]
config = json.load(open(path))
layout = config["bar"]["layout"]
for name in layout:
    layout[name] = [e for e in layout[name] if e["id"] != "vgs.clock"]
if section == "left": layout["left"].insert(0, {"id": "vgs.clock"})
else: layout["right"].append({"id": "vgs.clock"})
with open(path + ".tmp", "w") as out: json.dump(config, out)
os.replace(path + ".tmp", path)
PY
}
# Where the clock's middle stands on the bar: left, center or right third.
clock_third() {
  local key bar_box clock
  key="$(bar_key)" || return
  bar_box="$(ipc smoke instanceGeometry "$key" vgs.bar)" || return
  clock="$(ipc smoke descendantGeometry "$key" vgs.clock)" || return
  py_dumps "$bar_box" "$clock" <<'PY'
import json, sys
bar, rows = (json.loads(a) for a in sys.argv[1:])
box = next(r["box"] for r in rows if r["type"] == "BarItem")
share = (box[0] + box[2] / 2 - bar[0]) / bar[2]
print("left" if share < 1 / 3 else "right" if share > 2 / 3 else "center")
PY
}
for calendar_section in left right; do
  calendar_place "$calendar_section"
  geometry expect_poll "the clock moves to the $calendar_section end" "$calendar_section" clock_third
  expect "a click on the clock at the $calendar_section end reaches it" ok bar_clock_click
  expect_poll "at the $calendar_section end the calendar opens on this month" "$(calendar_want 0)" calendar_read
  geometry expect_poll "at the $calendar_section end every day stays on the bar's screen" 0 calendar_off
  expect "Escape reaches the calendar at the $calendar_section end" ok calendar_keys -k Escape
  expect_poll "Escape closes the calendar at the $calendar_section end" closed calendar_read
done
cp -- "$calendar_saved" "$home/.config/vgshell/shell.json.tmp"
mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
geometry expect_poll "the clock returns to the centre" center clock_third

expect "disabling the bar names the widgets it hides" "ok hidden=acme.tick,vgs.clock,vgs.workspaces" ipc shell setPluginEnabled vgs.bar false
expect_widgets "the bar host unloaded the disabled bar" '[]'
expect_builtins "the disabled bar's built-ins left the build records" '[]'
bars_now=-1
for _ in $(seq 1 50); do
  if bars_now="$(bar_count)" && [[ $bars_now == 0 ]]; then break; fi
  sleep 0.2
done
if [[ $bars_now == 0 ]]; then ok "the bar host destroyed its surface with no bar"; else fail "bar surfaces with the bar disabled: $bars_now"; fi
expect "no bar reserves no screen space" 0 reserved_total
expect "re-enabling the bar is allowed" ok ipc shell setPluginEnabled vgs.bar true
expect_widgets "the bar host rebuilt the re-enabled bar" '["acme.tick","vgs.clock","vgs.workspaces"]'
for _ in $(seq 1 50); do
  if bars_now="$(bar_count)" && [[ $bars_now == "$monitors" ]]; then break; fi
  sleep 0.2
done
if [[ $bars_now == "$monitors" ]]; then ok "the bar host mapped its surface again"; else fail "bar surfaces after re-enable: $bars_now"; fi
reserved=0
for _ in $(seq 1 50); do
  if reserved="$(reserved_total)" && [[ $reserved -gt 0 ]]; then break; fi
  sleep 0.2
done
if [[ $reserved -gt 0 ]]; then ok "the re-enabled bar reserves screen space again"; else geometry fail "reserved space after re-enable: $reserved"; fi
if [[ -f "$home/.config/vgshell/shell.json" ]]; then ok "manager wrote the user file"; else fail "user file missing"; fi

# An unrelated key in the user file builds nothing: the shell is seen to
# have read the write (the key is in the effective configuration) before
# the build count is compared. Every write the smoke makes to the user file
# is a rename, so the watching shell never reads half a file.
unrelated_key() { ipc shell listShellConfig | py_reply 'import json,sys; print(json.load(sys.stdin).get("unrelated"))'; }
if before="$(builds)"; then
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
p = sys.argv[1]
d = json.load(open(p))
d["unrelated"] = 1
json.dump(d, open(p + ".tmp", "w"), indent=2)
os.replace(p + ".tmp", p)
PY
  expect_poll "the shell read the unrelated key" 1 unrelated_key
  expect "an unrelated configuration write rebuilds nothing" "$before" builds
  # Every completed scan logs whether the plugin set changed. A rescan
  # that changes nothing moves no slot key, so it builds nothing; the
  # logged line says the landed scan changed nothing.
  if unchanged_scans="$(log_lines 'plugins: scan complete changed=false$')"; then
    rescan "a rescan that changes nothing answers ok"
    expect_log "the rescan that changes nothing completed" "$((unchanged_scans + 1))" 'plugins: scan complete changed=false$'
    expect "a rescan that changes nothing rebuilds nothing" "$before" builds
  else
    fail "instance log unreadable: $instance_log"
  fi
  # A rescan that adds a plugin nothing enables changes the set but moves
  # no other plugin's slot key, so nothing is built: not the bars, not
  # the placed widget, not the new plugin.
  idle="$home/.config/vgshell/plugins/acme.idle"
  mkdir -p "$idle"
  cp -R "$repo/scripts/smoke/fixtures/plugins/acme.idle/." "$idle/"
  rescan "a rescan after adding a plugin answers ok"
  expect_poll "the rescan discovered the plugin, disabled" False plugin_enabled acme.idle
  expect "a rescan that adds a disabled plugin does not build it" False record_exists acme.idle
  expect "a rescan that adds a plugin rebuilds no other plugin" "$before" builds
else
  fail "buildCount unreadable"
fi

# The independent default contract covers all three sections and every mount.
fresh_want='{"left":["vgs.launcher","vgs.workspaces","vgs.tray","vgs.capture","vgs.local-sync","vgs.google-drive","vgs.ai-usage","vgs.settings"],"center":["vgs.agent-warden","vgs.clock","vgs.sudo"],"right":["vgs.sysmon","vgs.traffic","vgs.jarvis","vgs.voice","vgs.displays","vgs.bluetooth","vgs.sound","vgs.tailscale","vgs.network","vgs.updates","vgs.notifications","vgs.screen-mirroring"]}'
fresh_bar_declared() {
  py_reply 'import json,sys
config=json.load(sys.stdin); want=json.loads(sys.argv[1])
layout={s:[e["id"] for e in entries] for s,entries in config["bar"]["layout"].items()}
mouse=any(e["id"]=="vgs.mouse" for e in config["plugins"])
print(layout==want and mouse and "vgs.mouse" not in config["disabledPlugins"])' "$fresh_want" <"$1"
}
# The active monitors name the expected hosts. Each read includes every
# mounted section entry, whether or not its widget participates in layout.
fresh_bar_mounts() {
  local key state
  while IFS= read -r key; do
    state="$(ipc smoke barParticipationGeometry "$key")" || return 1
    printf '%s %s\n' "$key" "$state"
  done <<<"$fresh_hosts"
}
fresh_bar_placement() {
  local config records mounts
  config="$(ipc shell listShellConfig)" && records="$(ipc shell built)" && mounts="$(fresh_bar_mounts)" || return 1
  py_dumps "$config" "$records" "$mounts" "$fresh_hosts" "$fresh_want" <<'PYPLACED'
import json, sys
config, records = (json.loads(value) for value in sys.argv[1:3])
observations = dict(line.split(" ", 1) for line in sys.argv[3].splitlines())
hosts = sys.argv[4].splitlines()
want = json.loads(sys.argv[5])
saved_layout = config.get("bar", {}).get("layout")
if saved_layout is None or any(state == "absent" for state in observations.values()):
    print("unsettled")
    sys.exit()
layout = {section: [entry["id"] for entry in entries] for section, entries in saved_layout.items()}
all_ids = sorted(ident for ids in layout.values() for ident in ids)
bars = {host: sorted(row["id"] for row in rows if row["origin"] == "plugin" or row["kind"] == "bar-widget")
        for host, rows in records.items() if host.startswith("bar:")}
mounts = {host: {section["section"]: [entry["id"] if entry["present"] else None for entry in section["entries"]]
                 for section in json.loads(state)["sections"]} for host, state in observations.items()}
settled = (set(bars) == set(mounts) == set(hosts) and all(ids == all_ids for ids in bars.values())
           and all(sections == layout for sections in mounts.values()))
# A control rejects only a different layout the runtime actually mounted.
print(("placed" if layout == want else "deviation") if settled
      else json.dumps({"layout": layout, "mounts": mounts, "bars": bars}))
PYPLACED
}
# Compare actual item x positions in their section, on every monitor.
# A zone can scroll its content under another section. The local content
# boxes still have an order, and only their intersection with the zone's
# viewport can be seen. Hidden and zero-sized widgets have no drawn order.
fresh_bar_rendered() {
  local mounts
  mounts="$(fresh_bar_mounts)" || return 1
  py_dumps "$mounts" "$fresh_want" <<'PYDRAWN'
import json, sys
want = json.loads(sys.argv[2])
failures = []
for line in sys.argv[1].splitlines():
    host, state = line.split(" ", 1)
    if state == "absent":
        failures.append([host, "bar", "absent"])
        continue
    bar = json.loads(state)
    if not bar["shown"] or not bar["windowVisible"]:
        failures.append([host, "bar", "hidden"])
        continue
    sections = {section["section"]: section for section in bar["sections"]}
    for name, ids in want.items():
        section = sections.get(name)
        if section is None:
            failures.append([host, name, "absent"])
            continue
        entries = {row["id"]: row for row in section["entries"] if row["present"]}
        if any(ident not in entries or entries[ident]["box"] is None for ident in ids):
            failures.append([host, name, "missing-widget"])
            continue
        drawn = [(row["box"][0], row["box"][2], ident) for ident, row in entries.items()
                 if row["visible"] and row["box"][2] > 0 and row["box"][3] > 0]
        ordered = sorted(drawn)
        participating = {ident for _, _, ident in drawn}
        if ([ident for _, _, ident in ordered] != [ident for ident in ids if ident in participating]
                or any(x + width > next_x + 0.5 for (x, width, _), (next_x, _, _) in zip(ordered, ordered[1:]))):
            failures.append([host, name, "order"])
        if any(x < -0.5 or x + width > section["width"] + 0.5 for x, width, _ in drawn):
            failures.append([host, name, "outside-section"])
        drop = section["drop"]
        view = drop.get("view", drop)
        if not any(min(drop["x"] + x + width, view["x"] + view["width"]) -
                   max(drop["x"] + x, view["x"]) > 0.5 for x, width, _ in drawn):
            failures.append([host, name, "empty-viewport"])
print("drawn" if not failures else json.dumps(failures))
PYDRAWN
}
fresh_bar_left_reordered() {
  fresh_bar_rendered | py_reply 'import json,sys; print(any(section=="left" and reason=="order" for _,section,reason in json.load(sys.stdin)))'
}
fresh_restore() {
  user_config_restore "$fresh_settled" || return
  expect_poll "the entire shipped placement returns" placed fresh_bar_placement
  expect "the restored profile retains its original bytes" "" cmp -s -- "$fresh_settled" "$home/.config/vgshell/shell.json"
}
# Write a sandbox override only for the control. The settled user file
# inherits its bar, so start each edit with the shipped layout.
fresh_clock_edit() { # move|unplace
  user_config_write python3 - "$fresh_settled" "$repo/config/shell.json" "$1" <<'PYCLOCK'
import json, sys
saved, shipped, action = sys.argv[1:]
config = json.load(open(saved))
config["bar"] = json.load(open(shipped))["bar"]
layout = config["bar"]["layout"]
entry = next(e for e in layout["center"] if e["id"] == "vgs.clock")
layout["center"].remove(entry)
if action == "move":
    layout["right"].insert(0, entry)
json.dump(config, sys.stdout)
PYCLOCK
}
# The HID fake holds each report a set wrote, which its call log does not
# carry. The fresh profile's displays service writes the XDR, by a set or
# by its idle dim after 120 s without input, and later rows read the
# reports the world planted. fresh_hid save FILE writes each report the
# world plants, as the fake answers it now, to FILE and prints `saved`;
# fresh_hid restore FILE sets each back and prints `restored`. The
# brightness helper writes report 1 alone, which every world device plants.
fresh_hid() { # save|restore FILE
  python3 - "$devices_hid_socket" "$devices_fixtures/hid-world.json" "$1" "$2" <<'PY'
import json, socket, sys
path, world, verb, file = sys.argv[1:]
def ioctl(nr, size): return (3 << 30) | (size << 16) | (ord("H") << 8) | nr
with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
    s.connect(path)
    stream = s.makefile("rw")
    def call(device, request, data):
        stream.write(json.dumps({"device": device, "request": request, "data": data}) + "\n")
        stream.flush()
        reply = json.loads(stream.readline())
        if reply.get("result") != len(data) // 2:
            sys.exit("fresh_hid: %s device=%s reply=%s" % (verb, device, json.dumps(reply)))
        return reply["data"]
    if verb == "save":
        saved = []
        for device in json.load(open(world))["devices"]:
            for report, planted in device["reports"].items():
                size = len(planted) // 2
                saved.append([device["name"], call(device["name"], ioctl(0x07, size), "%02x" % int(report) + "00" * (size - 1))])
        json.dump(saved, open(file, "w"))
        print("saved")
    else:
        for device, data in json.load(open(file)):
            call(device, ioctl(0x06, len(data) // 2), data)
        print("restored")
PY
}
fresh_xdr() { hid_fake_call hidraw0 0xC0074807 01000000000000 | py_reply 'import json,sys; print(json.load(sys.stdin)["data"])'; }
fresh_restore_files() {
  local index
  default_set_world_restore "$sandbox/default-set-world" || return
  rm -rf -- "${devices_dir:?}/calls" "${shim:?}" || return
  cp -a -- "$fresh_history/calls" "$devices_dir/calls" || return
  cp -a -- "$fresh_history/shim" "$shim" || return
  for index in "${!fresh_paths[@]}"; do
    rm -rf -- "${fresh_paths[index]:?}" || return
    if [[ -e $fresh_history/state-$index || -L $fresh_history/state-$index ]]; then
      cp -a -- "$fresh_history/state-$index" "${fresh_paths[index]}" || return
    fi
  done
  if [[ -f $fresh_history/hid.calls ]]; then
    cp -- "$fresh_history/hid.calls" "$devices_hid_log" || return
  else
    rm -f -- "$devices_hid_log" || return
  fi
  user_config_restore "$fresh_saved"
}
fresh_stop_tray() {
  [[ -n ${fresh_tray_pid:-} ]] || return 0
  kill -TERM "$fresh_tray_pid" 2>/dev/null || true
  wait "$fresh_tray_pid" 2>/dev/null || true
  fresh_tray_pid=""
}
fresh_abandon() {
  local restored status=0
  stop_shell || return
  fresh_stop_tray
  if ! restored="$(fresh_hid restore "$fresh_history/hid.reports")" || [[ $restored != restored ]]; then
    printf 'bar-controls: HID fixture restore failed [%s]\n' "$restored" >&2
    status=1
  fi
  fresh_restore_files || status=1
  return "$status"
}
expect "the shipped lists match the complete requested declaration" True fresh_bar_declared "$repo/config/shell.json"
fresh_declared_control="$sandbox/bar-declared-control.json"
python3 - "$repo/config/shell.json" "$fresh_declared_control" <<'PY'
import json,sys
config=json.load(open(sys.argv[1])); config["bar"]["layout"]["right"].append({"id":"vgs.mouse"})
with open(sys.argv[2],"w") as out: json.dump(config,out)
PY
expect "control: declaration rejects an extra shipped entry" False fresh_bar_declared "$fresh_declared_control"
fresh_saved="$sandbox/bar-fresh-saved.json"
cp -- "$home/.config/vgshell/shell.json" "$fresh_saved"
if [[ $bar_devices_ready == true ]]; then
  stop_shell
  fresh_history="$(mktemp -d "$sandbox/bar-fresh-history.XXXXXX")"
  cp -a -- "$devices_dir/calls" "$fresh_history/calls"
  cp -a -- "$shim" "$fresh_history/shim"
  # What the default set's services write and a later row reads as it found
  # it: notes_on (harness.sh) takes the notifications' directory, even
  # empty, for saved state and then keeps what its row wrote.
  fresh_paths=("$dev_state" "$home/.local/state/vgshell/updates/status.json" "$home/.local/state/vgshell/notifications")
  for fresh_i in "${!fresh_paths[@]}"; do
    if [[ -e ${fresh_paths[fresh_i]} || -L ${fresh_paths[fresh_i]} ]]; then cp -a -- "${fresh_paths[fresh_i]}" "$fresh_history/state-$fresh_i"; fi
  done
  if [[ -f $devices_hid_log ]]; then cp -- "$devices_hid_log" "$fresh_history/hid.calls"; fi
  fresh_hid_saved="$(fresh_hid save "$fresh_history/hid.reports")"
  expect "the HID fake's reports are saved before the fresh profile" saved printf '%s' "$fresh_hid_saved"
  [[ $fresh_hid_saved == saved ]] || return 1
  fresh_xdr_before="$(fresh_xdr)" || fail "the XDR's report is unreadable before the fresh profile"
  smoke_row_abandon=(fresh_abandon)
  default_set_prepare '[]'
  expect "the fresh profile has no user bar" False python3 -c 'import json,sys; print("bar" in json.load(open(sys.argv[1])))' "$home/.config/vgshell/shell.json"
  spawn "$sandbox/bar-fresh-tray.log" env -i PATH="$PATH" HOME="$home" DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" python3 "$source_repo/scripts/smoke/fixtures/tray/mock-sni.py" "$sandbox/bar-fresh-tray.calls"
  fresh_tray_pid="$spawn_pid"
  start_shell "$repo" "$sandbox/qs-bar-fresh.log" || fail "the fresh profile shell starts"
  fresh_hosts="$(hypr -j monitors | py_reply 'import json,sys; print("\n".join("bar:"+row["name"] for row in json.load(sys.stdin)))')" || return
  [[ -n $fresh_hosts ]] || { fail "the fresh profile has no active monitors"; return 1; }
  expect_poll "the fresh bars mount the exact shipped widgets in section order" placed fresh_bar_placement
  geometry expect_poll "the fresh bars draw their visible widgets in section order" drawn fresh_bar_rendered
  expect "Mouse stays enabled off the fresh bar" True plugin_enabled vgs.mouse
  expect "the settled fresh profile still inherits its bar" False python3 -c 'import json,sys; print("bar" in json.load(open(sys.argv[1])))' "$home/.config/vgshell/shell.json"
  fresh_settled="$sandbox/bar-fresh-settled.json"
  cp -- "$home/.config/vgshell/shell.json" "$fresh_settled"
  for fresh_missing in vgs.settings vgs.sound; do
    expect "control: $fresh_missing can leave the fresh bar" ok ipc shell setPluginPlaced "$fresh_missing" false
    expect_poll "control: placement rejects a bar missing $fresh_missing" deviation fresh_bar_placement
    fresh_restore
  done
  expect "control: Sound can move before System Monitor" ok ipc shell movePluginWidget vgs.sound right 0
  expect_poll "control: placement rejects the wrong right order" deviation fresh_bar_placement
  fresh_restore
  expect "control: Launcher can move after workspaces" ok ipc shell movePluginWidget vgs.launcher left 1
  expect_poll "control: typed placement rejects Launcher after workspaces" deviation fresh_bar_placement
  geometry expect_poll "control: rendered placement rejects Launcher after workspaces" True fresh_bar_left_reordered
  fresh_restore
  fresh_snapshot="$(ipc smoke rememberBarWidgets "$(bar_key)")" || fail "the fresh identity snapshot is unreadable"
  expect "the fresh snapshot includes the Workspaces and Clock instances" True py_reply 'import json,sys; ids=json.load(sys.stdin); print({"vgs.workspaces","vgs.clock"} <= set(ids))' <<<"$fresh_snapshot"
  fresh_clock_edit move
  expect_poll "control: placement rejects the clock in another section" deviation fresh_bar_placement
  expect "Clock section transfer keeps every object" '[]' ipc smoke barWidgetIdentities
  expect "the fresh identity snapshot is released" ok ipc smoke forgetBarWidgets
  fresh_restore
  fresh_clock_edit unplace
  expect_poll "control: placement rejects a missing Clock widget" deviation fresh_bar_placement
  fresh_restore
  expect "control: enabled Mouse can be placed" ok ipc shell setPluginPlaced vgs.mouse true
  expect_poll "control: placement rejects any Mouse placement" deviation fresh_bar_placement
  fresh_restore
  geometry expect_poll "rendered placement returns after all controls" drawn fresh_bar_rendered
  # Every widget the fresh first bar draws whose click opens a surface
  # opens it from each gesture, made with the widget closed: a click whose
  # pointer moves 6 px between press and release, one that moves 12 px,
  # and still clicks 1 px inside the bar's bottom edge and 1 px inside its
  # top edge over the widget. Each reading is an open, which only the
  # button's click can produce: a lost click can still read closed, since
  # the reorder drag's focus grab dismisses an anchored popup. The row
  # closes the widget through `ipc shell hide` between gestures. A motion
  # runs across the bar, centred on the widget's centre, so the press and
  # the release both lie on the widget. 12 px passes Qt's default
  # start-drag distance, 10 logical px (QPlatformTheme::defaultThemeHint
  # StartDragDistance, qtbase v6.12.1), where a DragHandler with no
  # dragThreshold of its own starts (QQuickPointerHandler::dragThreshold,
  # qtdeclarative v6.12.1). The edge clicks land in the band below or
  # above the button's `bar.item.height` face, read from the bar's box,
  # since a widget's own box can be its 24 px button alone. A gesture that
  # cannot be made fails and closes the widget, so the next one starts
  # closed. "Open" is a surface of the widget's plugin built under the
  # panel, menu, window or overlay host (`shell built`); every gesture also
  # reads that no other plugin's surface opened, so a click that lands on
  # another widget reads as such. It runs on the shipped layout, before
  # the drags below move or remove widgets, and each widget must lie whole
  # in the shown part of its section, where a click reaches it. Then a
  # still click at its centre opens it and the next still click closes
  # it, since a second press on a widget toggles its surface. The
  # widgets whose click runs an action and opens nothing are left out by
  # name, each with its action: Workspaces focuses a workspace, Capture
  # starts a capture, Sudo grants passwordless sudo, Voice starts
  # dictation, and Tray's middle is an application's tray icon. A drawn
  # widget outside that list whose click opens nothing fails, and the
  # drawn set must hold Clock, Settings, Jarvis and the notifications'
  # bell.
  bc_click_actions=" vgs.workspaces vgs.capture vgs.sudo vgs.voice vgs.tray "
  bc_drawn() {
    ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
ids=[e["id"] for s in json.load(sys.stdin)["sections"] for e in s["entries"]
     if e["present"] and e["visible"] and e["box"] is not None and e["box"][2] > 0 and e["box"][3] > 0]
print(" ".join(ids))'
  }
  bc_drawn_floor() {
    local drawn missing=() id
    drawn=" $(bc_drawn) " || return
    for id in vgs.clock vgs.settings vgs.jarvis vgs.notifications; do
      [[ $drawn == *" $id "* ]] || missing+=("$id")
    done
    if (( ${#missing[@]} == 0 )); then echo held; else echo "missing ${missing[*]}"; fi
  }
  # shown when ID's box lies whole in the shown part of its section, else
  # where it lies.
  bc_shown() { # ID [HOST]
    ipc smoke barParticipationGeometry "${2:-$(bar_key)}" | py_reply 'import json,sys
for s in json.load(sys.stdin)["sections"]:
    for e in s["entries"]:
        if e["id"] != sys.argv[1]: continue
        drop = s["drop"]; view = drop.get("view", drop)
        x, w = drop["x"] + e["box"][0], e["box"][2]
        print("shown" if x >= view["x"] - 0.5 and x + w <= view["x"] + view["width"] + 0.5 else "outside section=%s x=%g w=%g view=%g+%g" % (s["section"], x, w, view["x"], view["width"]))
        sys.exit()
print("absent")' "$1"
  }
  # The summoning hosts holding a surface of plugin ID, as `open HOST...`,
  # else closed.
  bc_surface() { # ID
    ipc shell built | py_reply 'import json,sys
hosts=sorted(k for k, rows in json.load(sys.stdin).items() if k in ("panel", "menu", "window", "overlay") and any(r["id"] == sys.argv[1] for r in rows))
print("open " + " ".join(hosts) if hosts else "closed")' "$1"
  }
  bc_state() { bc_surface "$1" | cut -d' ' -f1; }
  # Every other plugin with a surface under a summoning host, or none.
  bc_others() { # ID
    ipc shell built | py_reply 'import json,sys
ids=sorted({r["id"] for k, rows in json.load(sys.stdin).items() if k in ("panel", "menu", "window", "overlay") for r in rows if r["id"] != sys.argv[1]})
print(" ".join(ids) or "none")' "$1"
  }
  # The tray grows as its drawer opens. Its arrow, rather than the
  # changing extent of the whole widget, is the target (tray.sh).
  bc_box() {
    if [[ $1 == vgs.tray ]]; then
      ipc smoke labelledGeometry "$(bar_key)" "$1" BarItem "Tray icons"
    else
      ipc smoke instanceGeometry "$(bar_key)" "$1"
    fi
  }
  # The press and release of a D px motion across ID, centred on its
  # centre, as `X Y X_END Y`, or why there is none: a motion the widget's
  # box cannot hold.
  bc_point() { # ID D
    local box
    box="$(bc_box "$1")" || return 1
    python3 - "$box" "$2" <<'PYPOINT'
import json, sys
try:
    x, y, w, h = json.loads(sys.argv[1])
except (ValueError, TypeError):
    print("unread box=%s" % sys.argv[1]); sys.exit()
d = int(sys.argv[2])
start, cy = int(x + w / 2) - d // 2, int(y + h / 2)
print(start, cy, start + d, cy) if start >= x and start + d < x + w else print("no-room box=%s d=%d" % (sys.argv[1], d))
PYPOINT
  }
  # bc_gesture ID GESTURE: a press and release GESTURE px apart across ID,
  # or for `top` or `bottom` a still click 1 px inside that edge of the bar.
  bc_gesture() { # ID GESTURE
    local at
    if [[ $2 == top || $2 == bottom ]]; then bc_edge_click "$1" "$2"; return; fi
    # In the left section the tray grows rightward. Hover can move the
    # arrow under a held press, so wait for the drawer and read its new
    # position before starting the measured motion.
    if [[ $1 == vgs.tray ]]; then
      local start="$failures"
      at="$(bc_point "$1" 0)" || return 1
      [[ $at =~ ^([0-9]+)\ ([0-9]+)\ [0-9]+\ [0-9]+$ ]] || return 1
      hover "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" || return 1
      expect_poll "the tray drawer opens before the $2 px motion" 1 ipc smoke readInstance "$(bar_key)" "$1" revealProgress
      [[ $start == "$failures" ]] || return 1
    fi
    at="$(bc_point "$1" "$2")" || return 1
    [[ $at =~ ^([0-9]+)\ ([0-9]+)\ ([0-9]+)\ ([0-9]+)$ ]] || { echo "bc_gesture: $1 $at" >&2; return 1; }
    drag "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"
  }
  # A still click over ID's centre, 1 px inside the top or the bottom edge
  # of the bar, in the band above or below its button's face.
  bc_edge_click() { # ID top|bottom
    local box bar at
    box="$(bc_box "$1")" || return 1
    bar="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar)" || return 1
    at="$(python3 - "$box" "$bar" "$2" <<'PYEDGE'
import json, sys
try:
    x, _, w, _ = json.loads(sys.argv[1]); _, by, _, bh = json.loads(sys.argv[2])
except (ValueError, TypeError):
    print("unread box=%s bar=%s" % (sys.argv[1], sys.argv[2])); sys.exit()
print(int(x + w / 2), int(by) + 1 if sys.argv[3] == "top" else int(by + bh) - 2)
PYEDGE
)" || return 1
    [[ $at =~ ^([0-9]+)\ ([0-9]+)$ ]] || { echo "bc_edge_click: $1 $at" >&2; return 1; }
    click "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
  }
  bc_close() { # ID
    local host
    for host in $(bc_surface "$1" | cut -s -d' ' -f2-); do ipc shell hide "$host" "$1" >/dev/null || return 1; done
  }
  # bc_open ID GESTURE LABEL: one gesture on ID while it is closed, then it
  # reads open and no other plugin's surface opened, then the row closes it
  # through `ipc shell hide`. A gesture that cannot be made fails and
  # closes ID. It returns 1 when ID is not closed after, so the next
  # gesture never starts open.
  bc_open() { # ID GESTURE LABEL
    if ! bc_gesture "$1" "$2"; then
      fail "the gesture for $3 failed"
    else
      expect_poll "$3" open bc_state "$1"
      expect "$3, and no other plugin's surface opened" none bc_others "$1"
    fi
    bc_close "$1" || { fail "closing $1 after $3 failed"; return 1; }
    expect_poll "$1 is closed after $3" closed bc_state "$1"
    [[ $(bc_state "$1") == closed ]]
  }
  # bc_step ID WANT LABEL: one still click at ID's centre, then its state
  # reads WANT and no other plugin's surface opened. A click that cannot be
  # sent fails, closes ID and returns 1, so the next widget starts closed.
  bc_step() { # ID WANT LABEL
    if ! click_centre "$(bar_key)" "$1"; then
      fail "the click for $3 failed"
      bc_close "$1" || fail "closing $1 after its failed click failed"
      return 1
    fi
    expect_poll "$3" "$2" bc_state "$1"
    expect "$3, and no other plugin's surface opened" none bc_others "$1"
  }
  expect_poll "the fresh first bar draws Clock, Settings, Jarvis and the bell" held bc_drawn_floor
  bc_ids="$(bc_drawn)" || fail "the fresh first bar's drawn widgets are unreadable"
  printf '  info  the fresh first bar draws: %s\n' "$bc_ids"
  for bc_id in $bc_ids; do
    [[ $bc_click_actions == *" $bc_id "* ]] && continue
    rest_pointer || fail "resting the pointer before $bc_id's clicks failed"
    bc_close "$bc_id" || fail "closing $bc_id before its clicks failed"
    expect_poll "$bc_id starts closed" closed bc_state "$bc_id"
    geometry expect "$bc_id lies whole in the shown part of its section" shown bc_shown "$bc_id"
    bc_open "$bc_id" 6 "a click on $bc_id that moves 6 px across it opens it" &&
      bc_open "$bc_id" 12 "a click on $bc_id that moves 12 px across it opens it" &&
      bc_open "$bc_id" bottom "a click 1 px inside the bar's bottom edge over $bc_id opens it" &&
      bc_open "$bc_id" top "a click 1 px inside the bar's top edge over $bc_id opens it" &&
      bc_step "$bc_id" open "a still click on $bc_id opens it" &&
      bc_step "$bc_id" closed "a second still click on $bc_id closes it" || continue
    bc_close "$bc_id" || fail "closing $bc_id after its clicks failed"
    expect_poll "$bc_id is closed after its clicks" closed bc_state "$bc_id"
  done
  # An edge press and a small motion each hold the drawer past hover,
  # then release it on a second press of the same kind (VGS-2908).
  for bc_tray_gesture in bottom 6 12; do
    for bc_tray_progress in 1 0; do
      bc_tray_held=false
      if [[ $bc_tray_progress == 1 ]]; then bc_tray_held=true; fi
      bc_gesture vgs.tray "$bc_tray_gesture" || fail "the tray arrow $bc_tray_gesture gesture failed"
      expect_poll "the tray arrow $bc_tray_gesture gesture sets held to $bc_tray_held" "$bc_tray_held" ipc smoke readInstance "$(bar_key)" vgs.tray held
      rest_pointer || fail "the pointer leaves the tray arrow"
      expect_poll "the tray drawer follows held=$bc_tray_held after $bc_tray_gesture" "$bc_tray_progress" ipc smoke readInstance "$(bar_key)" vgs.tray revealProgress
    done
  done
  rest_pointer || fail "resting the pointer after the widget clicks failed"
  # A click that became a drag can save the bar; the fresh profile's file returns.
  fresh_restore
  # A widget dragged off the bar. While the press holds it off the bar,
  # one copy of the widget draws under the pointer, read as the pixels of
  # its icon at the pointer less where the press holds it, and the held
  # widget itself draws nothing. A release far below the bar, past the
  # line Plugins.dragEnd draws one bar height out, asks to remove the
  # widget at the slot the drag found it in: the widget's box and the
  # question's Cancel button read the same from the question's opening and
  # every 250 ms for 2 s after it, the button below the widget, so nothing
  # moves after the drop. Cancel and Escape leave the widget there and
  # write nothing. Each drag first moves along the bar, so the press starts
  # the drag there (placement.sh). A release below the bar's far side
  # stands where the drop preview lies in another section; below the
  # widget's own slot, a neighbour that changes width moves nothing either.
  offbar_saved="$sandbox/bar-offbar-saved.json"
  cp -- "$home/.config/vgshell/shell.json" "$offbar_saved"
  offbar_key="$(bar_key)" || fail "the bar for the off-bar drags is unreadable"
  offbar_unchanged() { if cmp -s -- "$home/.config/vgshell/shell.json" "$offbar_saved"; then echo unchanged; else echo changed; fi; }
  # offbar_box ID: ID's box once two readings 200 ms apart match, else
  # `unsettled`.
  offbar_box() {
    local box previous=""
    for _ in $(seq 1 25); do
      box="$(ipc smoke instanceGeometry "$offbar_key" "$1")" || return 1
      [[ $box == \[* && $box == "$previous" ]] && { printf '%s\n' "$box"; return; }
      previous="$box"
      sleep 0.2
    done
    echo unsettled
  }
  # offbar_grab X Y W H FILE: that layout box of the nested output as a
  # PPM; grim's stderr goes to the sandbox's grim.log, as shot_grab's does.
  offbar_grab() {
    local socket
    socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
    shot_grim "$socket" "$rt_dir" -g "$1,$2 $3x$4" -t ppm "$5" 2>>"$sandbox/grim.log"
  }
  # offbar_copy ID X Y: {"copy", "hidden"} for a drag of ID held at (X, Y):
  # whether, within 2 px of the pointer less the pickup, three in four of
  # the places where the widget at rest draws its icon, its pixels far
  # from the colour most of it shows, draw something far from the colour
  # most of that spot shows; and whether the held widget's opacity is 0.
  # The copy draws as the press found the widget, hovered and pressed, so
  # the reading compares where the icon draws, not its colour, and the
  # pointer's own arrow covers part of it.
  offbar_copy() {
    local w h opacity
    read -r w h < <(py_reply 'import json,sys; b=json.load(sys.stdin); print(round(b[2]), round(b[3]))' <<<"$offbar_start") || return 1
    offbar_grab "$(($2 - offbar_pick_x - 2))" "$(($3 - offbar_pick_y - 2))" "$((w + 4))" "$((h + 4))" "$sandbox/offbar-held.ppm" || { echo "capture=held-failed"; return 1; }
    opacity="$(ipc smoke readInstance "$offbar_key" "$1" opacity)" || { echo "opacity=unread"; return 1; }
    python3 - "$sandbox/offbar-rest.ppm" "$sandbox/offbar-held.ppm" "$opacity" <<'PY'
import collections, json, sys
def read(path):
    head, rest = open(path, "rb").read().split(b"\n", 1)
    size, rest = rest.split(b"\n", 1)
    depth, data = rest.split(b"\n", 1)
    w, h = map(int, size.split())
    if head != b"P6" or depth != b"255" or len(data) != w * h * 3: raise SystemExit("unreadable")
    return w, h, [tuple(data[i:i + 3]) for i in range(0, len(data), 3)]
rw, rh, rest = read(sys.argv[1]); hw, hh, held = read(sys.argv[2])
ground = lambda pixels: collections.Counter(pixels).most_common(1)[0][0]
far = lambda a, b: max(abs(p - q) for p, q in zip(a, b)) > 64
rest_ground, held_ground = ground(rest), ground(held)
ink = [(i % rw, i // rw) for i, p in enumerate(rest) if far(p, rest_ground)]
best = 0
for dx in range(5):
    for dy in range(5):
        hits = sum(1 for x, y in ink if x + dx < hw and y + dy < hh and far(held[(y + dy) * hw + x + dx], held_ground))
        best = max(best, hits)
print(json.dumps({"copy": len(ink) >= 8 and best * 4 >= len(ink) * 3, "hidden": float(sys.argv[3]) == 0}))
PY
  }
  # offbar_drag LABEL ID LEG X Y: a drag of ID from its centre, LEG along
  # the bar, then to (X, Y), held there while the copy is read, then
  # released. offbar_start holds ID's box before the drag. Each failed step
  # prints `offbar: STEP=CAUSE id=ID` on stderr; grim's own words are in
  # the sandbox's grim.log.
  offbar_step() { printf 'offbar: %s id=%s\n' "$1" "$2" >&2; }
  offbar_drag() {
    local label="$1" id="$2" x y w h line out_fd in_fd pid status leg="$3"
    nested_input_check "$sandbox/click" || { offbar_step input=refused "$id"; return 1; }
    offbar_start="$(offbar_box "$id")" || { offbar_step box=unread "$id"; return 1; }
    read -r x y offbar_pick_x offbar_pick_y w h < <(py_reply 'import json,sys; b=json.load(sys.stdin); x,y=int(b[0]+b[2]/2),int(b[1]+b[3]/2); print(x, y, x-round(b[0]), y-round(b[1]), round(b[2]), round(b[3]))' <<<"$offbar_start") || { offbar_step "box=unparsed value=[$offbar_start]" "$id"; return 1; }
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || { offbar_step "box=unusable value=[$offbar_start]" "$id"; return 1; }
    # Leave the box before moving off the bar, even for a wide reading.
    if ((leg < 0 && -leg <= w / 2)); then leg=$((-w / 2 - 2)); fi
    if ((leg > 0 && leg <= w / 2)); then leg=$((w / 2 + 2)); fi
    # The widget at rest with the pointer away, so the capture holds no
    # pointer and no hover.
    rest_pointer || { offbar_step pointer=rest-failed "$id"; return 1; }
    offbar_grab "$((x - offbar_pick_x))" "$((y - offbar_pick_y))" "$w" "$h" "$sandbox/offbar-rest.ppm" || { offbar_step "capture=rest-failed log=$sandbox/grim.log" "$id"; return 1; }
    hover "$((x + 1))" "$y" || { offbar_step hover=failed "$id"; return 1; }
    coproc offbar_held { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x + leg))" "$y" "$4" "$5" hold; }
    out_fd="${offbar_held[0]}" in_fd="${offbar_held[1]}" pid="$offbar_held_PID"
    read -r -t 10 line <&"$out_fd" || { offbar_step hold=no-reply "$id"; return 1; }
    [[ $line == "holding $4 $5" ]] || { offbar_step "hold=unexpected value=[$line]" "$id"; return 1; }
    geometry expect_poll "$label: one copy of the widget draws under the pointer off the bar, and the held widget draws nothing" '{"copy": true, "hidden": true}' offbar_copy "$id" "$4" "$5"
    printf '\n' >&"$in_fd"
    exec {in_fd}>&-
    read -r -t 10 line <&"$out_fd" || { offbar_step release=no-reply "$id"; return 1; }
    status=0
    wait "$pid" || status=$?
    ((status == 0)) || { offbar_step "click=failed status=$status" "$id"; return 1; }
    exec {out_fd}<&-
    pointer_at="$4 $5"
  }
  # offbar_still ID: from the remove question's opening, nine readings
  # 250 ms apart of ID's box and the question's Cancel button: [] when
  # each box is offbar_start and each button the first one, below the
  # widget, else the readings that are not; `closed` with no question.
  # A failed read fails the reader, and a reading with an empty half
  # prints `readings=N`, the count of whole readings, so a missing read
  # never compares equal to [].
  offbar_still() {
    local t0 now target i widget button rows=""
    for _ in $(seq 1 50); do
      [[ $(ipc smoke readInstance "$offbar_key" "$1" frameDialogOpen) == true ]] && break
      sleep 0.1
    done
    [[ $(ipc smoke readInstance "$offbar_key" "$1" frameDialogOpen) == true ]] || { echo closed; return; }
    t0="${EPOCHREALTIME/./}"
    for ((i = 0; i <= 8; i++)); do
      target=$((t0 + i * 250000)) now="${EPOCHREALTIME/./}"
      ((now >= target)) || sleep "$(printf '0.%06d' "$((target - now))")"
      widget="$(ipc smoke instanceGeometry "$offbar_key" "$1")" || { echo "offbar: still=widget-unread reading=$i" >&2; return 1; }
      button="$(ipc smoke popupItemGeometry "$offbar_key" "$1" "" "" Button Cancel)" || { echo "offbar: still=cancel-unread reading=$i" >&2; return 1; }
      rows+="$widget $button"$'\n'
    done
    py_reply 'import json,sys
start=json.loads(sys.argv[1]); out=[]; first=None
near=lambda a,b: isinstance(a,list) and isinstance(b,list) and all(abs(p-q)<=1 for p,q in zip(a,b))
lines=sys.stdin.read().rstrip("\n").split("\n")
whole=[l for l in lines if " " in l and all(l.split(" ",1))]
if len(lines)!=9 or len(whole)!=9:
    print("readings=%d" % len(whole)); sys.exit()
for i,line in enumerate(lines):
    widget,button=(json.loads(v) if v.startswith("[") else v for v in line.split(" ",1))
    first=first if first is not None else button
    if not near(widget,start) or not near(button,first) or not isinstance(button,list) or button[1]<widget[1]+widget[3]:
        out.append({"reading":i,"widget":widget,"cancel":button})
print(json.dumps(out))' "$offbar_start" <<<"$rows"
  }
  offbar_bar="$(surface_box vgs:bar)" || fail "the bar's box is unreadable for the off-bar drags"
  read -r offbar_bx offbar_by offbar_bw offbar_bh < <(py_reply 'import json,sys; print(*[int(v) for v in json.load(sys.stdin)])' <<<"$offbar_bar") || fail "the bar's box is unreadable: $offbar_bar"
  offbar_far=$((offbar_by + 2 * offbar_bh + 40))
  offbar_right="$(ipc smoke barParticipationGeometry "$offbar_key" | py_reply 'import json,sys
right=next(s for s in json.load(sys.stdin)["sections"] if s["section"]=="right")
drop=right["drop"]; shown=drop.get("shown",drop); whole=[]
for entry in right["entries"]:
    if not entry["present"] or not entry["visible"]: continue
    x,_,width,height=entry["box"]; x+=drop["x"]
    if width>0 and height>0 and x>=shown["x"]-0.5 and x+width<=shown["x"]+shown["width"]+0.5:
        whole.append((x,entry["id"]))
print(max(whole)[1] if whole else "absent")')" || return
  [[ $offbar_right != absent ]] || { fail "the right viewport shows no whole widget for the off-bar drags"; return 1; }
  offbar_right_x="$(ipc smoke instanceGeometry "$offbar_key" "$offbar_right" | py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[0]+b[2]/2))')" || fail "the right section's last widget has no box"
  offbar_drag "the rightmost widget held far below its own slot" "$offbar_right" -24 "$offbar_right_x" "$offbar_far" || fail "the drag of the rightmost widget below its own slot completes"
  geometry expect "a release far below its own slot asks to remove the rightmost widget, and the widget and the question stay where the drag started for 2 s" '[]' offbar_still "$offbar_right"
  type_keys -k Escape || fail "Escape on the rightmost widget's remove question failed"
  expect_poll "Escape closes the rightmost widget's remove question" false ipc smoke readInstance "$offbar_key" "$offbar_right" frameDialogOpen
  offbar_drag "the rightmost widget held far below the bar's left third" "$offbar_right" -24 "$((offbar_bx + offbar_bw / 6))" "$offbar_far" || fail "the drag of the rightmost widget below the left third completes"
  geometry expect "a release far below the bar's left third asks to remove the rightmost widget where the drag started, and nothing moves for 2 s" '[]' offbar_still "$offbar_right"
  type_keys -k Return || fail "Return on the rightmost widget's remove question failed"
  expect_poll "Cancel closes the rightmost widget's remove question" false ipc smoke readInstance "$offbar_key" "$offbar_right" frameDialogOpen
  geometry expect "Cancel leaves the rightmost widget in its slot" "$offbar_start" ipc smoke instanceGeometry "$offbar_key" "$offbar_right"
  expect "the rightmost widget's drags off the bar write nothing" unchanged offbar_unchanged
  offbar_drag "the launcher held far below the bar's middle" vgs.launcher 24 "$((offbar_bx + offbar_bw / 2))" "$offbar_far" || fail "the drag of the launcher off the bar completes"
  expect_poll "a release far below the bar asks to remove the launcher" true ipc smoke readInstance "$offbar_key" vgs.launcher frameDialogOpen
  geometry expect "the launcher and its remove question stay at the launcher's slot for 2 s" '[]' offbar_still vgs.launcher
  type_keys -k Return || fail "Return on the launcher's remove question failed"
  expect_poll "Cancel closes the launcher's remove question" false ipc smoke readInstance "$offbar_key" vgs.launcher frameDialogOpen
  geometry expect "Cancel leaves the launcher in its slot" "$offbar_start" ipc smoke instanceGeometry "$offbar_key" vgs.launcher
  expect "the launcher's drag off the bar writes nothing" unchanged offbar_unchanged
  # One drag off the bar asks every time, with a window under the release
  # point: ten drags each of the rightmost widget and the launcher with
  # the notice holding the keyboard, then ten each with no notice and the
  # native client holding it. When the press grab ended at that
  # release, the window took the keyboard back and Qt closed the question
  # 0 to 34 ms after it opened (Plugins.qml, the press grab): over
  # b206ba82f this check found it closed after 9 to 10 of 20 drags of the
  # rightmost widget and 19 of 20 of the launcher (cachy, 2026-10-19, two
  # runs). The question is held when it is open at its first reading and
  # still open 250 ms and 500 ms after it. Each drag that does not hold the
  # question is named `N:reading`, so the pass is `[]`.
  # offbar_held ID: `held`, `closed` when no question opened within 5 s,
  # or `closed-after=N` when reading N found it gone.
  offbar_held() {
    local i
    for _ in $(seq 1 50); do
      [[ $(ipc smoke readInstance "$offbar_key" "$1" frameDialogOpen) == true ]] && break
      sleep 0.1
    done
    for i in 0 1 2; do
      ((i == 0)) || sleep 0.25
      if [[ $(ipc smoke readInstance "$offbar_key" "$1" frameDialogOpen) != true ]]; then
        if ((i == 0)); then echo closed; else echo "closed-after=$i"; fi
        return
      fi
    done
    echo held
  }
  # offbar_repeat ID LEG [COUNT [OWNER]]: 20 drags by default, each from its centre, LEG
  # along the bar, then to the release point, with Escape closing each
  # question before the next drag. A drag counts only from the bug's
  # precondition: `N:not-focused` when OWNER (notice by default, or client)
  # does not hold the keyboard within 5 s before drag N, and
  # `N:question-open` when Escape
  # leaves drag N's question open, so the next reading is its own.
  offbar_repeat() {
    local id="$1" leg="$2" offbar_attempts="${3:-20}" owner="${4:-notice}" n box x y w reading focused misses=()
    for n in $(seq 1 "$offbar_attempts"); do
      if [[ $owner == client ]]; then
        click "$offbar_release_x" "$offbar_far" || { misses+=("$n:client-click-failed"); continue; }
      fi
      focused=""
      for _ in $(seq 1 50); do
        if [[ $owner == client ]]; then
          focused="$(python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); rows=[r for r in p.read_text().splitlines() if r.startswith("keyboard ")] if p.exists() else []; print("true" if rows and rows[-1]=="keyboard enter" else "false")' "$other_log")" || focused=""
        else
          focused="$(ipc smoke noticeFocused)" || focused=""
        fi
        [[ $focused == true ]] && break
        sleep 0.1
      done
      [[ $focused == true ]] || { misses+=("$n:not-focused"); continue; }
      box="$(ipc smoke instanceGeometry "$offbar_key" "$id")" || { misses+=("$n:box-unread"); continue; }
      read -r x y w < <(py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[0]+b[2]/2), int(b[1]+b[3]/2), round(b[2]))' <<<"$box") || { misses+=("$n:box-unparsed"); continue; }
      if ((leg < 0 && -leg <= w / 2)); then leg=$((-w / 2 - 2)); fi
      if ((leg > 0 && leg <= w / 2)); then leg=$((w / 2 + 2)); fi
      hover "$((x + 1))" "$y" || { misses+=("$n:hover-failed"); continue; }
      nested_input_check "$sandbox/click" || { misses+=("$n:input-refused"); continue; }
      "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x + leg))" "$y" "$offbar_release_x" "$offbar_far" >/dev/null || { misses+=("$n:drag-failed"); continue; }
      pointer_at="$offbar_release_x $offbar_far"
      if ! reading="$(offbar_held "$id")"; then misses+=("$n:read-failed"); continue; fi
      [[ $reading == held ]] || misses+=("$n:$reading")
      [[ $(ipc smoke readInstance "$offbar_key" "$id" frameDialogOpen) == true ]] || continue
      type_keys -k Escape || { misses+=("$n:escape-failed"); continue; }
      for _ in $(seq 1 50); do
        [[ $(ipc smoke readInstance "$offbar_key" "$id" frameDialogOpen) == false ]] && break
        sleep 0.1
      done
      [[ $(ipc smoke readInstance "$offbar_key" "$id" frameDialogOpen) == false ]] || misses+=("$n:question-open")
    done
    python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "${misses[@]}"
  }
  offbar_release_x=$((offbar_bx + offbar_bw / 2))
  # True when the one window the helper maps holds the release point.
  offbar_window_under() {
    hypr -j clients | py_reply 'import json,sys
x,y,pid=(int(a) for a in sys.argv[1:])
boxes=[c["at"]+c["size"] for c in json.load(sys.stdin) if c["pid"]==pid and c["mapped"]]
print(len(boxes)==1 and boxes[0][0]<=x<boxes[0][0]+boxes[0][2] and boxes[0][1]<=y<boxes[0][1]+boxes[0][3])' "$offbar_release_x" "$offbar_far" "$other_pid"
  }
  # VGS-2941. Read the two named outputs, including the bar reservation,
  # rather than assuming a successful reload placed or turned either one.
  bc_owner_layout() {
    hypr -j monitors | py_reply 'import json,sys
outputs={m["name"]:m for m in json.load(sys.stdin)}
if set(outputs)!=set(sys.argv[1:]): print("unexpected outputs"); sys.exit()
print(" ".join("%dx%d@%d,%d:%d:%g:%d" % (m["width"],m["height"],m["x"],m["y"],m["transform"],m["scale"],m["reserved"][1])
               for m in (outputs[name] for name in sys.argv[1:])))' "$bc_first" "$bc_second"
  }
  bc_owner_bars() {
    hypr -j layers | py_reply 'import json,sys
layers=json.load(sys.stdin)
print(" ".join("%dx%d@%d,%d" % (b["w"],b["h"],b["x"],b["y"]) for name in sys.argv[1:]
               for level in layers[name]["levels"].values() for b in level if b["namespace"]=="vgs:bar"))' "$bc_first" "$bc_second"
  }
  bc_owner_clients() {
    hypr -j clients | py_reply 'import json,sys
clients={c["pid"]:c for c in json.load(sys.stdin) if c["mapped"] and c["visible"] and c["acceptsInput"] and not c["floating"]}
print(" ".join("%d,%d:%dx%d" % (*c["at"], *c["size"]) for pid in sys.argv[1:] if (c:=clients.get(int(pid))) is not None))' "$bc_under" "$other_pid"
  }
  bc_owner_cursor() { hypr -j cursorpos | py_reply 'import json,sys; p=json.load(sys.stdin); print(p["x"],p["y"])'; }
  bc_owner_point() { # ID [BAR]
    ipc smoke instanceGeometry "${2:-bar:$bc_first}" "$1" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2),int(y+h/2))'
  }
  # The window host can log a stacking read before its decision. Require
  # one decision of the right kind and its effect for each press.
  bc_owner_click() { # ID HOST summon|hide TRIAL X Y MOTION DX DY
    local id="$1" host="$2" action="$3" before presses decisions pattern label="trial $4 $1 $3" start="$failures"
    local motion="$7" dx="$8" dy="$9"
    local end_x=$(($5 + dx)) end_y=$(($6 + dy))
    pattern="summon host: toggle ${id/./\\.} (summon|hide|raise|refused|ignored) "
    read_count before "the $id decision count before the press" log_lines "$pattern" || return 1
    read_count presses "the $id press count before the press" log_lines "bar: press plugin=${id/./\\.}$" || return 1
    read_count decisions "the $id $action count before the press" log_lines "summon host: toggle ${id/./\\.} $action " || return 1
    label="$label $motion $dx,$dy"
    bc_hand_motion "$id" "$motion" "$5" "$6" "$end_x" "$end_y" || return 1
    expect_poll "$label: one press reaches the bar" "$((presses + 1))" log_lines "bar: press plugin=${id/./\\.}$"
    expect_poll "$label: the press reaches exactly one toggle decision" "$((before + 1))" log_lines "$pattern"
    [[ $start == "$failures" ]] || return 1
    if [[ $action == summon ]]; then
      expect_poll "$label: the surface presents a frame" drawn ipc smoke windowDrawn "$host" "$id"
      if [[ $host == window ]]; then
        expect_poll "$label: the window has the keyboard" true window_keyboard "$id"
      fi
    else
      expect_poll "$label: the surface closes" closed bc_state "$id"
    fi
    expect "$label: the pointer reached the end" "$end_x $end_y" bc_owner_cursor
    expect_poll "$label: no other surface remains" none bc_others "$id"
    expect "$label: the single decision stands" "$((before + 1))" log_lines "$pattern"
    expect "$label: the decision was $action" "$((decisions + 1))" log_lines "summon host: toggle ${id/./\\.} $action "
    [[ $start == "$failures" ]]
  }
  bc_owner_grabs() { ipc smoke windowActivationState | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["grabs"]==0 and not d["activationWaiting"])'; }
  bc_owner_trials() {
    local id host n address x y start="$failures"
    expect_poll "the two tiled clients lie under the bars" "1452,660:2984x1640 12,40:1416x2508" bc_owner_clients
    address="$(other_address)" || return 1
    [[ $address == 0x* && $start == "$failures" ]] || return 1
    # Ten clicks per icon. Jarvis toggles twice with a small movement. Each
    # panel closes on the other output, so every trial opens from nothing;
    # bc_owner_panels clicks from one panel to the next.
    for id in vgs.jarvis vgs.clock vgs.notifications; do
      host=panel
      if [[ $id == vgs.jarvis ]]; then host=window; fi
      for n in {1..10}; do
        expect "trial $n $id: the owner's layout still holds" "$bc_layout" bc_owner_layout
        expect "trial $n $id: the target starts closed" closed bc_state "$id"
        expect_poll "trial $n $id: no earlier grab remains" True bc_owner_grabs
        expect_poll "trial $n $id: the widget lies in the visible section" shown bc_shown "$id" "bar:$bc_first"
        read -r x y < <(bc_owner_point "$id") || return 1
        [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $start == "$failures" ]] || return 1
        if [[ $pointer_at != "$x $y" ]]; then hover "$x" "$y" || return 1; fi
        expect "trial $n $id: focus the client on the turned output" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
        expect_poll "trial $n $id: the other window has focus" '["smoke.other", "Other window"]' active_window
        expect_poll "trial $n $id: the other client has the keyboard" enter awk '/^keyboard / {last=$2} END {print last}' "$other_log"
        [[ $start == "$failures" ]] || return 1
        bc_owner_click "$id" "$host" summon "$n" "$x" "$y" move 1 0 || return 1
        if [[ $host == window ]]; then
          bc_owner_click "$id" "$host" hide "$n" "$((x + 1))" "$y" move -1 0 || return 1
          if [[ $n == 5 ]]; then break; fi
        else
          click 720 1200 || return 1
          expect_poll "trial $n $id: the outside click dismisses the panel" closed bc_state "$id"
          expect_poll "trial $n $id: the grab is released" True bc_owner_grabs
          [[ $start == "$failures" ]] || return 1
        fi
      done
      expect "$id: ten decisions for ten clicks" 10 log_lines "summon host: toggle ${id/./\\.} (summon|hide|raise|refused|ignored) "
      [[ $start == "$failures" ]] || return 1
    done
    expect "the owner's thirty clicks give thirty press lines" 30 log_lines 'bar: press '
    expect_poll "the thirty presses give thirty clicks" 30 log_lines "bar: clicked plugin=[^ ]+ $bc_motion$"
    [[ $start == "$failures" ]]
  }
  # Hold at the starting point after a drag out and back, or through
  # widget withdrawal. Only the returning press should click.
  bc_owner_hold() { # drag|withdraw X Y
    local key="bar:$bc_first" pid input start="$failures"
    local -a path=()
    if [[ $1 == drag ]]; then path=("$(( $2 + 24 ))" "$3"); fi
    coproc bc_held { pointer_dispatch "$2" "$3" drag "${path[@]}" "$2" "$3" hold; }
    pid="${bc_held_PID:-}" input="${bc_held[1]:-}"
    [[ -n $pid && -n $input ]] || return 1
    if [[ $1 == drag ]]; then
      expect_poll "the Jarvis drag starts" true ipc smoke readInstance "$key" vgs.jarvis frameDragging
      expect_poll "the button resumes its press on return" true ipc smoke readDescendant "$key" vgs.jarvis BarItem pressed
    else
      expect_poll "the Jarvis button received the press" true ipc smoke readDescendant "$key" vgs.jarvis BarItem pressed
      expect "the held press starts no drag" false ipc smoke readInstance "$key" vgs.jarvis frameDragging
      if [[ $start == "$failures" ]]; then
        expect "withdraw Jarvis while pressed" ok ipc shell setPluginPlaced vgs.jarvis false
        expect_poll "Jarvis leaves the bar before release" absent bc_shown vgs.jarvis "$key"
      fi
    fi
    exec {input}>&-
    wait "$pid" || return 1
    pointer_at="$2 $3"
    [[ $start == "$failures" ]]
  }
  # The grab log records a request. The keyboard can still be on a bar.
  # keyboardFocus reads the active item of each backing window, including
  # menu and list windows nested under their anchors (Probe.qml).
  bc_owner_focus_read() {
    ipc smoke keyboardFocus | py_reply 'import json,sys
d=json.load(sys.stdin)
windows=d.get("windows", [])
if d.get("status") != "read" or len(windows) != 1:
    print(d)
else:
    window=windows[0]
    target=sys.argv[1]
    bar=":vgs:bar:" in window and "/popup:" not in window
    panel=window.startswith("SummonPopup:"+target+":") or window.startswith("SummonLayer:vgs:panel:")
    print("ready" if not bar and (target=="popup" or panel) else window)' "$1"
  }
  bc_owner_key() { # ID or popup, then wtype arguments
    local target="$1" start="$failures"
    shift
    expect_poll "$target has the keyboard before $*" ready bc_owner_focus_read "$target"
    [[ $start == "$failures" ]] && type_keys "$@"
  }
  bc_owner_press_checks() {
    local key="bar:$bc_first" x y start="$failures"
    read -r x y < <(bc_owner_point vgs.jarvis) || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return 1
    right_click "$x" "$y" || return 1
    expect_poll "the right click opens the Jarvis menu" true ipc smoke readInstance "$key" vgs.jarvis frameMenuOpen
    bc_owner_key popup -k Escape || return 1
    expect_poll "the Jarvis menu closes" false ipc smoke readInstance "$key" vgs.jarvis frameMenuOpen
    expect_poll "the menu releases its grab" True bc_owner_grabs
    wheel "$x" "$y" 1 || return 1
    middle_click "$x" "$y" || return 1
    expect "right and middle clicks and wheel add no press line" 30 log_lines 'bar: press '
    # Between the left and centre sections of this 3008 px bar.
    click 2200 634 || return 1
    expect_poll "the gap reports one press without a plugin" 1 log_lines 'bar: press plugin=none$'
    expect_poll "the gap reports an empty bar press" 1 log_lines "bar: empty plugin=none reason=empty $bc_motion$"
    [[ $start == "$failures" ]] || return 1
    bc_owner_hold drag "$x" "$y" || return 1
    expect_poll "the Jarvis drag ends" false ipc smoke readInstance "$key" vgs.jarvis frameDragging
    expect "the drag adds one Jarvis press" 11 log_lines 'bar: press plugin=vgs\.jarvis$'
    expect_poll "the returning drag opens Jarvis" drawn ipc smoke windowDrawn window vgs.jarvis
    expect "the returning drag toggles once" 11 log_lines 'summon host: toggle vgs\.jarvis (summon|hide|raise|refused|ignored) '
    expect "the returning drag leaves no missed click" 0 log_lines 'bar: missed plugin=vgs\.jarvis '
    bc_close vgs.jarvis || return 1
    expect_poll "Jarvis closes before withdrawal" closed bc_state vgs.jarvis
    [[ $start == "$failures" ]] || return 1
    bc_owner_hold withdraw "$x" "$y" || return 1
    expect "withdrawal adds one Jarvis press" 12 log_lines 'bar: press plugin=vgs\.jarvis$'
    expect "the gap, drag and withdrawal add three lines" 33 log_lines 'bar: press '
    expect_poll "withdrawal logs the taken press" 1 log_lines "bar: missed plugin=vgs\.jarvis reason=taken $bc_measures"
    expect "withdrawal logs only one missed click" 1 log_lines 'bar: missed plugin=vgs\.jarvis '
    expect "withdrawal never toggles Jarvis" 11 log_lines 'summon host: toggle vgs\.jarvis (summon|hide|raise|refused|ignored) '
    [[ $start == "$failures" ]] && bc_owner_free "after withdrawal"
  }
  # The first leg of an approach comes just before the press. The held
  # case leaves the pointer two pixels inside the bar, where we can read
  # the grab before release. Other paths use the ten-step drag helper.
  bc_hand_motion() { # ID MOTION X Y END_X END_Y
    local key="bar:$bc_first" pid input snapshot
    case "$2" in
      short) click "$3" "$4"; return ;;
      approach) hover "$(($3 - 4))" "$4" && drag "$3" "$4" "$5" "$6"; return ;;
      return)
        pointer_dispatch "$3" "$4" drag "$(($3 + 2))" "$(($4 - 3))" "$5" "$6" || return 1
        pointer_at="$5 $6"
        return ;;
      move) drag "$3" "$4" "$5" "$6"; return ;;
      hold) ;;
      *) return 1 ;;
    esac
    snapshot="$(ipc smoke rememberBarWidgets "$key")" || return 1
    expect "$1 is in the snapshot before the held press" True py_reply 'import json,sys; print(sys.argv[1] in json.load(sys.stdin))' "$1" <<<"$snapshot"
    coproc bc_held { pointer_dispatch "$3" "$4" drag "$5" "$6" hold; }
    pid="${bc_held_PID:-}" input="${bc_held[1]:-}"
    [[ -n $pid && -n $input ]] || return 1
    expect_poll "the hand ends on $1" "$5 $6" bc_owner_cursor
    expect "$1 still holds the press" true ipc smoke readDescendant "$key" "$1" BarItem pressed
    expect "$1 started no drag" false ipc smoke readInstance "$key" "$1" frameDragging
    expect "$1 keeps its widget through the held motion" '[]' ipc smoke barWidgetIdentities
    exec {input}>&-
    wait "$pid" || return 1
    pointer_at="$5 $6"
    expect "$1 keeps its widget through release" '[]' ipc smoke barWidgetIdentities
    expect "release the $1 identity snapshot" ok ipc smoke forgetBarWidgets
  }
  # Fifteen paths in each direction of the toggle. A close alone could
  # be a drag dismissing the panel, so count its decision too.
  bc_owner_hand() {
    local id host x y n path motion dx dy start="$failures" t cpu host_cpu elapsed misses
    local -a paths=(
      'hold 0 12' 'move 0 -12' 'move 0 11' 'move 0 -11'
      'move 6 0' 'move -6 0' 'move 4 5' 'move -4 5' 'move 4 -5' 'move -4 -5'
      'approach 3 0' 'approach 4 2' 'move 0 1' 'return 0 0' 'short 0 0'
    )
    expect "the hand paths cover thirty clicks per icon" 30 printf '%s\n' "$((2 * ${#paths[@]}))"
    for id in vgs.jarvis vgs.tailscale vgs.clock; do
      host=panel
      if [[ $id == vgs.jarvis ]]; then host=window; fi
      expect_poll "$id starts closed" closed bc_state "$id"
      expect_poll "$id is visible" shown bc_shown "$id" "bar:$bc_first"
      read_count misses "$id misses before the hand trials" log_lines "bar: missed plugin=${id/./\\.} " || return 1
      [[ $start == "$failures" ]] || return 1
      n=0
      t="$(now_ms)" cpu="$(cpu_some_us)" host_cpu="$(host_cpu_some_us)"
      for path in "${paths[@]}"; do
        read -r motion dx dy <<<"$path" || return 1
        read -r x y < <(bc_owner_point "$id") || return 1
        [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return 1
        if [[ $id == vgs.jarvis && $motion == hold ]]; then
          hover "$x" "$y" || return 1
          expect_poll "the Jarvis tooltip is open before the moving press" true ipc smoke readDescendant "bar:$bc_first" "$id" Tooltip opened
        fi
        n=$((n + 1))
        bc_owner_click "$id" "$host" summon "$n" "$x" "$y" "$motion" "$dx" "$dy" || return 1
        bc_owner_click "$id" "$host" hide "$n" "$x" "$y" "$motion" "$dx" "$dy" || return 1
        expect_poll "$id releases its grab after each pair" True bc_owner_grabs
        [[ $start == "$failures" ]] || return 1
      done
      expect "$id logs no missed click in the hand trials" "$misses" log_lines "bar: missed plugin=${id/./\\.} "
      elapsed=$(( $(now_ms) - t ))
      printf '  info  hand clicks id=%s count=%d cpu_some_pct=%s %s\n' "$id" "$((2 * n))" \
        "$(cpu_some_pct "$cpu" "$(cpu_some_us)" "$elapsed")" "$(host_notes "$host_cpu" "$elapsed")"
    done
    [[ $start == "$failures" ]]
  }
  # A release on another button in the same widget leaves its first
  # button. A release beyond the widget starts a drag instead. Neither
  # press should open a surface or add a second result.
  bc_owner_miss() { # ID REASON X Y END_X
    local id="$1" reason="$2" presses misses reasons toggles result changed before after start="$failures"
    local press="bar: press plugin=${id/./\\.}$" miss="bar: missed plugin=${id/./\\.} " toggle="summon host: toggle ${id/./\\.} (summon|hide|raise|refused|ignored) "
    read_count presses "$id presses before $reason" log_lines "$press" || return 1
    read_count misses "$id misses before $reason" log_lines "$miss" || return 1
    result="${miss}reason=$reason $bc_measures"
    if [[ $reason == drag ]]; then
      before="$(bc_owner_layout_order)" || return 1
      result="bar: drag plugin=${id/./\\.} changed=(true|false) $bc_measures"
    fi
    read_count reasons "$id $reason results before the press" log_lines "$result" || return 1
    read_count toggles "$id decisions before $reason" log_lines "$toggle" || return 1
    drag "$3" "$4" "$5" "$4" || return 1
    expect_poll "$id logs the $reason press" "$((reasons + 1))" log_lines "$result"
    expect "$id logs one press" "$((presses + 1))" log_lines "$press"
    if [[ $reason == drag ]]; then
      changed=true
      after="$(bc_owner_layout_order)" || return 1
      if [[ $before == "$after" ]]; then changed=false; fi
      expect "$id reports the actual order change" "$((reasons + 1))" log_lines "bar: drag plugin=${id/./\\.} changed=$changed $bc_measures"
      expect "$id logs no missed click for a drag" "$misses" log_lines "$miss"
    else
      expect "$id logs one missed click" "$((misses + 1))" log_lines "$miss"
    fi
    expect "$id stays closed" closed bc_state "$id"
    expect "$id receives no toggle" "$toggles" log_lines "$toggle"
    [[ $start == "$failures" ]]
  }
  bc_owner_layout_order() {
    ipc shell listShellConfig | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["bar"]["layout"], sort_keys=True))'
  }
  bc_owner_misses() {
    local key="bar:$bc_first" x y end
    read -r x y < <(centre_of_labelled "$key" vgs.sysmon BarItem CPU) || return 1
    read -r end _ < <(centre_of_labelled "$key" vgs.sysmon BarItem Memory) || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $end =~ ^[0-9]+$ ]] || return 1
    bc_owner_miss vgs.sysmon left "$x" "$y" "$end" || return 1
    read -r x y end < <(ipc smoke instanceGeometry "$key" vgs.jarvis | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2),int(y+h/2),int(x+w)+2)') || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $end =~ ^[0-9]+$ ]] || return 1
    bc_owner_miss vgs.jarvis drag "$x" "$y" "$end" && bc_owner_free "after a release outside the icon" || return 1
    bc_accounting_controls "bar: clicked .* $bc_motion$" "bar: empty .* $bc_motion$" 'bar: missed .*reason=taken ' 'bar: missed .*reason=left ' 'bar: drag '
  }
  # The rest of VGS-2941: what a press does while a panel, a menu or a list
  # of the bar is open. Hyprland admits no layer to an xdg_popup's grab, so
  # before the bars shared one grab with their popups (PopupGrab.qml) that
  # press closed the popup and reached no icon: 0 of 11 on the owner's
  # layout. No reading waits a fixed time: a click that must not arrive is
  # counted after a later one that must.
  bc_owner_other_keys() { log_lines '^key ' "$other_log"; }
  bc_owner_under_clicks() { log_lines '^button 272 pressed$' "$sandbox/bar-owner-under.log"; }
  bc_owner_focus() { # PID LABEL
    local address
    address="$(toplevel_address "$1")" || return 1
    expect "$2: a window takes the focus" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
  }
  # No grab is left when a window can take the keyboard: Hyprland gives it
  # to no surface outside a grab (v0.57.2 FocusState.cpp rawSurfaceFocus).
  bc_owner_free() { # LABEL
    local keys start="$failures"
    expect_poll "$1: no popup holds a grab" True bc_owner_grabs
    bc_owner_focus "$other_pid" "$1" || return 1
    expect_poll "$1: the other client has the keyboard" enter awk '/^keyboard / {last=$2} END {print last}' "$other_log"
    read_count keys "$1: the other client's keys" bc_owner_other_keys || return 1
    type_keys -k a || return 1
    expect_poll "$1: a key reaches the other client" "$((keys + 2))" bc_owner_other_keys
    [[ $start == "$failures" ]]
  }
  # Nothing open, the pointer off the bars and the other client focused.
  bc_owner_rest() {
    local id
    for id in vgs.tailscale vgs.sound vgs.displays vgs.clock vgs.notifications vgs.jarvis; do bc_close "$id" || return 1; done
    hover 720 1200 || return 1
    expect_poll "no panel is open before the next case" none bc_others ""
    bc_owner_free "before the next case"
  }
  # One click on ID's icon opens it, closes whatever was open and gives it
  # the focus. That last reading is Qt's own: a popup's item reads focused
  # while the bar under it holds the keyboard. So each panel here also
  # answers a key below, by bc_owner_types or bc_owner_escapes.
  bc_owner_to() { # ID LABEL [BAR [HOST]]
    local id="$1" label="$2: one click on $1" host="${4:-panel}" presses x y start="$failures"
    read_count presses "$label: the presses before it" log_lines "bar: press plugin=${id/./\\.}$" || return 1
    read -r x y < <(bc_owner_point "$id" "${3:-bar:$bc_first}") || return 1
    click "$x" "$y" || return 1
    expect_poll "$label reaches the bar" "$((presses + 1))" log_lines "bar: press plugin=${id/./\\.}$"
    [[ $start == "$failures" ]] || return 1
    expect_poll "$label opens it" drawn ipc smoke windowDrawn "$host" "$id"
    expect_poll "$label closes every other surface" none bc_others "$id"
    expect_poll "$label gives it the focus" true ipc smoke windowFocused "$host" "$id"
    [[ $start == "$failures" ]]
  }
  bc_owner_moved() { # ID FOCUSED
    local now
    now="$(ipc smoke focused panel "$1")" || return 1
    if [[ $now == \[* && $now != "$2" ]]; then echo moved; else printf '%s\n' "$now"; fi
  }
  bc_owner_types() { # ID LABEL
    local was
    was="$(ipc smoke focused panel "$1")" && bc_owner_key "$1" -k Tab || return 1
    expect_poll "$2: Tab moves the focus in $1" moved bc_owner_moved "$1" "$was"
  }
  bc_owner_escapes() { # ID LABEL
    bc_owner_key "$1" -k Escape || return 1
    expect_poll "$2: Escape reaches $1 and closes it" closed bc_state "$1"
  }
  bc_owner_menu() { ipc smoke readInstance "bar:$bc_first" "$1" frameMenuOpen; }
  bc_owner_tray() { ipc smoke popupItemGeometry "bar:$bc_first" vgs.tray "" "" MenuItem Open | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
  bc_owner_tray_menu() { # LABEL: Smoke Tray A's menu, its icon's place left in bc_tray_at
    local key="bar:$bc_first" x y start="$failures"
    read -r x y < <(centre_of_labelled "$key" vgs.tray BarItem "Tray icons") && hover "$x" "$y" || return 1
    expect_poll "$1: the tray drawer opens under the pointer" 1 ipc smoke readInstance "$key" vgs.tray revealProgress
    bc_tray_at="$(centre_of_labelled "$key" vgs.tray TrayButton "Smoke Tray A")" && read -r x y <<<"$bc_tray_at" && right_click "$x" "$y" || return 1
    expect_poll "$1: the tray icon's menu opens" drawn bc_owner_tray
    [[ $start == "$failures" ]]
  }
  centre_of_labelled() { # HOST ID TYPE LABEL
    ipc smoke labelledGeometry "$@" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2), int(y+h/2))'
  }
  # The tray arrow toggles the drawer without opening a window. The
  # other client must keep the keyboard even during the click itself.
  bc_owner_keyboard() {
    local key="bar:$bc_first" x y leaves held label start="$failures"
    bc_owner_rest || return 1
    read -r x y < <(centre_of_labelled "$key" vgs.tray BarItem "Tray icons") || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return 1
    hover "$x" "$y" || return 1
    expect_poll "the drawer opens under the pointer" 1 ipc smoke readInstance "$key" vgs.tray revealProgress
    read_count leaves "keyboard leaves before the tray clicks" log_lines '^keyboard leave$' "$other_log" || return 1
    # Opening the drawer shifts the arrow. Aim at its current centre
    # for each click, as bc_gesture does for a moving press.
    for held in true false; do
      read -r x y < <(centre_of_labelled "$key" vgs.tray BarItem "Tray icons") || return 1
      [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return 1
      click "$x" "$y" || return 1
      label="the first click holds the tray open"
      if [[ $held == false ]]; then label="the second click releases the drawer"; fi
      expect_poll "$label" "$held" ipc smoke readInstance "$key" vgs.tray held
    done
    expect "the other client never lost the keyboard" "$leaves" log_lines '^keyboard leave$' "$other_log"
    expect "the other client still has focus" '["smoke.other", "Other window"]' active_window
    [[ $start == "$failures" ]]
  }
  bc_owner_pairs() {
    local n a b label
    # Displays draws no icon until a display is assigned to its output, as
    # in rows/displays.sh.
    bc_assignments="$home/.local/state/vgshell/plugins/vgs.displays/assignments.json"
    [[ ! -e $bc_assignments ]] || { fail "a display is already assigned"; return 1; }
    n="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print([o["identifier"] for o in json.load(sys.stdin) if o["name"] == sys.argv[1]][0])' "$bc_first")" || return 1
    bc_assigned=true
    expect "the XDR is put on the first output" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$n\"}"
    for label in "vgs.tailscale vgs.sound" "vgs.sound vgs.displays"; do
      read -r a b <<<"$label"
      expect_poll "$a shows in the first bar" shown bc_shown "$a" "bar:$bc_first"
      expect_poll "$b shows in the first bar" shown bc_shown "$b" "bar:$bc_first"
      bc_owner_rest && bc_owner_to "$a" "$a from nothing" || return 1
      for n in {1..5}; do
        bc_owner_to "$b" "$a to $b, click $((2 * n - 1)) of 10" || return 1
        bc_owner_to "$a" "$b to $a, click $((2 * n)) of 10" || return 1
        bc_owner_types "$a" "after click $((2 * n)) of 10" || return 1
      done
      bc_owner_to "$b" "$a to $b for a key" && bc_owner_escapes "$b" "after $a" && bc_owner_to "$a" "$a after $b's Escape" || return 1
    done
    expect "an icon shows no tooltip over its open panel" '""' ipc smoke readDescendant "bar:$bc_first" vgs.sound Tooltip text
  }
  bc_owner_menus() {
    local x y
    # A menu that takes no key still opens and closes by clicks, so each of
    # the two menus first answers Escape: from nothing and over a panel.
    bc_owner_rest && read -r x y < <(bc_owner_point vgs.clock) || return 1
    right_click "$x" "$y" || return 1
    expect_poll "a right click opens Clock's menu from nothing" true bc_owner_menu vgs.clock
    bc_owner_key popup -k Escape || return 1
    expect_poll "Escape reaches Clock's menu and closes it" false bc_owner_menu vgs.clock
    bc_owner_to vgs.tailscale "for Clock's menu" && right_click "$x" "$y" || return 1
    expect_poll "a right click opens Clock's menu over a panel" true bc_owner_menu vgs.clock
    expect_poll "Clock's menu closed the panel" none bc_others ""
    bc_owner_key popup -k Escape || return 1
    expect_poll "Escape reaches the menu that replaced a panel" false bc_owner_menu vgs.clock
    bc_owner_rest && right_click "$x" "$y" || return 1
    expect_poll "a right click opens Clock's menu" true bc_owner_menu vgs.clock
    bc_owner_to vgs.tailscale "from Clock's menu" || return 1
    expect_poll "Clock's menu is closed" false bc_owner_menu vgs.clock
    bc_owner_escapes vgs.tailscale "from Clock's menu" || return 1
    bc_owner_rest && right_click "$x" "$y" || return 1
    expect_poll "a right click opens Clock's menu again" true bc_owner_menu vgs.clock
    right_click "$x" "$y" || return 1
    expect_poll "a second right click on Clock closes its menu" false bc_owner_menu vgs.clock
    bc_owner_free "after Clock's menu" || return 1
    bc_owner_tray_menu "tray by key" && bc_owner_key popup -k Escape || return 1
    expect_poll "Escape reaches the tray menu and closes it" absent bc_owner_tray
    bc_owner_rest && bc_owner_tray_menu "tray to panel" && bc_owner_to vgs.tailscale "from a tray menu" || return 1
    expect_poll "the tray menu is closed" absent bc_owner_tray
    bc_owner_rest && bc_owner_tray_menu "tray twice" && read -r x y <<<"$bc_tray_at" && right_click "$x" "$y" || return 1
    expect_poll "a second right click on the tray icon closes its menu" absent bc_owner_tray
    bc_owner_free "after the tray menu"
  }
  bc_owner_output_open() { ipc smoke scopedItemRead panel vgs.sound Section Output Select listOpen; }
  bc_owner_list() {
    bc_owner_rest && bc_owner_to vgs.sound "Sound for its list" || return 1
    bc_owner_key vgs.sound -k space || return 1
    expect_poll "Space opens Sound's output list" true bc_owner_output_open
    expect "Sound stays open under its list" open bc_state vgs.sound
    bc_owner_key popup -k Escape || return 1
    expect_poll "Escape closes the list" false bc_owner_output_open
    expect_poll "Sound has the keyboard again" true ipc smoke windowFocused panel vgs.sound
    expect "Sound stays open after its list" open bc_state vgs.sound
    bc_owner_types vgs.sound "after its list" || return 1
    bc_owner_key vgs.sound -M shift -k Tab -m shift -k space || return 1
    expect_poll "Space opens the list again" true bc_owner_output_open
    bc_owner_to vgs.tailscale "over Sound's open list"
  }
  bc_owner_closes() {
    local x y count pid
    bc_owner_rest && bc_owner_to vgs.tailscale "for its own icon" || return 1
    read -r x y <<<"$pointer_at"
    click "$x" "$y" || return 1
    expect_poll "a second click on Tailscale closes it" closed bc_state vgs.tailscale
    bc_owner_free "after its own icon" && bc_owner_to vgs.tailscale "for the empty bar" || return 1
    read_count count "presses on the empty bar" log_lines 'bar: press plugin=none$' || return 1
    click 2200 634 || return 1
    expect_poll "the empty bar takes the press" "$((count + 1))" log_lines 'bar: press plugin=none$'
    expect_poll "a click on the empty bar closes Tailscale and opens nothing" none bc_others ""
    # The compositor hands the closing click to a window it activates with
    # that click, and to no window that is active already. A click after it
    # arrives either way.
    for pid in "$bc_under" "$other_pid"; do
      local kind=active arrives=1
      if [[ $pid == "$other_pid" ]]; then kind=inactive arrives=2; fi
      bc_owner_rest && bc_owner_focus "$pid" "a click on an $kind window" && bc_owner_to vgs.tailscale "for an $kind window" || return 1
      read_count count "clicks in the $kind window" bc_owner_under_clicks || return 1
      click 1800 1900 || return 1
      expect_poll "a click on an $kind window closes Tailscale" closed bc_state vgs.tailscale
      expect_poll "a click on an $kind window leaves no grab" True bc_owner_grabs
      click 1810 1900 || return 1
      expect_poll "of two clicks on an $kind window, the closing one $([[ $arrives == 2 ]] && echo arrives too || echo does not arrive)" "$((count + arrives))" bc_owner_under_clicks
    done
  }
  # The pointer goes from Tailscale's icon along the bar and off it, over
  # the first output's window and beside the panel. Hyprland can give the
  # keyboard to the bar there, so the panel takes it back (PopupGrab.qml
  # barPassed). The shell's line proves it asked. bc_owner_key waits for
  # the compositor's reply.
  bc_owner_past() { # LABEL
    local lists line='popup grab: popups=1 bars=2 top=vgs\.tailscale$'
    bc_owner_to vgs.tailscale "$1" && hover 2200 634 || return 1
    read_count lists "$1: the grab's lines before the pointer leaves the bar" log_lines "$line" || return 1
    hover 1800 1900 || return 1
    expect_poll "$1: the panel is listed alone again" "$((lists + 1))" log_lines "$line"
    bc_owner_escapes vgs.tailscale "$1"
  }
  # The bar gets the keyboard over any window under follow_mouse 1 and
  # mouse_refocus, Hyprland's defaults. The window has the focus already, so
  # one motion is enough. Under this layout's follow_mouse 2 it takes a
  # tiled window below the pointer while a floating one has the focus, or
  # the reverse (v0.57.2 InputManager.cpp mouseMoveUnified).
  bc_owner_leaves() {
    local address status=0 start="$failures"
    bc_owner_rest || return 1
    expect "Hyprland's default pointer focus applies" ok hypr eval 'hl.config({ input = { follow_mouse = 1, mouse_refocus = true } })'
    expect "the keyboard follows the pointer" 1 bc_owner_option input:follow_mouse int
    { bc_owner_focus "$bc_under" "for a pointer that leaves the bar" && bc_owner_past "off the bar under follow_mouse 1"; } || status=1
    expect "the owner's pointer focus returns" ok hypr eval 'hl.config({ input = { follow_mouse = 2, mouse_refocus = false } })'
    expect "the pointer follows independently of keyboard focus again" 2 bc_owner_option input:follow_mouse int
    bc_owner_rest || status=1
    address="$(other_address)" || return 1
    expect "the other window floats" ok hypr dispatch "hl.dsp.window.float({ action = \"enable\", window = \"address:$address\" })"
    expect_poll "one tiled client is left" "1452,660:2984x1640" bc_owner_clients
    { bc_owner_focus "$other_pid" "for a pointer that leaves the bar" && bc_owner_past "off the bar from a floating window"; } || status=1
    expect "the other window tiles" ok hypr dispatch "hl.dsp.window.float({ action = \"disable\", window = \"address:$address\" })"
    expect_poll "the two clients are tiled again" "1452,660:2984x1640 12,40:1416x2508" bc_owner_clients
    [[ $status == 0 && $start == "$failures" ]]
  }
  # A panel in a layer, a window and the other output's bar.
  bc_owner_surfaces() {
    bc_owner_rest && bc_owner_to vgs.clock "Clock for the inbox by key" && bc_owner_to vgs.notifications "from Clock by key" &&
      bc_owner_escapes vgs.notifications "from Clock" &&
      bc_owner_to vgs.clock "Clock for the inbox" && bc_owner_to vgs.notifications "from Clock" &&
      bc_owner_to vgs.clock "from the inbox" && bc_owner_escapes vgs.clock "from the inbox" &&
      bc_owner_to vgs.tailscale "Tailscale for the other bar by key" &&
      bc_owner_to vgs.clock "from the first bar to the other by key" "bar:$bc_second" && bc_owner_escapes vgs.clock "on the other bar" &&
      bc_owner_to vgs.tailscale "Tailscale for the other bar" &&
      bc_owner_to vgs.clock "from the first bar to the other" "bar:$bc_second" &&
      bc_owner_to vgs.tailscale "from the other bar to the first" || return 1
    expect "Jarvis returns to the bar" ok ipc shell setPluginPlaced vgs.jarvis true
    expect_poll "Jarvis shows in the first bar" shown bc_shown vgs.jarvis "bar:$bc_first"
    bc_owner_to vgs.jarvis "from Tailscale to a window" "bar:$bc_first" window
  }
  # Clock is wider than Sudo. With the preview after Sudo, its old centre
  # still lies past Sudo's shifted midpoint. Returning must cancel the
  # preview, even when that midpoint would select the new slot again.
  bc_owner_clock_return() {
    local key="bar:$bc_first" x y beyond _ toggles starts start="$failures"
    bc_owner_rest || return 1
    read -r x y < <(bc_owner_point vgs.clock) || return 1
    read -r beyond _ < <(ipc smoke instanceGeometry "$key" vgs.sudo | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w)+2,int(y+h/2))') || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $beyond =~ ^[0-9]+$ && $beyond -gt $x ]] || return 1
    cp -- "$home/.config/vgshell/shell.json" "$offbar_saved" || return 1
    read_count toggles "Clock toggles before the return" log_lines 'summon host: toggle vgs\.clock (summon|hide|raise|ignored|refused) ' || return 1
    read_count starts "Clock drag captures before the return" log_lines 'capture: end=cancel$' || return 1
    pointer_dispatch "$x" "$y" drag "$beyond" "$y" "$x" "$y" || return 1
    pointer_at="$x $y"
    expect_poll "Clock opens after crossing Sudo and returning" drawn ipc smoke windowDrawn panel vgs.clock
    expect "the return toggles Clock exactly once" "$((toggles + 1))" log_lines 'summon host: toggle vgs\.clock (summon|hide|raise|ignored|refused) '
    expect "the return cancels the preview" "$((starts + 1))" log_lines 'capture: end=cancel$'
    expect "the return leaves the saved order alone" unchanged offbar_unchanged
    expect "the return leaves no preview" absent ipc smoke barDragGeometry "$key"
    bc_owner_escapes vgs.clock "after the return" && bc_owner_free "after the return" || return 1
    [[ $start == "$failures" ]]
  }
  # On an empty workspace Hyprland can release the press at the bar's
  # edge unless the bar already holds it. Move straight down, with no
  # first leg across the bar, past the line that asks about removal.
  bc_owner_workspace() { hypr -j activeworkspace | py_reply 'import json,sys; print(json.load(sys.stdin)["id"])'; }
  # Hold through the platform's 800 ms press-and-hold interval before
  # moving. This pause is part of the gesture. The held pointer can then
  # be moved with hover, as in placement_held_workspaces.
  bc_owner_long_drag() {
    local key="bar:$bc_first" x="$1" y="$2" pid input start="$failures"
    coproc bc_held { pointer_dispatch "$x" "$y" drag "$x" "$y" hold; }
    pid="${bc_held_PID:-}" input="${bc_held[1]:-}"
    [[ -n $pid && -n $input ]] || return 1
    expect_poll "Clock holds the stationary press" true ipc smoke readDescendant "$key" vgs.clock BarItem pressed
    sleep 1
    expect "the stationary hold leaves the bar unfocused" false ipc smoke windowFocused "$key" vgs.clock
    hover "$x" "$((y + 12))" || fail "the held pointer moves down inside Clock"
    expect_poll "the bar holds the pointer before it leaves the edge" true ipc smoke windowFocused "$key" vgs.clock
    expect "Clock keeps the press 12 px down" true ipc smoke readDescendant "$key" vgs.clock BarItem pressed
    expect "the 12 px motion started no preview" false ipc smoke readInstance "$key" vgs.clock frameDragging
    hover "$x" "$((y + 60))" || fail "the held pointer moves below the bar"
    expect_poll "the long hold becomes a drag outside Clock" true ipc smoke readInstance "$key" vgs.clock frameDragging
    exec {input}>&-
    wait "$pid" || return 1
    [[ $start == "$failures" ]]
  }
  bc_owner_vertical() {
    local key="bar:$bc_first" x y toggles gesture start="$failures"
    bc_owner_rest || return 1
    expect "focus the output for the vertical drag" ok hypr dispatch "hl.dsp.focus({ monitor = \"$bc_first\" })"
    expect "switch to an empty workspace" ok hypr dispatch 'hl.dsp.focus({ workspace = "6" })'
    expect_poll "no window holds focus for the vertical drag" '[]' active_window
    expect_poll "the first output shows the empty workspace" 6 bc_owner_workspace
    read -r x y < <(bc_owner_point vgs.clock) || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $start == "$failures" ]] || return 1
    read_count toggles "Clock toggles before the vertical drag" log_lines 'summon host: toggle vgs\.clock (summon|hide|raise|ignored|refused) ' || return 1
    for gesture in direct held; do
      if [[ $gesture == direct ]]; then
        drag "$x" "$y" "$x" "$((y + 60))" || return 1
      else
        bc_owner_long_drag "$x" "$y" || return 1
      fi
      expect_poll "the $gesture vertical drag asks to remove Clock" true ipc smoke readInstance "$key" vgs.clock frameDialogOpen
      expect "the $gesture vertical drag never toggles Clock" "$toggles" log_lines 'summon host: toggle vgs\.clock (summon|hide|raise|ignored|refused) '
      type_keys -k Escape || return 1
      expect_poll "Escape closes the $gesture vertical drag question" false ipc smoke readInstance "$key" vgs.clock frameDialogOpen
      expect_poll "the empty workspace's bar gives back the keyboard" false ipc smoke windowFocused "$key" vgs.clock
    done
    bc_owner_focus "$bc_under" "after the vertical drag" && bc_owner_free "after the vertical drag" || return 1
    [[ $start == "$failures" ]]
  }
  # A drag's own grab ends the one the bars share with an open panel, and
  # under this layout's follow_mouse 2 Hyprland then releases the held
  # button (v0.57.2 SeatManager.cpp setGrab, InputManager.cpp
  # refocusLastWindow). So the first drag only closes the panel, and the
  # next one drags (D159). That release drops Clock where the pointer is by
  # then, so the first drag stays on the bar with the button held until its
  # end is read, and it goes left, where the first widget of the centre
  # section keeps its place.
  bc_owner_drag() {
    local x y leg presses ends pid input key="bar:$bc_first" start="$failures"
    bc_owner_rest && bc_owner_to vgs.tailscale "for a drag of Clock" || return 1
    read -r x y leg < <(ipc smoke instanceGeometry "$key" vgs.clock | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2),int(y+h/2),int(w/2)+2)') || return 1
    [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $leg =~ ^[0-9]+$ ]] || return 1
    offbar_saved="$sandbox/bar-owner-saved.json"
    cp -- "$home/.config/vgshell/shell.json" "$offbar_saved" || return 1
    read_count presses "Clock presses before the drags" log_lines 'bar: press plugin=vgs\.clock$' || return 1
    read_count ends "the bars' ended grabs before the drags" log_lines 'popup grab: cleared ' || return 1
    coproc bc_held { pointer_dispatch "$x" "$y" drag "$((x - leg))" "$y" hold; }
    pid="${bc_held_PID:-}" input="${bc_held[1]:-}"
    [[ -n $pid && -n $input ]] || return 1
    expect_poll "the drag over an open panel presses Clock" "$((presses + 1))" log_lines 'bar: press plugin=vgs\.clock$'
    expect_poll "the drag over an open panel starts and ends the bars' grab" "$((ends + 1))" log_lines 'popup grab: cleared '
    expect_poll "the drag over an open panel closes Tailscale" closed bc_state vgs.tailscale
    expect_poll "the drag over an open panel is over with the button held" false ipc smoke readInstance "$key" vgs.clock frameDragging
    exec {input}>&-
    wait "$pid" || return 1
    pointer_at="$((x - leg)) $y"
    expect "the drag over an open panel opens no surface" none bc_others ""
    expect "the drag over an open panel asks nothing" false ipc smoke readInstance "$key" vgs.clock frameDialogOpen
    expect "the drag over an open panel leaves the bar's order" unchanged offbar_unchanged
    bc_owner_free "after the drag over an open panel" || return 1
    pointer_dispatch "$x" "$y" drag "$((x + leg))" "$y" "$x" 1500 || return 1
    pointer_at="$x 1500"
    expect_poll "the next drag presses Clock" "$((presses + 2))" log_lines 'bar: press plugin=vgs\.clock$'
    expect_poll "the next drag off the bar asks to remove Clock" true ipc smoke readInstance "$key" vgs.clock frameDialogOpen
    type_keys -k Escape || return 1
    expect_poll "Escape closes the question" false ipc smoke readInstance "$key" vgs.clock frameDialogOpen
    bc_owner_free "after the next drag" || return 1
    [[ $start == "$failures" ]]
  }
  # The grab waits for a held button's release before it ends. Another
  # client's lock ends it first and takes that release, so the grab must not
  # wait for it, nor a later panel's grab. The press holds the empty bar,
  # which closes the panel and has no click for Hyprland's release to finish;
  # an icon can open its panel again (D159). The grab also ends by itself,
  # with no `cleared` line, once the bars were alone in it for the platform's
  # press-and-hold interval: 800 ms (qtbase v6.12.1 QPlatformTheme::
  # defaultThemeHint). So the lock client waits on a pipe before the press,
  # and its cue follows the line that says the bars are alone.
  bc_owner_lock() { # empty|drag
    local presses alone ends pid input cue locker log="$sandbox/bar-owner-lock-$1.log" gate="$sandbox/bar-owner-lock-$1.cue"
    local x=2200 y=634 end=2200 key="bar:$bc_first" start="$failures"
    bc_owner_rest || return 1
    if [[ $1 == empty ]]; then
      bc_owner_to vgs.tailscale "for the lock" || return 1
      read_count presses "presses on the empty bar before the lock" log_lines 'bar: press plugin=none$' || return 1
      read_count alone "the grabs of the bars alone before the lock" log_lines 'popup grab: popups=0 ' || return 1
      read_count ends "the ended grabs of the bars alone before the lock" log_lines 'popup grab: cleared popups=0$' || return 1
    else
      read -r x y end < <(ipc smoke instanceGeometry "$key" vgs.clock | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2),int(y+h/2),int(x+w)+2)') || return 1
      [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ && $end =~ ^[0-9]+$ ]] || return 1
      read_count ends "taken Clock presses before the lock" log_lines "bar: missed plugin=vgs\.clock reason=taken $bc_measures" || return 1
      cp -- "$home/.config/vgshell/shell.json" "$offbar_saved" || return 1
    fi
    # Open for both ends, so neither side waits for the other to open it.
    mkfifo -- "$gate" && exec {cue}<>"$gate" || return 1
    spawn_display "$log" "${shell_env[@]}" -- "$BASH" -c 'echo waiting; read -r _ <"$1" && exec "$2"' _ "$gate" "$sandbox/lock-client" || return 1
    locker="$spawn_pid"
    expect_poll "another client waits to lock the session" 1 log_lines '^waiting$' "$log"
    coproc bc_held { pointer_dispatch "$x" "$y" drag "$end" "$y" hold; }
    pid="${bc_held_PID:-}" input="${bc_held[1]:-}"
    [[ -n $pid && -n $input ]] || return 1
    if [[ $1 == empty ]]; then
      expect_poll "the held press closes Tailscale and leaves the bars in the grab" "$((alone + 1))" log_lines 'popup grab: popups=0 '
    else
      expect_poll "Clock has a preview before the lock" true ipc smoke readInstance "$key" vgs.clock frameDragging
    fi
    printf '\n' >&"$cue" || return 1
    exec {cue}>&-
    expect_poll "another client locks the session" 1 log_lines '^locked$' "$log"
    if [[ $1 == empty ]]; then
      expect_poll "the lock ends the grab under the held press" "$((ends + 1))" log_lines 'popup grab: cleared popups=0$'
      expect "the held press is on the empty bar" "$((presses + 1))" log_lines 'bar: press plugin=none$'
    else
      expect_poll "the lock takes the Clock drag" "$((ends + 1))" log_lines "bar: missed plugin=vgs\.clock reason=taken $bc_measures"
      expect_poll "the lock cancels the Clock preview" absent ipc smoke barDragGeometry "$key"
      expect "the lock ends the held drag" false ipc smoke readInstance "$key" vgs.clock frameDragging
    fi
    exec {input}>&-
    wait "$pid" || return 1
    pointer_at="$end $y"
    kill -TERM "$locker" || return 1
    expect_poll "that client unlocks the session" 1 log_lines '^unlocked$' "$log"
    wait "$locker" || return 1
    if [[ $1 == drag ]]; then
      expect "the stolen press leaves the saved order alone" unchanged offbar_unchanged
      expect "the stolen press asks nothing" false ipc smoke readInstance "$key" vgs.clock frameDialogOpen
    fi
    expect_poll "neither the lock nor the release opened anything" none bc_others ""
    bc_owner_free "after the lock" && bc_owner_to vgs.clock "after the lock" || return 1
    bc_owner_key vgs.clock -k Escape || return 1
    expect_poll "Escape closes the panel opened after the lock" closed bc_state vgs.clock
    bc_owner_free "after the panel that followed the lock" && [[ $start == "$failures" ]]
  }
  bc_owner_panels() {
    local status=0
    bc_owner_pairs || status=1
    bc_owner_menus || status=1
    bc_owner_list || status=1
    bc_owner_closes || status=1
    bc_owner_leaves || status=1
    bc_owner_surfaces || status=1
    bc_owner_drag || status=1
    bc_owner_clock_return || status=1
    bc_owner_vertical || status=1
    bc_owner_keyboard || status=1
    build_helper lock-client lock-client "$repo/scripts/smoke/lock/lock-client.c" "$repo/scripts/smoke/lock/ext-session-lock-v1.xml"
    bc_owner_lock empty || status=1
    bc_owner_lock drag || status=1
    bc_owner_rest || status=1
    return "$status"
  }
  bc_owner_setup() {
    local turned="hl.monitor({ output = \"$bc_second\", mode = \"5120x2880@60\", position = \"0x0\", scale = 2, transform = 1 })"
    local first_rule start="$failures"
    first_rule="$(monitor_rule "$bc_first" 6016x3384 2 "" 1440x620)" || return 1
    printf '%s\n' "$first_rule" "$turned" >>"$home/.config/hypr/hyprland.lua" || return 1
    cat >>"$home/.config/hypr/hyprland.lua" <<'LUA' || return 1
hl.config({
  input = { follow_mouse = 2, mouse_refocus = false, follow_mouse_threshold = 0, focus_on_close = 0, off_window_axis_events = 1, left_handed = false },
  misc = { mouse_move_focuses_monitor = false, focus_on_activate = false },
  binds = { pass_mouse_when_bound = false },
  general = { resize_on_border = true, extend_border_grab_area = 20, hover_icon_on_border = true, border_size = 2, gaps_in = 5, gaps_out = 10 },
  cursor = { no_hardware_cursors = 1, warp_on_change_workspace = 0, no_warps = true, warp_back_after_non_mouse_input = false }
})
LUA
    create_output "$bc_second" 5120x2880 || return 1
    bc_output_owned=true
    expect "the owner configuration reloads" '[]' hypr_reload_errors
    expect "the turned output takes its own rule" ok hypr eval "$turned"
    user_config_write python3 - "$fresh_settled" <<'PY' || return 1
import json,sys
cfg=json.load(open(sys.argv[1]))
sections={"left":"workspaces tray agent-warden google-drive local-sync ai-usage",
          "center":"clock sudo power",
          "right":"sysmon traffic keyboard jarvis voice displays vpn tailscale bluetooth sound updates remote-desktop notifications"}
cfg["bar"]={"id":"vgs.bar","layout":{side:[{"id":"vgs."+name} for name in ids.split()] for side,ids in sections.items()}}
cfg["appearance"]={"windowAnimations":True,"windowGlow":True,"interfaceFont":"Noto Sans","controlRadius":0}
print(json.dumps(cfg))
PY
    hypr_question=published start_shell "$sandbox/tree-bar-client-drags" "$sandbox/bar-owner.log" || return 1
    expect_poll "the owner has no startup notice" 0 layer_count vgs:notice
    expect_poll "both owner bars map" 2 bar_count
    expect_poll "the owner's two bars and their positions" "$bc_layout" bc_owner_layout
    expect_poll "both bars span their scaled outputs" "3008x28@1440,620 1440x28@0,0" bc_owner_bars
    expect "the pointer follows independently of keyboard focus" 2 bc_owner_option input:follow_mouse int
    expect "the cursor stays where the pointer left it" True bc_owner_option cursor:no_warps bool
    expect "the window border takes resize presses" True bc_owner_option general:resize_on_border bool
    [[ $start == "$failures" ]] || return 1
    hover 720 1200 || return 1
    expect "focus the turned output" ok hypr dispatch "hl.dsp.focus({ monitor = \"$bc_second\" })"
    open_other "$sandbox/bar-owner-other.log" || return 1
    expect "focus the first output" ok hypr dispatch "hl.dsp.focus({ monitor = \"$bc_first\" })"
    open_toplevel "$sandbox/bar-owner-under.log" smoke.under under || return 1
    bc_under="$toplevel_pid"
    [[ $start == "$failures" ]]
  }
  bc_owner_option() { hypr -j getoption "$1" | py_reply 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1],"absent"))' "$2"; }
  bc_owner_restore() {
    local status=0
    if [[ -n $bc_under ]]; then close_toplevel "$bc_under" "the first client exits" || status=1; fi
    if [[ -n $other_pid ]]; then close_other "the turned client exits" || status=1; fi
    if [[ -n $shell_pid ]]; then stop_shell || status=1; fi
    if [[ $bc_assigned == true ]]; then rm -f -- "${bc_assignments:?}" || status=1; fi
    hypr_lua_restore bar-owner || status=1
    if [[ $bc_output_owned == true ]]; then create_output_remove "$bc_second" || status=1; fi
    resume_run_base "the owner's layout ends"
    smoke_row_abandon=(fresh_abandon)
    user_config_restore "$fresh_settled" || status=1
    return "$status"
  }
  if open_other "$sandbox/bar-offbar-other.log"; then
    # The click reaches the window, but the notice keeps the keyboard.
    click "$offbar_release_x" "$offbar_far" || fail "the click on the window below the bar failed"
    expect_poll "the notice keeps the keyboard before the repeated drags over a window" true ipc smoke noticeFocused
    expect "the window below the bar lies under the repeated drags' release point" True offbar_window_under
    expect "10 notice-focused drags of the rightmost widget over a window each ask and hold the remove question" '[]' offbar_repeat "$offbar_right" -24 10
    expect "10 notice-focused drags of the launcher over a window each ask and hold the remove question" '[]' offbar_repeat vgs.launcher 24 10
    expect "the repeated drags off the bar write nothing" unchanged offbar_unchanged
    close_other "the window below the bar exits after the repeated drags"
  else
    fail "the window below the bar for the repeated drags maps"
  fi
  # Leave the welcome unanswered for hyprland-consent. Only this disposable
  # host suppresses its mapping, so the native client can own the keyboard.
  stop_shell
  if copy_tree bar-client-drags \
    && python3 -B "$repo/scripts/smoke/mutate.py" bar-client-drags "$sandbox"; then
    hypr_question=published start_shell "$sandbox/tree-bar-client-drags" "$sandbox/bar-client-drags.log" || fail "the notice-free drag shell starts"
    expect_poll "the client-focused phase maps no notice" 0 layer_count vgs:notice
    offbar_key="$(bar_key)" || fail "the notice-free bar is unreadable"
    open_other "$sandbox/bar-client-drags-other.log" || fail "the native client below the notice-free bar maps"
    expect "the native client lies under the far release point" True offbar_window_under
    expect "10 client-focused rightmost drags each ask and hold the remove question" '[]' offbar_repeat "$offbar_right" -24 10 client
    expect "10 client-focused launcher drags each ask and hold the remove question" '[]' offbar_repeat vgs.launcher 24 10 client
    expect "the notice-free repeated drags write nothing" unchanged offbar_unchanged
    close_other "the native client exits after the notice-free drags"
    stop_shell
    bc_first="$(first_name)" || return 1
    bc_second=VGS-BAR-TURNED
    bc_layout='6016x3384@1440,620:0:2:28 5120x2880@0,0:1:2:28'
    bc_under="" bc_output_owned=false bc_assigned=false
    hypr_lua_save bar-owner || return 1
    suspend_run_base "the owner's outputs"
    smoke_row_abandon=(bc_owner_restore)
    if ! bc_owner_setup || ! bc_owner_trials; then fail "the owner's ten clicks per icon did not complete"
    elif ! bc_owner_press_checks; then fail "the owner's extra press checks did not complete"
    elif ! bc_owner_panels; then fail "the owner's clicks from panel to panel did not complete"
    elif ! bc_owner_hand; then fail "the owner's moving clicks did not complete"
    elif ! bc_owner_misses; then fail "the owner's missed click checks did not complete"; fi
    bc_owner_restore || fail "the owner's two-output fixture did not restore"
  else
    fail "the client-focused drag phase could not prepare its copy"
  fi
  if copy_tree bar-early-release \
    && python3 -B "$repo/scripts/smoke/mutate.py" bar-early-release "$sandbox"; then
    hypr_question=published start_shell "$sandbox/tree-bar-early-release" "$sandbox/bar-early-release.log" || fail "the early-release control starts"
    expect_poll "control: the early-release phase maps no notice" 0 layer_count vgs:notice
    offbar_key="$(bar_key)" || fail "the early-release bar is unreadable"
    open_other "$sandbox/bar-early-release-other.log" || fail "control: the native client below the bar maps"
    expect "control: the client lies under the far release point" True offbar_window_under
    offbar_early_release() {
      offbar_repeat vgs.launcher 24 5 client | py_reply 'import json,sys; rows=json.load(sys.stdin); print("detected" if rows and all(":closed" in r for r in rows) else json.dumps(rows))'
    }
    expect "control: the same drag reader detects a question lost after early grab release" detected offbar_early_release
    close_other "control: the native client exits after the early-release drags"
    stop_shell
  else
    fail "the early-release control could not prepare its copy"
  fi
  start_shell "$repo" "$sandbox/bar-after-client-drags.log" || fail "the notice-focused shell returns after the client drags"
  offbar_key="$(bar_key)" || fail "the restored bar is unreadable"
  # A zone that would run into its neighbour clips to the room from its
  # bar edge to the centre, less the gap, and scrolls by whole widgets
  # (Bar.qml's Zone). The owner's layout, split by backend, in the right
  # section with every System Monitor reading on, over the default set,
  # which enables each of them. The sandbox's stand-ins draw narrower than
  # his live widgets, which run into the clock at his 2560 logical pixels,
  # so the row narrows the bar to 1600, where the stand-ins run into it
  # too, with a reserved area at the monitor's own mode. System Monitor and Network Traffic
  # hold One line, the widths the walks below count widgets by; their
  # Stacked default draws narrower.
  zone_right='["vgs.tailscale","vgs.vpn","vgs.network","vgs.bluetooth","vgs.sound","vgs.displays","vgs.keyboard","vgs.settings","vgs.agent-warden","vgs.ai-usage","vgs.capture","vgs.jarvis","vgs.power","vgs.traffic","vgs.updates","vgs.voice","vgs.sysmon"]'
  # zone_plant [N]: the owner's layout in the user file, the first N of
  # his right widgets alone when N is given, the rest off the bar;
  # zone_planted names those placed.
  zone_plant() {
    zone_planted="$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps(r[:int(sys.argv[2])] if sys.argv[2] else r))' "$zone_right" "${1:-}")" || return 1
    python3 - "$home/.config/vgshell/shell.json" "$zone_planted" "$zone_right" "$fresh_want" <<'PYZONE'
import json, os, sys
path, right, owner = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
config = json.load(open(path))
left, center = ["vgs.launcher", "vgs.workspaces", "vgs.tray"], ["vgs.clock"]
# Keep every intentionally omitted widget off the bar when a zone
# control restarts the shell and first presence runs again.
defaults = [ident for ids in json.loads(sys.argv[4]).values() for ident in ids]
rows = config.setdefault("plugins", [])
held = {r["id"] for r in rows}
placed = set(left + center + right)
rows += [{"id": i} for i in dict.fromkeys(owner + defaults) if i not in placed and i not in held]
for pid, values in (("vgs.sysmon", {"cpuTemperature": True, "gpuTemperature": True, "showSwap": True, "showMemory": True, "memoryUnit": "percent", "layout": "One line"}),
                    ("vgs.traffic", {"layout": "One line"})):
    if pid not in right: continue
    row = next((r for r in rows if r["id"] == pid), None)
    if row is None:
        row = {"id": pid}
        rows.append(row)
    row.update(values)
config["bar"] = {"id": "vgs.bar", "layout": {section: [{"id": ident} for ident in ids]
                                             for section, ids in (("left", left), ("center", center), ("right", right))}}
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PYZONE
  }
  # Whether the first bar mounted the planted right section in its order.
  zone_mounted() {
    ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
d=json.load(sys.stdin); want=json.loads(sys.argv[1])
if not isinstance(d,dict): print("absent"); sys.exit()
ids=[e["id"] for s in d["sections"] if s["section"]=="right" for e in s["entries"] if e["present"]]
print([i for i in ids if i in want]==want)' "$zone_planted"
  }
  # The first bar's side zones in one reading: per zone its view in
  # screen coordinates, whether it clips, whether it draws flush with its
  # section as before, which buttons show, the widgets it draws over the
  # centre section or the gap beside it, the widgets whose left edge
  # meets the view's start and whose right edge meets its end, each beside
  # a shown button's fade, the widgets it shows whole and its drawn
  # widgets in order. Evaluate the supplied expression once every zone's
  # scroll has finished drawing.
  zone_read() { # PROGRAM
    local key bar part zones buttons
    key="$(bar_key)" || return 1
    bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" && part="$(ipc smoke barParticipationGeometry "$key")" \
      && zones="$(ipc smoke itemValues "$key" vgs.bar Zone objectName,x,width,clip,inset,scroll,travel,drawnScroll)" \
      && buttons="$(ipc smoke itemValues "$key" vgs.bar BarItem objectName,visible)" || return 1
    py_reply 'import json,sys
part=json.load(sys.stdin)
if not isinstance(part,dict): print("absent"); sys.exit()
try: bar,zones,buttons=(json.loads(a) for a in sys.argv[1:4])
except ValueError: print("absent"); sys.exit()
sections={s["section"]:s for s in part["sections"]}
center=sections["center"]["drop"]; gap=sections["center"]["gap"]
named={b["objectName"]:b["visible"] for b in buttons if b["objectName"].startswith("bar-zone-")}
if not all(abs(min(z["scroll"],z["travel"])-z["drawnScroll"])<0.5 for z in zones):
    print("unsettled"); sys.exit()
d={"centre":[round(center["x"],1),round(center["width"],1)],"gap":gap}
for zone in zones:
    side=zone["objectName"].replace("bar-zone-","")
    x0=bar[0]+zone["x"]; x1=x0+zone["width"]
    start,end=named.get("bar-zone-%s-start" % side),named.get("bar-zone-%s-end" % side)
    # The drop reader names the widgets the section draws; their places
    # come from the section box, so a drop control leaves them true.
    drop=sections[side]["drop"]; drawn_ids={w["locator"]["id"] for w in drop["widgets"]}
    rows=[e for e in sections[side]["entries"] if e["id"] in drawn_ids]
    ids=[e["id"] for e in rows]; spans=[(drop["x"]+e["box"][0],drop["x"]+e["box"][0]+e["box"][2]) for e in rows]
    drawn=[(max(a,x0),min(b,x1)) if zone["clip"] else (a,b) for a,b in spans]
    low,high=center["x"]-gap,center["x"]+center["width"]+gap
    first=x0+(zone["inset"] if start else 0); last=x1-(zone["inset"] if end else 0)
    d[side]={"view":[round(x0,1),round(x1-x0,1)],"clips":zone["clip"],"flush":abs(x0-drop["x"])<=0.5 and abs(x1-x0-drop["width"])<=0.5,
        "start":start,"end":end,"over":[i for i,(a,b) in zip(ids,drawn) if b-a>0.5 and a<high-0.5 and b>low+0.5],
        "starts":[i for i,(a,b) in zip(ids,spans) if abs(a-first)<=1],"ends":[i for i,(a,b) in zip(ids,spans) if abs(b-last)<=1],
        "shown":[i for i,(a,b) in zip(ids,spans) if a>=first-1 and b<=last+1],"range":[round(first,1),round(last,1)],"inset":zone["inset"],"ids":ids,
        "spans":[[round(a,1),round(b-a,1)] for a,b in spans]}
print(eval(sys.argv[4]))' "$bar" "$zones" "$buttons" "$1" <<<"$part"
  }
  # zone_pick PROGRAM: PROGRAM, a Python expression over the reading `d`,
  # printed once every zone's scroll has finished drawing, or `unsettled`
  # when it has not within the bound.
  zone_pick() {
    local reading
    for _ in $(seq 1 50); do
      reading="$(zone_read "$1")" || return 1
      case "$reading" in
        absent|unsettled) ;;
        *) printf '%s\n' "$reading"; return ;;
      esac
      sleep 0.1
    done
    echo unsettled
  }
  # What a check names of SIDE's zone: whether it clips, which buttons
  # show and what it draws over the centre.
  zone_ends() { zone_pick "json.dumps([d['$1'][k] for k in ('clips','start','end','over')])"; }
  zone_shown() { zone_pick "json.dumps(d['$1']['shown'])"; }
  # One step lands a widget's edge at the end it moved toward: the start
  # beside the fade, or the zone's own edge once no button shows there.
  zone_landed() { zone_pick "bool(d['$1']['starts'] if '$2'=='start' else d['$1']['ends'])"; }
  zone_others() { zone_pick "json.dumps([d['centre'], d['left']['view'], d['left']['spans']])"; }
  # zone_button SIDE start|end: the centre of that zone button.
  zone_button() {
    zone_pick "'%d %d' % (d['$1']['view'][0]+(d['$1']['inset']-$zone_fade)/2 if '$2'=='start' else d['$1']['view'][0]+d['$1']['view'][1]-(d['$1']['inset']-$zone_fade)/2, $zone_bar_y)"
  }
  zone_press() { # SIDE start|end
    local x y
    read -r x y < <(zone_button "$1" "$2") && hover "$((x + 1))" "$y" && click "$x" "$y"
  }
  # zone_ever PROGRAM DEPTH: True once PROGRAM reads True within the poll
  # bound, False when it read and never did, `unread` when no read
  # answered. DEPTH is the subshell depth the caller reads it from, as
  # smoke_poll_tries takes it: a positive check passes it, so load cannot
  # fail it within the control bound, and a control asserting False passes
  # one less, keeping the control bound.
  zone_ever() {
    local got read=0
    smoke_poll_tries 200 "$2"
    for _ in $(seq 1 "$smoke_poll_n"); do
      got="$(zone_pick "$1")" || got=""
      [[ $got == True ]] && { echo True; return; }
      [[ $got == False ]] && read=1
      sleep 0.2
    done
    if ((read)); then echo False; else echo unread; fi
  }
  # zone_ever_true DEPTH READER...: as zone_ever, over READER's true and
  # false.
  zone_ever_true() {
    local depth="$1" got read=0
    shift
    smoke_poll_tries 200 "$depth"
    for _ in $(seq 1 "$smoke_poll_n"); do
      got="$("$@")" || got=""
      [[ $got == true ]] && { echo True; return; }
      [[ $got == false ]] && read=1
      sleep 0.2
    done
    if ((read)); then echo False; else echo unread; fi
  }
  # zone_moved SIDE PLACE DEPTH: True once SIDE's first widget stands
  # elsewhere than PLACE, the shell having taken the input.
  zone_moved() { zone_ever "json.dumps(d['$1']['spans'][0]) != '$2'" "$3"; }
  # zone_walk SIDE start|end: that button clicked while it shows, each
  # step read as landing on a widget edge: `walked`, `unmoved=<click>`,
  # `unlanded=<click>`, or `stuck` when it still shows after more clicks
  # than widgets.
  zone_walk() {
    local n place
    for ((n = 1; n <= 20; n++)); do
      place="$(zone_pick "json.dumps(d['$1']['spans'][0])")" || return 1
      zone_press "$1" "$2" || return 1
      [[ $(zone_moved "$1" "$place" 2) == True ]] || { echo "unmoved=$n"; return; }
      [[ $(zone_landed "$1" "$2") == True ]] || { echo "unlanded=$n"; return; }
      [[ $(zone_pick "d['$1']['$2']") == True ]] || { echo walked; return; }
    done
    echo stuck
  }
  # The widget of SIDE under that zone's start button, or `none`.
  zone_under_start() { zone_pick "next((i for i, (a, w) in zip(d['$1']['ids'], d['$1']['spans']) if a <= d['$1']['view'][0] + (d['$1']['inset'] - $zone_fade) / 2 <= a + w), 'none')"; }
  # zone_wheel_walk SIDE [DEPTH]: wheel notches up over SIDE's < button
  # while it shows, each read as moving the zone: `walked over=<ids>`,
  # naming the widgets that lay under the button, or `stuck=<notch>
  # under=<id>` when a notch moved nothing. DEPTH is zone_moved's, 2 for
  # a positive check read through $(); a control expecting the stuck
  # notch passes 1, so it waits the control bound.
  zone_wheel_walk() {
    local n place x y under seen=""
    for ((n = 1; n <= 20; n++)); do
      [[ $(zone_pick "d['$1']['start']") == True ]] || { echo "walked over=${seen#,}"; return; }
      place="$(zone_pick "json.dumps(d['$1']['spans'][0])")" && under="$(zone_under_start "$1")" || return 1
      seen+=",$under"
      read -r x y < <(zone_button "$1" start) || return 1
      hover "$((x + 1))" "$y" && wheel "$x" "$y" -1 || return 1
      [[ $(zone_moved "$1" "$place" "${2:-2}") == True ]] || { echo "stuck=$n under=$under"; return; }
    done
    echo stuck
  }
  # zone_hold_press ID DX DY: a held press on ID's centre moved by DX, DY,
  # its pipes in zone_out and zone_in and its pid in zone_pid.
  zone_hold_press() {
    local box x y line
    nested_input_check "$sandbox/click" || return 1
    box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
    read -r x y < <(py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[0]+b[2]/2), int(b[1]+b[3]/2))' <<<"$box") || return 1
    zone_to="$((x + $2)) $((y + $3))"
    hover "$((x + 1))" "$y" || return 1
    coproc zone_held { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x + $2))" "$((y + $3))" hold; }
    zone_out="${zone_held[0]}" zone_in="${zone_held[1]}" zone_pid="$zone_held_PID"
    read -r -t 10 line <&"$zone_out" && [[ $line == "holding $((x + $2)) $((y + $3))" ]]
  }
  zone_release() {
    local line status=0
    printf '\n' >&"$zone_in" || status=1
    exec {zone_in}>&-
    read -r -t 10 line <&"$zone_out" || status=1
    wait "$zone_pid" || status=1
    exec {zone_out}<&-
    pointer_at="$zone_to"
    return "$status"
  }
  # Focus that moves onto a hidden widget scrolls it into view. The bar
  # holds the keyboard only while a press holds a widget, so a held press
  # on the last widget, moved past its left edge, gives the
  # bar the keyboard, and the first widget, hidden at rest, takes focus.
  zone_focus() { # LABEL WANT
    local first last leg depth=1
    [[ $2 == True ]] || depth=0
    first="$(zone_pick "d['right']['ids'][0]")" && last="$(zone_pick "d['right']['ids'][-1]")" || { fail "$1: the right zone is unreadable"; return; }
    leg="$(zone_pick "int(d['right']['spans'][-1][1]/2)+2")" || return 1
    [[ $leg =~ ^[0-9]+$ ]] || return 1
    zone_hold_press "$last" "$((-leg))" 0 || { fail "$1: the held press on $last"; return; }
    # The drag shows its preview gap once it starts, which the focus must
    # follow.
    [[ $(zone_ever_true 1 ipc smoke readInstance "$(bar_key)" "$last" frameDragging) == True ]] && zone_pick True >/dev/null
    ipc smoke invokeInstanceArgs "$(bar_key)" "$first" forceActiveFocus '{"args":[]}' >/dev/null
    expect_poll "$1: the first widget holds the keyboard" true ipc smoke readInstance "$(bar_key)" "$first" activeFocus
    geometry expect "$1" "$2" zone_ever "'$first' in d['right']['shown']" "$depth"
    type_keys -k Escape || fail "$1: Escape ends the held press"
    zone_release || fail "$1: the held press releases"
  }
  # zone_pair before|past WIDTH: two neighbours the right zone shows whole
  # and the point between them, as `A B X`, past the bar's last third, or
  # left of it yet clear of the centre and of the start button once a
  # preview gap WIDTH wide widens the centre on the way.
  zone_pair() {
    zone_pick "next(('%s %s %d' % (a, b, m) for (a, sa), (b, sb) in zip(zip(d['right']['ids'], d['right']['spans']), zip(d['right']['ids'][1:], d['right']['spans'][1:])) for m in [(sa[0]+sa[1]+sb[0])/2] if a in d['right']['shown'] and b in d['right']['shown'] and (m > 2*$zone_bar_w/3 + 2 if '$1'=='past' else d['centre'][0] + d['centre'][1] + $2 / 2 + 2 * d['gap'] + d['right']['inset'] + 8 < m < 2*$zone_bar_w/3 - 2)), 'none')"
  }
  # zone_drop LABEL ID before|past [control]: a held press on ID, a
  # left-zone widget, moved to the point between two neighbours the right
  # zone shows, left of the bar's last third or past it; the preview gap
  # opens between them, inside the view, and the release writes ID there.
  # A press bound left of the last third crosses the clock, whose preview
  # gap widens the centre, so its point stands clear of the widened
  # centre.
  # A control reads only where the release writes.
  zone_drop() {
    local pair box x w
    box="$(ipc smoke instanceGeometry "$(bar_key)" "$2")" || { fail "$1: $2 has no box"; return; }
    read -r x w < <(py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[0]+b[2]/2), int(b[2]))' <<<"$box")
    pair="$(zone_pair "$3" "$w")" || { fail "$1: the right zone is unreadable"; return; }
    read -r zone_a zone_b zone_x <<<"$pair"
    [[ $zone_x =~ ^[0-9]+$ ]] || { fail "$1: no two shown neighbours $3 the last third: $pair"; return; }
    zone_hold_press "$2" "$((zone_x - x))" 0 || { fail "$1: the held press on $2"; return; }
    [[ -n ${4:-} ]] || geometry expect_poll "$1: the preview gap opens between the two shown neighbours, over nothing" '[true, true, []]' zone_pick "json.dumps([$(zone_gap_open_program "$w"), d['right']['clips'], d['right']['over']])"
    zone_release || fail "$1: the held press releases"
  }
  # The open preview gap: B stands past A's end by the dragged widget's
  # width WIDTH and a bar gap either side of it, and the room between
  # them lies in the part of the zone that shows whole widgets.
  zone_gap_open_program() { # WIDTH
    echo "(lambda s, r: s['$zone_b'][0] - s['$zone_a'][0] - s['$zone_a'][1] >= $1 + 2 * d['gap'] - 1 and s['$zone_a'][0] + s['$zone_a'][1] + d['gap'] >= r[0] - 1 and s['$zone_b'][0] - d['gap'] <= r[1] + 1)(dict(zip(d['right']['ids'], d['right']['spans'])), d['right']['range'])"; }
  # zone_layout ID: ID with its right-section neighbours, or the right
  # section when ID is not in it, among the widgets the right zone draws
  # and ID. The sandbox draws no widget for some layout entries, such as
  # Power, so a drop between two drawn widgets can stand between others in
  # the configuration.
  zone_layout() {
    local drawn
    drawn="$(zone_pick "json.dumps(d['right']['ids'])")" || return 1
    ipc shell listShellConfig | py_reply 'import json,sys; t=sys.argv[1]; drawn=json.loads(sys.argv[2])+[t]; ids=[e["id"] for e in json.load(sys.stdin)["bar"]["layout"]["right"] if e["id"] in drawn]; i=ids.index(t) if t in ids else -1; print(json.dumps(ids[i-1:i+2] if i>0 else ids))' "$1" "$drawn"
  }
  zone_layout_elsewhere() { zone_layout "$1" | py_reply 'import json,sys; got=json.load(sys.stdin); print(got!=json.loads(sys.argv[1]))' "[\"$zone_a\", \"$1\", \"$zone_b\"]"; }
  # The widgets the right zone clips away stand under the clock and draw
  # above it. A right click reaches every frame handler under it, so only
  # the clip keeps it from the hidden widget's menu as well as the
  # clock's. The click lands on the clock where a clipped widget lies.
  zone_clock_click() { # LABEL
    local pick x
    pick="$(zone_pick "next(('%d %s' % ((max(a, d['centre'][0]) + min(a + w, d['centre'][0] + d['centre'][1])) / 2, i) for i, (a, w) in zip(d['right']['ids'], d['right']['spans']) if a + w > d['centre'][0] + 4 and a < d['centre'][0] + d['centre'][1] - 4), 'clear')")" || { fail "$1: the zones are unreadable"; return 1; }
    read -r x zone_under <<<"$pick"
    [[ $x =~ ^[0-9]+$ ]] || { fail "$1: no clipped widget under the clock: $pick"; return 1; }
    hover "$((x + 1))" "$zone_bar_y" && right_click "$x" "$zone_bar_y" || { fail "$1: the right click on the clock failed"; return 1; }
  }
  zone_menus() { echo "[$(ipc smoke readInstance "$(bar_key)" vgs.clock frameMenuOpen), $(ipc smoke readInstance "$(bar_key)" "$zone_under" frameMenuOpen)]"; }
  zone_empty_delivered() {
    ipc smoke barEmptyObservation | py_reply 'import json,sys
try: d=json.load(sys.stdin)
except ValueError: print("unreadable"); sys.exit()
print("delivered" if isinstance(d,dict) and d.get("delivered") is not None else "pending")'
  }
  # The menu assertion needs a native child hit that only its clipping
  # parent excludes. Judge the facts captured in the actual release turn.
  zone_empty_premise() { # SCREEN_X SCREEN_Y WANT_MENU
    py_reply 'import json,sys
try:
    record=json.load(sys.stdin); d=record["delivered"]; errors=[]
    if record["taps"]!=1: errors.append("tap-count")
    if [round(v) for v in d["screen"]]!=[int(sys.argv[1]),int(sys.argv[2])]: errors.append("delivered-point")
    if not d["insideBar"] or not d["windowVisible"]: errors.append("bar")
    drawn=lambda child: child["visible"] and child["width"]>0 and child["height"]>0 and child["contains"]
    sections=d["sections"]; right=next(s for s in sections if s["section"]=="right")
    if not right["parent"]["visible"] or not right["parent"]["clip"] or right["parent"]["contains"]: errors.append("clip-parent")
    if not any(drawn(child) for child in right["children"]): errors.append("clipped-child")
    if any(s["parent"]["contains"] and any(drawn(child) for child in s["children"]) for s in sections): errors.append("drawn-widget")
    if any(drawn(control) for control in d["controls"]): errors.append("scroll-control")
    if d["overWidget"]!=(sys.argv[3]=="False"): errors.append("source-hit")
    print(json.dumps(errors))
except (ValueError,KeyError,TypeError,StopIteration): print("unreadable")' "$@"
  }
  # Choose inside a participating child, outside the side view and both
  # neighbouring sections. A midpoint across the section can hit a gap.
  zone_empty_menu() { # LABEL WANT
    local x observed reading depth=1
    [[ $2 == True ]] || depth=0
    x="$(zone_pick "next((int((low + high) / 2) for a, w in d['right']['spans'] for low, high in [(max(a, d['left']['view'][0] + d['left']['view'][1]), min(a + w, d['centre'][0], d['right']['view'][0]))] if d['right']['clips'] and low < int((low + high) / 2) < high), 'no-clipped-child')")" || { fail "$1: the zones are unreadable"; return; }
    [[ $x =~ ^[0-9]+$ ]] || { fail "$1: no empty bar over clipped widgets: $x"; return; }
    observed="$(ipc smoke barEmptyObserve "$(bar_key)")" || observed=unreadable
    if [[ $observed != observing ]]; then
      fail "$1: the Bar tap observer could not arm: $observed"
      expect "$1: the failed observer ends" ended ipc smoke barEmptyObserveEnd
      expect "$1: the failed observer is inactive" inactive ipc smoke barEmptyObservation
      return
    fi
    if hover "$((x + 1))" "$zone_bar_y" && right_click "$x" "$zone_bar_y"; then
      expect_poll "$1: the existing Bar handler receives the right click" delivered zone_empty_delivered
      reading="$(ipc smoke barEmptyObservation)" || reading=unreadable
    else
      fail "$1: the right click on the empty bar failed"
      reading=unreadable
    fi
    expect "$1: the Bar tap observer ends" ended ipc smoke barEmptyObserveEnd
    expect "$1: the Bar tap observer is inactive" inactive ipc smoke barEmptyObservation
    printf 'bar-empty-observation: want=%s screen=%s,%s facts=%s\n' "$2" "$x" "$zone_bar_y" "$reading"
    geometry expect "$1: the delivered point meets the clipped-child premise" '[]' zone_empty_premise "$x" "$zone_bar_y" "$2" <<<"$reading"
    geometry expect "$1" "$2" zone_ever_true "$depth" ipc smoke readInstance "$(bar_key)" vgs.bar spacerMenuOpen
    # With no menu open, Escape reaches the welcome (bar_welcome_answers).
    if [[ $(ipc smoke readInstance "$(bar_key)" vgs.bar spacerMenuOpen) == true ]]; then
      type_keys -k Escape || fail "$1: Escape closes the menu"
    fi
  }
  # A right click on the shown < button steps the zone, and the widget it
  # covers opens no menu. A step lands a widget beside the fade, so the
  # one before it lies under the button.
  zone_button_right_click() { # LABEL
    local x y
    zone_place="$(zone_pick "json.dumps(d['right']['spans'][0])")" || { fail "$1: the right zone is unreadable"; return 1; }
    hover "$zone_wx" "$zone_wy" && wheel "$zone_wx" "$zone_wy" -1 && [[ $(zone_moved right "$zone_place" 1) == True ]] || { fail "$1: the wheel notch before it moved nothing"; return 1; }
    zone_place="$(zone_pick "json.dumps(d['right']['spans'][0])")" && zone_under="$(zone_under_start right)" || { fail "$1: the right zone is unreadable"; return 1; }
    [[ $zone_under != none ]] || { fail "$1: no widget under the < button"; return 1; }
    read -r x y < <(zone_button right start) || { fail "$1: the < button has no place"; return 1; }
    hover "$((x + 1))" "$y" && right_click "$x" "$y" || { fail "$1: the right click on the < button failed"; return 1; }
  }

  zone_fade="$(ipc smoke themeValue bar.scroll.fade)" || fail "the fade token is unreadable"
  zone_bar_y="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; b=json.load(sys.stdin); print(int(b[1]+b[3]/2))')" || fail "the bar box is unreadable"
  zone_monitor="$(first_name)" || fail "the monitor is unreadable"
  zone_state="$(base_mode_scale "$zone_monitor")" || fail "the monitor's mode is unreadable"
  zone_mode="${zone_state% scale=*}" zone_scale="${zone_state##*scale=}"
  # The first bar's width in logical pixels.
  zone_bar_width() { ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; print(round(json.load(sys.stdin)[2]))'; }
  # zone_width WIDTH: the bar held WIDTH logical pixels wide, zone_bar_w,
  # by a reserved area on the right of the monitor at the monitor's own
  # mode and scale; the pointer helpers keep mapping over the whole
  # output. At 1600 the owner's right section hides seven widgets, which
  # the walks need. At 1700 two neighbours the zone shows stand left of the
  # bar's last third, clear of the centre once a narrow widget's preview
  # gap widens it; the wide workspaces widget drops past the last third,
  # which needs no such room.
  zone_width() {
    local logical="$((${zone_mode%x*} / zone_scale))"
    if ((logical < $1)); then
      fail "the monitor's $logical logical pixels leave no room for a bar $1 wide"
      return 0
    fi
    [[ ${#mode_hold[@]} -eq 0 ]] || release_mode "the nested compositor gives the monitor its own mode back" "$zone_monitor" "$zone_mode" "$zone_scale"
    hold_mode "the nested compositor reserves the monitor's right edge for a bar $1 logical pixels wide" "$zone_monitor" "$zone_mode" "$zone_scale" "$((logical - $1))"
    zone_bar_w="$1"
    expect_poll "the bar reads $1 logical pixels wide" "$1" zone_bar_width
  }
  # The view's middle, where the wheel turns.
  zone_middle() { read -r zone_wx zone_wy < <(zone_pick "'%d %d' % (d['right']['view'][0]+d['right']['view'][1]/2, $zone_bar_y)"); }
  # zone_overflow LABEL: wait until the planted right section runs under
  # the clock, the overflow every clipped-zone check at 1600 reads, for up
  # to zone_overflow_bound_s. Main batch 20261012T161033Z, on a loaded host,
  # read the section short of it past smoke_poll_bound_ms after the mount
  # and after two control restarts, and the zone grew to clip later in
  # the same run. A short section fails LABEL with each drawn widget's
  # width and the planted widgets the section does not draw.
  zone_overflow_bound_s=120
  zone_overflow() { # LABEL
    local got="" end=$((SECONDS + zone_overflow_bound_s))
    while ((SECONDS < end)); do
      got="$(zone_pick "'ready' if d['right']['spans'] and d['right']['spans'][0][0] < d['centre'][0] - 8 else 'short centre=%s start=%s drawn=%s undrawn=%s' % (d['centre'], d['right']['spans'][0][0] if d['right']['spans'] else None, ','.join('%s:%s' % (i, s[1]) for i, s in zip(d['right']['ids'], d['right']['spans'])), ','.join(i for i in $zone_planted if i not in d['right']['ids']))")" && [[ $got == ready ]] && { ok "$1"; return 0; }
      sleep 0.5
    done
    fail "$1: got $got"
  }
  zone_width 1600
  # The fit path: three right widgets fit, draw flush and show no button.
  zone_plant 3
  expect_poll "the bar mounts three of the owner's right widgets" True zone_mounted
  geometry expect_poll "a right zone that fits shows no button and clips nothing" '[false, false, false, []]' zone_ends right
  geometry expect "zones that fit draw flush with their sections, as before" '[true, true]' zone_pick "json.dumps([d['left']['flush'], d['right']['flush']])"
  zone_plant
  expect_poll "the bar mounts the owner's right section" True zone_mounted
  geometry zone_overflow "the owner's right section draws its widgets under the clock"
  geometry expect_poll "at rest the clipped right zone shows its end and its < button alone, over nothing" '[true, true, false, []]' zone_ends right
  geometry expect "the left zone fits and shows no button" '[false, false, false, []]' zone_ends left
  geometry expect "at rest the right zone's last widget meets its edge" True zone_pick "d['right']['ends'] == d['right']['ids'][-1:]"
  zone_rest="$(zone_shown right)" || fail "the resting right zone is unreadable"
  zone_middle
  if zone_button_right_click "a right click on the < button"; then
    geometry expect "a right click on the < button steps the zone" True zone_moved right "$zone_place" 1
    expect "a right click on the < button opens no menu of the widget under it" false ipc smoke readInstance "$(bar_key)" "$zone_under" frameMenuOpen
  fi
  wheel "$zone_wx" "$zone_wy" 20 || fail "the wheel over the right zone failed"
  geometry expect_poll "the zone returns to its end" "$zone_rest" zone_shown right
  # The popups of the bars are one chain, so a second menu closes the first
  # at once, and only the log keeps both (PopupGrab.qml).
  zone_menu_joins() { log_lines 'popup grab: popups=1 .* top=list$'; }
  read_count zone_joins "the menus opened before the right click on the clock" zone_menu_joins || zone_joins=0
  if zone_clock_click "a right click on the clock over clipped widgets"; then
    expect_poll "a right click on the clock over clipped widgets opens the clock's menu alone" '[true, false]' zone_menus
    expect "that right click opens one menu" "$((zone_joins + 1))" zone_menu_joins
    type_keys -k Escape || fail "Escape to the clock's menu failed"
    expect_poll "Escape closes the clock's menu" '[false, false]' zone_menus
  fi
  zone_empty_menu "a right click on the empty bar over clipped widgets opens the add menu" True
  expect_poll "Escape closes the add menu" false ipc smoke readInstance "$(bar_key)" vgs.bar spacerMenuOpen
  zone_beside="$(zone_others)" || fail "the left zone and the centre are unreadable"
  # A wheel notch up steps toward the start and down toward the end; a
  # turn past the end stops there.
  wheel "$zone_wx" "$zone_wy" -1 || fail "the wheel over the right zone failed"
  geometry expect_poll "a wheel notch up lands a widget at the start, beside the fade" True zone_landed right start
  geometry expect "a wheel notch up leaves the end, so > shows too" '[true, true, true, []]' zone_ends right
  geometry expect "scrolled one notch, the right zone moves neither the left zone nor the centre" "$zone_beside" zone_others
  zone_one="$(zone_shown right)" || fail "the wheeled right zone is unreadable"
  expect "a wheel notch up shows a widget before those at rest" True py_reply 'import json,sys; a,b=json.load(sys.stdin),json.loads(sys.argv[1]); print(bool(a) and a[0] not in b)' "$zone_rest" <<<"$zone_one"
  wheel "$zone_wx" "$zone_wy" 3 || fail "the wheel over the right zone failed"
  geometry expect_poll "wheel notches down stop at the end" "$zone_rest" zone_shown right
  # The < button steps exactly as a notch up, then walks to the start a
  # whole widget a click; the > button walks back to the end. Neither
  # moves the left zone or the centre.
  zone_press right start || fail "the < button click failed"
  geometry expect_poll "a < click shows what a wheel notch up showed" "$zone_one" zone_shown right
  geometry expect "the < button walks to the start, a widget edge at each step" walked zone_walk right start
  geometry expect "at the start the first widget meets the zone's edge and > shows alone" '[true, false, true, []]' zone_pick "json.dumps([d['right']['starts'] == d['right']['ids'][:1], d['right']['start'], d['right']['end'], d['right']['over']])"
  geometry expect "scrolled to the start, the right zone moves neither the left zone nor the centre" "$zone_beside" zone_others
  geometry expect "the > button walks to the end, a widget edge at each step" walked zone_walk right end
  geometry expect "the > walk ends at rest" "$zone_rest" zone_shown right
  geometry expect "back at rest the left zone and the centre stand where they stood" "$zone_beside" zone_others
  # A wheel turned over the < button scrolls the zone, though Sound, which
  # takes the wheel itself, passes under the button on the way.
  geometry expect "wheel notches over the < button walk to the start past Sound" True py_reply 'import sys; r=sys.stdin.read().strip(); print(r.startswith("walked over=") and "vgs.sound" in r.split("=",1)[1].split(","))' <<<"$(zone_wheel_walk right)"
  wheel "$zone_wx" "$zone_wy" 20 || fail "the wheel over the right zone failed"
  geometry expect_poll "the zone returns to its end after the wheel walk" "$zone_rest" zone_shown right
  zone_width 1700
  geometry expect_poll "at 1700 the right zone clips and rests at its end" '[true, true, false, []]' zone_ends right
  zone_middle
  # Drops land at the slot under the pointer in what the zone shows: left
  # of the bar's last third, where the thirds alone would pick the centre
  # section, and past it. Each drop shows the widget it lands.
  zone_drop "a drop left of the last third into the clipped right zone" vgs.launcher before
  expect_poll "the drop left of the last third lands the Launcher in the right section between the neighbours under the pointer" "[\"$zone_a\", \"vgs.launcher\", \"$zone_b\"]" zone_layout vgs.launcher
  geometry expect_poll "the dropped Launcher shows and the zone still clips, over nothing" '[true, true, []]' zone_pick "json.dumps(['vgs.launcher' in d['right']['shown'], d['right']['clips'], d['right']['over']])"
  zone_drop "a drop past the last third into the clipped right zone" vgs.workspaces past
  expect_poll "the drop past the last third lands the workspaces between the neighbours under the pointer" "[\"$zone_a\", \"vgs.workspaces\", \"$zone_b\"]" zone_layout vgs.workspaces
  wheel "$zone_wx" "$zone_wy" 20 || fail "the wheel over the right zone failed"
  geometry expect_poll "the zone returns to its end after the drops" '[true, true, false, []]' zone_ends right
  # Last, since the widget keeps its focus for the next time the bar
  # holds the keyboard.
  zone_focus "focus on a hidden widget scrolls it into view" True
  # Controls: each copy drops one rule, and its check reads the fault.
  zone_width 1600
  zone_middle
  zone_control_start() { # NAME
    start_shell "$sandbox/tree-zone-$1" "$sandbox/bar-zone-$1.log" || { fail "the zone control $1 starts"; return 1; }
    # The new bar maps under the resting pointer and loses the first press
    # there, so the pointer leaves it; a control that lost the narrowing
    # would read a bar that needs no zone.
    rest_pointer || fail "control $1: resting the pointer failed"
    expect_poll "control $1: the bar reads $zone_bar_w logical pixels wide" "$zone_bar_w" zone_bar_width
    expect_poll "control $1: the bar mounts the owner's right section" True zone_mounted
    geometry expect_poll "control $1: the right zone shows its < button" True zone_pick "d['right']['start']"
  }
  zone_mutation_control() { # NAME
    stop_shell
    zone_plant
    if ! copy_tree "zone-$1" || ! python3 -B "$repo/scripts/smoke/mutate.py" "zone-$1" "$sandbox"; then
      fail "the zone control $1 could not prepare its copy"
      return 1
    fi
    zone_control_start "$1"
  }
  # The stand-ins draw their widgets a moment after the mount.
  zone_under_clock() {
    geometry zone_overflow "control $1: the owner's right section draws its widgets under the clock"
    geometry expect_poll "control $1: the right section runs under the clock" True zone_pick "d['right']['spans'][0][0] < d['centre'][0] - 8"
  }
  if zone_mutation_control clip; then
    zone_under_clock clip
    geometry expect_poll "control: a zone that does not clip draws over the centre" True zone_pick "bool(d['right']['over'])"
    read_count zone_joins "control clip: the menus opened before the right click" zone_menu_joins || zone_joins=0
    if zone_clock_click "control: a right click on the clock over unclipped widgets"; then
      geometry expect_poll "control: without the clip the hidden widget under the clock opens its menu too" "$((zone_joins + 2))" zone_menu_joins
    fi
  fi
  if zone_mutation_control empty; then
    zone_under_clock empty
    # This shell maps no window, so its welcome holds the keyboard once it
    # maps, and a key the control sends with no menu open answers it. The
    # answer is read live: a shell stopped before its marker writes end
    # leaves no marker for the end of the row to read.
    expect_poll "control empty: the welcome holds the keyboard before the right click" true ipc smoke noticeFocused
    zone_empty_menu "control: a bar that counts clipped widgets as drawn keeps its add menu shut" False
    zone_answered() { ipc shell lent | py_reply 'import json,sys; s=json.load(sys.stdin)["notices"].get("consentState") or {}; print("true" if s.get("phase") not in (None, "asking") or s.get("queued") else "false")'; }
    expect "control empty: the right click and its keys leave the welcome's question unanswered" False zone_ever_true 0 zone_answered
  fi
  if zone_mutation_control buttons; then
    geometry expect_poll "control: a > button shown at the end fails the resting read" '[true, true, true, []]' zone_ends right
  fi
  # The button's bar item takes the right press over its own box, so the
  # control turns the backdrop and the item in it off together.
  if zone_mutation_control backdrop; then
    if zone_button_right_click "control: a right click on a < button that takes no press"; then
      geometry expect "control: the widget under a < button that takes no press opens its menu" True zone_ever_true 1 ipc smoke readInstance "$(bar_key)" "$zone_under" frameMenuOpen
    fi
  fi
  if zone_mutation_control steps; then
    zone_place="$(zone_pick "json.dumps(d['right']['spans'][0])")" || fail "control: the right zone is unreadable"
    zone_press right start || fail "control: the < button click failed"
    geometry expect "control: the < click moves the zone" True zone_moved right "$zone_place" 1
    geometry expect "control: a step by the gap lands no widget edge at the start" False zone_landed right start
  fi
  if zone_mutation_control wheel; then
    wheel "$zone_wx" "$zone_wy" -1 || fail "control: the wheel over the right zone failed"
    geometry expect "control: a zone that takes no wheel never leaves its end" False zone_ever "d['right']['end']" 0
  fi
  if zone_mutation_control button-wheel; then
    geometry expect "control: a < button that lets the wheel through sticks on a widget that takes the wheel" True py_reply 'import sys; r=sys.stdin.read().strip(); print(r.startswith("stuck=") and r.split("under=")[-1] in ("vgs.sound", "vgs.displays"))' <<<"$(zone_wheel_walk right 1)"
  fi
  if zone_mutation_control focus; then
    zone_focus "control: a zone deaf to focus leaves the focused widget hidden" False
  fi
  zone_width 1700
  if zone_mutation_control drop; then
    zone_drop "control: a drop that reads the section's own places" vgs.launcher past control
    geometry expect_poll "control: the drop lands elsewhere than under the pointer" True zone_layout_elsewhere vgs.launcher
  fi
  if zone_mutation_control view; then
    zone_drop "control: a drop that the thirds alone place" vgs.launcher before control
    geometry expect_poll "control: the drop left of the last third leaves the right section" True zone_layout_elsewhere vgs.launcher
  fi
  release_mode "the nested compositor gives the monitor its own mode back" "$zone_monitor" "$zone_mode" "$zone_scale"
  # The write a slow run's idle dim makes, made in every run.
  expect_poll "the fresh profile's displays service sets the XDR to 30 %" ok ipc vgs.displays invoke set '{"id":"hidraw:class/hidraw/hidraw0/device","percent":30}'
  # 400 + 30 % of the XDR's 400..50000, 15280, little-endian after report id 1.
  expect_poll "the fresh profile's set reaches the HID fake" 01b03b00000000 fresh_xdr
  stop_shell
  fresh_stop_tray
  expect "the HID fake's reports return to what the fresh profile found" restored fresh_hid restore "$fresh_history/hid.reports"
  expect "the XDR answers the report it held before the fresh profile" "$fresh_xdr_before" fresh_xdr
  fresh_restore_files
  smoke_row_abandon=()
  start_shell "$repo" "$sandbox/qs-bar-restored.log" || fail "the smoke profile shell starts again"
  expect_widgets "the original placed widget returns after the fresh profile" '["acme.tick","vgs.clock","vgs.workspaces"]'
fi

# Exercise the shipped positive-width Network hide route and a private
# Tick size producer in the same mounted section. All four entries stay
# present; the reader measures boxes and the real drop geometry.
bar_participation_state() {
  python3 - "$bar_participation_profile" "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json,os,sys
config=json.load(open(sys.argv[1])); state=sys.argv[3]
rows=config.setdefault("plugins",[])
for pid,key,value in (("vgs.network","showDisconnected",state!="hidden"),("acme.tick","format",state)):
    row=next((r for r in rows if r["id"]==pid),None)
    if row is None: row={"id":pid}; rows.append(row)
    row[key]=value
with open(sys.argv[2]+".tmp","w") as out: json.dump(config,out)
os.replace(sys.argv[2]+".tmp",sys.argv[2])
PY
}
bar_participation() {
  local snapshot
  snapshot="$(ipc smoke barParticipationGeometry "$(bar_key)")" || return 1
  py_reply 'import json,sys
data=json.load(sys.stdin); state=sys.argv[1]; errors=[]
if not isinstance(data,dict): print("absent"); sys.exit()
if data["shown"]!=(sys.argv[2]=="shown") or data["windowVisible"]!=(sys.argv[2]=="shown"): errors.append("window")
if sys.argv[2]=="hidden": print(json.dumps(errors)); sys.exit()
sections=data.get("sections",[])
center=next((s for s in sections if s["section"]=="center"),None)
if center is None: print("missing-center"); sys.exit()
rows=center["entries"]; ids=[r["id"] for r in rows]
want=["vgs.workspaces","vgs.network","acme.tick","vgs.clock"]
if ids!=want or any(not r["present"] or r["box"] is None for r in rows):
    print("membership"); sys.exit()
by={r["id"]:r for r in rows}; network=by["vgs.network"]; tick=by["acme.tick"]
if network["visible"]!=(state!="hidden") or network["box"][2]<=0 or network["box"][3]<=0: errors.append("producer")
if not tick["visible"] or (tick["box"][2]==0)!=(state=="zero-width") or (tick["box"][3]==0)!=(state=="zero-height"): errors.append("producer")
drawn=[r for r in rows if r["id"]!="vgs.network" or state!="hidden"]
drawn=[r for r in drawn if r["id"]!="acme.tick" or state not in ("zero-width","zero-height")]
gap=center["gap"]; width=sum(r["box"][2] for r in drawn)+(len(drawn)-1)*gap
if abs(center["width"]-width)>0.5: errors.append("width")
x=0
for row in drawn:
    if abs(row["box"][0]-x)>0.5: errors.append("position"); break
    x+=row["box"][2]+gap
drop=center["drop"]
if abs(drop["width"]-width)>0.5 or [w["locator"]["id"] for w in drop["widgets"]]!=[r["id"] for r in drawn]: errors.append("drop")
if sys.argv[3]:
    before=json.load(open(sys.argv[3]))
    if [s["section"] for s in sections]!=[s["section"] for s in before["sections"]]: errors.append("membership")
    else:
        for actual,prior in zip(sections,before["sections"]):
            if abs(actual["width"]-prior["width"])>0.5 or actual["gap"]!=prior["gap"]: errors.append("width")
            if [(r["locator"],r["present"]) for r in actual["entries"]]!=[(r["locator"],r["present"]) for r in prior["entries"]]: errors.append("membership"); continue
            for row,old in zip(actual["entries"],prior["entries"]):
                if row["visible"]!=old["visible"] or any(abs(a-b)>0.5 for a,b in zip(row["box"][2:],old["box"][2:])): errors.append("producer")
                if any(abs(a-b)>0.5 for a,b in zip(row["box"][:2],old["box"][:2])): errors.append("position")
            a,p=actual["drop"],prior["drop"]
            if abs(a["width"]-p["width"])>0.5 or abs(a["x"]-p["x"])>0.5 or a["widgets"]!=p["widgets"]: errors.append("drop")
print(json.dumps(sorted(set(errors))))' "$1" "${2:-shown}" "${3:-}" <<<"$snapshot"
}
bar_participation_fault() {
  bar_participation "$1" | py_reply 'import json,sys; errors=json.load(sys.stdin); print(isinstance(errors,list) and {"width","position","drop"}<=set(errors) and "producer" not in errors and "window" not in errors)'
}
bar_participation_saved="$sandbox/bar-participation-saved.json"
bar_participation_profile="$sandbox/bar-participation-profile.json"
bar_participation_tick="$home/.config/vgshell/plugins/acme.tick/Widget.qml"
cp -- "$home/.config/vgshell/shell.json" "$bar_participation_saved"
cp -- "$bar_participation_tick" "$sandbox/bar-participation-tick.qml"
stop_shell
python3 - "$bar_participation_saved" "$bar_participation_profile" "$bar_participation_tick" <<'PY'
import json,pathlib,sys
config=json.load(open(sys.argv[1])); owned={"vgs.workspaces","vgs.network","acme.tick","vgs.clock"}
for section in config["bar"]["layout"]:
    config["bar"]["layout"][section]=[e for e in config["bar"]["layout"][section] if e["id"] not in owned]
config["bar"]["layout"]["center"]=[{"id":i} for i in ("vgs.workspaces","vgs.network","acme.tick","vgs.clock")]
config["disabledPlugins"]=[i for i in config["disabledPlugins"] if i!="vgs.network"]
with open(sys.argv[2],"w") as out: json.dump(config,out)
path=pathlib.Path(sys.argv[3]); source=path.read_text()
assert source.count("    MouseArea {")==1
source=source.replace("    MouseArea {", """    property bool held: false
    BarItem {
        id: heldButton
        anchors.centerIn: parent
        visible: tick.format === "accounting"
        text: "T"
        // Connect after BarItem's release observer. A sibling Connections
        // can disable the button first, while the press is still tracked.
        onPressAndHold: {
            heldButton.released.connect(() => heldButton.enabled = false);
            tick.held = true;
        }
        onClicked: tick.clicks += 1
    }
    MouseArea {
        enabled: !heldButton.visible""")
for old,new in (("    implicitWidth: 20", "    implicitWidth: format === \"zero-width\" ? 0 : format === \"accounting\" ? 80 : 20"),
                ("    implicitHeight: barSize", "    implicitHeight: format === \"zero-height\" ? 0 : barSize")):
    assert source.count(old)==1
    source=source.replace(old,new)
path.write_text(source)
PY
bar_participation_state shown
start_shell "$repo" "$sandbox/bar-participation.log" || fail "the participation shell starts"
geometry expect_poll "all shown entries occupy their exact width and gaps" '[]' bar_participation shown
bar_participation_snapshot="$(ipc smoke rememberBarWidgets "$(bar_key)")" || fail "participation cannot read mounted objects"
expect "participation remembers every test object" True py_reply 'import json,sys; ids=json.load(sys.stdin); print({"acme.tick","vgs.clock","vgs.workspaces","vgs.network"}<=set(ids) and len(ids)==len(set(ids)))' <<<"$bar_participation_snapshot"
# A custom MouseArea has no BarItem click to observe. Then a held BarItem
# loses eligibility after released, before PointerCursor recovers its click.
click_centre "$(bar_key)" acme.tick || fail "the custom widget receives a press"
expect_poll "the custom click reaches its own handler" 1 ipc smoke readInstance "$(bar_key)" acme.tick clicks
expect_poll "the custom press is unowned" 1 log_lines "bar: unowned plugin=acme\.tick reason=unowned $bc_motion$"
bar_participation_state accounting
expect_poll "the held button replaces the custom control" '"accounting"' ipc smoke readInstance "$(bar_key)" acme.tick format
expect_poll "the button has a gap on either side" 80 ipc smoke readInstance "$(bar_key)" acme.tick width
read -r bc_tick_x bc_tick_y < <(ipc smoke instanceGeometry "$(bar_key)" acme.tick | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2),int(y+h/2))') || return 1
[[ $bc_tick_x =~ ^[0-9]+$ && $bc_tick_y =~ ^[0-9]+$ ]] || return 1
click "$((bc_tick_x - 35))" "$bc_tick_y" || fail "the gap inside the widget receives a press"
expect_poll "a gap inside a widget is unowned" 2 log_lines "bar: unowned plugin=acme\.tick reason=unowned $bc_motion$"
coproc bc_held { pointer_dispatch "$bc_tick_x" "$bc_tick_y" drag "$bc_tick_x" "$bc_tick_y" hold; }
bc_tick_pid="$bc_held_PID" bc_tick_input="${bc_held[1]}"
[[ -n $bc_tick_pid && -n $bc_tick_input ]] || return 1
expect_poll "the button reaches its hold before release" true ipc smoke readInstance "$(bar_key)" acme.tick held
exec {bc_tick_input}>&-
wait "$bc_tick_pid" || fail "the held press releases"
expect_poll "a release without a click is recorded" 1 log_lines "bar: missed plugin=acme\.tick reason=released $bc_measures"
expect "the suppressed release adds no click" 1 ipc smoke readInstance "$(bar_key)" acme.tick clicks
click "$bc_tick_x" "$bc_tick_y" || fail "the disabled button receives a press"
expect_poll "the disabled button is unowned" 1 log_lines "bar: unowned plugin=acme\.tick reason=disabled $bc_motion$"
bc_accounting_controls "bar: unowned .*reason=unowned $bc_motion$" 'bar: missed .*reason=released ' "bar: unowned .*reason=disabled $bc_motion$" || fail "the press accounting controls complete"
bar_participation_state shown
geometry expect_poll "the ordinary tick returns after accounting" '[]' bar_participation shown
for bar_participation_case in hidden zero-width zero-height; do
  bar_participation_state "$bar_participation_case"
  geometry expect_poll "$bar_participation_case leaves no width, neighbour gap or drop target" '[]' bar_participation "$bar_participation_case"
  expect "$bar_participation_case retains every mounted object" '[]' ipc smoke barWidgetIdentities
  bar_participation_state shown
  geometry expect_poll "shown geometry returns after $bar_participation_case" '[]' bar_participation shown
done
bar_participation_before="$sandbox/rows/bar.participation-before.json"
ipc smoke barParticipationGeometry "$(bar_key)" >"$bar_participation_before" || fail "shown participation geometry is unreadable before Hide"
expect "the mapped bar hides through its shipped toggle" ok ipc vgs.bar invoke toggle ''
expect_poll "the hidden bar unmaps its window" '[]' bar_participation shown hidden
expect "the hidden bar keeps its mounted objects" '[]' ipc smoke barWidgetIdentities
expect "the hidden bar reveals through its shipped toggle" ok ipc vgs.bar invoke toggle ''
geometry expect_poll "the revealed bar restores its shown section geometry" '[]' bar_participation shown shown "$bar_participation_before"
expect "the revealed bar keeps its mounted objects" '[]' ipc smoke barWidgetIdentities
expect "participation releases the object snapshot" ok ipc smoke forgetBarWidgets
stop_shell
for bar_participation_case in hidden zero-width zero-height; do
  if copy_tree "bar-participation-$bar_participation_case" \
    && python3 -B "$repo/scripts/smoke/mutate.py" "bar-participation-$bar_participation_case" "$sandbox"; then
    bar_participation_state "$bar_participation_case"
    start_shell "$sandbox/tree-bar-participation-$bar_participation_case" "$sandbox/bar-participation-$bar_participation_case.log" || fail "the participation control starts"
    geometry expect_poll "control: $bar_participation_case fails width, neighbour gaps and drop geometry" True bar_participation_fault "$bar_participation_case"
    stop_shell
  else
    fail "the participation control $bar_participation_case could not prepare its copy"
  fi
done
# A section that stays collapsed after Show must fail the same restoration
# reader as the real toggle, with a shown baseline from this control.
if copy_tree bar-participation-restore \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-participation-restore "$sandbox"; then
  bar_participation_state shown
  start_shell "$sandbox/tree-bar-participation-restore" "$sandbox/bar-participation-restore.log" || fail "the restoration control starts"
  geometry expect_poll "control: the section starts with shown geometry" '[]' bar_participation shown
  ipc smoke barParticipationGeometry "$(bar_key)" >"$bar_participation_before" || fail "the restoration control baseline is unreadable"
  expect "control: Hide reaches the real toggle before restoration" ok ipc vgs.bar invoke toggle ''
  expect_poll "control: the collapsed section window hides" '[]' bar_participation shown hidden
  expect "control: Show reaches the real toggle after collapse" ok ipc vgs.bar invoke toggle ''
  geometry expect_poll "control: a section that stays zero width fails the restoration reader" '["drop", "width"]' bar_participation shown shown "$bar_participation_before"
  stop_shell
else
  fail "the restoration control could not prepare its copy"
fi
# The real Hide route must unmap its window. Retained Item boxes are not
# evidence of a mapped surface; the same typed reader checks both states.
if copy_tree bar-participation-window \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-participation-window "$sandbox"; then
  bar_participation_state shown
  start_shell "$sandbox/tree-bar-participation-window" "$sandbox/bar-participation-window.log" || fail "the hidden-window control starts"
  geometry expect_poll "control: the mapped window starts with shown geometry" '[]' bar_participation shown
  expect "control: Hide reaches the shipped bar toggle" ok ipc vgs.bar invoke toggle ''
  expect_poll "control: the hidden-state reader rejects a window that stays visible" '["window"]' bar_participation shown hidden
  stop_shell
else
  fail "the hidden-window control could not prepare its copy"
fi
cp -- "$sandbox/bar-participation-tick.qml" "$bar_participation_tick"
cp -- "$bar_participation_saved" "$home/.config/vgshell/shell.json.tmp"
mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
start_shell "$repo" "$sandbox/bar-participation-restored.log" || fail "the shell returns after participation controls"
expect_widgets "participation restores the original mounted fixture" '["acme.tick","vgs.clock","vgs.workspaces"]'

# Hide and reveal change only the bar's current visibility, on every
# screen: shell.json keeps its bytes, a bar the saved `hidden` setting hides
# stays hidden after reveal, and a restart ends the hide. A second monitor
# makes every screen two bars. bar_hide_mapped reads the window of each
# bar the core built (the harness's bar_screens) from the shell, which
# follows `shown` in the same event as the call, and the compositor's
# mapped bar layers beside it: `<mapped>/<bars> <layers>`.
bar_hide_mapped() {
  local screens name snapshot mapped=0 bars=0 layers
  screens="$(bar_screens)" || return 1
  for name in $screens; do
    snapshot="$(ipc smoke barParticipationGeometry "bar:$name")" || return 1
    bars=$((bars + 1))
    if [[ $(py_reply 'import json,sys; print(json.load(sys.stdin)["windowVisible"])' <<<"$snapshot") == True ]]; then mapped=$((mapped + 1)); fi
  done
  layers="$(bar_count)" || return 1
  printf '%s/%s %s\n' "$mapped" "$bars" "$layers"
}
bar_hide_json="$home/.config/vgshell/shell.json"
bar_hide_saved="$sandbox/bar-hide-saved.json"
bar_hide_unchanged() { if cmp -s -- "$bar_hide_json" "$bar_hide_saved"; then echo unchanged; else echo changed; fi; }
# A started shell registers its services' IPC functions only after its bars
# present or the service gate's deadline passes.
bar_hide_ipc() { ipc shell lent | py_reply 'import json,sys; print("vgs.bar" in json.load(sys.stdin)["ipcTargets"])'; }
bar_hide_output=SMOKE-BAR-HIDE
bar_hide_screens=$((monitors + 1))
bar_hide_shown="$bar_hide_screens/$bar_hide_screens $bar_hide_screens"
bar_hide_hidden="0/$bar_hide_screens 0"
expect "the nested compositor adds a second screen for hide and reveal" ok create_output "$bar_hide_output"
expect_poll "every screen maps a bar before hide" "$bar_hide_shown" bar_hide_mapped
cp -- "$bar_hide_json" "$bar_hide_saved"
expect "hide answers ok" ok ipc vgs.bar invoke hide ''
expect_poll "hide unmaps the bar on every screen" "$bar_hide_hidden" bar_hide_mapped
expect "hide leaves shell.json byte-identical" unchanged bar_hide_unchanged
expect "reveal answers ok" ok ipc vgs.bar invoke reveal ''
expect_poll "reveal maps the bar on every screen again" "$bar_hide_shown" bar_hide_mapped
expect "reveal leaves shell.json byte-identical" unchanged bar_hide_unchanged
expect "the saved setting hides the bar through toggle" ok ipc vgs.bar invoke toggle ''
expect_poll "the saved setting unmaps the bar on every screen" "$bar_hide_hidden" bar_hide_mapped
cp -- "$bar_hide_json" "$bar_hide_saved"
expect "hide answers ok over the saved setting" ok ipc vgs.bar invoke hide ''
expect "reveal answers ok over the saved setting" ok ipc vgs.bar invoke reveal ''
expect "hide then reveal leaves a bar the saved setting hides hidden" "$bar_hide_hidden" bar_hide_mapped
expect "hide then reveal over the saved setting leaves shell.json byte-identical" unchanged bar_hide_unchanged
expect "toggle shows the bar again" ok ipc vgs.bar invoke toggle ''
expect_poll "the saved setting off maps the bar on every screen" "$bar_hide_shown" bar_hide_mapped
cp -- "$bar_hide_json" "$bar_hide_saved"
expect "a hide in force for the restart answers ok" ok ipc vgs.bar invoke hide ''
expect_poll "the hide before the restart unmaps every bar" "$bar_hide_hidden" bar_hide_mapped
stop_shell
# A hide that writes through configure must fail the byte reader.
if copy_tree bar-hide-configure \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-hide-configure "$sandbox"; then
  ok "the configure-hide control writes through configure in its copy"
  start_shell "$sandbox/tree-bar-hide-configure" "$sandbox/bar-hide-configure.log" || fail "the configure-hide control starts"
  expect_poll "control: the copy maps the bar on every screen" "$bar_hide_shown" bar_hide_mapped
  expect_poll "control: the copy's bar service registers its IPC functions" True bar_hide_ipc
  expect "control: the copy's hide answers ok" ok ipc vgs.bar invoke hide ''
  expect_poll "control: a hide that writes through configure fails the byte reader" changed bar_hide_unchanged
  stop_shell
else
  fail "the configure-hide control could not prepare its copy"
fi
cp -- "$bar_hide_saved" "$bar_hide_json.tmp"
mv -T -- "$bar_hide_json.tmp" "$bar_hide_json"
start_shell "$repo" "$sandbox/bar-hide-restarted.log" || fail "the shell returns after the hide controls"
expect_poll "a restart ends the hide on every screen" "$bar_hide_shown" bar_hide_mapped
expect "the nested compositor removes the second screen" ok hypr output remove "$bar_hide_output"
expect_poll "one bar per monitor after the second screen goes" "$monitors/$monitors $monitors" bar_hide_mapped
# The sink configures each output once, so the second screen's add and
# remove leave the first output in the mode the harness holds, which every
# later pointer dispatch requires (coordinate_mode_check).
if [[ ${#mode_hold[@]} -gt 0 ]]; then
  expect "the held mode stands after the second screen" held held_mode_state
fi

# Row owns a read-only implicitWidth (QQuickImplicitSizeItem, Qt 6.11).
# This disposable control binds its writable width so the bar builds.
# Each placement then lays out the Rows at zero height before restoring
# their height, so the cold transition cannot precede the last core y bind.
# Qt's transition writes y even for an x-only animation and removes that
# bind; forceLayout makes this ordering independent of the first frame.
# https://github.com/qt/qtdeclarative/blob/6.11/src/quick/items/qquickimplicitsizeitem_p.h
# https://github.com/qt/qtdeclarative/blob/6.11/src/quick/items/qquickitemviewtransition.cpp
bar_alignment_misplaced() {
  bar_alignment | py_reply 'import json,sys; rows=json.load(sys.stdin); print(any(s.startswith("clock.label.y=") for s in rows) and any(s.startswith("pill0.y=") for s in rows))'
}
if copy_tree bar-motion-control \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-motion-control "$sandbox"; then
  stop_shell
  start_shell "$sandbox/tree-bar-motion-control" "$sandbox/bar-motion-control.log" || fail "the Row motion control shell starts"
  expect_poll "control: the cold Row builds its bar surface" "$monitors" bar_count
  printf "  cold_control_log=%s\n" "$sandbox/bar-motion-control.log"
  expect_poll "control: the Row motion bar still mounts Clock" 1 ipc smoke pluginInstances "$(bar_key)" vgs.clock
  printf '  cold_control_alignment=%s\n' "$(bar_alignment)"
  geometry expect "control: the alignment reader rejects Row's cold transition writes" True bar_alignment_misplaced
  stop_shell
  start_shell "$repo" "$sandbox/bar-motion-restored.log" || fail "the shell starts after the Row motion control"
  geometry expect_poll "the restored cold bar centers Workspaces and Clock" '[]' bar_alignment
else
  fail "the Row motion control could not prepare its copy"
fi

# Gaps and separators: a right click on the empty bar opens the bar's own
# menu, Manage widgets first, Add separator second and Add space third; the entry lands where a
# widget dragged to the click would drop. Each kind is added in every
# section through the real pointer and keys, read back from the effective
# layout and the drawn boxes, kept across a restart, dragged into another
# section and removed through its frame menu's first entry. The first
# control runs a copy whose core catalogue leaves out the bar's families:
# the entry is written but never drawn, so the drawn reader fails. The
# second runs a copy whose separator line sits at the bar's top in the
# input boundary colour, and the drawn reader names both faults.
spacer_saved="$sandbox/bar-spacer-saved.json"
cp -- "$home/.config/vgshell/shell.json" "$spacer_saved"
spacer_pattern='^vgs\.bar/(gap|separator)-[1-9][0-9]*$'
# The spacer ids of FILE's layout (the effective layout when FILE is
# absent), per section, in order.
spacer_layout() {
  if [[ -n ${1:-} ]]; then cat -- "$1"; else ipc shell listShellConfig; fi | py_reply 'import json,re,sys
l=json.load(sys.stdin).get("bar",{}).get("layout",{})
print(json.dumps({s:[e["id"] for e in l.get(s,[]) if re.match(sys.argv[1],e["id"])] for s in ("left","center","right")}))' "$spacer_pattern"
}
spacer_user() { spacer_layout "$home/.config/vgshell/shell.json"; }
# A point on the empty bar in SECTION: past the end of the left section,
# or before the start of the centre or right one, inside that third.
spacer_point() {
  local key bar sec
  key="$(bar_key)" || return 1
  bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" && sec="$(ipc smoke barSectionGeometry "$key" "$1")" || return 1
  py_reply 'import json,sys
bar=json.loads(sys.argv[1]); sec=json.load(sys.stdin); s=sys.argv[2]; room=8
x=sec[0]+sec[2]+room if s=="left" else sec[0]-room
low,high={"left":(0,1),"center":(1,2),"right":(2,3)}[s]
if not bar[0]+bar[2]*low/3<x<bar[0]+bar[2]*high/3: sys.exit("spacer_point: refused: section=%s crowded" % s)
print("%d %d" % (x,bar[1]+bar[3]/2))' "$bar" "$1" <<<"$sec"
}
spacer_read() { ipc smoke readInstance "$(bar_key)" vgs.bar "$1"; }
spacer_entries() { spacer_read spacerMenuEntries | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
# spacer_add SECTION KIND: the right click and the menu entry for KIND. The
# menu a click opens highlights no entry; the first Down lands on the first.
spacer_add() {
  local x y
  read -r x y < <(spacer_point "$1") && [[ $x =~ ^-?[0-9]+$ && $y =~ ^-?[0-9]+$ ]] || { fail "no empty point in the $1 section"; return 1; }
  hover "$((x + 1))" "$y" && right_click "$x" "$y" || { fail "the right click on the empty $1 bar failed"; return 1; }
  expect_poll "a right click on the empty $1 bar opens the add menu" true spacer_read spacerMenuOpen
  expect "the add menu holds its three entries" 3 spacer_entries
  if [[ $2 == gap ]]; then type_keys -k Down -k Down -k Down -k Return; else type_keys -k Down -k Down -k Return; fi
  expect_poll "choosing Add $2 closes the add menu" false spacer_read spacerMenuOpen
}
# The drawn spacers per section, in x order, and every box that breaks
# its size: a gap `bar.spacer.gap` wide, a separator its line plus
# `bar.spacer.inset` a side, the line `divider.thickness` by
# `bar.spacer.height` (`:line`), centred on the bar within 1 px
# (`:centre`), in `bar.foreground` at 0x33 alpha within 1 (`:colour`),
# each inside its section.
spacer_rendered() {
  local key inventory ids id rows="" section box tokens text
  inventory="$(ipc shell built | py_reply 'import json,re,sys
records=json.load(sys.stdin)
bars=sorted(k for k in records if k.startswith("bar:"))
if not bars: print("absent"); sys.exit()
key=bars[0]
print(key, *(r["id"] for r in records[key] if re.match(sys.argv[1],r["id"])))' "$spacer_pattern")" || return 1
  read -r key ids <<<"$inventory" || return 1
  [[ $key == bar:* ]] || { printf '%s\n' "$inventory"; return 0; }
  if [[ -z $ids ]]; then
    # The first bar built no spacer, so no spacer box or colour exists to read.
    printf '%s\n' '{"drawn":{"left":[],"center":[],"right":[]},"errors":[]}'
    return
  fi
  box="$(ipc smoke instanceGeometry "$key" vgs.bar)" || return 1
  rows+="bar $box"$'\n'
  for section in left center right; do
    box="$(ipc smoke barSectionGeometry "$key" "$section")" || return 1
    rows+="$section $box"$'\n'
  done
  for id in $ids; do
    box="$(ipc smoke itemColours "$key" "$id" BarWidget QQuickRectangle)" || return 1
    rows+="$id:colour $box"$'\n'
    box="$(ipc smoke descendantGeometry "$key" "$id")" || return 1
    rows+="$id $box"$'\n'
  done
  tokens="$(for t in bar.spacer.gap bar.spacer.inset bar.spacer.height divider.thickness; do ipc smoke themeValue "$t" || exit 1; done | paste -sd ' ')" \
    && text="$(ipc smoke themeValue bar.foreground)" || return 1
  py_reply 'import json,sys
gap,inset,height,thick=[float(v) for v in sys.argv[1].split()]
# themeValue writes the Qt form #aarrggbb, itemColours #rrggbbaa.
text=json.loads(sys.argv[2])[3:].lower()
sections={}; drawn={"left":[],"center":[],"right":[]}; errors=[]; bar=None; colours={}
for line in sys.stdin:
    if not line.strip(): continue
    ident,value=line.split(" ",1); value=json.loads(value) if value[:1] in "[{" else None
    if ident=="bar": bar=value; continue
    if ident in drawn: sections[ident]=value; continue
    if ident.endswith(":colour"): colours[ident[:-7]]=value; continue
    if not value: errors.append(ident+":absent"); continue
    box=value[0]["box"]
    home=[s for s,b in sections.items() if b and box[0]>=b[0]-1 and box[0]+box[2]<=b[0]+b[2]+1 and box[2]>0]
    if len(home)!=1: errors.append(ident+":outside-section"); continue
    drawn[home[0]].append((box[0],ident))
    lines=[r for r in value if r["type"] in ("QQuickRectangle","Rectangle") and r.get("visible",True)]
    if "/gap-" in ident:
        if abs(box[2]-gap)>0.5 or lines: errors.append(ident+":gap")
    else:
        want=2*inset+thick
        if abs(box[2]-want)>0.5 or len(lines)!=1: errors.append(ident+":separator"); continue
        l=lines[0]["box"]
        if abs(l[0]-box[0]-inset)>0.5 or abs(l[2]-thick)>0.5 or abs(l[3]-height)>0.5: errors.append(ident+":line")
        if not bar or abs(l[1]+l[3]/2-(bar[1]+bar[3]/2))>1: errors.append(ident+":centre")
        drew=[c for item in colours.get(ident) or [] for c in item]
        if len(drew)!=1 or drew[0][1:7].lower()!=text or abs(int(drew[0][7:9],16)-0x33)>1: errors.append(ident+":colour")
print(json.dumps({"drawn":{s:[i for _,i in sorted(v)] for s,v in drawn.items()},"errors":errors}))' "$tokens" "$text" <<<"$rows"
}
# spacer_faults ID: the kinds of size error the drawn reader finds on ID.
spacer_faults() {
  spacer_rendered | py_reply 'import json,sys; print(json.dumps(sorted(e.split(":")[-1] for e in json.load(sys.stdin)["errors"] if e.rsplit(":",1)[0]==sys.argv[1])))' "$1"
}
# spacer_drawn WANT_LAYOUT_JSON: True when the drawn spacers match WANT
# with no size errors.
spacer_drawn() {
  spacer_rendered | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["drawn"]==json.loads(sys.argv[1]) and not d["errors"])' "$1"
}
# spacer_centre ID: the centre of ID's box on the first bar, and nothing
# when ID has no box: py_reply passes a state word such as `absent`
# through, and a caller's $(( )) on it ends the run under set -u.
spacer_centre() {
  local centre
  centre="$(ipc smoke instanceGeometry "$(bar_key)" "$1" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x+w/2,y+h/2))')" \
    && [[ $centre =~ ^-?[0-9]+\ -?[0-9]+$ ]] || return 1
  printf '%s\n' "$centre"
}
spacer_holds() { spacer_layout | py_reply 'import json,sys; print(any(sys.argv[1] in ids for ids in json.load(sys.stdin).values()))' "$1"; }
spacer_remove() {
  local x y
  read -r x y < <(spacer_centre "$1") || { fail "$1 has no box to right-click"; return 1; }
  hover "$((x + 1))" "$y" && right_click "$x" "$y" || { fail "the right click on $1 failed"; return 1; }
  expect_poll "a right click on $1 opens its frame menu" true ipc smoke readInstance "$(bar_key)" "$1" frameMenuOpen
  type_keys -k Down -k Return
}
spacer_none='{"left": [], "center": [], "right": []}'
expect "the smoke profile starts with no spacer" "$spacer_none" spacer_layout
for spacer_section in left center right; do
  for spacer_kind in separator gap; do spacer_add "$spacer_section" "$spacer_kind" || fail "adding a $spacer_kind to the $spacer_section section failed"; done
done
# Left appends at its end; centre and right insert before their first
# widget, so the later gap stands before the earlier separator.
spacer_added='{"left": ["vgs.bar/separator-1", "vgs.bar/gap-1"], "center": ["vgs.bar/gap-2", "vgs.bar/separator-2"], "right": ["vgs.bar/gap-3", "vgs.bar/separator-3"]}'
expect_poll "each kind lands in each section where it was added" "$spacer_added" spacer_layout
expect "the user file holds the added spacers" "$spacer_added" spacer_user
expect_builtins "every bar registers each spacer once" '["vgs.bar/gap-1","vgs.bar/gap-2","vgs.bar/gap-3","vgs.bar/separator-1","vgs.bar/separator-2","vgs.bar/separator-3"]'
# The drawn order holds the same members; every section draws a spacer,
# within left the spacers end the section, within centre and right they
# start it.
spacer_edges() {
  local key records ids id rows="" box
  key="$(bar_key)" && records="$(ipc shell built)" || return 1
  ids="$(py_reply 'import json,sys; print(" ".join(r["id"] for r in json.load(sys.stdin)[sys.argv[1]] if r["origin"]=="plugin" or r["kind"]=="bar-widget"))' "$key" <<<"$records")" || return 1
  for id in left center right; do rows+="$id $(ipc smoke barSectionGeometry "$key" "$id")"$'\n'; done
  for id in $ids; do
    box="$(ipc smoke instanceGeometry "$key" "$id")" && [[ "$(ipc smoke readInstance "$key" "$id" visible)" == true ]] || continue
    rows+="$id $box"$'\n'
  done
  py_reply 'import json,re,sys
sections={}; order={"left":[],"center":[],"right":[]}
for line in sys.stdin:
    if not line.strip(): continue
    ident,value=line.split(" ",1); box=json.loads(value) if value.startswith("[") else None
    if ident in order: sections[ident]=box; continue
    if box is None or box[2]<=0: continue
    for s,b in sections.items():
        if b and box[0]>=b[0]-1 and box[0]+box[2]<=b[0]+b[2]+1: order[s].append((box[0],ident))
ids={s:[i for _,i in sorted(v)] for s,v in order.items()}
spacer=lambda i: re.match(sys.argv[1],i) is not None
n={s:len([i for i in v if spacer(i)]) for s,v in ids.items()}
print(all(n.values()) and all(spacer(i) for i in ids["left"][len(ids["left"])-n["left"]:]) and all(spacer(i) for s in ("center","right") for i in ids[s][:n[s]]))' "$spacer_pattern" <<<"$rows"
}
geometry expect_poll "the added spacers draw at the drop places with their token sizes" True spacer_drawn "$spacer_added"
geometry expect_poll "left spacers end their section, centre and right ones start theirs" True spacer_edges
stop_shell
start_shell "$repo" "$sandbox/bar-spacer-restart.log" || fail "the shell starts again over the added spacers"
expect_poll "the spacers keep their places across a restart" "$spacer_added" spacer_layout
geometry expect_poll "the restarted bar draws every spacer again" True spacer_drawn "$spacer_added"
# A drag moves each kind into another section as it moves any widget:
# the left separator past the right section's last widget, the centre gap
# to the start of the left section.
spacer_drag() { # ID SECTION end|start
  local x y x2 y2
  read -r x y < <(spacer_centre "$1") || return 1
  read -r x2 y2 < <(ipc smoke barSectionGeometry "$(bar_key)" "$2" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print("%d %d" % (x+w-2 if sys.argv[1]=="end" else x+2, y+h/2))' "$3") || return 1
  hover "$((x + 1))" "$y" && drag "$x" "$y" "$x2" "$y2"
}
spacer_drag vgs.bar/separator-1 right end || fail "the separator drag failed"
spacer_drag vgs.bar/gap-2 left start || fail "the gap drag failed"
spacer_moved='{"left": ["vgs.bar/gap-2", "vgs.bar/gap-1"], "center": ["vgs.bar/separator-2"], "right": ["vgs.bar/gap-3", "vgs.bar/separator-3", "vgs.bar/separator-1"]}'
expect_poll "a drag moves a separator and a gap into other sections" "$spacer_moved" spacer_layout
expect "the user file holds the moved spacers" "$spacer_moved" spacer_user
geometry expect_poll "the moved spacers draw in their new sections" True spacer_drawn "$spacer_moved"
for spacer_id in vgs.bar/separator-1 vgs.bar/gap-2 vgs.bar/separator-2 vgs.bar/gap-1 vgs.bar/separator-3 vgs.bar/gap-3; do
  spacer_remove "$spacer_id" || fail "removing $spacer_id failed"
  expect_poll "the frame menu's first entry removes $spacer_id" False spacer_holds "$spacer_id"
done
expect_poll "removing every spacer leaves none in the layout" "$spacer_none" spacer_layout
expect "the user file holds no spacer" "$spacer_none" spacer_user
expect_builtins "removed spacers release their registrations" '[]'
stop_shell
if copy_tree bar-spacer-control \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-spacer-control "$sandbox"; then
  start_shell "$sandbox/tree-bar-spacer-control" "$sandbox/bar-spacer-control.log" || fail "the spacer control shell starts"
  spacer_add left separator || fail "control: adding a separator failed"
  expect_poll "control: Add separator still writes its entry" '{"left": ["vgs.bar/separator-1"], "center": [], "right": []}' spacer_layout
  # The real bar draws an added entry within the reconcile its write
  # starts; the control's must stay undrawn across the harness's polls.
  spacer_ever_drawn() {
    local reading read=0
    smoke_poll_tries 200
    for _ in $(seq 1 "$smoke_poll_n"); do
      reading="$(spacer_drawn "$1")" || return 1
      [[ $reading != True ]] || { echo True; return; }
      [[ $reading != False ]] || read=1
      sleep 0.2
    done
    if ((read)); then echo False; else echo unread; fi
  }
  geometry expect "control: the drawn reader rejects a separator the catalogue leaves out" False spacer_ever_drawn '{"left": ["vgs.bar/separator-1"], "center": [], "right": []}'
  stop_shell
else
  fail "the spacer control could not prepare its copy"
fi
if copy_tree bar-separator-control \
  && python3 -B "$repo/scripts/smoke/mutate.py" bar-separator-control "$sandbox"; then
  start_shell "$sandbox/tree-bar-separator-control" "$sandbox/bar-separator-control.log" || fail "the separator control shell starts"
  # The first control leaves its separator in the user file.
  [[ "$(spacer_holds vgs.bar/separator-1)" == True ]] || spacer_add left separator || fail "control: adding the separator again failed"
  geometry expect_poll "control: the drawn reader names a separator off the bar's centre and in another colour" '["centre", "colour"]' spacer_faults vgs.bar/separator-1
  stop_shell
else
  fail "the separator control could not prepare its copy"
fi
cp -- "$spacer_saved" "$home/.config/vgshell/shell.json.tmp"
mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
start_shell "$repo" "$sandbox/bar-spacer-restored.log" || fail "the shell returns after the spacer checks"
expect_poll "the restored profile holds no spacer" "$spacer_none" spacer_layout

# A bar item's tooltip link, through the real pointer and the real keys.
# Two row-time copies of the acme.tiplink fixture stand in the bar. Each
# one's item tooltip names acme.idle's Settings tab, the plugin this row
# installed disabled above; the second copy, the control, has no
# onTooltipPageActivated. The pointer rests on the item, crosses the gap
# onto the link's words and stays there past the tooltip's grace, which
# the copy's own timer counts, and a click on the words opens Settings on
# that page and tab. No tooltip takes the keyboard: the welcome this shell
# holds up keeps it while the tooltip is open under the pointer and after
# it closes. Making the bar focusable cannot take the keyboard from the
# Exclusive notice, nor can a Tab reach the bar's tooltip. A real drag of
# the copy out and back keeps the pointer grab (Plugins.dragStart), and
# after the release the welcome holds the keyboard again,
# as it does after a release far below the bar once Escape closes the
# remove question that release opens.
# The notice keeps Exclusive keyboard focus after each drag. A click on a
# client outside its card still reaches that client, but keys stay with the
# notice. The OnDemand copy is the native keyboard check's opposite control.
# The OnDemand copy also proves the opposite tooltip and repeated-drag
# focus readings. With its bar item focused, Tab takes the link and Enter
# opens the same page. A tooltip with no link closes when the pointer
# leaves its item. The control's tooltip draws the link and closes on the
# click, and Settings stays closed.
# These checks stand before the calendar's restarts, so the row ends on a
# fresh shell and leaves the first-start welcome unanswered.
tiplink_saved="$sandbox/bar-tiplink-saved.json"
cp -- "$home/.config/vgshell/shell.json" "$tiplink_saved"
tiplink_call() { ipc smoke invokeInstance "$(bar_key)" "$1" "$2" "${3:-}"; }
tiplink_read() { ipc smoke readInstance "$(bar_key)" "$1" "$2"; }
tiplink_shown() { ipc smoke readInstance window vgs.settings shownPage; }
tiplink_unchanged() { if cmp -s -- "$home/.config/vgshell/shell.json" "$tiplink_saved"; then echo unchanged; else echo changed; fi; }
# tiplink_at ID READER: the centre of the box READER answers, as `X Y`.
tiplink_at() { tiplink_call "$1" "$2" | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+w/2), int(y+h/2))'; }
tiplink_hover() { local x y; read -r x y < <(tiplink_at "$1" "$2") && [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] && hover "$x" "$y"; }
tiplink_click() { local x y; read -r x y < <(tiplink_at "$1" "$2") && [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] && click "$x" "$y"; }
# tiplink_bar_corner: a point on the bar's start edge, clear of both copies
# in its right section.
tiplink_bar_corner() { ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+2+int(sys.argv[1])), int(y+h/2))' "$1"; }
# tiplink_drag ID [far]: a real drag of ID's widget that starts inside the
# bar and releases where it pressed, or with `far` more than one bar height
# below the bar, where the release asks whether to remove the widget
# (Plugins.dragEnd).
tiplink_drag() {
  local x y to_x to_y
  nested_input_check "$sandbox/click" || return 1
  read -r x y < <(tiplink_at "$1" itemGeometry) && [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || return 1
  to_x="$x" to_y="$y"
  if [[ ${2:-} == far ]]; then
    read -r to_x to_y < <(surface_box vgs:bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(sys.argv[1]), int(y + h + h + 8))' "$x") && [[ $to_y =~ ^[0-9]+$ ]] || return 1
  fi
  hover "$((x + 1))" "$y" || return 1
  "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$((x - 24))" "$y" "$to_x" "$to_y" >/dev/null || return 1
  pointer_at="$to_x $to_y"
}
# The key capture's begin count, and `ended` once a capture begun after
# SINCE has ended: a drag begins one with its grab and ends it at the
# release, so a press that started no drag reads `none`.
tiplink_captures() { ipc smoke keyCaptureState | py_reply 'import json,sys; print(json.load(sys.stdin)[0])'; }
tiplink_drag_ended() { ipc smoke keyCaptureState | py_reply 'import json,sys; g,c=json.load(sys.stdin); print("ended" if g > int(sys.argv[1]) and not c else "none")' "$1"; }
# The notice title takes the keyboard without activating an action.
tiplink_notice_click() {
  local layer title x y
  layer="$(surface_box vgs:notice)" && title="$(ipc smoke noticeWindowGeometry title)" || return 1
  read -r x y < <(py_dumps "$layer" "$title" <<'PY'
import json,sys
if any(not a.startswith("[") for a in sys.argv[1:]): print("absent"); sys.exit()
l,t=(json.loads(a) for a in sys.argv[1:])
if any(not isinstance(b,list) or len(b)!=4 for b in (l,t)): print("absent"); sys.exit()
print(int(l[0]+t[0]+t[2]/2), int(l[1]+t[1]+t[3]/2))
PY
  ) && [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] && click "$x" "$y"
}
# Click inside the fixture, outside the notice card, then read native
# pointer and keyboard events. An activewindow alone can hide a layer grab.
tiplink_notice_exclusive() {
  local load
  read -r load _ </proc/loadavg
  printf '  notice_focus_load_avg=%s\n' "$load"
  expect_poll "$1the notice keeps exclusive keyboard mode after the grab" exclusive ipc smoke noticeKeyboardMode
  open_other "$sandbox/bar-notice-other.log" || { fail "$1the fixture window below the notice maps"; return; }
  # The fixture closes whatever the click found: left mapped, its window
  # holds the focus every later row reads.
  tiplink_fixture_click "$1" exclusive
  close_other "$1the fixture below the notice exits after the click"
  tiplink_notice_click || fail "$1the notice title click failed"
  expect_poll "$1the notice holds the keyboard before the next press" true ipc smoke noticeFocused
}
tiplink_fixture_click() { # LABEL MODE: exclusive, or on-demand for the control
  local layer card fixture x y keys enters fixture_presses
  tiplink_notice_click || fail "$1the notice title click before the fixture check failed"
  expect_poll "$1the notice holds the keyboard before the fixture click" true ipc smoke noticeFocused
  layer="$(surface_box vgs:notice)" && card="$(ipc smoke noticeWindowGeometry card)" \
    && fixture="$(hypr -j clients | py_reply 'import json,sys; cs=[c["at"]+c["size"] for c in json.load(sys.stdin) if c["pid"]==int(sys.argv[1]) and c["mapped"]]; print(json.dumps(cs[0]) if len(cs)==1 else "absent")' "$other_pid")" \
    || { fail "$1the notice or fixture geometry is unreadable"; return; }
  read -r x y < <(py_dumps "$layer" "$card" "$fixture" <<'PY'
import json,sys
if any(not a.startswith("[") for a in sys.argv[1:]): print("absent"); sys.exit()
l,c,f=(json.loads(a) for a in sys.argv[1:])
if any(not isinstance(b,list) or len(b)!=4 for b in (l,c,f)): print("absent"); sys.exit()
cx,cy=l[0]+c[0],l[1]+c[1]
points=[(f[0]+8,f[1]+8),(f[0]+f[2]-8,f[1]+f[3]-8)]
point=next(((int(x),int(y)) for x,y in points if not (cx<=x<cx+c[2] and cy<=y<cy+c[3])),None)
print("absent" if point is None else "%d %d" % point)
PY
  ) && [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]] || { fail "$1the fixture has no point outside the notice"; return; }
  enters="$(other_events '^keyboard enter$')" && fixture_presses="$(other_events '^button .* pressed$')" \
    && keys="$(other_events '^key ')" || { fail "$1the fixture input log is unreadable"; return; }
  click "$x" "$y" || fail "$1the fixture click failed"
  expect_poll "$1a click outside the notice card reaches the fixture" "$((fixture_presses + 1))" other_events '^button .* pressed$'
  if [[ $2 == on-demand ]]; then
    expect_poll "$1the on-demand notice gives the clicked fixture the keyboard" "$((enters + 1))" other_events '^keyboard enter$'
  else
    expect_poll "$1the notice keeps actual keyboard focus after the outside click" true ipc smoke noticeFocused
  fi
  type_keys -k F8 || fail "$1typing into the fixture failed"
  if [[ $2 == on-demand ]]; then
    expect_poll "$1the clicked fixture receives the key without Exclusive" "$((keys + 2))" other_events '^key '
    expect_poll "$1the on-demand notice no longer holds the keyboard" false ipc smoke noticeFocused
  else
    expect_poll "$1the notice still holds the keyboard after the native key" true ipc smoke noticeFocused
    expect "$1the clicked fixture receives no keyboard enter while the notice shows" "$enters" other_events '^keyboard enter$'
    expect "$1the clicked fixture receives no key while the notice shows" "$keys" other_events '^key '
  fi
}
# tiplink_press_grab LABEL [far]: after a drag of the copy and its
# release, where the keyboard is, read after the release and again with the
# pointer at rest. With `far` the release asks to remove the copy, whose
# grab object lives until Escape closes the question.
tiplink_press_grab() {
  local since
  since="$(tiplink_captures)" && [[ $since =~ ^[0-9]+$ ]] || { fail "$1the key capture count is unreadable: $since"; return 0; }
  tiplink_drag acme.tiplink "${2:-}" || fail "$1the drag of the copy failed"
  expect_poll "$1the drag of the copy began its grab and ended it" ended tiplink_drag_ended "$since"
  if [[ ${2:-} == far ]]; then
    expect_poll "$1the far release asks to remove the copy" true tiplink_read acme.tiplink frameDialogOpen
    # With no question open, Escape reaches the welcome (bar_welcome_answers).
    if [[ $(tiplink_read acme.tiplink frameDialogOpen) == true ]]; then
      type_keys -k Escape || fail "$1Escape on the remove question failed"
    fi
    expect_poll "$1Escape closes the remove question" false tiplink_read acme.tiplink frameDialogOpen
  fi
  expect_poll "$1after a widget's press grab ends the notice holds the keyboard" true ipc smoke noticeFocused
  rest_pointer || fail "$1resting the pointer after the drag failed"
  expect_poll "$1the tooltip is closed after the drag" false tiplink_read acme.tiplink tooltipOpen
  # A keyboard the welcome took before the bar gave it up left again within
  # a frame or two, so the first reading alone can pass over that loss.
  expect_poll "$1with the pointer at rest the notice still holds the keyboard" true ipc smoke noticeFocused
}
tiplink_hide_settings() { # LABEL
  expect "Settings is hidden after $1" ok ipc shell hide window vgs.settings
  expect_poll "the Settings window is gone after $1" 0 window_count Plugins
}
expect "the page the tooltip names is a plugin the row installed" True plugin_known acme.idle
install_plugin_copy acme.tiplink acme.tiplink "Tip link"
install_plugin_copy acme.tiplink acme.tiplink-control "Tip link control"
if python3 - "$home/.config/vgshell/plugins/acme.tiplink-control/Widget.qml" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
line = "        onTooltipPageActivated: (page, tab) => root.opened = root.frame.openPage(page, tab)\n"
assert text.count(line) == 1, "the control's handler must occur once"
path.write_text(text.replace(line, ""))
PY
then
  rescan "rescan after installing the tooltip link fixtures answers ok"
  expect_poll "the tooltip link widget is built in the bar" True record_exists acme.tiplink
  expect_poll "the control's widget is built in the bar" True record_exists acme.tiplink-control
  rest_pointer || fail "resting the pointer before the tooltip rows failed"

  expect_poll "the welcome holds the keyboard before the tooltip rows" true ipc smoke noticeFocused
  tiplink_hover acme.tiplink itemGeometry || fail "hovering the tooltip link item failed"
  expect_poll "hovering the item opens its tooltip" true tiplink_read acme.tiplink tooltipOpen
  tiplink_hover acme.tiplink linkGeometry || fail "moving the pointer onto the link failed"
  expect_poll "the pointer reaches the link across the gap" true tiplink_read acme.tiplink tooltipHovered
  if tiplink_waits="$(tiplink_read acme.tiplink waits)" && [[ $tiplink_waits =~ ^[0-9]+$ ]]; then
    expect "the copy starts its wait past the grace" ok tiplink_call acme.tiplink startWait
    expect_poll "the wait past the grace ran out" "$((tiplink_waits + 1))" tiplink_read acme.tiplink waits
    expect "the tooltip stays open under the pointer past its grace" true tiplink_read acme.tiplink tooltipOpen
  else
    fail "the copy's wait count is unreadable: $tiplink_waits"
  fi
  expect "a tooltip with a link under the pointer leaves the keyboard with the welcome" true ipc smoke noticeFocused
  rest_pointer || fail "moving the pointer off the link failed"
  expect_poll "the tooltip closes after the pointer leaves it" false tiplink_read acme.tiplink tooltipOpen
  expect "the closed tooltip leaves the keyboard with the welcome" true ipc smoke noticeFocused
  tiplink_press_grab ""
  tiplink_notice_exclusive ""
  tiplink_press_grab "remove question: " far
  tiplink_notice_exclusive "remove question: "

  expect "the bar window takes the keyboard" ok tiplink_call acme.tiplink holdKeyboard true
  for tiplink_step in 0 1; do
    read -r tiplink_x tiplink_y < <(tiplink_bar_corner "$tiplink_step") && [[ $tiplink_x =~ ^[0-9]+$ ]] && hover "$tiplink_x" "$tiplink_y" || fail "moving the pointer onto the bar failed"
  done
  expect_poll "the bar's focus request cannot focus its item over the notice" false tiplink_call acme.tiplink focusItem
  expect_poll "a focusable bar leaves the keyboard with the notice" true ipc smoke noticeFocused
  expect_poll "the unfocused bar item opens no keyboard tooltip" false tiplink_read acme.tiplink tooltipOpen
  expect "no link is current before Tab" -1 tiplink_read acme.tiplink currentLine
  type_keys -k Tab || fail "sending Tab to the bar failed"
  expect_poll "Tab on the notice makes no bar tooltip link current" -1 tiplink_read acme.tiplink currentLine
  expect "Tab leaves the bar item unfocused" false tiplink_read acme.tiplink itemFocused
  expect "Tab leaves actual keyboard focus in the notice" true ipc smoke noticeFocused
  expect "the bar window gives the keyboard back" ok tiplink_call acme.tiplink holdKeyboard false
  expect "the copy forgets the keyboard's answer" ok tiplink_call acme.tiplink forget
  rest_pointer || fail "resting the pointer after the keys failed"

  tiplink_hover acme.tiplink itemGeometry || fail "hovering the item for the click failed"
  expect_poll "hovering the item opens its tooltip again" true tiplink_read acme.tiplink tooltipOpen
  tiplink_hover acme.tiplink linkGeometry || fail "moving the pointer onto the link for the click failed"
  expect_poll "the pointer reaches the link again" true tiplink_read acme.tiplink tooltipHovered
  tiplink_click acme.tiplink linkGeometry || fail "the click on the link failed"
  expect_poll "a click on the link opens Settings on the page and tab it names" '"acme.idle/Settings"' tiplink_shown
  expect "the frame answered the link ok" '"ok"' tiplink_read acme.tiplink opened
  expect_poll "the click closes the tooltip" false tiplink_read acme.tiplink tooltipOpen
  tiplink_hide_settings "the pointer's link"
  rest_pointer || fail "resting the pointer after the link failed"

  expect "the copy draws a tooltip with no link" ok tiplink_call acme.tiplink linkLine false
  tiplink_hover acme.tiplink itemGeometry || fail "hovering the item with no link failed"
  expect_poll "hovering the item opens its tooltip with no link" true tiplink_read acme.tiplink tooltipOpen
  expect "the tooltip with no link draws none" absent tiplink_call acme.tiplink linkGeometry
  rest_pointer || fail "moving the pointer off the item failed"
  expect_poll "a tooltip with no link closes when the pointer leaves" false tiplink_read acme.tiplink tooltipOpen

  tiplink_hover acme.tiplink-control itemGeometry || fail "control: hovering the item failed"
  expect_poll "control: hovering the item opens its tooltip" true tiplink_read acme.tiplink-control tooltipOpen
  tiplink_hover acme.tiplink-control linkGeometry || fail "control: moving the pointer onto the link failed"
  expect_poll "control: the pointer reaches the link" true tiplink_read acme.tiplink-control tooltipHovered
  tiplink_click acme.tiplink-control linkGeometry || fail "control: the click on the link failed"
  expect_poll "control: the click closes the tooltip" false tiplink_read acme.tiplink-control tooltipOpen
  expect "control: a widget without onTooltipPageActivated leaves Settings closed" absent tiplink_shown
  expect "control: no Settings window opened" 0 window_count Plugins
  rest_pointer || fail "resting the pointer after the control failed"
  stop_shell
  if copy_tree bar-notice-on-demand \
    && python3 -B "$repo/scripts/smoke/mutate.py" bar-notice-on-demand "$sandbox"; then
    hypr_question=published start_shell "$sandbox/tree-bar-notice-on-demand" "$sandbox/bar-notice-on-demand.log" || fail "the on-demand notice control starts"
    expect_poll "control: the tooltip link widget is built in the bar" True record_exists acme.tiplink
    expect_poll "control: the notice without Exclusive uses on-demand mode" on-demand ipc smoke noticeKeyboardMode
    open_other "$sandbox/bar-notice-control-other.log" || fail "control: the fixture window below the notice maps"
    tiplink_fixture_click "control: " on-demand
    expect "control: the repeated-drag focus reader rejects a notice without the keyboard" '["1:not-focused"]' offbar_repeat "$offbar_right" -24 1
    close_other "control: the fixture below the notice exits after the click"
    expect "control: the bar window requests the keyboard without Exclusive" ok tiplink_call acme.tiplink holdKeyboard true
    for tiplink_step in 0 1; do
      read -r tiplink_x tiplink_y < <(tiplink_bar_corner "$tiplink_step") && [[ $tiplink_x =~ ^[0-9]+$ ]] && hover "$tiplink_x" "$tiplink_y" || fail "control: moving the pointer onto the bar failed"
    done
    expect_poll "control: without Exclusive the bar item gains actual focus" true tiplink_call acme.tiplink focusItem
    expect_poll "control: without Exclusive the bar takes the notice's keyboard" false ipc smoke noticeFocused
    expect_poll "control: keyboard focus opens the item's tooltip without Exclusive" true tiplink_read acme.tiplink tooltipOpen
    type_keys -k Tab || fail "control: sending Tab to the bar failed"
    expect_poll "control: Tab makes the tooltip link current without Exclusive" 1 tiplink_read acme.tiplink currentLine
    type_keys -k Return || fail "control: sending Enter to the tooltip link failed"
    expect_poll "control: Enter opens Settings on the linked page and tab" '"acme.idle/Settings"' tiplink_shown
    expect_poll "control: Enter closes the tooltip" false tiplink_read acme.tiplink tooltipOpen
    tiplink_hide_settings "the control's keyboard link"
    expect "control: the bar releases its keyboard request" ok tiplink_call acme.tiplink holdKeyboard false
    stop_shell
  else
    fail "the on-demand notice control could not prepare its copy"
  fi
  start_shell "$repo" "$sandbox/bar-grab-restored.log" || fail "the shell returns after the on-demand notice control"
else
  fail "the tooltip link control's edit failed"
fi
rm -rf -- "${home:?}/.config/vgshell/plugins/acme.tiplink" "${home:?}/.config/vgshell/plugins/acme.tiplink-control"
cp -- "$tiplink_saved" "$home/.config/vgshell/shell.json.tmp"
mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
rescan "rescan after removing the tooltip link fixtures answers ok"
expect_poll "the tooltip link fixture is gone" False plugin_known acme.tiplink
expect_poll "the tooltip link control is gone" False plugin_known acme.tiplink-control
expect_poll "the tooltip rows leave the user file as they found it" unchanged tiplink_unchanged

# This copy removes the day marker and makes the widget ignore its setting.
# It reuses one shell start for the day and format controls.
stop_shell
if copy_tree calendar-unmarked \
  && python3 -B "$repo/scripts/smoke/mutate.py" calendar-unmarked "$sandbox"; then
  start_shell "$sandbox/tree-calendar-unmarked" "$sandbox/calendar-unmarked.log" || fail "the unmarked calendar control starts"
  expect_poll "control: the format reader rejects the default in place of the migrated format" False bar_clock_has_migrated_format
  expect "control: the calendar opens" ok calendar_summon
  expect_poll "control: a calendar that marks no day reads no today" "$(calendar_want 0 none)" calendar_read
  stop_shell
else
  fail "the unmarked calendar control could not prepare its copy"
fi
# Today's day falls among another month's days on some dates only, so a
# tree whose today is the 1st of this month proves the in-month rule on
# every date: the previous month's grid always ends with this month's
# first days. Its control drops the rule and marks that day.
for calendar_case in first first-unguarded; do
  if ! copy_tree "calendar-$calendar_case" \
    || ! python3 -B "$repo/scripts/smoke/mutate.py" "calendar-$calendar_case" "$sandbox"; then
    fail "the $calendar_case calendar control could not prepare its copy"
    continue
  fi
  start_shell "$sandbox/tree-calendar-$calendar_case" "$sandbox/calendar-$calendar_case.log" || fail "the $calendar_case calendar tree starts"
  expect "$calendar_case: the calendar opens" ok calendar_summon
  expect_poll "$calendar_case: the calendar marks the 1st of this month" "$(calendar_want 0 1)" calendar_read
  expect "$calendar_case: Left moves the calendar back" ok calendar_back
  if [[ $calendar_case == first ]]; then
    expect_poll "the previous month leaves this month's 1st unmarked among its days" "$(calendar_want -1 none)" calendar_read
  else
    expect_poll "control: without the in-month rule the previous month marks this month's 1st" "$(calendar_want -1 1)" calendar_read
  fi
  stop_shell
done
# Button's content starts after leftPadding. Cancel that inset and the
# glyph bearing to put the horizontal control's ink at the square's edge.
# The centring's controls: a number drawn from its square's left edge
# reads off centre across, and one drawn from its top edge reads off
# centre down, for one-digit and two-digit days alike.
for calendar_case in left top; do
  case "$calendar_case" in
    left) calendar_axis=0 ;;
    top) calendar_axis=1 ;;
  esac
  if ! copy_tree "calendar-$calendar_case" \
    || ! python3 -B "$repo/scripts/smoke/mutate.py" "calendar-$calendar_case" "$sandbox"; then
    fail "the $calendar_case calendar control could not prepare its copy"
    continue
  fi
  start_shell "$sandbox/tree-calendar-$calendar_case" "$sandbox/calendar-$calendar_case.log" || fail "the $calendar_case calendar tree starts"
  expect "$calendar_case: the calendar opens" ok calendar_summon
  geometry expect_poll "control: numbers drawn from the square's $calendar_case edge read off centre" True calendar_off_axis "$calendar_axis"
  stop_shell
done
# Every shell this row starts holds up the first-start welcome, which
# takes the keyboard, and hyprland-consent reads it unanswered next. A key
# meant for a menu or question that is not open answers it instead:
# Escape is Not now, which writes the welcome-seen and decline markers,
# and Return on Connect wires hyprland.lua. The row fails that, and takes
# the answer back so consent and the rows after it start from the first
# start rather than waiting out their polls.
bar_welcome_seen="$home/.local/state/vgshell/welcome-seen"
bar_consent_declined="$rt_dir/vgshell/hypr/consent-declined"
bar_welcome_answers() {
  local found=()
  [[ ! -e $bar_welcome_seen ]] || found+=(seen)
  [[ ! -e $bar_consent_declined ]] || found+=(declined)
  cmp -s -- "$home/.config/hypr/hyprland.lua" "$sandbox/hyprland-harness.lua" || found+=(wired)
  if ((${#found[@]})); then echo "${found[*]}"; else echo unanswered; fi
}
expect "the bar row leaves the welcome unanswered" unanswered bar_welcome_answers
if [[ $(bar_welcome_answers) != unanswered ]]; then
  rm -f -- "${bar_welcome_seen:?}" "${bar_consent_declined:?}"
  if ! cmp -s -- "$home/.config/hypr/hyprland.lua" "$sandbox/hyprland-harness.lua"; then
    cp -- "$sandbox/hyprland-harness.lua" "$home/.config/hypr/hyprland.lua"
    expect "the nested instance reloads the harness's own hyprland.lua" ok hypr reload config-only
  fi
fi
start_shell "$repo" "$sandbox/calendar-restored.log" || fail "the shell returns after the calendar control"

rm -rf -- "${idle:?}"
rescan "a rescan removes bar-controls's disabled row-only fixtures"
expect_poll "acme.idle is absent after bar-controls cleanup" False plugin_known acme.idle
