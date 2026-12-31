"""Service.qml's link to connected AirPods, over their own protocol (AAP).

Arguments: the bin/lib folder, the adapter id, the adapter's address and the
AirPods' address. Each line on stdin names a listening mode to set. Each change
prints one JSON line with the mode and the battery levels reported so far.
Ends with stdin or with the link, and never connects a second time.
Adapted from Omarchy: see LICENSE.
"""
import errno
import json
import os
import select
import socket
import sys
import time

sys.path.insert(0, sys.argv[1])
# loads: bin/lib/dbus_wire.py -- the folder the first argument names
import dbus_wire as wire

PSM = 0x1001
HANDSHAKE = bytes.fromhex("00000400010002000000000000000000")
# Without it, AirPods answer Adaptive with another mode.
FEATURES = bytes.fromhex("040004004d00d700000000000000")
SUBSCRIBE = bytes.fromhex("040004000f00ffffffffff")
BATTERY = bytes.fromhex("040004000400")
LISTENING_MODE = bytes.fromhex("0400040009000d")

MODES = {"off": 1, "anc": 2, "transparency": 3, "adaptive": 4}
PARTS = {2: "right", 4: "left", 8: "case"}
DISCONNECTED = 4
ANSWER_SECONDS = 5
# AirPods take up to two seconds to confirm a mode. Until then the chosen one
# stands; afterwards their own report does, so a refused mode does not stick.
SETTLE_SECONDS = 3


def connected(adapter, device):
    path = f"/org/bluez/{adapter}/dev_{device.replace(':', '_')}"
    deadline = time.monotonic() + 3
    with wire.connect("system", deadline) as bus:
        reply = wire.call(bus, 2, "Get", deadline, "ss",
                          wire.pack_body("ss", ["org.bluez.Device1", "Connected"]),
                          "org.bluez", path, "org.freedesktop.DBus.Properties")
    # A variant: its signature, then the boolean as an aligned uint32.
    return reply == b"\x01b\0\0\x01\0\0\0"


def connect(sock, device, limit):
    """False when stdin closed first."""
    watch = select.poll()
    # With no event asked for, poll reports only the closed end of stdin.
    watch.register(sys.stdin, 0)
    if watch.poll(0):
        return False
    # Linux net/bluetooth: a non-blocking connect returns EINPROGRESS, and the
    # socket turns writable once connected, or reports the error it holds.
    code = sock.connect_ex((device, PSM))
    if code == errno.EINPROGRESS:
        watch.register(sock, select.POLLOUT)
        ready = dict(watch.poll(max(0, limit - time.monotonic()) * 1000))
        if sys.stdin.fileno() in ready:
            return False
        code = sock.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR) if ready else errno.ETIMEDOUT
    if code:
        raise OSError(code, os.strerror(code))
    return True


def parse(packet):
    """The state a packet carries, or {} for the many that carry none of ours."""
    if packet.startswith(LISTENING_MODE) and len(packet) > 7:
        return {"mode": next((name for name, value in MODES.items() if value == packet[7]), "")}
    # A count, then per part: id, 1, level, charging state, 1.
    if packet.startswith(BATTERY) and len(packet) > 6 and len(packet) >= 7 + packet[6] * 5:
        parts = [packet[i:i + 5] for i in range(7, 7 + packet[6] * 5, 5)]
        return {"battery": {PARTS[part[0]]: part[2] for part in parts
                            if part[0] in PARTS and part[2] <= 100 and part[3] != DISCONNECTED}}
    return {}


def follow(sock, limit):
    battery = own = chosen = settle = None
    shown = {}
    watch = select.poll()
    watch.register(sock, select.POLLIN)
    watch.register(sys.stdin, select.POLLIN)
    while True:
        ends = [end for end in (limit, settle) if end is not None]
        ready = dict(watch.poll(max(0, min(ends) - time.monotonic()) * 1000 if ends else None))
        if sock.fileno() in ready:
            packet = sock.recv(4096)
            if not packet:
                raise OSError("the link closed")
            report = parse(packet)
            if report:
                limit = None
            battery = report.get("battery", battery)
            own = report.get("mode", own)
            if report.get("mode") == chosen:
                chosen = settle = None
        if sys.stdin.fileno() in ready:
            data = os.read(sys.stdin.fileno(), 4096)
            if not data:
                return
            name = data.decode(errors="replace").strip().rpartition("\n")[2]
            if name in MODES:
                sock.send(LISTENING_MODE + bytes([MODES[name], 0, 0, 0]))
                chosen = name
                settle = time.monotonic() + SETTLE_SECONDS
        if limit is not None and time.monotonic() >= limit:
            raise OSError("no answer")
        if settle is not None and time.monotonic() >= settle:
            chosen = settle = None
        state = {"mode": own if chosen is None else chosen, "battery": battery}
        state = {key: value for key, value in state.items() if value not in (None, {})}
        if state != shown:
            print(json.dumps(state), flush=True)
            shown = state


def main():
    _, _, adapter, local, device = sys.argv
    try:
        # A connect calls AirPods that have left back, so ask BlueZ just before.
        if not connected(adapter, device):
            raise OSError("not connected")
        limit = time.monotonic() + ANSWER_SECONDS
        with socket.socket(socket.AF_BLUETOOTH, socket.SOCK_SEQPACKET, socket.BTPROTO_L2CAP) as sock:
            sock.setblocking(False)
            # Unbound, hci_get_route in Linux net/bluetooth/hci_conn.c takes
            # any adapter, and another one would call the AirPods.
            sock.bind((local, 0))
            if connect(sock, device, limit):
                for packet in (HANDSHAKE, FEATURES, SUBSCRIBE):
                    sock.send(packet)
                follow(sock, limit)
    except OSError as error:
        sys.exit(f"airpods: {error}")


if __name__ == "__main__":
    main()
