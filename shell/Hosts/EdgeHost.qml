import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Core

// The small windows at a screen edge, one per `showEdge` registration and
// screen, above the applications and below LayerHost's overlay layer. They
// never take the keyboard (D164).
//
// The content declares:
//   edge       "bottom", "left", "right" or "top"
//   thickness  the window's depth from the edge, in logical pixels
//   length     its size along the edge, centred on it, which the core does
//              not bound to the screen
//   shown      whether the window is out
//   strip      whether a strip at the edge reports the pointer meanwhile
//   reserve    whether applications keep clear of the window while it is
//              out
// and reads `screen`, its copy's screen, and `atEdge`: the pointer has
// rested on the strip, or is on the window.
//
// This is no mode of LayerHost: Dispatch.passiveGap needs exactly one input
// record per `vgs:layer` window, and OverlaySurface.readInputMask answers
// only for a window anchored left and top.
//
// With no registration the inner Variants builds nothing, so no window, no
// timer and no reading of Hyprland exists.
Scope {
    id: host

    // How long the pointer rests on the strip before it counts, in ms: the
    // one value to change to make every edge window answer sooner or later.
    readonly property int restMs: 120

    // One edge anchored alone, so Hyprland centres the window on it, clear
    // of the space other layers reserve.
    component EdgeWindow: PanelWindow {
        id: surface

        property var output: null
        property bool wanted: false
        property string edge: "bottom"
        property int along: 1
        property int depth: 1
        property bool leaving: false
        property string layerName: "vgs:edge"
        // Mapped past `wanted` while a popup is open, drawing nothing and
        // with an empty mask.
        readonly property bool hiding: hold.held && !wanted
        readonly property bool horizontal: edge === "bottom" || edge === "top"

        screen: output
        // `visible` reads `output`, not the window's own screen: Quickshell
        // 0.3.1 emits the window's screenChanged as it maps
        // (ProxyWindowBase::completeWindow), which would re-enter the binding.
        visible: output !== null && (wanted || leaving || hold.held)
        contentItem.visible: !hiding
        mask: hiding || leaving ? nothing : null
        anchors {
            bottom: edge === "bottom"
            left: edge === "left"
            right: edge === "right"
            top: edge === "top"
        }
        // The layer shell refuses a zero size on an axis with no two
        // opposite anchors, and content that has not measured itself is 0.
        implicitWidth: Math.max(1, horizontal ? along : depth)
        implicitHeight: Math.max(1, horizontal ? depth : along)
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: layerName
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Region { id: nothing }
        PopupHold { id: hold; mapped: surface.visible }
    }

    // Every screen keeps its scope, as in LayerHost.
    Variants {
        model: Quickshell.screens

        Scope {
            id: onScreen

            required property var modelData

            Variants {
                model: Layers.edgeSerials

                EdgeWindow {
                    id: win

                    required property int modelData
                    // Read once, not bound: the entry leaves Layers before
                    // its window goes.
                    property var entry: null
                    property Item content: null
                    property string builtOn: ""
                    // A fullscreen window on this screen's workspace. The
                    // workspace's own hasFullscreen is true for a maximized
                    // window too, which leaves the edge free. Quickshell
                    // 0.3.1 can keep a closed window's entry, but clears its
                    // `wayland` as the window's handle goes
                    // (HyprlandToplevel::setWaylandHandle), so a kept entry
                    // answers nothing here. A close takes the entry off the
                    // workspace's list, which reads this again.
                    readonly property bool fullscreen: {
                        const monitor = onScreen.modelData === null ? null : Hyprland.monitorFor(onScreen.modelData);
                        const workspace = monitor === null ? null : monitor.activeWorkspace;
                        return workspace !== null && workspace.toplevels.values.some(t => t.wayland !== null && t.wayland.fullscreen);
                    }
                    readonly property bool usable: content !== null && !fullscreen
                    // HyprlandLayer ranks the bar first even when it maps again.
                    readonly property bool reserving: wanted && content.reserve === true
                    // What the passive layers keep clear of. They already
                    // stand clear of reserved space.
                    readonly property var covers: wanted && !reserving && output !== null
                        ? [{ output: output.name, edge: edge, depth: Math.ceil(depth) }] : []
                    property bool atEdge: false
                    readonly property var barRequest: usable && output !== null && content.strip === true && content.barEdge === true
                        ? [{ output: output.name, edge: edge }] : []
                    onBarRequestChanged: if (builtOn !== "") Layers.setBarEdgeRequest(coversKey(), barRequest)
                    // Only the outer pixel starts a reveal. Once open, the
                    // free part of the bar carries the pointer to the dock.
                    readonly property var barPoint: barRequest.length === 0 ? null : Layers.allRows(Layers.barEdgePoints).find(point => {
                        if (point.output !== output.name || point.edge !== edge) return false;
                        const span = horizontal ? output.width : output.height;
                        return Math.abs(point.at - span / 2) < along / 2;
                    }) || null
                    readonly property bool pointed: stripHover.hovered || hover.hovered || barPoint !== null

                    output: onScreen.modelData
                    wanted: usable && content.shown === true
                    leaving: usable && !wanted && content.leaving === true
                    layerName: content !== null && content.ownsMotion === true ? "vgs:" + entry.pluginId.slice(4) : "vgs:edge"
                    edge: content === null ? "bottom" : content.edge
                    along: content === null ? 1 : content.length
                    depth: content === null ? 1 : content.thickness
                    exclusiveZone: reserving ? depth : 0

                    Component.onCompleted: build()
                    Component.onDestruction: drop()
                    onCoversChanged: if (builtOn !== "") Layers.setEdgeCovers(coversKey(), covers)

                    // A pointer passing from the strip to the window leaves
                    // the one before it enters the other, so a drop counts
                    // once the turn has ended.
                    onPointedChanged: if (!pointed) Qt.callLater(win.settle)
                    function settle() { if (!pointed) atEdge = false; }

                    // Qt sends a window that is destroyed no leave, and a
                    // HoverHandler clears `hovered` when it is disabled
                    // (Qt 6.12 QQuickHoverHandlerPrivate::onEnabledChanged).
                    HoverHandler {
                        id: hover
                        enabled: win.wanted
                        onHoveredChanged: if (hovered) win.atEdge = true
                    }

                    // The one timer runs only at the strip or the outer pixel.
                    Timer {
                        interval: host.restMs
                        running: (stripHover.hovered || (win.barPoint !== null && win.barPoint.outer)) && !win.atEdge
                        onTriggered: win.atEdge = true
                    }

                    // The strip has nothing to draw and asks for no frame
                    // while the shell is still. Qt 6.12 draws one in every
                    // window each time its animation driver starts
                    // (QSGThreadedRenderLoop::animationStarted), so the strip
                    // draws one frame whenever an animation starts in a
                    // shell with none running, and one as its own Timer
                    // ends as the last (QQmlAnimationTimer::stopTimer). It
                    // stays mapped under a shown
                    // window until the pointer has left it: Hyprland 0.57.2
                    // moves the pointer to a layer as it maps
                    // (CLayerSurface::onMap, refocusPointer).
                    EdgeWindow {
                        id: strip
                        objectName: "strip"
                        output: win.output
                        wanted: win.usable && win.content.strip === true && (!win.wanted || stripHover.hovered)
                        edge: win.edge
                        layerName: win.layerName
                        along: win.along
                        depth: 2

                        HoverHandler {
                            id: stripHover
                            enabled: strip.wanted
                        }
                    }

                    Connections {
                        target: Layers
                        function onReleased(serial) { if (serial === win.modelData) win.drop(); }
                    }

                    function coversKey() { return "edge:" + modelData + ":" + builtOn; }

                    function build() {
                        entry = Layers.entryOf(modelData);
                        if (entry === null) {
                            console.error("layers: no registration for serial " + modelData + ": the host's model ran ahead of Layers.entries");
                            return;
                        }
                        const name = output ? output.name : "";
                        const item = Layers.build(entry, name, win.contentItem, made => {
                            if (["bottom", "left", "right", "top"].indexOf(made.edge) === -1)
                                throw new Error("edge=" + JSON.stringify(made.edge) + " is not bottom, left, right or top");
                            made.screen = Qt.binding(() => onScreen.modelData);
                            made.atEdge = Qt.binding(() => win.atEdge);
                            made.anchors.fill = win.contentItem;
                        });
                        if (item === null) return;
                        builtOn = name;
                        content = item;
                        Layers.setBarEdgeRequest(coversKey(), barRequest);
                    }

                    function drop() {
                        if (content === null || entry === null) return;
                        const item = content;
                        const name = builtOn;
                        content = null;
                        Layers.setEdgeCovers(coversKey(), []);
                        Layers.setBarEdgeRequest(coversKey(), []);
                        builtOn = "";
                        Layers.unbuild(entry, name, item);
                    }
                }
            }
        }
    }
}
