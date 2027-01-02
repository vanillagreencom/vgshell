import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// TabPages: the first page shows, at the component's width, and the height
// is the strip, the spacing and that page; a click on a tab and Left and
// Right on the strip show another page and hide the rest; Tab from the
// strip enters the shown page alone and Shift+Tab returns; Ctrl+Tab,
// Ctrl+Shift+Tab, Ctrl+PageDown and Ctrl+PageUp step the page from the
// strip, each its own way and round the ends, and from a control of the
// shown page, where a Select and a Slider keep the
// value they hold; a page that
// hides while it holds focus hands the current Qt reason to the strip,
// and one that hides while the keyboard is elsewhere leaves the strip the
// component's focus, which the strip is from the start.
Item {
    id: root
    width: 400
    height: 460

    Button { id: before; text: "Before"; Keys.forwardTo: [pages] }
    TabPages {
        id: pages
        y: 60
        width: 300
        model: ["Settings", "Details"]
        Column {
            id: first
            Button { id: save; text: "Save" }
            TextField { id: field; width: parent.width }
            Select { id: choice; model: ["one", "two", "three"]; Component.onCompleted: choose(1) }
            Slider { id: level; from: 0; to: 100; value: 50; width: parent.width }
        }
        Column {
            id: second
            Button { id: update; text: "Update" }
        }
    }
    Button { id: after; y: 320; text: "After" }
    TabPages { id: untouched; y: 360; width: 300; model: ["One"]; Item {} }
    TabPages { id: three; y: 400; width: 300; model: ["One", "Two", "Three"]; Item {} Item {} Item {} }

    TestCase {
        name: "tabpages"
        when: windowShown

        function test_filter_tabs_fit_narrow_windows_data() {
            return [
                { tag: "tools", labels: ["All", "Installed", "Updates", "Not installed"] },
                { tag: "tasks", labels: ["Open 12", "Answered", "Snoozed 12"] }
            ];
        }

        function test_filter_tabs_fit_narrow_windows(data) {
            const tabs = createTemporaryQmlObject("import QtQuick; import qs.Ui; Tabs { width: 400; naturalWidths: true }", root);
            tabs.model = data.labels;
            tryCompare(tabs, "count", data.labels.length);
            verify(waitForPolish(root.Window.window));
            verify(tabs.implicitWidth <= tabs.width, "All filter labels fit the content width of a narrow window");
            for (let i = 0; i < tabs.count; ++i) {
                const item = tabs.itemAt(i);
                compare(item.text, data.labels[i]);
                verify(item.contentItem.width >= item.contentItem.implicitWidth, item.text + " label width " + item.contentItem.width + " needs " + item.contentItem.implicitWidth);
            }
        }

        function init() {
            UnitTheme.reset();
            pages.currentIndex = 0;
            root.Window.window.requestActivate();
            before.forceActiveFocus(Qt.TabFocusReason);
        }

        function test_forwarded_page_keys_keep_focus_outside_the_pages() {
            tryCompare(root.Window.window, "active", true);
            before.forceActiveFocus(Qt.OtherFocusReason);
            before.focusReason = Qt.OtherFocusReason;
            keyClick(Qt.Key_PageDown, Qt.ControlModifier);
            compare(pages.currentIndex, 1);
            compare(before.activeFocus, true);
            compare(pages.tabs.activeFocus, false);
            compare(before.visualFocus, false);
        }

        function focusStrip() {
            pages.tabs.forceActiveFocus(Qt.TabFocusReason);
            tryCompare(pages.tabs, "activeFocus", true);
        }

        function test_the_first_page_shows_at_the_components_width() {
            compare(pages.count, 2);
            compare(pages.currentIndex, 0);
            compare(pages.currentPage, first);
            verify(first.visible, "the first page is hidden");
            verify(!second.visible, "the second page shows beside the first");
            compare(first.width, 300);
            compare(second.width, 300);
            verify(first.height !== second.height, "the pages are one height, so the height reading holds for either");
            compare(pages.height, pages.tabs.height + Theme.stack.section + first.height);
        }

        function test_a_click_on_a_tab_shows_its_page() {
            mouseClick(pages.tabs.itemAt(1));
            compare(pages.currentIndex, 1);
            compare(pages.currentPage, second);
            verify(second.visible, "the chosen page is hidden");
            verify(!first.visible, "the page left behind still shows");
            compare(pages.height, pages.tabs.height + Theme.stack.section + second.height);
            pages.spacing = 4;
            compare(pages.height, pages.tabs.height + 4 + second.height);
            pages.spacing = Qt.binding(() => Theme.stack.section);
        }

        function test_left_and_right_on_the_strip_change_the_page() {
            focusStrip();
            keyClick(Qt.Key_Right);
            compare(pages.currentIndex, 1);
            verify(second.visible && !first.visible, "Right left the first page shown");
            keyClick(Qt.Key_Left);
            compare(pages.currentIndex, 0);
            compare(pages.tabs.activeFocus, true);
        }

        function test_tab_enters_the_shown_page_alone() {
            pages.currentIndex = 1;
            keyClick(Qt.Key_Tab);
            compare(pages.tabs.activeFocus, true, "the strip is no Tab stop");
            compare(pages.tabs.visualFocus, true);
            keyClick(Qt.Key_Tab);
            compare(update.activeFocus, true, "Tab from the strip misses the shown page");
            keyClick(Qt.Key_Tab, Qt.ShiftModifier);
            compare(pages.tabs.activeFocus, true, "Shift+Tab does not return to the strip");
            keyClick(Qt.Key_Tab);
            keyClick(Qt.Key_Tab);
            compare(after.activeFocus, true, "a hidden page's control is a Tab stop");
        }

        // Three pages tell a step forward from a step back.
        function test_the_tab_keys_step_from_the_strip_round_the_ends() {
            three.currentIndex = 0;
            three.tabs.forceActiveFocus(Qt.TabFocusReason);
            tryCompare(three.tabs, "activeFocus", true);
            keyClick(Qt.Key_Tab, Qt.ControlModifier);
            compare(three.currentIndex, 1);
            keyClick(Qt.Key_PageDown, Qt.ControlModifier);
            compare(three.currentIndex, 2);
            keyClick(Qt.Key_Tab, Qt.ControlModifier);
            compare(three.currentIndex, 0, "Ctrl+Tab stops at the last page");
            keyClick(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier);
            compare(three.currentIndex, 2, "Ctrl+Shift+Tab stops at the first page");
            keyClick(Qt.Key_PageUp, Qt.ControlModifier);
            compare(three.currentIndex, 1);
        }

        function test_the_tab_keys_step_from_a_control_of_the_page() {
            save.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_PageDown, Qt.ControlModifier);
            compare(pages.currentIndex, 1);
            pages.currentIndex = 0;
            field.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab, Qt.ControlModifier);
            compare(pages.currentIndex, 1, "a text field keeps Ctrl+Tab");
        }

        function test_the_tab_keys_step_from_a_control_with_keys_of_its_own_data() {
            return [
                { tag: "Select", control: choice, value: "currentIndex" },
                { tag: "Slider", control: level, value: "value" }
            ];
        }

        // Each control starts mid-range, so a key it took as its own, either
        // way, would move the value it holds.
        function test_the_tab_keys_step_from_a_control_with_keys_of_its_own(data) {
            const keys = [
                [Qt.Key_Tab, Qt.ControlModifier],
                [Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier],
                [Qt.Key_PageDown, Qt.ControlModifier],
                [Qt.Key_PageUp, Qt.ControlModifier]
            ];
            const held = data.control[data.value];
            for (const [key, modifiers] of keys) {
                pages.currentIndex = 0;
                data.control.forceActiveFocus(Qt.TabFocusReason);
                compare(data.control.activeFocus, true);
                keyClick(key, modifiers);
                compare(pages.currentIndex, 1, "key " + key + " with " + modifiers + " stays in the control");
                compare(data.control[data.value], held, "key " + key + " with " + modifiers + " moves the control");
            }
        }

        function test_the_strip_is_the_components_focus() {
            untouched.forceActiveFocus(Qt.TabFocusReason);
            compare(untouched.tabs.activeFocus, true);
        }

        function test_a_page_that_hides_preserves_its_focus_reason_data() {
            return [
                { tag: "initial", reason: Qt.OtherFocusReason, ring: false },
                { tag: "pointer", reason: Qt.MouseFocusReason, ring: false },
                { tag: "keyboard", reason: Qt.TabFocusReason, ring: true }
            ];
        }

        function test_a_page_that_hides_preserves_its_focus_reason(data) {
            // As a Tab gives it: the ring shows focus a key moved (D154).
            if (data.ring) KeyNavLogic.noteNavigation();
            save.forceActiveFocus(data.reason);
            save.focusReason = data.reason;
            compare(save.activeFocus, true);
            pages.currentIndex = 1;
            compare(save.activeFocus, false, "a hidden control keeps the keyboard");
            compare(pages.tabs.activeFocus, true);
            compare(pages.tabs.focusReason, data.reason);
            compare(pages.tabs.visualFocus, data.ring);
            compare(pages.tabs.itemAt(1).background.children[1].visible, data.ring);
        }

        function test_an_initial_index_arrives_in_an_active_scope_without_a_ring() {
            pages.currentIndex = -1;
            pages.tabs.focus = false;
            first.focus = true;
            save.forceActiveFocus(Qt.OtherFocusReason);
            save.focusReason = Qt.OtherFocusReason;
            compare(pages.activeFocus, true);
            pages.currentIndex = 0;
            compare(pages.tabs.activeFocus, true);
            compare(pages.tabs.visualFocus, false);
            compare(pages.tabs.itemAt(0).background.children[1].visible, false);
        }

        function test_a_page_key_after_pointer_focus_shows_the_ring() {
            save.forceActiveFocus(Qt.MouseFocusReason);
            save.focusReason = Qt.MouseFocusReason;
            keyClick(Qt.Key_PageDown, Qt.ControlModifier);
            compare(pages.currentIndex, 1);
            compare(pages.tabs.activeFocus, true);
            compare(pages.tabs.visualFocus, true);
        }

        function test_a_page_that_hides_without_the_keyboard_leaves_it_where_it_is() {
            save.forceActiveFocus(Qt.TabFocusReason);
            before.forceActiveFocus(Qt.TabFocusReason);
            pages.currentIndex = 1;
            compare(before.activeFocus, true, "a page change took the keyboard from outside the component");
            pages.forceActiveFocus(Qt.TabFocusReason);
            compare(save.activeFocus, false, "the component gives the keyboard to a hidden control");
            compare(pages.tabs.activeFocus, true);
        }
    }
}
