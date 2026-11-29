# Capture > Record > Picker, then a screen, on a nested output at transform
# 1, through the real capture service and worker, the VGS share picker,
# xdph, the public portal and gpu-screen-recorder on the world's bus with a
# PipeWire of the row's own. Choices go through the service's share-choice
# IPC. The worker hands the screen to Display mode (VGS-2242): the portal's
# recorder is gone before xdph starts a stream, xdph keeps no session, and
# the next recorder gets record-output's argv for the picked output and the
# same file. That recorder cannot record here: gpu-screen-recorder's
# monitor capture looks the name up among DRM connectors (6.1.6
# src/recorder/capture_setup.c validate_monitor_get_valid), which a nested
# output is not, so it ends with `display "NAME" not found`, the job with
# its Recording failed to start notice, and only its private recorder log
# is left, linked from that notice. Controls: a
# tree whose ShareSession answers the picker as before records the
# portal's stream sideways and fails the hand-off reading; its last frame
# is kept as $smoke_log_dir/picked-screen/control.png. A share another
# app opened before the job launched gets its Start answer with its stream
# and hands nothing off; the job's own picker is cancelled before reading
# the app's frame. A tree that hands off any request's screen fails that.
# No latency ceiling. State readbacks poll every 200 ms through expect_poll.
# loads: bin/vgshell-share-picker bin/vgshell bin/lib/owned-group.py bin/lib/qml-library.js -- a load past a process the row runs, or a copy
# loads: shell/Hosts/AppWindow.qml shell/Hosts/SummonHost.qml shell/Hosts/PluginSlot.qml shell/Hosts/ServiceHost.qml shell/Commons/* -- a startup file the row observes
# loads: scripts/smoke/fixtures/share-picker/client.conf scripts/smoke/fixtures/share-picker/run-picker.py scripts/smoke/fixtures/share-picker/sheets.py -- a fixture a harness function the row calls starts or reads
# loads: scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- the mutation owner loads the shared source reader from its parent directory
set -euo pipefail
for ps_required in /usr/lib/xdg-desktop-portal /usr/lib/xdg-desktop-portal-hyprland /usr/lib/xdg-permission-store /usr/bin/gpu-screen-recorder; do
  if [[ ! -x $ps_required ]]; then not_measured picked-screen missing="$ps_required"; return 0; fi
done
if ! pkg-config --exists libpipewire-0.3 wayland-client || ! command -v ffmpeg >/dev/null || ! python3 -c 'from PIL import Image' >/dev/null 2>&1; then
  not_measured picked-screen missing=recording-tools; return 0
fi
ps_world="$sandbox/picked-screen"
ps_fixture="$source_repo/scripts/smoke/fixtures/share-picker"
ps_out="$smoke_log_dir/picked-screen"
mkdir -p -- "$ps_world" "$ps_out"
ps_output=VGS-2242-OUT
cp -- "$home/.config/vgshell/shell.json" "$ps_world/shell.saved"
# The mark paints its quadrants red, green, blue and yellow from the top
# left, so any turn or mirror of a frame moves them.
python3 - "$repo/scripts/smoke/toplevel/toplevel.c" "$ps_world/mark.c" <<'PY'
import pathlib, sys
text = pathlib.Path(sys.argv[1]).read_text()
old = 'for (size_t i = 0; i < size / 4; i++) pixels[i] = 0xff336699;'
assert text.count(old) == 1
new = ('for (int32_t y = 0; y < height; y++) for (int32_t x = 0; x < width; x++) pixels[(size_t)y * (size_t)width + (size_t)x] = '
       'y < height / 2 ? (x < width / 2 ? 0xffff0000u : 0xff00ff00u) : (x < width / 2 ? 0xff0000ffu : 0xffffff00u);')
pathlib.Path(sys.argv[2]).write_text(text.replace(old, new, 1))
PY
cc -Wall -Wextra -Werror "$ps_world/mark.c" "$sandbox/xdg-shell-protocol.c" -I"$sandbox" -o "$ps_world/mark" $(pkg-config --cflags --libs wayland-client) || { fail "picked-screen: mark build failed"; return 0; }
cc -Wall -Wextra -Werror "$ps_fixture/consume.c" -o "$ps_world/consume" $(pkg-config --cflags --libs libpipewire-0.3) || { fail "picked-screen: consumer build failed"; return 0; }
ps_state="$(mktemp -d "$ps_world/state.XXXXXX")"
ps_portal_dir="$home/.config/xdg-desktop-portal"
ps_portal_dir_owned=false
ps_output_armed=false
ps_lua_changed=false
declare -A ps_saved_files=()
ps_keep_file() { # PATH BACKUP_NAME
  local path="$1" saved="$ps_state/$2"
  if [[ -d $path && ! -L $path ]]; then
    printf 'picked-screen: expected a file at %s\n' "$path" >&2
    return 1
  fi
  if [[ -e $path || -L $path ]]; then cp -a -- "$path" "$saved" || return; fi
  ps_saved_files["$path"]="$saved"
}
ps_output_state() {
  hypr -j monitors all | py_reply 'import json,sys; print("present" if any(m["name"] == sys.argv[1] for m in json.load(sys.stdin)) else "absent")' "$ps_output"
}
ps_remove_output() {
  local state reply
  state="$(ps_output_state)" || return
  case "$state" in
    absent)
      [[ ${1:-} != required ]] || { printf 'absent\n'; return 1; }
      printf 'ok\n' ;;
    present)
      reply="$(hypr output remove "$ps_output")" || return
      printf '%s\n' "$reply"
      [[ $reply == ok ]] ;;
    *) return 1 ;;
  esac
}
ps_restore() {
  local path saved reply status=0
  if [[ $ps_output_armed == true ]]; then
    if ps_remove_output >/dev/null; then ps_output_armed=false; else status=1; fi
  fi
  if [[ $ps_lua_changed == true ]]; then
    if hypr_lua_restore picked-screen && reply="$(hypr reload config-only)" && [[ $reply == ok ]]; then
      ps_lua_changed=false
    else
      printf 'picked-screen: Lua restoration or reload failed\n' >&2
      status=1
    fi
  fi
  for path in "${!ps_saved_files[@]}"; do
    saved="${ps_saved_files[$path]}"
    if [[ -e $saved || -L $saved ]]; then
      mv -T -- "$saved" "$path" || { status=1; continue; }
    else
      rm -f -- "$path" || { status=1; continue; }
    fi
    unset 'ps_saved_files[$path]'
  done
  if [[ $ps_portal_dir_owned == true ]]; then
    if rmdir -- "$ps_portal_dir"; then ps_portal_dir_owned=false; else status=1; fi
  fi
  user_config_restore "$ps_world/shell.saved" || status=1
  return "$status"
}
if [[ -L $ps_portal_dir || -L $devices_dir/replies/systemctl.json ]]; then
  fail "picked-screen: portal configuration or systemctl reply is a symlink"
  return 1
fi
if [[ $(ps_output_state) != absent ]]; then
  fail "picked-screen: the output name is occupied or unreadable: $ps_output"
  return 1
fi
smoke_row_abandon=(ps_restore)
# The worker's recorder: the real one for every target, each call's argv
# written to calls.jsonl first.
ps_keep_file "$shim/gpu-screen-recorder" recorder
ps_calls="$ps_world/calls.jsonl"
# loads: scripts/smoke/rows/picked-screen.sh -- the stand-in this writes imports only the standard library
cat >"$ps_state/recorder.next" <<PY
#!/usr/bin/env python3
import json, os, sys
with open("$ps_calls", "a") as log:
    log.write(json.dumps({"pid": os.getpid(), "args": sys.argv[1:]}) + "\\n")
os.execv("/usr/bin/gpu-screen-recorder", ["/usr/bin/gpu-screen-recorder", *sys.argv[1:]])
PY
chmod 755 -- "$ps_state/recorder.next"
mv -T -- "$ps_state/recorder.next" "$shim/gpu-screen-recorder"
# The picker's probe reads the portal active and started after its file.
ps_keep_file "$devices_dir/replies/systemctl.json" systemctl.json
device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' --user show --property=LoadState --property=ActiveState xdg-desktop-portal-hyprland.service
if [[ ! -e $shim/busctl && ! -L $shim/busctl ]]; then
  ps_keep_file "$shim/busctl" busctl
  printf '#!/usr/bin/env bash\nexec %q -c %q\n' "$(command -v python3)" 'import time; print("t %d" % (time.time_ns() // 1000))' >"$ps_state/busctl.next"
  chmod 755 -- "$ps_state/busctl.next"
  mv -T -- "$ps_state/busctl.next" "$shim/busctl"
fi
if [[ ! -d $ps_portal_dir ]]; then
  mkdir -- "$ps_portal_dir"
  ps_portal_dir_owned=true
fi
ps_keep_file "$ps_portal_dir/portals.conf" portals.conf
printf '[preferred]\ndefault=hyprland\n' >"$ps_state/portals.conf.next"
mv -T -- "$ps_state/portals.conf.next" "$ps_portal_dir/portals.conf"
ps_keep_file "$home/.config/hypr/xdph.conf" xdph.conf
ps_pw_dir="$rt_dir/picked-screen-pipewire"
mkdir -m 700 -- "$ps_pw_dir"
ps_env=("${shell_env[@]}" PATH="$shell_start_path" XDG_CURRENT_DESKTOP=Hyprland PIPEWIRE_RUNTIME_DIR="$ps_pw_dir" PIPEWIRE_REMOTE=pipewire-0 PIPEWIRE_CONFIG_DIR="$ps_fixture")
spawn "$ps_out/pipewire.log" "${ps_env[@]}" pipewire -c "$ps_fixture/pipewire.conf"
ps_pw_pid="$spawn_pid"
ps_pw_ready() { [[ -S $ps_pw_dir/pipewire-0 && -S $ps_pw_dir/pipewire-0-manager ]] && echo ready || echo pending; }
expect_poll "picked-screen: the row's PipeWire owns its socket" ready ps_pw_ready
spawn "$ps_out/permission-store.log" "${ps_env[@]}" /usr/lib/xdg-permission-store
ps_perm_pid="$spawn_pid"
ps_name() { "${ps_env[@]}" gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner "$1"; }
# A fresh xdph per round reads the round's tree's picker, as xdph reads its
# file once at start.
ps_xdph_pid="" ps_portal_pid="" ps_xdph_log=""
ps_portal_start() { # LABEL TREE
  local picker
  picker="$(realpath -- "$2/bin/vgshell-share-picker")" || return
  printf 'screencopy {\n    custom_picker_binary = %s\n}\n' "$picker" >"$ps_state/xdph.conf.next" || return
  mv -T -- "$ps_state/xdph.conf.next" "$home/.config/hypr/xdph.conf" || return
  ps_xdph_log="$ps_out/xdph-$1.log"
  spawn_display "$ps_xdph_log" "${ps_env[@]}" -- /usr/lib/xdg-desktop-portal-hyprland --verbose
  ps_xdph_pid="$spawn_pid"
  expect_poll "$1: xdph owns its bus name" '(true,)' ps_name org.freedesktop.impl.portal.desktop.hyprland
  spawn "$ps_out/portal-$1.log" "${ps_env[@]}" /usr/lib/xdg-desktop-portal
  ps_portal_pid="$spawn_pid"
  expect_poll "$1: the portal owns its bus name" '(true,)' ps_name org.freedesktop.portal.Desktop
}
ps_portal_stop() { # LABEL
  local p
  for p in "$ps_portal_pid" "$ps_xdph_pid"; do [[ -z $p ]] || { kill -TERM -- -"$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; }; done
  ps_portal_pid="" ps_xdph_pid=""
  expect_poll "$1: xdph left its bus name" '(false,)' ps_name org.freedesktop.impl.portal.desktop.hyprland
  expect_poll "$1: the portal left its bus name" '(false,)' ps_name org.freedesktop.portal.Desktop
}
# The row's PipeWire has no session manager, which links a stream that
# asks for it on a desktop, so this links the recorder's stream to the
# portal's source when one shows: only the control's portal makes one.
cat >"$ps_world/linker.py" <<'PY'
import json, subprocess, sys, time
deadline = time.monotonic() + float(sys.argv[1])
while time.monotonic() < deadline:
    try:
        rows = json.loads(subprocess.run(["pw-dump"], capture_output=True, timeout=3).stdout)
    except (subprocess.TimeoutExpired, ValueError) as error:
        print("pw-dump", error, flush=True); time.sleep(0.2); continue
    nodes = {r["id"]: (r.get("info") or {}).get("props", {}) for r in rows if r.get("type") == "PipeWire:Interface:Node"}
    ports = [r for r in rows if r.get("type") == "PipeWire:Interface:Port"]
    links = [(r.get("info") or {}) for r in rows if r.get("type") == "PipeWire:Interface:Link"]
    source = sorted(i for i, p in nodes.items() if p.get("media.class") == "Video/Source")[-1:]
    sink = sorted(i for i, p in nodes.items() if p.get("node.name") == "gpu-screen-recorder" and p.get("media.class") == "Stream/Input/Video")[-1:]
    if source and sink and any(l.get("output-node-id") == source[0] and l.get("input-node-id") == sink[0] for l in links):
        print("linked", source[0], sink[0], flush=True)
        sys.exit(0)
    def port(node, direction):
        return [p["id"] for p in ports if str((p.get("info") or {}).get("props", {}).get("node.id")) == str(node) and p["info"].get("direction") == direction]
    if source and sink and port(source[0], "output") and port(sink[0], "input"):
        subprocess.run(["pw-link", str(port(source[0], "output")[0]), str(port(sink[0], "input")[0])], capture_output=True, timeout=5)
    time.sleep(0.2)
print("linker: nothing to link", flush=True)
PY
# The turned output, made as capture.sh makes one, with the mark on it.
ps_rule="$(printf 'hl.monitor({ output = "%s", mode = "1920x1080@60", position = "%sx0", scale = 1, transform = 1 })' "$ps_output" "$(first_width)")"
hypr_lua_save picked-screen
ps_lua_changed=true
printf '%s\n' "$ps_rule" >>"$home/.config/hypr/hyprland.lua"
# A rule the file holds reaches an output made after the last reload only
# through an eval, as capture.sh's turned output takes it.
ps_transform() {
  local reply
  reply="$(hypr eval "$ps_rule")" || { echo eval-failed; return; }
  [[ $reply == ok ]] || { echo eval-refused; return; }
  hypr -j monitors | py_reply 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]==sys.argv[1]]; print("transform=%d" % m[0]["transform"] if m else "absent")' "$ps_output"
}
ps_output_armed=true
expect "picked-screen: the nested compositor adds the output" ok hypr output create wayland "$ps_output"
expect_poll "picked-screen: the output stands at transform 1" transform=1 ps_transform
expect "picked-screen: the mark rule applies" ok hypr eval 'hl.window_rule({ name = "picked-screen-mark", match = { class = "^smoke\\.picked-screen-mark$" }, float = true, size = { 640, 360 }, move = { 100, 120 } })'
read -r ps_cx ps_cy < <(hypr -j monitors | py_reply 'import json,sys
m = next(m for m in json.load(sys.stdin) if m["name"] == sys.argv[1])
w, h = (m["height"], m["width"]) if m["transform"] % 2 else (m["width"], m["height"])
print(round(m["x"] + w / m["scale"] / 2), round(m["y"] + h / m["scale"] / 2))' "$ps_output")
expect "picked-screen: the cursor moves onto the output" ok hypr eval "hl.dispatch(hl.dsp.cursor.move({ x = $ps_cx, y = $ps_cy }))"
spawn_display "$ps_out/mark.log" "${shell_env[@]}" -- "$ps_world/mark" smoke.picked-screen-mark "Picked screen mark"
ps_mark_pid="$spawn_pid"
acquire_toplevel "$ps_mark_pid" "$ps_out/mark.log"
ps_mark_on() { hypr -j clients | py_reply 'import json,sys; print(any(c["class"]=="smoke.picked-screen-mark" and c["mapped"] for c in json.load(sys.stdin)))'; }
expect_poll "picked-screen: the mark maps on the turned output" True ps_mark_on
ps_read() { ipc smoke readInstance service vgs.capture "$1" | py_reply 'import json,sys; print(json.load(sys.stdin))'; }
ps_share() { ipc smoke readDescendant service vgs.capture ShareSession session | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["phase"] if isinstance(d,dict) else "none")'; }
ps_share_id() { ipc smoke readDescendant service vgs.capture ShareSession session | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["request"]["id"] if isinstance(d,dict) else "none")'; }
ps_setting() { # LABEL KEY JSON
  local payload
  payload="$(python3 -c 'import json,sys; print(json.dumps({"key":sys.argv[1],"value":json.loads(sys.argv[2])}))' "$2" "$3")" || return 1
  expect "$1: setting $2 is accepted" ok ipc vgs.capture invoke setting "$payload"
}
# The app the early round shares for: the share-picker fixture's portal
# client, with its PipeWire consumer.
ps_app_phase() { python3 -c 'import pathlib,sys; p=pathlib.Path(sys.argv[1]); print(p.read_text() if p.exists() else "pending")' "$ps_world/app-$1.phase"; }
# The failure notice is read from vgs.notifications' cards.
expect "picked-screen: notifications are enabled for the failure notice" ok ipc shell setPluginEnabled vgs.notifications true
# ps_failures: the first line of each Capture failure card shown, up to
# its exit status.
ps_failures() {
  local raw
  raw="$(ipc smoke modelRows vgs.notifications rows app,summary,body,leaving)" || return 1
  if [[ $raw == absent ]]; then echo '[]'; return; fi
  py_reply 'import json,sys; print(json.dumps([r[2].split("\n")[0].split(" (exit")[0] for r in json.load(sys.stdin) if r[0]=="Capture" and r[1]=="Capture failed" and r[3]==""]))' <<<"$raw"
}
ps_failure_artifact() {
  local rows
  rows="$(ipc smoke modelRows vgs.notifications rows app,summary,hintPage,leaving)" || return 1
  node -e '
const fs = require("fs"), path = require("path");
const [repo, raw, folder, cause] = process.argv.slice(1);
const { load } = require(path.join(repo, "bin", "lib", "qml-library.js"));
const reference = load(path.join(repo, "shell", "Commons", "PageReference.js"));
const rows = raw === "absent" ? [] : JSON.parse(raw);
const notices = Array.isArray(rows) ? rows.filter(r => r[0] === "Capture" && r[1] === "Capture failed" && r[3] === "") : [];
const link = reference.parse(notices.length === 1 ? notices[0][2] : "");
const file = reference.file(link.page);
const result = { cause: false, onlyLog: false, private: false };
if (link.words === "Recorder log" && file !== "") {
    try {
        const fd = fs.openSync(file, "r");
        try {
            const stat = fs.fstatSync(fd);
            result.cause = stat.isFile() && fs.readFileSync(fd, "utf8").includes(cause);
            result.private = stat.isFile() && (stat.mode & 0o777) === 0o600;
        } finally { fs.closeSync(fd); }
        const entries = fs.readdirSync(folder);
        result.onlyLog = path.dirname(file) === folder && path.extname(file) === ".log"
            && entries.length === 1 && entries[0] === path.basename(file);
    } catch (error) { result.error = error.code || error.message; }
}
console.log(JSON.stringify(result));' "$repo" "$rows" "$ps_world/videos-handoff" "display \"$ps_output\" not found"
}
# ps_handoff: what the hand-off decided. recorders: each call's -w; argv:
# whether the second call is record-output's argv for the picked output
# with the manifest's default options and audio none, into the first
# call's file; videoSources: the portal's source nodes; starts and
# sessions: the shares xdph started and holds open; portalLeft: whether a
# portal recorder of that file still runs.
ps_handoff() {
  local dump
  dump="$("${ps_env[@]}" timeout -k 1 5 pw-dump)" || { echo pw-dump-failed; return 0; }
  py_dumps "$dump" "\"$ps_calls\"" "\"$ps_xdph_log\"" "\"$ps_output\"" <<'PY'
import json, os, sys
nodes, calls, xdph, output = (json.loads(a) for a in sys.argv[1:])
rows = [json.loads(line)["args"] for line in open(calls)] if os.path.exists(calls) else []
targets = [r[r.index("-w") + 1] for r in rows]
path = rows[0][rows[0].index("-o") + 1] if rows else None
display = ["-w", output, "-f", "60", "-k", "auto", "-q", "very_high", "-fm", "cfr", "-cursor", "no", "-o", path]
log = open(xdph, errors="replace").read() if os.path.exists(xdph) else ""
left = False
for pid in filter(str.isdigit, os.listdir("/proc")):
    try:
        argv = open(f"/proc/{pid}/cmdline", "rb").read().split(b"\0")
    except OSError:
        continue
    left = left or (path is not None and b"-w" in argv and argv[argv.index(b"-w") + 1:argv.index(b"-w") + 2] == [b"portal"] and path.encode() in argv)
print(json.dumps({"recorders": targets, "argv": len(rows) == 2 and rows[1] == display,
                  "videoSources": sum(n.get("type") == "PipeWire:Interface:Node" and (n.get("info") or {}).get("props", {}).get("media.class") == "Video/Source" for n in nodes),
                  "starts": log.count("[screencopy] Start:"), "sessions": log.count("[screencopy] New session:") - log.count("[screencopy] Session destroyed"),
                  "portalLeft": left}, sort_keys=True))
PY
}
ps_handed='{"argv": true, "portalLeft": false, "recorders": ["portal", "'"$ps_output"'"], "sessions": 0, "starts": 0, "videoSources": 0}'
# ps_early LABEL ID: the app's Start answer (or its phase until answered),
# whether the job's own request is open, the job's phase, each recorder
# call's -w, and how many screen selections the picker gave xdph.
ps_early() {
  local phase own app
  phase="$(ps_read phase)" || return
  own="$(ps_share_id)" || return
  app="$(ps_app_phase "$1")" || return
  python3 -c 'import json,os,sys
calls, xdph, app, phase, output, answer, own, id = sys.argv[1:]
try:
    data = json.load(open(answer))
except (FileNotFoundError, json.JSONDecodeError):
    data = {}
if data.get("response") == 0 and data.get("streams"):
    app = "answered"
rows = [json.loads(line)["args"] for line in open(calls)] if os.path.exists(calls) else []
log = open(xdph, errors="replace").read() if os.path.exists(xdph) else ""
print(json.dumps({"app": app, "own": own not in ("none", id), "phase": phase,
                  "recorders": [r[r.index("-w") + 1] for r in rows],
                  "selections": log.count("[SELECTION]/screen:" + output)}, sort_keys=True))' "$ps_calls" "$ps_xdph_log" "$app" "$phase" "$ps_output" "$ps_world/app-$1.json" "$own" "$2"
}
ps_answered='{"app": "answered", "own": true, "phase": "capturing", "recorders": ["portal"], "selections": 1}'
# ps_classify PNG LABEL: the frame's orientation, read from where the
# mark's quadrants stand.
ps_classify() { python3 - "$@" <<'PY'
import json, sys
from PIL import Image
path, label = sys.argv[1:]
img = Image.open(path).convert("RGB")
w, h = img.size
px = img.load()
# A quadrant is told by which channels stand high against its brightest,
# so a notice's dim over the screen keeps its colour.
targets = {(True, False, False): "red", (False, True, False): "green", (False, False, True): "blue", (True, True, False): "yellow"}
sums = {k: [0, 0, 0] for k in targets.values()}
for y in range(0, h, 2):
    for x in range(0, w, 2):
        p = px[x, y]
        top = max(p)
        k = targets.get(tuple(v > top * 0.6 for v in p)) if top >= 48 else None
        if k is not None:
            s = sums[k]; s[0] += x; s[1] += y; s[2] += 1
cent = {k: (s[0] / s[2], s[1] / s[2]) if s[2] > 50 else None for k, s in sums.items()}
def axis(a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    return ("+x" if dx > 0 else "-x") if abs(dx) > abs(dy) else ("+y" if dy > 0 else "-y")
names = {("+x", "+y"): "upright", ("+y", "-x"): "turned 90 clockwise", ("-x", "-y"): "turned 180",
         ("-y", "+x"): "turned 90 counter-clockwise", ("-x", "+y"): "mirrored left-right", ("+x", "-y"): "mirrored top-bottom",
         ("+y", "+x"): "transposed", ("-y", "-x"): "anti-transposed"}
verdict = "mark-not-found" if None in (cent["red"], cent["green"], cent["blue"]) else names[(axis(cent["red"], cent["green"]), axis(cent["red"], cent["blue"]))]
print(json.dumps({"label": label, "size": [w, h], "orientation": verdict}))
PY
}
ps_capture_on() { # LABEL
  : >"$ps_calls"
  expect "$1: capture enables" ok ipc shell setPluginEnabled vgs.capture true
  expect_poll "$1: capture's service is built" True record_exists vgs.capture
  expect_poll "$1: capture is idle" idle ps_read phase
  ps_setting "$1" audio '"none"'
  ps_setting "$1" recordFolder "\"$ps_world/videos-$1\""
}
ps_choose() { # LABEL ID
  expect "$1: the screen is chosen" ok ipc vgs.capture invoke share-choice "{\"id\":\"$2\",\"choice\":{\"type\":\"screen\",\"output\":\"$ps_output\",\"remember\":false}}"
}
# ps_handoff_round: the hand-off of the job's own request.
ps_handoff_round() {
  local id
  ps_portal_start handoff "$repo"
  ps_capture_on handoff
  expect "handoff: Picker starts a recording" ok ipc vgs.capture invoke record-portal ''
  expect_poll "handoff: the portal's picker asks VGS" pending ps_share
  id="$(ps_share_id)"
  ps_choose handoff "$id"
  expect_poll "handoff: the job ends" idle ps_read phase
  expect_poll "handoff: the picked screen goes to Display mode's recorder, not the portal" "$ps_handed" ps_handoff
  printf 'picked-screen: handoff handoff=%s\n' "$(ps_handoff)"
  expect_poll "handoff: the share request is released" none ps_share
  expect_poll "handoff: the job ends in its start failure" '["Recording failed to start"]' ps_failures
  expect "handoff: only the private recorder log keeps the nested-output failure" '{"cause":true,"onlyLog":true,"private":true}' ps_failure_artifact
  expect "handoff: capture disables" ok ipc shell setPluginEnabled vgs.capture false
  ps_portal_stop handoff
}
# ps_early_round LABEL TREE: an app's share opens before the job; the
# job's request queues behind it in xdph and is answered before the frame.
ps_early_round() {
  local label="$1" id own early app
  ps_portal_start "$label" "$2"
  ps_capture_on "$label"
  spawn "$ps_out/app-$label.log" "${ps_env[@]}" timeout 90 python3 "$ps_fixture/portal-client.py" "$ps_world/app-$label" "$ps_world/consume"
  ps_app_pid="$spawn_pid"
  expect_poll "$label: the app's picker asks VGS" pending ps_share
  id="$(ps_share_id)"
  expect "$label: Picker starts a recording behind the app's share" ok ipc vgs.capture invoke record-portal ''
  ps_choose "$label" "$id"
  expect_poll "$label: the app's request gets its screen and nothing is handed off" "$ps_answered" ps_early "$label" "$id"
  early="$(ps_early "$label" "$id")" || return
  printf 'picked-screen: %s early=%s\n' "$label" "$early"
  # Every request still open is cancelled, so its caller ends: the job's
  # own, which opens once the app's is answered while the job waits, and
  # the app's when a hand-off held it.
  own="$(ps_share_id)"
  [[ $own == none ]] || expect "$label: the open request is cancelled" ok ipc vgs.capture invoke share-cancel "{\"id\":\"$own\"}"
  # xdph 1.5.0 blocks its event loop in the synchronous picker:
  # src/shared/ScreencopyShared.cpp promptForScreencopySelection runSync.
  # Release the job's picker before requiring the app's first frame.
  app="$(py_reply 'import json,sys; print(json.load(sys.stdin)["app"])' <<<"$early")" || return
  [[ $app != answered ]] || expect_poll "$label: the app gets its frame" complete ps_app_phase "$label"
  [[ $(ps_read phase) == idle ]] || expect "$label: the waiting recording is cancelled" ok ipc vgs.capture invoke record-portal ''
  expect_poll "$label: capture is idle again" idle ps_read phase
  own="$(ps_share_id)"
  [[ $own == none ]] || expect "$label: the job's request is cancelled" ok ipc vgs.capture invoke share-cancel "{\"id\":\"$own\"}"
  kill -TERM -- -"$ps_app_pid" 2>/dev/null || true
  wait "$ps_app_pid" 2>/dev/null || true
  expect "$label: capture disables" ok ipc shell setPluginEnabled vgs.capture false
  ps_portal_stop "$label"
}
ps_handoff_round
ps_early_round early "$repo"
# Control: the portal answers the screen. Its recording runs, stops and
# saves; the hand-off reading alone fails, and the frame reads sideways.
copy_tree picked-screen-portal
if python3 -B "$repo/scripts/smoke/mutate.py" picked-screen-portal "$sandbox"; then
  ok "the portal control disables hand-off in its own copy"
  stop_shell || :
  start_shell "$sandbox/tree-picked-screen-portal" "$sandbox/picked-screen-portal.log"
  ps_portal_start control "$sandbox/tree-picked-screen-portal"
  ps_capture_on control
  spawn "$ps_out/linker-control.log" "${ps_env[@]}" timeout 40 python3 "$ps_world/linker.py" 30
  ps_linker_pid="$spawn_pid"
  expect "control: Picker starts a recording" ok ipc vgs.capture invoke record-portal ''
  expect_poll "control: the portal's picker asks VGS" pending ps_share
  ps_choose control "$(ps_share_id)"
  expect_poll "control: the portal's recording runs" recording ps_read phase
  ps_control() {
    (failures=0 behaviour_failures=0
    expect_poll "control: the picked screen goes to Display mode's recorder, not the portal" "$ps_handed" ps_handoff >"$ps_world/control.log"
    echo "failures=$failures")
  }
  expect "control: the portal's own recording fails the hand-off reading" failures=1 ps_control
  control_output "$ps_world/control.log"
  expect "control: the recording stops" ok ipc vgs.capture invoke record-portal ''
  expect_poll "control: capture is idle again" idle ps_read phase
  ps_path="$(ps_read lastPath)"
  ps_orientation() { ffmpeg -hide_banner -loglevel error -y -sseof -1 -i "$ps_path" -frames:v 1 "$ps_out/control.png" && ps_classify "$ps_out/control.png" control | py_reply 'import json,sys; print(json.load(sys.stdin)["orientation"])'; }
  expect "control: the portal records the output at transform 1 sideways" "turned 90 clockwise" ps_orientation
  kill -TERM -- -"$ps_linker_pid" 2>/dev/null || true
  wait "$ps_linker_pid" 2>/dev/null || true
  expect "control: capture disables" ok ipc shell setPluginEnabled vgs.capture false
  ps_portal_stop control
else
  fail "the portal control could not disable hand-off in its own copy"
fi
# Control: a service that hands off any request's screen takes the app's.
copy_tree picked-screen-claim
if python3 -B "$repo/scripts/smoke/mutate.py" picked-screen-claim "$sandbox"; then
  stop_shell || :
  start_shell "$sandbox/tree-picked-screen-claim" "$sandbox/picked-screen-claim.log"
  ps_claim_control() {
    (failures=0 behaviour_failures=0
    ps_early_round claim "$sandbox/tree-picked-screen-claim" >"$ps_world/claim-control.log"
    grep -q -F -- "FAIL  claim: the app's request gets its screen and nothing is handed off" "$ps_world/claim-control.log" && echo "failures=$failures named=True" || echo "failures=$failures named=False")
  }
  expect "control: handing off the app's request fails the early reading alone" "failures=1 named=True" ps_claim_control
  control_output "$ps_world/claim-control.log"
else
  fail "the picked-screen claim control could not prepare its copy"
fi
stop_shell || :
start_shell "$repo" "$sandbox/picked-screen-restored.log"
cp -- "$ps_calls" "$ps_world/control.log" "$ps_world/claim-control.log" "$ps_out/" 2>/dev/null || true
close_toplevel "$ps_mark_pid" "picked-screen: the mark closes"
expect "picked-screen: the nested compositor removes the output" ok ps_remove_output required
for ps_process in "$ps_perm_pid" "$ps_pw_pid"; do kill -TERM -- -"$ps_process" 2>/dev/null || true; wait "$ps_process" 2>/dev/null || true; done
ps_restore
smoke_row_abandon=()
