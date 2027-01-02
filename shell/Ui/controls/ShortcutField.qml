import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.Commons
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// A key combo entry the user presses instead of typing. The box shows
// `keys`, the shortcut's alternative keys in effect, each as its own key
// caps with "or" between them, so alternatives never read as one chord,
// and the border and focus ring surround them all, wrapping onto more
// lines when they need the room. One alternative is the one edited,
// `editing`, and `key` is its combo: a click on an alternative edits it,
// Left and Right move to the next one, Delete removes it, and while the
// box has the focus a selection mark shows which one it is. `add()` edits
// a new alternative after the last. A click, Enter, Return or Space starts
// a capture for the alternative edited, and the box then takes every key:
// held modifiers show as caps, the first other key commits the combo, and
// Escape or a focus loss cancels. `capture` is the core's key capture member,
// `shell.shortcut.capture`, which owns the capture and the Hyprland
// pass-through that lets a combo a bind holds reach the box; the field asks
// it to begin and end and asks it what each key names, and never reaches
// Hyprland itself. A held key's repeats do nothing; a key that types or
// edits text with no modifier but Shift would stop typing everywhere, so it
// shows a notice and the capture goes on; Tab and Shift+Tab end the capture
// and move the focus, as everywhere else. A combo equal to the key in
// effect ends the capture and changes nothing. A capture whose
// pass-through Hyprland refused says Hyprland's own shortcuts still run.
// While Hyprland passes the keys through, the box counts down the seconds
// its pass-through has left, `remaining`, at its trailing end; a capture
// Hyprland ends, on its timeout or otherwise, returns the box to its keys
// with no message and ends a new alternative's edit. A notice leaves with
// the focus and when the field is hidden. With no `capture` the box only
// types. The keyboard
// button swaps the box for a text field of the same width that takes the
// combo as `MOD+KEY`, for a key the capture cannot name, the key in effect
// selected so typing replaces it; Enter there types it, and Escape first
// restores the key in effect, as a text field's `escapeReverts` does, then
// goes back to the box, as a second press on the keyboard button does.
// A loss of focus leaves the entry open on its text and sends nothing:
// `edited` says the entry holds a text other than the key in effect,
// `acceptTyped()` sends it as Enter does, `startTyping(text)` opens the
// entry on a text its owner hands back, such as a key it refused, and
// `stopTyping()` drops it. Each edit names the index of the alternative it
// changes: `committed(key, index)` reports a captured combo, written as the
// text field's judge writes it, `typed(text, index)` a typed one as
// entered, and `cleared(index)` the clear button or Delete, which removes
// that alternative. The buttons are tools of the row: they show while the
// pointer is on the field, or on the row around it while its owner sets
// `pointed`, while the field holds the keyboard focus and while the text
// entry is open, and Tab reaches each at any time. They stand inside the
// box at its trailing end, whose room the keys always leave free, so a
// tool covers no key and moves nothing as it comes and goes; a box too
// narrow to hold both opens a line under it while the tools show.
// Each keeps one place in one order, shown or not: the keyboard, on
// every editable field and checked while the text entry is open; the clear
// button, while the alternative edited holds a key and the text entry is
// closed, so it never shows for a new alternative's edit; then the
// caller's `actions`, each in its own place.
// `conflict` is a hint drawn under the box in
// the warning colour; it never blocks a combo. With `pluginId` and
// `shortcut` naming the plugin bind the keys belong to, `found` is the
// capture's `conflicts` answer for the first alternative another holder
// asks for, else for the first alternative, with `key` naming that
// alternative, and `conflict` its `hint`, so every field that shows a
// bind's keys shows the same line.
// `hintLink`, when set, names the substring of that conflict line that
// opens a cited file through `hintLinkActivated`. A cited path shows only
// its file name and line; its full citation is the link's tooltip. The
// `hintActions` are controls for the hint, such as the ways out of a
// conflict it names, RowActions: they draw on a line of their own under
// it, `rowAction.gap` apart, wrapping within the field's width, and take
// no room while none shows. The
// field is one focus scope whose focus starts on the box, one tab stop
// whose arrows move among the alternatives through KeyNav; Enter, Return
// and keypad Enter activate the alternative edited through it, or the box
// through KeyNavLogic.activate while none is there, as every button-like
// control does (docs/architecture/design-system.md § Keyboard), and `focusPreview` draws its focus ring for the
// gallery.
FocusScope {
    id: root

    readonly property real minimumWidth: Theme.field.minWidth
    readonly property real maximumWidth: Theme.control.maxWidth
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property var keys: []
    property var capture: null
    property bool editable: true
    property string placeholder: "None"
    // The plugin id and shortcut name of the bind the key belongs to, ""
    // for a key that is no plugin bind's.
    property string pluginId: ""
    property string shortcut: ""
    // The alternative the box edits, kept as the last one picked; `adding`
    // edits a new one after the last until the field leaves the focus, an
    // Escape cancels the capture or the edit is sent.
    property int current: 0
    property bool adding: false
    readonly property int editing: adding ? keys.length : Math.max(0, Math.min(current, keys.length - 1))
    readonly property string key: editing < keys.length ? String(keys[editing]) : ""
    // Who else asks for the keys, as the capture's `conflicts` answers, or
    // null with no capture, no bind or no key.
    readonly property var found: {
        if (capture === null || pluginId === "") return null;
        let first = null;
        for (const each of keys) {
            const answer = Object.assign({ key: String(each) }, capture.conflicts(String(each), pluginId, shortcut));
            if (answer.hint !== "") return answer;
            if (first === null) first = answer;
        }
        return first;
    }
    property string conflict: found === null ? "" : found.hint
    property string hintLink: ""
    property bool focusPreview: false
    property alias actions: actionRow.data
    property alias hintActions: hintActionRow.data
    property bool pointed: false
    readonly property bool toolsShown: visible && editable && (hover.hovered || pointed || activeFocus || typing)
    readonly property bool capturing: capture !== null && capture.holder === root
    // Whether the text entry is open: stored, since the entry's own
    // `visible` reads false under a hidden ancestor, and a typed key is
    // an edit there too.
    readonly property alias typing: entry.open
    readonly property bool edited: typing && entry.text.trim() !== key
    property var held: []
    property string notice: ""
    // The seconds Hyprland's pass-through has left, counted from the moment
    // the capture reports Hyprland's submap current, when Hyprland's own
    // timer starts (HyprlandLayer.js KEY_PASSTHROUGH, KeyCapture.qml
    // `submapChanged`); 0 while none counts. A begin for the holder already
    // capturing, as a click on another alternative sends, changes nothing in
    // the core (KeyCapture.qml `begin`), so it restarts no count.
    readonly property bool counting: capturing && capture.passthrough === true
    property int remaining: 0
    // What the line under the box says: the notice, else the failed
    // pass-through while it captures, else the conflict.
    readonly property string hint: notice !== "" ? notice
        : capturing && capture.failed ? "Hyprland's own shortcuts still run, so a combo they hold does not reach this field. Type it with the keyboard button instead."
        : conflict
    readonly property bool hintIsNotice: notice !== "" || (capturing && capture.failed)
    // The gap a medium field leaves above a key cap centred in it. The
    // caps keep it on every side, so their left edge stands as far from the
    // border as their top, on one line or several.
    readonly property real inset: (Theme.textField.height - Theme.kbd.height) / 2
    readonly property real sidePadding: Theme.controlPadding(inset, Theme.textField.radius, Math.max(Theme.textField.height, box.height), box.implicitContentHeight)
    // The tools stand as far from the border as from its top, `space.xs`
    // after the keys' room.
    readonly property real toolsInset: (Theme.textField.height - tools.height) / 2
    readonly property real toolsRoom: tools.width + toolsInset + Theme.space.xs
    // Use the unwrapped caps, independent of the tools' position. Keep a
    // chord together whenever it fits the field, even with the tools hidden.
    readonly property var keyMeasures: {
        let widest = 0;
        let together = 0;
        for (let i = 0; i < groupRepeater.count; ++i) {
            const group = groupRepeater.itemAt(i);
            if (group === null) continue;
            widest = Math.max(widest, group.chips.implicitWidth);
            together += group.implicitWidth + (i > 0 ? groupFlow.spacing : 0);
        }
        return { widest: widest, together: together };
    }
    // The row's minimum must be independent of the width the row assigns.
    readonly property real rowMinimumWidth: Math.min(Theme.field.maxWidth, keyMeasures.widest + 2 * inset)
    // Reserve one line for alternatives that fit together in this field.
    readonly property real keyRoom: keyMeasures.together + 2 * inset <= width ? keyMeasures.together : keyMeasures.widest
    readonly property bool toolsBelow: editable && width - inset - toolsRoom < Math.max(Theme.field.minWidth, keyRoom)
    readonly property real endPadding: editable && !toolsBelow ? toolsRoom : sidePadding
    // Keep the row's label beside the first line of keys, also when the
    // tools or a hint stand below the box.
    readonly property real firstLineHeight: (toolsBelow && toolsShown) || hint !== "" || line.inputHeight > Theme.textField.height
        ? Theme.textField.height : 0
    readonly property var caps: capturing ? held : key === "" ? [] : key.split("+")
    // What the box draws, one group per alternative: the combo its caps
    // spell and the text that stands in while it has none. A new
    // alternative draws while its capture runs.
    readonly property var groups: {
        const live = capturing ? editing : -1;
        const count = Math.max(1, keys.length, live + 1);
        const out = [];
        for (let i = 0; i < count; i++) {
            const combo = i === live ? held.join("+") : i < keys.length ? String(keys[i]) : "";
            const text = i === live ? (held.length === 0 ? "Press the new keys" : "") : keys.length === 0 ? placeholder : "";
            out.push({ combo: combo, text: text });
        }
        return out;
    }
    signal committed(string key, int index)
    signal typed(string text, int index)
    signal cleared(int index)
    signal hintLinkActivated()
    signal pageActivated(string page, string tab)

    implicitWidth: Theme.control.maxWidth
    implicitHeight: column.implicitHeight

    function start() {
        if (capture === null) return;
        held = [];
        notice = "";
        capture.begin(root);
    }

    function stop(reason) {
        if (capturing) capture.end(root, reason);
    }

    // Escape drops a new alternative with its capture.
    function cancel() {
        adding = false;
        stop("cancel");
    }

    // Edit alternative INDEX, a new one past the last, and listen for it.
    function edit(index) {
        adding = index >= keys.length;
        current = index;
        start();
    }

    function add() {
        // The clicked tool already has focus inside this scope. Focus the
        // box itself so it gets the next key (Qt Item.forceActiveFocus).
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#forceActiveFocus-method
        box.forceActiveFocus(Qt.TabFocusReason);
        edit(keys.length);
    }

    // After an edit sent for alternative AT, the box edits it, unless the
    // entry reopened on a refused key, which stays the one edited.
    function sent(at) {
        if (typing) return;
        current = at;
        adding = false;
    }

    // Wrapped alternatives can occupy the same horizontal span. Hit-test
    // the chips in both dimensions, in the button's coordinates.
    // https://doc.qt.io/qt-6/qml-qtquick-item.html#mapToItem-method
    function groupAt(x, y) {
        for (let i = 0; i < groupRepeater.count; i++) {
            const group = groupRepeater.itemAt(i).chips;
            const at = group.mapToItem(box, 0, 0);
            if (x >= at.x && x < at.x + group.width && y >= at.y && y < at.y + group.height) return i;
        }
        return editing;
    }

    function pressed(event) {
        if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && (event.modifiers & ~Qt.ShiftModifier) === Qt.NoModifier) {
            stop("tab");
            event.accepted = false;
            return;
        }
        event.accepted = true;
        if (event.isAutoRepeat) return;
        if (event.key === Qt.Key_Escape) {
            cancel();
            return;
        }
        const read = capture.keyFor(event.key, event.modifiers);
        switch (read.kind) {
        case "held":
            held = read.modifiers;
            notice = "";
            return;
        case "unnamed":
            notice = "This key has no name here; type it with the keyboard button.";
            return;
        case "text":
            notice = "Hold Super, Ctrl or Alt with this key: alone it types text, so a shortcut on it would stop typing everywhere.";
            return;
        case "key": {
            const at = editing;
            stop("commit");
            if (read.key !== key) committed(read.key, at);
            sent(at);
            return;
        }
        }
        throw new Error("ShortcutField: key kind " + JSON.stringify(read.kind) + " is not one of held, unnamed, text, key");
    }

    // Enter and Return have handlers of their own, which run before
    // `Keys.onPressed`.
    function enterPressed(event) {
        if (capturing) pressed(event);
        else if (!nav.handle(event)) KeyNavLogic.activate(box);
    }

    function released(event) {
        event.accepted = true;
        const gone = capture.keyFor(event.key, Qt.NoModifier);
        if (gone.kind === "held") held = held.filter(mod => gone.modifiers.indexOf(mod) === -1);
    }

    // No capture outlives the opening: the box ends one when it commits
    // a key and when it loses the focus, which the entry takes here. The
    // entry opens on `text`, the key in effect when none is given.
    function startTyping(text) {
        entry.text = text === undefined ? key : text;
        entry.selectAll();
        entry.open = true;
        entry.forceActiveFocus(Qt.TabFocusReason);
    }

    // The box takes the keyboard when the field holds it; when a caller
    // ends the typing from elsewhere, such as a page's Save, the keyboard
    // stays where it is and the box is the field's focus for a later Tab.
    function stopTyping() {
        closeEntry();
        adding = false;
    }

    function closeEntry() {
        entry.open = false;
        if (root.activeFocus) box.forceActiveFocus(Qt.TabFocusReason);
        else box.focus = true;
    }

    function acceptTyped() {
        const text = entry.text.trim();
        const at = root.editing;
        root.closeEntry();
        if (text !== root.key) root.typed(text, at);
        root.sent(at);
    }

    // Escape the text entry leaves unaccepted, with the key in effect
    // already back, ends the typing; any other Escape goes on up.
    Keys.onEscapePressed: event => {
        if (!typing) {
            event.accepted = false;
            return;
        }
        stopTyping();
    }

    onActiveFocusChanged: {
        if (activeFocus) return;
        notice = "";
        if (!typing) adding = false;
    }
    // `visible` reads false under a hidden ancestor too, as a page left for
    // the list is (https://doc.qt.io/qt-6/qml-qtquick-item.html#visible-prop).
    onVisibleChanged: if (!visible) notice = ""

    // Hyprland ends a capture by itself on its timeout and when its submap
    // changes; the box then shows the keys again, the new alternative's edit
    // with them.
    onCapturingChanged: {
        if (capturing) return;
        held = [];
        if (capture !== null && capture.ended.item === root && ["timeout", "compositor"].indexOf(capture.ended.reason) !== -1)
            adding = false;
    }

    onCountingChanged: {
        remaining = counting ? Math.ceil(capture.timeoutMs / 1000) : 0;
        if (counting) countdown.restart();
        else countdown.stop();
    }

    Timer {
        id: countdown
        interval: 1000
        repeat: true
        onTriggered: root.remaining = Math.max(0, root.remaining - 1)
    }

    // An idle row needs a tool's reserved space, not its button's focus
    // ring, pointer handlers and tooltip: the button is built as the tools
    // show. The slot itself enters the Tab chain while unloaded, so reverse
    // Tab can reach its button too; the Loader then owns its destruction.
    // https://doc.qt.io/qt-6.8/qml-qtquick-loader.html
    component ToolSlot: FocusScope {
        id: tool
        required property string iconName
        required property string label
        property bool inUse: false
        // A toggle on: the glyph and the button draw in the checked accent.
        property bool checked: false
        readonly property alias button: control.item
        signal clicked()

        width: Math.max(Theme.control.minWidth, Math.min(Theme.control.maxWidth, Theme.size.control.sm))
        height: Theme.size.control.sm
        activeFocusOnTab: !control.active
        onActiveFocusChanged: if (activeFocus && control.item) control.item.forceActiveFocus(Qt.TabFocusReason)

        Loader {
            id: control
            anchors.fill: parent
            active: tool.visible && tool.enabled && (tool.inUse || tool.activeFocus)
            focus: true
            onLoaded: if (tool.activeFocus) item.forceActiveFocus(Qt.TabFocusReason)
            sourceComponent: IconButton {
                iconName: tool.iconName
                label: tool.label
                size: "sm"
                checked: tool.checked
                focus: true
                onClicked: tool.clicked()
            }
        }
    }

    HoverHandler { id: hover }

    Column {
        id: column
        width: parent.width
        spacing: Theme.field.gap

        Item {
            id: line
            width: parent.width
            readonly property real inputHeight: root.typing ? entry.height : box.height
            implicitHeight: inputHeight + (root.toolsBelow && root.toolsShown ? Theme.field.gap + tools.height : 0)

            T.AbstractButton {
                id: box
                readonly property bool focusPreview: root.focusPreview
                visible: !root.typing
                focus: true
                width: root.width
                implicitWidth: Math.max(Theme.size.panel.sm / 2, implicitContentWidth + leftPadding + rightPadding)
                implicitHeight: Math.max(Theme.textField.height, groupFlow.implicitHeight + 2 * root.inset)
                leftPadding: root.sidePadding
                // The countdown takes its room out of the box's content, so
                // it widens the box only where a combo's caps fill it.
                rightPadding: root.endPadding + (countdownLabel.visible ? countdownLabel.width + Theme.space.sm : 0)
                enabled: root.editable
                focusPolicy: root.editable ? Qt.StrongFocus : Qt.NoFocus
                hoverEnabled: true
                opacity: enabled ? 1 : Theme.opacity.disabled
                Accessible.role: Accessible.Button
                Accessible.name: root.capturing ? "Press keys" : root.keys.length === 0 ? root.placeholder : root.keys.map(key => PageReference.plain(ShortcutLabels.shortcutText(key).text)).join(" or ")
                PointerCursor {}
                // A key click lands mid-box, so only the pointer picks an
                // alternative; a new one keeps being the one edited.
                onClicked: root.edit(root.adding ? root.editing : root.groupAt(box.pressX, box.pressY))
                onActiveFocusChanged: if (!activeFocus) root.stop("focus")
                // The navigator takes the arrows that move among the
                // alternatives, Delete and Space; Page Up, Page Down, Home
                // and End go on to the page around the field. Space, like
                // Enter and Return, reaches the button while no alternative
                // is there for the navigator to activate.
                Keys.onPressed: event => {
                    if (root.capturing) root.pressed(event);
                    else event.accepted = [Qt.Key_Left, Qt.Key_Right, Qt.Key_Delete, Qt.Key_Space].indexOf(event.key) !== -1 && nav.handle(event);
                }
                Keys.onReturnPressed: event => root.enterPressed(event)
                Keys.onEnterPressed: event => root.enterPressed(event)
                Keys.onReleased: event => { if (root.capturing) root.released(event); }

                KeyNav {
                    id: nav
                    focusTarget: box
                    count: root.keys.length
                    currentIndex: root.editing
                    orientation: "horizontal"
                    wrap: false
                    onMoved: index => {
                        root.current = index;
                        root.adding = false;
                    }
                    onActivated: index => root.edit(index)
                    onRemoved: index => { if (root.editable) root.cleared(index); }
                }

                background: Rectangle {
                    radius: Theme.textField.radius
                    color: Theme.textField.background
                    border.width: Theme.textField.border
                    border.color: root.capturing || focusRing.visible ? Theme.textField.focus : box.hovered ? Theme.textField.hover : Theme.textField.borderColor
                    // Resetting retained focus must clear the drawn border immediately.
                    FocusRing { id: focusRing; target: box }
                }

                Label {
                    id: countdownLabel
                    objectName: "listeningCountdown"
                    role: "item"
                    x: box.width - root.endPadding - width
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.textField.placeholder
                    text: root.remaining + " s"
                    visible: root.counting
                }

                // The flow's implicit width is its widest line, which is
                // the widest alternative when one is wider than the box.
                contentItem: Item {
                    implicitWidth: groupFlow.implicitWidth
                    implicitHeight: groupFlow.implicitHeight

                    Flow {
                        id: groupFlow
                        width: parent.width
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.space.sm

                        Repeater {
                            id: groupRepeater
                            model: root.groups

                            Item {
                                id: group
                                required property var modelData
                                required property int index
                                readonly property alias chips: chips
                                implicitWidth: chips.implicitWidth + (separator.visible ? separator.implicitWidth + spacing : 0)
                                implicitHeight: Math.max(separator.visible ? separator.implicitHeight : 0, chips.implicitHeight)
                                // Repeater puts delegates in the Flow; Item.parent
                                // wraps a deleted QObject as null during removal.
                                // https://doc.qt.io/qt-6/qml-qtquick-repeater.html
                                // https://github.com/qt/qtdeclarative/blob/v6.11.2/src/qml/jsruntime/qv4qobjectwrapper_p.h#L242
                                width: parent === null ? 0 : Math.min(implicitWidth, parent.width)
                                readonly property real spacing: Theme.space.sm

                                Label {
                                    id: separator
                                    objectName: "alternativeSeparator"
                                    role: "item"
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.textField.placeholder
                                    text: "or"
                                    visible: group.index > 0
                                }

                                Item {
                                    id: chips
                                    x: separator.visible ? separator.width + group.spacing : 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, group.width - (group.index > 0 ? separator.width + group.spacing : 0))
                                    implicitWidth: comboCaps.naturalWidth + (prompt.visible ? prompt.implicitWidth : 0)
                                    implicitHeight: chipRow.implicitHeight

                                    Rectangle {
                                        id: selectionMark
                                        anchors.fill: parent
                                        anchors.margins: -Theme.space.xxs
                                        radius: Theme.kbd.radius
                                        color: Theme.color.selection
                                        visible: root.groups.length > 1 && group.index === root.editing && (box.activeFocus || root.capturing)
                                    }

                                    Flow {
                                        id: chipRow
                                        width: parent.width
                                        spacing: comboCaps.visible && prompt.visible ? Theme.space.sm : 0
                                        // The caps are the field's value. They
                                        // stand on the box's own fill, which no
                                        // surface publishes, and the selection
                                        // mark shows through their translucent
                                        // fill, so both are handed.
                                        KeyCaps {
                                            id: comboCaps
                                            width: Math.min(naturalWidth, chipRow.width)
                                            shortcut: group.modelData.combo
                                            value: true
                                            onPageActivated: (page, tab) => root.pageActivated(page, tab)
                                            backgroundContext: ({ fill: Theme.textField.background, plate: selectionMark.visible ? Theme.color.selection : "transparent", sheen: "transparent" })
                                        }
                                        Label {
                                            id: prompt
                                            role: root.capturing ? "item" : "kbd"
                                            width: Math.min(implicitWidth, Math.max(0, root.width - box.leftPadding - box.rightPadding))
                                            elide: Text.ElideRight
                                            color: Theme.textField.placeholder
                                            text: group.modelData.text
                                            visible: text !== ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            TextField {
                id: entry
                property bool open: false
                visible: open
                width: box.width
                rightPadding: root.endPadding
                placeholderText: "For example SUPER+SPACE"
                escapeReverts: true
                committedText: root.key
                onAccepted: root.acceptTyped()
            }

            Row {
                id: tools
                opacity: root.toolsShown ? 1 : 0
                x: root.toolsBelow ? 0 : root.width - root.toolsInset - width
                y: root.toolsBelow && root.toolsShown ? line.inputHeight + Theme.field.gap : Math.round((line.inputHeight - height) / 2)
                ToolSlot {
                    iconName: "keyboard"
                    label: "Type the keys"
                    inUse: root.toolsShown
                    visible: root.editable; checked: root.typing
                    onClicked: root.typing ? root.stopTyping() : root.startTyping()
                }
                // Opacity preserves the tool's slot when it is hidden.
                ToolSlot {
                    readonly property bool shown: root.key !== "" && !root.typing
                    iconName: "x"
                    label: root.keys.length > 1 ? "Remove " + PageReference.plain(ShortcutLabels.shortcutText(root.key).text) : "Remove shortcut"
                    inUse: root.toolsShown
                    visible: root.editable; enabled: root.editable && shown
                    opacity: shown ? 1 : 0
                    onClicked: root.cleared(root.editing)
                }
                // Each caller action keeps its place in its order while its
                // state hides it, so every bind row keeps one input width;
                // a Row would pack the shown ones together
                // (https://doc.qt.io/qt-6/qml-qtquick-row.html).
                Item {
                    id: actionRow
                    width: children.reduce((sum, child) => sum + child.width, 0)
                    height: children.reduce((most, child) => Math.max(most, child.height), 0)
                    onChildrenChanged: place()
                    onWidthChanged: place()

                    function place() {
                        let x = 0;
                        for (const child of children) {
                            child.x = x;
                            x += child.width;
                        }
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: Theme.stack.group

            LinkText {
                id: hintText
                readonly property string citation: root.hintIsNotice ? "" : root.hintLink
                readonly property string fileLine: citation.slice(citation.lastIndexOf("/") + 1)
                role: "hint"
                width: parent.width
                // WordWrap keeps an overlong word whole rather than
                // splitting it: https://doc.qt.io/qt-6/qml-qtquick-text.html#wrapMode-prop
                wrapMode: Text.WordWrap
                color: root.hintIsNotice ? Theme.color.danger : Theme.color.warning
                text: citation === "" ? root.hint : root.hint.split(citation).join(fileLine)
                link: fileLine
                visible: text !== ""
                onActivated: root.hintLinkActivated()
                onPageActivated: (page, tab) => root.pageActivated(page, tab)
                Tooltip {
                    text: hintText.linked ? hintText.citation : ""
                    side: "right"
                }
            }

            // The shared action layout takes no room while none shows.
            RowActions {
                id: hintActionRow
                width: parent.width
            }
        }
    }
}
