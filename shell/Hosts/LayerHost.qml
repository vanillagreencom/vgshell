import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Core
import qs.Ui

// Passive layers take no keyboard and restrict pointer input to the
// content's declared mask, so decoration cannot steal application input.
//
// A surface whose content stops being shown while a popup holds the
// keyboard grab (OverlayState.grabs) stays mapped, its content hidden and
// its mask empty, until the last grab ends. Hyprland 0.56.2
// LayerSurface.cpp CLayerSurface::onUnmap gives keyboard focus to
// focusState()->surface() when the unmapping layer had neither keyboard nor
// pointer focus, ignoring the popup's grab, its own or the bars' shared one
// (PopupGrab): the popup stays open and its keys go to the main window.
// Remove when a Hyprland release that VGS requires stops returning keyboard
// focus to the main window when an on-screen display closes while a popup
// holds it, checked against Hyprland's own changelog or code. The content
// hides when its plugin says; only the unmap waits. Known limit: a release,
// disable or reload during a grab destroys the surface, and Hyprland still
// moves the keyboard then.
Scope {
    id: host

    Component.onCompleted: Plugins.registerHost("layer", host)

    // Every screen keeps its scope, surfaces or none, so a registration that
    // ends as another begins never tears a scope down while its inner
    // Variants still answers the new one.
    Variants {
        model: Quickshell.screens

        Scope {
            id: onScreen

            required property var modelData

            Variants {
                model: Layers.serials

                OverlaySurface {
                    id: win

                    required property int modelData
                    // Read once, not bound: the entry leaves Layers before its
                    // surface goes.
                    property var entry: null
                    property Item content: null
                    property var targetScreen: onScreen.modelData
                    property bool framePresented: false
                    property bool frameIndicatorDrawn: false
                    property int frameEpoch: 0
                    // As in BarHost, only the eligible suffix needs a snapshot.
                    property double pendingPolishes: 0
                    property double eligiblePolishes: 0
                    property var polishedFrame: null
                    property var synchronizedFrame: null
                    property var submittedFrames: new Map()
                    readonly property var frameWindow: contentItem.Window.window
                    // The content keeps clear of the edge windows (EdgeHost)
                    // by its own margins, so the surface and its input
                    // record keep their box, and every plugin's layer moves
                    // without knowing why.
                    readonly property var clear: Layers.edgeClear(targetScreen)
                    readonly property bool captureIndicatorDrawn: content !== null && content.captureIndicatorDrawn === true
                    readonly property bool framePending: mapped && presentationAvailable && !presented
                    readonly property bool shown: content !== null && (content.shown === undefined || content.shown === true)
                    // Mapped past `shown` while a grab is open; set only by
                    // a grab or a map, never by the drop of `shown`.
                    property bool held: false
                    readonly property bool hiding: held && !shown
                    readonly property bool mapped: !hiding && visible && backingWindowVisible && screen === targetScreen
                    readonly property bool presented: mapped && presentationAvailable && framePresented
                        && frameIndicatorDrawn === captureIndicatorDrawn
                    // The screen name the content was built on, kept while the
                    // screen itself reads null during teardown.
                    property string builtOn: ""
                    placement: "center"
                    inset: 0
                    inputAll: !hiding && content !== null && content.inputAll === true
                    inputItems: !hiding && content !== null && content.inputItems !== undefined ? content.inputItems : []
                    presentationWanted: framePending || (content !== null && content.presentationWanted === true)
                    screen: targetScreen
                    // `shown` is independent of Item.visible, which inherits
                    // the hidden host and cannot request that host's map.
                    visible: targetScreen !== null && content !== null && (shown || held) && !remapping
                    // The host's item, not the plugin's root, which may bind
                    // its own `visible`.
                    contentItem.visible: !hiding
                    // A plugin whose manifest sets `glassMaterial` holds only
                    // glass cards here, so while the Glass page's style is
                    // Clear its layer maps under the material namespace
                    // (HyprlandLayer.MATERIAL_NAMESPACES) and its
                    // GlassSurfaces may draw Clear. Quickshell reads a
                    // layer's namespace only when it makes the surface
                    // (WlrLayershell `namespace`: "Cannot be set after
                    // windowConnected"; LayerSurface passes it to
                    // get_layer_surface) and makes a new surface on every
                    // show (WlrLayershell::deleteOnInvisible), so a style
                    // change while the layer shows remaps it: hidden,
                    // renamed, shown again on the next turn.
                    readonly property bool wantsMaterial: entry !== null && Registry.manifests[entry.pluginId] !== undefined
                        && Registry.manifests[entry.pluginId].glassMaterial === true && Theme.glassStyle === "clear"
                    property bool glassMaterial: false
                    property bool remapping: false
                    WlrLayershell.namespace: glassMaterial ? "vgs:layer-glass" : "vgs:layer"
                    onWantsMaterialChanged: remap()
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                    Component.onCompleted: build()
                    Component.onDestruction: drop()
                    onVisibleChanged: {
                        invalidateFrame();
                        if (visible && OverlayState.grabs > 0) held = true;
                    }
                    onHidingChanged: invalidateFrame()
                    onBackingWindowVisibleChanged: invalidateFrame()
                    onPresentationAvailableChanged: invalidateFrame()
                    onContentChanged: invalidateFrame()
                    onScreenChanged: invalidateFrame()
                    onCaptureIndicatorDrawnChanged: invalidateFrame()
                    onFramePendingChanged: if (framePending) Qt.callLater(requestFrame)
                    onFrameWindowChanged: {
                        pendingPolishes = 0;
                        synchronizedFrame = null;
                        invalidateFrame();
                    }

                    function invalidateFrame() {
                        frameEpoch++;
                        // A queued sync still consumes an older polish slot.
                        eligiblePolishes = 0;
                        polishedFrame = null;
                        submittedFrames.clear();
                        framePresented = false;
                        if (framePending) Qt.callLater(requestFrame);
                    }

                    function requestFrame() {
                        if (framePending && frameWindow !== null) frameWindow.update();
                    }

                    Connections {
                        target: win.frameWindow
                        // As in BarHost, the engine queues the serial after
                        // Qt 6.12 syncs the polished scene. An older snapshot
                        // cannot admit an orb that started drawing since.
                        function onAfterAnimating() {
                            const item = win.content;
                            win.pendingPolishes++;
                            win.polishedFrame = win.framePending && item !== null && item.visible && item.width > 0 && item.height > 0
                                ? { epoch: win.frameEpoch, indicatorDrawn: win.captureIndicatorDrawn } : null;
                            win.eligiblePolishes = win.polishedFrame === null ? 0 : win.eligiblePolishes + 1;
                        }
                        function onAfterSynchronizing() {
                            win.synchronizedFrame = win.pendingPolishes > 0 && win.pendingPolishes === win.eligiblePolishes
                                ? win.polishedFrame : null;
                            if (win.pendingPolishes > 0) win.pendingPolishes--;
                            if (win.synchronizedFrame !== null) win.eligiblePolishes--;
                        }
                    }
                    onFeedbackSubmitted: serial => {
                        if (!framePending) return;
                        const drawn = synchronizedFrame;
                        if (drawn !== null && drawn.epoch === frameEpoch) submittedFrames.set(serial, drawn);
                        else if (eligiblePolishes > 0) requestFrame();
                    }
                    // Qt 6.12's QML notifier calls handlers in connection
                    // order. This handler is connected before build()
                    // creates the content and its approval feedback handler.
                    // https://code.qt.io/cgit/qt/qtdeclarative.git/tree/src/qml/qml/qqmlnotifier.cpp?h=6.12
                    onFeedbackPresented: serial => {
                        const drawn = submittedFrames.get(serial);
                        if (drawn === undefined || drawn.epoch !== frameEpoch
                                || drawn.indicatorDrawn !== captureIndicatorDrawn || !framePending) return;
                        submittedFrames.clear();
                        frameIndicatorDrawn = drawn.indicatorDrawn;
                        framePresented = true;
                    }
                    onFeedbackDiscarded: serial => submittedFrames.delete(serial)

                    Connections {
                        target: Layers
                        function onReleased(serial) { if (serial === win.modelData) win.drop(); }
                    }

                    // The last grab ends inside the popup's onVisibleChanged:
                    // Qt QWindowPrivate::setVisible emits visibleChanged
                    // before platformWindow->setVisible(false), so the
                    // xdg_popup is destroyed only after this handler. The
                    // release waits a turn, so the popup's destroy reaches
                    // Hyprland before the layer's unmap.
                    Connections {
                        target: OverlayState
                        function onGrabsChanged() {
                            if (OverlayState.grabs > 0) {
                                if (win.visible) win.held = true;
                                if (plates.visible) plates.held = true;
                            } else {
                                Qt.callLater(win.release);
                            }
                        }
                    }

                    function release() {
                        if (OverlayState.grabs === 0) {
                            plates.held = false;
                            held = false;
                        }
                    }

                    function remap() {
                        if (glassMaterial === wantsMaterial) return;
                        if (!visible) {
                            glassMaterial = wantsMaterial;
                            return;
                        }
                        remapping = true;
                        glassMaterial = wantsMaterial;
                        Qt.callLater(() => win.remapping = false);
                    }

                    // The content's glass plates, when it lends them
                    // (`plateLayer`), in a layer of their own under the
                    // material namespace, so the compositor's layer glass
                    // reaches the plates' faint Clear body and nothing else
                    // the content draws, such as Jarvis's orb
                    // (HyprlandLayer.MATERIAL_NAMESPACES). `platesShown`
                    // requests the window for either plates or a popup
                    // anchored to them (Quickshell 0.3.1 PopupWindow.anchor).
                    // A grab holds this layer through popup teardown, just
                    // as it holds the main layer. The plates
                    // move here once, translated from the orb layer into
                    // the window's smaller viewport. They go back to the
                    // content before it goes. Its input region is the
                    // content's `plateInputItems`; `presented` reads as the
                    // content's own layer's does.
                    OverlaySurface {
                        id: plates
                        readonly property Item item: win.content !== null && win.content.plateLayer !== undefined ? win.content.plateLayer : null
                        readonly property bool glassMaterial: true
                        readonly property rect liveBounds: item === null ? Qt.rect(0, 0, 0, 0) : win.content.plateBounds
                        readonly property bool hasLiveBounds: liveBounds.width > 0 && liveBounds.height > 0
                        // The engine can report presentation availability
                        // only after it maps the window. That reading can
                        // change a request card's height, so the content's
                        // request maps the window and the bounds size it.
                        readonly property bool shown: item !== null && win.visible && !win.hiding
                            && win.content.platesShown === true
                        property rect lastBounds: Qt.rect(0, 0, 0, 0)
                        readonly property rect viewport: (shown && hasLiveBounds) || !held ? liveBounds : lastBounds
                        property bool held: false
                        property bool framePresented: false
                        // QsWindow width/height are the configured size;
                        // implicitWidth/Height are requests. Held-request
                        // feedback checks this match before drawing a frame.
                        // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
                        readonly property bool viewportReady: width === viewport.width && height === viewport.height
                        readonly property bool presented: shown && viewportReady && backingWindowVisible && framePresented
                        // The orb's all-edge window and this top-left
                        // window use the same available area. Opposite
                        // anchors stretch PanelWindow, so only anchor this
                        // window's origin and request the plate dimensions.
                        // The bounds count from the content, which the edge
                        // windows can push off this window's origin.
                        // https://quickshell.org/docs/v0.3.1/types/Quickshell/PanelWindow/
                        placement: "top-left"
                        inset: 0
                        cornerOffset: Qt.point(viewport.x + win.clear.left, viewport.y + win.clear.top)
                        implicitWidth: Math.max(1, viewport.width)
                        implicitHeight: Math.max(1, viewport.height)
                        screen: win.targetScreen
                        visible: item !== null && win.visible && (shown || held)
                        contentItem.visible: shown
                        inputItems: shown && win.content.plateInputItems !== undefined ? win.content.plateInputItems : []
                        presentationWanted: shown && win.content.platePresentationWanted === true
                        WlrLayershell.namespace: "vgs:layer-glass"
                        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                        onItemChanged: if (item !== null) item.parent = contentItem
                        onLiveBoundsChanged: if (hasLiveBounds) lastBounds = liveBounds
                        Binding { target: plates.item; property: "x"; value: -plates.viewport.x }
                        Binding { target: plates.item; property: "y"; value: -plates.viewport.y }
                        onVisibleChanged: {
                            framePresented = false;
                            if (visible && OverlayState.grabs > 0) held = true;
                        }
                        onShownChanged: framePresented = false
                        onBackingWindowVisibleChanged: framePresented = false
                        onViewportReadyChanged: if (!viewportReady) framePresented = false

                        Connections {
                            target: plates.item !== null ? plates.item.Window.window : null
                            function onFrameSwapped() {
                                if (plates.shown && plates.viewportReady && plates.backingWindowVisible) plates.framePresented = true;
                            }
                        }
                    }

                    function build() {
                        entry = Layers.entryOf(modelData);
                        if (entry === null) {
                            console.error("layers: no registration for serial " + modelData + ": the host's model ran ahead of Layers.entries");
                            return;
                        }
                        const name = screen ? screen.name : "";
                        const item = Layers.build(entry, name, win.contentItem, made => {
                            made.screen = Qt.binding(() => win.targetScreen);
                            made.anchors.fill = win.contentItem;
                            made.anchors.bottomMargin = Qt.binding(() => win.clear.bottom);
                            made.anchors.leftMargin = Qt.binding(() => win.clear.left);
                            made.anchors.rightMargin = Qt.binding(() => win.clear.right);
                            made.anchors.topMargin = Qt.binding(() => win.clear.top);
                        });
                        if (item === null) return;
                        content = item;
                        builtOn = name;
                    }

                    function drop() {
                        if (content === null || entry === null) return;
                        const item = content;
                        // The plates go back to their content, which
                        // destroys them with it.
                        if (plates.item !== null) plates.item.parent = item;
                        const name = builtOn;
                        content = null;
                        builtOn = "";
                        Layers.unbuild(entry, name, item);
                    }
                }
            }
        }
    }
}
