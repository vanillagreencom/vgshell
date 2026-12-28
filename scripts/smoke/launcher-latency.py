#!/usr/bin/env python3
"""Disposable launcher observation and guarded capture controller.

prepare TREE instruments only a harness copy. measure KEYBOARD PID SOCKET
FIELD_JSON SURFACE_JSON PRESSURE OUTPUT takes twelve separate 50 ms o
presses. PRESSURE is the world's cpu.pressure file, harness.sh's
world_pressure_file, whose stall total is recorded beside each trial with
the host's /proc/pressure files and load; no reading judges a trial.
The first includes provider loading. Later presses retain the provider cache
but clear the display model. summary.json and per-trial PPM/JSON files retain
request-to-first-changed-glyph capture-return upper bounds, not presentation.

Reuses Phase 1 diagnosis-measure.py's keyboard/shot_grim correlation. A
frameSwapped signal is deliberately not a measurement: it can precede paint.
"""
import argparse
import json
import math
import os
from pathlib import Path
import re
import subprocess
from textwrap import dedent
import threading
import time


LAUNCHER = "shell/plugins/vgs.launcher/Launcher.qml"
CAPTURE_WIDTH = 12

# Each observer reads the real launcher's live model and query field.
OBSERVERS = (
    ("latencyNote", "kind, details", dedent("""
        latencyEvents.push(Object.assign({kind: kind, at: Date.now()}, details));
    """).strip()),
    ("latencyReset", "", dedent("""
        latencyEvents = [];
        return "reset";
    """).strip()),
    ("latencyClear", "", dedent("""
        setFilter("");
        return "cleared";
    """).strip()),
    ("latencyFixtureRows", "", dedent("""
        let count = 0;
        for (let i = 0; i < displayModel.count; i++) {
            const item = items[displayModel.get(i).itemId];
            if (item && (item.appId || "").indexOf("vgs-latency-o-") === 0) count++;
        }
        return count;
    """).strip()),
    ("latencyAppsLoaded", "", dedent("""
        const ids = itemOrder.filter(id => items[id].provider === "apps");
        return ids.length > 0 && ids.every(id => providersLoaded[id] === true);
    """).strip()),
    ("latencyRead", "", dedent("""
        // DesktopEntries is the actual Application model, not a row proxy:
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/DesktopEntries/
        const apps = DesktopEntries.applications.values;
        const fixture = id => id.indexOf("vgs-latency-o-") === 0;
        // The halo extends past the caret's own box. Use window coordinates
        // like Probe.windowBox does for the captured TextInput.
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#childrenRect-prop
        const halo = caret.childrenRect;
        const left = Math.min(0, halo.x), top = Math.min(0, halo.y);
        const right = Math.max(caret.width, halo.x + halo.width);
        const bottom = Math.max(caret.height, halo.y + halo.height);
        const caretBox = caret.mapToItem(null, left, top, right - left, bottom - top);
        return JSON.stringify({events: latencyEvents, text: filterText,
            apps: apps.length, fixtureApps: apps.filter(a => fixture(a.id)).length,
            items: itemOrder.length, rows: displayModel.count, fixtureRows: latencyFixtureRows(),
            providers: Object.keys(providersLoaded), mode: mode, fileMode: fileMode,
            appProviderWarm: latencyAppsLoaded(),
            // Character-position rectangles read the field without moving its cursor:
            // https://doc.qt.io/qt-6/qml-qtquick-textinput.html#positionToRectangle-method
            firstGlyphAdvance: filterText.length === 0 ? null :
                field.positionToRectangle(1).x - field.positionToRectangle(0).x,
            caretBox: [caretBox.x, caretBox.y, caretBox.width, caretBox.height],
            menusReady: menusReady, openingFinished: latencyOpeningFinished,
            theme: Theme.name, themeState: Theme.fileState,
            look: {palette: look.palette, card: look.card, highlight: look.highlight},
            hintGround: hintBackgroundContext});
    """).strip()),
)


def prepare(tree):
    from mutation_core import (AddBinding, AddMethod, AssignmentStatement, CallStatement,
                        PrependStatement, mutate_timing_tree)

    edits = (
        AddBinding(LAUNCHER, "Item", "latencyEvents", "[]", "id", "root", declaration="property var"),
        # card.settled enables height animation on the next turn. Only the
        # entrance animation and its endpoints tell us the field is in place.
        AddBinding(LAUNCHER, "Item", "latencyOpeningFinished",
                   "opened && card.entered && !cardEntrance.running && card.opacity === 1 && card.scale === 1 && card.lift === 0",
                   "latencyEvents", "root", declaration="readonly property bool"),
        *(AddMethod(LAUNCHER, "Item", name, body, "latencyEvents", "root", parameters)
          for name, parameters, body in reversed(OBSERVERS)),
        PrependStatement(LAUNCHER, "Item", "setFilter",
                         'latencyNote("filter-begin", {text: next, appProviderWarm: latencyAppsLoaded()});', "root"),
        CallStatement(LAUNCHER, "Item", "setFilter", "rebuildDisplay",
                      'latencyNote("filter-end", {text: filterText, rows: displayModel.count, fixtureRows: latencyFixtureRows()});',
                      "root", after=True),
        # Qt's event flag distinguishes repeat from a new press. Observe the
        # real assignment and let handleKey keep its decision about the event.
        # https://doc.qt.io/qt-6/qml-qtquick-keyevent.html#isAutoRepeat-prop
        AssignmentStatement(LAUNCHER, "TextInput", "Keys.onPressed", "event.accepted",
                            'root.latencyNote("press", {key: event.key, text: event.text, repeat: event.isAutoRepeat});',
                            "field", in_binding=True, before=True, source_call="root.handleKey"),
        AddBinding(LAUNCHER, "TextInput", "Keys.onReleased", 'event => {\n'
                   '    root.latencyNote("release", {key: event.key, text: event.text, repeat: event.isAutoRepeat});\n'
                   '    event.accepted = false;\n}', "Keys.onPressed", "field"),
    )
    mutate_timing_tree(tree, {"tree-launcher-latency"}, edits)


def ppm(data, expected_height):
    header = data.split(b"\n", 3)
    if len(header) != 4 or header[0] != b"P6" or header[2] != b"255":
        raise ValueError("capture: invalid-ppm")
    width, height = map(int, header[1].split())
    if width != CAPTURE_WIDTH or height != expected_height or len(header[3]) != width * height * 3:
        raise ValueError("capture: invalid-geometry")
    return header[3]


def first_glyph(baseline, final, captures, glyph_columns, caret_channels=()):
    """Judge only the actual first character, not an adjacent animated caret."""
    if type(glyph_columns) is not int or not 1 <= glyph_columns <= CAPTURE_WIDTH:
        raise ValueError("capture: unread-first-glyph-width")
    channels = [i for i, (a, b) in enumerate(zip(baseline, final))
                if (i not in caret_channels and abs(a - b) >= 40
                    and (i // 3) % CAPTURE_WIDTH < glyph_columns)]
    if len(baseline) != len(final) or len(channels) < 12:
        raise ValueError("capture: missing-glyph-discriminator")
    separation = sum(abs(final[i] - baseline[i]) for i in channels)
    for capture in captures:
        pixels = capture["pixels"]
        if len(pixels) != len(final):
            raise ValueError("capture: changed-geometry")
        capture["finalErrorRatio"] = sum(abs(pixels[i] - final[i]) for i in channels) / separation
    matching = next((i for i, c in enumerate(captures) if c["finalErrorRatio"] <= 0.10), None)
    if matching is None:
        raise ValueError("capture: no-changed-glyph")
    return matching, len(channels)


def context(pressure):
    reading = {name: Path("/proc", name).read_text().strip() for name in
               ("loadavg", "pressure/cpu", "pressure/memory", "pressure/io")}
    reading["world/cpu"] = Path(pressure).read_text().strip()
    return reading


def cpu_total(reading, name="world/cpu"):
    return int(re.search(r"^some .* total=(\d+)$", reading[name], re.M)[1])


def glyph_geometry(field, surface):
    """Map the plain TextInput's query origin to the output."""
    if (not isinstance(field, list) or len(field) != 4
            or not isinstance(surface, list) or len(surface) != 4):
        raise ValueError("capture: invalid-text-field-box")
    if any(type(v) not in (int, float) or not math.isfinite(v)
           for v in [*field, *surface]):
        raise ValueError("capture: invalid-text-field-reading")
    if (field[2] < CAPTURE_WIDTH or round(field[3]) < 1
            or surface[2] <= 0 or surface[3] <= 0):
        raise ValueError("capture: text-start-outside-field")
    # Launcher.qml anchors its unpadded TextInput after SearchGlyph; the
    # field's own origin is the first character, not the magnifier's box.
    x = round(surface[0] + field[0])
    y = round(surface[1] + field[1])
    return x, y, round(field[3])


def caret_channels(caret, surface, crop):
    if (not isinstance(caret, list) or len(caret) != 4
            or any(type(v) not in (int, float) or not math.isfinite(v) for v in caret)
            or caret[2] <= 0 or caret[3] <= 0):
        raise ValueError("capture: invalid-caret-box")
    x, y, height = crop
    left = surface[0] + caret[0] - x
    top = surface[1] + caret[1] - y
    columns = range(max(0, math.floor(left)), min(CAPTURE_WIDTH, math.ceil(left + caret[2])))
    rows = range(max(0, math.floor(top)), min(height, math.ceil(top + caret[3])))
    if len(columns) == CAPTURE_WIDTH and len(rows) == height:
        raise ValueError("capture: caret-covers-frame")
    return {channel for row in rows for column in columns
            for channel in range((row * CAPTURE_WIDTH + column) * 3,
                                 (row * CAPTURE_WIDTH + column + 1) * 3)}


def settled(snap, path, caret, expected=None):
    # The blinking halo is the only ignored part of the frame. Compare the
    # rest both between samples and against the original blank when clearing.
    def visible(pixels):
        return bytes(value for index, value in enumerate(pixels) if index not in caret)

    expected = visible(expected) if expected is not None else None
    previous = visible(snap(path.with_name("settle-first.ppm"))["pixels"])
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        current = snap(path)
        pixels = visible(current["pixels"])
        if pixels == previous and (expected is None or pixels == expected):
            return current
        previous = pixels
    raise TimeoutError("capture: baseline-not-restored")


def measure(args):
    out = args.output
    try:
        field, surface = json.loads(args.field), json.loads(args.surface)
    except (TypeError, json.JSONDecodeError) as error:
        raise ValueError("capture: unread-text-field-geometry") from error
    crop = glyph_geometry(field, surface)
    x, y, height = crop
    geometry = f"{x},{y} {CAPTURE_WIDTH}x{height}"
    out.mkdir(exist_ok=False)
    socket = Path(os.environ["XDG_RUNTIME_DIR"]) / os.environ["WAYLAND_DISPLAY"]
    if str(socket) != args.socket or not socket.is_socket():
        raise ValueError("input: socket-not-nested")
    # shell_env is the harness's explicit, scrubbed child environment.
    env = dict(os.environ)
    fifo = out / "keyboard.fifo"
    os.mkfifo(fifo)
    commands = os.open(fifo, os.O_RDWR | os.O_NONBLOCK)
    keylog = (out / "keyboard.log").open("wb")
    keyproc = subprocess.Popen([args.keyboard, str(fifo), "us", ""],
                               stdout=keylog, stderr=subprocess.STDOUT, env=env)

    def wait_key(text, offset=0):
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if text in (out / "keyboard.log").read_text()[offset:]:
                return
            if keyproc.poll() is not None:
                raise RuntimeError("keyboard: exited")
            time.sleep(0.005)
        raise TimeoutError(f"keyboard: no-ack={text}")

    def invoke(name, argument=""):
        run = subprocess.run(["qs", "ipc", "--pid", args.pid, "call", "smoke",
                              "invokeInstance", "overlay", "vgs.launcher", name, argument],
                             capture_output=True, text=True, timeout=10, check=True, env=env)
        # These private replies are bounded JSON or the literal reset; errors,
        # paging or an absent reply cannot become a reading.
        lines = run.stdout.strip().splitlines()
        if not lines:
            raise ValueError(f"ipc: empty-reply function={name}")
        return lines[-1]

    def read():
        return json.loads(invoke("latencyRead"))

    def snap(path):
        start = time.monotonic_ns() / 1e6
        run = subprocess.run(["/usr/bin/bash", "-c",
            'source "$1"; shot_grim "$2" "$3" -s 1 -g "$4" -t ppm -',
            "_", str(Path(__file__).with_name("shot.sh")), args.socket,
            os.environ["XDG_RUNTIME_DIR"], geometry],
            capture_output=True, timeout=11, check=True, env=env)
        end = time.monotonic_ns() / 1e6
        pixels = ppm(run.stdout, height)
        path.write_bytes(run.stdout)
        return {"start": start, "end": end, "file": str(path), "pixels": pixels}

    trials = []
    try:
        wait_key("ready")
        initial = read()
        if initial["openingFinished"] is not True:
            raise ValueError("capture: launcher-opening-incomplete")
        if (initial["text"] != "" or initial["rows"] != 0 or not initial["menusReady"]
                or initial["fixtureApps"] != 60 or initial["appProviderWarm"]):
            raise ValueError(f"workload: not-bare-launcher facts={initial}")
        blank_caret = caret_channels(initial.get("caretBox"), surface, crop)
        baseline = settled(snap, out / "blank.ppm", blank_caret)
        blank = baseline["pixels"]
        for index in range(12):
            trialdir = out / f"trial-{index:03d}"
            trialdir.mkdir()
            if index:
                if invoke("latencyClear") != "cleared":
                    raise ValueError("ipc: clear-refused")
                settled(snap, trialdir / "blank.ppm", blank_caret, blank)
            if invoke("latencyReset") != "reset":
                raise ValueError("ipc: reset-refused")
            ready = read()
            if (ready["appProviderWarm"] != (index > 0) or ready["text"] != ""
                    or ready["fixtureApps"] != 60 or ready["themeState"] != "absent"):
                raise ValueError(f"workload: cache-theme-fixture-not-ready facts={ready}")
            before = context(args.pressure)
            key_offset = (out / "keyboard.log").stat().st_size
            send = {}
            send_errors = []

            def press():
                try:
                    send["down"] = time.monotonic_ns() / 1e6
                    os.write(commands, b"down 32\n")
                    time.sleep(0.050)  # The measured physical-style hold, not a setup barrier.
                    send["up"] = time.monotonic_ns() / 1e6
                    os.write(commands, b"up 32\nsync\n")
                except Exception as error:
                    send_errors.append(repr(error))

            thread = threading.Thread(target=press)
            thread.start()
            captures = []
            deadline = time.monotonic() + 1
            while time.monotonic() < deadline:
                captures.append(snap(trialdir / f"frame-{len(captures):03d}.ppm"))
            after = context(args.pressure)
            thread.join(timeout=2)
            if thread.is_alive() or send_errors:
                raise RuntimeError(f"input: sender-failed errors={send_errors}")
            hold_ms = send["up"] - send["down"]
            # A 50 ms press held for less is the sender's fault, not load's,
            # which can only lengthen it; no upper bound is judged.
            if hold_ms < 45:
                raise ValueError(f"workload: 50ms-request-shorter-than-short-press actualMs={hold_ms}")
            wait_key("sync", key_offset)
            keyboard = (out / "keyboard.log").read_text()[key_offset:]
            if keyboard.splitlines() != ["down 32", "up 32", "sync"]:
                raise ValueError(f"workload: unexpected-input={keyboard!r}")
            facts = read()
            final_caret = caret_channels(facts.get("caretBox"), surface, crop)
            final = settled(snap, trialdir / "final.ppm", final_caret)
            advance = facts["firstGlyphAdvance"]
            if (type(advance) not in (int, float) or not math.isfinite(advance)
                    or not 1 <= advance <= CAPTURE_WIDTH):
                raise ValueError("capture: unread-first-glyph-advance")
            glyph_columns = math.floor(advance)
            first, channels = first_glyph(blank, final["pixels"], captures, glyph_columns,
                                          blank_caret | final_caret)
            visible = captures[first]
            prior_start = captures[first - 1]["start"] if first else send["down"]
            upper = visible["end"] - send["down"]
            bracket = visible["end"] - max(send["down"], prior_start)
            elapsed = captures[-1]["end"] - captures[0]["start"]
            pressure = (cpu_total(after) - cpu_total(before)) / (elapsed * 10)
            host_pressure = (cpu_total(after, "pressure/cpu") - cpu_total(before, "pressure/cpu")) / (elapsed * 10)
            reached = [e for e in facts["events"] if e["kind"] == "filter-end" and e["text"] == "o"]
            if (facts["fixtureApps"] != 60 or not reached
                    or reached[0]["fixtureRows"] != 60 or reached[0]["rows"] < 60):
                raise ValueError(f"workload: first-letter-fixture-not-reached facts={facts}")
            began = next(e for e in facts["events"] if e["kind"] == "filter-begin")
            if began["appProviderWarm"] != (index > 0) or not facts["appProviderWarm"]:
                raise ValueError("workload: provider-cache-changed")
            if facts["mode"] != "menu" or facts["fileMode"]:
                raise ValueError("workload: not-ordinary-app-menu")
            trial = {"index": index, "providerCache": "cold" if index == 0 else "warm",
                     "geometry": geometry, "send": send, "holdMs": hold_ms,
                     "fieldBox": field,
                     "surfaceBox": surface,
                     "firstGlyphAdvance": advance, "glyphColumns": glyph_columns,
                     "keyboard": keyboard, "facts": facts,
                     "before": before, "after": after, "upperMs": upper, "bracketMs": bracket,
                     "cpuSomePct": pressure, "hostCpuSomePct": host_pressure, "discriminantChannels": channels,
                     "firstMatchingCapture": first, "captures": []}
            for capture in captures:
                trial["captures"].append({k: v for k, v in capture.items() if k != "pixels"})
            (trialdir / "trial.json").write_text(json.dumps(trial, indent=2) + "\n")
            trials.append(trial)
        summary = {
            "trials": len(trials), "minUpperMs": min(t["upperMs"] for t in trials),
            "geometry": geometry, "fieldBox": field,
            "surfaceBox": surface,
            "maxUpperMs": max(t["upperMs"] for t in trials),
            "maxBracketMs": max(t["bracketMs"] for t in trials),
            "maxCaptureMs": max(c["end"] - c["start"] for t in trials for c in t["captures"]),
            "maxCpuSomePct": max(t["cpuSomePct"] for t in trials),
            "maxHostCpuSomePct": max(t["hostCpuSomePct"] for t in trials),
            "maxLoad": max(float(t[edge]["loadavg"].split()[0])
                           for t in trials for edge in ("before", "after")),
            "singleCharacter": all(t["facts"]["text"] == "o" for t in trials),
            "onePressRelease": all(
                sum(e["kind"] == "press" and not e["repeat"] for e in t["facts"]["events"]) == 1
                and sum(e["kind"] == "release" and not e["repeat"] for e in t["facts"]["events"]) == 1
                for t in trials),
            "initial": initial,
        }
        (out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
        print(json.dumps(summary), flush=True)
    finally:
        os.write(commands, b"quit\n")
        try:
            keyproc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            keyproc.terminate()
            keyproc.wait(timeout=10)
        os.close(commands)
        keylog.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    instrument = commands.add_parser("prepare")
    instrument.add_argument("tree", type=Path)
    capture = commands.add_parser("measure")
    for name in ("keyboard", "pid", "socket", "field", "surface", "pressure"):
        capture.add_argument(name)
    capture.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.command == "prepare":
        prepare(args.tree)
    else:
        measure(args)


if __name__ == "__main__":
    main()
