import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// The editor of one `list` schema entry (Pads.js): one group per item, each
// of its fields drawn by SettingField as the page draws a flat entry, with
// its Remove, the trash mark alone (RowAction's `removesItem`), after
// the first field's value when there's room or below the item otherwise,
// and an Add action, which appends an item of the
// entry's `defaults` under the lowest whole number no item names. That
// number is the item's storage key and names nothing the user chose, so no
// row draws it.
// Removing an item whose Remove holds the keyboard first hands the
// keyboard, with the same reason, to the Remove of the item that takes its
// place, else of the one above it, else to Add, so the focus does not fall
// back to the page's scope as the item leaves.
// Every edit sends the whole list through `apply`, which the page writes
// through the manager's set-setting path, so the configuration's judge
// sees each change and a refused one leaves the drawn list as it was.
// `edits` is the page's set of unsaved edits, which each item field joins
// while its text editor holds one. A field's description link reaches
// the page through `openLink`, and its page reference through `openPage`.
Column {
    id: root

    property string pluginId: ""
    property string key: ""
    property var spec: ({})
    property var value: []
    // One { field: Select model } per item, in order: the manager row's
    // `settingChoices` for this key.
    property var choices: []
    property bool editable: true
    property var edits: null
    signal apply(var value)
    signal openLink(var link)
    signal openPage(string page, string tab)

    readonly property var items: Array.isArray(value) ? value : []
    readonly property var fields: spec.items === undefined ? [] : Object.keys(spec.items)
    width: parent === null ? implicitWidth : parent.width
    spacing: Theme.stack.row

    // The lowest whole number, as text, that no item names.
    function freshName() {
        let n = 1;
        while (items.some(item => item.name === String(n))) n += 1;
        return String(n);
    }
    function add() {
        apply(items.concat([Object.assign({ name: freshName() }, JSON.parse(JSON.stringify(spec.defaults)))]));
    }
    function remove(name) {
        const index = items.findIndex(item => item.name === name);
        const leaving = index < 0 ? null : itemRows.itemAt(index);
        if (leaving !== null && leaving.removeAction.activeFocus) {
            const next = itemRows.itemAt(index + 1 < itemRows.count ? index + 1 : index - 1);
            (next === null ? addAction : next.removeAction).forceActiveFocus(leaving.removeAction.focusReason);
        }
        apply(items.filter(item => item.name !== name));
    }
    function setField(name, field, fieldValue) {
        apply(items.map(item => {
            if (item.name !== name) return item;
            const next = Object.assign({}, item);
            next[field] = fieldValue;
            return next;
        }));
    }

    GroupList {
        id: groups
        width: root.width
        visible: root.items.length > 0

        Repeater {
            id: itemRows
            model: ScriptModel {
                values: root.items
                objectProp: "name"
            }
            // Allocate the full item width to every field before placing
            // Remove. The action never decides whether the fields stack.
            Item {
                id: itemGroup
                required property var modelData
                required property int index
                readonly property Item firstField: itemFields.children.find(child => child instanceof SettingField) ?? null
                readonly property real removeStart: firstField === null ? width : firstField.valueEnd + Theme.stack.inline
                readonly property bool removeBelow: removeStart + remove.width > width - Theme.field.paddingX
                width: groups.width
                implicitHeight: Math.max(itemFields.height, remove.y + remove.height)

                readonly property alias removeAction: remove
                readonly property real inkAbove: Theme.inkAbove(itemFields)
                readonly property real inkBelow: height - Math.max(itemFields.height - Theme.inkBelow(itemFields), remove.y + remove.height - remove.inkBelow)

                Column {
                    id: itemFields
                    width: itemGroup.width
                    spacing: Theme.stack.row

                    Repeater {
                        model: root.fields
                        SettingField {
                            required property string modelData
                            width: itemFields.width
                            key: modelData
                            spec: root.spec.items[modelData]
                            value: itemGroup.modelData[modelData]
                            choices: root.choices[itemGroup.index] === undefined || root.choices[itemGroup.index][modelData] === undefined ? [] : root.choices[itemGroup.index][modelData]
                            editable: root.editable
                            edits: root.edits
                            onApply: v => root.setField(itemGroup.modelData.name, modelData, v)
                            onOpenLink: link => root.openLink(link)
                            onOpenPage: (page, tab) => root.openPage(page, tab)
                        }
                    }
                }

                RowAction {
                    id: remove
                    x: itemGroup.removeBelow ? Theme.field.paddingX : itemGroup.removeStart
                    y: itemGroup.removeBelow ? itemFields.height + Theme.field.gap : Math.round((Theme.row.height - height) / 2)
                    text: "Remove"
                    removesItem: true
                    enabled: root.editable
                    onClicked: root.remove(itemGroup.modelData.name)
                }
            }
        }
    }

    Field {
        width: root.width
        label: root.items.length === 0 ? "None yet" : ""
        inline: true
        RowAction {
            id: addAction
            text: "Add"
            enabled: root.editable
            onClicked: root.add()
        }
    }
}
