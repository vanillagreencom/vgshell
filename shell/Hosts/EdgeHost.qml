import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Core

// The small windows at a screen edge, one per `showEdge` registration and
// screen, above the applications and below LayerHost's overlay layer. They
// never take the keyboard.
//
// The content declares:
//   edge       "bottom", "left", "right" or "top"
//   thickness  the window's depth from the edge, in logical pixels
//   length     its size along the edge, centred on it
//   shown      whether the window is out
//   strip      whether a strip at the edge reports the pointer meanwhile
// and reads `atEdge`: the pointer has rested on the strip, or is on the
// window.
//
// This is no mode of LayerHost: Dispatch.passiveGap needs exactly one input
// record per `vgs:layer` window, and OverlaySurface.readInputMask answers
// only for a window anchored left and top.
Scope {
    id: host

    // One edge anchored alone, so Hyprland centres the window on it, clear
    // of the space other layers reserve.
    component EdgeWindow: PanelWindow {
        property string edge: "bottom"
        property int along: 1
        property int depth: 1
        readonly property bool horizontal: edge === "bottom" || edge === "top"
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
        WlrLayershell.namespace: "vgs:edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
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
                    readonly property bool shown: content !== null && content.shown === true
                    property bool atEdge: false
                    readonly property bool pointed: stripHover.hovered || hover.hovered

                    // `visible` reads the model's screen, not the window's:
                    // Quickshell 0.3.1 emits the window's screenChanged as it
                    // maps (ProxyWindowBase::completeWindow), which would
                    // re-enter this binding.
                    screen: onScreen.modelData
                    visible: onScreen.modelData !== null && shown
                    edge: content === null ? "bottom" : content.edge
                    along: content === null ? 1 : content.length
                    depth: content === null ? 1 : content.thickness

                    Component.onCompleted: build()
                    Component.onDestruction: drop()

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
                        enabled: win.visible
                        onHoveredChanged: if (hovered) win.atEdge = true
                    }

                    // The one timer, and it runs only while the pointer is
                    // on the strip.
                    Timer {
                        interval: 150
                        running: stripHover.hovered && !win.atEdge
                        onTriggered: win.atEdge = true
                    }

                    // The strip draws nothing, so it needs no frame after
                    // the one that maps it. It stays mapped under a shown
                    // window until the pointer has left it: Hyprland 0.57.2
                    // moves the pointer to a layer as it maps
                    // (CLayerSurface::onMap, refocusPointer).
                    EdgeWindow {
                        id: strip
                        objectName: "strip"
                        screen: onScreen.modelData
                        visible: onScreen.modelData !== null && win.content !== null && win.content.strip === true
                            && (!win.shown || stripHover.hovered)
                        edge: win.edge
                        along: win.along
                        depth: 2

                        HoverHandler {
                            id: stripHover
                            enabled: strip.visible
                        }
                    }

                    Connections {
                        target: Layers
                        function onReleased(serial) { if (serial === win.modelData) win.drop(); }
                    }

                    function build() {
                        entry = Layers.entryOf(modelData);
                        if (entry === null) {
                            console.error("layers: no registration for serial " + modelData + ": the host's model ran ahead of Layers.entries");
                            return;
                        }
                        const name = screen ? screen.name : "";
                        const item = Layers.build(entry, name, win.contentItem, made => {
                            if (["bottom", "left", "right", "top"].indexOf(made.edge) === -1)
                                throw new Error("edge=" + JSON.stringify(made.edge) + " is not bottom, left, right or top");
                            made.atEdge = Qt.binding(() => win.atEdge);
                            made.anchors.fill = win.contentItem;
                        });
                        if (item === null) return;
                        content = item;
                        builtOn = name;
                    }

                    function drop() {
                        if (content === null || entry === null) return;
                        const item = content;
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
