import QtQuick
import qs.Commons
import qs.Ui
import "UpdatesLogic.js" as Logic

// What the last Auto update left for the user. The service reads the record
// and hands it in through open(). Focus starts away from the buttons, so a
// key meant for another window installs nothing.
Item {
    id: root
    property var shell: null
    property var prepared: ({ reviewed: true, ready: [], flagged: [], waiting: [] })
    property string problem: ""
    property bool saving: false
    property Item initialFocus: bodyFocus
    implicitWidth: Theme.size.panel.lg
    implicitHeight: layout.implicitHeight

    function open(payloadJson) {
        const payload = JSON.parse(payloadJson);
        prepared = payload.prepared;
        problem = payload.problem ?? "";
        saving = false;
    }
    function close() {}
    function answer(action, row) {
        const reply = shell.ipc.call("prepared-answer", JSON.stringify(Object.assign({ action: action }, row)));
        problem = Logic.replyLine(reply);
        if (reply !== "ok") return;
        if (action === "leave") saving = true;
        else shell.surfaces.hide("panel");
    }

    // A flagged package alone carries concerns and takes an answer.
    component Group: Section {
        id: group
        required property var packages
        width: layout.contentWidth
        visible: packages.length > 0
        Repeater {
            model: group.packages
            ContentRow {
                required property var modelData
                // The general notice stands for every package when none was reviewed.
                readonly property var unreviewed: root.prepared.reviewed && modelData.reviewed === false ? ["No AI review checked this package."] : []
                readonly property var extra: modelData.brings?.length > 0 ? ["Also installs " + modelData.brings.join(", ") + "."] : []
                width: group.width
                leftPadding: 0
                text: modelData.names.join(", ")
                detail: modelData.reason ?? [modelData.version].concat(unreviewed, modelData.concerns ?? [], extra).join("\n")
                actions: modelData.concerns === undefined ? [] : [{ key: "anyway", text: "Update anyway" }, { key: "leave", text: "Leave it out" }]
                    .map(action => Object.assign(action, { disabledReason: root.saving ? "VGS is saving your answer." : "" }))
                onActionTriggered: action => root.answer(action.key, { base: modelData.base, tree: modelData.tree })
            }
        }
    }

    // focus-indicator: body focus takes no action; Tab shows the shared buttons' rings
    Item { id: bodyFocus }
    Surface { anchors.fill: parent }

    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight
        title: root.prepared.ready.length > 0 ? "Updates ready to install" : "Updates need your decision"

        Callout {
            width: layout.contentWidth
            visible: root.problem !== ""
            tone: "danger"
            text: root.problem
            plain: true
        }
        Callout {
            width: layout.contentWidth
            visible: !root.prepared.reviewed
            tone: "warning"
            text: "The AI review was off, so nothing reviewed these packages."
        }
        Group { title: "Ready"; packages: root.prepared.ready }
        Group { title: "Flagged by the AI review"; packages: root.prepared.flagged }
        Group { title: "Waiting"; packages: root.prepared.waiting }

        footer: [
            Row {
                x: layout.contentWidth - width
                spacing: Theme.dialog.actionGap
                Button {
                    text: "Close"
                    variant: "tertiary"
                    onClicked: root.shell.surfaces.hide("panel")
                }
                Button {
                    visible: root.prepared.ready.length > 0
                    text: "Install"
                    variant: "primary"
                    onClicked: root.answer("install")
                }
            }
        ]
    }
}
