import QtQuick
import QtQuick.Templates as T

// The pointing hand over a clickable item: declared as a direct child of
// the item that takes the click, it shows `Qt.PointingHandCursor` while the
// pointer rests on that item. It is the one place the shell names the hand;
// `scripts/check-pointer-cursor.py` refuses a click area without it.
// Qt picks no cursor from a disabled item, so a disabled control shows the
// cursor of what lies under it, the arrow on a bare surface. A text input
// inside the item keeps its I-beam, since Qt asks the topmost item under the
// pointer first. The handler is passive: it takes no press and blocks no
// hover from the items under it.
//
// On a Qt button it also gives the second of two quick presses its click.
// Qt 6.12.1 drops that click when the button's doubleClicked has a listener,
// and it reads that from a table of 64 bits, one bit for every 64th signal:
// a button with enough properties of its own reads as listened to, because
// another of its signals is.
// https://github.com/qt/qtdeclarative/blob/v6.12.1/src/quicktemplates/qquickabstractbutton.cpp
// (mouseDoubleClickEvent, handleRelease, isDoubleClickConnected)
// https://github.com/qt/qtdeclarative/blob/v6.12.1/src/qml/qml/qqmldata_p.h
// (isIndexInConnectionMask, signalHasEndpoint)
// `quickClick` listens while the button is down, so Qt drops that click on
// every button, and emits it at the release. It sits here because every
// button declares this type. Remove `quickClick` when Qt answers for the one
// signal it is asked about. An item that is no Qt button, such as a
// MouseArea, keeps its own clicks. scripts/qml-tests/tst_quick_clicks.qml
// holds both.
HoverHandler {
    id: root
    cursorShape: Qt.PointingHandCursor

    readonly property Connections quickClick: Connections {
        // A second quick press is down, as the button's own wasDoubleClick.
        property bool quick: false

        target: root.parent as T.AbstractButton
        function mark() { quick = true; }
        // A listener that stays would also hear a right double click, which
        // has no press here, and would take the click of a second finger tap.
        // connect() adds no bit to the table, and disconnect() leaves none.
        function onPressedChanged() {
            if (target.pressed) target.doubleClicked.connect(mark);
            else target.doubleClicked.disconnect(mark);
        }
        // Each press starts anew: one that ended off the button is no click,
        // and Qt clicks for a key by itself. `pressed` comes before the
        // double-click event. Known limit: after a quick second press dragged
        // off a button that is then hidden or disabled, Qt drops one later
        // click.
        function onPressed() { quick = false; }
        function onReleased() {
            if (!quick) return;
            quick = false;
            target.clicked();
        }
    }
}
