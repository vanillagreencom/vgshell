# Sourced by scripts/sandbox-shots.sh.

scene_polkit_ships() { ships_plugin vgs.polkit; }

scene_polkit_order() { echo 18; }

# The vgs.polkit prompt, asking and after a failed attempt, over the
# probe's stand-in flow (polkitStandInOpen in scripts/smoke/Probe.qml): the
# plugin's own Prompt.qml in a stand-in of the summon host's overlay
# surface. vgs.polkit stays disabled and nothing is typed; the scene reads
# that no request went live, that the stand-in was never submitted and
# that no authentication helper ran while it was open
# (docs/decisions/D062-native-lock-and-polkit-plugins.md).
polkit_flows() { ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["polkitFlows"])'; }

scene_polkit() { # MODE
  local shots_baseline_assertions=false
  local watch_log="$sandbox/shots-polkit-$1-auth.log"
  auth_watch_start "$watch_log"
  expect "vgs.polkit stays disabled for its prompt's shots" False plugin_enabled vgs.polkit
  expect "the stand-in prompt opens" ok ipc smoke polkitStandInOpen "$repo/shell/plugins/vgs.polkit/Prompt.qml"
  expect_poll "the stand-in prompt maps its surface" 1 layer_count vgs:overlay
  park_pointer
  take "polkit-$1"
  expect "the stand-in flow reads a failed attempt" ok ipc smoke polkitStandInFail
  take "polkit-$1-failed"
  expect "the prompt closes and cancels only the stand-in, which was never submitted" '{"submits":0,"cancels":1}' ipc smoke polkitStandInDrop
  expect_poll "the stand-in prompt's surface is gone" 0 layer_count vgs:overlay
  expect "no authentication request went live in this shell" 0 polkit_flows
  expect "no authentication helper runs under the shell" none auth_helpers "$shell_qs_pid"
  kill "$auth_watch_pid" 2>/dev/null || fail "stopping the helper watcher pid $auth_watch_pid failed"
  expect "while the prompt was open, the watcher saw no authentication helper" "" cat -- "$watch_log"
}
