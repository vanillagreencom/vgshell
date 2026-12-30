#!/usr/bin/env python3
"""Private mirror stand-ins for the nested row and the screenshot scene.

The launcher symlinks this program under the three command names. The
listener and its matching Avahi records use only the sandbox loopback.
"""
import base64
import fcntl
import json
import os
from pathlib import Path
from queue import Empty, Queue
import select
import signal
import socket
import sys
import threading


root = Path(sys.argv[0]).resolve().parent
command = Path(sys.argv[0]).name
args = sys.argv[1:]
cast_id = "chromecast:abc"
airplay_id = "AA:BB:CC:DD:EE:FF"
local_id = "02:10:20:30:40:50"
protocol8 = (root / "protocol8").exists()
cast_version = "0.4.0" if protocol8 else "0.5.0"


def listen():
    for tool in ("cast-helper", "doubletake", "avahi-browse"):
        (root.parent / tool).symlink_to(Path(__file__).resolve())
    with socket.socket() as listener, socket.socket() as roku, socket.socket() as closed:
        listener.bind(("127.0.0.1", 0))
        listener.listen()
        roku.bind(("127.0.0.2", listener.getsockname()[1]))
        roku.listen()
        # Hold a distinct bound socket without listening for refusal tests.
        closed.bind(("127.0.0.1", 0))
        (root / "closed-port").write_text(str(closed.getsockname()[1]))
        (root / "port").write_text(str(listener.getsockname()[1]))
        while True:
            for endpoint in select.select([listener, roku], [], [])[0]:
                connection, _ = endpoint.accept()
                connection.close()


def local_receiver():
    path = root / "receiver-lock"
    if not path.exists():
        return False
    with path.open("r") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
    return False


def browse():
    service = args[-1]
    if args != ["-rpt", "--ignore-local", service]:
        raise SystemExit(2)
    # Only the local UxPlay advertisement remains in this world. Remote-only
    # browsing must return an empty set for both discovery and preflight.
    if (root / "receiver-only").exists() and local_receiver():
        return
    port = (root / "port").read_text()
    if (root / "closed").exists():
        port = (root / "closed-port").read_text()
    if service == "_googlecast._tcp":
        records = [("Living Room TV", "127.0.0.1", '"id=abc" "fn=Living Room TV" "md=Sony BRAVIA"')]
    elif service == "_airplay._tcp":
        records = [
            ("Living Room TV", "127.0.0.1", '"deviceid=AA:BB:CC:DD:EE:01" "features=0x80"'),
            ("Hotel Roku", "127.0.0.2", f'"deviceid={airplay_id}" "features=0x80" "model=Roku Streaming Stick"'),
        ]
    else:
        raise SystemExit(2)
    for name, address, record in records:
        print(f"=;eth0;IPv4;{name};{service};local;tv.local;{address};{port};{record}")


def cast():
    if args:
        raise SystemExit(2)
    tvs = [
        dict(id=cast_id, name="Living Room TV", model="Sony BRAVIA",
             protocol="chromecast", protocols=["chromecast", "airplay"]),
        dict(id="airplay:" + airplay_id.lower(), name="Hotel Roku",
             model="Roku Streaming Stick", protocol="airplay" if protocol8 else "dlna",
             protocols=["airplay"] if protocol8 else ["airplay", "dlna"]),
    ]

    def state(session=None):
        devices = list(tvs)
        if local_receiver():
            if (root / "receiver-only").exists():
                devices = []
            devices.append(dict(id="airplay:" + local_id, name="Living Room TV",
                                protocol="airplay", protocols=["airplay"]))
        print(json.dumps(dict(event="state", devices=devices, session=session)), flush=True)

    print('{"event":"state","devices":[],"session":null}', flush=True)
    commands = Queue()

    def read_commands():
        for line in sys.stdin:
            commands.put(line)
        commands.put(None)

    threading.Thread(target=read_commands, daemon=True).start()
    session = None
    while True:
        # While casting, a receiver can disconnect without any new command.
        if session is not None and (root / "lost").exists():
            print('{"event":"error","code":"deviceLost"}', flush=True)
            session = None
        if session is not None and session["phase"] == "starting" and (root / "frame").exists():
            session = dict(device=cast_id, kind="mirror", phase="casting")
            state(session)
        try:
            line = commands.get(timeout=0.05 if session is not None else None)
        except Empty:
            continue
        if line is None:
            return
        request = json.loads(line)
        action = request["cmd"]
        if request == {"cmd": "check"}:
            print(json.dumps(dict(event="check", version=cast_version, protocol=8 if protocol8 else 9,
                                  missing=[])), flush=True)
        elif action == "discover" and set(request) == {"cmd", "on"} and type(request["on"]) is bool:
            with (root / "discovery").open("a") as log:
                print("on" if request["on"] else "off", file=log)
            state(session)
        elif action == "start":
            if (set(request) != {"cmd", "device", "protocol", "audio", "fps", "delay"}
                    or request["device"] != cast_id or request["protocol"] != "chromecast"):
                raise SystemExit(2)
            with (root / "discovery").open("a") as log:
                print("start", file=log)
            (root / "cast-start").write_text(json.dumps(request))
            session = dict(device=cast_id, phase="starting", since=1, owner="fixture")
            state(session)
            if not (root / "picker").exists():
                session = dict(device=cast_id, kind="mirror", phase="casting")
                state(session)
        elif request == {"cmd": "stop"}:
            if (root / "late").exists():
                state(dict(device=cast_id, kind="mirror", phase="casting"))
                (root / "late-sent").touch()
            if (root / "stuck").exists():
                # Ignore the stop and closed input, as a stuck helper can.
                signal.pause()
            session = None
            state()
        else:
            raise SystemExit(2)


def airplay():
    if {"-debug", "-daemonize", "-code"} & set(args) or "DOUBLETAKE_CODE" in os.environ:
        raise SystemExit(2)
    path = Path(args[args.index("-creds") + 1])
    if args[args.index("-device-id") + 1] != airplay_id or ("-pair" in args) == path.exists():
        raise SystemExit(2)
    with (root / "starts").open("a") as starts:
        starts.write("paired\n" if path.exists() else "first\n")

    def report(text):
        print("2026/12/29 06:29:00 " + text, file=sys.stderr, flush=True)

    report("connected to: Hotel Roku")
    if path.exists() and (root / "retry-fails").exists():
        report("streaming error: write tcp: connection reset by peer")
        return
    if not path.exists():
        print("Enter the PIN ", end="", flush=True)
        print("shown on the receiver: ", end="", flush=True)
        pin = sys.stdin.readline().strip()
        if len(pin) != 4 or not pin.isascii() or not pin.isdigit():
            raise SystemExit(2)
        if any(pin in arg for arg in args):
            raise SystemExit(2)
        key = base64.b64encode(bytes(32)).decode()
        pair = dict(pairing_id="fake", ed25519_public=key, ed25519_seed=key,
                    receiver_ed25519_public=key, pairing_protocol="raw")
        os.umask(0o077)
        path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        path.write_text(json.dumps({airplay_id.lower(): pair}))
        (root / "pin-accepted").touch()
    else:
        report("using saved credentials (file)")
    report("screen capture started at 1920x1080 using h264")
    report("mirror session ready (data port: 7001)")
    if (root / "lose").exists():
        (root / "retry-fails").touch()
        report("streaming error: video data channel closed: EOF")
        return
    # The real program continues after the caller closes its PIN pipe.
    signal.pause()


if os.environ.get("VGS_TEST_RUN") != "1":
    raise SystemExit(2)
if command == "mirroring.py":
    listen()
elif args == ["--version"]:
    print(command + " " + {"doubletake": "0.7.0", "cast-helper": cast_version, "avahi-browse": "0.8"}[command])
elif command == "avahi-browse":
    browse()
else:
    # A second helper touching the same route is an overlap, even during a
    # shell restart. The row tests release by taking the lock after teardown.
    with (root / command).open("a") as held:
        fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        {"cast-helper": cast, "doubletake": airplay}[command]()
