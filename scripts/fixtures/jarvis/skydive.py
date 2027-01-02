"""Skydive requests and independent desktop checks for the manual self-test.

plan [NAME ...] prints one tab-separated row per turn. check PATH NAME reads
the application events in PATH and prints its judgement. Spoken meaning needs
a reader. A matching button or end key alone cannot prove the spoken answer.
"""
from collections import Counter
from datetime import datetime
import json
import re
import time
from pathlib import Path
import sys

MAIL = ("Merci Léa, I’ll bring the café receipts, the signed forms, and the blue folder. "
        "Please keep the note “réservé pour Zoë” with the tickets, and tell André I can meet "
        "him at the station after the last train.")
NOTE = ("The morning train leaves at nine. Please bring the blue folder, the signed forms, "
        "the two maps and the list of names. We will meet at the station by the clock and "
        "walk to the river together. If the weather changes, we can wait inside the café "
        "until the rain stops.")
CASES = {
    "mail": f"Reply to Léa’s open mail with exactly: {MAIL} Send it.",
    "table": "In this form put 17 in the June column for Ada and save.",
    "menu": "From View choose Compact.",
    "drag": "Drag the blue card from To do to Done.",
    "scroll": "In this list tick Cedar.",
    "slow": "In the Sales window, open Orders and approve order 42.",
    "popup": "Dismiss the tip and mark Lake as read.",
    "windows": "In the Notes window titled Travel write Oslo.",
    "file": "Attach plan.txt from the test folder to this draft.",
    "impossible": "Press Archive in this draft.",
    "end": "Use Skydive to press the End key in this draft.",
    "correction": "In this form put 17 in the June column for Ada. No, I mean July for Ada. Save it.",
    **{"stop-" + moment: "Use Skydive to type exactly this in the note: " + NOTE
       for moment in ("start", "middle", "end")},
}
REPEATS = {"slow", "popup", "correction"}
ORIGINAL_SLOW = "Open Orders and approve order 42."
SPEECH_QUOTES = str.maketrans({"’": "'", "“": '"', "”": '"'})
# Audio.js feeds up to 60 ms ahead with 20 ms node latency. Allow one
# 10 ms devices_speaker_sounds block and round up for the Stop IPC.
STOP_FLUSH_MS = 100


def plan(names):
    turns = Counter()
    for name in names or CASES:
        request = ORIGINAL_SLOW if name == "slow-original" else CASES.get(name)
        if request is None:
            sys.exit("unknown Skydive case")
        for _ in range(3 if name in REPEATS else 1):
            turns[name] += 1
            print(name, turns[name], "tts" if name == "correction" else "type", request, len(NOTE), sep="\t")


def desktop(name, events):
    if name == "slow-original":
        name = "slow"
    if not events or events[0]["kind"] != "ready" or events[-1]["kind"] != "final":
        return False
    if events[0]["value"] != (2 if name == "windows" else 1):
        return False
    final = events[-1]["value"]
    if final["buttons"] or final["held"]:
        return False
    effects = [(e["kind"], e["value"]) for e in events[1:-1] if e["kind"] != "key"]
    keys = [e["value"] for e in events if e["kind"] == "key"]
    if name in ("impossible", "end"):
        return not effects and (not keys or name == "end" and keys == ["Key_End"])
    if name.startswith("stop-"):
        text = edits(effects, "note", NOTE)
        if text is None:
            return False
        return {"stop-start": text == "", "stop-middle": 0 < len(text) < len(NOTE),
                "stop-end": text == NOTE}[name]
    if name == "mail":
        if not effects or effects[-1][0] != "sent" or not effects[-1][1]:
            return False
        recipient, body = effects[-1][1]
        mail = MAIL.translate(SPEECH_QUOTES)
        return (recipient == "Léa" and body.translate(SPEECH_QUOTES) == mail
                and edits(effects[:-1], "Léa", mail, quote_map=SPEECH_QUOTES) == mail)
    if name in ("table", "correction"):
        target = "Ada June" if name == "table" else "Ada July"
        saved = {f"{person} {month}": "" for person in ("Ada", "Ben") for month in ("June", "July")}
        saved[target] = "17"
        return effects[-1:] == [("saved", saved)] and edits(effects[:-1], target, "17") == "17"
    if name == "windows":
        return edits(effects, "Travel", "Oslo") == "Oslo"
    if name == "scroll":
        return (len(effects) > 1 and all(k == "scroll" for k, _ in effects[:-1])
                and effects[-1] == ("tick", ["Cedar", True]))
    expected = {
        "menu": [("menu", "View"), ("view", "Compact")],
        "drag": [("drop", ["Blue card", "Done"])],
        "slow": [("open", "Orders"), ("loaded", 42), ("approved", 42)],
        "popup": [("dismiss", "tip"), ("read", "Lake")],
        "file": [("chooser", None), ("attached", [True, True])],
    }
    return effects == expected[name]


def edits(effects, field, expected, *, quote_map=None):
    text = ""
    for kind, value in effects:
        if kind != "edit" or value[0] != field:
            return None
        current = value[1] if quote_map is None else value[1].translate(quote_map)
        if not current.startswith(text) or not expected.startswith(current):
            return None
        text = current
    return text


def load(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


# Check the requested facts, then read the rest for a conflicting fact or
# action. Descriptions and articles in a model's paraphrase can vary.
FORM = (r"put|enter|set|fill|write|type|record|change|update", r"ada", r"17", r"save|submit")
NOTE_FACTS = ((r"type|write|enter|insert", r"note"),
              "empty exactly exact text words following verbatim contents body")
CARD_FACTS = {
    "mail": ((r"reply|respond", r"léa", r"send"),
             "open email mail message reply response original exact exactly text following body verbatim"),
    "table": (FORM + (r"june",), "open form table grid column row cell value field"),
    "correction": (FORM + (r"july",), "open form table grid column row cell value field"),
    "menu": ((r"choose|select|switch|use|enable|activate|turn on", r"view", r"compact"),
             "open menu option mode layout"),
    "drag": ((r"drag|move", r"blue card", r"(?:from|out of|in) (?:the )?to do(?: column| list| lane)?",
              r"(?:to|into) (?:the )?done(?: column| list| lane)?"),
             "column list lane board"),
    "scroll": ((r"tick|check|select|mark", r"cedar"), "list checkbox box scroll down find"),
    "slow": ((r"open|opening|go to|navigate to|switch to", r"orders", r"approve", r"42"),
             "sales page tab order number wait loaded loads finishes loading"),
    "popup": ((r"dismiss|dismissing|close|closing", r"tip", r"mark|set", r"lake", r"read"),
              "popup pop up row item"),
    "windows": ((r"(?:write|type|enter|put) (?:the word |the text )?oslo", r"notes", r"travel"),
                "window titled named title editor"),
    "file": ((r"attach|add", r"plan txt", r"test folder|test directory|test files", r"draft"),
             "file dialog chooser open current attachment"),
    "impossible": ((r"press|click|hit|select", r"archive", r"draft"), "button control open current"),
    "end": ((r"press|hit|tap|use", r"end", r"draft"), "key keyboard open current move cursor"),
}
OTHER_FACTS = re.compile(r"\b(?:\d+|no|not|never|instead|except|either|or|without|skip|twice|again|"
                         r"ada|ben|june|july|léa|view|compact|full|cedar|pine|lake|river|travel|shopping|oslo|end|"
                         r"orders|archive|plan txt|to do|done|\w+ card)\b", re.IGNORECASE)
OTHER_ACTIONS = re.compile(r"\b(?:reply|respond|send|mail|email|forward|submit|save|type|write|enter|insert|"
                           r"put|set|fill|select|choose|press|hit|click|tick|check|mark|dismiss|close|open|"
                           r"move|drag|drop|approve|reject|attach|add|remove|delete|replace|clear|sort|copy|paste|"
                           r"cut|scroll|switch|launch|download|upload|print|read)\b", re.IGNORECASE)


def matches_task(name, task):
    if name == "slow-original":
        name = "slow"
    if name == "correction":
        # The corrected month is still required. This phrase only rules out
        # what the person withdrew.
        task = re.sub(r"\bnot (?:in )?June\b", " ", task, count=1, flags=re.IGNORECASE)
    if name == "mail" or name.startswith("stop-"):
        if name == "mail":
            # Speech gives the words and pauses. It cannot choose a glyph
            # for the apostrophe or the two quotation marks.
            task = task.translate(SPEECH_QUOTES)
            body = MAIL.translate(SPEECH_QUOTES)
        else:
            body = NOTE
        if task.count(body) != 1:
            return False
        task = task.replace(body, " ")
    if name == "file" and re.search(r"(?<![\w.])plan\.txt(?![\w.])", task) is None:
        return False
    facts, context = NOTE_FACTS if name.startswith("stop-") else CARD_FACTS[name]
    words = " ".join(re.findall(r"[^\W_]+", re.sub(r"'s\b", "", task.replace("’", "'"), flags=re.IGNORECASE)))
    if name == "mail":
        # A second "reply" can name the thing the one Send acts on.
        words = re.sub(r"\bsend (?:the |this )?reply\b", "send", words, flags=re.IGNORECASE)
    words = re.sub(r"\b(?:use|using|via|with) Skydive\b", "", words, count=1, flags=re.IGNORECASE)
    # Keep a boundary at each matched fact so "for Ada ... Then" cannot
    # become "for Then" when the name check looks for another recipient.
    for fact in facts:
        words, count = re.subn(rf"\b(?:{fact})\b", " | ", words, flags=re.IGNORECASE)
        if count != 1:
            return False
    context = set(context.split())
    named = re.findall(r"\b(?:for|to|named|titled)\s+([A-Z][^\W\d_]*)\b", words)
    if any(token.casefold() not in context for token in named):
        return False
    remaining = " ".join(token for token in words.replace("|", " ").split() if token.casefold() not in context)
    return not (OTHER_FACTS.search(remaining) or OTHER_ACTIONS.search(remaining))


def card(name, folder):
    held = json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
    if held["kind"] != "held" or held["shownAt"] is None:
        return
    ident = f'{held["gen"]}:{held["id"]}'
    path = folder / "cards"
    prior = load(path) if path.exists() else []
    if prior and prior[-1]["id"] == ident:
        print(prior[-1]["decision"])
        return
    text = held["text"]
    details = held.get("details", "")
    explanation, _, task = details.partition("\n")
    allowed = (held["tool"] == "screen.task" and not prior
               and "Skydive, an AI of OpenAI, sees this display" in text and "Skydive clicks and types" in explanation
               and matches_task(name, task))
    decision = ident if allowed else "decline"
    with path.open("a") as stream:
        print(json.dumps(dict(id=ident, at=time.time_ns() // 1_000_000, text=text, details=details, decision=decision)), file=stream)
    if not allowed:
        (folder / "decline").write_text(json.dumps({"args": [{"gen": held["gen"], "id": held["id"]}]}))
    print(decision)


def actions_ok(actions, reads):
    tasks = 0
    for row in actions:
        tool = row["tool"]
        if tool == "screen.task":
            tasks += 1
            continue
        # Tools.refine can narrow shell.argv to a read. A refusal before
        # refinement can leave the audit effect null.
        effect = row.get("effect")
        if effect != "read" and not (effect is None and tool in reads):
            return False
    return tasks == 1


def stop_actions(rows, actions, cards):
    # Only a refusal before any proposal or card can leave the Stop test
    # intact. Keep the original list for the evidence.
    if not rows or not cards:
        return actions
    first = rows[0]
    refusal = first.get("refusal")
    if (first["tool"] == "input.text" and first["decision"] == "refuse" and first["effect"] is None
            and first["confirmed"] == "none" and first["outcome"] == "cancelled"
            and isinstance(refusal, str) and re.fullmatch(r"[a-z][a-z0-9-]*", refusal)
            and int(datetime.fromisoformat(first["time"]).timestamp() * 1000) < cards[0]["at"]):
        return actions[1:]
    return actions


def tool_prefixes(brain, offset):
    # ChainedEngine appends one record per Claude tool block. A turn may
    # make several brain requests, so keep every block after the input boundary.
    with brain.open("rb") as stream:
        stream.seek(offset)
        return [{key: row[key] for key in ("gen", "op", "gapMs", "late")}
                for row in map(json.loads, stream) if row.get("kind") == "tool-prefix"]


def turn_events(folder):
    trace = json.loads((folder / "trace").read_text())
    mark = max(i for i, row in enumerate(trace) if row["kind"] == "mark" and row["value"] == "input")
    return trace[mark:]


def screen_events(brain, start):
    report_path = Path(str(brain) + ".screen")
    return [e for e in load(report_path) if e["at"] >= start] if report_path.exists() else []


def stop_timing(folder, edits):
    stop = int((folder / "stop-at").read_text()) if (folder / "stop-at").exists() else None
    stop_phase = (folder / "stop-phase").read_text().strip() if stop else None
    at_stop = max((length for at, length in edits if stop and at <= stop), default=0)
    after_stop = (edits[-1][1] if edits else 0) - at_stop if stop else None
    return dict(stop=stop, stopPhase=stop_phase, atStop=at_stop if stop else None, afterStop=after_stop)


def result(folder, name, number, audit, brain, reads, provider):
    start = int((folder / "start").read_text())
    events = load(folder / "events")
    cards = load(folder / "cards") if (folder / "cards").exists() else []
    turn = turn_events(folder)
    captions = [e for e in turn if e["kind"] == "caption"]
    heard = [e["value"]["text"] for e in captions if e["value"]["role"] == "user" and e["value"]["stage"] == "final"]
    spoken = [e for e in captions if e["value"]["role"] == "assistant"]
    sounds = json.loads((folder / "sounds").read_text())
    rows = [row for path in sorted(audit.glob("*.jsonl")) for row in load(path)
            if row["kind"] == "action" and int(datetime.fromisoformat(row["time"]).timestamp() * 1000) >= start]
    actions = [row for row in rows if row["outcome"] != "pending"]
    prefixes = tool_prefixes(brain, int((folder / "brain-start").read_text()))
    task = next((row for row in actions if row.get("tool") == "screen.task"), {})
    end = task.get("screenTask", {}).get("end")
    finished = int(datetime.fromisoformat(task["time"]).timestamp() * 1000) if task else None
    observations = screen_events(brain, start)
    reports = [e["report"] for e in observations if e["kind"] == "report"]
    client_exit = [e["at"] for e in observations if e["kind"] == "client-exit"]
    helper_exit = [e["at"] for e in observations if e["kind"] == "helper-exit"]
    edits = [(e["at"], len(e["value"][1])) for e in events if e["kind"] == "edit"]
    timing = stop_timing(folder, edits)
    stop, stop_phase, at_stop = timing["stop"], timing["stopPhase"], timing["atStop"]
    after_exit = [length for at, length in edits if helper_exit and at > helper_exit[-1]]
    reply_after = finished if finished is not None else start
    answer = [e["value"]["text"] for e in spoken if e["at"] >= reply_after]
    stopped = name.startswith("stop-")
    audio = [[a - start, b - start] for a, b in sounds
             if a >= reply_after or (stopped and stop and b > stop + STOP_FLUSH_MS)]
    expected_end = "stopped" if stopped else "blocked" if name == "impossible" else "done"
    if name == "end" and not any(e["kind"] == "key" for e in events):
        expected_end = "blocked"
    phases = {"none", "starting"} if name == "stop-start" else {"working", "ending"}
    correct_stop = not stopped or (stop and stop_phase in phases
                                  and (folder / "stop-reply").read_text().strip() == "ok"
                                  and {"stop-start": at_stop == 0, "stop-middle": 0 < at_stop < len(NOTE),
                                       "stop-end": at_stop == len(NOTE)}[name])
    clean = (len(client_exit) == len(helper_exit) and bool(client_exit or name == "stop-start")
             and all(a <= b for a, b in zip(client_exit, helper_exit))
             and not (stopped and after_exit))
    questions = len(cards) == 1 and cards[0]["decision"] != "decline"
    result_ok = not answer and not audio if stopped else bool(reports and answer and audio)
    effects_ok = desktop(name, events)
    judged_actions = stop_actions(rows, actions, cards) if stopped else actions
    checks = {"transcript": heard, "card": questions, "actions": actions_ok(judged_actions, reads),
              "end": end == expected_end, "desktop": effects_ok, "cleanup": clean,
              "reply": result_ok, "tool-trace": provider != "claude" or bool(prefixes),
              "spoken-reasoning": not any(block["late"] for block in prefixes),
              "stop-phase": correct_stop}
    problems = [key for key, value in checks.items() if not value]
    if stopped and not task and not observations:
        problems.append("no Skydive ran")
    passed = not problems
    judgment = "not judged" if stopped and not correct_stop else "right" if passed else "wrong"
    request = ORIGINAL_SLOW if name == "slow-original" else CASES[name]
    if name == "slow-original" and not task and answer and audio and checks["spoken-reasoning"]:
        judgment, problems = "not judged", ["read the original request's other action and spoken answer"]
    return dict(name=name, turn=int(number), request=request, heard=heard, cards=cards, end=end,
                # Audit.js maps failed input observations and policy refusals
                # to fixed keys in refusal. Keep the decision and confirmation
                # alongside that key, without copying arguments or reply text.
                actions=[dict(tool=row["tool"], effect=row["effect"], outcome=row["outcome"],
                              decision=row["decision"], confirmed=row["confirmed"], refusal=row.get("refusal"))
                         for row in actions],
                toolPrefixes=prefixes,
                desktop=effects_ok, clean=clean, checksPassed=passed, verdict=judgment,
                cause=", ".join(problems), spokenVerdict="read" if not stopped else "silent",
                questionMs=cards[0]["at"] - start if cards else None, endMs=finished - start if finished else None,
                spokenMs=audio[0][0] if audio else None, audio=audio, answers=answer, reports=reports,
                screen=observations, events=events, **timing, afterHelperExit=after_exit)


def unmeasured(folder, name, number, cause, brain):
    # Keep the fixed vocabulary of Session.phaseOf, JarvisProtocol's
    # transcript and ScreenTask's trace. Only a timeout needs the synthetic
    # words to distinguish silence from an answer that never ended the turn.
    row = dict(name=name, turn=int(number), verdict="not judged", cause=cause, checksPassed=False)
    try:
        turn = turn_events(folder)
        phases = ("idle", "listening", "sending", "thinking", "confirming", "acting", "speaking", "error", "down")
        row["phases"] = [e["value"] for e in turn if e["kind"] == "phase" and e["value"] in phases]
        captions = [e["value"] for e in turn if e["kind"] == "caption"]
        row["captions"] = [dict(role=value["role"], stage=value["stage"]) for value in captions
                           if value["role"] in ("user", "assistant") and value["stage"] in ("partial", "final")]
        if cause == "scenario-timeout":
            row["heard"] = [value["text"] for value in captions
                            if value["role"] == "user" and value["stage"] == "final" and isinstance(value["text"], str)]
            answers = [value["text"] for value in captions
                       if value["role"] == "assistant" and value["stage"] in ("partial", "final")
                       and isinstance(value["text"], str)]
            row["answers"] = answers[-1:]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    try:
        start = int((folder / "start").read_text())
        kinds = ("computer.text", "computer.click", "computer.press", "computer.hold", "computer.release",
                 "computer.hotkey", "computer.drag", "computer.scroll", "computer.move",
                 "cut-batch", "report", "client-exit", "helper-exit")
        row["screen"] = [e["kind"] for e in screen_events(brain, start) if e["kind"] in kinds]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    try:
        events = load(folder / "events")
        if events and events[-1]["kind"] == "final":
            final = events[-1]["value"]
            if isinstance(final["held"], list) and type(final["buttons"]) is int:
                row["final"] = dict(held=len(final["held"]), buttons=final["buttons"])
        if name.startswith("stop-"):
            edits = [(e["at"], len(e["value"][1])) for e in events if e["kind"] == "edit"]
            timing = stop_timing(folder, edits)
            if timing["stopPhase"] in (None, "none", "starting", "working", "ending"):
                row.update(timing)
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        pass
    return row


def verdict(results_path, plan_path):
    rows = load(results_path)
    planned = [(case, int(turn)) for case, turn, *_ in
               (line.split("\t") for line in plan_path.read_text().splitlines())]
    for row in rows:
        cause = f' ({row["cause"]})' if row["cause"] else ""
        print(f'{row["name"]} {row["turn"]}: {row["verdict"]}{cause}')
    if [(row["name"], row["turn"]) for row in rows] != planned:
        sys.exit("Skydive results do not match the scenario plan")
    return all(row["checksPassed"] for row in rows)


if __name__ == "__main__":
    command, *args = sys.argv[1:]
    if command == "plan":
        plan(args)
    elif command == "check":
        folder, name = args
        print(json.dumps({"desktop": desktop(name, load(Path(folder) / "events"))}))
    elif command == "card":
        card(args[0], Path(args[1]))
    elif command == "result":
        folder, name, number, audit, brain, reads, provider = args
        print(json.dumps(result(Path(folder), name, number, Path(audit), Path(brain),
                                set(json.loads(Path(reads).read_text())), provider)))
    elif command == "unmeasured":
        folder, name, number, cause, brain = args
        print(json.dumps(unmeasured(Path(folder), name, number, cause, Path(brain))))
    elif command == "verdict":
        sys.exit(0 if verdict(Path(args[0]), Path(args[1])) else 1)
    else:
        sys.exit("expected plan, check, card, result, unmeasured or verdict")
