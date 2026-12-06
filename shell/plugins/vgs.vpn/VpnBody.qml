import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "VpnLogic.js" as Logic

// The profile list the flyout and System Settings share, from the
// `profiles` value the service publishes. The flyout (`expanded` false)
// draws notices, profiles and Import a VPN file. When the NordVPN
// section shows, it keeps location and protection above the scrollable
// profiles; otherwise the kill switch follows Import. It draws no
// empty or NetworkManager-absent state, since the bar icon that opens it
// hides in both. System Settings adds the Profiles heading with what VGS
// can connect, Remove profile in each expanded profile, the import hint,
// the empty and NetworkManager-absent states, Connect automatically
// (AutoConnect) while a profile is listed, and the Updates section while
// NetworkManager answers.
//
// The remove confirmation is a Dialog over a Scrim in the body's own
// window, as vgs.network's password prompt is (NetworkBody.qml header): a
// ModalDialog layer surface would take the keyboard from the window. The
// page is disabled while it shows, so Tab cannot reach the list behind
// the scrim. After Cancel the focus goes back to Remove profile; after the
// profile leaves the list, to the profile now at its place, else the one
// before it, else Import a VPN file.
//
// The password prompt (ConnectPrompt) is a Dialog over a Scrim too, drawn
// over `promptPane` when the host names one: the flyout names its own
// Pane, so the Scrim also covers its footer, which lies outside the body,
// and the dialog centres in it. System Settings names none, and the prompt
// stands beside its profile in the body, as the remove confirmation does.
// A press on the switch of a profile that reads Needs password opens it,
// and so does the end of a connect this body started, the prompt's own
// included, that leaves its profile at Needs password; after a connect
// with a password, it shows its retry line. After Cancel, or a submit,
// the focus goes back to the profile's switch.
FocusScope {
    id: root
    property var shell: null
    property bool expanded: false
    property string leaseId: ""
    property bool leased: false
    property bool refreshOnReturn: false
    property string localProblem: ""
    readonly property var profiles: shell === null || !shell.status.values.profiles
        ? Logic.compose(Logic.emptyProfiles("reading"), {}, {}, {}, null, "") : shell.status.values.profiles
    readonly property var profileRows: profiles.rows
    // The last leak check the service published (LeakCheck), or null.
    readonly property var leakCheck: shell === null || !shell.status.values.leakCheck ? null : shell.status.values.leakCheck
    readonly property bool killOn: shell !== null && Logic.killSwitchOn(shell.status.values.killSwitchState)
    // The blocked-traffic notice (VpnLogic.blockedNotice) and the profile
    // it names, which its row and the flyout header read as dropped.
    readonly property var notice: Logic.blockedNotice(shell === null ? null : shell.status.values.killSwitchState, profiles)
    readonly property string held: notice === null ? "" : notice.uuid
    readonly property string paused: shell === null ? "" : Logic.pausedProfile(shell.status.values.killSwitchState)
    readonly property bool answering: profiles.state === "available"
    readonly property bool listed: answering && profileRows.length > 0
    readonly property NordSection nordSection: nordLoader.item
    readonly property bool nordOpen: nordSection !== null && nordSection.opened
    readonly property var pollChoices: [10, 30, 60]
    readonly property Item list: expanded ? paneList.item : flyoutList.item
    readonly property Item initialFocus: list !== null && list.rowAt(0) !== null ? list.rowAt(0).focusItem : root
    // The profile the confirmation asks about, and the one whose removal
    // runs with the place it stood at.
    // One tagged target makes the password prompt and remove confirmation
    // exclusive. An open dialog keeps its profile, including typed secrets.
    property var dialogTarget: null
    readonly property var confirmTarget: dialogTarget !== null && dialogTarget.kind === "remove" ? dialogTarget : null
    property string removingUuid: ""
    property int removingIndex: -1
    readonly property bool confirming: confirmTarget !== null && content.visible
    // The profile the password prompt asks about, { uuid, name }, and the
    // connect this body started, followed until it ends: `watchSeen` holds
    // once the published state shows it connecting.
    readonly property var promptTarget: dialogTarget !== null && dialogTarget.kind === "password" ? dialogTarget : null
    readonly property bool prompting: promptTarget !== null && content.visible
    readonly property var promptRow: promptTarget === null ? null : profileRows.find(row => row.uuid === promptTarget.uuid) || null
    property string watchUuid: ""
    property bool watchSeen: false
    property Pane promptPane: null
    readonly property Item promptHost: promptPane === null ? root : promptPane
    // The corner the scrim rounds to: the hosting Pane's container corner,
    // or none over the body, a square part of its page.
    readonly property real promptCorner: promptPane === null ? 0 : promptPane.cornerRadius
    // The room the host gives the body's first view: its window's height
    // unless the host names its cap (FirstView `cap`).
    property alias cap: content.cap

    implicitHeight: Math.max(content.implicitHeight, nordOpen ? nordSection.dialogHeight + 2 * Theme.dialog.margin : 0, confirming ? confirm.implicitHeight + 2 * Theme.dialog.margin : 0,
        prompting ? prompt.implicitHeight + 2 * Theme.dialog.margin : 0)

    // Qt starts Tab traversal at the window's first stop from a body
    // that is not itself a Tab stop; move from this section explicitly.
    Keys.onTabPressed: event => {
        nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason);
        event.accepted = true;
    }
    function open() {
        if (leaseId === "") leaseId = String(root);
        if (shell !== null && !leased) {
            leased = answered(shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: true })), "VGS could not refresh VPN profiles.") === "ok";
            refreshOnReturn = leased && expanded && !Window.active;
        }
    }
    function close() {
        nordSection?.close(false);
        prompt.clear();
        dialogTarget = null;
        watchUuid = "";
        refreshOnReturn = false;
        if (!leased || shell === null) return;
        shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: false }));
        leased = false;
    }
    Component.onDestruction: close()
    // Window.active follows the containing window's activation. Read the
    // editor's saved metadata on return; the empty refresh preserves every
    // learned failure and the prompt's typed retry text.
    // https://doc.qt.io/qt-6/qml-qtquick-window.html#active-attached-prop
    Window.onActiveChanged: {
        if (!expanded || !leased || shell === null) return;
        if (!Window.active) refreshOnReturn = true;
        else if (refreshOnReturn) {
            refreshOnReturn = false;
            answered(shell.ipc.call("refresh", ""), "VGS could not refresh VPN profiles.");
        }
    }

    function answered(reply, refusal) {
        localProblem = reply === "ok" || reply === "satisfied" ? "" : reply === "busy" ? "A VPN change is still in progress." : refusal;
        if (reply !== "ok" && reply !== "satisfied" && reply !== "busy") console.warn("vpn: " + reply);
        return reply;
    }
    function act(kind, uuid, refusal) {
        return answered(shell.ipc.call("action", JSON.stringify({ kind: kind, id: uuid })), refusal);
    }
    // A switch press: a profile that reads Needs password asks for it,
    // and a connect is followed so its end can ask.
    function toggle(row, wanted) {
        if (wanted && passwordRow(row.uuid) !== null) {
            askPassword(row);
            return;
        }
        // Set before the call: the service publishes the change in flight
        // and PluginStatus.set records it at once, so the body reads it
        // connecting before the reply returns.
        if (wanted) follow(row.uuid);
        if (act(wanted ? "profile-up" : "profile-down", row.uuid, "This VPN profile cannot change now.") !== "ok") watchUuid = "";
    }
    // Reconnect is a connect under the block. The connect it starts hides
    // it in the same turn, so a keyboard press hands the focus to the
    // profile's switch, which stays in the row while it connects.
    function reconnect(row, keyed) {
        toggle(row, true);
        if (keyed) focusSwitch(row.uuid);
    }
    function follow(uuid) {
        watchUuid = uuid;
        watchSeen = false;
    }

    // An open prompt keeps its profile: retargeting it would hand the typed
    // password to another server. The other profile still reads Needs
    // password, and its switch asks once this prompt closes.
    function askPassword(row) {
        if (!openDialog("password", row)) return;
        localProblem = "";
        Qt.callLater(() => { if (root.prompting) prompt.takeFocus(); });
    }
    function openDialog(kind, row) {
        if (dialogTarget !== null && (dialogTarget.kind !== kind || dialogTarget.uuid !== row.uuid)) return false;
        dialogTarget = { kind: kind, uuid: row.uuid, name: row.name };
        return true;
    }
    function passwordRow(uuid) {
        const row = profiles.rows.find(candidate => candidate.uuid === uuid);
        return row !== undefined && Logic.rowView(row, profiles, shell === null ? [] : shell.requirements.missing, killOn, held).key === "needs-password" ? row : null;
    }
    function closePrompt(uuid) {
        prompt.clear();
        dialogTarget = null;
        Qt.callLater(() => root.focusSwitch(uuid));
    }
    function passwordAnswered(uuid, reply) {
        if (answered(reply, "VGS could not connect this profile.") !== "ok") watchUuid = "";
        closePrompt(uuid);
    }
    function focusSwitch(uuid) {
        const row = list === null ? null : list.rowFor(uuid);
        if (row !== null) row.switchAction.forceActiveFocus(Qt.TabFocusReason);
    }
    // An opened profile asks for its address; the row shows no reply.
    function readAddress(uuid) {
        const reply = shell.ipc.call("action", JSON.stringify({ kind: "profile-details", id: uuid }));
        if (reply !== "ok") console.warn("vpn: " + reply);
    }
    function importFile() {
        answered(shell.ipc.call("import", ""), "VGS could not open the import window.");
    }
    function editor(kind, uuid) {
        const plan = Logic.editorArgv(kind, uuid, profiles);
        if (plan.refusal) {
            answered(plan.refusal, "This VPN profile is no longer available.");
            return;
        }
        // The run capability takes argv and hands the editor over detached.
        // VGS reads no output and the service's next scan reads its changes.
        const missing = shell.requirements.missing.includes("nm-connection-editor");
        const reply = answered(missing ? shell.requirements.offer(["nm-connection-editor"]) : shell.run.detached(plan.argv),
            "VGS could not open the connection editor.");
        // Forget the edited profile's learned failures at handoff, so a
        // destroyed pane cannot leave them cached after the editor saves.
        if (!missing && reply === "ok" && kind === "edit")
            answered(shell.ipc.call("refresh", uuid), "VGS could not refresh VPN profiles.");
    }

    function askRemove(row) {
        if (!openDialog("remove", row)) return;
        localProblem = "";
        Qt.callLater(() => { if (root.confirming) confirm.takeFocus(); });
    }
    function cancelRemove() {
        const uuid = confirmTarget === null ? "" : confirmTarget.uuid;
        dialogTarget = null;
        Qt.callLater(() => root.focusRemove(uuid));
    }
    function acceptRemove() {
        const target = confirmTarget;
        dialogTarget = null;
        if (act("profile-remove", target.uuid, "VGS could not remove this profile.") === "ok") {
            removingUuid = target.uuid;
            removingIndex = profileRows.findIndex(row => row.uuid === target.uuid);
        }
        Qt.callLater(() => root.focusRemove(target.uuid));
    }
    function focusRemove(uuid) {
        const row = list === null ? null : list.rowFor(uuid);
        if (row !== null) row.removeAction.forceActiveFocus(Qt.TabFocusReason);
    }
    // The removed profile left the list: focus its neighbour.
    function removed() {
        const index = removingIndex;
        removingUuid = "";
        removingIndex = -1;
        Qt.callLater(() => {
            const next = root.list === null ? null : root.list.rowAt(Math.min(index, root.profileRows.length - 1));
            if (next !== null) next.focusItem.forceActiveFocus(Qt.TabFocusReason);
            // The empty state's own action is the first Tab stop after it
            // (tst_vpn_views.qml test_last_removal_focuses_import, 2026-10-20).
            else if (empty.visible) empty.nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason);
            else importAction.forceActiveFocus(Qt.TabFocusReason);
        });
    }
    onProfilesChanged: {
        followed();
        // A prompt whose profile left the list, or no longer reads Needs
        // password, has nothing left to ask.
        if (promptTarget !== null) {
            if (passwordRow(promptTarget.uuid) === null) closePrompt(promptTarget.uuid);
        }
        if (removingUuid === "") return;
        // `profileRows` still held the old rows in this handler
        // (tst_vpn_views.qml test_removal_moves_the_focus, 2026-10-20).
        if (!profiles.rows.some(row => row.uuid === removingUuid)) removed();
        // A removal that failed leaves its problem line and the profile.
        else if (profiles.action === null && profiles.problem !== "") { removingUuid = ""; removingIndex = -1; }
    }

    // The followed connect: seen connecting, then ended. An end at Needs
    // password opens the prompt.
    function followed() {
        if (watchUuid === "") return;
        const row = profiles.rows.find(candidate => candidate.uuid === watchUuid);
        if (row === undefined) {
            watchUuid = "";
            return;
        }
        if (Logic.motion(row, profiles.action) === "connecting") {
            watchSeen = true;
            return;
        }
        if (!watchSeen) return;
        watchUuid = "";
        if (passwordRow(row.uuid) !== null) askPassword(row);
    }

    Component {
        id: profileList
        ProfileList {}
    }
    component ProfileList: Item {
        id: listRoot
        width: parent.width
        implicitHeight: rows.implicitHeight
        function rowAt(index) { return index < 0 ? null : repeater.itemAt(index); }
        // A focus move to a row not built yet builds it (FirstView ensure);
        // a binding reads only a built row (`builtRow`).
        function rowFor(uuid) {
            const index = root.profileRows.findIndex(row => row.uuid === uuid);
            return index === -1 ? null : content.ensure(repeater, index);
        }
        function builtRow(uuid) {
            for (let i = 0; i < repeater.count; i++) if (repeater.itemAt(i).modelData.uuid === uuid) return repeater.itemAt(i);
            return null;
        }
        Connections {
            target: root
            function onProfileRowsChanged() { profileCursor.rebuilt(); }
        }
        // Beside the rows' column: a positioner would lay the plate out
        // as a row.
        ListCursor { id: profileCursor }
        Column {
            id: rows
            width: listRoot.width
            FirstView.Rows {
                id: repeater
                values: root.profileRows
                objectProp: "uuid"
                ProfileRow {
                    id: profileRow
                    width: rows.width
                    cursor: profileCursor
                    profiles: root.profiles
                    missingRequirements: root.shell === null ? [] : root.shell.requirements.missing
                    killOn: root.killOn
                    held: root.held
                    paused: root.paused
                    check: root.leakCheck
                    removable: root.expanded
                    onDetailsOpened: root.readAddress(modelData.uuid)
                    onToggleRequested: wanted => root.toggle(modelData, wanted)
                    onReconnectRequested: keyed => root.reconnect(modelData, keyed)
                    onCheckRequested: root.act("profile-check", modelData.uuid, "VGS could not check this VPN profile.")
                    onRemoveRequested: root.askRemove(modelData)
                    onEditRequested: root.editor("edit", modelData.uuid)
                    onInstallRequested: requirement => root.answered(root.shell.requirements.offer([requirement]), "VGS could not open the plugin install notice.")
                }
            }
        }
    }

    // The profiles and sections that fill the first view build before the
    // first frame; the rest build behind it.
    FirstView {
        id: content
        width: root.width
        enabled: !root.confirming && !root.prompting && !root.nordOpen
        spacing: Theme.stack.group
        // While the kill switch holds the block for a dropped profile, the
        // danger notice says so first (VpnLogic.blockedNotice), above the
        // problem line. Turn VPN off is the profile's own disconnect, as
        // its switch is. A keyboard press hands the focus to the profile's
        // switch, since the notice hides once the change starts.
        Callout {
            id: blocked
            objectName: "vpn-blocked"
            visible: root.notice !== null && root.listed
            tone: "danger"
            text: root.notice === null ? "" : root.notice.text
            linkText: root.held !== "" ? "Turn VPN off" : ""
            onActivated: {
                const uuid = root.held;
                const keyed = firstStop !== null && firstStop.activeFocus;
                if (root.act("profile-down", uuid, "VGS could not turn the VPN off.") === "ok" && keyed) root.focusSwitch(uuid);
            }
        }
        Callout {
            objectName: "vpn-problem"
            width: parent.width
            visible: text !== "" && !root.prompting && !root.nordOpen && root.profiles.state !== "no-answer"
            tone: "danger"
            plain: true
            text: root.localProblem !== "" ? root.localProblem : root.profiles.problem
        }
        EmptyState {
            id: empty
            objectName: "vpn-empty"
            width: parent.width
            visible: root.expanded && root.profiles.state !== "reading" && !root.listed
            iconName: root.answering ? "shield" : "shield-off"
            text: root.profiles.state === "missing" ? "NetworkManager is not installed, so VGS cannot show VPN profiles."
                : root.profiles.state === "not-running" ? "NetworkManager is not running, so VGS cannot show VPN profiles."
                : root.profiles.state === "no-answer" ? "NetworkManager did not answer."
                : "No VPN profiles yet. Import a WireGuard or OpenVPN file, or add one in the connection editor. The VPN icon shows in the bar when you have a profile."
            actionText: root.answering ? "Import a VPN file" : ""
            onActivated: root.importFile()
        }
        Button {
            objectName: "vpn-editor-add-empty"
            visible: empty.visible && root.answering
            anchors.horizontalCenter: parent.horizontalCenter
            variant: "secondary"
            text: "Add with connection editor"
            onClicked: root.editor("create", "")
        }
        Section {
            objectName: "vpn-profiles"
            width: parent.width
            visible: root.expanded && root.listed
            title: "Profiles"
            infoTitle: "What VGS can connect"
            info: "Use Add with connection editor or Edit in connection editor to create or change a profile.\nImport WireGuard .conf files or OpenVPN .ovpn files. OpenVPN needs its NetworkManager plugin.\nWireGuard needs saved keys. Other VPN types need their plugin and saved sign-in details.\nOpenVPN, L2TP, PPTP, SSTP and Fortinet SSL can ask for one password.\nUse the provider's app for OpenConnect, web sign-in, codes, smart cards or certificate passwords.\nDetails shows the type, server and tunnel address. Connected WireGuard profiles also show a public address and leak check.\nRemove deletes saved secrets. It keeps key and certificate files."
            description: root.profiles.count > root.profileRows.length
                ? "Showing " + root.profileRows.length + " of " + root.profiles.count + " profiles." : ""
            Loader {
                id: paneList
                width: parent.width
                active: root.expanded
                sourceComponent: profileList
            }
        }
        // A capped flyout can scroll the profile list even with collapsed
        // rows. Keep location and protection in sight before that list.
        Item {
            id: flyoutStatus
            width: parent.width
            height: locationAndProtection.implicitHeight
            visible: locationAndProtection.inFlyout
        }
        Loader {
            id: flyoutList
            width: parent.width
            visible: root.listed
            active: !root.expanded
            sourceComponent: profileList
        }
        Flow {
            width: parent.width
            visible: root.listed
            spacing: Theme.stack.inline
            Button {
                id: importAction
                objectName: "vpn-import"
                variant: "secondary"
                text: "Import a VPN file"
                onClicked: root.importFile()
            }
            Button {
                objectName: "vpn-editor-add"
                visible: root.expanded
                variant: "secondary"
                text: "Add with connection editor"
                onClicked: root.editor("create", "")
            }
        }
        // Let SectionHeader follow the Settings column back to the action
        // row. A plain Item makes the heading look like the start of a page.
        Column {
            id: usualStatus
            width: parent.width
            visible: !locationAndProtection.inFlyout && (locationAndProtection.showNord || locationAndProtection.showProtection)

            Column {
                id: locationAndProtection
                readonly property bool showNord: root.listed && root.nordSection !== null
                    && (root.expanded || root.nordOpen || root.nordSection.profile.uuid !== "" || root.nordSection.profile.problem !== "")
                readonly property bool showProtection: root.listed && killSwitch.view.shown
                readonly property bool inFlyout: !root.expanded && showNord
                parent: inFlyout ? flyoutStatus : usualStatus
                width: parent.width
                spacing: content.spacing

                Loader {
                    id: nordLoader
                    property bool loadedOnce: false
                    width: parent.width
                    // The empty and NetworkManager-error pages have no NordVPN
                    // controls to show. Build them when profiles become available.
                    // SectionHeader looks through the Loader to the same column.
                    // Keep the section after its first load so hiding it can
                    // close an open picker before the Loader clears its context.
                    // Qt 6.12.1 QQuickLoader::setActive clears before hiding.
                    active: root.listed || loadedOnce
                    onLoaded: loadedOnce = true
                    visible: locationAndProtection.showNord
                    sourceComponent: NordSection {
                        showProfile: root.expanded
                        shell: root.shell
                        requestProblem: root.localProblem
                        overlayHost: root.promptHost
                        overlayCorner: root.promptCorner
                        onReplied: (reply, refusal) => root.answered(reply, refusal)
                    }
                }
                KillSwitch {
                    id: killSwitch
                    visible: locationAndProtection.showProtection
                    shell: root.shell
                    profiles: root.profiles
                    onReplied: (reply, refusal) => root.answered(reply, refusal)
                }
            }
        }
        FirstView.Block {
            visible: root.expanded && root.listed
            AutoConnect {
                shell: root.shell
                onReplied: (reply, refusal) => root.answered(reply, refusal)
            }
        }
        FirstView.Block {
            visible: root.expanded && root.answering
        Section {
            objectName: "vpn-updates"
            width: parent.width
            title: "Updates"
            Field {
                width: parent.width
                label: "Check every"
                info: "This interval applies while VPN Settings and the VPN flyout are closed."
                inline: true
                Select {
                    objectName: "vpn-poll"
                    model: root.pollChoices.map(seconds => seconds + " s")
                    currentIndex: root.shell === null ? 1 : root.pollChoices.indexOf(root.shell.settings.pollSeconds)
                    onActivated: index => {
                        root.answered(root.shell.configure.set("pollSeconds", root.pollChoices[index]), "VGS could not save this setting.");
                        currentIndex = Qt.binding(() => root.shell === null ? 1 : root.pollChoices.indexOf(root.shell.settings.pollSeconds));
                    }
                }
            }
        }
        }
    }

    // The scrim takes each press, hover and wheel over the body; a press on
    // it keeps the question open. The dialog stands beside the profile it
    // asks about, inside the body.
    Scrim {
        visible: root.confirming
        onClicked: confirm.takeFocus()
    }
    Dialog {
        id: confirm
        objectName: "vpn-remove-confirm"
        z: 1
        visible: root.confirming
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, root.width)
        readonly property real anchorY: {
            const row = root.confirming && root.list !== null ? root.list.builtRow(root.confirmTarget.uuid) : null;
            return row === null ? root.height / 2 : row.mapToItem(root, 0, row.height / 2).y;
        }
        y: Math.max(0, Math.min(root.height - height, anchorY - height / 2))
        title: root.confirmTarget === null ? "" : "Remove " + root.confirmTarget.name + "?"
        message: "NetworkManager deletes this profile with the passwords and keys saved in it. Key and certificate files that the profile uses stay on this computer. You cannot undo this."
        actions: [{ label: "Cancel", role: "cancel", focused: true }, { label: "Remove", role: "accept", variant: "danger" }]
        onAccepted: root.acceptRemove()
        onRejected: root.cancelRemove()
    }

    // As the remove confirmation's, over the prompt's host. Over a Pane
    // the scrim rounds to the Pane's container corner, so it darkens
    // nothing outside the card in the transparent popup. Both items join
    // the host in no set order, so the dialog's `z` keeps it above.
    Scrim {
        visible: root.prompting
        parent: root.promptHost
        radius: root.promptCorner
        onClicked: prompt.takeFocus()
    }
    ConnectPrompt {
        id: prompt
        parent: root.promptHost
        z: 1
        visible: root.prompting
        target: root.promptTarget
        retry: root.promptRow !== null && root.promptRow.failure === "password-tried"
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, parent.width)
        readonly property real anchorY: {
            const row = root.prompting && root.promptPane === null && root.list !== null ? root.list.builtRow(root.promptTarget.uuid) : null;
            return row === null ? parent.height / 2 : row.mapToItem(root, 0, row.height / 2).y;
        }
        y: Math.max(0, Math.min(parent.height - height, anchorY - height / 2))
        onSubmitting: uuid => root.follow(uuid)
        onSubmitted: (uuid, reply) => root.passwordAnswered(uuid, reply)
        onCanceled: uuid => root.closePrompt(uuid)
    }
}
