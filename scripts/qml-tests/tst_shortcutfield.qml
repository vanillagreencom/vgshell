import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit

// ShortcutField: a click, Enter, Return or Space asks the capture to begin;
// while it holds the field, held modifiers show as caps, the first other
// key commits the combo the judge names unless it is the key in effect,
// Escape, Tab and a focus loss end it, a held key's repeat does nothing, an
// unnamed key and a bare text key keep it with a notice, a refused
// pass-through says so, the caps clear a rounded corner as a
// text field does and stand as far from the left border as from the top;
// the box counts down Hyprland's pass-through from the moment it starts,
// and a click while it listens restarts no count; a capture Hyprland ends
// leaves no message and ends a new alternative's edit; a notice leaves
// with the focus and the field; the keyboard button types a
// combo instead and closes the entry again, in the place it keeps, the
// clear button unbinds and hides while the entry is open, a read-only
// field asks nothing, and the field is one Tab stop. A shortcut's alternative keys draw as one
// group each with a separator between them, in one box that grows in height
// within its allocation, with no button over a cap; a click on one, or Left and Right, picks the one edited, a combo
// and Delete name it, and add() edits a new one after the last. The
// capture here records what the field asks and names keys with the core's
// own judge. A field naming a plugin bind draws the hint its capture's
// `conflicts` answers for the first alternative another holder asks for.
Item {
    id: root
    width: 480
    height: 300

    QtObject {
        id: capture
        property Item holder: null
        property var calls: []
        property bool failed: false
        property bool passthrough: false
        property var ended: ({ item: null, reason: "" })
        readonly property int timeoutMs: 10000
        function begin(item) { calls = calls.concat(["begin"]); holder = item; return "ok"; }
        function end(item, reason) { if (item !== holder) return; calls = calls.concat(["end " + reason]); ended = { item: item, reason: reason }; holder = null; }
        function keyFor(key, modifiers) { return PluginLogic.capturedKey(key, modifiers); }
    }

    // A capture that answers every conflict question with one hint and
    // records each question as "KEY ID SHORTCUT", in plain state a binding
    // reads without depending on it.
    QtObject {
        id: asker
        property var log: ({ asked: [] })
        function conflicts(key, id, shortcut) {
            log.asked.push(key + " " + id + " " + shortcut);
            return { plugins: [], user: true, binds: "read", hint: "Also used by your other shortcuts." };
        }
    }
    // Answers a conflict only for Right Ctrl.
    QtObject {
        id: picky
        function conflicts(key, id, shortcut) {
            return { plugins: [], user: key === "code:105", binds: "read", hint: key === "code:105" ? "Also used by your other shortcuts." : "" };
        }
    }
    // Outside the column, so the Tab chain the cases walk holds none of it.
    ShortcutField { id: bound; visible: false; width: 480; keys: ["SUPER+L"]; capture: asker; pluginId: "vgs.lock"; shortcut: "lock" }
    ShortcutField { id: pickyBound; visible: false; width: 480; keys: ["code:108", "code:105"]; capture: picky; pluginId: "vgs.voice"; shortcut: "tap" }

    property var events: []
    property var pages: []
    // Escapes the fields leave to their surface, as a page's back step reads them.
    property int escapes: 0

    Column {
        id: column
        width: parent.width
        spacing: Theme.space.md
        Keys.onEscapePressed: root.escapes += 1
        Button { id: before; text: "Before"; focusPolicy: Qt.StrongFocus }
        ShortcutField {
            id: field
            width: parent.width
            keys: ["SUPER+M"]
            capture: capture
            onCommitted: key => root.events = root.events.concat(["committed " + key])
            onTyped: text => root.events = root.events.concat(["typed " + text])
            onCleared: root.events = root.events.concat(["cleared"])
        }
        ShortcutField { id: readOnly; width: parent.width; keys: ["SUPER+N"]; capture: capture; editable: false }
        ShortcutField {
            id: pair
            width: parent.width
            keys: ["code:108", "code:105"]
            capture: capture
            onCommitted: (key, index) => root.events = root.events.concat(["committed " + key + " " + index])
            onTyped: (text, index) => root.events = root.events.concat(["typed " + text + " " + index])
            onCleared: index => root.events = root.events.concat(["cleared " + index])
            onPageActivated: (page, tab) => root.pages = root.pages.concat([[page, tab]])
        }
        Button { id: after; text: "After"; focusPolicy: Qt.StrongFocus }
    }
    // As narrow as the gallery's focus example, after the column's Tab chain.
    ShortcutField { id: narrow; y: column.height; width: Theme.size.panel.sm / 2; capture: capture }

    UnitCase {
        name: "shortcutfield"
        when: windowShown

        function init() {
            UnitTheme.reset();
            ShortcutLabels.names = Object.assign({}, ShortcutLabels.symbolNames, {
                "CODE:108": { keysym: "Alt_R", codepoint: 0 },
                "CODE:105": { keysym: "Control_R", codepoint: 0 }
            });
            capture.holder = null;
            capture.calls = [];
            capture.failed = false;
            capture.passthrough = false;
            capture.ended = { item: null, reason: "" };
            root.events = [];
            root.pages = [];
            root.escapes = 0;
            field.notice = "";
            field.conflict = "";
            field.capture = capture;
            column.visible = true;
            field.stopTyping();
            pair.keys = ["code:108", "code:105"];
            pair.width = column.width;
            pair.current = 0;
            pair.pointed = false;
            pair.stopTyping();
            narrow.keys = [];
            narrow.width = Theme.size.panel.sm / 2;
            narrow.current = 0;
            narrow.pointed = false;
            narrow.stopTyping();
            mouseMove(before);
            before.forceActiveFocus(Qt.TabFocusReason);
            // Ending typing can leave its tool-row width until the next
            // layout pass. Settle every positioner before a case reads it.
            // https://doc.qt.io/qt-6/qml-qttest-testcase.html#waitForPolish-method
            verify(waitForPolish(root.Window.window));
        }

        function descendant(f, matches) {
            const stack = [f];
            while (stack.length > 0) {
                const item = stack.pop();
                if (item !== f && matches(item)) return item;
                for (let i = 0; i < item.children.length; i++) stack.push(item.children[i]);
            }
            return null;
        }
        function box(f) { return descendant(f, item => String(item).indexOf("QQuickAbstractButton") === 0); }
        function buttonLabelled(f, label) { return descendant(f, item => item.button !== undefined && item.label === label && item.visible); }
        // The tool row places a button it shows again at its next polish.
        function press(f, label) {
            const slot = buttonLabelled(f, label);
            waitForItemPolished(slot.parent);
            mouseMove(box(f), 4, 4);
            tryVerify(() => slot.button !== null);
            mouseClick(slot.button);
        }
        function arm() {
            box(field).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(field.capturing, true);
        }

        function test_tab_reaches_the_box_once() {
            keyClick(Qt.Key_Tab);
            verify(box(field).activeFocus);
            keyClick(Qt.Key_Tab);
            verify(!box(field).activeFocus);
        }

        function test_idle_tools_build_on_hover_and_release_on_hide() {
            const keyboard = buttonLabelled(field, "Type the keys");
            const clear = buttonLabelled(field, "Remove shortcut");
            const tools = keyboard.parent;
            compare(tools.opacity, 0, "an idle row shows its keys alone");
            compare(keyboard.button, null);
            compare(clear.button, null);
            verify(waitForPolish(root.Window.window));
            const width = box(field).width;
            mouseMove(box(field), 4, 4);
            tryVerify(() => keyboard.button !== null && clear.button !== null);
            compare(tools.opacity, 1);
            verify(waitForPolish(root.Window.window));
            compare(keyboard.button.tooltip, "Type the keys");
            compare(clear.button.tooltip, "Remove shortcut");
            compare(box(field).width, width);
            waitForItemPolished(keyboard.parent);
            mouseClick(keyboard.button);
            compare(field.typing, true);
            column.visible = false;
            tryCompare(keyboard, "button", null);
            tryCompare(clear, "button", null);
            compare(field.typing, true);
        }

        function test_forward_tab_activates_the_real_keyboard_button() {
            const keyboard = buttonLabelled(field, "Type the keys");
            keyClick(Qt.Key_Tab);
            verify(box(field).activeFocus);
            keyClick(Qt.Key_Tab);
            verify(keyboard.button !== null && keyboard.button.activeFocus);
            keyClick(Qt.Key_Return);
            compare(field.typing, true);
            verify(descendant(field, item => item.escapeReverts === true).activeFocus);
        }

        function test_reverse_tab_builds_clear_then_reaches_typed_editing() {
            const clear = buttonLabelled(pair, "Remove Right Alt");
            const keyboard = buttonLabelled(pair, "Type the keys");
            after.forceActiveFocus(Qt.TabFocusReason);
            compare(clear.button, null);
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            verify(clear.button !== null && clear.button.activeFocus);
            keyClick(Qt.Key_Return);
            compare(JSON.stringify(root.events), '["cleared 0"]');
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            verify(keyboard.button !== null && keyboard.button.activeFocus);
            keyClick(Qt.Key_Return);
            compare(pair.typing, true);
        }

        function test_a_read_only_field_takes_no_focus_and_asks_nothing() {
            compare(box(readOnly).focusPolicy, Qt.NoFocus);
            mouseClick(box(readOnly));
            compare(JSON.stringify(capture.calls), "[]");
            compare(buttonLabelled(readOnly, "Remove shortcut"), null);
        }

        function test_unbound_keeps_the_bound_box_width_and_clear_slot() {
            const width = box(field).width;
            field.keys = [];
            waitForItemPolished(box(field).parent);
            compare(box(field).width, width);
            const clear = buttonLabelled(field, "Remove shortcut");
            verify(clear !== null && clear.visible);
            compare(clear.enabled, false);
            compare(clear.opacity, 0);
            field.keys = ["SUPER+M"];
        }

        function test_unbound_uses_chip_text_size_and_placeholder_colour() {
            field.keys = [];
            const prompt = displayedTextItems(field).find(item => displayedText(item) === "None") || null;
            verify(prompt !== null);
            compare(prompt.font.pixelSize, Theme.text.kbd.size);
            compare(prompt.color, Qt.color(Theme.textField.placeholder));
            field.keys = ["SUPER+M"];
        }

        function test_idle_caps_show_the_key() {
            compare(JSON.stringify(field.caps), '["SUPER","M"]');
        }

        function test_return_space_enter_and_click_begin() {
            const keyboard = buttonLabelled(field, "Type the keys");
            waitForItemPolished(keyboard.parent);
            mouseMove(keyboard);
            tryVerify(() => keyboard.button !== null);
            keyboard.button.forceActiveFocus(Qt.TabFocusReason);
            before.forceActiveFocus(Qt.TabFocusReason);
            for (const start of [
                { name: "Return", activate: () => keyClick(Qt.Key_Return) },
                { name: "Space", activate: () => keyClick(Qt.Key_Space) },
                { name: "Enter", activate: () => keyClick(Qt.Key_Enter) },
                { name: "click", activate: () => mouseClick(box(field)) }
            ]) {
                capture.holder = null;
                capture.calls = [];
                // A FocusScope restores its last focused child, which can
                // be a deferred tool. This case activates the capture box.
                // https://doc.qt.io/qt-6.8/qtquick-input-focus.html
                box(field).forceActiveFocus(Qt.TabFocusReason);
                verify(box(field).activeFocus);
                waitForItemPolished(box(field).parent);
                start.activate();
                compare(JSON.stringify(capture.calls), '["begin"]', start.name);
                compare(field.capturing, true, start.name);
            }
        }

        function test_a_combo_commits_the_judged_key() {
            for (const row of [
                { key: Qt.Key_Space, modifiers: Qt.MetaModifier, want: "SUPER+SPACE" },
                { key: Qt.Key_T, modifiers: Qt.ControlModifier | Qt.AltModifier, want: "CTRL+ALT+T" },
                { key: Qt.Key_F5, modifiers: Qt.NoModifier, want: "F5" }
            ]) {
                root.events = [];
                capture.calls = [];
                arm();
                keyClick(row.key, row.modifiers);
                compare(JSON.stringify(root.events), JSON.stringify(["committed " + row.want]));
                compare(JSON.stringify(capture.calls), '["begin","end commit"]');
                compare(field.capturing, false);
            }
        }

        function test_held_modifiers_show_as_caps() {
            arm();
            keyPress(Qt.Key_Meta);
            keyPress(Qt.Key_Control, Qt.MetaModifier);
            compare(JSON.stringify(field.caps), '["SUPER","CTRL"]');
            // QtTest releases every modifier its mask names, so each
            // release names none.
            keyRelease(Qt.Key_Control);
            compare(JSON.stringify(field.caps), '["SUPER"]');
            keyRelease(Qt.Key_Meta);
            compare(JSON.stringify(field.caps), "[]");
            compare(JSON.stringify(root.events), "[]");
        }

        function test_escape_cancels() {
            arm();
            keyClick(Qt.Key_Escape);
            compare(JSON.stringify(capture.calls), '["begin","end cancel"]');
            compare(JSON.stringify(root.events), "[]");
            compare(JSON.stringify(field.caps), '["SUPER","M"]');
        }

        function test_a_focus_loss_cancels() {
            arm();
            after.forceActiveFocus(Qt.TabFocusReason);
            compare(JSON.stringify(capture.calls), '["begin","end focus"]');
            compare(JSON.stringify(root.events), "[]");
        }

        function test_an_unnamed_key_keeps_capturing() {
            arm();
            keyClick(Qt.Key_Exclam, Qt.ShiftModifier);
            compare(field.capturing, true);
            verify(field.notice !== "");
            compare(JSON.stringify(root.events), "[]");
        }

        function test_a_capture_owned_elsewhere_ends_the_field() {
            arm();
            capture.holder = before;
            compare(field.capturing, false);
            keyClick(Qt.Key_K, Qt.MetaModifier);
            compare(JSON.stringify(root.events), "[]");
        }

        function test_no_capture_asks_nothing() {
            field.capture = null;
            field.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(field.capturing, false);
            compare(JSON.stringify(capture.calls), "[]");
        }

        function test_typing_sends_the_text_and_escape_goes_back() {
            press(field, "Type the keys");
            compare(field.typing, true);
            for (const c of "SUPER+K") keyClick(c);
            keyClick(Qt.Key_Return);
            compare(field.typing, false);
            compare(JSON.stringify(root.events), '["typed SUPER+K"]');
            verify(box(field).activeFocus);
            press(field, "Type the keys");
            keyClick(Qt.Key_End);
            keyClick("X");
            keyClick(Qt.Key_Escape);
            compare(field.typing, true, "the first Escape restores the key in effect");
            compare(descendant(field, item => item.escapeReverts === true).text, field.key);
            keyClick(Qt.Key_Escape);
            compare(field.typing, false, "the next Escape goes back to the box");
            verify(box(field).activeFocus);
            compare(JSON.stringify(root.events), '["typed SUPER+K"]');
        }

        // A typed key waits for its owner: a loss of focus leaves the entry
        // open and sends nothing, `edited` follows the text against the key
        // in effect, and `acceptTyped` from elsewhere sends the text, closes
        // the entry and leaves the keyboard where it is, with the box as
        // the field's focus.
        function test_a_typed_key_waits_for_its_owner() {
            press(field, "Type the keys");
            compare(field.edited, false, "the key in effect is no edit");
            for (const c of "SUPER+K") keyClick(c);
            compare(field.edited, true);
            after.forceActiveFocus(Qt.TabFocusReason);
            compare(field.typing, true, "a loss of focus leaves the entry open");
            compare(field.edited, true);
            compare(JSON.stringify(root.events), "[]");
            field.acceptTyped();
            compare(JSON.stringify(root.events), '["typed SUPER+K"]');
            compare(field.typing, false);
            compare(field.edited, false);
            verify(after.activeFocus, "the keyboard stays where it was");
            field.forceActiveFocus(Qt.TabFocusReason);
            verify(box(field).activeFocus, "the box is the field's focus");
        }

        // A hidden ancestor, as a tab page that is not shown is to its
        // fields, closes no entry and drops no edit.
        function test_a_typed_key_outlives_a_hidden_ancestor() {
            field.startTyping();
            for (const c of "SUPER+K") keyClick(c);
            column.visible = false;
            compare(field.typing, true);
            compare(field.edited, true);
            column.visible = true;
            const entry = descendant(field, item => item.escapeReverts === true);
            compare(entry.visible, true, "the entry draws again");
            compare(entry.text, "SUPER+K");
        }

        function test_the_entry_opens_on_a_text_its_owner_hands_back() {
            field.startTyping("SUPER+");
            compare(field.typing, true);
            const entry = descendant(field, item => item.escapeReverts === true);
            compare(entry.text, "SUPER+");
            compare(entry.selectedText, "SUPER+");
            compare(field.edited, true);
            verify(entry.activeFocus);
        }

        function test_a_focus_preview_draws_the_ring() {
            const ring = descendant(box(field), item => item.ringColor !== undefined);
            compare(ring.visible, false);
            field.focusPreview = true;
            compare(ring.visible, true);
            field.focusPreview = false;
        }

        function test_escape_on_the_idle_box_goes_on_up() {
            box(field).forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Escape);
            compare(root.escapes, 1);
        }

        function test_typing_ends_a_capture() {
            arm();
            press(field, "Type the keys");
            compare(field.capturing, false);
            compare(JSON.stringify(capture.calls), '["begin","end focus"]');
            compare(field.typing, true);
        }

        function test_clear_unbinds() {
            press(field, "Remove shortcut");
            compare(JSON.stringify(root.events), '["cleared"]');
        }

        function test_the_key_in_effect_changes_nothing() {
            arm();
            keyClick(Qt.Key_M, Qt.MetaModifier);
            compare(JSON.stringify(capture.calls), '["begin","end commit"]');
            compare(JSON.stringify(root.events), "[]");
        }

        function test_a_bare_text_key_keeps_capturing() {
            for (const row of [{ key: Qt.Key_T, modifiers: Qt.NoModifier }, { key: Qt.Key_T, modifiers: Qt.ShiftModifier }, { key: Qt.Key_Space, modifiers: Qt.NoModifier }, { key: Qt.Key_Backspace, modifiers: Qt.NoModifier }]) {
                capture.holder = null;
                field.notice = "";
                arm();
                keyClick(row.key, row.modifiers);
                compare(field.capturing, true);
                verify(field.notice.indexOf("Hold Super, Ctrl or Alt") === 0, field.notice);
                compare(JSON.stringify(root.events), "[]");
            }
        }

        function test_tab_and_shift_tab_end_the_capture_and_move_on() {
            const b = box(field);
            const next = b.nextItemInFocusChain(true);
            const previous = b.nextItemInFocusChain(false);
            arm();
            keyClick(Qt.Key_Tab);
            compare(JSON.stringify(capture.calls), '["begin","end tab"]');
            verify(next.activeFocus, "Tab moves to the next item in the focus chain");
            capture.calls = [];
            arm();
            keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            compare(JSON.stringify(capture.calls), '["begin","end tab"]');
            verify(previous.activeFocus, "Shift+Tab moves to the item before");
            compare(JSON.stringify(root.events), "[]");
        }

        function test_a_combo_with_tab_is_captured() {
            arm();
            keyClick(Qt.Key_Tab, Qt.AltModifier);
            compare(JSON.stringify(root.events), '["committed ALT+TAB"]');
        }

        function test_a_held_key_repeat_does_nothing() {
            arm();
            const repeat = { key: Qt.Key_Return, modifiers: Qt.NoModifier, isAutoRepeat: true, accepted: false };
            field.pressed(repeat);
            compare(repeat.accepted, true);
            compare(field.capturing, true);
            compare(field.notice, "");
            compare(JSON.stringify(root.events), "[]");
        }

        function test_a_refused_pass_through_is_named() {
            arm();
            capture.failed = true;
            verify(field.hint.indexOf("Hyprland's own shortcuts still run") === 0, field.hint);
            const shown = displayedTextItems(field).find(item => displayedText(item) === field.hint) || null;
            verify(shown !== null);
            compare(Qt.colorEqual(shown.color, Theme.color.danger), true);
            keyClick(Qt.Key_Escape);
            compare(field.hint, "");
        }

        // A capture Hyprland ends on its timeout leaves no message, and none
        // comes back when the field is hidden and shown again, as a page left
        // for the list and opened again is.
        function test_a_timeout_leaves_no_message() {
            arm();
            capture.ended = { item: field, reason: "timeout" };
            capture.holder = null;
            compare(field.capturing, false);
            compare(field.hint, "");
            column.visible = false;
            column.visible = true;
            compare(field.hint, "");
            compare(JSON.stringify(field.caps), '["SUPER","M"]');
        }

        // The count starts when the capture reports Hyprland's submap
        // current, ticks each second, keeps its time over a click while the
        // field listens, takes no width from the box and goes with the
        // capture. The tick is a real one-second timer: the case claims its
        // wiring, not its accuracy.
        function test_listening_counts_down_from_the_pass_through() {
            const b = box(field);
            const width = b.width;
            const count = () => descendant(field, item => item.objectName === "listeningCountdown");
            arm();
            compare(count().visible, false, "no count before Hyprland passes the keys");
            capture.passthrough = true;
            compare(count().visible, true);
            compare(count().text, "10 s");
            verify(waitForPolish(root.Window.window));
            compare(b.width, width, "the count widens no box");
            tryCompare(count(), "text", "9 s", 2500);
            mouseClick(b);
            compare(field.capturing, true);
            compare(JSON.stringify(capture.calls), '["begin","begin"]');
            compare(count().text, "9 s", "a click while listening restarts no count");
            keyClick(Qt.Key_Escape);
            compare(count().visible, false);
        }

        // A notice goes when the focus leaves the field and when the field
        // is hidden while another item holds the focus.
        function test_a_notice_leaves_with_the_focus_and_the_field() {
            arm();
            keyClick(Qt.Key_T);
            verify(field.notice !== "");
            after.forceActiveFocus(Qt.TabFocusReason);
            compare(field.notice, "");
            compare(field.hint, "");
            field.notice = "This key has no name here; type it with the keyboard button.";
            column.visible = false;
            compare(field.notice, "");
        }

        function tool(f, iconName) { return descendant(f, item => item.button !== undefined && item.iconName === iconName); }
        function slotX(item) { return item.mapToItem(root, 0, 0).x; }

        // The keyboard keeps its place, checked, while the entry is open,
        // and a second press closes the entry; the clear button keeps its
        // place, hidden, and the entry takes the box's width.
        function test_the_tools_keep_their_places_while_typing() {
            const keyboard = tool(field, "keyboard");
            const clear = tool(field, "x");
            verify(waitForPolish(root.Window.window));
            const at = [slotX(keyboard), slotX(clear)];
            const width = box(field).width;
            compare(clear.opacity, 1);
            press(field, "Type the keys");
            compare(field.typing, true);
            verify(waitForPolish(root.Window.window));
            compare(keyboard.visible, true, "the keyboard keeps its slot");
            compare(keyboard.checked, true);
            compare(JSON.stringify([slotX(keyboard), slotX(clear)]), JSON.stringify(at));
            compare(clear.opacity, 0, "no unbind while the entry is open");
            compare(clear.enabled, false);
            compare(descendant(field, item => item.escapeReverts === true).width, width);
            for (const c of "SUPER+K") keyClick(c);
            press(field, "Type the keys");
            compare(field.typing, false, "a second press closes the entry");
            compare(JSON.stringify(root.events), "[]", "and drops the typed text");
            compare(keyboard.checked, false);
            compare(clear.opacity, 1);
        }

        // An open entry keeps the tools shown, the keyboard checked, while
        // the field has no focus and no pointer.
        function test_an_idle_open_entry_keeps_the_keyboard_checked() {
            const keyboard = tool(field, "keyboard");
            field.startTyping();
            after.forceActiveFocus(Qt.TabFocusReason);
            mouseMove(before);
            compare(keyboard.parent.opacity, 1);
            compare(keyboard.button.checked, true);
            field.stopTyping();
            tryCompare(keyboard, "button", null);
            compare(keyboard.parent.opacity, 0);
        }

        // The row around the field, and the keyboard focus in it, show the
        // tools too, and Tab reaches each of them from an idle row.
        function test_the_row_and_the_keyboard_show_the_tools() {
            const tools = tool(field, "keyboard").parent;
            field.pointed = true;
            compare(tools.opacity, 1);
            field.pointed = false;
            compare(tools.opacity, 0);
            before.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Tab);
            compare([box(field).activeFocus, tools.opacity], [true, 1]);
            for (const icon of ["keyboard", "x"]) {
                keyClick(Qt.Key_Tab);
                compare(tool(field, icon).button.activeFocus, true, "Tab reaches " + icon);
            }
            field.editable = false;
            compare(tools.opacity, 0, "a read-only field offers no tool");
            field.editable = true;
        }

        // A new alternative's edit ends with a capture Hyprland ends, so the
        // clear button follows the keys shown; a move to the keyboard keeps
        // it, so the new alternative can be typed.
        function test_a_new_alternative_follows_how_its_capture_ends() {
            const clear = tool(pair, "x");
            // [why, end the capture, still adding]
            for (const [why, end, adding] of [
                ["a timeout", () => { capture.ended = { item: pair, reason: "timeout" }; capture.holder = null; }, false],
                ["Hyprland", () => { capture.ended = { item: pair, reason: "compositor" }; capture.holder = null; }, false],
                ["the keyboard", () => press(pair, "Type the keys"), true]
            ]) {
                pair.stopTyping();
                pair.add();
                compare(pair.capturing, true, why);
                compare(clear.opacity, 0, why + ": no unbind for the new alternative");
                end();
                compare(pair.capturing, false, why);
                compare(pair.adding, adding, why);
                compare(pair.editing, adding ? 2 : 1, why);
                if (!adding) compare(clear.opacity, 1, why + ": the keys shown can be removed");
            }
        }

        // Under a pill theme the first cap starts past the inset, by
        // Theme.controlPadding, so it clears the drawn corner.
        function test_the_caps_clear_a_rounded_corner() {
            compare(UnitTheme.override({ radius: { control: 4096 } }), "ok");
            const b = box(field);
            tryVerify(() => b.leftPadding > field.inset, 1000, "padding " + b.leftPadding);
            compare(b.leftPadding, field.sidePadding);
            compare(b.rightPadding, field.endPadding);
            const cap = descendant(b, item => item.text === "Super" && item.radius !== undefined);
            compare(cap.mapToItem(b, 0, 0).x, b.leftPadding);
        }

        function test_a_bind_field_draws_its_capture_hint() {
            compare(bound.conflict, "Also used by your other shortcuts.");
            compare(asker.log.asked[asker.log.asked.length - 1], "SUPER+L vgs.lock lock");
            bound.keys = [];
            compare(bound.conflict, "");
            bound.keys = ["SUPER+L"];
            compare(bound.conflict, "Also used by your other shortcuts.");
            compare(field.conflict, "");
        }

        function test_a_conflict_is_a_hint_that_blocks_nothing() {
            field.conflict = "Also bound to Launcher (toggle).";
            const hint = displayedTextItems(field).find(item => displayedText(item) === field.conflict) || null;
            verify(hint !== null);
            compare(Qt.colorEqual(hint.color, Theme.color.warning), true);
            arm();
            keyClick(Qt.Key_Space, Qt.MetaModifier);
            compare(JSON.stringify(root.events), '["committed SUPER+SPACE"]');
        }

        // The groups the box draws, each with its caps, and the separators
        // between them that are shown.
        function groupCaps(f) { return descendants(box(f)).filter(item => String(item).indexOf("KeyCaps") === 0 && item.visible).map(item => item.caps.join("+")); }
        function separators(f) { return descendants(box(f)).filter(item => item.objectName === "alternativeSeparator" && item.visible).length; }
        function descendants(f) {
            const found = [f];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children || []) found.push(child);
            return found;
        }

        function test_alternatives_draw_apart_with_a_separator_between() {
            compare(JSON.stringify(groupCaps(pair)), JSON.stringify(["Right Alt", "Right Ctrl"]));
            compare(separators(pair), 1);
            compare(JSON.stringify(groupCaps(field)), JSON.stringify(["Super+M"]));
            compare(separators(field), 0, "one key draws no separator");
        }

        // A bound key is the field's value, so each cap draws in body ink.
        // The edited alternative's selection mark shows through the
        // translucent cap fill; there its key keeps the text floor on that
        // composed ground, and leaving the field restores the body ink.
        function test_bound_keys_read_on_the_field_and_its_selection_mark() {
            compare(UnitTheme.override({ scheme: { mode: "dark" }, color: { text: "#d0d0d0", selection: "#c8c8c8" } }), "ok");
            const keyName = cap => cap.children[0];
            for (const cap of caps(pair)) {
                compare(keyName(cap).role, "kbd", "a bound key draws in the chrome key role");
                compare(keyName(cap).color, Qt.color(Theme.color.text), "a bound key draws in body ink");
            }
            const over = (fill, base) => Qt.rgba(base.r + (fill.r - base.r) * fill.a, base.g + (fill.g - base.g) * fill.a, base.b + (fill.b - base.b) * fill.a, 1);
            const ground = over(Qt.color(Theme.kbd.background), over(Qt.color(Theme.color.selection), Qt.color(Theme.textField.background)));
            verify(Theme.contrastRatio(Qt.color(Theme.color.text), ground) < 4.5, "body ink alone fails this fixture's selection mark");
            box(pair).forceActiveFocus(Qt.TabFocusReason);
            compare(pair.editing, 0);
            const mark = descendants(box(pair)).find(item => item.visible && String(item).indexOf("QQuickRectangle") === 0 && Qt.colorEqual(item.color, Theme.color.selection));
            verify(mark !== undefined, "the edited alternative shows its selection mark");
            const marked = caps(pair).filter(cap => inside(rect(cap, mark), mark));
            const plain = caps(pair).filter(cap => !inside(rect(cap, mark), mark));
            verify(marked.length > 0 && plain.length > 0, "the fixture draws keys on and off the mark");
            for (const cap of marked) verify(Theme.contrastRatio(keyName(cap).color, ground) >= 4.5, "a key on the selection mark reads " + Theme.contrastRatio(keyName(cap).color, ground));
            for (const cap of plain) compare(keyName(cap).color, Qt.color(Theme.color.text), "a key off the mark keeps body ink");
            before.forceActiveFocus(Qt.TabFocusReason);
            for (const cap of marked) tryCompare(keyName(cap), "color", Qt.color(Theme.color.text));
        }

        function test_a_chord_and_a_pair_keep_their_caps_on_one_line_data() {
            return [
                { tag: "four caps", keys: ["SUPER+CTRL+SHIFT+Y"], count: 4 },
                { tag: "two alternatives", keys: ["code:108", "code:105"], count: 2 }
            ];
        }
        function test_a_chord_and_a_pair_keep_their_caps_on_one_line(data) {
            pair.width = Theme.field.maxWidth;
            pair.keys = data.keys;
            const b = box(pair);
            const tools = tool(pair, "keyboard").parent;
            const oneLine = () => {
                const shown = caps(pair);
                compare(shown.length, data.count);
                compare(b.height, Theme.textField.height);
                for (const cap of shown) {
                    compare(rect(cap, b).top, rect(shown[0], b).top);
                    verify(inside(rect(cap, b), b));
                }
                const separator = descendants(b).find(item => item.objectName === "alternativeSeparator" && item.visible);
                if (data.keys.length === 2) {
                    verify(separator !== undefined);
                    verify(rect(separator, b).left >= rect(shown[0], b).right);
                    verify(rect(separator, b).right <= rect(shown[1], b).left);
                }
            };
            verify(waitForPolish(root.Window.window));
            oneLine();
            // At the width of the keys plus their insets the tools must
            // move below, even when a shorter chord leaves them room at 240.
            pair.width = Math.ceil(pair.keyMeasures.together + 2 * pair.sidePadding);
            tryCompare(pair, "toolsBelow", true);
            verify(waitForPolish(root.Window.window));
            compare(tools.opacity, 0);
            compare(pair.height, b.height, "hidden tools take no line");
            oneLine();
            pair.pointed = true;
            tryVerify(() => pair.height > b.height && rect(tools, b).top >= b.height);
            compare(tools.opacity, 1);
            oneLine();
            pair.pointed = false;
            tryCompare(pair, "height", b.height);
            b.forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => pair.height > b.height && rect(tools, b).top >= b.height);
            oneLine();
            keyClick(Qt.Key_Tab);
            verify(tool(pair, "keyboard").button.activeFocus);
        }

        function test_resolving_physical_keys_releases_the_guidance_room() {
            pair.width = Theme.field.maxWidth;
            const b = box(pair);
            verify(waitForPolish(root.Window.window));
            const height = b.height;
            const names = ShortcutLabels.names;
            ShortcutLabels.names = ShortcutLabels.symbolNames;
            tryVerify(() => descendants(b).some(item => item.linked === true && item.visible));
            verify(waitForPolish(root.Window.window));
            ShortcutLabels.names = names;
            tryCompare(b, "height", height);
            compare(JSON.stringify(groupCaps(pair)), JSON.stringify(["Right Alt", "Right Ctrl"]));
        }

        function test_the_box_grows_to_hold_every_alternative() {
            const b = box(pair);
            const oneLine = b.height;
            pair.keys = ["SUPER+CTRL+SHIFT+F1", "SUPER+CTRL+SHIFT+F2", "SUPER+CTRL+SHIFT+F3", "SUPER+CTRL+SHIFT+F4"];
            pair.width = Theme.size.panel.sm / 2;
            tryVerify(() => b.height > oneLine, 1000, "the box takes a second line");
            const caps = descendants(b).filter(item => String(item).indexOf("KeyCaps") === 0 && item.visible);
            compare(caps.length, 4);
            for (const each of caps) {
                const at = each.mapToItem(b, 0, 0);
                verify(at.y >= 0 && at.y + each.height <= b.height, "every alternative sits inside the border");
            }
        }

        function caps(f) { return descendants(box(f)).filter(item => String(item).indexOf("Kbd") === 0 && item.visible); }
        function rect(item, to) {
            const at = item.mapToItem(to, 0, 0);
            return { left: at.x, top: at.y, right: at.x + item.width, bottom: at.y + item.height };
        }
        function inside(r, b) { return r.left >= 0 && r.top >= 0 && r.right <= b.width && r.bottom <= b.height; }
        function overlaps(a, c) { return a.left < c.right && c.left < a.right && a.top < c.bottom && c.top < a.bottom; }
        function narrowPair() {
            narrow.keys = ["SUPER+SPACE", "CTRL+ALT+K"];
            narrow.pointed = true;
            narrow.width = Theme.size.panel.sm / 2;
            // Row places changed children during polish, after this script.
            // https://doc.qt.io/qt-6/qml-qttest-testcase.html#waitForPolish-method
            verify(waitForPolish(root.Window.window));
            compare(caps(narrow).length, 5);
        }

        // Caps wrap inside the box and leave the tools their room: at the
        // box's trailing end where both fit, and on a line under it where
        // they do not, so no tool covers a key.
        function test_the_keys_leave_the_tools_their_room_data() {
            return [{ tag: "inside", width: Theme.field.maxWidth, below: false }, { tag: "below", width: Theme.size.panel.sm / 2, below: true }];
        }
        function test_the_keys_leave_the_tools_their_room(data) {
            narrowPair();
            narrow.width = data.width;
            const b = box(narrow);
            verify(waitForPolish(root.Window.window));
            compare(b.width, narrow.width, "the visible box takes the allocation");
            compare(narrow.toolsBelow, data.below);
            tryVerify(() => caps(narrow).every(cap => inside(rect(cap, b), b)), 1000, "a cap lies outside the box " + b.width + " wide");
            const tools = ["Type the keys", "Remove Super+Space"].map(label => rect(buttonLabelled(narrow, label), b));
            for (const at of tools) {
                if (data.below) verify(at.top >= b.height && at.right <= b.width);
                else verify(inside(at, b) && Math.abs((at.top + at.bottom - b.height) / 2) <= 1);
                verify(caps(narrow).every(cap => rect(cap, b).right <= at.left || rect(cap, b).bottom <= at.top), "a tool covers a key");
            }
            if (!data.below) compare(b.width - tools[1].right, (Theme.textField.height - Theme.size.control.sm) / 2, "as far from the end as from the top");
        }

        function test_one_long_chord_wraps_between_caps_inside_its_allocation() {
            narrow.keys = ["SUPER+CTRL+ALT+SHIFT+PAGEDOWN"];
            narrow.width = Theme.field.minWidth;
            const b = box(narrow);
            tryCompare(b, "width", Theme.field.minWidth);
            tryVerify(() => b.height > Theme.textField.height);
            tryVerify(() => caps(narrow).length >= 5 && caps(narrow).every(cap => inside(rect(cap, b), b)));
        }

        // The Space cap and a plain letter's cap each draw their name with
        // no button drawn over it.
        function test_no_button_draws_over_a_cap() {
            narrowPair();
            const b = box(narrow);
            const named = caps(narrow).filter(cap => cap.text === "Space" || cap.text === "K");
            compare(named.length, 2);
            const tools = ["Type the keys", "Remove Super+Space"].map(label => buttonLabelled(narrow, label));
            tryVerify(() => named.every(cap => tools.every(tool => !overlaps(rect(cap, b), rect(tool, b)))), 1000, "a button lies over a cap");
        }

        // A cap's left edge stands as far from the border as its top, on one
        // line and on several.
        function test_a_cap_stands_as_far_from_the_left_border_as_from_the_top() {
            const one = rect(caps(field)[0], box(field));
            verify(one.top > 0, "the cap touches the border");
            compare(one.left, one.top);
            narrow.keys = ["SUPER+CTRL+SHIFT+F1", "SUPER+CTRL+SHIFT+F2", "SUPER+CTRL+SHIFT+F3"];
            narrow.width = Theme.size.panel.sm;
            const b = box(narrow);
            tryVerify(() => b.height > Theme.textField.height, 1000, "the box takes a second line");
            waitForItemPolished(b.contentItem.children[0]);
            const first = rect(caps(narrow)[0], b);
            compare(first.left, first.top);
        }

        function test_arrows_pick_the_alternative_delete_and_a_combo_edit() {
            box(pair).forceActiveFocus(Qt.TabFocusReason);
            compare(pair.editing, 0);
            keyClick(Qt.Key_Right);
            compare(pair.editing, 1);
            compare(pair.key, "code:105");
            keyClick(Qt.Key_Delete);
            keyClick(Qt.Key_Left);
            compare(pair.editing, 0);
            keyClick(Qt.Key_Return);
            compare(pair.capturing, true);
            keyClick(Qt.Key_K, Qt.MetaModifier);
            compare(JSON.stringify(root.events), JSON.stringify(["cleared 1", "committed SUPER+K 0"]));
        }

        function test_a_click_edits_the_alternative_under_it_data() {
            const rows = [];
            for (const wrapped of [false, true])
                for (const index of [0, 1])
                    for (const edge of ["first", "last"])
                        rows.push({ tag: (wrapped ? "wrapped" : "single") + "-" + index + "-" + edge, wrapped: wrapped, index: index, edge: edge, incident: false });
            for (const index of [0, 1])
                rows.push({tag: "incident-" + index, wrapped: true, index: index, edge: "group", incident: true});
            return rows;
        }

        function test_a_click_edits_the_alternative_under_it(data) {
            pair.keys = data.incident ? ["code:108", "code:105"] : data.wrapped ? ["SUPER+CTRL+SHIFT+F1", "SUPER+CTRL+SHIFT+F2"] : ["SUPER+K", "CTRL+L"];
            pair.width = data.wrapped && !data.incident ? Theme.size.panel.sm / 2 : column.width;
            pair.current = 1 - data.index;
            verify(waitForPolish(root.Window.window));
            const groups = descendants(box(pair)).filter(item => String(item).indexOf("KeyCaps") === 0 && item.visible);
            compare(groups[data.index].shortcut, pair.keys[data.index]);
            const first = rect(groups[0], box(pair));
            const second = rect(groups[1], box(pair));
            if (!data.incident)
                compare(second.top > first.bottom, data.wrapped, "the fixture draws the requested line arrangement");
            const drawn = groups[data.index].children.filter(item => String(item).indexOf("Kbd") === 0 && item.visible);
            verify(drawn.length > 0);
            // Click an actual drawn key, not traversal order or blank space.
            mouseClick(data.edge === "group" ? groups[data.index] : data.edge === "first" ? drawn[0] : drawn[drawn.length - 1]);
            compare(pair.capturing, true);
            compare(pair.editing, data.index);
            keyClick(Qt.Key_Z, Qt.MetaModifier);
            compare(JSON.stringify(root.events), JSON.stringify(["committed SUPER+Z " + data.index]));
        }

        function test_fallback_settings_activation_does_not_start_capture_data() {
            return [{tag: "first", index: 0}, {tag: "second", index: 1}];
        }

        function test_fallback_settings_activation_does_not_start_capture(data) {
            pair.keys = data.index === 0 ? ["SUPER+code:97", "CTRL+L"] : ["CTRL+L", "SUPER+code:97"];
            verify(waitForPolish(root.Window.window));
            const link = descendants(box(pair)).find(item => item.linked === true && item.linkBox !== undefined);
            verify(link !== undefined);
            mouseClick(link, link.linkBox.x + link.linkBox.width / 2, link.linkBox.y + link.linkBox.height / 2);
            compare(JSON.stringify(root.pages), '[["vgs.settings",""]]');
            compare(pair.capturing, false);
            compare(capture.calls.length, 0);
            link.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(JSON.stringify(root.pages), '[["vgs.settings",""],["vgs.settings",""]]');
            compare(pair.capturing, false);
            compare(capture.calls.length, 0);
        }

        function test_add_edits_a_new_alternative_after_the_last() {
            pair.add();
            compare(pair.capturing, true);
            compare(pair.editing, 2);
            compare(separators(pair), 2, "the new alternative draws while it listens");
            keyClick(Qt.Key_K, Qt.MetaModifier);
            compare(JSON.stringify(root.events), JSON.stringify(["committed SUPER+K 2"]));
            pair.add();
            keyClick(Qt.Key_Escape);
            compare(pair.capturing, false);
            compare(pair.editing, 1, "a cancelled new alternative leaves the last one edited");
        }

        function test_the_hint_names_the_alternative_another_holder_asks_for() {
            compare(pickyBound.found.key, "code:105");
            compare(pickyBound.conflict, "Also used by your other shortcuts.");
            pickyBound.keys = ["code:108"];
            compare(pickyBound.found.key, "code:108");
            compare(pickyBound.conflict, "");
            pickyBound.keys = ["code:108", "code:105"];
        }
    }
}
