import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Ui as Ui
import "KeyNavLogic.js" as KeyNavLogic

// The ring and the tooltip use the same keyboard visibility rule (D173).
// Qt Controls, TextField and TextArea expose focusReason. A plain Item
// can use QtQuick.Templates.Control for focus with a reason.
// https://doc.qt.io/qt-6/qml-qtquick-controls-control.html#focusReason-prop
//
// It has two placements. A box control, whose shape holds its label or
// content, such as a button, a field or a bar item, draws the ring on its
// own edge, inside its bounds: a ring around such a control read as a
// second border. A ring on a fill it cannot be told from, below WCAG 2.2
// SC 1.4.11's 3:1, such as a primary button's accent, draws in white or
// black, whichever contrasts more with the fill (`Theme.contrastOf`); one
// of the two meets any opaque fill at 4.58:1 or more. That ring sits
// `focusRing.offset` inside the edge, so the fill shows on both sides of
// it: on the edge, white or black matches the page behind the control in
// one of the two modes, and the control only looks smaller. A glyph control, a
// small shape beside or under its label such as a radio, a checkbox, a
// switch or a slider handle, a control that draws no box around its text,
// and a container set `outside`: a ring on a radio's or a handle's edge
// cannot be told from its own border or fill, and one on a bare label runs
// through its glyphs. That ring sits `focusRing.offset` outside the control,
// so the surface shows in the gap, and keeps `ringColor`.
// `targetRadius` is the corner of the shape the ring follows: the radius
// of the item it fills, `focusRing.radius` when that item has none, so the
// ring follows a rounded control, a pill or a circle. `ringColor` lets a
// control keep a state cue, such as an error, while it holds focus.
Rectangle {
    id: root

    required property Item target
    property bool outside: false
    property real targetRadius: parent !== null && parent.radius !== undefined ? parent.radius : Theme.focusRing.radius
    property color ringColor: Theme.focusRing.color
    // The colour the item it fills paints, or null for none.
    readonly property var fill: parent !== null && parent.color !== undefined && parent.color.a > 0 ? parent.color : null
    // An edge ring that `ringColor` cannot show on the fill.
    readonly property bool contrastRing: !outside && fill !== null && Theme.contrastRatio(ringColor, fill) < Theme.boundaryFloor
    readonly property color drawnColor: contrastRing ? Theme.contrastOf(fill) : ringColor
    // How far the ring's outer edge lies outside the control; below 0, how
    // far inside it.
    readonly property real extent: outside ? Theme.focusRing.offset + Theme.focusRing.width : contrastRing ? -Theme.focusRing.offset : 0
    // The ring's corner: the target's own, moved by the extent, and square
    // on a square target.
    readonly property real ringRadius: targetRadius === 0 ? 0 : Math.max(0, targetRadius + extent)

    // Whether this ring draws its target's focus at all, such as only the
    // selected tab of a tab strip that holds the focus.
    property bool applies: true
    readonly property bool keyboardFocus: indicator.shown

    Indicator {
        id: indicator
        item: root.target
    }
    // A click on an item that already holds the focus changes no focus
    // reason (QQuickItem::setFocus returns early), so the ring reads the
    // press itself while it shows, with a passive grab that leaves the
    // press to the target. A handler takes no point another item already
    // grabbed (QQuickSinglePointHandler::wantsPointerEvent, Qt 6.12.1), and
    // a control's background, which holds its ring, receives the press
    // after the control grabs it: so this reads a press only on a target
    // that takes none, such as a plain item. A control keeps its ring
    // until the focus moves. A handler on the target itself would make it
    // take every mouse button (QQuickItemPrivate::addPointerHandler).
    PointHandler {
        enabled: root.keyboardFocus
        onActiveChanged: if (active) KeyNavLogic.notePointer()
    }

    // A ShortcutOverride reaches the focused item before its key handlers,
    // and reaches the window's root if no item accepted it (Qt 6.12.1,
    // QQuickDeliveryAgentPrivate::deliverKeyEvent). Watch both so an
    // override accepted by the focus holder, or one from an item with no
    // indicator, still sets the input before any focus handoff.
    component Indicator: QtObject {
        id: observer

        required property Item item
        readonly property QtObject input: KeyNavLogic.observeInput(Ui.OverlayState)
        readonly property bool shown: item !== null && item.activeFocus
            && input !== null && KeyNavLogic.showsFocus(item)

        readonly property var window: item === null ? null : item.Window.window
        readonly property var windowKeys: window === null ? null : window.contentItem.Keys
        onWindowKeysChanged: KeyNavLogic.watchKeys(window, windowKeys)
        Component.onCompleted: KeyNavLogic.watchKeys(window, windowKeys)

        function arrived() {
            if (item !== null && item.activeFocus && item.focusReason === Qt.MouseFocusReason)
                KeyNavLogic.notePointer();
        }

        property Connections focusEvents: Connections {
            target: observer.item
            ignoreUnknownSignals: true
            function onActiveFocusChanged() { observer.arrived(); }
            function onFocusReasonChanged() { observer.arrived(); }
        }
        property Connections keyEvents: Connections {
            target: observer.item !== null && observer.item.activeFocus ? observer.item.Keys : null
            function onShortcutOverride(event) { KeyNavLogic.noteItemKey(observer.item, event); }
            // TextInput takes printable overrides itself. Read the press
            // before it edits the text without consuming the key.
            function onPressed(event) {
                if (observer.item !== null && "cursorPosition" in observer.item && event.text)
                    KeyNavLogic.noteItemKey(observer.item, event);
            }
        }
    }

    anchors.fill: parent
    anchors.margins: -extent
    visible: target !== null && applies && (target.focusPreview === true || keyboardFocus)
    color: "transparent"
    border.color: drawnColor
    border.width: Theme.focusRing.width
    radius: ringRadius
}
