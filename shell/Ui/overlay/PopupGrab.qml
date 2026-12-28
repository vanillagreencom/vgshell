pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// The one focus grab of the popups opened from a bar. An xdg_popup grab
// admits the popup and its xdg parent alone (Hyprland v0.57.2 XDGShell.cpp
// addOrStartGrab), and a bar is a layer surface, so under that grab a press
// on the bar closes the popup and reaches no icon. This grab lists the open
// chain and every bar on every output: a press on a bar is delivered, and a
// press anywhere else ends the grab, which closes the chain.
//
// A popup shares it when its anchor lies in a bar or in a popup that shares
// it; any other popup keeps the xdg_popup grab. A sharing popup sets
// `sharesGrab` true and `grabFocus` false, calls join() once its backing
// window shows and leave() before it hides, and has `anchorItem`,
// `pluginId`, requestDismiss(), its own close, and unmap(), an immediate one.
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
    // The open chain, its root first.
    property var members: []
    property HyprlandFocusGrab grab: null
    // The bar a button is held on. A grab that ends during the hold makes
    // Hyprland release the button when no window can take the keyboard, as on
    // an empty workspace (v0.57.2 SeatManager.cpp setGrab, then
    // InputManager.cpp refocusLastWindow, releaseAllMouseButtons), and it
    // sends that release with no pointer frame, so the click waits for the
    // next motion. A chain that closes during the hold therefore leaves the
    // bars alone in the grab until the release.
    property var pressedBar: null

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

    // `popup` goes on top of the popup its anchor lies in, or starts a new
    // chain. What it replaces has left the grab before it starts to close,
    // so its late unmap changes nothing here.
    function join(popup) {
        if (members.indexOf(popup) !== -1) return;
        const kept = members.indexOf(popup.anchorItem.QsWindow.window) + 1;
        const replaced = members.slice(kept).reverse();
        members = members.slice(0, kept).concat([popup]);
        list(true);
        for (const old of replaced) old.requestDismiss();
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
            + " top=" + (popups.length > 0 ? popups[0].pluginId : "none"));
    }

    function end() {
        if (grab === null) return;
        const held = grab;
        grab = null;
        held.active = false;
        held.destroy();
        console.info("popup grab: ended");
    }

    // A press at `point` of bar `window`, on `pluginId`'s widget. One on the
    // chain's own anchor is left to the click, which toggles the panel; any
    // other closes the chain.
    function barPressed(window, point, pluginId) {
        pressedBar = window;
        if (members.length === 0) return;
        const first = members[0];
        const anchor = first.anchorItem;
        if (anchor !== null && anchor.QsWindow.window === window
                && anchor.contains(anchor.mapFromItem(null, point.x, point.y))) return;
        // The same plugin's widget elsewhere, as on another output: its click
        // would find the panel closing and reopen it at the old anchor, so
        // the panel goes before the click.
        const again = first.pluginId === pluginId;
        for (const popup of members.slice().reverse()) {
            if (again) popup.unmap();
            else popup.requestDismiss();
        }
    }

    function barReleased(window) {
        if (pressedBar !== window) return;
        pressedBar = null;
        if (members.length === 0) end();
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
                root.end();
                for (const popup of closed) popup.unmap();
            }
        }
    }
}
