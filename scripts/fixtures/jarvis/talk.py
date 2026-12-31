"""The self-test's conversations (jarvis-selftest.sh --talk): what the made
voice says, the sound file of each utterance, and the verdict of a run.

  talk.py phrases            each phrase the voice speaks, one a line
  talk.py turns              each spoken turn: NAME<TAB>SEGMENTS as JSON
  talk.py wav NAME DIR OUT   NAME's sound file from DIR/<phrase number>.wav
  talk.py settled START      from a trace on stdin: settled, waiting or fault
  talk.py verdict TURNS TRACE SOUNDS LOG VOICE   one JSON row a turn

A turn is a list of phrases and, between them, silences in ms. A phrase list
of its own is one microphone segment for a cloud voice's stand-in, since no
pause inside a made phrase reaches the 200 ms that end one.
"""
import array
import json
import re
import sys
import wave

# name, the parts, and the words the one request must hold.
TURNS = {
    "command": (["Scroll down."], ["scroll", "down"]),
    "question": (["What is two plus two?"], ["plus"]),
    "stops-to-think": (["Please tell me in one sentence", 900, "what the moon is made of", 1100, "and how far away it is."],
                       ["sentence", "moon", "away"]),
    "goes-on": (["Tell me about the", 2200, "history of the moon."], ["about", "history", "moon"]),
    "never-goes-on": (["Tell me about the"], ["about"]),
}
# A second voice that never stops, as a television gives, under the request.
ROOM = ["The weather tomorrow is mostly cloudy with rain in the west.", "In other news the city opened a new bridge today."]
ROOM_GAIN = 0.35
NOISE = {"noise": 32, "noise-left": 118}
REPLY_MS = 200  # Jarvis's start and stop sounds are shorter (jarvis-selftest.sh selftest_audio).


def phrases():
    return list(dict.fromkeys([part for parts, _ in TURNS.values() for part in parts if isinstance(part, str)] + ROOM))


def sound(folder, phrase):
    with wave.open(f"{folder}/{phrases().index(phrase)}.wav", "rb") as file:
        rate, data = file.getframerate(), array.array("h", file.readframes(file.getnframes()))
    peak = max(map(abs, data))
    loud = [at for at, value in enumerate(data) if abs(value) > peak * 0.02]
    return rate, data[loud[0]:loud[-1] + 1]


def compose(name, folder, out):
    parts = TURNS["question" if name in NOISE else name][0]
    samples, rate = array.array("h"), 0
    for part in parts:
        if isinstance(part, int):
            samples.extend(array.array("h", bytes(2 * (rate * part // 1000))))
        else:
            rate, spoken = sound(folder, part)
            samples.extend(spoken)
    if name in NOISE:
        room = array.array("h")
        for phrase in ROOM:
            room.extend(sound(folder, phrase)[1])
        lead = rate // 2
        mixed = array.array("h", bytes(2 * rate * NOISE[name]))
        for at in range(len(mixed)):
            value = room[at % len(room)] * ROOM_GAIN + (samples[at - lead] if lead <= at < lead + len(samples) else 0)
            mixed[at] = max(-32768, min(32767, round(value)))
        samples = mixed
    with wave.open(out, "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(rate)
        file.writeframes(samples.tobytes())


def settled(start):
    phases = [e["value"] for e in json.load(sys.stdin) if e["kind"] == "phase" and e["at"] >= start]
    if "error" in phases:
        return "fault"
    return "settled" if "speaking" in phases and phases[-1] == "listening" else "waiting"


def verdict(turns, trace, sounds, log, voice):
    events, spans = json.load(open(trace)), json.loads(open(sounds).read())
    rows = [json.loads(line) for line in open(log)]
    for line in open(turns):
        turn = json.loads(line)
        begin, over, name = turn["start"], turn["settled"], turn["name"]
        during = [e for e in events if begin <= e["at"] <= over]
        heard = list(dict.fromkeys(e["value"]["text"] for e in during if e["kind"] == "caption"
                                   and e["value"]["role"] == "user" and e["value"]["stage"] == "final"))
        asked = [r for r in rows if r["kind"] == "brain" and begin <= r["at"] <= over]
        end = turn.get("end") or None
        first = next((s - end for s, e in spans if end is not None and s >= end and s <= over and e - s >= REPLY_MS), None)
        row = {"voice": voice, "name": name, "run": turn["run"], "heard": heard, "requests": len(asked), "firstSoundMs": first,
               "phases": [[e["at"] - begin, e["value"]] for e in during if e["kind"] == "phase"], **turn.get("facts", {})}
        if name in TURNS or name in ("noise", "over-answer"):
            words = TURNS.get(name, (None, ["plus"]))[1]
            text = re.sub(r"[^a-z ]", "", " ".join(heard).lower())
            row["passed"] = turn["state"] == "settled" and len(heard) == 1 and all(word in text for word in words) and first is not None
        else:
            # What a person can notice once the call ends: words, an answer,
            # or work that goes on. A cloud voice's model starts on the first
            # words and the close cancels it, so its start alone is nothing.
            pressed = turn["pressed"]
            row["passed"] = turn["state"] == "ended" and turn.get("facts", {}).get("pressedIn", "") in ("", name.removeprefix("press-")) \
                and (heard == [] or name in ("press-thinking", "press-speaking")) \
                and not any(r["kind"] == "answered" and pressed < r["at"] <= over for r in rows) \
                and not any(s > pressed + 400 and e - s >= REPLY_MS for s, e in spans if s <= over)
        print(json.dumps(row))


if __name__ == "__main__":
    command, *words = sys.argv[1:]
    if command == "phrases":
        print("\n".join(phrases()))
    elif command == "turns":
        for name, (parts, _) in TURNS.items():
            print(name + "\t" + json.dumps([part for part in parts if isinstance(part, str)]))
    elif command == "wav":
        compose(*words)
    elif command == "settled":
        print(settled(int(words[0])))
    elif command == "verdict":
        verdict(*words)
    else:
        sys.exit(2)
