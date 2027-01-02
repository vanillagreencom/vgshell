# loads: shell/plugins/vgs.launcher/* shell/plugins/vgs.tray/* shell/plugins/vgs.sound/* shell/plugins/vgs.network/* shell/plugins/vgs.bluetooth/* shell/plugins/vgs.displays/* shell/plugins/vgs.keyboard/* shell/plugins/vgs.tailscale/* shell/plugins/vgs.vpn/* shell/plugins/vgs.sudo/* shell/plugins/vgs.mouse/* shell/plugins/vgs.agent-warden/* shell/plugins/vgs.ai-usage/* shell/plugins/vgs.capture/* shell/plugins/vgs.jarvis/* shell/plugins/vgs.power/* shell/plugins/vgs.traffic/* shell/plugins/vgs.updates/* shell/plugins/vgs.voice/* shell/plugins/vgs.sysmon/* shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: config/shell.json shell/Hosts/BarHost.qml shell/Hosts/SummonPopup.qml shell/Hosts/NoticeHost.qml shell/Core/HyprlandLayer.qml -- a startup file the row observes
# loads: shell/plugins/*/manifest.json -- a catalog read of every plugin's manifest
# loads: scripts/smoke/fixtures/tray/* scripts/smoke/fixtures/devices/hid-world.json scripts/smoke/fixtures/devices/hid-fake.py scripts/smoke/fixtures/plugins/acme.idle/* scripts/smoke/fixtures/plugins/acme.tiplink/* -- a fixture a harness function the row calls starts or reads
set -euo pipefail
leak_plugin_setup vgs.themes true || { fail "bar: fixture precondition failed"; return 1; }
expect "instance guard accepts the runner's shell" true ipc shell guarded

# Plugins scan asynchronously; wait for the bundled bar and the placed widget.
plugins_json=""
for _ in $(seq 1 100); do
  if plugins_json="$(ipc shell listPlugins)" && [[ $(py_reply 'import json,sys; ids={p["id"] for p in json.load(sys.stdin)["plugins"]}; print({"vgs.bar","acme.tick"} <= ids)' <<<"$plugins_json") == True ]]; then break; fi
  sleep 0.2
done
# A bundled plugin is enabled unless the harness disables it. For startsOff
# (D166), compare the reported state with the judge's answer for this world.
# loads: bin/lib/qml-library.js shell/Core/PluginLogic.js -- loads past the node process the row runs
if node - "$repo" "$plugins_json" "$(ipc shell listShellConfig)" "$home/.config/vgshell/shell.json" <<'JS'
const fs = require("fs");
const [repo, listing, effective, userFile] = process.argv.slice(2);
const logic = require(repo + "/bin/lib/qml-library.js").load(repo + "/shell/Core/PluginLogic.js");
const d = JSON.parse(listing);
const config = JSON.parse(effective);
const disabled = JSON.parse(fs.readFileSync(userFile)).disabledPlugins || [];
const missing = ["vgs.bar", "acme.tick"].filter(id => !d.plugins.some(p => p.id === id));
const wrong = d.plugins.filter(p => {
    if (!p.id.startsWith("vgs.")) return false;
    const manifest = JSON.parse(fs.readFileSync(p.dir + "/manifest.json"));
    if (manifest.startsOff) return p.enabled !== logic.isEnabled(config, manifest, "vgs.bar");
    return !p.enabled && !disabled.includes(p.id);
}).map(p => p.id);
if (missing.length || wrong.length || d.errors.length || d.collisions.length) {
    console.log(JSON.stringify({ missing, wrong, errors: d.errors, collisions: d.collisions }));
    process.exit(1);
}
JS
then ok "bundled plugins discovered with the expected state and no errors"; else fail "bundled plugin state"; fi

bars=-1
for _ in $(seq 1 50); do
  if bars="$(bar_count)" && [[ $bars == "$monitors" ]]; then break; fi
  sleep 0.2
done
if [[ $bars == "$monitors" && $monitors != 0 && $monitors != -1 ]]; then ok "one bar surface per monitor ($bars of $monitors)"; else fail "bar surfaces: $bars for $monitors monitors"; fi

expect_widgets "every bar mounted the placed plugin widgets" '["acme.tick","vgs.clock","vgs.workspaces"]'
expect_builtins "the stock layout registers no built-in widgets" '[]'
# The first read converts the former Bar built-ins in place and transfers
# the saved values to Clock.
bar_saved_layout() { python3 -c 'import json,sys; l=json.load(open(sys.argv[1]))["bar"]["layout"]; print(json.dumps({s: [e["id"] for e in l.get(s, [])] for s in ("left", "center", "right")}, separators=(",", ":")))' "$home/.config/vgshell/shell.json"; }
expect_poll "migration keeps Workspaces and Clock in their original section and order" '{"left":["vgs.workspaces"],"center":["vgs.clock","acme.tick"],"right":[]}' bar_saved_layout
bar_saved_clock() {
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, sys
with open(sys.argv[1]) as source:
    rows = json.load(source)["plugins"]
keys = ("clockFormat", "calendarUrl", "openWith")
values = [{key: row.get(key) for key in keys} for row in rows if row["id"] == "vgs.clock"]
print(json.dumps(values))
PY
}
expect_poll "migration writes the three saved values to Clock" '[{"clockFormat": "dddd HH:mm", "calendarUrl": "https://example.invalid/calendar/{year}/{month}/{day}", "openWith": "chromium/Default"}]' bar_saved_clock
bar_clock_format() { ipc smoke readInstance "$(bar_key)" vgs.clock format; }
bar_clock_has_migrated_format() {
  local format
  format="$(bar_clock_format)" || return
  case "$format" in
    '"dddd HH:mm"') echo True ;;
    \"*\") echo False ;;
    *) echo "$format" ;;
  esac
}
expect_poll "the mounted Clock receives the migrated format" True bar_clock_has_migrated_format

# Preserve cold geometry before disable, placement or bar reconstruction.
bar_initial_key="$(bar_key)"
for bar_initial_id in vgs.bar vgs.workspaces vgs.clock; do
  printf '  cold_geometry id=%s value=%s\n' "$bar_initial_id" "$(ipc smoke descendantGeometry "$bar_initial_key" "$bar_initial_id")"
done
for bar_initial_section in left center right; do
  printf '  cold_section section=%s value=%s\n' "$bar_initial_section" "$(ipc smoke barSectionGeometry "$bar_initial_key" "$bar_initial_section")"
done
printf '  cold_profile value=%s\n' "$(ipc shell listShellConfig)"

# Workspaces and Clock share one vertical centre,
# the bar's, and draw in the `text.bar` role alone. A workspace pill is a BarItem: its label plus
# `bar.item.paddingX` a side, never narrower than it is tall, and
# `bar.item.height` tall, with the label at its centre; pills stand
# `bar.item.gap` apart. The sandbox keeps workspaces 1, 2 and
# 100, so three pills stand in a row and the last is wider than the floor.
# Read from the first bar's items, each within one pixel; the answer is
# the list of misplaced items, so `[]` is the pass.
bar_alignment() {
  local key bar_box ws clock pad gap floor xs
  key="$(bar_key)" || return
  bar_box="$(ipc smoke instanceGeometry "$key" vgs.bar)" || return
  ws="$(ipc smoke descendantGeometry "$key" vgs.workspaces)" || return
  clock="$(ipc smoke descendantGeometry "$key" vgs.clock)" || return
  pad="$(ipc smoke themeValue bar.item.paddingX)" || return
  gap="$(ipc smoke themeValue bar.item.gap)" || return
  floor="$(ipc smoke themeValue bar.item.height)" || return
  py_dumps "$bar_box" "$ws" "$clock" "$pad" "$gap" "$floor" <<'PY'
import json, sys
values = []
for raw in sys.argv[1:]:
    try: values.append(json.loads(raw))
    except (ValueError, TypeError):
        print(json.dumps(["absent"])); sys.exit()
bar, ws, clock, pad, gap, floor = values
if not isinstance(bar, list) or len(bar) != 4 or not isinstance(ws, list) or not isinstance(clock, list):
    print(json.dumps(["absent"])); sys.exit()
out = []
def near(a, b): return abs(a - b) <= 1
def mid_x(r): return r["box"][0] + r["box"][2] / 2
def mid_y(r): return r["box"][1] + r["box"][3] / 2
def check(name, got, want):
    if not near(got, want): out.append("%s=%.2f want=%.2f" % (name, got, want))
def children(rows, i, kind): return [c for c in rows if c["parent"] == i and c["type"] == kind]
# A bar item draws its text and detail as Readings (BarItem.qml), Labels
# that hold a sample width.
text_types = ("Label", "Reading")
def within(rows, i, kinds):
    found, frontier = [], [i]
    while frontier:
        at = frontier.pop()
        for j, c in enumerate(rows):
            if c["parent"] == at:
                frontier.append(j)
                if c["type"] in kinds and c.get("visible", True): found.append(c)
    return found
centre = bar[1] + bar[3] / 2
for name, rows in (("workspaces", ws), ("clock", clock)):
    roles = sorted({str(r.get("role")) for r in rows if r["type"] in text_types})
    if roles != ["bar"]: out.append("%s roles=%s" % (name, roles))
pills = sorted(((r, [l for l in within(ws, i, text_types) if l["box"][2] > 0]) for i, r in enumerate(ws) if r["type"] == "BarItem"), key=lambda p: p[0]["box"][0])
if len(pills) != 3: out.append("workspaces pills=%d want=3" % len(pills))
if not any(pill["box"][2] > floor + 1 for pill, _ in pills): out.append("workspaces wide=0")
for n, (pill, labels) in enumerate(pills):
    if len(labels) != 1:
        out.append("pill%d labels=%d" % (n, len(labels))); continue
    label = labels[0]
    check("pill%d.width" % n, pill["box"][2], max(floor, label["implicit"][0] + 2 * pad))
    check("pill%d.height" % n, pill["box"][3], floor)
    check("pill%d.label.x" % n, mid_x(label), mid_x(pill))
    check("pill%d.label.y" % n, mid_y(label), mid_y(pill))
    check("pill%d.y" % n, mid_y(pill), centre)
    if n: check("pill%d.gap" % n, pill["box"][0] - (pills[n - 1][0]["box"][0] + pills[n - 1][0]["box"][2]), gap)
clock_labels = [r for r in clock if r["type"] in text_types and r["visible"]]
if len(clock_labels) != 1: out.append("clock labels=%d" % len(clock_labels))
for label in clock_labels: check("clock.label.y", mid_y(label), centre)
print(json.dumps(out))
PY
}
geometry expect_poll "the workspace pills and the clock share the bar's centre" '[]' bar_alignment

expect "the core built the bar, its three placed widgets and the vgs.themes background per screen, the vgs.bar, vgs.clock, vgs.themes, vgs.windows and always-on vgs.settings and vgs.system services once each, and no built-in" "$((5 * monitors + 6))" builds
calendar_want() { # OFFSET [TODAY]
  python3 -c 'import datetime,sys
t=datetime.date.today(); n=t.year*12+t.month-1+int(sys.argv[1])
names="January February March April May June July August September October November December".split()
mark=sys.argv[2] if len(sys.argv)>2 else (str(t.day) if sys.argv[1]=="0" else "none")
print("%s %d cells=42 today=%s" % (names[n%12], n//12, mark))' "$@"
}
calendar_read() {
  local labels days fill
  labels="$(ipc smoke descendantGeometry panel vgs.clock)" || return
  days="$(ipc smoke itemValues panel vgs.clock Button text,fill)" || return
  fill="$(ipc smoke themeValue button.variant.primary.background)" || return
  python3 - "$labels" "$days" "$fill" <<'PY'
import json, sys
if sys.argv[1] == "absent" or sys.argv[2] == "absent":
    print("closed")
    sys.exit()
labels, days, fill = (json.loads(a) for a in sys.argv[1:])
def opaque(colour):
    colour = str(colour).lower()
    return colour[-6:] if len(colour) == 7 or colour[1:3] == "ff" else None
title = [label["words"] for label in labels if label["displayedOwner"] and label["name"] == "calendarTitle"]
marked = [day["text"] for day in days if opaque(day["fill"]) == opaque(fill)]
print("%s cells=%d today=%s" % (title[0] if title else "untitled", len(days), ",".join(marked) or "none"))
PY
}
calendar_click_box() {
  local x y
  [[ $1 == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x + w / 2), int(y + h / 2))' "$1") || return
  click "$x" "$y" && echo ok
}

# bar-controls and clock click the real widget. The first swapped frame
# must already have a built, sized card with positive opacity. A later
# animation step cannot repair a blank first frame. The VGS-3026 Home
# trace (press2.bOYF414m, Clock closed at 60 ms) read opacity 0 on its
# first polish. The motion control at 120 ms read 0.448632. These are
# frame values, not a time budget or a compositor presentation reading.
bar_clock_first_frame() { # LOG_OFFSET
  local line attempt
  smoke_poll_tries 200 1
  for ((attempt = 0; attempt < smoke_poll_n; attempt++)); do
    line="$(tail -c "+$(( $1 + 1 ))" -- "$instance_log" | awk '
      !found && /summon popup: first frame plugin=vgs[.]clock / {
        found = 1
        for (i = 1; i <= NF; ++i) {
          split($i, pair, "=")
          values[pair[1]] = pair[2] + 0
        }
        print (values["opacity"] > 0 && values["width"] > 0 && values["height"] > 0 ? "ok" : $0)
      }')" || return 1
    if [[ -n $line ]]; then
      echo "$line"
      return
    fi
    sleep 0.2
  done
  echo "missing first frame"
}
bar_clock_click() {
  local box count offset
  box="$(ipc smoke descendantGeometry "$(bar_key)" vgs.clock | py_reply 'import json,sys; print(json.dumps(next(r["box"] for r in json.load(sys.stdin) if r["type"] == "BarItem")))')" || return
  count="$(ipc smoke pluginInstances panel vgs.clock)" || return
  if [[ $count != 0 ]]; then
    calendar_click_box "$box"
    return
  fi
  offset="$(stat -c %s -- "$instance_log")" || return
  calendar_click_box "$box" >/dev/null || return
  bar_clock_first_frame "$offset"
}
calendar_summon() { ipc shell summon panel vgs.clock '{}'; }
calendar_day() { calendar_click_box "$(ipc smoke itemGeometry panel vgs.clock Button "$1")"; }

# Later rows read the private device world even when bar controls do not run.
bar_devices_ready=false
if devices_ready bar; then bar_devices_ready=true; fi
