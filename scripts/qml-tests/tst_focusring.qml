import QtQuick
import QtQuick.Window
import QtQuick.Templates as T
import QtTest
import qs.Ui
import "../../shell/plugins/vgs.settings"

// FocusRing: a ring follows its actual target, and shows only focus a key
// moved (D154). A page or dialog that a click opened or a click closed
// leaves no ring when it hands the focus back, even with a key's reason,
// and the next Tab draws it; one keys opened and closed leaves it.
Item {
    id: root
    width: 600
    height: 400
    Button { id: before; text: "Before" }
    Component { id: targetFactory; T.Control { y: 60; width: 200; height: 40; activeFocusOnTab: true } }
    Component { id: ringFactory; FocusRing {} }
    // Settings' Add key: its masked field's Cancel, or Escape, hands the
    // focus back to Add key.
    Component {
        id: keyLineFactory
        Column {
            property alias line: line
            y: 60
            width: 500
            StatusLine { id: line; width: parent.width; label: "Globex"; access: "connect"; secretLabel: "Globex token" }
            Button { text: "After" }
        }
    }
    // A host that opens a dialog from a button and, on its answer, hands
    // the focus back to the button with Qt.TabFocusReason.
    Component {
        id: dialogFactory
        Column {
            property alias opener: opener
            property alias dialog: dialog
            y: 60
            width: 500
            Button {
                id: opener
                text: "Remove"
                onClicked: {
                    dialog.visible = true;
                    dialog.forceActiveFocus();
                }
            }
            Button { text: "After" }
            Dialog {
                id: dialog
                visible: false
                width: 400
                title: "Remove the key?"
                actions: [{ label: "Cancel", role: "cancel" }, { label: "Remove", role: "accept" }]
                onRejected: {
                    visible = false;
                    opener.forceActiveFocus(Qt.TabFocusReason);
                }
            }
        }
    }
    // A plain item that holds the focus and draws no ring, as a page or a
    // dialog's card can, between a clicked button and the next stop.
    Component {
        id: plainFactory
        Column {
            property alias clicked: clicked
            property alias plain: plain
            property alias next: next
            y: 60
            Button { id: clicked; text: "Clicked" }
            Item { id: plain; width: 100; height: 20; activeFocusOnTab: true }
            Button { id: next; text: "Next" }
        }
    }
    TestCase {
        name: "focusring"
        when: windowShown

        function descendants(item) {
            const out = [item];
            for (let i = 0; i < out.length; i++)
                for (const child of out[i].children || []) out.push(child);
            return out;
        }
        function ringOf(item) {
            return descendants(root).find(child => child.applies !== undefined && child.keyboardFocus !== undefined && child.target === item) || null;
        }
        function activate() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
        }

        function test_a_surviving_ring_hides_after_its_actual_target_is_destroyed() {
            activate();
            const target = createTemporaryObject(targetFactory, root);
            const ring = createTemporaryObject(ringFactory, root, {target: target});
            before.forceActiveFocus(Qt.OtherFocusReason);
            keyClick(Qt.Key_Tab);
            compare(target.activeFocus, true);
            compare(ring.keyboardFocus, true);
            compare(ring.visible, true);
            target.destroy();
            wait(0);
            compare(ring.target, null);
            compare(ring.keyboardFocus, false);
            compare(ring.visible, false);
        }

        // Each opener, opened by a click or by Space after Tab reached it,
        // and closed by a click on Cancel or by Escape. Escape is a key,
        // but not one that moves the focus, so it keeps the input that
        // opened the page; a click on Cancel is the pointer's.
        function test_focus_handed_back_rings_only_after_keys_data() {
            const rows = [];
            for (const opener of ["Add key", "dialog"])
                for (const open of ["pointer", "key"])
                    for (const close of ["Cancel", "Escape"])
                        rows.push({ tag: [opener, open, close].join(" "), opener, open, close, ring: open === "key" && close === "Escape" });
            return rows;
        }
        function test_focus_handed_back_rings_only_after_keys(data) {
            activate();
            let opener, cancel, opened;
            if (data.opener === "Add key") {
                const fixture = createTemporaryObject(keyLineFactory, root);
                opener = descendants(fixture.line).find(item => item instanceof RowAction && item.visible && item.text === "Add key");
                cancel = () => descendants(fixture.line).find(item => item instanceof RowAction && item.visible && item.text === "Cancel");
                opened = () => fixture.line.entering;
            } else {
                const fixture = createTemporaryObject(dialogFactory, root);
                opener = fixture.opener;
                cancel = () => fixture.dialog.buttons()[0];
                opened = () => fixture.dialog.visible;
            }
            verify(opener !== undefined, "the fixture draws its opener");
            tryVerify(() => opener.width > 0 && opener.height > 0, 1000, "the opener is laid out");
            if (data.open === "pointer") {
                mouseClick(opener);
            } else {
                before.forceActiveFocus(Qt.OtherFocusReason);
                keyClick(Qt.Key_Tab);
                compare(opener.activeFocus, true, "Tab reaches the opener");
                compare(ringOf(opener).visible, true, "Tab draws the opener's ring");
                keyClick(Qt.Key_Space);
            }
            tryVerify(opened, 1000, "the opener opens its page");
            if (data.close === "Cancel") {
                // The dialog's Column places it on its next polish; a click
                // before that releases where Cancel no longer stands.
                verify(waitForPolish(root.Window.window), "the page is placed");
                tryVerify(() => cancel() !== undefined && cancel().width > 0, 1000, "Cancel is laid out");
                mouseClick(cancel());
            } else {
                keyClick(Qt.Key_Escape);
            }
            tryVerify(() => !opened(), 1000, "the page closes");
            tryCompare(opener, "activeFocus", true);
            compare(ringOf(opener).visible, data.ring, "the opener's ring after the page closes");
            if (data.ring) return;
            keyClick(Qt.Key_Tab);
            const focused = root.Window.window.activeFocusItem;
            verify(focused !== opener, "Tab moves the focus on");
            const ring = ringOf(focused);
            verify(ring !== null, "the next control draws a ring");
            compare(ring.visible, true, "the first Tab after the page closes draws the ring");
        }

        // The first Tab after a click draws the ring even when the item it
        // leaves draws none: the window's root item reads the key.
        function test_tab_from_an_item_without_a_ring_draws_the_next_ring() {
            activate();
            const fixture = createTemporaryObject(plainFactory, root);
            tryVerify(() => fixture.clicked.width > 0, 1000, "the button is laid out");
            mouseClick(fixture.clicked);
            compare(fixture.clicked.activeFocus, true, "the click focuses the button");
            compare(ringOf(fixture.clicked).visible, false, "a click draws no ring");
            fixture.plain.forceActiveFocus(Qt.OtherFocusReason);
            keyClick(Qt.Key_Tab);
            compare(fixture.next.activeFocus, true, "Tab moves on from the plain item");
            compare(ringOf(fixture.next).visible, true, "the first Tab after the click draws the ring");
        }

        // A navigation key that moves nothing draws the ring on the control
        // that holds the focus.
        function test_a_key_draws_the_ring_where_the_focus_is() {
            activate();
            const fixture = createTemporaryObject(dialogFactory, root);
            const opener = fixture.opener;
            tryVerify(() => opener.width > 0, 1000, "the opener is laid out");
            mouseClick(opener);
            keyClick(Qt.Key_Escape);
            tryCompare(opener, "activeFocus", true);
            compare(ringOf(opener).visible, false, "the focus came back after a click");
            keyClick(Qt.Key_Down);
            compare(opener.activeFocus, true, "Down moves nothing from a button");
            compare(ringOf(opener).visible, true, "a navigation key draws the ring where the focus is");
        }
    }
}
