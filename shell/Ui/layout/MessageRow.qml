import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// One message or ask: a fixed avatar, name and time, then its text. A
// source link stands apart from the small secondary buttons that answer it:
// at the right end of their line while it fits there `stack.page` clear of
// them, else on its own line under them, and alone under the text in a row
// with no buttons.
// Buttons take { id, label, disabledReason }; each keeps the shared reason,
// keyboard and focus behavior. The row itself takes no click or focus.
// An entry with `iconName` draws as a small ghost IconButton instead, after
// the text buttons, `label` its accessible name and `tooltip`, when set,
// its tooltip and description; a line of icons alone stands
// `stack.inline` apart, as a header's icon buttons do. `places`, a list
// of { iconName, label }, draws one small IconButton for each place the
// message stands in, at the right end of the sender's line, `label` its
// name and tooltip; a press emits `placeActivated` with its index.
// The avatar draws only while `initials` or `avatarIcon` names one; without
// it the name reads as a muted hint over the title, as a card's source
// line does. `turn` draws a conversation turn instead, with no avatar, name
// or time, the name staying the row's accessible name: "own", the person's
// turn, right-aligned on the low-emphasis fill, `color.surfaceRaised`, with
// no border and the surface corner, as wide as its text but never within
// `messageRow.turnLead` of the row's start; "reply", the other side's turn,
// as text across the row. An unknown turn is logged and drawn as a row.
// The avatar and text stand `messageRow.paddingX` in from each side and
// `messageRow.paddingY` from the top and bottom; a row that is not
// `padded`, such as one a Card already pads, reaches its edges. A turn's
// text keeps the content edge as its sides, as a heading or a notice
// beside it does: a reply's text reaches the row's sides, and an own
// turn's fill reaches its end side and pads its text inside.
// `titleLines` and `bodyLines` cut the title and body at that many lines
// with an ellipsis (0 keeps the text whole). `bodyTruncated` says the body
// was cut, and `cutHint`, when set, says under it how to read the rest.
// `bodyComponent` draws an item in the body's place, such as Jarvis's
// words as it speaks them. `marked` stands the row on the
// `messageRow.mark` plate, its whole box, fading in
// and out over `motion.duration.slow`; a padded turn's plate reaches
// `markOutset` past each side, so the marked text keeps a clearance.
Item {
    id: root

    property string sender: ""
    property string timeText: ""
    property string initials: ""
    property string avatarIcon: ""
    property string title: ""
    property int titleLines: 0
    property string bodyText: ""
    property string linkText: ""
    property var places: []
    property string stateText: ""
    property string stateTone: "neutral"
    property string above: ""
    property var actions: []
    property int bodyLines: 0
    readonly property bool bodyTruncated: bodyLabel.truncated
    property Component bodyComponent: null
    property string cutHint: ""
    property bool marked: false
    property string turn: ""
    property bool padded: true
    readonly property bool own: turn === "own"
    readonly property bool hasAvatar: turn === "" && (initials !== "" || avatarIcon !== "")
    readonly property Item linkControl: sourceLink
    readonly property real avatarSize: Theme.size.control.sm
    readonly property real paddingY: padded ? Theme.messageRow.paddingY : 0
    readonly property real paddingX: padded && turn !== "reply" ? Theme.messageRow.paddingX : 0
    // A turn's plate clearance outside its sides: the room an outside
    // focus ring takes (FocusRing `outside`), which a container keeps clear
    // of its clip for that ring, as Pane does (`ringRoom`).
    readonly property real markOutset: padded && turn !== "" ? Theme.focusRing.offset + Theme.focusRing.width : 0
    // An own turn's fill: its text's natural width and padding, short of
    // the turn lead. A text's implicit width is its unwrapped width, so the
    // fill never reads its own wrapped width.
    readonly property real ownWidth: Math.max(0, Math.min(bodyLabel.implicitWidth + 2 * paddingX, width - Theme.messageRow.turnLead))
    readonly property real contentX: own ? width - ownWidth + paddingX : paddingX + (hasAvatar ? avatarSize + Theme.stack.group : 0)

    signal sourceActivated()
    signal placeActivated(int index)
    signal actionTriggered(string id)

    readonly property var textKeys: actions.filter(action => !action.iconName).map(action => String(action.id))
    readonly property var iconKeys: actions.filter(action => !!action.iconName).map(action => String(action.id))

    // The control that draws `actions[index]`, or null.
    function actionAt(index) {
        const action = actions[index];
        if (action === undefined) return null;
        const icon = !!action.iconName;
        return (icon ? iconItems : actionItems).itemAt((icon ? iconKeys : textKeys).indexOf(String(action.id)));
    }
    // Read payloads from the owner to support Quickshell 0.3.1 even when
    // actions move and their current reason changes.
    function actionOf(key) {
        return actions.find(action => String(action.id) === String(key))
            || ({ id: "", label: "", iconName: "", disabledReason: "This action is no longer available." });
    }
    function checkTurn() {
        if (turn !== "" && turn !== "own" && turn !== "reply") console.error("MessageRow: no turn named " + JSON.stringify(turn));
    }
    onTurnChanged: checkTurn()
    Component.onCompleted: checkTurn()
    Accessible.name: sender

    implicitHeight: content.implicitHeight + 2 * paddingY

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -root.markOutset
        anchors.rightMargin: -root.markOutset
        radius: Theme.listItem.radius
        color: Theme.messageRow.mark
        opacity: root.marked ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion.duration.slow } }
    }

    Rectangle {
        visible: root.own
        x: root.width - root.ownWidth
        width: root.ownWidth
        height: root.height
        radius: Theme.card.radius
        color: Theme.color.surfaceRaised
    }

    AvatarGroup {
        id: avatar
        visible: root.hasAvatar
        x: root.paddingX
        y: root.paddingY
        size: root.avatarSize
        initialsShare: Theme.text.hint.size / root.avatarSize
        people: [{ initials: root.avatarIcon === "" ? root.initials : "" }]
    }
    Icon {
        visible: root.hasAvatar && root.avatarIcon !== ""
        name: root.avatarIcon
        size: Theme.icon.size.md
        color: Theme.avatarGroup.foreground
        anchors.centerIn: avatar
    }
    Column {
        id: content
        x: root.contentX
        y: root.paddingY
        width: Math.max(0, root.width - x - root.paddingX)
        spacing: Theme.row.lineGap

        Label {
            visible: root.above !== ""
            width: parent.width
            role: "hint"
            text: root.above
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            wrapMode: Text.Wrap
        }
        Item {
            visible: root.turn === ""
            width: parent.width
            height: Math.max(root.hasAvatar ? root.avatarSize : 0, names.implicitHeight, state.visible ? state.height : 0, placeRow.height)
            Flow {
                id: names
                width: Math.max(0, parent.width - (state.visible ? state.width + Theme.stack.inline : 0) - (placeRow.width > 0 ? placeRow.width + Theme.stack.inline : 0))
                spacing: Theme.stack.inline
                anchors.verticalCenter: parent.verticalCenter
                Label {
                    id: senderLabel
                    role: root.hasAvatar ? "bodyStrong" : "hint"
                    color: root.hasAvatar ? typography.color : Theme.color.textMuted
                    text: root.sender
                    textFormat: Text.PlainText
                    width: Math.min(implicitWidth, parent.width)
                    wrapMode: Text.Wrap
                }
                Item {
                    width: Math.min(timeLabel.implicitWidth, parent.width)
                    height: Math.max(senderLabel.implicitHeight, timeLabel.implicitHeight)
                    Label {
                        id: timeLabel
                        role: "hint"
                        text: root.timeText
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        width: parent.width
                        wrapMode: Text.Wrap
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
            Badge {
                id: state
                visible: root.stateText !== ""
                text: root.stateText
                tone: root.stateTone
                width: Math.min(implicitWidth, parent.width)
                anchors.right: placeRow.width > 0 ? placeRow.left : parent.right
                anchors.rightMargin: placeRow.width > 0 ? Theme.stack.inline : 0
                anchors.verticalCenter: parent.verticalCenter
            }
            Row {
                id: placeRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.stack.inline
                Repeater {
                    // The count, so a list read again keeps its icons and
                    // the focus on them.
                    model: root.places.length
                    IconButton {
                        required property int index
                        readonly property var place: root.places[index] ?? ({ iconName: "link", label: "Open link" })
                        size: "sm"
                        iconName: place.iconName
                        label: place.label
                        onClicked: root.placeActivated(index)
                    }
                }
            }
        }
        Label {
            visible: root.title !== ""
            width: parent.width
            role: "bodyStrong"
            maximumLineCount: root.titleLines > 0 ? root.titleLines : undefined
            elide: root.titleLines > 0 ? Text.ElideRight : Text.ElideNone
            text: root.title
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
        Label {
            id: bodyLabel
            visible: root.bodyText !== ""
            width: parent.width
            role: "body"
            // Undefined resets Text's own maximum, no cap.
            maximumLineCount: root.bodyLines > 0 ? root.bodyLines : undefined
            elide: root.bodyLines > 0 ? Text.ElideRight : Text.ElideNone
            text: root.bodyText
            textFormat: Text.PlainText // Source text can contain markup.
            wrapMode: Text.Wrap
        }
        Label {
            visible: root.bodyTruncated && root.cutHint !== ""
            width: parent.width
            role: "hint"
            text: root.cutHint
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
        Loader {
            id: bodySlot
            active: root.bodyComponent !== null
            visible: active
            width: parent.width
            sourceComponent: root.bodyComponent
        }
        Item {
            id: answers
            readonly property bool hasButtons: root.actions.length > 0
            readonly property bool hasLink: root.linkText !== ""
            // The buttons' one-line width and the link's unwrapped width
            // read no width of this item, so the choice holds no loop.
            readonly property bool linkBeside: hasButtons && hasLink
                && buttons.lineWidth + Theme.stack.page + sourceLink.implicitWidth <= width
            readonly property real rowTop: hasButtons ? Theme.stack.inline : 0
            readonly property real rowHeight: Math.max(buttons.implicitHeight, linkBeside ? sourceLink.height : 0)
            visible: hasButtons || hasLink
            width: parent.width
            implicitHeight: hasLink && !linkBeside ? sourceLink.y + sourceLink.height : rowTop + rowHeight
            RowActions {
                id: buttons
                visible: answers.hasButtons
                y: answers.rowTop + (answers.rowHeight - implicitHeight) / 2
                width: answers.linkBeside ? lineWidth : parent.width
                gap: root.textKeys.length === 0 ? Theme.stack.inline : Theme.stack.page
                Repeater {
                    id: actionItems
                    // Stable keys preserve focused controls on republication.
                    model: ScriptModel { values: root.textKeys }
                    Button {
                        required property var modelData
                        readonly property var actionData: root.actionOf(modelData)
                        text: actionData.label
                        variant: "secondary"
                        size: "sm"
                        disabledReason: actionData.disabledReason === undefined ? "" : actionData.disabledReason
                        onClicked: root.actionTriggered(actionData.id)
                    }
                }
                Repeater {
                    id: iconItems
                    model: ScriptModel { values: root.iconKeys }
                    IconButton {
                        required property var modelData
                        readonly property var actionData: root.actionOf(modelData)
                        readonly property string sentence: actionData.tooltip === undefined ? "" : actionData.tooltip
                        size: "sm"
                        iconName: actionData.iconName
                        label: actionData.label
                        tooltip: sentence === "" ? actionData.label : sentence
                        Accessible.description: sentence
                        disabledReason: actionData.disabledReason === undefined ? "" : actionData.disabledReason
                        onClicked: root.actionTriggered(actionData.id)
                    }
                }
            }
            // After the buttons, so Tab reaches it in the order it reads.
            LinkText {
                id: sourceLink
                visible: answers.hasLink
                width: answers.linkBeside ? implicitWidth : parent.width
                x: answers.linkBeside ? parent.width - width : 0
                y: answers.linkBeside ? answers.rowTop + (answers.rowHeight - height) / 2
                    : answers.hasButtons ? answers.rowTop + buttons.implicitHeight + Theme.row.lineGap : 0
                text: root.linkText
                link: root.linkText
                wrapMode: Text.Wrap
                onActivated: root.sourceActivated()
                // A label that resembles a page reference cannot replace the
                // original source destination the caller holds.
                onPageActivated: (page, tab) => root.sourceActivated()
            }
        }
    }
}
