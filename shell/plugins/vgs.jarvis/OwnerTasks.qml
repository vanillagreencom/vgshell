import QtQuick
import qs.Commons
import qs.Ui
import "WidgetView.js" as WidgetView
import "SetupGate.js" as Gate

// The console's Owner Tasks page: what waits on the owner, what he has
// answered and what he snoozed, one section at a time in one list of rows.
// It reads the service's short rows and counts, asks the service for one
// whole text at a time, and owns the one action in flight, so TaskReply,
// the editor of a reply or a snooze, reads and sends through it. A task
// opens in place and stays open until the console closes, and a reply that
// is not sent stays with its task as long.
Column {
    id: root

    property var shell: null
    property var values: ({})
    // Whether the daemon takes actions.
    property bool ready: false
    // Whether the page, or an editor over it, is in the console's stack.
    property bool shown: false
    property string section: "open"
    onShownChanged: if (!shown) { section = "open"; sent = false; clearProblems(); }

    // The task whose Reply or Snooze asks for its page, from SOURCE, its button.
    signal editorAsked(var source)
    // The package accepted REQUEST.
    signal accepted(var request)

    readonly property string home: shell === null ? "" : shell.settings.home
    // `full` is a list that gave its room to another reading
    // (StatusPublication.OPTIONAL).
    // The status is a new copy on each of the plugin's publications, a voice
    // level's included, so the list is taken by its text: an unchanged list
    // then binds nothing again.
    readonly property string listText: values.ownerAsks === undefined ? "" : JSON.stringify(values.ownerAsks)
    readonly property var list: listText === "" ? ({ kind: "reading" }) : listText === "null" ? ({ kind: "full" }) : JSON.parse(listText)
    readonly property var sections: list.sections === undefined ? ({}) : list.sections
    readonly property var current: sections[section] === undefined ? ({ read: false, rows: [], hidden: 0 }) : sections[section]
    readonly property var trouble: list.trouble === undefined ? null : list.trouble
    readonly property int openCount: WidgetView.openTasks(values)
    readonly property int snoozedCount: values.ownerAskCounts === undefined || values.ownerAskCounts === null ? 0 : values.ownerAskCounts.snoozed
    readonly property var sectionKeys: ["open", "answered", "snoozed"]
    readonly property var sectionNames: ["Open" + (openCount > 0 ? " " + openCount : ""), "Answered", "Snoozed" + (snoozedCount > 0 ? " " + snoozedCount : "")]

    readonly property string operationText: values.ownerAskAnswer === undefined || values.ownerAskAnswer === null
        || values.ownerAskAnswer.home !== home ? "null" : JSON.stringify(values.ownerAskAnswer)
    readonly property var operation: JSON.parse(operationText)
    readonly property string operationKey: operation === null ? "" : operation.kind + ":" + operation.request.requestId
    readonly property bool pending: operation !== null && (operation.kind === "first-pending" || operation.kind === "retry-pending")
    // An action Jarvis has not confirmed, waiting for the owner's Send again.
    readonly property bool unconfirmed: operation !== null && operation.kind === "unknown"
    // A refusal's own cause is the package's, in its words, and goes to the
    // log. The daemon reads the list again after every action, so what the
    // owner needs is whether the task is still there to act on.
    readonly property string outcome: operation === null || operation.kind !== "not-sent" && operation.kind !== "answered" ? ""
        : operation.kind === "not-sent" ? "The action was not sent. Try again."
        : operation.result.kind === "accepted" ? "" : operation.result.kind === "not-sent" ? operation.result.cause
        : operation.result.state === null || operation.result.state === "closed" ? "This task is already closed."
        : "The list changed, so nothing was sent. Try again."
    // The last action changed the list, and the rows still carry the reading
    // before it, which the package refuses.
    readonly property bool settling: list.settling === true
    readonly property string busyReason: pending ? "Wait for your last action to finish." : unconfirmed ? "Send your last action again first."
        : !ready ? "Wait for Jarvis to be ready." : settling ? "The list is loading." : ""

    readonly property bool locked: shell === null || shell.session === undefined || shell.session.locked !== false

    property string problem: ""
    // What the page waits for: an unlocked session, a ready Jarvis or a
    // task's next reading. It goes with its cause (followTexts).
    property string waitProblem: ""
    // What a link's launch left, apart from the action's own problem, so
    // opening a link neither clears nor hides a reply that did not go.
    property string linkProblem: ""
    readonly property string problemText: [problem, waitProblem, linkProblem].filter(line => line !== "").join(" ")
    // Whether the last reply was sent from its page, said until the page closes.
    property bool sent: false
    // The whole text of each opened task by id, { revision, text }.
    property var opened: ({})
    property var drafts: ({})
    // The task on the Reply or Snooze page: { action, id, revision, asker,
    // text, changed }, `changed` once its text moved on under the owner.
    property var editing: null
    property int serial: 0

    onHomeChanged: { editing = null; drafts = ({}); opened = ({}); clearProblems(); }
    onOperationKeyChanged: {
        problem = "";
        if (operation === null || operation.kind !== "answered" || operation.result.kind !== "accepted") return;
        const request = operation.request;
        if (request.action === "reply" && drafts[request.id] === request.text) setDraft(request.id, "");
        accepted(request);
    }
    // The service refuses a text while the session is locked, so an unlock
    // asks again for one that changed meanwhile, once the service too has
    // followed the lock.
    onLockedChanged: Qt.callLater(root.followTexts)
    onReadyChanged: Qt.callLater(root.followTexts)
    onSectionsChanged: followTexts()
    // A row carries its reading's revision, so only a new one asks for the
    // texts on show again.
    function followTexts() {
        const next = {};
        let moved = false;
        for (const id in opened) {
            const row = rowOf(id);
            if (row === null && list.kind === "ready") { moved = true; continue; }
            const read = row === null || row.revision === opened[id].revision ? { ok: false } : textOf(row);
            moved = moved || read.ok;
            next[id] = read.ok ? { revision: row.revision, text: read.text } : opened[id];
        }
        if (moved) opened = next;
        const row = editing === null ? null : rowOf(editing.id);
        if (row !== null && row.revision !== editing.revision) followText();
        else if (ready && !locked) waitProblem = "";
    }
    function clearProblems() {
        problem = "";
        waitProblem = "";
        linkProblem = "";
    }

    // The console closed: the next opening starts with every task closed.
    function forget() {
        opened = ({});
        drafts = ({});
        editing = null;
        sent = false;
        clearProblems();
    }
    // A Jarvis that is not ready reads the list by itself once it is.
    function refresh() { if (shell !== null && ready) shell.ipc.call("owner-asks-refresh", ""); }
    function rowOf(id) {
        for (const key of sectionKeys) {
            const found = sections[key] === undefined ? undefined : sections[key].rows.find(row => row.id === id);
            if (found !== undefined) return found;
        }
        return null;
    }
    function refusalText(reply) {
        return reply === "refused: owner-ask=locked" ? "Unlock the screen first."
            : reply === "refused: owner-ask=changed" ? "This task changed. Try again in a moment." : "Jarvis could not open this task.";
    }
    // ROW's whole text from the service: { ok, text } or { ok, reason }.
    function textOf(row) {
        const reply = shell.ipc.call("owner-ask-text", JSON.stringify({ id: row.id, revision: row.revision }));
        return reply.indexOf("refused: ") === 0 ? { ok: false, reason: refusalText(reply) } : { ok: true, text: JSON.parse(reply).text };
    }
    // Open ROW in place; whether its whole text shows.
    function openTask(row) {
        const read = textOf(row);
        waitProblem = read.ok ? "" : read.reason;
        linkProblem = "";
        if (read.ok) opened = Object.assign({}, opened, { [row.id]: { revision: row.revision, text: read.text } });
        return read.ok;
    }
    function openPlace(row, index) {
        const reply = shell.ipc.call("owner-ask-open", JSON.stringify({ id: row.id, revision: row.revision, place: index }));
        waitProblem = reply.indexOf("refused: owner-ask=") === 0 ? refusalText(reply) : "";
        linkProblem = reply === "ok" || waitProblem !== "" ? "" : "The link could not be opened. Try again from Your tasks.";
    }
    // Whether the browser took URL, an http or https address: LinkText's
    // Markdown mode makes a link of no other.
    function openWebLink(url) {
        const taken = shell !== null && shell.run.detached(DesktopLaunch.open(url)) === "ok";
        linkProblem = taken ? "" : "The link could not be opened. Check your default browser.";
        return taken;
    }

    // One icon per place a task stands in, each its own way there.
    function placesOf(row) {
        const looks = { slack: { iconName: "vgs-slack", label: "Open in Slack" }, linear: { iconName: "vgs-linear", label: "Open in Linear" } };
        return row.places.map(kind => looks[kind] === undefined ? { iconName: "link", label: "Open link" } : looks[kind]);
    }
    // NAME as it reads inside a sentence: an overseer is a role and takes
    // "the", as in "the VGS overseer"; a name, such as Jarvis, reads alone.
    function askerInSentence(name) { return /overseer$/i.test(name) ? "the " + name : name; }
    // How long a task has waited, as its age at any length, never a clock
    // time, in the wording Timestamp gives an age, against the same minute
    // clock. A moment in the clock's current minute can lie ahead of it.
    function waited(at) {
        const seconds = Math.max(0, Math.floor((Time.now.getTime() - at) / 1000));
        return seconds < 60 ? "just now" : Duration.format(seconds, 1) + " ago";
    }
    // Mark done is offered on a Jarvis ask that is a task; a fleet approval
    // or a tracker item is an approval, never a task. An answered task still
    // takes one more reply until its asker closes it, and nothing else. Each
    // tooltip says what is sent, to whom, and what becomes of the task.
    function actionsOf(row) {
        if (row.actions === null) return [];
        const asker = askerInSentence(row.asker), answered = section === "answered";
        return [
            { id: "reply", iconName: "reply", label: "Reply", tooltip: answered ? "Add to your answer to " + asker + "." : "Send your answer to " + asker + "." },
            { id: "done", iconName: "check", label: "Mark done", tooltip: asker.charAt(0).toUpperCase() + asker.slice(1) + " is told that it is done, and confirms it." },
            { id: "later", iconName: "alarm-clock", label: "Snooze", tooltip: "Hides this until a time you choose. Nobody is told." }
        ].filter(offer => offer.id === "reply" || !answered && (offer.id === "later" || row.kind === "jarvis-ask" && row.askType === "task"))
            .map(offer => Object.assign(offer, { disabledReason: busyReason !== "" ? busyReason : row.actions[offer.id] }));
    }
    function choose(action, row, source) {
        if (busyReason !== "" || row.actions === null || row.actions[action] !== "") return;
        problem = "";
        waitProblem = "";
        sent = false;
        if (action === "done") { send(action, row, "", null); return; }
        const read = textOf(row);
        if (!read.ok) { waitProblem = read.reason; return; }
        editing = { action: action, id: row.id, revision: row.revision, asker: row.asker, text: read.text, changed: false };
        editorAsked(source);
    }
    function setDraft(id, text) {
        const next = Object.assign({}, drafts);
        if (text === "") delete next[id];
        else next[id] = text;
        drafts = next;
    }
    // Whether the text on the Reply or Snooze page is the task's own now. A
    // text that moved on shows, and the owner's draft stays.
    function followText() {
        const row = rowOf(editing.id);
        const read = row === null ? { ok: false, reason: "" } : textOf(row);
        waitProblem = read.ok ? "" : read.reason;
        if (!read.ok) return false;
        const same = read.text === editing.text;
        editing = Object.assign({}, editing, { revision: row.revision, text: read.text, changed: editing.changed || !same });
        return same;
    }
    // The page's Send: the revision is the one of this moment, for the text
    // the owner read.
    function sendEditing(text, until) {
        const row = rowOf(editing.id);
        if (busyReason !== "" || row === null) return;
        problem = "";
        if (!followText()) return;
        editing = Object.assign({}, editing, { changed: false });
        send(editing.action, row, text, until);
    }
    function send(action, row, text, until) {
        sendRequest({ action: action, id: row.id, requestId: "console:" + Date.now() + ":" + (++serial),
            expectedRevision: row.revision, text: text, until: until });
    }
    // The notice's Send again: the same held request again, or why it cannot
    // go now.
    function sendAgain() {
        if (!unconfirmed) return;
        if (locked || !ready) { waitProblem = locked ? "Unlock the screen first." : "Wait for Jarvis to be ready."; return; }
        sendRequest(operation.request);
    }
    function sendRequest(request) {
        if (shell === null || pending) return;
        const again = unconfirmed;
        const reply = shell.ipc.call("owner-ask-action", JSON.stringify(request));
        waitProblem = reply === "refused: owner-ask=locked" ? refusalText(reply) : "";
        problem = reply === "ok" || waitProblem !== "" ? ""
            : again ? "Your last action could not be sent again. It is still not confirmed." : "This could not be sent. Try again.";
    }

    // What the action in flight on ROW, a task by its id and asker, came to, for the row or the page that
    // shows the task: { tone, text, retry }, or null.
    function noticeOf(row) {
        if (row === null || operation === null || operation.request.id !== row.id) return null;
        const request = operation.request;
        if (pending) return { tone: "info", text: request.action === "reply" ? "Sending your reply…" : "Sending…", retry: false };
        const asker = askerInSentence(row.asker);
        // Jarvis's own ask: Jarvis is both the one that could not confirm and the asker.
        const own = asker === "Jarvis";
        if (unconfirmed) return { tone: "warning", retry: true, text: request.action === "reply"
                ? (own ? "Jarvis could not confirm it received your answer." : "Jarvis could not confirm your answer reached " + asker + ".")
            : request.action === "done" ? (own ? "Jarvis could not confirm it was told this is done." : "Jarvis could not confirm that " + asker + " was told it is done.")
            : "Jarvis could not confirm your snooze until " + Timestamp.text(Date.parse(request.until), Time.now.getTime()) + "." };
        return outcome === "" ? null : { tone: "danger", text: outcome, retry: false };
    }
    // The same at the top of the list, which names the task, or a reply to
    // one the list lost by the reply's own words: every section says there
    // what is not confirmed, and what a row not on show would.
    readonly property var topNotice: {
        if (operation === null) return null;
        const row = rowOf(operation.request.id);
        const notice = noticeOf(row === null ? { id: operation.request.id, asker: "the person who asked" } : row);
        if (notice === null || !notice.retry && current.rows.some(entry => entry.id === operation.request.id)) return null;
        const said = row !== null ? row.text : operation.request.text;
        return Object.assign(notice, { text: (said === "" ? "" : "“" + said + "”\n") + notice.text });
    }

    // NAMES as one phrase, "a", "a and b" or "a, b and c".
    function together(names) {
        return names.length < 2 ? names.join("") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1];
    }
    // The one line for TROUBLE: what is missing, that a read the owner asked
    // for runs, or that it failed again and when the next one comes.
    function troubleText(trouble, reading) {
        const names = together(trouble.places);
        if (reading) return "Reading " + (names === "" ? "your tasks" : names) + " again…";
        if (trouble.kind === "home") return "Set a [Home folder](page:vgs.jarvis/Settings/home) to see your tasks.";
        if (trouble.kind === "stopped") return "Jarvis stopped. This list updates when it starts again.";
        const next = " Tried at " + Gate.sessionClock(trouble.at) + ". VGS tries again every minute.";
        if (names !== "") return !trouble.again ? "Tasks from " + names + " are missing from this list."
            : names + (trouble.places.length === 1 ? " still does not answer." : " still do not answer.") + next;
        if (trouble.kind === "unread") return !trouble.again ? "Some tasks are missing from this list." : "Some tasks are still missing from this list." + next;
        return !trouble.again ? "Your tasks could not be read." : "Your tasks still could not be read." + next;
    }

    // A task's text through LinkText's Markdown mode, which draws it by the
    // shared formatted-text rule, with no mark and no address, in regular
    // weight. These three stand in TaskReply and the console too, where an
    // id of this file names nothing, so each caller hands its own.
    component TaskText: LinkText {
        role: "body"
        markdown: true
        wrapMode: Text.Wrap
    }
    // The owner's ANSWER, apart from the text above it: on the fill of his
    // own turns in Chat, under a line that says where he gave it.
    component TaskAnswer: Item {
        id: taskAnswer
        property var answer: null
        readonly property string place: answer === null ? "" : ({ slack: " in Slack", linear: " in Linear", "another-computer": " on another computer" })[answer.channel] ?? ""
        visible: answer !== null
        width: parent ? parent.width : 0
        // One group gap over the block, less the row gap its column gives.
        implicitHeight: answerBox.y + answerBox.height
        Rectangle {
            id: answerBox
            y: Theme.stack.group - Theme.row.lineGap
            width: parent.width
            height: answerLines.implicitHeight + 2 * Theme.messageRow.paddingY
            radius: Theme.card.radius
            color: Theme.color.surfaceRaised
            Column {
                id: answerLines
                x: Theme.messageRow.paddingX
                y: Theme.messageRow.paddingY
                width: Math.max(0, parent.width - 2 * x)
                spacing: Theme.row.lineGap
                Label {
                    width: parent.width
                    role: "hint"
                    color: Theme.color.textMuted
                    text: taskAnswer.answer === null ? "" : taskAnswer.answer.text === "" ? "You marked this done" : "You replied" + taskAnswer.place
                    wrapMode: Text.Wrap
                }
                Label {
                    objectName: "taskAnswer"
                    visible: text !== ""
                    width: parent.width
                    role: "body"
                    text: taskAnswer.answer === null ? "" : taskAnswer.answer.text
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }
            }
        }
    }
    // NOTICE from noticeOf, with its Send again as `activated`.
    component TaskNotice: Callout {
        property var notice: null
        visible: notice !== null
        tone: notice === null ? "info" : notice.tone
        plain: true
        text: notice === null ? "" : notice.text
        linkText: notice !== null && notice.retry ? "Send again" : ""
    }

    spacing: Theme.stack.group

    Callout {
        visible: root.list.kind === "unsupported"
        plain: true
        text: "Read and answer your tasks in your Jarvis Slack channel."
    }
    Item {
        visible: root.trouble !== null || root.list.kind === "full"
        width: parent.width
        implicitHeight: troubleNotice.implicitHeight
        Callout {
            id: troubleNotice
            objectName: "taskTrouble"
            readonly property bool retries: root.trouble === null || !root.list.reading && ["home", "stopped"].indexOf(root.trouble.kind) === -1
            tone: "warning"
            plain: root.trouble === null || root.trouble.kind !== "home"
            text: root.trouble === null ? "Your tasks cannot be shown at the moment." : root.troubleText(root.trouble, root.list.reading)
            linkText: retries ? "Try again" : ""
            onActivated: root.refresh()
            onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
        }
        // The callout's first stop is its link itself, as its text holds no
        // link then. The daemon starts no read while an action runs.
        Binding {
            target: troubleNotice.retries ? troubleNotice.firstStop : null
            property: "disabledReason"
            value: root.pending ? "Wait for your last action to finish." : root.ready ? "" : "Wait for Jarvis to be ready."
        }
        Spinner {
            description: "Reading your tasks"
            Tooltip { text: parent.description }
            visible: root.trouble !== null && root.list.reading === true
            anchors.right: parent.right
            anchors.rightMargin: Theme.callout.padding
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    Callout {
        objectName: "taskProblem"
        visible: root.problemText !== ""
        tone: "danger"
        plain: true
        text: root.problemText
    }
    TaskNotice { objectName: "taskTopNotice"; notice: root.topNotice; onActivated: root.sendAgain() }
    Callout {
        objectName: "taskSent"
        visible: root.sent && root.section === "open"
        iconName: "check"
        plain: true
        text: "Reply sent"
    }
    EmptyState {
        visible: root.current.read && root.current.rows.length === 0 && root.current.hidden === 0
        width: parent.width
        placement: "top"
        text: ({ open: "No open tasks", answered: "No answered tasks", snoozed: "No snoozed tasks" })[root.section]
    }
    GroupList {
        id: taskList
        objectName: "taskList"
        rowStyle: "entries"
        visible: root.current.rows.length > 0
        width: parent.width
        FirstView.Rows {
            // String keys keep each row through a new reading; the rows'
            // current payload stays in the list (DeviceList.qml).
            values: root.current.rows.map(row => row.id)
            Item {
                id: taskRow
                required property string modelData
                readonly property var task: root.current.rows.find(row => row.id === modelData) ?? null
                readonly property bool live: task !== null
                readonly property string whole: root.opened[modelData] === undefined ? "" : root.opened[modelData].text
                visible: live
                width: parent ? parent.width : 0
                implicitHeight: message.implicitHeight + 2 * Theme.card.padding
                height: implicitHeight
                MessageRow {
                    id: message
                    x: Theme.listItem.paddingX
                    y: Theme.card.padding
                    width: Math.max(0, parent.width - 2 * x)
                    height: implicitHeight
                    padded: false
                    // The row says how long the task has waited; the time a
                    // snoozed one returns stays in its description.
                    Accessible.description: taskRow.live && taskRow.task.until !== null ? "Returns " + Timestamp.text(Date.parse(taskRow.task.until), Time.now.getTime()) : ""
                    sender: taskRow.live ? taskRow.task.asker + ", " + root.waited(Date.parse(taskRow.task.askedAt)) : ""
                    places: taskRow.live ? root.placesOf(taskRow.task) : []
                    actions: taskRow.live ? root.actionsOf(taskRow.task) : []
                    onPlaceActivated: index => { if (taskRow.live) root.openPlace(taskRow.task, index); }
                    onActionTriggered: action => { if (taskRow.live) root.choose(action, taskRow.task, actionAt(actions.findIndex(entry => entry.id === action))); }
                    bodyComponent: Column {
                        width: parent ? parent.width : 0
                        spacing: Theme.row.lineGap
                        TaskText {
                            id: taskText
                            objectName: "taskText"
                            width: parent.width
                            onAddressActivated: url => root.openWebLink(url)
                            text: taskRow.whole !== "" ? taskRow.whole : taskRow.live ? taskRow.task.text : ""
                            trailingLink: taskRow.whole === "" && taskRow.live && taskRow.task.more ? "More" : ""
                            // More goes with its link, so the keyboard moves on
                            // to the text's own links, else the row's actions.
                            onActivated: words => {
                                if (words !== "More" || !taskRow.live) return;
                                const reason = visualFocus ? focusReason : -1;
                                if (!root.openTask(taskRow.task) || reason === -1) return;
                                Qt.callLater(() => {
                                    const next = taskText.linked ? taskText : message.actionAt(0);
                                    if (next !== null) next.forceActiveFocus(reason);
                                });
                            }
                        }
                        Label {
                            objectName: "taskStatus"
                            visible: text !== ""
                            width: parent.width
                            role: "hint"
                            color: Theme.color.textMuted
                            text: taskRow.live ? taskRow.task.status : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                        // The asker has not closed the task yet.
                        Label {
                            objectName: "taskWaits"
                            visible: text !== ""
                            width: parent.width
                            role: "hint"
                            color: Theme.color.textMuted
                            text: taskRow.live && root.section === "answered" && taskRow.task.actions !== null ? "Waiting for " + root.askerInSentence(taskRow.task.asker) : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                        TaskAnswer { answer: taskRow.live ? taskRow.task.answer : null }
                        // One group gap over it, as over the answer.
                        Item {
                            readonly property var own: root.noticeOf(taskRow.task)
                            visible: own !== null && !own.retry
                            width: parent.width
                            implicitHeight: rowNotice.y + rowNotice.height
                            TaskNotice {
                                id: rowNotice
                                y: Theme.stack.group - Theme.row.lineGap
                                notice: parent.own !== null && !parent.own.retry ? parent.own : null
                            }
                        }
                    }
                }
            }
        }
    }
    // The section's own walk still runs: it can already show the tasks that
    // wait for their asker, and the rest comes under them.
    Row {
        objectName: "taskReading"
        visible: !root.current.read && (root.trouble === null || root.trouble.kind === "unread") && ["ready", "reading"].indexOf(root.list.kind) !== -1
        spacing: Theme.stack.inline
        Spinner { anchors.verticalCenter: parent.verticalCenter }
        Label { role: "hint"; color: Theme.color.textMuted; text: "Loading your tasks…" }
    }
    Label {
        objectName: "taskHidden"
        visible: root.current.hidden > 0
        width: parent.width
        role: "hint"
        color: Theme.color.textMuted
        text: root.current.hidden === 1 ? "1 more task is not shown" : root.current.hidden + " more tasks are not shown"
        wrapMode: Text.Wrap
    }
    Label {
        objectName: "taskOlder"
        visible: root.section === "answered" && root.list.older === true
        width: parent.width
        role: "hint"
        color: Theme.color.textMuted
        text: "Update Jarvis to see older answers"
        wrapMode: Text.Wrap
    }
}
