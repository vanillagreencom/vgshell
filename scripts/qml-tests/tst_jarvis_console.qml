import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// The message box keeps a visible keyboard target as typing turns off and
// on, and leaves a panel's or another control's focus alone, and its
// locked reason opens inside the box, off the notice above it. History and
// Needs you open as panels over Chat from the header, hold the keys and
// give them back. History is one list in time groups under five filters,
// and each task row offers its own Open and Stop, with no selection. An
// ask card's actions are icons that light for the pointer and the focus,
// and unread sources fold into one notice.
Item {
    id: root
    width: 760
    height: 900

    property var recoveryConsole: null
    property int destroyedRecoveryConsoles: 0
    property var savedShortcutNames: null

    // Status values over Session's initial record with REGIONS set, the
    // AI model the daemon names beside it.
    function values(regions) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gate: { kind: "up" } }, regions);
        return { daemon: { tone: "info", text: "Jarvis is ready; microphone is off" }, audio: { tone: "ok", text: "Device list ready" },
            detail: { phase: Session.phaseOf(s), seq: 1, state: s, brain: "Claude Opus 5.5", conversationId: "fixture:" + s.history.epoch } };
    }

    function shellWith(values) {
        return {
            screens: { current: null },
            status: { values: values },
            session: { locked: false },
            settings: { holdToTalk: true, voiceProvider: "gemini", home: "" },
            shortcut: { keys: { talk: "SUPER+code:44", "voice-mute": "SUPER+CTRL+M", deny: null, stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y", console: "SUPER+ALT+C" } },
            ipc: { handle: (name, fn) => {}, call: (name, arg) => "ok" },
            surfaces: { openPage: (page, tab) => {} }
        };
    }

    Console { id: jarvisConsole; anchors.fill: parent }
    // Component-created objects accept destroy(); the declaration's context
    // outlives both real Console instances.
    // https://doc.qt.io/qt-6/qtqml-javascript-dynamicobjectcreation.html#deleting-objects-dynamically
    Component {
        id: sizedConsoleComponent
        Console {}
    }
    Component {
        id: recoveryConsoleComponent
        Console { anchors.fill: parent; Component.onDestruction: root.destroyedRecoveryConsoles++ }
    }
    Button { id: outside; text: "Outside Console" }

    UnitCase {
        name: "jarvisConsole"
        when: windowShown

        function init() {
            UnitTheme.reset();
            root.savedShortcutNames = ShortcutLabels.names;
            ShortcutLabels.names = Object.assign({}, ShortcutLabels.symbolNames, { "CODE:44": { keysym: "j", codepoint: 106 } });
            jarvisConsole.panel = "";
            jarvisConsole.historyType = 0;
            jarvisConsole.selectedSession = "";
            jarvisConsole.forwardedAnswer = "";
            jarvisConsole.historyQuery = "";
            jarvisConsole.shell = root.shellWith(root.values({}));
            composerControls().entry.text = "";
            wait(0); // Drain the tab's queued focus before each case chooses its control.
            outside.forceActiveFocus();
        }

        function collect(node, test, out) {
            if (test(node)) out.push(node);
            for (const child of node.children) collect(child, test, out);
            return out;
        }
        function composerControls() {
            const all = collect(jarvisConsole, n => true, []);
            return {
                entry: all.find(n => n.placeholderText === "Message Jarvis"),
                send: all.find(n => n.label === "Send message"),
                stop: all.find(n => n.label === "Stop Jarvis"),
                speechHint: displayedTextItems(jarvisConsole).find(n => n instanceof LinkText && n.text === jarvisConsole.speechOnlyText)
            };
        }
        // The console's header controls by their object names, and the
        // History panel's controls.
        function header(name) { return findChild(jarvisConsole, name); }
        function historyControls(console) {
            const all = collect(console, n => true, []);
            return {
                panel: all.find(n => n.objectName === "historyPanel"),
                search: all.find(n => n.placeholderText === "Search history"),
                filter: all.find(n => n.accessibleLabel === "Filter history")
            };
        }
        // The History rows CONSOLE shows, in their order.
        function historyRows(console) {
            return collect(console, n => n instanceof MessageRow && n.kind !== undefined && n.live === true && n.visible, []);
        }
        // Whether the window's focus lies inside ITEM.
        function focusWithin(item) {
            for (let at = item.Window.activeFocusItem; at !== null; at = at.parent) if (at === item) return true;
            return false;
        }

        // The card that draws the ask with ID in CONSOLE, and its row.
        function askCard(console, id) {
            return collect(console, n => n instanceof Card && n.visible && n.ask !== undefined && n.ask !== null && n.ask.id === id, [])[0];
        }
        function askRow(console, id) {
            const card = askCard(console, id);
            return card === undefined ? undefined : collect(card, n => n instanceof MessageRow, [])[0];
        }
        // The control ROW draws for its action ID.
        function askAction(row, id) {
            return row.actionAt(row.actions.findIndex(action => action.id === id));
        }
        // The source icon ITEM draws.
        function sourceOf(item) {
            return collect(item, n => n instanceof IconButton && n.visible && n.iconName === "external-link", [])[0];
        }
        // The question ITEM draws: the shown LinkText of a question, the
        // one that names it.
        function askText(item) {
            return collect(item, n => n instanceof LinkText && n.question !== undefined && n.visible, [])[0];
        }
        // The dialog CONSOLE shows.
        function shownDialog(console) {
            return collect(console, n => n instanceof Dialog && n.visible, [])[0];
        }
        // A press of WORDS, one link of LINK, where a drawn frame shows
        // them: before the frame, a positioner may not yet have moved the
        // controls declared after them off their place.
        function clickWords(link, words) {
            const index = link.links.findIndex(item => item.words === words);
            verify(index !== -1, words + " is a link in " + JSON.stringify(link.plain));
            tryVerify(() => link.underlined.some(span => span.index === index), 2000, "the words are laid out");
            verify(renderedFrame(link), "the window draws the words");
            const span = link.underlined.find(item => item.index === index);
            // A Markdown text's spans hold their own line's top and height.
            const y = span.top !== undefined ? span.top + span.height / 2 : span.line * link.linePitch + link.linePitch / 2;
            mouseClick(link, (span.left + span.right) / 2, y);
        }
        function ask(id, what) {
            return { id: id, revision: "one", kind: "jarvis-ask", what: what, askedBy: { id: "jarvis", name: "Jarvis" },
                askedAt: new Date().toISOString(), link: { label: "Slack thread", url: "https://slack.example.invalid/archives/C0/p1" },
                state: "open", snoozedUntil: null,
                actions: { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } } };
        }
        // CONSOLE on Needs you over the ACTIVE asks; the list it returns
        // gathers each command the console starts. ADJUST, when given,
        // changes the shell's stand-ins before the console reads it.
        function showAsks(console, active, adjust) {
            const values = root.values({});
            values.ownerAsks = { kind: "ready", homeId: "home", revision: "one", active: active, snoozed: [],
                activeCount: active.length, snoozedCount: 0, activeCursor: null, activeNextCursor: null, snoozedCursor: null, snoozedNextCursor: null };
            const opened = [];
            const shell = root.shellWith(values);
            shell.run = { detached: argv => { opened.push(argv); return "ok"; } };
            if (adjust !== undefined) adjust(shell);
            console.shell = shell;
            console.panel = "needs";
            wait(0);
            return opened;
        }

        function cleanup() {
            if (root.recoveryConsole !== null) {
                root.recoveryConsole.destroy();
                root.recoveryConsole = null;
            }
            jarvisConsole.closeAskEditor();
            jarvisConsole.closeUnreadDetails();
            jarvisConsole.panel = "";
            jarvisConsole.snoozedExpanded = false;
            jarvisConsole.visible = true;
            wait(0);
            ShortcutLabels.names = root.savedShortcutNames;
        }

        function test_needs_you_shows_partial_rows_data() {
            return [
                { tag: "complete-empty", partial: false, row: false },
                { tag: "partial-empty", partial: true, row: false },
                { tag: "partial-with-row", partial: true, row: true }
            ];
        }
        function test_needs_you_shows_partial_rows(data) {
            const source = "ssh:vg-control · project-list · registration-unreadable unreadable";
            const rows = data.row ? [ask("partial-ask", "Choose a title for the reading shelf.")] : [];
            showAsks(jarvisConsole, rows, shell => {
                if (data.partial) shell.status.values.ownerAsks.unread = [source];
            });
            verify(renderedFrame(jarvisConsole), "Needs you draws the list");
            const notice = findChild(jarvisConsole, "askUnreadNotice");
            compare(notice.visible, data.partial);
            const words = displayedTextItems(jarvisConsole).map(displayedText);
            verify(!words.some(text => text.includes(source)), "the source shows in Details alone");
            compare(words.includes("0 waiting for you"), !data.partial);
            verify(!words.includes("Your asks are unavailable"));
            compare(askRow(jarvisConsole, "partial-ask") !== undefined, data.row);
        }

        // Repeated unread sources make one warning with Retry and Details;
        // Details lists each source once, a repeated one with its count, and
        // closes back to Details.
        function test_unread_sources_fold_into_one_notice_with_details() {
            const timeout = "ssh:admin@vg-control · mailbox-read · timeout";
            const refused = "ssh:admin@vg-build · mailbox-read · refused";
            const calls = [];
            showAsks(jarvisConsole, [ask("partial-ask", "Choose a title for the reading shelf.")], shell => {
                shell.status.values.ownerAsks.unread = [timeout, timeout, refused, timeout, "3 more unread sources"];
                shell.ipc.call = (name, arg) => { calls.push(name); return "ok"; };
            });
            verify(renderedFrame(jarvisConsole), "Needs you draws the list");
            const notice = findChild(jarvisConsole, "askUnreadNotice");
            verify(notice.visible);
            compare(notice.tone, "warning");
            compare(notice.text, "Questions from vg-control and vg-build could not be loaded, so this list may be incomplete.",
                "the notice names the places in plain words");
            compare(collect(jarvisConsole.asksBody, n => n instanceof Callout && n.visible, []).length, 1, "one notice holds the partial list");
            verify(!displayedTextItems(jarvisConsole).map(displayedText).some(text => text.includes("ssh:")), "no source shows outside Details");
            const action = text => collect(notice, n => n instanceof RowAction && n.visible && n.text === text, [])[0];
            action("Retry").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(calls.filter(name => name === "owner-asks-refresh").length, 1, "Retry refreshes the asks");
            const details = action("Details");
            details.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            tryVerify(() => shownDialog(jarvisConsole) !== undefined, 1000, "Details opens its dialog");
            const dialog = shownDialog(jarvisConsole);
            const lines = displayedTextItems(dialog).map(displayedText);
            const timeouts = lines.filter(line => line.startsWith(timeout));
            compare(timeouts.length, 1, "a repeated source shows once");
            verify(timeouts[0] !== timeout && timeouts[0].includes("3"), "it carries its count");
            compare(lines.filter(line => line === refused).length, 1, "a single source shows as it is");
            verify(lines.includes("3 more unread sources"));
            const inDialog = () => { for (let at = dialog.Window.activeFocusItem; at !== null; at = at.parent) if (at === dialog) return true; return false; };
            tryVerify(inDialog, 1000, "the dialog takes the keys");
            keyClick(Qt.Key_Escape);
            tryVerify(() => shownDialog(jarvisConsole) === undefined, 1000, "Escape closes Details");
            tryCompare(details, "activeFocus", true, 1000, "the focus returns to Details");
        }

        // The places a notice names, from the package's source summaries:
        // an ssh route's host, this computer for any other route, each once;
        // a summary with no route names none.
        function test_unread_places_name_each_host_once_data() {
            return [
                { tag: "empty", unread: [], places: [], text: "Some questions could not be loaded, so this list may be incomplete." },
                { tag: "user-at-host", unread: ["ssh:admin@vg-control · mailbox-read · timeout"], places: ["vg-control"],
                    text: "Questions from vg-control could not be loaded, so this list may be incomplete." },
                { tag: "host-alone", unread: ["ssh:vg-control · project-list · registration-unreadable unreadable"], places: ["vg-control"] },
                { tag: "repeated", unread: ["ssh:admin@vg-control · mailbox-read · timeout", "ssh:admin@vg-control · mailbox-read · refused"], places: ["vg-control"] },
                { tag: "local", unread: ["home · mailbox-read · unreadable"], places: ["this computer"],
                    text: "Questions from this computer could not be loaded, so this list may be incomplete." },
                { tag: "summary-only", unread: ["3 more unread sources"], places: [] },
                { tag: "three", unread: ["ssh:a@one · list · timeout", "3 more unread sources", "ssh:b@two · list · timeout", "local · list · timeout"],
                    places: ["one", "two", "this computer"], text: "Questions from one, two and this computer could not be loaded, so this list may be incomplete." }
            ];
        }
        function test_unread_places_name_each_host_once(data) {
            const places = jarvisConsole.unreadPlaces(data.unread);
            compare(JSON.stringify(places), JSON.stringify(data.places));
            if (data.text !== undefined) compare(jarvisConsole.unreadText(places), data.text);
        }

        // An overseer is a role and reads with "the" inside a sentence; a
        // name reads alone. Every tooltip and badge that names the asker
        // reads it so.
        function test_an_overseer_reads_with_the_data() {
            return [
                { tag: "overseer", name: "VGS overseer", phrase: "the VGS overseer" },
                { tag: "other-overseer", name: "Kendex overseer", phrase: "the Kendex overseer" },
                { tag: "name", name: "Jarvis", phrase: "Jarvis" }
            ];
        }
        function test_an_overseer_reads_with_the(data) {
            compare(jarvisConsole.askerInSentence(data.name), data.phrase);
            const row = Object.assign(ask("asked", "Restart px13"), { askType: "task", askedBy: { id: "asker", name: data.name } });
            const tips = jarvisConsole.askActions(row).map(action => action.tooltip);
            compare(tips.slice(0, 2), ["Send your answer to " + data.phrase + ".",
                "Tell " + data.phrase + " it is done. The question closes once they confirm it."]);
            const checking = Object.assign({}, row, { state: "checking" });
            compare(jarvisConsole.askState(checking), "Waiting for " + data.phrase);
        }

        // Cards still on the person come first; a card that waits on its
        // asker moves below them, in the package's order, and keeps its
        // controls and their focus through the move.
        function test_waiting_cards_sort_below_open_ones() {
            const replied = ask("replied", "Choose the cover");
            const checked = Object.assign(ask("checked", "Restart px13"), { askType: "task" });
            const open = ask("open", "Choose the title");
            let shell;
            showAsks(jarvisConsole, [replied, checked, open], fixture => { shell = fixture; });
            verify(renderedFrame(jarvisConsole), "Needs you draws the cards");
            const top = id => askCard(jarvisConsole, id).mapToItem(jarvisConsole.asksBody, 0, 0).y;
            tryVerify(() => top("replied") < top("checked") && top("checked") < top("open"), 1000, "the package's order at rest");
            const reply = askAction(askRow(jarvisConsole, "replied"), "reply");
            reply.forceActiveFocus(Qt.TabFocusReason);
            verify(reply.activeFocus);
            const request = { action: "reply", id: "replied", requestId: "sorted", expectedRevision: "one", text: "Blue.", until: null };
            const values = Object.assign({}, shell.status.values, {
                ownerAsks: Object.assign({}, shell.status.values.ownerAsks, { active: [replied, Object.assign({}, checked, { state: "checking" }), open] }),
                ownerAskAnswer: { kind: "answered", home: "", request: request, result: { v: 1, requestId: "sorted", kind: "accepted", state: "open", cause: "" } } });
            jarvisConsole.shell = Object.assign({}, shell, { status: { values: values } });
            tryVerify(() => top("open") < top("replied") && top("replied") < top("checked"), 1000, "waiting cards follow the open one in the package's order");
            compare(askAction(askRow(jarvisConsole, "replied"), "reply"), reply, "the moved card keeps its Reply");
            verify(reply.activeFocus, "the focus moves with the card");
        }

        // Mark done shows on a Jarvis ask that is a task and not yet sent;
        // an approval is never a task, and a decision has no Done.
        function test_mark_done_shows_only_on_a_jarvis_task_data() {
            return [
                { tag: "jarvis-task", kind: "jarvis-ask", askType: "task", state: "open", done: true },
                { tag: "jarvis-decision", kind: "jarvis-ask", askType: "decision", state: "open", done: false },
                { tag: "jarvis-untyped", kind: "jarvis-ask", askType: undefined, state: "open", done: false },
                { tag: "tracker-task", kind: "tracker-item", askType: "task", state: "open", done: false },
                { tag: "fleet-task", kind: "fleet-approval", askType: "task", state: "open", done: false },
                { tag: "task-checking", kind: "jarvis-ask", askType: "task", state: "checking", done: false }
            ];
        }
        function test_mark_done_shows_only_on_a_jarvis_task(data) {
            const row = Object.assign(ask("rule", "Choose the rule"), { kind: data.kind, state: data.state });
            if (data.askType !== undefined) row.askType = data.askType;
            compare(jarvisConsole.askActions(row).some(action => action.id === "done"), data.done);
        }

        // The header's count and the Needs you panel count only the active
        // asks still on the person: a checking row and a row he replied to
        // wait on their askers. The icon's name carries the count.
        function test_needs_you_counts_only_what_waits_on_the_person() {
            const request = { action: "reply", id: "replied", requestId: "counted", expectedRevision: "one", text: "Blue.", until: null };
            showAsks(jarvisConsole, [ask("open", "Choose the cover"), ask("replied", "Choose the title"),
                Object.assign(ask("checked", "Restart the runner"), { askType: "task", state: "checking" })], shell => {
                shell.status.values.ownerAsks.activeCount = 5;
                shell.status.values.ownerAsks.activeNextCursor = "second-page";
                shell.status.values.ownerAskAnswer = { kind: "answered", home: "", request: request,
                    result: { v: 1, requestId: "counted", kind: "accepted", state: "open", cause: "" } };
            });
            verify(renderedFrame(jarvisConsole), "Needs you draws the cards");
            compare(jarvisConsole.needsYouCount, 3, "five active asks less the two loaded ones that wait");
            verify(displayedTextItems(jarvisConsole).some(item => displayedText(item) === "3 waiting for you"));
            const count = header("needsCount");
            verify(count.visible);
            compare([count.variant, count.text], ["unread", "3"], "the header counts the same asks");
            compare(header("needsAction").Accessible.name, "Needs you, 3 waiting");
        }

        // An ask action's state shows on its own card, through a notice in
        // the card's tone for it, and the list's top repeats none of it;
        // an unconfirmed action's Send again sends the held request again.
        function test_an_ask_action_shows_on_its_card_data() {
            return [
                { tag: "sending-reply", kind: "first-pending", action: "reply", tone: "info", retry: false },
                { tag: "sending-done", kind: "first-pending", action: "done", tone: "info", retry: false },
                { tag: "unconfirmed", kind: "unknown", action: "done", tone: "warning", retry: true, text: "Jarvis could not confirm it was told this is done." },
                { tag: "unconfirmed-reply", kind: "unknown", action: "reply", tone: "warning", retry: true, text: "Jarvis could not confirm it received your answer." },
                { tag: "not-sent", kind: "not-sent", action: "reply", tone: "danger", retry: false },
                { tag: "refused", kind: "answered", action: "reply", tone: "danger", retry: false, cause: "This ask changed. Refresh before trying again." }
            ];
        }
        function test_an_ask_action_shows_on_its_card(data) {
            const request = { action: data.action, id: "target", requestId: "held", expectedRevision: "one",
                text: data.action === "reply" ? "Use the blue cover." : "", until: null };
            const sent = [];
            showAsks(jarvisConsole, [Object.assign(ask("target", "Choose the cover"), { askType: "task" }), ask("other", "Choose the title")], shell => {
                shell.status.values.ownerAskAnswer = { kind: data.kind, home: "", request: request,
                    result: data.kind === "answered" ? { v: 1, requestId: "held", kind: "refused", state: "open", cause: data.cause } : null };
                shell.ipc.call = (name, arg) => { if (name === "owner-ask-action") sent.push(JSON.parse(arg)); return "ok"; };
            });
            verify(renderedFrame(jarvisConsole), "Needs you draws the cards");
            const noticeOf = id => collect(askCard(jarvisConsole, id), n => n.objectName === "askCardNotice" && n.visible, [])[0];
            const notice = noticeOf("target");
            verify(notice !== undefined, "the target card shows its action's state");
            compare(notice.tone, data.tone);
            compare(noticeOf("other"), undefined, "another card shows nothing");
            if (data.cause !== undefined) compare(notice.text, data.cause, "a refusal shows its cause");
            if (data.text !== undefined) compare(notice.text, data.text, "the notice names the asker the action did not reach");
            compare(collect(jarvisConsole.asksBody, n => n instanceof Callout && n.visible && n.objectName !== "askCardNotice", []).length, 0,
                "the list's top repeats none of it");
            const retry = collect(notice, n => n instanceof RowAction && n.visible && n.text === "Send again", [])[0];
            compare(retry !== undefined, data.retry);
            if (data.retry) {
                retry.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
                compare(sent.length, 1, "Send again sends once");
                compare(JSON.stringify(sent[0]), JSON.stringify(request), "Send again sends the held request again");
            }
        }

        // An accepted reply shows on its card, which waits for its asker as a
        // checking row does, and once the operation moves on to another ask
        // the service's record of the reply keeps it there. With the
        // operation gone and no record of the reply, as for a reply the
        // service could not record, the card neither shows it nor waits.
        function test_an_accepted_reply_shows_on_its_card_and_waits() {
            const request = { action: "reply", id: "target", requestId: "replied", expectedRevision: "one", text: "Use the <b>blue</b> cover.", until: null };
            const target = ask("target", "Choose the cover");
            const checked = Object.assign(ask("checked", "Choose the title"), { askType: "task", state: "checking",
                statusText: "Jarvis is checking your evidence before closing this ask." });
            let shell;
            showAsks(jarvisConsole, [target, checked], fixture => {
                shell = fixture;
                shell.status.values.ownerAskAnswer = { kind: "answered", home: "", request: request,
                    result: { v: 1, requestId: "replied", kind: "accepted", state: "open", cause: "" } };
            });
            verify(renderedFrame(jarvisConsole), "Needs you draws the cards");
            const replied = () => collect(askCard(jarvisConsole, "target"), n => n instanceof Label && n.visible && displayedText(n).includes(request.text), [])[0];
            const line = replied();
            verify(line !== undefined, "the card shows the reply");
            compare(displayedText(line), "You replied: " + request.text);
            compare(line.textFormat, Text.PlainText, "the reply shows as the characters he wrote");
            const message = askRow(jarvisConsole, "target");
            compare(message.stateText, "Waiting for Jarvis");
            compare(message.stateTone, "info");
            const waiting = askRow(jarvisConsole, "checked");
            compare([waiting.stateText, waiting.stateTone], [message.stateText, message.stateTone], "a checking row reads as waiting alike");
            verify(askAction(message, "reply").enabled, "a waiting card keeps its Reply");
            compare(askAction(message, "reply").tooltip, "Add to your answer to Jarvis.", "a waiting card's Reply adds to the answer");
            compare(waiting.actions.map(action => action.id), ["reply"], "a waiting card offers neither Snooze nor a second Done");
            compare(message.actions.map(action => action.id), ["reply"]);
            verify(!displayedTextItems(askCard(jarvisConsole, "checked")).some(item => displayedText(item) === checked.statusText),
                "the waiting badge stands for the package's checking line");
            verify(displayedTextItems(jarvisConsole).some(item => displayedText(item) === "0 waiting for you"), "a waiting card is not counted as on the person");

            const later = values => { jarvisConsole.shell = Object.assign({}, shell, { status: { values: values } }); wait(0); };
            const base = shell.status.values;
            // The record Service.recordOwnerAskReply publishes for the accepted reply.
            const recorded = { home: "", rows: [{ requestId: "replied", id: "target", what: target.what, askedBy: "Jarvis",
                askedAt: target.askedAt, repliedAt: Date.now(), text: request.text }] };
            later(Object.assign({}, base, { ownerAsksAnswered: recorded, ownerAskAnswer: { kind: "answered", home: "",
                result: { v: 1, requestId: "done", kind: "accepted", state: "checking", cause: "" },
                request: { action: "done", id: "checked", requestId: "done", expectedRevision: "one", text: "", until: null } } }));
            verify(replied() !== undefined, "the reply stays after the next action");
            compare(askRow(jarvisConsole, "target").stateText, "Waiting for Jarvis", "and the card still waits");
            later(Object.assign({}, base, { ownerAskAnswer: null, ownerAsks: Object.assign({}, base.ownerAsks, { active: [checked], activeCount: 1 }) }));
            later(Object.assign({}, base, { ownerAskAnswer: null }));
            verify(askRow(jarvisConsole, "target") !== undefined);
            compare(replied(), undefined, "a row that left the list keeps no reply");
            compare(askRow(jarvisConsole, "target").stateText, "", "nor waits");
        }

        // An ask card's action icons rest muted and light for the pointer
        // and the keyboard focus; its source icon ends their line.
        function test_an_ask_cards_actions_light_for_the_pointer_and_the_focus() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            showAsks(jarvisConsole, [Object.assign(ask("cover", "Choose the cover"), { askType: "task" })]);
            verify(renderedFrame(jarvisConsole), "Needs you draws the card");
            const message = askRow(jarvisConsole, "cover");
            tryVerify(() => message.actionAt(2) != null);
            const actions = [0, 1, 2].map(index => message.actionAt(index));
            compare(actions.map(button => button.label), ["Reply", "Mark done", "Snooze"], "a task offers Mark done");
            verify(actions.every(button => button instanceof IconButton));
            verify(actions.every(button => button.tooltip !== button.label), "each tooltip says what the action does");
            const source = sourceOf(message);
            fuzzyCompare(source.mapToItem(message, 0, source.height / 2).y, actions[0].mapToItem(message, 0, actions[0].height / 2).y, 1,
                "the source icon centres on the actions' line");
            compare(source.mapToItem(message, source.width, 0).x, message.width, "the source icon ends the line");
            for (const button of actions) {
                const glyph = button.contentItem;
                mouseMove(root, 1, 1);
                outside.forceActiveFocus();
                tryVerify(() => Qt.colorEqual(glyph.color, Theme.color.textMuted), 1000, button.label + " rests muted");
                mouseMove(button, button.width / 2, button.height / 2);
                tryVerify(() => !Qt.colorEqual(glyph.color, Theme.color.textMuted), 1000, "the pointer lights " + button.label);
                mouseMove(root, 1, 1);
                tryVerify(() => Qt.colorEqual(glyph.color, Theme.color.textMuted), 1000);
                button.forceActiveFocus(Qt.TabFocusReason);
                tryVerify(() => !Qt.colorEqual(glyph.color, Theme.color.textMuted), 1000, "the keyboard focus lights " + button.label);
            }
            outside.forceActiveFocus();
        }

        // An open from Jarvis's reply card names its answer: the console
        // puts the answer's top under the top fade band and marks it, not
        // at the end, where a newest answer taller than the view ends.
        function test_an_open_at_an_answer_places_its_top_and_marks_it() {
            const values = root.values({});
            const session = values.detail.conversationId;
            // Taller than the whole console, so no view height reaches it.
            const long = Array(800).fill("word").join(" ");
            const row = (gen, role, text, at) => ({ gen: gen, role: role, text: text, stage: "final", at: at, session: session });
            values.conversation = [row(1, "user", "first question", 10), row(1, "assistant", "first answer", 20),
                row(2, "user", "second question", 30), row(2, "assistant", long, 40)];
            jarvisConsole.shell = root.shellWith(values);
            jarvisConsole.open(JSON.stringify({ answer: { gen: 2, at: 40 } }));
            const view = collect(jarvisConsole, n => n.fadeExtent !== undefined && n.contentY !== undefined, [])[0];
            const answer = collect(jarvisConsole, n => n.sender === "Jarvis" && n.bodyText === long, [])[0];
            console.log("console-answer: answer=" + answer.height + " viewport=" + view.height);
            verify(answer.height > view.height, "the answer is taller than the view");
            tryVerify(() => answer.marked, 2000, "the console marks the answer");
            tryCompare(jarvisConsole, "placement", "held");
            // The mark shows as the answer is placed; the view takes its last
            // place once the window settles its height.
            tryVerify(() => answer.mapToItem(view.contentItem, 0, 0).y - view.contentY === view.clipPadding + view.fadeExtent, 2000,
                "the answer's top stands under the top fade band");
            verify(view.contentY < view.contentHeight - view.height, "the view is not at its end");
            compare(collect(jarvisConsole, n => n.sender !== undefined && n.marked === true, []).length, 1, "only the answer is marked");
        }

        function test_handoff_is_unsent_and_preserves_occupied_draft() {
            const sent = [];
            const shell = root.shellWith(root.values({}));
            shell.ipc.call = (name, arg) => { if (name === "say") sent.push(arg); return "ok"; };
            jarvisConsole.shell = shell;
            const entry = composerControls().entry;
            const text = "Facts only: <b>literal</b>\nProgram: ad-crasher\nDiagnose only.";
            jarvisConsole.open(JSON.stringify({ text: text }));
            compare(entry.text, text);
            compare(sent.length, 0);
            compare(jarvisConsole.conversation.length, 0);
            entry.text = "  My own draft\nbytes stay. ";
            const refused = jarvisConsole.acceptDraft("another failure");
            verify(!refused.ok);
            compare(entry.text, "  My own draft\nbytes stay. ");
            compare(sent.length, 0);
            entry.text = " ";
            verify(!jarvisConsole.acceptDraft("another failure").ok);
            compare(entry.text, " ");
            compare(sent.length, 0);
        }

        function test_handoff_preserves_active_ask_editor_data() {
            return [
                { tag: "reply", action: "reply", text: "  Keep my unsent reply.\nDo not replace it. " },
                { tag: "reply-whitespace", action: "reply", text: " \n  " },
                { tag: "later", action: "later", text: "" }
            ];
        }
        function test_handoff_preserves_active_ask_editor(data) {
            const values = root.values({});
            const ask = { id: "voice", revision: "one", kind: "jarvis-ask", what: "Choose the voice",
                askedBy: { id: "jarvis", name: "Jarvis" }, askedAt: new Date().toISOString(),
                link: { label: "Original thread", url: "https://example.invalid/thread" }, state: "open", snoozedUntil: null,
                actions: { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } } };
            values.ownerAsks = { kind: "ready", homeId: "home", revision: "one", active: [ask], snoozed: [],
                activeCount: 1, snoozedCount: 0, activeCursor: null, activeNextCursor: null,
                snoozedCursor: null, snoozedNextCursor: null };
            const sent = [];
            const shell = root.shellWith(values);
            shell.ipc.call = (name, arg) => { sent.push([name, arg]); return "ok"; };
            jarvisConsole.shell = shell;
            jarvisConsole.panel = "needs";
            wait(0);
            const row = askRow(jarvisConsole, ask.id);
            verify(row !== undefined);
            const action = askAction(row, data.action);
            action.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.editingAsk, ask, "the shipped row action opens this ask");
            compare(jarvisConsole.editingAction, data.action);
            const reply = collect(jarvisConsole, n => n.placeholderText === "Write your reply", [])[0];
            const date = collect(jarvisConsole, n => n instanceof DateField, [])[0];
            const time = collect(jarvisConsole, n => n.accessibleLabel === "Return time", [])[0];
            const focused = data.action === "reply" ? reply : date.input;
            tryCompare(focused, "activeFocus", true);
            reply.text = data.text;
            date.date = "2037-04-19";
            time.currentIndex = 2;
            const before = [reply.text, date.displayText, time.currentIndex, jarvisConsole.laterInstant()];
            const entry = composerControls().entry;
            compare(entry.text, "");
            const result = jarvisConsole.acceptDraft("Facts only: another failure");
            verify(!result.ok);
            verify(result.reason !== "", "the existing recovery receives a cause");
            wait(0); // Also catch a queued focus change from draft admission.
            compare(jarvisConsole.editingAsk, ask);
            compare(jarvisConsole.editingHome, "home");
            compare(jarvisConsole.editingAction, data.action);
            compare([reply.text, date.displayText, time.currentIndex, jarvisConsole.laterInstant()], before);
            compare(jarvisConsole.panel, "needs");
            verify(focused.activeFocus, "refusal leaves the active editor's focus alone");
            compare(entry.text, "");
            compare(sent.length, 0, "refusal sends neither a message nor an ask action");
            compare(jarvisConsole.conversation.length, 0);
        }

        function test_enter_sends_and_shift_enter_adds_a_line() {
            const sent = [];
            const shell = root.shellWith(root.values({}));
            shell.ipc.call = (name, arg) => { if (name === "say") sent.push(arg); return "ok"; };
            jarvisConsole.shell = shell;
            const entry = composerControls().entry;
            entry.text = "Typed by me";
            entry.cursorPosition = entry.length;
            entry.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return, Qt.ShiftModifier);
            compare(entry.text, "Typed by me\n");
            compare(sent.length, 0);
            keyClick(Qt.Key_Return);
            compare(sent.length, 1);
            compare(sent[0], "Typed by me\n");
            compare(entry.text, "");
            jarvisConsole.open(JSON.stringify({ text: "A reviewed\nfailure draft" }));
            entry.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Enter);
            compare(sent.length, 2);
            compare(sent[1], "A reviewed\nfailure draft");
            entry.text = "Deliberate button press";
            composerControls().send.clicked();
            compare(sent.length, 3);
            compare(sent[2], "Deliberate button press");
        }

        function test_new_conversation_uses_the_shared_keyboard_action() {
            const shell = root.shellWith(root.values({}));
            const calls = [];
            shell.ipc.call = (name, arg) => { calls.push([name, arg]); return "ok"; };
            jarvisConsole.shell = shell;
            const controls = composerControls();
            const action = collect(jarvisConsole, n => n.objectName === "newConversationAction", [])[0];
            verify(action !== undefined);
            controls.entry.text = "Unsent draft";
            action.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(JSON.stringify(calls), '[["new-conversation",""]]');
            compare(controls.entry.text, "");
            compare(jarvisConsole.problem, "");
            tryCompare(controls.entry, "activeFocus", true, 1000, "the reset returns to the message box");
            jarvisConsole.shell = root.shellWith({});
            verify(action.disabledReason !== "");
        }

        function test_now_uses_resumed_history_and_fresh_resets_keep_the_archive() {
            const values = root.values({ history: { kind: "current", epoch: 4 } });
            values.conversation = [
                { gen: 2, role: "user", text: "Earlier context", stage: "final", session: "fixture:3", at: 1000 },
                { gen: 4, role: "user", text: "First open", stage: "final", session: "fixture:4", at: 2000 },
                { gen: 6, role: "assistant", text: "Resumed answer", stage: "final", session: "fixture:4", at: 3000 }
            ];
            const all = '["fixture:4:6","fixture:4:4","fixture:3:2"]';
            jarvisConsole.shell = root.shellWith(values);
            compare(JSON.stringify(jarvisConsole.transcriptRows.map(row => row.text)), '["First open","Resumed answer"]');
            compare(JSON.stringify(jarvisConsole.allSessions.map(row => row.id)), all, "History lists separate Talk sessions, newest first");
            const reset = root.values({ history: { kind: "reset", epoch: 5, reason: "requested" } });
            reset.conversation = values.conversation;
            jarvisConsole.shell = root.shellWith(reset);
            compare(jarvisConsole.transcriptRows.length, 0, "fresh Chat contains none of the old model context");
            compare(JSON.stringify(jarvisConsole.allSessions.map(row => row.id)), all, "reset erases no history rows");
        }

        // A search keeps a conversation whose turn matches. Its Open shows
        // the whole conversation in Chat, read-only, with History closed and
        // the keys on Back to current conversation; Escape returns to the
        // live conversation's message box, and the search stays.
        function test_search_opens_the_entire_read_only_conversation() {
            const values = root.values({});
            values.conversation = ["Question", "A unique answer", "Follow-up"].map((text, index) => ({
                gen: 3, session: "fixture:1", started: 100, at: 100 + index, role: index === 1 ? "assistant" : "user", stage: "final", text
            }));
            jarvisConsole.shell = root.shellWith(values);
            jarvisConsole.panel = "history";
            const history = historyControls(jarvisConsole);
            tryCompare(history.search, "activeFocus", true);
            history.search.text = "unique";
            tryVerify(() => historyRows(jarvisConsole).length === 1, 1000, "the search keeps the matching conversation");
            const row = historyRows(jarvisConsole)[0];
            compare([row.kind, row.title, row.linkText], ["conversation", "Question", "Open"]);
            row.linkControl.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.selectedSession, "fixture:1:3");
            compare(jarvisConsole.panel, "", "Open closes History");
            const back = collect(jarvisConsole, n => n instanceof RowAction && n.text === "Back to current conversation", [])[0];
            tryCompare(back, "activeFocus", true, 1000, "the keys stay on Back as History closes");
            verify(!composerControls().entry.visible, "the message box gives way to the conversation");
            compare(collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.turn !== "", []).map(row => row.bodyText),
                ["Question", "A unique answer", "Follow-up"]);
            keyClick(Qt.Key_Escape);
            compare(jarvisConsole.selectedSession, "");
            compare(jarvisConsole.historyQuery, "unique");
            tryCompare(composerControls().entry, "activeFocus", true, 1000, "Escape returns to the message box");
        }

        // Jarvis main's answer shows in Chat as the reading view, titled
        // for it, with no panel open; Back returns to the live conversation.
        function test_waiting_and_opening_the_forwarded_answer() {
            const values = root.values({ conversation: { kind: "active", purpose: "conversation" }, forwardWait: { kind: "waiting" } });
            const shell = root.shellWith(values), stops = [];
            shell.ipc.call = (name, arg) => { if (name === "stop") stops.push(arg); return "ok"; };
            jarvisConsole.shell = shell;
            verify(jarvisConsole.working);
            const line = findChild(jarvisConsole, "mainReachLine");
            verify(line.visible && line.text === "Waiting for Jarvis main");
            const stop = collect(jarvisConsole, n => n.visible && n.label === "Stop Jarvis", [])[0];
            verify(stop.enabled);
            stop.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(stops, [""]);
            jarvisConsole.panel = "needs";
            const answer = "First line\nA <b>literal</b> answer";
            jarvisConsole.open(JSON.stringify({ forwardedAnswer: answer }));
            compare(jarvisConsole.panel, "", "the answer opens no panel");
            const back = collect(jarvisConsole, n => n instanceof RowAction && n.text === "Back to current conversation", [])[0];
            tryCompare(back, "activeFocus", true);
            verify(displayedTextItems(jarvisConsole).some(item => displayedText(item) === "Answer from Jarvis main"), "the answer's title shows");
            verify(collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.bodyText === answer, []).length === 1);
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.forwardedAnswer, "");
            tryCompare(composerControls().entry, "activeFocus", true, 1000, "Back returns to the message box");
        }

        function test_ask_recovery_survives_console_recreation_data() {
            return ["first-pending", "unknown", "retry-pending"].map(kind => ({ tag: kind, kind: kind }));
        }
        function test_ask_recovery_survives_console_recreation(data) {
            jarvisConsole.visible = false;
            const request = { action: "reply", id: "ask", requestId: "retained-reply", expectedRevision: "one",
                text: "Keep this answer in the original thread.", until: null };
            const shell = root.shellWith(root.values({}));
            shell.status.values.ownerAsks = null;
            shell.status.values.ownerAskAnswer = { kind: data.kind, home: "", request: request, result: null };
            const sent = [];
            shell.ipc.call = (name, arg) => { if (name === "owner-ask-action") sent.push(JSON.parse(arg)); return "ok"; };
            function createConsole() {
                root.recoveryConsole = recoveryConsoleComponent.createObject(root, { shell: shell });
                verify(root.recoveryConsole !== null);
                root.recoveryConsole.open("{}");
                root.recoveryConsole.panel = "needs";
                wait(0);
                return root.recoveryConsole;
            }
            const original = createConsole();
            const recovery = original.askRecoveryText;
            verify(recovery.indexOf(request.text) !== -1, "the retained reply survives: " + recovery);
            const destroyed = root.destroyedRecoveryConsoles;
            original.destroy();
            root.recoveryConsole = null;
            tryCompare(root, "destroyedRecoveryConsoles", destroyed + 1);
            const replacement = createConsole();
            compare(sent.length, 0, "opening and recreating never sends an action");
            compare(replacement.pendingAsk, data.kind === "unknown" ? "" : request.requestId);
            compare(replacement.askRecoveryText, recovery);
            verify(displayedTextItems(replacement).some(n => displayedText(n) === replacement.askRecoveryText),
                "the retained reply is visible with the optional ask page absent");
            shell.status.values = Object.assign({}, shell.status.values,
                { ownerAskAnswer: { kind: "unknown", home: "", request: request, result: null } });
            replacement.shell = null;
            replacement.shell = shell;
            wait(0);
            compare(JSON.stringify(replacement.unconfirmedRequest), JSON.stringify(request));
            const retry = collect(replacement, n => n.text === "Send again" && n.visible, [])[0];
            verify(retry !== undefined);
            compare(retry.disabledReason, "");
            retry.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(sent.length, 1);
            compare(JSON.stringify(sent[0]), JSON.stringify(request), "the deliberate retry keeps all six primitives");
            replacement.closeAskEditor();
            compare(JSON.stringify(replacement.unconfirmedRequest), JSON.stringify(request), "Cancel cannot clear canonical recovery");
            shell.settings.home = "another-home";
            replacement.shell = null;
            replacement.shell = shell;
            compare(replacement.unconfirmedRequest, null, "old Home recovery is not offered in another Home");
            compare(sent.length, 1);
        }

        function test_canonical_ask_reorder_retains_focus_and_current_payload() {
            const actions = { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } };
            const row = id => ({ id: id, revision: "one", kind: "jarvis-ask", what: "Choose " + id,
                askedBy: { id: "jarvis", name: "Jarvis" }, askedAt: new Date().toISOString(),
                link: { label: "Original thread", url: "https://example.invalid/thread" }, state: "open", snoozedUntil: null, actions: actions });
            const first = row("first"), second = row("second");
            function publication(rows) {
                const values = root.values({});
                values.ownerAsks = { kind: "ready", homeId: "home", revision: "two", active: rows, snoozed: [], activeCount: 2, snoozedCount: 0 };
                return root.shellWith(values);
            }
            jarvisConsole.shell = publication([first, second]);
            jarvisConsole.panel = "needs";
            wait(0);
            const original = askRow(jarvisConsole, "first");
            const button = original.actionAt(0);
            button.forceActiveFocus(Qt.TabFocusReason);
            verify(button.activeFocus);
            const changed = Object.assign({}, first, { what: "Choose the updated voice", actions: Object.assign({}, actions,
                { reply: { allowed: false, reason: "Jarvis is checking this ask." } }) });
            jarvisConsole.shell = publication([second, changed]);
            wait(0);
            const updated = askRow(jarvisConsole, "first");
            compare(updated, original, "the canonical ask id keeps its row across reorder");
            compare(askText(askCard(jarvisConsole, "first")).plain, changed.what, "the kept row draws the current question");
            compare(updated.actionAt(0), button);
            verify(button.activeFocus);
            compare(button.disabledReason, changed.actions.reply.reason);
        }

        // An ask never posted on a tracker has no link: its active or
        // snoozed card keeps its sender, words, state and actions and shows
        // no link control, and a linked card still opens its link.
        function test_ask_without_link_shows_no_link_control() {
            const actions = { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } };
            const row = (id, link, state, until) => ({ id: id, revision: "one", kind: "jarvis-ask", what: "Choose " + id,
                askedBy: { id: "jarvis", name: "Jarvis" }, askedAt: new Date().toISOString(),
                link: link, state: state, snoozedUntil: until, actions: actions });
            const link = { label: "Original thread", url: "https://example.invalid/thread" };
            const later = new Date(Date.now() + 3600000).toISOString();
            const values = root.values({});
            values.ownerAsks = { kind: "ready", homeId: "home", revision: "one",
                active: [row("linked", link, "open", null), row("unposted", null, "open", null)],
                snoozed: [row("resting", null, "snoozed", later)], activeCount: 2, snoozedCount: 1 };
            const opened = [];
            const shell = root.shellWith(values);
            shell.run = { detached: argv => { opened.push(argv); return "ok"; } };
            jarvisConsole.shell = shell;
            jarvisConsole.snoozedExpanded = true;
            jarvisConsole.panel = "needs";
            wait(0);
            const card = what => askRow(jarvisConsole, what.slice("Choose ".length));
            const links = message => collect(message, n => n instanceof IconButton && n.visible && n.iconName === "external-link", []);
            const linked = card("Choose linked");
            for (const [what, state] of [["Choose unposted", linked.stateText], ["Choose resting", "Snoozed"]]) {
                const message = card(what);
                verify(message !== undefined && message.visible, what);
                compare(links(message).length, 0, what + " shows no link control");
                compare(message.sender, linked.sender);
                compare(message.stateText, state);
                compare(JSON.stringify(message.actions), JSON.stringify(linked.actions));
            }
            const buttons = links(linked);
            compare(buttons.map(n => n.label), ["Open Original thread"]);
            verify(renderedFrame(buttons[0]));
            mouseClick(buttons[0]);
            compare(opened, [["gio", "open", link.url]]);
            jarvisConsole.snoozedExpanded = false;
        }

        function test_short_linked_question_reaches_source_without_expanding() {
            const row = ask("short", "Choose the cover");
            const opened = showAsks(jarvisConsole, [row]);
            const card = askCard(jarvisConsole, row.id);
            const message = askRow(jarvisConsole, row.id);
            const question = askText(message);
            compare(message.stateText, "");
            compare(question.plain, row.what);
            compare(question.links.length, 0, "a short question offers no More..");
            tryVerify(() => message.actionAt(1) != null);
            compare([0, 1].map(index => message.actionAt(index).label), ["Reply", "Snooze"], "a decision offers no Mark done");
            const source = sourceOf(card);
            verify(source !== undefined);
            compare(source.label, "Open Slack thread");
            const refresh = collect(jarvisConsole, n => n instanceof IconButton && n.visible && n.label === "Refresh", [])[0];
            verify(refresh !== undefined);
            refresh.forceActiveFocus(Qt.TabFocusReason);
            for (const index of [0, 1]) {
                keyClick(Qt.Key_Tab);
                verify(message.actionAt(index).activeFocus, "Tab reaches " + message.actions[index].label + " in order");
            }
            keyClick(Qt.Key_Tab);
            verify(source.activeFocus, "the source follows the actions");
            keyClick(Qt.Key_Return);
            compare(opened, [["gio", "open", row.link.url]]);
            verify(!card.open, "opening the source leaves the question collapsed");
        }

        function test_approval_instruction_stays_visible_after_snoozing() {
            const words = "Choose the sample cover for the library display, confirm that the updated illustration is ready for tomorrow morning, and check that the new caption fits beside the picture.";
            const context = "**Context:** The sample uses synthetic data.";
            const what = "**[DEMO-42](https://example.invalid/issues/synthetic-preview)**: " + words + "\n\n" + context;
            const preview = "DEMO-42: " + words;
            const ask = { id: "approval", revision: "one", kind: "fleet-approval", what: what,
                askedBy: { id: "fleet", name: "Fleet" }, askedAt: new Date().toISOString(),
                link: { label: "Slack thread", url: "https://slack.example.invalid/archives/C0000000000/p1700000000000000" },
                threadRef: "thread:approval", state: "open", snoozedUntil: null, statusText: "Approve this request in its Slack thread.",
                actions: { reply: { allowed: true, reason: "" }, done: { allowed: false, reason: "Approve in Slack." }, later: { allowed: true, reason: "" } } };
            const snoozed = Object.assign({}, ask, { revision: "two", state: "snoozed", snoozedUntil: new Date(Date.now() + 3600000).toISOString() });
            const opened = [];
            for (const row of [ask, snoozed]) {
                const resting = row === snoozed;
                const values = root.values({});
                values.ownerAsks = { kind: "ready", homeId: "home", revision: row.revision,
                    active: resting ? [] : [row], snoozed: resting ? [row] : [], activeCount: resting ? 0 : 1, snoozedCount: resting ? 1 : 0,
                    activeCursor: null, activeNextCursor: null, snoozedCursor: null, snoozedNextCursor: null };
                const shell = root.shellWith(values);
                shell.run = { detached: argv => { opened.push(argv); return "ok"; } };
                jarvisConsole.shell = shell;
                jarvisConsole.panel = "needs";
                wait(0);
                if (resting) {
                    const toggle = findChild(jarvisConsole, "showSnoozed");
                    verify(toggle !== null && toggle.visible);
                    toggle.forceActiveFocus(Qt.TabFocusReason);
                    keyClick(Qt.Key_Return);
                    verify(jarvisConsole.snoozedExpanded);
                }
                const card = () => askRow(jarvisConsole, row.id);
                tryVerify(() => card() !== undefined);
                const message = card();
                const source = sourceOf(message);
                verify(source !== undefined);
                compare(source.label, "Open Slack thread");
                // Closed, the row reads the question's first line whole,
                // with no mark and no address, and a More.. link a no-break
                // space after it.
                const question = askText(message);
                compare(question.plain, preview + "\u00a0More..");
                compare(question.links.map(item => item.words), ["DEMO-42", "More.."]);
                clickWords(question, "DEMO-42");
                verify(opened.length === 1 && opened.pop().includes("https://example.invalid/issues/synthetic-preview"), "the summary's link opens");
                question.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_End);
                keyClick(Qt.Key_Return);
                compare(question.plain, "DEMO-42: " + words + "\u2029Context: The sample uses synthetic data.", "More.. shows the whole question");
                const less = collect(message, n => n instanceof RowAction && n.text === "Show less" && n.visible, [])[0];
                verify(less !== undefined);
                tryCompare(less, "activeFocus", true, 1000, "the focus moves from the More.. link that went");
                keyClick(Qt.Key_Tab);
                verify(message.actionAt(0).activeFocus, "the actions follow Show less");
                for (let index = 1; index <= message.actions.length; index++) keyClick(Qt.Key_Tab);
                verify(source.activeFocus, "the source ends the actions' line");
                keyClick(Qt.Key_Return);
                compare(opened.pop(), ["gio", "open", ask.link.url]);
                for (let index = 0; index <= message.actions.length; index++) keyClick(Qt.Key_Backtab);
                verify(less.activeFocus);
                keyClick(Qt.Key_Return);
                compare(question.plain, preview + "\u00a0More..");
                tryCompare(question, "activeFocus", true, 1000, "Show less returns the focus to the question");
                // On More.., not on the summary's first link: Return opens
                // the card again and no browser.
                keyClick(Qt.Key_Return);
                compare(opened.length, 0, "Return after Show less opens no link");
                compare(question.plain, "DEMO-42: " + words + "\u2029Context: The sample uses synthetic data.", "Return after Show less opens the card");
                tryCompare(less, "activeFocus", true, 1000);
                keyClick(Qt.Key_Return);
                tryCompare(question, "activeFocus", true, 1000);
                compare(message.stateText, resting ? "Snoozed" : "", "a badge names a state, never a kind");
                verify(displayedTextItems(message).some(item => displayedText(item) === ask.statusText), "the approval instruction is displayed");
                tryVerify(() => message.actionAt(0) != null);
                const reply = message.actionAt(0);
                verify(reply.visible && reply.label === "Reply");
                reply.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
                compare(jarvisConsole.editingAsk, row);
                compare(jarvisConsole.editingAction, "reply");
                jarvisConsole.closeAskEditor();
                wait(0);
            }
        }

        // An ask hours old reads its wait, not a clock time. Opened, it
        // draws the whole question once, from Markdown in which no image or
        // HTML tag can start, so drawing it loads nothing; an image reads
        // as its alt text.
        function test_an_open_ask_reads_its_wait_and_draws_its_question_without_images() {
            const what = "Choose the cover\n\n**Context:** the old one\n\n![the old cover](https://example.invalid/cover.png)\n\n"
                + "<img src=\"file:///etc/hostname\">\n\n![the new cover][new]\n\n[new]: https://example.invalid/new.png";
            const cover = Object.assign(ask("cover", what), { link: null, askedAt: new Date(Time.now.getTime() - (2 * 60 + 5) * 60000).toISOString() });
            showAsks(jarvisConsole, [cover]);
            const message = askRow(jarvisConsole, "cover");
            verify(message !== undefined && message.visible, "the ask draws its card");
            compare(message.timeText, "2h ago");
            const question = askText(message);
            compare(question.plain, "Choose the cover\u00a0More..");
            clickWords(question, "More..");
            tryCompare(question, "plain", "Choose the cover\u2029Context: the old one\u2029the old cover\u2029<\u2060img src=\"file:///etc/hostname\">\u2029the new cover");
            compare(displayedTextItems(message).filter(item => item.question !== undefined).length, 1, "the open ask draws its question once");
            verify(question.markdown && collect(question, n => n instanceof TextEdit && n.visible, []).length === 1, "Qt's reading of the Markdown draws the question");
            const fed = question.inertMarkdown(question.text);
            verify(!/!\[/.test(fed), "no image can start: " + fed);
            verify(!/<[A-Za-z\/!?]/.test(fed), "no HTML tag can start: " + fed);
        }

        // A question reads as Qt reads its Markdown, with no mark and no
        // address: its characters are the document's, blocks apart at
        // U+2029, a soft line break a space, and a list item's bullet or
        // number drawn beside it, not among them. A link opens only an
        // http or https address, each where it stands.
        function test_a_question_reads_as_text_with_its_web_links_data() {
            const plan = "https://example.invalid/plan", issue = "https://linear.example.invalid/VGS-7";
            return [
                { tag: "emphasis-and-link", what: "**[VGS-7](" + issue + ")**: Choose *A* or `B`.", shown: "VGS-7: Choose A or B.", links: [["VGS-7", issue]] },
                { tag: "blocks", what: "Choose one\nof these\n\n- **A**: keep it\n- **B**: follow [the plan](" + plan + ")\n  - in full\n\n3. three\n4. four\n\nAnswer in Slack.",
                    shown: "Choose one of these\u2029A: keep it\u2029B: follow the plan\u2029in full\u2029three\u2029four\u2029Answer in Slack.", links: [["the plan", plan]] },
                { tag: "other-schemes", what: "[Settings](page:vgs.jarvis/Settings) [passwd](file:///etc/passwd) [run](javascript:alert(1)) [mail](mailto:a@example.invalid)",
                    shown: "Settings passwd run mail", links: [] },
                { tag: "escaped-page-reference", what: "\\[Settings\\](page:vgs.jarvis/Settings)", shown: "[Settings](page:vgs.jarvis/Settings)", links: [] },
                { tag: "repeated-link", what: "[VGS-7](" + issue + ") blocks [VGS-7](" + issue + ")", shown: "VGS-7 blocks VGS-7", links: [["VGS-7", issue], ["VGS-7", issue]] },
                { tag: "two-addresses", what: "[the plan](" + plan + ") or [the plan](" + issue + ")", shown: "the plan or the plan", links: [["the plan", plan], ["the plan", issue]] },
                { tag: "words-also-unlinked", what: "Read [the plan](" + plan + "), then the plan again", shown: "Read the plan, then the plan again", links: [["the plan", plan]] }
            ];
        }
        function test_a_question_reads_as_text_with_its_web_links(data) {
            showAsks(jarvisConsole, [ask("question", data.what)]);
            askRow(jarvisConsole, "question").actionAt(0).clicked();
            const dialog = shownDialog(jarvisConsole);
            verify(dialog !== undefined, "Reply shows its dialog");
            const question = askText(dialog);
            tryCompare(question, "plain", data.shown);
            compare(JSON.stringify(question.links.map(item => [item.words, item.url])), JSON.stringify(data.links), "the drawn links are the web links where they stand");
            for (const item of question.links) compare(question.plain.slice(item.start, item.end), item.words, "a link's span holds its words");
        }

        // A question's link opens its address in the browser from the row
        // as it opens, the open row and both dialogs, by pointer and keys.
        function test_a_question_link_opens_from_each_place_data() {
            return ["closed", "open", "reply", "later"].map(place => ({ tag: place, place: place }));
        }
        function test_a_question_link_opens_from_each_place(data) {
            const issue = "https://linear.example.invalid/VGS-7", plan = "https://example.invalid/plan";
            const opened = showAsks(jarvisConsole, [ask("linked", "[VGS-7](" + issue + "): Choose A or B\n\nSee [the plan](" + plan + ").")]);
            const row = askRow(jarvisConsole, "linked");
            let holder = row;
            if (data.place === "open") clickWords(askText(row), "More..");
            if (data.place === "reply" || data.place === "later") {
                askAction(row, data.place).clicked();
                holder = shownDialog(jarvisConsole);
                verify(holder !== undefined, "the action shows its dialog");
            }
            const question = askText(holder);
            const words = data.place === "closed" ? "VGS-7" : "the plan";
            tryVerify(() => question.links.some(item => item.words === words), 1000, words + " is a link");
            clickWords(question, words);
            compare(JSON.stringify(opened), JSON.stringify([["gio", "open", data.place === "closed" ? issue : plan]]), "the pointer opens the address");
            if (data.place === "reply" || data.place === "later") {
                // The dialog's own cycle: from its first stop Backtab
                // reaches the question's links.
                const field = data.place === "reply" ? collect(holder, n => n.placeholderText === "Write your reply", [])[0]
                    : collect(holder, n => n instanceof DateField, [])[0].input;
                field.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Backtab);
                verify(question.activeFocus, "Backtab from the first control reaches the question's links");
            } else {
                question.forceActiveFocus(Qt.TabFocusReason);
            }
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Return);
            compare(opened.length, 2, "Return opens the selected link");
            compare(JSON.stringify(opened[1]), JSON.stringify(["gio", "open", issue]));
        }

        // Each dialog keeps a long question inside the console at its
        // default size and at a small one: the question scrolls in its own
        // area, the dialog stays inside the window, and the field and
        // the buttons lie in view while the keys reach them. The keys keep
        // the question's selected link in view, its first and its last,
        // so Return opens a link that shows.
        function test_ask_dialogs_hold_a_long_question_data() {
            return [
                { tag: "reply-default", action: "reply", width: 760, height: 900 },
                { tag: "later-default", action: "later", width: 760, height: 900 },
                { tag: "reply-small", action: "reply", width: 480, height: 420 },
                { tag: "later-small", action: "later", width: 480, height: 420 }
            ];
        }
        function test_ask_dialogs_hold_a_long_question(data) {
            const paragraph = "Choose whether the shell keeps the current layout for the Needs you tab or moves the actions under the question, and say what to change in either.";
            const issue = "https://linear.example.invalid/VGS-7", plan = "https://example.invalid/plan";
            const what = "**[VGS-7](" + issue + ")**: " + paragraph + "\n\n" + Array(12).fill(paragraph).join("\n\n") + " See [the plan](" + plan + ").";
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: data.width, height: data.height });
            const sized = root.recoveryConsole;
            const opened = showAsks(sized, [ask("long", what)]);
            askAction(askRow(sized, "long"), data.action).clicked();
            const dialog = shownDialog(sized);
            verify(dialog !== undefined, "the action shows its dialog");
            tryVerify(() => dialog.height > 0);
            const box = dialog.mapToItem(sized, 0, 0);
            verify(box.y >= 0 && box.y + dialog.height <= sized.height, "the dialog stays inside the console: " + box.y + "+" + dialog.height);
            const question = askText(dialog);
            let area = question.parent;
            while (area.fadeExtent === undefined) area = area.parent;
            verify(area.overflowing, "the long question scrolls in its own area");
            verify(area.height < question.height);
            const shown = item => {
                let view = item.parent;
                while (view !== null && (view.fadeExtent === undefined || view === area)) view = view.parent;
                const at = item.mapToItem(view, 0, 0);
                return at.y >= 0 && at.y + item.height <= view.height;
            };
            const controls = data.action === "reply"
                ? [collect(dialog, n => n.placeholderText === "Write your reply", [])[0]]
                : [collect(dialog, n => n instanceof DateField, [])[0].input, collect(dialog, n => n.accessibleLabel === "Return time", [])[0]];
            const buttons = collect(dialog, n => n instanceof Button && (n.text === "Send reply" || n.text === "Snooze" || n.text === "Cancel"), []);
            compare(buttons.length, 2);
            tryVerify(() => controls[0].activeFocus, 1000, "the dialog's first control takes the focus");
            for (const item of controls.concat(buttons)) {
                if (!item.activeFocus) keyClick(Qt.Key_Tab);
                verify(item.activeFocus, "Tab reaches " + (item.text || item.placeholderText || item.accessibleLabel || "the date"));
                tryVerify(() => shown(item), 1000, "it lies in view");
                if (data.height === 900) verify(controls.concat(buttons).every(shown), "at the default size the field and the buttons show together");
            }
            // The selected link's middle lies in every view around it, the
            // question's own and the dialog body's: a view shorter than the
            // link and the reveal's margins shows that much of it.
            const linkShown = () => {
                const box = question.linkBox;
                for (let view = question.parent; view !== null; view = view.parent) {
                    if (view.fadeExtent === undefined) continue;
                    const middle = question.mapToItem(view, 0, box.y + box.height / 2).y;
                    if (middle < 0 || middle > view.height) return false;
                }
                return true;
            };
            question.forceActiveFocus(Qt.TabFocusReason);
            for (const step of [{ key: Qt.Key_End, url: plan }, { key: Qt.Key_Home, url: issue }]) {
                keyClick(step.key);
                tryVerify(linkShown, 1000, "the selected link lies in view");
                keyClick(Qt.Key_Return);
                compare(JSON.stringify(opened[opened.length - 1]), JSON.stringify(["gio", "open", step.url]), "Return opens the link that shows");
            }
            compare(opened.length, 2);
        }

        // A reply Jarvis refused keeps its notice while a link of the
        // question opens or fails to: each operation clears its own.
        function test_a_refused_reply_keeps_its_notice_while_a_link_opens() {
            const plan = "https://example.invalid/plan";
            let launch = "ok";
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: 760, height: 900 });
            const sized = root.recoveryConsole;
            const opened = showAsks(sized, [ask("linked", "See [the plan](" + plan + ").")], shell => {
                shell.ipc.call = (name, arg) => name === "owner-ask-action" ? "unavailable" : "ok";
                const record = shell.run.detached;
                shell.run.detached = argv => { record(argv); return launch; };
            });
            askRow(sized, "linked").actionAt(0).clicked();
            const dialog = shownDialog(sized);
            verify(dialog !== undefined, "Reply shows its dialog");
            collect(dialog, n => n.placeholderText === "Write your reply", [])[0].text = "Keep the plan.";
            sized.submitAskEditor();
            const refused = sized.askProblem;
            verify(refused !== "", "the refused reply leaves its notice");
            const question = askText(dialog);
            tryVerify(() => question.links.some(item => item.words === "the plan"), 1000, "the plan is a link");
            launch = "failed";
            clickWords(question, "the plan");
            compare(opened.length, 1);
            verify(sized.askLinkProblem !== "", "the failed launch leaves its own notice");
            compare(sized.askProblem, refused, "the failed launch leaves the reply's notice");
            launch = "ok";
            clickWords(question, "the plan");
            compare(opened.length, 2);
            compare(sized.askLinkProblem, "", "the launch that opens clears its own notice");
            compare(sized.askProblem, refused, "and leaves the reply's");
            verify(displayedTextItems(dialog).some(item => displayedText(item).indexOf(refused) !== -1), "the dialog still shows the reply's notice");
        }

        function test_a_refused_reply_keeps_its_notice_across_ask_pages() {
            const first = ask("first", "Choose the voice for the briefing.");
            const second = ask("second", "Choose the time for the briefing.");
            const previous = { kind: "answered", home: "",
                request: { action: "done", id: "earlier-ask", requestId: "earlier-done", expectedRevision: "one", text: "", until: null },
                result: { v: 1, requestId: "earlier-done", kind: "accepted", state: "checking", cause: "" } };
            let shell, sent, pageRequest;
            let refusePage = false;
            showAsks(jarvisConsole, [first], fixture => {
                shell = fixture;
                shell.status.values.ownerAsks.activeCount = 2;
                shell.status.values.ownerAsks.activeNextCursor = "second-page";
                shell.status.values.ownerAskAnswer = previous;
                shell.ipc.call = (name, arg) => {
                    if (name === "owner-ask-action") {
                        sent = JSON.parse(arg);
                        return "refused: jarvis=not-ready";
                    }
                    if (name === "owner-asks-page") {
                        pageRequest = JSON.parse(arg);
                        return refusePage ? "refused: jarvis=not-ready" : "ok";
                    }
                    return "ok";
                };
            });
            const firstPage = shell.status.values.ownerAsks;
            const secondPage = Object.assign({}, firstPage, { active: [second], activeCursor: "second-page", activeNextCursor: null });

            askRow(jarvisConsole, first.id).actionAt(0).clicked();
            const dialog = shownDialog(jarvisConsole);
            verify(dialog !== undefined, "Reply opens the editor");
            const draft = "Use the current voice.";
            collect(dialog, n => n.placeholderText === "Write your reply", [])[0].text = draft;
            collect(dialog, n => n instanceof Button && n.text === "Send reply", [])[0].clicked();
            verify(sent !== undefined, "Send reply reaches the refusing service");
            compare([sent.action, sent.id, sent.text], ["reply", first.id, draft]);
            verify(renderedFrame(dialog), "the reply editor draws the refusal");
            const refused = displayedTextItems(dialog).map(item => displayedText(item)).find(line => line.includes("could not be sent"));
            verify(refused !== undefined, "the editor shows that the reply was not sent");

            collect(dialog, n => n instanceof Button && n.text === "Cancel", [])[0].clicked();
            verify(shownDialog(jarvisConsole) === undefined, "Cancel closes the reply editor");
            const visibleNotice = () => collect(jarvisConsole, n => n instanceof Callout && n.tone === "danger" && n.visible, [])
                .map(notice => displayedTextItems(notice).map(item => displayedText(item)).join(" ")).join(" ");
            verify(renderedFrame(jarvisConsole), "Needs you draws after the editor closes");
            compare(visibleNotice(), refused, "Needs you shows the refused reply");

            for (const step of [
                { button: "Next asks", cursor: "second-page", landing: secondPage },
                { button: "Back to first", cursor: null, landing: firstPage },
                { button: "Next asks", cursor: "second-page", landing: null },
                { button: "Next asks", cursor: "second-page", landing: secondPage }
            ]) {
                refusePage = step.landing === null;
                pageRequest = null;
                const control = collect(jarvisConsole, n => n instanceof RowAction && n.text === step.button && n.visible, [])[0];
                verify(control !== undefined, step.button + " is visible");
                control.clicked();
                compare(pageRequest, { view: "active", cursor: step.cursor, expectedRevision: firstPage.revision });
                if (step.landing !== null) {
                    const values = Object.assign({}, shell.status.values,
                        { ownerAsks: step.landing, ownerAskAnswer: JSON.parse(JSON.stringify(previous)) });
                    jarvisConsole.shell = Object.assign({}, shell, { status: { values: values } });
                }
                verify(renderedFrame(jarvisConsole), "Needs you draws after " + step.button);
                verify(askCard(jarvisConsole, (step.landing || firstPage).active[0].id) !== undefined, "the expected ask page is visible");
                const notice = visibleNotice();
                verify(notice.includes(refused), "the reply refusal stays visible after " + step.button);
                compare(notice.includes("This page changed"), refusePage, "the page refusal shows until a page change succeeds");
            }
        }

        // Recovery names the ask its Retry acts on, for each
        // action, while the ask is on the page.
        function test_ask_recovery_names_its_ask_data() {
            return ["reply", "done", "later"].map(action => ({ tag: action, action: action }));
        }
        function test_ask_recovery_names_its_ask(data) {
            const values = root.values({});
            const ask = { id: "voice", revision: "one", kind: "jarvis-ask", what: "Choose the voice for tomorrow's briefing",
                askedBy: { id: "jarvis", name: "Jarvis" }, askedAt: new Date().toISOString(),
                link: { label: "Original thread", url: "https://example.invalid/thread" }, state: "open", snoozedUntil: null,
                actions: { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } } };
            values.ownerAsks = { kind: "ready", homeId: "home", revision: "one", active: [ask], snoozed: [], activeCount: 1, snoozedCount: 0 };
            values.ownerAskAnswer = { kind: "unknown", home: "", result: null,
                request: { action: data.action, id: ask.id, requestId: "r", expectedRevision: "one",
                    text: data.action === "reply" ? "Keep the current voice." : "", until: data.action === "later" ? new Date(2026, 9, 1, 9).toISOString() : null } };
            jarvisConsole.shell = root.shellWith(values);
            verify(jarvisConsole.askRecoveryText.indexOf(ask.what) !== -1, jarvisConsole.askRecoveryText);
        }

        // Gate and engine changes arrive while the same Console stays open.
        // A voice that takes speech only locks the message box, which keeps
        // the keys, and takes Send away, whose keys go to the box.
        function test_composer_transition_data() {
            const typed = { engine: { kind: "chained" } };
            const speech = { engine: { kind: "duplex" } };
            const rows = [
                { tag: "ready-duplex", from: Object.assign({}, speech, { gate: { kind: "down", reason: "unconfigured" } }), to: speech, focus: "entry", expected: "entry" },
                { tag: "unready-duplex", from: speech, to: Object.assign({}, speech, { gate: { kind: "down", reason: "unconfigured" } }), focus: "entry", expected: "entry" },
                { tag: "dictation", from: typed, to: { engine: { kind: "dictation" } }, focus: "entry", expected: "entry" }
            ];
            for (const focus of ["entry", "send"])
                rows.push({ tag: "local-to-cloud-" + focus, from: typed, to: speech, focus: focus, expected: "entry" });
            for (const focus of ["entry", "speechHint"])
                rows.push({ tag: "cloud-to-local-" + focus, from: speech, to: typed, focus: focus, expected: "entry" });
            for (const focus of ["outside", "header", "asks", "history"])
                for (const fromSpeech of [false, true])
                    rows.push({ tag: "keep-" + focus + "-" + fromSpeech, from: fromSpeech ? speech : typed,
                        to: fromSpeech ? typed : speech, focus: focus, expected: focus });
            rows.push({ tag: "daemon-arrives", from: null, to: speech, focus: "entry", expected: "entry" });
            rows.push({ tag: "daemon-leaves", from: speech, to: null, focus: "entry", expected: "entry" });
            return rows;
        }

        function setRegions(regions) {
            const shell = root.shellWith(regions === null ? {} : root.values(regions));
            // With no Talk key the speech hint itself is a focusable link.
            shell.shortcut.keys.talk = "";
            jarvisConsole.shell = shell;
        }

        function test_composer_transition(data) {
            setRegions(data.from);
            let controls = composerControls();
            let focused;
            if (data.focus === "outside") focused = outside;
            else if (data.focus === "header") focused = header("historyAction");
            else if (data.focus === "asks" || data.focus === "history") {
                jarvisConsole.panel = data.focus === "asks" ? "needs" : "history";
                tryVerify(() => data.focus === "history" || jarvisConsole.asksBody !== null, 1000, "Needs you builds its list");
                focused = data.focus === "history" ? historyControls(jarvisConsole).search : jarvisConsole.asksBody;
            } else focused = controls[data.focus];
            verify(focused !== undefined, "find source " + data.focus);
            focused.forceActiveFocus(Qt.TabFocusReason);
            verify(focused.activeFocus, "source owns focus");
            setRegions(data.to);
            controls = composerControls();
            const expected = data.expected === data.focus ? focused : controls[data.expected];
            tryCompare(expected, "activeFocus", true);
            verify(expected.visible, "focus target is visible");
            compare(jarvisConsole.speechOnly, data.to !== null && data.to.engine.kind === "duplex");
            if (expected !== focused) {
                verify(!focused.activeFocus, "replaced control releases focus");
                compare(expected.focusReason, Qt.TabFocusReason, "replacement keeps the keyboard reason");
            }
        }

        function test_composer_and_more_follow_the_call_data() {
            const call = regions => Object.assign({ conversation: { kind: "active", purpose: "conversation" } }, regions);
            return [
                { tag: "closed", regions: {}, stop: false, close: false },
                { tag: "opening", regions: call({ capture: { kind: "opening" } }), stop: false, close: true },
                { tag: "listening", regions: call({ capture: { kind: "open" } }), stop: false, close: true },
                { tag: "thinking", regions: call({ turn: { kind: "thinking" } }), stop: true, close: true },
                { tag: "speaking", regions: call({ playback: { kind: "playing" } }), stop: true, close: true },
                { tag: "working on a cancellable tool", regions: call({ action: { kind: "running", cancellation: { kind: "available" } } }), stop: true, close: true },
                { tag: "holding a request", regions: call({ approval: { kind: "held" } }), stop: true, close: true },
                { tag: "faulted", regions: { fault: { kind: "error", reason: "brain=stream-error", category: "other" } }, stop: false, close: true },
                { tag: "muted", regions: call({ voiceMute: { kind: "on" } }), stop: false, close: true },
                { tag: "closing", regions: { capture: { kind: "closing" } }, stop: false, close: false }
            ];
        }
        function test_composer_and_more_follow_the_call(data) {
            const shell = root.shellWith(root.values(data.regions)), calls = [];
            shell.ipc.call = (name, arg) => { calls.push(name); return "ok"; };
            jarvisConsole.shell = shell;
            const controls = composerControls();
            compare(controls.send.visible, !data.stop);
            compare(controls.stop.visible, data.stop);
            if (data.stop) mouseClick(controls.stop);
            const more = findChild(jarvisConsole, "moreButton");
            mouseClick(more);
            const menu = collect(more, item => item instanceof Menu, [])[0];
            tryCompare(menu, "opened", true);
            const entries = menu.items().filter(item => item.visible);
            verify(!entries.some(item => item.text.indexOf("Stop") === 0));
            const close = entries.find(item => item.text === "Close Jarvis");
            compare(close !== undefined, data.close);
            if (data.close) close.triggered(); else menu.close();
            tryCompare(menu, "opened", false);
            // A unit popup is a plain window. Reacquire the fixture window
            // after the popup closes, as the history-filter test does.
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            compare(calls.filter(name => name === "stop" || name === "close"),
                (data.stop ? ["stop"] : []).concat(data.close ? ["close"] : []));
        }

        function test_system_mute_keeps_the_typed_composer_available() {
            const values = root.values({ engine: { kind: "chained" } });
            values.microphoneMute = { kind: "ready", muted: true };
            jarvisConsole.shell = root.shellWith(values);
            compare(jarvisConsole.refusal, null);
            compare(jarvisConsole.speechOnly, false);
            const controls = composerControls();
            verify(controls.entry.visible);
            controls.entry.text = "Fixture message";
            compare(controls.send.disabledReason, "", "system microphone mute cannot refuse typed input");
        }

        // Under a voice that takes speech only, the locked message box's
        // reason measures from the box's frame, which fills the window's
        // width under the speech-only notice, and so opens inside the box,
        // beside its text and clear of the model and effort choices, never
        // on the notice above the box.
        function test_the_locked_message_box_reason_opens_inside_the_box() {
            compare(UnitTheme.override({ tooltip: { delay: 50 } }), "ok");
            const values = root.values({ engine: { kind: "duplex" } });
            values.models = [{ label: "Opus", value: "opus" }];
            values.modelShown = "opus";
            values.efforts = [{ label: "High", value: "high" }];
            jarvisConsole.shell = root.shellWith(values);
            compare(jarvisConsole.speechOnly, true);
            const entry = composerControls().entry;
            const frame = entry.lock.frame;
            verify(frame !== null && frame !== undefined, "the message box's frame is its reason's frame");
            const all = collect(jarvisConsole, n => n.visible, []);
            const notice = all.find(n => n.plate === true && n.text === jarvisConsole.speechOnlyText);
            verify(notice !== undefined, "the speech-only notice shows");
            const choices = all.filter(n => n.objectName === "modelSelect" || n.objectName === "effortSelect");
            compare(choices.length, 2);
            const box = item => {
                const at = item.mapToItem(root, 0, 0);
                return Qt.rect(at.x, at.y, item.width, item.height);
            };
            const overlap = (a, b) => Math.max(0, Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x)) * Math.max(0, Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y));
            // tryVerify builds its message before it waits; this reads the
            // state when the wait gives up.
            const waitFor = (holds, timeout) => {
                for (let left = timeout; left > 0 && !holds(); left -= 50) wait(50);
                return holds();
            };
            // The notice and the choices show in this turn; the console
            // places them, and so the box, in later polish passes and as
            // the notice's padding settles, and until then the box can
            // read below the window. Hover only once the box rests inside
            // the window.
            let rest = null;
            const rests = () => {
                const now = box(entry);
                const still = rest !== null && now.x === rest.x && now.y === rest.y;
                rest = now;
                return still && now.y >= 0 && now.y + now.height <= root.height;
            };
            verify(waitFor(rests, 2000), "the message box rests inside the window: " + JSON.stringify({ box: box(entry), window: [root.width, root.height] }));
            mouseMove(entry, entry.width / 2, entry.height / 2);
            const tip = collect(entry, n => n.objectName === "disabledReasonTip", [])[0];
            verify(tip !== undefined, "the locked box holds its reason");
            // The scroll area the box's text lies in, which the reason's
            // anchor tracker reads the text's view from.
            let scroll = entry.parent;
            while (scroll !== null && scroll.contentY === undefined) scroll = scroll.parent;
            verify(scroll !== null, "the box's text lies in a scroll area");
            // The items under the pointer, bottom to top in paint order,
            // as the window's hit test walks them: a clipping item hides
            // what lies outside it.
            const pointer = entry.mapToItem(null, entry.width / 2, entry.height / 2);
            const under = (item, out) => {
                if (!item.visible) return out;
                const at = item.mapFromItem(null, pointer.x, pointer.y);
                const inside = at.x >= 0 && at.y >= 0 && at.x < item.width && at.y < item.height;
                if (item.clip && !inside) return out;
                if (inside) out.push(item);
                const children = Array.from(item.children).map((child, order) => ({ child, order }))
                    .sort((a, b) => a.child.z - b.child.z || a.order - b.order);
                for (const each of children) under(each.child, out);
                return out;
            };
            const state = () => {
                const hits = under(root, []);
                return JSON.stringify({
                    shown: tip.shown, resting: tip.resting, opened: tip.opened,
                    live: tip.live, hovered: tip.hover !== null && tip.hover.hovered, unpressed: tip.unpressed,
                    tracker: tip.tracker === null ? "no-popup" : tip.tracker.anchorInView() ? "in-view" : "hidden",
                    contentY: scroll.contentY, overlaysOpen: OverlayState.open,
                    pointer: [pointer.x, pointer.y], entryUnder: hits.indexOf(entry) !== -1,
                    top: hits.slice(-3).map(item => String(item))
                });
            };
            try {
                verify(waitFor(() => tip.resting, 1000), "the pointer rests on the box: " + state());
                verify(waitFor(() => tip.opened, 5000), "the reason opens: " + state());
                // Long enough for another tooltip's delay or the tracker's
                // next follow to close it.
                wait(2 * Theme.tooltip.delay);
                verify(tip.opened, "opened then closed: " + state());
                const sees = tip.scene.anchor;
                compare(Qt.rect(sees.x, sees.y, sees.width, sees.height), box(frame), "the reason measures from the frame");
                const at = entry.mapToItem(root, tip.placed.x, tip.placed.y);
                const place = Qt.rect(at.x, at.y, tip.placed.width, tip.placed.height);
                const faults = [];
                if (overlap(place, box(notice)) > 0) faults.push("covers the notice");
                if (choices.some(choice => overlap(place, box(choice)) > 0)) faults.push("covers a choice");
                if (overlap(place, box(entry)) > 0) faults.push("covers the text");
                const f = box(frame);
                if (place.x < f.x || place.y < f.y || place.x + place.width > f.x + f.width || place.y + place.height > f.y + f.height) faults.push("leaves the box");
                compare(faults, [], "the reason's place " + JSON.stringify(place));
            } finally {
                tip.shown = false;
                tryCompare(tip, "opened", false);
                mouseMove(root, root.width - 1, root.height - 1);
            }
        }

        function test_cloud_voice_keeps_its_own_guidance_data() {
            return [{ tag: "toggle", hold: false }, { tag: "hold", hold: true }];
        }
        function test_cloud_voice_keeps_its_own_guidance(data) {
            const values = root.values({ engine: { kind: "duplex" } });
            values.voiceRoute = { tone: "ok", text: "Fixture cloud voice" };
            const shell = root.shellWith(values);
            shell.settings.holdToTalk = data.hold;
            jarvisConsole.shell = shell;
            const controls = composerControls();
            verify(controls.speechHint.visible);
            verify(controls.speechHint.text.indexOf("Fixture cloud voice") !== -1, "Console retains its voice reading");
            verify(controls.speechHint.text.indexOf(jarvisConsole.talkLine) !== -1, "Console retains the current Talk guidance");
            verify(jarvisConsole.talkLine.indexOf("Super+J") !== -1);
        }

        // Tab walks History, Needs you, New conversation, More and Settings,
        // then Chat: the speech-only notice's link while it shows, the
        // message box, locked or not, then Send or Stop, and on to History;
        // while Chat reads an earlier conversation, Back to current
        // conversation alone. Backtab runs the same chain in reverse, from
        // History to Chat's last control, and from the message box, or Back,
        // to Settings.
        function test_the_header_and_chat_tab_in_one_chain_data() {
            return [
                { tag: "typed", regions: {}, reading: false, last: "send" },
                { tag: "speech", regions: { engine: { kind: "duplex" } }, reading: false, last: "" },
                { tag: "working", regions: { conversation: { kind: "active", purpose: "conversation" }, turn: { kind: "thinking" } }, reading: false, last: "stop" },
                { tag: "reading", regions: {}, reading: true, last: "" }
            ];
        }
        function test_the_header_and_chat_tab_in_one_chain(data) {
            const values = root.values(data.regions);
            values.conversation = [{ gen: 1, role: "user", text: "An earlier question", stage: "final", at: 10, session: "fixture:earlier" }];
            jarvisConsole.shell = root.shellWith(values);
            if (data.reading) jarvisConsole.selectedSession = "fixture:earlier:1";
            wait(0);
            const controls = composerControls();
            const back = collect(jarvisConsole, n => n instanceof RowAction && n.visible && n.text === "Back to current conversation", [])[0];
            const speech = collect(jarvisConsole, n => n instanceof Callout && n.visible && n.text === jarvisConsole.speechOnlyText, [])[0];
            const heads = ["historyAction", "needsAction", "newConversationAction", "moreButton", "settingsButton"].map(header);
            const box = [controls.entry].concat(data.last === "send" ? [controls.send] : data.last === "stop" ? [controls.stop] : []);
            const chat = data.reading ? [back] : speech !== undefined ? [speech.firstStop].concat(box) : box;
            verify(heads.concat(chat).every(item => item !== undefined && item !== null && item.visible), "every stop shows");
            heads[0].forceActiveFocus(Qt.TabFocusReason);
            for (const next of heads.slice(1).concat(chat, [heads[0]])) {
                keyClick(Qt.Key_Tab);
                tryCompare(next, "activeFocus", true);
            }
            // Backtab skips the speech-only notice: the message box goes
            // straight back to Settings.
            const reversed = (data.reading ? [back] : box).slice().reverse().concat(heads.slice().reverse());
            for (const next of reversed) {
                keyClick(Qt.Key_Backtab);
                tryCompare(next, "activeFocus", true);
            }
            jarvisConsole.selectedSession = "";
        }

        // Each header icon opens its panel by the keys, which take the
        // panel's initial control, the search field or the asks list.
        // Escape, a click on the scrim and Close each give the keys back to
        // the icon, with the way it was reached.
        function test_a_panel_takes_the_keys_and_gives_them_back_data() {
            const rows = [];
            for (const panel of ["history", "needs"])
                for (const way of ["escape", "scrim", "close"]) rows.push({ tag: panel + "-" + way, panel: panel, way: way });
            return rows;
        }
        function test_a_panel_takes_the_keys_and_gives_them_back(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            showAsks(jarvisConsole, [ask("cover", "Choose the cover")]);
            jarvisConsole.panel = "";
            wait(0);
            const icon = header(data.panel === "history" ? "historyAction" : "needsAction");
            const panel = findChild(jarvisConsole, data.panel + "Panel");
            icon.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.panel, data.panel);
            tryCompare(panel, "progress", 1);
            const initial = () => data.panel === "history" ? historyControls(jarvisConsole).search : jarvisConsole.asksBody;
            tryVerify(() => initial() !== null && initial().activeFocus, 1000, "the panel's initial control takes the keys");
            if (data.way === "escape") keyClick(Qt.Key_Escape);
            else if (data.way === "scrim") mouseClick(jarvisConsole, jarvisConsole.width - 2, jarvisConsole.height / 2);
            else mouseClick(collect(panel, n => n instanceof IconButton && n.visible && n.label === "Close", [])[0]);
            compare(jarvisConsole.panel, "", data.way + " closes the panel");
            tryCompare(icon, "activeFocus", true, 1000, "the keys return to the icon");
            compare(icon.focusReason, Qt.TabFocusReason, "with the way it was reached");
        }

        // The restart notice's action, with Needs you open and a card's
        // action focused, opens History on its Problems, the search cleared
        // and focused (Service.summonProblems). Closing History leaves the
        // keys on a shown control outside both panels, the Needs you icon
        // Needs you gave them back to, never the hidden card. An ordinary
        // open returns to Chat.
        function test_a_problems_open_shows_the_problems_list() {
            showAsks(jarvisConsole, [ask("cover", "Choose the cover")]);
            jarvisConsole.panel = "";
            wait(0);
            const needsIcon = header("needsAction");
            needsIcon.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            tryVerify(() => askRow(jarvisConsole, "cover") !== undefined, 1000, "Needs you draws its card");
            const reply = askAction(askRow(jarvisConsole, "cover"), "reply");
            reply.forceActiveFocus(Qt.TabFocusReason);
            const history = historyControls(jarvisConsole);
            history.search.text = "missing";
            jarvisConsole.historyType = 1;
            jarvisConsole.open(JSON.stringify({ problems: true }));
            tryCompare(jarvisConsole, "panel", "history");
            compare([jarvisConsole.historyType, jarvisConsole.historyQuery, history.search.text], [3, "", ""]);
            tryCompare(history.search, "activeFocus", true);
            jarvisConsole.open(JSON.stringify({ problems: true }));
            tryCompare(jarvisConsole, "panel", "history", 1000, "a second open keeps History");
            compare(jarvisConsole.historyType, 3);
            tryCompare(history.search, "activeFocus", true);
            keyClick(Qt.Key_Escape);
            compare(jarvisConsole.panel, "");
            tryCompare(needsIcon, "activeFocus", true, 1000, "the keys rest on the Needs you icon");
            verify(!focusWithin(history.panel) && !focusWithin(findChild(jarvisConsole, "needsPanel")), "no panel holds the keys");
            jarvisConsole.panel = "needs";
            jarvisConsole.open("{}");
            compare(jarvisConsole.panel, "", "an ordinary open returns to Chat");
        }

        // History's sources, one entry of each kind, newest first: a
        // conversation, a coding task, a refused action and a question
        // answered here, each a minute older than the one before.
        function historyWorld(values) {
            const minute = 60000, now = Date.now();
            values.conversation = [{ gen: 1, role: "user", text: "Plan the week", stage: "final", at: now - minute, started: now - minute, session: "fixture:week" }];
            values.taskList = [Object.assign(task("build", "working", null), { createdAt: now - 2 * minute })];
            values.auditFailures = [{ time: new Date(now - 3 * minute).toISOString(), tool: "files.delete", effect: "destructive",
                decision: "refuse", outcome: "cancelled", refusal: null, cause: null }];
            values.ownerAsksAnswered = { home: "", rows: [{ requestId: "answered", id: "cover", what: "Choose the **cover**", askedBy: "VGS overseer",
                askedAt: new Date(now - 60 * minute).toISOString(), repliedAt: now - 4 * minute, text: "Use the blue cover." }] };
            return values;
        }

        // Each filter shows its own kind alone, in Today, and with nothing
        // to show, its own empty line; a search with no match says so.
        function test_each_history_filter_shows_only_its_kind_data() {
            return [
                { tag: "all", index: 0, kinds: ["conversation", "task", "problem", "answered"], empty: "Nothing in history yet" },
                { tag: "conversations", index: 1, kinds: ["conversation"], empty: "No conversations yet" },
                { tag: "coding-tasks", index: 2, kinds: ["task"], empty: "No coding tasks" },
                { tag: "problems", index: 3, kinds: ["problem"], empty: "No recent failures" },
                { tag: "answered", index: 4, kinds: ["answered"], empty: "No answered questions yet" }
            ];
        }
        function test_each_history_filter_shows_only_its_kind(data) {
            const shown = () => displayedTextItems(findChild(jarvisConsole, "historyPanel")).map(displayedText);
            jarvisConsole.shell = root.shellWith(historyWorld(root.values({})));
            jarvisConsole.historyType = data.index;
            jarvisConsole.panel = "history";
            tryCompare(historyControls(jarvisConsole).filter, "currentText", ["All", "Conversations", "Coding tasks", "Problems", "Answered"][data.index]);
            tryVerify(() => historyRows(jarvisConsole).length === data.kinds.length, 1000, "the filter's rows draw");
            compare(historyRows(jarvisConsole).map(row => row.kind), data.kinds, "newest first, its kind alone");
            compare(historyRows(jarvisConsole).map(row => row.avatarIcon), data.kinds.map(kind =>
                ({ conversation: "message-square", task: "code", problem: "circle-alert", answered: "reply" })[kind]), "each row leads with its kind's mark");
            verify(shown().includes("Today"), "the rows stand under Today");
            verify(!shown().includes(data.empty), "no empty line beside rows");
            historyControls(jarvisConsole).search.text = "no such words";
            tryVerify(() => historyRows(jarvisConsole).length === 0);
            verify(shown().includes("Nothing matches your search"));
            historyControls(jarvisConsole).search.text = "";
            jarvisConsole.shell = root.shellWith(root.values({}));
            tryVerify(() => historyRows(jarvisConsole).length === 0);
            verify(shown().includes(data.empty), "its own empty line shows: " + JSON.stringify(shown()));
        }

        // The History filter's entry click, as the console smoke takes it:
        // a click on an entry of the open list shows only that kind, and Tab
        // from the filter reaches the list. The filter then still shows the
        // type the console sets after it, as the Problems open does.
        function test_a_clicked_history_filter_entry_shows_its_type_data() {
            return [{ tag: "coding-tasks", index: 2, entry: "Coding tasks", kind: "task" },
                { tag: "answered", index: 4, entry: "Answered", kind: "answered" }];
        }
        function test_a_clicked_history_filter_entry_shows_its_type(data) {
            jarvisConsole.shell = root.shellWith(historyWorld(root.values({})));
            jarvisConsole.panel = "history";
            const history = historyControls(jarvisConsole);
            tryCompare(history.panel, "progress", 1);
            const filter = history.filter;
            verify(filter !== undefined && filter.visible);
            filter.openList();
            tryCompare(filter, "listOpen", true);
            const list = collect(filter.tracker.popup.contentItem, n => n instanceof ListView, [])[0];
            tryVerify(() => list.itemAtIndex(data.index) !== null, 1000, "the list builds its entries");
            const entry = list.itemAtIndex(data.index);
            compare(entry.text, data.entry);
            mouseMove(entry, 4, 4);
            mouseClick(entry);
            compare([filter.listOpen, filter.currentText, jarvisConsole.historyType], [false, data.entry, data.index]);
            compare(filter.contentItem.lineCount, 1, "the selected history filter fits on one line");
            tryVerify(() => historyRows(jarvisConsole).length === 1);
            compare(historyRows(jarvisConsole)[0].kind, data.kind);
            // The stand-in popup is a plain window, which keeps the keys
            // after it hides; Quickshell's grab returns them on close.
            root.Window.window.requestActivate();
            tryVerify(() => root.Window.window.active, 1000, "the console window takes the keys back");
            filter.forceActiveFocus(Qt.TabFocusReason);
            tryCompare(filter, "activeFocus", true);
            keyClick(Qt.Key_Tab);
            tryCompare(jarvisConsole.historyBody, "activeFocus", true, 1000, "Tab from the filter reaches the list");
            jarvisConsole.historyType = 3;
            compare(filter.currentText, "Problems", "the filter follows a type set after the click");
        }

        // A task's goal draws as formatted text, through LinkText's Markdown
        // mode, with no mark of its own.
        function test_a_task_goal_draws_formatted_without_its_marks() {
            showTasks([Object.assign(task("bold", "working", null), { goal: "Fix the **bold** title" })], []);
            const row = taskRow("bold");
            verify(row !== undefined, "the task draws its row");
            const goal = collect(row, n => n instanceof LinkText && n.visible && n.markdown === true, [])[0];
            verify(goal !== undefined, "the goal draws through LinkText's Markdown mode");
            tryCompare(goal, "plain", "Fix the bold title");
            verify(!displayedTextItems(row).some(item => displayedText(item).includes("**")), "no mark shows");
        }

        // A reply the package accepted shows on its card and under Answered,
        // in the same words, with the asker as the package names it and the
        // question's first line formatted. A record of another home shows
        // nothing.
        function test_an_accepted_reply_shows_under_answered_and_on_its_card() {
            const text = "Use the blue cover.";
            const request = { action: "reply", id: "cover", requestId: "replied", expectedRevision: "one", text: text, until: null };
            let shell;
            showAsks(jarvisConsole, [Object.assign(ask("cover", "Choose the **cover**\n\nThe old one is worn."), { askedBy: { id: "overseer", name: "VGS overseer" } })], fixture => {
                shell = fixture;
                shell.status.values.ownerAskAnswer = { kind: "answered", home: "", request: request,
                    result: { v: 1, requestId: "replied", kind: "accepted", state: "open", cause: "" } };
                shell.status.values.ownerAsksAnswered = { home: "", rows: [{ requestId: "replied", id: "cover", what: "Choose the **cover**",
                    askedBy: "VGS overseer", askedAt: new Date().toISOString(), repliedAt: Date.now(), text: text }] };
            });
            const words = "You replied: " + text;
            tryVerify(() => askCard(jarvisConsole, "cover") !== undefined);
            verify(displayedTextItems(askCard(jarvisConsole, "cover")).some(item => displayedText(item) === words), "the card shows the reply");
            jarvisConsole.panel = "history";
            jarvisConsole.historyType = 4;
            tryVerify(() => historyRows(jarvisConsole).length === 1, 1000, "Answered lists the reply");
            const row = historyRows(jarvisConsole)[0];
            compare([row.kind, row.sender, row.avatarIcon], ["answered", "VGS overseer", "reply"]);
            tryCompare(askText(row), "plain", "Choose the cover");
            verify(displayedTextItems(row).some(item => displayedText(item) === words), "the row shows the same reply");
            const elsewhere = Object.assign({}, shell.status.values, { ownerAsksAnswered: Object.assign({}, shell.status.values.ownerAsksAnswered, { home: "another-home" }) });
            jarvisConsole.shell = Object.assign({}, shell, { status: { values: elsewhere } });
            tryVerify(() => historyRows(jarvisConsole).length === 0, 1000, "another home's record shows nothing");
        }

        // At the largest text in a 600 pixel console, the search field and
        // the filter stay inside the History panel's content edge, and the
        // filter shows each of its labels whole.
        function test_history_search_and_filter_fit_at_large_text() {
            compare(UnitTheme.override({ font: { size: 20 }, motion: { scale: 0 } }), "ok");
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: 600, height: 1015 });
            const sized = root.recoveryConsole;
            sized.shell = root.shellWith(root.values({}));
            sized.panel = "history";
            const history = historyControls(sized);
            tryCompare(history.panel, "progress", 1);
            verify(renderedFrame(sized), "the panel draws");
            const pane = collect(history.panel, n => n instanceof Pane, [])[0];
            const start = pane.contentInset, end = pane.contentInset + pane.contentWidth;
            for (const item of [history.search, history.filter]) {
                const left = item.mapToItem(pane, 0, 0).x;
                verify(item.width > 0 && left >= start - 0.5 && left + item.width <= end + 0.5,
                    "inside the content edge: " + JSON.stringify([left, item.width, start, end]));
            }
            for (let index = 0; index < history.filter.model.length; index++) {
                sized.historyType = index;
                tryCompare(history.filter, "currentText", history.filter.model[index]);
                verify(!history.filter.contentItem.truncated, history.filter.model[index] + " shows whole");
            }
        }

        // The Reply dialog opened from a card in Needs you holds the keys
        // above the panel, and Escape there closes the dialog alone and
        // gives the keys back to the card's Reply.
        function test_the_reply_dialog_stands_above_needs_you() {
            showAsks(jarvisConsole, [ask("cover", "Choose the cover")]);
            tryVerify(() => askRow(jarvisConsole, "cover") !== undefined, 1000, "Needs you draws its card");
            const reply = askAction(askRow(jarvisConsole, "cover"), "reply");
            reply.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const dialog = shownDialog(jarvisConsole);
            verify(dialog !== undefined, "Reply opens its dialog");
            tryVerify(() => focusWithin(dialog), 1000, "the dialog takes the keys");
            for (let step = 0; step < 4; step++) {
                keyClick(Qt.Key_Tab);
                verify(focusWithin(dialog), "Tab stays in the dialog");
            }
            keyClick(Qt.Key_Escape);
            tryVerify(() => shownDialog(jarvisConsole) === undefined, 1000, "Escape closes the dialog");
            compare(jarvisConsole.panel, "needs", "Needs you stays open");
            tryCompare(reply, "activeFocus", true, 1000, "the keys return to the card's Reply");
        }

        // A card whose question is longer than 16 KiB, once its reply is
        // recorded and the reply's operation has moved on to another ask,
        // waits for its asker through two refreshes: no Snooze, after the
        // card still on the person, and out of the count.
        function test_a_recorded_reply_keeps_a_long_card_waiting() {
            const long = "Choose the layout. " + Array(17 * 1024).fill("x").join("");
            const open = ask("open", "Choose the title");
            let shell;
            showAsks(jarvisConsole, [ask("long", long), open], fixture => {
                shell = fixture;
                shell.status.values.ownerAsksAnswered = { home: "", rows: [{ requestId: "replied", id: "long", what: "Choose the layout.",
                    askedBy: "Jarvis", askedAt: new Date().toISOString(), repliedAt: Date.now(), text: "Keep the grid." }] };
                shell.status.values.ownerAskAnswer = { kind: "answered", home: "",
                    request: { action: "done", id: "open", requestId: "later", expectedRevision: "one", text: "", until: null },
                    result: { v: 1, requestId: "later", kind: "accepted", state: "open", cause: "" } };
            });
            for (const revision of ["two", "three"]) {
                const values = Object.assign({}, shell.status.values, { ownerAsks: Object.assign({}, shell.status.values.ownerAsks, { revision: revision }) });
                jarvisConsole.shell = Object.assign({}, shell, { status: { values: values } });
                wait(0);
                const row = askRow(jarvisConsole, "long");
                verify(row !== undefined, "the long card draws");
                compare(row.actions.map(action => action.id), ["reply"], "a waiting card offers no Snooze");
                compare(row.stateText, "Waiting for Jarvis");
                compare(jarvisConsole.orderedActiveAsks.map(item => item.id), ["open", "long"], "the waiting card sorts last");
                compare(jarvisConsole.needsYouCount, 1, "the waiting card is not counted");
            }
        }

        // History's coding tasks as Tasks.rows publishes them, the console
        // showing only them, its IPC recording each call in CALLS. READY
        // false publishes no daemon detail.
        function task(id, state, endedAt) {
            return { id: id, goal: "Goal " + id, agent: "Codex", state: state, failure: null, createdAt: 1, endedAt: endedAt };
        }
        function showTasks(rows, calls, ready) {
            const values = ready === false ? {} : root.values({});
            values.taskList = rows;
            const shell = root.shellWith(values);
            shell.ipc.call = (name, arg) => { calls.push([name, arg]); return "ok"; };
            jarvisConsole.shell = shell;
            jarvisConsole.historyType = 2;
            jarvisConsole.panel = "history";
            tryVerify(() => jarvisConsole.historyBody !== null, 1000, "History builds its list");
            wait(0);
            return shell;
        }
        function taskRow(id) {
            return collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.kind === "task" && n.row.id === id, [])[0];
        }
        function tasksList() {
            return jarvisConsole.historyBody;
        }

        // Each task row offers its own task's actions: Open while the
        // process lives, Stop while it runs, and a reason on one it cannot
        // take now. Return on a row's action acts on that row's task alone.
        function test_a_task_row_offers_only_its_own_tasks_actions_data() {
            return [
                { tag: "working", state: "working", endedAt: null, ids: ["open", "stop"], disabled: [false, false] },
                { tag: "waiting", state: "waiting", endedAt: null, ids: ["open", "stop"], disabled: [false, false] },
                { tag: "starting", state: "starting", endedAt: null, ids: ["open", "stop"], disabled: [true, false] },
                { tag: "failed-turn-alive", state: "failed", endedAt: null, ids: ["open"], disabled: [false] },
                { tag: "stopped", state: "stopped", endedAt: 40, ids: [], disabled: [] },
                { tag: "exited", state: "exited", endedAt: 40, ids: [], disabled: [] },
                { tag: "lost", state: "lost", endedAt: 40, ids: [], disabled: [] },
                { tag: "not-ready", state: "working", endedAt: null, ready: false, ids: ["open", "stop"], disabled: [true, true] }
            ];
        }
        function test_a_task_row_offers_only_its_own_tasks_actions(data) {
            const calls = [];
            showTasks([task("other", "working", null), task("row", data.state, data.endedAt)], calls, data.ready);
            const row = taskRow("row");
            verify(row !== undefined, "the task draws its own row");
            compare(JSON.stringify(row.actions.map(action => action.id)), JSON.stringify(data.ids));
            const buttons = row.actions.map((action, index) => row.actionAt(index));
            compare(buttons.map(button => button !== null && button.visible), data.ids.map(() => true), "each action draws in its row");
            compare(buttons.map(button => button.disabledReason !== ""), data.disabled, "an action the task cannot take now names why");
            for (const button of buttons) {
                button.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
            }
            const sent = data.ids.filter((id, index) => !data.disabled[index]).map(id => [id === "stop" ? "stop-task" : "open-task", "row"]);
            compare(JSON.stringify(calls), JSON.stringify(sent));
        }

        // Tab walks each row's actions in row order from the list, Return
        // acts on that row's task, and the keyboard stays in the list when a
        // stopped task's row drops its actions.
        function test_tab_reaches_each_task_rows_actions_and_acts_on_that_task() {
            const calls = [];
            const rows = [task("first", "working", null), task("second", "working", null), task("third", "failed", 15)];
            const shell = showTasks(rows, calls);
            const list = tasksList();
            verify(list !== undefined, "find the task list");
            list.forceActiveFocus(Qt.TabFocusReason);
            const first = taskRow("first"), second = taskRow("second");
            for (const button of [first.actionAt(0), first.actionAt(1), second.actionAt(0), second.actionAt(1)]) {
                keyClick(Qt.Key_Tab);
                tryCompare(button, "activeFocus", true);
            }
            keyClick(Qt.Key_Return);
            compare(JSON.stringify(calls), '[["stop-task","second"]]');
            const stopped = Object.assign({}, shell.status.values, { taskList: [rows[0], task("second", "stopped", 40), rows[2]] });
            jarvisConsole.shell = Object.assign({}, shell, { status: { values: stopped } });
            wait(0);
            compare(taskRow("second").actions.length, 0, "the stopped task offers no action");
            verify(list.activeFocus, "the keyboard stays in the task list");
            keyClick(Qt.Key_Tab);
            tryCompare(first.actionAt(0), "activeFocus", true);
            keyClick(Qt.Key_Return);
            compare(JSON.stringify(calls), '[["stop-task","second"],["open-task","first"]]');
        }

        // No task action acts out of sight: each one Tab reaches, row by row
        // in the order the list draws them, lies inside History's scrolled
        // view. Tasks started at one time draw in the order of their keys,
        // so "t10" stands before "t2" (History.entries).
        function test_every_task_action_tab_reaches_lies_in_view() {
            const rows = [];
            for (let i = 0; i < 12; i++) rows.push(task("t" + i, "working", null));
            showTasks(rows, []);
            const list = tasksList();
            list.forceActiveFocus(Qt.TabFocusReason);
            let view = null;
            for (let at = list.parent; at !== null && view === null; at = at.parent) if (at instanceof Flickable) view = at;
            verify(view !== null, "find History's scroll area");
            const drawn = historyRows(jarvisConsole);
            compare(drawn.length, rows.length, "every task draws its row");
            for (const row of drawn) {
                for (const index of [0, 1]) {
                    keyClick(Qt.Key_Tab);
                    const button = row.actionAt(index);
                    tryCompare(button, "activeFocus", true, 1000, "Tab reaches action " + index + " of " + row.row.id);
                    tryVerify(() => { const y = button.mapToItem(view, 0, 0).y; return y >= 0 && y + button.height <= view.height; },
                        1000, "the focused action of " + row.row.id + " lies in view");
                }
            }
            verify(view.contentY > 0, "the tasks overflow the view, so the walk scrolled it");
        }

        // History holds no task selection: no row draws highlighted and no
        // button in the panel outside a task's row acts on a task; the
        // panel's title row holds only Close, which acts on no task. Chat
        // under the panel keeps its own controls.
        function test_history_tasks_hold_no_selection_and_no_footer_action() {
            showTasks([task("first", "working", null), task("second", "working", null)], []);
            const panel = findChild(jarvisConsole, "historyPanel");
            const title = collect(panel, n => n instanceof Pane, [])[0].titleContent[0];
            verify(title !== undefined && title !== null, "find the panel's title row");
            const within = (node, test) => { for (let at = node; at !== null; at = at.parent) if (test(at)) return true; return false; };
            const loose = collect(panel, n => n instanceof Button && n.visible, [])
                .filter(n => !within(n, at => at instanceof MessageRow || at === title));
            compare(loose.length, 0, "every shown button belongs to a task row: " + loose.map(n => n.text));
            compare(collect(jarvisConsole, n => n.highlighted === true && n.visible, []).length, 0, "no row holds a selection");
        }

        function test_sign_in_notice_opens_the_ai_model_field() {
            const values = root.values({ gate: { kind: "down", reason: "unconfigured" } });
            values.setupModel = { tone: "warning", text: "To do", action: "signIn",
                hint: "Sign in first, then [choose it under AI model](page:vgs.jarvis/Settings)" };
            const shell = root.shellWith(values);
            const opened = [];
            shell.surfaces.openPage = (page, tab) => opened.push([page, tab]);
            jarvisConsole.shell = shell;
            const notice = collect(jarvisConsole, n => n instanceof Callout && n.visible, [])[0];
            verify(notice !== undefined);
            verify(notice.firstStop instanceof RowAction, "the sign-in notice has a separate action");
            notice.firstStop.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(opened, [["vgs.jarvis", "Settings/brain"]]);
        }

        // The main Jarvis's reading, from the Jarvis package's own setting,
        // draws in the console's header: a muted line while
        // it forwards or has not tried, and a warning notice in its place
        // while the route cannot forward or the main did not answer,
        // linking where an unavailable route is fixed and nowhere for a
        // package VGS cannot fix; before the first reading none shows. The
        // notice's link is the Tab stop after the header's Settings, and
        // Return on it opens its page.
        function test_main_reach_line_data() {
            const unavailable = cause => ({ kind: "unavailable", host: "", cause: cause });
            const checkedAt = "2026-11-26T09:41:00Z";
            return [
                { tag: "unread", reach: undefined, shown: false, warning: false, link: "" },
                { tag: "main", reach: { kind: "main" }, shown: true, warning: false, link: "" },
                { tag: "reachable", reach: { kind: "satellite", host: "cachy", reachable: true, cause: "", checkedAt: checkedAt }, shown: true, warning: false, link: "", checked: true },
                { tag: "uncontacted", reach: { kind: "satellite", host: "cachy", reachable: null, cause: "", checkedAt: null }, shown: true, warning: false, link: "" },
                { tag: "unanswered", reach: { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable", checkedAt: checkedAt }, shown: true, warning: true, link: "", checked: true },
                { tag: "setting", reach: { kind: "satellite", host: "cachy", reachable: null, cause: "setting-invalid", checkedAt: null }, shown: true, warning: true, link: "page:vgs.jarvis/Setup/jarvisMain" },
                { tag: "forward-confirm", reach: { kind: "satellite", host: "cachy", reachable: true, cause: "forward-confirm-invalid", checkedAt: checkedAt }, shown: true, warning: true, link: "" },
                { tag: "old", reach: unavailable("package-old"), shown: true, warning: true, link: "" },
                { tag: "unanswering", reach: unavailable("package-unread"), shown: true, warning: true, link: "" },
                { tag: "package", reach: unavailable("package"), shown: true, warning: true, link: "page:vgs.jarvis/Setup/sessionStart" },
                { tag: "not-set-up", reach: unavailable("not-set-up"), shown: true, warning: true, link: "page:vgs.jarvis/Setup/setupHome" },
                { tag: "home-link", reach: unavailable("home-link"), shown: true, warning: true, link: "page:vgs.jarvis/Settings/home" },
                { tag: "no-home", reach: unavailable("no-home"), shown: true, warning: true, link: "page:vgs.jarvis/Settings/home" }
            ];
        }
        function test_main_reach_line(data) {
            const values = root.values({});
            if (data.reach !== undefined) values.mainReach = data.reach;
            const shell = root.shellWith(values);
            const opened = [];
            shell.surfaces.openPage = (page, tab) => opened.push(page + "/" + tab);
            jarvisConsole.shell = shell;
            const reading = collect(jarvisConsole, n => n.objectName === "mainReachLine", [])[0];
            const notice = collect(jarvisConsole, n => n.objectName === "mainReachNotice", [])[0];
            verify(notice instanceof Callout, "the warning is a notice banner");
            compare([reading.visible, notice.visible], [data.shown && !data.warning, data.shown && data.warning], "a warning shows as the notice, a reading as the line");
            if (data.warning) {
                compare(notice.tone, "warning");
                const canvas = Theme.surface.level.sunken.background;
                compare(String(Qt.color(notice.ground.fill)), String(Qt.color(canvas)), "the warning sits on the console canvas");
                compare(String(Qt.color(notice.color)), String(Qt.color(Theme.composite(Theme.callout.background, canvas))));
            }
            const line = () => data.warning ? notice : reading;
            const links = (line().text.match(/\]\(([^)]*)\)/g) || []).map(link => link.slice(2, -1));
            compare(JSON.stringify(links), JSON.stringify(data.link === "" ? [] : [data.link]), "the line links where its route is fixed");
            if (data.link !== "") {
                const settings = collect(jarvisConsole, n => n.objectName === "settingsButton", [])[0];
                settings.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Tab);
                verify(notice.firstStop !== null && notice.firstStop.activeFocus, "Tab from Settings reaches the notice's link");
                keyClick(Qt.Key_Return);
                compare(opened.length, 1, "Return on the notice's link opens its page");
                compare("page:" + opened[0], data.link, "the page and tab the link names");
            }
            // The package's check time stands beside a reading it checked.
            if (data.checked) {
                const local = new Date(data.reach.checkedAt).toTimeString().slice(0, 5);
                verify(line().text.includes(local), "the line shows the package's check time in local time");
            } else {
                verify(!/\b\d{2}:\d{2}\b/.test(line().text), "a line without a check time shows no clock time");
            }
        }
        function test_forward_wait_preserves_package_or_main_failure_data() {
            return [
                { tag: "unreachable", reach: { kind: "satellite", host: "fixture-main", reachable: false, cause: "main-unreachable", checkedAt: "2026-11-26T09:41:00Z" }, cause: "fixture-main is unreachable" },
                { tag: "package", reach: { kind: "unavailable", host: "fixture-main", cause: "package-unread" }, cause: "local Jarvis package" },
                { tag: "fix", reach: { kind: "unavailable", host: "", cause: "no-home" }, cause: "page:vgs.jarvis/Settings/home" }
            ];
        }
        function test_forward_wait_preserves_package_or_main_failure(data) {
            const values = root.values({ conversation: { kind: "active", purpose: "conversation" }, forwardWait: { kind: "waiting" } });
            values.mainReach = data.reach;
            jarvisConsole.shell = root.shellWith(values);
            const warning = findChild(jarvisConsole, "mainReachNotice");
            verify(warning.visible && !findChild(jarvisConsole, "mainReachLine").visible);
            verify(warning.text.includes("Waiting for Jarvis main") && warning.text.includes(data.cause));
        }
    }
}
