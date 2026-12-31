import QtQuick
import qs.Ui

// The one field a secret is typed into: a TextField that masks what it
// holds, unless `echo` is true while a login prompt asks for an answer it
// shows.
//
// `text` is read-only: code empties the field with clear() and fills it
// with insert(). A `validator`, an `inputMask`, a `maximumLength`, a
// `passwordMaskDelay` and `escapeReverts` do not belong on this field:
// scripts/check-password-fields.py refuses them.
TextField {
    id: root

    property bool echo: false
    // Qt emits textEdited before textChanged. `edits` moves with it, so a
    // handler of either signal reads the text as it now is.
    readonly property string text: {
        edits.count;
        return getText(0, length);
    }

    echoMode: echo ? TextInput.Normal : TextInput.Password
    // Each letter is masked at once.
    passwordMaskDelay: 0
    onTextEdited: edits.count += 1
    // An emptied field starts a new undo history: a changed maximumLength
    // drops the one before.
    onTextChanged: {
        if (text !== "") return;
        const longest = maximumLength;
        maximumLength = longest - 1;
        maximumLength = longest;
    }

    QtObject {
        id: edits
        property int count: 0
    }
}
