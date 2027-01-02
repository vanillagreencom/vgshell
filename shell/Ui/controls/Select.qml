import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import Quickshell
import qs.Commons
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// A dropdown choice. `model` is a list of strings, or of objects with
// `textRole` naming the text; `currentIndex` is the choice. A click, Space
// or Enter opens the list in its own surface under the control; Up and
// Down move the highlight there and Enter chooses, a click chooses, and a
// press outside or Escape closes it (DismissScope). Each entry is a
// MenuItem: one ListCursor draws the highlight, as a menu's does, and
// travels between entries, a hover moves it once the pointer moves
// (ListCursor) and scrolls nothing, and the chosen entry draws the menu's
// check mark. With the list closed, Up and Down on the focused control
// move the choice. The list opens on the control's edges, as wide as it,
// and draws through MenuList, as a Menu's does: its entries stand
// `menu.inset` inside the window's edge on all four sides, and the window's
// rounded interior cuts them; an entry's leading padding is the control's
// less that inset, so its text starts where the control's does. The entry
// count, not the page, sets where the entries end, so a field drawn under
// the list can end just below them; the inset under the last entry is at
// least the gap above the list, a field's border and the list's own, so
// the list's fill covers that field's edge, which would otherwise show as a
// second line under the list's border. A list taller than
// `menu.maxHeight` scrolls under the module's embedded bar, which draws
// over the strip each entry keeps clear at its end while the bar shows.
// The control draws like a text field; the template owns its
// click, hover and focus. The closed control elides a long choice on one
// line. Its accessible name and its open list keep the whole choice.
// List entries can wrap at spaces (MenuItem). Page Up and
// Page Down in the open list step by one-line entries, so over wrapped
// entries a page moves fewer. With nothing to choose the list never opens, so
// no popup repeats what the closed control says, and nothing promises it
// will: the pointer stays the arrow and the chevron draws in the disabled
// text colour. With `emptyText` set, the control reads that text dimmed.
// With entries to choose,
// none chosen (`currentIndex` outside the model) and `placeholderText` set,
// the control reads that text dimmed, and the list opens with no entry
// highlighted; Down then moves to the first entry. A set `disabledReason`
// disables the control: it stays a Tab stop, its list never opens, as with
// nothing to choose, a key moves no choice, it draws faded with no hover
// outline, and it shows the reason on hover and keyboard focus
// (DisabledReason).
// With `menu` set, a Menu declared inside it whose entries the owner checks,
// the control stands for several choices: it reads `summary` and opens that
// menu in place of its own list.
// `iconRole` names the field of a model entry that holds the name of an
// icon the entry leads with, such as an Add entry's plus mark. With
// `entryAction` set, { iconName, label }, each entry whose `actionRole`
// field is true draws an icon button at its end, labelled with the action
// and the entry's text, such as Play Puck: a click on it, or Enter or
// Space while the keyboard is on it, emits `entryActionActivated` with the
// entry's index and chooses nothing. In the open list Right moves the
// keyboard from the highlighted entry to its button and Left back; Up and
// Down move the highlight and take the keyboard back to the entry, and no
// arrow presses the button (docs/architecture/design-system.md § Keyboard).
// The button of the entry last pressed draws checked while the list stays
// open. A `quiet` select stands inside another control's box, as a message
// box's model choice does: it draws no fill and, at rest, no outline, reads
// its choice in `color.textMuted` at full strength, is as wide as its
// choice, and opens a list at least as wide as a plain select.
T.AbstractButton {
    id: root

    property bool quiet: false
    readonly property real minimumWidth: quiet ? 0 : Theme.field.minWidth
    readonly property real maximumWidth: Theme.control.maxWidth
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property var model: []
    // A caller that binds currentIndex updates its state in activated.
    property int currentIndex: selection.index
    property string textRole: ""
    property Item menu: null
    property string summary: ""
    property bool searchable: false
    property string disabledReason: ""
    readonly property DisabledReason lock: lockState
    readonly property int count: Array.isArray(model) ? model.length : 0
    readonly property bool opens: (menu !== null || count > 0) && !lockState.locked
    readonly property string currentText: menu !== null ? summary : textAt(currentIndex)
    readonly property bool listOpen: menu !== null ? menu.opened : list.visible
    property bool counted: false
    readonly property string typed: closedNav.typed
    property string emptyText: ""
    readonly property bool showsEmpty: count === 0 && emptyText !== ""
    property string placeholderText: ""
    property string iconRole: ""
    property var entryAction: null
    property string actionRole: ""
    // Whether the keyboard is on the highlighted entry's button.
    readonly property bool entryActionFocused: entries.actionFocused
    // The index of the entry whose button was pressed last, -1 for none.
    readonly property int pressedAction: entries.pressedAction
    readonly property bool showsPlaceholder: count > 0 && !(currentIndex >= 0 && currentIndex < count) && placeholderText !== ""
    // A user choice only. Model and binding updates never emit this.
    signal activated(int index)
    // The list opened, so an owner can refresh the model it shows.
    signal opened()
    // The button of the entry at INDEX was pressed (entryAction).
    signal entryActionActivated(int index)

    QtObject {
        id: selection
        property int index: 0
    }

    function share(open) {
        if (open === counted) return;
        counted = open;
        if (open) OverlayState.opened(); else OverlayState.closed();
    }
    Component.onDestruction: share(false)
    readonly property color outline: focusRing.visible || listOpen ? Theme.textField.focus : hovered ? Theme.textField.hover
        : quiet ? "transparent" : Theme.textField.borderColor
    readonly property real sidePadding: Theme.controlPadding(Theme.textField.paddingX, Theme.textField.radius, Math.max(Theme.textField.height, height), shown.lineBox)
    // The open list's frame (MenuList).
    readonly property alias frame: listFrame
    property string searchText: ""
    readonly property var searchRows: {
        if (!searchable) return [];
        const query = searchText.trim().toLocaleLowerCase();
        const rows = [];
        for (let i = 0; i < count; ++i)
            if (textAt(i).toLocaleLowerCase().indexOf(query) !== -1) rows.push(i);
        return rows;
    }
    function sourceIndex(index) { return searchable ? (searchRows[index] ?? -1) : index; }
    onSearchRowsChanged: {
        if (!list.visible) return;
        listFrame.plate.rebuilt();
        entries.highlightIndex = searchRows.length > 0 ? 0 : -1;
        entries.positionViewAtBeginning();
    }

    // Whether the entry at INDEX draws the entry action's button.
    function actionAt(index) {
        if (entryAction === null || actionRole === "" || index < 0 || index >= count) return false;
        const entry = model[index];
        return entry !== null && typeof entry === "object" && entry[actionRole] === true;
    }
    function iconAt(index) {
        if (iconRole === "" || index < 0 || index >= count) return "";
        const entry = model[index];
        return entry !== null && typeof entry === "object" && typeof entry[iconRole] === "string" ? entry[iconRole] : "";
    }
    function pressAction(index) {
        if (!actionAt(index)) return;
        entries.pressedAction = index;
        entryActionActivated(index);
    }

    function textAt(index) {
        if (index < 0 || index >= count) return "";
        const entry = model[index];
        if (textRole !== "" && entry !== null && typeof entry === "object") return String(entry[textRole]);
        return String(entry);
    }

    function choose(index) {
        if (index < 0 || index >= count) return;
        selection.index = index;
        activated(index);
        list.visible = false;
    }

    function openList() {
        if (!opens) return;
        // The cursor lands on the choice rather than travelling from where
        // the last opening left it.
        listFrame.plate.disarm();
        listFrame.plate.snap();
        entries.actionFocused = false;
        entries.pressedAction = -1;
        if (searchable) searchText = "";
        const index = searchable ? searchRows.indexOf(currentIndex) : currentIndex;
        entries.highlightIndex = searchable && index < 0 ? 0 : index;
        list.visible = true;
        if (index >= 0 && index < entries.count) entries.positionViewAtIndex(index, ListView.Contain);
        else entries.positionViewAtBeginning();
        if (!searchable) entries.forceActiveFocus();
        opened();
    }

    // The open list's rectangle in the coordinates of the window the
    // control draws in, as JSON, or "closed".
    function listGeometry() {
        if (!list.visible) return "closed";
        const p = entries.mapToGlobal(-entries.x, -entries.y);
        return JSON.stringify([p.x, p.y, list.width, list.height]);
    }

    implicitWidth: quiet ? implicitContentWidth + leftPadding + rightPadding : Theme.size.panel.sm / 2
    implicitHeight: Theme.textField.height
    leftPadding: sidePadding
    rightPadding: sidePadding + Theme.icon.size.sm + Theme.textField.gap
    hoverEnabled: !lockState.locked
    // A disabled HoverHandler is never hovered, so Qt takes no cursor from
    // it and the arrow of the surface under the control shows.
    PointerCursor { enabled: root.opens }
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : Theme.opacity.disabled
    Accessible.name: shown.text
    onClicked: {
        if (menu !== null) menu.toggle(KeyNavLogic.opener(root));
        else if (list.visible) list.visible = false;
        else openList();
    }
    Keys.onPressed: event => {
        if (lockState.locked) event.accepted = lockState.takeKey(event);
        // The button's own Space opens the menu; Enter does as well.
        else if (menu !== null) event.accepted = (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && KeyNavLogic.activate(root);
        else event.accepted = closedNav.handle(event);
    }

    property KeyNav closedNav: KeyNav {
        focusTarget: root
        count: root.count
        currentIndex: root.currentIndex
        wrap: false /* closed select */
        labelAt: root.searchable ? null : index => root.textAt(index)
        onMoved: index => root.choose(index)
        onActivated: root.openList()
    }

    contentItem: Label {
        id: shown
        text: root.showsEmpty ? root.emptyText : root.showsPlaceholder ? root.placeholderText : root.currentText
        // Qt elides plain text at the given width and keeps the source text
        // for the accessible name. https://doc.qt.io/qt-6/qml-qtquick-text.html#elide-prop
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        role: "item"
        color: root.showsEmpty || root.showsPlaceholder ? Theme.textField.placeholder : root.quiet ? Theme.color.textMuted : shown.typography.color
        opacity: lockState.fade
        verticalAlignment: Text.AlignVCenter
    }

    indicator: Icon {
        name: "chevron-down"
        size: Theme.icon.size.sm
        color: root.opens ? Theme.textField.icon : Theme.color.textDisabled
        x: root.width - width - root.sidePadding
        y: (Theme.textField.height - height) / 2
        opacity: lockState.fade
    }

    background: Rectangle {
        radius: Theme.textField.radius
        color: root.quiet ? "transparent" : lockState.faded(Theme.textField.background)
        border.width: Theme.textField.border
        border.color: lockState.faded(root.outline)
        // Resetting retained focus must clear the drawn border immediately.
        FocusRing { id: focusRing; target: root }
    }

    PopupWindow {
        id: list

        anchor.item: root
        anchor.edges: Edges.Bottom | Edges.Left
        anchor.gravity: Edges.Bottom | Edges.Right
        anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
        anchor.margins.bottom: -Theme.select.gap
        readonly property bool sharesGrab: PopupGrab.shares(root)
        grabFocus: !sharesGrab
        visible: false
        color: "transparent"
        // The field's width, a quiet one's at least a plain one's, never wider
        // than the output's room.
        implicitWidth: Math.max(1, OverlayState.widthFor(root, root.quiet ? Math.max(root.width, Theme.size.panel.sm / 2) : root.width))
        implicitHeight: Math.max(1, Math.min(Theme.menu.maxHeight, entries.contentHeight + searchHeader.height) + listFrame.chrome)
        onVisibleChanged: root.share(visible)

        DismissScope {
            popup: list
            anchor: root

            MenuList {
                id: listFrame
                view: entries

                ListView {
                    id: entries
                    model: root.searchable ? root.searchRows : root.model
                    clip: true
                    // A vertical ListView sets each entry's x to 0; its side
                    // margins stand the entries at the frame's inset (a run
                    // under qmltestrunner, Qt 6.12).
                    leftMargin: listFrame.rowInset
                    rightMargin: listFrame.rowInset
                    focus: !root.searchable
                    // openNav owns the keys.
                    keyNavigationEnabled: false
                    boundsBehavior: Flickable.StopAtBounds
                    acceptedButtons: Qt.NoButton
                    TouchpadScroll { view: entries }
                    // The bar's own test, so an entry keeps the bar's strip exactly
                    // while the bar shows.
                    readonly property bool overflowing: listBar.needed
                    // The highlighted entry, which a key and a hover move. It is
                    // not the view's currentIndex: a ListView scrolls to keep a
                    // new current item in view as its highlight moves there, so
                    // a hover over an entry part way past the bottom would scroll
                    // the list (design-system.md § Pointer).
                    // Only a key move, through openNav, and an opening scroll an
                    // entry into view.
                    property int highlightIndex: -1
                    // Whether the keyboard is on the highlighted entry's button
                    // (entryAction), and the entry whose button was pressed last.
                    property bool actionFocused: false
                    property int pressedAction: -1
                    onHighlightIndexChanged: actionFocused = false
                    // A key moves the highlight: the pointer resting over the list
                    // takes it again only once it moves. Right and Left move the
                    // keyboard between the highlighted entry and its button, and
                    // Enter or Space presses the button while the keyboard is on
                    // it; every other key goes to the list's navigation.
                    Keys.onPressed: event => {
                        // Up and Down take the keyboard back to the entry even
                        // at the list's end, where the highlight stays put.
                        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) entries.actionFocused = false;
                        if (root.actionAt(root.sourceIndex(entries.highlightIndex)) && event.modifiers === Qt.NoModifier) {
                            if (event.key === Qt.Key_Right && !entries.actionFocused) { entries.actionFocused = true; event.accepted = true; return; }
                            if (event.key === Qt.Key_Left && entries.actionFocused) { entries.actionFocused = false; event.accepted = true; return; }
                            if (entries.actionFocused && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].indexOf(event.key) !== -1) {
                                root.pressAction(root.sourceIndex(entries.highlightIndex));
                                event.accepted = true;
                                return;
                            }
                        }
                        event.accepted = openNav.handle(event);
                    }

                    property KeyNav openNav: KeyNav {
                        count: entries.count
                        currentIndex: entries.highlightIndex
                        wrap: false /* open select */
                        viewHeight: entries.height
                        rowHeight: Theme.menu.item.height
                        labelAt: index => root.textAt(root.sourceIndex(index))
                        cursor: listFrame.plate
                        onMoved: index => {
                            entries.highlightIndex = index;
                            entries.positionViewAtIndex(index, ListView.Contain);
                        }
                        onActivated: index => root.choose(root.sourceIndex(index))
                    }

                    delegate: MenuItem {
                        id: entry
                        required property int index
                        readonly property int sourceIndex: root.sourceIndex(index)

                        // The scroll bar's strip. A delegate that outlives its
                        // list while it tears down reads none.
                        readonly property real gutter: entries !== null && entries.overflowing ? Theme.scrollArea.gutter : 0

                        width: ListView.view.width - 2 * listFrame.rowInset
                        leftPadding: root.sidePadding - listFrame.inset
                        barRoom: entry.gutter + (action.visible ? action.width + spacing : 0)
                        text: root.textAt(sourceIndex)
                        iconName: root.iconAt(sourceIndex)
                        checked: sourceIndex === root.currentIndex
                        highlighted: index === entries.highlightIndex
                        cursor: listFrame.plate
                        onPointed: entries.highlightIndex = entry.index
                        onClicked: root.choose(sourceIndex)
                        // The view gives its current item the focus, and a
                        // MenuItem takes Return and Enter as its own click, so an
                        // entry hands every key to the list's navigation first,
                        // which chooses the highlighted entry rather than the
                        // view's current entry.
                        Keys.forwardTo: [entries]

                        // The entry action's button, in the strip the entry keeps
                        // clear at its end (barRoom), before the scroll bar's,
                        // beside the entry's first line. Only an entry that
                        // offers the action builds one.
                        Loader {
                            id: action
                            active: root.actionAt(entry.sourceIndex)
                            visible: active
                            y: entry.firstLineCentre - height / 2
                            x: entry.width - entry.gutter - width - Theme.border.thin
                            // keyboard-path: the open list's Right moves to it and Enter or Space presses it (entries Keys.onPressed)
                            sourceComponent: IconButton {
                                size: "sm"
                                iconName: root.entryAction === null ? "" : root.entryAction.iconName
                                label: root.entryAction === null ? "" : root.entryAction.label + " " + entry.text
                                checked: entries.pressedAction === entry.sourceIndex
                                focusPreview: entry.highlighted && entries.actionFocused
                                focusPolicy: Qt.NoFocus
                                onClicked: root.pressAction(entry.sourceIndex)
                            }
                        }
                    }

                    HoverHandler { id: listHover }

                    ScrollBar {
                        id: listBar
                        flickable: entries
                        hovered: listHover.hovered
                    }
                }
            }
            // MenuList parents the view to its masked interior on completion;
            // keep its top inset and make room for the search header there.
            Binding {
                target: entries.anchors
                property: "topMargin"
                value: listFrame.rowInset + searchHeader.height
                when: searchHeader.active
            }
            Loader {
                id: searchHeader
                active: root.searchable && list.visible
                x: listFrame.inset
                y: listFrame.inset
                width: parent.width - 2 * listFrame.inset
                height: item === null ? 0 : item.implicitHeight
                // Loader creates the input only after its popup opens. Read
                // the ready item in loaded, not while the Loader is inactive.
                // https://doc.qt.io/qt-6/qml-qtquick-loader.html#loaded-signal
                onLoaded: item.takeSearchFocus()
                sourceComponent: Column {
                    function takeSearchFocus() { search.forceActiveFocus(); }

                    TextField {
                        id: search
                        objectName: "select-search"
                        variant: "search"
                        searchUnderline: false
                        leadingIcon: "search"
                        placeholderText: "Search"
                        Accessible.name: placeholderText
                        text: root.searchText
                        // Qt emits textEdited only for user edits, not
                        // when the picker resets or seeds the query.
                        // https://doc.qt.io/qt-6/qml-qtquick-textinput.html#textEdited-signal
                        onTextEdited: root.searchText = text
                        Keys.onUpPressed: event => { event.accepted = entries.openNav.handle(event); }
                        Keys.onDownPressed: event => { event.accepted = entries.openNav.handle(event); }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)
                                event.accepted = entries.openNav.handle(event);
                        }
                        onAccepted: root.choose(root.sourceIndex(entries.highlightIndex))
                    }
                    Label {
                        visible: root.searchRows.length === 0
                        x: root.sidePadding
                        height: Theme.menu.item.height
                        verticalAlignment: Text.AlignVCenter
                        role: "hint"
                        text: "Nothing found"
                    }
                }
            }
        }
    }

    readonly property AnchorTracker tracker: AnchorTracker { popup: list; anchor: root }

    DisabledReason { id: lockState; control: root }
}
