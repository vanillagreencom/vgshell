import QtQuick
import QtTest

// inputs: shell/Hosts/AppWindow.qml shell/Core/Dispatch.js shell/Core/Lifetime.js
Item {
    id: root
    property var pending: []
    property bool windowDestroyed: false
    property alias content: contentItem
    Item { id: contentItem; implicitHeight: 100 }

    // Keep the queued functions for delivery after the owner is gone, even
    // when Qt itself drops calls to methods of deleted QObjects.
    function queue(callback) {
        if (!pending.includes(callback)) pending.push(callback);
        Qt.callLater(callback);
    }

    TestCase {
        name: "appWindowFit"

        function test_pending_fits_are_inert_after_window_destruction() {
            const url = Qt.resolvedUrl("../../shell/Hosts/AppWindow.qml");
            const request = new XMLHttpRequest();
            request.open("GET", url, false);
            request.send();
            // The unit runner has no native FloatingWindow or plugin loader.
            // Use an Item for geometry and leave the host's fit code intact.
            const parts = request.responseText.split("\n    PluginSlot {");
            compare(parts.length, 2);
            const source = parts[0]
                .replace("FloatingWindow {", `Item {
                    property var screen
                    property bool backingWindowVisible: false
                    signal closed()
                    QtObject { id: slot; property var instance: root.content }
`)
                .replace("required property string pluginId", "property string pluginId")
                .replace("required property string kind", "property string kind")
                .replace("required property var request", "property var request: ({ screen: null })")
                .replace(/    title: .*\n/, "")
                .replace(/    color: .*\n    surfaceFormat.opaque: false\n/, "")
                .replace("Compositor.windowRecord(win)", "null")
                .replace(/Compositor.forgetWindow\(win\)/g, "root.windowDestroyed = true")
                .replace(/Qt.callLater\(/g, "root.queue(");
            const window = Qt.createQmlObject(source + "\n}", root, url);
            verify(window !== null);
            root.pending = [];
            contentItem.implicitHeight += 1;
            window.width += 1;
            window.height += 1;
            compare(root.pending.length, 2, "one content fit and one size acknowledgement");
            window.destroy();
            tryCompare(root, "windowDestroyed", true);
            for (const callback of root.pending) callback();
            root.pending = [];
        }
    }
}
