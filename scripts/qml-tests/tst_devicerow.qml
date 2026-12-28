import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// DeviceRow: a row with a state line is the two-line height, one without
// the one-line height; the actions, the overflow button and the battery
// end the row in that order, so the batteries of a list share one column;
// the battery reads the percentage and an icon in the ink its thresholds
// name, and a level badge the caller's text and tone;
// the row takes focus and draws its ring for keyboard focus; Enter, Return
// and Space emit `clicked`; Shift+F10 and the Menu key open the overflow
// menu, the overflow button and a right click anywhere on the row do too,
// none of them emitting `clicked`, and a row without entries hides the
// button and passes the keys on; the pointer on a row's button hovers it
// and opens the button's tooltip, not the row's; a menu that only repeats the row draws no
// button and opens under the row; an icon state draws the ground in its
// tone under the icon in the ground's ink, with the state's words in the
// accessible name and the tooltip; under a ListCursor the cursor draws the
// highlight; `secondaryTone` danger draws the state line in the danger
// colour, and none in the hint's. A row with entries shows its overflow
// button and builds its menu's window on the first open alone, then keeps
// it.
Item {
    id: root
    width: 480
    height: 400

    property int passed: 0

    Button { id: before; text: "Scan" }
    Item {
        id: list
        y: 40
        width: 420
        height: column.height
        // The keys a row passes on; QtTest presses Shift on its own first.
        Keys.onPressed: event => { if (event.key !== Qt.Key_Shift) root.passed += 1; event.accepted = true; }

        ListCursor { id: cursor }
        Column {
            id: column
            width: parent.width
            DeviceRow {
                id: headset
                width: parent.width
                cursor: cursor
                text: "Headset"
                secondary: "Connected"
                iconName: "headphones"
                battery: 0.5
                actions: [ Button { id: disconnect; text: "Disconnect"; size: "sm" } ]
                menuEntries: [
                    MenuItem { text: "Rename" },
                    MenuItem { text: "Forget" }
                ]
            }
            DeviceRow {
                id: mouse
                width: parent.width
                cursor: cursor
                text: "Mouse"
                iconName: "mouse"
                badge: "Strong"
                badgeTone: "success"
                badgeIcon: "wifi"
            }
        }
    }
    SignalSpy { id: activations; target: headset; signalName: "clicked" }
    // A row the case makes, so no earlier case opened its menu.
    Component {
        id: rowWithMenu
        DeviceRow {
            y: 200
            width: 420
            text: "Speaker"
            iconName: "speaker"
            menuEntries: [ MenuItem { text: "Rename" } ]
        }
    }
    // A row whose one entry names its own click, so it draws no button.
    Component {
        id: repeatingRow
        DeviceRow {
            y: 200
            width: 420
            text: "Speaker"
            iconName: "speaker"
            drawnEntries: 1
            menuEntries: [ MenuItem { text: "Connect" } ]
        }
    }
    Component { id: spyComponent; SignalSpy {} }

    UnitCase {
        name: "devicerow"
        when: windowShown

        // The row's accessories: its badge, its actions, its overflow button
        // and its battery.
        function trailing(row) { return row.contentItem.children[2].children[0].children; }
        function badgeOf(row) { return trailing(row)[0]; }
        function lineOf(row) { return displayedTextItems(row.contentItem).find(child => child.role === "itemHint"); }

        function test_a_danger_state_line_draws_in_the_danger_colour() {
            compare(lineOf(headset).text, "Connected");
            compare(String(lineOf(headset).color), String(Qt.color(Theme.text.itemHint.color)));
            headset.secondaryTone = "danger";
            compare(String(lineOf(headset).color), String(Qt.color(Theme.color.danger)));
            verify(String(Qt.color(Theme.color.danger)) !== String(Qt.color(Theme.text.itemHint.color)));
            headset.secondaryTone = "";
            compare(String(lineOf(headset).color), String(Qt.color(Theme.text.itemHint.color)));
        }
        function batteryOf(row) { return trailing(row)[3]; }
        // The menu hangs from the overflow button, or from the row while the
        // button is hidden and the row draws no action.
        function menuOf(row) { return Array.from(trailing(row)[2].children).concat(Array.from(row.children)).find(child => child.triggerCurrent !== undefined); }

        function init() {
            UnitTheme.reset();
            activations.clear();
            root.passed = 0;
            headset.battery = 0.5;
            headset.highlighted = false;
            headset.focus = false;
            mouse.focus = false;
            const menu = menuOf(headset);
            if (menu.opened) menu.close();
        }

        function test_a_row_builds_its_menu_window_on_the_first_open() {
            const made = createTemporaryObject(rowWithMenu, root);
            const menu = menuOf(made);
            verify(trailing(made)[2].visible, "the overflow button shows for the row's entries");
            compare(menu.items().map(item => item.text), ["Rename"]);
            compare(menu.surface, null, "the row holds no menu window before its first open");
            made.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Menu);
            verify(menu.surface !== null, "the first open builds the window");
            tryCompare(menu, "opened", true);
            menu.close();
            tryCompare(menu, "opened", false);
            const built = menu.surface;
            verify(made.openMenu("key"));
            compare(menu.surface, built, "a later open keeps the window");
            menu.close();
        }

        function test_rows_keep_the_list_rhythm() {
            compare(headset.height, Theme.listItem.twoLineHeight);
            compare(mouse.height, Theme.listItem.height);
        }

        function test_the_actions_overflow_and_battery_end_the_row() {
            const actions = trailing(headset)[1], more = trailing(headset)[2], battery = batteryOf(headset);
            verify(battery.visible && more.visible, "the battery or the overflow button is hidden");
            verify(actions.x < more.x && more.x < battery.x, "the trailing items are out of order");
            compare(disconnect.parent, actions);
            const end = battery.mapToItem(headset, battery.width, 0).x;
            compare(end, headset.width - headset.rightPadding);
            compare(more.label, "More actions");
            for (const item of [battery, actions, more])
                fuzzyCompare(item.mapToItem(headset, 0, item.height / 2).y, headset.height / 2, 1);
        }

        function test_battery_reads_its_icon_and_ink_from_the_thresholds() {
            const battery = batteryOf(headset);
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(headset, "lit", false);
            const reads = () => {
                const label = displayedTextItems(battery)[0];
                const icon = battery.children.find(child => child instanceof Icon);
                compare(String(icon.color), String(label.color), "the icon draws in the figure's ink");
                return [label.text, icon.name, String(icon.color)];
            };
            const ink = value => String(Qt.color(value));
            compare(reads(), ["50%", "battery-medium", ink(Theme.color.textMuted)]);
            headset.battery = Theme.deviceRow.battery.warning;
            compare(reads(), ["20%", "battery-low", ink(Theme.badge.tone.warning.foreground)]);
            headset.battery = Theme.deviceRow.battery.danger;
            compare(reads(), ["10%", "battery-warning", ink(Theme.badge.tone.danger.foreground)]);
            headset.battery = 1.4;
            compare(reads(), ["100%", "battery-full", ink(Theme.color.textMuted)]);
            headset.battery = NaN;
            verify(!battery.visible, "a battery that is not a number draws one");
            compare(UnitTheme.override({ deviceRow: { battery: { warning: 0.6 } } }), "ok");
            headset.battery = 0.5;
            compare(reads()[1], "battery-low");
        }

        // The ground stands under the icon and widens its room, so the name
        // clears it; the icon takes the ground's ink.
        function test_an_icon_state_draws_its_ground_and_says_itself_in_words() {
            const icon = mouse.contentItem.children[0], lines = mouse.contentItem.children[1];
            const ground = icon.children.find(child => child.z < 0);
            const tip = () => mouse.children.map(child => child.item).find(item => item && item.objectName === "stateTip") || null;
            const plainStart = lines.x;
            verify(!ground.visible, "a row with no icon state draws a ground");
            compare(mouse.Accessible.name, "Mouse");
            compare(tip(), null);
            for (const state of [["on", "Connected"], ["off", "Not connected"]]) {
                mouse.iconState = state[0];
                mouse.stateText = state[1];
                const tone = Theme.listItem.iconGround[state[0]];
                compare(ground.visible, true);
                compare(String(ground.color), String(Qt.color(tone.background)), state[0]);
                compare(String(icon.color), String(Qt.color(tone.foreground)), state[0]);
                compare(mouse.Accessible.name, "Mouse, " + state[1]);
                compare(tip().text, state[1]);
                const left = ground.mapToItem(mouse, 0, 0);
                compare(left.x, mouse.leftPadding, "the ground starts on the row's padding");
                compare(lines.mapToItem(mouse, 0, 0).x - left.x - ground.width, Theme.listItem.iconGap, "the name clears the ground");
                compare(mouse.height, Theme.listItem.iconGround.size + 2 * Theme.listItem.paddingY, "the row clears its ground by its padding");
            }
            verify(String(Qt.color(Theme.listItem.iconGround.on.background)) !== String(Qt.color(Theme.listItem.iconGround.off.background)));
            mouse.iconState = "";
            mouse.stateText = "";
            compare(lines.x, plainStart, "the plain row takes its first place again");
        }

        function test_a_level_badge_reads_the_callers_text_and_tone() {
            const badge = badgeOf(mouse);
            verify(badge.visible, "the level badge is hidden");
            compare(badge.text, "Strong");
            compare(badge.tone, "success");
            compare(badge.iconName, "wifi");
            verify(!trailing(mouse)[2].visible, "a row without entries draws its overflow button");
        }

        function test_keyboard_focus_draws_the_ring() {
            const ring = headset.background.children[0];
            verify(!ring.visible, "the ring draws without focus");
            before.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            compare(headset.activeFocus, true, "Tab passes the row by");
            tryCompare(headset, "visualFocus", true);
            compare(ring.visible, true);
            headset.focus = false;
            tryCompare(ring, "visible", false);
        }

        function test_enter_return_and_space_activate() {
            headset.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(activations.count, 1);
            keyClick(Qt.Key_Enter);
            compare(activations.count, 2);
            keyClick(Qt.Key_Space);
            compare(activations.count, 3);
            keyClick(Qt.Key_Down);
            compare(root.passed, 1, "an arrow does not reach the list");
            compare(activations.count, 3);
        }

        // A popup window shown before may still hold the window focus;
        // the keys go to the test window.
        function focusRow(row) {
            root.Window.window.requestActivate();
            row.forceActiveFocus(Qt.TabFocusReason);
            tryCompare(row, "activeFocus", true);
        }

        function test_the_menu_keys_open_the_overflow_menu() {
            const menu = menuOf(headset);
            const keys = [[Qt.Key_F10, Qt.ShiftModifier], [Qt.Key_Menu, Qt.NoModifier]];
            for (const key of keys) {
                focusRow(headset);
                keyClick(key[0], key[1]);
                compare(menu.opened, true, "key " + key[0] + " leaves the menu closed");
                compare(menu.items().map(item => item.text), ["Rename", "Forget"]);
                menu.close();
            }
            compare(root.passed, 0);
            focusRow(mouse);
            keyClick(Qt.Key_Menu);
            compare(root.passed, 1, "a row without entries keeps the menu key");
        }

        function test_the_overflow_button_opens_the_menu() {
            const menu = menuOf(headset);
            mouseClick(trailing(headset)[2]);
            compare(menu.opened, true);
            compare(activations.count, 0, "the overflow button activates the row");
            menu.close();
        }

        // A popup takes the window focus on a later turn of the event loop,
        // so one closed before it draws would leave the test window without
        // the keys for every later case.
        function closeMenu(menu) {
            verify(renderedFrame(menu.surface.scope));
            menu.close();
            tryCompare(menu, "opened", false);
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
        }

        function test_a_right_click_opens_the_menu_and_never_clicks_data() {
            return [{ tag: "on the name", target: headset }, { tag: "on the row's button", target: disconnect }];
        }
        function test_a_right_click_opens_the_menu_and_never_clicks(data) {
            const menu = menuOf(headset), target = data.target;
            const pressed = createTemporaryObject(spyComponent, root, { target: disconnect, signalName: "clicked" });
            mouseClick(target, 20, target.height / 2, Qt.RightButton);
            compare(menu.opened, true);
            compare(menu.currentIndex, -1, "a pointer opening highlights no entry");
            compare(activations.count, 0, "a right click activates the row");
            compare(pressed.count, 0, "a right click presses the row's button");
            closeMenu(menu);
            mouseClick(headset, 20, headset.height / 2);
            compare(activations.count, 1, "a left click still activates the row");
            mouseClick(mouse, 20, mouse.height / 2, Qt.RightButton);
            compare(menuOf(mouse).opened, false, "a row without entries opens a menu");
        }

        // The pointer jumps onto the button, so the row and the button are
        // entered at once.
        function test_a_rows_button_takes_the_hover_and_opens_its_tooltip_data() {
            return [{ tag: "a plain row", stateText: "" }, { tag: "a row with a state tooltip", stateText: "Connected" }];
        }
        function test_a_rows_button_takes_the_hover_and_opens_its_tooltip(data) {
            compare(UnitTheme.override({ tooltip: { delay: 200 } }), "ok");
            mouseMove(root, root.width - 1, root.height - 1);
            const made = createTemporaryObject(rowWithMenu, root, { stateText: data.stateText });
            const more = trailing(made)[2];
            const tip = more.children.find(child => child instanceof Tooltip);
            verify(renderedFrame(made));
            mouseMove(more, more.width / 2, more.height / 2);
            tryCompare(more, "hovered", true);
            compare(made.hovered, true, "the row loses its hover to its button");
            tryCompare(tip, "opened", true);
            // The row's own tooltip would open in the same turn or the next.
            wait(Theme.tooltip.delay);
            compare(tip.opened, true, "the row's tooltip takes the button's place");
            mouseMove(root, root.width - 1, root.height - 1);
            tryCompare(tip, "opened", false);
        }

        function test_a_menu_that_repeats_the_row_draws_no_button() {
            const made = createTemporaryObject(repeatingRow, root);
            const menu = menuOf(made);
            verify(!trailing(made)[2].visible, "the row draws a button for its own click");
            compare(menu.anchorItem, made, "the menu hangs from the row");
            focusRow(made);
            keyClick(Qt.Key_F10, Qt.ShiftModifier);
            compare(menu.opened, true);
            closeMenu(menu);
            mouseClick(made, 20, made.height / 2, Qt.RightButton);
            compare(menu.opened, true);
            closeMenu(menu);
        }

        function test_the_cursor_draws_the_highlight() {
            headset.highlighted = true;
            tryCompare(cursor, "target", headset);
            compare(String(headset.background.color), String(Qt.color("transparent")));
        }
    }
}
