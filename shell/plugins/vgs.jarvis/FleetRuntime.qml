import QtQuick
import Quickshell

// The watch can stop outside VGS. Follow it while a satellite's Setup
// page is visible and reread after terminals that can change its state.
LocalRuntime {
    id: root

    statusKey: "setupFleet"
    tuiName: "setup-home"
    program: String(Qt.resolvedUrl("backend/fleet-setup.js")).replace(/^file:\/\//, "")
    command: ["node", program, "--tree", Quickshell.shellDir + "/..", "status", shell === null ? "" : shell.settings.home]
    property bool satellite: false
    readonly property bool setupViewed: shell !== null && shell.status.viewedTab === "Setup"
    readonly property var cloneEndedAt: shell?.tui.state["clone-home"]?.endedAt ?? null
    readonly property var repairEndedAt: shell?.tui.state["repair-watch"]?.endedAt ?? null
    readonly property var mainHostEndedAt: shell?.tui.state["main-host"]?.endedAt ?? null
    onSetupViewedChanged: if (setupViewed) refresh()
    onCloneEndedAtChanged: if (cloneEndedAt !== null) refresh()
    onRepairEndedAtChanged: if (repairEndedAt !== null) refresh()
    onMainHostEndedAtChanged: if (mainHostEndedAt !== null) refresh()
    onCommandChanged: refresh()

    Timer {
        interval: 5000
        repeat: true
        running: root.setupViewed && root.satellite
        onTriggered: root.refresh()
    }
}
