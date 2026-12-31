import QtQuick
import Quickshell
import qs.Ui

// Whether a layer window that takes no keyboard stays mapped past its own
// wish to show: `held`, from a popup's keyboard grab (OverlayState.grabs)
// until a turn after the last one ends. The host keeps the window mapped
// while it reads true, with its content hidden and its mask empty.
//
// Hyprland 0.56.2 LayerSurface.cpp CLayerSurface::onUnmap gives keyboard
// focus to focusState()->surface() when the unmapping layer had neither
// keyboard nor pointer focus, ignoring the popup's grab, its own or the
// bars' shared one (PopupGrab): the popup stays open and its keys go to the
// main window. Remove this type and every use of it when a Hyprland release
// that VGS requires stops returning keyboard focus to the main window when
// an on-screen display closes while a popup holds it, checked against
// Hyprland's own changelog or code. Known limit: a release, disable or
// reload during a grab destroys the surface, and Hyprland still moves the
// keyboard then.
Scope {
    id: hold

    // The window's `visible`. Only a grab or a map sets `held`, never the
    // drop of the window's own wish.
    required property bool mapped
    property bool held: false

    onMappedChanged: if (mapped && OverlayState.grabs > 0) held = true

    // The last grab ends inside the popup's onVisibleChanged: Qt
    // QWindowPrivate::setVisible emits visibleChanged before
    // platformWindow->setVisible(false), so the xdg_popup is destroyed only
    // after this handler. The release waits a turn, so the popup's destroy
    // reaches Hyprland before the layer's unmap.
    Connections {
        target: OverlayState
        function onGrabsChanged() {
            if (OverlayState.grabs === 0) Qt.callLater(hold.release);
            else if (hold.mapped) hold.held = true;
        }
    }

    function release() { if (OverlayState.grabs === 0) held = false; }
}
