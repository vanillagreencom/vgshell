# Sourced by scripts/sandbox-shots.sh.

scene_jarvis-setup_ships() { [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis; }

# A constructed row can still lie below the clip. Read its label against
# the shown Settings scroll area before framing the shot.
jarvis_setting_shown() { # LABEL
  local area box
  area="$(settings_scroll)" && [[ $area == \{* ]] || { printf 'area=%s\n' "${area:-unread}"; return 1; }
  box="$(ipc smoke shownWindowGeometry "$settings_kind" vgs.settings DisplayedText "$1")" || return
  [[ $box == \[* ]] || { printf 'label=%s\n' "$box"; return 0; }
  python3 -c 'import json,sys
a, b = (json.loads(v) for v in sys.argv[1:])
top = a["bar"][1]
print("shown" if b[2] > 0 and b[3] > 0 and b[1] >= top - 0.5 and b[1] + b[3] <= top + a["height"] + 0.5 else "outside " + sys.argv[2])' "$area" "$box"
}

# The page-link route builds a deep row before revealing it, as it does for
# a user who follows a link into a Settings section.
jarvis_reveal_setting() { # KEY LABEL
  local before="$failures"
  expect "the Jarvis page opens at $2" ok ipc smoke invokeInstanceArgs "$settings_kind" vgs.settings openPage "{\"args\":[\"vgs.jarvis\",\"Settings/$1\"]}"
  [[ $failures == "$before" ]] || return 1
  shots_baseline_safety expect_poll "the Jarvis page shows $2 in view" shown jarvis_setting_shown "$2" &&
    [[ $failures == "$before" ]]
}

jarvis_ships_backups() { grep -q '"fallbacks"' "$repo/shell/plugins/vgs.jarvis/manifest.json"; }

jarvis_backups_drawn() { ipc smoke invokeInstance "$settings_kind" vgs.settings listItems '{"id":"vgs.jarvis","key":"fallbacks"}' | py_reply 'import json,sys; t=sys.stdin.read(); print(t!="absent" and len(json.loads(t)) == 2)'; }

jarvis_brain_choice_ids() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
rows=json.load(sys.stdin)
row=next((p for p in rows if p["id"]=="vgs.jarvis"), None)
choices=[] if row is None else row.get("settingChoices", {}).get("brain", [])
values=[c["value"] for c in choices if c.get("value") and c.get("missing") is not True]
print("\n".join(values[:2]) if len(values) >= 2 else "waiting")'
}

jarvis_brain_choices_ready() {
  local choices
  choices="$(jarvis_brain_choice_ids)" || return
  [[ $choices != waiting ]] && echo True || echo False
}

# The target revision's own Home refusal value, through its held provider.
# The old revision ignores the path argument and offers its original hint.
jarvis_plant_home_cause() { # CAUSE
  local rows key value reply failed=0
  rows="$(node - "$repo" "$1" "$home/Screenshot Home" <<'JSHOME'
const path = require("node:path");
const [tree, cause, home] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const values = gate.readiness({ kind: "answered", causes: [cause] }, { kind: "ready", path: home });
for (const key of ["setup", "setupHome"]) console.log(key + "\t" + JSON.stringify(values[key]));
JSHOME
)" || return 1
  while IFS=$'\t' read -r key value; do
    reply="$(ipc smoke heldStatusSet "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}

# The Accounts and keys list and the list of AI apps and models over
# stand-in keys and apps, as the selected tree's own words draw them
# (AccountStatus.keyRows and appRows): a key in use by the AI model that a
# Check answered, one whose Check failed, a speech key no Check answers and
# one another app saved, each a reference to no real key. One line per
# status key, KEY TAB JSON, for heldStatusSet.
jarvis_key_list_rows() {
  "$node_bin" - "$repo" <<'JSKEYS'
const path = require("node:path");
const plugin = path.join(process.argv[2], "shell/plugins/vgs.jarvis");
const words = require(path.join(plugin, "AccountStatus.js"));
const providers = require(path.join(plugin, "AccountProviders.js"));
const at = Date.UTC(2026, 10, 20, 12);
const key = (id, name, provider, over) => Object.assign({ id, label: name, name, provider,
    providerLabel: providers.PROVIDERS.find(row => row.id === provider).label, own: true, presence: "present",
    checkable: true, check: { kind: "none" } }, over);
const keys = [
    key("keyring:stand-in-openai", "OpenAI", "openai", { check: { kind: "working", at } }),
    key("keyring:stand-in-work", "Work", "anthropic", { check: { kind: "failed", reason: "http-401", at } }),
    key("keyring:stand-in-eleven", "ElevenLabs", "elevenlabs", { checkable: false }),
    key("keyring:stand-in-shared", "Shared", "openrouter", { own: false })
];
const settings = { brain: "keyring:stand-in-openai", fallbacks: [{ brain: "keyring:stand-in-work", model: "" }],
    voiceAccount: "keyring:stand-in-eleven", voiceProvider: "elevenlabs" };
const apps = [
    { id: "app-claude", label: "Claude Code, owner@example.invalid", value: "present", state: "signed-in", source: "cli", plan: "Max" },
    { id: "app-ollama", label: "Ollama, local", value: "present", state: "found", source: "local", plan: "" }
];
console.log("keyProviders\t" + JSON.stringify(providers.keyProviderChoices()));
console.log("providerKeys\t" + JSON.stringify(words.keyRows(keys, "", settings, providers.cloudVoice("elevenlabs"))));
console.log("apps\t" + JSON.stringify(words.appRows(apps, { kind: "found", partial: "" })));
JSKEYS
}

jarvis_plant_key_list() {
  local rows key value reply failed=0
  rows="$(jarvis_key_list_rows)" || return 1
  while IFS=$'\t' read -r key value; do
    reply="$(held_status_set "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}

# Whether the key editor draws on the page.
jarvis_key_form_drawn() { ipc smoke itemTexts "$settings_kind" vgs.settings RowsEditor | py_reply 'import json,sys; t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []; print(any("Key name" in row for row in r))'; }

scene_jarvis-setup() { # MODE
  local accounts_before="$sandbox/jarvis-backups-accounts-before" browser_driver_label
  if jarvis_ships_backups; then
    jarvis_backup_choice_accounts plant "$accounts_before"
  fi
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  # Jarvis requires wlrctl, which the shell finds absent, so enabling it
  # raises its requirement notice, which closes before the shots.
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  browser_driver_label="$(jarvis_status_label browserDriver)" ||
    { row_class=operation fail "the product revision's Jarvis browser tools label is unreadable"; return 1; }
  jarvis_label_shot "jarvis-details-$1-status" "$browser_driver_label"
  jarvis_anchor_shot "jarvis-details-$1-model" SectionHeader "AI model"
  plugin_page_shots "$1" vgs.jarvis "jarvis-page-$1-settings" settings
  plugin_page_shots "$1" vgs.jarvis "jarvis-page-$1-details" details
  page_setup
  expect_poll "the Jarvis page draws the steps it needs" True jarvis_setup_drawn
  jarvis_attention_shot "jarvis-setup-$1" Home
  # The browser row under the tree's own label: Browser, or Jarvis Voice
  # browser with its explainer, which the info-dialog scene opens with
  # --info vgs.jarvis:browser.
  jarvis_label_shot "jarvis-setup-$1-browser" "$(jarvis_status_label browser)" 96
  expect "the Jarvis status provider is held for Home refusal shots" held ipc smoke holdStatus service vgs.jarvis
  for home_case in "text|home=text" "skills|guidance=home-skills-too-large"; do
    IFS='|' read -r home_slug home_cause <<<"$home_case"
    expect "the selected revision publishes its $home_slug Home refusal" ok jarvis_plant_home_cause "$home_cause"
    jarvis_home_step_shot "jarvis-setup-$1-home-$home_slug"
  done
  # A tree with the Accounts and keys list draws it over stand-in keys,
  # then its Add API key form, which opens no terminal.
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"providerKeys"'; then
    shots_baseline_safety expect "the stand-in key list publishes" ok jarvis_plant_key_list
    if ! "$has_setup_tab"; then
      jarvis_reveal_setting providerKeys "$(jarvis_status_label providerKeys)" || return 1
    fi
    jarvis_anchor_shot "jarvis-setup-$1-keys" SectionHeader "$(jarvis_status_label providerKeys)"
    shots_baseline_safety expect "Add API key opens the key form" ok settings_act vgs.jarvis providerKeys
    expect_poll "the key form draws" True jarvis_key_form_drawn
    # The form opens under the list, past the list's own view.
    jarvis_label_shot "jarvis-setup-$1-keys-add" "Key name" 96
  fi
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  if jarvis_ships_backups; then
    expect_poll "the Jarvis AI model choice list shows two rows" True jarvis_brain_choices_ready
    jarvis_backups plant
    expect_poll "the Jarvis backup model list shows two rows" True jarvis_backups_drawn
  fi
  jarvis_anchor_shot "jarvis-settings-$1-model" SectionHeader "AI model"
  if jarvis_ships_backups; then
    jarvis_anchor_shot "jarvis-settings-$1-backups" SectionHeader "Backup models"
  fi
  jarvis_backups clear
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  if jarvis_ships_backups; then
    jarvis_backup_choice_accounts restore "$accounts_before"
  fi
  jarvis_voice_states "$1"
}

# The Voice step over a ready local voice: the local speech stand-in, the
# marker of the tree's first declared tier and the world's local-mode at
# ready, with Jarvis's required tools stood in. First voxtype missing, then the smoke's voxtype stand-in on the
# shell's PATH with its dictation model installed, then a microphone check
# the stand-in source wakes. The
# Local voice field lists the tree's own setup-local choices for a machine
# that runs every tier and picks small: its `choices` over that reading,
# in place of the two rows scripts/fixtures/jarvis/prepare.js plants.
# The before tree's To do chip and the new row's todo kind each name
# work the user can do. Read the enabled action alongside it.
jarvis_voice_step() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
rows = [row for row in json.load(sys.stdin) if row["key"] == "setupVoice"]
if len(rows) != 1:
    print("rows=%d" % len(rows))
else:
    row = rows[0]
    state = [chip[0] for chip in row["chips"]] if sys.argv[1] == "true" else [row["kind"]]
    print(" / ".join(state + [button["text"] for button in row["buttons"] if button["enabled"]]))' "$has_setup_tab"
}

jarvis_voice_audio_defaults() {
  devices_audio | py_reply 'import json,sys; d=json.load(sys.stdin)["defaults"]; print(d["sink"], d["source"])'
}

jarvis_dictation_daemon() {
  lent dictation | py_reply 'import json,sys; print(json.load(sys.stdin)["daemon"])'
}

jarvis_dictation_settled() {
  local state
  state="$(jarvis_dictation_daemon)" || return
  case "$state" in ready|failed|elsewhere) printf 'settled\n' ;; *) printf '%s\n' "$state" ;; esac
}

jarvis_voice_check_step() { # CHIP_TONE
  local heard="Microphone check passed"
  ! tree_has shell/plugins/vgs.jarvis/SetupGate.js '"Jarvis heard you"' || heard="Jarvis heard you"
  if ! "$has_setup_tab" && [[ $1 == success ]]; then
    if [[ $(jarvis_status_text setupVoice) == "$heard" ]]; then
      jarvis_setup_drawn
    else
      echo False
    fi
    return
  fi
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
voice = [row for row in json.load(sys.stdin) if row["key"] == "setupVoice"]
def check(row):
    if sys.argv[2] == "true":
        return [chip[1] for chip in row["chips"]] == [sys.argv[1]]
    return row["kind"] == "todo"
print(len(voice) == 1 and check(voice[0])
      and any(button["tui"] == "check-microphone" and button["enabled"] for button in voice[0]["buttons"]))' "$1" "$has_setup_tab"
}

jarvis_check_state() {
  ipc smoke jarvisProcess | py_reply 'import json,sys
detail = json.load(sys.stdin)["status"].get("detail")
check = detail["state"]["check"] if detail else {"kind": "pending"}
kind = check["kind"]
print(kind + ":" + check["result"] if kind == "done" else kind + ":" + check["reason"] if kind == "failed" else kind)'
}

jarvis_check_settled() {
  local state
  state="$(jarvis_check_state)" || return
  case "$state" in done:*|failed:*|again|unavailable) printf 'settled\n' ;; *) printf '%s\n' "$state" ;; esac
}

jarvis_real_tiers() { # TIERS READY
  python3 - "$repo/shell/plugins/vgs.jarvis" "$1" "$2" <<'PY'
import importlib.machinery, importlib.util, json, os, sys
from pathlib import Path
plugin, path, ready = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
loader = importlib.machinery.SourceFileLoader("setup_local", str(plugin / "setup-local"))
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
value = module.measurement().manifest(plugin / "artifacts.json")
answer = module.choices(value, {"gpu": 8192, "ram": 32768, "threads": 16}, ready)
open(path + ".next", "w").write(json.dumps(answer))
os.replace(path + ".next", path)
print(answer["choices"][0]["label"])
PY
}

jarvis_voice_states() { # MODE
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis" world="$sandbox/jarvis-world"
  local tier auto before private_preset="Password managers and private browsing"
  devices_ready jarvis-voice-shot || return
  before=$failures
  shots_baseline_safety expect_poll "the sandbox speakers and microphone are ready for dictation" \
    'vgs-smoke-speakers vgs-smoke-microphone' jarvis_voice_audio_defaults
  [[ $failures == "$before" ]] || return 1
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  tree_rescan "the Jarvis requirement stand-ins are scanned for the voice states"
  mkdir -p -- "$state" "$data/local/venv/bin"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/local/venv/bin/python"
  chmod 700 -- "$data/local/venv/bin/python"
  tier="$(python3 -c 'import json,os,sys
tier=next(iter(json.load(open(sys.argv[1]))["tiers"]))
open(sys.argv[3],"w").write(json.dumps({"tier": tier, "data": os.path.realpath(sys.argv[2])}))
open(os.path.join(sys.argv[2],"scenario.json"),"w").write(json.dumps({"start": "ready", "checks": [{"afterFrames": 1}]}))
print(tier)' "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data/local" "$state/local-ready.json")" || fail "the local voice marker is not written"
  cp -- "$world/local-mode" "$sandbox/voice-states-local-mode" 2>/dev/null || printf 'absent\n' >"$sandbox/voice-states-local-mode"
  cp -- "$world/local-tiers.json" "$sandbox/voice-states-local-tiers" || fail "the planted local tiers are not saved"
  printf 'ready\n' >"$world/local-mode"
  auto="$(jarvis_real_tiers "$world/local-tiers.json" "$tier")" || fail "setup-local's choices are not read"
  # voxtype missing.
  jarvis_voice_page "with voxtype missing"
  local todo=todo
  if "$has_setup_tab"; then todo="To do"; fi
  expect_poll "the Voice step offers Set up dictation with voxtype missing" "$todo / Set up dictation" jarvis_voice_step
  jarvis_attention_shot "jarvis-setup-$1-voxtype-missing" Voice
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  # voxtype ready.
  voice_stand_ins
  : >"$voice_model_installed"
  rescan "the voxtype stand-in is scanned for the voice states"
  before=$failures
  jarvis_voice_page "with voxtype ready"
  shots_baseline_safety expect_poll "the core's dictation start reaches its result" settled jarvis_dictation_settled
  shots_baseline_safety expect "the core's dictation daemon is ready over the stand-in" ready jarvis_dictation_daemon
  if [[ $failures == "$before" ]]; then
    shots_baseline_safety expect_poll "the local voice can be checked" ready jarvis_check_state
    shots_baseline_safety expect "the Voice step offers Check microphone with voxtype ready" True jarvis_voice_check_step warning
  fi
  if [[ $failures == "$before" ]]; then
    jarvis_attention_shot "jarvis-setup-$1-voxtype-ready" Voice
    expect "Check microphone asks the daemon to start" ok ipc vgs.jarvis invoke check-microphone ''
  fi
  if [[ $failures == "$before" ]]; then
    shots_baseline_safety expect_poll "the microphone check reaches a terminal state" settled jarvis_check_settled
    shots_baseline_safety expect "the check hears the stand-in phrase" done:ready jarvis_check_state
    shots_baseline_safety expect_poll "the completed Voice step follows the page's completion rule" True jarvis_voice_check_step success
  fi
  if [[ $failures == "$before" ]]; then
    jarvis_attention_shot "jarvis-setup-$1-local-voice-ready" Voice
  fi
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  expect_poll "the Local voice field reads setup-local's pick" false jarvis_select_list_open "$auto"
  jarvis_label_shot "jarvis-settings-$1-local-voice" "Local voice model"
  before="$failures"
  shots_baseline_safety expect "the Local voice field takes keyboard focus" focused \
    ipc smoke invokeInstance "$settings_kind" vgs.settings focusField '{"id":"vgs.jarvis","key":"localTier"}'
  if [[ $failures == "$before" ]]; then
    type_keys -k space || fail "sending Space to the Local voice field failed"
    if [[ $failures == "$before" ]] &&
       shots_baseline_safety expect_poll "the Local voice field opens its list" true jarvis_select_list_open "$auto" &&
       [[ $failures == "$before" ]]; then
      take_posed "jarvis-settings-$1-local-voice-open"
      type_keys -k Escape || fail "sending Escape to the Local voice field failed"
      shots_baseline_safety expect_poll "the Local voice field closes its list" false jarvis_select_list_open "$auto"
    fi
  fi
  if tree_has shell/plugins/vgs.jarvis/manifest.json "\"$private_preset\"" &&
     jarvis_reveal_setting privateWindows "Private windows"; then
    before="$failures"
    if shots_baseline_safety expect_poll "the Private windows field reads its default preset" false jarvis_select_list_open "$private_preset" &&
       [[ $failures == "$before" ]]; then
      jarvis_label_shot "jarvis-settings-$1-private-windows" "Private windows"
    fi
  fi
  park_pointer
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  voice_stand_ins_removed
  rm -f -- "${state:?}/local-ready.json" "${data:?}/local/scenario.json"
  cp -- "$sandbox/voice-states-local-mode" "$world/local-mode"
  cp -- "$sandbox/voice-states-local-tiers" "$world/local-tiers.json" || fail "the planted local tiers are not put back"
  jarvis_restore_requirements
}

jarvis_backup_choice_accounts() { # plant|restore BACKUP
  local mode="$sandbox/jarvis-world/account-mode"
  [[ $1 == plant || $1 == restore ]] || fail "unknown Jarvis backup account action: $1"
  if [[ $1 == plant ]]; then
    rm -f -- "$2"
    [[ ! -e $mode ]] || cp -- "$mode" "$2"
    printf 'copilot\n' >"$mode" || fail "the Jarvis backup account mode is not written"
  else
    if [[ -e $2 ]]; then
      cp -- "$2" "$mode"
    else
      rm -f -- "$mode"
    fi
  fi
}

# jarvis_backups plant|clear: write the Jarvis backup model list in the
# shell.json rows Jarvis reads, then reload it.
jarvis_backups() {
  local config="$home/.config/vgshell/shell.json" ids
  [[ $1 == plant || $1 == clear ]] || fail "unknown Jarvis backup model action: $1"
  jarvis_ships_backups || return 0
  if [[ $1 == plant ]]; then
    ids="$(jarvis_brain_choice_ids)" || fail "the Jarvis AI model choices are unreadable"
    [[ $ids != waiting ]] || fail "the Jarvis AI model choice list has fewer than two rows"
  fi
  python3 - "$config" "$1" ${ids:+$ids} <<'PY' || fail "the Jarvis backup model setting is not written"
import json, os, re, sys
config, action, *ids = sys.argv[1:]
value = json.load(open(config)) if os.path.exists(config) else {"version": 2}
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}
    value["plugins"].append(row)
targets = [row]
if action == "plant":
    fallbacks = [{"name": f"backup-{i + 1}", "brain": ids[i], "model": ""} for i in range(2)]
    name_pattern = re.compile(r"^[a-z0-9][a-z0-9-]*$")
    if any(not name_pattern.match(item["name"]) for item in fallbacks):
        raise SystemExit("name-pattern")
    for target in targets:
        target["fallbacks"] = fallbacks
else:
    for target in targets:
        target.pop("fallbacks", None)
open(config, "w").write(json.dumps(value))
PY
  "$node_bin" - "$repo" "$config" <<'NODE' || fail "the Jarvis backup model list does not fit the manifest"
const fs = require("fs");
const path = require("path");
const { load } = require(path.join(process.argv[2], "bin/lib/qml-library.js"));
const logic = load(path.join(process.argv[2], "shell/Core/PluginLogic.js"));
const manifest = JSON.parse(fs.readFileSync(path.join(process.argv[2], "shell/plugins/vgs.jarvis/manifest.json"), "utf8"));
const config = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const row = config.plugins.find(entry => entry.id === "vgs.jarvis") || {};
const value = Object.prototype.hasOwnProperty.call(row, "fallbacks") ? row.fallbacks : [];
const refused = logic.settingRefusal(manifest, "fallbacks", value);
if (refused !== "") { console.error(refused); process.exit(1); }
NODE
  expect "the Jarvis backup model setting is delivered" ok ipc shell reloadConfig
}
