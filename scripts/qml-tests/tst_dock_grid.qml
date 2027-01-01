import QtQuick
import QtTest
import Quickshell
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
        function init() {
            root.actions = [];
            root.dismissed = "";
            DesktopEntries.applications.values = ["Alpha", "Beta"].map(name => ({
                id: name.toLowerCase(), name: name, icon: "", genericName: "", comment: "", keywords: []
            }));
            grid.open("{}");
            tryVerify(() => findChild(grid, "dockApp:beta") !== null);
            root.actions = [];
        }
        function cleanup() {
            grid.close();
            DesktopEntries.applications.values = [];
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
