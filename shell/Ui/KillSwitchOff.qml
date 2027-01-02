import QtQuick
import qs.Commons
import qs.Ui

// Keep the confirmation inside the host. A layer window takes the popup's
// grab and closes the flyout. The same warning covers a deliberate VPN
// disconnect, whose caller still owns the profile change.
Column {
    id: root
    property Item host: null
    property real corner: 0
    property var system: null
    property bool showButton: true
    property bool observedBlock: false
    property string hint: ""
    property var question: null
    property var result: null
    property bool pending: false
    readonly property bool asking: question !== null
    readonly property var step: system?.state?.["vpn-kill-switch"]
    readonly property string setup: step ? step.state + "/" + step.reason : ""
    // Only the inventory's positive absence reading rules out a block.
    // A missing probe, partial setup or unreadable inventory still offers recovery.
    readonly property bool available: typeof system?.turnOffKillSwitch === "function" && (observedBlock || setup !== "needed/never-set-up")
    readonly property bool releasing: step?.releasing === true
    readonly property string warning: "Programs can then use the internet without the VPN."
    readonly property Item focusItem: release
    readonly property real dialogHeight: dialog.implicitHeight + 2 * Theme.dialog.margin

    spacing: Theme.stack.group
    visible: host !== null && ((available && showButton) || asking || pending || result !== null)
    onSetupChanged: result = null
    onReleasingChanged: if (releasing) result = null
    onVisibleChanged: if (!visible) clear()

    function clear() {
        question = null;
        result = null;
        pending = false;
    }

    function ask(title, label, action, restore, source) {
        if (host === null || asking || pending || releasing) return;
        question = { title: title, label: label, action: action, restore: restore,
            anchorY: source.mapToItem(host, 0, source.height / 2).y };
        Qt.callLater(() => { if (root.asking) dialog.takeFocus(); });
    }

    function askOff(source) {
        if (available)
            ask("Turn off the VPN kill switch?", "Turn off", root.turnOff, () => source.forceActiveFocus(Qt.TabFocusReason), source);
    }

    function answer(accepted) {
        const current = question;
        if (current === null) return;
        question = null;
        if (accepted && !releasing) current.action();
        Qt.callLater(current.restore);
    }

    function turnOff() {
        pending = true;
        result = null;
        const reply = system.turnOffKillSwitch(end => {
            if (!root.pending) return;
            if (root.visible && !root.releasing) root.result = Reply.killSwitchResult(end);
            root.pending = false;
        });
        if (reply === "ok") return;
        pending = false;
        result = { tone: "warning", text: reply === "busy" ? "Finish the open kill switch request and try again."
            : reply === "refused: tui=core/vpn-kill-switch-off reason=launcher-missing" ? "VGS could not open a terminal. Reinstall VGS and try again."
            : "VGS could not start the request. Open this page again and try again." };
    }

    Label {
        width: parent.width
        visible: release.visible && root.hint !== ""
        role: "body"
        text: root.hint
        wrapMode: Text.Wrap
    }
    Button {
        id: release
        objectName: "vpn-kill-switch-off"
        visible: root.showButton && root.available
        text: "Turn off the VPN kill switch"
        variant: "secondary"
        disabledReason: root.pending || root.releasing ? "Finish the open kill switch request first." : ""
        onClicked: root.askOff(release)
    }
    Callout {
        objectName: "vpn-kill-switch-result"
        width: parent.width
        visible: root.result !== null
        text: root.result === null ? "" : root.result.text
        tone: root.result === null ? "info" : root.result.tone
    }
    Scrim {
        parent: root.host ?? root
        visible: root.host !== null && root.asking
        radius: root.corner
        onClicked: dialog.takeFocus()
    }
    Dialog {
        id: dialog
        objectName: "vpn-kill-switch-confirm"
        parent: root.host ?? root
        z: 1
        visible: root.host !== null && root.asking
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.host === null ? 0 : Math.min(implicitWidth, root.host.width)
        readonly property real anchorY: root.asking ? root.question.anchorY : 0
        y: root.host === null ? 0 : Math.max(0, Math.min(root.host.height - height, anchorY - height / 2))
        title: root.asking ? root.question.title : ""
        message: root.warning
        actions: [{ label: "Cancel", role: "cancel", focused: true },
            { label: root.asking ? root.question.label : "Turn off", role: "accept", variant: "danger" }]
        onAccepted: root.answer(true)
        onRejected: root.answer(false)
    }
}
