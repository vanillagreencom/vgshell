import QtQuick
import qs.Commons
import qs.Ui
import "MirroringLogic.js" as Logic

Column {
    id: root
    property var shell: null
    property var release: null
    property string writeProblem: ""
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var mirror: values.mirror || ({ phase: "idle", problem: "", noCast: "", searching: true })
    readonly property var devices: values.devices || []
    readonly property bool idle: mirror.phase === "idle"
    readonly property bool active: mirror.phase === "mirroring"
    readonly property bool pairing: mirror.phase === "code"
    readonly property bool optionsOpen: options.expanded
    readonly property bool fillVisible: mirror.canFill === true && devices.some(tv => tv.protocol === "chromecast")
    readonly property int fillIndex: shell && shell.settings.fill ? 1 : 0
    readonly property string sharingNotice: Logic.sharingNotice(mirror.survivesLock)
    readonly property string fillNotice: mirror.fill === "airplay" ? "Fill works with Google Cast TVs only"
        : mirror.fill === "skipped" ? "Fill the TV was unavailable. The picture keeps its original shape." : ""
    readonly property int bestIndex: shell && shell.settings.bestFor === "desktop" ? 1 : 0
    readonly property int soundIndex: shell && shell.settings.sound === "local" ? 1 : 0
    readonly property Item initialFocus: pairing ? pin.first : !idle ? stop : devices.length ? tvs : options.focusItem
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property bool discoveryOff: !!values.discovery && values.discovery.action === true
    readonly property var tools: missing.filter(name => name === "python3" || name === "avahi-browse")
    readonly property string message: Logic.message(mirror)
    spacing: Theme.stack.group

    function open() {
        options.expanded = false;
        writeProblem = "";
        pin.clear();
        if (release === null) release = Logic.view();
    }
    function close() {
        pin.clear();
        if (release !== null) release();
        release = null;
    }
    Component.onDestruction: if (release !== null) release()
    function choose(id) { return Logic.choose(id); }
    function toggleOptions() { options.expanded = !options.expanded; }
    function save(key, value) {
        const reply = shell.configure.set(key, value);
        writeProblem = reply === "ok" ? "" : "VGS could not save this choice.";
    }
    onPairingChanged: {
        pin.clear();
        if (pairing) Qt.callLater(() => { if (root.pairing && pin.first) pin.first.forceActiveFocus(Qt.TabFocusReason); });
        else if (!idle) stop.forceActiveFocus(Qt.OtherFocusReason);
    }
    onIdleChanged: if (!idle && !pairing) stop.forceActiveFocus(Qt.OtherFocusReason)

    Item {
        width: root.width
        implicitHeight: heading.implicitHeight
        Label {
            id: heading
            role: "subheader"
            width: parent.width - (spinner.visible ? spinner.width + Theme.stack.inline : 0)
            elide: Text.ElideRight
            text: root.idle ? "Mirror this screen to" : root.active ? "Mirroring"
                : root.mirror.phase === "reconnecting" ? "Reconnecting"
                : root.mirror.phase === "stopping" ? "Stopping" : "Connecting"
        }
        Spinner {
            id: spinner
            anchors.right: parent.right
            y: heading.topForLeadingIcon(height)
            visible: root.idle && !root.discoveryOff && root.tools.length === 0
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
            title: root.message
            text: root.mirror.problem === "unreachable"
                ? "It may be off, or this network keeps devices apart. Turn the TV on, or use an HDMI cable." : ""
            linkText: root.mirror.problem === "doubletake" ? "Install"
                : root.mirror.problem === "firewall" && root.values.firewall && root.values.firewall.action === true ? "Allow AirPlay" : ""
            onActivated: {
                if (root.mirror.problem === "doubletake") root.shell.requirements.offer(["doubletake"]);
                else root.shell.status.act("firewall");
            }
        }
        Callout {
            width: parent.width
            visible: root.discoveryOff || root.tools.length > 0
            tone: "warning"
            text: root.tools.length ? "Mirroring to a TV needs one more program." : "The service that finds devices is off."
            linkText: root.tools.length ? "Install" : "Turn on"
            onActivated: {
                if (root.tools.length) root.shell.requirements.offer(root.tools);
                else root.shell.status.act("discovery");
            }
        }
        Callout {
            width: parent.width
            visible: root.mirror.noCast !== ""
            plain: true
            text: root.mirror.noCast + " is here, but casting is off in its settings."
        }
        DeviceList {
            id: tvs
            width: parent.width
            visible: count > 0
            rows: root.devices.map(tv => ({ key: tv.id, text: tv.name, secondary: tv.model, iconName: "tv", iconState: "off" }))
            onActed: key => root.choose(key)
        }
        Label {
            width: parent.width
            visible: root.devices.length === 0 && !root.discoveryOff && !root.tools.length && root.message === ""
            role: "hint"
            wrapMode: Text.Wrap
            text: root.mirror.searching ? "Looking for TVs on this network"
                : "No TV found. In a hotel, pair this computer with the code on the TV first. If a VPN is on, turn it off. An HDMI cable works without the network."
        }
        Button {
            visible: root.missing.includes("cast-helper") && !root.devices.some(tv => tv.protocol === "chromecast")
            text: "Install Google Cast support"
            variant: "secondary"
            onClicked: root.shell.requirements.offer(["cast-helper"])
        }
        Divider { width: parent.width }
        Disclosure {
            id: options
            width: parent.width
            text: "Options"
            trailing: Label {
                visible: !options.expanded
                role: "hint"
                anchors.verticalCenter: parent.verticalCenter
                text: (best.currentIndex === 0 ? "Film" : "Desktop")
                    + (sound.currentIndex === 0 ? ", sound on the TV" : ", sound here")
            }
            Column {
                width: parent.width
                spacing: Theme.stack.group
                // A side label leaves less room than the two segments need.
                Field {
                    width: parent.width
                    inline: false
                    label: "Best for"
                    SegmentedControl {
                        id: best
                        objectName: "mirror-bestFor"
                        model: ["Film", "Desktop"]
                        currentIndex: root.bestIndex
                        onActivated: index => {
                            root.save("bestFor", index ? "desktop" : "film");
                            currentIndex = Qt.binding(() => root.bestIndex);
                        }
                    }
                }
                Field {
                    width: parent.width
                    visible: root.fillVisible
                    inline: false
                    label: "Fill the TV"
                    SegmentedControl {
                        objectName: "mirror-fill"
                        model: ["Off", "On"]
                        currentIndex: root.fillIndex
                        onActivated: index => {
                            root.save("fill", index === 1);
                            currentIndex = Qt.binding(() => root.fillIndex);
                        }
                    }
                }
                Field {
                    width: parent.width
                    inline: false
                    label: "Sound"
                    SegmentedControl {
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
                Callout { width: parent.width; visible: text !== ""; text: root.writeProblem; tone: "warning" }
            }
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
                : root.mirror.phase === "connecting" ? "Choose what to share" : ""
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
            text: root.mirror.warning === "soundOnBoth" ? "Sound also plays on this computer." : "Sound is unavailable on the TV."
        }
        Button {
            id: stop
            text: root.active ? "Stop mirroring" : "Cancel"
            variant: root.active ? "danger" : "secondary"
            enabled: root.mirror.phase !== "stopping"
            onClicked: root.shell.ipc.call("stop", "")
        }
    }
}
