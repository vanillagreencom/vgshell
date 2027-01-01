# Sourced by scripts/sandbox-shots.sh.

scene_power_ships() { ships_plugin vgs.power; }

scene_power_order() { echo 15; }

scene_power() { # MODE
  devices_ready power-shot || return 0
  # The scene also captures the baseline tree's duration control.
  local awake_on=120 awake_no_battery=0 awake_off=end
  local -a awake_target=(Field "Time left")
  if [[ -f $tree/shell/plugins/vgs.power/manifest.json ]] &&
    grep -q '"stayAwakeOn"' "$tree/shell/plugins/vgs.power/manifest.json"; then
    awake_on=on awake_no_battery=on awake_off=off
    awake_target=(Field "Stay awake")
  fi
  power_logind_start || return
  printf 'yes\n' >"$power_sleep_replies/CanHibernate"
  printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  devices_usb_wake disabled
  power_start_mocks shots-power balanced
  tree_rescan "the Power shots' fake daemon is scanned"
  power_charge_add_hid
  expect "the power shot starts with a discharging battery object" "/org/freedesktop/UPower/devices/mock_BAT0" power_add_battery 64.0 7200
  power_charge_setup
  power_discharging 64.0 7200
  # A tree with the chart also draws the last sleep, read at the enable.
  local history=no
  if [[ -f $tree/shell/Ui/feedback/LevelChart.qml ]]; then history=yes; fi
  [[ $history == no ]] || power_last_sleep_plant
  expect "Power enables for its shot" ok ipc shell setPluginEnabled vgs.power true
  expect "Power's requirement notice is absent" null notice_shown
  expect "Power's widget is placed for its shot" ok ipc shell setPluginPlaced vgs.power true
  expect_poll "Power's service reads the fake battery" 64 power_shot_level
  park_pointer
  take "power-$1-bar"
  click_centre "$(bar_key)" vgs.power || fail "opening Power from its widget failed"
  expect_poll "Power opens its panel" shown power_shot_panel
  park_pointer
  [[ $history == no ]] || expect_poll "the panel shot reads the made-up day" ready power_shot_history_state
  take "power-$1-panel"
  power_shot_charge_limits "$1"
  expect "Power's panel hides" ok ipc shell hide panel vgs.power
  if [[ $history == yes ]]; then
    power_shot_history "$1"
    power_shot_laptop "$1"
    power_unlink "$(power_last_sleep_path)"
  fi
  # A tree that ships Stay awake shows it on in the bar and flyout.
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts for its shot" ok ipc vgs.power invoke stay-awake "$awake_on"
    expect_poll "Power publishes Stay awake on" True power_shot_stay_awake
    park_pointer
    take "power-$1-bar-stay-awake"
    click_centre "$(bar_key)" vgs.power || fail "opening Power with Stay awake on failed"
    expect_poll "Power opens its panel with Stay awake on" shown power_shot_panel
    park_pointer
    take "power-$1-panel-stay-awake"
    expect "Power's Stay awake panel hides" ok ipc shell hide panel vgs.power
    expect "Stay awake ends for its shot" ok ipc vgs.power invoke stay-awake "$awake_off"
    expect_poll "Power publishes Stay awake off" False power_shot_stay_awake
  fi
  if [[ -f $tree/shell/plugins/vgs.power/Pane.qml ]]; then
    power_shot_pane "$1" "$awake_on" "$awake_off" "${awake_target[@]}" || return 1
  else
    power_shot_pages "$1" ""
  fi
  notes_on "Power notice shots"
  power_discharging 19.0 1800
  expect_poll "Power sends its low battery notice" 1 notes_on_screen
  take "power-$1-notice-low"
  notes_clear "Power low notice shot"
  power_discharging 9.0 600
  expect_poll "Power sends its critical battery notice" 1 notes_on_screen
  take "power-$1-notice-critical"
  notes_off "Power notice shots"
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <false>}"
  power_no_battery
  expect_poll "Power's service reads no battery" False power_shot_battery
  click_centre "$(bar_key)" vgs.power || fail "opening Power with no battery failed"
  expect_poll "Power opens its panel with no battery" shown power_shot_panel
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the no-battery charge-limit shot reads no supported system battery" '[false, false, 0, false, false]' power_charge_state
    expect_poll "the no-battery shot hides the charge switch" hidden power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-no-battery"
  expect "Power's panel with no battery hides" ok ipc shell hide panel vgs.power
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts with no battery for its shot" ok ipc vgs.power invoke stay-awake "$awake_no_battery"
    expect_poll "Power publishes Stay awake on with no battery" True power_shot_stay_awake
    park_pointer
    take "power-$1-bar-no-battery-stay-awake"
    click_centre "$(bar_key)" vgs.power || fail "opening Power with no battery and Stay awake on failed"
    expect_poll "Power opens its panel with no battery and Stay awake on" shown power_shot_panel
    park_pointer
    take "power-$1-panel-no-battery-stay-awake"
    expect "Power's no-battery Stay awake panel hides" ok ipc shell hide panel vgs.power
    expect "Stay awake ends with no battery" ok ipc vgs.power invoke stay-awake "$awake_off"
    expect_poll "Power publishes Stay awake off with no battery" False power_shot_stay_awake
  fi
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <true>}"
  power_discharging 64.0 7200
  expect_poll "Power's service reads the battery again" 64 power_shot_level
  expect "Power's widget is unplaced after its shot" ok ipc shell setPluginPlaced vgs.power false
  expect "Power disables after its shot" ok ipc shell setPluginEnabled vgs.power false
  power_stop_mocks
  power_logind_stop
  devices_usb_wake remove
}

# The flyout's chart: a battery with no reading yet, one whose history
# cannot be read, then the made-up day with the pointer on an hour with a
# level and on one of the night hours with none.
power_shot_history() { # MODE
  local history state name
  expected_errors+=('power: battery history read exit=1$')
  while read -r history state name; do
    expect_poll "Power's panel is gone before the $name shot" hidden power_shot_panel
    power_history_mock "$history"
    click_centre "$(bar_key)" vgs.power || fail "opening Power for the $name shot failed"
    expect_poll "Power opens its panel for the $name shot" shown power_shot_panel
    expect_poll "the $name shot reads its history" "$state" power_shot_history_state
    if [[ $history == day ]]; then
      power_shot_history_hour "power-$1-panel-history-hour" 14
      power_shot_history_hour "power-$1-panel-history-gap" 8
    else
      park_pointer
      power_shot_item_take "power-$1-panel-$name"
    fi
    expect "Power's panel hides after the $name shot" ok ipc shell hide panel vgs.power
  done <<'HISTORY_SHOTS'
new empty history-none
refuse failed history-failed
day ready history-hour
HISTORY_SHOTS
}

power_shot_history_hour() { # NAME COLUMN: the pointer on one of the chart's 24 columns
  local name="$1" column="$2" box x y
  box="$(ipc smoke namedGeometry panel vgs.power LevelChart "")" || box=""
  if ! read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x + w * (int(sys.argv[2]) + 0.5) / 24), int(y + h / 2))' "$box" "$column" 2>/dev/null); then
    fail "the $name shot has no chart: $box"
    return
  fi
  hover "$((x - 2))" "$y" && hover "$x" "$y" || { fail "the pointer did not reach the chart for the $name shot"; return; }
  expect_poll "the chart marks the pointer's hour for the $name shot" "$column" ipc smoke readDescendant panel vgs.power LevelChart currentIndex
  box="$(ipc smoke instanceGeometry panel vgs.power)" && record_item "$name" "$box"
  take_posed "$name"
  park_pointer
}

power_shot_item_take() { # NAME: the flyout with its box recorded for the item crop
  local box
  box="$(ipc smoke instanceGeometry panel vgs.power)" || return
  record_item "$1" "$box"
  take "$1"
}

power_shot_history_state() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print((json.load(sys.stdin).get("batteryHistory") or {}).get("state"))'; }

# The whole flyout on a laptop screen of 1366 by 768, held as narrow_begin
# holds its narrow one, at the run's scale.
power_shot_laptop() { # MODE
  local main_mode
  if [[ $scale == 2 ]]; then
    main_mode="$shell_output_mode"
  else
    main_mode="$(first_mode)" || { fail "the monitor's mode is unreadable"; return; }
  fi
  [[ $scale == 1 ]] || release_mode "the run's scale-2 hold ends for the laptop screen" "$main_name" "$main_mode" "$scale"
  hold_mode "the monitor is a laptop screen" "$main_name" "$((1366 * scale))x$((768 * scale))" "$scale"
  expect_poll "the laptop screen is 1366 logical pixels wide" 1366 first_width
  mon_w=1366 mon_h=768
  expect_poll "Power's panel is gone before the laptop shot" hidden power_shot_panel
  click_centre "$(bar_key)" vgs.power || fail "opening Power on the laptop screen failed"
  expect_poll "Power opens its panel on the laptop screen" shown power_shot_panel
  expect_poll "the laptop shot reads the made-up day" ready power_shot_history_state
  park_pointer
  power_shot_item_take "power-$1-panel-laptop"
  expect "Power's laptop panel hides" ok ipc shell hide panel vgs.power
  expect_poll "Power's laptop panel is gone" hidden power_shot_panel
  release_mode "the run's mode is restored after the laptop screen" "$main_name" "$main_mode" "$scale"
  [[ $scale == 1 ]] || hold_mode "the monitor holds its scale-2 mode again" "$main_name" "$main_mode" "$scale"
  expect_poll "the monitor has its width back after the laptop screen" "$run_w" first_width
  mon_w="$run_w" mon_h="$run_h"
}

power_shot_charge_limits() { # MODE: the same open flyout and battery on both revisions
  power_shot_charge_api=false
  if grep -qF 'handle("charge-limit"' "$tree/shell/plugins/vgs.power/Service.qml"; then
    power_shot_charge_api=true
    expect_poll "the charge-limit shot reads the supported system battery off" '[true, false, 80, false, false]' power_charge_state
    expect_poll "the charge-limit shot draws its switch off" off power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-off"
  if [[ $power_shot_charge_api == true ]]; then
    expect "the charge-limit shot asks UPower to turn the limit on" ok ipc vgs.power invoke charge-limit on
    expect_poll "the charge-limit shot reads the system's enabled value" '[true, true, 80, false, false]' power_charge_state
    expect_poll "the charge-limit shot draws its switch on" on power_charge_field
  else
    power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <true>}"
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-on"
  if [[ $power_shot_charge_api == true ]]; then
    power_charge_mock_mode "$power_charge_battery" refuse
    expected_errors+=('power: charge limit write exit=1$')
    expect "the charge-limit refusal shot starts its refused write" ok ipc vgs.power invoke charge-limit off
    expect_poll "the charge-limit refusal shot retains UPower's enabled value" '[true, true, 80, false, true]' power_charge_state
    expect_poll "the charge-limit refusal shot draws one problem line" shown power_charge_error
    park_pointer
    power_shot_charge_take "power-$1-panel-charge-limit-refused"
    power_charge_mock_mode "$power_charge_battery" apply
    expect "the charge-limit shot clears its refusal" ok ipc vgs.power invoke charge-limit off
    expect_poll "the charge-limit shot clears the problem after readback" '[true, false, 80, false, false]' power_charge_state
  else
    power_shot_charge_take "power-$1-panel-charge-limit-refused"
    power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <false>}"
  fi
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <false>}"
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the unsupported charge-limit shot reads no supported system battery" '[false, false, 0, false, false]' power_charge_state
    expect_poll "the unsupported charge-limit shot hides its switch" hidden power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-unsupported"
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <true>}"
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the charge-limit shots restore the supported battery off" '[true, false, 80, false, false]' power_charge_state
  fi
}

power_shot_charge_take() { # NAME: record the real flyout for the shared item crop
  local box
  box="$(ipc smoke instanceGeometry panel vgs.power)" || return
  record_item "$1" "$box"
  # The off shot repeats the panel shot above. A tree without this API
  # also draws identical charge-state frames; each still settles two
  # new grim captures and checks clean chrome through take/shot.
  if [[ $1 == power-*-panel-charge-limit-off || ( $power_shot_charge_api == false && $1 == power-*-panel-charge-limit-* ) ]]; then
    shot_last_hash="" take "$1"
  else
    take "$1"
  fi
}

# Power's Settings window page while it is on, power-<mode>-page-<tab>SUFFIX
# for Settings and Details, plus Setup on a before tree. Each tab shows
# every screen. A tree that ships Power's section takes them
# in power_shot_pane, while System is on and the page offers it.
power_shot_pages() { # MODE SUFFIX
  local tab
  [[ $manager_scene == settings ]] || return 0
  expect "the Settings window opens for Power's page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Power's page" 1 settings_count
  local tabs=(settings)
  if "$has_setup_tab"; then tabs+=(setup); fi
  for tab in "${tabs[@]}" details; do plugin_page_shots "$1" vgs.power "power-$1-page-$tab$2" "$tab"; done
  settings_close
}

# Power's section in System Settings over two idle stage owner fixtures at
# the shipped owners' default times: power-<mode>-pane with the battery and
# the profiles service, power-<mode>-pane-warning with the lock set below
# the screensaver, and power-<mode>-pane-no-profiles once a scan misses the
# profiles service, which offers its install, then Power's page in that
# state; the profiles mock then starts again, for Power's page with it and
# the scene's later shots. The NetworkManager mock's wired devices stand
# for the whole section, so a tree that ships Wake on LAN draws it, and
# power-<mode>-pane-wake shows its switch scrolled into view and hovered;
# power-<mode>-pane-wake-error shows it after a click on its switch whose
# write the nmcli stand-in refuses, over a stand-in list of one wired
# connection, and a second click, whose write the stand-in takes, turns it
# off and clears the error.
# NAME at the section's top, then steps of the measured view height minus
# 40 px, clamped to its end: NAME-middle, NAME-middle-2, ... and NAME-end.
# "Stay awake" selects the view, not a frame. Each frame overlaps the one
# before by at least 40 px, as page shots do, so the set shows every row.
power_shot_pane_pages() { # NAME AWAKE_TYPE AWAKE_TEXT
  local name="$1" from=0 reach to middle=0 frame reply first=(FormRow Dim)
  local view_anchor="Wake sources"
  if [[ -f ${tree:-}/shell/plugins/vgs.power/StayAwake.qml ]]; then view_anchor="Stay awake"; fi
  # The System window has separate navigation and content scroll areas.
  # Revealing a content field selects the latter without a new probe API.
  # The section's first field is Stay awake's where the tree ships it.
  if [[ -f ${tree:-}/shell/plugins/vgs.power/StayAwake.qml ]]; then first=("$2" "$3"); fi
  if ! reply="$(ipc smoke revealText window vgs.system "${first[@]}")" || ! power_revealed "$reply"; then
    fail "Power's section did not reveal its first field: ${reply:-no reply}"
    return 1
  fi
  expect_poll "Power's section is at its top" True power_shot_pane_coverage top 0
  take "$name"
  while :; do
    reach="$(power_shot_pane_coverage reach "$from")" || reach=""
    case $reach in True|False) ;; *) fail "Power's section scroll is unreadable: ${reach:-no reply}"; return ;; esac
    to="$(power_shot_pane_coverage step "$from")" || to=""
    power_revealed "$to" || { fail "Power's section scroll step is unreadable: ${to:-no reply}"; return; }
    to="$(ipc smoke setViewY window vgs.system "$view_anchor" "$to")" || to=""
    power_revealed "$to" || { fail "Power's section did not scroll to its next frame: ${to:-no reply}"; return; }
    if [[ $reach == True ]]; then
      expect_poll "Power's end shot reaches the section's end and overlaps the shot before" True power_shot_pane_coverage end "$from"
      take "$name-end"
      break
    fi
    expect_poll "Power's frame below overlaps the shot before" True power_shot_pane_coverage next "$from"
    middle=$((middle + 1))
    frame="$name-middle"
    if ((middle > 1)); then frame+="-$middle"; fi
    take "$frame"
    from="$to"
  done
  if ! reply="$(ipc smoke revealText window vgs.system "${first[@]}")" || ! power_revealed "$reply"; then
    fail "Power's section did not return to its top: ${reply:-no reply}"
    return 1
  fi
}

# Whether the section's scroll is at its top; whether a frame at its end
# would overlap the frame at FROM (reach); whether the frame below FROM
# overlaps it (next); or whether it is at its end and overlaps the frame at
# FROM (end). The next position (step) uses the measured view's scroll and
# height, clamped to its end.
power_shot_pane_coverage() { # top|reach|next|end|step FROM
  ipc smoke viewHolding window vgs.system "${view_anchor:-Wake sources}" | py_reply 'import json,sys
d=json.load(sys.stdin)
if not isinstance(d,dict) or not all(k in d for k in ("contentY","contentHeight","height")):
    print("unreadable")
else:
    y,ch,h=(float(d[k]) for k in ("contentY","contentHeight","height"))
    kind,at=sys.argv[1],float(sys.argv[2])
    print({"top": y==0, "reach": ch-h<=at+h-40, "next": at<y<=at+h-40, "end": y+h+1>=ch and y<=at+h-40,
           "step": min(y+h-40,max(0,ch-h))}[kind])' "$1" "$2"
}

power_shot_display_wake() { # MODE
  local mode="$1" key pointer key_state pointer_state state key_wake="Key press wake" pointer_wake="Pointer movement wake"
  if tree_has shell/plugins/vgs.power/Pane.qml 'label: "Wake by key"'; then
    key_wake="Wake by key" pointer_wake="Wake by mouse"
  fi
  power_display_wake_begin || { fail "Power's display wake shot fixture could not start"; return; }
  while read -r key pointer key_state pointer_state state; do
    expect "the display wake $state shot loads later user values" ok power_display_wake_set "$key" "$pointer"
    expect_poll "the display wake $state shot has effective values" "[$key, $pointer]" power_display_wake_effective
    expect_poll "Power draws the effective $state prerequisites" "[\"$key_state\", \"$pointer_state\"]" power_display_wake_read
    if grep -qF 'displayWakeRows.filter' "$tree/shell/plugins/vgs.power/Pane.qml" && [[ $key_state == enabled ]]; then
      if [[ $pointer_state == enabled ]]; then
        echo "power: both enabled wake rows are hidden, framing their place below Sleep after"
        power_revealed "$(ipc smoke revealText window vgs.system Field "Sleep after")" || fail "Power's Sleep after anchor was not revealed"
      else
        power_revealed "$(ipc smoke revealText window vgs.system ValueSourceRow "$pointer_wake")" || fail "Power's pointer wake row was not revealed"
      fi
    else
      power_revealed "$(ipc smoke revealText window vgs.system ValueSourceRow "$key_wake")" || fail "Power's display wake prerequisites were not revealed"
    fi
    park_pointer
    take "power-$mode-pane-display-wake-$state"
  done <<'DISPLAY_WAKE_SHOTS'
true true enabled enabled enabled
false false disabled disabled disabled
true false enabled disabled mixed
DISPLAY_WAKE_SHOTS
  power_display_wake_transport unreadable || fail "Power's unreadable display wake shot could not start"
  expect "the display wake unreadable shot reloads with the options refusal" ok hypr reload config-only
  expect_poll "Power draws unreadable prerequisites after the refused read" '["unreadable", "unreadable"]' power_display_wake_read
  power_revealed "$(ipc smoke revealText window vgs.system ValueSourceRow "$key_wake")" || fail "Power's unreadable display wake prerequisites were not revealed"
  park_pointer
  take "power-$mode-pane-display-wake-unreadable"
  expect "the display wake shots restore the private compositor configuration" ok power_display_wake_end
  power_revealed "$(ipc smoke revealText window vgs.system Field "Stay awake")" || fail "Power's section did not return to its top after the prerequisite shots"
}

power_shot_pane() { # MODE [AWAKE_ON AWAKE_OFF AWAKE_TYPE AWAKE_TEXT]
  local plugins="$home/.config/vgshell/plugins" wake
  power_stage_owners "$plugins"
  expect "Power's section has two wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" wired
  tree_rescan "the idle stage owner fixtures are scanned"
  expect "the dim owner fixture enables for the Power section shots" ok ipc shell setPluginEnabled acme.power-dim true
  expect "the away owner fixture enables for the Power section shots" ok ipc shell setPluginEnabled acme.power-away true
  expect "enabling vgs.system for Power's section is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "the System window summons on Power's section" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted" '["vgs.power"]' window_panes
  expect_poll "Power's section draws every timeline row and no warning" "complete 0" power_shot_timeline
  wake=no
  grep -q '"wakeOnLan"' "$tree/shell/plugins/vgs.power/manifest.json" && wake=yes
  [[ $wake == no ]] || expect_poll "Power's section draws Wake on LAN off" off power_wol_field
  park_pointer
  local -a awake_first=(Field Duration)
  if [[ ${5:-} == "Stay awake" ]]; then awake_first=("$4" "$5"); fi
  power_shot_pane_pages "power-$1-pane" "${awake_first[@]}" || return 1
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts for the section shot" ok ipc vgs.power invoke stay-awake "${2:-120}"
    expect_poll "Power publishes Stay awake on for the section" True power_shot_stay_awake
    power_revealed "$(ipc smoke revealText window vgs.system "${4:-Field}" "${5:-Time left}")" || fail "Power's section did not reveal Stay awake"
    park_pointer
    take "power-$1-pane-stay-awake"
    expect "Stay awake ends for the section shot" ok ipc vgs.power invoke stay-awake "${3:-end}"
    expect_poll "Power publishes Stay awake off for the section" False power_shot_stay_awake
    power_revealed "$(ipc smoke revealText window vgs.system Field "Stay awake")" || fail "Power's section did not return to its timeline"
  fi
  if grep -qF displayWake "$tree/shell/plugins/vgs.power/Pane.qml"; then power_shot_display_wake "$1"; fi
  if [[ $wake == yes ]]; then
    power_revealed "$(ipc smoke revealScopedText window vgs.system Field "Wake on LAN" Switch "")" || fail "the System page does not scroll to Wake on LAN"
    # Both reveals can clamp to the pane end. Capture the switch's hover
    # state so this planned view differs from that resting bottom frame.
    if point_item "scoped:System Settings" window vgs.power Field "Wake on LAN" Switch "" >/dev/null; then
      take_posed "power-$1-pane-wake"
    else
      fail "the pointer did not reach Wake on LAN's switch"
    fi
    park_pointer
    device_reply nmcli 0 'shot-wired:802-3-ethernet' -t -f UUID,TYPE connection show
    device_reply nmcli 0 default -g 802-3-ethernet.wake-on-lan connection show shot-wired
    device_reply nmcli 4 "" connection modify shot-wired 802-3-ethernet.wake-on-lan magic
    device_reply nmcli 0 "" connection modify shot-wired 802-3-ethernet.wake-on-lan none
    click_scoped_in "window:System Settings" window vgs.power Field "Wake on LAN" Switch "" || fail "the click on Wake on LAN's switch failed"
    expect_poll "Wake on LAN shows the refused write" error power_wol_error
    park_pointer
    take "power-$1-pane-wake-error"
    click_scoped_in "window:System Settings" window vgs.power Field "Wake on LAN" Switch "" || fail "the second click on Wake on LAN's switch failed"
    expect_poll "Wake on LAN's error clears after a write the stand-in takes" clear power_wol_error
    power_revealed "$(ipc smoke revealText window vgs.system Field "Stay awake")" || fail "the System page does not scroll back to the timeline"
  fi
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter 120
  expect_poll "Power's section warns on the lock row" "complete 1" power_shot_timeline
  park_pointer
  power_shot_pane_pages "power-$1-pane-warning" "${awake_first[@]}" || return 1
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter null
  expect_poll "Power's section has no warning again" "complete 0" power_shot_timeline
  power_stop_mock "$power_profiles_pid"
  power_profiles_pid=""
  expect_poll "the stopped profiles mock leaves the bus" false power_bus_has org.freedesktop.UPower.PowerProfiles
  tree_rescan "a scan misses the stopped profiles service"
  expect_poll "Power's section offers the profiles service's install" shown power_shot_install
  park_pointer
  power_shot_pane_pages "power-$1-pane-no-profiles" "${awake_first[@]}" || return 1
  expect "the System window hides after Power's section" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after Power's section" hidden system_shown
  power_shot_pages "$1" -no-profiles
  power_start_profiles shots-power-again balanced
  tree_rescan "a scan finds the profiles service again"
  expect_poll "Power's service reads the profiles service again" True power_shot_profiles
  power_shot_pages "$1" ""
  local sleep_label="Sleep action"
  ! tree_has shell/plugins/vgs.power/manifest.json '"label": "Sleep mode"' || sleep_label="Sleep mode"
  expect "Settings opens for the saved sleep choice" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect "the shot saves a supported Hibernate choice" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting '{"args":["vgs.power","sleepAction","hibernate"]}'
  printf 'no\n' >"$power_sleep_replies/CanHibernate"
  printf 'no\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "the shot refreshes the lost hibernation capabilities" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
  if grep -qF '"page": "vgs.power"' "$tree/shell/plugins/vgs.power/manifest.json"; then
    echo "power: skipped page-sleep-unavailable because Power owns $sleep_label"
  else
    expect_poll "Settings preserves the unavailable saved sleep choice" '"Saved choice"' ipc smoke readMatchingDescendant window vgs.settings Select currentText "Saved choice" currentText
    power_revealed "$(ipc smoke revealScopedText window vgs.settings Field "$sleep_label" Select "Saved choice")" || fail "Settings does not reveal its sleep repair"
    park_pointer
    take "power-$1-page-sleep-unavailable"
  fi
  expect "Power's pane opens for the saved sleep choice" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the pane preserves the unavailable saved sleep choice" '"Saved choice"' ipc smoke readMatchingDescendant window vgs.power Select currentText "Saved choice" currentText
  power_revealed "$(ipc smoke revealScopedText window vgs.system Field "$sleep_label" Select "Saved choice")" || fail "the pane does not reveal its sleep repair"
  park_pointer
  take "power-$1-pane-sleep-unavailable"
  expect "the pane hides after the saved sleep choice shot" ok ipc shell hide window vgs.system
  expect "the shot explicitly restores its supported sleep choice" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting '{"args":["vgs.power","sleepAction","suspend"]}'
  printf 'yes\n' >"$power_sleep_replies/CanHibernate"
  printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "the shot refreshes its restored sleep capabilities" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
  settings_close
  expect "Power's section's wired fake devices go" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" unwired
  expect "the dim owner fixture disables" ok ipc shell setPluginEnabled acme.power-dim false
  expect "the away owner fixture disables" ok ipc shell setPluginEnabled acme.power-away false
  rm -rf -- "${plugins:?}/acme.power-dim" "${plugins:?}/acme.power-away"
  tree_rescan "a scan drops the idle stage owner fixtures"
}

# The timeline rows Power's section draws and how many of them warn.
# A stage the pane edits in place, the lock in a tree with the shared
# Lock after editor, draws an IdleTimeField in place of its link.
power_shot_timeline() {
  local stages editors links
  stages="$(ipc smoke readInstance window vgs.power stages)" || { echo incomplete; return; }
  editors="$(ipc smoke itemValues window vgs.power IdleTimeField warning)" || { echo incomplete; return; }
  links="$(ipc smoke itemValues window vgs.power LinkText text,role,parent.parent.warning)" || { echo incomplete; return; }
  python3 -c 'import json,sys
try:
    stages = json.loads(sys.argv[1])
    editors = json.loads(sys.argv[2])
    links = json.load(sys.stdin)
except json.JSONDecodeError:
    print("incomplete")
    sys.exit()
rows = [r for r in links if r.get("role") == "value" and "](page:" in r["text"]]
warnings = [r.get("parent.parent.warning") for r in rows] + [e.get("warning") for e in editors]
if not all(isinstance(warning, str) for warning in warnings):
    print("unreadable:timeline-warning")
else:
    print("complete" if stages and len(warnings) == len(stages) else "incomplete", sum(warning != "" for warning in warnings))' "$stages" "$editors" <<<"$links"
}

power_shot_install() {
  local box
  if grep -qF '"page": "vgs.power"' "$tree/shell/plugins/vgs.power/manifest.json"; then
    box="$(ipc smoke scopedWindowGeometry window vgs.power Field "Power profiles" Button "Install")" || return
  else
    box="$(ipc smoke windowGeometry window vgs.power RowAction "Install power profiles")" || return
  fi
  [[ $box == \[* ]] && echo shown || echo hidden
}

power_shot_panel() {
  ipc_visibility shown hidden smoke instanceGeometry panel vgs.power
}

power_shot_level() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["battery"]["level"])'; }

power_shot_stay_awake() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"].get("stayAwake", {}).get("active"))'; }

power_shot_profiles() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["profile"]["available"])'; }

power_shot_battery() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["battery"]["present"])'; }
