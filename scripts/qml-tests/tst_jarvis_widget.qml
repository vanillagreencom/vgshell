import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance
import "../../shell/plugins/vgs.jarvis/Conversation.js" as Conversation
import "../../shell/plugins/vgs.jarvis/JarvisProtocol.js" as Protocol
import "../../shell/plugins/vgs.jarvis/Session.js" as Session
import "../../shell/plugins/vgs.jarvis/WidgetView.js" as View

// The Jarvis bar widget: the icon and tone it draws for the status values a
// stand-in `shell` hands it, that a click, Space, Return and keypad Enter
// each make exactly one `console-toggle` call through `shell.ipc`, and that the
// right-click menu holds the Jarvis menu, each entry making one call of its
// intent's handler or opening its page. The bar
// layer takes no keyboard focus in the live shell, so this test is where
// the keys are proven. WidgetView.js's own table is
// scripts/test-jarvis-widget.js; this test reads what the widget draws.
Item {
    id: root
    width: 200
    height: 60

    property var calls: []
    property var handlers: ({})
    property var pages: []
    property string reply: "ok"
    property bool synchronousMicrophone: false
    property var microphoneMenuStates: []
    readonly property QtObject host: QtObject {
        // The console's Popover also reads the attached output's geometry.
        readonly property QtObject screen: QtObject {
            readonly property string name: "fixture-1"
            readonly property int width: 1280
            readonly property int height: 720
        }
    }

    // A shell with VALUES as its status and an ipc that records each call.
    function shellWith(values) {
        return {
            screens: { current: null },
            session: { locked: false },
            status: { values: values, rows: [], requirements: [], setupLifecycle: { enabled: true, startState: "running" } },
            settings: { holdToTalk: false, voiceProvider: "local", home: "" },
            shortcut: { keys: { talk: "SUPER+code:44", "voice-mute": "SUPER+CTRL+M", deny: null, stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y", console: "SUPER+ALT+C" } },
            ipc: {
                handle: (name, callback) => { root.handlers = Object.assign({}, root.handlers, { [name]: callback }); },
                call: (name, arg) => {
                    root.calls = root.calls.concat([[name, arg]]);
                    if (root.synchronousMicrophone && name === "microphone-mute") {
                        root.microphoneMenuStates = root.microphoneMenuStates.concat([widget.frameMenuOpen]);
                        values.microphoneMute = { kind: "ready", muted: !values.microphoneMute.muted };
                        widget.shell = root.shellWith(values);
                    }
                    return root.reply;
                }
            },
            surfaces: { openPage: (page, tab) => { root.pages = root.pages.concat([[page, tab]]); return "ok"; } }
        };
    }
    // Status values over Session's initial record with REGIONS set.
    function ready(regions) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gate: { kind: "up" }, barIndicator: { kind: "present", gen: 0 } }, regions);
        return { microphoneMute: { kind: "ready", muted: false }, daemon: { tone: "info", text: "Ready. The microphone is off" }, audio: { tone: "ok", text: "Ready" },
            detail: { phase: Session.phaseOf(s), seq: 1, state: s } };
    }

    Widget { id: widget }
    Component { id: frameSpy; SignalSpy { signalName: "frameSwapped" } }
    // A frame belongs to a window. Keep the console, menu and other
    // cases' deferred layout out of the idle measurement.
    Component {
        id: idleWindow
        Window {
            width: root.width
            height: root.height
            visible: true
            property alias subject: resting
            Widget {
                id: resting
                anchors.centerIn: parent
                shell: root.shellWith(root.ready({}))
            }
        }
    }
    // Both real views consume the same status publication. The hidden
    // console is read for its Owner Tasks icon's own count.
    Console { id: jarvisConsole; visible: false; shell: widget.shell }

    UnitCase {
        name: "jarvisWidget"
        when: windowShown

        function init() {
            UnitTheme.reset();
            ShortcutLabels.names = Object.assign({}, ShortcutLabels.symbolNames, { "CODE:44": { keysym: "j", codepoint: 106 } });
            root.pages = [];
            root.reply = "ok";
            root.synchronousMicrophone = false;
            root.microphoneMenuStates = [];
            widget.frame = null;
            widget.shell = root.shellWith(root.ready({}));
            // The unit compositor records activation but cannot return native
            // keys. Activate the test window before asserting item focus.
            // https://doc.qt.io/qt-6/qml-qtquick-window.html#requestActivate-method
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            root.calls = [];
        }

        function cleanup() {
            // Finish the reply's exit before another case reads its tooltip
            // or starts recording calls from the bar's menu.
            widget.shell = root.shellWith(root.ready({}));
            tryCompare(find(widget, item => item instanceof ReplyCard), "drawing", false);
            QsWindow.window = null;
            // Withdraw the frame through BarWidget's lifetime owner, including
            // after a failed assertion left its grabbing popup open.
            // https://doc.qt.io/qt-6/qml-qttest-testcase.html#cleanup-method
            widget.frame = null;
            ShortcutLabels.names = ShortcutLabels.symbolNames;
            tryCompare(widget, "frameMenuOpen", false);
            tryCompare(widget, "frameDialogOpen", false);
        }

        function find(node, test) {
            if (test(node)) return node;
            for (const child of node.children) {
                const found = find(child, test);
                if (found !== null) return found;
            }
            return null;
        }
        function button() { return find(widget, n => n.iconName !== undefined && n.label !== undefined); }
        function tooltip() {
            const item = button();
            return find(item, n => n.anchorItem === item && n.text !== undefined);
        }
        function icon() { return find(button().contentItem, n => n.name !== undefined && n.paths !== undefined); }
        function collect(node, test) {
            let out = test(node) ? [node] : [];
            for (const child of node.children) out = out.concat(collect(child, test));
            return out;
        }
        function frameMenu() {
            const menus = collect(widget, node => node instanceof Menu && node.opened);
            compare(menus.length, 1, "one open shared frame menu belongs to this widget");
            return menus[0];
        }

        function themeTokens(path) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../themes/" + path + "/theme.json"), false);
            request.send();
            return JSON.parse(request.responseText).tokens;
        }

        // Reduced motion gives each state a fixed drawing. Compare the
        // actual ink, geometry and badge, without the state name or label.
        function test_states_draw_their_icon_tone_and_tooltip_data() {
            return [{ tag: "vgs", theme: "vgs" }, { tag: "flexoki-light", theme: "catalog/flexoki-light" }];
        }
        function test_states_draw_their_icon_tone_and_tooltip(data) {
            const tokens = themeTokens(data.theme);
            tokens.motion = { scale: 0 };
            compare(UnitTheme.override(tokens), "ok");
            const muted = root.ready({});
            muted.microphoneMute = { kind: "ready", muted: true };
            const capture = { kind: "open", gen: 1, op: 2, mode: "conversation" };
            const hearing = root.ready({ capture: capture });
            hearing.level = { capture: 0.2, playback: 0 };
            const playing = { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true,
                admission: { kind: "started" }, deadline: null };
            const speaking = root.ready({ playback: playing });
            speaking.level = { capture: 0, playback: 0.4 };
            const held = { kind: "held", purpose: "action", gen: 1, op: 6, id: "a1", digest: "d1",
                deadline: 90, shownAt: null, physical: true, verb: "Confirm", destructive: false,
                text: "Fixture action", tool: "fixture", timeoutMs: 1000, cancellable: false, brain: 4,
                grantable: false, always: false, pressNeeded: false, label: "", details: "" };
            const action = { kind: "running", gen: 1, op: 7, tool: "shell", brain: 4,
                limit: { kind: "expired" }, cancellation: { kind: "available" } };
            const rows = [
                ["starting", { daemon: { tone: "info", text: "Starting" }, detail: null }, "", "full", "Starting", 0],
                ["idle", root.ready({}), "", "full", "Ready", 0],
                ["listening", root.ready({ capture: capture }), "success", "full", "Listening", 0],
                ["hearing", hearing, "success", "full", "Listening", 0],
                ["sending", root.ready({ capture: capture, sending: { kind: "soon" } }), "success", "full", "About to send", 0],
                ["thinking", root.ready({ turn: { kind: "thinking", gen: 1, op: 3, origin: 3, deadline: 70 } }), "", "full", "Thinking", 0],
                ["acting", root.ready({ action: action }), "info", "arc", "Running a task", 0],
                ["confirming", root.ready({ approval: held }), "warning", "full", "Waiting for confirmation", 0],
                ["speaking", speaking, "", "full", "Speaking", 0],
                ["muting", muted, "warning", "line", "Microphone muted", 0],
                ["waiting", root.ready({ forwardWait: { kind: "waiting" } }), "info", "ring", "Waits for your main computer", 0],
                ["offline", root.ready({ fault: { kind: "voice-connection", reason: "net=socket-not-open", category: "connection" } }), "danger", "ring", "Offline", 1],
                ["error", root.ready({ fault: { kind: "error", reason: "brain=stream-error", category: "other" } }), "danger", "full", "Problem", 1],
                ["down", root.ready({ gate: { kind: "down", reason: "lock-unknown" } }), "", "full", "Checking screen lock", 0],
                ["locked", root.ready({ gate: { kind: "down", reason: "locked" } }), "", "full", "Screen locked", 0],
                ["unconfigured", root.ready({ gate: { kind: "down", reason: "unconfigured" } }), "", "full", "Not set up", 1]
            ];
            const keys = rows.map(row => row[0]);
            compare(keys.slice().sort(), Object.keys(View.STATES).sort(), "every state is exercised once");
            for (const phase of Object.keys(Appearance.STATES)) verify(keys.includes(phase), "orb phase " + phase);
            const seen = new Set();
            const ink = find(widget, n => n.objectName === "jarvis-ink");
            const band = find(ink, n => n.objectName === "jarvis-band");
            const fill = find(ink, n => n.objectName === "jarvis-fill");
            const restWidth = button().width;
            const centre = icon().mapToItem(button(), icon().width / 2, icon().height / 2);
            for (const [key, values, dotRole, form, title, actionLines] of rows) {
                values.ownerAskCounts = { open: 13, snoozed: 0 };
                widget.shell = root.shellWith(values);
                compare(widget.meter.key, key);
                compare(icon().name, "vgs-letter-j", key);
                compare(button().iconTone, button().tone, key);
                compare(icon().color, button().tone, key);
                compare(icon().mapToItem(button(), icon().width / 2, icon().height / 2), centre, key);
                compare(ink.mapToItem(button(), ink.width / 2, ink.height / 2), centre, key);
                compare(tooltip().text, "Jarvis: " + title);
                compare(button().label, tooltip().text + ", 13 tasks for you");
                compare(tooltip().details.length, actionLines + 1);
                const count = find(button(), n => n.objectName === "bar-item-count");
                compare(count.item.displayedText, "9+");
                compare(button().width, Math.max(restWidth, Math.ceil(count.x + count.width)), key);
                const right = centre.x - icon().width / 2 + icon().painted[2];
                verify(right - count.x >= 1 && right - count.x <= 3, key);
                verify(count.x >= 0 && count.x + count.width <= button().width, key);
                compare(button().stateDotForm, form, key);
                compare(button().stateDot, dotRole);
                const dot = find(button(), n => n.objectName === "bar-item-state-dot");
                verify(dot !== null, "the shared BarItem owns the dot");
                tryCompare(dot, "active", dotRole !== "");
                if (dotRole !== "") {
                    verify(dot.item !== null);
                    compare(String(dot.item.ink), String(Qt.color(Theme.color[dotRole])));
                    verify(count.x === dot.x && count.y + count.height < dot.y, key);
                }
                compare(collect(button(), n => n instanceof Badge && n.visible).length, dotRole === "" ? 1 : 2);
                if (key === "listening" || key === "hearing") {
                    verify(Theme.contrastRatio(ink.base, Qt.color(Theme.bar.background)) >= 1.8, key + " against the bar");
                    for (const stop of fill.gradient.stops)
                        verify(Theme.contrastRatio(ink.base, stop.color) >= 2, key + " against the fill");
                }
                compare(fill.height, key === "hearing" ? ink.extent * (2 / 3) : 0, key);
                compare(ink.brightness, key === "speaking" ? 2 / 3 : 0, key);
                compare(band.visible, key === "thinking" || key === "waiting", key);
                const drawing = JSON.stringify([String(ink.base), fill.height, ink.brightness,
                    band.visible ? band.y : null, button().stateDot, button().stateDotForm]);
                verify(!seen.has(drawing), key + " must look different");
                seen.add(drawing);
                if (key === "hearing" || key === "speaking") {
                    values.level = { capture: 0.9, playback: 0.9 };
                    widget.shell = root.shellWith(values);
                    compare(fill.height, key === "hearing" ? ink.extent * (2 / 3) : 0, key);
                    compare(ink.brightness, key === "speaking" ? 2 / 3 : 0, key);
                }
                // The test window also lays out the hidden console and
                // tooltips. Read the J and badge themselves across frames.
                if (band.visible || key === "acting" || key === "confirming") {
                    verify(renderedFrame(root));
                    const marks = dot.item === null ? [] : collect(dot.item, n => n.visible);
                    const paint = () => [band.travel, ink.base, ink.fill, ink.brightness,
                        collect(ink, n => n.visible).map(n => n.opacity),
                        marks.map(n => [n.scale, n.rotation])];
                    const still = paint();
                    wait(120);
                    compare(paint(), still, key + " stays still with motion off");
                }
            }
        }

        function skydive(op, tool, phase) {
            const values = root.ready({
                gen: 1, conversation: { kind: "active", purpose: "conversation" },
                turn: { kind: "thinking", gen: 1, op: 4, origin: 4, deadline: 70 },
                action: { kind: "running", gen: 1, op: op, tool: tool, brain: 4,
                    limit: { kind: "pending", deadline: 90 }, cancellation: { kind: "available" } }
            });
            values.screenTask = { name: "Fill in the expense form", phase: phase, sharedWith: "OpenAI" };
            return values;
        }

        function test_skydive_pointer_and_microphone() {
            const values = skydive(7, "screen.task", "working");
            widget.shell = root.shellWith(values);
            compare(icon().name, "mouse-pointer");
            compare(tooltip().text, "Skydive is using your mouse and keyboard");
            compare(tooltip().details[0], values.screenTask.name);
            tryCompare(icon(), "color", Qt.color(Theme.color.info));
            compare(button().stateDotForm, "arc");
            const spinner = find(button().stateDotItem, n => n instanceof Spinner);
            tryCompare(spinner, "running", true);
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            tryCompare(spinner, "running", false);
            compare(icon().name, "mouse-pointer");
            const listening = skydive(7, "screen.task", "working");
            listening.detail.state.capture = { kind: "open", gen: 1, op: 2, mode: "conversation" };
            widget.shell = root.shellWith(listening);
            compare(icon().name, "mouse-pointer");
            compare(tooltip().details[0], values.screenTask.name);
            compare(button().stateDot, "success");
            compare(button().stateDotForm, "full");
            compare(widget.presentationKey, "1:listening");
            for (const ended of [skydive(7, "screen.task", "ending"), skydive(7, "screen.task", "starting"),
                    skydive(7, "screen.show", "working"), root.ready({})]) {
                widget.shell = root.shellWith(ended);
                compare(icon().name, "vgs-letter-j");
                compare(tooltip().details.includes(values.screenTask.name), false);
            }
        }

        function test_skydive_menu_data() {
            return [{ tag: "working" }, { tag: "ended" }, { tag: "replaced" }, { tag: "restarted" }];
        }
        function test_skydive_menu(data) {
            widget.frame = {
                hide: () => "ok",
                describe: () => ({ name: "Jarvis", page: "", readme: "", keys: [], stops: false, builtin: false, owner: "" })
            };
            widget.shell = root.shellWith(skydive(7, "screen.task", "working"));
            mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
            tryCompare(widget, "frameMenuOpen", true);
            const menu = frameMenu();
            verify(renderedFrame(menu.surface.scope));
            const stop = menu.items()[1];
            compare(menu.items()[0].text, "Hide");
            compare(stop.text, "Stop Skydive");
            const labels = JSON.stringify(widget.frameMenuEntries);
            if (data.tag !== "working") {
                widget.shell = root.shellWith(root.ready({}));
                compare(icon().name, "vgs-letter-j");
                if (data.tag === "replaced") widget.shell = root.shellWith(skydive(8, "screen.task", "working"));
                if (data.tag === "restarted") {
                    widget.shell = root.shellWith({ detail: null });
                    widget.shell = root.shellWith(skydive(7, "screen.task", "working"));
                }
                verify(renderedFrame(menu.surface.scope));
                compare(JSON.stringify(widget.frameMenuEntries), labels);
                compare(menu.items()[1], stop);
            }
            mouseClick(stop);
            tryCompare(widget, "frameMenuOpen", false);
            compare(JSON.stringify(root.calls), data.tag === "working" ? '[["stop",""]]' : "[]");
            if (data.tag === "ended") compare(widget.frameActions[0].label, "Mute Jarvis's voice");
        }

        function test_empty_effect_leaves_the_letter_drawn() {
            const values = root.ready({ turn: { kind: "thinking", gen: 1, op: 3, origin: 3, deadline: 70 } });
            widget.shell = root.shellWith(values);
            const ink = find(widget, n => n.objectName === "jarvis-ink");
            const mask = find(ink, n => n instanceof Icon);
            verify(ink.active && mask.layer.enabled);
            mask.color = "transparent";
            tryCompare(ink, "base", button().tone);
            verify(renderedFrame(root));
            const glyph = icon();
            const image = grabImage(button());
            const origin = glyph.mapToItem(button(), 0, 0);
            const x = Math.floor(origin.x + glyph.painted[2] - glyph.stroke / 2);
            const y = Math.floor(origin.y + glyph.height / 2);
            const pixel = image.pixel(x, y);
            verify(Theme.contrastRatio(pixel, image.pixel(0, 0)) > 1.1, "the stem survives an empty mask");
        }

        function test_capture_fills_the_painted_height_from_the_hook() {
            const capture = { kind: "open", gen: 1, op: 2, mode: "conversation" };
            const ink = find(widget, n => n.objectName === "jarvis-ink");
            const fill = find(ink, n => n.objectName === "jarvis-fill");
            const bounds = icon().painted;
            // The bar leaves room noise empty and joins the orb at the voice range.
            for (const [level, response] of [
                [0, 0], [0.00099, 0], [0.001, 0], [0.00101, 0.00035074010556521964],
                [0.01, 0.27276178916350663], [0.015, 0.38135857376282767],
                [0.05, 0.8175744761936438], [0.2, 1], [1, 1], [0, 0]
            ]) {
                const values = root.ready({ capture: capture, visibility: { kind: "hidden" } });
                values.level = { capture: level, playback: 1 };
                widget.shell = root.shellWith(values);
                compare(widget.presentationKey, "0:listening");
                compare(button().stateDot, "success");
                tryCompare(ink, "base", button().tone);
                tryCompare(fill, "height", response * (bounds[3] - bounds[1]));
                fuzzyCompare(fill.y + fill.height, bounds[3], 0.001);
                tryCompare(fill, "visible", response > 0);
            }
            compare(String(fill.gradient.stops[1].color), String(Qt.color(Theme.color.warning)));

            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const values = root.ready({ capture: capture, visibility: { kind: "hidden" } });
            for (const [level, still] of [[0.00101, 0], [0.00999, 0], [0.01, 2 / 3], [0.05, 2 / 3], [0, 0]]) {
                values.level = { capture: level, playback: 1 };
                widget.shell = root.shellWith(values);
                compare(ink.fill, still);
            }
        }

        function test_duplex_playback_keeps_the_capture_indicator() {
            const values = root.ready({ visibility: { kind: "hidden" },
                capture: { kind: "open", gen: 1, op: 2, mode: "conversation" },
                playback: { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true,
                    admission: { kind: "started" }, deadline: null } });
            const ink = find(widget, n => n.objectName === "jarvis-ink");
            for (const [level, response] of [
                [0, 0], [0.01, 0.03110299330564522], [0.015, 0.04630806075362391],
                [0.05, 0.14659032616582773], [0.2, 0.47482869248157733], [1, 1], [0, 0]
            ]) {
                values.level = { capture: 0.5, playback: level };
                widget.shell = root.shellWith(values);
                compare(widget.presentationKey, "0:listening");
                compare(button().stateDot, "success");
                compare(button().stateDotMotion, "none");
                compare(widget.meter.key, "speaking");
                tryCompare(ink, "fill", 0);
                tryCompare(ink, "brightness", response);
                tryCompare(ink, "base", Qt.color(Theme.color.success));
            }
        }

        function test_work_stays_visible_with_the_microphone_open_or_requested() {
            const turn = { kind: "thinking", gen: 1, op: 4, origin: "3:request", deadline: 70 };
            const action = { kind: "running", gen: 1, op: 7, tool: "shell", brain: 4,
                limit: { kind: "expired" }, cancellation: { kind: "available" } };
            const held = { kind: "held", purpose: "action", gen: 1, op: 6, id: "a1", digest: "d1",
                deadline: 90, shownAt: null, physical: true, verb: "Confirm", destructive: false,
                text: "Fixture action", tool: "fixture", timeoutMs: 1000, cancellable: false, brain: 4,
                grantable: false, always: false, pressNeeded: false, label: "", details: "" };
            for (const [key, regions, title] of [
                ["thinking", { turn: turn }, "Thinking"],
                ["acting", { turn: turn, action: action }, "Running a task"],
                ["confirming", { turn: turn, approval: held }, "Waiting for confirmation"],
                ["waiting", { forwardWait: { kind: "waiting" } }, "Waits for your main computer"]
            ]) {
                for (const capture of [{ kind: "closed" }, { kind: "open", gen: 1, op: 2, mode: "conversation" }]) {
                    const values = root.ready(Object.assign({ gen: 1, nextOp: 8, engine: { kind: "duplex" },
                        speech: { kind: "open", gen: 1, op: 3, reply: { kind: "none" } },
                        visibility: { kind: "hidden" }, capture: capture, input: { kind: "conversation", heard: false },
                        conversation: { kind: "active", purpose: "conversation" } }, regions));
                    verify(Session.validate(values.detail.state));
                    verify(Session.captureWanted(values.detail.state));
                    values.level = { capture: 0.8, playback: 0 };
                    widget.shell = root.shellWith(values);
                    compare(widget.meter.key, key);
                    compare(widget.presentationKey, "1:listening");
                    compare([button().stateDot, button().stateDotForm, button().stateDotMotion], ["success", "full", "none"]);
                    compare(button().label, "Jarvis: " + title + ", listening (hidden)");
                    compare(button().tooltip, button().label);
                    verify(button().stateDotItem !== null && button().stateDotItem.visible);
                }
            }
        }

        function test_rest_draws_no_frames() {
            const window = createTemporaryObject(idleWindow, null);
            verify(window !== null);
            const subject = window.subject;
            const ink = find(subject, n => n.objectName === "jarvis-ink");
            verify(renderedFrame(subject), "the isolated widget is exposed");
            verify(waitForPolish(window), "the initial layout has settled");
            tryCompare(ink, "active", false);
            verify(renderedFrame(subject), "the resting J has drawn");
            const frames = createTemporaryObject(frameSpy, root, { target: window });
            verify(frames.valid);
            // Exposure and polish can leave a swap queued. Require a full
            // quiet interval within a bounded wait before measuring.
            function swapsDuring(ms) {
                frames.clear();
                wait(ms);
                return frames.count;
            }
            function settle() {
                for (let attempt = 0; attempt < 6; attempt++)
                    if (swapsDuring(300) === 0) return;
                fail("the window must settle before the idle reading");
            }
            settle();
            compare(swapsDuring(1000), 0, "the resting widget schedules no frames");
            const listening = root.ready({ capture: { kind: "open", gen: 1, op: 2, mode: "conversation" } });
            subject.shell = root.shellWith(listening);
            tryVerify(() => frames.count > 0, 1000, "a changed state draws");
            settle();
            for (const level of [0.0005, 0.00099, 0.001, 0]) {
                frames.clear();
                listening.level = { capture: level, playback: 0 };
                subject.shell = root.shellWith(listening);
                compare(subject.meter.key, "listening");
                compare(ink.active, false);
                // Record swaps across the quiet input update.
                wait(300);
                compare(frames.count, 0, "quiet microphone input schedules no frames");
            }

            // The same observer and interval must reject a repeating
            // drawing, beyond the first frame of the state change.
            subject.shell = root.shellWith(root.ready({
                turn: { kind: "thinking", gen: 1, op: 3, origin: 3, deadline: 70 }
            }));
            const band = find(ink, n => n.objectName === "jarvis-band");
            tryVerify(() => band.visible && band.travel > 0);
            verify(swapsDuring(1000) > 1, "the moving band fails the same zero-frame check");
        }

        function test_owner_asks_accepts_fractional_observation_time() {
            const page = { v: 1, homeId: "fixture-home", revision: "fixture-revision",
                observedAt: "", activeCount: 0, snoozedCount: 0,
                rows: [], nextCursor: null, complete: true };
            for (const fraction of ["990240", "990240123456789012345678"]) {
                const observedAt = "2026-11-28T03:34:38." + fraction + "+00:00";
                page.observedAt = observedAt;
                compare(Protocol.ownerAsksPage(page, "active", null).observedAt, observedAt);
            }
        }

        // The service counts the open tasks apart from the list, so the bar
        // and the console say one number whatever the list holds.
        function test_count_equals_console_owner_tasks_data() {
            return [
                { tag: "unpublished", counts: undefined, count: "", drawn: "", words: "" },
                { tag: "zero", counts: { open: 0, snoozed: 2 }, count: "", drawn: "", words: "" },
                { tag: "one", counts: { open: 1, snoozed: 0 }, count: "1", drawn: "1", words: "1 task for you" },
                { tag: "three", counts: { open: 3, snoozed: 0 }, count: "3", drawn: "3", words: "3 tasks for you" },
                { tag: "above-corner-limit", counts: { open: 13, snoozed: 0 }, count: "13", drawn: "9+", words: "13 tasks for you" }
            ];
        }
        function test_count_equals_console_owner_tasks(data) {
            const restWidth = button().implicitWidth;
            const letter = icon().mapToItem(button(), 0, 0);
            const values = root.ready({ capture: { kind: "open", gen: 1, op: 2, mode: "conversation" } });
            // The list gave its room to another reading.
            values.ownerAsks = null;
            if (data.counts !== undefined) values.ownerAskCounts = data.counts;
            widget.shell = root.shellWith(values);
            const tasks = find(jarvisConsole, n => n.objectName === "tasksAction");
            verify(tasks !== null, "read the real Console's Owner Tasks icon");
            compare([button().count, tasks.count], [data.count, data.count], data.tag);
            compare(icon().mapToItem(button(), 0, 0), letter, "the letter stays in place");
            compare(tooltip().text, "Jarvis: Listening");
            compare(Array.from(tooltip().details), data.words === "" ? [] : [data.words], "the tooltip names the count");
            const count = find(button(), n => n.objectName === "bar-item-count");
            verify(count !== null, "the shared BarItem owns the count");
            tryCompare(count, "active", data.count !== "");
            compare(button().implicitWidth, count.active ? Math.max(restWidth, Math.ceil(count.x + count.width)) : restWidth);
            if (data.count !== "") {
                verify(count.item !== null);
                compare(count.item.text, data.count, "full total reaches the shared badge");
                compare(count.item.displayedText, data.drawn, "shared corner compaction");
                const right = letter.x + icon().painted[2];
                verify(right - count.x >= 1 && right - count.x <= 3, "the count straddles the ink");
                verify(button().label.indexOf(data.count) !== -1, "accessible name keeps the full count");
            }
            const dot = find(button(), n => n.objectName === "bar-item-state-dot");
            verify(dot !== null && dot.item !== null);
            compare(button().stateDot, "success", "the state remains independent of asks");
            compare(collect(button(), n => n instanceof Badge && n.visible).length, data.count === "" ? 1 : 2, "one dot and at most one count");
            if (data.count !== "") verify(count.x === dot.x && count.y + count.height < dot.y, "dot and count do not overlap");
        }


        // ChainedEngine.caption grows a partial row, and concluded closes
        // it. Exercise both shapes with the same voice and injected times.
        function test_each_sentence_is_written_once_data() {
            return [{ tag: "one growing caption", separate: false }, { tag: "separate final rows", separate: true }];
        }
        function test_each_sentence_is_written_once(data) {
            QsWindow.window = root.host;
            const sentences = ["Let me check my main brain for that.", "The task is complete.", "You can close the window."];
            const times = [10, 3010, 9010];
            let turn = { kind: "thinking", gen: 1, op: 4, origin: 4, deadline: 70 };
            const playing = { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true,
                admission: { kind: "started" }, deadline: null };
            const idle = { kind: "idle" };
            let log = [];
            let caption = null;
            let bound = null;
            function publish(playback, text, stage, at) {
                const values = root.ready({ gen: 1, nextOp: 6, visibility: { kind: "hidden" },
                    conversation: { kind: "active", purpose: "conversation" }, turn: turn, playback: playback });
                verify(Session.validate(values.detail.state));
                if (text !== undefined) {
                    caption = { gen: 1, role: "assistant", text: text, stage: stage, origin: null, rev: caption === null ? 1 : caption.rev + 1 };
                    bound = View.replyCaptionOf(caption, values.detail.state);
                    log = Conversation.update(log, Object.assign({ session: "1:0", at: at, source: "conversation" }, caption));
                }
                values.transcript = caption;
                values.conversation = log;
                values.replyCard = View.replyCard(log, values.detail.state, "1:0", bound, null);
                values.replyCard.output = root.host.screen.name;
                widget.shell = root.shellWith(values);
            }

            publish(playing, sentences[0], "partial", times[0]);
            const popup = find(widget, item => item instanceof ReplyCard);
            const window = Array.from(popup.data).find(child => child instanceof Window);
            const row = find(window.contentItem, item => item.sender === "Jarvis");
            const words = find(window.contentItem, item => item.objectName === "replyWords");
            verify(words !== null);
            let previous = words.count;
            let written = words.list.slice(0, previous);
            let replayed = false;
            function recordWords() {
                if (words.count < previous) replayed = true;
                written = written.concat(words.list.slice(previous, words.count));
                previous = words.count;
            }
            words.countChanged.connect(recordWords);
            let text = "";
            for (let i = 0; i < sentences.length; i++) {
                text = data.separate ? sentences[i] : sentences.slice(0, i + 1).join(" ");
                if (i > 0) {
                    // A new row starts its own words. The growing row
                    // keeps the count already reached across each pause.
                    if (data.separate) words.countChanged.disconnect(recordWords);
                    publish(playing, text, "partial", times[i]);
                    if (data.separate) {
                        compare(words.count, 0, "a new sentence starts its own reveal");
                        previous = 0;
                        words.countChanged.connect(recordWords);
                    }
                }
                compare(find(window.contentItem, item => item.objectName === "replyWords"), words);
                tryVerify(() => words.settled && words.shown === text);
                verify(renderedFrame(window.contentItem));
                if (data.separate || i === sentences.length - 1)
                    publish(playing, text, "final", times[i]);
                publish(idle);
                compare(find(window.contentItem, item => item.objectName === "replyWords"), words);
                compare(words.shown, text);
                compare(row.stateText, "", "the pause keeps the words without the speaking label");
                verify(!replayed, "a pause must not rewind words");
                compare(written.join(" "), sentences.slice(0, i + 1).join(" "));
            }
            compare(log.length, data.separate ? 3 : 1);
            turn = { kind: "none" };
            publish(idle);
            compare(row.bodyText, text);
            compare(find(window.contentItem, item => item.objectName === "replyWords"), null);
        }

        function test_a_new_request_never_reopens_the_previous_answer() {
            QsWindow.window = root.host;
            let state = Session.initial();
            let at = 0;
            let log = [];
            let caption = null;
            let bound = null;
            function step(type, fields) {
                const result = Session.reduce(state, Object.assign({ type: type, at: ++at }, fields));
                state = result.state;
                verify(Session.validate(state));
                return result.effects.find(effect => effect.kind === "transcript");
            }
            function receive(effect) {
                caption = effect;
                bound = View.replyCaptionOf(effect, state);
                log = Conversation.update(log, Object.assign({ session: "1:0", at: at }, effect));
            }
            function show() {
                const values = root.ready(state);
                values.conversation = log;
                values.transcript = caption;
                values.replyCard = View.replyCard(log, state, "1:0", bound, null);
                if (values.replyCard !== null) values.replyCard.output = root.host.screen.name;
                widget.shell = root.shellWith(values);
            }
            step("snapshot", { configured: true, locked: false, settings: {}, engine: "chained" });
            step("hidden", {});
            receive(step("say", { text: "First request" }));
            const first = { gen: state.gen, op: state.turn.op };
            receive(step("transcript", Object.assign({ role: "assistant", text: "The task is complete.",
                stage: "final", rev: 2 }, first)));
            step("brain-done", first);
            show();
            const popup = find(widget, item => item instanceof ReplyCard);
            const window = Array.from(popup.data).find(child => child instanceof Window);
            const row = find(window.contentItem, item => item.sender === "Jarvis");
            compare(row.bodyText, "The task is complete.");
            const user = step("say", { text: "Second request" });
            // SessionRunner publishes the new turn before this user effect.
            show();
            compare(popup.shown, false);
            compare(row.bodyText, "The task is complete.", "the closing card holds its completed answer");
            receive(user);
            show();
            compare(popup.shown, false);
            receive(step("transcript", { gen: state.gen, op: state.turn.op, role: "assistant",
                text: "The window is closed.", stage: "partial", rev: 3 }));
            show();
            const words = find(window.contentItem, item => item.objectName === "replyWords");
            tryCompare(words, "shown", "The window is closed.");
            step("stop", {});
            show();
            compare(row.bodyText, "The window is closed.");
        }

        function test_native_captions_belong_to_the_reply_operation() {
            const state = root.ready({ gen: 1, visibility: { kind: "hidden" }, engine: { kind: "duplex" },
                speech: { kind: "open", gen: 1, op: 3, reply: { kind: "none" } },
                turn: { kind: "thinking", gen: 1, op: 5, origin: "3:request", deadline: 70 } }).detail.state;
            const segment = { role: "assistant", gen: 1, text: "The answer.", stage: "partial", session: "1:0", at: 10 };
            for (const origin of ["3:reply-4", "3:reply-5"]) {
                const message = Object.assign({ origin: origin }, segment);
                const caption = View.replyCaptionOf(message, state);
                const card = View.replyCard(Conversation.update([], message), state, "1:0", caption, null);
                compare(card?.mode, origin === "3:reply-5" ? "follow" : undefined);
            }
        }

        function test_a_click_calls_console_toggle_once() {
            verify(typeof root.handlers["compose-draft"] === "function", "the real Console registers its draft receiver");
            mouseClick(button());
            compare(JSON.stringify(root.calls), '[["console-toggle",""]]');
        }

        function test_bar_key_hints_opens_the_keys_section() {
            widget.frame = {
                hide: () => "ok",
                describe: () => ({ name: "Jarvis", page: "", readme: "", keys: [], stops: false, builtin: false, owner: "" })
            };
            widget.shell = root.shellWith(root.ready({}));
            mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
            tryCompare(widget, "frameMenuOpen", true);
            const menu = frameMenu();
            verify(renderedFrame(menu.surface.scope));
            const hints = menu.items().find(item => item.text === "Keyboard shortcuts");
            verify(hints !== undefined && hints.visible);
            mouseClick(hints);
            tryCompare(widget, "frameMenuOpen", false);
            tryVerify(() => root.pages.length === 1);
            compare(JSON.stringify(root.pages), '[["vgs.jarvis","Settings/Keys"]]');
            compare(root.calls.length, 0);
        }

        function test_the_menu_holds_the_jarvis_menu_data() {
            return [
                { tag: "Mute microphone", index: 1, calls: '[["microphone-mute",""]]' },
                { tag: "Mute Jarvis's voice", index: 0, calls: '[["voice-mute",""]]' },
                { tag: "Stop Jarvis", index: 2, calls: '[["stop",""]]' },
                { tag: "Close Jarvis", index: 3, calls: '[["close",""]]' },
                { tag: "New conversation", index: 4, calls: '[["new-conversation",""]]' },
                { tag: "Hide Jarvis", index: 5, calls: '[["hide",""]]' }
            ];
        }
        function test_the_menu_holds_the_jarvis_menu(data) {
            widget.frame = { hide: () => "ok" };
            widget.shell = root.shellWith(root.ready({ conversation: { kind: "active", purpose: "conversation" }, turn: { kind: "thinking" } }));
            compare(JSON.stringify(widget.frameActions.map(row => row.label)), JSON.stringify(["Mute Jarvis's voice", "Mute microphone", "Stop Jarvis", "Close Jarvis", "New conversation", "Hide Jarvis", "Keyboard shortcuts"]));
            widget.frameActions[data.index].action();
            tryVerify(() => JSON.stringify(root.calls) === data.calls);
            compare(JSON.stringify(root.calls), data.calls);
            compare(root.pages.length, 0);
            widget.frame = null;
            const values = root.ready({ voiceMute: { kind: "on" } });
            values.microphoneMute = { kind: "ready", muted: true };
            widget.shell = root.shellWith(values);
            compare(widget.frameActions[0].label, "Unmute Jarvis's voice");
            compare(widget.frameActions[1].label, "Unmute microphone");
        }

        function test_unknown_microphone_is_inert_in_the_real_frame_menu() {
            widget.frame = {
                hide: () => "ok",
                describe: () => ({ name: "Jarvis", page: "", readme: "", keys: [], stops: false, builtin: false, owner: "" })
            };
            const values = root.ready({});
            values.microphoneMute = { kind: "unavailable" };
            widget.shell = root.shellWith(values);
            mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
            tryCompare(widget, "frameMenuOpen", true);
            const menu = frameMenu();
            verify(menu !== null, "the shared frame menu is built");
            verify(renderedFrame(menu.surface.scope), "the frame menu lays out before pointer input");
            const mic = menu.items().find(item => item.text === "Mute microphone");
            verify(mic !== undefined && mic.disabledReason !== "", "the real menu carries the source's unavailable reason");
            mouseClick(mic);
            compare(root.calls.length, 0, "the disabled menu entry sends no request");
            menu.close();
            tryCompare(widget, "frameMenuOpen", false);
            values.microphoneMute = { kind: "ready", muted: false };
            widget.shell = root.shellWith(values);
            mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
            tryCompare(widget, "frameMenuOpen", true);
            const readyMenu = frameMenu();
            const available = readyMenu.items().find(item => item.text === "Mute microphone");
            compare(available.disabledReason, "");
            verify(renderedFrame(readyMenu.surface.scope), "the reopened menu lays out after its reason goes");
            mouseClick(available);
            tryVerify(() => root.calls.length === 1);
            compare(JSON.stringify(root.calls), '[["microphone-mute",""]]');
        }

        function test_microphone_rebuild_closes_and_reopens_the_same_menu_data() {
            return [
                { tag: "no suffix", page: "", readme: "" },
                { tag: "Readme", page: "", readme: "https://example.test/readme" },
                { tag: "Settings", page: "vgs.jarvis", readme: "" },
                { tag: "both", page: "vgs.jarvis", readme: "https://example.test/readme" }
            ];
        }
        function test_microphone_rebuild_closes_and_reopens_the_same_menu(data) {
            root.synchronousMicrophone = true;
            widget.frame = {
                hide: () => "ok",
                describe: () => ({ name: "Jarvis", page: data.page, readme: data.readme, keys: [], stops: false, builtin: false, owner: "" })
            };
            for (const [label, muted, total] of [["Mute microphone", true, 1], ["Unmute microphone", false, 2]]) {
                mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
                tryCompare(widget, "frameMenuOpen", true);
                const menu = frameMenu();
                const current = root.ready({});
                current.microphoneMute = { kind: "ready", muted: !muted };
                const changed = root.ready({ voiceMute: { kind: "on" }, visibility: { kind: "hidden" } });
                changed.microphoneMute = { kind: "ready", muted: !muted };
                const actions = ["Mute Jarvis's voice", label, "New conversation", "Hide Jarvis", "Keyboard shortcuts"];
                const rows = [
                    { tag: "same labels", values: current, actions: actions },
                    { tag: "changed labels", values: changed, actions: ["Unmute Jarvis's voice", label, "New conversation", "Show Jarvis", "Keyboard shortcuts"] }
                ];
                for (const row of rows) {
                    widget.shell = root.shellWith(row.values);
                    const expected = ["Hide"].concat(row.actions,
                        data.readme === "" ? [] : ["Readme"], data.page === "" ? [] : ["Settings"]);
                    // Read the public snapshot before yielding; a later action
                    // lookup must not replace this independently expected order.
                    compare(JSON.stringify(widget.frameMenuEntries), JSON.stringify(expected), row.tag + " readback");
                    compare(JSON.stringify(menu.items().filter(item => item.visible).map(item => item.text)),
                        JSON.stringify(expected), row.tag + " actual menu");
                    compare(frameMenu(), menu, row.tag + " keeps the same open menu");
                }
                // Visibility is not a completed layout; mouseClick delivers
                // coordinates to the window, not directly to this row.
                // https://doc.qt.io/qt-6/qml-qttest-testcase.html#mouseClick-method
                verify(renderedFrame(menu.surface.scope), "the frame menu lays out before pointer input");
                const action = menu.items().find(item => item.text === label);
                verify(action !== undefined && action.disabledReason === "");
                if (total === 1) mouseClick(action);
                else {
                    menu.keyTo(2);
                    compare(menu.items()[menu.currentIndex], action, "keyboard and pointer choose the current microphone row");
                    keyClick(Qt.Key_Return);
                }
                tryVerify(() => root.calls.length === total);
                tryCompare(widget, "frameMenuOpen", false);
                compare(JSON.stringify(widget.frameMenuEntries), "[]");
                tryVerify(() => root.calls.length === total && widget.microphoneMuted === muted);
            }
            compare(JSON.stringify(root.calls), '[["microphone-mute",""],["microphone-mute",""]]');
            compare(JSON.stringify(root.microphoneMenuStates), '[false,false]', "both calls start after the frame menu closes");
        }

        function test_hidden_icon_keeps_shared_listening_dot_and_count() {
            const values = root.ready({ visibility: { kind: "hidden" }, conversation: { kind: "active", purpose: "conversation" },
                input: { kind: "conversation", heard: false }, capture: { kind: "closed" } });
            widget.shell = root.shellWith(values);
            compare(icon().name, "vgs-letter-j");
            compare(button().stateDot, "success", "demand, not admitted capture, draws the badge");
            compare(button().tooltip, "Jarvis: Listening (hidden)");
            compare(widget.presentationItem, button(), "the host observes the actual shared BarItem");
            compare(widget.presentationKey, values.detail.state.gen + ":listening");
            compare(collect(button(), n => n instanceof Badge && n.visible).length, 1, "no second listening badge");
            const show = widget.frameActions.find(row => row.icon === "eye");
            verify(show !== undefined && show.disabledReason === "");
            show.action();
            tryVerify(() => root.calls.length === 1);
            compare(JSON.stringify(root.calls), '[["show",""]]');
        }

        function test_hide_without_presented_widget_is_inert() {
            widget.frame = {
                hide: () => "ok",
                describe: () => ({ name: "Jarvis", page: "", readme: "", keys: [], stops: false, builtin: false, owner: "" })
            };
            widget.shell = root.shellWith(root.ready({ barIndicator: { kind: "gone" } }));
            mouseClick(button(), button().width / 2, button().height / 2, Qt.RightButton);
            tryCompare(widget, "frameMenuOpen", true);
            const menu = frameMenu();
            verify(renderedFrame(menu.surface.scope), "the frame menu lays out before pointer input");
            const hide = menu.items().find(n => n.text === "Hide Jarvis");
            verify(hide !== undefined && hide.disabledReason !== "");
            mouseClick(hide);
            compare(root.calls.length, 0);
            menu.close();
        }

        function test_space_return_and_enter_each_call_console_toggle_once() {
            for (const key of [Qt.Key_Space, Qt.Key_Return, Qt.Key_Enter]) {
                root.calls = [];
                button().forceActiveFocus();
                verify(button().activeFocus, "the button holds focus");
                keyClick(key);
                compare(JSON.stringify(root.calls), '[["console-toggle",""]]', "key " + key);
            }
        }

        // expected-log: jarvis widget: microphone-mute unknown: microphone-mute -- the widget reports a reply other than ok
        function test_a_refused_reply_is_reported() {
            root.reply = "unknown: microphone-mute";
            compare(widget.offer("microphone-mute"), "unknown: microphone-mute");
        }

        function test_an_unknown_tone_throws() {
            let message = "";
            try { widget.toneColor("loud"); } catch (e) { message = e.message; }
            compare(message, 'jarvis widget: tone "loud" is not one of calm, info, success, warning, danger, neutral');
        }
    }
}
