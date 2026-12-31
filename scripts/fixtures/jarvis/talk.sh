# Sourced by jarvis-selftest.sh only in the --talk mode: whole conversations
# with a made voice, one world for all of them. Each call opens with one
# press of Talk. talk.py holds what is said and judges the run.
# shellcheck shell=bash

talk_port=1234 # LM Studio's own, so the model is a local one Jarvis knows.
talk_fixture="$repo/scripts/fixtures/jarvis/talk"

# talk_accounts TREE VOICE: the stand-in model's account id, then the voice's
# account id and key reference, which names a key no keyring holds.
talk_accounts() { # TREE VOICE
  env -i PATH="$PATH" HOME="$HOME" "$selftest_node" - "$1" "$2" "http://127.0.0.1:$talk_port" <<'JS'
    const path = require("node:path");
    const [tree, voice, origin] = process.argv.slice(2);
    require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Core.js")).use(tree);
    const load = name => require(path.join(tree, "shell/plugins/vgs.jarvis/backend", name));
    const { Accounts } = load("Accounts.js");
    const { PROVIDERS } = require(path.join(tree, "shell/plugins/vgs.jarvis/AccountProviders.js"));
    const judge = new Accounts(path.join(process.env.HOME, "unused"), { PATH: process.env.PATH, HOME: process.env.HOME });
    const model = PROVIDERS.find(row => row.id === "lm-studio");
    console.log(judge.account(model, "local", { kind: "found" }, { kind: "local", origin: model.origin }).id);
    const provider = { realtime: "openai", gemini: "gemini", elevenlabs: "elevenlabs" }[voice];
    if (provider === undefined) console.log("local");
    else {
        const reference = load("Secrets.js").ownReference(provider, "self-test", origin);
        console.log(["keyring", judge.account(PROVIDERS.find(row => row.id === provider), "self-test", { kind: "found" },
            { kind: "keyring", reference }).id, JSON.stringify(reference)].join("\t"));
    }
JS
}

# talk_prepare: the sandbox's plugin copy speaks to the stand-ins, its key
# lookups get a word that is no key, and the made voice speaks each phrase.
talk_prepare() {
  python3 - "$repo/shell/plugins/vgs.jarvis/backend/Providers.js" "$talk_port" <<'PY' || stopped talk-providers
import sys
path, port = sys.argv[1:]
text = open(path).read()
for old, new in (("wss://api.openai.com/v1/realtime", f"ws://127.0.0.1:{port}/v1/realtime"),
                 ("wss://generativelanguage.googleapis.com/ws/", f"ws://127.0.0.1:{port}/ws/"),
                 ("https://api.elevenlabs.io", f"http://127.0.0.1:{port}")):
    assert text.count(old) == 1, old
    text = text.replace(old, new)
open(path, "w").write(text)
PY
  if [[ $voice != local ]]; then
    selftest_keys_save "$source_repo" "$home/.local/state/vgshell/jarvis" "$voice_reference" >"$sandbox/selftest-lookups" || stopped keys-not-saved
    sentinel_stand_over "$shim/secret-tool" <<SH || stopped secret-tool-not-stood-over
#!/usr/bin/env bash
asked="\$(IFS=\$'\x1f'; printf '%s' "\$*")"
while IFS= read -r own; do
  [[ \$asked != lookup\$'\x1f'"\$own" ]] || { printf stand-in; exit 0; }
done <$(printf %q "$sandbox/selftest-lookups")
exec $(printf %q "$(sentinel_saved "$shim/secret-tool")") "\$@"
SH
  fi
  local phrase number=0
  mkdir -p -- "$sandbox/talk"
  tts_voice="$(selftest_tts_voice "$plugin" "$local_marker")" || stopped tts-voice-unread
  while IFS= read -r phrase; do
    selftest_speak "$plugin" "$local_root" "$tts_voice" "$phrase" "$sandbox/talk/$number.wav" || stopped tts-failed
    number=$((number + 1))
  done < <(python3 "$talk_fixture.py" phrases)
  for phrase in command question stops-to-think goes-on never-goes-on noise noise-left; do
    python3 "$talk_fixture.py" wav "$phrase" "$sandbox/talk" "$sandbox/talk/$phrase.wav" || stopped talk-sound "name=$phrase"
  done
  echo 400 >"$sandbox/talk/segments.answer"
  : >"$sandbox/talk/log" >"$sandbox/talk/segments" >"$sandbox/talk/turns"
  spawn "$sandbox/talk/server.log" "${shell_env[@]}" "$selftest_node" "$talk_fixture-server.js" "$talk_port" "$sandbox/talk/segments" "$sandbox/talk/log"
  selftest_wait 10 ready talk_server || stopped talk-server-not-ready
}
talk_server() { [[ -s $sandbox/talk/log ]] && echo ready || echo waiting; }

talk_state() { # REGION [FIELD]
  ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
print("none" if d is None else d["phase"] if sys.argv[1]=="phase" else d["state"][sys.argv[1]]["kind"])' "$1"
}
talk_press() {
  ipc smoke invokeInstance service vgs.jarvis intent talk-down >/dev/null && ipc smoke invokeInstance service vgs.jarvis intent talk-up >/dev/null || stopped talk-not-sent
}
talk_open() {
  talk_press
  selftest_wait 30 listening talk_state phase || stopped microphone-not-open "phase=$reading"
  selftest_wait 10 ready devices_voice_feed_state || stopped no-voice-feed "$reading"
}
# The one end of a call: a press unless it has ended, then the time in which
# Session takes a next press for a bounce (Session.TOGGLE_DEBOUNCE_MS).
talk_close() {
  [[ $(talk_state conversation) == ended ]] || talk_press
  selftest_wait 5 ended talk_state conversation || stopped call-not-closed "conversation=$reading"
  sleep 1
}
talk_segments() { # NAME: the words the stand-in voice hears next
  python3 "$talk_fixture.py" turns | python3 -c 'import json,sys
rows=dict(line.rstrip("\n").split("\t") for line in sys.stdin)
print("\n".join(json.loads(rows[sys.argv[1]])))' "$1" >"$sandbox/talk/segments"
}
talk_settled() { ipc smoke jarvisTrace | python3 "$talk_fixture.py" settled "$1"; }
talk_row() { # JSON words for one turn's record
  python3 -c 'import json,sys
row={}
for word in sys.argv[1:]:
    key,value=word.split("=",1)
    row[key]=json.loads(value) if value[:1] in "{[-0123456789" else value
print(json.dumps(row))' "$@" >>"$sandbox/talk/turns"
}
# One request and its answer, in an open call.
talk_turn() { # NAME RUN
  local start end state=timeout
  talk_segments "$1"
  # A person answers once the microphone is open again. Speech that began
  # over a closed one is no request (docs/architecture/jarvis.md).
  selftest_wait 10 listening talk_state phase || stopped microphone-not-open "phase=$reading"
  sleep 1
  start="$(now_ms)"
  devices_voice_feed "$sandbox/talk/$1.wav" || stopped no-voice-feed player-failed
  end="$(now_ms)"
  if selftest_wait 25 settled talk_settled "$start"; then state=settled; else state="$reading"; fi
  talk_row "name=$1" "run=$2" "start=$start" "end=$end" "settled=$(now_ms)" "state=$state"
}
# A press in PHASE closes the call and nothing more is heard or said.
talk_press_in() { # PHASE RUN
  local start pressed state=timeout until=$((SECONDS + 20)) phase
  talk_open
  talk_segments question
  [[ $1 != thinking ]] || echo 4000 >"$sandbox/talk/segments.answer"
  start="$(now_ms)"
  [[ $1 == listening ]] || devices_voice_feed "$sandbox/talk/question.wav" || stopped no-voice-feed player-failed
  while ((SECONDS < until)); do
    phase="$(talk_state phase)" || phase=unread
    [[ $phase != "$1" ]] || break
  done
  pressed="$(now_ms)"
  talk_press
  if selftest_wait 5 ended talk_state conversation; then state=ended; fi
  sleep 4
  talk_row "name=press-$1" "run=$2" "start=$start" "pressed=$pressed" "settled=$(now_ms)" "state=$state" "facts={\"pressedIn\": \"$phase\"}"
  echo 400 >"$sandbox/talk/segments.answer"
  talk_close
}
# A second voice that never stops: Send comes, and either sends or is left.
talk_noise() { # NAME RUN
  local start offered="" pressed=0 end=0 state=timeout feed send=0
  talk_open
  talk_segments question
  start="$(now_ms)"
  devices_voice_feed "$sandbox/talk/$1.wav" & feed=$!
  if selftest_wait 25 unbroken talk_state sound; then
    offered=$(($(now_ms) - start))
    sleep 1
    send="$(ipc smoke layerItemsWith vgs.jarvis RowButton label Send)" || send=0
    if [[ $1 == noise ]]; then
      end="$(now_ms)"
      ipc smoke invokeInstance service vgs.jarvis intent send >/dev/null || stopped send-not-sent
      if selftest_wait 20 settled talk_settled "$end"; then state=settled; else state="$reading"; fi
    else
      if selftest_wait 110 ended talk_state conversation; then state=ended; fi
      pressed="$(now_ms)"
    fi
  fi
  talk_row "name=$1" "run=$2" "start=$start" "end=$end" "pressed=$pressed" "settled=$(($(now_ms) + 1500))" "state=$state" \
    "facts={\"sendOfferedMs\": ${offered:-null}, \"sendButtons\": $send, \"endedMs\": $((pressed ? pressed - start : 0))}"
  wait "$feed" || true
  talk_close
}
# Words over a playing answer, where cancellation of the echo allows it.
talk_over() { # RUN
  local start end state=timeout
  talk_open
  if [[ $(talk_state duplex) == full ]]; then
    talk_segments question
    devices_voice_feed "$sandbox/talk/question.wav" || stopped no-voice-feed player-failed
    selftest_wait 15 speaking talk_state phase || true
    talk_segments question
    start="$(now_ms)"
    devices_voice_feed "$sandbox/talk/question.wav" || stopped no-voice-feed player-failed
    end="$(now_ms)"
    if selftest_wait 25 settled talk_settled "$end"; then state=settled; else state="$reading"; fi
    talk_row name=over-answer "run=$1" "start=$start" "end=$end" "settled=$(now_ms)" "state=$state"
  else
    printf 'selftest: over-answer not possible: the microphone closes while Jarvis speaks\n'
  fi
  talk_close
}

talk_calls() {
  local run name
  for ((run = 1; run <= talk_repeat; run++)); do
    if [[ $talk_part == press ]]; then
      for name in listening sending thinking speaking; do talk_press_in "$name" "$run"; done
      continue
    fi
    talk_open
    for name in command question stops-to-think goes-on never-goes-on; do talk_turn "$name" "$run"; done
    talk_close
    for name in listening sending thinking speaking; do talk_press_in "$name" "$run"; done
    talk_noise noise "$run"
    talk_over "$run"
  done
  [[ $talk_part == press ]] || talk_noise noise-left 1
}
# A stop ends the calls alone, so the turns already held keep their verdict.
talk_run() {
  local halted=0
  (talk_calls) || halted=1
  devices_speaker_stop || stopped speaker-capture-not-stopped
  mkdir -p -- "$out"
  ipc smoke jarvisTrace >"$out/trace.json" || stopped trace-unread
  devices_speaker_sounds "$speaker_capture" >"$out/sounds.json" || stopped audio-unread
  cp -- "$sandbox/talk/log" "$out/stand-ins.jsonl"
  cp -- "$sandbox/talk/turns" "$out/turns.jsonl"
  python3 "$talk_fixture.py" verdict "$out/turns.jsonl" "$out/trace.json" "$out/sounds.json" "$out/stand-ins.jsonl" "$voice" >"$out/results.jsonl" || stopped talk-verdict
  python3 -c 'import json,sys
rows=[json.loads(line) for line in open(sys.argv[1])]
bad=[row["name"] for row in rows if not row["passed"]]
print("selftest=talk turns=%d failed=%d%s stopped=%s record=%s" % (len(rows), len(bad), " names=" + ",".join(bad) if bad else "", sys.argv[2], sys.argv[1]))
sys.exit(1 if bad or sys.argv[2] != "0" else 0)' "$out/results.jsonl" "$halted"
}
