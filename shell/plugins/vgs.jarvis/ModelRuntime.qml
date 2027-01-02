import QtQuick
import "SetupGate.js" as Gate

// Read the local model only on Settings, or once to finish a successful
// setup or removal. A status read never runs the install or its test.
LocalRuntime {
    id: root
    required property Item accounts
    property bool viewed: false
    readonly property bool pageOpen: viewed && shell !== null
    readonly property double startedAt: Date.now()
    readonly property var removal: shell === null ? null : shell.tui.state["remove-model"]
    readonly property bool installing: !!tuiState?.running
    readonly property bool removing: !!removal?.running
    property var setupSeen: null
    property var removeSeen: null
    property string completion: ""
    // Only an unsuccessful settings save in this session earns a retry.
    // Keep the confirmed names while hidden, never replay a stored receipt.
    property var failedRemoval: null
    automatic: false
    canRead: () => (viewed || completion !== "") && !tuiState?.running && !removal?.running
    statusKey: "localModel"
    tuiName: "setup-model"
    command: ["python3", "-I", program, "model", "status"]
    shape: value => Gate.localModelStep(value, shell.settings, accounts.ollama,
                                      installing || removing ? null : failedRemoval)

    // A fresh facade need not change the row. Track what the page draws,
    // including changes to the account identity or a backup awaiting retry.
    // Leave the binding before publishing, since a write can replace shell.
    readonly property string presentation: pageOpen && reading !== null ? JSON.stringify(shape(reading)) : ""
    property string published: ""
    onPresentationChanged: if (presentation !== "") Qt.callLater(publishIfViewed)
    onPageOpenChanged: {
        if (pageOpen) Qt.callLater(check);
        else if (completion === "") reading = null;
    }
    onInstallingChanged: if (installing && pageOpen) Qt.callLater(check)
    onRemovingChanged: if (removing && pageOpen) Qt.callLater(check)
    onTuiStateChanged: finish(tuiState, "setup")
    onRemovalChanged: finish(removal, "remove")

    function publishIfViewed() {
        if (presentation === "" || presentation === published) return;
        published = presentation;
        republish();
    }

    function check() {
        if (!viewed || shell === null) return "refused: action=localModel reason=not-offered";
        if (tuiState?.running || removal?.running) {
            reading = { tone: "info", text: removal?.running ? "Removing the local model" : "Setting up" };
            publishIfViewed();
        } else {
            reading = { tone: "info", text: "Checking this computer" };
            publishIfViewed();
            refresh();
        }
        return "ok";
    }

    function retryRemoval() {
        if (!viewed || shell === null || tuiState?.running || removal?.running
                || !Gate.needsRemovalRetry(shell.settings, accounts.ollama, failedRemoval))
            return "refused: action=localModel reason=not-offered";
        if (accounts.removeLocalModels(failedRemoval)) failedRemoval = null;
        publishIfViewed();
        return "ok";
    }

    function finish(run, action) {
        if (!run || run.running || !run.endedAt) return;
        const seen = action === "setup" ? setupSeen : removeSeen;
        if (run.endedAt === seen || Date.parse(run.endedAt) < startedAt) return;
        if (action === "setup") setupSeen = run.endedAt;
        else removeSeen = run.endedAt;
        if (Gate.localModelCompletion(run, startedAt, seen)) {
            failedRemoval = null;
            completion = action;
            refresh();
        } else if (viewed) check();
    }

    onRefreshed: {
        // LocalRuntime has already published this answer. Only a change
        // caused by the settings save should produce another write.
        published = presentation;
        if (completion === "") return;
        const action = completion;
        completion = "";
        const ok = action === "setup" ? accounts.applyLocalModel(reading.model, reading.noCloud)
            : accounts.removeLocalModels(reading.removed);
        if (!ok && action === "remove") failedRemoval = reading.removed;
        if (!ok && action === "setup") {
            reading = { tone: "warning", text: "Jarvis could not save your choice. Set up the local model again to retry.",
                action: "setup", aside: true };
        }
        if (viewed) publishIfViewed();
        else reading = null;
    }
}
