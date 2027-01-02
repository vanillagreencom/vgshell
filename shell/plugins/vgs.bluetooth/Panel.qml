import QtQuick
import qs.Commons
import qs.Ui

// The Bluetooth flyout: the service step while Bluetooth cannot run,
// otherwise the shared title-row power switch, your devices
// and the devices nearby (DeviceSections.qml). A click on one of your
// devices connects or disconnects it; a click on a nearby device opens the
// System window's Bluetooth section, which pairs it, since pairing asks
// through a dialog there. A discovery lease looks for nearby devices while
// the flyout is open and Bluetooth is on, and the flyout's teardown ends
// it. It takes no payload, and opens with the keyboard on the power
// switch in the shared header.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation, and
    // again when the plugin's settings change.
    property var shell: null
    property bool opened: false
    property Item initialFocus: setup.blocked ? setup.firstAction : powerSwitch.control

    function open(payloadJson) { opened = true; power.problem = ""; setup.refusal = ""; }
    function close() { opened = false; }

    // Open the Bluetooth section on ADDRESS, which pairs it there.
    function pairInPane(address) {
        const reply = shell.surfaces.summon("pane", JSON.stringify({ pair: address }));
        if (reply !== "ok") {
            power.problem = "Open System Settings to pair this device.";
            console.warn("bluetooth panel: pane " + reply);
            return reply;
        }
        shell.surfaces.hide("panel");
        return reply;
    }

    function openSettings() {
        const reply = shell.surfaces.summon("pane", "{}");
        if (reply !== "ok") console.warn("bluetooth panel: pane " + reply);
        else shell.surfaces.hide("panel");
        return reply;
    }

    implicitWidth: Theme.size.panel.md
    implicitHeight: layout.implicitHeight

    DiscoveryLease {
        id: discovery
        shell: root.shell
        active: root.opened && power.powerOn
    }

    Power {
        id: power
        shell: root.shell
    }

    Surface {
        anchors.fill: parent
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight
        title: "Bluetooth"
        switches: [
            PaneSwitch {
                id: powerSwitch
                objectName: "bluetooth-power-switch"
                name: "Bluetooth"
                shown: !setup.blocked
                checked: power.powerOn
                enabled: power.power !== null && power.power.canToggle
                onToggled: checked => power.setPower(checked)
            }
        ]

        ServiceStep {
            id: setup
            shell: root.shell
            width: layout.contentWidth
        }

        Callout {
            objectName: "bluetooth-power-problem"
            width: layout.contentWidth
            visible: !setup.blocked && text !== ""
            tone: "danger"
            text: power.line.error
        }

        Label {
            width: layout.contentWidth
            visible: !setup.blocked && text !== ""
            role: "hint"
            text: power.line.hint
            wrapMode: Text.Wrap
        }

        DeviceSections {
            visible: !setup.blocked
            discoveryProblem: discovery.problem
            shell: root.shell
            width: layout.contentWidth
            opened: root.opened
            powerOn: power.powerOn
            onPairRequested: address => root.pairInPane(address)
        }

        footer: [
            Button {
                width: layout.contentWidth
                variant: "tertiary"
                text: "Bluetooth Settings"
                iconName: "settings"
                onClicked: root.openSettings()
            }
        ]
    }
}
