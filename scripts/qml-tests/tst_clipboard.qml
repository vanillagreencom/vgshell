import QtQuick
import QtTest
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.clipboard" as Clipboard
import "../../shell/plugins/vgs.clipboard/ClipboardHistory.js" as History

// The clipboard service supplies two entries. A click on a row pastes it,
// so a stray row click from any of its controls must fail these checks.
Item {
    id: root
    width: 1100
    height: 720
    property var entries: []
    property var calls: []
    property Item closingHistory: null

    function call(verb, argument) {
        if (verb === "rows") return JSON.stringify({
            images: "/sandbox/images", total: entries.length, rows: History.rows(entries, argument)
        });
        calls = calls.concat([[verb, argument]]);
        if (verb === "pin") entries = History.repinned(entries, argument);
        else if (verb === "delete") entries = History.removed(entries, argument);
        else if (verb === "clear") entries = History.cleared(entries);
        return "ok";
    }

    Component {
        id: history
        Clipboard.Overlay { anchors.fill: parent }
    }

    UnitCase {
        name: "clipboard"
        when: windowShown

        function find(item, accepts) {
            if (accepts(item)) return item;
            for (const child of item.children) {
                const match = find(child, accepts);
                if (match !== null) return match;
            }
            return null;
        }

        function opened() {
            root.entries = [
                { id: "first", type: "text", pinned: true, time: 100, text: "First" },
                { id: "second", type: "text", pinned: false, time: 90, text: "Second" }
            ];
            root.calls = [];
            const overlay = createTemporaryObject(history, root);
            overlay.shell = { ipc: { call: (verb, arg) => root.call(verb, arg) } };
            overlay.open("{}");
            overlay.initialFocus.forceActiveFocus(Qt.OtherFocusReason);
            keyClick(Qt.Key_Down);
            compare(overlay.selected.id, "second");
            verify(renderedFrame(overlay));
            compare(find(overlay, item => item instanceof KeyHints || item instanceof KeyCaps), null);
            return overlay;
        }

        // PluginSlot closes the overlay and Plugins.destroyBuilt hides it
        // before destroy(). A row can still run a binding as its list goes.
        // qml-unit fails on an undeclared TypeError during that teardown.
        function test_close_populated_history() {
            const overlay = opened();
            keyClick(Qt.Key_S);
            compare(overlay.filter, "s");
            compare(overlay.rows.map(row => row.id), ["first", "second"]);
            verify(renderedFrame(overlay));
            const clear = find(overlay, item => item instanceof Button && item.iconName === "trash");
            verify(clear !== null && clear.visible);
            verify(find(overlay, item => item instanceof ContentRow && item.inView) !== null);
            const list = find(overlay, item => item instanceof ScrollArea && item.visible);
            const body = list.parent;
            const measure = () => [body.height, list.height, clear.visible, overlay.filter, overlay.rows.map(row => row.id)];
            const before = measure();
            let afterClose = null;
            let afterHide = null;
            root.closingHistory = overlay;
            // Service.copied hides the overlay after a successful paste.
            const hide = () => {
                overlay.close();
                afterClose = measure();
                overlay.visible = false;
                afterHide = measure();
                overlay.destroy();
            };
            overlay.shell.ipc.call = (verb, arg) => {
                const reply = root.call(verb, arg);
                if (verb === "paste" && reply === "ok") Qt.callLater(hide);
                return reply;
            };
            keyClick(Qt.Key_Return);
            tryCompare(root, "closingHistory", null);
            compare(root.calls, [["paste", "first"]]);
            compare(afterClose, before);
            compare(afterHide, [before[0], before[1], false, before[3], before[4]]);
        }

        // Selection must never move the next paste target under the pointer.
        function test_selection_keeps_the_row_pitch() {
            const overlay = opened();
            const first = find(overlay, item => item instanceof ContentRow && item.index === 0);
            const second = find(overlay, item => item instanceof ContentRow && item.index === 1);
            verify(!first.highlighted && second.highlighted);
            const before = [first.height, second.height, second.y];
            keyClick(Qt.Key_Up);
            verify(renderedFrame(overlay));
            verify(first.highlighted && !second.highlighted);
            compare([first.height, second.height, second.y], before);
            compare(first.actions.length, 0);
            verify(first.menuButton.visible && second.menuButton.visible);
            compare(first.menuActions[1].iconName, "pin-off");
            compare(second.menuActions[1].iconName, "pin");
        }

        function test_entry_actions_data() {
            const rows = [];
            for (const input of ["pointer", "shortcut", "menu"]) {
                rows.push({ tag: "copy-" + input, input: input, verb: "copy", key: Qt.Key_Return, modifier: Qt.ShiftModifier });
                rows.push({ tag: "pin-" + input, input: input, verb: "pin", key: Qt.Key_P, modifier: Qt.ControlModifier });
                rows.push({ tag: "remove-" + input, input: input, verb: "delete", key: Qt.Key_Delete, modifier: Qt.NoModifier });
            }
            return rows;
        }

        function test_entry_actions(data) {
            const overlay = opened();
            const row = find(overlay, item => item instanceof ContentRow && item.highlighted);
            const control = row.menuButton;
            verify(control !== null && control.visible);
            if (data.input === "shortcut") keyClick(data.key, data.modifier);
            else {
                if (data.input === "pointer") mouseClick(control);
                else {
                    control.forceActiveFocus(Qt.TabFocusReason);
                    keyClick(Qt.Key_Return);
                }
                const menu = find(control, item => item instanceof Menu);
                tryCompare(menu, "opened", true);
                const scope = menu.surface.scope;
                scope.Window.window.requestActivate();
                scope.forceActiveFocus();
                tryCompare(scope.Window, "active", true);
                tryCompare(scope, "activeFocus", true);
                verify(renderedFrame(menu.surface.contentItem));
                const entries = menu.items();
                compare(entries.map(item => item.modelData.key), ["copy", "pin", "delete"]);
                const target = entries.findIndex(item => item.modelData.key === data.verb);
                if (data.input === "pointer") mouseClick(entries[target]);
                else {
                    for (let i = 0; i < target; i++) keyClick(Qt.Key_Down);
                    keyClick(Qt.Key_Return);
                }
            }
            tryCompare(root, "calls", [[data.verb, "second"]]);
            if (data.verb === "pin") {
                compare(overlay.selected.pinned, true);
                root.Window.window.requestActivate();
                tryCompare(root.Window, "active", true);
                verify(overlay.initialFocus.activeFocus);
                keyClick(Qt.Key_P, Qt.ControlModifier);
                compare(overlay.selected.pinned, false);
            }
            if (data.verb === "delete") compare(overlay.rows.map(row => row.id), ["first"]);
        }

        function test_clear_history_data() {
            return [
                { tag: "pointer", input: "pointer" },
                { tag: "shortcut", input: "shortcut" },
                { tag: "button", input: "button" }
            ];
        }

        function test_clear_history(data) {
            const overlay = opened();
            const clear = find(overlay, item => item instanceof Button && item.iconName === "trash" && item.visible);
            verify(clear !== null);
            if (data.input === "pointer") mouseClick(clear);
            else if (data.input === "shortcut") keyClick(Qt.Key_Delete, Qt.ShiftModifier);
            else {
                clear.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
            }
            compare(overlay.confirming, true);
            compare(root.calls, []);
            const dialog = find(overlay, item => item instanceof Dialog);
            verify(renderedFrame(dialog));
            if (data.input === "pointer") mouseClick(dialog.buttons()[1]);
            else keyClick(Qt.Key_Return);
            compare(root.calls, [["clear", ""]]);
            compare(overlay.rows.map(row => row.id), ["first"]);
            compare(overlay.confirming, false);
        }
    }
}
