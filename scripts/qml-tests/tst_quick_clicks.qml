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

// A Qt button clicks for each quick tap or held press, and a canceled
// press never clicks (PointerCursor). Qt drops the second click of a
// button whose signal 64 places from doubleClicked has a listener, so the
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
    Component { id: cursorless; T.AbstractButton { width: 60; height: 30 } }
    Component { id: bare; T.AbstractButton { width: 60; height: 30; PointerCursor {} } }
    Component { id: listened; T.AbstractButton { property int doubles: 0; width: 60; height: 30; onDoubleClicked: doubles += 1; PointerCursor {} } }
    Component { id: mouseArea; MouseArea { property int clicks: 0; property int doubles: 0; width: 60; height: 30; onClicked: clicks += 1; onDoubleClicked: doubles += 1; PointerCursor {} } }
    Component { id: tapItem; Item { property int clicks: 0; width: 60; height: 30; TapHandler { onTapped: parent.clicks += 1 } PointerCursor {} } }
    Component {
        id: scrollingList
        Flickable {
            width: 300; height: 160; contentHeight: 500
            acceptedButtons: Qt.NoButton
            DeviceList { y: 90; width: 300; rows: [{ key: "AA", text: "Headset" }] }
        }
    }
    Component {
        id: draggableIcon
        BarWidget {
            property int drags: 0
            width: icon.width; height: icon.height
            frame: ({ dragStart: () => { drags += 1; }, dragMove: () => {}, dragEnd: () => "" })
            BarItem { id: icon; iconName: "plug"; label: "Plugins" }
        }
    }
    component Stepper: T.AbstractButton {
        width: 60; height: 30
        autoRepeat: true; autoRepeatDelay: 50; autoRepeatInterval: 50
    }
    Component { id: qtStepper; Stepper {} }
    Component { id: pointerStepper; Stepper { PointerCursor {} } }
    Component { id: listenForHold; Connections { property int holds: 0; function onPressAndHold() { holds += 1; } } }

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
        // The signals ITEM sends during ACTION and after Qt finishes its release.
        function during(item, action) {
            const seen = { clicked: 0, released: 0, checked: 0, toggled: 0, checkedAtClick: 0 };
            const clicked = () => { seen.clicked += 1; seen.checkedAtClick = seen.checked; };
            const released = () => { seen.released += 1; }, checked = () => { seen.checked += 1; }, toggled = () => { seen.toggled += 1; };
            item.clicked.connect(clicked);
            item.released.connect(released);
            item.checkedChanged.connect(checked);
            item.toggled.connect(toggled);
            action(seen);
            wait(0);
            item.clicked.disconnect(clicked);
            item.released.disconnect(released);
            item.checkedChanged.disconnect(checked);
            item.toggled.disconnect(toggled);
            return seen;
        }
        // Near the start, clear of a wide row's own controls at its end.
        function at(item) { return Math.min(item.width / 2, 50); }
        function twice(item) { mouseDoubleClickSequence(item, at(item), item.height / 2); }
        function once(item) { mouseClick(item, at(item), item.height / 2); }
        function tap(item) {
            const finger = touchEvent(item);
            finger.press(1, item, at(item), item.height / 2).commit();
            finger.release(1, item, at(item), item.height / 2).commit();
        }
        function hold() { wait(Application.styleHints.mousePressAndHoldInterval + 100); }

        // Load the actual source without a sibling file for Qt to find by
        // name. The shell's URL resolver need not expose an implicit import.
        function test_cursor_without_an_implicit_directory_import() {
            failOnWarning(/PointerCursor is not defined/);
            const item = createTemporaryObject(cursorless, root);
            const source = new XMLHttpRequest();
            source.open("GET", UnitPaths.UI_DIR + "/foundation/PointerCursor.qml", false);
            source.send();
            verify(Qt.createQmlObject(source.responseText, item, "PointerCursor.qml") !== null);
            compare(during(item, () => twice(item)).clicked, 2);
        }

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
            return [
                { tag: "dragged off", inside: item => dragOff(item), clicks: 1 },
                { tag: "disabled while quickly down", inside: item => { item.enabled = false; }, clicks: 1 },
                { tag: "disabled while down", act: item => { mousePress(item, 20, 15); item.enabled = false; mouseRelease(item, 20, 15); }, clicks: 0 },
                { tag: "held", inside: hold, clicks: 2 },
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

        function test_a_quick_second_switch_drag_keeps_qts_state() {
            const item = createTemporaryObject(switchControl, root);
            const y = item.height / 2;
            const seen = during(item, () => twiceWith(item, () => {
                mouseMove(item, item.indicator.x + 1, y, -1, Qt.LeftButton);
                verify(item.position < 0.5, "the drag reaches the off side");
                mouseMove(item, item.indicator.x + item.indicator.width - 1, y, -1, Qt.LeftButton);
                verify(item.position > 0.5, "the drag returns to the on side");
            }));
            compare(seen.clicked, 2);
            compare(seen.checked, 1, "only the first press changes the state");
            verify(item.checked);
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
            compare(during(item, () => once(item)).clicked, 1, "a fresh pointer press clicks once");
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

        function test_a_first_click_that_disables_the_control() {
            const item = createTemporaryObject(button, root);
            item.clicked.connect(() => { item.enabled = false; });
            compare(during(item, () => twice(item)).clicked, 1);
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

        function test_two_quick_finger_taps_data() {
            return [{ tag: "bare button", made: bare, changes: 0 },
                { tag: "DeviceList row", made: deviceList, changes: 0 },
                { tag: "Switch", made: switchControl, changes: 2 }];
        }
        function test_two_quick_finger_taps(data) {
            const holder = createTemporaryObject(data.made, root);
            verify(waitForPolish(root.Window.window));
            const item = buttons(holder)[0];
            const seen = during(item, () => { tap(item); tap(item); });
            compare(seen.clicked, 2);
            compare(seen.checked, data.changes);
        }

        function test_held_press_data() {
            return [
                { tag: "DeviceList row", made: deviceList }, { tag: "ContentRow", made: contentRow },
                { tag: "Switch", made: switchControl, listen: true, changes: 1 },
                { tag: "Checkbox", made: checkbox, listen: true, changes: 1 },
                { tag: "Button", made: button, listen: true }, { tag: "MenuItem", made: menuItem, listen: true },
                { tag: "BarItem", made: barItem, listen: true }
            ];
        }
        function test_held_press(data) {
            const holder = createTemporaryObject(data.made, root);
            verify(waitForPolish(root.Window.window));
            const item = buttons(holder)[0];
            const changes = data.changes || 0;
            // One listener alone makes Qt suppress the release click, even on
            // controls without another signal in the same bit of the mask.
            const listener = data.listen ? createTemporaryObject(listenForHold, item, { target: item }) : null;
            const seen = during(item, signals => {
                mousePress(item, at(item), item.height / 2);
                hold();
                if (listener !== null) compare(listener.holds, 1);
                compare(signals.clicked, 0);
                compare(item.checked, false);
                mouseRelease(item, at(item), item.height / 2);
            });
            compare(seen.clicked, 1);
            compare(seen.checked, changes);
            compare(seen.toggled, changes);
            compare(seen.checkedAtClick, changes, "the state changes before the click");
            const invoked = during(item, () => item.click());
            compare(invoked.clicked, 1, "a later programmatic click also works");
            compare(invoked.checkedAtClick, changes);
        }

        function test_a_held_switch_drag_keeps_its_final_side_data() {
            return [
                { tag: "returns to off", start: "left", moves: ["right", "left"], checked: false },
                { tag: "returns to on", start: "right", moves: ["left", "right"], checked: true, initial: true },
                { tag: "stays off partway", start: "right", moves: ["quarter"], checked: false },
                { tag: "crosses to on", start: "left", moves: ["right"], checked: true },
                { tag: "release alone is a click", start: "left", moves: [], end: "right", checked: true },
                { tag: "clamps at off, mouse", start: "right", moves: ["pastLeft"], checked: false },
                { tag: "clamps at off, finger", start: "right", moves: ["pastLeft"], checked: false, touch: true }
            ];
        }
        function test_a_held_switch_drag_keeps_its_final_side(data) {
            const item = createTemporaryObject(switchControl, root, { x: 50, y: 30, checked: !!data.initial });
            verify(waitForPolish(root.Window.window));
            const y = Math.round(item.height / 2), left = Math.round(item.indicator.x);
            const width = Math.round(item.indicator.width);
            const at = { left: left + 1, quarter: left + Math.round(width / 4), right: left + width - 1, pastLeft: left - 1 };
            const seen = during(item, () => {
                const finger = data.touch ? touchEvent(item) : null;
                if (finger === null) mousePress(item, at[data.start], y);
                else finger.press(1, item, at[data.start], y).commit();
                verify(item.pressed);
                hold();
                for (const place of data.moves) {
                    if (finger === null) mouseMove(item, at[place], y, -1, Qt.LeftButton);
                    else {
                        finger.move(1, item, at[place], y).commit();
                        verify(renderedFrame(item));
                    }
                    if (place === "pastLeft") compare(item.position, 0, "the track is clamped at its off endpoint");
                    else compare(item.position > 0.5, place === "right", "the drag reaches the requested side");
                }
                const end = at[data.end || data.moves[data.moves.length - 1]];
                if (finger === null) mouseRelease(item, end, y);
                else finger.release(1, item, end, y).commit();
            });
            compare(seen.clicked, 1);
            compare(item.checked, data.checked);
            compare(item.position, data.checked ? 1 : 0, "the knob settles at its endpoint");
            const changes = data.checked === !!data.initial ? 0 : 1;
            compare(seen.checkedAtClick, changes);
            compare(seen.checked, changes);
            compare(seen.toggled, changes);
        }

        function test_a_hold_that_moves_off_does_not_click() {
            const item = createTemporaryObject(button, root);
            const seen = during(item, () => {
                mousePress(item, at(item), item.height / 2);
                hold();
                dragOff(item);
                mouseRelease(root, root.width - 1, root.height - 1);
            });
            compare(seen.clicked, 0);
            compare(during(item, () => once(item)).clicked, 1);
        }

        function test_a_scroll_that_takes_the_finger_does_not_click() {
            const list = createTemporaryObject(scrollingList, root);
            verify(waitForPolish(root.Window.window));
            const item = buttons(list)[0];
            const seen = during(item, () => {
                const finger = touchEvent(list);
                const start = Math.round(item.mapToItem(list, 20, item.height / 2).y);
                finger.press(1, list, 20, start).commit();
                verify(item.pressed);
                hold();
                // Qt compresses touch updates until a frame.
                for (const y of [start - 25, start - 50, start - 75]) {
                    finger.move(1, list, 20, y).commit();
                    verify(renderedFrame(list));
                }
                verify(list.dragging);
                verify(!item.pressed);
                finger.release(1, list, 20, start - 75).commit();
            });
            compare(seen.clicked, 0);
        }

        function test_a_bar_drag_does_not_click() {
            const widget = createTemporaryObject(draggableIcon, root);
            const item = buttons(widget)[0];
            const seen = during(item, () => {
                mousePress(item, at(item), item.height / 2);
                hold();
                dragOff(item);
                compare(widget.drags, 1);
                mouseRelease(root, root.width - 1, root.height - 1);
            });
            compare(seen.clicked, 0);
        }

        function test_a_repeating_stepper_keeps_qt_release_count_data() {
            return [{ tag: "Qt", made: qtStepper }, { tag: "with PointerCursor", made: pointerStepper }];
        }
        function test_a_repeating_stepper_keeps_qt_release_count(data) {
            const item = createTemporaryObject(data.made, root);
            let clicks = 0, repeats = 0;
            item.clicked.connect(() => { clicks += 1; if (item.pressed) repeats += 1; });
            mousePress(item, 20, 15);
            tryVerify(() => repeats >= 3);
            mouseRelease(item, 20, 15);
            wait(0);
            compare(clicks, repeats + 1, "Qt gives one click at release after the repeat ticks");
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
            const seen = during(item, () => tap(item));
            compare(seen.clicked, 1);
            wait(4 * Theme.tooltip.delay);
            compare(openTooltips(holder).length, 0, "no tooltip stays after the tap");
        }

        function test_a_press_closes_a_keyboard_tooltip_data() {
            return [
                { tag: "mouse", press: item => mousePress(item), release: item => mouseRelease(item) },
                { tag: "finger", press: tap },
                { tag: "Space", press: () => keyPress(Qt.Key_Space), release: () => keyRelease(Qt.Key_Space) }
            ];
        }
        function test_a_press_closes_a_keyboard_tooltip(data) {
            compare(UnitTheme.override({ tooltip: { delay: 50 } }), "ok");
            const item = createTemporaryObject(barItem, root);
            const shown = () => openTooltips(item).length;
            mouseMove(root, root.width - 1, root.height - 1);
            root.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(item.activeFocus, true);
            verify(item.visualFocus);
            tryVerify(() => shown() === 1);
            data.press(item);
            const openedOnPress = shown();
            if (data.release !== undefined) data.release(item);
            compare(openedOnPress, 0, "the press closes the tooltip");
            wait(4 * Theme.tooltip.delay);
            compare(shown(), 0, "it stays closed after release");
            mouseMove(root, root.width - 1, root.height - 1);
            root.forceActiveFocus();
            keyClick(Qt.Key_Tab);
            compare(item.activeFocus, true);
            tryVerify(() => shown() === 1);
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
