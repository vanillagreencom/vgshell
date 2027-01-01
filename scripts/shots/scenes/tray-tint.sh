# Sourced by scripts/sandbox-shots.sh.

# The tray's icons on the bar under each Icon colour, and the colour picker
# open from the Tray page. Two stand-in tray apps from this checkout's
# fixture (scripts/smoke/fixtures/tray/mock-sni.py) draw full-colour
# icons, a coloured square around a light or a dark centre, on the
# sandbox's session bus, so both sides of a baseline pair draw the same
# icons. The drawer is held open by a click on its arrow, and each shot
# records the tray's box for an item crop. A tree whose tray has no tint
# setting, such as main before it, takes the one shot of the tray as it
# draws by default, under the Theme shot's name, the pair's before image.
# A tree with the setting also takes Custom (#3b82f6, the setting's
# default) and Off, and the picker opened by a click on the Tray page's
# Your colour field. Each mode ends with the user file it found, so the
# tray's enablement, placement and tint are as found, after a failed step
# too, and with the stand-in apps gone.

scene_tray-tint_ships() { ships_plugin vgs.tray vgs.settings; }

# Whether the tree's tray has the tint setting.
tray_tint_has_setting() { tree_has shell/plugins/vgs.tray/manifest.json '"tintColor"'; }

# The tray widget on the first bar: whether it shows and whether its
# drawer is open, as `SHOWN EXPANDED`.
tray_tint_drawn() {
  local key shown expanded
  key="$(bar_key)" || return
  shown="$(ipc smoke readInstance "$key" vgs.tray shown)" || return
  expanded="$(ipc smoke readInstance "$key" vgs.tray expanded)" || return
  printf '%s %s\n' "$shown" "$expanded"
}

# The tint setting the bar's tray reads, or `unset`.
tray_tint_read() { ipc smoke readInstance "$(bar_key)" vgs.tray settings | py_reply 'import json,sys; s=json.load(sys.stdin) or {}; print(s.get("tint", "unset"))'; }

# tray_tint_set TINT: the tray's tint setting in the user file, delivered
# by a reload. A first-party plugin needs no plugins[] row to be enabled,
# so a missing row is added holding the setting alone; two rows are
# refused, as the merge keeps the last (ConfigLogic.effectiveConfig).
tray_tint_set() {
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY' || { fail "tint $1 is not written"; return 1; }
import json, sys
path, tint = sys.argv[1:]
config = json.load(open(path))
plugins = config.setdefault("plugins", [])
rows = [r for r in plugins if r.get("id") == "vgs.tray"]
if len(rows) > 1:
    sys.exit("tray_tint_set: rows=%d want=0..1 id=vgs.tray" % len(rows))
if rows:
    rows[0]["tint"] = tint
else:
    plugins.append({"id": "vgs.tray", "tint": tint})
json.dump(config, sys.stdout, indent=2)
print()
PY
  expect "tint $1 reloads" ok ipc shell reloadConfig
  expect_poll "the bar's tray reads tint $1" "$1" tray_tint_read
}

# tray_tint_bar NAME: one shot of the bar with the tray's box recorded.
tray_tint_bar() {
  local box
  park_pointer
  take "$1"
  box="$(widget_box vgs.tray)" || box=unreadable
  record_item "$1" "$box"
}

# Whether the Tray page's colour field has its picker open.
tray_tint_picker_open() { ipc smoke readMatchingDescendant "$settings_kind" vgs.settings ColorField text "#3b82f6" pickerOpen; }

tray_tint_shots() { # MODE
  local before="$failures"
  expect "enabling the tray for the tint shots is allowed" ok ipc shell setPluginEnabled vgs.tray true
  expect "placing the tray on the bar for the tint shots is allowed" ok ipc shell setPluginPlaced vgs.tray true
  expect_poll "the tray's service is built" True record_exists vgs.tray
  spawn "$sandbox/tray-tint-$1-apps.log" env -i PATH="$PATH" HOME="$home" DBUS_SESSION_BUS_ADDRESS="unix:path=$rt_dir/bus" \
    python3 "$checkout/scripts/smoke/fixtures/tray/mock-sni.py" "$sandbox/tray-tint-$1-apps.calls" || { fail "the stand-in tray apps did not start"; return 1; }
  tray_tint_apps="$spawn_pid"
  park_pointer
  expect_poll "the bar's tray shows the stand-in apps" "true false" tray_tint_drawn
  [[ $failures == "$before" ]] || return 1
  bar_widget_reveal vgs.tray || { fail "the tray could not be revealed on the bar"; return 1; }
  click_item "$(bar_key)" vgs.tray BarItem "Tray icons" || { fail "the click on the tray's arrow failed"; return 1; }
  expect_poll "the click holds the tray's drawer open" "true true" tray_tint_drawn
  expect_poll "the drawer has slid open" 1 ipc smoke readInstance "$(bar_key)" vgs.tray revealProgress

  if ! tray_tint_has_setting; then
    tray_tint_bar "tray-tint-$1-theme"
    return 0
  fi
  tray_tint_set theme || return 1
  tray_tint_bar "tray-tint-$1-theme"
  tray_tint_set custom || return 1
  tray_tint_bar "tray-tint-$1-custom"
  tray_tint_set off || return 1
  tray_tint_bar "tray-tint-$1-off"

  # The picker over the Tray page, opened from the Custom tint's field.
  tray_tint_set custom || return 1
  [[ $settings_surface == window:* ]] || { fail "the Settings surface is no window: $settings_surface"; return 1; }
  expect "Settings is summoned on the Tray page" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.tray"}'
  expect_poll "the Settings window shows the Tray page" '"vgs.tray"' settings_page
  click_item "$settings_surface" "$settings_kind" vgs.settings ColorField "#3b82f6" || { fail "the click on the custom colour field failed"; return 1; }
  expect_poll "the click opens the colour picker" true tray_tint_picker_open
  park_pointer
  take_posed "tray-tint-$1-picker"
  type_keys -k Escape || fail "Escape on the colour picker failed"
  expect_poll "Escape closes the colour picker" false tray_tint_picker_open
  expect "the Settings window hides after the picker shot" ok ipc shell hide "$settings_kind" vgs.settings
}

scene_tray-tint() { # MODE
  local saved="$sandbox/tray-tint-$1-shell.json" tray_tint_apps="" found
  found="$(plugin_enabled vgs.tray)" || { fail "the tray's enablement is unreadable before the tint shots"; return; }
  cp -p -- "$home/.config/vgshell/shell.json" "$saved" || { fail "the user file could not be kept before the tint shots"; return; }
  # A failed step ends the shots; the restore runs either way.
  tray_tint_shots "$1" || :
  if [[ -n $tray_tint_apps ]]; then
    kill -TERM "$tray_tint_apps" 2>/dev/null || true
    wait "$tray_tint_apps" 2>/dev/null || true
  fi
  user_config_restore "$saved" || fail "the user file from before the tint shots could not be put back"
  expect "the user file from before the tint shots reloads" ok ipc shell reloadConfig
  expect_poll "the restored settings settle after the tint shots" true ipc smoke configSettled
  expect_poll "the tray is enabled as the tint shots found it" "$found" plugin_enabled vgs.tray
}
