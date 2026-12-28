import QtQuick
import QtQuick.Templates as T
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.automations" as Automations
import "../../shell/plugins/vgs.local-sync" as LocalSync
import "../../shell/plugins/vgs.notifications" as Notifications
import "../../shell/plugins/vgs.notifications/Appearance.js" as Appearance

// Two quick clicks on any control built on Qt's button give two clicks, and
// one press gives at most one (PointerCursor). Qt drops the second click of
// a button whose signal 64 places from doubleClicked has a listener, so the
// `64 properties` rows add 64 listened properties: whatever a control
// declares, one of them stands there. A MouseArea and an item with a
// TapHandler, which hold a PointerCursor too, keep the clicks Qt gives them.
Item {
    id: root
    width: 600
    height: 400

    // Run once, by the PointHandler `late` adds to a button.
    property var pending: null

    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT)

    Component { id: barItem; BarItem { iconName: "plug"; label: "Plugins" } }
    Component { id: button; Button { text: "Scan" } }
    Component { id: checkableButton; Button { text: "Scan"; checkable: true } }
    Component { id: iconButton; IconButton { iconName: "settings"; label: "Settings" } }
    Component { id: titleButton; TitleButton { text: "Title" } }
    Component { id: toggleButton; ToggleButton { text: "Toggle" } }
    Component { id: rowAction; RowAction { text: "Forget" } }
    Component { id: switchControl; Switch { text: "Switch" } }
    Component { id: checkbox; Checkbox { text: "Check" } }
    Component { id: radio; Radio { text: "One" } }
    Component { id: segmented; SegmentedControl { model: ["One", "Two"] } }
    Component { id: tabs; Tabs { width: 300; model: ["One", "Two"] } }
    Component { id: tiles; TileGroup { width: 300; model: [{ text: "One", icon: "sun" }, { text: "Two", icon: "plug" }] } }
    Component { id: select; Select { model: ["One", "Two"] } }
    Component { id: colorField; ColorField { value: "#ff0000" } }
    Component { id: menuItem; MenuItem { width: 200; text: "Rename" } }
    Component { id: shortcutField; ShortcutField { keys: ["SUPER+A"] } }
    // ListItem is internal to qs.Ui, so it is made from its file.
    Component { id: listItem; Loader { width: 300; Component.onCompleted: setSource(UnitPaths.UI_DIR + "/layout/ListItem.qml", { text: "Item" }) } }
    Component { id: navigationRow; NavigationRow { width: 300; text: "Page" } }
    Component { id: contentRow; ContentRow { width: 300; text: "Row"; detail: "Detail"; clickable: true } }
    Component { id: automationRow; Automations.AutomationRow { width: 500; row: ({ id: "a", name: "Backup", enabled: true, summary: "Every day", pending: null, lastRun: null, nextRun: null }) } }
    Component { id: deviceRow; DeviceRow { width: 400; text: "Headset" } }
    Component { id: deviceList; DeviceList { width: 420; rows: [{ key: "AA", text: "Headset" }, { key: "BB", text: "Mouse" }] } }
    Component { id: messageRow; MessageRow { width: 400; sender: "Ada"; actions: [{ id: "open", label: "Open" }, { id: "copy", label: "Copy", iconName: "copy" }]; places: [{ iconName: "link", label: "Open source" }] } }
    Component { id: pillButton; Notifications.PillButton { look: root.look; text: "Mark all read" } }
    Component { id: pathChip; LocalSync.PathChip { maxWidth: 300; width: implicitWidth; height: implicitHeight; text: "/home/x/folder" } }
    Component { id: bare; T.AbstractButton { width: 60; height: 30; PointerCursor {} } }
    Component { id: listened; T.AbstractButton { property int doubles: 0; width: 60; height: 30; onDoubleClicked: doubles += 1; PointerCursor {} } }
    Component { id: mouseArea; MouseArea { property int clicks: 0; property int doubles: 0; width: 60; height: 30; onClicked: clicks += 1; onDoubleClicked: doubles += 1; PointerCursor {} } }
    Component { id: tapItem; Item { property int clicks: 0; width: 60; height: 30; TapHandler { onTapped: parent.clicks += 1 } PointerCursor {} } }

    // A passive handler hears the release before its button does.
    Component { id: late; PointHandler { onActiveChanged: { const act = root.pending; if (!active && act !== null) { root.pending = null; act(); } } } }

    Component { id: stateList; DeviceList { width: 420; rows: [{ key: "AA", text: "Headset", iconName: "headphones", iconState: "on", stateText: "Connected" }] } }

    UnitCase {
        name: "quickClicks"
        when: windowShown

        function init() { UnitTheme.reset(); }

        function buttons(node) {
            let out = node instanceof T.AbstractButton ? [node] : [];
            for (const child of node.children) out = out.concat(buttons(child));
            return out;
        }
        // TYPE with 64 properties of its own, each read by a binding.
        function wide(type, head) {
            const names = Array.from({ length: 64 }, (_, i) => "p" + i);
            return createTemporaryQmlObject("import QtQuick\nimport qs.Ui\n" + type + " { id: b; " + head + "\n"
                + names.map(name => "property int " + name + ": 0\n").join("")
                + "Item { property var read: [" + names.map(name => "b." + name).join(", ") + "] } }", root);
        }
        // How often ITEM clicks, is released and changes `checked` while ACTION runs.
        function during(item, action) {
            const seen = { clicked: 0, released: 0, checked: 0 };
            const clicked = () => { seen.clicked += 1; }, released = () => { seen.released += 1; }, checked = () => { seen.checked += 1; };
            item.clicked.connect(clicked);
            item.released.connect(released);
            item.checkedChanged.connect(checked);
            action();
            item.clicked.disconnect(clicked);
            item.released.disconnect(released);
            item.checkedChanged.disconnect(checked);
            return seen;
        }
        // Near the start, clear of a wide row's own controls at its end.
        function at(item) { return Math.min(item.width / 2, 50); }
        function twice(item) { mouseDoubleClickSequence(item, at(item), item.height / 2); }
        function once(item) { mouseClick(item, at(item), item.height / 2); }

        function test_two_quick_clicks_data() {
            const row = (tag, made, more) => Object.assign({ tag: tag, made: made, pick: 0, toggles: 0, opens: false }, more);
            return [
                row("BarItem", barItem), row("Button", button), row("IconButton", iconButton), row("TitleButton", titleButton),
                row("ToggleButton", toggleButton, { toggles: 2 }), row("checkable Button", checkableButton, { toggles: 2 }), row("RowAction", rowAction),
                row("Switch", switchControl, { toggles: 2 }), row("Checkbox", checkbox, { toggles: 2 }), row("Radio", radio, { toggles: 1 }),
                row("SegmentedControl", segmented, { pick: 1 }), row("Tabs", tabs, { pick: 1, toggles: 1 }), row("TileGroup", tiles, { pick: 1 }),
                // The first click opens a window that takes the second press.
                row("Select", select, { opens: true }), row("ColorField", colorField, { opens: true }),
                row("MenuItem", menuItem), row("ShortcutField", shortcutField), row("ListItem", listItem), row("NavigationRow", navigationRow),
                row("ContentRow", contentRow), row("AutomationRow", automationRow), row("DeviceRow", deviceRow), row("DeviceList", deviceList),
                row("MessageRow place", messageRow), row("MessageRow action", messageRow, { pick: 1 }), row("MessageRow icon", messageRow, { pick: 2 }),
                row("PillButton", pillButton), row("PathChip", pathChip),
                row("Button, 64 properties", null, { type: "Button", head: "text: \"Scan\"" }), row("BarItem, 64 properties", null, { type: "BarItem", head: "iconName: \"plug\"; label: \"Plugins\"" })
            ];
        }
        function test_two_quick_clicks(data) {
            const holder = data.made === null ? wide(data.type, data.head) : createTemporaryObject(data.made, root);
            verify(waitForPolish(root.Window.window));
            const item = buttons(holder)[data.pick];
            const seen = during(item, () => twice(item));
            compare(seen.released, data.opens ? 1 : 2, "the presses that reach the control");
            compare(seen.clicked, seen.released, "a click for each");
            compare(seen.checked, data.toggles, "a checkable control changes once for each click");
            if (!data.opens) compare(during(item, () => { twice(item); once(item); }).clicked, 3, "three quick clicks");
        }

        // Two quick presses on ITEM, with ACT run after the second one's
        // double-click event and before its release reaches ITEM.
        function twiceWith(item, act) {
            late.createObject(item, { parent: item });
            let presses = 0;
            const down = () => { if (item.pressed && ++presses === 2) root.pending = act; };
            item.pressedChanged.connect(down);
            twice(item);
            item.pressedChanged.disconnect(down);
            compare(root.pending, null, "it ran before the release");
        }
        function space(item) { item.forceActiveFocus(); keyClick(Qt.Key_Space); }
        function dragOff(item) { mouseMove(root, root.width - 1, root.height - 1, -1, Qt.LeftButton); }

        // One press gives at most one click, whatever ends it. `inside` runs
        // while the second press is down, `act` in place of the two.
        function test_one_press_one_click_data() {
            const hold = Application.styleHints.mousePressAndHoldInterval + 100;
            return [
                { tag: "dragged off", inside: item => dragOff(item), clicks: 1 },
                { tag: "disabled while quickly down", inside: item => { item.enabled = false; }, clicks: 1 },
                { tag: "disabled while down", act: item => { mousePress(item, 20, 15); item.enabled = false; mouseRelease(item, 20, 15); }, clicks: 0 },
                { tag: "held", inside: () => wait(hold), clicks: 2 },
                { tag: "disabled", act: item => { item.enabled = false; twice(item); }, clicks: 0 },
                { tag: "right button", act: item => mouseDoubleClickSequence(item, 20, 15, Qt.RightButton), clicks: 0 },
                { tag: "Space", act: item => space(item), clicks: 1 },
                { tag: "Return", act: item => { item.forceActiveFocus(); keyClick(Qt.Key_Return); }, clicks: 1 },
                { tag: "click()", act: item => item.click(), clicks: 1 }
            ];
        }
        function test_one_press_one_click(data) {
            const item = createTemporaryObject(button, root);
            compare(during(item, () => data.inside === undefined ? data.act(item) : twiceWith(item, () => data.inside(item))).clicked, data.clicks);
            item.enabled = true;
            compare(during(item, () => once(item)).clicked, 1, "the next click is one click");
        }

        // Qt clicks for a key's release by itself, whatever a quick second
        // press left behind.
        function test_space_after_an_unfinished_quick_press_data() {
            const out = [];
            for (const [name, made] of [["Button", button], ["Switch", switchControl]]) {
                for (const [how, end] of [["hidden", (item, on) => { item.visible = on; }], ["disabled", (item, on) => { item.enabled = on; }]])
                    out.push({ tag: name + " dragged off, then " + how, made: made, inside: item => { dragOff(item); end(item, false); end(item, true); }, clicks: 1 });
                out.push({ tag: name + " still down", made: made, inside: item => space(item), clicks: 2 });
            }
            return out;
        }
        function test_space_after_an_unfinished_quick_press(data) {
            const item = createTemporaryObject(data.made, root);
            compare(during(item, () => twiceWith(item, () => data.inside(item))).clicked, data.clicks, "a click for each press that ended on it");
            compare(during(item, () => space(item)).clicked, 1, "Space clicks once");
        }

        // The control's own click handler destroys it.
        function test_a_click_that_destroys_the_control_data() { return [{ tag: "the first", last: 1 }, { tag: "the second", last: 2 }]; }
        function test_a_click_that_destroys_the_control(data) {
            const item = createTemporaryObject(button, root);
            let clicks = 0, gone = false;
            item.Component.destruction.connect(() => { gone = true; });
            item.clicked.connect(() => { clicks += 1; if (clicks === data.last) { item.visible = false; item.destroy(); } });
            mouseDoubleClickSequence(root, item.width / 2, item.height / 2);
            tryVerify(() => gone);
            compare(clicks, data.last);
        }

        function test_a_listener_of_its_own_gets_both() {
            const item = createTemporaryObject(listened, root);
            compare(during(item, () => twice(item)).clicked, 2);
            compare(item.doubles, 1);
        }

        function test_other_items_keep_their_clicks_data() { return [{ tag: "MouseArea", made: mouseArea, clicks: 1, doubles: 1 }, { tag: "TapHandler", made: tapItem, clicks: 2, doubles: undefined }]; }
        function test_other_items_keep_their_clicks(data) {
            const item = createTemporaryObject(data.made, root);
            twice(item);
            compare(item.clicks, data.clicks);
            compare(item.doubles, data.doubles);
        }

        // Qt emits a second tap's doubleClicked in place of its click.
        function test_two_quick_finger_taps() {
            const item = createTemporaryObject(bare, root);
            const tap = () => {
                const finger = touchEvent(item);
                finger.press(1, item, 20, 15).commit();
                finger.release(1, item, 20, 15).commit();
            };
            compare(during(item, () => { tap(); tap(); }).clicked, 2);
        }

        // The controls with a tooltip of their own. The tooltip watches the
        // press on its control and leaves it to the control.
        function openTooltips(node) {
            let out = [];
            for (const child of node.children) out = out.concat(child instanceof Tooltip && child.opened ? [child] : [], openTooltips(child));
            return out;
        }
        function restOn(item, x) { mouseMove(item, x, item.height / 2); wait(4 * Theme.tooltip.delay); }
        function test_a_finger_tap_under_a_tooltip_data() {
            return [{ tag: "BarItem", made: barItem, pick: 0 }, { tag: "IconButton", made: iconButton, pick: 0 }, { tag: "DeviceList row with a state", made: stateList, pick: 0 }, { tag: "MessageRow icon", made: messageRow, pick: 2 }];
        }
        function test_a_finger_tap_under_a_tooltip(data) {
            compare(UnitTheme.override({ tooltip: { delay: 50 } }), "ok");
            const holder = createTemporaryObject(data.made, root);
            verify(waitForPolish(root.Window.window));
            const item = buttons(holder)[data.pick];
            const seen = during(item, () => {
                const finger = touchEvent(item);
                finger.press(1, item, at(item), item.height / 2).commit();
                finger.release(1, item, at(item), item.height / 2).commit();
            });
            compare(seen.clicked, 1);
            wait(4 * Theme.tooltip.delay);
            compare(openTooltips(holder).length, 0, "no tooltip stays after the tap");
        }

        // 12 px is past the drag threshold, where the watcher lets go.
        function test_a_press_that_slips_closes_the_tooltip_data() { return [{ tag: "3 px", slip: 3 }, { tag: "12 px", slip: 12 }]; }
        function test_a_press_that_slips_closes_the_tooltip(data) {
            compare(UnitTheme.override({ tooltip: { delay: 50 } }), "ok");
            const item = createTemporaryObject(barItem, root), y = item.height / 2, shown = () => openTooltips(item).length;
            mouseMove(root, root.width - 1, root.height - 1);
            restOn(item, 8);
            compare(shown(), 1, "it opens on a rest");
            const seen = during(item, () => {
                mousePress(item, 8, y);
                mouseMove(item, 8 + data.slip, y, -1, Qt.LeftButton);
                compare(shown(), 0, "the press closes it");
                mouseRelease(item, 8 + data.slip, y);
            });
            compare(seen.clicked, 1);
            restOn(item, 10);
            compare(shown(), 0, "it stays closed while the pointer is on the item");
            mouseMove(root, root.width - 1, root.height - 1);
            restOn(item, 8);
            compare(shown(), 1, "it opens on the next rest");
            mouseMove(root, root.width - 1, root.height - 1);
        }
    }
}
