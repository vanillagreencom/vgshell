import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// A list of entries the user adds and removes, such as backup models or
// folder pairs. Every such list draws through it, so an entry reads as one
// unit everywhere: one hairline on its own bottom edge divides it from the
// next, never two of its own lines, and its one removing control stands
// inside it at the right end. Devices VGS finds are a DeviceList.
//
// Each of `rows` is a plain object with a `key` unique in the list, its
// name as `text`, and where it has them the `secondary`, `iconName`,
// `status`, `statusTone`, `detail` and `opens` of its row. What stands in it
// follows what the list gives:
// - `field`, a component: the entry is that one control on one line, such
//   as a trusted network.
// - `fields`, a component: the entry is its name over its `secondary`, and
//   a click opens the component under them, inside the entry. It is built at
//   the first opening and kept, with any text typed in it.
// - neither: the entry is a ContentRow. `opens` makes the whole row a
//   click, which emits `opened`.
// Each component is built inside a Loader that carries the entry as
// `entry` and its place as `place`, which the component names as they are
// (https://doc.qt.io/qt-6/qml-qtquick-loader.html, Using a Loader within a
// View Delegate).
//
// An action is { key, text, name, iconName, disabledReason, confirm,
// question }: `text` its button or menu entry, `name` what it does to this
// entry, such as "Remove Documents". `actions` stand under the entry as
// buttons, or as links under the summary of a multi-field entry.
// `menu` stands in its menu, and `remove`, null for an entry that stays,
// is the cross at its right end, or the last entry of its menu
// (ContentRow). A press emits `acted` with the entry's key and the action.
// One that sets `confirm` emits `asked` first, with the question its host
// shows: { title, message, actions } as a Dialog takes them, the focus on
// Cancel, and `answer(accepted)`, which gives the keyboard back to the
// control that asked and then runs the action. An entry whose component
// answers true to its own `unsaved()` holds typed text nothing has saved,
// so its removal asks whatever its `confirm` says.
//
// `addText`, "" for none, is the list's last row, `addIcon` and those
// words, which emits `added`. An entry that arrives while `added` runs opens with
// the keyboard on its first control. When the entry that holds the keyboard
// leaves, the keyboard goes to the control at the end of the entry that
// takes its place, else of the one above, else to the add row, else to what
// follows the list.
//
// The cross or the menu of every entry ends one side room before the
// list's edge, on its name's line.
//
// `attached` is for entries that stand under a setting's row and share its
// left edge, as its stored keys do. Any other list keeps a row's side room,
// so its names, its fields and its plus start on one line.
// keyboard-path: the entry's row, each control in it and the add row are Tab stops
GroupList {
    id: root

    property var rows: []
    property Component field: null
    property Component fields: null
    property bool editable: true
    property string addText: ""
    property string addIcon: "plus"
    property bool attached: false
    // The control at the first entry's end, for a host that opens on it.
    readonly property Item firstControl: units.count > 0 && units.itemAt(0) !== null ? units.itemAt(0).control : null

    // What `field` or `fields` built for the last entry, null for neither.
    readonly property Item lastBuilt: lastUnit === null ? null : lastUnit.built

    signal acted(string key, var action)
    signal added()
    signal opened(string key)
    signal asked(var question)

    readonly property real inset: attached ? 0 : Theme.listItem.paddingX
    readonly property real lineInset: attached ? 0 : Theme.groupList.paddingY
    // Entries that can go keep one edge for their fields, beside one that
    // cannot, as a key that is not stored yet.
    readonly property bool anyRemoved: rows.some(row => (row.remove || null) !== null)
    property bool adding: false
    // The model's keys, which follow `rows` once every entry has read its
    // new row (onRowsChanged).
    property var keys: []

    rowStyle: attached ? "settings" : "entries"
    // A list that ends in an entry with no plate ends at its drawn ink, in
    // whole pixels, so what stands under it, such as its hint, keeps one
    // distance whatever box the entry fills.
    readonly property Item lastUnit: units.count > 0 ? units.itemAt(units.count - 1) : null
    // At rest the add row draws its words alone, so a heading under the list
    // counts its space from them.
    readonly property real inkBelow: addRow.visible ? addRow.restInkBelow : attached && lastUnit !== null ? lastUnit.inkBelow : 0
    height: implicitHeight - (attached || addRow.visible || lastUnit === null ? 0 : Math.floor(lastUnit.inkBelow))

    // The key of the entry that holds ITEM, "" for none.
    function keyOf(item) {
        for (let i = 0; i < units.count; i++)
            if (units.itemAt(i) !== null && KeyNavLogic.contains(units.itemAt(i), item)) return units.itemAt(i).modelData;
        return "";
    }
    function placeOf(key) { return rows.findIndex(row => row.key === key); }
    function builtOf(key) {
        const at = placeOf(key);
        return at === -1 || units.itemAt(at) === null ? null : units.itemAt(at).built;
    }
    // Press the removing action of the entry KEY, as its control does.
    function remove(key) {
        const at = placeOf(key);
        if (at !== -1 && (rows[at].remove || null) !== null) units.itemAt(at).run(rows[at].remove);
    }
    // Ask whether to run ACTION on the entry KEY, whose control FROM takes
    // the keyboard back. The entry can leave while its question stands, as
    // a list its plugin publishes changes: nothing is left to run then, and
    // the list itself holds the keyboard, so the next Tab goes on from it.
    // A key can name another entry by then: the action runs only while it
    // still names what the question named.
    function ask(key, action, from) {
        asked({
            title: action.name + "?",
            message: action.question || "",
            actions: [{ label: action.text, role: "accept", variant: action.key === (rows[placeOf(key)].remove || {}).key ? "danger" : "primary" },
                { label: "Cancel", role: "cancel", focused: true }],
            answer: accepted => {
                const at = placeOf(key);
                const unit = at === -1 ? null : units.itemAt(at);
                KeyNavLogic.returnFocus(unit === null ? root : KeyNavLogic.contains(unit, from) ? from : unit.control || root);
                if (accepted && unit !== null && unit.offered(action)) acted(key, action);
            }
        });
    }
    function add() {
        adding = true;
        added();
        adding = false;
    }
    function startNew(unit) {
        if (unit === null) return;
        const stop = unit.start();
        if (stop !== null) KeyNavLogic.returnFocus(stop);
    }
    // QQuickRepeater drops the item from itemAt() before it signals, and
    // releases it after (Qt 6.12.1, qquickrepeater.cpp modelUpdated), so
    // the item still holds the keyboard here and INDEX names what follows.
    function handOn(index, item) {
        const held = root.Window.activeFocusItem;
        if (item === null || held === null || !KeyNavLogic.contains(item, held)) return;
        const next = units.itemAt(index) || units.itemAt(index - 1);
        let target = next !== null && next.control !== null ? next.control : addRow.visible ? addRow : null;
        // A list whose last entry stays and that adds nothing hands it on to
        // the page's next control.
        if (target === null) {
            target = held.nextItemInFocusChain();
            while (target !== held && KeyNavLogic.contains(item, target)) target = target.nextItemInFocusChain();
        }
        KeyNavLogic.returnFocus(target);
    }

    Repeater {
        id: units
        model: ScriptModel { values: root.keys }
        onItemAdded: (index, item) => { if (root.adding) Qt.callLater(root.startNew, item); }
        onItemRemoved: (index, item) => root.handOn(index, item)

        Item {
            id: unit
            required property string modelData
            required property int index
            // An entry that leaves keeps its last reading until its item
            // goes, so its control still holds the keyboard for handOn().
            property var row: root.rows.find(row => row.key === modelData)
            readonly property var removal: row.remove || null
            readonly property Item control: shape.item === null ? null : shape.item.control
            readonly property Item built: shape.item !== null && shape.item.body instanceof Loader ? shape.item.body.item : null
            // Drawn ink, for what stands above and under the list.
            readonly property real inkAbove: Theme.inkAbove(shape)
            readonly property real inkBelow: Theme.inkBelow(shape)

            Component.onCompleted: row = row
            function refresh() {
                const next = root.rows.find(row => row.key === modelData);
                if (next !== undefined) row = next;
            }
            // Whether the entry still offers ACTION for what it names.
            function offered(action) {
                return [removal].concat(row.menu || [], row.actions || []).some(own => own !== null && own.key === action.key && own.name === action.name);
            }

            // Show the entry's controls and answer the first.
            function start() {
                if (shape.item.open !== undefined) shape.item.open();
                const stops = KeyNavLogic.focusables(shape.item.body);
                return stops.length > 0 ? stops[0] : null;
            }
            function run(action) {
                const drafts = action === removal && built !== null && built.unsaved !== undefined && built.unsaved();
                if (action.confirm !== true && !drafts) {
                    root.acted(modelData, action);
                    return;
                }
                const held = root.Window.activeFocusItem;
                // A menu entry's press comes with the keyboard still in the
                // menu's own window.
                root.ask(modelData, action, KeyNavLogic.contains(unit, held) && held !== unit ? held : control);
            }

            width: root.width
            implicitHeight: shape.height

            Loader {
                id: shape
                property var entry: unit.row
                property int place: unit.index
                width: unit.width
                sourceComponent: root.field !== null ? lineShape : root.fields !== null ? openShape : rowShape
            }

            Component {
                id: lineShape
                Item {
                    readonly property Item control: cross.visible ? cross : null
                    readonly property Item body: content
                    readonly property real room: root.anyRemoved ? Theme.listItem.paddingX + cross.width - cross.glyphEnd + Theme.stack.inline : root.inset
                    readonly property real nameCentre: content.item === null || content.item.nameCentre === undefined ? Theme.row.height / 2 : content.item.nameCentre
                    readonly property real inkAbove: content.y + Theme.inkAbove(content)
                    readonly property real inkBelow: height - content.y - content.height + Theme.inkBelow(content)
                    implicitHeight: Math.max(content.height, root.anyRemoved ? cross.y - content.y + cross.height : 0) + 2 * root.lineInset
                    Loader {
                        id: content
                        property var entry: unit.row
                        property int place: unit.index
                        x: root.inset
                        y: root.lineInset
                        width: Math.max(0, parent.width - root.inset - parent.room)
                        sourceComponent: root.field
                    }
                    Cross {
                        id: cross
                        enabled: root.editable
                        removal: unit.removal
                        onClicked: unit.run(unit.removal)
                        x: parent.width - Theme.listItem.paddingX - width + glyphEnd
                        y: content.y + Math.round(parent.nameCentre - height / 2)
                    }
                }
            }
            Component {
                id: openShape
                Disclosure {
                    id: opening
                    readonly property Item control: cross.visible ? cross : null
                    readonly property Item body: content
                    function open() { expanded = true; }
                    text: unit.row.text
                    secondary: unit.row.secondary || ""
                    iconName: unit.row.iconName || ""
                    cursor: plate
                    // The cross ends every entry on one edge, so the chevron
                    // stands before it.
                    chevron: false
                    trailingOnTitle: true
                    secondaryActions: [
                        Repeater {
                            model: unit.row.actions || []
                            RowAction {
                                required property var modelData
                                size: "sm"
                                text: modelData.text
                                Accessible.name: modelData.name
                                disabledReason: modelData.disabledReason || ""
                                onClicked: unit.run(modelData)
                            }
                        }
                    ]
                    trailing: [
                        Icon {
                            name: opening.expanded ? "chevron-up" : "chevron-down"
                            size: Theme.icon.size.sm
                            color: Theme.color.textMuted
                            anchors.verticalCenter: parent.verticalCenter
                        },
                        Item {
                            visible: cross.visible
                            width: cross.width - cross.glyphEnd
                            height: cross.height
                            anchors.verticalCenter: parent.verticalCenter
                            Cross {
                                id: cross
                                enabled: root.editable
                                removal: unit.removal
                                onClicked: unit.run(unit.removal)
                            }
                        }
                    ]
                    bottomPadding: expanded ? 2 * Theme.groupList.paddingY : 0
                    Loader {
                        id: content
                        property var entry: unit.row
                        property int place: unit.index
                        width: parent.width
                        active: opening.expanded || item !== null
                        sourceComponent: root.fields
                    }
                }
            }
            Component {
                id: rowShape
                ContentRow {
                    readonly property Item control: menuButton
                    readonly property Item body: this
                    readonly property bool opens: unit.row.opens === true
                    divided: true
                    clickable: opens
                    cursor: opens ? plate : null
                    focusPolicy: opens ? Qt.StrongFocus : Qt.NoFocus
                    highlighted: opens && visualFocus
                    onActiveFocusChanged: if (activeFocus) plate.disarm()
                    Keys.onReturnPressed: if (opens) clicked()
                    Keys.onEnterPressed: if (opens) clicked()
                    onClicked: if (opens) root.opened(unit.modelData)
                    text: unit.row.text
                    secondary: unit.row.secondary || ""
                    iconName: unit.row.iconName || ""
                    status: unit.row.status || ""
                    statusTone: unit.row.statusTone || ""
                    detail: unit.row.detail || ""
                    actions: unit.row.actions || []
                    menuActions: unit.row.menu || []
                    removeAction: unit.removal
                    enabled: root.editable
                    onActionTriggered: action => unit.run(action)
                    onMenuActionTriggered: action => unit.run(action)
                }
            }
        }
    }

    // focus-indicator: ListItem draws its FocusRing for the row
    NavigationRow {
        id: addRow
        objectName: "entryAdd"
        // Under its words and its mark's painted shape, not the mark's box.
        readonly property real restInkBelow: height - contentItem.y - Math.max(0, ...contentItem.children.filter(child => child.visible && child.height > 0)
            .map(child => child.y + (child instanceof Icon ? child.painted[3] : child.height - Theme.inkBelow(child))))
        width: root.width
        visible: root.addText !== ""
        enabled: root.editable
        text: root.addText
        iconName: root.addIcon
        chevronName: ""
        cursor: plate
        enters: false
        focusPolicy: Qt.StrongFocus
        onClicked: root.add()
        Keys.onReturnPressed: root.add()
        Keys.onEnterPressed: root.add()
    }

    // The cross of an entry whose controls are its own; a ContentRow draws
    // its own.
    component Cross: IconButton {
        property var removal: null
        visible: removal !== null
        size: "sm"
        iconName: "x"
        label: removal === null ? "Remove" : removal.name
    }

    ListCursor { id: plate; parent: root }
    // Each entry reads its new row before the model drops one, so handOn()
    // offers the keyboard only a control that stays: the last source of the
    // keyboard page loses its menu with the source beside it.
    onRowsChanged: {
        for (let i = 0; i < units.count; i++) if (units.itemAt(i) !== null) units.itemAt(i).refresh();
        keys = rows.map(row => row.key);
        plate.rebuilt();
    }
}
