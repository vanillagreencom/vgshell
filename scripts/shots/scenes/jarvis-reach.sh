# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-reach_ships() { ships_plugin vgs.jarvis; }

# The console's Chat tab over an unavailable forwarding route, in the
# selected revision's own drawing of that reading.
jarvis_reach_drawn() {
  ipc smoke itemTexts window vgs.jarvis QQuickText | py_reply 'import json,sys; print(any(t.startswith("Jarvis cannot forward requests") for row in json.load(sys.stdin) for t in row))'
}

scene_jarvis-reach() { # MODE
  expect "Jarvis enables for the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers for the forwarding warning" ready jarvis_started
  expect "the Jarvis status provider is held for the forwarding warning" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "the unavailable route publishes" ok ipc smoke heldStatusSet mainReach '{"kind":"unavailable","host":"","cause":"no-home"}'
  expect "the Jarvis console summons for the forwarding warning" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps for the forwarding warning" 1 window_count Jarvis
  expect_poll "the Jarvis console draws the forwarding warning" True jarvis_reach_drawn
  park_pointer
  take_posed "jarvis-reach-$1-unavailable"
  expect "the Jarvis console hides after the forwarding warning" ok ipc shell hide window vgs.jarvis
  expect "Jarvis disables after the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after the forwarding warning" absent ipc smoke jarvisProcess
}
