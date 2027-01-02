import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import qs.Commons
import "Appearance.js" as Appearance
import "NotificationLogic.js" as Logic

// The service owns notification objects, rows, clocks and persistent state.
// Per-screen stacks only draw those rows. The core releases registrations
// with the plugin, so views do not own server state or registration teardown.
Item {
    id: root

    property var shell: null
    // A normal toast's lifetime floor, from the `duration` setting in
    // seconds; the manifest's default and the schema's bounds make it a
    // number from 2 to 30.
    readonly property int normalLifetime: shell === null ? 0 : shell.settings.duration * 1000
    // Where every screen's stack and the inbox SUPER+N opens sit, the
    // `placement` setting, which the core reads too to place that inbox
    // (NotificationLogic.placementEdges); the bell's inbox sits under the
    // bell's bar section (Widget.qml).
    readonly property string placement: shell === null ? "" : shell.settings.placement
    onPlacementChanged: {
        const edges = Logic.placementEdges(placement);
        if (shell !== null && edges.error !== "") console.error("notifications: " + edges.error);
    }
    // The boxes bar widgets draw below their bar, such as Jarvis's reply
    // card under its J, which a top stack stands clear of (Stack.qml).
    readonly property var barCovers: shell === null ? [] : shell.layers.barCovers
    // Whether notifications take glass, as the Glass page's Notifications
    // row decides: every toast's motion and the timers below follow it.
    readonly property bool glassOn: Theme.glassFor("notifications").on
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "notifications", clear: Appearance.CLEAR })
    property bool registered: false
    property var layerRelease: null
    readonly property string rowNamePrefix: shell === null ? "" : "vgs-notification:" + shell.manifest.id + ":"

    // The rows every screen's stack draws, newest toast first, then the
    // panel's rows: key, originalId, app, appIcon, summary, body, image,
    // desktopEntry, urgency, expireTimeout, timestamp, origin (live, restored
    // or panel) and leaving (empty, or why the row is going). A live row
    // draws the sender's own images; a restored or panel row draws the copies.
    property alias rows: rowModel
    ListModel { id: rowModel }

    // xdph v1.4.1 (src/portals/Screencopy.cpp) gives each share this
    // media.name, as bin/vgshell-share-picker reads it. Track non-audio
    // nodes for their lifetime, including pauses between video frames.
    // PwNode exposes properties when bound (Quickshell 0.3.1,
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/PwNode/).
    property var videoNodes: []
    readonly property bool screenShared: videoNodes.some(node => {
        if (node === null || !node.ready) return false;
        const props = node.properties;
        const name = props && props["media.name"];
        return typeof name === "string" && name.startsWith("xdph-streaming-");
    })
    PwObjectTracker { objects: root.videoNodes }
    Connections {
        target: Pipewire.nodes
        // Rebinding during a removal dispatch can invalidate the registry.
        function onValuesChanged() { Qt.callLater(root.refreshVideoNodes); }
    }
    Component.onCompleted: refreshVideoNodes()
    function refreshVideoNodes() {
        videoNodes = Pipewire.nodes.values.filter(node => node !== null && node.audio === null);
    }

    onScreenSharedChanged: {
        if (!screenShared) return;
        noActionClock.stop();
        rowNotice = null;
        refusalCaption = "";
        // Expire into history, preserving the sender's actions. Drop any
        // exit animation too, so a short share cannot reveal an old card.
        for (const key of Object.keys(exits)) removeRow(key);
        for (const key of rowKeys(() => true)) leave(key, "expire");
    }

    // key -> { notification, links }: the notification objects the service
    // holds, kept out of the model, since a model role holding an object the
    // server destroys dangles: each live toast's, and after it leaves the one
    // its history entry can still open (NotificationLogic.heldAfterLeave),
    // until that entry goes, its sender closes it, the user dismisses it
    // or the user invokes a nonresident action.
    // At most one per stored entry, so the history's limit bounds them.
    // `links` are the [signal, handler] pairs connected to it, disconnected
    // when the service lets go of it.
    property var held: ({})
    // The key whose action choose() is invoking. Quickshell 0.3.1's
    // NotificationAction.invoke() dismisses a notification that is not
    // resident (reference: NotificationAction), and does so before it
    // returns, emitting its closed signal (source read at v0.3.1-19:
    // NotificationAction::invoke in src/services/notifications/
    // notification.cpp, NotificationServer::deleteNotification in
    // server.cpp); that close is the user's action, not its sender's
    // (senderClosed).
    property string delivering: ""
    // key -> notification: silenced notifications waiting for their image
    // copies, since the sender deletes its files once told they closed; then
    // held as above.
    property var silencedRefs: ({})
    // key -> { remaining, since }: the toasts' lifetimes (NotificationLogic).
    property var clocks: ({})
    // key -> how many screens' cards the pointer is on.
    property var hovers: ({})
    // key -> the timer that removes a leaving row once its exit has played.
    property var exits: ({})
    // The messages a rule read lately (NotificationLogic.messageOf), to find
    // a second copy of one from the sender's other client; and how many
    // such copies went, by the client whose copy stayed.
    property var recentMessages: []
    property var duplicates: ({ keptDesktop: 0, keptBrowser: 0 })

    property string panelMode: ""
    readonly property bool panelOpen: panelMode !== ""
    property bool panelFocused: false
    // One temporary caption on the row whose press could not run.
    property var rowNotice: null
    onRowNoticeChanged: if (panelOpen) bumpPanel()
    // The caption of the caption-only toast the act shortcut shows when it
    // is refused and no toast of its notification is on screen, "" while
    // none shows (actOnLast). It is no row, so nothing stores, counts or
    // sounds it; noActionClock ends it, and a press that acts, a new toast
    // or the panel opening clears it, since it then answers nothing.
    property string refusalCaption: ""
    readonly property string panelSubtitle: Logic.panelSubtitle(panelMode, shownCount, store.status)
    property int shownCount: 0
    readonly property bool silenced: store.dnd
    // Whether the user chose a sound for the `notification` event, so the
    // header can say that Sound on plays none yet. `choices` is frozen and
    // bindable (vgs-plugin references/api.md, `shell.sounds`).
    readonly property bool soundChosen: shell !== null && shell.sounds.choices.notification !== ""
    onSoundChosenChanged: bumpPanel()
    property int panelRevision: 0
    onPanelRevisionChanged: publishBell()

    // The exit's and the entrance's whole length, as CardSlot.qml plays
    // them with glass or without (NotificationLogic.toastMotion).
    readonly property var toastMotion: look === null ? null : Logic.toastMotion(look.motion.duration, glassOn)
    readonly property int exitTime: toastMotion === null ? 0 : toastMotion.exit
    readonly property int enterTime: toastMotion === null ? 0 : toastMotion.enter

    // The layer exists while there is something to draw: a row or the
    // caption-only toast. A layer on screen stays while the inbox is open,
    // which the stack hides its cards under (Stack.qml). Hyprland gives the
    // keyboard to the last window when a layer holding the pointer unmaps
    // (v0.57.1 CLayerSurface::onUnmap, refocusLastWindow), so an unmap as
    // the inbox opens closes the inbox for that window before it maps; and
    // a stack built again as the inbox closes plays each card's entrance
    // again.
    readonly property bool wanted: !screenShared && look !== null && (rowModel.count > 0 || refusalCaption !== "" || (panelOpen && layerRelease !== null))
    onWantedChanged: syncLayer()

    Store {
        id: store
        onReadyChanged: root.start()
    }

    // An app's own notification sound is muted in the states in which the
    // shell plays none of its own, Do Not Disturb on or Sound off, so it
    // is quiet with the shell's and plays with it (AppSounds.qml), from its
    // first sample while WirePlumber runs the sound rule, which the service
    // installs when it starts (SoundRule.qml).
    SoundRule {
        id: soundRule
        onPhaseChanged: root.publishSoundRule()
        onProblemChanged: root.publishSoundRule()
    }
    Loader {
        id: appSounds
        active: store.ready && (store.dnd || !store.sound)
        sourceComponent: Component {
            AppSounds {
                ruleRunning: soundRule.running
                rulePhase: soundRule.phase
                ruleHeldSerials: soundRule.held
                kept: store.live.concat(store.history)
            }
        }
    }

    // One per NotificationLogic rule that keeps a workspace list.
    Variants {
        id: workspaceSources
        model: Logic.workspaceRuleIds()
        WorkspaceIcons {}
    }

    // The workspace list of the Slack rule, which the photos read too.
    readonly property var slackSource: {
        for (const source of workspaceSources.instances)
            if (source.ruleId === "slack") return source;
        return null;
    }

    SlackPhotos {
        id: slackPhotos
        workspaces: root.slackSource === null ? [] : root.slackSource.known
        listed: root.slackSource !== null && root.slackSource.listRead
        emojiEnabled: root.shell !== null && root.shell.settings.customEmoji === true
        photosEnabled: root.shell !== null && root.shell.settings.slackPhotos === true
        secretRevision: root.shell === null ? 0 : root.shell.secrets.revision
        onTokenStatesChanged: root.publishTokens()
        onWorkspacesChanged: root.publishTokens()
    }

    // The Slack token rows of the plugin's status, a `presenceList`: each
    // listed workspace's token state, its libsecret account, which the
    // Settings page's Connect and Disconnect write through the core,
    // as the probe last found them
    // (NotificationLogic.slackTokenRows). No token enters status. While the
    // probe has not answered for the list as it now stands, the rows wait
    // for its next answer. Presence stays available with photos off.
    function publishTokens() {
        if (shell === null || slackPhotos.tokenStates === null) return;
        const rows = Logic.slackTokenRows(slackPhotos.workspaces, slackPhotos.tokenStates);
        if (!rows.ok || JSON.stringify(shell.status.values.slackTokens) === JSON.stringify(rows.items)) return;
        const reply = shell.status.set("slackTokens", rows.items);
        if (!shell.status.isOk(reply)) console.error("notifications: " + reply);
    }

    function publishSoundRule() {
        if (shell === null) return;
        const value = Logic.soundRuleSetup(soundRule.phase, soundRule.problem);
        if (JSON.stringify(shell.status.values.soundRuleSetup) === JSON.stringify(value)) return;
        const reply = shell.status.set("soundRuleSetup", value);
        if (!shell.status.isOk(reply)) console.error("notifications: soundRuleSetup " + reply);
    }

    function bumpPanel() {
        panelRevision += 1;
        if (shell !== null) {
            const reply = shell.status.set("panelRevision", panelRevision);
            if (!shell.status.isOk(reply)) console.error("notifications: panelRevision " + reply);
        }
    }

    // What the bar bell shows (Widget.qml): the store's Do Not Disturb and
    // Sound, and how many notifications the Inbox lists. Everything that
    // changes one of them bumps the panel's revision.
    function publishBell() {
        if (shell === null || !registered) return;
        const value = { dnd: store.dnd, sound: store.sound, unread: panelEntries("inbox").length };
        if (JSON.stringify(shell.status.values.bell) === JSON.stringify(value)) return;
        const reply = shell.status.set("bell", value);
        if (!shell.status.isOk(reply)) console.error("notifications: bell " + reply);
    }

    // The workspace a card of `enrichment` belongs to, the one its summary
    // names or, for Slack, the one its list and photos resolve.
    function workspaceOf(enrichment) {
        return Logic.slackWorkspaceFor(enrichment, slackPhotos.workspaces, slackPhotos.teams);
    }

    // The icon file URL of a workspace a rule's sender named, or "".
    function workspaceIcon(ruleId, workspace) {
        if (workspace === "") return "";
        for (const source of workspaceSources.instances) {
            if (source.ruleId !== ruleId) continue;
            const icon = source.iconFor(workspace);
            if (icon !== "") return icon;
        }
        if (ruleId === "slack") return slackPhotos.workspaceIcon(workspace);
        return "";
    }

    function faceImages(enrichment, carriedImage, workspace) {
        return slackPhotos.faceImages(enrichment, carriedImage, workspace);
    }

    // The custom emoji lookup of a card in `workspace`, or null
    // (NotificationLogic.slackEmojiFor). It reads what the last helper run
    // left in memory and nothing else.
    function emojiFor(enrichment, workspace) {
        return Logic.slackEmojiFor(slackPhotos.emoji, enrichment, slackPhotos.workspaces, slackPhotos.teams, workspace);
    }

    // A notification arrived or changed: a workspace its rule does not yet
    // hold an icon for sends that rule's list to be read again.
    function wantWorkspace(entry) {
        const enrichment = Logic.enrich(entry.app, entry.desktopEntry, entry.appIcon, entry.summary, entry.body);
        if (enrichment === null || enrichment.workspace === "") return;
        for (const source of workspaceSources.instances)
            if (source.ruleId === enrichment.rule) source.want(enrichment.workspace);
    }

    Component {
        id: stackComponent
        Stack { service: root }
    }

    Component {
        id: exitTimer
        Timer { property string key: "" }
    }

    onShellChanged: {
        start();
        publishTokens();
        publishSoundRule();
    }

    // Registers once, when both the shell and the stored state are here, so
    // no notification arrives before the restored toasts are in place.
    function start() {
        if (shell === null || registered || !store.ready) return;
        if (look === null) {
            console.error("notifications: refused: appearance");
            return;
        }
        registered = true;
        restore();
        shell.status.set("panelRevision", panelRevision);
        shell.shortcut.register("inbox", "Notifications", () => root.togglePanel());
        shell.shortcut.register("act", "Open the newest notification", () => root.actOnLast());
        shell.shortcut.register("mark-read", "Mark all read", () => root.markRead());
        shell.ipc.handle("inbox", () => root.togglePanel());
        shell.ipc.handle("panel", () => root.showPanel("inbox"));
        shell.ipc.handle("history", () => root.showPanel("history"));
        shell.ipc.handle("close", () => { root.closePanel(); return "ok"; });
        shell.ipc.handle("mark-read", () => { root.markRead(); return "ok"; });
        shell.ipc.handle("clear-history", () => { root.clearHistoryPanel(); return "ok"; });
        shell.ipc.handle("panel-opened", mode => { root.panelOpened(mode); return "ok"; });
        shell.ipc.handle("panel-closed", () => { root.panelClosed(); return "ok"; });
        shell.ipc.handle("panel-focused", arg => { root.panelFocused = arg === "on"; root.settle(); return "ok"; });
        shell.ipc.handle("panel-state", () => JSON.stringify(root.panelSnapshot()));
        shell.ipc.handle("hover", arg => root.hoverFromPanel(arg));
        shell.ipc.handle("choose", arg => root.chooseFromPanel(arg));
        shell.ipc.handle("silence", arg => {
            const judged = Logic.switchArgument(arg, store.dnd);
            if (!judged.ok) return "refused: silence=" + JSON.stringify(arg) + " want=on|off|toggle";
            store.setDnd(judged.on);
            return store.dnd ? "on" : "off";
        });
        shell.ipc.handle("sound", arg => {
            const judged = Logic.switchArgument(arg, store.sound);
            if (!judged.ok) return "refused: sound=" + JSON.stringify(arg) + " want=on|off|toggle";
            store.setSound(judged.on);
            return store.sound ? "on" : "off";
        });
        shell.ipc.handle("dismiss-all", () => root.dismissAll() === 0 ? "none" : "ok");
        shell.ipc.handle("dismiss-latest", () => root.onLatest(key => root.leave(key, "dismiss")));
        shell.ipc.handle("invoke-latest", () => root.onLatest(key => root.choose(key, "open", false)));
        shell.ipc.handle("status", () => root.status());
        shell.notifications.subscribe(n => n.lastGeneration ? root.reconnect(n) : root.receive(n));
        const tracked = shell.notifications.tracked;
        if (tracked !== null)
            for (const n of Array.from(tracked.values)) reconnect(n);
        publishBell();
    }

    function syncLayer() {
        if (shell === null || !registered) return;
        if (wanted && layerRelease === null) {
            try {
                layerRelease = shell.layers.show(stackComponent);
            } catch (e) {
                console.error("notifications: layer refused: " + e.message);
            }
        } else if (!wanted && layerRelease !== null) {
            const release = layerRelease;
            layerRelease = null;
            release();
        }
    }


    function indexOf(key) {
        for (let i = 0; i < rowModel.count; i++)
            if (rowModel.get(i).key === key) return i;
        return -1;
    }

    function rowKeys(pick) {
        const out = [];
        for (let i = 0; i < rowModel.count; i++) {
            const row = rowModel.get(i);
            if (row.leaving === "" && pick(row)) out.push(row.key);
        }
        return out;
    }

    function dismissAll() {
        const keys = rowKeys(() => true);
        for (const key of keys) leave(key, "dismiss");
        return keys.length;
    }

    function onLatest(act) {
        const keys = rowKeys(() => true);
        if (keys.length === 0) return "none";
        act(keys[0]);
        return "ok";
    }

    // The act shortcut: a click on the newest notification's card
    // (choose), whether its toast shows or it is only in the history, and
    // under Silence too, since the user pressed the key. A card whose click
    // reaches nothing (NotificationLogic.actReaches) sends nothing; its
    // toast, while one shows, says so in its caption for a moment, and
    // otherwise the caption-only toast says No action. With nothing stored
    // that toast says No notification. A press during the hold restarts
    // it, so one caption shows. Logs what it found, with no content.
    function actOnLast() {
        const key = Logic.newestKey(store.live, store.history);
        const entry = key === "" ? null : entryFor(key);
        if (entry === null) {
            console.info("notifications: act refused=no-notification");
            if (screenShared) return;
            rowNotice = null;
            refusalCaption = "No notification";
            noActionClock.restart();
            return;
        }
        if (!Logic.actReaches(entry, offered(key).map(a => a.identifier), Logic.senderWindows(windows(), entry).length > 0)) {
            console.info("notifications: act refused=no-action");
            if (screenShared) return;
            const at = indexOf(key);
            const shown = at !== -1 && rowModel.get(at).leaving === "";
            rowNotice = shown ? { key: key, text: "No action" } : null;
            refusalCaption = shown ? "" : "No action";
            noActionClock.restart();
            return;
        }
        refusalCaption = "";
        choose(key, "open");
    }

    Timer {
        id: noActionClock
        interval: root.look === null ? 0 : root.look.motion.noActionHold
        onTriggered: {
            root.rowNotice = null;
            root.refusalCaption = "";
        }
    }

    function rowOf(entry, origin) {
        const row = { origin: origin, leaving: "" };
        for (const role of Logic.ENTRY_ROLES) row[role] = entry[role];
        return row;
    }

    function countShown() {
        shownCount = rowKeys(() => true).length;
    }

    function fieldsOf(n) {
        try {
            return {
                id: n.id, appName: n.appName, appIcon: n.appIcon, summary: n.summary, body: n.body,
                image: n.image, desktopEntry: n.desktopEntry, urgency: n.urgency,
                expireTimeout: n.expireTimeout, transient: n.transient, hints: n.hints
            };
        } catch (e) {
            return null;
        }
    }

    function taken(key) {
        return indexOf(key) !== -1 || store.hasKey(key) || Logic.hasOwn(silencedRefs, key);
    }


    // A notification arrives: a toast, or under Silence a history entry.
    // Answers whether the service keeps it; one it does not keep is not
    // tracked, so the server discards a new one at once.
    function receive(n) {
        const fields = fieldsOf(n);
        if (fields === null) return false;
        if (appSounds.item !== null) appSounds.item.arm(fields.desktopEntry, fields.appName);
        const refusedHints = Logic.readHints(fields.hints).refused;
        if (refusedHints.length > 0) console.warn("notifications: hints refused: app=" + JSON.stringify(fields.appName) + " names=" + refusedHints.join(","));
        const entry = Logic.entryOf(fields, Date.now(), k => root.taken(k));
        // A second copy of a message that stays out is not kept.
        if (!keepCopy(entry)) return false;
        wantWorkspace(entry);
        if (screenShared || (store.dnd && !Logic.bypassesSilence(fields.appName, fields.urgency, fields.hints))) {
            n.tracked = true;
            silence(n, entry);
            return true;
        }
        n.tracked = true;
        // A live toast under this id that the sender let go and sent again
        // is the same notification to it: its row goes without a history
        // entry, since the new one will leave one.
        for (const key of rowKeys(r => r.origin === "live" && r.originalId === entry.originalId)) {
            store.dropReplaced(key);
            unlink(key, "dismiss");
            removeRow(key);
        }
        link(n, entry.key);
        const stored = Logic.persistable(entry, store.imagesDir);
        store.copy(stored.copies, null);
        store.putLive(stored.entry);
        rowModel.insert(0, rowOf(entry, "live"));
        refusalCaption = "";
        bumpPanel();
        // The one sound call: Sound off quiets it, and Silence quiets it
        // also for a critical notification that passes it and shows.
        if (store.sound && !store.dnd) {
            const sounded = shell.sounds.play("notification");
            if (["ok", "off", "busy"].indexOf(sounded) === -1) console.warn("notifications: sound " + sounded);
        }
        startClock(entry.key, Logic.lifetimeFor(entry.urgency, entry.expireTimeout, root.normalLifetime));
        const onScreen = rowKeys(() => true);
        if (onScreen.length > Logic.LIVE_MAX) {
            const rowsOldestLast = onScreen.map(k => ({ key: k, urgency: rowModel.get(root.indexOf(k)).urgency }));
            leave(Logic.evictionKey(rowsOldestLast), "expire");
        }
        countShown();
        return true;
    }

    // Whether a new notification shows: false for a second copy of a
    // message another client already delivered, or the same client
    // delivered moments before, whose first copy stays;
    // true otherwise, after the first copy's toast, while it is still on
    // screen, leaves with no history entry when this copy is the one to
    // keep. A matched pair is settled and matches no later message
    // (NotificationLogic.receiveMessage). Logs which client's copy stayed,
    // with no content.
    function keepCopy(entry) {
        const message = Logic.messageOf(entry);
        if (message === null) return true;
        const read = Logic.receiveMessage(recentMessages, message, key => {
            const at = root.indexOf(key);
            return at !== -1 && rowModel.get(at).origin === "live" && rowModel.get(at).leaving === "";
        });
        recentMessages = read.recent;
        if (read.prior === null) return true;
        const kept = read.kept === "message" ? message : read.prior;
        const dropped = kept === message ? read.prior : message;
        console.info("notifications: " + message.rule + " duplicate: kept=" + kept.source + " dropped=" + dropped.source);
        const next = Object.assign({}, duplicates);
        if (kept.source === "desktop") next.keptDesktop += 1;
        else next.keptBrowser += 1;
        duplicates = next;
        if (kept !== message) return false;
        store.dropReplaced(read.prior.key);
        unlink(read.prior.key, "dismiss");
        removeRow(read.prior.key);
        return true;
    }

    // Everything a card draws. A sender updating its notification in place
    // changes these on the object the service already holds, with no second
    // notification signal.
    readonly property var updateSignals: ["summaryChanged", "bodyChanged", "appNameChanged", "appIconChanged", "imageChanged", "urgencyChanged", "expireTimeoutChanged", "desktopEntryChanged"]

    function link(n, key) {
        // Quickshell 0.3.1 re-emits the same Notification QObject on reload
        // (NotificationServer::switchGeneration). Its writable QObject name
        // names this plugin and its row for NotificationHub's handoff.
        // https://doc.qt.io/qt-6/qml-qtqml-qtobject.html#objectName-prop
        n.objectName = rowNamePrefix + key;
        const links = [];
        const connect = (name, fn) => {
            if (!n[name] || typeof n[name].connect !== "function") {
                console.warn("notifications: notification signal missing: " + name);
                return;
            }
            n[name].connect(fn);
            links.push([name, fn]);
        };
        connect("closed", () => root.senderClosed(key, n));
        connect("actionsChanged", () => root.bumpPanel());
        for (const name of updateSignals) connect(name, () => root.noteChange(key));
        const next = Object.assign({}, held);
        next[key] = { notification: n, links: links };
        held = next;
    }

    // key -> true for a held notification its sender changed in this turn
    // of the event loop. The server sets an update's properties together
    // and each signals on its own, so the service takes the update once,
    // after the last signal: one replacement is one update, and it never
    // reads a notification half updated.
    property var changed: ({})

    function noteChange(key) {
        if (Logic.hasOwn(changed, key)) return;
        const next = Object.assign({}, changed);
        next[key] = true;
        changed = next;
        Qt.callLater(root.refreshChanged);
    }

    function refreshChanged() {
        const keys = Object.keys(changed);
        changed = ({});
        for (const key of keys) refresh(key);
    }

    // Disconnect the row; expire or dismiss closes its server object.
    // Drop clears its identity, while handoff keeps it for the next service.
    function unlink(key, how) {
        if (!Logic.hasOwn(held, key)) return;
        const ref = held[key];
        const next = Object.assign({}, held);
        delete next[key];
        held = next;
        try {
            for (const [name, fn] of ref.links) ref.notification[name].disconnect(fn);
            if (how !== "handoff") ref.notification.objectName = "";
            if (how === "expire") ref.notification.expire();
            else if (how === "dismiss") ref.notification.dismiss();
        } catch (e) {
        }
    }

    function onScreen(key) {
        const at = indexOf(key);
        return at !== -1 && rowModel.get(at).origin === "live" && rowModel.get(at).leaving === "";
    }

    function rowCaption(key) {
        return rowNotice !== null && rowNotice.key === key ? rowNotice.text : "";
    }

    function refuseAction(key, text) {
        rowNotice = { key: key, text: text };
        refusalCaption = "";
        noActionClock.restart();
        return false;
    }

    // The object closed without the service asking: its sender closed it,
    // or the server let it go after an action choose() delivered. A toast
    // its sender closed leaves as closed; its history entry stays and opens
    // no more than the sender's window. One closed by its own action leaves
    // as choose() says, since that close was the user's choice.
    function senderClosed(key, n) {
        if (!Logic.hasOwn(held, key) || held[key].notification !== n) return;
        unlink(key, "drop");
        if (onScreen(key) && key !== delivering) leave(key, "closed");
        else if (panelOpen) bumpPanel();
    }

    // A held notification its sender updated in place: a toast on screen
    // draws the change; one held for the history arrives again, as a new
    // notification under a new key, since the sender sent something new,
    // and the history keeps what was shown.
    function refresh(key, keepClock = false) {
        if (!Logic.hasOwn(held, key)) return;
        if (!onScreen(key)) {
            const n = held[key].notification;
            unlink(key, "drop");
            if (!receive(n)) {
                try {
                    n.dismiss();
                } catch (e) {
                    // Already destroyed by the server.
                }
            }
            return;
        }
        const at = indexOf(key);
        const fields = fieldsOf(held[key].notification);
        if (fields === null) return;
        const row = rowModel.get(at);
        const current = {};
        for (const role of Logic.ENTRY_ROLES) current[role] = row[role];
        const updated = Logic.updatedEntry(current, fields);
        if (!Logic.entryChanged(current, updated)) return;
        wantWorkspace(updated);
        for (const role of Logic.ENTRY_ROLES) rowModel.setProperty(at, role, updated[role]);
        bumpPanel();
        const stored = Logic.persistable(updated, store.imagesDir);
        if (keepClock && Logic.hasOwn(clocks, key)) Object.assign(stored.entry, Logic.clockFields(clocks[key]));
        store.copy(stored.copies, null);
        store.putLive(stored.entry);
        // A sender update starts the clock over. Reconnecting keeps its plan.
        if (!keepClock) startClock(key, Logic.lifetimeFor(updated.urgency, updated.expireTimeout, root.normalLifetime));
    }

    // A silenced notification goes straight into the history, held once
    // its image copies exist, as a toast that expired is; an update that
    // lands before then is recorded again under the same key.
    function silence(n, entry) {
        const next = Object.assign({}, silencedRefs);
        next[entry.key] = n;
        silencedRefs = next;
        const stored = Logic.persistable(entry, store.imagesDir);
        store.archive([stored.entry]);
        // An open panel shows it once its copies exist, so the row never
        // points at an image still being copied.
        store.copy(stored.copies, () => {
            const fields = root.fieldsOf(n);
            const updated = fields === null ? null : Logic.updatedEntry(entry, fields);
            if (updated !== null && Logic.entryChanged(entry, updated)) {
                root.silence(n, updated);
                return;
            }
            root.holdSilenced(entry.key);
            root.bumpPanel();
        });
    }

    // Held as a toast that expired is, unless its entry went meanwhile.
    function holdSilenced(key) {
        if (!Logic.hasOwn(silencedRefs, key)) return;
        const n = silencedRefs[key];
        const fields = fieldsOf(n);
        if (fields === null || !store.hasKey(key) || Logic.heldAfterLeave("expire", fields.transient) !== "keep") {
            releaseSilenced(key);
            return;
        }
        const next = Object.assign({}, silencedRefs);
        delete next[key];
        silencedRefs = next;
        link(n, key);
    }

    function releaseSilenced(key) {
        if (!Logic.hasOwn(silencedRefs, key)) return;
        const n = silencedRefs[key];
        const next = Object.assign({}, silencedRefs);
        delete next[key];
        silencedRefs = next;
        try {
            n.tracked = false;
        } catch (e) {
            // Already destroyed by the server.
        }
    }


    // The previous toasts come back on their saved clock plan. The ones
    // whose time ran out meanwhile go into the history.
    function restore() {
        if (screenShared) {
            for (const entry of store.live) store.dropLive(entry.key);
            return;
        }
        const now = Date.now();
        const plan = Logic.restorePlan(store.live, now, root.normalLifetime);
        for (const entry of plan.expired) store.dropLive(entry.key);
        for (const entry of plan.show) {
            store.putLive(entry);
            rowModel.append(rowOf(entry, "restored"));
            bumpPanel();
            if (entry.deadline !== undefined) startClock(entry.key, entry.deadline - now);
        }
        countShown();
    }

    // Join the stored row to its exact server object when it comes back.
    // An object no longer owned by a row is discarded by the server during
    // replay, or dismissed here if it was temporarily kept for this join.
    function reconnect(n) {
        if (!n.objectName.startsWith(rowNamePrefix)) return;
        const key = n.objectName.slice(rowNamePrefix.length);
        if (Logic.hasOwn(held, key)) {
            n.tracked = true;
            return;
        }
        const at = indexOf(key);
        if (at === -1 && (!store.hasKey(key) || n.transient)) {
            n.objectName = "";
            if (n.tracked) n.dismiss();
            return;
        }
        n.tracked = true;
        link(n, key);
        if (at !== -1) {
            rowModel.setProperty(at, "origin", "live");
            refresh(key, true);
        }
        bumpPanel();
    }


    function startClock(key, lifetime) {
        const next = Object.assign({}, clocks);
        if (lifetime > 0) next[key] = { remaining: lifetime + enterTime, since: null };
        else delete next[key];
        clocks = next;
        settle();
    }

    function stopClock(key) {
        if (!Logic.hasOwn(clocks, key)) return;
        const next = Object.assign({}, clocks);
        delete next[key];
        clocks = next;
        settle();
    }

    // Run the clocks of every toast nobody is looking at, while the panel
    // does not hold the keyboard, and wake for the first to run out.
    function settle() {
        const now = Date.now();
        clocks = Logic.settleClocks(clocks, key => !(root.panelOpen && root.panelFocused) && !(root.hovers[key] > 0), now);
        // The store keeps each toast's clock, so a restart judges it as it
        // stood.
        for (const key of Object.keys(clocks)) store.setClock(key, Logic.clockFields(clocks[key]));
        const first = Logic.nextExpiry(clocks, now);
        if (first === null) expiry.stop();
        else {
            expiry.interval = Math.max(1, first.wait);
            expiry.restart();
        }
    }

    Timer {
        id: expiry
        onTriggered: {
            const now = Date.now();
            for (const key of Object.keys(root.clocks)) {
                const first = Logic.nextExpiry({ [key]: root.clocks[key] }, now);
                if (first !== null && first.wait <= 0) root.leave(key, "expire");
            }
            root.settle();
        }
    }

    onPanelOpenChanged: settle()

    function hover(key, on) {
        const next = Object.assign({}, hovers);
        next[key] = Math.max(0, (next[key] || 0) + (on ? 1 : -1));
        if (next[key] === 0) delete next[key];
        hovers = next;
        settle();
    }


    // Start a row's exit. A toast is off the screen for the store at once
    // and into the history, whatever the reason, so a rebuild during the
    // exit restores nothing it should not, and its notification is held for
    // the history or closed as NotificationLogic.heldAfterLeave says; the
    // row itself goes once its animation has played. `reason` is expire,
    // dismiss, invoke or closed. Whether it is transient is read off the
    // notification held for it; a toast restored after a restart holds none.
    function leave(key, reason) {
        const at = indexOf(key);
        if (at === -1 || rowModel.get(at).leaving !== "") return;
        rowModel.setProperty(at, "leaving", reason);
        stopClock(key);
        countShown();
        const fields = Logic.hasOwn(held, key) ? fieldsOf(held[key].notification) : null;
        store.dropLive(key);
        if (Logic.hasOwn(held, key)) {
            const fate = fields === null ? "drop" : Logic.heldAfterLeave(reason, fields.transient);
            if (fate === null) console.error("notifications: refused: leave=" + reason + " want=expire|invoke|dismiss|closed");
            else if (fate !== "keep") unlink(key, fate);
        }
        if (screenShared) return removeRow(key);
        const timer = exitTimer.createObject(root, { key: key, interval: Math.max(1, exitTime) });
        timer.triggered.connect(() => root.removeRow(key));
        const next = Object.assign({}, exits);
        next[key] = timer;
        exits = next;
        timer.start();
    }

    function removeRow(key) {
        const at = indexOf(key);
        if (at === -1) return;
        if (Logic.hasOwn(exits, key)) {
            const next = Object.assign({}, exits);
            exits[key].destroy();
            delete next[key];
            exits = next;
        }
        rowModel.remove(at);
        bumpPanel();
        if (Logic.hasOwn(hovers, key)) {
            const next = Object.assign({}, hovers);
            delete next[key];
            hovers = next;
        }
        stopClock(key);
        countShown();
    }

    // The sender's own actions while the service holds its notification, as
    // { identifier, text }; none otherwise.
    function offered(key) {
        if (!Logic.hasOwn(held, key)) return [];
        try {
            return held[key].notification.actions.map(a => ({ identifier: a.identifier, text: a.text }));
        } catch (e) {
            return [];
        }
    }

    function windows() {
        return Hyprland.toplevels.values.map(t => ({
            address: t.address,
            appClass: t.wayland ? t.wayland.appId : (t.lastIpcObject && t.lastIpcObject.class) || ""
        }));
    }

    function entryFor(key) {
        const at = indexOf(key);
        if (at !== -1) return rowModel.get(at);
        for (const entry of store.history)
            if (entry.key === key) return entry;
        return null;
    }

    function actionsFor(key) {
        const entry = entryFor(key);
        if (entry === null) return [];
        return Logic.actionsFor(offered(key), Logic.senderWindows(windows(), entry).length > 0, entry.hintOpen);
    }

    // The end of a click that opens a file, REPLY the answer of the open TUI
    // or of the core's file route (NotificationLogic.openOutcome): the card
    // leaves, else it stays and a notice says why. True when it left.
    function openEnded(key, reply) {
        const outcome = Logic.openOutcome(reply);
        if (outcome.leave) {
            leaveChosen(key, "invoke");
            return true;
        }
        console.warn("notifications: open " + reply);
        const sent = shell.notify.send(outcome.notice);
        if (sent !== "ok") console.error("notifications: notice " + sent);
        return false;
    }

    // A choice on a card, a toast's or an inbox row's: open, open-file,
    // action:<id> or dismiss. An open-file opens the card's hinted file in
    // the `open` TUI, as an open on a card whose x-vgs-click is `open`
    // does. An open on a card whose VGS hints name a page or a click
    // (NotificationLogic.clickRoute) opens the hinted Settings page, opens
    // the hinted file in the `open` TUI or only dismisses; every other
    // choice goes as NotificationLogic.choicePlan says: an open runs the
    // primary action, the sender's default, else its first. Then the row
    // leaves unless a delivered live resident action keeps it available.
    // A refused page or a file that did not open also keeps the row; the
    // core logs a refused page, and openOutcome shows why a file failed
    // (a file that is gone, an editor busy with another file). A row that
    // leaves keeps its history entry (leaveChosen).
    // The sender's window comes into view through the core's reveal, which
    // after a delivered action first gives the sender the chance to raise
    // it itself. Logs what the choice reached, with no content. A card
    // whose rule keeps a message log then has its message opened in the
    // sender (readMessage), which no choice waits for.
    function choose(key, choice, fromToast = true) {
        const at = indexOf(key);
        const entry = at === -1 ? entryFor(key) : rowModel.get(at);
        if (entry === null) return false;
        const route = Logic.clickRoute(choice, entry);
        if (route === "page") {
            const target = Logic.pageTarget(entry.hintPage);
            return shell.surfaces.openPage(target.page, target.tab, end => {
                if (PageReference.file(target.page) !== "") openEnded(key, end);
                else if (end === "ok") leaveChosen(key, "invoke");
            }) === "ok";
        }
        if (route === "open") return openEnded(key, shell.tui.run("open", [entry.hintOpen]));
        if (route === "dismiss") {
            leaveChosen(key, "dismiss");
            return true;
        }
        const offeredIds = offered(key).map(a => a.identifier);
        const notification = Logic.hasOwn(held, key) ? held[key].notification : null;
        const plan = Logic.choicePlan(choice, offeredIds, notification && notification.resident);
        if (plan === null) {
            console.error("notifications: refused: choice=" + choice + " want=open|open-file|action:<id>|dismiss");
            return false;
        }
        // Read before the delivery, after which the server may close the
        // notification and the toast start to leave.
        const senders = plan.raise ? Logic.senderWindows(windows(), entry) : [];
        const message = Logic.messageRequest(choice, offeredIds, entry, slackPhotos.workspaces, slackPhotos.teams);
        if (plan.unavailable)
            return refuseAction(key, notification ? "The app no longer offers this action. Open the app directly." : "This entry can no longer send actions. Open the app directly.");
        if (choice === "open" && !notification && senders.length === 0 && message === null)
            return fromToast && entry.origin === "restored" ? false : refuseAction(key, "This entry can no longer send actions. Open the app directly.");
        let delivered = false;
        if (plan.deliver !== "") {
            try {
                const action = notification.actions.find(a => a.identifier === plan.deliver);
                delivering = key;
                action.invoke();
                delivered = true;
            } catch (e) {
                console.warn("notifications: action " + plan.deliver + " failed: " + e.message);
                return refuseAction(key, "VGS could not send the action. Try it in the app.");
            } finally {
                delivering = "";
            }
        }
        if (rowCaption(key) !== "") rowNotice = null;
        if (senders.length > 0) {
            const reply = shell.compositor.reveal(senders, delivered);
            if (reply !== "ok") console.warn("notifications: reveal " + reply);
        }
        if (plan.raise) console.info("notifications: chose delivered=" + (delivered ? plan.deliver : "none") + " windows=" + senders.length);
        if (plan.leave !== "") leaveChosen(key, plan.leave);
        if (message !== null) readMessage(message);
        return true;
    }

    // A chosen toast on screen leaves into the history as leave() says. A
    // panel row dismissed leaves the history from the History view and
    // stays, read, from the Inbox (NotificationLogic.dismissedHistory);
    // one opened or acted on stays, as does a toast already
    // leaving, whose entry leave() put in the history. Either way the
    // notification held for it closes on the server.
    function leaveChosen(key, reason) {
        const at = indexOf(key);
        if (at !== -1 && rowModel.get(at).leaving === "") {
            leave(key, reason);
            return;
        }
        if (at === -1 && reason === "dismiss") store.dismissHistory(key, panelMode);
        if (Logic.hasOwn(held, key)) unlink(key, Logic.heldAfterLeave(reason, false));
        bumpPanel();
    }


    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")

    // One read of the last bytes of a rule's message log, for one choice
    // (NotificationLogic.messageRequest, SLACK_LOG_TAIL): the service owns
    // the process and releases it when it ends (messageRead).
    function readMessage(request) {
        const source = Logic.enricherById(request.rule).messages;
        const read = logRead.createObject(root, { request: request });
        read.command = ["tail", "-c", String(source.tail), "--", configHome + "/" + source.log];
        read.running = true;
    }

    // A read ended: COMPLETION is its exit, null when it did not start. The
    // link the rule's reader finds in TEXT goes to xdg-open, which hands it
    // to the sender's own client. A log that cannot be read, as on a
    // machine without that client, or that does not name the card's
    // message alone opens nothing more. Logs which, with no id and no
    // content: the core's refusal would name the link, so it is not logged.
    function messageRead(read, completion, text) {
        const request = read.request;
        const about = "notifications: " + request.rule + " message: ";
        Qt.callLater(() => read.destroy());
        if (completion === null || completion.code !== 0 || completion.status !== 0) {
            console.info(about + "link=none log=unread exit=" + (completion === null ? "none" : completion.code));
            return;
        }
        const found = Logic.enricherById(request.rule).messages.link(text, request.arrival, request.team);
        if (found.link === "") console.info(about + "link=none records=" + found.found);
        else if (shell.run.detached(["xdg-open", found.link]) === "ok") console.info(about + "link=opened");
        else console.error(about + "link=unopened");
    }

    // A command that fails to start emits only runningChanged, so the end
    // is read there: no exit recorded is a failed start.
    Component {
        id: logRead
        Process {
            id: read
            property var request: null
            property var completion: null
            // tail needs the program path alone. Under clearEnvironment a
            // null value passes the shell's own value through (Quickshell
            // 0.3.1, Process.clearEnvironment).
            clearEnvironment: true
            environment: ({ PATH: null })
            stdout: StdioCollector { id: logText }
            onExited: (code, status) => { completion = { code: code, status: status }; }
            onRunningChanged: if (!running) root.messageRead(read, completion, logText.text)
        }
    }


    // SUPER+N and the `inbox` handler: the summon host's toggle opens or
    // closes the inbox from the host's own state, and the inbox opens where
    // the `placement` setting puts it.
    function togglePanel() {
        const reply = shell.surfaces.toggle("panel", JSON.stringify({ mode: "inbox" }));
        if (reply !== "ok") console.warn("notifications: panel " + reply);
        return reply;
    }

    function showPanel(mode) {
        const payload = JSON.stringify({ mode: mode === "history" ? "history" : "inbox" });
        const reply = shell.surfaces.summon("panel", payload);
        if (reply !== "ok") console.warn("notifications: panel " + reply);
        return reply;
    }

    function panelOpened(mode) {
        const next = mode === "history" ? "history" : "inbox";
        refusalCaption = "";
        if (panelMode === next) return;
        panelMode = next;
        settle();
        bumpPanel();
    }

    function closePanel() {
        const reply = shell.surfaces.hide("panel");
        if (reply !== "ok") console.warn("notifications: panel " + reply);
        return reply;
    }

    function panelClosed() {
        if (panelMode === "") return;
        panelMode = "";
        panelFocused = false;
        settle();
        bumpPanel();
    }

    // Mark read: everything so far is read, so every toast on screen leaves
    // with the inbox and the panel closes. The history keeps every one.
    function markRead() {
        store.setReadBefore(Date.now());
        dismissAll();
        closePanel();
        bumpPanel();
    }

    // Clear history: the kept notifications go; the panel stays open and its
    // rows fade out.
    function clearHistoryPanel() {
        store.clearHistory();
        releaseUnstored("dismiss");
        bumpPanel();
    }

    // Every row the panel lists in MODE, the service's panelMode or
    // "inbox", newest first: the toasts on screen and the stored entries
    // that mode shows (NotificationLogic.panelRows).
    function panelEntries(mode) {
        const entries = [];
        const present = {};
        for (let i = 0; i < rowModel.count; i++) {
            const row = rowModel.get(i);
            if (row.leaving !== "") continue;
            if (mode === "history" || Logic.unread(row, store.readBefore)) {
                entries.push(row);
                present[row.key] = true;
            }
        }
        const stored = Logic.panelRows(store.history, mode, store.readBefore, Date.now());
        for (const entry of stored) {
            if (present[entry.key]) continue;
            // historyChanged publishes before the image helper finishes.
            // The pending reference owns that copy until holdSilenced runs.
            if (Logic.hasOwn(silencedRefs, entry.key)) continue;
            entries.push(rowOf(entry, "panel"));
            present[entry.key] = true;
        }
        entries.sort((a, b) => b.timestamp - a.timestamp);
        return entries;
    }

    function panelRow(entry) {
        const enrichment = Logic.enrich(entry.app, entry.desktopEntry, entry.appIcon, entry.summary, entry.body);
        const workspace = workspaceOf(enrichment);
        const out = {};
        for (const role of Logic.ENTRY_ROLES) out[role] = entry[role];
        out.origin = entry.origin || "panel";
        out.workspace = workspace;
        out.workspaceIcon = enrichment !== null ? workspaceIcon(enrichment.rule, workspace) : "";
        out.faceImages = enrichment !== null ? faceImages(enrichment, entry.image, workspace) : [];
        out.emoji = emojiFor(enrichment, workspace);
        out.actions = actionsFor(entry.key);
        out.caption = rowCaption(entry.key);
        return out;
    }

    function panelSnapshot() {
        const entries = panelEntries(panelMode);
        return {
            mode: panelMode === "history" ? "history" : "inbox",
            subtitle: Logic.panelSubtitle(panelMode === "" ? "inbox" : panelMode, entries.length, store.status),
            sound: store.sound,
            soundChosen: soundChosen,
            silenced: store.dnd,
            rows: entries.map(panelRow)
        };
    }

    function hoverFromPanel(arg) {
        try {
            const request = JSON.parse(String(arg || "{}"));
            if (typeof request.key !== "string") return "refused: hover=key";
            hover(request.key, request.on === true);
            return "ok";
        } catch (e) {
            return "refused: hover=json";
        }
    }

    function chooseFromPanel(arg) {
        try {
            const request = JSON.parse(String(arg || "{}"));
            if (typeof request.key !== "string" || typeof request.choice !== "string") return "refused: choose=shape";
            const mode = panelMode === "history" ? "history" : "inbox";
            const shown = panelMode;
            const chosen = choose(request.key, request.choice, false);
            // A dismiss on a panel card clears that entry or marks it
            // read, a toast's on screen too, whose leave put it in the
            // history.
            if (chosen && request.choice === "dismiss") store.dismissHistory(request.key, shown);
            // `left` when the row left the panel's list, `kept` when the
            // choice ran and its entry stays listed, `held` when it did not
            // run.
            const reply = !chosen ? "held" : panelEntries(panelMode).some(e => e.key === request.key) ? "kept" : "left";
            if (panelOpen) showPanel(mode);
            return reply;
        } catch (e) {
            return "refused: choose=json";
        }
    }

    // Close, as `how` says, every held notification whose entry the store
    // no longer keeps, trimmed off the history's end or cleared with it.
    function releaseUnstored(how) {
        for (const key of Logic.heldPastHistory(Object.keys(held), store.live, store.history)) unlink(key, how);
    }

    function releaseTrimmed() {
        releaseUnstored("expire");
    }

    // The store changes its lists one after the other when a toast leaves
    // into the history, so the held set is judged at the end of the turn.
    Connections {
        target: store
        function onLiveChanged() {
            Qt.callLater(root.releaseTrimmed);
            root.bumpPanel();
        }
        function onHistoryChanged() {
            Qt.callLater(root.releaseTrimmed);
            root.bumpPanel();
        }
        function onReadBeforeChanged() { root.bumpPanel(); }
        function onSoundChanged() { root.bumpPanel(); }
        function onDndChanged() { root.bumpPanel(); }
    }


    function status() {
        return JSON.stringify({
            sound: store.sound,
            silence: store.dnd,
            appSounds: appSounds.item === null ? null : appSounds.item.state(),
            soundRule: soundRule.state(),
            panel: panelMode,
            store: { state: store.status, problem: store.problem },
            onScreen: rowKeys(() => true).length,
            history: store.history.length,
            held: Object.keys(held).length,
            readBefore: store.readBefore,
            duplicates: duplicates,
            slack: { photos: slackPhotos.photosEnabled, runs: slackPhotos.runs, idle: !slackPhotos.loading && !slackPhotos.loadPending, emoji: { on: slackPhotos.emojiEnabled, swaps: slackPhotos.emojiSwaps, teams: slackPhotos.emojiCounts() } }
        });
    }

    function turnedOff() {
        for (const key of Object.keys(held)) unlink(key, "dismiss");
        for (const key of Object.keys(silencedRefs)) releaseSilenced(key);
    }

    // A rebuild replaces the handlers while the server keeps their objects.
    // A silenced notification with a pending copy loses that copy's owner.
    Component.onDestruction: {
        for (const key of Object.keys(held)) unlink(key, "handoff");
        for (const key of Object.keys(silencedRefs)) releaseSilenced(key);
    }
}
