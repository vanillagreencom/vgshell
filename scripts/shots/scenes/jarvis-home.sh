# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-home_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

# The Jarvis page over a Jarvis home whose AGENTS.md holds a Personality
# section among other instructions, and which kendex's lock does not name:
# the row that shows the home's instructions and the Jarvis session row,
# then, where the tree reads its package drift, the Home folder step
# beside each reading, and last the console's main Jarvis line. A tree from before D126 lays its own
# package out in the folder and shows the section alone; a later tree
# shows the whole file of a home Setup set up (scripts/fixtures/jarvis/
# home.js). The daemon reads the drift of a ready home at once, through
# the J09 world's kendex stand-in (scripts/fixtures/jarvis/prepare.js),
# whose clean report reads current; the behind and kendex-missing
# readings are planted through the held provider, shaped by the tree's
# own SetupGate. A tree with the Jarvis package row (packageStep) draws
# each reading there, beside a Done Home folder step; an older one draws
# it on the Home folder step. The readings are then planted as Jarvis main and as
# a satellite of jarvis-main: an update, an AGENTS.md over its budget and
# the instructions, as the tree words them. A tree with the Replies rows
# reads the home's Technical and Style from its kendex.settings.toml
# through the package's own jarvis-env.sh config. Writable Replies draw
# on Settings in both planted roles. Older trees draw them on Details.
scene_jarvis-home() { # MODE
  local config="$home/.config/vgshell/shell.json" folder="$home/jarvis-instructions" label rows key value kind role
  local instructions=false package=false replies=false reply_choices=false
  grep -q '^function instructionsRow' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && instructions=true
  grep -q '^function packageStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && package=true
  grep -q '^function replyRows' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && replies=true
  tree_has shell/plugins/vgs.jarvis/manifest.json '"replyChoices":' && reply_choices=true
  rm -rf -- "${folder:?}"
  if "$instructions"; then
    "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3], { lock: false })' \
      "$repo/scripts/fixtures/jarvis/home.js" "$folder" "$repo" || fail "the Jarvis home fixture is not made"
  else
    mkdir -p -- "$folder"
  fi
  cat >"$folder/AGENTS.md" <<'AGENTS'
# Jarvis home

Read `.agents/skills/jarvis/persona.md` and follow it.

## Personality

Calm and brief. Answer in short, plain sentences.

## Work

Ask before you send a message for me.
Keep notes in memory when I say remember.
AGENTS
  if "$instructions"; then
    mkdir -p -- "$folder/skills/voice/references" || fail "the voice rules folder is not made"
    printf '%s\n' '---' 'jarvis-voice: true' 'jarvis-voice-rules: spoken' '---' '# Voice' >"$folder/skills/voice/SKILL.md" ||
      fail "the voice skill is not written"
    printf '%s\n' 'Speak briefly.' >"$folder/skills/voice/references/spoken.md" || fail "the voice rules are not written"
  fi
  if "$replies"; then
    # The home's settings, which the package's jarvis-env.sh config reads
    # with the mailbox library the home fixture puts beside the package.
    printf '[env]\nCOMMUNICATION_TECHNICAL = "on"\nJARVIS_STYLE = "friendly"\n' >"$folder/kendex.settings.toml" ||
      fail "the Jarvis home's reply choices are not written"
  fi
  jarvis_home_lease_on || fail "the Jarvis daemon's sandbox HOME lease is not written"
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  if "$instructions"; then
    page_setup
    expect_poll "the Instructions row reports no Home folder" "No home folder" jarvis_status_text instructions
    expect_poll "the Jarvis page draws the steps it needs" True jarvis_setup_drawn
    jarvis_home_step_shot "jarvis-home-$1-no-folder"
  fi
  jarvis_home_setting "$config" "~/jarvis-instructions"
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  # Read the daemon's own values before planting the two roles below.
  if "$reply_choices"; then
    expect_poll "Technical reads the home's choice" On jarvis_home_reply_text technical
    expect_poll "Style reads the home's choice" Friendly jarvis_home_reply_text style
  elif "$replies"; then
    expect_poll "Technical reads the home's choice" On jarvis_status_text technical
    expect_poll "Style reads the home's choice" Friendly jarvis_status_text style
    jarvis_label_shot "jarvis-home-$1-replies-main" "$(jarvis_status_label technical)" 96
  fi
  page_setup
  expect_poll "the Jarvis page draws the steps it needs" True jarvis_setup_drawn
  key=personality
  ! "$instructions" || key=instructions
  label="$(jarvis_status_label "$key")" || fail "the instructions row's label is unreadable"
  expect_poll "the home's instructions row reads the file" Set jarvis_status_text "$key"
  if "$instructions" && ! grep -q '^function instructionsText' "$repo/shell/plugins/vgs.jarvis/JarvisProtocol.js"; then
    expect_poll "the daemon reports the voice rules file on Instructions" linked jarvis_home_voice_rules
  fi
  # The row's label sits under the tab strip at the usual margin.
  jarvis_label_shot "jarvis-home-$1-instructions" "$label" 96
  expect_poll "the Jarvis session row reads the home" reported jarvis_session_reported
  jarvis_label_shot "jarvis-home-$1-session" "$(jarvis_status_label sessionStart)" 96
  if "$instructions"; then
    # The row the drift reading draws on: the Jarvis package row, or the
    # Home folder step of an older tree. A Done step sorts after the open
    # ones, so each shot anchors on that row's label.
    key=setupHome
    if "$package"; then
      key=setupPackage
      expect_poll "the daemon's own drift reading reaches the Jarvis package row" "Up to date" jarvis_status_text setupPackage
    else
      expect_poll "the daemon's own drift reading reaches the Home folder step" lines jarvis_home_lines
    fi
    jarvis_label_shot "jarvis-home-$1-drift-current" "$(jarvis_status_label "$key")" 96
    expect "the Jarvis status provider is held for the drift readings" held ipc smoke holdStatus service vgs.jarvis
    for kind in behind kendex-missing; do
      rows="$("$node_bin" - "$repo" "$folder" "$kind" <<'JSDRIFT'
const path = require("node:path");
const [tree, folder, kind] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const values = gate.readiness({ kind: "answered", causes: [] }, { kind: "ready", path: folder });
if (typeof gate.packageStep === "function") {
    console.log("setupHome\t" + JSON.stringify(values.setupHome));
    console.log("setupPackage\t" + JSON.stringify(gate.packageStep(kind, true, null)));
} else console.log("setupHome\t" + JSON.stringify(gate.homeDrift(values.setupHome, kind)));
JSDRIFT
)" || { fail "the $kind drift reading is unreadable"; continue; }
      while IFS=$'\t' read -r key value; do
        expect "the $kind drift reading publishes" ok ipc smoke heldStatusSet "$key" "$value"
      done <<<"$rows"
      key=setupHome
      ! "$package" || key=setupPackage
      jarvis_label_shot "jarvis-home-$1-drift-$kind" "$(jarvis_status_label "$key")" 96
    done
    for role in main satellite; do
      rows="$(jarvis_home_setup_rows "$folder" "$role" "$reply_choices")" || { fail "the Home readings as $role are unreadable"; continue; }
      while IFS=$'\t' read -r key value; do
        expect "the $key row as $role publishes" ok held_status_set "$key" "$value"
      done <<<"$rows"
      # The before tree sorts the completed step below the first screen.
      # Settings puts the package and conversation text beside Home folder.
      if "$has_setup_tab"; then
        jarvis_anchor_shot "jarvis-home-$1-setup-$role" SectionHeader Setup
        jarvis_home_step_shot "jarvis-home-$1-setup-$role-home"
      else
        jarvis_anchor_shot "jarvis-home-$1-setup-$role" SectionHeader Home
        jarvis_label_shot "jarvis-home-$1-setup-$role-home" "$(jarvis_status_label instructions)" 96
      fi
      if "$reply_choices"; then
        jarvis_home_reply_shot "jarvis-home-$1-replies-$role"
        page_setup
      elif [[ $role == satellite ]] && "$replies"; then
        page_details
        jarvis_label_shot "jarvis-home-$1-replies-satellite" "$(jarvis_status_label technical)" 96
        page_setup
      fi
    done
  fi
  settings_close
  expect "the Jarvis console opens on the home" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps on the home" 1 window_count Jarvis
  expect_poll "the console reads the main Jarvis route for the home" unavailable jarvis_reach_kind
  park_pointer
  take_posed "jarvis-home-$1-console"
  expect "the Jarvis console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the Jarvis console is gone" 0 window_count Jarvis
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  jarvis_home_setting "$config" ""
  jarvis_home_lease_off
  rm -rf -- "${folder:?}"
}

# The rows as ROLE, main or satellite (of jarvis-main), over the home
# FOLDER, KEY TAB JSON a line, shaped by the tree's own SetupGate: a
# package update, an AGENTS.md over its budget and the instructions, with
# the role row; a tree with the Replies rows adds them as that role's.
jarvis_home_setup_rows() { # FOLDER ROLE REPLY_CHOICES
  "$node_bin" - "$repo" "$1" "$2" "$3" <<'JSSETUPROLE'
const path = require("node:path");
const [tree, folder, role, replyChoices] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const home = { kind: "ready", path: folder };
const reach = role === "satellite" ? { kind: "satellite", host: "jarvis-main", reachable: true, cause: "", checkedAt: null } : { kind: "main" };
const causes = ["guidance=agents-over-budget"];
// The same scene records both sides of the wire contract change.
const protocol = load(path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js"));
const instructions = copy => typeof protocol.instructionsText === "function"
    ? gate.instructionsRow({ kind: "text", lines: ["# Jarvis home"], more: false }, causes, home, copy)
    : gate.instructionsRow({ kind: "set", bytes: 9200, limit: 8192, voiceRules: "skills/voice/references/spoken.md" }, home, copy);
// A tree before the role row draws none.
const rows = typeof gate.jarvisMain === "function" ? { jarvisMain: gate.jarvisMain(reach) } : {};
if (typeof gate.packageStep === "function") {
    const copy = gate.copyOf(reach);
    const values = gate.readiness({ kind: "answered", causes }, home, undefined, copy);
    Object.assign(rows, { setup: values.setup, setupHome: values.setupHome, setupPackage: gate.packageStep("behind", true, copy),
        instructions: instructions(copy) });
    if (typeof gate.replyRows === "function") {
        const reading = { kind: "read", technical: "on", style: "friendly" };
        if (replyChoices === "true") rows.replyChoices = gate.replyRows(reading, copy, role === "main", null);
        else Object.assign(rows, gate.replyRows(reading, copy));
    }
} else {
    // The Home folder step as the older Service.qml composed it: the
    // budget caution and the update on the one required step.
    const values = gate.readiness({ kind: "answered", causes }, home, undefined, role === "satellite");
    Object.assign(rows, { setup: values.setup, instructions: instructions(),
        setupHome: typeof gate.homeDrift === "function" ? gate.homeDrift(values.setupHome, "behind") : values.setupHome });
}
for (const [key, value] of Object.entries(rows)) console.log(key + "\t" + JSON.stringify(value));
JSSETUPROLE
}

jarvis_home_voice_rules() {
  ipc smoke jarvisProcess | py_reply 'import json,sys
from urllib.parse import unquote
row=json.load(sys.stdin)["status"].get("instructions") or {}
print("linked" if "/skills/voice/references/spoken.md" in unquote(row.get("info", "")) else "pending")'
}

# The effective reading of one row in the live Replies list.
jarvis_home_reply_text() { # ID
  ipc smoke jarvisProcess | py_reply 'import json,sys
rows=json.load(sys.stdin)["status"].get("replyChoices", [])
row=next((row for row in rows if row["id"] == sys.argv[1]), {})
print(row.get("state", {}).get("text", "pending"))' "$1"
}
jarvis_home_reply_drawn() {
  local box
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings DisplayedText Technical)" || return
  if [[ $box == \[* ]]; then echo drawn; else printf '%s\n' "$box"; fi
}
jarvis_home_reply_shot() { # NAME
  local before="$failures"
  settings_tab_click Settings || { fail "the click on the Jarvis Settings tab failed"; return 1; }
  shots_baseline_safety expect_poll "the Jarvis Settings tab is shown for Replies" Settings settings_tab_text
  # The Settings view builds the rows below the fold after its first frame.
  shots_baseline_safety expect_poll "the Jarvis Replies rows are drawn" drawn jarvis_home_reply_drawn
  if [[ $failures == "$before" ]]; then
    jarvis_label_shot "$1" Technical 96
  fi
}

# "lines" once the Home folder step draws a reading's line.
jarvis_home_lines() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("setupHome"); print("lines" if isinstance(v, dict) and v.get("lines") else "pending")'
}
