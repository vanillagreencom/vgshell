# Sourced by scripts/sandbox-shots.sh.

scene_voice-migration_ships() {
  ships_plugin vgs.voice vgs.settings vgs.jarvis && tree_has shell/plugins/vgs.voice/manifest.json '"dictation"'
}
scene_voice-migration_plan() { scene_use jarvis-setup; need_setup voice-migration; }

# Compare the actual Settings rows with the service's published step. The
# older product offers ordinary setup for this missing model. The new one
# offers exactly one migration and draws its two disclosure lines.
voice_migration_row() {
  local setup
  setup="$(ipc smoke readInstance service vgs.voice setupValue)" || return
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
value = json.loads(sys.argv[1])
rows = [row for row in json.load(sys.stdin) if row["key"] == "setup"]
if len(rows) != 1:
    print("rows=%d" % len(rows))
else:
    row = rows[0]
    buttons = [(button["text"], button["enabled"]) for button in row["buttons"]]
    lines = value["lines"]
    drawn = any(row["lines"][i:i + len(lines)] == lines for i in range(len(row["lines"])))
    if value["action"] == "migrate" and buttons == [("Update speech model", True)] and len(lines) == 2 and drawn:
        print("migration")
    elif value["action"] == "setup" and buttons == [("Set up", True)]:
        print("setup")
    else:
        print("action=%s buttons=%s lines=%s drawn=%s" % (value["action"], buttons, len(lines), drawn))' "$setup"
}

# Jarvis owns the explanation and link. The button belongs to Voice.
voice_migration_jarvis_row() {
  local status
  status="$(ipc smoke statusValues vgs.jarvis)" || return
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
step = json.loads(sys.argv[1]).get("setupVoice", {})
rows = [row for row in json.load(sys.stdin) if row["key"] == "setupVoice"]
if len(rows) != 1:
    print("rows=%d" % len(rows))
elif step.get("action") == "dictation" and any(b["text"] == "Set up dictation" and b["enabled"] for b in rows[0]["buttons"]):
    print("setup")
elif not rows[0]["buttons"] and "(page:vgs.voice/Settings/setup)" in step.get("hint", "") and any("voxtype 2" in line for line in rows[0]["lines"]):
    print("migration")
else:
    print("pending")' "$status"
}

# Plant the ready local speech stand-in used by jarvis-setup. Only the
# dictation model is old. Neither scene starts a recording or presses an
# action. The command and data files belong to the sandbox.
voice_migration_local() {
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis/local" tier
  mkdir -p -- "$state" "$data/venv/bin"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/venv/bin/python"
  chmod 700 -- "$data/venv/bin/python"
  tier="$(python3 - "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data" "$state/local-ready.json" <<'PY'
import json, os, sys
tier = next(iter(json.load(open(sys.argv[1]))["tiers"]))
with open(sys.argv[3], "w") as marker:
    json.dump({"tier": tier, "data": os.path.realpath(sys.argv[2])}, marker)
with open(os.path.join(sys.argv[2], "scenario.json"), "w") as scenario:
    json.dump({"start": "ready"}, scenario)
print(tier)
PY
)" || return 1
  jarvis_real_tiers "$sandbox/jarvis-world/local-tiers.json" "$tier" >/dev/null
}

scene_voice-migration() { # MODE
  local voice_scene_failures="$failures" expected=setup id
  local world="$sandbox/jarvis-world" saved="$sandbox/voice-migration-local-mode"
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis/local"
  local -a enabled=() stood=()
  devices_ready voice-migration || return
  if tree_has shell/plugins/vgs.voice/manifest.json '"dictation": "migrate"'; then expected=migration; fi
  for id in vgs.voice vgs.jarvis vgs.settings; do
    case "$(plugin_enabled "$id")" in
      True) enabled+=("$id") ;;
      False) ;;
      *) fail "the initial $id enablement is unreadable"; return 1 ;;
    esac
  done
  for id in "${enabled[@]}"; do
    [[ $id != vgs.settings ]] || continue
    expect "the previous $id holder releases dictation" ok ipc shell setPluginEnabled "$id" false
    expect_poll "the previous $id holder is gone" False record_exists "$id"
  done
  voice_stand_ins
  voice_bridge_stand_in
  rm -f -- "${voice_model_installed:?}"
  printf '%s\n' 2.0.0 >"$sandbox/voxtype-version"
  printf '%s\n' parakeet-tdt-0.6b-v3 >"$sandbox/voxtype-model"
  if [[ $(shell_resolves wl-copy) == none ]]; then
    printf '#!/bin/sh\nexit 0\n' >"$shim/wl-copy"
    chmod 755 "$shim/wl-copy"
    stood+=(wl-copy)
  fi
  jarvis_setup_requirements || fail "the Jarvis stand-ins are not written"
  cp -- "$world/local-mode" "$saved"
  cp -- "$world/local-tiers.json" "$saved.tiers"
  printf 'ready\n' >"$world/local-mode"
  voice_migration_local || fail "the local voice fixture is not ready"
  rescan "the old model and voxtype 2.0.0 stand-ins are scanned"
  for id in vgs.settings vgs.voice; do
    expect "enabling $id for the migration is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built for the migration" True record_exists "$id"
  done
  expect_poll "the core holds the old model stopped" "absent idle" voice_daemon
  expect "the Voice page opens for the old model" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.voice"}'
  expect_poll "the Settings window maps for the old model" 1 settings_count
  expect_poll "the Voice page shows the old model" '"vgs.voice"' settings_page
  page_setup
  shots_baseline_safety expect_poll "Voice offers the old model's one correction" "$expected" voice_migration_row
  voice_setup_reveal || fail "the old model's row cannot be revealed"
  shots_baseline_safety expect_poll "the old model's row and button are in view" in-view voice_setup_in_view
  park_pointer
  voice_take "voice-migration-$1-page"
  settings_close
  jarvis_voice_page "with the old speech model"
  shots_baseline_safety expect_poll "Jarvis's Voice step names the old model's correction" "$expected" voice_migration_jarvis_row
  if [[ $failures == "$voice_scene_failures" ]]; then
    jarvis_attention_shot "voice-migration-$1-jarvis" Voice
  fi
  settings_close
  for id in vgs.jarvis vgs.voice vgs.settings; do
    [[ $id != vgs.settings || " ${enabled[*]} " != *" vgs.settings "* ]] || continue
    expect "disabling $id after the migration picture is allowed" ok ipc shell setPluginEnabled "$id" false
    expect_poll "$id is gone after the migration picture" False record_exists "$id"
  done
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge" "${sandbox:?}/voxtype-version" "$sandbox/voxtype-model"
  rm -f -- "${state:?}/local-ready.json" "${data:?}/scenario.json" "$data/venv/bin/python"
  cp -- "$saved" "$world/local-mode"
  cp -- "$saved.tiers" "$world/local-tiers.json"
  for id in "${stood[@]}"; do rm -f -- "${shim:?}/$id"; done
  jarvis_restore_requirements
  for id in "${enabled[@]}"; do
    [[ $id != vgs.settings ]] || continue
    expect "$id returns to its initial state" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built again" True record_exists "$id"
    close_notices
  done
}
