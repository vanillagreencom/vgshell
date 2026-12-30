"""Resolve a TV hidden behind cast-helper's device ID and check its TCP port.

discover prints one merged TV state snapshot. chromecast:ID exits 0 after
preflight. airplay:ID replaces this process with doubletake, preserving
stdin and both output streams. Exit 1 means unreachable, 2 means unavailable.
"""
import base64
import ipaddress
import json
import os
from pathlib import Path
import re
import shlex
import signal
import socket
import stat
import subprocess
import sys
import time


def terminated(_signal, _frame):
    # Unwind subprocess.run so Stop also reaps its avahi-browse child.
    raise SystemExit(1)


def receivers(route, deadline):
    # cast-helper v0.4.0 main.go omits the address and port. Its discovery.go
    # derives IDs from TXT records and ignores AirPlay audio-only speakers.
    service = "_airplay._tcp" if route == "airplay" else "_googlecast._tcp"
    # avahi-browse(1) includes local advertisements by default. Exclude
    # our receiver both from discovery and from a stale target's preflight.
    result = subprocess.run(["avahi-browse", "-rpt", "--ignore-local", service], capture_output=True,
                            env=dict(os.environ, LC_ALL="C"),
                            timeout=deadline - time.monotonic(), check=True)
    # Avahi v0.8 avahi-browse.c prints escaped labels and quoted TXT fields.
    for line in result.stdout.decode("utf-8", "replace").splitlines():
        fields = line.split(";", 9)
        if len(fields) != 10 or fields[0] != "=" or fields[2] != "IPv4" or fields[4] != service:
            continue
        try:
            address = ipaddress.IPv4Address(fields[7])
            port = int(fields[8])
            txt = {key.lower(): value for item in shlex.split(fields[9])
                   for key, _, value in [item.partition("=")]}
            if not 1 <= port <= 65535 or address.is_multicast or address.is_unspecified:
                continue
            identity = txt["deviceid" if route == "airplay" else "id"]
            if not re.fullmatch(r"[a-zA-Z0-9:._-]{1,128}", identity):
                continue
            if route == "airplay" and "features" in txt:
                if not int(txt["features"].split(",")[0], 0) & 128:
                    continue
        except (KeyError, ValueError):
            continue
        key = route + ":" + (identity.lower() if route == "airplay" else identity)
        name = re.sub(r"\\([0-9]{3})", lambda m: chr(int(m[1])), fields[3])
        if route == "chromecast":
            name = txt.get("fn") or name
        model = txt.get("md" if route == "chromecast" else "model", "")
        yield key, identity, str(address), port, name, model


def discover():
    # cast-helper v0.4.0 glue.go merges AirPlay into the lowest-port Cast
    # receiver at the same address. Speaker groups share a leader's IP.
    devices = {}
    cast_at = {}
    casts = sorted(receivers("chromecast", time.monotonic() + 3), key=lambda row: (row[3], row[0]))
    for key, _, address, _, name, model in casts:
        devices[key] = dict(id=key, name=name, model=model, protocol="chromecast", protocols=["chromecast"])
        if model != "Google Cast Group":
            cast_at.setdefault(address, key)
    # Avahi can resolve one TV on several interfaces. Merge it once.
    seen_airplay = set()
    for key, _, address, _, name, model in receivers("airplay", time.monotonic() + 3):
        if key in seen_airplay:
            continue
        seen_airplay.add(key)
        if address in cast_at:
            devices[cast_at.pop(address)]["protocols"] = ["airplay", "chromecast"]
            continue
        devices[key] = dict(id=key, name=name, model=model, protocol="airplay", protocols=["airplay"])
    print(json.dumps(dict(event="state", devices=list(devices.values()), noCast=[], session=None)))


def check_private(path, mode, kind):
    info = path.lstat()
    if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != mode or not kind(info.st_mode):
        raise ValueError
    if stat.S_ISREG(info.st_mode) and info.st_nlink != 1:
        raise ValueError


def pairing(identity):
    # doubletake v0.7.0 credentials.go saves a token even without a pairing.
    # LookupReceiver compares the reported and advertised IDs without
    # regard to case. Require an unambiguous match and a receiver identity.
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    if not state.is_absolute():
        raise ValueError
    directory = state / "vgshell/screen-mirroring"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    check_private(directory, 0o700, stat.S_ISDIR)
    path = directory / "credentials.json"
    try:
        check_private(path, 0o600, stat.S_ISREG)
    except FileNotFoundError:
        return path, False
    entries = json.loads(path.read_bytes())
    matches = [entry for key, entry in entries.items() if key.lower() == identity.lower()]
    if len(matches) != 1:
        return path, False
    entry = matches[0]
    protocol = entry.get("pairing_protocol")
    verified = protocol == "raw" or (protocol == "hap" and bool(entry.get("receiver_id")))
    paired = (verified and bool(entry.get("pairing_id")) and all(
                  len(base64.b64decode(entry.get(field, ""), validate=True)) == 32
                  for field in ("ed25519_public", "ed25519_seed", "receiver_ed25519_public")))
    return path, paired


def main(args):
    if args == ["discover"]:
        discover()
        return
    deadline = time.monotonic() + 3
    key, *options = args
    route = key.partition(":")[0]
    if route not in ("chromecast", "airplay"):
        raise ValueError
    endpoints = {(identity, address, port) for k, identity, address, port, _, _
                 in receivers(route, deadline) if key == k}
    if len(endpoints) != 1:
        raise ConnectionError
    identity, address, port = endpoints.pop()
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as connection:
        connection.settimeout(remaining)
        connection.connect((address, port))
    if route == "chromecast":
        return
    # The caller supplies only the two approved profiles. In particular,
    # doubletake main.go consults DOUBLETAKE_CODE before prompting on stdin.
    if (options[:1] != ["-target-latency-ms"] or options[1:2] not in (["500"], ["800"])
            or options[2:8] != ["-resolution", "max", "-fps", "60", "-port-range", "60000-60002"]
            or options[8:] not in ([], ["-no-audio"])):
        raise ValueError
    path, paired = pairing(identity)
    command = ["doubletake", "-target", address, "-device-id", identity, "-port", str(port),
               "-creds", str(path), *options]
    if not paired:
        command.append("-pair")
    os.execvp(command[0], command)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, terminated)
    os.environ.pop("DOUBLETAKE_CODE", None)
    try:
        main(sys.argv[1:])
    except (ConnectionError, TimeoutError, subprocess.TimeoutExpired):
        print("unreachable", file=sys.stderr)
        sys.exit(1)
    except (OSError, ValueError, AttributeError, TypeError, subprocess.CalledProcessError):
        print("unavailable", file=sys.stderr)
        sys.exit(2)
