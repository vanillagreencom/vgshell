import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Session.js" as Session
import "../../shell/plugins/vgs.jarvis/StatusPublication.js" as Publication

// The message box keeps a visible keyboard target as typing turns off and
// on, and leaves another page's or another control's focus alone, and its
// locked reason opens inside the box, off the notice above it. One header
// stands over every page; a page takes the keys, back gives them to the
// control that opened it, and no dialog covers one. Owner Tasks shows one
// section of the owner's tasks in one box, each task's instruction, places
// and answer, and opens a whole text in place. History is one list in time
// groups under four filters, and each coding task's row offers its own Open
// and Stop, with no selection.
Item {
    id: root
    width: 760
    height: 900

    property var recoveryConsole: null
    property int destroyedRecoveryConsoles: 0

    // Status values over Session's initial record with REGIONS set, the
    // AI model the daemon names beside it.
    function values(regions) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gate: { kind: "up" } }, regions);
        return { daemon: { tone: "info", text: "Ready. The microphone is off" }, audio: { tone: "ok", text: "Ready" },
            detail: { phase: Session.phaseOf(s), seq: 1, state: s, brain: "Claude Opus 5.5", conversationId: "fixture:" + s.history.epoch } };
    }

    function shellWith(values) {
        return {
            screens: { current: null },
            status: { values: values, rows: [], requirements: [], setupLifecycle: { enabled: true, startState: "running" } },
            session: { locked: false },
            settings: { holdToTalk: true, voiceProvider: "gemini", home: "" },
            shortcut: { keys: { talk: "SUPER+code:44", "voice-mute": "SUPER+CTRL+M", deny: null, stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y", console: "SUPER+ALT+C" } },
            ipc: { handle: (name, fn) => {}, call: (name, arg) => "ok" },
            handoff: { targets: [] },
            surfaces: { openPage: (page, tab) => {} }
        };
    }

    Console { id: jarvisConsole; anchors.fill: parent }
    QtObject {
        id: tailscaleHandoff
        property var targets: []
    }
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
            jarvisConsole.close();
            jarvisConsole.historyType = 0;
            historyControls(jarvisConsole).search.text = "";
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
        // History page's controls.
        function header(name) { return findChild(jarvisConsole, name); }
        // Give the console the keys as its window's host does once it is
        // open, and again on each summons of an open one: the plugin's
        // initialFocus takes them (PluginSlot.focusInitial).
        function hostFocuses() { KeyNavLogic.focusInitial(jarvisConsole.initialFocus, jarvisConsole.Window.window); }
        function historyControls(console) {
            const all = collect(console, n => true, []);
            return {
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

        // The owner's tasks as the service holds them (JarvisProtocol
        // ownerTask), one with ID that reads WHAT under CHANGE.
        function held(id, what, change) {
            return Object.assign({ id: id, revision: "one", kind: "jarvis-ask", askType: "decision", title: "", what: what, summary: "",
                asker: "Jarvis", askedAt: new Date().toISOString(), state: "open", until: null, statusText: "",
                links: [{ kind: "slack", label: "Slack thread", url: "https://slack.example.invalid/archives/C0/p1" }], answer: null,
                actions: { reply: { allowed: true, reason: "" }, done: { allowed: true, reason: "" }, later: { allowed: true, reason: "" } } }, change);
        }
        function answered(id, what, change) {
            return held(id, what, Object.assign({ state: "answered", actions: null, answer: { text: "Yes.", at: new Date().toISOString(), channel: "console" } }, change));
        }
        // CONSOLE on Owner Tasks over VIEWS, { active, snoozed, answered },
        // published as the service publishes them, with its text and link
        // routes answering from them. The world it returns gathers each IPC
        // call and each command, and `show` publishes other views. ADJUST
        // changes the shell's stand-ins before the console reads it.
        function showOwnerTasks(console, views, adjust) {
            const world = { calls: [], opened: [], locked: false, change: {}, list: null, shell: null };
            const publish = next => {
                world.list = Object.assign(Publication.tasksEmpty(), { views: Object.assign({ active: [], snoozed: null, answered: null }, next),
                    snoozed: next.snoozed === undefined ? 0 : next.snoozed.length }, world.change);
                const shown = Publication.taskStatus(world.list, "open");
                return { ownerAsks: shown.list, ownerAskCounts: shown.counts };
            };
            const values = Object.assign(root.values({}), publish(views));
            const shell = root.shellWith(values);
            shell.run = { detached: argv => { world.opened.push(argv); return "ok"; } };
            shell.ipc.call = (name, arg) => {
                world.calls.push([name, arg]);
                if (name !== "owner-ask-text" && name !== "owner-ask-open") return "ok";
                if (world.locked) return "refused: owner-ask=locked";
                const wanted = JSON.parse(arg), row = Publication.taskAt(world.list, wanted.id, wanted.revision);
                if (row === null) return "refused: owner-ask=changed";
                if (name === "owner-ask-text") return JSON.stringify({ text: Publication.taskText(row) });
                world.opened.push(row.links[wanted.place].url);
                return "ok";
            };
            if (adjust !== undefined) adjust(shell, world);
            world.shell = shell;
            world.publish = publish;
            world.show = (next, more) => {
                console.shell = Object.assign({}, shell, { status: { values: Object.assign({}, shell.status.values, publish(next), more) } });
                if (console.page === "tasks") rowsDrawn(console);
                else wait(0);
            };
            console.shell = shell;
            openTasks(console);
            return world;
        }
        function openTasks(console) {
            const icon = findChild(console, "tasksAction");
            icon.forceActiveFocus(Qt.TabFocusReason);
            icon.clicked();
            compare(console.page, "tasks");
            rowsDrawn(console);
        }
        function showSection(console, name) {
            tasksOf(console).section = name;
            rowsDrawn(console);
        }
        // The rows build in the frames after the page shows (FirstView).
        function rowsDrawn(console) {
            const wanted = tasksOf(console).current.rows.length;
            tryVerify(() => taskRows(console).length === wanted, 2000, "the section's rows draw");
            wait(0);
        }
        function openHistory(console) {
            findChild(console, "historyAction").clicked();
            compare(console.page, "history");
            wait(0);
        }
        // The operation the service publishes for one action on ID.
        function operation(kind, action, id, change) {
            const request = Object.assign({ action: action, id: id, requestId: "held-" + kind, expectedRevision: "one",
                text: action === "reply" ? "Use the blue cover." : "", until: action === "later" ? new Date(Date.now() + 3600000).toISOString() : null }, change);
            return { kind: kind, home: "", request: request, result: kind !== "answered" ? null
                : { v: 1, requestId: request.requestId, kind: "accepted", state: "checking", cause: "" } };
        }
        function tasksOf(console) { return findChild(console, "ownerTasks"); }
        // The rows of the section CONSOLE shows, and the one of the task ID.
        function taskRows(console) {
            return collect(findChild(console, "taskList"), n => n.task !== undefined && n.live === true && n.visible, []);
        }
        function ownerTaskRow(console, id) { return taskRows(console).find(row => row.task.id === id); }
        function messageOf(row) { return collect(row, n => n instanceof MessageRow, [])[0]; }
        // The control the task's row draws for its action ID.
        function taskAction(row, id) {
            const message = messageOf(row);
            return message.actionAt(message.actions.findIndex(action => action.id === id));
        }
        function placesOf(row) { return collect(row, n => n instanceof IconButton && n.visible && n.actionData === undefined, []); }
        // The item named NAME that ITEM shows, or undefined.
        function named(item, name) { return collect(item, n => n.objectName === name && n.visible, [])[0]; }
        function words(item) { return displayedTextItems(item).map(displayedText); }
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
        function cleanup() {
            if (root.recoveryConsole !== null) {
                root.recoveryConsole.destroy();
                root.recoveryConsole = null;
            }
            jarvisConsole.close();
            jarvisConsole.visible = true;
            wait(0);
        }

        // Each section holds its own tasks under a filter that counts what
        // waits, and says so when it holds none.
        function test_each_section_shows_its_own_tasks_data() {
            const soon = new Date(Date.now() + 3600000).toISOString();
            const views = {
                active: [held("open", "Choose the cover"), held("waits", "Choose the title", { state: "checking", answer: { text: "Blue.", at: new Date().toISOString(), channel: "" } })],
                snoozed: [held("later", "Choose the paper", { state: "snoozed", until: soon })],
                answered: [answered("closed", "Choose the ink")]
            };
            return [
                { tag: "open", index: 0, views: views, names: ["Open 1", "Answered", "Snoozed 1"], ids: ["open"] },
                { tag: "answered", index: 1, views: views, names: ["Open 1", "Answered", "Snoozed 1"], ids: ["waits", "closed"] },
                { tag: "snoozed", index: 2, views: views, names: ["Open 1", "Answered", "Snoozed 1"], ids: ["later"] },
                { tag: "no-open", index: 0, views: { snoozed: [], answered: [] }, names: ["Open", "Answered", "Snoozed"], ids: [], empty: "No open tasks" },
                { tag: "no-answered", index: 1, views: { snoozed: [], answered: [] }, names: ["Open", "Answered", "Snoozed"], ids: [], empty: "No answered tasks" },
                { tag: "no-snoozed", index: 2, views: { snoozed: [], answered: [] }, names: ["Open", "Answered", "Snoozed"], ids: [], empty: "No snoozed tasks" }
            ];
        }
        function test_each_section_shows_its_own_tasks(data) {
            const world = showOwnerTasks(jarvisConsole, data.views);
            const filter = header("taskFilter");
            compare(filter.model, data.names);
            verify(filter.visible);
            filter.forceActiveFocus(Qt.TabFocusReason);
            for (let step = 0; step < data.index; step++) keyClick(Qt.Key_Right);
            tryVerify(() => taskRows(jarvisConsole).length === data.ids.length, 1000, "the section's rows draw");
            compare(taskRows(jarvisConsole).map(row => row.task.id), data.ids);
            if (data.empty !== undefined) verify(words(jarvisConsole).includes(data.empty));
            const told = world.calls.filter(call => call[0] === "owner-asks-section").map(call => call[1]);
            compare(told.slice(-1), data.index === 0 ? [] : [["open", "answered", "snoozed"][data.index]], "the service learns the section on show");
            verify(!words(jarvisConsole).some(text => /need you|needs you|\basks\b|Show less|Next/i.test(text)), "the list has one name and no pages");
        }

        // A task answered and not closed waits on its asker: Answered says
        // whom, offers one more reply, and neither Done nor Snooze.
        function test_an_answered_task_offers_only_one_more_reply() {
            const task = held("waits", "Restart px13", { askType: "task", asker: "vgs overseer", state: "checking", answer: { text: "Done.", at: new Date().toISOString(), channel: "" } });
            showOwnerTasks(jarvisConsole, { active: [task, held("open", "Restart px14", { askType: "task", asker: "vgs overseer" })], answered: [answered("closed", "Restart px15")] });
            compare(messageOf(ownerTaskRow(jarvisConsole, "open")).actions.map(action => action.id), ["reply", "done", "later"]);
            showSection(jarvisConsole, "answered");
            const row = ownerTaskRow(jarvisConsole, "waits");
            compare(messageOf(row).actions.map(action => action.id), ["reply"]);
            compare(displayedText(named(row, "taskWaits")), "Waiting for the vgs overseer");
            compare(taskAction(row, "reply").tooltip, "Add to your answer to the vgs overseer.");
            const closed = ownerTaskRow(jarvisConsole, "closed");
            compare([messageOf(closed).actions.length, named(closed, "taskWaits")], [0, undefined], "a closed task offers nothing");
        }

        // Mark done shows on a Jarvis ask that is a task; an approval is
        // never a task, and a decision has no Done.
        function test_mark_done_shows_only_on_a_jarvis_task_data() {
            return [
                { tag: "jarvis-task", kind: "jarvis-ask", askType: "task", done: true },
                { tag: "jarvis-decision", kind: "jarvis-ask", askType: "decision", done: false },
                { tag: "tracker-task", kind: "tracker-item", askType: "task", done: false },
                { tag: "fleet-task", kind: "fleet-approval", askType: "task", done: false }
            ];
        }
        function test_mark_done_shows_only_on_a_jarvis_task(data) {
            showOwnerTasks(jarvisConsole, { active: [held("rule", "Choose the rule", { kind: data.kind, askType: data.askType })] });
            compare(messageOf(ownerTaskRow(jarvisConsole, "rule")).actions.some(action => action.id === "done"), data.done);
        }

        // The count is the shared corner badge over the header icon: one
        // digit, two that read 9+, or no badge. The icon's name says it whole.
        function test_the_header_counts_the_open_tasks_data() {
            return [{ tag: "none", count: 0, drawn: "" }, { tag: "one-digit", count: 3, drawn: "3" }, { tag: "two-digits", count: 12, drawn: "9+" }];
        }
        function test_the_header_counts_the_open_tasks(data) {
            const active = [];
            for (let i = 0; i < data.count; i++) active.push(held("task-" + i, "Choose " + i));
            active.push(held("waits", "Choose the title", { state: "checking" }));
            showOwnerTasks(jarvisConsole, { active: active });
            const icon = header("tasksAction"), badge = findChild(icon, "icon-button-count");
            compare(badge.active, data.count > 0);
            compare(icon.Accessible.name, data.count > 0 ? "Your tasks, " + data.count : "Your tasks");
            compare(icon.tooltip, "Your tasks");
            if (data.count === 0) return;
            compare([badge.item.displayedText, badge.item.size, badge.item.variant], [data.drawn, "corner", "unread"]);
            const at = badge.mapToItem(icon, badge.width / 2, badge.height / 2);
            verify(at.x > icon.width / 2 && at.y < icon.height / 2, "the badge stands over the icon's top right");
        }

        // The owner's third picture: a title and its evidence ran together.
        // A task reads in regular weight, closed and open; More shows its
        // whole text in place, set in paragraphs, and leaves no way to close
        // it but a new opening of the console.
        function test_more_opens_the_whole_text_in_place() {
            const what = "Install the update on **px13**.\n\nRequired evidence: The version px13 shows after its restart.";
            showOwnerTasks(jarvisConsole, { active: [held("update", what, { askType: "task" }), held("short", "Choose one.")] });
            const text = () => named(ownerTaskRow(jarvisConsole, "update"), "taskText");
            compare([text().role, text().plain], ["body", "Install the update on px13.\u00a0More"]);
            compare(named(ownerTaskRow(jarvisConsole, "short"), "taskText").plain, "Choose one.", "a task that says no more offers none");
            clickWords(text(), "More");
            tryCompare(text(), "plain", "Install the update on px13.\u2029Required evidence: The version px13 shows after its restart.");
            compare([text().role, text().links.length], ["body", 0]);
            verify(!words(jarvisConsole).some(line => line.includes("Show less")));
            jarvisConsole.back();
            openTasks(jarvisConsole);
            verify(text().plain.includes("Required evidence"), "another page leaves the task open");
            jarvisConsole.close();
            jarvisConsole.open("{}");
            openTasks(jarvisConsole);
            compare(text().plain, "Install the update on px13.\u00a0More", "a new opening shows every task closed");
        }

        // A locked session reads no text and opens no link, and says why.
        function test_a_locked_session_opens_no_text_and_no_place() {
            const world = showOwnerTasks(jarvisConsole, { active: [held("long", "Choose one.\n\nThen another.")] });
            world.locked = true;
            const row = ownerTaskRow(jarvisConsole, "long");
            clickWords(named(row, "taskText"), "More");
            compare(displayedText(collect(named(jarvisConsole, "taskProblem"), n => n instanceof Label && n.visible, [])[0]), "Unlock the screen first.");
            compare(named(row, "taskText").plain, "Choose one.\u00a0More");
            placesOf(row)[0].clicked();
            taskAction(row, "reply").clicked();
            compare([world.opened.length, jarvisConsole.page], [0, "tasks"]);
        }

        // A task that changed while the session was locked shows its new
        // text once the session unlocks, on the list and on the Reply page,
        // and the line that asked for the unlock goes with the lock.
        function test_an_unlock_reads_the_changed_text_data() { return [{ tag: "list", reply: false }, { tag: "reply", reply: true }]; }
        function test_an_unlock_reads_the_changed_text(data) {
            const world = showOwnerTasks(jarvisConsole, { active: [held("long", "Choose one.\n\nThen another.")] });
            const lock = locked => {
                world.locked = locked;
                jarvisConsole.shell = Object.assign({}, jarvisConsole.shell, { session: { locked: locked } });
                wait(0);
            };
            if (data.reply) taskAction(ownerTaskRow(jarvisConsole, "long"), "reply").clicked();
            else clickWords(named(ownerTaskRow(jarvisConsole, "long"), "taskText"), "More");
            const text = () => data.reply ? named(jarvisConsole, "editedText") : named(ownerTaskRow(jarvisConsole, "long"), "taskText");
            const line = () => named(jarvisConsole, data.reply ? "replyProblem" : "taskProblem");
            tryCompare(text(), "plain", "Choose one.\u2029Then another.");
            lock(true);
            jarvisConsole.shell = Object.assign({}, jarvisConsole.shell, { status: { values: Object.assign({}, world.shell.status.values,
                world.publish({ active: [held("long", "Choose one.\n\nThen a third.", { revision: "two" })] })) } });
            wait(0);
            compare(text().plain, "Choose one.\u2029Then another.", "a locked session reads no text");
            compare(line() !== undefined, data.reply);
            lock(false);
            tryCompare(text(), "plain", "Choose one.\u2029Then a third.");
            compare(line(), undefined, "the line goes with the lock");
        }

        // A Jarvis that is not ready yet reads the list by itself, so the
        // page opens with no error line, and Send again's reason goes once
        // Jarvis is ready.
        function test_a_line_that_waits_for_jarvis_goes_with_it() {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] }, shell => {
                shell.status.values.detail = null;
                shell.status.values.ownerAskAnswer = operation("unknown", "done", "cover");
            });
            compare(named(jarvisConsole, "taskProblem"), undefined);
            compare(world.calls.filter(call => call[0] === "owner-asks-refresh").length, 0);
            collect(named(jarvisConsole, "taskTopNotice"), n => n instanceof RowAction && n.visible, [])[0].clicked();
            compare(named(jarvisConsole, "taskProblem").text, "Wait for Jarvis to be ready.");
            world.show({ active: [held("cover", "Choose the cover")] }, { detail: root.values({}).detail });
            tryVerify(() => named(jarvisConsole, "taskProblem") === undefined, 1000, "the line goes with its cause");
        }

        // The package's instruction line shows on every task that has one,
        // whatever its section, open or closed, and on no other.
        function test_the_instruction_line_shows_on_the_tasks_that_have_one() {
            const line = "Reply in the Slack thread with one of the offered options.";
            const soon = new Date(Date.now() + 3600000).toISOString();
            showOwnerTasks(jarvisConsole, {
                active: [held("options", "Choose A or B.\n\nA is the old one.", { statusText: line }), held("plain", "Choose the cover"),
                    held("answered", "Choose C or D", { statusText: line, state: "checking", answer: { text: "C", at: soon, channel: "" } })],
                snoozed: [held("later", "Choose E or F", { statusText: line, state: "snoozed", until: soon })]
            });
            const status = id => { const label = named(ownerTaskRow(jarvisConsole, id), "taskStatus"); return label === undefined ? "" : displayedText(label); };
            compare([status("options"), status("plain"), status("answered")], [line, "", line]);
            clickWords(named(ownerTaskRow(jarvisConsole, "options"), "taskText"), "More");
            compare(status("options"), line, "an open task keeps it");
            showSection(jarvisConsole, "snoozed");
            compare(status("later"), line);
        }

        // One icon per place, each opening its own: a Slack thread and a
        // Linear issue show two, and a task with none shows none.
        function test_each_place_has_its_own_icon() {
            const slack = { kind: "slack", label: "Slack thread", url: "https://slack.example.invalid/archives/C0/p1" };
            const linear = { kind: "linear", label: "Owner Task issue", url: "https://linear.example.invalid/VGS-7" };
            const other = { kind: "other", label: "Briefing", url: "https://example.invalid/briefing" };
            const world = showOwnerTasks(jarvisConsole, { active: [held("both", "Choose both", { links: [slack, linear] }),
                held("other", "Choose other", { links: [other] }), held("none", "Choose none", { links: [] })] });
            const icons = id => placesOf(ownerTaskRow(jarvisConsole, id));
            compare(icons("both").map(icon => [icon.iconName, icon.tooltip]), [["vgs-slack", "Open in Slack"], ["vgs-linear", "Open in Linear"]]);
            compare(icons("other").map(icon => [icon.iconName, icon.tooltip]), [["link", "Open link"]]);
            compare(icons("none").length, 0);
            const row = ownerTaskRow(jarvisConsole, "both");
            compare(icons("both")[1].mapToItem(messageOf(row), icons("both")[1].width, 0).x, messageOf(row).width, "the icons end the first line");
            for (const icon of icons("both")) { icon.forceActiveFocus(Qt.TabFocusReason); keyClick(Qt.Key_Return); }
            icons("other")[0].clicked();
            compare(world.opened, [slack.url, linear.url, other.url]);
        }

        // The owner's answer stands apart from the text over it, on the fill
        // of his own turns, under a line that says where he gave it.
        function test_the_answer_stands_apart_from_the_text_data() {
            return [
                { tag: "console", channel: "", text: "A <b>literal</b> answer", line: "You replied" },
                { tag: "slack", channel: "slack", text: "Use A.", line: "You replied in Slack" },
                { tag: "linear", channel: "linear", text: "Use A.", line: "You replied in Linear" },
                { tag: "another-computer", channel: "another-computer", text: "Use A.", line: "You replied on another computer" },
                { tag: "other", channel: "other", text: "Use A.", line: "You replied" },
                { tag: "done", channel: "console", text: "", line: "You marked this done" }
            ];
        }
        function test_the_answer_stands_apart_from_the_text(data) {
            const answer = { text: data.text, at: new Date().toISOString(), channel: data.channel };
            showOwnerTasks(jarvisConsole, { active: [held("asks", "Choose A or B", { state: "checking", statusText: "Type yes in Slack.", answer: answer })] });
            const row = ownerTaskRow(jarvisConsole, "asks");
            verify(renderedFrame(jarvisConsole), "the row draws");
            verify(words(row).includes(data.line), JSON.stringify(words(row)));
            const said = named(row, "taskAnswer");
            compare(said === undefined, data.text === "");
            const box = collect(row, n => n instanceof Rectangle && n.visible && Qt.colorEqual(n.color, Theme.color.surfaceRaised), [])[0];
            verify(box !== undefined, "the answer has the fill of the owner's own turns");
            const above = named(row, "taskStatus");
            fuzzyCompare(box.mapToItem(row, 0, 0).y - above.mapToItem(row, 0, above.height).y, Theme.stack.group, 0.5, "one group gap over it");
            if (said !== undefined) compare([displayedText(said), said.textFormat], [data.text, Text.PlainText]);
        }

        // Reply opens a page with the whole task and a way back. No dialog
        // covers the console. Back gives the keys and the place back, and
        // the reply that was not sent waits on its task until the console
        // closes.
        function test_reply_and_snooze_are_pages_data() { return [{ tag: "reply", action: "reply" }, { tag: "snooze", action: "later" }]; }
        function test_reply_and_snooze_are_pages(data) {
            const active = [];
            for (let i = 0; i < 14; i++) active.push(held("task-" + i, "Choose " + i + "\n\nThe rest of " + i + "."));
            showOwnerTasks(jarvisConsole, { active: active });
            verify(renderedFrame(jarvisConsole), "the list draws");
            const view = collect(jarvisConsole, n => n instanceof ScrollArea && n.keyboardScroll, [])[0];
            const button = taskAction(ownerTaskRow(jarvisConsole, "task-11"), data.action);
            button.forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => view.contentY > 0);
            const place = view.contentY;
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.page, data.action === "reply" ? "reply" : "snooze");
            compare(displayedText(header("pageTitle")), data.action === "reply" ? "Reply to Jarvis" : "Snooze");
            compare(shownDialog(jarvisConsole), undefined);
            compare(named(jarvisConsole, "editedText").plain, "Choose 11\u2029The rest of 11.");
            const field = data.action === "reply" ? header("replyField") : collect(jarvisConsole, n => n instanceof DateField, [])[0].input;
            tryCompare(field, "activeFocus", true, 1000, "the page's first control takes the keys");
            if (data.action === "reply") {
                for (const key of [Qt.Key_B, Qt.Key_L, Qt.Key_U, Qt.Key_E]) keyClick(key);
                keyClick(Qt.Key_Tab);
                tryCompare(header("taskSend"), "activeFocus", true, 1000, "Tab leaves the box for Send reply");
                header("backAction").clicked();
            } else {
                const date = collect(jarvisConsole, n => n instanceof DateField, [])[0], time = collect(jarvisConsole, n => n.accessibleLabel === "Return time", [])[0];
                const calendar = collect(date, n => n instanceof IconButton, [])[0];
                for (const next of [calendar, time, header("taskSend")]) {
                    keyClick(Qt.Key_Tab);
                    tryCompare(next, "activeFocus", true);
                    if (next === time) { keyClick(Qt.Key_Down); compare(time.currentText, "Noon"); }
                }
                keyClick(Qt.Key_Backtab);
                tryCompare(time, "activeFocus", true);
                keyClick(Qt.Key_Escape);
            }
            compare(jarvisConsole.page, "tasks");
            tryCompare(button, "activeFocus", true, 1000, "the keys return to the button that opened it");
            tryCompare(view, "contentY", place, 1000, "the list stands where it was");
            if (data.action !== "reply") return;
            button.clicked();
            compare(field.text, "blue", "the reply waits on its task");
            jarvisConsole.close();
            jarvisConsole.open("{}");
            openTasks(jarvisConsole);
            taskAction(ownerTaskRow(jarvisConsole, "task-11"), "reply").clicked();
            compare(field.text, "", "and goes with the console");
        }

        // An accepted reply brings the list back with one line that says so,
        // until the page closes, and drops the draft.
        function test_an_accepted_reply_returns_to_the_list() {
            const task = held("cover", "Choose the cover");
            const world = showOwnerTasks(jarvisConsole, { active: [task, held("other", "Choose the title")] });
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            const field = header("replyField");
            compare(header("taskSend").disabledReason, "Write something first.");
            tryCompare(field, "activeFocus", true);
            for (const key of [Qt.Key_B, Qt.Key_L, Qt.Key_U, Qt.Key_E]) keyClick(key);
            header("taskSend").clicked();
            const sent = JSON.parse(world.calls.filter(call => call[0] === "owner-ask-action").pop()[1]);
            compare([sent.action, sent.id, sent.expectedRevision, sent.text, sent.until], ["reply", "cover", "one", "blue", null]);
            world.show({ active: [task, held("other", "Choose the title")] }, { ownerAskAnswer: { kind: "first-pending", home: "", request: sent, result: null } });
            verify(header("taskSend").disabledReason !== "" && named(jarvisConsole, "taskHeld") !== undefined, "the page says the reply is on its way");
            const waits = Object.assign({}, task, { state: "checking", answer: { text: "blue", at: new Date().toISOString(), channel: "" } });
            world.show({ active: [waits, held("other", "Choose the title")] }, { ownerAskAnswer: { kind: "answered", home: "", request: sent,
                result: { v: 1, requestId: sent.requestId, kind: "accepted", state: "checking", cause: "" } } });
            compare(jarvisConsole.page, "tasks");
            verify(named(jarvisConsole, "taskSent") !== undefined);
            showSection(jarvisConsole, "answered");
            compare(named(jarvisConsole, "taskSent"), undefined, "the line stands at the top of Open alone");
            showSection(jarvisConsole, "open");
            compare(taskRows(jarvisConsole).map(row => row.task.id), ["other"], "the task left Open");
            tryVerify(() => focusWithin(header("taskFilter")), 1000, "the keys rest on the page's first control");
            compare(tasksOf(jarvisConsole).drafts, ({}));
            jarvisConsole.back();
            openTasks(jarvisConsole);
            compare(named(jarvisConsole, "taskSent"), undefined, "the line goes with the page");
        }

        // The list moved on under the reply: with the same text it goes with
        // the new revision, and a new text shows first and keeps the draft.
        function test_a_reply_answers_the_text_the_owner_read_data() {
            return [{ tag: "same-text", what: "Choose the cover", sent: 1 }, { tag: "new-text", what: "Choose the back cover", sent: 0 }];
        }
        function test_a_reply_answers_the_text_the_owner_read(data) {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] });
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            const field = header("replyField");
            tryCompare(field, "activeFocus", true);
            keyClick(Qt.Key_B);
            world.show({ active: [held("cover", data.what, { revision: "two" })] });
            compare(field.text, "b");
            tryCompare(named(jarvisConsole, "editedText"), "plain", data.what);
            compare(named(jarvisConsole, "taskChanged") !== undefined, data.sent === 0, "a new text says so");
            if (data.sent === 0) {
                header("taskSend").clicked();
                compare(world.calls.filter(call => call[0] === "owner-ask-action").length, 1, "once he read it, it goes");
                return;
            }
            header("taskSend").clicked();
            compare(JSON.parse(world.calls.filter(call => call[0] === "owner-ask-action")[0][1]).expectedRevision, "two");
        }

        // The Reply page says that its task is gone only when a whole list
        // lacks it, and keeps its Send again while the row is not on show.
        function test_the_reply_page_tells_gone_from_unread_data() {
            const gone = "This task is no longer in your list. Choose Back to see your other tasks.", away = "This task cannot be shown at the moment. Choose Back to check the list.";
            return [
                { tag: "gone", list: list => list, reason: gone },
                { tag: "full", list: list => null, reason: away },
                { tag: "reading", list: list => ({ kind: "reading", reading: true, trouble: null, older: false, sections: list.sections }), reason: away },
                { tag: "unread", list: list => { list.trouble = { kind: "unread", places: ["vg-control"], at: "2026-12-20T12:41:00Z", again: false }; return list; }, reason: away },
                { tag: "past-the-room", list: list => { list.sections.open.hidden = 1; return list; }, reason: away }
            ];
        }
        function test_the_reply_page_tells_gone_from_unread(data) {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover"), held("other", "Choose the title")] });
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            const show = more => {
                const next = world.publish({ active: [held("other", "Choose the title")] });
                jarvisConsole.shell = Object.assign({}, world.shell, { status: { values: Object.assign({}, world.shell.status.values, next,
                    { ownerAsks: data.list(JSON.parse(JSON.stringify(next.ownerAsks))) }, more) } });
                wait(0);
            };
            show({});
            compare(header("taskSend").disabledReason, data.reason);
            show({ ownerAskAnswer: operation("unknown", "reply", "cover") });
            verify(collect(named(jarvisConsole, "taskHeld"), n => n instanceof RowAction && n.visible && n.text === "Send again", []).length === 1);
        }

        // What the list could not read, and what Retry does about it.
        function test_a_list_that_could_not_be_read_says_so_data() {
            const at = "2026-12-20T12:41:00Z", clock = new Date(at).toTimeString().slice(0, 5);
            const trouble = (kind, places, again) => ({ kind: kind, places: places, at: at, again: again === true });
            const next = " Tried at " + clock + ". VGS tries again every minute.";
            return [
                { tag: "one", trouble: trouble("unread", ["vg-control"]), text: "Tasks from vg-control are missing from this list.", retry: true },
                { tag: "three", trouble: trouble("unread", ["one", "two", "this computer"]), text: "Tasks from one, two and this computer are missing from this list.", retry: true },
                { tag: "no-name", trouble: trouble("unread", []), text: "Some tasks are missing from this list.", retry: true },
                { tag: "reading", trouble: trouble("unread", ["vg-control"]), reading: true, text: "Reading vg-control again…", retry: false },
                { tag: "restarted", trouble: trouble("stopped", []), reading: true, text: "Reading your tasks again…", retry: false },
                { tag: "again", trouble: trouble("unread", ["vg-control"], true), text: "vg-control still does not answer." + next, retry: true },
                { tag: "again-two", trouble: trouble("unread", ["one", "two"], true), text: "one and two still do not answer." + next, retry: true },
                { tag: "failed", trouble: trouble("failed", []), text: "Your tasks could not be read.", retry: true },
                { tag: "failed-again", trouble: trouble("failed", [], true), text: "Your tasks still could not be read." + next, retry: true },
                { tag: "stopped", trouble: trouble("stopped", []), text: "Jarvis stopped. This list updates when it starts again.", retry: false },
                { tag: "whole", trouble: null }
            ];
        }
        function test_a_list_that_could_not_be_read_says_so(data) {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] }, (shell, world) => {
                world.change = { trouble: data.trouble, reading: data.reading === true };
            });
            world.show({ active: [held("cover", "Choose the cover")] });
            const notice = named(jarvisConsole, "taskTrouble");
            compare(taskRows(jarvisConsole).length, 1, "the list VGS holds stays under it");
            if (data.trouble === null) { compare(notice, undefined); return; }
            compare([notice.tone, notice.text], ["warning", data.text]);
            verify(!/ssh:|·/.test(notice.text));
            const retry = collect(notice, n => n instanceof RowAction && n.visible, [])[0];
            compare(retry !== undefined, data.retry);
            compare(collect(notice.parent, n => n instanceof Spinner && n.visible, []).length, data.reading === true ? 1 : 0);
            if (!data.retry) return;
            const asked = () => world.calls.filter(call => call[0] === "owner-asks-refresh").length;
            const before = asked();
            retry.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(asked(), before + 1);
            world.show({ active: [held("cover", "Choose the cover")] }, { ownerAskAnswer: operation("first-pending", "done", "cover") });
            compare(retry.disabledReason, "Wait for your last action to finish.", "Retry waits while an action runs");
        }

        // The rows gave their room to another reading: the count stays and
        // Retry asks for them again.
        function test_a_list_with_no_room_keeps_its_count() {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] });
            jarvisConsole.shell = Object.assign({}, world.shell, { status: { values: Object.assign({}, world.shell.status.values, { ownerAsks: null }) } });
            wait(0);
            verify(named(jarvisConsole, "taskTrouble") !== undefined);
            verify(!words(jarvisConsole).includes("No open tasks"), "a list not on show never reads as empty");
            compare(header("tasksAction").count, "1");
        }

        // Past its room a section says how many tasks it leaves out, and an
        // older package's Answered says what brings the rest.
        function test_a_section_says_what_it_leaves_out() {
            const world = showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")], answered: [] });
            for (const [hidden, text] of [[1, "1 more task is not shown"], [12, "12 more tasks are not shown"]]) {
                const list = JSON.parse(JSON.stringify(world.shell.status.values.ownerAsks));
                list.sections.open.hidden = hidden;
                list.older = true;
                jarvisConsole.shell = Object.assign({}, world.shell, { status: { values: Object.assign({}, world.shell.status.values, { ownerAsks: list }) } });
                wait(0);
                compare(displayedText(named(jarvisConsole, "taskHidden")), text);
            }
            compare(named(jarvisConsole, "taskOlder"), undefined);
            showSection(jarvisConsole, "answered");
            compare(displayedText(named(jarvisConsole, "taskOlder")), "Update Jarvis to see older answers");
        }

        // From an answer until the read after it ends the rows carry a
        // reading the package refuses: every action says to wait, a reply is
        // still typed, and Retry stays free.
        function test_the_actions_wait_while_the_list_settles() {
            const tasks = [held("cover", "Choose the cover", { askType: "task" }), held("other", "Choose the title")];
            const world = showOwnerTasks(jarvisConsole, { active: tasks }, (shell, world) => { world.change = { trouble: { kind: "failed", places: [], at: "2026-12-20T12:41:00Z", again: false } }; });
            const wait = "The list is loading.";
            const settle = settling => { world.change = Object.assign({}, world.change, { settling: settling }); world.show({ active: tasks }); };
            settle(true);
            for (const id of ["reply", "done", "later"]) {
                const action = taskAction(ownerTaskRow(jarvisConsole, "cover"), id);
                compare(action.disabledReason, wait);
                action.clicked();
            }
            compare([jarvisConsole.page, world.calls.filter(call => call[0] === "owner-ask-action").length], ["tasks", 0]);
            compare(collect(named(jarvisConsole, "taskTrouble"), n => n instanceof RowAction && n.visible, [])[0].disabledReason, "");
            settle(false);
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            const field = header("replyField");
            tryCompare(field, "activeFocus", true);
            settle(true);
            keyClick(Qt.Key_B);
            compare([field.text, header("taskSend").disabledReason], ["b", wait]);
            settle(false);
            compare(header("taskSend").disabledReason, "");
        }

        // A section shows as being read until its own walk ends, also over
        // the tasks it can show already.
        function test_a_section_shows_its_read_until_it_ends() {
            const waits = held("waits", "Choose the cover", { state: "checking", answer: { text: "Blue.", at: new Date().toISOString(), channel: "" } });
            const world = showOwnerTasks(jarvisConsole, { active: [waits] });
            compare(named(jarvisConsole, "taskReading"), undefined);
            showSection(jarvisConsole, "answered");
            compare([taskRows(jarvisConsole).length, named(jarvisConsole, "taskReading") !== undefined], [1, true]);
            world.show({ active: [waits], answered: [answered("older", "Choose the title")] });
            compare([taskRows(jarvisConsole).length, named(jarvisConsole, "taskReading")], [2, undefined]);
        }

        // An action on its way or refused says so on its own row. One Jarvis
        // has not confirmed stands at the top of every section, names its
        // task, and sends the held request again.
        function test_an_action_says_what_came_of_it_data() {
            return [
                { tag: "sending-reply", kind: "first-pending", action: "reply", tone: "info", text: "Sending your reply…" },
                { tag: "sending-done", kind: "first-pending", action: "done", tone: "info", text: "Sending…" },
                { tag: "not-sent", kind: "not-sent", action: "reply", tone: "danger", text: "The action was not sent. Try again." },
                { tag: "refused", kind: "answered", action: "reply", tone: "danger", text: "The list changed, so nothing was sent. Try again.", refused: "open" },
                { tag: "refused-closed", kind: "answered", action: "reply", tone: "danger", text: "This task is already closed.", refused: "closed" },
                { tag: "unconfirmed-done", kind: "unknown", action: "done", tone: "warning", retry: true, text: "Jarvis could not confirm it was told this is done." },
                { tag: "unconfirmed-reply", kind: "unknown", action: "reply", tone: "warning", retry: true, text: "Jarvis could not confirm it received your answer." },
                { tag: "unconfirmed-snooze", kind: "unknown", action: "later", tone: "warning", retry: true, text: "Jarvis could not confirm your snooze until " }
            ];
        }
        function test_an_action_says_what_came_of_it(data) {
            const held1 = operation(data.kind, data.action, "target");
            if (data.refused) held1.result = Object.assign(held1.result, { kind: "refused", state: data.refused, cause: "The ask list changed; refresh it before acting." });
            const world = showOwnerTasks(jarvisConsole, { active: [held("target", "Choose the cover", { askType: "task" }), held("other", "Choose the title")], snoozed: [] },
                shell => { shell.status.values.ownerAskAnswer = held1; });
            const onRow = id => collect(ownerTaskRow(jarvisConsole, id), n => n instanceof Callout && n.visible, []);
            const top = () => named(jarvisConsole, "taskTopNotice");
            compare([onRow("target").length, onRow("other").length, top() !== undefined], [data.retry ? 0 : 1, 0, data.retry === true]);
            const notice = data.retry ? top() : onRow("target")[0];
            compare(notice.tone, data.tone);
            verify(notice.text.includes(data.text) && !/refresh|\bask\b/.test(notice.text), notice.text);
            showSection(jarvisConsole, "snoozed");
            verify(top() !== undefined && top().text.includes("Choose the cover"), "another section names the task");
            const again = collect(top(), n => n instanceof RowAction && n.visible && n.text === "Send again", [])[0];
            compare(again !== undefined, data.retry === true);
            if (!data.retry) return;
            again.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(world.calls.filter(call => call[0] === "owner-ask-action").map(call => call[1]), [JSON.stringify(held1.request)], "the held request goes again, once");
        }

        // An action's icons rest muted and light for the pointer and the
        // keyboard focus.
        function test_a_tasks_actions_light_for_the_pointer_and_the_focus() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover", { askType: "task" })] });
            verify(renderedFrame(jarvisConsole), "the row draws");
            const actions = ["reply", "done", "later"].map(id => taskAction(ownerTaskRow(jarvisConsole, "cover"), id));
            compare(actions.map(button => button.label), ["Reply", "Mark done", "Snooze"]);
            verify(actions.every(button => button.iconName !== header("historyAction").iconName), "no action draws History's mark");
            verify(actions.every(button => button instanceof IconButton && button.tooltip !== button.label), "each tooltip says what the action does");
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
            // The console also reports where its message box stands as the
            // cleared draft resizes it (Console.qml reportFooter), which is
            // no action.
            compare(JSON.stringify(calls.filter(call => call[0] !== "console-footer")), '[["new-conversation",""]]');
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
        // the whole conversation on a page of its own, read-only; Escape
        // goes back to History and its link, and the search stays.
        function test_search_opens_the_entire_read_only_conversation() {
            const values = root.values({});
            values.conversation = ["Question", "A unique answer", "Follow-up"].map((text, index) => ({
                gen: 3, session: "fixture:1", started: 100, at: 100 + index, role: index === 1 ? "assistant" : "user", stage: "final", text
            }));
            jarvisConsole.shell = root.shellWith(values);
            openHistory(jarvisConsole);
            const history = historyControls(jarvisConsole);
            tryCompare(history.search, "activeFocus", true);
            history.search.text = "unique";
            tryVerify(() => historyRows(jarvisConsole).length === 1, 1000, "the search keeps the matching conversation");
            const row = historyRows(jarvisConsole)[0];
            compare([row.kind, row.title, row.linkText, row.actionAt(0).text], ["conversation", "Question", "", "Open"]);
            row.actionAt(0).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare([jarvisConsole.page, displayedText(header("pageTitle"))], ["conversation", "Conversation"]);
            verify(!composerControls().entry.visible, "the message box gives way to the conversation");
            compare(collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.turn !== "", []).map(row => row.bodyText),
                ["Question", "A unique answer", "Follow-up"]);
            wait(0);
            keyClick(Qt.Key_Escape);
            compare([jarvisConsole.page, history.search.text], ["history", "unique"]);
            tryCompare(row.actionAt(0), "activeFocus", true, 1000, "the keys return to the row's Open");
            keyClick(Qt.Key_Escape);
            compare(jarvisConsole.page, "chat");
        }

        // Jarvis main's answer shows on a page titled for it, whatever page
        // showed before; back returns to the live conversation.
        function test_waiting_and_opening_the_forwarded_answer() {
            const values = root.values({ conversation: { kind: "active", purpose: "conversation" }, forwardWait: { kind: "waiting" } });
            const shell = root.shellWith(values), stops = [];
            shell.ipc.call = (name, arg) => { if (name === "stop") stops.push(arg); return "ok"; };
            jarvisConsole.shell = shell;
            verify(jarvisConsole.working);
            const line = findChild(jarvisConsole, "mainReachLine");
            verify(line.visible && line.text === "Waits for your main computer");
            const stop = collect(jarvisConsole, n => n.visible && n.label === "Stop Jarvis", [])[0];
            verify(stop.enabled);
            compare(stop.tooltip, "Stop Jarvis", "Stop's tooltip names no key, though the Stop key is set");
            stop.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(stops, [""]);
            openHistory(jarvisConsole);
            const answer = "First line\nA <b>literal</b> answer";
            // The window opens on the answer, and a summons of the open
            // window shows it again.
            for (let opens = 0; opens < 2; opens++) {
                outside.forceActiveFocus();
                jarvisConsole.open(JSON.stringify({ forwardedAnswer: answer }));
                hostFocuses();
                wait(0);
                verify(focusWithin(jarvisConsole.initialFocus) && jarvisConsole.initialFocus.visible && jarvisConsole.initialFocus !== composerControls().entry, "the answer's page has the keys");
            }
            compare([jarvisConsole.page, jarvisConsole.pages.length], ["conversation", 2]);
            compare(displayedText(header("pageTitle")), "From your main computer");
            verify(collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.bodyText === answer, []).length === 1);
            wait(0);
            header("backAction").clicked();
            compare(jarvisConsole.page, "chat");
            tryCompare(composerControls().entry, "activeFocus", true, 1000, "back returns to the message box");
        }

        // An action in flight outlives the console that sent it, with the
        // list away: its own words name a reply.
        function test_an_action_in_flight_survives_console_recreation_data() {
            return ["first-pending", "unknown", "retry-pending"].map(kind => ({ tag: kind, kind: kind }));
        }
        function test_an_action_in_flight_survives_console_recreation(data) {
            jarvisConsole.visible = false;
            const held1 = operation(data.kind, "reply", "ask", { text: "Keep this answer in the original thread." });
            const shell = root.shellWith(root.values({}));
            shell.status.values.ownerAsks = null;
            shell.status.values.ownerAskAnswer = held1;
            const sent = [];
            shell.ipc.call = (name, arg) => { if (name === "owner-ask-action") sent.push(arg); return "ok"; };
            function createConsole() {
                root.recoveryConsole = recoveryConsoleComponent.createObject(root, { shell: shell });
                verify(root.recoveryConsole !== null);
                root.recoveryConsole.open("{}");
                openTasks(root.recoveryConsole);
                return root.recoveryConsole;
            }
            const notice = console => named(console, "taskTopNotice");
            const said = notice(createConsole()).text;
            verify(said.includes(held1.request.text), said);
            const destroyed = root.destroyedRecoveryConsoles;
            root.recoveryConsole.destroy();
            root.recoveryConsole = null;
            tryCompare(root, "destroyedRecoveryConsoles", destroyed + 1);
            const replacement = createConsole();
            compare([sent.length, notice(replacement).text], [0, said], "opening and recreating never sends an action");
            replacement.shell = Object.assign({}, shell, { status: { values: Object.assign({}, shell.status.values, { ownerAskAnswer: Object.assign({}, held1, { kind: "unknown" }) }) } });
            wait(0);
            const again = collect(notice(replacement), n => n instanceof RowAction && n.text === "Send again" && n.visible, [])[0];
            again.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(sent, [JSON.stringify(held1.request)], "Send again keeps all six primitives");
            replacement.shell = Object.assign({}, replacement.shell, { settings: Object.assign({}, shell.settings, { home: "another-home" }) });
            wait(0);
            compare(notice(replacement), undefined, "another Home offers none of it");
        }

        function test_a_new_reading_keeps_the_row_and_its_focus() {
            const first = held("first", "Choose first"), second = held("second", "Choose second");
            const world = showOwnerTasks(jarvisConsole, { active: [first, second] });
            const row = ownerTaskRow(jarvisConsole, "first"), button = taskAction(row, "reply");
            button.forceActiveFocus(Qt.TabFocusReason);
            verify(button.activeFocus);
            const reason = "Jarvis checks this task.";
            world.show({ active: [second, held("first", "Choose the updated voice", { revision: "two",
                actions: Object.assign({}, first.actions, { reply: { allowed: false, reason: reason } }) })] });
            compare(ownerTaskRow(jarvisConsole, "first"), row, "the task's id keeps its row");
            compare(named(row, "taskText").plain, "Choose the updated voice");
            compare(taskAction(row, "reply"), button);
            verify(button.activeFocus);
            compare(button.disabledReason, reason);
        }

        // The plugin publishes its whole status anew for a voice level or a
        // state many times a second. The same tasks in a new copy leave every
        // row as it is, and a new reading keeps a row's icons.
        function test_an_unrelated_publication_rebuilds_no_row() {
            const links = [{ kind: "slack", label: "Slack thread", url: "https://slack.example.invalid/p1" }];
            const active = [held("first", "Choose first", { links: links }), held("second", "Choose second", { links: links })];
            const world = showOwnerTasks(jarvisConsole, { active: active });
            const row = ownerTaskRow(jarvisConsole, "first"), icon = placesOf(row)[0], task = row.task;
            jarvisConsole.shell = Object.assign({}, world.shell, { status: { values: JSON.parse(JSON.stringify(Object.assign({ level: { capture: 1, playback: 0 } }, world.shell.status.values))) } });
            wait(0);
            verify(ownerTaskRow(jarvisConsole, "first").task === task, "the row reads the same task");
            compare(placesOf(row)[0], icon);
            world.show({ active: active.map(entry => Object.assign({}, entry, { revision: "two" })) });
            compare(ownerTaskRow(jarvisConsole, "first").task.revision, "two");
            compare(placesOf(row)[0], icon, "a new reading keeps the icon");
        }

        // Tab walks a task in the order it reads: its places, its text's
        // links, then its actions. More goes with its link, so the keys move
        // on to the text's own links, or to the first action.
        function test_tab_walks_a_task_and_more_hands_the_keys_on() {
            const issue = "https://example.invalid/issues/synthetic-preview";
            const world = showOwnerTasks(jarvisConsole, { active: [held("linked", "**[DEMO-42](" + issue + ")**: Choose the cover\n\nThe sample uses synthetic data."),
                held("plain", "Choose the title\n\nThe sample is short.")] });
            const row = ownerTaskRow(jarvisConsole, "linked"), text = named(row, "taskText");
            compare(text.plain, "DEMO-42: Choose the cover\u00a0More");
            header("taskFilter").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            tryCompare(tasksList(), "activeFocus", true, 1000, "the list's own stop scrolls it by the keys");
            keyClick(Qt.Key_Tab);
            tryCompare(placesOf(row)[0], "activeFocus", true);
            keyClick(Qt.Key_Tab);
            tryCompare(text, "activeFocus", true);
            keyClick(Qt.Key_End);
            keyClick(Qt.Key_Return);
            compare(text.plain, "DEMO-42: Choose the cover\u2029The sample uses synthetic data.");
            tryCompare(text, "activeFocus", true, 1000, "the text's own link keeps the keys");
            keyClick(Qt.Key_Home);
            keyClick(Qt.Key_Return);
            compare(world.opened, [["gio", "open", issue]]);
            keyClick(Qt.Key_Tab);
            tryCompare(taskAction(row, "reply"), "activeFocus", true);
            const other = ownerTaskRow(jarvisConsole, "plain");
            named(other, "taskText").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            tryCompare(taskAction(other, "reply"), "activeFocus", true, 1000, "a text with no link hands the keys to the row's first action");
        }

        // A task hours old reads its wait, not a clock time. Its whole text
        // is drawn once, from Markdown in which no image or HTML tag can
        // start, so drawing it loads nothing; an image reads as its words.
        function test_an_open_task_reads_its_wait_and_draws_no_image() {
            const what = "Choose the cover\n\n**Context:** the old one\n\n![the old cover](https://example.invalid/cover.png)\n\n"
                + "<img src=\"file:///etc/hostname\">\n\n![the new cover][new]\n\n[new]: https://example.invalid/new.png";
            showOwnerTasks(jarvisConsole, { active: [held("cover", what, { asker: "vgs overseer", askedAt: new Date(Time.now.getTime() - (2 * 60 + 5) * 60000).toISOString() })] });
            const row = ownerTaskRow(jarvisConsole, "cover"), text = named(row, "taskText");
            compare(messageOf(row).sender, "vgs overseer, 2h ago");
            clickWords(text, "More");
            tryCompare(text, "plain", "Choose the cover\u2029Context: the old one\u2029the old cover\u2029<\u2060img src=\"file:///etc/hostname\">\u2029the new cover");
            const fed = text.inertMarkdown(text.text);
            verify(!/!\[/.test(fed), "no image can start: " + fed);
            verify(!/<[A-Za-z\/!?]/.test(fed), "no HTML tag can start: " + fed);
        }

        // The Reply page keeps a long task inside the console at its default
        // size and at a small one: the task scrolls, the editor and its
        // button stay in view, and a link in the task opens by the keys.
        function test_the_editor_stays_in_view_under_a_long_task_data() {
            const rows = [];
            for (const action of ["reply", "later"])
                for (const [size, width, height] of [["default", 760, 900], ["owner", 600, 1015], ["small", 480, 420]])
                    rows.push({ tag: action + "-" + size, action: action, width: width, height: height });
            return rows;
        }
        function test_the_editor_stays_in_view_under_a_long_task(data) {
            const paragraph = "Choose whether the shell keeps the current layout for the list or moves the actions under the text, and say what to change in either.";
            const issue = "https://linear.example.invalid/VGS-7", plan = "https://example.invalid/plan";
            const what = "**[VGS-7](" + issue + ")**: " + paragraph + "\n\n" + Array(24).fill(paragraph).join("\n\n") + " See [the plan](" + plan + ").";
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: data.width, height: data.height });
            const sized = root.recoveryConsole;
            const world = showOwnerTasks(sized, { active: [held("long", what)] });
            taskAction(ownerTaskRow(sized, "long"), data.action).clicked();
            const text = named(sized, "editedText");
            verify(text !== undefined, "the page shows the task");
            let area = text.parent;
            while (area.fadeExtent === undefined) area = area.parent;
            verify(renderedFrame(sized), "the page draws");
            tryVerify(() => area.overflowing, 1000, "the long task scrolls");
            const first = data.action === "reply" ? findChild(sized, "replyField") : collect(sized, n => n instanceof DateField, [])[0].input;
            tryCompare(first, "activeFocus", true);
            for (const item of [first, findChild(sized, "taskSend")]) {
                const at = item.mapToItem(sized, 0, 0);
                verify(at.x >= 0 && at.x + item.width <= sized.width && at.y >= 0 && at.y + item.height <= sized.height, "the editor lies inside the console");
            }
            text.forceActiveFocus(Qt.TabFocusReason);
            for (const step of [{ key: Qt.Key_End, url: plan }, { key: Qt.Key_Home, url: issue }]) {
                keyClick(step.key);
                keyClick(Qt.Key_Return);
                compare(world.opened.pop(), ["gio", "open", step.url]);
            }
        }

        // A reply that did not go keeps its notice while a link of the task
        // opens or fails to, on its page and back in the list: each clears
        // its own.
        function test_a_reply_that_did_not_go_keeps_its_notice() {
            const plan = "https://example.invalid/plan";
            let launch = "failed";
            showOwnerTasks(jarvisConsole, { active: [held("linked", "See [the plan](" + plan + ").")] }, shell => {
                const answer = shell.ipc.call;
                shell.ipc.call = (name, arg) => name === "owner-ask-action" ? "refused: jarvis=not-ready" : answer(name, arg);
                shell.run.detached = argv => launch;
            });
            taskAction(ownerTaskRow(jarvisConsole, "linked"), "reply").clicked();
            tryCompare(header("replyField"), "activeFocus", true);
            keyClick(Qt.Key_B);
            header("taskSend").clicked();
            const refused = "This could not be sent. Try again.";
            compare(named(jarvisConsole, "replyProblem").text, refused);
            clickWords(named(jarvisConsole, "editedText"), "the plan");
            compare(named(jarvisConsole, "replyProblem").text, refused + " The link could not be opened. Check your default browser.");
            launch = "ok";
            clickWords(named(jarvisConsole, "editedText"), "the plan");
            compare(named(jarvisConsole, "replyProblem").text, refused);
            header("backAction").clicked();
            compare(named(jarvisConsole, "taskProblem").text, refused);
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
            for (const focus of ["outside", "header", "tasks", "history"])
                for (const fromSpeech of [false, true])
                    rows.push({ tag: "keep-" + focus + "-" + fromSpeech, from: fromSpeech ? speech : typed,
                        to: fromSpeech ? typed : speech, focus: focus, expected: focus });
            rows.push({ tag: "daemon-arrives", from: null, to: speech, focus: "entry", expected: "entry" });
            rows.push({ tag: "daemon-leaves", from: speech, to: null, focus: "entry", expected: "entry" });
            return rows;
        }

        function setRegions(regions) {
            const shell = root.shellWith(regions === null ? {} : root.values(regions));
            jarvisConsole.shell = shell;
        }

        function test_composer_transition(data) {
            setRegions(data.from);
            let controls = composerControls();
            let focused;
            if (data.focus === "outside") focused = outside;
            else if (data.focus === "header") focused = header("historyAction");
            else if (data.focus === "tasks" || data.focus === "history") {
                if (data.focus === "tasks") openTasks(jarvisConsole);
                else openHistory(jarvisConsole);
                focused = data.focus === "history" ? historyControls(jarvisConsole).search : header("taskFilter");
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

        // A compositor can widen the window after its first frame, as a tiled
        // one. The lines keep the width of the window the console opens in,
        // so the notice breaks at the same words in both.
        function test_a_wider_window_keeps_the_lines_it_opened_with() {
            const values = root.values({ engine: { kind: "duplex" } });
            values.voiceRoute = { text: "This computer" };
            const shell = root.shellWith(values);
            shell.settings.holdToTalk = false;
            const opened = createTemporaryObject(sizedConsoleComponent, root, { shell: shell, height: 700 });
            opened.width = opened.implicitWidth;
            const notice = collect(opened, n => n.plate === true && n.text === opened.speechOnlyText, [])[0];
            const words = collect(notice, n => n instanceof LinkText && n.drawn.indexOf("Talk key") !== -1 || n instanceof LinkText && n.drawn.indexOf("Talk\nkey") !== -1, [])[0];
            verify(words !== undefined, "the notice draws its sentence");
            const first = { width: notice.width, lines: words.drawn };
            for (const wider of [opened.implicitWidth + 60, 1400]) {
                opened.width = wider;
                compare(JSON.stringify({ width: notice.width, lines: words.drawn }), JSON.stringify(first), "the notice in a window " + wider + " wide");
            }
            opened.width = opened.implicitWidth - 100;
            verify(notice.width < first.width, "a narrower window still narrows it");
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
            const link = PageReference.parse(controls.speechHint.text);
            compare([link.page, link.tab], ["vgs.jarvis", "Settings/Keys"]);
            verify(!link.text.includes("Super+J") && !link.text.includes("code:44"));
            const opened = [];
            shell.surfaces.openPage = (page, tab) => opened.push([page, tab]);
            controls.speechHint.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(opened, [["vgs.jarvis", "Settings/Keys"]]);
        }

        // Tab runs through the header and Chat as one chain, from History to
        // Settings, then the notice a speech-only voice shows, the message
        // box, locked or not, then Send or Stop, and on to History. Backtab
        // runs the same chain in reverse, from History to Chat's last
        // control, and from the message box to Settings.
        function test_the_header_and_chat_tab_in_one_chain_data() {
            return [
                { tag: "typed", regions: {}, last: "send" },
                { tag: "speech", regions: { engine: { kind: "duplex" } }, last: "" },
                { tag: "working", regions: { conversation: { kind: "active", purpose: "conversation" }, turn: { kind: "thinking" } }, last: "stop" }
            ];
        }
        function test_the_header_and_chat_tab_in_one_chain(data) {
            jarvisConsole.shell = root.shellWith(root.values(data.regions));
            wait(0);
            const controls = composerControls();
            const speech = collect(jarvisConsole, n => n instanceof Callout && n.visible && n.text === jarvisConsole.speechOnlyText, [])[0];
            const heads = ["historyAction", "tasksAction", "newConversationAction", "moreButton", "settingsButton"].map(header);
            const box = [controls.entry].concat(data.last === "send" ? [controls.send] : data.last === "stop" ? [controls.stop] : []);
            const chat = speech !== undefined ? [speech.firstStop, ...collect(speech, n => n instanceof RowAction && n.visible, [])].concat(box) : box;
            verify(heads.concat(chat).every(item => item !== undefined && item !== null && item.visible), "every stop shows");
            heads[0].forceActiveFocus(Qt.TabFocusReason);
            for (const next of heads.slice(1).concat(chat, [heads[0]])) {
                keyClick(Qt.Key_Tab);
                tryCompare(next, "activeFocus", true, 1000, "Tab to " + next);
            }
            // Backtab skips the speech-only notice: the message box goes
            // straight back to Settings.
            for (const next of box.slice().reverse().concat(heads.slice().reverse())) {
                keyClick(Qt.Key_Backtab);
                tryCompare(next, "activeFocus", true);
            }
        }

        // The header stands on every page with its five actions, the way
        // back on each but Chat, and the open page's icon lit. Nothing of
        // another page shows.
        function test_every_page_keeps_the_one_header_data() {
            return [
                { tag: "chat", page: "chat", title: "Jarvis", lit: "" },
                { tag: "tasks", page: "tasks", title: "Your tasks", lit: "tasksAction" },
                { tag: "reply", page: "reply", title: "Reply to the vgs overseer", lit: "tasksAction" },
                { tag: "snooze", page: "snooze", title: "Snooze", lit: "tasksAction" },
                { tag: "history", page: "history", title: "History", lit: "historyAction" },
                { tag: "conversation", page: "conversation", title: "Conversation", lit: "historyAction" }
            ];
        }
        function test_every_page_keeps_the_one_header(data) {
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: 600, height: 1015 });
            const sized = root.recoveryConsole;
            showOwnerTasks(sized, { active: [held("cover", "Choose the cover", { asker: "vgs overseer" })] }, shell => {
                shell.status.values.conversation = [{ gen: 1, role: "user", text: "Plan the week", stage: "final", at: Date.now(), started: Date.now(), session: "fixture:1" }];
            });
            if (data.page === "chat") sized.back();
            else if (data.page === "history" || data.page === "conversation") openHistory(sized);
            else if (data.page !== "tasks") taskAction(ownerTaskRow(sized, "cover"), data.page === "reply" ? "reply" : "later").clicked();
            if (data.page === "conversation") {
                tryVerify(() => historyRows(sized).length === 1);
                historyRows(sized)[0].actionAt(0).clicked();
            }
            compare(sized.page, data.page);
            verify(renderedFrame(sized), "the page draws");
            compare(displayedText(findChild(sized, "pageTitle")), data.title);
            compare(findChild(sized, "backAction").visible, data.page !== "chat");
            const heads = ["historyAction", "tasksAction", "newConversationAction", "moreButton", "settingsButton"].map(name => findChild(sized, name));
            verify(heads.every(icon => icon.visible));
            compare(heads.filter(icon => icon.checked).map(icon => icon.objectName), data.lit === "" ? [] : [data.lit]);
            compare(findChild(sized, "statusChip").visible, false, "Ready shows no chip");
            // The parts of each page, and the one page that may show them.
            const parts = { chat: "Message Jarvis", history: "Search history", reply: "Write your reply" };
            for (const page in parts)
                compare(collect(sized, n => n.placeholderText === parts[page] && n.visible, []).length, page === data.page ? 1 : 0, parts[page]);
            compare(collect(sized, n => n instanceof MessageRow && n.visible && n.turn === "own", []).length, data.page === "conversation" ? 1 : 0, "no turn of a conversation shows on another page");
            compare(findChild(sized, "taskFilter").visible, data.page === "tasks");
            compare(shownDialog(sized), undefined);
            // Every shown control lies inside the console's content edges.
            const pane = collect(sized, n => n instanceof Pane, [])[0];
            for (const icon of heads) {
                const at = icon.mapToItem(sized, 0, 0).x;
                verify(at >= 0 && at + icon.width <= sized.width - pane.contentInset + 0.5, icon.objectName + " lies inside the content edge");
            }
            const lit = heads.find(icon => icon.checked);
            if (lit === undefined || data.page !== "tasks" && data.page !== "history") return;
            const pages = sized.pages.length;
            lit.clicked();
            compare([sized.page, sized.pages.length, lit.checked], [data.page, pages, true], "a press on the open page's icon does nothing");
        }

        // Each header icon opens its page by the keys, which take the page's
        // first control; Escape and the back button give them back to the
        // icon, with the way it was reached.
        function test_a_page_takes_the_keys_and_gives_them_back_data() {
            const rows = [];
            for (const page of ["history", "tasks"])
                for (const way of ["escape", "back"]) rows.push({ tag: page + "-" + way, page: page, way: way });
            return rows;
        }
        function test_a_page_takes_the_keys_and_gives_them_back(data) {
            showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] });
            jarvisConsole.back();
            wait(0);
            const icon = header(data.page + "Action");
            icon.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(jarvisConsole.page, data.page);
            const first = data.page === "history" ? historyControls(jarvisConsole).search : header("taskFilter");
            tryCompare(first, "activeFocus", true, 1000, "the page's first control takes the keys");
            if (data.way === "escape") keyClick(Qt.Key_Escape);
            else header("backAction").clicked();
            compare(jarvisConsole.page, "chat");
            tryCompare(icon, "activeFocus", true, 1000, "the keys return to the icon");
        }

        // The other icon's page takes the place of the one on show, so back
        // goes to Chat and the stack never holds a page twice; from a page
        // over it, the list shows again where it stood.
        function test_the_stack_never_holds_a_page_twice() {
            showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] });
            const names = () => jarvisConsole.pages.map(entry => entry.page);
            openHistory(jarvisConsole);
            compare(names(), ["chat", "history"]);
            openTasks(jarvisConsole);
            compare(names(), ["chat", "tasks"]);
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            compare(names(), ["chat", "tasks", "reply"]);
            header("tasksAction").clicked();
            compare(names(), ["chat", "tasks"]);
            taskAction(ownerTaskRow(jarvisConsole, "cover"), "reply").clicked();
            openHistory(jarvisConsole);
            compare(names(), ["chat", "history"]);
            jarvisConsole.back();
            compare(names(), ["chat"]);
        }

        // The restart notice's action opens History on its Problems from any
        // page, the search cleared and focused (Service.summonProblems). An
        // ordinary open returns to Chat.
        function test_a_problems_open_shows_the_problems_list() {
            showOwnerTasks(jarvisConsole, { active: [held("cover", "Choose the cover")] });
            const history = historyControls(jarvisConsole);
            history.search.text = "missing";
            jarvisConsole.historyType = 1;
            for (let opens = 0; opens < 2; opens++) {
                outside.forceActiveFocus();
                jarvisConsole.open(JSON.stringify({ problems: true }));
                hostFocuses();
                compare([jarvisConsole.page, jarvisConsole.historyType, history.search.text], ["history", 3, ""]);
                tryCompare(history.search, "activeFocus", true);
            }
            keyClick(Qt.Key_Escape);
            compare(jarvisConsole.page, "chat");
            tryCompare(composerControls().entry, "activeFocus", true);
            openTasks(jarvisConsole);
            jarvisConsole.open("{}");
            compare(jarvisConsole.page, "chat", "an ordinary open returns to Chat");
        }

        // The menu's two limits are plain entries that open the help dialog.
        function test_the_limits_open_their_help_from_plain_entries() {
            const menu = collect(header("moreButton"), n => n instanceof Menu, [])[0];
            const help = collect(header("moreButton"), n => n instanceof InfoButton, [])[0];
            for (const [name, words] of [["How long a message can be", "characters"], ["What History keeps", "problems"]]) {
                const entry = menu.items().find(item => item.text === name);
                verify(entry !== undefined && entry.opensDialog);
                entry.triggered();
                verify(help.infoOpen);
                compare(help.title, name);
                verify(help.info.includes(words), help.info);
                help.closeInfo();
            }
        }

        // History's sources, one entry of each kind, newest first: a
        // conversation, a coding task and a refused action, each a minute
        // older than the one before.
        function historyWorld(values) {
            const minute = 60000, now = Date.now();
            values.conversation = [{ gen: 1, role: "user", text: "Plan the week", stage: "final", at: now - minute, started: now - minute, session: "fixture:week" }];
            values.taskList = [Object.assign(task("build", "working", null), { createdAt: now - 2 * minute })];
            values.auditFailures = [{ time: new Date(now - 3 * minute).toISOString(), tool: "files.delete", effect: "destructive",
                decision: "refuse", outcome: "cancelled", refusal: null, cause: null }];
            return values;
        }

        // Each filter shows its own kind alone, in Today, and with nothing
        // to show, its own empty line; a search with no match says so.
        function test_each_history_filter_shows_only_its_kind_data() {
            return [
                { tag: "all", index: 0, kinds: ["conversation", "task", "problem"], empty: "Nothing in history yet" },
                { tag: "conversations", index: 1, kinds: ["conversation"], empty: "No conversations yet" },
                { tag: "coding-tasks", index: 2, kinds: ["task"], empty: "No coding tasks" },
                { tag: "problems", index: 3, kinds: ["problem"], empty: "No problems" }
            ];
        }
        function test_each_history_filter_shows_only_its_kind(data) {
            const shown = () => words(jarvisConsole);
            jarvisConsole.shell = root.shellWith(historyWorld(root.values({})));
            jarvisConsole.historyType = data.index;
            openHistory(jarvisConsole);
            tryCompare(historyControls(jarvisConsole).filter, "currentText", ["All", "Conversations", "Coding tasks", "Problems"][data.index]);
            tryVerify(() => historyRows(jarvisConsole).length === data.kinds.length, 1000, "the filter's rows draw");
            compare(historyRows(jarvisConsole).map(row => row.kind), data.kinds, "newest first, its kind alone");
            compare(historyRows(jarvisConsole).map(row => row.avatarIcon), data.kinds.map(kind =>
                ({ conversation: "message-square", task: "code", problem: "circle-alert" })[kind]), "each row leads with its kind's mark");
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
                { tag: "problems", index: 3, entry: "Problems", kind: "problem" }];
        }
        function test_a_clicked_history_filter_entry_shows_its_type(data) {
            jarvisConsole.shell = root.shellWith(historyWorld(root.values({})));
            openHistory(jarvisConsole);
            const history = historyControls(jarvisConsole);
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
            tryCompare(tasksList(), "activeFocus", true, 1000, "Tab from the filter reaches the list");
            jarvisConsole.historyType = 1;
            compare(filter.currentText, "Conversations", "the filter follows a type set after the click");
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

        // At the largest text in a 600 pixel console, the search field and
        // the filter stay inside the page's content edge, and the
        // filter shows each of its labels whole.
        function test_history_search_and_filter_fit_at_large_text() {
            compare(UnitTheme.override({ font: { size: 20 }, motion: { scale: 0 } }), "ok");
            root.recoveryConsole = sizedConsoleComponent.createObject(root, { width: 600, height: 1015 });
            const sized = root.recoveryConsole;
            sized.shell = root.shellWith(root.values({}));
            openHistory(sized);
            const history = historyControls(sized);
            verify(renderedFrame(sized), "the page draws");
            const pane = collect(sized, n => n instanceof Pane, [])[0];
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
            openHistory(jarvisConsole);
            calls.length = 0;
            return shell;
        }
        function taskRow(id) {
            return collect(jarvisConsole, n => n instanceof MessageRow && n.visible && n.kind === "task" && n.row.id === id, [])[0];
        }
        // The list's own scroll stop, before its rows in Tab's order.
        function tasksList() {
            return collect(jarvisConsole, n => n instanceof ScrollArea && n.keyboardScroll && n.fadeExtent !== undefined, [])[0].focusProxy;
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

        function test_blocked_chat_runs_the_step_data() {
            return [
                { tag: "model", key: "setupModel", route: "status" },
                { tag: "model without a home", key: "setupModel", route: "status", cause: "no-home" },
                { tag: "model during microphone check", key: "setupModel", route: "status", check: "info" },
                { tag: "model after failed microphone check", key: "setupModel", route: "status", check: "danger" },
                { tag: "voice with a forwarding problem", key: "setupVoice", route: "status", cause: "not-set-up" },
                { tag: "home", key: "setupHome", route: "status", cause: "not-set-up" },
                { tag: "unavailable route", key: "setupHome", route: "tui", cause: "not-set-up" },
                { tag: "no folder", key: "setupHome", route: "page", cause: "no-home" }
            ];
        }
        function test_blocked_chat_runs_the_step(data) {
            const values = root.values({ gate: { kind: "down", reason: "unconfigured" } });
            if (data.cause) values.mainReach = { kind: "unavailable", host: "", cause: data.cause };
            const shell = root.shellWith(values);
            if (data.cause === "not-set-up") shell.settings.home = "~/fixture";
            const calls = [];
            shell.surfaces.openPage = (page, tab) => { calls.push(["page", page, tab]); return "ok"; };
            shell.tui = { run: name => { calls.push(["tui", name]); return "ok"; } };
            shell.status.act = key => { calls.push(["status", key]); return "ok"; };
            const value = data.route === "status" ? { tone: "warning", text: "Not set up", action: "setup" }
                : { tone: "ok", text: "Done" };
            values[data.key] = value;
            shell.status.rows = [{ key: data.key, label: "Step", type: "state", setup: "required", report: "reported",
                value: value, tone: value.tone === "ok" ? "success" : "warning", hint: "", aside: null, link: null,
                action: { offered: true, label: "Set up", tui: "setup-home", icon: "", tone: "" } }];
            if (data.check) {
                values.setupVoice = { tone: data.check, text: "Check", action: "check" };
                shell.status.rows.unshift({ key: "setupVoice", label: "Voice", type: "state", setup: "required",
                    report: "reported", value: values.setupVoice, tone: data.check, hint: "", aside: null, link: null,
                    action: { offered: true, label: "Check microphone", tui: "check-microphone", icon: "", tone: "" } });
            }
            if (data.cause === "no-home" && data.key !== "setupHome") {
                values.setupHome = { tone: "info", text: "No folder chosen", available: false };
                shell.status.rows.unshift({ key: "setupHome", label: "Home folder", type: "state", setup: "required",
                    report: "reported", value: values.setupHome, tone: "info", hint: "Choose a folder", aside: null, link: null, action: null });
            }
            jarvisConsole.shell = shell;
            const attention = collect(jarvisConsole, n => n instanceof NeedsAttention, [])[0];
            tryVerify(() => attention.rowOf(data.key) !== null);
            verify(attention.visible && !composerControls().entry.visible);
            hostFocuses();
            verify(focusWithin(attention));
            keyClick(Qt.Key_Return);
            const expected = data.route === "status" ? ["status", data.key] : data.route === "tui" ? ["tui", "setup-home"]
                : ["page", "vgs.jarvis", "Settings/home"];
            compare(calls, [expected]);
            const ready = root.shellWith(root.values({}));
            ready.status.requirements = [{ name: "playerctl", optional: false, state: "missing" }];
            jarvisConsole.shell = ready;
            tryVerify(() => composerControls().entry.visible && !attention.visible);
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
                { tag: "main", reach: { kind: "main" }, shown: false, warning: false, link: "" },
                { tag: "reachable", reach: { kind: "satellite", host: "cachy", reachable: true, cause: "", checkedAt: checkedAt }, shown: true, warning: false, link: "", checked: true },
                { tag: "uncontacted", reach: { kind: "satellite", host: "cachy", reachable: null, cause: "", checkedAt: null }, shown: true, warning: false, link: "" },
                { tag: "unanswered", reach: { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable", checkedAt: checkedAt }, shown: true, warning: true, link: "", checked: true },
                { tag: "setting", reach: { kind: "satellite", host: "cachy", reachable: null, cause: "setting-invalid", checkedAt: null }, shown: true, warning: true, link: "page:vgs.jarvis/Settings/jarvisMain" },
                { tag: "forward-confirm", reach: { kind: "satellite", host: "cachy", reachable: true, cause: "forward-confirm-invalid", checkedAt: checkedAt }, shown: true, warning: true, link: "" },
                { tag: "old", reach: unavailable("package-old"), shown: true, warning: true, link: "page:vgs.jarvis/Settings/setupPackage" },
                { tag: "unanswering", reach: unavailable("package-unread"), shown: true, warning: true, link: "" },
                { tag: "package", reach: unavailable("package"), shown: true, warning: true, link: "page:vgs.jarvis/Settings/sessionStart" },
                { tag: "not-set-up", reach: unavailable("not-set-up"), shown: true, warning: true, link: "page:vgs.jarvis/Settings/setupHome" },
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
            verify(warning.text.includes("Waits for your main computer") && warning.text.includes(data.cause));
        }

        function test_main_unreachable_tailscale_data() {
            return [
                { tag: "off", waiting: false, reason: "" },
                { tag: "on", waiting: true, reason: "Tailscale is on." },
                { tag: "missing", waiting: true, reason: "Tailscale is not installed." },
                { tag: "unreadable", waiting: true, reason: "Tailscale is off" },
                { tag: "plugin-disabled", waiting: true, reason: "Tailscale is turned off." }
            ];
        }
        function test_main_unreachable_tailscale(data) {
            const values = root.values(data.waiting
                ? { conversation: { kind: "active", purpose: "conversation" }, forwardWait: { kind: "waiting" } } : {});
            values.mainReach = { kind: "satellite", host: "fixture-main", reachable: false,
                cause: "main-unreachable", checkedAt: null };
            const shell = root.shellWith(values);
            const opened = [], rechecks = [];
            const connect = { key: "handoff:vgs.tailscale/connect", kind: "action", available: true, reason: "",
                open: text => { opened.push(text); return { ok: true, reason: "" }; } };
            // Handoff publishes the manifest's target even while the plugin
            // is disabled. An unavailable target's reason is only display text.
            const unavailable = Object.assign({}, connect, { available: false, reason: data.reason || "Tailscale is on." });
            tailscaleHandoff.targets = [data.reason === "" ? connect : unavailable];
            shell.handoff = tailscaleHandoff;
            shell.ipc.call = (name, arg) => {
                if (name === "recheck-main-after-tailscale") rechecks.push(arg);
                return "ok";
            };
            jarvisConsole.shell = shell;
            const warning = findChild(jarvisConsole, "mainReachNotice");
            const verifyUnavailable = () => {
                verify(warning.visible && !findChild(jarvisConsole, "mainReachLine").visible);
                compare(warning.title, "");
                const previous = data.waiting ? "Waits for your main computer · fixture-main is unreachable."
                    : "Some requests go to fixture-main. It did not answer. Requests wait here.";
                compare(warning.text, previous);
                compare(warning.firstStop, null);
            };
            if (data.reason !== "") verifyUnavailable();

            // Each case proves that a live offer changes the visible warning
            // and reaches the same explicit keyboard action in this console.
            tailscaleHandoff.targets = [connect];
            verify(warning.visible && !findChild(jarvisConsole, "mainReachLine").visible);
            compare(warning.title, data.waiting ? "Waits for your main computer" : "");
            compare(warning.text, "Tailscale is off, so requests for your main computer wait here.");
            compare(warning.linkText, "Turn on Tailscale");
            compare(opened, []);
            compare(rechecks, []);
            findChild(jarvisConsole, "settingsButton").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            verify(warning.firstStop !== null && warning.firstStop.activeFocus);
            keyClick(Qt.Key_Return);
            compare(opened, ["Turn on Tailscale"]);
            compare(rechecks, [""]);

            tailscaleHandoff.targets = [unavailable];
            verifyUnavailable();
            compare(opened.length, 1);
            compare(rechecks.length, 1);
        }
    }
}
