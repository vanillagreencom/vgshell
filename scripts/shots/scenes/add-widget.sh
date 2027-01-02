# Sourced by scripts/sandbox-shots.sh.

scene_add-widget_ships() { ships_plugin vgs.bar && [[ -f $tree/shell/plugins/vgs.bar/AddWidget.qml ]]; }

# The widget chooser as the empty bar's menu summons it, at the left of
# the first output, with its three row states near the top of the list:
# the widget-only Tick fixture on the bar, AI Usage, a
# plugin with other kinds, on and off the bar, and Displays, a plugin with
# other kinds whose requirements are all optional, so turning it on
# raises no notice, turned off; its link turns it on and puts its widget
# on the bar, so its row then shows its Switch on. The sandbox leaves every other
# first-party plugin off, so rows below Displays show the link too and
# each click finds its control inside its plugin's row. The chooser's title and
# controls follow the tree: a tree from before Manage widgets titles it
# Add widget and ends each row in a Button, Add for an unplaced widget and
# Settings for a plugin that is off. The probe is this checkout's, so its
# chooserRows reads no row of such a tree. The saved configuration comes
# back after the shots.
scene_add-widget() { # MODE
  local saved="$sandbox/add-widget-scene-$1.json" x y rect key bar section title="Add widget" switches=false
  local turn_on="Turn on plugin"
  ! tree_has shell/plugins/vgs.bar/AddWidget.qml '"Enable plugin"' || turn_on="Enable plugin"
  if tree_has shell/plugins/vgs.bar/AddWidget.qml "\"$turn_on\""; then title="Manage widgets"; switches=true; fi
  cp -- "$home/.config/vgshell/shell.json" "$saved"
  expect "Tick is on for the chooser" ok ipc shell setPluginEnabled acme.tick true
  expect "Tick is on the bar for the chooser" ok ipc shell setPluginPlaced acme.tick true
  expect "AI Usage is on for the chooser" ok ipc shell setPluginEnabled vgs.ai-usage true
  expect "AI Usage is off the bar for the chooser" ok ipc shell setPluginPlaced vgs.ai-usage false
  expect "Displays is off for the chooser" ok ipc shell setPluginEnabled vgs.displays false
  expect "the chooser summons" ok ipc shell summon window vgs.bar "{\"screen\":\"$(first_name)\",\"x\":40}"
  expect_poll "the chooser is a Bar window" 1 window_count Bar
  take "add-widget-$1-open"
  # The rows' readings beside the shot: each row's action, control,
  # height and whether a line elides.
  ipc smoke chooserRows >"$SHOT_DIR/add-widget-$1-rows.json" || fail "the chooser's rows are unreadable"
  # The keyboard follows the pointer, which a plain shot parks off the
  # window, so the key shot keeps the pointer on the title it clicked.
  if read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the chooser holds the keyboard" true ipc smoke activeFocusIn window vgs.bar
    type_keys -k Down || fail "Down in the chooser failed"
    take_posed "add-widget-$1-key"
  else
    fail "the click on the chooser's title failed"
  fi
  # AI Usage's control, then Displays'. After each click the pointer
  # rests on the title, inside the window, so the window keeps the
  # keyboard and the control shows no hover.
  x=""
  if [[ $switches == true ]]; then
    rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow "AI Usage" Switch "")" || rect=""
  else
    rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow "AI Usage" Button Add)" || rect=""
  fi
  [[ $rect == \[* ]] && read -r x y < <(at_centre window:Bar "$rect") || x=""
  if [[ ${x:-} =~ ^[0-9]+$ ]] && hover "$((x - 1))" "$y" && click "$x" "$y" \
    && read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$x" "$y"; then
    take_posed "add-widget-$1-add"
  else
    fail "the click on AI Usage's control failed"
  fi
  # Displays can sit partly below the scroll viewport in the open window.
  local shown display_control=(Button Settings)
  if [[ $switches == true ]]; then display_control=(RowAction "$turn_on"); fi
  if ! shown="$(ipc smoke revealScopedText window vgs.bar ContentRow Displays "${display_control[@]}")" \
    || [[ ! $shown =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    fail "the chooser could not reveal Displays' control (${shown:-unreadable})"
  elif rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow Displays "${display_control[@]}")" \
    && [[ $rect == \[* ]] && read -r x y < <(at_centre window:Bar "$rect") \
    && [[ $x =~ ^[0-9]+$ ]] && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    if [[ $switches == true ]]; then
      expect_poll "$turn_on turns Displays on and puts it on the bar" '"remove"' add_widget_shot_action vgs.displays
      read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$x" "$y" || fail "the pointer did not return to the chooser's title"
      take_posed "add-widget-$1-enable"
    else
      expect_poll "Settings opens the Plugins window" 1 window_count Plugins
      take "add-widget-$1-enable"
      expect "the Plugins window hides" ok ipc shell hide window vgs.settings
      expect_poll "the Plugins window is gone" 0 window_count Plugins
    fi
  else
    fail "the click on Displays' control failed"
  fi
  # The chooser dragged taller than it opened, by the room under it less
  # 40 px; the compositor may move it while it resizes.
  local address width height
  if read -r address width height < <(python3 - "$(window_of Bar address size at)" "$(hypr -j monitors)" <<'PY'
import json,sys
w,m=sys.argv[1],json.loads(sys.argv[2])
if not w.startswith("[") or not m: print("none 0 0"); raise SystemExit
a,s,at=json.loads(w)
monitor = m[0]
height_px = monitor["width"] if monitor["transform"] % 2 else monitor["height"]
logical_height = round(height_px / monitor["scale"])
print(a, s[0], logical_height - (at[1] - monitor["y"]) - 40)
PY
  ) && [[ $address == 0x* ]]; then
    expect "the chooser is dragged taller" ok hypr dispatch "hl.dsp.window.resize({ x = $width, y = $height, relative = false, window = \"address:$address\" })"
    expect_poll "the chooser takes the dragged height" "[[$width, $height]]" window_of Bar size
    take "add-widget-$1-stretched"
  else
    fail "the chooser's window is unreadable for the stretch"
  fi
  # The list at its end, where the rows the open shots leave below the
  # fold show. End moves to the last row's control, as a keyboard user
  # reaches it; the plain shot clears the ring that draws. The stretched
  # shot parked the pointer off the window, so the title click gives the
  # keyboard back first.
  if read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the stretched chooser holds the keyboard" true ipc smoke activeFocusIn window vgs.bar
    type_keys -k End || fail "End in the chooser failed"
    expect_poll "End brings the chooser's last row into view" true add_widget_shot_pane lastRowVisible
    expect_poll "the chooser's list holds still" same nl_settled add_widget_shot_pane contentY
    take "add-widget-$1-end"
  else
    fail "the click on the stretched chooser's title failed"
  fi
  expect "the chooser hides" ok ipc shell hide window vgs.bar
  expect_poll "the chooser is gone" 0 window_count Bar
  # The empty bar's menu, opened as add-widget.sh opens it: a right click
  # past the end of the left section.
  if key="$(bar_key)" && bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" && section="$(ipc smoke barSectionGeometry "$key" left)" \
    && read -r x y < <(py_reply 'import json,sys
b=json.loads(sys.argv[1]); s=json.load(sys.stdin); x=s[0]+s[2]+12
print("%d %d" % (x,b[1]+b[3]/2) if b[0]<x<b[0]+b[2]/3 else "crowded")' "$bar" <<<"$section") \
    && [[ $x =~ ^[0-9]+$ ]] && hover "$x" "$y" && right_click "$x" "$y"; then
    expect_poll "the empty bar opens its menu" true ipc smoke readInstance "$key" vgs.bar spacerMenuOpen
    take_posed "add-widget-$1-menu"
    type_keys -k Escape || fail "Escape in the bar's menu failed"
    expect_poll "the bar's menu closes" false ipc smoke readInstance "$key" vgs.bar spacerMenuOpen
  else
    fail "the right click on the empty bar failed"
  fi
  cp -- "$saved" "$home/.config/vgshell/shell.json"
  expect "the saved configuration reloads after the chooser" ok ipc shell reloadConfig
}

# add_widget_shot_pane FIELD: FIELD of the chooser's one titled pane
# (Probe titledPaneContent), as JSON, or panes=<n> while another number
# shows.
add_widget_shot_pane() {
  ipc smoke titledPaneContent window vgs.bar | py_reply 'import json,sys
panes=json.load(sys.stdin)
print(json.dumps(panes[0][sys.argv[1]]) if len(panes)==1 else "panes=%d" % len(panes))' "$1"
}

# add_widget_shot_action ID: plugin ID's row action in the chooser (Probe
# chooserRows), "absent" while no row shows it.
add_widget_shot_action() {
  ipc smoke chooserRows | py_reply 'import json,sys
rows=[r for r in json.load(sys.stdin) if r["id"]==sys.argv[1]]
print(json.dumps(rows[0]["action"]) if len(rows)==1 else "absent")' "$1"
}
