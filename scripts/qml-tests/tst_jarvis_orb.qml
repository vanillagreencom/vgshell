import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// Jarvis's orb moves in every state, at the state's own base rate, and the
// driving level adds to that rate through one input curve that is
// continuous and rising from 0 to 1. Each state declares its frame rate.
// Motion scale 0 stills every state. The clocks wrap at their turns and
// reset when the orb goes inactive. The Orb style setting lists five
// styles, Glass bead first and the default. The orb picks the chosen
// style's shader immediately and gives it the Gold teal palette when
// acting. The plates test checks what each style draws across its wraps.
// The offscreen renderer does not draw the shader. This test reads its
// uniforms, and scripts/smoke/rows/jarvis-bubble.sh reads window swaps.
Item {
    id: root
    width: 320
    height: 320

    ParticleOrb { id: orb; active: true; style: "glass-bead"; look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT) }

    Component {
        id: orbWindow
        Window {
            width: root.width
            height: root.height
            property alias bead: bead
            ParticleOrb { id: bead; active: true; style: "glass-bead"; look: orb.look }
        }
    }

    // The layer host has presented its first frame. The bubble still has
    // to fit a usable orb before it can report capture to the service.
    QtObject {
        id: presentedHost
        property bool visible: root.Window.window !== null && root.Window.window.visible
        property bool presented: true
        property bool presentationAvailable: true
        signal feedbackSubmitted(int serial)
        signal feedbackPresented(int serial)
        signal feedbackDiscarded(int serial)
    }
    QtObject {
        id: fixtureService
        property var sessionState: null
        property var microphoneMute: ({ kind: "ready", muted: false })
        property bool bubbleWanted: false
        property string focusedOutput: "unit"
        property bool callPlaced: true
        property var consoleBox: null
        property int hoverDelay: 500
        property string consoleKey: ""
        property string placementKey: ""
        property var effectiveKeys: null
        property var shell: ({ settings: { voiceProvider: "local", orbStyle: "glass-bead" }, status: { values: {} } })
        function attachBubble(item) {}
        function detachBubble(item) {}
        function shownApproval(item, hold) {}
    }
    Bubble {
        id: layer
        width: 1280
        height: 768
        visible: shown
        screen: ({ name: "unit" })
        service: fixtureService
    }

    TestCase {
        name: "jarvis-orb"
        when: windowShown

        function init() {
            UnitTheme.reset();
            QsWindow.window = presentedHost;
            orb.capture = 0;
            orb.playback = 0;
            orb.active = true;
            orb.style = "glass-bead";
        }
        function cleanup() {
            fixtureService.bubbleWanted = false;
            fixtureService.sessionState = null;
            fixtureService.consoleBox = null;
            QsWindow.window = null;
        }
        function shader() { return orb.data.find(item => item.fragmentShader !== undefined); }
        function clock() { return orb.data.find(item => item.reset !== undefined && item.flow !== undefined); }

        function test_console_placement_data() {
            const rows = [];
            for (const [phase, state] of [
                ["listening", { capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }],
                ["speaking", { playback: { kind: "playing" } }],
                ["state card", { forwardWait: { kind: "waiting" } }],
                ["held", { approval: { kind: "held", id: "a", gen: 1, op: 2, digest: "d", purpose: "action",
                    tool: "files.delete", physical: true, verb: "Delete", destructive: true,
                    text: "Delete draft.txt?\n/home/fixture/draft.txt" } }]
            ]) {
                for (const [name, x, width] of [
                    ["full", 0, 1280], ["inset", 22, 1236], ["left half", 22, 606], ["right half", 652, 606]
                ]) {
                    rows.push({ tag: phase + " " + name, state: state,
                        box: { output: "unit", x: x, y: 22, width: width, height: 724 } });
                }
            }
            return rows;
        }

        // A tiled console over the orb's place leaves its centre and size
        // fixed. The orb still presents a capture. The console holds the
        // text and a held request stays answerable over it.
        function test_console_placement(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            fixtureService.sessionState = Object.assign(JSON.parse(JSON.stringify(Session.initial())),
                { gen: 1, gate: { kind: "up" }, conversation: { kind: "active", purpose: "conversation" } }, data.state);
            fixtureService.bubbleWanted = true;
            const hit = findChild(layer, "orbHit");
            const drawnOrb = layer.children.length > 0 ? findChild(layer, "overlay").children.find(item => item.phase !== undefined) : null;
            verify(drawnOrb !== null && drawnOrb !== undefined, "the overlay draws its orb");
            const centre = () => drawnOrb.mapToItem(layer, drawnOrb.width / 2, drawnOrb.height / 2);
            tryCompare(layer, "capturePresented", true);
            const free = centre();
            fixtureService.consoleBox = data.box;
            verify(layer.covered, "the console covers the orb's place");
            tryCompare(layer, "capturePresented", true);
            verify(layer.captureIndicatorDrawn && hit.width > 0 && hit.height > 0);
            compare([centre().x, centre().y], [free.x, free.y], "the orb keeps its centre over the console");
            compare(drawnOrb.width, layer.look.orb.size, "the orb keeps its size over the console");
            if (data.state.forwardWait) tryCompare(findChild(layer, "textCard"), "visible", false, 2000);
            if (data.state.approval) {
                verify(findChild(layer, "textCard").visible, "a held request stays over the console");
                tryCompare(layer, "approvalWhole", true);
            }
        }

        // The motion model's table (docs/architecture/jarvis.md § Overlay
        // motion): each state's base flow, in noise units a second, and its
        // quarter turn, in milliseconds at motion scale 1, and the most
        // frames a second it draws, 0 for every frame the screen draws.
        function test_each_state_moves_at_its_base_rate_data() {
            return [
                { tag: "idle", phase: "idle", flow: 0.04, quarterTurn: 10000, frameRate: 30 },
                { tag: "muting", phase: "muting", flow: 0.03, quarterTurn: 10000, frameRate: 30 },
                { tag: "stopping", phase: "down", flow: 0.03, quarterTurn: 10000, frameRate: 0 },
                { tag: "listening", phase: "listening", flow: 0.08, quarterTurn: 8000, frameRate: 0 },
                { tag: "sending", phase: "sending", flow: 0.06, quarterTurn: 4000, frameRate: 0 },
                { tag: "thinking", phase: "thinking", flow: 0.12, quarterTurn: 1750, frameRate: 0 },
                { tag: "acting", phase: "acting", flow: 0.2, quarterTurn: 1125, frameRate: 0 },
                { tag: "speaking", phase: "speaking", flow: 0.3, quarterTurn: 7500, frameRate: 0 },
                { tag: "confirming", phase: "confirming", flow: 0.1, quarterTurn: 7000, frameRate: 0 },
                { tag: "error", phase: "error", flow: 0.04, quarterTurn: 10000, frameRate: 30 }
            ];
        }

        function test_each_state_moves_at_its_base_rate(data) {
            orb.phase = data.phase;
            compare(orb.tone.flow, data.flow);
            compare(orb.tone.quarterTurn, data.quarterTurn);
            compare(orb.tone.frameRate, data.frameRate);
        }

        // In every state, silent or not, the clocks move at motion scale
        // above 0 and advance the field and shader uniform, and stop at 0.
        function test_every_state_runs_its_driver_data() {
            const out = [];
            for (const phase of ["idle", "muting", "down", "listening", "sending", "thinking", "acting", "speaking", "confirming", "error"]) {
                out.push({ tag: phase, phase: phase, scale: 1, runs: true });
                out.push({ tag: phase + " at motion scale 0", phase: phase, scale: 0, runs: false });
            }
            return out;
        }

        function test_every_state_runs_its_driver(data) {
            compare(UnitTheme.override({ motion: { scale: data.scale } }), "ok");
            orb.phase = data.phase;
            compare(orb.moving, data.runs);
            if (!data.runs) return;
            const held = clock();
            const target = shader();
            const beforeFlow = held.flow;
            const beforeTime = target.uTime;
            tryVerify(() => held.flow > beforeFlow && target.uTime !== beforeTime, 1000,
                "the noise field and shader clock advance");
        }

        // One input curve, the same for capture and playback: 0 at 0 and 1
        // at 1, rising, with no step between neighbouring levels. Quiet
        // speech moves the orb visibly and a loud voice clearly more.
        function test_the_input_curve_is_continuous_and_rising() {
            compare(orb.response(0), 0);
            compare(orb.response(1), 1);
            let previous = orb.response(0);
            for (let i = 1; i <= 1000; i++) {
                const value = orb.response(i / 1000);
                verify(value >= previous, "rising at level " + i / 1000);
                verify(value - previous <= 0.005, "no step at level " + i / 1000 + ": " + (value - previous));
                previous = value;
            }
            verify(orb.response(0.1) >= 0.2, "quiet speech moves the orb: " + orb.response(0.1));
            verify(orb.response(0.5) >= orb.response(0.1) + 0.4, "a loud voice moves it clearly more: " + orb.response(0.5));
        }

        // The level a look reads goes through the curve; a level the look
        // does not read adds nothing. A voice at the microphone's speech
        // levels, an RMS near 0.015 when quiet and 0.05 at full voice, moves
        // the orb clearly, and room noise barely; Jarvis's own voice goes
        // through the curve as it is.
        function test_the_driving_level_goes_through_the_curve_data() {
            return [
                { tag: "a quiet voice", phase: "listening", capture: 0.015, least: 0.3 },
                { tag: "a full voice", phase: "listening", capture: 0.05, least: 0.75 },
                { tag: "room noise", phase: "listening", capture: 0.001, most: 0.05 },
                { tag: "speaking", phase: "speaking", playback: 0.3, target: 0.3 },
                { tag: "a level the look does not read", phase: "idle", capture: 0.5, playback: 0.5, target: 0 }
            ];
        }

        function test_the_driving_level_goes_through_the_curve(data) {
            orb.phase = data.phase;
            orb.capture = data.capture || 0;
            orb.playback = data.playback || 0;
            if (data.least !== undefined) verify(orb.target >= data.least, data.tag + " moves the orb " + orb.target);
            else if (data.most !== undefined) verify(orb.target <= data.most, data.tag + " moves the orb " + orb.target);
            else compare(orb.target, data.target === 0 ? 0 : orb.response(data.target));
        }

        // A clock left running for days wraps where the drawn motion
        // repeats, so the shader's float32 uniforms keep their precision:
        // one just short of its turn passes it and starts again near 0.
        function test_a_long_running_clock_stays_within_its_turn_data() {
            return [{ tag: "the flow", clock: "flow", turn: "flowTurn" }, { tag: "the twinkle", clock: "time", turn: "twinkleTurn" },
                { tag: "the swirl", clock: "swirl", turn: "swirlTurn" }];
        }

        function test_a_long_running_clock_stays_within_its_turn(data) {
            orb.phase = "speaking";
            const held = clock();
            const turn = orb[data.turn];
            verify(turn > 1, "the turn is longer than a frame's step: " + turn);
            held[data.clock] = turn - 1e-4;
            tryVerify(() => held[data.clock] < 1, 1000, "the clock passes its turn and starts again: " + held[data.clock]);
            verify(held[data.clock] >= 0, "the clock stays at or above 0: " + held[data.clock]);
        }

        function read(path) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.jarvis/" + path), false);
            request.send();
            return request;
        }

        // The setting's one list: the owner's five styles in his order,
        // Glass bead first and the default, each value naming a shader the
        // plugin ships.
        function test_the_orb_style_setting_lists_five_styles() {
            const manifest = JSON.parse(read("manifest.json").responseText);
            const entry = manifest.schema.orbStyle;
            compare(entry.type, "enum");
            compare(JSON.stringify(entry.options.map(option => option.value)),
                JSON.stringify(["glass-bead", "bubble", "eclipse", "blades", "ribbons"]));
            compare(manifest.settings.orbStyle, entry.options[0].value, "Glass bead is the default");
            for (const option of entry.options) {
                const pack = read("shaders/" + option.value + ".frag.qsb");
                verify(pack.status === 200 || pack.status === 0 && pack.responseText.length > 0,
                    option.value + " ships its shader: status " + pack.status);
            }
        }

        // The two offscreen screens in scripts/qml-unit.sh draw the same
        // logical canvas at different device scales. Read the lattice
        // count that reaches the shader for both passes.
        function test_glass_bead_cells_follow_device_pixels_data() {
            return [
                { tag: "scale 1", scale: 1, width: 102, full: 28, reduced: 28 },
                { tag: "scale 1 with a wider canvas", scale: 1, width: 128, full: 35, reduced: 34 },
                { tag: "scale 2", scale: 2, width: 102, full: 40, reduced: 34 }
            ];
        }
        function test_glass_bead_cells_follow_device_pixels(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const window = orbWindow.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            try {
                window.visible = true;
                const bead = window.bead;
                compare(bead.Screen.devicePixelRatio, data.scale);
                compare(bead.width, 102);
                bead.width = data.width;
                bead.height = data.width;
                const target = bead.data.find(item => item.fragmentShader !== undefined);
                compare(target.uShape.y, data.full, "the full lattice reaches the shader");
                bead.reduced = true;
                compare(target.uShape.y, data.reduced, "the reduced lattice reaches the shader");
            } finally {
                window.destroy();
            }
        }

        // Each style the setting offers draws its own shader from the
        // moment the orb is handed it, with no wait.
        function test_the_style_selects_its_shader_at_once() {
            const manifest = JSON.parse(read("manifest.json").responseText);
            const target = shader();
            for (const option of manifest.schema.orbStyle.options.slice().reverse()) {
                orb.style = option.value;
                verify(String(target.fragmentShader).endsWith("/shaders/" + option.value + ".frag.qsb"),
                    option.value + " draws its shader: " + target.fragmentShader);
                verify(target.visible, option.value + " draws");
            }
        }

        // Acting hands the shader the Gold teal palette: a warm gold top,
        // teal, sky blue and a deep cobalt base, a dark teal core and pale
        // gold sparks. The palette uniforms come from the look's state
        // alone, so every style draws them.
        function test_acting_draws_gold_teal() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            orb.phase = "acting";
            const target = shader();
            const gold = { uTop: "#ffd46a", uUpper: "#2cd6c2", uLower: "#1f96d8", uBottom: "#2c4ed2", uCore: "#0b3a5a", uHot: "#fff0c0" };
            for (const name in gold)
                tryVerify(() => Qt.colorEqual(target[name], gold[name]), orb.look.orb.transition + 1000,
                    name + " draws " + gold[name] + ", not " + target[name]);
        }

        function test_an_inactive_orb_resets_its_clocks() {
            orb.phase = "speaking";
            const held = clock();
            verify(held !== undefined, "the orb holds its clock");
            held.flow = 12;
            held.swirl = 1;
            held.time = 30;
            orb.active = false;
            compare(held.flow, 0);
            compare(held.swirl, 0);
            compare(held.time, 0);
        }
    }
}
