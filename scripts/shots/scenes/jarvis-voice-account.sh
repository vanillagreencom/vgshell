# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-voice-account_ships() { ships_plugin vgs.jarvis vgs.bar vgs.notifications; }

scene_jarvis-voice-account_plan() {
  scene_use jarvis-restart
}

# A turn whose reply stream breaks off, in an open conversation, twice: the
# scripted wire driver's stream-failed gate fails the waiting response, and
# the daemon's real chained engine judges the cause. Each failure is shot
# as the bubble and the bar tooltip show it. On a tree that restarts Jarvis
# after such a failure, the restart's notification card and, after its
# action, the console's Problems list are shot first, while the timed toast
# shows, then the bubble's restart line; a tree without them shows the first
# fault and then, after the Talk press that clears it, the second.
scene_jarvis-voice-account() { scene_jarvis-restart "$1" account; }
