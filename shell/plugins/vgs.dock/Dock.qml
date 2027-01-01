import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "DockModel.js" as Model

// One screen's dock: the plate, the items in a row and the one menu they
// share, as the content of shell.layers.showEdge. The window reaches from
// the plate's top to the screen's edge, so a pointer thrown to the edge
// still lands on an app.
Item {
    id: dock

    required property var service
    property var screen: null
    property bool atEdge: false

    readonly property string edge: "bottom"
    // Clear room between the plate and the screen's edge, and at the ends.
    readonly property int margin: Theme.space.md
    readonly property int above: Theme.space.md + Theme.space.xxs
    readonly property int below: Theme.space.lg + Theme.space.xxs
    readonly property var measures: ({
        icon: service.settings.size, gap: Theme.space.md + Theme.space.xxs,
        padding: Theme.space.lg, separator: 2 * Theme.space.xxs + Theme.divider.thickness
    })
    // The plate and row can read sizes before the first layout runs (the
    // dock smoke row's startup log). Leave them empty until it answers.
    readonly property bool allApps: service.settings.allApps
    readonly property bool gridOpen: screen !== null && service.gridScreen === screen.name
    // With the button off, an empty dock still needs a place for the first
    // drop. Only the screen with the grid gets that slot, until it closes.
    readonly property bool firstDrop: gridOpen && !allApps && service.items.length === 0
    readonly property var slots: allApps || firstDrop ? [{ kind: "button" }].concat(service.items) : service.items
    readonly property var sizes: Model.layout(slots, measures, screen === null ? 0 : screen.width - 2 * margin)
    readonly property int iconSize: sizes ? sizes.icon : 0
    readonly property int thickness: plate.y + plate.height + margin
    readonly property bool motion: Theme.motion.scale > 0
    readonly property int rise: motion && service.settings.grow ? Math.round(iconSize * (service.settings.grownSize - 100) / 100) : 0
    readonly property int hop: motion && service.settings.bounce && Theme.motion.duration.slow > 0 ? Theme.space.lg : 0
    // Keep the window and the resting slots still. Each icon carries its
    // hit box as it grows, within the space left after the row fits.
    readonly property int spare: screen && sizes ? Math.max(0, screen.width - 2 * margin - sizes.length - 2 * plate.paintOutset) : 0
    readonly property int room: Math.min(spare, 2 * rise)
    readonly property int length: sizes ? sizes.length + 2 * plate.paintOutset + room : 0
    readonly property var pose: rise && room && hover.hovered && !dragging && !menu.opened && !gridOpen
        ? Model.spread(slots, sizes, hover.point.position.x - (length - sizes.length) / 2, rise, room) : null
    readonly property real growth: pose ? pose.extra : 0
    readonly property int leading: allApps || firstDrop ? 1 : 0
    property string draggedKey: ""
    property point dragPoint
    readonly property bool dragging: draggedKey !== ""
    onVisibleChanged: if (!visible) draggedKey = ""
    readonly property int dragSlot: dragging && inside(dragPoint) ? slotAt(dragPoint.x) : -1

    readonly property var presence: Model.presence({
        when: service.settings.when, empty: slots.length === 0,
        occupied: screen === null || service.occupied(screen.name), atEdge: atEdge,
        menuOpen: menu.opened || gridOpen || dragging
    })
    readonly property bool shown: presence.shown
    readonly property bool strip: presence.strip
    readonly property bool reserve: presence.reserve

    function itemOf(key) { return service.items.find(item => item.key === key) || null; }

    function inside(point) {
        return point.x >= plate.x && point.x <= plate.x + plate.width && point.y >= plate.y && point.y <= thickness;
    }
    function slotAt(x) {
        let i = 0;
        while (i < service.items.length && service.items[i].kept) {
            const item = entries.itemAt(i);
            if (!item || x < row.x + item.x + iconSize / 2) break;
            i++;
        }
        return i;
    }
    function before(slot) {
        const item = service.items[slot];
        return item && item.kept ? item.entry : "";
    }
    function finishDrag(point) {
        const item = itemOf(draggedKey);
        draggedKey = "";
        if (!item) return;
        if (inside(point)) service.run({ id: "move", entry: item.entry, before: before(slotAt(point.x)) });
        else if (item.kept) service.run({ id: "remove", entry: item.entry });
    }
    HoverHandler {
        id: hover
        enabled: dock.rise > 0 && !dock.dragging && !dock.gridOpen
    }

    Connections {
        target: dock.service
        function onItemsChanged() {
            if (dock.dragging && !dock.itemOf(dock.draggedKey)) dock.draggedKey = "";
        }
        function onStarting(app) {
            if (!dock.visible || !dock.hop) return;
            const index = dock.service.items.findIndex(item => item.kind === "app" && item.entry === app);
            const target = index < 0 ? null : entries.itemAt(index);
            if (target) target.start();
        }
        function onGridDrop(output, app, x, y) {
            if (!dock.visible || !dock.screen || dock.screen.name !== output) return;
            const local = x - (dock.screen.width - dock.length) / 2;
            if (local < plate.x || local > plate.x + plate.width || y < dock.screen.height - dock.thickness) return;
            dock.service.run({ id: "keep", entry: app, before: dock.before(dock.slotAt(local)) });
        }
    }

    // The edge light stays off: a dock stands for hours, and the light would
    // draw frames all that time.
    GlassSurface {
        id: plate
        surface: "dock"
        visible: dock.service.settings.background
        edgeShown: false
        x: paintOutset + (dock.room - dock.growth) / 2
        y: paintOutset + dock.rise + dock.hop
        width: dock.sizes ? dock.sizes.length + dock.growth : 0
        height: dock.above + dock.iconSize + dock.below
    }

    Row {
        id: row
        x: dock.sizes ? (dock.length - dock.sizes.length) / 2 + dock.sizes.padding : 0
        spacing: dock.sizes ? dock.sizes.gap : 0

        Icon {
            objectName: "dockFirstDrop"
            visible: dock.firstDrop
            name: "pin"
            size: dock.iconSize
            y: plate.y + dock.above
        }

        Item {
            objectName: "dockAllApps"
            visible: dock.allApps
            width: dock.iconSize
            height: dock.thickness
            transform: Translate { x: -dock.growth / 2 }
            Accessible.role: Accessible.Button
            Accessible.name: "All apps"
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                y: plate.y + dock.above + (dock.iconSize - size) / 2
                name: "layout-grid"
                size: Math.min(Theme.icon.size.xl, dock.iconSize)
            }
            // keyboard-path: the All apps shortcut opens the same grid
            MouseArea {
                anchors.fill: parent
                onClicked: dock.service.toggleGrid()
                PointerCursor {}
            }
            Tooltip { text: "All apps" }
        }

        // Keyed by text, so a focus change or a new title rebuilds no item.
        Repeater {
            id: entries
            model: ScriptModel { values: dock.service.items.map(item => item.key) }

            DockItem {
                id: entry
                required property string modelData
                required property int index
                readonly property int slot: index + dock.leading
                item: dock.itemOf(modelData)
                source: item !== null && item.kind !== "separator" ? dock.service.iconOf(item.entry) : ""
                size: item !== null && item.kind === "separator" && dock.sizes ? dock.sizes.separator : dock.iconSize
                iconSize: dock.iconSize
                imageSize: dock.iconSize + dock.rise
                iconTop: plate.y + dock.above
                drawnSize: dock.pose && slot < dock.pose.sizes.length ? Math.round(dock.pose.sizes[slot]) : size
                offset: dock.draggedKey === modelData ? dock.dragPoint.x - row.x - x - size / 2
                    : dock.pose && slot < dock.pose.offsets.length ? dock.pose.offsets[slot] : 0
                lift: dock.draggedKey === modelData ? iconTop + size / 2 - dock.dragPoint.y : 0
                hop: dock.hop
                z: dock.draggedKey === modelData ? 1 : 0
                room: dock.below
                bare: !plate.visible
                height: dock.thickness
                onRan: action => dock.service.run(action)
                onMoved: point => {
                    dock.dragPoint = mapToItem(dock, point);
                    dock.draggedKey = modelData;
                }
                onDropped: point => dock.finishDrag(mapToItem(dock, point))
                onCanceled: dock.draggedKey = ""
                onMenuAsked: {
                    menuPlace.key = modelData;
                    menuPlace.x = row.x + entry.x + entry.offset + (entry.width - entry.drawnSize) / 2;
                    menuPlace.width = entry.drawnSize;
                    menu.open("pointer");
                }
            }
        }
    }

    Rectangle {
        visible: dock.dragSlot >= 0
        width: Theme.divider.thickness
        height: dock.iconSize
        color: Theme.color.accent
        x: row.x + (dock.leading + dock.dragSlot) * (dock.iconSize + row.spacing) - (row.spacing + width) / 2
        y: plate.y + dock.above
    }

    // The menu's place is no item's child: an app that quits takes its item
    // away while the menu is open.
    Item {
        id: menuPlace

        property string key: ""
        readonly property var item: dock.itemOf(key)
        readonly property var actions: item === null || item.kind === "separator" ? [] : Model.menu(item, dock.service.items).reduce((all, group) => all.concat(group), [])

        function action(id) { return actions.find(action => action.id === id) || null; }
        onActionsChanged: if (actions.length === 0 && menu.opened) menu.close();

        // The menu flips to the top side here, where its own gap is not
        // added, so the place starts that far above the plate.
        y: plate.y - Theme.menu.gap
        height: plate.height

        component Entry: MenuItem {
            property string does: ""
            visible: menuPlace.action(does) !== null
            onTriggered: dock.service.run(menuPlace.action(does))
        }

        Menu {
            id: menu
            objectName: "dockMenu"

            Entry { does: "open"; iconName: "plus"; text: "New window" }
            Entry { does: "keep"; iconName: "pin"; text: "Keep in dock" }
            Entry { does: "remove"; iconName: "pin-off"; text: "Remove from dock" }
            Entry { does: "left"; iconName: "arrow-left"; text: "Move left" }
            Entry { does: "right"; iconName: "arrow-right"; text: "Move right" }
            MenuDivider { visible: menuPlace.action("open") !== null && menuPlace.action("close") !== null }
            Entry { does: "close"; iconName: "x"; text: "Close window" }
        }
    }
}
