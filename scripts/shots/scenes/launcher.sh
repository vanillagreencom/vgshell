# Sourced by scripts/sandbox-shots.sh.

scene_launcher_ships() { ships_plugin vgs.launcher; }

scene_launcher_order() { echo 4; }

scene_launcher_prelaunch() {
  harness_scene_only=true
}

scene_launcher_start() {
  [[ ${launcher_fixture_started:-false} == false ]] || return 0
  launcher_fixture_started=true
  # DesktopEntries otherwise reads /usr/share/applications. Plant before
  # its first load, with no host applications in its data paths.
  mkdir -p -- "$home/.local/share/applications" "$sandbox/launcher-data"
  while IFS='|' read -r id name; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\n' "$name" >"$home/.local/share/applications/$id.desktop"
  done <<'APPS'
capture-shelly|Shelly
capture-sunshine|Sunshine
capture-avahi|Avahi SSH Server Browser
APPS
  shell_start_words+=(XDG_DATA_DIRS="$sandbox/launcher-data")
  start_shell "$repo" "$sandbox/qs.log" || exit 1
}

scene_launcher_setup() {
      local scene=launcher
      expect "enabling vgs.$scene is allowed" ok ipc shell setPluginEnabled "vgs.$scene" true
      expect_poll "vgs.$scene is built" True record_exists "vgs.$scene"
}

launcher_rows() { ipc smoke launcherRows overlay vgs.launcher; }

launcher_rows_labels() { launcher_rows | py_reply 'import json,sys; print(json.dumps([r[1] for r in json.load(sys.stdin)]))'; }

launcher_card_box() { ipc smoke descendantGeometry overlay vgs.launcher | py_reply 'import json,sys; print(json.dumps(next((r["box"] for r in json.load(sys.stdin) if r["type"] == "GlassSurface" and r["visible"]), None)))'; }

# settled_box HOST ID TYPE TEXT: `same` when two readings of that item's box
# a frame apart agree, `moving` when they differ.
settled_box() {
  local first second
  first="$(ipc smoke itemGeometry "$@")" || return 1
  sleep 0.05
  second="$(ipc smoke itemGeometry "$@")" || return 1
  [[ $first == \[* && $first == "$second" ]] && echo same || echo moving
}

launcher_file_listed() { launcher_rows | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and any(r[0] == "file" and r[1] == sys.argv[1] for r in json.loads(t)))' "$1"; }

launcher_listed() { launcher_rows | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and len(json.loads(t)) > 2)'; }

scene_launcher() { # MODE
  local second motion devtools
  # Dev Tools publishes its whole catalog, including unavailable tools.
  # A preceding scene must not add those providers to the fixed app fixture.
  devtools="$(plugin_enabled vgs.devtools)" || return 1
  if [[ $devtools == True ]]; then
    expect "Dev Tools is disabled for the fixed launcher fixture" ok ipc shell setPluginEnabled vgs.devtools false
    expect_poll "the Dev Tools provider is gone" False record_exists vgs.devtools
  fi
  expect "the launcher summons" ok ipc vgs.launcher invoke summon '{}'
  expect_poll "the launcher maps its overlay" 1 layer_count "$(material_ns vgs:overlay)"
  expect_poll "the launcher holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
  take "launcher-$1-open"
  # The orbiting edge light: frames a moment apart, each proved to differ
  # from the one before, so the light is seen moving.
  for i in 1 2 3; do sleep 0.3; SHOT_SETTLE_S=1 take "launcher-$1-orbit-$i"; done
  type_keys sh || fail "typing the fixed application query failed"
  expect_poll "the launcher shows the fixed search rows" '["Shelly", "Shut down", "Avahi SSH Server Browser", "Sunshine", "Screenshot"]' launcher_rows_labels
  launcher_rows >"$SHOT_DIR/launcher-$1-results.json"
  # A resting result comparison must not depend on the caret's blink phase.
  motion="$(ipc smoke themeValue motion.scale)"
  cp -- "$theme_file" "$sandbox/launcher-theme.json"
  python3 - "$theme_file" <<'PYLAUNCHER'
import json, os, sys
path = sys.argv[1]
theme = json.load(open(path))
theme.setdefault("tokens", {}).setdefault("motion", {})["scale"] = 0
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PYLAUNCHER
  expect_poll "the launcher result frame has stopped motion" 0 ipc smoke themeValue motion.scale
  take "launcher-$1-results"
  record_item "launcher-$1-results" "$(launcher_card_box)"
  cp -- "$sandbox/launcher-theme.json" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the launcher restores theme motion" "$motion" ipc smoke themeValue motion.scale
  type_keys -M ctrl -k a -m ctrl -k BackSpace || fail "clearing the fixed application query failed"
  type_keys -M ctrl -k b -m ctrl || fail "sending Ctrl+B failed"
  expect_poll "the launcher lists its categories" True launcher_listed
  take "launcher-$1-list"
  type_keys -k Down || fail "sending Down failed"
  expect_poll "Down selects the second row" 1 ipc smoke readInstance overlay vgs.launcher selectedIndex
  take "launcher-$1-selected"
  second="$(launcher_rows | python3 -c 'import json,sys; print(json.load(sys.stdin)[2][1])')" || second=""
  hover_text "the pointer rests on the launcher's third row" overlay vgs.launcher QQuickText "$second" \
    && expect_poll "the pointer selects the third row" 2 ipc smoke readInstance overlay vgs.launcher selectedIndex \
    && take_posed "launcher-$1-hover"
  # The file flyout: a right click on a file hit, then the pointer on one of
  # its entries, whose highlight draws over the flyout's glass.
  touch -- "$home/shots-flyout.txt"
  type_keys "f:shots-flyout" || fail "typing a file search failed"
  expect_poll "the file search lists the planted file" True launcher_file_listed shots-flyout.txt
  if file_at="$(centre_of "$(ipc smoke itemGeometry overlay vgs.launcher QQuickText shots-flyout.txt)")" && [[ $file_at != none ]] && read -r fx fy <<<"$file_at" && hover "$fx" "$fy" && right_click "$fx" "$fy"; then
    # The flyout grows in from the click; its entries hold still once it has.
    expect_poll "the flyout has opened" same settled_box overlay vgs.launcher QQuickText "Copy path"
    hover_text "the pointer rests on the flyout's Copy path" overlay vgs.launcher QQuickText "Copy path" && take_posed "launcher-$1-flyout"
  else
    fail "the right click on the planted file failed"
  fi
  park_pointer
  type_keys -k Escape -k Escape -k Escape || fail "sending Escape failed"
  expect_poll "the launcher closes" 0 layer_count "$(material_ns vgs:overlay)"
  if [[ $devtools == True ]]; then
    expect "Dev Tools is restored after the launcher fixture" ok ipc shell setPluginEnabled vgs.devtools true
    expect_poll "Dev Tools is built again" True record_exists vgs.devtools
  fi
}
