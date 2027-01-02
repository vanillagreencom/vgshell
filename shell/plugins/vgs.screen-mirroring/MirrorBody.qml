import QtQuick
import qs.Commons
import qs.Ui
import "MirroringLogic.js" as Logic

Column {
    id: root
    property var shell: null
    property bool pane: false
    property var release: null
    property string writeProblem: ""
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var mirror: values.mirror || ({ phase: "idle", problem: "", noCast: "", searching: true })
    readonly property var devices: values.devices || []
    readonly property bool extend: shell !== null && shell.settings.mode === "extend"
    readonly property var castTvs: devices.filter(tv => tv.protocol === "chromecast")
    readonly property bool castMissing: missing.includes("cast-helper")
    readonly property var words: Logic.words(mirror.extending)
    readonly property bool idle: mirror.phase === "idle"
    readonly property bool active: mirror.phase === "mirroring"
    readonly property bool pairing: mirror.phase === "code"
    readonly property bool optionsOpen: options.expanded
    readonly property bool fillVisible: !extend && mirror.canFill === true && castTvs.length > 0
    readonly property string sharingNotice: Logic.sharingNotice(mirror.extending, mirror.survivesLock)
    readonly property string fillNotice: mirror.fill === "airplay" ? "The picture keeps its shape. Only Google Cast TVs can be filled."
        : mirror.fill === "skipped" ? "Fill the TV was unavailable. The picture keeps its original shape." : ""
    readonly property int bestIndex: shell && Logic.bestFor(shell.settings, extend) === "desktop" ? 1 : 0
    readonly property int soundIndex: shell && shell.settings.sound === "local" ? 1 : 0
    readonly property Item initialFocus: pairing ? pin.first : !idle ? stop : tvs.count > 0 && tvs.disabledReason === "" ? tvs : options.focusItem
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property bool discoveryOff: !!values.discovery && values.discovery.action === true
    readonly property bool discoveryBlocked: discoveryOff || values.discovery?.available === false || values.discovery?.action === "tools"
    readonly property string discoveryMessage: discoveryOff ? "The service that finds TVs (Avahi) is off."
        : values.discovery?.hint || "VGS could not check the service that finds TVs (Avahi). Open Settings again to retry the check."
    readonly property var tools: missing.filter(name => name === "python3" || name === "avahi-browse")
    readonly property var receiver: values.receiver || ({ phase: "off", name: "" })
    readonly property bool receiving: receiver.phase === "on" || receiver.phase === "starting"
    readonly property string receiverBlock: release === null ? "unavailable" : Logic.receiverBlock()
    readonly property var receiverTools: missing.filter(name => name === "uxplay" || tools.includes(name))
    readonly property string message: Logic.message(mirror, tools)
    spacing: Theme.stack.group

    function open(panel) {
        options.expanded = false;
        writeProblem = "";
        pin.clear();
        if (release === null) release = Logic.view(panel);
    }
    function close() {
        pin.clear();
        if (release !== null) release();
        release = null;
    }
    Component.onDestruction: if (release !== null) release()
    function choose(id) { return Logic.choose(id, extend ? "extend" : "mirror"); }
    function extendBlock(protocol) {
        return Logic.extendBlock(protocol, castMissing, mirror.pickerOffered === true, mirror.canExtend === true);
    }
    function tvRows(tvs) {
        return tvs.map(tv => ({ key: tv.id, text: tv.name, secondary: tv.model, iconName: "tv", iconState: "off" }));
    }
    function toggleOptions() { options.expanded = !options.expanded; }
    function save(key, value) {
        const reply = shell.configure.set(key, value);
        writeProblem = reply === "ok" ? "" : Reply.line(reply);
    }
    onPairingChanged: {
        pin.clear();
        if (pairing) Qt.callLater(() => { if (root.pairing && pin.first) pin.first.forceActiveFocus(Qt.TabFocusReason); });
        else if (!idle) stop.forceActiveFocus(Qt.OtherFocusReason);
    }
    onIdleChanged: if (!idle && !pairing) stop.forceActiveFocus(Qt.OtherFocusReason)

    Label {
        width: root.width
        visible: root.pane && !root.idle
        role: "hint"
        text: "Next connection"
    }
    Field {
        width: root.width
        inline: true
        visible: root.idle || root.pane
        label: "Mode"
        Select {
            objectName: "mirror-mode"
            Accessible.name: "Mirror or extend"
            model: ["Mirror", "Extend"]
            currentIndex: root.extend ? 1 : 0
            onActivated: index => {
                root.save("mode", index ? "extend" : "mirror");
                currentIndex = Qt.binding(() => root.extend ? 1 : 0);
            }
        }
    }
    Item {
        width: root.width
        implicitHeight: heading.implicitHeight
        Label {
            id: heading
            role: "subheader"
            width: parent.width - (spinner.visible ? spinner.width + Theme.stack.inline : 0)
            elide: Text.ElideRight
            text: root.idle ? Logic.words(root.extend).heading : root.active ? root.words.active
                : root.mirror.phase === "reconnecting" ? "Reconnecting"
                : root.mirror.phase === "stopping" ? "Stopping" : "Connecting"
        }
        Spinner {
            id: spinner
            anchors.right: parent.right
            y: heading.topForLeadingIcon(height)
            description: "Searching for screens"
            Tooltip { text: parent.description }
            visible: root.idle && root.devices.length === 0 && !root.discoveryBlocked && root.tools.length === 0
        }
    }
    Column {
        width: root.width
        visible: root.idle
        spacing: Theme.stack.group
        Callout {
            width: parent.width
            visible: root.message !== ""
            tone: "warning"
            plain: true
            title: root.mirror.problem === "firewall" && root.values.firewall?.available === false ? root.values.firewall.hint : root.message
            text: root.mirror.problem === "unreachable"
                ? "The TV may be off, or this network does not let devices see each other. Turn the TV on, or use an HDMI cable." : ""
            linkText: root.mirror.problem === "doubletake" ? "Install"
                : root.mirror.problem === "firewall" && root.values.firewall && root.values.firewall.action === true ? "Allow AirPlay to a TV" : ""
            onActivated: {
                if (root.mirror.problem === "doubletake") root.shell.requirements.offer(["doubletake"]);
                else root.shell.status.act("firewall");
            }
        }
        Callout {
            width: parent.width
            visible: root.discoveryBlocked || root.tools.length > 0
            tone: "warning"
            text: root.tools.length ? "To share to a TV, install " + Logic.toolNames(root.tools) + "." : root.discoveryMessage
            linkText: root.tools.length ? "Install" : root.discoveryOff ? "Turn on" : ""
            onActivated: {
                if (root.tools.length) root.shell.requirements.offer(root.tools);
                else root.shell.status.act("discovery");
            }
        }
        Callout {
            width: parent.width
            visible: root.mirror.noCast !== ""
            plain: true
            text: root.mirror.noCast + " is here, but it does not allow casting. Allow it in the settings of the TV."
        }
        // DeviceList locks as a whole, so Extend parts the TVs it cannot use.
        Column {
            width: parent.width
            visible: root.devices.length > 0
            DeviceList {
                id: tvs
                width: parent.width
                visible: count > 0
                rows: root.tvRows(root.extend ? root.castTvs : root.devices)
                disabledReason: root.extend ? root.extendBlock("chromecast") : ""
                onActed: key => root.choose(key)
            }
            DeviceList {
                width: parent.width
                visible: count > 0
                rows: root.extend ? root.tvRows(root.devices.filter(tv => tv.protocol === "airplay")) : []
                disabledReason: root.extendBlock("airplay")
            }
        }
        Label {
            width: parent.width
            visible: root.devices.length === 0 && !root.discoveryBlocked && !root.tools.length && root.message === ""
            role: "hint"
            wrapMode: Text.Wrap
            text: root.mirror.searching ? "Looking for TVs on this network"
                : "No TV found. In a hotel, pair this computer with the code on the TV first. If a VPN is on, turn it off. An HDMI cable works without the network."
        }
        Label {
            width: parent.width
            visible: castInstall.visible
            role: "hint"
            text: "Google Cast support is missing."
        }
        Button {
            id: castInstall
            visible: root.castMissing && (root.extend || root.castTvs.length === 0)
            text: "Install Google Cast support"
            variant: "secondary"
            onClicked: root.shell.requirements.offer(["cast-helper"])
        }
    }
    Column {
        width: root.width
        visible: !root.idle
        spacing: Theme.stack.group
        DeviceRow {
            width: parent.width
            iconName: "tv"
            iconState: root.active ? "on" : "off"
            clickable: false
            focusPolicy: Qt.NoFocus
            text: root.mirror.name || ""
            secondary: root.pairing ? "Enter the code on the TV"
                : root.active ? "For " + Math.max(0, Math.floor((Time.now.getTime() - root.mirror.since) / 60000)) + " min"
                : root.mirror.phase === "authorizing" ? "Allow this computer on the TV"
                : root.mirror.phase === "connecting" ? root.words.confirm : ""
        }
        PinEntry { id: pin; visible: root.pairing }
        Label {
            width: parent.width
            visible: root.active || root.pairing
            role: "hint"
            wrapMode: Text.Wrap
            text: root.pairing ? "The code lasts about a minute." : root.sharingNotice
        }
        Label {
            width: parent.width
            visible: text !== ""
            role: "hint"
            wrapMode: Text.Wrap
            text: root.fillNotice
        }
        Label {
            width: parent.width
            visible: root.active && !!root.mirror.warning
            role: "hint"
            wrapMode: Text.Wrap
            text: root.mirror.warning === "soundOnBoth" ? "Sound also plays on this computer." : "Sound is unavailable on the TV. Choose Here under Sound before starting again."
        }
        Button {
            id: stop
            text: root.active ? root.words.stop : "Cancel"
            variant: root.active ? "danger" : "secondary"
            enabled: root.mirror.phase !== "stopping"
            onClicked: root.shell.ipc.call("stop", "")
        }
    }
    Column {
        width: root.width
        visible: root.idle || root.pane
        spacing: Theme.stack.group
        Divider { width: parent.width }
        Disclosure {
            id: options
            objectName: "mirror-options"
            width: parent.width
            text: "Options"
            trailing: Label {
                visible: !options.expanded
                role: "hint"
                anchors.verticalCenter: parent.verticalCenter
                text: (best.currentIndex === 0 ? "Film" : "Work")
                    + (sound.currentIndex === 0 ? ", sound on the TV" : ", sound here")
            }
            Column {
                width: parent.width
                spacing: Theme.stack.group
                Field {
                    width: parent.width
                    inline: true
                    label: "Best for"
                    Select {
                        id: best
                        objectName: "mirror-bestFor"
                        model: ["Film", "Work"]
                        currentIndex: root.bestIndex
                        onActivated: index => {
                            root.save(root.extend ? "extendBestFor" : "bestFor", index ? "desktop" : "film");
                            currentIndex = Qt.binding(() => root.bestIndex);
                        }
                    }
                }
                Field {
                    width: parent.width
                    visible: root.fillVisible
                    inline: true
                    label: "Fill the TV"
                    Switch {
                        objectName: "mirror-fill"
                        size: "sm"
                        Accessible.name: "Fill the TV"
                        checked: root.shell !== null && root.shell.settings.fill === true
                        onToggled: {
                            const wanted = checked;
                            checked = Qt.binding(() => root.shell !== null && root.shell.settings.fill === true);
                            root.save("fill", wanted);
                        }
                    }
                }
                Field {
                    width: parent.width
                    inline: true
                    label: "Sound"
                    Select {
                        id: sound
                        objectName: "mirror-sound"
                        model: ["On the TV", "Here"]
                        currentIndex: root.soundIndex
                        onActivated: index => {
                            root.save("sound", index ? "local" : "tv");
                            currentIndex = Qt.binding(() => root.soundIndex);
                        }
                    }
                }
            }
        }
        // Outside Options, since the choice of Mirror or Extend saves too.
        Callout { width: parent.width; visible: text !== ""; text: root.writeProblem; tone: "warning" }
    }
    Divider { width: parent.width }
    Field {
        id: receiverField
        objectName: "airplay-receiver-field"
        width: parent.width
        inline: true
        label: "AirPlay to this computer"
        readonly property string block: root.receiverBlock
        readonly property string action: block === "tools" ? "Install"
            : block === "discovery" && root.discoveryOff ? "Turn on"
            : block === "firewall" && root.values.receiverFirewall?.action === true ? "Allow AirPlay" : ""
        hint: root.receiver.phase === "on" ? "Shows as " + root.receiver.name + " on your iPhone, iPad or Mac"
            : root.receiver.phase === "starting" ? "Starting AirPlay"
            : root.receiver.phase === "stopping" ? "Stopping AirPlay"
            : block === "tools" ? "To show an iPhone, iPad or Mac here, install " + Logic.toolNames(root.receiverTools) + ". " + action
            : block === "discovery" ? root.discoveryMessage + (action ? " " + action : "")
            : block === "firewall" ? action ? "Your firewall blocks AirPlay to this computer. " + action : root.values.receiverFirewall?.hint || "Check the firewall on this computer"
            : block === "offline" ? root.receiver.phase === "ended" ? "AirPlay stopped. Reconnect to Wi-Fi or Ethernet." : "Connect to Wi-Fi or Ethernet."
            : root.receiver.phase === "ended" ? "AirPlay stopped. VGS could not tell why. Turn it on again." : ""
        hintLink: action
        onHintLinkActivated: {
            if (block === "tools") root.shell.requirements.offer(root.receiverTools);
            else if (block === "discovery") root.shell.status.act("discovery");
            else if (block === "firewall") root.shell.status.act("receiverFirewall");
        }
        control: Switch {
            objectName: "airplay-receiver"
            size: "sm"
            Accessible.name: receiverField.label
            enabled: root.receiver.phase !== "stopping" && (root.receiving || root.receiverBlock === "")
            checked: root.receiving
            onToggled: {
                const wanted = checked;
                checked = Qt.binding(() => root.receiving);
                Logic.setReceiver(wanted);
            }
        }
    }
}
