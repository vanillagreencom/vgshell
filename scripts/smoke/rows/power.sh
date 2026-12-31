# vgs.power over the sandbox's device fakes: python-dbusmock's upower
# template and upower_power_profiles_daemon template run on the sandbox
# system bus. The row starts the UPower mock before it restarts the shell,
# because Quickshell's UPower singleton connects once when first read. The
# smoke set disables vgs.power, so the row starts the mocks and then
# enables the plugin for the first time in this shell. The row drives the
# mocks through their D-Bus interfaces with shell_env, so no call reaches
# the host's UPower, power-profiles-daemon, battery, charger or system
# bus. The power profile service's D-Bus name satisfies the requirement
# probe.
# Charge-limit probes enumerate a HID battery before the actual system
# battery, with a second threshold trap on DisplayDevice. The system
# battery's method applies, succeeds without changing state or refuses;
# status and the drawn switch must follow readback, external signals and
# a service restart. Unsupported and absent system batteries hide it.
#
# Two stand-ins record the argv the shell runs. notify-send records each
# notice the core's `notify` capability sends for the plugin. gdbus
# records each run of the service and hands it to the real gdbus with the
# sandbox system bus as its address, whatever the argv names. It is also
# the row's barrier on a profile write, a Properties.Set run: armed by
# power_hold_next_set, it holds the next write until power_release_set,
# reading the release file 0.05 s apart; armed by the refuse file, it ends
# the next write with exit 1 and the daemon never sees it. The row's own
# gdbus calls come from the host path and never pass through it.
#
# The bus variable: every sandbox shell runs with DBUS_SYSTEM_BUS_ADDRESS
# set, and the row never starts one without it, since Quickshell's UPower
# singleton would then read the host's bus. The check is therefore on the
# argv: the service's runs name `--system` and no address, so they are the
# same runs with the variable unset. The control restores the test of the
# variable against "" on a name no sandbox shell sets, which is what the
# shell read on a machine with the variable unset; its runs name
# `--address`, and the stand-in still lands them on the sandbox bus.
#
# Rows: before the mocks start, the requirement for
# org.freedesktop.UPower.PowerProfiles reads missing and the first enable
# raises no notice, since the service is optional; after the mocks own that
# name, the requirement reads present. The first real
# enable sees a discharging battery and a power-saver profile without
# applying the remembered battery profile; the widget draws the 51 % text
# and a non-charging icon and, with the battery, no profile icon; with a
# charging display battery, it draws the charging icon; one discharge sends one low and one critical
# alert through `notify`, each with its icon and tone, no repeats below the same
# thresholds; the panel draws the battery level, state and time left in
# one Field, lists the profiles the daemon offers as icon tiles with the
# active one marked, and follows the daemon to a shorter list; keyboard
# selection in the panel chooses Performance and writes the current source setting;
# Power's section in System Settings draws the idle timeline of two stage
# owner fixtures built at run time, acme.power-dim and acme.power-away,
# one row per stage of the core's record in its order with its default
# time and a page reference to the field that sets it, which a real click
# opens in Settings at that field, save the lock, whose row is the lock
# owner's Lock after editor with the screensaver's time offered as
# Immediately; it warns once the lock is set below the screensaver and no
# other row does; Immediately picked by keys stores the screensaver's time
# in the lock owner's row, which the owner's page and Screensaver's
# reference row read, a write through Screensaver's row reaches the
# timeline, a later screensaver time moves only the offer, a field drawn
# before its owner's manifest changed is refused as stale, and an owner
# turned off keeps the row locked with its write refused; with the
# fixtures gone and the shipped lock on, a custom time and Never picked
# by keys in each of the lock's three editors, the timeline row, Lock's
# own page and Screensaver's Lock after row, read the same on the other
# two and in the saved file, and a value past the lock's maximum and a
# write the read-only file refuses, through the pane's and the Settings
# page's routes, each draw the shared error under the row and change no
# saved byte or plugin setting; the section
# draws Power's display field and four battery fields with the profiles
# service, and no install offer for it; a click on an On battery segment
# and Down and Return in Low battery alert's list store the value picked
# and the control marks it; a
# plug change applies the remembered charger profile; with a battery a
# click on barProfile's Settings switch shows the
# widget's profile item beside the battery with no restart, and a second
# click hides it; removing the display
# battery hides the widget's battery part again; Power's Settings tab draws
# its four battery fields and barProfile's field with a battery,
# none of them with no battery and all four again once the display battery is back; with a battery and no
# profiles service the section and the Settings tab draw the two alert
# fields alone, and no barProfile field; once a scan misses the service the section offers its
# install, whose press raises the requirement notice for it; all four show
# once a profiles service starts; with no
# battery a bar pick
# sets the profile and remembers no setting, a source change keeps that
# pick, and with a battery a pick remembers the current source's; a
# profile service that starts after the plugin is read; and so is one a
# scan finds while the watch reports nothing, as after a package install;
# with no wired device the service publishes ethernet absent and neither
# the section nor the Settings tab draws Wake on LAN; with the mock's wired
# devices it draws in both and writes nothing until a click on its switch,
# which writes magic only to a wired connection the nmcli stand-in reads
# another value from, never the Wi-Fi one; a write the stand-in refuses
# shows under the switch in both views until a later pass succeeds; a second click
# writes none to each wired connection; and the field hides again once
# NetworkManager no longer manages the devices. Two orders of a profile write
# are held with the barrier: a profile asked for while a write runs is
# written next, and after a write the daemon refuses the mark returns to
# the daemon's profile. Controls build fixture
# copies at run time: acme.power-relatch sends low twice in one discharge
# and sends its notices without an icon or tone, acme.power-nocharge draws no
# charging icon while the service publishes charging, acme.power-order
# drops a profile asked for while a write runs and starts no read after a
# refused write, acme.power-busenv is the address control above, and
# acme.power-once reads the service only on the watch's first line and
# not when a scan stops listing it, so it never reads one that starts
# later, while acme.power-quiet, the same watch with that scan's read
# kept, reads it after the scan; acme.power-wol publishes ethernet present
# with only unmanaged wired devices and writes with the setting never
# set. A control that asserts something did
# not happen waits for the line its fixture logs when it decides not to,
# then reads once. Polls use expect_poll's reads 0.2 s apart.
# The flyout's battery readings (power_battery_readings_check): one
# GetHistory call on the system battery per opening, none while it is
# closed or on a later UPower signal, the hours cleared when it closes, and
# nothing without a battery. A short sleep through the logind stand-in
# writes nothing; a ten-minute sleep on battery keeps its record over a
# service restart, and one that charged leaves it.
# Disk sleep stays hidden without a rotational disk. With fake hardware,
# its Allow action opens the closed system step even while the PATH
# scanner misses hdparm and the system probe finds it in safe directories.
# The terminal records the request without running that step.
# Without hdparm in those directories, the normalized status withholds
# Details' direct setup action; the pane still offers Allow, whose click
# opens the existing requirement notice instead.
# The row disables vgs.power, starts the mocks, then restarts the shell
# before the first enable, so Quickshell's connect-once UPower singleton
# binds to the mock no matter what earlier rows left. The row restores
# notify-send and gdbus, vgs.power's and vgs.system's
# enablement and vgs.power's placement, moves fixture copies out of the plugin
# directory, stops the mock process groups it spawned, and restarts the
# shell because Quickshell keeps that singleton in the process after the
# plugin is disabled.
# Display-off timer wiring uses real elapsed time: all nested outputs must
# read off after the short setting and the locked timeout. The gdbus stand-in
# emits two logind PrepareForSleep(false) lines after triggers: the first
# lights every output and resets both idle watches, while the second, with
# outputs already on, sends no DPMS dispatch. The stand-in never contacts
# logind and the row never sleeps the host. Negative windows sample every
# 0.2 s; they are timer checks, not latency budgets. A transport control
# drops an off request and must fail the same output assertion once.
# The pane reads both effective input-wake prerequisites after later user
# lines and reloads, including both mixed boolean orders, and only a
# disabled one carries the override message that links the user's Hyprland
# config. A shell-only options-batch refusal makes them unreadable without
# changing Hyprland; restoring the transport recovers them. The private
# file returns unchanged.
# Never is observed past the locked delay with no DPMS request, and unload
# must leave no Power watch in the core's lending record. No password is typed.
# Stay awake (power_stay_awake): clicks in the flyout and Power Settings
# set or release the same hold. The cup leads the battery or profile item
# while the hold is active. Restart restores the saved on state; critical
# battery and deliberate disable clear it. The other preferences stay
# unchanged. Scope cases observe every stage under the two options.
# power_stay_awake_controls plants missed release, missed persistence and unrelated writes.
# Power button and lid choices write only Settings until Apply opens the
# core terminal. The terminal records argv, and fake systemd replies test
# the fresh applied reading without sending power events.
# loads: scripts/smoke/rows/device-fakes.sh -- state another row leaves
# loads: bin/vgshell-scan bin/vgshell-system config/system/udev/69-vgs-disk-sleep.rules config/system/udev/* bin/lib/dbus_wire.py -- a load past a process the row runs, or a copy
# loads: shell/Hosts/LockHost.qml shell/Hosts/PaneHost.qml shell/Hosts/NoticeHost.qml shell/Hosts/SummonHost.qml shell/Hosts/CoverHost.qml -- a startup file the row observes
# loads: scripts/smoke/fixtures/devices/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/qml_controls.py scripts/qml_source.py -- the Power mutation process reads these source locators
set -euo pipefail
source "$repo/scripts/smoke/power-fakes.sh"

power_upower_pid=""
power_profiles_pid=""
power_was_enabled=""
power_was_placed=""
power_system_was=""
power_dim_dir="$home/.config/vgshell/plugins/acme.power-dim"
power_away_dir="$home/.config/vgshell/plugins/acme.power-away"
power_relatch_dir="$home/.config/vgshell/plugins/acme.power-relatch"
power_nocharge_dir="$home/.config/vgshell/plugins/acme.power-nocharge"
power_busenv_dir="$home/.config/vgshell/plugins/acme.power-busenv"
power_once_dir="$home/.config/vgshell/plugins/acme.power-once"
power_quiet_dir="$home/.config/vgshell/plugins/acme.power-quiet"
power_noend_dir="$home/.config/vgshell/plugins/acme.power-noend"
power_nosaveoff_dir="$home/.config/vgshell/plugins/acme.power-nosaveoff"
power_nocritical_dir="$home/.config/vgshell/plugins/acme.power-nocritical"
power_writes_dir="$home/.config/vgshell/plugins/acme.power-writes"
power_order_dir="$home/.config/vgshell/plugins/acme.power-order"
power_wol_dir="$home/.config/vgshell/plugins/acme.power-wol"
power_wake_failure_dir="$home/.config/vgshell/plugins/acme.power-wakefail"
power_fixture_plugins=(
  "$power_dim_dir" "$power_away_dir" "$power_relatch_dir" "$power_nocharge_dir"
  "$power_busenv_dir" "$power_once_dir" "$power_quiet_dir" "$power_noend_dir"
  "$power_nocritical_dir" "$power_nosaveoff_dir" "$power_writes_dir" "$power_order_dir" "$power_wol_dir"
  "$power_wake_failure_dir"
)
power_notify_calls="$sandbox/power-notify-send.calls"
power_moved_count=0
power_watch_ends=0
power_notify_base=0
power_fixture_backup=""
power_wired_live=false
power_wake_devices=()

power_move_away() { # PATH
  local path="$1" dest
  [[ -e $path ]] || return 0
  power_moved_count=$((power_moved_count + 1))
  dest="$sandbox/power-moved-$power_moved_count"
  mv -T -- "$path" "$dest"
}


power_widget() { ipc smoke readInstance "$(bar_key)" "${power_id:-vgs.power}" "$1"; }
power_requirement_state() { ipc shell listPlugins | py_reply 'import json,sys; p=[p for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.power"][0]; print(next((r["state"] for r in p["requirements"] if r["name"]==sys.argv[1]), "undeclared"))' "${1:-org.freedesktop.UPower.PowerProfiles}"; }
power_status() { ipc smoke statusValues "${power_id:-vgs.power}" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("power"), sort_keys=True, separators=(",", ":")))'; }
power_status_charging() { power_status | py_reply 'import json,sys; print(json.load(sys.stdin)["battery"]["charging"])'; }
power_status_dump() { power_status; }
power_notify_count() { [[ -f $power_notify_calls ]] && wc -l <"$power_notify_calls" || echo 0; }
power_notify_delta() { local n; n="$(power_notify_count)" || return; echo $((n - power_notify_base)); }
power_notify_delta_over_one() { local n; n="$(power_notify_delta)" || return; [[ $n -gt 1 ]] && echo yes || echo "no $n"; }
power_notify_urgencies() { [[ -f $power_notify_calls ]] && py_reply 'import json,sys; print(json.dumps([a for line in sys.stdin for a in json.loads(line) if a.startswith("--urgency=")]))' <"$power_notify_calls" || echo '[]'; }
power_notify_icons() { [[ -s $power_notify_calls ]] && py_reply 'import json,sys; print(json.dumps([a.rsplit(":", 1)[1] for line in sys.stdin for a in json.loads(line) if a.startswith("--hint=string:x-vgs-icon:")]))' <"$power_notify_calls" || echo '[]'; }
power_notify_tones() { [[ -s $power_notify_calls ]] && py_reply 'import json,sys; print(json.dumps([a.rsplit(":", 1)[1] for line in sys.stdin for a in json.loads(line) if a.startswith("--hint=string:x-vgs-tone:")]))' <"$power_notify_calls" || echo '[]'; }
# A record file with no line holds no run; py_reply answers an empty input
# as a failed read, so each reader of one answers that state itself.
# power_service_buses: the bus words of the service's own gdbus runs, its
# watch and its reads, sorted and once each.
power_service_buses() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs = [json.loads(line) for line in sys.stdin]
print(json.dumps(sorted({a for run in runs if "org.freedesktop.UPower.PowerProfiles" in run and (run[:1] == ["monitor"] or "org.freedesktop.DBus.Properties.GetAll" in run) for a in run if a in ("--system", "--session", "--address")})))' <"$power_gdbus_calls" || echo '[]'; }
power_reads() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys; runs=[json.loads(line) for line in sys.stdin]; print(sum("org.freedesktop.DBus.Properties.GetAll" in run and "org.freedesktop.UPower.PowerProfiles" in run for run in runs))' <"$power_gdbus_calls" || echo 0; }
power_has_read() { local n; n="$(power_reads)" || return; [[ $n -gt 0 ]] && echo yes || echo no; }
power_status_active() { power_status | py_reply 'import json,sys; print(json.load(sys.stdin)["profile"]["active"])'; }
power_profile_list() { ipc smoke itemValues panel vgs.power TileGroup model,currentIndex | py_reply 'import json,sys; print(json.dumps([[[m["text"] for m in r["model"]], r["currentIndex"]] for r in json.load(sys.stdin)]))'; }
power_profile_icons() { ipc smoke itemValues panel vgs.power TileGroup model | py_reply 'import json,sys; print(json.dumps([[m["icon"] for m in r["model"]] for r in json.load(sys.stdin)]))'; }
power_charge_writes() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs = [json.loads(line) for line in sys.stdin]
print(json.dumps([[run[run.index("--object-path")+1], run[-1]] for run in runs if "org.freedesktop.UPower.Device.EnableChargeThreshold" in run]))' <"$power_gdbus_calls" || echo '[]'; }
power_charge_limits() {
  expect_poll "charge limits read the system battery, excluding HID and DisplayDevice" '[true, false, 80, false, false]' power_charge_state
  expect "the charge-limit panel opens" ok ipc shell summon panel vgs.power '{}'
  expect_poll "the supported system battery draws its charge switch off" off power_charge_field
  : >"$power_gdbus_calls"
  power_charge_mock_mode "$power_charge_battery" unchanged
  expect "a charge-limit request is accepted before readback" ok ipc vgs.power invoke charge-limit on
  expect_poll "the charge-limit request reaches only the actual system battery" '[["/org/freedesktop/UPower/devices/mock_BAT0", "true"]]' power_charge_writes
  expect_poll "an unchanged UPower readback keeps the charge switch off" '[true, false, 80, false, false]' power_charge_state
  expect "the unchanged readback keeps the drawn switch off" off power_charge_field
  power_charge_mock_mode "$power_charge_battery" apply
  expect "the charge limit turns on through UPower" ok ipc vgs.power invoke charge-limit on
  expect_poll "UPower readback marks the charge switch on" '[true, true, 80, false, false]' power_charge_state
  expect_poll "the charge switch draws UPower's enabled value" on power_charge_field
  expect "the charge limit turns off through UPower" ok ipc vgs.power invoke charge-limit off
  expect_poll "UPower readback marks the charge switch off" '[true, false, 80, false, false]' power_charge_state
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <true>}"
  expect_poll "an external UPower signal updates the charge switch" '[true, true, 80, false, false]' power_charge_state
  power_charge_mock_mode "$power_charge_battery" refuse
  expected_errors+=('power: charge limit write exit=1$')
  expect "a refused charge-limit write starts" ok ipc vgs.power invoke charge-limit off
  expect_poll "a refused write retains UPower's enabled state and reports the problem" '[true, true, 80, false, true]' power_charge_state
  expect "a refused write leaves the drawn switch on" on power_charge_field
  expect_poll "the refused charge-limit write draws one problem line" shown power_charge_error
  power_charge_mock_mode "$power_charge_battery" apply
  expect "a later charge-limit write clears the refusal" ok ipc vgs.power invoke charge-limit on
  expect_poll "the later write retains the system state and clears the problem" '[true, true, 80, false, false]' power_charge_state
  expect "the charge-limit panel closes before the service restarts" ok ipc shell hide panel vgs.power
  expect "the Power service disables before its charge readback restart" ok ipc shell setPluginEnabled vgs.power false
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <false>}"
  expect "the Power service restarts without a saved charge setting" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "the restarted service reads the value UPower changed while it was stopped" '[true, false, 80, false, false]' power_charge_state
  expect "the charge-limit panel opens after the service restart" ok ipc shell summon panel vgs.power '{}'
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <false>}"
  expect_poll "an unsupported system battery offers no charge limit despite the HID trap" '[false, false, 0, false, false]' power_charge_state
  expect_poll "the unsupported battery hides the charge switch" hidden power_charge_field
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <true>}"
  expect_poll "support restored before removing the system battery" '[true, false, 80, false, false]' power_charge_state
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <false>}"
  power_no_battery
  expect_poll "no system battery offers no charge limit despite the HID trap" '[false, false, 0, false, false]' power_charge_state
  expect_poll "no battery hides the charge switch" hidden power_charge_field
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <true>, 'ChargeThresholdEnabled': <false>}"
  power_display 2 2 8.0 1000 0 true
  expect_poll "the charge-limit fixture restores the supported battery" '[true, false, 80, false, false]' power_charge_state
  expect "the charge-limit panel closes" ok ipc shell hide panel vgs.power
}
# The battery's health, its last 24 hours and its last sleep, over the made-up
# day and readings of scripts/smoke/power-fakes.sh. power_battery_facts:
# whether the service sees one system battery, the health, and the last
# sleep as [seconds, used], in one list.
power_battery_facts() { power_status | py_reply 'import json,sys
p = json.load(sys.stdin); s = p["lastSleep"]
print(json.dumps([p["soleBattery"], p["health"], s and [s["seconds"], round(float(s["used"]), 3)]]))'; }
power_history_state() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print((json.load(sys.stdin).get("batteryHistory") or {}).get("state"))'; }
power_history_reads() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs = [json.loads(line) for line in sys.stdin]
print(json.dumps([run[run.index("--object-path")+1:] for run in runs if "org.freedesktop.UPower.Device.GetHistory" in run]))' <"$power_gdbus_calls" || echo '[]'; }
power_history_drawn() { ipc smoke itemValues panel vgs.power LevelChart visible,values | py_reply 'import json,sys; print(json.dumps([len(r["values"]) for r in json.load(sys.stdin) if r["visible"]]))'; }
power_energy_read() { ipc smoke readInstance service vgs.power batteryRead | py_reply 'import json,sys; r = json.load(sys.stdin); print(float(r["energy"]) if r else None)'; }
power_sleep_phase() { ipc smoke readInstance service vgs.power sleep | py_reply 'import json,sys; s = json.load(sys.stdin); print("none" if s is None else "asleep" if s["ended"] == 0 else "awake")'; }
power_energy_set() { # ENERGY SECONDS_AGO: UPower's reading of the battery
  power_charge_mock_set "$power_charge_battery" "{'Energy': <$1>, 'UpdateTime': <uint64 $(($(date +%s) - $2))>}" || return
  expect_poll "the service reads the battery's energy $1" "$1" power_energy_read
}
# power_sleep_of SECONDS ENERGY: a sleep of SECONDS that ends now, which no
# row can wait for, through the service's own start and end, then UPower's
# reading of ENERGY after the wake.
power_sleep_of() {
  local now
  now="$(date +%s)" || return
  ipc smoke invokeInstanceArgs service vgs.power sleepStarted "{\"args\":[$((now - $1))]}" >/dev/null || fail "the service took no sleep start"
  ipc smoke invokeInstanceArgs service vgs.power sleepEnded "{\"args\":[$now]}" >/dev/null || fail "the service took no sleep end"
  power_energy_set "$2" 0
}
power_battery_readings_check() {
  local record one_read='[["/org/freedesktop/UPower/devices/mock_BAT0", "--method", "org.freedesktop.UPower.Device.GetHistory", "charge", "2592000", "10000"]]'
  record="$(power_last_sleep_path)" || return
  power_unlink "$record"
  : >"$power_gdbus_calls"
  expect_poll "the service publishes one battery's health and no last sleep" '[true, 91, null]' power_battery_facts
  power_energy_set 64.0 700
  expect "a closed flyout asks UPower for no history" '[]' power_history_reads
  expect "a closed flyout publishes no history" None power_history_state
  expect "the panel opens for its history" ok ipc shell summon panel vgs.power '{}'
  expect_poll "the open flyout publishes the made-up day" ready power_history_state
  expect_poll "the flyout draws one chart of 24 hours" '[24]' power_history_drawn
  power_energy_set 63.0 650
  power_energy_set 64.0 600
  expect "one opening asks the real battery once, whatever UPower signals" "$one_read" power_history_reads
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <false>}"
  expect_poll "with no battery the service publishes none of the three" '[false, null, null]' power_battery_facts
  expect_poll "with no battery the flyout draws no chart" '[]' power_history_drawn
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <true>}"
  expect_poll "the battery is back for the open flyout" ready power_history_state
  expect "the panel closes after its history" ok ipc shell hide panel vgs.power
  expect_poll "closing the flyout clears the published hours" None power_history_state

  # logind's two signals through the stand-in: a sleep of seconds counts for
  # nothing. The host never sleeps.
  : >"$power_prepare_sleep_start"
  expect_poll "logind's sleep signal starts a sleep" asleep power_sleep_phase
  : >"$power_prepare_sleep_1"
  expect_poll "logind's wake signal ends it" awake power_sleep_phase
  power_energy_set 62.0 0
  expect_poll "UPower's reading after the wake settles it" none power_sleep_phase
  expect "a short sleep is no last sleep" '[true, 91, null]' power_battery_facts
  expect "a short sleep writes no record" no power_exists "$record"
  power_energy_set 64.0 700
  power_sleep_of 600 60.0
  expect_poll "ten minutes on battery used four points" '[true, 91, [600, 4.0]]' power_battery_facts
  expect_poll "the record is its user's alone" 600 stat -c %a -- "$record"
  power_energy_set 61.0 700
  power_sleep_of 900 75.0
  expect_poll "a sleep in which the battery charged settles" none power_sleep_phase
  expect "a sleep in which the battery charged keeps the earlier record" '[true, 91, [600, 4.0]]' power_battery_facts
  expect "the Power service stops before its record is read back" ok ipc shell setPluginEnabled vgs.power false
  expect "the Power service starts over its record" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "a restarted service reads the last sleep" '[true, 91, [600, 4.0]]' power_battery_facts
  power_unlink "$record"
}
power_profiles_set_mock() { power_call --dest org.freedesktop.UPower.PowerProfiles --object-path /org/freedesktop/UPower/PowerProfiles --method org.freedesktop.DBus.Properties.Set org.freedesktop.UPower.PowerProfiles Profiles "<[$1]>" >/dev/null; }
# power_battery_field: the texts of the panel Field that draws the battery, sorted.
power_battery_field() { ipc smoke itemTexts panel vgs.power Field | py_reply 'import json,sys; print(json.dumps(sorted(next((row for row in json.load(sys.stdin) if "Battery" in row), []))))'; }
# power_set_writes: the profiles of the service's write runs, in the order
# the stand-in recorded them.
power_set_writes() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs = [json.loads(line) for line in sys.stdin]
print(json.dumps([run[-1][2:-2] for run in runs if "org.freedesktop.DBus.Properties.Set" in run and "org.freedesktop.UPower.PowerProfiles" in run]))' <"$power_gdbus_calls" || echo '[]'; }
power_wake_step() { ipc smoke readInstance service vgs.power wakeStep | py_reply 'import json,sys; print(json.load(sys.stdin)["state"])'; }
power_bluetooth_wake() { ipc smoke readInstance service vgs.power bluetoothWake | py_reply 'import json,sys; print(json.load(sys.stdin)["state"])'; }
power_wake_writes() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs=[json.loads(line) for line in sys.stdin]
print(json.dumps(sorted({(run[run.index("--object-path")+1], run[-1]) for run in runs if "org.freedesktop.DBus.Properties.Set" in run and "WakeAllowed" in run})))' <"$power_gdbus_calls" || echo '[]'; }
power_exists() { [[ -e $1 ]] && echo yes || echo no; }
# power_battery_fields: which of the four battery settings Power's Settings
# tab draws, as the sorted schema keys whose label a Field of the Settings
# window shows. The keys are listed here, not read from the manifest's
# shownWhen, so a field that loses its condition still counts. The same
# read must hold a field with no condition, drawn for Power with or
# without a battery, else it prints page-absent: an empty list then means a drawn Settings tab without the
# battery fields, not a blank page or another tab.
power_battery_keys='["batteryProfile", "chargerProfile", "criticalThreshold", "lowThreshold"]'
power_battery_fields() { ipc smoke itemTexts window vgs.settings Field | py_reply 'import json,re,sys
schema = json.load(open(sys.argv[1]))["schema"]
anchors = {s["label"].lower() for s in schema.values() if "shownWhen" not in s and "label" in s}
drawn = {t.lower() for row in json.load(sys.stdin) for t in row}
print(json.dumps(sorted(k for k in json.loads(sys.argv[2]) if schema[k]["label"].lower() in drawn)) if anchors & drawn else "page-absent")' "$repo/shell/plugins/vgs.power/manifest.json" "$power_battery_keys"; }
power_alert_keys='["criticalThreshold", "lowThreshold"]'
# power_pane_fields: which of the same four settings Power's section in
# System Settings draws, as the sorted keys whose label a Field of the
# mounted pane shows.
power_pane_fields() { ipc smoke itemTexts window vgs.power Field | py_reply 'import json,sys
schema = json.load(open(sys.argv[1]))["schema"]
drawn = {t.lower() for row in json.load(sys.stdin) for t in row}
print(json.dumps(sorted(k for k in json.loads(sys.argv[2]) if schema[k]["label"].lower() in drawn)))' "$repo/shell/plugins/vgs.power/manifest.json" "$power_battery_keys"; }
# Indexes of the display, sleep, alert and profile lists under test, in
# the order drawn. Other choices have their own checks.
power_pane_choices() { ipc smoke itemValues window vgs.power Select currentIndex,visible,Accessible.name | py_reply 'import json,sys
schema = json.load(open(sys.argv[1]))["schema"]
keys = ("displayOffSeconds", "sleepAfterSeconds", "lowThreshold", "criticalThreshold", "chargerProfile", "batteryProfile")
labels = {schema[key]["label"] for key in keys}
print(json.dumps([r["currentIndex"] for r in json.load(sys.stdin) if r["visible"] and r["Accessible.name"] in labels]))' "$repo/shell/plugins/vgs.power/manifest.json"; }
power_pane_list_open() { ipc smoke itemValues window vgs.power Select listOpen | py_reply 'import json,sys; print(any(r["listOpen"] for r in json.load(sys.stdin)))'; }

# The message kind (ValueSourceRow) of Power's Key press wake and Pointer
# movement wake rows.
power_display_wake_messages() {
  local label kind kinds=()
  for label in "Key press wake" "Pointer movement wake"; do
    kind="$(ipc smoke readMatchingDescendant window vgs.power ValueSourceRow label "$label" messageKind)" || return
    kinds+=("$kind")
  done
  printf '[%s, %s]\n' "${kinds[@]}"
}

power_display_wake_check() {
  local key pointer key_state pointer_state key_kind pointer_kind before
  before="$(sha256sum "$home/.config/hypr/hyprland.lua")" || return
  power_display_wake_begin || { fail "Power's display wake fixture could not start"; return; }
  while read -r key pointer key_state pointer_state key_kind pointer_kind; do
    expect "the user's later display wake values reload ($key/$pointer)" ok power_display_wake_set "$key" "$pointer"
    expect_poll "Hyprland keeps the user's effective wake values ($key/$pointer)" "[$key, $pointer]" power_display_wake_effective
    expect_poll "Power reads each effective prerequisite ($key_state/$pointer_state)" "[\"$key_state\", \"$pointer_state\"]" power_display_wake_read
    expect_poll "only a disabled prerequisite names the user's Hyprland config ($key_state/$pointer_state)" "[$key_kind, $pointer_kind]" power_display_wake_messages
  done <<'DISPLAY_WAKE'
true true enabled enabled "" ""
false false disabled disabled "overridden" "overridden"
true false enabled disabled "" "overridden"
false true disabled enabled "overridden" ""
DISPLAY_WAKE
  expect "the user's disabled prerequisites reload before the transport refusal" ok power_display_wake_set false false
  expect_poll "Power reads both disabled before another reload" '["disabled", "disabled"]' power_display_wake_read
  expect "another reload preserves the user's later lines" ok hypr reload config-only
  expect_poll "the generated defaults do not replace the user's disabled values" '[false, false]' power_display_wake_effective
  expect_poll "Power keeps the effective disabled reading after reload" '["disabled", "disabled"]' power_display_wake_read
  power_display_wake_transport unreadable || fail "Power's options transport refusal could not start"
  expect "the private compositor reloads while the options reader is refused" ok hypr reload config-only
  expect_poll "an unreadable batch makes both Power prerequisites unreadable" '["unreadable", "unreadable"]' power_display_wake_read
  expect_poll "an unreadable prerequisite names no override" '["", ""]' power_display_wake_messages
  expect "the transport refusal changes no effective compositor value" '[false, false]' power_display_wake_effective
  power_display_wake_transport real || fail "Power's options transport could not be restored"
  expect "the private compositor reloads after the options refusal" ok hypr reload config-only
  expect_poll "Power recovers the effective reading after the options refusal" '["disabled", "disabled"]' power_display_wake_read
  expect "the display wake fixture restores the private compositor configuration" ok power_display_wake_end
  expect "the display wake fixture preserves the user's configuration bytes" "$before" sha256sum "$home/.config/hypr/hyprland.lua"
}
# power_pane_pick FIELD TYPE TEXT: bring the TYPE reading TEXT inside the
# Field labelled FIELD into view and click it. The System window holds the
# page's scroll area, so the reveal goes through it. The section takes the
# keys a moment after its window maps, and its scroll area then reveals
# the focused item, the section's content from its top
# (ScrollArea.revealFocus), so the reveal waits for the keys first. A
# reveal that scrolls the section moves the target before the window draws
# it there, and a click sent at once left Sleep action's list closed
# (VGS-2098, after the Lock after row pushed it below the fold), so the
# click waits for the window's next frame (windowFrames, Qt's frameSwapped).
power_pane_pick() {
  expect_poll "Power's section holds the keys before a pick" true ipc smoke activeFocusIn window vgs.power
  power_field_pick "System Settings" vgs.system vgs.power "$@"
}
# power_field_pick TITLE WINDOW ID FIELD TYPE TEXT: power_pane_pick for the
# window TITLE, WINDOW's instance, which holds the scroll area, and ID's,
# which holds the field: Settings' page is both.
power_field_pick() {
  local frames now
  frames="$(ipc smoke windowFrames window "$2")" || return 1
  power_revealed "$(ipc smoke revealScopedText window "$2" Field "$4" "$5" "$6")" || { echo "power_field_pick: $5 $6 in $4 is not revealed" >&2; return 1; }
  smoke_poll_tries 50 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    now="$(ipc smoke windowFrames window "$2")" || return 1
    [[ $now =~ ^[0-9]+$ && $frames =~ ^[0-9]+$ ]] || { echo "power_field_pick: window frames unreadable: $frames $now" >&2; return 1; }
    (( now > frames )) && break
    sleep 0.05
  done
  (( now > frames )) || { echo "power_field_pick: the window drew no frame after the reveal" >&2; return 1; }
  click_scoped_in "window:$1" window "$3" Field "$4" "$5" "$6"
}
power_install_shown() { [[ $(ipc smoke windowGeometry window vgs.power RowAction "Install power profiles") == \[* ]] && echo yes || echo no; }
power_wake_lifecycle() {
  ipc smoke setupLifecycleRead "$1" | jq -r 'if .manager == .scoped then .manager.startState else "disagrees" end'
}
power_wake_plain() { # ID READING
  local label badge action
  label="$(ipc smoke scopedWindowGeometry window "$1" Field 'Wake sources' Label "$2")" || return 1
  badge="$(ipc smoke scopedWindowGeometry window "$1" Field 'Wake sources' Badge "$2")" || return 1
  action="$(ipc smoke scopedWindowGeometry window "$1" Field 'Wake sources' Button Allow)" || return 1
  [[ $label == \[* && $badge == absent && $action == absent ]] && echo plain || echo mismatch
}
# power_wake_unavailable ID: `reason` while pane ID's Wake sources field
# draws its label and the blocker's cause under it, and no other text: no
# reading, chip or action stands beside them. Else what the field draws.
power_wake_unavailable() {
  local blocker texts
  blocker="$(ipc smoke readInstance window "$1" wakeBlocker)" && texts="$(ipc smoke itemTexts window "$1" Field)" || return 1
  python3 -c 'import json,sys
blocker, texts = map(json.loads, sys.argv[1:])
fields = [row for row in texts if row and row[0] == "Wake sources"]
cause = "" if blocker is None or blocker["state"] != "unavailable" else blocker["explanation"]
print("reason" if cause and fields == [["Wake sources", cause]] else json.dumps([cause, fields]))' "$blocker" "$texts"
}
power_wake_modal_link() {
  ipc smoke setupWarningModal window vgs.power 'Wake sources' | jq -ce '.links[] | select(.[2]>0 and .[3]>0)'
}
power_wake_modal_ready() { power_wake_modal_link >/dev/null && echo yes || echo no; }
power_wake_destination() {
  ipc smoke setupWarningDestination vgs.settings wakeSources | jq -c '.key == "wakeSources" and .referenced'
}
power_fake_usb_permission() {
  local attribute="$devices_sysfs_root/bus/usb/devices/usb99/power/wakeup" value
  IFS= read -r value <"$attribute" || return 1
  [[ $value == enabled || $value == disabled ]] || return 1
  printf '%s\n' "$value"
}
power_wake_failure_reason_matches() {
  local blocker rows explanation hint
  blocker="$(ipc smoke readInstance window acme.power-wakefail wakeBlocker)" || return 1
  rows="$(ipc smoke setupRows window vgs.settings)" || return 1
  explanation="$(jq -er .explanation <<<"$blocker")" || return 1
  hint="$(ipc smoke scopedWindowGeometry window acme.power-wakefail Field 'Wake sources' LinkText "$explanation")" || return 1
  jq -cn --argjson blocker "$blocker" --argjson rows "$rows" --arg hint "$hint" \
    '$blocker.state == "unavailable" and $blocker.explanation != "" and $blocker.pageReference == null and ($hint | startswith("[")) and
     any($rows[]; .key == "wakeSources" and (.lines | index($blocker.explanation) != null) and all(.buttons[]; .enabled | not))'
}
power_wake_setup_guidance() {
  local point x y tree="$sandbox/power-wake-failure"
  devices_usb_wake disabled
  rescan "Power rereads the disabled permission on the fake USB hub"
  expect_poll "Wake sources has a reported setup step" needed power_wake_step
  expect_poll "the mounted Power pane agrees with the manager service lifecycle" running power_wake_lifecycle vgs.power
  expect_poll "Wake sources has a plain readiness reading, no chip or duplicate Allow" plain power_wake_plain vgs.power 'Not allowed yet'
  terminal_stand_in
  terminal_ready "Wake Setup navigation"
  expect "the fake hub starts with wake permission disabled" disabled power_fake_usb_permission
  expect "there is no system action in flight" idle key_idle core/system
  forget_record
  power_pane_pick 'Wake sources' IconButton 'Setup needed for Wake sources' || { fail "the Wake sources warning could not be opened"; return 1; }
  expect_poll "the warning dialog offers a laid-out Setup link" yes power_wake_modal_ready
  point="$(at_centre vgs:dialog "$(power_wake_modal_link)")" || { fail "the Wake sources link has no position"; return 1; }
  read -r x y <<<"$point"
  click "$x" "$y" || fail "clicking the Wake sources link failed"
  expect_poll "the warning opens Power's own page, not System Settings" '"vgs.power/Settings"' ipc smoke readInstance window vgs.settings shownPage
  expect_poll "the exact Wake sources row receives the reveal mark" true power_wake_destination
  expect "following the link starts no system action" idle key_idle core/system
  expect "no Allow terminal was launched" absent recorded
  expect "following the link leaves the actual fake USB permission disabled" disabled power_fake_usb_permission
  expect "the Settings window closes without running Allow" ok ipc shell hide window vgs.settings
  devices_usb_wake remove
  rescan "Power restores the prior fake USB inventory"

  # Publish a copy of the real pane with an entry point that fails before
  # creating any service or device reader. The pane still has its own facade.
  mkdir -m 700 -- "$tree" &&
    cp -R -- "$repo/shell/plugins/vgs.power/." "$tree" &&
    python3 - "$tree" <<'PYTHON'
import json, sys
from pathlib import Path
tree = Path(sys.argv[1])
path = tree / "manifest.json"
manifest = json.loads(path.read_text())
assert manifest["id"] == "vgs.power"
manifest["id"] = "acme.power-wakefail"
manifest["name"] = "Power Wake fixture"
manifest["kinds"] = ["service", "pane"]
manifest["entryPoints"] = {"service": "Service.qml", "pane": "Pane.qml"}
del manifest["capabilityKinds"]["idle"]
for key in ("defaultSection", "hyprland", "menu", "idleStages"):
    manifest.pop(key, None)
path.write_text(json.dumps(manifest))
(tree / "Service.qml").write_text("import QtQml\nQtObject {}\n")
PYTHON
  [[ $? == 0 ]] && mv -T -- "$tree" "$power_wake_failure_dir" || { fail "the failed-service fixture could not be published"; return 1; }
  expected_errors+=('plugins: acme\.power-wakefail service not built: entry point must be an Item')
  rescan "the failed-service Power pane fixture is discovered"
  expect "the failed-service fixture can be enabled" ok ipc shell setPluginEnabled acme.power-wakefail true
  expect "the Power pane can open despite the fixture's failed service" ok ipc shell summon window vgs.system '{"pane":"acme.power-wakefail"}'
  expect_poll "the pane survives and both lifecycle readers report failed" failed power_wake_lifecycle acme.power-wakefail
  expect_poll "the failed pane draws the cause alone under Wake sources" reason power_wake_unavailable acme.power-wakefail
  expect "the fixture's page can be inspected without an action" ok ipc shell summon window vgs.settings '{"plugin":"acme.power-wakefail"}'
  expect_poll "the pane and Needs attention draw the same cause and offer no dead link or action" true power_wake_failure_reason_matches
  expect "the fixture's Settings page closes" ok ipc shell hide window vgs.settings
  expect "the failed fixture is disabled" ok ipc shell setPluginEnabled acme.power-wakefail false
  power_move_away "$power_wake_failure_dir"
  rescan "the failed-service fixture is removed before continuing"
  expect "the shipped Power pane is restored" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the shipped Power pane is mounted again" '["vgs.power"]' window_panes
}
# The declared status identifies the Field without pinning its copy.
power_disk_drawn() { ipc smoke itemValues window vgs.power Field label,visible | py_reply 'import json,sys
label = json.load(open(sys.argv[1]))["status"]["diskSleep"]["label"]
print(sum(row["visible"] and row["label"] == label for row in json.load(sys.stdin)))' "$repo/shell/plugins/vgs.power/manifest.json"; }
power_disk_action() { ipc smoke readInstance window vgs.power diskSleep | py_reply 'import json,sys
row = json.load(sys.stdin)
print("absent" if row is None else str(row["action"] is not None and row["action"]["offered"]))'; }
power_disk_allow_shown() { [[ $(ipc smoke scopedWindowGeometry window vgs.power Field "$power_disk_label" RowAction "$power_disk_allow") == \[* ]] && echo yes || echo no; }
# The published Disk sleep value: [available, carries a hint].
power_disk_unavailable() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; v=json.load(sys.stdin).get("diskSleep") or {}; print(json.dumps([v.get("available", True), bool(v.get("hint"))]))'; }
power_profiles_presence() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("profiles")))'; }
# power_timeline: the idle timeline as the pane draws it, top to bottom:
# each row's page reference, which LinkText reads as the link's words and
# target, and whether the row draws a warning. A timeline row is the
# FormRow holding its LinkText in its control slot.
power_timeline() { ipc smoke itemValues window vgs.power LinkText text,role,parent.parent.warning | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["role"] == "value" and "](page:" in r["text"]]
print("warning-unreadable" if any("parent.parent.warning" not in r for r in rows) else json.dumps([[r["text"], r["parent.parent.warning"] != ""] for r in rows]))'; }
# power_lock_editor HOST ID: each Lock after editor the surface draws, as
# [value, the warning it reads, the Immediately time, the owner's reason,
# the owner]; Settings draws one per page row of the lock stage.
power_lock_editor() { ipc smoke itemValues "$1" "$2" IdleTimeField value,warning,field.immediately,field.reason,field.plugin,field.stage | py_reply 'import json,sys
print(json.dumps([[r["value"], r["warning"], r["field.immediately"], r["field.reason"], r["field.plugin"]] for r in json.load(sys.stdin) if r["field.stage"] == "lock"]))'; }
# power_lock_owner HOST ID: each Lock after editor as [value, the owner's
# reason, the owner], whatever another screensaver stage owner offers.
power_lock_owner() { ipc smoke itemValues "$1" "$2" IdleTimeField value,field.reason,field.plugin,field.stage | py_reply 'import json,sys
print(json.dumps([[r["value"], r["field.reason"], r["field.plugin"]] for r in json.load(sys.stdin) if r["field.stage"] == "lock"]))'; }
# The text the timeline's Lock after list reads, and whether it is locked.
power_lock_list() { ipc smoke itemValues window vgs.power Select currentText,lock.locked,Accessible.name | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["Accessible.name"] == r["currentText"]]
print(json.dumps([[r["currentText"], r["lock.locked"]] for r in rows]))'; }
# power_saved_setting ID KEY: plugin ID's KEY as the saved file holds it,
# null when unset.
power_saved_setting() { python3 - "$home/.config/vgshell/shell.json" "$1" "$2" <<'PY_SAVED'
import json, sys
rows = [r for r in json.load(open(sys.argv[1])).get("plugins", []) if r.get("id") == sys.argv[2]]
print(json.dumps(rows[0].get(sys.argv[3])) if rows and sys.argv[3] in rows[0] else "null")
PY_SAVED
}
# power_lock_field HOST ID: the Lock after editor's field as the core lent
# it, for a write through the surface's own route.
power_lock_field() { ipc smoke itemValues "$1" "$2" IdleTimeField field | py_reply 'import json,sys
print(json.dumps([r["field"] for r in json.load(sys.stdin) if r["field"]["stage"] == "lock"][0]))'; }
power_lock_identity_changed() { [[ $(power_lock_field window vgs.power) != "$power_lock_pane_field" ]] && echo yes || echo no; }
# power_lock_problem HOST ID: each Lock after editor as [value, the error
# line it draws].
power_lock_problem() { ipc smoke itemValues "$1" "$2" IdleTimeField value,problem,field.stage | py_reply 'import json,sys
print(json.dumps([[r["value"], r["problem"]] for r in json.load(sys.stdin) if r["field.stage"] == "lock"]))'; }
# power_lock_problem_want SECONDS REPLY: power_lock_problem's reading of one
# editor at SECONDS that draws the line the shared mapper (Reply.line) gives
# REPLY, as both the Settings page and Power's pane map a refusal.
power_lock_problem_want() {
  local line
  line="$(node -e 'const { load } = require(process.argv[1]); console.log(load(process.argv[2]).line(process.argv[3]));' "$repo/bin/lib/qml-library.js" "$repo/shell/Commons/Reply.js" "$2")" || return 1
  python3 -c 'import json,sys; print(json.dumps([[int(sys.argv[1]), sys.argv[2]]]))' "$1" "$line"
}
# power_unwritable REPLY: "keyed" for the refusal of a write the disk refused
# to hold, else REPLY.
power_unwritable() { [[ $1 == "refused: user-config=unwritable path=$home/.config/vgshell/shell.json error="?* ]] && echo keyed || printf '%s\n' "$1"; }
# Every plugin's effective settings as the Settings window lists them, so
# a refused write is seen to change no owner's setting in memory either.
power_all_settings() { ipc smoke readInstance window vgs.settings plugins | py_reply 'import json,sys; print(json.dumps({r["id"]: r.get("settings", {}) for r in json.load(sys.stdin)}, sort_keys=True))'; }
power_list_open_in() { ipc smoke itemValues window "$1" Select listOpen | py_reply 'import json,sys; print(any(r["listOpen"] for r in json.load(sys.stdin)))'; }
# power_lock_choose TITLE WINDOW ID SHOWN KEY...: open the Lock after list,
# reading SHOWN, of ID in window TITLE (power_field_pick) and type each KEY
# (a wtype -k name) and Return in it.
power_lock_choose() {
  local title="$1" window="$2" id="$3" shown="$4" key keys=()
  shift 4
  for key in "$@"; do keys+=(-k "$key"); done
  power_field_pick "$title" "$window" "$id" "Lock after" Select "$shown" || { fail "the click on $id's Lock after list failed"; return 0; }
  expect_poll "$id's Lock after list opens" True power_list_open_in "$id"
  type_keys "${keys[@]}" -k Return || { fail "typing in $id's Lock after list failed"; return 0; }
  expect_poll "Return closes $id's Lock after list" False power_list_open_in "$id"
}
# power_lock_custom ID SECONDS: Tab from the Lock after list of ID to the
# custom number field, replace its text with SECONDS and commit it.
# Each Tab waits for the keys to move, so none is sent past the field.
power_lock_custom() {
  local id="$1" seconds="$2" focus next
  focus="$(ipc smoke activeFocusItem window "$id")" || { fail "the keys in $id are unreadable"; return 0; }
  for _ in 1 2 3 4 5 6; do
    [[ $focus == '["DraftField",'* ]] && break
    type_keys -k Tab || { fail "typing Tab in $id failed"; return 0; }
    smoke_poll_tries 50 1
    for _ in $(seq 1 "$smoke_poll_n"); do
      next="$(ipc smoke activeFocusItem window "$id")" || { fail "the keys in $id are unreadable"; return 0; }
      [[ $next != "$focus" ]] && break
      sleep 0.05
    done
    focus="$next"
  done
  [[ $focus == '["DraftField",'* ]] || { fail "Tab from $id's Lock after list reached no custom field: $focus"; return 0; }
  type_keys -M ctrl -k a -m ctrl "$seconds" -k Return || fail "typing in $id's custom Lock after field failed"
}
# power_lock_drawn HOST ID: power_lock_owner's readings, each once, so it
# reads one entry exactly when every editor the surface draws agrees.
power_lock_drawn() { ipc smoke itemValues "$1" "$2" IdleTimeField value,field.reason,field.plugin,field.stage | py_reply 'import json,sys
rows = {json.dumps([r["value"], r["field.reason"], r["field.plugin"]]) for r in json.load(sys.stdin) if r["field.stage"] == "lock"}
print(json.dumps([json.loads(r) for r in sorted(rows)]))'; }
# power_lock_seen WHAT SECONDS: after WHAT, SECONDS is the lock's time on
# Power's timeline, Lock's own page, Screensaver's Lock after row and in the
# saved file. It leaves Settings on Screensaver's page.
power_lock_seen() {
  local want="[[$2, \"\", \"vgs.lock\"]]"
  expect_poll "$1: the timeline reads $2" "$want" power_lock_drawn window vgs.power
  expect "$1: Settings opens on Lock's page" ok ipc shell summon window vgs.settings '{"plugin":"vgs.lock","tab":"Settings/idleLockSeconds"}'
  expect_poll "$1: Settings shows Lock's Lock after field" '"vgs.lock" "idleLockSeconds"' power_settings_reveal
  expect_poll "$1: Lock's page reads $2" "$want" power_lock_drawn window vgs.settings
  expect "$1: Settings opens on Screensaver's page" ok ipc shell summon window vgs.settings '{"plugin":"vgs.screensaver","tab":"Settings/stage:lock"}'
  expect_poll "$1: Settings shows Screensaver's Lock after row" '"vgs.screensaver" "stage:lock"' power_settings_reveal
  expect_poll "$1: Screensaver's row reads $2" "$want" power_lock_drawn window vgs.settings
  expect_poll "$1: the saved file holds $2" "$2" power_saved_setting vgs.lock idleLockSeconds
}
power_settings_reveal() { echo "$(ipc smoke readInstance window vgs.settings page) $(ipc smoke readDescendant window vgs.settings PluginPage revealing)"; }
power_battery_presence() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("battery")))'; }
power_hold_next_set() {
  power_unlink "$power_set_held"
  power_unlink "$power_set_release"
  : >"$power_set_hold"
}
power_release_set() { : >"$power_set_release"; }
power_label_has() { ipc smoke itemTexts panel vgs.power DisplayedText | py_reply 'import json,sys; print(any(sys.argv[1] in row for row in json.load(sys.stdin)))' "$1"; }
power_level() { power_status | py_reply 'import json,sys; print(json.load(sys.stdin)["battery"]["level"])'; }
power_profile_available() { power_status | py_reply 'import json,sys; print(json.load(sys.stdin)["profile"]["available"])'; }
power_icons() { ipc smoke itemValues "$(bar_key)" "${power_id:-vgs.power}" BarItem iconName,text,visible | py_reply 'import json,sys; print(json.dumps([r["iconName"] for r in json.load(sys.stdin) if r["visible"]]))'; }
# Stay awake: the plugin id of each hold in the lending record; the
# published active state; each shown bar item that draws the cup as its
# icon; and whether the rest of the saved preferences stayed unchanged.
power_stay_holds() { ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["idlePause"]["stayAwake"]))'; }
power_stay_status() { power_status | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["stayAwake"]["active"]))'; }
power_cups() { ipc smoke itemValues "$(bar_key)" "${power_id:-vgs.power}" BarItem label,iconName,visible | py_reply 'import json,sys
print(json.dumps([[r["label"], r["iconName"]] for r in json.load(sys.stdin) if r["visible"] and r["iconName"] == "coffee"]))'; }
power_stay_switch() { ipc smoke itemValues "$1" vgs.power Switch checked,visible,Accessible.name | py_reply 'import json,sys
print(json.dumps([r["checked"] for r in json.load(sys.stdin) if r["visible"] and r["Accessible.name"] == "Stay awake"]))'; }
power_stay_saved="$sandbox/power-stay-awake-shell.json"
power_stay_keep() { cp -- "$home/.config/vgshell/shell.json" "$power_stay_saved"; }
power_stay_file() { python3 - "$power_stay_saved" "$home/.config/vgshell/shell.json" <<'PY_STAY_FILE'
import json, sys
def preferences(path):
    config = json.load(open(path))
    for row in config.get("plugins", []):
        row.pop("stayAwakeOn", None)
    config["plugins"] = [row for row in config.get("plugins", []) if set(row) != {"id"}]
    return config
print("unchanged" if preferences(sys.argv[1]) == preferences(sys.argv[2]) else "changed")
PY_STAY_FILE
}
# power_item_count: how many of the widget's bar items show.
power_item_count() { ipc smoke itemValues "$(bar_key)" "${power_id:-vgs.power}" BarItem visible | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r["visible"]))'; }
# power_texts: the texts of each of the widget's three bar items, battery,
# profile and Stay awake, shown or not.
power_texts() { ipc smoke itemTexts "$(bar_key)" "${power_id:-vgs.power}" BarItem | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
power_setting() { power_saved_setting "${2:-vgs.power}" "$1"; }
# The scanner only sees the copy after the shared writer finishes all edits.
power_install_control() { # ID DIR
  local name="$1" dir="$2" tree="$sandbox/tree-$1"
  [[ $name =~ ^acme[.]power-[a-z]+$ && $dir == "$home/.config/vgshell/plugins/$name" &&
    ! -e $dir && ! -L $dir ]] || return 1
  mkdir -m 700 -- "$tree" &&
    cp -R -T -- "$repo/shell/plugins/vgs.power" "$tree/plugin" &&
    python3 -B "$repo/scripts/smoke/mutate.py" --power-control "$name" "$sandbox" &&
    mv -T -- "$tree/plugin" "$dir"
}

# Wake on LAN over the nmcli stand-in and the NetworkManager mock's wired
# fakes (scripts/smoke/fixtures/devices/network.py wired, unmanage and
# unwired). The stand-in lists two wired connections and a Wi-Fi one;
# wol-wired-a reads NetworkManager's default and wol-wired-b magic, as set
# outside VGS. It refuses each write of magic to wol-wired-a, as polkit
# does after a dismissed prompt, takes none on either, and answers no
# other call.
power_wol_net() { python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"; }
power_wol_presence() { ipc smoke statusValues "${power_id:-vgs.power}" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("ethernet")))'; }
power_nmcli_count() { device_calls nmcli | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
# power_wol_writes FROM: each connection Wake on LAN wrote since nmcli call
# FROM, with the values it wrote in their order.
power_wol_writes() { device_calls nmcli | py_reply 'import json,sys
out = {}
for c in json.load(sys.stdin)[int(sys.argv[1]):]:
    if c[:2] == ["connection", "modify"] and c[3:4] == ["802-3-ethernet.wake-on-lan"]:
        out.setdefault(c[2], []).append(c[4])
print(json.dumps(dict(sorted(out.items()))))' "$1"; }
# power_wol_written FROM: the connections written since nmcli call FROM.
power_wol_written() { power_wol_writes "$1" | py_reply 'import json,sys; print(json.dumps(sorted(json.load(sys.stdin))))'; }
# power_page_field KEY: whether Power's Settings tab draws the field of
# schema KEY, by its manifest label, anchored on a field with no condition
# as power_battery_fields is.
power_page_field() { ipc smoke itemTexts window vgs.settings Field | py_reply 'import json,re,sys
schema = json.load(open(sys.argv[1]))["schema"]
anchors = {s["label"].lower() for s in schema.values() if "shownWhen" not in s and "label" in s}
label = schema[sys.argv[2]]["label"].lower()
drawn = {t.lower() for row in json.load(sys.stdin) for t in row}
print(("shown" if label in drawn else "hidden") if anchors & drawn else "page-absent")' "$repo/shell/plugins/vgs.power/manifest.json" "$1"; }
power_wol_click() { power_pane_pick "Wake on LAN" Switch ""; }
# power_page_switch_click KEY: a click on the switch of schema KEY's field
# on Power's Settings tab, found by its manifest label.
power_page_switch_click() {
  local label
  label="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["schema"][sys.argv[2]]["label"])' "$repo/shell/plugins/vgs.power/manifest.json" "$1")" || return 1
  power_revealed "$(ipc smoke revealScopedText window vgs.settings Field "$label" Switch "")" || return 1
  click_scoped_in "window:Plugins" window vgs.settings Field "$label" Switch ""
}

power_wake_on_lan() {
  local base conn
  device_reply nmcli 0 $'wol-wired-a:802-3-ethernet\nwol-wifi:802-11-wireless\nwol-wired-b:802-3-ethernet' -t -f UUID,TYPE connection show
  device_reply nmcli 0 default -g 802-3-ethernet.wake-on-lan connection show wol-wired-a
  device_reply nmcli 0 magic -g 802-3-ethernet.wake-on-lan connection show wol-wired-b
  device_reply nmcli 4 "" connection modify wol-wired-a 802-3-ethernet.wake-on-lan magic
  for conn in wol-wired-a wol-wired-b; do device_reply nmcli 0 "" connection modify "$conn" 802-3-ethernet.wake-on-lan none; done
  expect "enabling vgs.power for Wake on LAN is allowed" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "with no wired device the service publishes ethernet absent" '"absent"' power_wol_presence
  expect "System Settings opens on Power's section for Wake on LAN" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted for Wake on LAN" '["vgs.power"]' window_panes
  expect "with no wired device the section draws no Wake on LAN field" hidden power_wol_field
  base="$(power_nmcli_count)" || { fail "power: the nmcli record is unreadable"; base=0; }
  power_wired_live=true
  power_wol_net wired >/dev/null || return
  expect_poll "with a wired device the service publishes ethernet present" '"present"' power_wol_presence
  expect_poll "with a wired device the section draws Wake on LAN off" off power_wol_field
  expect "Settings opens on Power's Settings tab with a wired device" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "with a wired device Settings draws Wake on LAN" shown power_page_field wakeOnLan
  power_page_switch_click wakeOnLan || fail "the click on Wake on LAN's Settings switch failed"
  expect_poll "a click on Wake on LAN's switch stores it on" true power_setting wakeOnLan
  expect_poll "the refused write shows under the Settings switch" error power_wol_error vgs.settings
  expect "System Settings opens on the refused Wake on LAN write" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the refused write shows under the System Settings switch" error power_wol_error
  expect "Settings hides before the second Wake on LAN click" ok ipc shell hide window vgs.settings
  expect_poll "Settings unmaps before the second Wake on LAN click" 0 window_count Plugins
  # The error is published once the pass ends, so every write before it,
  # those the devices' arrival would have made included, is on record.
  expect "nothing is written before the switch is set, and on writes magic only where a connection holds another value" \
    '{"wol-wired-a": ["magic"]}' power_wol_writes "$base"
  base="$(power_nmcli_count)" || { fail "power: the nmcli record is unreadable"; base=0; }
  power_wol_click || fail "the second click on Wake on LAN's switch failed"
  expect_poll "a second click stores Wake on LAN off" false power_setting wakeOnLan
  expect_poll "a pass the stand-in takes clears the System Settings error" clear power_wol_error
  expect "off writes none to each wired connection and nothing to the Wi-Fi one" \
    '{"wol-wired-a": ["none"], "wol-wired-b": ["none"]}' power_wol_writes "$base"
  expect_poll "the section draws Wake on LAN off again" off power_wol_field
  expect "Settings opens on Power's Settings tab after the successful write" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "with a wired device Settings draws Wake on LAN" shown power_page_field wakeOnLan
  expect_poll "a pass the stand-in takes clears the Settings error" clear power_wol_error vgs.settings
  power_wol_net unmanage >/dev/null || fail "power: the mock marks its wired devices unmanaged"
  expect_poll "with only unmanaged wired devices the service publishes ethernet absent" '"absent"' power_wol_presence
  expect_poll "with only unmanaged wired devices Settings draws no Wake on LAN" hidden power_page_field wakeOnLan
  expect_poll "with only unmanaged wired devices the section draws no Wake on LAN" hidden power_wol_field
  expect "the Settings window hides after Wake on LAN" ok ipc shell hide window vgs.settings
  expect "System Settings hides after Wake on LAN" ok ipc shell hide window vgs.system
  expect "disabling vgs.power after Wake on LAN is allowed" ok ipc shell setPluginEnabled vgs.power false

  # Control: acme.power-wol counts a wired device NetworkManager does not
  # manage and, with the setting never set, writes at its first reading and
  # at each device change, whichever comes first once nmcli is scanned, so
  # the presence, field and write readers above see what they rule out.
  power_install_control acme.power-wol "$power_wol_dir"
  base="$(power_nmcli_count)" || { fail "power: the nmcli record is unreadable"; base=0; }
  rescan "rescan after adding the Wake on LAN fixture answers ok"
  expect "enabling the Wake on LAN fixture is allowed" ok ipc shell setPluginEnabled acme.power-wol true
  power_id=acme.power-wol
  expect_poll "control: with only unmanaged wired devices the fixture publishes ethernet present" '"present"' power_wol_presence
  expect_poll "control: with the setting never set the fixture writes each wired connection" '["wol-wired-a", "wol-wired-b"]' power_wol_written "$base"
  expect "System Settings opens on the fixture's section" ok ipc shell summon window vgs.system '{"pane":"acme.power-wol"}'
  expect_poll "control: with only unmanaged wired devices the fixture's section draws Wake on LAN" off power_wol_field acme.power-wol
  expect "System Settings hides after the fixture's section" ok ipc shell hide window vgs.system
  unset power_id
  expect "disabling the Wake on LAN fixture is allowed" ok ipc shell setPluginEnabled acme.power-wol false
  power_move_away "$power_wol_dir"
  power_wol_net unwired >/dev/null || return
  power_wired_live=false
  rescan "rescan after removing the Wake on LAN fixture answers ok"
}

power_idle_outputs() { # true|false: every nested output has this status
  hypr -j monitors | py_reply 'import json,sys
rows = json.load(sys.stdin)
print(bool(rows) and all(row.get("dpmsStatus") is (sys.argv[1] == "true") for row in rows))' "$1"
}
power_idle_watches() { ipc shell lent | py_reply 'import json,sys
print(json.dumps(sorted(row["timeout"] for row in json.load(sys.stdin)["idle"] if row["id"] == "vgs.power")))'; }
power_idle_watch_state() { ipc shell lent | py_reply 'import json,sys
print(json.dumps(sorted([[row["timeout"], row["idle"]] for row in json.load(sys.stdin)["idle"] if row["id"] == "vgs.power"])))'; }
power_cover_placement() { ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["cover"]["placement"])'; }
power_logind_watch_count() { [[ -s $power_gdbus_calls ]] && py_reply 'import json,sys
runs=[json.loads(line) for line in sys.stdin]
watches=[run for run in runs if run[:1] == ["monitor"] and "org.freedesktop.login1" in run]
print(len(watches) if all("--system" in run and not {"--session", "--address"}.intersection(run) for run in watches) else "wrong-bus")' <"$power_gdbus_calls" || echo 0; }
# Reopen for every poll: redirecting expect_poll itself shares an EOF
# offset across its retries and counts only later appends.
power_prepare_sleep_count() { wc -l <"$power_prepare_sleep_signals"; }
power_idle_calls() { wc -l <"${1:-$sandbox/power-idle.calls}"; } # [FILE]: every DPMS dispatch
# The requests shell/Core/Dispatch.js builds for displayPower, asked of it
# under node once at row start so the count follows its forms: the Lua and
# classic display-on requests, then the Lua display-off. Both stay empty
# unless the read succeeds, and power_idle_on_calls then refuses to count.
power_display_on=()
power_display_off=""
power_display_read() {
  local text lines
  text="$("$node_bin" -e 'const D = require(process.argv[1]).load(process.argv[2]);
for (const [state, lua] of [["on", true], ["on", false], ["off", true]]) {
  const r = D.request("displayPower", [state], lua);
  if (!r.ok) { process.stderr.write(r.error + "\n"); process.exit(2); }
  console.log(r.request);
}' "$repo/bin/lib/qml-library.js" "$repo/shell/Core/Dispatch.js")" || return 1
  mapfile -t lines <<<"$text"
  [[ ${#lines[@]} == 3 && -n ${lines[0]} && -n ${lines[1]} && -n ${lines[2]} ]] || return 1
  power_display_on=("${lines[0]}" "${lines[1]}")
  power_display_off="${lines[2]}"
}
# [FILE]: display-on dispatches only. An idle watch's display-off never
# counts. grep -c prints 0 and exits 1 when no line matches; 2 is a failed read.
power_idle_on_calls() {
  (( ${#power_display_on[@]} == 2 )) || return 1
  grep -c -x -F -e "${power_display_on[0]}" -e "${power_display_on[1]}" -- "${1:-$sandbox/power-idle.calls}" || (( $? == 1 ))
}
power_idle_no_dispatch_for() { # MILLISECONDS COUNTER [FILE]: negative window, sampled every 0.2 s and at least once
  local before current deadline
  before="$("${@:2}")" || return 1
  deadline=$(( $(now_ms) + $1 ))
  while :; do
    current="$("${@:2}")" || return 1
    [[ $current == "$before" ]] && (( $(now_ms) < deadline )) || break
    sleep 0.2
  done
  echo "$current"
}
power_idle_locked() { ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["lock"]["secure"]))'; }
power_idle_lock_inputs() { ipc smoke readInstance window vgs.settings plugins | py_reply 'import json,sys
row = next((row for row in json.load(sys.stdin) if row["id"] == "vgs.lock"), {})
settings = row.get("settings", {})
print(json.dumps([settings.get("idleLockSeconds"), settings.get("lockBeforeSleep")]))'; }
power_idle_set() { # PLUGIN KEY JSON_VALUE: the production Settings writer
  ipc smoke invokeInstanceArgs window vgs.settings writeSetting "{\"args\":[\"$1\",\"$2\",$3]}"
}
power_idle_stays_on() { # MILLISECONDS: absence over a timer window
  local deadline=$(( $(now_ms) + $1 )) state
  while (( $(now_ms) < deadline )); do
    state="$(power_idle_outputs true)" || return 1
    [[ $state == True ]] || { echo "$state"; return; }
    sleep 0.2
  done
  echo True
}

power_sleep_calls() {
  if [[ ! -s $power_gdbus_calls ]]; then echo '[]'; return; fi
  py_reply 'import json,sys
methods = {"org.freedesktop.login1.Manager." + name for name in ("Suspend", "Hibernate", "SuspendThenHibernate")}
runs = [json.loads(line) for line in sys.stdin]
print(json.dumps([run for run in runs if any(word in methods for word in run)]))' <"$power_gdbus_calls"
}
power_sleep_count() { power_sleep_calls | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
power_sleep_choices() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.dumps([row["value"] for row in json.load(sys.stdin).get("sleepActions", [])]))'; }
power_sleep_presence() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin).get("hibernate", "unreported"))'; }
power_button_choices() { ipc smoke statusValues vgs.power | py_reply 'import json,sys
s=json.load(sys.stdin); print(json.dumps([[v["value"] for v in s.get(key, [])] for key in ("keyActions", "lidActions")]))'; }
power_button_action() { ipc smoke statusValues vgs.power | py_reply 'import json,sys
s=json.load(sys.stdin).get(sys.argv[1], {}); print(json.dumps([s.get("action", False), s.get("actionValue")]))' "${1:-powerKey}"; }
power_button_override() { if [[ -e $devices_system_root/etc/systemd/logind.conf.d/60-vgs-power-key.conf || -L $devices_system_root/etc/systemd/logind.conf.d/60-vgs-power-key.conf ]]; then echo present; else echo absent; fi; }
power_button_live() { system_logind_status | py_reply 'import json,sys; print(json.load(sys.stdin)["power-key"]["value"])'; }
power_buttons_check() {
  local action_failures hash
  local override="$devices_system_root/etc/systemd/logind.conf.d/60-vgs-power-key.conf"
  local record="$devices_system_root/var/lib/vgshell/system/power-key"
  expect "Settings opens Power's saved button choices" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "the default power button choice needs no Apply" '[false, null]' power_button_action
  expect_poll "an input lid exposes its Settings field" shown power_sleep_field vgs.settings lidAction
  terminal_stand_in
  terminal_ready "power button choice"
  forget_record
  settings_press --type Select "Shut down" Field "Power button" || fail "the power button choice did not open"
  type_keys -k Home -k Down -k Return || fail "choosing Sleep for the power button failed"
  expect_poll "choosing Sleep saves suspend" '"suspend"' power_setting powerKeyAction
  expect_poll "the saved change offers Apply with its current value" '[true, "suspend"]' power_button_action
  expect "saving a choice alone opens no root terminal" absent recorded
  expect "saving a choice leaves the fake live policy alone" poweroff power_button_live
  expect "saving a choice writes no privileged override" absent power_button_override
  hold_runs
  action_failures="$failures"
  settings_press --type Button Apply Field "Power button choice" || fail "the Apply press failed"
  expect_poll "Apply opens the existing core TUI with the saved suspend value" \
    "$(core_words core/system "System setup" org.vgs.tui system apply power-key suspend)" recorded
  expect_poll "the saved choice terminal stays live until released" busy key_idle core/system
  if ((failures != action_failures)); then release_runs; return; fi
  # The terminal only records argv. Plant the new property for the re-probe;
  # no root operation or real logind reload runs in this row.
  device_reply systemctl 0 suspend show-session --property=HandlePowerKey --value --no-pager
  release_runs
  expect_run_end "the button choice core/system run ends" core/system
  expect_poll "terminal completion refreshes the core's applied button policy" '"suspend"' lent system.steps.power-key.value
  expect_poll "fresh applied state withdraws Apply" '[false, null]' power_button_action
  settings_details
  expect_poll "Details reports the applied power button choice read-only" '"Sleep"' \
    ipc smoke readMatchingDescendant window vgs.settings StatusLine label "Power button applied" text
  settings_tab_click Settings || fail "the click on Power's Settings tab failed"
  expect_poll "the saved button controls return to Settings" Settings settings_tab_text
  forget_record
  settings_press --type Select "Sleep" Field "Power button" || fail "the saved power button choice did not open"
  type_keys -k Home -k Return || fail "reselecting Shut down for the power button failed"
  expect_poll "reselecting Shut down saves the explicit poweroff value" '"poweroff"' power_setting powerKeyAction
  expect_poll "the default power button choice remains applicable" '[true, "poweroff"]' power_button_action
  settings_press --type Select "Sleep" Field "Close the lid" || fail "the lid choice did not open"
  type_keys -k End -k Return || fail "choosing Do nothing for the lid failed"
  expect_poll "choosing Do nothing saves ignore for the lid" '"ignore"' power_setting lidAction
  expect_poll "the saved lid choice offers Apply" '[true, "ignore"]' power_button_action lidSwitch
  settings_press --type Select "Do nothing" Field "Close the lid" || fail "the saved lid choice did not open"
  type_keys -k Home -k Return || fail "reselecting Sleep for the lid failed"
  expect_poll "reselecting Sleep saves the explicit suspend value" '"suspend"' power_setting lidAction
  expect_poll "the default lid choice matches its live value" '[false, null]' power_button_action lidSwitch
  expect "reselecting the defaults opens no root terminal" absent recorded
  expect "reselecting the defaults leaves the applied power button choice alone" suspend power_button_live
  expect "reselecting the defaults writes no privileged override" absent power_button_override
  # Plant just the owned-file and live-policy disagreement a failed
  # reload leaves. The stand-in terminal still only records argv.
  mkdir -p -- "${override%/*}" "${record%/*}"
  (set -o noclobber; printf '[Login]\nHandlePowerKey=suspend\n' >"$override")
  hash="$(sha256sum -- "$override")" || { fail "the fake Power override could not be hashed"; return 1; }
  (set -o noclobber; printf 'uid=%s\nvalue=suspend\ndropin=%s\n' "$UID" "${hash%% *}" >"$record")
  system_logind_fixture
  expect "Power requests a fresh policy reading" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","keyActions"]}'
  expect_poll "the core reports the default live with policy still to reconcile" '"reconcile"' lent system.steps.power-key.reason
  expect "the ready default is live before recovery" poweroff power_button_live
  expect_poll "the matching live value still offers Apply for owned recovery" '[true, "poweroff"]' power_button_action
  hold_runs
  action_failures="$failures"
  settings_press --type Button Apply Field "Power button choice" || fail "the default Apply press failed"
  expect_poll "Apply sends the explicit default through the existing core TUI" \
    "$(core_words core/system "System setup" org.vgs.tui system apply power-key poweroff)" recorded
  expect_poll "the default choice terminal stays live until released" busy key_idle core/system
  power_unlink "$override"
  power_unlink "$record"
  if ((failures != action_failures)); then release_runs; return; fi
  release_runs
  expect_run_end "the default button choice core/system run ends" core/system
  expect_poll "default completion refreshes the core's reconciled button policy" '"live"' lent system.steps.power-key.reason
  expect_poll "the restored default matches without Apply" '[false, null]' power_button_action
  settings_page_close vgs.power
}
power_sleep_problem() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; value=json.load(sys.stdin).get("sleepProblem"); print("reported" if isinstance(value,str) and value.strip() else "clear")'; }
power_sleep_field() { # PLUGIN KEY: a drawn field, with the timer anchoring the page
  ipc smoke itemValues window "$1" Field label,visible | py_reply 'import json,sys
schema = json.load(open(sys.argv[1]))["schema"]
shown = {row["label"].casefold() for row in json.load(sys.stdin) if row["visible"]}
print("page-absent" if schema["sleepAfterSeconds"]["label"].casefold() not in shown else "shown" if schema[sys.argv[2]]["label"].casefold() in shown else "hidden")' "$repo/shell/plugins/vgs.power/manifest.json" "$2"
}
power_sleep_no_call_for() { # MILLISECONDS: timer wiring only, sampled every 0.2 s
  local before current deadline
  before="$(power_sleep_count)" || return
  current="$before"
  deadline=$(( $(now_ms) + $1 ))
  while (( $(now_ms) < deadline )); do
    current="$(power_sleep_count)" || return
    [[ $current == "$before" ]] || { echo "$current"; return; }
    sleep 0.2
  done
  echo "$current"
}

power_sleep_after_idle() {
  local config="$home/.config/vgshell/shell.json" before action method
  power_sleep_transport_ready || return 1
  cp -- "$config" "$sandbox/power-sleep-config.json"
  expect "Settings opens for the sleep setting" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  : >"$power_gdbus_calls"
  expect "Power enables behind its sleep transport fence" ok ipc shell setPluginEnabled vgs.power true
  expect "the display timer is Never during sleep checks" ok power_idle_set vgs.power displayOffSeconds 0
  expect_poll "only suspend is offered without hibernation support" '["suspend"]' power_sleep_choices
  expect_poll "button choices omit hibernate without a yes from logind" '[["poweroff", "suspend", "ignore"], ["suspend", "ignore"]]' power_button_choices
  expect_poll "hibernation support reads absent" absent power_sleep_presence
  expect_poll "Settings hides the unsupported action field" hidden power_sleep_field vgs.settings sleepAction
  expect "System Settings opens the Sleep section" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the pane hides the unsupported action field" hidden power_sleep_field vgs.power sleepAction
  expect "the System window hides before timer checks" ok ipc shell hide window vgs.system
  expect "the default Never creates no idle watch" '[]' power_idle_watches
  expect "Never makes no sleep call past the short timeout" 0 power_sleep_no_call_for 3000
  type_keys -k Shift_L || fail "the sleep check's nested input failed"
  expect "Stay awake turns on over the idle sleep watch" ok ipc vgs.power invoke stay-awake on
  expect "sleep accepts a two-second idle time" ok power_idle_set vgs.power sleepAfterSeconds 2
  expect_poll "sleep holds exactly one two-second watch" '[2]' power_idle_watches
  expect "Stay awake prevents idle sleep past its deadline" 0 power_sleep_no_call_for 3000
  expect "Switching off releases the idle sleep watch" ok ipc vgs.power invoke stay-awake off
  expect_poll "the first idle period makes one sleep request" 1 power_sleep_count
  expect "suspend uses the exact system-bus noninteractive logind request" '[["call", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1", "--method", "org.freedesktop.login1.Manager.Suspend", "false"]]' power_sleep_calls
  expect "one idle period never repeats its sleep request" 1 power_sleep_no_call_for 2500
  type_keys -k Shift_L || fail "the next sleep period's nested input failed"
  expect_poll "the next idle period makes the second sleep request" 2 power_sleep_count
  expect "Never can stop the sleep watch" ok power_idle_set vgs.power sleepAfterSeconds 0
  expect_poll "Never disposes the sleep watch" '[]' power_idle_watches
  expect "Never makes no later request" 2 power_sleep_no_call_for 3000

  expect "Power disables before hibernation capabilities change" ok ipc shell setPluginEnabled vgs.power false
  printf 'yes\n' >"$power_sleep_replies/CanHibernate"
  printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "Power reads the hibernation-capable stand-in" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "each yes capability offers its action" '["suspend", "hibernate", "suspend-then-hibernate"]' power_sleep_choices
  expect_poll "button choices offer hibernate only after logind answers yes" '[["poweroff", "suspend", "hibernate", "ignore"], ["suspend", "hibernate", "ignore"]]' power_button_choices
  expect_poll "hibernation support reads present" present power_sleep_presence
  expect_poll "Settings shows the supported action field" shown power_sleep_field vgs.settings sleepAction
  expect "the pane opens with hibernation supported" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the pane shows the supported action field" shown power_sleep_field vgs.power sleepAction
  expect "the pane hides before the remaining idle periods" ok ipc shell hide window vgs.system
  for action in hibernate suspend-then-hibernate; do
    if [[ $action == hibernate ]]; then method=Hibernate; else method=SuspendThenHibernate; fi
    expect "the supported $action value is stored" ok power_idle_set vgs.power sleepAction "\"$action\""
    : >"$power_gdbus_calls"
    type_keys -k Shift_L || fail "the $action period's nested input failed"
    expect "the $action sleep watch starts" ok power_idle_set vgs.power sleepAfterSeconds 2
    expect_poll "the $action period makes one request" 1 power_sleep_count
    expect "$action uses its exact noninteractive logind method" "[[\"call\", \"--system\", \"--dest\", \"org.freedesktop.login1\", \"--object-path\", \"/org/freedesktop/login1\", \"--method\", \"org.freedesktop.login1.Manager.$method\", \"false\"]]" power_sleep_calls
    expect "the $action watch stops between cases" ok power_idle_set vgs.power sleepAfterSeconds 0
  done
  # A saved method can outlive its capability. Both existing field owners
  # must keep that choice repairable without choosing a substitute.
  for action in hibernate suspend-then-hibernate; do
    expect "the supported $action is saved before capability loss" ok power_idle_set vgs.power sleepAction "\"$action\""
    printf 'no\n' >"$power_sleep_replies/CanHibernate"
    printf 'no\n' >"$power_sleep_replies/CanSuspendThenHibernate"
    expect "the existing choices refresh reads $action capability loss" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
    expect_poll "only Suspend is supported after $action capability loss" '["suspend"]' power_sleep_choices
    expect "capability loss preserves the saved $action" "\"$action\"" power_setting sleepAction
    expect_poll "Settings keeps the unsupported $action repairable" shown power_sleep_field vgs.settings sleepAction
    expect "the pane opens on the unsupported $action" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
    expect_poll "the pane keeps the unsupported $action repairable" shown power_sleep_field vgs.power sleepAction
    expect "the pane hides before the unsupported $action idle period" ok ipc shell hide window vgs.system
    : >"$power_gdbus_calls"
    type_keys -k Shift_L || fail "the unsupported $action period's nested input failed"
    expect "the unsupported $action idle period starts" ok power_idle_set vgs.power sleepAfterSeconds 2
    expect_poll "the unsupported $action publishes a plain refusal" reported power_sleep_problem
    expect "no method substitutes for the unsupported $action" 0 power_sleep_no_call_for 2500
    expect "the refused $action remains saved" "\"$action\"" power_setting sleepAction
    expect "Never stops the unsupported $action period" ok power_idle_set vgs.power sleepAfterSeconds 0
    if [[ $action == hibernate ]]; then
      expect "the pane opens to repair the unsupported $action" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
      power_pane_pick "Sleep action" Select "Saved choice" || fail "the unsupported $action chooser does not open in the pane"
      expect_poll "the pane's existing sleep chooser opens" True power_pane_list_open
    else
      expect "Settings hides before mapping its repair above the pane" ok ipc shell hide window vgs.settings
      expect_poll "the old Settings window unmaps before repair" 0 window_count Plugins
      expect "the pane opens beside Settings' repair" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
      expect_poll "the pane maps before the new Settings window" 1 window_count "System Settings"
      expect "Settings opens to repair the unsupported $action" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
      expect_poll "the new Settings window maps above the pane" 1 window_count Plugins
      settings_press --type Select "Saved choice" Field "Sleep action" || fail "the unsupported $action chooser does not open in Settings"
      expect_poll "Settings' existing sleep chooser opens" true ipc smoke readMatchingDescendant window vgs.settings Select currentText "Saved choice" listOpen
    fi
    type_keys -k Home -k Return || fail "the explicit supported sleep choice failed"
    expect_poll "the explicit choice replaces $action with Suspend" '"suspend"' power_setting sleepAction
    expect_poll "Settings hides the repaired supported sleep choice" hidden power_sleep_field vgs.settings sleepAction
    expect_poll "the pane hides the repaired supported sleep choice" hidden power_sleep_field vgs.power sleepAction
    expect "the pane hides before the repaired sleep period" ok ipc shell hide window vgs.system
    : >"$power_gdbus_calls"
    type_keys -k Shift_L || fail "the repaired $action period's nested input failed"
    expect "the explicitly repaired sleep period starts" ok power_idle_set vgs.power sleepAfterSeconds 2
    expect_poll "the explicit supported repair makes one request" 1 power_sleep_count
    expect "the explicit repair requests only noninteractive Suspend" '[["call", "--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1", "--method", "org.freedesktop.login1.Manager.Suspend", "false"]]' power_sleep_calls
    expect "Never stops the repaired sleep period" ok power_idle_set vgs.power sleepAfterSeconds 0
    printf 'yes\n' >"$power_sleep_replies/CanHibernate"
    printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
    expect "the existing refresh restores supported sleep choices" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
    expect_poll "the stand-in supports all sleep actions again" '["suspend", "hibernate", "suspend-then-hibernate"]' power_sleep_choices
  done
  : >"$power_sleep_refuse"
  expected_errors+=('power: sleep request exit=1$')
  : >"$power_gdbus_calls"
  type_keys -k Shift_L || fail "the refused period's nested input failed"
  expect "the refused sleep period starts" ok power_idle_set vgs.power sleepAfterSeconds 2
  expect_poll "the stand-in refuses one sleep request" 1 power_sleep_count
  expect_poll "the refused request publishes a plain status line" reported power_sleep_problem
  expect "a refusal never retries in the same idle period" 1 power_sleep_no_call_for 2500
  type_keys -k Shift_L || fail "the refusal retry's nested input failed"
  expect_poll "the next idle period tries the refused request again" 2 power_sleep_count
  expect "Power disables after the sleep checks" ok ipc shell setPluginEnabled vgs.power false
  expect_poll "unloading Power releases its sleep watch" '[]' power_idle_watches
  before="$(power_sleep_count)" || return
  expect "a disposed sleep watch makes no request" "$before" power_sleep_no_call_for 2500
  power_unlink "$power_sleep_refuse"
  printf 'no\n' >"$power_sleep_replies/CanHibernate"
  printf 'no\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "Settings closes after the sleep checks" ok ipc shell hide window vgs.settings
  cp -- "$sandbox/power-sleep-config.json" "$config.power-sleep"
  mv -T -- "$config.power-sleep" "$config"
  expect_poll "the sleep checks restore Power disabled" False plugin_enabled vgs.power
}

# The plugins row installs the fixture. A standalone Power run has no
# fixture to disable, but a listed fixture must still release the lock.
power_release_probe() {
  local enabled
  enabled="$(plugin_enabled acme.probe)" || enabled=unreadable
  case "$enabled" in
    True|False) expect "$1" ok ipc shell setPluginEnabled acme.probe false ;;
    absent) ok "the capability fixture is absent" ;;
    *) fail "the capability fixture's enabled state is unreadable: $enabled" ;;
  esac
}

power_display_off() {
  local config="$home/.config/vgshell/shell.json" before count
  cp -- "$config" "$sandbox/power-idle-config.json"
  # Set the disabled lock's test inputs before enabling it, so its real
  # before-sleep helper never starts. All other saved values return below.
  jq '.plugins = ((.plugins // [] | map(select(.id != "vgs.lock"))) + [{"id":"vgs.lock","idleLockSeconds":2,"lockBeforeSleep":false}])' "$config" >"$config.power-idle"
  mv -T -- "$config.power-idle" "$config"
  expect "Settings opens for the display-off setting" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "the disabled lock reads its test inputs before the next write" '[2, false]' power_idle_lock_inputs
  : >"$power_gdbus_calls"
  expect "Power enables for display-off checks" ok ipc shell setPluginEnabled vgs.power true
  expect "Stay awake turns on with display and locking defaults" ok ipc vgs.power invoke stay-awake on
  expect_poll "Power owns one gdbus monitor of logind" 1 power_logind_watch_count
  expect_poll "Power holds its default idle watch" '[450]' power_idle_watches
  expect "display off accepts a custom two-second timeout" ok power_idle_set vgs.power displayOffSeconds 2
  expect_poll "the new setting replaces the normal watch" '[2]' power_idle_watches
  cat >"$shim/hyprctl.power-idle" <<EOF_IDLE
#!/usr/bin/env bash
if [[ \${1:-} == dispatch && \${2:-} == *dpms* ]]; then
  printf '%s\n' "\$2" >>"$sandbox/power-idle.calls"
  if [[ -e "$sandbox/power-idle.drop" ]]; then echo ok; exit 0; fi
fi
exec "$hyprctl_bin" "\$@"
EOF_IDLE
  chmod 755 "$shim/hyprctl.power-idle"
  : >"$sandbox/power-idle.calls"
  : >"$sandbox/power-idle.drop"
  shim_hyprctl power-idle
  type_keys -k Shift_L || fail "the display-off control's nested input failed"
  expect_poll "control: the idle watch reaches the dropped DPMS transport" 1 power_idle_calls
  (
    failures=0
    expect "control: a dropped off request fails the output assertion" True power_idle_outputs false
    printf 'control-failures=%s\n' "$failures"
  ) >"$sandbox/power-idle-control.log"
  count="$(sed -n 's/^control-failures=//p' "$sandbox/power-idle-control.log")"
  expect "control: the output assertion detects the dropped off request once" 1 printf '%s' "$count"
  power_unlink "$sandbox/power-idle.drop"
  type_keys -k Shift_L || fail "the normal display-off nested input failed"
  expect "every nested output stays on before the two-second timeout" True power_idle_stays_on 1000
  expect_poll "two seconds without input turn every nested output off" True power_idle_outputs false
  type_keys -k Shift_L || fail "the display-off nested wake key failed"
  expect_poll "a nested key wakes every output through Hyprland" True power_idle_outputs true
  # Equal stage times exercise the real Cover/lock boundary. The ordinary
  # deadline is shortened, but stays beyond lock plus the short delay.
  rm -rf -- "$home/.config/vgshell/plugins/acme.cover"
  install_plugin_copy acme.cover acme.cover Cover
  rescan "rescan after adding the display-off cover fixture answers ok"
  expect "the display-off cover fixture enables" ok ipc shell setPluginEnabled acme.cover true
  expect "the cover starts at the lock's two-second timeout" ok power_idle_set acme.cover seconds 2
  expect "the ordinary display-off deadline is beyond the short locked delay" ok power_idle_set vgs.power displayOffSeconds 18
  power_release_probe "the capability fixture releases its exclusive lock for Cover"
  expect "the lock enables for the equal-time Cover checks" ok ipc shell setPluginEnabled vgs.lock true
  type_keys -k Shift_L || fail "the equal-time cover's nested input failed"
  expect_poll "equal lock and screensaver times hold Cover inside the lock" secure power_cover_placement
  expect_poll "Cover leaves only the ordinary display-off watch" '[18]' power_idle_watches
  expect "Cover keeps outputs lit past the short locked delay" True power_idle_stays_on 11000
  expect_poll "the ordinary idle deadline turns every covered output off" True power_idle_outputs false
  expect_poll "display off ends Cover" none power_cover_placement
  expect "display off leaves the session locked" true power_idle_locked
  type_keys -k Shift_L || fail "the covered display-off nested wake failed"
  expect_poll "waking after Cover lights every output" True power_idle_outputs true
  expect "waking after Cover keeps the session locked" true power_idle_locked
  expect_poll "waking after Cover shows the locked session with no Cover" none power_cover_placement
  expect "the probe releases the lock before the input-during-Cover check" ok ipc smoke sessionUnlock
  expect "the normal idle watch can be set beyond the locked delay" ok power_idle_set vgs.power displayOffSeconds 600
  type_keys -k Shift_L || fail "the input-during-Cover idle start failed"
  expect_poll "equal times start a new Cover for the input check" secure power_cover_placement
  expect_poll "the new Cover again holds no short locked watch" '[600]' power_idle_watches
  type_keys -k Shift_L || fail "the input that ends Cover failed"
  expect_poll "input ends Cover" none power_cover_placement
  expect "the input leaves the session locked" true power_idle_locked
  expect_poll "the input starts the short locked watch" '[[10, false], [600, false]]' power_idle_watch_state
  expect "outputs stay lit before the short delay from Cover's ending input" True power_idle_stays_on 8000
  expect_poll "the short delay after Cover's ending input turns outputs off" True power_idle_outputs false
  expect "the cover fixture disables after its display checks" ok ipc shell setPluginEnabled acme.cover false
  rm -rf -- "$home/.config/vgshell/plugins/acme.cover"
  rescan "rescan after removing the display-off cover fixture answers ok"
  expect "the probe releases the lock after the Cover checks" ok ipc smoke sessionUnlock
  type_keys -k Shift_L || fail "the non-Cover lock's nested wake failed"
  power_release_probe "the capability fixture releases any exclusive lock"
  expect "the idle lock enables without its sleep helper" ok ipc shell setPluginEnabled vgs.lock true
  type_keys -k Shift_L || fail "the idle lock's nested input failed"
  expect_poll "the idle lock locks the nested session" true power_idle_locked
  expect "the idle lock stops repeating during the display checks" ok power_idle_set vgs.lock idleLockSeconds 0
  expect_poll "locking adds the fixed ten-second watch beside the normal one" '[10, 600]' power_idle_watches
  expect "the lock does not turn outputs off before its ten-second delay" True power_idle_stays_on 8000
  expect_poll "ten seconds after the idle lock every output reads off" True power_idle_outputs false
  type_keys -k Shift_L || fail "the first locked nested wake key failed"
  expect_poll "input while locked wakes all outputs" True power_idle_outputs true
  expect "the waking input leaves the nested session securely locked" true power_idle_locked
  expect "the locked session stays lit during the first part of its delay" True power_idle_stays_on 6000
  type_keys -k Shift_L || fail "the second locked nested input failed"
  expect "new locked input restarts the delay past the original deadline" True power_idle_stays_on 8000
  expect_poll "ten seconds after the last locked input every output reads off again" True power_idle_outputs false
  expect "the short display-off watch is set again before resume" ok power_idle_set vgs.power displayOffSeconds 2
  expect_poll "the reset display and locked watches start fresh" '[[2, false], [10, false]]' power_idle_watch_state
  expect_poll "both Power watches have reached idle before the resume event" '[[2, true], [10, true]]' power_idle_watch_state
  : >"$power_prepare_sleep_signals"
  : >"$power_prepare_sleep_1"
  expect_poll "PrepareForSleep(false) lights every nested output" True power_idle_outputs true
  expect_poll "resume replaces both Power watches with fresh idle counts" '[[2, false], [10, false]]' power_idle_watch_state
  expect_poll "the logind stand-in sent its first resume line" 1 power_prepare_sleep_count
  expect "the display-off timeout allows the second resume readbacks" ok power_idle_set vgs.power displayOffSeconds 10
  expect_poll "both Power watches reach idle again before the second resume" '[[10, true], [10, true]]' power_idle_watch_state
  # Light the nested outputs without input, leaving both watches idle.
  # Only a consumed resume can reset them in the following assertions.
  expect "the nested compositor lights outputs before the second resume" ok hypr dispatch "${power_display_on[0]-}"
  expect_poll "every output is already on before the second resume" True power_idle_outputs true
  expect "lighting the outputs leaves both watches idle" '[[10, true], [10, true]]' power_idle_watch_state
  before="$(power_idle_on_calls)"
  : >"$power_prepare_sleep_2"
  expect_poll "the logind stand-in sent its second resume line" 2 power_prepare_sleep_count
  expect_poll "the second resume replaces both watches again" '[[10, false], [10, false]]' power_idle_watch_state
  expect_poll "the second resume keeps every output lit" True power_idle_outputs true
  expect "a second resume with every output on sends no display-on dispatch" "$before" power_idle_no_dispatch_for 1000 power_idle_on_calls
  # The resumed watches can go idle within this span and send a display-off,
  # which the check must ignore; a second display-on it must still count.
  # Planted in a copy, since the shim's log is the run's evidence.
  cp -- "$sandbox/power-idle.calls" "$sandbox/power-idle-resume.calls"
  (
    failures=0
    all="$(power_idle_calls "$sandbox/power-idle-resume.calls")" || all=unread
    on="$(power_idle_on_calls "$sandbox/power-idle-resume.calls")" || on=unread
    printf '%s\n' "$power_display_off" >>"$sandbox/power-idle-resume.calls"
    expect "control: counting every dispatch fails a late idle display-off" "$all" power_idle_no_dispatch_for 0 power_idle_calls "$sandbox/power-idle-resume.calls"
    printf 'control-failures=%s\n' "$failures"
    expect "control: counting display-on dispatches passes a late idle display-off" "$on" power_idle_no_dispatch_for 0 power_idle_on_calls "$sandbox/power-idle-resume.calls"
    printf 'control-failures=%s\n' "$failures"
    printf '%s\n' "${power_display_on[0]-}" >>"$sandbox/power-idle-resume.calls"
    expect "control: counting display-on dispatches fails a duplicate display-on" "$on" power_idle_no_dispatch_for 0 power_idle_on_calls "$sandbox/power-idle-resume.calls"
    printf 'control-failures=%s\n' "$failures"
  ) >"$sandbox/power-idle-resume-control.log"
  count="$(sed -n 's/^control-failures=//p' "$sandbox/power-idle-resume-control.log" | paste -sd ' ')"
  expect "control: only the late display-off under every-dispatch counting and the duplicate display-on fail" "1 1 2" printf '%s' "$count"
  expect "both resumes use the original logind monitor" 1 power_logind_watch_count
  cat -- "$power_prepare_sleep_signals"
  expect "Never stops the idle watches after the second resume" ok power_idle_set vgs.power displayOffSeconds 0
  expect_poll "Never disposes both idle watches" '[]' power_idle_watches
  type_keys -k Shift_L || fail "the Never check's nested wake key failed"
  expect_poll "Never starts with every nested output on" True power_idle_outputs true
  before="$(power_idle_calls)"
  expect "Never keeps every locked output on past the locked timeout" True power_idle_stays_on 12000
  expect "Never sends no display-power request" "$before" power_idle_calls
  expect "the normal and locked watches return when Never is cleared" ok power_idle_set vgs.power displayOffSeconds 600
  expect_poll "both watches exist before unloading Power" '[10, 600]' power_idle_watches
  expect "Power can be disabled while locked" ok ipc shell setPluginEnabled vgs.power false
  expect_poll "unloading Power leaves no lent idle entry" '[]' power_idle_watches
  expect "the nested probe releases the lock without authentication" ok ipc smoke sessionUnlock
  expect "the lock plugin disables after the display checks" ok ipc shell setPluginEnabled vgs.lock false
  expect "Settings closes after the display checks" ok ipc shell hide window vgs.settings
  shim_hyprctl real
  power_unlink "$shim/hyprctl.power-idle"
  cp -- "$sandbox/power-idle-config.json" "$config.power-idle"
  mv -T -- "$config.power-idle" "$config"
  expect_poll "the display checks restore Power's enablement" False plugin_enabled vgs.power
}

power_stay_saved_off() {
  expect_poll "switching off saves Stay awake off" false power_setting stayAwakeOn "$1"
}

power_stay_click_panel() {
  local rect x y
  rect="$(ipc smoke namedGeometry panel vgs.power Switch power-stay-awake)" || return 1
  [[ $rect == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x + w / 2), int(y + h / 2))' "$rect") || return 1
  hover "$((x + 1))" "$y" && click "$x" "$y"
}

# Drive the shared switch in both surfaces. Check the live hold, its
# persistence, the bar indicator and release on critical battery or disable.
power_stay_awake() {
  power_stay_keep
  expect "before Stay awake vgs.power holds no hold" '[]' power_stay_holds
  expect "before Stay awake the widget draws no cup" '[]' power_cups
  expect "the Power panel opens for Stay awake" ok ipc shell summon panel vgs.power '{}'
  expect_poll "the flyout draws one Stay awake switch, off" '[false]' power_stay_switch panel
  power_stay_click_panel || fail "could not switch on from the flyout"
  expect_poll "switching on in the flyout holds the pause" '["vgs.power"]' power_stay_holds
  expect_poll "the flyout switch reads the published on state" '[true]' power_stay_switch panel
  expect_poll "with a battery the cup is the battery item's icon and its name" '[["Battery, Stay awake on", "coffee"]]' power_cups
  expect "switching on preserves other preferences" unchanged power_stay_file
  expect "the Power panel closes after Stay awake" ok ipc shell hide panel vgs.power

  stop_shell
  start_shell "$repo" "$sandbox/power-stay-restart.log"
  expect_poll "Stay awake returns after shell restart" true power_stay_status
  expect_poll "the restarted instance holds the pause" '["vgs.power"]' power_stay_holds
  power_stay_keep
  expect "System Settings opens on Power's section for Stay awake" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted for Stay awake" '["vgs.power"]' window_panes
  expect_poll "Power's section draws one Stay awake switch, on" '[true]' power_stay_switch window
  expect_poll "Power's section holds the keys before a click" true ipc smoke activeFocusIn window vgs.power
  click_scoped_in "window:System Settings" window vgs.power Field "Stay awake" Switch "" || fail "could not switch off from Power Settings"
  expect_poll "switching off in Power Settings releases the pause" '[]' power_stay_holds
  expect_poll "Power Settings shows the published off state" '[false]' power_stay_switch window
  power_stay_saved_off vgs.power
  expect_poll "the cup hides when Stay awake turns off" '[]' power_cups
  expect "switching off preserves other preferences" unchanged power_stay_file
  click_scoped_in "window:System Settings" window vgs.power Field "Stay awake" Switch "" || fail "could not switch on from Power Settings"
  expect_poll "switching on in Power Settings holds the pause" '["vgs.power"]' power_stay_holds
  expect "System Settings hides after Stay awake" ok ipc shell hide window vgs.system
  expect "a former duration is refused" 'refused: stay-awake="60" want=on|off' ipc vgs.power invoke stay-awake 60
  power_discharging 9.0 1200
  expect_poll "the service reads the critical level for Stay awake" 9 power_level
  expect_poll "a discharging battery at the critical level ends Stay awake" '[]' power_stay_holds
  expect "the critical end preserves other preferences" unchanged power_stay_file
  expect_poll "the critical end clears saved intent" false power_setting stayAwakeOn
  expect "turning on at the critical level is refused" "refused: stay-awake=battery-critical" ipc vgs.power invoke stay-awake on
  expect "the refused start holds nothing" '[]' power_stay_holds
  power_discharging 64.0 7200
  expect_poll "the service reads the battery again after the critical end" 64 power_level

  power_no_battery
  expect_poll "with no battery for Stay awake the widget draws the profile item" 1 power_item_count
  expect "Stay awake turns on with no battery" ok ipc vgs.power invoke stay-awake on
  expect_poll "with no battery the cup is the profile item's icon and its name" '[["Power profile, Stay awake on", "coffee"]]' power_cups
  expect "disabling vgs.power while it holds Stay awake is allowed" ok ipc shell setPluginEnabled vgs.power false
  expect_poll "disabling vgs.power ends its hold" '[]' power_stay_holds
  expect "enabling vgs.power after its hold is allowed" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "vgs.power built again publishes Stay awake off" false power_stay_status
  expect "vgs.power built again holds nothing" '[]' power_stay_holds
  expect "deliberate disable clears saved intent" false power_setting stayAwakeOn
  power_discharging 64.0 7200
  expect_poll "the service reads the battery again after Stay awake" 64 power_level
  check_unexpected_log "the Stay awake restart and critical release" "$instance_log"
}

# Core scope with the real Power hold and its real display/sleep watches.
# The existing dim/away fixtures observe stage callbacks without drawing or
# locking. Each option uses the same live monitors; no negative sleep
# result is inferred from a single immediate reading.
power_scope_state() { ipc shell lent | py_reply 'import json,sys
ids = {"acme.power-dim", "acme.power-away", "vgs.power"}
print(json.dumps(sorted([[r["stage"], r["idle"]] for r in json.load(sys.stdin)["idle"] if r["id"] in ids and r["stage"]])))'; }
power_scope_generations() { ipc shell lent | py_reply 'import json,sys
ids = {"acme.power-dim", "acme.power-away", "vgs.power"}
print(json.dumps(sorted([[r["stage"], r["generation"]] for r in json.load(sys.stdin)["idle"] if r["id"] in ids and r["stage"]])))'; }
power_stay_scope() {
  local config="$home/.config/vgshell/shell.json" displays locking wanted generations original_watches
  local defaults='[["dim", true], ["displayOff", true], ["lock", true], ["screensaver", true], ["sleep", false]]'
  cp -- "$config" "$sandbox/power-scope-config.json"
  original_watches="$(power_idle_watches)"
  power_stage_owners "$home/.config/vgshell/plugins"
  cat >"$power_dim_dir/Service.qml" <<'QML_SCOPE_DIM'
import QtQuick
Item {
    property var shell: null
    property bool registered: false
    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.idle.watch(2, () => {}, "dim");
    }
}
QML_SCOPE_DIM
  cat >"$power_away_dir/Service.qml" <<'QML_SCOPE_AWAY'
import QtQuick
Item {
    property var shell: null
    property bool registered: false
    onShellChanged: {
        if (shell === null || registered) return;
        registered = true;
        shell.idle.watch(2, () => {}, "screensaver");
        shell.idle.watch(2, () => {}, "lock");
    }
}
QML_SCOPE_AWAY
  rescan "the stage callback fixtures are rebuilt"
  expect "the dim callback fixture enables" ok ipc shell setPluginEnabled acme.power-dim true
  expect "the screensaver and lock callback fixture enables" ok ipc shell setPluginEnabled acme.power-away true
  expect "Settings opens for Stay awake scopes" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect "Stay awake takes one scope hold" ok ipc vgs.power invoke stay-awake on
  expect "display off uses the scope test's short time" ok power_idle_set vgs.power displayOffSeconds 2
  expect "sleep uses the scope test's short time" ok power_idle_set vgs.power sleepAfterSeconds 2
  generations="$(power_scope_generations)"
  while IFS='|' read -r displays locking wanted; do
    expect "Keep displays awake accepts $displays" ok power_idle_set vgs.power stayAwakeKeepDisplaysAwake "$displays"
    expect "Keep locking on accepts $locking" ok power_idle_set vgs.power stayAwakeKeepLockingOn "$locking"
    type_keys -k Shift_L || fail "the scope case's nested input failed"
    expect_poll "the scope displays=$displays locking=$locking selects only its named stages" "$wanted" power_scope_state
    expect "scope edits preserve all live watch generations" "$generations" power_scope_generations
    if [[ $displays == true ]]; then
      (
        failures=0
        expect "the default scope assertion rejects a display hold" "$defaults" power_scope_state
        printf 'control-failures=%s\n' "$failures"
      ) >"$sandbox/power-scope-control.log"
      expect "control: a display hold fails the default assertion once" 1 sed -n 's/^control-failures=//p' "$sandbox/power-scope-control.log"
      control_output "$sandbox/power-scope-control.log"
    fi
  done <<SCOPES
false|true|$defaults
true|true|[["dim", false], ["displayOff", false], ["lock", true], ["screensaver", false], ["sleep", false]]
false|false|[["dim", true], ["displayOff", true], ["lock", false], ["screensaver", true], ["sleep", false]]
SCOPES
  expect "the scope hold ends" ok ipc vgs.power invoke stay-awake off
  expect "Settings hides after scopes" ok ipc shell hide window vgs.settings
  expect "the dim callback fixture disables" ok ipc shell setPluginEnabled acme.power-dim false
  expect "the screensaver and lock callback fixture disables" ok ipc shell setPluginEnabled acme.power-away false
  power_move_away "$power_dim_dir"
  power_move_away "$power_away_dir"
  cp -- "$sandbox/power-scope-config.json" "$config.power-scope"
  mv -T -- "$config.power-scope" "$config"
  rescan "the scope fixtures and preferences return"
  expect_poll "Power acknowledges its original preferences before another write" "$original_watches" power_idle_watches
}

# Stay awake fixtures, each a copy of vgs.power with one edit, enabled
# while vgs.power is disabled. Controls: a service whose off request runs no
# disposer and one whose critical battery reading ends nothing each log
# the step they skip and keep the pause; one that writes its display-off
# time when switching on changes the other saved preferences.
power_stay_awake_controls() {
  power_install_control acme.power-noend "$power_noend_dir"
  expected_errors+=('power: control kept the hold at End$')
  rescan "rescan after adding the noend fixture answers ok"
  expect "enabling the noend fixture is allowed" ok ipc shell setPluginEnabled acme.power-noend true
  expect "the noend fixture takes Stay awake" ok ipc acme.power-noend invoke stay-awake on
  expect_poll "the noend fixture holds the pause" '["acme.power-noend"]' power_stay_holds
  expect "the noend fixture takes off" ok ipc acme.power-noend invoke stay-awake off
  expect_log "control: the noend fixture skips the disposer at End" 1 'power: control kept the hold at End$'
  expect "control: a service whose End runs no disposer keeps the pause" '["acme.power-noend"]' power_stay_holds
  expect "disabling the noend fixture is allowed" ok ipc shell setPluginEnabled acme.power-noend false
  expect_poll "disabling the noend fixture ends its hold" '[]' power_stay_holds
  power_move_away "$power_noend_dir"

  power_install_control acme.power-nosaveoff "$power_nosaveoff_dir"
  rescan "rescan after adding the nosaveoff fixture answers ok"
  expect "enabling the nosaveoff fixture is allowed" ok ipc shell setPluginEnabled acme.power-nosaveoff true
  expect "the nosaveoff fixture turns on" ok ipc acme.power-nosaveoff invoke stay-awake on
  expect_poll "the nosaveoff fixture saves the on state" true power_setting stayAwakeOn acme.power-nosaveoff
  expect_poll "the nosaveoff fixture holds the pause" '["acme.power-nosaveoff"]' power_stay_holds
  expect "the nosaveoff fixture turns off" ok ipc acme.power-nosaveoff invoke stay-awake off
  expect_poll "the nosaveoff fixture still releases the live pause" '[]' power_stay_holds
  (
    failures=0
    power_stay_saved_off acme.power-nosaveoff
    printf 'control-failures=%s\n' "$failures"
  ) >"$sandbox/power-stay-off-control.log" 2>&1
  expect "control: a missing off write fails the saved-off assertion once" 1 sed -n 's/^control-failures=//p' "$sandbox/power-stay-off-control.log"
  expect "control: the failed assertion observed the old on state" 1 grep -Fc -- 'switching off saves Stay awake off: got true want false' "$sandbox/power-stay-off-control.log"
  control_output "$sandbox/power-stay-off-control.log"
  expect "disabling the nosaveoff fixture is allowed" ok ipc shell setPluginEnabled acme.power-nosaveoff false
  power_move_away "$power_nosaveoff_dir"

  power_install_control acme.power-nocritical "$power_nocritical_dir"
  expected_errors+=('power: control kept the hold at critical$')
  rescan "rescan after adding the nocritical fixture answers ok"
  expect "enabling the nocritical fixture is allowed" ok ipc shell setPluginEnabled acme.power-nocritical true
  power_id=acme.power-nocritical
  expect_poll "the nocritical fixture reads the battery" 64 power_level
  expect "the nocritical fixture takes Stay awake" ok ipc acme.power-nocritical invoke stay-awake on
  expect_poll "the nocritical fixture holds the pause" '["acme.power-nocritical"]' power_stay_holds
  power_discharging 9.0 1200
  expect_log "control: the nocritical fixture skips the critical end" 1 'power: control kept the hold at critical$'
  expect "control: a service that ends nothing at the critical level keeps the pause" '["acme.power-nocritical"]' power_stay_holds
  power_discharging 64.0 7200
  expect_poll "the nocritical fixture reads the battery again" 64 power_level
  unset power_id
  expect "disabling the nocritical fixture is allowed" ok ipc shell setPluginEnabled acme.power-nocritical false
  expect_poll "disabling the nocritical fixture ends its hold" '[]' power_stay_holds
  power_move_away "$power_nocritical_dir"

  power_install_control acme.power-writes "$power_writes_dir"
  rescan "rescan after adding the writes fixture answers ok"
  expect "enabling the writes fixture is allowed" ok ipc shell setPluginEnabled acme.power-writes true
  power_stay_keep
  expect "the writes fixture takes Stay awake" ok ipc acme.power-writes invoke stay-awake on
  expect_poll "the writes fixture holds the pause" '["acme.power-writes"]' power_stay_holds
  expect "the writes fixture takes off" ok ipc acme.power-writes invoke stay-awake off
  expect_poll "the writes fixture ends the pause" '[]' power_stay_holds
  expect_poll "control: a service that writes its display-off time changes the user file" changed power_stay_file
  expect "disabling the writes fixture is allowed" ok ipc shell setPluginEnabled acme.power-writes false
  power_move_away "$power_writes_dir"
}

# The shipped lock's one Lock after time, edited from each of its three
# editors: Power's timeline row, Lock's own page and Screensaver's
# reference row. Each picks a custom time and Never as a user does, and the
# other two and the saved file read it. Then a value the owner refuses and
# a write the disk refuses, through the pane's idleSettings route and the
# Settings page's manager route, each draw the shared error under the row,
# report no success and change no setting. Power is on, with no
# screensaver stage owner on, so no Immediately is offered; times stay at
# 300 seconds or more, or Never, so the idle lock never fires here.
power_lock_shared() {
  local config="$home/.config/vgshell/shell.json" field reply settings
  cp -- "$config" "$sandbox/power-lock-config.json"
  # The lock's before-sleep helper never starts: its setting is off before
  # the lock is enabled. The saved file returns below.
  jq '.plugins = ((.plugins // [] | map(select(.id != "vgs.lock"))) + [{"id":"vgs.lock","idleLockSeconds":300,"lockBeforeSleep":false}])' "$config" >"$config.power-lock"
  mv -T -- "$config.power-lock" "$config"
  expect "Settings opens on Lock's page for the shared edits" ok ipc shell summon window vgs.settings '{"plugin":"vgs.lock","tab":"Settings/idleLockSeconds"}'
  expect_poll "the disabled lock reads its test inputs before it is enabled" '[300, false]' power_idle_lock_inputs
  expect "the lock enables for the shared edits" ok ipc shell setPluginEnabled vgs.lock true
  expect "Settings hides before the timeline's edits" ok ipc shell hide window vgs.settings
  expect "System Settings opens on Power's section for the shared edits" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted for the shared edits" '["vgs.power"]' window_panes
  expect_poll "the timeline's Lock after row reads the stored time, with no Immediately" '[[300, "", 0, "", "vgs.lock"]]' power_lock_editor window vgs.power

  # The list reads Never, the seven presets and Custom…, in that order.
  power_lock_choose "System Settings" vgs.system vgs.power "5 minutes" Down Down Down Down Down
  power_lock_custom vgs.power 330
  power_lock_seen "a custom time on the timeline" 330
  expect "Settings hides before the timeline's Never" ok ipc shell hide window vgs.settings
  power_lock_choose "System Settings" vgs.system vgs.power "Custom…" Up Up Up Up Up Up Up Up
  power_lock_seen "Never on the timeline" 0

  expect "Settings opens on Lock's page for its custom time" ok ipc shell summon window vgs.settings '{"plugin":"vgs.lock","tab":"Settings/idleLockSeconds"}'
  expect_poll "Settings shows Lock's field for its custom time" '"vgs.lock" "idleLockSeconds"' power_settings_reveal
  power_lock_choose Plugins vgs.settings vgs.settings Never Down Down Down Down Down Down Down Down
  power_lock_custom vgs.settings 86400
  power_lock_seen "a custom time on Lock's page" 86400
  expect "Settings opens on Lock's page for its Never" ok ipc shell summon window vgs.settings '{"plugin":"vgs.lock","tab":"Settings/idleLockSeconds"}'
  expect_poll "Settings shows Lock's field for its Never" '"vgs.lock" "idleLockSeconds"' power_settings_reveal
  power_lock_choose Plugins vgs.settings vgs.settings "Custom…" Up Up Up Up Up Up Up Up
  power_lock_seen "Never on Lock's page" 0

  power_lock_choose Plugins vgs.settings vgs.settings Never Down Down Down Down Down Down Down Down
  power_lock_custom vgs.settings 86370
  power_lock_seen "a custom time on Screensaver's row" 86370
  power_lock_choose Plugins vgs.settings vgs.settings "Custom…" Up Up Up Up Up Up Up Up
  power_lock_seen "Never on Screensaver's row" 0

  # Refusals: Settings stays on Screensaver's page. Each refused write
  # leaves the saved bytes and every plugin's settings as they were.
  cp -- "$config" "$sandbox/power-lock-refused.json"
  settings="$(power_all_settings)" || { fail "power: the settings before the refused writes are unreadable"; settings=unreadable; }
  field="$(power_lock_field window vgs.power)"
  expect "the timeline's write of a time past the lock's maximum is refused by its owner" "refused: setting=idleLockSeconds want=at-most:86400" ipc smoke invokeInstanceArgs window vgs.power writeStage "{\"args\":[$field,90000]}"
  expect_poll "the timeline's row draws the shared error and keeps Never" "$(power_lock_problem_want 0 "refused: setting=idleLockSeconds want=at-most:86400")" power_lock_problem window vgs.power
  field="$(power_lock_field window vgs.settings)"
  expect "Screensaver's write of a time past the lock's maximum is refused by its owner" "refused: setting=idleLockSeconds want=at-most:86400" ipc smoke invokeInstanceArgs window vgs.settings writeIdleSetting "{\"args\":[\"vgs.screensaver\",\"stage:lock\",$field,90000]}"
  expect_poll "Screensaver's row draws the shared error and keeps Never" "$(power_lock_problem_want 0 "refused: setting=idleLockSeconds want=at-most:86400")" power_lock_problem window vgs.settings
  expect "the refused values leave the saved file's bytes" same bash -c 'cmp -s -- "$1" "$2" && echo same' _ "$sandbox/power-lock-refused.json" "$config"
  expect "the refused values change no plugin's settings" "$settings" power_all_settings
  expected_errors+=('config: user file not written at ')
  chmod 444 -- "$config"
  field="$(power_lock_field window vgs.power)"
  reply="$(ipc smoke invokeInstanceArgs window vgs.power writeStage "{\"args\":[$field,600]}")" || reply="power: the timeline's write did not answer"
  expect "the timeline's write the disk refuses answers the unwritable refusal" keyed power_unwritable "$reply"
  expect_poll "the timeline's row draws the shared error for the disk's refusal and keeps Never" "$(power_lock_problem_want 0 "$reply")" power_lock_problem window vgs.power
  field="$(power_lock_field window vgs.settings)"
  reply="$(ipc smoke invokeInstanceArgs window vgs.settings writeIdleSetting "{\"args\":[\"vgs.screensaver\",\"stage:lock\",$field,900]}")" || reply="power: Screensaver's write did not answer"
  expect "Screensaver's write the disk refuses answers the unwritable refusal" keyed power_unwritable "$reply"
  expect_poll "Screensaver's row draws the shared error for the disk's refusal and keeps Never" "$(power_lock_problem_want 0 "$reply")" power_lock_problem window vgs.settings
  chmod 644 -- "$config"
  expect "the refused disk writes leave the saved file's bytes" same bash -c 'cmp -s -- "$1" "$2" && echo same' _ "$sandbox/power-lock-refused.json" "$config"
  expect "the refused disk writes change no plugin's settings" "$settings" power_all_settings

  expect "the lock disables after the shared edits" ok ipc shell setPluginEnabled vgs.lock false
  cp -- "$sandbox/power-lock-config.json" "$config.power-lock"
  mv -T -- "$config.power-lock" "$config"
  expect_poll "the shell reads the lock's saved settings back" '[150, true]' power_idle_lock_inputs
  expect "Settings hides after the shared edits" ok ipc shell hide window vgs.settings
  expect "System Settings hides after the shared edits" ok ipc shell hide window vgs.system
}

power_add_wake_device() { # MAC NAME CLASS WAKE_ALLOWED
  local mac="$1" name="$2" class="$3" allowed="$4" path status
  if path="$(bluez add-device "$mac" "$name")"; then
    power_wake_devices+=("$mac")
  else
    status=$?
    if [[ $path == "world=failed reason=add-device-rollback-unproved mac=$mac "* ]]; then
      power_wake_devices+=("$mac")
    fi
    printf 'power: adding wake fixture %s failed: %s\n' "$mac" "$path" >&2
    return "$status"
  fi
  expect "the $name fake is paired with a wake policy mismatch" updated bluez update "$path" org.bluez.Device1 "{\"Paired\":true,\"Class\":$class,\"Appearance\":0,\"WakeAllowed\":$allowed}"
}

power_remove_wake_devices() {
  local mac reply status=0 remaining=()
  for mac in "${power_wake_devices[@]}"; do
    if reply="$(bluez remove-device "$mac")" && [[ $reply == removed ]]; then
      ok "the Bluetooth wake fixture $mac is removed"
    else
      fail "power: the Bluetooth wake fixture $mac could not be removed"
      remaining+=("$mac")
      status=1
    fi
  done
  power_wake_devices=("${remaining[@]}")
  return "$status"
}

power_fixture_cleanup() {
  local name saved listed parked status=0
  for name in gdbus notify-send systemd-inhibit; do
    saved="$(sentinel_saved "$shim/$name")" || { status=1; continue; }
    if [[ -e $saved || -L $saved ]]; then
      system_release_sentinel "$shim/$name" || status=1
    else
      listed=0
      grep -Fxq -- "$shim/$name" "$sentinels_stood" || listed=$?
      [[ $listed == 1 ]] || status=1
    fi
  done
  if [[ -n $power_gdbus_saved && -L $power_gdbus_saved/gdbus ]]; then
    parked="$power_gdbus_saved/override"
    if device_fixture_path "$parked" && rm -f -- "$parked"; then
      power_restore_gdbus_path || status=1
    else
      status=1
    fi
  fi
  release_runs || status=1
  power_remove_wake_devices || status=1
  if [[ $power_wired_live == true ]]; then
    if power_wol_net unwired >/dev/null; then power_wired_live=false; else status=1; fi
  fi
  device_fixture_restore "$power_fixture_backup" "${power_fixture_paths[@]}" || status=1
  return "$status"
}

power_main() {
  devices_ready power || return 0
  devices_require_system_tree
  power_display_read || { fail "power: display-power requests unread from shell/Core/Dispatch.js"; return 1; }
  local path
  for path in "${power_fixture_plugins[@]}" "$sandbox/run-hold"; do
    [[ ! -e $path && ! -L $path ]] || { fail "power: fixture path occupied path=$path"; return 1; }
  done
  power_fixture_paths=(
    "${power_fixture_plugins[@]}"
    "$home/.config/vgshell/plugins/acme.cover"
    "$shim/gdbus" "$shim/gdbus.next" "$shim/notify-send" "$shim/notify-send.next"
    "$shim/systemd-inhibit" "$shim/systemd-inhibit.next"
    "$shim/hyprctl" "$shim/hyprctl.next" "$shim/hyprctl.power-idle"
    "$shim/hdparm" "$shell_host_path/hdparm" "$devices_system_root/usr/bin/hdparm"
    "$devices_system_root/usr/bin/loginctl" "$devices_system_root/usr/bin/stat"
    "$devices_sysfs_root/block/sda" "$devices_sysfs_root/bus/usb/devices/usb99"
    "$devices_sysfs_root/class/input/input-vgs-lid"
    "$devices_system_root/etc/systemd/logind.conf.d/60-vgs-power-key.conf"
    "$devices_system_root/var/lib/vgshell/system/power-key"
    "$devices_dir/replies/systemctl.json" "$devices_dir/replies/systemctl.json.next"
    "$devices_dir/replies/nmcli.json" "$devices_dir/replies/nmcli.json.next"
    "$home/.config/vgshell/shell.json" "$home/.config/vgshell/shell.json.power-sleep"
    "$home/.config/vgshell/shell.json.power-idle" "$home/.config/vgshell/shell.json.power-scope"
    "$home/.config/vgshell/shell.json.power-lock"
    "$home/.config/hypr/hyprland.lua" "$home/.config/hypr/hyprland.lua.next"
  )
  power_fixture_backup="$(mktemp -d -- "$sandbox/power-incoming.XXXXXX")"
  device_fixture_keep "$power_fixture_backup" "${power_fixture_paths[@]}"
  smoke_row_abandon=(power_fixture_cleanup)
  power_logind_start
  devices_system_stat
  rm -rf -- "$devices_sysfs_root/bus/usb/devices/usb99" "$devices_sysfs_root/class/input/input-vgs-lid"
  system_logind_fixture
  devices_usb_wake disabled
  local mac name class allowed
  while read -r mac name class allowed; do
    power_add_wake_device "$mac" "$name" "$class" "$allowed"
  done <<'WAKE_DEVICES'
02:19:10:00:00:01 WakeKeyboard 1344 false
02:19:10:00:00:02 WakeMouse 1408 false
02:19:10:00:00:03 WakeGamepad 1288 true
WAKE_DEVICES
  power_was_enabled="$(plugin_enabled vgs.power)"
  power_was_placed="$(bar_widget_ids | py_reply 'import json,sys; print("True" if any("vgs.power" in ids for ids in json.load(sys.stdin)) else "False")')"

  : >"$power_notify_calls"
  power_stand notify-send <<EOF_STAND
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$power_notify_calls"
EOF_STAND

  # The same fence must refuse a missing override without invoking gdbus.
  cp -- "$power_gdbus_calls" "$sandbox/power-gdbus-before-control"
  mv -T -- "$shim/gdbus" "$power_gdbus_saved/override"
  (
    failures=0
    expect "control: the missing sleep transport fails before a call" ready power_sleep_transport_ready
    printf 'control-failures=%s\n' "$failures"
  ) >"$sandbox/power-sleep-transport-control.log" 2>&1
  mv -T -- "$power_gdbus_saved/override" "$shim/gdbus"
  expect "the missing-transport control fails the row fence once" 1 sed -n 's/^control-failures=//p' "$sandbox/power-sleep-transport-control.log"
  if cmp -s "$power_gdbus_calls" "$sandbox/power-gdbus-before-control"; then
    ok "the missing-transport control made no call"
  else
    fail "the missing-transport control changed the call log"
  fi
  power_sleep_transport_ready || return 1

  expect "disabling vgs.power before the UPower restart is allowed" ok ipc shell setPluginEnabled vgs.power false
  rescan "rescan before the PowerProfiles mock starts answers ok"
  expect "the power profiles service is missing before its mock starts" missing power_requirement_state
  expect "enabling vgs.power without the PowerProfiles bus name is allowed" ok ipc shell setPluginEnabled vgs.power true
  # The enable decides its notice before it answers (Notices.enabled).
  expect "enabling without the optional PowerProfiles bus name raises no notice" null notice_shown
  expect "disabling vgs.power after the missing-service proof is allowed" ok ipc shell setPluginEnabled vgs.power false
  power_start_mocks power power-saver
  power_charge_add_hid
  expect "the mock starts with a discharging battery object" "/org/freedesktop/UPower/devices/mock_BAT0" power_add_battery
  power_charge_setup
  power_discharging 51.0 5400
  stop_shell || fail "power: the shell stops before the UPower restart"
  start_shell "$repo" "$sandbox/qs-power.log"
  rescan "rescan after adding power stand-ins answers ok"
  expect_poll "the power profiles service requirement is present after mocks start" present power_requirement_state
  expect "enabling vgs.power is allowed" ok ipc shell setPluginEnabled vgs.power true
  expect "enabling vgs.power with the PowerProfiles bus name raises no notice" null notice_shown
  expect "placing vgs.power in the bar is allowed" ok ipc shell setPluginPlaced vgs.power true
  expect_poll "the Power service publishes the initial discharging battery" 51 power_level
  expect_poll "the Power service reports profiles available" True power_profile_available
  expect_poll "the fake USB hub keeps wake setup needed" needed power_wake_step
  expect "Power writes no Bluetooth wake permissions before setup is ready" '[]' power_wake_writes
  devices_usb_wake enabled
  rescan "rescan after the fake USB wake permission changes answers ok"
  expect_poll "the live USB wake permission makes Power's step ready" ready power_wake_step
  expect_poll "Power finishes the paired Bluetooth wake policy" ready power_bluetooth_wake
  expect "Power enables keyboard and mouse wake and disables gamepad wake" '[["/org/bluez/hci0/dev_02_19_10_00_00_01", "<true>"], ["/org/bluez/hci0/dev_02_19_10_00_00_02", "<true>"], ["/org/bluez/hci0/dev_02_19_10_00_00_03", "<false>"]]' power_wake_writes
  power_remove_wake_devices
  devices_usb_wake remove
  rescan "rescan after removing the wake fixtures answers ok"
  expect "the service's watch and reads name the system bus and no address" '["--system"]' power_service_buses
  expect "the first enable does not apply the remembered battery profile" power-saver power_profile_get
  expect_poll "the widget draws the 51 percent battery text" '[["51%"], [], []]' power_texts
  expect_poll "with a battery and barProfile off the widget draws the medium battery icon alone" '["battery-medium"]' power_icons
  power_charging 52.0 2400
  expect_poll "the service reads the charging level" 52 power_level
  expect_poll "the widget draws the charging icon" '["battery-charging"]' power_icons

  : >"$power_notify_calls"
  power_discharging 19.0 3000
  expect_poll "the service reads the low level before alert count" 19 power_level
  expect_poll "crossing low sends one alert" 1 power_notify_count
  power_discharging 18.0 2900
  expect_poll "the service reads the next low level before alert count" 18 power_level
  expect "staying below low sends no second low alert" 1 power_notify_count
  power_discharging 9.0 1200
  expect_poll "the service reads the critical level before alert count" 9 power_level
  expect_poll "crossing critical sends one more alert" 2 power_notify_count
  power_discharging 8.0 1000
  expect_poll "the service reads the next critical level before alert count" 8 power_level
  expect "staying below critical sends no second critical alert" 2 power_notify_count
  expect "the low and critical alerts use their urgencies" '["--urgency=normal", "--urgency=critical"]' power_notify_urgencies
  expect "the low and critical alerts carry their icons" '["battery-low", "battery-warning"]' power_notify_icons
  expect "the low alert is a warning and the critical one danger" '["warning", "danger"]' power_notify_tones

  expect "the Power panel opens" ok ipc shell summon panel vgs.power '{}'
  expect_poll "the Power panel focuses the profile control" true ipc smoke activeFocusIn panel vgs.power
  expect_poll "the panel draws the level, the state and the time left in the Battery field" '["17 min left", "8%", "Battery", "On battery"]' power_battery_field
  expect_poll "the panel lists the daemon's profiles with the active one marked" '[[["Power saver", "Balanced", "Performance"], 1]]' power_profile_list
  expect "the panel draws each profile's icon on its tile" '[["leaf", "gauge", "zap"]]' power_profile_icons
  power_profiles_set_mock "{'Profile': <'power-saver'>, 'Driver': <'dbusmock'>}, {'Profile': <'balanced'>, 'Driver': <'dbusmock'>}"
  expect_poll "the panel follows the daemon to a list without Performance" '[[["Power saver", "Balanced"], 1]]' power_profile_list
  power_profiles_set_mock "{'Profile': <'power-saver'>, 'Driver': <'dbusmock'>}, {'Profile': <'balanced'>, 'Driver': <'dbusmock'>}, {'Profile': <'performance'>, 'Driver': <'dbusmock'>}"
  expect_poll "the panel lists Performance again" '[[["Power saver", "Balanced", "Performance"], 1]]' power_profile_list
  type_keys -k Right || fail "typing Right in the Power panel failed"
  expect_poll "the panel keyboard path chooses Performance" performance power_profile_get
  expect_poll "the panel marks Performance" '[[["Power saver", "Balanced", "Performance"], 2]]' power_profile_list
  expect_poll "choosing Performance remembers the battery profile" '"performance"' power_setting batteryProfile

  : >"$power_gdbus_calls"
  power_hold_next_set
  expect "a profile request with no write running is taken" power-saver ipc vgs.power invoke profile power-saver
  expect_poll "the stand-in holds the service's write" yes power_exists "$power_set_held"
  expect "a profile request inside that write is taken" balanced ipc vgs.power invoke profile balanced
  power_release_set
  expect_poll "the daemon holds the profile asked for inside the write" balanced power_profile_get
  expect "the service wrote both profiles in the order asked" '["power-saver", "balanced"]' power_set_writes
  expect_poll "the panel marks the profile asked for inside the write" '[[["Power saver", "Balanced", "Performance"], 1]]' power_profile_list
  expected_errors+=('power: profile write exit=1$')
  : >"$power_set_refuse"
  expect "a profile request whose write the daemon refuses is taken" performance ipc vgs.power invoke profile performance
  expect_log "the service logs the refused write" 1 'power: profile write exit=1$'
  expect_poll "after the refused write the panel marks the daemon's profile" '[[["Power saver", "Balanced", "Performance"], 1]]' power_profile_list
  expect "the refused write never reached the daemon" balanced power_profile_get
  power_profile_set_mock balanced
  expect_poll "the mock profile was reset to balanced" balanced power_profile_get
  power_on_battery false
  expect_poll "plugging in applies the remembered charger profile" performance power_profile_get
  expect "the Power panel closes" ok ipc shell hide panel vgs.power

  power_charge_limits
  power_battery_readings_check

  power_system_was="$(plugin_enabled vgs.system)" || { fail "power: vgs.system's enabled state is unreadable"; power_system_was=False; }
  power_move_away "$power_dim_dir"
  power_move_away "$power_away_dir"
  power_stage_owners "$home/.config/vgshell/plugins"
  rescan "rescan after adding the stage owner fixtures answers ok"
  expect "enabling the dim owner fixture is allowed" ok ipc shell setPluginEnabled acme.power-dim true
  expect "enabling the away owner fixture is allowed" ok ipc shell setPluginEnabled acme.power-away true
  expect "enabling System Settings for Power's section is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "System Settings opens on Power's section" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted" '["vgs.power"]' window_panes
  power_wake_setup_guidance || return 1
  power_display_wake_check
  power_timeline_defaults='[["[After 2 minutes](page:acme.power-dim/Settings/dimAfter)", false], ["[After 150 seconds](page:acme.power-away/Settings/saverAfter)", false], ["[After 450 seconds](page:vgs.power/Settings/displayOffSeconds)", false], ["[Never](page:vgs.power/Settings/sleepAfterSeconds)", false]]'
  expect_poll "the timeline reads each other stage in order with its default time, a link to its field and no warning" "$power_timeline_defaults" power_timeline
  expect_poll "the lock row is the lock owner's Lock after editor at its default, offering the screensaver's time" '[[300, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.power
  expect_poll "with a battery and the profiles service the section draws Power's four battery fields" "$power_battery_keys" power_pane_fields
  expect "with the profiles service present the section offers no install" no power_install_shown
  expect_poll "with no rotational disk the pane draws no Disk sleep row" 0 power_disk_drawn
  system_disk_fixture
  # The scanner reads the session PATH, while the system step resolves its
  # safe system directories. Hide only private PATH links to reproduce a
  # session PATH that omits the directory containing an installed hdparm.
  [[ $shell_host_path == "$sandbox/host-path" && -d $shell_host_path && ! -L $shell_host_path ]] || { fail "power: the scanner PATH is not sandbox-owned"; return 1; }
  power_hdparm_saved=""
  if [[ -e $shell_host_path/hdparm || -L $shell_host_path/hdparm ]]; then
    [[ -L $shell_host_path/hdparm ]] || { fail "power: the private hdparm PATH entry is not a link"; return 1; }
    power_hdparm_saved="$(mktemp -d "$sandbox/power-hdparm.XXXXXX")"
    mv -T -- "$shell_host_path/hdparm" "$power_hdparm_saved/hdparm"
  fi
  rm -f -- "${shim:?}/hdparm"
  power_disk_label="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"]["diskSleep"]["label"])' "$repo/shell/plugins/vgs.power/manifest.json")"
  power_disk_allow="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"]["diskSleep"]["action"]["label"])' "$repo/shell/plugins/vgs.power/manifest.json")"
  rm -f -- "${devices_system_root:?}/usr/bin/hdparm"
  rescan "rescan with hdparm absent from the safe system directories answers ok"
  expect_poll "the scanner reads the absent hdparm missing" missing power_requirement_state hdparm
  expect_poll "the disk step reads needed with hdparm missing" "needed hdparm-missing" system_disk_state
  expect_poll "the missing-tool status withholds the direct Disk sleep action" False power_disk_action
  expect_poll "with hdparm missing Disk sleep reads Not available with a hint" '[false, true]' power_disk_unavailable
  expect_poll "the pane still offers Disk sleep Allow to install hdparm" yes power_disk_allow_shown
  if power_pane_pick "$power_disk_label" RowAction "$power_disk_allow"; then
    ok "the real scoped Disk sleep install Allow click completed"
  else
    fail "the click on Disk sleep install Allow failed"
  fi
  expect_poll "Disk sleep Allow raises the requirement notice for hdparm" '["vgs.power", ["hdparm"], ["hdparm"], false]' notice_shown
  expect_poll "the hdparm requirement notice holds the keyboard" true ipc smoke noticeFocused
  type_keys -k Escape || fail "sending Escape to the hdparm requirement notice failed"
  expect_poll "Escape closes the hdparm requirement notice" null notice_shown
  system_disk_fixture
  rm -f -- "${shim:?}/hdparm"
  rescan "rescan after adding the rotational disk answers ok"
  expect_poll "the session PATH scanner misses the installed hdparm" missing power_requirement_state hdparm
  expect_poll "the disk step reads needed with the fake rotational disk" "needed not-set-up" system_disk_state
  expect_poll "the pane draws the Disk sleep state for the needed step" 1 power_disk_drawn
  expect_poll "the needed Disk sleep state offers Allow" True power_disk_action
  terminal_stand_in
  terminal_ready "disk sleep"
  hold_runs
  forget_record
  if power_pane_pick "$power_disk_label" RowAction "$power_disk_allow"; then
    ok "the real scoped Disk sleep system Allow click completed"
  else
    fail "the click on Disk sleep Allow failed"
  fi
  expect_poll "Disk sleep Allow hands the terminal its closed system step" \
    "$(core_words core/system "System setup" org.vgs.tui system apply disk-sleep)" recorded
  release_runs
  expect_run_end "the disk sleep core/system run ends" core/system
  # The terminal is a recorder, so no root step or hdparm runs.
  printf '0\n' >"$devices_sysfs_root/block/sda/queue/rotational"
  rescan "rescan after removing rotational hardware answers ok"
  expect_poll "with no rotational disk the step reads absent" "absent no-disk" system_disk_state
  expect_poll "with no rotational disk the Disk sleep row disappears" 0 power_disk_drawn
  rm -rf -- "${devices_sysfs_root:?}/block/sda"
  rm -f -- "${devices_system_root:?}/usr/bin/hdparm" "${shim:?}/hdparm"
  if [[ -n $power_hdparm_saved ]]; then
    mv -T -- "$power_hdparm_saved/hdparm" "$shell_host_path/hdparm"
    rmdir -- "$power_hdparm_saved"
  fi
  power_revealed "$(ipc smoke revealText window vgs.system LinkText "[After 150 seconds](page:acme.power-away/Settings/saverAfter)")" || fail "the pane did not reveal the screensaver row's time"
  click_in "window:System Settings" window vgs.power LinkText "[After 150 seconds](page:acme.power-away/Settings/saverAfter)" || fail "the click on the screensaver row's time failed"
  expect_poll "the screensaver row's link opens Settings at its owner's field" '"acme.power-away" "saverAfter"' power_settings_reveal
  expect_poll "the owner's own page draws the same Lock after time" '[[300, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.settings
  expect "Settings hides after the timeline link" ok ipc shell hide window vgs.settings
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter 120
  expect_poll "with the lock set below the screensaver no other row warns" "$power_timeline_defaults" power_timeline
  expect_poll "and the Lock after row warns in its hint" '[[120, "Locks before the screensaver starts", 150, "", "acme.power-away"]]' power_lock_editor window vgs.power
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter null
  expect_poll "the lock's default time clears the warning" '[[300, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.power
  # Shared writes: Immediately picked by keys in the timeline's list stores
  # the screensaver's time in the lock owner's setting, which its own
  # Settings page and the Screensaver page then read.
  expect_poll "the Lock after list reads the default and is not locked" '[["5 minutes", false]]' power_lock_list
  power_pane_pick "Lock after" Select "5 minutes" || fail "the click on the Lock after list failed"
  expect_poll "the Lock after list opens" True power_pane_list_open
  type_keys -k Up -k Up -k Return || fail "typing Up, Up and Return in the Lock after list failed"
  expect_poll "Return closes the Lock after list" False power_pane_list_open
  expect_poll "Immediately stores the screensaver's 150 seconds in the lock owner's row" 150 power_saved_setting acme.power-away lockAfter
  expect_poll "the list reads Immediately with its time" '[["Immediately (150 seconds)", false]]' power_lock_list
  expect "Settings opens on Screensaver's Lock after row" ok ipc shell summon window vgs.settings '{"plugin":"vgs.screensaver","tab":"Settings/stage:lock"}'
  expect_poll "the reference opens Screensaver's page at its Lock after row" '"vgs.screensaver" "stage:lock"' power_settings_reveal
  expect_poll "Screensaver's page reads the same time from the lock owner" '[[150, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.settings
  power_lock_settings_field="$(power_lock_field window vgs.settings)"
  expect "Screensaver's row writes 10 minutes through the stage write" ok ipc smoke invokeInstanceArgs window vgs.settings writeIdleSetting "{\"args\":[\"vgs.screensaver\",\"stage:lock\",$power_lock_settings_field,600]}"
  expect_poll "the lock owner's row holds 600" 600 power_saved_setting acme.power-away lockAfter
  expect_poll "the timeline reads the time Screensaver's row wrote" '[[600, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.power
  expect "Settings hides after the shared write" ok ipc shell hide window vgs.settings
  # The screensaver's own time changing leaves the lock's saved time alone.
  power_stage_setting "$home/.config/vgshell/shell.json" saverAfter 300
  expect_poll "a later screensaver time moves the Immediately offer only" '[[600, "", 300, "", "acme.power-away"]]' power_lock_editor window vgs.power
  expect "the lock owner's row still holds 600" 600 power_saved_setting acme.power-away lockAfter
  power_stage_setting "$home/.config/vgshell/shell.json" saverAfter null
  # A field drawn before its owner's manifest changed is stale: its write
  # is refused and changes nothing.
  power_lock_pane_field="$(power_lock_field window vgs.power)"
  python3 - "$home/.config/vgshell/plugins/acme.power-away/manifest.json" <<'PY_REVISE'
import json, sys
path = sys.argv[1]
manifest = json.load(open(path))
manifest["description"] = manifest["description"] + ", revised"
json.dump(manifest, open(path, "w"))
PY_REVISE
  rescan "rescan after revising the lock owner's manifest answers ok"
  expect_poll "the revised owner lends a new identity" yes power_lock_identity_changed
  expect "a write of the field drawn before the revision is refused as stale" "refused: idle-setting=lock reason=stale" ipc smoke invokeInstanceArgs window vgs.power writeStage "{\"args\":[$power_lock_pane_field,60]}"
  expect "the stale write changed nothing" 600 power_saved_setting acme.power-away lockAfter
  # An owner that is off keeps the row, locked with its reason, and its
  # write is refused.
  expect "turning the lock owner off is allowed" ok ipc shell setPluginEnabled acme.power-away false
  expect_poll "the Lock after row stays with the owner off" '[[600, "off", "acme.power-away"]]' power_lock_owner window vgs.power
  expect_poll "and its list is locked" '[["10 minutes", true]]' power_lock_list
  expect "a write with the owner off is refused" "refused: idle-setting=lock owner=acme.power-away reason=off" ipc smoke invokeInstanceArgs window vgs.power writeStage "{\"args\":[$(power_lock_field window vgs.power),60]}"
  expect "turning the lock owner on again is allowed" ok ipc shell setPluginEnabled acme.power-away true
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter null
  expect_poll "the lock owner's default time returns" '[[300, "", 150, "", "acme.power-away"]]' power_lock_editor window vgs.power
  # The section's own writes: list entries picked as a user picks them,
  # then the profile back, so the battery profile the later
  # bar picks are judged against is the one the panel stored.
  expect "before the pane's pick the battery profile is Performance" '"performance"' power_setting batteryProfile
  expect "before the pane's pick both profile Selects mark Performance" '[3, 0, 1, 1, 2, 2]' power_pane_choices
  power_pane_pick "On battery" Select "Performance" || fail "the click on On battery's list failed"
  expect_poll "On battery's list opens" True power_pane_list_open
  type_keys -k Home -k Return || fail "choosing Power saver in On battery's list failed"
  expect_poll "choosing On battery's Power saver stores it" '"power-saver"' power_setting batteryProfile
  expect_poll "On battery marks Power saver and When charging keeps Performance" '[3, 0, 1, 1, 2, 0]' power_pane_choices
  power_pane_pick "On battery" Select "Power saver" || fail "the second click on On battery's list failed"
  expect_poll "On battery's list reopens" True power_pane_list_open
  type_keys -k End -k Return || fail "choosing Performance in On battery's list failed"
  expect_poll "choosing On battery's Performance stores it" '"performance"' power_setting batteryProfile
  expect_poll "On battery marks Performance again" '[3, 0, 1, 1, 2, 2]' power_pane_choices
  expect "before the pane's pick the low alert holds no stored value" null power_setting lowThreshold
  expect "before the pane's pick the display and alert lists mark their defaults" '[3, 0, 1, 1, 2, 2]' power_pane_choices
  power_pane_pick "Low battery alert" Select "20%" || fail "the click on Low battery alert's list failed"
  expect_poll "Low battery alert's list opens" True power_pane_list_open
  type_keys -k Down -k Return || fail "typing Down and Return in Low battery alert's list failed"
  expect_poll "Return closes Low battery alert's list" False power_pane_list_open
  expect_poll "Down and Return in the list store 25 percent" 25 power_setting lowThreshold
  expect_poll "Low battery alert marks 25 percent while the other lists keep their defaults" '[3, 0, 2, 1, 2, 2]' power_pane_choices
  expect "System Settings hides after Power's section" ok ipc shell hide window vgs.system
  power_buttons_check
  expect "disabling the dim owner fixture is allowed" ok ipc shell setPluginEnabled acme.power-dim false
  expect "disabling the away owner fixture is allowed" ok ipc shell setPluginEnabled acme.power-away false
  power_move_away "$power_dim_dir"
  power_move_away "$power_away_dir"
  rescan "rescan after removing the stage owner fixtures answers ok"
  power_lock_shared

  expect "Settings opens on Power's Settings tab" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "with a battery Settings draws Power's four battery fields" "$power_battery_keys" power_battery_fields
  expect_poll "with a battery Settings draws barProfile's field" shown power_page_field barProfile
  expect "with barProfile off the widget shows the battery item alone" 1 power_item_count
  power_page_switch_click barProfile || fail "the click on barProfile's Settings switch failed"
  expect_poll "a click on barProfile's switch stores it on" true power_setting barProfile
  expect_poll "with barProfile on the widget shows the profile item beside the battery, with no restart" 2 power_item_count
  power_page_switch_click barProfile || fail "the second click on barProfile's Settings switch failed"
  expect_poll "a second click stores barProfile off" false power_setting barProfile
  expect_poll "with barProfile off again the widget hides the profile item" 1 power_item_count
  power_no_battery
  expect_poll "removing the display battery hides the widget battery text" '[[], [], []]' power_texts
  expect_poll "removing the display battery leaves the profile icon" '["zap"]' power_icons
  expect_poll "with no battery the service publishes the battery absent" '"absent"' power_battery_presence
  expect_poll "with no battery Settings draws none of Power's battery fields" '[]' power_battery_fields
  expect_poll "with no battery Settings draws no barProfile field" hidden power_page_field barProfile
  expect "with no battery a bar pick is taken" power-saver ipc vgs.power invoke profile power-saver
  expect_poll "with no battery the daemon holds the bar pick" power-saver power_profile_get
  power_discharging 64.0 7200
  expect_poll "with the battery back the service publishes it present" '"present"' power_battery_presence
  # power_discharging set OnBattery before the display battery came back,
  # as a UPS display device does with no laptop battery; the service marks
  # an applied profile at once, so by this read the remembered battery
  # profile, Performance, would show in place of the bar pick.
  expect "a source change with no battery keeps the bar pick" power-saver power_status_active
  expect_poll "with the battery back Settings draws Power's four battery fields again" "$power_battery_keys" power_battery_fields
  # Writes to the configuration land in order, so once this pick is stored
  # a store of the no-battery pick would be too.
  expect "with a battery a bar pick is taken" balanced ipc vgs.power invoke profile balanced
  expect_poll "with a battery a bar pick remembers the battery profile" '"balanced"' power_setting batteryProfile
  expect "with no battery the bar pick remembered no charger profile" null power_setting chargerProfile
  expect "the Settings window hides after Power's fields" ok ipc shell hide window vgs.settings
  expect_poll "the Settings window is gone after Power's fields" 0 window_count Plugins
  power_stay_awake
  power_stay_scope

  expect "disabling vgs.power for controls is allowed" ok ipc shell setPluginEnabled vgs.power false
  power_stay_awake_controls
  power_install_control acme.power-relatch "$power_relatch_dir"
  rescan "rescan after adding the relatch fixture answers ok"
  expect "enabling the relatch fixture is allowed" ok ipc shell setPluginEnabled acme.power-relatch true
  power_id=acme.power-relatch
  : >"$power_notify_calls"
  power_charging 30.0 3600
  expect_poll "the relatch fixture starts from a charging state" True power_status_charging
  power_notify_base="$(power_notify_count)"
  power_discharging 19.0 3000
  expect_poll "control: relatch sends more than one low alert" yes power_notify_delta_over_one
  power_discharging 18.0 2900
  expect_poll "control: relatch keeps sending low in one discharge" yes power_notify_delta_over_one
  expect "control: a notice sent without the icon carries none" '[]' power_notify_icons
  expect "control: a notice sent without the tone carries none" '[]' power_notify_tones
  unset power_id
  expect "disabling the relatch fixture is allowed" ok ipc shell setPluginEnabled acme.power-relatch false
  power_move_away "$power_relatch_dir"

  power_install_control acme.power-nocharge "$power_nocharge_dir"
  rescan "rescan after adding the nocharge fixture answers ok"
  expect "enabling the nocharge fixture is allowed" ok ipc shell setPluginEnabled acme.power-nocharge true
  expect "placing the nocharge fixture is allowed" ok ipc shell setPluginPlaced acme.power-nocharge true
  power_id=acme.power-nocharge
  power_charging 52.0 2400
  expect_poll "control: the nocharge fixture service publishes charging" True power_status_charging
  expect_poll "control: the nocharge widget ignores charging" '["battery-medium"]' power_icons
  unset power_id
  expect "unplacing the nocharge fixture is allowed" ok ipc shell setPluginPlaced acme.power-nocharge false
  expect "disabling the nocharge fixture is allowed" ok ipc shell setPluginEnabled acme.power-nocharge false
  power_move_away "$power_nocharge_dir"

  power_install_control acme.power-order "$power_order_dir"
  expected_errors+=('power: control dropped wanted=')
  power_profile_set_mock performance
  rescan "rescan after adding the order fixture answers ok"
  expect "enabling the order fixture is allowed" ok ipc shell setPluginEnabled acme.power-order true
  power_id=acme.power-order
  expect_poll "the order fixture reads the daemon's profile" performance power_status_active
  power_hold_next_set
  expect "the order fixture takes a profile request" power-saver ipc acme.power-order invoke profile power-saver
  expect_poll "the stand-in holds the order fixture's write" yes power_exists "$power_set_held"
  expect "the order fixture takes a request inside that write" balanced ipc acme.power-order invoke profile balanced
  power_release_set
  expect_log "control: a service without the next-write step drops the profile asked for inside the write" 1 'power: control dropped wanted=balanced$'
  expect "control: the daemon then holds the first profile, not the second" power-saver power_profile_get
  expect_poll "the order fixture's mark follows the daemon to the first profile" power-saver power_status_active
  power_order_refusals="$(log_lines 'power: profile write exit=1$')" || { fail "power: the instance log is unreadable before the order fixture's refused write"; power_order_refusals=unreadable; }
  : >"$power_set_refuse"
  expect "the order fixture takes a request whose write the daemon refuses" performance ipc acme.power-order invoke profile performance
  if [[ $power_order_refusals != unreadable ]]; then
    expect_log "control: the order fixture logs the refused write" "$((power_order_refusals + 1))" 'power: profile write exit=1$'
  fi
  expect "control: with no read after a refused write the mark stays on a profile the daemon does not hold" performance power_status_active
  expect "control: the daemon still holds the first profile" power-saver power_profile_get
  unset power_id
  expect "disabling the order fixture is allowed" ok ipc shell setPluginEnabled acme.power-order false
  power_move_away "$power_order_dir"


  power_install_control acme.power-busenv "$power_busenv_dir"
  expected_errors+=('power: profile watch ended exit=')
  power_watch_ends="$(log_lines 'power: profile watch ended exit=')" || { fail "power: the instance log is unreadable before the busenv fixture"; power_watch_ends=0; }
  # A scan builds a plugin it meets for the first time, so the record is
  # emptied before the scan that meets the fixture.
  : >"$power_gdbus_calls"
  rescan "rescan after adding the busenv fixture answers ok"
  expect "enabling the busenv fixture is allowed" ok ipc shell setPluginEnabled acme.power-busenv true
  power_id=acme.power-busenv
  expect_poll "control: the test of an unset variable against the empty text names an address" '["--address"]' power_service_buses
  expect_log "control: with that address the watch ends" "$((power_watch_ends + 1))" 'power: profile watch ended exit='
  expect "control: after the watch ends the profiles read unavailable" False power_profile_available
  unset power_id
  expect "disabling the busenv fixture is allowed" ok ipc shell setPluginEnabled acme.power-busenv false
  power_move_away "$power_busenv_dir"
  rescan "rescan after removing the power fixtures answers ok"

  if [[ $power_was_placed != True ]]; then
    expect "enabling vgs.power to restore placement is allowed" ok ipc shell setPluginEnabled vgs.power true
    expect "restoring vgs.power placement is allowed" ok ipc shell setPluginPlaced vgs.power false
  fi
  if [[ $power_was_enabled == True ]]; then expect "restoring vgs.power enablement is allowed" ok ipc shell setPluginEnabled vgs.power true; fi

  expect "disabling vgs.power before the unavailable check is allowed" ok ipc shell setPluginEnabled vgs.power false
  power_stop_mock "$power_profiles_pid"
  power_profiles_pid=""
  expect_poll "the profile mock releases its bus name" false power_bus_has org.freedesktop.UPower.PowerProfiles
  : >"$power_gdbus_calls"
  expect "re-enabling vgs.power without the profile daemon starts clean" ok ipc shell setPluginEnabled vgs.power true
  expect_poll "the service reads the absent profile daemon" yes power_has_read
  expect "without the profile daemon the service reports profiles unavailable" False power_profile_available
  expect_poll "with a battery and no profiles service the service publishes profiles absent" '"absent"' power_profiles_presence
  expect "System Settings opens on Power's section with no profiles service" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted with no profiles service" '["vgs.power"]' window_panes
  expect_poll "with no profiles service the section draws the alert fields and no profile field" "$power_alert_keys" power_pane_fields
  expect "Settings opens on Power's Settings tab with no profiles service" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect_poll "with no profiles service Settings draws the alert fields and no profile field" "$power_alert_keys" power_battery_fields
  expect_poll "with no profiles service Settings draws no barProfile field" hidden power_page_field barProfile
  expect "the Settings window hides after the profile fields" ok ipc shell hide window vgs.settings
  rescan "rescan after the profile mock stops answers ok"
  expect_poll "with the profiles service missing the section offers its install" yes power_install_shown
  power_revealed "$(ipc smoke revealText window vgs.system RowAction "Install power profiles")" || fail "the pane did not reveal Install power profiles"
  click_in "window:System Settings" window vgs.power RowAction "Install power profiles" || fail "the click on Install power profiles failed"
  expect_poll "Install power profiles raises the requirement notice for the service" '["vgs.power", ["org.freedesktop.UPower.PowerProfiles"], ["org.freedesktop.UPower.PowerProfiles"], false]' notice_shown
  expect_poll "the profiles service notice holds the keyboard" true ipc smoke noticeFocused
  type_keys -k Escape || fail "sending Escape to the profiles service notice failed"
  expect_poll "Escape closes the profiles service notice" null notice_shown
  expect "the unavailable profile panel opens" ok ipc shell summon panel vgs.power '{}'
  expect_poll "the unavailable profile panel says profiles are unavailable" True power_label_has "Power profiles are not available."
  power_start_profiles power-later performance
  expect_poll "a profile service that starts after the plugin is read" True power_profile_available
  expect_poll "the later service's active profile is read" performance power_status_active
  expect_poll "the open panel lists the later service's profiles" '[[["Power saver", "Balanced", "Performance"], 2]]' power_profile_list
  expect_poll "with the later service Power's section draws its four battery fields" "$power_battery_keys" power_pane_fields
  expect "System Settings hides after the later service" ok ipc shell hide window vgs.system
  expect "the Power panel closes after the later service" ok ipc shell hide panel vgs.power
  expect "disabling vgs.power after the later service check is allowed" ok ipc shell setPluginEnabled vgs.power false

  power_stop_mock "$power_profiles_pid"
  power_profiles_pid=""
  expect_poll "the later profile mock releases its bus name" false power_bus_has org.freedesktop.UPower.PowerProfiles
  power_install_control acme.power-once "$power_once_dir"
  # Before the mock starts the watch prints that the name has no owner, so
  # the wait is for a line the daemon's start or its first signal causes.
  expected_errors+=('power: control ignored watch line=' 'power: control skipped scan read$')
  : >"$power_gdbus_calls"
  rescan "rescan after adding the once fixture answers ok"
  expect "enabling the once fixture is allowed" ok ipc shell setPluginEnabled acme.power-once true
  power_id=acme.power-once
  expect_poll "control: the once fixture reads the absent service" yes power_has_read
  power_start_profiles power-once balanced
  expect_log "control: the once fixture ignores a watch line the started service causes" 1 'power: control ignored watch line=.*(is owned by|PropertiesChanged)'
  expect "control: a service read once is not read after it starts" False power_profile_available
  rescan "a scan finds the service the once fixture's watch did not report"
  expect_log "control: the once fixture skips the read the scan owes" 1 'power: control skipped scan read$'
  expect "control: with no read on the scan a quiet watch leaves the profiles unavailable" False power_profile_available
  unset power_id
  expect "disabling the once fixture is allowed" ok ipc shell setPluginEnabled acme.power-once false
  power_move_away "$power_once_dir"

  # A package install makes the name activatable and changes no owner, so
  # the watch prints nothing. The sandbox bus has no service directory, so
  # acme.power-quiet stands for that silence: it is the once fixture with
  # the scan's read kept, and the scan alone must read the service.
  power_stop_mock "$power_profiles_pid"
  power_profiles_pid=""
  expect_poll "the once profile mock releases its bus name" false power_bus_has org.freedesktop.UPower.PowerProfiles
  power_install_control acme.power-quiet "$power_quiet_dir"
  expected_errors+=('power: quiet ignored watch line=')
  : >"$power_gdbus_calls"
  rescan "rescan after adding the quiet fixture answers ok"
  expect "enabling the quiet fixture is allowed" ok ipc shell setPluginEnabled acme.power-quiet true
  power_id=acme.power-quiet
  expect_poll "the quiet fixture reads the absent service" yes power_has_read
  power_start_profiles power-quiet balanced
  expect_log "the quiet fixture ignores a watch line the started service causes" 1 'power: quiet ignored watch line=.*(is owned by|PropertiesChanged)'
  rescan "a scan finds the service the quiet fixture's watch did not report"
  expect_poll "a scan that stops listing the profiles service reads it" True power_profile_available
  unset power_id
  expect "disabling the quiet fixture is allowed" ok ipc shell setPluginEnabled acme.power-quiet false
  power_move_away "$power_quiet_dir"
  rescan "rescan after removing the once and quiet fixtures answers ok"
  power_wake_on_lan
  power_display_off
  power_sleep_after_idle

  expect "restoring vgs.system's enablement is allowed" ok ipc shell setPluginEnabled vgs.system "$([[ $power_system_was == True ]] && echo true || echo false)"
  power_stop_mocks
  stop_shell || fail "power: the shell stops after UPower mocks"
  power_fixture_cleanup
  smoke_row_abandon=()
  start_shell "$repo" "$sandbox/qs-power-restored.log"
}

power_main
