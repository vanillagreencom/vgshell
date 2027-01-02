# Manage widgets removes the stock Clock and adds it at the clicked left
# section. The remounted widget keeps its saved format and opens the
# calendar, which a click on the bar's bottom edge over it closes. The
# four clock settings appear on Clock's page, and the Bar page draws no
# Clock section. No latency budget: reads poll state.
# loads: shell/Hosts/SummonPopup.qml -- a startup file the row observes
set -euo pipefail
devices_ready clock || return 0

clock_saved="$sandbox/clock-before-chooser.json"
cp -- "$home/.config/vgshell/shell.json" "$clock_saved"
clock_link() {
  python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1"
}
clock_restore() {
  : >"$devices_dir/clock-release"
  device_reply_clear timedatectl
  device_reply_clear locate
  printf 'UTC\n' >"$devices_dir/timezone"
  cp -- "$clock_saved" "$home/.config/vgshell/shell.json.tmp" &&
    mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json" ||
    { fail "the original Clock placement could not be restored"; return 1; }
  expect "the original Clock placement reloads" ok ipc shell reloadConfig
  expect "the private Wi-Fi link returns to disconnected" ok clock_link wifi-down
}
smoke_row_abandon=(clock_restore)

# The section holding one mounted and visible Clock with a nonempty box.
clock_section() {
  ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
matches=[(s["section"], e) for s in json.load(sys.stdin)["sections"] for e in s["entries"] if e["id"]=="vgs.clock"]
if not matches: print("absent")
elif len(matches)==1:
    section, entry=matches[0]
    print(section if entry["present"] and entry["visible"] and min(entry["box"][2:])>0 else "unmounted")
else: print("duplicate")'
}
aw_open left
expect_poll "Manage widgets lists the placed Clock with its switch on" '["Switch", "", true]' aw_control vgs.clock
aw_click vgs.clock control
expect_poll "the switch removes Clock from the saved bar layout" False aw_placed vgs.clock
expect_poll "no Clock stays mounted after removal" absent bar_clock_format
expect_poll "Manage widgets still offers Clock with its switch off" '["Switch", "", false]' aw_control vgs.clock
aw_click vgs.clock control
expect_poll "the chooser saves Clock in the clicked left section" '{"left":["vgs.workspaces","vgs.clock"],"center":["acme.tick"],"right":[]}' bar_saved_layout
expect_poll "the switch places Clock at the clicked left section" left clock_section
expect_poll "the remounted Clock receives its saved format" '"dddd HH:mm"' bar_clock_format
expect "the widget chooser closes" ok ipc shell hide window vgs.bar
expect_poll "the bar is ready for a clock click" 0 window_count Bar

expect "clicking the re-added Clock reaches it" ok bar_clock_click
expect_poll "the re-added Clock opens the calendar on the current month" "$(calendar_want 0)" calendar_read
expect_poll "the calendar presents a frame" drawn ipc smoke windowDrawn panel vgs.clock
expect "the anchored calendar opens as a popup" 0 layer_count vgs:panel
# The calendar hangs from the bar's bottom edge, so no popup covers the
# bar's last rows. The y comes from the bar's box, not the button's, so the
# click stays on the bar whatever height the button's hit area takes.
clock_bar_edge_click() {
  local bar clock x y
  bar="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar)" && [[ $bar == \[* ]] || return 1
  clock="$(ipc smoke instanceGeometry "$(bar_key)" vgs.clock)" && [[ $clock == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; bx,by,bw,bh=json.loads(sys.argv[1]); cx,cy,cw,ch=json.loads(sys.argv[2]); print(int(cx + cw / 2), int(by + bh) - 2)' "$bar" "$clock") || return 1
  click "$x" "$y"
}
if clock_bar_edge_click; then
  ok "the click on the bar's bottom edge over the Clock is sent"
else
  fail "the click on the bar's bottom edge over the Clock was not sent"
  expect "the Clock calendar accepts hide after the missed click" ok ipc shell hide panel vgs.clock
fi
expect_poll "the click on the bar's bottom edge closes the calendar" closed calendar_read

clock_setting() {
  local reply
  reply="$(ipc smoke invokeInstance window vgs.settings fieldChoice "{\"id\":\"vgs.clock\",\"key\":\"$1\"}")" || return
  py_reply 'import json,sys
raw=sys.stdin.read().strip()
print(json.dumps(json.loads(raw)["value"]) if raw.startswith("{") else raw)' <<<"$reply"
}
settings_page_open vgs.clock
expect_poll "the Clock format field reads the saved format" '"dddd HH:mm"' clock_setting clockFormat
expect_poll "the Calendar field reads the saved address" '"https://example.invalid/calendar/{year}/{month}/{day}"' clock_setting calendarUrl
expect_poll "the Open with field reads the saved browser profile" '"chromium/Default"' clock_setting openWith

# The stand-ins own the whole effect. Inspect argv, the confirmed reading
# and the Settings field independently, including on a refusal.
clock_zone_field() {
  ipc smoke invokeInstance window vgs.settings fieldChoice '{"id":"vgs.clock","key":"timeZone"}'
}
clock_zone_state() {
  clock_zone_field | py_reply 'import json,sys
row=json.load(sys.stdin)
print(json.dumps([row["value"],row["text"],len(row["model"])]))'
}
clock_zone_pick() {
  local index
  index="$(clock_zone_field | py_reply 'import json,sys
print(next(i for i,r in enumerate(json.load(sys.stdin)["model"]) if r["value"] == sys.argv[1]))' "$1")" || return
  ipc smoke invokeInstance window vgs.settings chooseField "{\"id\":\"vgs.clock\",\"key\":\"timeZone\",\"index\":$index}"
}
clock_zone_problem() {
  ipc smoke readMatchingDescendant window vgs.settings SettingField key timeZone problem | py_reply 'import json,sys
print(bool(json.load(sys.stdin)))'
}
clock_zone_step() {
  ipc smoke readMatchingDescendant window vgs.settings SettingField key timeZone problem | py_reply 'import json,sys
print(sys.argv[1] in (json.load(sys.stdin) or ""))' "$1"
}
clock_map_link() {
  ipc smoke itemValues window vgs.settings LinkText linked,links | py_reply 'import json,sys
print(any(row["linked"] and any(link.get("page") == "vgs.clock" and link.get("tab") == "Settings/tool:libKF6I18nLocaleData.so.6" for link in row["links"]) for row in json.load(sys.stdin)))'
}
clock_zone_writes() {
  device_calls timedatectl | py_reply 'import json,sys
print(json.dumps([a for a in json.load(sys.stdin) if "set-timezone" in a]))'
}
clock_read_after_write() {
  device_calls timedatectl | py_reply 'import json,sys
calls=json.load(sys.stdin)
at=max(i for i,a in enumerate(calls) if "set-timezone" in a)
print(calls[at:at+2] == [["--no-ask-password","set-timezone",sys.argv[1]],["show","--property=Timezone","--value"]])' "$1"
}
clock_zone_filtered() {
  clock_zone_field | py_reply 'import json,sys
row=json.load(sys.stdin)["list"]
print(row["open"] and row["entries"] == 1)'
}
clock_zone_open() {
  clock_zone_field | py_reply 'import json,sys
row=json.load(sys.stdin)["list"]
print(row["open"] and row["entries"] == 410)'
}
expect_poll "the time zone starts at the confirmed system reading" '["", "UTC", 410]' clock_zone_state
expect "manual mode makes no location request" '[]' device_calls locate
expect "the clock makes no startup write" '[]' clock_zone_writes
expect "the time zone field takes focus" focused ipc smoke invokeInstance window vgs.settings focusField '{"id":"vgs.clock","key":"timeZone"}'
type_keys -k space || fail "the time zone list did not open"
expect_poll "the full list opens" True clock_zone_open
type_keys tokyo || fail "the time zone search did not receive the city"
expect_poll "search finds one city" True clock_zone_filtered
type_keys -k Return || fail "the time zone choice did not receive Return"
expect_poll "the manual choice clears after confirmation" '["", "Asia/Tokyo", 410]' clock_zone_state
expect_poll "the bar receives the confirmed zone" '"Asia/Tokyo"' ipc smoke readInstance "$(bar_key)" vgs.clock zone
expect "manual selection uses the noninteractive command" '[["--no-ask-password", "set-timezone", "Asia/Tokyo"]]' clock_zone_writes
device_reply --stderr "Permission denied" timedatectl 1 "" --no-ask-password set-timezone Europe/Paris
expect "a second manual choice reaches the service" chosen clock_zone_pick Europe/Paris
expect_poll "refusal leaves the confirmed zone selected" '["", "Asia/Tokyo", 410]' clock_zone_state
expect_poll "the refusal reaches the time zone field" True clock_zone_problem
expect_poll "the refusal names the permission to check" True clock_zone_step "Check your account’s permission to change the system time zone."
expect "the refusal caused just one attempted write" '[["--no-ask-password", "set-timezone", "Asia/Tokyo"], ["--no-ask-password", "set-timezone", "Europe/Paris"]]' clock_zone_writes
expect "manual attempts make no location request" '[]' device_calls locate
device_reply timedatectl 0 "" --no-ask-password set-timezone Europe/London
expect "a successful command can leave another zone in effect" chosen clock_zone_pick Europe/London
expect_poll "the write is followed by a fresh system read" True clock_read_after_write Europe/London
expect_poll "Settings displays the actual zone after a mismatched readback" '["", "Asia/Tokyo", 410]' clock_zone_state
expect_poll "the bar displays the same actual zone" '"Asia/Tokyo"' ipc smoke readInstance "$(bar_key)" vgs.clock zone
expect_poll "the mismatch reaches the field" True clock_zone_problem
expect_poll "the mismatch offers a retry" True clock_zone_step "The system kept a different time zone. Try again."

# A failed verification cannot turn the previously confirmed name into
# authority for a subsequent equality shortcut. Reopening Settings must
# recover even if a failed read left an empty or stale list.
device_reply timedatectl 1 "" show --property=Timezone --value
expect "the system accepts a change with unreadable verification" chosen clock_zone_pick Pacific/Pago_Pago
expect_poll "the verification failure invalidates authority" false ipc smoke readInstance service vgs.clock authoritative
expect_poll "the failed request clears to the last confirmed name" '["", "Asia/Tokyo", 410]' clock_zone_state
expect_poll "the field reports the unreadable confirmation" True clock_zone_problem
expect_poll "the unreadable confirmation explains how to check again" True clock_zone_step "Reopen Clock settings to check the current time zone."
device_reply_clear timedatectl
settings_page_close vgs.clock
settings_page_open vgs.clock
expect_poll "a new visit confirms the actual saved zone" '["", "Pacific/Pago_Pago", 410]' clock_zone_state
expect_poll "a successful reread clears the read error" False clock_zone_problem
expect "the original manual zone can be restored" chosen clock_zone_pick Asia/Tokyo
expect_poll "the restored zone is confirmed" '["", "Asia/Tokyo", 410]' clock_zone_state

# A restored configuration is not a Settings choice. It cannot start a
# location lookup in a running manual session, even on a link change.
user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json,sys
config=json.load(open(sys.argv[1]))
next(row for row in config["plugins"] if row["id"]=="vgs.clock")["timeZone"]="automatic"
print(json.dumps(config))
PY
expect "a saved Automatic value can be restored" ok ipc shell reloadConfig
expect_poll "the unclaimed value clears to manual mode" '["", "Asia/Tokyo", 410]' clock_zone_state
expect_poll "the service rejects the restored opt-in" false ipc smoke readInstance service vgs.clock automatic
expect "the restored value started no lookup" '[]' device_calls locate
expect "the private link starts disconnected" ok clock_link wifi-down
clock_lib="$shell_tree/shell/../bin/lib"
clock_version="$(ipc shell version)"
device_reply locate 0 America/New_York "$clock_lib" "$clock_version"
expect "Automatic is a deliberate choice" chosen clock_zone_pick automatic
expect_poll "Automatic confirms the location and keeps its mode" '"America/New_York"' ipc smoke readInstance service vgs.clock confirmed
expect_poll "Automatic remains selected" '["automatic", "Automatic", 410]' clock_zone_state
expect_poll "a confirmed change clears the refusal" False clock_zone_problem
expect "the single location request carries the library path and version" "$(words "$clock_lib" "$clock_version" | py_reply 'import json,sys; print(json.dumps([json.load(sys.stdin)]))')" device_calls locate
expect "the location uses the same noninteractive write" True clock_read_after_write America/New_York
device_reply locate 0 Pacific/Kiritimati "$clock_lib" "$clock_version"
clock_connecting() {
  python3 - "$rt_dir/system-bus" <<'PY'
import dbus, os, pathlib, sys
path = pathlib.Path(sys.argv[1])
if os.environ.get("VGS_TEST_RUN") != "1" or not path.parent.name.startswith("vs.") or not path.is_socket():
    raise ValueError("Clock requires the sandbox bus")
bus = dbus.bus.BusConnection("unix:path=" + str(path))
nm = "org.freedesktop.NetworkManager"
device = bus.get_object(nm, "/org/freedesktop/NetworkManager/Devices/wlan0")
mock = dbus.Interface(device, "org.freedesktop.DBus.Mock")
# NM_DEVICE_STATE_CONFIG precedes the fixture's activated state.
mock.UpdateProperties(nm + ".Device", dbus.Dictionary({"State": dbus.UInt32(50)}, signature="sv"))
print("ok")
PY
}
clock_key_changed() {
  ipc smoke readInstance service vgs.clock networkKey | py_reply 'import json,sys
def wifi_state(key):
    return next((state for name,state,_ in json.loads(key) if name == "wlan0"), None)
state = wifi_state(json.load(sys.stdin))
print(state is not None and state != wifi_state(json.loads(sys.argv[1])))' "$clock_disconnected_key"
}
clock_lookup_count() {
  device_calls locate | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'
}
clock_disconnected_key="$(ipc smoke readInstance service vgs.clock networkKey)"
expect "wlan0 starts configuring on the private fixture" ok clock_connecting
expect_poll "Clock sees the intermediate Wi-Fi state" True clock_key_changed
expect "wlan0 connects on the private NetworkManager fixture" ok clock_link wifi-up
expect_poll "the physical transition refreshes Automatic" '"Pacific/Kiritimati"' ipc smoke readInstance service vgs.clock confirmed
expect_poll "the new location is written and verified" True clock_read_after_write Pacific/Kiritimati
expect_poll "Automatic stays selected across a link change" '["automatic", "Automatic", 410]' clock_zone_state
expect "the whole Wi-Fi connection takes one more lookup" 2 clock_lookup_count
clock_writes_before_failure="$(clock_zone_writes)"
device_reply locate 1 offline "$clock_lib" "$clock_version"
expect "wlan0 disconnects on the private fixture" ok clock_link wifi-down
expect_poll "an unavailable fix reports a problem" True clock_zone_problem
expect_poll "an unavailable fix offers manual selection" True clock_zone_step "Choose a city in Time zone."
expect "no fix keeps the last system zone" '"Pacific/Kiritimati"' ipc smoke readInstance service vgs.clock confirmed
expect "no fix issues no further write" "$clock_writes_before_failure" clock_zone_writes
device_reply locate 1 map "$clock_lib" "$clock_version"
expect "the private link reconnects with the map missing" ok clock_link wifi-up
expect_poll "the field links the missing map to its tool row on Clock Settings" True clock_map_link
expect "manual mode resumes" chosen clock_zone_pick ""
expect_poll "manual mode clears the location problem" False clock_zone_problem

# Hold a valid fix until the user switches back to manual. A late reply
# must not change the system zone. The marker is private to this row.
device_reply locate 0 Pacific/Pago_Pago "$clock_lib" "$clock_version"
python3 - "$devices_dir/replies/locate.json" "$clock_lib" "$clock_version" <<'PY'
import json, os, sys
path, *argv = sys.argv[1:]
rows = json.load(open(path))
next(row for row in rows if row["argv"] == argv)["wait"] = "clock-release"
with open(path + ".next", "w") as out:
    json.dump(rows, out)
os.replace(path + ".next", path)
PY
clock_fix_held() { [[ -f $devices_dir/clock-release.waiting ]] && echo held || echo pending; }
expect "Automatic requests a fresh fix" chosen clock_zone_pick automatic
expect_poll "the stand-in holds the fix" held clock_fix_held
expect "a manual choice supersedes the held fix" chosen clock_zone_pick ""
expect_poll "manual shows the confirmed zone again" '["", "Pacific/Kiritimati", 410]' clock_zone_state
: >"$devices_dir/clock-release"
expect_poll "the obsolete lookup finishes" '""' ipc smoke readInstance service vgs.clock phase
expect "manual mode ignores a physical network change" ok clock_link wifi-down
expect "the obsolete fix issued no write" "$clock_writes_before_failure" clock_zone_writes
settings_page_close vgs.clock

# The private monitor streams the timedated property signal. The stated
# value is deliberately different from the authoritative show reply.
clock_monitor_ready() { [[ -s $devices_dir/clock-events.ready ]] && echo ready || echo waiting; }
clock_external_change() {
  [[ -s $devices_dir/clock-events.ready && -p $devices_dir/clock-events ]] || return 1
  printf '%s\n' "$1" >"$devices_dir/timezone"
  printf '%s\n' 'signal time=1.000000 sender=:1.1 -> destination=(null destination) serial=2 path=/org/freedesktop/timedate1; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged' \
    '   string "org.freedesktop.timedate1"' '   array [' '      dict entry(' '         string "Timezone"' \
    '         variant             string "Asia/Tokyo"' '      )' '   ]' '   array [' '   ]' >"$devices_dir/clock-events"
  echo sent
}
expect_poll "the timedated subscription is listening" ready clock_monitor_ready
clock_monitor_args() {
  device_calls clock-monitor | py_reply 'import json,sys
calls=json.load(sys.stdin)
print(bool(calls) and all(call == ["--system",sys.argv[1]] for call in calls))' \
    "type='signal',sender='org.freedesktop.timedate1',path='/org/freedesktop/timedate1',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',arg0='org.freedesktop.timedate1'"
}
expect "Clock listens only for timedated property changes" True clock_monitor_args
expect "the calendar opens for an external change" ok bar_clock_click
expect_poll "the calendar receives the last confirmed zone" '"Pacific/Kiritimati"' ipc smoke readInstance panel vgs.clock zone
type_keys -k Right || fail "the calendar did not receive Right"
expect_poll "a deliberately browsed month is shown" "$(calendar_want 1)" calendar_read
expect "the external change requests readback" sent clock_external_change Pacific/Pago_Pago
expect_poll "the calendar receives the new confirmation" '"Pacific/Pago_Pago"' ipc smoke readInstance panel vgs.clock zone
expect_poll "the bar receives the same confirmation" '"Pacific/Pago_Pago"' ipc smoke readInstance "$(bar_key)" vgs.clock zone
expect "the browsed month survives" "$(calendar_want 1)" calendar_read
expect "the calendar closes after the external change" ok ipc shell hide panel vgs.clock

clock_bar_heading() {
  ipc smoke itemTexts window vgs.settings SectionHeader | py_reply 'import json,sys
headings={t for group in json.load(sys.stdin) for t in group}
print("Bar" in headings and "Clock" not in headings)'
}
settings_page_open vgs.bar
expect_poll "the Bar page shows its Bar section without a Clock section" True clock_bar_heading
settings_page_close vgs.bar

clock_restore
expect "Clock rereads the restored fixture zone" sent clock_external_change UTC
expect_poll "the fixture zone is restored" '"UTC"' ipc smoke readInstance service vgs.clock confirmed
expect_poll "Clock returns to its original centre section" center clock_section
smoke_row_abandon=()
