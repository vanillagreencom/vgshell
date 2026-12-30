import QtQuick
import QtTest
import Quickshell
import qs.Ui

Item {
    id: root
    width: 400
    height: 400
    property var screen: null

    function json(value) { return JSON.stringify(value); }
    function typeName(item) { return String(item).split("(")[0]; }

    Menu { id: barMenu; MenuItem { text: "Open" } }
    Loader {
        id: tray
        active: false
        sourceComponent: Item {
            // QsMenuOpener exposes a QAbstractListModel as children alongside
            // the menu in TrayMenu.qml. Its entries are data, not windows.
            QtObject {
                property ListModel children: ListModel { ListElement { text: "Open" } }
            }
            property alias menu: trayMenu
            Menu { id: trayMenu; MenuItem { text: "Open" } }
        }
    }
    Select { id: select; model: ["one", "two"] }

    TestCase {
        name: "KeyboardFocus"
        when: windowShown
        property var reader

        function initTestCase() {
            // Run the smoke reader itself with the offscreen window registry.
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../smoke/Probe.qml"), false);
            request.send();
            const source = request.responseText;
            const start = source.indexOf("function keyboardFocus()");
            const end = source.indexOf("function savedFooter(", start);
            verify(start >= 0 && end > start);
            const method = source.slice(start, end)
                .replace("Compositor.inputSurfaces", "surfaces")
                .replace("Capabilities.covers.secureRoots", "({})");
            reader = Qt.createQmlObject("import QtQuick\nimport Quickshell\nQtObject {"
                + "component PanelWindow: QtObject {}\nproperty var root; property var surfaces;\n"
                + method + "}", root);
            reader.root = root;
        }

        function init() {
            QsWindow.window = root;
            reader.surfaces = [{ window: root.Window.window }];
        }

        function cleanup() {
            barMenu.close();
            tray.active = false;
            select.tracker.popup.visible = false;
            QsWindow.window = null;
        }

        function test_overlays_data() {
            return [{ tag: "bar", menu: barMenu }, { tag: "tray", menu: tray },
                { tag: "list", menu: select }];
        }

        function test_overlays(data) {
            tray.active = data.menu === tray;
            const menu = tray.active ? tray.item.menu : data.menu;
            if (menu === select) select.openList();
            else menu.open("pointer");
            const popup = menu.tracker.popup;
            verify(popup.visible);
            const result = JSON.parse(reader.keyboardFocus());
            compare(result.status, "read", JSON.stringify(result));
            verify(result.windows.some(name => name.includes("/popup:")), JSON.stringify(result));
        }

        function test_unready() {
            reader.surfaces = [{ window: null }];
            const result = JSON.parse(reader.keyboardFocus());
            compare(result.status, "unavailable");
            compare(result.focused, null);
        }
    }
}
