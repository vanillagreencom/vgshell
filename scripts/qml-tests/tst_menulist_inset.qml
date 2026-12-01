import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// Select's list and Menu draw through one MenuList: the hover plate on the
// first entry stands `menu.inset` from the window's left, top and right
// edges, the plate on the last entry stands as far from its bottom, left
// and right, and both lists take the same inset at every corner value, so
// no gap shows under the last entry past it.
Item {
    id: root
    width: 320
    height: 320

    // A menu built for each corner value: the stand-in window keeps the
    // size its first show took.
    Component {
        id: menuHost
        Item {
            readonly property alias menu: menu
            width: 60
            height: 26
            Menu { id: menu
                MenuItem { text: "Edit"; iconName: "pencil" }
                MenuItem { text: "Duplicate"; iconName: "copy" }
                MenuItem { text: "Remove"; iconName: "trash" }
            }
        }
    }
    Select { id: select; y: 60; width: 200; model: ["Claude Code", "Codex", "Copilot"] }

    TestCase {
        name: "menu list inset"
        when: windowShown

        function init() { Theme.appearanceInput = ""; UnitTheme.reset(); }
        function cleanup() { select.choose(select.currentIndex); Theme.appearanceInput = ""; UnitTheme.reset(); }

        function selectWindow() {
            for (let i = 0; i < select.resources.length; i++)
                if (select.resources[i].anchor !== undefined) return select.resources[i];
            return null;
        }
        // The plate's gaps to the window's edges with the plate on ENTRY.
        function gaps(plate, entry, window) {
            tryVerify(() => plate.target === entry && plate.y === entry.mapToItem(plate.parent, 0, 0).y && plate.width === entry.width && plate.height === entry.height && plate.opacity === 1, 2000, "the plate lands on the entry");
            const p = plate.mapToItem(window.contentItem, 0, 0);
            return { left: p.x, right: window.width - p.x - plate.width, top: p.y, bottom: window.height - p.y - plate.height };
        }

        function test_menu_rows_are_inset_evenly_data() {
            return [{ tag: "square", c: 0 }, { tag: "middle", c: 8 }, { tag: "full", c: 16 }];
        }
        function test_menu_rows_are_inset_evenly(data) {
            Theme.appearanceInput = JSON.stringify({ controlRadius: data.c });
            const menu = createTemporaryObject(menuHost, root).menu;
            menu.open("key");
            const window = menu.surface, all = menu.items(), plate = menu.plate;
            const first = gaps(plate, all[0], window);
            menu.keyTo(all.length - 1);
            const last = gaps(plate, all[all.length - 1], window);
            compare(first.left, Theme.menu.inset, "left");
            compare(first.right, Theme.menu.inset, "right");
            compare(first.top, Theme.menu.inset, "above the first row");
            compare(last.bottom, first.top, "below the last row equals above the first");
            compare(last.left, first.left);
            compare(last.right, first.right);
            menu.close();
        }

        function test_select_rows_are_inset_as_the_menus_data() { return test_menu_rows_are_inset_evenly_data(); }
        function test_select_rows_are_inset_as_the_menus(data) {
            Theme.appearanceInput = JSON.stringify({ controlRadius: data.c });
            select.choose(0);
            select.openList();
            const window = selectWindow(), list = select.frame.view, plate = select.frame.plate;
            tryVerify(() => list.itemAtIndex(2) !== null, 1000, "the list builds its entries");
            const first = gaps(plate, list.itemAtIndex(0), window);
            keyClick(Qt.Key_Down); keyClick(Qt.Key_Down);
            const last = gaps(plate, list.itemAtIndex(2), window);
            compare(first.left, Theme.menu.inset);
            compare(first.right, Theme.menu.inset);
            compare(first.top, Theme.menu.inset);
            compare(last.bottom, first.top, "the space below the last row equals the space above the first");
            compare(last.left, first.left);
            compare(last.right, first.right);
        }
    }
}
