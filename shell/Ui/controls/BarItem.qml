import QtQuick
import Quickshell
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.Commons
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// One item of the bar: a workspace pill or a widget's button. It is
// `bar.item.height` tall and its content, `bar.item.paddingX` in from each
// side, is an optional icon `bar.item.icon` wide at full opacity or a
// spinner in its place, or a short `caption` word there instead, an
// optional `text`, and an optional second reading, `detail`, drawn in the
// `bar` role in `tone`, the same way in every widget. A value at
// `textLevel` or `detailLevel` "warning" or "danger" draws in that state
// colour, and the icon or caption draws in the most severe level of the
// values shown and the count, so it turns red exactly when a value beside
// it or the count does. At the normal level the icon draws in `iconTone`,
// `tone` unless set, so a state the widget holds, such as Stay awake, can
// mark its icon in `bar.active` while the values keep `tone`. A `separator` draws flush between text and detail
// in `bar.item.separator`, never a state colour; without one the two keep
// the item gap. A reading that changes, `text` with `textSample` or
// `detail` with `detailSample`, is a `Reading` whose sample is the widest
// form it takes. The content holds the width it lays out to with every
// reading at its sample and draws right aligned in it, so spare room sits
// before the icon, the icon stays beside its number, and the item keeps
// its width as the reading changes. A reading without a sample holds no
// room. `stacked`, with both text and detail shown, draws the text over
// the detail on two short lines, `bar.stacked.size` text in
// `bar.stacked.lineHeight` boxes, in mixed case, since a reading carries a
// unit such as "MB/s" an uppercase role would change, and with no
// separator. With an icon, each line draws its own in place of the item's
// one icon: `iconName` before the text and `detailIconName` before the
// detail, `bar.stacked.icon` wide at the `bar.stacked.iconStroke` line, in
// that line's own level colour, `bar.item.gap` from its reading; a line
// whose icon name is empty draws none. With a caption, each line draws
// its own label in that place instead, `caption` before the text and
// `detailCaption` before the detail, at the stacked size in that line's
// own level colour, in one column as wide as the wider label, so both
// readings start at one edge. A spinner stays left of the two lines, which
// then draw neither. The lines left align in a block, and the held
// width is the wider line at its sample, so the room sits before the
// block and both lines fit inside the item. The item is as wide as its
// padding and what it draws, and reserves no room after it. The item is
// never narrower than it is tall. An icon alone centres in a square.
//
// `count`, a whole number as text, draws Badge's unread count at its
// `corner` size, over the top right of the icon's ink. It reads "9+"
// above 9 and takes its fill from `countLevel` (Badge.qml). The state
// dot sits beside the count. On a narrow glyph the count and dot
// straddle the right edge of the ink, the count above the dot. Only
// the overhang adds width, on the right. "" draws no badge. The tooltip and
// the item's accessible name leave the count out: a widget with a count
// names it in its `label` and `tooltip`.
//
// The tooltip reads `tooltip` as its title and
// `tooltipDetails` as its quieter detail lines. A page or file reference
// in either (PageReference) draws as a link, which the pointer and the keyboard reach (Tooltip.qml),
// and activating it emits `tooltipPageActivated` with its page and tab,
// which a bar widget hands to `frame.openPage`. `active` fills it with
// `bar.active`, as the focused workspace; otherwise a press fills it with
// `bar.item.pressed`, and hover draws no fill, so the bar stays still
// under a passing pointer. The template owns the click, hover and focus,
// and the ring shows for keyboard focus. A press anywhere down the bar's
// height over the item is its press, though it draws `bar.item.height`
// tall (`hitBand`).
T.AbstractButton {
    id: root

    // A bar reading that changes: `sample` is the widest form it takes.
    // It draws at its own width; `room` is how much wider the sample lays
    // out in its own font, the room the row it sits in holds before its
    // start, so the reading's glyphs stay beside what precedes them. An
    // empty sample, or a hidden reading, holds nothing. An unshown Text
    // measures the sample, not TextMetrics: a Text's width counts a last
    // glyph's ink past its advance, which TextMetrics.advanceWidth leaves
    // out, so an advance can hold less room than the sample shown takes. A
    // `stacked` reading is one of two lines in the item: the bar role at
    // `bar.stacked.size`, centred in a box `bar.stacked.lineHeight` tall.
    // The box sets the line, not the Text's own height: a Text one line
    // tall is never shorter than its font's line box.
    component Reading: Label {
        id: reading
        property string sample: ""
        property bool stacked: false
        readonly property real room: visible ? Math.max(0, sampleSize.implicitWidth - implicitWidth) : 0
        // The stacked size and line, null for one line.
        readonly property var stackedLine: stacked ? Theme.bar.stacked : null
        readonly property real size: stackedLine !== null ? stackedLine.size : typography.size
        role: "bar"
        font.pixelSize: size
        font.letterSpacing: typography.letterSpacing * size
        height: stackedLine !== null ? stackedLine.lineHeight : implicitHeight
        verticalAlignment: Text.AlignVCenter

        Text {
            id: sampleSize
            visible: false
            font: reading.font
            text: reading.sample
        }
    }

    // A stacked line's icon, centred in the line's box. A Row lays out
    // only visible children, so a hidden icon leaves no gap before its
    // value.
    component LineIcon: Icon {
        size: Theme.bar.stacked.icon
        stroke: Theme.bar.stacked.iconStroke
        anchors.verticalCenter: parent.verticalCenter
    }

    readonly property real minimumWidth: Theme.control.minWidth
    readonly property real maximumWidth: Theme.control.maxWidth
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property string iconName: ""
    property string detailIconName: ""
    property string detail: ""
    // The corner badge's whole number, "" for none.
    property string count: ""
    // A live state's Theme.color role: success, info, danger or warning;
    // empty draws none. Name the state in label and tooltip too.
    property string stateDot: ""
    // The dot's form and optional motion. Keep the observed Badge fixed
    // and animate only its ink: BarHost.whole rejects a transformed item.
    property string stateDotForm: "full" // full, ring, arc, line
    property string stateDotMotion: "none" // none, turning (arc), beating (full)
    readonly property real dotDiameter: Theme.badge.unread.corner.height / 2 + 2 * Theme.badge.unread.corner.border
    // The host observes the existing drawn dot, not merely its requested role.
    readonly property Item stateDotItem: stateBadge.item
    // The widest form of `text` and of `detail`, held by their Readings.
    property string textSample: ""
    property string detailSample: ""
    property string caption: ""
    property string detailCaption: ""
    property string separator: ""
    // Draw text and detail on two lines; with one of them shown it is one.
    property bool stacked: false
    readonly property bool stackedShown: stacked && text !== "" && detail !== ""
    // Stacked lines draw their own labels with a caption, else their own
    // icons, unless a spinner stands left of them.
    readonly property bool lineIcons: stackedShown && caption === "" && !spinning
    readonly property bool lineCaptions: stackedShown && caption !== "" && !spinning
    // "normal", "warning" or "danger"; countLevel also takes "neutral",
    // which ranks as normal.
    property string textLevel: "normal"
    property string detailLevel: "normal"
    property string countLevel: "normal"
    property bool spinning: false
    property color spinnerColor: Theme.spinner.color
    property bool active: false
    property color tone: Theme.bar.foreground
    property color iconTone: tone
    property string tooltip: ""
    property var tooltipDetails: []
    property bool focusPreview: false
    signal tooltipPageActivated(string page, string tab)
    // What a screen reader and a probe name the item: its text, or the
    // widget's name for an item that draws an icon alone.
    property string label: text
    readonly property color foreground: active ? Theme.bar.onActive : tone
    readonly property color iconForeground: active ? Theme.bar.onActive : iconTone
    // The most severe level among the values and the count shown; an
    // unknown level ranks as normal.
    readonly property var levels: ["normal", "warning", "danger"]
    readonly property string level: levels[Math.max(0, text === "" ? 0 : levels.indexOf(textLevel),
        detail === "" ? 0 : levels.indexOf(detailLevel), count === "" ? 0 : levels.indexOf(countLevel))]
    function levelColor(value) {
        return value === "danger" ? Theme.color.danger : value === "warning" ? Theme.color.warning : foreground;
    }
    readonly property color textColor: levelColor(textLevel)
    readonly property color detailColor: levelColor(detailLevel)

    implicitWidth: Math.max(implicitHeight, Math.ceil(implicitContentWidth) + leftPadding + rightPadding)
    implicitHeight: Theme.bar.item.height
    readonly property bool iconOnly: text === "" && detail === "" && caption === ""
    leftPadding: iconOnly ? Math.floor((Theme.bar.item.height - Theme.bar.item.icon) / 2) : Theme.bar.item.paddingX
    // Keep the content box the same width as the count grows to the right.
    rightPadding: narrowInk && badge.active
        ? Math.max(leftPadding, Math.ceil(badge.x + badge.width) - leftPadding - glyph.width)
        : leftPadding
    spacing: Theme.bar.item.iconGap
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    // The face is `bar.item.height` tall, centred in a widget `bar.height`
    // tall, so `hitBand` is the band above and below it. The mask makes
    // that band the button's own: the press, the move and the release each
    // ask contains(), which reads it (QQuickItem::contains,
    // QQuickAbstractButtonPrivate::handleMove and handleRelease). Delivery
    // skips an item for a point outside its event-handling bounds before
    // it asks contains(), and only a pointer handler's margin widens those
    // bounds (QQuickDeliveryAgentPrivate::eventTargetsAppend,
    // QQuickItemPrivate::eventHandlingBounds, qtdeclarative v6.12.1), so the
    // hand takes the band as its margin. Qt keeps one margin for every
    // side, so the hand also shows `hitBand` past the left and right edges,
    // where the mask takes no press. The box, face, badges and focus ring
    // keep their size.
    readonly property real hitBand: Math.max(0, (Theme.bar.height - height) / 2)
    containmentMask: QtObject {
        function contains(point: point): bool {
            return point.x >= 0 && point.x < root.width && point.y >= -root.hitBand && point.y < root.height + root.hitBand;
        }
    }
    PointerCursor { margin: root.hitBand }

    // Only the host's pending verdict can own a released press. The host
    // clears this after PointerCursor has had its chance to recover a click.
    property var releasedBarPress: null

    // A handler on the button sees the press before the button takes the
    // exclusive grab. A parent handler would miss it (Qt 6.12.1,
    // deliverMatchingPointsToItem and QQuickSinglePointHandler::
    // wantsPointerEvent). Track the preview passively and finish it on
    // released, before handleRelease emits clicked. PointerCursor owns
    // the existing recovery of a held or double click.
    PointHandler {
        id: press
        acceptedButtons: Qt.LeftButton
        property Item widget: null
        property var record: null
        function abandon() {
            if (widget !== null) widget.finishButton(root, "taken");
            widget = null;
            record = null;
        }
        onActiveChanged: {
            if (!active) return;
            let ancestor = root.parent;
            while (ancestor !== null && !(ancestor instanceof BarWidget)) ancestor = ancestor.parent;
            widget = ancestor;
            const window = root.QsWindow.window;
            record = window !== null && window.barPressRecord && window.barPressRecord.button === root
                && point.pressedButtons === Qt.LeftButton ? window.barPressRecord : null;
            if (record !== null) record.reason = "taken";
            if (widget !== null) widget.pressButton(root, point.scenePosition, record);
        }
        onPointChanged: if (active && widget !== null) widget.moveButton(root, point.scenePosition)
        onGrabChanged: transition => {
            if (transition !== PointerDevice.UngrabPassive && transition !== PointerDevice.CancelGrabPassive) return;
            abandon();
        }
    }
    Connections {
        target: root
        function onReleased() {
            // A later disable or ungrab cannot cancel a released press.
            // Only a native or recovered click can settle this record.
            root.releasedBarPress = press.record;
            press.record = null;
            if (root.releasedBarPress !== null) root.releasedBarPress.reason = "released";
            if (press.widget !== null) press.widget.finishButton(root, "");
        }
        function onClicked() {
            if (root.releasedBarPress !== null) root.releasedBarPress.reason = "clicked";
            root.releasedBarPress = null;
        }
        function onCanceled() {
            const widget = press.widget;
            const reason = press.active || !root.enabled || !root.visible
                ? "taken" : widget !== null && widget.buttonDragging ? "drag" : "left";
            if (press.record !== null && (widget === null || widget.frame === null)) {
                press.record.reason = reason;
                if (reason === "taken") press.record.taken();
            }
            if (widget !== null) widget.finishButton(root, reason);
        }
    }
    onEnabledChanged: if (!enabled) press.abandon()
    onVisibleChanged: if (!visible) press.abandon()
    Component.onDestruction: press.abandon()

    opacity: enabled ? 1 : Theme.opacity.disabled
    Accessible.name: label
    // The tooltip takes a key first, so a key on its current link opens the
    // link's page and does not click the item. Keys emits `pressed` only
    // for a key none of its own handlers took, and before the button reads
    // Space (Qt 6.11.2, tst_baritem.qml).
    Keys.onReturnPressed: event => { if (!tip.takeKey(event)) KeyNavLogic.activate(root); }
    Keys.onEnterPressed: event => { if (!tip.takeKey(event)) KeyNavLogic.activate(root); }
    Keys.onPressed: event => { event.accepted = tip.takeKey(event); }

    contentItem: Item {
        id: content
        // The row's width with every reading at its sample; stacked, the
        // block's width with its wider line at its sample.
        readonly property real held: row.implicitWidth + textLabel.room + detailLabel.room
            + (stack.visible ? Math.max(textLine.implicitWidth + stackText.room, detailLine.implicitWidth + stackDetail.room) - stack.implicitWidth : 0)
        implicitWidth: held
        implicitHeight: row.implicitHeight
        // The stacked labels' one column.
        readonly property real captionWidth: Math.max(textCaption.implicitWidth, detailCaption.implicitWidth)

        // The held box centres in the content and the row ends at its
        // right edge, on a whole pixel.
        Row {
            id: row
            x: Math.round((content.width + content.held) / 2 - width)
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.spacing

            Label {
                role: "bar"
                visible: root.caption !== "" && !root.spinning && !root.lineCaptions
                text: root.caption
                color: glyph.color
                y: topForCapCenter(row.height)
            }
            Item {
                visible: ((root.iconName !== "" && root.caption === "") || root.spinning) && !root.lineIcons
                width: Theme.bar.item.icon
                height: Theme.bar.item.icon
                anchors.verticalCenter: parent.verticalCenter

                Icon {
                    id: glyph
                    anchors.centerIn: parent
                    visible: !root.spinning
                    name: root.iconName
                    size: Theme.bar.item.icon
                    color: root.level === "normal" ? root.iconForeground : root.levelColor(root.level)
                }
                Spinner {
                    anchors.centerIn: parent
                    visible: root.spinning
                    size: Theme.bar.item.icon
                    color: root.spinnerColor
                }
            }
            Row {
                id: values
                visible: !root.stackedShown && (root.text !== "" || root.detail !== "")
                spacing: root.separator !== "" ? 0 : root.spacing
                Reading {
                    id: textLabel
                    sample: root.textSample
                    visible: root.text !== ""
                    text: root.text
                    color: root.textColor
                    y: topForCapCenter(row.height)
                }
                Label {
                    role: "bar"
                    visible: root.separator !== "" && root.text !== "" && root.detail !== ""
                    text: root.separator
                    color: Theme.bar.item.separator
                    y: topForCapCenter(row.height)
                }
                Reading {
                    id: detailLabel
                    sample: root.detailSample
                    visible: root.detail !== ""
                    text: root.detail
                    color: root.detailColor
                    y: topForCapCenter(row.height)
                }
            }
            Column {
                id: stack
                visible: root.stackedShown
                anchors.verticalCenter: parent.verticalCenter
                Row {
                    id: textLine
                    spacing: Theme.bar.item.gap
                    LineIcon { visible: root.lineIcons && name !== ""; name: root.iconName; color: root.textColor }
                    Reading { id: textCaption; visible: root.lineCaptions; stacked: true; width: content.captionWidth; text: root.caption; color: root.textColor }
                    Reading { id: stackText; stacked: true; sample: root.textSample; text: root.text; color: root.textColor; font.capitalization: Font.MixedCase }
                }
                Row {
                    id: detailLine
                    spacing: Theme.bar.item.gap
                    LineIcon { visible: root.lineIcons && name !== ""; name: root.detailIconName; color: root.detailColor }
                    Reading { id: detailCaption; visible: root.lineCaptions; stacked: true; width: content.captionWidth; text: root.detailCaption; color: root.detailColor }
                    Reading { id: stackDetail; stacked: true; sample: root.detailSample; text: root.detail; color: root.detailColor; font.capitalization: Font.MixedCase }
                }
            }
        }
    }

    background: Rectangle {
        radius: Theme.bar.item.radius
        color: root.active ? Theme.bar.active : root.down ? Theme.bar.item.pressed : "transparent"
        Behavior on color { ColorAnimation { duration: Theme.motion.duration.fast; easing.type: Theme.motion.easing.standard } }
        // One ring at a time: while the tooltip's link is current the link
        // draws it, and a FocusRing with no target draws none.
        FocusRing { target: tip.currentLine === -1 ? root : null }
    }

    Tooltip {
        id: tip
        barTitle: true
        // The bar keeps the hover while a panel is open (PopupGrab), and a
        // tooltip here would lie over that panel.
        text: PopupGrab.members.length > 0 ? "" : root.tooltip !== "" ? root.tooltip
            : root.iconOnly || root.tooltipDetails.length > 0 || (root.label !== root.text && root.label !== root.detail) ? root.label : ""
        details: root.tooltipDetails
        pageLinks: true
        onPageActivated: (page, tab) => root.tooltipPageActivated(page, tab)
    }

    // A single figure could cover a narrow glyph. Let both marks hang
    // from its painted edge, even when the widget paints its own mask.
    readonly property bool narrowInk: iconOnly && iconName !== "" && !spinning
        && glyph.painted[2] - glyph.painted[0] < Theme.badge.unread.corner.height
    readonly property real markX: Math.round(leftPadding + glyph.painted[2]) - 2 * Theme.border.thin

    // Build the count only while it shows. The Loader takes the Badge's size
    // (https://doc.qt.io/qt-6/qml-qtquick-loader.html#loader-sizing-behavior).
    Loader {
        id: badge
        objectName: "bar-item-count"
        active: root.count !== ""
        z: 2
        x: root.narrowInk ? root.markX : root.width - width
        y: 0
        sourceComponent: Badge {
            variant: "unread"
            size: "corner"
            level: root.countLevel
            text: root.count
        }
    }
    Loader {
        id: stateBadge
        objectName: "bar-item-state-dot"
        active: root.stateDot !== ""
        z: badge.z
        x: root.narrowInk ? root.markX : root.width - width - (badge.active ? badge.width : 0)
        y: root.narrowInk ? Math.min(root.height - height, Math.round((root.height - glyph.height - height) / 2 + glyph.painted[3])) : 0
        sourceComponent: Badge {
            id: dot
            variant: "unread"
            size: "corner"
            implicitWidth: implicitHeight
            implicitHeight: root.dotDiameter
            readonly property color ink: Theme.color[root.stateDot]
            readonly property bool beating: root.stateDotForm === "full" && root.stateDotMotion === "beating"
            readonly property real diameterInside: height - 2 * border.width
            color: root.stateDotForm === "full" && !beating ? ink : Theme.bar.background

            Rectangle {
                anchors.centerIn: parent
                visible: root.stateDotForm === "ring" || dot.beating
                width: dot.diameterInside
                height: width
                radius: Theme.radius.full
                border.width: Theme.badge.unread.corner.border
                border.color: dot.ink
                color: dot.beating ? dot.ink : "transparent"
                scale: pulse.running ? pulse.amount : 1
                SequentialAnimation {
                    id: pulse
                    property real amount: 1
                    running: dot.beating && dot.visible && Theme.motion.scale > 0
                    loops: Animation.Infinite
                    NumberAnimation { target: pulse; property: "amount"; from: 1; to: 0.65; duration: Theme.progress.duration; easing.type: Theme.motion.easing.standard }
                    NumberAnimation { target: pulse; property: "amount"; from: 0.65; to: 1; duration: Theme.progress.duration; easing.type: Theme.motion.easing.standard }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                visible: root.stateDotForm === "line"
                width: dot.diameterInside
                height: Theme.icon.stroke
                radius: Theme.radius.full
                rotation: -45
                color: dot.ink
            }
            Loader {
                anchors.centerIn: parent
                active: root.stateDotForm === "arc"
                sourceComponent: Spinner {
                    size: dot.diameterInside
                    color: dot.ink
                    trackColor: Theme.color.border
                    running: visible && root.stateDotMotion === "turning" && Theme.motion.scale > 0
                }
            }
        }
    }
}
