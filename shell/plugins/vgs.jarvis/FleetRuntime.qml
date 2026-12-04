import QtQuick
import Quickshell

// The watch can stop outside VGS, so revisit its state on every Setup
// opening as well as after terminals that can change the home or its role.
LocalRuntime {
    statusKey: "setupFleet"
    tuiName: "setup-home"
    program: String(Qt.resolvedUrl("backend/fleet-setup.js")).replace(/^file:\/\//, "")
    command: ["node", program, "--tree", Quickshell.shellDir + "/..", "status", shell === null ? "" : shell.settings.home]
    readonly property bool setupViewed: shell !== null && shell.status.viewedTab === "Setup"
    readonly property var cloneEndedAt: shell?.tui.state["clone-home"]?.endedAt ?? null
    readonly property var repairEndedAt: shell?.tui.state["repair-watch"]?.endedAt ?? null
    readonly property var mainHostEndedAt: shell?.tui.state["main-host"]?.endedAt ?? null
    onSetupViewedChanged: if (setupViewed) refresh()
    onCloneEndedAtChanged: if (cloneEndedAt !== null) refresh()
    onRepairEndedAtChanged: if (repairEndedAt !== null) refresh()
    onMainHostEndedAtChanged: if (mainHostEndedAt !== null) refresh()
    onCommandChanged: refresh()
}
