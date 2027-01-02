import QtQuick
import qs.Commons
import qs.Ui
import "Session.js" as Session
import "WidgetView.js" as WidgetView
import "SetupGate.js" as Gate
import "Conversation.js" as Conversation
import "Composer.js" as Composer
import "AccountProviders.js" as Providers

// Jarvis console: a keyboard-first chat window. It asks the service through
// IPC, reads the service's bounded conversation status, and never owns the
// daemon or a transcript store. The window is one header over a stack of
// pages: Chat, at the bottom of the stack, and over it Owner Tasks, a
// task's Reply or Snooze, History and one conversation read again. Nothing
// slides over a page and no dialog covers it but a confirmation. Chat is
// the conversation over one message box with the model and effort at its
// left and Send, or Stop while Jarvis works, at its right. The header holds
// the way back, the page's title, a status chip while Jarvis does something
// or cannot, then History, Owner Tasks with its count, New conversation,
// More and Settings.
FocusScope {
    id: root

    property var shell: null
    property var payload: ({})
    property string problem: ""
    // The host gives the keys to it as the window opens, and again as a
    // window that is open is summoned (PluginSlot.focusInitial).
    readonly property Item initialFocus: firstControl()
    readonly property var screen: shell === null ? null : shell.screens.current
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var detail: values.detail === undefined ? null : values.detail
    readonly property var state: detail === null || detail.state === undefined ? null : detail.state
    readonly property var allSessions: Conversation.sessions(conversation)

    // The pages, Chat first and the one on show last. Every other entry is
    // { page, opener, scroll, ... }: the control that opened it, which
    // takes the focus back, and where the page under it stood. A
    // conversation's holds its `session`, or the forwarded `answer` it shows.
    property var pages: [{ page: "chat" }]
    readonly property var shownPage: pages[pages.length - 1]
    readonly property string page: shownPage.page
    readonly property bool historyShown: page === "history"
    readonly property bool tasksShown: page === "tasks"
    readonly property bool editorShown: page === "reply" || page === "snooze"
    onEditorShownChanged: if (!editorShown) ownerTasks.editing = null
    readonly property var openedSession: page !== "conversation" || shownPage.session === undefined ? null
        : allSessions.find(row => row.id === shownPage.session) || null
    readonly property string pageTitle: ({ chat: "Jarvis", tasks: "Your tasks", history: "History", snooze: "Snooze",
        reply: "Reply to " + (ownerTasks.editing === null ? "" : ownerTasks.askerInSentence(ownerTasks.editing.asker)),
        conversation: shownPage.answer !== undefined ? "From your main computer" : "Conversation" })[page]
    onPageChanged: problem = ""
    // The History filter's choice, an index of historyKinds.
    property int historyType: 0
    readonly property var historyKinds: ["all", "conversation", "task", "problem"]
    // Lines stay as wide as in the window the console opens in, less its
    // insets, so they stay readable in a wider one and break at the same
    // words when the compositor widens the window after its first frame.
    readonly property real columnWidth: Math.min(layout.contentWidth, Theme.size.window.width - 2 * layout.contentInset)

    function holds(name) { return pages.some(entry => entry.page === name); }
    // Show ENTRY, { page, ... }, over the page on show, from the control OPENER.
    function pushPage(entry, opener) {
        pages = pages.concat([Object.assign({ opener: opener, scroll: layout.scrollArea.contentY }, entry)]);
        arrive(0, null);
    }
    // A header icon's page. The open one stays; one under it shows again;
    // any other takes the place of all but Chat, so the stack never holds a
    // page twice.
    function openPage(name, opener) {
        if (page === name) return;
        const at = pages.findIndex(entry => entry.page === name);
        const over = pages.length > 1 ? pages[at === -1 ? 1 : at + 1] : null;
        if (at !== -1) {
            pages = pages.slice(0, at + 1);
            arrive(over.scroll, null);
            return;
        }
        pages = [pages[0], { page: name, opener: opener, scroll: over === null ? layout.scrollArea.contentY : over.scroll }];
        arrive(0, null);
        if (name === "tasks") ownerTasks.refresh();
    }
    function back() {
        if (pages.length === 1) return;
        const left = shownPage;
        pages = pages.slice(0, -1);
        arrive(left.scroll, left.opener);
    }
    // Chat, for an open, a handoff or a new conversation: the caller places
    // it and hands on the focus.
    function showChat() { if (pages.length > 1) pages = [pages[0]]; }
    // The page on show stands at SCROLL and gives the keys to OPENER while
    // it still shows, else to its first control. Chat follows a
    // conversation that went on behind another page.
    function arrive(scroll, opener) {
        const end = atEnd, view = layout.scrollArea;
        // A positioner lays out only what shows, at its next polish, so a
        // page that shows again, and the header and footer around it, have
        // their heights once they are laid out.
        const item = pageItem();
        pageTools.forceLayout();
        composer.parent.forceLayout();
        chatView.position(item, item);
        chatView.positionAbove();
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, scroll));
        if (page === "chat") {
            atEnd = end;
            if (end) followEnd();
        }
        if (opener !== null && opener !== undefined && opener.visible) KeyNavLogic.returnFocus(opener);
        else KeyNavLogic.focusInitial(firstControl(), root.Window.window);
    }
    function pageItem() {
        return ({ chat: chatPage, tasks: ownerTasks, reply: editorPage, snooze: editorPage, history: historyPage, conversation: conversationPage })[page];
    }
    function firstControl() {
        switch (page) {
        case "tasks": return taskFilter;
        case "history": return historySearch;
        case "reply":
        case "snooze": return taskReply.firstControl;
        case "conversation": return layout.scrollArea.focusProxy;
        }
        return blocked ? setupControl() : composerFocus;
    }

    // The section on show, which the service reads and the daemon with it.
    readonly property string taskSection: ownerTasks.shown ? ownerTasks.section : "open"
    onTaskSectionChanged: if (shell !== null) shell.ipc.call("owner-asks-section", taskSection)

    // A problem's button: its Settings page, or Ask Jarvis again, which takes
    // the person to the live conversation's message box.
    function problemAction(row) {
        if (row.settings) { root.shell.surfaces.openPage("vgs.jarvis", "Settings"); return; }
        showChat();
        Qt.callLater(() => { root.keepPlace("open"); KeyNavLogic.returnFocus(root.composerFocus); });
    }

    readonly property var auditRows: Array.isArray(values.auditFailures) ? values.auditFailures.slice().reverse() : []
    property bool composerRegistered: false
    onShellChanged: {
        // A shell that comes after the console's layout still hears where
        // its message box stands.
        Qt.callLater(reportFooter);
        if (shell === null || composerRegistered) return;
        composerRegistered = true;
        shell.ipc.handle("compose-draft", text => JSON.stringify(acceptDraft(text)));
    }
    readonly property var refusal: Session.sayRefusal(state)
    // A missing tool on its own cannot stop chat. Follow the daemon's gate
    // and the home route, which can finish before the setup probe.
    readonly property var setupProblem: {
        if (shell === null || refusal !== "down") return null;
        const reach = values.mainReach;
        const home = reach?.kind === "unavailable" && ["no-home", "not-set-up"].includes(reach.cause);
        const reason = state?.gate.reason;
        if (!home && reason !== "unconfigured" && reason !== "node") return null;
        const status = shell.status;
        const problems = SetupState.setupProblems(status.rows, status.requirements, status.setupLifecycle);
        if (reason === "node") return problems.find(row => row.key === SetupState.toolKey("node")) || null;
        const problem = Gate.consoleStep(values, problems);
        if (problem !== null || !home) return problem;
        // The route can still refuse a folder the last probe marked done.
        // Set up needs a chosen folder, so take the user to that field first.
        const choose = reach.cause === "no-home" || shell.settings.home === "";
        const step = choose ? Gate.homeDone([], { kind: "empty" }) : Gate.homeStep("home=not-set-up");
        const button = choose ? SetupState.lineButton("show", "home", "Set home folder", { tab: "Settings/home" })
            : SetupState.lineButton("tui", "setup-home", "Set up", { name: "setup-home" });
        return SetupState.problem("setupHome", "setupHome", "todo", "Home folder", step.hint, { buttons: [button] });
    }
    readonly property bool blocked: setupProblem !== null
    property string setupReply: ""
    function setupControl() {
        const row = attention.rowOf(setupProblem.key);
        return row?.firstAction || KeyNavLogic.focusables(attention)[0] || settingsButton;
    }
    onBlockedChanged: {
        setupReply = "";
        Qt.callLater(() => {
            const focused = root.Window.activeFocusItem;
            if (root.activeFocus && root.page === "chat" && focused !== null && !focused.visible)
                KeyNavLogic.focusInitial(root.firstControl(), root.Window.window);
        });
    }
    function runSetup(row, button) {
        let reply;
        if (button.kind === "show") reply = shell.surfaces.openPage("vgs.jarvis", button.tab);
        else if (button.kind === "tui") reply = shell.tui.run(button.name);
        else if (button.kind === "install") reply = shell.requirements.offer(button.commands);
        else reply = shell.status.act(row.key);
        setupReply = reply === "ok" ? "" : Reply.line(reply);
    }
    readonly property var conversation: Array.isArray(values.conversation) ? values.conversation : []
    readonly property var memoryInbox: Array.isArray(values.memoryInbox) ? values.memoryInbox : []
    readonly property string livePartial: state !== null && state.turn.kind === "collecting" ? state.turn.partial : ""
    readonly property var transcriptRows: rows()
    readonly property var messageLimit: Gate.messageLimit(Session.TRANSCRIPT_CHARS)
    readonly property string historyLimit: "The newest 20 problems, and your latest conversations until Jarvis or VGS restarts. VGS does not save conversations to disk."
    // A duplex voice takes no typed message (Session.sayRefusal): the
    // message box stays, locked, under one notice that says how to talk.
    readonly property bool speechOnly: state !== null && state.engine.kind === "duplex"
    // Jarvis works while it thinks, waits for a confirmation, runs a task or
    // speaks: Stop then takes Send's place in the message box.
    readonly property bool working: Session.offersStop(state)
    readonly property bool waitingForMain: state !== null && state.forwardWait.kind === "waiting"
    // The header's status chip: the bar widget's own state reading.
    readonly property var statusLook: WidgetView.stateView(values, Providers.cloudVoice(shell === null ? "" : shell.settings.voiceProvider))
    // Chat's first control: the message box, locked under a voice that
    // takes speech only, so the reason it gives stays in reach.
    readonly property Item composerFocus: entryField
    readonly property string speechOnlyText: speechOnlyLine(values.voiceRoute, shell !== null && shell.settings.holdToTalk)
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
        if (!root.activeFocus || root.page !== "chat" || focused === null || focused.visible) return;
        if (!KeyNavLogic.contains(composer, focused)) return;
        const swapped = focused === sendButton || focused === stopButton;
        (swapped && stopButton.visible ? stopButton : swapped && sendButton.visible ? sendButton : entryField).forceActiveFocus(focused.focusReason);
    }
    onWorkingChanged: Qt.callLater(keepComposerFocus)
    onSpeechOnlyChanged: Qt.callLater(keepComposerFocus)

    // Tab and Backtab on Chat, through the header and the message box in
    // this order: History, Owner Tasks, New conversation, More and Settings,
    // then Chat's first control (tabStart); in the message box the text, the
    // model, the effort, then Send or Stop, and on to History. Backtab runs
    // the chain in reverse: from History to Chat's last control, and from
    // the text to Settings. Each control hands its keys here first
    // (traverseKey), since Qt moves the focus along the item order at the
    // focused item when its key handlers leave Tab unaccepted, and from
    // Chat's last control that order runs on into the dialog declared after
    // the console's Pane. No KeyNavigation edge joins them: an edge to the
    // text makes Qt set the text's own Tab edge back (tst_jarvis_console).
    // Every other page takes Qt's own order.
    function traverse(event) {
        if (page !== "chat" || event.modifiers & Qt.ControlModifier) return false;
        const forward = event.key === Qt.Key_Tab && event.modifiers === Qt.NoModifier;
        const backward = event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab && event.modifiers === Qt.ShiftModifier;
        if (!forward && !backward) return false;
        const header = [historyButton, tasksButton, newConversationButton, moreButton, settingsButton];
        const chain = header.concat([entryField, modelSelect, effortSelect, sendButton, stopButton].filter(control => control.visible));
        const at = chain.findIndex(control => control.activeFocus);
        if (at === -1) return false;
        const next = backward ? chain[(at + chain.length - 1) % chain.length]
            : at === header.length - 1 ? tabStart() : chain[(at + 1) % chain.length];
        next.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        return true;
    }
    function traverseKey(event) { if (traverse(event)) event.accepted = true; }
    // Chat's first control: the first visible notice link, else the message
    // box. Qt's item order walks on from a notice to the message box.
    function tabStart() {
        if (blocked) return setupControl();
        const notice = [signInNotice, reachNotice, speechNotice].find(item => item.visible && item.firstStop !== null);
        return notice !== undefined ? notice.firstStop : root.composerFocus;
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

    // History on its Problems filter, every record in it shown, its search
    // field focused.
    function openProblems() {
        pendingChoice = null;
        historySearch.text = "";
        historyType = historyKinds.indexOf("problem");
        if (historyShown) arrive(0, null);
        else openPage("history", composerFocus);
    }

    function open(payloadJson) {
        payload = payloadJson ? JSON.parse(payloadJson) : {};
        choicesShown(true);
        // The restart notice's action opens the Problems list (Service.qml).
        if (payload.problems === true) {
            openProblems();
            return;
        }
        // A summons puts the person back in Chat, whose message box under a
        // dialog would still take Return.
        showChat();
        pendingChoice = null;
        if (typeof payload.forwardedAnswer === "string" && payload.forwardedAnswer !== "") {
            pushPage({ page: "conversation", answer: payload.forwardedAnswer }, composerFocus);
            return;
        }
        if (payload.text !== undefined) {
            const result = acceptDraft(payload.text);
            if (!result.ok) throw new Error("draft=refused");
        }
        problem = "";
        ownerTasks.refresh();
        Qt.callLater(() => root.firstControl().forceActiveFocus());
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
    // view change moves nothing. Another page holds the view.
    function keepPlace(trigger) {
        if (page !== "chat") return;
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

    // The next opening starts on Chat, with every task closed and no draft.
    function close() {
        showChat();
        ownerTasks.forget();
        choicesShown(false);
    }

    // While the console shows, the service reads the sign-in's model list
    // for the model and effort choices (Accounts.qml). Its reply is not
    // read: a console that outlives its service, as one closing while the
    // plugin turns off, has no list to stop, and one that opens before the
    // service shows the saved choice alone.
    function choicesShown(shown) {
        if (shell !== null) shell.ipc.call("console-choices", shown ? "shown" : "hidden");
    }

    function acceptDraft(text) {
        const result = Composer.draft(entryField.text, text, state);
        if (!result.ok) return result;
        pendingChoice = null;
        entryField.text = text;
        entryField.cursorPosition = 0;
        showChat();
        problem = "";
        Qt.callLater(() => entryField.forceActiveFocus(Qt.OtherFocusReason));
        return result;
    }

    // Escape goes back; Chat leaves it to the window, which closes.
    Keys.onEscapePressed: event => {
        if (page !== "chat") back();
        else event.accepted = false;
    }

    // The notice over the locked message box under a voice that takes
    // speech only. The Talk link opens the current binding in Settings.
    function speechOnlyLine(route, hold) {
        const message = (route === undefined || route === null ? "This voice" : route.text) + " only hears. Choose another one to write.";
        const talk = "[Talk key](page:vgs.jarvis/Settings/Keys)";
        return message + (hold ? " Hold the " + talk + " while you speak."
            : " Press the " + talk + " to talk, then press it again to close the call.");
    }

    // Chat's line for REACH, the daemon's reading of this computer's role
    // and the main Jarvis (Satellite.js), or "" before the first and on the
    // main Jarvis's own computer, where it says nothing new. The host
    // and the role are the Jarvis package's own setting. An
    // unavailable route links where it is fixed, as the session row's blocks do
    // (SetupGate.SESSION_BLOCKS): a missing session program to its Repair,
    // a block of the home to the Home folder, an older package to the
    // Jarvis version row, which on a satellite offers no Update
    // (SetupGate.packageStep). A package that did not answer, or a forward
    // confirmation setting it rejects, has no fix in VGS, so its line links
    // nothing.
    function reachText(reach) {
        if (reach === undefined || reach === null || reach.kind === "main") return "";
        if (reach.kind === "unavailable" && reach.cause === "no-home")
            return "Jarvis needs a Home folder to forward requests.\n[Set home folder](page:vgs.jarvis/Settings/home)";
        const blocked = reach.host === "" ? "Jarvis cannot forward requests: " : "Jarvis cannot forward to " + reach.host + ": ";
        if (reach.cause === "package-old")
            return blocked + "the Jarvis package in your home folder is too old to do this.\n[Check Jarvis version](page:vgs.jarvis/Settings/setupPackage)";
        if (reach.cause === "package-unread")
            return blocked + "the Jarvis package in your home folder did not answer as expected. Check the package in your Home folder and try again.";
        if (reach.cause === "package")
            return blocked + "the Jarvis package in your home folder has no session program.\n[Repair session](page:vgs.jarvis/Settings/sessionStart)";
        if (reach.cause === "not-set-up")
            return blocked + "this folder is not set up for Jarvis yet.\n[Set up home](page:vgs.jarvis/Settings/setupHome)";
        if (reach.kind === "unavailable")
            return blocked + "the Jarvis package in your [Home folder](page:vgs.jarvis/Settings/home) cannot be opened.";
        if (reach.cause === "setting-invalid")
            return "Jarvis could not read the main computer's name. Check [Main computer](page:vgs.jarvis/Settings/jarvisMain).";
        if (reach.cause === "forward-confirm-invalid")
            return blocked + "JARVIS_FORWARD_CONFIRM is invalid. Check that it is on or off in kendex.settings.toml in your Home folder.";
        const destination = "Some requests go to " + reach.host + ". ";
        const checked = reach.checkedAt === null ? "" : " Checked at " + Gate.sessionClock(reach.checkedAt) + ".";
        if (reach.reachable === true) return destination + "It answers." + checked;
        if (reach.reachable === false) return destination + "It did not answer. Requests wait here." + checked;
        return destination + "Not checked yet.";
    }

    function waitingWarning(reach) {
        if (reach.cause === "main-unreachable")
            return WidgetView.FORWARD_WAIT_TEXT + " · " + reach.host + " is unreachable.";
        if (reach.cause === "package-unread")
            return WidgetView.FORWARD_WAIT_TEXT + " · The local Jarvis package did not return its status. Check the package in your Home folder.";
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
        return entryField.text.trim() === "" ? "Write something first." : "";
    }

    function refusalReply(reply) {
        if (reply === "refused: jarvis=not-ready") return "Jarvis is not ready";
        if (reply.indexOf("refused: say=") === 0) return refusalText(reply.slice("refused: say=".length));
        return "Jarvis did not send the message. Choose Send message to try again.";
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
            showChat();
            Qt.callLater(() => { root.keepPlace("open"); root.composerFocus.forceActiveFocus(reason); });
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
        problem = kind === "confirm" ? "The note was not saved" : "The note was not deleted";
        console.warn("jarvis console: " + reply);
    }

    function focusAfterMemory(index) {
        Qt.callLater(() => Qt.callLater(() => {
            if (root.page !== "chat") return;
            const item = memoryList.itemAt(index) || memoryList.itemAt(index - 1);
            if (item !== null && item.confirmButton !== undefined) item.confirmButton.forceActiveFocus();
            else root.composerFocus.forceActiveFocus();
        }));
    }

    // A person's words for each label a note carries (backend/Policy.js SOURCES).
    readonly property var originWords: ({ speech: "your own words", desktop: "your desktop", clipboard: "what you copied", file: "a file",
        screen: "your screen", web: "a web page", command: "a command", agent: "another agent" })
    function originText(labels) {
        const shown = labels.filter(label => label !== "home");
        return "From: " + (shown.length === 0 ? "your own words or notes" : shown.map(label => originWords[label]).join(", "));
    }

    function memoryProblemText(problem) {
        if (problem === "exists") return "Not saved. The note already exists.";
        if (problem === "conflict") return "Not saved. The note changed after Jarvis read it.";
        if (problem === "link") return "Not saved. The note, or a folder it is in, is a link to another place.";
        if (problem === "secret") return "Not saved. The note contains a secret.";
        if (problem === "hash") return "Not saved. The note changed while it waited for your answer.";
        if (problem === "bootstrap") return "Not saved. Jarvis cannot rewrite " + Gate.homeReference("memory/MEMORY.md",
            { kind: values.homePath ? "ready" : "empty", path: values.homePath }, "/memory/MEMORY.md") + ".";
        if (problem === "write") return "Not saved. Jarvis could not write the note.";
        return "";
    }

    function followEnd() {
        if (page !== "chat") return;
        const view = layout.scrollArea;
        view.contentY = Math.max(0, view.contentHeight - view.height);
    }

    onTranscriptRowsChanged: Qt.callLater(() => root.keepPlace("rows"))
    // How far the message box and what stands over it reach up from the
    // bottom edge of this console's frame, which the Jarvis orb's card
    // stands above while a question holds over this console (Service's
    // `consoleFooter`). The frame's edge stands over the orb's strip, which
    // the orb owns and adds, so a strip that comes or goes leaves the
    // report true; the message box moves only with its own rows.
    function reportFooter() {
        if (shell === null || !composer.visible) return;
        shell.ipc.call("console-footer", String(Math.ceil(layout.height - composer.mapToItem(layout, 0, 0).y)));
    }
    Component.onCompleted: Qt.callLater(reportFooter)
    Connections {
        target: composer
        function onYChanged() { Qt.callLater(root.reportFooter); }
        function onHeightChanged() { Qt.callLater(root.reportFooter); }
        function onVisibleChanged() { Qt.callLater(root.reportFooter); }
    }
    // A view at its end stays there while rows and memory cards lay out, so
    // the newest card shows whole; a view the user scrolled up stays put.
    property bool atEnd: true
    Connections {
        target: layout.scrollArea
        function onContentYChanged() {
            if (root.page !== "chat") return;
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

    Pane {
        id: layout
        anchors.fill: parent
        // The strip the Jarvis orb, or its held question, takes at this
        // console's bottom edge while it stands over it (Service's
        // `orbStrip`) stays free of the console; at the top edge the
        // header's foot keeps it (orbGap).
        anchors.bottomMargin: root.values.orbStrip && root.values.orbStrip.edge === "bottom" ? root.values.orbStrip.height : 0
        container: "window"
        // Memory cards and a long transcript scroll inside the console, so
        // the window keeps its own height. The bubble places itself.
        maximumHeight: root.implicitHeight
        Component.onCompleted: scrollArea.keyboardScroll = true

        // The page's own row: the way back and its title, then the status
        // chip and the header's actions, the same on every page. A window
        // names no Settings page, so the console draws its own gear to the
        // Jarvis page. The row stands at the title row's top: the slot's
        // height is the row's own, so a place read from it would feed that
        // height back.
        titleContent: [ Item {
            id: pageHead
            width: Math.max(0, layout.contentWidth - headerActions.width - Theme.stack.inline)
            height: Math.max(backButton.height, titleLabel.implicitHeight)
            IconButton {
                id: backButton
                objectName: "backAction"
                visible: root.page !== "chat"
                // The glyph, not its box, stands on the content edge.
                x: -glyphStart
                anchors.verticalCenter: parent.verticalCenter
                size: "sm"
                iconName: "arrow-left"
                label: "Back"
                onClicked: root.back()
            }
            Label {
                id: titleLabel
                objectName: "pageTitle"
                role: "windowTitle"
                x: backButton.visible ? backButton.x + backButton.width + Theme.stack.inline : 0
                y: topForCapCenter(parent.height)
                width: Math.max(0, parent.width - x)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.pageTitle
            }
        }, Row {
            id: headerActions
            objectName: "consoleHeader"
            anchors.right: parent.right
            y: (pageHead.height - height) / 2
            spacing: Theme.stack.inline
            Badge {
                objectName: "statusChip"
                anchors.verticalCenter: parent.verticalCenter
                visible: root.statusLook.state !== "ready" || root.statusLook.statusTitle !== undefined
                text: root.statusLook.statusTitle ?? WidgetView.LOOKS[root.statusLook.state].title
                tone: WidgetView.LOOKS[root.statusLook.state].chip
            }
            // A press toggles a checked button's own state, so each of the
            // two binds it again to the page.
            IconButton {
                id: historyButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "historyAction"
                size: "sm"
                iconName: "clock"
                label: "History"
                checked: root.holds("history")
                onClicked: {
                    checked = Qt.binding(() => root.holds("history"));
                    root.openPage("history", historyButton);
                }
            }
            IconButton {
                id: tasksButton
                Keys.onPressed: event => root.traverseKey(event)
                objectName: "tasksAction"
                size: "sm"
                iconName: "inbox"
                label: "Your tasks"
                count: ownerTasks.openCount > 0 ? String(ownerTasks.openCount) : ""
                countRing: Theme.surface.level.sunken.background
                checked: root.holds("tasks")
                onClicked: {
                    checked = Qt.binding(() => root.holds("tasks"));
                    root.openPage("tasks", tasksButton);
                }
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
                    MenuItem { text: "Home folder"; onTriggered: root.shell.surfaces.openPage("vgs.jarvis", "Settings/home") }
                    MenuItem { text: "How long a message can be"; opensDialog: true; onTriggered: limitsHelp.show(text, root.messageLimit.info, moreMenu.keyChose) }
                    MenuItem { text: "What History keeps"; opensDialog: true; onTriggered: limitsHelp.show(text, root.historyLimit, moreMenu.keyChose) }
                    MenuItem {
                        text: "Close Jarvis"
                        iconName: "x"
                        visible: Session.canClose(root.state)
                        onTriggered: root.callControl("close")
                    }
                }
                // The help dialog of the two limits; the menu's plain entries
                // open it and it draws nothing here.
                InfoButton {
                    id: limitsHelp
                    visible: false
                    returnFocus: moreButton
                    function show(words, text, byKey) {
                        title = words;
                        info = text;
                        openInfo(byKey);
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
        } ]
        header: Column {
            id: pageTools
            x: (layout.contentWidth - width) / 2
            width: root.columnWidth
            spacing: Theme.stack.group
            // The strip the Jarvis orb, or its held question, takes at this
            // console's top edge while it stands over it (Service's
            // `orbStrip`), less what the title row above already keeps, so
            // the conversation starts below it.
            Item {
                id: orbGap
                width: parent.width
                height: root.values.orbStrip && root.values.orbStrip.edge === "top"
                    ? Math.max(0, root.values.orbStrip.height - layout.topPadding - layout.titleBlockHeight - layout.gap) : 0
            }
            Callout {
                id: signInNotice
                visible: root.page === "chat" && !root.blocked && text !== ""
                tone: "warning"
                text: root.statusLook.statusTitle === undefined ? ""
                    : "Jarvis needs an AI. [Choose one](page:vgs.jarvis/Settings/brain)"
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            // The main Jarvis's reachability, in the fixed header so a long
            // conversation never scrolls it away: a reading as a hint line,
            // and a route that cannot forward, or a main that did not
            // answer, which stops a forward, as a warning notice with the
            // reading's page link (design-system.md).
            LinkText {
                objectName: "mainReachLine"
                visible: root.page === "chat" && !root.blocked && text !== "" && !reachNotice.warns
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
                readonly property var connectTarget: reach?.cause === "main-unreachable"
                    ? WidgetView.tailscaleConnectTarget(root.shell) : null
                readonly property bool warns: reach !== undefined && reach !== null
                    && (reach.kind === "unavailable" || reach.kind === "satellite" && reach.cause !== "")
                visible: warns && root.page === "chat" && !root.blocked
                tone: "warning"
                title: connectTarget !== null && root.waitingForMain ? WidgetView.FORWARD_WAIT_TEXT : ""
                plain: connectTarget !== null
                text: !warns ? "" : connectTarget !== null ? "Tailscale is off, so requests for your main computer wait here."
                    : root.waitingForMain ? root.waitingWarning(reach) : root.reachText(reach)
                linkText: connectTarget !== null ? "Turn on Tailscale" : ""
                onActivated: {
                    if (connectTarget === null) return;
                    const result = connectTarget.open("Turn on Tailscale");
                    root.problem = result.ok ? "" : result.reason;
                    if (result.ok) root.shell.ipc.call("recheck-main-after-tailscale", "");
                }
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            // Owner Tasks' sections, over the list they filter.
            Tabs {
                id: taskFilter
                naturalWidths: true
                width: parent.width
                objectName: "taskFilter"
                visible: root.tasksShown && ownerTasks.list.kind !== "unsupported"
                Accessible.name: "Your tasks"
                model: ownerTasks.sectionNames
                currentIndex: ownerTasks.sectionKeys.indexOf(ownerTasks.section)
                onCurrentIndexChanged: {
                    if (currentIndex < 0 || currentIndex >= ownerTasks.sectionKeys.length) return;
                    ownerTasks.section = ownerTasks.sectionKeys[currentIndex];
                    layout.scrollArea.contentY = 0;
                }
            }
            // History's search and its filter.
            Row {
                visible: root.historyShown
                width: parent.width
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
                    }
                }
                ResultsFilter {
                    id: historyFilter
                    accessibleLabel: "Filter history"
                    model: ["All", "Conversations", "Coding tasks", "Problems"]
                    // Reserve the widest label at the advance Label's line
                    // breaker measures, which follows font changes
                    // (https://doc.qt.io/qt-6/qml-qtquick-fontmetrics.html#advanceWidth-method).
                    FontMetrics { id: filterMetrics; font: historyFilter.contentItem.font }
                    width: Math.max(minimumWidth, Math.ceil(Math.max(...model.map(label => filterMetrics.advanceWidth(label))))
                        + leftPadding + rightPadding + Theme.stack.inline)
                    currentIndex: root.historyType
                    onActivated: index => root.historyType = index
                }
            }
        }

        // The pages, one shown. Chat, the person's turns on their fill and
        // Jarvis's across the view, blank while no conversation has begun,
        // builds before the first frame, and the pages behind it in the
        // frames after that, or at once as one shows. The task list stands
        // apart from its blocks, since the header's count and the reply
        // editor read it whatever page shows.
        FirstView {
            id: chatView
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.columnWidth
            spacing: layout.bodySpacing

        NeedsAttention {
            id: attention
            width: root.columnWidth
            problems: root.page === "chat" && root.blocked ? [root.setupProblem] : []
            replyOf: () => root.setupReply
            onPressed: (row, button) => root.runSetup(row, button)
            onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
        }

        Column {
            id: chatPage
            visible: root.page === "chat" && !root.blocked
            width: root.columnWidth
            spacing: Theme.stack.row

            Repeater {
                id: transcriptList
                model: root.transcriptRows
                MessageRow {
                    required property var modelData
                    width: root.columnWidth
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
                    width: root.columnWidth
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
                            text: modelData.kind === "replace" ? "A changed note waits for you" : "A new note waits for you"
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
                                text: "Save note"
                                iconName: "check"
                                onClicked: root.answerMemory("confirm", modelData, index)
                            }
                            Button {
                                text: "Delete note"
                                iconName: "trash-2"
                                variant: "danger"
                                onClicked: root.answerMemory("discard", modelData, index)
                            }
                        }
                    }
                }
            }
            // Room under the newest row for a held question the Jarvis orb's
            // card shows over this console's bottom (Service's `orbStrip`),
            // so the list gives way above it and the message box stays put.
            Item {
                width: parent.width
                height: root.values.orbStrip && root.values.orbStrip.edge === "bottom" ? (root.values.orbStrip.card || 0) : 0
            }
        }

        OwnerTasks {
            id: ownerTasks
            objectName: "ownerTasks"
            visible: root.tasksShown
            width: root.columnWidth
            shell: root.shell
            values: root.values
            ready: root.state !== null
            shown: root.holds("tasks")
            onEditorAsked: source => {
                root.pushPage({ page: editing.action === "reply" ? "reply" : "snooze" }, source);
                taskReply.begin();
            }
            // The list follows the receipt a moment later, and takes the row
            // whose button would get the keys back with it.
            onAccepted: request => Qt.callLater(() => {
                if (!root.editorShown || editing === null || editing.id !== request.id) return;
                root.back();
                sent = request.action === "reply";
            })
        }

        // The task a reply or a snooze is for, whole, over its editor.
        FirstView.Block {
            id: editorPage
            visible: root.editorShown
            Column {
                id: editedTask
                readonly property var row: ownerTasks.editing === null ? null : ownerTasks.rowOf(ownerTasks.editing.id)
                width: root.columnWidth
                spacing: Theme.row.lineGap
                OwnerTasks.TaskText {
                    objectName: "editedText"
                    width: parent.width
                    text: ownerTasks.editing === null ? "" : ownerTasks.editing.text
                    onAddressActivated: url => ownerTasks.openWebLink(url)
                }
                Label {
                    visible: text !== ""
                    width: parent.width
                    role: "hint"
                    color: Theme.color.textMuted
                    text: editedTask.row === null ? "" : editedTask.row.status
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }
                OwnerTasks.TaskAnswer { answer: editedTask.row === null ? null : editedTask.row.answer }
            }
        }

        FirstView.Block {
            id: historyPage
            visible: root.historyShown
            ConsoleHistory {
                width: root.columnWidth
                spacing: 0
                shell: root.shell
                values: root.values
                ready: root.state !== null
                shown: root.holds("history")
                query: historySearch.text
                kind: root.historyKinds[root.historyType]
                problems: root.auditRows
                problem: root.problem
                onConversationAsked: (id, source) => root.pushPage({ page: "conversation", session: id }, source)
                onProblemAsked: row => root.problemAction(row)
                onProblemSaid: text => root.problem = text
                onFocusReleased: reason => layout.scrollArea.focusProxy.forceActiveFocus(reason)
            }
        }

        // One conversation read again, or Jarvis main's forwarded answer.
        FirstView.Block {
            id: conversationPage
            visible: root.page === "conversation"
            Column {
                width: root.columnWidth
                spacing: Theme.stack.row
                Label {
                    width: parent.width
                    visible: root.shownPage.answer === undefined
                    role: "bodyStrong"
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    text: root.openedSession === null ? "This conversation is deleted" : root.openedSession.title || "Conversation"
                }
                Label {
                    width: parent.width
                    visible: root.openedSession !== null
                    role: "hint"
                    text: root.openedSession === null ? "" : Timestamp.text(root.openedSession.started, Time.now.getTime()) + (root.openedSession.expired ? " · The beginning is deleted" : "")
                    color: Theme.color.textMuted
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: root.shownPage.answer !== undefined ? [{ role: "assistant", text: root.shownPage.answer }] : root.openedSession === null ? [] : root.openedSession.turns
                    MessageRow {
                        required property var modelData
                        width: root.columnWidth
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
                visible: root.page === "chat" && !root.blocked
                x: (layout.contentWidth - width) / 2
                width: root.columnWidth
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
                            disabledReason: root.speechOnly ? "This voice only hears." : ""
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
                                onActivated: index => root.askChoice("model", root.modelChoices, index, modelSelect)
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
                                onActivated: index => root.askChoice("effort", root.effortChoices, index, effortSelect)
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
                            onClicked: root.callControl("stop")
                        }
                    }
                }
            },
            TaskReply {
                id: taskReply
                visible: root.editorShown
                x: (layout.contentWidth - width) / 2
                width: root.columnWidth
                tasks: ownerTasks
            }
        ]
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
            actions: [{ label: model ? "Change model" : "Change", role: "accept" }, { label: "Cancel", role: "cancel" }]
            onAccepted: root.closeChoice(true)
            onRejected: root.closeChoice(false)
        }
    }
}
