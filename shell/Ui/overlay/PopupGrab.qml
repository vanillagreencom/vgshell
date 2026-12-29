pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// The one focus grab of the popups opened from a bar. An xdg_popup grab
// admits the popup and its xdg parent alone (Hyprland v0.57.2 XDGShell.cpp
// addOrStartGrab), and a bar is a layer surface, so under that grab a press
// on the bar closes the popup and reaches no icon. This grab lists the open
// chain and every bar on every output: a press on a bar is delivered, and a
// press anywhere else ends the grab, which closes the chain (D159).
//
// A popup shares it when its anchor lies in a bar or in a popup that shares
// it; any other popup keeps the xdg_popup grab. A sharing PopupWindow sets
// `sharesGrab` true and `grabFocus` false and enrolls before it first shows;
// DismissScope enrolls the popups it is the root of. The joining and leaving
// are then this file's. A member whose close moves has requestDismiss(); any
// other closes by its `visible`.
//
// The grab lists no popup before its surface exists, and no bar before a
// popup: with the bars alone in it, a bar gets the keyboard. Only the
// signal of `backingWindowVisible` says that the surface exists. The
// property itself reads QWindow::isVisible, which is true from
// visibleChanged on, before Qt makes the platform window (Quickshell 0.3.1
// proxywindow.hpp backingWindowVisible, proxywindow.cpp setVisibleDirect;
// qtbase v6.12.1 QWindowPrivate::setVisible). A popup leaves as its
// `visible` falls, which Qt tells before it unmaps the popup: Hyprland
// returns the keyboard to the window below only from a popup it still maps
// (v0.57.2 SeatManager.cpp setGrab finds the popup's layer through its
// view).
//
// An xdg_popup grab still ends this one when its popup is destroyed after
// this grab began (XDGShell.cpp onPopupDestroy): the chain then closes, as
// on any grab that ends.
//
// Each change logs a `popup grab:` line, so the shell's log tells a chain the
// compositor closed (`cleared`, then `ended`) from one the shell closed
// (`ended` alone).
Singleton {
    id: root

    // Every bar window, shown or not.
    property var bars: []
    // A bar joins the grab, and stays in it, only while its surface is up.
    readonly property var shownBars: bars.filter(bar => bar.backingWindowVisible)
    // One record per enrolled popup: its `target`, and whether it is `up`.
    property var enrolled: []
    // The open chain, its root first.
    property var members: []
    property HyprlandFocusGrab grab: null
    // The bar a button is held on. A grab that ends during the hold makes
    // Hyprland release the button on an empty workspace, and on any other
    // unless input:follow_mouse is 1 (v0.57.2 SeatManager.cpp setGrab, then
    // InputManager.cpp refocusLastWindow, releaseAllMouseButtons), and it
    // sends that release with no pointer frame, so the click waits for the
    // next motion. A chain that closes during the hold therefore leaves the
    // bars alone in the grab. With no panel left, the grab ends at the
    // release, or after Qt's press-and-hold interval (the timer below) when
    // no release comes by then. A button held longer than that can be
    // released early, as above.
    property var pressedBar: null
    // The chain whose own icon that press is on, null for none.
    property var pressedRoot: null

    // The bars hold the keyboard while they are alone in the grab, so the
    // grab must also end when no release comes. A lock ends it (Hyprland
    // v0.57.2 SessionLockManager.cpp), and so does the last bar's going. A
    // removed mouse does not: Hyprland releases its buttons, again with no
    // pointer frame (InputManager.cpp destroyPointer), and Qt keeps that
    // release for the next pointer event, or drops it with the seat's last
    // pointer (qtbase v6.12.1 qwaylandinputdevice.cpp setFrameEvent,
    // seat_capabilities). So the grab waits no longer than the platform
    // takes a press for a click.
    Timer {
        interval: Application.styleHints.mousePressAndHoldInterval
        running: root.grab !== null && root.members.length === 0
        onTriggered: {
            root.pressedBar = null;
            root.end();
        }
    }

    onShownBarsChanged: {
        // A bar that goes reports no release.
        if (pressedBar !== null && shownBars.indexOf(pressedBar) === -1) pressedBar = null;
        if (grab !== null) list(false);
    }

    function addBar(window) { bars = bars.concat([window]); }
    function removeBar(window) { bars = bars.filter(bar => bar !== window); }

    // Whether a popup anchored to `item` shares the grab.
    function shares(item) {
        const window = item === null ? null : item.QsWindow.window;
        return window !== null && (bars.indexOf(window) !== -1 || window.sharesGrab === true);
    }

    // Quickshell shows a new popup on a later turn than its completion
    // (0.3.1 core/reload.cpp componentComplete), so Component.onCompleted is
    // early enough.
    function enroll(popup) {
        if (!enrolled.some(record => record.target === popup))
            enrolled = enrolled.concat([recordComponent.createObject(root, { target: popup })]);
    }
    // For the popup's destruction.
    function forget(popup) {
        leave(popup);
        const gone = enrolled.filter(record => record.target === popup);
        enrolled = enrolled.filter(record => record.target !== popup);
        for (const record of gone) record.destroy();
    }

    Component {
        id: recordComponent
        Connections {
            property bool up: false
            function onBackingWindowVisibleChanged() {
                up = target.backingWindowVisible;
                if (up) root.join(target);
            }
            function onVisibleChanged() {
                if (target.visible) return;
                up = false;
                root.leave(target);
            }
        }
    }

    // `popup` goes on top of the popup its anchor lies in, or starts a new
    // chain. What it replaces has left the grab before it starts to close,
    // so its late unmap changes nothing here. A popup that is not up yet
    // joins from its record. Only one that another chain replaced and that
    // opens again before it unmapped asks here itself.
    function join(popup) {
        if (popup.sharesGrab !== true || members.indexOf(popup) !== -1) return;
        if (!enrolled.some(record => record.target === popup && record.up)) return;
        const kept = members.indexOf(popup.anchor.item.QsWindow.window) + 1;
        const replaced = members.slice(kept).reverse();
        members = members.slice(0, kept).concat([popup]);
        list(true);
        for (const old of replaced) dismiss(old);
    }

    // The close a member makes of itself.
    function dismiss(popup) {
        if (popup.requestDismiss !== undefined) popup.requestDismiss();
        else popup.visible = false;
    }

    function leave(popup) {
        const at = members.indexOf(popup);
        if (at === -1) return;
        const wasTop = at === members.length - 1;
        members = members.filter(member => member !== popup);
        // Listing the new top alone takes the bar out for a moment, which
        // would end a held press.
        list(wasTop && pressedBar === null);
    }

    // Hyprland v0.57.2 FocusGrab.cpp refocusKeyboard gives the keyboard to
    // the first committed surface of a map with no fixed order, and only
    // when the surface that has it is not in the grab. So a new top is
    // committed alone, which hands it the keys, and the rest follows in a
    // second commit. HyprlandFocusGrab commits each `windows` assignment
    // once, removals and additions together (Quickshell 0.3.1
    // focus_grab/qml.cpp setWindows), so no commit is without a surface: one
    // whose surfaces are all being removed ends the grab.
    function list(newTop) {
        if (members.length === 0 && pressedBar === null) {
            end();
            return;
        }
        const popups = members.slice().reverse();
        if (grab === null) {
            grab = grabComponent.createObject(root, { windows: [popups[0]] });
            grab.active = true;
        } else if (newTop) grab.windows = [popups[0]];
        grab.windows = popups.concat(shownBars);
        console.info("popup grab: popups=" + popups.length + " bars=" + shownBars.length
            + " top=" + (popups.length === 0 ? "none" : popups[0].pluginId || "list"));
    }

    function end() {
        if (grab === null) return;
        const held = grab;
        grab = null;
        held.active = false;
        held.destroy();
        console.info("popup grab: ended");
    }

    // A press at `point` of bar `window`, on `pluginId`'s widget, closes the
    // chain. On the chain's own anchor it closes the lists over the root and
    // leaves the root to the click, which toggles a panel.
    function barPressed(window, point, pluginId) {
        pressedBar = window;
        if (members.length === 0) return;
        const first = members[0];
        const anchor = first.anchor.item;
        const own = anchor !== null && anchor.QsWindow.window === window
            && anchor.contains(anchor.mapFromItem(null, point.x, point.y));
        // A click on a closing panel opens it again.
        pressedRoot = own && first.closing !== true ? first : null;
        // The same plugin's widget elsewhere, as on another output: its click
        // would find the panel closing and reopen it at the old anchor, so
        // the panel goes before the click.
        const again = first.pluginId === pluginId;
        for (const popup of members.slice(own ? 1 : 0).reverse()) {
            if (again) popup.visible = false;
            else dismiss(popup);
        }
    }

    // A root its own icon's click left open closes here, so an icon whose
    // click opens and never toggles, such as a menu's, closes it too. It
    // waits for the turn's end, since a TapHandler taps after this handler's
    // release: Qt delivers one to the passive grabbers in their press order
    // (qtdeclarative v6.12.1 deliverToPassiveGrabbers).
    function barReleased(window) {
        if (pressedBar !== window) return;
        pressedBar = null;
        if (members.length === 0) end();
        else if (pressedRoot !== null) Qt.callLater(closeUntouched, pressedRoot);
        pressedRoot = null;
        if (window.pointerPast) barPassed();
    }
    function closeUntouched(popup) {
        if (members[0] === popup) dismiss(popup);
    }

    // The pointer went past the edge of the bar that still has it. Over a
    // window outside the grab, Hyprland keeps the last pointer surface and
    // can give it the keyboard, and the grab accepts a bar (v0.57.2
    // InputManager.cpp mouseMoveUnified, FocusState.cpp rawSurfaceFocus).
    // Listing the top alone moves the keys and the pointer to it, so the
    // next motion finds the popup there (SeatManager.cpp CSeatGrab::remove,
    // refocusGrab). That commit would end a held press, so the release makes
    // it up. A pointer that leaves the bar's surface must not come here:
    // each `list(true)` takes it off a bar it rests on and puts it back.
    function barPassed() {
        if (pressedBar === null) list(true);
    }

    Component {
        id: grabComponent
        HyprlandFocusGrab {
            // A press outside, a lock, a layer that takes the keyboard or
            // another grab. The chain unmaps at once, as a popup whose
            // xdg_popup grab ended does.
            onCleared: {
                const closed = root.members.slice().reverse();
                console.info("popup grab: cleared popups=" + closed.length);
                root.members = [];
                // Nothing is left to hold for the release.
                root.pressedBar = null;
                root.end();
                for (const popup of closed) popup.visible = false;
            }
        }
    }
}
