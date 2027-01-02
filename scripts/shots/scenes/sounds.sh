# Sourced by scripts/sandbox-shots.sh.

scene_sounds_ships() { ships_plugin vgs.system vgs.sounds vgs.notifications vgs.voice vgs.jarvis && tree_has shell/plugins/vgs.voice/manifest.json '"dictation"'; }

# The Sounds section of the System window over the sound events of
# Notifications, Voice and Jarvis, each enabled for the shots, Jarvis once
# its daemon answers: sounds-<mode>-empty before enabling the events,
# sounds-<mode>-list, every event with the sound it
# plays; sounds-<mode>-picker, the New notification picker's list open on
# Off and the core's sounds; and sounds-<mode>-off, Jarvis's tones turned
# off and the notification set to Chime in shell.json; and
# sounds-<mode>-voxtype-missing, the Dictation sounds row's line once the
# stand-in is gone, which names the Voice page. Voice reads its
# dictation sounds from the voxtype stand-in,
# tones on; no shot chooses a dictation value, so nothing is written and
# no service restarts. The player is the harness's pw-play stand-in and no
# shot presses Test, so nothing sounds. The other Appearance sections the
# tree ships are enabled too, so the sidebar holds the whole group whatever
# an earlier scene left disabled. Jarvis is disabled again, the stand-in is
# removed, and the user file, with every other enablement, goes back as
# the scene found it.
sounds_row() { ipc smoke readMatchingDescendant window vgs.sounds FormRow label "$1" "$2"; }

sounds_picker_open() { ipc smoke readMatchingDescendant window vgs.sounds Select currentText "$1" listOpen; }

scene_sounds() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-sounds-shot.json" id box px py voice_found enabled jarvis_sound="Feedback sounds"
  ! tree_has shell/plugins/vgs.jarvis/manifest.json '"feedback": { "label": "Sounds"' || jarvis_sound=Sounds
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  cp -- "$user" "$saved"
  for id in vgs.system vgs.motion vgs.windows vgs.glass vgs.ui vgs.fonts vgs.sounds; do
    ships_plugin "$id" || continue
    expect "enabling $id for the Sounds shots is allowed" ok ipc shell setPluginEnabled "$id" true
  done
  for id in vgs.notifications vgs.voice vgs.jarvis; do
    enabled="$(plugin_enabled "$id")" || fail "the enablement of $id is unreadable"
    if [[ $enabled == True ]]; then
      expect "disabling $id for the empty Sounds page is allowed" ok ipc shell setPluginEnabled "$id" false
    fi
  done
  expect "System → Sounds summons without events" ok ipc shell summon window vgs.system '{"pane":"vgs.sounds"}'
  expect_poll "the empty Sounds page is shown" '["vgs.sounds"]' window_panes
  expect_poll "the page shows the empty state" true ipc smoke readShownDescendant window vgs.sounds EmptyState visible
  park_pointer
  take "sounds-$1-empty"
  expect "the empty Sounds page closes" ok ipc shell hide window vgs.system
  expect_poll "the empty Sounds page is gone" hidden system_shown
  voice_stand_ins
  rescan "the Sounds shots' voxtype stand-in is scanned"
  for id in vgs.notifications vgs.voice vgs.jarvis; do
    expect "enabling $id for the Sounds shots is allowed" ok ipc shell setPluginEnabled "$id" true
  done
  expect_poll "the Jarvis daemon answers hello before the Sounds shots" ready jarvis_started
  # Jarvis requires wlrctl, which the shell finds absent, so enabling it
  # raises its requirement notice, which closes before the shots.
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "System → Sounds summons" ok ipc shell summon window vgs.system '{"pane":"vgs.sounds"}'
  expect_poll "System → Sounds is shown" '["vgs.sounds"]' window_panes
  expect_poll "the section lists Jarvis's own sound" 1 sounds_row "$jarvis_sound" chosen
  expect_poll "the section lists the notification sound, off" 0 sounds_row "New notification" chosen
  expect_poll "the section lists voxtype's dictation tones" 1 sounds_row "Dictation sounds" chosen
  expect "the System window's root takes the focus for the Sounds list" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-list"
  box="$(ipc smoke scopedWindowGeometry window vgs.sounds FormRow "New notification" Select Off)" || box=""
  if read -r px py < <(at_centre "window:System Settings" "$box"); then
    hover "$px" "$py" || fail "hovering the New notification picker failed"
    click "$px" "$py" || fail "clicking the New notification picker failed"
    expect_poll "the New notification picker's list is open" true sounds_picker_open Off
    take_posed "sounds-$1-picker"
    type_keys -k Escape || fail "Escape on the open picker failed"
    expect_poll "the New notification picker's list is closed" false sounds_picker_open Off
  else
    fail "the New notification picker has no box: $box"
  fi
  python3 - "$user" <<'PY' || fail "the user file took no sound choice"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
config.setdefault("sounds", {}).setdefault("vgs.jarvis", {})["feedback"] = ""
config["sounds"].setdefault("vgs.notifications", {})["notification"] = "chime"
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with Jarvis's tones off" ok ipc shell reloadConfig
  expect_poll "the $jarvis_sound row shows Off" 0 sounds_row "$jarvis_sound" chosen
  expect_poll "the New notification row shows Chime" 1 sounds_row "New notification" chosen
  expect "the System window's root takes the focus for the off event" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-off"
  voice_stand_ins_removed
  rescan "the Sounds shots' voxtype stand-in is removed for the missing line"
  close_notices
  expect_poll "the Dictation sounds row states voxtype missing in the warning tone" '"warning"' sounds_row "Dictation sounds" warningTone
  expect "the System window's root takes the focus for the missing line" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-voxtype-missing"
  expect "the System window hides after the Sounds shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Sounds shots" hidden system_shown
  expect "disabling vgs.jarvis after the Sounds shots is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the Sounds shots" absent ipc smoke jarvisProcess
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the Sounds shots"
  expect "the configuration reloads as the Sounds shots found it" ok ipc shell reloadConfig
  expect_poll "Voice's enablement is as the Sounds shots found it" "$voice_found" plugin_enabled vgs.voice
  voice_stand_ins_removed
  rescan "the Sounds shots' voxtype stand-in is removed"
}
