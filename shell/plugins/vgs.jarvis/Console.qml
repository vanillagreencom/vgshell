import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.Commons
import qs.Ui
import "Session.js" as Session
import "WidgetView.js" as WidgetView
import "SetupGate.js" as Gate
import "History.js" as History
import "Conversation.js" as Conversation
import "Composer.js" as Composer
import "AccountProviders.js" as Providers

// Jarvis console: a keyboard-first chat window. It asks the service through
// IPC, reads the service's bounded conversation status, and never owns the
// daemon or a transcript store. Chat fills the window: the conversation
// over one message box with the model and effort at its left and Send, or
// Stop while Jarvis works, at its right. The header holds the title, one
// status chip, History, Needs you with its count, New conversation, More
// and Settings. History and Needs you each open as a SidePanel over Chat,
// one at a time, since the panel's scrim covers the header.
FocusScope {
    id: root

    property var shell: null
    property var payload: ({})
    property string problem: ""
    property Item initialFocus: readingHistory ? backToCurrent : composerFocus
    readonly property var screen: shell === null ? null : shell.screens.current
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var detail: values.detail === undefined ? null : values.detail
    readonly property var state: detail === null || detail.state === undefined ? null : detail.state
    // The panel over Chat: "", "history" or "needs".
    property string panel: ""
    onPanelChanged: problem = ""
    readonly property var asksState: values.ownerAsks === undefined ? ({ kind: "reading" }) : values.ownerAsks === null
        ? ({ kind: "unavailable", cause: "The ask page is unavailable because the console is full. Refresh to read it again." }) : values.ownerAsks
    readonly property bool asksReady: asksState.kind === "ready"
    readonly property var activeAsks: asksReady ? asksState.active : []
    readonly property var snoozedAsks: asksReady ? asksState.snoozed : []
    readonly property var askOperation: values.ownerAskAnswer === undefined || values.ownerAskAnswer === null
        || values.ownerAskAnswer.home !== currentHome ? null : values.ownerAskAnswer
    // PluginStatus.valuesOf copies the operation on every status publication.
    // Key the notice reset by request and phase so unrelated status leaves it alone.
    readonly property string askOperationKey: askOperation === null ? "" : askOperation.kind + ":" + askOperation.request.requestId
    readonly property var askAnswer: askOperation !== null && askOperation.kind === "answered" ? askOperation.result : null
    property bool snoozedExpanded: false
    property string askProblem: ""
    property string askPageProblem: ""
    // What an ask link's launch left, apart from the action's own notice,
    // so opening a link neither clears nor hides an unsent reply's.
    property string askLinkProblem: ""
    readonly property string pendingAsk: askOperation !== null && (askOperation.kind === "first-pending" || askOperation.kind === "retry-pending")
        ? askOperation.request.requestId : ""
    readonly property var unconfirmedRequest: askOperation !== null && (askOperation.kind === "unknown" || askOperation.kind === "retry-pending")
        ? askOperation.request : null
    // An action Jarvis has not confirmed, waiting for the person's Send again.
    readonly property bool askUnconfirmed: askOperation !== null && askOperation.kind === "unknown"
    readonly property string askOutcome: askOperation === null ? "" : askOperation.kind === "not-sent" ? "The action was not sent. Try again."
        : askAnswer !== null && askAnswer.kind !== "accepted" ? askAnswer.cause : ""
    readonly property string askRecoveryText: askOperation === null || (pendingAsk === "" && unconfirmedRequest === null) ? ""
        : recoveryText(askOperation.request, pendingAsk !== "")
    readonly property string askRetryReason: pendingAsk !== "" ? "Wait for the current ask action to finish."
        : shell === null || state === null ? "Wait for Jarvis to be ready."
        : shell.session === undefined || shell.session.locked !== false ? "Unlock your session before answering an ask." : ""
    property int askSerial: 0
    property var editingAsk: null
    property string editingHome: ""
    property string editingAction: ""
    property Item returnAskFocus: null
    property bool unreadDetailsOpen: false
    property var unreadReturn: null
    // Each unread source summary once, in its first place, a repeated one
    // with its count: a package can name one source many times.
    readonly property var unreadLines: {
        const unread = asksReady && Array.isArray(asksState.unread) ? asksState.unread : [];
        const order = [];
        const counts = Object.create(null);
        for (const source of unread) {
            if (counts[source] === undefined) { order.push(source); counts[source] = 0; }
            counts[source]++;
        }
        return order.map(source => counts[source] > 1 ? source + " (" + counts[source] + " times)" : source);
    }
    onUnreadLinesChanged: if (unreadLines.length === 0) closeUnreadDetails()
    property string historyQuery: ""
    // The History filter's choice, an index of historyKinds.
    property int historyType: 0
    readonly property var historyKinds: ["all", "conversation", "task", "problem", "answered"]
    property string selectedSession: ""
    property string forwardedAnswer: ""
    readonly property var allSessions: Conversation.sessions(conversation)
    readonly property var openedSession: allSessions.find(row => row.id === selectedSession) || null
    // Chat shows an earlier conversation or a forwarded answer, read-only,
    // in place of the live conversation and its message box.
    readonly property bool readingHistory: selectedSession !== "" || forwardedAnswer !== ""
    readonly property string currentHome: shell === null ? "" : shell.settings.home
    onCurrentHomeChanged: { editingAsk = null; askProblem = ""; askPageProblem = ""; askLinkProblem = ""; }
    // The service's record of the replies the package accepted (Service.qml
    // recordOwnerAskReply), for this home alone, newest first.
    readonly property var answeredRows: History.answered(values.ownerAsksAnswered, currentHome)
    // History's one list, computed only while its panel shows, so a
    // conversation's partials rebuild nothing behind Chat. The panel keeps
    // drawing while it closes, and so keeps its rows.
    readonly property var historyEntries: historyPanel.visible ? History.entries({ sessions: allSessions,
        tasks: Array.isArray(values.taskList) ? values.taskList : [], problems: auditRows, answered: answeredRows },
        historyQuery, historyKinds[historyType]) : []
    readonly property var historyGroups: History.groups(historyEntries, Time.now.getTime())
    readonly property var historyByKey: {
        const byKey = {};
        for (const entry of historyEntries) byKey[entry.key] = entry;
        return byKey;
    }
    readonly property string historyEmpty: historyQuery.trim() !== "" ? "Nothing matches your search"
        : ["Nothing in history yet", "No conversations yet", "No coding tasks", "No recent failures", "No answered questions yet"][historyType]
    // The active asks still on the person: the bar's count
    // (WidgetView.asksNeedingYou) less the loaded active rows the person
    // replied to, which the snapshot does not mark.
    readonly property int needsYouCount: Math.max(0, WidgetView.asksNeedingYou(asksState)
        - activeAsks.filter(row => row.state !== "checking" && repliedText(row) !== "").length)
    // Whether the operation's ask draws a card now; an action on an ask
    // off this page keeps its notice at the list's top.
    readonly property bool askOnPage: askOperation !== null
        && activeAsks.concat(snoozedExpanded ? snoozedAsks : []).some(row => row.id === askOperation.request.id)
    onAskOperationKeyChanged: {
        askProblem = "";
        askPageProblem = "";
        if (askOperation !== null && askOperation.kind === "answered" && askOperation.result.kind === "accepted"
                && editingAsk !== null && editingAsk.id === askOperation.request.id && editingAsk.revision === askOperation.request.expectedRevision
                && editingAction === askOperation.request.action && (editingAction === "reply" ? replyField.text === askOperation.request.text
                    : laterInstant() === askOperation.request.until))
            closeAskEditor();
    }

    function refreshAsks() {
        if (shell === null) return;
        const reply = shell.ipc.call("owner-asks-refresh", "");
        askProblem = reply !== "ok" ? "Jarvis is not ready to refresh your asks." : "";
        askPageProblem = "";
    }
    function askPage(view, first) {
        if (!asksReady || shell === null) return;
        const cursor = first ? null : asksState[view + "NextCursor"];
        const reply = shell.ipc.call("owner-asks-page", JSON.stringify({ view: view, cursor: cursor, expectedRevision: asksState.revision }));
        askPageProblem = reply === "ok" ? "" : "This page changed. Press Refresh to start again.";
    }
    // Mark done is offered on a Jarvis ask that is a task, until it was
    // sent; a row without a type is a decision, and a fleet approval or a
    // tracker item is an approval, never a task. A card that waits on its
    // asker offers no Snooze, and its Reply adds to the answer. Each
    // tooltip says what is sent, to whom, and what becomes of the card.
    function askActions(row) {
        const asker = askerInSentence(row.askedBy.name);
        const waiting = askWaiting(row);
        return [
            { id: "reply", iconName: "reply", label: "Reply", tooltip: waiting ? "Add to your answer to " + asker + "." : "Send your answer to " + asker + "." },
            { id: "done", iconName: "check", label: "Mark done", tooltip: "Tell " + asker + " it is done. The question closes once they confirm it." },
            { id: "later", iconName: "clock", label: "Snooze", tooltip: "Hide this question until a time you choose. Nothing is sent." }
        ].filter(offer => offer.id === "reply"
            || offer.id === "done" && row.kind === "jarvis-ask" && row.askType === "task" && row.state !== "checking"
            || offer.id === "later" && !waiting).map(offer => Object.assign(offer, {
            disabledReason: pendingAsk !== "" ? "Wait for the current ask action to finish."
                : unconfirmedRequest !== null ? "Send your previous action again first."
                : row.actions[offer.id].allowed ? "" : row.actions[offer.id].reason }));
    }
    // The places an unread source summary names, each once in first order:
    // a route reads "ssh:USER@HOST · operation · cause", whose place is its
    // host, and any other route is this computer's own; a summary with no
    // route, such as "3 more unread sources", names none.
    function unreadPlaces(unread) {
        const places = [];
        for (const source of unread) {
            const parts = String(source).split(" · ");
            if (parts.length < 2) continue;
            const place = parts[0].startsWith("ssh:") ? parts[0].slice(4).split("@").pop() : "this computer";
            if (place !== "" && places.indexOf(place) === -1) places.push(place);
        }
        return places;
    }
    function unreadText(places) {
        if (places.length === 0) return "Some questions could not be loaded, so this list may be incomplete.";
        const named = places.length === 1 ? places[0] : places.slice(0, -1).join(", ") + " and " + places[places.length - 1];
        return "Questions from " + named + " could not be loaded, so this list may be incomplete.";
    }
    function askSource(row) { return row.link === null ? "" : "Open " + row.link.label; }
    // The reply request the package accepted in the current operation, or
    // null. It reads askOperation alone: askAnswer, a binding of its own,
    // can still hold the last operation's result when the key's handler runs.
    function acceptedReply() {
        return askOperation !== null && askOperation.kind === "answered" && askOperation.result.kind === "accepted"
            && askOperation.request.action === "reply" ? askOperation.request : null;
    }
    // The reply the person sent to ROW, or "": the accepted operation
    // itself, which keeps the newest reply whole, or else the service's
    // record of an earlier one, which keeps its first 500 characters.
    function repliedText(row) {
        const reply = acceptedReply();
        if (reply !== null && reply.id === row.id) return reply.text;
        const recorded = answeredRows.find(entry => entry.id === row.id);
        return recorded === undefined ? "" : recorded.text;
    }
    // NAME as it reads inside a sentence: an overseer is a role and takes
    // "the", as in "the VGS overseer"; a name, such as Jarvis, reads alone.
    function askerInSentence(name) { return /overseer$/i.test(name) ? "the " + name : name; }
    // The active asks in the package's order, those still on the person
    // first and those that wait on their asker after them.
    readonly property var orderedActiveAsks: activeAsks.filter(row => !askWaiting(row)).concat(activeAsks.filter(row => askWaiting(row)))
    // A checking row, or one the person replied to, waits for its asker.
    function askWaiting(row) { return row.state === "checking" || row.state !== "snoozed" && repliedText(row) !== ""; }
    // The action notice ROW's card shows: sending, unconfirmed with Send
    // again, or refused or not sent; null for another ask or while the
    // editor, which shows its own, is open.
    function askNotice(row) {
        if (row === null || askOperation === null || askOperation.request.id !== row.id || editingAsk !== null) return null;
        const request = askOperation.request;
        if (pendingAsk !== "") return { tone: "info", text: request.action === "reply" ? "Sending your reply…" : "Sending…", retry: false };
        const asker = askerInSentence(row.askedBy.name);
        // Jarvis's own ask: Jarvis is both the one that could not confirm and the asker.
        const own = asker === "Jarvis";
        if (askUnconfirmed) return { tone: "warning", retry: true, text: request.action === "reply"
                ? (own ? "Jarvis could not confirm it received your answer." : "Jarvis could not confirm your answer reached " + asker + ".")
            : request.action === "done" ? (own ? "Jarvis could not confirm it was told this is done." : "Jarvis could not confirm that " + asker + " was told it is done.")
            : "Jarvis could not confirm your snooze until " + when(Date.parse(request.until)) + "." };
        return askOutcome === "" ? null : { tone: "danger", text: askOutcome, retry: false };
    }
    // The details open over the console from the control that asked for
    // them, Details, and close back to it with the reason it had.
    function openUnreadDetails() {
        const focused = root.Window.activeFocusItem;
        unreadReturn = focused === null ? null : { item: focused, reason: "focusReason" in focused ? focused.focusReason : Qt.OtherFocusReason };
        unreadDetailsOpen = true;
        Qt.callLater(() => unreadDialog.forceActiveFocus(Qt.OtherFocusReason));
    }
    function closeUnreadDetails() {
        if (!unreadDetailsOpen) return;
        unreadDetailsOpen = false;
        const back = unreadReturn;
        unreadReturn = null;
        Qt.callLater(() => {
            if (back !== null && back.item.visible) back.item.forceActiveFocus(back.reason);
            else if (root.panel === "needs" && root.asksBody !== null) root.asksBody.forceActiveFocus(Qt.OtherFocusReason);
        });
    }
    function chooseAsk(action, row, source) {
        if (pendingAsk !== "" || unconfirmedRequest !== null || !row.actions[action].allowed) return;
        askProblem = "";
        askPageProblem = "";
        askLinkProblem = "";
        returnAskFocus = source;
        if (action === "done") { sendAsk(action, row, "", null); return; }
        editingAsk = row;
        editingHome = asksState.homeId;
        editingAction = action;
        replyField.text = "";
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        laterDate.date = laterDate.stamp(tomorrow.getFullYear(), tomorrow.getMonth() + 1, tomorrow.getDate());
        laterTime.currentIndex = 0;
        Qt.callLater(() => askDialog.forceActiveFocus(Qt.OtherFocusReason));
    }
    function closeAskEditor() {
        if (editingAsk === null) return;
        editingAsk = null;
        Qt.callLater(() => {
            if (returnAskFocus !== null && returnAskFocus.visible) returnAskFocus.forceActiveFocus(Qt.OtherFocusReason);
            else if (root.panel === "needs" && root.asksBody !== null) root.asksBody.forceActiveFocus(Qt.OtherFocusReason);
        });
    }
    function laterInstant() {
        const date = laterDate.parse(laterDate.displayText);
        if (date === null) return null;
        return new Date(date.y, date.m - 1, date.d, [9, 12, 17][laterTime.currentIndex]).toISOString();
    }
    function editorReason() {
        if (unconfirmedRequest !== null) return "Close this dialog and send your previous action again.";
        if (editingAsk === null || !asksReady || asksState.homeId !== editingHome) return "This ask changed. Close this dialog and refresh.";
        if (pendingAsk !== "") return "Wait for the current ask action to finish.";
        if (editingAction === "reply") return replyField.text.trim() === "" ? "Write your reply first."
            : /[\x00-\x09\x0b-\x1f\x7f]/.test(replyField.text) ? "Remove control characters from your reply."
            : replyField.text.length > 4096 ? "Use up to 4,096 characters in your reply." : "";
        const until = laterInstant();
        return until === null ? "A return date is required." : Date.parse(until) <= Date.now() ? "The return date and time must be in the future." : "";
    }
    function submitAskEditor() {
        if (editorReason() !== "") return;
        sendAsk(editingAction, editingAsk, editingAction === "reply" ? replyField.text : "", editingAction === "later" ? laterInstant() : null);
    }
    function sendAsk(action, row, text, until) {
        if (shell === null || !asksReady || pendingAsk !== "" || unconfirmedRequest !== null) return;
        const requestId = "console:" + Date.now() + ":" + (++askSerial);
        const request = { action: action, id: row.id,
            requestId: requestId, expectedRevision: row.revision, text: text, until: until };
        sendAskRequest(request);
    }
    // The recovery notice's Send again: the same held request again, or why
    // it cannot go now.
    function retryAsk() {
        if (unconfirmedRequest === null) return;
        askPageProblem = "";
        if (askRetryReason !== "") { askProblem = askRetryReason; return; }
        sendAskRequest(unconfirmedRequest);
    }
    function sendAskRequest(request) {
        if (shell === null || pendingAsk !== "") return;
        const reply = shell.ipc.call("owner-ask-action", JSON.stringify(request));
        if (reply !== "ok") askProblem = unconfirmedRequest === null ? "This ask could not be sent. Refresh before trying again."
            : "Your previous action could not be sent again. It is still unconfirmed.";
    }
    // An ask's own link and each link of its question open through here.
    // URL is an http or https address: JarvisProtocol refuses any other
    // for an ask's own link, and LinkText's Markdown mode makes a link of
    // no other in a question.
    function openAskLink(url) {
        askLinkProblem = openWebLink(url) ? "" : "The link could not be opened.";
    }
    // Whether the browser took URL, an http or https address: LinkText's
    // Markdown mode makes a link of no other.
    function openWebLink(url) {
        return shell !== null && shell.run.detached(DesktopLaunch.open(url)) === "ok";
    }
    // A time in the shell's one wording, against the shared minute clock,
    // so a recent one reads as its age. A snooze names its return in a
    // sentence and a snoozed ask in its description.
    function when(at) { return Timestamp.text(at, Time.now.getTime()); }
    // How long an ask has waited, as its age at any length, never a clock
    // time, in the wording Timestamp gives an age, against the same minute
    // clock. A moment in the clock's current minute can lie ahead of it.
    function waited(at) {
        const seconds = Math.max(0, Math.floor((Time.now.getTime() - at) / 1000));
        return seconds < 60 ? "just now" : Duration.format(seconds, 1) + " ago";
    }
    // Whether QUESTION goes on past its first line.
    function askContinues(question) {
        return question.split(/[\r\n\u2028\u2029]/).slice(1).some(line => line.trim() !== "");
    }
    // An ask's question through LinkText's Markdown mode, which draws it
    // formatted, with no mark and no address, and its web links opening in
    // the browser. A `summary` is the first source line alone, so Markdown
    // cannot fold in the rest, with a More.. link after its last word
    // while more follows, which emits `moreActivated`.
    component AskText: LinkText {
        property string question: ""
        property bool summary: false
        readonly property bool more: summary && root.askContinues(question)
        signal moreActivated()
        markdown: true
        text: summary ? question.split(/[\r\n\u2028\u2029]/, 1)[0] : question
        trailingLink: more ? "More.." : ""
        wrapMode: Text.Wrap
        onActivated: words => { if (words === "More..") moreActivated(); }
        onAddressActivated: url => root.openAskLink(url)
    }
    // One ask card's question and instruction, in MessageRow's body.
    // Closed, the card shows the question's first line; open, the whole
    // question with Show less under it. CARD holds `open` and is kept per
    // ask id (ScriptModel), so an open ask stays open across a refresh. The
    // link that opened or closed it by the keys can go, so the keyboard
    // focus moves with it.
    // Accessible carries expandable and expanded, as a disclosure button's
    // state: https://doc.qt.io/qt-6/qml-qtquick-accessible.html
    component AskBody: Item {
        id: askBody
        property var card: null
        readonly property var ask: card !== null && card.live ? card.ask : null
        readonly property bool open: card !== null && card.open
        readonly property var notice: ask === null ? null : root.askNotice(ask)
        readonly property string replied: ask === null ? "" : root.repliedText(ask)
        width: parent ? parent.width : 0
        implicitHeight: body.implicitHeight
        Column {
            id: body
            width: askBody.width
            spacing: Theme.row.lineGap
            AskText {
                id: question
                width: body.width
                role: askBody.open ? "body" : "bodyStrong"
                question: askBody.ask === null ? "" : askBody.ask.what
                summary: !askBody.open
                onMoreActivated: {
                    const reason = visualFocus ? focusReason : -1;
                    askBody.card.open = true;
                    if (reason !== -1) Qt.callLater(() => less.forceActiveFocus(reason));
                }
            }
            RowAction {
                id: less
                visible: askBody.open
                text: "Show less"
                Accessible.expandable: true
                Accessible.expanded: true
                onClicked: {
                    const reason = visualFocus ? focusReason : -1;
                    askBody.card.open = false;
                    // The rebuilt summary selects its first link, which can be
                    // a web link, so More.., the last link and the only one
                    // with no address, takes the selection.
                    if (reason !== -1) Qt.callLater(() => {
                        const more = question.links.length - 1;
                        if (more >= 0 && question.links[more].url === "") question.currentLink = more;
                        question.forceActiveFocus(reason);
                    });
                }
            }
            Label {
                visible: text !== ""
                width: parent.width
                role: "body"
                // The waiting badge already says what a package's line says
                // of a card that waits on its asker.
                text: askBody.ask === null || askBody.ask.statusText === undefined || root.askWaiting(askBody.ask) ? "" : askBody.ask.statusText
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            Label {
                visible: askBody.replied !== ""
                width: parent.width
                role: "body"
                text: visible ? "You replied: " + askBody.replied : ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            Callout {
                objectName: "askCardNotice"
                visible: askBody.notice !== null
                tone: visible ? askBody.notice.tone : "info"
                plain: true
                text: visible ? askBody.notice.text : ""
                linkText: visible && askBody.notice.retry ? "Send again" : ""
                onActivated: root.retryAsk()
            }
        }
    }
    // The one sentence for the ask and the action a pending or unconfirmed
    // REQUEST holds: what is being sent, or what Jarvis has not confirmed,
    // which the notice's Send again repeats. An ask off the current page
    // keeps its action without its words.
    function recoveryText(request, sending) {
        const ask = activeAsks.concat(snoozedAsks).find(row => row.id === request.id);
        const what = ask === undefined ? "an ask not on this page" : "“" + ask.what + "”";
        if (request.action === "reply")
            return sending ? "Sending your reply “" + request.text + "” to " + what + "."
                : "Jarvis has not confirmed your reply “" + request.text + "” to " + what + ".";
        if (request.action === "done")
            return sending ? "Jarvis is checking that " + what + " is done." : "Jarvis has not confirmed that " + what + " is done.";
        const until = when(Date.parse(request.until));
        return sending ? "Snoozing " + what + " until " + until + "." : "Jarvis has not confirmed your snooze of " + what + " until " + until + ".";
    }
    // A card's badge names a state alone: waiting on its asker, or snoozed.
    function askState(row) { return askWaiting(row) ? "Waiting for " + askerInSentence(row.askedBy.name) : row.state === "snoozed" ? "Snoozed" : ""; }
    // A problem's link: its Settings page, or Ask Jarvis again, which takes
    // the person to the live conversation's message box before History
    // closes, so the panel gives the focus to no one else.
    function problemAction(row) {
        if (row.settings) { root.shell.surfaces.openPage("vgs.jarvis", "Settings"); return; }
        selectedSession = "";
        forwardedAnswer = "";
        root.composerFocus.forceActiveFocus(Qt.TabFocusReason);
        panel = "";
    }

    readonly property var auditRows: Array.isArray(values.auditFailures) ? values.auditFailures.slice().reverse() : []
    property bool composerRegistered: false
    onShellChanged: {
        if (shell === null || composerRegistered) return;
        composerRegistered = true;
        shell.ipc.handle("compose-draft", text => JSON.stringify(acceptDraft(text)));
    }
    readonly property var refusal: Session.sayRefusal(state)
    readonly property var conversation: Array.isArray(values.conversation) ? values.conversation : []
    readonly property var memoryInbox: Array.isArray(values.memoryInbox) ? values.memoryInbox : []
    readonly property string livePartial: state !== null && state.turn.kind === "collecting" ? state.turn.partial : ""
    readonly property var transcriptRows: rows()
    readonly property var messageLimit: Gate.messageLimit(Session.TRANSCRIPT_CHARS)
    readonly property string historyLimit: "History keeps the newest 20 failures and the last 20 questions you answered here.\n"
        + "Answered questions clear when VGS restarts, Jarvis turns off or you change your Home folder.\n"
        + "You answer most questions in Slack, so until the Jarvis package keeps answered questions, this list shows only a small part of them.\n"
        + "Search and the filter use only these records."
    // A duplex voice takes no typed message (Session.sayRefusal): the
    // message box stays, locked, under one notice that says how to talk.
    readonly property bool speechOnly: state !== null && state.engine.kind === "duplex"
    // Jarvis works while it thinks, waits for a confirmation, runs a task or
    // speaks: Stop then takes Send's place in the message box.
    readonly property bool working: Session.canStop(state)
    readonly property bool waitingForMain: state !== null && state.forwardWait.kind === "waiting"
    // The header's status chip: the bar widget's own state reading.
    readonly property var statusLook: WidgetView.stateView(values, Providers.cloudVoice(shell === null ? "" : shell.settings.voiceProvider))
    // The shortcut keys as people read them, the bar's own spelling.
    readonly property var spelledKeys: WidgetView.spelledKeys(shell === null ? null : shell.shortcut.keys, ShortcutLabels.shortcutText)
    // How to talk now: the sentence the Voice step and the bar say it with.
    readonly property string talkLine: Gate.talkHint(shell !== null && shell.settings.holdToTalk, spelledKeys.talk) + "."
    // Chat's first control: the message box, locked under a voice that
    // takes speech only, so the reason it gives stays in reach.
    readonly property Item composerFocus: entryField
    readonly property string speechOnlyText: speechOnlyLine(values.voiceRoute, talkLine)
    // The model and effort choices the plugin offers for the chosen sign-in
    // (Accounts.qml), each { label, value }.
    readonly property var modelChoices: Array.isArray(values.models) ? values.models : []
    // The model of modelChoices the saved setting runs, "" while it runs none.
    readonly property string modelShown: typeof values.modelShown === "string" ? values.modelShown : ""
    readonly property var effortChoices: Array.isArray(values.efforts) ? values.efforts : []

    // Qt retains active focus on an item whose branch becomes invisible:
    // Send and Stop trade places as Jarvis starts and ends work, Send goes
    // and the speech-only notice comes as typing turns off, and the notice
    // goes as it turns on. Focus on Send or Stop that went moves to the one
    // that shows, and any other, the notice's links, to the message box,
    // keeping its reason. tst_jarvis_console drives the speech-only
    // transitions.
    function keepComposerFocus() {
        const focused = root.Window.activeFocusItem;
        if (!root.activeFocus || root.panel !== "" || focused === null || focused.visible) return;
        if (!KeyNavLogic.contains(composer, focused)) return;
        const swapped = focused === sendButton || focused === stopButton;
        (swapped && stopButton.visible ? stopButton : swapped && sendButton.visible ? sendButton : entryField).forceActiveFocus(focused.focusReason);
    }
    onWorkingChanged: Qt.callLater(keepComposerFocus)
    onSpeechOnlyChanged: Qt.callLater(keepComposerFocus)

    // Tab and Backtab through the header and Chat in this order: History,
    // Needs you, New conversation, More and Settings, then Chat's first
    // control (tabStart); in the message box the text, the model, the
    // effort, then Send or Stop, and on to History. While Chat reads an
    // earlier conversation, its message box is hidden and Back to current
    // conversation is Chat's last control. Backtab runs the chain in
    // reverse: from History to Chat's last control, and from the text, or
    // Back while reading, to Settings. Each control hands its keys here
    // first (traverseKey), since Qt moves the focus along the item order at
    // the focused item when its key handlers leave Tab unaccepted, and from
    // Chat's last control that order runs on into the panels and dialogs
    // declared after the console's Pane. No KeyNavigation edge joins them:
    // an edge to the text makes Qt set the text's own Tab edge back
    // (tst_jarvis_console). An open panel holds Tab inside itself
    // (SidePanel).
    function traverse(event) {
        if (event.modifiers & Qt.ControlModifier) return false;
        const forward = event.key === Qt.Key_Tab && event.modifiers === Qt.NoModifier;
        const backward = event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab && event.modifiers === Qt.ShiftModifier;
        if (!forward && !backward) return false;
        const header = [historyButton, needsButton, newConversationButton, moreButton, settingsButton];
        const chat = readingHistory ? [backToCurrent]
            : [entryField, modelSelect, effortSelect, sendButton, stopButton].filter(control => control.visible);
        const chain = header.concat(chat);
        const at = chain.findIndex(control => control.activeFocus);
        if (at === -1) return false;
        const next = backward ? chain[(at + chain.length - 1) % chain.length]
            : at === header.length - 1 ? tabStart() : chain[(at + 1) % chain.length];
        next.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        return true;
    }
    function traverseKey(event) { if (traverse(event)) event.accepted = true; }
    // Chat's first control: the first visible notice link, else Back to
    // current conversation while reading, else the message box. Qt's item
    // order walks on from a notice to Back or the message box.
    function tabStart() {
        const notice = [signInNotice, reachNotice].concat(readingHistory ? [] : [speechNotice])
            .find(item => item.visible && item.firstStop !== null);
        return notice !== undefined ? notice.firstStop : readingHistory ? backToCurrent : root.composerFocus;
    }

    // A change of model or effort ends the conversation, so the console asks
    // first (choiceDialog); CONTROL, the select, takes the focus back. The
    // entry it shows already (choiceIndex: the saved choice, or what an
    // unset model or effort runs) changes nothing.
    property var pendingChoice: null
    function askChoice(key, choices, index, control) {
        const choice = choices[index];
        if (choice === undefined || shell === null || index === choiceIndex(key, choices)) return;
        pendingChoice = { key: key, value: choice.value, label: choice.label, control: control,
            reason: control.visualFocus ? Qt.TabFocusReason : Qt.MouseFocusReason };
        Qt.callLater(() => choiceDialog.forceActiveFocus(Qt.OtherFocusReason));
    }
    function closeChoice(confirmed) {
        const choice = pendingChoice;
        if (choice === null) return;
        pendingChoice = null;
        if (confirmed) {
            const reply = shell.configure.set(choice.key, choice.value);
            if (reply !== "ok") {
                problem = choice.key === "model" ? "Jarvis did not change the AI model." : "Jarvis did not change the effort.";
                console.warn("jarvis console: " + choice.key + " " + reply);
            }
        }
        Qt.callLater(() => { if (choice.control.visible) choice.control.forceActiveFocus(choice.reason); });
    }
    // The entry of CHOICES that KEY shows: for the model, the one
    // `modelShown` names (AccountProviders.modelChoice `shown`), none where
    // it names no entry; for the effort, the saved level, the first one
    // offered while it is unset (AccountProviders.effortOffers).
    function choiceIndex(key, choices) {
        const value = key === "model" ? modelShown : shell === null ? "" : shell.settings.effort;
        const at = choices.findIndex(choice => choice.value === value);
        return at === -1 && value === "" && key === "effort" ? 0 : at;
    }

    // A summons or a handoff puts the person back in the console's body,
    // so it closes the console's dialogs: a message box under one still
    // takes Return.
    function closeDialogs() {
        editingAsk = null;
        pendingChoice = null;
    }

    // History on its Problems filter, every record in it shown, its search
    // field focused (SidePanel initialFocus). A panel that was open closes
    // first and gives the focus back to its opener, so the control holding
    // the focus after that, never a hidden card, is the one History returns
    // it to.
    function openProblems() {
        problem = "";
        closeDialogs();
        askProblem = "";
        askPageProblem = "";
        panel = "";
        Qt.callLater(() => {
            historySearch.text = "";
            historyType = historyKinds.indexOf("problem");
            panel = "history";
        });
    }

    function open(payloadJson) {
        payload = payloadJson ? JSON.parse(payloadJson) : {};
        choicesShown(true);
        selectedSession = "";
        forwardedAnswer = "";
        // The restart notice's action opens the Problems list (Service.qml).
        if (payload.problems === true) {
            openProblems();
            return;
        }
        // A summons puts the person back in Chat.
        panel = "";
        if (typeof payload.forwardedAnswer === "string" && payload.forwardedAnswer !== "") {
            closeDialogs();
            forwardedAnswer = payload.forwardedAnswer;
            Qt.callLater(() => backToCurrent.forceActiveFocus(Qt.OtherFocusReason));
            return;
        }
        if (payload.text !== undefined) {
            const result = acceptDraft(payload.text);
            if (!result.ok) throw new Error("draft=refused");
        }
        problem = "";
        closeDialogs();
        askProblem = "";
        askPageProblem = "";
        refreshAsks();
        Qt.callLater(() => root.composerFocus.forceActiveFocus());
        // An open from Jarvis's reply card names its answer.
        placeAt(payload.answer === undefined ? null : payload.answer);
        Qt.callLater(() => root.keepPlace("open"));
    }
    // Where the transcript view stands: "end", at its newest row; "pending",
    // at the answer an open from Jarvis's reply card named, which waits for
    // its row's and the view's first height, since a new console opens before
    // its window maps; "held", that answer's top under the top fade band, as
    // far as the end allows, marked for `messageRow.markHold`, and placed
    // again as the window settles its height. keepPlace() puts the view
    // there on each change that can move it.
    property string placement: "end"
    property var markedAnswer: null
    Timer { id: markTimer; interval: Theme.messageRow.markHold; onTriggered: root.placeAt(null) }
    function placeAt(answer) {
        markedAnswer = answer;
        placement = answer === null ? "end" : "pending";
        if (answer === null) markTimer.stop();
    }
    function answerItem() {
        const index = markedAnswer === null ? -1 : transcriptRows.findIndex(row => WidgetView.isAnswer(row, markedAnswer));
        return index < 0 ? null : transcriptList.itemAt(index);
    }
    // TRIGGER is what moved: "open", "rows", "content" or "view". At the
    // end, a content change follows only a view already at its end, and a
    // view change moves nothing. A conversation being read holds the view.
    function keepPlace(trigger) {
        if (readingHistory) return;
        if (placement === "end") {
            if (trigger === "view" || trigger === "content" && !atEnd) return;
            followEnd();
            return;
        }
        const item = answerItem();
        const view = layout.scrollArea;
        if (item === null) {
            placeAt(null);
            followEnd();
            return;
        }
        if (placement === "pending") {
            if (!(view.height > 0) || !(item.height > 0)) return;
            placement = "held";
            markTimer.restart();
        }
        const at = item.mapToItem(view.contentItem, 0, 0);
        const top = at.y - view.clipPadding - view.fadeExtent;
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, top));
    }

    function close() { choicesShown(false); }

    // While the console shows, the service reads the sign-in's model list
    // for the model and effort choices (Accounts.qml). Its reply is not
    // read: a console that outlives its service, as one closing while the
    // plugin turns off, has no list to stop, and one that opens before the
    // service shows the saved choice alone.
    function choicesShown(shown) {
        if (shell !== null) shell.ipc.call("console-choices", shown ? "shown" : "hidden");
    }

    function acceptDraft(text) {
        // Diagnose asks before Service summons this console again. Reopening
        // clears the ask editor even when the message composer is empty.
        if (editingAsk !== null)
            return { ok: false, reason: "Finish or cancel your open ask before retrying Diagnose." };
        const result = Composer.draft(entryField.text, text, state);
        if (!result.ok) return result;
        closeDialogs();
        entryField.text = text;
        entryField.cursorPosition = 0;
        selectedSession = "";
        forwardedAnswer = "";
        panel = "";
        problem = "";
        Qt.callLater(() => entryField.forceActiveFocus(Qt.OtherFocusReason));
        return result;
    }

    // History's Open: the conversation shows in Chat, read-only, and the
    // focus moves to Back to current conversation before History closes,
    // so the panel keeps it there.
    function openSession(id) {
        selectedSession = id;
        layout.scrollArea.contentY = 0;
        backToCurrent.forceActiveFocus(Qt.TabFocusReason);
        panel = "";
    }
    // Back to the live conversation, its newest turn and its message box.
    function closeTranscript() {
        selectedSession = "";
        forwardedAnswer = "";
        Qt.callLater(() => {
            if (panel !== "" || readingHistory) return;
            root.keepPlace("open");
            root.composerFocus.forceActiveFocus(Qt.TabFocusReason);
        });
    }

    function taskState(row) {
        const words = { starting: "Starting", working: "Working", waiting: "Waiting for you",
            "reported-ok": "Done as reported", failed: "Failed", "reported-failed": "Failed",
            stopped: "Stopped", lost: "Lost", exited: "Stopped", noisy: "Task record unreadable" };
        return words[row.state];
    }

    function taskTone(row) {
        return ["failed", "reported-failed", "lost"].includes(row.state) ? "danger" : row.state === "waiting" || row.state === "noisy" ? "warning"
            : row.state === "reported-ok" ? "success" : ["starting", "working"].includes(row.state) ? "info" : "neutral";
    }

    function taskFailure(row) {
        return row.failure === null ? "" : typeof row.failure === "number" ? "Exited with code " + row.failure : String(row.failure);
    }

    // The actions ROW's own task takes, in its row: Open while its process
    // is alive, since Tasks.derive clears endedAt then and a failed turn can
    // still be alive, and Stop while it runs. A starting process has no
    // terminal to open yet.
    function taskActions(row) {
        const ready = state === null ? "Wait for Jarvis to be ready." : "";
        const actions = [];
        if (row.endedAt === null)
            actions.push({ id: "open", label: "Open", disabledReason: ready || (row.state === "starting" ? "Wait for the task's terminal to start." : "") });
        if (["starting", "working", "waiting"].includes(row.state)) actions.push({ id: "stop", label: "Stop", disabledReason: ready });
        return actions;
    }

    // ACTION on ROW's task, from SOURCE, the row's button.
    function taskAction(action, row, source) {
        const offered = taskActions(row).find(item => item.id === action);
        if (shell === null || offered === undefined || offered.disabledReason !== "") return;
        const reply = shell.ipc.call(action === "stop" ? "stop-task" : "open-task", row.id);
        problem = reply === "ok" ? "" : reply === "refused: jarvis=not-ready" ? "Jarvis is not ready"
            : action === "stop" ? "The coding task could not be stopped" : "The coding task could not be opened";
        // A stopped task's row drops its Open and Stop. Return to the list
        // before that republish removes the focused button, keeping the
        // keyboard or pointer focus reason.
        if (reply === "ok" && action === "stop") historyBody.forceActiveFocus(source === null ? Qt.OtherFocusReason : source.focusReason);
    }

    // Escape while reading returns to the live conversation; an open panel
    // takes Escape first (SidePanel).
    Keys.onEscapePressed: event => {
        if (readingHistory) closeTranscript();
        else event.accepted = false;
    }

    // The notice over the locked message box under a voice that takes
    // speech only (ROUTE, the Voice provider reading), saying how to talk
    // (TALK).
    function speechOnlyLine(route, talk) {
        const message = (route === undefined || route === null ? "This voice" : route.text) + " takes speech only.";
        const repair = PageReference.parse(talk);
        return repair.page === "" ? message + " " + talk
            : message + "\n[Set Talk key](page:" + repair.page + (repair.tab === "" ? "" : "/" + repair.tab) + ")";
    }

    // Chat's line for REACH, the daemon's reading of this computer's role
    // and the main Jarvis (Satellite.js), or "" before the first. The host
    // and the role are the Jarvis package's own setting. An
    // unavailable route links where it is fixed, as the session row's blocks do
    // (SetupGate.SESSION_BLOCKS): a missing session program to its Repair,
    // a block of the home to the Home folder. A package that is older or
    // did not answer, or a forward confirmation setting the package
    // rejects, has no fix in VGS, so its line links nothing.
    function reachText(reach) {
        if (reach === undefined || reach === null) return "";
        if (reach.kind === "main") return "This computer runs your main Jarvis.";
        if (reach.kind === "unavailable" && reach.cause === "no-home")
            return "Jarvis needs a Home folder to forward requests.\n[Set home folder](page:vgs.jarvis/Settings/home)";
        const blocked = reach.host === "" ? "Jarvis cannot forward requests: " : "Jarvis cannot forward to " + reach.host + ": ";
        if (reach.cause === "package-old")
            return blocked + "the Jarvis package in your home folder is older than the version that forwards requests. A newer Jarvis package is necessary.";
        if (reach.cause === "package-unread")
            return blocked + "the Jarvis package in your home folder did not answer as expected.";
        if (reach.cause === "package")
            return blocked + "the Jarvis package in your home folder has no session program.\n[Repair session](page:vgs.jarvis/Setup/sessionStart)";
        if (reach.cause === "not-set-up")
            return blocked + "this home folder is not a Jarvis home yet.\n[Set up home](page:vgs.jarvis/Setup/setupHome)";
        if (reach.kind === "unavailable")
            return blocked + "the Jarvis package in your [Home folder](page:vgs.jarvis/Settings/home) cannot be opened.";
        if (reach.cause === "setting-invalid")
            return "Jarvis could not read the main computer's name. Check [Jarvis main on Setup](page:vgs.jarvis/Setup/jarvisMain).";
        if (reach.cause === "forward-confirm-invalid")
            return blocked + "the Jarvis package in your home folder has a forward confirmation setting that is not on or off.";
        const destination = "Requests that need your main Jarvis go to " + reach.host + ". ";
        const checked = reach.checkedAt === null ? "" : " Checked " + Gate.sessionClock(reach.checkedAt) + ".";
        if (reach.reachable === true) return destination + "It is reachable." + checked;
        if (reach.reachable === false) return destination + "It did not answer. Requests wait here." + checked;
        return destination + "Not checked yet.";
    }

    function waitingWarning(reach) {
        if (reach.cause === "main-unreachable")
            return WidgetView.FORWARD_WAIT_TEXT + " · " + reach.host + " is unreachable.";
        if (reach.cause === "package-unread")
            return WidgetView.FORWARD_WAIT_TEXT + " · The local Jarvis package did not return its status.";
        return WidgetView.FORWARD_WAIT_TEXT + ". " + reachText(reach);
    }

    function rows() {
        const result = detail === null ? [] : conversation.filter(row => row.session === detail.conversationId);
        if (livePartial.trim() !== "") result.push({ gen: state.gen, role: "user", text: livePartial, stage: "partial" });
        return result;
    }

    function speaker(role) { return role === "user" ? "You" : "Jarvis"; }

    function refusalText(key) {
        if (key === "say-text") return "Use up to " + Gate.numberText(messageLimit.maximum) + " characters of plain text";
        return Composer.refusalText(key);
    }

    // Why Send cannot send now, or "".
    function sendReason() {
        if (shell === null || state === null) return "Wait for Jarvis to be ready.";
        if (refusal !== null) return refusalText(refusal);
        return entryField.text.trim() === "" ? "Type a message to Jarvis first." : "";
    }

    function refusalReply(reply) {
        if (reply === "refused: jarvis=not-ready") return "Jarvis is not ready";
        if (reply.indexOf("refused: say=") === 0) return refusalText(reply.slice("refused: say=".length));
        return "Jarvis did not send the message";
    }

    function expectedRefusal(reply) {
        return reply === "refused: jarvis=not-ready" || reply.indexOf("refused: say=") === 0;
    }

    function sendMessage() {
        if (shell === null || speechOnly || entryField.text.trim() === "") return;
        const reply = shell.ipc.call("say", entryField.text);
        if (reply === "ok") {
            entryField.text = "";
            problem = "";
        } else {
            problem = refusalReply(reply);
            if (!expectedRefusal(reply)) console.warn("jarvis console: " + reply);
        }
    }

    function callControl(name) {
        if (shell === null) return;
        const reply = shell.ipc.call(name, "");
        if (reply !== "ok") {
            problem = name === "close" ? "The call could not close" : "Jarvis did not stop";
            console.warn("jarvis console: " + reply);
        }
    }

    function newConversation() {
        if (shell === null) return;
        const reply = shell.ipc.call("new-conversation", "");
        problem = reply === "ok" ? "" : "Jarvis is not ready to start a new conversation";
        if (reply === "ok") {
            entryField.text = "";
            // A new conversation is Chat's: it shows, and its message box
            // takes the keys by the way New conversation was pressed.
            const reason = newConversationButton.visualFocus ? Qt.TabFocusReason : Qt.MouseFocusReason;
            selectedSession = "";
            forwardedAnswer = "";
            Qt.callLater(() => root.composerFocus.forceActiveFocus(reason));
        }
    }

    function answerMemory(kind, entry, index) {
        if (shell === null) return;
        const reply = shell.ipc.call(kind === "confirm" ? "memory-confirm" : "memory-discard",
            JSON.stringify({ id: entry.id, hash: entry.hash }));
        if (reply === "ok") {
            problem = "";
            focusAfterMemory(index);
            return;
        }
        problem = kind === "confirm" ? "Memory note not confirmed" : "Memory note not discarded";
        console.warn("jarvis console: " + reply);
    }

    function focusAfterMemory(index) {
        Qt.callLater(() => Qt.callLater(() => {
            if (root.panel !== "") return;
            const item = memoryList.itemAt(index) || memoryList.itemAt(index - 1);
            if (item !== null && item.confirmButton !== undefined) item.confirmButton.forceActiveFocus();
            else root.composerFocus.forceActiveFocus();
        }));
    }

    function originText(labels) {
        const shown = labels.filter(label => label !== "home");
        return "Sources: " + (shown.length === 0 ? "home" : shown.join(", "));
    }

    function memoryProblemText(problem) {
        if (problem === "exists") return "Not saved. The note already exists.";
        if (problem === "conflict") return "Not saved. The note changed after Jarvis read it.";
        if (problem === "link") return "Not saved. The note path contains a link.";
        if (problem === "secret") return "Not saved. The note contains a secret.";
        if (problem === "hash") return "Not saved. The pending note changed.";
        if (problem === "bootstrap") return "Not saved. Jarvis cannot rewrite " + Gate.homeReference("memory/MEMORY.md",
            { kind: values.homePath ? "ready" : "empty", path: values.homePath }, "/memory/MEMORY.md") + ".";
        if (problem === "write") return "Not saved. Jarvis could not write the note.";
        return "";
    }

    function followEnd() {
        if (readingHistory) return;
        const view = layout.scrollArea;
        view.contentY = Math.max(0, view.contentHeight - view.height);
    }

    onTranscriptRowsChanged: Qt.callLater(() => root.keepPlace("rows"))
    // A view at its end stays there while rows and memory cards lay out, so
    // the newest card shows whole; a view the user scrolled up stays put.
    property bool atEnd: true
    Connections {
        target: layout.scrollArea
        function onContentYChanged() {
            const view = layout.scrollArea;
            root.atEnd = view.contentY >= view.contentHeight - view.height - 1;
        }
        function onContentHeightChanged() { Qt.callLater(() => root.keepPlace("content")); }
        function onHeightChanged() { Qt.callLater(() => root.keepPlace("view")); }
    }
    implicitWidth: Math.floor(Math.min(Theme.size.window.width, OverlayState.room(screen).width))
    implicitHeight: Math.floor(OverlayState.windowRoom(screen).height)
    focus: true

    // The console's canvas is the sunken level, as the window host draws a
    // level while window glass is off (AppWindow.qml), so the cards, the
    // notices and the person's turns read on their low-emphasis fill; under
    // window glass the glass is the canvas.
    Rectangle {
        anchors.fill: parent
        visible: !Theme.appearanceState.hyprland.glass
        color: Theme.surface.level.sunken.background
        readonly property color hintGround: color
    }

    // The Needs you and History bodies, built once their panel shows or
    // the steps behind Chat's first frame reach them (FirstView); null
    // before.
    readonly property Item asksBody: asksBlock.item
    readonly property Item historyBody: historyBlock.item

    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        // Memory cards and a long transcript scroll inside the console, so
        // the window keeps its own height. The bubble places itself.
        maximumHeight: root.implicitHeight
        Component.onCompleted: scrollArea.keyboardScroll = true

        title: "Jarvis"
        // The status chip and the header's actions: History and Needs you,
        // which open their panels, then New conversation, More and
        // Settings. Tab reaches them before Chat's first control
        // (traverse); a window names no Settings page, so the console draws
        // its own gear to the Jarvis page. The row stands at the title
        // row's top: the slot's height is the row's own, so a place read
        // from it would feed that height back.
        titleContent: Row {
            id: headerActions
            objectName: "consoleHeader"
            anchors.right: parent.right
            spacing: Theme.stack.inline
            Badge {
                anchors.verticalCenter: parent.verticalCenter
                text: root.statusLook.statusTitle ?? WidgetView.LOOKS[root.statusLook.state].title
                tone: WidgetView.LOOKS[root.statusLook.state].chip
            }
            IconButton {
                id: historyButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "historyAction"
                size: "sm"
                iconName: "clock"
                label: "History"
                onClicked: root.panel = "history"
            }
            IconButton {
                id: needsButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "needsAction"
                size: "sm"
                iconName: "inbox"
                label: "Needs you"
                Accessible.name: root.needsYouCount > 0 ? "Needs you, " + root.needsYouCount + " waiting" : "Needs you"
                onClicked: root.panel = "needs"
            }
            Badge {
                objectName: "needsCount"
                anchors.verticalCenter: parent.verticalCenter
                visible: root.needsYouCount > 0
                variant: "unread"
                text: String(root.needsYouCount)
                // The icon's accessible name carries the count.
                Accessible.ignored: true
            }
            IconButton {
                id: newConversationButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "newConversationAction"
                size: "sm"
                iconName: "square-pen"
                label: "New conversation"
                disabledReason: root.state === null ? "Wait for Jarvis to be ready." : ""
                onClicked: root.newConversation()
            }
            IconButton {
                id: moreButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "moreButton"
                size: "sm"
                iconName: "ellipsis"
                label: "More"
                onClicked: {
                    moreMenu.toggle(KeyNavLogic.opener(moreButton));
                }
                Menu {
                    id: moreMenu
                    MenuItem { text: "Jarvis home"; onTriggered: root.shell.surfaces.openPage("vgs.jarvis", "Settings/home") }
                    MenuItem { text: "Message limits"; info: root.messageLimit.info; helpReturnFocus: moreButton }
                    MenuItem { text: "History limits"; info: root.historyLimit; helpReturnFocus: moreButton }
                    MenuItem {
                        text: "Close Jarvis"
                        iconName: "x"
                        visible: Session.canClose(root.state)
                        onTriggered: root.callControl("close")
                    }
                }
            }
            IconButton {
                id: settingsButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "settingsButton"
                size: "sm"
                iconName: "settings"
                label: "Settings"
                onClicked: root.shell.surfaces.openPage("vgs.jarvis", "Settings")
            }
        }
        header: Column {
            width: layout.contentWidth
            spacing: Theme.stack.group
            Callout {
                id: signInNotice
                visible: text !== ""
                tone: "warning"
                text: root.statusLook.statusTitle === undefined ? ""
                    : "Sign in to the AI app you want to use.\n[Choose AI model](page:vgs.jarvis/Settings/brain)"
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            // The main Jarvis's reachability, in the fixed header so a long
            // conversation never scrolls it away: a reading as a hint line,
            // and a route that cannot forward, or a main that did not
            // answer, which stops a forward, as a warning notice with the
            // reading's page link (design-system.md).
            LinkText {
                objectName: "mainReachLine"
                visible: text !== "" && !reachNotice.warns
                width: parent.width
                role: "hint"
                text: root.waitingForMain ? WidgetView.FORWARD_WAIT_TEXT : root.reachText(root.values.mainReach)
                color: Theme.color.textMuted
                wrapMode: Text.Wrap
            }
            Callout {
                id: reachNotice
                objectName: "mainReachNotice"
                readonly property var reach: root.values.mainReach
                readonly property bool warns: reach !== undefined && reach !== null
                    && (reach.kind === "unavailable" || reach.kind === "satellite" && reach.cause !== "")
                visible: warns
                tone: "warning"
                text: !warns ? "" : root.waitingForMain ? root.waitingWarning(reach) : root.reachText(reach)
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            RowAction {
                id: backToCurrent
                Keys.onPressed: event => root.traverseKey(event)
                visible: root.readingHistory
                text: "Back to current conversation"
                onClicked: root.closeTranscript()
            }
        }

        // Chat: the person's turns on their fill, Jarvis's across the view,
        // and blank while no conversation has begun; or, while reading, the
        // conversation History opened or Jarvis main's forwarded answer.
        // The live conversation builds before the first frame, the reading
        // view behind it or at once when it shows.
        FirstView {
            width: layout.contentWidth
            spacing: layout.bodySpacing

        Column {
            visible: !root.readingHistory
            width: layout.contentWidth
            spacing: Theme.stack.row

            Repeater {
                id: transcriptList
                model: root.transcriptRows
                MessageRow {
                    required property var modelData
                    width: layout.contentWidth
                    turn: modelData.role === "user" ? "own" : "reply"
                    marked: root.placement === "held" && WidgetView.isAnswer(modelData, root.markedAnswer)
                    sender: root.speaker(modelData.role)
                    bodyText: String(modelData.text)
                }
            }

            Repeater {
                id: memoryList
                model: root.memoryInbox
                Surface {
                    required property var modelData
                    required property int index
                    property alias confirmButton: confirmButton
                    surface: "controls"
                    width: layout.contentWidth
                    height: card.implicitHeight + 2 * Theme.stack.group
                    level: "raised"

                    Column {
                        id: card
                        anchors.centerIn: parent
                        width: parent.width - 2 * Theme.stack.group
                        spacing: Theme.stack.inline
                        Label {
                            width: parent.width
                            role: "label"
                            text: modelData.kind === "replace" ? "Memory note edit waiting" : "Memory note waiting"
                            color: Theme.color.textMuted
                            textFormat: Text.PlainText
                        }
                        Label {
                            width: parent.width
                            role: "bodyStrong"
                            text: String(modelData.title)
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                        }
                        Label {
                            width: parent.width
                            role: "hint"
                            text: (modelData.kind === "replace" ? "Replaces " : "Adds ") + String(modelData.target) + ". " + root.originText(modelData.labels)
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                        }
                        LinkText {
                            width: parent.width
                            role: "body"
                            visible: modelData.problem !== ""
                            text: root.memoryProblemText(modelData.problem)
                            color: Theme.color.danger
                            wrapMode: Text.Wrap
                            onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                        }
                        Label {
                            width: parent.width
                            role: "body"
                            text: String(modelData.text)
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                        }
                        Row {
                            spacing: Theme.control.gap
                            Button {
                                id: confirmButton
                                text: "Confirm"
                                iconName: "check"
                                onClicked: root.answerMemory("confirm", modelData, index)
                            }
                            Button {
                                text: "Discard"
                                iconName: "trash-2"
                                variant: "danger"
                                onClicked: root.answerMemory("discard", modelData, index)
                            }
                        }
                    }
                }
            }
        }

        FirstView.Block {
            visible: root.readingHistory
            Column {
                width: layout.contentWidth
                spacing: Theme.stack.row
                Label {
                    width: parent.width
                    role: "bodyStrong"
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: root.forwardedAnswer !== "" ? "Answer from Jarvis main" : root.openedSession === null ? "Conversation expired" : root.openedSession.title || "Conversation"
                }
                Label {
                    width: parent.width
                    visible: root.openedSession !== null
                    role: "hint"
                    text: root.openedSession === null ? "" : root.when(root.openedSession.started) + (root.openedSession.expired ? " · Earlier turns have expired" : "")
                    color: Theme.color.textMuted
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: root.forwardedAnswer !== "" ? [{ role: "assistant", text: root.forwardedAnswer }] : root.openedSession === null ? [] : root.openedSession.turns
                    MessageRow {
                        required property var modelData
                        width: layout.contentWidth
                        turn: modelData.role === "user" ? "own" : "reply"
                        sender: root.speaker(modelData.role)
                        bodyText: modelData.text
                    }
                }
            }
        }
        }

        footer: [
            Column {
                id: composer
                visible: !root.readingHistory
                width: layout.contentWidth
                spacing: Theme.stack.group

                // Under a voice that takes speech only, the one sentence on
                // how to talk, over the locked message box.
                Callout {
                    id: speechNotice
                    visible: root.speechOnly
                    tone: "info"
                    iconName: "info"
                    text: root.speechOnlyText
                    linkText: "Voice settings"
                    onActivated: root.shell.surfaces.openPage("vgs.jarvis", "Settings/voiceProvider")
                    onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                }
                // What the last message, Stop or memory answer could not do.
                Callout {
                    visible: root.problem !== ""
                    tone: "danger"
                    iconName: "circle-alert"
                    plain: true
                    text: root.problem
                }

                // The message box: the text over one row of the model and
                // effort at its left and Send, or Stop while Jarvis works, at
                // its right, all in the text's own frame (TextArea `framed`).
                Item {
                    id: composerBox
                    width: parent.width
                    implicitHeight: draftScroll.height + composerRow.height + Theme.textField.paddingX

                    FieldFrame { anchors.fill: parent; target: entryField }

                    ScrollArea {
                        id: draftScroll
                        width: parent.width
                        implicitHeight: Math.min(entryField.implicitHeight, Theme.size.control.lg * 8)
                        keyboardScroll: false
                        // TextEdit does not scroll itself. The shared ScrollArea
                        // owns wheel/overflow; cursor changes reveal its line.
                        // https://doc.qt.io/qt-6/qml-qtquick-textedit.html
                        TextArea {
                            id: entryField
                            width: draftScroll.contentWidth
                            framed: false
                            minimumHeight: 0
                            placeholderText: "Message Jarvis"
                            textFormat: TextEdit.PlainText
                            disabledReason: root.speechOnly ? "Typing is off for this voice." : ""
                            onCursorRectangleChanged: {
                                draftScroll.contentY = Math.max(0, Math.min(draftScroll.contentHeight - draftScroll.height,
                                    Math.max(cursorRectangle.y + cursorRectangle.height - draftScroll.height,
                                        Math.min(draftScroll.contentY, cursorRectangle.y))));
                            }
                            Keys.onPressed: event => {
                                // Tab leaves the box for its own controls; a
                                // message holds no tab character.
                                if (root.traverse(event)) { event.accepted = true; return; }
                                // Keys runs before TextEdit; Shift+Enter alone
                                // reaches its native newline insertion.
                                // https://doc.qt.io/qt-6/qml-qtquick-keys.html
                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                    root.sendMessage(); event.accepted = true; return;
                                }
                                if ((event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) && layout.scrollArea.handleScrollKey(event)) event.accepted = true;
                            }
                        }
                    }

                    Item {
                        id: composerRow
                        x: Theme.textField.paddingX
                        y: draftScroll.height
                        width: parent.width - 2 * Theme.textField.paddingX
                        height: Math.max(choices.height, sendButton.height)
                        Row {
                            id: choices
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.stack.inline
                            Select {
                                id: modelSelect
                                Keys.onPressed: event => root.traverseKey(event)
                                objectName: "modelSelect"
                                visible: root.modelChoices.length > 0
                                quiet: true
                                textRole: "label"
                                placeholderText: "AI model"
                                model: root.modelChoices
                                currentIndex: root.choiceIndex("model", root.modelChoices)
                                Accessible.name: "AI model: " + currentText
                                onActivated: index => {
                                    currentIndex = Qt.binding(() => root.choiceIndex("model", root.modelChoices));
                                    root.askChoice("model", root.modelChoices, index, modelSelect);
                                }
                            }
                            Select {
                                id: effortSelect
                                Keys.onPressed: event => root.traverseKey(event)
                                objectName: "effortSelect"
                                visible: root.effortChoices.length > 0
                                quiet: true
                                textRole: "label"
                                placeholderText: "Effort"
                                model: root.effortChoices
                                currentIndex: root.choiceIndex("effort", root.effortChoices)
                                Accessible.name: "Effort: " + currentText
                                onActivated: index => {
                                    currentIndex = Qt.binding(() => root.choiceIndex("effort", root.effortChoices));
                                    root.askChoice("effort", root.effortChoices, index, effortSelect);
                                }
                            }
                        }
                        IconButton {
                            id: sendButton
                            Keys.onPressed: event => root.traverseKey(event)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !root.working && !root.speechOnly
                            variant: "primary"
                            radius: Theme.button.roundRadius
                            iconName: "arrow-up"
                            label: "Send message"
                            disabledReason: root.sendReason()
                            onClicked: root.sendMessage()
                        }
                        IconButton {
                            id: stopButton
                            Keys.onPressed: event => root.traverseKey(event)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.working
                            variant: "danger"
                            radius: Theme.button.roundRadius
                            iconName: "square"
                            label: "Stop Jarvis"
                            tooltip: root.spelledKeys.stop === null ? "Stop Jarvis" : "Stop Jarvis " + root.spelledKeys.stop
                            onClicked: root.callControl("stop")
                        }
                    }
                }
            }
        ]
    }
    // History, over Chat: the search and its filter, then one list of
    // every kind of entry, newest first in Today, This week and Earlier,
    // each row led by its kind's mark. The panels come after the console's
    // Pane, which they cover, and before the dialogs, which stand above
    // them.
    SidePanel {
        id: historyPanel
        objectName: "historyPanel"
        open: root.panel === "history"
        initialFocus: historySearch
        Accessible.name: "History"
        onDismissed: root.panel = ""
        Pane {
            id: historyPane
            anchors.fill: parent
            container: "window"
            settingsGear: false
            title: "History"
            titleContent: Row {
                anchors.right: parent.right
                IconButton { size: "sm"; iconName: "x"; label: "Close"; onClicked: root.panel = "" }
            }
            header: Row {
                width: historyPane.contentWidth
                spacing: Theme.stack.group
                Item {
                    width: parent.width - historyFilter.width - parent.spacing
                    height: historySearch.implicitHeight
                    TextField {
                        id: historySearch
                        variant: "search"
                        width: parent.width
                        placeholderText: "Search history"
                        leadingIcon: "search"
                        onTextChanged: root.historyQuery = text
                    }
                }
                ResultsFilter {
                    id: historyFilter
                    accessibleLabel: "Filter history"
                    model: ["All", "Conversations", "Coding tasks", "Problems", "Answered"]
                    // Reserve the widest label at the advance Label's line
                    // breaker measures, which follows font changes
                    // (https://doc.qt.io/qt-6/qml-qtquick-fontmetrics.html#advanceWidth-method).
                    FontMetrics { id: filterMetrics; font: historyFilter.contentItem.font }
                    width: Math.max(minimumWidth, Math.ceil(Math.max(...model.map(label => filterMetrics.advanceWidth(label))))
                        + leftPadding + rightPadding + Theme.stack.inline)
                    // Choosing another entry assigns currentIndex
                    // (Select.choose), which ends this binding, so the
                    // filter binds again; openProblems sets the type too.
                    currentIndex: root.historyType
                    onActivated: index => {
                        root.historyType = index;
                        currentIndex = Qt.binding(() => root.historyType);
                    }
                }
            }
            FirstView {
                width: historyPane.contentWidth
                cap: historyPane.height
                FirstView.Block {
                    id: historyBlock
                    T.Control {
                        id: historyBody
                        width: historyPane.contentWidth
                        implicitHeight: historyColumn.implicitHeight
                        focusPolicy: Qt.StrongFocus
                        // The list scrolls by key; Tab walks each row's own
                        // links and actions, which the scroll area reveals
                        // as they take the focus.
                        Keys.onPressed: event => { if (historyPane.scrollArea.handleScrollKey(event)) event.accepted = true; }
                        FocusRing { target: historyBody; outside: true }
                        contentItem: Column {
                            id: historyColumn
                            width: historyBody.width
                            Callout { visible: root.problem !== ""; width: parent.width; tone: "danger"; iconName: "circle-alert"; plain: true; text: root.problem }
                            EmptyState { visible: root.historyGroups.length === 0; width: parent.width; placement: "top"; text: root.historyEmpty }
                            Repeater {
                                // ScriptModel string keys retain delegates on Quickshell0.3.1; current payloads stay in the canonical list (DeviceList.qml).
                                model: ScriptModel { values: root.historyGroups.map(group => group.name) }
                                Column {
                                    id: historyGroup
                                    required property string modelData
                                    readonly property var group: root.historyGroups.find(entry => entry.name === modelData)
                                    visible: group !== undefined
                                    width: historyColumn.width
                                    SectionHeader { text: historyGroup.modelData }
                                    GroupList {
                                        id: groupRows
                                        width: parent.width
                                        Repeater {
                                            // ScriptModel string keys retain delegates on Quickshell0.3.1; current payloads stay in the canonical list (DeviceList.qml).
                                            model: ScriptModel { values: historyGroup.group === undefined ? [] : historyGroup.group.rows.map(entry => entry.key) }
                                            // One row per entry key, led by its kind's mark: a
                                            // conversation's title and last turn with Open; a
                                            // coding task's goal, formatted, with its state and
                                            // its own Open and Stop; a problem's sentence and
                                            // cause with its link; and a question answered here,
                                            // its first line formatted, with the reply. ENTRY is
                                            // null while its key is not in the list: the keyed
                                            // model and historyByKey follow historyEntries one
                                            // after the other, so a row can stand a moment
                                            // before its entry comes or after it goes. KIND and
                                            // ROW then change one after the other too, and a
                                            // binding that read both could see a kind with no
                                            // row, so each binding that reads a field of the
                                            // row reads ENTRY alone.
                                            MessageRow {
                                                id: historyRow
                                                required property string modelData
                                                readonly property var entry: root.historyByKey[modelData] ?? null
                                                readonly property bool live: entry !== null
                                                readonly property string kind: live ? entry.kind : ""
                                                readonly property var row: live ? entry.row : null
                                                visible: live
                                                width: groupRows.width
                                                padded: false
                                                avatarIcon: ({ conversation: "message-square", task: "code", problem: "circle-alert", answered: "reply" })[kind] ?? ""
                                                sender: entry === null ? "" : entry.kind === "task" ? entry.row.agent : entry.kind === "problem" ? "Jarvis"
                                                    : entry.kind === "answered" ? entry.row.askedBy : ""
                                                timeText: entry === null ? "" : root.when(entry.at)
                                                title: entry !== null && (entry.kind === "conversation" || entry.kind === "problem") ? entry.row.title : ""
                                                bodyText: entry === null ? "" : entry.kind === "conversation" ? String(entry.row.turns[entry.row.turns.length - 1].text)
                                                    : entry.kind === "problem" ? entry.row.body : ""
                                                bodyLines: kind === "conversation" ? 1 : 0
                                                bodyComponent: kind === "task" ? taskBody : kind === "answered" ? answeredBody : null
                                                stateText: entry !== null && entry.kind === "task" ? root.taskState(entry.row) : ""
                                                stateTone: entry !== null && entry.kind === "task" ? root.taskTone(entry.row) : "neutral"
                                                actions: entry !== null && entry.kind === "task" ? root.taskActions(entry.row) : []
                                                linkText: entry === null ? "" : entry.kind === "conversation" ? "Open" : entry.kind === "problem" ? entry.row.action : ""
                                                onSourceActivated: {
                                                    if (kind === "conversation") root.openSession(row.id);
                                                    else if (kind === "problem") root.problemAction(row);
                                                }
                                                onActionTriggered: action => { if (kind === "task") root.taskAction(action, row, actionAt(actions.findIndex(item => item.id === action))); }
                                                Component {
                                                    id: taskBody
                                                    Column {
                                                        width: parent ? parent.width : 0
                                                        spacing: Theme.row.lineGap
                                                        LinkText {
                                                            width: parent.width
                                                            role: "body"
                                                            markdown: true
                                                            wrapMode: Text.Wrap
                                                            text: historyRow.entry !== null ? historyRow.entry.row.goal : ""
                                                            onAddressActivated: url => { if (!root.openWebLink(url)) root.problem = "The link could not be opened."; }
                                                        }
                                                        Label {
                                                            visible: text !== ""
                                                            width: parent.width
                                                            role: "body"
                                                            textFormat: Text.PlainText
                                                            wrapMode: Text.Wrap
                                                            text: historyRow.entry !== null ? root.taskFailure(historyRow.entry.row) : ""
                                                        }
                                                    }
                                                }
                                                Component {
                                                    id: answeredBody
                                                    Column {
                                                        width: parent ? parent.width : 0
                                                        spacing: Theme.row.lineGap
                                                        AskText {
                                                            width: parent.width
                                                            role: "body"
                                                            question: historyRow.entry !== null ? historyRow.entry.row.what : ""
                                                            summary: true
                                                        }
                                                        Label {
                                                            width: parent.width
                                                            role: "body"
                                                            textFormat: Text.PlainText
                                                            wrapMode: Text.Wrap
                                                            text: historyRow.entry !== null ? "You replied: " + historyRow.entry.row.text : ""
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Needs you, over Chat: the waiting count with Show snoozed and Refresh
    // at its right, the notices an ask action leaves, then one list of
    // cards, the active asks and, when shown, the snoozed ones after them.
    SidePanel {
        id: needsPanel
        objectName: "needsPanel"
        open: root.panel === "needs"
        initialFocus: root.asksBody
        Accessible.name: "Needs you"
        onDismissed: root.panel = ""
        Pane {
            id: needsPane
            anchors.fill: parent
            container: "window"
            settingsGear: false
            title: "Needs you"
            titleContent: Row {
                anchors.right: parent.right
                IconButton { size: "sm"; iconName: "x"; label: "Close"; onClicked: root.panel = "" }
            }
            FirstView {
                width: needsPane.contentWidth
                cap: needsPane.height
                FirstView.Block {
                    id: asksBlock
                T.Control {
                    id: asksBody
                    width: needsPane.contentWidth
                    implicitHeight: asksColumn.implicitHeight
                    focusPolicy: Qt.StrongFocus
                    Keys.onPressed: event => { if (needsPane.scrollArea.handleScrollKey(event)) event.accepted = true; }
                    FocusRing { target: asksBody; outside: true }
                    contentItem: Column {
                        id: asksColumn
                        width: asksBody.width
                        spacing: Theme.stack.group
                        Item {
                            visible: root.asksState.kind !== "unsupported"
                            width: parent.width
                            height: Math.max(askCount.implicitHeight, askControls.height)
                            Label {
                                id: askCount
                                visible: !unreadNotice.visible || root.needsYouCount > 0
                                width: parent.width - askControls.width - Theme.stack.group
                                anchors.verticalCenter: parent.verticalCenter
                                role: "bodyStrong"
                                wrapMode: Text.Wrap
                                text: root.asksReady ? root.needsYouCount + " waiting for you" : root.asksState.kind === "reading" ? "Reading your asks…" : "Your asks are unavailable"
                            }
                            Row {
                                id: askControls
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.stack.inline
                                Checkbox {
                                    objectName: "showSnoozed"
                                    visible: root.asksReady
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Show snoozed"
                                    checked: root.snoozedExpanded
                                    onToggled: root.snoozedExpanded = checked
                                }
                                // The unavailable notice holds the one Refresh then.
                                IconButton {
                                    visible: root.asksState.kind !== "unavailable"
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: "sm"
                                    iconName: "refresh-cw"
                                    label: "Refresh"
                                    disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."
                                    onClicked: root.refreshAsks()
                                }
                            }
                        }
                        Callout {
                            visible: root.asksState.kind === "unsupported"
                            plain: true
                            text: "Read and answer your questions in your Jarvis Slack channel."
                        }
                        Callout {
                            visible: root.asksState.kind === "unavailable"
                            tone: "warning"
                            iconName: "triangle-alert"
                            plain: true
                            text: visible ? root.asksState.cause : ""
                            linkText: "Refresh"
                            onActivated: root.refreshAsks()
                        }
                        // The sources themselves are another program's words, read
                        // in Details alone.
                        Callout {
                            id: unreadNotice
                            objectName: "askUnreadNotice"
                            visible: root.asksReady && root.asksState.unread !== undefined
                            tone: "warning"
                            iconName: "triangle-alert"
                            text: root.unreadText(root.unreadPlaces(visible ? root.asksState.unread : []))
                            links: ["Retry", "Details"]
                            onActionActivated: index => { if (index === 0) root.refreshAsks(); else root.openUnreadDetails(); }
                        }
                        Callout {
                            visible: text !== ""
                            tone: "danger"
                            iconName: "circle-alert"
                            plain: true
                            text: [root.askProblem || (root.askOnPage ? "" : root.askOutcome), root.askPageProblem, root.askLinkProblem].filter(line => line !== "").join(" ")
                        }
                        // One notice for the ask action Jarvis has not confirmed, or
                        // is sending, with Send again while it waits for the person, when
                        // its ask has no card here to show it.
                        Callout {
                            visible: root.editingAsk === null && root.askRecoveryText !== "" && !root.askOnPage
                            tone: root.askUnconfirmed ? "warning" : "info"
                            iconName: root.askUnconfirmed ? "triangle-alert" : "info"
                            plain: true
                            text: root.askRecoveryText
                            linkText: root.askUnconfirmed ? "Send again" : ""
                            onActivated: root.retryAsk()
                        }
                        Column {
                            width: parent.width
                            spacing: Theme.stack.group
                            Repeater {
                                id: activeAskRows
                                // ScriptModel string keys retain delegates on Quickshell0.3.1; current payloads stay in the canonical page (DeviceList.qml).
                                model: ScriptModel { values: root.orderedActiveAsks.map(row => row.id) }
                                Card {
                                    id: activeCard
                                    required property var modelData
                                    readonly property var ask: root.activeAsks.find(row => row.id === modelData)
                                    readonly property bool live: ask !== undefined
                                    property bool open: false
                                    visible: live
                                    width: asksColumn.width
                                    MessageRow {
                                        width: parent.width
                                        padded: false
                                        sender: activeCard.live ? activeCard.ask.askedBy.name : ""
                                        timeText: activeCard.live ? root.waited(Date.parse(activeCard.ask.askedAt)) : ""
                                        bodyComponent: activeBody
                                        stateText: activeCard.live ? root.askState(activeCard.ask) : ""
                                        stateTone: activeCard.live && root.askWaiting(activeCard.ask) ? "info" : "warning"
                                        actions: activeCard.live ? root.askActions(activeCard.ask) : []
                                        sourceLabel: activeCard.live ? root.askSource(activeCard.ask) : ""
                                        onActionTriggered: action => { if (activeCard.live) root.chooseAsk(action, activeCard.ask, actionAt(actions.findIndex(entry => entry.id === action))); }
                                        onSourceActivated: if (activeCard.live && activeCard.ask.link !== null) root.openAskLink(activeCard.ask.link.url)
                                    }
                                    Component {
                                        id: activeBody
                                        AskBody { card: activeCard }
                                    }
                                }
                            }
                            Repeater {
                                // ScriptModel string keys retain delegates on Quickshell0.3.1; current payloads stay in the canonical page (DeviceList.qml).
                                model: ScriptModel { values: root.snoozedExpanded && root.asksReady ? root.snoozedAsks.map(row => row.id) : [] }
                                Card {
                                    id: snoozedCard
                                    required property var modelData
                                    readonly property var ask: root.snoozedAsks.find(row => row.id === modelData)
                                    readonly property bool live: ask !== undefined
                                    property bool open: false
                                    visible: live
                                    width: asksColumn.width
                                    MessageRow {
                                        width: parent.width
                                        padded: false
                                        // The row shows how long the ask has waited;
                                        // the return time stays in its description.
                                        Accessible.description: snoozedCard.live ? "Returns " + root.when(Date.parse(snoozedCard.ask.snoozedUntil)) : ""
                                        sender: snoozedCard.live ? snoozedCard.ask.askedBy.name : ""
                                        timeText: snoozedCard.live ? root.waited(Date.parse(snoozedCard.ask.askedAt)) : ""
                                        bodyComponent: snoozedBody
                                        stateText: "Snoozed"
                                        actions: snoozedCard.live ? root.askActions(snoozedCard.ask) : []
                                        sourceLabel: snoozedCard.live ? root.askSource(snoozedCard.ask) : ""
                                        onActionTriggered: action => { if (snoozedCard.live) root.chooseAsk(action, snoozedCard.ask, actionAt(actions.findIndex(entry => entry.id === action))); }
                                        onSourceActivated: if (snoozedCard.live && snoozedCard.ask.link !== null) root.openAskLink(snoozedCard.ask.link.url)
                                    }
                                    Component {
                                        id: snoozedBody
                                        AskBody { card: snoozedCard }
                                    }
                                }
                            }
                        }
                        RowActions {
                            visible: root.asksReady
                            RowAction { text: "Next asks"; visible: root.asksReady && root.asksState.activeNextCursor !== null; disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."; onClicked: root.askPage("active", false) }
                            RowAction { text: "Back to first"; visible: root.asksReady && root.asksState.activeCursor !== null; disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."; onClicked: root.askPage("active", true) }
                            RowAction { text: "Next snoozed asks"; visible: root.snoozedExpanded && root.asksReady && root.asksState.snoozedNextCursor !== null; disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."; onClicked: root.askPage("snoozed", false) }
                            RowAction { text: "Back to first snoozed"; visible: root.snoozedExpanded && root.asksReady && root.asksState.snoozedCursor !== null; disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."; onClicked: root.askPage("snoozed", true) }
                        }
                    }
                }
                }
            }
        }
    }
    Item {
        anchors.fill: parent
        visible: root.editingAsk !== null
        Scrim { onClicked: if (root.pendingAsk === "") root.closeAskEditor() }
        Dialog {
            id: askDialog
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 2 * Theme.dialog.margin)
            availableHeight: parent.height - 2 * Theme.dialog.margin
            title: root.editingAction === "reply" ? "Reply to " + (root.editingAsk === null ? "" : root.askerInSentence(root.editingAsk.askedBy.name)) : "Snooze this question"
            initialFocus: root.editingAction === "reply" ? replyField : laterDate.input
            // The question's links, then its scroll stop while it overflows,
            // so a keyboard reaches all of a long question.
            tabItems: (dialogQuestion.linked ? [dialogQuestion] : []).concat(questionScroll.overflowing ? [questionScroll.focusProxy] : [],
                root.editingAction === "reply" ? [replyField, askSubmit, askCancel] : [laterDate.input, laterTime, askSubmit, askCancel])
            busy: root.pendingAsk !== ""
            actions: []
            onRejected: if (root.pendingAsk === "") root.closeAskEditor()
            // The question over the controls that answer it. The controls'
            // place and the body's height follow the question's height
            // through bindings, never a positioner's later pass: a Column
            // holding both kept its children where an earlier question height
            // put them once Pane's paddings settled and the question shrank,
            // and pushed the buttons past the body's view (VGS-2791 diagnostic
            // run, qmltestrunner, Qt 6.12, 2026-11-28).
            Item {
                id: askContent
                width: parent.width
                implicitHeight: questionScroll.height + Theme.stack.page + editorControls.height
                // The question scrolls in its own area, which takes the room
                // the dialog has left once the controls under it have
                // theirs (Dialog.bodyRoom), so the field and the buttons
                // stay in view while it scrolls. It keeps one row's height
                // at least; under a window too short for that, the dialog's
                // own body scrolls too. The area reaches its focus ring's
                // room past the content's start edge, as a Pane's does, so
                // the question starts at the field's edge.
                ScrollArea {
                    id: questionScroll
                    x: -focusInset
                    width: parent.width + focusInset
                    // The question's own height, as the message box's draft
                    // area takes it: the area's content height reads back
                    // through this binding.
                    height: Math.min(dialogQuestion.implicitHeight + 2 * focusInset, Math.max(Theme.row.height, askDialog.bodyRoom - Theme.stack.page - editorControls.height))
                    keyboardScroll: true
                    AskText {
                        id: dialogQuestion
                        width: questionScroll.contentWidth
                        question: root.editingAsk === null ? "" : root.editingAsk.what
                    }
                }
                Column {
                    id: editorControls
                    y: questionScroll.height + Theme.stack.page
                    width: parent.width
                    spacing: Theme.stack.page
                    TextArea {
                        id: replyField
                        visible: root.editingAction === "reply"
                        width: parent.width
                        placeholderText: "Write your reply"
                        Accessible.name: "Reply to the original ask"
                        readOnly: root.pendingAsk !== "" || root.unconfirmedRequest !== null
                    }
                    Column {
                        id: laterChoice
                        visible: root.editingAction === "later"
                        width: parent.width
                        spacing: Theme.stack.page
                        Label { role: "body"; text: "Return date and time" }
                        DateField { id: laterDate; width: parent.width }
                        ResultsFilter { id: laterTime; accessibleLabel: "Return time"; model: ["9:00 am", "Noon", "5:00 pm"] }
                    }
                    // The editor hides the list's recovery notice, so it names
                    // the action Jarvis has not confirmed itself.
                    Label { id: askNotice; visible: text !== ""; width: parent.width; role: "hint"; text: [root.askProblem || root.askOutcome || (root.askUnconfirmed ? root.askRecoveryText : ""), root.askLinkProblem].filter(line => line !== "").join(" "); color: Theme.color.danger; wrapMode: Text.Wrap; textFormat: Text.PlainText }
                    RowActions {
                        id: askButtons
                        Button {
                            id: askSubmit
                            text: root.editingAction === "reply" ? "Send reply" : "Snooze"
                            disabledReason: root.editorReason()
                            onClicked: root.submitAskEditor()
                        }
                        Button {
                            id: askCancel
                            text: "Cancel"
                            variant: "secondary"
                            disabledReason: root.pendingAsk === "" ? "" : "Wait for the current ask action to finish."
                            onClicked: root.closeAskEditor()
                        }
                    }
                }
            }
        }
    }
    // The sources the package could not read, each once.
    Item {
        anchors.fill: parent
        visible: root.unreadDetailsOpen
        Scrim { onClicked: root.closeUnreadDetails() }
        Dialog {
            id: unreadDialog
            objectName: "askUnreadDetails"
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 2 * Theme.dialog.margin)
            availableHeight: parent.height - 2 * Theme.dialog.margin
            title: "Sources that could not be read"
            actions: [{ label: "Close", role: "cancel", focused: true }]
            onRejected: root.closeUnreadDetails()
            Column {
                width: parent.width
                spacing: Theme.row.lineGap
                Repeater {
                    model: root.unreadLines
                    Label {
                        required property string modelData
                        width: parent.width
                        role: "body"
                        text: modelData
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
    // A model or effort change, asked before it ends the conversation.
    Item {
        anchors.fill: parent
        visible: root.pendingChoice !== null
        Scrim { onClicked: root.closeChoice(false) }
        Dialog {
            id: choiceDialog
            readonly property bool model: root.pendingChoice !== null && root.pendingChoice.key === "model"
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 2 * Theme.dialog.margin)
            availableHeight: parent.height - 2 * Theme.dialog.margin
            title: model ? "Change the AI model?" : "Change the effort?"
            message: "This ends the conversation and starts a new one."
            actions: [{ label: model ? "Change model" : "Change effort", role: "accept" }, { label: "Cancel", role: "cancel" }]
            onAccepted: root.closeChoice(true)
            onRejected: root.closeChoice(false)
        }
    }
}
