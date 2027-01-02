import QtQuick
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// A `rows` status entry of a plugin's page (PluginLogic.statusRows) as a
// section of its own, its published rows an EntryList (Steps.rowsView). A
// row with a declared folder opens it through the page's file-reference
// route. The entry's action on the whole list, such as Add, is the list's
// last row. Under the list stand "None yet" or "Not known yet" while it has
// neither a row nor that action, its hint, whose `link` words open an
// address through `openLink` and whose page reference opens a page through
// the section's `pageActivated`, and `reply`, the refusal of the last press
// on the list, in the error colour. While the plugin is off the list reads
// so. A press records its action in `lastPress` and
// emits `pressed` with it, which the page routes and whose reply it hands
// back; an action that declares `confirm` emits `asked` first, whose
// question the page's window shows. While
// `editing` holds the plugin's judged open of the entry's editor, the
// form (RowsEditor) stands under the rows in place of the list's action,
// with `choices` its offers; its save and cancel go to the page as
// `saveWanted` and `cancelWanted`, and `editorError` and `editorSaving`
// come back from it.
Section {
    id: root

    // One `rows` entry of a manager row's `status`, or null for an entry
    // that left the row before the section goes.
    required property var entry
    // The plugin the page shows, { enabled, name } (PluginPage.plugin).
    required property var plugin
    // The action of the last press on the list, null before one, and
    // the page's reply to it, "" for none.
    property var lastPress: null
    property string reply: ""
    property var editing: null
    readonly property Item editorItem: editorLoader.item
    property var choices: []
    property string editorError: ""
    property bool editorSaving: false
    // The key a page reference names the list by (PluginPage.revealField).
    readonly property string statusKey: entry === null ? "" : entry.key

    signal pressed(var button)
    signal asked(var question)
    signal openLink(var link)
    signal saveWanted(var form, string secret)
    signal cancelWanted(var form)

    function press(button) {
        lastPress = button;
        pressed(button);
    }

    readonly property var view: entry === null ? ({ rows: [], add: null, addIcon: "", text: "" }) : Steps.rowsView(entry, plugin)

    visible: entry !== null
    title: entry === null ? "" : entry.label
    info: entry === null ? "" : entry.info
    rowSpacing: Theme.stack.page

    EntryList {
        width: root.width
        rows: root.view.rows
        addText: root.view.add === null || root.editing !== null ? "" : root.view.add.label
        addIcon: root.view.addIcon
        onActed: (key, action) => root.press(action)
        onAdded: root.press(root.view.add)
        onAsked: question => root.asked(question)
        onOpened: key => root.pageActivated("file:" + encodeURIComponent(root.view.rows.find(row => row.key === key).folder + "/"), "")
    }

    Label {
        width: root.width
        visible: text !== ""
        role: "itemHint"
        text: root.view.text
    }

    Loader {
        id: editorLoader
        width: root.width
        active: root.editing !== null && root.entry !== null && root.entry.editor !== null
        visible: active
        sourceComponent: RowsEditor {
            width: root.width
            editor: root.entry.editor
            choices: root.choices
            form: root.editing
            error: root.editorError
            saving: root.editorSaving
            onSave: (form, secret) => root.saveWanted(form, secret)
            onCancel: form => root.cancelWanted(form)
            onOpenLink: link => root.openLink(link)
        }
    }

    Column {
        width: root.width
        spacing: Theme.stack.row
        LinkText {
            width: root.width
            visible: root.entry !== null && root.entry.hint !== ""
            role: "hint"
            text: root.entry === null ? "" : root.entry.hint
            link: root.entry === null || root.entry.link === null ? "" : root.entry.link.text
            color: Theme.text.hint.color
            wrapMode: Text.Wrap
            onActivated: root.openLink(root.entry.link)
            onPageActivated: (page, tab) => root.pageActivated(page, tab)
        }

        Label {
            width: root.width
            visible: text !== ""
            role: "hint"
            color: Theme.color.danger
            text: root.reply
            wrapMode: Text.Wrap
        }
    }
}
