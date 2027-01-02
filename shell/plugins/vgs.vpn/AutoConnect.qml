import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "VpnLogic.js" as Logic

// Connect automatically, in System Settings: the profile to connect on a
// network not on the trusted list, from the service's `vpnChoices`, and
// Trusted networks: while a wired network is active, one row with a
// switch for it, then one row with a switch per saved Wi-Fi profile of the
// service's last list read (`networks`), the active ones first. A Wi-Fi
// profile is trusted by its uuid, a wired network by its router
// (VpnLogic.wiredIdentity): its switch asks the service to read the
// router and save it (trust-wired), and reads on while the service's
// `wired` value, the active wired network's entry, is saved; the row's
// line says why when the service could not trust it. Both sections write
// the plugin's own settings, `autoConnect` and `trustedNetworks`. The
// service supplies the profile's error and the labels for saved wired links.
Column {
    id: root

    property var shell: null
    signal replied(string reply, string refusal)

    readonly property var schema: shell === null ? ({}) : shell.manifest.schema
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var choices: Array.isArray(values.vpnChoices) ? values.vpnChoices : []
    readonly property string chosen: shell === null || typeof shell.settings.autoConnect !== "string" ? "" : shell.settings.autoConnect.toLowerCase()
    // Off is the first choice and stands for the empty setting.
    readonly property int chosenIndex: chosen === "" ? 0 : choices.findIndex((choice, index) => index > 0 && choice.value === chosen)
    readonly property var networks: values.networks !== undefined && values.networks !== null ? values.networks : Logic.emptyNetworks("reading")
    readonly property var trusted: Logic.trustedRead(shell === null ? [] : shell.settings.trustedNetworks)
    readonly property var wired: values.wired !== undefined && values.wired !== null ? values.wired : ({ value: "", problem: "" })
    property var failedSave: null
    readonly property bool wiredFileError: wired.fileError === true
    onWiredFileErrorChanged: {
        if (wiredFileError) failedSave = { key: "wired", message: wired.problem, action: Reply.settingsFile.action };
        else if (failedSave?.key === "wired") failedSave = null;
    }

    // Saved entries can outlive the connection that supplied them.
    readonly property var saved: shell === null ? [] : shell.settings.trustedNetworks
    readonly property var otherTrusted: saved.filter(item => (item.network === "" || item.network !== wired.value)
        && !networks.rows.some(row => row.uuid === item.network.toLowerCase()))
    readonly property var offers: values.networkChoices || []
    property var question: null

    function answer(accepted) {
        const asked = question;
        question = null;
        if (asked !== null) asked.answer(accepted);
    }

    width: parent === null ? implicitWidth : parent.width
    spacing: Theme.stack.group

    function save(key, value) {
        const reply = shell.configure.set(key, value);
        failedSave = Reply.saveRefusal(key, reply);
        replied(reply, Reply.line(reply));
    }

    function saveProblem(key) {
        if (failedSave?.key !== key) return "";
        return failedSave.message + (failedSave.action === "" ? "" : " " + Reply.settingsFileReference().reference);
    }

    function openSettingsFile(page) {
        const save = failedSave;
        if (save === null || save.action === "" || page !== Reply.settingsFileReference().page) return;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }

    ModalDialog {
        shown: root.question !== null
        title: root.question === null ? "" : root.question.title
        message: root.question === null ? "" : root.question.message
        actions: root.question === null ? [] : root.question.actions
        onAccepted: root.answer(true)
        onRejected: root.answer(false)
    }

    Section {
        objectName: "vpn-auto-connect-section"
        width: root.width
        title: root.schema.autoConnect === undefined ? "" : root.schema.autoConnect.group

        GroupList {
            rowStyle: "settings"
            Field {
                width: parent.width
                inline: true
                label: root.schema.autoConnect === undefined ? "" : root.schema.autoConnect.label
                info: root.schema.autoConnect === undefined ? "" : root.schema.autoConnect.info
                error: [root.values.autoConnectProblem, root.saveProblem("autoConnect")].filter(text => typeof text === "string" && text !== "").join("\n")
                onHintPageActivated: (page, tab) => root.openSettingsFile(page)

                Select {
                    objectName: "vpn-auto-connect"
                    Accessible.name: "Connect automatically: " + currentText
                    model: root.choices
                    textRole: "label"
                    currentIndex: root.chosenIndex
                    // A saved VPN no longer listed; the error line says so.
                    placeholderText: "VPN unavailable"
                    onActivated: index => root.save("autoConnect", index === 0 ? "" : root.choices[index].value)
                }
            }
        }
    }

    Section {
        objectName: "vpn-trusted-networks"
        width: root.width
        visible: root.networks.state !== "available" || root.networks.rows.length > 0
            || root.networks.activeWired.length > 0 || root.otherTrusted.length > 0
        title: root.schema.trustedNetworks === undefined ? "" : root.schema.trustedNetworks.label
        info: root.schema.trustedNetworks === undefined ? "" : root.schema.trustedNetworks.info

        Label {
            objectName: "vpn-trusted-empty"
            width: root.width
            visible: text !== ""
            role: "hint"
            text: root.networks.state === "unreadable" ? "VGS could not read your saved networks. Close this window and open it again to retry."
                : ""
            wrapMode: Text.Wrap
        }
        LinkText {
            objectName: "vpn-trusted-save"
            width: root.width
            visible: text !== ""
            role: "hint"
            color: Theme.color.danger
            text: root.saveProblem("trustedNetworks")
            wrapMode: Text.Wrap
            onPageActivated: (page, tab) => root.openSettingsFile(page)
        }
        EntryList {
            width: root.width
            visible: rows.length > 0
            rows: root.otherTrusted.map(item => {
                const label = root.offers.find(choice => choice.value === item.network)?.label
                    ?? (item.network === "" ? "No network" : "Saved network unavailable");
                return {
                    key: item.name, text: label,
                    remove: { key: "remove", text: "Remove", name: "Remove " + label, confirm: item.network !== "" }
                };
            })
            onAsked: question => root.question = question
            onActed: key => root.save("trustedNetworks", root.saved.filter(item => item.name !== key))
        }
        ContentRow {
            objectName: "vpn-trusted-row-wired"
            width: root.width
            visible: root.networks.activeWired.length > 0
            iconName: "ethernet-port"
            text: root.networks.wiredName
            secondary: root.wired.problem !== "" && root.failedSave?.key !== "wired" ? root.wired.problem : "Wired · Connected"
            secondaryTone: root.wired.problem !== "" && root.failedSave?.key !== "wired" ? "danger" : ""
            // A problem line wraps rather than elides: the two-cables line is
            // longer than a narrow row.
            secondaryWraps: root.wired.problem !== "" && root.failedSave?.key !== "wired"
            trailing: [
                Switch {
                    objectName: "vpn-trusted-wired"
                    anchors.verticalCenter: parent.verticalCenter
                    size: "sm"
                    Accessible.name: "Trust " + root.networks.wiredName + ": the VPN does not connect by itself there"
                    checked: root.wired.value !== "" && root.trusted.wired.indexOf(root.wired.value) !== -1
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.wired.value !== "" && root.trusted.wired.indexOf(root.wired.value) !== -1);
                        if (wanted) {
                            root.failedSave = null;
                            const reply = root.shell.ipc.call("trust-wired", "");
                            root.replied(reply, reply === "refused: wired=inactive" ? "No wired network is active. Connect a cable and try again."
                                : "VGS could not read this network. It could not tell why. Try again.");
                        } else root.save("trustedNetworks", Logic.trustedChange(root.shell.settings.trustedNetworks, root.wired.value, false));
                    }
                }
            ]
        }
        LinkText {
            objectName: "vpn-wired-save"
            width: root.width
            visible: text !== ""
            role: "hint"
            color: Theme.color.danger
            text: root.saveProblem("wired")
            wrapMode: Text.Wrap
            onPageActivated: (page, tab) => root.openSettingsFile(page)
        }
        Repeater {
            // Keyed rows keep a switch's focus while the list is read again:
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/ScriptModel
            model: ScriptModel { values: root.networks.rows; objectProp: "uuid" }
            // A row leaving the model loses its parent before it is
            // destroyed, so it reads the section's width, not its parent's.
            ContentRow {
                id: networkRow
                required property var modelData
                objectName: "vpn-trusted-row:" + modelData.uuid
                width: root.width
                iconName: "wifi"
                text: modelData.name
                secondary: modelData.active ? modelData.type + " · Connected" : modelData.type
                trailing: [
                    Switch {
                        objectName: "vpn-trusted:" + networkRow.modelData.uuid
                        anchors.verticalCenter: parent.verticalCenter
                        size: "sm"
                        Accessible.name: "Trust " + networkRow.modelData.name + ": the VPN does not connect by itself there"
                        checked: root.trusted.wifi.indexOf(networkRow.modelData.uuid) !== -1
                        onToggled: {
                            const wanted = checked;
                            const uuid = networkRow.modelData.uuid;
                            checked = Qt.binding(() => root.trusted.wifi.indexOf(networkRow.modelData.uuid) !== -1);
                            root.save("trustedNetworks", Logic.trustedChange(root.shell.settings.trustedNetworks, uuid, wanted));
                        }
                    }
                ]
            }
        }
    }
}
