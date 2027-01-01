# Sourced by scripts/sandbox-shots.sh. The dock with five kept apps and
# two more running, as in the dock trace's dark-windows shot. The grid
# shows the sandbox's applications without a second copy of each fixture.
# The Dock settings use those same five kept apps.
scene_dock_ships() { ships_plugin vgs.dock; }

scene_dock_launch() {
  local id name icon
  mkdir -p -- "$home/.local/share/applications"
  while IFS='|' read -r id name icon; do
    printf '[Desktop Entry]\nType=Application\nNoDisplay=true\nName=%s\nExec=true\nStartupWMClass=trace.%s\nIcon=%s\n' "$name" "$id" "$icon" \
      >"$home/.local/share/applications/trace.$id.desktop"
  done <<'APPS'
firefox|Firefox|firefox
org.gnome.Nautilus|Files|org.gnome.Nautilus
com.mitchellh.ghostty|Ghostty|com.mitchellh.ghostty
spotify|Spotify|spotify-launcher
codium|VSCodium|vscodium
discord|Discord|discord
btop|btop|btop
APPS
}

dock_shot_items() {
  ipc smoke readInstance service vgs.dock items | py_reply '
import json, sys
print(" ".join(item["entry"] + "=" + item["mark"] for item in json.load(sys.stdin) if item["kind"] == "app"))'
}

# Before and after use the same app, even if its slot moves when the
# window reserves room for the grown icons.
dock_ghostty_point() {
  local box
  box="$(one_layer vgs:dock)" || return 1
  ipc smoke layerItemGeometry vgs.dock DockItem modelData app:trace.com.mitchellh.ghostty | py_reply '
import json, sys
left, top, width, height = json.loads(sys.argv[1])
x, y, w, h = json.load(sys.stdin)
print(int(left + x + w / 2), int(top + height - 30))' "$box"
}

dock_shot_growth() {
  ipc smoke layerItems vgs.dock DockItem modelData,drawnSize,iconSize | py_reply '
import json, sys
icons = {v["modelData"]: v for _, _, v in json.load(sys.stdin)}
ghostty = icons["app:trace.com.mitchellh.ghostty"]
print(ghostty["drawnSize"] > ghostty["iconSize"])'
}

dock_grid_box() {
  ipc smoke descendantGeometry overlay vgs.dock | py_reply '
import json, sys
print(json.dumps(next(row["box"] for row in json.load(sys.stdin)
                      if row["type"] == "GlassSurface" and row["visible"])))'
}

dock_search_selection() {
  local selected
  selected="$(ipc smoke readInstance overlay vgs.dock selectedId)" || return 1
  ipc smoke readInstance overlay vgs.dock results | py_reply '
import json, sys
rows = json.load(sys.stdin)
print(bool(rows and rows[0]["appId"] == json.loads(sys.argv[1]) and rows[0]["label"].lower().startswith("fi")))' "$selected"
}

dock_settings_kept() {
  status_row vgs.dock keptApps | py_reply '
import json, sys
raw = sys.stdin.read().strip()
entry = None if raw == "absent" else json.loads(raw)
print(" ".join(row["label"] for row in entry["value"]) if entry and entry["report"] == "reported" else "unreported")'
}

dock_settings_frame() { # MODE NAME
  local box before="$failures"
  take "$2" || return 1
  [[ $failures == "$before" ]] || return 1
  box="$(surface_box "$settings_surface")" || return 1
  record_item "$2" "$box"
  page_state_record "$2" "$1" vgs.dock
}

dock_shot_settings() { # MODE
  local shot="dock-$1-settings" span top bottom scroll height before="$failures"
  expect "Dock Settings opens" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.dock","tab":"Settings"}'
  expect_poll "the Dock Settings tab is shown" '"vgs.dock/Settings"' ipc smoke readInstance "$settings_kind" vgs.settings shownPage
  expect "the page uses the default reveal mode" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting \
    '{"id":"vgs.dock","key":"when","value":"until-window"}'
  # The same scene takes the older page too, from before it had this list.
  if tree_has shell/plugins/vgs.dock/manifest.json '"keptApps"'; then
    expect_poll "Settings lists the five kept apps in order" "Firefox Files Ghostty Spotify VSCodium" dock_settings_kept
  fi
  expect_poll "the Keys section is drawn" ready dock_settings_keys
  [[ $failures == "$before" ]] || return 1
  span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings Keys)" || return 1
  read -r top bottom scroll height < <(py_reply 'import json, math, sys
top, bottom, scroll, height = json.load(sys.stdin)
print(math.floor(top), math.ceil(bottom), math.floor(scroll), math.floor(height))' <<<"$span") || return 1
  dock_settings_frame "$1" "$shot" || return 1
  if (( bottom > scroll + height )); then
    span="$(ipc smoke scrollTo "$settings_kind" vgs.settings "$top")" || return 1
    [[ $span == \[* ]] || return 1
    dock_settings_frame "$1" "$shot-keys" || return 1
  fi
}

dock_settings_keys() {
  local span
  span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings Keys)" || return 1
  if [[ $span == \[* ]]; then echo ready; else echo "$span"; fi
}

dock_drag_tail() {
  ipc smoke readInstance service vgs.dock items | py_reply 'import json,sys
rows = json.load(sys.stdin)
print(",".join(row["key"] if row["kind"] == "separator" else row["kind"] for row in rows if row["kind"] != "app"))'
}

dock_drag_point() { # ID
  local box
  box="$(ipc smoke layerItemGeometry vgs.dock DockItem modelData "app:trace.$1")" || return 1
  [[ $box == \[* ]] && at_centre vgs:dock "$box"
}

dock_drag_shot() { # MODE EDGE SOURCE BEFORE
  local shot="dock-$1-drag-$2" x y tx ty line pid input output result=0
  read -r x y < <(dock_drag_point "$3") || return 1
  if [[ $2 == unpin ]]; then
    tx="$x" ty=$((y - 180))
  else
    read -r tx ty < <(dock_drag_point "$4") || return 1
  fi
  nested_input_check "$sandbox/click" || return 1
  coproc dock_drag_hold { "${shell_env[@]}" "$sandbox/click" "$x" "$y" "$mon_w" "$mon_h" drag "$tx" "$ty" hold; }
  input="${dock_drag_hold[1]}" output="${dock_drag_hold[0]}" pid="$dock_drag_hold_PID"
  if read -r -t 10 line <&"$output" && [[ $line == "holding $tx $ty" ]]; then
    record_item "$shot" "$(one_layer vgs:dock)" && take_posed "$shot" || result=1
  else
    result=1
  fi
  printf '\n' >&"$input" || result=1
  exec {input}>&-
  wait "$pid" || result=1
  return "$result"
}

dock_shot_menu() { # MODE
  local x y next
  read -r x y < <(dock_drag_point firefox) || return 1
  read -r next _ < <(dock_drag_point org.gnome.Nautilus) || return 1
  x=$(((x + next) / 2))
  hover "$x" "$y" && right_click "$x" "$y" || return 1
  expect_poll "the dock menu opens" ready dock_shot_menu_open
  take_posed "dock-$1-menu"
  type_keys -k Escape || return 1
}

dock_shot_menu_open() {
  ipc smoke layerItems vgs.dock Menu opened | py_reply 'import json,sys
print("ready" if any(props["opened"] for _, _, props in json.load(sys.stdin)) else "closed")'
}

dock_motion_frames() { # MODE EDGE
  local x y i frame base="dock-$1-motion-$2" frames="$sandbox/frames-$2"
  mkdir -p -- "$frames"
  expect "place the dock at $2" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting "{\"id\":\"vgs.dock\",\"key\":\"position\",\"value\":\"$2\"}"
  expect "hide the dock at $2" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.dock","key":"when","value":"edge"}'
  settings_close
  park_pointer
  expect_poll "the $2 dock leaves its strip" ready dock_shot_strip
  read -r x y < <(at_centre vgs:dock '[8,0,1,1]') || return 1
  if [[ $2 == top ]]; then y=0; fi
  hover "$x" "$y" || return 1
  for i in $(seq -w 0 17); do
    shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -o "$SHOT_OUTPUT" -t ppm "$frames/$i.ppm" 2>>"$sandbox/grim.log" || return 1
    sleep 0.05
  done
  for frame in "$frames"/*.ppm; do
    i="${frame##*/}"
    "$imagemagick" "$frame" "$SHOT_DIR/$base-${i%.ppm}.png" || return 1
  done
  if cmp -s "$frames/00.ppm" "$frames/17.ppm"; then fail "the $2 dock did not move"; fi
  park_pointer
  if [[ $1 == dark && $2 == bottom ]]; then
    for i in {0..5}; do
      shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -o "$SHOT_OUTPUT" -t ppm "$frames/exit-$i.ppm" 2>>"$sandbox/grim.log" || return 1
      sleep 0.08
    done
    for i in {0..5}; do
      "$imagemagick" "$frames/exit-$i.ppm" "$SHOT_DIR/$base-exit-$i.png" || return 1
    done
    if cmp -s "$frames/17.ppm" "$frames/exit-5.ppm"; then fail "the bottom dock did not move out"; fi
  fi
  expect_poll "the $2 dock returns to its strip" ready dock_shot_strip
}
dock_shot_strip() {
  layers_of vgs:dock | py_reply 'import json,sys
boxes=json.load(sys.stdin)
print("ready" if len(boxes)==1 and boxes[0][3]==2 else boxes)'
}
dock_motion_series() { # MODE
  local edge scale
  scale="$(ipc smoke themeValue motion.scale)" || return 1
  cp -- "$theme_file" "$sandbox/dock-motion-theme.json" || return 1
  python3 - "$theme_file" <<'PY'
import json, os, sys
path = sys.argv[1]
theme = json.load(open(path))
theme.setdefault("tokens", {}).setdefault("motion", {})["scale"] = 4
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PY
  expect_poll "the motion frames use scale 4" 4 ipc smoke themeValue motion.scale
  for edge in bottom top; do
    expect "open the Dock page for $edge" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.dock","tab":"Settings"}'
    dock_motion_frames "$1" "$edge" || fail "the $edge motion sequence failed"
  done
  cp -- "$sandbox/dock-motion-theme.json" "$theme_file.tmp" && mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "restore the usual motion scale" "$scale" ipc smoke themeValue motion.scale
}

scene_dock() { # MODE
  local saved="$sandbox/dock-shot-$1.json" shot="dock-$1-windows" app pid x y pids=()
  cp -- "$home/.config/vgshell/shell.json" "$saved"
  expect "the dock turns on for the shot" ok ipc shell setPluginEnabled vgs.dock true
  expect_poll "the dock service is built" True record_exists vgs.dock
  user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, sys
config = json.load(open(sys.argv[1]))
row = next(row for row in config["plugins"] if row["id"] == "vgs.dock")
apps = ["firefox", "org.gnome.Nautilus", "com.mitchellh.ghostty", "spotify", "codium"]
row.update(when="always", kept=[{"name": f"app-{n}", "app": "trace." + app} for n, app in enumerate(apps, 1)])
print(json.dumps(config))
PY
  for app in discord btop com.mitchellh.ghostty codium firefox; do
    if open_toplevel "$sandbox/dock-shot-$app.log" "trace.$app" "Window of $app"; then
      pids+=("$toplevel_pid")
    else
      fail "the dock shot's $app window maps"
    fi
  done
  expect_poll "the dock shows the kept and running apps" \
    "trace.firefox=in-use trace.org.gnome.Nautilus=none trace.com.mitchellh.ghostty=running trace.spotify=none trace.codium=running trace.discord=running trace.btop=running" dock_shot_items
  expect_poll "the dock has one window" 1 layer_count vgs:dock
  record_item "$shot" "$(one_layer vgs:dock)"
  take "$shot"
  if read -r x y < <(dock_ghostty_point); then
    hover "$x" "$y" || fail "the pointer misses Ghostty"
    if grep -qF '"grownSize"' "$tree/shell/plugins/vgs.dock/manifest.json"; then
      expect_poll "Ghostty grows under the pointer" True dock_shot_growth
    fi
    record_item "dock-$1-grown" "$(one_layer vgs:dock)"
    take_posed "dock-$1-grown"
    park_pointer
  else
    fail "the dock has no Ghostty slot"
  fi
  # The before revision has only the dock. Its resting shot pairs with
  # the one above, and the new grid gets its own shot on the after tree.
  if [[ -f $tree/shell/plugins/vgs.dock/AppGrid.qml ]]; then
    expect "the grid opens" ok ipc shell summon overlay vgs.dock '{}'
    expect_poll "the grid holds the keyboard" true ipc smoke activeFocusIn overlay vgs.dock
    record_item "dock-$1-grid" "$(dock_grid_box)"
    take "dock-$1-grid"
    type_keys fi || fail "typing the two-letter search failed"
    expect_poll "the grid searches for fi" '"fi"' ipc smoke readShownDescendant overlay vgs.dock TextField text
    expect_poll "the first matching app is selected" True dock_search_selection
    record_item "dock-$1-search" "$(dock_grid_box)"
    take_posed "dock-$1-search"
    type_keys -M ctrl -k a -m ctrl zzqxv || fail "typing a query with no matches failed"
    expect_poll "the grid has no matches" '[]' ipc smoke readInstance overlay vgs.dock results
    record_item "dock-$1-empty" "$(dock_grid_box)"
    take_posed "dock-$1-empty"
    expect "the grid closes" ok ipc shell hide overlay vgs.dock
    expect_poll "the grid window is gone" 0 layer_count vgs:overlay
    expect_poll "the grid glass window is gone" 0 layer_count vgs:overlay-glass
  fi
  dock_shot_settings "$1" || fail "the Dock Settings capture failed"
  settings_close
  expect "the drag page keeps the dock out" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.dock","tab":"Settings"}'
  expect "show the dock for the drag" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.dock","key":"when","value":"always"}'
  expect "use the resting slot centres" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.dock","key":"grow","value":false}'
  settings_close
  expect_poll "the bottom dock returns" 1 layer_count vgs:dock
  open_toplevel "$sandbox/dock-shot-minimized.log" trace.codium "Minimized window" || return 1
  pids+=("$toplevel_pid")
  expect_poll "the additional window takes focus" '["trace.codium", "Minimized window"]' active_window
  hypr_lua_save dock-shot || return 1
  printf '%s\n' 'hl.config({ input = { resolve_binds_by_sym = true } })' >>"$home/.config/hypr/hyprland.lua"
  expect "use the nested keyboard's symbol for Super+Z" ok hypr reload config-only
  type_keys -M logo -k z -m logo || return 1
  expect_poll "one minimized window follows the divider" separator:minimized,window dock_drag_tail
  hypr_lua_restore dock-shot || return 1
  expect "restore the nested keyboard setting" ok hypr reload config-only
  expect "return focus to Firefox" ok hypr dispatch "hl.dsp.focus({ window = \"address:$(toplevel_address "${pids[4]}")\" })"
  dock_drag_shot "$1" bottom spotify discord || fail "the bottom drag capture failed"
  expect_poll "the pin stands between running apps" \
    "trace.firefox=in-use trace.org.gnome.Nautilus=none trace.com.mitchellh.ghostty=running trace.codium=running trace.discord=running trace.spotify=none trace.btop=running" dock_shot_items
  record_item "dock-$1-drag-after" "$(one_layer vgs:dock)"
  take "dock-$1-drag-after"
  dock_shot_menu "$1" || fail "the dock menu capture failed"
  expect "move to the left edge" "" user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, sys
config = json.load(open(sys.argv[1]))
next(row for row in config["plugins"] if row["id"] == "vgs.dock")["position"] = "left"
print(json.dumps(config))
PY
  expect_poll "the side dock appears" 1 layer_count vgs:dock
  dock_drag_shot "$1" left codium discord || fail "the side drag capture failed"
  expect "return to bottom for Unpin" "" user_config_write python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, sys
config = json.load(open(sys.argv[1]))
next(row for row in config["plugins"] if row["id"] == "vgs.dock")["position"] = "bottom"
print(json.dumps(config))
PY
  expect_poll "the bottom dock returns for Unpin" 1 layer_count vgs:dock
  dock_drag_shot "$1" unpin spotify || fail "the Unpin capture failed"
  dock_motion_series "$1" || fail "the dock motion series failed"
  for pid in "${pids[@]}"; do close_toplevel "$pid" "the dock shot releases its window" cleanup; done
  expect "the dock shot restores the user file" "" user_config_restore "$saved"
  expect "the restored configuration reloads" ok ipc shell reloadConfig
}
