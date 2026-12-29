import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Core
import "../Core/Dispatch.js" as Dispatch

// Passive content and notices must leave reserved desktop space free.
// Mask only declared input items so gaps pass presses to the application;
// content that needs the whole surface opts into inputAll.
PanelWindow {
    id: surface

    required property string placement
    required property int inset
    property point cornerOffset: Qt.point(0, 0)
    property var inputItems: []
    property bool inputAll: false
    // The engine's presentation feedback for this window's frames
    // (Quickshell.Wayland PresentationFeedback, VGS engine 5): the content
    // reads whether the compositor reports presentation, and each frame's
    // serial once it is submitted, then presented or discarded. A frame
    // pending at a hide or a surface loss gets neither answer. Each answer
    // costs a protocol object per frame, so the window asks only while its
    // content wants them.
    property bool presentationWanted: false
    readonly property bool presentationAvailable: PresentationFeedback.available
    signal feedbackSubmitted(int serial)
    signal feedbackPresented(int serial)
    signal feedbackDiscarded(int serial)
    PresentationFeedback.enabled: presentationWanted
    PresentationFeedback.onSubmitted: serial => surface.feedbackSubmitted(serial)
    PresentationFeedback.onPresented: serial => surface.feedbackPresented(serial)
    PresentationFeedback.onDiscarded: serial => surface.feedbackDiscarded(serial)
    property var releaseInputSurface: null
    property var maskHistory: null
    readonly property var inputParts: inputRegions.items.map(part => part ? ({ x: part.x, y: part.y, w: part.width, h: part.height }) : null)
    onInputPartsChanged: if (maskHistory !== null) maskHistory.replace(inputParts, maskClock.elapsed() * 1000)
    ElapsedTimer { id: maskClock } // https://quickshell.org/docs/v0.3.1/types/Quickshell/ElapsedTimer/
    readonly property var inputWindow: surface.contentItem.Window.window
    onInputWindowChanged: {
        if (releaseInputSurface !== null) releaseInputSurface();
        maskClock.restart();
        maskHistory = Dispatch.inputMaskHistory(inputParts);
        releaseInputSurface = Compositor.inputSurface(inputWindow, readInputMask);
    }
    Component.onDestruction: if (releaseInputSurface !== null) releaseInputSurface()

    // LayerHost anchors at reserved left/top (scripts/smoke/rows/layers.sh).
    // QS 0.3.1 QsWindow gives configured size, Region integer bounds.
    function readInputMask(monitor) {
        if (!visible || !backingWindowVisible || screen === null || screen.name !== monitor.name) return null;
        const reserved = monitor.reserved;
        if (!edges.left || !edges.top || !Array.isArray(reserved) || reserved.length !== 4 || !reserved.every(Number.isFinite)) return null;
        return {
            output: screen.name, namespace: WlrLayershell.namespace, pid: Quickshell.processId,
            x: reserved[0] + margins.left, y: reserved[1] + margins.top, w: width, h: height,
            parts: inputAll || mask !== inputRegion ? null : maskHistory.read(inputParts, maskClock.elapsed() * 1000)
        };
    }

    readonly property var edges: edgesOf(placement)

    function lineageOf(item) {
        const items = [];
        while (item !== null) {
            items.push(item);
            item = item.parent;
        }
        return items;
    }

    function edgesOf(placement) {
        switch (placement) {
        case "center": return { top: true, bottom: true, left: true, right: true };
        case "top-left": return { top: true, bottom: false, left: true, right: false };
        case "top-right": return { top: true, bottom: false, left: false, right: true };
        case "bottom-left": return { top: false, bottom: true, left: true, right: false };
        case "bottom-right": return { top: false, bottom: true, left: false, right: true };
        }
        throw new Error("OverlaySurface: placement=" + JSON.stringify(placement) + " is not center or a corner");
    }

    anchors { top: edges.top; bottom: edges.bottom; left: edges.left; right: edges.right }
    margins { top: inset + cornerOffset.y; bottom: inset; left: inset + cornerOffset.x; right: inset }
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    color: "transparent"
    mask: inputAll ? null : inputRegion
    WlrLayershell.layer: WlrLayer.Overlay

    Region {
        id: inputRegion
        regions: inputRegions.items
    }

    // REVISIT(D026): non-rectangular input needs more than an item's rectangle.
    Instantiator {
        id: inputRegions
        property var items: []
        model: surface.inputItems
        onObjectAdded: (index, object) => {
            const next = items.slice();
            next.splice(index, 0, object);
            items = next;
        }
        onObjectRemoved: (index, object) => {
            items = items.filter(item => item !== object);
        }
        delegate: Region {
            id: inputPart
            required property Item modelData
            property int geometryRevision: 0
            readonly property var lineage: surface.lineageOf(modelData)
            readonly property rect rectangle: {
                const revision = geometryRevision;
                return modelData === null ? Qt.rect(0, 0, 0, 0) : surface.itemRect(modelData);
            }
            onLineageChanged: geometryRevision++
            x: Math.trunc(rectangle.x)
            y: Math.trunc(rectangle.y)
            width: Math.ceil(rectangle.width)
            height: Math.ceil(rectangle.height)

            // Region.item in 0.3.1 observes only the item's local geometry.
            // Parent layout, scrolling and remapping also move its mask.
            property QtObject geometryWatch: Instantiator {
                model: inputPart.lineage
                delegate: Connections {
                    required property Item modelData
                    target: modelData
                    function onXChanged() { inputPart.geometryRevision++; }
                    function onYChanged() { inputPart.geometryRevision++; }
                    function onWidthChanged() { inputPart.geometryRevision++; }
                    function onHeightChanged() { inputPart.geometryRevision++; }
                }
            }
        }
    }
}
