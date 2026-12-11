import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// A confirmation card: a title, a message, the content declared inside it
// and its actions, flush right, wrapping to a further line rather than
// passing the text's left edge. It is a card, not a window: the host places it in
// its own surface and owns its lifetime, so `accepted`, `discarded` and
// `rejected` report the answer and the dialog hides nothing. Its card takes the
// presses and the hover that land on it and that no control in it takes,
// and the wheel while `modal` holds, so nothing under it answers, such as a
// scrim that rejects the dialog on a click away. A page reference in the
// message (LinkText) is a link in the message's own paragraph, a Tab stop
// before the actions, and activating it emits `messagePageActivated`.
//
// `actions` is a list of `{ label, role, variant, enabled, focused }`. `role` is
// `accept`, `discard` or `cancel`, and pressing the action emits `accepted`,
// `discarded` or `rejected`; `discard` answers by dropping what the dialog
// asks about, as an unsaved edit's Discard does. An unknown role is logged
// and read as `cancel`, so a mistyped action never accepts. `variant` names
// a Button variant, by default `primary` for an accept action and
// `tertiary` for the others; `enabled` is true unless stated false. The
// first accept action is the accept action. `focused: true` names the
// action that takes the focus in the accept action's place, such as a
// cancel action a destructive accept action should not hold. A dialog with
// actions always offers a way out: Escape while `modal` holds, else an
// action of role `cancel`, with the label its caller chose for the
// message; a dialog that is not modal with no such action is logged.
//
// The accept action, or the action marked `focused`, takes the focus each
// time the dialog does, or `initialFocus` when set: an enabled item of the content that takes typing,
// such as a password field. `tabItems` lists further content items that
// take the keys, such as a Select ahead of that field, in their order. Tab
// and Backtab move the focus through the shown and enabled `tabItems`, the
// initial focus item when the list does not hold it, other focusable
// content and the enabled actions, and wrap while `modal` holds. Enter and
// Return press the focused action, or a focused item with a `clicked`
// signal, such as a disclosure's toggle, or else the accept action, or the
// first enabled action when none accepts, the initial focus item included
// when it leaves the key unaccepted, and Escape rejects while `modal`
// holds. While `busy` holds, every action is disabled, a Spinner turns
// beside them, and no key and no press answers.
//
// `bodyRoom` is the height the content can take under the cap, Pane's own:
// it reads no height of the content, so an item sized from it, such as a
// long question that scrolls above a field, fills what the header, the
// rest of the content and the actions leave without a binding loop.
FocusScope {
    id: root

    property string title: ""
    property string message: ""
    property var actions: []
    property bool busy: false
    property Item initialFocus: null
    property list<Item> tabItems
    property bool modal: true
    // Hosts may set this. When they do not, the dialog reads its window's
    // screen height, so the cap remains relative to the surface it draws on.
    property real availableHeight: 0
    default property alias content: body.data
    readonly property var entries: dismissable(actions.map(entryOf))
    readonly property int acceptIndex: entries.findIndex(entry => entry.role === "accept")
    readonly property int focusIndex: entries.findIndex(entry => entry.focused)
    readonly property alias bodyRoom: pane.bodyRoom
    readonly property real maximumHeight: {
        const height = availableHeight > 0 ? availableHeight : root.screenHeight();
        return height > 0 ? height * Theme.dialog.maxHeightShare : Theme.size.panel.maxHeight;
    }
    signal accepted()
    signal discarded()
    signal rejected()
    signal messagePageActivated(string page, string tab)

    function entryOf(action) {
        let role = action.role;
        if (role !== "accept" && role !== "cancel" && role !== "discard") {
            console.error("Dialog: no action role named " + JSON.stringify(role));
            role = "cancel";
        }

        return {
            label: String(action.label),
            role: role,
            variant: action.variant !== undefined ? action.variant : role === "accept" ? "primary" : "tertiary",
            enabled: action.enabled !== false,
            focused: action.focused === true
        };
    }

    // `list` as given, logged when it has actions and no way out: it is not
    // modal, so Escape does not reject, and no action has role `cancel`.
    function dismissable(list) {
        if (list.length > 0 && !modal && !list.some(entry => entry.role === "cancel"))
            console.error("Dialog: no action of role cancel among " + JSON.stringify(list.map(entry => entry.label)));
        return list;
    }

    function screenHeight() {
        const output = OverlayState.outputOf(root);
        return output === null ? 0 : output.height;
    }

    // The action buttons, in order.
    function buttons() {
        const out = [];
        for (let i = 0; i < repeater.count; i++) out.push(repeater.itemAt(i));
        return out;
    }

    // Answer with the action at `index`: its role's signal, unless the
    // dialog is busy or the action is disabled or absent.
    function trigger(index) {
        const entry = entries[index];
        const answers = !busy && entry !== undefined && entry.enabled;
        if (!answers) return;
        if (entry.role === "accept") accepted();
        else if (entry.role === "discard") discarded();
        else rejected();
    }

    // Hand the focus to the action marked `focused`, else the accept action,
    // else the first enabled action.
    function focusInitial() {
        const enabled = buttons().filter(button => button.enabled);
        const first = buttons()[focusIndex !== -1 ? focusIndex : acceptIndex];
        const target = first !== undefined && first.enabled ? first : enabled[0];
        if (target !== undefined) {
            KeyNavLogic.focusInitial(target, root.Window.window);
        }
    }

    // Hand the focus to the initial focus item, else the accept action.
    function takeFocus() {
        if (initialFocus !== null && initialFocus.enabled) {
            KeyNavLogic.focusInitial(initialFocus, root.Window.window);
        }
        else focusInitial();
    }

    function pressFocused() {
        const stop = contentStops().find(item => item.activeFocus && typeof item.clicked === "function");
        if (stop !== undefined) {
            stop.clicked();
            focusChainLater.restart();
            return;
        }
        const focused = buttons().findIndex(button => button.activeFocus);
        if (focused !== -1) trigger(focused);
        else trigger(acceptIndex !== -1 ? acceptIndex : entries.findIndex(entry => entry.enabled));
    }

    function shown(item) {
        return KeyNavLogic.shown(item, root);
    }

    // The content items in the cycle, in order: the shown and enabled
    // `tabItems`, then the initial focus item unless the list holds it.
    function contentStops() {
        const items = Array.from(tabItems).filter(item => item.enabled && shown(item));
        const lead = initialFocus !== null && initialFocus.enabled && !items.includes(initialFocus) ? [initialFocus] : [];
        return items.concat(lead);
    }

    // Move the focus by `step` over the content stops and the enabled
    // actions, wrapping; from none, Tab takes the first and Backtab the last.
    function cycle(step) {
        const reach = cycleStops();
        if (reach.length === 0) return;
        const focused = root.Window.window === null ? null : root.Window.window.activeFocusItem;
        const holds = item => KeyNavLogic.contains(item, focused) || item.activeFocus;
        const at = reach.findIndex(holds);
        focusCycleIndex(reach, at, step);
    }

    function cycleFrom(item, step) {
        const reach = cycleStops();
        focusCycleIndex(reach, reach.indexOf(item), step);
    }

    function focusCycleIndex(reach, at, step) {
        if (reach.length === 0) return;
        const next = at === -1 ? reach[step > 0 ? 0 : reach.length - 1] : reach[(at + step + reach.length) % reach.length];
        // Only Tab and Backtab cycle, and the dialog itself, which can hold
        // the focus, draws no ring to record them (FocusRing).
        KeyNavLogic.noteNavigation();
        next.forceActiveFocus(step > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }

    function cycleStops() {
        const explicit = contentStops();
        const actionButtons = buttons().filter(button => button.enabled);
        if (explicit.length > 0) return explicit.concat(actionButtons);
        const automatic = KeyNavLogic.focusables(root).filter(item => explicit.indexOf(item) === -1 && actionButtons.indexOf(item) === -1);
        return explicit.concat(automatic, actionButtons);
    }

    implicitWidth: Theme.dialog.width
    implicitHeight: pane.implicitHeight
    Accessible.role: Accessible.Dialog
    Accessible.name: title
    Accessible.description: messageLabel.plain

    // A scope gives the focus back to the child that last held it; the
    // initial focus item or the accept action takes it instead, so an
    // action clicked in an earlier showing never answers Enter in the next.
    function keyboardEntry() {
        let focused = root.Window.activeFocusItem;
        if (!KeyNavLogic.contains(root, focused)) return false;
        while (focused !== root && !("focusReason" in focused)) focused = focused.parent;
        return [Qt.TabFocusReason, Qt.BacktabFocusReason, Qt.ShortcutFocusReason].indexOf(focused.focusReason) !== -1;
    }

    // Native Tab enters its actual destination. Explicit host opens call
    // takeFocus() and use the no-keyboard reason.
    onActiveFocusChanged: if (activeFocus && !keyboardEntry()) takeFocus()

    // An item that takes Tab focus moves the focus along Qt's own chain
    // before the key reaches the dialog, out of it on Backtab; the dialog's
    // cycle moves it instead. Qt refuses activeFocusOnTab false on the
    // active focus item and logs it (QQuickItem::setActiveFocusOnTab; Qt
    // 6.12 qmltestrunner, 2026-11-28), and `tabItems` can change while one
    // of the content items holds the focus, which rebuilds every Binding
    // below. So a Binding holds off while its item has the focus and
    // applies once the focus leaves it; the dialog's own Tab handlers below
    // take the key from a focused item either way.
    Binding { target: root.initialFocus; property: "activeFocusOnTab"; value: false; when: root.modal && root.initialFocus !== null && !root.initialFocus.activeFocus }
    Instantiator {
        model: root.tabItems
        delegate: Binding {
            required property Item modelData
            target: modelData
            property: "activeFocusOnTab"
            value: false
            when: root.modal && !modelData.activeFocus
        }
    }
    Keys.onReturnPressed: pressFocused()
    Keys.onEnterPressed: pressFocused()
    Keys.onEscapePressed: event => { if (modal && !busy) rejected(); else event.accepted = false; }
    Keys.onTabPressed: event => { if (modal) cycle(event.modifiers & Qt.ShiftModifier ? -1 : 1); else event.accepted = false; }
    Keys.onBacktabPressed: event => { if (modal) cycle(-1); else event.accepted = false; }

    // Window.activeFocusItem is the key receiver; Keys handles its specific
    // signals before native Tab navigation (Qt 6 Window and Keys). Read the
    // cycle only on the delivered key, never during the action Repeater's rebuild.
    // A popup's shortcut map can miss Tab.
    Connections {
        target: {
            const focused = root.Window.activeFocusItem;
            return root.modal && focused !== root && KeyNavLogic.contains(root, focused) ? focused.Keys : null;
        }
        function onTabPressed(event) { root.cycle(event.modifiers & Qt.ShiftModifier ? -1 : 1); }
        function onBacktabPressed(event) { root.cycle(-1); }
    }

    // The card's ground, published to the content, which lies beside the
    // card rather than inside it (HintGround.js).
    readonly property color hintGround: card.hintGround

    GlassSurface {
        id: card
        anchors.fill: parent
        surface: "dialogs"
        standard: Theme.dialog

        // pointer-cursor-exempt: the card's empty space, not a control
        // keyboard-path: the card takes no action; its actions take Tab, Enter and Escape
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            // A MouseArea passes hover, and a wheel no handler accepts, to
            // the items under it. A dialog that is not modal sits inline in
            // a page, which the wheel over it still scrolls.
            hoverEnabled: true
            onWheel: wheel => { wheel.accepted = root.modal; }
        }
    }

    Pane {
        id: pane
        anchors.fill: parent
        container: "dialog"
        fitToContent: true
        maximumHeight: root.maximumHeight
        gap: Theme.dialog.gap
        bodySpacing: Theme.dialog.gap

        title: root.title
        titleRole: Theme.dialog.titleRole
        titleWrapMode: Text.Wrap
        subtitle: [
            LinkText {
                id: messageLabel
                role: Theme.dialog.bodyRole
                text: root.message
                visible: text !== ""
                width: parent.width
                wrapMode: Text.Wrap
                onPageActivated: (page, tab) => root.messagePageActivated(page, tab)
            }
        ]

        Column {
            id: body
            width: parent.width
            spacing: Theme.dialog.gap
            visible: children.length > 0
        }

        footer: [
            Item {
                id: footer
                width: parent.width
                height: Math.max(row.implicitHeight, spinner.implicitHeight)
                visible: root.entries.length > 0 || root.busy

                Spinner {
                    id: spinner
                    visible: root.busy
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                }
                // The actions in their order, in lines flush right within
                // the content width, beside the spinner while it shows: an
                // action that does not fit after the ones before it starts
                // the next line, and one wider than the area takes its width.
                Item {
                    id: row
                    readonly property real spacing: Theme.dialog.actionGap
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (root.busy ? spinner.implicitWidth + spacing : 0)
                    onWidthChanged: place()
                    onSpacingChanged: place()

                    function place() {
                        const lines = [];
                        for (const button of root.buttons()) {
                            if (button === null) continue;
                            const width = Math.min(button.implicitWidth, row.width);
                            const line = lines[lines.length - 1];
                            if (line !== undefined && line.width + row.spacing + width <= row.width) {
                                line.buttons.push(button);
                                line.width += row.spacing + width;
                            } else {
                                lines.push({ buttons: [button], width: width });
                            }
                        }
                        let y = 0;
                        for (const line of lines) {
                            const height = Math.max(...line.buttons.map(button => button.implicitHeight));
                            let x = row.width - line.width;
                            for (const button of line.buttons) {
                                button.width = Math.min(button.implicitWidth, row.width);
                                button.x = x;
                                button.y = y + (height - button.implicitHeight) / 2;
                                x += button.width + row.spacing;
                            }
                            y += height + row.spacing;
                        }
                        row.implicitHeight = lines.length === 0 ? 0 : y - row.spacing;
                    }

                    Repeater {
                        id: repeater
                        model: root.entries
                        onItemAdded: row.place()
                        onItemRemoved: row.place()
                        Button {
                            id: actionButton
                            required property var modelData
                            required property int index
                            text: modelData.label
                            variant: modelData.variant
                            enabled: modelData.enabled && !root.busy
                            onClicked: root.trigger(index)
                            onImplicitWidthChanged: row.place()
                            onImplicitHeightChanged: row.place()
                        }
                    }
                }
            }
        ]
    }
}
