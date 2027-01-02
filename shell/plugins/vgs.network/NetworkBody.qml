import QtQuick
import Quickshell
import Quickshell.Networking
import qs.Commons
import qs.Ui
import "NetworkLogic.js" as Logic

// Shared body for the dropdown and System pane. Masked fields deliver their
// secrets to NetworkManager; IPC receives public identity alone.
// A device's Details draws its rows once they are read: while the service
// reads, the row shows a Spinner and its content takes no height, so the
// rows under it move once. A Wi-Fi network's Details draws under that
// network's row at once, with the facts of the row, and its addresses join
// them once they are read.
// The Wi-Fi password prompt is a Dialog over a Scrim in the body's own
// window, drawn over `promptPane` when the host names one: the dropdown
// names its own Pane, so the Scrim also covers the title row's switch and
// gear and the footer, which lie outside the body, and none of them
// answers while the dialog waits. The System pane names none, and the
// prompt draws over the body there. The shared ModalDialog is a layer
// surface that takes the keyboard, and Hyprland ends the flyout's popup
// grab when one maps, which closes the flyout and the prompt with it
// (network smoke row with a ModalDialog on the prompt, 2026-10-13: the
// flyout read hidden at the first reading; Hyprland 0.56.2
// LayerSurface.cpp onMap, XDGShell.cpp addOrStartGrab).
FocusScope {
    id: root
    focus: true
    property var shell: null
    property bool expanded: false
    property string leaseId: ""
    property bool leased: false
    property string currentKey: ""
    property string promptKey: ""
    property string localProblem: ""
    property var failedSave: null
    property var shareTarget: null
    property var joinTarget: undefined
    property string joinInterface: ""
    // One details view is open at a time: a network's, by its row's key, or
    // a device's, by its name.
    property string openNetwork: ""
    property string openDetails: ""
    readonly property var detailsRow: rows.find(row => row.key === openNetwork) || null
    readonly property var addressSource: Logic.addressSource(network, detailsReady, openDetails, detailsRow)
    // The device whose addresses the open view draws, and the same while no
    // reading stands for it: the service drops one when the link changes.
    readonly property string addressDevice: addressSource.device
    readonly property string unreadDevice: addressDevice !== "" && readingFor(addressDevice) === null ? addressDevice : ""
    // The service publishes the read into `network` before its call returns,
    // which would update this binding inside its own update: Qt logs a
    // binding loop and keeps the old value. Qt.callLater leaves it first.
    onUnreadDeviceChanged: if (unreadDevice !== "") Qt.callLater(root.readAddresses)
    // Whether this window has the keyboard: its root item takes and loses
    // the focus with it (QQuickWindow::focusInEvent, focusOutEvent, Qt
    // 6.12.1). In a popup window an item reads activeFocus even without it
    // (QQuickDeliveryAgentPrivate::setFocusInScope).
    readonly property bool hasKeyboard: root.Window.contentItem !== null && root.Window.contentItem.focus
    // Whether Back took the focus while the closing menu's window still had
    // the keyboard. The keyboard's return gives Back Qt's window reason,
    // which draws no ring (FocusRing), so the focus is handed over again.
    property bool backWaits: false
    onHasKeyboardChanged: {
        if (!hasKeyboard || !backWaits) return;
        backWaits = false;
        const entry = entryOf(openNetwork);
        if (entry !== null && entry.details.activeFocus) focusNetworkDetails();
    }
    property bool showHotspot: false
    readonly property Item hotspotSwitch: hotspotSection.item?.control ?? null
    readonly property Item wifiDetails: wifiSection.item?.details ?? null
    readonly property bool unavailable: network.state === "unavailable"
    readonly property bool menuAutoJoin: wifiNetworks.visible && rows.some(row => row.known)
    property Item hotspotForm: null
    onShowHotspotChanged: {
        if (showHotspot) localProblem = "";
        else {
            Logic.closeHotspot(leaseId);
            if (hotspotForm !== null) hotspotForm.clear();
        }
    }
    onUnavailableChanged: if (unavailable) showHotspot = false
    readonly property var values: shell === null ? ({}) : shell.status.values
    // Whether the details tool is installed; its install is the plugin's
    // own offer, as a join's and a share's are.
    readonly property bool detailsReady: shell !== null && !shell.requirements.missing.includes("nmcli")
    readonly property var network: values.network || ({ wifi: [], ethernet: [], state: "unavailable", text: "", wifiInterface: "", action: { kind: "idle" }, prompt: null, details: ({}) })
    readonly property string connectivity: network.connectivity ?? "Unknown"
    readonly property string connectionState: network.state
    onConnectionStateChanged: release.result = null
    onConnectivityChanged: release.result = null
    readonly property var rows: network.wifi || []
    readonly property var hotspot: network.hotspot || ({
        state: "unknown", name: "", saved: false, pending: "", warning: "", problem: "", disabledReason: "Checking the Wi-Fi card.", tools: []
    })
    readonly property bool hotspotActive: ["active", "connecting", "stopping"].includes(hotspot.state)
    readonly property bool hotspotNeedsTools: hotspot.tools.length > 0
    // The flyout explains a reason when it disables the checkbox, and a
    // confirmed refusal even while the checkbox can open Settings.
    readonly property string hotspotNotice: [hotspot.warning, hotspot.problem, expanded || !canToggleHotspot || hotspot.refused ? hotspot.disabledReason : ""]
        .filter((text, index, lines) => text !== "" && lines.indexOf(text) === index).join("\n")
    readonly property string hotspotInput: hotspotForm === null ? "" : hotspotForm.input
    readonly property bool hotspotIdle: hotspot.pending === "" && !busy
    readonly property bool canToggleHotspot: !unavailable && hotspotIdle && (hotspotActive ||
        (hotspot.state === "inactive" && (hotspotNeedsTools || hotspot.disabledReason === "")))
    readonly property var dns: network.dns || ({ kind: "pending", provider: "", ready: "", hint: "", disabledReason: "VGS is still checking your DNS provider." })
    readonly property var dnsChoices: [
        { value: "cloudflare", label: "Cloudflare" },
        { value: "google", label: "Google" },
        { value: "default", label: "Network default" },
        { value: "custom", label: "Your own servers" }
    ]
    readonly property var selected: rows.find(row => row.key === currentKey) || null
    readonly property string permissionNotice: network.access !== "unavailable" || unavailable ? ""
        : detailsReady && values.detailsTool?.tone !== "info" ? "NetworkManager did not report your permissions. Close and reopen Network to check again."
        : "To read your network permissions, VGS needs nmcli. Use the installation notice to add it."
    readonly property bool busy: network.action.kind !== "idle" || hotspot.pending !== ""
    readonly property bool prompting: promptKey !== "" && content.visible
    // The prompted network while its dialog shows, else "". Its change is
    // the one place the dialog takes the focus: when it shows, a prompt
    // that waited behind Share or the join form included, and when its
    // network changes. Qt.callLater runs after the dialog's own `visible`
    // binding has followed `prompting`.
    readonly property string shownPrompt: prompting ? promptKey : ""
    onShownPromptChanged: if (shownPrompt !== "") Qt.callLater(() => { if (root.prompting) prompt.takeFocus(); })
    // ScrollArea.revealFocus brings the initial control into view. In
    // Settings the Wi-Fi switch sits just below the connection notice.
    readonly property Item initialFocus: prompting ? password
        : unavailable ? unavailableNotice.firstStop
        : showHotspot && hotspotSwitch !== null && hotspotSwitch.visible && hotspotSwitch.enabled ? hotspotSwitch
        : expanded && radio.visible && radio.enabled ? radio
        : list.visible && list.enabled ? list : release.focusItem.visible ? release.focusItem : root
    readonly property string promptName: network.prompt === null || !network.prompt ? "" : network.prompt.name
    property Pane promptPane: null
    readonly property Item promptHost: promptPane === null ? root : promptPane
    // The corner the scrim rounds to: the hosting Pane's container corner,
    // or none over the body, a square part of its page.
    readonly property real promptCorner: promptPane === null ? 0 : promptPane.cornerRadius
    // The view that scrolls the body, read when a prompt opens, and the
    // body's top in that view's content. The prompt centres on the part of
    // its host the view shows, so a long list scrolled down still shows it;
    // a Pane that hosts it does not scroll, and shows all of it.
    // Flickable.contentY is the content coordinate at the view's top edge
    // (Qt 6 Flickable reference).
    property Flickable promptView: null
    // The area that scrolls the body in either host.
    readonly property ScrollArea scrollArea: {
        for (let at = parent; at !== null; at = at.parent) if (at instanceof ScrollArea) return at;
        return null;
    }
    // The recovery row and its following gap precede the connection. Keep
    // the same content under the pointer once the reader has passed them.
    readonly property real recoveryExtent: release.visible ? release.height + page.spacing : 0
    property real previousRecoveryExtent: 0
    onRecoveryExtentChanged: {
        const before = previousRecoveryExtent;
        previousRecoveryExtent = recoveryExtent;
        const view = scrollArea;
        if (!page.visible || view === null || view.contentY <= 0) return;
        const top = page.mapToItem(view.contentItem, 0, 0).y;
        if (view.contentY < top + before) return;
        const offset = view.contentY;
        page.forceLayout();
        view.contentY = Math.max(0, offset + recoveryExtent - before);
        if (revealedY === offset) revealedY = view.contentY;
    }
    property real promptOrigin: 0
    readonly property real shownTop: promptPane !== null || promptView === null ? 0 : Math.max(0, Math.min(height, promptView.contentY - promptOrigin))
    readonly property real shownBottom: promptPane !== null ? promptPane.height : promptView === null ? height : Math.max(shownTop, Math.min(height, promptView.contentY - promptOrigin + promptView.height))
    // The body keeps the prompt's height, so the Pane that hosts it is
    // never shorter than the dialog either.
    implicitHeight: joinTarget !== undefined ? (joinLoader.item === null ? 0 : joinLoader.item.implicitHeight) : shareTarget === null ? Math.max(page.implicitHeight, prompting ? prompt.implicitHeight + 2 * Theme.dialog.margin : 0, release.asking ? release.dialogHeight : 0) : shareLoader.item === null ? 0 : shareLoader.item.implicitHeight

    function open() {
        if (leaseId === "") leaseId = String(root);
        if (shell !== null && !leased) {
            leased = answered(shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: true }))) === "ok";
        }
        if (currentKey === "" && rows.length) currentKey = rows[0].key;
    }
    function close() {
        release.clear();
        closeJoin();
        closeShare();
        openNetwork = "";
        showHotspot = false;
        if (promptKey !== "") cancelPassword(false);
        password.clear();
        promptKey = "";
        if (leased && shell !== null) {
            shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: false }));
            leased = false;
        }
    }
    Component.onDestruction: close()
    onRowsChanged: {
        // Back leaves with the details, and Qt hands its focus to `list`,
        // the scope around it, or past a hidden list to the host.
        if (openNetwork !== "" && !rows.some(row => row.key === openNetwork)) openNetwork = "";
        if (currentKey === "" || !rows.some(row => row.key === currentKey)) currentKey = rows.length ? rows[0].key : "";
        if (promptKey !== "" && !rows.some(row => row.key === promptKey)) expiredPassword();
        if (shareTarget !== null && !rows.some(row => row.key === shareTarget.key && row.known)) closeShare();
    }
    onHotspotActiveChanged: if (hotspotActive) showHotspot = false
    onHotspotNeedsToolsChanged: if (hotspotNeedsTools) showHotspot = false
    onNetworkChanged: {
        if (unavailable || !network.wifiEnabled || !network.hasWifi || (joinTarget !== undefined && joinInterface !== network.wifiInterface)) closeJoin();
        if (unavailable || !network.wifiEnabled) closeShare();
        const next = network.prompt ? network.prompt.key : "";
        if (next === promptKey) return;
        if (next !== "") {
            localProblem = "";
            release.clear();
        }
        const held = prompt.activeFocus;
        password.clear();
        promptKey = next;
        if (next === "") {
            if (held) list.forceActiveFocus(Qt.OtherFocusReason);
            return;
        }
        promptView = null;
        for (let at = root.parent; at !== null && promptView === null; at = at.parent) {
            if (at instanceof Flickable) {
                promptOrigin = root.mapToItem(at.contentItem, 0, 0).y;
                promptView = at;
            }
        }
    }
    function answered(reply, kind) {
        localProblem = Logic.actionProblem(reply, network.state, kind);
        return reply;
    }
    function action(kind, row) {
        if (shell === null) return "unavailable";
        const reply = shell.ipc.call("action", JSON.stringify({ kind: kind, key: row ? row.key : "", interface: row ? row.interface || row.name : "" }));
        return answered(reply, kind);
    }
    function chooseDns(provider) {
        if (shell === null || dns.disabledReason !== "") return;
        if (provider === dns.provider && provider !== "custom") return;
        if (provider === "default" && dns.ready === "") {
            if (dns.provider !== "default") localProblem = dns.configurationManaged
                ? "NixOS decides this. Remove the DNS lines from your NixOS configuration and rebuild it."
                : "Finish setting up a DNS provider first. After that, Network default brings back your earlier servers.";
            return;
        }
        const key = provider === "default" ? "dnsDefault" : "dns" + provider;
        const reply = shell.status.act(key);
        localProblem = shell.status.isOk(reply) ? "" : "The DNS change could not start. Try again.";
    }
    function toggleHotspot() {
        if (!canToggleHotspot) return "";
        if (!hotspotActive && (!hotspot.saved || hotspotNeedsTools)) return "settings";
        return requestHotspot(hotspotActive ? "stop" : "start");
    }
    function submitHotspot() {
        if (!hotspotIdle || shell === null) return;
        if (hotspotInput !== "" && hotspot.disabledReason === "") requestHotspot(hotspotInput);
    }
    function requestHotspot(kind) {
        // Leave the password in its masked field until this direct callback
        // can write it. The service releases the callback if the form closes.
        const feed = kind !== "configure" ? null : helper => {
            if (!showHotspot || hotspotForm === null) return;
            hotspotForm.write(helper);
        };
        const reply = Logic.submitHotspot(kind, leaseId, feed);
        if (reply === "unavailable") localProblem = hotspot.disabledReason || "The hotspot is unavailable. Check Wi-Fi and reopen Network.";
        else answered(reply);
        return reply;
    }
    function activate(row) {
        if (row === null || !network.writable || busy) return;
        if (!row.connected && !row.known && Logic.supportsEnterprise(row.security)) { join(row); return; }
        action(row.connected ? "disconnect" : "connect", row);
    }
    function join(row) {
        if (!network.writable || busy || shell === null) return;
        if (shell.requirements.missing.includes("nmcli")) { shell.requirements.offer(["nmcli"]); return; }
        closeShare();
        // A later status update must not move an open form to another adapter.
        joinInterface = row === null ? network.wifiInterface || "" : row.interface;
        joinTarget = row;
    }
    function closeJoin() {
        if (joinLoader.item !== null) joinLoader.item.clear();
        joinTarget = undefined;
        joinInterface = "";
    }
    function cancelPassword(takeFocus = true) {
        password.clear();
        promptKey = "";
        action("cancel", null);
        if (takeFocus) list.forceActiveFocus(Qt.ShortcutFocusReason);
    }
    function expiredPassword() {
        cancelPassword();
        localProblem = Logic.actionProblem("refused: network=absent");
    }
    function submitPassword() {
        if (shell === null || password.text === "" || promptKey === "") return;
        const row = rows.find(item => item.key === promptKey);
        if (!row) { expiredPassword(); return; }
        if (!Logic.supportsPsk(row.security)) {
            cancelPassword();
            localProblem = "The network’s security changed. Select the network again.";
            return;
        }
        const device = Networking.devices.values.find(d => d.name === row.interface);
        const n = device ? device.networks.values.find(item => item.name === row.name) : null;
        if (!n) { expiredPassword(); return; }
        const secret = password.text;
        password.clear();
        if (action("psk", row) !== "ok") return;
        promptKey = "";
        n.connectWithPsk(secret);
        list.forceActiveFocus(Qt.ShortcutFocusReason);
    }
    // The service's address reading of a device, null for none.
    function readingFor(interfaceName) { return (network.details || {})[interfaceName] || null; }
    // `addressDevice` is empty where the service would refuse: without the
    // details tool, and for a device that is gone.
    function readAddresses() {
        if (shell === null || addressDevice === "") return;
        const reply = shell.ipc.call("details", addressDevice);
        if (reply !== "ok" && reply !== "refused: details=missing-tool") answered(reply);
    }
    // Each opening reads the addresses again; those of the same connection
    // draw meanwhile.
    function showDetails(networkKey, interfaceName) {
        openNetwork = networkKey;
        openDetails = interfaceName;
        readAddresses();
    }
    function installDetailsTool() {
        const reply = shell.requirements.offer(["nmcli"]);
        answered(reply === "satisfied" ? "ok" : reply);
    }
    function entryOf(key) {
        const index = rows.findIndex(row => row.key === key);
        return index === -1 ? null : wifiRepeater.itemAt(index);
    }
    function showNetworkDetails(row) {
        // A pointer opens the menu of a row the list has not selected.
        currentKey = row.key;
        showDetails(row.key, "");
        // The menu closes in this turn, after this handler.
        Qt.callLater(root.focusNetworkDetails);
    }
    function focusNetworkDetails() {
        const entry = entryOf(openNetwork);
        if (entry !== null && entry.details.item !== null) KeyNavLogic.returnFocus(entry.details.item.back);
        backWaits = !hasKeyboard;
        revealNetworkDetails();
    }
    // Where the last reveal of the details left the view.
    property real revealedY: 0
    // Show the row with its details, then the row, then the title and Back,
    // so the later ones win where they do not all fit. The dropdown's body is
    // short while its card grows to the details (Pane.cardGrowing), and
    // reveal puts the end of what does not fit in view: the entry alone
    // would leave its row above the body once the card lands.
    function revealNetworkDetails() {
        const entry = entryOf(openNetwork);
        if (scrollArea === null || entry === null || entry.details.item === null) return;
        const order = [entry, entry.row, entry.details.item.header];
        for (const item of order) scrollArea.reveal(item);
        revealedY = scrollArea.contentY;
    }
    // Each layout of the details calls it, so addresses that arrive show too,
    // until the user scrolls or takes the keyboard elsewhere.
    function followNetworkDetails() {
        const entry = entryOf(openNetwork);
        if (scrollArea === null || entry === null || scrollArea.contentY !== revealedY) return;
        if (entry.details.activeFocus || backWaits) revealNetworkDetails();
    }
    // Back lets the focus go first: focus forced on a scope goes to the item
    // that last held it inside.
    function focusList() {
        const entry = entryOf(openNetwork);
        if (entry !== null) entry.details.focus = false;
        KeyNavLogic.returnFocus(list);
    }
    function closeNetworkDetails() {
        const index = rows.findIndex(row => row.key === openNetwork);
        focusList();
        openNetwork = "";
        navigation.moveTo(index);
    }
    function share(row) {
        if (!Logic.shareable(row)) return;
        const missing = shell === null ? ["nmcli", "qrencode"] : shell.requirements.missing;
        if (missing.includes("nmcli") || missing.includes("qrencode")) {
            if (shell !== null) shell.requirements.offer(["nmcli", "qrencode"]);
            const needed = ["nmcli", "qrencode"].filter(name => missing.includes(name));
            localProblem = "To share a Wi-Fi password, VGS needs " + needed.join(" and ") + ". Choose Install in the notice.";
            return;
        }
        closeShare();
        shareTarget = row;
    }
    function closeShare() {
        if (shareLoader.item !== null) shareLoader.item.clear();
        shareTarget = null;
    }

    // The label and value lines of a details view, then its failed read. A
    // line is keyed by its label and reads its value from `rows`, as a
    // DeviceList row does, so a new signal reading rebuilds no line.
    component DetailFields: Column {
        id: fields

        property var rows: []
        property string detailState: "idle"

        width: parent.width
        spacing: Theme.stack.row
        Repeater {
            model: ScriptModel { values: fields.rows.map(row => row.label) }
            Field {
                id: detailField
                required property string modelData
                width: fields.width
                inline: true
                label: modelData
                Label {
                    // A line `rows` drops is read once more before it goes.
                    text: fields.rows.find(row => row.label === detailField.modelData)?.value ?? ""
                    role: "value"
                    width: parent.width
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                }
            }
        }
        Callout {
            objectName: "network-addresses-failed"
            width: parent.width
            visible: parent.detailState === "failed"
            tone: "danger"
            text: "NetworkManager did not return the addresses. Close and reopen Details to try again."
        }
    }

    component DeviceDetails: Disclosure {
        id: details

        required property string device
        property string label: ""
        property string stateLine: ""
        property string glyph: "network"
        readonly property var reading: root.readingFor(device)
        readonly property bool shouldOpen: device !== "" && root.openDetails === device

        width: parent.width
        text: label
        secondary: stateLine
        iconName: glyph
        expandable: root.detailsReady
        Component.onCompleted: expanded = shouldOpen
        onShouldOpenChanged: expanded = shouldOpen
        trailing: [
            Spinner {
                id: detailsSpinner
                description: "Reading network details"
                Tooltip { anchorItem: details.focusItem; text: detailsSpinner.visible ? detailsSpinner.description : "" }
                anchors.verticalCenter: parent.verticalCenter
                visible: details.expanded && details.reading !== null && details.reading.state === "loading" && details.reading.rows.length === 0
            },
            Switch {
                objectName: "network-autojoin"
                anchors.verticalCenter: parent.verticalCenter
                size: "sm"
                visible: details === wifiDetails && !root.menuAutoJoin
                text: "Auto-join networks"
                checked: !!root.network.wifiAutoconnect
                enabled: !!root.network.writable && !root.busy
                onClicked: root.action("autoconnect", { interface: details.device })
            }
        ]
        onExpandedChanged: {
            if (expanded) {
                if (!shouldOpen) root.showDetails("", device);
            } else if (shouldOpen) {
                root.openDetails = "";
            }
        }

        DetailFields {
            objectName: details.expanded ? "network-details" : ""
            rows: details.reading === null ? [] : details.reading.rows
            detailState: details.reading === null ? "idle" : details.reading.state
        }
    }

    // One network's details, under its row. The title and Back draw before
    // the addresses are read. Escape leaves the details first, as it leaves
    // this plugin's Share and join views.
    component ConnectionDetails: Column {
        id: connection

        readonly property alias header: heading
        readonly property alias back: backButton
        readonly property var row: root.detailsRow
        readonly property var reading: row !== null && row.connected ? root.readingFor(row.interface) : null

        objectName: "network-details"
        spacing: Theme.stack.row
        topPadding: Theme.stack.group
        bottomPadding: Theme.stack.group
        Keys.onEscapePressed: root.closeNetworkDetails()

        // Leave the list's hover plate on its row, as a Disclosure does.
        HoverHandler { onHoveredChanged: if (hovered) networkCursor.pointerLeave() }
        Item {
            id: heading
            width: parent.width
            height: Math.max(title.implicitHeight, backButton.height)
            Label {
                id: title
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, backButton.x - Theme.stack.inline)
                role: "bodyStrong"
                text: "Connection details"
                elide: Text.ElideRight
            }
            Spinner {
                description: "Reading connection details"
                Tooltip { text: parent.description }
                anchors.verticalCenter: parent.verticalCenter
                x: title.width + Theme.stack.inline
                visible: connection.reading !== null && connection.reading.state === "loading" && connection.reading.rows.length === 0
            }
            Button {
                id: backButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "Back to networks"
                iconName: "chevron-left"
                variant: "tertiary"
                size: "sm"
                // `list` is the scope around Back, and Qt hands a scope's
                // focus to the item that last held it inside, so Shift+Tab
                // would stay here.
                Keys.onBacktabPressed: root.focusList()
                onClicked: root.closeNetworkDetails()
            }
        }
        DetailFields {
            rows: Logic.networkFacts(connection.row, connection.reading)
            detailState: connection.reading === null ? "idle" : connection.reading.state
        }
        Callout {
            width: parent.width
            visible: root.addressSource.kind === "missing-tool"
            tone: "warning"
            text: "To show network addresses, VGS needs nmcli."
            linkText: "Install nmcli"
            onActivated: root.installDetailsTool()
        }
    }

    Loader {
        id: joinLoader
        width: root.width
        active: root.joinTarget !== undefined
        sourceComponent: NetworkJoin {
            width: root.width
            shell: root.shell
            target: root.joinTarget === undefined ? null : root.joinTarget
            interfaceName: root.joinInterface
            onDismissed: { root.closeJoin(); if (!root.prompting) list.forceActiveFocus(Qt.ShortcutFocusReason); }
        }
    }
    Loader {
        id: shareLoader
        objectName: "network-share-owner"
        width: root.width
        active: root.shareTarget !== null
        sourceComponent: NetworkShare {
            width: root.width
            target: root.shareTarget
            onDismissed: { root.closeShare(); if (!root.prompting) list.forceActiveFocus(Qt.ShortcutFocusReason); }
        }
    }

    // The page is disabled while the prompt shows over it. A disabled item
    // loses the active focus and takes no keyboard events (Qt 6 Item.enabled
    // reference), and Tab passes over it (network smoke row, Tab from the
    // System search, 2026-10-13), so a focus from outside the body reaches
    // the dialog and never the list behind the scrim.
    FirstView {
        id: page
        width: root.width
        cap: root.promptPane !== null ? root.promptPane.bodyRoom
            : Window.window !== null && Window.window.height > 0 ? Window.window.height : Infinity
        visible: root.shareTarget === null && root.joinTarget === undefined
        enabled: !root.prompting && !release.asking
        spacing: Theme.stack.group

        Callout {
            id: unavailableNotice
            width: parent.width
            visible: root.unavailable
            enabled: !root.prompting
            tone: "warning"
            text: root.network.text || Logic.stateText("unavailable")
            title: root.localProblem
            linkText: "Try again"
            onActivated: root.answered(root.shell.ipc.call("refresh", ""))
        }
        KillSwitchOff {
            id: release
            width: parent.width
            host: root.promptHost
            corner: root.promptCorner
            system: root.shell?.system
            // A connected device alone says nothing about internet access.
            showButton: root.connectionState !== "connected" || root.connectivity !== "Full" || asking || pending || releasing || result !== null
            hint: "If the VPN kill switch blocks your internet, turn it off here."
        }
        Column {
            id: content
            width: root.width
            visible: !root.unavailable && root.shareTarget === null && root.joinTarget === undefined
            enabled: !root.prompting
            spacing: Theme.stack.group
            Label {
                width: parent.width
                role: "body"
                text: root.network.text
                wrapMode: Text.Wrap
            }
            RowActions {
                visible: !!root.network.portalAvailable
                RowAction {
                    objectName: "network-sign-in"
                    text: "Sign in"
                    onClicked: root.action("sign-in", null)
                }
                RowAction {
                    objectName: "network-check-connectivity"
                    text: "Check connection"
                    onClicked: root.action("check-connectivity", null)
                }
            }
            Callout {
                objectName: "network-router"
                width: parent.width
                visible: !!root.network.routerAvailable
                tone: "warning"
                text: visible ? "This network is connected, but this computer does not use it for the internet." : ""
                linkText: visible ? "Use it for the internet" : ""
                enabled: !!root.network.routerReady
                onActivated: root.action("use-router", null)
            }
            Callout {
                objectName: "network-problem"
                width: parent.width
                visible: text !== "" && !root.prompting
                tone: "danger"
                text: root.localProblem || root.network.problem || ""
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            Label {
                objectName: "network-permission-notice"
                width: parent.width
                role: "hint"
                visible: text !== ""
                text: root.permissionNotice
                wrapMode: Text.Wrap
            }
            Field {
                width: parent.width
                visible: root.expanded && !!root.network.hasWifi
                label: "Wi-Fi"
                inline: true
                hint: root.network.wifiHardwareEnabled === false ? "A switch on the computer turned Wi-Fi off. Use that switch to turn it on again." : ""
                control: Switch {
                    id: radio
                    objectName: "network-radio"
                    size: "sm"
                    checked: !!root.network.wifiEnabled
                    enabled: !!root.network.writable && root.network.wifiHardwareEnabled !== false
                    onClicked: root.action("radio", null)
                }
            }
            Label {
                width: parent.width
                visible: !root.expanded && !!root.network.hasWifi && root.network.wifiHardwareEnabled === false
                role: "hint"
                text: "A switch on the computer turned Wi-Fi off. Use that switch to turn it on again."
                wrapMode: Text.Wrap
            }
            Label {
                objectName: root.expanded ? "" : "network-hotspot-warning"
                width: parent.width
                visible: !root.expanded && text !== ""
                role: "hint"
                text: root.hotspotNotice
                wrapMode: Text.Wrap
            }
            Section {
                id: wifiNetworks
                rowSpacing: Theme.stack.group
                title: "Wi-Fi networks"
                visible: !!root.network.hasWifi && !!root.network.wifiEnabled && !root.network.hotspotOwnsRadio
                width: parent.width
                description: root.rows.length ? "" : "No networks found."
                // focus-indicator: the one ListCursor marks the selected network
                FocusScope {
                    id: list
                    width: parent.width
                    implicitHeight: wifiList.implicitHeight
                    activeFocusOnTab: visible && root.rows.length > 0
                    focus: true
                    // A key on Back is Back's: Delete there must not forget a network.
                    Keys.onPressed: event => {
                        const entry = root.entryOf(root.openNetwork);
                        event.accepted = (entry === null || !entry.details.activeFocus) && navigation.handle(event);
                    }
                    ListCursor { id: networkCursor; shown: root.rows.length > 0 }
                    KeyNav {
                        id: navigation
                        count: root.rows.length
                        currentIndex: root.rows.findIndex(row => row.key === root.currentKey)
                        cursor: networkCursor
                        flickable: root.scrollArea
                        // A keyboard move can reach a row beyond the first view.
                        itemAt: index => page.ensure(wifiRepeater, index)?.row
                        labelAt: index => root.rows[index].name
                        onMoved: index => root.currentKey = root.rows[index].key
                        onActivated: index => root.activate(root.rows[index])
                        onRemoved: index => { if (root.rows[index].known) root.action("forget", root.rows[index]); }
                        onMenuRequested: index => page.ensure(wifiRepeater, index)?.row.openMenu("key")
                    }
                    Column {
                        id: wifiList
                        width: list.width
                        FirstView.Rows {
                            id: wifiRepeater
                            values: root.rows
                            objectProp: "key"
                            Column {
                                id: wifiEntry
                                required property var modelData
                                readonly property alias row: wifiRow
                                readonly property alias details: wifiDetailsLoader
                                width: wifiList.width
                                onHeightChanged: if (details.active) Qt.callLater(root.followNetworkDetails)
                                DeviceRow {
                                    id: wifiRow
                                    readonly property var modelData: wifiEntry.modelData
                                    width: wifiEntry.width
                                    text: modelData.name === "" ? "Hidden network" : modelData.name
                                    iconName: Logic.wifiIcon(modelData.strength)
                                    secondary: [Logic.wifiStatus(modelData), modelData.changing ? "" : Logic.securityLabel(modelData.security)].filter(Boolean).join(" · ")
                                    stateText: "Signal strength " + modelData.strength + "%"
                                    cursor: networkCursor
                                    highlighted: root.currentKey === modelData.key
                                    focusPolicy: Qt.NoFocus
                                    enabled: !!root.network.writable && !root.busy
                                    onClicked: { root.currentKey = modelData.key; root.activate(modelData); }
                                    menuEntries: [
                                        MenuItem {
                                            text: "Auto-join networks"
                                            visible: root.expanded && wifiRow.modelData.known
                                            checked: !!root.network.wifiAutoconnect
                                            onTriggered: root.action("autoconnect", wifiRow.modelData)
                                        },
                                        MenuItem { text: "Forget"; iconName: "trash"; enabled: wifiRow.modelData.known; onTriggered: root.action("forget", wifiRow.modelData) },
                                        MenuItem { text: "Details"; iconName: "info"; onTriggered: root.showNetworkDetails(wifiRow.modelData) },
                                        MenuItem { text: "Share QR code"; iconName: "qr-code"; enabled: Logic.shareable(wifiRow.modelData); onTriggered: root.share(wifiRow.modelData) }
                                    ]
                                }
                                Loader {
                                    id: wifiDetailsLoader
                                    x: wifiRow.textStart
                                    width: Math.max(0, wifiEntry.width - x - wifiRow.rightPadding)
                                    active: root.openNetwork === wifiEntry.modelData.key
                                    // An inactive Loader keeps its last height; the
                                    // Column places no hidden child.
                                    visible: active
                                    sourceComponent: ConnectionDetails {}
                                }
                            }
                        }
                    }
                }
                Button {
                    objectName: "network-other"
                    text: "Other network…"
                    variant: "secondary"
                    enabled: !!root.network.writable && !root.busy
                    onClicked: root.join(null)
                }
            }
            Loader {
                id: hotspotSection
                width: parent.width
                active: root.expanded
                visible: root.expanded && (!!root.network.hasWifi || root.hotspotActive)
                sourceComponent: root.hotspotSectionContent
            }
            // Keep the section in the page's column so the next heading
            // measures the Wi-Fi row's ink, even with the details unloaded.
            Section {
                width: parent.width
                visible: root.expanded && !!root.network.wifiInterface
                title: "Wi-Fi device"
                Loader {
                    id: wifiSection
                    width: parent.width
                    active: root.expanded
                    sourceComponent: root.wifiSectionContent
                }
            }
            Section {
                width: parent.width
                title: "Ethernet"
                visible: (root.network.ethernet || []).length > 0
                // The rows and their cursor, beside the rows' column.
                Item {
                    width: parent.width
                    height: ethernetRows.height
                    ListCursor { id: ethernetCursor }
                    Column {
                        id: ethernetRows
                        width: parent.width
                        spacing: Theme.stack.row
                        FirstView.Rows {
                            values: root.network.ethernet || []
                            objectProp: "name"
                            DeviceDetails {
                                required property var modelData
                                cursor: ethernetCursor
                                device: modelData.name
                                label: modelData.name
                                stateLine: Logic.ethernetText(modelData.state)
                                glyph: "ethernet-port"
                            }
                        }
                    }
                }
            }
            RowAction {
                visible: root.expanded && root.shell !== null && !root.detailsReady && (root.network.hasWifi || (root.network.ethernet || []).length > 0)
                text: "Install nmcli"
                onClicked: root.installDetailsTool()
            }
            Loader {
                id: dnsSection
                width: parent.width
                active: root.expanded
                visible: root.expanded
                sourceComponent: root.dnsSectionContent
            }
        }
        Loader {
            id: barSection
            width: parent.width
            active: root.expanded
            visible: root.expanded && (content.visible || unavailableNotice.visible)
            sourceComponent: root.barSectionContent
        }
    }

    readonly property Component barSectionContent: Section {
        width: parent.width
        visible: root.expanded && (content.visible || unavailableNotice.visible)
        enabled: !root.prompting
        title: "Bar"
        GroupList {
            rowStyle: "settings"
            Field {
                width: parent.width
                label: "Show icon when not connected"
                hint: root.failedSave?.message || ""
                hintTone: "warning"
                hintLink: root.failedSave?.action || ""
                onHintLinkActivated: {
                    const save = root.failedSave;
                    Reply.openSettingsFile(root.shell.surfaces, save, result => {
                        if (root.failedSave === save) root.failedSave = result;
                    });
                }
                inline: true
                control: Switch {
                    size: "sm"
                    objectName: "network-show-disconnected"
                    checked: root.shell === null || root.shell.settings.showDisconnected
                    onClicked: {
                        const reply = root.shell.configure.set("showDisconnected", checked);
                        root.failedSave = Reply.saveRefusal("showDisconnected", reply);
                    }
                }
            }
        }
    }

    readonly property Component hotspotSectionContent: Column {
        readonly property alias control: hotspotSwitch
        objectName: "network-hotspot"
        width: parent.width
        visible: root.expanded && (!!root.network.hasWifi || root.hotspotActive)
        spacing: Theme.stack.group
        Field {
            width: parent.width
            label: "Hotspot"
            hint: root.hotspot.saved ? root.hotspot.name : ""
            inline: true
            Row {
                spacing: Theme.stack.inline
                RowAction {
                    text: "Edit"
                    Accessible.name: "Change hotspot name and password"
                    visible: root.hotspot.saved && !root.hotspotActive && !root.hotspotNeedsTools
                    enabled: root.canToggleHotspot
                    onClicked: root.showHotspot = true
                }
                Button {
                    visible: root.hotspotNeedsTools
                    variant: "secondary"
                    text: "Install " + root.hotspot.tools.join(" and ")
                    enabled: root.hotspotIdle
                    onClicked: root.answered(root.shell.requirements.offer(root.hotspot.tools))
                }
                Switch {
                    id: hotspotSwitch
                    objectName: "network-hotspot-action"
                    size: "sm"
                    Accessible.name: "Hotspot"
                    checked: root.hotspotActive
                    enabled: root.canToggleHotspot && !root.hotspotNeedsTools
                    onToggled: {
                        checked = Qt.binding(() => root.hotspotActive);
                        if (root.toggleHotspot() === "settings") root.showHotspot = true;
                    }
                }
            }
        }
        Label {
            objectName: "network-hotspot-warning"
            width: parent.width
            role: "hint"
            text: root.hotspotNotice
            visible: text !== ""
            wrapMode: Text.Wrap
        }
        ModalDialog {
            id: setup
            objectName: "network-hotspot-dialog"
            shown: root.showHotspot && root.expanded && !root.hotspotActive && !root.hotspotNeedsTools
            title: "Hotspot"
            message: root.hotspotNotice.split("\n").concat(root.localProblem)
                .filter((text, index, lines) => text !== "" && lines.indexOf(text) === index).join("\n")
            actions: [
                { label: "Cancel", role: "cancel" },
                { label: "Start", role: "accept", enabled: root.hotspotIdle && root.hotspot.disabledReason === "" && root.hotspotInput !== "" }
            ]
            onAccepted: root.submitHotspot()
            onRejected: root.showHotspot = false
            body: Column {
                id: form
                spacing: Theme.stack.group
                readonly property Item initialFocus: hotspotName
                readonly property list<Item> tabItems: [nameHelp, hotspotName, passwordHelp, hotspotPassword]
                readonly property string input: Logic.hotspotInput(hotspotName.text, hotspotPassword.text, root.hotspot)
                function clear() { hotspotPassword.clear(); }
                function write(helper) {
                    const input = JSON.stringify({ name: hotspotName.text, password: hotspotPassword.text });
                    clear();
                    helper.write(input);
                }
                Component.onCompleted: root.hotspotForm = form
                Component.onDestruction: {
                    clear();
                    if (root.hotspotForm === form) root.hotspotForm = null;
                }
                Column {
                    width: parent.width
                    spacing: Theme.field.gap
                    InfoButton {
                        id: nameHelp
                        objectName: "network-hotspot-name-help"
                        width: parent.width
                        title: "Name"
                        helpMark: true
                        wrapMode: Text.Wrap
                        info: "It can have up to 32 characters. Accents and emoji count as more."
                    }
                    TextField {
                        width: parent.width
                        Accessible.name: nameHelp.title
                        id: hotspotName
                        objectName: "network-hotspot-name"
                        // The first edit takes ownership of the draft. A status
                        // refresh can replace the hotspot object before the write.
                        property string draft: root.hotspot.name
                        text: draft
                        onTextEdited: draft = text
                        enabled: root.hotspotIdle
                        error: text !== "" && !Logic.hotspotNameValid(text)
                    }
                }
                Column {
                    width: parent.width
                    spacing: Theme.field.gap
                    InfoButton {
                        id: passwordHelp
                        objectName: "network-hotspot-password-help"
                        width: parent.width
                        title: "Password"
                        helpMark: true
                        wrapMode: Text.Wrap
                        info: "Use 8 to 63 characters that are on an English keyboard."
                    }
                    PasswordField {
                        width: parent.width
                        Accessible.name: passwordHelp.title
                        id: hotspotPassword
                        objectName: "network-hotspot-password"
                        enabled: root.hotspotIdle
                        placeholderText: root.hotspot.saved && hotspotName.text === root.hotspot.name ? "Saved password" : ""
                        Keys.onReturnPressed: root.submitHotspot()
                        Keys.onEnterPressed: root.submitHotspot()
                    }
                }
            }
        }
    }

    // The row and its cursor stand beside each other.
    readonly property Component wifiSectionContent: Item {
        readonly property alias details: wifiDetails
        width: parent.width
        height: wifiDetails.height
        ListCursor { id: wifiDetailsCursor }
        DeviceDetails {
            id: wifiDetails
            cursor: wifiDetailsCursor
            device: root.network.wifiInterface
            label: root.network.wifiInterface
            stateLine: Logic.stateText(root.rows.some(row => row.connected) ? "connected" : "offline")
            glyph: "wifi"
        }
    }

    readonly property Component dnsSectionContent: Section {
        width: parent.width
        visible: root.expanded
        title: "DNS"
        GroupList {
            rowStyle: "settings"
            Field {
                width: parent.width
                label: "Provider"
                inline: true
                hint: root.dns.disabledReason || root.dns.hint
                info: "DNS finds the address of each website, so the provider can see which sites you open.\nA network that you join later uses its own DNS until you choose again."
                Select {
                    objectName: "network-dns-provider"
                    model: root.dnsChoices
                    textRole: "label"
                    currentIndex: root.dnsChoices.findIndex(choice => choice.value === root.dns.provider)
                    placeholderText: root.dns.kind === "pending" ? "Checking…" : root.dns.kind === "unavailable" ? "Not available" : root.dns.kind === "partial" ? "On some networks" : "Set outside VGS"
                    disabledReason: root.dns.disabledReason
                    onActivated: index => {
                        // Select also emits on closed-list arrow navigation. Only
                        // a confirmed menu choice may start a system change.
                        if (listOpen) root.chooseDns(root.dnsChoices[index].value);
                    }
                }
            }
            Button {
                objectName: "network-dns-start"
                visible: root.dns.startResolver === true
                text: "Start DNS service"
                variant: "secondary"
                onClicked: {
                    if (root.shell === null || !root.dns.startResolver) return;
                    const reply = root.shell.status.act("dnsResolver");
                    root.localProblem = root.shell.status.isOk(reply) ? "" : "The DNS setup window could not open. Try again.";
                }
            }
        }
    }

    // The scrim takes each press, hover and wheel over its host. A press on
    // it keeps the typed text. Over a Pane it rounds to the Pane's container
    // corner, the dropdown Surface's, so it darkens nothing outside the card
    // in the transparent popup. Both items join the host when it is named,
    // in no set order, so the dialog's `z` keeps it above the scrim.
    Scrim {
        visible: root.prompting
        parent: root.promptHost
        radius: root.promptCorner
        onClicked: prompt.takeFocus()
    }
    Dialog {
        id: prompt
        objectName: "network-prompt"
        parent: root.promptHost
        z: 1
        visible: root.prompting
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.shownTop + Math.max(0, (root.shownBottom - root.shownTop - height) / 2)
        width: Math.min(implicitWidth, root.width)
        title: "Wi-Fi password"
        Accessible.description: [root.promptName, root.localProblem || root.network.problem || ""].filter(Boolean).join(". ")
        initialFocus: password
        actions: [{ label: "Cancel", role: "cancel" }, { label: "Join", role: "accept", enabled: password.text !== "" }]
        onAccepted: root.submitPassword()
        onRejected: root.cancelPassword()

        Label {
            objectName: "network-prompt-reason"
            width: parent.width
            visible: text !== ""
            role: "bodyStrong"
            color: Theme.color.danger
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.localProblem || root.network.problem || ""
        }
        // The name comes from the access point. Plain text draws it as
        // sent: Qt's default AutoText would style a name that holds tags,
        // and the Dialog's message would draw a page reference in it as a link.
        Label {
            objectName: "network-prompt-name"
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.promptName === "" ? "Enter the password for this network." : "Enter the password for " + root.promptName + "."
        }
        PasswordField {
            id: password
            objectName: "network-password"
            width: parent.width
            placeholderText: "Wi-Fi password"
        }
    }
}
