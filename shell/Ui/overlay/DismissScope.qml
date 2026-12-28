import QtQuick
import QtQuick.Window
import Quickshell
import qs.Ui

// The root of a grabbing popup's content, shared by Popover, Menu and the
// list of Select: an Escape no item inside accepts closes the popup, and so
// does a press anywhere in the window its anchor draws in. The popup grab
// is an owner-events grab (xdg_popup.grab in xdg-shell.xml): Hyprland
// dismisses the popup on a press outside that window but hands a press
// inside it to the shell like any other, so while the popup is open one
// item over that window's content takes the press. It closes the popup and
// keeps the press from the items under it, as the compositor's dismissal
// does; a pointer handler under it, such as a TapHandler, is still offered
// the press, since Qt hands an accepted press on to the handlers below.
// Hover and the wheel still reach the window. A bar takes no such item: its
// press closes the popup and still reaches the icon under it (PopupGrab).
// A popup that `sharesGrab` is in the bars' grab while it shows.
FocusScope {
    id: scope

    required property var popup
    required property Item anchor

    readonly property bool inGrab: popup.sharesGrab === true && popup.visible && popup.backingWindowVisible
    onInGrabChanged: if (inGrab) PopupGrab.join(popup); else PopupGrab.leave(popup)

    // The content of the window the anchor draws in while the popup is
    // open, unless that is a bar, and the catcher over it.
    readonly property Item covered: popup.visible && anchor !== null && anchor.Window.window !== null
        && PopupGrab.bars.indexOf(anchor.QsWindow.window) === -1 ? anchor.Window.window.contentItem : null
    property Item catcher: null

    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: popup.visible = false

    function drop() {
        if (catcher === null) return;
        catcher.visible = false;
        catcher.destroy();
        catcher = null;
    }
    onCoveredChanged: {
        drop();
        if (covered !== null) catcher = catcherComponent.createObject(covered);
    }
    Component.onDestruction: {
        drop();
        PopupGrab.leave(popup);
    }

    Component {
        id: catcherComponent

        // pointer-cursor-exempt: a press here is a press beside the open popup, not a control
        MouseArea {
            anchors.fill: parent
            // Above every item the window draws.
            z: Number.MAX_VALUE
            acceptedButtons: Qt.AllButtons
            onPressed: scope.popup.visible = false
            onWheel: wheel => { wheel.accepted = false; }
        }
    }
}
