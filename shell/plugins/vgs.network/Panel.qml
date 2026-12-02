import QtQuick
import qs.Commons
import qs.Ui

// The Network dropdown under the bar widget: what the computer is
// connected through, the Wi-Fi networks to join where a Wi-Fi device
// exists, every Ethernet device with its state, and a footer whose Network
// settings opens System on this plugin's pane and closes the dropdown.
// A Wi-Fi password prompt draws over the whole Pane, its header and footer
// included (NetworkBody promptPane).
Item {
    id: root
    property var shell: null
    property var payload: ({})
    readonly property Item initialFocus: body.initialFocus
    implicitWidth: Theme.size.panel.lg
    implicitHeight: layout.implicitHeight
    function open(payloadJson) { payload = payloadJson ? JSON.parse(payloadJson) : {}; body.open(); }
    function close() { body.close(); }

    // Open System on the Network pane and close the dropdown; answers the
    // panes holder's reply.
    function openSettings(showHotspot = false) {
        const reply = shell.surfaces.summon("pane", showHotspot ? '{"hotspot":true}' : "{}");
        if (reply !== "ok") {
            console.warn("network panel: pane " + reply);
            body.localProblem = "System Settings is not available. Turn it on in [Plugins](page:vgs.system).";
            return reply;
        }
        shell.surfaces.hide("panel");
        return reply;
    }

    Surface { anchors.fill: parent }
    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight
        title: "Network"
        switchShown: !!body.network.hasWifi
        switchChecked: !!body.network.wifiEnabled
        switchEnabled: !!body.network.writable && body.network.wifiHardwareEnabled !== false
        switchName: "Wi-Fi"
        onSwitchToggled: checked => body.action("radio", null)

        titleContent: Checkbox {
            objectName: "network-hotspot-toggle"
            // The title slot already reserves the Settings gear. Leave
            // the built-in Wi-Fi switch and its label their full width.
            x: parent.width - layout.switchRoom - width - Theme.stack.inline
            anchors.verticalCenter: parent.verticalCenter
            text: "Hotspot"
            visible: layout.switchShown
            enabled: body.canToggleHotspot
            checked: body.hotspotActive
            onClicked: {
                checked = Qt.binding(() => body.hotspotActive);
                if (body.toggleHotspot() === "settings") root.openSettings(true);
            }
        }
        footer: [Button { width: layout.contentWidth; text: "Network settings"; iconName: "settings"; variant: "tertiary"; onClicked: root.openSettings() }]
        NetworkBody { id: body; objectName: "network-body"; width: layout.contentWidth; shell: root.shell; promptPane: layout }
    }
}
