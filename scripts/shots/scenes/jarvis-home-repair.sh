# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-home-repair_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

scene_jarvis-home-repair_plan() {
  need_setup bar settings jarvis-home-repair
}

# Each Home repair state uses the selected revision's own status rules:
# a partial package kendex installed (home), one kendex never installed
# (setup), a failed Repair and a completed one, and a failed Repair beside
# a Done step with an unknown drift reading and with none. A revision with
# no repair result formatter keeps its one refusal. A tree with the
# Jarvis package row (SetupGate.packageStep) draws the drift reading and a
# failed Update's cause on that row and leaves the Done Home folder step
# clear; an older tree draws both on the Home folder step.
scene_jarvis-home-repair() { # MODE
  local state rows key value name
  local -a home_states=(home setup failed complete done-failed-unknown done-failed-none)
  # A partial package kendex never installed has its own route only in a
  # tree with the Home folder step's Set up; before it, that state draws
  # the Repair view the home state already shows.
  grep -q '^function homeSetupStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" || home_states=(home failed complete done-failed-unknown done-failed-none)
  # A tree before the drift reading draws no drift line, so its two
  # Done-plus-failed states are one view: capture it once, as
  # done-failed-unknown, which both after states pair with.
  local package=false
  grep -q '^function packageStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && package=true
  if ! "$package" && ! grep -q '^function homeDrift' "$repo/shell/plugins/vgs.jarvis/SetupGate.js"; then
    local -a drawn=()
    for state in "${home_states[@]}"; do [[ $state == done-failed-none ]] || drawn+=("$state"); done
    home_states=("${drawn[@]}")
  fi
  # The older revision has one package-refusal view for all three cases.
  # Capture that distinct view once; all after cases pair with this before.
  if ! node - "$repo" <<'JSHOMEVERSION'
const path = require("node:path"), tree = process.argv[2];
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
process.exit(typeof load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } }).homeRepairResult === "function" ? 0 : 1);
JSHOMEVERSION
  then home_states=(home complete); fi
  expect "Jarvis enables for Home repair views" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers for Home repair views" ready jarvis_started
  expect "the Jarvis status provider is held for Home repair views" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "Settings opens Jarvis for Home repair views" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for Home repair views" 1 settings_count
  expect "Settings selects Jarvis for Home repair views" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "Settings shows Jarvis for Home repair views" '"vgs.jarvis"' settings_page
  page_setup
  for state in "${home_states[@]}"; do
    rows="$(node - "$repo" "$state" "$home/Screenshot Home" <<'JSHOMEREPAIR'
const path = require("node:path");
const [tree, state, folder] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const done = state === "complete" || state.startsWith("done-failed-");
const home = { kind: "ready", path: folder, repair: { kind: state === "setup" ? "setup" : "home", folder,
    lastRepair: state === "failed" || state.startsWith("done-failed-") ? { kind: "failed", cause: "refresh-failed", code: 1 } : null } };
const values = gate.readiness({ kind: "answered", causes: done ? [] : ["home=package"] }, home, home);
// The step as Service.qml composes it: the daemon's home-drift message for
// the home its homes message names (Home.relativeHome's `~/path` form),
// then the drift line, then the last run's cause. A tree before the drift
// reading has neither function and draws the run's cause alone.
const reading = state === "done-failed-unknown" ? "unknown" : "none";
const relative = "~/" + path.basename(folder);
const kind = typeof gate.driftKind === "function"
    ? gate.driftKind(reading === "none" ? null : { home: relative, drift: { kind: reading } }, relative) : reading;
if (typeof gate.packageStep === "function") {
    // The Jarvis package row beside a Done Home folder step, which keeps no
    // run's cause; a home that is not set up shows no package row.
    values.setupHome = gate.homeRepairResult(values.setupHome, home);
    values.setupPackage = gate.homeRepairResult(gate.packageStep(kind, values.setupHome.tone === "ok", null), home);
} else {
    if (typeof gate.homeDrift === "function") values.setupHome = gate.homeDrift(values.setupHome, kind);
    if (typeof gate.homeRepairResult === "function") values.setupHome = gate.homeRepairResult(values.setupHome, home, kind);
}
for (const key of ["setup", "setupHome", "setupPackage"]) if (values[key] !== undefined) console.log(key + "\t" + JSON.stringify(values[key]));
JSHOMEREPAIR
)" || { fail "Home repair state $state is unreadable"; continue; }
    while IFS=$'\t' read -r key value; do
      expect "the Home repair $state $key value publishes" ok ipc smoke heldStatusSet "$key" "$value"
    done <<<"$rows"
    name="jarvis-home-repair-$1-$state"
    # A Done step sorts after the open ones, below the first screen, so its
    # shot anchors on the step's own label; a tree with the Jarvis package
    # row frames that row, which carries the drift reading and the run.
    case $state in
      complete|done-failed-*)
        if "$package"; then jarvis_label_shot "$name" "$(jarvis_status_label setupPackage)" 96
        else jarvis_label_shot "$name" "$(jarvis_status_label setupHome)" 96; fi ;;
      *) jarvis_anchor_shot "$name" SectionHeader Setup ;;
    esac
    clone_record "$name" settings
    page_state_record "$name" "$1" vgs.jarvis
  done
  settings_close
  expect "Jarvis disables after Home repair views" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after Home repair views" absent ipc smoke jarvisProcess
}
