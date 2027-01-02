# Sound, vgs.sound, over the sandbox's private PipeWire (S08,
# scripts/smoke/devices.sh): two null sinks, the speakers and the
# headphones, a filter chain in front of the speakers and one test source.
# devices_audio_play plays Smoke Player, a test stream, in the sandbox's
# environment alone. pactl is the harness's recording stand-in, whose
# `--format=json list sink-inputs` answer the row plants: the player,
# EasyEffects' output, a filter chain's output and a stream no app owns,
# as pipewire-pulse lists them. For the row, recording stand-ins that run
# the real command after they record also take wpctl, pw-cli, pw-cat,
# pw-metadata, pamixer and amixer from the shell's PATH, so a process an
# audio widget would start shows; pw-play is the harness's own recording
# stand-in, read with the others. The row reads every volume,
# mute, default and link from the private PipeWire itself through
# devices_audio, never only from the plugin, and reads:
# - a Bluetooth-labelled null output waiting for an in-flight move, then
#   taking over the playing stream while the flyout is open; disconnecting
#   restores the lower-ranked headphones without switching input;
# - a newer manual choice superseding a waiting automatic switch, and
#   clicks in both directions keeping the effective output and check mark
#   together;
# - an app that starts while the pane is open getting its row;
# - the widget following a volume set by a click on the pane's output
#   slider, and the wheel and a middle click on the widget changing the
#   volume and the mute while no stand-in records a call;
# - a keyboard-only path: SUPER+COMMA opens System on the Sound section,
#   Enter enters it, Down on the output's Select chooses the headphones,
#   which become WirePlumber's default while pactl is asked to move the
#   player alone, then Tab reaches each control in turn, the output's mute
#   button and slider, the input's Select, mute button and slider and the
#   player's mute button and slider, Space mutes and unmutes through each
#   button and Down and Up step each slider, and Escape twice closes the
#   window;
# - the volume keys stepping by 5%, then by 10% once the setting says so,
#   a level above 100% kept by a step up and stepped down from, and the
#   display on the focused output alone of two, gone after `osd.duration`;
# - XF86AudioMicMute and SUPER+M each muting and unmuting the same default
#   source, with a service copy that misroutes SUPER+M to output mute
#   failing that same microphone check;
# - the Settings Keys row offering Keep the Hyprland shortcut for XF86AudioMicMute,
#   which a user bind holds, and its click unbinding the shortcut so the
#   user's bind takes the key;
# - with the filter chain as the default, System's Sound deep link, once
#   Hyprland gives System the keyboard, putting it on the output's Select,
#   Tab reaching the output's mute button and slider, and Down on the
#   slider lowering the speakers it plays to and leaving the filter's own
#   volume;
# - shared input route facts, exact active-route filtering, pending and
#   failed reads, stale choices, both views, an excluded default,
#   asynchronous publication and subscriber release;
# - one live peak capture per open pane or flyout, released on close,
#   and a received peak driving the shared meter;
# - PipeWire stopped giving the unavailable state in the widget, the pane
#   and the service, and the widget reading the speakers once it starts,
#   both after a lost connection and in a shell that started while
#   PipeWire was stopped.
#
# Controls, each on a copy that wins over the shipped file: one user copy
# of the plugin whose widget's middle click runs wpctl, whose service runs
# no pactl after an output choice, whose Audio resolves no DSP sink, caps
# a step at 100%, builds its app rows once per snapshot, and whose display
# ignores the focused output; a Settings copy whose Keep the Hyprland shortcut sends
# the key in effect; and a tree copy whose runner leaves out the PipeWire
# reconnect variable.
#
# The row reads no latency; each reading polls every 200 ms for up to 5 s,
# as expect_poll does, and an absence stays absent for that bound. It
# leaves the user file, the plugins directory, the nested hyprland.lua and
# outputs, vgs.system's and vgs.sound's enablement, the shell's PATH
# directory and the pactl stand-in's replies as it found them, a shell
# started from the repository running, and the private PipeWire up.
# loads: scripts/smoke/rows/device-fakes.sh scripts/smoke/rows/hyprland-consent.sh -- state another row leaves
# loads: bin/vgshell -- a load past a process the row runs, or a copy
# loads: shell/Hosts/PaneHost.qml shell/Hosts/LayerHost.qml shell/Core/HyprlandLayer.qml -- a startup file the row observes
# loads: scripts/smoke/fixtures/devices/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py bin/vgshell-scan -- a load past a process the row runs, or a copy
set -euo pipefail
devices_ready sound || return 0

snd_file="$home/.config/vgshell/shell.json"
snd_saved="$sandbox/shell-before-sound.json"
snd_copy="$home/.config/vgshell/plugins/vgs.sound"
snd_control_module=
snd_settings_control_source=
snd_hotplug_player=
snd_hotplug_move_barrier=
snd_system_copy="$home/.config/vgshell/plugins/vgs.system"
snd_spawns="$sandbox/sound-spawns.calls"
snd_recorded=(wpctl pw-cli pw-cat pw-metadata pamixer amixer)
snd_output=SMOKE-SOUND
cp -- "$snd_file" "$snd_saved"
read -r mon_w mon_h < <(hypr -j monitors | py_reply 'import json,sys; m=json.load(sys.stdin)[0]; print(m["width"], m["height"])')
snd_system_was="$(plugin_enabled vgs.system)" || fail "vgs.system's enabled state is unreadable"
snd_sound_was="$(plugin_enabled vgs.sound)" || fail "vgs.sound's enabled state is unreadable"
expect "disabling Sound before its row is allowed" ok ipc shell setPluginEnabled vgs.sound false
expect_poll "Sound starts the row disabled" False plugin_enabled vgs.sound
expect "no user copy of vgs.sound is installed" no bash -c '[[ -e $1 || -L $1 ]] && echo yes || echo no' _ "$snd_copy"

# Readings. snd_audio PATH: one value of devices_audio's object, by a
# Python subscript such as ["defaults"]["sink"]. snd_volume NAME: that
# node's volume as a whole percentage.
snd_audio() { devices_audio | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps(eval("d" + sys.argv[1])))' "$1"; }
snd_volume() { devices_audio | py_reply 'import json,sys; n=json.load(sys.stdin)["nodes"].get(sys.argv[1]); print(round(n[0] * 100) if n else "absent")' "$1"; }
snd_muted() { snd_audio "[\"nodes\"][\"$1\"][1]"; }
snd_widget() { ipc smoke readInstance "$(bar_key)" vgs.sound "$1"; }
# The Settings page's actions that draw Keep the Hyprland shortcut.
snd_use_mine() { ipc smoke itemTexts window vgs.settings RowAction | py_reply 'import json,sys; print(sum("Keep the Hyprland shortcut" in texts for texts in json.load(sys.stdin)))'; }
snd_status() { ipc smoke statusValues vgs.sound | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("streams"), sort_keys=True))'; }
snd_binds() { hypr -j binds | py_reply 'import json,sys; print(json.dumps(sorted([b["key"], b["description"]] for b in json.load(sys.stdin) if b["description"].startswith("vgs.sound:") and b.get("submap", "") in ("", "default"))))'; }
# Stream-move controls exclude metadata-owner calls. The offset counts all calls.
snd_pactl() {
  device_calls pactl | py_reply '
import json, sys
calls = json.load(sys.stdin)[int(sys.argv[1]):]
ignored = [["--format=json", "list", "sources"], ["--format=json", "list", "cards"]]
print(json.dumps([args for args in calls
                  if args[:2] != ["--format=json", "subscribe"] and args not in ignored]))
' "${1:-0}"
}
snd_source_reads() { device_calls pactl | py_reply 'import json,sys; print(sum(a == ["--format=json", "list", "sources"] for a in json.load(sys.stdin)))'; }
snd_subscriptions() { device_calls pactl | py_reply 'import json,sys; print(sum(a == ["--format=json", "subscribe"] for a in json.load(sys.stdin)))'; }
snd_routes() { ipc smoke statusValues vgs.sound | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["inputRoutes"][sys.argv[1]]))' "$1"; }
snd_input_property() { ipc smoke readMatchingDescendant "$1" vgs.sound Select objectName soundInputSelect "$2"; }
snd_input_offers() { snd_input_property "$1" model | py_reply 'import json,sys; print(json.dumps(sorted([[r["name"],r["label"]] for r in json.load(sys.stdin)])))'; }
snd_event() { python3 -c 'import json,os,sys; fd=os.open(sys.argv[1], os.O_WRONLY | os.O_NONBLOCK); os.write(fd, (json.dumps({"event":"change", "on":sys.argv[2], "index":45}) + "\n").encode()); os.close(fd)' "$devices_dir/pactl.events" "$1"; }
snd_subscriber() {
  python3 - "$devices_dir" "$devices_fixtures/stand-in.py" <<'PYSUB'
import errno, os, re, sys
directory, fixture = sys.argv[1:]
marker = os.path.join(directory, "pactl.subscriber")
expected = [os.fsencode(fixture), b"pactl", os.fsencode(directory), b"--format=json", b"subscribe"]

def snapshot():
    try:
        with open(marker, "rb") as source:
            value = source.read()
            stat = os.fstat(source.fileno())
            return stat.st_ino, stat.st_mtime_ns, stat.st_ctime_ns, value
    except FileNotFoundError:
        return None

def subscriber(pid):
    try:
        # An open /proc/PID directory cannot follow PID reuse. Linux documents
        # ESRCH after exit: https://docs.kernel.org/filesystems/proc.html
        process = os.open("/proc/" + pid, os.O_RDONLY | os.O_DIRECTORY)
        try:
            def read(name):
                with os.fdopen(os.open(name, os.O_RDONLY, dir_fd=process), "rb") as source:
                    return source.read()
            argv = read("cmdline").split(b"\0")
            state = read("stat").rsplit(b") ", 1)[1].split()[0]
            if state in (b"Z", b"X", b"x"):
                return "absent"
            if argv == [b""]:
                return "unreadable"
            return pid if argv[1:] == expected + [b""] else "absent"
        finally:
            os.close(process)
    except OSError as error:
        return "absent" if error.errno in (errno.ENOENT, errno.ESRCH) else "unreadable"
    except (IndexError, ValueError):
        return "unreadable"

try:
    before = snapshot()
    if before is None:
        result = "absent"
    elif not re.fullmatch(rb"[1-9][0-9]*", before[-1]):
        result = "malformed"
    else:
        result = subscriber(before[-1].decode("ascii"))
    # Fixture cleanup and a replacement subscriber can both change the marker
    # while /proc is read. Neither permits absence based on the old marker.
    print(result if snapshot() == before else "changed")
except OSError:
    print("unreadable")
PYSUB
}
snd_subscriber_alive() {
  local pid
  pid="$(snd_subscriber)" || return
  if [[ $pid =~ ^[1-9][0-9]*$ ]]; then echo alive; else printf '%s\n' "$pid"; fi
}
snd_pid_alive() { [[ -d /proc/$1 ]] && echo alive || echo gone; }
snd_route_reply() { # availability, optional read-barrier marker
  local sources
  sources="$(python3 -c 'import json,sys; print(json.dumps([
    {"name":"vgs-smoke-microphone", "description":"Audio Coprocessor Digital Microphone", "properties":{"device.name":"smoke-card", "device.api":"alsa", "device.bus":"pci", "device.description":"Audio Coprocessor"}, "active_port":"mic", "ports":[{"name":"mic", "description":"Digital Microphone", "availability":sys.argv[1]}]},
    {"name":"vgs-smoke-voice", "description":"Smoke Voice", "properties":{}, "active_port":None, "ports":[]}
  ]))' "$1")" || return 1
  device_reply pactl 0 "$sources" --format=json list sources
  if [[ -n ${2-} ]]; then snd_wait_reply "$2" --format=json list sources; fi
}
snd_wait_reply() { # marker, pactl arguments
  python3 - "$devices_dir/replies/pactl.json" "$@" <<'PYWAIT'
import json, os, sys
path, marker, *argv = sys.argv[1:]
rows = json.load(open(path))
next(row for row in rows if row["argv"] == argv)["wait"] = marker
json.dump(rows, open(path + ".next", "w"))
os.replace(path + ".next", path)
PYWAIT
}
# Every call the device stand-ins and the row's recorders took, so a
# process the widget starts under any of those names shows.
snd_calls_all() { local name out=""; for name in "${device_stand_in_names[@]}"; do out+="$name=$(device_calls "$name");"; done; printf '%s spawns=%s\n' "$out" "$(cat -- "$snd_spawns" 2>/dev/null)"; }
snd_spawned() { [[ -s $snd_spawns ]] && python3 -c 'import json,sys; print(json.dumps([json.loads(l) for l in open(sys.argv[1])]))' "$snd_spawns" || echo '[]'; }
snd_focus() { ipc smoke activeFocusItem window vgs.sound; }
# AppWindow.focusInitial gives the Select QML focus when System is built,
# before Hyprland activates the mapped window, and a key typed in between
# reaches no client (VGS-2431 run 4). A row types into System only once
# Hyprland names it the active window.
snd_system_keyboard() { expect_poll "$1" "[\"$shell_class\", \"System Settings\"]" active_window; }
snd_placed() { bar_widget_ids | py_reply 'import json,sys; print(any("vgs.sound" in ids for ids in json.load(sys.stdin)))'; }
snd_search_focused() { [[ $(ipc smoke activeFocusItem window vgs.system) == *TextField* ]] && echo true || echo false; }
snd_texts_hold() { ipc smoke itemTexts window vgs.sound "$1" | py_reply 'import json,sys; print(json.dumps(any(sys.argv[1] in t for row in json.load(sys.stdin) for t in row)))' "$2"; }
snd_marker() { [[ -f $1 ]] && echo 1 || echo 0; }
snd_changed() { [[ $(snd_volume "$1") != "$2" ]] && echo changed || echo same; }
snd_tooltip_names() { [[ $(snd_widget tooltip) == "\"$1: "* ]] && echo true || echo false; }
snd_osd() { ipc smoke layerWindows vgs.sound | py_reply 'import json,sys; print(json.dumps(sorted(w["screen"] for w in json.load(sys.stdin) if w["shown"])))'; }
snd_osd_screens() { ipc smoke layerWindows vgs.sound | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
snd_osd_text() { ipc smoke layerItems vgs.sound LevelOsd text,visible | py_reply 'import json,sys; print(json.dumps([r[2]["text"] for r in json.load(sys.stdin) if r[2]["visible"]]))'; }
snd_focused_screen() { hypr -j monitors | py_reply 'import json,sys; print(json.dumps([m["name"] for m in json.load(sys.stdin) if m["focused"]]))'; }
snd_all_screens() { hypr -j monitors | py_reply 'import json,sys; print(json.dumps(sorted(m["name"] for m in json.load(sys.stdin))))'; }
snd_pgid_kept() { local g; for g in "${pgids[@]}"; do [[ $g == "${devices_pid[pipewire]}" ]] && { echo kept; return; }; done; echo lost; }
# snd_stays WANT CMD...: `stayed` when CMD reads WANT at every 200 ms
# poll for 5 s, the bound each expect_poll gives the change it waits for,
# else what it read instead.
snd_stays() {
  local want="$1" got
  shift
  for _ in $(seq 1 25); do
    got="$("$@" 2>&1)" || true
    [[ $got == "$want" ]] || { printf '%s\n' "$got"; return; }
    sleep 0.2
  done
  echo stayed
}
# snd_row_set KEY JSON: vgs.sound's plugins row in the user file with KEY
# set to the JSON value, or removed for `-`, the rest of the file as it
# was; the caller reloads the configuration.
snd_row_set() {
  python3 - "$snd_file" "$1" "$2" <<'PY'
import json, os, sys
path, key, value = sys.argv[1:]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.sound"), None)
if row is None:
    row = {"id": "vgs.sound"}
    rows.append(row)
if value == "-": row.pop(key, None)
else: row[key] = json.loads(value)
json.dump(doc, open(path + ".next", "w"))
os.replace(path + ".next", path)
PY
}
snd_key() { python3 -c 'import json,sys; rows=[r for r in json.load(open(sys.argv[1])).get("plugins", []) if r["id"] == "vgs.sound"]; k=rows[0].get("keys", {}) if rows else {}; print(json.dumps(k[sys.argv[2]]) if sys.argv[2] in k else "absent")' "$snd_file" "$1"; }
# snd_at_widget: the layout point at the widget's centre, as `X Y`.
snd_at_widget() { local rect; rect="$(ipc smoke instanceGeometry "$(bar_key)" vgs.sound)" && at_centre vgs:bar "$rect"; }
# snd_slider_at SHARE: the layout point SHARE along the Output slider, as
# `X Y`. The Output sliders sit under their section in the probe's walk.
snd_slider_at() {
  local rect x y
  rect="$(ipc smoke descendantGeometry window vgs.sound | py_reply '
import json,sys
items = json.load(sys.stdin)
sections = [r["parent"] for r in items if r["type"] == "SectionHeader" and r["visible"] and r.get("text") == "Output"]
def in_output(row):
    at = row["parent"]
    while at >= 0:
        if at == sections[0]: return True
        at = items[at]["parent"]
    return False
sliders = [r["box"] for r in items if len(sections) == 1 and r["type"] == "Slider" and r["visible"] and in_output(r)]
print(json.dumps(sliders[0]) if len(sliders) == 1 else "absent")')" || return 1
  [[ $rect == \[* ]] || { echo "snd_slider_at: no slider: $rect" >&2; return 1; }
  read -r x y < <(at_centre "window:System Settings" "$rect") || return 1
  python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(int(int(sys.argv[2]) - r[2] / 2 + r[2] * float(sys.argv[4])), sys.argv[3])' "$rect" "$x" "$y" "$1"
}
# snd_key_step LABEL KEY NODE WANT: KEY typed on the nested seat and NODE's
# volume read as WANT, with the display reading WANT% on the focused
# output alone.
snd_key_step() {
  type_keys -k "$2" || fail "$1: $2 failed"
  expect_poll "$1" "$4" snd_volume "$3"
  expect_poll "$1: the display reads the level" "[\"$4%\"]" snd_osd_text
}
snd_mic_toggle() { # LABEL TYPE_KEYS_ARGS...
  local label="$1"
  shift
  type_keys "$@" || fail "$label failed"
  expect_poll "$label mutes the default microphone" true snd_muted vgs-smoke-microphone
  type_keys "$@" || fail "the second $label failed"
  expect_poll "a second $label unmutes the default microphone" false snd_muted vgs-smoke-microphone
}
# The answer pactl's stand-in gives `--format=json list sink-inputs`.
snd_inputs='[{"index":42,"sink":1,"properties":{"application.name":"Smoke Player","node.name":"smoke-player"}},{"index":43,"sink":1,"properties":{"application.name":"EasyEffects","node.name":"ee_soe_output_level"}},{"index":44,"sink":1,"properties":{"application.name":"pipewire","node.name":"vgs-smoke-equalizer.output","node.link-group":"filter-chain-smoke"}},{"index":45,"sink":1,"properties":{"node.name":"alsa_playback.speaker-test"}}]'
snd_list='[["--format=json", "list", "sink-inputs"]'

snd_page_text='System Settings is not available. Turn it on in [Plugins](page:vgs.system).'
snd_page_click() {
  local rect spans link_box layer pitch x y last="" settled=false
  # The error line changes the flyout's height. Read its final placement.
  for _ in $(seq 1 50); do
    rect="$(ipc smoke windowGeometry panel vgs.sound LinkText "$snd_page_text")" || return 1
    if [[ $rect == \[* && $rect == "$last" ]]; then settled=true; break; fi
    last="$rect"
    sleep 0.1
  done
  [[ $settled == true ]] || { echo "sound-page: unsettled line=$rect" >&2; return 1; }
  spans="$(ipc smoke readMatchingDescendant panel vgs.sound LinkText text "$snd_page_text" underlined)" || return 1
  layer="$(surface_box vgs:panel)" || return 1
  pitch="$(ipc smoke readMatchingDescendant panel vgs.sound LinkText text "$snd_page_text" linePitch)" || return 1
  link_box="$(ipc smoke readMatchingDescendant panel vgs.sound LinkText text "$snd_page_text" linkBox)" || return 1
  printf '  sound-page line=%s spans=%s linkBox=%s layer=%s pitch=%s\n' "$rect" "$spans" "$link_box" "$layer" "$pitch"
  [[ $rect == \[* && $spans == \[* && $layer == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; r,s,l=map(json.loads,sys.argv[1:4]); p=float(sys.argv[4]); print("pending" if not s else "%d %d" % (l[0]+r[0]+(s[0]["left"]+s[0]["right"])/2, l[1]+r[1]+(s[0]["line"]+0.5)*p))' "$rect" "$spans" "$layer" "$pitch") || return 1
  [[ $x != pending && -n $y ]] || return 1
  printf '  sound-page click=%s,%s\n' "$x" "$y"
  hover "$x" "$y" || return 1
  printf '  sound-page after-hover line=%s pointer=%s\n' "$(ipc smoke windowGeometry panel vgs.sound LinkText "$snd_page_text")" "$(hypr cursorpos)"
  expect_poll "the pointer reaches Sound's page words" true ipc smoke readMatchingDescendant panel vgs.sound LinkText text "$snd_page_text" hoveredLink
  click "$x" "$y"
}
snd_page_open() {
  expect "System Settings is available for the page reference" True plugin_enabled vgs.system
  expect "shipped System Settings refuses disable before the page fixture" 'refused: enabled=vgs.system reason=always-on' ipc shell setPluginEnabled vgs.system false
  # Own-pane summon must refuse for the error link to exist. Only this
  # disposable holder releases panes; the shipped holder stays always on.
  python3 - "$repo/shell/plugins/vgs.system" "$snd_system_copy" <<'SNDPAGEFIXTURE'
import json, pathlib, shutil, sys
source, target = map(pathlib.Path, sys.argv[1:])
shutil.copytree(source, target)
manifest = target / 'manifest.json'
document = json.loads(manifest.read_text())
assert document['alwaysOn'] is True
document['alwaysOn'] = False
manifest.write_text(json.dumps(document))
SNDPAGEFIXTURE
  expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.system at ')
  rescan "the disposable Sound page holder is scanned"
  expect "the disposable System holder releases panes for Sound's page reference" ok ipc shell setPluginEnabled vgs.system false
  expect_poll "System is unavailable for Sound's page reference" False plugin_enabled vgs.system
  expect "Sound opens for its page reference" ok ipc shell summon panel vgs.sound '{}'
  expect_poll "the Sound panel maps for its page reference" 1 layer_count vgs:panel
  summon_drawn panel vgs.sound || fail "the Sound panel never drew"
  click_in vgs:panel panel vgs.sound Button "Sound settings" || fail "the Sound settings button was not pressed"
  expect_poll "Sound draws the System page reference as a link" true ipc smoke readMatchingDescendant panel vgs.sound LinkText text "$snd_page_text" linked
}
snd_page_check() {
  snd_page_click || fail "the Sound page link was not pressed"
  expect_poll "Sound's link opens the System plugin page" '"vgs.system"' ipc smoke readInstance window vgs.settings page
}
snd_page_close() {
  expect "Settings hides after the Sound page reference" ok ipc shell hide window vgs.settings
  expect "Sound hides after its page reference" ok ipc shell hide panel vgs.sound
  rm -rf -- "${snd_system_copy:?}"
  rescan "the shipped System holder returns after Sound's page reference"
  expect_poll "shipped System Settings is enabled after the page fixture" True plugin_enabled vgs.system
  expect "shipped System Settings refuses disable after the page fixture" 'refused: enabled=vgs.system reason=always-on' ipc shell setPluginEnabled vgs.system false
}
expected_errors+=('WARN qml: sound panel: pane ')

# The recorders: each name in the shell's PATH directory records its argv
# as one JSON line, then runs the host's command when there is one.
: >"$snd_spawns"
snd_owned_recorders=()
snd_remove_recorders() {
  local name
  for name in "${snd_owned_recorders[@]}"; do rm -f -- "${shim:?}/$name" || return; done
  snd_owned_recorders=()
}
snd_release_settings_control() {
  [[ -n $snd_settings_control_source ]] || return 0
  release_plugin_control vgs.settings "$snd_settings_control_source" || return
  snd_settings_control_source=
}
snd_release_control() {
  [[ -n $snd_control_module ]] || return 0
  release_plugin_control vgs.sound "$snd_control_module" || return
  snd_control_module=
}
snd_release_hotplug_move() {
  [[ -n $snd_hotplug_move_barrier ]] || return 0
  : >"$devices_dir/$snd_hotplug_move_barrier" || return
  snd_hotplug_move_barrier=
  device_reply pactl 0 "" move-sink-input 42 vgs-smoke-headphones
}
snd_hotplug_stop_player() {
  [[ -n $snd_hotplug_player ]] || return 0
  kill -- "-$snd_hotplug_player" || return
  snd_hotplug_player=
}
snd_abandon() {
  local status=0
  if [[ -n $snd_settings_control_source ]]; then
    if snd_release_settings_control; then rescan "rescan drops the abandoned Settings copy"; else status=1; fi
  fi
  if [[ -n $snd_control_module ]]; then
    if snd_release_control; then rescan "rescan drops the abandoned Sound copy"; else status=1; fi
  fi
  snd_hotplug_stop_player || status=1
  snd_release_hotplug_move || status=1
  devices_bluetooth_sink_remove || status=1
  snd_remove_recorders || status=1
  user_config_restore "$snd_saved" || status=1
  return "$status"
}
smoke_row_abandon=(snd_abandon)
for snd_name in "${snd_recorded[@]}"; do
  if [[ -e $shim/$snd_name || -L $shim/$snd_name ]]; then
    fail "the shell's PATH directory already holds $snd_name"
    return 1
  fi
  snd_real="$(PATH="$shell_start_path" command -v -- "$snd_name" || true)"
  snd_owned_recorders+=("$snd_name")
  {
    printf '#!/usr/bin/env bash\n'
    printf 'python3 -c %q "$0" "$@" >>%q\n' 'import json,os,sys; print(json.dumps([os.path.basename(sys.argv[1])] + sys.argv[2:]))' "$snd_spawns"
    if [[ -n $snd_real ]]; then printf 'exec %q "$@"\n' "$snd_real"; else printf 'exit 127\n'; fi
  } >"$shim/$snd_name"
  chmod 755 "$shim/$snd_name"
done

device_reply_clear pactl
rm -f -- "${devices_dir:?}/calls/pactl.calls"
device_reply pactl 0 "$snd_inputs" --format=json list sink-inputs
mkfifo -- "$devices_dir/pactl.events"
snd_route_reply 'availability unknown'
snd_cards='[{"name":"smoke-card","index":45,"ports":{"mic":{"description":"Digital Microphone","availability":"availability unknown"},"headset":{"description":"Headset Microphone","availability":"not available"}}}]'
device_reply pactl 0 "$snd_cards" --format=json list cards
for snd_sink in vgs-smoke-speakers vgs-smoke-headphones vgs-smoke-equalizer; do device_reply pactl 0 "" move-sink-input 42 "$snd_sink"; done
expect_poll "the filter chain plays to the speakers" true snd_audio '["links"].__contains__(["vgs-smoke-equalizer.output", "vgs-smoke-speakers"])'
expect "the speakers start as WirePlumber's default" '"vgs-smoke-speakers"' snd_audio '["defaults"]["sink"]'

expect "enabling the System window is allowed" ok ipc shell setPluginEnabled vgs.system true
expect "enabling Sound is allowed" ok ipc shell setPluginEnabled vgs.sound true
snd_page_open
snd_page_check
snd_page_close

# Open the actual flyout picker and read the same mark that its MenuItem
# draws. The current label locates the picker even if the choice is stale.
snd_output_property() { ipc smoke scopedItemRead "${2:-panel}" vgs.sound Section Output Select "$1"; }
snd_output_open() {
  local label
  label="$(snd_output_property currentText | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return
  click_scoped_in vgs:panel panel vgs.sound Section Output Select "$label" || return
  expect_poll "the flyout opens its output choices" true snd_output_property listOpen
}
snd_output_checked() { ipc smoke popupItemRead panel vgs.sound "" "" MenuItem "$1" checked; }
snd_hotplug_offered() {
  snd_output_property model | py_reply 'import json,sys; print(str(any(r["name"] == sys.argv[1] for r in json.load(sys.stdin))).lower())' "$devices_bluetooth_sink"
}
snd_hotplug_player_on() { snd_audio "[\"links\"].__contains__([\"smoke-player\", \"$1\"])"; }
snd_hotplug_seen() {
  ipc smoke readInstance service vgs.sound seenOutputs |
    py_reply 'import json,sys; outputs=json.load(sys.stdin); print(str(isinstance(outputs,list) and sys.argv[1] in outputs).lower())' "$devices_bluetooth_sink"
}
snd_hotplug_pending() {
  ipc smoke readInstance service vgs.sound pendingOutput |
    py_reply 'import json,sys; request=json.load(sys.stdin); print(json.dumps(request.get("name") if isinstance(request,dict) else None))'
}
snd_hotplug_hold_move() {
  # Keep the subscription record for the census later in the row.
  snd_hotplug_calls_before="$(device_calls pactl |
    py_reply 'import json,sys; print(len(json.load(sys.stdin)))')" || return
  snd_hotplug_move_barrier="$1"
  snd_wait_reply "$snd_hotplug_move_barrier" move-sink-input 42 vgs-smoke-headphones || return
  expect "the headphones are explicitly selected before Bluetooth connects" ok ipc vgs.sound invoke output vgs-smoke-headphones
  expect_poll "WirePlumber holds the configured headphones" '"vgs-smoke-headphones"' snd_audio '["defaults"]["configuredSink"]'
  expect_poll "the headphones are effective before the connect" '"vgs-smoke-headphones"' snd_audio '["defaults"]["sink"]'
  expect_poll "the first manual move reaches its barrier" 1 snd_marker "$devices_dir/$snd_hotplug_move_barrier.waiting"
}
snd_hotplug_connect_while_held() {
  devices_bluetooth_sink_add || return
  expect_poll "the flyout offers the Bluetooth sink connected after opening" true snd_hotplug_offered
  expect_poll "the Sound service processes the new output inventory" true snd_hotplug_seen
  expect "the automatic choice waits for the in-flight move" "\"$devices_bluetooth_sink\"" snd_hotplug_pending
  expect "the in-flight move keeps the headphone default" '"vgs-smoke-headphones"' snd_audio '["defaults"]["sink"]'
}
expect "Sound opens before the Bluetooth sink connects" ok ipc shell summon panel vgs.sound '{}'
expect_poll "the open flyout starts on the speakers" '"Smoke Speakers"' snd_output_property currentText
expect "the Bluetooth sink is absent before it connects" false snd_hotplug_offered
# Two app entries let the first move wait while the second stays queued.
snd_hotplug_inputs="${snd_inputs%]}, {\"index\":46,\"sink\":1,\"properties\":{\"application.name\":\"Second Player\",\"node.name\":\"second-player\"}}]"
device_reply pactl 0 "$snd_hotplug_inputs" --format=json list sink-inputs
for snd_sink in vgs-smoke-speakers vgs-smoke-headphones; do device_reply pactl 0 "" move-sink-input 46 "$snd_sink"; done
device_reply pactl 0 "" move-sink-input 42 "$devices_bluetooth_sink"
snd_hotplug_hold_move sound-hotplug-first-move || { fail "the first headphone move could not be held"; return 1; }
expect "the microphone is effective before Bluetooth connects" '"vgs-smoke-microphone"' snd_audio '["defaults"]["source"]'
# This unpinned native client independently reads WirePlumber's relinking.
devices_audio_play
snd_hotplug_player="$devices_player_pid"
expect_poll "the player starts on the selected headphones" true snd_hotplug_player_on vgs-smoke-headphones
snd_hotplug_connect_while_held || { fail "the Bluetooth sink could not connect"; return 1; }
snd_release_hotplug_move || { fail "the first headphone move could not be released"; return 1; }
expect_poll "Bluetooth takes over from the configured headphones after the move" "\"$devices_bluetooth_sink\"" snd_audio '["defaults"]["sink"]'
expect_poll "the existing playback follows the Bluetooth default" true snd_hotplug_player_on "$devices_bluetooth_sink"
expect "the queued second move cannot target the old default" "$snd_list, [\"move-sink-input\", \"42\", \"vgs-smoke-headphones\"]]" snd_pactl "$snd_hotplug_calls_before"
expect "the microphone stays the input when Bluetooth connects" '"vgs-smoke-microphone"' snd_audio '["defaults"]["source"]'
devices_bluetooth_sink_remove || { fail "the Bluetooth sink could not disconnect"; return 1; }
expect_poll "the Sound service processes the removed output inventory" false snd_hotplug_seen
expect_poll "disconnecting Bluetooth restores the lower-ranked headphones without a click" '"vgs-smoke-headphones"' snd_audio '["defaults"]["sink"]'
expect_poll "the existing playback returns to the headphones" true snd_hotplug_player_on vgs-smoke-headphones
expect "the microphone stays the input when Bluetooth disconnects" '"vgs-smoke-microphone"' snd_audio '["defaults"]["source"]'
snd_hotplug_stop_player || { fail "the Bluetooth test player could not stop"; return 1; }
expect_poll "the Bluetooth test player is gone" false snd_audio '["nodes"].__contains__("smoke-player")'

snd_hotplug_hold_move sound-hotplug-second-move || { fail "the second headphone move could not be held"; return 1; }
snd_hotplug_connect_while_held || { fail "the Bluetooth sink could not reconnect"; return 1; }
expect "the newer speaker choice supersedes pending Bluetooth" ok ipc vgs.sound invoke output vgs-smoke-speakers
expect "the newer choice drops the pending automatic request" null snd_hotplug_pending
snd_release_hotplug_move || { fail "the second headphone move could not be released"; return 1; }
expect_poll "both app moves use the latest selection after the held move" "$snd_list, [\"move-sink-input\", \"42\", \"vgs-smoke-headphones\"], [\"--format=json\", \"list\", \"sink-inputs\"], [\"move-sink-input\", \"42\", \"vgs-smoke-speakers\"], [\"move-sink-input\", \"46\", \"vgs-smoke-speakers\"]]" snd_pactl "$snd_hotplug_calls_before"
expect "the newest manual output stays effective after the moves" '"vgs-smoke-speakers"' snd_audio '["defaults"]["sink"]'
device_reply pactl 0 "$snd_inputs" --format=json list sink-inputs

snd_output_choose() { # label, sink, unchecked label
  snd_output_open || return
  click_item popup:panel vgs.sound "" "" MenuItem "$1" || return
  expect_poll "clicking $1 sets WirePlumber's effective default" "\"$2\"" snd_audio '["defaults"]["sink"]'
  snd_output_open || return
  expect_poll "clicking $1 ticks it in the flyout" true snd_output_checked "$1"
  expect "clicking $1 clears the $3 check mark" false snd_output_checked "$3"
  type_keys -k Escape || return
  expect_poll "the output list closes after its check mark is read" false snd_output_property listOpen
}
snd_output_choose "Smoke Bluetooth" "$devices_bluetooth_sink" "Smoke Speakers" || { fail "the Bluetooth picker choice did not complete"; return 1; }
snd_output_choose "Smoke Speakers" vgs-smoke-speakers "Smoke Bluetooth" || { fail "the speaker picker choice did not complete"; return 1; }
expect "the flyout closes after its Bluetooth check" ok ipc shell hide panel vgs.sound
devices_bluetooth_sink_remove || { fail "the reconnected Bluetooth sink could not disconnect"; return 1; }
expect_poll "the private graph drops the Bluetooth sink" false snd_audio "[\"nodes\"].__contains__(\"$devices_bluetooth_sink\")"
expect_poll "the manually chosen speakers remain the default after disconnect" '"vgs-smoke-speakers"' snd_audio '["defaults"]["sink"]'

# Count real source-to-reader links, not just the QML enabled flag.
snd_input_readers() { devices_audio | py_reply 'import json,sys; d=json.load(sys.stdin); print(len([link for link in d["links"] if link[0] == d["defaults"]["source"]]))'; }
snd_peak_draws() { ipc smoke readDescendant "$1" vgs.sound SoundControls inputLevel | py_reply 'import json,sys; d=json.load(sys.stdin); print(str(isinstance(d,dict) and d.get("position",0)>0).lower())'; }
expect_poll "closed Sound views hold no peak capture" 0 snd_input_readers
expect "the flyout opens its input meter" ok ipc shell summon panel vgs.sound '{}'
expect_poll "the flyout holds one real peak capture" 1 snd_input_readers
expect_poll "the flyout draws a received input peak" true snd_peak_draws panel
expect "the flyout closes its input meter" ok ipc shell hide panel vgs.sound
expect_poll "closing the flyout releases its peak capture" 0 snd_input_readers
expect "System opens its input meter" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
expect_poll "the pane holds one real peak capture" 1 snd_input_readers
expect_poll "the pane draws a received input peak" true snd_peak_draws window
expect "System closes its input meter" ok ipc shell hide window vgs.system
expect_poll "closing the pane releases its peak capture" 0 snd_input_readers
expect "the flyout reopens its input meter" ok ipc shell summon panel vgs.sound '{}'
expect_poll "reopening the flyout restores one capture" 1 snd_input_readers
expect "the reopened flyout closes" ok ipc shell hide panel vgs.sound
expect_poll "the reopened flyout releases its capture" 0 snd_input_readers

# Shared facts reach the pane, flyout and selection action.
expect_poll "the subscriber starts" alive snd_subscriber_alive
snd_pid="$(snd_subscriber)"
expect "the original subscriber capture has a live PID" alive snd_pid_alive "$snd_pid"
expect_poll "unknown route facts finish" '"ready"' snd_routes state
expect "System opens for input choices" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
expect_poll "unknown digital route stays selectable in Settings" '[["vgs-smoke-microphone", "Digital Microphone"], ["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
expect "Sound flyout opens for the same choices" ok ipc shell summon panel vgs.sound '{}'
expect_poll "unknown digital route stays selectable in the flyout" '[["vgs-smoke-microphone", "Digital Microphone"], ["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers panel
expect "additional Audio instances keep the same subscriber" "$snd_pid" snd_subscriber
expect "additional Audio instances start no extra subscription" 1 snd_subscriptions
expect "Sound flyout closes after its input check" ok ipc shell hide panel vgs.sound

snd_route_reply 'not available'
snd_event card
expect_poll "a card event removes the unavailable default from Settings offers" '[["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
expect "a stale unavailable choice is rejected" 'refused: input=unavailable' ipc vgs.sound invoke input vgs-smoke-microphone
expect "the default remains the microphone outside the offers" '"vgs-smoke-microphone"' snd_audio '["defaults"]["source"]'
expect "the default has no offered index" -1 snd_input_property window currentIndex
expect "the default keeps its meaningful unavailable label" '"Digital Microphone (not available)"' snd_input_property window placeholderText
expect "Sound flyout opens with the unavailable default" ok ipc shell summon panel vgs.sound '{}'
expect_poll "the flyout excludes that same unavailable route" '[["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers panel
expect "the flyout keeps the default label" '"Digital Microphone (not available)"' snd_input_property panel placeholderText
expect "Sound flyout closes after unavailable check" ok ipc shell hide panel vgs.sound

# Hold old cards, then new sources: an old publication would become
# visible while the newer pair is still blocked.
snd_wait_reply sound-old-cards --format=json list cards
snd_event source
expect_poll "the old pair reaches its cards barrier" 1 snd_marker "$devices_dir/sound-old-cards.waiting"
snd_route_reply available sound-new-sources
snd_event source
: >"$devices_dir/sound-old-cards"
expect_poll "the latest pair reaches its sources barrier" 1 snd_marker "$devices_dir/sound-new-sources.waiting"
expect "the stale unavailable pair cannot publish over a newer event" '"pending"' snd_routes state
expect_poll "pending metadata keeps both local inputs selectable" '[["vgs-smoke-microphone", "Digital Microphone"], ["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
: >"$devices_dir/sound-new-sources"
expect_poll "the current event pair completes" '"ready"' snd_routes state
expect "the current route is available" '[{"name": "vgs-smoke-microphone", "label": "Digital Microphone", "availability": "available"}, {"name": "vgs-smoke-voice", "label": "Smoke Voice", "availability": "missing"}]' snd_routes sources

snd_route_reply 'not available'
snd_event card
expect_poll "the source becomes unavailable again" '[["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
device_reply pactl 1 '' --format=json list sources
snd_event server
expect_poll "a failed collection reports unreadable" '"unreadable"' snd_routes state
expect_poll "the input row explains how to retry the microphone check" true snd_texts_hold FormRow 'Open the Input device list to check again.'
expect_poll "unreadable metadata preserves local inputs" '[["vgs-smoke-microphone", "Smoke Microphone"], ["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
device_reply pactl 0 '[]' --format=json list sources
device_reply pactl 0 '[]' --format=json list cards
expect "a shared refresh requests current metadata" ok ipc vgs.sound invoke refresh-inputs ''
expect_poll "missing source facts finish as a readable inventory" '"ready"' snd_routes state
expect_poll "missing metadata preserves source identity" '[["vgs-smoke-microphone", "Smoke Microphone"], ["vgs-smoke-voice", "Smoke Voice"]]' snd_input_offers window
expect "a removed source name is rejected" 'unknown: removed-source' ipc vgs.sound invoke input removed-source
expect "System hides after route controls" ok ipc shell hide window vgs.system
expect "Sound disables for collector lifetime check" ok ipc shell setPluginEnabled vgs.sound false
expect_poll "disable ends the owned subscriber" gone snd_pid_alive "$snd_pid"
expect_poll "disable leaves no live subscriber" absent snd_subscriber
expect "Sound starts again after lifetime check" ok ipc shell setPluginEnabled vgs.sound true
expect_poll "enable starts a new owned subscriber" alive snd_subscriber_alive
expect_poll "the Sound widget is placed in the bar" True snd_placed
snd_all_binds='[["M", "vgs.sound:mic-mute-alt"], ["XF86AUDIOLOWERVOLUME", "vgs.sound:volume-down"], ["XF86AUDIOMICMUTE", "vgs.sound:mic-mute"], ["XF86AUDIOMUTE", "vgs.sound:mute"], ["XF86AUDIORAISEVOLUME", "vgs.sound:volume-up"]]'
expect_poll "the Hyprland layer binds the audio keys and Super+M to the Sound shortcuts" "$snd_all_binds" snd_binds
expect_poll "with pactl on PATH the service says playing apps move" '{"text": "Apps that play now move to the output you choose.", "tone": "ok"}' snd_status
speakers="$(snd_volume vgs-smoke-speakers)"
expect_poll "the widget reads the speakers' level from PipeWire" "\"Smoke Speakers: ${speakers}%\"" snd_widget tooltip

# An app that starts while the pane is open gets its row once PipeWire
# hands its properties to the bound stream.
expect "System opens on the Sound section" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
expect_poll "the Sound pane is mounted" '["vgs.sound"]' window_panes
expect "no app plays before the player starts" false snd_texts_hold FormRow 'Smoke Player'
devices_audio_play
expect_poll "the test stream plays to the speakers" true snd_audio '["links"].__contains__(["smoke-player", "vgs-smoke-speakers"])'
expect_poll "the open pane lists the app that started" true snd_texts_hold FormRow 'Smoke Player'

# A click on the output slider sets the volume, and the widget follows it.
read -r sx sy < <(snd_slider_at 0.3) || fail "the pane's output slider has no box"
hover "$sx" "$sy" || fail "hovering the output slider failed"
expect_poll "the pointer reaches the Output slider" true ipc smoke scopedItemRead window vgs.sound Section Output Slider hovered
click "$sx" "$sy" || fail "the click on the output slider failed"
expect_poll "the click moved the speakers' volume" changed snd_changed vgs-smoke-speakers "$speakers"
speakers="$(snd_volume vgs-smoke-speakers)"
expect_poll "the widget follows the volume set in the pane" "\"Smoke Speakers: ${speakers}%\"" snd_widget tooltip
expect "the pane's output level reads the same volume" "\"$speakers%\"" ipc smoke scopedItemRead window vgs.sound Section Output LevelSlider text
expect "System hides" ok ipc shell hide window vgs.system

# The widget's wheel and middle click go through the service and start no
# process.
calls_before="$(snd_calls_all)"
read -r wx wy < <(snd_at_widget) || fail "the widget has no box"
hover "$wx" "$wy" || fail "hovering the widget failed"
wheel "$wx" "$wy" -1 || fail "the wheel on the widget failed"
expect_poll "a wheel notch up on the widget raises the speakers by the step" "$((speakers + 5))" snd_volume vgs-smoke-speakers
middle_click "$wx" "$wy" || fail "the middle click on the widget failed"
expect_poll "a middle click mutes the speakers" true snd_muted vgs-smoke-speakers
expect_poll "the widget draws the muted icon" '"volume-x"' snd_widget iconName
middle_click "$wx" "$wy" || fail "the second middle click on the widget failed"
expect_poll "a second middle click unmutes them" false snd_muted vgs-smoke-speakers
expect "the widget's actions started no process a stand-in or recorder sees" "$calls_before" snd_calls_all

# The nested instance for the free microphone keys, by keysym, and monitor
# focus held while a second output comes. Occupy the default only after
# both independent toggle guarantees have been exercised.
hypr_lua_save sound
{
  printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true, follow_mouse = 0 }, cursor = { no_warps = true }, misc = { mouse_move_focuses_monitor = false } })'
} >>"$home/.config/hypr/hyprland.lua"
expect "the nested instance reloads with the Sound row's binds without configuration errors" '[]' hypr_reload_errors
expect_poll "the free microphone defaults reach Hyprland" "$snd_all_binds" snd_binds
expect_poll "both microphone keys start with the same default source" '"vgs-smoke-microphone"' snd_audio '["defaults"]["source"]'
expect_poll "the default microphone starts unmuted" false snd_muted vgs-smoke-microphone
snd_mic_toggle XF86AudioMicMute -k XF86AudioMicMute
snd_mic_toggle SUPER+M -M logo -k m -m logo
printf '%s\n' "hl.bind(\"XF86AudioMicMute\", hl.dsp.exec_cmd(\"touch $sandbox/sound-user-mic\"), { description = \"Smoke user mic mute\" })" >>"$home/.config/hypr/hyprland.lua"
snd_user_hint='"Your Hyprland config already uses this: Smoke user mic mute"'
snd_free_binds='[["M", "vgs.sound:mic-mute-alt"], ["XF86AUDIOLOWERVOLUME", "vgs.sound:volume-down"], ["XF86AUDIOMUTE", "vgs.sound:mute"], ["XF86AUDIORAISEVOLUME", "vgs.sound:volume-up"]]'
expect "the nested instance reloads with the occupied microphone default without configuration errors" '[]' hypr_reload_errors
expect_poll "the occupied microphone default is suppressed" "$snd_free_binds" snd_binds

# The keyboard alone: SUPER+COMMA, Enter into the section, Down on the
# output's Select, then Tab through every control, Space on each button
# and Down and Up on each slider, and Escape twice.
type_keys -M logo -k comma -m logo || fail "SUPER+COMMA failed"
expect_poll "SUPER+COMMA opens System on the Sound section" '["vgs.sound"]' window_panes
expect_poll "System opens with the keyboard in its search field" true snd_search_focused
snd_system_keyboard "SUPER+COMMA gives System the keyboard"
type_keys -k Return || fail "Enter failed"
expect_poll "Enter puts the keyboard on the output's Select" '["Select",""]' snd_focus
expect "the Select shows the speakers" '"Smoke Speakers"' snd_output_property currentText window
rm -f -- "${devices_dir:?}/calls/pactl.calls"
type_keys -k Down || fail "Down on the Select failed"
expect_poll "Down chooses the headphones" '"Smoke Headphones"' snd_output_property currentText window
expect_poll "the headphones become WirePlumber's default sink" '"vgs-smoke-headphones"' snd_audio '["defaults"]["sink"]'
expect_poll "pactl is asked to move the player alone" "$snd_list, [\"move-sink-input\", \"42\", \"vgs-smoke-headphones\"]]" snd_pactl
headphones="$(snd_volume vgs-smoke-headphones)"
expect_poll "the widget reads the headphones" "\"Smoke Headphones: ${headphones}%\"" snd_widget tooltip
# snd_tab_button LABEL NODE: Tab to the mute button LABEL names, then
# Space mutes NODE and Space again unmutes it.
snd_tab_button() {
  type_keys -k Tab || fail "Tab to $1 failed"
  expect_poll "Tab reaches $1" "[\"IconButton\",\"$1\"]" snd_focus
  type_keys -k space || fail "Space on $1 failed"
  expect_poll "Space on $1 mutes $2" true snd_muted "$2"
  type_keys -k space || fail "the second Space on $1 failed"
  expect_poll "a second Space unmutes $2" false snd_muted "$2"
}
# snd_tab_slider LABEL NODE: Tab to the next slider, then Down lowers
# NODE by the step and Up raises it back.
snd_tab_slider() {
  local was
  was="$(snd_volume "$2")"
  type_keys -k Tab || fail "Tab to $1 failed"
  expect_poll "Tab reaches $1" '["Slider",null]' snd_focus
  type_keys -k Down || fail "Down on $1 failed"
  expect_poll "Down on $1 lowers $2 by the step" "$((was - 5))" snd_volume "$2"
  type_keys -k Up || fail "Up on $1 failed"
  expect_poll "Up on $1 raises it back" "$was" snd_volume "$2"
}
snd_tab_button "Mute output" vgs-smoke-headphones
snd_tab_slider "the output's slider" vgs-smoke-headphones
type_keys -k Tab || fail "Tab to the input's Select failed"
expect_poll "Tab reaches the input's Select" '["Select",""]' snd_focus
expect "the input's Select shows the microphone" true snd_texts_hold Select 'Smoke Microphone'
device_reply pactl 1 '' --format=json list sources
expect "the input read can fail before opening" ok ipc vgs.sound invoke refresh-inputs ''
expect_poll "the view's input metadata read fails before opening" '"unreadable"' snd_routes state
expect_poll "the input row offers a retry" true snd_texts_hold FormRow 'Open the Input device list to check again.'
device_reply pactl 0 '[]' --format=json list sources
snd_reads_before="$(snd_source_reads)"
type_keys -k space || fail "Space on the input Select failed"
expect_poll "Space opens the input choices" true snd_input_property window listOpen
expect_poll "opening the input choices starts a fresh shared read" "$((snd_reads_before + 1))" snd_source_reads
expect_poll "opening the input choices clears the failure" '"ready"' snd_routes state
expect_poll "the retry hint is gone" false snd_texts_hold FormRow 'Open the Input device list to check again.'
type_keys -k Escape || fail "Escape in input choices failed"
expect_poll "Escape closes input choices" false snd_input_property window listOpen
snd_tab_button "Mute microphone" vgs-smoke-microphone
snd_tab_slider "the microphone's slider" vgs-smoke-microphone
snd_tab_button "Mute Smoke Player" smoke-player
snd_tab_slider "the player's slider" smoke-player
type_keys -k Escape || fail "Escape in the section failed"
expect_poll "Escape returns the keyboard to the search field" true snd_search_focused
type_keys -k Escape || fail "Escape in the search field failed"
expect_poll "a second Escape closes System" 0 window_count "System Settings"

# The volume keys, with a second output beside the focused one.
expect "the nested compositor adds a second output" ok create_output "$snd_output"
expect_poll "the display has a copy on each output" 2 snd_osd_screens
snd_focused="$(snd_focused_screen)"
expect "the first output keeps the focus" true bash -c '[[ $1 != *"$2"* ]] && echo true || echo false' _ "$snd_focused" "$snd_output"
expect_poll "the service reads the focused output" "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])[0]))' "$snd_focused")" ipc smoke readInstance service vgs.sound focusedOutput
headphones="$(snd_volume vgs-smoke-headphones)"
snd_key_step "XF86AudioLowerVolume lowers the headphones by the 5% step" XF86AudioLowerVolume vgs-smoke-headphones "$((headphones - 5))"
expect_poll "the display shows on the focused output alone" "$snd_focused" snd_osd
expect_poll "the display is gone after its time" '[]' snd_osd
snd_key_step "XF86AudioRaiseVolume raises them by the 5% step" XF86AudioRaiseVolume vgs-smoke-headphones "$headphones"
expect "the headphones go to 150% from outside the shell" "" "${shell_env[@]}" wpctl set-volume @DEFAULT_AUDIO_SINK@ 1.5
expect_poll "the headphones read 150%" 150 snd_volume vgs-smoke-headphones
snd_key_step "XF86AudioRaiseVolume keeps a level above 100%" XF86AudioRaiseVolume vgs-smoke-headphones 150
snd_key_step "XF86AudioLowerVolume steps down from it" XF86AudioLowerVolume vgs-smoke-headphones 145
expect "the headphones go back to 50% from outside the shell" "" "${shell_env[@]}" wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5
snd_row_set volumeStep 10
expect "the configuration reloads with a 10% step" ok ipc shell reloadConfig
expect_poll "the service reads the 10% step" 10 ipc smoke readInstance service vgs.sound step
expect_poll "the headphones read 50%" 50 snd_volume vgs-smoke-headphones
snd_key_step "XF86AudioLowerVolume lowers the headphones by the 10% step" XF86AudioLowerVolume vgs-smoke-headphones 40
snd_key_step "XF86AudioRaiseVolume raises them by the 10% step" XF86AudioRaiseVolume vgs-smoke-headphones 50
snd_row_set volumeStep -
expect "the configuration reloads with the 5% step" ok ipc shell reloadConfig
expect_poll "the service reads the 5% step again" 5 ipc smoke readInstance service vgs.sound step

# Keep the Hyprland shortcut: the user's own bind holds XF86AudioMicMute.
settings_page_open vgs.sound
expect_poll "the microphone mute key names the user's bind" "$snd_user_hint" key_field vgs.sound mic-mute conflict
expect "only the key a user bind holds offers Keep the Hyprland shortcut" 1 snd_use_mine
settings_press --type RowAction "Keep the Hyprland shortcut" || fail "the click on Keep the Hyprland shortcut failed"
expect_poll "Keep the Hyprland shortcut unbinds the microphone mute shortcut" null snd_key mic-mute
expect_poll "the Hyprland layer no longer binds XF86AudioMicMute" \
  '[["M", "vgs.sound:mic-mute-alt"], ["XF86AUDIOLOWERVOLUME", "vgs.sound:volume-down"], ["XF86AUDIOMUTE", "vgs.sound:mute"], ["XF86AUDIORAISEVOLUME", "vgs.sound:volume-up"]]' snd_binds
rm -f -- "$sandbox/sound-user-mic"
type_keys -k XF86AudioMicMute || fail "XF86AudioMicMute failed"
expect_poll "the user's bind takes XF86AudioMicMute" 1 snd_marker "$sandbox/sound-user-mic"
expect "the microphone stays unmuted" false snd_muted vgs-smoke-microphone
settings_page_close vgs.sound

# Control: a Settings copy whose Keep the Hyprland shortcut sends the key in effect
# leaves the shortcut bound. Its write lands in the user file, so the
# reading follows the press.
snd_row_set keys -
expect "the configuration reloads with the manifest's keys" ok ipc shell reloadConfig
expect_poll "resetting the microphone key suppresses its occupied default again" "$snd_free_binds" snd_binds
publish_plugin_control sound-keep-conflicting-key vgs.settings snd_settings_control_source ||
  { fail "could not publish the sound-keep-conflicting-key control"; return 1; }
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.settings at ')
rescan "rescan picks the Settings copy"
settings_page_open vgs.sound
expect_poll "control: the copy's microphone mute key names the user's bind" "$snd_user_hint" key_field vgs.sound mic-mute conflict
expect_poll "control: the copy offers Keep the Hyprland shortcut too" 1 snd_use_mine
# The window mapped where the last press was, so the pointer moves before
# it presses.
rest_pointer || fail "control: resting the pointer failed"
settings_press --type RowAction "Keep the Hyprland shortcut" || fail "control: the click on the copy's Keep the Hyprland shortcut failed"
expect_poll "control: the copy's Keep the Hyprland shortcut writes the key in effect" '"XF86AUDIOMICMUTE"' snd_key mic-mute
expect_poll "control: a Keep the Hyprland shortcut that sends the key in effect leaves the shortcut bound" stayed snd_stays "$snd_all_binds" snd_binds
settings_page_close vgs.sound
snd_release_settings_control
rescan "rescan drops the Settings copy"
snd_row_set keys -
expect "the configuration reloads without the control's key" ok ipc shell reloadConfig

# The filter chain as the default: Down on the pane's slider lowers the
# speakers it plays to.
expect "the filter chain becomes the default output" ok ipc vgs.sound invoke output vgs-smoke-equalizer
expect_poll "the filter chain is WirePlumber's default sink" '"vgs-smoke-equalizer"' snd_audio '["defaults"]["sink"]'
snd_dsp_step() { # LABEL
  local eq sp
  eq="$(snd_volume vgs-smoke-equalizer)"
  sp="$(snd_volume vgs-smoke-speakers)"
  expect "$1: System opens on the Sound section" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
  snd_system_keyboard "$1: the deep link gives System the keyboard"
  expect_poll "$1: the deep link puts the keyboard on the output's Select" '["Select",""]' snd_focus
  expect "$1: the Select holding the keyboard is the output's" true snd_output_property activeFocus window
  type_keys -k Tab || fail "$1: Tab to the mute button failed"
  expect_poll "$1: Tab reaches the output's mute button" '["IconButton","Mute output"]' snd_focus
  type_keys -k Tab || fail "$1: Tab to the slider failed"
  expect_poll "$1: Tab reaches the output's slider" '["Slider",null]' snd_focus
  type_keys -k Down || fail "$1: Down on the slider failed"
  snd_dsp_was="$eq $sp"
}
snd_dsp_now() { echo "$(snd_volume vgs-smoke-equalizer) $(snd_volume vgs-smoke-speakers)"; }
snd_dsp_step "the filter chain"
read -r eq sp <<<"$snd_dsp_was"
expect_poll "Down lowers the speakers behind the filter and leaves the filter's own volume" "$eq $((sp - 5))" snd_dsp_now
expect "System hides" ok ipc shell hide window vgs.system

# Controls on one user copy of the plugin, each defect reaching one rule.
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs\.sound at ')
publish_plugin_control sound-behavior-control vgs.sound snd_control_module || { fail "the Sound control cannot be published"; return 1; }
snd_reload_pid="$(snd_subscriber)"
expect "the subscriber captured before source reload has a live PID" alive snd_pid_alive "$snd_reload_pid"
rescan "rescan picks the Sound copy"
expect_poll "source reload ends its previous subscriber" gone snd_pid_alive "$snd_reload_pid"
expect_poll "the copy's widget is placed" True snd_placed
expect_log "the copy is the one built" 1 'plugins: hidden by a higher-precedence plugin with the same id: vgs.sound'
snd_mic_control() { (failures=0 behaviour_failures=0; snd_mic_toggle SUPER+M -M logo -k m -m logo >"$sandbox/sound-mic-control.log"; echo "$failures"); }
expect "control: Super+M routed to output mute fails the microphone check" 1 snd_mic_control
sed 's/^/  CONTROL  /' "$sandbox/sound-mic-control.log"
snd_page_open
snd_page_control() { (failures=0 behaviour_failures=0; snd_page_check >"$sandbox/sound-page-control.log"; echo "$failures"); }
expect "control: a Sound link with no page handler fails the page check" 1 snd_page_control
sed 's/^/  CONTROL  /' "$sandbox/sound-page-control.log"
snd_page_close
snd_dsp_step "control"
read -r eq sp <<<"$snd_dsp_was"
expect_poll "control: an Audio with no DSP resolution moves the filter's own volume" "$((eq - 5)) $sp" snd_dsp_now
expect "System hides after the control" ok ipc shell hide window vgs.system
rm -f -- "${devices_dir:?}/calls/pactl.calls"
expect "control: the copy makes the headphones the default" ok ipc vgs.sound invoke output vgs-smoke-headphones
expect_poll "control: the headphones are the default" '"vgs-smoke-headphones"' snd_audio '["defaults"]["sink"]'
expect "control: a service that runs no pactl moves no player" stayed snd_stays '[]' snd_pactl
expect "control: the headphones go to 150% from outside the shell" "" "${shell_env[@]}" wpctl set-volume @DEFAULT_AUDIO_SINK@ 1.5
expect_poll "control: the headphones read 150%" 150 snd_volume vgs-smoke-headphones
type_keys -k XF86AudioRaiseVolume || fail "control: XF86AudioRaiseVolume failed"
expect_poll "control: an Audio that caps a step at 100% lowers a level above it" 100 snd_volume vgs-smoke-headphones
expect_poll "control: a display that ignores the focused output shows on both" "$(snd_all_screens)" snd_osd
expect "control: the headphones go back to 50%" "" "${shell_env[@]}" wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5
kill -- "-$devices_player_pid" 2>/dev/null || true
expect_poll "control: the player is gone" false snd_audio '["nodes"].__contains__("smoke-player")'
expect "control: System opens on the Sound section" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
expect_poll "control: the Sound pane is mounted" '["vgs.sound"]' window_panes
devices_audio_play
expect_poll "control: the test stream plays" true snd_audio '["nodes"].__contains__("smoke-player")'
expect "control: an Audio that builds its app rows once per snapshot lists no app that started" stayed snd_stays false snd_texts_hold FormRow 'Smoke Player'
expect "System hides after the controls" ok ipc shell hide window vgs.system
expect "the nested compositor removes the second output" ok hypr output remove "$snd_output"
expect_poll "the bars are as many as before" "$monitors" bar_count
: >"$snd_spawns"
read -r wx wy < <(snd_at_widget) || fail "control: the widget has no box"
hover "$wx" "$wy" || fail "control: hovering the widget failed"
middle_click "$wx" "$wy" || fail "control: the middle click on the widget failed"
expect_poll "control: a widget whose middle click runs wpctl leaves a record" '[["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]]' snd_spawned
expect_poll "control: that wpctl muted the headphones" true snd_muted vgs-smoke-headphones
expect "control: the headphones unmute from outside the shell" "" "${shell_env[@]}" wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
snd_release_control || { fail "the Sound control cannot be released"; return 1; }
rescan "rescan drops the Sound copy"
expect_poll "the shipped widget is placed again" True snd_placed
hypr_lua_restore sound || fail "hyprland.lua is put back after the Sound keys"
expect "the nested instance reloads without the Sound row's binds" ok hypr reload config-only

# PipeWire stopped: the unavailable state; started again: the speakers.
# Each stop and start runs in the row's own shell, so the new process
# groups reach the teardown's list.
devices_audio_stop >"$sandbox/sound-audio.out"
expect "the private PipeWire stops" stopped cat "$sandbox/sound-audio.out"
expect_poll "the widget draws the unavailable icon" '"volume-off"' snd_widget iconName
expect_poll "the widget says sound is not available" '"Sound is not available"' snd_widget tooltip
expect "a step answers unavailable" "refused: sound=unavailable" ipc vgs.sound invoke step up
expect "System opens on the Sound section without PipeWire" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
expect_poll "the pane says sound is not working" true snd_texts_hold EmptyState 'Sound is not working'
expect "System hides" ok ipc shell hide window vgs.system
devices_audio_start >"$sandbox/sound-audio.out"
expect "the private PipeWire starts again" started cat "$sandbox/sound-audio.out"
expect "the restarted PipeWire's process group is in the teardown's list" kept snd_pgid_kept
expect_poll "after a lost connection the widget reads the speakers again" true snd_tooltip_names 'Smoke Speakers'

# A shell that starts while PipeWire is stopped connects once it starts.
# The private launch control strips the reconnect variable before starting Quickshell.
snd_cold() { # LABEL TREE WANT
  devices_audio_stop >"$sandbox/sound-audio.out"
  expect "$1: the private PipeWire stops" stopped cat "$sandbox/sound-audio.out"
  stop_shell || fail "$1: the shell stops"
  start_shell "$2" "$sandbox/qs-sound-$3.log" bar "${@:4}" || fail "$1: the shell starts with PipeWire stopped"
  expect_poll "$1: the widget starts unavailable" '"volume-off"' snd_widget iconName
  devices_audio_start >"$sandbox/sound-audio.out"
  expect "$1: the private PipeWire starts" started cat "$sandbox/sound-audio.out"
  expect "$1: its process group is in the teardown's list" kept snd_pgid_kept
}
snd_cold "a cold start" "$repo" cold
expect_poll "a shell started without PipeWire reads the speakers once it starts" true snd_tooltip_names 'Smoke Speakers'
snd_reconnect_env="$sandbox/sound-no-reconnect.bash"
snd_reconnect_setpriv="$sandbox/sound-no-reconnect-setpriv"
if printf 'unset BASH_ENV\nshopt -s expand_aliases\nalias exec=%q\nalias setpriv=%q\n' \
    'exec ' "$(printf '%q' "$snd_reconnect_setpriv")" >"$snd_reconnect_env" && {
    printf '%s\n' '#!/usr/bin/env bash'
    printf 'shell_dir=%q\n' "$repo/shell"
    cat <<'BASH'
if [[ $# == 6 && $1 == --pdeathsig && $2 == TERM && $3 == -- && $4 == qs &&
      $5 == -p && $6 == "$shell_dir" ]]; then
  unset QS_PIPEWIRE_IMMEDIATE_RECONNECT
fi
exec setpriv "$@"
BASH
  } >"$snd_reconnect_setpriv" && chmod 700 -- "$snd_reconnect_setpriv"; then
  snd_cold "control" "$repo" control "BASH_ENV=$snd_reconnect_env"
  expect "control: a runner without the reconnect variable leaves the widget unavailable" stayed snd_stays '"volume-off"' snd_widget iconName
  stop_shell || fail "the control shell stops"
  start_shell "$repo" "$sandbox/qs-sound-restored.log" || fail "the shell starts again after the reconnect control"
else
  fail "the reconnect launch stand-in could not be prepared"
fi
expect_poll "the restored shell reads the speakers" true snd_tooltip_names 'Smoke Speakers'

kill -- "-$devices_player_pid" 2>/dev/null || true
snd_remove_recorders
expect "Sound disables before fixture cleanup" ok ipc shell setPluginEnabled vgs.sound false
expect_poll "the final subscriber has ended" absent snd_subscriber
rm -f -- "${devices_dir:?}/pactl.events" "${devices_dir:?}"/sound-{old-cards,new-sources}{,.waiting}
device_reply_clear pactl
user_config_restore "$snd_saved"
expect "the configuration reloads as the row found it" ok ipc shell reloadConfig
expect_poll "vgs.system's enablement is as the row found it" "$snd_system_was" plugin_enabled vgs.system
expect_poll "vgs.sound's enablement is as the row found it" "$snd_sound_was" plugin_enabled vgs.sound
smoke_row_abandon=()
