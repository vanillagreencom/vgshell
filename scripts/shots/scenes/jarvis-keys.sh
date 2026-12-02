# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-keys_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis vgs.settings vgs.bar; }

# Whether the Settings tab draws the Voice group's API key field.
jarvis_api_key_drawn() { ipc smoke invokeInstance "$settings_kind" vgs.settings fieldChoice '{"id":"vgs.jarvis","key":"voiceAccount"}' | py_reply 'import sys; print(sys.stdin.read().strip() not in ("absent", "no-select", ""))'; }

scene_jarvis-keys() { # MODE
  jarvis_setup_requirements
  tree_rescan "the Jarvis key capture requirements are scanned"
  expect "Jarvis enables for its key fields" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis key capture daemon answers" ready jarvis_started
  close_notices
  expect "Settings opens for Jarvis's keys" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for Jarvis's keys" 1 settings_count
  expect "Settings opens Jarvis's key page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "Jarvis's key page is shown" '"vgs.jarvis"' settings_page
  settings_tab_click Settings || return 1
  expect_poll "Jarvis's Settings tab is shown" Settings settings_tab_text
  jarvis_anchor_shot "jarvis-keys-$1" SectionHeader Keys
  # A tree with the Providers and keys list draws the Voice fields Provider
  # and API key over a cloud voice and a stand-in key: the saved Realtime
  # arrives through a reload, which starts no key form, and the key offer
  # through the held status.
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"providerKeys"'; then
    local config="$home/.config/vgshell/shell.json" saved="$sandbox/jarvis-keys-config-before"
    cp -- "$config" "$saved" || fail "the settings before the Voice fields are not saved"
    python3 - "$config" <<'PYVOICE' || fail "the Voice fields' Realtime is not written"
import json, os, sys
config = sys.argv[1]
value = json.load(open(config))
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
row["voiceProvider"] = "realtime"
open(config + ".next", "w").write(json.dumps(value))
os.replace(config + ".next", config)
PYVOICE
    expect "deliver Realtime for the Voice fields" ok ipc shell reloadConfig
    expect_poll "the API key field draws" True jarvis_api_key_drawn
    expect "the Jarvis status provider is held for the Voice fields" held ipc smoke holdStatus service vgs.jarvis
    expect "the stand-in voice key publishes" ok held_status_set voiceAccounts '[{"value":"keyring:stand-in-openai","label":"OpenAI"}]'
    jarvis_anchor_shot "jarvis-keys-$1-voice" SectionHeader Voice
    cp -- "$saved" "$config"
    expect "deliver the settings from before the Voice fields" ok ipc shell reloadConfig
  fi
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"mode": {"type": "enum"'; then
    jarvis_anchor_shot "jarvis-mode-$1" Field "Talk mode"
  fi
  settings_close
  expect "Jarvis disables after its key fields" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the Jarvis key capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}
