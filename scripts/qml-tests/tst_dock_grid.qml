import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Unit
import "../../shell/plugins/vgs.dock" as Dock

Item {
    id: root
    width: 800
    height: 600
    property var actions: []
    property string dismissed: ""

    Dock.AppGrid {
        id: grid
        anchors.fill: parent
        shell: ({
            settings: { kept: [] },
            screens: { current: { name: "test" } },
            ipc: { call: function(name, text) {
                root.actions.push(JSON.parse(text));
                return "ok";
            } },
            surfaces: { hide: function(kind) { root.dismissed = kind; } }
        })
    }

    TestCase {
        name: "dockGrid"
        when: windowShown
        function apps(names) {
            return names.map(name => ({
                id: name.toLowerCase(), name: name, icon: "", genericName: "", comment: "", keywords: []
            }));
        }
        function init() {
            root.actions = [];
            root.dismissed = "";
            DesktopEntries.applications.values = apps(["Alpha", "Beta"]);
            grid.open("{}");
            tryVerify(() => findChild(grid, "dockApp:beta") !== null);
            const tile = findChild(grid, "dockApp:beta");
            tryVerify(() => tile.x === grid.cellWidth && tile.width > 0 && tile.height > 0);
            root.actions = [];
        }
        function cleanup() {
            grid.close();
            DesktopEntries.applications.values = [];
            Theme.appearanceInput = "";
            UnitTheme.reset();
        }
        function test_picker_selects_the_first_match_after_fast_typing() {
            DesktopEntries.applications.values = apps(["Alpha", "Zebra", "Zx Dock one", "Zx Dock two"]);
            grid.open('{"pick":true}');
            tryVerify(() => findChild(grid, "dockApp:zx dock one") !== null);
            grid.initialFocus.forceActiveFocus();
            keyClick(Qt.Key_Z);
            keyClick(Qt.Key_X);
            compare(grid.initialFocus.text, "zx");
            compare(grid.results.map(app => app.label), ["Zx Dock one", "Zx Dock two"]);
            tryCompare(grid, "selectedId", "zx dock one", 1000, "the picker selects the first match");
            root.actions = [];
            keyClick(Qt.Key_Return);
            compare(root.actions, [{ id: "keep", entry: "zx dock one" }]);
            compare(root.dismissed, "overlay");
        }
        function test_active_window_border_tracks_theme_and_settings() {
            const plate = findChild(grid, "dockPlate");
            const edge = plate.children[1];
            compare(UnitTheme.override({ palette: { accent: "#3877dd" }, hyprland: { border: { size: 4 } } }), "ok");
            verify(edge.visible);
            compare(edge.border.width, 4);
            verify(Qt.colorEqual(edge.border.color, "#3877dd"));
            Theme.appearanceInput = JSON.stringify({ borderWidth: 7, glassSurfaces: { dock: "on" } });
            compare(edge.border.width, 7);
            verify(Qt.colorEqual(edge.border.color, Theme.color.accent));
            verify(edge.visible);
            Theme.appearanceInput = JSON.stringify({ borderWidth: 0, glassEnabled: false });
            compare(edge.border.width, Theme.surface.border);
            verify(Qt.colorEqual(edge.border.color, Theme.surface.level.raised.border));
        }
        function test_arrows_move_the_grid_highlight_without_a_field_ring() {
            const search = grid.initialFocus;
            search.forceActiveFocus();
            mouseMove(findChild(grid, "dockApp:alpha"));
            keyClick(Qt.Key_Right);
            compare(grid.selectedId, "alpha");
            const ring = search.background.children.find(item => item.target === search);
            compare(ring.visible, false, "Right highlights an app alone");
            keyClick(Qt.Key_Right);
            compare(grid.selectedId, "beta");
            compare(ring.visible, false, "another Right leaves the field plain");
            const tile = findChild(grid, "dockApp:beta");
            const plate = findChild(grid, "dockSelection");
            compare(tile.mapToItem(plate, 0, 0).x, 0);
            const highlight = findChild(grid, "dockGrid").highlightItem;
            verify(highlight.visible);
            compare(tile.mapToItem(highlight, 0, 0), Qt.point(0, 0));
            DesktopEntries.applications.values = apps(["Alpha", "Beta"]);
            wait(0);
            compare(grid.selectedId, "beta");
            compare(findChild(grid, "dockApp:beta"), tile);
            DesktopEntries.applications.values = apps(["Aardvark", "Alpha", "Beta", "Gamma"]);
            wait(0);
            compare(grid.selectedId, "beta", "a new app before the selection preserves its identity");
            compare(grid.selectedIndex, 2);
            compare(tile.mapToItem(plate, 0, 0), Qt.point(0, 0));
            compare(tile.mapToItem(highlight, 0, 0), Qt.point(0, 0));
            keyClick(Qt.Key_Right);
            compare(grid.selectedId, "gamma");
            keyClick(Qt.Key_A);
            tryCompare(grid, "selectedId", "aardvark");
        }
        function test_a_new_query_resets_the_same_results_but_a_new_list_keeps_the_id() {
            DesktopEntries.applications.values = apps(["Zebra", "Zx Dock one", "Zx Dock two"]);
            grid.initialFocus.forceActiveFocus();
            keyClick(Qt.Key_Z);
            keyClick(Qt.Key_X);
            compare(grid.selectedId, "zx dock one");
            keyClick(Qt.Key_Right);
            compare(grid.selectedId, "zx dock two");
            const before = grid.results.map(app => app.appId);
            keyClick(Qt.Key_Space);
            compare(grid.results.map(app => app.appId), before);
            compare(grid.selectedId, "zx dock one", "a new query selects the first match even with the same results");
            keyClick(Qt.Key_Right);
            const tile = findChild(grid, "dockApp:zx dock two");
            DesktopEntries.applications.values = apps(["Zebra", "Zx Dock first", "Zx Dock one", "Zx Dock two"]);
            wait(0);
            compare(grid.selectedId, "zx dock two", "an insertion keeps the selected app");
            compare(findChild(grid, "dockApp:zx dock two"), tile);
            compare(grid.selectedIndex, 2);
            DesktopEntries.applications.values = apps(["Zebra", "Zx Dock earlier", "Zx Dock first", "Zx Dock one", "Zx Dock two"]);
            keyClick(Qt.Key_Left);
            wait(0);
            compare(grid.selectedId, "zx dock one", "an arrow during a refresh moves one tile");
        }
        function test_large_grid_scrolls_and_keeps_drag_coordinates() {
            DesktopEntries.applications.values = apps(Array.from({ length: 300 }, (_, index) => "App" + String(index + 100)));
            const scroll = findChild(grid, "dockScroll");
            const view = findChild(grid, "dockGrid");
            tryVerify(() => scroll.overflowing);
            const fieldY = grid.initialFocus.y;
            compare(scroll.fadeAbove, 0);
            compare(scroll.fadeBelow, 1);
            verify(scroll.bar.visible);
            const touchpad = scroll.contentItem.children.find(child => child.view === scroll);
            verify(touchpad.move(0, 40, 1000));
            compare(scroll.contentY, 100);
            scroll.contentY = 0;
            grid.initialFocus.forceActiveFocus();
            keyClick(Qt.Key_PageDown);
            compare(scroll.contentY, scroll.height);
            keyClick(Qt.Key_PageUp);
            compare(scroll.contentY, 0);
            verify(view.contentItem.children.length < 300, "only nearby tiles are built");
            tryVerify(() => findChild(grid, "dockApp:app100") !== null);
            const first = findChild(grid, "dockApp:app100");
            mouseWheel(first, first.width / 2, first.height / 2, 0, -120);
            tryVerify(() => scroll.contentY > 0, 1000, "the wheel reaches the scroll area over a tile");
            tryCompare(scroll, "moving", false);
            verify(scroll.fadeAbove > 0);
            compare(scroll.fadeBelow, 1);
            const thumb = scroll.bar.thumb;
            mousePress(thumb, thumb.width / 2, 5);
            mouseMove(thumb, thumb.width / 2, scroll.bar.height);
            mouseRelease(thumb, thumb.width / 2, scroll.bar.height);
            tryCompare(scroll, "fadeBelow", 0);
            compare(scroll.fadeAbove, 1);
            grid.initialFocus.forceActiveFocus();
            keyClick(Qt.Key_Right);
            tryCompare(scroll, "contentY", 0);
            for (let i = 0; i < grid.rows; i++) keyClick(Qt.Key_Down);
            verify(scroll.contentY > 0);
            tryVerify(() => findChild(grid, "dockApp:" + grid.selectedId) !== null);
            const tile = findChild(grid, "dockApp:" + grid.selectedId);
            verify(tile !== null);
            const at = tile.mapToItem(scroll, 0, 0);
            verify(at.y + tile.height <= scroll.height - scroll.fadeExtent);
            compare(tile.mapToItem(view.highlightItem, 0, 0), Qt.point(0, 0));
            const plate = findChild(grid, "dockSelection");
            const menu = plate.children.find(child => child.opened !== undefined);
            keyClick(Qt.Key_Menu);
            tryCompare(menu, "opened", true);
            compare(menu.items()[0].text, "Pin to dock");
            keyClick(Qt.Key_Escape);
            tryCompare(menu, "opened", false);
            // The stand-in popup does not restore native activation.
            root.Window.window.requestActivate();
            tryCompare(grid.initialFocus, "activeFocus", true);
            const x = tile.width / 2 + Application.styleHints.startDragDistance + 1;
            const y = tile.height / 2;
            const drop = tile.mapToItem(grid, x, y);
            mousePress(tile);
            mouseMove(tile, x, y);
            mouseRelease(tile, x, y);
            compare(root.actions[0].id, "drop");
            compare(root.actions[0].entry, grid.selectedId);
            // QtTest sends integer window coordinates to a centred plate
            // whose origin can lie on a half pixel.
            verify(Math.abs(root.actions[0].x - drop.x) <= 1);
            verify(Math.abs(root.actions[0].y - drop.y) <= 1);
            keyClick(Qt.Key_Z);
            tryCompare(scroll, "contentY", 0);
            compare(grid.initialFocus.y, fieldY);
            compare(scroll.fadeAbove, 0);
            compare(scroll.fadeBelow, 0);
            verify(!scroll.bar.visible);
        }
        function test_click() {
            const tile = findChild(grid, "dockApp:beta");
            mousePress(tile);
            compare(grid.selectedId, "beta");
            compare(root.actions.length, 0);
            mouseRelease(tile);
            compare(root.actions.length, 1);
            compare(root.actions[0].id, "open");
            compare(root.actions[0].entry, "beta");
            compare(root.dismissed, "overlay");
        }
        function test_drag() {
            const tile = findChild(grid, "dockApp:beta");
            mousePress(tile);
            const x = tile.width / 2 + Application.styleHints.startDragDistance + 1;
            mouseMove(tile, x, tile.height / 2);
            verify(grid.dragged !== null);
            compare(grid.dragged.appId, "beta");
            mouseRelease(tile, x, tile.height / 2);
            compare(grid.dragged, null);
            compare(root.actions.length, 1);
            compare(root.actions[0].id, "drop");
            compare(root.actions[0].entry, "beta");
            compare(root.dismissed, "");
        }
    }
}
