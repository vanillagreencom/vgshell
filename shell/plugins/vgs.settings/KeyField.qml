import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// One row of a plugin's Keys section, one per shortcut: the bind row of
// qs.Ui, which draws every alternative key of the shortcut in one field and
// sends a pressed or typed key and a removal, and two buttons of its own
// after the field's, each in its own place whether shown or not, the reset last, so a
// row whose keys are the manifest's leaves no gap between its icons: the
// add button, shown while the field can listen and the text entry is
// closed, edits a new alternative and listens for it; the reset button,
// shown while the keys in effect are not the manifest's, which its label
// names, closes the text entry and ends a capture, then sends
// undefined, which removes the shell.json entry so the manifest's key or
// list of keys applies and the field shows its keys at once. While a user
// Hyprland bind holds one of the keys, the conflict line under the field
// names the file and line that bind sits on, as a link that opens that line
// in the user's editor, and three buttons under that line resolve it in one
// click: Remove the Hyprland shortcut asks the page to confirm, then the key capture
// takes that line out of the user's file and reloads Hyprland, so the
// plugin's bind keeps the key; Pick another key starts a capture for that
// key; Keep the Hyprland shortcut removes that key from the shortcut, unbinding it when
// it was the only one, so the user's own bind keeps the key. After a
// removal the line under the field says which line went, and Undo puts it
// back. The field then shows what the configuration holds again. The
// removal's undo record lives in the key capture until the undo; a field
// destroyed before it, such as by closing Plugins, releases the record, and
// a removal that answers after the field is gone releases its own.
//
// A key typed as text waits in the text entry until it is saved: `edited`
// says the entry holds a key other than the one in effect, `save()` sends
// it as Enter there does and `discard()` drops it. The page tells the row
// through `settle(key, accepted)` whether the manager accepted the value
// it sent, and a refused key returns to the text entry of the alternative
// edited, so it stays an unsaved edit the user corrects: the key an edit
// of the field set, or a one-key value a caller sent itself, such as the
// page's key IPC. A refused removal, and a list a caller sent, open no
// entry, since no one key was asked for. `edits` is the
// page's set of unsaved edits (EditSet), which the row joins while edited
// and tells of each typed key the manager accepted; a pressed key is no
// edit, so the set hears of none.
BindField {
    id: root

    signal resetHolder(string id, string shortcut)
    signal openPage(string id, string tab)
    onHintPageActivated: (id, tab) => root.openPage(id, tab)

    property string liveReason: ""
    label: bind.description || bind.shortcut.replace(/[-_.]+/g, " ").replace(/^./, first => first.toUpperCase())
    property var edits: null
    readonly property bool edited: shortcutField.edited
    // The manifest's keys, from one key or a list.
    readonly property var defaultKeys: bind["default"] === null || bind["default"] === undefined ? []
        : typeof bind["default"] === "string" ? [bind["default"]] : Array.from(bind["default"])
    // The manifest's keys as running text spells them, such as
    // `Right Alt or Right Ctrl`.
    readonly property string defaultLabel: defaultKeys.map(key => ShortcutLabels.shortcutText(key).text).join(" or ")
    readonly property bool userHolds: found !== null && found.user === true
    readonly property var holderResets: found === null ? [] : (found.resolutions || []).filter(holder => holder.reset)
    readonly property var linkedHolder: found === null || userHolds ? null : (found.resolutions || []).find(holder => !holder.reset) || null
    // The one user line that binds the key as a whole `hl.bind` call, which
    // Remove the Hyprland shortcut takes out; null when there is none or more than one.
    readonly property var userLine: {
        const rows = found === null || !userHolds ? [] : (found.userBinds || []).filter(row => row.removable);
        return rows.length === 1 ? rows[0] : null;
    }
    // { token, place, line } of the line Remove the Hyprland shortcut took out, which
    // Undo puts back; null before a removal and after the undo. The
    // capture keeps the token's record until the undo or the field's
    // destruction releases it.
    property var removed: null
    // Plain state a removal's or an undo's reply reads: set when the field
    // is destroyed, so a reply that comes later touches no property of the
    // field, and a removal's releases its record.
    readonly property var life: ({ gone: false })
    property string problem: ""
    // The first user line holding the key, whose file and line the
    // conflict line cites as a link that opens it in the user's editor.
    readonly property var citedLine: found === null || !userHolds || !found.userBinds || found.userBinds.length === 0 ? null : found.userBinds[0]
    signal removalAsked(var row)
    signal lineAsked(var row)

    function save() { shortcutField.acceptTyped(); }
    function discard() { shortcutField.stopTyping(); }
    function settle(key, accepted) {
        sent.accepted = accepted;
        const asked = alternative === undefined ? key : alternative;
        if (!accepted && typeof asked === "string") shortcutField.startTyping(asked);
    }

    // Take ROW, the user line the page confirmed, out of its file.
    function removeLine(row) {
        problem = "";
        const keyCapture = capture;
        const life = root.life;
        keyCapture.removeUserBind(found.key, reply => {
            if (life.gone) {
                if (reply.ok) keyCapture.releaseUserBind(reply.token);
                return;
            }
            if (!reply.ok) {
                console.warn("settings: remove-bind " + reply.error);
                root.problem = bindFailure(reply.error, false);
                return;
            }
            root.removed = { token: reply.token, place: row.place, line: reply.line };
        });
    }

    function undoRemoval() {
        const token = removed.token;
        const life = root.life;
        problem = "";
        capture.restoreUserBind(token, reply => {
            if (life.gone) return;
            if (!reply.ok) {
                console.warn("settings: restore-bind " + reply.error);
                root.problem = bindFailure(reply.error, true);
                return;
            }
            root.removed = null;
        });
    }

    function bindFailure(error, restoring) {
        const failed = restoring ? "VGS could not put the line back. " : "VGS could not remove the line. ";
        if (error === "refused: user-bind=busy")
            return failed + "Another shortcut change is underway. Wait for it to finish and try again.";
        if (error.startsWith("refused: user-bind=no-undo "))
            return "Undo is no longer available. Put the shortcut back manually in your Hyprland config.";
        if (error.startsWith("refused: user-bind=unread "))
            return "VGS removed the line but could not read the instructions for Undo. To restore it, add the shortcut manually in your Hyprland config.";
        if (error.startsWith("refused: user-bind=no-plugin-key "))
            return failed + "The plugin no longer uses this key. Check its shortcuts in Keys.";
        if (error.startsWith("refused: user-bind=lines count="))
            return failed + (error.startsWith("refused: user-bind=lines count=0 ")
                ? "VGS found no removable line for this key." : "VGS found more than one removable line for this key.") + " Check your Hyprland config.";
        // The editor includes a file path before the refusal. Only use the fixed reason.
        if (error.startsWith("refused: hypr=user-bind path=")) {
            if (/ moved line=\d+ places=\d+$/.test(error))
                return failed + "VGS could not find the original spot. Restore the shortcut manually in your Hyprland config.";
            if (/ no-line line=\d+ lines=\d+$/.test(error))
                return failed + "That line is missing. Check your Hyprland config.";
            if (/ not-whole line=\d+ key=\S+$/.test(error))
                return failed + "The line no longer holds that shortcut on its own. Check your Hyprland config.";
            if (error.endsWith(" undo-unread") || / not-whole line=\d+$/.test(error))
                return failed + "VGS could not read the shortcut for Undo. Restore it manually in your Hyprland config.";
        }
        if (error.startsWith("refused: hypr=wiring-file-absent "))
            return failed + "The file is missing. Check your Hyprland config.";
        if (error.startsWith("refused: hypr=unreadable path="))
            return failed + "VGS could not read the file. Check that you can open it and try again.";
        if (error.startsWith("refused: hypr=unwritable path="))
            return failed + "VGS could not write to the file. Check that you can save changes to it and try again.";
        if (error.startsWith("refused: hypr=changed path="))
            return failed + "The file changed during the edit. Check your Hyprland config before trying again.";
        if (error.startsWith("refused: hypr=outside-config path="))
            return failed + "VGS treats this file as outside your Hyprland config. Edit the shortcut manually.";
        return failed + "VGS could not tell why. Check your Hyprland config before trying again.";
    }

    function pickAnotherKey() {
        shortcutField.forceActiveFocus(Qt.TabFocusReason);
        shortcutField.edit(keys.indexOf(found.key));
    }

    Component.onDestruction: {
        life.gone = true;
        if (removed !== null && capture !== null) capture.releaseUserBind(removed.token);
        if (edits !== null) edits.forget(root);
    }
    onEditedChanged: if (edits !== null) edits.track(root)
    onEditableChanged: if (!editable) discard()

    QtObject {
        id: sent
        // Whether the manager accepted the key the row sent last.
        property bool accepted: false
    }

    // BindField's own handler of `typed` is connected first, so the typed
    // key is sent and settled before this one runs.
    Connections {
        target: root.shortcutField
        function onTyped() { if (root.edits !== null && sent.accepted) root.edits.wrote(); }
    }

    hint: removed !== null ? "Removed line " + removed.line + " of " + removed.place : ""
    error: problem
    hintLink: citedLine === null || citedLine.config === "" ? "" : citedLine.place + " line " + citedLine.line
    onHintLinkActivated: if (citedLine !== null) lineAsked(citedLine)

    // Settings owns page navigation; other BindField consumers keep
    // the plain shared hint. BindField lends this target by alias.
    // https://doc.qt.io/qt-6/qml-qtqml-binding.html
    Binding {
        target: root.shortcutField
        property: "conflict"
        value: root.found === null ? "" : root.found.hint + (root.linkedHolder === null ? ""
            : " [Settings/Keys](page:" + root.linkedHolder.id + "/Settings/Keys)")
    }

    hintActions: [
        Repeater {
            model: ScriptModel {
                values: root.holderResets
            }
            RowAction {
                required property var modelData
                text: modelData.defaultKeys.length === 0 ? "Remove the shortcut of " + modelData.name
                    : "Reset " + modelData.name + " to " + modelData.defaultKeys.map(key => ShortcutLabels.shortcutText(key).text).join(" or ")
                visible: root.editable
                disabledReason: root.liveReason
                onClicked: root.resetHolder(modelData.id, modelData.shortcut)
            }
        },
        RowAction {
            objectName: "removeUserLine"
            text: "Remove the Hyprland shortcut"
            disabledReason: root.liveReason
            visible: root.editable && root.userLine !== null && root.removed === null
            onClicked: root.removalAsked(root.userLine)
        },
        RowAction {
            objectName: "pickAnotherKey"
            text: "Enter another shortcut"
            visible: root.editable && root.userHolds && root.capture !== null
            onClicked: root.pickAnotherKey()
        },
        RowAction {
            objectName: "useMyBinding"
            text: "Keep the Hyprland shortcut"
            visible: root.editable && root.userHolds
            onClicked: root.remove(root.keys.indexOf(root.found.key))
        },
        RowAction {
            objectName: "undoUserLine"
            text: "Undo"
            disabledReason: root.liveReason
            visible: root.editable && root.removed !== null
            onClicked: root.undoRemoval()
        }
    ]

    actions: [
        IconButton {
            iconName: "plus"
            label: "Add another key"
            size: "sm"
            visible: root.editable && root.capture !== null && !root.shortcutField.typing
            onClicked: root.shortcutField.add()
        },
        IconButton {
            iconName: "rotate-ccw"
            label: "Reset to " + PageReference.plain(root.defaultLabel)
            size: "sm"
            visible: root.editable && root.defaultKeys.length > 0 && JSON.stringify(root.keys) !== JSON.stringify(root.defaultKeys)
            onClicked: {
                root.shortcutField.cancel();
                root.shortcutField.stopTyping();
                root.applyKey(undefined);
            }
        }
    ]
}
