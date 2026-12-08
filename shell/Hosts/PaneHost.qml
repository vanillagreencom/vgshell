import QtQuick
import Quickshell
import qs.Core
import "../Ui/foundation/KeyNavLogic.js" as KeyNavLogic

Scope {
    id: host

    property var mountItem: null
    readonly property string currentId: mountItem === null ? "" : mountItem.pluginId

    Component.onCompleted: Plugins.registerPaneHost(host)

    Component {
        id: mountComponent
        Item {
            id: mounted

            required property string pluginId
            required property string payloadJson
            required property string holderHostKey
            property bool sawInstance: false
            // False once the host lets the mount go, so the slot builds
            // nothing again; finish() deletes it on a later turn
            // (PluginSlot.listed), at once or after release()'s frame.
            property bool held: true
            property bool gone: false
            // The window a released mount waits on, and its frames paired
            // as FrameLatch (qs.Ui, internal) pairs them: frames that start
            // after the release count at afterAnimating, the oldest leaves at
            // afterSynchronizing, and a swap reads the frame last synced. A
            // frame already in flight at the release has no start counted.
            property var releaseWindow: null
            property int startedFrames: 0
            property bool syncedStarted: false

            // The item fills the holder's container and takes the pane's
            // implicit size as its own, so a holder can size a scrolling
            // container to the pane.
            anchors.fill: parent
            implicitWidth: slot.instance === null ? 0 : slot.instance.implicitWidth
            implicitHeight: slot.instance === null ? 0 : slot.instance.implicitHeight
            // Qt's QQuickItemPrivate::data_append moves an Item's visual
            // parent only, so the pane still owns the footer's lifetime:
            // https://github.com/qt/qtdeclarative/blob/6.10/src/quick/items/qquickitem.cpp
            readonly property Item footer: slot.instance === null || slot.instance.footer === undefined ? null : slot.instance.footer

            function focusInitial() {
                const item = slot.instance;
                if (item === null) return;
                const target = item.initialFocus !== undefined && item.initialFocus !== null ? item.initialFocus : item;
                if (typeof target.forceActiveFocus === "function") {
                    KeyNavLogic.focusInitial(target, slot.Window.window);
                }
            }

            function finish() {
                if (gone) return;
                gone = true;
                destroy();
            }

            // A switch hides the outgoing pane now and destroys it after the
            // window's next frame has swapped, so the incoming pane's first
            // frame does not wait on the outgoing pane's teardown (VGS-2867).
            // The footer is drawn in the holder's footer column, not under
            // this item, so it is hidden on its own.
            function release() {
                held = false;
                visible = false;
                if (footer !== null) footer.visible = false;
                const window = mounted.Window.window;
                if (window === null || !window.visible) {
                    finish();
                    return;
                }
                releaseWindow = window;
                window.update();
            }

            Connections {
                target: mounted.releaseWindow
                function onAfterAnimating() { mounted.startedFrames++; }
                function onAfterSynchronizing() {
                    mounted.syncedStarted = mounted.startedFrames > 0;
                    if (mounted.syncedStarted) mounted.startedFrames--;
                }
                function onFrameSwapped() {
                    if (mounted.syncedStarted) mounted.finish();
                    mounted.syncedStarted = false;
                }
                function onVisibleChanged() {
                    if (!mounted.releaseWindow.visible) mounted.finish();
                }
            }

            PluginSlot {
                id: slot
                kind: "pane"
                listed: mounted.held
                pluginId: mounted.pluginId
                hostKey: mounted.holderHostKey
                closeOnUnload: true
                anchors.fill: parent
                focus: true
                onBuilt: instance => {
                    mounted.sawInstance = true;
                    try {
                        instance.open(mounted.payloadJson);
                        mounted.focusInitial();
                    } catch (e) {
                        console.error("panes: " + mounted.pluginId + " open() failed: " + e.message);
                        Qt.callLater(() => host.drop(mounted));
                    }
                }
                onKeyChanged: {
                    if (key === "" && mounted.sawInstance) Qt.callLater(() => host.drop(mounted));
                }
                onBuildFailed: key => Qt.callLater(() => host.drop(mounted))
            }
        }
    }

    function drop(item) {
        if (mountItem !== item) return;
        mountItem = null;
        item.held = false;
        item.finish();
    }

    function clear() {
        if (mountItem === null) return;
        const item = mountItem;
        mountItem = null;
        item.held = false;
        item.finish();
    }

    function releaseCurrent() {
        if (mountItem === null) return;
        const item = mountItem;
        mountItem = null;
        item.release();
    }

    function mount(ctx, id, container, payloadJson) {
        if (container === null || container === undefined || typeof container !== "object") return "refused: pane-container=missing";
        releaseCurrent();
        const item = mountComponent.createObject(container, { pluginId: id, payloadJson: payloadJson, holderHostKey: ctx.hostKey });
        if (item === null) return "refused: pane-container=create-failed";
        mountItem = item;
        return () => {
            if (host.mountItem === item) host.clear();
        };
    }
}
