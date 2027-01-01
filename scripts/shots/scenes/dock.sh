# Sourced by scripts/sandbox-shots.sh. The dock with five kept apps and
# two more running, as in the dock trace's dark-windows shot. The grid
# shows the sandbox's applications without a second copy of each fixture.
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

scene_dock() { # MODE
  local saved="$sandbox/dock-shot-$1.json" shot="dock-$1-windows" app pid pids=()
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
  expect_poll "the dock has one window" 1 layer_count vgs:edge
  record_item "$shot" "$(one_layer vgs:edge)"
  take "$shot"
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
  for pid in "${pids[@]}"; do close_toplevel "$pid" "the dock shot releases its window" cleanup; done
  expect "the dock shot restores the user file" "" user_config_restore "$saved"
  expect "the restored configuration reloads" ok ipc shell reloadConfig
}
