import QtQuick
import qs.Commons

FocusScope {
    id: root
    property var shell: null
    readonly property alias devices: body.devices
    readonly property Item initialFocus: body.initialFocus
    function open(payloadJson) { body.open(); }
    function close() { body.close(); }
    implicitWidth: Theme.size.window.width
    implicitHeight: body.implicitHeight
    focus: true
    MirrorBody { id: body; pane: true; width: root.width; shell: root.shell }
}
