# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-voice-setup_ships() { ships_plugin vgs.jarvis vgs.bar vgs.notifications; }

scene_jarvis-voice-setup_plan() {
  scene_use jarvis-restart
}

scene_jarvis-voice-setup() { scene_jarvis-restart "$1" setup; }
