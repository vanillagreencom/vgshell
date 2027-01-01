# Sourced by scripts/sandbox-shots.sh.

scene_appearance_ships() { ships_plugin vgs.system vgs.motion vgs.windows vgs.ui; }

# The Appearance group of the System window: Motion, Windows, Corners and,
# where the tree ships them, Glass and Fonts,
# appearance-<mode>-<section>, each enabled for its shot and Set by theme,
# then Windows with a user corner radius of 12 in shell.json,
# appearance-<mode>-windows-radius, after the window radius token updates.
# Each section is disabled again, and the user file is restored.
appearance_window_radius() { ipc smoke themeValue hyprland.window.radius; }

scene_appearance() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-appearance-shot.json" id at layer_type surfaces_at
  local panes=(vgs.motion vgs.windows vgs.glass vgs.ui vgs.fonts) glass_was=absent lens="Layer glass"
  ! tree_has shell/plugins/vgs.glass/Pane.qml 'label: "Lens effect"' || lens="Lens effect"
  if ships_plugin vgs.glass; then glass_was="$(plugin_enabled vgs.glass)" || return 1; fi
  expect "enabling vgs.system for the Appearance shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  for id in "${panes[@]}"; do
    ships_plugin "$id" || continue
    expect "enabling $id for its shot is allowed" ok ipc shell setPluginEnabled "$id" true
    expect "System → $id summons" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "System → $id is shown" "[\"$id\"]" window_panes
    expect "the System window's root takes the focus for $id" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    park_pointer
    take "appearance-$1-${id#vgs.}"
    if [[ $id == vgs.glass ]]; then
      layer_type=SectionHeader
      if tree_has shell/plugins/vgs.glass/Pane.qml 'Disclosure {'; then
        layer_type=FormRow
        click_in "window:System Settings" window vgs.glass NavigationRow "Where glass appears" || fail "the surface list did not open"
        expect_poll "the surface list opens" true ipc smoke readMatchingDescendant window vgs.glass Disclosure text "Where glass appears" expanded
        park_pointer
      fi
      if ! at="$(ipc smoke revealText window vgs.system FormRow Notifications)" ||
        [[ ! $at =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
        fail "the Glass page's Notifications row could not be revealed: offset=${at:-unreadable}"
        return 1
      fi
      surfaces_at="$at"
      take "appearance-$1-glass-surfaces"
      if ! at="$(ipc smoke revealText window vgs.system "$layer_type" "$lens")" || [[ ! $at =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
        fail "the Glass page's $lens row could not be revealed"
        return 1
      fi
      if [[ $at == "$surfaces_at" ]]; then
        ok "skipped appearance-$1-glass-layer: $lens is already in the surfaces frame"
      else
        take "appearance-$1-glass-layer"
      fi
    fi
  done
  cp -- "$user" "$saved"
  python3 - "$user" <<'PY' || fail "the user file took no corner radius"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
config.setdefault("appearance", {})["windowRadius"] = 12
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with a corner radius" ok ipc shell reloadConfig
  expect_poll "the window radius follows the corner radius" 12 appearance_window_radius
  expect "System → Windows summons with the corner radius" ok ipc shell summon window vgs.system '{"pane":"vgs.windows"}'
  expect_poll "System → Windows is shown with the corner radius" '["vgs.windows"]' window_panes
  expect "the System window's root takes the focus for the corner radius" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  park_pointer
  take "appearance-$1-windows-radius"
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the Appearance shots"
  expect "the configuration reloads as the Appearance shots found it" ok ipc shell reloadConfig
  expect "the System window hides after the Appearance shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Appearance shots" hidden system_shown
  for id in "${panes[@]}"; do
    ships_plugin "$id" || continue
    [[ $id != vgs.glass || $glass_was != True ]] || continue
    expect "disabling $id after its shot is allowed" ok ipc shell setPluginEnabled "$id" false
  done
}
