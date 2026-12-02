# Sourced by scripts/sandbox-shots.sh.

scene_appearance_ships() { ships_plugin vgs.system vgs.motion vgs.windows vgs.ui; }

# Network reads S08's mock and command stand-ins. Its pane is a real
# System section, so this shot includes the holder's sidebar and inset.
# The Appearance group of the System window: Motion, Windows, UI and, where
# the tree ships it, Fonts,
# appearance-<mode>-<section>, each enabled for its shot and Set by theme,
# then Windows with a user corner radius of 12 in shell.json,
# appearance-<mode>-windows-radius, which reaches the window itself and
# its flyout radius. Each section is disabled again, and the user file goes
# back as the scene found it.
appearance_radius() { ipc smoke themeValue popover.radius; }

scene_appearance() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-appearance-shot.json" id
  expect "enabling vgs.system for the Appearance shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  for id in vgs.motion vgs.windows vgs.ui vgs.fonts; do
    ships_plugin "$id" || continue
    expect "enabling $id for its shot is allowed" ok ipc shell setPluginEnabled "$id" true
    expect "System → $id summons" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "System → $id is shown" "[\"$id\"]" window_panes
    expect "the System window's root takes the focus for $id" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    park_pointer
    take "appearance-$1-${id#vgs.}"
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
  expect_poll "the flyout radius follows the corner radius, 12 * 0.75" 9 appearance_radius
  expect "System → Windows summons with the corner radius" ok ipc shell summon window vgs.system '{"pane":"vgs.windows"}'
  expect_poll "System → Windows is shown with the corner radius" '["vgs.windows"]' window_panes
  expect "the System window's root takes the focus for the corner radius" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  park_pointer
  take "appearance-$1-windows-radius"
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the Appearance shots"
  expect "the configuration reloads as the Appearance shots found it" ok ipc shell reloadConfig
  expect "the System window hides after the Appearance shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Appearance shots" hidden system_shown
  for id in vgs.motion vgs.windows vgs.ui vgs.fonts; do
    ships_plugin "$id" || continue
    expect "disabling $id after its shot is allowed" ok ipc shell setPluginEnabled "$id" false
  done
}
