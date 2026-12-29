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
import select
import signal
import socket
import sys


root = Path(sys.argv[0]).resolve().parent
command = Path(sys.argv[0]).name
args = sys.argv[1:]
cast_id = "chromecast:abc"
airplay_id = "AA:BB:CC:DD:EE:FF"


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


def browse():
    service = args[-1]
    if args != ["-rpt", service]:
        raise SystemExit(2)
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
             model="Roku Streaming Stick", protocol="airplay", protocols=["airplay"]),
    ]

    def state(session=None):
        print(json.dumps(dict(event="state", devices=tvs, session=session)), flush=True)

    print('{"event":"state","devices":[],"session":null}', flush=True)
    for line in sys.stdin:
        request = json.loads(line)
        action = request["cmd"]
        if action == "check":
            print('{"event":"check","version":"0.4.0","protocol":8,"missing":[]}', flush=True)
        elif action == "discover":
            state()
        elif action == "start":
            if request["device"] != cast_id or request["protocol"] != "chromecast":
                raise SystemExit(2)
            (root / "cast-start").write_text(json.dumps(request))
            state(dict(device=cast_id, phase="starting"))
            if not (root / "picker").exists():
                state(dict(device=cast_id, kind="mirror", phase="casting"))
        elif action == "stop":
            if (root / "late").exists():
                state(dict(device=cast_id, kind="mirror", phase="casting"))
                (root / "late-sent").touch()
            if (root / "stuck").exists():
                # Ignore the stop and closed input, as a stuck helper can.
                signal.pause()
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
    print(command + " " + {"doubletake": "0.7.0", "cast-helper": "0.4.0", "avahi-browse": "0.8"}[command])
elif command == "avahi-browse":
    browse()
else:
    # A second helper touching the same route is an overlap, even during a
    # shell restart. The row tests release by taking the lock after teardown.
    with (root / command).open("a") as held:
        fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        {"cast-helper": cast, "doubletake": airplay}[command]()
