#!/usr/bin/env python3
"""Apply a named smoke control to its copy under the current sandbox.

Usage: mutate.py MUTATION SANDBOX. Exit 0 publishes the control. Exit 2
refuses an unsafe path, unreadable copy, or missing, ambiguous or unchanged
mutation target. Each file is published after all of its edits succeed.
Start the disposable tree only after the complete control succeeds.

mutate.py --jarvis-gate-daemon FILE GATE SEEN installs the named output
gate in one owned daemon copy.
mutate.py --jarvis-scripted-engine FILE MODE selects the ready or chained
plan in an owned engine copy.
mutate.py --jarvis-held-approvals FILE installs the named scripted ports
after the existing media ports in an owned daemon copy.
mutate.py --jarvis-instrument FILE GATES ENGINE INDICATOR prepares a daemon,
its adjacent engine and the scripted module they load.
mutate.py --jarvis-console-data FILE installs the Console's test data
in an already instrumented daemon.
mutate.py --jarvis-row-control CONTROL TREE changes a named control in
the owning Jarvis row's disposable tree.
mutate.py --jarvis-bubble-routes FILE OLD_GATES NEW_GATES moves the two
emitted Keys input paths to the owned Bubble gates directory.
mutate.py --jarvis-key-records FILE installs the two Keys receipt writers
in the row's own daemon copy.
mutate.py --jarvis-elevenlabs-origin SANDBOX PORT binds the owned provider
copy to the ElevenLabs scene's private loopback server.
mutate.py --network-control CONTROL SANDBOX applies one named control to
the Network row's private plugin override. The popup-close-first control
publishes a derived host beside its original and prints its file identity.
mutate.py --notifications-audio-body SITE reads the named shipped QML
audio method body from its source on stdin without evaluating it.
mutate.py --notifications-hold-rule-control CONTROL SANDBOX edits the
native hold control in the sandbox's installed rule.
mutate.py --ai-usage-control CONTROL SANDBOX edits an owned AI Usage copy.
mutate.py --ai-usage-origin PROVIDER SANDBOX PORT uses the private loopback
stand-in for the chosen vendor in that copy.
mutate.py --updates-control CONTROL SANDBOX edits an owned Updates copy.
mutate.py --power-control CONTROL SANDBOX prepares an owned Power control.
mutate.py --vpn-scanner-directories SANDBOX FIXTURE prepares the owned VPN
scanner to read the row's or screenshot's private plugin directories.
"""

import argparse
from dataclasses import replace
from functools import partial
import json
import os
from pathlib import Path
import re
import stat
import sys
from textwrap import dedent

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mutation_core import (
    AddBinding, AddChild, AddImport, AddMethod, AddSignal, AppendLoopStatement,
    AssignmentStatement, Binding, BindingFunction, BLOCK_BINDING_HEAD,
    CallArgument, CallStatement, DECLARATION_TOKENS, ELSE_BLOCK, FunctionBody,
    FunctionName, GlobalInitializer, IfBody, IfCondition, Initializer, LUA_HOLD_RULE_SITES, MoveChild,
    ObjectType, PrependStatement, PropertyType, PythonAssignment, PythonExpression, Refused, RelativeImport,
    RemoveChild, RemoveGlobalArrayElement, RemoveIfDisjunct, ReturnStatement,
    ReturnedArrayElement, ReturnedObjectProperty, ShellInheritedLaunch, ShellStartGuard, SwitchCaseStatement, TRY_BLOCK,
    apply_edits, apply_tree_edits, braced_controls, canonical_parts,
    comma_separated_spans, delimiter_end, depth_tokens, direct_functions, direct_return,
    direct_tokens, dotted_name, function_block, global_initializer, identity, javascript_declarations,
    matching_if, mutate_file, mutate_named_tree, object_member, owned, replace_assignment_statement, replace_value,
    replace_located_if_body, replace_lua_hold_rule, statement_blocks, statement_starts, statement_value_end,
    string_spellings, unique, value_span,
)
from qml_controls import blocks
from qml_source import blank_comments


CLIPBOARD_CHORD = (
    'var kind = target.kind;\n'
    '    if (terminal(target)) {{\n'
    '        if (action === "copy") return [{copy}, "c"];\n'
    '        if (action === "paste") return [{paste}, "v"];\n'
    '        return action === "pasteEntry" && kind === "terminal" ? [{entry}, "v"] : null;\n'
    '    }}\n'
    '    if (kind === "application" && action === "pasteEntry") return ["CTRL", "v"];\n'
    '    if (kind !== "application" && kind !== "vgs") return null;\n'
    '    if (action === "copy") return ["CTRL", "c"];\n'
    '    if (action === "paste") return ["CTRL", "v"];\n'
    '    return action === "cut" ? ["CTRL", "x"] : null;'
)

CLIPBOARD_CONTROL = (
    Binding(
        "shell/plugins/vgs.clipboard/Service.qml", "Item", "onShellChanged",
        '{\n'
        '        if (shell === null || registeredWith !== null) return;\n'
        '        registeredWith = shell;\n'
        '        shell.shortcut.register("toggle", "Clipboard history", () => "ok");\n'
        '        shell.shortcut.register("copy", "Copy", () => root.press("copy"));\n'
        '        shell.shortcut.register("paste", "Paste", () => root.press("paste"));\n'
        '        shell.shortcut.register("cut", "Cut", () => root.press("cut"));\n'
        '        shell.ipc.handle("toggle", () => root.toggle());\n'
        '        shell.ipc.handle("rows", filter => JSON.stringify({ images: root.storeDir + "/images", total: root.entries.length, rows: History.rows(root.entries, filter) }));\n'
        '        shell.ipc.handle("paste", id => root.put(id, true));\n'
        '        shell.ipc.handle("copy", id => root.put(id, false));\n'
        '        shell.ipc.handle("pin", id => root.change(id, History.repinned(root.entries, id)));\n'
        '        shell.ipc.handle("delete", id => root.change(id, History.removed(root.entries, id)));\n'
        '        shell.ipc.handle("clear", () => root.keep(History.cleared(root.entries)));\n'
        '    }', "root",
    ),
    Binding(
        "shell/plugins/vgs.clipboard/Service.qml", "Process", "onRunningChanged",
        '{\n'
        '            if (running || !root.watching) return;\n'
        '            console.warn("clipboard: watcher ended, started again in " + retry.interval + " ms");\n'
        '        }', "watcher",
    ),
    FunctionBody(
        "shell/plugins/vgs.clipboard/Service.qml", "Item", "refused", 'return "refused: " + key;', "root",
    ),
    FunctionBody(
        "shell/plugins/vgs.clipboard/ClipboardHistory.js", None, "chord",
        CLIPBOARD_CHORD.format(copy='"CTRL"', paste='"CTRL"', entry='"CTRL"'),
    ),
    Initializer(
        "shell/plugins/vgs.clipboard/Overlay.qml", "FocusScope", "refresh", "reply", 'shell.ipc.call("rows", "")',
    ),
    FunctionBody(
        "shell/plugins/vgs.clipboard/Overlay.qml", "FocusScope", "fileUrl",
        'return "file://" + (imagesDir + "-moved/" + id).split("/").map(encodeURIComponent).join("/");', "root",
    ),
)

KEY_PASSTHROUGH_NO_WINDOW_CLOSE = ReturnedArrayElement(
    "shell/Core/HyprlandLayer.js", "keyPassthroughLines",
    "        if window ~= nil and window.address == passthrough.window then passthrough.",
    '"        if window ~= nil and window.address == passthrough.window then local _ = passthrough end"',
)

KEYBOARD_COMPLETION_WITHOUT_EVENT = (
    AssignmentStatement(
        "shell/plugins/vgs.keyboard/Service.qml", "Connections", "onRawEvent", "root.layoutEvent", None,
        method="onRawEvent",
    ),
    IfCondition(
        "shell/Core/HyprlandState.qml", "Connections", "onRawEvent", "event.name", "false",
        method="onRawEvent", condition_string="activelayout",
    ),
)

BAR_QML = "shell/plugins/vgs.bar/Bar.qml"
BAR_ROW_TRANSITION = 'Transition { NumberAnimation { properties: "x"; duration: 0 } }'
BAR_MOTION_ROWS = tuple(
    edit
    for row in ("section", "center")
    for edit in (
        Binding(BAR_QML, "Item", "spacing", None, row),
        AddBinding(BAR_QML, "Item", "spacing", "Theme.bar.gap", "id", row),
        AddBinding(BAR_QML, "Item", "move", BAR_ROW_TRANSITION, "spacing", row),
        AddBinding(BAR_QML, "Item", "add", BAR_ROW_TRANSITION, "move", row),
        AddBinding(BAR_QML, "Item", "property bool smokeColdLayout", "false", "add", row),
        ObjectType(BAR_QML, "Item", "Row", row),
    )
)

SHARE_WINDOW = "shell/plugins/vgs.capture/Window.qml"
SHARE_PREVIEW_IN_BODY = (
    Binding(SHARE_WINDOW, "Column", "topPadding", "0", child_id="hint"),
    MoveChild(SHARE_WINDOW, "Column", None, "Column", None, "FocusScope",
              child_id="hint", destination_child_id="sources"),
    Binding(
        SHARE_WINDOW, "FocusScope", "bodyChrome",
        "pane.topPadding + pane.bottomPadding + pane.titleBlockHeight + Theme.stack.titleSpace"
        " + tabs.implicitHeight + hintRoom + 2 * Theme.stack.group + 2 * stickyGap + pane.footerHeight",
        "root",
    ),
)

OVERLAY_CAPTURE_RESET = ReturnedArrayElement(
    "shell/Core/HyprlandLayer.js", "overlayCaptureLines",
    '    local capture = hl.__vgs_overlay_capture or { directions = setmetatable({}, { __mode = "k" }) }',
    '"    hl.__vgs_overlay_capture = nil"', concat_literals=True, before=True,
)

TUI_INSTALL_OBSERVATION = (
    AddImport("shell/Core/TuiRunner.qml", "qs.Commons", "qs.Core"),
    RelativeImport("shell/Core/TuiRunner.qml", "Logic", "../PluginLogic.js"),
    AddBinding("shell/Core/TuiRunner.qml", "Scope", "smokeAnswer", '""', "id", "root",
               declaration="property string"),
    AddBinding("shell/Core/TuiRunner.qml", "Scope", "smokeMissing", "[]", "smokeAnswer", "root",
               declaration="property var"),
    AddMethod(
        "shell/Core/TuiRunner.qml", "Scope", "smokeRun",
        'smokeMissing = Notices.missingOf("acme.status");\nsmokeAnswer = runFor("acme.status", "setup");',
        "smokeMissing", "root",
    ),
)

SETTINGS_CHOICE_FIELD = "shell/Ui/controls/SettingField.qml"
SETTINGS_CHOICE_OBSERVATION = (
    AddBinding(SETTINGS_CHOICE_FIELD, "Column", "smokeApplied", "null", "choices", "root",
               declaration="property var"),
    AddBinding(SETTINGS_CHOICE_FIELD, "Column", "onApply", "v => smokeApplied = v", "smokeApplied", "root"),
    AddBinding(SETTINGS_CHOICE_FIELD, "Column", "smokeCount", "loader.item === null ? -1 : loader.item.count", "onApply", "root",
               declaration="readonly property int"),
    AddBinding(SETTINGS_CHOICE_FIELD, "Column", "smokeIndex", "loader.item === null ? -1 : loader.item.currentIndex", "smokeCount", "root",
               declaration="readonly property int"),
    AddMethod(SETTINGS_CHOICE_FIELD, "Column", "smokeChoose", "loader.item.choose(1);", "smokeIndex", "root"),
)

SETTINGS_PAGE = "shell/plugins/vgs.settings/PluginPage.qml"
SETTINGS_CONTROL_FIELD = "shell/plugins/vgs.settings/SettingField.qml"
SETTINGS_WINDOW = "shell/plugins/vgs.settings/Window.qml"
SETTINGS_CONTROL_IMPORT = (
    AddImport(SETTINGS_PAGE, "qs.Ui", ".", alias="Control"),
    ObjectType(SETTINGS_PAGE, "SettingField", "Control.SettingField", parent_id="settingEditor"),
    ObjectType(SETTINGS_PAGE, "SettingField", "Control.SettingField"),
)

DISPLAYS_PANE = "shell/plugins/vgs.displays/Pane.qml"
DISPLAYS_MODAL = "shell/Ui/overlay/ModalDialog.qml"
DISPLAYS_SHELL = Binding(DISPLAYS_PANE, "FocusScope", "shell", "parent.shell", "root")
DISPLAYS_ACCESS = (
    DISPLAYS_SHELL,
    Binding(DISPLAYS_PANE, "FocusScope", "focus", "false", "root"),
)
DISPLAYS_LAYOUT = (
    DISPLAYS_SHELL,
    Binding(DISPLAYS_PANE, "FocusScope", "vrrShown", "true", "root"),
    Binding(
        DISPLAYS_PANE, "FocusScope", "trialState",
        '({ phase: "holding", token: "", deadline: Math.floor(Date.now() / 1000) + 60, failure: "" })',
        "root",
    ),
    AddBinding(DISPLAYS_PANE, "FocusScope", "reader", "null", "id", "root", declaration="property var"),
    AddBinding(
        DISPLAYS_PANE, "FocusScope", "trialActionCalls", "0", "reader", "root", declaration="property int",
    ),
    PrependStatement(DISPLAYS_PANE, "FocusScope", "keepTrial", "trialActionCalls++;", "root"),
    PrependStatement(DISPLAYS_PANE, "FocusScope", "revertTrial", "trialActionCalls++;", "root"),
    AddMethod(DISPLAYS_PANE, "FocusScope", "closeBeforeLoad", 'open(""); close();', "trialActionCalls", "root"),
    AddMethod(DISPLAYS_PANE, "FocusScope", "hideCopyBody", "content.visible = false;", "trialActionCalls", "root"),
    AddBinding(
        DISPLAYS_PANE, "FocusScope", "vrrGrouped",
        "{\n"
        "    const previous = refreshRow.visible ? refreshRow : resolutionRow;\n"
        "    const list = previous.parent.parent;\n"
        "    if (!(list instanceof GroupList) || list.rowStyle !== 'settings' || vrrRow.parent !== previous.parent) return false;\n"
        "    const rows = Array.from(list.groups).filter(row => row.visible && row.width > 0 && row.height > 0);\n"
        "    const index = rows.indexOf(previous);\n"
        "    if (index < 0 || rows[index + 1] !== vrrRow) return false;\n"
        "    const line = list.hairlines[index];\n"
        "    return previous.mapToItem(list, 0, previous.height).y <= line\n"
        "        && line + Theme.divider.thickness <= vrrRow.mapToItem(list, 0, 0).y;\n"
        "}",
        "trialActionCalls", "root", declaration="readonly property bool",
    ),
    AddBinding(
        DISPLAYS_PANE, "FocusScope", "modalEvidence",
        '{\n'
        '    const surface = reader.modalSurface(trialDialog);\n'
        '    if (surface === null) return { loaded: false };\n'
        '    const card = reader.modalCard(trialDialog);\n'
        '    if (card === null) return { loaded: true, card: false };\n'
        '    const scrim = surface.contentItem.children.find(child => child.clicked !== undefined && child.color !== undefined);\n'
        '    const washed = scrim !== undefined && scrim.color.toString() === Theme.color.scrim.toString() && scrim.width === surface.contentItem.width && scrim.height === surface.contentItem.height;\n'
        '    const centerErrorX = card.x + card.width / 2 - surface.contentItem.width / 2;\n'
        '    const centerErrorY = card.y + card.height / 2 - surface.contentItem.height / 2;\n'
        '    // Qt rounds centered anchors to whole pixels on an odd-sized output.\n'
        '    return { loaded: true, card: card.width > 0 && card.height > 0, modal: card.modal,\n'
        '        centered: Math.abs(centerErrorX) <= 0.5 && Math.abs(centerErrorY) <= 0.5,\n'
        '        focused: card.activeFocus, screen: surface.screen.name,\n'
        '        scrim: washed, inputAll: surface.inputAll, scrimHovered: scrim !== undefined && scrim.children[0].containsMouse,\n'
        '        x: card.x, y: card.y, width: card.width, height: card.height,\n'
        '        surfaceWidth: surface.contentItem.width, surfaceHeight: surface.contentItem.height,\n'
        '        centerErrorX: centerErrorX, centerErrorY: centerErrorY };\n'
        '}',
        "vrrGrouped", "root", declaration="readonly property var",
    ),
)

SURFACES_POPUP = "shell/Hosts/SummonPopup.qml"
SURFACES_TRACKER = "shell/Commons/AnchorTracker.qml"

SUMMON_POPUP_HELD_METHODS = (
    AddMethod(
        SURFACES_POPUP, "PopupWindow", "holdHalfway",
        "requestDismiss(); flyoutMotion.stop(); motionProgress = 0.5;", "motionProgress", "popup",
    ),
    AddMethod(
        SURFACES_POPUP, "PopupWindow", "finishOpen",
        "setMotion(1, false);", "motionProgress", "popup",
    ),
)

OVERLAY_DISMISS = "shell/Ui/overlay/DismissScope.qml"
OVERLAY_SELECT = "shell/Ui/controls/Select.qml"
OVERLAY_POPOVER = "shell/Ui/overlay/Popover.qml"
OVERLAY_MENU = "shell/Ui/overlay/Menu.qml"
OVERLAY_DIALOG = "shell/Ui/feedback/Dialog.qml"

OVERLAY_SELECT_MARKS = AddBinding(
    OVERLAY_SELECT, "T.AbstractButton", "smokeMarks", "0", "emptyText", "root", declaration="property int",
)
OVERLAY_POPOVER_CAP = AddBinding(
    OVERLAY_POPOVER, "Item", "smokeCap", "pane.maximumHeight", "availableHeight", "root",
    declaration="readonly property real",
)
OVERLAY_WINDOW_SCREEN = (
    "const window = item === null || item === undefined ? null : item.Window.window;\n"
    "return window === null || window === undefined || window.screen === null || window.screen === undefined ? null : window.screen;"
)

SETTINGS_STEPS = "shell/plugins/vgs.settings/Steps.js"
SETTINGS_KEYS_ON_DETAILS = (
    ReturnStatement(SETTINGS_STEPS, None, "besideRows", 'rows.filter(function (row) { return row.kind !== "keys"; })'),
    ReturnStatement(
        SETTINGS_STEPS, None, "detailEntries",
        'status.filter(function (entry) { return entry.type === "presenceList" || entry.placement === "details"; })',
    ),
)


IDLE_REGISTRY = "shell/Core/IdleRegistry.qml"
SHORT_IDLE_REPORT = (
    Binding(IDLE_REGISTRY, "IdleMonitor", "timeout", "5", "sessionIdle"),
    Binding(IDLE_REGISTRY, "IdleMonitor", "timeout", "4", "inhibitedIdle"),
)

CLIPBOARD_PRIVACY_CONTROL = (
    PythonExpression("shell/plugins/vgs.clipboard/helper/clipboard.py", ("capture",),
                     'state != "data"', 'state not in ("data", "sensitive")'),
    PythonExpression("shell/plugins/vgs.clipboard/helper/clipboard.py", ("capture",),
                     "SECRET_TYPE in types", "False"),
)
IDLE_INHIBITOR = "bin/vgshell-idle-inhibit"

CAPTURE_WORKER = "shell/plugins/vgs.capture/helper/capture.py"
CAPTURE_WORKER_EDITS = {
    "smart": ("choose", 'rectangle_geometry(target), tuple(str(target[k]) for k in ("x", "y", "width", "height"))',
              "picked"),
    "all": ("screenshot", '["grim", "-g", f"{left},{top} {right - left}x{bottom - top}"]', '["grim", "-o", ""]'),
    "delay": ("screenshot", "not self.countdown(delay)", "False"),
    "cancel-delay": ("countdown", "self.cancelled(max(0, deadline - time.monotonic()))",
                     'self.read_control(max(0, deadline - time.monotonic())) == ""'),
    "cursor": ("deliver", 'args + (["-c"] if request.get("cursor", False) else [])', "args"),
    "shifted-crop": ("crop", '{"x": x, "y": y, "width": width, "height": height}',
                     '{"x": x + 40, "y": y, "width": width, "height": height}'),
    "live-grab": ("screenshot", "self.deliver(request, picked=picked)", 'self.deliver(request, ["grim", "-g", picked[0]])'),
    "no-crop-cursor": ("screenshot", 'self.selection(request=request, cursor=request.get("cursor", False))',
                       "self.selection(request=request, cursor=False)"),
    "copy-only": ("deliver", 'processing == "copy"', "False"),
    "save-only": ("deliver", 'processing != "save"', "True"),
    "timeout": ("run", "self.wait(child, timeout=timeout)", "self.wait(child)"),
    "output-match": ("record", 'next((r["name"] for r in request["outputs"] if '
                               '(r["x"], r["y"], r["width"], r["height"]) == (x, y, width, height)), None)',
                     "None"),
    "options": ("record", '["gpu-screen-recorder", "-w", target, *(["-region", region] if region else []), '
                          '*options, *audio, "-o", str(path)]',
                '["gpu-screen-recorder", "-w", target, *(["-region", region] if region else []), *audio, "-o", str(path)]'),
    "choices": ("devices", 'audio.append((label, "device:" + name))', "None"),
    "ocr-failures": ("text", "OCR_FAILURES", "()"),
    "missing-check": ("probe", '[code for code in dict.fromkeys(languages.split("+")) if code not in installed]', "[]"),
}

MUTATIONS = {
    **{f"capture-worker-{name}": PythonExpression(CAPTURE_WORKER, ("Capture", method), original, replacement)
       for name, (method, original, replacement) in CAPTURE_WORKER_EDITS.items()},
    "capture-worker-window": PythonExpression(CAPTURE_WORKER, ("Capture", "targets"),
                                              "windows", "outputs", assigned_to="boxes"),
    "capture-worker-display": PythonExpression(
        CAPTURE_WORKER, ("Capture", "targets"), "outputs",
        '[dict(r, x=r["x"] + 1, y=r["y"] + 1, width=r["width"] - 2, height=r["height"] - 2) for r in outputs]',
        assigned_to="boxes",
    ),
    "capture-worker-focus": PythonExpression(CAPTURE_WORKER, ("Capture", "selection"), 'emit("selection-ended")', "None", count=2),
    "capture-worker-one-shot": PythonExpression(CAPTURE_WORKER, ("CaptureNotice", "notification_signal"),
                                               'self.event("action", id=action)', '(self.event("action", id=action), self.close())'),
    "share-picker-no-remember": PythonExpression("bin/vgshell-share-picker", ("serialize_choice",),
                                                 '"r" if choice["remember"] else ""', '""'),
    "themes-dropless": AppendLoopStatement(
        "shell/plugins/vgs.themes/ThemesPanel.qml", "Item", "resultLines", "result.targets",
        "if (target.dropped !== undefined && target.dropped.length > 0) lines.splice(-target.dropped.length);",
        "root",
    ),
    "idle-inhibit-orphan": PythonExpression(
        IDLE_INHIBITOR, ("Answerer", "signal"), 'new == "" and name.startswith(":")', "False",
    ),
    "idle-inhibit-kept": PythonExpression(
        IDLE_INHIBITOR, ("Answerer", "call"), "self.cookies.get(cookie) == sender", "False",
    ),
    "idle-inhibit-replace": PythonExpression(
        IDLE_INHIBITOR, ("main",), 'wire.pack_body("su", [NAME, DO_NOT_QUEUE])',
        'wire.pack_body("su", [NAME, DO_NOT_QUEUE | 2])',
    ),
    "clipboard-control": (*CLIPBOARD_CONTROL, *CLIPBOARD_PRIVACY_CONTROL),
    "clipboard-control-watchless": (
        *CLIPBOARD_CONTROL,
        *CLIPBOARD_PRIVACY_CONTROL,
        Binding(
            "shell/plugins/vgs.clipboard/Service.qml", "SplitParser", "onRead", "line => {}",
            parent_id="watcher", bound_to="stdout",
        ),
    ),
    "clipboard-image-text-chord": FunctionBody(
        "shell/plugins/vgs.clipboard/ClipboardHistory.js", None, "chord",
        CLIPBOARD_CHORD.format(copy='"CTRL_SHIFT"', paste='"CTRL_SHIFT"',
                               entry='clipboardKind === "image" ? "CTRL" : "CTRL_SHIFT"'),
    ),
    "picked-screen-portal": Initializer(
        "shell/plugins/vgs.capture/ShareSession.qml", "Item", "choose", "handed", "false",
    ),
    "key-capture-no-enter": Initializer(
        "shell/Core/KeyCapture.qml", "Scope", "enter", "answer", '"ok"',
    ),
    "kp-commit": IfCondition(
        "shell/Core/KeyCapture.qml", "Scope", "finish", "reason",
        '(was === "entering" || was === "passthrough") && reason !== "compositor" && reason !== "timeout" && reason !== "commit"',
        "root",
    ),
    "kp-close": (
        IfCondition(
            "shell/Core/KeyCapture.qml", "Scope", "finish", "reason",
            '(was === "entering" || was === "passthrough") && (reason === "commit" || reason === "cancel")',
            "root",
        ),
        KEY_PASSTHROUGH_NO_WINDOW_CLOSE,
    ),
    "kp-escape": ReturnedArrayElement(
        "shell/Core/HyprlandLayer.js", "keyPassthroughLines", '        hl.bind("',
        r'"        hl.bind(\"" + p.cancel + "\", hl.dsp.exec_cmd(\"true\"), { description = \"" + p.description + "\" })"',
    ),
    "kp-timeout": ReturnedArrayElement(
        "shell/Core/HyprlandLayer.js", "keyPassthroughLines", "        passthrough.",
        r'"        local f = io.open(os.getenv(\"XDG_RUNTIME_DIR\") .. \"/key-passthrough-timeout-fired\", \"w\"); if f ~= nil then f:close() end"',
    ),
    "kp-reload": ReturnedArrayElement(
        "shell/Core/HyprlandLayer.js", "keyPassthroughLines", "    passthrough.",
    ),
    "kp-kill": KEY_PASSTHROUGH_NO_WINDOW_CLOSE,
    "rescan-current": Initializer(
        "shell/Core/Registry.qml", "Singleton", "rescan", "scan", "requirementsRevision",
    ),
    "bar-hide-configure": Initializer(
        "shell/plugins/vgs.bar/Service.qml", "Item", "hideUntilReveal", "reply", 'shell.configure.set("hidden", hidden)',
    ),
    "capture-settings-no-raise": Initializer(
        "shell/Core/Dispatch.js", None, "activationRequest", "raise",
        'usingLua ? "hl.dsp.no_op()" : "nop"', declaration="var",
    ),
    "displays-pane-layout": DISPLAYS_LAYOUT,
    "displays-pane-not-modal": (
        *DISPLAYS_LAYOUT,
        ObjectType(DISPLAYS_PANE, "ModalDialog", "ModalNotModal", "trialDialog"),
        AddBinding(DISPLAYS_MODAL, "Dialog", "modal", "false", "id", "card"),
    ),
    "displays-pane-not-centered": (
        *DISPLAYS_LAYOUT,
        ObjectType(DISPLAYS_PANE, "ModalDialog", "ModalNotCentered", "trialDialog"),
        AddBinding(DISPLAYS_MODAL, "Dialog", "anchors.left", "parent.left", "anchors.centerIn", "card"),
        AddBinding(DISPLAYS_MODAL, "Dialog", "anchors.top", "parent.top", "anchors.left", "card"),
        Binding(DISPLAYS_MODAL, "Dialog", "anchors.centerIn", None, "card"),
    ),
    "displays-pane-vrr-outside": (
        *DISPLAYS_LAYOUT,
        MoveChild(DISPLAYS_PANE, "FormRow", "vrrRow", "FocusScope", "root", "FirstView"),
    ),
    "displays-pane-no-scrim": (
        *DISPLAYS_LAYOUT,
        ObjectType(DISPLAYS_PANE, "ModalDialog", "ModalNoScrim", "trialDialog"),
        Binding(DISPLAYS_MODAL, "Scrim", "onClicked", None),
        ObjectType(DISPLAYS_MODAL, "Scrim", "Item"),
    ),
    "displays-pane-masked": (
        *DISPLAYS_LAYOUT,
        ObjectType(DISPLAYS_PANE, "ModalDialog", "ModalMasked", "trialDialog"),
        AddBinding(DISPLAYS_MODAL, "Hosts.OverlaySurface", "inputItems", "[card]", "inputAll"),
        Binding(DISPLAYS_MODAL, "Hosts.OverlaySurface", "inputAll", None),
    ),
    "displays-pane-access": DISPLAYS_ACCESS,
    "displays-pane-ready-drawn": (
        *DISPLAYS_ACCESS,
        CallArgument(
            DISPLAYS_PANE, "FocusScope", "accessRows", "Logic.accessNeeded", "true", "root", replace_call=True,
        ),
    ),
    "displays-pane-header-kept": (
        *DISPLAYS_ACCESS,
        Binding(DISPLAYS_PANE, "FirstView.Block", "visible", "true", child_id="accessColumn"),
    ),
    "dictation-controls": (
        AssignmentStatement(
            "shell/Core/DictationModel.js", None, "stepped", "s.elsewhere", "false", nested=True,
        ),
        CallStatement("shell/Core/DictationModel.js", None, "start", "setTimer", nested=True),
        CallStatement("shell/Core/DictationModel.js", None, "release", "end", nested=True),
        IfCondition("shell/Core/Capabilities.qml", "Singleton", "managerStep", "end", "false", "root"),
    ),
    "dictation-uncancelled": IfCondition(
        "shell/Core/DictationModel.js", None, "end", "child", "false",
    ),
    "unlatched-services": Binding("shell/Hosts/ServiceHost.qml", "PluginSlot", "listed", "true"),
    "unlatched-background": Binding("shell/Hosts/BackgroundHost.qml", "PluginSlot", "listed", "true"),
    "unlatched-host": Binding("shell/Hosts/SummonHost.qml", "Scope", "request", "held", "entry"),
    "kp-focus": Binding("shell/Ui/controls/ShortcutField.qml", "T.AbstractButton", "onActiveFocusChanged", "{}", "box"),
    "bar-visible-removed": (
        Binding("shell/Hosts/BarHost.qml", "PanelWindow", "visible", "PluginLogic.barShown(slot.instance)", "barWindow"),
        Binding("shell/Hosts/BarHost.qml", "Loader", "active",
                'Quickshell.screens.indexOf(host.screen) !== -1 && host.wantedKey !== "" && host.wantedKey !== host.brokenKey',
                "surface"),
        Binding("shell/Hosts/BarHost.qml", "Item", "screenPresent", None, "host"),
    ),
    "scratchpads-background": Binding("shell/plugins/vgs.scratchpads/Background.qml", "MouseArea", "enabled", "false"),
    "scratchpads-hooks": (
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "padLines",
            "            if visible ~= nil and current ~= pads.prefix .. name then hide(name, visible.monitor, false) end",
            '"            local _ = visible"', concat=True,
        ),
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "padLines",
            '    hl.on("monitor.layout_changed", refit)', concat=True,
        ),
    ),
    "scratchpads-gaps": ReturnedArrayElement(
        "shell/Core/HyprlandLayer.js", "padLines",
        "        hl.workspace_rule({ workspace = pads.prefix .. name, gaps_in = 0, "
        "gaps_out = { top = top, right = width - w - left, bottom = height - h - top, left = left } })",
        concat=True,
    ),
    "unsaved-host": (
        Binding("shell/plugins/vgs.settings/ListField.qml", "SettingField", "edits", "null"),
        Binding("shell/plugins/vgs.settings/PluginPage.qml", "EditSet", "onEditedChanged", "{}", "unsaved"),
        IfCondition(
            "shell/Hosts/SummonHost.qml", "Scope", "hide", "instance.holdsHide",
            'instance && typeof instance.holdsHide === "function" && false', "host",
        ),
        Binding(
            "shell/plugins/vgs.settings/ListField.qml", "EntryList", "rows",
            "items.map((item, index) => Object.assign(Steps.listItem(spec, item, choices[index] || {}), { key: JSON.stringify(item) }))", "root",
        ),
        Initializer(
            "shell/plugins/vgs.settings/Window.qml", "FocusScope", "answer", "left",
            'choice === "save" ? (detail.save(), true) : choice === "discard"',
        ),
        Binding(
            "shell/Ui/controls/ShortcutField.qml", "FocusScope", "typing", "entry.visible", "root",
        ),
        IfCondition(
            "shell/Core/Config.qml", "WatchedFile", "onLoaded", "r.state",
            'r.state === "loaded" && root.user === null', "userView", in_binding=True,
            condition_string="loaded", assignment_target="root.user",
        ),
    ),
    "settings-tui-install-observe": TUI_INSTALL_OBSERVATION,
    "settings-tui-install-chosen": (
        *TUI_INSTALL_OBSERVATION,
        IfBody("shell/Core/TuiRunner.qml", "Scope", "request", "launch.kind",
               "return Notices.chosen(id, Notices.missingOf(id));", "root", condition_string="install"),
    ),
    "settings-choice-observe": SETTINGS_CHOICE_OBSERVATION,
    "settings-choice-no-model": (
        *SETTINGS_CHOICE_OBSERVATION,
        Binding(SETTINGS_CHOICE_FIELD, "Select", "model", "dynamic ? [] : rows", parent_id="choice"),
    ),
    "settings-choice-applies-label": (
        *SETTINGS_CHOICE_OBSERVATION,
        CallArgument(SETTINGS_CHOICE_FIELD, "Select", "onActivated", "root.apply", "row.label", parent_id="choice"),
    ),
    "settings-tab-and-info-control": (
        *SETTINGS_CONTROL_IMPORT,
        CallArgument(SETTINGS_WINDOW, "FocusScope", "open", "show", None, "root",
                     in_function=True, argument_index=2, first_argument_reference="payload.plugin"),
        Binding(SETTINGS_CONTROL_FIELD, "Field", "onInfoPageActivated", None, "primary"),
    ),
    "settings-unsaved-control": (
        *SETTINGS_CONTROL_IMPORT,
        AddChild(
            SETTINGS_CONTROL_FIELD, "Column",
            "Connections {\n"
            "    target: root.Window.window\n"
            "    function onActiveFocusItemChanged() { if (root.edited) root.save(); }\n"
            "}",
            "root", before="Connections",
        ),
        Binding(SETTINGS_PAGE, "SaveBar", "dirty", "true", "saveBar"),
        Binding(SETTINGS_PAGE, "SaveBar", "onDiscard", "{}", "saveBar"),
        IfBody(SETTINGS_PAGE, "FocusScope", "Keys.onPressed", "event.key", "return;", "page",
               in_binding=True, whole_statement=True),
        IfBody(SETTINGS_WINDOW, "FocusScope", "leave", "detail.dirty", "then();\n        return true;", "root",
               whole_statement=True),
    ),
    "settings-clock-no-profiles": CallArgument(
        "shell/plugins/vgs.clock/Service.qml", "Item", "onShellChanged",
        "shell.status.handleRefresh", '() => console.info("vgs.clock: profiles read=off")',
        "root", argument_index=1,
    ),
    "settings-page-navigation": (
        AssignmentStatement(
            "shell/plugins/vgs.settings/PluginPage.qml", "FocusScope", "open", "tabs.currentIndex",
            "1", "page",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.settings/PluginPage.qml", "TabPages", "onCurrentIndexChanged",
            "layout.scrollArea.contentY", None, "tabs", in_binding=True, nested=True,
        ),
        Binding(
            "shell/plugins/vgs.settings/PluginPage.qml", "FocusScope", "Keys.forwardTo", None, "page",
        ),
        Initializer(
            "shell/plugins/vgs.settings/Window.qml", "FocusScope", "openPage", "reply", '"ok"',
        ),
    ),
    "settings-stale-required-entry": AddBinding(
        "shell/plugins/vgs.settings/PluginPage.qml", "StatusRow", "Component.onCompleted",
        "entry = beside.entry", "entry", parent_id="besideKeys",
    ),
    "share-preview-control": CallArgument(
        "shell/Core/ScreencopyPreview.qml", "ScreencopyView", "captureSource", "Hyprland.toplevels.values.find",
        'item => item.wayland && item.wayland.appId === "smoke.share-other"', "view",
    ),
    "share-sticky-control": SHARE_PREVIEW_IN_BODY,
    "share-area-height-control": (
        *SHARE_PREVIEW_IN_BODY,
        Binding(SHARE_WINDOW, "FocusScope", "implicitHeight", "Theme.size.panel.maxHeight", "root"),
        Binding(
            SHARE_WINDOW, "Rectangle", "height",
            "Math.min(Theme.size.panel.sm, width * 9 / 16,"
            " Math.max(Theme.size.control.lg, pane.bodyRoom - hint.implicitHeight - sources.height - Theme.stack.group * 2))",
            "imageBox",
        ),
        Binding(SHARE_WINDOW, "Grid", "columns", None, "areaControls"),
        Binding(SHARE_WINDOW, "Grid", "columnSpacing", None, "areaControls"),
        Binding(SHARE_WINDOW, "Grid", "rowSpacing", None, "areaControls"),
        AddBinding(SHARE_WINDOW, "Grid", "spacing", "Theme.stack.row", "visible", "areaControls"),
        ObjectType(SHARE_WINDOW, "Grid", "Column", "areaControls"),
        Binding(SHARE_WINDOW, "FormRow", "width", "areaControls.width", "areaField"),
    ),
    "share-toggle-control": (
        IfBody(
            "shell/plugins/vgs.capture/Service.qml", "Item", "invoke", "name",
            'return shell.surfaces.toggle("window", "{}");', "root", condition_string="toggle",
        ),
        CallStatement(
            "shell/plugins/vgs.capture/ShareSession.qml", "Item", "begin",
            "shell.surfaces.hide", object_id="root",
        ),
    ),
    "share-drag-control": IfCondition(
        "shell/plugins/vgs.capture/Window.qml", "MouseArea", "onPositionChanged", "pressed",
        "true || !pressed", parent_id="imageBox", in_binding=True,
    ),
    "share-tabs-width-control": Binding("shell/plugins/vgs.capture/Window.qml", "Tabs", "width",
                                        "Math.min(pane.contentWidth, Theme.control.maxWidth)", "tabs"),
    "share-no-replacement-cancel": IfCondition(
        "shell/plugins/vgs.capture/Window.qml", "FocusScope", "open", "request.id", "false", "root",
    ),
    "share-sources-room-control": Binding(
        "shell/plugins/vgs.capture/Window.qml", "FocusScope", "choicesHeight",
        "bodyChrome + screens.length * Theme.listItem.twoLineHeight + Theme.stack.group", "root",
    ),
    "ungated": Binding("shell/Hosts/ServiceHost.qml", "Scope", "ids", 'Registry.enabledOfKind("service")', "host"),
    "no-bar-held": IfBody(
        "shell/Core/ServiceGate.qml", "Singleton", "judge", "built.length",
        'console.info("smoke: service-gate-no-bar-held"); return;', "root",
    ),
    "bar-hidden": Binding("shell/Hosts/BarHost.qml", "PanelWindow", "visible", "false", "barWindow"),
    "no-deadline": (
        Binding("shell/Hosts/BarHost.qml", "PanelWindow", "visible", "false", "barWindow"),
        Binding("shell/Core/ServiceGate.qml", "Timer", "onTriggered", 'console.info("smoke: service-gate-deadline-fired")',
                "deadline"),
    ),
    "skip-running": (
        FunctionBody("shell/SmokeProduct.qml", "IpcHandler", "version", 'return "0.0.0";',
                     parent_id="root", method="version"),
        ShellStartGuard("bin/vgshell"),
    ),
    "inherited": ShellInheritedLaunch("bin/vgshell"),
    "startup-migrations": Binding(
        "shell/Core/Plugins.qml", "Timer", "interval",
        'root.migration !== null && root.migration.id === "acme.migrate-c-timeout" ? 1 : (1220 + 30) * 1000',
        "migrationDeadline",
    ),
    "startup-migrations-original": (
        CallStatement("shell/Core/Registry.qml", "Singleton", "applyScan", "Plugins.startMigrations", object_id="root"),
        RemoveChild("shell/Core/Notices.qml", "Connections", method="onBuiltServicesChanged",
                    binding_reference=("target", "Plugins")),
    ),
    "vpn-ui-controls": (
        IfCondition("shell/plugins/vgs.vpn/Service.qml", "Item", "importFile", "profiles.state", "false", "root"),
        CallArgument(
            "shell/plugins/vgs.vpn/VpnBody.qml", "FocusScope", "toggle", "act",
            'wanted ? "profile-down" : "profile-up"', "root", in_function=True, argument_index=0,
        ),
        CallArgument(
            "shell/plugins/vgs.vpn/VpnBody.qml", "FocusScope", "importFile", "shell.ipc.call",
            '"refresh"', "root", in_function=True, argument_index=0,
        ),
        Binding("shell/plugins/vgs.vpn/VpnBody.qml", "Dialog", "onRejected", "root.acceptRemove()", "confirm"),
        CallArgument(
            "shell/plugins/vgs.vpn/VpnBody.qml", "FocusScope", "editor", "shell.run.detached",
            '["nm-connection-editor", "--create"]', "root", in_function=True,
        ),
    ),
    "vpn-unconfirmed-remove": Binding(
        "shell/plugins/vgs.vpn/VpnBody.qml", "ProfileRow", "onRemoveRequested",
        'root.act("profile-remove", modelData.uuid, "")', "profileRow",
    ),
    "vpn-no-autoconnect": IfBody(
        "shell/plugins/vgs.vpn/VpnLogic.js", None, "autoconnectArgv", "row.type",
        "return null;", whole_statement=True,
    ),
    "vpn-status-order": CallArgument(
        "shell/plugins/vgs.vpn/Service.qml", "Process", "onRunningChanged", "console.warn",
        '"vpn-control: operation=kill-switch-status completion=" + next.state + " code=" + code', "killReader",
    ),
    "vpn-password-argv": (
        PrependStatement(
            "shell/plugins/vgs.vpn/VpnLogic.js", None, "submitConnect",
            "submitConnect.smokeArgvPassword = String(password);",
        ),
        CallArgument(
            "shell/plugins/vgs.vpn/Service.qml", "Item", "connectWithPassword", "startAction",
            "plan.argv.concat(Logic.submitConnect.smokeArgvPassword)", "root", in_function=True, argument_index=2,
        ),
    ),
    "turned-off-on-destroy": CallStatement(
        "shell/Core/Plugins.qml", "Singleton", "destroyBuilt", "row.lifetime.drain",
        'if (typeof instance.turnedOff === "function") instance.turnedOff();', "root",
    ),
    "focus-keyboard-open": (
        Binding("shell/Ui/layout/Pane.qml", "Item", "headerBodyGap", "gap", "root"),
        Initializer("shell/Ui/overlay/ModalDialog.qml", "Item", "syncPresentation", "release", "null"),
        FunctionBody(
            "shell/Ui/foundation/KeyNavLogic.js", None, "focusInitial",
            'target.forceActiveFocus(Qt.OtherFocusReason);\n'
            '    const focused = window === null || window === undefined ? null : window.activeFocusItem;\n'
            '    let owner = target;\n'
            '    if (contains(target, focused)) {\n'
            '        owner = focused;\n'
            '        while (owner !== target && !("focusReason" in owner)) owner = owner.parent;\n'
            '    }\n'
            '    if ("focusReason" in owner) owner.focusReason = Qt.TabFocusReason;',
        ),
        Binding("shell/Ui/overlay/ModalDialog.qml", "Dialog", "anchors.centerIn", None, "card"),
        AddBinding("shell/Ui/overlay/ModalDialog.qml", "Dialog", "anchors.top", "parent.top", "id", "card"),
        AddBinding("shell/Ui/overlay/ModalDialog.qml", "Dialog", "anchors.left", "parent.left", "anchors.top", "card"),
    ),
    "page-reference-control": Binding("shell/Ui/controls/FormRow.qml", "LinkText", "onPageActivated",
                                      "(page, tab) => {}", "message"),
    "system-pane-height": Binding("shell/Hosts/PaneHost.qml", "Item", "implicitHeight", "0", "mounted"),
    "system-pane-footer": Binding("shell/Hosts/PaneHost.qml", "Item", "footer", "null", "mounted"),
    "system-stale-pane": (
        Binding("shell/plugins/vgs.system/Window.qml", "FocusScope", "panes", None, "root"),
        AddBinding("shell/plugins/vgs.system/Window.qml", "FocusScope", "property var panes", "[]", "shell", "root"),
        AddBinding(
            "shell/plugins/vgs.system/Window.qml", "FocusScope", "onShellChanged",
            "if (shell !== null && panes.length === 0) panes = shell.panes.list", "panes", "root",
        ),
    ),
    "system-blank-pane": Binding(
        "shell/plugins/vgs.system/Window.qml", "FocusScope", "onPanesChanged",
        '{\n'
        '        if (!opened || (paneId !== "" && rowOf(paneId) !== null)) return;\n'
        '        const left = paneName;\n'
        '        paneId = "";\n'
        '        paneName = "";\n'
        '        paneDisposer = null;\n'
        '        const reply = "ok";\n'
        '        if (left !== "" && reply === "ok") notice = left + " is no longer enabled.";\n'
        '    }', "root",
    ),
    "launcher-unwatched-menu": Binding(
        "shell/plugins/vgs.launcher/Launcher.qml", "WatchedFile", "onChanged", "{}",
    ),
    "launcher-ungated-menu": Binding(
        "shell/plugins/vgs.launcher/Launcher.qml", "Item", "menusReady", "true", "root",
    ),
    "launcher-no-menu-directory": Binding(
        "shell/plugins/vgs.launcher/Launcher.qml", "Process", "command", '["true"]', "userDirProc",
    ),
    "launcher-unresolved-tui": Binding(
        "shell/plugins/vgs.launcher/Launcher.qml", "Item", "onTuiEntriesChanged", "{}", "root",
    ),
    "launcher-row-image-action": (
        Binding("shell/plugins/vgs.launcher/LauncherRow.qml", "Item", "imageShown", "imageIcon", "row"),
        Binding(
            "shell/plugins/vgs.launcher/LauncherRow.qml", "Loader", "visible",
            "row.hasCursor && row.isFile", "openWith",
        ),
    ),
    "lock-stand-in-check": (
        Binding(
            "shell/plugins/vgs.lock/Service.qml", "Item", "onShellChanged",
            '{\n'
            '        if (shell === null) return;\n'
            '        if (registeredWith === null) {\n'
            '            registeredWith = shell;\n'
            '            shell.shortcut.register("lock", "Lock the screen", () => root.lock("manual"));\n'
            '            shell.ipc.handle("lock", () => {\n'
            '                const reply = root.lock("manual");\n'
            '                root.submit("stand-in");\n'
            '                root.checking = true;\n'
            '                return reply;\n'
            '            });\n'
            '            shell.ipc.handle("status", () => root.statusJson());\n'
            '            shell.ipc.handle("delegate-unlock", arg => root.delegateAccess(arg, false));\n'
            '            shell.ipc.handle("delegate-renew", arg => root.delegateAccess(arg, true));\n'
            '        }\n'
            '        if (seenEnds < 0) seenEnds = shell.lock.compositorEnds;\n'
            '        if (shell.lock.locked && !shell.lock.hasContent) lock("restore");\n'
            '        watchIdle();\n'
            '        publishLock();\n'
            '        publishSleep();\n'
            '        publishDelegate();\n'
            '        strandedCheck();\n'
            '    }', "root",
        ),
        FunctionBody(
            "shell/plugins/vgs.lock/Service.qml", "Item", "submit",
            'if (!locked || checking || password.length === 0) return;\n'
            '        root.password = "";\n'
            '        answer = password;\n'
            '        pamError = "";\n'
            '        failure = "";\n'
            '        checking = true;\n'
            '        checks += 1;\n'
            '        console.info("lock: check=started");\n'
            '        fail();', "root",
        ),
    ),
    "lock-no-stranded-takeover": Binding(
        "shell/plugins/vgs.lock/Service.qml", "Process", "onExited",
        'code => {\n'
        '            const state = code === 0 ? SessionLockState.read(strandedOut.text) : "unknown";\n'
        '            if (state === "unknown" && root.strandedTries > 0) {\n'
        '                root.strandedTries -= 1;\n'
        '                strandedRetry.restart();\n'
        '                return;\n'
        '            }\n'
        '            root.strandedDone = true;\n'
        '            if (state === "locked" && !root.locked) {\n'
        '                console.info("lock: session=stranded; locking it again");\n'
        '            }\n'
        '        }', "strandedProc",
    ),
    "idle-inhibit-unpaused": Binding(
        "shell/Core/IdleRegistry.qml", "IdleMonitor", "enabled", "true", parent_id="monitorComponent",
    ),
    "idle-inhibit-unreported": (
        *SHORT_IDLE_REPORT,
        Binding(IDLE_REGISTRY, "IdleMonitor", "onIsIdleChanged", "{}", "sessionIdle"),
    ),
    "idle-inhibit-unseeded": Binding(
        "shell/Core/IdleRegistry.qml", "IdleMonitor", "Component.onCompleted", "{}", "sessionIdle",
    ),
    "idle-inhibit-uninhibited": Binding(
        "shell/Core/IdleRegistry.qml", "Scope", "onIdleLockWantedChanged", "{}", "root",
    ),
    "idle-inhibit-pause-only": (
        *SHORT_IDLE_REPORT,
        Binding(IDLE_REGISTRY, "Scope", "idleLockWanted", "paused", "root"),
    ),
    "open-split-control": AddBinding(
        "shell/plugins/vgs.system/Window.qml", "FocusScope", "onShellChanged",
        "{ const end = Date.now() + 300; while (Date.now() < end) {} }", "shell", "root",
    ),
    "open-split-eager": IfCondition(
        "shell/Ui/layout/FirstView.qml", "Column", "fill", "above", "false", "root",
    ),
    "remote-desktop-no-server-check": IfCondition(
        "shell/plugins/vgs.remote-desktop/Service.qml", "Item", "checked", "completion", "false", "root",
    ),
    "remote-desktop-no-journal-prefix": FunctionBody(
        "shell/plugins/vgs.remote-desktop/Remote.js", None, "argv",
        'if (!HOST.test(profile.host)) return { field: "host" };\n'
        '    if (profile.screen === "one" && !OUTPUT.test(profile.output)) return { field: "output" };\n'
        '    const screen = profile.screen === "one" ? ["--output", profile.output] : FLAGS.screen[profile.screen];\n'
        '    const server = FLAGS.picture[profile.picture].concat(FLAGS.capture[profile.capture],\n'
        '        profile.bitrate > 0 ? ["--bitrate", String(Math.round(profile.bitrate * 1000000))] : []);\n'
        '    return { argv: ["env", "RUST_LOG=error,gliff=info", "gliff", "--release-hotkey", profile.releaseKey]\n'
        '        .concat(profile.clipboard ? [] : ["--no-clipboard"], FLAGS.video[profile.video], screen,\n'
        '            ["--server-bin", ["env", "RUST_LOG=error,gliff_server=info", "gliff-server"].concat(server).join(" ")], ["--", profile.host]) };',
    ),
    "remote-desktop-no-poll": Binding(
        "shell/plugins/vgs.remote-desktop/Service.qml", "Timer", "running", "false", object_name="remote-desktop-poll",
    ),
    "bar-client-drags": Binding("shell/Hosts/NoticeHost.qml", "Loader", "active", "false", "loader"),
    "bar-early-release": (
        Binding("shell/Hosts/NoticeHost.qml", "Loader", "active", "false", "loader"),
        IfBody(
            "shell/Core/Plugins.qml", "Singleton", "dragEnd", "barPressGrab", "endPressGrab();", "root",
            whole_statement=True,
        ),
    ),
    "bar-motion-control": (
        Binding(BAR_QML, "Item", "height", "smokeColdLayout ? 0 : zone.height", "section"),
        Binding(BAR_QML, "Item", "bottom", None, "center", group="anchors"),
        AddBinding(BAR_QML, "Item", "height", "smokeColdLayout ? 0 : parent.height", "spacing", "center"),
        *BAR_MOTION_ROWS,
        AssignmentStatement(
            "shell/Core/Plugins.qml", "Singleton", "positionBar", "container.implicitWidth", None,
            "root", nested=True, target_replacement="container.width",
        ),
        AppendLoopStatement(
            "shell/Core/Plugins.qml", "Singleton", "positionBar", "ConfigLogic.SECTIONS",
            "const padding = container.leftPadding;\n"
            "container.smokeColdLayout = true;\n"
            "container.leftPadding = padding + 1;\n"
            "container.forceLayout();\n"
            "container.smokeColdLayout = false;\n"
            "container.leftPadding = padding;\n"
            "container.forceLayout();",
            "root",
        ),
    ),
    "zone-clip": Binding("shell/plugins/vgs.bar/Bar.qml", "Item", "clip", "false", "zone"),
    "zone-buttons": Binding("shell/plugins/vgs.bar/Bar.qml", "Item", "moreAfter", "clipped", "zone"),
    "bar-participation-window": Binding("shell/Hosts/BarHost.qml", "PanelWindow", "visible", "true", "barWindow"),
    "zone-empty": FunctionBody(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "overWidget",
        "return [leftSection, centerSection, rightSection].some(section =>\n"
        "            section.children.some(item =>\n"
        "                item.visible && item.width > 0 && item.contains(item.mapFromItem(bar, x, y))));",
        "bar",
    ),
    "zone-backdrop": AddBinding(
        "shell/plugins/vgs.bar/Bar.qml", "MouseArea", "enabled", "false", "acceptedButtons", parent_id="scroller",
    ),
    "zone-steps": FunctionBody(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "step",
        "const items = widgets();\n"
        "            if (direction > 0) {\n"
        "                const end = before + width - (moreAfter ? inset : 0);\n"
        "                const next = items.find(item => item.x + item.width > end + 0.5);\n"
        "                scrollTo(next === undefined ? travel : next.x + next.width - width + inset);\n"
        "            } else {\n"
        "                scrollTo(before - Theme.bar.gap);\n"
        "            }",
        "zone",
    ),
    "zone-wheel": Binding("shell/plugins/vgs.bar/Bar.qml", "MouseArea", "enabled", "false", parent_id="zone"),
    "zone-button-wheel": Binding(
        "shell/plugins/vgs.bar/Bar.qml", "MouseArea", "onWheel", None, parent_id="scroller",
    ),
    "zone-focus": Binding("shell/plugins/vgs.bar/Bar.qml", "Item", "onFocusItemChanged", "{ return; }", "zone"),
    "zone-drop": Initializer(
        "shell/Core/Plugins.qml", "Singleton", "barDragSectionGeometry", "x",
        "restX(placed.slice(0, placed.indexOf(entry.widget)), container.spacing)", nested=True,
    ),
    "zone-view": IfCondition(
        "shell/Core/PluginLogic.js", None, "barDropTarget", "view.x", "isPlainObject(view) && view.width > 0 && false",
    ),
    "bar-participation-hidden": FunctionBody(
        "shell/Core/Plugins.qml", "Singleton", "barItemParticipates",
        "return item.width > 0 && item.height > 0;", "root",
    ),
    "bar-participation-zero-width": FunctionBody(
        "shell/Core/Plugins.qml", "Singleton", "barItemParticipates",
        "return item.visible && item.height > 0;", "root",
    ),
    "bar-participation-zero-height": FunctionBody(
        "shell/Core/Plugins.qml", "Singleton", "barItemParticipates",
        "return item.visible && item.width > 0;", "root",
    ),
    # The centre follows its implicit width until Hide gives it an explicit width.
    "bar-participation-restore": AddBinding(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "onShownChanged", "if (!shown) center.width = 0", "shown", "bar",
    ),
    "bar-spacer-control": FunctionBody(
        "shell/Core/Plugins.qml", "Singleton", "barBuiltinNames", "return row.instance.builtinNames;", "root",
    ),
    "bar-separator-control": (
        Binding("shell/plugins/vgs.bar/Builtin.qml", "Rectangle", "anchors.verticalCenter", None),
        AddBinding("shell/plugins/vgs.bar/Builtin.qml", "Rectangle", "y", "0", "x"),
        Binding("shell/plugins/vgs.bar/Builtin.qml", "Rectangle", "color", "Commons.Theme.color.borderControl"),
    ),
    "bar-notice-on-demand": Binding(
        "shell/Hosts/NoticeHost.qml", "OverlaySurface", "WlrLayershell.keyboardFocus",
        "WlrKeyboardFocus.OnDemand", "win",
    ),
    "calendar-unmarked": (
        Binding("shell/plugins/vgs.clock/Calendar.qml", "Button", "variant", '"ghost"', "cell"),
        Binding(
            "shell/plugins/vgs.clock/Widget.qml", "BarWidget", "format",
            '(false ? String(setting("clockFormat", "")) : "ddd d MMM  HH:mm")', "root",
        ),
    ),
    "calendar-first": Binding("shell/plugins/vgs.clock/Calendar.qml", "Item", "todayDay", "1", "root"),
    "calendar-first-unguarded": (
        Binding("shell/plugins/vgs.clock/Calendar.qml", "Item", "todayDay", "1", "root"),
        Binding(
            "shell/plugins/vgs.clock/Calendar.qml", "Button", "today",
            "year === root.todayYear && month === root.todayMonth && day === root.todayDay", "cell",
        ),
    ),
    "calendar-left": Binding(
        "shell/plugins/vgs.clock/Calendar.qml", "Label", "x", "-cell.leftPadding - ink.tightBoundingRect.x", "number",
    ),
    "calendar-top": Binding("shell/plugins/vgs.clock/Calendar.qml", "Label", "y", "0", "number"),
# owners lack the existing QML selectors.
    "placement-motion-control": Binding(
        "shell/Ui/BarWidget.qml", "Behavior", "enabled",
        "false && !root.frameDragging && root.bar !== null"
        " && root.bar.children.some(item => item.frameDragging === true)",
        parent_id="root", on_property="x",
    ),
    "placement-edge-control": Binding(
        "shell/Core/Plugins.qml", "Timer", "running",
        "false && root.barDrag !== null && root.barDrag.edge !== 0",
        parent_id="root", has_binding="running",
    ),
    "placement-reduced-motion-control": Binding(
        "shell/Ui/BarWidget.qml", "NumberAnimation", "duration",
        "Theme.motion.duration.normal === 0 ? 600 : Theme.motion.duration.normal",
    ),
    "placement-edge-slide-control": Initializer(
        "shell/Core/Plugins.qml", "Singleton", "barDragSectionGeometry", "sectionPoint", "drawn",
    ),
    "placement-edge-right-control": Binding(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "scroll", "Math.min(held, travel)", "zone",
    ),
    "placement-tip-room-control": (
        Binding("shell/Ui/BarWidget.qml", "Item", "onFrameDraggingChanged", "shareDrag(false)", "root"),
        Binding("shell/plugins/vgs.bar/Bar.qml", "Item", "dragging", "false", "bar"),
    ),
    "add-widget-writes": Initializer(
        "shell/plugins/vgs.bar/AddWidget.qml", "FocusScope", "addWidget", "reply",
        'shell.manager.setPlaced(id, true);\n        if (Reply.isOk(reply)) return shell.manager.moveWidget(id, "left", 0)',
    ),
    "add-widget-inventory": Binding(
        "shell/plugins/vgs.bar/AddWidget.qml", "FocusScope", "widgets",
        'plugins.filter(plugin => false && plugin.kinds.indexOf("bar-widget") !== -1)', "root",
    ),
    "bt-popup-release": FunctionBody(
        "shell/Core/Compositor.qml", "Singleton", "activationLive",
        "return epoch === activationEpoch && activationWindow !== null && activationWindow.visible;", "root",
    ),
    "bt-cadence": (
        Binding("shell/plugins/vgs.bluetooth/DeviceSections.qml", "Timer", "interval", "1", parent_id="root"),
        IfCondition(
            "shell/plugins/vgs.bluetooth/DeviceSections.qml", "Column", "refresh", "Logic.DEVICE_REFRESH_MS",
            "!mineOnly && now - root.lastPublication < 1", "root",
        ),
    ),
    "bt-order": ReturnStatement(
        "shell/plugins/vgs.bluetooth/BluetoothLogic.js", None, "deviceRows",
        "if (oldRows.length > 0) held.reverse();", before=True,
    ),
    "bt-pairing-lease": (
        ReturnStatement(
            "shell/plugins/vgs.bluetooth/BluetoothLogic.js", None, "discoveryTick",
            '{ state: state, effects: wanted ? effects : [] }',
        ),
        SwitchCaseStatement(
            "shell/plugins/vgs.bluetooth/Pairing.qml", "Item", "run", "effect", "pair",
            "if (target !== null) {}", "root", first_if=True,
        ),
        Binding("shell/plugins/vgs.bluetooth/PairLine.qml", "Item", "visible", 'line.text !== ""', "root"),
    ),
    "overlays-select-no-catch": (
        AddSignal(OVERLAY_DISMISS, "FocusScope", "smokePressed", "focus", "scope"),
        Binding(
            OVERLAY_DISMISS, "MouseArea", "onPressed", "{ scope.smokePressed(); }", parent_id="catcherComponent",
        ),
        OVERLAY_SELECT_MARKS,
        AddBinding(OVERLAY_SELECT, "DismissScope", "onSmokePressed", "root.smokeMarks += 1", "anchor", parent_id="list"),
        ObjectType(OVERLAY_SELECT, "DismissScope", "DismissScopeNoCatch", parent_id="list"),
    ),
    "overlays-select-no-escape": (
        AddSignal(OVERLAY_DISMISS, "FocusScope", "smokeEscaped", "focus", "scope"),
        Binding(
            OVERLAY_DISMISS, "FocusScope", "Keys.onEscapePressed", "{ scope.smokeEscaped(); }", "scope",
        ),
        OVERLAY_SELECT_MARKS,
        AddBinding(OVERLAY_SELECT, "DismissScope", "onSmokeEscaped", "root.smokeMarks += 1", "anchor", parent_id="list"),
        ObjectType(OVERLAY_SELECT, "DismissScope", "DismissScopeNoEscape", parent_id="list"),
    ),
    # Neither the xdg_popup grab nor the bars' shared one.
    "overlays-popover-no-grab": (
        Binding(OVERLAY_POPOVER, "PopupWindow", "grabFocus", "false", "window"),
        Binding(OVERLAY_POPOVER, "PopupWindow", "sharesGrab", "false", "window"),
    ),
    "overlays-menu-no-grab": (
        Binding(OVERLAY_MENU, "PopupWindow", "grabFocus", "false", "window"),
        Binding(OVERLAY_MENU, "PopupWindow", "sharesGrab", "false", "window"),
    ),
    "overlays-select-no-grab": (
        Binding(OVERLAY_SELECT, "PopupWindow", "grabFocus", "false", "list"),
        Binding(OVERLAY_SELECT, "PopupWindow", "sharesGrab", "false", "list"),
    ),
    "overlays-popover-cap": OVERLAY_POPOVER_CAP,
    "overlays-popover-old-output": (
        OVERLAY_POPOVER_CAP,
        AddMethod(OVERLAY_POPOVER, "Item", "windowScreen", OVERLAY_WINDOW_SCREEN, "availableHeight", "root", parameters="item"),
        CallArgument(
            OVERLAY_POPOVER, "Item", "screenHeight", "OverlayState.outputOf", "root.windowScreen(anchorItem)", "root",
            in_function=True, first_argument_reference="anchorItem", replace_call=True,
        ),
    ),
    "overlays-dialog-old-output": (
        RelativeImport(OVERLAY_DIALOG, "KeyNavLogic", "../../foundation/KeyNavLogic.js"),
        AddMethod(OVERLAY_DIALOG, "FocusScope", "windowScreen", OVERLAY_WINDOW_SCREEN, "availableHeight", "root", parameters="item"),
        CallArgument(
            OVERLAY_DIALOG, "FocusScope", "screenHeight", "OverlayState.outputOf", "root.windowScreen(root)", "root",
            in_function=True, first_argument_reference="root", replace_call=True,
        ),
    ),
    "overlay-capture-no-open": (
        OVERLAY_CAPTURE_RESET,
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "overlayCaptureLines",
            "            hl.dispatch(hl.dsp.submap(capture.submap))",
            '"            -- no capture submap dispatch"', concat_literals=True,
        ),
    ),
    "overlay-capture-no-close": (
        OVERLAY_CAPTURE_RESET,
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "overlayCaptureLines",
            "            vgs_overlay_capture_update(layer)",
            '"            local _ = layer"', concat_literals=True,
        ),
    ),
    "overlay-capture-reset-on-close": (
        OVERLAY_CAPTURE_RESET,
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "overlayCaptureLines",
            "            vgs_overlay_capture_update(layer)",
            r'"            hl.dispatch(hl.dsp.submap(\"reset\"))"', concat_literals=True,
        ),
    ),
    "overlay-capture-no-bind": (
        OVERLAY_CAPTURE_RESET,
        ReturnedArrayElement(
            "shell/Core/HyprlandLayer.js", "overlayCaptureLines",
            "                local direction = capture.directions[dispatcher]",
            '"                local direction = nil -- no learning wrapper"', concat_literals=True,
        ),
    ),
    "overlay-capture-on-demand": (
        OVERLAY_CAPTURE_RESET,
        Binding(
            "shell/Hosts/SummonLayer.qml", "PanelWindow", "WlrLayershell.keyboardFocus",
            "exclusiveKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.OnDemand", "win",
        ),
    ),
    "theme-browser-wallpaper-typing": SwitchCaseStatement(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Item", "Keys.onPressed", "action", "",
        "return;", "keyboard", in_binding=True,
    ),
    "bt-scroll": IfCondition(
        "shell/plugins/vgs.bluetooth/DeviceSections.qml", "Column", "refresh", "view", "false", "root",
    ),
    "bt-closed": Binding(
        "shell/plugins/vgs.bluetooth/DeviceSections.qml", "Timer", "running",
        "root.visible && root.powerOn", parent_id="root",
    ),
    "bt-opening": FunctionBody(
        "shell/plugins/vgs.bluetooth/DeviceSections.qml", "Column", "refreshLifecycle",
        "root.refresh(true);\n        root.refresh(true);", "root",
    ),
    "bt-no-adapter": Binding(
        "shell/plugins/vgs.bluetooth/Service.qml", "Item", "adapters", "[]", "root",
    ),
    "bt-stale-step": (
        Binding("shell/plugins/vgs.bluetooth/Service.qml", "Item", "adapters", "[]", "root"),
        Binding("shell/plugins/vgs.bluetooth/Service.qml", "Item", "onStepEntryChanged", None, "root"),
    ),
    "picked-screen-claim": IfCondition(
        "shell/plugins/vgs.capture/Service.qml", "Item", "handOff", "job.shareId",
        'job === null || phase !== "capturing" || job.outputNames.indexOf(output) < 0', "root",
    ),
    "status-live-values": FunctionBody(
        "shell/Core/PluginStatus.qml", "Singleton", "valuesOf",
        "const record = recordOf(id);\n        return record === null ? empty : record.values;", "root",
    ),
    "status-kept-disabled": FunctionBody(
        "shell/Core/PluginStatus.qml", "Singleton", "prune",
        "drop(Object.keys(holders).filter(id => !Logic.hasOwn(Registry.manifests, id)));", "root",
    ),
    "status-listing-reads": CallArgument(
        "shell/Core/Registry.qml", "Singleton", "managerListing", "Logic.deliveredSettings",
        "(PluginStatus.valuesOf(id), m)", "root", argument_index=1,
    ),
    "status-repeated-write": IfCondition(
        "shell/Core/PluginStatus.qml", "Singleton", "set", "current",
        "false && current !== null && !result.changed",
        "root",
    ),
    "notice-order-late": (
        IfCondition(
            "shell/Hosts/NoticeHost.qml", "Scope", "activateReference", "loader.item",
            "false", "host",
        ),
        AssignmentStatement(
            "shell/Hosts/NoticeHost.qml", "Scope", "activateReference", "reference",
            "null", "host",
        ),
    ),
    "notice-reference-retained": Initializer(
        "shell/Hosts/NoticeHost.qml", "Scope", "activateReference", "done",
        'answer => {\n'
        '            continuation.opening = false;\n'
        '            if (answer !== "ok") {\n'
        '                if (host.reference === continuation) host.reference = null;\n'
        '                console.warn("notices: reference " + answer);\n'
        '            }\n'
        '            else if (Notices.shownId === id && referenceLive(continuation)) host.reference = null;\n'
        '            else if (host.reference === continuation) host.reference = null;\n'
        '        }',
    ),
    # The smoke entry imports the shipped root under this copied file name.
    "no-recover": Binding(
        "shell/SmokeProduct.qml", "ShellRoot", "Component.onCompleted",
        '{\n'
        '        console.info("shell: version=" + (startedVersion || "unavailable"));\n'
        '        if (!guarded) console.error("shell: refusing to draw; start it with `vgshell run`, VGSHELL_RUNNER_PID=" + JSON.stringify(Quickshell.env("VGSHELL_RUNNER_PID")) + " pid=" + Quickshell.processId);\n'
        '    }', "root",
    ),
    "keyboard-source-unset": (
        Binding("shell/plugins/vgs.keyboard/KeyboardControls.qml", "ValueSourceRow", "onUseHyprlandValue", "{}",
                parent_id="root"),
        Binding("shell/plugins/vgs.keyboard/KeyboardControls.qml", "KeyboardRow", "visible", "true", "variantSource"),
    ),
    "keyboard-variant-focus": IfCondition(
        "shell/plugins/vgs.keyboard/KeyboardControls.qml", "Column", "useHyprlandValue", "key", "false", "root",
    ),
    "keyboard-absent-menu-action": Binding(
        "shell/plugins/vgs.keyboard/Widget.qml", "BarWidget", "frameActions",
        '[\n'
        '        { label: "Keyboard Settings", icon: "settings", action: () => shell.surfaces.summon("pane", "{}") }\n'
        '    ]', "widget",
    ),
    "keyboard-direct-hyprctl": (
        AddImport("shell/plugins/vgs.keyboard/Widget.qml", "QtQuick", "Quickshell"),
        Initializer("shell/plugins/vgs.keyboard/Widget.qml", "BarWidget", "switchNext", "reply",
                    '(Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]), "ok")'),
    ),
    "keyboard-no-layout-event": KEYBOARD_COMPLETION_WITHOUT_EVENT,
    "keyboard-no-completion": (
        *KEYBOARD_COMPLETION_WITHOUT_EVENT,
        IfCondition("shell/Core/Compositor.qml", "Singleton", "switchLayout", "answer", "false", "root"),
    ),
    "jarvis-session-twice": Initializer(
        "shell/plugins/vgs.jarvis/backend/session-control.js", None, "main.launch", "started",
        "await run(at, words).then(async first => { await run(at, words); return first; })",
    ),
    "jarvis-session-unnamed": Initializer(
        "shell/plugins/vgs.jarvis/backend/session-control.js", None, "main", "answer", "[]",
        call_array=("Object.fromEntries", ("model", "since")),
    ),
    "jarvis-session-follows": IfBody(
        "shell/plugins/vgs.jarvis/SessionStart.qml", "Item", "answered", "answer.unapplied",
        "{ unapplied = answer.unapplied; sessionHome = current.home; }", "root",
    ),
    "mouse-direct-transport": (
        AddImport("shell/plugins/vgs.mouse/MouseControls.qml", "QtQuick", "Quickshell"),
        FunctionBody(
            "shell/plugins/vgs.mouse/MouseControls.qml", "Column", "setValue",
            'if (key === "sensitivity") {\n'
            '            Quickshell.execDetached(["hyprctl", "eval", "hl.config({ input = { sensitivity = " + value + " } })"]);\n'
            '            return "ok";\n'
            '        }\n'
            '        const reply = shell.configure.set(key, value);\n'
            '        problem = reply === "ok" ? "" : "VGS could not save this setting.";\n'
            '        if (reply !== "ok") console.warn("mouse: configure " + reply);\n'
            '        return reply;', "root",
        ),
        Binding(
            "shell/plugins/vgs.mouse/Pane.qml", "ScrollArea", "height",
            "Math.min(implicitHeight, Theme.size.panel.md)",
        ),
    ),
    "keyhints-unfiltered": (
        CallArgument("shell/plugins/vgs.keyhints/Window.qml", "FocusScope", "groups", "plugins.filter", "p => true", "root"),
        Binding("shell/plugins/vgs.keyhints/Window.qml", "Section", "rowSpacing", "Theme.stack.row", "group"),
        Binding("shell/Ui/controls/BindField.qml", "ShortcutField", "pluginId", '""', "input"),
    ),
    "keyhints-unbuilt": Binding("shell/Ui/layout/FirstView.qml", "FrameLatch", "onFired", "{}"),
    "theme-browser-preview-size": Binding(
        "shell/plugins/vgs.themes/BrowserCard.qml", "Image", "sourceSize", "Qt.size(1, 1)", "image",
    ),
    "theme-browser-side-name": Binding(
        "shell/plugins/vgs.themes/ThemeCard.qml", "Label", "visible", "true",
    ),
    "theme-browser-side-palette": Binding(
        "shell/plugins/vgs.themes/ThemeCard.qml", "ThemePaletteStrip", "visible",
        "(root.packagePreview || root.backdrop) && root.swatches !== null",
    ),
    "theme-browser-side-picture": Binding(
        "shell/plugins/vgs.themes/BrowserCard.qml", "Image", "visible", "status === Image.Ready && root.current", "image",
    ),
    "theme-browser-preview-precedence": Binding(
        "shell/plugins/vgs.themes/ThemeCard.qml", "BrowserCard", "packagePreview", "false", "root",
    ),
    "theme-browser-clear-filter": Binding(
        "shell/plugins/vgs.themes/ThemeView.qml", "BrowserEmptyState", "onActivated", "{}",
    ),
    "theme-browser-rail-band": AddChild(
        "shell/plugins/vgs.themes/ThemeView.qml", "Item", "MouseArea { anchors.fill: parent }",
        before="BrowserEmptyState", parent_id="layout",
    ),
    "theme-browser-resting-text": AddChild(
        "shell/plugins/vgs.themes/ThemeView.qml", "Column", 'Label { role: "hint"; text: "Enter" }', "caption",
    ),
    "theme-browser-theme-search-field": AddChild(
        "shell/plugins/vgs.themes/ThemeView.qml", "Column",
        "TextField { width: parent.width; text: root.filterText }", "caption",
    ),
    "theme-browser-wallpaper-search-field": AddChild(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Column",
        "TextField { width: parent.width; text: root.filterText }", "caption",
    ),
    "theme-browser-growing-line": Binding(
        "shell/plugins/vgs.themes/ThemeView.qml", "BrowserSlot", "height",
        'root.filterText === "" ? hintLine.height : typed.height', "searchLine",
    ),
    "theme-browser-source-line": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "MouseArea", "onClicked", "{}", "sourceLine",
    ),
    "theme-browser-source-line-keys": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "MouseArea", "onClicked",
        "{ root.flipSource(); forceActiveFocus(); }", "sourceLine",
    ),
    "theme-browser-source-line-text": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Label", "text",
        "BrowserLogic.WALLPAPER_SOURCES[0].switchLabel", "sourceText",
    ),
    "theme-browser-fractional-filter-width": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Label", "width",
        "(Math.min(implicitWidth, caption.width - searchDivider.width - sourceLine.width - 2 * searchLine.spacing))", "typed",
    ),
    "theme-browser-wallpaper-scope": CallArgument(
        "shell/plugins/vgs.themes/WallpaperView.qml", "FocusScope", "setImage", "shell.theme.set",
        "null", "root", in_function=True, argument_index=1,
    ),
    "theme-browser-scope-tone": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Label", "color", "Theme.carousel.hint", "scopeText",
    ),
    "theme-browser-scope-weight": Binding(
        "shell/plugins/vgs.themes/WallpaperView.qml", "Label", "weight", "typography.weight", "scopeText",
    ),
    "theme-browser-fractional-slot-row": Binding(
        "shell/plugins/vgs.themes/BrowserSlot.qml", "Item", "y", "Math.round(origin.y) - origin.y + 0.25", "snapped",
    ),
    "theme-browser-growing-column": AddBinding(
        "shell/plugins/vgs.themes/ThemeView.qml", "Column", "bottomPadding", "failures.height", "id", "caption",
    ),
    "theme-browser-row-centred-source-line": (
        Binding("shell/plugins/vgs.themes/WallpaperView.qml", "MouseArea", "y", None, "sourceLine"),
        AddBinding(
            "shell/plugins/vgs.themes/WallpaperView.qml", "MouseArea", "anchors.verticalCenter",
            "parent.verticalCenter", "id", "sourceLine",
        ),
    ),
    "theme-browser-unstamped-identity": (
        Binding(
            "shell/plugins/vgs.themes/BrowserCard.qml", "Image", "source",
            'root.picture === "" ? "" : Files.fileUrl(root.picture)', "image",
        ),
        Binding("shell/plugins/vgs.themes/BrowserCard.qml", "Image", "sourceSize", None, "image"),
    ),
    "voice-holder-foreign": IfCondition(
        "shell/plugins/vgs.voice/VoiceLogic.js", None, "ownDictation", "HOLDER", 'state.holder !== ""',
    ),
    "voice-osd-mask": AddBinding(
        "shell/plugins/vgs.voice/Osd.qml", "Item", "inputAll", "true", "inputItems", "root", declaration="property bool",
    ),
    "voice-pending-correction": RemoveIfDisjunct(
        "shell/plugins/vgs.voice/Service.qml", "Item", "start", "answer", "refused: dictation=daemon-starting", "root",
    ),
    "voice-restart-stop-other": RemoveGlobalArrayElement(
        "shell/plugins/vgs.voice/VoiceLogic.js", "RESTART_TUIS", "stop-other",
    ),
    "voice-holder-toggle": FunctionBody(
        "shell/plugins/vgs.voice/Service.qml", "Item", "toggle",
        'if (!voxtypePresent) return "refused: voxtype=missing";\n'
        '        return dictationState.holder !== "" ? stop() : start();', "root",
    ),
    "voice-osd-idle": Binding(
        "shell/plugins/vgs.voice/Osd.qml", "Item", "shown",
        "service !== null && screen !== null && screen.name === service.focusedOutput", "root",
    ),
    "voice-osd-motion": Binding(
        "shell/plugins/vgs.voice/Plasma.qml", "FrameAnimation", "running",
        "root.active && root.visible && root.host !== null && root.host.visible", "driver",
    ),
    "themes-no-requirement-refresh": Binding(
        "shell/plugins/vgs.themes/Service.qml", "Item", "onRequirementsRevisionChanged", "{}", "root",
    ),
    "themes-no-catalog-install": Initializer(
        "shell/plugins/vgs.themes/ThemesPanel.qml", "Item", "installCatalog", "reply", '"ok"',
    ),
    "themes-background-one-pixel": Binding(
        "shell/plugins/vgs.themes/Background.qml", "Image", "sourceSize.width", "root.screen === null ? 0 : 1",
    ),
    "themes-reject-absent-screens": IfCondition(
        "shell/plugins/vgs.themes/WallpaperState.qml", "Item", "screenSources", "undefined", "false", "root",
    ),
    "themes-settings-no-reopen-rescan": CallStatement(
        "shell/plugins/vgs.settings/Window.qml", "FocusScope", "open", "shell.manager.rescan", object_id="root",
    ),
    "themes-duplicate-completion": (
        AddImport("shell/Core/ThemeRunner.qml", "qs.Commons", "qs.Core"),
        CallStatement(
            "shell/Core/ThemeRunner.qml", "Scope", "finish", "startNext",
            "root.completed(job.verb, JSON.stringify(result));", "root",
        ),
    ),
    "themes-ignore-own-screen": FunctionBody(
        "shell/plugins/vgs.themes/WallpaperState.qml", "Item", "sourceFor", "return source;", "root",
    ),
    "themes-skip-wallpaper-reload": Binding(
        "shell/plugins/vgs.themes/WallpaperState.qml", "WatchedFile", "onChanged", "{}",
    ),
    "themes-background-always-shown": Binding(
        "shell/plugins/vgs.themes/Background.qml", "Item", "shown", "true", "root",
    ),
    "placement-keyboard-control": IfCondition(
        "shell/Core/Plugins.qml", "Singleton", "dragStart", "layer", "false && layer !== null", "root",
    ),
    "placement-grab-control": (
        IfCondition("shell/Core/Plugins.qml", "Singleton", "dragStart", "layer", "false && layer !== null", "root"),
        AssignmentStatement("shell/Core/Plugins.qml", "Singleton", "dragStart", "barPressGrab.active", "false", "root"),
    ),
    "placement-outside-cancel-control": IfBody(
        "shell/Core/Plugins.qml", "Singleton", "dragEnd", "outside",
        'if (outside > 0) { cancelBarDrag(); return "none"; }', "root", whole_statement=True,
    ),
    "placement-drag-control": CallStatement(
        "shell/Ui/BarWidget.qml", "DragHandler", "onActiveChanged", "root.frame.dragStart",
        object_id="dragHandler", in_binding=True, nested=True,
    ),
    "placement-ring-control": CallArgument(
        "shell/Ui/BarWidget.qml", "Item", "ask", "Qt.callLater",
        '() => {\n'
        '                    dialog.forceActiveFocus(Qt.OtherFocusReason);\n'
        '                    if (kind === "remove") {\n'
        '                        const keyboardInitial = () => {\n'
        '                            if (!dialog.Window.window.active) return;\n'
        '                            dialog.focusInitial();\n'
        '                            dialog.buttons()[dialog.focusIndex].focusReason = Qt.TabFocusReason;\n'
        '                        };\n'
        '                        dialog.Window.window.activeChanged.connect(keyboardInitial);\n'
        '                        keyboardInitial();\n'
        '                    }\n'
        '                }', "ui", in_function=True,
    ),
    "placement-fixed-item-zone-control": Initializer(
        "shell/Core/PluginLogic.js", None, "barDropTarget", "section", '"center"', declaration="var",
    ),
    "placement-fixed-item-before-control": Initializer(
        "shell/Core/PluginLogic.js", None, "barDropTarget", "before", "null", declaration="var",
    ),
    "placement-fixed-item-hide-control": ReturnedObjectProperty(
        "shell/Core/Plugins.qml", "Singleton", "widgetFrame", "hide", '() => "ok"', "root",
    ),
    "placement-edge-leave-control": AssignmentStatement(
        "shell/Core/Plugins.qml", "Singleton", "dragMove", "barDrag",
        "Object.assign({}, barDrag, { point: point, edge: barDrag.edge !== 0 ? barDrag.edge : barDragEdge(barDrag.gap.parent, point.x) })",
        "root",
    ),
    "placement-edge-snap-control": AddBinding(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "onScrollChanged", "{ slide.stop(); lag = 0; }", "lag", "zone",
    ),
    "placement-builtin-field-control": FunctionBody(
        "shell/plugins/vgs.settings/Window.qml", "FocusScope", "writePlacement", 'return "ok";', "root",
    ),
    "placement-builtin-catalogue-control": FunctionBody(
        "shell/Core/Plugins.qml", "Singleton", "widgetBuiltinRows",
        'const active = Object.values(mounts).find(mount => mount.row.id === id && id === Registry.activeBarId);\n'
        '        if (active === undefined) return [];\n'
        '        const bar = active.row.instance;\n'
        '        if (!Array.isArray(bar.builtinNames)) return [];\n'
        '        return bar.builtinNames.filter(name => Logic.layoutPositionOf(Config.effective, id + "/" + name, null) !== null).map(name => ({\n'
        '            id: id + "/" + name,\n'
        '            name: bar.builtinLabels[name],\n'
        '            placed: Logic.layoutPositionOf(Config.effective, id + "/" + name, null) !== null\n'
        '        }));', "root",
    ),
    "placement-catalogue-control": Binding(
        "shell/plugins/vgs.bar/Bar.qml", "Item", "builtinKey",
        'JSON.stringify(\n'
        '        ["left", "center", "right"].reduce((entries, section) => entries.concat(widgetLayout[section]), [])\n'
        '            .filter(entry => true)\n'
        '            .map(entry => shell === null ? "" : entry.id.slice(shell.manifest.id.length + 1)))', "bar",
    ),
    "placement-rebuild-control": (
        IfCondition("shell/Core/Plugins.qml", "Singleton", "reconcileBar", "at", "false", "root"),
        Initializer("shell/plugins/vgs.bar/Bar.qml", "Item", "syncBuiltins", "names",
                    "JSON.parse(key); model.clear()"),
    ),
    "placement-slide-control": Initializer(
        "shell/Core/Plugins.qml", "Singleton", "barDragSectionGeometry", "x",
        "entry.widget.mapToItem(null, 0, 0).x", nested=True,
    ),
    "placement-builtin-confirm-control": IfCondition(
        "shell/Ui/BarWidget.qml", "MenuItem", "onTriggered", "builtin", "false", in_binding=True,
    ),
    "placement-escape-control": CallStatement(
        "shell/Core/Plugins.qml", "Singleton", "dragStart", "Capabilities.keyCapture.begin", object_id="root",
    ),
    "devtools-launcher-visibility": CallArgument(
        "shell/plugins/vgs.devtools/Service.qml", "Item", "publish",
        "ViewLogic.launcherRows", "true", "root", in_function=True, argument_index=1,
    ),
    "devtools-summon-focus": FunctionName(
        "shell/plugins/vgs.devtools/Window.qml", "Connections", "onSummoned",
        "onTargetRowChanged", parent_id="toolRow",
    ),
    "devtools-stale-list": (
        Binding(
            "shell/plugins/vgs.devtools/Service.qml", "Item", "onTuiStateChanged",
            '{\n'
            '        if (registeredWith === null) return;\n'
            '        const state = shell.tui.state;\n'
            '        const finished = ViewLogic.endedSince(seenEnds, state);\n'
            '        seenEnds = ViewLogic.endings(state);\n'
            '        if (finished.length > 0) {}\n'
            '    }', "root",
        ),
        Binding(
            "shell/plugins/vgs.devtools/Service.qml", "Item", "onOwnerMissingChanged",
            '{\n'
            '        if (registeredWith === null) return;\n'
            '        const key = ViewLogic.missingKey(shell.doctor.missing);\n'
            '        if (key === seenMissing) return;\n'
            '        seenMissing = key;\n'
            '    }', "root",
        ),
    ),
    "displays-missing-restore": Binding(
        "shell/plugins/vgs.displays/Service.qml", "Item", "Component.onDestruction",
        "{ if (Logic.restoreOwedAtEnd(recorded, runs)) {} }", "root",
    ),
    "notifications-run-per-card": FunctionBody(
        "shell/plugins/vgs.notifications/Service.qml", "Item", "emojiFor",
        "Qt.callLater(slackPhotos.load);\n"
        "        return Logic.slackEmojiFor(slackPhotos.emoji, enrichment, slackPhotos.workspaces, slackPhotos.teams, workspace);",
        "root",
    ),
    "notifications-header-legacy": (
        AddBinding("shell/plugins/vgs.notifications/InboxHeader.qml", "IconButton", "visible", "false", "id", "gear"),
        Binding("shell/plugins/vgs.notifications/InboxHeader.qml", "IconButton", "checked", None, "soundIcon"),
        AddBinding(
            "shell/plugins/vgs.notifications/InboxHeader.qml", "IconButton", "background",
            "Rectangle { color: dndIcon.checked ? dndIcon.tokens.pressed : dndIcon.tokens.background }", "checked", "dndIcon",
        ),
    ),
    "notifications-panel-no-delete": FunctionBody(
        "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "dismissSelected",
        "const row = rowAt(currentIndex);\n"
        "        if (row === null) return false;\n"
        "        return false;", "root",
    ),
    "notifications-stored-dismiss-deletes": FunctionBody(
        "shell/plugins/vgs.notifications/Service.qml", "Item", "leaveChosen",
        'const at = indexOf(key);\n'
        '        if (at !== -1 && rowModel.get(at).leaving === "") {\n'
        '            leave(key, reason);\n'
        '            return;\n'
        '        }\n'
        '        if (at === -1 && reason === "dismiss") store.dismissHistory(key, "history");\n'
        '        if (Logic.hasOwn(held, key)) unlink(key, Logic.heldAfterLeave(reason, false));\n'
        '        bumpPanel();', "root",
    ),
    "notifications-sound-without-gate": IfCondition(
        "shell/plugins/vgs.notifications/Service.qml", "Item", "receive", "store.sound", "!store.dnd", "root",
    ),
    "notifications-expose-pending-image": IfCondition(
        "shell/plugins/vgs.notifications/Service.qml", "Item", "panelEntries", "silencedRefs",
        "false && Logic.hasOwn(silencedRefs, entry.key)", "root",
    ),
    "notifications-native-hold-deadline": (
        Binding(
            "shell/plugins/vgs.notifications/Service.qml", "AppSounds", "ruleHeldSerials", "[]",
            binding_reference=("ruleHeldSerials", "soundRule.held"),
        ),
        GlobalInitializer("shell/plugins/vgs.notifications/NotificationLogic.js", "APP_SOUND_HOLD", "1000", "var"),
    ),
    "notifications-keys-on-details": (
        *SETTINGS_KEYS_ON_DETAILS,
        Binding("shell/plugins/vgs.settings/StatusLine.qml", "RowAction", "onClicked", "line.entering = false", "replaceKey"),
    ),
    "notifications-missed-rule-version": IfBody(
        "shell/plugins/vgs.notifications/NotificationLogic.js", None, "soundRuleUpdate",
        "m.key", "next.version = next.version;", condition_string="version", assignment_target="next.version",
    ),
    "notifications-stack-no-growth-hold": Binding(
        "shell/plugins/vgs.notifications/CardScroll.qml", "Flickable", "onContentHeightChanged", None, "view",
    ),
    "notifications-active-card-lifts-fade": (
        AddBinding(
            "shell/plugins/vgs.notifications/Panel.qml", "HoverHandler", "onHoveredChanged",
            "listScroll.flickable.layer.enabled = !hovered", "id", "pointer",
        ),
        AddBinding(
            "shell/plugins/vgs.notifications/Panel.qml", "T.Control", "onActiveFocusChanged",
            "listScroll.flickable.layer.enabled = !activeFocus", "focus", "listFocus",
        ),
    ),
    "notifications-panel-events": (
        Binding(
            "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "Component.onCompleted",
            '{ console.log("notification-key-event:" + JSON.stringify({ event: "panel-created", at_ms: Date.now() }));'
            ' Qt.callLater(() => initialLayoutReady = true); }', "root",
        ),
        PrependStatement(
            "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "open",
            'console.log("notification-key-event:" + JSON.stringify({ event: "panel-open", at_ms: Date.now() }));',
            "root",
        ),
        PrependStatement(
            "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "close",
            'console.log("notification-key-event:" + JSON.stringify({ event: "panel-closed", at_ms: Date.now() }));',
            "root",
        ),
    ),
    "notifications-panel-height": PrependStatement(
        "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "actualRowHeight",
        'console.log("notification-height-trace:" + JSON.stringify({ key: key, summary: rows[indexOfKey(key)].summary,'
        ' old: cached.height, height: height }));', "root", before_if="cached.height",
    ),
    "notifications-bottom-gap": (
        AddBinding("shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.left", "parent.left", "id", "listScroll"),
        AddBinding("shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.right", "parent.right", "anchors.left", "listScroll"),
        AddBinding("shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.top", "parent.top", "anchors.right", "listScroll"),
        AddBinding("shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.bottom", "parent.bottom", "anchors.top", "listScroll"),
        AddBinding(
            "shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.bottomMargin",
            "Math.max(root.look.header.gap, column.stickyGap)", "anchors.bottom", "listScroll",
        ),
        Binding("shell/plugins/vgs.notifications/Panel.qml", "CardScroll", "anchors.fill", None, "listScroll"),
    ),
    "notifications-whole-list-height": Binding(
        "shell/plugins/vgs.notifications/Panel.qml", "Item", "height", "listScroll.implicitHeight", "listFrame",
    ),
    "notifications-ignore-view-shrink": (
        AddBinding(
            "shell/plugins/vgs.notifications/Panel.qml", "KeyNav", "property real controlPreviousViewHeight",
            "0", "rowHeight", "nav",
        ),
        Binding(
            "shell/plugins/vgs.notifications/Panel.qml", "KeyNav", "onViewHeightChanged",
            "{\n"
            "                        const previous = controlPreviousViewHeight;\n"
            "                        controlPreviousViewHeight = viewHeight;\n"
            "                        if (viewHeight >= previous) root.revealRow(root.currentIndex);\n"
            "                    }", "nav",
        ),
    ),
    "notifications-summon-only": FunctionBody(
        "shell/plugins/vgs.notifications/Service.qml", "Item", "togglePanel", 'return showPanel("inbox");', "root",
    ),
    "notifications-retained-action": AssignmentStatement(
        "shell/plugins/vgs.notifications/Panel.qml", "FocusScope", "open", "actionIndex", None, "root",
    ),
    "notifications-act-legacy": (
        CallStatement(
            "shell/plugins/vgs.notifications/Service.qml", "Item", "actOnLast", "choose", object_id="root",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.notifications/Service.qml", "Item", "actOnLast", "refusalCaption", None, "root",
            if_reference="null",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.notifications/Service.qml", "Item", "actOnLast", "refusalCaption", None, "root",
            if_reference="Logic.actReaches",
        ),
        CallArgument(
            "shell/plugins/vgs.notifications/Service.qml", "Item", "choose", "Logic.choicePlan",
            "onScreen(key) && notification && notification.resident", "root", in_function=True, argument_index=2,
        ),
    ),
    "notifications-cards-invisible": AddBinding(
        "shell/plugins/vgs.notifications/CardScroll.qml", "GridLayout", "opacity", "0", "id", "cards",
    ),
    "scratchpads-plain-notice": CallArgument(
        "shell/plugins/vgs.scratchpads/Service.qml", "Item", "answered", "notice",
        '"Another pad uses the window class " + pad["class"] + ". Give each pad its own window class in Plugins."',
        "root", in_function=True, argument_index=1,
    ),
    "sound-behavior-control": (
        Binding(
            "shell/plugins/vgs.sound/SoundControls.qml", "LinkText", "onPageActivated", "(page, tab) => {}",
        ),
        AddImport("shell/plugins/vgs.sound/Widget.qml", "QtQuick", "Quickshell"),
        FunctionBody(
            "shell/plugins/vgs.sound/Widget.qml", "BarWidget", "mute",
            'Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]); return "ok";', "widget",
        ),
        FunctionBody(
            "shell/plugins/vgs.sound/Service.qml", "Item", "list", "return;", "root",
        ),
        CallArgument(
            "shell/plugins/vgs.sound/Service.qml", "Item", "onShellChanged", "shell.shortcut.register",
            "() => root.toggleMute()", "root", argument_index=2, first_argument="mic-mute-alt",
        ),
        Binding(
            "shell/plugins/vgs.sound/Service.qml", "Item", "shown", "root.osd !== null && screen !== null", "copy",
        ),
        Binding("shell/plugins/vgs.sound/Audio.qml", "Item", "volumeSinkName", "sinkName", "root"),
        AssignmentStatement(
            "shell/plugins/vgs.sound/Audio.qml", "Item", "setNodeVolume", "audio.volume", "Math.max(0, Math.min(1, value))", "root",
        ),
        BindingFunction("shell/plugins/vgs.sound/Audio.qml", "Item", "apps", "appRows", "[]", "root"),
        AssignmentStatement(
            "shell/plugins/vgs.sound/Audio.qml", "Item", "refresh", "root.inputNodes",
            "root.apps = root.appRows();", "root", after=True,
        ),
    ),
    "sound-keep-conflicting-key": Binding(
        "shell/plugins/vgs.settings/KeyField.qml", "RowAction", "onClicked",
        "root.applyKey(root.found.key)", object_name="useMyBinding",
    ),
    "summon-popup-fade-held": (
        *SUMMON_POPUP_HELD_METHODS,
        # The opening motion alone, so the popup still joins the bars' grab.
        CallArgument(
            SURFACES_POPUP, "PopupWindow", "Component.onCompleted", "Qt.callLater",
            "() => { const start = motionProgress; setMotion(1, false);"
            " if (flyoutMotion.running) { flyoutMotion.stop(); motionProgress = (start + 1) / 2; } }",
            "popup",
        ),
    ),
    "summon-popup-item-fade": (
        *SUMMON_POPUP_HELD_METHODS,
        Binding(SURFACES_POPUP, "Item", "layer.enabled", None, "card"),
    ),
    "summon-popup-input-enabled": (
        *SUMMON_POPUP_HELD_METHODS,
        Binding(SURFACES_POPUP, "MouseArea", "visible", "false", parent_id="sized"),
        Binding(SURFACES_POPUP, "Item", "focus", "false", parent_id="sized"),
    ),

    "summon-popup-no-commit": (
        AddBinding(
            SURFACES_TRACKER, "QtObject", "skipCommit", "false", "closeOnHide", "tracker",
            declaration="property bool",
        ),
        IfCondition(
            SURFACES_TRACKER, "QtObject", "requestFrame", "window",
            "!skipCommit && window !== null", "tracker",
        ),
        AddImport(SURFACES_POPUP, "qs.Core", "qs.Hosts"),
        AddMethod(
            SURFACES_POPUP, "PopupWindow", "disableCommit",
            "tracker.skipCommit = true;", "motionProgress", "popup",
        ),
        PropertyType(SURFACES_POPUP, "PopupWindow", "tracker", "AnchorTrackerNoCommit", "popup"),
        ObjectType(SURFACES_POPUP, "AnchorTracker", "AnchorTrackerNoCommit", parent_id="popup"),
    ),
    "summon-popup-no-escape": Binding(
        "shell/Hosts/SummonPopup.qml", "PluginSlot", "Keys.onEscapePressed", None, "slot",
    ),
    # Neither the xdg_popup grab nor the bars' shared one.
    "summon-popup-no-grab": (
        Binding("shell/Hosts/SummonPopup.qml", "PopupWindow", "grabFocus", "false", "popup"),
        Binding("shell/Hosts/SummonPopup.qml", "PopupWindow", "sharesGrab", "false", "popup"),
    ),
    "summon-popup-item-mask": Binding(
        "shell/Hosts/SummonPopup.qml", "PopupWindow", "mask", "Region { item: sized }", "popup",
    ),
    "summon-layer-no-catcher": Binding(
        "shell/Hosts/SummonLayer.qml", "MouseArea", "enabled", "false", parent_id="win",
    ),
    "summon-layer-one-screen": Binding("shell/Hosts/SummonLayer.qml", "Variants", "model", "[]"),
    "summon-layer-catcher-first": Binding(
        "shell/Hosts/SummonLayer.qml", "PanelWindow", "otherScreens",
        "catches || otherScreenPress ? Quickshell.screens.filter(s => s === win.screen) : []", "win",
    ),
    "host-close-motion-control": IfCondition(
        "shell/Hosts/SummonHost.qml", "Scope", "hide", "closers", "false", "host",
    ),
    "focus-scope-leaf": IfCondition(
        "shell/Ui/foundation/KeyNavLogic.js", None, "focusInitial", "contains", "false",
    ),
    "window-pane-request": FunctionBody(
        "shell/Hosts/AppWindow.qml", "FloatingWindow", "paneHeight", "return 0;", "win",
    ),
    "updates-no-post-map-fit": FunctionBody(
        "shell/Hosts/AppWindow.qml", "FloatingWindow", "placeFitWindow", 'return "ok";', "win",
    ),
    "capture-group-tab-visible": FunctionBody(
        "shell/plugins/vgs.capture/Service.qml", "Item", "windowRectangles",
        "return clients.filter(window => window.mapped && !window.hidden && !optionsWindow(window)"
        " && window.size[0] > 0 && window.size[1] > 0).map(window => ({ x: window.at[0], y: window.at[1],"
        " width: window.size[0], height: window.size[1], address: window.address, focus: window.focusHistoryID }));",
        "root",
    ),
    "capture-options-walk": (
        Binding("shell/plugins/vgs.capture/Options.qml", "Item", "mode", '"Screenshot"', "root"),
        Binding("shell/plugins/vgs.capture/Options.qml", "TileGroup", "onActivated", "index => {}", "targetTiles"),
        CallArgument("shell/plugins/vgs.capture/Options.qml", "Button", "onClicked", "root.invoke", '"screenshot"', "primaryAction"),
    ),
    "capture-options-focus": Binding(
        "shell/plugins/vgs.capture/Options.qml", "Item", "initialFocus", "modeSwitch", "root",
    ),
    "capture-options-delay": CallStatement(
        "shell/plugins/vgs.capture/Options.qml", "Select", "onActivated", "root.save",
        in_binding=True, binding_reference=("model", "root.delayChoices"),
    ),
    "capture-restore-active": (
        CallArgument(
            "shell/plugins/vgs.capture/Service.qml", "Item", "launch", "workerComponent.createObject",
            '{ actionName: name, focusAddress: Hyprland.activeToplevel === null ? "" : Hyprland.activeToplevel.address,'
            ' command: ["python3", helperPath, JSON.stringify(request)] }',
            "root", in_function=True, argument_index=1,
        ),
        AssignmentStatement(
            "shell/plugins/vgs.capture/Service.qml", "Item", "windowsRead", "job.focusAddress",
            "job.focusAddress", "root",
        ),
    ),
    "capture-notice-no-buttons": ReturnedObjectProperty(
        "shell/plugins/vgs.capture/Service.qml", "Item", "noticeRequest", "actions", "[]", "root",
    ),
    "capture-stopped-release": SwitchCaseStatement(
        "shell/plugins/vgs.capture/Service.qml", "Item", "accept", "event.event", "stopped",
        "finishAction(job);", "root", assignment="phase",
    ),
    "capture-notice-no-close": IfCondition(
        "shell/plugins/vgs.capture/Service.qml", "Item", "closeKnownNotice", "run.noticeId", "true", "root",
    ),
    "capture-unturned": (
        AddBinding("shell/Hosts/FreezeHost.qml", "ScreencopyView", "anchors.centerIn", "parent", "anchors.fill", "view"),
        AddBinding(
            "shell/Hosts/FreezeHost.qml", "ScreencopyView", "width",
            'surface.modelData.screen.name === "VGS-CAPTURE-TURNED" ? parent.height : parent.width', "anchors.centerIn", "view",
        ),
        AddBinding(
            "shell/Hosts/FreezeHost.qml", "ScreencopyView", "height",
            'surface.modelData.screen.name === "VGS-CAPTURE-TURNED" ? parent.width : parent.height', "width", "view",
        ),
        AddBinding(
            "shell/Hosts/FreezeHost.qml", "ScreencopyView", "rotation",
            'surface.modelData.screen.name === "VGS-CAPTURE-TURNED" ? 90 : 0', "height", "view",
        ),
        Binding("shell/Hosts/FreezeHost.qml", "ScreencopyView", "anchors.fill", None, "view"),
    ),
    "screensaver-pointer-current": AddBinding(
        "shell/plugins/vgs.screensaver/Cover.qml", "MouseArea", "objectName", '"screensaverPointer"', "id", "pointer",
    ),
    "screensaver-pointer-old": (
        AddBinding(
            "shell/plugins/vgs.screensaver/Cover.qml", "MouseArea", "objectName", '"screensaverPointer"', "id", "pointer",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.screensaver/Cover.qml", "Item", "onShownChanged",
            "pointerReady", "false", "root", in_binding=True,
        ),
        IfCondition(
            "shell/plugins/vgs.screensaver/Cover.qml", "Item", "onShownChanged",
            "pointerReady", "false", "root", in_binding=True,
        ),
        Binding("shell/plugins/vgs.screensaver/Cover.qml", "MouseArea", "onEntered", None, "pointer"),
    ),
    "layers-presentation": (
        Binding(
            "shell/Hosts/OverlaySurface.qml", "PanelWindow", "PresentationFeedback.onPresented", dedent("""\
                serial => {
                    const item = surface.content;
                    if (item === undefined || item === null || item.feedbackMode === undefined || item.feedbackMode === "presented")
                        surface.feedbackPresented(serial);
                    else if (item.feedbackMode === "discarded")
                        surface.feedbackDiscarded(serial);
                    if (item !== undefined && item !== null && item.feedbackMode !== undefined)
                        item.noteFeedback(serial);
                }
            """).strip(), "surface",
        ),
        AddChild(
            "shell/Hosts/OverlaySurface.qml", "PanelWindow", dedent("""\
                Connections {
                    target: surface.inputWindow
                    function onFrameSwapped() {
                        const item = surface.content;
                        if (item !== undefined && item !== null && item.feedbackMode === "swapped"
                                && item.firstFeedbackSerial > 0 && item.captureIndicatorDrawn) {
                            surface.frameIndicatorDrawn = item.captureIndicatorDrawn;
                            surface.framePresented = true;
                        }
                    }
                }
            """).strip(), "surface", before="Region",
        ),
    ),
    "notices-lifecycle": (
        IfBody("shell/Core/Plugins.qml", "Singleton", "setEnabled", "enabled", "", "root",
               whole_statement=True),
        Initializer(
            "shell/Core/Notices.qml", "Singleton", "runDue", "due",
            "afterScans.filter(a => a.versions === versions && a.scan < revision)",
        ),
        AssignmentStatement(
            "shell/Core/Notices.qml", "Singleton", "close", "next", None, "root", index_key="notice.id",
        ),
        IfCondition(
            "shell/Core/Notices.qml", "Singleton", "installEnded", "notice",
            "false && !ended && id !== Logic.CORE_OWNER && classified === null && notice !== undefined", "root",
        ),
        Binding(
            "shell/Hosts/NoticeHost.qml", "Label", "visible",
            'win.consentMode ? win.consent.failure !== "" : Notices.failure !== null && win.shown.packageFailure === null',
            parent_id="card",
        ),
    ),
    "traffic-reader-fixture": (
        AddImport("shell/plugins/vgs.traffic/Service.qml", "QtQuick", "Quickshell"),
        AddBinding(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "readonly property string trafficFixture",
            'Quickshell.shellDir + "/../../traffic"', "registered", "root",
        ),
        Binding(
            "shell/plugins/vgs.traffic/Service.qml", "FileView", "path", 'root.trafficFixture + "/net-dev"', "net",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "netLoaded", "interfaces.command",
            'root.trafficFixture + "/readlink"', "root", nested=True, array_command="readlink",
        ),
        Binding(
            "shell/plugins/vgs.traffic/Service.qml", "Process", "command",
            'root.trafficFixture + "/ss"', "sockets", array_command="ss",
        ),
        AssignmentStatement(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "kill", "killer.command",
            'root.trafficFixture + "/kill"', "root", array_command="kill",
        ),
        AddBinding(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "property var fixtureCapture",
            '({ state: "needed", reason: "capture-needed" })', "registered", "root",
        ),
        Binding(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "captureStep", "root.fixtureCapture", "root",
        ),
        AddBinding(
            "shell/plugins/vgs.traffic/Service.qml", "Item", "onRegisteredChanged",
            '{\n'
            '        if (!root.registered) return;\n'
            '        root.shell.ipc.handle("capture-fixture", arg => {\n'
            '            root.fixtureCapture = JSON.parse(arg);\n'
            '            return "ok";\n'
            '        });\n'
            '    }', "registered", "root",
        ),
        AddBinding(
            "shell/plugins/vgs.traffic/Panel.qml", "Item", "property int rowsBuilt", "0", "leased", "root",
        ),
        AddBinding(
            "shell/plugins/vgs.traffic/Panel.qml", "ContentRow", "Component.onCompleted",
            "root.rowsBuilt++", "cursor", "entry",
        ),
    ),
    "traffic-plain-list": Binding(
        "shell/plugins/vgs.traffic/Panel.qml", "Repeater", "model", "root.rows", parent_id="entries",
    ),
    "traffic-wrong-initial-focus": Binding(
        "shell/plugins/vgs.traffic/Panel.qml", "Item", "initialFocus", "root", "root",
    ),
    "traffic-dropped-panel-release": IfCondition(
        "shell/plugins/vgs.traffic/Panel.qml", "Item", "close", "leased", "false", "root",
    ),
    "traffic-cursor-in-column": MoveChild(
        "shell/plugins/vgs.traffic/Panel.qml", "ListCursor", "listCursor", "Column", "entries",
        "Repeater", parent_id="appList",
    ),
    "traffic-click-focus": CallStatement(
        "shell/plugins/vgs.traffic/Panel.qml", "ContentRow", "onClicked", "root.act",
        "appList.forceActiveFocus(Qt.MouseFocusReason);", "entry", in_binding=True, after=True,
    ),
    "backgrounds-late": Binding(
        "shell/Hosts/BackgroundHost.qml", "Item", "ids",
        '(Plugins.built["service"] === undefined ? [] : Registry.enabledOfKind(kind)).filter(id => {\n'
        '        if (host.kind === "cover" && id === Capabilities.covers.ownerId) return false;\n'
        '        const key = Registry.slotKey(id);\n'
        '        return key !== "" && host.brokenKeys[id] !== key;\n'
        '    })', "host",
    ),
    # copy_tree copies the generated entry and its renamed product component.
    # Change the product component, leaving the engine pragmas in shell.qml.
    "follow-on-release": (
        Binding("shell/SmokeProduct.qml", "Connections", "target", "root.guarded ? ServiceGate : null", parent_id="root"),
        FunctionName("shell/SmokeProduct.qml", "Connections", "onScanFinished", "onReleaseChanged", parent_id="root"),
    ),
    "follow-held": FunctionBody(
        "shell/SmokeProduct.qml", "Connections", "onScanFinished",
        'if (ServiceGate.release === "") Capabilities.themes.follow();', parent_id="root",
    ),
}

NETWORK_CONTROLS = {
    "dns-classification": (
        PrependStatement("Service.qml", "Item", "dnsReading",
                         'return { kind: "default", provider: "default", ready: "", hint: "", disabledReason: "" };', "root"),
        Initializer("Service.qml", "Item", "publish", "dnsDefault", "dnsDefault.action = false;", after=True),
        IfCondition("Service.qml", "Item", "publish", "shell.status.isOk",
                    'writes[i][0] !== "dnsDefault" && !shell.status.isOk(reply)', "root"),
    ),
    "dns-action": (Initializer("NetworkBody.qml", "FocusScope", "chooseDns", "key", '"dnscustom"'),),
    "dns-arrow": (
        IfBody("NetworkBody.qml", "Select", "onActivated", "listOpen", "root.chooseDns(root.dnsChoices[index].value);",
               in_binding=True, object_name="network-dns-provider", whole_statement=True),
    ),
    "dns-nixos": (
        Initializer("Service.qml", "Item", "dnsReading", "unavailable",
                    'steps.find(step => !["ready", "needed"].includes(step.state))'),
    ),
    "dns-managed": (Initializer("Service.qml", "Item", "dnsReading", "configurationManaged", "false"),),
    "dns-pending": (
        PrependStatement("Service.qml", "Item", "dnsReading",
                         'if (dnsSteps["dns-cloudflare"] === undefined) return { kind: "unavailable", provider: "", '
                         'ready: "", hint: "", disabledReason: "control" };', "root"),
    ),
    "connectivity-poll": (
        Binding("Service.qml", "Item", "connectivityInterval", 'state === "portal" || leaseCount > 0 ? 10000 : 10000', "root"),
    ),
    "connectivity-seed": (
        Binding("Service.qml", "Item", "checkedConnectivity", '"Unknown"', "root"),
        AssignmentStatement("Service.qml", "Item", "observePortalLinks", "checkedConnectivity",
                            '"Unknown"', "root", nested=True),
        AssignmentStatement("Service.qml", "Item", "onNativeConnectivityChanged", "checkedConnectivity",
                            '"Unknown"', "root", in_binding=True),
    ),
    "wired": (
        CallArgument("Widget.qml", "BarWidget", "toggle", "shell.surfaces.toggle", None, "root",
                     in_function=True, argument_index=2, first_argument="panel"),
        Binding("NetworkBody.qml", "Callout", "visible", 'parent.detailState !== "ready"', parent_binding="detailState"),
    ),
    "details": (
        AddBinding("NetworkBody.qml", "Column", "spacing", "60", "width", "wifiEntry"),
        Initializer("NetworkBody.qml", "FocusScope", "revealNetworkDetails", "order",
                    "[entry.row, entry, entry.details.item.header]"),
        Binding("NetworkBody.qml", "Column", "onHeightChanged",
                "if (details.active) Qt.callLater(root.revealNetworkDetails)", "wifiEntry"),
        Binding("NetworkBody.qml", "Loader", "visible", None, "wifiDetailsLoader"),
        Binding("NetworkBody.qml", "FocusScope", "onHasKeyboardChanged", None, "root"),
        Initializer("NetworkLogic.js", None, "addressSource", "listed", 'name !== ""'),
        # Only a Wi-Fi reading outlives its link: a wired one that did would
        # hide the unlisted-device control.
        AssignmentStatement("Service.qml", "Item", "onPortalObservationChanged", "detailBook",
                            "if (detailBook.readings.wlan0 === undefined) "
                            "detailBook = Logic.relinkDetails(detailBook, portalObservation.devices);",
                            "root", in_binding=True, whole_statement=True),
    ),
    "prompt-reason": (Binding("NetworkBody.qml", "Label", "text", '""', object_name="network-prompt-reason"),),
    "duplicate-hint": (Binding("NetworkBody.qml", "Callout", "visible", 'text !== ""', object_name="network-problem"),),
    "close-prompt": (IfCondition("NetworkBody.qml", "FocusScope", "close", "promptKey", "false", "root"),),
    "join-identity": (
        CallArgument("NetworkJoin.qml", "FocusScope", "submit", "Logic.submitJoin", '"wrong-user"', "root",
                     in_function=True, argument_index=0, object_property="identity"),
    ),
    "join-cancel": (
        AssignmentStatement("Service.qml", "Item", "cancelJoin", "joinHelper.running",
                            "/* control: retain activation after form close */", "root", whole_statement=True),
    ),
    "reprompt": (
        IfCondition("Service.qml", "Item", "failed", "Logic.shouldReprompt",
                    "false && Logic.shouldReprompt(Logic.enumName(reason, failureVariants), security, pending.known)", "root"),
    ),
    "empty-psk": (
        CallArgument("NetworkBody.qml", "FocusScope", "submitPassword", "n.connectWithPsk", '""', "root", in_function=True),
    ),
    "prompt-outside": (
        MoveChild("NetworkBody.qml", "PasswordField", "password", "FocusScope", "root", "Scrim", parent_id="prompt"),
        AssignmentStatement("NetworkBody.qml", "FocusScope", "onNetworkChanged", "promptView", "break;", "root",
                            in_binding=True, if_reference="Flickable", whole_statement=True),
    ),
    "prompt-focus": (
        Binding("NetworkBody.qml", "FocusScope", "onShownPromptChanged", None, "root"),
        Binding("NetworkBody.qml", "FirstView", "enabled", None, "page"),
        Binding("NetworkBody.qml", "Column", "enabled", None, "content"),
    ),
    "prompt-scrim": (Binding("NetworkBody.qml", "Scrim", "parent", None, parent_id="root"),),
    "scanner-keyboard": (
        IfBody("Service.qml", "Item", "moveScanner", "wifiDevice", "wifiDevice.scannerEnabled = true;", "root",
               assignment_target="wifiDevice.scannerEnabled"),
        Binding("NetworkBody.qml", "KeyNav", "onActivated", 'index => root.localProblem = "Keyboard control consumed Enter."',
                "navigation"),
    ),
    "retain-qr": (
        AssignmentStatement("NetworkBody.qml", "FocusScope", "closeShare", "shareTarget",
                            "/* control: retain the share owner */", "root", whole_statement=True),
    ),
}


VPN_SCANNER_FIXTURES = ("vpn-plugins", "vpn-shot-plugins")


def prepare_vpn_scanner_directories(sandbox, fixture_name):
    protected_depth, parts = control_sandbox(sandbox, "vpn-scanner")
    root = Path(sandbox) / fixture_name
    directories = root / "lib", root / "etc"
    for directory in (root, *directories):
        info = directory.lstat()
        if directory.resolve(strict=True) != directory or not stat.S_ISDIR(info.st_mode) or not owned(info):
            raise Refused("unsafe-path=vpn-scanner-fixture")
    # Validation § Test isolation keeps these absolute NetworkManager
    # paths as the scanner-copy exception. This preparer owns that edit
    # for both the smoke row and screenshot driver.
    edit = PythonAssignment(
        "bin/vgshell-scan", "NM_VPN_DIRECTORIES", repr(("/usr/lib/NetworkManager/VPN", "/etc/NetworkManager/VPN")),
        repr(tuple(map(str, directories))),
    )
    apply_tree_edits(protected_depth, (*parts, "repo"), (edit,))


def control_sandbox(sandbox, operation):
    world = canonical_parts(os.environ.get("VGSHELL_WORLD_ROOT", ""))
    parts = canonical_parts(sandbox)
    if not world or parts[:-1] != (*world, "tmp") or not parts[-1].startswith("vgshell-smoke."):
        raise Refused(f"unsafe-path={operation}-control-layout")
    return len(world), parts


POWER_SERVICE = "Service.qml"
POWER_LOGIC = "PowerLogic.js"
POWER_CONTROLS = {
    "acme.power-wol": (
        Binding(POWER_SERVICE, "Item", "wiredDevices",
                "Networking.devices.values.filter(d => d.type === DeviceType.Wired)", "root"),
        ReturnedObjectProperty(POWER_LOGIC, None, "wakeInitial", "written", "null"),
        Initializer(POWER_LOGIC, None, "wakeObserved", "write",
                    "reading.present && (reading.on !== previous.written || moved)", declaration="var"),
    ),
    "acme.power-noend": (
        IfBody(POWER_SERVICE, "Item", "releaseStayAwake", "hold",
               'console.warn("power: control kept the hold at End");', "root"),
    ),
    "acme.power-nosaveoff": (
        ReturnStatement(POWER_SERVICE, "Item", "endStayAwake", '"ok"', "root"),
    ),
    "acme.power-nocritical": (
        CallStatement(POWER_SERVICE, "Item", "onBatteryCriticalChanged", "releaseStayAwake",
                      'console.warn("power: control kept the hold at critical");', "root",
                      nested=True, in_binding=True),
        CallStatement(POWER_SERVICE, "Item", "onBatteryCriticalChanged", "releaseStayAwake",
                      object_id="root", nested=True, in_binding=True),
    ),
    "acme.power-writes": (
        PrependStatement(POWER_SERVICE, "Item", "stayAwakeRequest", 'shell.configure.set("displayOffSeconds", 0);',
                         "root", before_if="stayAwakeHold"),
    ),
    "acme.power-relatch": (
        AssignmentStatement(POWER_LOGIC, None, "notices", "next.low", "false", if_reference="n"),
    ),
    "acme.power-nocharge": (
        ReturnedObjectProperty(POWER_LOGIC, None, "widgetView", "batteryIcon",
                               'cupHost === "battery" ? CUP : batteryIcon(Number(battery.level || 0), false)'),
    ),
    "acme.power-order": (
        CallArgument(POWER_SERVICE, "Process", "onExited", "root.writeProfile",
                     'console.warn("power: control dropped wanted=" + root.profileWanted)',
                     "profileWriter", first_argument_reference="root.profileWanted", replace_call=True),
        CallStatement(POWER_SERVICE, "Process", "onExited", "root.readProfiles",
                      object_id="profileWriter", nested=True, in_binding=True),
    ),
    "acme.power-busenv": (
        Binding(POWER_SERVICE, "Item", "profilesBus",
                '(Quickshell.env("VGS_SMOKE_UNSET_BUS_ADDRESS") === "" ? ["--system"] : '
                '["--address", Quickshell.env("VGS_SMOKE_UNSET_BUS_ADDRESS")]).concat('
                '["--dest", profilesInterface, "--object-path", "/org/freedesktop/UPower/PowerProfiles"])',
                "root"),
    ),
    "acme.power-once": (
        Binding(POWER_SERVICE, "SplitParser", "onRead",
                'line => { if (line.indexOf("Monitoring signals") === 0) root.readProfiles(); '
                'else console.warn("power: control ignored watch line=" + line); }', parent_id="profileWatch"),
        IfBody(POWER_SERVICE, "Item", "onProfilesMissingChanged", "registered",
               'console.warn("power: control skipped scan read");', "root", in_binding=True),
    ),
    "acme.power-quiet": (
        Binding(POWER_SERVICE, "SplitParser", "onRead",
                'line => { if (line.indexOf("Monitoring signals") === 0) root.readProfiles(); '
                'else console.warn("power: quiet ignored watch line=" + line); }', parent_id="profileWatch"),
    ),
}


def power_notice_without_icon_and_tone(text):
    code = blank_comments(text, literals=False)
    location = "JavaScript.noticePayload.returned-object"
    function, _, _ = function_block(code, None, "noticePayload")
    returned, _ = direct_return(code, function, location)
    opening = returned.end()
    if code[opening:opening + 1] != "{":
        raise Refused(f"locator={location} expected-returned-object")
    closing = delimiter_end(code, opening, function.close_at, location)
    fields = [object_member(code, opening, closing, name, location, keyed_only=True)[0]
              for name in ("tone", "icon")]
    remaining = [text[left:right] for left, right in comma_separated_spans(code, opening, closing, location)
                 if not any(left <= field < right for field in fields)]
    return text[:opening + 1] + ",".join(remaining) + text[closing:]


def power_manifest(name, text):
    manifest = json.loads(text)
    if not isinstance(manifest, dict) or manifest.get("id") != "vgs.power":
        raise Refused("locator=Power.manifest.id expected=vgs.power")
    manifest["id"] = name
    manifest["name"] = name
    return json.dumps(manifest, indent=2)


def prepare_power_control(name, sandbox):
    depth, parts = control_sandbox(sandbox, "power")
    tree = (*parts, f"tree-{name}", "plugin")
    edits = POWER_CONTROLS[name]
    if name == "acme.power-relatch":
        mutate_file(depth, tree, POWER_LOGIC,
                    lambda text: power_notice_without_icon_and_tone(apply_edits(edits, text)))
    else:
        apply_tree_edits(depth, tree, edits)
    mutate_file(depth, tree, "manifest.json", partial(power_manifest, name))


UPDATES_CONTROLS = ("package-timeout", "widget-hidden", "package-log")


def updates_timeout(text):
    code, literals = blank_comments(text, literals=False), blank_comments(text)
    location = "JavaScript.MANAGERS.pacman.check.checkupdates.timeout"

    def objects(start, stop):
        if code[start] != "[" or delimiter_end(code, start, stop, location) != stop - 1:
            raise Refused(f"locator={location} expected-array")
        for left, right in comma_separated_spans(code, start, stop - 1, location):
            if not code[left:right].strip():
                continue
            first, last = value_span(code, left, right, location)
            if code[first] != "{" or delimiter_end(code, first, last, location) != last - 1:
                raise Refused(f"locator={location} expected-array-object")
            yield first, last - 1

    def member(owner, key):
        start, stop, _ = object_member(code, *owner, key, location, keyed_only=True)
        return start, stop

    def checkupdates(owner):
        start, stop = member(owner, "argv")
        if code[start] != "[" or delimiter_end(code, start, stop, location) != stop - 1:
            return False
        return literals[start + 1:stop - 1].strip() in string_spellings("checkupdates")

    start, stop = global_initializer(code, "var", "MANAGERS", location)
    managers = objects(*value_span(code, start, stop, location))
    pacman = unique([owner for owner in managers
                     if literals[slice(*member(owner, "id"))] in string_spellings("pacman")], location)
    check = unique([owner for owner in objects(*member(pacman, "check")) if checkupdates(owner)], location)
    start, stop = member(check, "timeout")
    if not re.fullmatch(r"[1-9][0-9]*", code[start:stop]):
        raise Refused(f"locator={location} expected-positive-seconds")
    return replace_value(text, code, start, stop, "1", location)


def prepare_updates_control(name, sandbox):
    depth, parts = control_sandbox(sandbox, "updates")
    state = (*parts, "home", ".local", "state", "vgshell", "updates-smoke")
    if name == "package-timeout":
        mutate_file(depth, (*state, "pkg-short-timeout"), "shell/Core/PackageManagers.js", updates_timeout)
    elif name == "package-log":
        package_log = Path("/", *state, "pacman.log")
        info = package_log.lstat()
        if package_log.resolve(strict=True) != package_log or not stat.S_ISREG(info.st_mode) or not owned(info):
            raise Refused("unsafe-path=updates-package-log")
        module = (*parts, "home", ".config", "vgshell", "plugins", "vgs.updates")
        edit = Binding("Service.qml", "Item", "packageLogPath", json.dumps(str(package_log)), "root")
        apply_tree_edits(depth, module, (edit,))
    else:
        edit = ReturnedObjectProperty("UpdatesLogic.js", None, "widgetView", "hidden",
                                      'hideWhenCurrent === true && state !== "checking"')
        apply_tree_edits(depth, (*state, "hiding-plugin"), (edit,))


def prepare_network_control(name, sandbox):
    protected_depth, parts = control_sandbox(sandbox, "network")
    if name == "popup-close-first":
        source = "SummonPopup.qml"
        edit = AssignmentStatement(source, "PopupWindow", "requestDismiss", "closing",
                                   "slot.closeInstance();", "popup", after=True)
        device, inode = mutate_file(
            protected_depth, (*parts, "repo", "shell", "Hosts"), source, partial(apply_edits, (edit,)),
            derived_name="SummonPopupCloseFirst.qml",
        )
        print(f"{device}:{inode}")
        return
    edits = NETWORK_CONTROLS.get(name)
    if edits is None:
        raise Refused(f"network-control=unknown name={name}")
    apply_tree_edits(protected_depth, (*parts, "home", ".config", "vgshell", "plugins", "vgs.network"), edits)


AI_USAGE_PLUGIN = "shell/plugins/vgs.ai-usage/"
AI_USAGE_BACKEND = AI_USAGE_PLUGIN + "backend/usage.js"
AI_USAGE_WIDGET = AI_USAGE_PLUGIN + "Widget.qml"
AI_USAGE_PANEL = AI_USAGE_PLUGIN + "Panel.qml"
AI_USAGE_SLOT = "shell/Hosts/SettingsGearControl/PluginSlot.qml"
AI_USAGE_SETTINGS = ".config/vgshell/plugins/vgs.settings/Steps.js"
AI_USAGE_CONTROLS = {
    "shown-widget": (
        Binding(AI_USAGE_WIDGET, "BarWidget", "visible", "true", "root"),
        Binding(AI_USAGE_WIDGET, "BarWidget", "implicitWidth", "item.implicitWidth", "root"),
    ),
    "accent-progress": (Binding(AI_USAGE_PANEL, "ProgressBar", "tone", None),),
    "whole-height": (
        Binding(AI_USAGE_PANEL, "Item", "heightCap",
                "output === null ? Theme.size.panel.maxHeight : output.height", "root"),
    ),
    "hidden-calendar": (
        Binding(AI_USAGE_PANEL, "Loader", "visible", "false", binding_reference=("visible", "root.calendarOpen")),
    ),
    "reading-panel": (PrependStatement(AI_USAGE_PANEL, "Item", "open", "refresh();", "root"),),
    "unwritten-hide": (Initializer(AI_USAGE_PANEL, "Item", "hide", "reply", '"ok"'),),
    "copied-slot-import": (RelativeImport(AI_USAGE_SLOT, "KeyNavLogic", "../../Ui/foundation/KeyNavLogic.js"),),
    "pageless-gear": (
        Initializer(AI_USAGE_SLOT, "FocusScope", "openSettingsPage", "shown",
                    'Plugins.route("summon", "window", Registry.managerId, "{}", null)'),
    ),
    "writing-credentials": (
        ReturnStatement(AI_USAGE_BACKEND, None, "claudeCredentials",
                        'fs.writeFileSync(path.join(directory, ".credentials.json"), file.text);', before=True),
    ),
    "zero-usage": (
        IfBody(AI_USAGE_BACKEND, None, "readClaude", "reply.status",
               'return { state: "ok", email, windows: [{ name: "five_hour", usedPercent: 0, resetsAt: null }] };',
               condition_comparison=("!==", 200)),
    ),
    "planted-gateway": (
        ReturnStatement(AI_USAGE_BACKEND, None, "read",
                        'accounts.push({ id: "gateway-planted", provider: "gateway", email: "", state: "ok", '
                        'windows: [{ name: "credits", usedPercent: 25, resetsAt: null }], credits: null, '
                        'details: { gateway: { balance: 75, totalUsed: 25 } } });', before=True),
    ),
    "dead-check-now": (Binding(AI_USAGE_PANEL, "Button", "onClicked", "{}", "refreshButton"),),
    "absent-identity-spacing": (
        Binding(AI_USAGE_PANEL, "Label", "bottomPadding", "0", binding_reference=("text", "entry.account")),
    ),
    "absent-check-age": (Binding(AI_USAGE_PANEL, "Label", "text", '""', binding_reference=("text", "root.checked")),),
    "hidden-api-chip": (Binding(AI_USAGE_PANEL, "Badge", "visible", "false", binding_reference=("visible", "entry.api")),),
    "absent-codex-logo": (
        Binding(AI_USAGE_PANEL, "Image", "source",
                'entry.provider === "codex" ? "" : View.logo(entry.provider, Theme.color.text, providerLogo.sourceSize.width)',
                "providerLogo"),
    ),
    "keys-on-details": tuple(replace(edit, file=AI_USAGE_SETTINGS) for edit in SETTINGS_KEYS_ON_DETAILS),
}
AI_USAGE_ORIGINS = {"claude": "ORIGIN", "gateway": "GATEWAY_ORIGIN"}


def prepare_ai_usage_control(name, sandbox):
    protected_depth, parts = control_sandbox(sandbox, "ai-usage")
    edits = AI_USAGE_CONTROLS[name]
    leaf = "home" if name == "keys-on-details" else "repo"
    apply_tree_edits(protected_depth, (*parts, leaf), edits)


def prepare_ai_usage_origin(provider, sandbox, port):
    protected_depth, parts = control_sandbox(sandbox, "ai-usage")
    if not re.fullmatch(r"[1-9][0-9]{0,4}", port) or int(port) > 65535:
        raise Refused("ai-usage-origin=invalid-port")
    local_origin = json.dumps(f"http://127.0.0.1:{port}")
    edit = GlobalInitializer(AI_USAGE_BACKEND, AI_USAGE_ORIGINS[provider], local_origin)
    apply_tree_edits(protected_depth, (*parts, "repo"), (edit,))


JARVIS_PLUGIN = "shell/plugins/vgs.jarvis/"
JARVIS_CONSOLE = JARVIS_PLUGIN + "Console.qml"
JARVIS_HISTORY = JARVIS_PLUGIN + "ConsoleHistory.qml"
JARVIS_SERVICE = JARVIS_PLUGIN + "Service.qml"
JARVIS_BUBBLE = JARVIS_PLUGIN + "Bubble.qml"
JARVIS_BOX = JARVIS_PLUGIN + "OverlayCard.qml"
BUBBLE_WORDS = 'state === null || hidden || !voiceMuted || hold !== null ? ""\n        : '
JARVIS_ROW_CONTROLS = {
    "jarvis-bubble-one-output": AddBinding(
        JARVIS_PLUGIN + "Widget.qml", "BarWidget", "visible",
        'bar === null || bar.screen === null || bar.screen.name !== "SMOKE-JARVIS"', "id", "root",
    ),
    "jarvis-bubble-geometry": Binding(
        JARVIS_BUBBLE, "Item", "y", "root.centreY - root.orbRadius - root.look.layout.gap", "overlay",
    ),
    "jarvis-bubble-console": Binding(JARVIS_BUBBLE, "Item", "covered", "false", "root"),
    "jarvis-bubble-console-drag": Binding(
        JARVIS_SERVICE, "Timer", "running", 'root.placementKey !== "" && !root.consoleReading\n'
        '            && (root.consoleKey !== root.placementKey || root.consoleFailure !== "")',
        parent_id="root", binding_reference=("repeat", "true"),
    ),
    "jarvis-bubble-focus": Binding(
        JARVIS_BUBBLE, "Item", "wanted", "service !== null && screen !== null\n"
        "        && service.bubbleWanted && service.callPlaced && (menuOpened || true)", "root",
    ),
    "jarvis-bubble-words": Binding(
        JARVIS_BUBBLE, "Item", "answerText", BUBBLE_WORDS +
        'false && caption.role === "assistant" && caption.gen === state.gen ? caption.text : ""', "root",
    ),
    "jarvis-bubble-role": Binding(
        JARVIS_BUBBLE, "Item", "answerText", BUBBLE_WORDS +
        'caption !== null && caption.gen === state.gen ? caption.text : ""', "root",
    ),
    "jarvis-bubble-lines": Binding(JARVIS_BOX, "Words", "window", "box.look.words.lines + 1", "words"),
    "jarvis-bubble-head": Binding(
        JARVIS_PLUGIN + "Words.qml", "Item", "y", "index * root.lineBox + root.lift", "slot",
    ),
    "jarvis-bubble-generation": Binding(
        JARVIS_BUBBLE, "Item", "answerText", BUBBLE_WORDS +
        'caption !== null && caption.role === "assistant" && true ? caption.text : ""', "root",
    ),
    "jarvis-bubble-look": Binding(JARVIS_PLUGIN + "ParticleOrb.qml", "Item", "tone", "look.state.idle", "root"),
    "jarvis-bubble-idle-stop": Binding(JARVIS_BUBBLE, "RowButton", "visible", "true", "stop"),
    "jarvis-bubble-approval-key": CallArgument(
        JARVIS_SERVICE, "Item", "onShellChanged", "shell.shortcut.register", "() => {}",
        "root", argument_index=2, first_argument="confirm",
    ),
    "jarvis-bubble-approval-button": Binding(JARVIS_BOX, "Answer", "onClicked", "void box.hold", "confirm"),
    "jarvis-bubble-approval-cancel": Binding(JARVIS_BOX, "Answer", "onClicked", "void box.hold", "cancel"),
    "jarvis-bubble-approval-shown": CallArgument(
        JARVIS_SERVICE, "Item", "shownApproval", "send", "void hold", "root", in_function=True, replace_call=True,
    ),
    # The held question's words stay out of the Words view twice: the
    # bubble's words drop them while a request holds, and the box hands its
    # Words only an answer card's words. The control removes both.
    "jarvis-bubble-approval-caption": (
        Binding(
            JARVIS_BUBBLE, "Item", "answerText", 'state === null || hidden || !voiceMuted ? ""\n        : '
            'caption !== null && caption.role === "assistant" && caption.gen === state.gen ? caption.text : ""', "root",
        ),
        Binding(JARVIS_BUBBLE, "OverlayCard", "answerText", "root.answerText", "textCard"),
    ),
    "jarvis-bubble-approval-role": Binding(JARVIS_BOX, "Answer", "variant", '"secondary"', "cancel"),
    "jarvis-bubble-approval-order": AddBinding(
        JARVIS_BOX, "Row", "layoutDirection", "Qt.RightToLeft", "id", "answerButtons",
    ),
    "jarvis-bubble-approval-bindings": (
        AddBinding(
            JARVIS_BOX, "Column", "filePrompt", 'box.hold !== null && box.hold.purpose === "action"\n'
            '                && (box.hold.tool === "apps.open" || box.hold.tool.startsWith("files.") || box.hold.tool === "harness.files")',
            "prompt", "approvalText", declaration="readonly property bool",
        ),
        AddBinding(JARVIS_BOX, "Column", "lines", r'box.hold === null ? [] : box.hold.text.split("\n")',
                   "filePrompt", "approvalText", declaration="readonly property var"),
        Binding(JARVIS_BOX, "Column", "prompt", None, "approvalText"),
        # Every binding that reads the record it replaces answers without it,
        # so the shell log holds only the two bindings' own warnings.
        Binding(JARVIS_BOX, "Column", "nameShort", "false", "approvalText"),
        Binding(JARVIS_BOX, "Column", "hasMore", "false", "approvalText"),
        Binding(JARVIS_BOX, "Column", "pathSays", "false", "approvalText"),
        Binding(JARVIS_BOX, "Column", "scope", '""', "approvalText"),
        Binding(JARVIS_BOX, "Column", "details", '""', "approvalText"),
        Binding(
            JARVIS_BOX, "Column", "text", r'question.text + (filePrompt ? "\n" + (fullPath.visible ? fullPath.text : "")'
            '\n            ' + r'+ (lines.length > 2 ? "\n" + (payload.visible ? payload.text : "") : "") : "")',
            "approvalText",
        ),
        Binding(JARVIS_BOX, "Label", "text",
                'approvalText.filePrompt ? approvalText.lines[0] : box.hold === null ? "" : box.hold.text', "question"),
        Binding(JARVIS_BOX, "Label", "text", '""', "questionMore"),
        Binding(JARVIS_BOX, "Label", "text", 'approvalText.filePrompt ? approvalText.lines[1] : ""', "fullPath"),
        Binding(JARVIS_BOX, "Label", "text", r'approvalText.filePrompt ? approvalText.lines.slice(2).join("\n") : ""', "payload"),
        Binding(JARVIS_BOX, "Label", "visible", 'approvalText.filePrompt && text !== ""', "fullPath"),
        Binding(JARVIS_BOX, "Label", "visible", 'approvalText.filePrompt && text !== ""', "payload"),
    ),
    "jarvis-bubble-lost-host": (
        Binding(JARVIS_BUBBLE, "Item", "presented", "wanted && overlayFits", "root"),
        Binding(JARVIS_BUBBLE, "Item", "capturePresented", "presented && !hidden && orbFits", "root"),
    ),
    "jarvis-bubble-held-layer": (
        AddBinding(JARVIS_BUBBLE, "Item", "held", "false", "shown", "root", declaration="property bool"),
        AddBinding(JARVIS_BUBBLE, "Item", "onRestChanged", "if (rest > 0) held = true", "held", "root"),
        Binding(JARVIS_BUBBLE, "Item", "shown", "wanted || rest > 0 || held", "root"),
    ),
    "jarvis-console-duplex": Binding(JARVIS_CONSOLE, "FocusScope", "speechOnly", "false", "root"),
    "jarvis-console-no-summon": Initializer(JARVIS_SERVICE, "Item", "summonConsole", "reply", '"ok"'),
    "jarvis-console-no-send": CallStatement(JARVIS_SERVICE, "Item", "say", "send", object_id="root"),
    "jarvis-console-focus": Binding(JARVIS_CONSOLE, "FocusScope", "composerFocus", "historyButton", "root"),
    "jarvis-console-history": Binding(JARVIS_CONSOLE, "FocusScope", "historyShown", "false", "root"),
    "jarvis-console-stop": CallArgument(
        JARVIS_HISTORY, "Column", "taskAction", "shell.ipc.call", "values.taskList[0].id", "root",
        in_function=True, argument_index=1,
    ),
    "jarvis-console-audit": Binding(JARVIS_CONSOLE, "FocusScope", "auditRows", "[]", "root"),
    "jarvis-console-groups": ObjectType(JARVIS_HISTORY, "GroupList", "Column", "groupRows"),
    "jarvis-keys-no-home": CallStatement(
        JARVIS_SERVICE, "Item", "onShellChanged", "shell.shortcut.register", object_id="root",
        nested=True, in_binding=True, first_argument="home",
    ),
    "jarvis-keys-unavailable-stop": CallArgument(
        JARVIS_SERVICE, "Item", "onShellChanged", "shell.shortcut.register", '() => { lifetime = { kind: "stopped" }; }',
        "root", argument_index=2, first_argument="stop",
    ),
    "jarvis-keys-stop-to-talk-up": PrependStatement(
        JARVIS_SERVICE, "Item", "sendIntent", 'if (name === "stop") name = "talk-up";', "root",
    ),
    "jarvis-keys-no-release": CallArgument(
        JARVIS_SERVICE, "Item", "onShellChanged", "shell.shortcut.register", "() => {}",
        "root", argument_index=3, first_argument="talk",
    ),
}


def prepare_jarvis_row_control(name, tree):
    mutation = JARVIS_ROW_CONTROLS.get(name)
    if mutation is None:
        raise Refused(f"jarvis-row-control=unknown name={name}")
    world = canonical_parts(os.environ.get("VGSHELL_WORLD_ROOT", ""))
    parts = canonical_parts(tree)
    prefix = "tree-jarvis-" + name.split("-", 2)[1] + "-"
    if (not world or parts[:-2] != (*world, "tmp") or not parts[-2].startswith("vgshell-smoke.")
            or not parts[-1].startswith(prefix)):
        raise Refused("unsafe-path=jarvis-row-control-layout")
    edits = mutation if isinstance(mutation, tuple) else (mutation,)
    apply_tree_edits(len(world), parts, edits)


def elevenlabs_origin(origin, text):
    code = blank_comments(text, literals=False)
    location = "JavaScript.ROWS.elevenlabs.base"
    start, stop = global_initializer(code, "const", "ROWS", location)
    frozen = re.compile(rf"{dotted_name('Object.freeze')}\s*\(\s*\{{").match(code, start, stop)
    if frozen is None:
        raise Refused(f"locator={location} expected-frozen-rows")
    opening = frozen.end() - 1
    closing = delimiter_end(code, opening, stop, location)
    if re.fullmatch(r"\s*\)\s*", code[closing + 1:stop]) is None:
        raise Refused(f"locator={location} expected-frozen-rows")
    start, stop, keyed = object_member(code, opening, closing, "elevenlabs", location)
    if not keyed or code[start] != "{" or delimiter_end(code, start, stop, location) != stop - 1:
        raise Refused(f"locator={location} expected-provider-row")
    start, stop, _ = object_member(code, start, stop - 1, "base", location, keyed_only=True)
    if text[start:stop] not in string_spellings("https://api.elevenlabs.io"):
        raise Refused(f"locator={location} expected-stock-origin")
    return replace_value(text, code, start, stop, json.dumps(origin), location)


def prepare_jarvis_elevenlabs_origin(sandbox, port):
    depth, parts = control_sandbox(sandbox, "jarvis-elevenlabs-origin")
    if not re.fullmatch(r"[1-9][0-9]{0,4}", port) or int(port) > 65535:
        raise Refused("jarvis-elevenlabs-origin=invalid-port")
    mutate_file(depth, (*parts, "repo"), JARVIS_PLUGIN + "backend/Providers.js",
                partial(elevenlabs_origin, f"http://127.0.0.1:{port}"))


JARVIS_STRICT = re.compile(r"""(?:\#![^\r\n]*(?:\r\n|\n))?\s*(?P<quote>['"])use strict(?P=quote)\s*;""")


def check_owned_record(record, location):
    try:
        entry = os.lstat(record)
    except FileNotFoundError:
        return
    if not stat.S_ISREG(entry.st_mode) or entry.st_nlink != 1 or not owned(entry):
        raise Refused(f"unsafe-path={location}")


def gate_daemon_paths(file, gate, seen):
    target = canonical_parts(file)
    gate_parts, seen_parts = canonical_parts(gate), canonical_parts(seen)
    if not gate_parts or not seen_parts or gate_parts[:-1] != seen_parts[:-1]:
        raise Refused("unsafe-path=jarvis-gate-records")
    arena = gate_parts[:-1]
    producer = (gate_parts[-1], seen_parts[-1])
    world_name = os.environ.get("VGSHELL_WORLD_ROOT")
    if world_name:
        world = canonical_parts(world_name)
        if not world or not arena or arena[:-1] != (*world, "tmp") or not arena[-1].startswith("vgshell-smoke."):
            raise Refused("unsafe-path=jarvis-gate-smoke-layout")
        if len(target) <= len(arena) or target[:len(arena)] != arena:
            raise Refused("unsafe-path=jarvis-gate-target")
        product, *file_parts = target[len(arena):]
        if tuple(file_parts) != (*Path(JARVIS_PLUGIN).parts, "backend", "jarvisd.js"):
            raise Refused("unsafe-path=jarvis-gate-target")
        if product == "repo":
            scene = re.fullmatch(r"(jarvis-console-(?:dark|light|rounded|catalog-[a-z0-9][a-z0-9-]*)-startup)-gate",
                                 producer[0])
            if scene is None or producer[1] != scene.group(1) + "-seen":
                raise Refused("unsafe-path=jarvis-gate-scene-records")
        elif not (product.startswith("tree-jarvis-keys-")
                  and producer == ("jarvis-key-startup-gate", "jarvis-key-startup-seen")):
            raise Refused("unsafe-path=jarvis-gate-key-records")
        protected_depth = len(world)
    else:
        home = canonical_parts(os.environ.get("HOME", ""))
        if len(home) < 2 or home[-1] != "home" or not home[-2].startswith("jv-"):
            raise Refused("unsafe-path=jarvis-gate-suite-home")
        world = home[:-1]
        if (len(arena) != len(world) + 3 or arena[:len(world)] != world
                or arena[-3] != "daemon-copies" or arena[-1] != "backend"
                or target != (*arena, "jarvisd.js")
                or producer not in (("mapped-output", "mapped-seen.jsonl"), ("hello-gate", "hello-seen"))):
            raise Refused("unsafe-path=jarvis-gate-suite-layout")
        protected_depth = len(world)
    for record in (gate, seen):
        check_owned_record(record, "jarvis-gate-record-owner-or-type")
    return protected_depth, target


def jarvis_entry_function(code, name):
    top = [block for block in blocks(code, strict=True) if block.parent.parent is None]
    openings = {match.end() - 1 for match in ELSE_BLOCK.finditer(code)}
    location = f"JavaScript.entry-else.{name}"
    matches = [
        function
        for scope in top if scope.open_at in openings
        for function in direct_functions(
            code, scope, name, location, javascript_declarations(code, scope.open_at + 1, scope.close_at, location),
        )
    ]
    function, _, _ = unique(matches, location)
    return function, location


def gate_daemon_text(gate, seen, text):
    code = blank_comments(text, literals=False)
    directive = JARVIS_STRICT.match(blank_comments(text))
    if directive is None:
        raise Refused("locator=JavaScript.directive-use-strict matches=0")
    writer, location = jarvis_entry_function(code, "write")
    guard, start, stop, location = matching_if(text, code, writer, location, "process.stdout.write")
    result = replace_located_if_body(text, code, writer, guard, start, stop, location, "fixtureWrite(wire);", True)
    fixture = r"""
const fixtureFs = require("node:fs");
const fixtureGate = GATE_PATH;
const fixtureSeen = SEEN_PATH;
const fixturePending = [];
const fixtureTimer = setInterval(() => {
    if (!fixtureFs.existsSync(fixtureGate)) return;
    while (fixturePending.length) process.stdout.write(fixturePending.shift() + "\n");
}, 10); // Wait for the row's explicit gate, not a startup delay.
process.stdin.once("end", () => clearInterval(fixtureTimer));
function fixtureWrite(wire) {
    fixtureFs.appendFileSync(fixtureSeen, wire + "\n");
    fixturePending.push(wire);
}
"""
    # Interpolate only the two fixed source tokens, once, with path literals.
    paths = {"GATE_PATH": gate, "SEEN_PATH": seen}
    fixture = re.sub(r"\b(?:GATE_PATH|SEEN_PATH)\b", lambda token: json.dumps(paths[token.group()]), fixture)
    return result[:directive.end()] + fixture + result[directive.end():]


def prepare_jarvis_gate(file, gate, seen):
    protected_depth, target = gate_daemon_paths(file, gate, seen)
    mutate_file(protected_depth, target[:-1], target[-1], partial(gate_daemon_text, gate, seen))


SCRIPTED_FIXTURE = "scripted-fixture.js"
SCRIPTED_ENGINE = "ChainedEngine.js"
SCRIPTED_DAEMON = "jarvisd.js"
SCRIPTED_DAEMON_TREES = ("tree-jarvis-typing-", "tree-jarvis-keys-", "tree-jarvis-console-", "tree-open-split-")
SCRIPTED_ENGINE_TREES = (*SCRIPTED_DAEMON_TREES, "tree-jarvis-bubble-")


def scripted_smoke_path(world_name, target, filename, trees, operation, *, allow_repo=True):
    world = canonical_parts(world_name)
    relative = target[len(world):]
    suffix = (*Path(JARVIS_PLUGIN).parts, "backend", filename)
    if (not world or target[:len(world)] != world or relative[3:] != suffix
            or relative[0] != "tmp" or not relative[1].startswith("vgshell-smoke.")
            or not ((allow_repo and relative[2] == "repo") or relative[2].startswith(trees))):
        raise Refused(f"unsafe-path={operation}-smoke-layout")
    return len(world), target


def scripted_path(file, filename, operation):
    target = canonical_parts(file)
    smoke_world = os.environ.get("VGSHELL_WORLD_ROOT")
    if smoke_world:
        trees = SCRIPTED_DAEMON_TREES if filename == SCRIPTED_DAEMON else SCRIPTED_ENGINE_TREES
        return scripted_smoke_path(smoke_world, target, filename, trees, operation)
    world = canonical_parts(os.environ.get("JARVIS_TEST_ROOT", ""))
    relative = target[len(world):]
    daemon_copy = len(relative) == 4 and relative[0] == "daemon-copies"
    file_tools_copy = filename == SCRIPTED_DAEMON and len(relative) == 3 and relative[0].startswith("plugin-")
    if (not world or not world[-1].startswith("jv-") or target[:len(world)] != world
            or not (daemon_copy or file_tools_copy) or relative[-2:] != ("backend", filename)):
        raise Refused(f"unsafe-path={operation}-suite-layout")
    return len(world), target


def scripted_driver(text):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    location = "JavaScript.DRIVERS.Object.freeze"
    declaration = re.compile(rf"const\s+DRIVERS\s*=\s*{dotted_name('Object.freeze')}\s*\(\s*\{{")
    starts = depth_tokens(code, 0, len(code), location, DECLARATION_TOKENS)
    registry = unique([
        match for token in starts if token.group() == "const" and
        (match := declaration.match(code, token.start())) is not None
    ], location)
    opening = registry.end() - 1
    closing = delimiter_end(code, opening, len(code), location)
    if re.compile(r"\s*\)\s*;").match(code, closing + 1) is None:
        raise Refused(f"locator={location} expected-frozen-object")
    properties = comma_separated_spans(code, opening, closing, location)
    key = re.compile(r"""\s*(?:(?P<quote>["'])(?P<string>[^"'\r\n]+)(?P=quote)|(?P<identifier>[\w$]+))\s*:""")
    names = {}
    for left, right in properties:
        if right == closing and not code[left:right].strip():
            continue
        match = key.match(literals, left, right)
        if match is None:
            raise Refused(f"locator={location} expected-direct-property")
        name = match.group("string") or match.group("identifier")
        entry = match.start("quote") if match.group("quote") else match.start("identifier")
        names.setdefault(name, []).append(entry)
    if "scripted" in names:
        raise Refused(f"locator={location}.scripted already-present")
    at = unique(names.get("openai-chat", []), f"{location}.openai-chat")
    return text[:at] + 'scripted: require("./scripted-fixture.js").driver, ' + text[at:]


def scripted_engine_text(mode, text):
    fixture = "./" + SCRIPTED_FIXTURE
    encoded = json.dumps(fixture)
    if mode == "ready":
        mutation = AssignmentStatement(SCRIPTED_ENGINE, None, "create.judge", "plan",
                                       f"require({encoded}).readyPlan()", source_call="select")
        return scripted_driver(replace_assignment_statement(text, mutation))
    if mode != "chained":
        raise Refused("scripted-engine=unknown-mode")
    mutation = AssignmentStatement(SCRIPTED_ENGINE, None, "create.judge", "plan",
                                   f"require({encoded}).plan()", source_call="readyPlan", source_module=fixture)
    return replace_assignment_statement(text, mutation)


def prepare_scripted_engine(file, mode):
    protected_depth, target = scripted_path(file, SCRIPTED_ENGINE, "scripted-engine")
    mutate_file(protected_depth, target[:-1], target[-1], partial(scripted_engine_text, mode),
                siblings=(SCRIPTED_FIXTURE,))


def framed_read_loop(code, reader, location):
    tries = {match.end() - 1 for match in TRY_BLOCK.finditer(code, reader.open_at + 1, reader.close_at)}
    header = re.compile(rf"\s*const\s+line\s+of\s+{dotted_name('framed.lines')}\s*")
    loops = []
    for body in reader.children:
        if body.open_at not in tries:
            continue
        openings = {opening for kind, begin, end, opening in braced_controls(code, body, location)
                    if kind == "for" and header.fullmatch(code, begin, end) is not None}
        loops.extend(child for child in body.children if child.open_at in openings)
    return unique(loops, location)


def scripted_read_loop(code):
    reader, owner = jarvis_entry_function(code, "read")
    location = f"{owner}.framed-lines"
    return framed_read_loop(code, reader, location), location


def first_hello_statement(code, loop, pattern, location):
    openings = {opening for kind, begin, end, opening in braced_controls(code, loop, location)
                if kind == "if" and code[begin:end].strip() == "first"}
    return unique([
        (child, match)
        for child in loop.children if child.open_at in openings
        for match in direct_matches(code, child, pattern, location)
    ], location)


def direct_matches(code, scope, pattern, location, operands=None):
    starts = statement_starts(scope, direct_tokens(code, scope), statement_blocks(code, scope, location))
    source = code if operands is None else operands
    return [match for at in starts if (match := pattern.match(source, at, scope.close_at)) is not None]


def object_call(code, scope, head, location, *, required=True):
    opening = head.end() - 1
    closing = delimiter_end(code, opening, scope.close_at, location)
    record = re.compile(r"\s*\{").match(code, opening + 1, closing)
    if record is None:
        if not required:
            return None
        raise Refused(f"locator={location} expected-call-object")
    first = record.end() - 1
    stop = delimiter_end(code, first, closing, location)
    if (re.fullmatch(r"\s*,?\s*", code[stop + 1:closing]) is None
            or re.compile(r"\s*;").match(code, closing + 1, scope.close_at) is None):
        if not required:
            return None
        raise Refused(f"locator={location} expected-call-object")
    return first, stop


def wire_object(code, literals, scopes, callee, wire_type, location, *, guarded=False):
    guard = r"if\s*\(\s*!\s*ending\s*\)\s*" if guarded else ""
    pattern = re.compile(rf"\s*{guard}(?P<call>{dotted_name(callee)})\s*\(")
    matches = []
    for scope in scopes:
        for head in direct_matches(code, scope, pattern, location):
            record = object_call(code, scope, head, location, required=False)
            if record is None:
                continue
            first, stop = record
            member = object_member(code, first, stop, "type", location, required=False)
            if member is not None and member[2] and literals[member[0]:member[1]] in (f'"{wire_type}"', f"'{wire_type}'"):
                matches.append((head.start("call"), first, stop))
    return unique(matches, location)


def scripted_separator(text, scope, start):
    line = text.rfind("\n", scope.open_at, start) + 1
    indent = text[line:start]
    newline = "\r\n" if text[line - 2:line] == "\r\n" else "\n"
    return " " if indent.strip() else newline + indent


def scripted_intent_block(code, literals, loop, location):
    condition = re.compile(rf"""\s*{dotted_name('message.type')}\s*===\s*(?P<quote>['"])intent(?P=quote)\s*""")
    openings = {opening for kind, start, stop, opening in braced_controls(code, loop, location)
                if kind == "if" and condition.fullmatch(literals, start, stop)}
    return unique([child for child in loop.children if child.open_at in openings], location)


def key_records_text(intents, downs, text):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    reader, owner = jarvis_entry_function(code, "read")
    entry = reader.parent
    location = f"{owner}.framed-lines.intent"
    loop = framed_read_loop(code, reader, location)
    intent = scripted_intent_block(code, literals, loop, location)
    identity_call = re.compile(r"\s*(?P<name>intentIdentity)\s*\(\s*message\s*\)\s*;")
    identity = unique(direct_matches(code, intent, identity_call, location), location + ".intentIdentity")

    location = "JavaScript.entry-else.Session"
    original = re.compile(rf"\s*(?P<name>const)\s+Session\s*=\s*{dotted_name('Protocol.Session')}\s*;")
    session = unique(direct_matches(code, entry, original, location), location)
    if direct_matches(code, entry, re.compile(r"\s*const\s+reduceKeyEvent\s*="), location):
        raise Refused(f"locator={location} key-recorder-already-present")

    raw = f'fs.appendFileSync({json.dumps(str(intents))}, JSON.stringify(message.intent) + "\\n");'
    reduction = dedent(r"""
        const reduceKeyEvent = Session.reduce;
        Session.reduce = (state, event, restart) => {
            const result = reduceKeyEvent(state, event, restart);
            if (event.type === "talk-down") {
                const after = result.state;
                const row = { at: event.at, bound: Session.TOGGLE_DEBOUNCE_MS,
                    accepted: after.input.kind === "held" && after.input.since === event.at,
                    ignored: result.effects.length === 0 && JSON.stringify(after) === JSON.stringify(state) };
                fs.appendFileSync(RECEIPTS, JSON.stringify(row) + "\n");
            }
            return result;
        };
    """).strip().replace("RECEIPTS", json.dumps(str(downs)))
    separator = scripted_separator(text, entry, session.start("name"))
    edits = (
        (identity.end(), scripted_separator(text, intent, identity.start("name")) + raw),
        (session.end(), separator + reduction.replace("\n", separator)),
    )
    for at, addition in sorted(edits, reverse=True):
        text = text[:at] + addition + text[at:]
    return text


def prepare_key_records(file):
    protected_depth, target = scripted_smoke_path(
        os.environ.get("VGSHELL_WORLD_ROOT", ""), canonical_parts(file), SCRIPTED_DAEMON,
        ("tree-jarvis-keys-",), "scripted-key-records", allow_repo=False,
    )
    gates = Path("/", *target[:protected_depth + 2], "jarvis-key-gates")
    try:
        info = gates.lstat()
    except FileNotFoundError:
        pass  # The scripted port creates this directory when it starts.
    else:
        if not stat.S_ISDIR(info.st_mode) or not owned(info):
            raise Refused("unsafe-path=jarvis-key-record-directory")
    intents = gates / "received-intents.jsonl"
    downs = gates / "reducer-downs.jsonl"
    for record in (intents, downs):
        check_owned_record(record, "jarvis-key-record-owner-or-type")
    mutate_file(protected_depth, target[:-1], target[-1], partial(key_records_text, intents, downs),
                siblings=(SCRIPTED_FIXTURE,))


SCRIPTED_MEDIA = "Object.assign(runner.ports, { capture: scripted.capture, brain: scripted.brain, playback: scripted.playback });"


def instrument_daemon_text(gates, engine, indicator, text):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    snapshot, owner = jarvis_entry_function(code, "snapshot")
    location = f"{owner}.snapshot-event"
    at, first, stop = wire_object(code, literals, (snapshot,), "runner.dispatch", "snapshot", location)
    start, end, keyed = object_member(code, first, stop, "engine", location + ".engine")
    if not keyed or re.fullmatch(rf"{dotted_name('engine.engine')}\s*\(\s*\)", code[start:end]) is None:
        raise Refused(f"locator={location}.engine expected-engine-call")
    loop, owner = scripted_read_loop(code)
    pattern = re.compile(rf"\s*(?P<name>{dotted_name('audio.playbackSource')})\s*=\s*{dotted_name('engine.playbackSource')}\s*;")
    body, anchor = first_hello_statement(code, loop, pattern, f"{owner}.audio.playbackSource")
    installation = (
        'const scripted = require("./scripted-fixture.js").ports(' + json.dumps(gates)
        + ', engine, () => runner.state, event => runner.dispatch(event));',
        "runner.ports.speech = scripted.speech;",
        SCRIPTED_MEDIA,
    )
    separator = scripted_separator(text, body, anchor.start("name"))
    edits = [(anchor.end(), anchor.end(), separator + separator.join(installation)), (start, end, json.dumps(engine))]
    if indicator == "typing":
        # The row checks the nested socket before supplying its absolute path.
        # J09 otherwise gives the daemon neither a display nor any input tools.
        environment = re.compile(r"\s*(?P<name>const\s+environment)\s*=\s*hyprctlEnvironment\s*\(\s*\)\s*;")
        body, declaration = first_hello_statement(code, loop, environment, f"{owner}.input.environment")
        display = 'process.env.WAYLAND_DISPLAY = fs.readFileSync(' + json.dumps(str(Path(gates) / "socket")) + ', "utf8");'
        at = declaration.start("name")
        edits.append((at, at, display + scripted_separator(text, body, at)))
        driver = ('require(path.join(process.argv[3], "scripts/fixtures/jarvis/desktop-driver.js")).drive('
                  + json.dumps(gates) + ', runner, router);')
        edits[0] = (anchor.end(), anchor.end(), separator + separator.join(installation + (driver,)))
    if indicator == "synthetic":
        statement = 'runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });'
        edits.append((at, at, statement + scripted_separator(text, snapshot, at)))
    for start, stop, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[stop:]
    return text


def prepare_instrument(file, gates, engine, indicator):
    if engine not in ("chained", "duplex") or indicator not in ("synthetic", "mapped", "typing"):
        raise Refused("scripted-instrument=unknown-mode")
    protected_depth, target = scripted_path(file, SCRIPTED_DAEMON, "scripted-instrument")
    smoke = bool(os.environ.get("VGSHELL_WORLD_ROOT"))
    if indicator == "typing" and (not smoke or not target[protected_depth + 2].startswith("tree-jarvis-typing-")):
        raise Refused("unsafe-path=scripted-typing")
    gate_root = target[:protected_depth + (2 if smoke else 0)]
    gate_parts = canonical_parts(gates)
    if len(gate_parts) <= len(gate_root) or gate_parts[:len(gate_root)] != gate_root:
        raise Refused("unsafe-path=scripted-instrument-gates")
    # loads: scripts/fixtures/jarvis/scripted.js -- the instrument recipe copies the module beside the daemon
    fixture_source = Path(__file__).resolve().parents[1] / "fixtures/jarvis/scripted.js"
    mutate_file(protected_depth, target[:-1], target[-1], partial(instrument_daemon_text, gates, engine, indicator),
                companion=(SCRIPTED_ENGINE, partial(scripted_engine_text, "ready")),
                fixture=(SCRIPTED_FIXTURE, fixture_source.read_bytes()))


def arrow_body(code, start, stop, scopes, location):
    opening = BLOCK_BINDING_HEAD.match(code, start, stop)
    if opening is None or "=>" not in code[start:opening.end()]:
        raise Refused(f"locator={location} expected-arrow-body")
    return unique([child for parent in scopes for child in parent.children
                   if child.open_at == opening.end() - 1 and not code[child.close_at + 1:stop].strip()], location)


def console_data_text(text):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    loop, owner = scripted_read_loop(code)
    location = f"{owner}.console"
    audit_decl = re.compile(r"\s*const\s+auditFailures\s*=\s*")
    body, audit = first_hello_statement(code, loop, audit_decl, location + ".auditFailures")
    audit_end = statement_value_end(code, audit.end(), list(direct_tokens(code, body)), location, "initializer")
    audit_scope = arrow_body(code, audit.end(), audit_end, (body,), location + ".auditFailures")
    _, first, stop = wire_object(code, literals, (audit_scope,), "write", "audit-failures", location + ".auditFailures", guarded=True)
    audit_start, audit_stop, audit_keyed = object_member(code, first, stop, "rows", location + ".auditFailures")

    tasks_decl = re.compile(rf"\s*tasks\s*=\s*{dotted_name('TaskRunner.create')}\s*\(")
    tasks = unique(direct_matches(code, body, tasks_decl, location), location + ".TaskRunner.create")
    first, stop = object_call(code, body, tasks, location + ".TaskRunner.create")
    start, end, keyed = object_member(code, first, stop, "changed", location + ".TaskRunner.create")
    if not keyed:
        raise Refused(f"locator={location}.TaskRunner.create.changed expected-keyed-property")
    options = unique([child for child in body.children if child.open_at == first], location + ".TaskRunner.create.options")
    task_scope = arrow_body(code, start, end, (options,), location + ".TaskRunner.create.changed")
    scopes = statement_blocks(code, task_scope, location + ".TaskRunner.create.changed")
    _, first, stop = wire_object(code, literals, scopes, "write", "task-list", location + ".task-list")
    task_start, task_stop, task_keyed = object_member(code, first, stop, "rows", location + ".task-list")
    if audit_keyed or task_keyed:
        raise Refused(f"locator={location}.rows expected-shorthand")

    accept = re.compile(rf"""\s*(?P<name>const)\s+message\s*=\s*{dotted_name('Protocol.accept')}\s*\(\s*line\s*,\s*(?P<quote>['"])shell(?P=quote)\s*\)\s*;""")
    message = unique(direct_matches(code, loop, accept, location, literals), location + ".message")
    separator = scripted_separator(text, loop, message.start("name"))
    statements = (
        'if (message.type === "intent" && ["task-stop", "task-open"].includes(message.intent)) {',
        '    const rows = require("./scripted-fixture.js").consoleIntent(message);',
        '    write({ v: 1, type: "task-list", gen: runner.state.gen, revision: context.revision, rows });',
        "    continue;",
        "}",
    )
    edits = [
        (audit_start, audit_stop, 'rows: require("./scripted-fixture.js").consoleAudit()'),
        (task_start, task_stop, 'rows: require("./scripted-fixture.js").consoleTasks()'),
        (message.end(), message.end(), separator + separator.join(statements)),
    ]
    for start, stop, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[stop:]
    return text


def bubble_routes_text(old_gates, new_gates, text):
    code = blank_comments(text, literals=False)
    literals = blank_comments(text)
    loop, owner = scripted_read_loop(code)
    location = f"{owner}.bubble-routes"
    scripted = re.compile(r"""\s*const\s+scripted\s*=\s*require\s*\(\s*(?P<module>['"][^'"\r\n]*['"])\s*\)\s*\.\s*ports\s*\(""")
    hello, ports = first_hello_statement(code, loop, scripted, location + ".ports")
    if literals[slice(*ports.span("module"))] not in string_spellings("./" + SCRIPTED_FIXTURE):
        raise Refused(f"locator={location}.ports expected-fixture-module")
    intent = scripted_intent_block(code, literals, loop, location + ".intent")
    recorder = re.compile(rf"\s*{dotted_name('fs.appendFileSync')}\s*\(")
    record = unique(direct_matches(code, intent, recorder, location), location + ".intent-receipt")
    edits = []
    for call, scope, suffix in ((ports, hello, ""), (record, intent, "/received-intents.jsonl")):
        opening = call.end() - 1
        closing = delimiter_end(code, opening, scope.close_at, location)
        start, stop = comma_separated_spans(code, opening, closing, location)[0]
        start, stop = value_span(code, start, stop, location)
        if literals[start:stop] != json.dumps(old_gates + suffix):
            raise Refused(f"locator={location} expected-predecessor-path suffix={suffix!r}")
        edits.append((start, stop, json.dumps(new_gates + suffix)))
    for start, stop, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[stop:]
    return text


def prepare_bubble_routes(file, old_gates, new_gates):
    protected_depth, target = scripted_smoke_path(
        os.environ.get("VGSHELL_WORLD_ROOT", ""), canonical_parts(file), SCRIPTED_DAEMON,
        ("tree-jarvis-bubble-",), "bubble-routes", allow_repo=False,
    )
    sandbox = target[:protected_depth + 2]
    for path, leaf in ((old_gates, "jarvis-key-gates"), (new_gates, "jarvis-bubble-gates")):
        if canonical_parts(path) != (*sandbox, leaf):
            raise Refused(f"unsafe-path=bubble-routes-{leaf}")
        info = os.lstat(path)
        if not stat.S_ISDIR(info.st_mode) or not owned(info):
            raise Refused(f"unsafe-path=bubble-routes-{leaf}")
    mutate_file(protected_depth, target[:-1], target[-1], partial(bubble_routes_text, old_gates, new_gates),
                siblings=(SCRIPTED_FIXTURE,))


def prepare_console_data(file):
    protected_depth, target = scripted_smoke_path(
        os.environ.get("VGSHELL_WORLD_ROOT", ""), canonical_parts(file), SCRIPTED_DAEMON,
        ("tree-jarvis-console-",), "scripted-console-data",
    )
    mutate_file(protected_depth, target[:-1], target[-1], console_data_text, siblings=(SCRIPTED_FIXTURE,))


def scripted_port_fields(code, start, stop, location):
    opening = re.compile(r"\s*\{").match(code, start, stop)
    if opening is None:
        return None
    first = opening.end() - 1
    last = delimiter_end(code, first, stop, location)
    if code[last + 1:stop].strip():
        return None
    property_pattern = re.compile(r"\s*([\w$]+)\s*:\s*scripted\s*\.\s*\1\s*")
    fields = []
    for left, right in comma_separated_spans(code, first, last, location):
        if right == last and not code[left:right].strip():
            continue
        match = property_pattern.fullmatch(code, left, right)
        if match is None:
            return None
        fields.append(match.group(1))
    return sorted(fields)


def held_approvals_text(text):
    code = blank_comments(text, literals=False)
    loop, owner = scripted_read_loop(code)
    location = f"{owner}.scripted-media-ports"
    scopes = list(statement_blocks(code, loop, location))
    call_pattern = re.compile(rf"\s*(?P<callee>{dotted_name('Object.assign')})\s*\(")
    target = re.compile(rf"\s*{dotted_name('runner.ports')}\s*")
    matches = []
    approved_scopes = set()
    for scope in scopes:
        for at in statement_starts(scope, direct_tokens(code, scope), scopes):
            call = call_pattern.match(code, at, scope.close_at)
            if call is None:
                continue
            opening = call.end() - 1
            closing = delimiter_end(code, opening, scope.close_at, location)
            end = re.compile(r"\s*;").match(code, closing + 1, scope.close_at)
            args = comma_separated_spans(code, opening, closing, location)
            if len(args) > 2 and not code[args[-1][0]:closing].strip():
                args.pop()
            if end is None or len(args) != 2 or target.fullmatch(code, *args[0]) is None:
                continue
            fields = scripted_port_fields(code, *args[1], location)
            if fields == ["brain", "capture", "playback"]:
                matches.append((scope, call.start("callee"), end.end()))
            elif fields == ["approval", "release", "tools"]:
                approved_scopes.add(scope.open_at)
    scope, start, stop = unique(matches, location)
    if scope.open_at in approved_scopes:
        raise Refused(f"locator={location} unchanged")
    statement = "Object.assign(runner.ports, { approval: scripted.approval, tools: scripted.tools, release: scripted.release });"
    return text[:stop] + scripted_separator(text, scope, start) + statement + text[stop:]


def prepare_held_approvals(file):
    protected_depth, target = scripted_smoke_path(os.environ.get("VGSHELL_WORLD_ROOT", ""), canonical_parts(file),
                                                 "jarvisd.js", ("tree-jarvis-bubble-",), "held-approvals")
    mutate_file(protected_depth, target[:-1], target[-1], held_approvals_text, siblings=(SCRIPTED_FIXTURE,))


NOTIFICATIONS_AUDIO_METHODS = {"dump-line": "dumpLine", "hold-entry": "holdEntry"}


def notifications_audio_body(site, text):
    code = blank_comments(text, literals=False)
    method, _, _ = function_block(code, "Item", NOTIFICATIONS_AUDIO_METHODS[site])
    return text[method.open_at + 1:method.close_at]


def prepare_notifications_hold_rule_control(site, sandbox):
    protected_depth, parts = control_sandbox(sandbox, "notifications-hold-rule")
    # The preinstall publishes the stock rule and version first. Only the
    # private installed Lua changes, so the restart still proves that version.
    installed = ".local/share/wireplumber/scripts/vgs-notification-sounds.lua"
    mutate_file(protected_depth, (*parts, "home"), installed, partial(replace_lua_hold_rule, site))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    jarvis = parser.add_mutually_exclusive_group()
    jarvis.add_argument("--jarvis-gate-daemon", nargs=3, metavar=("FILE", "GATE", "SEEN"))
    jarvis.add_argument("--jarvis-scripted-engine", nargs=2, metavar=("FILE", "MODE"))
    jarvis.add_argument("--jarvis-held-approvals", metavar="FILE")
    jarvis.add_argument("--jarvis-instrument", nargs=4, metavar=("FILE", "GATES", "ENGINE", "INDICATOR"))
    jarvis.add_argument("--jarvis-console-data", metavar="FILE")
    jarvis.add_argument("--jarvis-row-control", nargs=2, metavar=("CONTROL", "TREE"))
    jarvis.add_argument("--jarvis-key-records", metavar="FILE")
    jarvis.add_argument("--jarvis-elevenlabs-origin", nargs=2, metavar=("SANDBOX", "PORT"))
    jarvis.add_argument("--jarvis-bubble-routes", nargs=3, metavar=("FILE", "OLD_GATES", "NEW_GATES"))
    jarvis.add_argument("--network-control", nargs=2, metavar=("CONTROL", "SANDBOX"))
    jarvis.add_argument("--notifications-audio-body", choices=NOTIFICATIONS_AUDIO_METHODS, metavar="SITE")
    jarvis.add_argument("--notifications-hold-rule-control", nargs=2, metavar=("CONTROL", "SANDBOX"))
    jarvis.add_argument("--ai-usage-control", nargs=2, metavar=("CONTROL", "SANDBOX"))
    jarvis.add_argument("--ai-usage-origin", nargs=3, metavar=("PROVIDER", "SANDBOX", "PORT"))
    jarvis.add_argument("--updates-control", nargs=2, metavar=("CONTROL", "SANDBOX"))
    jarvis.add_argument("--power-control", nargs=2, metavar=("CONTROL", "SANDBOX"))
    jarvis.add_argument("--vpn-scanner-directories", nargs=2, metavar=("SANDBOX", "FIXTURE"))
    parser.add_argument("name", nargs="?", choices=MUTATIONS)
    parser.add_argument("sandbox", nargs="?")
    args = parser.parse_args()
    if args.notifications_hold_rule_control is not None and args.notifications_hold_rule_control[0] not in LUA_HOLD_RULE_SITES:
        parser.error("--notifications-hold-rule-control requires a named native hold control")
    if args.ai_usage_control is not None and args.ai_usage_control[0] not in AI_USAGE_CONTROLS:
        parser.error("--ai-usage-control requires a named AI Usage control")
    if args.ai_usage_origin is not None and args.ai_usage_origin[0] not in AI_USAGE_ORIGINS:
        parser.error("--ai-usage-origin requires claude or gateway")
    if args.updates_control is not None and args.updates_control[0] not in UPDATES_CONTROLS:
        parser.error("--updates-control requires a named Updates control")
    if args.power_control is not None and args.power_control[0] not in POWER_CONTROLS:
        parser.error("--power-control requires a named Power control")
    if args.vpn_scanner_directories is not None and args.vpn_scanner_directories[1] not in VPN_SCANNER_FIXTURES:
        parser.error("--vpn-scanner-directories requires a named VPN fixture")
    fixture = any(value is not None for value in
                  (args.jarvis_gate_daemon,
                   args.jarvis_scripted_engine, args.jarvis_held_approvals, args.jarvis_instrument,
                   args.jarvis_console_data, args.jarvis_row_control, args.jarvis_key_records, args.jarvis_elevenlabs_origin,
                   args.jarvis_bubble_routes, args.network_control, args.notifications_audio_body,
                   args.notifications_hold_rule_control,
                   args.ai_usage_control, args.ai_usage_origin, args.updates_control, args.power_control,
                   args.vpn_scanner_directories))
    if fixture and (args.name is not None or args.sandbox is not None):
        parser.error("fixture mode takes no mutation name or sandbox")
    if not fixture and (args.name is None or args.sandbox is None):
        parser.error("mutation name and sandbox are required")
    try:
        if args.jarvis_gate_daemon is not None:
            prepare_jarvis_gate(*args.jarvis_gate_daemon)
        elif args.jarvis_scripted_engine is not None:
            prepare_scripted_engine(*args.jarvis_scripted_engine)
        elif args.jarvis_held_approvals is not None:
            prepare_held_approvals(args.jarvis_held_approvals)
        elif args.jarvis_instrument is not None:
            prepare_instrument(*args.jarvis_instrument)
        elif args.jarvis_console_data is not None:
            prepare_console_data(args.jarvis_console_data)
        elif args.jarvis_row_control is not None:
            prepare_jarvis_row_control(*args.jarvis_row_control)
        elif args.jarvis_key_records is not None:
            prepare_key_records(args.jarvis_key_records)
        elif args.jarvis_elevenlabs_origin is not None:
            prepare_jarvis_elevenlabs_origin(*args.jarvis_elevenlabs_origin)
        elif args.jarvis_bubble_routes is not None:
            prepare_bubble_routes(*args.jarvis_bubble_routes)
        elif args.network_control is not None:
            prepare_network_control(*args.network_control)
        elif args.notifications_audio_body is not None:
            source = sys.stdin.buffer.read().decode("utf-8")
            sys.stdout.write(notifications_audio_body(args.notifications_audio_body, source))
        elif args.notifications_hold_rule_control is not None:
            prepare_notifications_hold_rule_control(*args.notifications_hold_rule_control)
        elif args.ai_usage_control is not None:
            prepare_ai_usage_control(*args.ai_usage_control)
        elif args.ai_usage_origin is not None:
            prepare_ai_usage_origin(*args.ai_usage_origin)
        elif args.updates_control is not None:
            prepare_updates_control(*args.updates_control)
        elif args.power_control is not None:
            prepare_power_control(*args.power_control)
        elif args.vpn_scanner_directories is not None:
            prepare_vpn_scanner_directories(*args.vpn_scanner_directories)
        else:
            mutate_named_tree(os.environ.get("VGSHELL_WORLD_ROOT", ""), args.sandbox,
                              args.name, MUTATIONS[args.name])
    except (OSError, ValueError) as error:
        if args.jarvis_gate_daemon is not None:
            name = "jarvis-gate-daemon"
        elif args.jarvis_scripted_engine is not None:
            name = "jarvis-scripted-engine"
        elif args.jarvis_held_approvals is not None:
            name = "jarvis-held-approvals"
        elif args.jarvis_instrument is not None:
            name = "jarvis-instrument"
        elif args.jarvis_console_data is not None:
            name = "jarvis-console-data"
        elif args.jarvis_row_control is not None:
            name = args.jarvis_row_control[0]
        elif args.jarvis_key_records is not None:
            name = "jarvis-key-records"
        elif args.jarvis_elevenlabs_origin is not None:
            name = "jarvis-elevenlabs-origin"
        elif args.jarvis_bubble_routes is not None:
            name = "jarvis-bubble-routes"
        elif args.network_control is not None:
            name = args.network_control[0]
        elif args.notifications_audio_body is not None:
            name = args.notifications_audio_body
        elif args.notifications_hold_rule_control is not None:
            name = args.notifications_hold_rule_control[0]
        elif args.ai_usage_control is not None:
            name = args.ai_usage_control[0]
        elif args.ai_usage_origin is not None:
            name = "ai-usage-origin"
        elif args.updates_control is not None:
            name = args.updates_control[0]
        elif args.power_control is not None:
            name = args.power_control[0]
        elif args.vpn_scanner_directories is not None:
            name = "vpn-scanner-directories"
        else:
            name = args.name
        print(f"smoke-mutation: refused name={name} {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
