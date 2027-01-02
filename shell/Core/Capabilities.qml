pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import qs.Commons
import "PluginLogic.js" as Logic
import "ConfigLogic.js" as ConfigLogic
import "PackageReview.js" as PackageReview
import "Dispatch.js" as Dispatch
import "HyprlandLayer.js" as Layer
import "../Commons/ThemeLogic.js" as ThemeLogic

// Maps declared capabilities to per-instance providers and accounts for
// their holds. Resource owners implement registration and teardown.
Singleton {
    id: root

    // The runner owns this shell (shell.qml); recover even with no services enabled.
    Component.onCompleted: if (Quickshell.env("VGSHELL_RUNNER_PID") === String(Quickshell.processId)) Compositor.captureRules([], null, null)

    // Capability name -> { plugin id -> number of live instances holding
    // it }, replaced whole on every change so bindings re-evaluate once.
    property var held: ({})
    // A Setup press lends one synchronous repair to its own service.
    property var autoRetryPress: null

    ShortcutRegistry { id: shortcuts; objectName: "vgs-shortcut-registry"; bindsSource: hyprlandState }
    IdleRegistry { id: idleWatches }
    IpcRegistry { id: commands }
    HandoffRegistry { id: handoffs; manifests: Registry.manifests; enabledIds: Registry.enabledIds }
    NotificationHub { id: notifications; active: root.notificationsHeld }
    SessionLock {
        id: sessionLock
        idle: idleWatches
        covers: coverPresentation
        onLockRequestedChanged: if (lockRequested) shortcuts.cancelHolds()
    }
    CoverPresentation { id: coverPresentation; idle: idleWatches; sessionLock: sessionLock }
    Component { id: screencopyPreview; ScreencopyPreview {} }
    ThemeRunner { id: themes; notificationHub: notifications }
    TuiRunner { id: tuis; notificationHub: notifications }
    SecretWriter { id: secrets }
    SystemSteps { id: systemSteps; active: root.systemHeld }
    SudoGrant { id: sudoGrant; active: root.sudoHeld; runner: tuis }
    HyprlandState {
        id: hyprlandState
        layerGlassRunner: tuis
        layerHeld: monitorState.layerHeld
        active: root.holderIds("hyprland").length > 0 || shortcuts.keyCapture.wantsBinds
    }
    BluetoothAgent { id: bluetoothAgent }
    Dictation {
        id: dictation
        holders: root.holderIds("dictation")
    }
    MonitorState {
        id: monitorState
        active: root.holderIds("monitors").length > 0
        bindReloading: hyprlandState.bindReloadRunning
    }
    readonly property alias sessionLock: sessionLock
    readonly property alias covers: coverPresentation
    readonly property alias themes: themes
    readonly property alias tuis: tuis
    readonly property alias hyprland: hyprlandState
    readonly property alias monitors: monitorState
    readonly property alias keyCapture: shortcuts.keyCapture
    function startupShortcutsReady() { return shortcuts.startupShortcutsReady(); }

    // Each idle stage the core skipped, { plugin, error }, for the plugin
    // manager's errors (IdleRegistry.stageRecord).
    readonly property var idleProblems: idleWatches.stageRecord.problems
    // What an editor of each stage's time reads, for the plugin manager's
    // rows (IdleRegistry.settingFields).
    readonly property var idleSettingFields: idleWatches.settingFields
    readonly property bool notificationsHeld: holderIds("notifications").length > 0
    // `<plugin id>:<name>` -> the description each registered shortcut
    // carries, for the plugin manager's Keys rows.
    readonly property var shortcutDescriptions: {
        const out = {};
        for (const key of Object.keys(shortcuts.shortcuts)) out[key] = shortcuts.shortcuts[key].description;
        return out;
    }
    readonly property bool polkitHeld: holderIds("polkit").length > 0
    readonly property bool systemHeld: holderIds("system").length > 0
    readonly property bool sudoHeld: holderIds("sudo").length > 0
    property int polkitFlows: 0

    function holderIds(name) {
        return Logic.hasOwn(held, name) ? Object.keys(held[name]).sort() : [];
    }

    // { capability -> plugin id } for every exclusive capability held.
    function exclusiveHolders() {
        const out = {};
        for (const name of Logic.EXCLUSIVE_CAPABILITIES) {
            const ids = holderIds(name);
            if (ids.length > 0) out[name] = ids[0];
        }
        return out;
    }

    function acquire(name, id) {
        const next = Logic.clone(held);
        if (!Logic.hasOwn(next, name)) next[name] = {};
        next[name][id] = (next[name][id] || 0) + 1;
        held = next;
    }

    function release(name, id) {
        if (!Logic.hasOwn(held, name) || !Logic.hasOwn(held[name], id))
            throw new Error("capabilities: release of " + name + " by " + id + " which holds none");
        const next = Logic.clone(held);
        next[name][id] -= 1;
        if (next[name][id] === 0) delete next[name][id];
        if (Object.keys(next[name]).length === 0) delete next[name];
        held = next;
    }

    // The providers for one instance: one per capability its manifest
    // gives its kind, PluginLogic.instanceCapabilities. `ctx` is { id,
    // manifest, kind, hostKey, screen, onDispose(fn), active }, `active`
    // reading the instance's lifetime; every hold and registration is
    // released through ctx.onDispose.
    function providersFor(ctx) {
        const out = {};
        for (const name of Logic.instanceCapabilities(ctx.manifest, ctx.kind)) {
            if (!Logic.hasOwn(factories, name))
                throw new Error("capabilities: " + name + " is in PluginLogic.CAPABILITIES but has no provider");
            acquire(name, ctx.id);
            ctx.onDispose(() => root.release(name, ctx.id));
            out[name] = factories[name](ctx);
        }
        return out;
    }

    // Registration names a plugin chooses: lower case, digits and dashes.
    function checkName(kind, name) {
        if (typeof name !== "string" || !ConfigLogic.NAME_PATTERN.test(name))
            throw new Error("refused: " + kind + "=" + JSON.stringify(name) + " malformed");
    }

    // One picker owner lends one observation to an instance. Neither party
    // receives the other's identity or a handle to its portal requests.
    // The caller hears READY once its sender may start, with the leased
    // output for Extend, then REPORT with each proved source, null while
    // none is proved. An Extend outlives a lost proof (the rule is at
    // ShareSession.sourceAttempt), so its end is a fact of its own: ENDED,
    // once and at any stage, with a cause or "". Mirror and Fill hear
    // their end as no source.
    property var shareSourceOwner: null
    function registerShareSource(ctx, observe) {
        if (!ctx.active || shareSourceOwner !== null || typeof observe !== "function") return null;
        const owner = { ctx: ctx, observe: observe, withdraw: null };
        shareSourceOwner = owner;
        return ctx.onDispose(() => {
            if (owner.withdraw !== null) owner.withdraw();
            root.shareSourceOwner = null;
        });
    }

    function observeShareSource(ctx, ready, report, mode, ended) {
        const owner = shareSourceOwner;
        if (!ctx.active || owner === null || !owner.ctx.active || owner.withdraw !== null
                || !["mirror", "fill", "extend"].includes(mode)
                || typeof ready !== "function" || typeof report !== "function"
                || (mode === "extend" && typeof ended !== "function")) return null;
        let started = false;
        let observing = true;
        const end = owner.observe(output => {
            if (!observing || !ctx.active || started) return;
            started = true;
            ready(mode === "extend" && typeof output === "string" ? output : "");
        }, (source, filled) => {
            if (!observing || !ctx.active || !started) return;
            const applied = mode === "fill" && filled === true;
            if (source?.type === "screen" && typeof source.output === "string" && source.output !== "")
                report({ type: "screen", output: source.output }, applied);
            else if (source?.type === "window" || source?.type === "region") report({ type: source.type }, false);
            else report(null, applied);
        }, mode === "fill" ? (output, done) => {
            if (!observing || !ctx.active || !started || !owner.ctx.active) return null;
            return root.monitors.fill(owner.ctx, output, done);
        } : null, mode === "extend" ? done => {
            if (!observing || !ctx.active || started || !owner.ctx.active) return null;
            return root.monitors.extend(owner.ctx, done);
        } : null, mode === "extend" ? cause => {
            if (!observing || !ctx.active) return;
            // The causes an owner may pass on: MonitorLogic.leaseEndCause's
            // and ShareSession's.
            ended(["displays", "cancelled", "timeout"].includes(cause) ? cause : "");
        } : null);
        if (end === null) return null;
        const release = ctx.onDispose(() => {
            observing = false;
            owner.withdraw = null;
            if (root.shareSourceOwner === owner) end();
        });
        owner.withdraw = () => {
            release();
            if (ctx.active) {
                if (mode === "extend") ended("picker");
                else if (started) report(null, false);
                else ready("");
            }
        };
        return release;
    }

    readonly property var factories: ({
        minimize: ctx => ({
            workspace: Dispatch.MINIMIZED,
            isMinimized: client => Dispatch.minimized(client),
            get available() { return Compositor.canMinimize; },
            window: address => ctx.active ? Compositor.minimize(address) : "refused: minimize=released"
        }),
        compositor: ctx => {
            const out = {};
            for (const name of Dispatch.PLUGIN_DISPATCHERS)
                out[name] = (...args) => Compositor.send(name, args);
            out.placeWindow = (address, x, y, width, height) => Compositor.placeWindow(address, x, y, width, height);
            out.reveal = (addresses, awaitSender) => Compositor.reveal(addresses, awaitSender);
            out.padWorkspace = name => Dispatch.padWorkspace(name);
            out.onScreen = (window, monitors) => Dispatch.onScreen(window, monitors);
            if (ctx.kind === "service") {
                out.watchTerminalPrograms = (done, keptIds) => {
                    if (!ctx.active || typeof done !== "function" || typeof keptIds !== "function") return;
                    const release = Compositor.watchTerminalPrograms(windows => { if (ctx.active) done(windows); }, () => ctx.active ? keptIds() : []);
                    if (release !== null) ctx.onDispose(release);
                };
                let release = null;
                out.captureRules = (patterns, identity, done) => {
                    if (!ctx.active || typeof done !== "function") return "refused: capture-rules=caller";
                    const answer = Compositor.captureRules(patterns, identity, value => { if (ctx.active) done(value); });
                    if (answer === "ok" && identity !== null && release === null)
                        release = ctx.onDispose(() => Compositor.captureRules([], null, null));
                    return answer;
                };
                out.releaseCaptureRules = () => { if (ctx.active && release !== null) { release(); release = null; } };
            }
            out.togglePad = (name, screen, done) => Compositor.togglePad(name, screen, typeof done !== "function" ? null : answer => { if (ctx.active) done(answer); });
            // A DONE that is no function reaches Compositor unwrapped, which refuses it.
            out.readGroupLock = done => !ctx.active ? "refused: group-lock=released"
                : Compositor.readGroupLock(typeof done !== "function" ? done : answer => { if (ctx.active) done(answer); });
            out.observeInput = (point, done) => {
                if (!ctx.active) return;
                Compositor.observeInput(point, value => { if (ctx.active) done(value); });
            };
            out.readWindows = done => {
                if (ctx.active) Compositor.readWindows(state => { if (ctx.active) done(state); });
            };
            return out;
        },
        configure: ctx => ({
            set: (key, value) => Plugins.writeSetting(ctx.id, key, value),
            setIfAbsent: (key, value) => Plugins.writeSettingIfAbsent(ctx.id, key, value),
            unset: key => Plugins.clearSetting(ctx.id, key)
        }),
        idle: idleWatches.provider,
        idleSettings: ctx => idleWatches.settingsProvider(ctx.manifest.idleSettingRows, root.managerChoose),
        cover: coverPresentation.provider,
        ipc: commands.provider,
        handoff: handoffs.provider,
        shareSource: ctx => Object.freeze({
            get offered() { return root.shareSourceOwner !== null; },
            register: observe => root.registerShareSource(ctx, observe),
            observe: (ready, report, mode, ended) => root.observeShareSource(ctx, ready, report, mode, ended)
        }),
        lock: sessionLock.provider,
        session: sessionLock.sessionProvider,
        notifications: notifications.provider,
        polkit: ctx => ({
            get agent() { return polkitLoader.item; },
            get registered() { return polkitLoader.item !== null && polkitLoader.item.isRegistered; },
            register: () => root.polkitRegister()
        }),
        run: ctx => ({
            detached: argv => root.runDetached(argv)
        }),
        screens: ctx => ({
            get all() { return Quickshell.screens; },
            current: ctx.screen
        }),
        screencopy: ctx => ({
            preview: screencopyPreview,
            freeze: (done, options) => ScreenFreeze.freeze(ctx, done, options),
            crop: (geometry, path, done) => ScreenFreeze.crop(ctx, geometry, path, done),
            thaw: () => ScreenFreeze.thaw(ctx)
        }),
        shortcut: shortcuts.provider,
        manager: ctx => ({
            // Joins every plugin's status on each read, inside the reader's
            // binding, so the join re-runs on a status write only while a
            // manager view that reads it exists. A shared binding re-runs on
            // every input change with no reader: on a laptop (VGS-2239
            // profile 2, qmlprofiler) a Registry binding over every plugin's
            // status re-ran inside each status write with no manager view open.
            get plugins() { return Registry.managerRows(); },
            get packageReview() { return Logic.frozenJson(Config.effective.packages?.review || {}); },
            get packageReviewAgents() { return PackageReview.reviewChoices(PackageReview.REVIEW_AGENTS.map(agent => agent.id)); },
            setPackageReview: (key, value) => root.managerPackageReview(key, value),
            setEnabled: (id, enabled) => typeof enabled === "boolean" ? Plugins.setEnabled(id, enabled) : "refused: enabled=" + JSON.stringify(enabled) + " want=boolean",
            setPlaced: (id, placed) => typeof placed === "boolean" ? Plugins.setPlaced(id, placed) : "refused: placed=" + JSON.stringify(placed) + " want=boolean",
            insertWidget: (id, screen, x) => Plugins.insertWidget(id, screen, x),
            moveWidget: (id, section, index) => typeof section !== "string" ? "refused: section=" + JSON.stringify(section) + " want=string" : typeof index === "number" && Number.isInteger(index) && index >= 0 ? Plugins.moveWidget(id, section, index, null) : "refused: index=" + JSON.stringify(index) + " want=integer>=0",
            setSetting: (id, key, value) => root.managerChoose(id, key, value, ctx),
            get autoAccess() { return tuis.autoAccess; },
            setIdleSetting: (stage, seconds, identity) => idleWatches.setSetting(Logic.IDLE_STAGES, stage, seconds, identity, root.managerChoose),
            setKey: (id, shortcut, key) => Plugins.setKey(id, shortcut, key),
            update: id => root.managerTui("update", id),
            remove: id => root.managerTui("remove", id),
            installRequirements: (id, commands) => Notices.requested(id, commands),
            get installFailures() { return Notices.failureViews; },
            retryInstall: id => Notices.retryInstall(id),
            add: () => root.managerCoreTui("plugin-add", []),
            reset: () => Notices.askReset(),
            rescan: () => Registry.rescan().answer,
            act: (id, key, row, rowAction, done) => root.managerAct(id, key, row, rowAction, ctx, done),
            refreshChoices: (id, key) => PluginStatus.refresh(id, key),
            previewChoice: (id, key, value) => PluginStatus.preview(id, key, value),
            viewPage: (id, tab) => PluginStatus.view(id, tab),
            open: id => root.managerOpen(id),
            openPane: id => root.managerOpenPane(id),
            openTui: (id, name) => root.managerOpenTui(id, name),
            addChoice: (id, key) => root.managerAddChoice(id, key),
            storeSecret: (id, key, account, secret, done) => root.managerSecret(ctx, "store", id, key, account, secret, done),
            // The rows editor plugin ID asked its page to open last
            // (PluginStatus.openEditor), its save and its cancel.
            editorOf: id => PluginStatus.editorOf(id),
            saveEditor: (id, key, form, secret, done) => root.managerSaveEditor(ctx, id, key, form, secret, done),
            cancelEditor: (id, key, form) => root.managerCancelEditor(id, key, form),
            clearSecret: (id, key, account, done) => root.managerSecret(ctx, "clear", id, key, account, null, done)
        }),
        panes: ctx => root.panesProvider(ctx),
        builtins: ctx => ({
            register: (name, item) => Plugins.recordBuiltin(ctx, name, item),
            add: (family, x) => Plugins.addBuiltin(ctx, family, x)
        }),
        // `openPage` opens what a reference names (Plugins.openReference):
        // the manager's window on a plugin's page, never another plugin's
        // surface, or a cited file through the core edit route; the caller
        // leaves a refused reference's words as words, so the reply is
        // logged here once. `done`, when given, receives the open's end as
        // Plugins.openReference hands it, dropped with the instance.
        surfaces: ctx => ({
            summon: (kind, payloadJson, anchor) => root.surfaceRoute(ctx, "summon", kind, payloadJson, anchor),
            hide: kind => root.surfaceRoute(ctx, "hide", kind, "", null),
            toggle: (kind, payloadJson, anchor) => root.surfaceRoute(ctx, "toggle", kind, payloadJson, anchor),
            openPage: (page, tab, done) => {
                const reply = Plugins.openReference(page, tab, tuis.guarded(ctx, done, "surfaces=openPage"));
                if (!Reply.isOk(reply)) console.warn("surfaces: openPage " + reply);
                return reply;
            }
        }),
        // The sender's name on the notification is the plugin's manifest
        // name, read at each send.
        notify: ctx => ({
            send: (options, done) => !ctx.active ? "refused: notify=released" : Notifier.send(ctx, Registry.manifests[ctx.id].name, options, notifications, done)
        }),
        layers: ctx => ({
            show: component => Layers.show(ctx, component),
            showEdge: component => Layers.showEdge(ctx, component),
            get barIndicators() { return Layers.barIndicators(ctx); },
            get barCovers() { return Layers.barCovers(ctx); }
        }),
        // `act` runs the calling plugin's own status action, judged and run
        // as the manager's act is for that plugin; a key of another plugin
        // is one this manifest does not declare. `rows` lends the plugin's
        // own Status rows as the Settings page draws them, so its surfaces
        // take each entry's tone and offered action from the one owner.
        // `handleRefresh` registers what the plugin runs when Settings opens
        // the select one of its `choices` entries feeds, and `handlePreview`
        // what it runs when the user presses the speaker beside an offer of
        // a field that declares `preview`, and `handleChoice` what it runs
        // after the user chooses a value of one of its fields on its page
        // (managerChoose). `viewed` holds
        // while the Settings window shows the plugin's page.
        status: ctx => ({
            set: (key, value) => PluginStatus.set(ctx, key, value),
            isOk: Logic.statusReplyOk,
            handleRefresh: (key, handler) => PluginStatus.handleRefresh(ctx, key, handler),
            handlePreview: (key, handler) => PluginStatus.handlePreview(ctx, key, handler),
            handleChoice: (key, handler) => PluginStatus.handleChoice(ctx, key, handler),
            // `handleActions` registers what the plugin runs for a press of
            // one of its actions of route `handler`, and for its rows
            // editor's save and cancel; `openEditor` asks its shown page to
            // open that editor (PluginStatus.openEditor).
            handleActions: handler => PluginStatus.handleActions(ctx, handler),
            openEditor: (key, form) => PluginStatus.openEditor(ctx, key, form),
            act: (key, row, rowAction, done) => root.managerAct(ctx.id, key, row, rowAction, ctx, done),
            get rows() { return Logic.statusRows(Registry.manifests[ctx.id], PluginStatus.valuesOf(ctx.id)); },
            get values() { return PluginStatus.valuesOf(ctx.id); },
            get setupLifecycle() { return Registry.setupLifecycleOf(ctx.id); },
            get requirements() { return Registry.requirementsOf(ctx.id); },
            get viewed() { return PluginStatus.viewed === ctx.id; },
            get viewedTab() { return PluginStatus.viewedTabOf(ctx.id); },
            get revision() { return PluginStatus.revisionOf(ctx.id); }
        }),
        theme: themes.provider,
        tui: tuis.provider,
        autoUpdate: ctx => tuis.autoUpdateProvider(ctx, root.retryAutoAccess),
        system: ctx => systemSteps.provider(ctx, tuis),
        sudo: sudoGrant.provider,
        bluetoothAgent: bluetoothAgent.provider,
        dictation: dictation.provider,
        secrets: secrets.provider,
        hyprland: hyprlandState.provider,
        monitors: monitorState.provider,
        // The user's Appearance values over the theme (D104): what each
        // member holds, shows while the user sets none and comes from, as
        // Theme resolved them, and the one write of shell.json
        // `appearance`. `set` and `unset` answer `ok` once the file holds
        // the edit, or the keyed refusal.
        appearance: ctx => ({
            get values() { return Theme.appearanceState.values; },
            get theme() { return Theme.appearanceState.theme; },
            get sources() { return Theme.appearanceState.sources; },
            keys: root.appearanceKeys,
            chooseLayerGlass: (enabled, name, control, done) => hyprlandState.chooseLayerGlass(ctx, enabled, name, control, typeof done === "function" ? result => { if (ctx.active) done(result); } : done, false),
            rebuildLayerGlass: (name, control, done) => hyprlandState.chooseLayerGlass(ctx, true, name, control, typeof done === "function" ? result => { if (ctx.active) done(result); } : done, true),
            set: (key, value) => root.appearanceWrite(key, value, ThemeLogic.appearanceRefusal(key, value)),
            unset: key => root.appearanceWrite(key, undefined, Logic.hasOwn(ThemeLogic.APPEARANCE, key) ? "" : ThemeLogic.appearanceRefusal(key, undefined))
        }),
        // The plugin's own sound events (manifest `sounds`): `play` sounds
        // one through the core's player and answers `ok`, `off`, `busy` or
        // the keyed refusal; `choices` is what each event the core stores
        // sounds under the user's choices, bindable, for a plugin that
        // sounds one itself. `hold` registers the instance as the holder
        // of a `held` event, whose value another program's file holds, and
        // `report` states the value it read there.
        sounds: ctx => ({
            play: event => Sounds.play(ctx, event),
            get choices() { return Sounds.choicesOf(ctx.id); },
            hold: (event, holder) => Sounds.hold(ctx, event, holder),
            report: (event, value, problem) => Sounds.report(ctx, event, value, problem)
        }),
        // The Sounds page's authority over every enabled plugin's events:
        // the rows with the values each takes, the one write of shell.json
        // `sounds`, a sound played on request, and `refresh`, which has
        // every holder read its value again. `choose` answers `ok` once
        // the file holds the choice or the event's holder took it.
        soundSettings: ctx => ({
            get events() { return Sounds.rows; },
            choose: (id, event, value) => Sounds.choose(id, event, value),
            test: sound => Sounds.test(sound),
            refresh: () => Sounds.refresh()
        }),
        // `missing`: the plugin's own requirement commands the last scan did
        // not find, in declaration order, a copy per read; bindable.
        // `outdated`: those it read below the floor the manifest gives them,
        // read alike.
        requirements: ctx => ({
            offer: (commands, tui) => Notices.offer(ctx, commands, tui),
            suggest: commands => Notices.suggest(ctx, commands),
            get missing() { return Notices.missingOf(ctx.id).slice(); },
            get outdated() { return Notices.outdatedOf(ctx.id); },
            get revision() { return Registry.requirementsRevision; }
        }),
        // `installFailures` is the manager's reading of the same name,
        // lent here so a reader of failed installs holds no manager power.
        doctor: ctx => ({
            offer: (owner, commands) => Notices.chosen(owner, commands),
            get missing() { return Registry.enabledOwnerMissing(); },
            get installFailures() { return Notices.failureViews; }
        })
    })


    // Each Appearance member a page may draw: its type, bounds or options,
    // and `hyprland`, the option path `getoption` reads for the layer group
    // it decides, or "".
    readonly property var appearanceKeys: {
        const out = {};
        for (const key of Object.keys(ThemeLogic.APPEARANCE)) {
            const member = ThemeLogic.APPEARANCE[key];
            out[key] = { type: member.type, min: member.min, max: member.max, options: member.options,
                hyprland: member.hyprland === undefined ? "" : Layer.APPEARANCE_PATHS[member.hyprland].path };
        }
        return Logic.frozenJson(out);
    }

    function appearanceWrite(key, value, refusal) {
        if (refusal !== "") return refusal;
        if (key === "layerGlass") return "refused: appearance=requires-choice";
        return Config.writeUser(Logic.withAppearance(Config.user, Config.effective, key, value));
    }

    function panesProvider(ctx) {
        let disposer = null;
        ctx.onDispose(() => {
            if (disposer !== null) {
                disposer();
                disposer = null;
            }
        });
        return {
            get list() { return Registry.paneRows; },
            mount: (id, container, payloadJson) => {
                const result = Plugins.mountPane(ctx, id, container, payloadJson || "");
                if (typeof result === "function") disposer = result;
                return result;
            },
            setPlaced: (id, placed) => {
                if (typeof placed !== "boolean") return "refused: placed=" + JSON.stringify(placed) + " want=boolean";
                if (!Registry.paneRows.some(row => row.id === id)) return "unknown: " + id;
                return Plugins.setPlaced(id, placed);
            }
        };
    }

    function panePayload(id, payloadJson) {
        let payload = {};
        if (payloadJson !== undefined && payloadJson !== null && payloadJson !== "") {
            if (typeof payloadJson === "string") {
                try {
                    payload = JSON.parse(payloadJson);
                } catch (e) {
                    return { ok: false, answer: "refused: pane-payload=json" };
                }
            } else if (typeof payloadJson === "object") {
                payload = payloadJson;
            } else {
                return { ok: false, answer: "refused: pane-payload=object" };
            }
        }
        if (payload === null || Array.isArray(payload) || typeof payload !== "object")
            return { ok: false, answer: "refused: pane-payload=object" };
        const out = {};
        for (const key of Object.keys(payload)) out[key] = payload[key];
        out.pane = id;
        return { ok: true, payloadJson: JSON.stringify(out) };
    }

    function panesHolderId() {
        return Registry.panesHolderId();
    }

    function surfaceRoute(ctx, verb, kind, payloadJson, anchor) {
        if (kind !== "pane")
            return Plugins.route(verb, kind, ctx.id, payloadJson || "", root.origin(ctx, anchor));
        return root.paneRoute(ctx.id, verb, payloadJson, root.origin(ctx, anchor));
    }

    // VERB on plugin ID's own page in the enabled panes holder, the one
    // route of the own-pane summon and of the manager's openPane.
    function paneRoute(id, verb, payloadJson, origin) {
        if (Registry.manifests[id].kinds.indexOf("pane") === -1)
            return "refused: kind=pane id=" + id;
        const holder = root.panesHolderId();
        if (holder === "") return "refused: panes=no-holder";
        if (verb === "hide") return Plugins.currentPaneId() === id ? Plugins.route("hide", "window", holder, "", null) : "ok";
        const payload = panePayload(id, payloadJson);
        if (!payload.ok) return payload.answer;
        // A toggle of the page the holder shows is the holder window's own
        // toggle: it hides the window in front and raises a buried one.
        if (verb === "toggle" && Plugins.currentPaneId() === id) return Plugins.route("toggle", "window", holder, payload.payloadJson, origin);
        return Plugins.route("summon", "window", holder, payload.payloadJson, origin);
    }

    // Every `manager` TUI member opens a core TUI in a floating terminal,
    // so a question such as update's diff review stays a question (D007).
    // A focused live window is the same shown answer as a started launch.
    function managerTui(action, id) {
        const source = typeof id === "string" && Registry.has(id) ? Registry.sourceOf(Registry.manifests[id]) : null;
        const request = Logic.managerTui(action, id, source);
        return request.ok ? root.managerCoreTui(request.name, request.args) : request.answer;
    }

    // What the manager's steps judge plugin ID by: { manifest, enabled,
    // values }, its judged manifest or null for an id no plugin has, whether
    // it is enabled and the status values it published.
    function managerSubject(id) {
        const known = typeof id === "string" && Registry.has(id);
        return { manifest: known ? Registry.manifests[id] : null, enabled: known && Registry.isEnabled(id), values: known ? PluginStatus.valuesOf(id) : {} };
    }

    // The manager's act on plugin ID's status entry KEY (D061), or with ROW
    // its ROW_ACTION on the published row of that id, as
    // PluginLogic.statusActionRequest decides from its published values.
    function managerAct(id, key, row, rowAction, ctx, done) {
        if (ctx !== undefined && !ctx.active) return "refused: action=" + key + " reason=released";
        if (done !== undefined && typeof done !== "function") throw new Error("refused: status=act done=not-a-function");
        const subject = managerSubject(id);
        const request = Logic.statusActionRequest(subject.manifest, id, subject.enabled, subject.values, key, row, rowAction);
        if (request.ok && request.kind === "handler" && key === "autoAccess" &&
                subject.manifest.capabilities.indexOf("autoUpdate") !== -1) {
            if (!Logic.setupStep(subject.manifest.status[key]) || row !== undefined || rowAction !== undefined ||
                    done !== undefined || root.autoRetryPress !== null)
                return "refused: action=autoAccess reason=invalid";
            const choice = root.autoChoice(ctx, subject.manifest, "autoUpdate", undefined, true);
            if (!choice.ok) return choice.answer;
            root.autoRetryPress = choice;
            try {
                return root.managerStep(id, request, ctx);
            } finally {
                root.autoRetryPress = null;
            }
        }
        if (request.ok && done !== undefined && ["tui", "system"].indexOf(request.kind) === -1)
            return "refused: action=" + key + " reason=no-completion";
        let scoped;
        let releaseDone = () => {};
        if (request.ok && done !== undefined) {
            let callback = done;
            const release = ctx.onDispose(() => { callback = null; });
            releaseDone = release;
            scoped = end => {
                const current = callback;
                release();
                if (current !== null && ctx.active) current(end);
            };
        }
        const reply = request.ok ? root.managerStep(id, request, ctx, scoped) : request.answer;
        if (reply !== "ok") releaseDone();
        return reply;
    }

    // The manager's open of plugin ID's window or panel, as
    // PluginLogic.openRequest decides.
    function managerOpen(id) {
        const subject = managerSubject(id);
        const request = Logic.openRequest(subject.manifest, id);
        return request.ok ? root.managerStep(id, request) : request.answer;
    }

    // The manager's open of plugin ID's page in the panes holder, as the
    // plugin's own summon of kind `pane` opens it, for an enabled plugin.
    function managerOpenPane(id) {
        const refusal = typeof id === "string" ? Registry.enableRefusal(id) : "unknown: " + id;
        return refusal === "" ? root.managerStep(id, { kind: "pane" }) : refusal;
    }

    // The manager's open of plugin ID's listed TUI NAME, a setup screen its
    // Settings page offers as a button, as PluginLogic.listedTuiRequest
    // decides.
    function managerOpenTui(id, name) {
        const subject = managerSubject(id);
        const request = Logic.listedTuiRequest(subject.manifest, id, name);
        return request.ok ? root.managerStep(id, request) : request.answer;
    }

    function autoChoice(ctx, manifest, key, value, repair) {
        const caller = ctx === undefined ? null : {
            id: ctx.id, kind: ctx.kind, active: ctx.active,
            systemAvailable: Notices.autoSystem,
            bundled: Registry.sourceOf(ctx.manifest) === "bundled",
            enabled: Registry.isEnabled(ctx.id) && Registry.manifests[ctx.id].__revision === ctx.manifest.__revision
        };
        return Logic.autoChoice(manifest, key, value, caller, Registry.autoChoiceOwner(manifest.id), Config.shipped, Config.effective, repair);
    }

    function retryAutoAccess(ctx) {
        const choice = root.autoRetryPress;
        if (choice === null || !ctx.active || ctx.kind !== "service" || ctx.id !== choice.manifest.id ||
                Registry.autoChoiceOwner(ctx.id) !== choice.owner ||
                Logic.autoRight(Logic.deliveredSettings(Config.effective, choice.manifest).settings, Notices.autoSystem) !== choice.wanted)
            return "refused: action=autoAccess reason=unavailable";
        root.autoRetryPress = null;
        return tuis.chooseAutoAccess(choice);
    }

    // The user's choice of VALUE for plugin ID's field KEY on its Settings
    // page: written as Plugins.setSetting writes it, then, when the write is `ok`
    // and changed an enabled plugin's effective value, the one it receives
    // (PluginLogic.deliveredSettings), handed to the plugin's
    // choice handler (PluginStatus.handleChoice) with the value it
    // replaced. Config.writeUser publishes the effective settings before it
    // answers, so the handler reads the new value in `shell.settings`. Only
    // this route reaches the handler, so a config-file change, a reload, a
    // migration or a write through configure.set starts nothing.
    function managerChoose(id, key, value, ctx) {
        const manifest = typeof id === "string" && Registry.has(id) ? Registry.manifests[id] : null;
        const enabled = manifest !== null && Registry.isEnabled(id);
        if (manifest !== null && Logic.autoChoiceKeys(manifest).includes(key)) {
            if (!enabled) return "refused: disabled=" + id;
            const choice = root.autoChoice(ctx, manifest, key, value, false);
            if (!choice.ok) return choice.answer;
            if (choice.terminal) return tuis.chooseAutoAccess(choice);
        }
        const before = enabled ? Logic.deliveredSettings(Config.effective, manifest).settings[key] : undefined;
        const reply = Plugins.setSetting(id, key, value);
        if (reply !== "ok" || !enabled) return reply;
        const after = Logic.deliveredSettings(Config.effective, manifest).settings[key];
        if (JSON.stringify(after) !== JSON.stringify(before)) PluginStatus.chosen(id, key, after, before);
        return reply;
    }

    // The Packages page edits one field of the shared review choices.
    // The same guarded writer used by the terminal editor confirms the
    // disk bytes before replying; Automatic removes the optional choice.
    function managerPackageReview(key, value) {
        const settings = PackageReview.reviewChange(Config.effective.packages?.review || {}, key, value);
        return Config.packageReviewWrite(JSON.stringify({ expectedText: Config.userText, settings: settings }));
    }

    // The screen the Add entry of plugin ID's field KEY opens
    // (PluginLogic.addChoiceRequest).
    function managerAddChoice(id, key) {
        const subject = managerSubject(id);
        const request = Logic.addChoiceRequest(subject.manifest, id, subject.enabled, key);
        return request.ok ? root.managerStep(id, request) : request.answer;
    }

    // Runs REQUEST, one a manager judge accepted for plugin ID: the
    // plugin's own declared TUI through TuiRunner.runFor, with the
    // request's `args`, a row action's row id, absent for none, its own system
    // step in the core TUI `core/system`, after whose end the steps are
    // probed again (D081), its file action's path through the core editor
    // as its own run (TuiRunner.editFor), or its summonable surface. Every step
    // of the manager's that opens a plugin's TUI or surface goes through
    // here.
    function managerStep(id, request, ctx, done) {
        switch (request.kind) {
        case "tui": return tuis.runFor(id, request.name, request.args, ctx, done);
        case "system": {
            const admitted = systemSteps.actionRequest(request.args);
            if (!admitted.ok) return admitted.answer;
            const reply = tuis.openCore("system", admitted.args, end => {
                systemSteps.probe();
                if (done !== undefined) done(end);
            });
            // A busy run starts no callback. A caller awaiting completion
            // must retry after the existing terminal finishes.
            return done !== undefined && reply === Logic.tuiRefusal("core/system", "busy").answer ? "busy" : Logic.tuiShownAnswer("core/system", reply);
        }
        case "core": return root.managerCoreTui(request.name, [], end => {
            if (end.code === 0) dictation.restart();
        });
        case "file": return tuis.editFor(id, request.path);
        case "handler": return PluginStatus.act(id, { key: request.key, action: request.action, row: request.row });
        case "summon": return Plugins.route("summon", request.surface, id, "{}", request.presentation ? { presentation: request.presentation } : null);
        case "pane": return root.paneRoute(id, "summon", "{}", null);
        }
        throw new Error("manager: step kind " + JSON.stringify(request.kind) + " is not one of tui, system, core, file, handler, summon, pane");
    }

    // The manager's save of plugin ID's rows editor KEY for FORM with
    // SECRET, the masked field's text, handed to the plugin's action handler
    // as PluginLogic.editorSaveRequest judges it; `done` belongs to CTX, the
    // asking instance, and is called once with { ok, text } as the save
    // ends. SECRET never enters a log line, an answer or a property: it
    // lives in the request this call hands on.
    function managerSaveEditor(ctx, id, key, form, secret, done) {
        if (typeof done !== "function") throw new Error("refused: editor done=not-a-function");
        const subject = managerSubject(id);
        const judged = Logic.editorSaveRequest(subject.manifest, id, subject.enabled, subject.values, key, form, secret);
        if (!judged.ok) return judged.answer;
        let callback = done;
        const release = ctx.onDispose(() => { callback = null; });
        const scoped = end => {
            const current = callback;
            callback = null;
            release();
            if (current !== null && ctx.active) current(end);
        };
        const reply = PluginStatus.act(id, judged.request, scoped);
        if (reply !== "ok") {
            callback = null;
            release();
        }
        return reply;
    }

    // The manager's cancel of plugin ID's rows editor KEY that FORM, { row,
    // target }, was open for, which the plugin hears so it can put back what
    // it changed to open it.
    function managerCancelEditor(id, key, form) {
        const subject = managerSubject(id);
        if (subject.manifest === null) return "unknown: " + id;
        const entry = Logic.hasOwn(subject.manifest.status, key) ? subject.manifest.status[key] : null;
        if (entry === null || entry.editor === undefined || form === null || typeof form !== "object"
            || typeof form.row !== "string" || typeof form.target !== "string") return Logic.editorRefusal(key, "undeclared");
        if (!subject.enabled) return Logic.editorRefusal(key, "disabled");
        return PluginStatus.act(id, { key: key, action: "cancel", row: form.row, target: form.target });
    }

    // The manager's store or clear (VERB) of plugin ID's ACCOUNT, listed in
    // its status entry KEY (D061), through the one SecretWriter, as
    // PluginLogic.secretRequest decides; `done` belongs to CTX, the asking
    // instance. SECRET never enters a log line or an answer.
    function managerSecret(ctx, verb, id, key, account, secret, done) {
        if (done !== undefined && typeof done !== "function")
            throw new Error("refused: secret done=not-a-function");
        const subject = managerSubject(id);
        const request = Logic.secretRequest(subject.manifest, id, subject.enabled, subject.values, key, account, verb, secret);
        if (!request.ok) return request.answer;
        return secrets.write(ctx, id, account, verb, request, done);
    }

    // Opens the core TUI `core/<name>` for the manager and returns the
    // shared shown answer from PluginLogic.tuiShownAnswer; `done`, when
    // given, receives the run's end as TuiRunner.openCore hands it.
    function managerCoreTui(name, args, done) {
        const key = "core/" + name;
        return Logic.tuiShownAnswer(key, tuis.openCore(name, args, done));
    }

    // The compositor places anchored surfaces relative to the item's own
    // window. An instance without a screen uses the focused monitor.
    function origin(ctx, anchor) {
        if (anchor === undefined || anchor === null) return ctx.screen ? { anchor: null, screen: ctx.screen } : null;
        const window = anchor.Window.window;
        let focused = window !== null ? window.activeFocusItem : null;
        for (let at = anchor; at !== null && at !== undefined; at = at.parent) {
            if (at.initialFocus !== undefined && at.initialFocus !== null) {
                focused = at.initialFocus;
                break;
            }
        }
        return {
            anchor: anchor,
            screen: ctx.screen,
            returnFocus: focused,
            returnFocusWasVisual: focused !== null && focused.visualFocus === true
        };
    }

    // run: a detached process from an argument list. No shell parses it.
    // `ok` means the list was handed to Quickshell; a program that fails to
    // start is not reported back. The program does not inherit
    // VGSHELL_RUNNER_PID, the variable that marks the shell's own processes: a
    // terminal the user opens from the shell is not the shell, and
    // `vgshell pkg run` refuses a caller that carries it. A null
    // value removes a variable from the inherited environment.
    function runDetached(argv) {
        if (!Array.isArray(argv) || argv.length === 0 || argv.some(a => typeof a !== "string" || a.length === 0))
            return "refused: argv=" + JSON.stringify(argv);
        Quickshell.execDetached({ command: argv, environment: { VGSHELL_RUNNER_PID: null } });
        return "ok";
    }

    // Whether `polkitRegister` is between destroying the agent and building
    // the next one.
    property bool polkitRebuilding: false

    // The polkit capability's `register`: asks polkitd again for an agent it
    // has not accepted. A PolkitAgent registers once, when it is built, so
    // the core destroys it and builds the next one, in a later turn; the
    // holder reads no agent in
    // between and then the new one, through `agent` and `registered`. A
    // registered agent stays as it is, which keeps a live request. Answers
    // `ok` once the agent is destroyed, `registered`, or `refused:
    // polkit=absent` while there is no agent: no plugin holds the
    // capability, or the next agent is not built yet.
    function polkitRegister() {
        if (polkitLoader.item === null) return "refused: polkit=absent";
        if (polkitLoader.item.isRegistered) return "registered";
        polkitRebuilding = true;
        return "ok";
    }

    // Called in the turn after the destroyed agent's: the next one may be
    // built. The function is the core's own, since a call queued from the
    // destroyed agent's own scope is dropped with it.
    function polkitRebuilt() {
        polkitRebuilding = false;
    }

    LazyLoader {
        id: polkitLoader
        active: root.polkitHeld && !root.polkitRebuilding
        // Each request that went live, counted for the lending record, so
        // a validation row can read that none ever did.
        PolkitAgent {
            onIsActiveChanged: if (isActive) root.polkitFlows += 1
            Component.onDestruction: if (root.polkitRebuilding) Qt.callLater(root.polkitRebuilt)
        }
    }

    // Every capability's live state, for the validation rows and for
    // diagnosing a plugin: who holds what, and which core objects exist.
    function lentJson() {
        const holders = {};
        for (const name of Object.keys(held)) holders[name] = holderIds(name);
        return JSON.stringify({
            holders: holders,
            shortcuts: Object.keys(shortcuts.shortcuts).sort(),
            idle: idleWatches.record(),
            idlePause: idleWatches.pauseRecord(),
            ipcTargets: Object.keys(commands.ipcTargets).sort(),
            subscribers: notifications.subscribers.map(s => s.id),
            notificationServer: notifications.server !== null,
            polkitAgent: polkitLoader.item !== null,
            polkitRegistered: polkitLoader.item !== null && polkitLoader.item.isRegistered,
            polkitFlows: root.polkitFlows,
            lock: { requested: sessionLock.lockRequested, secure: sessionLock.lockSecure, content: sessionLock.lockContent !== null, cause: sessionLock.lockCause },
            cover: coverPresentation.record(),
            layers: Layers.record(),
            freeze: ScreenFreeze.record(),
            status: PluginStatus.record(),
            theme: themes.record(),
            tui: tuis.record(),
            system: systemSteps.record(),
            sudo: sudoGrant.record(),
            bluetoothAgent: bluetoothAgent.record(),
            dictation: dictation.record(),
            notices: Notices.record(),
            sounds: Sounds.record(),
            hyprland: hyprlandState.record(),
            monitors: monitorState.record()
        });
    }
}
