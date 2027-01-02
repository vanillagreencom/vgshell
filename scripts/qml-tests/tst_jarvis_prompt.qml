import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// Jarvis's approval prompt and fault line as the overlay draws them: the
// question's first line in the shared bodyStrong role, a still orb's state
// name in value, in sentence case; each line and answer in the mode's ink; and the answers
// as two capsules of equal width at the look's height. Cancel leads and
// uses the quiet form. The confirmation names its action and uses the
// danger form for destructive actions. The held request's frame
// acknowledgement and the drawn overlay on a real layer are
// scripts/smoke/rows/jarvis-bubble.sh's.
Item {
    id: root
    width: 640
    height: 720

    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })

    QtObject {
        id: service
        property var sessionState: null
        property var microphoneMute: ({ kind: "ready", muted: false })
        property bool bubbleWanted: true
        property string focusedOutput: "unit"
        property bool callPlaced: true
        property var consoleBox: null
        property int hoverDelay: 500
        property string consoleKey: ""
        property string placementKey: ""
        property var effectiveKeys: ({ stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" })
        property var shell: ({ settings: { voiceProvider: "local", orbStyle: "glass-bead" }, status: { values: {} }, surfaces: { openPage: () => {} } })
        function attachBubble(item) {}
        function detachBubble(item) {}
        function intent(name) {}
        property var acknowledged: []
        property var confirmed: null
        property var cancelled: null
        function shownApproval(item, hold) { acknowledged = acknowledged.concat([{ item: item, hold: hold }]); }
        function cancelApproval(hold, source) { cancelled = { hold: hold, source: source }; }
        function confirmApproval(hold, how) { confirmed = hold; }
        property var always: null
        function alwaysApproval(hold, checked) { always = { hold: hold, checked: checked }; }
    }

    Bubble { id: bubble; width: root.width; height: root.height; screen: ({ name: "unit" }); service: service }

    // The host window of a layer that has presented its first frame, on a
    // compositor that presents every frame: each swap of its source window
    // is submitted and then presented, as OverlaySurface forwards the
    // engine's feedback. The engine numbers no frame while presentation
    // is unavailable.
    QtObject {
        id: presentedHost
        property bool presented: true
        property bool visible: true
        property bool presentationAvailable: true
        property bool delayFeedback: false
        // QtTest's root is a QQuickView, while the second window is a QML Window.
        property var sourceWindow: root.Window.window
        property int frames: 0
        signal feedbackSubmitted(int serial)
        signal feedbackPresented(int serial)
        signal feedbackDiscarded(int serial)
        property Connections swaps: Connections {
            target: presentedHost.sourceWindow
            function onFrameSwapped() {
                if (!presentedHost.presentationAvailable) return;
                presentedHost.frames++;
                presentedHost.feedbackSubmitted(presentedHost.frames);
                if (!presentedHost.delayFeedback) presentedHost.feedbackPresented(presentedHost.frames);
            }
        }
    }
    // A second window, where the host maps the plates' own layer
    // (LayerHost.qml `plateLayer`).
    Window { id: plateWindow; width: 480; height: 640; visible: false; color: "transparent" }
    // A Bubble on a layer of its own size, at the window's top left.
    Component {
        id: sizedBubble
        Bubble {}
    }
    // The overlay's box alone, open on a content a case hands it.
    Component {
        id: plainBox
        OverlayCard {
            look: root.look
            open: true
        }
    }
    // The overlay's box alone, open on a held request, whose seconds left
    // a case sets.
    Component {
        id: heldBox
        OverlayCard {
            look: root.look
            open: true
            content: ({ kind: "hold", status: "", mark: "", body: { kind: "question", text: "" } })
        }
    }

    function session(over) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gen: 1, gate: { kind: "up" },
            conversation: { kind: "active", purpose: "conversation" } });
        for (const key in over) s[key] = over[key];
        return s;
    }
    readonly property var held: session({ approval: { kind: "held", id: "a", gen: 1, digest: "d", purpose: "action", tool: "files.delete",
        physical: true, verb: "Delete", destructive: true, text: "Delete draft.txt?\n/home/fixture/draft.txt" } })
    // A held question, which speech can answer.
    readonly property var asked: session({ approval: { kind: "held", id: "q", gen: 1, digest: "d", purpose: "release", tool: "release",
        physical: false, verb: "Confirm", destructive: false, text: "Send the summary to Dana?" } })
    function ownerQuestion(id, text) {
        return session({ approval: { kind: "held", purpose: "question", id: id, gen: 1, op: 2, digest: "d",
            text: text, shownAt: 0, played: true, since: null, timeoutMs: 120000,
            grantable: false, destructive: false, details: "", label: "" } });
    }
    // A held files.write of LINES numbered lines.
    function write(id, lines) {
        const body = [];
        for (let i = 1; i <= lines; i++) body.push("line " + i + " of the new notes");
        return session({ approval: { kind: "held", id: id, gen: 1, digest: "d", purpose: "action", tool: "files.write",
            physical: false, verb: "Write", destructive: false,
            text: "Write notes.txt?\n/home/fixture/notes.txt\n" + body.join("\n") } });
    }
    // A held memory.replace whose new text has LINES numbered lines, for a
    // note whose name is longer than the card's line.
    readonly property string noteTitle: "Replace the note projects/datenschutzgrundverordnung/konformitaetspruefung-of-the-december-review.md?"
    readonly property string noteLine: "Once the new text is saved, the old text is gone."
    function replaceNote(id, lines) {
        const body = [];
        for (let i = 1; i <= lines; i++) body.push("line " + i + " of the new note");
        return session({ approval: { kind: "held", id: id, gen: 1, digest: "d", purpose: "action", tool: "memory.replace",
            physical: false, verb: "Replace", destructive: false, grantable: true, always: false, label: "Replace any note",
            text: noteTitle + "\n" + noteLine + "\nNew text:\n" + body.join("\n") } });
    }

    UnitCase {
        name: "jarvis-prompt"
        when: windowShown

        function all(item, out) {
            for (const child of item.children) {
                out.push(child);
                all(child, out);
            }
            return out;
        }
        function shown(item) {
            for (let at = item; at !== null && at !== bubble; at = at.parent)
                if (!at.visible) return false;
            return true;
        }
        function labelOf(text) {
            const found = displayedTextItems(bubble).filter(item => item.role !== undefined && displayedText(item) === text && shown(item));
            verify(found.length === 1, "one drawn line reads " + JSON.stringify(text) + ", found " + found.length);
            return found[0];
        }
        function answer(text) {
            const found = all(bubble, []).filter(item => item.quiet !== undefined && item.form !== undefined && item.text === text && shown(item));
            verify(found.length === 1, "one drawn answer reads " + text);
            return found[0];
        }
        function put(state) {
            service.sessionState = state;
            verify(renderedFrame(root), "the window draws the overlay");
        }

        function init() {
            UnitTheme.reset();
            service.sessionState = null;
            service.acknowledged = [];
            service.confirmed = null;
            service.cancelled = null;
            presentedHost.presented = true;
            presentedHost.delayFeedback = false;
            service.always = null;
            service.microphoneMute = { kind: "ready", muted: false };
            presentedHost.presentationAvailable = true;
            QsWindow.window = presentedHost;
            mouseMove(root, root.width - 1, 0);
        }
        function cleanup() { QsWindow.window = null; }

        // A held request drawn on a WIDTH by HEIGHT layer whose window has
        // presented.
        function presentedOn(width, height, state) {
            QsWindow.window = presentedHost;
            const layer = createTemporaryObject(sizedBubble, root, { width: width, height: height, screen: { name: "unit" }, service: service });
            verify(layer !== null, "the sized overlay builds");
            service.sessionState = state;
            return layer;
        }
        // ITEM's box in LAYER's coordinates lies inside it.
        function inside(layer, item) {
            const at = item.mapToItem(layer, 0, 0);
            return at.x >= 0 && at.y >= 0 && at.x + item.width <= layer.width + 0.5 && at.y + item.height <= layer.height + 0.5;
        }
        // Whether LAYER acknowledged the held request ID.
        function acknowledgedOn(layer, id) {
            return service.acknowledged.some(entry => entry.item === layer && entry.hold.id === id);
        }
        function linesOf(layer, text) {
            return displayedTextItems(layer).filter(item => item.role !== undefined && displayedText(item) === text && layer.drawn(item));
        }

        // Always allow stands over the answers only on a card a saved key
        // can cover, unchecked; a click sends the box for that hold, the
        // hold's state checks it, and the answers stay on the layer.
        function test_always_allow_shows_where_a_key_can_cover() {
            const grantable = hold => Object.assign({}, hold, { approval: Object.assign({}, hold.approval,
                { grantable: true, always: false, label: "Send the summary to Dana" }) });
            put(root.held);
            const box = findChild(bubble, "alwaysAllow");
            verify(box !== null, "the box is built");
            verify(!box.visible, "a request no key can cover shows no box");
            put(grantable(root.asked));
            verify(box.visible, "a request a key can cover shows the box");
            verify(!box.checked, "it starts unchecked");
            verify(displayedTextItems(bubble).some(item => displayedText(item) === "Always allow" && bubble.drawn(item)),
                "the box says Always allow alone: the question above names what it covers");
            const scoped = grantable(root.asked);
            scoped.approval.label = "Send to dana@example.com";
            put(scoped);
            verify(displayedTextItems(bubble).some(item => displayedText(item) === "Send to dana@example.com" && bubble.drawn(item)),
                "a key the question does not name stands on the card's one muted line");
            mouseClick(box);
            verify(service.always !== null && service.always.checked === true, "a click checks the box for this hold");
            const checked = grantable(root.asked);
            checked.approval.always = true;
            put(checked);
            verify(box.checked, "the hold's state draws the box checked");
            const layer = presentedOn(root.width, root.height, grantable(root.asked));
            tryVerify(() => acknowledgedOn(layer, "q"), 2000, "the card with its box is acknowledged");
            verify(findChild(layer, "alwaysAllow").visible, "the sized overlay shows the box");
            for (const name of ["alwaysAllow"]) verify(inside(layer, findChild(layer, name)), name + " stays on the layer");
            verify(layer.inputItems.indexOf(findChild(layer, "alwaysAllow")) !== -1, "the box takes the pointer");
        }

        // A file card says what Always allow saves where its key covers more
        // than the card shows: a write's key covers any text to the file.
        function test_a_write_card_names_what_always_allow_saves() {
            const label = "Write any text to /home/fixture/notes.md";
            put(root.session({ approval: { kind: "held", id: "k", gen: 1, digest: "d", purpose: "action", tool: "files.write",
                physical: false, verb: "Write", destructive: false, grantable: true, always: false, label: label,
                text: "Write notes.md?\n/home/fixture/notes.md\nthe new notes" } }));
            verify(findChild(bubble, "alwaysAllow").visible, "the card offers Always allow");
            compare(labelOf(label).text, label, "the key's line draws on the card");
        }

        // A model writes a command, so words inside it never stand in for the
        // line of Always allow: an action's card always draws that line.
        function test_a_command_cannot_hide_the_line_of_always_allow() {
            const label = "Run any command in /home/u/p";
            put(root.session({ approval: { kind: "held", id: "posed", gen: 1, digest: "d", purpose: "action", tool: "shell.line",
                physical: false, verb: "Confirm", destructive: false, grantable: true, always: false, label: label,
                text: "Run these commands?\ndate # " + label + "\nin /home/u/p\nThey cannot use the internet." } }));
            verify(findChild(bubble, "alwaysAllow").visible, "the card offers Always allow");
            const line = findChild(bubble, "requestScope");
            compare(line.text, label);
            verify(line.visible && bubble.drawn(line), "the line stands on the card by itself");
        }

        // What Always allow saves stands whole on the card, as long as a line
        // can be: it wraps, nothing of it is elided or cut, and its end, who
        // receives it or the path's last part, is on the layer.
        function test_the_longest_line_of_always_allow_shows_whole_data() {
            const sources = "Send clipboard text, file text, screen content, web page text, command output and Jarvis answers and coding agent messages to ";
            return [{ tag: "every source", purpose: "release", tool: "release", label: sources + "GitHub Copilot, llama-server and Claude Code" },
                { tag: "words", purpose: "action", tool: "shell.line", label: "Run any command in /home/fixture/" + "Work in progress ".repeat(12).slice(0, 156) + "/last one" },
                { tag: "one word", purpose: "action", tool: "shell.line", label: "Run any command in /" + "W".repeat(175) + "/last" }];
        }

        function test_the_longest_line_of_always_allow_shows_whole(data) {
            verify(data.label.length > 160 && data.label.length <= 200, "the line's length: " + data.label.length);
            const layer = presentedOn(root.width, root.height, root.session({ approval: Object.assign({}, root.asked.approval,
                { id: "long", purpose: data.purpose, tool: data.tool, grantable: true, always: false, label: data.label, text: "May Jarvis?" }) }));
            tryVerify(() => acknowledgedOn(layer, "long"), 2000, "the card is acknowledged whole");
            const line = findChild(layer, "requestScope");
            compare(line.text, data.label);
            compare(line.elide, Text.ElideNone);
            verify(line.visible && !line.truncated, "nothing of the line is cut");
            verify(line.lineCount > 1, "the line wraps");
            verify(line.contentWidth <= line.width && line.contentHeight <= line.height, "every row of it has its room: "
                + JSON.stringify([line.contentWidth, line.width, line.contentHeight, line.height]));
            verify(inside(layer, line), "the whole line stands on the layer");
        }

        // A refused spoken Yes on a physical request says so on the card,
        // where a user who answered by voice sees it: its one muted line.
        function test_a_refused_spoken_yes_shows_on_the_card() {
            const state = root.session({ approval: Object.assign({}, root.held.approval, { pressNeeded: true }) });
            put(state);
            const note = labelOf("Answer with the button or the shortcut, not by voice.");
            verify(note.mapToItem(bubble, 0, note.height).y <= answer("Cancel").mapToItem(bubble, 0, 0).y, "the line stands above the answers");
        }

        // A tainted turn's screen task holds its details in its question,
        // so the card shows them once and offers no More.
        function test_a_tainted_screen_task_shows_its_details_once() {
            const details = "Skydive clicks and types until it is done or you stop it.\nFill in the expense form from the receipts folder.";
            const text = "Fill in the expense form?\nSkydive, an AI of OpenAI, sees this display (DP-1) and clicks and types on it until it is done or you stop it.\nJarvis can’t tell if Skydive types in a password field.\n" + details;
            put(root.session({ approval: { kind: "held", id: "t", gen: 1, digest: "d", purpose: "action", tool: "screen.task",
                physical: false, verb: "Start", destructive: false, grantable: false, label: "", details: details, text: text } }));
            compare(findChild(bubble, "requestMore").visible, false, "no More opens the same words again");
            verify(bubble.approvalWhole, "the question draws whole");
        }

        // An error card holds its step alone: no second route, and its link
        // stands a plain space from the words before it.
        function test_an_error_card_holds_its_step_alone() {
            put(root.session({ fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }));
            for (const words of ["View log", "Send to agent"])
                compare(displayedTextItems(bubble).filter(item => displayedText(item) === words && shown(item)).length, 0, "no " + words);
            const step = displayedTextItems(bubble).filter(item => item instanceof LinkText && item.linked && shown(item));
            compare(step.length, 1, "the step's link draws");
            // The passive overlay draws no focus ring, so no gap stands
            // before the link's words.
            compare(step[0].drawn, step[0].plain, "the step draws as written");
        }

        // A screen task's More opens its details, so it draws as the fault
        // step's page link does at rest: the link ink over an underline.
        function test_more_draws_as_a_link() {
            const underlines = link => all(link, []).filter(item => item.modelData !== undefined && item.modelData !== null
                && item.modelData.right !== undefined && item.visible && item.width > 0);
            put(root.session({ fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }));
            const step = displayedTextItems(bubble).filter(item => item instanceof LinkText && item.linked && shown(item))[0];
            verify(step !== undefined, "the fault's step draws its link");
            verify(underlines(step).length > 0, "the step's link draws its underline at rest");
            const details = "Skydive clicks and types until it is done or you stop it.";
            put(root.session({ approval: { kind: "held", id: "m", gen: 1, digest: "d", purpose: "action", tool: "screen.task",
                physical: false, verb: "Start", destructive: false, grantable: false, label: "", details: details,
                text: "Fill in the expense form?\nSkydive, an AI of OpenAI, sees this display (DP-1) and clicks and types on it until it is done or you stop it.\nJarvis can’t tell if Skydive types in a password field." } }));
            const more = findChild(bubble, "requestMore");
            verify(shown(more) && more.linked, "More draws as a link");
            compare(String(more.linkColor), String(step.linkColor), "More draws in the link ink");
            verify(underlines(more).length > 0, "More draws its underline at rest");
        }

        function test_main_text_is_body_strong_data() {
            return [
                { tag: "the approval question", state: root.held, text: "Delete draft.txt?", role: "bodyStrong" },
                { tag: "a still orb's state", state: root.session({ conversation: { kind: "active", purpose: "conversation" }, capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }), still: true, text: "Listening", role: "value" }
            ];
        }

        function test_main_text_is_body_strong(data) {
            if (data.still) compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            service.sessionState = data.state;
            const text = data.title ? bubble.fault.title : data.text;
            verify(text !== "", "the line has words");
            // A status line shows once its state settles (the look's lines.settle).
            tryVerify(() => displayedTextItems(bubble).some(item => displayedText(item) === text && shown(item)), 2000, "the line shows");
            compare(labelOf(text).role, data.role);
        }

        // The answers are two capsules at the look's height that share the
        // card's row equally, Cancel or No leading, each label on its
        // capsule's centre and neither with a border. The answer's fill
        // changes under the pointer while its label keeps its ink.
        function test_answers_take_the_looks_form_data() {
            return [
                { tag: "destructive", state: root.held, cancel: "Cancel", confirm: "Delete", form: "danger", variant: "danger", icon: "circle-alert" },
                { tag: "a request speech can answer", state: root.write("w", 3), cancel: "Cancel", confirm: "Write", form: "tinted", variant: "secondary", icon: "" },
                { tag: "a question", state: root.asked, cancel: "No", confirm: "Yes", form: "tinted", variant: "secondary", icon: "" }
            ];
        }

        function test_answers_take_the_looks_form(data) {
            put(data.state);
            const look = root.look.answer;
            const cancel = answer(data.cancel);
            const confirm = answer(data.confirm);
            compare(confirm.variant, data.variant);
            compare(confirm.iconName, data.icon);
            verify(look.height !== Theme.size.control.sm && look.height !== Theme.size.control.md,
                "the look's height differs from the shared control heights");
            verify(String(Qt.color(look.tinted.fill)) !== String(Qt.color(look.quiet.fill)), "the tint differs from the quiet fill");
            for (const item of [cancel, confirm]) {
                compare(item.height, look.height);
                compare(item.background.radius, look.radius);
                compare(item.background.border.color.a, 0, item.text + " draws no border");
                if (item.iconName === "") {
                    const label = item.contentItem.children.find(child => child.role === "button");
                    const middle = label.mapToItem(item, 0, 0).x + label.width / 2;
                    verify(Math.abs(middle - item.width / 2) <= 1, item.text + "'s label at " + middle + " stands on its capsule's centre, " + item.width / 2);
                }
            }
            compare(cancel.width, confirm.width, "the answers share the row equally");
            compare(cancel.x, 0, "the quiet answer leads");
            compare(confirm.x - (cancel.x + cancel.width), look.gap);
            compare(confirm.x + confirm.width, cancel.parent.width, "the answers fill the card's row");
            const form = look[data.form];
            verify(String(Qt.color(form.fill)) !== String(Qt.color(look.quiet.fill)), "the answers have distinct fills");
            tryVerify(() => String(cancel.background.color) === String(Qt.color(look.quiet.fill)), 1000, data.cancel + " rests on the quiet fill: " + cancel.background.color);
            tryVerify(() => String(confirm.background.color) === String(Qt.color(form.fill)), 1000, data.confirm + " rests on its fill: " + confirm.background.color);
            compare(String(cancel.foreground), String(Qt.color(look.quiet.ink)));
            compare(String(confirm.foreground), String(Qt.color(form.ink)));
            mouseMove(confirm, confirm.width / 2, confirm.height / 2);
            tryCompare(confirm, "hovered", true);
            compare(confirm.children.filter(child => child instanceof Tooltip).length, 0, "hovering the answer shows no shortcut");
            tryVerify(() => String(confirm.background.color) === String(Qt.color(form.hoverFill)), 1000, data.confirm + "'s fill moves under the pointer: " + confirm.background.color);
            compare(String(confirm.foreground), String(Qt.color(form.ink)), "the label keeps its ink under the pointer");
        }

        // A card's text has three levels in both modes: the title
        // strongest, a message's words and the state's name in the message
        // ink, and the side facts dimmer, the seconds left ("6s", no
        // space), Always allow and the file's path; each level differs
        // from the others. The answers draw their own forms' inks.
        // scripts/check-theme-contrast.js holds each level to 4.5:1 on its
        // card.
        function test_lines_draw_the_looks_ink_in_both_modes_data() {
            return [{ tag: "dark", light: false }, { tag: "light", light: true }];
        }

        function test_lines_draw_the_looks_ink_in_both_modes(data) {
            if (data.light) compare(UnitTheme.override({ scheme: { mode: "light" }, motion: { scale: 0 } }), "ok");
            else compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const ink = root.look.ink;
            const title = String(Qt.color(ink.title)), text = String(Qt.color(ink.text)), side = String(Qt.color(ink.side));
            verify(title !== text && text !== side && title !== side, "three distinct inks: " + JSON.stringify([title, text, side]));
            const card = createTemporaryObject(heldBox, root, { holdLeft: 6, hold: { kind: "held", purpose: "action", id: "i1", gen: 1,
                digest: "d", tool: "files.delete", verb: "Delete", destructive: true, grantable: true, always: false, label: "",
                details: "", pressNeeded: false, text: "Delete draft.txt?\n/home/fixture/draft.txt" } });
            verify(card !== null);
            verify(renderedFrame(card));
            const lineOf = words => {
                const found = displayedTextItems(card).filter(item => displayedText(item) === words && item.visible);
                verify(found.length === 1, "one drawn line reads " + JSON.stringify(words) + ", found " + found.length);
                return found[0];
            };
            compare(String(lineOf("Delete draft.txt?").color), title, "the title draws strongest");
            for (const words of ["6s", "Always allow", "/home/fixture/draft.txt"])
                compare(String(lineOf(words).color), side, words + " draws in the side ink");
            put(root.held);
            compare(String(answer("Cancel").foreground), String(Qt.color(root.look.answer.quiet.ink)));
            compare(String(answer("Delete").foreground), String(Qt.color(root.look.answer.danger.ink)));
            put(root.asked);
            compare(String(answer("Yes").foreground), String(Qt.color(root.look.answer.tinted.ink)));
            // The still orb's state name on the card.
            put(root.session({ conversation: { kind: "active", purpose: "conversation" }, capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }));
            tryVerify(() => displayedTextItems(bubble).some(item => displayedText(item) === "Listening" && shown(item)), 2000, "the still orb's name shows");
            compare(String(labelOf("Listening").color), text, "the state's name draws in the message ink");
        }

        // Every text of the overlay follows the theme's font family and
        // size: the state's name, a message, a held request's title, its
        // seconds left, Always allow and both answers.
        function test_every_text_follows_the_theme_font() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const held = createTemporaryObject(heldBox, root, { holdLeft: 6, hold: { kind: "held", purpose: "action", id: "f1", gen: 1,
                digest: "d", tool: "files.delete", verb: "Delete", destructive: true, grantable: true, always: false, label: "",
                details: "", pressNeeded: false, text: "Delete draft.txt?\n/home/fixture/draft.txt" } });
            const said = createTemporaryObject(plainBox, root, { y: root.height / 2,
                content: { kind: "state", status: "Listening", mark: "", body: { kind: "heard", text: "What is on my calendar today?" }, key: "1", settled: false } });
            verify(held !== null && said !== null);
            verify(renderedFrame(held));
            const lineOf = (card, words) => {
                const found = displayedTextItems(card).filter(item => displayedText(item) === words && item.visible);
                verify(found.length === 1, "one drawn line reads " + JSON.stringify(words) + ", found " + found.length);
                return found[0];
            };
            const answerLabel = words => {
                const button = all(held, []).find(item => item.quiet !== undefined && item.form !== undefined && item.text === words);
                verify(button !== undefined, "the " + words + " answer draws");
                return button.contentItem.children.find(child => child.role === "button");
            };
            const texts = () => [["the title", lineOf(held, "Delete draft.txt?")], ["the seconds left", lineOf(held, "6s")],
                ["Always allow", lineOf(held, "Always allow")], ["Cancel", answerLabel("Cancel")], ["Delete", answerLabel("Delete")],
                ["the state's name", lineOf(said, "Listening")], ["a message", lineOf(said, "What is on my calendar today?")]];
            const before = texts().map(([name, item]) => [name, item.font.pixelSize]);
            const family = "DejaVu Serif";
            compare(UnitTheme.override({ font: { size: 24, family: { sans: family, caps: family } }, motion: { scale: 0 } }), "ok");
            verify(renderedFrame(held));
            const after = texts();
            for (let i = 0; i < after.length; i++) {
                const [name, item] = after[i];
                compare(item.font.family, family, name + " takes the theme's family");
                verify(item.font.pixelSize > before[i][1], name + " grows with the theme's size: " + before[i][1] + " to " + item.font.pixelSize);
            }
        }

        // On a layer whose compositor cannot report presentation, no frame
        // can show the request: Delete takes no click, the reason stands as
        // the card's muted line above the answers, nothing stands under
        // them, Cancel still answers, and the request is never acknowledged.
        function test_a_request_without_presentation_cannot_be_confirmed() {
            presentedHost.presentationAvailable = false;
            put(root.held);
            const confirm = answer("Delete");
            const cancel = answer("Cancel");
            const reason = displayedTextItems(bubble).filter(item => displayedText(item) === bubble.unavailableReason && shown(item));
            compare(reason.length, 1, "the reason shows once");
            verify(reason[0].mapToItem(bubble, 0, reason[0].height).y <= cancel.mapToItem(bubble, 0, 0).y,
                "the reason stands above the answers, nothing under them");
            compare(confirm.disabledReason, bubble.unavailableReason);
            compare(confirm.lock.locked, true, "Delete is unavailable");
            compare(cancel.lock.locked, false, "Cancel stays available");
            verify(bubble.approvalWhole, "the request's column still draws whole");
            mouseClick(confirm);
            compare(service.confirmed, null, "Delete takes no click");
            compare(service.acknowledged.filter(entry => entry.item === bubble).length, 0, "the drawn frames acknowledge nothing");
            presentedHost.presentationAvailable = true;
            tryVerify(() => service.acknowledged.some(entry => entry.item === bubble && entry.hold.id === "a"), 2000,
                "a presented frame acknowledges the request once presentation returns");
            compare(confirm.lock.locked, false, "Delete is available again");
            compare(confirm.disabledReason, "", "the reason leaves with the condition");
        }

        // The main's exact text is the result. Markup is part of it, and
        // shrinking either line must invalidate the presentation.
        function test_owner_question_is_whole() {
            const text = "Pay <b>North Street Water</b>?\nSend $46.20 for the December bill.";
            const layer = presentedOn(root.width, root.height, root.ownerQuestion("main", text));
            tryVerify(() => acknowledgedOn(layer, "main"));
            compare(layer.approvalText.text, text);
            verify(!findChild(layer, "alwaysAllow").visible);
            const answers = findChild(layer, "overlayCard").answerItems;
            compare(answers.map(item => item.text), ["No", "Yes"]);
            for (const part of text.split("\n")) {
                const line = linesOf(layer, part)[0];
                compare(line.textFormat, Text.PlainText);
                compare(line.elide, Text.ElideNone);
                line.wrapMode = Text.NoWrap;
                line.width = Math.floor(line.contentWidth / 2);
                verify(line.contentWidth > line.width);
                compare(layer.approvalText.text, "");
            }
        }

        // A press that began on another question cannot answer this one,
        // even if the replacement draws under the same pointer.
        function test_owner_question_needs_a_fresh_press() {
            const text = "Pay North Street Water $46.20?";
            put(root.ownerQuestion("old", text));
            tryVerify(() => acknowledgedOn(bubble, "old"));
            const yes = answer("Yes");
            mousePress(yes);
            verify(yes.pressed);
            put(root.ownerQuestion("new", text));
            tryVerify(() => acknowledgedOn(bubble, "new"));
            mouseRelease(yes);
            compare(service.confirmed, null);
            mouseClick(yes);
            compare(service.confirmed.id, "new");
        }

        function test_owner_question_answers_wait_for_playback() {
            const text = "Pay North Street Water $46.20?";
            for (const change of [{ played: false }, { shownAt: null }, { since: 1 }]) {
                const state = root.ownerQuestion("q", text);
                Object.assign(state.approval, change);
                put(state);
                tryVerify(() => acknowledgedOn(bubble, "q"));
                mouseClick(answer("No"));
                mouseClick(answer("Yes"));
                compare(service.confirmed, null);
                compare(service.cancelled, null);
            }
            put(root.ownerQuestion("q", text));
            mouseClick(answer("No"));
            compare(service.cancelled.source, "button");
            compare(service.cancelled.hold.id, "q");
        }

        function test_owner_question_lost_presentation_withdraws() {
            put(root.ownerQuestion("q", "Pay North Street Water $46.20?"));
            tryVerify(() => acknowledgedOn(bubble, "q"));
            const yes = answer("Yes");
            mousePress(yes);
            presentedHost.presented = false;
            compare(service.cancelled.hold.id, "q");
            compare(service.cancelled.source, undefined);
            presentedHost.presented = true;
            mouseRelease(yes);
            mouseClick(yes);
            compare(service.confirmed, null);
            verify(!bubble.approvalPresented);
        }

        function test_owner_question_too_tall_withdraws_before_speech() {
            const text = "Pay North Street Water $46.20? ".repeat(16);
            const layer = presentedOn(360, 360, root.ownerQuestion("tall", text));
            tryVerify(() => service.cancelled !== null);
            compare(service.cancelled.hold.id, "tall");
            compare(service.cancelled.source, undefined);
            verify(!acknowledgedOn(layer, "tall"));
        }

        function test_owner_question_hidden_before_feedback_stays_withdrawn() {
            presentedHost.delayFeedback = true;
            const layer = presentedOn(root.width, root.height, root.ownerQuestion("hidden", "Pay North Street Water $46.20?"));
            tryVerify(() => layer.submittedFrames.some(frame => frame.hold.id === "hidden"));
            const serial = layer.submittedFrames.find(frame => frame.hold.id === "hidden").serial;
            layer.plateLayer.visible = false;
            verify(service.cancelled !== null);
            compare(service.cancelled.hold.id, "hidden");
            compare(service.cancelled.source, undefined);
            layer.plateLayer.visible = true;
            presentedHost.feedbackPresented(serial);
            verify(!acknowledgedOn(layer, "hidden"));
        }

        // A held request is acknowledged on the frames of the window that
        // draws the plates, never on the frames of the layer the orb draws
        // in: with the plates in a window that shows no frame, the orb's
        // window draws and nothing is acknowledged; once the plates' window
        // shows, its frames acknowledge the request.
        function test_a_held_request_waits_for_the_plates_window() {
            QsWindow.window = presentedHost;
            const layer = createTemporaryObject(sizedBubble, root, { width: plateWindow.width, height: plateWindow.height, screen: { name: "unit" }, service: service });
            verify(layer !== null, "the sized overlay builds");
            try {
                layer.plateLayer.parent = plateWindow.contentItem;
                compare(layer.plateWindow, plateWindow, "the plates draw in their own window");
                service.sessionState = root.held;
                for (let frame = 0; frame < 5; frame++) verify(renderedFrame(root), "the orb's window draws");
                verify(!acknowledgedOn(layer, "a"), "no frame of the orb's window acknowledges the request");
                compare(layer.displayedHold, null, "nothing is displayed before the plates' window draws");
                presentedHost.sourceWindow = plateWindow;
                plateWindow.visible = true;
                tryVerify(() => acknowledgedOn(layer, "a"), 2000, "a presented frame of the plates' window acknowledges the request");
                layer.plateLayer.parent = layer;
                compare(layer.displayedHold, null, "a move of the plates to another window starts over");
            } finally {
                layer.plateLayer.parent = layer;
                plateWindow.visible = false;
                presentedHost.sourceWindow = Qt.binding(() => root.Window.window);
            }
        }

        // The plates' window maps only while a plate shows, and Quickshell
        // hides the content item of a hidden window, so whether a plate
        // shows cannot read the plates' own drawn visibility: a held request
        // still asks for the window while the plates sit under a hidden item.
        function test_hidden_plates_still_ask_for_their_window() {
            const hiddenHost = createTemporaryQmlObject("import QtQuick; Item { visible: false }", root);
            const layer = createTemporaryObject(sizedBubble, root, { width: plateWindow.width, height: plateWindow.height, screen: { name: "unit" }, service: service });
            verify(layer !== null, "the sized overlay builds");
            try {
                layer.plateLayer.parent = hiddenHost;
                service.sessionState = root.held;
                verify(!layer.plateLayer.visible, "the hidden window hides its plates");
                verify(layer.platesShown, "a held request asks for the plates' window while it is hidden");
            } finally {
                layer.plateLayer.parent = layer;
            }
        }

        // On a layer narrower than the prompt's width the prompt reflows to
        // the overlay's width: the question and the path draw whole inside
        // the layer before the request is acknowledged.
        function test_a_narrow_layer_shows_the_whole_prompt_before_acknowledging() {
            const text = "Delete the quarterly planning notes for the design review?\n/home/fixture/projects/planning/2026/quarterly/design-review-notes.txt";
            const layer = presentedOn(360, root.height, root.session({ approval: { kind: "held", id: "n", gen: 1, digest: "d", purpose: "action",
                tool: "files.delete", physical: true, verb: "Delete", destructive: true, text: text } }));
            tryVerify(() => acknowledgedOn(layer, "n"), 2000, "the narrow prompt is acknowledged");
            for (const line of text.split("\n")) {
                const drawn = linesOf(layer, line);
                compare(drawn.length, 1, "one drawn line reads " + line);
                verify(inside(layer, drawn[0]), "the line lies inside the 360 px layer: " + line);
                verify(drawn[0].height >= drawn[0].implicitHeight, "the line draws whole: " + line);
            }
        }

        // A file's title stays one line with its name shortened in the
        // middle, its start and end kept, while the whole path stands under
        // it; the request is still acknowledged, its text drawn whole.
        function test_a_file_title_shortens_its_name_in_the_middle() {
            const name = "Datenschutzgrundverordnungskonformitaetspruefung.pdf";
            const text = "Delete " + name + "?\n/home/fixture/Dokumente/" + name;
            const layer = presentedOn(360, root.height, root.session({ approval: { kind: "held", id: "m", gen: 1, digest: "d", purpose: "action",
                tool: "files.delete", physical: true, verb: "Delete", destructive: true, text: text } }));
            tryVerify(() => acknowledgedOn(layer, "m"), 2000, "the request is acknowledged");
            const title = linesOf(layer, text.split("\n")[0]);
            compare(title.length, 1, "one title");
            compare(title[0].lineCount, 1, "the title keeps one line");
            compare(title[0].elide, Text.ElideMiddle, "the name gives way in its middle");
            verify(title[0].truncated, "the long name is shortened");
            const path = linesOf(layer, text.split("\n")[1]);
            compare(path.length, 1, "one path");
            verify(!path[0].truncated && path[0].height >= path[0].implicitHeight, "the path draws whole");
        }

        // A file request of one line, as an application's launcher opens,
        // is its question alone: no path line, and its frame acknowledges it.
        function test_a_one_line_file_request_is_its_question() {
            const text = "Open org.example.Editor.desktop?";
            const layer = presentedOn(root.width, root.height, root.session({ approval: { kind: "held", id: "o", gen: 1, digest: "d", purpose: "action",
                tool: "apps.open", physical: false, verb: "Open", destructive: false, text: text } }));
            tryVerify(() => acknowledgedOn(layer, "o"), 2000, "the one-line request is acknowledged");
            compare(linesOf(layer, text).length, 1, "the question draws once");
        }

        // A question that wraps ends no line on one word alone: each longer
        // prefix of a sentence starts a new line with one word at some
        // length, which the card's width balances.
        function test_no_question_line_ends_with_one_word_alone() {
            const words = "Send the summary of the design review, the lunch plans with Sam and the reminder about the dentist to Dana before four today".split(" ");
            for (let count = 8; count <= words.length; count++) {
                const text = words.slice(0, count).join(" ") + "?";
                put(root.session({ approval: { kind: "held", id: "b" + count, gen: 1, digest: "d", purpose: "release", tool: "release",
                    physical: false, verb: "Confirm", destructive: false, text: text } }));
                const title = labelOf(text);
                if (title.lineCount < 2) continue;
                tryVerify(() => title.lastLineText() !== null, 2000, "the last line reads: " + text);
                verify(title.lastLineText().trim().indexOf(" ") !== -1, "the last line holds more than one word: " + text);
            }
        }

        // A payload that fits the room the layer leaves draws whole, so a
        // keyboard user, who cannot scroll the passive layer, reads every
        // line Confirm confirms: a 20-line write on a 1040 px layer, past
        // the look's `layout.payload`, is acknowledged with no line scrolled
        // away.
        function test_a_payload_that_fits_the_layer_draws_whole() {
            const layer = presentedOn(root.width, 1040, root.write("f", 20));
            tryVerify(() => acknowledgedOn(layer, "f"), 2000, "the 20-line write is acknowledged");
            const area = all(layer, []).find(item => item.overflowing !== undefined && layer.drawn(item));
            verify(area !== undefined, "the payload draws");
            const text = area.contentItem.children.find(item => item.role !== undefined);
            verify(text.implicitHeight > root.look.layout.payload, "the payload runs past the look's floor: " + text.implicitHeight);
            verify(!area.overflowing, "no line scrolls away");
            verify(area.height >= text.implicitHeight, "the region holds the whole payload: " + area.height);
            verify(inside(layer, area), "the payload lies inside the layer");
        }

        // A long file's payload scrolls in the room the layer leaves, so a
        // 60-line write on a 1040 px layer keeps its answers on the layer:
        // the request is acknowledged with the region in the pointer's
        // reach, and Write answers it.
        function test_a_long_payload_leaves_the_prompt_answerable() {
            const layer = presentedOn(root.width, 1040, root.write("w", 60));
            tryVerify(() => acknowledgedOn(layer, "w"), 2000, "the long write is acknowledged");
            const area = all(layer, []).find(item => item.overflowing !== undefined && layer.drawn(item));
            verify(area !== undefined, "the payload draws in a scrolled region");
            verify(area.overflowing, "the payload runs past the region");
            verify(inside(layer, area), "the region lies inside the layer");
            verify(layer.inputItems.indexOf(area) !== -1, "the region takes the pointer, so the wheel scrolls it");
            const confirm = all(layer, []).find(item => item.quiet !== undefined && item.form !== undefined && item.text === "Write" && layer.drawn(item));
            verify(confirm !== undefined && inside(layer, confirm), "Write lies inside the layer");
            mouseClick(confirm);
            verify(service.confirmed !== null && service.confirmed.id === "w", "Write answers the long write");
        }

        // A long note's new text scrolls as a long file's does, and Replace
        // answers it. Its whole name and what happens to the old text stand
        // above the region: no path under the title repeats a cut name.
        function test_a_long_note_scrolls_under_its_whole_name() {
            const layer = presentedOn(root.width, 1040, root.replaceNote("r", 60));
            tryVerify(() => acknowledgedOn(layer, "r"), 2000, "the long note is acknowledged");
            const area = all(layer, []).find(item => item.overflowing !== undefined && layer.drawn(item));
            verify(area !== undefined && area.overflowing, "the new text runs past a scrolled region");
            verify(inside(layer, area), "the region lies inside the layer");
            verify(layer.inputItems.indexOf(area) !== -1, "the region takes the pointer, so the wheel scrolls it");
            for (const text of [root.noteTitle, root.noteLine]) {
                const line = linesOf(layer, text);
                compare(line.length, 1, "one drawn line reads " + text);
                verify(!line[0].truncated && line[0].height >= line[0].implicitHeight, "the line draws whole: " + text);
                verify(inside(layer, line[0]), "the line lies inside the layer: " + text);
                verify(all(area, []).indexOf(line[0]) === -1, "the line does not scroll: " + text);
            }
            verify(linesOf(layer, root.noteTitle)[0].lineCount > 1, "the long name wraps");
            const confirm = all(layer, []).find(item => item.quiet !== undefined && item.form !== undefined && item.text === "Replace" && layer.drawn(item));
            verify(confirm !== undefined && inside(layer, confirm), "Replace lies inside the layer");
            mouseClick(confirm);
            verify(service.confirmed !== null && service.confirmed.id === "r", "Replace answers the long note");
        }

        // A layer too short for the card's own lines and the region's least
        // height holds both requests unanswered.
        function test_a_short_layer_acknowledges_no_long_text_data() {
            return [{ tag: "file", state: root.write("s", 60) }, { tag: "note", state: root.replaceNote("s", 60) }];
        }
        function test_a_short_layer_acknowledges_no_long_text(data) {
            const layer = presentedOn(root.width, 320, data.state);
            verify(renderedFrame(root), "the short layer draws");
            verify(!layer.approvalWhole, "the card does not fit");
            verify(renderedFrame(root), "a second frame draws");
            verify(!acknowledgedOn(layer, "s"), "no frame acknowledges it");
        }

        // A payload at the approval bound, 16 KiB (ToolRouter.js
        // RESULT_BYTES), lays out past 16384 px, the maximum texture size of
        // many GPUs; no item in the held request's column draws through a
        // layer taller than the payload's region, so no texture of the
        // payload's whole length is asked for.
        function test_a_payload_at_the_bound_layers_no_texture_past_its_region() {
            const head = "Write notes.txt?\n/home/fixture/notes.txt\n";
            const body = [];
            while (head.length + (body.length + 1) * 2 <= 16 * 1024) body.push("x");
            const text = head + body.join("\n");
            const layer = presentedOn(root.width, 1040, root.session({ approval: { kind: "held", id: "b", gen: 1, digest: "d", purpose: "action",
                tool: "files.write", physical: false, verb: "Write", destructive: false, text: text } }));
            tryVerify(() => acknowledgedOn(layer, "b"), 2000, "the write at the bound is acknowledged");
            const area = all(layer, []).find(item => item.overflowing !== undefined && layer.drawn(item));
            verify(area !== undefined, "the payload draws in a scrolled region");
            const column = area.parent;
            const label = area.contentItem.children.find(item => item.role !== undefined);
            tryVerify(() => label.implicitHeight > 16384, 2000, "the payload lays out past 16384 px: " + label.implicitHeight);
            const layered = all(column, []).filter(item => item.layer !== undefined && item.layer.enabled && layer.drawn(item));
            for (const item of layered)
                verify(item.height <= area.height, "a layer in the column stands taller than the region: " + item + " " + item.height);
        }
    }
}
