import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Ui

Item {
    id: root

    property string label: ""
    property var setupBlock: null
    property Item editor: null
    property Item screenOwner: root
    signal setupActivated(string page, string tab, int reason)

    readonly property bool opened: modal.shown
    readonly property var openerWindow: screenOwner === null ? null : screenOwner.Window.window
    property var offered: []
    property string refusal: ""
    property bool keyboardOrigin: false
    property bool returning: false

    implicitWidth: mark.visible ? mark.implicitWidth : 0
    implicitHeight: mark.visible ? mark.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight

    function dismiss() {
        modal.shown = false;
        returning = true;
        activateOpener.restart();
    }

    function restore() {
        if (!returning || openerWindow === null || !openerWindow.active) return;
        returning = false;
        const target = mark.visible && mark.enabled ? mark : editor;
        if (target === null || !target.visible || !target.enabled) return;
        const reason = keyboardOrigin ? Qt.TabFocusReason : Qt.MouseFocusReason;
        target.forceActiveFocus(reason);
        // Qt can keep the prior reason when a Control is already active.
        if (target.activeFocus && "focusReason" in target) target.focusReason = reason;
    }

    function follow(key, byKey) {
        if (!opened) return;
        const selected = offered.find(step => step.key === key);
        const current = setupBlock === null ? undefined : setupBlock.find(step => step.key === key);
        if (selected === undefined || selected.pageReference === null || current === undefined || current.pageReference === null
                || selected.pageReference.page !== current.pageReference.page || selected.pageReference.tab !== current.pageReference.tab) {
            refusal = "This setup step is no longer available from this field.";
            return;
        }
        modal.shown = false;
        setupActivated(current.pageReference.page, current.pageReference.tab, byKey ? Qt.TabFocusReason : Qt.MouseFocusReason);
    }

    // The layer releases input before Qt acknowledges reactivation.
    // https://doc.qt.io/qt-6/qwindow.html#requestActivate
    Timer {
        id: activateOpener
        interval: 0
        onTriggered: {
            if (!root.returning || root.openerWindow === null || !root.openerWindow.visible) {
                root.returning = false;
                return;
            }
            root.openerWindow.requestActivate();
            root.restore();
        }
    }
    Timer { id: finishRestore; interval: 0; onTriggered: root.restore() }
    Connections {
        target: root.returning ? root.openerWindow : null
        function onActiveChanged() { finishRestore.restart(); }
        function onVisibleChanged() { if (!root.openerWindow.visible) root.returning = false; }
    }
    onOpenerWindowChanged: returning = false
    Connections {
        target: root.screenOwner
        function onVisibleChanged() {
            if (root.screenOwner.visible) return;
            root.returning = false;
            modal.shown = false;
        }
    }

    IconButton {
        id: mark
        objectName: "setupWarningIcon:" + root.label
        size: "sm"
        visible: root.setupBlock !== null
        readonly property bool actionable: visible && root.setupBlock.some(step => step.state === "todo")
        label: (actionable ? "Setup needed for " : "Setup for ") + root.label
        iconName: "triangle-alert"
        tone: actionable ? "warning" : "textMuted"
        onClicked: {
            if (root.setupBlock === null) return;
            root.returning = false;
            root.keyboardOrigin = visualFocus;
            root.offered = root.setupBlock;
            root.refusal = "";
            modal.shown = true;
        }
    }

    ModalDialog {
        id: modal
        screenOwner: root.screenOwner
        title: root.label + (root.offered.some(step => step.state === "todo") ? " needs setup" : " setup")
        dismissOnOutside: true
        actions: [{ label: "Close", role: "cancel", focused: true }]
        onRejected: root.dismiss()
        body: Column {
            spacing: Theme.space.md
            Repeater {
                model: root.offered
                Column {
                    required property var modelData
                    width: parent.width
                    spacing: Theme.space.sm
                    Label {
                        width: parent.width
                        visible: root.offered.length > 1 || parent.modelData.label !== root.label && parent.modelData.pageReference === null
                        role: "bodyStrong"
                        text: parent.modelData.label
                        wrapMode: Text.Wrap
                    }
                    Label {
                        width: parent.width
                        role: Theme.dialog.bodyRole
                        text: PageReference.plain(parent.modelData.explanation)
                        visible: text !== ""
                        wrapMode: Text.Wrap
                    }
                    LinkText {
                        width: parent.width
                        role: Theme.dialog.bodyRole
                        parseReferences: false
                        visible: parent.modelData.pageReference !== null
                        text: visible ? "Open " + parent.modelData.label + " setup" : ""
                        link: text
                        wrapMode: Text.Wrap
                        onActivated: root.follow(parent.modelData.key, visualFocus)
                    }
                }
            }
            Label {
                width: parent.width
                visible: root.refusal !== ""
                role: Theme.dialog.bodyRole
                text: root.refusal
                wrapMode: Text.Wrap
            }
        }
    }
}
