import QtQuick
import qs.Commons
import qs.Ui

// A list row that shows or hides the content declared inside it: a
// NavigationRow whose click or Space toggles `expanded`, with its
// `trailing` items as the row's accessories and then its chevron, which
// points down while the content is hidden and up while it shows. A row
// that cannot expand draws no chevron and keeps no chevron room, so
// trailing items end on the row's content edge. `chevron` false draws no
// chevron and keeps no room on a row that can expand, which still takes
// its click, plate, pointing hand and keys. The
// content stacks under the row and takes no height while hidden. A control
// among the trailing items or `secondaryActions` takes its own click,
// so pressing it leaves the details alone. The secondary actions remain
// in the header while the details are closed. While `expandable` is false, as
// for a row with nothing to show, the row draws no chevron and takes no
// click, plate or pointing hand (ListItem.clickable). The content starts at
// the page edge for a standalone disclosure or a settings row. A list of
// disclosures declares one ListCursor beside the positioner that holds
// them and names it in each one's `cursor`, which the row takes as a
// ListItem does. Hovering the content releases the header's plate and accent.
Column {
    id: root

    property alias text: row.text
    property alias secondary: row.secondary
    property alias secondaryActions: row.secondaryActions
    property alias info: row.info
    property alias iconName: row.iconName
    // A shared corner count over the icon, "" for none; it takes no row room.
    property string iconCount: ""
    property alias trailing: row.accessories
    property alias trailingOnTitle: row.trailingOnTitle
    property bool expanded: false
    property bool expandable: true
    property bool chevron: true
    // A disclosure among settings rows shares the adjacent rows' edges.
    readonly property bool pageAligned: settingsRow || cursor === null
    property alias cursor: row.cursor
    readonly property alias focusItem: row
    // GroupList places its rows in an inner item. Tools arrives through
    // a Loader in that same item.
    readonly property bool settingsRow: {
        const column = parent instanceof Loader ? parent.parent : parent;
        return column !== null && column.parent instanceof GroupList && column.parent.rowStyle === "settings";
    }
    default property alias content: body.data
    spacing: pageAligned ? Math.max(0, Theme.groupList.dividerRoom - Math.floor(Theme.inkBelow(row)) - Math.floor(Theme.inkAbove(body))) : 0

    // focus-indicator: ListItem draws its FocusRing for the disclosure row
    NavigationRow {
        id: row
        titleInkRole: root.settingsRow ? "label" : "item"
        width: root.width
        leftPadding: root.pageAligned ? 0 : row.sidePadding
        rightPadding: root.pageAligned ? 0 : row.sidePadding
        chevronName: !root.expandable || !root.chevron ? "" : root.expanded ? "chevron-up" : "chevron-down"
        focusPolicy: Qt.StrongFocus
        clickable: root.expandable
        onClicked: if (root.expandable) root.expanded = !root.expanded
        Keys.onReturnPressed: if (root.expandable) root.expanded = !root.expanded
        Keys.onEnterPressed: if (root.expandable) root.expanded = !root.expanded
        Keys.onSpacePressed: if (root.expandable) root.expanded = !root.expanded
        Keys.onRightPressed: if (root.expandable) root.expanded = true
        Keys.onLeftPressed: if (root.expandable) root.expanded = false
        iconOverlay: Loader {
            active: root.iconName !== "" && root.iconCount !== ""
            x: parent.width - width / 2
            y: -height / 2
            sourceComponent: Badge {
                variant: "unread"
                size: "corner"
                text: root.iconCount
                border.color: Theme.surface.level.base.background
            }
        }
    }

    Column {
        id: body
        readonly property real inset: root.pageAligned ? 0 : row.textStart
        x: inset
        width: Math.max(0, root.width - inset - row.rightPadding)
        visible: root.expandable && root.expanded
        bottomPadding: root.pageAligned ? Theme.groupList.paddingY : 0
        // HoverHandler covers its parent, including nested controls:
        // https://doc.qt.io/qt-6/qml-qtquick-hoverhandler.html#hovered-prop
        HoverHandler {
            id: contentHover
            onHoveredChanged: if (hovered && row.cursor !== null) row.cursor.pointerLeave()
        }
    }
}
