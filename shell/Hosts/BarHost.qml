import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import qs.Core
import qs.Commons
import qs.Ui

// A disabled, unknown or broken bar must reserve no desktop space.
// Hiding a layer-shell window releases its Wayland surface's reserved
// space while retaining the plugin instance for the next show.
Item {
    id: host

    required property var modelData
    readonly property var screen: modelData
    readonly property bool screenPresent: Quickshell.screens.indexOf(screen) !== -1
    // The screen is null while its Variants entry is torn down.
    readonly property string hostKey: "bar:" + (screen ? screen.name : "")

    // The slot key the active bar would load under, or "" when no bar can
    // be built. A key whose build failed is remembered so the window is not
    // re-created for it; a source revision change makes a new key.
    readonly property string wantedKey: Registry.slotKey(Registry.activeBarId)
    property string brokenKey: ""

    Loader {
        id: surface
        // Quickshell.screens drops a removed screen before Qt moves its
        // windows to another screen, and a window still built then gets a
        // layer surface there, reserving space twice until it goes.
        active: host.screenPresent && host.wantedKey !== "" && host.wantedKey !== host.brokenKey
        sourceComponent: PanelWindow {
            id: barWindow
            screen: host.screen

            anchors { top: true; left: true; right: true }
            implicitHeight: Theme.bar.height
            exclusiveZone: implicitHeight
            color: Theme.bar.background
            WlrLayershell.namespace: "vgs:bar"
            WlrLayershell.layer: WlrLayer.Top
            // Quickshell 0.3.1 defers native window deletion after the Loader
            // drops its item. Hide first, or Qt can remap it as a toplevel
            // while a removed output migrates its windows.
            visible: host.screenPresent && PluginLogic.barShown(slot.instance)

            // QsWindow's visible and backingWindowVisible are distinct;
            // windowTransform invalidates its non-reactive item mapping.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
            // Qt 6.12 polishes before syncing. The sync and engine's
            // submitted callback queue from the render thread in order.
            // A skipped sync leaves an older snapshot, which cannot
            // acknowledge a newer epoch.
            // https://doc.qt.io/qt-6/qquickwindow.html#afterSynchronizing
            // PresentationFeedback comes from VGS engine 5 (VGS-2641).
            property int frameEpoch: 0
            property bool framePublished: false
            // Keep the publication address while a removed screen becomes null.
            property string observationHost: ""
            property var observedWidgets: []
            // Count all unmatched polishes and their eligible suffix. Only
            // the suffix needs a snapshot, with equivalent rows in this epoch.
            property double pendingPolishes: 0
            property double eligiblePolishes: 0
            property var polishedFrame: null
            property var synchronizedFrame: null
            property var submittedFrames: new Map()
            readonly property var frameWindow: contentItem.Window.window
            readonly property bool feedbackAvailable: PresentationFeedback.available
            // Item.transform is a list without a notify signal (Qt 6.12.1
            // qquickitem.h). Reading it in a binding warns on every geometry
            // change. Track the bindable inputs here and check the list in
            // the change handler, before the new candidates can be published.
            readonly property var candidateInputs: observeItems(true)
            property var candidates: []
            onCandidateInputsChanged: candidates = observeItems(false)
            readonly property string candidateKey: JSON.stringify(candidates)
            readonly property bool framePending: feedbackAvailable && candidates.length > 0 && !framePublished
            PresentationFeedback.enabled: framePending
            PresentationFeedback.onSubmitted: serial => barWindow.frameSubmitted(serial)
            PresentationFeedback.onPresented: serial => barWindow.framePresented(serial)
            PresentationFeedback.onDiscarded: serial => submittedFrames.delete(serial)
            onCandidateKeyChanged: invalidateFrame()
            readonly property var covers: observeCovers()
            onCoversChanged: Layers.setBarCovers(observationHost, covers)
            readonly property string barEdge: anchors.top ? "top" : anchors.bottom ? "bottom" : anchors.left ? "left" : "right"
            readonly property bool watchEdge: visible && host.screenPresent && Layers.allRows(Layers.barEdgeRequests)
                .some(row => row.output === host.screen.name && row.edge === barEdge)
            readonly property var edgePoint: {
                if (!watchEdge || !around.containsMouse || barPress.active) return [];
                const point = around.mapToItem(contentItem, around.mouseX, around.mouseY);
                const horizontal = barEdge === "top" || barEdge === "bottom";
                const depth = horizontal ? point.y : point.x;
                const extent = horizontal ? height : width;
                if (!contentItem.contains(point) || pluginAt(slot.instance, point) !== null) return [];
                const outer = Math.floor(depth) === (barEdge === "top" || barEdge === "left" ? 0 : extent - 1);
                return [{ output: host.screen.name, edge: barEdge, at: horizontal ? point.x : point.y, outer: outer }];
            }
            onEdgePointChanged: Layers.setBarEdgePoint(observationHost, edgePoint)
            onVisibleChanged: widgetSetChanged()
            onBackingWindowVisibleChanged: widgetSetChanged()
            onScreenChanged: widgetSetChanged()
            onFeedbackAvailableChanged: invalidateFrame()
            onFramePendingChanged: if (framePending) Qt.callLater(requestFrame)
            onFrameWindowChanged: {
                pendingPolishes = 0;
                synchronizedFrame = null;
                invalidateFrame();
            }
            Component.onCompleted: {
                observationHost = host.hostKey;
                PopupGrab.addBar(barWindow);
                widgetSetChanged();
            }
            Component.onDestruction: {
                endBarPress();
                PopupGrab.removeBar(barWindow);
                invalidateFrame();
                Layers.setBarCovers(observationHost, []);
                Layers.setBarEdgePoint(observationHost, []);
            }

            function invalidateFrame() {
                frameEpoch++;
                // An in-flight sync still consumes an older polish slot.
                eligiblePolishes = 0;
                polishedFrame = null;
                submittedFrames.clear();
                Layers.setBarFrame(observationHost, []);
                framePublished = false;
                if (framePending) Qt.callLater(requestFrame);
            }

            function requestFrame() {
                if (framePending && frameWindow !== null) frameWindow.update();
            }

            // The rows of Plugins.built for the core's bar widgets on this bar.
            function widgetRows() {
                return (Plugins.built[host.hostKey] || []).filter(row => row.origin === "core" && row.kind === "bar-widget");
            }

            // Those rows while this bar is mapped on its own screen; none
            // otherwise, so nothing is observed on an unmapped bar.
            function mappedWidgetRows() {
                if (!visible || !backingWindowVisible || !host.screenPresent || screen !== host.screen) return [];
                return widgetRows();
            }

            function widgetSetChanged() {
                // Plugins.built also changes on every unrelated surface open
                // and close. Only a change to this bar's widgets feeds the
                // presentation binding.
                const current = mappedWidgetRows();
                if (current.length === observedWidgets.length && current.every((row, i) => row.instance === observedWidgets[i].instance)) return;
                observedWidgets = current;
                invalidateFrame();
            }

            // Refuse a partial, faded, clipped or transformed indicator.
            // Read every ancestor's geometry in this binding as mapToItem
            // alone records no dependency (QsWindow reference above).
            function whole(item, owner, watching) {
                if (item === null || item.width <= 0 || item.height <= 0) return false;
                let owned = false;
                for (let at = item; at !== null; at = at.parent) {
                    if (at === owner) owned = true;
                    if (!at.visible || at.opacity !== 1 || at.scale !== 1 || at.rotation !== 0) return false;
                    if (!watching && at.transform.length !== 0) return false;
                    const geometry = [at.x, at.y, at.width, at.height];
                    if (at.clip || at === contentItem) {
                        const p = item.mapToItem(at, 0, 0);
                        if (p.x < 0 || p.y < 0 || p.x + item.width > geometry[2] || p.y + item.height > geometry[3]) return false;
                    }
                    // A scrolling bar section already owns its whole-widget
                    // viewport, excluding its scroller buttons and fades.
                    if (at.shownX !== undefined && at.shownWidth !== undefined) {
                        const p = item.mapToItem(at, 0, 0);
                        if (p.x < at.shownX || p.x + item.width > at.shownX + at.shownWidth) return false;
                    }
                    if (at === contentItem) return owned;
                }
                return false;
            }

            function observeItems(watching) {
                const transform = windowTransform;
                const out = [];
                // The screen can disappear before onScreenChanged replaces
                // the observed widget set.
                if (!screen || screen !== host.screen) return out;
                for (const row of observedWidgets) {
                    const widget = row.instance;
                    if (!(widget instanceof BarWidget) || widget.presentationKey === "") continue;
                    const item = widget.presentationItem;
                    if (!(item instanceof BarItem) || !whole(item, widget, watching)) continue;
                    const dot = item.stateDotItem;
                    out.push({ plugin: row.id, revision: row.revision, output: screen.name,
                        key: widget.presentationKey, dot: dot !== null && whole(dot, item, watching) ? item.stateDot : "" });
                }
                return out;
            }

            // Each widget's declared cover, a box in this window, which
            // spans its output from the output's top edge (anchors above):
            // `x` across the output, `top` and `bottom` counted down from
            // this bar's bottom edge. The popup that draws the box follows its
            // anchor and empties the box as it closes (PassivePopup).
            function observeCovers() {
                const out = [];
                for (const row of mappedWidgetRows()) {
                    // A malformed widget can be published before createWidget rejects it.
                    if (!(row.instance instanceof BarWidget)) continue;
                    const cover = row.instance.cover;
                    if (!(cover.width > 0 && cover.height > 0)) continue;
                    out.push({ output: screen.name, x: cover.x, width: cover.width,
                        top: cover.y - height, bottom: cover.y + cover.height - height });
                }
                return out;
            }

            function framePolished() {
                pendingPolishes++;
                polishedFrame = framePending ? { epoch: frameEpoch, rows: candidates } : null;
                eligiblePolishes = polishedFrame === null ? 0 : eligiblePolishes + 1;
            }
            function frameSynchronized() {
                synchronizedFrame = pendingPolishes > 0 && pendingPolishes === eligiblePolishes ? polishedFrame : null;
                if (pendingPolishes > 0) pendingPolishes--;
                if (synchronizedFrame !== null) eligiblePolishes--;
            }
            function frameSubmitted(serial) {
                if (!framePending) return;
                const drawn = synchronizedFrame;
                if (drawn !== null && drawn.epoch === frameEpoch) submittedFrames.set(serial, drawn);
                else if (eligiblePolishes > 0) requestFrame();
            }
            function framePresented(serial) {
                const drawn = submittedFrames.get(serial);
                if (drawn === undefined || drawn.epoch !== frameEpoch || !framePending) return;
                submittedFrames.clear();
                framePublished = true;
                Layers.setBarFrame(observationHost, drawn.rows);
            }
            Connections {
                target: barWindow.frameWindow
                function onAfterAnimating() { barWindow.framePolished(); }
                function onAfterSynchronizing() { barWindow.frameSynchronized(); }
            }
            Connections {
                target: Plugins
                function onBuiltChanged() { barWindow.widgetSetChanged(); }
            }

            // The edge reader tests whole widget boxes. A left press also
            // needs the BarItem's hit band, which can extend past its face.
            // Check the bar's scrollers before the section they cover.
            function pluginAt(item, point) {
                const target = targetAt(item, point, null, true);
                return target === null ? null : target.widget?.moduleName || "none";
            }

            function targetAt(item, point, widget, boxOnly) {
                if (!item || !item.visible || item.opacity === 0) return null;
                if (item.clip || item instanceof BarItem || (boxOnly && item instanceof BarWidget)) {
                    if (!item.contains(item.mapFromItem(null, point.x, point.y))) return null;
                    if (item instanceof BarItem) return { widget: widget, button: item };
                    if (boxOnly && item instanceof BarWidget) return { widget: item, button: null };
                }
                if (item instanceof BarWidget) widget = item;
                const children = item.children;
                for (let i = children.length - 1; i >= 0; --i) {
                    const target = targetAt(children[i], point, widget, boxOnly);
                    if (target !== null) return target;
                }
                return item instanceof BarWidget && item.contains(item.mapFromItem(null, point.x, point.y))
                    ? { widget: item, button: null } : null;
            }

            // One record per left press. The observer outlives the widget,
            // so a withdrawal still has a result. BarItem reports the actual
            // click, and BarWidget reports the reason a preview ended.
            property var barPressRecord: null
            function beginBarPress(plugin, target, point) {
                const button = target === null ? null : target.button;
                const origin = button === null ? Qt.point(0, 0) : button.mapToItem(null, 0, 0);
                const record = {
                    plugin: plugin, widget: target === null ? null : target.widget, button: button,
                    reason: target === null ? "empty" : button !== null && !button.enabled ? "disabled" : "unowned",
                    started: Date.now(), x: point.x, y: point.y, dx: 0, dy: 0,
                    origin: origin, width: button === null ? 0 : button.width, bx: 0, by: 0, dw: 0,
                    layout: Config.effective.bar?.layout
                };
                // A lock can take the button before the passive observer
                // sees a release. A late cancellation must not end a new press.
                record.taken = () => { if (barPressRecord === record) endBarPress(); };
                barPressRecord = record;
                console.info("bar: press plugin=" + plugin);
            }

            // Peak excursions from the press in logical pixels. Keep the
            // last geometry when the button disappears during the press.
            function sampleBarPress(point) {
                const press = barPressRecord;
                if (press === null) return;
                if (point !== null) {
                    press.dx = Math.max(press.dx, Math.abs(point.x - press.x));
                    press.dy = Math.max(press.dy, Math.abs(point.y - press.y));
                }
                const button = press.button;
                if (button === null || !button.visible) return;
                const origin = button.mapToItem(null, 0, 0);
                press.bx = Math.max(press.bx, Math.abs(origin.x - press.origin.x));
                press.by = Math.max(press.by, Math.abs(origin.y - press.origin.y));
                press.dw = button.width - press.width;
            }

            function endBarPress() {
                const press = barPressRecord;
                if (press === null) return;
                sampleBarPress(null);
                barPressRecord = null;
                const down = Math.max(0, Date.now() - press.started);
                const motion = " downMs=" + down + " dx=" + Math.round(press.dx) + " dy=" + Math.round(press.dy);
                const measures = motion
                    + " bx=" + Math.round(press.bx) + " by=" + Math.round(press.by) + " dw=" + Math.round(press.dw);
                const plugin = " plugin=" + press.plugin;
                if (press.reason === "drag") {
                    const changed = JSON.stringify(press.layout) !== JSON.stringify(Config.effective.bar?.layout);
                    console.info("bar: drag" + plugin + " changed=" + changed + measures);
                } else if (press.reason === "empty" || press.reason === "unowned" || press.reason === "disabled") {
                    console.info("bar: " + (press.reason === "empty" ? "empty" : "unowned") + plugin + " reason=" + press.reason + motion);
                } else {
                    // Qt delivers the exclusive release before this passive
                    // one. PointerCursor has already queued recovery for a
                    // held or double click. Only the verdict waits its turn.
                    const report = () => {
                        if (press.button !== null && press.button.releasedBarPress === press)
                            press.button.releasedBarPress = null;
                        if (press.reason === "clicked") console.info("bar: clicked" + plugin + motion);
                        else console.info("bar: missed" + plugin + " reason=" + press.reason + measures);
                    };
                    if (press.reason === "released") Qt.callLater(report);
                    else report();
                }
            }

            // A panel with no anchor, such as the notifications inbox, is a
            // layer beside the bar and in no popup grab, so a click on the
            // bar closes it here, but for its own icon's, which toggles it.
            // It goes at the release: a layer that unmaps with the keyboard
            // makes Hyprland release a held button (v0.57.2 LayerSurface.cpp
            // onUnmap, InputManager.cpp refocusLastWindow).
            function closeLayers(plugin) {
                for (const kind of ["panel", "menu"]) {
                    // A bar can show before the hosts have registered.
                    if (!PluginLogic.hasOwn(Plugins.hosts, kind)) continue;
                    const summoned = Plugins.hosts[kind];
                    for (const id of summoned.openIds.slice()) {
                        const request = summoned.requests[id];
                        if (id !== plugin && PluginLogic.summonSurface(kind, request.anchored, request.presentation) === "layer") summoned.hide(id);
                    }
                }
            }

            // Whether the pointer is past the bar's edge while the bar still
            // gets its motion, as in a grab. A HoverHandler cannot tell this
            // from a pointer that left the surface: it takes no point outside
            // its window (Qt 6.12.1 QQuickPointerHandler::parentContains). A
            // MouseArea does, and a leave clears it. It lies under the bar's
            // items, since hover reaches no sibling below a hovered one
            // (QQuickDeliveryAgentPrivate::deliverHoverEventRecursive).
            readonly property bool pointerPast: around.containsMouse
                && !contentItem.contains(around.mapToItem(contentItem, around.mouseX, around.mouseY))
            onPointerPastChanged: if (pointerPast) PopupGrab.barPassed()
            MouseArea {
                id: around
                // Farther than any output layout spans.
                readonly property int reach: 65536
                anchors.fill: parent
                anchors.margins: -reach
                z: -1
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
            }

            // Qt 6.12.1 QQuickDeliveryAgentPrivate::eventTargetsAppend visits
            // the high-z sibling first. QQuickPointHandler::handleEventPoint
            // takes a passive grab and leaves the press for the controls.
            Item {
                anchors.fill: parent
                z: Number.MAX_VALUE
                // One handler for the log and the popup grab: Qt gives a
                // press to one PointHandler of an item (wantsEventPoint).
                // Any button or touch closes an open panel. A button's click
                // runs before this handler's release, since Qt delivers a
                // release to the exclusive grabber first
                // (deliverUpdatedPoints).
                PointHandler {
                    id: barPress
                    property string plugin: "none"
                    acceptedButtons: Qt.AllButtons
                    onPointChanged: if (active) barWindow.sampleBarPress(point.scenePosition)
                    onActiveChanged: {
                        if (!active) {
                            barWindow.endBarPress();
                            PopupGrab.barReleased(barWindow);
                            barWindow.closeLayers(plugin);
                            return;
                        }
                        if (point.pressedButtons === Qt.LeftButton) {
                            const target = barWindow.targetAt(slot.instance, point.scenePosition, null, false);
                            plugin = target?.widget?.moduleName || "none";
                            barWindow.beginBarPress(plugin, target, point.scenePosition);
                        } else plugin = barWindow.pluginAt(slot.instance, point.scenePosition) || "none";
                        PopupGrab.barPressed(barWindow, point.scenePosition, plugin);
                    }
                }
            }

            PluginSlot {
                id: slot
                listed: surface.active
                kind: "bar"
                pluginId: Registry.activeBarId
                hostKey: host.hostKey
                screen: host.screen
                context: ({ screen: host.screen })
                anchors.fill: parent
                onBuildFailed: key => host.brokenKey = key
            }
        }
    }
}
