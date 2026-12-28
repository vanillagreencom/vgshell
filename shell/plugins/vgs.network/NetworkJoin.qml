import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "NetworkLogic.js" as Logic

// The helper worker owns cancellation and profile cleanup.
// This form hands it a one-use stdin closure through a direct local call.
FocusScope {
    id: root
    objectName: "network-join-form"
    property var shell: null
    property string interfaceName: ""
    property var target: null
    property int securityIndex: 0
    property string owner: String(root)
    property bool pending: false
    property var result: ({ kind: "idle" })
    property string notice: ""
    readonly property bool enterprise: security.currentIndex === 1
    readonly property bool canSubmit: !pending && ssid.text !== "" && password.text !== "" && (!enterprise || (identity.text !== "" && domain.text !== ""))
    readonly property Item initialFocus: target === null ? ssid : identity
    signal dismissed()
    implicitHeight: content.implicitHeight
    Keys.onEscapePressed: event => { root.dismissed(); event.accepted = true; }

    function finish(value, message) {
        if (!pending) return;
        pending = false;
        result = value;
        notice = message;
        if (value.kind === "ok") dismissed();
    }
    function clear() {
        password.text = "";
        Logic.closeJoin(owner);
        pending = false;
    }
    Component.onDestruction: clear()
    Component.onCompleted: Qt.callLater(() => initialFocus.forceActiveFocus(Qt.OtherFocusReason))

    function submit() {
        if (!canSubmit || shell === null) return;
        const secret = password.text;
        password.text = "";
        pending = true;
        result = { kind: "joining" };
        notice = "";
        const reply = Logic.submitJoin({ owner: owner, interface: interfaceName, name: ssid.text,
            hidden: target === null ? "yes" : "no", method: enterprise ? (method.currentIndex === 0 ? "peap" : "ttls") : "psk",
            identity: identity.text, domain: domain.text },
            helper => { helper.write(secret); helper.stdinEnabled = false; }, root.finish);
        if (reply !== "ok") { pending = false; result = { kind: reply === "busy" ? "busy" : "unavailable" }; notice = reply === "busy" ? "A network change is still in progress." : "The network action is unavailable."; }
    }
    Pane {
        id: content
        width: root.width
        container: "panel"
        fitToContent: true
        padding: 0
        cornerRadius: 0
        title: root.target === null ? "Other Network" : "Join " + root.target.name
        titleRole: "bodyStrong"
        titleWrapMode: Text.Wrap
        Label {
            width: parent.width
            role: "hint"
            visible: text !== ""
            text: root.result.kind === "joining" ? "Connecting…" : root.notice
            wrapMode: Text.Wrap
        }
        Field {
            width: parent.width
            label: "Network name"
            TextField { id: ssid; objectName: "network-join-ssid"; text: root.target === null ? "" : root.target.name; enabled: !root.pending && root.target === null; placeholderText: "Network name" }
        }
        Field {
            width: parent.width
            label: "Security"
            Select {
                id: security
                objectName: "network-join-security"
                model: ["WPA/WPA2 Personal", "WPA Enterprise"]
                currentIndex: root.target === null ? root.securityIndex : 1
                enabled: !root.pending && root.target === null
                onActivated: index => {
                    root.securityIndex = index;
                    password.text = "";
                }
            }
        }
        Field {
            width: parent.width
            visible: root.enterprise
            label: "Method"
            Select { id: method; objectName: "network-join-method"; model: ["PEAP / MSCHAPv2", "TTLS / PAP"]; enabled: !root.pending }
        }
        Field {
            width: parent.width
            visible: root.enterprise
            label: "User name"
            TextField { id: identity; objectName: "network-join-identity"; enabled: !root.pending; placeholderText: "Network user name" }
        }
        Field {
            width: parent.width
            visible: root.enterprise
            label: "Server domain"
            hint: "Use the authentication server domain supplied by your network administrator."
            TextField { id: domain; objectName: "network-join-domain"; enabled: !root.pending; placeholderText: "auth.example.com" }
        }
        Field {
            width: parent.width
            label: "Password"
            TextField { id: password; objectName: "network-join-password"; password: true; enabled: !root.pending; placeholderText: "Network password"; onAccepted: root.submit() }
        }
        Row {
            spacing: Theme.control.gap
            Button { text: "Join"; enabled: root.canSubmit; onClicked: root.submit() }
            Button { text: "Cancel"; variant: "secondary"; onClicked: root.dismissed() }
        }
    }
}
