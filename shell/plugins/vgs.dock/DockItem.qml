import QtQuick
import Quickshell.Widgets
import qs.Commons
import qs.Ui
import "DockModel.js" as Model

// One place in the dock: an app's icon with its mark, a minimized window or the line
// between two sections. A left click goes to the app or starts it, a middle
// click opens a new window and a right click asks for the menu; the name
// shows beside the icon while the pointer rests on it.
Item {
    id: root

    // DockModel.js's item, or null for the moment its key has left the list.
    required property var item
    property string source: ""
    property int size: 0
    property int iconSize: 0
    property bool vertical: false
    property bool reversed: false
    property int thickness: 0
    property int imageSize: iconSize
    property int iconTop: 0
    property int drawnSize: size
    property real offset: 0
    property real lift: 0
    property int hop: 0
    property real bounce: 0
    readonly property bool bouncing: jump.running
    // Grow and bounce toward the middle of the screen on every edge.
    readonly property real drawnTop: reversed ? iconTop + lift + bounce : iconTop + iconSize - drawnSize - lift - bounce
    readonly property real centre: size / 2 + offset
    readonly property real iconCentre: drawnTop + drawnSize / 2
    property var before: []
    // The plate's room under the icon, where the mark stands in the middle.
    property int room: 0
    // No plate is drawn, so the marks and the line carry an edge that keeps
    // them apart from any wallpaper.
    property bool bare: false
    readonly property bool line: item !== null && item.kind === "separator"
    readonly property bool app: item !== null && !line
    readonly property bool minimized: app && item.kind === "window"
    readonly property string mark: app && item.kind === "app" ? item.mark : "none"

    signal ran(var action)
    signal menuAsked()
    signal moved(point at)
    signal dropped(point at)
    signal canceled()

    width: vertical ? thickness : size
    height: vertical ? size : thickness
    Accessible.ignored: !app
    Accessible.role: Accessible.Button
    Accessible.name: minimized ? "Minimized " + item.name : app ? item.name : ""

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
        property real depth: 0
        width: (root.vertical ? along : across) + 2 * border.width
        height: (root.vertical ? across : along) + 2 * border.width
        x: (root.vertical ? depth : root.centre) - width / 2
        y: (root.vertical ? root.centre : depth) - height / 2
        border.width: root.bare ? Theme.border.thin : 0
        border.color: Theme.contrastOf(color)
    }

    Rectangle {
        id: frame
        objectName: "dockWindowFrame"
        visible: root.minimized
        x: (root.vertical ? root.iconCentre : root.centre) - width / 2
        y: (root.vertical ? root.centre : root.iconCentre) - height / 2
        width: root.drawnSize
        height: Math.max(0, width - Theme.space.md)
        radius: Theme.radius.md
        color: "transparent"
        border.width: Theme.border.thin
        border.color: Theme.color.borderControl
        Rectangle {
            visible: root.bare
            anchors.fill: parent
            anchors.margins: -frame.border.width
            radius: frame.radius
            color: "transparent"
            border.width: frame.border.width
            border.color: Theme.contrastOf(frame.border.color)
        }
        Rectangle {
            x: frame.border.width
            y: Theme.space.sm
            width: Math.max(0, frame.width - 2 * x)
            height: frame.border.width
            color: frame.border.color
        }
    }

    // IconImage requests pixels at its own size. Keep that size fixed
    // through a pointer pass and scale about the moving centre instead.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Widgets/IconImage/
    Item {
        visible: root.app
        x: (root.vertical ? root.iconCentre : root.centre) - width / 2
        y: (root.vertical ? root.centre : root.iconCentre) - height / 2
        readonly property int inset: root.minimized ? Theme.space.lg : 0
        width: Math.max(0, root.imageSize - inset)
        height: width
        transformOrigin: Item.Center
        scale: Math.max(0, root.drawnSize - inset) / Math.max(1, width)

        IconImage {
            visible: root.source !== ""
            source: root.source
            asynchronous: true
            anchors.fill: parent
            mipmap: true
            backer.smooth: true
        }
        Icon {
            visible: root.source === "" && root.item !== null && root.item.glyph !== "VGS"
            name: visible && root.item.glyph ? root.item.glyph : "app-window"
            size: parent.width
        }
        Label {
            visible: root.source === "" && root.item !== null && root.item.glyph === "VGS"
            anchors.centerIn: parent
            role: "item"
            text: "VGS"
        }
    }
    Ink {
        visible: root.mark !== "none"
        along: Theme.space.xs
        across: root.mark === "in-use" ? Theme.space.xl + Theme.space.xxs : along
        depth: root.reversed ? root.iconTop - root.room / 2 : root.iconTop + root.iconSize + root.room / 2
        radius: Theme.radius.full
        color: root.mark === "in-use" ? Theme.color.accent : Theme.color.text
    }
    Ink {
        visible: root.line
        across: Theme.divider.thickness
        along: root.iconSize - Theme.space.md
        depth: root.iconTop + root.iconSize / 2
        color: root.bare ? Theme.color.text : Theme.color.borderRest
    }

    // keyboard-path: the edge window takes no keyboard (D164); the launcher opens each app and Hyprland's keys go between windows. The menu offers keep, move and remove by key.
    MouseArea {
        id: hit
        // At large sizes the ink crosses the next resting slot. Match
        // the icon's size and centre, but keep the full edge depth.
        x: root.vertical ? 0 : root.centre - width / 2
        y: root.vertical ? root.centre - height / 2 : 0
        width: root.vertical ? root.thickness : root.drawnSize
        height: root.vertical ? root.drawnSize : root.thickness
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
            if (!(pressedButtons & Qt.LeftButton) || !root.item || root.item.kind !== "app") return;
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

    // When the popup flips, its own gap is not added.
    Tooltip {
        anchorItem: hit
        text: root.app ? root.item.name : ""
        side: root.vertical ? "right" : "below"
        readonly property int gap: root.reversed ? 0 : Theme.tooltip.gap
        box: Qt.rect(root.vertical ? -gap : 0, root.vertical ? 0 : -gap, hit.width, hit.height)
    }
}
