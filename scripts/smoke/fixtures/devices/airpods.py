#!/usr/bin/env python3
"""The sandbox's AirPods, behind a socket file in place of a Bluetooth channel.

Usage: airpods.py SOCKET serve         the AirPods, until they are stopped;
                                       prints `airpods=ready`
       airpods.py SOCKET set JSON      set keys of their state and report it
                                       to a link that is open. Prints `set`
       airpods.py SOCKET lose          drop the open link; prints `lost`, or
                                       `none`
       airpods.py SOCKET record        what reached them, as a JSON list:
                                       `link LOCAL DEVICE` for a connect, the
                                       name of each mode asked for, and `end`
                                       for a link the other side closed
       airpods.py SOCKET link SHIPPED ARG...
                                       SHIPPED, the plugin's airpods.py, with
                                       its Bluetooth socket replaced by one to
                                       SOCKET

The state is { mode, battery, refuse }: a mode's name, each part's level by
name, and whether they ignore a mode asked for, as AirPods do that refuse
one. airpods.sh owns the start (airpods_up). scripts/test-airpods.py holds
the bytes airpods.py sends and reads.
"""
import importlib.util
import json
import select
import socket
import sys
from types import SimpleNamespace

MODES = {"off": 1, "anc": 2, "transparency": 3, "adaptive": 4}
PARTS = {"single": 1, "right": 2, "left": 4, "case": 8}
HANDSHAKE = bytes.fromhex("00000400010002000000000000000000")
SUBSCRIBE = bytes.fromhex("040004000f00ffffffffff")
BATTERY = bytes.fromhex("040004000400")
MODE = bytes.fromhex("0400040009000d")


def reports(state):
    parts = [bytes([PARTS[name], 1, level, 2, 1]) for name, level in state["battery"].items()]
    return [BATTERY + bytes([len(parts)]) + b"".join(parts), MODE + bytes([MODES[state["mode"]], 0, 0, 0])]


def serve(path):
    server = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    server.bind(path)
    server.listen()
    state = {"mode": "anc", "battery": {}, "refuse": False}
    record, clients, greeted, open_link = [], [], False, None
    print("airpods=ready", flush=True)
    while True:
        for sock in select.select([server, *clients], [], [])[0]:
            if sock is server:
                clients.append(server.accept()[0])
                continue
            try:
                packet = sock.recv(4096)
            except ConnectionResetError:
                packet = b""
            if not packet:
                if sock is open_link:
                    record.append("end")
                    open_link = None
                clients.remove(sock)
                sock.close()
            elif sock is open_link:
                if packet == HANDSHAKE:
                    greeted = True
                elif packet == SUBSCRIBE and greeted:
                    for report in reports(state):
                        sock.send(report)
                elif packet.startswith(MODE):
                    name = next(name for name, value in MODES.items() if value == packet[7])
                    record.append(name)
                    if not state["refuse"]:
                        state["mode"] = name
                        sock.send(reports(state)[1])
            else:
                verb, value = json.loads(packet)
                if verb == "link":
                    record.append("link " + " ".join(value))
                    open_link, greeted = sock, False
                elif verb == "set":
                    state.update(value)
                    if open_link is not None and greeted:
                        for report in reports(state):
                            open_link.send(report)
                    sock.send(b"set")
                elif verb == "lose":
                    sock.send(b"none" if open_link is None else b"lost")
                    if open_link is not None:
                        clients.remove(open_link)
                        open_link.close()
                        open_link = None
                        # The rest of this round can name the closed link.
                        break
                else:
                    sock.send(json.dumps(record).encode())


def ask(path, verb, value=None):
    with socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET) as sock:
        sock.settimeout(5)
        sock.connect(path)
        sock.send(json.dumps([verb, value]).encode())
        return sock.recv(1 << 20).decode()


def link(path, shipped, args):
    class Channel(socket.socket):
        def __init__(self, *kind):
            if kind != (socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP):
                raise ValueError(f"not an L2CAP channel: {kind}")
            super().__init__(socket.AF_UNIX, socket.SOCK_SEQPACKET)

        def bind(self, address):
            self.local = address[0]

        def connect_ex(self, address):
            code = super().connect_ex(path)
            if code == 0:
                self.send(json.dumps(["link", [self.local, address[0]]]).encode())
            return code

    # The module reads its first argument as it loads.
    sys.argv = [shipped, *args]
    spec = importlib.util.spec_from_file_location("airpods", shipped)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    names = ("AF_BLUETOOTH", "SOCK_SEQPACKET", "BTPROTO_L2CAP", "SOL_SOCKET", "SO_ERROR")
    module.socket = SimpleNamespace(socket=Channel, **{name: getattr(socket, name) for name in names})
    module.main()


def main():
    path, verb, *args = sys.argv[1:]
    if verb == "serve":
        serve(path)
    elif verb == "link":
        link(path, args[0], args[1:])
    elif verb in ("set", "lose", "record"):
        print(ask(path, verb, *map(json.loads, args)))
    else:
        sys.exit("airpods: refused: verb=" + verb)


if __name__ == "__main__":
    main()
