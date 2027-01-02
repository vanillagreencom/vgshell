import QtQuick
import qs.Commons
import qs.Ui

// The Agent Debug window's recovery choice: a diagnosis whose saved message
// target could not open, with a one-off Claude Code or Codex choice. The
// service holds the diagnosis; the choice asks it through the plugin's
// IPC. Recovery.qml shows it.
FocusScope {
    id: root
    property var shell: null
    property string reason: ""
    property string problem: ""
    property bool waiting: false
    readonly property Item initialFocus: cancelButton
    implicitHeight: layout.implicitHeight

    // Read the diagnosis the service holds.
    function open() {
        problem = "";
        const reply = shell.ipc.call("recovery", "");
        const current = reply.indexOf("{") === 0 ? JSON.parse(reply) : null;
        waiting = current !== null && current.waiting === true;
        reason = current === null ? "VGS could not read the diagnosis. Close this window and try again."
            : waiting ? current.reason : "No failure is open here. Choose Find out why on a notification about a failure.";
    }
    // The window closed on this choice, or turned to another: the diagnosis
    // goes.
    function discard() {
        shell.ipc.call("recover", "cancel");
    }
    function choose(agent) {
        const reply = shell.ipc.call("recover", agent);
        if (reply === "ok") shell.surfaces.hide("window");
        else if (reply === "refused: recovery=choice") problem = "This diagnosis is no longer waiting. Close this window and ask again.";
        else if (reply === "refused: recovery=agent-missing") problem = "Install " + (agent === "claude" ? "Claude Code" : "Codex") + " in Dev Tools, then try again.";
        else if (reply === "busy" || reply.endsWith(" reason=busy")) problem = "A diagnosis is already open. Finish it, then try again.";
        else if (reply.endsWith(" reason=busy-other")) problem = "Another window is using the terminal. Finish there, then try again.";
        else if (reply.endsWith(" reason=launcher-missing")) problem = Reply.line(reply);
        else problem = "VGS could not open the diagnosis. It could not tell why. Choose an agent to try again.";
    }
    function missing(agent) {
        if (!waiting) return reason;
        return shell === null || shell.requirements.missing.indexOf(agent) !== -1
            ? "To diagnose this failure, install " + (agent === "claude" ? "Claude Code" : "Codex") + " in Dev Tools." : "";
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        title: "Cannot open the diagnosis"
        header: Label {
            width: layout.contentWidth
            text: root.reason
            color: Theme.color.warning
            wrapMode: Text.Wrap
        }
        Label { width: parent.width; text: "Your saved agent stays the same."; wrapMode: Text.Wrap }
        Label { width: parent.width; visible: root.problem !== ""; text: root.problem; color: Theme.color.danger; wrapMode: Text.Wrap }
        footer: RowActions {
            Button { text: "Claude Code"; disabledReason: root.missing("claude"); onClicked: root.choose("claude") }
            Button { text: "Codex"; disabledReason: root.missing("codex"); onClicked: root.choose("codex") }
            Button { id: cancelButton; text: "Cancel"; variant: "secondary"; onClicked: root.shell.surfaces.hide("window") }
        }
    }
}
