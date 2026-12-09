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
            body.localProblem = "System Settings is not available.\n[Turn on in Plugins](page:vgs.system)";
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
        switches: [
            PaneSwitch {
                objectName: "network-hotspot-toggle"
                name: "Hotspot"
                shown: !!body.network.hasWifi
                checked: body.hotspotActive
                enabled: body.canToggleHotspot
                onToggled: if (body.toggleHotspot() === "settings") root.openSettings(true)
            },
            PaneSwitch {
                objectName: "network-wifi-switch"
                name: "Wi-Fi"
                shown: !!body.network.hasWifi
                checked: !!body.network.wifiEnabled
                enabled: !!body.network.writable && body.network.wifiHardwareEnabled !== false
                onToggled: body.action("radio", null)
            }
        ]
        footer: [Button { width: layout.contentWidth; text: "Network settings"; iconName: "settings"; variant: "tertiary"; onClicked: root.openSettings() }]
        NetworkBody { id: body; objectName: "network-body"; width: layout.contentWidth; shell: root.shell; promptPane: layout }
    }
}
