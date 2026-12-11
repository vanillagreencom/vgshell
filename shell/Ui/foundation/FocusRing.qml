import QtQuick
import qs.Commons
import "KeyNavLogic.js" as KeyNavLogic

// The ring shows focus a key moved, as a browser's :focus-visible does
// (D154): focus with a Tab, Backtab or Shortcut reason while the last
// input that moved the focus was a navigation key (KeyNavLogic.arrived).
// Code that passes a key's reason after a click, as a host does when it
// hands the focus back from a page or dialog the click opened, draws no
// ring. Initial focus keeps its caret without a ring, and a window that
// comes back gives Qt's ActiveWindowFocusReason, which draws none. Qt
// Controls, TextField and TextArea expose focusReason; Qt 6.12 Item does
// not (installed QtQuick/plugins.qmltypes), so plain focusable content
// uses a QtQuick.Templates.Control.
// https://doc.qt.io/qt-6/qml-qtquick-controls-control.html#focusReason-prop
// Qt sends every key press to the focused item as a ShortcutOverride
// first, which climbs its parents while none accepts it and which Keys
// emits as `shortcutOverride` (QWindowSystemInterface::handleShortcutEvent,
// QQuickDeliveryAgentPrivate::deliverKeyEvent, Qt 6.12.1). Only after it
// do the item's Keys handlers and Qt's own Tab move see the press
// (QQuickItemPrivate::deliverKeyEvent). So the ring of the item that holds
// the focus records a navigation key before the focus moves, and draws its
// own ring for one that moves nothing. A press on an item that draws no
// ring still reaches its window's root item, and every ring has
// KeyNavLogic.watchKeys record the keys there.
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
    // Whether the target holds focus a key moved. Set, not bound: the
    // focus's arrival also records the input (KeyNavLogic.arrived).
    property bool keyboardFocus: false

    function judge() {
        keyboardFocus = target !== null && target.activeFocus && KeyNavLogic.ringShown(target.focusReason);
    }
    function arrive() {
        keyboardFocus = target !== null && target.activeFocus && KeyNavLogic.arrived(target.focusReason);
    }
    // The Keys of the target's window's root item (KeyNavLogic.watchKeys).
    readonly property var windowKeys: target !== null && target.Window.window !== null ? target.Window.contentItem.Keys : null
    onWindowKeysChanged: if (windowKeys !== null) KeyNavLogic.watchKeys(target.Window.window, windowKeys)
    onTargetChanged: judge()
    Component.onCompleted: {
        judge();
        if (windowKeys !== null) KeyNavLogic.watchKeys(target.Window.window, windowKeys);
    }
    Connections {
        target: root.target
        // A plain Item has no focusReason.
        ignoreUnknownSignals: true
        function onActiveFocusChanged() { root.arrive(); }
        function onFocusReasonChanged() { root.arrive(); }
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
        onActiveChanged: if (active) {
            KeyNavLogic.notePointer();
            root.judge();
        }
    }
    Connections {
        target: root.target !== null && root.target.activeFocus ? root.target.Keys : null
        function onShortcutOverride(event) {
            if (KeyNavLogic.noteKey(event.key, event.modifiers, "cursorPosition" in root.target)) root.judge();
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
