import QtQuick
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// The editor of one `list` schema entry (Pads.js) as an EntryList: an item
// with one field is that field on one line, and one with several reads what
// the entry's `summary` names (Steps.listItem), with the fields under it
// once it is opened, each drawn by SettingField as the page draws a flat
// entry. Add appends an item of the entry's `defaults` under the
// lowest whole number no item names. That number is the item's storage key
// and names nothing the user chose, so no row draws it.
// Every edit sends the whole list through `apply`, which the page writes
// through the manager's set-setting path, so the configuration's judge
// sees each change and a refused one leaves the drawn list as it was.
// `edits` is the page's set of unsaved edits, which each item field joins
// while its text editor holds one. A field's description link reaches
// the page through `openLink`, and its page reference through `openPage`.
EntryList {
    id: root

    property string pluginId: ""
    property string key: ""
    property var spec: ({})
    property var value: []
    // One { field: Select model } per item, in order: the manager row's
    // `settingChoices` for this key.
    property var choices: []
    property string liveReason: ""
    property var edits: null
    signal apply(var value)
    signal openLink(var link)
    signal openPage(string page, string tab)

    readonly property var items: Array.isArray(value) ? value : []
    readonly property var itemFields: spec.items === undefined ? [] : Object.keys(spec.items)

    width: parent === null ? implicitWidth : parent.width
    rows: items.map((item, index) => Steps.listItem(spec, item, choices[index] || {}))
    field: itemFields.length === 1 ? itemEditor : null
    fields: itemFields.length > 1 ? itemEditor : null
    addText: spec.noun === undefined ? "Add" : "Add " + spec.noun
    onAdded: apply(items.concat([Object.assign({ name: freshName() }, JSON.parse(JSON.stringify(spec.defaults)))]))
    onActed: key => apply(items.filter(item => item.name !== key))

    // The lowest whole number, as text, that no item names.
    function freshName() {
        let n = 1;
        while (items.some(item => item.name === String(n))) n += 1;
        return String(n);
    }
    // The select model of the item at PLACE for its field, [] for none.
    function offers(place, field) {
        const own = choices[place];
        return own === undefined || own[field] === undefined ? [] : own[field];
    }
    function setField(name, field, fieldValue) {
        apply(items.map(item => {
            if (item.name !== name) return item;
            const next = Object.assign({}, item);
            next[field] = fieldValue;
            return next;
        }));
    }

    // `entry` and `place` are the EntryList's, of the item it is built for.
    Component {
        id: itemEditor
        Column {
            id: itemRows
            readonly property var item: entry.item
            readonly property int index: place
            spacing: Theme.stack.row
            // Whether a field holds typed text it has not saved (EntryList).
            function unsaved() {
                for (let i = 0; i < editors.count; i++) if (editors.itemAt(i).edited) return true;
                return false;
            }
            Repeater {
                id: editors
                model: root.itemFields
                SettingField {
                    required property string modelData
                    key: modelData
                    spec: root.spec.items[modelData]
                    value: itemRows.item[modelData]
                    choices: root.offers(itemRows.index, modelData)
                    liveReason: root.liveReason
                    editable: root.editable
                    edits: root.edits
                    onApply: v => root.setField(itemRows.item.name, modelData, v)
                    onOpenLink: link => root.openLink(link)
                    onOpenPage: (page, tab) => root.openPage(page, tab)
                }
            }
        }
    }
}
