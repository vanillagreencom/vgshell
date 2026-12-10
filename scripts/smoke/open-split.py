#!/usr/bin/env python3
"""The open-split instrument and its reader, for scripts/smoke/rows/open-split.sh.

prepare TREE stamps a disposable harness copy's shared creation path. Each
stamp is one shell log line, `open-split: {"e","id","kind","t"}`, `t` the
GUI thread's Date.now() in integer milliseconds. The stamps cover every
build of a summoned kind (PluginLogic.SUMMONABLE_KINDS) or a pane, the
kinds a host builds on open:

  request, returned   SummonHost.summon's entry and return, the open
                      handler's synchronous span on the host side
  mount, mounted      PaneHost.mount's entry and return, a pane selection
  attempt             Plugins.attemptInstance's entry
  load, loaded        around Qt.createComponent: component load
  created             after component.createObject: object creation
  attach, attached    around `instance.shell = facadeFor(...)`: the
                      shell-tool attachment and every binding it runs
  built               attemptInstance's built return, after the context,
                      the record and its refresh
  open, opened        around the plugin's own open(payload)
  start, frame        the instance window's first GUI-thread frame start
                      (afterAnimating) after the build, then the first
                      frameSwapped handled after that start: Qt queued the
                      frame, which is not compositor presentation
                      (doc.qt.io/qt-6/qml-qtquick-window.html#frameSwapped-signal)
  content             at that frame stamp, `target`, the instance's
                      initialFocus as Qt names the object, or null;
                      `focus`, whether it holds active focus; `active`,
                      whether the window has the keyboard; `views`, the
                      FirstViews in the instance; and `items`, the sorted
                      "Type:text" of every shown Text that meets the window
                      and every clipping ancestor, whatever its opacity: a
                      list row fading in (ListEntrance) is built content
  view, settled,      a FirstView (shell/Ui/layout/FirstView.qml) completes,
  unsettled, gone     turns settled, turns unsettled as new values arrive,
                      and is destroyed; `id` is view:<n>
  step                one deferred FirstView step: `t` its start, `ms` its
                      length; it is logged after the step, so after any
                      settle the step itself made. A step that starts a
                      block's load is logged again, `block` true, as the
                      load ends: `ms` runs from the step's start to the
                      load's end, so it holds the block's whole build,
                      which the engine's incubation pauses only once its
                      objects are created and between their bindings and
                      completion handlers, and bounds from above the
                      longest span the build holds the GUI thread

The instrument changes no product decision: it logs and connects to the
window's signals, disconnecting after the measured swap. For the motion-off
Tailscale case, the content stamp pairs an afterAnimating snapshot with its
sync and swap rather than reading the live items on swap delivery.

framed LOG OFFSET KIND ID prints `framed` once the first open of KIND/ID
after byte OFFSET of LOG has its frame stamp, `no-open` when no such open
was logged yet, `no-build` when it returned without building KIND/ID, else
`pending`.

settled LOG OFFSET prints `settled` once every FirstView stamped after
OFFSET last turned settled or was destroyed, else `pending`; a log with
no view prints `settled`. A step stamp is no state.

content LOG OFFSET KIND ID SETTLED_JSON compares the open's frame content
stamp with SETTLED_JSON, the same record the probe reads once the
instance settles. It prints `no-view` when the settled instance holds no
FirstView: nothing is deferred, its first frame is its whole build, and
the check makes no claim on it. Else it prints `equal`, or `differs` with
the items only one side holds and both focus readings. The frame must
hold an item and the initial focus target, the same object that holds
active focus once settled. Active focus at the frame is reported, not
judged: a new surface takes the keyboard when the compositor gives it,
which can come after its first frame (the VPN panel's target, its body,
is built at creation and reads false there).

sweep TREE SOURCES FLOOR... reads `shell listPlugins` JSON on stdin and prints
the class sweep. TREE is the tree the shell runs, whose PluginLogic.js
names the summonable kinds (SUMMONABLE_KINDS), read under node through its
bin/lib/qml-library.js; an empty or unreadable kind set exits 2. SOURCES
is the probe's `pluginSources` reply, each listed plugin's `bundled` or
`installed` source as Registry.sourceOf names it,
since a listing row carries the plugin's dir and no source. The sweep
prints `excluded ID needs=WHAT` for each plugin EXCLUDED names,
`off ID needs=NAME` for a bundled plugin off that a missing requirement
keeps off, `enable ID` for each other bundled plugin off, then `entry
KIND ID` for each summonable kind (PluginLogic SUMMONABLE_KINDS) and
`pane ID` for each pane of a plugin enabled or to be enabled. FLOOR's
`KIND/ID` members, which the row measures on their own routes, are left
out. A listing that is not scanned or lists no plugin, a listed plugin
SOURCES does not name, an excluded plugin it does not list, or a FLOOR
member it does not discover exits 2: an incomplete discovery is never an
empty sweep.

reading LOG OFFSET KIND ID PLACE OPEN CPU_SOME_PCT OUT_JSON prints that
open's split figures, one line for each build inside it and one for the
open, writes them to OUT_JSON, and exits 0 when every figure was read and 1,
printing `missing=`, when one was not. A stamp line that does not parse
exits 2: an unreadable reading is never a figure. Figures are separate
spans, never a sum:

  build: load_ms create_ms lend_ms attach_ms settle_ms open_ms
    lend_ms is created to attach: the instance's row and its capability
    providers. settle_ms is attached to built. open_ms is the plugin's own
    open() of that build. `within` names the build whose open() holds it,
    as a pane's build sits in the System window's open, or `-`.
  open: sync_ms first_content_ms frame_start_ms settle_ms
        longest_step_ms
    sync_ms is request to returned (mount to mounted for a pane), the
    handler the user waits on; first_content_ms is returned to the first
    queued frame of the opened build's window; frame_start_ms is returned
    to that frame's GUI-thread start. From the frame to the last settle
    stamp, settle_ms is that span and longest_step_ms the longest step
    stamp. With no FirstView in the open both read 0. The row prints
    both and judges neither.
"""
from fnmatch import fnmatchcase
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from textwrap import dedent

STAMP = re.compile(r"open-split: (.*?)\s*$")
OPENERS = {"request": "returned", "mount": "mounted"}
BUILD_SPANS = (("load_ms", "load", "loaded"), ("create_ms", "loaded", "created"),
               ("lend_ms", "created", "attach"), ("attach_ms", "attach", "attached"),
               ("settle_ms", "attached", "built"))


PLUGINS = "shell/Core/Plugins.qml"
SLOT = "shell/Hosts/PluginSlot.qml"
SUMMON = "shell/Hosts/SummonHost.qml"
PANES = "shell/Hosts/PaneHost.qml"
VIEW = "shell/Ui/layout/FirstView.qml"
TREES = {"tree-open-split", "tree-open-split-jarvis", "tree-open-split-control", "tree-open-split-eager",
         "tree-open-split-tailscale-control", "tree-power-base-before", "tree-pane-power",
         "tree-power-base-after"}

PANE = '"pane"'


def mark(event, id_expr, kind_expr):
    return f'Plugins.openSplitMark("{event}", {id_expr}, {kind_expr});'


def plugins_mark(event):
    return f'openSplitMark("{event}", id, kind);'


# The shown text meeting the window and every clipping ancestor, whatever
# its opacity. Keep the first-frame and settled read on this same function.
CONTENT = dedent(r"""
        const win = instance === null ? null : instance.Window.window;
        if (win === null || win === undefined) return { target: null, focus: false, active: false, views: 0, items: [] };
        const meets = item => {
            const at = item.mapToItem(null, 0, 0);
            let box = { x: at.x, y: at.y, r: at.x + item.width, b: at.y + item.height };
            const cut = clip => { box = { x: Math.max(box.x, clip.x), y: Math.max(box.y, clip.y), r: Math.min(box.r, clip.r), b: Math.min(box.b, clip.b) }; };
            cut({ x: 0, y: 0, r: win.width, b: win.height });
            for (let up = item.parent; up !== null; up = up.parent)
                if (up.clip) {
                    const p = up.mapToItem(null, 0, 0);
                    cut({ x: p.x, y: p.y, r: p.x + up.width, b: p.y + up.height });
                }
            return box.r > box.x && box.b > box.y;
        };
        const items = [];
        const powerLabels = instance.shell?.manifest?.id === "vgs.power" ? {} : null;
        let tailscaleContainer = false;
        let tailscaleLoading = false;
        const drawable = item => {
            for (let up = item; up !== null; up = up.parent)
                if (up.opacity <= 0) return false;
            return item.width > 0 && item.height > 0 && meets(item);
        };
        const visit = (item, parentVisible) => {
            const visible = parentVisible && item.visible;
            if (powerLabels !== null && item instanceof Text && (item.text === "Custom\u2026" || item.text === "Lock after")) {
                const at = item.mapToItem(null, 0, 0);
                const clips = [];
                for (let up = item.parent; up !== null; up = up.parent) {
                    if (!up.clip) continue;
                    const p = up.mapToItem(null, 0, 0);
                    clips.push([p.y, up.height]);
                }
                const label = String(item.text);
                if (powerLabels[label] === undefined) powerLabels[label] = [];
                powerLabels[label].push({ visible: visible, box: [at.y, item.height], meets: meets(item), clips: clips });
            }
            if (visible) {
                if (item.objectName === "tailscale-container") tailscaleContainer = drawable(item);
                if (item.objectName === "tailscale-loading") tailscaleLoading = drawable(item);
                if (item instanceof Text && String(item.text) !== "" && item.width > 0 && item.height > 0 && meets(item))
                    items.push(String(item).replace(/(_QMLTYPE_\d+)?\(.*$/, "") + ":" + String(item.text));
            } else if (powerLabels === null) return;
            for (const child of item.children) visit(child, visible);
        };
        visit(instance, true);
        items.sort();
        let views = 0;
        const count = item => {
            if (item.firstViewRoot === true) views++;
            for (const child of item.children) count(child);
        };
        count(instance);
        const focus = instance.initialFocus === undefined ? null : instance.initialFocus;
        const host = powerLabels === null ? null : instance.QsWindow.window;
        const geometry = powerLabels === null ? null : {
            nativeHeight: win.height, requestedHeight: host === null ? null : host.implicitHeight,
            fit: host === null || host.fit === undefined ? null : host.fit,
            labels: powerLabels
        };
        return { target: focus === null ? null : String(focus), focus: focus !== null && focus.activeFocus === true,
            active: win.active === true, views: views, items: items,
            tailscaleContainer: tailscaleContainer, tailscaleLoading: tailscaleLoading, geometry: geometry };
""").strip()

# Follow PluginSlot.inputWindow because Quickshell can supply the backing
# QQuickWindow after the slot builds. Each connection releases after use.
FRAME = dedent("""
        if (!openSplitKind(kind)) return;
        let hooked = false;
        const hook = () => {
            const win = slot.inputWindow;
            if (hooked || win === null || win === undefined) return;
            hooked = true;
            slot.inputWindowChanged.disconnect(hook);
            const paired = kind === "panel" && id === "vgs.tailscale";
            const instance = slot.instance;
            // Pair GUI snapshots with their sync and swap, as the motion
            // probe in scripts/smoke/Probe.qml does. A swap delivered after
            // another animation tick must not read that tick's QML items.
            const polished = [];
            let synchronized = null;
            const onSync = () => {
                synchronized = polished.length > 0 ? polished.shift() : null;
            };
            let started = false;
            const onStart = () => {
                if (paired) polished.push(openSplitContent(instance));
                else win.afterAnimating.disconnect(onStart);
                if (!started) {
                    started = true;
                    openSplitMark("start", id, kind);
                }
            };
            const onSwap = () => {
                if (!started || (paired && synchronized === null)) return;
                win.frameSwapped.disconnect(onSwap);
                if (paired) {
                    win.afterAnimating.disconnect(onStart);
                    win.afterSynchronizing.disconnect(onSync);
                }
                openSplitMark("frame", id, kind);
                const content = paired ? synchronized : openSplitContent(instance);
                console.info("open-split: " + JSON.stringify(Object.assign({ e: "content", id: id, kind: kind, t: Date.now() }, content)));
                if (paired && instance.openSplitSpinnerReady === false)
                    instance.openSplitSpinnerReady = true;
            };
            win.afterAnimating.connect(onStart);
            if (paired) win.afterSynchronizing.connect(onSync);
            win.frameSwapped.connect(onSwap);
        };
        slot.inputWindowChanged.connect(hook);
        hook();
""").strip()


def prepare(tree):
    from mutation_core import (AddBinding, AddMethod, AssignmentStatement, CallStatement, FunctionName, Initializer,
                        PrependStatement, ReturnStatement, mutate_timing_tree)

    def observed_call(file, component, object_id, member, callee, start, end, **scope):
        return (
            CallStatement(file, component, member, callee, start, object_id, **scope),
            CallStatement(file, component, member, callee, end, object_id, after=True, **scope),
        )

    edits = (
        AddMethod(PLUGINS, "Singleton", "openSplitFrame", FRAME, "id", "root", "id, kind, slot"),
        AddMethod(PLUGINS, "Singleton", "openSplitContent", CONTENT, "id", "root", "instance"),
        AddMethod(PLUGINS, "Singleton", "openSplitMark",
                  'if (openSplitKind(kind)) console.info("open-split: " + JSON.stringify({ e: event, id: id, kind: kind, t: Date.now() }));',
                  "id", "root", "event, id, kind"),
        AddMethod(PLUGINS, "Singleton", "openSplitKind",
                  'return Logic.SUMMONABLE_KINDS.indexOf(kind) !== -1 || kind === "pane";', "id", "root", "kind"),
        PrependStatement(PLUGINS, "Singleton", "attemptInstance", plugins_mark("attempt"), "root"),
        Initializer(PLUGINS, "Singleton", "attemptInstance", "component", plugins_mark("load"), before=True),
        Initializer(PLUGINS, "Singleton", "attemptInstance", "component", plugins_mark("loaded"), after=True),
        Initializer(PLUGINS, "Singleton", "attemptInstance", "instance", plugins_mark("created"), after=True),
        AssignmentStatement(PLUGINS, "Singleton", "attemptInstance", "instance.shell", plugins_mark("attach"), "root",
                            nested=True, before=True, source_call="facadeFor"),
        AssignmentStatement(PLUGINS, "Singleton", "attemptInstance", "instance.shell", plugins_mark("attached"), "root",
                            nested=True, after=True, source_call="facadeFor"),
        ReturnStatement(PLUGINS, "Singleton", "attemptInstance", plugins_mark("built"), "root", before=True),
        CallStatement(SLOT, "FocusScope", "reload", "built", "Plugins.openSplitFrame(pluginId, kind, slot);", "slot"),
        FunctionName(SUMMON, "Scope", "summon", "openSplitSummon", "host"),
        AddMethod(SUMMON, "Scope", "summon", "\n".join((
            mark("request", "id", "host.kind"),
            "const reply = openSplitSummon(id, payloadJson, origin);",
            mark("returned", "id", "host.kind"),
            "return reply;",
        )), "id", "host", "id, payloadJson, origin"),
        Initializer(SUMMON, "Scope", "callOpen", "reply", mark("open", "id", "host.kind"), nested=True, before=True),
        Initializer(SUMMON, "Scope", "callOpen", "reply", mark("opened", "id", "host.kind"), nested=True, after=True),
        FunctionName(PANES, "Scope", "mount", "openSplitMount", "host"),
        AddMethod(PANES, "Scope", "mount", "\n".join((
            mark("mount", "id", PANE),
            "const reply = openSplitMount(ctx, id, container, payloadJson);",
            mark("mounted", "id", PANE),
            "return reply;",
        )), "id", "host", "ctx, id, container, payloadJson"),
        *observed_call(PANES, "PluginSlot", "slot", "onBuilt", "instance.open",
                       mark("open", "mounted.pluginId", PANE), mark("opened", "mounted.pluginId", PANE),
                       in_binding=True, nested=True),
        AddBinding(VIEW, "Column", "openSplitView", '"view:" + String(Math.random()).slice(2)',
                   "firstViewRoot", "root", declaration="readonly property string"),
        AddMethod(VIEW, "Column", "openSplitMark",
                  'console.info("open-split: " + JSON.stringify(Object.assign({ e: event, id: openSplitView, kind: "view", t: Date.now() }, extra || {})));',
                  "openSplitView", "root", "event, extra"),
        AddBinding(VIEW, "Column", "onSettledChanged", 'openSplitMark(settled ? "settled" : "unsettled")',
                   "openSplitView", "root"),
        AddBinding(VIEW, "Column", "Component.onDestruction", 'openSplitMark("gone")', "onSettledChanged", "root"),
        AssignmentStatement(VIEW, "Column", "Component.onCompleted", "completed", 'openSplitMark("view");', "root",
                            in_binding=True, before=True),
        FunctionName(VIEW, "Column", "step", "openSplitStep", "root"),
        AddMethod(VIEW, "Column", "step", 'const begin = Date.now();\nopenSplitStep();\n'
                  'openSplitMark("step", { t: begin, ms: Date.now() - begin });', "openSplitView", "root"),
        # The block's load can continue after step() returns. Its second stamp
        # ends when the Loader reaches Ready or Error, before the view resumes.
        AddBinding(VIEW, "Loader", "openSplitBegin", "0", "wanted", "block", declaration="property real"),
        AssignmentStatement(VIEW, "Loader", "stepOnce", "asynchronous", "openSplitBegin = begin;", "block", before=True),
        CallStatement(VIEW, "Loader", "onStatusChanged", "view.resume",
                      'view.openSplitMark("step", { t: openSplitBegin, ms: Date.now() - openSplitBegin, block: true });',
                      "block", in_binding=True),
    )
    mutate_timing_tree(tree, TREES, edits)


def delay_tailscale_spinner(tree):
    from mutation_core import AddBinding, Binding, mutate_timing_tree

    panel = "shell/plugins/vgs.tailscale/Panel.qml"
    mutate_timing_tree(tree, {"tree-open-split-tailscale-control"}, (
        AddBinding(panel, "Item", "openSplitSpinnerReady", "false", "payload", "root",
                   declaration="property bool"),
        Binding(panel, "Spinner", "visible", 'root.openSplitSpinnerReady && root.main && body.tailscale.state === "checking"',
                object_name="tailscale-loading"),
    ))


def stamps(log, offset):
    """The stamp events after byte OFFSET of LOG, in log order."""
    with open(log, "rb") as source:
        source.seek(offset)
        text = source.read().decode(errors="replace")
    events = []
    for line in text.splitlines():
        found = STAMP.search(line)
        if found is None:
            continue
        try:
            event = json.loads(found.group(1))
        except json.JSONDecodeError as error:
            raise ValueError(f"open-split: unreadable stamp: {line.strip()!r}: {error}") from error
        if not (isinstance(event, dict) and isinstance(event.get("e"), str) and isinstance(event.get("id"), str)
                and isinstance(event.get("kind"), str) and isinstance(event.get("t"), int)
                and not isinstance(event.get("t"), bool)):
            raise ValueError(f"open-split: unreadable stamp: {line.strip()!r}")
        events.append(event)
    return events


def find_open(events, kind, id_):
    """The span [first, last] of the first top-level open of KIND/ID: a
    summon's request, or for a pane its mount, at depth 0. `last` is None
    while it has not returned."""
    opener = "mount" if kind == "pane" else "request"
    depth = 0
    for at, event in enumerate(events):
        if event["e"] in OPENERS:
            if depth == 0 and event["e"] == opener and event["kind"] == kind and event["id"] == id_:
                return at, close_of(events, at)
            depth += 1
        elif event["e"] in OPENERS.values():
            depth = max(depth - 1, 0)
    return None


def close_of(events, first):
    depth = 0
    for at in range(first, len(events)):
        name = events[at]["e"]
        if name in OPENERS:
            depth += 1
        elif name in OPENERS.values():
            depth -= 1
            if depth == 0:
                return at
    return None


def builds_in(events, first, last):
    """Each build between FIRST and LAST: its stamps by name, the build
    whose open() holds it, and the first frame stamps after its built."""
    end = len(events) if last is None else last + 1
    builds, opening = [], []
    for at in range(first, end):
        event = events[at]
        key = (event["kind"], event["id"])
        if event["e"] == "attempt":
            within = opening[-1]["key"] if opening else None
            builds.append({"key": key, "stamps": {"attempt": event["t"]}, "within": within})
        elif event["e"] in ("load", "loaded", "created", "attach", "attached", "built"):
            build = next((b for b in reversed(builds) if b["key"] == key and "built" not in b["stamps"]), None)
            if build is not None:
                build["stamps"].setdefault(event["e"], event["t"])
        elif event["e"] == "open":
            build = next((b for b in reversed(builds) if b["key"] == key and "built" in b["stamps"]
                          and "open" not in b["stamps"]), None)
            if build is not None:
                build["stamps"]["open"] = event["t"]
                opening.append(build)
        elif event["e"] == "opened":
            build = next((b for b in reversed(opening) if b["key"] == key), None)
            if build is not None:
                build["stamps"]["opened"] = event["t"]
                opening.remove(build)
    for build in builds:
        for event in events[end:] if last is not None else []:
            if (event["kind"], event["id"]) != build["key"]:
                continue
            if event["e"] == "start" and "start" not in build["stamps"]:
                build["stamps"]["start"] = event["t"]
            elif event["e"] == "frame" and "start" in build["stamps"] and "frame" not in build["stamps"]:
                build["stamps"]["frame"] = event["t"]
    return builds


def span(stamps, first, last):
    return stamps[last] - stamps[first] if first in stamps and last in stamps else None


def reading(events, kind, id_):
    """The split figures of the first open of KIND/ID, and what is missing."""
    found = find_open(events, kind, id_)
    if found is None:
        return None, ["open"]
    first, last = found
    missing = []
    opened = {"kind": kind, "id": id_, "request": events[first]["t"]}
    if last is None:
        missing.append("returned")
    else:
        opened["returned"] = events[last]["t"]
    builds = builds_in(events, first, last)
    rows = []
    for build in builds:
        row = {"kind": build["key"][0], "id": build["key"][1],
               "within": "-" if build["within"] is None else ":".join(build["within"])}
        for name, a, b in BUILD_SPANS:
            row[name] = span(build["stamps"], a, b)
        row["open_ms"] = span(build["stamps"], "open", "opened")
        rows.append(row)
    target = next((b for b in builds if b["key"] == (kind, id_)), None)
    if target is None:
        missing.append("build")
    else:
        top = rows[builds.index(target)]
        missing += [name for name in [s[0] for s in BUILD_SPANS] + ["open_ms"] if top[name] is None]
        for stamp in ("start", "frame"):
            if stamp not in target["stamps"]:
                missing.append(stamp)
    returned = opened.get("returned")
    stamps_of = {} if target is None else target["stamps"]
    opened["sync_ms"] = None if returned is None else returned - opened["request"]
    opened["first_content_ms"] = None if returned is None or "frame" not in stamps_of else stamps_of["frame"] - returned
    opened["frame_start_ms"] = None if returned is None or "start" not in stamps_of else stamps_of["start"] - returned
    opened.update(deferral(events, target))
    return {"open": opened, "builds": rows}, missing


def deferral(events, target):
    """settle_ms and longest_step_ms from the target build's frame to the
    last settle stamp after it."""
    figures = {"settle_ms": None, "longest_step_ms": None}
    if target is None or "frame" not in target["stamps"]:
        return figures
    frame = target["stamps"]["frame"]
    settles = [e["t"] for e in events if e["kind"] == "view" and e["e"] == "settled"]
    end = max([frame] + [t for t in settles if t >= frame])
    steps = [e.get("ms", 0) for e in events if e["kind"] == "view" and e["e"] == "step" and frame <= e["t"] <= end]
    figures["settle_ms"] = end - frame
    figures["longest_step_ms"] = max(steps, default=0)
    return figures


VIEW_STATES = ("view", "settled", "unsettled", "gone")


def settled(events):
    """Whether every FirstView logged last turned settled or was destroyed."""
    last = {}
    for event in events:
        if event["kind"] == "view" and event["e"] in VIEW_STATES:
            last[event["id"]] = event["e"]
    return all(state in ("settled", "gone") for state in last.values())


def first_frame_content(events, kind, id_):
    found = find_open(events, kind, id_)
    if found is None:
        return None
    return next((e for e in events[found[0]:] if e["e"] == "content" and (e["kind"], e["id"]) == (kind, id_)), None)


def content(events, kind, id_, after):
    """The open's frame content stamp against AFTER: ("equal" | "no-view" |
    "differs", report)."""
    if after.get("views") == 0:
        return "no-view", {}
    stamp_ = first_frame_content(events, kind, id_)
    if stamp_ is None:
        return "differs", {"missing": "content"}
    first, later = stamp_.get("items", []), after.get("items", [])
    report = {"frame_target": stamp_.get("target"), "settled_target": after.get("target"),
              "frame_focus": stamp_.get("focus"), "frame_active": stamp_.get("active"), "settled_focus": after.get("focus"),
              "frame_only": sorted(set(first) - set(later)), "settled_only": sorted(set(later) - set(first)),
              "frame_items": len(first)}
    if stamp_.get("geometry") is not None or after.get("geometry") is not None:
        report.update(frame_geometry=stamp_.get("geometry"), settled_geometry=after.get("geometry"))
    equal = (sorted(first) == sorted(later) and len(first) > 0
             and stamp_.get("target") is not None and stamp_.get("target") == after.get("target")
             and after.get("focus") is True)
    return "equal" if equal else "differs", report


# Plugins the sweep never enables, each with what keeps it off: the
# sandbox cannot meet it without the host's authentication, or the
# plugin runs only in its own fixture world.
EXCLUDED = {
    "vgs.polkit": "the host's polkit authentication agent",
    "vgs.sudo": "the host's sudo authentication",
    "vgs.lock": "the host's PAM authentication",
    "vgs.jarvis": "the Jarvis fixture world (scripts/smoke/jarvis-console.sh), where the row measures it",
}
# The one judge of kinds, PluginLogic.js, loaded as every offline reader
# loads a shell library (bin/lib/qml-library.js).
KINDS = ("const { load } = require(process.argv[1]);"
         "process.stdout.write(JSON.stringify(load(process.argv[2]).SUMMONABLE_KINDS));")


def summonable(tree):
    """TREE's PluginLogic.SUMMONABLE_KINDS, read under node."""
    tree = Path(tree)
    try:
        run = subprocess.run(["node", "-e", KINDS, str(tree / "bin/lib/qml-library.js"), str(tree / "shell/Core/PluginLogic.js")],
                             capture_output=True, text=True, check=False)
    except OSError as error:
        raise ValueError(f"open-split: sweep: refused: kinds-unread error={error.strerror}") from error
    if run.returncode != 0:
        raise ValueError(f"open-split: sweep: refused: kinds-unread node-exit={run.returncode} {run.stderr.strip()}")
    try:
        kinds = json.loads(run.stdout)
    except json.JSONDecodeError as error:
        raise ValueError(f"open-split: sweep: refused: kinds-unread {error}") from error
    if not isinstance(kinds, list) or not all(isinstance(kind, str) and kind for kind in kinds):
        raise ValueError(f"open-split: sweep: refused: kinds-unread kinds={run.stdout!r}")
    return tuple(kinds)


def sweep(listing, sources, floor, kinds):
    """The sweep's lines from a `shell listPlugins` reply, each plugin's
    source, the FLOOR members the row measures itself and the summonable
    KINDS."""
    if not kinds:
        raise ValueError("open-split: sweep: refused: kinds=empty")
    if listing.get("scanned") is not True or not listing.get("plugins"):
        raise ValueError("open-split: sweep: refused: listing=unscanned-or-empty")
    plugins = listing["plugins"]
    ids = {p["id"] for p in plugins}
    unsourced = sorted(i for i in ids if sources.get(i) not in ("bundled", "installed"))
    if unsourced:
        raise ValueError("open-split: sweep: refused: source-unread=" + ",".join(unsourced))
    lost = sorted(set(EXCLUDED) - ids)
    if lost:
        raise ValueError("open-split: sweep: refused: excluded-unlisted=" + ",".join(lost))
    lines, opened, found = [], [], set()
    for plugin in sorted(plugins, key=lambda p: p["id"]):
        id_ = plugin["id"]
        if sources[id_] != "bundled" and id_ not in EXCLUDED:
            continue
        places = [(kind, id_) for kind in plugin.get("kinds", []) if kind in kinds or kind == "pane"]
        found |= {f"{kind}/{id_}" for kind, _ in places}
        if id_ in EXCLUDED:
            lines.append(f"excluded {id_} needs={EXCLUDED[id_]}")
            continue
        if not plugin.get("enabled"):
            missing = [r["name"] for r in plugin.get("requirements", []) if r.get("state") != "present" and not r.get("optional")]
            if missing:
                lines.append(f"off {id_} needs={','.join(missing)}")
                continue
            lines.append(f"enable {id_}")
        opened += places
    unfound = sorted(set(floor) - found)
    if unfound:
        raise ValueError("open-split: sweep: refused: floor-undiscovered=" + ",".join(unfound))
    lines += [f"entry {kind} {id_}" for kind, id_ in opened if kind != "pane" and f"{kind}/{id_}" not in floor]
    lines += [f"pane {id_}" for kind, id_ in opened if kind == "pane" and f"pane/{id_}" not in floor]
    return lines


def figure(value):
    return "-" if value is None else str(value)


def timing_scope(path, inputs):
    """Classify a complete NUL-delimited Git path list for one timed opening."""
    try:
        raw = Path(path).read_bytes()
    except OSError:
        return "unknown"
    if not inputs or (raw and not raw.endswith(b"\0")):
        return "unknown"
    paths = raw.split(b"\0")[:-1]
    if any(part in (b"", b".", b"..") for path in paths for part in path.split(b"/")):
        return "unknown"
    prefixes = tuple(os.fsencode(name) for name in inputs)
    below = tuple(prefix + b"/" for prefix in prefixes)
    patterns = tuple(prefix for prefix in prefixes if b"*" in prefix)
    touched = any(path in prefixes or path.startswith(below) or any(fnmatchcase(path, pattern) for pattern in patterns)
                  for path in paths)
    return "touched" if touched else "untouched"


# The original Home calibration (named in the row) saw these spreads.
# Two adjacent base readings can raise the observed spread for their pair.
POWER_SPREAD = {"first": (18, 11), "reopen-1": (24, 49), "reopen-2": (24, 49)}
POWER_METRICS = ("sync_ms", "first_content_ms")


class PowerPressureMismatch(ValueError):
    pass


def power_pair(phase, pressure_limit, readings):
    def pressure_tenths(text):
        if not isinstance(text, str) or not re.fullmatch(r"[0-9]+\.[0-9]", text):
            raise ValueError("open-split: power-pair: unread pressure")
        return int(text.replace(".", ""))

    maximum = pressure_tenths(pressure_limit)
    pressures, figures = [], []
    for reading in readings:
        if not isinstance(reading, dict) or reading.get("missing") != [] or not isinstance(reading.get("open"), dict):
            raise ValueError("open-split: power-pair: incomplete opening")
        pressures.append(pressure_tenths(reading.get("cpu_some_pct")))
        figures.append(reading["open"])
    # Adjacent readings in the same world can straddle a reported tenth.
    if max(pressures) > maximum or max(pressures) - min(pressures) > 1:
        raise PowerPressureMismatch("open-split: power-pair: unmatched pressure")
    result = []
    for metric, floor in zip(POWER_METRICS, POWER_SPREAD[phase]):
        before, candidate, after = (sample.get(metric) for sample in figures)
        if not all(type(value) is int and value >= 0 for value in (before, candidate, after)):
            raise ValueError("open-split: power-pair: unread latency")
        budget = max(before, after) + max(abs(before - after), floor)
        pressure = tuple(reading["cpu_some_pct"] for reading in readings)
        result.append((metric.removesuffix("_ms"), candidate, budget, before, after, *pressure))
    return result


def main(argv):
    if len(argv) == 7 and argv[1] == "power-pair" and argv[2] in POWER_SPREAD:
        readings = [json.loads(Path(path).read_text()) for path in argv[4:]]
        try:
            pair = power_pair(argv[2], argv[3], readings)
        except PowerPressureMismatch as error:
            print(error, file=sys.stderr)
            return 77
        for fields in pair:
            print(*fields)
        return 0
    if len(argv) >= 4 and argv[1] == "timing-scope":
        print(timing_scope(argv[2], argv[3:]))
        return 0
    if len(argv) == 3 and argv[1] == "prepare":
        prepare(Path(argv[2]))
        return 0
    if len(argv) == 3 and argv[1] == "delay-tailscale-spinner":
        delay_tailscale_spinner(Path(argv[2]))
        return 0
    if len(argv) == 4 and argv[1] == "tailscale-loading":
        stamp = first_frame_content(stamps(argv[2], int(argv[3])), "panel", "vgs.tailscale")
        if stamp is None or stamp.get("tailscaleContainer") is not True:
            print("no-container")
        else:
            print("loading" if stamp.get("tailscaleLoading") is True else "no-spinner")
        return 0
    if len(argv) == 6 and argv[1] == "framed":
        log, offset, kind, id_ = argv[2], int(argv[3]), argv[4], argv[5]
        result, missing = reading(stamps(log, offset), kind, id_)
        print("no-open" if result is None else "no-build" if "build" in missing and "returned" not in missing
              else "framed" if "build" not in missing and "frame" not in missing else "pending")
        return 0
    if len(argv) == 10 and argv[1] == "reading":
        log, offset, kind, id_, place, open_, pressure, out = argv[2], int(argv[3]), *argv[4:10]
        result, missing = reading(stamps(log, offset), kind, id_)
        result = {"place": place, "open": open_, "cpu_some_pct": pressure, "missing": missing,
                  **(result or {"open": None, "builds": []})}
        Path(out).write_text(json.dumps(result, indent=1) + "\n")
        for row in result["builds"]:
            print(f"open-split: place={place} open={open_} part=build kind={row['kind']} id={row['id']} "
                  + " ".join(f"{name}={figure(row[name])}" for name in [s[0] for s in BUILD_SPANS] + ["open_ms"])
                  + f" within={row['within']}")
        if result["open"] is not None:
            o = result["open"]
            print(f"open-split: place={place} open={open_} part=open kind={kind} id={id_} "
                  f"sync_ms={figure(o['sync_ms'])} first_content_ms={figure(o['first_content_ms'])} "
                  f"frame_start_ms={figure(o['frame_start_ms'])} settle_ms={figure(o['settle_ms'])} "
                  f"longest_step_ms={figure(o['longest_step_ms'])} "
                  f"cpu_some_pct={pressure}")
        if missing:
            print(f"open-split: place={place} open={open_} missing={','.join(missing)}")
            return 1
        return 0
    if len(argv) == 4 and argv[1] == "settled":
        print("settled" if settled(stamps(argv[2], int(argv[3]))) else "pending")
        return 0
    if len(argv) == 6 and argv[1] == "frame-height":
        frame = first_frame_content(stamps(argv[2], int(argv[3])), argv[4], argv[5])
        print(((frame or {}).get("geometry") or {}).get("nativeHeight", "unread"))
        return 0
    if len(argv) == 7 and argv[1] == "content":
        try:
            after = json.loads(argv[6])
        except json.JSONDecodeError as error:
            raise ValueError(f"open-split: unreadable settled content: {error}") from error
        verdict, report = content(stamps(argv[2], int(argv[3])), argv[4], argv[5], after)
        print(verdict if verdict != "differs" else "differs " + json.dumps(report, sort_keys=True))
        return 0
    if len(argv) >= 4 and argv[1] == "sweep":
        try:
            listing = json.load(sys.stdin)
            sources = json.loads(argv[3])
        except json.JSONDecodeError as error:
            raise ValueError(f"open-split: sweep: unreadable listing or sources: {error}") from error
        if not isinstance(sources, dict):
            raise ValueError("open-split: sweep: refused: sources=not-an-object")
        print("\n".join(sweep(listing, sources, argv[4:], summonable(argv[2]))))
        return 0
    print("usage: open-split.py prepare TREE | framed LOG OFFSET KIND ID | settled LOG OFFSET"
          " | content LOG OFFSET KIND ID SETTLED_JSON | sweep TREE SOURCES FLOOR..."
          " | delay-tailscale-spinner TREE | tailscale-loading LOG OFFSET"
          " | timing-scope PATHS INPUT..."
          " | power-pair PHASE PRESSURE_LIMIT BEFORE CANDIDATE AFTER"
          " | reading LOG OFFSET KIND ID PLACE OPEN CPU_SOME_PCT OUT_JSON", file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except (ValueError, OSError) as error:
        print(error, file=sys.stderr)
        sys.exit(2)
