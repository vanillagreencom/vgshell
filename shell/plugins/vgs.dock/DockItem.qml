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
    property int imageSize: iconSize
    property int iconTop: 0
    property int drawnSize: size
    property real offset: 0
    property real lift: 0
    property int hop: 0
    property real bounce: 0
    readonly property bool bouncing: jump.running
    readonly property real drawnTop: iconTop + iconSize - drawnSize - lift - bounce
    property var before: []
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
    signal moved(point at)
    signal dropped(point at)
    signal canceled()

    width: size
    Accessible.ignored: !app
    Accessible.role: Accessible.Button
    Accessible.name: app ? item.name : ""

    // Only a successful launch starts motion. The first new address
    // stops it, even when the app already had an open window.
    function start() {
        before = item.windows;
        jump.restart();
        limit.restart();
    }
    onItemChanged: {
        if (bouncing && (!item || item.windows.some(address => !before.includes(address)))) jump.stop();
    }
    onHopChanged: if (!hop) jump.stop()
    onVisibleChanged: if (!visible) jump.stop()
    // A launch has a three-second deadline even when the theme stretches
    // a single animation beyond it. The timer runs only during the bounce.
    Timer {
        id: limit
        interval: 3000
        onTriggered: jump.stop()
    }
    SequentialAnimation {
        id: jump
        loops: Animation.Infinite
        NumberAnimation { target: root; property: "bounce"; to: root.hop; duration: Theme.motion.duration.slow; easing.type: Theme.motion.easing.standard }
        NumberAnimation { target: root; property: "bounce"; to: 0; duration: Theme.motion.duration.slow; easing.type: Theme.motion.easing.standard }
        onStopped: {
            limit.stop();
            root.bounce = 0;
        }
    }

    component Ink: Rectangle {
        property int across: 0
        property int along: 0
        width: across + 2 * border.width
        height: along + 2 * border.width
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.offset
        border.width: root.bare ? Theme.border.thin : 0
        border.color: Theme.contrastOf(color)
    }

    // IconImage requests pixels at its own size. Keep that size fixed
    // through a pointer pass and scale from the bottom centre instead.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Widgets/IconImage/
    Item {
        visible: root.app
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.offset
        y: root.drawnTop + root.drawnSize - height
        width: root.imageSize
        height: width
        transformOrigin: Item.Bottom
        scale: root.imageSize > 0 ? root.drawnSize / root.imageSize : 1

        IconImage {
            visible: root.source !== ""
            source: root.source
            asynchronous: true
            anchors.fill: parent
            mipmap: true
            backer.smooth: true
        }
        Icon {
            visible: root.source === ""
            name: "app-window"
            size: root.imageSize
        }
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

    // keyboard-path: the edge window takes no keyboard (D164); the launcher opens each app and Hyprland's keys go between windows. The menu offers keep, move and remove by key.
    MouseArea {
        id: hit
        // At large sizes the ink crosses the next resting slot. Match
        // the icon's width and centre, but keep the full edge depth.
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: root.offset
        width: root.drawnSize
        height: root.height
        enabled: root.app
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        property point start
        property bool dragging: false
        onPressed: mouse => {
            start = mapToItem(root, mouse.x, mouse.y);
            dragging = false;
        }
        // The same platform threshold as the grid (QStyleHints.startDragDistance).
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton) || !root.item || root.item.kind !== "app" || !root.item.entry) return;
            // A moving hit box must not count as movement of the pointer.
            const at = mapToItem(root, mouse.x, mouse.y);
            const threshold = Application.styleHints.startDragDistance;
            if (!dragging && Math.abs(at.x - start.x) <= threshold && Math.abs(at.y - start.y) <= threshold) return;
            dragging = true;
            root.moved(at);
        }
        onCanceled: {
            if (dragging) root.canceled();
            dragging = false;
        }
        onReleased: mouse => {
            if (dragging && mouse.button === Qt.LeftButton) root.dropped(mapToItem(root, mouse.x, mouse.y));
        }
        onClicked: mouse => {
            if (dragging) return;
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
        anchorItem: hit
        text: root.app ? root.item.name : ""
        box: Qt.rect(0, -Theme.tooltip.gap, hit.width, hit.height)
    }
}
