# vgs.screen-mirroring over loopback and private stand-ins. No discovery,
# capture, TV or audio device is real. A held lock belongs to one helper
# generation, so the row reads release without looking up or signalling a PID.
# Pending and ready Cast sessions meet the same stop paths. The controls
# let a late casting reply through and skip the lock stop. A synthetic PIN
# goes through the nested seat and stdin only. State polls use 200 ms steps.
# The menu block holds a 16:10 mode, where Mirror offers Fill, so that its
# absence under Extend is a reading. It turns Capture on and off under the
# open menu, since Extend needs the picker that Capture offers.
# UxPlay's private stand-in holds a lock through its exit. Only the menu
# draws its synthetic code. The reader checks visibility, never the text.
# loads: scripts/smoke/fixtures/mirroring.py -- a fixture a harness function the row calls starts or reads
# loads: scripts/smoke/fixtures/devices/network.py -- a fixture a harness function the row calls starts or reads
# loads: shell/plugins/vgs.screen-mirroring/Service.qml bin/vgshell-share-picker -- a load past a process the row runs, or a copy
# loads: shell/Hosts/SummonPopup.qml shell/Hosts/SummonHost.qml shell/Hosts/PaneHost.qml -- a startup file the row observes
set -euo pipefail
devices_ready screen-mirroring || return 0
source "$source_repo/scripts/smoke/fixtures/screen-mirroring/setup.sh"
local sm_saved="$sandbox/mirror-shell.json" sm_config="$home/.config/vgshell/shell.json"
local sm_credentials="$home/.local/state/vgshell/screen-mirroring/credentials.json"
local sm_pid="" sm_control="" sm_before="$devices_dir/replies/systemctl.json"
local sm_stream=false sm_wifi=false
if [[ -e $sm_credentials || -L $sm_credentials ]]; then
  fail "The pairing fixture needs a fresh store"
  return 1
fi
cp -- "$sm_config" "$sm_saved"
if [[ -f $sm_before ]]; then cp -- "$sm_before" "$sandbox/mirror-systemctl.json"; fi
local sm_output sm_base sm_held=false
sm_output="$(first_name)"
sm_base="$(mode_scale_of "$sm_output")"
sm_release() {
  [[ $sm_held == true ]] || return 0
  release_mode "The output returns to its own mode" "$sm_output" "${sm_base% scale=*}" "${sm_base##*scale=}"
  sm_held=false
}
sm_restore() {
  sm_release
  if [[ $sm_wifi == true ]]; then
    sm_receiver_network down || return
    sm_wifi=false
  fi
  if [[ $sm_stream == true ]]; then
    "${shell_env[@]}" pw-cli destroy vgs-smoke-mirror || return
    sm_stream=false
  fi
  if [[ -n $sm_control ]]; then
    stop_shell || return
    start_shell "$repo" "$sandbox/mirror-restored.log" || return
    sm_control=""
  fi
  ipc smoke sessionUnlock >/dev/null || :
  ipc vgs.bar invoke reveal '' >/dev/null || :
  ipc shell hide panel "$sm_id" >/dev/null || :
  ipc shell hide window vgs.system >/dev/null || :
  ipc shell setPluginEnabled vgs.notifications false >/dev/null || :
  ipc shell setPluginEnabled vgs.capture false >/dev/null || :
  ipc shell setPluginEnabled "$sm_id" false >/dev/null || :
  sm_cleanup || return
  if [[ -f $sm_credentials ]]; then rm -- "$sm_credentials" || return; fi
  if [[ -f $sandbox/mirror-systemctl.json ]]; then
    cp -- "$sandbox/mirror-systemctl.json" "$sm_before" || return
  fi
  cp -- "$sm_saved" "$sm_config.next" && mv -T -- "$sm_config.next" "$sm_config" || return
  ipc shell reloadConfig >/dev/null || return
  expect_poll "The original plugin settings are restored" true ipc smoke configSettled
}
smoke_row_abandon=(sm_restore)
sm_setup "$source_repo" || return 1

# The service is blocked before the first discovery. Both directions must
# explain the same check without offering to turn on a masked service.
sm_avahi_value() {
  ipc smoke statusValues "$sm_id" | py_reply 'import json,sys; print((json.load(sys.stdin).get("discovery") or {}).get(sys.argv[1],"absent"))' "$1"
}
sm_blocked_discovery() {
  local hint="$3"
  device_reply systemctl "$1" "$2" show --property=LoadState --value avahi-daemon.service || return 1
  rescan "The private Avahi reading changes" --allow-plain-ok
  expect_poll "The service reports the blocked check" "$hint" sm_avahi_value hint
  expect "The blocked menu opens" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The sender explains the blocked check" true ipc smoke readMatchingDescendant panel "$sm_id" Callout text "$hint" visible
  expect_poll "The receiver explains the same check" "\"$hint\"" ipc smoke readMatchingDescendant panel "$sm_id" Field objectName airplay-receiver-field hint
  expect "The blocked service starts no helper" false sm_read service helperRunning
  expect "The receiver switch is disabled" false ipc smoke readMatchingDescendant panel "$sm_id" Switch objectName airplay-receiver enabled
  expect "The blocked menu closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The blocked menu is gone" absent sm_read panel optionsOpen
}
device_reply systemctl 3 "" is-active --quiet avahi-daemon.service
sm_blocked_discovery 0 masked "The service that finds TVs (Avahi) is blocked. Use an HDMI cable instead." || return 1
sm_blocked_discovery 1 "" "VGS could not check the service that finds TVs (Avahi). Open Settings again to retry the check." || return 1
device_reply systemctl 0 "" is-active --quiet avahi-daemon.service
rescan "The private Avahi service is available again" --allow-plain-ok
expect_poll "Avahi is ready before discovery" Ready sm_avahi_value text

sm_status() {
  ipc smoke statusValues "$sm_id" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["mirror"][sys.argv[1]]))' "$1"
}
sm_helper() {
  local outcome=0
  [[ -f $sm_dir/$1 ]] || { echo missing; return; }
  flock -n -E 75 "$sm_dir/$1" true || outcome=$?
  case $outcome in
    0) echo ended ;;
    75) echo running ;;
    *) return 1 ;;
  esac
}
sm_close() {
  expect "The panel closes" ok ipc shell hide panel "$sm_id"
  expect_poll "The panel is gone" absent sm_read panel optionsOpen
}
sm_idle() {
  expect_poll "The session ends" '"idle"' sm_status phase
  expect_poll "The helper has left" false sm_read service helperRunning
  expect_poll "The stand-in releases its lifetime lock" ended sm_helper "$1"
}
sm_cast_profile() {
  py_reply 'import json,sys; d=json.load(sys.stdin); print(d["delay"],d["audio"])' <"$sm_dir/cast-start"
}
sm_discovery() {
  tail -n 3 -- "$sm_dir/discovery" | paste -sd ' ' -
}
sm_start() {
  sm_open
  rm -f -- "$sm_dir/cast-start"
  if [[ $1 == connecting ]]; then touch "$sm_dir/picker"; fi
  expect "The dual TV chooses Cast" true sm_action choose chromecast:abc
  expect_poll "Cast receives the start command" ready sm_file cast-start
  expect_poll "The selected session reaches $1" "\"$1\"" sm_status phase
  expect_poll "Cast reserves the TV before stopping discovery" "on start off" sm_discovery
  expect_poll "The Cast stand-in holds its lock" running sm_helper cast-helper
  sm_close
  expect "Closing the panel keeps the session" "\"$1\"" sm_status phase
  rm -f -- "$sm_dir/picker"
}

sm_set() { # KEY JSON
  user_config_write python3 - "$sm_config" "$1" "$2" <<'PY'
import json,sys
config = json.load(open(sys.argv[1]))
row = next(r for r in config["plugins"] if r["id"] == "vgs.screen-mirroring")
row[sys.argv[2]] = json.loads(sys.argv[3])
print(json.dumps(config))
PY
  expect "The saved $1 setting is reloaded" ok ipc shell reloadConfig
  expect_poll "The settings reload settles" true ipc smoke configSettled
}
sm_control() { # OBJECT_NAME
  ipc smoke readMatchingDescendant panel "$sm_id" Select objectName "$1" currentIndex
}
sm_choose() { # FIELD CURRENT_TEXT KEY
  ipc smoke revealText panel "$sm_id" Field "$1" >/dev/null || return
  click_scoped_in vgs:panel panel "$sm_id" Field "$1" Select "$2" || return
  expect_poll "The $1 list opens" true ipc smoke scopedItemRead panel "$sm_id" Field "$1" Select listOpen || return
  type_keys -k "$3" -k Return
}
# The two choices the menu draws, not the saved values.
sm_menu() {
  local mode best
  mode="$(sm_control mirror-mode)" || return
  best="$(sm_control mirror-bestFor)" || return
  case "$mode $best" in
    "0 0") echo "Mirror Film" ;;
    "0 1") echo "Mirror Work" ;;
    "1 0") echo "Extend Film" ;;
    "1 1") echo "Extend Work" ;;
    *) echo "mode=$mode best=$best" ;;
  esac
}

leak_plugin_setup vgs.capture false || return 1
hold_mode "The menu opens on a 16:10 output" "$sm_output" 1600x1000 1
[[ ${mode_hold[1]:-} == "1600x1000 scale=1" ]] || return 1
sm_held=true
# The unanchored IPC path also proves the layer, independent of the popup
# anchored to the bar. The service's search must end with the last view.
expect "The panel opens over IPC" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
expect_poll "The panel maps a surface" 1 layer_count vgs:panel
expect_poll "The panel has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
expect_poll "Discovery starts with the panel" running sm_helper cast-helper
expect "The panel starts with Options closed" false sm_read panel optionsOpen
sm_action toggleOptions >/dev/null
expect_poll "Options opens" true sm_read panel optionsOpen
sm_choices() {
  py_reply 'import json,sys
row=next((p for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.screen-mirroring"),{})
print(row.get("mode"),row.get("bestFor"),row.get("extendBestFor"),row.get("sound"))' <"$sm_config"
}
expect_poll "Mirror starts with Film" "Mirror Film" sm_menu
expect_poll "Mirror offers Fill on this output" true sm_read panel fillVisible
expect_poll "Mirror can use both TVs" '[["Living Room TV", true], ["Hotel Roku", true]]' sm_tvs
sm_choose Mode Mirror End
expect_poll "Extend starts with its own Work" "Extend Work" sm_menu
expect "Extend offers no Fill" false sm_read panel fillVisible
expect_poll "Extend locks both TVs while Capture is off" '[["Living Room TV", false], ["Hotel Roku", false]]' sm_tvs
sm_capture_on
expect_poll "Capture opens the Google Cast TV in the open menu" '[["Living Room TV", true], ["Hotel Roku", false]]' sm_tvs
# The menu stays open under Capture's tools notice.
sm_tools_notices || { fail "Capture's notice was not answered"; return 1; }
expect "Capture turns off again" ok ipc shell setPluginEnabled vgs.capture false
expect_poll "Capture gives the picker back" released sm_capture_picker
expect_poll "The Google Cast TV locks again" '[["Living Room TV", false], ["Hotel Roku", false]]' sm_tvs
sm_choose "Best for" Work Home
expect_poll "Extend takes Film" "Extend Film" sm_menu
sm_choose Mode Extend Home
expect_poll "Mirror still has its own Film" "Mirror Film" sm_menu
sm_choose "Best for" Film End
sm_choose Sound "On the TV" End
expect_poll "The menu saves each choice, and Extend keeps Film" "mirror desktop film local" sm_choices
sm_close
expect_poll "The panel surface is gone" 0 layer_count vgs:panel
sm_idle cast-helper
sm_release
leak_plugin_setup vgs.system true
expect "System Settings opens the pane" ok ipc shell summon window vgs.system '{"pane":"vgs.screen-mirroring"}'
sm_pane_devices() {
  ipc smoke readDescendant window "$sm_id" MirrorBody devices | py_reply 'import json,sys; print(json.dumps([x["id"] for x in json.load(sys.stdin)]))'
}
expect_poll "The pane reads both TV rows" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' sm_pane_devices
expect "System Settings closes" ok ipc shell hide window vgs.system
sm_idle cast-helper

# Without cast-helper, Avahi must still merge the two advertisements on
# the Sony's address. The separate Roku keeps its AirPlay route.
mv -- "$shim/cast-helper" "$sm_dir/cast-hidden"
expect "The hidden helper has no host substitute" none shell_resolves cast-helper
rescan "The shell reads the missing Cast helper"
expect_poll "Discovery switches to Avahi" false sm_read service castAvailable
expect "The panel opens without Cast" ok ipc shell summon panel "$sm_id" '{}'
sm_avahi_routes() {
  sm_read panel devices | py_reply 'import json,sys
print(json.dumps(sorted([d["id"],d["protocol"]] for d in json.load(sys.stdin))))'
}
expect_poll "Avahi keeps the dual TV on Cast and the Roku on AirPlay" \
  '[["airplay:aa:bb:cc:dd:ee:ff", "airplay"], ["chromecast:abc", "chromecast"]]' sm_avahi_routes
sm_close
mv -- "$sm_dir/cast-hidden" "$shim/cast-helper"
rescan "The shell reads the restored Cast stand-in"
expect_poll "The Cast stand-in is available again" true sm_read service castAvailable

sm_open
expect "Reopening resets Options" false sm_read panel optionsOpen
touch "$sm_dir/closed"
expect "The closed port gets a preflight" true sm_action choose chromecast:abc
expect_poll "The closed port produces the unreachable state" '"unreachable"' sm_status problem
expect "Preflight refuses before the Cast command" waiting sm_file cast-start
rm -- "$sm_dir/closed"
sm_close
sm_idle cast-helper

sm_start mirroring
expect "Cast reads the selected screen and sound choices" "500 local" sm_cast_profile
expect "The widget shows an active mirror" true sm_read "$(bar_key)" sharing
open_toplevel "$sandbox/sm-film.log" smoke.mirror "Film"
local sm_window
sm_window="$(toplevel_address "$toplevel_pid")"
expect "The film covers the bar" ok hypr dispatch "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"set\", window = \"address:$sm_window\" })"
sm_fullscreen() {
  hypr -j clients | py_reply 'import json,sys; print(next(c["fullscreen"] for c in json.load(sys.stdin) if c["address"]==sys.argv[1]))' "$sm_window"
}
expect_poll "The film is fullscreen" 2 sm_fullscreen
expect "A fullscreen film keeps sharing" '"mirroring"' sm_status phase
close_toplevel "$toplevel_pid" "The film window exits"
expect "The user hides the widget" ok ipc shell setPluginPlaced "$sm_id" false
expect_poll "The active indicator returns to the bar" true sm_read service barPresented
expect "The user restores placement" ok ipc shell setPluginPlaced "$sm_id" true
expect "The shortcut route stops the session" ok ipc "$sm_id" invoke stop ''
sm_idle cast-helper

sm_lock() {
  expect "The nested session locks" ok ipc smoke sessionLockBare
  expect_poll "The service reads the lock" true sm_read service locked
  expect_poll "A lock ends an unknown share" '"idle"' sm_status phase
  expect "The nested session unlocks" ok ipc smoke sessionUnlock
  expect_poll "The service reads the unlock" false sm_read service locked
}
sm_late() {
  touch "$sm_dir/late" "$sm_dir/stuck"
  expect "Stop cancels selection" ok ipc "$sm_id" invoke stop ''
  expect_poll "The helper sent a late casting state" yes sm_late_sent
  expect "The late casting state cannot revive the session" '"stopping"' sm_status phase
  sm_idle cast-helper
  rm -- "$sm_dir/late" "$sm_dir/stuck" "$sm_dir/late-sent"
}
sm_late_sent() { [[ -f $sm_dir/late-sent ]] && echo yes || echo no; }

for sm_phase in connecting mirroring; do
  sm_start "$sm_phase"
  sm_lock
  sm_idle cast-helper
  sm_start "$sm_phase"
  expect "The whole bar hides" ok ipc vgs.bar invoke hide ''
  expect_poll "The bar withdraws its presentation" false sm_read service barPresented
  sm_idle cast-helper
  expect "The menu opens without the bar" ok ipc shell summon panel "$sm_id" '{}'
  expect_poll "The TVs appear without the bar" true sm_read service ready
  expect "Starting without an indicator is refused" false sm_action choose chromecast:abc
  expect "The refusal names the bar" '"bar"' sm_status problem
  sm_close
  expect "The bar returns" ok ipc vgs.bar invoke reveal ''
  expect_poll "The widget is presented again" true sm_read service barPresented
  sm_start "$sm_phase"
  expect "Disabling the plugin stops the session" ok ipc shell setPluginEnabled "$sm_id" false
  expect_poll "Disabling removes the service" False record_exists "$sm_id"
  expect_poll "Disabling withdraws the status" '{}' ipc smoke statusValues "$sm_id"
  expect_poll "Disabling releases the helper" ended sm_helper cast-helper
  expect "The plugin enables again" ok ipc shell setPluginEnabled "$sm_id" true
  expect_poll "The enabled plugin shows its widget" true sm_read service barPresented
  sm_start "$sm_phase"
  sm_set mode '"extend"'
  stop_shell
  expect_poll "Shell exit releases the helper" ended sm_helper cast-helper
  start_shell "$repo" "$sandbox/mirror-$sm_phase.log"
  expect_poll "The restarted shell presents the widget" true sm_read service barPresented
  expect "Restart leaves no mirror" false sm_read service helperRunning
  expect "The saved choices survive restart" "extend desktop film local" sm_choices
  expect "The menu opens after the restart" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The restarted menu has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "The restarted menu shows Extend and its own Best for" "Extend Film" sm_menu
  sm_choose Mode Extend Home
  expect_poll "The restarted menu keeps the Best for of Mirror" "Mirror Work" sm_menu
  expect_poll "The menu saves Mirror for the next start" "mirror desktop film local" sm_choices
  sm_close
  sm_idle cast-helper
done
sm_start connecting
sm_late

# Supply a synthetic PIN through wtype's stdin. The test checks only the
# stand-in's receipt, and passes the marker to the privacy reader via stdin.
sm_set fill true
sm_open
expect "The AirPlay TV accepts a start" true sm_action choose airplay:aa:bb:cc:dd:ee:ff
expect_poll "A fresh receiver asks for the code" '"code"' sm_status phase
expect_poll "The code field is drawn" drawn ipc smoke windowDrawn panel "$sm_id"
expect_poll "The panel receives keyboard input" true ipc smoke activeFocusIn panel "$sm_id"
sm_pin_received() { [[ -f $sm_dir/pin-accepted ]] && echo yes || echo no; }
local sm_pin
# Avoid matching an unrelated PID, port or timestamp already in the log.
sm_pin="$(python3 -c 'from pathlib import Path
import sys
seen=b" ".join(Path(p).read_bytes() for p in sys.argv[1:])
print(next(n for n in range(9000,10000) if str(n).encode() not in seen))' \
  "$instance_log" "$shell_log" "$sandbox/ipc.log")"
printf '%s' "$sm_pin" | type_keys -
expect_poll "The stand-in accepts four digits on stdin" yes sm_pin_received
expect_poll "The paired session is ready" '"mirroring"' sm_status phase
expect "AirPlay reports that Fill requires Cast" '"airplay"' sm_status fill
sm_fill_notice() {
  ipc smoke readDescendant panel "$sm_id" MirrorBody fillNotice | py_reply 'import json,sys; print(bool(json.load(sys.stdin)))'
}
expect "The active AirPlay panel shows the Fill notice" True sm_fill_notice
expect "The first connection pairs" first cat -- "$sm_dir/starts"
expect "Pairing is private" 600 stat -c %a -- "$sm_credentials"
sm_code_private() {
  local status
  status="$(ipc smoke statusValues "$sm_id")" || return
  # py_reply echoes the input on failure. This reader handles only bytes
  # and reports a verdict, including on unreadable logs.
  printf '%s\n%s' "$sm_pin" "$status" | python3 -c 'import pathlib,sys
marker=sys.stdin.buffer.readline().strip()
files=[pathlib.Path(p) for p in sys.argv[1:]]
try:
    print("private" if marker not in sys.stdin.buffer.read() and all(marker not in f.read_bytes() for f in files) else "leaked")
except OSError:
    print("unreadable")' \
    "$sm_credentials" "$instance_log" "$shell_log" "$sandbox/ipc.log"
}
expect "The synthetic marker is absent from status, logs and pairing" private sm_code_private
unset sm_pin
sm_close
sm_lock
sm_idle doubletake
touch "$sm_dir/lose"
sm_open
expect "The paired TV starts again" true sm_action choose airplay:aa:bb:cc:dd:ee:ff
expect_poll "A lost session schedules retries" '"reconnecting"' sm_status phase
expect_poll "Three attempts exhaust the retry budget" '"idle"' sm_status phase
expect "Initial pairing, a new session and three retries" 5 awk 'END {print NR}' "$sm_dir/starts"
rm -- "$sm_dir/retry-fails"
expect "A new session can reconnect" true sm_action choose airplay:aa:bb:cc:dd:ee:ff
expect_poll "The next loss schedules a retry" '"reconnecting"' sm_status phase
expect "Stop cancels the retry" ok ipc "$sm_id" invoke stop ''
sm_close
sm_idle doubletake
rm -- "$sm_dir/lose" "$sm_dir/retry-fails"
sm_set fill false

# The child identity comes from the stand-in's start record, while its lock
# is held. Match whole tokens, excluding longer numbers and identifiers.
sm_receiver_private() { # live|ended|plant
  local status
  status="$(ipc smoke statusValues "$sm_id")" || return
  printf '%s' "$status" | python3 -c 'import pathlib, re, sys
marker = re.compile(rb"(?<![A-Za-z0-9])0421(?![A-Za-z0-9])")
try:
    status = sys.stdin.buffer.read()
    root, state, *files = map(pathlib.Path, sys.argv[2:])
    if sys.argv[1] == "live":
        pid = int((root / "receiver-start").read_text())
        files.append(pathlib.Path(f"/proc/{pid}/cmdline"))
    if sys.argv[1] == "plant":
        status += b" 0421"
    files.extend(p for p in state.iterdir() if p.is_file())
    leaked = b"02:10:20:30:40:50" in status or marker.search(status) or any(marker.search(p.read_bytes()) for p in files)
    print("leaked" if leaked else "private" if b"\"receiver\"" in status else "unreadable")
except (ValueError, OSError):
    print("unreadable")' "$1" "$sm_dir" "$home/.local/state/vgshell/screen-mirroring" "$sm_config" \
    "$sm_dir/receiver-args" "$instance_log" "$shell_log" "$sandbox/ipc.log"
}
sm_receiver_start() {
  expect "The receiver menu opens" ok ipc shell summon panel "$sm_id" '{"zone":"right"}'
  expect_poll "The receiver menu is drawn" drawn ipc smoke windowDrawn panel "$sm_id"
  expect_poll "The receiver's switch starts off" false sm_receiver_switch
  expect_poll "The network and tools permit receiving" true sm_receiver_ready
  expect_poll "The TV list settles above the switch" '["chromecast:abc", "airplay:aa:bb:cc:dd:ee:ff"]' sm_read_devices
  rm -f -- "$sm_dir/receiver-stop" "$sm_dir/receiver-start"
  sm_receiver_click || { fail "The receiver's switch did not take the click"; return 1; }
}
sm_receiver_open() {
  sm_receiver_start || return
  expect_poll "The receiver is on" on sm_receiver_phase
  expect_poll "The switch shows AirPlay on" true sm_receiver_switch
  expect_poll "The private UxPlay holds its lock" running sm_helper receiver-lock
}
sm_receiver_busy() {
  expect "A second start is refused" busy ipc smoke invokeInstanceArgs service "$sm_id" setReceiver '{"args":[true]}'
}
sm_receiver_pair() {
  touch -- "$sm_dir/receiver-pin" || return
  expect_poll "A pairing request opens the receiver menu" drawn ipc smoke windowDrawn panel "$sm_id"
}
sm_receiver_lost() {
  sm_receiver_network down || return
  expect_poll "The lost network ends AirPlay" ended sm_receiver_phase
}
sm_receiver_end() {
  expect_poll "The private UxPlay releases its lock" ended sm_helper receiver-lock
  expect_poll "The receiver dot is gone" '""' ipc smoke readDescendant "$(bar_key)" "$sm_id" BarItem stateDot
}
sm_receiver_ack() { [[ -f $sm_dir/receiver-stop ]] && echo yes || echo no; }
sm_receiver_tvs() {
  expect_poll "Only the two remote TVs appear, including the same name" \
    '[["Living Room TV", true], ["Hotel Roku", true]]' sm_tvs
}

sm_receiver_network up || return
sm_wifi=true
expect_poll "The receiver starts off" off sm_receiver_phase
expect "The receiver has no idle process" missing sm_helper receiver-lock
touch -- "$sm_dir/receiver-bind-fail"
sm_receiver_start
expect_poll "The bind failure ends the receiver" ended sm_receiver_phase
expect_poll "The failed listener leaves the switch off" false sm_receiver_switch
sm_receiver_end
rm -- "$sm_dir/receiver-bind-fail"
sm_close
sm_idle cast-helper
sm_receiver_open
sm_receiver_busy
expect_poll "The bar draws the receiver dot" '"success"' ipc smoke readDescendant "$(bar_key)" "$sm_id" BarItem stateDot
sm_close
sm_idle cast-helper
expect "Closing the menu leaves the receiver on" on sm_receiver_phase
touch -- "$sm_dir/receiver-only"
expect "The menu reopens with only the local advertisement" ok ipc shell summon panel "$sm_id" '{}'
expect_poll "Cast discovery starts" true sm_read service discovering
expect_poll "The menu has drawn" drawn ipc smoke windowDrawn panel "$sm_id"
expect "The local receiver is no TV" '[]' sm_tvs
sm_close
sm_idle cast-helper
rm -- "$sm_dir/receiver-only"
sm_receiver_pair
expect_poll "The code is visible only in the menu" true sm_receiver_code
sm_receiver_tvs
expect "Only the menu receives the pairing code" private sm_receiver_private live
expect "The privacy reader rejects a planted code" leaked sm_receiver_private plant
touch -- "$sm_dir/receiver-clear"
expect_poll "Registration clears the code" false sm_receiver_code
expect "Registration leaves AirPlay on" on sm_receiver_phase
sm_action toggleOptions >/dev/null
touch -- "$sm_dir/receiver-pin"
expect_poll "A new request appears in the open menu" true sm_receiver_code
expect "The open menu keeps its options" true sm_read panel optionsOpen
sm_action toggleOptions >/dev/null
sm_receiver_click || { fail "The switch did not take the stop click"; return 1; }
expect_poll "The switch turns the receiver off" off sm_receiver_phase
expect_poll "The switch clears the code" false sm_receiver_code
sm_receiver_end
expect "UxPlay acknowledged the stop" yes sm_receiver_ack
sm_close
sm_idle cast-helper

sm_receiver_open
sm_receiver_lost
sm_receiver_end
expect_poll "The switch is off after network loss" false sm_receiver_switch
sm_receiver_network up || return
expect_poll "The network comes back" true sm_receiver_ready
expect "AirPlay stays off when the network returns" ended sm_receiver_phase
sm_close
sm_idle cast-helper
sm_receiver_open
touch -- "$sm_dir/receiver-pin"
expect_poll "A request reaches the receiver before a crash" true sm_receiver_code
touch -- "$sm_dir/receiver-crash"
expect_poll "An unexpected exit ends AirPlay" ended sm_receiver_phase
expect_poll "An unexpected exit clears the code" false sm_receiver_code
sm_receiver_end
expect "The crash leaves no code in status, files or logs" private sm_receiver_private ended
sm_close
sm_idle cast-helper

sm_receiver_open
sm_close
expect "Disabling the plugin ends AirPlay" ok ipc shell setPluginEnabled "$sm_id" false
expect_poll "Disabling releases UxPlay" ended sm_helper receiver-lock
expect "The plugin enables again" ok ipc shell setPluginEnabled "$sm_id" true
expect_poll "Re-enabling leaves AirPlay off" off sm_receiver_phase
sm_receiver_open
sm_close
stop_shell
expect_poll "Shell exit releases UxPlay" ended sm_helper receiver-lock
start_shell "$repo" "$sandbox/mirror-receiver-restart.log"
expect_poll "A new shell starts with AirPlay off" off sm_receiver_phase
expect "A new shell has no live receiver" ended sm_helper receiver-lock

# Exercise the same readings on one disposable copy, with a separate fault
# for each assertion. The final two faults concern the sender's stop rule.
sm_control=mirror-control
copy_tree "$sm_control"
python3 - "$sandbox/tree-$sm_control/shell/plugins/$sm_id/Service.qml" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
source = path.read_text()
for old, new in [
    ('if (airplay.running) return "busy";', 'if (airplay.running) return "accepted";'),
    ('if (!panelOpen) shell.surfaces.summon("panel", "{}");',
     'if (panelOpen) shell.surfaces.summon("panel", "{}");'),
    ('if (receiverBlock !== "") stopReceiver(false)', 'if (receiverBlock === "tools") stopReceiver(false)'),
    ('Logic.remoteDevices(discovered, airplay.localId)', 'discovered'),
    ('Logic.survivesLock(phase, castSource?.type)', 'Logic.survivesLock(phase, "screen")'),
    ('if (finder.closing || phase === "stopping") return;',
     'if (phase === "stopping" && line.includes(\'"casting"\')) phase = "mirroring";\n        ' +
     'if (finder.closing || phase === "stopping") return;')
]:
    assert source.count(old) == 1
    source = source.replace(old, new)
path.write_text(source)
PY
stop_shell
start_shell "$sandbox/tree-$sm_control" "$sandbox/mirror-control.log"
expect_poll "The control widget is presented" true sm_read service barPresented
sm_control_check() {
  local log="$sandbox/mirror-$1.log"
  (failures=0
   "$1" >"$log"
   echo "$failures") >"$log.count"
  control_output "$log"
  expect "The control fails exactly once" 1 cat -- "$log.count"
  expect "The control fails at the expected assertion" 1 grep -cF "FAIL  $2" "$log"
}
sm_receiver_open
sm_control_check sm_receiver_busy "A second start is refused"
sm_close
sm_control_check sm_receiver_pair "A pairing request opens the receiver menu"
expect "The control menu opens manually" ok ipc shell summon panel "$sm_id" '{}'
expect_poll "The control menu shows the code" true sm_receiver_code
sm_control_check sm_receiver_tvs "Only the two remote TVs appear"
sm_control_check sm_receiver_lost "The lost network ends AirPlay"
expect "Closing the control plugin releases UxPlay" ok ipc shell setPluginEnabled "$sm_id" false
expect_poll "The control receiver releases its lock" ended sm_helper receiver-lock
expect "The control plugin enables again" ok ipc shell setPluginEnabled "$sm_id" true
expect_poll "The control widget is back" true sm_read service barPresented
sm_wifi=false
sm_start connecting
sm_control_check sm_late "The late casting state cannot revive"
sm_start mirroring
sm_control_check sm_lock "A lock ends an unknown share"
expect "The control mirror stops" ok ipc "$sm_id" invoke stop ''
sm_idle cast-helper
stop_shell
start_shell "$repo" "$sandbox/mirror-real.log"
sm_control=""

# The private graph's adapter has no device or media data. The properties
# match xdph's video source (bin/vgshell-share-picker). devices.sh uses
# the same null adapter and object.linger for its private Bluetooth sink.
sm_note() {
  "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify \
    smoke-mirror 0 "" "$1" "" '[]' "{'urgency': <byte 2>}" 0 >/dev/null
}
sm_toast() {
  ipc smoke modelRows vgs.notifications rows summary,leaving | py_reply 'import json,sys
print(any(s==sys.argv[1] and not leaving for s,leaving in json.load(sys.stdin)))' "$1"
}
sm_shared() { ipc smoke readInstance service vgs.notifications screenShared; }
leak_plugin_setup vgs.notifications true
expect_poll "The Notifications service is built" True record_exists vgs.notifications
expect_poll "No share is present yet" false sm_shared
sm_note "Shown before sharing"
expect_poll "A critical toast is on screen" True sm_toast "Shown before sharing"
"${shell_env[@]}" pw-cli create-node adapter '{
  factory.name = support.null-audio-sink
  node.name = vgs-smoke-mirror
  media.name = xdph-streaming-smoke
  media.class = Video/Source
  object.linger = true
}' >/dev/null
sm_stream=true
expect_poll "Notifications sees the private source" true sm_shared
expect_poll "Sharing hides the shown toast" False sm_toast "Shown before sharing"
sm_note "While sharing"
expect_poll "The new critical toast stays off screen" False sm_toast "While sharing"
expect_poll "Sharing leaves no toast layer" 0 layer_count vgs:layer
stop_shell
start_shell "$repo" "$sandbox/mirror-toasts.log"
expect_poll "The new service sees the same share" true sm_shared
expect_poll "Restored toasts stay hidden" 0 ipc smoke readInstance service vgs.notifications shownCount
"${shell_env[@]}" pw-cli destroy vgs-smoke-mirror >/dev/null
sm_stream=false
expect_poll "Notifications sees the end of sharing" false sm_shared
sm_note "After sharing"
expect_poll "The next new toast shows" True sm_toast "After sharing"
expect "The old notifications stay in the inbox" False sm_toast "While sharing"

sm_restore
smoke_row_abandon=()
