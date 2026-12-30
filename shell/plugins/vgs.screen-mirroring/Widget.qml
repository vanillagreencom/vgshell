import QtQuick
import qs.Commons
import qs.Ui
import "MirroringLogic.js" as Logic

BarWidget {
    id: root
    readonly property var mirror: shell === null ? null : shell.status.values.mirror
    readonly property bool sharing: !!mirror && mirror.phase !== "idle"
    visible: !unplaced || sharing
    implicitWidth: visible ? button.implicitWidth : 0
    implicitHeight: barSize
    presentationItem: button
    presentationKey: mirror ? mirror.key : ""

    BarItem {
        id: button
        anchors.centerIn: parent
        iconName: "cast"
        label: "Screen mirroring"
        tone: root.sharing ? Theme.color.danger : root.bar ? root.bar.foreground : Theme.bar.foreground
        tooltip: root.sharing ? Logic.words(root.mirror.extending).active + " to " + root.mirror.name : label
        onClicked: root.shell.surfaces.toggle("panel", "{}", root)
    }
}
