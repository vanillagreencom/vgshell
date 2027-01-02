import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "VpnLogic.js" as Logic

// The profile list the flyout and System Settings share, from the
// `profiles` value the service publishes. The flyout (`expanded` false)
// draws notices, profiles, Import a VPN file and the kill switch. It draws no
// empty or NetworkManager-absent state, since the bar icon that opens it
// hides in both. System Settings adds the Profiles heading with what VGS
// can connect, Remove profile in each expanded profile, the import hint,
// the empty and NetworkManager-absent states, Connect automatically
// (AutoConnect) while a profile is listed, and the Bar icon section while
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
    property var failedSave: null
    readonly property var profiles: shell === null || !shell.status.values.profiles
        ? Logic.compose(Logic.emptyProfiles("reading"), {}, {}, {}, null, "") : shell.status.values.profiles
    readonly property var profileRows: profiles.rows
    // The last leak check the service published (LeakCheck), or null.
    readonly property var leakCheck: shell === null || !shell.status.values.leakCheck ? null : shell.status.values.leakCheck
    readonly property var killState: shell === null ? null : shell.status.values.killSwitchState
    readonly property string killIntent: killState === null || killState === undefined ? "" : [killState.mode, killState.meantOn, killState.status?.profile, killState.status?.state].join("/")
    onKillIntentChanged: if (killOn || killState?.status?.state === "holding") release.result = null
    readonly property bool killOn: Logic.killSwitchOn(killState)
    // The blocked-traffic notice (VpnLogic.blockedNotice) and the profile
    // it names, which its row and the flyout header read as dropped.
    readonly property var notice: Logic.blockedNotice(shell === null ? null : shell.status.values.killSwitchState, profiles)
    readonly property string held: notice === null ? "" : notice.uuid
    readonly property string paused: shell === null ? "" : Logic.pausedProfile(shell.status.values.killSwitchState)
    readonly property bool answering: profiles.state === "available"
    onAnsweringChanged: localProblem = ""
    readonly property string calloutProblem: localProblem === "" ? profiles.problem
        : !answering && profiles.problem !== "" ? profiles.problem + "\n" + localProblem : localProblem
    readonly property bool listed: answering && profileRows.length > 0
    readonly property var pollChoices: [10, 30, 60]
    readonly property Item list: expanded ? paneList.item : flyoutList.item
    readonly property Item initialFocus: problem.retry ? problem.firstStop : list !== null && list.rowAt(0) !== null ? list.rowAt(0).focusItem : release.focusItem.visible ? release.focusItem : root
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
    property real cap: Window.window !== null && Window.window.height > 0 ? Window.window.height : Infinity

    implicitHeight: Math.max(content.implicitHeight, confirming ? confirm.implicitHeight + 2 * Theme.dialog.margin : 0,
        prompting ? prompt.implicitHeight + 2 * Theme.dialog.margin : 0, release.asking ? release.dialogHeight : 0)

    // Qt starts Tab traversal at the window's first stop from a body
    // that is not itself a Tab stop; move from this section explicitly.
    Keys.onTabPressed: event => {
        nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason);
        event.accepted = true;
    }
    function open() {
        if (leaseId === "") leaseId = String(root);
        if (shell !== null && !leased) {
            leased = profileAnswer(shell.ipc.call("lease", JSON.stringify({ id: leaseId, open: true })), "refresh") === "ok";
            refreshOnReturn = leased && expanded && !Window.active;
        }
    }
    function close() {
        release.clear();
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
            profileAnswer(shell.ipc.call("refresh", ""), "refresh");
        }
    }

    function openDelaySettingsFile() {
        const save = failedSave;
        if (!save?.action) return;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }
    function answered(reply, refusal) {
        localProblem = reply === "ok" || reply === "satisfied" ? "" : reply === "busy" ? "Wait for the current VPN change to finish, then try again." : refusal;
        if (reply !== "ok" && reply !== "satisfied" && reply !== "busy") console.warn("vpn: " + reply);
        return reply;
    }
    function profileAnswer(reply, kind, uuid) {
        if (reply === "ok" || reply === "satisfied") localProblem = "";
        else {
            localProblem = Logic.profileRefusal(reply, kind, profiles, uuid, shell.requirements.missing, expanded);
            if (/^refused: profile=(?:absent|state|type|unavailable|network-sign-in|unsupported|sign-in|plugin-needed|reading|no-answer|connecting|disconnecting|removing|kill-switch)$/.test(reply))
                console.warn("vpn: " + reply);
            else if (reply !== "busy") console.warn("vpn: operation=" + kind + " completion=refused");
        }
        return reply;
    }
    function act(kind, uuid) {
        return profileAnswer(shell.ipc.call("action", JSON.stringify({ kind: kind, id: uuid })), kind, uuid);
    }
    // A switch press: a profile that reads Needs password asks for it,
    // and a connect is followed so its end can ask.
    function disconnect(uuid, source) {
        const change = () => root.act("profile-down", uuid);
        if (Logic.disconnectCanRelease(killState, uuid))
            release.ask("Turn off the VPN?", "Turn off", change, () => root.focusSwitch(uuid), source);
        else change();
    }
    function toggle(row, wanted) {
        if (!wanted) {
            disconnect(row.uuid, list.rowFor(row.uuid).switchAction);
            return;
        }
        if (wanted && passwordRow(row.uuid) !== null) {
            askPassword(row);
            return;
        }
        // Set before the call: the service publishes the change in flight
        // and PluginStatus.set records it at once, so the body reads it
        // connecting before the reply returns.
        follow(row.uuid);
        if (act("profile-up", row.uuid) !== "ok") watchUuid = "";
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
        if (release.asking) return false;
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
        if (profileAnswer(reply, "password", uuid) !== "ok") watchUuid = "";
        closePrompt(uuid);
    }
    function focusSwitch(uuid) {
        const row = list === null ? null : list.rowFor(uuid);
        if (row !== null) row.switchAction.forceActiveFocus(Qt.TabFocusReason);
    }
    // Opening a profile asks for its address without starting a change.
    function readAddress(uuid) {
        const reply = shell.ipc.call("action", JSON.stringify({ kind: "profile-details", id: uuid }));
        if (reply !== "ok") profileAnswer(reply, "profile-details", uuid);
    }
    function importFile() {
        profileAnswer(shell.ipc.call("import", ""), "import");
    }
    function editor(kind, uuid) {
        const plan = Logic.editorArgv(kind, uuid, profiles);
        if (plan.refusal) {
            profileAnswer(plan.refusal, "edit", uuid);
            return;
        }
        // The run capability takes argv and hands the editor over detached.
        // VGS reads no output and the service's next scan reads its changes.
        const missing = shell.requirements.missing.includes("nm-connection-editor");
        const reply = profileAnswer(missing ? shell.requirements.offer(["nm-connection-editor"]) : shell.run.detached(plan.argv), "edit", uuid);
        // Forget the edited profile's learned failures at handoff, so a
        // destroyed pane cannot leave them cached after the editor saves.
        if (!missing && reply === "ok" && kind === "edit")
            profileAnswer(shell.ipc.call("refresh", uuid), "refresh");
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
        if (act("profile-remove", target.uuid) === "ok") {
            removingUuid = target.uuid;
            removingIndex = profileRows.findIndex(row => row.uuid === target.uuid);
        }
        Qt.callLater(() => root.focusRemove(target.uuid));
    }
    function focusRemove(uuid) {
        const row = list === null ? null : list.rowFor(uuid);
        if (row !== null) (row.removeAction ?? row.focusItem).forceActiveFocus(Qt.TabFocusReason);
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
                    onCheckRequested: root.act("profile-check", modelData.uuid)
                    onRemoveRequested: root.askRemove(modelData)
                    onEditRequested: root.editor("edit", modelData.uuid)
                    onInstallRequested: requirement => root.profileAnswer(root.shell.requirements.offer([requirement]), "install")
                }
            }
        }
    }

    // The profiles and sections that fill the first view build before the
    // first frame; the rest build behind it.
    FirstView {
        id: content
        width: root.width
        // The fitted flyout's cap includes its title, status and footer.
        // The row list only needs to fill the space left for the body.
        cap: root.promptPane === null ? root.cap : Math.min(root.cap, root.promptPane.bodyRoom)
        enabled: !root.confirming && !root.prompting && !release.asking
        spacing: Theme.stack.group
        // While the kill switch holds the block for a dropped profile, the
        // danger notice says so first (VpnLogic.blockedNotice), above the
        // problem line. Turn VPN off is the profile's own disconnect, as
        // its switch is. A keyboard press hands the focus to the profile's
        // switch, since the notice hides once the change starts.
        Callout {
            id: blocked
            objectName: "vpn-blocked"
            visible: root.notice !== null
            tone: "danger"
            text: root.notice === null ? "" : root.notice.text
            linkText: root.held !== "" ? "Turn VPN off" : ""
            onActivated: {
                const uuid = root.held;
                if (uuid !== "") root.disconnect(uuid, blocked.firstStop);
            }
        }
        Callout {
            id: problem
            objectName: "vpn-problem"
            width: parent.width
            visible: text !== "" && !root.prompting
            tone: retry ? "warning" : "danger"
            readonly property bool retry: root.expanded && root.profiles.state === "no-answer"
            plain: !retry
            title: retry && root.calloutProblem !== "" ? "NetworkManager did not answer." : ""
            text: retry && root.calloutProblem === "" ? "NetworkManager did not answer." : root.calloutProblem
            linkText: retry ? "Try again" : ""
            onActivated: root.profileAnswer(root.shell.ipc.call("refresh", ""), "refresh")
        }
        EmptyState {
            id: empty
            objectName: "vpn-empty"
            width: parent.width
            visible: root.expanded && !["reading", "no-answer"].includes(root.profiles.state) && !root.listed
            iconName: root.answering ? "shield" : "shield-off"
            text: root.profiles.state === "missing" ? "To use a VPN, install NetworkManager."
                : root.profiles.state === "not-running" ? "To use a VPN, start NetworkManager."
                : "No VPN yet."
            actionText: root.answering ? "Import a VPN file" : ""
            onActivated: root.importFile()
        }
        Button {
            objectName: "vpn-editor-add-empty"
            visible: empty.visible && root.answering
            anchors.horizontalCenter: parent.horizontalCenter
            variant: "secondary"
            text: "Add a VPN by hand"
            onClicked: root.editor("create", "")
        }
        Section {
            objectName: "vpn-profiles"
            width: parent.width
            visible: root.expanded && root.listed
            title: "Your VPNs"
            infoTitle: "Which VPNs work"
            info: "WireGuard (.conf) and OpenVPN (.ovpn) files can be imported. A VPN that needs a website, a code or a smart card to sign in works only in the app of its provider."
            description: root.profiles.count > root.profileRows.length
                ? "Showing " + root.profileRows.length + " of " + root.profiles.count + " VPNs." : ""
            Loader {
                id: paneList
                width: parent.width
                active: root.expanded
                sourceComponent: profileList
            }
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
                text: "Add a VPN by hand"
                onClicked: root.editor("create", "")
            }
        }
        KillSwitch {
            id: switchRow
            visible: view.shown && (root.listed || root.killOn || view.tone === "danger")
            shell: root.shell
            profiles: root.profiles
            onOffRequested: source => release.askOff(source)
            onReplied: (reply, refusal) => root.answered(reply, refusal)
        }
        KillSwitchOff {
            id: release
            width: parent.width
            host: root.promptHost
            corner: root.promptCorner
            system: root.shell?.system
            observedBlock: root.killOn || root.killState?.status?.state === "holding"
            // A working switch already offers the same confirmed release.
            showButton: !switchRow.visible || !switchRow.view.switchOn || switchRow.view.reason !== "" || switchRow.view.tone === "danger"
        }
        FirstView.Block {
            visible: root.expanded && (root.listed || (root.shell !== null
                && (root.shell.settings.autoConnect !== "" || root.shell.settings.trustedNetworks.length > 0)))
            AutoConnect {
                id: automatic
                shell: root.shell
                onReplied: (reply, refusal) => {
                    root.localProblem = automatic.failedSave !== null || reply === "ok" || reply === "satisfied" ? "" : refusal;
                }
            }
        }
        FirstView.Block {
            visible: root.expanded
        Section {
            objectName: "vpn-updates"
            width: parent.width
            title: "Bar icon"
            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    label: "Delay"
                    hint: root.failedSave?.message || ""
                    hintTone: "warning"
                    hintLink: root.failedSave?.action || ""
                    onHintLinkActivated: root.openDelaySettingsFile()
                    info: "The icon in the bar shows a change after this time at the latest"
                    inline: true
                    Select {
                        objectName: "vpn-poll"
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
        message: "Its saved passwords and keys are deleted too. Files with keys or certificates stay. You cannot undo this."
            + (root.confirmTarget !== null && Logic.disconnectCanRelease(root.killState, root.confirmTarget.uuid) ? "\n" + release.warning : "")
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
