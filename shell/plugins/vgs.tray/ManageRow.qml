import QtQuick
import qs.Commons
import qs.Ui

// One tray icon in the manage popup: the app's icon and name, then its
// Always and Never toggles, each checked while the setting names
// the app. A toggle
// asks its owner to change the setting and draws the setting again, so it
// never shows a choice the setting does not hold. The icon draws with the
// tint setting's reading for the popup, `tint` and `fullColor`
// (TrayLogic.tint).
Item {
    id: root

    property string title: ""
    property string icon: ""
    property bool pinned: false
    property bool hidden: false
    property color tint: Theme.color.text
    property bool fullColor: true

    signal pinToggled()
    signal hideToggled()

    implicitHeight: Math.max(Theme.row.height, toggles.implicitHeight)

    TrayIcon {
        id: glyph
        anchors.verticalCenter: parent.verticalCenter
        source: root.icon
        size: Theme.icon.size.md
        tint: root.tint
        fullColor: root.fullColor
    }

    Label {
        anchors.verticalCenter: parent.verticalCenter
        x: glyph.width + Theme.row.gap
        width: toggles.x - x - Theme.row.gap
        text: root.title
        elide: Text.ElideRight
    }

    Row {
        id: toggles
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.control.gap

        ToggleButton {
            text: "Always"
            size: "sm"
            checked: root.pinned
            onClicked: {
                root.pinToggled();
                checked = Qt.binding(() => root.pinned);
            }
        }
        ToggleButton {
            text: "Never"
            size: "sm"
            checked: root.hidden
            onClicked: {
                root.hideToggled();
                checked = Qt.binding(() => root.hidden);
            }
        }
    }
}
