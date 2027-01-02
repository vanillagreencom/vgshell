import QtQuick
import qs.Commons
import qs.Ui
import "VpnLogic.js" as Logic

// The kill switch (D129), in the flyout and in System Settings: block traffic
// and, while it is on, Local network under
// it, which the service writes as kill-switch=block or block-lan over IPC.
// The off press uses the same attended release as the recovery button.
// Until the `vpn-kill-switch` system step is
// set up, Set up stands in the switch's place and runs the step through
// the `killSwitch` status action. The line under the switch says what the
// root half reads (VpnLogic.killSwitchView), in the danger colour when it
// blocks traffic for a profile it cannot use; beside the blocked-traffic
// notice, it is the refused count, which the switch's info explains.
// Nothing shows before the service publishes `killSwitchState`.
Section {
    id: root

    property var shell: null
    property var profiles: ({})
    readonly property var view: Logic.killSwitchView(shell === null ? null : shell.status.values.killSwitchState, profiles)
    signal replied(string reply, string refusal)
    signal offRequested(Item source)

    objectName: "vpn-kill-switch"
    width: parent.width
    visible: view.shown
    title: "Kill switch"

    function setMode(mode) {
        const reply = shell.ipc.call("kill-switch", mode);
        replied(reply, Logic.killSwitchRefusal(reply, false));
    }

    function setup() {
        const reply = shell.status.act("killSwitch");
        replied(reply, Logic.killSwitchRefusal(reply, true));
    }

    GroupList {
        rowStyle: "settings"
        Field {
            objectName: "vpn-kill-switch-field"
            width: parent.width
            inline: true
            label: "Block on VPN drop"
            info: "If a VPN that you started in VGS drops, your internet stays blocked until the VPN is back or you turn this off in VGS.\nIt stays blocked after a restart, when VGS is closed, and when another program turns the VPN off.\nIt works only with WireGuard.\nFor containers and virtual machines, also turn on Local network."
                + (root.view.setup ? "\n" + root.view.hint + "." : "")
                + (root.view.countInfo === "" ? "" : "\n" + root.view.countInfo)
            hint: !root.view.setup && root.view.tone === "" ? root.view.hint : ""
            error: root.view.tone === "danger" ? root.view.hint : ""

            RowAction {
                objectName: "vpn-kill-switch-setup"
                visible: root.view.setup
                text: "Set up"
                onClicked: root.setup()
            }
            Switch {
                id: toggle
                objectName: "vpn-kill-switch-toggle"
                visible: !root.view.setup
                size: "sm"
                Accessible.name: "Block traffic if the VPN drops"
                checked: root.view.switchOn
                disabledReason: root.view.reason
                onToggled: {
                    const wanted = checked;
                    checked = Qt.binding(() => root.view.switchOn);
                    if (wanted) root.setMode("block");
                    else root.offRequested(toggle);
                }
            }
        }
        Field {
            objectName: "vpn-kill-switch-lan-field"
            width: parent.width
            visible: root.view.lanShown
            inline: true
            label: "Local network"
            info: Logic.KILL_LAN_HINT + "."

            Switch {
                objectName: "vpn-kill-switch-lan"
                size: "sm"
                Accessible.name: "Allow local network"
                checked: root.view.lanOn
                disabledReason: root.view.reason
                onToggled: {
                    const wanted = checked;
                    checked = Qt.binding(() => root.view.lanOn);
                    root.setMode(wanted ? "block-lan" : "block");
                }
            }
        }
    }
}
