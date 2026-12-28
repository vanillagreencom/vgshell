# Sourced by scripts/sandbox-shots.sh.

# The Clock's calendar open under its bar widget, as a click on the clock
# opens it: anchored to the clock's button, so the summon host builds a
# SummonPopup rather than the overlay layer of an unanchored summon. The
# shot's item box spans the bar band down to the calendar's bottom, so a
# crop shows where the calendar hangs from the bar.

scene_clock-calendar_ships() { ships_plugin vgs.bar vgs.clock vgs.settings; }

clock_calendar_built() { ipc shell built | py_reply 'import json,sys; print(any(r["id"] == "vgs.clock" for r in json.load(sys.stdin).get("panel", [])))'; }

# The calendar's window as `TYPE shown|hidden settled|moving`, or the
# probe's state while there is none.
clock_calendar_window() {
  ipc smoke summonWindowState panel vgs.clock | py_reply 'import json,sys
s = json.load(sys.stdin)
if s["state"] != "present": print(s["state"]); sys.exit()
print(s["type"], "shown" if s["visible"] else "hidden", "settled" if s["motionProgress"] == 1 else "moving")'
}

# clock_calendar_box BAR WIDGET CALENDAR: from the bar's top to the
# calendar's bottom, across the clock widget and the calendar, each box
# `[x, y, w, h]` on the output; the readings as given when one is not a box.
clock_calendar_box() {
  python3 -c 'import json,sys
try:
    bar, widget, calendar = (json.loads(a) for a in sys.argv[1:])
    left = min(widget[0], calendar[0])
    right = max(widget[0] + widget[2], calendar[0] + calendar[2])
    print(json.dumps([left, bar[1], right - left, calendar[1] + calendar[3] - bar[1]]))
except (ValueError, TypeError, IndexError):
    print(" ".join(sys.argv[1:]))' "$@"
}

scene_clock-calendar() { # MODE
  local bar widget calendar name="clock-calendar-$1"
  expect_poll "the calendar is closed before the $1 shot" False clock_calendar_built
  bar_widget_reveal vgs.clock || { fail "the clock could not be revealed on the bar"; return; }
  click_centre "$(bar_key)" vgs.clock || { fail "the click on the clock failed"; return; }
  expect_poll "the click on the clock builds the calendar" True clock_calendar_built
  summon_drawn panel vgs.clock || fail "the calendar never drew"
  expect_poll "the calendar opens anchored to the clock and settles" "SummonPopup shown settled" clock_calendar_window
  take "$name"
  bar="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar)" || bar=unreadable
  widget="$(widget_box vgs.clock)" || widget=unreadable
  calendar="$(ipc smoke instanceGeometry panel vgs.clock)" || calendar=unreadable
  printf 'sandbox-shots: clock-calendar mode=%s bar=%s widget=%s calendar=%s\n' "$1" "$bar" "$widget" "$calendar"
  record_item "$name" "$(clock_calendar_box "$bar" "$widget" "$calendar")"
  expect "the calendar hides after the $1 shot" ok ipc shell hide panel vgs.clock
  expect_poll "the calendar is gone after the $1 shot" False clock_calendar_built
  settings_page_open vgs.clock
  expect_poll "Clock Settings draws" drawn ipc smoke windowDrawn window vgs.settings
  name="clock-settings-$1"
  take "$name"
  record_item "$name" "$(ipc smoke instanceGeometry window vgs.settings)"
  settings_page_close vgs.clock
}
