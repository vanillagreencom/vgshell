# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-fleet_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

# The Setup section with an empty home folder chosen, which holds no
# kendex mail tool, where the tree offers its Agent fleet row, then the
# Jarvis session row and the console's main Jarvis line for that folder.
# A tree from before D126 lays its own package out in the folder; a later
# tree reads it as no Jarvis home yet. Where the tree's Home folder step
# offers the main computer's home, that step is planted as it reads while
# Main Jarvis host names another computer, so no read leaves the sandbox.
scene_jarvis-fleet() { # MODE
  local config="$home/.config/vgshell/shell.json" folder="$home/jarvis-home" rows key value
  rm -rf -- "${folder:?}"
  mkdir -p -- "$folder"
  jarvis_home_lease_on || fail "the Jarvis daemon's sandbox HOME lease is not written"
  jarvis_home_setting "$config" "~/jarvis-home"
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  page_setup
  expect_poll "the Jarvis Setup section draws its rows" True jarvis_setup_drawn
  expect_poll "the Jarvis session row reads the folder" reported jarvis_session_reported
  # The Home folder step reads Done in a tree that lays its package out,
  # and Done sorts after the open steps, so the shot anchors on that step.
  jarvis_label_shot "jarvis-fleet-$1" "$(jarvis_status_label setupHome)" 96
  jarvis_label_shot "jarvis-fleet-$1-session" "$(jarvis_status_label sessionStart)" 96
  expect "the Jarvis status provider is held for the main computer's home" held ipc smoke holdStatus service vgs.jarvis
  rows="$("$node_bin" - "$repo" "$folder" <<'JSCLONE'
const path = require("node:path");
const [tree, folder] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
if (typeof gate.homeSetupStep !== "function") process.exit(0);
const copy = typeof gate.copyOf === "function" ? "jarvis-main" : true;
const home = causes => gate.readiness({ kind: "answered", causes }, { kind: "ready", path: folder }, undefined, copy).setupHome;
console.log("setupHome\t" + JSON.stringify(home(["home=not-set-up"])));
if (typeof gate.fleetStep === "function") {
    // Both revisions frame a ready copy with its mail tool. The selected
    // revision decides whether that row also shows the stopped watch.
    const tool = path.join(folder, ".agents/skills/mailbox/scripts/lane-mail");
    console.log("setupHome\t" + JSON.stringify(home([])));
    console.log("setupFleet\t" + JSON.stringify(gate.fleetRoute(gate.fleetStep(folder, tool, "stopped"), true, true)));
}
JSCLONE
)" || fail "the Jarvis fleet fixture is unreadable"
  IFS=$'\t' read -r key value <<<"${rows%%$'\n'*}"
  if [[ -n $key ]]; then
    expect "the main computer's Home folder step publishes" ok ipc smoke heldStatusSet "$key" "$value"
  fi
  jarvis_label_shot "jarvis-fleet-$1-main" "$(jarvis_status_label setupHome)" 96
  if [[ $rows == *$'\n'* ]]; then
    local before="$failures" label
    while IFS=$'\t' read -r key value; do
      expect "the satellite watch view publishes $key" ok ipc smoke heldStatusSet "$key" "$value"
    done <<<"${rows#*$'\n'}"
    label="$(jarvis_status_label setupFleet)" || fail "the Agent fleet label is unreadable"
    if [[ $failures == "$before" ]]; then
      jarvis_label_shot "jarvis-fleet-$1-watch-stopped" "$label" 96
    fi
  fi
  settings_close
  expect "the Jarvis console opens on the folder" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps on the folder" 1 window_count Jarvis
  expect_poll "the console reads the main Jarvis route for the folder" unavailable jarvis_reach_kind
  park_pointer
  take_posed "jarvis-fleet-$1-console"
  expect "the Jarvis console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the Jarvis console is gone" 0 window_count Jarvis
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  jarvis_home_setting "$config" ""
  jarvis_home_lease_off
  rm -rf -- "${folder:?}"
}
