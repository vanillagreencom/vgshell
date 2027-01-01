import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Ui
import "DockModel.js" as Model

// One place in the dock: an app's icon with its mark under it, or the line
// between two sections. A left click goes to the app or starts it, a middle
// click opens a new window and a right click asks for the menu; the name
// shows above the icon while the pointer rests on it.
Item {
    id: root

    // DockModel.js's item, or null for the moment its key has left the list.
    required property var item
    property string source: ""
    property int size: 0
    property int iconSize: 0
    property int iconTop: 0
    // The plate's room under the icon, where the mark stands in the middle.
    property int room: 0
    // No plate is drawn, so the marks and the line carry an edge that keeps
    // them apart from any wallpaper.
    property bool bare: false
    readonly property bool line: item !== null && item.kind === "separator"
    readonly property bool app: item !== null && !line
    readonly property string mark: app && item.kind === "app" ? item.mark : "none"

    signal ran(var action)
    signal menuAsked()

    width: size
    Accessible.ignored: !app
    Accessible.role: Accessible.Button
    Accessible.name: app ? item.name : ""

    component Ink: Rectangle {
        property int across: 0
        property int along: 0
        width: across + 2 * border.width
        height: along + 2 * border.width
        anchors.horizontalCenter: parent.horizontalCenter
        border.width: root.bare ? Theme.border.thin : 0
        border.color: Theme.contrastOf(color)
    }

    IconImage {
        visible: root.app && root.source !== ""
        source: root.source
        asynchronous: true
        y: root.iconTop
        width: root.iconSize
        height: root.iconSize
    }
    Icon {
        visible: root.app && root.source === ""
        name: "app-window"
        size: root.iconSize
        y: root.iconTop
    }
    Ink {
        visible: root.mark !== "none"
        along: Theme.space.xs
        across: root.mark === "in-use" ? Theme.space.xl + Theme.space.xxs : along
        y: root.iconTop + root.iconSize + (root.room - height) / 2
        radius: Theme.radius.full
        color: root.mark === "in-use" ? Theme.color.accent : Theme.color.text
    }
    Ink {
        visible: root.line
        across: Theme.divider.thickness
        along: root.iconSize - Theme.space.md
        y: root.iconTop + (root.iconSize - height) / 2
        color: root.bare ? Theme.color.text : Theme.color.borderRest
    }

    // keyboard-path: the edge window takes no keyboard (D164); the launcher opens each app and Hyprland's own keys go between windows
    MouseArea {
        anchors.fill: parent
        enabled: root.app
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.menuAsked();
                return;
            }
            const action = mouse.button === Qt.LeftButton ? Model.click(root.item) : Model.middleClick(root.item);
            if (action !== null) root.ran(action);
        }

        PointerCursor {}
    }

    // Above the plate: under the item only the screen's edge is left, so the
    // tooltip flips to the box's top, where its own gap is not added.
    Tooltip {
        text: root.app ? root.item.name : ""
        box: Qt.rect(0, -Theme.tooltip.gap, root.width, root.height)
    }
}
