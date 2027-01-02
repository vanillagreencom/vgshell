import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "AutomationsLogic.js" as Engine
import "AutomationsViewLogic.js" as View

// The Automations application window. It edits drafts and reads history
// through bin/automations only; the engine remains the store, scheduler and
// run-record owner.
FocusScope {
    id: root

    property var shell: null
    readonly property var screen: shell === null ? null : shell.screens.current
    property string place: "automations"
    property bool editorOpen: false
    property var automations: []
    property string listState: "pending"
    property string historyState: "pending"
    // The newest `history --json` rows, and the ones the History page
    // shows. The page places its rows again whenever historyRows changes,
    // so it takes historyAnswer only while it is shown, and once more when
    // the History tab opens.
    property var historyAnswer: []
    property var historyRows: []
    property var draft: View.blankDraft(Date.now(), Engine)
    property var previewRows: []
    property string previewSummary: ""
    property var notice: ({ tone: "neutral", text: "", detail: "" })
    property string confirmAction: ""
    property string confirmTarget: ""
    property string confirmName: ""
    property var testRun: null
    property string testTranscript: ""
    property string testTranscriptPath: ""
    property real testStartedAt: 0
    property string listStoreFile: ""
    property string listRunsDir: ""
    // Which draft the editor holds: it moves when another draft loads,
    // never on a field edit, so a save's reply lands on the draft it saved.
    property int draftKey: 0
    // The preview request whose answer the panel may still take.
    property int previewToken: 0
    // A save of the shown draft is in flight: a second Save waits for its
    // reply, so a new draft is added once and edited after.
    property bool saving: false
    // A request of open() that names an automation, { id, remove }, held
    // until a list that holds it arrives: a window the host builds anew
    // starts with no automations, and its first list comes later.
    property var heldOpen: null

    readonly property var templates: View.TEMPLATES
    readonly property var validationResult: View.validation(draft, Engine, Date.now())
    readonly property string previewFirst: previewRows.length > 0 ? String(previewRows[0]) : ""
    readonly property int listCurrent: automationList.current
    // The stored automation the editor's draft edits, undefined for a new
    // draft or one that left the store.
    readonly property var draftRow: draft.saved ? automations.find(item => item.id === draft.id) : undefined
    readonly property var draftPending: draftRow === undefined ? null : draftRow.pending
    readonly property bool draftDirty: View.draftChanged(draft, draftRow, Engine)
    // A save was accepted and the list that shows it stored has not come
    // yet: the save bar reads Saved once the draft matches the store.
    property bool savedUnseen: false
    onDraftDirtyChanged: {
        if (draftDirty || !savedUnseen) return;
        savedUnseen = false;
        editor.confirmSaved();
    }

    implicitWidth: Math.floor(Math.min(Theme.size.window.width, OverlayState.room(screen).width))
    implicitHeight: Math.floor(Math.min(Theme.size.panel.maxHeight, OverlayState.windowRoom(screen).height))
    focus: true

    function open(payloadJson) {
        const payload = payloadJson ? JSON.parse(payloadJson) : {};
        if (payload === null || typeof payload !== "object" || Array.isArray(payload)) throw new Error("payload must be an object");
        // A sync job's draft or Remove that another plugin asked for keeps
        // an unsaved edit: the summon is refused, and the sender says why.
        if ((payload.sync !== undefined || payload.remove !== undefined) && editorOpen && draftDirty)
            throw new Error("the editor holds an unsaved change");
        // Only the unsaved change refuses such a request here, so the
        // service (Service.qml syncJob) tells the user that cause.
        place = "automations";
        heldOpen = null;
        if (payload.new === true) newDraft();
        else if (payload.sync !== undefined) {
            const sync = payload.sync;
            if (sync === null || typeof sync !== "object" || !Array.isArray(sync.available) || !sync.available.every(engine => typeof engine === "string"))
                throw new Error("payload.sync must be an object with an `available` list of engines");
            newDraft(View.syncDraft(sync.available, Date.now(), Engine));
        } else if (payload.remove !== undefined || payload.id !== undefined) {
            const id = payload.remove !== undefined ? payload.remove : payload.id;
            if (typeof id !== "string") throw new Error("payload.id and payload.remove must name an automation");
            heldOpen = { id: id, remove: payload.remove !== undefined };
            openHeld(false);
        } else {
            editorOpen = false;
            Qt.callLater(() => automationList.focusList());
        }
        refreshAll();
    }

    // Open the held request's automation once the list holds it, with the
    // Remove question for a Remove. FINAL marks a list that arrived after
    // the request: an automation it does not hold is gone, and the window
    // says so.
    function openHeld(final) {
        if (heldOpen === null) return;
        const held = heldOpen;
        if (automations.some(row => row.id === held.id)) {
            heldOpen = null;
            selectAutomation(held.id);
            if (held.remove) removeAutomation(held.id);
        } else if (final) {
            heldOpen = null;
            setNotice("danger", "This automation is no longer listed. Choose another automation.", "");
        }
    }

    function close() {}

    // A tab or a page change hands the keys to the page it shows, so the
    // keyboard follows what the pointer chose.
    function focusPage() {
        if (place === "history") history.forceActiveFocus();
        else if (editorOpen) editor.focusName();
        else automationList.focusList();
    }
    onPlaceChanged: {
        showHistory();
        Qt.callLater(focusPage);
    }

    function setNotice(tone, text, detail) {
        notice = { tone: tone, text: text, detail: detail || "" };
    }

    function friendlyFailure(failure) {
        return Engine.failureText(failure);
    }

    function run(args, done) {
        client.request(args, (ok, stdoutText, stderrText, failure) => {
            if (!ok) setNotice("danger", friendlyFailure(failure));
            if (done !== undefined) done(ok, stdoutText, stderrText, failure);
        });
    }

    function runJson(args, done) {
        client.requestJson(args, (ok, doc, failure) => {
            if (!ok) {
                setNotice("danger", friendlyFailure(failure));
                if (done) done(false, null);
            }
            else if (done) done(true, doc);
        });
    }

    function refreshAll() {
        refreshList();
        refreshHistory();
        updatePreview();
    }

    function refreshList() {
        runJson(["list", "--json"], (ok, doc) => {
            if (ok) listArrived(doc);
            if (ok || listState === "pending") listState = ok ? "ready" : "failed";
        });
    }

    // DOC, a `list --json` answer, is the window's list now.
    function listArrived(doc) {
        automations = doc.automations;
        listStoreFile = doc.storeFile || "";
        listRunsDir = doc.runsDir || "";
        if (draftPending !== null) testRun = null;
        if (automations.some(row => row.pending !== null)) historyFollow.restart();
        // The shown automation left the store, through this window's
        // Remove or any other caller: its draft goes, and the editor
        // returns to the list rather than opening a blank draft.
        if (draft.saved && !automations.some(row => row.id === draft.id)) {
            loadDraft(View.blankDraft(Date.now(), Engine));
            if (editorOpen) {
                editorOpen = false;
                Qt.callLater(() => automationList.focusList());
            }
        }
        openHeld(true);
    }

    function refreshHistory() {
        runJson(["history", "--json"], (ok, doc) => {
            if (ok || historyState === "pending") historyState = ok ? "ready" : "failed";
            if (!ok) return;
            historyAnswer = doc.rows;
            showHistory();
            followTestRun();
        });
    }

    function showHistory() {
        if (place === "history" && historyRows !== historyAnswer) historyRows = historyAnswer;
    }

    function filteredHistoryGroups(id) {
        const rows = id === "" ? historyRows : historyRows.filter(row => row.automation === id);
        return View.historyGroups(rows, Date.now() - Engine.HISTORY_DAYS_MAX * Engine.DAY_MS);
    }

    function replaceDraft(next) {
        draft = next;
        previewSoon.restart();
    }

    function loadDraft(next) {
        draftKey += 1;
        savedUnseen = false;
        replaceDraft(next);
    }

    function updateDraft(key, value) {
        const next = View.clone(draft);
        // Qt 6.12 wraps arrays and objects carried by a var signal. The
        // draft owns plain values, as validation and the engine expect.
        next[key] = value !== null && typeof value === "object" ? View.clone(value) : value;
        // A sync job's form writes its command.
        if (key === "sync") next.command = View.syncCommand(next.sync);
        if (key === "start" && next.yearlyEdited !== true) {
            const parts = View.startDateParts(value, Engine);
            if (parts !== null) {
                next.yearlyMonth = parts.month;
                next.yearlyDay = parts.day;
            }
        } else if (key === "yearlyMonth" || key === "yearlyDay") {
            next.yearlyEdited = true;
        }
        replaceDraft(next);
    }

    // Open the editor on a new DRAFT, a blank one when none is given, such
    // as the sync job's draft Local Sync's Add asks for.
    function newDraft(draft) {
        place = "automations";
        editorOpen = true;
        testRun = null;
        testTranscript = "";
        testStartedAt = 0;
        setNotice("neutral", "", "");
        loadDraft(draft === undefined ? View.blankDraft(Date.now(), Engine) : draft);
        Qt.callLater(() => editor.focusName());
    }

    function selectAutomation(id) {
        const row = automations.find(item => item.id === id);
        if (row === undefined) return "unknown: " + id;
        place = "automations";
        editorOpen = true;
        testRun = null;
        testTranscript = "";
        testStartedAt = 0;
        setNotice("neutral", "", "");
        loadDraft(View.draftFromAutomation(row, Engine));
        Qt.callLater(() => editor.focusName());
        return "ok";
    }

    function duplicateAutomation(id) {
        const row = automations.find(item => item.id === id);
        if (row === undefined) return "unknown: " + id;
        place = "automations";
        editorOpen = true;
        loadDraft(View.duplicateDraft(row, automations.map(item => item.name), Engine));
        setNotice("info", "Duplicated " + row.name + ".", "The copy stays paused until you save it.");
        return "ok";
    }

    function applyTemplate(key) {
        const template = View.TEMPLATES.find(item => item.key === key);
        if (template === undefined) return "unknown: " + key;
        place = "automations";
        editorOpen = true;
        loadDraft(View.templateDraft(template, Date.now(), Engine));
        setNotice("neutral", "", "");
        return "ok";
    }

    function saveDraft() {
        const checked = validationResult;
        if (!checked.ok) {
            setNotice("danger", "Correct the marked fields first.", Object.keys(checked.errors).map(key => checked.errors[key]).join(" "));
            return "refused: draft=invalid";
        }
        if (saving) {
            setNotice("info", "Saving…", "Wait until it is saved.");
            return "refused: saving";
        }
        const requestDraft = View.clone(draft);
        const requestKey = draftKey;
        const definition = JSON.stringify(View.definitionFromDraft(requestDraft, Engine));
        const args = requestDraft.saved ? ["edit", requestDraft.id, "--definition", definition] : ["add", "--definition", definition];
        saving = true;
        run(args, (ok, out) => {
            saving = false;
            if (!ok) return;
            const next = View.saveCompletionDraft(draft, requestDraft, requestKey, draftKey, out);
            if (next === null) {
                refreshAll();
                return;
            }
            draft = next;
            setNotice("success", "Saved " + draft.name + ".", "");
            savedUnseen = true;
            refreshAll();
        });
        return "ok";
    }

    // Discard drops the editor's change: a saved draft reads its stored
    // automation again, and a new draft goes, back to the list.
    function discardDraft() {
        if (draftRow !== undefined) {
            loadDraft(View.draftFromAutomation(draftRow, Engine));
            setNotice("neutral", "", "");
            return;
        }
        loadDraft(View.blankDraft(Date.now(), Engine));
        editorOpen = false;
        automationList.focusList();
    }

    function runNow(id) {
        const target = id || draft.id;
        if (target === "") {
            setNotice("danger", "Save first.", "");
            return "refused: unsaved";
        }
        testStartedAt = Date.now();
        testRun = null;
        testTranscript = "";
        testTranscriptPath = "";
        run(["run-now", target], ok => {
            if (!ok) return;
            setNotice("info", "Starting.", "");
            refreshAll();
            historyFollow.restart();
        });
        return "ok";
    }

    function cancelPending(id) {
        run(["cancel", id], (ok, out) => {
            if (!ok) return;
            setNotice("info", String(out).trim().split("\n").pop() === "cancelled=none" ? "This run is not waiting any more." : "Waiting run cancelled.", "");
            refreshAll();
        });
    }

    function followTestRun() {
        if (testStartedAt === 0 || draft.id === "") return;
        // A prior cancellation is history, never the result of a new
        // request whose command has not passed its prerequisite yet.
        if (draftPending !== null) {
            testRun = null;
            return;
        }
        const rows = historyAnswer.filter(row => row.automation === draft.id && row.startedAt >= testStartedAt);
        if (rows.length === 0) return;
        const row = rows[0];
        testRun = row;
        if (row.transcript !== "") {
            if (row.transcript !== testTranscriptPath) {
                testTranscriptPath = row.transcript;
                transcriptReader.path = row.transcript;
            }
            transcriptReader.reload();
        }
        if (row.outcome === "running") historyFollow.restart();
        else setNotice(row.tone === "danger" ? "danger" : row.tone === "success" ? "success" : "info", "Test run: " + View.outcomeLabel(row.outcome) + ".", row.exitCode === null ? "" : "Exit code " + row.exitCode);
    }

    function toggleEnabled(id, enabled) {
        run([enabled ? "enable" : "disable", id], ok => { if (ok) refreshList(); });
    }

    function removeAutomation(id) {
        const row = automations.find(item => item.id === id);
        confirmAction = "remove";
        confirmTarget = id;
        confirmName = row === undefined ? id : row.name;
    }

    function clearHistory(id) {
        confirmAction = "clear";
        confirmTarget = id === undefined ? "" : id;
        const row = automations.find(item => item.id === confirmTarget);
        confirmName = confirmTarget === "" ? "all automations" : row === undefined ? confirmTarget : row.name;
    }

    function acceptConfirm() {
        const action = confirmAction;
        const target = confirmTarget;
        confirmAction = "";
        confirmTarget = "";
        if (action === "remove") {
            run(["remove", target], ok => {
                if (!ok) return;
                setNotice("success", "Removed " + confirmName + ".", "");
                editorOpen = false;
                refreshAll();
            });
        } else if (action === "clear") {
            run(["clear", target === "" ? "--all" : target], ok => {
                if (!ok) return;
                setNotice("success", "History cleared for " + confirmName + ".", "");
                refreshHistory();
            });
        }
    }

    function openTranscript(path) {
        const reply = path === "" ? "refused: transcript=missing"
            : shell === null ? "refused: shell=none" : shell.tui.run("transcript", [path]);
        if (reply !== "ok") setNotice("danger", View.transcriptProblem(reply), "");
        return reply;
    }

    function copyCommand() {
        commandCopy.copy();
        setNotice("success", "Command copied.", "");
    }

    function updatePreview() {
        const checked = validationResult;
        const token = ++previewToken;
        previewSummary = View.summary(draft, Engine);
        if (checked.schedule === null || Engine.scheduleError(checked.schedule) !== "") {
            previewRows = [];
            return;
        }
        runJson(["preview", "--schedule", JSON.stringify(checked.schedule), "--count", "5"], (ok, doc) => {
            // A later edit asked again, or made the rule invalid: this
            // answer is for a rule the editor no longer shows.
            if (token !== previewToken) return;
            if (!ok) { previewRows = []; return; }
            previewSummary = doc.summary;
            previewRows = doc.occurrences;
        });
    }

    // Ctrl+N and Ctrl+S reach the window from whichever control holds the
    // keys, since no field takes them, as every VGS window takes its keys.
    Keys.onPressed: event => {
        if (event.modifiers !== Qt.ControlModifier) return;
        if (event.key === Qt.Key_N) {
            newDraft();
            event.accepted = true;
        } else if (event.key === Qt.Key_S && editorOpen) {
            saveDraft();
            event.accepted = true;
        }
    }
    Keys.onEscapePressed: event => {
        if (confirmAction !== "") {
            confirmAction = "";
            event.accepted = true;
        } else if (editorOpen) {
            editorOpen = false;
            automationList.focusList();
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    Component.onCompleted: refreshAll()


    EngineClient { id: client }

    Timer { id: previewSoon; interval: 200; onTriggered: root.updatePreview() }
    // Pending liveness and diagnostics come from the engine, never a QML
    // connectivity watcher. Reuse the test-run follow path for their reads.
    Timer { id: historyFollow; interval: root.automations.some(row => row.pending !== null) ? Engine.PENDING_REFRESH_MS : 500; onTriggered: { root.refreshHistory(); root.refreshList(); } }
    Timer { id: listSoon; interval: 250; onTriggered: root.refreshList() }
    // A run's start, its end and the prune after it each change the runs
    // folder's count; one quiet spell lists and reads the history once.
    Timer {
        id: runsSoon
        interval: 250
        onTriggered: {
            root.refreshHistory();
            root.refreshList();
        }
    }

    FolderListModel {
        folder: root.listRunsDir === "" ? "" : "file://" + root.listRunsDir
        nameFilters: ["*.json"]
        showDirs: false
        onCountChanged: if (root.listRunsDir !== "" && String(folder) === "file://" + root.listRunsDir) runsSoon.restart()
    }

    LazyLoader {
        active: root.listStoreFile !== ""
        WatchedFile {
            path: root.listStoreFile
            onChanged: listSoon.restart()
            onLoaded: content => listSoon.restart()
            onLoadFailed: error => listSoon.restart()
        }
    }

    FileView {
        id: transcriptReader
        printErrors: false
        onLoaded: root.testTranscript = text()
        onLoadFailed: error => {
            console.warn("automations: transcript=" + path + " error=" + error);
            root.testTranscript = "VGS could not read this run’s output. Try opening it again in History or choose another run.";
        }
    }

    Column {
        anchors.fill: parent
        spacing: 0

        Pane {
            id: tabsPane
            width: parent.width
            height: tabsContent.implicitHeight + 2 * Theme.inset.window
            container: "window"
            bodySpacing: Theme.space.sm

            Column {
                id: tabsContent
                width: parent.width
                spacing: Theme.space.sm
                Tabs {
                    width: parent.width
                    model: ["Automations", "History"]
                    currentIndex: root.place === "history" ? 1 : 0
                    onCurrentIndexChanged: {
                        root.place = currentIndex === 0 ? "automations" : "history";
                        if (root.place === "history") root.editorOpen = false;
                    }
                }
                Label {
                    width: parent.width
                    role: "hint"
                    text: root.notice.text + (root.notice.detail === "" ? "" : " " + root.notice.detail)
                    color: root.notice.tone === "danger" ? Theme.color.danger : root.notice.tone === "success" ? Theme.color.success : Theme.color.textMuted
                    visible: root.notice.text !== ""
                    wrapMode: Text.Wrap
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - tabsPane.height
            clip: true

            AutomationListPage {
                id: automationList
                readState: root.listState
                anchors.fill: parent
                visible: root.place === "automations" && !root.editorOpen
                focus: visible
                panel: root
                onNewRequested: root.newDraft()
                onTemplateRequested: key => root.applyTemplate(key)
                onOpenRequested: id => root.selectAutomation(id)
                onDuplicateRequested: id => root.duplicateAutomation(id)
                onRemoveRequested: id => root.removeAutomation(id)
                onRunRequested: id => root.runNow(id)
                onCancelRequested: id => root.cancelPending(id)
                onToggleRequested: (id, enabled) => root.toggleEnabled(id, enabled)
            }

            AutomationEditorPage {
                id: editor
                anchors.fill: parent
                visible: root.place === "automations" && root.editorOpen
                focus: visible
                panel: root
                draft: root.draft
                validation: root.validationResult
                summary: root.previewSummary
                previewRows: root.previewRows
                testRun: root.testRun
                testTranscript: root.testTranscript
                pending: root.draftPending
                dirty: root.draftDirty
                onDiscardRequested: root.discardDraft()
                onBackRequested: { root.editorOpen = false; automationList.focusList(); }
                onSaveRequested: root.saveDraft()
                onTestRequested: root.runNow(root.draft.id)
                onCancelRequested: root.cancelPending(root.draft.id)
                onCopyRequested: root.copyCommand()
                onRemoveRequested: root.removeAutomation(root.draft.id)
                onOpenTranscriptRequested: path => root.openTranscript(path)
                onChange: (key, value) => root.updateDraft(key, value)
            }

            HistoryPage {
                id: history
                readState: root.historyState
                anchors.fill: parent
                visible: root.place === "history"
                focus: visible
                panel: root
                onClearRequested: id => root.clearHistory(id)
                onOpenRequested: transcript => root.openTranscript(transcript)
            }
        }
    }

    CodeLine {
        id: commandCopy
        visible: false
        text: root.draft.command
        copyLabel: "Copy command"
    }

    ConfirmFlow {
        action: root.confirmAction
        subject: root.confirmAction === "remove" ? "Remove " + root.confirmName + "?" : "Clear history for " + root.confirmName + "?"
        message: root.confirmAction === "remove" ? "Its history and saved output are deleted too. You cannot undo this." : "All finished runs and their output are deleted. You cannot undo this. A run that has not finished stays."
        onRejected: root.confirmAction = ""
        onAccepted: root.acceptConfirm()
    }
}
