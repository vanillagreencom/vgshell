import QtQuick
import QtQuick.Window
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// SidePanel: opening hands the focus to `initialFocus`, or to the first
// focusable item without one; Tab on the last item wraps to the first and
// Backtab on the first to the last, so the focus never reaches a covered
// button or a covered scroll area, which would scroll to reveal it; a
// LinkText as the last item keeps its arrows and Tab still wraps from it;
// Escape and a press on the scrim beside the panel each emit `dismissed`
// once, and a press on the panel's blank room emits nothing and reaches
// nothing under it; a press while it closes reaches what it covered, on
// the scrim and on the panel's room; closing gives the focus back to the
// opener with its reason, unless the caller moved the focus out first,
// and with no opener left to take it (destroyed or hidden while the panel
// was open, or none focused when it opened) the focus still leaves the
// panel; a Dialog declared after the panel takes and keeps the focus and
// its Escape leaves the panel open; at motion scale 0 it opens and closes
// at once; and with window glass on, its ground is solid, never drawn.
//
// Without the panel's wrap, Qt's own Tab order leaves the panel's last
// item for the window's first, `opener`, and Backtab leaves its first item
// for the covered scroll area's button. The panel is 600 px wide in an
// 800 px window, so the scrim shows beside it from x 600.
Item {
    id: root
    width: 800
    height: 600
    // An Item property reads null once its item is destroyed.
    property Item doomedOpener: null

    Component { id: openerButton; Button { text: "Short-lived opener" } }
    Button { id: opener; x: 650; y: 20; text: "Open panel" }
    Button { id: covered; x: 20; y: 300; text: "Covered" }
    ScrollArea {
        id: coveredScroll
        x: 20
        y: 400
        width: 200
        height: 100
        Column {
            Rectangle { width: 200; height: 300; color: "gray" }
            Button { id: deep; text: "Deep" }
        }
    }
    SidePanel {
        id: panel
        Accessible.name: "Test panel"
        Column {
            x: Theme.space.lg
            y: Theme.space.lg
            spacing: Theme.stack.inline
            Button { id: first; text: "First" }
            TextField { id: field; width: 200 }
            Button { id: last; text: "Last" }
            LinkText {
                id: links
                visible: false
                width: 400
                text: "Read the guide or the notes"
                link: ["the guide", "the notes"]
            }
        }
    }
    Item {
        id: dialogHost
        anchors.fill: parent
        visible: false
        Dialog {
            id: dialog
            anchors.centerIn: parent
            title: "Remove this row?"
            actions: [{ label: "Cancel", role: "cancel" }, { label: "Remove", role: "accept" }]
        }
    }
    // Glass in this window with nothing under it: a surface that is not
    // solid only draws here, so the panel's solid ground is its own choice.
    GlassSurface { id: probe; x: 700; y: 500; width: 40; height: 40; surface: "windows" }

    SignalSpy { id: dismissals; target: panel; signalName: "dismissed" }
    SignalSpy { id: coveredClicks; target: covered; signalName: "clicked" }
    SignalSpy { id: openerClicks; target: opener; signalName: "clicked" }
    SignalSpy { id: dialogRejects; target: dialog; signalName: "rejected" }

    TestCase {
        name: "sidepanel"
        when: windowShown

        function init() {
            UnitTheme.reset();
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            Theme.appearanceInput = "";
            panel.open = false;
            panel.initialFocus = null;
            links.visible = false;
            opener.visible = true;
            dialogHost.visible = false;
            coveredScroll.contentY = 0;
            for (const spy of [dismissals, coveredClicks, openerClicks, dialogRejects]) spy.clear();
            opener.forceActiveFocus(Qt.TabFocusReason);
            mouseMove(root, root.width - 1, root.height - 1);
        }

        function cleanup() {
            panel.open = false;
            UnitTheme.reset();
            Theme.appearanceInput = "";
        }

        function focused() { return root.Window.activeFocusItem; }
        function ground() {
            const walk = item => {
                if (item.glassSurface === true) return item;
                for (const child of item.children) {
                    const found = walk(child);
                    if (found !== null) return found;
                }
                return null;
            };
            return walk(panel);
        }

        function test_opening_focuses_the_initial_item_or_the_first_data() {
            return [
                { tag: "initial item", initial: field, expected: field },
                { tag: "first focusable item", initial: null, expected: first }
            ];
        }
        function test_opening_focuses_the_initial_item_or_the_first(data) {
            panel.initialFocus = data.initial;
            panel.open = true;
            compare(focused(), data.expected);
            compare(data.expected.focusReason, Qt.OtherFocusReason, "an open draws no ring");
        }

        function test_tab_wraps_at_the_ends_and_never_reaches_covered_items() {
            panel.open = true;
            last.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            compare(focused(), first, "Tab on the last item goes to the first");
            compare(first.focusReason, Qt.TabFocusReason);
            keyClick(Qt.Key_Backtab);
            compare(focused(), last, "Backtab on the first item goes to the last");
            keyClick(Qt.Key_Tab);
            compare(focused(), first);
            keyClick(Qt.Key_Tab, Qt.ShiftModifier);
            compare(focused(), last, "Shift+Tab reported as Tab with Shift wraps back too");
            first.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            compare(focused(), field, "Tab between the ends keeps Qt's order");
            for (const item of [opener, covered, deep]) verify(!item.activeFocus, item.text + " took the focus");
            compare(coveredScroll.contentY, 0, "the covered scroll area never revealed a focused item");
        }

        function test_a_link_text_last_keeps_its_arrows_and_tab_wraps() {
            links.visible = true;
            panel.open = true;
            links.forceActiveFocus(Qt.TabFocusReason);
            compare(links.currentLink, 0);
            keyClick(Qt.Key_Right);
            compare(links.currentLink, 1, "an arrow selects the other link");
            compare(focused(), links);
            keyClick(Qt.Key_Tab);
            compare(focused(), first, "Tab wraps from the link text");
            keyClick(Qt.Key_Backtab);
            compare(focused(), links, "Backtab wraps to the link text");
        }

        function test_escape_and_the_scrim_dismiss_once_and_the_blank_room_takes_the_press() {
            panel.open = true;
            keyClick(Qt.Key_Escape);
            compare(dismissals.count, 1, "Escape");
            mouseClick(root, 700, 300);
            compare(dismissals.count, 2, "a press on the scrim beside the panel");
            mouseClick(root, covered.x + covered.width / 2, covered.y + covered.height / 2);
            compare(dismissals.count, 2, "a press on the blank room dismisses nothing");
            compare(coveredClicks.count, 0, "a press on the blank room reaches nothing under it");
            compare(panel.open, true, "the caller closes the panel");
        }

        function test_closing_gives_the_focus_back_with_its_reason_data() {
            return [
                { tag: "Tab", reason: Qt.TabFocusReason },
                { tag: "mouse", reason: Qt.MouseFocusReason }
            ];
        }
        function test_closing_gives_the_focus_back_with_its_reason(data) {
            // init leaves the opener focused, and forcing the focus onto the
            // item that holds it keeps its old reason (Qt 6.12
            // qquickitem.cpp, QQuickItem::setFocus returns early), so the
            // opener takes the focus afresh.
            covered.forceActiveFocus(Qt.OtherFocusReason);
            opener.forceActiveFocus(data.reason);
            compare(opener.focusReason, data.reason, "the opener holds the focus for this reason");
            panel.open = true;
            compare(focused(), first);
            panel.open = false;
            compare(focused(), opener);
            compare(opener.focusReason, data.reason);
        }

        // At the longest motion, a press on the scrim strip and one on the
        // panel's room, each while the panel still draws its close, reach
        // the button under them and dismiss nothing.
        function test_a_press_while_it_closes_reaches_what_it_covered() {
            compare(UnitTheme.override({ motion: { scale: 4 } }), "ok");
            panel.open = true;
            tryCompare(panel, "progress", 1, 4000);
            panel.open = false;
            mouseClick(opener);
            mouseClick(covered);
            verify(panel.visible && panel.progress > 0, "both presses landed during the close: " + panel.progress);
            compare([openerClicks.count, coveredClicks.count, dismissals.count], [1, 1, 0]);
            tryCompare(panel, "visible", false, 4000);
        }

        function test_a_caller_that_moved_the_focus_out_keeps_it() {
            panel.open = true;
            covered.forceActiveFocus(Qt.OtherFocusReason);
            panel.open = false;
            compare(focused(), covered);
            verify(!opener.activeFocus);
        }

        function test_with_no_opener_left_the_focus_still_leaves_the_panel_data() {
            return [{ tag: "opener destroyed" }, { tag: "opener hidden" }, { tag: "no focused item" }];
        }
        function test_with_no_opener_left_the_focus_still_leaves_the_panel(data) {
            if (data.tag === "opener destroyed") {
                root.doomedOpener = createTemporaryObject(openerButton, root, { x: 650, y: 80 });
                root.doomedOpener.forceActiveFocus(Qt.TabFocusReason);
            } else if (data.tag === "no focused item") {
                opener.focus = false;
                verify(focused() === null || focused() === root.Window.window.contentItem, "nothing holds the focus");
            }
            panel.open = true;
            compare(focused(), first);
            if (data.tag === "opener destroyed") {
                root.doomedOpener.destroy();
                tryCompare(root, "doomedOpener", null);
            } else if (data.tag === "opener hidden") {
                opener.visible = false;
            }
            panel.open = false;
            verify(!panel.activeFocus, "the closed panel holds the focus: " + focused());
            for (const item of [first, field, last]) verify(!item.activeFocus, item + " kept the focus");
        }

        function test_a_dialog_after_the_panel_keeps_the_focus_and_its_escape() {
            panel.open = true;
            dialogHost.visible = true;
            dialog.takeFocus();
            verify(KeyNavLogic.contains(dialog, focused()), "the dialog takes the focus");
            keyClick(Qt.Key_Tab);
            keyClick(Qt.Key_Tab);
            verify(KeyNavLogic.contains(dialog, focused()), "Tab stays in the dialog");
            keyClick(Qt.Key_Escape);
            compare(dialogRejects.count, 1);
            compare(dismissals.count, 0, "the dialog's Escape does not reach the panel");
            compare(panel.open, true);
        }

        function test_it_moves_and_at_motion_scale_zero_steps_at_once() {
            UnitTheme.reset();
            panel.open = true;
            compare(panel.visible, true, "it shows on open");
            verify(panel.progress < 1, "it moves in, not at once: " + panel.progress);
            tryCompare(panel, "progress", 1, 2000);
            panel.open = false;
            compare(panel.visible, true, "it keeps drawing while it closes");
            tryCompare(panel, "progress", 0, 2000);
            tryCompare(panel, "visible", false);
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            panel.open = true;
            compare(panel.progress, 1, "it opens at once");
            panel.open = false;
            compare(panel.progress, 0, "it closes at once");
            compare(panel.visible, false);
        }

        function test_with_window_glass_on_its_ground_is_solid() {
            const window = root.Window.window;
            const colour = window.color;
            window.color = "transparent";
            try {
                Theme.appearanceInput = JSON.stringify({ glassSurfaces: { windows: "on" } });
                panel.open = true;
                verify(probe.drawn, "glass draws in this window");
                const surface = ground();
                verify(surface !== null, "the panel has a glass ground");
                compare([surface.on, surface.solid, surface.drawn], [true, true, false]);
            } finally {
                window.color = colour;
            }
        }
    }
}
