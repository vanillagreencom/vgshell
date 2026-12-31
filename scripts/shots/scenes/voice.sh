# Sourced by scripts/sandbox-shots.sh.

scene_voice_ships() { ships_plugin vgs.voice && tree_has shell/plugins/vgs.voice/manifest.json '"dictation"'; }
scene_voice_plan() { scene_use voice-setup; need_setup voice; }

# Voice's on-screen display over the bare desktop: Voice records through
# the core over the voxtype stand-in. The bridge prints a
# frame every 50 ms, then both are removed with the plugin disabled.
scene_voice() { # MODE
  local voice_scene_failures="$failures" rejected
  rejected="$(
    failures=$((failures + 1))
    take() { printf 'captured\n'; }
    voice_take "voice-$1-osd"
  )"
  expect "control: a failed Voice state requests no capture" "" echo "$rejected"
  voice_scene_stand_ins
  : >"$voice_model_installed"
  voice_bridge_stand_in
  rescan "the Voice stand-ins are scanned"
  expect "enabling vgs.voice for its display is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "the core's daemon is ready for Voice's display" "ready idle" voice_daemon
  expect "Voice starts a recording for its display" ok ipc vgs.voice invoke toggle ""
  expect_poll "Voice draws its plasma orb while recording" 1 ipc smoke layerItemsWith vgs.voice Plasma active true
  expect_poll "the stand-in's frames reach Voice" true voice_level_flowing
  park_pointer
  voice_take "voice-$1-osd"
  expect "disabling vgs.voice after its display is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "Voice's display is gone" 0 ipc smoke layerItemsWith vgs.voice Plasma active true
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  rescan "the Voice stand-ins are removed"
}

voice_level_flowing() { ipc smoke readInstance service vgs.voice level | py_reply 'import json,sys; print(str(json.load(sys.stdin) > 0).lower())'; }
