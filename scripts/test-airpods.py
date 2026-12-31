#!/usr/bin/env python3
"""vgs.bluetooth's AirPods link and the facts search.py gives for it.

airpods.py runs in this process with an AF_UNIX SEQPACKET pair in place of its
Bluetooth socket, a pipe as its stdin and a stand-in for the bus. Each step of
a row runs when the helper waits, and time moves only by a step or by a wait
that nothing ends. No Bluetooth socket is opened and no bus is reached.
"""
import contextlib
import errno
import importlib.util
import inspect
import io
import json
import os
from pathlib import Path
import select
import socket
import sys
import time
from types import SimpleNamespace
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
AIRPODS = ROOT / "shell/plugins/vgs.bluetooth/airpods.py"
SEARCH = ROOT / "shell/plugins/vgs.bluetooth/search.py"
LOCAL, DEVICE = "02:00:00:00:00:01", "02:00:00:00:00:02"


def load(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    module = importlib.util.module_from_spec(spec)
    with mock.patch.object(sys, "argv", [str(path), str(ROOT / "bin/lib")]):
        spec.loader.exec_module(module)
    return module


sys.dont_write_bytecode = True
airpods = load(AIRPODS)
search = load(SEARCH)
wire = airpods.wire
SIGNATURE = inspect.signature(wire.call)

# A variant with a boolean, as the D-Bus specification marshals it.
YES, NO = (bytes.fromhex("01620000" + value) for value in ("01000000", "00000000"))
OPENING = ["00000400010002000000000000000000", "040004004d00d700000000000000", "040004000f00ffffffffff"]
OTHER = bytes.fromhex("040004001d0002d5000400")


def mode(value):
    return bytes.fromhex("0400040009000d%02x000000" % value)


def battery(*parts):
    """PARTS are (id, level, charging state)."""
    return bytes.fromhex("040004000400") + bytes([len(parts)]) + b"".join(
        bytes([part, 1, level, state, 1]) for part, level, state in parts)


class World:
    """One run of the helper. A row's steps call these methods."""

    def __init__(self, steps, bluez=YES, code=0, late=0, pending=False):
        self.steps, self.bluez, self.code, self.late = list(steps), bluez, code, late
        self.now = time.monotonic()
        self.calls, self.lines, self.waits = [], [], []
        self.near, self.buds = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        self.buds.setblocking(False)
        self.stdin, self.keys = os.pipe()
        self.out = io.StringIO()
        self.fill = 0
        if pending:
            # A full pair is not writable, as a socket that still connects.
            self.near.setblocking(False)
            with contextlib.suppress(BlockingIOError):
                while True:
                    self.near.send(b"\0" * 1024)
                    self.fill += 1

    def shown(self):
        return [json.loads(line) for line in self.out.getvalue().splitlines()]

    def sent(self):
        packets = []
        with contextlib.suppress(BlockingIOError, ConnectionResetError):
            while packet := self.buds.recv(4096):
                packets.append(packet)
        fill, self.fill = self.fill, 0
        return [packet.hex() for packet in packets[fill:]]

    def leave(self):
        os.close(self.keys)
        self.keys = None

    def run(self):
        world = self

        class Poll:
            def __init__(self):
                self.real = select.poll()
                self.register = self.real.register

            def poll(self, ms=None):
                world.waits.append(ms)
                end = None if ms is None else world.now + ms / 1000
                while not (ready := self.real.poll(0)):
                    if end is not None and (world.now >= end or not world.steps):
                        world.now = max(world.now, end)
                        return []
                    if not world.steps:
                        raise AssertionError("the helper waits for ever")
                    world.steps.pop(0)(world)
                return ready

        class Link(socket.socket):
            def __init__(self, *kind):
                world.calls.append(("socket",) + kind)
                super().__init__(fileno=world.near.detach())

            def bind(self, address):
                world.calls.append(("bind", address))

            def connect_ex(self, address):
                world.calls.append(("connect", address))
                return world.code

            def getsockopt(self, *option):
                return world.late

        @contextlib.contextmanager
        def bus(name, deadline):
            world.calls.append(("bus", name))
            yield "bus"

        def call(*args, **options):
            asked = SIGNATURE.bind(*args, **options).arguments
            world.calls.append((asked["destination"], asked["path"], asked["interface"], asked["member"],
                                *wire.parse_strings(asked["body"], 2)))
            if isinstance(world.bluez, OSError):
                raise world.bluez
            if callable(world.bluez):
                return world.bluez(world)
            return world.bluez

        doubles = {
            "socket": SimpleNamespace(socket=Link, AF_BLUETOOTH="bluetooth", BTPROTO_L2CAP="l2cap",
                                      SOCK_SEQPACKET="seqpacket", SOL_SOCKET=1, SO_ERROR=4),
            "select": SimpleNamespace(poll=Poll, POLLIN=select.POLLIN, POLLOUT=select.POLLOUT),
            "time": SimpleNamespace(monotonic=lambda: world.now)}
        try:
            with mock.patch.multiple(airpods, **doubles), \
                    mock.patch.multiple(wire, connect=bus, call=call), os.fdopen(self.stdin) as stdin, \
                    mock.patch.object(sys, "stdin", stdin), contextlib.redirect_stdout(self.out), \
                    mock.patch.object(sys, "argv", ["airpods.py", "lib", "hci1", LOCAL, DEVICE]):
                airpods.main()
            self.end = None
        except SystemExit as end:
            self.end = end.code
        finally:
            self.packets = self.sent()
            self.near.close()
            self.buds.close()
            if self.keys is not None:
                self.leave()
        return self


def buds(packet):
    return lambda world: world.buds.send(packet)


def choose(name):
    return lambda world: os.write(world.keys, (name + "\n").encode())


def later(seconds):
    def step(world):
        world.now += seconds
    return step


def shows(*lines):
    """What the helper has printed by the time it waits here."""
    def step(world):
        if world.shown() != list(lines):
            raise AssertionError(f"shown {world.shown()}, want {list(lines)}")
    return step


def lost(world):
    world.buds.shutdown(socket.SHUT_RDWR)


ASK = ("org.bluez", "/org/bluez/hci1/dev_02_00_00_00_00_02", "org.freedesktop.DBus.Properties", "Get",
       "org.bluez.Device1", "Connected")
CONNECT = ("connect", (DEVICE, 0x1001))


class LinkTests(unittest.TestCase):
    def failed(self, world):
        # A string code is what Python prints to stderr as the last line.
        self.assertIsInstance(world.end, str)
        self.assertNotIn("\n", world.end)

    def test_no_link_unless_bluez_says_connected(self):
        for name, bluez in (("left", NO), ("no answer", OSError("timed out")), ("not a boolean", b"\x01s\0\0"),
                            ("empty", b"")):
            with self.subTest(name):
                world = World([], bluez=bluez).run()
                self.failed(world)
                self.assertEqual(world.calls, [("bus", "system"), ASK])

    def test_link_goes_out_from_the_adapter_that_holds_the_airpods(self):
        world = World([World.leave]).run()
        self.assertIsNone(world.end)
        self.assertEqual(world.calls, [("bus", "system"), ASK, ("socket", "bluetooth", "seqpacket", "l2cap"),
                                       ("bind", (LOCAL, 0)), CONNECT])
        self.assertEqual(world.packets, OPENING)

    def test_channel_that_does_not_open(self):
        for name, options in (("refused", {"code": errno.ECONNREFUSED}), ("busy", {"code": errno.EBUSY}),
                              ("refused later", {"code": errno.EINPROGRESS, "late": errno.ECONNREFUSED}),
                              ("never", {"code": errno.EINPROGRESS, "pending": True})):
            with self.subTest(name):
                world = World([], **options).run()
                self.failed(world)
                self.assertEqual(world.calls.count(CONNECT), 1)
                self.assertEqual((world.packets, world.shown()), ([], []))

    def test_silent_link_ends_at_the_limit(self):
        for name, steps in (("silent", []), ("other packets", [buds(OTHER), later(4.9), buds(OTHER)])):
            with self.subTest(name):
                world = World(steps)
                start = world.now
                self.failed(world.run())
                self.assertAlmostEqual(world.now - start, 5)
                self.assertEqual(world.shown(), [])

    def test_closed_stdin_ends_every_wait(self):
        def close_in_bluez(world):
            world.leave()
            return YES
        world = World([], bluez=close_in_bluez).run()
        self.assertIsNone(world.end)
        self.assertNotIn(CONNECT, world.calls)
        for name, steps, options, packets in (
                ("connect", [World.leave], {"code": errno.EINPROGRESS, "pending": True}, []),
                ("first packet", [World.leave], {}, OPENING),
                ("settle", [choose("off"), World.leave], {}, OPENING + [mode(1).hex()]),
                ("idle", [buds(mode(2)), World.leave], {}, OPENING)):
            with self.subTest(name):
                world = World(steps, **options).run()
                self.assertIsNone(world.end)
                self.assertEqual(world.packets, packets)

    def test_open_link_waits_without_a_limit_until_it_is_lost(self):
        world = World([buds(mode(2)), later(3600), lost]).run()
        self.failed(world)
        self.assertEqual(world.shown(), [{"mode": "anc"}])
        self.assertIsNone(world.waits[-1])
        self.assertEqual(world.calls.count(CONNECT), 1)

    def test_link_that_opens_later_is_used(self):
        world = World([lambda world: world.sent(), buds(mode(3)), World.leave],
                      code=errno.EINPROGRESS, pending=True).run()
        self.assertIsNone(world.end)
        self.assertEqual((world.packets, world.shown()), (OPENING, [{"mode": "transparency"}]))

    def test_modes(self):
        anc, clear, adaptive, off = ({"mode": name} for name in ("anc", "transparency", "adaptive", "off"))
        for name, steps, sent in (
                ("each report", [buds(mode(1)), buds(mode(2)), buds(mode(3)), buds(mode(4)), buds(mode(4)),
                                 shows(off, anc, clear, adaptive)], []),
                ("unknown byte", [buds(mode(9)), shows({"mode": ""})], []),
                ("confirmed", [buds(mode(2)), choose("transparency"), shows(anc, clear), buds(mode(3)),
                               buds(mode(4)), shows(anc, clear, adaptive)], [3]),
                ("refused", [buds(mode(2)), choose("adaptive"), later(2.9), buds(mode(3)), shows(anc, adaptive),
                             later(0.1), shows(anc, adaptive, clear)], [4]),
                ("no report", [buds(mode(2)), choose("off"), later(3), shows(anc, off, anc)], [1]),
                ("battery confirms nothing", [
                    buds(mode(2)), choose("off"), choose("anc"), buds(battery((8, 50, 2))), buds(mode(1)),
                    buds(mode(2)), shows(anc, off, anc, anc | {"battery": {"case": 50}})], [1, 2]),
                ("last of two", [buds(mode(2)), choose("off\ntransparency"), shows(anc, clear)], [3]),
                ("unknown name", [buds(mode(2)), choose("loud"), choose(""), shows(anc)], [])):
            with self.subTest(name):
                world = World(steps + [World.leave]).run()
                self.assertIsNone(world.end)
                self.assertEqual(world.packets, OPENING + [mode(value).hex() for value in sent])

    def test_battery(self):
        whole = battery((2, 72, 1), (4, 77, 2), (8, 100, 2))
        three = {"battery": {"right": 72, "left": 77, "case": 100}}
        for name, packets, lines in (
                ("left, right and case", [whole, whole], [three]),
                ("disconnected part", [whole, battery((2, 72, 1), (4, 77, 2), (8, 0, 4))],
                 [three, {"battery": {"right": 72, "left": 77}}]),
                ("single part", [battery((1, 80, 2))], []),
                ("level over 100", [battery((2, 127, 2), (4, 0, 2))], [{"battery": {"left": 0}}]),
                ("beside the mode", [mode(2), whole], [{"mode": "anc"}, {"mode": "anc"} | three]),
                ("short", [whole[:6], whole[:-1], mode(2)[:7], b"\0"], []),
                ("not ours", [OTHER], [])):
            with self.subTest(name):
                world = World([buds(packet) for packet in packets] + [shows(*lines), World.leave]).run()
                self.assertIsNone(world.end)

    def test_battery_of_other_parts_is_an_answer(self):
        world = World([buds(battery((1, 80, 2))), later(3600), World.leave]).run()
        self.assertIsNone(world.end)


class SearchTests(unittest.TestCase):
    def test_model_and_adapter_for_apple_devices_only(self):
        def device(address, **more):
            values = {"Address": ("s", address)} | {key: ("s", value) for key, value in more.items()}
            return {"org.bluez.Device1": {key: {"type": kind, "data": value} for key, (kind, value) in values.items()}}

        earbuds, other = "bluetooth:v004Cp2027d8B34", "bluetooth:v054Cp0CD3d0200"
        reply = {"type": "a{oa{sa{sv}}}", "data": [{
            "/org/bluez/hci0": {"org.bluez.Adapter1": {"Address": {"type": "s", "data": "02:00:00:00:00:09"}}},
            "/org/bluez/hci1": {"org.bluez.Adapter1": {"Address": {"type": "s", "data": LOCAL}}},
            "/org/bluez/hci1/dev_1": device("02:00:00:00:00:02", Modalias=earbuds),
            "/org/bluez/hci1/dev_2": device("02:00:00:00:00:03", Modalias=other),
            "/org/bluez/hci1/dev_3": device("02:00:00:00:00:04")}]}
        stdin, keys = os.pipe()
        with os.fdopen(stdin) as quiet, os.fdopen(keys, "w"), mock.patch.object(sys, "stdin", quiet), \
                mock.patch.object(search.subprocess, "check_output", return_value=json.dumps(reply)):
            facts = search.devices("/org/bluez/hci1")
        self.assertEqual(facts, {"02:00:00:00:00:02": {"Modalias": earbuds, "Local": LOCAL},
                                 "02:00:00:00:00:03": {}, "02:00:00:00:00:04": {}})


if __name__ == "__main__":
    unittest.main()
