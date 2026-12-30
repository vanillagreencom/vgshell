#!/usr/bin/env python3
"""Synthetic PipeWire commands from the documented 1.6 CLI, 2026-09-30.

No audio endpoint exists. Descendants intentionally detach and ignore pipes.
Their scratch file locks prove the production PID namespace killed them.
"""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

home = Path(os.environ["HOME"])
name = sys.argv[1]
with (home / "audio-argv").open("a") as log:
    log.write(json.dumps({"command": name, "argv": sys.argv[2:], "env": dict(os.environ)}) + "\n")
if name == "pw-dump":
    one_shot = "--monitor" not in sys.argv
    # A monitor delta that lands during this read: the running monitor
    # prints it before this read prints.
    if one_shot and (home / "read-delta").exists():
        (home / "read-delta").rename(home / "monitor-delta")
        while (home / "monitor-delta").exists():
            time.sleep(0.01)
    if one_shot and (home / "huge-read").exists():
        print('["' + "a" * 1048576 + '"]')
    elif one_shot and (home / "no-objects").exists():
        pass  # pw-dump prints nothing when no object matches.
    elif (home / "audio-flood").exists():
        snapshot = [{"id": i, "type": "PipeWire:Interface:Node", "info": {"props":
            {"media.class": "Audio/Source", "node.name": str(i) + "a" * 190,
             "node.description": "Fixture microphone " + "b" * 35}}} for i in range(32)]
        for _ in range(100):
            print(json.dumps(snapshot), flush=True)
    elif (home / "no-devices").exists() or (home / "lost-before-monitor").exists():
        print("[]")
    elif (home / "huge-devices").exists():
        print('["' + "a" * 1048576 + '"]')
    elif (home / "bad-devices").exists():
        print("{}")
    else:
        snapshot = [
            {"id": 4, "type": "PipeWire:Interface:Metadata", "props": {"metadata.name": "default"}, "metadata": [
                {"subject": 0, "key": "default.audio.source", "type": "Spa:String:JSON", "value": {"name": "fixture.mic"}},
                {"subject": 0, "key": "default.audio.sink", "type": "Spa:String:JSON", "value": {"name": "fixture.speaker"}}
            ]},
            {"id": 91, "type": "PipeWire:Interface:Node", "info": {"props":
                {"media.class": "Audio/Source", "node.name": "fixture.mic", "node.description": "Fixture microphone"}}},
            {"id": 12, "type": "PipeWire:Interface:Node", "info": {"props":
                {"media.class": "Audio/Sink", "node.name": "fixture.speaker", "node.description": "Fixture speaker"}}}
        ]
        if (home / "extra-properties").exists():
            snapshot[1]["info"]["props"]["fixture.metadata"] = "a" * 100000
        # WirePlumber removed the default source: no source node available.
        if (home / "no-default-source").exists():
            del snapshot[0]["metadata"][0]
        print(json.dumps(snapshot))
    if "--monitor" in sys.argv:
        sys.stdout.flush()
        while True:
            time.sleep(0.01)
            if (home / "monitor-crashes").exists():
                sys.exit(1)
            if (home / "monitor-exits").exists():
                (home / "monitor-exits").unlink()
                sys.exit(1)
            if (home / "monitor-malformed").exists():
                (home / "monitor-malformed").unlink()
                print("{}", flush=True)
            if (home / "monitor-delta").exists():
                print((home / "monitor-delta").read_text(), flush=True)
                (home / "monitor-delta").unlink()
            if (home / "remove-device").exists():
                print('[{"id":91,"info":null}]', flush=True)
                (home / "remove-device").unlink()
    sys.exit(0)
if name == "descendant":
    lock = (home / sys.argv[2]).open("w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    lock.write("held")
    lock.flush()
    while True:
        time.sleep(1)

lockname = name + "-" + str(time.time_ns()) + ".lock"
subprocess.Popen([sys.executable, "-I", __file__, "descendant", lockname],
                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                 start_new_session=True, env=dict(os.environ))
if name == "pw-cli":
    # Match PipeWire's client credentials in the outer observer namespace.
    # The command line is evidence only. No module, audio or shell runs.
    line = sys.stdin.readline()
    pid = next(int(row.split()[1]) for row in Path("/proc/self/status").read_text().splitlines()
               if row.startswith("NSpid:"))
    with (home / "echo-starts").open("a") as log:
        log.write(json.dumps({"pid": pid, "line": line}) + "\n")
    if (home / "echo-missing").exists():
        sys.exit(1)
    sys.stdin.read()
elif name == "pw-record":
    if (home / "lost-before-monitor-trigger").exists():
        (home / "lost-before-monitor").touch()
        sys.exit(1)
    if (home / "capture-exits").exists():
        sys.exit(1)
    if (home / "capture-overflow").exists():
        while True:
            os.write(1, b"\0" * 65536)
    try:
        written = 0
        while not (home / "capture-ends").exists():
            # capture-speech shapes the level as words with gaps: 40 ms of
            # quiet in each 250 ms, the first from 20 ms. Without gaps, the
            # stand-in represents a steady room that never goes quiet.
            gap = (home / "capture-speech").exists() and 2 <= written % 25 < 6
            # Signed little-endian samples with three of each polarity, so
            # both the room and speech survive DC removal and 3:2 resampling.
            quiet = b"\0\x08" * 3 + b"\0\xf8" * 3 if (home / "capture-room").exists() else b"\0\0" * 6
            voice = b"\0\x40" * 3 + b"\0\xc0" * 3
            os.write(1, (quiet if gap or (home / "capture-silent").exists() else voice) * 40)
            written += 1
            time.sleep(0.01)  # Synthetic PCM clock, never a real audio device.
    except BrokenPipeError:
        sys.exit(0)
    sys.exit(1)  # The stream ended under an open capture.
elif name == "pw-cat":
    if (home / "playback-exits").exists():
        sys.exit(1)
    while (home / "playback-blocks").exists():
        time.sleep(0.01)
    # The bytes a speaker would play, kept while playback-record exists.
    record = (home / "playback-bytes").open("ab") if (home / "playback-record").exists() else None
    while chunk := os.read(0, 4096):
        if record is not None:
            record.write(chunk)
            record.flush()
else:
    sys.exit("unknown fixture command: " + name)
