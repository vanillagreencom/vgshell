import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Commons
import qs.Ui
import "DockModel.js" as Model

// The overlay host builds the grid on summon and destroys it on hide.
// Only this instance holds the results and the visible tiles' images.
Item {
    id: root
    property var shell: null
    readonly property Item initialFocus: search
    readonly property var apps: DesktopEntries.applications.values.map(entry => ({
        id: entry.id, name: entry.name, genericName: entry.genericName, comment: entry.comment,
        keywords: entry.keywords, icon: entry.icon
    }))
    readonly property var offers: picking ? Model.availableApps(apps, Model.keptRows(shell.settings.kept)) : apps
    readonly property var results: AppSearch.results(offers, search.text)
    property bool opened: false
    property bool picking: false
    readonly property var selected: results[grid.currentIndex] || null
    readonly property string selectedId: selected ? selected.appId : ""
    property var dragged: null
    property point pointer
    readonly property int iconSize: Theme.icon.size.xl * 3
    readonly property int cellWidth: iconSize + 2 * Theme.space.xxxl
    readonly property int cellHeight: iconSize + 2 * Theme.space.xxl + Theme.text.item.size
    readonly property int columns: Math.max(1, Math.min(8, Math.floor((width - 4 * Theme.space.xxxl) / cellWidth)))
    readonly property int rows: Math.max(1, Math.min(5, Math.floor((height - 8 * Theme.space.xxxl) / cellHeight)))

    function send(action) {
        const reply = shell.ipc.call("grid", JSON.stringify(action));
        if (reply !== "ok") console.warn("dock: grid " + reply);
        return reply === "ok";
    }

    function open(payloadJson) {
        const payload = JSON.parse(payloadJson || "{}");
        picking = payload !== null && payload.pick === true;
        opened = true;
        dragged = null;
        menu.close();
        search.clear();
        grid.currentIndex = -1;
        const screen = shell.screens.current;
        if (screen !== null) send({ id: "show", output: screen.name, pick: picking });
    }
    function close() {
        opened = false;
        dragged = null;
        if (shell !== null) send({ id: "hide" });
    }
    function dismiss() { shell.surfaces.hide("overlay"); }
    function pressedOnOtherScreen() { dismiss(); }

    function select(index) {
        grid.currentIndex = index;
        if (index >= 0) grid.positionViewAtIndex(index, GridView.Contain);
    }
    function resetSelection() {
        if (opened) select(search.text.trim() && results.length ? 0 : -1);
    }
    function activate(keep) {
        if (selected && send({ id: picking || keep ? "keep" : "open", entry: selectedId }) && (picking || !keep)) dismiss();
    }
    function handleKey(event) {
        if (event.key === Qt.Key_Escape) dismiss();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            activate(event.modifiers === Qt.ControlModifier);
        else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
            if (selected && !picking) menu.open("key");
        } else {
            const step = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1
                : event.key === Qt.Key_Up ? -columns : event.key === Qt.Key_Down ? columns : 0;
            if (!step || event.modifiers !== Qt.NoModifier) return false;
            select(Model.gridStep(grid.currentIndex, step, results.length));
        }
        return true;
    }

    // pointer-cursor-exempt: a press outside the plate closes the grid
    // keyboard-path: Escape closes the overlay
    MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
    }

    GlassSurface {
        id: plate
        surface: "dock"
        edgeShown: false
        opacity: root.dragged ? 0 : 1
        anchors.centerIn: parent
        width: Math.max(grid.width, search.width) + 2 * Theme.space.xxxl
        height: grid.height + search.height + 3 * Theme.space.xxxl

        // pointer-cursor-exempt: the plate catches presses to keep the grid open
        // keyboard-path: the field owns the keys, the plate itself has no action
        MouseArea { anchors.fill: parent }

        TextField {
            id: search
            objectName: "dockSearch"
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.space.xxxl
            width: Theme.size.panel.md
            leadingIcon: "search"
            placeholderText: "Search apps"
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => { event.accepted = root.handleKey(event); }
        }

        Label {
            anchors.centerIn: grid
            visible: !grid.count
            role: "item"
            text: "No results"
        }

        GridView {
            id: grid
            objectName: "dockGrid"
            anchors.horizontalCenter: parent.horizontalCenter
            y: search.y + search.height + Theme.space.xxxl
            width: root.cellWidth * root.columns
            // The full app list sets the room so the search field stays
            // under the user's eyes as the results narrow to none.
            height: root.cellHeight * Math.min(root.rows, Math.max(1, Math.ceil(root.offers.length / root.columns)))
                + (root.offers.length > root.rows * root.columns ? Theme.space.xxxl : 0)
            cellWidth: root.cellWidth
            cellHeight: root.cellHeight
            clip: true
            acceptedButtons: Qt.NoButton
            TouchpadScroll { view: grid }
            model: root.results
            onModelChanged: {
                if (!root.opened) return;
                root.dragged = null;
                menu.close();
                // Wait for GridView to finish replacing its delegates and
                // resetting currentIndex before choosing the first result.
                Qt.callLater(root.resetSelection);
            }
            currentIndex: -1
            interactive: !root.dragged
            highlight: Rectangle {
                color: Theme.color.accentSubtle
                border.color: Theme.color.accent
                border.width: Theme.border.thin
                radius: Theme.radius.md
            }
            delegate: Item {
                id: tile
                required property var modelData
                required property int index
                objectName: "dockApp:" + modelData.appId
                readonly property string path: modelData.appIcon ? Quickshell.iconPath(modelData.appIcon, true) : ""
                Accessible.role: Accessible.Button
                Accessible.name: modelData.label
                width: grid.cellWidth
                height: grid.cellHeight

                IconImage {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.space.sm
                    width: root.iconSize
                    height: width
                    source: tile.path
                    visible: source !== ""
                    asynchronous: true
                }
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.space.sm
                    name: "app-window"
                    size: root.iconSize
                    visible: tile.path === ""
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: root.iconSize + Theme.space.lg + Theme.space.sm
                    width: parent.width - 2 * Theme.space.sm
                    horizontalAlignment: Text.AlignHCenter
                    role: "item"
                    textFormat: Text.PlainText
                    text: tile.modelData.label
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                // keyboard-path: arrows select the tile, Enter starts it and Menu opens its actions
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: root.picking ? Qt.LeftButton : Qt.LeftButton | Qt.RightButton
                    preventStealing: true
                    property point start
                    property string pressedId: ""
                    onPressed: mouse => {
                        root.select(tile.index);
                        pressedId = tile.modelData.appId;
                        start = mapToItem(root, mouse.x, mouse.y);
                    }
                    // REVISIT(D169): Reconsider the overlay's grab if the edge host can accept a drag across windows.
                    // QStyleHints.startDragDistance separates a click from a
                    // drag (doc.qt.io/qt-6/qstylehints.html).
                    onPositionChanged: mouse => {
                        if (root.picking || !pressed || !(pressedButtons & Qt.LeftButton)) return;
                        const id = root.dragged ? root.dragged.appId : pressedId;
                        if (id !== tile.modelData.appId) return;
                        const point = mapToItem(root, mouse.x, mouse.y);
                        const threshold = Application.styleHints.startDragDistance;
                        if (!root.dragged && Math.abs(point.x - start.x) <= threshold && Math.abs(point.y - start.y) <= threshold) return;
                        pressedId = "";
                        root.dragged = tile.modelData;
                        root.pointer = point;
                    }
                    onCanceled: {
                        pressedId = "";
                        root.dragged = null;
                    }
                    onReleased: mouse => {
                        if (root.dragged) {
                            const point = mapToItem(root, mouse.x, mouse.y);
                            root.send({ id: "drop", entry: root.dragged.appId, x: point.x, y: point.y });
                            root.dragged = null;
                        }
                    }
                    // MouseArea emits clicked only for a release inside the
                    // tile. With hover off, containsMouse can clear on release.
                    onClicked: mouse => {
                        if (!pressedId || pressedId !== tile.modelData.appId || root.selectedId !== pressedId) return;
                        if (mouse.button === Qt.RightButton) menu.open("pointer");
                        else root.activate(false);
                    }
                    PointerCursor {}
                }
            }
        }

        Item {
            x: grid.x + (grid.currentItem ? grid.currentItem.x : 0)
            y: grid.y + (grid.currentItem ? grid.currentItem.y - grid.contentY : 0)
            width: grid.cellWidth
            height: grid.cellHeight
            Menu {
                id: menu
                MenuItem {
                    iconName: "pin"
                    text: "Keep in dock"
                    onTriggered: root.activate(true)
                }
            }
        }
    }

    IconImage {
        visible: root.dragged !== null
        source: root.dragged && root.dragged.appIcon ? Quickshell.iconPath(root.dragged.appIcon, true) : ""
        width: root.iconSize
        height: width
        x: root.pointer.x - width / 2
        y: root.pointer.y - height / 2
        asynchronous: true
    }
}
