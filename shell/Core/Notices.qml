pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "PluginLogic.js" as Logic
import "PackageManagers.js" as PackageManagers

// The core notice state: requirement notices for missing and outdated commands, the
// restart notice for a shell whose own files changed under it, the reset
// question and the "VGS was reset" notice that offers the restore, and one
// consent slot for core-owned setup that must not run silently, which
// draws the first-start welcome around the Hyprland question.
// Requirement notices decide which plugins' missing commands the user is
// shown, in what order, on which screen, and the install the shown notice
// runs (docs/architecture/commands-are-data.md § Consent). Six triggers
// raise a notice: the pluginInstalled IPC function `vgshell plugin add` calls, Plugins.setEnabled
// turning a plugin on, a plugin's own `requirements` capability, the
// `manager` capability's installRequirements and its act on a status
// action that installs, and the `doctor` capability asking for the core's
// or an enabled plugin's commands. A notice belongs
// to one owner, a plugin or the core, whose requirements and missing
// commands Registry holds.
// PluginLogic decides what each trigger asks for, whether it joins the
// queue, and what the shown notice lists and installs; NoticeHost draws
// it. The managers come from `bin/vgshell-pkg detect --json`, with
// `--holders` for commands that have a floor, run when the first notice
// arrives, after each install and when a plugin's Settings opens. Install opens the core TUI
// `core/requirements-install`, and Update, for commands below their floor,
// `core/requirements-update`, which also installs the same manager's missing
// packages; once its run ends, one rescan follows, and
// a notice whose required commands that scan and its version read find, at
// their floor, is closed, while one a run that ended with code 0 left as it
// was says so. A matching classified package-test failure keeps its notice
// with the package owner's one retry; its current record and owed target
// are rechecked after the scan, version read and manager detection. Every
// other plugin run that failed closes its notice as Not now
// does, and no suggestion raises it again, so the notice never comes back
// by itself; the rows of the tools it held show the failure its run's ended
// record carried, with Try again (retryInstall), until the next install
// attempt for that plugin (installFailures). The core's run that failed
// keeps its notice, which says so. A notice a
// plugin's own script request raised in place of itself (TuiRunner's run,
// runFor and open) lists that script's own lacking commands and starts it
// once it closes so, so one press of Set up ends set up (D061).
// The core never elevates: the package manager asks in the terminal (D034).
Singleton {
    id: root

    // The notices held, each { id, commands, required }, the first shown;
    // `id` is the owner's, a plugin id or PluginLogic.CORE_OWNER.
    // Replaced whole on every change.
    property var queue: []
    // Plugin id -> the end, in ms since the epoch, of the rest its own
    // offers take after the user answered its notice Not now.
    property var rest: ({})
    // detect's answer, or null before the first detection and after one
    // failed.
    property var managers: null
    readonly property var autoSystem: managers === null || managers.primary === null ? null : PackageManagers.autoSystem(managers).ok
    readonly property bool systemUpgrade: PackageManagers.systemUpgrade(managers)
    // Recipe reads happen only on opening Settings, through its existing
    // viewPage report. Keep the last facts for notices and manager rows;
    // neither a scan nor an install refreshes metadata in the background.
    property var aurAvailability: ({ machine: null, packages: {}, error: "unread" })
    readonly property var requirementManagers: managers === null ? null : Object.assign({}, managers, { aurAvailability: aurAvailability })
    property string availabilityOwner: ""
    property string lastSettingsOwner: ""
    // What the last detection left: `pending` from the first notice of a
    // showing until a detection ends, then `answered` or `failed`. The
    // notice waits while it is pending; a later detection keeps the last
    // state on screen while it runs.
    property string detection: "pending"
    property bool detectAgain: false
    // The id of the notice whose install or update runs, from the press
    // until the version read of the scan after its TUI ended, or "".
    property string installingId: ""
    // Why the shown notice's last press left it open, or null: { kind:
    // "failed", reason } for a run the press could not start or, the
    // core's, one that did not end with code 0, or what a run that ended
    // with code 0 left as it was, PluginLogic.noticeUnchanged's answer, of
    // kind `unchanged`.
    property var failure: null
    // A completion belongs to this notice's current showing only. The
    // view rechecks its record and owed packages through reactive bindings.
    // https://quickshell.org/docs/v0.3.1/guide/introduction
    property var packageCompletion: null
    // The version-settled install waits for the detector's current answer,
    // too; an old manager mapping cannot lend a retry to a changed one.
    property var installSettlement: null
    // Plugin id -> its last requirement install attempt, from the press
    // (PluginLogic.installAttempt) through a failed end (installEnd) to the
    // next attempt, kept in failuresPath, beside the run records, so a
    // shell restart keeps it, during the run too. Replaced whole.
    property var installFailures: ({})
    readonly property string failuresPath: Quickshell.env("XDG_RUNTIME_DIR") + "/vgshell/install-failures.json"
    // Only plugin ids and failed slot ids survive a restart. Wait for both
    // files before judging a tool, and for a successful scan before pruning.
    readonly property string setupPath: Paths.stateDir + "/setup-failures.json"
    property var setupFailures: null
    property bool installRead: false
    property bool firstSetup: false
    property var initialKeys: Object.create(null)
    property var setupChecks: Object.create(null)
    // A send waits for the server's answer. Only that answer records its
    // slots. Failed sends sleep until a fresh reading or a new subscriber.
    property var setupPending: Object.create(null)
    property var setupDeferred: Object.create(null)
    readonly property var setupHub: Capabilities.tuis.notificationHub
    readonly property bool setupDrawer: setupHub.active && setupHub.server !== null && setupHub.subscribers.length > 0
    onSetupDrawerChanged: if (setupDrawer) setupDrawerReady()
    readonly property bool setupReady: setupFailures !== null && installRead && Config.ready
        && Registry.scanned && Registry.scanError === ""
    onSetupReadyChanged: if (setupReady) scheduleAllSetup()

    // A service publishes its steps one at a time. Judge its whole reading
    // after this turn, once, including writes made during service creation.
    function scheduleSetup(id) {
        delete setupDeferred[id];
        if (setupPending[id]) setupPending[id].refresh = true;
        setupChecks[id] = true;
        Qt.callLater(root.checkSetup);
    }

    function setupDrawerReady() {
        for (const id of Object.keys(setupDeferred)) scheduleSetup(id);
        for (const id of Object.keys(setupPending)) setupPending[id].refresh = true;
    }

    function scheduleAllSetup() {
        for (const id of Registry.enabledIds) setupChecks[id] = true;
        for (const id of Object.keys(setupFailures || {})) setupChecks[id] = true;
        for (const id of Object.keys(setupDeferred)) setupChecks[id] = true;
        for (const id of Object.keys(setupPending)) setupChecks[id] = true;
        Qt.callLater(root.checkSetup);
    }

    function sendSetup(id, update) {
        const pending = setupPending[id];
        if (pending) {
            pending.slots = pending.slots.filter(slot => update.slots.includes(slot));
            return;
        }
        if (update.notice === null) {
            delete setupDeferred[id];
            return;
        }
        if (setupDeferred[id]) return;
        // An external server can answer while VGS has never held the name.
        // With our own server, wait for the service to subscribe after load.
        if ((setupHub.active || setupHub.holdsName) && !setupDrawer) {
            setupDeferred[id] = true;
            return;
        }
        const job = { slots: update.slots.filter(slot => !update.recorded.includes(slot)), refresh: false, delivery: null };
        setupPending[id] = job;
        const sent = Notifier.setupFailure(id, update.notice, setupHub, (action, delivery) => {
            job.delivery = delivery;
            Qt.callLater(root.finishSetup);
        });
        if (!sent) {
            delete setupPending[id];
            setupChecks[id] = true;
        }
    }

    function finishSetup() {
        const next = Object.assign(Object.create(null), setupFailures);
        for (const id of Object.keys(setupPending)) {
            const job = setupPending[id];
            if (job.delivery === null) continue;
            delete setupPending[id];
            if (!Registry.isEnabled(id)) continue;
            if (job.delivery === "delivered" && job.slots.length > 0)
                next[id] = (next[id] || []).concat(job.slots).sort();
            else if (job.delivery === "failed" && job.slots.length > 0) setupDeferred[id] = true;
            if (job.refresh) scheduleSetup(id);
        }
        saveSetup(next);
    }

    function saveSetup(next) {
        if (firstSetup || JSON.stringify(next) !== JSON.stringify(setupFailures)) {
            setupFailures = next;
            setupFile.setText(JSON.stringify(next) + "\n");
        }
        firstSetup = false;
    }

    function checkSetup() {
        if (!setupReady) return;
        const ids = Object.keys(setupChecks);
        setupChecks = Object.create(null);
        const next = Object.assign(Object.create(null), setupFailures);
        for (const id of ids) {
            if (!Registry.isEnabled(id)) {
                delete next[id];
                delete initialKeys[id];
                delete setupDeferred[id];
                delete setupPending[id];
                continue;
            }
            const lifecycle = Registry.setupLifecycleOf(id);
            const status = Registry.setupStatusOf(id);
            const tools = Registry.requirementsOf(id);
            const install = Logic.hasOwn(installFailures, id) ? Logic.installFailureView(installFailures[id]) : null;
            // On the first start, each service may finish its first check
            // after the files and the scan arrive. A checking step waits
            // for its own first finished report, even across other writes.
            const initial = firstSetup ? status.map(row => row.key) : initialKeys[id] || [];
            const previous = firstSetup ? null : next[id] || [];
            const update = SetupState.failureUpdate(id, previous, status, tools, lifecycle, install, initial, PageReference.plain);
            const waiting = initial.filter(key => {
                const row = status.find(item => item.key === key);
                return row !== undefined && (lifecycle.startState !== "running" || row.report !== "reported"
                    || SetupState.isStep(row) && SetupState.stepReading(row, lifecycle, tools) === "checking");
            });
            if (waiting.length > 0) initialKeys[id] = waiting;
            else delete initialKeys[id];
            sendSetup(id, update);
            if (update.recorded.length === 0) delete next[id];
            else next[id] = update.recorded;
        }
        saveSetup(next);
    }

    Connections {
        target: Notifier
        function onRunsChanged() {
            if (Notifier.runs.length < Logic.NOTIFY_RUNS_MAX && Object.keys(root.setupChecks).length > 0)
                Qt.callLater(root.checkSetup);
        }
    }
    Connections {
        target: PluginStatus
        function onSetupChanged(id) { root.scheduleSetup(id); }
    }
    Connections {
        target: Plugins
        function onBuiltServicesChanged() { root.scheduleAllSetup(); }
    }
    Connections {
        target: Registry
        function onEnabledIdsChanged() { root.scheduleAllSetup(); }
        function onVersionsRevisionChanged() { root.scheduleAllSetup(); }
    }
    // Plugin id -> what its page draws of its failed install,
    // PluginLogic.installFailureView, with `path` the run's ended record
    // while the records still list it, else null: the `manager`
    // capability's installFailures.
    readonly property var failureViews: {
        const runs = Capabilities.tuis.runs;
        const out = {};
        for (const id of Object.keys(installFailures)) {
            const shown = Logic.installFailureView(installFailures[id]);
            if (shown === null) continue;
            shown.path = Logic.tuiRunDone(runs, shown.run) === null ? null : Capabilities.tuis.recordPath(shown.key, shown.run);
            out[id] = shown;
        }
        return out;
    }
    // Plugin id -> the request for its own script, TuiRunner's held
    // { name, args, ctx, done }, made while a command it needs was missing:
    // started once that plugin's notice closes with the commands found,
    // dropped by Not now or a later request, its `done` then ended as
    // unstarted (TuiRunner.unstarted). Replaced whole.
    property var resumes: ({})
    property var screen: null
    // What the consent slot draws, or null: PluginLogic.consentSlotView,
    // the welcome or the Hyprland question, which HyprlandLayer binds.
    // NoticeHost draws it only when no requirement notice shows.
    property var consent: null
    property var consentState: null
    // The welcome-seen marker's state, one of PluginLogic.WELCOME_STATES.
    property string welcome: "reading"
    // Whether the restart notice is owed: the core changed on disk, or a
    // first build was refused because a restart is owed, from then until
    // the user answers it.
    property bool restart: false
    // What the restart notice draws, in the consent slot's form.
    readonly property var restartView: ({
        title: "Restart VGS to finish the update",
        message: "Some windows of VGS open only after the restart. Your apps stay open.",
        lines: [],
        actions: [{ label: "Restart", role: "accept" }, { label: "Not now", role: "cancel" }],
        failure: "",
        busy: false
    })
    // Whether the reset question is owed: from the askReset IPC function,
    // which `vgshell reset` calls with no terminal and no --yes, or the
    // `manager` capability's reset, until the user answers it.
    property bool resetAsked: false
    // What the reset question draws, in the consent slot's form. Cancel,
    // the action that cannot change anything, holds the keyboard first.
    readonly property var resetView: ({
        title: "Reset VGS?",
        message: "VGS starts again as if it were new. Everything that it saved, such as your settings, plugins and themes, goes to a backup. You can bring it back afterwards.",
        lines: [],
        actions: [{ label: "Cancel", role: "cancel", focused: true }, { label: "Reset", role: "accept", variant: "danger" }],
        failure: "",
        busy: false
    })
    // The backup folder the last reset made, which `vgshell reset` writes
    // to <stateDir>/reset-backup and this reads at start, or "" while no
    // such folder is owed. The "VGS was reset" notice shows while it is set.
    property string resetBackup: ""
    readonly property string resetMarker: Paths.stateDir + "/reset-backup"
    // What the "VGS was reset" notice draws, in the consent slot's form.
    // Keep the fresh start, which leaves the fresh state, holds the keyboard.
    readonly property var resetDoneView: ({
        title: "VGS was reset",
        message: "Your earlier settings, plugins and themes are in a backup. Bring them back, or keep the fresh start. VGS does not ask again, but the backup stays.",
        lines: [],
        actions: [{ label: "Bring them back", role: "accept" }, { label: "Keep the fresh start", role: "cancel", focused: true }],
        failure: "",
        busy: false
    })
    property bool settingsDismissed: false
    readonly property var settingsErrorView: ({
        title: "Settings file error",
        message: Reply.settingsFile.message,
        lines: [],
        actions: [{ label: Reply.settingsFile.action, role: "accept" }, { label: "Close", role: "cancel" }],
        failure: "",
        busy: false
    })
    readonly property var newerView: ({
        title: "Your settings are from a newer VGS",
        message: PageReference.fileReference(Config.userPath, Config.userPath) + " uses format " + Config.newerVersion
            + ". This build reads format " + Config.formatVersion + ". The file is untouched. Use the newer VGS build to load these settings."
            + (Config.preConversionPresent ? "\nYour settings from before the last update: " + PageReference.fileReference(Config.preConversionPath, Config.preConversionPath) + "." : ""),
        lines: [],
        actions: [{ label: "Close", role: "cancel" }],
        failure: "",
        busy: false
    })
    // Callbacks waiting for a scan that starts after they were asked for,
    // each { scan, versions, fn }: `scan` the Registry.requirementsRevision
    // at which that scan has ended (Registry.rescan), and `versions` whether
    // FN waits for that scan's version read as well.
    property var afterScans: []

    readonly property var current: queue.length > 0 ? queue[0] : null
    readonly property bool restartFlowHeld: Capabilities.tuis.live || Object.keys(resumes).length > 0
    // Read after the core update settles and after a floating TUI flow
    // releases its holds. A run can change Qt or repair the engine.
    readonly property bool restartCheckNeeded: restart && !Registry.corePending && !restartFlowHeld
    property string restartCompatibility: "pending"
    readonly property bool restartCompatible: restartCompatibility === "match" || restartCompatibility === "absent"
    onRestartCheckNeededChanged: {
        restartCompatibility = "pending";
        if (restartCheckNeeded) checkRestartCompatibility();
    }
    // The restart notice shows behind every requirement notice, the reset
    // question behind it, the "VGS was reset" notice behind that, and the
    // consent slot last, so the welcome follows a reset's notice.
    readonly property bool showingSettingsError: current === null && !settingsDismissed && Reply.settingsFileError(Config.userState)
    readonly property bool showingNewer: current === null && Config.userState === "newer" && !settingsDismissed
    readonly property bool showingSettingsNotice: showingSettingsError || showingNewer
    readonly property bool showingRestart: current === null && !showingSettingsNotice && restartCheckNeeded && restartCompatible
    // Keep lower slots out of an active setup flow and its follow-up read.
    // A completed compatibility hold may last until another repair attempt.
    readonly property bool restartHasPriority: restart && (restartFlowHeld || restartCompatibility === "pending" || restartCompatible)
    readonly property bool showingResetAsk: current === null && !showingSettingsNotice && !restartHasPriority && resetAsked
    readonly property bool showingResetDone: current === null && !showingSettingsNotice && !restartHasPriority && !resetAsked && resetBackup !== ""
    readonly property bool showingConsent: current === null && !showingSettingsNotice && !restartHasPriority && !resetAsked && resetBackup === "" && consent !== null
    // What the shown notice draws, PluginLogic.noticeView with the owner's
    // id and name and its PluginLogic.noticeTitle, or null while none
    // shows, before the first detection ended, or while its owner is gone
    // before the scan that drops it.
    readonly property var view: {
        const notice = current;
        const owners = Registry.requirementOwners;
        const missing = Registry.ownerMissing;
        const versions = Registry.commandVersions;
        const found = requirementManagers;
        if (notice === null || detection === "pending" || !Logic.hasOwn(owners, notice.id)) return null;
        const base = Logic.noticeView(owners[notice.id], Logic.hasOwn(missing, notice.id) ? missing[notice.id] : [], versions, notice, found);
        const shown = Logic.noticeCompletionView(base, packageCompletion, Capabilities.tuis.runs, Registry.scanError === "" && detection === "answered" && !detector.running);
        shown.id = notice.id;
        shown.name = owners[notice.id].name;
        shown.title = Logic.noticeTitle(shown.name, shown);
        return shown;
    }
    readonly property bool installing: current !== null && installingId === current.id
    readonly property string shownId: current !== null ? current.id : showingSettingsError ? "core-config-error" : showingNewer ? "core-config-newer" : showingRestart ? "core-restart" : showingResetAsk ? "core-reset" : showingResetDone ? "core-reset-done" : showingConsent ? "core-consent" : ""
    // The consent slot's answer, `connect`, `decline` or `close`, which
    // HyprlandLayer acts on.
    signal consentAnswered(string answer)

    onShownIdChanged: {
        failure = null;
        packageCompletion = null;
        settleScreen(true);
    }

    Component.onCompleted: {
        resetRead.running = true;
        detect(true);
    }

    Connections {
        target: Config
        function onUserStateChanged() { root.settingsDismissed = false; }
        function onNewerVersionChanged() { root.settingsDismissed = false; }
    }

    // An attempt whose run ends while no `done` of this shell waits on it,
    // as after a restart during the install, settles from its record.
    Connections {
        target: Capabilities.tuis
        function onRunsChanged() { root.settleFailures(); }
    }

    Connections {
        target: Quickshell
        function onScreensChanged() { root.settleScreen(false); }
    }

    // A scan drops every notice whose plugin went or whose required
    // commands it found, the installing one excepted, then runs the
    // callbacks it was due for. Its version read returns later and does the
    // same with the versions it read, so a notice an update satisfied goes
    // then; the run's callback settles the installing one.
    Connections {
        target: Registry
        function onCoreChangedChanged() {
            if (Registry.coreChanged) root.restartOwed();
        }

        function onCorePendingChanged() {
            if (Registry.coreChanged) root.restartOwed();
        }

        function onScanFinished() {
            root.settle();
            root.runDue(false, Registry.requirementsRevision);
        }

        function onVersionsRevisionChanged() {
            root.settle();
            root.runDue(true, Registry.versionsRevision);
        }
    }

    // The screen of the shown notice: the focused one when a notice comes
    // to the front (FRESH) and when its screen goes, none while no notice
    // shows.
    function settleScreen(fresh) {
        if (shownId === "") screen = null;
        else if (fresh || screen === null || Quickshell.screens.indexOf(screen) === -1) screen = Compositor.focusedScreen();
    }

    function missingOf(id) {
        return Logic.hasOwn(Registry.ownerMissing, id) ? Registry.ownerMissing[id] : [];
    }

    Connections {
        target: PluginStatus
        function onViewingChanged() {
            const viewed = PluginStatus.viewing;
            const id = viewed.tab === "Settings" ? viewed.id : "";
            if (id === root.lastSettingsOwner) return;
            root.lastSettingsOwner = id;
            root.availabilityOwner = id;
            if (id !== "") root.detect();
        }
    }

    function readAvailability() {
        if (availabilityReader.running || detector.running || availabilityOwner === "" || managers === null) return;
        const id = availabilityOwner;
        availabilityOwner = "";
        const owners = Registry.requirementOwners;
        if (!Logic.hasOwn(owners, id)) return;
        const names = Logic.requirementAurNames(owners[id], missingOf(id), Registry.commandVersions, managers);
        if (names.length === 0) return;
        availabilityReader.names = names;
        availabilityReader.completion = null;
        availabilityReader.command = [Quickshell.shellDir + "/../bin/vgshell-pkg", "availability"].concat(names);
        availabilityReader.running = true;
    }

    // The `requirements` capability's `outdated`: owner ID's commands the
    // last scan read below their floor, in declaration order.
    function outdatedOf(id) {
        const owners = Registry.requirementOwners;
        if (!Logic.hasOwn(owners, id)) return [];
        return Logic.requirementRows(owners[id], missingOf(id), Registry.commandVersions).filter(row => row.state === "outdated").map(row => row.name);
    }

    function settle() {
        const kept = Logic.noticeSettle(queue, Registry.requirementOwners, Registry.ownerMissing, Registry.commandVersions, installingId);
        if (kept.length !== queue.length) queue = kept;
        resume();
    }

    // Each held request whose plugin's notice has closed: started when the
    // scan finds every command it needs, so a notice closed with one still
    // missing starts nothing and its request is dropped.
    function resume() {
        const due = Object.keys(resumes).filter(id => !queue.some(n => n.id === id));
        if (due.length === 0) return;
        const next = Object.assign({}, resumes);
        for (const id of due) delete next[id];
        const held = due.map(id => resumes[id]);
        resumes = next;
        due.forEach((id, i) => {
            const request = held[i];
            const manifest = Registry.manifests[id];
            if (manifest === undefined || !Logic.hasOwn(manifest.tui, request.name)
                    || Logic.tuiMissingRequirements(manifest, request.name, missingOf(id)).length > 0) {
                Capabilities.tuis.unstarted(request);
                return;
            }
            const answer = Capabilities.tuis.resume(id, request);
            if (answer !== "ok") console.warn("notices: resume=" + id + "/" + request.name + " " + answer);
        });
    }

    // Holds HELD for plugin ID's notice, or drops ID's held request when
    // HELD is null. A request it replaces or drops never starts, so its
    // `done` ends; resumes moves first, so that end sees the new hold.
    function hold(id, held) {
        const old = Logic.hasOwn(resumes, id) ? resumes[id] : null;
        const next = Object.assign({}, resumes);
        if (held === null) delete next[id];
        else next[id] = held;
        resumes = next;
        if (old !== null) Capabilities.tuis.unstarted(old);
    }

    // Start one scan and call FN once a scan that started after this call
    // ended, the scan Registry.rescan names. A start that fails can end that
    // scan inside Registry.rescan, before its scanFinished could reach FN,
    // so FN then runs on the next turn. Answers Registry.rescan's
    // { answer, scan }.
    function afterScan(fn) {
        return awaitScan(fn, false);
    }

    // As afterScan, once that scan's version read has returned as well
    // (Registry.versionsRevision), for an FN that reads which commands are
    // outdated: the scan's end alone leaves the readings of the scan before.
    function afterVersions(fn) {
        return awaitScan(fn, true);
    }

    function awaitScan(fn, versions) {
        const request = Registry.rescan();
        if (request.scan <= (versions ? Registry.versionsRevision : Registry.requirementsRevision)) Qt.callLater(fn);
        else afterScans = afterScans.concat([{ scan: request.scan, versions: versions, fn: fn }]);
        return request;
    }

    // Run the callbacks due at REVISION: those waiting for a scan's version
    // read when VERSIONS, else those waiting for its end alone.
    function runDue(versions, revision) {
        const due = afterScans.filter(a => a.versions === versions && a.scan <= revision);
        if (due.length === 0) return;
        afterScans = afterScans.filter(a => due.indexOf(a) === -1);
        for (const a of due) a.fn();
    }

    // Owner ID's notice for TRIGGER, one of PluginLogic.NOTICE_TRIGGERS,
    // and, for an offer, a suggestion or a choice, COMMANDS: PluginLogic.noticeRequest's
    // answer, then noticeAdmit's.
    function raise(id, trigger, commands) {
        const owners = Registry.requirementOwners;
        if (!Logic.hasOwn(owners, id)) return "unknown: " + id;
        return admit(id, trigger, Logic.noticeRequest(owners[id], missingOf(id), Registry.commandVersions, trigger, commands));
    }

    // Plugin ID's own script request HELD, TuiRunner's { name, args, ctx,
    // done }, made while COMMANDS, the lacking requirements its script needs,
    // are missing: the notice for COMMANDS alone (PluginLogic.noticeHeld),
    // raised as a press, which no rest holds back, holds HELD until it closes
    // (resume). A request for the script the notice already holds with other
    // arguments is refused (PluginLogic.tuiHeldRefusal) and the held one
    // stays.
    function raiseHeld(id, commands, held) {
        const owners = Registry.requirementOwners;
        if (!Logic.hasOwn(owners, id)) return "unknown: " + id;
        const conflict = Logic.tuiHeldRefusal(Logic.hasOwn(resumes, id) ? resumes[id] : null, held);
        if (conflict !== "") return conflict;
        const answer = admit(id, "offered", Logic.noticeHeld(owners[id], missingOf(id), Registry.commandVersions, commands));
        if (answer === "ok") hold(id, held);
        return answer;
    }

    // REQUEST, a notice request for owner ID by TRIGGER, joins the queue
    // as PluginLogic.noticeAdmit decides.
    function admit(id, trigger, request) {
        if (request.answer !== "ok") return request.answer;
        const admitted = Logic.noticeAdmit(queue, rest, Logic.installFailedOwners(installFailures), id, request, trigger, Date.now());
        if (admitted.queue !== queue) {
            // Before the queue moves, so the first notice never shows
            // without its packages.
            if (queue.length === 0) {
                detection = "pending";
                detect();
            } else if (needsHolderDetection(admitted.queue)) {
                detect();
            }
            queue = admitted.queue;
        }
        return admitted.answer;
    }

    function holderCommands() {
        return Logic.versionCommands(Registry.requirementOwners, {}, Object.keys(Registry.manifests).filter(id => Registry.isEnabled(id)));
    }

    function needsHolderDetection(waiting) {
        const held = managers !== null && managers.holders !== undefined ? managers.holders : {};
        const commands = holderCommands();
        return waiting.some(notice => notice.commands.some(command => commands.indexOf(command) !== -1
            && (!Logic.hasOwn(held, command) || !Object.keys(held[command].owners || {}).some(manager => held[command].owners[manager] !== null))));
    }

    function detectCommand() {
        const commands = holderCommands();
        const argv = [Quickshell.shellDir + "/../bin/vgshell-pkg", "detect", "--json"];
        return commands.length === 0 ? argv : argv.concat(["--holders"], commands);
    }

    // The pluginInstalled IPC function: one scan, then the notice for ID
    // once that scan has read the new plugin. Answers as rescanPlugins
    // does, Registry.scanReply.
    function installed(id) {
        return Registry.scanReply(afterScan(() => {
            const answer = root.raise(id, "installed");
            if (answer !== "ok" && answer !== "satisfied") console.warn("notices: installed=" + id + " " + answer);
        }));
    }

    // Plugins.setEnabled turned plugin ID on.
    function enabled(id) {
        const answer = raise(id, "enabled");
        if (answer !== "ok" && answer !== "satisfied") console.warn("notices: enabled=" + id + " " + answer);
    }

    // The `requirements` capability's offer, a user's press, for the
    // instance CTX belongs to; no rest holds it back. TUI, when given, is
    // one of the plugin's own declared TUIs the press goes on to, which the
    // notice opens once it closes with its commands found (resume). The
    // notice outlives that instance: only the user's answer, or a scan that
    // finds its commands, closes it.
    function offer(ctx, commands, tui) {
        if (tui !== undefined && (typeof tui !== "string" || !Logic.hasOwn(ctx.manifest.tui, tui)))
            return "refused: tui=" + Logic.tuiLabel(tui) + " reason=undeclared";
        const answer = raise(ctx.id, "offered", commands);
        if (answer === "ok" && tui !== undefined) hold(ctx.id, { name: tui, args: [], ctx: null, done: undefined });
        return answer;
    }

    // The `requirements` capability's suggest: an offer the plugin raises
    // with no press, which rests after Not now (PluginLogic.noticeAdmit).
    function suggest(ctx, commands) {
        return raise(ctx.id, "suggested", commands);
    }

    // The `manager` capability's installRequirements: plugin ID's notice
    // for COMMANDS, the tools the pressed row installs. With none of them
    // missing no notice is due, so `satisfied` answers
    // `refused: requirements=<id> reason=satisfied` for the page to show.
    function requested(id, commands) {
        const answer = raise(id, "requested", commands);
        return answer === "satisfied" ? "refused: requirements=" + id + " reason=satisfied" : answer;
    }

    // A user's choice of OWNER's COMMANDS, the core's or an enabled
    // plugin's: the `doctor` capability's. The owner and the commands are
    // judged at once; the notice is raised after a scan this
    // choice starts and that scan's version read, since the value that
    // offered it read PATH later than the last scan did (a removal through
    // mise rescans nothing, and a plugin's own probe is its own), so a
    // command that value lists missing or outdated is judged by the same
    // PATH and the version read from it.
    // Answers `ok` once that scan is asked for; the notice shows after it
    // only while a command is missing or outdated, and no offer's rest holds
    // it back.
    function chosen(owner, commands) {
        const refusal = choiceRefusal(owner, commands);
        if (refusal !== "") return refusal;
        afterVersions(() => {
            const late = root.choiceRefusal(owner, commands);
            const answer = late !== "" ? late : root.raise(owner, "chosen", commands);
            if (answer !== "ok" && answer !== "satisfied") console.warn("notices: chosen=" + owner + " " + answer);
        });
        return "ok";
    }

    // Why a `doctor` choice of OWNER's COMMANDS is refused, or "":
    // PluginLogic.noticeOwnerError, then noticeRequest's own refusals, which
    // read no scan result.
    function choiceRefusal(owner, commands) {
        const owners = Registry.requirementOwners;
        const refusal = Logic.noticeOwnerError(owner, owners, Object.keys(Registry.manifests).filter(id => Registry.isEnabled(id)));
        if (refusal !== "") return refusal;
        const answer = Logic.noticeRequest(owners[owner], [], {}, "chosen", commands).answer;
        return answer.startsWith("refused: ") ? answer : "";
    }

    // The shown notice's step, PluginLogic.noticeView's `run`: one
    // manager's packages, the missing and the outdated, through the core
    // TUI. Answers the TUI's answer; a busy key focuses the
    // live run.
    function accept() {
        const shown = view;
        if (shown === null || shown.action === null || installing) return "refused: install=none";
        const id = shown.id;
        failure = null;
        const answer = runInstall(id, shown.action);
        if (answer !== "ok") {
            failure = { kind: "failed", reason: answer };
            console.error("notices: install=" + id + " " + answer);
        }
        return answer;
    }

    // The `manager` capability's retryInstall, a tool row's Try again:
    // plugin ID's failed install run again as it ran (PluginLogic.noticeRun),
    // with no notice in front, since the user pressed its Install before and
    // the terminal shows the step before it runs. Answers runInstall's
    // answer, or a refusal while no failure is kept for ID.
    function retryInstall(id) {
        if (!Logic.hasOwn(failureViews, id)) return "refused: install=" + id + " reason=no-failure";
        const entry = installFailures[id];
        return runInstall(id, Logic.noticeRun(entry.manager, entry.primary, entry.installs, entry.updates));
    }

    // RAN, a noticeView `run`, for owner ID through its core TUI, refused
    // while another install runs, whichever press started it, so two
    // package manager runs never contend: the next install attempt for ID,
    // which a plugin keeps from the press (PluginLogic.installAttempt) in
    // place of the failure kept for it.
    function runInstall(id, ran) {
        if (installingId !== "") return "refused: install=" + id + " reason=busy";
        const launched = Capabilities.tuis.launchCore("requirements-" + ran.action, ran.args, result => root.installEnded(id, ran, result, launched.run));
        if (launched.answer !== "ok") return launched.answer;
        packageCompletion = null;
        installingId = id;
        if (id !== Logic.CORE_OWNER) keepFailure(id, Logic.installAttempt(ran, launched.run));
        return launched.answer;
    }

    // Plugin ID's kept attempt set to ENTRY, or forgotten when ENTRY is
    // null, and the file written.
    function keepFailure(id, entry) {
        if (entry === null && !Logic.hasOwn(installFailures, id)) return;
        const next = Object.assign({}, installFailures);
        if (entry === null) delete next[id];
        else next[id] = entry;
        writeFailures(next);
    }

    function writeFailures(next) {
        for (const id of Object.keys(installFailures)) if (installFailures[id] !== next[id]) scheduleSetup(id);
        for (const id of Object.keys(next)) if (installFailures[id] !== next[id]) scheduleSetup(id);
        installFailures = next;
        failuresFile.setText(JSON.stringify(next) + "\n");
    }

    // Each pending attempt whose run the records hold ended, settled
    // (PluginLogic.installFailuresSettle).
    function settleFailures() {
        const next = Logic.installFailuresSettle(installFailures, Capabilities.tuis.runs);
        if (next !== installFailures) writeFailures(next);
    }

    // RUN, the run of RAN, the PluginLogic.noticeView `run` a press ran
    // for ID, ended with RESULT. A plugin's attempt for RUN settles
    // (PluginLogic.installEnd), unless its record settled it first, and a
    // run that did not end with code 0 closes the plugin's notice as Not
    // now does unless its exact classified package-test failure still
    // belongs to an owed target; the core's
    // notice says at once that it did not end with code 0. One
    // rescan follows, and its version read settles the notice, since only
    // that read says whether an update reached the floor; a run that ended
    // with code 0 and left packages of its own step owed is judged then
    // (PluginLogic.noticeUnchanged), so the notice that comes back names
    // each of them.
    function installEnded(id, ran, result, run) {
        const ended = result.code === 0;
        if (!ended) console.info("notices: install=" + id + " failed run=" + run + " " + (result.code === null ? "reason=" + result.reason : "exit=" + result.code));
        if (id === Logic.CORE_OWNER) {
            if (!ended && root.current !== null && root.current.id === id)
                failure = { kind: "failed", reason: result.code === null ? result.reason : "exited " + result.code };
        } else {
            const attempt = Logic.hasOwn(installFailures, id) ? installFailures[id] : null;
            if (attempt !== null && attempt.state === "pending" && attempt.run === run) keepFailure(id, Logic.installEnd(attempt, result));
        }
        detect();
        const settleEnd = () => {
            if (root.installingId !== id) return;
            root.installingId = "";
            const notice = root.queue.find(n => n.id === id);
            const owner = Registry.requirementOwners[id];
            const held = { ran: ran, run: run, result: result };
            const shown = notice === undefined || owner === undefined ? null : Logic.noticeView(owner, root.missingOf(id), Registry.commandVersions, notice, root.requirementManagers);
            const classified = shown === null ? null : Logic.noticePackageFailure(shown, held, Capabilities.tuis.runs, Registry.scanError === "" && root.detection === "answered");
            if (!ended && id !== Logic.CORE_OWNER && classified === null && notice !== undefined) root.close(notice);
            root.settle();
            if (root.current === null || root.current.id !== id) return;
            root.packageCompletion = classified === null ? null : held;
            if (classified !== null) root.failure = null;
            else if (ended)
                root.failure = Logic.noticeUnchanged(Registry.requirementOwners[id], root.missingOf(id), Registry.commandVersions, root.current, root.requirementManagers, ran);
        };
        afterVersions(() => {
            if (detector.running) root.installSettlement = settleEnd;
            else settleEnd();
        });
    }

    // The notice logs only when it changes from closed to owed, so Not now
    // can close it until the next refused first build raises it again.
    // While pacman's transaction is open it waits: the end of the
    // transaction raises it, through onCorePendingChanged.
    function restartOwed() {
        if (restart || Registry.corePending) return;
        restart = true;
        console.info("notices: restart=owed");
    }

    function checkRestartCompatibility() {
        if (restartCheck.running) {
            restartCheck.again = true;
            return;
        }
        restartCheck.again = false;
        restartCheck.completion = null;
        restartCheck.running = true;
    }

    // Restart: `vgshell restart`, the one route that stops the runner and has
    // Hyprland start the next shell (runtime.md § Process). It runs
    // detached, since it must outlive the shell it stops, so a restart that
    // refuses reports nothing back and leaves this shell running. Qt can
    // change after the notice read it, so Restart reads compatibility again
    // and keeps the debt when that read refuses.
    function restartShell() {
        if (!showingRestart || restartCheck.restartAfter) return;
        restartCheck.restartAfter = true;
        checkRestartCompatibility();
    }

    function startRestart() {
        restart = false;
        console.info("notices: restart=started");
        Quickshell.execDetached([Quickshell.shellDir + "/../bin/vgshell", "restart"]);
    }

    // The reset question, from the askReset IPC function or the `manager`
    // capability's reset: it shows behind every requirement notice and the
    // restart notice. Answers `ok`.
    function askReset() {
        resetAsked = true;
        return "ok";
    }

    // Reset: `vgshell reset --yes`, which moves the files, stops this shell
    // and has Hyprland start the next one, so it runs detached as
    // restartShell runs restart, and a reset that refuses reports nothing
    // back.
    function resetVgs() {
        if (!showingResetAsk) return;
        resetAsked = false;
        console.info("notices: reset=started");
        Quickshell.execDetached([Quickshell.shellDir + "/../bin/vgshell", "reset", "--yes"]);
    }

    // Bring them back: `vgshell reset restore --yes <folder>`,
    // detached for the same reason.
    function restoreReset() {
        if (!showingResetDone) return;
        const folder = resetBackup;
        resetBackup = "";
        console.info("notices: restore=started backup=" + folder);
        Quickshell.execDetached([Quickshell.shellDir + "/../bin/vgshell", "reset", "restore", "--yes", folder]);
    }

    // Escape on the "VGS was reset" notice, which NoticeHost takes before
    // the dialog's own Escape: the notice goes for this run and the marker
    // stays, so the restore is offered again at the next start.
    function hideResetDone() {
        if (showingResetDone) resetBackup = "";
    }

    // Not now, Escape or Close: the shown notice goes, and the offers its
    // owner suggests with no press rest; a press never rests. The
    // restart notice goes until another refused first build raises it, and
    // the reset question until the next ask. Keep the fresh start on the "VGS was
    // reset" notice removes the marker, so the notice does not come back;
    // the backup folder stays for `vgshell reset restore`.
    function dismiss() {
        const notice = current;
        if (notice === null) {
            if (showingSettingsNotice) settingsDismissed = true;
            else if (showingRestart) restart = false;
            else if (showingResetAsk) resetAsked = false;
            else if (showingResetDone) {
                resetBackup = "";
                resetForget.running = true;
            } else if (showingConsent) answerConsent("cancel");
            return;
        }
        if (installing) return;
        close(notice);
    }

    // NOTICE off the queue: the offers its owner suggests with no press
    // rest, and the request it holds for a script is dropped.
    function close(notice) {
        const now = Date.now();
        const next = {};
        for (const id of Object.keys(rest)) if (rest[id] > now) next[id] = rest[id];
        next[notice.id] = now + Logic.NOTICE_OFFER_REST_MS;
        rest = next;
        if (Logic.hasOwn(resumes, notice.id)) hold(notice.id, null);
        queue = queue.filter(n => n !== notice);
    }

    // The consent slot's action of ROLE answers, when the slot draws one.
    function answerConsent(role) {
        if (consent === null) return;
        const action = consent.actions.find(a => a.role === role);
        if (action === undefined) throw new Error("notices: the consent slot has no " + role + " action");
        consentAnswered(action.answer);
    }

    // One detection at a time; one asked for while one runs follows it.
    function detect(managersOnly) {
        if (detector.running) {
            detectAgain = true;
            return;
        }
        detector.completion = null;
        detector.command = managersOnly === true ? [Quickshell.shellDir + "/../bin/vgshell-pkg", "detect", "--json"] : detectCommand();
        detector.running = true;
    }

    // The shown and waiting notices, the restart notice, the reset
    // question and the reset's backup, the consent slot and the welcome, the
    // resting plugins, the screen and the managers, for the lending record.
    function record() {
        const now = Date.now();
        const resumeNames = {};
        for (const id of Object.keys(resumes)) resumeNames[id] = resumes[id].name;
        return {
            shown: current === null ? null : { plugin: current.id, commands: current.commands, required: current.required, installing: installing, failure: failure },
            restart: restart,
            reset: { asked: resetAsked, backup: resetBackup === "" ? null : resetBackup },
            consent: consent === null ? null : { title: consent.title, failure: consent.failure },
            consentState: consentState === null ? null : { phase: consentState.phase, queued: consentState.queued || "", failure: consentState.failure || "" },
            welcome: {
                state: welcome,
                lines: consent !== null && consent.welcome ? consent.lines : null,
                actions: consent !== null && consent.welcome ? consent.actions.map(a => a.label) : null,
                keys: consent !== null && consent.welcome ? consent.keys : null,
                link: consent !== null && consent.welcome ? consent.link : null
            },
            waiting: queue.slice(1).map(n => n.id),
            failures: failureViews,
            resumes: resumeNames,
            resting: Object.keys(rest).filter(id => rest[id] > now).sort(),
            screen: screen === null ? null : screen.name,
            managers: managers,
            detection: detection,
            detecting: detector.running
        };
    }

    // The failures a shell before this one kept, read once at start; one
    // kept since then wins. A file the judge refuses keeps none, and the
    // log names why. FileView preloads its path in the background once set,
    // reports a missing file through loadFailed as FileNotFound, and
    // setText writes atomically by default (atomicWrites), so a reader never
    // finds half a file.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView
    FileView {
        id: failuresFile
        path: root.failuresPath
        printErrors: false
        watchChanges: false
        onLoaded: {
            root.installRead = true;
            const read = Logic.installFailuresRead(text());
            if (!read.ok) {
                console.error("notices: install-failures=unreadable path=" + root.failuresPath + " " + read.error);
                return;
            }
            root.installFailures = Object.assign(read.failures, root.installFailures);
            root.settleFailures();
        }
        onLoadFailed: error => {
            root.installRead = true;
            if (error !== FileViewError.FileNotFound) console.error("notices: install-failures=unreadable path=" + root.failuresPath + " error=" + error);
        }
        onSaveFailed: error => console.error("notices: install-failures=unwritten path=" + root.failuresPath + " error=" + error)
    }

    // The same background preload and atomic writes as failuresFile.
    // blockWrites finishes a change before the shell can restart.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView/
    FileView {
        id: setupFile
        path: root.setupPath
        printErrors: false
        blockWrites: true
        onLoaded: {
            try {
                const saved = JSON.parse(text());
                if (!Logic.isPlainObject(saved) || !Object.values(saved).every(slots =>
                    Array.isArray(slots) && slots.every(slot => typeof slot === "string")))
                    throw new Error("expected plugin ids and slot ids");
                root.setupFailures = saved;
            } catch (error) {
                console.error("notices: setup-failures=unreadable path=" + root.setupPath);
            }
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.firstSetup = true;
                root.setupFailures = {};
            } else console.error("notices: setup-failures=unreadable path=" + root.setupPath + " error=" + error);
        }
        onSaveFailed: error => console.error("notices: setup-failures=unwritten path=" + root.setupPath + " error=" + error)
    }

    // A failed start has no exited signal. Read the completion and the
    // collector at runningChanged, as for the other one-shot processes.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/StdioCollector/
    Process {
        id: restartCheck
        property bool again: false
        property bool restartAfter: false
        property var completion: null
        command: ["node", Quickshell.shellDir + "/../bin/lib/engine.js", "check-arch-qt"]
        stdout: StdioCollector { id: restartCheckOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            if (!root.restartCheckNeeded) {
                restartAfter = false;
                return;
            }
            // A hold that opened and closed during this read needs a new
            // answer. The old process may have read before the repair.
            if (again) {
                root.checkRestartCompatibility();
                return;
            }
            let state = "unread";
            if (completion !== null && completion.code === 0 && completion.status === 0) {
                try {
                    const reply = JSON.parse(restartCheckOut.text);
                    if (reply !== null && ["match", "absent", "mismatch"].includes(reply.state)) state = reply.state;
                } catch (_) {
                    // An unread answer keeps the debt and holds the action.
                }
            }
            const launch = restartAfter;
            restartAfter = false;
            root.restartCompatibility = state;
            console.info("notices: restart-compatibility=" + state);
            if (launch && root.showingRestart) root.startRestart();
            else if (launch) console.info("notices: restart=refused compatibility=" + state);
        }
    }

    // The reset marker, read once at start: the folder it names while that
    // folder exists, else nothing. A read that cannot run offers no
    // restore, and the log names the failure.
    Process {
        id: resetRead
        property var completion: null
        command: ["bash", "-c", "[[ -e \"$1\" ]] || exit 0; IFS= read -r folder <\"$1\" || [[ -n $folder ]] || exit 0; [[ ! -d $folder ]] || printf '%s\\n' \"$folder\"", "vgs-reset", root.resetMarker]
        stdout: StdioCollector { id: resetReadOut }
        stderr: StdioCollector { id: resetReadErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (done === null || done.code !== 0) {
                console.error("notices: reset-marker-read=failed path=" + root.resetMarker + (done === null ? " start=failed" : " status=" + done.code) + " stderr=" + JSON.stringify(resetReadErr.text.trim()));
                return;
            }
            root.resetBackup = resetReadOut.text.trim();
        }
    }

    // Keep the fresh start: the marker goes. A removal that fails offers the restore
    // again at the next start.
    Process {
        id: resetForget
        property var completion: null
        command: ["rm", "-f", "--", root.resetMarker]
        stderr: StdioCollector { id: resetForgetErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (done === null || done.code !== 0) console.error("notices: reset-marker-remove=failed path=" + root.resetMarker + (done === null ? " start=failed" : " status=" + done.code) + " stderr=" + JSON.stringify(resetForgetErr.text.trim()));
        }
    }

    // A command that fails to start emits only runningChanged, so the end
    // is read there: no exit recorded is a failed start.
    Process {
        id: detector
        property var completion: null
        command: root.detectCommand()
        stdout: StdioCollector { id: detected }
        stderr: StdioCollector { id: detectErrors }
        onExited: (code, status) => { detector.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const answer = Logic.noticeDetected(detector.completion, detected.text, detectErrors.text);
            root.managers = answer.ok ? answer.found : null;
            if (!answer.ok) console.error(answer.line);
            if (root.detectAgain) {
                root.detectAgain = false;
                root.detect();
                return;
            }
            root.detection = answer.ok ? "answered" : "failed";
            if (answer.ok) root.readAvailability();
            else root.availabilityOwner = "";
            const settlement = root.installSettlement;
            root.installSettlement = null;
            if (settlement !== null) settlement();
        }
    }

    // argv and collectors are set before starting; runningChanged also
    // handles a failed start without an exited signal.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/StdioCollector/
    Process {
        id: availabilityReader
        property var names: []
        property var completion: null
        stdout: StdioCollector { id: availabilityOutput }
        stderr: StdioCollector { id: availabilityErrors }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const reply = Logic.aurAvailabilityRead(completion, availabilityOutput.text, names, root.aurAvailability);
            const metadata = reply.ok ? reply.metadata : { machine: null, packages: {}, error: "read-failed" };
            if (!reply.ok) console.warn(reply.line + " " + availabilityErrors.text.trim());
            if (metadata.error !== undefined && reply.ok) console.warn("requirements: availability=" + metadata.error);
            for (const name of names) {
                if (!Object.prototype.hasOwnProperty.call(metadata.packages, name)) metadata.packages[name] = { error: "read-failed" };
                else if (metadata.packages[name].error !== undefined) console.warn("requirements: package=" + name + " availability=" + metadata.packages[name].error);
            }
            root.aurAvailability = metadata;
            root.readAvailability();
        }
    }
}
