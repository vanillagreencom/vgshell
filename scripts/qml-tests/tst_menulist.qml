import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// MenuList's divider: a MenuDivider among a Menu's entries runs from the
// window's border to its border, past the entries' inset, with
// `menu.inset` above and below its line, and the keys and type-ahead pass
// over it. A pointer that moves from an entry into the side inset leaves
// the entries: the plate goes and Enter triggers nothing.
Item {
    id: root
    width: 320
    height: 320

    property int opened: 0
    Item { id: host; width: 60; height: 26
        Menu { id: menu
            MenuItem { text: "Open"; onTriggered: root.opened += 1 }
            MenuDivider { id: divider }
            MenuItem { text: "Remove" }
        }
    }

    TestCase {
        name: "menu list"
        when: windowShown

        function init() { Theme.appearanceInput = ""; UnitTheme.reset(); }
        function cleanup() { menu.close(); Theme.appearanceInput = ""; UnitTheme.reset(); }

        function test_a_divider_runs_border_to_border_data() {
            return [{ tag: "square", c: 0 }, { tag: "full", c: 16 }];
        }
        function test_a_divider_runs_border_to_border(data) {
            Theme.appearanceInput = JSON.stringify({ controlRadius: data.c });
            menu.open("key");
            const window = menu.surface;
            const line = divider.children[0];
            // The window's content takes the window's size a turn after it
            // shows.
            tryVerify(() => line.mapToItem(window.contentItem, 0, 0).x + line.width === window.width - Theme.border.thin, 1000, "the line ends at the right border");
            const at = line.mapToItem(window.contentItem, 0, 0);
            compare(at.x, Theme.border.thin, "the line starts at the left border");
            compare(line.height, Theme.divider.thickness);
            verify(Qt.colorEqual(line.color, Theme.menu.divider), "the line draws the menu's divider colour");
            const all = menu.items();
            const above = all[0].mapToItem(window.contentItem, 0, all[0].height).y;
            const below = all[1].mapToItem(window.contentItem, 0, 0).y;
            compare(at.y - above, Theme.menu.inset, "the inset above the line");
            compare(below - (at.y + line.height), Theme.menu.inset, "the inset below the line");
        }

        function test_the_side_inset_leaves_the_entries() {
            root.opened = 0;
            menu.open("pointer");
            const window = menu.surface, entry = menu.items()[0];
            tryVerify(() => entry.width > 0 && entry.mapToItem(window.contentItem, 0, 0).x === Theme.menu.inset, 1000, "the entry stands at the inset");
            const middle = entry.mapToItem(window.contentItem, entry.width / 2, entry.height / 2);
            mouseMove(window.contentItem, middle.x, middle.y);
            mouseMove(window.contentItem, middle.x + 4, middle.y);
            tryCompare(menu, "currentIndex", 0, 1000, "a hover on the entry highlights it");
            mouseMove(window.contentItem, Theme.border.thin + 2, middle.y);
            tryCompare(menu, "currentIndex", -1, 1000, "the side inset leaves the entries");
            keyClick(Qt.Key_Return);
            compare(root.opened, 0, "Enter triggers no entry from the inset");
        }

        function test_the_keys_pass_over_a_divider() {
            menu.open("key");
            compare(menu.items().length, 2, "the divider is no entry");
            compare(menu.currentIndex, 0);
            keyClick(Qt.Key_Down);
            compare(menu.currentIndex, 1, "Down lands on the entry after the divider");
            compare(menu.items()[1].text, "Remove");
        }
    }
}
