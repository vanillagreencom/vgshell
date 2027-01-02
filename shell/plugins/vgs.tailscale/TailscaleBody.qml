import QtQuick
import qs.Commons
import qs.Ui
import "TailscaleLogic.js" as Logic

// The Tailscale flyout's main view, which the System pane also mounts
// (`expanded`). It draws the `tailscale`, `devices` and `exitNodes` values
// the service publishes and asks the service for every change through the
// plugin's own IPC; it starts no process. While it is open it holds a
// lease, which makes the service's poll fast. The setup step, Enable or
// Allow, is the `setup` status entry's action as the core's status rows
// offer it (`status.rows`), run through `status.act`. While Tailscale
// takes no change, its controls say why (`lockReason`, and `accountReason`
// for Add account and Sign in), and the connection switch's unlock mark
// runs the same step.
//
// Accounts share one card in both views. Network devices use a flyout
// disclosure and an open section in the pane. Its device fields copy
// through the same CopyText as the lists. This device and each network
// device copy their address through a copy icon, and a network device that
// runs an ssh server (TailscaleLogic.sshCapable) has Connect in terminal
// before it, and every network device leads with a star that keeps it
// at the top of the list, written to the `starred` setting. Connect
// opens the user's terminal on ssh to its DNS name through
// `shell.tui.ssh`; the core builds the command, and this view hands it the
// device's name and DNS name alone. While ssh is missing, Connect raises
// its requirement notice instead. The pane expands exit countries in place
// and ends with Bar icon. Each list is one Tab stop; arrows move inside it
// and Shift+F10 opens a device's menu, which holds its icon actions. Sign
// out asks first and opens with Cancel focused, in the flyout's Pane or
// beside the pane's account actions inside its scrolling body.
//
// While Tailscale runs, "Connected to this device" sits after this device,
// a flyout disclosure and a pane section, from the `inbound` value
// (TailscaleLogic.inboundView): who holds a connection into this machine,
// each a row that takes no click with its user, what it uses and since
// when. Its line says when no one does, when the sockets could not be
// read, why userspace networking shows no list, with an info mark, and
// while `ss` is missing, an Install that raises its requirement notice.
FocusScope {
    id: root

    property var shell: null
    // The System pane uses open sections and an inline exit node chooser.
    property bool expanded: false
    // The Pane the sign-out confirmation covers, null for the body, and
    // the corner its scrim follows: the body draws none.
    property Pane promptPane: null
    readonly property real promptCorner: promptPane === null ? 0 : promptPane.cornerRadius
    property string leaseId: ""
    property bool leased: false
    // The line a refused request left, "" for none.
    property string localProblem: ""
    property var failedSave: null
    // Whether the sign-out confirmation shows.
    property bool signingOut: false
    // The row whose address the last copy took, which reads Copied while
    // the copy confirms.
    property string copiedKey: ""
    // The exit node a change runs for, null while none does.
    property var pendingExit: null

    // The host shows the exit node chooser.
    signal exitNodesRequested()
    // A chosen exit node is in use, or was already.
    signal exitChosen()

    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var second: values.second || { state: "checking", rows: [] }
    readonly property var tailscale: values.tailscale ? values.tailscale : Logic.unread()
    readonly property var devices: values.devices ? values.devices : Logic.devices([], [])
    readonly property var starred: Logic.starredList(shell === null ? [] : shell.settings.starred)
    readonly property var exitNodes: values.exitNodes ? values.exitNodes : Logic.emptySnapshot("checking").exitNodes
    readonly property var inbound: Logic.inboundView(values.inbound, Timestamp.clock)
    readonly property var inboundBadge: Logic.inboundBadge(values.inbound)
    readonly property bool busy: tailscale.action !== ""
    readonly property bool switchable: ["running", "starting", "stopped"].indexOf(tailscale.state) !== -1
    readonly property bool reached: switchable || tailscale.state === "signed-out" || tailscale.state === "needs-approval"
    readonly property bool signedOut: tailscale.state === "signed-out"
    readonly property bool connected: tailscale.state === "running"
    readonly property bool approvalPane: expanded && tailscale.state === "needs-approval"
    readonly property bool accountShown: reached
    readonly property bool deviceShown: (switchable || approvalPane) && tailscale.device.address !== ""
    // The setup step the core offers now, { label, hint }, else null.
    // `hint` is the sentence that says what the step does.
    readonly property var setupAction: {
        if (shell === null) return null;
        const row = shell.status.rows.find(r => r.key === "setup");
        return row === undefined || row.action === null || !row.action.offered ? null : { label: row.action.label, hint: row.hint };
    }
    // Why the controls cannot change Tailscale now, "" while they can, and
    // the switch's unlock mark, the setup step, null while none is offered.
    readonly property string lockReason: Logic.lockReason(tailscale, setupAction === null ? "" : setupAction.label)
    // The same for Add account and for a saved account's Sign in.
    readonly property string addReason: Logic.accountReason(tailscale, setupAction === null ? "" : setupAction.label, "add-account")
    readonly property string signInReason: Logic.accountReason(tailscale, setupAction === null ? "" : setupAction.label, "sign-in")
    readonly property var unlock: setupAction === null ? null : ({ label: setupAction.label, run: () => root.runSetup() })
    readonly property var stateHint: Logic.stateHint(tailscale, setupAction === null ? "" : setupAction.label)
    readonly property string problemText: localProblem !== "" ? localProblem : tailscale.problem
    readonly property var signOut: Logic.signOutPrompt(tailscale.tailnet)
    readonly property var pollChoices: [10, 30, 60]
    // The connection switch while it can be used, else the body, from
    // which Tab reaches the setup step: no view opens on a step that
    // changes the system (design-system.md § Keyboard), nor on a locked
    // switch, nor on Sign out.
    readonly property Item initialFocus: connectField.visible && toggle.enabled && root.lockReason === "" ? toggle : root
    readonly property bool prompting: signingOut && !signedOut && reached
    readonly property var inlineChooser: paneSections.item?.chooser ?? null

    implicitHeight: Math.max(content.implicitHeight, prompting && promptPane === null ? prompt.implicitHeight + 2 * Theme.dialog.margin : 0)

    // Qt moves Tab only from an item that is a Tab stop. The body is none,
    // so its own Tab would start from the window's first stop and leave
    // the section.
    Keys.onTabPressed: event => {
        nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason);
        event.accepted = true;
    }

    function open() {
        if (leaseId === "") leaseId = String(root);
        // SummonPopup keeps the lease until its close motion ends. A reopen
        // before then is still a new freshness request, with the same lease id.
        if (shell !== null) leased = shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: true })) === "ok";
        // The pane opens its network device list.
        devicesRow.expanded = expanded;
        signingOut = false;
        localProblem = "";
        if (expanded) suggest();
    }
    function close() {
        signingOut = false;
        if (!leased || shell === null) return;
        shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: false }));
        leased = false;
    }
    Component.onDestruction: close()

    function answered(reply) {
        localProblem = Logic.replyText(reply, setupAction?.label);
        if (reply !== "ok" && reply !== "busy") console.warn("tailscale: " + reply);
        return reply;
    }
    function request(kind, id) {
        return answered(shell.ipc.call("action", JSON.stringify({ kind: kind, id: id })));
    }
    function runSetup() {
        const reply = shell.status.act("setup");
        localProblem = reply === "busy" ? Logic.replyText(reply) : Reply.line(reply);
        if (reply !== "ok") console.warn("tailscale: setup " + reply);
        return reply;
    }
    // Asks the service to read the suggested exit node; the chooser shows
    // Recommended once it is read.
    function suggest() {
        if (shell === null) return;
        const reply = shell.ipc.call("suggest", "");
        if (reply !== "ok" && reply !== "busy") console.info("tailscale: " + reply);
    }
    function copy(key, address) {
        copiedKey = key;
        copier.copy(address);
    }
    // Whether row KEY's copy reads Copied now.
    function copied(key) { return copier.confirming && copiedKey === key; }
    // A network device ROW's icon actions, as DeviceList.iconActionsOf
    // takes them: the star first, then Connect in terminal, then copy, so
    // the star keeps the first place and copy the last on every row.
    function deviceIcons(row) {
        const icons = [{ key: "star", iconName: row.starred ? "vgs-star-filled" : "star", label: row.starred ? "Remove from favourites" : "Add to favourites", checked: row.starred }]
            .concat(row.connects ? [{ key: "connect", iconName: "terminal", label: "Connect in terminal" }] : []);
        return row.address === "" ? icons : icons.concat([{ key: "copy", iconName: copied(row.key) ? "check" : "copy", label: copied(row.key) ? "Copied" : "Copy" }]);
    }
    // Stars network device KEY, or clears its star.
    function star(key) {
        const reply = shell.configure.set("starred", Logic.starToggled(starred, key));
        failedSave = Reply.saveRefusal("starred", reply);
        localProblem = "";
        if (reply !== "ok") console.warn("tailscale: star " + reply);
    }
    function openSettingsFile() {
        const save = failedSave;
        if (!save?.action) return;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }
    // Opens the user's terminal on ssh to network device KEY. A refusal,
    // and a launcher that found no terminal, leave the problem line.
    function connect(key) {
        const row = root.devices.rows.find(peer => peer.id === key);
        if (row === undefined || !row.connects) return;
        if (shell.requirements.missing.indexOf("ssh") !== -1) {
            const offered = shell.requirements.offer(["ssh"]);
            if (offered !== "ok") console.warn("tailscale: offer ssh " + offered);
            return;
        }
        const reply = shell.tui.ssh(row.name, row.dnsName, end => root.connectEnded(end));
        localProblem = reply === "ok" ? "" : Reply.line(reply);
        if (reply !== "ok") console.warn("tailscale: connect " + reply);
    }
    function offerSockets() {
        const offered = shell.requirements.offer(["ss"]);
        if (offered !== "ok") console.warn("tailscale: offer ss " + offered);
    }
    function connectEnded(end) {
        if (end.reason === null) return;
        console.warn("tailscale: connect reason=" + end.reason);
        localProblem = Reply.line("refused: tui=core/ssh reason=" + end.reason);
    }
    function chooseExit(id) {
        if (id === (tailscale.exit === null ? "" : tailscale.exit.id)) {
            exitChosen();
            return;
        }
        if (request("exit-node", id) === "ok") pendingExit = id;
    }
    onBusyChanged: {
        if (busy || pendingExit === null) return;
        pendingExit = null;
        if (tailscale.problem === "") exitChosen();
    }
    // Gives the keyboard to the Exit node row; answers false while the row
    // is hidden. A hidden item keeps the keyboard, and a focus scope hands
    // its keyboard to the child that held its focus last, hidden or not
    // (a qmltestrunner run, Qt 6.11, 2026-10-20), so a hidden row first
    // gives up its place, and the body then takes the keyboard itself.
    function focusExitRow() {
        if (exitRow.visible) {
            exitRow.forceActiveFocus(Qt.TabFocusReason);
            return true;
        }
        exitRow.focus = false;
        return false;
    }
    // Tailscale leaving the running state ends every choice: the pane's
    // inline chooser hides, starts over, and hands the keyboard it held to
    // where the pane opens.
    onConnectedChanged: {
        if (connected || !expanded || inlineChooser === null) return;
        const search = paneSections.item.search;
        const parts = [inlineChooser, search];
        const held = parts.some(part => part.activeFocus);
        inlineChooser.country = "";
        search.text = "";
        if (!held) return;
        for (const part of parts) part.focus = false;
        initialFocus.forceActiveFocus(Qt.TabFocusReason);
    }

    function askSignOut() {
        signingOut = true;
        Qt.callLater(() => { if (root.prompting) prompt.takeFocus(); });
    }
    function endSignOut(confirmed) {
        signingOut = false;
        if (confirmed) {
            request("logout", "");
            root.forceActiveFocus();
        } else {
            signOutAction.forceActiveFocus(Qt.TabFocusReason);
        }
    }

    readonly property string inboundInfo: "Tailscale runs here without its own network device, so VGS cannot see who is connected."

    CopyText { id: copier }

    // The inbound line's info mark and Install, after its text. An inline
    // component reaches no id of this file, so it takes both as properties
    // (https://doc.qt.io/qt-6/qtqml-documents-definetypes.html#inline-components).
    component InboundActions: Row {
        id: actions
        property bool offer: false
        signal install()
        spacing: Theme.stack.inline

        RowAction {
            anchors.verticalCenter: parent.verticalCenter
            visible: actions.offer
            text: "Install"
            onClicked: actions.install()
        }
    }
    // One device connected to this one, which takes no click. A Repeater
    // builds a row before it parents it and unparents a row a read drops
    // before it destroys it, so a row's width reads its list's id, never
    // `parent`, which the tailscale smoke row's shell log read as null
    // under Qt 6.11 on 2026-11-02.
    component InboundRow: ContentRow {
        required property var modelData
        objectName: "tailscale-inbound-" + modelData.key
        iconName: modelData.iconName
        text: modelData.text
        secondary: modelData.secondary
    }

    Component {
        id: secondNetwork
        Section {
            id: secondSection
            readonly property bool checkingFlyout: !root.expanded && root.second.state === "checking"
            objectName: "tailscale-second-network"
            width: parent.width
            title: "Second network"
            Label {
                visible: text !== ""
                width: parent.width
                // Allow a second line for the result in the hint itself.
                height: secondSection.checkingFlyout ? implicitHeight + lineBox : implicitHeight
                role: "hint"
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: {
                    switch (root.second.state) {
                    case "checking": return "Checking connection"
                    case "waiting": return "Sign in through your browser to continue."
                    case "running":
                        if (root.second.vpn === "holding") return "The VPN is down. Traffic is blocked. Reconnect the VPN to use the second network."
                        if (root.second.vpn === "unknown") return "Check the kill switch of the VPN first."
                        return root.second.network + (root.second.vpn === "passing" ? " · Kill switch on" : " · Connected");
                    case "blocked": return "Check the kill switch of the VPN first."
                    case "browser": return "Could not open the sign-in page. Choose Connect second network to try again."
                    case "removed": return "Signed out."
                    case "failed": return "Could not check the second network. Choose Connect second network to try again."
                    case "unconfirmed": return ""
                    default: return "Use a terminal on another Tailscale network, while this one stays connected.";
                    }
                }
            }
            Callout {
                width: parent.width
                visible: root.second.state === "unconfirmed"
                tone: "warning"
                text: "The second network may still list this computer."
                linkText: "Open the Tailscale website"
                onActivated: root.request("admin-console", "")
            }
            Callout {
                width: parent.width
                visible: root.second.terminalFailed === true
                tone: "warning"
                text: Logic.terminalProblem(root.second.rows)
            }
            // Reserve both actions while the lease's first read runs.
            Item {
                visible: secondSection.checkingFlyout
                width: parent.width
                height: connectSecond.implicitHeight + removeSecond.implicitHeight + secondSection.rowSpacing
            }
            RowAction {
                id: connectSecond
                visible: root.second.state !== "checking" && root.second.state !== "running"
                text: root.second.state === "waiting" ? "Cancel" : "Connect second network"
                onClicked: root.shell.ipc.call("second", JSON.stringify({ kind: root.second.state === "waiting" ? "cancel" : "connect" }))
            }
            RowAction {
                id: removeSecond
                visible: ["running", "waiting", "saved", "failed", "browser"].indexOf(root.second.state) !== -1
                text: "Remove second network"
                onClicked: root.shell.ipc.call("second", '{"kind":"remove"}')
            }
            DeviceList {
                id: secondDevices
                width: parent.width
                visible: rows.length > 0
                rows: root.second.rows
                actionOf: row => row.connects ? { text: "Connect in terminal" } : null
                iconActionsOf: row => row.dnsName === "" ? [] : [{
                    key: "copy", iconName: root.copied("second-" + row.key) ? "check" : "copy",
                    label: root.copied("second-" + row.key) ? "Copied" : "Copy name"
                }]
                onActed: key => {
                    const row = rows.find(item => item.key === key);
                    if (row && row.connects) root.shell.ipc.call("second", JSON.stringify({ kind: "launch", id: key }));
                }
                onChose: (key, entry) => {
                    const row = rows.find(item => item.key === key);
                    if (row && entry === "copy") root.copy("second-" + key, row.dnsName);
                }
            }
        }
    }

    Component {
        id: networkContents
        Column {
            width: parent.width
            spacing: Theme.stack.group
            DeviceList {
                id: deviceList
                objectName: "tailscale-devices"
                width: parent.width
                rows: Logic.deviceRows(root.devices, root.starred)
                iconActionsOf: row => root.deviceIcons(row)
                menuOf: row => root.expanded && row.dnsName !== "" ? [{ key: "copy-dns", text: "Copy DNS name", iconName: "copy" }] : []
                onChose: (key, entry) => {
                    const row = deviceList.rows.find(item => item.key === key);
                    if (row === undefined) return;
                    if (entry === "star") root.star(key);
                    else if (entry === "connect") root.connect(key);
                    else if (entry === "copy" && row.address !== "") root.copy(key, row.address);
                    else if (entry === "copy-dns" && row.dnsName !== "") root.copy(key, row.dnsName);
                }
                onActed: key => {
                    const row = deviceList.rows.find(entry => entry.key === key);
                    if (row !== undefined && row.address !== "") root.copy(key, row.address);
                }
            }
            InfoButton {
                visible: root.devices.count > root.devices.rows.length
                width: parent.width
                role: "hint"
                text: "Showing " + root.devices.rows.length + " of " + root.devices.count + " devices."
                title: "Network devices"
                info: "You find all devices on the Tailscale website."
                wrapMode: Text.Wrap
            }
        }
    }

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        Card {
            objectName: "tailscale-accounts-card"
            visible: root.accountShown
            Row {
                width: parent.width
                spacing: Theme.stack.inline
                SectionHeader {
                    objectName: "tailscale-accounts-header"
                    width: parent.width - accountButtons.width - parent.spacing
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Accounts"
                    bottomPadding: 0
                }
                Row {
                    id: accountButtons
                    spacing: Theme.stack.inline
                    IconButton {
                        objectName: "tailscale-add-account"
                        iconName: "plus"
                        label: "Add account"
                        size: "sm"
                        disabledReason: root.addReason
                        onClicked: root.request("add-account", "")
                    }
                    IconButton {
                        id: signOutAction
                        objectName: "tailscale-sign-out"
                        visible: !root.signedOut
                        iconName: "log-out"
                        label: "Sign out"
                        tone: "danger"
                        size: "sm"
                        disabledReason: root.lockReason
                        onClicked: root.askSignOut()
                    }
                }
            }
            // The state's why stands before the rows it explains.
            Label {
                objectName: "tailscale-signed-out-hint"
                width: parent.width
                visible: root.signedOut && root.tailscale.login === "idle"
                role: "hint"
                textFormat: Text.PlainText
                text: root.stateHint.text
                wrapMode: Text.Wrap
            }
            DeviceList {
                objectName: "tailscale-accounts"
                width: parent.width
                visible: rows.length > 0
                disabledReason: root.signedOut ? root.signInReason : root.lockReason
                rows: Logic.accountRows(root.tailscale)
                // The row of an unread list is the status account, which
                // no request names.
                actionOf: row => root.signedOut && root.tailscale.accountsRead ? ({ text: "Sign in" }) : null
                onActed: key => {
                    if (!root.tailscale.accountsRead) return;
                    if (root.signedOut) root.request("sign-in", key);
                    else if (!root.tailscale.accounts.some(row => row.id === key && row.current)) root.request("switch", key);
                }
            }
            Spinner {
                visible: !root.expanded && root.tailscale.accountsPending && !root.tailscale.accountsRead
                description: "Loading your accounts"
                Tooltip { text: parent.description }
            }
            Button {
                objectName: "tailscale-sign-in"
                visible: root.signedOut && root.tailscale.accountsRead && root.tailscale.accounts.length === 0 && root.tailscale.login === "idle"
                disabledReason: root.addReason
                variant: "primary"
                text: "Sign in"
                iconName: "log-in"
                onClicked: root.request("add-account", "")
            }
        }

        Field {
            id: connectField
            objectName: "tailscale-connection-section"
            width: parent.width
            visible: root.expanded && (root.switchable || root.tailscale.state === "service-off")
            label: "Tailscale"
            inline: true

            Switch {
                id: toggle
                objectName: "tailscale-toggle"
                size: "sm"
                Accessible.name: "Tailscale"
                checked: root.tailscale.state === "running" || root.tailscale.state === "starting"
                enabled: !root.busy
                disabledReason: root.lockReason
                unlock: root.unlock
                onToggled: {
                    const wanted = checked;
                    checked = Qt.binding(() => root.tailscale.state === "running" || root.tailscale.state === "starting");
                    root.request(wanted ? "connect" : "disconnect", "");
                }
            }
        }
        Label {
            objectName: "tailscale-state"
            width: parent.width
            role: "body"
            textFormat: Text.PlainText
            visible: root.expanded && root.tailscale.state !== "missing" && root.tailscale.state !== "unavailable"
            text: root.tailscale.text
            wrapMode: Text.Wrap
        }
        Callout {
            objectName: "tailscale-star-problem"
            width: parent.width
            visible: root.failedSave?.key === "starred"
            tone: "danger"
            text: visible ? root.failedSave.message : ""
            linkText: visible ? root.failedSave.action : ""
            onActivated: root.openSettingsFile()
        }
        Callout {
            objectName: "tailscale-problem"
            width: parent.width
            visible: text !== ""
            tone: root.tailscale.state === "unavailable" ? "warning" : "danger"
            text: root.tailscale.state === "unavailable" ? root.tailscale.text : root.problemText
            linkText: root.tailscale.state === "unavailable" ? "Try again" : ""
            onActivated: root.shell.ipc.call("refresh", "")
        }
        Label {
            id: setupHint
            objectName: "tailscale-setup-hint"
            readonly property bool repeatsReason: true
            opacity: OverlayState.coveredReason === setupHint ? Theme.opacity.disabled : 1
            width: parent.width
            visible: setupStep.visible && text !== ""
            role: "hint"
            textFormat: Text.PlainText
            text: root.setupAction === null ? "" : root.setupAction.hint
            wrapMode: Text.Wrap
        }
        RowAction {
            id: setupStep
            objectName: "tailscale-setup"
            visible: root.tailscale.state !== "missing" && root.setupAction !== null
            text: root.setupAction === null ? "" : root.setupAction.label
            onClicked: root.runSetup()
        }

        Label {
            objectName: "tailscale-state-hint"
            width: parent.width
            visible: text !== "" && !root.signedOut
            role: "hint"
            textFormat: Text.PlainText
            text: root.stateHint.text
            wrapMode: Text.Wrap
        }
        Row {
            visible: root.tailscale.login !== "idle"
            spacing: Theme.control.gap

            Label {
                anchors.verticalCenter: parent.verticalCenter
                role: "hint"
                text: root.tailscale.login === "opened" ? "Finish the sign-in in your browser." : "Opening the sign-in page"
            }
            RowAction {
                anchors.verticalCenter: parent.verticalCenter
                text: "Cancel"
                onClicked: root.request("cancel-login", "")
            }
        }
        RowAction {
            objectName: "tailscale-approval-console"
            visible: root.tailscale.state === "needs-approval"
            text: "Open the Tailscale website"
            onClicked: root.request("admin-console", "")
        }
        EmptyState {
            objectName: "tailscale-install"
            width: parent.width
            visible: root.expanded && root.tailscale.state === "missing"
            iconName: "route-off"
            text: "Tailscale is not installed."
            actionText: "Install Tailscale"
            onActivated: root.shell.requirements.offer(["tailscale"])
        }
        Item {
            width: parent.width
            height: rowColumn.implicitHeight
            visible: !root.expanded && (root.deviceShown || root.connected)
            ListCursor { id: rowCursor }
            Column {
                id: rowColumn
                width: parent.width
                DeviceRow {
                    objectName: "tailscale-this-device"
                    width: parent.width
                    visible: root.deviceShown
                    cursor: rowCursor
                    text: root.tailscale.device.name
                    secondary: "This device · " + root.tailscale.device.address
                    iconName: "laptop"
                    onClicked: root.copy("self", root.tailscale.device.address)
                    // keyboard-path: Enter, Return and Space on the row copy, as its click does
                    actions: IconButton {
                        objectName: "tailscale-self-copy"
                        anchors.verticalCenter: parent.verticalCenter
                        size: "sm"
                        focusPolicy: Qt.NoFocus
                        iconName: root.copied("self") ? "check" : "copy"
                        label: root.copied("self") ? "Copied" : "Copy"
                        onClicked: root.copy("self", root.tailscale.device.address)
                    }
                }
                Spinner {
                    visible: root.connected && !root.inbound.shown
                    description: "Checking connections"
                    Tooltip { text: parent.description }
                }
                Disclosure {
                    id: inboundRow
                    objectName: "tailscale-inbound"
                    width: parent.width
                    visible: root.connected && root.inbound.shown
                    expandable: root.inbound.rows.length > 0
                    cursor: rowCursor
                    iconName: "users"
                    iconCount: root.inboundBadge.count
                    text: "Connected to this device"
                    secondary: root.inbound.secondary
                    info: root.inbound.info ? root.inboundInfo : ""
                    trailing: [InboundActions { offer: root.inbound.offer; onInstall: root.offerSockets() }]
                    // Like Network devices, incubate the nested Repeater
                    // off the disclosure's input event.
                    Loader {
                        width: parent.width
                        active: inboundRow.expanded && inboundRow.expandable
                        asynchronous: true
                        sourceComponent: Column {
                            id: inboundList
                            Repeater {
                                model: root.inbound.rows
                                InboundRow { width: inboundList.width }
                            }
                        }
                    }
                }
                Disclosure {
                    id: devicesRow
                    objectName: "tailscale-network-devices"
                    width: parent.width
                    visible: root.connected
                    expandable: root.devices.rows.length > 0
                    cursor: rowCursor
                    iconName: "network"
                    text: "Network devices"
                    secondary: Logic.devicesLine(root.devices)
                    // An inactive Loader keeps the collapsed list unloaded.
                    // Async incubation gives nested Repeaters time between
                    // frames instead of building every row on the input event.
                    // https://doc.qt.io/qt-6/qml-qtquick-loader.html#asynchronous-prop
                    Loader {
                        width: parent.width
                        active: !root.expanded && devicesRow.expanded && devicesRow.expandable
                        asynchronous: true
                        sourceComponent: networkContents
                    }
                }
                // focus-indicator: the row draws ListItem's FocusRing
                NavigationRow {
                    id: exitRow
                    objectName: "tailscale-exit-row"
                    width: parent.width
                    visible: root.connected && !root.expanded
                    focusPolicy: Qt.StrongFocus
                    cursor: rowCursor
                    iconName: root.tailscale.exit === null ? "globe" : "earth-lock"
                    text: "Exit node"
                    secondary: Logic.exitLine(root.tailscale)
                    onClicked: root.exitNodesRequested()
                    Keys.onReturnPressed: root.exitNodesRequested()
                    Keys.onEnterPressed: root.exitNodesRequested()
                    Keys.onSpacePressed: root.exitNodesRequested()
                }
            }
        }
        // The fitted card must count these actions before its first frame.
        Loader {
            width: parent.width
            active: !root.expanded
            sourceComponent: secondNetwork
        }
        // The flyout never shows the System sections. Leave their controls
        // out of its object tree, including the inline chooser's search.
        Loader {
            id: paneSections
            width: parent.width
            active: root.expanded
            sourceComponent: root.paneContent
        }
    }

    readonly property Component paneContent: Column {
        readonly property alias chooser: inlineChooserLoader.item
        readonly property alias search: inlineSearch
        width: parent.width
        spacing: Theme.stack.group
        Section {
            objectName: "tailscale-device-section"
            visible: root.expanded && root.deviceShown
            title: "This device"
            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    label: "Name"
                    inline: true
                    Label { text: root.tailscale.device.name; role: "body" }
                }
                Field {
                    width: parent.width
                    label: "Tailscale address"
                    inline: true
                    Row {
                        spacing: Theme.stack.inline
                        baselineOffset: addressCopy.y + addressCopy.baselineOffset
                        Label { anchors.baseline: addressCopy.baseline; text: root.tailscale.device.address; role: "body" }
                        RowAction {
                            id: addressCopy
                            objectName: "tailscale-self-address"
                            text: copier.confirming && root.copiedKey === "self" ? "Copied" : "Copy"
                            onClicked: root.copy("self", root.tailscale.device.address)
                        }
                    }
                }
                Field {
                    width: parent.width
                    label: "DNS name"
                    inline: true
                    visible: root.tailscale.device.dnsName !== ""
                    Row {
                        spacing: Theme.stack.inline
                        baselineOffset: dnsCopy.y + dnsCopy.baselineOffset
                        Label { anchors.baseline: dnsCopy.baseline; text: root.tailscale.device.dnsName; role: "body" }
                        RowAction {
                            id: dnsCopy
                            objectName: "tailscale-self-dns"
                            text: copier.confirming && root.copiedKey === "self-dns" ? "Copied" : "Copy"
                            onClicked: root.copy("self-dns", root.tailscale.device.dnsName)
                        }
                    }
                }
                Field {
                    width: parent.width
                    label: "Network"
                    inline: true
                    Label { text: root.tailscale.tailnet; role: "body" }
                }
            }
        }
        Section {
            objectName: "tailscale-inbound-section"
            visible: root.expanded && root.connected && root.inbound.shown
            title: "Connected to this device"
            info: root.inbound.info ? root.inboundInfo : ""
            Row {
                width: parent.width
                spacing: Theme.stack.inline
                Label {
                    objectName: "tailscale-inbound-line"
                    width: Math.min(implicitWidth, parent.width - (inboundActions.width > 0 ? inboundActions.width + parent.spacing : 0))
                    anchors.verticalCenter: parent.verticalCenter
                    role: "body"
                    textFormat: Text.PlainText
                    text: root.inbound.secondary
                    wrapMode: Text.Wrap
                }
                InboundActions {
                    id: inboundActions
                    anchors.verticalCenter: parent.verticalCenter
                    offer: root.inbound.offer
                    onInstall: root.offerSockets()
                }
            }
            Column {
                id: inboundSectionRows
                width: parent.width
                visible: root.inbound.rows.length > 0
                Repeater {
                    model: root.expanded ? root.inbound.rows : []
                    InboundRow { width: inboundSectionRows.width }
                }
            }
        }
        Section {
            objectName: "tailscale-exit-section"
            visible: root.expanded && root.connected
            title: "Exit node"
            rowSpacing: Theme.stack.group
            TextField {
                id: inlineSearch
                variant: "search"
                objectName: "tailscale-inline-search"
                width: parent.width
                leadingIcon: "search"
                placeholderText: "Search countries, cities and devices"
                Keys.onDownPressed: if (root.inlineChooser !== null) root.inlineChooser.focusFirst()
            }
            // This variant belongs to the System pane, not to the flyout.
            Loader {
                id: inlineChooserLoader
                width: parent.width
                active: root.expanded
                sourceComponent: ExitNodes {
                    objectName: "tailscale-exit-nodes"
                    inlineCountries: true
                    tailscale: root.tailscale
                    exitNodes: root.exitNodes
                    searchField: inlineSearch
                    pending: root.busy ? root.pendingExit : null
                    disabledReason: root.lockReason
                    onChose: id => root.chooseExit(id)
                }
            }
        }
        Section {
            objectName: "tailscale-network-section"
            visible: root.expanded && root.connected
            title: "Network devices"
            Loader {
                width: parent.width
                active: root.expanded
                sourceComponent: networkContents
            }
        }
        Loader {
            width: parent.width
            active: root.expanded
            sourceComponent: secondNetwork
        }
        Section {
            objectName: "tailscale-admin-section"
            topPadding: Theme.stack.group
            visible: root.expanded && root.tailscale.state !== "missing"
            Field {
                width: parent.width
                inline: true
                label: "Tailscale website"
                RowAction {
                    objectName: "tailscale-admin-console"
                    text: "Open"
                    Accessible.name: "Open the Tailscale website"
                    onClicked: root.request("admin-console", "")
                }
            }
        }
        Section {
            objectName: "tailscale-updates-section"
            visible: root.expanded
            title: "Bar icon"
            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    label: "Delay"
                    hint: root.failedSave?.key === "pollSeconds" ? root.failedSave.message : ""
                    hintTone: "warning"
                    hintLink: root.failedSave?.key === "pollSeconds" ? root.failedSave.action : ""
                    onHintLinkActivated: root.openSettingsFile()
                    info: "The icon in the bar shows a change after this time at the latest"
                    inline: true

                    Select {
                        objectName: "tailscale-poll"
                        model: root.pollChoices.map(seconds => seconds + " s")
                        currentIndex: root.shell === null ? 1 : root.pollChoices.indexOf(root.shell.settings.pollSeconds)
                        onActivated: index => {
                            const reply = root.shell.configure.set("pollSeconds", root.pollChoices[index]);
                            root.failedSave = Reply.saveRefusal("pollSeconds", reply);
                        }
                    }
                }
            }
        }
    }

    Scrim {
        visible: root.prompting
        parent: root.promptPane === null ? root : root.promptPane
        radius: root.promptCorner
        onClicked: prompt.takeFocus()
    }
    Dialog {
        id: prompt
        objectName: "tailscale-sign-out-prompt"
        parent: root.promptPane === null ? root : root.promptPane
        z: 1
        visible: root.prompting
        anchors.horizontalCenter: parent.horizontalCenter
        // The pane body scrolls and can be much taller than its window.
        // Keep the question beside Sign out, whose keyboard focus already
        // placed it in view, rather than at the body's offscreen centre.
        readonly property real questionY: {
            return root.expanded ? signOutAction.mapToItem(root, 0, signOutAction.height / 2).y : parent.height / 2;
        }
        y: Math.max(0, Math.min(parent.height - height, questionY - height / 2))
        width: Math.min(implicitWidth, parent.width - 2 * Theme.dialog.margin)
        title: root.signOut.title
        message: root.signOut.message
        actions: [{ label: "Cancel", role: "cancel", focused: true }, { label: "Sign out", role: "accept", variant: "danger" }]
        onAccepted: root.endSignOut(true)
        onRejected: root.endSignOut(false)
    }
}
