import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "HyprlandState.js" as State
import "PluginLogic.js" as Logic

// Owns the reads behind the `hyprland` capability: Hyprland's input
// devices, its value of each option a manifest may map a setting to, the
// options the layer wrote that read back otherwise, the values the user's
// configuration gave them, the keys something other than the
// layer binds and where the user's configuration binds each, the
// permission rules and options the user's configuration sets, and the
// user's workspace rules. It also runs
// the edit that takes such a bind line out of the user's file or puts it
// back, then reloads Hyprland. HyprlandState.js judges every
// reply; this runs the reads while `active` and holds the last answers.
// Hyprland posts `configreloaded` after each reload and `activelayout` when
// a keyboard comes, goes or switches layout, but nothing when a pointer
// comes or goes, so a change in /dev/input also reads the devices again.
// A failed read is logged
// and returns that member to null.
Scope {
    id: root

    // Whether anything needs the reads: the layer publisher or a plugin
    // holds `hyprland`, or key capture asked who holds a key.
    property bool active: false
    // HyprlandLayer.qml binds these from its render: the options written,
    // the applied groups' options written for the core, under id "",
    // option conflicts, and the descriptions of the binds written.
    property var written: []
    property var appearanceWritten: []
    property var optionConflicts: []
    property var layerBinds: []
    // The layer's permission state, HyprlandLayer.permissionLines' `state`,
    // which HyprlandLayer.qml binds; the declaring plugin reads its `state`.
    property var permissionState: null
    // State.userPermissions' reply: the permission rules and options the
    // user's configuration set as Hyprland last loaded it, which the layer
    // records (HyprlandLayer.USER_PERMISSIONS); null until the first read
    // answers. Read on activation and after each reload.
    property var userPermissions: null
    // State.workspaceRules' rules: the enabled workspace rules Hyprland
    // last loaded, null until the first read answers and after a failed
    // read. Read on activation and after each reload. A reload that
    // parses clears the rules and runs the configuration again before it
    // posts configreloaded; one that fails to parse keeps them. A rule
    // added at runtime, such as a pad's fit or a `hyprctl eval`, raises
    // no event, so no read follows it, and a reload that parses drops it
    // unless the configuration adds it again.
    // https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/config/lua/ConfigManager.cpp#L668-L730
    property var workspaceRules: null

    // devicesState's devices, null until read while active.
    property var devices: null
    property string devicesFailure: ""
    // The touchpad names the layer writes a per-device option for, null
    // while the devices are unread.
    readonly property var touchpads: State.touchpads(devices)
    // [{ id, path }] for each written option Hyprland reads back otherwise,
    // and the keys bound by something other than the layer; null while
    // unread or after a failed read.
    property var overriddenRows: null
    // State.optionValues' values, read with overriddenRows; null alike.
    property var optionValues: null
    property bool optionsPending: false
    readonly property var displayWake: Logic.frozenJson(State.displayWake(optionValues))
    property var foreignKeys: null
    // Only key and description from the same binds reply. Settings names the
    // user's action without copying its dispatcher or command into a hint.
    property var foreignBindRows: null
    // [{ id, path, value }] for each written option the user's
    // configuration gave another value, which the layer then replaced; null
    // while unread or after a failed read.
    property var userValueRows: null
    // The last binds read's keyed failure, "" once one succeeds.
    property string bindsFailure: ""
    // State.userBinds' binds, where the user's configuration binds each
    // key; null while unread or after a failed read.
    property var userBindRows: null
    // Whether a re-read of the binds reply (foreignKeys, foreignBindRows)
    // or of the user's binds (userBindRows) is out. A re-read keeps the
    // last answer readable, so an open window keeps naming the user's line
    // through a reload; the layer admits keys only from readings that are
    // not pending, so it never takes old user binds under a new keymap
    // revision.
    property bool bindsPending: false
    property bool userBindsPending: false
    // The existing post-configerrors bind eval also reports the executed
    // main Lua source. This evidence is usable only with current binds.
    property bool userBindsDefaultConfig: false
    property bool userBindsMainMatches: false
    readonly property bool activeDefaultConfig: !userBindsPending && userBindsDefaultConfig
    readonly property bool mainMatches: !userBindsPending && userBindsMainMatches
    // The bind line edit running, { done, said }, or null.
    property var bindEdit: null
    // A bind edit's reload, held while `layerHeld` stands, as the layer
    // holds its own: a reload while Hyprland lists FALLBACK aborts Hyprland
    // 0.57. The edit answers at once, since its answer never carried the
    // reload's result, and the reload runs once the hold ends. It is held
    // here, not in the layer's machine, because that machine reloads only
    // for its own write and Connect, and this reload answers an edit the
    // layer never sees.
    property bool bindReloadOwed: false
    // MonitorState's reload hold (MonitorState.qml, layerHeld, with its
    // REVISIT), which Capabilities.qml hands in; held until it does.
    property bool layerHeld: true
    readonly property bool bindReloadRunning: bindReloader.running
    onLayerHeldChanged: if (!layerHeld && bindReloadOwed && !bindReloader.running) {
        bindReloadOwed = false;
        bindReloader.running = true;
    }
    // The user's configuration directory and Hyprland directory, as
    // bin/vgshell names them.
    readonly property string configDir: Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") || "") + "/.config"
    readonly property string hyprDir: configDir + "/hypr"
    property var keyResolution: null
    property var keyQueue: []
    property int keyRequestSerial: 0
    readonly property bool resolvingKeys: keyResolution !== null || keyResolver.running || keyQueue.length !== 0
    property int keymapRevision: 0
    // The errors belong to the latest observed reload, not to whichever
    // Lua state remains after it. An unread result is not a clean reload.
    property var configErrors: null
    readonly property var configErrorsState: State.configErrorState(configErrors)
    property int diagnosticsSerial: 0
    property int diagnosticsPending: 0
    property int clearReloadSerial: 0
    property var clearReload: null
    property int clearErrorsRevision: -1
    property bool externalConfigReload: false

    onActiveChanged: {
        if (active) {
            readDevices();
            readOptions();
            readBinds();
            readWorkspaceRules();
            readConfigErrors();
            return;
        }
        const token = keyResolution === null ? null : keyResolution.token;
        const helperToken = keyResolver.requestToken;
        const waiting = keyQueue;
        keyQueue = [];
        const refusal = { ok: false, error: "refused: keymap=inactive" };
        finishKeys(token, refusal);
        for (const pending of waiting) answerKeys(pending, refusal);
        if (keyResolver.requestToken === helperToken) keyResolver.running = false;
        devices = null;
        devicesFailure = "";
        overriddenRows = null;
        optionValues = null;
        optionsPending = false;
        userValueRows = null;
        foreignKeys = null;
        foreignBindRows = null;
        bindsFailure = "";
        userBindRows = null;
        userBindsDefaultConfig = false;
        userBindsMainMatches = false;
        bindsPending = false;
        userBindsPending = false;
        userPermissions = null;
        workspaceRules = null;
        configErrors = null;
        clearReload = null;
        clearErrorsRevision = -1;
        externalConfigReload = false;
    }

    // The capability for one instance; it holds nothing to release.
    function provider(ctx) {
        return Object.freeze({
            get layerGlass() { return Logic.frozenJson(root.layerGlass); },
            refreshLayerGlass: () => root.refreshLayerGlass(),
            retryLayerGlass: () => root.retryLayerGlass(),
            get overridden() { return root.overriddenFor(ctx.id); },
            get userValues() { return root.userValuesFor(ctx.id); },
            get values() { return root.optionValues === null ? null : Logic.frozenJson(State.unwrittenValues(ctx.manifest.hyprland === undefined ? undefined : ctx.manifest.hyprland.options, root.written, ctx.id, root.optionValues, root.appearanceWritten)); },
            get displayWake() { return root.displayWake; },
            get devices() { return root.devices === null ? null : Logic.frozenJson(root.devices); },
            get foreignBinds() { return root.foreignKeys === null ? null : Logic.frozenJson(root.foreignKeys); },
            get permissions() { return root.permissionState !== null && root.permissionState.id === ctx.id ? root.permissionState.state : null; },
            get workspaceRules() { return root.workspaceRules === null ? null : Logic.frozenJson(root.workspaceRules); },
            checkTextKeyboard: done => {
                const file = ctx.manifest.hyprland?.textKeyboard;
                if (!ctx.active || file === undefined) return;
                if (!root.active || keyboardReader.currentRequest !== null) {
                    done(false);
                    return;
                }
                keyboardReader.read(State.textKeyboardRequest(file), { file: file, done: ready => {
                    if (ctx.active) done(ready);
                } });
            },
            resolveKeys: (keys, done) => {
                if (!ctx.active) return;
                root.resolveKeys(keys, value => { if (ctx.active) done(State.pluginKeys(value)); }, ctx);
            },
            switchKeyboardLayout: target => Compositor.switchLayout(target)
        });
    }

    // The core owns this operation beyond a pane's lifetime. Reads are
    // event-driven through the existing reader, never a plugin poller.
    property var layerGlassRunner: null
    property string layerGlassUser: ""
    property bool layerGlassUserFailed: false
    property bool layerGlassClaimed: false
    readonly property bool layerGlassIntent: Theme.appearanceState.values.layerGlass === true
    readonly property string layerGlassSetupDisabledReason: State.layerGlassSetupDisabledReason(Theme.appearanceState.values.glassEnabled)
    readonly property var layerGlassPermission: configErrorsState.error !== ""
        ? { kind: "unread", reason: configErrorsState.reason } : State.layerGlassPermission(optionValues, permissionState)
    property var layerGlassObserved: ({ kind: "checking", reason: "Checking plugin state.", loaded: null })
    property var layerGlassOperation: ({ phase: "idle" })
    property var layerGlassRequest: ({ generation: 0, enabled: null })
    property int layerGlassSerial: 0
    property int layerGlassGeneration: 0
    property int layerGlassReadGeneration: 0
    property var layerGlassFacts: ({})
    // The writer's acknowledgement of the current render, or null.
    property var layerGlassApplication: null
    property string layerGlassProof: "pending"
    property var layerGlassReadApplication: null
    signal configurationReloaded()
    signal layerGlassVerificationRequested(bool reload, bool retry)
    readonly property bool layerGlassHeld: layerGlassOperation.phase !== "idle" || layerGlassIntent || layerGlassClaimed
    readonly property var layerGlass: ({ observed: layerGlassUserFailed && layerGlassIntent
        ? Object.assign({}, layerGlassObserved, { kind: "unread", reason: "VGS could not check Lens effect. Choose Check again." })
        : layerGlassObserved.loaded === false && layerGlassIntent && layerGlassPermission.kind !== "allowed"
            ? Object.assign({}, layerGlassObserved, { kind: "permission", reason: layerGlassPermission.reason })
        : layerGlassObserved.kind === "shaders-pending" && layerGlassSetupDisabledReason !== ""
            ? Object.assign({}, layerGlassObserved, { reason: layerGlassSetupDisabledReason }) : layerGlassObserved,
        operation: { phase: layerGlassOperation.phase,
        reason: layerGlassOperation.reason || "" }, requested: layerGlassIntent,
        configProblem: configErrorsState.reason,
        proof: layerGlassIntent && Theme.glassStyle === "clear" && layerGlassSetupDisabledReason === ""
            ? { kind: layerGlassProof, reason: State.layerGlassProofReason(layerGlassProof) } : null,
        disabledReason: layerGlassSetupDisabledReason })

    // Clear draws its faint body only while the compositor's layer glass
    // shades it. A fresh plugin/configerrors read must follow the writer's
    // acknowledgement of these same rules, not the previous style's.
    Binding {
        target: Theme
        property: "layerGlassInput"
        value: root.layerGlassIntent && root.layerGlassApplication !== null
            && root.layerGlassApplication === root.layerGlassReadApplication
            && root.layerGlassApplication.style === Theme.glassStyle
            && root.layerGlassSetupDisabledReason === ""
            && root.clearErrorsRevision === root.keymapRevision
            && root.configErrors !== null && root.configErrors.ok && root.configErrors.value.length === 0
            && !root.layerGlass.observed.stale && root.layerGlass.observed.kind === "eligible"
    }

    onLayerGlassApplicationChanged: if (layerGlassApplication !== null && layerGlassHeld) refreshLayerGlass(false)
    onLayerGlassHeldChanged: if (layerGlassHeld) refreshLayerGlass()
    onLayerGlassSetupDisabledReasonChanged: if (layerGlassSetupDisabledReason !== "") advanceLayerGlass()
    onLayerGlassIntentChanged: {
        if (layerGlassOperation.phase !== "idle" && layerGlassOperation.phase !== "committing"
                && layerGlassOperation.intent !== layerGlassIntent)
            finishLayerGlass(false, "This setting changed while VGS was working. Choose Check again.");
        if (layerGlassHeld) refreshLayerGlass();
    }
    function layerGlassValid(generation) {
        const op = layerGlassOperation;
        const manifest = Registry.manifests[op.id];
        return State.layerGlassCurrent(op, generation, manifest === undefined || !Registry.isEnabled(op.id) ? "" : manifest.__revision, layerGlassIntent);
    }
    function refreshLayerGlass(refreshOptions) {
        if (!active && !layerGlassHeld) return;
        layerGlassObserved = Object.assign({}, layerGlassObserved, { stale: true });
        layerGlassReadApplication = layerGlassApplication;
        if (refreshOptions !== false) readOptions();
        layerGlassReadGeneration++;
        layerGlassFacts = {};
        layerGlassReader.read(State.LAYER_GLASS_REQUESTS.username, { generation: layerGlassReadGeneration, key: "username" });
    }
    function retryLayerGlass() {
        if (layerGlassOperation.phase === "idle") layerGlassOperation = { phase: "idle" };
        refreshLayerGlass();
        // Acknowledgement without a reload event cannot establish proof.
        // Let an explicit retry recover if the event was lost.
        if (clearReload !== null && clearReload.acknowledged && keymapRevision === clearReload.revision) {
            clearReload = null;
            readConfigErrors();
        } else retryConfigErrors();
        layerGlassVerificationRequested(clearErrorsRevision !== keymapRevision, true);
    }
    function nextLayerGlassRead(request, text, failure) {
        if (request.generation !== layerGlassReadGeneration) return;
        const facts = Object.assign({}, layerGlassFacts);
        facts[request.key] = State.layerGlassRead(request.key, text, failure);
        layerGlassFacts = facts;
        if (request.key === "username") {
            if (facts.username.ok) layerGlassUser = facts.username.value;
            layerGlassUserFailed = layerGlassUser === "" && !facts.username.ok;
        }
        const keys = ["username", "plugins", "status"];
        const next = keys.indexOf(request.key) + 1;
        if (next < keys.length) {
            layerGlassReader.read(State.LAYER_GLASS_REQUESTS[keys[next]], { generation: request.generation, key: keys[next] });
            return;
        }
        finishLayerGlassRead();
    }

    function finishLayerGlassRead() {
        if (!layerGlassObserved.stale || configErrors === null || layerGlassFacts.status === undefined) return;
        const facts = Object.assign({}, layerGlassFacts, { errors: configErrors });
        layerGlassFacts = facts;
        let observed = State.layerGlassObservation(facts);
        if (layerGlassOperation.phase === "idle" && observed.loaded === true && layerGlassClaimed && !layerGlassIntent)
            observed = { kind: "residual", loaded: true, reason: "Lens effect is still running. Choose Turn off." };
        layerGlassObserved = Object.assign({}, observed, { stale: false });
        advanceLayerGlass();
    }
    function chooseLayerGlass(ctx, enabled, tuiName, controlName, done, rebuild) {
        const previous = layerGlassOperation;
        const pendingOff = enabled === false && previous.phase === "verifying" && previous.on
            && layerGlassObserved.kind === "shaders-pending";
        if (previous.phase !== "idle" && !pendingOff) return "refused: layer-glass=busy";
        if (!ctx.active || typeof done !== "function" || typeof enabled !== "boolean") return "refused: layer-glass=caller";
        if (enabled && layerGlassSetupDisabledReason !== "") return "refused: layer-glass=glass-off";
        if (configErrorsState.error !== "") return configErrorsState.error;
        const manifest = Registry.manifests[ctx.id];
        if (manifest === undefined || !Registry.isEnabled(ctx.id) || manifest.__revision !== ctx.manifest.__revision) return "refused: layer-glass=plugin";
        const verb = enabled ? (rebuild ? "rebuild" : "prepare") : "disable";
        const declared = Logic.tuiRunFor(manifest, true, Registry.sourceDir, layerGlassRunner.runner(), enabled ? tuiName : controlName, [], [verb]);
        if (!declared.ok) return declared.answer || "refused: layer-glass=tui";
        if (enabled) {
            const cleanup = Logic.tuiRunFor(manifest, true, Registry.sourceDir, layerGlassRunner.runner(), controlName, [], ["disable"]);
            if (!cleanup.ok) return cleanup.answer || "refused: layer-glass=tui";
        }
        const generation = ++layerGlassGeneration;
        layerGlassClaimed = true;
        layerGlassOperation = { phase: "checking", generation: generation, revision: manifest.__revision, intent: layerGlassIntent,
            id: ctx.id, name: tuiName, control: controlName, on: enabled, done: done, wasLoaded: null, verb: verb,
            keepRequest: !enabled && layerGlassRequest.enabled === true ? layerGlassRequest : null };
        // Off supersedes a pending first draw, but retains its safe applied
        // configuration until unload succeeds. Declining unload keeps it too.
        if (pendingOff && typeof previous.done === "function")
            previous.done({ ok: false, kind: "canceled", reason: "Layer-glass verification was canceled." });
        refreshLayerGlass();
        return "ok";
    }
    function runLayerGlassManager(verb) {
        const op = layerGlassOperation;
        if (!layerGlassValid(op.generation)) { finishLayerGlass(false, "This setting changed while VGS was working. Choose Check again."); return; }
        layerGlassOperation = Object.assign({}, op, { phase: "manager", verb: verb });
        const name = verb === "enable" || verb === "disable" ? op.control : op.name;
        const answer = layerGlassRunner.request(op.id, Registry.manifests[op.id], { name: name, args: [verb], ctx: null,
            current: () => root.layerGlassValid(op.generation), done: result => {
            if (root.layerGlassOperation.generation !== op.generation) return;
            root.layerGlassOperation = Object.assign({}, root.layerGlassOperation, { phase: "verifying-manager", managerResult: result });
            root.refreshLayerGlass();
        } });
        if (answer !== "ok") finishLayerGlass(false, "The setup window did not open. Try again.");
    }
    function failLayerGlass(reason) {
        const op = layerGlassOperation;
        if (op.on && op.wasLoaded === false && layerGlassObserved.loaded === true) {
            layerGlassOperation = Object.assign({}, op, { on: false, compensating: true, failure: reason,
                keepRequest: layerGlassRequest.enabled === true ? layerGlassRequest : op.keepRequest });
            runLayerGlassManager("disable");
        } else finishLayerGlass(false, reason);
    }
    function advanceLayerGlass() {
        const op = layerGlassOperation;
        // A verifying operation already knows whether it loaded the
        // plugin; cancel without waiting for another read or a draw.
        if (op.phase === "verifying" && op.on && layerGlassSetupDisabledReason !== "") {
            failLayerGlass(layerGlassSetupDisabledReason);
            return;
        }
        if ((op.phase === "arming" || op.phase === "applying") && configErrorsState.error !== "") {
            failLayerGlass(configErrorsState.reason);
            return;
        }
        if (op.phase === "idle" || layerGlassObserved.stale || optionsPending) return;
        if (!layerGlassValid(op.generation)) { finishLayerGlass(false, "This setting changed while VGS was working. Choose Check again."); return; }
        // Let any started manager or apply finish and be read back first.
        // A first load that landed still needs the ordinary compensation.
        if (op.on && layerGlassSetupDisabledReason !== ""
                && ["checking", "verifying-manager", "verifying-load"].indexOf(op.phase) !== -1) {
            failLayerGlass(layerGlassSetupDisabledReason);
            return;
        }
        const observed = layerGlassObserved;
        if (op.phase === "checking") {
            if (configErrorsState.kind !== "clean") {
                if (configErrorsState.error !== "") finishLayerGlass(false, configErrorsState.reason);
                return;
            }
            if (observed.loaded === null || !layerGlassFacts.username.ok) { finishLayerGlass(false, "VGS could not check Lens effect. Choose Check again."); return; }
            if (op.on && observed.loaded === false && layerGlassPermission.kind !== "allowed") {
                finishLayerGlass(false, layerGlassPermission.reason);
                return;
            }
            layerGlassOperation = Object.assign({}, op, { wasLoaded: observed.loaded });
            if (op.on) {
                // A saved-On rebuild must not reload the binary during a
                // concurrent theme/config render while Hyprpm replaces it.
                layerGlassOperation = Object.assign({}, layerGlassOperation, { phase: "arming" });
                layerGlassRequest = { generation: op.generation, cycle: ++layerGlassSerial, enabled: true, load: false };
            } else runLayerGlassManager(op.verb);
        } else if (op.phase === "verifying-manager") {
            const result = op.managerResult;
            if (result.code !== 0) {
                failLayerGlass(result.code === 10 || result.code === 130 || result.reason === "unstarted"
                    ? "The setup was canceled or did not start. Try again." : "The setup failed. Choose Check again, then try again.");
                return;
            }
            if (op.verb === "enable") {
                if (observed.loaded !== true) { failLayerGlass("Lens effect stopped during the setup. Choose Check again."); return; }
                layerGlassOperation = Object.assign({}, op, { phase: "verifying" });
                advanceLayerGlass();
                return;
            }
            if (op.verb === "disable" ? observed.loaded !== false : observed.loaded === null) {
                failLayerGlass("VGS could not check Lens effect. Choose Check again.");
                return;
            }
            if (configErrorsState.error !== "") { failLayerGlass(configErrorsState.reason); return; }
            if (op.on && observed.loaded === false && layerGlassPermission.kind !== "allowed") {
                finishLayerGlass(false, layerGlassPermission.reason);
                return;
            }
            const request = { generation: op.generation, cycle: ++layerGlassSerial, enabled: op.on };
            layerGlassOperation = Object.assign({}, op, { phase: "applying", keepRequest: op.on ? request : op.keepRequest });
            layerGlassRequest = request;
        } else if (op.phase === "verifying-load") {
            // The preparation TUI never loads an absent plugin. Native
            // declaration reconciliation reparses the writer's configuration
            // before Hyprpm records the enabled state.
            if (["eligible", "shaders-pending"].indexOf(observed.kind) === -1) { failLayerGlass(observed.reason); return; }
            runLayerGlassManager("enable");
        } else if (op.phase === "verifying") {
            if (configErrorsState.kind !== "clean") {
                if (configErrorsState.error !== "") failLayerGlass(configErrorsState.reason);
                return;
            }
            // Hyprglass compiles lazily at the first matching layer draw
            // (v1.1.1 GlassLayerSurface.cpp draw). The Glass pane is a
            // native window, so keep this request for an explicit Check again.
            if (op.on && observed.kind === "shaders-pending") return;
            if (op.on ? observed.kind !== "eligible" : observed.loaded !== false) { failLayerGlass(observed.reason); return; }
            if (op.compensating) {
                layerGlassOperation = Object.assign({}, op, { keepRequest: null });
                finishLayerGlass(false, op.failure);
                return;
            }
            layerGlassOperation = Object.assign({}, op, { phase: "committing" });
            const answer = Config.writeUser(Logic.withAppearance(Config.user, Config.effective, "layerGlass", op.on ? true : undefined));
            if (answer !== "ok") {
                failLayerGlass("Lens effect changed, but VGS could not save your choice. Choose Check again.");
                return;
            }
            finishLayerGlass(true, "");
        }
    }
    // Acknowledgement binds the exact writer cycle, not just a reload event.
    function layerGlassLayerDone(generation, cycle, enabled, failure) {
        const op = layerGlassOperation;
        if ((op.phase !== "applying" && op.phase !== "arming") || generation !== op.generation || cycle !== layerGlassRequest.cycle) return;
        if (failure !== "") { failLayerGlass("VGS could not turn on Lens effect. Look for an error in your Hyprland config."); return; }
        if (enabled !== op.on) { finishLayerGlass(false, "This setting changed while VGS was working. Choose Check again."); return; }
        if (op.phase === "arming") {
            if (layerGlassSetupDisabledReason !== "") failLayerGlass(layerGlassSetupDisabledReason);
            else runLayerGlassManager(op.verb);
            return;
        }
        layerGlassOperation = Object.assign({}, op, { phase: op.on ? "verifying-load" : "verifying" });
        refreshLayerGlass();
    }
    function finishLayerGlass(ok, reason) {
        const op = layerGlassOperation;
        if (!ok && op.compensating && reason !== op.failure) reason = op.failure + " " + reason;
        layerGlassOperation = { phase: "idle", reason: reason };
        layerGlassRequest = !ok && op.keepRequest !== null && op.keepRequest !== undefined
            ? op.keepRequest : { generation: 0, enabled: null };
        if (ok && !op.on) layerGlassClaimed = false;
        if (typeof op.done === "function") op.done({ ok: ok, kind: ok ? "saved" : "failed", reason: reason });
        if (layerGlassHeld) refreshLayerGlass();
    }
    Connections {
        target: Registry
        function onManifestsChanged() {
            const op = root.layerGlassOperation;
            if (op.phase !== "idle" && !root.layerGlassValid(op.generation)) root.finishLayerGlass(false, "This setting changed while VGS was working. Choose Check again.");
        }
    }
    HyprctlReader {
        id: layerGlassReader
        label: "layer-glass"
        onReadDone: (request, text, failure) => root.nextLayerGlassRead(request, text, failure)
    }

    function record() {
        return { active: root.active };
    }

    function readDevices() {
        if (!active) return;
        devicesReader.read(keyResolution === null ? State.DEVICES_REQUEST : State.KEYS_REQUEST,
            keyResolution === null ? null : keyResolution.token);
    }

    function resolveKeys(keys, done, ctx) {
        if (typeof done !== "function") throw new Error("refused: keymap=callback");
        if (!active) { done({ ok: false, error: "refused: keymap=busy" }); return; }
        // The token crosses HyprctlReader's `var` signal argument, a QVariant,
        // which does not promise a plain object's reference identity. A
        // string never reused compares by value on every side of it.
        keyRequestSerial++;
        const token = "keys:" + keyRequestSerial;
        const pending = { token: token, keys: keys, done: done,
            release: ctx === undefined ? null : ctx.onDispose(() => root.cancelKeys(token)) };
        keyQueue = keyQueue.concat([pending]);
        startKeys();
    }

    // Only the head owns the shared reader. Each turn reads fresh facts;
    // the caller's timeout continues to run while its request waits.
    function startKeys() {
        if (!active || keyResolution !== null || keyResolver.running || keyQueue.length === 0) return;
        keyResolution = keyQueue[0];
        keyQueue = keyQueue.slice(1);
        readDevices();
    }

    function ownsKeys(token) {
        return token !== null && keyResolution !== null && keyResolution.token === token;
    }

    function finishKeys(token, value) {
        if (!ownsKeys(token)) return;
        const pending = keyResolution;
        keyResolution = null;
        answerKeys(pending, value);
        startKeys();
    }

    function answerKeys(pending, value) {
        // Remove ownership before release, which itself runs the cleanup.
        if (pending.release !== null) pending.release();
        try { pending.done(value); }
        catch (e) { console.error("hyprland: keymap=callback error=" + e); }
    }

    function cancelKeys(token) {
        const refusal = { ok: false, error: "refused: keymap=inactive" };
        if (ownsKeys(token)) {
            finishKeys(token, refusal);
            if (keyResolver.requestToken === token) keyResolver.running = false;
            return;
        }
        const index = keyQueue.findIndex(pending => pending.token === token);
        if (index === -1) return;
        const pending = keyQueue[index];
        keyQueue = keyQueue.filter(entry => entry.token !== token);
        answerKeys(pending, refusal);
    }

    Process {
        id: keyResolver
        property var completion: null
        property var requestToken: null
        property string requestText: ""
        command: ["python3", "-I", Quickshell.shellDir + "/../bin/lib/xkb-keys.py"]
        clearEnvironment: true
        environment: ({ PATH: Quickshell.env("PATH") || "/usr/bin:/bin", LANG: "C.UTF-8" })
        stdinEnabled: true
        stdout: StdioCollector { id: keyOutput }
        onStarted: { write(requestText); stdinEnabled = false; }
        onExited: (code, status) => { completion = { token: requestToken, code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            const token = done === null ? requestToken : done.token;
            completion = null;
            if (requestToken === token) requestToken = null;
            if (!root.ownsKeys(token)) { root.startKeys(); return; }
            const value = done !== null && (done.code === 0 || done.code === 1)
                ? State.resolvedKeys(keyOutput.text, root.keyResolution.keys.length, true)
                : { ok: false, error: "refused: keymap=resolver-failed" };
            root.finishKeys(token, done !== null && done.code === 1 && value.ok
                ? { ok: false, error: "refused: keymap=resolver-failed" } : value);
        }
    }
    function readOptions() {
        if (!active) return;
        optionsPending = true;
        optionsReader.read(State.OPTIONS_REQUEST, written.concat(appearanceWritten));
    }

    function readBinds() {
        if (!active) return;
        // HyprctlReader drops an in-flight reply when a new read is queued,
        // so each reader's next answer is the one for this read.
        bindsPending = true;
        userBindsPending = true;
        bindsReader.read(State.BINDS_REQUEST, null);
    }

    // Lua diagnostics clear Hyprland's error buffer (v0.57.1,
    // ConfigManager.cpp CConfigManager::eval). An eval can finish before
    // the reload event reaches this process even if it ran after that
    // reload. Fence only our own reload, before sending it, after every
    // diagnostic's reply. Keep eval requests out until its errors are read.
    function beginClearReload() {
        clearErrorsRevision = -1;
        if (!active || diagnosticsPending !== 0) return 0;
        const serial = ++clearReloadSerial;
        externalConfigReload = false;
        clearReload = { serial: serial, revision: keymapRevision, acknowledged: false };
        return serial;
    }

    function finishClearReload(serial, succeeded) {
        if (clearReload === null || clearReload.serial !== serial) return;
        clearReload = succeeded ? Object.assign({}, clearReload, { acknowledged: true }) : null;
        readConfigErrors();
    }

    function readConfigErrors() {
        if (!active) return;
        const reload = clearReload;
        if (reload !== null && !State.clearReloadReady(reload, keymapRevision)) return;
        configErrorsReader.read(State.LAYER_GLASS_REQUESTS.errors,
            { revision: keymapRevision, reload: reload === null ? 0 : reload.serial });
    }

    function retryConfigErrors() {
        if (configErrorsState.kind !== "unread") return false;
        configErrors = null;
        readBinds();
        readConfigErrors();
        return true;
    }

    function finishConfigErrors(request, text, failure) {
        if (!active || request.revision !== keymapRevision
                || request.reload !== (clearReload === null ? 0 : clearReload.serial)) return;
        const errors = State.layerGlassRead("errors", text, failure);
        const verdict = State.configErrorState(errors);
        const reload = clearReload;
        configErrors = errors;
        if (reload !== null) {
            if (verdict.kind === "clean" && keymapRevision === reload.revision + 1) clearErrorsRevision = keymapRevision;
            clearReload = null;
        }
        if (verdict.kind === "clean") {
            const diagnostic = { serial: ++diagnosticsSerial, revision: keymapRevision };
            diagnosticsPending = 3;
            userValuesReader.read(State.USER_VALUES_REQUEST,
                Object.assign({ written: written.concat(appearanceWritten) }, diagnostic));
            userBindsReader.read(State.USER_BINDS_REQUEST, diagnostic);
            userPermissionsReader.read(State.USER_PERMISSIONS_REQUEST, diagnostic);
            if (externalConfigReload || reload !== null && clearErrorsRevision !== keymapRevision) {
                externalConfigReload = false;
                layerGlassVerificationRequested(true, false);
            }
        } else {
            if (verdict.kind === "unread") console.error("hyprland: " + verdict.error);
            userValueRows = null;
            userBindRows = null;
            userBindsDefaultConfig = false;
            userBindsMainMatches = false;
            userBindsPending = false;
            userPermissions = { ok: false, error: verdict.error };
            const phase = layerGlassOperation.phase;
            if (phase === "arming" || phase === "applying") failLayerGlass(verdict.reason);
        }
        finishLayerGlassRead();
    }

    function currentDiagnostic(request) {
        if (request.serial !== diagnosticsSerial) return false;
        diagnosticsPending--;
        return active && request.revision === keymapRevision && configErrorsState.kind === "clean";
    }

    function readWorkspaceRules() {
        if (!active) return;
        workspaceRulesReader.read(State.WORKSPACE_RULES_REQUEST, null);
    }

    // The user's binds of KEY, as hyprlandKey writes it: [{ file, line,
    // text, removable, place, config }], `place` the file as a notice names
    // it and `config` its path under the configuration directory, which
    // `vgshell edit` opens, or "" for a file outside it.
    function userBindsFor(key, identities) {
        const home = Quickshell.env("HOME") || "";
        return State.matchingUserBinds(root.userBindRows, key, identities)
            .map(row => ({ key: row.key, file: row.file, line: row.line, text: row.text, removable: row.removable, place: State.bindPlace(row.file, home),
                config: row.file.indexOf(root.configDir + "/") === 0 ? row.file.slice(root.configDir.length + 1) : "" }));
    }

    // Run `vgshell hypr ARGS`, a bind line edit, then reload Hyprland, and
    // answer DONE with { ok: true, said } or { ok: false, error }; one edit
    // at a time.
    function editBinds(args, done) {
        if (bindEdit !== null || bindReloader.running) { done({ ok: false, error: "refused: user-bind=busy" }); return; }
        bindEdit = { done: done, said: "" };
        bindEditor.command = [Quickshell.shellDir + "/../bin/vgshell", "hypr"].concat(args);
        bindEditor.running = true;
    }

    function finishEdit(value) {
        const pending = bindEdit;
        bindEdit = null;
        if (pending !== null) pending.done(value);
    }

    // Each reading is replaced only when it changed, so a reload that
    // changes nothing renders dependents no further.
    function same(a, b) {
        return JSON.stringify(a) === JSON.stringify(b);
    }

    // A plugin's own rows and the core's, id "": the Appearance options
    // every holder may show.
    function overriddenFor(id) {
        if (root.overriddenRows === null && root.optionConflicts.length === 0) return null;
        const rows = (root.overriddenRows === null ? [] : root.overriddenRows).concat(root.optionConflicts);
        const paths = rows.filter(row => row.id === id || row.id === "").map(row => row.path);
        return Logic.frozenJson(paths.filter((path, i, all) => all.indexOf(path) === i));
    }

    function userValuesFor(id) {
        if (root.userValueRows === null) return null;
        return Logic.frozenJson(root.userValueRows.filter(row => row.id === id || row.id === "").map(row => ({ path: row.path, value: row.value })));
    }

    Connections {
        target: root.active ? Hyprland : null
        function onRawEvent(event) {
            if (event.name === "configreloaded") {
                root.clearErrorsRevision = -1;
                root.configErrors = null;
                root.externalConfigReload = root.clearReload === null;
                root.configurationReloaded();
                if (root.layerGlassHeld) root.refreshLayerGlass(false);
                // Hyprland 0.57 builds its bind map from the global input:kb_*
                // options at group 0 and rebuilds it only through
                // InputManager::setKeyboardLayout on a configuration refresh
                // (src/keybinds/Manager.cpp updateXKBTranslationState and
                // src/managers/input/InputManager.cpp, Hyprland 0aa6745).
                // A layout switch moves only a device's group, so only a
                // reload can change a resolved key identity.
                root.keymapRevision++;
                root.readDevices();
                root.readOptions();
                root.readBinds();
                root.readWorkspaceRules();
                root.readConfigErrors();
            } else if (event.name === "activelayout") {
                root.readDevices();
            } else if ((event.name === "openlayer" || event.name === "closelayer") && root.layerGlassHeld
                    && root.layerGlassObserved.kind === "shaders-pending") {
                shadersDrawn.restart();
            }
        }
    }

    HyprctlReader {
        id: configErrorsReader
        label: "configerrors"
        onReadDone: (request, text, failure) => root.finishConfigErrors(request, text, failure)
    }

    // hyprglass builds its shaders on the first draw of a layer it glasses
    // and reports `shaders: pending` until then (VGS-2594's nested run read
    // pending before a material layer mapped and ready after the launcher
    // had drawn); it sends no event when they are built. Clear waits for
    // that reading (Theme.layerGlassReady), so a layer that maps or unmaps
    // while it reads pending, Hyprland's openlayer and closelayer events
    // (https://wiki.hypr.land/IPC/), has layer glass read again once that
    // layer has had time to draw. The next such event reads again if the
    // shaders were still pending.
    Timer {
        id: shadersDrawn
        interval: 500
        onTriggered: if (root.layerGlassHeld && root.layerGlassObserved.kind === "shaders-pending") root.refreshLayerGlass(false)
    }

    // Hyprland can omit activelayout after a keymap reload. Read after
    // VGS's successful queued switch even when that event is absent.
    Connections {
        target: Compositor
        function onKeyboardLayoutSwitched() { root.readDevices(); }
    }

    FolderListModel {
        folder: "file:///dev/input"
        showDirs: false
        nameFilters: ["event*"]
        onCountChanged: root.readDevices()
    }

    HyprctlReader {
        id: devicesReader
        label: "devices"
        onReadDone: (request, text, failure) => {
            if (!root.active) return;
            // The reader's nonnull request is one opaque resolution token.
            // Expired key batches never enter the single-devices parser.
            const keysReply = request !== null;
            if (keysReply && !root.ownsKeys(request)) return;
            const facts = keysReply ? State.keyFacts(text, root.keyResolution.keys) : null;
            // A map policy refusal says nothing about device availability.
            // Read devices normally after completing that key request.
            const read = failure === "" ? facts !== null ? facts.ok ? facts : null : State.devicesState(text)
                : { ok: false, error: failure };
            if (read !== null && !read.ok) {
                root.devices = null;
                root.devicesFailure = read.error;
                console.error("hyprland: " + read.error);
            } else if (read !== null) {
                root.devicesFailure = "";
                if (!root.same(read.devices, root.devices)) root.devices = read.devices;
            }
            if (keysReply) {
                const keyFacts = failure === "" ? facts : { ok: false, error: failure };
                if (!keyFacts.ok) {
                    root.finishKeys(request, keyFacts);
                    Qt.callLater(root.readDevices);
                }
                else {
                    const wire = JSON.stringify(keyFacts.request) + "\n";
                    if (keyResolution.resolving) {
                        if (wire !== keyResolver.requestText) {
                            root.finishKeys(request, { ok: false, error: "refused: keymap=layout-changed" });
                            if (keyResolver.requestToken === request) keyResolver.running = false;
                        }
                    } else {
                        keyResolution = Object.assign({}, keyResolution, { resolving: true });
                        keyResolver.requestToken = request;
                        keyResolver.requestText = wire;
                        keyResolver.stdinEnabled = true;
                        // Process.started supplies stdin on the QML thread:
                        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
                        // A wall timer here also times that thread's delivery
                        // and the scheduler, not just XKB work. The helper owns
                        // its CPU bound; retain this request until its answer.
                        keyResolver.running = true;
                    }
                }
            }
        }
    }

    HyprctlReader {
        id: optionsReader
        label: "options"
        onReadDone: (asked, text, failure) => {
            if (!root.active) return;
            const read = failure === "" ? State.optionValues(text) : { ok: false, error: failure };
            if (!read.ok) {
                root.overriddenRows = null;
                root.optionValues = null;
                console.error("hyprland: " + read.error);
            } else {
                for (const error of read.errors) console.error("hyprland: " + error);
                const overridden = State.overridden(asked, read.values);
                if (!root.same(overridden, root.overriddenRows)) root.overriddenRows = overridden;
                if (!root.same(read.values, root.optionValues)) root.optionValues = read.values;
            }
            root.optionsPending = false;
            root.advanceLayerGlass();
        }
    }

    HyprctlReader {
        id: workspaceRulesReader
        label: "workspace-rules"
        onReadDone: (request, text, failure) => {
            if (!root.active) return;
            const read = failure === "" ? State.workspaceRules(text) : { ok: false, error: failure };
            if (!read.ok) {
                root.workspaceRules = null;
                console.error("hyprland: " + read.error);
            } else if (!root.same(read.rules, root.workspaceRules)) {
                root.workspaceRules = read.rules;
            }
        }
    }

    // The layer's answer is an error's text, so hyprctl exits 7 with it:
    // the reply is judged whatever the exit, and the exit is named only
    // beside a reply that holds no answer.
    HyprctlReader {
        id: userValuesReader
        label: "user-values"
        onReadDone: (asked, text, failure) => {
            if (!root.currentDiagnostic(asked)) return;
            const read = State.userValues(asked.written, text);
            if (!read.ok) {
                root.userValueRows = null;
                console.error("hyprland: " + read.error + (failure === "" ? "" : " " + failure));
            } else if (!root.same(read.values, root.userValueRows)) {
                root.userValueRows = read.values;
            }
        }
    }

    // The layer's record of the user's binds is an error's text, as the
    // user values are.
    HyprctlReader {
        id: userBindsReader
        label: "user-binds"
        onReadDone: (request, text, failure) => {
            if (!root.currentDiagnostic(request)) return;
            const read = State.userBinds(text, root.hyprDir);
            // hyprctl exits 7 for the Lua error carrying this diagnostic.
            // https://github.com/hyprwm/Hyprland/blob/v0.57.1/hyprctl/src/main.cpp#L280-L288
            root.userBindsDefaultConfig = read.ok && read.activeDefaultConfig === true;
            root.userBindsMainMatches = read.ok && read.mainMatches === true;
            if (!read.ok) {
                root.userBindRows = null;
                console.error("hyprland: " + read.error + (failure === "" ? "" : " " + failure));
            } else if (!root.same(read.binds, root.userBindRows)) {
                root.userBindRows = read.binds;
            }
            root.userBindsPending = false;
        }
    }

    HyprctlReader {
        id: keyboardReader
        label: "text-keyboard"
        onReadDone: (request, text, failure) => {
            currentRequest = null;
            request.done(root.active && State.textKeyboardReady(request.file, text));
        }
    }

    // The layer's record of the user's permission rules is an error's text,
    // as the user values are.
    HyprctlReader {
        id: userPermissionsReader
        label: "user-permissions"
        onReadDone: (request, text, failure) => {
            if (!root.currentDiagnostic(request)) return;
            const read = State.userPermissions(text);
            if (!read.ok) console.error("hyprland: " + read.error + (failure === "" ? "" : " " + failure));
            if (!root.same(read, root.userPermissions)) root.userPermissions = read;
        }
    }

    Process {
        id: bindEditor
        property var completion: null
        stdout: StdioCollector { id: bindEditOut }
        stderr: StdioCollector { id: bindEditErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const said = bindEditOut.text.trim();
            if (done === null || done.code !== 0) {
                const error = bindEditErr.text.trim().split("\n")[0].replace(/^vgshell: /, "");
                console.error("hyprland: user-bind edit " + (done === null ? "start=failed" : "status=" + done.code + " " + error));
                root.finishEdit({ ok: false, error: error === "" ? "refused: user-bind=edit-failed" : error });
                return;
            }
            if (root.layerHeld) {
                root.bindReloadOwed = true;
                root.finishEdit({ ok: true, said: said });
                return;
            }
            root.bindReloadOwed = false;
            root.bindEdit = Object.assign({}, root.bindEdit, { said: said });
            bindReloader.running = true;
        }
    }

    Process {
        id: bindReloader
        command: ["hyprctl", "reload", "config-only"]
        property var completion: null
        stdout: StdioCollector { id: bindReloadOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const said = root.bindEdit === null ? "" : root.bindEdit.said;
            if (done === null || done.code !== 0 || bindReloadOut.text.trim() !== "ok")
                console.error("hyprland: user-bind reload=failed reply=" + JSON.stringify(bindReloadOut.text.trim()));
            root.finishEdit({ ok: true, said: said });
        }
    }

    HyprctlReader {
        id: bindsReader
        label: "binds"
        onReadDone: (request, text, failure) => {
            if (!root.active) return;
            const read = failure === "" ? State.foreignBinds(text, root.layerBinds) : { ok: false, error: failure };
            if (!read.ok) {
                root.foreignKeys = null;
                root.foreignBindRows = null;
                root.bindsFailure = read.error;
                console.error("hyprland: " + read.error);
            } else {
                root.bindsFailure = "";
                if (!root.same(read.binds, root.foreignBindRows)) root.foreignBindRows = read.binds;
                if (!root.same(read.keys, root.foreignKeys)) root.foreignKeys = read.keys;
            }
            root.bindsPending = false;
        }
    }
}
