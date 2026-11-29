# The Hyprland layer, shell/Core/HyprlandLayer.qml: the Lua file the shell
# writes from the theme's border colours, the floating TUIs' window rules
# and every enabled plugin's `hyprland` manifest data, the line `vgshell hypr
# wire` keeps first in hyprland.lua, and the `hyprctl reload` after each
# write. The consent row connected the harness's hyprland.lua before this
# row runs. Every row reads the nested instance back
# through hyprctl. The launcher's and the notifications' own rows ran
# before this one, so it enables both, types their keys on the nested
# seat, and leaves both disabled, shell.json as it found it and
# hyprland.lua as the consent row left it. The window rules are read back on
# windows the harness's toplevel helper maps, each stopped by the pid the
# row started: each floating TUI class fits the output at the sandbox's
# own mode, and a window that asks to be maximized once it maps, as kitty
# 0.49.2 does when it remembers a maximized window, stays unmaximized at
# its rule's size open after open, while a copy of the rule without its
# suppressed maximize grants it; each class takes its own size, its share
# of the output or its cells, inside the gutters on a 3008x1692 output, and
# on a 1440x900 one the tall class keeps visible desktop above and below; the row
# holds each mode on the first monitor and then gives back its own mode. It restarts the shell, reloads
# Hyprland and reads each vgs bind once in its submap.
#
# Hyprland v0.56.2 reads no layer rule back, so the rows hold the layer rules
# through the written file and an empty configerrors, where Hyprland lists a
# field it refuses.
# loads: scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: shell/Core/HyprlandLayer.qml -- a startup file the row observes
# loads: shell/plugins/*/manifest.json -- a catalog read of every plugin's manifest
# loads: themes/vgs/* themes/catalog/flexoki-light/* -- theme package data the row applies by name
set -euo pipefail
hypr_lua="$home/.config/hypr/hyprland.lua"
user_config="$home/.config/vgshell/shell.json"
wire_line="pcall(dofile, \"$hypr_layer\")"
vgshell_run() { "${shell_env[@]}" "$repo/bin/vgshell" "$@"; }
# A theme apply's verdict and package, `ok theme=<name>`, whatever it
# changed.
applied() { local out; out="$(vgshell_run theme apply "$1")" || return; printf '%s\n' "${out##*$'\n'}" | cut -d' ' -f1-2; }
# The binds whose description names a vgs shortcut, as [modmask, key,
# dispatcher, description]: a Lua bind's dispatcher is `HL.Dispatcher(global)`, so the
# description is what names its shortcut. vgs_binds leaves out the active
# bar's, which stays enabled through every row here; active_bar_binds
# reads them alone.
binds_of() { hypr -j binds | py_reply 'import json,sys; want=sys.argv[1]=="bar"; print(json.dumps(sorted([b["modmask"], b["key"], b["dispatcher"], b["description"]] for b in json.load(sys.stdin) if b["description"].startswith("vgs.") and b["description"].startswith("vgs.bar:") == want and b.get("submap", "") in ("", "default"))))' "$1"; }
vgs_binds() { binds_of others; }
active_bar_binds() { binds_of bar; }
# Every bind whose description starts with vgs, in every submap, as a
# sorted JSON list of `<submap> <description> x<count>`. The overlay
# capture binds each plugin bind once more in vgs:capture and in
# vgs:selection, so a description alone appears three times by design
# (docs/architecture/hyprland.md § Keys), and vgs:selection binds its four
# cancel buttons under one description.
bind_census() { hypr -j binds | py_reply '
import collections, json, sys
counts = collections.Counter((b.get("submap", "") or "default", b["description"]) for b in json.load(sys.stdin) if b["description"].startswith("vgs"))
print(json.dumps(sorted("%s %s x%d" % (s, d, n) for (s, d), n in counts.items())))'; }
# Whether the default submap holds a bind of each DESCRIPTION, as a JSON list.
default_binds() { hypr -j binds | py_reply 'import json,sys; held={b["description"] for b in json.load(sys.stdin) if (b.get("submap", "") or "default") == "default"}; print(json.dumps([d in held for d in sys.argv[1:]]))' "$@"; }
fixture_bind() { hypr -j binds | py_reply '
import json, sys
print(json.dumps([
    [bind["modmask"], bind["key"], bind["keycode"], bind["dispatcher"]]
    for bind in json.load(sys.stdin)
    if bind["description"] == "acme.probe:ping" and bind.get("submap", "") in ("", "default")
]))
'; }
fixture_keys() { ipc smoke readInstance service acme.probe shortcutKeys | py_reply 'import json,sys; print(json.load(sys.stdin))'; }
# A border option as the nested instance holds it, and what Hyprland prints
# for a one-colour border of `#rrggbbaa` TOKEN_VALUE: hex aarrggbb with no
# leading zeros, then the angle.
hypr_gradient() { hypr -j getoption "$1" | py_reply 'import json,sys; print(json.load(sys.stdin)["gradient"])'; }
gradient_of() { python3 -c 'import sys; h = sys.argv[1][1:]; print(format(int(h[6:8] + h[:6], 16), "x") + " 0deg")' "$1"; }
hypr_option() { hypr -j getoption "$1" | py_reply 'import json,sys; v=json.load(sys.stdin); print(v.get("int", v.get("float", v.get("str", v.get("set", v)))))'; }
animation_leaf() { hypr -j animations | py_reply '
import json, sys
data = json.load(sys.stdin)
rows = data[0] if data and isinstance(data[0], list) else data
row = next((r for r in rows if r.get("name") == sys.argv[1]), None)
if row is None:
    print("absent")
else:
    print(json.dumps({"bezier": row.get("bezier", ""), "enabled": row.get("enabled"), "overridden": row.get("overridden"), "speed": round(float(row.get("speed", 0)), 2), "style": row.get("style", "")}, sort_keys=True))
' "$1"; }
animation_curve() { hypr -j animations | py_reply '
import json, sys
def rows(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from rows(value)
    elif isinstance(node, list):
        for value in node:
            yield from rows(value)
data = json.load(sys.stdin)
print("yes" if any(r.get("name") == sys.argv[1] for r in rows(data)) else "no")
' "$1"; }
layer_has() { if grep -qxF -- "$1" "$hypr_layer"; then echo yes; else echo no; fi; }
layer_matches() { if grep -Eq -- "$1" "$hypr_layer"; then echo yes; else echo no; fi; }
section_of() { python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); print("-- " + m["id"] + " " + m["version"] + ": binds and layer rules from its manifest")' "$repo/shell/plugins/$1/manifest.json"; }
# How many plugin sections the layer holds. grep -c exits 1 on a count of
# 0, which is an answer, and 2 on a file it cannot read, which is not.
section_count() { local status=0; grep -c -- ': binds and layer rules from its manifest$' "$hypr_layer" || status=$?; [[ $status -le 1 ]]; }
# Put hyprland.lua back as the consent row left it: the loading line,
# then the harness's own text.
restore_hypr_lua() { { printf '%s\n' "$wire_line"; cat -- "$sandbox/hyprland-harness.lua"; } >"$hypr_lua.next" && mv -T -- "$hypr_lua.next" "$hypr_lua"; }
# The toplevel helper, for the floating TUIs' window rules. open_tui APP_ID
# [maximized] starts it on the nested socket, leaves its pid in tui_pid and
# returns once it prints that its first buffer is committed and, given
# maximized, that the compositor has handled its maximize request. Each
# open starts on an empty log, so it never reads an earlier open's lines,
# and a helper that prints neither in time is stopped and tui_pid cleared.
# close_tui LABEL stops that pid alone and passes LABEL when the helper
# exits 0 on the signal.
tui_pid=""
# stop_tui: TERM tui_pid, KILL it if it outlives the wait, and reap it,
# returning its exit status.
stop_tui() {
  local status=0
  kill -TERM -- "$tui_pid" 2>/dev/null || true
  for _ in $(seq 1 25); do kill -0 -- "$tui_pid" 2>/dev/null || break; sleep 0.2; done
  if kill -0 -- "$tui_pid" 2>/dev/null; then kill -KILL -- "$tui_pid" 2>/dev/null || true; fi
  wait "$tui_pid" || status=$?
  return "$status"
}
# logged LOG LINE...: whether LOG holds each LINE whole.
logged() { local log="$1" line; shift; for line in "$@"; do grep -qxF -- "$line" "$log" || return 1; done; }
open_tui() {
  local log="$sandbox/toplevel-$1.log" flags=() want=("mapped $1")
  case "${2:-}" in
    "") ;;
    maximized) flags=(--maximized); want+=("maximize requested") ;;
    *) printf 'open_tui: request=%s unknown\n' "$2" >&2; return 1 ;;
  esac
  : >"$log"
  spawn_display "$log" "${shell_env[@]}" -- "$sandbox/toplevel" "${flags[@]}" "$1" || return 1
  tui_pid="$spawn_pid"
  for _ in $(seq 1 25); do
    logged "$log" "${want[@]}" && return 0
    kill -0 -- "$tui_pid" 2>/dev/null || break
    sleep 0.2
  done
  cat -- "$log" >&2
  if kill -0 -- "$tui_pid" 2>/dev/null; then stop_tui || true; fi
  tui_pid=""
  return 1
}
close_tui() {
  local status=0
  stop_tui || status=$?
  if [[ $status -eq 0 ]]; then ok "$1"; else fail "$1: exit=$status"; fi
}
# The nested instance's client of pid PID as `<class> floating=<bool>`, or
# clients=<n> when that pid has not one client.
tui_floating() { hypr -j clients | py_reply '
import json, sys
cs = [c for c in json.load(sys.stdin) if c["pid"] == int(sys.argv[1])]
if len(cs) != 1: print("clients=%d" % len(cs))
else: print("%s floating=%s" % (cs[0]["class"], str(cs[0]["floating"]).lower()))' "$1"; }
# The same client as `<class> fullscreen=<n>`, Hyprland's fullscreen mode,
# 1 for maximized, or clients=<n>.
tui_fullscreen() { hypr -j clients | py_reply '
import json, sys
cs = [c for c in json.load(sys.stdin) if c["pid"] == int(sys.argv[1])]
if len(cs) != 1: print("clients=%d" % len(cs))
else: print("%s fullscreen=%d" % (cs[0]["class"], cs[0]["fullscreen"]))' "$1"; }
# The written layer's vgs:tui rule renamed vgs-smoke:tui-control, matching
# org.vgs.tui.control, with its suppressed maximize removed; it prints why
# and exits 1 when the layer is unreadable, holds not one vgs:tui rule or
# lacks a text to replace once.
tui_control_rule() { python3 -c '
import sys
def refuse(reason):
    print("tui_control_rule: " + reason); sys.exit(1)
try:
    with open(sys.argv[1]) as written: lines = written.read().split("\n")
except OSError:
    refuse("layer=unreadable")
rules = [line for line in lines if line.startswith("hl.window_rule({ name = \"vgs:tui\", ")]
if len(rules) != 1: refuse("rules=%d name=vgs:tui" % len(rules))
rule = rules[0]
for old, new in (("name = \"vgs:tui\", ", "name = \"vgs-smoke:tui-control\", "), ("class = \"^org\\\\.vgs\\\\.tui$\" }", "class = \"^org\\\\.vgs\\\\.tui\\\\.control$\" }"), ("suppress_event = \"maximize\", ", "")):
    if rule.count(old) != 1: refuse("text=absent value=%s" % old)
    rule = rule.replace(old, new)
print(rule)' "$hypr_layer"; }
# tui_area TARGET CLASS [MODE]: how a floating TUI of app-id CLASS sits on
# a monitor's work area: its logical box less the reserved space, [left,
# top, right, bottom], and less general:float_gaps, CSS order, where
# Hyprland v0.56.2 centres a floating window. The monitor, the clients,
# the gaps and general:border_size, the border Hyprland draws outside each
# window, come from one batched request, which the compositor answers from
# one state. Given MODE, the mode a row holds, a monitor at another
# mode reads ["mode=<WxH> want=<MODE>"] and nothing is measured on it.
#
# The class's share and floor come from its rule in the written layer,
# never from a table here. Per axis the rule reads
# `min(max(monitor_<axis>*<share>,<floor>),max(monitor_<axis>-<margin>,
# min(<floor>,monitor_<axis>-<hard>)))` (HyprlandLayer.tuiLength), and the
# class's own size on the monitor is the larger of that share of the
# monitor's logical length and the floor. A layer that holds not one rule
# for CLASS reads ["rule=<n> class=<CLASS>"], a rule whose sizes are
# another text ["rule=unread class=<CLASS>"], and a layer that cannot be
# read ["layer=unreadable"].
#
# The limits are the row's own, from the theme's gutter and the monitor's
# reserved space. An axis keeps the width, or the height less reserved top
# and reserved bottom, and inside the gutters has 2 * size.window.gutter
# less. It is one of four, by name and length:
#   own      the own size, which fits inside the gutters
#   gutters  the length inside the gutters, which the floor fits and the
#            own size does not
#   cells    the floor, which passes the gutters and fits what the axis
#            keeps
#   edge     what the axis keeps less the border a side, which the floor
#            passes
#
# TARGET pid:<n>, a client: [] when each axis is that length, its box and
# the border around it lie inside the work area and it is centred on it,
# each within one pixel,
# since hyprctl prints whole pixels and a share is seldom one; else the
# misfits.
# TARGET monitor:<name>, no client: `w=<name> h=<name>`, which of the four
# each axis of the class is on that monitor.
tui_area() {
  local gutter
  gutter="$(ipc smoke themeValue size.window.gutter)" || return
  hypr --batch 'j/monitors; j/clients; j/getoption general:float_gaps; j/getoption general:border_size' | py_reply '
import json, re, sys
text = sys.stdin.read()
decoder, at, parts = json.JSONDecoder(), 0, []
while len(parts) < 4:
    while text[at].isspace(): at += 1
    part, at = decoder.raw_decode(text, at)
    parts.append(part)
monitors, clients, gaps, border = parts
border = border["int"]
target, tui_class, held, gutter, layer = sys.argv[1], sys.argv[2], sys.argv[3], json.loads(sys.argv[4]), sys.argv[5]
kind, _, key = target.partition(":")
if kind == "pid":
    cs = [c for c in clients if c["pid"] == int(key) and c["mapped"]]
    if len(cs) != 1:
        print(json.dumps(["clients=%d" % len(cs)])); sys.exit()
    mon = [m for m in monitors if m["id"] == cs[0]["monitor"]]
elif kind == "monitor":
    mon = [m for m in monitors if m["name"] == key]
else:
    sys.exit("tui_area: target %r is neither pid:<n> nor monitor:<name>" % target)
if len(mon) != 1:
    print(json.dumps(["monitor=%s absent" % target])); sys.exit()
m = mon[0]
mode = "%dx%d" % (m["width"], m["height"])
if held and mode != held:
    print(json.dumps(["mode=%s want=%s" % (mode, held)])); sys.exit()
try:
    with open(layer) as written: lines = written.read().split("\n")
except OSError:
    print(json.dumps(["layer=unreadable"])); sys.exit()
rules = [line for line in lines if "match = { class = \"^%s$\" }" % tui_class.replace(".", "\\\\.") in line]
if len(rules) != 1:
    print(json.dumps(["rule=%d class=%s" % (len(rules), tui_class)])); sys.exit()
number = "[0-9]+(?:\\.[0-9]+)?"
axis = "\"min\\(max\\(monitor_{0}\\*(?P<share_{0}>" + number + "),(?P<floor_{0}>" + number + ")\\),max\\(monitor_{0}-" + number + ",min\\((?P=floor_{0}),monitor_{0}-" + number + "\\)\\)\\)\""
sizes = re.search("size = \\{ " + axis.format("w") + ", " + axis.format("h") + " \\} \\}\\)$", rules[0])
if sizes is None:
    print(json.dumps(["rule=unread class=%s" % tui_class])); sys.exit()
share_w, floor_w, share_h, floor_h = (float(sizes.group(name)) for name in ("share_w", "floor_w", "share_h", "floor_h"))
mw, mh = m["width"] / m["scale"], m["height"] / m["scale"]
top, right, bottom, left = (int(v) for v in gaps["css"].split())
rl, rt, rr, rb = m["reserved"]
area_x, area_y = m["x"] + rl + left, m["y"] + rt + top
area_w, area_h = mw - rl - rr - left - right, mh - rt - rb - top - bottom
def fit(share, floor, keeps):
    own, inside = max(share, floor), keeps - 2 * gutter
    if own <= inside: return "own", own
    if floor <= inside: return "gutters", inside
    if floor <= keeps - 2 * border: return "cells", floor
    return "edge", keeps - 2 * border
(name_w, want_w), (name_h, want_h) = fit(mw * share_w, floor_w, mw), fit(mh * share_h, floor_h, mh - rt - rb)
if kind == "monitor":
    print("w=%s h=%s" % (name_w, name_h)); sys.exit()
x, y, w, h = cs[0]["at"] + cs[0]["size"]
out = []
for key, got, want in (("w", w, want_w), ("h", h, want_h), ("x", x, area_x + (area_w - want_w) / 2), ("y", y, area_y + (area_h - want_h) / 2)):
    if abs(got - want) > 1: out.append("%s=%s want=%s" % (key, got, want))
for key, box, area, inward in (("left", x - border, area_x, 1), ("top", y - border, area_y, 1), ("right", x + w + border, area_x + area_w, -1), ("bottom", y + h + border, area_y + area_h, -1)):
    if (box - area) * inward < -1: out.append("%s=%s area=%s" % (key, box, area))
print(json.dumps(out))' "$1" "$2" "${3:-}" "$gutter" "$hypr_layer"
}
tui_fits() { tui_area "pid:$1" "$2" "${3:-}"; }
# The floating TUI classes' app-ids, HyprlandLayer.TUI_WINDOWS' own.
tui_classes=(org.vgs.tui org.vgs.tui.wide org.vgs.tui.tall)
# tui_fit_rows LABEL [MODE [unclamped]]: a window of each class floats and
# fits the output, the monitor at MODE when one is given, and, given
# unclamped, the class's own size fits inside $tui_monitor's gutters, so
# the fit read no limit; each helper is stopped by its pid.
tui_fit_rows() {
  local label="$1" mode="${2:-}" unclamped="${3:-}" tui_class
  for tui_class in "${tui_classes[@]}"; do
    if open_tui "$tui_class"; then
      expect_poll "$label: a $tui_class window floats" "$tui_class floating=true" tui_floating "$tui_pid"
      [[ -z $unclamped ]] || geometry expect_poll "$label: a $tui_class window's own size fits inside the gutters" "w=own h=own" tui_area "monitor:$tui_monitor" "$tui_class" "$mode"
      geometry expect_poll "$label: a $tui_class window fits the work area at its rule's size, centred" '[]' tui_fits "$tui_pid" "$tui_class" "$mode"
      close_tui "$label: the $tui_class helper exits 0 on SIGTERM"
      expect_poll "$label: the $tui_class window is gone" clients=0 tui_floating "$tui_pid"
    else
      fail "$label: the toplevel helper maps a $tui_class window"
    fi
  done
}
# listPlugins' Hyprland problems, sorted.
hypr_problems() { ipc shell listPlugins | py_reply 'import json,sys; print(json.dumps(sorted(e["error"] for e in json.load(sys.stdin)["errors"] if e["error"].startswith("hyprland: "))))'; }
# The user's Appearance values the effective configuration holds.
appearance_members() { ipc shell listShellConfig | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("appearance", {}), sort_keys=True))'; }
# Give shell.json `appearance` the JSON object VALUES, `{}` for none.
set_appearance() { python3 "$repo/scripts/smoke/fixtures/appearance-edit.py" "$user_config" "$1"; }
own_hyprland='{"borderWidth": "hyprland", "windowRadius": "hyprland"}'
own_motion='{"borderWidth": "hyprland", "windowAnimations": true, "windowRadius": "hyprland"}'
inbox_mode() { ipc smoke readInstance service vgs.notifications panelMode; }
press_super() { type_keys -M logo -k "$1" -m logo; }
# Give plugins rows the `keys` JSON maps: { id: keys }, replaced whole.
set_keys() {
  python3 - "$user_config" "$1" <<'PY'
import json, os, sys
path, want = sys.argv[1], json.loads(sys.argv[2])
config = json.load(open(path))
rows = config.setdefault("plugins", [])
for plugin_id, keys in want.items():
    row = next((r for r in rows if r.get("id") == plugin_id), None)
    if row is None:
        row = {"id": plugin_id}
        rows.append(row)
    row["keys"] = keys
with open(path + ".next", "w") as f:
    json.dump(config, f, indent=2)
os.replace(path + ".next", path)
PY
}
both_binds='[[64, "COMMA", "HL.Dispatcher(global)", "vgs.system:toggle"], [64, "N", "HL.Dispatcher(global)", "vgs.notifications:inbox"], [64, "PERIOD", "HL.Dispatcher(global)", "vgs.settings:toggle"], [64, "SPACE", "HL.Dispatcher(global)", "vgs.launcher:toggle"], [65, "N", "HL.Dispatcher(global)", "vgs.notifications:act"], [68, "G", "HL.Dispatcher(global)", "vgs.windows:group-lock"], [68, "N", "HL.Dispatcher(global)", "vgs.notifications:mark-read"]]'
rebound='[[64, "COMMA", "HL.Dispatcher(global)", "vgs.system:toggle"], [64, "PERIOD", "HL.Dispatcher(global)", "vgs.settings:toggle"], [65, "N", "HL.Dispatcher(global)", "vgs.notifications:act"], [68, "G", "HL.Dispatcher(global)", "vgs.windows:group-lock"], [68, "N", "HL.Dispatcher(global)", "vgs.notifications:mark-read"], [72, "SPACE", "HL.Dispatcher(global)", "vgs.launcher:toggle"]]'
# The same once the notifications are disabled.
rebound_alone='[[64, "COMMA", "HL.Dispatcher(global)", "vgs.system:toggle"], [64, "PERIOD", "HL.Dispatcher(global)", "vgs.settings:toggle"], [68, "G", "HL.Dispatcher(global)", "vgs.windows:group-lock"], [72, "SPACE", "HL.Dispatcher(global)", "vgs.launcher:toggle"]]'

# The consent row's Connect answer.
expect "consent wired the loading line first in the sandbox's hyprland.lua" "$wire_line" head -n 1 -- "$hypr_lua"
expect "consent changed nothing else in hyprland.lua" same bash -c 'tail -n +2 -- "$1" | cmp -s - "$2" && echo same' _ "$hypr_lua" "$sandbox/hyprland-harness.lua"
expect "the layer's header names the command that writes it again" yes bash -c 'grep -qF -- "\`vgshell hypr render\`" "$1" && echo yes' _ "$hypr_layer"
expect "only the active bar, always-on Plugins, System Settings and Windows declare enabled Hyprland data, so their four sections alone are written" 4 section_count
expect "the active bar's section names its id and version" yes layer_has "$(section_of vgs.bar)"
expect_poll "the active bar's toggle is bound to SUPER+SHIFT+SPACE" '[[65, "SPACE", "HL.Dispatcher(global)", "vgs.bar:toggle"]]' active_bar_binds
expect_poll "the nested instance holds no other vgs bind than Plugins' SUPER+PERIOD, System Settings' SUPER+COMMA and Windows' SUPER+CTRL+G" '[[64, "COMMA", "HL.Dispatcher(global)", "vgs.system:toggle"], [64, "PERIOD", "HL.Dispatcher(global)", "vgs.settings:toggle"], [68, "G", "HL.Dispatcher(global)", "vgs.windows:group-lock"]]' vgs_binds
expect "the nested configuration, the floating TUIs' window rules included, holds no error" '[]' hypr_reload_errors

hyprland_app_saved=false
hyprland_main_saved=false
hyprland_key_saved=false
hyprland_restore_appearance() {
  [[ $hyprland_app_saved == true ]] || return 0
  cp -- "$sandbox/shell-before-appearance.json" "$user_config.next" && mv -T -- "$user_config.next" "$user_config" || return
  hyprland_app_saved=false
}
hyprland_restore_main_config() {
  [[ $hyprland_main_saved == true ]] || return 0
  cp -- "$sandbox/shell-before-hyprland.json" "$user_config.next" && mv -T -- "$user_config.next" "$user_config" || return
  hyprland_main_saved=false
}
hyprland_restore_key_manifest() {
  cp -- "$sandbox/probe-before-keycode.json" "$probe_manifest.next" && mv -T -- "$probe_manifest.next" "$probe_manifest"
}
hyprland_restore_key_config() {
  cp -- "$sandbox/shell-before-keycode.json" "$user_config.next" && mv -T -- "$user_config.next" "$user_config" || return
  hyprland_key_saved=false
}
hyprland_abandon_config() {
  local status=0
  if [[ $hyprland_key_saved == true ]]; then
    hyprland_restore_key_manifest || status=1
    if [[ $hyprland_main_saved != true ]]; then hyprland_restore_key_config || status=1; fi
  fi
  hyprland_restore_main_config || status=1
  hyprland_restore_appearance || status=1
  return "$status"
}
smoke_row_abandon=(hyprland_abandon_config)
cp -- "$user_config" "$sandbox/shell-before-appearance.json"
hyprland_app_saved=true
expect "enabling the themes plugin for the appearance rows is allowed" ok ipc shell setPluginEnabled vgs.themes true
probe_theme="$home/.config/vgshell/themes/hyprland-probe"
mkdir -p "$probe_theme"
cat >"$probe_theme/theme.json" <<'JSON'
{
  "schemaVersion": 1,
  "name": "hyprland-probe",
  "tokens": {
    "hyprland": {
      "border": { "size": 4 },
      "window": { "radius": 8 },
      "motion": { "preset": "snappy" }
    }
  }
}
JSON
set_appearance "$own_hyprland"
expect "the shell reloads Use my Hyprland value for borders and radius for the baseline" ok ipc shell reloadConfig
expect_poll "the effective config keeps the user's own borders and radius for the baseline" "$own_hyprland" appearance_members
expect_poll "with the user's own values the layer writes no border size" no layer_matches '^[[:space:]]*border_size ='
expect_poll "with the user's own values the layer writes no window rounding" no layer_matches '^[[:space:]]*rounding ='
# The layer's file save precedes its asynchronous compositor reload.
# Restoration keeps the independent defaults even if this wait fails.
expect_poll "the own-value border baseline is Hyprland's default" 1 hypr_option general:border_size
expect_poll "the own-value radius baseline is Hyprland's default" 0 hypr_option decoration:rounding
motion_before="$(animation_leaf windows)" || fail "the nested windows animation baseline is readable"
expect "the own-value motion baseline has no VGS curve" no animation_curve vgsSnappy
expect "the own-value appearance baseline holds no configuration error" '[]' hypr_reload_errors
# A user's own border size after the loading line applies while the border
# group is off, and the theme's holds over it while the group is on.
# Control run on 2026-10-05, host cachy: a source_tree copy of the shell
# whose layer writes the groups where the file loads, not in the callback,
# failed "the theme border size holds over the user's later line", reading 7.
printf '%s\n' 'hl.config({ general = { border_size = 7 } })' >>"$hypr_lua"
expect "the nested instance reloads with the user's border size" ok hypr reload config-only
expect_poll "with the border group off the user's border size applies" 7 hypr_option general:border_size
set_appearance '{}'
expect "the shell reloads with borders and radius Set by theme" ok ipc shell reloadConfig
expect_poll "the effective config holds no Appearance value" '{}' appearance_members
expect "the Hyprland probe package applies" "ok theme=hyprland-probe" applied hyprland-probe
expect_poll "the theme border size holds over the user's later line" 4 hypr_option general:border_size
expect_poll "the theme corner radius reaches Hyprland" 8 hypr_option decoration:rounding
expect "the theme border and radius hold no configuration error" '[]' hypr_reload_errors
set_appearance "$own_hyprland"
expect "the shell reloads Use my Hyprland value for borders and radius" ok ipc shell reloadConfig
expect_poll "the effective config keeps the user's own borders and radius" "$own_hyprland" appearance_members
# Control run on 2026-09-29: a source_tree copy of the shell whose
# HyprlandLayer.js forced borders and radius enabled for these values
# failed the two restore rows below, reading 4 and 8 instead of 1 and 0.
expect_poll "Use my Hyprland value for the border removes the border size line" no layer_matches '^[[:space:]]*border_size ='
expect_poll "Use my Hyprland value for the radius removes the window rounding line" no layer_matches '^[[:space:]]*rounding ='
expect_poll "Use my Hyprland value for the border leaves the user's border size" 7 hypr_option general:border_size
restore_hypr_lua || fail "hyprland.lua is put back after the user's border size"
expect "the nested instance reloads without the user's border size" ok hypr reload config-only
expect_poll "without the user's line the border size is Hyprland's own" 1 hypr_option general:border_size
expect_poll "Use my Hyprland value for the radius leaves Hyprland's own rounding" 0 hypr_option decoration:rounding
expect "the user's own appearance holds no configuration error" '[]' hypr_reload_errors
set_appearance "$own_motion"
expect "the shell reloads with window animations on" ok ipc shell reloadConfig
expect_poll "the effective config moves windows with the shell's motion" "$own_motion" appearance_members
expect_poll "window animations on writes the VGS snappy curve" yes animation_curve vgsSnappy
expect_poll "window animations on writes the windows preset" '{"bezier": "vgsSnappy", "enabled": true, "overridden": true, "speed": 1.8, "style": ""}' animation_leaf windows
expect "the motion preset holds no configuration error" '[]' hypr_reload_errors
expect "vgs applies with window animations on for the smooth preset" "ok theme=vgs" applied vgs
expect_poll "the default smooth preset writes its curve" yes animation_curve vgsEaseOutQuint
expect_poll "the default smooth preset writes the windows leaf" '{"bezier": "vgsEaseOutQuint", "enabled": true, "overridden": true, "speed": 3.79, "style": ""}' animation_leaf windows
expect "the smooth preset holds no configuration error" '[]' hypr_reload_errors
set_appearance "$own_hyprland"
expect "the shell reloads with window animations off" ok ipc shell reloadConfig
expect_poll "window animations off removes the windows animation line" no layer_matches '^[[:space:]]*hl\.animation\(\{ leaf = "windows"'
expect_poll "window animations off restores the windows animation leaf" "$motion_before" animation_leaf windows
hyprland_restore_appearance
expect "the shell reloads the restored theme settings" ok ipc shell reloadConfig
expect "vgs applies after the Hyprland appearance probe" "ok theme=vgs" applied vgs
rm -rf -- "$probe_theme"

# The floating TUIs' window rules: a window of each class floats, centred
# on the work area, at its rule's size and never outside the work area,
# at the sandbox's own mode, on a large output and on a small one.
tui_fit_rows "at the sandbox's own mode"
# A floating TUI that asks to be maximized once it maps, as kitty 0.49.2
# answers the rule's configure when it remembers a maximized window, keeps
# its rule's size: the rule suppresses the request, read right after the
# compositor has handled it, on each of three opens in a row.
for tui_open in 1 2 3; do
  if open_tui org.vgs.tui maximized; then
    expect "open $tui_open: an org.vgs.tui window that asks to be maximized is not" "org.vgs.tui fullscreen=0" tui_fullscreen "$tui_pid"
    geometry expect_poll "open $tui_open: an org.vgs.tui window that asks to be maximized fits the work area at its rule's size, centred" '[]' tui_fits "$tui_pid" org.vgs.tui
    close_tui "open $tui_open: the maximize-asking org.vgs.tui helper exits 0 on SIGTERM"
    expect_poll "open $tui_open: the maximize-asking org.vgs.tui window is gone" clients=0 tui_floating "$tui_pid"
  else
    fail "open $tui_open: the toplevel helper maps an org.vgs.tui window that asks to be maximized"
  fi
done
# Control: the same rule without its suppressed maximize, for its own
# class, grants the request by the same read.
if tui_control="$(tui_control_rule)"; then
  printf '%s\n' "$tui_control" >>"$hypr_lua"
  expect "the nested instance reloads with the control TUI rule without configuration errors" '[]' hypr_reload_errors
  tui_control_opened=false
  if open_tui org.vgs.tui.control maximized; then
    tui_control_opened=true
    expect "control: a window under the rule without its suppressed maximize is maximized" "org.vgs.tui.control fullscreen=1" tui_fullscreen "$tui_pid"
    close_tui "control: the maximized org.vgs.tui.control helper exits 0 on SIGTERM"
  else
    fail "control: the toplevel helper maps an org.vgs.tui.control window that asks to be maximized"
  fi
  restore_hypr_lua || fail "hyprland.lua is put back after the maximize control"
  expect "the nested instance reloads the consent-wired hyprland.lua after the maximize control" ok hypr reload config-only
  [[ $tui_control_opened == false ]] || expect_poll "control: the org.vgs.tui.control window is gone" clients=0 tui_floating "$tui_pid"
else
  fail "control: the layer's vgs:tui rule yields a rule without its suppressed maximize: $tui_control"
fi
tui_monitor="$(first_name)" || fail "the first monitor's name is unreadable"
tui_base_mode="$(first_mode)" || fail "the first monitor's mode is unreadable"
hold_mode "the nested compositor holds $tui_monitor at 3008x1692 for the floating TUIs" "$tui_monitor" 3008x1692
tui_fit_rows "on a 3008x1692 output" 3008x1692 unclamped
release_mode "the nested compositor gives $tui_monitor its own mode after 3008x1692" "$tui_monitor" "$tui_base_mode"
hold_mode "the nested compositor holds $tui_monitor at 1440x900 for the floating TUIs" "$tui_monitor" 1440x900
# Updates' real content floor fits inside the laptop's gutters. The old
# 54-row floor filled the work area and made this read h=edge.
geometry expect_poll "a tall TUI leaves desktop above and below on px13" "w=own h=own" tui_area "monitor:$tui_monitor" org.vgs.tui.tall 1440x900
tui_fit_rows "on a 1440x900 output" 1440x900
release_mode "the nested compositor gives $tui_monitor its own mode after 1440x900" "$tui_monitor" "$tui_base_mode"
# A rule disabled by name after the line stops floating its class alone.
printf '%s\n' 'hl.window_rule({ name = "vgs:tui", enabled = false })' >>"$hypr_lua"
expect "the nested instance reloads with vgs:tui disabled without configuration errors" '[]' hypr_reload_errors
for tui in "org.vgs.tui false" "org.vgs.tui.wide true"; do
  read -r tui_class tui_want <<<"$tui"
  if open_tui "$tui_class"; then
    expect_poll "with vgs:tui disabled a $tui_class window has floating=$tui_want" "$tui_class floating=$tui_want" tui_floating "$tui_pid"
    close_tui "the $tui_class helper exits 0 on SIGTERM with vgs:tui disabled"
  else
    fail "the toplevel helper maps a $tui_class window with vgs:tui disabled"
  fi
done
restore_hypr_lua || fail "hyprland.lua is put back after the floating TUI rows"
expect "the nested instance reloads the consent-wired hyprland.lua after the floating TUI rows" ok hypr reload config-only
expect "the vgs package applies for the Hyprland rows" "ok theme=vgs" applied vgs
if vgs_accent="$(resolved_token themes/vgs palette.accent)"; then
  expect_poll "the nested active border takes the vgs accent" "$(gradient_of "$vgs_accent")" hypr_gradient general:col.active_border
else
  fail "the judge resolves palette.accent for the vgs package"
fi

# Enabled plugins' sections. shell.json is kept first, so the row can put
# it back with both plugins disabled.
cp -- "$user_config" "$sandbox/shell-before-hyprland.json"
hyprland_main_saved=true
expect "enabling the launcher for the Hyprland rows is allowed" ok ipc shell setPluginEnabled vgs.launcher true
expect "enabling the notifications for the Hyprland rows is allowed" ok ipc shell setPluginEnabled vgs.notifications true
expect_poll "both plugins' binds reach the nested instance" "$both_binds" vgs_binds
expect "the launcher's section names its id and version" yes layer_has "$(section_of vgs.launcher)"
expect "the notifications' section names its id and version" yes layer_has "$(section_of vgs.notifications)"
expect "the launcher's blur rule is written" yes layer_has 'hl.layer_rule({ name = "vgs.launcher:overlay", match = { namespace = "^vgs:overlay$" }, blur = true, ignore_alpha = 0.6 })'
expect "the notifications' blur rule is written" yes layer_has 'hl.layer_rule({ name = "vgs.notifications:layer", match = { namespace = "^vgs:layer$" }, blur = true, ignore_alpha = 0.6 })'
expect "the notifications' panel blur rule is written" yes layer_has 'hl.layer_rule({ name = "vgs.notifications:panel", match = { namespace = "^vgs:panel$" }, blur = true, ignore_alpha = 0.6 })'
expect "the configuration with both sections holds no error" '[]' hypr_reload_errors
expect "no plugin reports a Hyprland problem" '[]' hypr_problems

# Each vgs bind is registered once in its submap after a shell restart and
# after a full Hyprland reload: the reload clears every bind and runs
# hyprland.lua, so the layer, once, in a new Lua state. The layer file is
# removed and
# Hyprland reloaded while no shell runs, so the binds the census reads after
# the restart are the ones the restarted shell's own write and reload made.
once_census='["default vgs.bar:toggle x1", "default vgs.launcher:toggle x1", "default vgs.notifications:act x1", "default vgs.notifications:inbox x1", "default vgs.notifications:mark-read x1", "default vgs.settings:toggle x1", "default vgs.system:toggle x1", "default vgs.windows:group-lock x1", "vgs:capture vgs.bar:toggle x1", "vgs:capture vgs.launcher:toggle x1", "vgs:capture vgs.notifications:act x1", "vgs:capture vgs.notifications:inbox x1", "vgs:capture vgs.notifications:mark-read x1", "vgs:capture vgs.settings:toggle x1", "vgs:capture vgs.system:toggle x1", "vgs:capture vgs.windows:group-lock x1", "vgs:passthrough vgs:passthrough-cancel x1", "vgs:selection vgs.bar:toggle x1", "vgs:selection vgs.launcher:toggle x1", "vgs:selection vgs.notifications:act x1", "vgs:selection vgs.notifications:inbox x1", "vgs:selection vgs.notifications:mark-read x1", "vgs:selection vgs.settings:toggle x1", "vgs:selection vgs.system:toggle x1", "vgs:selection vgs.windows:group-lock x1", "vgs:selection vgs:selection-cancel x4"]'
expect_poll "before the restart each vgs bind is registered once in its submap" "$once_census" bind_census
if stop_shell; then
  rm -- "${hypr_layer:?}"
  expect "the nested instance reloads with no layer file before the restart" ok hypr reload config-only
  expect_poll "with no layer file the nested instance holds no vgs bind" '[]' bind_census
  if start_shell "$repo" "$sandbox/hyprland-restart.log"; then
    expect_poll "after a shell restart each vgs bind is registered once in its submap" "$once_census" bind_census
    expect "the nested instance answers a full reload after the shell restart" ok hypr reload
    expect_poll "after the shell restart and a full reload each vgs bind is registered once in its submap" "$once_census" bind_census
    expect "the restarted and reloaded configuration holds no error" '[]' hypr_reload_errors
  else
    fail "the shell starts again for the bind census"
  fi
else
  fail "the shell stops for the bind census"
fi
# Control: a second loading line runs the layer twice in one configuration
# generation, and the census reads each bind twice.
printf '%s\n' "$wire_line" >>"$hypr_lua"
expect "the nested instance reloads with the layer loaded twice" ok hypr reload config-only
expect_poll "control: a layer run twice in one generation registers each vgs bind twice" '["default vgs.bar:toggle x2", "default vgs.launcher:toggle x2", "default vgs.notifications:act x2", "default vgs.notifications:inbox x2", "default vgs.notifications:mark-read x2", "default vgs.settings:toggle x2", "default vgs.system:toggle x2", "default vgs.windows:group-lock x2", "vgs:capture vgs.bar:toggle x2", "vgs:capture vgs.launcher:toggle x2", "vgs:capture vgs.notifications:act x2", "vgs:capture vgs.notifications:inbox x2", "vgs:capture vgs.notifications:mark-read x2", "vgs:capture vgs.settings:toggle x2", "vgs:capture vgs.system:toggle x2", "vgs:capture vgs.windows:group-lock x2", "vgs:passthrough vgs:passthrough-cancel x2", "vgs:selection vgs.bar:toggle x2", "vgs:selection vgs.launcher:toggle x2", "vgs:selection vgs.notifications:act x2", "vgs:selection vgs.notifications:inbox x2", "vgs:selection vgs.notifications:mark-read x2", "vgs:selection vgs.settings:toggle x2", "vgs:selection vgs.system:toggle x2", "vgs:selection vgs.windows:group-lock x2", "vgs:selection vgs:selection-cancel x8"]' bind_census
restore_hypr_lua || fail "hyprland.lua is put back after the bind census control"
expect "the nested instance reloads the consent-wired hyprland.lua after the bind census control" ok hypr reload config-only
expect_poll "with one loading line again each vgs bind is registered once in its submap" "$once_census" bind_census
# A user's own unbind after the line removes a bind the layer made: the
# layer loaded first, so the bind exists when the unbind runs.
printf '%s\n' 'hl.unbind("SUPER + SPACE")' >>"$hypr_lua"
expect "the nested instance reloads with the user's unbind" ok hypr reload config-only
expect_poll "a user's unbind after the line removes the launcher's key and leaves the others" '[false, true, true]' default_binds vgs.launcher:toggle vgs.bar:toggle vgs.notifications:inbox
expect "the user's unbind holds no configuration error" '[]' hypr_reload_errors
restore_hypr_lua || fail "hyprland.lua is put back after the user's unbind"
expect "the nested instance reloads without the user's unbind" ok hypr reload config-only
expect_poll "without the unbind each vgs bind is registered once in its submap" "$once_census" bind_census

# Each bind reaches its plugin. wtype types on a virtual keyboard with
# keycodes of its own, which a bind resolves only by keysym, so the sandbox
# user's settings after the line turn that on.
printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$hypr_lua"
expect "the nested instance reloads with binds resolved by keysym" ok hypr reload config-only
expect "no launcher surface shows before SUPER+SPACE" 0 layer_count vgs:overlay
press_super space || fail "typing SUPER+SPACE failed"
expect_poll "SUPER+SPACE opens the launcher" 1 layer_count vgs:overlay
press_super space || fail "typing SUPER+SPACE again failed"
expect_poll "SUPER+SPACE closes the launcher again" 0 layer_count vgs:overlay
expect "the inbox is closed before SUPER+N" '""' inbox_mode
press_super n || fail "typing SUPER+N failed"
expect_poll "SUPER+N opens the inbox" '"inbox"' inbox_mode
press_super n || fail "typing SUPER+N again failed"
expect_poll "SUPER+N closes the inbox again" '""' inbox_mode

# The shared fixture stays neutral for the earlier Settings and capability
# rows. Only this row adds its bind, then restores both borrowed files and
# the enabled state before continuing with the other plugins.
probe_manifest="$home/.config/vgshell/plugins/acme.probe/manifest.json"
probe_enabled_before="$(plugin_enabled acme.probe)"
cp -- "$probe_manifest" "$sandbox/probe-before-keycode.json"
cp -- "$user_config" "$sandbox/shell-before-keycode.json"
hyprland_key_saved=true
python3 - "$probe_manifest" <<'PY'
import json, os, sys
path = sys.argv[1]
with open(path) as source:
    manifest = json.load(source)
manifest["hyprland"] = {"binds": [{"shortcut": "ping", "key": "SUPER+code:108"}]}
with open(path + ".next", "w") as output:
    json.dump(manifest, output)
os.replace(path + ".next", path)
PY
rescan "rescanning the row-owned keycode bind is allowed"
expect "enabling the shortcut key fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
expect_poll "the fixture reads its manifest keycode" '{"ping":"SUPER+code:108"}' fixture_keys
# Hyprland 0.57 exposes the parsed keycode and handler in binds -j.
expect_poll "the nested instance registers the fixture keycode bind" '[[64, "", 108, "HL.Dispatcher(global)"]]' fixture_bind
expect "the layer binds the fixture by keycode" yes layer_has 'hl.bind("SUPER + code:108", hl.dsp.global("acme.probe:ping"), { description = "acme.probe:ping" })'
set_keys '{"acme.probe": {"ping": "shift+super+CODE:00108", "ghost": "SUPER+F8"}}'
expect_poll "the same fixture reads the normalized rebound keycode" '{"ping":"SUPER+SHIFT+code:108"}' fixture_keys
expect_poll "the rebound keycode reaches the nested compositor" '[[65, "", 108, "HL.Dispatcher(global)"]]' fixture_bind
expect "the rebound layer keeps the lower-case code prefix" yes layer_has 'hl.bind("SUPER + SHIFT + code:108", hl.dsp.global("acme.probe:ping"), { description = "acme.probe:ping" })'
expect "a plugin mutation cannot change effective keys" '{"ping":"SUPER+SHIFT+code:108"}' probe mutate-keys
expect "the nested keycode configuration holds no error" '[]' hypr_reload_errors
set_keys '{"acme.probe": {"ping": null}}'
expect_poll "the fixture reads a null unbinding" '{"ping":null}' fixture_keys
expect_poll "the null unbinding removes the nested bind" '[]' fixture_bind
set_keys '{"acme.probe": {"ping": "SUPER+SPACE"}}'
expect_poll "the fixture wins the conflict by plugin id" '{"ping":"SUPER+SPACE"}' fixture_keys
expect_poll "the layer reports the same conflict as the key read" '["hyprland: SUPER+SPACE for vgs.launcher:toggle skipped: already bound by acme.probe"]' hypr_problems
set_keys '{"acme.probe": {}}'
expect_poll "removing the override restores the manifest key" '{"ping":"SUPER+code:108"}' fixture_keys
expect "disabling the shortcut fixture is allowed" ok ipc shell setPluginEnabled acme.probe false
expect_poll "the disabled fixture bind leaves the nested compositor" '[]' fixture_bind
hyprland_restore_key_manifest
rescan "rescanning the restored neutral fixture is allowed"
hyprland_restore_key_config
expect "the fixture manifest is restored byte for byte" same bash -c 'cmp -s -- "$1" "$2" && echo same' _ "$sandbox/probe-before-keycode.json" "$probe_manifest"
expect "the fixture configuration is restored byte for byte" same bash -c 'cmp -s -- "$1" "$2" && echo same' _ "$sandbox/shell-before-keycode.json" "$user_config"
expect_poll "the fixture's original enabled state is restored" "$probe_enabled_before" plugin_enabled acme.probe
if [[ $probe_enabled_before == True ]]; then
  expect_poll "the restored fixture reads no declared keys" '{}' fixture_keys
fi
expect_poll "the restored neutral fixture has no compositor bind" '[]' fixture_bind

# A rebind, an unbind and a name no bind declares, in shell.json.
set_keys '{"vgs.launcher": {"toggle": "super+alt+space", "nope": "SUPER+F9"}, "vgs.notifications": {"inbox": null}}'
expect_poll "a shell.json rebind and unbind reach the nested instance" "$rebound" vgs_binds
expect "the unbound shortcut is a comment in the layer" yes layer_has "-- unbound vgs.notifications:inbox: no key is set"
expect "listPlugins reports the key name no bind declares" '["hyprland: shell.json keys.nope names no bind of vgs.launcher"]' hypr_problems

# One key for two plugins: the first by id keeps it.
set_keys '{"vgs.launcher": {"toggle": "SUPER+ALT+SPACE"}, "vgs.notifications": {"inbox": "ALT+SUPER+SPACE"}}'
expect_poll "listPlugins reports the key the later plugin lost" '["hyprland: SUPER+ALT+SPACE for vgs.notifications:inbox skipped: already bound by vgs.launcher"]' hypr_problems
expect "the lost bind is a skipped comment in the layer" yes layer_has "-- skipped SUPER+ALT+SPACE: already bound by vgs.launcher"
expect_poll "the nested instance binds the key to the first plugin alone" "$rebound" vgs_binds

# A disabled plugin's section leaves the layer.
expect "disabling the notifications for the Hyprland rows is allowed" ok ipc shell setPluginEnabled vgs.notifications false
expect_poll "a disabled plugin's section leaves the layer" no layer_has "$(section_of vgs.notifications)"
expect "the enabled plugin's section stays" yes layer_has "$(section_of vgs.launcher)"
expect_poll "the disabled plugin's conflict is no longer reported" '[]' hypr_problems

# The border colours follow a theme apply: an installed copy of the
# catalog's flexoki-light, removed once vgs applies again.
if light_accent="$(resolved_token themes/catalog/flexoki-light palette.accent)" && plant_flexoki_light "$home/.config/vgshell/themes"; then
  expect "the flexoki-light package applies" "ok theme=flexoki-light" applied flexoki-light
  expect_poll "the nested active border follows the flexoki-light accent" "$(gradient_of "$light_accent")" hypr_gradient general:col.active_border
  expect "vgs applies again" "ok theme=vgs" applied vgs
  expect_poll "the nested active border follows the vgs accent again" "$(gradient_of "$vgs_accent")" hypr_gradient general:col.active_border
else
  fail "the judge resolves palette.accent for the flexoki-light package, and its copy is installed"
fi
rm -rf -- "${home:?}/.config/vgshell/themes/flexoki-light"

# The runner's verbs: render writes a removed layer again, and the line is
# what loads the layer.
hyprland_publisher_state() {
  ipc smoke hyprlandReadiness | py_reply 'import json,sys
d=json.load(sys.stdin)
print(json.dumps([d.get(k) for k in ("available", "admitted", "currentPlan", "writerPhase", "resolvingKeys")]))'
}
expect_poll "the current admitted layer and resolver are idle before forced render" \
  '[true, true, true, "idle", false]' hyprland_publisher_state
rm -- "$hypr_layer"
expect "vgshell hypr render is answered ok" ok vgshell_run hypr render
expect_poll "render writes the removed layer again" yes layer_has "$(section_of vgs.launcher)"
expect "vgshell hypr unwire removes the line" "ok hypr=unwired path=$hypr_lua" vgshell_run hypr unwire
expect "the nested instance reloads without the line" ok hypr reload config-only
expect_poll "without the line the nested instance holds no vgs bind" '[]' vgs_binds
expect "vgshell hypr wire keeps the line again" "ok hypr=wired path=$hypr_lua" vgshell_run hypr wire
expect "the line is first again" "$wire_line" head -n 1 -- "$hypr_lua"
expect "the nested instance reloads with the line" ok hypr reload config-only
expect_poll "with the line the launcher's bind is back" "$rebound_alone" vgs_binds

# Leave the sandbox as the row found it: shell.json as before the row, which
# disables both plugins again, and hyprland.lua as the consent row left it.
hyprland_restore_main_config
expect_poll "the launcher is disabled again" False plugin_enabled vgs.launcher
expect_poll "the notifications are disabled again" False plugin_enabled vgs.notifications
expect_poll "the shared fixture keeps its original enabled state after the Hyprland rows" "$probe_enabled_before" plugin_enabled acme.probe
restore_hypr_lua || fail "hyprland.lua is put back after the Hyprland rows"
expect "the nested instance reloads the consent-wired hyprland.lua" ok hypr reload config-only
expect_poll "the nested instance holds no vgs bind after the Hyprland rows but Plugins' SUPER+PERIOD, System Settings' SUPER+COMMA and Windows' SUPER+CTRL+G" '[[64, "COMMA", "HL.Dispatcher(global)", "vgs.system:toggle"], [64, "PERIOD", "HL.Dispatcher(global)", "vgs.settings:toggle"], [68, "G", "HL.Dispatcher(global)", "vgs.windows:group-lock"]]' vgs_binds
expect "the configuration after the Hyprland rows holds no error" '[]' hypr_reload_errors
smoke_row_abandon=()
