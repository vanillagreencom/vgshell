# Sourced by scripts/sandbox-shots.sh.

scene_elevenlabs-voices_ships() {
  [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis &&
    python3 - "$tree/shell/plugins/vgs.jarvis/manifest.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    sys.exit("elevenLabs" not in json.load(source).get("status", {}))
PY
}

scene_elevenlabs-voices_init() {
  # The ElevenLabs voices (VGS-1202) read from a stored key, as a user with
  # network reads them: the test lease preloads the loopback stand-in inside
  # the daemon's private network namespace. The owned provider copy and the
  # fixture key share the stand-in's origin. One stored ElevenLabs key
  # is planted for the daemon and for the account reader's world, the
  # keyring stand-ins answer it present, and Jarvis picks it as the sole key.
  # Hearing is the ready local voice of jarvis_voice_states with the
  # voxtype stand-in. First the stand-in refuses the key, as ElevenLabs
  # refuses a key that may not read voices: the Settings tab's Voice section
  # and the Details tab's ElevenLabs voices line. Then it lists the voices:
  # the Voice section, the Voice field's list open, and that Details line.
  elevenlabs_port=45127
  return 0
}

# elevenlabs_line_has TEXT: whether the Details tab's ElevenLabs voices
# line reads TEXT.
elevenlabs_line_has() { ipc smoke itemTexts "$settings_kind" vgs.settings StatusRow | py_reply 'import json,sys; print(any("ElevenLabs voices" in r and sys.argv[1] in r for r in json.load(sys.stdin)))' "$1"; }

elevenlabs_page() { # LABEL
  expect "enabling vgs.jarvis $1 is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello $1" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps $1" 1 settings_count
  expect "the window opens the Jarvis page $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown $1" '"vgs.jarvis"' settings_page
  page_details
}

elevenlabs_off() {
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
}

scene_elevenlabs-voices() { # MODE
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis" world="$sandbox/jarvis-world"
  local backend="$repo/shell/plugins/vgs.jarvis/backend" config="$home/.config/vgshell/shell.json"
  local origin="http://127.0.0.1:$elevenlabs_port" first="My voice (cloned)" field x y
  local saved="$sandbox/elevenlabs-voices-before"
  mkdir -p -- "$saved" "$state" "$data/local/venv/bin"
  cp -- "$backend/Providers.js" "$config" "$saved/" || { fail "the ElevenLabs scene's files are not saved"; return 1; }
  [[ ! -e $state/keys.json ]] || cp -- "$state/keys.json" "$saved/keys.json"
  # loads: scripts/smoke/mutate.py scripts/fixtures/jarvis/elevenlabs-voices.js -- the scene prepares the private provider and installs its lease preload
  python3 -B "$checkout/scripts/smoke/mutate.py" --jarvis-elevenlabs-origin "$sandbox" "$elevenlabs_port" || {
    fail "the ElevenLabs provider copy could not be prepared"; return 1;
  }
  python3 - "$checkout/scripts/fixtures/jarvis/elevenlabs-voices.js" "$elevenlabs_port" "$world" \
    "$origin" "$state/keys.json" "$config" <<'PY' || { fail "the ElevenLabs stand-in is not planted"; return 1; }
import json, os, sys
standin, port, world, origin, keys, config = sys.argv[1:]
with open(os.path.join(world, "elevenlabs-preload.js"), "x", encoding="utf-8") as preload:
    mode = json.dumps(os.path.join(world, "elevenlabs-mode"))
    preload.write('if (!process.env.JARVIS_TEST_ROOT) throw new Error("elevenlabs-voices: outside-jarvis-world");\n')
    preload.write(f"require({json.dumps(standin)}).serve({int(port)}, {mode});\n")
reference = {"provider": "elevenlabs", "account": "personal", "origin": origin,
             "attributes": {"service": "vgs-jarvis", "provider": "elevenlabs", "account": "personal", "origin": origin}}
for path in (keys, os.path.join(world, "keys.json")):
    open(path, "w").write(json.dumps([reference]))
value = json.load(open(config))
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
row["voiceProvider"] = "elevenlabs"
open(config + ".next", "w").write(json.dumps(value))
os.replace(config + ".next", config)
PY
  expect "deliver the ElevenLabs voice provider" ok ipc shell reloadConfig
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  voice_stand_ins
  tree_rescan "the Jarvis requirement and voxtype stand-ins are scanned for the ElevenLabs voices"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/local/venv/bin/python"
  chmod 700 -- "$data/local/venv/bin/python"
  python3 -c 'import json,os,sys
tier=next(iter(json.load(open(sys.argv[1]))["tiers"]))
open(sys.argv[3],"w").write(json.dumps({"tier": tier, "data": os.path.realpath(sys.argv[2])}))
open(os.path.join(sys.argv[2],"scenario.json"),"w").write(json.dumps({"start": "ready"}))' "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data/local" "$state/local-ready.json" || fail "the local voice marker is not written"
  cp -- "$world/local-mode" "$saved/local-mode" 2>/dev/null || printf 'absent\n' >"$saved/local-mode"
  printf 'ready\n' >"$world/local-mode"
  # The key refused.
  printf 'refused\n' >"$world/elevenlabs-mode"
  elevenlabs_page "with the ElevenLabs key refused"
  expect_poll "the ElevenLabs voices line reads Could not read voices" True elevenlabs_line_has "Could not read voices"
  jarvis_label_shot "elevenlabs-voices-details-$1-refused" "ElevenLabs voices"
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  jarvis_anchor_shot "elevenlabs-voices-settings-$1-refused" SectionHeader Voice
  elevenlabs_off
  # The voices listed.
  printf 'listed\n' >"$world/elevenlabs-mode"
  elevenlabs_page "with the ElevenLabs voices listed"
  expect_poll "the ElevenLabs voices line reads 6 voices" True elevenlabs_line_has "6 voices"
  jarvis_label_shot "elevenlabs-voices-details-$1-listed" "ElevenLabs voices"
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  expect_poll "the Voice field reads the account's first voice" false jarvis_select_list_open "$first"
  jarvis_anchor_shot "elevenlabs-voices-settings-$1-listed" SectionHeader Voice
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"vgs.jarvis","key":"voice"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Voice field opens its list" true jarvis_select_list_open "$first"
    take_posed "elevenlabs-voices-settings-$1-open"
    type_keys -k Escape || fail "sending Escape to the Voice field failed"
    expect_poll "the Voice field closes its list" false jarvis_select_list_open "$first"
  else
    fail "the Voice field is unreadable: ${field:-}"
  fi
  park_pointer
  elevenlabs_off
  voice_stand_ins_removed
  rm -f -- "${world:?}/elevenlabs-preload.js" "$world/elevenlabs-mode"
  cp -- "$saved/Providers.js" "$backend/"
  cp -- "$saved/shell.json" "$config"
  expect "deliver the settings from before the ElevenLabs voices" ok ipc shell reloadConfig
  rm -f -- "${state:?}/keys.json" "${state:?}/local-ready.json" "${data:?}/local/scenario.json" "${world:?}/keys.json"
  [[ ! -e $saved/keys.json ]] || cp -- "$saved/keys.json" "$state/keys.json"
  cp -- "$saved/local-mode" "$world/local-mode"
  rm -rf -- "${saved:?}"
  jarvis_restore_requirements
}
