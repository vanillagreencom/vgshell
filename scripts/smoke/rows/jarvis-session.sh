# The Jarvis in the terminal row against the real core and shipped helper, with
# the inert package command scripts/fixtures/jarvis/session-package.py.
# Boot and manual starts keep their mode and origin and start on the
# session record, with no account. An Account change reaches no session,
# Stop is a plain stop, and turning Jarvis off stops nothing. Refused home
# choices leave the live session's home held. Model/since remain on Settings.
# Controls retain duplicate-start detection, refused-home ownership and
# model/since publication at these existing boundaries. The Settings tab
# draws the Home folder and Jarvis in the terminal labels where the screenshot
# scenes' jarvis_label_shot finds them, by displayed words alone.
# Settings shows the default Permissions and saves a more cautious choice.
# With voxtype 2.0.0 feedback on, a Local request and a cancelled request
# leave no cues. Plain dictation on the same daemon plays start and stop.
# The stand-in records cues in order. It plays no sound.
# No latency ceiling. Reads poll once per nested IPC round trip.
# loads: shell/plugins/vgs.jarvis/backend/skills/*.md -- a run-time load by a computed name
# loads: .agents/skills/jarvis/* bin/lib/account-folders.js bin/lib/anchored.js bin/lib/qml-library.js -- a load past a process the row runs, or a copy
# loads: scripts/fixtures/jarvis/home.js -- a fixture a harness function the row calls starts or reads
# loads: scripts/smoke/fixtures/voxtype/* -- a fixture a harness function the row calls starts or reads
# loads: scripts/fixtures/schema-check.js scripts/fixtures/jarvis-claude/stream-json.schema.json -- a load past a process the row runs, or a copy
# loads: shell/Commons/PageReference.js shell/plugins/vgs.jarvis/SetupGate.js -- the judge runs under node over the row's reading
# loads: scripts/smoke/mutate.py scripts/qml_controls.py scripts/qml_source.py shell/plugins/vgs.jarvis/backend/session-control.js shell/plugins/vgs.jarvis/SessionStart.qml -- the launcher controls edit their private copies
set -euo pipefail
# shellcheck disable=SC2168 # smoke_row sources this file inside its function.
local jarvis_fixture_tree="" jarvis_fixture_shim="" jarvis_fixture_name="" jarvis_fixture_revision=""
jarvis_fixture_begin
# Retained task observations can notify during the real daemon's session
# checks. Give only this row's J09 lease a recorded command double, never
# a host notify-send or a replacement in the shared command directory.
python3 - "$sandbox/jarvis-world/standins" "$jarvis_fixture_shim/.jarvis-world-standins" \
  "$smoke_log_dir/jarvis-session-notify.jsonl" <<'PYNOTIFY'
from pathlib import Path
import shutil,sys
source,owned,record=map(Path,sys.argv[1:])
shutil.copytree(source,owned)
command=owned/"notify-send"
with command.open("x") as out:
    out.write("#!/usr/bin/env python3\nimport json,sys\nwith open("+repr(str(record))+", 'a') as out:\n    out.write(json.dumps(sys.argv[1:])+'\\n')\n")
command.chmod(0o700)
PYNOTIFY
expected_errors+=("${dictation_absent_errors[@]}")
# The session rows read the shell's ~/SmokeJarvis below; the daemon judges
# its own world's, which each world it starts makes ready, so it logs no
# home cause (jarvis_world_home).
jarvis_world_home "$jarvis_fixture_tree" SmokeJarvis || fail "the daemon's fixture Jarvis home cannot be seeded"
session_config="$home/.config/vgshell/shell.json"
session_home="$home/SmokeJarvis"
session_account="$home/.claude"
session_package="$session_home/.agents/skills/jarvis"
mkdir -p -- "$session_home"
session_account_made=false
[[ -d $session_account ]] || { mkdir -- "$session_account"; session_account_made=true; }
# The account's id as the Jarvis page saves it.
session_brain="$(python3 -c 'import hashlib,json,sys; print("cli:" + hashlib.sha256(json.dumps(["claude", sys.argv[1]], separators=(",", ":")).encode()).hexdigest()[:32])' "$session_account")"

# The stand-in's answers by verb, as "STATE REASON" words, each naming the
# session record's app and account; its calls start over.
session_answers() { # STATUS START STOP
  python3 - "$session_package/scripts" "$session_home" "$session_account" "$@" <<'PY'
import json, os, sys
folder, home, account = sys.argv[1:4]
answers = {}
for verb, words in zip(["status", "start", "stop"], sys.argv[4:]):
    state, reason = words.split()
    answers[verb] = {"exit": 0, "object": {"state": state, "reason": reason, "home": home, "harness": "claude", "account": account}}
json.dump(answers, open(os.path.join(folder, "answers.json"), "w"))
if os.path.exists(os.path.join(folder, "calls.log")):
    os.unlink(os.path.join(folder, "calls.log"))
PY
}
session_calls() { # VERB
  python3 - "$session_package/scripts/calls.log" "$1" <<'PY'
import json, os, sys
lines = open(sys.argv[1]).read().splitlines() if os.path.exists(sys.argv[1]) else []
try:
    print(json.dumps([row["argv"] for row in map(json.loads, lines) if row["argv"][0] == sys.argv[2]]))
except ValueError:
    print("partial")
PY
}
# A start on the record: its app and no account, so the package keeps the
# record's own.
session_start_words() { # MODE ORIGIN...
  python3 -c 'import json,sys; print(json.dumps([["start", "--harness", "claude", "--mode", sys.argv[2], "--origin", origin, "--home", sys.argv[1]] for origin in sys.argv[3:]]))' \
    "$session_home" "$@"
}
session_count() { # VERB
  session_calls "$1" | py_reply 'import json,sys; text=sys.stdin.read(); print(len(json.loads(text)) if text.startswith("[") else text.strip())'
}
# Whether the package took more status reads than COUNT.
session_read_since() { # COUNT
  local now
  now="$(session_count status)"
  [[ $now =~ ^[0-9]+$ ]] && (( now > $1 )) && echo true || echo false
}
session_row() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
value=json.load(sys.stdin)["status"].get("sessionStart")
print(json.dumps([value["text"], value.get("hint", "")]) if isinstance(value, dict) and "text" in value else "pending")
'
}
session_text() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
value=json.load(sys.stdin)["status"].get("sessionStart")
print(value["text"] if isinstance(value, dict) and "text" in value else "pending")
'
}
session_modes() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
print(json.dumps([choice["value"] for choice in json.load(sys.stdin)["status"].get("sessionModes") or []]))
'
}
session_lines() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
value=json.load(sys.stdin)["status"].get("sessionStart")
print(json.dumps(value.get("lines", [])) if isinstance(value, dict) and "text" in value else "pending")
'
}
# ENTRY follows the fixture's contract. Each returned object names this home.
session_answer() { # VERB ENTRY
  python3 - "$session_package/scripts" "$session_home" "$session_account" "$1" "$2" <<'PY'
import json, os, sys
folder, home, account, verb, entry = sys.argv[1:6]
path = os.path.join(folder, "answers.json")
answers = json.load(open(path))
entry = json.loads(entry)
for one in [entry] + list(entry.get("then", {}).values()):
    if "object" in one:
        one["object"] = {"home": home, "harness": "claude", "account": account, **one["object"]}
answers[verb] = entry
with open(path + ".row", "w") as out:
    json.dump(answers, out)
os.replace(path + ".row", path)
PY
}
session_tmux() {
  local listed
  listed="$(env -u TMUX -u TMUX_PANE TMUX_TMPDIR="$rt_dir" tmux list-sessions -F '#{session_name}' 2>/dev/null)" || listed=""
  python3 -c 'import json,sys; print(json.dumps(sys.argv[1].split()))' "$listed"
}
session_set() { # VALUES
  user_config_write python3 - "$session_config" "$1" <<'PY'
import json, sys
from pathlib import Path
path = Path(sys.argv[1]); value = json.loads(path.read_text())
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
for key, setting in json.loads(sys.argv[2]).items():
    if setting is None: row.pop(key, None)
    else: row[key] = setting
print(json.dumps(value))
PY
}
session_shell_start() { # TREE NAME
  row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
  stop_shell || :
  devices_private_shim=""
  start_shell "$1" "$sandbox/jarvis-session-$2.log" bar PATH="$1.commands:$shim:$shell_host_path"
  jarvis_enable
}

jarvis_setup_requirements "$jarvis_fixture_shim"
session_set "$(python3 -c 'import json,sys; print(json.dumps({"brain": sys.argv[1], "home": "~/SmokeJarvis"}))' "$session_brain")"
session_shell_start "$jarvis_fixture_tree" no-package
expect_poll "a folder that is no Jarvis home yet reads as a choice not made, linking its Set up" \
  '["Optional", "Set up the [Home folder](page:vgs.jarvis/Settings/setupHome) first"]' session_row

mkdir -p -- "$session_package/scripts"
cp -- "$source_repo/scripts/fixtures/jarvis/session-package.py" "$session_package/scripts/jarvis-session"
chmod 755 "$session_package/scripts/jarvis-session"
session_answers "stopped never-started" "running existing" "stopping stop-requested"
session_shell_start "$jarvis_fixture_tree" off
expect_poll "with the setting off the row reads not started" "Not started" session_text
expect "with the setting off the page is offered no session choice" '[]' session_modes
expect "with the setting off a shell start asks for no start" '[]' session_calls start

session_fault_target="$("$node_bin" - "$repo" <<'JS'
const repo = process.argv[2];
const { load } = require(repo + "/bin/lib/qml-library.js");
const PageReference = load(repo + "/shell/Commons/PageReference.js");
const gate = load(repo + "/shell/plugins/vgs.jarvis/SetupGate.js", { "qs.Commons 1.0": { PageReference } });
const fault = gate.sessionStart(false, { kind: "blocked", block: "unread" }, "main");
const summary = gate.sessionSummary({ tone: "ok", text: "Ready" }, fault);
const link = PageReference.parse(summary.hint);
console.log(link.page + "/" + link.tab);
JS
)" || session_fault_target=unread
expect "the session fault names the session row on Settings" vgs.jarvis/Settings/sessionStart echo "$session_fault_target"
session_unread_hint="The Jarvis session program did not answer as expected. Try again."
session_revealed() {
  ipc smoke itemValues window vgs.settings PluginPage revealedRow.statusKey | py_reply '
import json,sys
rows=json.load(sys.stdin)
print(json.dumps(rows[0].get("revealedRow.statusKey")) if len(rows) == 1 else "pages=%d" % len(rows))
'
}
session_in_view() { # HINT
  local box view
  box="$(ipc smoke windowGeometry window vgs.settings DisplayedText "$1")" || return 1
  view="$(ipc smoke viewHolding window vgs.settings "$1")" || return 1
  python3 -c '
import json,sys
try: box, view = json.loads(sys.argv[1]), json.loads(sys.argv[2])["box"]
except (ValueError, KeyError, TypeError): print("unread"); sys.exit()
print(str(box[1] >= view[1] and box[1] + box[3] <= view[1] + view[3]).lower())' "$box" "$view"
}
session_answer status '{"exit": 2, "raw": ""}'
expected_errors+=('WARN qml: jarvis-session: status=blocked block=unread cause=jarvis: session-status=exit=2 time=[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$')
expect "the session fault's reference opens the Jarvis page" ok ipc smoke setupNavigation \
  "${session_fault_target%%/*}" "${session_fault_target##*/}"
expect_poll "the reference completes its open" ok ipc smoke setupNavigationReply
expect_poll "the reference opens Jarvis" '"vgs.jarvis"' ipc smoke readInstance window vgs.settings page
expect_poll "a status outside the contract reads its own cause" "$(python3 -c 'import json,sys; print(json.dumps(["Cannot start", sys.argv[1]]))' "$session_unread_hint")" session_row
expect_poll "the reference opens Settings" Settings settings_tab_text
expect_poll "the reference marks the session row" '"sessionStart"' session_revealed
expect_poll "the reference marks the Jarvis in the terminal label" true ipc smoke readMatchingDescendant window vgs.settings StatusLine label "Jarvis in the terminal" referenced
expect_poll "the marked session row lies in view" true session_in_view "$session_unread_hint"
settings_page_close vgs.jarvis
session_answer status '{"exit": 0, "object": {"state": "stopped", "reason": "never-started"}}'
expect "the Jarvis page opens again on Settings" ok ipc shell summon window vgs.settings '{"plugin": "vgs.jarvis", "tab": "Settings"}'
expect_poll "viewed again, the row reads not started" "Not started" session_text
session_label_drawn() { # LABEL
  ipc smoke windowGeometry window vgs.settings DisplayedText "$1" \
    | py_reply 'import sys; print("drawn" if sys.stdin.read().startswith("[") else "absent")'
}
for label in "Home folder" "Jarvis in the terminal"; do
  expect_poll "the Settings tab draws the $label label by its words alone" drawn session_label_drawn "$label"
done

session_safety_choice() {
  ipc smoke invokeInstance window vgs.settings fieldChoice '{"id":"vgs.jarvis","key":"safetyLevel"}' | py_reply '
import json, sys
reply = sys.stdin.read().strip()
if reply in ("absent", "no-select"):
    print(reply)
else:
    choice = json.loads(reply)
    print(json.dumps([[option["value"] for option in choice["model"]], choice["value"], choice["shown"], choice["enabled"]]))
'
}
session_saved_safety() {
  python3 -c 'import json,sys; row=next(r for r in json.load(open(sys.argv[1]))["plugins"] if r["id"] == "vgs.jarvis"); print(row.get("safetyLevel", "absent"))' "$session_config"
}
settings_details
settings_settings
expect "the fixture has no saved Permissions choice" absent session_saved_safety
expect_poll "Permissions offers all three levels and shows Standard by default" \
  '[["cautious", "standard", "trusted"], "standard", "Standard", true]' session_safety_choice
expect "the Settings control chooses Cautious" chosen ipc smoke invokeInstance window vgs.settings chooseField \
  '{"id":"vgs.jarvis","key":"safetyLevel","index":0}'
expect_poll "Settings saves the Cautious value to the user file" cautious session_saved_safety
expect_poll "Permissions shows the saved Cautious choice" \
  '[["cautious", "standard", "trusted"], "cautious", "Cautious", true]' session_safety_choice
settings_page_close vgs.jarvis

session_set '{"startAtBoot": true, "safetyLevel": null}'
expect "the configuration reloads with the setting on" ok ipc shell reloadConfig
expect_poll "turned on in a running shell, the row reads that it starts with the computer" "Starts with the computer" session_text
expect "the page is offered both session choices" '["resume", "new"]' session_modes
expect "turning the setting on asks for no start" '[]' session_calls start

session_answers "running existing" "running existing" "stopping stop-requested"
session_shell_start "$jarvis_fixture_tree" first
expect_poll "a shell start with the setting on asks the package for one boot start" "$(session_start_words resume boot)" session_calls start
expect_poll "the row reads the session the package answers" Running session_text
expect "a session the package names no model or start time for shows neither" '[]' session_lines
session_shell_start "$jarvis_fixture_tree" second
expect_poll "a second shell start asks the package again" "$(session_start_words resume boot boot)" session_calls start
expect_poll "the row reads running after the second start" Running session_text
expect "VGS itself starts no session" '[]' session_tmux

if jarvis_fixture_copy jarvis-session-twice "$jarvis_fixture_tree" "$jarvis_fixture_shim" \
  && python3 -B "$repo/scripts/smoke/mutate.py" jarvis-session-twice "$sandbox"; then
  session_answers "running existing" "running existing" "stopping stop-requested"
  session_shell_start "$sandbox/tree-jarvis-session-twice" twice
  expect_poll "control: a helper that asks twice reads two starts for one shell start" "$(session_start_words resume boot boot)" session_calls start
else
  fail "the duplicate-start control could not prepare its copy"
fi

session_answers "stopped ended" "running new-requested" "stopping stop-requested"
session_set '{"bootSession": "new", "startAtBoot": false}'
session_shell_start "$jarvis_fixture_tree" manual
expect_poll "with the setting off again the shell start only reads" "Not started" session_text
expect "the Start step is taken" ok ipc vgs.jarvis invoke start-session ''
expect_poll "the Start step asks the package for a manual start in the chosen mode" "$(session_start_words new manual)" session_calls start

session_held() {
  ipc smoke itemValues service vgs.jarvis SessionStart sessionHome,unapplied | py_reply '
import json,sys
rows=json.load(sys.stdin)
print(json.dumps([rows[0]["sessionHome"], rows[0]["unapplied"]]) if len(rows) == 1 else "pending")
'
}
session_refuse() { # LABEL
  session_set '{"home": null}'
  expect "$1: the configuration reloads with no home folder" ok ipc shell reloadConfig
}
if jarvis_fixture_copy jarvis-session-follows "$jarvis_fixture_tree" "$jarvis_fixture_shim" \
  && python3 -B "$repo/scripts/smoke/mutate.py" jarvis-session-follows "$sandbox"; then
  session_answers "running existing" "running existing" "stopping stop-requested"
  session_shell_start "$sandbox/tree-jarvis-session-follows" follows
  expect_poll "control: the copy reads the running session" '["~/SmokeJarvis", ""]' session_held
  session_refuse control
  expect_poll "control: a service that follows a refused selection holds the new home" '["", "no-home"]' session_held
  session_set '{"home": "~/SmokeJarvis"}'
else
  fail "the refused-home control could not prepare its copy"
fi

session_model="claude-opus-4-1"
session_since="2026-10-17T18:02:00Z"
session_named="$("${shell_env[@]}" python3 -c 'import datetime,json,sys; at=datetime.datetime.fromisoformat(sys.argv[2].replace("Z", "+00:00")).astimezone(); print(json.dumps(["Model: " + sys.argv[1], "Running since " + at.strftime("%H:%M")]))' "$session_model" "$session_since")" \
  || fail "the shell's local start time is unreadable"
session_live_named() {
  session_answers "running existing" "running existing" "stopping stop-requested"
  session_answer status "$(python3 -c 'import json,sys; print(json.dumps({"exit": 0, "object": {"state": "running", "reason": "existing", "model": sys.argv[1], "since": sys.argv[2]}}))' "$session_model" "$session_since")"
}
session_live_named
session_shell_start "$jarvis_fixture_tree" named
expect_poll "a live session's model and start time show on the row" "$session_named" session_lines
jarvis_fixture_copy jarvis-session-unnamed "$jarvis_fixture_tree" "$jarvis_fixture_shim"
if python3 -B "$repo/scripts/smoke/mutate.py" jarvis-session-unnamed "$sandbox"; then
  session_live_named
  session_shell_start "$sandbox/tree-jarvis-session-unnamed" unnamed
  expect_poll "control: the copy reads the running session" Running session_text
  expect "control: a helper that drops the model and start time shows neither" '[]' session_lines
fi

session_set '{"startAtBoot": true, "bootSession": "new"}'
session_answers "stopped ended" "running new-requested" "stopping stop-requested"
session_answer start '{"exit": 0, "object": {"state": "starting", "reason": "launching"}, "then": {"status": {"exit": 0, "object": {"state": "running", "reason": "new-requested"}}}}'
session_shell_start "$jarvis_fixture_tree" boot-new
expect_poll "with Start a new conversation a shell start asks for one boot start" "$(session_start_words new boot)" session_calls start
expect_poll "the new boot session runs" Running session_text
session_set '{"startAtBoot": false, "bootSession": "new"}'

session_answers "running existing" "running existing" "stopping stop-requested"
session_shell_start "$jarvis_fixture_tree" restart
expect_poll "the restarted shell reads the running session" Running session_text
expect "a shell restart asks for no stop" '[]' session_calls stop
# Account is Jarvis Voice's: a change of it reaches no session. The page's
# opening reads the session after any call the change queued, so its
# status read is the barrier for both negative readings.
session_reads="$(session_count status)"
session_set '{"brain": null}'
expect "the configuration reloads with Account cleared" ok ipc shell reloadConfig
expect "the Jarvis page opens after the Account change" ok ipc shell summon window vgs.settings '{"plugin": "vgs.jarvis", "tab": "Settings"}'
expect_poll "the page's opening reads the session" true session_read_since "$session_reads"
expect "an Account change asks for no stop" '[]' session_calls stop
expect "an Account change asks for no start" '[]' session_calls start
settings_page_close vgs.jarvis
# Stop on the session row: a plain stop in the session's home, which
# records no Off.
expect "the Stop step is taken" ok ipc vgs.jarvis invoke stop-session ''
expect_poll "the Stop step asks the package for a plain stop" \
  "$(python3 -c 'import json,sys; print(json.dumps([["stop", "--home", sys.argv[1]]]))' "$session_home")" session_calls stop
session_answers "running existing" "running existing" "stopping stop-requested"
session_refuse "a refused selection"
expect_poll "a refused home selection leaves the live session's home held" '["~/SmokeJarvis", "no-home"]' session_held
expect "the row still reads the session that runs" Running session_text
expect "a refused selection asks for no stop" '[]' session_calls stop
expect "disabling Jarvis is accepted" ok ipc shell setPluginEnabled vgs.jarvis false
expect_poll "the Jarvis service is gone" absent ipc smoke jarvisProcess
expect "turning Jarvis off leaves the session running: no stop" '[]' session_calls stop

session_set '{"startAtBoot": null, "bootSession": null, "brain": null, "home": null}'
expect "the configuration reloads with the manifest's settings" ok ipc shell reloadConfig
rm -f -- "${session_package:?}/scripts/jarvis-session" "${session_package:?}/scripts/answers.json" "${session_package:?}/scripts/calls.log"
rmdir -- "$session_package/scripts"
[[ $session_account_made == false ]] || rmdir -- "$session_account"

# The real service requests both recordings. The row's private J09 commands
# supply synthetic capture and the brain, and the local speech stand-in
# reports speech on release. The core's own voxtype fixture logs both starts.
session_recording() {
  ipc smoke readInstance service "$1" "$2" | py_reply '
import json,sys
d=json.load(sys.stdin)
print(d["daemon"], d["phase"], d["holder"] or "-")'
}
session_phase() {
  ipc smoke jarvisProcess | py_reply '
import json,sys
d = json.load(sys.stdin)["status"].get("detail") or {}
settings = d.get("state", {}).get("settings", {})
print(d["phase"] if settings.get("holdToTalk") and settings.get("voiceProvider") == "local" else "pending")'
}
session_record_commands() {
  awk '$1 == "record" {
    print $2 ($2 == "start" && /(^| )--no-feedback( |$)/ ? " --no-feedback" : "")
  }' "$sandbox/voxtype-record.log"
}
session_feedback() {
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis/local"
  local account="$sandbox/jarvis-feedback-brain" world="$sandbox/jarvis-world" brain end
  # The first Local reply explains that the microphone closes during replies.
  expected_errors+=('notify: unsent plugin=vgs\.jarvis ')
  jarvis_fixture_dictation on || { fail "the private voxtype stand-in is unavailable"; return; }
  mkdir -- "$account" "$dictation_fixture"
  cp -R -- "$repo/scripts/smoke/fixtures/plugins/acme.dictation/." "$dictation_fixture/"
  mkdir -p -- "$state" "${data%/*}"
  mkdir -- "$data" "$data/venv" "$data/venv/bin"
  cp -- "$source_repo/scripts/fixtures/jarvis-local-speech/standin.py" "$data/venv/bin/python"
  chmod 700 -- "$data/venv/bin/python"
  cp -- "$source_repo/scripts/fixtures/jarvis-claude/claude" "$jarvis_fixture_shim/.jarvis-world-standins/claude"
  brain="$(python3 - "$source_repo" "$state" "$data" "$account" <<'PY'
import hashlib, json, sys
from pathlib import Path
tree, state, data, account = map(Path, sys.argv[1:])
def write(path, value):
    with path.open("x") as out:
        json.dump(value, out)
write(state / "accounts.json", [{"provider": "claude", "directory": str(account), "label": "Fixture"}])
write(account / "script.json", {"tree": str(tree), "turns": [[{"stream": ["Ready."]}]]})
write(state / "local-ready.json", {"tier": "small", "data": str(data.resolve())})
write(data / "scenario.json", {"start": "ready", "utterances": [{"speech": True}],
    "speech": [{"rate": 24000, "samples": 24000}]})
print("cli:" + hashlib.sha256(json.dumps(["claude", str(account)], separators=(",", ":")).encode()).hexdigest()[:32])
PY
)" || return 1
  cp -- "$world/local-mode" "$sandbox/session-local-mode"
  cp -- "$session_config" "$sandbox/session-feedback-config"
  printf 'ready\n' >"$world/local-mode"
  printf 'true\n' >"$sandbox/voxtype-feedback-enabled"
  printf '%s' 'Local test' >"$sandbox/voxtype-words"
  : >"$sandbox/voxtype-cues.log"
  : >"$sandbox/voxtype-record.log"
  session_set "{\"brain\":\"$brain\",\"holdToTalk\":true,\"voiceProvider\":\"local\",\"speaker\":\"fixture.speaker\"}"
  expect "the Local voice settings reach the fixture shell" ok ipc shell reloadConfig
  rescan "scan the private voxtype and dictation fixture"
  jarvis_enable
  expect_poll "Jarvis can take a Local request" idle session_phase
  expect "the stand-in reports voxtype 2.0.0" 'voxtype 2.0.0' "$jarvis_fixture_shim/voxtype" --version
  expect "voxtype feedback is on" true "$jarvis_fixture_shim/voxtype" config get audio.feedback.enabled
  for end in talk-up talk-cancel; do
    expect "$end: Talk starts the Local request" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
    expect_poll "$end: Jarvis owns the recording" "ready recording vgs.jarvis" session_recording vgs.jarvis dictationState
    expect_poll "$end: capture is open" listening session_phase
    expect "$end: the hold ends" "" ipc smoke invokeInstance service vgs.jarvis intent "$end"
    if [[ $end == talk-up ]]; then
      expect_poll "the speech stand-in receives the reply" 1 log_lines '"speak": .*"text": "Ready[.]"' "$data/log.jsonl"
    fi
    expect_poll "$end: capture ends" idle session_phase
    expect_poll "$end: the daemon is idle" "ready idle -" session_recording vgs.jarvis dictationState
  done
  expect "both Jarvis starts suppress feedback" $'start --no-feedback\nstop\nstart --no-feedback\ncancel' session_record_commands
  expect "neither Jarvis recording plays a cue" "" cat "$sandbox/voxtype-cues.log"
  expect "the dictation fixture joins the same daemon" ok ipc shell setPluginEnabled acme.dictation true
  expect_poll "both holders share the running daemon" "ready running vgs.jarvis,acme.dictation" dictation_lent
  expect "plain dictation starts" ok ipc acme.dictation invoke start type
  expect_poll "plain dictation owns the recording" "ready recording acme.dictation" session_recording acme.dictation state
  expect "plain dictation stops" ok ipc acme.dictation invoke stop ""
  expect_poll "plain dictation plays start and stop" $'start\nstop\ncomplete' cat "$sandbox/voxtype-cues.log"
  expect_poll "plain dictation returns to idle" "ready idle -" session_recording acme.dictation state
  expect "plain dictation keeps feedback" $'start --no-feedback\nstop\nstart --no-feedback\ncancel\nstart\nstop' session_record_commands
  expect "the dictation fixture releases its hold" ok ipc shell setPluginEnabled acme.dictation false
  jarvis_disable
  expect_poll "the last release ends the stand-in" "absent none -" dictation_lent
  jarvis_fixture_dictation off
  cp -- "$sandbox/session-local-mode" "$world/local-mode"
  user_config_restore "$sandbox/session-feedback-config"
  expect "the pre-capture configuration reaches the shell" ok ipc shell reloadConfig
  rm -f -- "${state:?}/accounts.json" "$state/local-ready.json" "$state/local-setup.lock"
  rm -rf -- "${data:?}"
  rm -f -- "${sandbox:?}/voxtype-feedback-enabled" "$sandbox/voxtype-words" "$sandbox/voxtype-record.log" \
    "$sandbox/voxtype-cues.log" "$sandbox/voxtype-daemon.log" "$sandbox/voxtype-wtype.log"
  rm -rf -- "${dictation_fixture:?}"
}
session_feedback
jarvis_restore_requirements "$jarvis_fixture_shim"
row_log_read "$smoke_row_name: fixture shell log" "$instance_log"
stop_shell
devices_private_shim=""
start_shell "$repo" "$smoke_log_dir/jarvis-session-stock.log"
