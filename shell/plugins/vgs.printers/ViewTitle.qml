import QtQuick
import qs.Commons
import qs.Ui

// The title of a view the pane opened over its list: Back, then the name.
Row {
    id: root

    property string text: ""
    property alias back: backButton

    signal backRequested()

    spacing: Theme.control.gap

    IconButton {
        id: backButton
        objectName: "printers-back"
        anchors.verticalCenter: parent.verticalCenter
        iconName: "chevron-left"
        label: "Back"
        onClicked: root.backRequested()
    }
    Label {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, root.width - backButton.width - root.spacing)
        role: "h3"
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.text
    }
}
