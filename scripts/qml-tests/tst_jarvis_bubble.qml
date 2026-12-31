import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// The Jarvis overlay (VGS-2949): the orb's centre stands in one place in
// every state, at the bottom middle and at the top middle; one card on the
// orb's free side shows each text once; reduced motion shows it at once;
// Stop, More's menu and a held request's answers keep their keyboard path;
// a long request on the smallest display moves neither the orb nor its
// answers and is acceptable only while drawn whole; Skydive at work takes
// the pointer on Stop's button alone. A fault's action that names a page draws the reference's
// words and opens the page; the open and the close move the overlay once;
// the Orb style setting reaches the orb at once. The service is a
// stand-in that hands the overlay a Session record.
Item {
    id: root
    width: 600
    height: 600

    property var opened: []
    property var intents: []

    // The host window of a layer that has presented its first frame, on a
    // compositor that presents every frame: each swap of the test window
    // is submitted and then presented, as OverlaySurface forwards the
    // engine's feedback. The engine numbers no frame while presentation
    // is unavailable.
    QtObject {
        id: presentedHost
        property bool presented: true
        property bool frameIndicatorDrawn: true
        property bool viewportReady: true
        property bool visible: true
        property bool presentationAvailable: true
        property int frames: 0
        signal feedbackSubmitted(int serial)
        signal feedbackPresented(int serial)
        signal feedbackDiscarded(int serial)
        property Connections swaps: Connections {
            target: root.Window.window
            function onFrameSwapped() {
                if (!presentedHost.presentationAvailable) return;
                presentedHost.frames++;
                presentedHost.feedbackSubmitted(presentedHost.frames);
                presentedHost.feedbackPresented(presentedHost.frames);
            }
        }
    }

    QtObject {
        id: service
        property var sessionState: null
        property var displayAnswer: null
        property var microphoneMute: ({ kind: "ready", muted: false })
        property bool bubbleWanted: true
        property string focusedOutput: "SMOKE-1"
        property bool callPlaced: true
        property var consoleBox: null
        // VGS's shared hover delay the service hands the overlay.
        property int hoverDelay: 200
        // How far the console's message box reaches up from its frame's
        // bottom edge, over the orb's strip (Console.qml reportFooter).
        property real consoleFooter: 0
        property var consoleKey: null
        property var placementKey: null
        property var effectiveKeys: null
        property var screenTask: null
        property var showTask: null
        property var conversationLog: []
        property var values: ({})
        property string orbStyle: "glass-bead"
        property string orbPlace: "bottom"
        // A setting's change reaches the overlay as a new shell, as the
        // core hands one.
        property var shell: ({
            settings: { voiceProvider: "local", orbStyle: service.orbStyle, orbPlace: service.orbPlace },
            status: { values: service.values },
            surfaces: { openPage: (page, tab) => { root.opened = root.opened.concat([[page, tab]]); } }
        })
        function attachBubble(bubble) {}
        function detachBubble(bubble) {}
        function intent(value) { root.intents = root.intents.concat([value]); }
        function shownApproval(item, hold) {}
    }

    Bubble {
        id: bubble
        anchors.fill: parent
        screen: ({ name: "SMOKE-1" })
        service: service
    }

    // The overlay's box alone, open on a content a case hands it.
    Component {
        id: textBox
        OverlayCard {
            look: bubble.look
            open: true
        }
    }

    // The overlay's box alone, held open on a request, whose countdown a
    // case sets second by second.
    Component {
        id: heldCard
        OverlayCard {
            look: bubble.look
            open: true
            content: ({ kind: "hold", status: "", mark: "", body: { kind: "question", text: "" } })
            hold: ({ kind: "held", purpose: "action", id: "c1", gen: 0, digest: "d1", tool: "files.delete", verb: "Delete",
                destructive: true, grantable: false, always: false, label: "", details: "", pressNeeded: false,
                text: "Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt" })
        }
    }

    UnitCase {
        name: "jarvisBubble"
        when: windowShown

        function init() {
            service.bubbleWanted = false;
            UnitTheme.reset();
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            root.opened = [];
            root.intents = [];
            // A clicked link keeps the test window's focus; Qt warns when a
            // focused item stops taking Tab as its fault clears.
            bubble.forceActiveFocus();
            service.sessionState = null;
            service.displayAnswer = null;
            service.microphoneMute = { kind: "ready", muted: false };
            service.consoleBox = null;
            service.consoleFooter = 0;
            service.screenTask = null;
            service.showTask = null;
            service.effectiveKeys = null;
            service.conversationLog = [];
            service.values = {};
            service.orbStyle = "glass-bead";
            service.orbPlace = "bottom";
            service.bubbleWanted = true;
            service.focusedOutput = "SMOKE-1";
            bubble.screen = { name: "SMOKE-1" };
            root.width = 600;
            root.height = 600;
            bubble.anchors.leftMargin = 0;
            bubble.anchors.topMargin = 0;
            mouseMove(root, 1, 1);
        }
        function cleanup() {
            service.showTask = null;
            bubble.plateLayer.parent = bubble;
            presentedHost.presented = true;
            presentedHost.frameIndicatorDrawn = true;
            QsWindow.window = null;
        }

        function collect(node, test, out) {
            if (test(node)) out.push(node);
            for (const child of node.children) collect(child, test, out);
            return out;
        }
        function shownText() {
            return displayedTextItems(bubble).filter(n => n.opacity > 0 && displayedText(n) !== "").map(n => displayedText(n));
        }
        function links() {
            return displayedTextItems(bubble).filter(n => n instanceof LinkText);
        }
        // ITEM's opacity as drawn: its own times each item's over it.
        function drawnOpacity(item) {
            let opacity = 1;
            for (let at = item; at !== null; at = at.parent) opacity *= at.opacity;
            return opacity;
        }
        function orbOf() { return collect(bubble, item => item.phase !== undefined && item.capture !== undefined, [])[0]; }
        function centreOf(item) { return item.mapToItem(bubble, item.width / 2, item.height / 2); }
        function conversation(over) {
            return Object.assign(JSON.parse(JSON.stringify(Session.initial())),
                { gate: { kind: "up" }, conversation: { kind: "active", purpose: "conversation" } }, over);
        }
        function listeningConversation() {
            service.sessionState = conversation({ capture: { kind: "open", gen: 1, op: 2, mode: "hold" } });
        }
        // A held request of TEXT, which the card's buttons answer.
        function held(text, over) {
            return conversation(Object.assign({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                approval: { kind: "held", purpose: "action", gen: 0, op: 6, id: "a1", digest: "d1", deadline: 90, shownAt: null,
                    physical: false, verb: "Delete", destructive: true, text: text, tool: "files.delete", timeoutMs: 1000,
                    cancellable: false, brain: 4, grantable: true, always: false, pressNeeded: false, label: "Deleting files", details: "" } }, over || {}));
        }
        readonly property var skydive: ({ name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" })

        // LayerHost lends the plates a separate parent. The unit host
        // forwards the plate swaps and the test advances the orb's indicator
        // feedback separately, so one window alone cannot grant a picture.
        function showScreen(task) {
            QsWindow.window = presentedHost;
            bubble.plateLayer.parent = root;
            bubble.screen = { name: "SMOKE-1", width: 620, height: 640 };
            if (task === undefined) {
                service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                    action: { kind: "running", gen: 0, op: 7, tool: "screen.show", brain: 4,
                        limit: { kind: "expired" }, cancellation: { kind: "available" } } });
                task = skydive;
            }
            service.screenTask = task;
            service.showTask = Object.assign({ monitor: "SMOKE-1", op: service.sessionState.action.brain }, task);
            const answers = [];
            const done = answer => answers.push(answer);
            bubble.screenFrame("screen.ready", done);
            compare(answers.length, 0, "the card needs a presented frame");
            tryVerify(() => answers.length === 1);
            compare(answers[0], "ok");
            bubble.screenFrame("screen.blank", done);
            verify(bubble.showBlank);
            verify(!orbOf().visible && !bubble.plateLayer.visible);
            compare(bubble.inputItems.length + bubble.plateInputItems.length, 0);
            verify(renderedFrame(bubble));
            compare(answers.length, 1, "the plate alone cannot grant capture");
            presentedHost.presented = false;
            presentedHost.frameIndicatorDrawn = false;
            presentedHost.presented = true;
            tryVerify(() => answers.length === 2);
            compare(answers[1], "ok");
            bubble.screenFrame("screen.restore", done);
            verify(!bubble.showBlank && orbOf().visible && bubble.plateLayer.visible);
            presentedHost.presented = false;
            presentedHost.frameIndicatorDrawn = true;
            presentedHost.presented = true;
            compare(answers.length, 2, "the orb alone cannot grant handoff");
            tryVerify(() => answers.length === 3);
            compare(answers[2], "ok");
            bubble.screenFrame("screen.blank", done);
            compare(answers[3], "refused: screen=unavailable");
            verify(!bubble.showBlank);
        }

        // The scripted brain ends its turn immediately after play. The first
        // player must release the drawing before the next question can ask
        // for a new blank on the same output and in the same conversation.
        function test_show_twice_through_playback() {
            let at = 0;
            service.sessionState = Session.initial();
            const step = (type, owner, fields) => {
                const event = Object.assign({ type: type, gen: owner.gen, op: owner.op, at: at += 1000 }, fields);
                service.sessionState = Session.reduce(service.sessionState, event).state;
            };
            step("snapshot", service.sessionState, { locked: false, configured: true, engine: "chained", settings: { holdToTalk: true } });
            step("indicator", service.sessionState, { shown: true, bar: "gone" });
            let first = null;
            for (const name of ["page width", "paper size"]) {
                const question = "Where is the " + name + "?";
                step("say", service.sessionState, { text: question });
                const turn = service.sessionState.turn;
                if (first === null) first = turn;
                else {
                    compare(turn.gen, first.gen);
                    verify(turn.op !== first.op);
                }
                const id = "show-" + turn.op;
                const digest = "a".repeat(64);
                step("approval", turn, { id: id, digest: digest, purpose: "action", physical: true,
                    text: "Show " + name + "?\nOpenAI sees this screen. Nothing is clicked or typed.\n" + question,
                    tool: "screen.show", timeoutMs: 30000, cancellable: true });
                const hold = service.sessionState.approval;
                step("shown", hold, { id: id });
                step("confirm", hold, { id: id, digest: digest, source: "button" });
                compare(service.sessionState.approval.kind, "none");
                const action = service.sessionState.action;
                compare(action.brain, turn.op);
                showScreen({ name: "Show " + name, phase: "working", sharedWith: "OpenAI" });
                const paper = name === "paper size";
                const y = paper ? centreOf(orbOf()).y : root.height / 2;
                const mark = { x: 220, y: y + 16, w: 180, h: 48 };
                service.showTask = Object.assign({}, service.showTask, { phase: "ending", marks: [mark],
                    size: [620, 640], inset: [20, 40] });
                step("tool-done", action, { outcome: "completed" });
                step("play", turn, { interruptible: true });
                step("brain-done", turn, {});
                const player = service.sessionState.playback;
                compare(player.source, turn.op);
                compare(service.sessionState.turn.kind, "none");
                verify(renderedFrame(bubble));
                compare(orbOf().phase, "speaking");
                compare(bubble.atTop, paper);
                compare(bubble.showMarks.length, 1);
                compare(bubble.showMarks[0].y, y - 24);
                step("played", player, {});
                // The daemon publishes screen-task null on the player's end.
                service.showTask = null;
                service.screenTask = null;
                verify(renderedFrame(bubble));
                compare(bubble.showMarks.length, 0);
                compare(bubble.atTop, false);
            }
        }

        // The layer as LayerHost stands it beside edge windows at the left
        // and the top: off the origin the service and a task count from.
        function push() {
            bubble.anchors.leftMargin = 30;
            bubble.anchors.topMargin = 50;
        }

        function test_the_console_box_counts_from_a_pushed_layer() {
            const frame = { output: "SMOKE-1", x: 100, y: 300, width: 300, height: 300 };
            service.consoleBox = frame;
            compare(JSON.stringify(bubble.consoleBox), JSON.stringify(frame));
            push();
            compare(bubble.consoleBox.x, 70);
            compare(bubble.consoleBox.y, 250);
            compare(bubble.consoleBox.output, "SMOKE-1");
            compare(bubble.consoleBox.width, 300);
            service.consoleBox = null;
            compare(bubble.consoleBox, null);
        }

        function test_show_placement_data() {
            return [
                { tag: "clear", target: "clear", top: false, moved: false },
                { tag: "bottom orb", target: "orb", top: false, moved: true },
                { tag: "top orb", target: "orb", top: true, moved: true },
                { tag: "Stop", target: "stop", top: false, moved: true },
                { tag: "card", target: "card", top: false, moved: true },
                { tag: "both places", target: "both", top: false, moved: false },
                { tag: "reserved bar", target: "bar", top: false, moved: false },
                { tag: "beside an edge window", target: "clear", top: false, moved: false, pushed: true },
                { tag: "under an edge window", target: "bar", top: false, moved: false, pushed: true }
            ];
        }
        function test_show_placement(data) {
            if (data.pushed) push();
            service.orbPlace = data.top ? "top" : "bottom";
            showScreen();
            const orb = centreOf(orbOf());
            const stop = findChild(bubble.plateLayer, "orbStop");
            const card = findChild(bubble.plateLayer, "overlayCard");
            const box = point => ({ x: point.x + 20 + bubble.x, y: point.y + 40 + bubble.y, w: 20, h: 20 });
            const points = {
                clear: [Qt.point(40, 40), Qt.point(40, 100)], orb: [orb],
                stop: [centreOf(stop)], card: [centreOf(card)],
                both: [orb, Qt.point(orb.x, bubble.look.layout.top + bubble.orbRadius)],
                bar: [Qt.point(40, -1)]
            };
            const marks = points[data.target].map(box);
            service.showTask = Object.assign({}, service.showTask, { phase: "ending", marks: marks,
                size: [620, 640], inset: [20, 40] });
            verify(renderedFrame(bubble));
            const outlines = collect(bubble, item => item.objectName === "showMark", []);
            const count = ["both", "bar"].includes(data.target) ? 0 : marks.length;
            compare(outlines.length, count);
            compare(bubble.atTop, data.moved ? !data.top : data.top);
            for (let i = 0; i < count; ++i) {
                compare(outlines[i].x, points[data.target][i].x);
                compare(outlines[i].y, points[data.target][i].y);
                verify(Qt.colorEqual(outlines[i].children[0].border.color, bubble.look.palette.accent));
                verify(Qt.colorEqual(outlines[i].border.color, bubble.look.answer.tinted.ink));
            }
            compare(bubble.plateInputItems.length, 1);
            verify(bubble.plateInputItems[0] === findChild(bubble.plateLayer, "iconPress"));
            service.showTask = null;
            compare(bubble.showMarks.length, 0);
            compare(bubble.atTop, data.top);
        }

        // Every state of a talk, as the owner's table lists them, posed on
        // the stand-in service.
        function flowRows() {
            const listening = { capture: { kind: "open", gen: 1, op: 2, mode: "conversation" } };
            const thinking = { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } };
            const tool = Object.assign({ action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4,
                limit: { kind: "expired" }, cancellation: { kind: "available" } } }, thinking);
            const speaking = { playback: { kind: "playing", gen: 0, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } };
            const heard = { transcript: { role: "user", gen: 0, text: "what is on my calendar today" } };
            const said = { transcript: { role: "assistant", gen: 0, text: "You have two meetings, at ten and at three." } };
            return [
                { tag: "idle", state: {} },
                { tag: "listening", state: listening },
                { tag: "his words", state: thinking, values: heard },
                { tag: "thinking", state: thinking, values: heard },
                { tag: "a task", state: tool },
                { tag: "the permission question", hold: true },
                { tag: "Skydive at work", state: tool, task: true },
                { tag: "the answer spoken", state: speaking, values: said },
                { tag: "the answer muted", state: Object.assign({ voiceMute: { kind: "on" } }, speaking), values: said },
                { tag: "a fault", state: { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } } },
                { tag: "the console open", state: thinking, values: heard, console: true },
                { tag: "the console open and a question", hold: true, console: true },
                { tag: "microphone muted", state: listening, muted: true, phase: "muting" },
                { tag: "stopping", state: { gate: { kind: "down", reason: "starting" } }, phase: "down" }
            ];
        }
        function pose(row) {
            QsWindow.window = presentedHost;
            service.microphoneMute = { kind: "ready", muted: row.muted === true };
            service.values = row.values || {};
            service.screenTask = row.task ? skydive : null;
            // A tiled console over the whole lower half, the orb's place
            // included, at either place.
            service.consoleBox = !row.console ? null : service.orbPlace === "top"
                ? { output: "SMOKE-1", x: 0, y: 0, width: root.width, height: root.height / 2 }
                : { output: "SMOKE-1", x: 0, y: root.height / 2, width: root.width, height: root.height / 2 };
            service.sessionState = row.hold ? held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt") : conversation(row.state);
            verify(renderedFrame(bubble));
            // The card's shape settles before it shows.
            tryVerify(() => bubble.card === bubble.cardLive, 2000, row.tag + ": the card settles");
            verify(renderedFrame(bubble));
        }
        function placeRows() {
            const rows = [];
            for (const place of ["bottom", "top"])
                for (const row of flowRows()) rows.push(Object.assign({}, row, { tag: place + ": " + row.tag, place: place }));
            return rows;
        }

        // The orb's centre is the same in every state of a talk, Stop and
        // the card included, at the place the setting names: across, the
        // layer's middle; down, the place's own edge. The overlay before
        // VGS-2949 moved it with the cards, the capsule and the console.
        function test_the_orb_never_moves_data() { return placeRows(); }
        function test_the_orb_never_moves(data) {
            service.orbPlace = data.place;
            listeningConversation();
            verify(renderedFrame(bubble));
            const orb = orbOf();
            const resting = centreOf(orb);
            compare(resting.x, root.width / 2, "the orb stands at the layer's middle");
            verify(data.place === "top" ? resting.y < root.height / 2 : resting.y > root.height / 2, "the orb stands at its place's edge");
            pose(data);
            if (data.phase) compare(orb.phase, data.phase, data.tag);
            compare([orb.width, orb.height], [102, 102], data.tag + ": the canvas stays square at 102 logical pixels");
            const at = centreOf(orb);
            compare([at.x, at.y], [resting.x, resting.y], data.tag + ": the orb's centre stays");
            const hit = findChild(bubble, "orbHit");
            if (hit.visible) {
                const hitAt = centreOf(hit);
                compare([hitAt.x, hitAt.y], [resting.x, resting.y], data.tag + ": the orb takes the pointer around its centre");
            }
            const card = findChild(bubble, "textCard");
            if (card.visible) {
                const box = card.mapToItem(bubble, 0, 0, card.width, card.height);
                verify(data.place === "top" ? box.y > at.y : box.y + box.height < at.y, data.tag + ": the card stands on the orb's free side");
            }
        }

        // Each text shows once: no two drawn items read the same words.
        function test_each_text_shows_once_data() { return placeRows(); }
        function test_each_text_shows_once(data) {
            service.orbPlace = data.place;
            pose(data);
            const drawn = shownText();
            compare(JSON.stringify(drawn.filter((text, i) => drawn.indexOf(text) !== i)), "[]", data.tag + ": " + JSON.stringify(drawn));
        }

        // The console shows the conversation: over the orb's place the card
        // keeps only a held request, and the orb keeps its size and
        // centre, taking only its own square and showing no Stop.
        function test_the_console_holds_the_text_over_the_orb() {
            QsWindow.window = presentedHost;
            service.values = { transcript: { role: "user", gen: 0, text: "what is on my calendar today" } };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            tryVerify(() => findChild(bubble, "textCard").visible, 2000, "the card shows his words");
            const orb = orbOf();
            const diameter = orb.width;
            service.consoleBox = { output: "SMOKE-1", x: 0, y: root.height / 2, width: root.width, height: root.height / 2 };
            verify(renderedFrame(bubble));
            verify(bubble.covered, "the console covers the orb's place");
            compare(orb.width, diameter, "the orb keeps its diameter");
            tryCompare(findChild(bubble, "textCard"), "visible", false, 2000, "the console shows the conversation");
            compare(findChild(bubble, "orbStop").visible, false, "the console's own Stop serves");
            const hit = findChild(bubble, "orbHit");
            verify(hit.width <= 2 * bubble.drawnRadius(orb.width), "the orb takes only its own square over the console");
            verify(bubble.consoleStrip > 0, "the console keeps the orb's strip free");
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            tryVerify(() => findChild(bubble, "textCard").visible, 2000, "a held request stays answerable over the console");
        }

        function test_the_same_words_keep_their_lines_data() {
            return [{ tag: "forms", first: "Explain in five long sentences how a rainbow forms" },
                { tag: "after", first: "Explain in five long sentences how a rainbow forms after" }];
        }

        function test_the_same_words_keep_their_lines(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            const line = findChild(bubble, "heardLine");
            const text = "Explain in five long sentences how a rainbow forms after rain.";
            const caption = (words, stage) => {
                service.values = { transcript: { role: "user", gen: 0, text: words, stage: stage } };
            };
            // His words show from the send, where a late caption can still
            // lengthen them.
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            caption(data.first, "partial");
            tryVerify(() => line.visible && line.text === data.first, 2000);
            verify(renderedFrame(bubble));
            caption(text, "partial");
            verify(renderedFrame(bubble));
            compare(line.lineCount, 2);
            const width = line.width;
            const check = () => {
                verify(renderedFrame(bubble));
                if (!line.visible) return;
                compare(line.text, text);
                compare(line.width, width);
                compare(line.lastLineText().trim(), "how a rainbow forms after rain.");
            };
            check();
            caption(text, "final");
            check();
            const until = Date.now() + bubble.look.lines.settle + 100;
            while (Date.now() < until) check();
            service.sessionState = conversation(flowRows().find(row => row.tag === "the answer spoken").state);
            check();
            while (line.visible && Date.now() < until + 2000) check();
            verify(!line.visible);
        }

        // His words past the box's three lines show their last lines, the
        // cut at the start: while he speaks he checks his newest words.
        function test_his_long_words_show_their_last_lines() {
            QsWindow.window = presentedHost;
            const text = "Can you look at my calendar for today and tell me what is on it, and also whether I have time to go to the gym "
                + "before the dentist, and if not, move the gym to tomorrow morning and tell Sam I will be late for lunch";
            service.values = { transcript: { role: "user", gen: 0, text: text } };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            const words = findChild(bubble, "heardLine");
            tryVerify(() => words.visible && words.text !== "", 2000, "his words show");
            verify(renderedFrame(bubble));
            verify(words.text.startsWith("\u2026 "), "the cut stands at the start: " + words.text);
            verify(text.endsWith(words.text.slice(2)), "his newest words stand whole at the end: " + words.text);
            // What is drawn: three lines high, the box around them, and the
            // last line ending on his last word inside the box.
            compare(words.lineCount, bubble.look.words.lines, "three lines draw");
            verify(!words.truncated, "no line is cut");
            verify(words.height >= bubble.look.words.lines * words.lineBox - 0.5, "the label is three lines high: " + words.height);
            const plate = findChild(bubble, "textCard");
            const drawn = words.mapToItem(bubble, 0, 0, words.width, words.height);
            const box = plate.mapToItem(bubble, 0, 0, plate.width, plate.height);
            verify(drawn.y >= box.y - 0.5 && drawn.y + drawn.height <= box.y + box.height + 0.5
                && drawn.x >= box.x - 0.5 && drawn.x + drawn.width <= box.x + box.width + 0.5,
                "the lines stand inside the box: " + JSON.stringify({ drawn: drawn, box: box }));
            tryVerify(() => words.lastLineText() !== null, 2000, "the last line reads");
            verify(words.lastLineText().trim().endsWith(text.split(" ").pop()), "the last line ends on his last word: " + words.lastLineText());
        }

        // A held request takes the card's body at once: his words are gone
        // on the first frame that draws the question.
        function test_his_words_leave_at_once_for_a_held_question() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.values = { transcript: { role: "user", gen: 0, text: "delete my old notes" } };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            const words = findChild(bubble, "heardLine");
            tryVerify(() => words.visible && words.opacity === 1, 2000, "his words show");
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            verify(renderedFrame(bubble));
            compare(words.visible, false, "his words are gone with the question's first frame");
        }

        // A held question over the console stands clear of what he types:
        // at the bottom wholly above the message box and its Stop, which
        // stand over the orb's strip and do not move, the list giving way
        // by the card so its last lines stay above it; at the top inside
        // the strip the console keeps free under its header. At both, on a
        // wide and an upright layer, the card stands the plates' gap past
        // the drawn orb, as Skydive's line does.
        function test_a_question_over_the_console_clears_the_message_box_data() {
            const rows = [];
            for (const place of ["bottom", "top"])
                for (const size of [[600, 600], [1440, 2560]])
                    rows.push({ tag: place + " " + size.join("x"), place: place, width: size[0], height: size[1] });
            return rows;
        }
        function test_a_question_over_the_console_clears_the_message_box(data) {
            QsWindow.window = presentedHost;
            root.width = data.width;
            root.height = data.height;
            service.orbPlace = data.place;
            const footer = 120;
            service.consoleFooter = footer;
            // A console over the whole layer, as a lone tiled console stands:
            // on a 600 px layer a shorter one leaves the question less room
            // above its 120 px message box and the orb's strip than the card
            // takes, since the bottom place's edge gap (41) lifts both.
            const frame = { output: "SMOKE-1", x: 0, y: 0, width: root.width, height: root.height };
            service.consoleBox = frame;
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            tryVerify(() => findChild(bubble, "textCard").visible, 2000, "the question shows over the console");
            verify(renderedFrame(bubble));
            verify(bubble.covered && bubble.consoleStrip > 0, "the console covers the orb and keeps its strip");
            const card = findChild(bubble, "textCard");
            const box = card.mapToItem(bubble, 0, 0, card.width, card.height);
            const gap = bubble.look.plate.gap;
            const centre = centreOf(orbOf());
            const reach = bubble.drawnRadius(orbOf().width);
            if (data.place === "bottom") {
                const messageTop = frame.y + frame.height - bubble.consoleStrip - footer;
                verify(box.y + box.height <= messageTop - gap + 0.5,
                    "the card stands above the message box and its Stop: " + JSON.stringify({ bottom: box.y + box.height, messageTop: messageTop }));
                verify(bubble.questionReach >= box.height + gap, "the list gives way by the card, so its last lines stand above it");
                verify(box.y >= frame.y, "the card stays on the console");
            } else {
                fuzzyCompare(box.y - (centre.y + reach), gap, 1, "the card stands the gap past the drawn orb");
                verify(box.y + box.height + gap <= frame.y + bubble.consoleStrip + 0.5,
                    "the card stands inside the strip under the header: " + JSON.stringify({ bottom: box.y + box.height, strip: bubble.consoleStrip }));
            }
        }

        // Reduced motion: the still orb's state is named on the card, which
        // shows whole the moment its shape settles; idle names nothing.
        function test_reduced_motion_names_the_state_at_once() {
            listeningConversation();
            tryVerify(() => bubble.cardShown, 2000, "the card opens");
            verify(renderedFrame(bubble));
            const line = findChild(bubble, "statusLine");
            compare(line.text, bubble.orbName, "the card names the still orb's state");
            compare(drawnOpacity(findChild(bubble, "statusRow")), 1, "the line shows whole at once");
            compare(drawnOpacity(findChild(bubble, "textCard")), 1, "the plate shows whole at once");
            service.sessionState = conversation({});
            tryVerify(() => !bubble.cardShown, 2000, "an idle orb names nothing");
        }

        // With motion on the orb alone shows the state: no card names it, and
        // its name stands for a pointer resting on the orb and for a screen
        // reader.
        function test_the_orb_alone_shows_its_state() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            for (const over of [{ capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }, { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } },
                    { playback: { kind: "playing", gen: 0, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } }]) {
                service.sessionState = conversation(over);
                wait(bubble.look.lines.settle + 100);
                compare(bubble.cardShown, false, "no card names " + bubble.phase);
                const hit = findChild(bubble, "orbHit");
                verify(bubble.orbName !== "" && hit.Accessible.name === bubble.orbName, "the orb names " + bubble.phase + " for a screen reader");
            }
        }

        function test_stop_and_more_keep_their_targets_data() {
            return [{ tag: "bottom" }, { tag: "top" }];
        }

        function test_stop_and_more_keep_their_targets(data) {
            service.orbPlace = data.tag;
            const speaking = flowRows().find(row => row.tag === "the answer spoken").state;
            const stop = findChild(bubble, "orbStop");
            const more = findChild(bubble, "orbMore");
            service.sessionState = conversation(speaking);
            tryCompare(stop, "visible", true);
            tryCompare(more, "visible", false);
            const target = centreOf(stop);
            mouseMove(bubble, target.x, target.y);
            tryCompare(more, "visible", true);
            wait(1000);
            mouseClick(bubble, target.x, target.y);
            compare(root.intents, ["stop"]);
            compare(bubble.menuOpened, false);
            compare(centreOf(stop), target);
            // A press just inside the drawn circle is Stop's on every side,
            // the orb's press area ends before the circle begins, and More's
            // begins where Stop's ends.
            const hit = findChild(bubble, "orbHit");
            const pill = findChild(bubble, "iconPill");
            const box = pill.mapToItem(bubble, 0, 0);
            for (const [side, x, y] of [["toward the orb", box.x + 0.5, target.y], ["away from the orb", box.x + pill.width - 0.5, target.y],
                    ["above", target.x, box.y + 0.5]]) {
                root.intents = [];
                mouseMove(bubble, x, y);
                tryCompare(stop, "hovered", true, 1000, side);
                mouseClick(bubble, x, y);
                compare([side, root.intents, bubble.menuOpened], [side, ["stop"], false]);
            }
            root.intents = [];
            mouseClick(bubble, target.x, stop.mapToItem(bubble, 0, stop.height).y + 0.5);
            compare(root.intents, [], "the two press areas meet and do not overlap");
            tryCompare(bubble, "menuOpened", true);
            keyClick(Qt.Key_Escape);
            tryCompare(bubble, "menuOpened", false);
            compare(pill.mapToItem(bubble, 0, 0).x - hit.mapToItem(bubble, hit.width, 0).x, bubble.look.plate.gap);
            compare([stop.width, stop.height, pill.width], [24, 24, 28]);
            root.intents = ["stop"];
            mouseMove(bubble, 1, 1);
            tryCompare(more, "visible", false, bubble.look.icon.hold + 1000);
            compare(centreOf(stop), target);
            service.sessionState = Session.reduce(service.sessionState, { type: "stop", at: 1 }).state;
            compare(service.sessionState.playback.kind, "flushing");
            compare(Session.canStop(service.sessionState), false);
            tryCompare(stop, "visible", false);

            const orb = centreOf(orbOf());
            mouseMove(bubble, orb.x, orb.y);
            tryCompare(more, "visible", true);
            const menuTarget = centreOf(more);
            mouseMove(bubble, menuTarget.x, menuTarget.y);
            tryCompare(more, "hovered", true);
            service.sessionState = conversation(speaking);
            tryCompare(stop, "visible", true);
            wait(1000);
            compare(centreOf(more), menuTarget);
            compare(more.hovered, true);
            mouseClick(bubble, menuTarget.x, menuTarget.y);
            tryCompare(bubble, "menuOpened", true);
            compare(root.intents, ["stop"]);
            compare(centreOf(more), menuTarget);
        }

        // Send takes Stop's place while sound without a pause holds the words
        // back. It keeps its place as the noise falls and rises, and turns
        // into Stop as the words go, with no gap between the two.
        function test_send_keeps_its_place() {
            const listening = conversation({ capture: { kind: "open", gen: 1, op: 2, mode: "conversation" }, input: { kind: "conversation", heard: false },
                indicator: { kind: "shown" } });
            service.sessionState = listening;
            const button = findChild(bubble, "orbStop");
            compare(button.visible, false, "a call that hears pauses shows no Send");
            const at = (state, event) => Session.reduce(state, Object.assign({ gen: 1, op: 2, device: "fixture.mic" }, event)).state;
            const loud = at(listening, { type: "input-unbroken", at: 15 });
            service.sessionState = loud;
            tryCompare(button, "opacity", 1);
            compare([button.visible, button.label], [true, "Send"]);
            const place = centreOf(button);
            let changes = 0;
            button.opacityChanged.connect(() => ++changes);
            service.sessionState = at(loud, { type: "input-sound", at: 16 });
            service.sessionState = at(service.sessionState, { type: "input-unbroken", at: 17 });
            wait(bubble.look.icon.fade + 100);
            compare(changes, 0, "noise that falls and rises moves nothing");
            mouseClick(bubble, place.x, place.y);
            compare(root.intents, ["send"]);
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 1, op: 4, deadline: 70, origin: 4 } });
            compare([button.visible, button.opacity, button.label], [true, 1, "Stop Jarvis"]);
            compare(centreOf(button), place);
        }

        // The keyboard path: the Stop key works with no hint on the
        // overlay, so Stop's and More's tooltips name no key; More's menu
        // holds the bar menu's entries, both mutes and Close among them,
        // and a held request's answers name no keys.
        function test_the_keyboard_path_stays() {
            service.effectiveKeys = { talk: "SUPER+code:44", "voice-mute": "SUPER+CTRL+M", stop: "SUPER+CTRL+X", close: null,
                confirm: "SUPER+CTRL+Y", deny: null, console: "SUPER+ALT+C" };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            const stop = findChild(bubble, "orbStop");
            tryVerify(() => stop.visible, 2000, "Stop shows while work can be stopped, with no hover");
            compare(stop.tooltip, stop.label, "Stop's tooltip names no key");
            compare(findChild(bubble, "orbMore").tooltip, "More", "More's tooltip names no key");
            // Stop and More take the size of the shell's other icon buttons.
            for (const name of ["orbStop", "orbMore"]) {
                const button = findChild(bubble, name);
                compare([button.width, button.height, button.contentItem.size],
                    [Theme.size.control.sm, Theme.size.control.sm, Theme.button.size.sm.icon], name + " takes the shared small size");
            }
            const hit = findChild(bubble, "orbHit");
            mouseClick(hit, hit.width / 2, hit.height / 2);
            tryCompare(bubble, "menuOpened", true, 1000, "a press on the orb opens More's menu");
            const intents = bubble.menuEntries.map(entry => entry.intent);
            for (const intent of ["voice-mute", "microphone-mute", "close", "hide"])
                verify(intents.indexOf(intent) !== -1, "More's menu holds " + intent);
            compare(bubble.menuTexts.length, bubble.menuEntries.length, "the menu draws every entry");
            const page = bubble.menuEntries.find(entry => entry.page !== undefined);
            bubble.runEntry(page);
            compare(JSON.stringify(root.opened), JSON.stringify([[page.page, page.tab]]), "Key hints opens its page");
            collect(bubble, item => item instanceof Menu, [])[0].close();
            tryCompare(bubble, "menuOpened", false, 1000);
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            verify(renderedFrame(bubble));
            const answers = collect(bubble.plateLayer, item => item.form !== undefined && item.quiet !== undefined && item.visible, []);
            compare(answers.length, 2, "two answers");
            for (const answer of answers)
                compare(answer.children.filter(child => child instanceof Tooltip).length, 0);
            compare(stop.visible, false, "Cancel answers what Stop would, so Stop steps aside");
        }

        // The longest request on the smallest display: neither the orb nor
        // the answers' row move (the box takes its text's width, so an
        // answer's x follows the box's width), a long payload scrolls, and a
        // question taller than the layer is never acceptable, since it
        // cannot draw whole.
        function test_a_long_request_moves_neither_the_orb_nor_its_answers() {
            QsWindow.window = presentedHost;
            root.width = 1280;
            root.height = 800;
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            verify(renderedFrame(bubble));
            const orb = orbOf();
            const cancel = collect(bubble.plateLayer, item => item.text === "Cancel" && item.clicked !== undefined, [])[0];
            const orbAt = centreOf(orb);
            const cancelAt = centreOf(cancel);
            verify(bubble.approvalWhole, "a short request draws whole");
            const body = [];
            for (let i = 1; i <= 400; i++) body.push("line " + i + " of the new notes");
            service.sessionState = held("Write notes.txt?\n/home/sam/notes.txt\n" + body.join("\n"),
                { approval: Object.assign({}, held("").approval, { id: "a2", digest: "d2", tool: "files.write", verb: "Write", destructive: false,
                    text: "Write notes.txt?\n/home/sam/notes.txt\n" + body.join("\n") }) });
            verify(renderedFrame(bubble));
            compare([centreOf(orb).x, centreOf(orb).y], [orbAt.x, orbAt.y], "a long payload leaves the orb");
            compare(centreOf(cancel).y, cancelAt.y, "a long payload leaves the answers' row");
            verify(cancel.mapToItem(bubble, 0, 0).x >= 0, "the answers stay on the layer");
            verify(bubble.approvalWhole, "the payload scrolls inside the layer and the request stays whole");
            const question = body.join(" and ");
            service.sessionState = held(question, { approval: Object.assign({}, held("").approval, { id: "a3", digest: "d3", purpose: "release",
                tool: "release", text: question }) });
            verify(renderedFrame(bubble));
            compare([centreOf(orb).x, centreOf(orb).y], [orbAt.x, orbAt.y], "a question past the layer leaves the orb");
            compare(centreOf(cancel).y, cancelAt.y, "a question past the layer leaves the answers' row");
            compare(bubble.approvalWhole, false, "a question the layer cannot draw whole is not acceptable");
        }

        // Skydive at work: the orb, the task's line with its receiver
        // and Stop alone beside the orb, which takes the pointer on its own
        // button alone, so a click meant for the page beneath lands on
        // Jarvis only there. A press on Stop sends Stop at once; a held
        // request's card alone takes the pointer while it holds.
        function test_skydive_takes_the_pointer_on_stop_alone() {
            QsWindow.window = presentedHost;
            service.effectiveKeys = { stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } });
            service.screenTask = skydive;
            tryVerify(() => bubble.card.kind === "screen", 2000, "the card holds the task's line");
            verify(renderedFrame(bubble));
            compare(orbOf().width, bubble.look.orb.size, "the orb keeps its size");
            const stop = findChild(bubble, "orbStop");
            verify(stop.visible, "Stop stands beside the orb");
            compare(findChild(bubble, "orbMore").visible, false, "More does not");
            // The plates draw in the overlay's own layer here, so its input
            // holds theirs (Bubble.inputItems): Stop alone in both.
            for (const items of [bubble.inputItems, bubble.plateInputItems]) {
                compare(items.length, 1, "one item takes the pointer");
                verify(items[0] === findChild(bubble, "iconPress"), "Stop's own press area takes it");
            }
            const orb = centreOf(orbOf());
            const at = centreOf(stop);
            verify(at.x > orb.x + bubble.drawnRadius(orbOf().width), "Stop stands beside the orb, away from the middle");
            compare(stop.tooltip, stop.label, "Stop names no key");
            root.intents = [];
            mouseClick(stop, stop.width / 2, stop.height / 2);
            compare(JSON.stringify(root.intents), JSON.stringify(["stop"]), "a press on Stop sends Stop");
            service.sessionState = held("Fill the expense form\nOpenAI sees this screen.");
            verify(renderedFrame(bubble));
            const answers = bubble.plateInputItems.map(item => item.text);
            verify(answers.indexOf("Cancel") !== -1 && answers.indexOf("Delete") !== -1, "a held request's answers take the pointer: " + JSON.stringify(answers));
            verify(bubble.plateInputItems.indexOf(stop) === -1, "Cancel answers what Stop would, so Stop steps aside");
        }

        // Skydive's line holds the task's name alone, centred, with no
        // receiver's word and no space for it: the shared screen's mark
        // stands alone on the box's border far from the orb, its middle on
        // the border line, past the corner, at both places and both
        // shapes, and the screen reader keeps its sentence. No tooltip
        // names it.
        function test_the_mark_stands_alone_on_the_border_data() {
            const rows = [];
            for (const place of ["bottom", "top"])
                for (const shape of ["rounded", "square"])
                    rows.push({ tag: place + " " + shape, place: place, shape: shape });
            return rows;
        }
        function test_the_mark_stands_alone_on_the_border(data) {
            Theme.appearanceInput = JSON.stringify({ cardShape: data.shape });
            try {
                QsWindow.window = presentedHost;
                service.orbPlace = data.place;
                service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                    action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } });
                service.screenTask = skydive;
                tryVerify(() => bubble.card.kind === "screen", 2000, "the card holds the task's line");
                verify(renderedFrame(bubble));
                compare(JSON.stringify(shownText()), JSON.stringify([skydive.name]), "the line holds the name alone");
                const card = findChild(bubble, "overlayCard");
                const plate = findChild(bubble, "textCard");
                const line = findChild(bubble, "statusLine");
                const middle = line.mapToItem(card, line.width / 2, 0).x;
                verify(Math.abs(middle - card.width / 2) <= 1, "the name stands on the box's middle: " + middle + " of " + card.width);
                const mark = findChild(bubble, "skydiveMark");
                verify(mark.visible, "the mark draws");
                compare(mark.Accessible.name, "Your screen is shared with OpenAI", "the screen reader's sentence");
                compare(collect(mark, item => item instanceof Tooltip, []).length, 0, "no tooltip");
                const at = mark.mapToItem(card, mark.width / 2, mark.height / 2);
                const edge = data.place === "top" ? card.height : 0;
                verify(Math.abs(at.y - edge) <= 0.5, "the mark's middle stands on the border far from the orb: " + at.y + " for " + edge);
                const left = plate.mapToItem(card, 0, 0).x;
                verify(mark.mapToItem(card, 0, 0).x >= left + plate.corner - 0.5, "the mark stands past the corner");
                verify(at.x < card.width / 2, "the mark stands on the left");
            } finally {
                Theme.appearanceInput = "";
            }
        }

        // The edge light moves only on a box that brings something: his
        // words, a muted answer, a question and a problem. The still orb's
        // state name, Skydive's line and the capsule with Stop and More
        // keep the still thin rim.
        function test_only_a_box_that_brings_something_moves_its_edge_data() {
            const rows = flowRows();
            const pick = (tag, edge) => Object.assign({}, rows.find(row => row.tag === tag), { edge: edge });
            return [pick("his words", true), pick("the answer muted", true), pick("the permission question", true),
                pick("a fault", true), pick("listening", false), pick("Skydive at work", false)];
        }
        function test_only_a_box_that_brings_something_moves_its_edge(data) {
            pose(data);
            verify(bubble.cardShown, "a box shows");
            compare(findChild(bubble, "textCard").edgeShown, data.edge, "the box's moving edge light");
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            service.screenTask = null;
            tryVerify(() => findChild(bubble, "orbStop").visible, 2000, "Stop shows");
            compare(findChild(bubble, "iconPill").edgeShown, false, "the capsule keeps the still rim");
        }

        // A larger text size widens the Skydive line up to the layer's
        // margin before its name gives way, since its receiver's mark grows
        // with it: a short name stays whole on a 1440 and a 3008 wide
        // layer, and a long one gives way before the mark.
        function test_a_larger_text_keeps_a_short_task_name_whole_data() {
            const rows = [];
            for (const width of [1440, 3008])
                for (const size of [15, 24])
                    rows.push({ tag: width + " at " + size, width: width, size: size });
            return rows;
        }
        function test_a_larger_text_keeps_a_short_task_name_whole(data) {
            compare(UnitTheme.override({ font: { size: data.size }, motion: { scale: 0 } }), "ok");
            QsWindow.window = presentedHost;
            root.width = data.width;
            root.height = 900;
            service.effectiveKeys = { stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } });
            service.screenTask = { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" };
            tryVerify(() => bubble.card.kind === "screen", 2000, "the card holds the task's line");
            verify(renderedFrame(bubble));
            const name = findChild(bubble, "statusLine");
            verify(!name.truncated, "the short name stays whole: " + name.width + " of " + name.implicitWidth);
            // Wider than a 3008 wide layer at the smaller size; the card's
            // shape settles before its new name shows (the look's lines.settle).
            const long = "Reconcile every expense report since January ".repeat(16).trim();
            service.screenTask = { name: long, phase: "working", sharedWith: "OpenAI" };
            tryCompare(name, "text", long, 2000, "the long name takes the line");
            verify(renderedFrame(bubble));
            verify(name.truncated, "a long name gives way");
            const card = findChild(bubble, "textCard");
            const mark = findChild(bubble, "skydiveMark");
            verify(mark.visible, "the mark stays");
            const right = mark.mapToItem(card, mark.width, 0).x;
            verify(right <= card.width, "the mark stays on the card: " + right + " of " + card.width);
            verify(card.mapToItem(bubble, 0, 0).x >= 0 && card.mapToItem(bubble, card.width, 0).x <= root.width, "the line stays on the layer");
        }

        // A screen line's wider width ends with its task: a fault that comes
        // while Skydive works draws its step within the card's usual width.
        function test_a_fault_after_a_wide_screen_line_keeps_the_usual_width() {
            compare(UnitTheme.override({ font: { size: 24 }, motion: { scale: 0 } }), "ok");
            QsWindow.window = presentedHost;
            root.width = 3008;
            root.height = 900;
            service.effectiveKeys = { stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" };
            const running = { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
            service.sessionState = conversation(running);
            service.screenTask = { name: "Reconcile every expense report since January ".repeat(8).trim(), phase: "working", sharedWith: "OpenAI" };
            tryVerify(() => bubble.card.kind === "screen", 2000, "the card holds the task's line");
            verify(renderedFrame(bubble));
            const card = findChild(bubble, "overlayCard");
            verify(card.contentWidth > card.maxWidth, "the screen line runs past the usual width: " + card.contentWidth);
            service.sessionState = conversation(Object.assign({}, running, { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }));
            tryVerify(() => bubble.card.kind === "fault", 2000, "the fault takes the card");
            verify(renderedFrame(bubble));
            const step = displayedTextItems(bubble).filter(item => item instanceof LinkText && item.visible)[0];
            verify(step !== undefined, "the fault's step draws");
            verify(step.width <= card.maxWidth + 0.5, "the step keeps the card's usual width: " + step.width + " of " + card.maxWidth);
        }

        // Into Skydive and back, at both places, at every frame of the
        // box's width move, the box stays clear of the orb. Every line the
        // box draws stands inside the plate's border, so no word draws
        // outside it.
        function test_the_box_follows_the_drawn_orb_data() {
            return [{ tag: "bottom", place: "bottom" }, { tag: "top", place: "top" }];
        }
        function test_the_box_follows_the_drawn_orb(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            root.width = 1440;
            root.height = 900;
            service.orbPlace = data.place;
            service.effectiveKeys = { stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" };
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            const orb = orbOf();
            const plate = findChild(bubble, "textCard");
            const content = findChild(bubble, "cardContent");
            const box = findChild(bubble, "overlayCard");
            tryVerify(() => plate.visible && orb.width === bubble.look.orb.size, 2000, "the question shows beside the orb");
            verify(renderedFrame(bubble));
            const check = label => {
                compare(orb.width, bubble.look.orb.size, label + ": the orb keeps its size");
                const at = centreOf(orb);
                const reach = bubble.drawnRadius(orb.width);
                const rect = plate.mapToItem(bubble, 0, 0, plate.width, plate.height);
                verify(data.place === "top" ? rect.y >= at.y + reach - 0.5 : rect.y + rect.height <= at.y - reach + 0.5,
                    label + ": the box clears the drawn orb: " + JSON.stringify({ box: [rect.y, rect.height], centre: at.y, reach: reach }));
                const clip = content.mapToItem(bubble, 0, 0, content.width, content.height);
                verify(content.clip && Math.abs(clip.x - rect.x) < 0.5 && Math.abs(clip.width - rect.width) < 0.5,
                    label + ": the box's lines are clipped to the plate: " + JSON.stringify({ clip: [clip.x, clip.width], plate: [rect.x, rect.width] }));
                for (const item of displayedTextItems(bubble).filter(n => n.visible && n.opacity > 0 && displayedText(n) !== "")) {
                    let inside = false;
                    for (let at = item; at !== null; at = at.parent) if (at === content) inside = true;
                    if (box.textItems.indexOf(item) !== -1 || inside) verify(inside, label + ": a line stands outside the clip: " + displayedText(item));
                }
            };
            const settle = label => {
                let frames = 0;
                do {
                    verify(renderedFrame(bubble));
                    check(label + " frame " + frames);
                    frames++;
                } while ((bubble.card !== bubble.cardLive || Math.abs(plate.width - box.width) > 0.5) && frames < 200);
                verify(frames < 200, label + ": the motion ends");
            };
            const running = { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
            service.screenTask = { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" };
            service.sessionState = conversation(running);
            settle("into Skydive");
            service.screenTask = null;
            service.values = { transcript: { role: "assistant", gen: 0, text: "You have three things today. The design review is at ten." } };
            service.sessionState = conversation({ voiceMute: { kind: "on" }, turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } });
            settle("back to the answer");
        }

        function test_muted_duplex_words_run_ahead_of_the_spoken_caption() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            const speaking = flowRows().find(row => row.tag === "the answer spoken").state;
            service.sessionState = conversation(Object.assign({ voiceMute: { kind: "on" }, engine: { kind: "duplex" } }, speaking));
            const words = findChild(bubble, "answerWords");
            const text = "One. Two. Three.";
            service.displayAnswer = { gen: 0, op: 4, first: 0, text: text };
            service.values = { transcript: { role: "assistant", gen: 0, text: "First." } };
            compare(words.stepDuration, 60);
            const start = Date.now();
            const times = [];
            while (words.count < 3 && Date.now() < start + 2000) {
                verify(renderedFrame(bubble));
                if (words.count > times.length) times.push([words.count, Date.now() - start]);
                compare(words.shown, text.split(" ").slice(0, words.count).join(" "));
            }
            compare(words.shown, text, "words drawn at elapsed ms " + JSON.stringify(times));
            service.values = { transcript: { role: "assistant", gen: 0, text: "First. Second." } };
            verify(renderedFrame(bubble));
            compare(words.shown, text);
            service.displayAnswer = { gen: 0, op: 4, first: 1, text: "Two. Three. Four." };
            compare(words.shown, "Two. Three.", "the retained words do not replay");
            tryCompare(words, "shown", "Two. Three. Four.");
            service.displayAnswer = null;
            compare(bubble.answerText, "");
            tryCompare(words, "shown", "", 1000);
        }

        // From the Skydive line to a muted answer at the top place, the box
        // keeps the line until the answer's first word, and no frame of the
        // reveal drops it below one line's height.
        function test_an_answer_box_keeps_a_line_before_its_first_word() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.orbPlace = "top";
            service.effectiveKeys = { stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" };
            const running = { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 }, voiceMute: { kind: "on" },
                action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
            service.screenTask = { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" };
            service.sessionState = conversation(running);
            tryVerify(() => bubble.card.kind === "screen", 2000, "the Skydive line shows");
            verify(renderedFrame(bubble));
            const box = findChild(bubble, "overlayCard");
            const words = findChild(bubble, "answerWords");
            const floor = 2 * box.padding + words.lineBox;
            service.screenTask = null;
            service.values = { transcript: { role: "assistant", gen: 0, text: "You have three things today. The design review is at ten." } };
            service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 }, voiceMute: { kind: "on" } });
            // The Skydive line's box (two paddings and its one line in the
            // value role) holds until the answer's first word draws; the answer's
            // box never stands below two paddings and one body line, and no
            // frame drops the box below both what it stood at and that floor.
            let frames = 0;
            let last = box.height;
            do {
                verify(renderedFrame(bubble));
                if (box.visible && box.open) {
                    if (box.face.body.kind === "answer")
                        verify(box.height >= floor - 0.5, "frame " + frames + ": the open answer box keeps a line: " + box.height + " of " + floor);
                    verify(box.height >= Math.min(last, floor) - 0.5, "frame " + frames + ": the box never dips: " + box.height + " after " + last);
                    last = box.height;
                }
                frames++;
            } while (!(bubble.card.body.kind === "answer" && words.count > 0 && words.settled) && frames < 300);
            verify(frames < 300, "the answer is revealed");
        }

        // Under the user's Square card shape (Appearance > UI, cardShape),
        // as the notification and launcher cards take it, no box, answer or
        // Always allow box of the overlay rounds, the capsule beside the orb
        // included; the Stop it holds is a mark and keeps its round form.
        function test_square_cards_square_every_box() {
            QsWindow.window = presentedHost;
            Theme.appearanceInput = JSON.stringify({ cardShape: "square" });
            try {
                tryCompare(bubble.look.shape, "round", 0, 1000, "the look takes the Square shape");
                service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
                tryVerify(() => findChild(bubble, "textCard").visible, 2000, "the question shows");
                verify(renderedFrame(bubble));
                compare(findChild(bubble, "textCard").corner, 0, "the card is square");
                const answers = findChild(bubble, "overlayCard").answerItems.filter(item => item.radius !== undefined && item.text !== undefined);
                verify(answers.length >= 2, "the answers draw");
                for (const answer of answers) compare(answer.radius, 0, answer.text + " is square");
                const box = collect(findChild(bubble, "alwaysAllow"), item => item.border !== undefined && item.radius !== undefined, [])[0];
                verify(box !== undefined, "Always allow draws its box");
                compare(box.radius, 0, "Always allow's box is square");
                service.sessionState = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                    action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } });
                const stop = findChild(bubble, "orbStop");
                tryVerify(() => stop.visible, 2000, "Stop shows beside the orb");
                verify(renderedFrame(bubble));
                compare(findChild(bubble, "iconPill").corner, 0, "the capsule is square");
                compare(stop.width, stop.height, "Stop keeps its round form");
            } finally {
                Theme.appearanceInput = "";
            }
        }

        // The held request's last ten seconds: before them no running-out
        // border and no number; then the card's own bottom border runs out
        // in the accent, full at ten seconds and half at five, inside the
        // card's outline with its corner, Rounded and Square alike; one
        // number counts beside it, and with motion off the number alone.
        function test_the_border_runs_out_in_the_last_ten_seconds_data() {
            return [{ tag: "rounded", shape: "rounded" }, { tag: "square", shape: "square" }];
        }
        function test_the_border_runs_out_in_the_last_ten_seconds(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            Theme.appearanceInput = JSON.stringify({ cardShape: data.shape });
            try {
                tryCompare(bubble.look.shape, "round", data.shape === "square" ? 0 : 1, 1000, "the look takes the shape");
                const card = createTemporaryObject(heldCard, root, { holdLeft: 60 });
                verify(card !== null);
                verify(renderedFrame(card));
                const line = findChild(card, "timeRunOut");
                const outline = findChild(card, "timeRunOutLine");
                const number = findChild(card, "timeLeft");
                const plate = findChild(card, "textCard");
                for (const left of [60, 30, 11]) {
                    card.holdLeft = left;
                    compare(line.visible, false, left + " s: no running-out border");
                    compare(number.visible, false, left + " s: no number");
                }
                card.holdLeft = 10;
                verify(line.visible && number.visible, "10 s: the border runs out with its number");
                fuzzyCompare(line.width, plate.width, 0.5, "10 s: the border runs the card's whole width");
                card.holdLeft = 5;
                tryVerify(() => Math.abs(line.width - plate.width / 2) < 0.5, card.holdStep + 1000, "5 s: the border runs half the card's width");
                compare(number.text, "5s", "one number counts beside it");
                compare(String(outline.border.color), String(Qt.color(card.look.palette.accent)), "in the theme's accent");
                compare(outline.radius, plate.corner, "on the card's own corner");
                if (data.shape === "square") compare(outline.radius, 0, "square under Square");
                const box = line.mapToItem(card, 0, 0, line.width, line.height);
                verify(box.x >= plate.x - 0.5 && box.x + box.width <= plate.x + plate.width + 0.5
                    && box.y >= -0.5 && box.y + box.height <= card.height + 0.5, "the border lies inside the card's outline: " + JSON.stringify(box));
                compare(outline.mapToItem(card, 0, outline.height).y, card.height, "on the card's bottom edge, no inset");
                compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
                compare(line.visible, false, "with motion off the border does not run");
                compare(number.visible, true, "the number alone counts");
            } finally {
                Theme.appearanceInput = "";
            }
        }

        // A pointer resting on the orb names its state in the overlay's one
        // box, where every box stands, after the shared hover delay
        // (service.hoverDelay), with the orb's own name, and the name goes
        // the moment the pointer leaves. No tooltip names it any more.
        function test_a_resting_pointer_names_the_state_data() {
            const tool = { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
            return [
                { tag: "ready", over: {}, name: "Ready" },
                { tag: "listening", over: { capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }, name: "Listening" },
                { tag: "thinking", over: { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } }, name: "Thinking" },
                { tag: "working", over: tool, name: "Working" },
                { tag: "speaking", over: { playback: { kind: "playing", gen: 0, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } }, name: "Speaking" },
                { tag: "a red orb", over: { fault: { kind: "error", reason: "jarvis-test=unknown", category: "other" } }, name: "" }
            ];
        }
        function test_a_resting_pointer_names_the_state(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.sessionState = conversation(data.over);
            // The card a case before left settles first (the look's
            // lines.settle), so it reads no box but its own.
            tryVerify(() => bubble.card === bubble.cardLive, 2000, "the card settles");
            verify(renderedFrame(bubble));
            const name = data.name === "" ? bubble.orbName : data.name;
            verify(name !== "", "the orb has a name");
            compare(bubble.orbName, name, "the orb's one name");
            const orbHit = findChild(bubble, "orbHit");
            compare(collect(orbHit, item => item instanceof Tooltip, []).length, 0, "no tooltip names the state");
            const centre = centreOf(orbOf());
            mouseMove(root, centre.x, centre.y);
            verify(renderedFrame(bubble));
            compare(bubble.card.status, "", "a passing pointer names nothing before the hover delay");
            tryVerify(() => bubble.card.status === name && findChild(bubble, "statusLine").visible, 2000, "the resting pointer names " + name);
            const box = findChild(bubble, "textCard").mapToItem(bubble, 0, 0, findChild(bubble, "textCard").width, findChild(bubble, "textCard").height);
            verify(box.y + box.height <= centre.y - bubble.drawnRadius(orbOf().width) + 0.5, "the name stands where every box stands, above the orb");
            mouseMove(root, 1, 1);
            verify(renderedFrame(bubble));
            compare(bubble.card.status, "", "the name goes at once");
            compare(bubble.cardShown, false, "and its box with it");
        }

        // The name stays away while another box is open: his words, a muted
        // answer, a question and a problem line already say what happens,
        // and while Skydive works its line stands there and the orb takes no
        // pointer.
        function test_a_resting_pointer_keeps_away_from_an_open_box_data() {
            return [
                { tag: "his words", over: { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } }, values: { transcript: { role: "user", gen: 0, text: "what is on today" } } },
                { tag: "a muted answer", over: { voiceMute: { kind: "on" } }, values: { transcript: { role: "assistant", gen: 0, text: "You have two meetings." } } },
                { tag: "a question", hold: true },
                { tag: "a problem line", over: { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } } },
                { tag: "the Skydive line", task: true, over: { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                    action: { kind: "running", gen: 0, op: 7, tool: "browser", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } } }
            ];
        }
        function test_a_resting_pointer_keeps_away_from_an_open_box(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.values = data.values || {};
            service.screenTask = data.task ? { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" } : null;
            service.sessionState = data.hold ? held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt") : conversation(data.over);
            tryVerify(() => bubble.cardShown && bubble.card === bubble.cardLive, 2000, "the box is open");
            const before = JSON.stringify(bubble.card);
            const centre = centreOf(orbOf());
            mouseMove(root, centre.x, centre.y);
            wait(service.hoverDelay + bubble.look.lines.settle + 100);
            compare(bubble.orbPointed && bubble.card.status === bubble.orbName, false, "the box keeps the place: " + JSON.stringify(bubble.card));
            compare(JSON.stringify(bubble.card), before, "the open box is unchanged");
            mouseMove(root, 1, 1);
        }

        // The seconds' number stands whole inside the card beside the
        // title's first line, at the larger and largest text sizes, with a
        // long German title, under both shapes, and overlaps no other line;
        // the title keeps its room from the start, so the number moves no
        // line when it comes.
        function test_the_seconds_stand_inside_the_card_data() {
            const rows = [];
            for (const size of [20, 28])
                for (const shape of ["rounded", "square"])
                    rows.push({ tag: size + " " + shape, size: size, shape: shape });
            return rows;
        }
        function test_the_seconds_stand_inside_the_card(data) {
            compare(UnitTheme.override({ font: { size: data.size }, motion: { scale: 0 } }), "ok");
            Theme.appearanceInput = JSON.stringify({ cardShape: data.shape });
            try {
                const name = "Datenschutzgrundverordnungskonformitaetspruefung der Quartalsberichte und Kundenvertraege";
                const card = createTemporaryObject(heldCard, root, { holdLeft: 30, hold: { kind: "held", purpose: "release", id: "g1", gen: 0,
                    digest: "d1", tool: "release", verb: "Confirm", destructive: false, grantable: false, always: false, label: "",
                    details: "", pressNeeded: false, text: name + " an Dana senden?" } });
                verify(card !== null);
                verify(renderedFrame(card));
                const lines = () => displayedTextItems(card).filter(item => item.visible && item.objectName !== "timeLeft" && displayedText(item) !== "")
                    .map(item => item.mapToItem(card, 0, 0, item.width, item.height));
                const before = JSON.stringify(lines());
                card.holdLeft = 5;
                verify(renderedFrame(card));
                const number = findChild(card, "timeLeft");
                verify(number.visible, "the number counts");
                compare(JSON.stringify(lines()), before, "the number moves no line");
                const at = number.mapToItem(card, 0, 0, number.width, number.height);
                verify(at.x >= card.padding - 0.5 && at.x + at.width <= card.width - card.padding + 0.5
                    && at.y >= card.padding - 0.5 && at.y + at.height <= card.height - card.padding + 0.5,
                    "the number lies inside the card's content: " + JSON.stringify({ number: at, card: [card.width, card.height] }));
                for (const other of lines())
                    verify(at.x + at.width <= other.x + 0.5 || other.x + other.width <= at.x + 0.5
                        || at.y + at.height <= other.y + 0.5 || other.y + other.height <= at.y + 0.5,
                        "the number overlaps no line: " + JSON.stringify({ number: at, line: other }));
            } finally {
                Theme.appearanceInput = "";
            }
        }

        // The question's words as Jarvis said them never become a box of
        // their own: not while the card stands, nor after a Yes, a No or the
        // timeout ends it; Jarvis's next words show as before.
        function test_the_question_shows_once_data() {
            return [
                { tag: "confirmed", after: { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                    action: { kind: "running", gen: 0, op: 7, tool: "files.delete", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } } },
                { tag: "denied", after: { turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } } },
                { tag: "timed out", after: {} }
            ];
        }
        function test_the_question_shows_once(data) {
            // With motion on, so no still orb's state name stands in the box
            // the case reads (init turns motion off).
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            const muted = { voiceMute: { kind: "on" } };
            const question = "Delete old-notes.txt? /home/sam/Documents/old-notes.txt";
            service.values = { transcript: { role: "assistant", gen: 0, text: question } };
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt", muted);
            tryVerify(() => bubble.card.kind === "hold", 2000, "the card asks the question");
            compare(bubble.answerText, "", "no box repeats it while the card stands");
            service.sessionState = conversation(Object.assign({}, muted, data.after));
            wait(bubble.look.lines.settle + 100);
            compare(bubble.answerText, "", data.tag + ": the question's words make no box");
            compare(bubble.card.kind, "none", data.tag + ": no box stands");
            service.values = { transcript: { role: "assistant", gen: 0, text: "Deleted it." } };
            tryVerify(() => bubble.card.body.kind === "answer" && bubble.card.body.text === "Deleted it.", 2000, "Jarvis's next words show");
        }

        // A box shows only with its words: in every change that opens, ends
        // or replaces a text box, at both places, no frame draws a box
        // without a text drawn above none; a box opens at its full width,
        // keeps its size, its window's bounds and its near edge while its
        // text stays, and keeps the text it drew until the next can draw.
        // A muted answer's box goes when its linger ends, not a settle
        // later, and a question's Delete draws its own red from its first
        // frame. The state's name a resting pointer shows is one such box:
        // his words, a muted answer, a question and a fault take its place
        // with no frame of two boxes, and it comes back when his words go
        // with the pointer still there.
        function test_a_box_shows_only_with_its_words_data() {
            const muted = { voiceMute: { kind: "on" } };
            const thinking = Object.assign({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } }, muted);
            const listening = Object.assign({ capture: { kind: "open", gen: 1, op: 2, mode: "conversation" } }, muted);
            const acting = Object.assign({ action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4,
                limit: { kind: "expired" }, cancellation: { kind: "available" } } }, thinking);
            const browsing = Object.assign({}, acting, { action: Object.assign({}, acting.action, { tool: "browser" }) });
            const fault = { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } };
            const heard = { transcript: { role: "user", gen: 0, text: "what is on my calendar today" } };
            const said = { transcript: { role: "assistant", gen: 0, text: "You have three things today. The design review is at ten." } };
            // At the top Skydive frees the space More takes below the orb.
            const rows = [
                { tag: "his words open", before: { state: listening }, after: [{ state: thinking, values: heard }], until: "heard" },
                { tag: "his words end", before: { state: thinking, values: heard }, after: [{ state: acting }], until: "gone" },
                { tag: "Stop", before: { state: thinking, values: heard }, after: [{ state: muted }], until: "gone" },
                { tag: "the muted answer's linger ends", before: { state: muted, values: said }, after: [], until: "gone", linger: true },
                { tag: "Yes", before: { hold: true }, after: [{ state: acting }], until: "gone" },
                { tag: "No", before: { hold: true }, after: [{ state: thinking }], until: "gone" },
                { tag: "the question runs out", before: { hold: true }, after: [{ state: muted }], until: "gone" },
                { tag: "a question", before: { state: thinking, values: heard }, after: [{ hold: true }], until: "hold", colour: true },
                { tag: "a fault", before: { state: thinking, values: heard }, after: [{ state: fault }], until: "fault" },
                { tag: "Skydive starts", before: { state: thinking, values: heard }, after: [{ state: browsing, task: true }], until: "screen" },
                { tag: "Skydive opens", before: { state: thinking }, after: [{ state: browsing, task: true }], until: "screen" },
                { tag: "Skydive's line ends", before: { state: browsing, task: true }, after: [{ state: muted }], until: "gone" },
                { tag: "his words to an answer", before: { state: thinking, values: heard }, after: [{ state: thinking, values: said }], until: "answer" },
                { tag: "Skydive's line to an answer", before: { state: browsing, task: true }, after: [{ state: thinking, values: said }],
                    until: "answer" },
                { tag: "the orb alone to an answer", before: { state: thinking }, after: [{ state: thinking, values: said }], until: "answer" },
                // The state changes first, then Jarvis's words come, as an
                // answer follows a request that ended: words that come while
                // a request holds are its question's.
                { tag: "a question to an answer", before: { hold: true }, after: [{ state: thinking }, { state: thinking, values: said }], until: "answer" },
                { tag: "the name to his words", before: { state: listening, rest: true }, after: [{ state: thinking, values: heard }], until: "heard" },
                { tag: "the name to a muted answer", before: { state: thinking, rest: true }, after: [{ state: thinking, values: said }], until: "answer" },
                { tag: "the name to a question", before: { state: thinking, rest: true }, after: [{ hold: true }], until: "hold" },
                { tag: "the name to a fault", before: { state: thinking, rest: true }, after: [{ state: fault }], until: "fault" },
                { tag: "his words end under the resting pointer", before: { state: thinking, values: heard, rest: true }, after: [{ state: acting }], until: "named" }
            ];
            const out = [];
            for (const place of ["bottom", "top"])
                for (const row of rows) out.push(Object.assign({}, row, { tag: place + ": " + row.tag, place: place, muted: muted }));
            return out;
        }
        function test_a_box_shows_only_with_its_words(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.orbPlace = data.place;
            const card = findChild(bubble, "overlayCard");
            const plate = findChild(bubble, "textCard");
            const words = findChild(bubble, "answerWords");
            const question = "Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt";
            const capsuleChanges = data.place === "top" && data.after.some(step => !!step.task !== !!data.before.task);
            const apply = step => {
                if (step.values !== undefined) service.values = step.values;
                service.screenTask = step.task ? skydive : null;
                service.sessionState = step.hold ? held(question, data.muted) : conversation(step.state);
            };
            apply(Object.assign({ values: {} }, data.before));
            tryVerify(() => bubble.card === bubble.cardLive, 2000, "the state before settles");
            if (data.before.rest) {
                const centre = centreOf(orbOf());
                mouseMove(root, centre.x, centre.y);
                tryVerify(() => bubble.orbPointed, 2000, "the pointer rests on the orb");
                if (bubble.card.body.kind === "none")
                    tryVerify(() => bubble.card.status === bubble.orbName && bubble.card === bubble.cardLive, 2000, "the resting pointer names the state");
            }
            if (bubble.cardShown)
                tryVerify(() => card.visible && drawnOpacity(card) === 1 && (bubble.card.body.kind !== "answer" || words.settled), 2000, "the box before shows");
            let lingerFrom = 0;
            if (data.linger) {
                tryVerify(() => bubble.answerOver, 2000, "the answer is over and lingers");
                lingerFrom = Date.now();
            }
            verify(renderedFrame(bubble));
            const confirm = () => collect(card, item => item.quiet === false && item.form !== undefined, [])[0];
            const done = {
                gone: () => !card.visible,
                heard: () => bubble.card.body.kind === "heard" && card.visible && drawnOpacity(card) === 1,
                hold: () => bubble.card.kind === "hold" && card.visible,
                fault: () => bubble.card.kind === "fault" && card.visible && drawnOpacity(card) === 1,
                screen: () => bubble.card.kind === "screen" && card.visible && drawnOpacity(card) === 1,
                answer: () => bubble.card.body.kind === "answer" && words.count > 0 && words.settled && card.visible && drawnOpacity(card) === 1,
                named: () => bubble.card.body.kind === "none" && bubble.card.status === bubble.orbName && card.visible && drawnOpacity(card) === 1
            }[data.until];
            // The box as this frame draws it, or null while it draws none.
            const read = () => {
                if (!card.visible || drawnOpacity(card) === 0) return null;
                const at = card.mapToItem(bubble, 0, 0);
                return { text: displayedTextItems(card).filter(item => drawnOpacity(item) > 0 && displayedText(item) !== "")
                        .map(item => displayedText(item)).join("\n"),
                    width: card.width, height: card.height, bounds: JSON.stringify(bubble.plateBounds),
                    near: bubble.atTop ? at.y : at.y + card.height, words: words.visible && drawnOpacity(words) > 0 };
            };
            let last = read();
            let stood = last === null ? null : last.near;
            for (const step of data.after) apply(step);
            const bound = Date.now() + 2000 + (data.linger ? bubble.look.lines.linger : 0);
            let frames = 0, after = -1, goneAt = 0;
            const fills = [];
            while (after < 3 && Date.now() < bound) {
                verify(renderedFrame(bubble));
                const name = data.tag + " frame " + frames;
                const now = read();
                if (now !== null) {
                    verify(now.text !== "", name + ": a drawn box holds a drawn text");
                    if (last === null)
                        verify(Math.abs(plate.width - card.width) < 0.5, name + ": the box opens at its full width: " + plate.width + " of " + card.width);
                    else if (now.text === last.text && !now.words && !last.words && card.hold === null) {
                        verify(Math.abs(now.width - last.width) < 0.5 && Math.abs(now.height - last.height) < 0.5,
                            name + ": the box keeps its size while its text stays: " + JSON.stringify([last.width, last.height, now.width, now.height]));
                        if (!capsuleChanges) compare(now.bounds, last.bounds, name + ": the box's window keeps its bounds while its text stays");
                    }
                    if (stood === null) stood = now.near;
                    else if (!capsuleChanges) verify(Math.abs(now.near - stood) < 0.5, name + ": the box's near edge stays where it stood: " + now.near + " from " + stood);
                    const answer = confirm();
                    if (data.colour && answer !== undefined && answer.visible) fills.push(String(answer.background.color));
                }
                last = now;
                if (!card.visible && goneAt === 0) goneAt = Date.now();
                if (card.visible) goneAt = 0;
                if (after >= 0 || done()) after++;
                frames++;
            }
            verify(after >= 3, data.tag + ": the change completes");
            if (data.linger)
                verify(goneAt - lingerFrom < bubble.look.lines.linger + bubble.look.lines.settle / 2,
                    "the box goes with the linger's end, not a settle later: " + (goneAt - lingerFrom) + " ms");
            if (data.colour) {
                verify(fills.length > 0, "the question's Delete draws");
                for (const fill of fills) compare(fill, fills[fills.length - 1], "Delete draws its own fill from its first frame");
            }
        }

        // Each new text takes its own width, not the width of the box's
        // text before it: at both places, the state's name after a wide
        // answer, his words, a fault or a question under a resting pointer,
        // and Skydive's line after an answer draw from their first frame at
        // the width of a box opened fresh with that text. Only one text
        // that grows keeps its widest width.
        function test_a_new_text_takes_its_own_width_data() {
            const muted = { voiceMute: { kind: "on" } };
            const thinking = Object.assign({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 } }, muted);
            const acting = Object.assign({ action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4,
                limit: { kind: "expired" }, cancellation: { kind: "available" } } }, thinking);
            const browsing = Object.assign({}, acting, { action: Object.assign({}, acting.action, { tool: "browser" }) });
            const fault = { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } };
            const heard = { transcript: { role: "user", gen: 0, text: "what is on my calendar today and who is coming to the design review" } };
            const said = { transcript: { role: "assistant", gen: 0,
                text: "You have three things today. The design review is at ten, lunch with Sam is at one, and the budget call is at four." } };
            const rows = [
                { tag: "an answer to the name", before: [{ state: muted, values: said }], after: [], rest: true, until: "named", linger: true },
                { tag: "his words to the name", before: [{ state: thinking, values: heard }], after: [{ state: acting }], rest: true, until: "named" },
                { tag: "a fault to the name", before: [{ state: fault }], after: [{ state: thinking }], rest: true, until: "named" },
                { tag: "a question to the name", before: [{ state: thinking, values: heard }, { hold: true }], after: [{ state: thinking, values: {} }],
                    rest: true, until: "named" },
                { tag: "an answer to Skydive's line", before: [{ state: thinking, values: said }], after: [{ state: browsing, task: true }], until: "screen" }
            ];
            const out = [];
            for (const place of ["bottom", "top"])
                for (const row of rows) out.push(Object.assign({}, row, { tag: place + ": " + row.tag, place: place, muted: muted }));
            return out;
        }
        function test_a_new_text_takes_its_own_width(data) {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            service.orbPlace = data.place;
            const card = findChild(bubble, "overlayCard");
            const words = findChild(bubble, "answerWords");
            const apply = step => {
                if (step.values !== undefined) service.values = step.values;
                service.screenTask = step.task ? skydive : null;
                service.sessionState = step.hold ? held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt", data.muted) : conversation(step.state);
            };
            for (const step of data.before) {
                apply(Object.assign({ values: {} }, step));
                tryVerify(() => bubble.card === bubble.cardLive && card.visible && drawnOpacity(card) === 1
                    && (bubble.card.body.kind !== "answer" || words.settled), 2000, "the box before shows");
                if (data.rest && !bubble.orbPointed) {
                    const centre = centreOf(orbOf());
                    mouseMove(root, centre.x, centre.y);
                    tryVerify(() => bubble.orbPointed, 2000, "the pointer rests on the orb");
                }
            }
            const wide = card.width;
            const done = {
                named: () => bubble.card.body.kind === "none" && bubble.card.status === bubble.orbName && card.visible && drawnOpacity(card) === 1,
                screen: () => bubble.card.kind === "screen" && card.visible && drawnOpacity(card) === 1
            }[data.until];
            for (const step of data.after) apply(step);
            const bound = Date.now() + 2000 + (data.linger ? bubble.look.lines.linger : 0);
            const frames = [];
            let after = -1;
            while (after < 3 && Date.now() < bound) {
                verify(renderedFrame(bubble));
                if (card.visible && drawnOpacity(card) > 0)
                    frames.push({ text: displayedTextItems(card).filter(item => drawnOpacity(item) > 0 && displayedText(item) !== "")
                        .map(item => displayedText(item)).join("\n"), width: card.width });
                if (after >= 0 || done()) after++;
            }
            verify(after >= 3, "the new text shows");
            const fresh = createTemporaryObject(textBox, root, { content: bubble.card, maxWidth: card.maxWidth,
                lineMaxWidth: card.lineMaxWidth, atTop: card.atTop });
            verify(renderedFrame(bubble));
            verify(fresh.width > 0 && fresh.width < wide - 1, "the new text is narrower than the text before: " + fresh.width + " of " + wide);
            const text = frames[frames.length - 1].text;
            const shown = frames.filter(frame => frame.text === text);
            verify(shown.length >= 3, "the new text draws on its frames");
            for (const frame of shown)
                verify(Math.abs(frame.width - fresh.width) <= 1, "the new text draws at its own width from its first frame: "
                    + JSON.stringify(shown.map(each => each.width)) + " for " + fresh.width);
        }

        // Stop beside the orb waits out the card's settle: a phase in which
        // nothing can be stopped, shorter than `lines.settle`, as a turn
        // passes between two steps, neither hides nor shows it on any
        // frame; a held request's Cancel takes its place at once, and a
        // Stop that ends the request draws it on no frame after.
        function test_stop_waits_out_a_brief_phase() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            QsWindow.window = presentedHost;
            const running = conversation({ turn: { kind: "thinking", gen: 0, op: 4, deadline: 70 },
                action: { kind: "running", gen: 0, op: 7, tool: "files.list", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } });
            service.sessionState = running;
            const stop = findChild(bubble, "orbStop");
            tryVerify(() => stop.visible, 2000, "Stop shows while work can be stopped");
            service.sessionState = conversation({});
            for (let frame = 0; frame < 3; frame++) {
                verify(renderedFrame(bubble));
                verify(stop.visible, "frame " + frame + " of the brief phase keeps Stop");
            }
            service.sessionState = running;
            const until = Date.now() + bubble.look.lines.settle + 100;
            for (let frame = 0; Date.now() < until; frame++) {
                verify(renderedFrame(bubble));
                verify(stop.visible, "frame " + frame + " after the brief phase keeps Stop");
            }
            service.sessionState = held("Delete old-notes.txt?\n/home/sam/Documents/old-notes.txt");
            verify(renderedFrame(bubble));
            compare(stop.visible, false, "a held request's Cancel takes Stop's place at once");
            // The Stop key ends the request with the turn (Session.js `stop`,
            // interrupt): the turn cancels and the request drops.
            service.sessionState = conversation({ turn: { kind: "cancelling", gen: 0, op: 4, deadline: 2070 } });
            const stopped = Date.now() + bubble.look.lines.settle + 100;
            for (let frame = 0; Date.now() < stopped; frame++) {
                verify(renderedFrame(bubble));
                verify(!stop.visible, "frame " + frame + " after a Stop ended the request draws no Stop");
            }
        }

        // Every text box keeps even air: from its top edge to its first
        // line's capitals as from its last baseline to its bottom edge, one
        // line or three, his words, an answer and a fault's step, at the
        // usual and a larger text size, within a logical pixel.
        function test_text_boxes_keep_even_air_data() {
            const three = "The design review moved to ten in the large room, and Priya asked you to bring the printed mock-ups. Lunch with Sam is at noon.";
            const rows = [];
            for (const size of [15, 28])
                for (const [tag, body, answer] of [
                    ["his words", { kind: "heard", text: "What is on my calendar today?" }, ""],
                    ["a one-line answer", { kind: "answer", text: "Yes." }, "Yes."],
                    ["a three-line answer", { kind: "answer", text: three }, three],
                    ["a fault's step", { kind: "action", text: "Reconnect your microphone or speaker in [Settings](page:vgs.jarvis/Settings)." }, ""]
                ]) rows.push({ tag: tag + " at " + size, size: size, body: body, answer: answer });
            return rows;
        }
        function test_text_boxes_keep_even_air(data) {
            compare(UnitTheme.override({ font: { size: data.size }, motion: { scale: 0 } }), "ok");
            const content = { kind: data.body.kind === "action" ? "fault" : "state", status: "", mark: "", body: data.body };
            const card = createTemporaryObject(textBox, root, { content: content, answerText: data.answer });
            verify(card !== null);
            if (data.answer !== "") tryVerify(() => findChild(card, "answerWords").settled && findChild(card, "answerWords").count > 0, 2000, "the answer shows");
            verify(renderedFrame(card));
            const plate = findChild(card, "textCard").mapToItem(card, 0, 0, findChild(card, "textCard").width, findChild(card, "textCard").height);
            const ink = collect(card, item => item.capTop !== undefined && item.lastBaseline !== undefined && item.visible
                && item.text !== "" && item.width > 0, []);
            verify(ink.length > 0, "the box draws its lines");
            let top = Infinity, bottom = -Infinity;
            for (const item of ink) {
                const at = item.mapToItem(card, 0, 0);
                top = Math.min(top, at.y + item.capTop());
                bottom = Math.max(bottom, at.y + item.lastBaseline());
            }
            const above = top - plate.y, below = plate.y + plate.height - bottom;
            verify(Math.abs(above - below) <= 1, data.tag + ": even air, " + above + " over the capitals and " + below + " under the baseline");
        }

        // The open and the close each move the overlay once, one way, the
        // close keeping it drawn while it moves, presenting nothing and
        // taking no pointer, and then hiding it. Both draw the orb whole on
        // every frame, so no window shows through its disc.
        function test_the_open_and_the_close_move_the_overlay_once() {
            QsWindow.window = presentedHost;
            listeningConversation();
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            verify(renderedFrame(bubble));
            const overlay = findChild(bubble, "overlay");
            const restY = overlay.y;
            // How far toward its place's edge the overlay stands.
            const lowered = () => overlay.y - restY;
            verify(bubble.presented, "the open overlay presents");
            bubble.approvalPolished();
            bubble.approvalSynchronized();
            bubble.rememberDrawnPlacement();
            verify(bubble.lastPlacement !== null, "the open position was measured");
            for (const opening of [false, true]) {
                service.bubbleWanted = opening;
                compare(bubble.presented, opening, "only a wanted overlay presents");
                if (!opening) compare(bubble.inputItems.length, 0, "a closing overlay takes no pointer");
                let last = lowered();
                let frames = 0;
                do {
                    verify(bubble.visible, "the overlay draws through its move");
                    verify(opening ? lowered() <= last : lowered() >= last, "one move, one way: " + last + " to " + lowered());
                    compare(drawnOpacity(orbOf()), 1, (opening ? "the open" : "the close") + " draws the orb whole");
                    verify(bubble.overlayFits, "the overlay stays inside its layer through the move: " + lowered());
                    last = lowered();
                    frames++;
                    verify(renderedFrame(bubble));
                } while (opening ? bubble.rest < 1 : bubble.rest > 0);
                verify(frames > 2, "the move takes frames: " + frames);
                fuzzyCompare(lowered(), opening ? 0 : bubble.rise, 0.001);
                compare(bubble.visible, opening, opening ? "the open overlay rests" : "the closed overlay hides");
                compare(bubble.shown, opening, "the layer maps only a wanted or closing overlay");
            }
        }

        // A capture shows only on an orb a pointer can use, the orb
        // over the console included.
        function test_a_capture_shows_only_on_a_usable_orb() {
            QsWindow.window = presentedHost;
            listeningConversation();
            service.consoleBox = { output: "SMOKE-1", x: 0, y: root.height / 2, width: root.width, height: root.height / 2 };
            verify(renderedFrame(bubble));
            const orb = orbOf();
            const more = findChild(bubble, "orbMore");
            verify(bubble.covered && orb.width >= more.width && bubble.capturePresented,
                "the orb over the console presents a capture: " + JSON.stringify({ orb: orb.width, more: more.width }));
        }

        // A menu opened on the card keeps the lent layer until it closes,
        // after the card it opened on has gone.
        function test_a_plate_menu_holds_the_lent_layer_after_the_last_plate_hides() {
            service.sessionState = conversation({ voiceMute: { kind: "on" } });
            service.values = { transcript: { role: "assistant", gen: service.sessionState.gen, text: "A caption." } };
            const layer = bubble.plateLayer;
            const card = findChild(layer, "textCard");
            verify(card !== null);
            const box = findChild(layer, "overlayCard").parent;
            layer.parent = root;
            let menu = null;
            try {
                tryCompare(card, "visible", true, 2000);
                mouseMove(root, 1, 1);
                tryCompare(bubble, "iconsShown", false, bubble.look.icon.hold + 500, "More's hover hold has ended");
                verify(bubble.platesShown);
                bubble.openMenu(box, card.mapToItem(box, card.width / 2, card.height / 2));
                menu = collect(box, item => item instanceof Menu, [])[0];
                verify(menu !== undefined && menu.opened);
                service.values = {};
                service.sessionState = conversation({ voiceMute: { kind: "on" }, conversation: { kind: "ended" }, fault: { kind: "none" } });
                tryCompare(bubble, "cardShown", false, 2000);
                compare(bubble.pillShown, false, "no capsule keeps the layer mapped");
                compare(bubble.hold, null, "no approval keeps the layer mapped");
                verify(menu.opened && bubble.platesShown, "the menu still needs its parent window");
                menu.close();
                menu = null;
                tryCompare(bubble, "platesShown", false);
            } finally {
                if (menu) menu.close();
                layer.parent = bubble;
            }
        }

        function test_digital_silence_is_a_reading_with_a_microphone_link() {
            service.sessionState = conversation({ capture: { kind: "open", gen: 1, op: 2, mode: "conversation" },
                sound: { kind: "silent", device: "fixture microphone" } });
            tryVerify(() => links().some(item => item.plain.indexOf("fixture microphone") !== -1), 2000, "the reading shows");
            compare(bubble.fault, null, "digital silence does not draw a fault");
            const line = links().find(item => item.plain.indexOf("fixture microphone") !== -1);
            verify(line.linked, "the silent source has a useful setting link");
            verify(bubble.inputItems.indexOf(line) !== -1, "the setting link takes the pointer");
            verify(renderedFrame(bubble));
            const span = line.underlined[0];
            verify(span !== undefined, "the setting link lays out");
            mouseClick(line, (span.left + span.right) / 2, (span.line + 0.5) * line.linePitch);
            compare(JSON.stringify(root.opened), '[["vgs.jarvis","Settings/microphone"]]');
            root.forceActiveFocus();
            verify(root.activeFocus, "the test releases the link before removing its text");
            service.microphoneMute = { kind: "ready", muted: true };
            tryVerify(() => bubble.card.body.kind === "none", 2000, "system mute ends the silent-source reading");
            compare(bubble.orbName, "Microphone muted", "the orb's name says the microphone is muted");
            compare(line.visible, false, "system mute replaces the silent-source reading");
            compare(bubble.active, true, "the conversation remains open");
        }

        // After the open's move the layer's input region over the orb is
        // where the orb draws. The layer computes each region from the
        // item's box as its window maps it, again whenever the item or one
        // of its parents moves or resizes (OverlaySurface's regions); the
        // test takes that reading on the same signals and on each change
        // of the overlay's input items.
        function test_the_input_region_follows_the_open() {
            QsWindow.window = presentedHost;
            listeningConversation();
            verify(renderedFrame(bubble));
            const hit = findChild(bubble, "orbHit");
            service.bubbleWanted = false;
            tryCompare(bubble, "shown", false, 100);
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            let region = null;
            const read = () => { region = hit.mapToItem(bubble, 0, 0, hit.width, hit.height); };
            const lineage = [];
            for (let item = hit; item !== null; item = item.parent) lineage.push(item);
            const signals = [];
            for (const item of lineage)
                for (const name of ["xChanged", "yChanged", "widthChanged", "heightChanged"]) signals.push(item[name]);
            signals.push(bubble.inputItemsChanged);
            for (const changed of signals) changed.connect(read);
            try {
                service.bubbleWanted = true;
                read();
                tryCompare(bubble, "rest", 1, 2000, "the open's move ends");
                verify(renderedFrame(bubble));
                verify(bubble.inputItems.indexOf(hit) !== -1, "the orb takes the pointer");
                const drawn = hit.mapToItem(bubble, 0, 0, hit.width, hit.height);
                compare(JSON.stringify([region.x, region.y, region.width, region.height]), JSON.stringify([drawn.x, drawn.y, drawn.width, drawn.height]),
                    "the region stands where the orb's hit square draws");
            } finally {
                for (const changed of signals) changed.disconnect(read);
            }
        }

        // A stalled frame moves the open and the close one frame's step,
        // not the time the stall lost, as Qt's animation driver does.
        function test_a_stalled_frame_moves_the_overlay_one_step() {
            QsWindow.window = presentedHost;
            listeningConversation();
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            verify(renderedFrame(bubble));
            const step = Easing.valueForProgress(bubble.look.orb.moveEasing, 1000 / 60 / bubble.look.orb.move);
            for (const opening of [false, true]) {
                service.bubbleWanted = opening;
                // Holds the GUI thread, as a new window's first frame does.
                const until = Date.now() + 200;
                while (Date.now() < until) {}
                const from = bubble.rest;
                let first = null;
                const record = () => { if (first === null) first = bubble.rest; };
                bubble.restChanged.connect(record);
                tryVerify(() => first !== null, 1000, "the move steps after the stall");
                bubble.restChanged.disconnect(record);
                const moved = Math.abs(first - from);
                verify(moved > 0 && moved <= step + 1e-6, (opening ? "the open" : "the close") + " steps " + moved + " of at most " + step);
                tryCompare(bubble, "rest", opening ? 1 : 0, 2000, "the move ends");
            }
        }

        // A changed Orb style reaches the orb with the shell it comes in.
        function test_the_orb_style_setting_applies_at_once() {
            listeningConversation();
            const orb = orbOf();
            const effect = orb.data.find(item => item.fragmentShader !== undefined);
            for (const style of ["blades", "glass-bead"]) {
                service.orbStyle = style;
                compare(orb.style, style);
                verify(String(effect.fragmentShader).endsWith("/shaders/" + style + ".frag.qsb"), "the orb draws " + style + ": " + effect.fragmentShader);
            }
        }

        function test_lent_fault_plate_follows_the_requested_output() {
            // A fault with a step for him: one that asking again repairs is
            // the orb's red look alone and draws no plate (14:37, point 2).
            service.sessionState = conversation({
                visibility: { kind: "hidden" },
                fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" }
            });
            const plate = findChild(bubble, "textCard");
            verify(plate !== null);
            bubble.plateLayer.parent = root;
            try {
                verify(plate.visible, "the requested output shows the required fault without the orb");
                service.focusedOutput = "other-output";
                tryCompare(plate, "visible", false, 100, "the unfocused copy does not show the fault");
                service.focusedOutput = "SMOKE-1";
                verify(plate.visible, "the focused copy shows the fault again");
                service.bubbleWanted = false;
                tryCompare(plate, "visible", false, 100, "the plate hides when the reply card owns the fault");
            } finally {
                bubble.plateLayer.parent = bubble;
            }
        }

        // Faults whose action names a page, each with the reference's words
        // and the page and tab it names.
        function test_a_fault_action_draws_its_page_reference_as_a_link_data() {
            return [
                { tag: "default device", engine: "dictation", reason: "device-lost target=null from=default microphones=0[]", page: "vgs.sound", tab: "" }
            ];
        }

        function test_a_fault_action_draws_its_page_reference_as_a_link(data) {
            service.sessionState = Object.assign(JSON.parse(JSON.stringify(Session.initial())),
                { gate: { kind: "up" }, engine: { kind: data.engine }, fault: { kind: "error", reason: data.reason, category: "other" } });
            compare(bubble.phase, "error");
            const drawn = shownText();
            verify(drawn.length > 0, "the card draws text");
            for (const text of drawn)
                verify(!/\]\((page|file):/.test(text), "no drawn text shows a reference's raw form: " + text);
            const link = links().find(n => n.reference.page === data.page && n.reference.tab === data.tab);
            verify(link !== undefined, "a link carries the fault's Settings route: " + JSON.stringify(drawn));
            verify(link.words.length > 0);
            verify(bubble.inputItems.indexOf(link) !== -1, "the passive layer takes clicks on the link");
            // The layout gives the link its width at the next polish.
            verify(renderedFrame(bubble));
            verify(link.underlined.length > 0, "the link's words are laid out");
            const span = link.underlined[0];
            mouseClick(link, (span.left + span.right) / 2, (span.line + 0.5) * link.linePitch);
            compare(JSON.stringify(root.opened), JSON.stringify([[data.page, data.tab]]));
        }

    }
}
