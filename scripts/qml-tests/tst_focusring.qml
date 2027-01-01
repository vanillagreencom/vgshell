import QtQuick
import QtQuick.Window
import QtQuick.Templates as T
import QtTest
import qs.Commons
import qs.Ui
import "../../shell/plugins/vgs.settings" as Settings

// FocusRing: a ring follows its actual target, and shows only focus a key
// moved (D173). The opener takes the focus back when a page or dialog
// closes. Whether that focus draws a ring follows the last input.
Item {
    id: root
    width: 600
    height: 400
    Button { id: before; text: "Before" }
    Component { id: targetFactory; T.Control { y: 60; width: 200; height: 40; activeFocusOnTab: true } }
    Component { id: ringFactory; FocusRing {} }
    QtObject {
        id: pluginManager

        function row(name, id) {
            return {
                id, name, version: "1", description: name, author: "VGS", license: "",
                icon: "package", source: "bundled", enabled: true, alwaysOn: false,
                placed: false, kinds: ["service"], capabilities: [], schema: ({}),
                settings: ({}), guide: null, settingChoices: ({}), status: [],
                secretLabel: "", tuis: [], builtins: [], opens: "", paneHolder: "",
                binds: [], requirements: [], errors: [], fieldRows: [],
                setupLifecycle: { enabled: true, startState: "running", failureExplanation: "" }
            };
        }
        readonly property var plugins: [row("Other", "acme.other"), row("Dock", "vgs.dock")]
        readonly property var installFailures: ({})
        function rescan() { return "ok"; }
        function viewPage(id, tab) {}
        function editorOf(id) { return null; }
    }
    Component {
        id: pluginsFactory
        Settings.Window {
            y: 50
            width: 560
            height: 340
            shell: ({
                manager: pluginManager,
                manifest: { id: "vgs.settings", name: "Plugins" },
                screens: { current: null },
                shortcut: { capture: null }
            })
        }
    }
    // Settings' Add key: its masked field's Cancel, or Escape, hands the
    // focus back to Add key.
    Component {
        id: keyLineFactory
        Column {
            property alias line: line
            y: 60
            width: 500
            Settings.StatusLine { id: line; width: parent.width; label: "Globex"; access: "connect"; secretLabel: "Globex token" }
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
            Shortcut { sequence: "Ctrl+I"; onActivated: opener.clicked() }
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

        function test_0_plugin_search_and_enter_data() {
            return [
                { tag: "first input", down: false },
                { tag: "after moving among results", down: true }
            ];
        }
        function test_0_plugin_search_and_enter(data) {
            activate();
            mouseMove(root, root.width - 1, root.height - 1);
            const plugins = createTemporaryObject(pluginsFactory, root);
            compare(plugins.open("{}"), "ok");
            const search = plugins.initialFocus;
            const list = descendants(plugins).find(item => item instanceof Settings.ListPage);
            tryCompare(search, "activeFocus", true);
            if (data.down) {
                compare(list.current, 0);
                KeyNavLogic.focusNavigation(search);
                verify(ringOf(search).visible, "movement to the field draws its ring");
                keyClick(Qt.Key_Down);
                compare(list.current, 1, "Down moves to the next search result");
                compare(search.activeFocus, true, "search keeps the keyboard while results move");
                compare(ringOf(search).visible, false, "the list's highlight replaces the search ring");
            }
            keyClick(Qt.Key_D);
            compare(ringOf(search).visible, false, "typing clears the ring before Enter");
            for (const key of [Qt.Key_O, Qt.Key_C, Qt.Key_K]) keyClick(key);
            compare(search.text, "dock");
            compare(list.shown.map(plugin => plugin.id), ["vgs.dock"]);
            keyClick(Qt.Key_Return);
            tryCompare(plugins, "page", "vgs.dock");
            tryCompare(list, "visible", false);
            const back = plugins.detail.initialFocus;
            tryCompare(back, "activeFocus", true);
            const ring = ringOf(back);
            const tip = descendants(back).find(item => item instanceof Tooltip && item.anchorItem === back);
            verify(ring !== null && tip !== undefined);
            verify(!tip.pointerResting, "the pointer is away from Back");
            // Let the tooltip's delayed open run before reading the popup.
            wait(Theme.tooltip.delay + 50);
            compare(JSON.stringify({ border: ring.visible, tooltip: tip.opened }), '{"border":false,"tooltip":false}',
                "typing and Enter leave both Back indicators hidden");

            keyClick(Qt.Key_Tab);
            const next = root.Window.window.activeFocusItem;
            verify(next !== back && descendants(plugins.detail).indexOf(next) !== -1, "Tab continues from Back");
            compare(ringOf(next).visible, true, "Tab draws the next control's ring");
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            tryCompare(back, "activeFocus", true);
            compare(ring.visible, true, "Backtab draws Back's ring");
            tryCompare(tip, "opened", true);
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

        function test_focus_handed_back_rings_only_after_keys_data() {
            const rows = [];
            for (const opener of ["Add key", "dialog"]) {
                const openers = opener === "dialog" ? ["pointer", "Space", "Enter", "Shortcut"] : ["pointer", "Space", "Enter"];
                const closers = opener === "dialog" ? ["Cancel", "Escape", "Tab then Escape", "Tab then Return"] : ["Cancel", "Escape"];
                for (const open of openers)
                    for (const close of closers)
                        rows.push({ tag: [opener, open, close].join(" "), opener, open, close,
                            ring: close !== "Cancel" && (close.startsWith("Tab") || open === "Space" || open === "Enter") });
            }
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
                if (data.open === "Shortcut") keyClick(Qt.Key_I, Qt.ControlModifier);
                else keyClick(data.open === "Enter" ? Qt.Key_Return : Qt.Key_Space);
            }
            tryVerify(opened, 1000, "the opener opens its page");
            if (data.close === "Cancel") {
                // The dialog's Column places it on its next polish; a click
                // before that releases where Cancel no longer stands.
                verify(waitForPolish(root.Window.window), "the page is placed");
                tryVerify(() => cancel() !== undefined && cancel().width > 0, 1000, "Cancel is laid out");
                mouseClick(cancel());
            } else {
                if (data.close.startsWith("Tab")) keyClick(Qt.Key_Tab);
                if (data.close === "Tab then Return") {
                    compare(cancel().activeFocus, true, "Tab reaches Cancel");
                    compare(ringOf(cancel()).visible, true, "Cancel shows its ring");
                    keyClick(Qt.Key_Return);
                } else keyClick(Qt.Key_Escape);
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
