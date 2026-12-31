import QtQuick
import QtTest
import qs.Ui
import qs.Unit

// PasswordField on its own: its text is read-only, clear() empties it and
// insert() fills it, a handler of either text signal reads the text as it
// now is, each letter is masked at once unless `echo` is true, and an
// emptied field starts a new undo history.
Item {
    id: root
    width: 400
    height: 100

    property var edited: []

    PasswordField {
        id: field
        width: 300
        placeholderText: "Password"
        onTextEdited: root.edited = root.edited.concat([text])
    }

    UnitCase {
        name: "passwordfield"
        when: windowShown

        function init() {
            field.echo = false;
            field.clear();
            root.edited = [];
            field.forceActiveFocus();
        }

        function type(word) { for (const letter of word) keyClick(letter); }

        function test_clear_and_insert_write_the_text() {
            type("abc");
            let refused = false;
            try { field.text = "written"; } catch (error) { refused = true; }
            verify(refused, "the text is read-only");
            compare(field.text, "abc");
            field.clear();
            compare(field.text, "");
            field.insert(0, "xyz");
            compare([field.text, field.cursorPosition, field.displayText.length], ["xyz", 3, 3]);
        }

        function test_an_edit_reads_the_new_text() {
            type("ab");
            keyClick(Qt.Key_Backspace);
            compare(root.edited, ["a", "ab", "a"]);
        }

        function test_echo_and_a_new_undo_history() {
            compare([field.echoMode, field.passwordMaskDelay], [TextInput.Password, 0]);
            type("abc");
            keyClick(Qt.Key_Left);
            field.clear();
            field.echo = true;
            compare(field.echoMode, TextInput.Normal);
            keyClick(Qt.Key_Z, Qt.ControlModifier);
            compare(field.text, "");
            keyClick(Qt.Key_Z, Qt.ControlModifier | Qt.ShiftModifier);
            compare(field.text, "");
            type("shown");
            compare(field.displayText, "shown");
        }
    }
}
