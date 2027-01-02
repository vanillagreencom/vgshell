import QtQuick
import Quickshell
import qs.Core
import qs.Commons
import qs.Ui

// The anchor's window owns the popup; the compositor adjusts its position
// at screen edges. Every anchored surface takes a focus grab: it is what
// gives the popup keyboard focus under a bar whose layer takes none, and
// what closes it on a click outside. A popup opened from a bar shares one
// grab with the bars (PopupGrab), so one click goes from panel to panel; any
// other takes the xdg_popup grab. Losing the anchor closes it too.
PopupWindow {
    id: popup

    required property string pluginId
    required property string kind
    required property var request
    readonly property Item anchorItem: request ? request.anchor : null
    readonly property Item returnFocusItem: request && request.returnFocus ? request.returnFocus : null
    readonly property bool returnFocusWasVisual: !!(request && request.returnFocusWasVisual)
    property bool closing: false
    property bool destroying: false
    property bool grabCounted: false
    property int modalHolds: 0
    property bool modalSuspended: false
    property real motionProgress: 0
    property bool readyToMap: false
    readonly property real cardOpacity: card.opacity
    readonly property real cardTranslateY: cardOffset.y
    signal built(var instance)
    signal dismissed()

    // An anchor in a strip pinned to one horizontal output edge, as the bar
    // is, opens the popup from the strip's edge rather than the item's, so
    // no popup window covers any part of the strip: a press on the bar's
    // bottom pixels reaches the bar and closes the popup in one click.
    // Quickshell 0.3.1 PopupAnchor::updateAnchor maps the item's bounding
    // rect less these margins into its window, so negative margins grow it
    // to the strip's full height; the item keeps the horizontal placement.
    anchor.item: anchorItem
    anchor.margins.top: -stripBand.top
    anchor.margins.bottom: -stripBand.bottom
    anchor.edges: Edges.Bottom
    anchor.gravity: Edges.Bottom
    anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
    // Quickshell reads grabFocus as it makes the backing window (0.3.1
    // popupwindow.cpp completeWindow), after these bindings first settle.
    readonly property bool sharesGrab: PopupGrab.shares(anchorItem)
    grabFocus: !sharesGrab
    // The first expose can hold the GUI thread through a whole frame. Let
    // the bar's animation driver give the card its first positive value
    // before mapping it (VGS-3026 Home trace press2.bOYF414m). Keep the
    // latch set through the close so reaching zero still dismisses normally.
    visible: readyToMap && anchorItem !== null
    onMotionProgressChanged: if (!closing && motionProgress > 0) readyToMap = true
    // The room the output leaves, `size.window.gutter` in from each edge: a
    // plugin wider or taller than that is laid out at the room's size, since
    // the plugin fills its card, and the compositor's slide keeps the
    // popup inside the output.
    readonly property var output: request && request.screen ? request.screen : null
    readonly property var room: OverlayState.room(output)
    implicitWidth: slot.instance ? Math.max(1, Math.min(slot.instance.implicitWidth, room.width)) : 1
    // The native height: the room on the anchor's side, taken once at open,
    // and never lowered while the popup shows, so an expand or a collapse
    // sends the compositor no resize. Native geometry changes can reposition
    // the popup, and Qt defers commits while that request is pending
    // (qtbase 6.11 QWaylandXdgSurface::setWindowPosition and isExposed).
    property real keptHeight: 0
    implicitHeight: Math.ceil(Math.max(keptHeight, sized.surface))
    color: "transparent"
    // Input reaches only the drawn card: a press on the room below it lands
    // on what lies under the popup, outside the grab, which dismisses it.
    // The card's resting box, not `item: sized`: Quickshell's Region maps
    // its item through the slide's Translate but rebuilds only on the
    // item's x, y, width or height, so it kept the open motion's first
    // frame rather than following the translated card.
    // Region's box is whole pixels; the card's height is fractional.
    mask: Region { x: sized.x; y: sized.y; width: Math.ceil(sized.width); height: Math.ceil(sized.height) }
    Component.onCompleted: {
        PopupGrab.enroll(popup);
        Qt.callLater(() => {
            if (!closing && !destroying) setMotion(1, false);
        });
    }
    Component.onDestruction: {
        // Disable/unload can destroy the host without an animated hide.
        // Unmap before releasing its count, not after QObject teardown.
        // Destruction already drops the host entry; it must not emit a
        // dismissal that queues another read of this dying popup.
        destroying = true;
        visible = false;
        PopupGrab.forget(popup);
        shareGrab(false);
    }
    // QsWindow's backingWindowVisible follows the native QWindow hide,
    // not the requested visibility. ProxyWindowBase::setVisibleDirect
    // hides it before lowering this property (Quickshell 0.3.1,
    // src/window/proxywindow.cpp). Qt Wayland's setVisible(false) resets
    // the popup role and commits a null buffer before returning
    // (qtbase v6.11.0 src/plugins/platforms/wayland/qwaylandwindow.cpp).
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
    onBackingWindowVisibleChanged: shareGrab(backingWindowVisible)
    // Quickshell PopupWindow::onClosed sets the wanted visibility false
    // after the compositor closes the xdg_popup, so that path cannot commit
    // a closing frame.
    onVisibleChanged: {
        if (!visible && readyToMap && !destroying) {
            // A separate modal layer ends the popup's grab. Keep the
            // plugin alive until the modal releases its hold; the same
            // PopupWindow can then map again and take its grab back.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/PopupWindow/
            if (modalHolds > 0 && !closing) {
                modalSuspended = true;
                return;
            }
            if (returnFocusWasVisual && returnFocusItem !== null && returnFocusItem.forceActiveFocus !== undefined) {
                const target = returnFocusItem;
                Qt.callLater(() => {
                    target.focus = false;
                    target.forceActiveFocus(Qt.ShortcutFocusReason);
                });
            }
            dismissed();
        }
    }
    onAnchorItemChanged: if (anchorItem === null) requestDismiss()

    function focusInitial() {
        slot.focusInitial();
    }

    // ModalDialog owns this hold before it maps its keyboard-taking layer.
    // Explicit hide, anchor loss and unload still end the caller normally.
    function holdForModal() {
        const owner = popup;
        modalHolds += 1;
        let held = true;
        return () => {
            if (!held) return;
            held = false;
            // A child's teardown can release after its owner is marked.
            if (owner.destroying !== false) return;
            owner.modalHolds -= 1;
            // Return before InfoButton's queued focus restoration and
            // LayerHost's deferred unmap. A new open or hide can supersede it.
            Qt.callLater(() => {
                if (owner.destroying !== false) return;
                if (owner.modalHolds === 0 && owner.modalSuspended && !owner.closing
                        && owner.request !== undefined && owner.anchorItem !== null
                        && slot.listed && !slot.closeCalled) {
                    owner.modalSuspended = false;
                    owner.visible = true;
                }
            });
        };
    }

    // The grab, not `open`: a tooltip inside the popup still opens.
    function shareGrab(open) {
        if (open === grabCounted) return;
        grabCounted = open;
        if (open) OverlayState.grabStarted(); else OverlayState.grabEnded();
    }

    function setMotion(target, dismissAfter) {
        flyoutMotion.stop();
        if (Theme.motion.flyout.travel.duration <= 0) {
            motionProgress = target;
            if (dismissAfter) finishDismiss();
            return;
        }
        flyoutMotion.to = target;
        flyoutMotion.dismissAfter = dismissAfter;
        flyoutMotion.duration = Theme.motion.flyout.travel.duration;
        flyoutMotion.easing.type = Theme.motion.flyout.travel.easing;
        flyoutMotion.start();
    }

    // The plugin hears close() when the card has left, not as it starts
    // to: a plugin that clears its content on close() would empty the card
    // during the motion.
    function requestDismiss() {
        if (closing) return;
        closing = true;
        firstFramePending = false;
        setMotion(0, true);
    }

    function finishDismiss() {
        slot.closeInstance();
        if (visible) visible = false;
        else dismissed();
    }

    function closeFromHost() {
        requestDismiss();
    }

    function reopenFromHost() {
        slot.resetCloseState();
        closing = false;
        if (readyToMap) visible = true;
        firstFramePending = true;
        if (sized.shownWindow) sized.shown.arm();
        // Another panel can have taken the grab during the close motion.
        PopupGrab.join(popup);
        setMotion(1, false);
    }

    // The anchor's distance to its window's top and bottom edges when that
    // window is a layer spanning the output's width and pinned to its top
    // or bottom edge alone, as the bar is; 0 for any other anchor, which
    // keeps the popup at the item's own edge. QsWindow.itemRect does not
    // update reactively, so each anchor move the tracker follows reads it
    // again (https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/).
    property int anchorMoves: 0
    readonly property var stripBand: {
        const moves = anchorMoves;
        const win = anchorItem === null ? null : anchorItem.QsWindow.window;
        if (win === null || win.anchors === undefined || !win.anchors.left || !win.anchors.right || win.anchors.top === win.anchors.bottom)
            return { top: 0, bottom: 0 };
        const rect = win.itemRect(anchorItem);
        return { top: Math.round(rect.y), bottom: Math.round(win.height - rect.y - rect.height) };
    }

    // The height from the popup's top, the strip's bottom edge or else the
    // anchor's, to the output's bottom, less the gutter, for an anchor
    // in a layer pinned to the output's top edge alone, as the bar is: that
    // layer's top is its top margin (Quickshell's PanelWindow), and
    // QsWindow.itemRect places the anchor in it. A popup that tall fits
    // below its anchor, so the compositor neither flips nor slides it. 0 for
    // any other anchor, whose position on the output a client cannot read:
    // a toplevel's under Wayland, or a layer the compositor places below
    // another's exclusive zone, as a summoned panel anchored to every edge
    // sits under the bar. That popup's height grows with its content and
    // never shrinks while it shows.
    function roomBelow() {
        const win = anchorItem === null ? null : anchorItem.QsWindow.window;
        if (win === null || output === null || win.anchors === undefined || !win.anchors.top || win.anchors.bottom) return 0;
        const rect = win.itemRect(anchorItem);
        return Math.max(1, Math.floor(output.height - win.margins.top - rect.y - rect.height - stripBand.bottom - Theme.size.window.gutter));
    }
    Connections {
        target: sized
        function onSurfaceChanged() { popup.keptHeight = Math.max(popup.keptHeight, sized.surface); }
    }

    // The bar row reads the first swap via SurfaceHeight's existing latch.
    // Pair the card's polished values to that sync in the same order as
    // FrameLatch. Reading opacity at swap delivery can see a later step.
    property bool firstFramePending: true
    property var firstPolishes: []
    property var firstSynced: null
    Connections {
        target: popup.firstFramePending && sized.shown.armed ? sized.window : null
        function onAfterAnimating() {
            const content = slot.instance;
            popup.firstPolishes.push({
                opacity: card.opacity,
                width: content && content.visible ? content.width : 0,
                height: content && content.visible ? content.height : 0
            });
        }
        function onAfterSynchronizing() {
            popup.firstSynced = popup.firstPolishes.length ? popup.firstPolishes.shift() : null;
        }
    }
    Connections {
        target: popup.firstFramePending ? sized.shown : null
        // FrameLatch disarms before it emits fired. Keep the last sync
        // through that transition and clear only for a new arm.
        function onArmedChanged() {
            if (!sized.shown.armed) return;
            popup.firstPolishes = [];
            popup.firstSynced = null;
        }
        function onFired() {
            const drawn = popup.firstSynced;
            popup.firstFramePending = false;
            if (drawn === null) return;
            console.info("summon popup: first frame plugin=" + popup.pluginId + " opacity=" + drawn.opacity
                + " width=" + drawn.width + " height=" + drawn.height);
        }
    }

    // The anchor follows every move of the item or an ancestor. The
    // compositor learns the new anchor on the popup's next frame; the log
    // line is the validation rows' readback until then. A hidden anchor
    // closes the popup through its own close motion.
    readonly property AnchorTracker tracker: AnchorTracker {
        popup: popup
        anchor: popup.anchorItem
        closeOnHide: false
        onFollowed: {
            popup.anchorMoves += 1;
            console.info("summon popup: anchor updated for " + popup.pluginId);
        }
        onAnchorHidden: popup.requestDismiss()
    }

    NumberAnimation {
        id: flyoutMotion
        target: popup
        property: "motionProgress"
        from: popup.motionProgress
        property bool dismissAfter: false
        onStopped: if (dismissAfter && popup.closing && popup.motionProgress === 0) popup.finishDismiss()
    }

    // The card fades as one image. Qt applies an item's opacity to each
    // child on its own, so an opaque plugin fill over the card's fill
    // exposes that fill during motion; a layer draws the subtree at full
    // opacity, then fades that texture
    // (Qt 6 Item, "Layer Opacity vs Item Opacity"). The layer covers the
    // window, not the card, so a glass shadow past the card's edge fades
    // with it. It exists only while the card moves.
    Item {
        id: card
        anchors.fill: parent
        opacity: popup.motionProgress
        layer.enabled: popup.motionProgress < 1
        transform: Translate {
            id: cardOffset
            y: -Theme.motion.flyout.slide * (1 - popup.motionProgress)
        }

        SurfaceHeight {
            id: sized
            room: Math.min(popup.roomBelow(), popup.room.height)
            target: slot.instance ? Math.max(1, Math.min(slot.instance.implicitHeight, sized.room > 0 ? sized.room : popup.room.height)) : 1

            PluginSlot {
                id: slot
                // SummonHost hands a dropped entry's surface no request again.
                listed: popup.request !== undefined
                kind: popup.kind
                pluginId: popup.pluginId
                hostKey: popup.kind
                settingsPage: Registry.settingsPageOf(popup.kind, popup.pluginId)
                screen: popup.screen
                closeOnUnload: true
                anchors.fill: parent
                // The slot gives its focus to the key sink below while the card
                // closes, and a reopen takes it back with the focus the plugin
                // had inside it.
                focus: !popup.closing
                Keys.onEscapePressed: popup.requestDismiss()
                onBuilt: instance => {
                    popup.built(instance);
                    slot.focusInitial();
                }
                onBuildFailed: key => popup.requestDismiss()
            }

            // A closing card takes no key: the sink holds the focus and accepts
            // every key. Without it Tab would focus a control in the card, since
            // Qt's tab chain enters any enabled item and the card stays enabled.
            Item {
                focus: popup.closing
                Keys.onPressed: event => event.accepted = true
            }

            // A closing card takes no press or wheel, and stays enabled: every
            // qs.Ui control draws its disabled look from `enabled`. A pointer
            // handler under this area is still offered the press. Hidden, it
            // still makes Qt skip the card's children for a press outside the
            // card: Qt 6.11 QQuickItemPrivate::effectivelyClipsEventHandlingChildren
            // reads a child's accepted buttons, not its visibility, and keeps
            // the last child's answer. Outside the card is outside the mask.
            // keyboard-path: none, as this blocks input and takes no action
            // pointer-cursor-exempt: it covers a closing card, not a control
            MouseArea {
                anchors.fill: parent
                visible: popup.closing
                acceptedButtons: Qt.AllButtons
                onWheel: wheel => wheel.accepted = true
            }
        }
    }
}
