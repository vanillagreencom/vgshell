import QtQuick
import qs.Commons
import qs.Ui
import "MirroringLogic.js" as Logic

BarWidget {
    id: root
    readonly property var mirror: shell === null ? null : shell.status.values.mirror
    readonly property bool sharing: !!mirror && mirror.phase !== "idle"
    readonly property bool receiving: shell !== null && shell.status.values.receiver?.phase === "on"
    visible: !unplaced || sharing || receiving
    implicitWidth: visible ? button.implicitWidth : 0
    implicitHeight: barSize
    presentationItem: button
    presentationKey: mirror ? mirror.key : ""

    BarItem {
        id: button
        anchors.centerIn: parent
        iconName: "cast"
        label: root.receiving ? "Screen mirroring, AirPlay is on" : "Screen mirroring"
        tone: root.sharing ? Theme.color.danger : root.bar ? root.bar.foreground : Theme.bar.foreground
        stateDot: root.receiving ? "success" : ""
        tooltip: root.sharing ? Logic.words(root.mirror.extending).active + " to " + root.mirror.name
            : root.receiving ? "AirPlay is on" : label
        tooltipDetails: root.sharing && root.receiving ? ["AirPlay is on"] : []
        onClicked: root.shell.surfaces.toggle("panel", "{}", root)
    }
}
