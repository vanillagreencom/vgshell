# Sourced by harness.sh; owns the sandbox's device fakes, the stand-ins
# for device commands and the guards a device row starts behind
# (docs/architecture/validation.md § Host safety). No smoke row may reach
# the host's audio, radios, network, VPN, DDC or hidraw: the sandbox shares
# the host's devices and files.
#
# The contract a row builds on:
# - devices_env_words, which the harness puts in every sandbox process's
#   environment: PIPEWIRE_RUNTIME_DIR names the sandbox runtime dir, and
#   VGS_DEV_ROOT, VGS_SYSFS_ROOT and VGS_HID_FAKE name the brightness
#   helper's device tree, sysfs tree and feature-report socket under the
#   sandbox.
# - The stand-ins, device_stand_in_names, each $shim/<name>, first on
#   every sandbox shell's PATH for the whole run: each records its argv
#   and answers from files a row plants, never the host's command
#   (scripts/smoke/fixtures/devices/stand-in.py). device_reply plants an
#   answer, device_reply_clear removes a stand-in's planted answers,
#   device_transcript a bluetoothctl session, device_calls reads the
#   record. A row that needs a stand-in to answer its own way stands over
#   it with sentinel_stand_over and puts it back with sentinel_restore,
#   as with the authentication sentinels.
#   pw-play, the core's sound player, stands in too: it records the file
#   it was asked to play and exits 0, so no row sounds a speaker.
#   The Chromium-family browsers stand in too, so a link a row opens in a
#   browser profile starts no browser (shell/Commons/DesktopLaunch.js).
#   lpstat, ipptool and ippfind answer from the sandbox's CUPS world, so
#   no shell reaches the host's CUPS, the network's printers or a printer
#   (scripts/smoke/fixtures/devices/cups.py).
# - bluez drives the planted adapter as BlueZ would, bluez_follow makes
#   the rfkill stand-in move it as bluetoothd follows rfkill, and
#   rfkill_hard moves a hardware switch, for a Bluetooth row.
# - devices_up starts the fakes once per run, on a row's first call, and
#   leaves them up: python-dbusmock's bluez5 and networkmanager templates
#   on the sandbox system bus with one adapter, one device and one Wi-Fi
#   device planted, a private PipeWire and WirePlumber with null nodes
#   only, the HID feature-report fake, and the cups-pk-helper stand-in on
#   the sandbox system bus over the CUPS world.
# - cups_world JSON sets keys of the CUPS world, cups.py's
#   STATE/cups.json; cups_signal MEMBER PRINTER sends one CUPS
#   notification on the sandbox system bus, as cupsd's dbus notifier does
#   for a change the row made to the world. The world starts empty: a
#   running scheduler with no printer. cups_uninstalled_copy DEST writes
#   the copy of vgs.printers a computer without CUPS reads as not
#   installed. Quickshell 0.3.1's Bluetooth,
#   Networking and Pipewire singletons look for their service once, when
#   a plugin first reads them, and never watch for it to appear
#   (bluetooth/bluez.cpp, network/nm/backend.cpp,
#   services/pipewire/connection.cpp), so a row calls it before it enables
#   a plugin that reads one.
# - devices_voice_feed_default sets the private PipeWire's default source
#   to the loopback source side, devices_voice_feed_default_source reads
#   that default, devices_voice_feed FILE plays a recorded voice into the
#   loopback, whose source side a capture names as its microphone, and
#   devices_voice_feed_state reads whether a capture reads it, for the
#   Jarvis self-test (scripts/jarvis-selftest.sh).
# - devices_speaker_record OUT records the private speakers' monitor as
#   timestamped peak blocks, devices_speaker_stop stops that recorder, and
#   devices_speaker_sounds CAPTURE reads sound spans for the Jarvis self-test.
# - devices_ready ROW, a device row's first line: devices_up, then
#   devices_guard over the running shell. A missing prerequisite or a
#   guard that reads a leak records ROW not measured and returns 1, and
#   the row returns; an unreadable shell environment or a fake that fails
#   to start fails the row.
devices_dir="$sandbox/devices"
devices_dev_root="$devices_dir/dev"
devices_sysfs_root="$devices_dir/sys"
devices_hid_socket="$rt_dir/hid-fake.sock"
devices_hid_log="$devices_dir/hid-fake.calls"
devices_fixtures="$repo/scripts/smoke/fixtures/devices"
devices_env_words=(PIPEWIRE_RUNTIME_DIR="$rt_dir" VGS_DEV_ROOT="$devices_dev_root"
  VGS_SYSFS_ROOT="$devices_sysfs_root" VGS_HID_FAKE="$devices_hid_socket")
device_stand_in_names=(rfkill tailscale ddcutil brightnessctl nmcli nordvpn ip iw ufw dnsmasq nm-connection-editor pactl pw-play bluetoothctl systemctl udevadm modprobe xdg-open gum
  chromium google-chrome-stable brave vivaldi-stable microsoft-edge-stable lpstat ipptool ippfind vgs-kill-switch
  timedatectl locate)
mkdir -p -- "$devices_dir/calls" "$devices_dir/replies"

# The child-lifetime row needs the real sleep-watch protocol without a
# logind inhibitor. These inert tools never emit PrepareForSleep. Keep
# and restore any earlier row's shim, including an absent one.
devices_child_lifetime_setup() {
  local name python
  python="$(command -v python3)" || return
  mkdir -p -- "$devices_dir/child-lifetime-saved"
  for name in systemd-inhibit busctl dbus-monitor; do
    if [[ -e $shim/$name ]]; then
      cp -p -- "$shim/$name" "$devices_dir/child-lifetime-saved/$name"
    fi
    printf '#!/usr/bin/env bash\nexec %q %q %q %q "$@"\n' "$python" "$repo/scripts/smoke/fixtures/child-lifetime.py" "$name" "$devices_dir" >"$shim/$name"
    chmod 755 "$shim/$name"
  done
}
devices_child_lifetime_restore() {
  local name
  for name in systemd-inhibit busctl dbus-monitor; do
    if [[ -e $devices_dir/child-lifetime-saved/$name ]]; then
      mv -- "$devices_dir/child-lifetime-saved/$name" "$shim/$name"
    else
      rm -f -- "${shim:?}/$name"
    fi
  done
  rmdir -- "$devices_dir/child-lifetime-saved"
}

# devices_write_stand_ins: every stand-in written into $shim, and rfkill's
# state reset to the fixture's two unblocked radios. The harness calls it
# before the first shell starts, so no shell ever resolves one of these
# names on the host. The interpreter is resolved once, here, so a row's
# PATH cannot change what a stand-in runs. gio is split: `gio open` and
# `gio launch`, which start a program outside the sandbox, such as a
# browser, go to the stand-in, which records them; its other subcommands
# only read, such as the `gio mime` the launcher's open-with list runs, and
# go to the host's gio.
devices_write_stand_ins() {
  local python name gio_bin clock_match
  python="$(command -v python3)" || { printf 'qml-smoke: status=not-measured missing=python3\n'; exit 77; }
  cp -- "$devices_fixtures/rfkill.json" "$devices_dir/rfkill.json"
  printf 'UTC\n' >"$devices_dir/timezone"
  # Clock runs its Python helper by path. Substitute it in the disposable
  # product tree before the scanner publishes plugin snapshots. Archived
  # trees without time zone settings have no helper to replace.
  if [[ -d $repo/shell/plugins/vgs.clock ]]; then
    [[ $repo == "$sandbox/repo" && ! -L $repo ]] || return 1
    "$python" - "$repo/shell/plugins/vgs.clock" "$devices_fixtures/stand-in.py" "$devices_dir" <<'PY' || return 1
import json, pathlib, sys
clock, fixture, state = map(pathlib.Path, sys.argv[1:])
helper = clock / "locate.py"
manifest = json.loads((clock / "manifest.json").read_text())
if "timeZone" not in manifest["settings"] and not helper.exists():
    sys.exit(0)
if not helper.is_file() or helper.is_symlink() or not fixture.is_file():
    sys.exit("devices: Clock location fixture or copied helper missing")
script = f"""import os, runpy, sys
if os.environ.get("VGS_TEST_RUN") != "1":
    sys.exit("Clock location fixture outside test run")
sys.argv[:1] = [{str(fixture)!r}, "locate", {str(state)!r}]
runpy.run_path(sys.argv[0], run_name="__main__")
"""
replacement = helper.with_suffix(".fixture")
with replacement.open("x") as out:
    out.write(script)
replacement.replace(helper)
if helper.read_text() != script:
    sys.exit("devices: Clock location fixture unavailable")
PY
  fi
  # The watch runs its subscription helper by path. Replace the disposable
  # copy before the plugin snapshot so it never opens the host's CUPS socket.
  local subscription="$repo/shell/plugins/vgs.printers/bin/printers-subscription"
  if [[ -f $subscription ]]; then
    [[ $repo == "$sandbox/repo" && ! -L $repo && ! -L $subscription ]] || return 1
    "$python" - "$subscription" "$devices_fixtures/cups.py" "$devices_dir" <<'PY' || return 1
import pathlib, sys
helper, fixture, state = map(pathlib.Path, sys.argv[1:])
if any(part.is_symlink() for part in helper.parents):
    sys.exit("devices: subscription fixture requires a copied tree")
# The service clears the environment before starting the watch.
script = f"""#!/usr/bin/env python3
import runpy, sys
sys.argv[:1] = [{str(fixture)!r}, "subscription", {str(state)!r}]
runpy.run_path(sys.argv[0], run_name="__main__")
"""
replacement = helper.with_suffix(".fixture")
with replacement.open("x") as out:
    out.write(script)
replacement.chmod(0o755)
replacement.replace(helper)
if helper.read_text() != script:
    sys.exit("devices: subscription fixture unavailable")
PY
  fi
  rm -f -- "${devices_dir:?}/cups.json"
  for name in "${device_stand_in_names[@]}"; do
    printf '#!/usr/bin/env bash\nexec %q %q %q %q "$@"\n' "$python" "$devices_fixtures/stand-in.py" "$name" "$devices_dir" >"$shim/$name"
    chmod 755 "$shim/$name"
  done
  # Only Clock's timedated filter follows the fixture FIFO. Keep other
  # monitors on the harness's filtered PATH for its private buses.
  if command -v dbus-monitor >/dev/null; then
    clock_match="type='signal',sender='org.freedesktop.timedate1',path='/org/freedesktop/timedate1',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',arg0='org.freedesktop.timedate1'"
    mkfifo -- "$devices_dir/clock-events" || return 1
    printf '#!/usr/bin/env bash\nif [[ $# == 2 && $1 == --system && $2 == %q ]]; then\n  exec %q %q clock-monitor %q "$@"\nfi\nexec %q "$@"\n' \
      "$clock_match" "$python" "$devices_fixtures/stand-in.py" "$devices_dir" "$sandbox/host-path/dbus-monitor" >"$shim/dbus-monitor" || return 1
    chmod 755 "$shim/dbus-monitor" || return 1
  fi
  if gio_bin="$(command -v gio)"; then
    printf '#!/usr/bin/env bash\ncase ${1-} in open|launch) exec %q %q gio %q "$@" ;; esac\nexec %q "$@"\n' "$python" "$devices_fixtures/stand-in.py" "$devices_dir" "$gio_bin" >"$shim/gio"
    chmod 755 "$shim/gio"
  fi
}

# device_reply [--stderr TEXT] NAME STATUS STDOUT ARGV...: NAME's stand-in
# answers the call whose argv is ARGV with STDOUT and, with --stderr, TEXT
# on stderr, each with a newline added when it lacks one, and STATUS. The
# flag goes before NAME, so no ARGV word is read as an option. A later
# reply for the same argv replaces the earlier reply.
device_reply() { # [--stderr TEXT] NAME STATUS STDOUT ARGV...
  local stderr=()
  if [[ $1 == --stderr ]]; then stderr=("$2"); shift 2; fi
  python3 - "$devices_dir/replies/$1.json" "${#stderr[@]}" "${stderr[@]}" "$2" "$3" "${@:4}" <<'PY'
import json, os, sys
path, args = sys.argv[1], sys.argv[3:]
stderr, args = (args[0], args[1:]) if sys.argv[2] == "1" else (None, args)
status, stdout, argv = int(args[0]), args[1], args[2:]
line = lambda text: text if text == "" or text.endswith("\n") else text + "\n"
rows = json.load(open(path)) if os.path.exists(path) else []
rows = [row for row in rows if row["argv"] != argv]
row = {"argv": argv, "stdout": line(stdout), "status": status}
if stderr is not None:
    row["stderr"] = line(stderr)
rows.append(row)
with open(path + ".next", "w") as out:
    json.dump(rows, out)
os.replace(path + ".next", path)
PY
}
# device_reply_clear NAME: removes all planted replies for NAME.
device_reply_clear() { # NAME
  rm -f -- "$devices_dir/replies/$1.json"
}
# device_transcript STEPS_JSON: the session bluetoothctl with no argument,
# or with `--agent CAPABILITY`, replays, steps as stand-in.py reads them;
# `-` removes it.
device_transcript() { # STEPS_JSON|-
  if [[ $1 == - ]]; then rm -f -- "$devices_dir/replies/bluetoothctl.transcript.json"; return; fi
  printf '%s\n' "$1" >"$devices_dir/replies/bluetoothctl.transcript.json"
}
# device_calls NAME: every call NAME's stand-in recorded, as one JSON list,
# `[]` before the first.
device_calls() { # NAME
  python3 - "$devices_dir/calls/$1.calls" <<'PY'
import json, os, sys
path = sys.argv[1]
print(json.dumps([json.loads(line) for line in open(path)] if os.path.exists(path) else []))
PY
}
# cups_world JSON: each key of the object JSON set in the CUPS world, the
# others kept, so a planted world keeps the subscriptions; prints
# `world=set`.
cups_world() { # JSON
  python3 - "$devices_fixtures/cups.py" "$devices_dir" "$1" <<'PY'
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("cups", sys.argv[1])
cups = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cups)
doc = cups.load(sys.argv[2])
doc.update(json.loads(sys.argv[3]))
cups.save(sys.argv[2], doc)
print("world=set")
PY
}
# cups_uninstalled_copy DEST: the repository's vgs.printers copied to DEST
# as a computer without CUPS sees it (cups.py `uninstalled`); prints
# `copy=written`.
cups_uninstalled_copy() { python3 "$devices_fixtures/cups.py" uninstalled "$repo/shell/plugins/vgs.printers" "$1"; }
# cups_signal MEMBER PRINTER: one org.cups.cupsd.Notifier signal on the
# sandbox system bus; prints `signal=sent`.
cups_signal() { "${shell_env[@]}" python3 "$devices_fixtures/cups.py" signal "$devices_dir" "$1" "$2"; }
# rfkill_state [DIR]: the rfkill stand-in's radios as [[type, soft,
# hard], ...], from the state directory DIR, the harness's by default.
rfkill_state() { python3 -c 'import json,sys; print(json.dumps([[d["type"], d["soft"], d["hard"]] for d in json.load(open(sys.argv[1]))["devices"]]))' "${1:-$devices_dir}/rfkill.json"; }

# bluez VERB ARG...: one of world.py's verbs on the planted adapter, hci0,
# its answer on stdout; world.py's header holds each verb's arguments and
# answer. A Bluetooth row adds nearby devices, pairs a held one, holds
# discovery's confirmation and moves properties as BlueZ would through it.
bluez_adapter_path=/org/bluez/hci0
bluez() { "${shell_env[@]}" python3 "$devices_fixtures/world.py" "unix:path=$rt_dir/system-bus" "$@"; }
# bluez_follow auto|manual|off: whether the rfkill stand-in moves hci0's
# Powered and PowerState as bluetoothd follows rfkill, with its AutoEnable
# powering the adapter up on an unblock (auto) or not (manual)
# (stand-in.py). Off by default, so no other row's rfkill call reaches the
# mock.
bluez_follow() { # auto|manual|off
  case "$1" in
    off) rm -f -- "${devices_dir:?}/bluez-follow.json" ;;
    auto|manual) printf '{"adapter": "%s", "autoEnable": %s}\n' "$bluez_adapter_path" "$([[ $1 == auto ]] && echo true || echo false)" >"$devices_dir/bluez-follow.json" ;;
    *) echo "bluez_follow: refused: mode=$1 want=auto|manual|off" >&2; return 1 ;;
  esac
}
# rfkill_hard TYPE blocked|unblocked: a hardware switch moves every TYPE
# radio's hard block in the rfkill stand-in's state, followed by hci0 as
# bluez_follow sets.
rfkill_hard() { # TYPE blocked|unblocked
  "${shell_env[@]}" python3 - "$devices_fixtures/stand-in.py" "$devices_dir" "$1" "$2" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("stand_in", sys.argv[1])
stand_in = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stand_in)
if sys.argv[4] not in ("blocked", "unblocked"):
    sys.exit("rfkill_hard: refused: state=" + sys.argv[4])
stand_in.set_hard(sys.argv[2], sys.argv[3], sys.argv[4])
PY
}

# devices_state: `down` before devices_up, `up` once every fake answered,
# `missing=<a,b>` for absent prerequisites, `failed=<key>` for a fake that
# did not start. devices_pid maps pipewire, wireplumber, bluez, network,
# hid and cups to the pid devices_up spawned; each is its own process group,
# which the teardown stops.
devices_state=down
declare -gA devices_pid=()
devices_last_ready=not-started
devices_missing_since=""
devices_check() { # ROW
  [[ $devices_state == up ]] || return 0
  local name status=0 reading="" cause=""
  for name in pipewire wireplumber bluez network hid cups; do
    if ! kill -0 "${devices_pid[$name]}" 2>/dev/null; then
      wait "${devices_pid[$name]}" 2>/dev/null || status=$?
      cause="stand-in=$name reason=process-ended exit=$status"
      break
    fi
  done
  if [[ -z $cause ]]; then
    if ! reading="$("${shell_env[@]}" python3 "$devices_fixtures/world.py" "unix:path=$rt_dir/system-bus" check 2>&1)"; then
      cause="$reading"
    fi
  fi
  if [[ -n $cause ]]; then
    [[ -n $devices_missing_since ]] || devices_missing_since="$EPOCHREALTIME"
    local row_class=behaviour
    fail "$1: world=unavailable $cause since=$devices_missing_since last-ready=$devices_last_ready"
    for name in "$devices_dir"/*.log "$sandbox/system-bus.log"; do
      [[ -f $name ]] || continue
      printf '        world-log=%s\n' "$name"
      tail -n 20 -- "$name" | sed 's/^/        /'
    done
    return 1
  fi
  devices_last_ready="$1@$EPOCHREALTIME"
}
devices_up() {
  local missing=() name planted
  case "$devices_state" in
    up) return 0 ;;
    missing=*) return 77 ;;
    failed=*) return 1 ;;
  esac
  for name in pipewire wireplumber; do command -v "$name" >/dev/null 2>&1 || missing+=("$name"); done
  python3 -c 'import dbusmock' >/dev/null 2>&1 || missing+=(python-dbusmock)
  if [[ ${#missing[@]} -gt 0 ]]; then
    devices_state="missing=$(IFS=,; echo "${missing[*]}")"
    return 77
  fi
  devices_audio_spawn || return 1
  spawn "$devices_dir/bluez.log" "${shell_env[@]}" python3 -m dbusmock --system --template bluez5
  devices_pid[bluez]="$spawn_pid"
  spawn "$devices_dir/network.log" "${shell_env[@]}" python3 -m dbusmock --system --template networkmanager
  devices_pid[network]="$spawn_pid"
  planted="$("${shell_env[@]}" python3 "$devices_fixtures/world.py" "unix:path=$rt_dir/system-bus" 2>&1)" || true
  if [[ $planted != world=planted ]]; then
    printf '%s\n' "$planted" >"$devices_dir/world.log"
    devices_failed world "$devices_dir/world.log"
    return 1
  fi
  spawn "$devices_dir/hid-fake.log" "${shell_env[@]}" python3 "$devices_fixtures/hid-fake.py" \
    "$devices_hid_socket" "$devices_fixtures/hid-world.json" "$devices_dev_root" "$devices_sysfs_root" "$devices_hid_log"
  devices_pid[hid]="$spawn_pid"
  for _ in $(seq 1 50); do [[ -S $devices_hid_socket ]] && break; sleep 0.1; done
  if [[ ! -S $devices_hid_socket ]]; then devices_failed hid-fake "$devices_dir/hid-fake.log"; return 1; fi
  spawn "$devices_dir/cups.log" "${shell_env[@]}" python3 "$devices_fixtures/cups.py" helper "$devices_dir"
  devices_pid[cups]="$spawn_pid"
  for _ in $(seq 1 50); do grep -qx 'helper=ready' "$devices_dir/cups.log" 2>/dev/null && break; sleep 0.1; done
  if ! grep -qx 'helper=ready' "$devices_dir/cups.log" 2>/dev/null; then devices_failed cups "$devices_dir/cups.log"; return 1; fi
  for name in pipewire wireplumber bluez network hid cups; do
    local log="$devices_dir/$name.log"
    [[ $name == hid ]] && log="$devices_dir/hid-fake.log"
    if ! kill -0 "${devices_pid[$name]}" 2>/dev/null; then devices_failed "$name" "$log"; return 1; fi
  done
  devices_state=up
  devices_last_ready="startup@$EPOCHREALTIME"
}
# devices_audio_spawn: the private PipeWire, once its socket is there,
# then its WirePlumber, recorded in devices_pid. PIPEWIRE_CONFIG_DIR names
# the fixture directory alone, so no host fragment reaches the daemon;
# clients keep the host's client.conf, which the sandbox daemon does not
# read. A PipeWire whose socket is not there after 5 s fails as the
# pipewire fake.
devices_audio_spawn() {
  spawn "$devices_dir/pipewire.log" "${shell_env[@]}" PIPEWIRE_CONFIG_DIR="$devices_fixtures/pipewire" pipewire
  devices_pid[pipewire]="$spawn_pid"
  for _ in $(seq 1 50); do [[ -S $rt_dir/pipewire-0 ]] && break; sleep 0.1; done
  if [[ ! -S $rt_dir/pipewire-0 ]]; then devices_failed pipewire "$devices_dir/pipewire.log"; return 1; fi
  mkdir -p -- "$home/.config/wireplumber/wireplumber.conf.d"
  cp -- "$devices_fixtures/wireplumber/90-vgs-smoke.conf" "$home/.config/wireplumber/wireplumber.conf.d/"
  spawn "$devices_dir/wireplumber.log" "${shell_env[@]}" wireplumber --profile vgs-smoke
  devices_pid[wireplumber]="$spawn_pid"
}
# devices_audio_stop: the private WirePlumber and PipeWire stopped through
# the process groups devices_up spawned, never by name, and waited for up
# to 5 s: `stopped` once both are gone and PipeWire's socket with them,
# else `running=<name>` for one still alive or `socket=left`. A row that
# stops them starts them again with devices_audio_start before it ends, so
# the rows after it find them up. Both run in the caller's own shell,
# never inside $(...): the start's process groups must reach the
# teardown's list, so a row writes the answer to a file and reads that.
devices_audio_stop() {
  local name
  for name in wireplumber pipewire; do kill -TERM -- "-${devices_pid[$name]}" 2>/dev/null || true; done
  for _ in $(seq 1 50); do
    kill -0 "${devices_pid[pipewire]}" 2>/dev/null || kill -0 "${devices_pid[wireplumber]}" 2>/dev/null || break
    sleep 0.1
  done
  for name in pipewire wireplumber; do
    if kill -0 "${devices_pid[$name]}" 2>/dev/null; then echo "running=$name"; return; fi
  done
  if [[ -S $rt_dir/pipewire-0 ]]; then echo socket=left; return; fi
  echo stopped
}
# devices_audio_start: the private PipeWire and WirePlumber started again
# after devices_audio_stop: `started`, or `failed`, with the fake's log
# tail through devices_failed.
devices_audio_start() {
  if devices_audio_spawn && kill -0 "${devices_pid[wireplumber]}" 2>/dev/null; then echo started; else echo failed; fi
}
# devices_audio_play: a test stream, Smoke Player, playing silence to the
# private PipeWire's default sink in the sandbox's environment alone, as
# an app does: application.name "Smoke Player", node.name smoke-player.
# Its process group is devices_player_pid, which the caller stops with
# `kill -- -$devices_player_pid`; the teardown stops it too. Like every
# spawn, it runs in the caller's own shell, never inside $(...), so the
# group reaches the teardown's list.
devices_player_pid=""
devices_audio_play() {
  spawn "$devices_dir/player.log" "${shell_env[@]}" pw-cat --playback --raw -P '{ application.name = "Smoke Player" node.name = "smoke-player" }' /dev/zero
  devices_player_pid="$spawn_pid"
}
# The late Bluetooth output is another null adapter in the private graph.
# The production-shaped WirePlumber name marks it as a BlueZ sink. No
# Bluetooth monitor or radio is involved. pw-cli create-node and destroy
# own this fixture, and object.linger keeps it after the creating CLI exits.
devices_bluetooth_sink=bluez_output.00_00_00_00_00_01.1
devices_bluetooth_sink_present=false
devices_bluetooth_sink_add() {
  "${shell_env[@]}" pw-cli create-node adapter "{
    factory.name = support.null-audio-sink
    node.name = $devices_bluetooth_sink
    node.description = \"Smoke Bluetooth\"
    media.class = Audio/Sink
    device.api = bluez5
    audio.position = [ FL FR ]
    priority.session = 200
    object.linger = true
  }" || return
  devices_bluetooth_sink_present=true
}
devices_bluetooth_sink_remove() {
  [[ $devices_bluetooth_sink_present == true ]] || return 0
  "${shell_env[@]}" pw-cli destroy "$devices_bluetooth_sink" || return
  devices_bluetooth_sink_present=false
}
# devices_audio: the private PipeWire as `pw-dump` reads it in the
# sandbox's environment alone, as one JSON object: `defaults`, the default
# sink's and source's names from WirePlumber's `default` metadata, plus
# the configured sink's name, each null for none; `nodes`, each node that carries a volume, by name, as [volume,
# muted], the volume the cube root of its first channel's, as Quickshell
# reads it, to two places; and `links`, each link as [output node, input
# node] by name, sorted. A failed dump fails.
devices_audio() {
  "${shell_env[@]}" pw-dump | python3 -c '
import json, sys
objects = json.load(sys.stdin)
names, nodes, links, defaults = {}, {}, set(), {"sink": None, "source": None, "configuredSink": None}
for o in objects:
    if o.get("type") != "PipeWire:Interface:Node": continue
    info = o.get("info") or {}
    props = info.get("props") or {}
    names[o["id"]] = props.get("node.name")
    for param in (info.get("params") or {}).get("Props") or []:
        if param.get("channelVolumes"):
            nodes[props.get("node.name")] = [round(param["channelVolumes"][0] ** (1 / 3), 2), param.get("mute", False)]
for o in objects:
    if o.get("type") == "PipeWire:Interface:Link":
        info = o.get("info") or {}
        links.add((names.get(info.get("output-node-id")), names.get(info.get("input-node-id"))))
    if o.get("type") == "PipeWire:Interface:Metadata" and (o.get("props") or {}).get("metadata.name") == "default":
        for entry in o.get("metadata") or []:
            key = {"default.audio.sink": "sink", "default.audio.source": "source",
                   "default.configured.audio.sink": "configuredSink"}.get(entry.get("key"))
            if key is not None and isinstance(entry.get("value"), dict): defaults[key] = entry["value"].get("name")
print(json.dumps({"defaults": defaults, "nodes": nodes, "links": sorted([list(l) for l in links])}, sort_keys=True))
'
}
# The voice feed, the loopback the private PipeWire's configuration holds:
# a recorded voice reaches a capture only through it.
# devices_voice_feed_state: the feed as `pw-dump` reads it in the sandbox's
# environment alone: `ready` when its sink and its source are there and a
# capture stream reads the source, else the first part missing,
# `absent=sink`, `absent=source` or `absent=recorder`. The loopback joins
# its two sides without a link, so a link that leaves the source is a
# reader's. A failed dump fails.
# devices_voice_feed FILE: FILE, a sound file, played into the feed's sink
# in the sandbox's environment alone, until it ends. The stream names the
# sink as its only target, so it plays nowhere when the sink is not there.
devices_voice_feed_sink=vgs-smoke-voice-feed
devices_voice_feed_source=vgs-smoke-voice
devices_voice_feed_state() {
  "${shell_env[@]}" pw-dump | python3 -c '
import json, sys
sink, source = sys.argv[1:]
objects = json.load(sys.stdin)
ids = {o["id"]: ((o.get("info") or {}).get("props") or {}).get("node.name") for o in objects if o.get("type") == "PipeWire:Interface:Node"}
names = set(ids.values())
readers = {ids.get((o.get("info") or {}).get("output-node-id")) for o in objects if o.get("type") == "PipeWire:Interface:Link"}
print("absent=sink" if sink not in names else "absent=source" if source not in names else "absent=recorder" if source not in readers else "ready")
' "$devices_voice_feed_sink" "$devices_voice_feed_source"
}
devices_voice_feed_default_source() {
  devices_audio | python3 -c 'import json,sys; print((json.load(sys.stdin).get("defaults") or {}).get("source") or "absent")'
}
devices_voice_feed_default() {
  "${shell_env[@]}" pw-metadata -n default 0 default.configured.audio.source \
    "{ \"name\": \"$devices_voice_feed_source\" }" Spa:String:JSON >/dev/null
}
devices_voice_feed() { # FILE
  # The feed stands in for the speaker. Jarvis fades ordinary playback
  # during capture, which silences this input before speech onset.
  "${shell_env[@]}" pw-cat --playback --target "$devices_voice_feed_sink" \
    -P '{ node.name = "smoke-voice-player" media.role = Communication node.dont-fallback = true node.dont-reconnect = true }' -- "$1"
}

# devices_speaker_record OUT: timestamped 10 ms peak blocks from the
# private speakers' monitor, written as JSONL. The recorder is a process
# group the caller's teardown can stop.
devices_speaker_pid=""
devices_speaker_record() { # OUT
  spawn "$devices_dir/speaker-record.log" "${shell_env[@]}" python3 -c '
import json, signal, subprocess, sys, time
out = sys.argv[1]
rate, samples_per_block, bytes_per_sample = 16000, 160, 2
cmd = ["pw-record", "--target", "vgs-smoke-speakers", "-P", "{ stream.capture.sink = true node.name = \"vgs-smoke-speaker-record\" node.dont-fallback = true node.dont-reconnect = true }", "--rate", "16000", "--channels", "1", "--format", "s16", "--latency", "10ms", "--raw", "-"]
child = subprocess.Popen(cmd, stdout=subprocess.PIPE)
pending = b""
def stop(signum, frame):
    child.terminate()
signal.signal(signal.SIGTERM, stop)
try:
    with open(out, "w", buffering=1) as file:
        while True:
            chunk = child.stdout.read(4096)
            if not chunk:
                break
            data = pending + chunk
            complete = len(data) // (samples_per_block * bytes_per_sample) * (samples_per_block * bytes_per_sample)
            arrival = time.time() * 1000
            total_samples = len(data) // bytes_per_sample
            for offset in range(0, complete, samples_per_block * bytes_per_sample):
                block = data[offset:offset + samples_per_block * bytes_per_sample]
                values = [int.from_bytes(block[i:i+2], "little", signed=True) for i in range(0, len(block), 2)]
                remaining = total_samples - offset // bytes_per_sample
                start = arrival - remaining * 1000 / rate
                file.write(json.dumps({"at": round(start), "peak": max(abs(v) for v in values) if values else 0}, separators=(",", ":")) + "\n")
            pending = data[complete:]
finally:
    if child.poll() is None:
        child.terminate()
    try:
        child.wait(timeout=5)
    except subprocess.TimeoutExpired:
        child.kill()
        child.wait()
' "$1"
  devices_speaker_pid="$spawn_pid"
}
# devices_speaker_stop: stop the speaker recorder process group and wait up
# to 5 s for it to leave.
devices_speaker_stop() {
  [[ -n ${devices_speaker_pid:-} ]] || return 0
  kill -TERM -- "-$devices_speaker_pid" 2>/dev/null || true
  for _ in $(seq 1 50); do kill -0 -- "-$devices_speaker_pid" 2>/dev/null || break; sleep 0.1; done
  if kill -0 -- "-$devices_speaker_pid" 2>/dev/null; then
    devices_speaker_pid=""
    return 1
  fi
  devices_speaker_pid=""
}
# devices_speaker_sounds CAPTURE: the loud spans in CAPTURE as JSON
# [[start_ms,end_ms], ...]. Absent, empty and partial input read as a state.
devices_speaker_sounds() { # CAPTURE
  python3 - "$1" <<'PY'
import json, os, sys
path = sys.argv[1]
if not os.path.exists(path):
    print("[]")
    sys.exit(0)
runs, current = [], None
try:
    lines = open(path, errors="replace")
except OSError:
    print("[]")
    sys.exit(0)
for line in lines:
    try:
        row = json.loads(line)
        at, peak = int(row["at"]), int(row["peak"])
    except Exception:
        continue
    if peak <= 100:
        continue
    if current is None:
        current = [at, at + 10]
    elif at - current[1] < 60:
        current[1] = at + 10
    else:
        runs.append(current)
        current = [at, at + 10]
if current is not None:
    runs.append(current)
print(json.dumps(runs, separators=(",", ":")))
PY
}
devices_failed() { # KEY LOG
  devices_state="failed=$1"
  fail "devices_up: the $1 fake did not start: $2"
  tail -n 20 -- "$2" | sed 's/^/        /'
}

# devices_guard PID: `inside` when process PID's environment keeps every
# device it can reach inside the sandbox, else the first rule it breaks as
# `leak=<rule> value=<value>`. It exits non-zero with a reason on stderr
# when its environment cannot be read. The rules, one table: system-bus, its
# DBUS_SYSTEM_BUS_ADDRESS is the sandbox's system bus; pipewire-runtime,
# PIPEWIRE_RUNTIME_DIR lies in the sandbox runtime dir; hardware-root,
# VGS_DEV_ROOT, VGS_SYSFS_ROOT and VGS_HID_FAKE each lie in the sandbox
# or its runtime dir; path-shim, every stand-in name resolves on its PATH
# to $shim/<name>. An explicit private root also permits its exact names,
# only within the owned sandbox/runtime. An unset variable breaks its rule.
devices_guard() { # PID [PRIVATE_ROOT]
  python3 - "$1" "$rt_dir" "$sandbox" "$shim" "${2:-}" "${device_stand_in_names[@]}" <<'PY'
import os, sys
pid, rt, sandbox, shim, private, names = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6:]
try:
    raw = open(f"/proc/{pid}/environ", "rb").read()
except OSError:
    print("devices_guard: environ=unreadable pid=" + pid, file=sys.stderr)
    sys.exit(1)
env = dict(item.split("=", 1) for item in raw.decode(errors="replace").split("\0") if "=" in item)
def within(path, roots):
    real = os.path.realpath(path)
    return any(real == os.path.realpath(r) or real.startswith(os.path.realpath(r) + os.sep) for r in roots)
if private and not within(private, [sandbox, rt]):
    print(f"leak=path-shim value=private-root={private}")
    sys.exit()
def resolves(name):
    for directory in env.get("PATH", "").split(":"):
        candidate = os.path.join(directory or ".", name)
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return "none"
checks = [("system-bus", "DBUS_SYSTEM_BUS_ADDRESS", lambda v: v == f"unix:path={rt}/system-bus"),
          ("pipewire-runtime", "PIPEWIRE_RUNTIME_DIR", lambda v: within(v, [rt])),
          ("test-run", "VGS_TEST_RUN", lambda v: v == "1")]
checks += [("hardware-root", var, lambda v: within(v, [sandbox, rt])) for var in ("VGS_DEV_ROOT", "VGS_SYSFS_ROOT", "VGS_HID_FAKE")]
for rule, var, holds in checks:
    value = env.get(var)
    if value is None or not holds(value):
        print(f"leak={rule} value={var}={value if value is not None else 'unset'}")
        sys.exit()
for name in names:
    found = resolves(name)
    if found != os.path.join(shim, name) and (not private or found != os.path.join(private, name)):
        print(f"leak=path-shim value={name}={found}")
        sys.exit()
print("inside")
PY
}
# devices_ready ROW: devices_up, then devices_guard over the running
# shell, shell_qs_pid. Returns 0 with both in order; otherwise ROW is not
# measured for missing prerequisites or a leak, or failed when no shell
# pid can be checked, a guard cannot read it, or a fake did not start.
devices_ready() { # ROW
  local status=0 reading
  devices_up || status=$?
  case "$status" in
    0) ;;
    77) not_measured "$1" "$devices_state"; return 1 ;;
    *) return 1 ;;
  esac
  if [[ -z ${shell_qs_pid:-} ]]; then
    fail "$1: the device guard has no shell pid to read"
    return 1
  fi
  reading="$(devices_guard "$shell_qs_pid")" || { fail "$1: the device guard could not read pid $shell_qs_pid"; return 1; }
  if [[ $reading != inside ]]; then not_measured "$1" "$reading"; return 1; fi
  ok "$1: the shell (pid $shell_qs_pid) reaches the sandbox's buses, PipeWire, device roots and stand-ins only"
}

# device_fds PID PATTERN: the paths process PID holds open that match the
# extended regex PATTERN, as one sorted JSON list, from /proc/PID/fd.
device_fds() { # PID PATTERN
  python3 - "$1" "$2" <<'PY'
import json, os, re, sys
pid, pattern = sys.argv[1], re.compile(sys.argv[2])
held = set()
for fd in os.listdir(f"/proc/{pid}/fd"):
    try:
        target = os.readlink(f"/proc/{pid}/fd/{fd}")
    except OSError:
        continue
    if pattern.search(target):
        held.add(target)
print(json.dumps(sorted(held)))
PY
}
# devices_system_tree: the tree the sandbox copy of bin/vgshell-system
# resolves every path and command in, the world's system-root, and the
# copy's `prefix=` line rewritten to it, so the core's system-step probe
# reads the fakes and never the host's /sys and /dev. The world binds the
# tree's var/lib/vgshell at /var/lib/vgshell (gpu-fence.sh --vpn-state):
# a shell writing that fixed path and the prefixed copy reading it share
# one directory, with no symlink for vgshell-system's owned_dir to refuse.
# Its sys and dev link the fakes' sysfs and device trees, usr/bin links
# the coreutils the steps run and the udevadm, systemctl and gum
# stand-ins, and it holds the rules and record directories and a boot id.
# Prints `prefixed` once the copy names the tree, made on the first call
# and kept; else the first problem, `missing=<tool>` or
# `prefix-line-count=<n>`, and returns 1. The harness makes it before the
# first shell starts; a row that applies a step adds its own sudo and stat
# to usr/bin.
devices_system_root="$VGSHELL_WORLD_ROOT/system-root"
# A wake-capable USB root hub in the existing sysfs fake. Removing it leaves
# the baseline device world with no USB wake policy to apply.
devices_usb_wake() { # enabled|disabled|remove
  local device="$devices_sysfs_root/bus/usb/devices/usb99"
  if [[ $1 == remove ]]; then rm -rf -- "$device"; return; fi
  mkdir -p "$device/power"
  printf '09\n' >"$device/bDeviceClass"
  printf '%s\n' "$1" >"$device/power/wakeup"
}
# The fence binds this world's backing into the only fixed path writers
# use. The two canonical directories must name the same writable inode.
devices_system_root_owned() {
  local world="${VGSHELL_WORLD_ROOT:-}" state="$devices_system_root/var/lib/vgshell" live=/var/lib/vgshell
  [[ ${VGS_TEST_RUN:-} == 1 && -n $world && $devices_system_root == "$world/system-root" &&
    ${sandbox%/*} == "$world/tmp" && $sandbox == "$world/tmp"/vgshell-smoke.* &&
    -d $devices_system_root && -O $devices_system_root && -w $devices_system_root &&
    -d $state && -O $state && -w $state && -w $live && $state -ef $live &&
    $(realpath -e -- "$state") == "$state" && $(realpath -e -- "$live") == "$live" ]]
}
# devices_system_acquire: the world's system-root as the fence made it,
# for this harness alone. One world can hold several harness startups in
# turn (qml-smoke.sh --first-bar-runs, jarvis-selftest.sh --suite), and
# none may read a record or tool an earlier one left. The bound state
# directory and its parents stay, since the bind at /var/lib/vgshell names
# that directory; its entries and every other entry go. The harness calls
# it before devices_system_tree; the world removes the whole root later.
# Prints nothing; else `system-root=unowned path=<path>` and returns 1.
devices_system_acquire() {
  local state="$devices_system_root/var/lib/vgshell" dir keep entry
  if ! devices_system_root_owned; then
    echo "system-root=unowned path=$devices_system_root"
    return 1
  fi
  for dir in "$devices_system_root" "$devices_system_root/var" "$devices_system_root/var/lib" "$state"; do
    case "$dir" in
      "$devices_system_root") keep="$dir/var" ;;
      "$devices_system_root/var") keep="$dir/lib" ;;
      "$devices_system_root/var/lib") keep="$state" ;;
      *) keep="" ;;
    esac
    for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
      [[ -e $entry || -L $entry ]] || continue
      [[ $entry != "$keep" ]] || continue
      rm -rf -- "${entry:?}" || { echo "system-root=unowned path=$entry"; return 1; }
    done
  done
}
devices_system_tree() {
  local tool found bin="$devices_system_root/usr/bin"
  if grep -q -x -F -- "prefix=$devices_system_root" "$repo/bin/vgshell-system"; then echo prefixed; return 0; fi
  mkdir -p -- "$bin" "$devices_system_root/etc/udev/rules.d" "$devices_system_root/var/lib" "$devices_system_root/proc/sys/kernel/random"
  ln -sfn -- "$devices_sysfs_root" "$devices_system_root/sys"
  ln -sfn -- "$devices_dev_root" "$devices_system_root/dev"
  for tool in awk bash cat chmod env flock id install mkdir mv python3 readlink rm sed sha256sum sleep kill tee touch; do
    found="$(command -v "$tool")" || { echo "missing=$tool"; return 1; }
    ln -sfn -- "$found" "$bin/$tool"
  done
  for tool in udevadm systemctl gum; do ln -sfn -- "$shim/$tool" "$bin/$tool"; done
  printf '11111111-2222-3333-4444-555555555555\n' >"$devices_system_root/proc/sys/kernel/random/boot_id"
  python3 - "$repo/bin/vgshell-system" "$devices_system_root" <<'PY'
import sys
path, root = sys.argv[1:]
text = open(path).read()
if text.count("\nprefix=\n") != 1:
    print("prefix-line-count=%d" % text.count("\nprefix=\n")); sys.exit(1)
open(path, "w").write(text.replace("\nprefix=\n", "\nprefix=" + root + "\n"))
print("prefixed")
PY
}

# Rows that run system commands require the harness's already-prefixed copy.
devices_require_system_tree() {
  local world="${VGSHELL_WORLD_ROOT:-}" helper="$repo/bin/vgshell-system" prefix reading
  if [[ -z $world || ${VGS_TEST_RUN:-} != 1 || ${sandbox%/*} != "$world/tmp" ||
    $sandbox != "$world/tmp"/vgshell-smoke.* || $repo != "$sandbox/repo" ||
    $devices_system_root != "$world/system-root" || ! -d $devices_system_root ||
    ! -O $devices_system_root || ! -f $helper || ! -x $helper || ! -O $helper ]] ||
    [[ $(realpath -e -- "$devices_system_root") != "$devices_system_root" ||
       $(realpath -e -- "$helper") != "$helper" ]] ||
    ! prefix="$(grep '^prefix=' -- "$helper")" || [[ $prefix != "prefix=$devices_system_root" ]] ||
    ! reading="$(devices_system_tree)" || [[ $reading != prefixed ]]; then
    row_class=operation fail "system-fixture: private system command unavailable path=$helper"
    return 1
  fi
}

# Keep only each row's named fixture entries. cp -a preserves links themselves
# and their targets, bytes and modes. Missing entries take no snapshot slot.
device_fixture_path() { # PATH
  local path="$1" parent="${1%/*}" root
  case "$path" in
    "$sandbox/"*) root="$sandbox" ;;
    "$devices_system_root/var"|"$devices_system_root/var/lib"|"$devices_system_root/var/lib/vgshell") return 1 ;;
    "$devices_system_root/"*) devices_system_root_owned || return; root="$devices_system_root" ;;
    *) return 1 ;;
  esac
  [[ ${path##*/} != . && ${path##*/} != .. && -n ${path##*/} &&
    $(realpath -m -- "$parent") == "$parent" ]] || return 1
  # realpath -m can leave a dangling or cyclic symlink unresolved. Check
  # the parent chain without dereferencing the entry being snapshotted.
  while [[ $parent != "$root" ]]; do
    [[ ! -L $parent ]] || return 1
    parent="${parent%/*}"
  done
  [[ ! -L $root ]]
}

device_fixture_keep() { # BACKUP PATH...
  local backup="$1" path i=0
  shift
  [[ $backup == "$sandbox/"* && -d $backup && ! -L $backup ]] && device_fixture_path "$backup" || return 1
  for path; do
    device_fixture_path "$path" || { fail "fixture snapshot: path=$path is not an owned fixture entry"; return 1; }
    if [[ -e $path || -L $path ]]; then
      cp -a -- "$path" "$backup/$i" || return
    else
      : >"$backup/$i.absent" || return
    fi
    i=$((i + 1))
  done
}

device_fixture_restore() { # BACKUP PATH...
  local backup="$1" path i=0 status=0
  shift
  [[ $backup == "$sandbox/"* && -d $backup && ! -L $backup ]] && device_fixture_path "$backup" || return 1
  for path; do
    if ! device_fixture_path "$path" ||
      [[ ! -e $backup/$i && ! -L $backup/$i && ! -f $backup/$i.absent ]] ||
      ! rm -rf -- "$path" ||
      { [[ ! -f $backup/$i.absent ]] && ! cp -a -- "$backup/$i" "$path"; }; then
      fail "fixture restore: path=$path could not be restored"
      status=1
    fi
    i=$((i + 1))
  done
  return "$status"
}

# stat sees user-owned files as root-owned for the system-step fixtures,
# as they read inside the stand-in sudo's unshare -r.
devices_system_stat() {
  local system_root="$devices_system_root" system_bin="$devices_system_root/usr/bin" stage tool uid
  tool="$(command -v stat)" && uid="$(id -u)" || return
  stage="$(mktemp -- "$system_bin/.stat.XXXXXX")" || return
  if printf '#!/bin/sh\nfor last; do :; done\nif [ "$1 $2" = "-c %%u %%a" ]; then\n case %q in "$last"/*) echo "0 755"; exit 0 ;; esac\n [ "$last" = / ] && { echo "0 755"; exit 0; }\nfi\nout="$(%q "$@")" || exit $?\nprintf "%%s\\n" "$out" | sed "s/^%s /0 /"\n' \
      "$system_root/" "$tool" "$uid" >"$stage" && chmod 755 "$stage" && mv -T -- "$stage" "$system_bin/stat"; then
    return 0
  fi
  rm -f -- "$stage"
  return 1
}

# devices_vpn_kill_tree needed|ready|remove: the vpn-kill-switch step's world in
# the fakes' tree (devices_system_tree), never the host's. `needed` puts an
# nft there, which the probe only looks up and nothing runs, so the step
# reads needed and its row offers Set up. `ready` adds what apply leaves:
# the seven files at their destinations, the user's state directory, the
# cache directory, which a stat stand-in reports root's, as rows/system-
# steps.sh's does, and the three units enabled through the systemctl
# stand-in. `remove` takes all of it away, the state file included.
devices_vpn_kill_root="$devices_system_root/var/lib/vgshell"
devices_vpn_kill_tree() { # needed|ready|remove
  local bin="$devices_system_root/usr/bin" units="$devices_system_root/etc/systemd/system" unit
  rm -rf -- "${devices_vpn_kill_root:?}/vpn" "${devices_vpn_kill_root:?}/kill-switch" "${devices_system_root:?}/usr/local/bin/vgs-kill-switch" \
    "${units:?}/vgs-kill-switch.service" "${units:?}/vgs-kill-switch.path" "${units:?}/vgs-kill-switch-status.socket" \
    "${units:?}/vgs-kill-switch-status@.service" "${units:?}/vgs-kill-switch-recover.timer" \
    "${units:?}/vgs-kill-switch-recover.service" "${bin:?}/nft" "${bin:?}/stat"
  for unit in vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch.service; do
    device_reply systemctl 1 "" is-enabled --quiet "$unit"
  done
  [[ $1 != remove ]] || { device_reply_clear vgs-kill-switch; return 0; }
  printf '#!/bin/sh\nexit 1\n' >"$bin/nft"
  chmod 755 "$bin/nft"
  [[ $1 == ready ]] || return 0
  mkdir -p -- "$devices_system_root/usr/local/bin" "$units" "$devices_vpn_kill_root/vpn" "$devices_vpn_kill_root/kill-switch"
  cp -- "$repo/config/system/kill-switch/vgs-kill-switch" "$devices_system_root/usr/local/bin/vgs-kill-switch"
  for unit in vgs-kill-switch.service vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch-status@.service \
    vgs-kill-switch-recover.timer vgs-kill-switch-recover.service; do
    cp -- "$repo/config/system/kill-switch/$unit" "$units/$unit"
  done
  printf '#!/bin/sh\nfor last; do :; done\nif [ "$1 $2" = "-c %%u %%a" ] && [ "$last" = %q ]; then echo "0 700"; exit 0; fi\nexec %q "$@"\n' \
    "$devices_vpn_kill_root/kill-switch" "$(command -v stat)" >"$bin/stat"
  chmod 755 "$bin/stat"
  for unit in vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch.service; do
    device_reply systemctl 0 "" is-enabled --quiet "$unit"
  done
}
# hid_fake_call DEVICE IOCTL HEX: one request to the HID fake, as the
# brightness helper sends it, and the reply as one JSON line.
hid_fake_call() { # DEVICE IOCTL HEX
  python3 - "$devices_hid_socket" "$1" "$2" "$3" <<'PY'
import json, socket, sys
path, device, request, data = sys.argv[1], sys.argv[2], int(sys.argv[3], 0), sys.argv[4]
with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
    s.connect(path)
    s.sendall((json.dumps({"device": device, "request": request, "data": data}) + "\n").encode())
    print(s.makefile().readline().strip())
PY
}
