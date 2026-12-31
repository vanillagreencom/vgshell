# Helpers for sandbox UPower and PowerProfiles fakes, the judge of a reveal
# in Power's section and the readers of its Wake on LAN field. Call only
# after the harness has set shell_env and spawn. Every D-Bus call uses the sandbox system bus through
# shell_env.
power_upower_pid="${power_upower_pid:-}"
power_profiles_pid="${power_profiles_pid:-}"
power_supply_added="${power_supply_added:-false}"

power_call() { "${shell_env[@]}" gdbus call --system "$@"; }
# power_revealed REPLY: whether a probe reveal (revealText,
# revealScopedText) scrolled its area, which it answers with the new
# offset. It answers `absent` for no such item and `unscrolled` for one no
# shown area holds, both with exit 0, and Power's section scrolls in the
# System window, so neither is a reveal there.
power_revealed() { [[ $1 =~ ^[0-9]+(\.[0-9]+)?$ ]]; }
# The Power row and shots read effective DPMS prerequisites through the
# pane, over later user lines in the private compositor configuration.
# The options-only refusal leaves every other Hyprland request real.
power_display_wake_read() { ipc smoke readInstance window vgs.power displayWake | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["keyPress"], d["pointerMovement"]]))'; }
power_display_wake_effective() {
  local key pointer
  key="$(hypr -j getoption misc.key_press_enables_dpms)" || return
  pointer="$(hypr -j getoption misc.mouse_move_enables_dpms)" || return
  python3 -c 'import json,sys; print(json.dumps([json.loads(v)["bool"] for v in sys.argv[1:]]))' "$key" "$pointer"
}
power_display_wake_begin() {
  power_display_wake_saved="$(mktemp -d "$sandbox/power-display-wake.XXXXXX")" || return
  cp -p -- "$home/.config/hypr/hyprland.lua" "$power_display_wake_saved/hyprland.lua" || return
  cp -p -- "$shim/hyprctl" "$power_display_wake_saved/hyprctl" || return
  printf '#!/usr/bin/env bash\nif [[ ${1:-} == --batch && ${2:-} == *"j/getoption misc.key_press_enables_dpms"* ]]; then exit 1; fi\nexec %q "$@"\n' "$hyprctl_bin" >"$power_display_wake_saved/refuse" || return
  chmod 755 "$power_display_wake_saved/refuse" || return
  expected_errors+=('hyprland: options=failed status=1$')
}
power_display_wake_set() { # KEY_BOOL POINTER_BOOL
  cp -p -- "$power_display_wake_saved/hyprland.lua" "$home/.config/hypr/hyprland.lua.next" || return
  printf 'hl.config({ misc = { key_press_enables_dpms = %s, mouse_move_enables_dpms = %s } })\n' "$1" "$2" >>"$home/.config/hypr/hyprland.lua.next" || return
  mv -T -- "$home/.config/hypr/hyprland.lua.next" "$home/.config/hypr/hyprland.lua" || return
  hypr reload config-only
}
power_display_wake_transport() { # real|unreadable
  local source="$power_display_wake_saved/hyprctl"
  [[ $1 != unreadable ]] || source="$power_display_wake_saved/refuse"
  cp -p -- "$source" "$shim/hyprctl.next" && mv -T -- "$shim/hyprctl.next" "$shim/hyprctl"
}
power_display_wake_end() {
  power_display_wake_transport real || return
  cp -p -- "$power_display_wake_saved/hyprland.lua" "$home/.config/hypr/hyprland.lua.next" || return
  mv -T -- "$home/.config/hypr/hyprland.lua.next" "$home/.config/hypr/hyprland.lua" || return
  rm -rf -- "${power_display_wake_saved:?}" || return
  hypr reload config-only
}
# power_wol_field [ID]: whether the section of ID (vgs.power) draws the Wake
# on LAN field, and its switch's state when it does.
power_wol_field() { ipc smoke itemValues window "${1:-vgs.power}" Switch checked,visible,Accessible.name | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["visible"] and r["Accessible.name"] == "Wake on LAN"]
print("hidden" if not rows else "on" if rows[0]["checked"] else "off")'; }
# power_wol_error [ID]: whether the Wake on LAN Field of the pane or
# Settings page draws the published problem, or has cleared it. Read the
# Field's visible text as well as its error so an undrawn binding fails.
power_wol_error() {
  local id="${1:-vgs.power}" status texts
  status="$(ipc smoke statusValues vgs.power)" || return 1
  texts="$(ipc smoke itemTexts window "$id" Field)" || return 1
  ipc smoke itemValues window "$id" Field label,error | py_reply 'import json,sys
label = json.load(open(sys.argv[1]))["schema"]["wakeOnLan"]["label"].casefold()
rows = json.load(sys.stdin)
texts = json.loads(sys.argv[3])
problem = json.loads(sys.argv[2]).get("wakeOnLanProblem", "")
fields = [(r, t) for r, t in zip(rows, texts) if r.get("label", "").casefold() == label] if isinstance(rows, list) and isinstance(texts, list) else []
if len(fields) != 1:
    print("absent")
else:
    field, drawn = fields[0]
    print("error" if isinstance(problem, str) and problem != "" and field.get("error") == problem and problem in drawn else "clear" if problem == "" and field.get("error") == "" else "mismatch")' "$repo/shell/plugins/vgs.power/manifest.json" "$status" "$texts"
}
power_unlink() { python3 - "$1" <<'PY_UNLINK'
import pathlib, sys
pathlib.Path(sys.argv[1]).unlink(missing_ok=True)
PY_UNLINK
}
power_bus_has() { power_call --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner "$1" | py_reply 'import sys; print("true" if "true" in sys.stdin.read().lower() else "false")'; }
power_upower() { power_call --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower --method "$@" >/dev/null; }
power_add_battery() { power_call --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower --method org.freedesktop.DBus.Mock.AddDischargingBattery mock_BAT0 "Smoke Battery" "${1:-51.0}" "${2:-5400}" | py_reply "import re,sys; m=re.search(r\"'([^']+)'\", sys.stdin.read()); print(m.group(1) if m else '')"; }
power_charge_battery=/org/freedesktop/UPower/devices/mock_BAT0
power_charge_hid=/org/freedesktop/UPower/devices/mock_HID
power_charge_call() { # DEVICE METHOD [ARGS...]: sandbox UPower only
  local path="$1"
  shift
  power_call --dest org.freedesktop.UPower --object-path "$path" --method "$@" >/dev/null
}
power_charge_mock_mode() { # DEVICE apply|unchanged|refuse
  local code
  case "$2" in
    apply) code='self.UpdateProperties("org.freedesktop.UPower.Device", {"ChargeThresholdEnabled": dbus.Boolean(args[0])})' ;;
    unchanged) code='' ;;
    refuse) code='raise dbus.exceptions.DBusException("Charge limit refused by fixture", name="org.freedesktop.UPower.Error.General")' ;;
    *) echo "power: charge-fixture=unknown-mode value=$2" >&2; return 1 ;;
  esac
  power_charge_call "$1" org.freedesktop.DBus.Mock.AddMethod org.freedesktop.UPower.Device EnableChargeThreshold b '' "$code"
}
power_charge_mock_limit() { # DEVICE SUPPORTED ENABLED END
  power_charge_mock_set "$1" "{'ChargeThresholdSupported': <$2>, 'ChargeThresholdEnabled': <$3>, 'ChargeEndThreshold': <uint32 $4>}" || return
  power_charge_mock_mode "$1" apply
}
power_charge_mock_set() { # DEVICE PROPERTY_DICTIONARY
  power_charge_call "$1" org.freedesktop.DBus.Mock.UpdateProperties org.freedesktop.UPower.Device "$2"
}
power_charge_add_hid() {
  power_upower org.freedesktop.DBus.Mock.AddDischargingBattery mock_HID "Smoke HID Battery" 73.0 3600 || return
  power_charge_mock_set "$power_charge_hid" "{'PowerSupply': <false>}" || return
  power_charge_mock_limit "$power_charge_hid" true true 65
}
power_charge_setup() {
  local display=/org/freedesktop/UPower/devices/DisplayDevice
  # python-dbusmock 0.39.0's upower template gives a battery all three charge
  # limit properties and DisplayDevice only ChargeThresholdEnabled, and
  # UpdateProperties refuses an absent name.
  power_charge_call "$display" org.freedesktop.DBus.Mock.AddProperties org.freedesktop.UPower.Device "{'ChargeThresholdSupported': <false>, 'ChargeEndThreshold': <uint32 0>}" || return
  # Both traps advertise limits that differ from the actual system battery.
  power_charge_mock_limit "$power_charge_battery" true false 80 || return
  power_charge_mock_limit "$display" true true 60 || return
  power_battery_readings 91.0 || return
  power_history_mock day
}
# power_battery_readings HEALTH: the properties of UPower's Device interface
# that python-dbusmock 0.39.0's battery lacks, once per battery. The added
# values raise no signal, so the update repeats them for a reader that has
# already read the battery.
power_battery_readings() {
  local readings
  readings="{'Capacity': <$1>, 'UpdateTime': <uint64 $(date +%s)>}" || return
  power_charge_call "$power_charge_battery" org.freedesktop.DBus.Mock.AddProperties org.freedesktop.UPower.Device "$readings" || return
  power_charge_mock_set "$power_charge_battery" "$readings"
}
# power_history_mock day|new|refuse: what the battery's GetHistory answers,
# from now. The reply is UPower 1.91.6's (src/up-history.c and
# up_device_get_history in src/up-device.c): newest first, one point per
# change of the level, and one zero point of state 0 where the daemon
# started. day is a made-up day: a discharge, a night with no reading that
# ends 4% lower, a charge, a level that stays, and a discharge to 64%. new
# holds a daemon start alone, and refuse is a battery with no history.
power_history_mock() {
  local code
  code="$(python3 - "$1" <<'PY_HISTORY'
import sys, time
now = int(time.time())
DAY = [(30, 90, 2), (24.5, 84, 2), (23.6, 82, 2), (22.7, 76, 2), (21.8, 70, 2), (20.9, 63, 2), (20, 57, 2), (19.1, 52, 2),
       (11.2, 0, 0), (11.1, 48, 1), (10.2, 62, 1), (9.3, 78, 1), (8.4, 90, 1), (7.5, 96, 1), (6.6, 100, 4),
       (4.2, 99, 2), (3.3, 91, 2), (2.4, 82, 2), (1.5, 73, 2), (0.6, 66, 2)]
replies = {
    "day": [(now - int(ago * 3600), float(level), state) for ago, level, state in reversed(DAY)],
    "new": [(now, 0.0, 0)],
}
if sys.argv[1] == "refuse":
    print('raise dbus.exceptions.DBusException("device has no history", name="org.freedesktop.UPower.Device.GeneralError")')
else:
    print("ret = %r" % replies[sys.argv[1]])
PY_HISTORY
)" || return
  power_charge_call "$power_charge_battery" org.freedesktop.DBus.Mock.AddMethod org.freedesktop.UPower.Device GetHistory suu 'a(udu)' "$code"
}
# Power's record of the last sleep on battery, and a made-up one that
# ended at 7:10 today after 7 h 12 min and 4%.
power_last_sleep_path() { printf '%s\n' "$home/.local/state/vgshell/plugins/vgs.power/last-sleep.json"; }
power_last_sleep_plant() {
  local record
  record="$(power_last_sleep_path)" || return
  mkdir -p -- "${record%/*}" || return
  python3 - "$record" <<'PY_LAST_SLEEP'
import datetime, json, os, sys
ended = datetime.datetime.now().replace(hour=7, minute=10, second=0, microsecond=0)
with open(os.open(sys.argv[1], os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as record:
    json.dump({"ended": int(ended.timestamp()), "seconds": 25920, "used": 4}, record)
PY_LAST_SLEEP
}
power_charge_state() { ipc smoke statusValues vgs.power | py_reply 'import json,sys
limit = json.load(sys.stdin).get("power", {}).get("chargeLimit", {})
print(json.dumps([limit.get("supported"), limit.get("enabled"), limit.get("end"), limit.get("pending"), bool(limit.get("problem"))]))'; }
power_charge_field() { ipc smoke itemValues panel vgs.power Switch checked,visible,Accessible.name | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r.get("visible") and r.get("Accessible.name") == "Charge limit"]
print("hidden" if not rows else "on" if rows[0]["checked"] else "off")'; }
power_charge_error() {
  local status texts
  status="$(ipc smoke statusValues vgs.power)" || return
  texts="$(ipc smoke itemTexts panel vgs.power Field)" || return
  ipc smoke itemValues panel vgs.power Field error,visible | py_reply 'import json,sys
problem = json.loads(sys.argv[1]).get("power", {}).get("chargeLimit", {}).get("problem", "")
texts = json.loads(sys.argv[2])
rows = json.load(sys.stdin)
print("shown" if problem and sum(r.get("visible") and r.get("error") == problem and problem in t for r,t in zip(rows,texts)) == 1 else "hidden")' "$status" "$texts"
}
power_profile_get() { power_call --dest org.freedesktop.UPower.PowerProfiles --object-path /org/freedesktop/UPower/PowerProfiles --method org.freedesktop.DBus.Properties.Get org.freedesktop.UPower.PowerProfiles ActiveProfile | py_reply "import re,sys; m=re.search(r\"'([^']+)'\", sys.stdin.read()); print(m.group(1) if m else '')"; }
power_profile_set_mock() { power_call --dest org.freedesktop.UPower.PowerProfiles --object-path /org/freedesktop/UPower/PowerProfiles --method org.freedesktop.DBus.Properties.Set org.freedesktop.UPower.PowerProfiles ActiveProfile "<'$1'>" >/dev/null; }
power_on_battery() { power_upower org.freedesktop.DBus.Properties.Set org.freedesktop.UPower OnBattery "<$1>"; }
power_supply() {
  if [[ $power_supply_added == false ]]; then
    power_call --dest org.freedesktop.UPower --object-path /org/freedesktop/UPower/devices/DisplayDevice --method org.freedesktop.DBus.Mock.AddProperty org.freedesktop.UPower.Device PowerSupply "<$1>" >/dev/null
    power_supply_added=true
  else
    power_upower org.freedesktop.DBus.Mock.SetDeviceProperties /org/freedesktop/UPower/devices/DisplayDevice "{'PowerSupply': <$1>}"
  fi
}
power_display() {
  power_upower org.freedesktop.DBus.Mock.SetupDisplayDevice "$1" "$2" "$3" "$3" 100.0 10.0 "$4" "$5" "$6" battery-good 1
  power_supply "$6"
}
power_no_battery() { power_display 0 0 0.0 0 0 false; }
power_discharging() { power_on_battery true; power_display 2 2 "$1" "$2" 0 true; }
power_charging() { power_on_battery false; power_display 2 1 "$1" 0 "$2" true; }
power_start_profiles() { # LOG_PREFIX ACTIVE_PROFILE
  spawn "$sandbox/$1-profiles.log" "${shell_env[@]}" python3 -m dbusmock --system --template upower_power_profiles_daemon
  power_profiles_pid="$spawn_pid"
  expect_poll "the sandbox PowerProfiles mock owns its bus name" true power_bus_has org.freedesktop.UPower.PowerProfiles
  power_profile_set_mock "$2"
}
power_start_mocks() { # LOG_PREFIX [ACTIVE_PROFILE]
  local prefix="$1" active="${2:-balanced}"
  power_supply_added=false
  spawn "$sandbox/$prefix-upower.log" "${shell_env[@]}" python3 -m dbusmock --system --template upower
  power_upower_pid="$spawn_pid"
  expect_poll "the sandbox UPower mock owns its bus name" true power_bus_has org.freedesktop.UPower
  power_start_profiles "$prefix" "$active"
}
power_stop_mock() { python3 - "$1" <<'PY_STOP'
import os, signal, sys
pid = sys.argv[1]
if pid.isdigit() and int(pid) > 1:
    try:
        os.killpg(int(pid), signal.SIGTERM)
    except ProcessLookupError:
        pass
PY_STOP
}
power_stop_mocks() {
  power_stop_mock "$power_upower_pid"
  power_stop_mock "$power_profiles_pid"
  power_upower_pid=""
  power_profiles_pid=""
}

# power_stage_owners: two plugins that declare idle stages and run nothing,
# each service an empty item, so the core's stage record holds the stages
# and no watch starts. acme.power-dim owns the dim, acme.power-away the
# screensaver and the lock, whose time offers the shipped lock's kind of
# list. Both go under PLUGINS; the caller rescans, enables them and
# removes them.
power_stage_owners() { # PLUGINS
  power_stage_owner "$1/acme.power-dim" '{ "schemaVersion": 1, "id": "acme.power-dim", "name": "Dim Owner", "version": "0.1.0", "author": "acme", "description": "smoke fixture that declares the dim stage",
  "kinds": ["service"], "entryPoints": { "service": "Service.qml" }, "capabilities": ["idle"],
  "idleStages": { "dim": { "seconds": "dimAfter" } },
  "settings": { "dimAfter": 120 },
  "schema": { "dimAfter": { "type": "number", "label": "Dim after", "min": 0, "max": 3600, "step": 30, "unit": "seconds" } } }'
  power_stage_owner "$1/acme.power-away" '{ "schemaVersion": 1, "id": "acme.power-away", "name": "Away Owner", "version": "0.1.0", "author": "acme", "description": "smoke fixture that declares the screensaver and lock stages",
  "kinds": ["service"], "entryPoints": { "service": "Service.qml" }, "capabilities": ["idle"],
  "idleStages": { "screensaver": { "seconds": "saverAfter", "enabled": "saverOn" }, "lock": { "seconds": "lockAfter" } },
  "settings": { "saverOn": true, "saverAfter": 150, "lockAfter": 300 },
  "schema": {
    "saverOn": { "type": "boolean", "label": "Start the screensaver" },
    "saverAfter": { "type": "number", "label": "Screensaver after", "min": 0, "max": 3600, "step": 30, "unit": "seconds" },
    "lockAfter": { "type": "number", "label": "Lock after", "min": 0, "max": 3600, "step": 30, "unit": "seconds", "allowCustom": true,
      "presets": [{ "value": 0, "label": "Never" }, { "value": 60 }, { "value": 300 }, { "value": 600 }] } } }'
}
power_stage_owner() { # DIR MANIFEST
  mkdir -p -- "$1"
  printf '%s\n' "$2" >"$1/manifest.json"
  printf 'import QtQuick\nItem { property var shell: null }\n' >"$1/Service.qml"
}
# power_stage_setting CONFIG KEY VALUE: one value of acme.power-away's
# plugins row in the shell configuration CONFIG; null removes it.
power_stage_setting() { python3 - "$@" <<'PY_STAGE'
import json, os, sys
path, key, value = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "acme.power-away"), None)
if row is None:
    row = {"id": "acme.power-away"}
    rows.append(row)
if value is None:
    row.pop(key, None)
else:
    row[key] = value
json.dump(config, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
PY_STAGE
}

# The Power and power menu rows and their screenshot scenes share one
# inert logind transport. Each Can method answers its file under
# power_sleep_replies, and User.Display answers the session id in
# Display, empty for no graphical session. Session.SetIdleHint answers
# only on the path Display names, /org/freedesktop/login1/session/smoke.
power_gdbus_stood=""
power_notify_stood=""
power_gdbus_calls="$sandbox/power-gdbus.calls"
power_set_hold="$sandbox/power-set.hold"
power_set_held="$sandbox/power-set.held"
power_set_release="$sandbox/power-set.release"
power_set_refuse="$sandbox/power-set.refuse"
power_set_refused="$sandbox/power-set.refused"
power_prepare_sleep_1="$sandbox/power-prepare-sleep-1"
power_prepare_sleep_2="$sandbox/power-prepare-sleep-2"
power_prepare_sleep_start="$sandbox/power-prepare-sleep-start"
power_prepare_sleep_signals="$sandbox/power-prepare-sleep.signals"
power_sleep_replies="$sandbox/power-logind-replies"
power_sleep_refuse="$sandbox/power-sleep.refuse"
power_gdbus_saved=""
power_inhibit_stood=""
power_inhibit_calls="$sandbox/power-inhibit.calls"

power_stand() {
  local name="$1"
  if [[ -e $shim/$name ]]; then
    case "$name" in
      notify-send) power_notify_stood=yes ;;
      gdbus) power_gdbus_stood=yes ;;
      systemd-inhibit) power_inhibit_stood=yes ;;
    esac
    sentinel_stand_over "$shim/$name"
  else
    case "$name" in
      notify-send) power_notify_stood=no ;;
      gdbus) power_gdbus_stood=no ;;
      systemd-inhibit) power_inhibit_stood=no ;;
    esac
    cat >"$shim/$name" && chmod 755 "$shim/$name"
  fi
}

power_restore_stand() {
  if [[ $2 == yes ]]; then sentinel_restore "$shim/$1"; else power_unlink "$shim/$1"; fi
}

# Own only the private PATH link the harness created. Keep its exact link
# value beside it; neither the acquisition nor restoration follows it.
power_hide_gdbus() {
  local real_gdbus
  "$source_repo/scripts/smoke/gpu-fence.sh" --check || {
    echo 'power: gdbus-path=world-unproved' >&2
    return 1
  }
  real_gdbus="$(command -v gdbus)" || return
  power_gdbus_saved="$(mktemp -d "$sandbox/power-gdbus.XXXXXX")" || return
  local status=0
  python3 - "$sandbox" "$shell_host_path" "$power_gdbus_saved" "$real_gdbus" <<'PY_GDBUS_HIDE' || status=$?
import os, pathlib, sys
root, host, saved, expected = map(pathlib.Path, sys.argv[1:])
if root.resolve(strict=True) != root or host != root / "host-path" or host.resolve(strict=True) != host or saved.parent != root or saved.resolve(strict=True) != saved:
    raise SystemExit("power: gdbus-path=outside-private-world")
link = host / "gdbus"
if not link.is_symlink() or os.readlink(link) != str(expected):
    raise SystemExit("power: gdbus-path=unexpected-link")
(saved / "target").write_text(os.readlink(link))
os.rename(link, saved / "gdbus")
PY_GDBUS_HIDE
  if ((status != 0)) && [[ ! -L $power_gdbus_saved/gdbus ]]; then
    # A failed acquisition left only scratch. Do not restore over the link.
    power_gdbus_saved=""
  fi
  return "$status"
}

power_restore_gdbus_path() {
  [[ -n $power_gdbus_saved ]] || return 0
  python3 - "$sandbox" "$shell_host_path" "$power_gdbus_saved" <<'PY_GDBUS_RESTORE' || return
import os, pathlib, sys
root, host, saved = map(pathlib.Path, sys.argv[1:])
if root.resolve(strict=True) != root or host != root / "host-path" or host.resolve(strict=True) != host or saved.parent != root or saved.resolve(strict=True) != saved:
    raise SystemExit("power: gdbus-restore=outside-private-world")
link, held = host / "gdbus", saved / "gdbus"
if not held.is_symlink() or os.readlink(held) != (saved / "target").read_text():
    raise SystemExit("power: gdbus-restore=ownership-lost")
if os.path.lexists(link):
    raise SystemExit("power: gdbus-restore=destination-changed")
# Hard-linking the symlink itself refuses an occupied destination.
os.link(held, link, follow_symlinks=False)
held.unlink()
(saved / "target").unlink()
saved.rmdir()
PY_GDBUS_RESTORE
  power_gdbus_saved=""
}

power_sleep_transport_ready() {
  [[ ${shell_start_path%%:*} == "$shim" && -x $shim/gdbus && $(shell_resolves gdbus) == "$shim/gdbus" ]] || {
    echo 'power: sleep-transport=not-owned' >&2
    return 1
  }
  echo ready
}


power_logind_start() {
  local real_gdbus saved
  saved="$(sentinel_saved "$shim/gdbus")" || return
  if [[ -n $power_gdbus_saved || -e $saved || -L $saved ||
        -e $shim/gdbus.next || -L $shim/gdbus.next ]]; then
    echo 'power: sleep-transport=already-owned' >&2
    return 1
  fi
  power_gdbus_stood=""
  power_hide_gdbus || return
  real_gdbus="$(readlink -- "$power_gdbus_saved/gdbus")" || return
  : >"$power_gdbus_calls" || return
  mkdir -p -- "$power_sleep_replies" || return
  printf 'yes\n' >"$power_sleep_replies/CanSuspend" || return
  printf 'no\n' >"$power_sleep_replies/CanHibernate" || return
  printf 'no\n' >"$power_sleep_replies/CanSuspendThenHibernate" || return
  printf 'no\n' >"$power_sleep_replies/CanReboot" || return
  printf 'no\n' >"$power_sleep_replies/CanPowerOff" || return
  : >"$power_sleep_replies/Display" || return
  power_stand gdbus <<EOF_STAND || return
#!/usr/bin/env bash
python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$power_gdbus_calls"
logind=false
for word in "\$@"; do
  case "\$word" in org.freedesktop.login1|org.freedesktop.login1.*|--dest=org.freedesktop.login1) logind=true ;; esac
done
if [[ \$logind == true ]]; then
  if [[ \${1:-} == call ]]; then
    method=""
    for ((i=1; i<=\$#; i++)); do
      if [[ \${!i} == --method ]]; then j=\$((i+1)); method="\${!j}"; break; fi
    done
    case "\$method" in
      org.freedesktop.login1.Manager.CanSuspend|org.freedesktop.login1.Manager.CanHibernate|org.freedesktop.login1.Manager.CanSuspendThenHibernate|org.freedesktop.login1.Manager.CanReboot|org.freedesktop.login1.Manager.CanPowerOff)
        read -r answer <"$power_sleep_replies/\${method##*.}" || exit 65
        printf "('%s',)\\n" "\$answer"
        exit 0 ;;
      org.freedesktop.DBus.Properties.Get)
        [[ " \$* " == *" --object-path /org/freedesktop/login1/user/self "*" org.freedesktop.login1.User Display "* ]] || exit 64
        read -r session <"$power_sleep_replies/Display" || session=""
        if [[ -n \$session ]]; then printf "(<('%s', objectpath '/org/freedesktop/login1/session/smoke')>,)\\n" "\$session"
        else echo "(<('', objectpath '/')>,)"; fi
        exit 0 ;;
      org.freedesktop.login1.Session.SetIdleHint)
        [[ " \$* " == *" --object-path /org/freedesktop/login1/session/smoke "* ]] || exit 64
        echo '()'
        exit 0 ;;
      org.freedesktop.login1.Manager.Suspend|org.freedesktop.login1.Manager.Hibernate|org.freedesktop.login1.Manager.SuspendThenHibernate)
        [[ \${!#} == false ]] || exit 64
        [[ ! -e "$power_sleep_refuse" ]] || exit 1
        echo '()'
        exit 0 ;;
      *) exit 64 ;;
    esac
  fi
  [[ \${1:-} == monitor ]] || exit 64
  echo 'Monitoring signals from all objects owned by org.freedesktop.login1'
  while :; do
    until [[ -e "$power_prepare_sleep_1" || -e "$power_prepare_sleep_2" || -e "$power_prepare_sleep_start" ]]; do sleep 0.05; done
    if [[ -e "$power_prepare_sleep_start" ]]; then
      rm -f -- "${power_prepare_sleep_start:?}"
      echo '/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)'
      continue
    fi
    if [[ -e "$power_prepare_sleep_1" ]]; then trigger="$power_prepare_sleep_1"; else trigger="$power_prepare_sleep_2"; fi
    rm -f -- "\$trigger"
    echo '/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)'
    printf 'power-resume-emission pid=%s ppid=%s trigger=%s\n' "\$\$" "\$PPID" "\${trigger##*/}" >>"$power_prepare_sleep_signals"
  done
fi
if [[ " \$* " == *" org.freedesktop.DBus.Properties.Set "* && " \$* " == *" org.freedesktop.UPower.PowerProfiles "* ]]; then
  if mv -T -- "$power_set_hold" "$power_set_held" 2>/dev/null; then
    until [[ -e "$power_set_release" ]]; do sleep 0.05; done
  elif mv -T -- "$power_set_refuse" "$power_set_refused" 2>/dev/null; then
    exit 1
  fi
fi
exec env DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/system-bus" "$real_gdbus" "\$@"
EOF_STAND

  power_sleep_transport_ready
}

power_logind_stop() {
  [[ -n $power_gdbus_saved ]] || return 0
  local saved status=0
  case "$power_gdbus_stood" in
    yes)
      saved="$(sentinel_saved "$shim/gdbus")" || return
      if [[ -e $saved ]]; then sentinel_restore "$shim/gdbus" || status=1; fi
      power_unlink "$shim/gdbus.next" || status=1
      ;;
    no)
      power_unlink "$shim/gdbus" || status=1
      ;;
  esac
  ((status == 0)) || return "$status"
  power_gdbus_stood=""
  power_restore_gdbus_path
}

# power_idle_inhibit_start: a systemd-inhibit stand-in for the core's logind
# idle inhibitor, which takes no lock. It answers only --what=idle: it
# appends ["take", ARGV...] to power_inhibit_calls, runs its command as
# systemd-inhibit does, and appends ["release"] when that command ends or
# TERM ends the stand-in. Any other lock exits 64. power_idle_inhibit_stop
# restores what stood there.
power_idle_inhibit_start() {
  : >"$power_inhibit_calls" || return
  power_stand systemd-inhibit <<EOF_INHIBIT
#!/usr/bin/env bash
[[ " \$* " == *" --what=idle "* ]] || exit 64
record() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "\$@" >>"$power_inhibit_calls"; }
child=""
trap 'kill -TERM "\$child" 2>/dev/null; record release; exit 0' TERM
record take "\$@"
words=("\$@")
while [[ \${words[0]:-} == --* ]]; do words=("\${words[@]:1}"); done
"\${words[@]}" <&0 &
child=\$!
wait "\$child"
status=\$?
record release
exit "\$status"
EOF_INHIBIT
}

power_idle_inhibit_stop() {
  [[ -n $power_inhibit_stood ]] || return 0
  power_restore_stand systemd-inhibit "$power_inhibit_stood" || return
  power_inhibit_stood=""
}
