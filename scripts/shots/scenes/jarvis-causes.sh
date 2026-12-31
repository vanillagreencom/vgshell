# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-causes_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

scene_jarvis-causes_plan() {
  need_setup bar settings jarvis-causes
}

scene_jarvis-causes_prelaunch() {
  scene_settings_prelaunch
}

jarvis_cause_status_rows() { # CAUSE PHASE
  "$node_bin" - "$repo" "$1" "$2" <<'JS'
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const [repo, cause, phase] = process.argv.slice(2);
const { load } = require(path.join(repo, "bin/lib/qml-library.js"));
const PageReference = load(path.join(repo, "shell/Commons/PageReference.js"));
const lib = file => load(file, { "qs.Commons 1.0": { PageReference } });
function literal(source, pattern, label) {
  const match = source.match(pattern);
  if (!match) throw new Error("missing " + label);
  return match[1];
}
const gate = lib(path.join(repo, "shell/plugins/vgs.jarvis/SetupGate.js"));
const session = lib(path.join(repo, "shell/plugins/vgs.jarvis/Session.js"));
const service = fs.readFileSync(path.join(repo, "shell/plugins/vgs.jarvis/Service.qml"), "utf8");
const readyText = literal(service, /publish\("info", message\.daemon === "locked" \? "Jarvis is locked; microphone is off" : "([^"]+)"\)/, "ready literal");
const audioReady = literal(service, /StatusPublication\.write\(shell\.status, "audio", \{ tone: "ok", text: "([^"]+)" \}\)/, "audio literal");
const rows = [["audio", { tone: "ok", text: audioReady }]];
function detail(gate) {
  const state = JSON.parse(JSON.stringify(session.initial()));
  state.gate = gate;
  return { phase: session.phaseOf(state), seq: 1, state };
}
// The steps as Service.qml's publishSetup words them: the Voice step
// declares named actions, so the judge refuses readiness's boolean on it.
// voiceStep keeps the last Voice step value, which shapes Local voice.
let voiceStep = null;
function addSetup(answer, check) {
  const values = gate.readiness(answer, { kind: "empty" });
  values.setupVoice = gate.voiceCheck(values.setupVoice, check);
  voiceStep = values.setupVoice;
  for (const key of ["setup", "setupHome", "setupVoice", "setupModel"]) rows.push([key, values[key]]);
}
function addReady(answer, gateValue) {
  const planted = detail(gateValue || { kind: "up" });
  rows.push(["daemon", { tone: "info", text: readyText }], ["detail", planted]);
  addSetup(answer, planted.state.check);
}
if (phase === "before") {
  if (cause === "speech=local-ready-timeout" || cause === "setup=probe-timeout") addReady({ kind: "answered", causes: [] }, { kind: "up" });
  else {
    const danger = literal(service, /publish\("danger", "([^"]+)"\)/, "old danger literal");
    rows.push(["detail", null], ["daemon", { tone: "danger", text: danger }]);
    addSetup({ kind: "stopped" }, null);
  }
} else if (cause === "speech=local-ready-timeout" || cause === "setup=probe-timeout") {
  addReady({ kind: "answered", causes: [cause] }, cause === "speech=local-ready-timeout" ? { kind: "down", reason: "unconfigured" } : { kind: "up" });
  if (cause === "setup=probe-timeout") {
    const manifest = JSON.parse(fs.readFileSync(path.join(repo, "shell/plugins/vgs.jarvis/manifest.json"), "utf8"));
    // The row as Service.qml shapes LocalRuntime's reading: the sandbox
    // keeps the manifest's default voice, Local.
    rows.push(["localRuntime", gate.localVoiceStep(gate.checkFailure("timeout", manifest.status.localRuntime), "local", voiceStep)]);
  }
} else {
  rows.push(["detail", null], ["daemon", gate.startStatus(cause, false)]);
  addSetup({ kind: "problem", cause }, null);
  // The held provider drops the service's own republish of the Local voice
  // row, so the scene shapes it beside the planted Voice step, from
  // setup-local's reading in the sandbox, which has no local voice.
  rows.push(["localRuntime", gate.localVoiceStep({ tone: "warning", text: "Not set up", action: true }, "local", voiceStep)]);
}
for (const [key, value] of rows) console.log(key + "\t" + JSON.stringify(value));
JS
}

jarvis_plant_cause() { # CAUSE PHASE
  local rows key value reply failed=0
  rows="$(jarvis_cause_status_rows "$1" "$2")" || return
  while IFS=$'\t' read -r key value; do
    reply="$(ipc smoke heldStatusSet "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}

scene_jarvis-causes() { # MODE
  local phase cause slug label
  phase=after
  tree_has shell/plugins/vgs.jarvis/Service.qml "Gate.startStatus(" || phase=before
  expect "enabling vgs.jarvis for cause sheets is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "vgs.jarvis is placed for cause sheets" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis service exists for cause sheets" True record_exists vgs.jarvis
  expect_poll "the Jarvis daemon is settled for cause sheets" ready jarvis_started
  expect "the Jarvis status provider is held for cause sheets" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "the Settings window opens for Jarvis cause sheets" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Jarvis cause sheets" 1 settings_count
  expect "the window opens the Jarvis page for cause sheets" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for cause sheets" '"vgs.jarvis"' settings_page
  page_setup
  for row in \
    "hello-timeout|jarvis: hello=timeout|Hello timeout" \
    "node-too-old|jarvis: node=20.19.5 need=22|Node too old" \
    "daemon-exit|jarvis: daemon=exit code=1 status=0|Daemon exit" \
    "wire-defect|jarvis: protocol=identity|Wire defect" \
    "local-voice|speech=local-ready-timeout|Local voice not ready" \
    "probe-timeout|setup=probe-timeout|Probe timeout"; do
    IFS='|' read -r slug cause label <<<"$row"
    expect "the Jarvis $label cause is planted" ok jarvis_plant_cause "$cause" "$phase"
    hover_widget "the pointer rests on Jarvis for $label" vgs.jarvis || continue
    expect_poll "the Jarvis tooltip opens for $label" true tooltip_opened vgs.jarvis
    take_posed "jarvis-causes-$1-$phase-$slug-widget"
    park_pointer
    expect_poll "the Jarvis tooltip closes for $label" false tooltip_opened vgs.jarvis
    # The four start failures share the same unchecked steps. The daemon
    # reading on Details carries the distinct cause. The probe timeout is
    # local to the Local voice reading, while the speech timeout opens Voice.
    case "$slug" in
      local-voice)
        page_setup
        jarvis_attention_shot "jarvis-causes-$1-$phase-$slug-setup" Voice ;;
      probe-timeout)
        page_details
        jarvis_label_shot "jarvis-causes-$1-$phase-$slug-details" "$(jarvis_status_label localRuntime)" 96 ;;
      *)
        page_details
        jarvis_label_shot "jarvis-causes-$1-$phase-$slug-details" "$(jarvis_status_label daemon)" 96 ;;
    esac
  done
  settings_close
  expect "disabling vgs.jarvis after cause sheets is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after cause sheets" absent ipc smoke jarvisProcess
}
