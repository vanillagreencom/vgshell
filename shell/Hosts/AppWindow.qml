import QtQuick
import Quickshell
import qs.Core
import qs.Commons
import qs.Ui
import "../Core/Dispatch.js" as Dispatch
import "../Core/Lifetime.js" as Lifetime

// Keep the shell app-id and plugin title available to window rules.
// Hyprland owns the frame and placement; the host draws no decoration.
// Unaccepted keys climb to the focused slot, which gives plugins without
// a key handler Escape.
FloatingWindow {
    id: win

    required property string pluginId
    required property string kind
    required property var request
    signal built(var instance)
    signal dismissed()

    // Quickshell 0.3.1 ProxyFloatingWindow::trySetHeight applies implicit
    // size only while hidden. Once shown, it takes native configure sizes.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
    readonly property bool followsContentHeight: slot.instance === null || slot.instance.followContentHeight !== false
    readonly property int contentHeight: slot.instance
        ? Math.max(1, Math.min(Math.ceil(followsContentHeight ? Math.max(slot.instance.implicitHeight, paneHeight(slot.instance)) : slot.instance.implicitHeight), OverlayState.windowRoom(screen).height))
        : 1
    readonly property var mappedWindow: Compositor.windowRecord(win)
    readonly property var mappedState: mappedWindow === null ? null : mappedWindow.state
    property int mapHeight
    property var fit: ({ phase: "initial" })

    title: Registry.has(pluginId) ? Registry.manifests[pluginId].name : pluginId
    // Set only the initial output. A later payload replaces request, but
    // screen now reports the compositor's current output. Reassigning the
    // original output remaps the native window and emits closed during
    // the hide (Quickshell 0.3.1 ProxyWindowBase::setScreen/onVisibleChanged).
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
    // https://quickshell.org/docs/v0.3.1/guide/qml-language/
    Component.onCompleted: screen = request.screen
    visible: false
    implicitWidth: slot.instance ? Math.max(1, slot.instance.implicitWidth) : 1
    implicitHeight: contentHeight
    // callLater coalesces positioner changes and a configure's width and
    // height signals. A size echo only releases an already pending fit.
    readonly property var fitLifetime: Lifetime.create()
    readonly property var deferredFitContent: guardedFit(fitContent)
    readonly property var deferredFitApplied: guardedFit(fitApplied)
    onContentHeightChanged: Qt.callLater(deferredFitContent)
    onMappedStateChanged: Qt.callLater(deferredFitContent)
    onWidthChanged: Qt.callLater(deferredFitApplied)
    onHeightChanged: Qt.callLater(deferredFitApplied)
    // The glass fill while window glass is on (ThemeLogic `hyprland.glass`),
    // so the window takes glass exactly when other windows do, in the
    // theme's hue under the theme's own text (Glass.js `themed`). The surface
    // is requested non-opaque, since the colour may turn translucent after
    // the window is created, and an opaque surface format cannot change
    // later (Quickshell 0.3.1 QsWindow `color` and `surfaceFormat`,
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/).
    color: Theme.appearanceState.hyprland.glass ? Theme.themeGlass.glass.themed : Theme.surface.level.raised.background
    surfaceFormat.opaque: false
    onClosed: dismissed()
    // QsWindow's backingWindowVisible means the native window is shown.
    // Request activation then; Compositor waits for its mapped client.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
    onBackingWindowVisibleChanged: {
        if (backingWindowVisible) {
            focusInitial();
            Qt.callLater(deferredFitContent);
        } else Compositor.forgetWindow(win);
    }
    Component.onDestruction: {
        fitLifetime.drain();
        Compositor.forgetWindow(win);
    }

    Connections {
        target: OverlayState
        function onGrabsChanged() {
            if (OverlayState.grabs === 0) Qt.callLater(win.deferredFitContent);
        }
    }

    // Keep one callback per fit step. SummonHost can unload the window
    // before the next turn, so check its lifetime before reading any state.
    function guardedFit(update) {
        const lifetime = fitLifetime;
        return () => { if (lifetime.active) update(); };
    }

    function fitContent() {
        const mapped = mappedState;
        const last = fit;
        if (OverlayState.grabs > 0 || !followsContentHeight || !backingWindowVisible || mapped === null || mapped.phase !== "bound"
            || (last.phase !== "initial" && (last.phase !== "ready" || last.content === contentHeight))) return;
        const reading = { phase: "reading" };
        fit = reading;
        Compositor.readWindows(state => {
            if (win === null || !win.backingWindowVisible || win.mappedState !== mapped || win.fit !== reading) return;
            // A grab can start during the asynchronous read. Preserve the
            // previous decision so release rereads the box and latest content.
            if (OverlayState.grabs > 0) { fit = last; return; }
            const box = Dispatch.floatingFitBox(state, Quickshell.processId, mapped.address, last.phase === "ready" ? last.size : null);
            if (box === null) {
                const reason = !state.ok ? "window-read"
                    : last.phase === "ready" && Dispatch.floatingFitBox(state, Quickshell.processId, mapped.address, null) !== null
                        ? "compositor-size-changed" : "ineligible-client";
                fit = { phase: "stopped", reason: reason };
                return;
            }
            const content = contentHeight;
            const wanted = Dispatch.floatingFitHeight(box, content, Array.from(Quickshell.screens),
                output => OverlayState.room(output), output => OverlayState.windowRoom(output));
            if (wanted === null) { fit = { phase: "stopped", reason: "output-unavailable" }; return; }
            const previousContent = last.phase === "ready" ? last.content : mapHeight;
            if (content === previousContent || wanted < 1 || wanted === box.size[1]) {
                fit = { phase: "ready", content: content, size: box.size, confirmed: width === box.size[0] && height === box.size[1] };
                return;
            }
            const placing = { phase: "placing" };
            fit = placing;
            if (placeFitWindow(mapped, box, wanted, content, placing) !== "ok")
                fit = { phase: "stopped", reason: "placement-not-queued" };
        });
    }

    function placeFitWindow(mapped, box, wanted, content, placing) {
        // Resize around the centre, then restore the top-left. Hyprland
        // 0.57.2 rounds the intermediate box (DefaultFloatingAlgorithm
        // resizeTarget and ITarget::setPositionGlobal), so the batch's
        // readback supplies the size to expect from Qt, not the request.
        return Compositor.placeWindow(mapped.address, box.at[0], box.at[1], box.size[0], wanted, state => {
            if (win === null || !win.backingWindowVisible || win.mappedState !== mapped || win.fit !== placing) return;
            const applied = Dispatch.floatingFitBox(state, Quickshell.processId, mapped.address, null);
            if (applied === null) { fit = { phase: "stopped", reason: "placement-readback" }; return; }
            fit = { phase: "configuring", content: content, size: applied.size };
            fitApplied();
        });
    }

    function fitApplied() {
        const last = fit;
        if (last.phase !== "ready" && last.phase !== "configuring") return;
        const matches = width === last.size[0] && height === last.size[1];
        if (last.phase === "ready" && last.confirmed) {
            if (!matches) fit = { phase: "stopped", reason: "native-size-changed" };
            return;
        }
        // Initial mapping and our own dispatch can announce the goal in
        // j/clients before Qt receives that size. Ignore those old sizes.
        if (matches) {
            fit = { phase: "ready", content: last.content, size: last.size, confirmed: true };
            fitContent();
        }
    }

    function focusInitial() {
        slot.focusInitial();
        // A menu's trigger also restores its opener's native focus in this
        // turn. Register this target after that restoration; Compositor
        // then waits for any animated opener's actual native-grab release.
        Qt.callLater(() => {
            if (win === null || !backingWindowVisible) return;
            // The current screen follows a user's move; the original
            // summon request still names the screen where it first opened.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
            Plugins.yieldToWindow(win.screen);
            Compositor.activateWindow(win);
        });
    }

    // Implicit sizes flow from children to their host; actual sizes flow
    // back down. Stop at each outer window Pane so its nested content is
    // counted once, including its title space and pinned footer.
    // https://quickshell.org/docs/v0.3.1/guide/size-position/
    function paneHeight(item) {
        if (item instanceof Pane) return item.container === "window" && item.hasTitle ? item.cappedHeight : 0;
        let height = 0;
        for (const child of item.children) {
            if (!child.visible) continue;
            const wanted = paneHeight(child);
            if (wanted > 0) height = Math.max(height, child.y + wanted);
        }
        return height;
    }

    PluginSlot {
        id: slot
        // SummonHost hands a dropped entry's surface no request again.
        listed: win.request !== undefined
        kind: win.kind
        pluginId: win.pluginId
        hostKey: win.kind
        screen: win.screen
        closeOnUnload: true
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.dismissed()
        onBuilt: instance => {
            win.built(instance);
            // The first size request must include positioner/model layout.
            // callLater runs after the bindings in this turn settle.
            // https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method
            Qt.callLater(() => {
                if (win === null || slot === null || slot.instance !== instance) return;
                win.mapHeight = win.contentHeight;
                Compositor.showWindow(win);
                slot.focusInitial();
            });
        }
        onBuildFailed: key => win.dismissed()
    }
}
