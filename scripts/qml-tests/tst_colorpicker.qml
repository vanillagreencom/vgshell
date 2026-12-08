import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit

// The colour field and its picker through the stand-in popup window: the
// picker opens on the field's code with the hex field holding the keyboard,
// keys and presses in the shade area and keys on the hue strip move the
// choice and write its code, a typed code moves the shade and comes back
// as typed, Done and Enter return the code and Cancel and Escape return
// none, an unreadable code locks Done, and the keyboard comes back to the
// field. The nested sandbox proves placement and real keys.
Item {
    id: root
    width: 400
    height: 300

    property var picks: []

    ColorField {
        id: field
        x: 10
        y: 10
        value: "#3b82f6"
        onPicked: value => root.picks = root.picks.concat([value])
    }

    UnitCase {
        name: "colorpicker"
        when: windowShown

        function init() {
            UnitTheme.reset();
            root.picks = [];
            field.value = "#3b82f6";
        }
        function cleanup() {
            const picker = pickerOf();
            if (picker.opened) picker.close();
        }
        // The test's window takes the keys again. The offscreen platform
        // gives the focus back to no window when a popup closes, and the
        // owner's window the shell's Compositor activates on a close is
        // none here (stand-ins/QsWindow.qml), so a test asks for it.
        function activateRoot() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
        }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children || []) found.push(child);
            return found;
        }
        function pickerOf() {
            return descendants(field).find(item => item instanceof ColorPicker);
        }
        function windowOf(picker) {
            for (let i = 0; i < picker.resources.length; i++)
                if (picker.resources[i].anchor !== undefined) return picker.resources[i];
            return null;
        }
        // The open picker's parts, found by the names a screen reader reads.
        function parts() {
            const picker = pickerOf();
            const items = descendants(windowOf(picker).contentItem);
            const named = name => items.find(item => item.Accessible.name === name);
            return {
                picker: picker,
                area: named("Shade"),
                strip: named("Hue"),
                hex: items.find(item => item instanceof TextField),
                done: items.find(item => item instanceof Button && item.text === "Done"),
                cancel: items.find(item => item instanceof Button && item.text === "Cancel")
            };
        }
        function openPicker() {
            activateRoot();
            field.forceActiveFocus();
            tryCompare(field, "activeFocus", true);
            keyClick(Qt.Key_Space);
            tryCompare(pickerOf(), "opened", true);
            // A hidden popup holds its items off its window until it shows.
            const p = parts();
            p.hex.Window.window.requestActivate();
            tryCompare(p.hex, "activeFocus", true, 1000, "the hex field holds the keyboard as the picker opens");
            tryCompare(p.hex, "selectedText", p.hex.text, 1000, "a typed code replaces the shown one");
            return p;
        }
        function typeText(text) {
            for (const letter of text) keyClick(letter);
        }

        function test_opens_on_the_field_code_with_its_text_selected() {
            const p = openPicker();
            compare(p.hex.text, "#3b82f6");
            compare(p.picker.chosen, "#3b82f6");
        }

        function test_a_typed_code_comes_back_as_typed_on_enter_data() {
            return [{ tag: "short", typed: "38f", want: "#3388ff" }, { tag: "capitals", typed: "A0B1C2", want: "#a0b1c2" }];
        }
        function test_a_typed_code_comes_back_as_typed_on_enter(data) {
            const p = openPicker();
            typeText(data.typed);
            compare(p.picker.chosen, data.want, "a code moves the choice as it is typed");
            keyClick(Qt.Key_Return);
            tryCompare(p.picker, "opened", false);
            compare(root.picks, [data.want]);
            compare(field.value, "#3b82f6", "the field shows its owner's value until the owner writes");
            activateRoot();
            tryCompare(field, "activeFocus", true, 1000, "the keyboard comes back to the field");
        }

        function test_an_unreadable_code_locks_done() {
            const p = openPicker();
            typeText("12");
            compare(p.hex.error, true);
            verify(p.done.lock.locked, "Done states why it is locked");
            keyClick(Qt.Key_Return);
            compare(p.picker.opened, true, "Enter chooses nothing while the code is unreadable");
            compare(root.picks, []);
        }

        function test_cancel_and_escape_return_nothing_data() {
            return [{ tag: "escape" }, { tag: "cancel" }];
        }
        function test_cancel_and_escape_return_nothing(data) {
            const p = openPicker();
            typeText("ff0000");
            if (data.tag === "escape") keyClick(Qt.Key_Escape);
            else p.cancel.clicked();
            tryCompare(p.picker, "opened", false);
            compare(root.picks, []);
            activateRoot();
            tryCompare(field, "activeFocus", true, 1000, "the keyboard comes back to the field");
        }

        // Each row: the key, its modifiers, and the saturation, brightness
        // and code it leaves from #3b82f6, the codes from Python's colorsys
        // rounded half up.
        function test_the_shade_keys_move_the_choice_data() {
            const s = 187 / 246, v = 246 / 255;
            return [
                { tag: "right", key: Qt.Key_Right, modifiers: Qt.NoModifier, s: s + 0.01, v: v, want: "#3980f6" },
                { tag: "left", key: Qt.Key_Left, modifiers: Qt.NoModifier, s: s - 0.01, v: v, want: "#3d84f6" },
                { tag: "up", key: Qt.Key_Up, modifiers: Qt.NoModifier, s: s, v: v + 0.01, want: "#3c83f9" },
                { tag: "down", key: Qt.Key_Down, modifiers: Qt.NoModifier, s: s, v: v - 0.01, want: "#3a81f3" },
                { tag: "shift left", key: Qt.Key_Left, modifiers: Qt.ShiftModifier, s: s - 0.1, v: v, want: "#5491f6" },
                { tag: "shift up stops at the top", key: Qt.Key_Up, modifiers: Qt.ShiftModifier, s: s, v: 1, want: "#3d87ff" },
                { tag: "home", key: Qt.Key_Home, modifiers: Qt.NoModifier, s: 0, v: v, want: "#f6f6f6" },
                { tag: "end", key: Qt.Key_End, modifiers: Qt.NoModifier, s: 1, v: v, want: "#005df6" }
            ];
        }
        function test_the_shade_keys_move_the_choice(data) {
            const p = openPicker();
            p.area.forceActiveFocus(Qt.TabFocusReason);
            keyClick(data.key, data.modifiers);
            fuzzyCompare(p.picker.saturation, data.s, 0.001, "saturation");
            fuzzyCompare(p.picker.brightness, data.v, 0.001, "brightness");
            compare(p.hex.text, data.want, "the hex field shows the moved choice");
            compare(p.picker.opened, true, "no arrow chooses");
            compare(root.picks, []);
        }

        function test_enter_in_the_shade_area_and_the_strip_is_done_data() {
            return [{ tag: "area" }, { tag: "strip" }];
        }
        function test_enter_in_the_shade_area_and_the_strip_is_done(data) {
            const p = openPicker();
            p[data.tag].forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Enter);
            tryCompare(p.picker, "opened", false);
            compare(root.picks, ["#3b82f6"]);
        }

        function test_the_hue_strip_keys_move_the_hue() {
            const p = openPicker();
            p.strip.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Home);
            compare(p.picker.hue, 0);
            fuzzyCompare(p.picker.saturation, 187 / 246, 0.001, "the hue keeps the shade");
            keyClick(Qt.Key_PageUp);
            fuzzyCompare(p.picker.hue, 10 / 360, 0.0001, "Page Up moves ten degrees");
            compare(p.hex.text, "#f65a3b", "the hex field shows the new hue");
        }

        // A press at each corner of the shade area: white at the top left,
        // the full hue at the top right, black along the bottom.
        function test_a_press_in_the_shade_area_moves_the_choice_data() {
            return [
                { tag: "top left", x: 0, y: 0, want: "#ffffff" },
                { tag: "top right", x: 1, y: 0, want: "#ff0000" },
                { tag: "bottom left", x: 0, y: 1, want: "#000000" }
            ];
        }
        function test_a_press_in_the_shade_area_moves_the_choice(data) {
            field.value = "#ff0000";
            const p = openPicker();
            mousePress(p.area, data.x * (p.area.width - 1), data.y * (p.area.height - 1));
            mouseRelease(p.area, data.x * (p.area.width - 1), data.y * (p.area.height - 1));
            compare(p.hex.text, data.want);
            compare(p.area.activeFocus, true, "a press puts the keyboard on the area");
            compare(root.picks, [], "a press chooses nothing");
        }

        function test_a_drag_in_the_shade_area_follows_the_pointer() {
            field.value = "#ff0000";
            const p = openPicker();
            mousePress(p.area, 0, 0);
            mouseMove(p.area, p.area.width - 1, 0, -1, Qt.LeftButton);
            compare(p.hex.text, "#ff0000", "the drag carries the choice to the full hue");
            mouseRelease(p.area, p.area.width - 1, 0);
        }
    }
}
