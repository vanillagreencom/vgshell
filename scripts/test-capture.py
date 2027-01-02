#!/usr/bin/env python3
"""Capture worker behaviour against stand-ins, plus behaviour-removing controls.

--nested REAL_GRIM OUTPUT WIDTH HEIGHT DISPLAY RUNTIME runs grim on that
confined output. The mode expectations come from Hyprland, never from a PNG.
No inherited desktop, bus or device environment reaches an offline child.
The fake service answers crop requests with fixed PNG bytes; nested rows
judge the actual held pixels, transforms and selected-box rendering.
"""
import json
import ctypes
import fcntl
import math
import io
import runpy
import os
from pathlib import Path
import re
import signal
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch
import zlib
import threading

REPO = Path(__file__).resolve().parent.parent
HELPER = REPO / "shell/plugins/vgs.capture/helper/capture.py"
FIXTURE = REPO / "scripts/smoke/fixtures/capture/tools.py"
TOOLS = ("grim", "slurp", "hyprctl", "tesseract", "wl-copy", "gpu-screen-recorder", "ffmpeg", "pw-dump")
# The actions whose worker crops its image from the freeze's held frame.
CROPPING = ("screenshot-area", "screenshot-window", "screenshot-display", "text")


def release_deadline_holds(helper):
    module = runpy.run_path(str(helper), run_name="capture_release_test")
    events, clock = [], [0.0]
    class Child:
        def __init__(self, name):
            self.name, self.killed = name, False
        def poll(self):
            return 0 if self.killed else None
        def send_signal(self, value):
            events.append(("signal", self.name))
        def wait(self, timeout=None):
            if timeout is not None:
                events.append(("wait", self.name))
                clock[0] += timeout
                raise subprocess.TimeoutExpired(self.name, timeout)
            return 0
        def kill(self):
            self.killed = True
    owner = module["Capture"].__new__(module["Capture"])
    owner.children = [Child(name) for name in ("recorder", "clipboard", "notice")]
    owner.recorder = owner.children[0]
    with patch.object(module["time"], "monotonic", lambda: clock[0]):
        owner.release()
    return clock[0] < 5 and all(c.killed for c in owner.children) and all(e[0] == "signal" for e in events[:3])


def release_deadline():
    assert release_deadline_holds(HELPER), "all capture children share the shell cleanup window"
    with tempfile.TemporaryDirectory(prefix="capture-release-control-") as directory:
        source = HELPER.read_text()
        needle = "child.wait(timeout=max(0, deadline - time.monotonic()))"
        assert source.count(needle) == 1
        control = Path(directory) / "capture.py"
        control.write_text(source.replace(needle, "child.wait(timeout=4)", 1))
        assert not release_deadline_holds(control), "per-child cleanup waits exceed the shell window"


def processing_progress():
    """Advance a fake clock through FFmpeg's protocol, not real sleeps.

    FFmpeg n9.1 fftools/ffmpeg.c print_report writes out_time_us=N or N/A,
    then progress=continue/end (https://ffmpeg.org/ffmpeg.html#Main-options).
    Only an increasing media timestamp keeps a processing child alive.
    """
    module = runpy.run_path(str(HELPER), run_name="capture_progress_test")
    stall = module["PROCESSING_STALL"]
    for name, reports, ends, wanted in [
        ("no-output", [], None, False),
        ("reports-without-advance", [(1, b"out_time_us=N/A\nprogress=continue\n"),
                                      (2, b"out_time_us=0\nprogress=continue\n"),
                                      (4, b"out_time_us=0\nprogress=continue\n")], None, False),
        ("regressing", [(1, b"out_time_us=100\nprogress=continue\n"),
                         (4, b"out_time_us=90\nprogress=continue\n")], None, False),
        ("advancing-past-stall", [(1, b"out_time_"), (1.1, b"us=100\nprogress=continue\n"),
                                 (4, b"out_time_us=200\nprogress=continue\n"),
                                 (7, b"out_time_us=300\nprogress=end\n")], 8, True),
        ("closed-pipe-live-child", [(1, b"")], None, False),
        ("exited", [], 0, True),
    ]:
        clock, queue, reaped = [0.0], list(reports), []
        class Child:
            stdout = io.BytesIO()
            returncode = None
            killed = False
            def poll(self):
                if ends is not None and clock[0] >= ends:
                    self.returncode = 0
                return self.returncode
            def kill(self):
                self.killed = True
            def communicate(self, timeout=None):
                assert self.killed or self.returncode == 0, name
                self.returncode = -signal.SIGKILL if self.killed else 0
                reaped.append(True)
                return b"", None
        child = Child()
        owner = module["Capture"].__new__(module["Capture"])
        owner.signalled = 0
        def select_progress(readers, *_):
            clock[0] += 0.1
            assert clock[0] < 4 * stall, "processing wait has no progress bound: " + name
            return ([child.stdout] if readers and queue and clock[0] >= queue[0][0] else [], [], [])
        with patch.object(module["time"], "monotonic", lambda: clock[0]), \
                patch.object(module["select"], "select", select_progress), \
                patch.object(module["os"], "read", lambda *_: queue.pop(0)[1]), \
                patch.object(child.stdout, "fileno", return_value=10):
            result = owner.wait_processing(child, io.BytesIO())
        assert result == wanted and child.killed == (not wanted) and reaped, name
        if name == "advancing-past-stall":
            assert clock[0] > stall, name


def window_source():
    """The service's windowRectangles body, led by the optionsWindow it calls, and the compositor provider that answers its onScreen."""
    service = (HELPER.parent.parent / "Service.qml").read_text()
    capabilities = (REPO / "shell/Core/Capabilities.qml").read_text()
    options = [line.strip() for line in service.splitlines() if line.startswith("    function optionsWindow(client) {")]
    assert len(options) == 1, "options window function boundary"
    start, end = "    function windowRectangles(clients, monitors) {\n", "\n    }\n\n    function outputRectangles(monitors)"
    assert service.count(start) == service.count(end) == 1, "window rectangle function boundary"
    body = options[0] + "\n" + service.split(start)[1].split(end)[0]
    start, end = "        compositor: ctx => {\n", "\n        },\n        configure:"
    assert capabilities.count(start) == capabilities.count(end) == 1, "compositor provider boundary"
    return body, capabilities.split(start)[1].split(end)[0]


def service_rectangles():
    """Hyprland's undrawn group tab must not reach either screenshot selector."""
    body, factory = window_source()
    before = " && shell.compositor.onScreen(window, monitors)"
    assert body.count(before) == 1, "service drawn-window control"
    no_query = body.replace(before, "")
    before = "out.onScreen = (window, monitors) => Dispatch.onScreen(window, monitors);"
    assert factory.count(before) == 1, "compositor drawn-window control"
    no_delegate = factory.replace(before, "out.onScreen = (window, monitors) => true;")
    assert no_query != body and no_delegate != factory
    before = "return clients.filter("
    assert body.count(before) == 1, "service window reply control"
    from_model = body.replace(before, "return Hyprland.toplevels.values.map(t => t.lastIpcObject).filter(")
    before = " && !optionsWindow(window)"
    assert body.count(before) == 1, "service options window control"
    options_offered = body.replace(before, "")
    program = r'''
const path = require("path");
const input = JSON.parse(process.argv[1]);
const Dispatch = require(path.join(input.repo, "bin/lib/qml-library.js")).load(path.join(input.repo, "shell/Core/Dispatch.js"));
const base = { mapped: true, hidden: false, visible: true, monitor: 0, workspace: { id: 1, name: "1" }, at: [10, 20], size: [80, 60], focusHistoryID: 0 };
const clients = [
    { ...base, address: "shown" },
    { ...base, address: "group-background", visible: false },
    { ...base, address: "other-workspace", workspace: { id: 2, name: "2" } },
    { ...base, address: "covered-regular", monitor: 1, workspace: { id: 2, name: "2" } },
    { ...base, address: "shown-special", monitor: 1, workspace: { id: -3, name: "special:pad" } },
    { ...base, address: "closed-special", workspace: { id: -4, name: "special:closed" } },
    { ...base, address: "unmapped", mapped: false },
    { ...base, address: "hidden", hidden: true },
    { ...base, address: "zero-width", size: [0, 60] },
    { ...base, address: "zero-height", size: [80, 0] },
    // The Capture options window a press in it closes; another shell window
    // stays a choice.
    { ...base, address: "capture-options", class: "org.vgs.shell", title: "Capture" },
    { ...base, address: "shell-settings", class: "org.vgs.shell", title: "Plugins" },
];
const monitors = [
    { id: 0, activeWorkspace: { id: 1, name: "1" }, specialWorkspace: { id: 0, name: "" } },
    { id: 1, activeWorkspace: { id: 2, name: "2" }, specialWorkspace: { id: -3, name: "special:pad" } },
];
// The model keeps a closed window that would be drawn and on the screen.
const Hyprland = { toplevels: { values: [...clients, { ...base, address: "closed" }].map(lastIpcObject => ({ lastIpcObject })) } };
function addresses(body, factory) {
    const compositor = new Function("Dispatch", "Compositor", "ctx", factory)(Dispatch, {}, { active: true });
    return new Function("clients", "monitors", "shell", "Hyprland", body)(clients, monitors, { compositor, manifest: { name: "Capture" } }, Hyprland).map(window => window.address);
}
const expected = JSON.stringify(["shown", "shown-special", "shell-settings"]);
console.log(JSON.stringify([
    addresses(input.body, input.factory),
    JSON.stringify(addresses(input.no_query, input.factory)) === expected,
    JSON.stringify(addresses(input.body, input.no_delegate)) === expected,
    JSON.stringify(addresses(input.from_model, input.factory)) === expected,
    JSON.stringify(addresses(input.options_offered, input.factory)) === expected,
]));
'''
    payload = dict(repo=str(REPO), body=body, factory=factory, no_query=no_query, no_delegate=no_delegate, from_model=from_model, options_offered=options_offered)
    result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    actual, query_control, delegate_control, model_control, options_control = json.loads(result.stdout)
    assert actual == ["shown", "shown-special", "shell-settings"], ("drawn screenshot windows", actual)
    assert not query_control, "omitting the drawn-window query must fail the same candidate readback"
    assert not delegate_control, "bypassing Dispatch.onScreen must fail the same candidate readback"
    assert not model_control, "reading Hyprland.toplevels must fail the same candidate readback"
    assert not options_control, "offering the Capture options window must fail the same candidate readback"


def restore_target():
    """The window a selection gives the keyboard back to, from one Hyprland reply.

    A press in the Capture options window then closes it, so the target is
    the window Hyprland focused last among those the focused monitor draws,
    the options window left out. Hyprland's focus history spans every
    workspace: a monitor that draws no other window gets none, so a restore
    never switches workspace. Each row: its clients by focus history, the
    monitors, and the target. Dispatch.onScreen judges what a monitor draws,
    through the compositor capability, as the service calls it.
    """
    service = (HELPER.parent.parent / "Service.qml").read_text()
    options = [line.strip() for line in service.splitlines() if line.startswith("    function optionsWindow(client) {")]
    offers = [line.strip() for line in service.splitlines() if line.startswith("    function offersWindows(name) {")]
    assert len(options) == len(offers) == 1, "selection helper function boundaries"
    body = "\n".join([options[0], offers[0]] + [service_function(service, name) for name in
        ("restoreTarget", "windowsRead", "outputRectangles", "windowRectangles")])
    _, factory = window_source()
    def client(address, ws, history, **extra):
        return {"address": "0x" + address, "class": "app", "title": address, "mapped": True, "hidden": False, "visible": True, "monitor": 0,
                "workspace": {"id": ws, "name": str(ws)}, "focusHistoryID": history, **extra}
    options_window = client("options", 1, 0, **{"class": "org.vgs.shell", "title": "Capture"})
    monitor = {"id": 0, "focused": True, "activeWorkspace": {"id": 1, "name": "1"}, "specialWorkspace": {"id": 0, "name": ""},
               "name": "READY", "x": -160, "y": 20, "width": 480, "height": 640, "scale": 2, "transform": 1}
    rows = [
        ("a press in the options window", [options_window, client("user", 1, 1), client("elsewhere", 2, 2)], [monitor], "user"),
        ("the options window is already gone", [client("user", 1, 0), client("elsewhere", 2, 1)], [monitor], "user"),
        ("another shell window was focused", [client("settings", 1, 0, **{"class": "org.vgs.shell", "title": "Plugins"}), client("user", 1, 1)], [monitor], "settings"),
        ("the only other window is on another workspace", [options_window, client("elsewhere", 2, 1)], [monitor], ""),
        ("an empty workspace with no options window", [client("elsewhere", 2, 0)], [monitor], ""),
        ("the shown special workspace", [options_window, client("scratch", -98, 1, workspace={"id": -98, "name": "special:term"}), client("user", 1, 2)],
         [{**monitor, "specialWorkspace": {"id": -98, "name": "special:term"}}], "scratch"),
        ("the other monitor's window", [options_window, client("beside", 3, 1, monitor=1)],
         [monitor, {"id": 1, "focused": False, "activeWorkspace": {"id": 3, "name": "3"}, "specialWorkspace": {"id": 0, "name": ""}}], ""),
        ("no monitor is focused", [options_window, client("user", 1, 1)], [{**monitor, "focused": False}], ""),
        ("an unmapped or hidden window", [options_window, client("gone", 1, 1, mapped=False), client("tab", 1, 2, hidden=True)], [monitor], ""),
    ]
    program = r'''
const path = require("path");
const input = JSON.parse(process.argv[1]);
const Dispatch = require(path.join(input.repo, "bin/lib/qml-library.js")).load(path.join(input.repo, "shell/Core/Dispatch.js"));
const compositor = new Function("Dispatch", "Compositor", "ctx", input.factory)(Dispatch, {}, { active: true });
const run = (body, clients, monitors) => {
    let snapshot = null;
    const job = { actionName: "screenshot-display", focusAddress: "", freezeCursor: true };
    const root = { windowsAsked: 7, activeJob: job, outputs: [{ name: "STALE" }],
        shell: { compositor, manifest: { name: "Capture" }, settings: { smart: false } } };
    const windowDeadline = { running: true, stop() { this.running = false; } };
    const read = new Function("root", "windowDeadline", "holdFreeze", "with(root) { " + body + "; return windowsRead; }")(
        root, windowDeadline, (held, cursor, value) => { if (held === job && cursor) snapshot = value; });
    read(7, job, { ok: true, clients, monitors });
    return [job.focusAddress, snapshot];
};
console.log(JSON.stringify([input.rows.map(([, clients, monitors]) => run(input.body, clients, monitors)), input.rows.map(([, clients, monitors]) => run(input.control, clients, monitors))]));
'''
    before = " && shell.compositor.onScreen(client, focused)"
    assert body.count(before) == 1, "restore target control"
    control = body.replace(before, "")
    payload = dict(repo=str(REPO), body=body, control=control, factory=factory, rows=rows)
    result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    actual, controlled = json.loads(result.stdout)
    for (name, _, monitors, want), (got, snapshot) in zip(rows, actual):
        assert got == want, (name, got)
        assert snapshot == {"windows": [], "outputs": [{key: value for key, value in m.items()
            if key in ("name", "x", "y", "width", "height", "scale", "transform")} for m in monitors]}, (name, snapshot)
    wrong = {name for (name, _, _, want), (got, _) in zip(rows, controlled) if got != want}
    assert "the only other window is on another workspace" in wrong, ("a target from the whole focus history must fail the other-workspace row", sorted(wrong))


def unread_windows():
    """A failed or late windows read ends only a selection that offers window boxes.

    Display, and Area or Record without Smart, need Hyprland's reply only for
    the window they give the keyboard back to, so they start without one.
    Each row: the action, Smart, and whether it starts or fails.
    """
    service = (HELPER.parent.parent / "Service.qml").read_text()
    offers = [line.strip() for line in service.splitlines() if line.startswith("    function offersWindows(name) {")]
    assert len(offers) == 1, "offered windows function boundary"
    body = "\n".join([offers[0]] + [service_function(service, name) for name in
        ("windowsUnread", "windowsRead", "freeze", "thaw", "outputRectangles")])
    rows = [("screenshot-display", True, "starts"), ("record-display", True, "starts"), ("screenshot-area", False, "starts"), ("record", False, "starts"),
            ("screenshot-area", True, "fails"), ("record", True, "fails"), ("screenshot-window", True, "fails"), ("record-window", False, "fails")]
    program = r'''
const input = JSON.parse(process.argv[1]);
const run = (body, action, smart) => {
    const seen = [];
    const job = { actionName: action, freezeCursor: true, write: line => seen.push(["write", line.split(" ")[0]]) };
    const root = { windowsAsked: 0, activeJob: job, freezeJob: null, selections: [action], outputs: [],
        shell: { settings: { smart }, compositor: { readWindows: callback => { root.reply = callback; } } } };
    const windowDeadline = { running: false, restart() { this.running = true; }, stop() { this.running = false; } };
    const scope = new Function("root", "windowDeadline", "holdFreeze", "with (root) { " + body + "; return {windowsUnread, windowsRead, freeze, thaw}; }");
    const methods = scope(root, windowDeadline, (held, cursor, snapshot) => seen.push(["hold", held === job, cursor, snapshot]));
    root.windowsRead = methods.windowsRead;
    methods.freeze(job, true);
    const requested = root.windowsAsked === 1 && windowDeadline.running && typeof root.reply === "function" && seen.length === 0;
    // Both failed reads and deadline expiry enter windowsUnread. Its generation
    // invalidates a later successful reply without launching a second worker.
    methods.windowsUnread();
    root.reply({ ok: true });
    const result = [requested, root.windowsAsked, seen.slice()];
    const late = ["cancel", "exit", "replacement", "expired"].map(kind => {
        seen.length = 0;
        root.activeJob = job;
        methods.freeze(job, true);
        if (kind === "replacement") root.activeJob = {};
        else if (kind === "expired") windowDeadline.stop();
        else { methods.thaw(job); if (kind === "exit") root.activeJob = null; }
        root.reply({ ok: true });
        return seen.length === 0;
    });
    return [result, late];
};
console.log(JSON.stringify([input.rows.map(([action, smart]) => run(input.body, action, smart)), input.rows.map(([action, smart]) => run(input.control, action, smart))]));
'''
    before = "        if (!offersWindows(job.actionName)) {\n            holdFreeze(job, job.freezeCursor, { windows: [], outputs: outputRectangles(outputs) });\n            return;\n        }\n"
    assert body.count(before) == 1, "unread windows control"
    control = body.replace(before, "")
    payload = dict(body=body, control=control, rows=rows)
    result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    actual, controlled = json.loads(result.stdout)
    def outcome(action, reading):
        (requested, asked, seen), late = reading
        if not requested or not all(late): return json.dumps(reading)
        if asked == 2 and seen == [["hold", True, True, {"windows": [], "outputs": []}]]: return "starts"
        if asked == 2 and seen == [["write", "freeze-refused"]]: return "fails"
        return json.dumps(reading)
    for (action, smart, want), reading in zip(rows, actual):
        assert outcome(action, reading) == want, (action, smart, reading)
    assert [outcome(action, r) for (action, _, _), r in zip(rows, controlled)] != [want for _, _, want in rows], "a read failure that ends every selection must fail the same table"

WINDOW_REPLIES = REPO / "scripts/fixtures/capture/hyprland-windows.json"


def recorded_windows():
    """Both Hyprland replies give the screenshot selectors the windows on the screen.

    VGS-2108: 0.57.0 writes no `id` for a workspace without a number, so a
    monitor's empty special workspace lost the `id` 0 the filter required and
    every regular window was dropped. The 0.57.0 reply is the one recorded on
    px13 and the 0.56.2 reply has that reply's windows in 0.56.2's shape. The
    control runs the same replies through Dispatch.js with that requirement
    restored: 0.57.0 must come back empty, 0.56.2 whole.
    """
    body, factory = window_source()
    replies = json.loads(WINDOW_REPLIES.read_text())
    dispatch = (REPO / "shell/Core/Dispatch.js").read_text()
    before = "&& !(m.specialWorkspace && m.specialWorkspace.name);"
    assert dispatch.count(before) == 1, "dispatch special workspace control"
    control = dispatch.replace(before, "&& (!m.specialWorkspace || m.specialWorkspace.id === 0);")
    program = r'''
const fs = require("fs");
const path = require("path");
const input = JSON.parse(process.argv[1]);
const lib = path.join(input.repo, "shell/Core");
const loadFrom = file => require(path.join(input.repo, "bin/lib/qml-library.js")).load(file);
const real = loadFrom(path.join(lib, "Dispatch.js"));
fs.mkdirSync(input.scratch, { recursive: true });
for (const name of ["HyprlandLayer.js", "MonitorLogic.js"]) fs.copyFileSync(path.join(lib, name), path.join(input.scratch, name));
fs.writeFileSync(path.join(input.scratch, "Dispatch.js"), input.control);
const old = loadFrom(path.join(input.scratch, "Dispatch.js"));
function addresses(Dispatch, clients, monitors) {
    const compositor = new Function("Dispatch", "Compositor", "ctx", input.factory)(Dispatch, {}, { active: true });
    return new Function("clients", "monitors", "shell", input.body)(clients, monitors, { compositor, manifest: { name: "Capture" } }).map(window => window.address);
}
const out = {};
for (const [version, reply] of Object.entries(input.replies)) {
    const special = JSON.parse(JSON.stringify(reply.monitors));
    special[0].specialWorkspace = { ...special[0].specialWorkspace, name: "special:term" };
    if (version === "0.56.2") special[0].specialWorkspace.id = -98;
    out[version] = [addresses(real, reply.clients, reply.monitors), addresses(real, reply.clients, special), addresses(old, reply.clients, reply.monitors)];
}
console.log(JSON.stringify(out));
'''
    with tempfile.TemporaryDirectory(prefix="capture-windows-") as scratch:
        payload = dict(repo=str(REPO), body=body, factory=factory, replies={v: replies[v] for v in ("0.57.0", "0.56.2")}, control=control, scratch=str(Path(scratch) / "control"))
        result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    got = json.loads(result.stdout)
    by_address = {c["address"]: c["workspace"]["name"] for c in replies["0.57.0"]["clients"]}
    regular, special_term = [a for a, n in by_address.items() if n == "3"], [a for a, n in by_address.items() if n == "special:term"]
    assert len(regular) == 1 and len(special_term) == 1, "fixture holds one window on the shown workspace and one on special:term"
    for version in ("0.57.0", "0.56.2"):
        shown, over_special, old_rule = got[version]
        assert shown == regular, (version, "windows on the shown workspace", shown)
        assert over_special == special_term, (version, "the special workspace a monitor shows hides the regular ones", over_special)
    assert got["0.56.2"][2] == regular, "the old requirement read the 0.56.2 reply"
    assert got["0.57.0"][2] == [], "the old requirement must drop every window of the 0.57.0 reply"


def delay_choice():
    """The window keeps the screenshot delay; Settings draws no field for it or a time limit.

    The Delay row's handler, the service's `launch` and its `setFromRequest`
    run in node against stand-ins. A control is a source copy that drops the
    behaviour and keeps the text around it.
    """
    plugin = HELPER.parent.parent
    manifest = json.loads((plugin / "manifest.json").read_text())
    options = (plugin / "Options.qml").read_text()
    service = (plugin / "Service.qml").read_text()

    def run(program, payload):
        result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
        assert result.returncode == 0, result.stderr
        return json.loads(result.stdout)

    def fields(manifest):
        # The Settings page draws one field per schema entry.
        return [key for key in ("delay", "timeout") if key in manifest["schema"]]

    def stored(manifest):
        # The keys the core reads from a plugins row, of the two.
        return [key for key in ("delay", "timeout") if key in manifest["settings"]]

    assert fields(manifest) == [] and stored(manifest) == ["delay"], "the manifest keeps the delay, with no field for it and no time limit"
    assert "browser" not in manifest["settings"] and "browser" not in manifest["schema"], "the capture manifest has no file manager setting"
    drawn = {**manifest, "settings": {**manifest["settings"], "timeout": 30}, "schema": {**manifest["schema"], "delay": {"type": "number", "label": "Delay"}, "timeout": {"type": "number", "label": "Limit"}}}
    assert fields(drawn) == ["delay", "timeout"] and stored(drawn) == ["delay", "timeout"], "control did not fail: delay-field-drawn"

    # The Delay row's handler, run with the second of two choices picked:
    # the `setting` requests the window sends.
    choose = """
const input = JSON.parse(process.argv[1]);
const sent = [];
const shell = { ipc: { call: (name, arg) => { sent.push([name, JSON.parse(arg)]); return "ok"; } } };
const root = { delayChoices: [{ value: 0 }, { value: 7 }], choiceIndex: () => 0, setting: () => 0 };
root.save = new Function("shell", "problem", "failedSave", "Reply", input.save + "; return save;")(shell, "", null, { saveRefusal: () => null });
new Function("root", "Qt", "currentIndex", "return " + input.handler)(root, { binding: read => read }, 0)(1);
console.log(JSON.stringify(sent));
"""
    def chosen(source):
        select = "                            model: root.delayChoices\n"
        assert source.count(select) == 1, "delay select boundary"
        start, end = "onActivated: ", "\n                            }\n"
        body = source[source.index(select):]
        body = body[body.index(start) + len(start):]
        return run(choose, {"save": service_function(source, "save"), "handler": body[:body.index(end) + len(end)]})
    wanted = [["setting", {"key": "delay", "value": 7}]]
    assert chosen(options) == wanted, "the Delay row saves the chosen delay"
    for name, before, after in [
        ("delay-unsaved", 'root.save("delay", root.delayChoices[index].value);', 'if (false) root.save("delay", root.delayChoices[index].value);'),
        ("delay-saved-elsewhere", 'root.save("delay", root.delayChoices[index].value);', 'root.save("cursor", root.delayChoices[index].value);'),
        ("save-unsent", "    function save(key, value) {\n", '    function save(key, value) {\n        return "ok";\n'),
    ]:
        assert options.count(before) == 1, name
        assert chosen(options.replace(before, after)) != wanted, "control did not fail: " + name

    # `launch` forwards the stored delay and ignores the removed settings.
    start = """
const input = JSON.parse(process.argv[1]);
const requests = [];
const workerComponent = { createObject: (parent, properties) => { requests.push(JSON.parse(properties.command[2])); return {}; } };
const launch = new Function("shell", "Hyprland", "Paths", "outputs", "outputRectangles", "workerComponent", "root", "helperPath", "publish", "jobs", "activeJob", input.body + "; return launch;")(
    { settings: input.settings }, { activeToplevel: null }, { stateDir: "/state" }, [], monitors => monitors, workerComponent, {}, "/helper", () => {}, [], null);
console.log(JSON.stringify([launch("screenshot", "NESTED"), requests]));
"""
    def launched(source):
        reply, requests = run(start, {"body": service_function(source, "launch"), "settings": {**manifest["settings"], "delay": 7, "timeout": 30, "browser": "fixture-browser --select %f"}})
        return (reply == "ok" and len(requests) == 1 and requests[0].get("delay") == 7
                and "timeout" not in requests[0] and "browser" not in requests[0])
    assert launched(service), "the worker's request carries the delay and omits removed settings"
    for name, before, after in [
        ("delay-unread", " delay: s.delay,", " delay: 0,"),
        ("delay-overwritten", "        const job = workerComponent.createObject(", "        request.delay = 0;\n        const job = workerComponent.createObject("),
        ("timeout-sent", " delay: s.delay,", " delay: s.delay, timeout: s.timeout,"),
    ]:
        assert service.count(before) == 1, name
        assert not launched(service.replace(before, after)), "control did not fail: " + name

    # The service writes only a delay the worker accepts: [value, written].
    writes = [[0, True], [3, True], [60, True], [61, False], [-1, False], [1.5, False], ["3", False], [True, False], [None, False]]
    program = '''
const input = JSON.parse(process.argv[1]);
const written = [];
const shell = { configure: { set: (key, value) => { written.push([key, value]); return "ok"; } } };
const setFromRequest = new Function("shell", input.body + "; return setFromRequest;")(shell);
const replies = input.values.map(value => setFromRequest(JSON.stringify({ key: "delay", value: value })) === "ok");
console.log(JSON.stringify([replies, written, setFromRequest(JSON.stringify({ key: "cursor", value: true }))]));
'''
    def written(source):
        return run(program, {"body": service_function(source, "setFromRequest"), "values": [value for value, _ in writes]})
    wanted = [[ok for _, ok in writes], [["delay", value] for value, ok in writes if ok] + [["cursor", True]], "ok"]
    assert written(service) == wanted, "the service writes only a delay in range"
    before = 'if (request.key === "delay" && !(Number.isInteger(request.value) && request.value >= 0 && request.value <= 60)) return "refused: setting=delay want=0..60";'
    assert service.count(before) == 1, "delay-unchecked"
    assert written(service.replace(before, "")) != wanted, "control did not fail: delay-unchecked"


def plant(root, config, log=None, *, worker_routes=False):
    """Put stand-ins first on PATH; each reads the same fixture world. With
    LOG, the hyprctl stand-in appends its call and exit records there."""
    root.mkdir(parents=True, exist_ok=True)
    (root / "bin").mkdir(exist_ok=True)
    (root / "config.json").write_text(json.dumps(config))
    logged = "" if log is None else f"os.environ['VGS_CAPTURE_LOG'] = {str(log)!r}\n"
    for tool in TOOLS:
        path = root / "bin" / tool
        path.write_text(f"#!{sys.executable}\nimport os, runpy\nos.environ['VGS_CAPTURE_FIXTURE'] = {str(root)!r}\nos.environ['VGS_CAPTURE_TOOL'] = {tool!r}\n{logged}runpy.run_path({str(FIXTURE)!r}, run_name='__main__')\n")
        path.chmod(0o755)
    if worker_routes:
        path = root / "bin/python3"
        path.write_text(f"#!{sys.executable}\n" + r"""import importlib.util
import json
import os
from pathlib import Path
import re
import sys
import time

state = Path(__file__).resolve().parent.parent
args = sys.argv[1:]
try:
    helper, variant = json.loads((state / "helper-route.json").read_text())
except FileNotFoundError:
    helper, variant = None, None

def python(argv):
    os.execv(sys.executable, [sys.executable, *argv])

if len(args) != 2 or args[0] != helper or (args[1] == "--notify") != (variant == "one-shot"):
    python(args)
if variant != "sequence":
    if re.fullmatch("[a-z-]+", variant) is None:
        sys.exit("capture: invalid private worker variant")
    copy = state.parent / f"tree-capture-worker-{variant}/shell/plugins/vgs.capture/helper/capture.py"
    python([str(copy), args[1]])
if json.loads(args[1])["action"] not in ("screenshot", "screenshot-area", "record"):
    python(args)

# A proxy process would break the worker's exec into wl-copy and change
# the PID the clipboard reader observes. Call the real worker here.
sys.argv = args
sys.path[0] = str(Path(helper).parent)
spec = importlib.util.spec_from_file_location("capture_sequence_worker", helper)
worker = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = worker
spec.loader.exec_module(worker)
emit, read_control = worker.emit, worker.Capture.read_control

def record(event, **fields):
    with (state / "sequence-timing.jsonl").open("a") as output:
        output.write(json.dumps(dict(at=time.monotonic(), pid=os.getpid(), event=event, **fields)) + "\n")

def observed_emit(event, **fields):
    record(event, **fields)
    return emit(event, **fields)

def observed_control(self, timeout=0):
    line = read_control(self, timeout)
    if line == "countdown-hidden":
        record(line)
    return line

worker.emit = observed_emit
worker.Capture.read_control = observed_control
sys.exit(worker.main())
""")
        path.chmod(0o755)


def fixture_image(root):
    """Fixed service output; nested rows, not this fake, judge actual pixels."""
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    data = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"\x00\x33\x66\x99")) + chunk(b"IEND", b""))
    config = json.loads((root / "config.json").read_text())
    return data + config.get("frame", "").encode()


def start_worker(argv, *, env, stdin, stdout, stderr, text=False):
    """A fake service consumes crop events and forwards unchanged progress.

    The forwarding pipe lets all existing phase observers read the same events.
    EOF closes it, including after an observer kills an unanswered worker.
    """
    proc = subprocess.Popen(argv, env=env, stdin=stdin, stdout=stdout, stderr=stderr, text=text)
    root = Path(env["HOME"]).parent
    payload = json.loads(argv[-1])
    raw = proc.stdout
    reader, writer = os.pipe()
    proc.stdout = os.fdopen(reader, "r" if text else "rb")
    REGISTERED[proc.pid] = threading.Event()
    WORKERS[os.fstat(proc.stdin.fileno() if stdin == subprocess.PIPE else stdin).st_ino] = proc.pid
    def relay():
        captures = 0
        try:
            for line in raw:
                event = json.loads(line)
                config = json.loads((root / "config.json").read_text())
                if event["event"] == "freeze":
                    captures += 1
                    assert REGISTERED[proc.pid].wait(5), "service control registration"
                    snapshot = config.get("snapshot", {"windows": payload.get("windows", []), "outputs": payload["outputs"]})
                    answer = config.get("freezeAnswer", "frozen " + json.dumps(snapshot))
                    if answer is not None:
                        os.write(CONTROLS[proc.pid], (answer + "\n").encode())
                if event["event"] == "countdown" and event["remaining"] == 0 and config.get("autoCountdown"):
                    (root / "countdown-captures").write_text(str(captures + len(tool_calls(root, "grim"))))
                    os.write(CONTROLS[proc.pid], b"countdown-hidden\n")
                if event["event"] == "crop":
                    with (root / "crop-requests.jsonl").open("a") as log:
                        log.write(json.dumps(event) + "\n")
                    crop = Path(event["path"])
                    assert crop.is_absolute() and crop.is_file() and crop.stat().st_size == 0
                    answer = config.get("cropAnswer", "cropped")
                    if answer == "cropped":
                        crop.write_bytes(fixture_image(root))
                    if answer is not None:
                        os.write(CONTROLS[proc.pid], (answer + "\n").encode())
                os.write(writer, line.encode() if text else line)
        finally:
            raw.close()
            os.close(writer)
    thread = threading.Thread(target=relay, daemon=True)
    thread.start()
    return proc


CONTROLS = {}
WORKERS = {}
REGISTERED = {}


def crop_requests(root):
    path = root / "crop-requests.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []


def geometry_object(geometry):
    values = map(int, re.fullmatch(r"(-?\d+),(-?\d+) (\d+)x(\d+)", geometry).groups())
    return dict(zip(("x", "y", "width", "height"), values))


def screenshot_capture_counts(base, world):
    """Every mode captures once, and a delayed capture starts after countdown.

    The service fake counts freeze requests; the tool fixture counts grim.
    The nested row separately verifies the held view's actual pixel source.
    """
    def holds(helper, suffix):
        for action in ("screenshot-area", "screenshot-window", "screenshot-display", "screenshot", "screenshot-all"):
            for delay in (0, 1):
                root = world(f"count-{suffix}-{action}-{delay}", autoCountdown=True)
                payload = request(root, action)
                payload.update(delay=delay, windows=[WINDOW], processing="save")
                code, messages, err = worker(root, payload, helper)
                names = [event["event"] for event in messages]
                selected = action in CROPPING
                if (code != 0 or names[-1:] != ["saved"]
                        or names.count("freeze") != int(selected)
                        or len(tool_calls(root, "grim")) != int(not selected)
                        or len(crop_requests(root)) != int(selected)):
                    return False
                if delay and (names[:2] != ["countdown", "countdown"] or messages[1]["remaining"] != 0):
                    return False
                if delay and (root / "countdown-captures").read_text() != "0":
                    return False
        return True
    assert holds(HELPER, "actual"), "screenshot mode/delay capture count and order"
    source = HELPER.read_text()
    before = '        if path is None:\n            emit("copied")'
    assert source.count(before) == 1
    control = base / "second-capture.py"
    control.write_text(source.replace(before, '        self.run(["grim", "-g", "10,20 80x60", "-"], timeout=CAPTURE_TIMEOUT, stdout=subprocess.PIPE)\n' + before))
    assert not holds(control, "second"), "a second screen capture must fail the same count table"


def freeze_crop_cases(base, world):
    """Only frozen permits selection; one crop answer owns the PNG write.

    Cancel or failure while writing keeps the previous clipboard and removes
    the acquired file. The no-ready control reaches the same service table.
    """
    module = runpy.run_path(str(HELPER), run_name="capture_ready_test")
    owner = module["Capture"].__new__(module["Capture"])
    snapshot = {"windows": [], "outputs": []}
    owner.read_control = lambda left: "frozen " + json.dumps(snapshot) if left > 0 else None
    # A reply just after the service's 10-second read deadline still has
    # the core-ready opportunity. Inject elapsed time, not a real delay.
    with patch.object(module["time"], "monotonic", side_effect=[0, 10.5]), \
            patch.dict(owner.frozen.__globals__, {"emit": lambda *args, **kwargs: None}):
        assert owner.frozen() == snapshot, "one waiter must cover the read and frame-ready phases"
    source = HELPER.read_text()
    needle = "CAPTURE_TIMEOUT = 10\n"
    assert source.count(needle) == 1
    source = source.replace(needle, "CAPTURE_TIMEOUT = 1\n")
    needle = "FREEZE_TIMEOUT = 20\n"
    assert source.count(needle) == 1
    source = source.replace(needle, "FREEZE_TIMEOUT = 1\n")
    helper = base / "crop-handshake.py"
    helper.write_text(source)
    rows = [
        ("ready", {}, 0, "saved", True),
        ("refused", {"freezeAnswer": "freeze-refused refused: freeze=busy holder=acme.freeze"}, 1, "error", False),
        ("freeze-cancel", {"freezeAnswer": "cancel"}, 0, "cancelled", False),
        ("empty-targets", {"snapshot": {"windows": [], "outputs": []}}, 1, "error", False),
        ("unanswered-freeze", {"freezeAnswer": None}, 1, "error", False),
        ("crop-failed", {"cropAnswer": "crop-failed save"}, 1, "error", True),
        ("crop-cancel", {"cropAnswer": "cancel"}, 0, "cancelled", True),
        ("unanswered-crop", {"cropAnswer": None}, 1, "error", True),
    ]
    def holds(binary, suffix):
        for name, config, status, terminal, selected in rows:
            root = world("handshake-" + suffix + "-" + name, **config)
            (root / "clipboard").write_bytes(b"previous clipboard")
            code, messages, err = worker(root, request(root, "screenshot-area"), binary, timeout=4)
            if code != status or not messages or messages[-1]["event"] != terminal or not thawed(messages):
                return False
            if bool(tool_calls(root, "slurp")) != selected or tool_calls(root, "grim"):
                return False
            if terminal == "saved":
                if Path(messages[-1]["path"]).read_bytes() != fixture_image(root):
                    return False
            elif list((root / "pictures").glob("*.png")) or (root / "clipboard").read_bytes() != b"previous clipboard":
                return False
        return True
    assert holds(helper, "actual"), "freeze readiness and crop completion/cancellation"
    needle = "snapshot = self.frozen(cursor)"
    assert source.count(needle) == 1
    control = base / "unawaited-freeze.py"
    control.write_text(source.replace(needle, 'snapshot = {"windows": request.get("windows", []), "outputs": request["outputs"]}; emit("freeze", cursor=cursor)'))
    assert not holds(control, "unawaited"), "selection without the ready answer must fail the same table"

def events(output):
    return [json.loads(line) for line in output.splitlines()]


def answer_freeze(control, payload, root):
    """The service's one ready acknowledgement; crop replies follow requests."""
    pid = WORKERS[os.fstat(control).st_ino]
    CONTROLS[pid] = control
    REGISTERED[pid].set()


def thawed(messages):
    """Whether every freeze the worker asked for it also ended."""
    names = [message["event"] for message in messages]
    return names.count("freeze") == names.count("thaw")


def calls(root):
    path = root / "calls.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []


def request(root, action):
    """The service's request with the manifest's default settings."""
    return {"action": action, "output": "NESTED", "folder": str(root / "pictures"), "recordFolder": str(root / "videos"), "audio": "desktop", "smart": False,
            "quality": "very_high", "frameRate": 60, "codec": "auto", "constantFrameRate": True, "recordCursor": False, "audioSources": [],
            "webcam": False, "webcamDevice": "", "postProcess": True, "ocrLanguages": "eng", "stateDir": str(root / "state"),
            "viewer": "imv %f", "editor": "satty --filename %f --output-filename %f", "player": "mpv %f",
            "outputs": [{"x": 0, "y": 0, "width": 320, "height": 240, "name": "NESTED", "scale": 1, "transform": 0}]}


def environment(root, config):
    env = {"PATH": str(root / "bin"), "HOME": str(root / "home"), "XDG_CONFIG_HOME": str(root / "home/.config"), "LC_ALL": "C", "VGS_TEST_RUN": "1"}
    if "real" in config:
        env.update(WAYLAND_DISPLAY=config["display"], XDG_RUNTIME_DIR=config["runtime"])
    return env


def wait_for(path, proc):
    # A stand-in writes its marker once it is ready; the helper may exit first.
    deadline = time.monotonic() + 5
    while not path.exists() and proc.poll() is None and time.monotonic() < deadline:
        time.sleep(0.01)


def worker(root, payload, helper=HELPER, recording=False, line=None, timeout=10, ready="slurp-ready"):
    """Run the helper with its control pipe held open, as the service holds it.

    LINE is written once the READY marker exists; recording writes `stop`.
    A helper still running after TIMEOUT is killed and answers None.
    """
    config = json.loads((root / "config.json").read_text())
    control, writer = os.pipe()
    proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config), stdin=control, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    os.close(control)
    try:
        answer_freeze(writer, payload, root)
        if line is not None:
            wait_for(root / ready, proc)
            os.write(writer, line.encode())
        if recording:
            wait_for(root / "recorder-ready", proc)
            try:
                os.write(writer, b"stop\n")
            except BrokenPipeError:
                # The helper already ended, as after a recorder failure.
                pass
        try:
            out, err = proc.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.communicate()
            return None, [], "timeout"
        return proc.returncode, events(out), err
    finally:
        os.close(writer)


def alive(root, tool):
    """Pids of TOOL's stand-ins that still run."""
    pids = []
    for marker in root.glob(tool + "-pid-*"):
        pid = int(marker.name.removeprefix(tool + "-pid-"))
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            continue
        pids.append(pid)
    return pids


def area_holds(root, payload, helper):
    """An area capture saves the service's selected PNG, and runs no grim
    before or after the selection, while
    the service's pipe stays open."""
    code, output, err = worker(root, payload, helper, timeout=5)
    tools = [row["tool"] for row in calls(root)]
    return (code == 0 and output[-1]["event"] == "saved" and "grim" not in tools and "slurp" in tools
            and output[0] == {"event": "freeze", "cursor": False}
            and Path(output[-1]["path"]).is_file() and not alive(root, "slurp") and thawed(output)
            and Path(output[-1]["path"]).read_bytes() == fixture_image(root)
            and crop_requests(root)[0]["geometry"] == {"x": 10, "y": 20, "width": 80, "height": 60})


def freeze_released_holds(root, payload, config, helper):
    """The capture PID becomes the clipboard provider after releasing its freeze."""
    proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        answer_freeze(proc.stdin.fileno(), payload, root)
        names = []
        while not names or names[-1] not in ("saved", "copied", "cancelled", "error"):
            line = proc.stdout.readline()
            if not line:
                break
            names.append(json.loads(line)["event"])
        saved = names[-1:] == ["saved"] and "thaw" in names
        deadline = time.monotonic() + 1
        marker = root / f"clipboard-ready-{proc.pid}"
        while not marker.exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.01)
        command = Path(f"/proc/{proc.pid}/cmdline").read_bytes() if proc.poll() is None else b""
        return saved and marker.exists() and str(helper).encode() not in command
    finally:
        proc.kill()
        proc.communicate(timeout=5)


def screenshot_holds(root, payload, helper, dimensions):
    code, output, err = worker(root, payload, helper)
    if code or not output or output[-1]["event"] != "saved":
        return False
    image = Path(output[-1]["path"]).read_bytes()
    copied = root / "clipboard"
    argv = next(c["args"] for c in calls(root) if c["tool"] == "grim")
    return (image[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", image[16:24]) == dimensions
            and argv[:2] == ["-o", payload["output"]] and copied.exists() and copied.read_bytes() == image)


def record_holds(root, payload, helper):
    code, output, err = worker(root, payload, helper, recording=True)
    recorder = [c for c in calls(root) if c["tool"] == "gpu-screen-recorder"]
    return (code == 0 and output[-1]["event"] == "saved" and len(recorder) == 1
            and recorder[0]["args"][:4] == ["-w", "region", "-region", "80x60+10+20"]
            and Path(output[-1]["path"]).read_bytes() == b"finalized"
            and (root / "signal").read_text() == str(signal.SIGINT))


def language_data_error_holds(root, helper, languages="eng"):
    """An installed OCR tool without a language's data reports its cause and keeps the clipboard."""
    (root / "clipboard").write_bytes(b"previous clipboard")
    payload = request(root, "text")
    payload["ocrLanguages"] = languages
    code, output, err = worker(root, payload, helper)
    return (code == 1 and [message["event"] for message in output] == ["freeze", "crop", "thaw", "error"]
            and output[-1].get("reason") == "language-data-unavailable"
            and (root / "clipboard").read_bytes() == b"previous clipboard"
            and not any(call["tool"] == "wl-copy" for call in calls(root)))


def killed_owner_holds(root, payload, config, helper=HELPER):
    """End the owned provider, or kill the recorder helper and reap its child."""
    clipboard = payload["action"] == "screenshot"
    ready = "clipboard-ready-" if clipboard else "recorder-ready"
    proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    pid = None
    try:
        answer_freeze(proc.stdin.fileno(), payload, root)
        deadline = time.monotonic() + 5
        while not list(root.glob(ready + "*")) and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.01)
        markers = list(root.glob(ready + "*"))
        assert len(markers) == 1, "owned tool readiness"
        pid = int(markers[0].name.removeprefix(ready)) if clipboard else int(markers[0].read_text())
        if clipboard:
            expected_event = "copied" if payload.get("processing") == "copy" else "saved"
            assert json.loads(proc.stdout.readline())["event"] == expected_event and proc.poll() is None, "copy completes while provider lives"
            if expected_event == "copied":
                grims = [row["args"] for row in calls(root) if row["tool"] == "grim"]
                assert not Path(grims[-1][-1]).exists() and not (root / "pictures").exists(), "scratch ends before clipboard ownership"
                assert (root / "clipboard").read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), "copy bytes stay available"
        if clipboard:
            assert pid == proc.pid, "only wl-copy, with the capture PID, owns the clipboard"
            proc.terminate()
            proc.communicate(timeout=5)
            stopped = root / ("clipboard-signal-" + str(pid))
            pid = None
            return proc.returncode == 0 and stopped.read_text() == str(signal.SIGTERM)
        proc.kill()
        try:
            proc.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            return False
        deadline = time.monotonic() + 2
        while True:
            waited, _ = os.waitpid(pid, os.WNOHANG)
            if waited:
                break
            if time.monotonic() >= deadline:
                return False
            time.sleep(0.01)
        stopped = root / ("clipboard-signal-" + str(pid)) if clipboard else root / "signal"
        pid = None
        expected = signal.SIGTERM if clipboard else signal.SIGINT
        return (stopped.exists() and stopped.read_text() == str(expected)
                and (clipboard or next((root / "videos").glob("*.mp4")).read_bytes() == b"finalized"))
    finally:
        if proc.poll() is None:
            proc.kill()
        if pid is not None:
            waited, _ = os.waitpid(pid, os.WNOHANG)
            if waited == 0:
                os.kill(pid, signal.SIGKILL)
                os.waitpid(pid, 0)
        proc.communicate(timeout=5)


def choice_holds(root, helper, payload, geometry=None, boxes=None, cursor=False, processing="save-copy", selection=True):
    code, messages, err = worker(root, payload, helper)
    if code != 0 or not messages:
        return False
    grims = [row["args"] for row in calls(root) if row["tool"] == "grim"]
    if selection and payload["action"] != "screenshot-all":
        # No grim at all: a crop of the held frame the core wrote, which
        # carries the pointer when the freeze asked for it.
        image = Path(messages[-1]["path"]).read_bytes() if messages[-1].get("path") else (root / "clipboard").read_bytes() if (root / "clipboard").exists() else b""
        if grims or image != fixture_image(root) or (geometry is not None and crop_requests(root)[-1]["geometry"] != geometry_object(geometry)):
            return False
        if messages[0] != {"event": "freeze", "cursor": cursor}:
            return False
    else:
        if not grims:
            return False
        args = grims[-1]
        if geometry is not None and args[:2] != ["-g", geometry]:
            return False
        if ("-c" in args) != cursor:
            return False
    if selection and [message["event"] for message in messages] != ["freeze", "selection-ended", "crop", "thaw", "copied" if processing == "copy" else "saved"]:
        return False
    if boxes is not None:
        slurps = [row for row in calls(root) if row["tool"] == "slurp"]
        if not slurps or "-r" not in slurps[-1]["args"] or (root / "slurp-input").read_text() != boxes:
            return False
    if processing == "copy":
        return (messages[-1]["event"] == "copied" and "path" not in messages[-1] and "actions" not in messages[-1]
                and not (root / "pictures").exists() and all(not Path(row["path"]).exists() for row in crop_requests(root))
                and (root / "clipboard").exists())
    if messages[-1]["event"] != "saved" or not Path(messages[-1]["path"]).is_file():
        return False
    if processing == "save":
        return (root / "clipboard").read_bytes() == b"previous clipboard" and not any(row["tool"] == "wl-copy" for row in calls(root))
    return (root / "clipboard").read_bytes() == Path(messages[-1]["path"]).read_bytes()


def delay_holds(root, payload, helper, cancel=False, acknowledge=True, cancel_after_hidden=False,
                snapshot=None, boxes=None, geometry=None):
    config = json.loads((root / "config.json").read_text())
    control, writer = os.pipe()
    proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config),
                            stdin=control, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    os.close(control)
    answer_freeze(writer, payload, root)
    observed = []
    valid = True
    started = time.monotonic()
    try:
        # Each line is a readiness barrier. The deadline bounds mutated copies
        # that drop ticks, cancellation, or the completion acknowledgement.
        deadline = time.monotonic() + 4
        lines, ended = Lines(proc.stdout), False
        while not ended and not lines.closed and time.monotonic() < deadline:
            for message in lines.read(min(0.05, max(0, deadline - time.monotonic()))):
                observed.append(message)
                if message["event"] == "countdown":
                    valid = valid and not (root / "pictures").exists() and thawed(observed)
                    if message["remaining"] == 0:
                        valid = valid and time.monotonic() - started >= payload["delay"]
                        if acknowledge:
                            config["frame"] = "after-countdown"
                            if snapshot is not None:
                                config["snapshot"] = snapshot
                            (root / "config.json").write_text(json.dumps(config))
                            os.write(writer, b"countdown-hidden\n" + (b"cancel\n" if cancel_after_hidden else b""))
                    elif cancel:
                        os.write(writer, b"cancel\n")
                ended = ended or message["event"] in ("saved", "copied", "cancelled", "error")
        out, err = proc.communicate(timeout=1)
        observed.extend(events(out))
        ticks = [m["remaining"] for m in observed if m["event"] == "countdown"]
        if cancel or cancel_after_hidden:
            wanted = list(range(payload["delay"], -1, -1)) if cancel_after_hidden else [payload["delay"]]
            return (valid and proc.returncode == 0 and ticks == wanted and observed[-1]["event"] == "cancelled"
                    and not list((root / "pictures").glob("*.png")) and not (root / "clipboard").exists())
        if not acknowledge:
            return valid and proc.returncode == 1 and ticks == [1, 0] and observed[-1].get("reason") == "timeout" and not (root / "pictures").exists()
        return (valid and proc.returncode == 0 and ticks == list(range(payload["delay"], -1, -1))
                and observed[-1]["event"] == "saved" and Path(observed[-1]["path"]).read_bytes().endswith(b"after-countdown")
                and (boxes is None or (root / "slurp-input").read_text() == boxes)
                and (geometry is None or [crop["geometry"] for crop in crop_requests(root)] == [geometry_object(geometry)]))
    except subprocess.TimeoutExpired:
        return False
    finally:
        os.close(writer)
        if proc.poll() is None:
            proc.kill()
        proc.communicate(timeout=5)


def held_grim_cancel_holds(root, payload, helper):
    """A cancel during the held grim run ends the capture with no file and the clipboard kept."""
    config = json.loads((root / "config.json").read_text())
    (root / "clipboard").write_bytes(b"previous clipboard")
    control, writer = os.pipe()
    proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config), stdin=control, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    os.close(control)
    try:
        answer_freeze(writer, payload, root)
        wait_for(root / "grim-ready", proc)
        os.write(writer, b"cancel\n")
        (root / "grim-release").touch()
        try:
            out, _ = proc.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.communicate()
            return False
    finally:
        os.close(writer)
    return (proc.returncode == 0 and [m["event"] for m in events(out)][-1:] == ["cancelled"]
            and not list((root / "pictures").glob("*.png")) and (root / "clipboard").read_bytes() == b"previous clipboard")


def timeout_holds(root, helper, action):
    code, messages, err = worker(root, request(root, action), helper, timeout=3)
    return (code == 1 and messages[-1].get("reason") == "timeout" and not alive(root, "grim")
            and thawed(messages) and not list((root / "pictures").glob("*.png")))


def refusal_holds(root, helper, payload, reason):
    code, messages, err = worker(root, payload, helper, timeout=3)
    return (code == 1 and bool(messages) and messages[-1]["event"] == "error" and messages[-1].get("reason") == reason
            and not (root / "pictures").exists() and not (root / "clipboard").exists()
            and not any(row["tool"] in ("slurp", "grim", "wl-copy") for row in calls(root)))


def screenshot_choices(base, source):
    def world(name, **config):
        root = base / ("choices-" + name)
        plant(root, config)
        return root
    window = {"x": 10, "y": 20, "width": 80, "height": 60, "address": "0x1"}
    outer = {"x": 0, "y": 0, "width": 200, "height": 160, "address": "0x2"}
    outputs = [{"x": -160, "y": -40, "width": 160, "height": 240, "name": "LEFT", "scale": 1, "transform": 0},
               {"x": 0, "y": 20, "width": 320, "height": 180, "name": "NESTED", "scale": 1, "transform": 0}]
    cases = [
        ("smart-window", "screenshot-area", "30,40 1x1", "10,20 80x60", True, [outer, window], None),
        ("smart-output", "screenshot-area", "250,40 1x1", "0,20 320x180", True, [outer, window], None),
        ("region", "screenshot-area", "30,40 1x1", "30,40 1x1", False, [window], None),
        ("threshold", "screenshot-area", "30,40 5x4", "30,40 5x4", True, [window], None),
        ("window", "screenshot-window", "10,20 80x60", "10,20 80x60", True, [window], "10,20 80x60\n"),
        ("display", "screenshot-display", "-160,-40 160x240", "-160,-40 160x240", True, [window], "-160,-40 160x240\n0,20 320x180\n"),
        ("all", "screenshot-all", None, "-160,-40 480x240", True, [window], None),
    ]
    for name, action, selected, geometry, smart, windows, boxes in cases:
        root = world(name, **({"geometry": selected} if selected else {}))
        payload = request(root, action)
        payload.update(windows=windows, outputs=outputs, smart=smart)
        assert choice_holds(root, HELPER, payload, geometry, boxes, selection=action != "screenshot-all"), name
    root = world("smart-focus-tie", geometry="30,40 1x1")
    payload = request(root, "screenshot-area")
    payload.update(smart=True, windows=[{**window, "focus": 2}, {**window, "x": 20, "focus": 1}])
    assert choice_holds(root, HELPER, payload, geometry="20,20 80x60"), "focus orders equal-sized windows"
    for name, scale, transform, width, height, expected in [
        ("scaled-output", 2, 0, 640, 480, "-160,20 480x240"),
        ("rotated-output", 1, 1, 240, 160, "-160,20 480x240"),
        ("flipped-output", 1, 5, 240, 160, "-160,20 480x240"),
    ]:
        root = world(name)
        payload = request(root, "screenshot-all")
        payload["outputs"] = [
            {"x": -160, "y": 20, "width": width, "height": height, "scale": scale, "transform": transform, "name": "LEFT"},
            {"x": 0, "y": 20, "width": 320, "height": 180, "scale": 1, "transform": 0, "name": "NESTED"},
        ]
        assert choice_holds(root, HELPER, payload, geometry=expected, selection=False), name
    for name, processing, cursor in [("cursor", "save-copy", True), ("copy", "copy", False), ("save", "save", False)]:
        root = world(name)
        (root / "clipboard").write_bytes(b"previous clipboard")
        payload = request(root, "screenshot")
        payload.update(processing=processing, cursor=cursor)
        # Save needs no clipboard command, even when that command is absent.
        if processing == "save":
            (root / "bin/wl-copy").unlink()
        assert choice_holds(root, HELPER, payload, cursor=cursor, processing=processing, selection=False), name
    # A selection's cursor setting asks the core for the pointer in the held
    # frame the selection is cropped from.
    root = world("cursor-area")
    payload = request(root, "screenshot-area")
    payload["cursor"] = True
    assert choice_holds(root, HELPER, payload, geometry="10,20 80x60", cursor=True), "the cursor option reaches the held frame"
    root = world("copy-ignores-save-folder")
    payload = request(root, "screenshot")
    payload.update(processing="copy", folder="relative")
    assert choice_holds(root, HELPER, payload, processing="copy", selection=False), "copy ignores save folder"
    for action in ("screenshot-window", "screenshot-display", "screenshot-all"):
        root = world("empty-" + action)
        payload = request(root, action)
        payload.update(windows=[], outputs=[])
        assert refusal_holds(root, HELPER, payload, "no-targets"), action
    invalid_settings = [
        ("delay", -1, "invalid-delay"), ("delay", 61, "invalid-delay"), ("delay", 1.5, "invalid-delay"), ("delay", True, "invalid-delay"),
        ("processing", "edit", "invalid-processing"),
    ]
    for index, (setting, value, reason) in enumerate(invalid_settings):
        root = world("invalid-setting-" + str(index))
        payload = request(root, "screenshot")
        payload[setting] = value
        assert refusal_holds(root, HELPER, payload, reason), (setting, value)
    # The helper's fixed bound at one second, so a wait it must end fits
    # the deadline of its case. The capture row waits out the shipped bound.
    bound = "CAPTURE_TIMEOUT = 10\n"
    assert source.count(bound) == 1, "tool bound"
    quick = base / "quick-bound.py"
    quick.write_text(source.replace(bound, "CAPTURE_TIMEOUT = 1\n"))
    fresh = {"windows": [{**window, "x": 210, "y": 60, "width": 100, "height": 70}],
             "outputs": [{"name": "READY", "x": 200, "y": 40, "width": 480, "height": 640, "scale": 2, "transform": 1}]}
    for name, action, smart, cancel, acknowledge, cancel_after_hidden in [
        ("delay", "screenshot-area", False, False, True, False),
        ("delay-cancel", "screenshot-area", False, True, True, False),
        ("delay-ack", "screenshot-area", False, False, False, False),
        ("delay-hidden-cancel", "screenshot-area", False, False, True, True),
        ("delay-moved-window", "screenshot-window", True, False, True, False),
        ("delay-moved-smart", "screenshot-area", True, False, True, False),
    ]:
        moved = name.startswith("delay-moved")
        selected = "220,70 1x1" if smart and action == "screenshot-area" else "210,60 100x70"
        root = world(name, **({"geometry": selected} if moved else {}))
        payload = request(root, action)
        payload.update(delay=1, smart=smart, windows=[window])
        if moved:
            payload["outputs"] = []
        boxes = ("210,60 100x70\n" + ("200,40 320x240\n" if action == "screenshot-area" else "")) if moved else None
        assert delay_holds(root, payload, HELPER if acknowledge else quick, cancel=cancel, acknowledge=acknowledge,
                           cancel_after_hidden=cancel_after_hidden, snapshot=fresh if moved else None,
                           boxes=boxes, geometry="210,60 100x70" if moved else None), name
    before = "                args, boxes, mode = self.targets(request)\n"
    assert source.count(before) == 1
    ready = "            snapshot = self.frozen(cursor)\n"
    assert source.count(ready) == 1
    early = source.replace(before, "").replace(ready,
        "            args, boxes, mode = self.targets(request)\n            snapshot = self.frozen(cursor)\n")
    assert early != source
    helper = base / "stale-delay-targets.py"
    helper.write_text(early)
    for action, selected, boxes in [
        ("screenshot-window", "210,60 100x70", "210,60 100x70\n"),
        ("screenshot-area", "220,70 1x1", "210,60 100x70\n200,40 320x240\n"),
    ]:
        root = world("stale-" + action, geometry=selected)
        payload = request(root, action)
        payload.update(delay=1, smart=True, windows=[window])
        assert not delay_holds(root, payload, helper, snapshot=fresh, boxes=boxes, geometry="210,60 100x70"), action
    # A held grim run; a selection runs none.
    root = world("timeout-screenshot", grimHold=True)
    assert timeout_holds(root, quick, "screenshot"), "screenshot"
    # A cancel while a screenshot's file is written.
    for kind, (action, call) in HELD_CANCELS.items():
        root = world(kind, grimHeldCall=call)
        assert held_grim_cancel_holds(root, request(root, action), HELPER), kind
    mutations = [
        ("invalid-delay-accepted", 'if type(delay) is not int or not 0 <= delay <= 60:', 'if False:', "invalid-delay"),
        ("invalid-processing-accepted", 'if processing not in ("save-copy", "copy", "save"):', 'if False:', "invalid-processing"),
        ("empty-selection-accepted", 'if mode in ("window", "display") and not boxes:', 'if False:', "empty-selection"),
        ("empty-displays-accepted", 'outputs = request.get("outputs", [])\n                if not outputs:', 'outputs = request.get("outputs", [])\n                if False:', "empty-displays"),
        ("smart-snap", 'picked = rectangle_geometry(target), tuple(str(target[k]) for k in ("x", "y", "width", "height"))', 'picked = picked', "smart"),
        ("window-boxes", 'boxes = windows\n', 'boxes = outputs\n', "window"),
        ("display-boxes", 'boxes = outputs\n', 'boxes = windows\n', "display"),
        ("all-bounds", 'args = ["grim", "-g", f"{left},{top} {right - left}x{bottom - top}"]', 'args = ["grim", "-o", request["output"]]', "all"),
        ("no-scale", 'width = round(output["width"] / output["scale"])', 'width = round(output["width"])', "scale"),
        ("no-rotation", 'if output["transform"] in (1, 3, 5, 7):', 'if False:', "rotation"),
        ("no-cursor", 'args = args + (["-c"] if request.get("cursor", False) else [])', 'args = args', "cursor"),
        ("no-crop-cursor", 'cursor=request.get("cursor", False)', 'cursor=False', "crop-cursor"),
        ("copy-saves", 'if processing == "copy":', 'if False:', "copy"),
        ("save-copies", 'if processing != "save":', 'if True:', "save"),
        ("no-delay", 'if not self.countdown(delay):', 'if False:', "delay"),
        ("delay-ignores-cancel", 'if self.cancelled(max(0, deadline - time.monotonic())):\n                    return False', 'if self.read_control(max(0, deadline - time.monotonic())) == "":\n                    return False', "cancel"),
        ("no-timeout", 'stdout, stderr = self.wait(child, timeout=timeout)', 'stdout, stderr = self.wait(child)', "timeout"),
        ("written-ignores-cancel", '            if self.cancelled():\n                raise CaptureCancelled()\n        except BaseException:', '            if False:\n                raise CaptureCancelled()\n        except BaseException:', "written-cancel"),
        ("selector-ignores-cancel", 'if self.cancelled(0.05):', 'if False:', "selector-cancel"),
    ]
    for name, before, after, kind in mutations:
        assert source.count(before) == 1, name
        changed = source.replace(before, after)
        assert changed != source
        helper = base / (name + ".py")
        helper.write_text(changed.replace(bound, "CAPTURE_TIMEOUT = 1\n") if kind == "timeout" else changed)
        root = world(name, **({"geometry": "30,40 1x1"} if kind == "smart" else {"grimHold": True} if kind == "timeout"
                              else {"grimHeldCall": HELD_CANCELS[kind][1]} if kind in HELD_CANCELS
                              else {"hold": True} if kind == "selector-cancel" else {}))
        payload = request(root, "screenshot")
        if kind.startswith("invalid-"):
            setting, value = {"invalid-delay": ("delay", 1.5), "invalid-processing": ("processing", "edit")}[kind]
            payload[setting] = value
            holds = refusal_holds(root, helper, payload, kind)
        elif kind.startswith("empty-"):
            # A window selection with no window in the ready snapshot refuses
            # before any selector or capture tool runs.
            if kind == "empty-selection":
                payload.update(action="screenshot-window", windows=[])
            else:
                payload.update(action="screenshot-all", windows=[], outputs=[])
            holds = refusal_holds(root, helper, payload, "no-targets")
        elif kind in ("delay", "cancel"):
            payload.update(action="screenshot-area", delay=1)
            holds = delay_holds(root, payload, helper, cancel=kind == "cancel")
        elif kind == "timeout":
            holds = timeout_holds(root, helper, "screenshot")
        elif kind in HELD_CANCELS:
            holds = held_grim_cancel_holds(root, request(root, HELD_CANCELS[kind][0]), helper)
        elif kind == "selector-cancel":
            # A worker that misses the cancel stays busy past the deadline.
            code, messages, _ = worker(root, request(root, "screenshot-area"), helper, line="cancel\n", timeout=3)
            holds = code == 0 and [m["event"] for m in messages][-1:] == ["cancelled"]
        else:
            payload.update(windows=[window], outputs=outputs)
            geometry, boxes, selection = None, None, False
            if kind == "smart":
                payload.update(action="screenshot-area", smart=True)
                geometry, selection = "10,20 80x60", True
            elif kind == "window":
                payload["action"] = "screenshot-window"
                geometry, boxes, selection = "10,20 80x60", "10,20 80x60\n", True
            elif kind == "display":
                payload["action"] = "screenshot-display"
                boxes, selection = "-160,-40 160x240\n0,20 320x180\n", True
            elif kind == "all":
                payload["action"] = "screenshot-all"
                geometry = "-160,-40 480x240"
            elif kind in ("scale", "rotation"):
                payload["action"] = "screenshot-all"
                payload["outputs"] = [{"x": 0, "y": 0, "width": 640, "height": 480, "name": "NESTED", "scale": 2, "transform": 1 if kind == "rotation" else 0}]
                geometry = "0,0 240x320" if kind == "rotation" else "0,0 320x240"
            elif kind == "cursor":
                payload["cursor"] = True
            elif kind == "crop-cursor":
                payload.update(action="screenshot-area", cursor=True)
                geometry, selection = "10,20 80x60", True
            elif kind in ("copy", "save"):
                payload["processing"] = kind
                (root / "clipboard").write_bytes(b"previous clipboard")
            holds = choice_holds(root, helper, payload, geometry, boxes, cursor=kind in ("cursor", "crop-cursor"),
                                 processing=kind if kind in ("copy", "save") else "save-copy", selection=selection)
        assert not holds, "control did not fail: " + name
    # Selection-end is the service's focus-restore protocol on all exit paths.
    for name, extra, wanted in [
        ("success", {}, ["freeze", "selection-ended", "crop", "thaw", "saved"]),
        ("cancel", {"cancel": True}, ["freeze", "selection-ended", "thaw", "cancelled"]),
        ("error", {"fail": "slurp"}, ["freeze", "thaw", "selection-ended", "error"]),
    ]:
        root = world("selection-end-" + name, **extra)
        code, messages, err = worker(root, request(root, "screenshot-area"))
        assert [m["event"] for m in messages] == wanted, name
    assert source.count('emit("selection-ended")') == 2
    helper = base / "no-selection-end.py"
    helper.write_text(source.replace('emit("selection-ended")', 'pass'))
    root = world("no-selection-end")
    code, messages, err = worker(root, request(root, "screenshot-area"), helper)
    assert [m["event"] for m in messages] != ["freeze", "selection-ended", "crop", "thaw", "saved"], "control did not fail: selection-end"

TUI = HELPER.parent.parent / "tui/install-languages.sh"
# The action and grim run a held cancel arrives in: a screenshot file's own
# run. A selection runs no grim.
HELD_CANCELS = {"written-cancel": ("screenshot", 1)}
WEBCAM = ";halign=end;valign=end;x=-48;y=-48;width=22%;height=22%;camera_fps=30"
OUTPUTS = [{"x": -160, "y": -40, "width": 160, "height": 240, "name": "LEFT", "scale": 1, "transform": 0},
           {"x": 0, "y": 20, "width": 320, "height": 180, "name": "NESTED", "scale": 1, "transform": 0}]
WINDOW = {"x": 10, "y": 20, "width": 80, "height": 60, "address": "0x1"}


def tool_calls(root, tool):
    return [row["args"] for row in calls(root) if row["tool"] == tool]


def option(args, flag):
    return args[args.index(flag) + 1] if args is not None and flag in args else None


def recorded(root, payload, helper):
    """One recording stopped once it writes: (exit, events, recorder argv, stderr)."""
    code, messages, err = worker(root, payload, helper, recording=True)
    argv = tool_calls(root, "gpu-screen-recorder")
    return code, messages, argv[-1] if argv else None, err


def target_holds(root, helper, payload, target, region, slurp, boxes):
    """The recorder's -w and -region for one mode; SLURP is None for no
    selector, "slurp" for offered boxes, or the flag that limits them."""
    code, messages, argv, err = recorded(root, payload, helper)
    slurps = tool_calls(root, "slurp")
    if slurp is None:
        selector = not slurps and "freeze" not in [message["event"] for message in messages]
    else:
        offered = (root / "slurp-input").read_text() if (root / "slurp-input").exists() else None
        selector = len(slurps) == 1 and [arg for arg in slurps[0] if arg in ("-r", "-o")] == ([] if slurp == "slurp" else [slurp]) and offered == boxes
    return (code == 0 and messages[-1]["event"] == "saved" and argv[:2] == ["-w", target]
            and option(argv, "-region") == region and selector)


def mode_cases():
    """Function 12: each record action's argv; a box equal to an output records it."""
    window = "region|v4l2:/dev/video7" + WEBCAM
    windows, outputs = "10,20 80x60\n", "-160,-40 160x240\n0,20 320x180\n"
    return [
        # name, action, extra, slurp geometry, -w, -region, selector, offered boxes
        ("record-smart-window", "record", {"smart": True}, "30,40 1x1", "region", "80x60+10+20", "slurp", windows + outputs),
        ("record-smart-output", "record", {"smart": True}, "250,40 1x1", "NESTED", None, "slurp", windows + outputs),
        ("record-area", "record", {}, "30,40 5x4", "region", "5x4+30+40", "-o", ""),
        ("record-area-output", "record", {}, "0,20 320x180", "NESTED", None, "-o", ""),
        ("record-window", "record-window", {}, "10,20 80x60", "region", "80x60+10+20", "-r", windows),
        ("record-display", "record-display", {}, "-160,-40 160x240", "LEFT", None, "-r", outputs),
        ("record-output", "record-output", {}, None, "NESTED", None, None, None),
        ("record-portal", "record-portal", {}, None, "portal", None, None, None),
        ("record-webcam", "record", {"webcam": True}, "30,40 5x4", window, "5x4+30+40", "-o", ""),
        ("record-output-webcam", "record-output", {"webcam": True, "webcamDevice": "/dev/video7"}, None, "NESTED|v4l2:/dev/video7" + WEBCAM, None, None, None),
    ]


def options_cases():
    """Functions 13 and 14: quality, frame rate, codec, frame rate mode and pointer."""
    return [
        ("defaults", {}, {"-q": "very_high", "-f": "60", "-k": "auto", "-fm": "cfr", "-cursor": "no"}),
        ("chosen", {"quality": "ultra", "frameRate": 144, "codec": "hevc", "constantFrameRate": False, "recordCursor": True},
         {"-q": "ultra", "-f": "144", "-k": "hevc", "-fm": "vfr", "-cursor": "yes"}),
    ]


def options_hold(root, helper, extra, wanted):
    payload = request(root, "record-output")
    payload.update(extra)
    code, messages, argv, err = recorded(root, payload, helper)
    return code == 0 and argv is not None and {flag: option(argv, flag) for flag in wanted} == wanted


def audio_holds(root, helper, audio, sources, wanted):
    """Function 15: one -a per source, the audio choice first, aac whenever any."""
    payload = request(root, "record-output")
    payload.update(audio=audio, audioSources=sources)
    code, messages, argv, err = recorded(root, payload, helper)
    if code != 0 or argv is None:
        return False
    given = [argv[i + 1] for i, arg in enumerate(argv) if arg == "-a"]
    return given == wanted and (option(argv, "-ac") == "aac") == bool(wanted)


def refused_before_recorder(root, helper, payload, reason):
    """A device refusal comes before any selection, file or recorder."""
    code, messages, err = worker(root, payload, helper, timeout=5)
    return (code == 1 and messages[-1].get("reason") == reason and not tool_calls(root, "gpu-screen-recorder")
            and "log" not in messages[-1]
            and not tool_calls(root, "slurp") and "freeze" not in [message["event"] for message in messages]
            and not list((root / "videos").glob("*.mp4")))


def probe_holds(root, helper, languages, missing):
    """Functions 15, 16 and 22: the offered sources and cameras and the missing languages."""
    code, messages, err = worker(root, {"action": "probe", "ocrLanguages": languages}, helper, timeout=5)
    if code != 0 or [m["event"] for m in messages] != ["probe"]:
        return False
    event = messages[0]
    return (event["devices"] == {"audioSources": [{"label": "Fixture microphone", "value": "device:fixture-mic"},
                                                  {"label": "Monitor of Fixture speaker", "value": "device:fixture-speaker.monitor"}],
                                 "cameras": [{"label": "Fixture camera", "value": "/dev/video7"}]}
            and event["languages"] == {"missing": missing}
            and tool_calls(root, "pw-dump") == [[]] and tool_calls(root, "tesseract") == [["--list-langs"]])


CAMERA_MJPG = {"mediaType": "video", "mediaSubtype": "mjpg"}
CAMERA_YUYV = {"mediaType": "video", "mediaSubtype": "raw", "format": "YUY2"}
CAMERA_GREY = {"mediaType": "video", "mediaSubtype": "raw", "format": "GRAY8"}


def camera_node(node_id, path, formats, name="ASUS FHD webcam (V4L2)"):
    info = {"props": {"media.class": "Video/Source", "node.description": name, "api.v4l2.path": path}}
    if formats is not None:
        info["params"] = {"EnumFormat": formats}
    return {"id": node_id, "type": "PipeWire:Interface:Node", "info": info}


def camera_cases():
    """Function 16: one row per camera the recorder can read; px13's USB
    camera is a colour node and a GREY-only infrared node of one name."""
    return [
        ("camera-px13", [camera_node(50, "/dev/video0", [CAMERA_MJPG, CAMERA_YUYV]), camera_node(52, "/dev/video2", [CAMERA_GREY])],
         [{"label": "ASUS FHD webcam (V4L2)", "value": "/dev/video0"}]),
        ("camera-same-model", [camera_node(50, "/dev/video0", [CAMERA_MJPG]), camera_node(54, "/dev/video4", [CAMERA_YUYV])],
         [{"label": "ASUS FHD webcam (V4L2) (/dev/video0)", "value": "/dev/video0"},
          {"label": "ASUS FHD webcam (V4L2) (/dev/video4)", "value": "/dev/video4"}]),
        ("camera-formats-unread", [camera_node(50, "/dev/video0", None)], []),
    ]


def cameras_offered(root, helper):
    code, messages, err = worker(root, {"action": "probe", "ocrLanguages": "eng"}, helper, timeout=5)
    return messages[0]["devices"]["cameras"] if code == 0 and [m["event"] for m in messages] == ["probe"] else None


def portal_cancel_holds(root, helper):
    """Function 17: a cancel while the picker is open ends the recorder with no file."""
    code, messages, err = worker(root, request(root, "record-portal"), helper, line="cancel\n", ready="picker-ready", timeout=5)
    pid = (root / "picker-ready").read_text() if (root / "picker-ready").exists() else None
    return (code == 0 and [m["event"] for m in messages] == ["cancelled"] and option(tool_calls(root, "gpu-screen-recorder")[-1], "-w") == "portal"
            and not list((root / "videos").glob("*")) and (root / "signal").read_text() == str(signal.SIGINT) and pid is not None
            and not alive(root, "gpu-screen-recorder"))


def handoff_holds(root, helper):
    """A screen picked while the portal's recorder waits ends that recorder
    unwritten and records the output with its argv, into the same file."""
    code, messages, err = worker(root, request(root, "record-portal"), helper, line="picked-output NESTED\n", ready="picker-ready", recording=True)
    argv = tool_calls(root, "gpu-screen-recorder")
    portal = (root / "picker-ready").read_text() if (root / "picker-ready").exists() else None
    files = list((root / "videos").glob("*"))
    return (code == 0 and [m["event"] for m in messages] == ["portal-released", "recording", "stopped", "saved"]
            and len(argv) == 2 and option(argv[0], "-w") == "portal"
            and argv[1] == [arg if i != argv[0].index("-w") + 1 else "NESTED" for i, arg in enumerate(argv[0])]
            and portal is not None and int(portal) not in alive(root, "gpu-screen-recorder")
            and [str(path) for path in files] == [messages[-1]["path"]] and files[0].stat().st_size > 0)


def handoff_refused(root, helper):
    """A picked name that is no enabled output records nothing more."""
    code, messages, err = worker(root, request(root, "record-portal"), helper, line="picked-output portal\n", ready="picker-ready", timeout=5)
    argv = tool_calls(root, "gpu-screen-recorder")
    if code != 1 or [m["event"] for m in messages] != ["error"] or len(argv) != 1:
        return False
    log = Path(option(argv[0], "-o")).with_suffix(".log")
    return (messages[-1].get("log") == str(log) and log.is_file() and list((root / "videos").iterdir()) == [log]
            and not alive(root, "gpu-screen-recorder"))


def saved_holds(root, helper, audio="desktop", post=True):
    """Functions 18, 19 and 20: stopped before post-processing, then saved with
    the processed file, its thumbnail and its URI on the clipboard. Recorded
    audio always gets its quiet ends; Clean up adds the trim and loudness."""
    payload = request(root, "record-output")
    payload.update(audio=audio, postProcess=post)
    code, messages, argv, err = recorded(root, payload, helper)
    events = [m["event"] for m in messages]
    if code != 0 or events[-3:] != ["recording", "stopped", "saved"]:
        return False
    saved = messages[-1]
    path = Path(saved["path"])
    state = root / "state/plugins/vgs.capture"
    ffmpeg = tool_calls(root, "ffmpeg")
    measured = [args for args in ffmpeg if args[-1] == "-"]
    processing = [args for args in ffmpeg if "-frames:v" not in args and args[-1] != "-"]
    thumbnail = [args for args in ffmpeg if "-frames:v" in args]
    trim = ["-ss", "0.1"] if post else []
    start = "afade=t=in:st=0.4:d=0.05"
    measure = ["-hide_banner", "-nostats", "-ss", "0.1", "-i", str(path), "-map", "0:a:0", "-af", start + ",loudnorm=I=-14:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"]
    if measured != ([measure] if post and audio != "none" else []):
        return False
    if post or audio != "none":
        temp = Path(processing[0][-1]) if len(processing) == 1 else None
        # The stand-in measures -40 LUFS, so the 15 dB cap sets -25.
        levels = (",loudnorm=I=-25.00:TP=-1.5:LRA=11:measured_I=-40.00:measured_TP=-25.00:measured_LRA=3.00:measured_thresh=-50.00:linear=true"
                  if post else "")
        edges = start + levels + "[a];anullsrc=r=48000:d=0.05[z];[a][z]acrossfade=d=0.05"
        audio_args = ["-map", "0:a?", "-c:v", "copy", "-filter:a:0", edges, "-ar", "48000", "-c:a", "aac", "-b:a", "192k"] if audio != "none" else ["-c:v", "copy", "-an"]
        if (temp is None or processing[0][:-1] != ["-hide_banner", "-loglevel", "warning", "-nostats", "-progress", "pipe:1", "-y", *trim, "-i", str(path), "-map", "0:v:0", *audio_args]
                or temp.parent != path.parent or not temp.name.startswith(".screencast-processing-") or temp.exists() or saved["processing"] != "done"):
            return False
    elif processing or saved["processing"] != "off":
        return False
    clipboard = (root / "clipboard").read_bytes() if (root / "clipboard").exists() else b""
    return (path.read_bytes() == b"finalized" and "log" not in saved and not list(path.parent.glob("*.log"))
            and saved["thumbnail"] == str(state / "thumbnails" / (path.stem + ".jpg"))
            and Path(saved["thumbnail"]).read_bytes().startswith(b"\xff\xd8\xff") and len(thumbnail) == 1
            and clipboard == (path.as_uri() + "\r\n").encode() and tool_calls(root, "wl-copy")[-1] == ["--foreground", "--type", "text/uri-list"]
            and stat_mode(state) == 0o700 and stat_mode(state / "recorder.log") == 0o600
            and "fixture recorder started" in (state / "recorder.log").read_text() and "fixture recorder" not in err)


def stat_mode(path):
    return path.stat().st_mode & 0o777


def processing_failure_holds(root, helper, diagnostics=b"fixture ffmpeg failure\n"):
    """Function 18: a failed post-process keeps the video and its full log;
    a later successful recording replaces only the state log."""
    code, messages, argv, err = recorded(root, request(root, "record-output"), helper)
    saved = messages[-1] if messages else {}
    if code != 0 or saved.get("event") != "saved" or saved["processing"] != "failed":
        return False
    path = Path(saved["path"])
    log = path.with_suffix(".log")
    state_log = root / "state/plugins/vgs.capture/recorder.log"
    expected = f"fixture recorder started {path.name}\n".encode() + diagnostics
    if (saved.get("log") != str(log) or not log.is_file() or log.read_bytes() != expected or stat_mode(log) != 0o600
            or state_log.exists() or path.read_bytes() != b"finalized" or list(path.parent.glob(".screencast-processing-*"))):
        return False
    code, messages, argv, err = next_recording(root, helper, ffmpegFail=False, fail=None)
    return (code == 0 and messages[-1].get("processing") == "done" and "log" not in messages[-1]
            and log.read_bytes() == expected and list(path.parent.glob("*.log")) == [log]
            and state_log.read_bytes() == f"fixture recorder started {Path(messages[-1]['path']).name}\n".encode())


class Lines:
    """JSON lines from a helper's stdout, read straight from its pipe so a
    zero-timeout read sees every line already written."""

    def __init__(self, stream):
        self.fd, self.buffer, self.closed = stream.fileno(), b"", False

    def read(self, timeout):
        ready, _, _ = select.select([self.fd], [], [], timeout)
        if ready:
            chunk = os.read(self.fd, 65536)
            self.closed = not chunk
            self.buffer += chunk
        *lines, self.buffer = self.buffer.split(b"\n")
        return [json.loads(line) for line in lines]


def capture_sequence(root, helper=HELPER, output="NESTED"):
    """The reported order, with a real control-pipe countdown and clipboard bytes.

    The nested capture row owns the one-second completion-to-clipboard
    reading with the real provider. This fixture owns order and exact bytes:
    timing its observer measured host scheduling instead (VGS-2156,
    loaded-clock comment baf87a46). The fixture provider exits here;
    freeze_released_holds separately proves it retains the capture PID.
    """
    for index, action in enumerate(("screenshot", "record", "screenshot-area", "screenshot-area", "screenshot-area")):
        payload = request(root, action)
        payload.update(output=output, delay=3, smart=True, processing="save-copy")
        config = json.loads((root / "config.json").read_text())
        proc = start_worker([sys.executable, str(helper), json.dumps(payload)], env=environment(root, config),
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        answer_freeze(proc.stdin.fileno(), payload, root)
        lines, observed, completed, grims_before = Lines(proc.stdout), [], None, None
        try:
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline and not lines.closed:
                for event in lines.read(0.01):
                    observed.append(event)
                    if event["event"] == "countdown" and event["remaining"] == 0:
                        grims_before = len(tool_calls(root, "grim"))
                        completed = time.monotonic()
                        proc.stdin.write(b"countdown-hidden\n")
                        proc.stdin.flush()
                    elif event["event"] == "recording":
                        proc.stdin.write(b"stop\n")
                        proc.stdin.flush()
                    elif event["event"] == "stopped":
                        completed = time.monotonic()
                if observed and observed[-1]["event"] == "saved":
                    break
            if not observed or observed[-1]["event"] != "saved" or completed is None:
                return False
            saved = observed[-1]
            wanted = ((Path(saved["path"]).as_uri() + "\r\n").encode() if action == "record" else Path(saved["path"]).read_bytes())
            # Completion of the owned provider is the acknowledgement that
            # the fixture wrote its clipboard. The timeout bounds a stuck
            # child; it is not a performance assertion on the parent reader.
            if proc.wait(timeout=5) != 0 or not (root / "clipboard").is_file() or (root / "clipboard").read_bytes() != wanted:
                return False
            if grims_before is not None and len(tool_calls(root, "grim")) != grims_before + int(action == "screenshot"):
                return False
        finally:
            if proc.poll() is None:
                proc.kill()
            proc.communicate(timeout=5)
    return True


def worker_failure_messages():
    """An unexpected exception and a failed probe cannot publish private diagnostics."""
    module = runpy.run_path(str(HELPER), run_name="capture_failure_test")
    events = []
    private = "fixture-private-diagnostic"
    class Worker:
        recorder_log = None
        def screenshot(self, request):
            raise RuntimeError(private)
        def release(self):
            pass
        def exit_if_signalled(self):
            pass
        def devices(self):
            raise ValueError(private)
        def languages(self):
            raise RuntimeError(private)
    emit = lambda name, **fields: events.append({"event": name, **fields})
    with patch.dict(module["main"].__globals__, {"Capture": Worker, "emit": emit}), \
            patch.object(sys, "argv", [str(HELPER), '{"action":"screenshot"}']):
        assert module["main"]() == 1
        module["Capture"].probe(Worker(), {})
    assert events[0]["event"] == "error" and "Try again" in events[0]["message"]
    assert "error" in events[1]["devices"] and "error" in events[1]["languages"]
    assert private not in json.dumps(events)


def service_completion():
    """Native provider failures remain errors after Python hands off its PID,
    and every worker exit ends the freeze that worker held."""
    source = (HELPER.parent.parent / "Service.qml").read_text()
    program = r'''
const input = JSON.parse(process.argv[1]);
const rows = [
  ["", null, 1], ["saved", {code:0,status:0}, 0], ["copied", {code:0,status:0}, 0],
  ["saved", {code:1,status:0}, 1], ["copied", {code:0,status:1}, 1], ["saved", null, 1],
  ["error", {code:1,status:0}, 0], ["cancelled", {code:0,status:0}, 0]
];
const outcomes = rows.flatMap(([terminalEvent, completion, expected]) => [false, true].map(logFailure => {
  let notices=0, destroyed=0, finished=0, thawed=[], diagnostics=[], messages=[];
  const job = {terminalEvent, destroy:()=>destroyed++};
  const api = new Function("restoreFocus","notice","finishAction","thaw","jobs","publish","console",input.errors+input.body+"; return {finished,workerError};")(
    ()=>{}, (title,message)=>{notices++; messages.push(message);}, ()=>finished++, held=>thawed.push(held), [job], ()=>{}, {error:line=>diagnostics.push(line)});
  const cause = "capture: recorder-log-move-failed /state/recorder.log -> /videos/a.log: Permission denied";
  api.workerError("fixture provider error");
  if (logFailure) api.workerError(cause);
  // The foreground clipboard provider can retain this job indefinitely.
  // Its preservation cause must already be in the shell log before exit.
  const delivered = diagnostics.length===Number(logFailure) && (!logFailure || diagnostics[0]===cause);
  api.finished(job,completion);
  const clipboardFailure = expected === 1 && terminalEvent !== "";
  return delivered && notices===expected && destroyed===1 && finished===1 && thawed.length===1 && thawed[0]===job
    && diagnostics.filter(line=>line.includes("recorder-log-move-failed")).length===Number(logFailure)
    && diagnostics.length===Number(logFailure)+Number(clipboardFailure)
    && (terminalEvent!=="" || messages[0].includes("Try again"))
    && messages.every(message=>!message.includes("recorder-log-move-failed") && !message.includes("fixture provider error"))
    && diagnostics.every(line=>!line.includes("fixture provider error"));
}));
console.log(JSON.stringify(outcomes));
'''
    def holds(body, errors=None):
        result = subprocess.run(["node", "-e", program, json.dumps({"body": body, "errors": errors if errors is not None else service_function(source, "workerError")})], stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
        assert result.returncode == 0, result.stderr
        return all(json.loads(result.stdout))
    # Only the recorder-log diagnostic is retained from the stderr stream.
    assert "stderr: SplitParser { onRead: line => root.workerError(line) }" in source
    assert "root.finished(worker, completion)" in source
    assert "errorText" not in source
    body = service_function(source, "finished")
    assert holds(body), "provider completion and live log-preservation cause reporting"
    errors = service_function(source, "workerError")
    before = 'console.error(line);'
    assert errors.count(before) == 1
    assert not holds(body, errors.replace(before, 'void 0;')), "control: a lost preservation cause must fail"
    before = "completion.code !== 0"
    assert body.count(before) == 1
    assert not holds(body.replace(before, "false")), "control: a nonzero clipboard exit must fail"
    before = "thaw(job);"
    assert body.count(before) == 1
    assert not holds(body.replace(before, "")), "control: an exit that keeps its worker's freeze must fail"


def service_cancel_cleanup():
    """A second screenshot press invalidates the crop before worker cleanup.

    The GUI owns a pending grab callback; the worker unlinks its acquired PNG
    as soon as it receives cancel. Invalidate the write before sending that
    line, not later when the worker's thaw event returns on its stdout pipe.
    """
    source = (HELPER.parent.parent / "Service.qml").read_text()
    body = service_function(source, "invoke")
    program = r'''
const input = JSON.parse(process.argv[1]);
const events = [];
const job = {write: line => events.push(["write", line])};
const scope = {
  phase: "capturing", action: "screenshot-area", activeJob: job,
  tools: {"screenshot-area": ["slurp"]},
  isRecord: () => false,
  thaw: owner => { if (owner !== job) throw new Error("wrong crop owner"); events.push(["thaw"]); }
};
const invoke = new Function("scope", "with (scope) {" + input.body + "; return invoke; }")(scope);
const reply = invoke("screenshot-area");
console.log(JSON.stringify({reply, events}));
'''
    def holds(text):
        result = subprocess.run(["node", "-e", program, json.dumps({"body": text})], stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
        assert result.returncode == 0, result.stderr
        return json.loads(result.stdout) == {"reply": "ok", "events": [["thaw"], ["write", "cancel\n"]]}
    assert holds(body), "cancel must invalidate the pending crop before the worker can unlink its PNG"
    before = "thaw(activeJob);"
    assert body.count(before) == 1
    assert not holds(body.replace(before, "")), "sending cancel before invalidating the crop must fail"


def held_processing(root, helper):
    """A recording whose post-process the stand-in ffmpeg holds half way:
    (process, its line reader, its events, the recording or None, and the
    reason it is None or "")."""
    config = json.loads((root / "config.json").read_text())
    proc = start_worker([sys.executable, str(helper), json.dumps(request(root, "record-output"))], env=environment(root, config),
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    answer_freeze(proc.stdin.fileno(), request(root, "record-output"), root)
    lines, events, ready = Lines(proc.stdout), [], root / "ffmpeg-ready"
    # A hang backstop, not a timing claim: every stand-in on this path answers
    # at once, so the worker's own 5 s recorder stop bound never runs, and the
    # worker waits for its recorder's first bytes with no bound of its own.
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline and not ready.exists() and not lines.closed:
        for event in lines.read(0.05):
            events.append(event)
            if event["event"] == "recording":
                proc.stdin.write(b"stop\n")
                proc.stdin.flush()
    if ready.exists():
        # Lines written before the hold: stopped must be the last of them.
        events += lines.read(0)
    names = [event["event"] for event in events]
    if names[-1:] != ["stopped"] or not ready.exists():
        return proc, lines, events, None, f"no-stopped-before-hold: events={names} ffmpeg-ready={ready.exists()} worker-exit={proc.poll()}"
    return proc, lines, events, Path(events[-1]["path"]), ""


def next_recording(root, helper, **config):
    """Another recording in the same world, as the service starts the next capture."""
    world_config = json.loads((root / "config.json").read_text())
    (root / "config.json").write_text(json.dumps({**world_config, **config}))
    (root / "recorder-ready").unlink(missing_ok=True)
    return recorded(root, request(root, "record-output"), helper)


def killed_processing_failure(root, helper, signum):
    """Function 18: stopped reaches the service before the post-process; a
    recording started meanwhile leaves the live output alone; a kill half way
    keeps the recording whole and the next start removes the output; SIGTERM
    ends the worker promptly with no ffmpeg left. "" when it holds, else the
    condition that failed and what the check saw."""
    proc, lines, events, first, failed = held_processing(root, helper)
    try:
        if failed:
            return failed
        temps = list((root / "videos").glob(".screencast-processing-*"))
        if len(temps) != 1:
            return f"processing-temp-count: {[temp.name for temp in temps]}"
        if signum == signal.SIGKILL:
            code, messages, argv, err = next_recording(root, helper, ffmpegHold=False)
            if code != 0:
                return f"live-next-recording-exit: code={code} last={messages[-1:]}"
            if not temps[0].exists():
                return f"live-temp-removed: {temps[0].name}"
        proc.send_signal(signum)
        try:
            # The worker notices SIGTERM within its 0.1 s POLL and its release
            # waits at most 4 s before it kills children; SIGKILL ends it at
            # once. Past 5 s it has hung.
            proc.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            wchan = Path(f"/proc/{proc.pid}/wchan").read_text()
            return f"worker-not-exited: {signum.name} wchan={wchan} ffmpeg={alive(root, 'ffmpeg')}"
        # SIGTERM's release reaps every child before the worker exits, so no
        # ffmpeg may remain. After SIGKILL the kernel sends ffmpeg its
        # parent-death SIGTERM as the worker dies, which no worker bound
        # times; 5 s only ends a wait on a stand-in that signal never reached.
        deadline = time.monotonic() + (5 if signum == signal.SIGKILL else 0)
        while alive(root, "ffmpeg") and time.monotonic() < deadline:
            time.sleep(0.01)
        if alive(root, "ffmpeg"):
            return f"ffmpeg-alive: {signum.name} pids={alive(root, 'ffmpeg')}"
        kept = first.read_bytes() if first.exists() else None
        if kept != b"finalized":
            return f"recording-bytes: {signum.name} {kept!r}"
        if signum == signal.SIGTERM:
            return f"temp-left: {temps[0].name}" if temps[0].exists() else ""
        if not temps[0].exists():
            return f"killed-temp-missing: {temps[0].name}"
        code, messages, argv, err = next_recording(root, helper)
        if code != 0:
            return f"next-recording-exit: code={code} last={messages[-1:]}"
        if temps[0].exists():
            return f"stale-temp-kept: {temps[0].name}"
        kept = first.read_bytes() if first.exists() else None
        return "" if kept == b"finalized" else f"recording-bytes-after-next: {kept!r}"
    finally:
        if proc.poll() is None:
            proc.kill()
            # SIGKILL ends the worker at once and no child holds its pipes.
            proc.communicate(timeout=5)
        # Released, a held stand-in that no signal ended goes on to its own
        # exit rather than outlive the check, on every return path.
        (root / "ffmpeg-release").touch()


def overlapping_processing_failure_holds(root, helper, blocked_move=False):
    """Function 20: a post-process that fails after the next recording started
    preserves its own full log without removing the next run's state log.
    An occupied destination preserves the failure but publishes no log link."""
    proc, lines, events, first, _ = held_processing(root, helper)
    try:
        if first is None:
            return False
        state_log = root / "state/plugins/vgs.capture/recorder.log"
        # A full log exceeds a notice's text limit and includes bytes written
        # before the other worker replaces the shared state name.
        with state_log.open("ab") as log:
            log.write(b"diagnostic payload\n" * 512)
        first_log = state_log.read_bytes()
        kept_log = first.with_suffix(".log")
        if blocked_move:
            kept_log.mkdir()
        code, messages, argv, err = next_recording(root, helper, ffmpegHold=False, ffmpegFail=False)
        if code != 0:
            return False
        next_log = state_log.read_bytes()
        (root / "ffmpeg-release").touch()
        deadline = time.monotonic() + 5
        while not lines.closed and time.monotonic() < deadline:
            events += lines.read(0.05)
        proc.wait(timeout=5)
        saved = events[-1]
        err = proc.stderr.read().decode()
        if (proc.returncode != 0 or saved["event"] != "saved" or saved["path"] != str(first) or saved["processing"] != "failed"
                or first.read_bytes() != b"finalized" or not state_log.is_file() or state_log.read_bytes() != next_log):
            return False
        if blocked_move:
            return ("log" not in saved and kept_log.is_dir() and not list(kept_log.iterdir())
                    and err.count("recorder-log-move-failed") == 1 and str(kept_log) in err)
        return (saved.get("log") == str(kept_log) and kept_log.is_file() and stat_mode(kept_log) == 0o600
                and kept_log.read_bytes() == first_log + b"fixture ffmpeg failure\n" and not err)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.communicate(timeout=5)


def portal_exit_holds(root, helper):
    """Function 17: Cancel in the portal's picker ends the recorder with exit 60: no file and no notice."""
    code, messages, err = worker(root, request(root, "record-portal"), helper, timeout=5)
    return code == 0 and [m["event"] for m in messages] == ["cancelled"] and not list((root / "videos").glob("*"))


def service_function(source, name):
    start = "    function " + name + "("
    assert source.count(start) == 1, "service function boundary: " + name
    body = source[source.index(start):]
    return body[:body.index("\n    }\n") + 6]


def service_notices(source=None):
    """Function 20: Service.qml's notification requests for saved and copied
    captures and its error notices, run in node with a stand-in notify
    capability. Answers whether every case holds."""
    source = source if source is not None else (HELPER.parent.parent / "Service.qml").read_text()
    functions = "\n".join(service_function(source, name) for name in ("isRecord", "notice", "errorNotice", "noticeRequest"))
    program = r'''
const input = JSON.parse(process.argv[1]);
const shown = [];
const shell = { notify: { send: options => { shown.push(options); return "ok"; } } };
const PageReference = require(input.loader).load(input.pageReference);
const api = new Function("shell", "PageReference", input.functions + "; return { noticeRequest, errorNotice };")(shell, PageReference);
const record = { actionName: "record-output" };
const actions = [{ id: "default", label: "Open", argv: ["imv", "/pictures/a.png"] }, { id: "edit", label: "Edit", argv: ["satty", "/pictures/a.png"] }];
const commands = [
    api.noticeRequest({ actionName: "screenshot-area" }, { event: "saved", path: "/pictures/a.png", actions: actions }),
    api.noticeRequest(record, { event: "saved", path: "/videos/a.mp4", thumbnail: "/state/a.jpg", processing: "failed", log: "/videos/a.log", actions: actions }),
    api.noticeRequest(record, { event: "saved", path: "/videos/no-log.mp4", thumbnail: "", processing: "failed", actions: [] }),
    api.noticeRequest(record, { event: "saved", path: "/videos/b.mp4", thumbnail: "", processing: "done", actions: [actions[0]] }),
    api.noticeRequest({ actionName: "text" }, { event: "copied" }),
    api.noticeRequest({ actionName: "screenshot" }, { event: "copied" }),
];
api.errorNotice({ reason: "language-data-unavailable", message: "no deu data" });
api.errorNotice({ message: "fixture private diagnostic", log: "/state/recorder.log" });
console.log(JSON.stringify([commands, shown]));
'''
    result = subprocess.run(["node", "-e", program, json.dumps({"functions": functions, "loader": str(REPO / "bin/lib/qml-library.js"), "pageReference": str(REPO / "shell/Commons/PageReference.js")})], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                            env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    (screenshot, failed, no_log, done, text, copied), (language, crash) = json.loads(result.stdout)
    styled = {"x-vgs-icon": "camera", "x-vgs-tone": "success"}
    pairs = [{"id": "default", "label": "Open"}, {"id": "edit", "label": "Edit"}]
    return (notice_shape(screenshot, {**styled, "image-path": "/pictures/a.png"}, pairs, "/pictures/a.png")
            and notice_shape(failed, {**styled, "image-path": "/state/a.jpg", "x-vgs-page": "[Log of the recording](file:%2Fvideos%2Fa.log)"}, pairs, None)
            and failed["message"] == "Recording cleanup failed. The original recording is saved. Open it to check the result.\nLog of the recording"
            and notice_shape(no_log, styled, [], None) and no_log["message"] == "Recording cleanup failed. The original recording is saved. Open it to check the result."
            and notice_shape(done, styled, pairs[:1], "/videos/b.mp4")
            and notice_shape(text, styled, [], None, empty_body=True)
            and notice_shape(copied, styled, [], None, empty_body=True)
            and language["tone"] == crash["tone"] == "danger" and language["icon"] == crash["icon"] == "camera"
            and language["title"] != crash["title"]
            and language["message"] == "no deu data" and "fixture private diagnostic" not in crash["message"]
            and crash["message"].endswith("[Log of the recording](file:%2Fstate%2Frecorder.log)"))


def notice_shape(request, hints, actions, path, *, empty_body=False):
    """The transport receives presentation data and action keys only."""
    body = request["message"]
    return (set(request) == {"title", "message", "hints", "actions"}
            and isinstance(request["title"], str) and request["title"] != ""
            and request["hints"] == hints and request["actions"] == actions
            and isinstance(body, str) and (body == "" if empty_body else 0 < len(body) <= 200)
            and (path is None or body == path or body.startswith(path + "\n")))


def service_notice_launches(source, events):
    """Activate the worker's saved actions and record the capability calls."""
    functions = "\n".join(service_function(source, name) for name in ("isRecord", "noticeRequest", "closeNotice", "noticeLine"))
    program = r'''
const input = JSON.parse(process.argv[1]);
const { load } = require(input.loader);
const launches = [];
const shell = {
    run: { detached: argv => { launches.push({ detached: argv }); return "ok"; } },
    tui: { showInFolder: file => { launches.push({ showInFolder: file }); return "ok"; } },
};
const { noticeLine, noticeRequest } = new Function("shell", "PageReference", input.functions + "; return { noticeLine, noticeRequest };")(
    shell, load(input.pageReference));
for (const [actionName, saved] of input.events) {
    const request = noticeRequest({ actionName }, saved);
    const run = { noticeId: 0, serverOwner: "", closing: false, actions: saved.actions };
    noticeLine(run, JSON.stringify({ event: "ready", owner: ":1.2", id: 1 }));
    for (const action of request.actions)
        noticeLine(run, JSON.stringify({ event: "action", id: action.id }));
}
console.log(JSON.stringify(launches));
'''
    # loads: bin/lib/qml-library.js shell/Commons/PageReference.js -- Node loads the QML library reader and its input from the payload
    payload = {"functions": functions, "events": events, "loader": str(REPO / "bin/lib/qml-library.js"),
               "pageReference": str(REPO / "shell/Commons/PageReference.js")}
    result = subprocess.run(["node", "-e", program, json.dumps(payload)], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                            env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=10)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def process_ended(pid):
    """Whether PID has exited; a child adopted by this subreaper is reaped."""
    try:
        return os.waitpid(pid, os.WNOHANG)[0] == pid
    except ChildProcessError:
        pass
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    return False


def capture_notice_event(root, helper, action, installed, folder):
    """The worker's completion event with stand-ins on its PATH."""
    for program in installed:
        stand_in = root / "bin" / program
        stand_in.write_text("#!/bin/sh\nexit 0\n")
        stand_in.chmod(0o755)
    payload = request(root, action)
    payload["folder"] = payload["recordFolder"] = str(root / folder)
    payload["editor"] = "satty --filename %f --output-filename %f"
    payload["viewer"] = "imv --title=%f %f"
    payload["player"] = "mpv"
    code, messages, err = worker(root, payload, helper, recording=action.startswith("record"))
    assert code == 0 and messages, (action, code, messages, err)
    return messages[-1]


def open_with_holds(event, folder, wanted):
    """WANTED lists (id, label, argv) for installed capture tools."""
    if folder is None:
        return event == {"event": "copied"}
    if event["event"] != "saved":
        return False
    path = event["path"]
    expected = [{"id": i, "label": label, "argv": [path if word == "FILE" else word for word in argv]} for i, label, argv in wanted]
    expected.append({"id": "show", "label": "Show", "file": path})
    return Path(path).is_absolute() and Path(path).parent == folder and event["actions"] == expected


def open_with_cases():
    """Each row: name, action, installed programs, folder, and the buttons."""
    return [
        ("screenshot-tools", "screenshot", ("imv", "satty"), "pictures",
         [("default", "Open", ["imv", "--title=%f", "FILE"]), ("edit", "Edit", ["satty", "--filename", "FILE", "--output-filename", "FILE"])]),
        ("screenshot-spaced-path", "screenshot", ("imv", "satty"), "my pictures",
         [("default", "Open", ["imv", "--title=%f", "FILE"]), ("edit", "Edit", ["satty", "--filename", "FILE", "--output-filename", "FILE"])]),
        ("screenshot-no-editor", "screenshot", ("imv",), "pictures", [("default", "Open", ["imv", "--title=%f", "FILE"])]),
        ("screenshot-no-tools", "screenshot", (), "pictures", []),
        ("recording-player", "record-output", ("imv", "satty", "mpv"), "my recordings", [("default", "Open", ["mpv", "FILE"])]),
        ("recording-no-player", "record-output", ("imv", "satty"), "pictures", []),
        ("text", "text", ("imv", "satty", "mpv"), "pictures", []),
    ]


def notification_functions(base, source, plant_world):
    """The actions each finished capture offers, and controls that break them."""
    def captured(name, helper):
        _, action, installed, folder, wanted = cases[name]
        root = plant_world(name + "-" + helper.stem)
        event = capture_notice_event(root, helper, action, installed, folder)
        return event, root / folder if action != "text" else None, wanted

    cases = {case[0]: case for case in open_with_cases()}
    captures = {name: captured(name, HELPER) for name in cases}
    for name, captured_args in captures.items():
        assert open_with_holds(*captured_args), name
    saved = [(cases[name][1], captures[name][0]) for name in ("screenshot-spaced-path", "recording-player")]
    expected = []
    for _, event in saved:
        expected.extend({"detached": action["argv"]} for action in event["actions"] if action["id"] != "show")
        expected.append({"showInFolder": event["path"]})
    service = (HELPER.parent.parent / "Service.qml").read_text()
    assert service_notice_launches(service, saved) == expected, "Show passes each absolute saved file to showInFolder"
    before = "shell.tui.showInFolder(action.file)"
    assert service.count(before) == 1, "Show file path control boundary"
    folder_only = service.replace(before, 'shell.tui.showInFolder(action.file.slice(0, action.file.lastIndexOf("/")))')
    assert service_notice_launches(folder_only, saved) != expected, "control did not fail: show-folder-for-file"

    controls = [
        ("absent-tool-offered", "screenshot-no-editor", "if not words or shutil.which(words[0]) is None:", "if not words:"),
        ("file-appended", "screenshot-tools", 'if "%f" not in words:', "if True:"),
        ("file-split", "screenshot-spaced-path", 'return [str(path) if word == "%f" else word for word in words]',
         'return " ".join(str(path) if word == "%f" else word for word in words).split()'),
    ]
    for name, case, before, after in controls:
        assert source.count(before) == 1, name
        changed = source.replace(before, after)
        assert changed != source, name
        helper = base / (name + ".py")
        helper.write_text(changed)
        assert not open_with_holds(*captured(case, helper)), "control did not fail: " + name
    return ",".join([name for name, _, _, _ in controls] + ["show-folder-for-file"])


def failure_log_holds(root, helper, reason):
    """Function 20: a failed recorder moves its own log beside its run's
    timestamped output name, even when no video survives."""
    code, messages, argv, err = recorded(root, request(root, "record-output"), helper)
    if not argv:
        return False
    path = Path(option(argv, "-o"))
    log = path.with_suffix(".log")
    return (code == 1 and messages[-1]["event"] == "error" and messages[-1].get("log") == str(log)
            and log.is_file() and reason not in messages[-1]["message"] and reason in log.read_text()
            and not (root / "state/plugins/vgs.capture/recorder.log").exists()
            and re.fullmatch(r"screencast-\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}-.+\.log", log.name)
            and reason not in err and stat_mode(log) == 0o600 and not list((root / "videos").glob("*.mp4")))


def text_holds(root, helper, languages):
    """Functions 21 and 22: Tesseract reads the chosen languages and keeps inter-word spaces."""
    payload = request(root, "text")
    payload["ocrLanguages"] = languages
    code, messages, err = worker(root, payload, helper)
    reads = tool_calls(root, "tesseract")
    return (code == 0 and messages[-1]["event"] == "copied" and len(reads) == 1 and option(reads[0], "-l") == languages
            and option(reads[0], "-c") == "preserve_interword_spaces=1")


def media(ffprobe, path):
    result = subprocess.run([ffprobe, "-v", "error", "-show_entries", "format=duration:stream=codec_type,codec_name", "-of", "json", str(path)],
                            stdin=subprocess.DEVNULL, capture_output=True, text=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=20)
    assert result.returncode == 0, result.stderr
    info = json.loads(result.stdout)
    return float(info["format"]["duration"]), sorted((s["codec_type"], s["codec_name"]) for s in info["streams"])


def real_processing(base, source):
    """Function 18 with the real ffmpeg on a 2 s fixture video this check makes:
    the saved file is 0.1 s shorter, its audio AAC with quiet ends, its
    thumbnail a JPEG; without Clean up, either its ends change or a stalled
    processing run preserves the original with the existing failure notice.
    Answers the cause when ffmpeg or its lavfi source is absent, else None."""
    ffmpeg, ffprobe = shutil.which("ffmpeg"), shutil.which("ffprobe")
    if ffmpeg is None or ffprobe is None:
        return "ffmpeg-unavailable"
    version = subprocess.run([ffmpeg, "-version"], stdin=subprocess.DEVNULL, capture_output=True,
                             env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=5).stdout.splitlines()[0]
    fixture, quiet = base / "real-fixture.mp4", base / "real-quiet.mp4"
    for path, level in ((fixture, 0), (quiet, -45)):
        made = subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", "testsrc=duration=2:size=160x120:rate=30",
                               "-f", "lavfi", "-i", "sine=frequency=440.125:duration=2", "-af", f"volume={level}dB", "-c:v", "mpeg4", "-g", "1", "-c:a", "aac",
                               "-shortest", str(path)], stdin=subprocess.DEVNULL, capture_output=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=60)
        if made.returncode != 0:
            return "lavfi-unavailable"
    def generation_ended(marker):
        pid = marker.name.removeprefix("ffmpeg-pid-")
        try:
            started = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]
        except FileNotFoundError:
            return True
        return started != marker.read_text()
    def run(name, helper, audio, post=True, video=fixture, control=False):
        root = base / name
        plant(root, {"video": str(video)})
        # Exec preserves PID and /proc start time. Compare that generation,
        # so reuse of an ended child's PID cannot look like a survivor.
        (root / "bin/ffmpeg").write_text(f"#!{sys.executable}\nimport os, sys\nfrom pathlib import Path\n"
                                        "started = Path('/proc/self/stat').read_text().rsplit(')', 1)[1].split()[19]\n"
                                        f"Path({str(root)!r}, 'ffmpeg-pid-' + str(os.getpid())).write_text(started)\n"
                                        f"os.execv({ffmpeg!r}, [{ffmpeg!r}, *sys.argv[1:]])\n")
        payload = request(root, "record-output")
        payload.update(audio=audio, postProcess=post)
        code, messages, argv, err = recorded(root, payload, helper)
        if control:
            # The control removes the stall guard, restoring today's wait.
            # A killed worker's FFmpeg may ignore its parent-death TERM on
            # n9.1. Adopted, unreaped children retain our signal authority.
            for marker in root.glob("ffmpeg-pid-*"):
                pid = int(marker.name.removeprefix("ffmpeg-pid-"))
                try:
                    ended, _ = os.waitpid(pid, os.WNOHANG)
                except ChildProcessError:
                    assert generation_ended(marker), (name, "unowned survivor", pid)
                    continue
                if not ended:
                    os.kill(pid, signal.SIGKILL)
                    os.waitpid(pid, 0)
            assert code is None and err == "timeout", (name, code, messages, err)
            print(f"test-capture: control={name} rejected=worker-timeout ffmpeg-ended=true", flush=True)
            return False
        assert code == 0 and messages[-1]["event"] == "saved", (name, messages, err)
        saved = messages[-1]
        markers = list(root.glob("ffmpeg-pid-*"))
        assert markers, (name, "no FFmpeg child observed")
        for marker in markers:
            assert generation_ended(marker), (name, "FFmpeg generation left behind", marker.name)
        if saved["processing"] == "failed":
            path = Path(saved["path"])
            log = Path(saved["log"])
            assert path.read_bytes() == video.read_bytes() and log == path.with_suffix(".log") and log.stat().st_size > 0, name
            assert log.read_bytes().startswith(f"fixture recorder started {path.name}\n".encode()) and not list(path.parent.glob(".screencast-processing-*")), name
            assert service_notices(), "failed processing selects the existing cleanup notice and recorder-log action"
        thumbnail = Path(saved["thumbnail"]).read_bytes() if saved["thumbnail"] else b""
        print(f"test-capture: case={name} processing={saved['processing']} ffmpeg-ended=true version={version.decode(errors='replace')}", flush=True)
        return saved["processing"], *media(ffprobe, saved["path"]), thumbnail[:3] == b"\xff\xd8\xff", saved["path"]
    def trimmed(result, streams, seconds=(1.8, 1.95)):
        processing, duration, codecs, thumbnail, _ = result
        return processing == "done" and seconds[0] <= duration <= seconds[1] and codecs == streams and thumbnail
    def levels(path):
        pcm = subprocess.run([ffmpeg, "-v", "error", "-i", str(path), "-map", "0:a:0", "-ac", "1", "-ar", "48000", "-f", "s16le", "-"],
                             stdin=subprocess.DEVNULL, capture_output=True, env={"PATH": os.defpath, "LC_ALL": "C"}, timeout=20).stdout
        return [abs(s) for s in struct.unpack(f"<{len(pcm) // 2}h", pcm[:len(pcm) // 2 * 2])]
    def quiet_ends(result):
        """The saved audio is silent through 0.35 s and its last 1 ms is under
        a tenth of its peak: no start pop and no cut at the stop."""
        found = levels(result[-1])
        return len(found) > 48000 and max(found[:16800]) <= 32 and max(found[-48:]) * 10 < max(found)
    def capped(result):
        """Clean up raises the -63 dBFS tone by at most its 15 dB cap, not to
        -14 LUFS. loudnorm levels a tone, whose loudness range is 0, in its
        dynamic mode, which measured +12 dB here (VGS-2241)."""
        gain = math.log10(sum(v * v for v in levels(result[-1])[33600:81600]) / sum(v * v for v in levels(quiet)[38400:86400])) * 10
        return 10 <= gain <= 16
    assert media(ffprobe, fixture)[0] >= 1.99, "fixture video length"
    cleaned = run("real-audio", HELPER, "desktop")
    assert trimmed(cleaned, [("audio", "aac"), ("video", "mpeg4")]) and quiet_ends(cleaned), "real ffmpeg trim, loudness and quiet ends"
    assert capped(run("real-quiet", HELPER, "desktop", video=quiet)), "real ffmpeg loudness gain cap"
    raw = run("real-unprocessed", HELPER, "desktop", post=False)
    if raw[0] == "failed":
        assert ctypes.CDLL(None).prctl(36, 1, 0, 0, 0) == 0, "real processing control subreaper setup"
        before = "if not self.wait_processing(child, log):\n                    return False"
        assert source.count(before) == 1, "processing stall control match"
        helper = base / "no-processing-stall.py"
        helper.write_text(source.replace(before, "self.wait(child)"))
        assert not run("real-unprocessed-no-stall", helper, "desktop", post=False, control=True), "control did not fail: no processing stall"
    else:
        assert trimmed(raw, [("audio", "aac"), ("video", "mpeg4")], (1.95, 2.05)) and quiet_ends(raw), "real ffmpeg quiet ends without clean-up"
    assert trimmed(run("real-silent", HELPER, "none"), [("video", "mpeg4")]), "real ffmpeg drops audio"
    # Video trimming has no audio prerequisite. Its control must not restore
    # the untrimmed audio graph that stalls in FFmpeg n9.1.
    for name, before, after, check, post, audio in [
        ("no-trim", 'trim = ["-ss", "0.1"] if clean else []', 'trim = []', lambda r: trimmed(r, [("video", "mpeg4")]), True, "none"),
        ("loud-start", 'AUDIO_START + levels + AUDIO_END', '"anull" + levels + AUDIO_END', quiet_ends, False, "desktop"),
        # Deleting acrossfade leaves fade-in alone, which hangs on FFmpeg 9.1 (VGS-2688, comment 75cf45c7).
        ("loud-end", 'AUDIO_START + levels + AUDIO_END', 'AUDIO_START + levels + AUDIO_END + ":c1=nofade"', quiet_ends, True, "desktop"),
        ("uncapped-loudness", 'levels = self.loudness(path, track, log) if clean else ""', 'levels = ",loudnorm=I=-14:TP=-1.5:LRA=11" if clean else ""', capped, True, "desktop"),
    ]:
        assert source.count(before) == 1, name
        helper = base / (name + ".py")
        helper.write_text(source.replace(before, after))
        result = run("real-" + name, helper, audio, post, quiet if check is capped else fixture)
        assert result[0] == "done", "feature control must finish processing: " + name
        assert not check(result), "control did not fail: " + name
    return None


def languages_tui(base, script, name, manager, chosen, installed):
    """Run the language TUI against a stand-in core: (exit, stderr, pkg run argv)."""
    tree = base / ("tui-" + name)
    root = tree / "world"
    plant(root, {"languages": installed})
    (tree / "bin/lib").mkdir(parents=True)
    shutil.copyfile(REPO / "bin/lib/tui.sh", tree / "bin/lib/tui.sh")
    (tree / "bin/vgshell").write_text(f"""#!{sys.executable}
import json, sys
from pathlib import Path
root, args = Path({str(root)!r}), sys.argv[1:]
with (root / "vgshell.calls").open("a") as log:
    log.write(json.dumps(args) + "\\n")
if args == ["plugin", "settings", "vgs.capture"]:
    print(json.dumps({{"ocrLanguages": {chosen!r}}}))
elif args == ["plugin", "requirements", "--json", "vgs.capture"]:
    print(json.dumps([{{"name": "tesseract", "package": {{"manager": {manager!r}, "name": "tesseract"}}}}]))
elif args[:3] == ["pkg", "run", "install"]:
    if args[4] == "pacman":
        import subprocess
        subprocess.run(["/usr/bin/node", {str(REPO / "scripts/fixtures/pkg-review/route-owner.js")!r}, "--proof", str(root / "route-proof.jsonl"), "--route", "capture-languages", *args[1:]], check=True)
    config = json.loads((root / "config.json").read_text())
    # Each distribution's name for a language's data; Debian writes the
    # code's underscore as a hyphen.
    prefix = {{"pacman": "tesseract-data-", "dnf": "tesseract-langpack-", "apt": "tesseract-ocr-"}}[args[4]]
    codes = [package.removeprefix(prefix) for package in args[5:]]
    config["languages"] += [code.replace("-", "_") if args[4] == "apt" else code for code in codes]
    (root / "config.json").write_text(json.dumps(config))
else:
    sys.exit("vgshell stand-in: " + " ".join(args))
""")
    (tree / "bin/vgshell").chmod(0o755)
    (root / "bin/gum").write_text("#!/bin/sh\nexit 0\n")
    (root / "bin/gum").chmod(0o755)
    (tree / "run").mkdir()
    env = {"PATH": str(root / "bin") + ":" + os.defpath, "HOME": str(tree), "XDG_RUNTIME_DIR": str(tree / "run"), "LC_ALL": "C",
           "VGS_TUI_LIB": str(tree / "bin/lib/tui.sh"), "VGS_PLUGIN_ID": "vgs.capture", "VGS_PLUGIN_DIR": str(HELPER.parent.parent), "VGS_TUI_UNATTENDED": "1"}
    result = subprocess.run(["bash", str(script)], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30)
    if (root / "route-proof.jsonl").exists():
        print("package-route-proof: " + (root / "route-proof.jsonl").read_text().strip())
    runs = [json.loads(line) for line in (root / "vgshell.calls").read_text().splitlines()] if (root / "vgshell.calls").exists() else []
    return result.returncode, result.stderr, [run for run in runs if run[:2] == ["pkg", "run"]]


def language_tui_holds(base, script, suffix=""):
    """Function 22: the TUI installs each missing chosen language's package for this system's manager."""
    cases = [
        ("pacman", "pacman", "deu+eng", ["eng", "osd"], 0, [["pkg", "run", "install", "--manager", "pacman", "tesseract-data-deu"]]),
        ("dnf", "dnf", "deu+chi_sim+eng", ["eng", "osd"], 0, [["pkg", "run", "install", "--manager", "dnf", "tesseract-langpack-deu", "tesseract-langpack-chi_sim"]]),
        ("apt", "apt", "deu+chi_sim+eng", ["eng", "osd"], 0, [["pkg", "run", "install", "--manager", "apt", "tesseract-ocr-deu", "tesseract-ocr-chi-sim"]]),
        ("installed", "pacman", "eng", ["eng", "osd"], 0, []),
        ("nix", "nix", "deu+eng", ["eng", "osd"], 1, []),
    ]
    for name, manager, chosen, installed, status, runs in cases:
        code, err, ran = languages_tui(base, script, name + suffix, manager, chosen, installed)
        if code != status or ran != runs:
            return False
        if name == "nix" and "capture: languages=by-hand manager=nix codes=deu\n" not in err:
            return False
    return True


def recording_functions(base, source):
    """Functions 12 to 22, each with the control that removes it."""
    def world(name, **config):
        root = base / ("rec-" + name)
        plant(root, config)
        return root
    def mutated(name, before, after, count=1):
        assert source.count(before) == count, name
        changed = source.replace(before, after)
        assert changed != source, name
        helper = base / (name + ".py")
        helper.write_text(changed)
        return helper
    def mode_payload(root, action, extra):
        payload = request(root, action)
        payload.update(windows=[WINDOW], outputs=OUTPUTS, **extra)
        return payload
    modes = {case[0]: case for case in mode_cases()}
    def mode_holds(name, helper):
        _, action, extra, geometry, target, region, slurp, boxes = modes[name]
        config = {"geometry": geometry} if geometry else {}
        if name == "record-display":
            # The ready output is both scaled and turned. Its logical box
            # matches LEFT; the launch-time outputs no longer describe it.
            config["snapshot"] = {"windows": [], "outputs": [
                {"name": "LEFT", "x": -160, "y": -40, "width": 480, "height": 320, "scale": 2, "transform": 1}, OUTPUTS[1]]}
        root = world(name + "-" + helper.stem, **config)
        payload = mode_payload(root, action, extra)
        if name == "record-display":
            payload["outputs"] = []
        return target_holds(root, helper, payload, target, region, slurp, boxes)
    for name in modes:
        assert mode_holds(name, HELPER), name
    for name, case, before, after in [
        ("record-no-snap", "record-smart-window", 'picked = rectangle_geometry(target), tuple(str(target[k]) for k in ("x", "y", "width", "height"))', 'picked = picked'),
        ("record-no-output-match", "record-display", 'target = next((r["name"] for r in request["outputs"] if (r["x"], r["y"], r["width"], r["height"]) == (x, y, width, height)), None)', 'target = None'),
        ("record-window-boxes", "record-window", 'boxes = windows\n', 'boxes = outputs\n'),
        ("record-no-camera", "record-webcam", 'target += "|v4l2:" + camera + WEBCAM', 'pass'),
        ("webcam-old-place", "record-webcam", 'WEBCAM = ";halign=end;valign=end;x=-48;y=-48;width=22%;height=22%;camera_fps=30"', 'WEBCAM = ";x=74%;y=69%;width=22%;height=22%;camera_fps=30"'),
    ]:
        assert not mode_holds(case, mutated(name, before, after)), "control did not fail: " + name
    for name, extra, wanted in options_cases():
        assert options_hold(world("options-" + name), HELPER, extra, wanted), name
    root = world("fractional-rate")
    old_log = root / "state/plugins/vgs.capture/recorder.log"
    old_log.parent.mkdir(parents=True)
    old_log.write_text("An earlier recording's log")
    payload = request(root, "record-output")
    payload["frameRate"] = 59.5
    assert refused_before_recorder(root, HELPER, payload, "invalid-frame-rate"), "a refusal before recording links no earlier log"
    assert old_log.read_text() == "An earlier recording's log", "an early refusal leaves the earlier log unchanged"
    for name, before, after, check in [
        ("no-recorder-options", '*options, ', '', lambda helper: options_hold(world("no-options"), helper, *options_cases()[1][1:])),
        ("fixed-pointer", '"yes" if request["recordCursor"] else "no"', '"yes"', lambda helper: options_hold(world("fixed-pointer"), helper, *options_cases()[0][1:])),
        ("fractional-rate-accepted", 'raise CaptureFailure("invalid-frame-rate", "The recording frame rate is invalid. Set Frames per second in Capture settings and try again.")', 'pass',
         lambda helper: refused_before_recorder(base / "rec-fractional-rate-control", helper, {**payload, "recordFolder": str(world("fractional-rate-control") / "videos")}, "invalid-frame-rate")),
    ]:
        assert not check(mutated(name, before, after)), "control did not fail: " + name
    sources = [{"name": "source-1", "source": "device:fixture-speaker.monitor"}, {"name": "source-2", "source": ""}]
    wanted = ["default_output", "device:fixture-speaker.monitor", "device:fixture-mic"]
    assert audio_holds(world("audio-sources"), HELPER, "desktop", sources, wanted), "audio sources"
    assert audio_holds(world("audio-none"), HELPER, "none", [], []), "no audio"
    assert refused_before_recorder(world("audio-unoffered", nodes=[]), HELPER, {**request(base / "rec-audio-unoffered", "record-output"), "audioSources": [{"name": "source-1", "source": ""}]}, "audio-unavailable"), "no offered source"
    assert not audio_holds(world("audio-dropped"), mutated("no-audio-sources", 'for item in request["audioSources"]:', 'for item in []:'), "desktop", sources, wanted), "control did not fail: no-audio-sources"
    assert probe_holds(world("probe", languages=["eng", "osd"]), HELPER, "deu+eng", ["deu"]), "probe"
    assert probe_holds(world("probe-ready", languages=["eng", "deu", "osd"]), HELPER, "deu+eng", []), "probe ready"
    assert not probe_holds(world("probe-control", languages=["eng", "osd"]), mutated("no-missing-check", 'report = {"missing": [code for code in dict.fromkeys(languages.split("+")) if code not in installed]}', 'report = {"missing": []}'), "deu+eng", ["deu"]), "control did not fail: no-missing-check"
    cameras = {case[0]: case for case in camera_cases()}
    for name, nodes, wanted in cameras.values():
        assert cameras_offered(world(name, nodes=nodes), HELPER) == wanted, name
    for name, case, before, after in [
        ("camera-any-format", "camera-px13", ' and recordable(node):', ':'),
        ("camera-labels-shared", "camera-same-model", 'f"{label} ({path})" if labels.count(label) > 1 else label', 'label'),
    ]:
        _, nodes, wanted = cameras[case]
        assert cameras_offered(world(name, nodes=nodes), mutated(name, before, after)) != wanted, "control did not fail: " + name
    root = world("camera-absent")
    absent = {**request(root, "record"), "webcam": True, "webcamDevice": "/dev/video9"}
    assert refused_before_recorder(root, HELPER, absent, "camera-unavailable"), "absent camera"
    root = world("camera-absent-control")
    assert not refused_before_recorder(root, mutated("absent-camera", 'if camera not in cameras:', 'if False:'), {**absent, "recordFolder": str(root / "videos"), "stateDir": str(root / "state")}, "camera-unavailable"), "control did not fail: absent-camera"
    assert portal_cancel_holds(world("portal-cancel", picker=True), HELPER), "portal cancel"
    assert not portal_cancel_holds(world("portal-cancel-control", picker=True), mutated("picker-ignores-cancel", 'if line in ("", "cancel") or path.stat().st_size == 0:', 'if False:')), "control did not fail: picker-ignores-cancel"
    assert handoff_holds(world("handoff", picker=True), HELPER), "picked screen hand-off"
    assert handoff_refused(world("handoff-refused", picker=True), HELPER), "picked screen that is no output"
    assert not handoff_holds(world("handoff-control", picker=True), mutated("handoff-ignored", "if portal and line.startswith(PICKED_OUTPUT):", "if False:")), "control did not fail: handoff-ignored"
    assert not handoff_refused(world("handoff-refused-control", picker=True), mutated("handoff-any-name", 'if name not in [output["name"] for output in outputs]:', "if False:")), "control did not fail: handoff-any-name"
    for name, audio, post in [("saved", "desktop", True), ("saved-silent", "none", True), ("saved-unprocessed", "desktop", False),
                              ("saved-unprocessed-silent", "none", False)]:
        assert saved_holds(world(name), HELPER, audio, post), name
    for name, config, diagnostics in [
        ("processing-failure", {"ffmpegFail": True}, b"fixture ffmpeg failure\n"),
        ("measurement-and-thumbnail-failure", {"fail": "ffmpeg"}, b"fixture failure\nfixture failure\n"),
    ]:
        assert processing_failure_holds(world(name, **config), HELPER, diagnostics), name
    for signum in (signal.SIGKILL, signal.SIGTERM):
        failed = killed_processing_failure(world("processing-" + signum.name, ffmpegHold=True), HELPER, signum)
        assert not failed, f"{signum.name}: {failed}"
    # Each worker fault fails function 18 under the condition that names it.
    for name, before, after, signum, reason in [
        ("stopped-after-processing", '                emit("stopped", path=str(path))\n', '', signal.SIGKILL, "no-stopped-before-hold"),
        ("unprefixed-processing-output", 'tempfile.mkstemp(prefix=PROCESSING_PREFIX', 'tempfile.mkstemp(prefix=".other-"', signal.SIGTERM, "processing-temp-count"),
        ("live-output-refused", 'except BlockingIOError:\n            continue', 'except BlockingIOError:\n            raise', signal.SIGKILL, "live-next-recording-exit"),
        ("unlocked-processing-output", 'fcntl.flock(fd, fcntl.LOCK_EX)', 'pass', signal.SIGKILL, "live-temp-removed"),
        ("unowned-tool", 'if libc.prctl(1, stop, 0, 0, 0) != 0:', 'if False:', signal.SIGKILL, "ffmpeg-alive"),
        ("processed-in-place", 'self.spawn(args + [str(temp)]', 'self.spawn(args + [str(path)]', signal.SIGTERM, "recording-bytes"),
        ("terminated-output-kept", '            temp.unlink(missing_ok=True)\n            os.close(fd)', '            os.close(fd)', signal.SIGTERM, "temp-left"),
        ("stale-output-unremovable", 'fcntl.LOCK_NB)\n            temp.unlink(missing_ok=True)', 'fcntl.LOCK_NB)\n            raise OSError("stale output kept")', signal.SIGKILL, "next-recording-exit"),
        ("kept-processing-output", 'remove_stale_processing(folder)\n', 'pass\n', signal.SIGKILL, "stale-temp-kept"),
    ]:
        failed = killed_processing_failure(world(name, ffmpegHold=True), mutated(name, before, after), signum)
        assert failed.startswith(reason + ":"), f"control {name}: {failed or 'held'}"
    # SIGTERM held pending, then delivered while the worker holds ffmpeg's
    # Popen waitpid lock, as a handler that interrupts poll() runs; and an
    # ffmpeg that outlives the handler's SIGTERM, so only the main thread's
    # release ends it. Each case has the control that fails it.
    window = [("child = self.spawn(args + [str(temp)], stdout=subprocess.PIPE, stderr=log)\n",
               "child = self.spawn(args + [str(temp)], stdout=subprocess.PIPE, stderr=log)\n            signal.pthread_sigmask(signal.SIG_BLOCK, [signal.SIGTERM])\n"),
              ("        while child.poll() is None:\n            self.exit_if_signalled()\n            left = PROCESSING_STALL", "        while child.poll() is None:\n            if signal.SIGTERM in signal.sigpending():\n                with child._waitpid_lock:\n"
               "                    signal.pthread_sigmask(signal.SIG_UNBLOCK, [signal.SIGTERM])\n            self.exit_if_signalled()\n            left = PROCESSING_STALL")]
    reaping = [("        self.signalled = self.signalled or signum\n", "        self.release()\n        raise SystemExit(128 + signum)\n")]
    untimed = [("                if not self.wait_processing(child, log):\n                    return False\n", "                child.wait()\n")]
    for name, edits, outlives, wanted in [("term-in-poll", window, False, ""), ("reaping-handler", window + reaping, False, "worker-not-exited: SIGTERM"),
                                          ("term-outlived", [], True, ""), ("untimed-processing-wait", untimed, True, "worker-not-exited: SIGTERM")]:
        changed = source
        for before, after in edits:
            assert changed.count(before) == 1, name
            changed = changed.replace(before, after)
        (base / (name + ".py")).write_text(changed)
        failed = killed_processing_failure(world(name, ffmpegHold=True, ffmpegOutlivesTerm=outlives), base / (name + ".py"), signal.SIGTERM)
        assert failed.startswith(wanted) and bool(failed) == bool(wanted), f"{name}: {failed or 'held'}"
    for name, blocked in [("own-log", False), ("log-move-failure", True)]:
        assert overlapping_processing_failure_holds(world(name, ffmpegHold=True, ffmpegFail=True), HELPER, blocked), name
    for name, before, after in [
        ("log-copies-next-run", 'shutil.copyfileobj(log, kept)', 'with source.open("rb") as current:\n                shutil.copyfileobj(current, kept)'),
        ("log-removes-next-run", 'current is not None and (current.st_dev, current.st_ino) == (held.st_dev, held.st_ino)', 'current is not None'),
    ]:
        assert not overlapping_processing_failure_holds(world(name, ffmpegHold=True, ffmpegFail=True), mutated(name, before, after)), "control did not fail: " + name
    assert portal_exit_holds(world("portal-exit", portalCancel=True), HELPER), "portal picker cancel"
    worker_failure_messages()
    assert service_notices(), "service notices"
    service = (HELPER.parent.parent / "Service.qml").read_text()
    for name, before, after in [
        ("notice-processing-ignored", 'event.processing === "failed"', 'false'),
        ("notice-reason-renamed", 'event.reason === "language-data-unavailable"', 'event.reason === "english-data-unavailable"'),
        ("notice-unstyled", '{ "x-vgs-icon": "camera", "x-vgs-tone": "success" }', '{}'),
        ("notice-imageless", 'if (image !== "") hints["image-path"] = image;', ''),
        ("notice-buttonless", '(event.actions || []).map(action => ({ id: action.id, label: action.label }))', '[]'),
        ("notice-linkless", 'if (reference.page !== "") hints["x-vgs-page"] = reference.reference;', ''),
        ("notice-pathless", 'message = event.path;', 'message = "";'),
    ]:
        assert service.count(before) == 1, name
        assert not service_notices(service.replace(before, after)), "control did not fail: " + name
    for name, before, after, check in [
        ("raw-replaced", 'if code or temp.stat().st_size == 0:', 'if temp.stat().st_size == 0:', lambda helper: processing_failure_holds(world("raw-replaced", ffmpegFail=True), helper)),
        ("portal-cancel-failure", 'if target.startswith("portal") and self.recorder.returncode == PORTAL_CANCELLED:', 'if False:', lambda helper: portal_exit_holds(world("portal-exit-control", portalCancel=True), helper)),
        ("no-uri-copy", 'child = self.copy(io.BytesIO((path.as_uri() + "\\r\\n").encode()), "text/uri-list")', 'child = self.spawn([sys.executable, "-c", "pass"])', lambda helper: saved_holds(world("no-uri-copy"), helper)),
        ("old-clean-up-audio", 'levels = self.loudness(path, track, log) if clean else ""', 'levels = ",loudnorm=I=-14:TP=-1.5:LRA=11" if clean else ""', lambda helper: saved_holds(world("old-clean-up-audio"), helper)),
        ("raw-audio-kept", 'if request["postProcess"] or audio:', 'if request["postProcess"]:', lambda helper: saved_holds(world("raw-audio-kept"), helper, "desktop", False)),
        ("recorder-log-to-stderr", 'self.recorder = self.spawn(args, stdin=subprocess.DEVNULL, stdout=log, stderr=log)', 'self.recorder = self.spawn(args, stdin=subprocess.DEVNULL, stdout=log, stderr=sys.stderr)', lambda helper: saved_holds(world("log-to-stderr"), helper)),
        ("no-recorder-log-reference", 'return str(destination)', 'return None', lambda helper: failure_log_holds(world("no-log-reference", crash=True), helper, "fixture recorder crash: no encoder")),
        ("mutable-recorder-log-reference", 'return str(destination)', 'return str(source)', lambda helper: failure_log_holds(world("mutable-log-reference", crash=True), helper, "fixture recorder crash: no encoder")),
        ("premature-recorder-log-reference", 'if capture.recorder_log is not None:', 'if True:',
         lambda helper: refused_before_recorder(base / "rec-premature-log-reference", helper, {**payload, "recordFolder": str(world("premature-log-reference") / "videos")}, "invalid-frame-rate")),
    ]:
        assert not check(mutated(name, before, after)), "control did not fail: " + name
    assert failure_log_holds(world("crash", crash=True), HELPER, "fixture recorder crash: no encoder"), "crash log reference"
    assert failure_log_holds(world("start-failure", fail="gpu-screen-recorder"), HELPER, "fixture failure"), "failed start log reference"
    for name, languages in [("text-english", "eng"), ("text-german", "deu+eng")]:
        assert text_holds(world(name, languages=["eng", "deu", "osd"]), HELPER, languages), name
    root = world("text-invalid")
    payload = {**request(root, "text"), "ocrLanguages": "eng;deu"}
    code, messages, err = worker(root, payload)
    assert code == 1 and messages[-1].get("reason") == "invalid-languages" and not calls(root), "invalid languages"
    helper = mutated("invalid-languages-accepted", 'raise CaptureFailure("invalid-languages", "The text languages are invalid. Choose Text languages in Capture settings and try again.")', 'pass')
    root = world("text-invalid-control")
    code, messages, err = worker(root, {**request(root, "text"), "ocrLanguages": "eng;deu"}, helper)
    assert not (code == 1 and messages[-1].get("reason") == "invalid-languages" and not calls(root)), "control did not fail: invalid-languages-accepted"
    for name, before, after in [
        ("no-interword-spaces", ', "-c", "preserve_interword_spaces=1"', ''),
        ("english-only", '"-l", languages,', '"-l", "eng",'),
    ]:
        assert not text_holds(world(name + "-control", languages=["eng", "deu", "osd"]), mutated(name, before, after), "deu+eng"), "control did not fail: " + name
    assert language_tui_holds(base, TUI), "language TUI"
    script = TUI.read_text()
    before = 'print(*report["missing"])'
    assert script.count(before) == 1, "language TUI control match"
    control = base / "tui-no-missing-check.sh"
    control.write_text(script.replace(before, 'print("eng", *report["missing"])'))
    assert not language_tui_holds(base, control, "-control"), "control did not fail: tui-installs-installed"
    before = 'tesseract-ocr-${code//_/-}'
    assert script.count(before) == 1, "language TUI apt control match"
    control = base / "tui-apt-underscore.sh"
    control.write_text(script.replace(before, 'tesseract-ocr-$code'))
    assert not language_tui_holds(base, control, "-apt-control"), "control did not fail: tui-apt-underscore"
    return ("record-no-snap,record-no-output-match,record-window-boxes,record-no-camera,webcam-old-place,no-recorder-options,fixed-pointer,fractional-rate-accepted,"
            "no-audio-sources,no-missing-check,camera-any-format,camera-labels-shared,absent-camera,picker-ignores-cancel,handoff-ignored,handoff-any-name,raw-replaced,kept-processing-output,stopped-after-processing,"
            "no-uri-copy,recorder-log-to-stderr,no-recorder-log-reference,mutable-recorder-log-reference,log-copies-next-run,log-removes-next-run,premature-recorder-log-reference,invalid-languages-accepted,no-interword-spaces,english-only,tui-installs-installed,tui-apt-underscore,"
            "unlocked-processing-output,reaping-handler,untimed-processing-wait,unprefixed-processing-output,live-output-refused,unowned-tool,processed-in-place,"
            "terminated-output-kept,stale-output-unremovable,portal-cancel-failure,notice-processing-ignored,notice-reason-renamed,"
            "notice-unstyled,notice-imageless,notice-buttonless,notice-linkless,notice-pathless")


def hyprctl_records(base):
    """The hyprctl stand-in's log holds a call record for every call and,
    for a call it ends without the real hyprctl, an exit record with the
    status it exits with and its refusal or exception."""
    real = base / "hyprctl-real"
    real.write_text("#!/bin/sh\necho ok\n")
    real.chmod(0o755)
    passing = {"hyprctl": str(real), "display": "wayland-fixture", "runtime": str(base)}
    on_socket = {"WAYLAND_DISPLAY": passing["display"], "XDG_RUNTIME_DIR": passing["runtime"]}
    for name, config, socket, cause in [
        ("hyprctl-passes", passing, on_socket, None),
        ("hyprctl-no-real", {}, on_socket, "reason"),
        ("hyprctl-non-nested", passing, {}, "reason"),
        ("hyprctl-unreadable-config", None, on_socket, "JSONDecodeError"),
    ]:
        root, log = base / name, base / (name + ".jsonl")
        plant(root, config or {}, log)
        if config is None:
            (root / "config.json").write_text("{")
        argv = ["reload", "config-only"]
        done = subprocess.run([str(root / "bin/hyprctl"), *argv], env={**environment(root, {}), **socket}, capture_output=True, text=True, timeout=10)
        records = [json.loads(line) for line in log.read_text().splitlines()]
        assert [(r["event"], r["argv"]) for r in records[:1]] == [("call", argv)], name
        if cause is None:
            assert done.returncode == 0 and done.stdout == "ok\n" and len(records) == 1, name
            continue
        assert done.returncode != 0 and len(records) == 2 and records[1]["event"] == "exit", name
        assert records[1]["status"] == done.returncode and records[1]["pid"] == records[0]["pid"], name
        assert records[1].get("reason") if cause == "reason" else records[1].get("exception") == cause, name


def main():
    release_deadline()
    processing_progress()
    config = {}
    output = "NESTED"
    dimensions = (320, 240)
    if len(sys.argv) > 1:
        assert sys.argv[1] == "--nested" and len(sys.argv) == 8
        real, output, width, height, display, runtime = sys.argv[2:]
        config = {"real": {"grim": real}, "display": display, "runtime": runtime}
        dimensions = (int(width), int(height))
    service_rectangles()
    restore_target()
    unread_windows()
    recorded_windows()
    service_completion()
    service_cancel_cleanup()
    delay_choice()
    with tempfile.TemporaryDirectory(prefix="capture-test-") as temp:
        base = Path(temp).resolve()
        def world(name, **extra):
            root = base / name
            plant(root, {**config, **extra})
            return root
        hyprctl_records(base)
        root = world("reported-sequence")
        # Reproduce the loaded parent without a real scheduling wait. The
        # worker runs unchanged; only the observer's clock advances after a
        # saved event is already readable. The former one-second guard fails.
        observed_clock, observed_read, offset = time.monotonic, Lines.read, [0]
        def late_read(reader, timeout):
            messages = observed_read(reader, timeout)
            if any(message["event"] == "saved" for message in messages):
                offset[0] += 2
            return messages
        with patch.object(Lines, "read", late_read), patch.object(time, "monotonic", lambda: observed_clock() + offset[0]):
            assert capture_sequence(root, output=output), "reported capture sequence delivers exact results in completion order after a delayed observer"
        screenshot_capture_counts(base, world)
        root = world("screenshot")
        payload = request(root, "screenshot")
        payload["output"] = output
        assert screenshot_holds(root, payload, HELPER, dimensions), "screenshot mode and clipboard"
        root = world("area")
        assert area_holds(root, request(root, "screenshot-area"), HELPER), "area capture with the control pipe open"
        cancels = ("cancel", "escape", "second-press", "record-second-press", "eof")
        for name, action, extra, line, event in [
            ("cancel", "screenshot-area", {"cancel": True}, None, "cancelled"),
            ("escape", "screenshot-area", {"escape": True}, None, "cancelled"),
            ("second-press", "screenshot-area", {"hold": True}, "cancel\n", "cancelled"),
            ("record-second-press", "record", {"hold": True}, "cancel\n", "cancelled"),
            ("text", "text", {}, None, "copied"),
            ("empty-text", "text", {"text": ""}, None, "error"),
            ("selection-failure", "text", {"fail": "slurp"}, None, "error"),
            ("grim-failure", "screenshot", {"fail": "grim"}, None, "error"),
            ("clipboard-failure", "screenshot", {"fail": "wl-copy"}, None, "saved"),
            ("ocr-failure", "text", {"fail": "tesseract"}, None, "error"),
            ("recorder-failure", "record", {"fail": "gpu-screen-recorder"}, None, "error"),
            ("recorder-crash", "record", {"crash": True}, None, "error"),
        ]:
            root = world(name, **extra)
            if name in (*cancels, "empty-text", "ocr-failure"):
                (root / "clipboard").write_bytes(b"previous clipboard")
            payload = request(root, action)
            payload["output"] = output
            code, messages, err = worker(root, payload, line=line)
            assert messages and messages[-1]["event"] == event and code == (1 if event == "error" or name == "clipboard-failure" else 0), (name, messages, err)
            assert not alive(root, "slurp") and thawed(messages), (name, "selector or freeze left running")
            if name in cancels:
                assert not (root / "pictures").exists() and not (root / "videos").exists() and (root / "clipboard").read_bytes() == b"previous clipboard", name
            if name == "clipboard-failure":
                assert "fixture failure" in err, "native provider failure reaches Service stderr"
            if name == "text":
                assert (root / "clipboard").read_bytes() == b"Nested capture text"
                assert not tool_calls(root, "grim"), "text crops the selection from the held frame, with no grim run"
                assert messages[0] == {"event": "freeze", "cursor": False}, "text asks for the held frame without the pointer"
            if name == "empty-text":
                assert (root / "clipboard").read_bytes() == b"previous clipboard"
            if name == "ocr-failure":
                assert "fixture failure" not in messages[-1]["message"] and "Try again" in messages[-1]["message"]
                assert (root / "clipboard").read_bytes() == b"previous clipboard"
        # A cancel read as slurp answers still wins over the box it printed,
        # and the stderr of that terminated slurp is no failure.
        def late_answer_holds(helper):
            root = world("late-answer-" + helper.stem, slurpAnswersTerm=True)
            (root / "clipboard").write_bytes(b"previous clipboard")
            code, messages, err = worker(root, request(root, "screenshot-area"), helper, line="cancel\n")
            return (code == 0 and [m["event"] for m in messages][-1:] == ["cancelled"] and not (root / "pictures").exists()
                    and (root / "clipboard").read_bytes() == b"previous clipboard")
        assert late_answer_holds(HELPER), "late answer"
        for name, before, after in [
            ("geometry-over-cancel", "if cancelled or child.returncode or not geometry:", "if child.returncode or not geometry:"),
            ("late-answer-error", "if not cancelled and err and err != SELECTION_CANCELLED:", "if err and err != SELECTION_CANCELLED:"),
        ]:
            original = HELPER.read_text()
            assert original.count(before) == 1, name
            helper = base / f"{name}.py"
            helper.write_text(original.replace(before, after))
            assert not late_answer_holds(helper), f"control did not fail: {name}"
        freeze_crop_cases(base, world)
        root = world("record")
        assert record_holds(root, request(root, "record"), HELPER), "record SIGINT finalization"
        root = world("freeze-released", clipboardHold=True)
        assert freeze_released_holds(root, request(root, "screenshot-area"), config, HELPER), "freeze ends with the capture"
        before = 'os.execvpe("wl-copy", ["wl-copy", "--foreground", "--type", mime], os.environ)'
        assert HELPER.read_text().count(before) == 1
        waiting = base / "waiting-clipboard.py"
        waiting.write_text(HELPER.read_text().replace(before, 'self.spawn(["wl-copy", "--foreground", "--type", mime], stdin=sys.stdin).communicate()'))
        root = world("waiting-clipboard", clipboardHold=True)
        assert not freeze_released_holds(root, request(root, "screenshot-area"), config, waiting), "control: blocking on the clipboard retains a capture helper"
        for audio, wanted in [("none", None), ("microphone", "default_input"), ("both", "default_output|default_input")]:
            root = world("record-" + audio)
            payload = request(root, "record")
            payload["audio"] = audio
            assert record_holds(root, payload, HELPER), audio
            args = next(row["args"] for row in calls(root) if row["tool"] == "gpu-screen-recorder")
            assert ("-a" not in args) if wanted is None else args[args.index("-a") + 1] == wanted
        root = world("relative-folder")
        payload = request(root, "screenshot")
        payload.update(folder="relative", output=output)
        code, messages, err = worker(root, payload)
        assert code == 1 and messages[-1]["event"] == "error" and not (root / "clipboard").exists()
        source = HELPER.read_text()
        screenshot_choices(base, source)
        recording_controls = recording_functions(base, source)
        notification_controls = notification_functions(base, source, world)
        unmeasured = real_processing(base, source)
        for name, installed, languages in [("english-data-missing", ["osd"], "eng"), ("german-data-missing", ["eng", "osd"], "deu+eng")]:
            root = world(name, languages=installed)
            assert language_data_error_holds(root, HELPER, languages), name
        before = "for pattern, reason, message in OCR_FAILURES:"
        assert source.count(before) == 1, "OCR error classification control match"
        changed = source.replace(before, "for pattern, reason, message in ():")
        assert changed != source
        helper = base / "raw-ocr-error.py"
        helper.write_text(changed)
        root = world("raw-ocr-error", languages=["eng"])
        assert not language_data_error_holds(root, helper, "deu+eng"), "control did not fail: raw OCR error"
        mutations = [
            ("no-output", 'args = ["grim", "-o", request["output"]]', 'args = ["grim"]', "screenshot"),
            ("no-clipboard", 'os.execvpe("wl-copy", ["wl-copy", "--foreground", "--type", mime], os.environ)', 'os.execvpe(sys.executable, [sys.executable, "-c", "pass"], os.environ)', "screenshot"),
            ("hard-stop", 'self.recorder.send_signal(signal.SIGINT)\n                        stopping = True', 'self.recorder.send_signal(signal.SIGKILL)\n                        stopping = True', "record"),
        ]
        for name, before, after, action in mutations:
            assert source.count(before) == 1, name
            changed = source.replace(before, after)
            assert changed != source
            helper = base / f"{name}.py"
            helper.write_text(changed)
            root = world(name)
            payload = request(root, action)
            payload["output"] = output
            holds = record_holds(root, payload, helper) if action == "record" else screenshot_holds(root, payload, helper, dimensions)
            assert not holds, f"control did not fail: {name}"
        for name, before, after, check, extra in [
            ("inherited-stdin", 'kwargs.setdefault("stdin", subprocess.DEVNULL)', 'pass', lambda root, helper: area_holds(root, request(root, "screenshot-area"), helper), {}),
        ]:
            assert source.count(before) == 1, name
            changed = source.replace(before, after)
            assert changed != source
            helper = base / f"{name}.py"
            helper.write_text(changed)
            root = world(name, **extra)
            assert not check(root, helper), f"control did not fail: {name}"
        root = world("xdg")
        dirs = root / "home/.config"
        dirs.mkdir(parents=True)
        (dirs / "user-dirs.dirs").write_text('XDG_PICTURES_DIR="$HOME/My Pictures"\nXDG_VIDEOS_DIR="$HOME/My Videos"\n')
        payload = request(root, "screenshot")
        payload.update(folder="", output=output)
        code, messages, err = worker(root, payload)
        assert code == 0 and Path(messages[-1]["path"]).parent == root / "home/My Pictures/Screenshots"
        # A service teardown kills its helper: no recorder survives that owner.
        root = world("teardown")
        proc = start_worker([sys.executable, str(HELPER), json.dumps(request(root, "record"))], env=environment(root, {}), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        answer_freeze(proc.stdin.fileno(), request(root, "record"), root)
        deadline = time.monotonic() + 5
        while not (root / "recorder-ready").exists() and proc.poll() is None and time.monotonic() < deadline:
            time.sleep(0.01)
        assert (root / "recorder-ready").exists()
        proc.terminate()
        proc.communicate(timeout=10)
        assert (root / "signal").read_text() == str(signal.SIGINT)
        try:
            os.kill(int((root / "recorder-ready").read_text()), 0)
        except ProcessLookupError:
            pass
        else:
            raise AssertionError("recorder survived worker teardown")
        # Quickshell destroys a Process with SIGKILL. Adopt the test child
        # here so the fixture can reap it after the worker is killed.
        assert ctypes.CDLL(None).prctl(36, 1, 0, 0, 0) == 0, "test subreaper setup"
        for name, action, extra in [
            ("killed-recorder-owner", "record", {}),
            ("killed-clipboard-owner", "screenshot", {"clipboardHold": True}),
            ("killed-copy-owner", "screenshot", {"clipboardHold": True}),
        ]:
            root = world(name, **extra)
            payload = request(root, action)
            payload["output"] = output
            if name == "killed-copy-owner":
                payload["processing"] = "copy"
            assert killed_owner_holds(root, payload, config), name
        before = "if libc.prctl(1, stop, 0, 0, 0) != 0:"
        assert source.count(before) == 1
        helper = base / "unowned-child.py"
        helper.write_text(source.replace(before, "if False:"))
        root = world("unowned-child")
        assert not killed_owner_holds(root, request(root, "record"), config, helper), "control did not fail: unowned child"
    if unmeasured is None:
        recording_controls += ",no-trim"
    controls = ("capture-sequence,waiting-clipboard,screenshot-count-and-delay,crop-handshake,provider-completion,exit-keeps-freeze,delay-field-drawn,delay-unsaved,delay-saved-elsewhere,save-unsent,delay-unread,delay-overwritten,timeout-sent,delay-unchecked,undrawn-windows,drawn-window-delegate,model-windows,old-special-id-0.57-empty,raw-ocr-error,no-output,no-clipboard,hard-stop,inherited-stdin,unawaited-freeze,unowned-child,invalid-delay-accepted,invalid-processing-accepted,empty-selection-accepted,empty-displays-accepted,smart-snap,window-boxes,display-boxes,all-bounds,no-scale,no-rotation,no-cursor,no-crop-cursor,copy-saves,save-copies,no-delay,delay-ignores-cancel,no-timeout,written-ignores-cancel,selector-ignores-cancel,geometry-over-cancel,late-answer-error,no-selection-end," + recording_controls + "," + notification_controls)
    if unmeasured is not None:
        # The rest passed, but the real post-process could not run: not a pass.
        print(f"test-capture: status=not-measured cause={unmeasured}; controls={controls}")
        sys.exit(77)
    print("test-capture: pass; controls=" + controls)


if __name__ == "__main__":
    main()
