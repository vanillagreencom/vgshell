# The private sender and picker use a real nested output and toplevel.
# Aquamarine v0.16.0 Headless.cpp::createOutput supplies 1920x1080@60.
# Home gen104/r2927.log proved the bare preferred/auto placement. The
# guard owns the connector, and the compositor returns its workspace.
# The sandbox leaves the background host off. Compare the two displays.
# Enabling Displays for trial refusal writes the automatic HDR safety
# default (PluginLogic.hyprlandSection). Restore the starting compositor
# option when the trial fixture has left, outside the display lease.
# The harness reports world CPU pressure and polls at 200 ms intervals.
# loads: scripts/smoke/fixtures/mirroring.py bin/vgshell-share-picker bin/lib/owned-group.py bin/vgshell-display-guard -- loads past a process the row runs
# loads: shell/Core/Capabilities.qml shell/Core/MonitorState.qml shell/Core/MonitorLogic.js shell/Hosts/ServiceHost.qml shell/plugins/vgs.capture/* shell/plugins/vgs.screen-mirroring/* shell/plugins/vgs.displays/* shell/plugins/vgs.lock/* -- startup and picker files the row observes or copies
set -euo pipefail
devices_ready screen-mirroring-extend || return 0
source "$source_repo/scripts/smoke/fixtures/screen-mirroring/setup.sh"
local sl_dir="" sl_config="$home/.config/hypr/xdph.conf" sl_tree="$repo"
local sm_pid="" sl_picker_pid="" sl_serial=0
local -a sl_streams=()
local extend_name="" extend_before extend_window="" extend_pid="" extend_hotplug=""
local extend_control=false extend_unnamed=false extend_leases="$home/.local/state/vgshell/display-leases"
local extend_hdr
extend_hdr_option() {
  hypr -j getoption render:cm_auto_hdr | py_reply 'import json,sys; print(json.load(sys.stdin)["int"])'
}
extend_hdr="$(extend_hdr_option)"
[[ $extend_hdr == 0 || $extend_hdr == 1 ]] || return 1
extend_diagnose() {
  local query
  printf 'extend: failure=%s output=%s window=%s\n' "$1" "$extend_name" "$extend_window" >&2
  for query in layers activewindow clients monitors workspaces; do
    printf 'extend: %s\n' "$query" >&2
    hypr -j "$query" >&2 || printf 'extend: %s unreadable\n' "$query" >&2
  done
}
extend_check() {
  local before="$failures" status=0
  "$@" || status=$?
  if (( failures > before || status != 0 )); then extend_diagnose "$2"; fi
  return "$status"
}
extend_layout() {
  hypr -j monitors all | py_reply 'import json,sys
fields = ("id","name","make","model","serial","width","height","refreshRate",
          "x","y","scale","transform","disabled","mirrorOf")
rows = json.load(sys.stdin)
assert isinstance(rows,list) and rows
print(json.dumps(sorted(({k:row[k] for k in fields} for row in rows),key=lambda row:row["name"])))'
}
extend_geometry() {
  extend_layout | py_reply 'import json,sys
rows = json.load(sys.stdin)
before = json.loads(sys.argv[1])
name = sys.argv[2]
added = [row for row in rows if row["name"] == name]
if len(added) != 1 or [row for row in rows if row["name"] != name] != before:
    print("layout=" + json.dumps(rows))
    sys.exit(0)
out = added[0]
right = max(row["x"] + round(row["width"] / row["scale"]) for row in before)
if (out["width"],out["height"],out["scale"],out["transform"],out["x"],out["y"]) == (1920,1080,1,0,right,0) \
        and not out["disabled"] and out["mirrorOf"] == "none" and abs(out["refreshRate"]-60) < 0.015:
    print("ready")
else:
    print("output=" + json.dumps(out))' "$extend_before" "$extend_name"
}
extend_before="$(extend_layout)"
local extend_original="$extend_before"
printf 'extend: original=%s\n' "$extend_before"
python3 - "$extend_before" "$extend_name" <<'PY'
import json, sys
rows = json.loads(sys.argv[1])
assert len(rows) == 1 and rows[0]["name"] != "FALLBACK"
assert not rows[0]["disabled"] and rows[0]["width"] > 0 and rows[0]["height"] > 0
assert rows[0]["transform"] == 0 and rows[0]["scale"] > 0 and rows[0]["y"] == 0
PY
extend_cleanup() {
  extend_before="$extend_original"
  if [[ -n $extend_pid ]]; then close_toplevel "$extend_pid" "The test window closes" cleanup || return; fi
  if [[ -n $extend_hotplug ]]; then create_output_remove "$extend_hotplug" || return; fi
  if [[ $extend_control == true ]]; then create_output_remove "$extend_name" || return; fi
  if [[ $extend_unnamed == true ]]; then
    extend_check expect "Restore the nested display rules" ok hypr reload config-only
    extend_unnamed=false
  fi
  sl_restore || return
  if [[ $(extend_hdr_option) != "$extend_hdr" ]]; then
    extend_check expect "Restore the Displays fixture's starting HDR option" ok hypr eval \
      "hl.config({ render = { cm_auto_hdr = $extend_hdr } })"
  fi
  extend_check expect_poll "The original automatic HDR option survives cleanup" "$extend_hdr" extend_hdr_option
  extend_check expect_poll "The original layout survives cleanup" "$extend_before" extend_layout
}
sl_save extend || return 1
smoke_row_abandon=(extend_cleanup)
sl_portal_setup || return 1
if [[ $(plugin_enabled acme.probe) == True ]]; then
  extend_check expect "The capability fixture releases the lock" ok ipc shell setPluginEnabled acme.probe false
fi
for extend_plugin in vgs.lock vgs.displays; do
  extend_check expect "Enable $extend_plugin" ok ipc shell setPluginEnabled "$extend_plugin" true
  extend_check expect_poll "$extend_plugin is ready" True record_exists "$extend_plugin"
done

extend_lease() {
  python3 -c 'import json,sys,pathlib
root=sys.argv[1]
if not pathlib.Path(root+".status.json").is_file():
    print("missing")
    sys.exit()
status=json.loads(pathlib.Path(root+".status.json").read_text())
print(status["state"],status.get("reason",""),status["id"],pathlib.Path(root+".journal.json").exists())' \
    "$extend_leases/$signature"
}
extend_returned() {
  extend_check expect_poll "The guard removed the owned connector and cleared its journal" \
    "released removed ${extend_name#VGS-EXTEND-} False" extend_lease
  extend_check expect_poll "The original layout returns" "$extend_before" extend_layout
  [[ $(extend_layout) == "$extend_before" && ! -e $extend_leases/$signature.journal.json ]] || return 1
}
extend_picker() {
  extend_check sm_tools_notices "The tools notices are answered" || return
  sl_start extend
  extend_name="$(sm_read service extendOutput | py_reply 'import json,sys; print(json.load(sys.stdin))')"
  [[ $extend_name =~ ^VGS-EXTEND-[0-9]+-[0-9]+-[0-9]+$ ]] || return 1
  extend_check expect "The Cast starts on a right-hand 1920x1080@60 output" ready extend_geometry
  printf 'extend: created=%s\n' "$(extend_layout)"
  sl_picker_open
  extend_check expect_poll "The picker preselects only the leased output" "\"$extend_name\"" ipc smoke readInstance window vgs.capture output
  extend_check expect "The picker still needs confirmation" pending ipc vgs.capture invoke share-result "{\"id\":\"$(sl_request)\"}"
}
extend_reject() {
  local id
  extend_picker || return
  id="$(sl_request)"
  extend_check expect "Extend refuses $1" "refused: share=wrong-output" ipc vgs.capture invoke share-choice \
    "{\"id\":\"$id\",\"choice\":$2}"
  sl_cancelled "$id"
  extend_check expect_poll "The rejected choice ends the sender" idle sl_phase
  extend_returned || return
}
extend_reject "the laptop screen" "{\"type\":\"screen\",\"output\":\"$screen_name\",\"remember\":false}"
extend_reject "a window" '{"type":"window","id":"42","remember":false}'
extend_reject "an area" "{\"type\":\"region\",\"output\":\"$extend_name\",\"x\":0,\"y\":0,\"width\":64,\"height\":64,\"remember\":false}"

extend_source() {
  sm_read service castSource | py_reply 'import json,sys
source=json.load(sys.stdin) or {}
print(source.get("type"),source.get("output"))'
}
extend_start() {
  extend_picker || return
  extend_check expect "The user confirms the picker" '' ipc smoke invokeInstanceArgs window vgs.capture share '{"args":[]}'
  if ! wait "$sl_picker_pid"; then
    sl_picker_pid=""
    fail "The picker did not deliver the leased output"
    return 1
  fi
  sl_picker_pid=""
  extend_check expect "The picker delivers the leased output" "[SELECTION]/screen:$extend_name" cat -- "$sl_dir/picker-$sl_serial.log"
  extend_check expect "The picker alone proves no stream" unknown sl_choice_type
  sl_stream
  extend_check expect_poll "The stream proves the leased screen" "screen $extend_name" extend_source
  # The real sender opens a video node of its own to read the stream
  # (cast-helper v0.5.0 session.go, startScreen). Quickshell lists it before
  # it can read it, and the proof waits for that reading.
  sl_node vgs-smoke-consumer || return
  extend_check expect_poll "The sender's own video node is in the graph" 2 sl_node_count
  extend_check expect "Extend excludes a display trial" "refused: monitors-lease=active" ipc smoke invokeInstance service \
    vgs.displays trialRules "{\"$screen_name\":{\"scale\":1}}"
}
extend_running() { printf '%s %s\n' "$(sl_phase)" "$(extend_source)"; }
extend_surfaces() {
  hypr -j layers | py_reply 'import json,sys
screens=json.load(sys.stdin)
def surfaces(name):
    levels=screens.get(name,{}).get("levels",{})
    names=[layer["namespace"] for group in levels.values() for layer in group if layer["pid"] != -1]
    return (names.count("vgs:bar"),names.count("vgs:background"))
base,added=map(surfaces,sys.argv[1:])
print(base==added and base[0]==1 and base[1] in (0,1))' "$screen_name" "$extend_name"
}
extend_place() {
  hypr -j clients | py_reply 'import json,sys
client=next((c for c in json.load(sys.stdin) if c["address"]==sys.argv[1] and c["mapped"]),None)
print("missing" if client is None else str(client["monitor"])+" "+client["workspace"]["address"])' "$extend_window"
}
extend_focus() {
  extend_check expect "The compositor can focus the window on $1" ok hypr dispatch "hl.dsp.focus({ window = \"address:$extend_window\" })"
  extend_check expect_poll "The window is visible and focused on $1" "$extend_window" extend_visible
}
extend_visible() {
  hypr -j activewindow | py_reply 'import json,sys; row=json.load(sys.stdin); print(row.get("address") if row.get("visible") else "hidden")'
}
extend_frame() {
  shot_grim "$(shot_socket "$rt_dir" "$nested_socket")" "$rt_dir" -o "$extend_name" -t ppm - | python3 -c '
import sys
head=sys.stdin.buffer.read().split(b"\n",3)
if head[:3] != [b"P6", b"1920 1080", b"255"] or len(head[3]) != 1920*1080*3:
    print("unreadable")
else:
    pixels=head[3]
    counts=[pixels.count(bytes.fromhex(color)*32) for color in ("ff0000","00ff00","0000ff","ffff00")]
    print("window" if min(counts)>10 else "covered" if max(counts)==0 and len(set(pixels))>1 else counts)'
}
extend_lock_views() {
  ipc smoke lockScreens vgs.lock | py_reply 'import json,sys
print(sum(1 for view in json.load(sys.stdin) if view["width"]>0 and view["height"]>0 and view["parts"].get("field")))'
}
extend_lock() {
  extend_check expect_poll "The unlocked frame shows the window quadrants" window extend_frame
  extend_check expect "Lock the nested session for $1" ok ipc smoke invokeInstanceArgs service vgs.lock lock "{\"args\":[\"$1\"]}"
  extend_check expect_poll "The compositor confirms the lock" true ipc smoke readInstance service vgs.lock secure
  extend_check expect_poll "Lock fields cover both outputs" 2 extend_lock_views
  extend_check expect_poll "The virtual screen shows the lock without the window" covered extend_frame
  extend_check expect "The proved whole screen continues at lock" mirroring sl_phase
  extend_check expect "Unlock the nested session" ok ipc smoke sessionUnlock
  extend_check expect_poll "The window returns after unlock" window extend_frame
}
extend_clean() {
  [[ $(extend_layout) == "$extend_before" && ! -e $extend_leases/$signature.journal.json &&
    -z $extend_pid && -z $sl_picker_pid && ${#sl_streams[@]} == 0 && $(sl_phase) == idle ]] && echo clean || echo busy
}
extend_trial() {
  ipc smoke readInstance service vgs.displays trialState | py_reply 'import json,sys
print(json.load(sys.stdin)[sys.argv[1]])' "$1"
}
extend_bind() {
  hypr -j binds | py_reply 'import json,sys
print(json.dumps([[b["modmask"],b["key"]] for b in json.load(sys.stdin)
    if b["description"]=="vgs.settings:toggle" and b.get("submap","") in ("","default")]))'
}
extend_saved() {
  grep -F "hl.monitor({ output = \"$screen_name\"" -- "$hypr_layer" >/dev/null || return 1
  [[ $(settings_key) == "\"SUPER+SHIFT+$1\"" ]] || return 1
  extend_bind
}
extend_cleared() {
  [[ -s $hypr_layer ]] || return 1
  if grep -F "hl.monitor({ output = \"$screen_name\"" -- "$hypr_layer" >/dev/null; then return 1; fi
  extend_bind
}
extend_settings() {
  local token key="$1" rule
  rule="$(mode_scale_of "$screen_name")" || return
  extend_check expect_poll "Displays accepts a trial after Extend" ok ipc smoke invokeInstance service \
    vgs.displays trialRules "{\"$screen_name\":{\"scale\":${rule##*scale=}}}"
  extend_check expect_poll "Displays can keep the trial" holding extend_trial phase
  token="$(extend_trial token)" || return
  extend_check expect "Keep saves the display setting" ok ipc smoke invokeInstance service vgs.displays keepTrial "{\"token\":\"$token\"}"
  settings_page_open vgs.settings
  extend_check expect "Change the Settings shortcut" applied ipc smoke invokeInstance window vgs.settings applyKey \
    "{\"id\":\"vgs.settings\",\"shortcut\":\"toggle\",\"key\":\"shift+super+$key\"}"
  extend_check expect_poll "The saved display rule and shortcut reach Hyprland" "[[65, \"$key\"]]" extend_saved "$key"
  key_reset "Restore the Settings shortcut"
  settings_page_close vgs.settings
  extend_check expect "Clear the trial rule" ok ipc smoke invokeInstance service vgs.displays clearRules ''
  extend_check expect_poll "The saved trial has ended" idle extend_trial phase
  extend_check expect_poll "The layer drops both settings before the next case" '[[64, "PERIOD"]]' extend_cleared
}
extend_unnamed_rule() {
  local mode
  [[ $screen_name =~ ^[A-Za-z0-9_-]+$ ]] || return 1
  mode="$(mode_scale_of "$screen_name")" || return
  extend_check expect "Pin the laptop before changing the unnamed rule" ok output_mode \
    "$screen_name" "${mode% scale=*}" "${mode##*scale=}"
  extend_unnamed=true
  extend_check expect "Set the rule for unnamed displays" ok hypr eval "hl.monitor({ output = \"\", $1 })"
  extend_check expect_poll "The unnamed rule leaves the laptop alone" "$extend_before" extend_layout
}
extend_run() {
  local end="$1" output_id workspace workspace_id physical_id killed running
  extend_check expect_poll "A clean layout and idle sender precede $end" clean extend_clean
  [[ $(extend_clean) == clean ]] || return 1
  extend_window=""
  extend_start || return
  running="mirroring screen $extend_name"
  if [[ $end == lost ]]; then
    # Another app shares the laptop screen through the same picker. That
    # takes the proof and leaves the display, which the lost TV then ends.
    sl_choose screen || return
    running="mirroring None None"
  fi
  extend_check expect_poll "The virtual display matches the laptop bar and background" True extend_surfaces
  read -r output_id workspace workspace_id < <(hypr -j monitors | py_reply 'import json,sys
row=next(m for m in json.load(sys.stdin) if m["name"]==sys.argv[1])
print(row["id"],row["activeWorkspace"]["address"],row["activeWorkspace"]["id"])' "$extend_name")
  physical_id="$(py_reply 'import json,sys; print(json.load(sys.stdin)[0]["id"])' <<<"$extend_before")"
  [[ $workspace_id =~ ^[0-9]+$ ]] || return 1
  open_toplevel "$sl_dir/$end-window.log" smoke.extend "Extend" --quadrants || return
  extend_pid="$toplevel_pid"
  extend_window="$(toplevel_address "$extend_pid")"
  [[ $extend_window =~ ^0x[0-9a-f]+$ ]] || return 1
  extend_check expect "Move the window onto the leased workspace" ok hypr dispatch \
    "hl.dsp.window.move({ workspace = \"$workspace_id\", window = \"address:$extend_window\", follow = false })"
  extend_check expect_poll "The leased workspace owns the window" "$output_id $workspace" extend_place
  extend_focus "the virtual screen"
  # An end is final, so this late reading also covers the moment when the
  # shell first listed the sender's own node or the other app's share.
  extend_check expect_poll "Extend goes on with its source read again" "$running" extend_running
  extend_check expect "The TV keeps its screen" ready extend_geometry
  if [[ $end == stop ]]; then
    extend_lock manual
    extend_lock sleep
  fi
  case "$end" in
    stop) extend_check expect "Stop ends Extend" ok ipc "$sm_id" invoke stop '' ;;
    lost) touch "$sm_dir/lost" ;;
    disable) extend_check expect "Disabling mirroring releases the lease" ok ipc shell setPluginEnabled "$sm_id" false ;;
    exit) stop_shell || return ;;
    crash)
      killed="$shell_qs_pid"
      kill -KILL "$killed"
      adopt_shell "$killed" || return ;;
  esac
  if [[ $end == stop || $end == lost ]]; then extend_check expect_poll "The sender ends after $end" idle sl_phase; fi
  if [[ $end == lost ]]; then rm -- "$sm_dir/lost"; fi
  extend_returned || extend_diagnose "$end cleanup"
  printf 'extend: end=%s returned=%s\n' "$end" "$(extend_place)"
  extend_check expect_poll "The same workspace returns to the laptop after $end" "$physical_id $workspace" extend_place
  extend_focus "the laptop"
  close_toplevel "$extend_pid" "The returned window closes" || return
  extend_pid=""
  sl_drop_streams
  if [[ $end == disable ]]; then
    extend_check expect "Enable mirroring again" ok ipc shell setPluginEnabled "$sm_id" true
  elif [[ $end == exit ]]; then
    start_shell "$repo" "$sl_dir/restarted.log" || return
  fi
  extend_check expect_poll "The widget is ready again" true sm_read service barPresented
  extend_check expect_poll "The picker is ready again" ok sl_picker_ready
}
for extend_end in stop lost disable exit crash; do
  case $extend_end in
    stop) extend_unnamed_rule "mirror = \"$screen_name\"" || return 1 ;;
    lost) extend_unnamed_rule "disabled = true" || return 1 ;;
  esac
  if ! extend_run "$extend_end"; then
    fail "Extend $extend_end could not complete"
    extend_diagnose "$extend_end"
    if [[ -n $extend_pid ]]; then
      close_toplevel "$extend_pid" "The interrupted test window closes" cleanup || return 1
      extend_pid=""
    fi
    sl_drop_streams || return 1
    if [[ -n $shell_pid ]]; then stop_shell || return 1; fi
    start_shell "$repo" "$sl_dir/$extend_end-recovery.log" || return 1
    extend_check expect_poll "The interrupted case leaves a clean layout" clean extend_clean
    [[ $(extend_clean) == clean ]] || return 1
  fi
  if [[ $extend_unnamed == true ]]; then
    extend_check expect "Restore the nested display rules" ok hypr reload config-only
    extend_unnamed=false
    extend_check expect_poll "The original layout survives the reload" "$extend_before" extend_layout
    if [[ $extend_end == stop ]]; then extend_settings M; else extend_settings J; fi
  fi
done

extend_peer_layout() {
  extend_layout | py_reply 'import json,sys
rows=json.load(sys.stdin)
peer=[row for row in rows if row["name"]==sys.argv[1]]
print(len(peer)==1 and not peer[0]["disabled"] and peer[0]["width"]>0 and peer[0]["height"]>0
      and [row for row in rows if row["name"]!=sys.argv[1]]==json.loads(sys.argv[2]))' "$extend_hotplug" "$extend_before"
}
extend_start || return 1
local extend_peer="VGS-HOTPLUG-$BASHPID"
if [[ $(hypr output create headless "$extend_peer") != ok ]]; then
  fail "The second headless connector was refused"
  return 1
fi
extend_hotplug="$extend_peer"
extend_check expect_poll "An unrelated addition ends Extend" idle sl_phase
extend_check expect "The menu gives the added screen as the reason" '"displays"' sm_read service problem
extend_check expect_poll "The guard settled with the new peer still present" \
  "released removed ${extend_name#VGS-EXTEND-} False" extend_lease
extend_check expect_poll "Hotplug leaves only the laptop and its new peer" True extend_peer_layout
create_output_remove "$extend_hotplug" || return 1
extend_hotplug=""
extend_returned || return 1
sl_drop_streams

# Hyprland v0.57.2 places a screen with a fixed place before every screen
# on automatic placement, whatever their order. Extend must move no screen
# of either kind: the laptop alone on automatic placement, then beside a
# second screen, one automatic and the other fixed, in both orders.
extend_state() { extend_lease | cut -d' ' -f1; }
extend_peer_lit() {
  extend_layout | py_reply 'import json,sys
peer=[row for row in json.load(sys.stdin) if row["name"]==sys.argv[1]]
print(len(peer)==1 and not peer[0]["disabled"] and peer[0]["width"]>0 and peer[0]["height"]>0)' "$extend_peer"
}
extend_placement() {
  local laptop="$1" peer="$2" mode
  extend_check expect_poll "A clean layout and idle sender precede the laptop $laptop" clean extend_clean
  extend_check expect_poll "The picker is ready" ok sl_picker_ready
  mode="$(mode_scale_of "$screen_name")" || return
  extend_unnamed=true
  extend_check expect "Place the laptop $laptop" ok output_mode "$screen_name" "${mode% scale=*}" "${mode##*scale=}" "" "$laptop"
  if [[ -n $peer ]]; then
    extend_check expect "Place the second screen $peer" ok hypr eval "$(monitor_rule "$extend_peer" 1920x1080@60 1 "" "$peer")"
    [[ $(hypr output create headless "$extend_peer") == ok ]] || { fail "The second screen was refused"; return 1; }
    extend_hotplug="$extend_peer"
    extend_check expect_poll "The second screen is lit" True extend_peer_lit
  fi
  extend_before="$(extend_layout)"
  printf 'extend: placement laptop=%s peer=%s before=%s\n' "$laptop" "${peer:-none}" "$extend_before"
  extend_start || return
  extend_check expect "The guard holds Extend with the laptop $laptop" active extend_state
  extend_check expect "Stop ends Extend" ok ipc "$sm_id" invoke stop ''
  extend_check expect_poll "The sender ends after stop" idle sl_phase
  extend_returned || return
  sl_drop_streams
  if [[ -n $extend_hotplug ]]; then
    create_output_remove "$extend_hotplug" || return
    extend_hotplug=""
  fi
  extend_check expect "Restore the nested display rules" ok hypr reload config-only
  extend_unnamed=false
  extend_before="$extend_original"
  extend_check expect_poll "The original layout returns after the placement case" "$extend_before" extend_layout
}
extend_placement auto "" || return 1
extend_placement 0x0 auto || return 1
extend_placement auto 1920x0 || return 1

# The planted copy claims removal while keeping its owned connector.
# The compositor layout assertion must detect the leak before cleanup.
copy_tree mirror-extend-control
sl_tree="$sandbox/tree-mirror-extend-control"
python3 - "$sl_tree/bin/vgshell-display-guard" <<'PY'
from pathlib import Path
import sys
path=Path(sys.argv[1])
source=path.read_text()
needle='        require(compositor(files.instance, "output", "remove", name, lock=lock)'
assert source.count(needle)==1
path.write_text(source.replace(needle, '        return "removed"\n'+needle))
PY
stop_shell || return 1
sl_portal "$sl_tree"
start_shell "$sl_tree" "$sl_dir/control-shell.log" || return 1
extend_check expect_poll "The control picker is ready" ok sl_picker_ready
extend_start || return 1
extend_control=true
extend_check expect "Stop on the planted copy" ok ipc "$sm_id" invoke stop ''
extend_check expect_poll "The planted guard claims removal" "released removed ${extend_name#VGS-EXTEND-} False" extend_lease
(
  failures=0
  smoke_poll_control=true
  extend_check expect_poll "The original layout returns" "$extend_before" extend_layout >"$sl_dir/control.log"
  printf '%s\n' "$failures"
) >"$sl_dir/control.count"
control_output "$sl_dir/control.log"
extend_check expect "The leaked connector fails exactly once" 1 cat -- "$sl_dir/control.count"
extend_check expect "The failed layout assertion names the leaked connector" 1 grep -cF "$extend_name" "$sl_dir/control.log"
extend_cleanup || return 1
smoke_row_abandon=()
