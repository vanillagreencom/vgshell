# Sourced by scripts/sandbox-shots.sh.

scene_traffic_ships() { ships_plugin vgs.traffic vgs.settings; }

scene_traffic_prelaunch() {
  shell_hidden_commands+=(bandwhich)
}

scene_traffic_setup() {
      cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
      cp -- "$checkout/scripts/smoke/fixtures/traffic/Service.qml" "$repo/shell/plugins/vgs.traffic/Service.qml"
      mkdir -p -- "$repo/shell/plugins/vgs.traffic/tui"
      cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$repo/shell/plugins/vgs.traffic/tui/allow.sh"
      python3 - "$repo/shell/plugins/vgs.traffic/manifest.json" <<'PY2' || fail "planting Traffic's fixture manifest failed"
import json, sys
path = sys.argv[1]
manifest = json.load(open(path))
if "service" not in manifest["kinds"]: manifest["kinds"].append("service")
manifest["entryPoints"]["service"] = "Service.qml"
if "ipc" not in manifest["capabilities"]: manifest["capabilities"].append("ipc")
manifest["tui"] = {"capture": {"script": "tui/allow.sh", "title": "Allow traffic capture"}, "bandwhich": {"script": "tui/allow.sh", "title": "All network traffic"}}
manifest["status"]["capture"]["action"] = {"label": "Allow", "tui": "capture"}
json.dump(manifest, open(path, "w"))
PY2
      tree_rescan "Traffic's fixture is scanned"
      expect "enabling Traffic for its design is allowed" ok ipc shell setPluginEnabled vgs.traffic true
      expect "Traffic's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
      expect "enabling Settings for Traffic's design is allowed" ok ipc shell setPluginEnabled vgs.settings true
      expect_poll "Traffic's service is built" True record_exists vgs.traffic
}

# The production traffic views over a fixture service in the sandbox copy.
traffic_shot_setting() {
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, show = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.traffic"), None)
if row is None:
    row = {"id": "vgs.traffic"}
    rows.append(row)
row["show"] = show
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "Traffic's display mode reloads" ok ipc shell reloadConfig
  expect_poll "Traffic shows $1" "\"$1\"" ipc smoke readInstance "$(bar_key)" vgs.traffic showMode
}

scene_traffic() { # MODE
  local state show box
  expect "Traffic hides for its Before image" ok ipc shell setPluginPlaced vgs.traffic false
  take "traffic-$1-before-bar"
  expect "Traffic is placed for its After images" ok ipc shell setPluginPlaced vgs.traffic true
  for show in both download upload; do
    traffic_shot_setting "$show" || fail "Traffic's $show setting failed"
    take "traffic-$1-bar-$show"
    box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.traffic)" || box=absent
    record_item "traffic-$1-bar-$show" "$box"
  done
  traffic_shot_setting both || fail "Traffic's both setting failed"
  for state in apps measuring idle capture-needed no-bandwhich; do
    if [[ $state == no-bandwhich ]]; then
      rm -- "${shim:?}/bandwhich"
      tree_rescan "Traffic's missing optional tool is scanned"
    fi
    expect "Traffic's $state fixture publishes" ok ipc vgs.traffic invoke scene "$state"
    click_centre "$(bar_key)" vgs.traffic || fail "opening Traffic's $state panel failed"
    expect_poll "Traffic's panel opens" true ipc smoke readInstance panel vgs.traffic visible
    expect "Traffic's panel takes focus for its image" focused ipc smoke invokeInstance panel vgs.traffic focusInstance ""
    take "traffic-$1-panel-$state"
    box="$(ipc smoke instanceGeometry panel vgs.traffic)" || box=absent
    record_item "traffic-$1-panel-$state" "$box"
    expect "Traffic's panel hides" ok ipc shell hide panel vgs.traffic
    # The hide answers before the popup is gone; a click on the widget
    # then does not open it, so the next state's click waits.
    expect_poll "Traffic's panel is gone" absent ipc smoke readInstance panel vgs.traffic visible
  done
  cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
  tree_rescan "Traffic's optional tool stand-in is scanned for Settings"
  expect "Traffic's capture-needed fixture publishes for Settings" ok ipc vgs.traffic invoke scene capture-needed
  expect "Settings opens Traffic's page" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.traffic"}'
  expect "Settings selects Traffic" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.traffic
  expect_poll "Settings shows Traffic" '"vgs.traffic"' settings_page
  take "traffic-$1-settings-display"
  page_details
  ipc smoke revealText "$settings_kind" vgs.settings Button "Allow" >/dev/null || fail "Traffic's capture action was not revealed"
  take "traffic-$1-settings-capture"
  rm -- "${shim:?}/bandwhich"
  tree_rescan "Traffic's missing optional tool is scanned for Settings"
  expect "Traffic's absent capture fixture publishes for Settings" ok ipc vgs.traffic invoke scene no-bandwhich
  ipc smoke revealText "$settings_kind" vgs.settings RowAction "Install optional tools" >/dev/null || fail "Traffic's optional requirement was not revealed"
  take "traffic-$1-settings-requirements"
  settings_close
  cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
  tree_rescan "Traffic restores its optional tool stand-in"
  expect "Traffic restores its apps fixture" ok ipc vgs.traffic invoke scene apps
}
