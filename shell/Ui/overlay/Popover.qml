import QtQuick
import Quickshell
import qs.Commons
import qs.Core
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// A popup under the item it is declared in: its own surface anchored to
// that item, so it leaves a bar of any height, which a Qt Popup.Window
// cannot: Qt Wayland places one once, inside its parent window's bounds,
// and never moves it. It takes keyboard focus
// while open, and closes on a press outside and on Escape (DismissScope),
// and when its anchor hides. It follows the anchor when that moves. Content goes in
// the body; `width` is the author's, the height follows the content. The
// declaring item is an invisible, sizeless member of its parent.
Item {
    id: root

    property alias title: pane.title
    property alias subtitle: pane.subtitle
    // Composite content can name its keyboard owner instead of the first
    // button in reading order, such as a calendar's day grid.
    property Item initialFocus: null
    default property alias content: body.data
    readonly property bool opened: window.visible
    readonly property Item anchorItem: parent
    readonly property real availableHeight: screenHeight()

    visible: false

    // The overlay's share of OverlayState, taken once while open and given
    // back once on close or on destruction, whichever comes first.
    property bool counted: false
    function share(open) {
        if (open === counted) return;
        counted = open;
        if (open) OverlayState.opened(); else OverlayState.closed();
    }
    Component.onDestruction: share(false)

    function open() {
        window.visible = true;
        Qt.callLater(() => {
            if (!root.opened) return;
            if (root.initialFocus !== null && root.initialFocus.enabled && root.initialFocus.visible)
                KeyNavLogic.focusInitial(root.initialFocus, scope.Window.window);
            else if (!focusFirst(scope))
                KeyNavLogic.focusInitial(scope, scope.Window.window);
        });
    }
    // A user choice returns native keys through the same owner as Menu.
    // Outside dismissal and ordinary closes do not reclaim activation.
    function close(restore) {
        const owner = restore && anchorItem !== null ? anchorItem.QsWindow.window : null;
        window.visible = false;
        if (owner !== null && owner !== undefined) Compositor.activateWindow(owner);
    }
    function toggle() { if (opened) close(); else open(); }
    function screenHeight() {
        const output = OverlayState.outputOf(anchorItem);
        return output === null ? 0 : output.height;
    }
    function focusFirst(item) {
        for (const child of item.children) {
            if (child.visible === false || child.enabled === false) continue;
            if (KeyNavLogic.canTabFocus(child)) {
                KeyNavLogic.focusInitial(child, scope.Window.window);
                return true;
            }
            if (focusFirst(child)) return true;
        }
        return false;
    }

    PopupWindow {
        id: window

        anchor.item: root.anchorItem
        anchor.edges: Edges.Bottom | Edges.Left
        anchor.gravity: Edges.Bottom | Edges.Right
        anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
        anchor.margins.bottom: -Theme.popover.gap
        readonly property bool sharesGrab: PopupGrab.shares(root.anchorItem)
        grabFocus: !sharesGrab
        visible: false
        color: "transparent"
        implicitWidth: Math.max(1, root.width > 0 ? root.width : pane.implicitWidth)
        implicitHeight: Math.max(1, pane.implicitHeight)
        onVisibleChanged: root.share(visible)

        DismissScope {
            id: scope
            popup: window
            anchor: root.anchorItem

            GlassSurface {
                anchors.fill: parent
                surface: "flyouts"
                standard: Theme.popover
            }

            Pane {
                id: pane
                anchors.fill: parent
                container: "popover"
                fitToContent: true
                maximumHeight: root.availableHeight > 0 ? root.availableHeight * Theme.popover.maxHeightShare : Theme.size.panel.maxHeight
                gap: Theme.popover.gap
                bodySpacing: Theme.popover.gap

                Column {
                    id: body
                    width: parent.width
                    spacing: Theme.popover.gap
                }
            }
        }
    }

    readonly property AnchorTracker tracker: AnchorTracker { popup: window; anchor: root.anchorItem }
}
