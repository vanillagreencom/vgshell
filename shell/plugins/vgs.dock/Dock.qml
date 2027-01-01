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
    readonly property int length: sizes ? sizes.length + 2 * plate.paintOutset : 0

    readonly property var presence: Model.presence({
        when: service.settings.when, empty: slots.length === 0,
        occupied: screen === null || service.occupied(screen.name), atEdge: atEdge,
        menuOpen: menu.opened || gridOpen
    })
    readonly property bool shown: presence.shown
    readonly property bool strip: presence.strip
    readonly property bool reserve: presence.reserve

    function itemOf(key) { return service.items.find(item => item.key === key) || null; }

    Connections {
        target: dock.service
        function onGridDrop(output, app, x, y) {
            if (!dock.visible || !dock.screen || dock.screen.name !== output) return;
            const local = x - (dock.screen.width - dock.length) / 2;
            if (local < plate.x || local > plate.x + plate.width || y < dock.screen.height - dock.thickness) return;
            const next = dock.service.items.find((item, i) => item.kept &&
                local < row.x + entries.itemAt(i).x + dock.iconSize / 2);
            dock.service.run({ id: "keep", entry: app, before: next ? next.entry : "" });
        }
    }

    // The edge light stays off: a dock stands for hours, and the light would
    // draw frames all that time.
    GlassSurface {
        id: plate
        surface: "dock"
        visible: dock.service.settings.background
        edgeShown: false
        x: paintOutset
        y: paintOutset
        width: dock.sizes ? dock.sizes.length : 0
        height: dock.above + dock.iconSize + dock.below
    }

    Row {
        id: row
        x: dock.sizes ? plate.x + dock.sizes.padding : 0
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
                item: dock.itemOf(modelData)
                source: item !== null && item.kind !== "separator" ? dock.service.iconOf(item.entry) : ""
                size: item !== null && item.kind === "separator" && dock.sizes ? dock.sizes.separator : dock.iconSize
                iconSize: dock.iconSize
                iconTop: plate.y + dock.above
                room: dock.below
                bare: !plate.visible
                height: dock.thickness
                onRan: action => dock.service.run(action)
                onMenuAsked: {
                    menuPlace.key = modelData;
                    menuPlace.x = row.x + entry.x;
                    menuPlace.width = entry.width;
                    menu.open("pointer");
                }
            }
        }
    }

    // The menu's place is no item's child: an app that quits takes its item
    // away while the menu is open.
    Item {
        id: menuPlace

        property string key: ""
        readonly property var item: dock.itemOf(key)
        readonly property var actions: item === null || item.kind === "separator" ? [] : Model.menu(item).reduce((all, group) => all.concat(group), [])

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
            MenuDivider { visible: menuPlace.action("open") !== null && menuPlace.action("close") !== null }
            Entry { does: "close"; iconName: "x"; text: "Close window" }
        }
    }
}
