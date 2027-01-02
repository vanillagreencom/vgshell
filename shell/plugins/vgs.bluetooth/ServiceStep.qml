import QtQuick
import qs.Commons
import qs.Ui

// REVISIT(D175): Independent tasks could need separate setup actions.
// Both Bluetooth views need the service before they can show devices.
// Other tools can be missing while pairing or connecting still works.
NeedsAttention {
    id: root

    required property var shell
    property string refusal: ""
    readonly property bool blocked: problems.length > 0
    readonly property Item firstAction: blocked ? rowOf(problems[0].key)?.firstAction ?? null : null

    problems: {
        if (shell === null) return [];
        const status = shell.status;
        const rows = SetupState.setupProblems(status.rows, status.requirements, status.setupLifecycle);
        const service = rows.find(row => row.key === "service");
        if (service === undefined) return [];
        const missing = rows.find(row => row.key === SetupState.toolKey("org.bluez"));
        return [missing ?? service];
    }
    replyOf: () => refusal
    onPressed: (problem, button) => {
        const reply = button.kind === "install" ? shell.requirements.offer(button.commands) : shell.status.act(problem.key);
        refusal = reply === "ok" || reply === "satisfied" ? "" : "VGS could not open the setup for Bluetooth. Try again.";
        if (refusal !== "") console.warn("bluetooth: setup " + reply);
    }
}
