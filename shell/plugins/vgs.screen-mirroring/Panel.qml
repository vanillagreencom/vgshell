import QtQuick
import qs.Commons
import qs.Ui
import qs.Ui as Ui

Item {
    id: root
    property var shell: null
    readonly property alias mirror: body.mirror
    readonly property alias devices: body.devices
    readonly property alias extend: body.extend
    readonly property alias optionsOpen: body.optionsOpen
    readonly property alias fillVisible: body.fillVisible
    readonly property Item initialFocus: body.initialFocus
    function open(payloadJson) { body.open(); }
    function close() { body.close(); }
    function choose(id) { return body.choose(id); }
    function toggleOptions() { body.toggleOptions(); }

    implicitWidth: Theme.size.panel.md
    implicitHeight: layout.implicitHeight
    Surface { anchors.fill: parent }
    Ui.Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight
        title: "Screen mirroring"
        MirrorBody { id: body; width: layout.contentWidth; shell: root.shell }
    }
}
