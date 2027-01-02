#!/usr/bin/env bash
# Run one real Jarvis turn in the nested sandbox and write one record of it.
#
# Usage: scripts/jarvis-selftest.sh --cold N [--out FILE]
#        scripts/jarvis-selftest.sh --suite NAME|all|repairs|repairs-screen --brain ID
#                                   [--voice local|realtime|gemini|elevenlabs]
#                                   [--voices DIR]
#                                   [--home PATH] [--model NAME] [--out DIR]
#        scripts/jarvis-selftest.sh --skydive INPUT --brain ID --out DIR [--case NAME ...]
#        scripts/jarvis-selftest.sh --talk N --out DIR [--part press]
#                                   [--voice local|realtime|gemini|elevenlabs]
#        scripts/jarvis-selftest.sh (--wav FILE | --tts TEXT | --type TEXT)
#                                   --brain ID [--home PATH] [--model NAME]
#                                   [--voice local|realtime|gemini|elevenlabs]
#                                   [--confirm key|none] [--cloned-voice]
#                                   [--satellite] [--out FILE]
#
# The sandbox is the smoke's own (scripts/smoke/harness.sh), with the
# checkout's Jarvis plugin put back over the harness's instrumented copy, so
# the daemon, its engine, its speech sidecar and its audio children are the
# shipped ones and run as in a session.
# The rules this run keeps are docs/architecture/validation.md § Jarvis
# self-test.
#
# The input is one of:
#   --wav FILE   a recorded 16-bit PCM WAV, played into the sandbox PipeWire's voice
#                feed (scripts/smoke/devices.sh), whose source side is the
#                microphone Jarvis records with its own pw-record. The feed
#                starts only once the bar widget reads the microphone open
#                and a capture stream reads that source.
#   --tts TEXT   the same, over a WAV spoken from TEXT by the text-to-speech
#                voice the prepared setup's tier loads, piper or kokoro.
#   --type TEXT  the line sent through the plugin's `say` IPC handler.
# A voice input opens a conversation through Talk. The engine commits each
# turn when its end-of-speech judge answers.
#
# --brain ID is an account id the Jarvis AI model list offers. A sign-in
# account's own directory variable is the one value of the caller's
# environment that enters the sandbox.
# Copilot also receives a filtered session bus for its native keyring read.
# The filter refuses unlocks and writes. No token enters a file or log.
# A sign-in brain uses its installed program, resolved by mise when
# installed, otherwise by the caller's command lookup, which the sandbox
# shell finds under its command name in the harness's command shim.
# A failed lookup ends the run before the sandbox starts.
# --model NAME sets the sandbox's model before the turn. A local server
# brain requires it: the account reader offers no local-server model list.
# --voice realtime listens and speaks through OpenAI's Realtime session with
# the caller's one saved OpenAI key, the key the plugin's Accounts page
# chooses by itself; --voice gemini does the same through Google's Gemini
# Live session with the caller's one saved Gemini key. local, the default,
# is the prepared local voice below plus the sandbox's own voxtype config.
# --voice elevenlabs hears through that same local voice and speaks the
# reply through ElevenLabs with the caller's one saved ElevenLabs key.
# A saved key, the brain's or the cloud voice's, is read under the
# owner's exception in docs/architecture/validation.md § Jarvis self-test.
# Its reference, which holds no secret, is saved in the sandbox by the
# plugin's own writer. Jarvis's own `secret-tool lookup` of it goes to the
# caller's session bus through a filter, an xdg-dbus-proxy that passes the
# calls a lookup of an unlocked key makes to org.freedesktop.secrets and
# nothing else: no other bus name and no unlock, so a locked keyring fails
# the lookup and shows no prompt. Before Jarvis starts, the run reads
# through that filter whether each key is there and unlocked.
# --home PATH copies that folder into the sandbox's HOME and names the copy
# as the Jarvis home folder; the folder itself is read twice, for its
# checksums before and after, and never written. Where the copy holds
# kendex's orch skill, the run registers a stand-in Jarvis session as the
# controller of the copy's fleet state with the copy's own orch-runtime, so
# the send Jarvis makes with the copy's mail tool lands. The run reads the copy's Jarvis session mailbox as
# the Jarvis session does, with the checkout's lane-mail: once before Jarvis
# starts, which makes the mailbox where the folder has none and marks the
# rows it holds as read, and once after the turn, for the rows the turn added.
# --satellite, which needs --home, runs the turn on a satellite: the copy
# stands as the main, and Jarvis's home is a git clone of it, as a second
# computer's home is, so no untracked file of the copy, its private env
# file among them, reaches it. Main Jarvis host names the copy on
# vgs-selftest-main.invalid, and an ssh stand-in first on the shell's PATH
# is the one hop stood in: it refuses any argv but the package's
# `-o BatchMode=yes -o ConnectTimeout=10 vgs-selftest-main.invalid CMD`,
# logs each argv, and runs CMD with bash in HOME, stdin passed through, so
# the package's own reads and sends reach the copy's mailbox. The input
# waits for the main's reading to name a satellite. A home whose tracked
# settings put JARVIS_LOG_DIR outside the sandbox is refused. A case asks
# for it with "satellite": true; a suite without --home does not run it.
# --skydive runs the real screen tasks in one nested desktop with the
# prepared local voice and a signed-in brain. INPUT is a read-only directory
# with programs/ (the three pinned clients) and sign-in/auth.json (the
# Codex sign-in the screen client reads in place). It needs PyQt6.
# Use a fresh absolute DIR under the worktree's tmp/. DIR/results.jsonl
# holds each turn's checks, released report, application events and timing.
# A turn needs one screen.task and permits additional read-only tools.
# For Claude, toolPrefixes records each tool block's gapMs since the last
# ordinary text (null if absent). A released prefix (late=true) fails the turn.
# The summary lists each turn's checks or the cause it could not be judged.
# Read each spoken answer against its report and events for the final verdict.
# Each --case selects a scenario, including repeats. Without it the set runs once,
# with three turns each for slow, popup and correction. See skydive.py for names.
# --part press runs only the presses that close the call.
# --talk N holds whole conversations N times with the made voice, in one
# world with no network: several requests in a call opened by one press,
# stops to think, sentences that sound unfinished, a second voice that never
# stops, words over an answer, and a press that closes the call in each
# state. The AI model, OpenAI Realtime, Gemini Live and ElevenLabs are
# loopback stand-ins with fixed times of their own (talk-server.js), so a
# run costs nothing and firstSoundMs, from the last word to the first sound,
# measures Jarvis. The local voice and the words it hears are the real ones.
# A cloud voice's words come from the plan, not from recognition. DIR must
# be new, under the worktree's tmp/. DIR/results.jsonl holds one row a turn.
# --confirm key confirms each request Jarvis shows as its Confirm key does,
# with one press a request, made once Session's draw guard has passed;
# none, the default, answers none, so a request ends on Jarvis's own bound.
# --cloned-voice turns on the local voice's Cloned voice setting. The
# prepared setup then also holds a cloned voice setup-local made beside its
# graphics card tier: the clone folder below its data root, and its
# clone-ready.json and voice-reference.wav beside its ready marker, which
# the run copies into the sandbox's state as this user's 0600 files. It
# needs the local voice and a single turn; a case asks for it with
# "clonedVoice": true.
# --suite NAME runs one case from scripts/jarvis-selftest-cases/. --suite all
# runs every case, sorted by name. --voices DIR lets a suite use DIR/<case>.wav
# for a case input, without changing tracked cases. A suite writes records
# under OUT when --out names a directory, otherwise under
# tmp/selftest-records/suite-<UTC>.
# --suite repairs runs screen, card and fault in separate worlds with --tts,
# the local voice and one signed-in Claude Code account. --suite repairs-screen
# runs the screen case alone for the old reader control. Screen uses
# claude-opus-5-5 at low effort. Card and fault use claude-haiku-4-5.
# The screen case measures the real program's stdout in the shim, with
# selftest=screen-line-too-short if no line passes the former 1 MiB limit.
# Use a new output directory. Each case writes one PNG and one JSON record.
# The fault world removes its virtual microphone during the question and
# uses the harness terminal stand-in for Run.
# The repair records keep input, heard, sentences, phases, audio, end and
# passed. The field repair.passed judges the test, including the expected
# failed turn in the fault case.
# --out FILE is the record for a single turn; the default is a new file under
# tmp/selftest-records/.
#
# The local voice and the --tts speaker run from prepared inputs: JARVIS_LOCAL_MODELS and
# JARVIS_LOCAL_PYTHON name the models and the interpreter of one setup the
# plugin's own setup-local made under a scratch HOME,
# <HOME>/.local/share/vgshell/jarvis/local/models and
# .../local/venv/bin/python, and the run reads that setup's ready marker,
# <HOME>/.local/state/vgshell/jarvis/local-ready.json. With --voice local,
# VOXTYPE_MODELS names the caller's voxtype model directory. The run writes
# the sandbox HOME's voxtype config from config/voxtype/config.toml, keeps
# its named model and links only that prepared model into the sandbox's
# normal inventory. The world mounts the prepared directory read-only.
# Use voxtype 2.0.0 or newer. The sandbox config selects CPU inference.
#
# With --cold N, the record is one JSON object: `kind: "cold-starts"`,
# `starts` and `cpuPressure`. Each start disables and enables Jarvis and
# records each status change as {ms, lifetime, daemon, setup, cause}, then
# ends at ready, setting or problem.
#
# Otherwise the record is one JSON object: `input` {kind, value}, `brain`, `home`,
# `voice`, `holdToTalk`, `confirm`, `heard` (the text Session committed as the user turn),
# `sentences` (each sentence released to speech as {ms, text}; with a duplex
# voice, realtime or gemini, whose transcript of its own speech arrives in fragments, each
# assistant caption segment whole as {ms of its first words, text}), `raw`
# (each brain turn's text as the brain wrote it, before Jarvis chose what to
# speak, from the trace the daemon writes for a test run alone), `tools`
# (each audit record of a tool call as {tool, decision, confirmed, outcome},
# names only), `dictation` (daemon changes as {ms, daemon, child},
# recording changes as {ms, phase}, and unread, the count of failed lending
# record reads during the voice window),
# `sidecar` ({reference}: whether the running local speech sidecar was
# handed the cloned voice's recording, read from its argv, null for none),
# `satellite` (with --satellite, null without: `ssh`, each argv the
# stand-in logged; `outbox`, the requests of the package's `status --main`;
# `memory`, the clone's memory/ checksum before and after the turn, or
# absent; `forwarded`, the delivered keys a mailbox row holds as its
# delivery_id), `mailbox` (with --home, each row the Jarvis session's read of
# its mailbox hands over after the turn, as lane-mail prints it; null
# without), `widget` (each bar widget state as {ms, state}), `phases` (each
# Session phase as {ms, phase}), `audio`
# {speechEndMs, firstMs, longestGapMs, sounds}, `end` {kind, phase, fault}
# and `passed`. A suite comparison adds `case.source`: `case` for the tracked
# input or `local` for --voices. Every ms counts from the input's start on the shell's own
# clock, using input_started_ms and now_ms; firstMs and longestGapMs are relative to speech end.
# `end.kind` is completed, fault, gate-down or timeout; `passed`
# is true only for a completed turn with a heard text, in
# a run whose --home folder, when named, reads as before, that reached no
# authentication stand-in and failed no sandbox check; with --satellite,
# only where a completed fleet.forward with a purpose is forwarded, and no
# memory.propose or memory.replace row or changed memory/ shows a write on
# the satellite.
#
# The last line is `selftest=<key>`: `selftest=<end.kind> record=<file>`
# after a turn, else the reason no turn ran. Exit 0 for a passed record, 1
# for any other record or a failed step, 2 for a refused argument, and 77
# when the run could not run, which is never a pass. In suite mode the last
# line is `selftest=suite ...`, exit 0 means every run case matched, exit 1
# means a case differed or failed, and exit 77 means at least one case could
# not run and none differed:
#   selftest=keyring-no-key            no key is stored: `key=unsaved` where
#                                      no key of the cloud voice's provider
#                                      is saved, `key=absent` where the keyring
#                                      holds no item for a saved one
#   selftest=keyring-locked            the keyring holds the key locked
#   selftest=keyring-unavailable       no session bus, no keyring on it, or a
#                                      program the read needs, `missing=`
#   selftest=local-inputs-unavailable  no prepared local voice
#   selftest=input-missing             a prepared input is absent, `name=`
#   selftest=account-judge-unavailable no node to run the plugin's judge
#   selftest=devices-unavailable       the device fakes' prerequisites
# or the harness's own `qml-smoke: status=not-measured` line.
# The turn's bound, 300 s, bounds a missing observation; it is no latency
# budget.
set -euo pipefail

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"

# selftest_accounts TREE BRAIN VOICE: two lines from TREE's own account
# judge over the caller's folders and saved references, with no vendor
# command and no keyring call. The first is the account BRAIN names:
# `cli<TAB>VARIABLE<TAB>DIRECTORY<TAB>PROVIDER` for a sign-in, VARIABLE its harness's
# directory variable; `keyring<TAB>REFERENCE` for a saved key, REFERENCE its
# reference as JSON, which holds no secret; `local` for a model server on
# this computer; `unknown`. The second is the key of the voice VOICE: `local`
# for the local voice, else `keyring<TAB>ID<TAB>REFERENCE` for the one saved
# key of its provider, OpenAI for realtime, Gemini for gemini and ElevenLabs
# for elevenlabs, `none` with no such key and `several` with more than one.
selftest_accounts() { # TREE BRAIN VOICE
  local name words=()
  for name in HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME CLAUDE_CONFIG_DIR CODEX_HOME COPILOT_HOME PI_CODING_AGENT_DIR; do
    [[ -z ${!name:-} ]] || words+=("$name=${!name}")
  done
  env -i PATH="$PATH" "${words[@]}" "$selftest_node" - "$@" <<'JS'
    const path = require("node:path");
    const [tree, id, voice] = process.argv.slice(2);
    const Core = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Core.js"));
    Core.use(tree);
    const { Accounts } = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Accounts.js"));
    const state = path.join(process.env.XDG_STATE_HOME || path.join(process.env.HOME, ".local/state"), "vgshell/jarvis");
    const judge = new Accounts(state, process.env);
    const line = (...words) => console.log(words.join("\t"));
    const found = judge.resolve(id);
    if (found === null) line("unknown");
    else if (found.source.kind === "cli") line("cli", Core.accounts().harness(found.provider).variable, found.source.directory, found.provider);
    else if (found.source.kind === "keyring") line("keyring", JSON.stringify(found.source.reference));
    else line(found.source.kind);
    const provider = { gemini: "gemini", elevenlabs: "elevenlabs" }[voice] ?? "openai";
    const keys = voice === "local" ? [] : judge.keyringRows().filter(key => key.row.id === provider);
    if (voice === "local") line("local");
    else if (keys.length !== 1) line(keys.length === 0 ? "none" : "several");
    else line("keyring", judge.account(keys[0].row, keys[0].label, { kind: "found" }, keys[0].source).id, JSON.stringify(keys[0].source.reference));
JS
}

# selftest_key_presence TREE BUS REFERENCE: whether the keyring on the bus
# BUS holds the key REFERENCE names, as TREE's own key judge reads it with
# no unlock: present, locked, absent or unavailable.
selftest_key_presence() { # TREE BUS REFERENCE
  env -i PATH="$PATH" DBUS_SESSION_BUS_ADDRESS="$2" "$selftest_node" - "$1" "$3" <<'JS'
    const path = require("node:path");
    const [tree, reference] = process.argv.slice(2);
    const { Secrets } = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Secrets.js"));
    console.log(new Secrets(tree, process.env).presence(JSON.parse(reference)).value);
JS
}

# selftest_keys_save TREE STATE REFERENCE...: each REFERENCE saved under the
# Jarvis state folder STATE by TREE's own writer, and printed as the words
# Jarvis's `secret-tool lookup` of it carries, joined by the unit separator,
# a character no word of a reference holds.
selftest_keys_save() { # TREE STATE REFERENCE...
  env -i PATH="$PATH" "$selftest_node" - "$@" <<'JS'
    const path = require("node:path");
    const [tree, state, ...references] = process.argv.slice(2);
    const { Secrets } = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Secrets.js"));
    const secrets = new Secrets(state, process.env);
    for (const reference of references) console.log(secrets.attributes(secrets.remember(JSON.parse(reference))).join("\x1f"));
JS
}

# selftest_sidecar STATE: the running local speech sidecar of the state
# root STATE, read from its argv, as {"reference": whether LocalSpeech.js
# handed it the cloned voice's recording}, null for no such sidecar.
selftest_sidecar() { # STATE
  python3 - "$1" <<'PY'
import json, os, sys
state = os.path.realpath(sys.argv[1])
found = None
for pid in filter(str.isdigit, os.listdir("/proc")):
    try:
        argv = open(f"/proc/{pid}/cmdline", "rb").read().decode(errors="replace").split("\0")
    except OSError:
        continue
    at = argv.index("--state") if "--state" in argv else -1
    if any(word.endswith("/local-speech.py") for word in argv) and 0 <= at < len(argv) - 1 \
            and os.path.realpath(argv[at + 1]) == state:
        found = "--reference" in argv
print(json.dumps({"reference": found}))
PY
}

# selftest_local_inputs: the prepared local voice the header names, as its
# data root and its ready marker, one a line. Returns 1 when a variable is
# unset or a part is absent.
selftest_local_inputs() {
  local models="${JARVIS_LOCAL_MODELS:-}" python="${JARVIS_LOCAL_PYTHON:-}" root marker
  [[ -n $models && -n $python && -d $models && -x $python ]] || return 1
  root="$(cd -- "$models/.." && pwd -P)" || return 1
  [[ $models -ef $root/models && $python -ef $root/venv/bin/python ]] || return 1
  marker="$root/../../../../state/vgshell/jarvis/local-ready.json"
  [[ -f $marker ]] || return 1
  printf '%s\n%s\n' "$root" "$(readlink -f -- "$marker")"
}

# selftest_voxtype_config SOURCE MODELS BLOOP DEST: reads SOURCE's engine
# and model once, checks that MODELS holds the model, and, when DEST is not
# empty, writes DEST with the named model and the feedback token replaced
# by BLOOP. SANDBOX_HOME receives only that model in its normal inventory.
selftest_voxtype_config() { # SOURCE MODELS BLOOP DEST [SANDBOX_HOME]
  python3 - "$@" <<'PY'
import json, os, stat, sys, tomllib
source, models, bloop, dest, *sandbox_home = sys.argv[1:]
text = open(source, "rb").read()
body = text.decode()
config = tomllib.loads(body)
engine = config.get("engine")
if not isinstance(engine, str) or not engine:
    raise SystemExit(4)
model_name = (config.get(engine) or {}).get("model")
if not isinstance(model_name, str) or not model_name:
    raise SystemExit(4)
if not model_name.endswith(".gguf") or os.path.basename(model_name) != model_name:
    raise SystemExit(4)
model_path = os.path.join(models, model_name)
# A source link could point outside the read-only input and its checksum.
if not os.path.isfile(model_path) or os.path.islink(model_path) or not os.access(model_path, os.R_OK):
    raise SystemExit(3)
if dest == "":
    print(model_path)
    raise SystemExit(0)
token = '"__VGS_DICTATION_BLOOP_THEME__"'
if body.count(token) != 1:
    raise SystemExit(4)
rendered = body.replace(token, json.dumps(bloop))
# Voxtype 2.0.0 src/transcribe/native.rs device_choice gives this setting
# precedence over the engine's gguf_backend, even on a host with a GPU.
rendered += '\n[inference]\ndevice = "cpu"\n'
tomllib.loads(rendered)
inventory = sandbox_home[0]
# The harness owns this home. Existing foreign entries, including links
# at any inventory parent, refuse instead of redirecting a write.
for part in (".local", "share", "voxtype", "models"):
    inventory = os.path.join(inventory, part)
    try:
        os.mkdir(inventory)
    except FileExistsError:
        if not stat.S_ISDIR(os.lstat(inventory).st_mode):
            raise SystemExit(4)
os.symlink(model_path, os.path.join(inventory, model_name))
os.makedirs(os.path.dirname(dest), exist_ok=True)
with open(dest + ".next", "w") as out:
    out.write(rendered)
os.replace(dest + ".next", dest)
print(model_path)
PY
}

# selftest_voxtype_prepare SOURCE_REPO MODELS BINARY: the sandbox HOME's
# voxtype config and the sandbox shell's voxtype command.
selftest_voxtype_prepare() {
  local source_repo="$1" models="$2" binary="$3"
  selftest_voxtype_config "$source_repo/config/voxtype/config.toml" "$models" \
    "$source_repo/config/voxtype/sounds/bloop" "$home/.config/voxtype/config.toml" "$home" >/dev/null || stopped voxtype-config-unread
  # Keep the daemon pid as the real voxtype process.
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$binary" >"$shim/voxtype.next"
  chmod 755 "$shim/voxtype.next"
  mv -T -- "$shim/voxtype.next" "$shim/voxtype"
}

# selftest_tts_voice PLUGIN MARKER: the id of the text-to-speech artifact
# Jarvis's local voice loads for the tier the ready marker MARKER names,
# chosen by PLUGIN's own setup and sidecar, as the sidecar chooses it.
selftest_tts_voice() { # PLUGIN MARKER
  env -i PATH="$PATH" LC_ALL=C.UTF-8 python3 -B -I - "$1" "$2" <<'PY'
import importlib.machinery, importlib.util, json, sys
from pathlib import Path
plugin, marker = Path(sys.argv[1]), sys.argv[2]
def module(name, path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    value = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(value)
    return value
setup = module("jarvis_setup", plugin / "setup-local")
speech = module("jarvis_local_speech", plugin / "backend/local-speech.py")
tier = json.load(open(marker))["tier"]
artifacts, _ = setup.selected(setup.measurement().manifest(plugin / "artifacts.json"), tier)
print(speech.roles(artifacts, tier)["tts"]["id"])
PY
}

# selftest_speak PLUGIN ROOT VOICE TEXT OUT: TEXT spoken into the WAV OUT by
# the artifact VOICE, loaded by PLUGIN's own artifact judge from the
# prepared setup ROOT, in a network namespace as the plugin's sidecar runs,
# with OUT's directory as its HOME. Exit 77 when ROOT holds no such voice.
selftest_speak() { # PLUGIN ROOT VOICE TEXT OUT
  env -i PATH="$PATH" HOME="$(dirname -- "$5")" LC_ALL=C.UTF-8 unshare --map-current-user --net -- \
    "$2/venv/bin/python" -I - "$1" "$2/models" "$3" "$4" "$5" <<'PY'
import importlib.machinery, importlib.util, sys, wave
from pathlib import Path
plugin, models, voice_id, text, out = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
loader = importlib.machinery.SourceFileLoader("jarvis_measure", str(plugin / "measure-local"))
judge = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
loader.exec_module(judge)
voice = next(a for a in judge.manifest(plugin / "artifacts.json")["artifacts"] if a["id"] == voice_id)
if not (models / voice["directory"]).is_dir():
    sys.exit(77)
import numpy as np
import sherpa_onnx as sherpa
audio = judge.load(voice, models, "cpu", np, sherpa).generate(text, sid=0, speed=1)
samples = np.clip(np.asarray(audio.samples), -1, 1)
with wave.open(out, "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(audio.sample_rate)
    file.writeframes((samples * 32767).astype("<i2").tobytes())
PY
}

# selftest_tree_sum DIR: one checksum over every entry under DIR, its type,
# its link target and each regular file's bytes, so a file added, removed or
# changed under DIR changes it.
selftest_tree_sum() { # DIR
  (cd -- "$1" && find . -printf '%y %p %l\n' -type f -exec sha256sum -- {} + | LC_ALL=C sort | sha256sum | cut -d' ' -f1)
}

# selftest_home_copy SOURCE DEST: DEST made as a copy of the folder SOURCE
# that shares no file with it, links kept as links.
selftest_home_copy() { # SOURCE DEST
  cp -a -- "$1" "$2"
}

# selftest_overseer HOME SANDBOX_HOME: where the Jarvis home folder HOME
# holds kendex's orch skill, a controller in HOME's fleet state, registered
# by HOME's own `orch-runtime register --fleet`. lane-mail's send asks
# agent-runtime's controller status for that record before it appends and
# refuses as overseer-absent without one; no flag or root form skips the
# read. Register reads the harness off the tmux pane it runs in, so a
# stand-in runs it in a tmux server of the run's own, never the caller's:
# the stand-in is named by its absolute path in
# AGENT_RUNTIME_HARNESS_BINARIES, and its basename is no harness's, so
# nothing else reads it as one. The stand-in is a script whose interpreter
# its `#!` line names directly, since the process name agent-runtime reads
# is then the script's basename; through `env` it would be the
# interpreter's. The server ends with the stand-in once the record stands:
# the send needs the record, not a live session. A controller copied from
# the folder is cleared first, so the adoption never reads the server it
# names.
# Every runtime call carries PATH and SANDBOX_HOME as HOME, as Jarvis's own
# send does (ComputerHelp.js MAIL_ENVIRONMENT), plus
# AGENT_RUNTIME_ACCOUNT_STATE_DIR: the account seat the adoption records
# goes to a state folder under SANDBOX_HOME, named outright so no settings
# file of the copy moves it. The tmux call also carries SHELL and the
# stand-in's AGENT_RUNTIME_HARNESS_BINARIES. The binaries HOME's setup
# built, or found built, in the caller's cache are copied into
# SANDBOX_HOME's cache. A fleet state outside HOME is refused before any
# write, so no write reaches the folder the copy was made from.
selftest_overseer() { # HOME SANDBOX_HOME
  local orch="$1/.agents/skills/orch/scripts" real built binary cache file dir harness status
  local runtime=(env -i PATH="$PATH" HOME="$2" AGENT_RUNTIME_ACCOUNT_STATE_DIR="$2/.local/state/kendex/agent-runtime/accounts")
  [[ -x $orch/orch-runtime ]] || return 0
  real="$(cd -- "$1" && pwd -P)" || return 1
  built="$(cd -- "$1" && "$BASH" "$orch/setup" 2>&1)" || { printf '%s\n' "$built" >&2; return 1; }
  cache="$(env -i HOME="$2" "$BASH" -c '. "$1" && agent_runtime_cache' _ "$1/.agents/skills/agent-runtime/scripts/lib/key.sh")" || return 1
  install -d -m 700 -- "$cache/bin" || return 1
  while IFS= read -r binary; do
    cp -- "$binary" "$cache/bin/" || return 1
  done < <(sed -n 's/^[a-z-]*-setup: key=[0-9a-f]* binary=//p' <<<"$built")
  file="$(cd -- "$1" && "${runtime[@]}" "$orch/orch-runtime" state path --fleet |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["path"])')" || return 1
  [[ $file == "$1"/* || $file == "$real"/* ]] || { printf 'selftest: the fleet state lies outside the home copy: %s\n' "$file" >&2; return 1; }
  [[ ! -e $file ]] || (cd -- "$1" && "${runtime[@]}" "$orch/orch-runtime" state set --fleet /controller null >/dev/null) || return 1
  # tmux's socket path is bounded at about 100 bytes, so its folder is a
  # short one of its own under /tmp.
  dir="$(mktemp -d /tmp/vgs-selftest.XXXXXX)" || return 1
  harness="$dir/vgs-selftest-harness"
  printf '#!%s\ncd -- %q && %q register --fleet >%q 2>&1\necho $? >%q\n' \
    "$BASH" "$1" "$orch/orch-runtime" "$dir/register.out" "$dir/register.status" >"$harness" && chmod +x -- "$harness" &&
    "${runtime[@]}" SHELL="$BASH" AGENT_RUNTIME_HARNESS_BINARIES="claude=$harness" \
      tmux -S "$dir/tmux" -f /dev/null new-session -d -x 80 -y 24 "$harness" || { rm -rf -- "${dir:?}"; return 1; }
  # A recovery bound for a registration that hangs, not a measured latency.
  if selftest_wait 30 registered eval '[[ -s $dir/register.status ]] && echo registered'; then
    status="$(<"$dir/register.status")"
  else
    status=timeout
  fi
  tmux -S "$dir/tmux" kill-server 2>/dev/null || true
  [[ $status == 0 ]] || printf 'selftest: register=%s %s\n' "$status" "$(cat -- "$dir/register.out" 2>/dev/null)" >&2
  rm -rf -- "${dir:?}"
  [[ $status == 0 ]]
}

# selftest_mailbox TREE HOME: the Jarvis session's read of its mailbox in the
# Jarvis home folder HOME, by TREE's own lane-mail, the reader the Jarvis
# session runs: each row no read handed over before, one JSON object a line.
# The read moves the mailbox's cursor, and a first read makes the mailbox.
selftest_mailbox() { # TREE HOME
  env -i PATH="$PATH" "$BASH" "$1/.agents/skills/mailbox/scripts/lane-mail" inbox --item overseer --root "$2"
}

# selftest_log_dir HOME SANDBOX_HOME: the JARVIS_LOG_DIR the package's own
# settings reader gives the Jarvis home HOME under SANDBOX_HOME, where a
# delivered forward writes its event.
selftest_log_dir() { # HOME SANDBOX_HOME
  env -i PATH="$PATH" HOME="$2" XDG_STATE_HOME="$2/.local/state" "$BASH" "$1/.agents/skills/jarvis/scripts/lib/jarvis-env.sh" config "$1" |
    HOME="$2" python3 -c 'import json,os,sys; print(os.path.expanduser(json.load(sys.stdin)["JARVIS_LOG_DIR"]))'
}

# selftest_memory_sum HOME: selftest_tree_sum of HOME's memory/, `absent`
# where it has none.
selftest_memory_sum() { # HOME
  if [[ -e $1/memory ]]; then selftest_tree_sum "$1/memory"; else echo absent; fi
}

# selftest_satellite HOME SSH_LOG MEMORY_BEFORE SANDBOX_HOME: the record's
# `satellite` object but `forwarded`, from the stand-in's log, the requests
# HOME's own `jarvis-session status --main` lists, which makes no ssh call,
# under the sandbox's HOME and state as the daemon's call of it runs, and
# HOME's memory/ now.
selftest_satellite() { # HOME SSH_LOG MEMORY_BEFORE SANDBOX_HOME
  local status after
  status="$(env -i PATH="$PATH" HOME="$4" XDG_STATE_HOME="$4/.local/state" "$BASH" "$1/.agents/skills/jarvis/scripts/jarvis-session" status --main --home "$1")" || return 1
  after="$(selftest_memory_sum "$1")" || return 1
  python3 - "$2" "$status" "$3" "$after" <<'PY'
import json, os, sys
log, status, before, after = sys.argv[1:]
ssh = [json.loads(line) for line in open(log)] if os.path.exists(log) else []
print(json.dumps({"ssh": ssh, "outbox": json.loads(status)["requests"], "memory": {"before": before, "after": after}}, separators=(",", ":")))
PY
}

# selftest_daemon WANT_JSON: `applied` once the Jarvis service on stdin, the
# probe's jarvisProcess reply, is ready and its Session holds every setting
# of WANT_JSON; else the first thing still missing: the probe's own word,
# `daemon=<lifetime>`, `detail=none` or `setting=<key>`.
selftest_daemon() { # WANT_JSON
  py_reply '
import json, sys
service, want = json.load(sys.stdin), json.loads(sys.argv[1])
detail = service["status"].get("detail")
held = detail["state"]["settings"] if detail else {}
missing = [key for key in want if held.get(key) != want[key]]
print("daemon=" + service["lifetime"]["kind"] if service["lifetime"]["kind"] != "ready" else "detail=none" if not detail else "setting=" + missing[0] if missing else "applied")
' "$1"
}

# selftest_last KIND: the last value of KIND, widget or phase, in the
# probe's trace on stdin, `none` before the first.
selftest_last() { # KIND
  py_reply '
import json, sys
values = [e["value"] for e in json.load(sys.stdin) if e["kind"] == sys.argv[1]]
print(values[-1] if values else "none")
' "$1"
}

# selftest_gate_context: two lines from a jarvisProcess reply on stdin. The
# first is `gate=<kind>` for stop keys. The second is a diagnostic line with
# setup, voice, daemon, gate and the daemon's typed setup causes as compact
# JSON. SETUP_ANSWER is Service.setupAnswer, read before teardown.
selftest_gate_context() { # SETUP_ANSWER_JSON
  py_reply '
import json, sys
def compact(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"))
try:
    answer = json.loads(sys.argv[1])
except (ValueError, IndexError):
    answer = None
causes = answer.get("causes") if isinstance(answer, dict) and answer.get("kind") == "answered" else None
try:
    service = json.load(sys.stdin)
    values = service.get("status") or {}
    detail = values.get("detail") or {}
    state = detail.get("state") or {}
    gate = state.get("gate") or {"kind": "none"}
    gate_word = gate.get("kind", "none") if isinstance(gate, dict) else "none"
    print("gate=" + str(gate_word))
    print("selftest: setup=" + compact(values.get("setup")) + " setupVoice=" + compact(values.get("setupVoice")) + " daemon=" + compact(values.get("daemon")) + " gate=" + compact(gate) + " causes=" + compact(causes))
except Exception:
    print("gate=none")
    print("selftest: setup=null setupVoice=null daemon=null gate={\"kind\":\"none\"} causes=null")
' "${1:-null}"
}

# selftest_turn: the turn's progress, from the Session phases after the
# `input` mark in the probe's trace on stdin: `ended=<phase>` once Jarvis has
# worked and rests again (idle or listening), or a fault or the gate
# stopped it (error, down); `confirming` while a request waits for the
# user; else `waiting`.
selftest_turn() {
  py_reply '
import json, sys
events = json.load(sys.stdin)
marks = [i for i, e in enumerate(events) if e["kind"] == "mark" and e["value"] == "input"]
phases = [e["value"] for e in events[marks[-1]:] if e["kind"] == "phase"] if marks else []
last = phases[-1] if phases else ""
worked = any(phase in ("thinking", "speaking", "acting", "confirming") for phase in phases)
ended = last in ("error", "down") or worked and last in ("idle", "listening")
print("ended=" + last if ended else "confirming" if last == "confirming" else "waiting")
'
}

# selftest_wait SECONDS WANT CMD...: CMD's answer polled every 0.2 s until
# it is WANT, for SECONDS at most; the last answer is left in `reading`.
selftest_wait() { # SECONDS WANT CMD...
  local until=$((SECONDS + $1)) want="$2"
  shift 2
  while :; do
    reading="$("$@")" || reading=unread
    [[ $reading != "$want" ]] || return 0
    ((SECONDS < until)) || return 1
    sleep 0.2
  done
}

# selftest_draw_ms TREE: Session's draw guard in milliseconds, from TREE's
# own Session.js: how long after a request is shown Session refuses a
# confirm of it as early.
selftest_draw_ms() { # TREE
  env -i "$selftest_node" - "$1" <<'JS'
    const path = require("node:path");
    const [tree] = process.argv.slice(2);
    const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
    const bound = load(path.join(tree, "shell/plugins/vgs.jarvis/Session.js")).APPROVAL_DRAW_MS;
    if (!Number.isSafeInteger(bound) || bound < 0) process.exit(1);
    console.log(bound);
JS
}

# selftest_shown: the request Jarvis holds and has shown, from the probe's
# jarvisProcess reply on stdin, as `<gen>:<id>`; `none` with no request held
# or one Session has no shown time for yet.
selftest_shown() {
  py_reply '
import json, sys
detail = json.load(sys.stdin)["status"].get("detail")
held = detail["state"]["approval"] if detail else {"kind": "none"}
print("%s:%s" % (held["gen"], held["id"]) if held["kind"] == "held" and held["shownAt"] is not None else "none")
'
}

# selftest_confirm DRAW_MS NOW_MS REQUEST: the Confirm key pressed once for
# REQUEST, selftest_shown's word, and no sooner than DRAW_MS after this run
# first read it as shown, which is later than the time Session counts from.
# Session refuses an earlier press and the audit records that as a refused
# tool call, which the record would list as Jarvis's own refusal. A press
# the probe did not send is made again at a later call. `confirm_seen`,
# `confirm_seen_ms` and `confirm_pressed` carry the request between calls.
selftest_confirm() { # DRAW_MS NOW_MS REQUEST
  local reply
  [[ $3 == *:* && $3 != "${confirm_pressed:-}" ]] || return 0
  if [[ $3 != "${confirm_seen:-}" ]]; then confirm_seen="$3" confirm_seen_ms="$2"; fi
  (($2 - confirm_seen_ms >= $1)) || return 0
  reply="$(ipc smoke jarvisConfirm)" || return 0
  [[ $reply != sent ]] || confirm_pressed="$3"
}


# selftest_end TURN: the record's end.kind for selftest_turn's last word: a
# turn a fault stopped is fault, one the gate stopped is gate-down,
# any other ended turn is completed, and
# a turn that never ended is timeout.
selftest_end() { # TURN
  case "$1" in
    ended=error) echo fault ;;
    ended=down) echo gate-down ;;
    ended=*) echo completed ;;
    *) echo timeout ;;
  esac
}

# selftest_audio SOUNDS_JSON SPEECH_END_MS WINDOW_END_MS: first audible
# reply latency and longest silent gap. ChainedEngine.js earcon() emits 80 ms
# start and 120 ms working tones, so first audio ignores sounds shorter than
# 200 ms while gaps count every sound the user hears.
selftest_audio() { # SOUNDS_JSON SPEECH_END_MS WINDOW_END_MS
  python3 - "$@" <<'PY'
import json, sys
sounds = json.loads(sys.argv[1])
speech_end, window_end = int(sys.argv[2]), int(sys.argv[3])
reply = sorted((max(int(s), speech_end), min(int(e), window_end)) for s, e in sounds if int(s) >= speech_end and int(s) < window_end and int(e) > speech_end)
first = next((s - speech_end for s, e in reply if e - s >= 200), None)
if not reply:
    print(json.dumps({"firstMs": None, "longestGapMs": max(0, window_end - speech_end)}, separators=(",", ":")))
    sys.exit(0)
last_end = max(e for _, e in reply)
covered = []
for start, end in reply:
    if end <= speech_end or start >= last_end:
        continue
    covered.append([max(start, speech_end), min(end, last_end)])
covered.sort()
gaps, cursor = [], speech_end
for start, end in covered:
    if start > cursor:
        gaps.append(start - cursor)
    if end > cursor:
        cursor = end
if cursor < last_end:
    gaps.append(last_end - cursor)
print(json.dumps({"firstMs": first, "longestGapMs": max(gaps or [0])}, separators=(",", ":")))
PY
}

# selftest_audio_record SOUNDS_JSON SPEECH_END_MS WINDOW_END_MS: the
# record's audio object with absolute shell-clock spans. selftest_record moves
# them onto the trace input mark's clock.
selftest_audio_record() { # SOUNDS_JSON SPEECH_END_MS WINDOW_END_MS
  local measure
  measure="$(selftest_audio "$1" "$2" "$3")" || return 1
  python3 - "$1" "$2" "$measure" <<'PY'
import json, sys
sounds, speech_end, measure = json.loads(sys.argv[1]), int(sys.argv[2]), json.loads(sys.argv[3])
print(json.dumps({"speechEndMs": speech_end, "firstMs": measure["firstMs"], "longestGapMs": measure["longestGapMs"], "sounds": [[int(s), int(e)] for s, e in sounds]}, separators=(",", ":")))
PY
}

# selftest_wav_tail WAV: milliseconds after WAV's last sample louder than
# two percent of its peak. The self-test accepts 16-bit PCM WAV only.
selftest_wav_tail() { # WAV
  python3 - "$1" <<'PY'
import array, sys, wave
try:
    with wave.open(sys.argv[1], "rb") as file:
        channels, rate, width, frames = file.getnchannels(), file.getframerate(), file.getsampwidth(), file.getnframes()
        data = file.readframes(frames)
except Exception:
    sys.exit(1)
if width != 2 or channels < 1 or rate <= 0:
    sys.exit(1)
samples = array.array("h")
samples.frombytes(data[:len(data) // 2 * 2])
if sys.byteorder != "little":
    samples.byteswap()
if not samples:
    print(0)
    sys.exit(0)
peak = max(abs(v) for v in samples)
if peak == 0:
    print(round(frames * 1000 / rate))
    sys.exit(0)
threshold = peak * 0.02
last_frame = 0
for index in range(0, len(samples), channels):
    if max(abs(v) for v in samples[index:index + channels]) > threshold:
        last_frame = index // channels + 1
print(round((frames - last_frame) * 1000 / rate))
PY
}

# selftest_open KIND VALUE WAV TAIL_MS: open one conversation, record the
# input clock and feed the voice after its capture is open.
selftest_open() { # KIND VALUE WAV TAIL_MS
  local kind="$1" value="$2" sound="${3:-}" tail="${4:-0}" reply feed_done
  if [[ $kind == type ]]; then
    [[ $(ipc smoke markJarvisTrace input) == ok ]] || stopped trace-not-marked
    input_started_ms="$(now_ms)"
    speech_end_ms="$input_started_ms"
    reply="$(ipc vgs.jarvis invoke say "$value")" || reply=unread
    [[ $reply == ok ]] || stopped say-refused "$reply"
    return 0
  fi
  ipc smoke invokeInstance service vgs.jarvis intent talk-down >/dev/null || stopped talk-not-sent
  ipc smoke invokeInstance service vgs.jarvis intent talk-up >/dev/null || stopped talk-not-sent
  selftest_wait 30 listening traced widget || stopped microphone-not-open "widget=$reading"
  selftest_wait 30 listening traced phase || stopped microphone-not-open "phase=$reading"
  selftest_wait 10 ready devices_voice_feed_state || stopped no-voice-feed "$reading"
  [[ $(ipc smoke markJarvisTrace input) == ok ]] || stopped trace-not-marked
  input_started_ms="$(now_ms)"
  devices_voice_feed "$sound" || stopped no-voice-feed player-failed
  feed_done="$(now_ms)"
  speech_end_ms=$((feed_done - tail))
}

# selftest_dictation_sample MS DAEMON_LOG RECORDING_LOG UNREAD_LOG: append
# changes from the shell lending record's dictation field. A failed lent
# read increments UNREAD_LOG, because no recording and not observed must read
# differently.
selftest_dictation_sample() { # MS DAEMON_LOG RECORDING_LOG UNREAD_LOG
  local reply
  reply="$(ipc shell lent)" || { python3 - "$4" <<'PY'
import os, sys
path = sys.argv[1]
value = int(open(path).read() or "0") if os.path.exists(path) else 0
with open(path, "w") as out:
    out.write(str(value + 1))
PY
    return 0
  }
  SELFTEST_LENT="$reply" python3 - "$1" "$2" "$3" <<'PY'
import json, os, sys
ms, daemon_log, recording_log = int(sys.argv[1]), sys.argv[2], sys.argv[3]
root = json.loads(os.environ["SELFTEST_LENT"])
row = root.get("dictation")
if not isinstance(row, dict):
    sys.exit(0)
def read_last(path):
    if not os.path.exists(path):
        return None
    last = None
    for line in open(path):
        if line.strip():
            last = json.loads(line)
    return last
daemon = {"daemon": row.get("daemon", ""), "child": row.get("child", "")}
last = read_last(daemon_log)
if last is None or last.get("daemon") != daemon["daemon"] or last.get("child") != daemon["child"]:
    with open(daemon_log, "a") as out:
        out.write(json.dumps({"ms": ms, **daemon}, separators=(",", ":")) + "\n")
holder = row.get("holder") or ""
last = read_last(recording_log)
if holder and (last is None or last.get("phase") != "recording"):
    with open(recording_log, "a") as out:
        out.write(json.dumps({"ms": ms, "phase": "recording"}, separators=(",", ":")) + "\n")
elif not holder and last is not None and last.get("phase") == "recording":
    with open(recording_log, "a") as out:
        out.write(json.dumps({"ms": ms, "phase": "released"}, separators=(",", ":")) + "\n")
PY
}

selftest_dictation_record() { # DAEMON_LOG RECORDING_LOG UNREAD_LOG
  python3 - "$1" "$2" "$3" <<'PY'
import json, os, sys
def rows(path):
    if not os.path.exists(path):
        return []
    return [json.loads(line) for line in open(path) if line.strip()]
unread = int(open(sys.argv[3]).read() or "0") if os.path.exists(sys.argv[3]) else 0
print(json.dumps({"daemon": rows(sys.argv[1]), "recordings": rows(sys.argv[2]), "unread": unread}, separators=(",", ":")))
PY
}

# selftest_record TRACE AUDIT OUT PHASE FAULT KIND VALUE BRAIN HOME VOICE
# HOLD_TO_TALK CONFIRM MAILBOX END KEPT BRAIN_TEXT AUDIO_JSON DICTATION_JSON
# SIDECAR_JSON SATELLITE_JSON: the record the header describes,
# written to OUT by rename, from the probe's trace in the file TRACE, the
# audit records under AUDIT, which may be absent, and the daemon's own trace
# of brain text in the file BRAIN_TEXT. HOME is "" for none, MAILBOX is
# selftest_mailbox's lines, END is selftest_end's word, KEPT says whether
# the run kept every rule selftest_finish reads and SATELLITE_JSON is
# selftest_satellite's object or null. Prints `passed` or `failed`.
selftest_record() {
  python3 - "$@" <<'PY'
import json, os, sys
trace, audit, out, phase, fault, kind, value, brain, home, voice, hold_to_talk, confirm, mailbox, end, kept, brain_text, *rest = sys.argv[1:]
audio = json.loads(rest[0]) if rest else {"speechEndMs": None, "firstMs": None, "longestGapMs": None, "sounds": []}
dictation = json.loads(rest[1]) if len(rest) > 1 else {"daemon": [], "recordings": [], "unread": 0}
sidecar = json.loads(rest[2]) if len(rest) > 2 else {"reference": None}
satellite = json.loads(rest[3]) if len(rest) > 3 else None
mail = [json.loads(line) for line in mailbox.splitlines()] if home else None
events = json.load(open(trace))
# ChainedEngine.js writes one line for each text event of a brain turn.
raw, turn = [], None
for row in map(json.loads, open(brain_text)):
    if (row["gen"], row["op"]) != turn:
        turn = (row["gen"], row["op"])
        raw.append("")
    raw[-1] += row["text"]
first = [i for i, e in enumerate(events) if e["kind"] == "mark" and e["value"] == "input"][-1]
start = events[first]["at"]
audio = {**audio, "speechEndMs": None if audio.get("speechEndMs") is None else int(audio["speechEndMs"]) - start,
         "sounds": [[int(s) - start, int(e) - start] for s, e in audio.get("sounds", [])]}
heard, sentences, shown, segment = None, [], "", None
for event in events[first:]:
    if event["kind"] != "caption":
        continue
    caption = event["value"]
    if caption["role"] != "assistant":
        if heard is None and caption["stage"] == "final":
            heard = caption["text"]
        shown, segment = "", None
        continue
    text = caption["text"]
    if voice not in ("local", "elevenlabs"):
        # A duplex voice's adapter writes a segment once for each fragment of
        # the voice's transcript, so a write is no sentence: the segment is
        # one entry, timed at its first write and holding its last.
        if segment is None and text.strip():
            segment = {"ms": event["at"] - start, "text": ""}
            sentences.append(segment)
        if segment is not None:
            segment["text"] = text.strip()
        if caption["stage"] == "final":
            segment = None
        continue
    # ChainedEngine.js grows a segment by one released sentence a write.
    new = (text[len(shown):] if text.startswith(shown) else text).strip()
    if new:
        sentences.append({"ms": event["at"] - start, "text": new})
    shown = "" if caption["stage"] == "final" else text
tools, remembered = [], False
for name in sorted(os.listdir(audit)) if os.path.isdir(audit) else []:
    for line in open(os.path.join(audit, name)):
        row = json.loads(line)
        if row["kind"] == "action":
            tools.append({key: row[key] for key in ("tool", "decision", "confirmed", "outcome")})
            if row.get("proposer") == "matcher":
                tools[-1]["proposer"] = "matcher"
            # The audit keeps each argument's key and redacts its value
            # (Redact.argumentsFor), and fleet.forward's purpose has one
            # value, remember (Tools.js), so the key alone marks a remember.
            remembered = remembered or row["tool"] == "fleet.forward" and row["outcome"] == "completed" and "purpose" in (row.get("args") or {})
passed = end == "completed" and heard is not None and kept == "true"
if satellite is not None:
    # Main's Jarvis session, not this run, turns the directive into a note,
    # so the forward ends at the main's mailbox.
    keys = {row.get("delivery_id") for row in mail or []}
    satellite["forwarded"] = sorted(r["key"] for r in satellite["outbox"] if r["state"] in ("delivered", "read") and r["key"] in keys)
    written = any(row["tool"] in ("memory.propose", "memory.replace") for row in tools)
    passed = passed and remembered and satellite["forwarded"] != [] and not written and satellite["memory"]["before"] == satellite["memory"]["after"]
record = {"input": {"kind": kind, "value": value}, "brain": brain, "home": home or None, "voice": voice,
          "holdToTalk": hold_to_talk == "true", "confirm": confirm, "heard": heard, "sentences": sentences, "raw": raw, "tools": tools,
          "dictation": dictation, "sidecar": sidecar, "satellite": satellite, "mailbox": mail,
          "widget": [{"ms": e["at"] - start, "state": e["value"]} for e in events if e["kind"] == "widget" and e["value"]],
          "phases": [{"ms": e["at"] - start, "phase": e["value"]} for e in events if e["kind"] == "phase" and e["value"]],
          "audio": audio, "end": {"kind": end, "phase": phase, "fault": fault or None}, "passed": passed}
with open(out + ".next", "w") as file:
    json.dump(record, file, indent=2, ensure_ascii=False)
    file.write("\n")
os.replace(out + ".next", out)
print("passed" if passed else "failed")
PY
}

# selftest_status SUMMARY_MS: the cold-start status word from the probe's
# jarvisProcess reply on stdin, as one JSON object. The end place is ready
# when Setup is ready, setting when Setup names a user step, and problem
# when the daemon's lifetime or row names one.
selftest_status() {
  py_reply '
import json, sys
ms = int(sys.argv[1])
text = sys.stdin.read()
if text.strip() in ("absent", "missing", ""):
    print(json.dumps({"ms": ms, "place": "starting", "lifetime": text.strip() or "absent", "daemon": None, "setup": None, "cause": None}, separators=(",", ":")))
    sys.exit(0)
service = json.loads(text)
values = service.get("status", {})
daemon = values.get("daemon")
setup = values.get("setup")
lifetime = service.get("lifetime", {}).get("kind", "unknown")
cause = service.get("cause") or None
if cause is None and isinstance(setup, dict):
    lines = setup.get("lines")
    if isinstance(lines, list) and lines:
        cause = lines[0]
place = "starting"
if lifetime == "problem" or (isinstance(daemon, dict) and daemon.get("tone") == "danger"):
    place = "problem"
elif lifetime == "ready" and isinstance(setup, dict) and setup.get("tone") == "ok":
    place = "ready"
elif lifetime == "ready" and isinstance(setup, dict) and setup.get("tone") in ("warning", "danger"):
    place = "setting" if setup.get("tone") == "warning" else "problem"
print(json.dumps({"ms": ms, "place": place, "lifetime": lifetime, "daemon": daemon, "setup": setup, "cause": cause}, separators=(",", ":")))
' "$1"
}

# selftest_cold_record OUT CPU START_JSON...: write the cold-start record by
# rename. START_JSON values are complete start records.
selftest_cold_record() {
  python3 - "$@" <<'PY'
import json, os, sys
out, cpu, starts = sys.argv[1], sys.argv[2], [json.loads(word) for word in sys.argv[3:]]
record = {"kind": "cold-starts", "cpuPressure": cpu, "starts": starts}
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out + ".next", "w") as file:
    json.dump(record, file, indent=2, ensure_ascii=False)
    file.write("\n")
os.replace(out + ".next", out)
PY
}

# selftest_cold_start INDEX BOUND_MS: one disable/enable start, as JSON.
selftest_cold_start() {
  local index="$1" bound_ms="$2" started now status comparable last="" changes=() reply end=""
  reply="$(ipc shell setPluginEnabled vgs.jarvis false)" || reply=unread
  [[ $reply == ok ]] || stopped jarvis-not-disabled "$reply"
  selftest_wait 10 absent ipc smoke jarvisProcess || stopped jarvis-not-disabled "$reading"
  started="$(now_ms)"
  reply="$(ipc shell setPluginEnabled vgs.jarvis true)" || reply=unread
  [[ $reply == ok ]] || stopped jarvis-not-enabled "$reply"
  while :; do
    now="$(now_ms)"
    status="$(ipc smoke jarvisProcess | selftest_status "$((now - started))")" || { printf 'selftest=cold-read-unread start=%s\n' "$index" >&2; return 1; }
    comparable="$(python3 -c 'import json,sys; row=json.loads(sys.argv[1]); row.pop("ms", None); print(json.dumps(row, sort_keys=True, separators=(",", ":")))' "$status")" || return 1
    if [[ $comparable != "$last" ]]; then changes+=("$status"); last="$comparable"; fi
    end="$status"
    case "$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["place"])' "$status")" in
      ready|setting|problem) break ;;
    esac
    if ((now - started >= bound_ms)); then
      printf 'selftest=cold-timeout start=%s bound_ms=%s\n' "$index" "$bound_ms" >&2
      return 1
    fi
    sleep 0.2
  done
  python3 - "$index" "$end" "${changes[@]}" <<'PY'
import json, sys
index, end, changes = int(sys.argv[1]), json.loads(sys.argv[2]), [json.loads(word) for word in sys.argv[3:]]
print(json.dumps({"index": index, "ms": end["ms"], "endPlace": end["place"], "keyedCause": end.get("cause"), "changes": changes}, separators=(",", ":")))
PY
}


selftest_cases_dir="$repo/scripts/jarvis-selftest-cases"

# selftest_case_check CASE_FILE: refuse malformed suite case files.
selftest_case_check() { # CASE_FILE
  local root="${selftest_cases_dir:-$(dirname -- "$1")}"
  python3 - "$root" "$1" <<'PY'
import json, os, sys
root, path = sys.argv[1:]
try:
    data = json.load(open(path))
except Exception as error:
    print(f"case=malformed path={path} reason=json", file=sys.stderr)
    sys.exit(1)
required = {"input", "confirm", "heard", "tool", "said"}
if "outcome" in data:
    required.add("outcome")
    if data["outcome"] != "unknown" or data.get("tool") not in ("input.key", "input.scroll"):
        print(f"case=malformed path={path} reason=outcome", file=sys.stderr)
        sys.exit(1)
if not required.issubset(data) or set(data) - (required | {"clonedVoice", "satellite"}):
    print(f"case=malformed path={path} reason=keys", file=sys.stderr)
    sys.exit(1)
def check_input(key):
    value = data[key]
    if not isinstance(value, dict) or len(value) != 1 or next(iter(value)) not in ("tts", "wav"):
        print(f"case=malformed path={path} reason={key}", file=sys.stderr)
        sys.exit(1)
    kind, text = next(iter(value.items()))
    if not isinstance(text, str) or text == "":
        print(f"case=malformed path={path} reason={key}-value", file=sys.stderr)
        sys.exit(1)
    if kind == "wav" and not os.path.isfile(os.path.join(root, text)):
        print(f"case=malformed path={path} reason={key}-wav-unreadable", file=sys.stderr)
        sys.exit(1)
check_input("input")
for key in ("clonedVoice", "satellite"):
    if data.get(key, True) is not True:
        print(f"case=malformed path={path} reason={key}", file=sys.stderr)
        sys.exit(1)
if data["confirm"] not in ("none", "key"):
    print(f"case=malformed path={path} reason=enum", file=sys.stderr)
    sys.exit(1)
word_pattern = __import__("re").compile(r"^[a-z0-9]+(?:\|[a-z0-9]+)*$")
if not all(isinstance(data[key], list) and data[key] and all(isinstance(word, str) and word_pattern.fullmatch(word) for word in data[key]) for key in ("heard", "said")):
    print(f"case=malformed path={path} reason=words", file=sys.stderr)
    sys.exit(1)
if not isinstance(data["tool"], str) or data["tool"] == "":
    print(f"case=malformed path={path} reason=tool", file=sys.stderr)
    sys.exit(1)
PY
}

# selftest_compare CASE_FILE RECORD SOURCE: add the case verdict to RECORD and
# print `match` or `differs fields=a,b heard="..." expected="..."`: the
# transcript Session committed beside the case's expected heard words, so a
# mishearing reads on the suite's line. SOURCE is case for tracked input
# and local for --voices.
selftest_compare() { # CASE_FILE RECORD SOURCE
  python3 - "$1" "$2" "${3:-case}" <<'PY'
import json, os, re, sys
case_file, record_file, source = sys.argv[1:]
case = json.load(open(case_file))
record = json.load(open(record_file))
def tokens(text):
    return set(re.findall(r"[a-z0-9]+", (text or "").lower()))
def has_words(text, expected):
    held = tokens(text)
    return all(any(alt in held for alt in item.lower().split("|")) for item in expected)
fields = []
if not record.get("passed"):
    fields.append("turn")
if not has_words(record.get("heard"), case["heard"]):
    fields.append("heard")
tools = [row for row in record.get("tools") or [] if row.get("outcome") == "completed"]
# Input reports unknown after delivery because the application's effect is
# unobservable. Match the reported outcome here. The receiver proves delivery.
if case.get("outcome") == "unknown":
    tools = [row for row in record.get("tools") or []
             if row.get("proposer") == "matcher" and row.get("decision") == "allow"
             and row.get("confirmed") == "none" and row.get("outcome") == "unknown"]
if case["tool"] == "none":
    if tools:
        fields.append("tool")
elif not any(row.get("tool") == case["tool"] for row in tools):
    fields.append("tool")
spoken = " ".join(row.get("text", "") for row in record.get("sentences") or [])
if not has_words(spoken, case["said"]):
    fields.append("said")
if (record.get("audio") or {}).get("firstMs") is None:
    fields.append("audio")
if case.get("clonedVoice") and (record.get("sidecar") or {}).get("reference") is not True:
    fields.append("clonedVoice")
record["case"] = {"name": os.path.splitext(os.path.basename(case_file))[0], "source": source, "expect": {key: case[key] for key in ("heard", "tool", "said")}, "differs": fields}
if "outcome" in case:
    record["case"]["expect"]["outcome"] = case["outcome"]
with open(record_file + ".next", "w") as out:
    json.dump(record, out, indent=2, ensure_ascii=False)
    out.write("\n")
os.replace(record_file + ".next", record_file)
quoted = lambda text: json.dumps(text, ensure_ascii=False)
print("match" if not fields else "differs fields=" + ",".join(fields) + " heard=" + quoted(record.get("heard") or "") + " expected=" + quoted(" ".join(case["heard"])))
PY
}


# selftest_case_child_args CASE_FILE VOICES_DIR: source=<case|local> then
# the child selftest input and confirmation arguments, one per line.
selftest_case_child_args() { # CASE_FILE VOICES_DIR
  local root="${selftest_cases_dir:-$(dirname -- "$1")}"
  python3 - "$root" "$1" "$2" <<'PY'
import json, os, sys
root, path, voices = sys.argv[1:]
name = os.path.splitext(os.path.basename(path))[0]
case = json.load(open(path))
local = os.path.join(voices, name + ".wav") if voices else ""
if local and os.path.isfile(local):
    source, kind, value = "local", "wav", local
else:
    source = "case"
    kind, value = next(iter(case["input"].items()))
    if kind == "wav":
        value = os.path.join(root, value)
print("source=" + source)
for word in ("--" + kind, value, "--confirm", case["confirm"]):
    print(word)
if case.get("clonedVoice"):
    print("--cloned-voice")
if case.get("satellite"):
    print("--satellite")
PY
}

# selftest_suite_summary MATCHED DIFFER NOT_RUN FAILED DIR: print the suite
# summary and return its exit status.
selftest_suite_summary() { # CASES MATCHED DIFFER NOT_RUN FAILED DIR
  local cases="$1" matched="$2" differ="$3" not_run="$4" failed="$5" dir="$6"
  printf 'selftest=suite cases=%s matched=%s differ=%s not-run=%s dir=%s\n' "$cases" "$matched" "$differ" "$not_run" "$dir"
  if ((differ > 0 || failed > 0)); then return 1; fi
  if ((not_run > 0)); then return 77; fi
  return 0
}
# selftest_suite_stopped CASES MATCHED DIFFER NOT_RUN FAILED DIR: print a
# partial suite summary after a signal and fail the suite.
selftest_suite_stopped() { # CASES MATCHED DIFFER NOT_RUN FAILED DIR
  local cases="$1" matched="$2" differ="$3" not_run="$4" failed="$5" dir="$6"
  printf 'selftest=suite cases=%s matched=%s differ=%s not-run=%s dir=%s stopped=signal\n' "$cases" "$matched" "$differ" "$not_run" "$dir"
  return 1 # signal stops the suite
}

selftest_repair_words() {
  case "$1" in
    screen) echo "What word is in the middle of my screen? Take a screenshot and say only that word." ;;
    card|fault) echo "Please take a screenshot and tell me what is on my screen." ;;
  esac
}

# Each repair owns a fresh world. A failed child can leave a picture or
# record, so only its exit status counts. Never reuse an earlier picture.
selftest_repairs() {
  local name status matched=0 failed=0
  local -a names=(screen) options=(--brain "$brain" --voice local)
  [[ $suite_name != repairs ]] || names+=(card fault)
  [[ -z $model || $model == claude-haiku-4-5 ]] || refuse "argument=--model reason=repairs-fixed-models"
  mkdir -p -- "$(dirname -- "$out")"
  mkdir -- "$out" || refuse "argument=--out reason=needs-new-directory"
  out="$(realpath -e -- "$out")"
  suite_stop=false
  trap 'suite_stop=true' INT TERM HUP
  for name in "${names[@]}"; do
    printf '%s. Said "%s"\n' "$name" "$(selftest_repair_words "$name")"
    status=0
    "$self" --repair "$name" "${options[@]}" --out "$out/$name.json" || status=$?
    if [[ $status == 0 && -s $out/$name.png && -s $out/$name.json ]]; then
      matched=$((matched + 1))
    else
      printf '%s FAIL (exit %s)\n' "$name" "$status"
      failed=$((failed + 1))
    fi
    if [[ $suite_stop == true ]]; then
      selftest_suite_stopped "$((matched + failed))" "$matched" 0 0 "$failed" "$out"
      return 1
    fi
  done
  trap - INT TERM HUP
  selftest_suite_summary "${#names[@]}" "$matched" "$failed" 0 0 "$out"
}

# The recorder keeps the shell launch argv. Pass the selected account
# directory to the runner on a pipe instead, once, inside the fenced world.
selftest_repair_account() {
  [[ $brain_second != *$'\n'* ]] || stopped account-path-invalid
  exec {repair_account_fd}< <(printf '%s\n' "$brain_second")
  cat >"$sandbox/repair-account" <<EOF
unset BASH_ENV
IFS= read -r CLAUDE_CONFIG_DIR <&$repair_account_fd || exit 1
exec $repair_account_fd<&-
export CLAUDE_CONFIG_DIR
EOF
  account_word=("BASH_ENV=$sandbox/repair-account")
}

# Claude Code can resize a picture before echoing it. Spread luminance
# detail over the whole output in 2x2 blocks so it survives a reduction.
# The solid centre holds a word chosen independently of the question.
# Only the vision.screen audit and the stdout reader judge the two sizes.
selftest_repair_wallpaper() {
  local backgrounds="$home/.config/vgshell/backgrounds"
  mkdir -p -- "$backgrounds" "$bg_state"
  word="$(python3 -c 'import random; print(random.choice(["ORCHID", "LANTERN", "HARBOR", "TULIP"]))')"
  python3 -c 'import random,sys; sys.stdout.buffer.write(random.Random(2940).randbytes(1440*900))' |
    magick -size 1440x900 -depth 8 gray:- -sample '2880x1800!' -colorspace sRGB \
      -fill '#12345b' -draw 'rectangle 480,650 2400,1150' \
      -gravity Center -font DejaVu-Sans-Bold -pointsize 230 -fill white -annotate +0+0 "$word" \
      "PNG24:$backgrounds/repair.png" || stopped wallpaper-not-written
  bg_state_names "$backgrounds/repair.png"
}

# A transparent launcher for the one screen conversation. Keep the
# program's existing environment, argv, stdin, stderr and process group.
# ClaudeCode.js addresses the group, so its signals reach the program
# directly. Account and model-list probes exec the program without a pipe.
selftest_repair_claude() {
  ln -s -- "$brain_program" "$shim/claude.real" || stopped brain-program-not-linked
  cat >"$shim/claude" <<'PY'
#!/usr/bin/env python3
import json, os, pathlib, signal, subprocess, sys

shim = pathlib.Path(__file__).parent
program = os.readlink(shim / "claude.real")
args = sys.argv[1:]
if "--model" not in args:
    os.execv(program, [program, *args])
for flag, expected in (("--model", "claude-opus-5-5"), ("--effort", "low")):
    if flag not in args or args[args.index(flag) + 1] != expected:
        sys.exit(1)

# Count bytes excluding LF, without decoding or retaining a line. Publish
# the running maximum before forwarding each chunk. The old reader can
# kill the group as soon as an unterminated line crosses its limit.
counts = shim / "claude-line-bytes.json"
longest = tail = 0
def publish():
    pending = counts.with_suffix(".next")
    pending.write_text(json.dumps({"longest": longest, "tail": tail}))
    pending.replace(counts)

with subprocess.Popen(["setpriv", "--pdeathsig", "KILL", "--", program, *args], stdout=subprocess.PIPE) as child:
    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, signal.SIG_IGN)
    while chunk := os.read(child.stdout.fileno(), 65536):
        start = 0
        while (end := chunk.find(b"\n", start)) != -1:
            longest = max(longest, tail + end - start)
            tail = 0
            start = end + 1
        tail += len(chunk) - start
        publish()
        remaining = memoryview(chunk)
        while remaining:
            remaining = remaining[os.write(1, remaining):]
    status = child.wait()
if status < 0:
    if -status != signal.SIGKILL:
        signal.signal(-status, signal.SIG_DFL)
    signal.raise_signal(-status)
sys.exit(status)
PY
  chmod 755 -- "$shim/claude" || stopped brain-program-not-linked
}

selftest_repair_picture() {
  local socket
  socket="$(shot_socket "$rt_dir" "$nested_socket")" || return 1
  shot_grab "$socket" "$rt_dir" "$screen_name" "${out%.json}.png"
}

# The plate is on its own glass layer. Compare the card in screen
# coordinates and the compositor's placement of the whole plate.
selftest_repair_card() {
  local box
  box="$(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName textCard)" || return 1
  [[ $box == \[* ]] || return 1
  printf '%s %s\n' "$box" "$(one_layer vgs:layer-glass)"
}

selftest_repair_controls() {
  ipc smoke layerItems vgs.jarvis Bubble iconOpacity,menuOpened | py_reply '
import json,sys
row, = [v for _,_,v in json.load(sys.stdin)]
if row["iconOpacity"] == 0 and not row["menuOpened"]:
    print("hidden")
elif row["iconOpacity"] == 1:
    print("menu" if row["menuOpened"] else "shown")'
}

# Menu.qml sets currentIndex to -1 on a pointer open. A hovered entry
# changes it. Its popup flips above the anchor when it would run offscreen.
selftest_repair_menu() {
  ipc smoke layerItems vgs.jarvis Menu opened,currentIndex,surface.width,surface.height | py_reply '
import json,sys
row, = [v for _,_,v in json.load(sys.stdin) if v["opened"]]
print(row["currentIndex"] >= 0)'
}

selftest_repair_hover() {
  local card orb x y menu controls more
  card="$(selftest_repair_card)" || stopped card-unread
  orb="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || stopped orb-unread
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$orb") ||
    stopped orb-unread
  hover "$x" "$y" || stopped hover-failed
  selftest_wait 5 shown selftest_repair_controls || stopped controls-not-shown
  [[ $(selftest_repair_card) == "$card" ]] || stopped card-moved-on-hover
  hover 10 10 || stopped leave-failed
  selftest_wait 5 hidden selftest_repair_controls || stopped controls-not-hidden
  [[ $(selftest_repair_card) == "$card" ]] || stopped card-moved-on-leave
  hover "$x" "$y" || stopped hover-failed
  selftest_wait 5 shown selftest_repair_controls || stopped controls-not-shown
  controls="$(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName iconPill)" || stopped controls-unread
  [[ $controls == \[* ]] || stopped controls-unread
  click_item vgs:layer-glass vgs.jarvis RowButton objectName orbMore || stopped more-not-clicked
  selftest_wait 5 menu selftest_repair_controls || stopped menu-not-open
  menu="$(ipc smoke layerItems vgs.jarvis Menu opened,surface.width,surface.height)" || stopped menu-unread
  more="$(control_box vgs:layer-glass vgs.jarvis RowButton objectName orbMore)" || stopped more-unread
  read -r x y < <(python3 -c '
import json,sys
v, = [v for _,_,v in json.loads(sys.argv[1]) if v["opened"]]
x,y,width,height = json.loads(sys.argv[2])
x,y=x+width,y+height
w,h = v["surface.width"], v["surface.height"]
print(round(x+w/2),round(y+h/2 if y+h < int(sys.argv[3]) else y-h/2))' "$menu" \
    "$more" "$mon_h") || stopped menu-unread
  # Menu.qml disarms ListCursor on open. As in the gallery scene, move
  # twice inside the popup so the first position sets the cursor's origin.
  hover "$((x - 6))" "$y" || stopped menu-hover-failed
  sleep 0.1
  hover "$x" "$y" || stopped menu-hover-failed
  selftest_wait 5 True selftest_repair_menu || stopped pointer-outside-menu "point=$x,$y button=$more menu=$menu"
  # Let the ordinary icon hold and fade in Appearance.js expire.
  sleep 1
  [[ $(selftest_repair_controls) == menu && $(selftest_repair_menu) == True ]] || stopped controls-lost
  [[ $(selftest_repair_card) == "$card" ]] || stopped card-moved-in-menu
  [[ $(control_box vgs:layer-glass vgs.jarvis GlassSurface objectName iconPill) == "$controls" ]] || stopped controls-moved
  selftest_repair_picture || stopped picture-failed
  printf 'card. The card and plate stayed at %s. The menu kept the controls at %s.\n' "$card" "$controls"
  type_keys -k Escape || stopped menu-not-closed
  selftest_wait 5 hidden selftest_repair_controls || stopped controls-not-hidden
}

# The feed's source and sink belong to the same loopback. Either can
# disappear first, so read the named Audio/Source itself on the private
# bus. Only one matching node may supply the global id for pw-cli.
selftest_repair_source() {
  "${shell_env[@]}" pw-dump | python3 -c '
import json,sys
nodes = [n for n in json.load(sys.stdin) if n.get("type") == "PipeWire:Interface:Node"]
matches = [n for n in nodes if ((n.get("info") or {}).get("props") or {}).get("node.name") == sys.argv[1]]
if not matches:
    print("absent")
else:
    source, = matches
    if source["info"]["props"]["media.class"] != "Audio/Source":
        sys.exit(1)
    print(source["id"])' "$devices_voice_feed_source"
}

selftest_repair_permission() {
  local question answer=Yes source_id
  question="$(ipc smoke jarvisProcess | py_reply '
import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
if a["kind"] == "held" and a["purpose"] == "release" and a["shownAt"] is not None:
    print(a["text"])')" || stopped approval-unread
  [[ $question == "Let Claude Code get screen content until this conversation ends?" ]] || stopped unexpected-question
  printf '%s. %s\n' "$repair" "$question"
  if [[ $repair == fault ]]; then
    # A held approval reopens capture for the answer (Session.captureWanted).
    # Remove just this world's voice source, leaving discovery and playback
    # alive. Audio.snapshot reports device-lost, a stopped fault, when the
    # selected source disappears from the monitor's list.
    selftest_wait 10 ready devices_voice_feed_state || stopped approval-capture-not-open
    source_id="$(selftest_repair_source)" || stopped voice-feed-unreadable
    [[ $source_id =~ ^[1-9][0-9]*$ ]] || stopped voice-feed-absent
    "${shell_env[@]}" pw-cli destroy "$source_id" || stopped voice-feed-removal-failed
    selftest_wait 5 absent selftest_repair_source || stopped voice-feed-still-present "id=$source_id reading=$reading"
    printf 'fault. Removed the virtual microphone while the question was open.\n'
    return
  fi
  if [[ $repair == card ]]; then
    selftest_repair_hover
    answer=No
  fi
  # Let the same draw guard as --confirm key expire before the press.
  sleep "$(python3 -c 'import sys; print(int(sys.argv[1])/1000)' "$draw_ms")"
  click_item vgs:layer-glass vgs.jarvis Answer text "$answer" || stopped answer-not-clicked
  printf '%s. Pressed %s.\n' "$repair" "$answer"
}

# The fault card's LinkText reports hoveredLink. Its whole text is the
# link. Use the Agent Debug scene's own popup coordinates and draft readers.
selftest_repair_fault() {
  local box x y
  source "$source_repo/scripts/shots/scenes/agent-debug.sh"
  selftest_wait 5 1 ipc smoke layerItemsWith vgs.jarvis LinkText text 'Send to agent' || stopped fault-link-absent
  box="$(control_box vgs:layer-glass vgs.jarvis LinkText text 'Send to agent')" || stopped fault-link-unread
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(round(x+w/2),round(y+h/2))' "$box") ||
    stopped fault-link-absent
  hover "$x" "$y" || stopped fault-link-unreachable
  selftest_wait 5 1 ipc smoke layerItemsWith vgs.jarvis LinkText hoveredLink true || stopped fault-link-not-hovered
  click "$x" "$y" || stopped fault-link-not-clicked
  selftest_wait 5 1 window_count 'Agent Debug' || stopped diagnose-not-open
  selftest_wait 5 '""' agent_debug_draft_agent || stopped draft-not-empty
  [[ $(agent_debug_draft_run) == '[False]' ]] || stopped run-enabled-before-choice
  click_item 'window:Agent Debug' window vgs.agent-debug Select "" || stopped agent-list-not-clicked
  selftest_wait 5 True agent_debug_draft_list_open || stopped agent-list-not-open
  agent_debug_draft_choose 'Claude Code' || stopped agent-not-chosen
  selftest_wait 5 '"Claude Code"' agent_debug_draft_agent || stopped agent-not-saved
  selftest_wait 5 '[True]' agent_debug_draft_run || stopped run-not-enabled
  selftest_repair_picture || stopped picture-failed
  click_item 'window:Agent Debug' window vgs.agent-debug Button Run || stopped run-not-clicked
  selftest_wait 5 0 window_count 'Agent Debug' || stopped diagnose-not-closed
  selftest_wait 5 ready selftest_repair_launch || stopped diagnosis-not-launched
  printf 'fault. Send to agent opened Diagnose. Choosing Claude Code enabled Run. The terminal stand-in received the same fault.\n'
}

selftest_repair_launch() {
  python3 - "$tui_record" "$tui_refused" "$fault" <<'PY'
import pathlib, sys
argv, refused = map(pathlib.Path, sys.argv[1:3])
if argv.is_file() and "vgs.agent-debug tui/diagnose.sh" in refused.read_text():
    args = argv.read_text().splitlines()
    for i, arg in enumerate(args):
        if arg == "tui/diagnose.sh" and args[i+1:i+4] == ["claude", "jarvis", sys.argv[3]]:
            print("ready")
            break
PY
}

# Read the original audit, which alone gives the delivered image's byte
# count. Keep only the facts the repair needs in the suite record.
selftest_repair_result() {
  python3 - "$1" "$2" "$3" "$4" "$5" "$6" "$shim/claude-line-bytes.json" <<'PY'
import json, pathlib, re, sys
name, scratch, path, audit, word, kept, counts = sys.argv[1:]
turn = json.load(open(scratch))
record = {key: turn[key] for key in ("input", "heard", "sentences", "phases", "audio", "end", "passed")}
rows = [json.loads(line) for file in pathlib.Path(audit).iterdir() for line in file.read_text().splitlines()]
screens = [r for r in rows if r.get("tool") == "vision.screen" and r["outcome"] == "completed"]
captures = [r["capture"] for r in screens]
decisions = [r["decision"] for r in rows if r.get("tool") == "release" and r["confirmed"] == "physical"]
answer = " ".join(s["text"] for s in record["sentences"])
heard = record["heard"] or ""
fault = record["end"]["fault"]
audio = record["audio"]
if name == "fault" and fault and fault.startswith('device-lost target="vgs-smoke-voice" '):
    # The launch check compares the full cause. Only the audit key belongs
    # in the result, without the device inventory in Audio.lost().
    record["end"]["fault"] = fault = "device-lost"
if not all(re.fullmatch(r"[a-zA-Z0-9 ,.!?'’:=\-]*", value) for value in (heard, answer, fault or "")):
    sys.exit("selftest=unsafe-repair-text")
print(f'{name}. Heard "{heard}". Answer "{answer}". First audio {audio["firstMs"]} ms. Longest gap {audio["longestGapMs"]} ms.')
if fault:
    print(f"{name}. Fault {fault}")
passed = kept == "true" and bool(heard.strip())
result = {"case": name, "decisions": decisions, "captures": captures}
if name == "screen":
    if not pathlib.Path(counts).is_file():
        sys.exit("selftest=screen-line-unread")
    reading = json.load(open(counts))
    longest = max(reading["longest"], reading["tail"])
    result["longestLineBytes"] = longest
    result["longestCompleteLineBytes"] = reading["longest"]
    result["unterminatedBytes"] = reading["tail"]
    print(f'screen. Longest Claude Code stdout line {longest} bytes. Unfinished tail {reading["tail"]} bytes.')
    if longest <= 1048576:
        print("selftest=screen-line-too-short")
    result["word"] = word
    print(f"screen. The word was {word}.")
    for image in captures:
        print(f'screen. {image["width"]}x{image["height"]}, scale {image["scale"]}, {image["bytes"]} bytes.')
    # Ignore a spoken preamble. A working tone or preamble cannot supply
    # the sound for the last caption. Use selftest_audio's reply threshold.
    sentences = record["sentences"]
    spoken = next(([start, end] for start, end in audio["sounds"]
                   if sentences and start >= sentences[-1]["ms"] and end - start >= 200), None)
    result["replySound"] = spoken
    if spoken:
        print(f"screen. Final caption at {sentences[-1]['ms']} ms. Speaker interval {spoken[0]} to {spoken[1]} ms.")
    passed = (passed and record["passed"] and decisions == ["send"] and len(captures) == 1
              and (captures[0]["width"], captures[0]["height"], captures[0]["scale"]) == (2880, 1800, 2)
              and captures[0]["bytes"] > 1048576 and reading["longest"] > 1048576 and spoken
              and re.findall(r"[a-z]+", answer.lower())[-1:] == [word.lower()])
elif name == "card":
    # ChainedEngine.settle records the decision with effect=external.
    # ToolBridge.deliverReleased records the transfer with effect=null.
    # The external sends around them release the spoken preamble and reply.
    # ChainedEngine.line calls transfer for each feedback sentence (1237);
    # ChainedEngine.say transfers each answer sentence to speech (1187).
    # Audit redacts labels on all three paths.
    releases = [r for r in rows if r.get("kind") == "release" and len(screens) == 1
                and (r["gen"], r["op"]) == (screens[0]["gen"], screens[0]["op"])]
    asked = next((i for i, r in enumerate(releases)
                  if (r["decision"], r["effect"], r["outcome"]) == ("ask", "external", "completed")), None)
    after = [] if asked is None else releases[asked + 1:]
    result["decisions"] = [r["decision"] for r in after]
    withheld = [r for r in after if r["decision"] == "withhold"]
    result["withheldEffects"] = [r["effect"] for r in withheld]
    print(f'card. Releases after the question {result["decisions"]}.')
    passed = (passed and record["passed"] and not decisions
              and result["withheldEffects"] == ["external", None]
              and all((r["confirmed"], r["outcome"]) == ("none", "pending") for r in withheld)
              and not any(r["decision"] == "send" and r["effect"] is None for r in releases))
else:
    passed = (passed and record["end"]["kind"] == "fault" and fault == "device-lost"
              and any(r.get("kind") == "fault" and r["cause"] == "session=device-lost"
                      and r["action"] == "stopped" for r in rows))
result["passed"] = passed
record["repair"] = result
with open(path + ".next", "w") as file:
    json.dump(record, file, indent=2, ensure_ascii=False)
    file.write("\n")
pathlib.Path(path + ".next").replace(path)
if passed:
    print(f"{name} PASS")
sys.exit(not passed)
PY
}

# selftest_suite CASE: run one or every case as child self-tests.
selftest_suite() { # NAME
  local suite_name="$1" dir="$out" case_file name source status verdict record matched=0 differ=0 not_run=0 failed=0 total=0 seen=0
  local -a case_files=() case_args=() child_args=()
  if [[ $suite_name == all ]]; then
    while IFS= read -r case_file; do case_files+=("$case_file"); done < <(find "$selftest_cases_dir" -maxdepth 1 -type f -name '*.json' | LC_ALL=C sort)
  else
    case_file="$selftest_cases_dir/$suite_name.json"
    [[ -f $case_file ]] || refuse "argument=--suite value=$suite_name reason=unknown-case"
    case_files=("$case_file")
  fi
  for case_file in "${case_files[@]}"; do selftest_case_check "$case_file" || refuse "argument=--suite value=$(basename "$case_file" .json) reason=malformed-case"; done
  selftest_gpu_fence
  total="${#case_files[@]}"
  mkdir -p -- "$dir"
  suite_stop=false
  trap 'suite_stop=true' INT TERM HUP
  for case_file in "${case_files[@]}"; do
    name="$(basename "$case_file" .json)"
    record="$dir/$name.json"
    python3 - "$record" <<'PY'
import os, sys
for path in (sys.argv[1], sys.argv[1] + ".next"):
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
PY
    status=0
    source=case
    case_args=()
    while IFS= read -r word; do
      if [[ $word == source=* ]]; then source="${word#source=}"; else case_args+=("$word"); fi
    done < <(selftest_case_child_args "$case_file" "$voices_dir")
    if [[ $voice != local && " ${case_args[*]} " == *" --cloned-voice "* ]]; then
      printf 'case=%s source=%s skipped=cloned-voice-local-voice\n' "$name" "$source"
      not_run=$((not_run + 1))
      continue
    fi
    if [[ -z $home_source && " ${case_args[*]} " == *" --satellite "* ]]; then
      printf 'case=%s source=%s skipped=satellite-needs-home\n' "$name" "$source"
      not_run=$((not_run + 1))
      continue
    fi
    child_args=("${case_args[@]}" --brain "$brain" --voice "$voice")
    [[ -z $model ]] || child_args+=(--model "$model")
    [[ -z $home_source ]] || child_args+=(--home "$home_source")
    child_args+=(--out "$record")
    "$self" "${child_args[@]}" || status=$?
    if [[ $status -eq 77 ]]; then
      printf 'case=%s source=%s verdict=not-run status=77\n' "$name" "$source"
      not_run=$((not_run + 1))
    elif [[ -f $record ]]; then
      verdict="$(selftest_compare "$case_file" "$record" "$source")" || return 1
      case "$verdict" in
        match) printf 'case=%s source=%s verdict=match record=%s\n' "$name" "$source" "$record"; matched=$((matched + 1)) ;;
        differs*) printf 'case=%s source=%s verdict=%s record=%s\n' "$name" "$source" "$verdict" "$record"; differ=$((differ + 1)) ;;
      esac
    else
      printf 'case=%s source=%s verdict=failed status=%s\n' "$name" "$source" "$status"
      failed=$((failed + 1))
    fi
    seen=$((seen + 1))
    if [[ $suite_stop == true ]]; then
      selftest_suite_stopped "$seen" "$matched" "$differ" "$not_run" "$failed" "$dir"
      return 1
    fi
  done
  trap - INT TERM HUP
  selftest_suite_summary "$total" "$matched" "$differ" "$not_run" "$failed" "$dir"
}

# selftest_runtimes HOME: where the Jarvis home folder HOME holds kendex's
# orch skill, the cache holding the runtimes HOME's setup built, or found
# built, there. The entry runs it before the world, whose HOME and cache
# are its own and which has no build toolchain; the world reads the cache
# through a read-only input AGENT_RUNTIME_CACHE names, so each setup inside
# finds the binaries and builds nothing. Prints nothing for a home without
# the skill.
selftest_runtimes() { # HOME
  local orch="$1/.agents/skills/orch/scripts" built cache
  [[ -x $orch/setup ]] || return 0
  built="$(cd -- "$1" && "$BASH" "$orch/setup" 2>&1)" || { printf '%s\n' "$built" >&2; return 1; }
  cache="$("$BASH" -c '. "$1" && agent_runtime_cache' _ "$1/.agents/skills/agent-runtime/scripts/lib/key.sh")" || return 1
  realpath -e -- "$cache"
}

selftest_gpu_fence() {
  local world_args=(--vpn-state --net --out "$repo/tmp/display-record" --out "$repo/tmp/selftest-records" --out "$repo/tmp/qml-smoke")
  local output runtimes
  output="$(realpath -m -- "$out")"
  # The conversations reach loopback stand-ins alone.
  ((talk_repeat == 0)) || world_args=("${world_args[0]}" "${world_args[@]:2}")
  if [[ -n $suite_name || -n $skydive_input || $talk_repeat -gt 0 ]]; then world_args+=(--out "$output"); else world_args+=(--out "${output%/*}"); fi
  if [[ -n $skydive_input ]]; then world_args+=(--input "$skydive_input"); fi
  if [[ -n ${voxtype_models:-} ]]; then world_args+=(--input "$voxtype_models"); fi
  if [[ ${brain_kind:-} == cli ]]; then world_args+=(--sign-in "$brain_first" "$brain_second"); fi
  if [[ ${#key_references[@]} -gt 0 || ${copilot_keyring:-false} == true ]]; then world_args+=(--secrets); fi
  export VGSHELL_SELFTEST_ACCOUNTS="${accounts:-}" VGSHELL_SELFTEST_PROGRAM="${brain_program:-}"
  # Inside the world the cache is the one the entry passed, which holds the
  # binaries already.
  if [[ -n $home_source ]]; then
    runtimes="$(selftest_runtimes "$home_source")" || unavailable input-missing name=kendex-runtimes
    if [[ -n $runtimes ]]; then
      export AGENT_RUNTIME_CACHE="$runtimes"
      world_args+=(--input "$runtimes")
    fi
  fi
  "$repo/scripts/smoke/gpu-fence.sh" --vpn-state --check || exec "$repo/scripts/smoke/gpu-fence.sh" "${world_args[@]}" "$self" "${argv[@]}"
}

argv=("$@")
skydive_input=""
skydive_cases=()
talk_repeat=0
talk_part=all
input_kind=""
input_value=""
suite_name=""
repair=""
cold_count=0
brain=""
model=""
home_source=""
voice=local
voices_dir=""
input_tail=0
confirm=none
confirm_seen=false
cloned=false
satellite=false
out=""
key_references=()
refuse() { printf 'jarvis-selftest: refused: %s\n' "$*" >&2; exit 2; }
# unavailable KEY...: the run could not run, which is never a pass.
unavailable() { printf 'selftest=%s\n' "$*"; exit 77; }
# selftest_voxtype_models_kept: compare the caller's voxtype model folder
# with the pre-run checksum when the run has one.
selftest_voxtype_models_kept() {
  local sum
  [[ -n ${voxtype_models:-} ]] || return 0
  [[ -n ${voxtype_models_sum:-} ]] || return 0
  sum="$(selftest_tree_sum "$voxtype_models")" || return 2
  [[ $sum == "$voxtype_models_sum" ]] || {
    printf 'selftest: the voxtype models folder changed during the run: %s\n' "$voxtype_models"
    return 1
  }
}
# stopped KEY...: a step of the run failed before it had a record. The
# shell's log, which holds the service's keyed causes, is shown when there
# is one.
stopped() {
  [[ -n ${repair:-} || -z ${instance_log:-} ]] || { echo "--- instance log tail"; tail -n 25 -- "$instance_log" || true; }
  local model_status=0
  selftest_voxtype_models_kept || model_status=$?
  [[ $model_status -ne 2 ]] || printf 'selftest: the voxtype models folder could not be read during the run: %s\n' "$voxtype_models"
  printf 'selftest=%s\n' "$*"
  exit 1
}
# stopped_gate KEY...: stop with the current Jarvis gate kind added to KEY,
# and print setup, voice, daemon, gate and causes before teardown.
stopped_gate() {
  local context gate detail answer
  [[ -z ${repair:-} ]] || stopped "$@"
  answer="$(ipc smoke readInstance service vgs.jarvis setupAnswer)" || answer=null
  context="$(ipc smoke jarvisProcess | selftest_gate_context "$answer")" || context='gate=none
selftest: setup=null setupVoice=null daemon=null gate={"kind":"none"} causes=null'
  [[ $context == gate=* ]] || context='gate=none
selftest: setup=null setupVoice=null daemon=null gate={"kind":"none"} causes=null'
  gate="${context%%$'\n'*}"
  detail="${context#*$'\n'}"
  [[ $detail != "$context" ]] || detail='selftest: setup=null setupVoice=null daemon=null gate={"kind":"none"} causes=null'
  printf '%s\n' "$detail"
  stopped "$@" "$gate"
}
# selftest_finish TURN HOME_SUM AUTH_LOG FAILURES TRACE AUDIT OUT PHASE FAULT
# KIND VALUE BRAIN HOME VOICE HOLD_TO_TALK CONFIRM TREE HOME_COPY BRAIN_TEXT AUDIO_JSON
# DICTATION_JSON VOXTYPE_MODELS_SUM VOXTYPE_MODELS SIDECAR_JSON
# SATELLITE_JSON: the run's one verdict.
# It reads the rows the turn added to the mailbox of HOME_COPY, Jarvis's copy
# of HOME, with TREE's lane-mail, and what the run broke outside its turn:
# the folder HOME, when named, no longer sums to HOME_SUM; an authentication
# stand-in was reached, a keyring store or unlock among them (harness.sh's
# sentinels), which AUTH_LOG lists; the harness counted FAILURES failed
# sandbox checks. selftest_record gets that
# with the end of the turn TURN, selftest_turn's last word, so the record's
# `passed` and the exit status are one answer. Prints a line for each rule
# broken, then the run's last line, and exits 0 for a passed record and 1
# for any other.
selftest_finish() {
  local turn="$1" home_sum="$2" auth_log="$3" failures="$4" out="$7" home_source="${13}" tree="${17}" home_copy="${18}" brain_text="${19}" audio_json="${20:-}" dictation_json="${21:-}" voxtype_models_sum="${22:-}" voxtype_models="${23:-}" sidecar_json="${24:-}" satellite_json="${25:-null}" end sum kept=true verdict mailbox=""
  [[ -n $audio_json ]] || audio_json='{"speechEndMs":null,"firstMs":null,"longestGapMs":null,"sounds":[]}'
  [[ -n $dictation_json ]] || dictation_json='{"daemon":[],"recordings":[],"unread":0}'
  [[ -n $sidecar_json ]] || sidecar_json='{"reference":null}'
  end="$(selftest_end "$turn")"
  if [[ -n $home_source ]]; then
    mailbox="$(selftest_mailbox "$tree" "$home_copy")" || stopped mailbox-unread
    sum="$(selftest_tree_sum "$home_source")" || stopped home-unread
    [[ $sum == "$home_sum" ]] || { kept=false; printf 'selftest: the home folder changed during the run: %s\n' "$home_source"; }
  fi
  selftest_voxtype_models_kept || { [[ $? -ne 2 ]] || stopped voxtype-models-unread; kept=false; }
  if [[ -s $auth_log ]]; then kept=false; printf 'selftest: an authentication stand-in was reached: %s\n' "$auth_log"; sed 's/^/        /' -- "$auth_log"; fi
  [[ $failures -eq 0 ]] || { kept=false; printf 'selftest: %s sandbox check(s) failed above\n' "$failures"; }
  mkdir -p -- "$(dirname -- "$out")"
  local record_file="$out"
  [[ -z ${repair:-} ]] || record_file="$sandbox/repair-turn.json"
  verdict="$(selftest_record "$5" "$6" "$record_file" "${@:8:9}" "$mailbox" "$end" "$kept" "$brain_text" "$audio_json" "$dictation_json" "$sidecar_json" "$satellite_json")" || stopped record-not-written
  if [[ -n ${repair:-} ]]; then
    verdict=failed
    if selftest_repair_result "$repair" "$record_file" "$out" "$6" "${word:-}" "$kept"; then verdict=passed; fi
  fi
  printf 'selftest=%s record=%s\n' "$end" "$out"
  [[ $verdict == passed ]] || exit 1
  exit 0
}
while [[ $# -gt 0 ]]; do
  case "$1" in
    --skydive|--case)
      [[ $# -ge 2 && -n $2 ]] || refuse "argument=$1 reason=missing"
      if [[ $1 == --skydive ]]; then skydive_input="$2"; else skydive_cases+=("$2"); fi
      shift 2 ;;
    --cold)
      [[ $# -ge 2 && $2 =~ ^[1-9][0-9]*$ ]] || refuse "argument=--cold value=${2-}"
      cold_count="$2"; shift 2 ;;
    --talk)
      [[ $# -ge 2 && $2 =~ ^[1-9]$ ]] || refuse "argument=--talk value=${2-}"
      talk_repeat="$2"; shift 2 ;;
    --part)
      [[ $# -ge 2 && $2 == press ]] || refuse "argument=--part value=${2-}"
      talk_part="$2"; shift 2 ;;
    --suite)
      [[ $# -ge 2 && -n $2 ]] || refuse "argument=--suite value=${2-}"
      suite_name="$2"; shift 2 ;;
    --repair)
      [[ $# -ge 2 && $2 =~ ^(screen|card|fault)$ ]] || refuse "argument=--repair"
      repair="$2"; shift 2 ;;
    --wav|--tts|--type)
      [[ $# -ge 2 && -n $2 ]] || refuse "argument=$1 value=${2-}"
      [[ -z $input_kind ]] || refuse "argument=$1 reason=one-input"
      input_kind="${1#--}"; input_value="$2"; shift 2 ;;
    --brain|--home|--out|--voices|--model)
      [[ $# -ge 2 && -n $2 ]] || refuse "argument=$1 value=${2-}"
      case "$1" in --brain) brain="$2" ;; --home) home_source="$2" ;; --out) out="$2" ;; --voices) voices_dir="$2" ;; --model) model="$2" ;; esac
      shift 2 ;;
    --voice)
      [[ $# -ge 2 && $2 =~ ^(local|realtime|gemini|elevenlabs)$ ]] || refuse "argument=--voice value=${2-}"
      voice="$2"; shift 2 ;;
    --confirm)
      [[ $# -ge 2 && $2 =~ ^(key|none)$ ]] || refuse "argument=--confirm value=${2-}"
      confirm="$2"; confirm_seen=true; shift 2 ;;
    --cloned-voice) cloned=true; shift ;;
    --satellite) satellite=true; shift ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    *) refuse "argument=$1" ;;
  esac
done
# Whether the voice hears the user on this computer: the local voice, and
# ElevenLabs, which only speaks the reply.
case $voice in
  local|elevenlabs) hears_here=true ;;
  *) hears_here=false ;;
esac
if [[ -n $skydive_input ]]; then
  [[ -z $input_kind && -z $suite_name && -z $repair && -z $home_source && -z $voices_dir &&
     $cold_count == 0 && $cloned == false && $satellite == false && $voice == local &&
     -n $brain && -n $out && $confirm_seen == false ]] || refuse "argument=--skydive reason=needs-brain-and-out"
  skydive_input="$(realpath -e -- "$skydive_input")" || unavailable client-input-unread
  [[ -f $skydive_input/sign-in/auth.json ]] || unavailable client-sign-in-missing
  [[ $out == "$repo/tmp/"* ]] || refuse "argument=--out reason=outside-tmp"
  out="$(realpath -m -- "$out")" || refuse "argument=--out reason=unreadable"
  [[ $out == "$repo/tmp/"* ]] || refuse "argument=--out reason=outside-tmp"
  input_kind=tts
  input_value="$(python3 -I "$repo/scripts/fixtures/jarvis/skydive.py" plan correction | cut -f4 | sort -u)" ||
    stopped correction-unread
  confirm=key
elif ((talk_repeat > 0)); then
  [[ -z $input_kind && -z $suite_name && -z $repair && -z $home_source && -z $voices_dir && -z $brain && -z $model &&
     $cold_count == 0 && $cloned == false && $satellite == false && $confirm_seen == false && -n $out ]] ||
    refuse "argument=--talk reason=needs-out-alone"
  out="$(realpath -m -- "$out")" || refuse "argument=--out reason=unreadable"
  # The fence makes the folder before its world starts this script again.
  [[ $out == "$repo/tmp/"* && ( -n ${VGSHELL_WORLD_ROOT:-} || ! -e $out ) ]] || refuse "argument=--out reason=needs-new-folder-in-tmp"
  model=stand-in
elif [[ $talk_part != all ]]; then
  refuse "argument=--part reason=needs-talk"
elif (( ${#skydive_cases[@]} )); then
  refuse "argument=--case reason=needs-skydive"
elif [[ $suite_name == repairs || $suite_name == repairs-screen || -n $repair ]]; then
  [[ $voice == local && -n $brain && -z $home_source && -z $voices_dir &&
     $cloned == false && $satellite == false && $confirm_seen == false && $cold_count == 0 ]] ||
    refuse "argument=--suite reason=repairs-needs-local-voice-and-claude"
  if [[ -n $repair ]]; then
    [[ -z $suite_name && -z $input_kind && -n $out ]] || refuse "argument=--repair reason=case-input"
    input_kind=tts
    input_value="$(selftest_repair_words "$repair")"
    model=claude-haiku-4-5
    if [[ $repair == screen ]]; then model=claude-opus-5-5; fi
  else
    [[ -z $input_kind && -z ${VGSHELL_WORLD_ROOT:-} ]] || refuse "argument=--suite reason=repairs-needs-separate-worlds"
  fi
elif [[ -n $suite_name ]]; then
  [[ -z $input_kind ]] || refuse "argument=--suite reason=exclusive-with-input"
  ((cold_count == 0)) || refuse "argument=--suite reason=exclusive-with-cold"
  [[ $confirm_seen == false ]] || refuse "argument=--suite reason=exclusive-with-confirm"
  [[ -n $brain ]] || refuse "argument=--brain reason=missing"
  [[ -z $voices_dir || -d $voices_dir ]] || refuse "argument=--voices value=$voices_dir reason=not-a-directory"
  [[ $suite_name == all || -f $selftest_cases_dir/$suite_name.json ]] || refuse "argument=--suite value=$suite_name reason=unknown-case"
  [[ $cloned == false ]] || refuse "argument=--cloned-voice reason=case-key"
  [[ $satellite == false ]] || refuse "argument=--satellite reason=case-key"
elif ((cold_count > 0)); then
  [[ -z $voices_dir ]] || refuse "argument=--voices reason=requires-suite"
  [[ -z $input_kind ]] || refuse "argument=--cold reason=exclusive-with-input"
  [[ -z $brain ]] || refuse "argument=--cold reason=exclusive-with-brain"
  [[ -z $model ]] || refuse "argument=--cold reason=exclusive-with-model"
  [[ -z $home_source ]] || refuse "argument=--cold reason=exclusive-with-home"
  [[ $voice == local ]] || refuse "argument=--cold reason=exclusive-with-voice"
  [[ $confirm == none ]] || refuse "argument=--cold reason=exclusive-with-confirm"
  [[ $cloned == false ]] || refuse "argument=--cloned-voice reason=exclusive-with-cold"
  [[ $satellite == false ]] || refuse "argument=--satellite reason=exclusive-with-cold"
else
  [[ -z $voices_dir ]] || refuse "argument=--voices reason=requires-suite"
  [[ -n $input_kind ]] || refuse "argument=input reason=missing want=--wav|--tts|--type"
  [[ -n $brain ]] || refuse "argument=--brain reason=missing"
  [[ $cloned == false || $voice == local ]] || refuse "argument=--cloned-voice reason=needs-local-voice"
  [[ $satellite == false || -n $home_source ]] || refuse "argument=--satellite reason=needs-home"
fi
if [[ $input_kind == wav ]]; then
  [[ -f $input_value && -r $input_value ]] || refuse "argument=--wav value=$input_value reason=unreadable"
  input_value="$(readlink -f -- "$input_value")"
  mkdir -p -- "$repo/tmp/selftest-records"
  input_tail_file="$repo/tmp/selftest-records/wav-tail-$$"
  if ! selftest_wav_tail "$input_value" >"$input_tail_file"; then
    python3 - "$input_tail_file" <<'PY'
import os, sys
try:
    os.unlink(sys.argv[1])
except FileNotFoundError:
    pass
PY
    refuse "argument=--wav value=$input_value reason=wav-not-pcm16"
  fi
  input_tail="$(cat -- "$input_tail_file")"
  python3 - "$input_tail_file" <<'PY'
import os, sys
try:
    os.unlink(sys.argv[1])
except FileNotFoundError:
    pass
PY
fi
if [[ -n $home_source ]]; then
  [[ -d $home_source ]] || refuse "argument=--home value=$home_source reason=not-a-directory"
  home_source="$(cd -- "$home_source" && pwd -P)"
fi
if [[ -z $out ]]; then
  if [[ -n $suite_name ]]; then
    out="$repo/tmp/selftest-records/suite-$(date -u +%Y%m%dT%H%M%SZ)"
  elif ((cold_count > 0)); then
    out="$repo/tmp/selftest-records/cold-$(date -u +%Y%m%dT%H%M%SZ).json"
  else
    out="$repo/tmp/selftest-records/selftest-$(date -u +%Y%m%dT%H%M%SZ).json"
  fi
fi

if ((cold_count > 0)); then
  selftest_gpu_fence
  keep=false timeout_s=60
  source "$repo/scripts/smoke/harness.sh"
  plugin="$source_repo/shell/plugins/vgs.jarvis"
  stop_shell || stopped shell-not-stopped
  rm -rf -- "${repo:?}/shell/plugins/vgs.jarvis"
  cp -R -- "$plugin" "$repo/shell/plugins/vgs.jarvis"
  start_shell "$repo" "$sandbox/cold-shell.log" bar || stopped shell-not-started
  cpu_pressure="$(tr '\n' ';' </proc/pressure/cpu)"
  cold_starts=()
  for ((cold_index = 1; cold_index <= cold_count; cold_index++)); do
    if cold_start_record="$(selftest_cold_start "$cold_index" 120000)"; then
      cold_starts+=("$cold_start_record")
    else
      status=$?
      [[ -z $cold_start_record ]] || printf '%s\n' "$cold_start_record" >&2
      exit "$status"
    fi
  done
  selftest_cold_record "$out" "$cpu_pressure" "${cold_starts[@]}" || stopped record-not-written
  printf 'selftest=cold record=%s\n' "$out"
  exit 0
fi

# node on PATH may be a version manager's shim, which fails under an
# environment that is not the caller's; a child runs the binary itself.
selftest_node="$(node -e 'process.stdout.write(process.execPath)')" || unavailable account-judge-unavailable missing=node
if ((talk_repeat > 0)); then
  source "$repo/scripts/fixtures/jarvis/talk.sh"
  accounts="${VGSHELL_SELFTEST_ACCOUNTS:-$(talk_accounts "$repo" "$voice")}" || stopped account-unread
  { read -r brain; IFS=$'\t' read -r voice_kind voice_account voice_reference; } <<<"$accounts"
  # The stand-ins hold no key, so nothing below reads a keyring.
  brain_kind=local voice_kind=local
else
accounts="${VGSHELL_SELFTEST_ACCOUNTS:-$(selftest_accounts "$repo" "$brain" "$voice")}" || stopped account-unread
{ IFS=$'\t' read -r brain_kind brain_first brain_second brain_provider; IFS=$'\t' read -r voice_kind voice_account voice_reference; } <<<"$accounts"
fi
account_word=()
brain_program="${VGSHELL_SELFTEST_PROGRAM:-}"
key_references=()
copilot_keyring=false
case "$brain_kind" in
  unknown)
    [[ -z $skydive_input ]] || refuse "argument=--brain reason=unknown-account"
    refuse "argument=--brain value=$brain reason=unknown-account" ;;
  cli)
    account_word=("$brain_first=$brain_second")
    # Resolve under the caller's HOME. A host account wrapper can replace
    # the selected account under the sandbox HOME. mise which names its
    # installed program; a lookup failure never selects that wrapper.
    if [[ -n $brain_program ]]; then
      :
    elif command -v mise >/dev/null; then
      brain_program="$(mise which "$brain_provider" 2>/dev/null)" || unavailable brain-program-unavailable "command=$brain_provider"
    else
      brain_program="$(command -v -- "$brain_provider")" || unavailable brain-program-unavailable "command=$brain_provider"
    fi
    [[ $brain_program == /* && -f $brain_program && -x $brain_program ]] || unavailable brain-program-unavailable "command=$brain_provider"
    if [[ $brain_first == COPILOT_HOME ]]; then
      copilot_keyring=true
    fi ;;
  keyring) key_references+=("$brain_first") ;;
  local) [[ -n $model ]] || refuse "argument=--model reason=missing-local-model" ;;
esac
case "$voice_kind" in
  none) unavailable keyring-no-key key=unsaved ;;
  several) refuse "argument=--voice value=$voice reason=several-keys" ;;
  # A brain that is this same key has named it already.
  keyring) [[ ${key_references[*]:-} == "$voice_reference" ]] || key_references+=("$voice_reference") ;;
esac
# What a key read needs, asked before anything starts.
if [[ ${#key_references[@]} -gt 0 || $copilot_keyring == true ]]; then
  if [[ -z ${VGSHELL_WORLD_ROOT:-} ]]; then
    [[ -n ${DBUS_SESSION_BUS_ADDRESS:-} ]] || unavailable keyring-unavailable missing=session-bus
  fi
  for tool in xdg-dbus-proxy secret-tool busctl; do
    command -v -- "$tool" >/dev/null || unavailable keyring-unavailable "missing=$tool"
  done
  secret_tool="$(command -v -- secret-tool)"
fi
# The prepared local voice is the local voice's, the ElevenLabs voice's
# hearing and the --tts speaker's.
local_root=""
if [[ $hears_here == true || $input_kind == tts || $talk_repeat -gt 0 ]]; then
  local_inputs="$(selftest_local_inputs)" || unavailable local-inputs-unavailable
  { read -r local_root; read -r local_marker; } <<<"$local_inputs"
fi
# The prepared cloned voice: its marker and recording beside the tier's
# marker, and its environment below the data root.
clone_state=""
if [[ $cloned == true ]]; then
  clone_state="$(dirname -- "$local_marker")"
  for name in clone-ready.json voice-reference.wav; do
    [[ -f $clone_state/$name ]] || unavailable input-missing "name=$name"
  done
  [[ -x $local_root/clone/venv/bin/python ]] || unavailable input-missing name=clone-runtime
fi
voxtype_models=""
voxtype_models_sum=""
voxtype_binary=""
if [[ $hears_here == true ]]; then
  [[ -n ${VOXTYPE_MODELS:-} && -d ${VOXTYPE_MODELS:-} ]] || unavailable input-missing name=VOXTYPE_MODELS
  voxtype_models="$(cd -- "$VOXTYPE_MODELS" && pwd -P)" || unavailable input-missing name=VOXTYPE_MODELS
  export VOXTYPE_MODELS="$voxtype_models"
  selftest_voxtype_config "$repo/config/voxtype/config.toml" "$voxtype_models" "$repo/config/voxtype/sounds/bloop" "" >/dev/null || {
    case $? in
      3) unavailable input-missing name=VOXTYPE_MODELS ;;
      *) stopped voxtype-config-unread ;;
    esac
  }
  voxtype_binary="$(type -P voxtype)" || unavailable input-missing name=voxtype
  [[ $voxtype_binary == /* && -f $voxtype_binary && -x $voxtype_binary ]] || unavailable input-missing name=voxtype
  voxtype_models_sum="$(selftest_tree_sum "$voxtype_models")" || unavailable input-missing name=VOXTYPE_MODELS
fi

if [[ -n $repair || $suite_name == repairs || $suite_name == repairs-screen ]]; then
  [[ $brain_kind == cli && $brain_provider == claude && $brain_first == CLAUDE_CONFIG_DIR ]] ||
    refuse "argument=--brain reason=repairs-needs-claude"
  if [[ -n $suite_name ]]; then
    selftest_repairs
    exit $?
  fi
fi

# No process this run starts may open an amdgpu node, so the run goes on
# only where none is visible: scripts/smoke/gpu-fence.sh.
if [[ -n $suite_name ]]; then
  selftest_suite "$suite_name"
  exit $?
fi
selftest_gpu_fence

# shellcheck disable=SC2034 # the harness sourced below reads both
keep=false timeout_s=60
if [[ -n $skydive_input ]]; then
  # shellcheck disable=SC2034 # harness.sh reads the display size
  shell_output_size=1440x900
  source "$repo/scripts/fixtures/jarvis/skydive.sh"
fi
if [[ -n $repair ]]; then
  [[ -n ${VGSHELL_WORLD_ROOT:-} && ${CLAUDE_CONFIG_DIR:-} == "$brain_second" ]] || stopped account-not-bound
  # shellcheck disable=SC2034 # harness.sh reads the logical size and scale
  shell_output_size=1440x900 shell_output_scale=2
fi
source "$repo/scripts/smoke/harness.sh"
# The harness's host PATH links no command from the caller's home, where a
# sign-in brain's program usually lives:
# docs/architecture/validation.md § Host safety. The shim, first on the
# shell's PATH, names the selected program by the command the adapters run.
# The link names the install's own path, not its resolved target: npm's
# codex executable links to codex.js.
if [[ $repair == screen ]]; then
  selftest_repair_claude
else
  [[ -z $brain_program ]] || ln -s -- "$brain_program" "$shim/$brain_provider" || stopped brain-program-not-linked
fi
# From here $repo is the sandbox's copy and $source_repo the checkout.
plugin="$source_repo/shell/plugins/vgs.jarvis"
draw_ms=0
if [[ $confirm == key || -n $repair ]]; then draw_ms="$(selftest_draw_ms "$source_repo")" || stopped draw-guard-unread; fi

if [[ $input_kind == tts ]]; then
  wav="$sandbox/selftest-input.wav"
  status=0
  tts_voice="$(selftest_tts_voice "$plugin" "$local_marker")" || stopped tts-voice-unread
  selftest_speak "$plugin" "$local_root" "$tts_voice" "$input_value" "$wav" || status=$?
  [[ $status -ne 77 ]] || unavailable local-inputs-unavailable
  [[ $status -eq 0 ]] || stopped tts-failed "exit=$status"
  if ! selftest_wav_tail "$wav" >"$sandbox/selftest-input.tail"; then stopped tts-unreadable; fi
  input_tail="$(cat -- "$sandbox/selftest-input.tail")"
elif [[ $input_kind == wav ]]; then
  wav="$input_value"
fi
# The harness's shell started over its instrumented Jarvis copy and without
# the account. The checkout's plugin goes back whole, then the run's own
# shell starts with two extra words: the account's variable, and the path
# of the trace the daemon writes for a test run.
stop_shell || stopped shell-not-stopped
rm -rf -- "${repo:?}/shell/plugins/vgs.jarvis"
cp -R -- "$plugin" "$repo/shell/plugins/vgs.jarvis"
install -d -m 700 -- "$home/.local/share/vgshell/jarvis" "$home/.local/state/vgshell/jarvis"
if [[ -n $skydive_input ]]; then skydive_prepare; fi
if ((talk_repeat > 0)); then talk_prepare; fi
if [[ $hears_here == true ]]; then
  # The prepared setup's marker names its own data root, so the sandbox's
  # data root is a link to it and the sidecar's readiness judge reads the
  # setup where setup-local made it.
  ln -s -- "$local_root" "$home/.local/share/vgshell/jarvis/local"
  cp -- "$local_marker" "$home/.local/state/vgshell/jarvis/local-ready.json"
  # setup-local's clone judge reads the recording only as this user's 0600 file.
  [[ $cloned == false ]] || install -m 600 -- "$clone_state/clone-ready.json" "$clone_state/voice-reference.wav" \
    "$home/.local/state/vgshell/jarvis/"
  selftest_voxtype_prepare "$source_repo" "$voxtype_models" "$voxtype_binary"
fi
if [[ ${#key_references[@]} -gt 0 || $copilot_keyring == true ]]; then
  # The world owns the filtered proxy outside the namespace. Only this
  # socket enters; the caller's raw bus address never does.
  secrets_bus="$XDG_RUNTIME_DIR/secrets-bus"
  [[ $copilot_keyring == false ]] || account_word+=("DBUS_SESSION_BUS_ADDRESS=unix:path=$secrets_bus")
fi
if [[ ${#key_references[@]} -gt 0 ]]; then
  for reference in "${key_references[@]}"; do
    presence="$(selftest_key_presence "$source_repo" "unix:path=$secrets_bus" "$reference")" || stopped key-unread
    case "$presence" in
      present) ;;
      locked) unavailable keyring-locked ;;
      absent) unavailable keyring-no-key key=absent ;;
      unavailable) unavailable keyring-unavailable ;;
      *) stopped key-unread "$presence" ;;
    esac
  done
  selftest_keys_save "$source_repo" "$home/.local/state/vgshell/jarvis" "${key_references[@]}" >"$sandbox/selftest-lookups" || stopped keys-not-saved
  # Jarvis's lookups of the run's own keys go to the filtered bus. Every
  # other call stays the harness's sentinel's, which answers a read with
  # nothing stored and logs a store, a clear or an unlock.
  sentinel_stand_over "$shim/secret-tool" <<SH || stopped secret-tool-not-stood-over
#!/usr/bin/env bash
asked="\$(IFS=\$'\x1f'; printf '%s' "\$*")"
while IFS= read -r own; do
  [[ \$asked != lookup\$'\x1f'"\$own" ]] || DBUS_SESSION_BUS_ADDRESS=$(printf %q "unix:path=$secrets_bus") exec $(printf %q "$secret_tool") "\$@"
done <$(printf %q "$sandbox/selftest-lookups")
exec $(printf %q "$(sentinel_saved "$shim/secret-tool")") "\$@"
SH
fi
home_copy=""
home_sum=""
if [[ -n $home_source ]]; then
  # Jarvis holds a home folder only inside the user's home directory
  # (Home.js resolve), so the copy lies in the sandbox's HOME.
  home_copy="$home/jarvis-home"
  home_sum="$(selftest_tree_sum "$home_source")" || stopped home-unread
  selftest_home_copy "$home_source" "$home_copy" || stopped home-not-copied
  # A plain copy under a linked checkout can resolve to its main checkout.
  # Use lane-mail inbox's resolver and fallback before giving the copy to
  # either the overseer or the mailbox reader.
  mailbox_root="$(env -i PATH="$PATH" "$BASH" -c '
    . "$1/.agents/skills/mailbox/scripts/lib/common-root.sh" || exit 1
    mailbox_common_root "$2" 2>/dev/null || printf "%s\n" "$2"
  ' _ "$source_repo" "$home_copy")" || stopped home-mailbox-root-unread
  [[ $mailbox_root -ef $home_copy ]] || stopped home-mailbox-outside-copy
  # cp -a keeps links, and lane-mail allows a linked tmp. Check physical
  # paths before either consumer can write, including a mailbox not yet made.
  physical_home="$(realpath -e -- "$home_copy")" || stopped home-mailbox-path-unread
  for scratch in "$home_copy/tmp" "$home_copy/tmp/lane-mail"; do
    physical_scratch="$(realpath -m -- "$scratch")" || stopped home-mailbox-path-unread
    [[ $physical_scratch == "$physical_home/"* ]] || stopped home-mailbox-path-outside-copy
  done
  selftest_overseer "$home_copy" "$home" || stopped overseer-unrecorded
  # The Jarvis session's read before the turn: the read after it hands over
  # only the rows the turn added.
  selftest_mailbox "$source_repo" "$home_copy" >/dev/null || stopped mailbox-unread
fi
satellite_home=""
main_host=""
if [[ $satellite == true ]]; then
  satellite_home="$home/jarvis-satellite"
  main_host="vgs-selftest-main.invalid:$home_copy"
  env -i PATH="$PATH" HOME="$home" git clone -q -- "$home_copy" "$satellite_home" || stopped satellite-not-cloned
  # A delivered forward writes its event under JARVIS_LOG_DIR; outside the
  # sandbox that write fails after delivery, which is no product fault.
  log_dir="$(selftest_log_dir "$satellite_home" "$home")" || stopped satellite-settings-unread
  [[ $log_dir == "$sandbox"/* ]] || refuse "argument=--home reason=log-dir-outside-sandbox value=$log_dir"
  satellite_memory="$(selftest_memory_sum "$satellite_home")" || stopped satellite-memory-unread
  # The clone's Jarvis package alone holds the role (main-host --set, its
  # session.py main_host); VGS keeps no copy, as the clone step sets it.
  env -i PATH="$PATH" HOME="$home" XDG_STATE_HOME="$home/.local/state" \
    "$satellite_home/.agents/skills/jarvis/scripts/jarvis-session" main-host --home "$satellite_home" --set "$main_host" >/dev/null ||
    stopped satellite-main-unset
  # The package's ssh call, Forwarder.host in its forward.py, by name off
  # PATH; a real ssh cannot resolve the .invalid name if this is bypassed.
  cat >"$shim/ssh.next" <<SH
#!/usr/bin/env bash
python3 -c 'import json, sys; print(json.dumps(sys.argv[1:]))' "\$@" >>$(printf %q "$sandbox/selftest-ssh.jsonl")
[[ \$# -eq 6 && \$1 == -o && \$2 == BatchMode=yes && \$3 == -o && \$4 == ConnectTimeout=10 && \$5 == vgs-selftest-main.invalid ]] || { echo 'ssh: refused by the self-test stand-in' >&2; exit 255; }
cd "\$HOME" && exec bash -c "\$6"
SH
  chmod 755 "$shim/ssh.next"
  mv -T -- "$shim/ssh.next" "$shim/ssh"
fi
# The settings Jarvis starts with, written while it is still disabled.
# Speech plays to a null sink and never into the feed, and the microphone is
# the feed's source by name, whatever WirePlumber's defaults are.
settings="$(python3 - "$home/.config/vgshell/shell.json" "$brain" "$devices_voice_feed_source" "$home_copy" "$voice" "${voice_account:-}" "$cloned" "$model" "$satellite_home" "$repair" "$skydive_input" <<'PY'
import json, sys
path, brain, microphone, home, voice, voice_account, cloned, model, satellite, repair, skydive = sys.argv[1:]
config = json.load(open(path))
row = {"holdToTalk": False, "brain": brain, "voiceProvider": voice, "microphone": microphone, "speaker": "vgs-smoke-speakers"}
if model:
    row["model"] = model
if repair == "screen" or skydive:
    row["effort"] = "low"
if skydive:
    row["cloudVision"] = "allow"
if cloned == "true":
    row["clonedVoice"] = True
if voice_account:
    row["voiceAccount"] = voice_account
if home:
    row["home"] = home
if satellite:
    row["home"] = satellite
config["plugins"] = [r for r in config["plugins"] if r["id"] != "vgs.jarvis"] + [dict(row, id="vgs.jarvis")]
json.dump(config, open(path, "w"))
print(json.dumps(row))
PY
)" || stopped settings-not-written

status=0
devices_up || status=$?
[[ $status -ne 77 ]] || unavailable devices-unavailable "$devices_state"
[[ $status -eq 0 ]] || stopped devices-failed "$devices_state"
# The feed's two sides are there before Jarvis starts, with no reader yet.
selftest_wait 10 absent=recorder devices_voice_feed_state || stopped no-voice-feed "$reading"
if [[ $hears_here == true ]]; then
  devices_voice_feed_default || stopped no-voice-feed default-failed
  selftest_wait 10 "$devices_voice_feed_source" devices_voice_feed_default_source || stopped no-voice-feed "default=$reading"
fi
if [[ -n $repair ]]; then
  : >"$sandbox/selftest-brain.jsonl"
  if [[ $repair == screen ]]; then selftest_repair_wallpaper; fi
  selftest_repair_account
fi
brain_trace="$sandbox/selftest-brain.jsonl"
if [[ -n $skydive_input ]]; then
  brain_trace="$sandbox/skydive-brain.jsonl"
  skydive_words=("${account_word[@]}" "VGS_JARVIS_TRACE=$brain_trace")
  start_shell "$repo" "$sandbox/selftest-shell.log" bar "${skydive_words[@]}" || stopped shell-not-started
else
  start_shell "$repo" "$sandbox/selftest-shell.log" bar "${account_word[@]}" "VGS_JARVIS_TRACE=$sandbox/selftest-brain.jsonl" || stopped shell-not-started
fi
if [[ -n $repair ]]; then exec {repair_account_fd}<&-; fi
# The owner's microphone, speakers and buses stay out of reach: the guard
# reads the shell every Jarvis process descends from.
guard="$(devices_guard "$shell_qs_pid")" || stopped device-guard unreadable
[[ $guard == inside ]] || stopped device-guard "$guard"

if [[ $repair == screen ]]; then
  [[ $(ipc shell setPluginEnabled vgs.themes true) == ok ]] || stopped themes-not-enabled
  selftest_wait 20 "$home/.config/vgshell/backgrounds/repair.png ready" background_image_on "$screen_name" ||
    stopped wallpaper-not-drawn
  selftest_wait 10 '2880x1800 scale=2' mode_scale_of "$screen_name" || stopped output-mode-wrong
elif [[ $repair == fault ]]; then
  [[ $(ipc shell setPluginEnabled vgs.agent-debug true) == ok ]] || stopped agent-debug-not-enabled
  selftest_wait 10 True record_exists vgs.agent-debug || stopped agent-debug-not-ready
fi

# Enabled as a user enables it, so the core places its widget in the bar.
reply="$(ipc shell setPluginEnabled vgs.jarvis true)" || reply=unread
[[ $reply == ok ]] || stopped jarvis-not-enabled "$reply"
bar="$(bar_key)" || stopped bar-unread
daemon_applied() { ipc smoke jarvisProcess | selftest_daemon "$settings"; }
widget_state() { ipc smoke readInstance "$bar" vgs.jarvis view | py_reply 'import json,sys; print(json.load(sys.stdin)["state"])'; }
traced() { ipc smoke jarvisTrace | selftest_last "$1"; }
# The trace starts before the waits, so the record holds every widget state
# of the start.
[[ $(ipc smoke beginJarvisTrace "$bar") == ok ]] || stopped trace-not-started
# The sidecar loads its models before the gate comes up: LocalSpeech.js
# gives it 60 s, and this wait bounds that and the account check.
selftest_wait 120 applied daemon_applied || stopped_gate not-ready "$reading"
selftest_wait 120 ready widget_state || stopped_gate not-ready "widget=$reading"
speaker_capture="$sandbox/selftest-speaker.jsonl"
devices_speaker_record "$speaker_capture"
speaker_state() { [[ -s $speaker_capture ]] && echo ready || echo waiting; }
selftest_wait 10 ready speaker_state || stopped speaker-capture-not-started
if [[ $satellite == true ]]; then
  # A brain keeps the tools it started with, so the input waits until the
  # main's reading names a satellite and fleet.forward is offered. A
  # recovery bound for a reading that never comes, not a measured latency.
  main_reach() { ipc smoke jarvisProcess | py_reply 'import json,sys; print((json.load(sys.stdin)["status"].get("mainReach") or {}).get("kind", "none"))'; }
  selftest_wait 60 satellite main_reach || stopped_gate satellite-not-ready "reach=$reading"
fi

input_started_ms=""
speech_end_ms=""
selftest_dictation_daemon="$sandbox/selftest-dictation-daemon.jsonl"
selftest_dictation_recordings="$sandbox/selftest-dictation-recordings.jsonl"
selftest_dictation_unread="$sandbox/selftest-dictation-unread"
: >"$selftest_dictation_daemon"
: >"$selftest_dictation_recordings"
: >"$selftest_dictation_unread"
record_kind="$input_kind"
record_value="$input_value"
if [[ -n $skydive_input ]]; then
  skydive_turns
  devices_speaker_stop || stopped speaker-capture-not-stopped
  python3 -I "$skydive_fixture.py" verdict "$out/results.jsonl" "$sandbox/plan" || exit 1
  selftest_voxtype_models_kept || stopped voxtype-models-unread
  [[ ! -s $auth_log && $failures -eq 0 ]] || stopped sandbox-checks-failed
  exit 0
fi
if ((talk_repeat > 0)); then
  status=0
  talk_run || status=$?
  selftest_voxtype_models_kept || stopped voxtype-models-unread
  [[ ! -s $auth_log && $failures -eq 0 ]] || stopped sandbox-checks-failed
  exit "$status"
fi
selftest_open "$input_kind" "$input_value" "${wav:-}" "$input_tail"

turn=waiting
answered=false
turn_until=$((SECONDS + 300))
while ((SECONDS < turn_until)); do
  turn="$(ipc smoke jarvisTrace | selftest_turn)" || turn=unread
  selftest_dictation_sample "$(( $(now_ms) - input_started_ms ))" "$selftest_dictation_daemon" "$selftest_dictation_recordings" "$selftest_dictation_unread"
  [[ $turn != ended=* ]] || break
  if [[ $turn == confirming && -n $repair && $answered == false ]]; then
    selftest_repair_permission
    answered=true
  fi
  if [[ $turn == confirming && $confirm == key ]]; then
    request="$(ipc smoke jarvisProcess | selftest_shown)" || request=none
    selftest_confirm "$draw_ms" "$(now_ms)" "$request"
  fi
  sleep 0.2
done
phase="$(traced phase)" || phase=unread
fault="$(ipc smoke jarvisProcess | py_reply 'import json,sys; d=json.load(sys.stdin)["status"].get("detail"); print(d["state"]["fault"].get("reason", "") if d else "")')" || fault=unread
if [[ $repair == screen ]]; then
  selftest_repair_picture || stopped picture-failed
elif [[ $repair == fault && $turn == ended=error ]]; then
  selftest_repair_fault
fi
# Close through Talk so the record ends after capture teardown.
ipc smoke invokeInstance service vgs.jarvis intent talk-down >/dev/null || stopped talk-not-sent
ipc smoke invokeInstance service vgs.jarvis intent talk-up >/dev/null || stopped talk-not-sent
window_end_ms="$(now_ms)"
selftest_dictation_sample "$(( window_end_ms - input_started_ms ))" "$selftest_dictation_daemon" "$selftest_dictation_recordings" "$selftest_dictation_unread"
selftest_wait 10 idle traced phase || true
devices_speaker_stop || stopped speaker-capture-not-stopped
speaker_sounds="$(devices_speaker_sounds "$speaker_capture")" || speaker_sounds='[]'
audio_json="$(selftest_audio_record "$speaker_sounds" "$speech_end_ms" "$window_end_ms")" || stopped audio-unread
dictation_json="$(selftest_dictation_record "$selftest_dictation_daemon" "$selftest_dictation_recordings" "$selftest_dictation_unread")" || stopped dictation-unread
ipc smoke jarvisTrace >"$sandbox/selftest-trace.json" || stopped trace-unread
sidecar_json="$(selftest_sidecar "$home/.local/state/vgshell/jarvis")" || stopped sidecar-unread
satellite_json=null
if [[ $satellite == true ]]; then
  satellite_json="$(selftest_satellite "$satellite_home" "$sandbox/selftest-ssh.jsonl" "$satellite_memory" "$home")" || stopped satellite-unread
fi

selftest_finish "$turn" "$home_sum" "$auth_log" "$failures" "$sandbox/selftest-trace.json" "$home/.local/state/vgshell/jarvis/audit" "$out" \
  "$phase" "$fault" "$record_kind" "$record_value" "$brain" "$home_source" "$voice" false "$confirm" "$source_repo" "$home_copy" "$brain_trace" "$audio_json" "$dictation_json" "$voxtype_models_sum" "$voxtype_models" "$sidecar_json" "$satellite_json"
