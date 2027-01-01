import QtQuick
import QtQuick.Templates as T
import qs.Commons
import qs.Ui

// One row of a list: an optional icon, a text with an optional secondary
// line under it, and `trailing` items at the end, such as a badge or a
// switch. Both lines draw as plain text: a caller hands a row outside text,
// such as a device name or a copied line, and a tag in it is text, never
// markup. Both lines draw at line height 1, `row.lineGap` apart, so the
// pair's glyphs sit on the row's centre with the icon; a row with a
// secondary line is `listItem.twoLineHeight` tall, one without
// `listItem.height`. The template owns the click and `highlighted`; a
// plain row takes no keyboard focus. A composite list owns the keyboard and
// writes its one selection.
// `iconState`, "on" or "off", stands the icon on a round ground that shows
// the item's state, bright or grey (`listItem.iconGround`), and widens the
// icon's room to it. The row is as tall as the ground and the row's padding,
// so a trailing link or button, which is shorter, changes no row's height.
// The icon then keeps the ground's own ink on the plate too. "" draws no
// ground. The caller names the state in words, since a colour alone does
// not.
// `secondaryActions` puts links under the secondary line at the text
// edge. The icon and trailing controls stay beside the summary above them.
//
// A row of a list that declares a ListCursor names it in `cursor`: the
// cursor then draws the plate and travels to the row while the pointer is
// over it or it is `highlighted`, a hover the cursor lets through emits
// `pointed` for a pick list to select the row, and the row enters through
// ListEntrance when it is created, unless `enters` is false, as for a view
// that creates rows as they scroll in. Every list of clickable rows holds a
// cursor, and no row draws a hover of its own; a row without one fills
// only while it is `highlighted`. `lit` is whether the title and icon draw
// in `listItem.selectedForeground`: while
// the plate sits on it, its cursor shown, so the pointed row takes the
// accent and a row the plate left drops it, or, without a cursor, while it
// is `highlighted`; and while it is `active`, the page a navigation list
// shows now, so the shown page stays marked while the plate sits on another
// row. `metadataLit` follows `lit` unless the row keeps its metadata ink.
// A row that draws its own `contentItem` reads `lit` for the same
// colours. Under a rounded theme the side padding, `sidePadding`, grows
// until the content clears the drawn corner. `textStart` is where the row's
// text starts, its padding plus its icon and icon gap, for content a caller
// lines up under the text. `secondaryTone` "danger" draws the secondary
// line in the danger colour, for a state that is a failure, such as a
// stopped printer; "" draws it in its role's colour.
// The secondary line elides on one line. A row whose secondary line is
// what it is read for, such as a schedule, sets `secondaryWraps`: the line
// then breaks only at spaces (LineBreak.atSpaces) onto at most a second
// line, cut with an ellipsis past it, the row grows by that line, and the
// icon stands on the title's line, as a leading icon of variable detail does.
// `titleCentre` is the centre of the title's line in the content item, and
// a row that sets `trailingOnTitle` centres its trailing items on it
// instead of on its lines, as ContentRow's stacked row does.
// A row a click cannot change, such as a detail line, sets `clickable`
// false: a hover puts no plate on it, it takes no press and shows no
// pointing hand, and a trailing control keeps its own hover, pointer, focus
// and click.
// `hoverEnabled` stays on, since a control hands its value to each child
// control that sets none, which would take a trailing RowAction's hover.
// `contentInkAbove()` and `contentInkBelow()` are how far inside its top
// and bottom edges the row's content, its icon, lines and trailing items,
// starts and ends its drawn ink (Theme.inkAbove, Theme.inkBelow), without
// the plate or fill a selection draws. `inkAbove` and `inkBelow` read
// that content for a row that draws no box at rest, one with no cursor and
// not `highlighted`, so a heading under a column of such rows measures from
// the last row's text. A row of a list with a cursor answers its box, since
// the plate may rest on any row and the space around the list must not
// move with it; a list whose plate shows only while it is engaged answers
// for its rows itself (DeviceList). The content's children are placed by
// anchors and its own `x`, not by a positioner, so their `y` is final when
// read.
// keyboard-path: a composite list owns keys and writes highlighted; a plain row is not a tab stop
T.ItemDelegate {
    id: root

    property string iconName: ""
    property string iconState: ""
    property string info: ""
    property string secondary: ""
    property string secondaryTone: ""
    property bool secondaryWraps: false
    // Keep metadata subordinate whether or not the plate is on this row.
    property bool preserveMetadataInk: false
    property string titleInkRole: preserveMetadataInk ? "bodyStrong" : "item"
    // Visual children in Item.data belong to the RowActions positioner.
    // https://doc.qt.io/qt-6/qml-qtquick-item.html#data-prop
    property alias secondaryActions: actions.data
    // Status tags follow the title. Trailing controls keep their own slot.
    property alias titleTags: tags.data
    property alias trailing: trailingRow.data
    // Visual children in data belong to the icon, including overlays:
    // https://doc.qt.io/qt-6/qml-qtquick-item.html#data-prop
    property alias iconOverlay: icon.data
    property ListCursor cursor: null
    property bool active: false
    property bool clickable: true
    property bool enters: cursor !== null
    property bool trailingOnTitle: false
    readonly property bool lit: active || (cursor !== null ? cursor.shown && cursor.placed === root : highlighted)
    readonly property bool metadataLit: lit && !preserveMetadataInk
    readonly property real titleCentre: lines.y + titleLine.y + titleLine.height / 2
    readonly property real sidePadding: Theme.controlPadding(Theme.listItem.paddingX, Theme.listItem.radius, Math.max(secondary !== "" ? Theme.listItem.twoLineHeight : Theme.listItem.height, height), implicitContentHeight)
    readonly property var iconGround: iconState === "" ? null : Theme.listItem.iconGround[iconState]
    readonly property real iconRoom: iconGround === null ? Theme.icon.size.md : Theme.listItem.iconGround.size
    readonly property real textStart: leftPadding + (iconName !== "" ? iconRoom + Theme.listItem.iconGap : 0)

    signal pointed()

    readonly property bool drawsNoBox: cursor === null && !highlighted
    function contentInkAbove() {
        let top = contentItem.height;
        for (const child of contentItem.children) {
            if (!child.visible || child.width <= 0 || child.height <= 0) continue;
            const above = child instanceof Icon ? child.painted[1] : Theme.inkAbove(child);
            top = Math.min(top, child.y + above);
        }
        return contentItem.y + top;
    }
    function contentInkBelow() {
        let bottom = 0;
        for (const child of contentItem.children) {
            if (!child.visible || child.width <= 0 || child.height <= 0) continue;
            const end = child instanceof Icon ? child.painted[3] : child.height - Theme.inkBelow(child);
            bottom = Math.max(bottom, child.y + end);
        }
        return height - contentItem.y - bottom;
    }
    readonly property real inkAbove: drawsNoBox ? contentInkAbove() : 0
    readonly property real inkBelow: drawsNoBox ? contentInkBelow() : 0

    implicitWidth: leftPadding + implicitContentWidth + rightPadding
    implicitHeight: Math.max((secondary !== "" ? Theme.listItem.twoLineHeight : Theme.listItem.height) + secondaryLabel.addedHeight, implicitContentHeight + topPadding + bottomPadding)
    padding: Theme.listItem.paddingY
    leftPadding: sidePadding
    rightPadding: leftPadding
    spacing: Theme.listItem.gap
    hoverEnabled: true
    down: clickable && pressed
    PointerCursor { enabled: root.clickable }
    opacity: (enabled ? 1 : Theme.opacity.disabled) * entrance.progress
    Accessible.name: text

    transform: ListEntrance { id: entrance; motion: root.cursor !== null ? root.cursor.motion : Theme.motion.list }
    Component.onCompleted: if (enters && cursor !== null) entrance.start(cursor.enterSlot(), 0)
    onSecondaryToneChanged: if (secondaryTone !== "" && secondaryTone !== "danger") console.error("ListItem: secondaryTone " + JSON.stringify(secondaryTone) + " is not one of \"\", danger")

    ListCursorRow {
        cursor: root.cursor
        holds: root.highlighted
        enabled: root.cursor !== null && root.clickable
        onPointed: root.pointed()
    }

    contentItem: Item {
        readonly property real summaryOffset: actions.height > 0 ? -(actions.height + lines.spacing) / 2 : 0
        implicitWidth: (root.iconName !== "" ? root.iconRoom + Theme.listItem.iconGap : 0) + Math.max(titleLine.implicitWidth, secondaryLabel.implicitWidth, actions.implicitWidth) + (trailingRow.width > 0 ? trailingRow.width + Theme.listItem.gap : 0)
        implicitHeight: Math.max(root.iconGround === null ? icon.implicitHeight : Theme.listItem.iconGround.size, lines.implicitHeight, trailingRow.implicitHeight)

        Icon {
            id: icon
            visible: root.iconName !== ""
            name: root.iconName
            size: Theme.icon.size.md
            x: (root.iconRoom - width) / 2
            color: root.iconGround !== null ? root.iconGround.foreground : root.lit ? Theme.listItem.selectedForeground : Theme.color.textMuted
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.secondaryWraps ? lines.y + titleLine.y + title.y + title.topForLeadingIcon(height, lines.y + titleLine.y + title.y) - (parent.height - height) / 2 : parent.summaryOffset
            // Under the glyph: a child with a negative z draws before its
            // siblings (https://doc.qt.io/qt-6/qml-qtquick-item.html#z-prop).
            Rectangle {
                z: -1
                visible: root.iconGround !== null
                anchors.centerIn: parent
                width: Theme.listItem.iconGround.size
                height: width
                radius: Theme.radius.full
                color: root.iconGround !== null ? root.iconGround.background : "transparent"
            }
        }
        Column {
            id: lines
            x: icon.visible ? root.iconRoom + Theme.listItem.iconGap : 0
            width: Math.max(0, parent.width - x - (trailingRow.width > 0 ? trailingRow.width + Theme.listItem.gap : 0))
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.row.lineGap
            Item {
                id: titleLine
                visible: root.info === ""
                width: parent.width
                implicitWidth: title.implicitWidth + tagRoom
                implicitHeight: Math.max(title.height, tags.height)
                readonly property real tagRoom: tags.width > 0 ? tags.width + Theme.stack.inline : 0

                Label {
                    id: title
                    role: "item"
                    inkRole: root.titleInkRole
                    textFormat: Text.PlainText
                    text: root.text
                    color: root.lit ? Theme.listItem.selectedForeground : Theme.color.text
                    width: Math.max(0, parent.width - titleLine.tagRoom)
                    elide: Text.ElideRight
                    anchors.verticalCenter: parent.verticalCenter
                }

                Row {
                    id: tags
                    x: Math.min(title.opticalWidth, title.width) + Theme.stack.inline
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.stack.inline
                }
            }
            Loader {
                active: root.info !== ""
                width: parent.width
                sourceComponent: InfoButton {
                    title: root.text
                    info: root.info
                    role: "item"
                    color: root.lit ? Theme.listItem.selectedForeground : Theme.color.text
                    wrapMode: Text.Wrap
                }
            }
            Label {
                id: secondaryLabel
                // The height of the lines after the first, which the row grows by.
                readonly property real addedHeight: lineCount > 1 ? contentHeight * (lineCount - 1) / lineCount : 0
                role: "itemHint"
                color: root.secondaryTone === "danger" ? Theme.color.danger
                    : root.metadataLit ? Theme.listItem.selectedForeground
                    : root.preserveMetadataInk ? Theme.color.textMuted : Theme.text.itemHint.color
                textFormat: Text.PlainText
                text: root.secondary
                spaceWrappedText: root.secondaryWraps ? root.secondary : null
                visible: root.secondary !== ""
                width: parent.width
                wrapMode: root.secondaryWraps ? Text.Wrap : Text.NoWrap
                // Undefined resets Text's own maximum, no cap.
                maximumLineCount: root.secondaryWraps ? 2 : undefined
                elide: Text.ElideRight
            }
            // Column omits a zero-height child, so an empty slot leaves
            // the two-line row's spacing alone.
            // https://doc.qt.io/qt-6/qml-qtquick-column.html#details
            RowActions {
                id: actions
                width: parent.width
            }
        }
        Row {
            id: trailingRow
            spacing: Theme.listItem.gap
            x: parent.width - width
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.trailingOnTitle ? root.titleCentre - parent.height / 2 : parent.summaryOffset
        }
    }

    background: Rectangle {
        radius: Theme.listItem.radius
        color: root.cursor === null && root.highlighted ? (root.down ? Theme.listItem.selectedPressed : Theme.listItem.selected) : "transparent"
        FocusRing { target: root }
    }
}
