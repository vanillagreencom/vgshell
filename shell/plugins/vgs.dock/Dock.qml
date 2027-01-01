import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "DockModel.js" as Model

// One screen's dock: the plate, the items in a row and the one menu they
// share, as the content of shell.layers.showEdge. The window reaches from
// the plate's inner side to the screen's edge, so a pointer thrown to the edge
// still lands on an app.
Item {
    id: dock

    required property var service
    property var screen: null
    property bool atEdge: false

    readonly property string edge: service.position
    readonly property bool vertical: edge === "left" || edge === "right"
    readonly property bool reversed: edge === "left" || edge === "top"
    // The bar reserves the top of the screen before the dock (BarHost.qml).
    readonly property int span: !screen ? 0 : vertical ? screen.height - Theme.bar.height : screen.width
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
    readonly property var sizes: Model.layout(slots, measures, Math.max(0, span - 2 * margin))
    readonly property int iconSize: sizes ? sizes.icon : 0
    readonly property int inset: plate.paintOutset + rise + hop
    readonly property int plateDepth: above + iconSize + below
    readonly property int thickness: inset + plateDepth + margin
    readonly property int iconTop: reversed ? margin + below : inset + above
    readonly property bool motion: Theme.motion.scale > 0
    readonly property int duration: motion ? Theme.motion.duration[service.settings.speed] : 0
    readonly property int rise: motion && service.settings.grow ? Math.round(iconSize * (service.settings.grownSize - 100) / 100) : 0
    readonly property int hop: motion && service.settings.bounce && Theme.motion.duration.slow > 0 ? Theme.space.lg : 0
    // Keep the window and the resting slots still. Each icon carries its
    // hit box as it grows, within the space left after the row fits.
    readonly property int spare: screen && sizes ? Math.max(0, span - 2 * margin - sizes.length - 2 * plate.paintOutset) : 0
    readonly property int room: Math.min(spare, 2 * rise)
    readonly property int length: sizes ? sizes.length + 2 * plate.paintOutset + room : 0
    // Ease only the entry and exit. Motion inside follows the pointer directly.
    readonly property bool growing: rise > 0 && room > 0 && hover.hovered && !dragging && !menu.opened && !gridOpen
    property real growthAmount: growing ? 1 : 0
    Behavior on growthAmount {
        enabled: dock.duration > 0 && !dock.dragging && !dock.gridOpen
        NumberAnimation { duration: dock.duration; easing.type: Theme.motion.easing.standard }
    }
    readonly property var pose: growthAmount > 0 && rise && room && !dragging && !gridOpen
        ? Model.spread(slots, sizes, along(hover.point.position) - (length - sizes.length) / 2, rise * growthAmount, room) : null
    readonly property real growth: pose ? pose.extra : 0
    readonly property int leading: allApps || firstDrop ? 1 : 0
    property string draggedKey: ""
    property point dragPoint
    readonly property bool dragging: draggedKey !== ""
    readonly property int dragIndex: dragging ? service.items.findIndex(item => item.key === draggedKey) : -1
    onVisibleChanged: if (!visible) draggedKey = ""
    readonly property int dragSlot: dragging && inside(dragPoint) ? gapAt(along(dragPoint)) : -1

    readonly property var presence: Model.presence({
        when: service.settings.when, empty: slots.length === 0,
        occupied: screen === null || service.occupied(screen.name), atEdge: atEdge,
        menuOpen: menu.opened || gridOpen || dragging
    })
    readonly property bool shown: presence.shown
    readonly property bool strip: presence.strip
    readonly property bool barEdge: true
    readonly property bool reserve: presence.reserve
    readonly property bool ownsMotion: true
    readonly property bool leaving: !shown && opacity > 0 && duration > 0
    opacity: shown ? 1 : 0
    Behavior on opacity {
        enabled: dock.duration > 0
        NumberAnimation { duration: dock.duration; easing.type: Theme.motion.easing.standard }
    }
    transform: Translate {
        readonly property real travel: (1 - dock.opacity) * dock.thickness * (dock.reversed ? -1 : 1)
        x: dock.vertical ? travel : 0
        y: dock.vertical ? 0 : travel
    }

    function itemOf(key) { return service.items.find(item => item.key === key) || null; }

    function along(point) { return vertical ? point.y : point.x; }
    function across(point) { return vertical ? point.x : point.y; }

    function inside(point) {
        const depth = reversed ? thickness - across(point) : across(point);
        return along(point) >= plate.start && along(point) <= plate.start + plate.span && depth >= inset && depth <= thickness;
    }
    function slotAt(at) {
        let i = 0;
        while (i < service.items.length && service.items[i].kind === "app") {
            const item = entries.itemAt(i);
            if (!item || at < row.start + along(item) + iconSize / 2) break;
            i++;
        }
        return i;
    }
    function before(slot) {
        const item = service.items[slot];
        return item && item.kind === "app" ? item.key : "";
    }
    function gapAt(at) {
        const stride = iconSize + row.spacing;
        const first = row.start + leading * stride + iconSize / 2;
        return Model.dragGap(at - first, stride, service.items.filter(item => item.kind === "app").length);
    }
    function dragOffset(index) {
        if (dragSlot < 0) return 0;
        const stride = iconSize + row.spacing;
        if (index < dragIndex && index >= dragSlot) return stride;
        if (index > dragIndex && index <= dragSlot) return -stride;
        return 0;
    }
    function finishDrag(point) {
        const item = itemOf(draggedKey);
        const gap = inside(point) ? gapAt(along(point)) : -1;
        const anchor = before(gap > dragIndex ? gap + 1 : gap);
        draggedKey = "";
        if (!item) return;
        if (gap >= 0) service.run({ id: "move", key: item.key, before: anchor });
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
        function onGridDrop(output, app, x, y, reserved) {
            if (!dock.visible || !dock.screen || dock.screen.name !== output) return;
            const zones = reserved === null ? [0, 0, 0, dock.reserve ? dock.thickness : 0] : reserved;
            const local = Model.gridPoint(dock.edge, dock.screen, zones, dock.length, dock.thickness, dock.reserve, x, y);
            if (dock.inside(local))
                dock.service.run({ id: "keep", entry: app, before: dock.before(dock.slotAt(dock.along(local))) });
        }
    }

    // The edge light stays off: a dock stands for hours, and the light would
    // draw frames all that time.
    GlassSurface {
        id: plate
        surface: "dock"
        visible: dock.service.settings.background
        edgeShown: false
        readonly property real start: paintOutset + (dock.room - dock.growth) / 2
        readonly property real span: dock.sizes ? dock.sizes.length + dock.growth : 0
        readonly property int depth: dock.reversed ? dock.margin : dock.inset
        x: dock.vertical ? depth : start
        y: dock.vertical ? start : depth
        width: dock.vertical ? dock.plateDepth : span
        height: dock.vertical ? span : dock.plateDepth
    }

    // The gaps and the ends of the row take the same right click with or
    // without a background. The icons above them take their own clicks.
    // keyboard-path: Dock settings opens from Settings and the menu takes keys once open
    MouseArea {
        x: plate.x
        y: plate.y
        width: plate.width
        height: plate.height
        acceptedButtons: Qt.RightButton
        enabled: dock.shown && !dock.dragging && !dock.gridOpen
        PointerCursor {}
        onClicked: mouse => {
            menuPlace.key = "";
            menuPlace.start = dock.along(mapToItem(dock, mouse.x, mouse.y));
            menuPlace.span = Theme.divider.thickness;
            menu.open("pointer");
        }
    }

    // No explicit width or height, so Flow keeps one run in either direction.
    // https://doc.qt.io/qt-6/qml-qtquick-flow.html
    Flow {
        id: row
        readonly property real start: dock.sizes ? (dock.length - dock.sizes.length) / 2 + dock.sizes.padding : 0
        flow: dock.vertical ? Flow.TopToBottom : Flow.LeftToRight
        x: dock.vertical ? 0 : start
        y: dock.vertical ? start : 0
        spacing: dock.sizes ? dock.sizes.gap : 0

        Item {
            objectName: "dockFirstDrop"
            visible: dock.firstDrop
            width: dock.vertical ? dock.thickness : dock.iconSize
            height: dock.vertical ? dock.iconSize : dock.thickness
            Icon {
                name: "pin"
                size: dock.iconSize
                x: dock.vertical ? dock.iconTop : 0
                y: dock.vertical ? 0 : dock.iconTop
            }
        }

        Item {
            objectName: "dockAllApps"
            visible: dock.allApps
            width: dock.vertical ? dock.thickness : dock.iconSize
            height: dock.vertical ? dock.iconSize : dock.thickness
            transform: Translate {
                x: dock.vertical ? 0 : -dock.growth / 2
                y: dock.vertical ? -dock.growth / 2 : 0
            }
            Accessible.role: Accessible.Button
            Accessible.name: "All apps"
            Icon {
                x: (dock.vertical ? dock.iconTop : 0) + (dock.iconSize - size) / 2
                y: (dock.vertical ? 0 : dock.iconTop) + (dock.iconSize - size) / 2
                name: "layout-grid"
                size: Math.min(dock.iconSize, Math.max(Theme.icon.size.xl, Math.round(dock.iconSize / 2)))
            }
            // keyboard-path: the All apps shortcut opens the same grid
            MouseArea {
                anchors.fill: parent
                onClicked: dock.service.toggleGrid()
                PointerCursor {}
            }
            Tooltip { text: "All apps"; side: dock.vertical ? "right" : "below" }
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
                vertical: dock.vertical
                reversed: dock.reversed
                iconTop: dock.iconTop
                drawnSize: dock.pose && slot < dock.pose.sizes.length ? Math.round(dock.pose.sizes[slot]) : size
                offset: dock.draggedKey === modelData && dock.dragSlot >= 0 ? (dock.dragSlot - index) * (dock.iconSize + row.spacing)
                    : dock.dragging ? dock.dragOffset(index)
                    : dock.pose && slot < dock.pose.offsets.length ? dock.pose.offsets[slot] : 0
                lift: dock.draggedKey === modelData && dock.dragSlot >= 0 ? (iconTop + size / 2 - dock.across(dock.dragPoint)) * (reversed ? -1 : 1) : 0
                opacity: dock.draggedKey === modelData && dock.dragSlot < 0 && item && item.kept ? 0 : 1
                hop: dock.hop
                z: dock.draggedKey === modelData ? 1 : 0
                room: dock.below
                bare: !plate.visible
                thickness: dock.thickness
                onRan: action => dock.service.run(action)
                onMoved: point => {
                    dock.dragPoint = mapToItem(dock, point);
                    dock.draggedKey = modelData;
                }
                onDropped: point => dock.finishDrag(mapToItem(dock, point))
                onCanceled: dock.draggedKey = ""
                onMenuAsked: {
                    menuPlace.key = modelData;
                    menuPlace.start = row.start + dock.along(entry) + entry.offset + (entry.size - entry.drawnSize) / 2;
                    menuPlace.span = entry.drawnSize;
                    menu.open("pointer");
                }
            }
        }
    }

    Label {
        readonly property var pin: dock.dragIndex < 0 ? null : dock.service.items[dock.dragIndex]
        visible: dock.dragging && dock.dragSlot < 0 && pin !== null && pin.kept
        role: "item"
        text: "Unpin"
        readonly property real centre: row.start + (dock.leading + dock.dragIndex) * (dock.iconSize + row.spacing) + dock.iconSize / 2
        x: (dock.vertical ? dock.iconTop + dock.iconSize / 2 : centre) - width / 2
        y: (dock.vertical ? centre : dock.iconTop + dock.iconSize / 2) - height / 2
    }

    // The menu's place is no item's child: an app that quits takes its item
    // away while the menu is open.
    Item {
        id: menuPlace

        property string key: ""
        readonly property var item: dock.itemOf(key)
        readonly property var groups: item === null || item.kind === "separator" ? []
            : Model.menu(item, dock.service.items, dock.service.shell.minimize.available, dock.service.clients)
        readonly property var actions: groups.reduce((all, group) => all.concat(group), [])

        function action(id) { return actions.find(action => action.id === id) || null; }
        onActionsChanged: if (key !== "" && actions.length === 0 && menu.opened) menu.close();

        // Menu opens below and to the right of this box. At the right
        // or bottom edge the compositor flips it to the other side.
        property real start: 0
        property int span: 0
        x: !dock.vertical ? start : dock.reversed ? dock.thickness + Theme.menu.gap : -width - Theme.menu.gap
        y: dock.vertical ? start : plate.y - (dock.reversed ? 0 : Theme.menu.gap)
        width: dock.vertical ? dock.iconSize : span
        height: dock.vertical ? span : plate.height

        component Entry: MenuItem {
            property string does: ""
            visible: menuPlace.action(does) !== null
            onTriggered: dock.service.run(menuPlace.action(does))
        }

        Menu {
            id: menu
            objectName: "dockMenu"

            MenuItem {
                visible: menuPlace.key === ""
                text: "Dock settings"
                iconName: "settings"
                opensDialog: true
                onTriggered: dock.service.shell.surfaces.openPage("vgs.dock", "Settings")
            }
            MenuDivider { visible: menuPlace.key === "" }
            MenuItem {
                visible: menuPlace.key === ""
                text: "Always show"
                checked: dock.service.settings.when === "always"
                onTriggered: dock.service.run({ id: "visibility", when: "always" })
            }
            MenuItem {
                visible: menuPlace.key === ""
                text: "Hidden"
                checked: dock.service.settings.when === "edge"
                onTriggered: dock.service.run({ id: "visibility", when: "edge" })
            }

            Entry { does: "open"; iconName: "plus"; text: "New window" }
            Entry {
                does: "keep"
                iconName: "pin"
                text: "Pin to dock"
                disabledReason: menuPlace.item && menuPlace.item.entry === "" ? "This app needs a launcher to open from the dock." : ""
            }
            Entry { does: "remove"; iconName: "pin-off"; text: "Unpin from dock" }
            Entry { does: "left"; iconName: dock.vertical ? "arrow-up" : "arrow-left"; text: dock.vertical ? "Move up" : "Move left" }
            Entry { does: "right"; iconName: dock.vertical ? "arrow-down" : "arrow-right"; text: dock.vertical ? "Move down" : "Move right" }
            MenuDivider { visible: menuPlace.groups.length > 1 }
            Entry { does: "minimize"; iconName: "arrow-down-to-line"; text: "Minimize window" }
            Entry { does: "bring-back"; iconName: "app-window"; text: "Restore window" }
            Entry { does: "close"; iconName: "x"; text: "Close window" }
        }
    }
}
