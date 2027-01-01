# Sourced by scripts/sandbox-shots.sh. The dock with five kept apps and
# two more running, as in the dock trace's dark-windows shot.
scene_dock_ships() { ships_plugin vgs.dock; }

scene_dock_launch() {
  local id name icon
  mkdir -p -- "$home/.local/share/applications"
  while IFS='|' read -r id name icon; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nStartupWMClass=trace.%s\nIcon=%s\n' "$name" "$id" "$icon" \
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
  for pid in "${pids[@]}"; do close_toplevel "$pid" "the dock shot releases its window" cleanup; done
  expect "the dock shot restores the user file" "" user_config_restore "$saved"
  expect "the restored configuration reloads" ok ipc shell reloadConfig
}
