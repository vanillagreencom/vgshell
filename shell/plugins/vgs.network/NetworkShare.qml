import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui
import "NetworkLogic.js" as Logic

// Built only for an explicit Share. Destroying this view releases the matrix,
// its collector and the helper which owns the NetworkManager secret pipe.
FocusScope {
    id: root
    objectName: "network-share-view"
    property var target: null
    property var shareState: ({ kind: "loading", data: "" })
    signal dismissed()
    readonly property Item initialFocus: closeButton
    readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("bin/share-qr")).replace(/^file:\/\//, ""))
    implicitHeight: content.implicitHeight
    Keys.onEscapePressed: event => { root.dismissed(); event.accepted = true; }

    function clear() {
        shareState = { kind: "closed", data: "" };
        helper.running = false;
    }
    Component.onDestruction: clear()
    Component.onCompleted: {
        helper.command = ["python3", helperPath, target.interface, target.name, target.security];
        helper.running = true;
        Qt.callLater(() => closeButton.forceActiveFocus(Qt.OtherFocusReason));
    }
    Process {
        id: helper
        stdout: StdioCollector { id: output; waitForEnd: true }
        stderr: StdioCollector { id: errors; waitForEnd: true }
        onExited: (code, status) => {
            if (root.shareState.kind !== "loading") return;
            if (status === 0 && code === 0 && errors.text === "" && matrix.accepted(output.text).length > 0)
                root.shareState = { kind: "ready", data: output.text };
            else
                root.shareState = { kind: "failed", data: "", message: Logic.shareFailure(status === 0 && output.text === "" ? code : -1, errors.text) };
        }
        // Quickshell 0.3.1 ends both streams before exited, then emits
        // runningChanged. A failed start emits runningChanged alone.
        // https://github.com/quickshell-mirror/quickshell/blob/v0.3.1/src/io/process.cpp#L254-L274
        onRunningChanged: if (!running && root.shareState.kind === "loading")
            root.shareState = { kind: "failed", data: "", message: Logic.shareFailure(-1, "") }
    }
    Pane {
        id: content
        width: root.width
        container: "panel"
        fitToContent: true
        padding: 0
        cornerRadius: 0
        title: root.target === null ? "Share Wi-Fi" : root.target.name
        titleRole: "bodyStrong"
        titleWrapMode: Text.Wrap
        Label {
            objectName: "network-share-message"
            width: parent.width
            role: "hint"
            text: root.shareState.kind === "loading" ? "Creating QR code…"
                : root.shareState.kind === "failed" ? root.shareState.message : "Scan to join this network."
            wrapMode: Text.Wrap
        }
        QrMatrix {
            id: matrix
            objectName: "network-share-matrix"
            width: Math.min(parent.width, implicitWidth)
            height: width
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.shareState.kind === "ready"
            matrixData: root.shareState.data
        }
        Button { id: closeButton; text: "Close QR code"; variant: "secondary"; onClicked: root.dismissed() }
    }
}
