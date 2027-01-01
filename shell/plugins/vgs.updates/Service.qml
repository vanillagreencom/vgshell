import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "UpdatesLogic.js" as Logic

// Owns vgs.updates runtime state: cached snapshot readback, the last update
// run's outcome, one check process, cadence timers, IPC and every status
// write. The widget and the window
// read status only; this service is the single writer.
Item {
    id: root

    property var shell: null
    property bool registered: false
    // `cached` on the snapshot is true when it was read from the cache at
    // start, the one origin that can predate this boot
    // (UpdatesLogic.snapshotBeforeBoot); nothing publishes or writes it.
    property var snapshot: null
    // Whether the startup reads have answered, loaded or failed: until then
    // no timer is set, so a service rebuilt with a fresh cache does not
    // check before it reads it and the current boot time.
    property bool cacheRead: false
    property bool bootRead: false
    property var bootedAt: null
    // Startup, admission, execution and publication are one refresh lifetime.
    property string phase: "idle"
    readonly property bool checking: phase !== "idle"
    property string checkSource: ""
    property var checkStream: null
    // A failed stream can still have delivered valid source results. They
    // stay visible without advancing the last completed check or its timer.
    property var partialReadings: null
    // Retry errors belong to their committed source until it answers again.
    property var retryFailures: ({})
    property string admission: "unknown"
    // Whether a run's end, its own check or its TUI's, arrived during a
    // refresh that may have read the packages before the run's last step:
    // that refresh is replaced once.
    property bool queued: false
    // Whether the update run now ending asked its own check (`check run`,
    // tui/pipeline.sh), so its TUI's end starts none.
    property bool runChecked: false
    // The last update run's outcome, UpdatesLogic.runOutcome of
    // outcome.json, null before one is read.
    property var lastRun: null
    property var lastAuto: null
    // The last reading of `vgshell pkg prepared`, null before one, and
    // whether a later read failed. The record is the only owner of what is
    // ready, flagged or waiting.
    property var prepared: null
    property bool preparedUnread: false
    // The panel holds one question, "restart" or "prepared", "" for none.
    // Only its owner hides it. A second question waits for it to close.
    property string question: ""
    property string waitingQuestion: ""
    // Keep the daily history and the boot's restart debt. Only a fresh
    // compatibility reading can release the current restart advice.
    property bool autoRepairHeld: false
    readonly property bool repairBusy: autoState?.running === true
        || ["update", "update-source", "prepared"].some(name => currentTuiState[name]?.running === true)
    readonly property var shellStartedAt: /^\d+$/.test(Quickshell.env("VGSHELL_STARTED_AT")) ? Number(Quickshell.env("VGSHELL_STARTED_AT")) : null
    // The TUI state this instance last read, null before the first read.
    property var lastTuiState: null
    property string checkFailure: ""
    property double failedAt: -1
    property var reported: ({})
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/vgshell/updates"
    readonly property string statusPath: stateDir + "/status.json"
    readonly property string outcomePath: stateDir + "/outcome.json"
    readonly property string autoDir: stateDir + "/auto"
    readonly property string bootPath: "/proc/stat"
    readonly property string bootIdPath: "/proc/sys/kernel/random/boot_id"
    readonly property string restartMarkerPath: stateDir + "/restart-owed"
    readonly property string packageLogPath: "/var/log/pacman.log"
    // The last completed transaction this instance read in the package log
    // (UpdatesLogic.packageLogFacts), null before the first read.
    property var packageLogMark: null
    // Whether the next read takes the refresh mark without asking a check:
    // the check asked with it covers the transactions already there. Any
    // answer ends it; after a failed read the next read judges them, which
    // costs at most one more check and loses none.
    property bool packageLogRebase: false
    // Whether a read was asked while one was in flight, which may predate
    // what the ask is for: that result is dropped and the log read again.
    property bool packageLogAgain: false
    // Restore the boot's confirmed reading before judging the current log.
    property string bootId: ""
    property bool restartMarkerRead: false
    property bool restartMarkerUnread: false
    property bool restartOwed: false
    property bool restartUnread: false
    readonly property string checkScript: String(Qt.resolvedUrl("bin/check")).replace(/^file:\/\//, "")
    readonly property var factsCommand: [String(Qt.resolvedUrl("bin/facts")).replace(/^file:\/\//, ""),
        Quickshell.shellDir + "/../bin/lib/qml-library.js"]
    readonly property string vgshellPath: Quickshell.shellDir + "/../bin/vgshell"
    readonly property string connectivityPath: Quickshell.shellDir + "/../bin/lib/connectivity.js"
    readonly property int currentIntervalMs: Logic.intervalMs(shell === null ? null : shell.settings)
    readonly property var currentTuiState: shell === null || shell.tui === undefined ? ({}) : shell.tui.state
    readonly property var autoState: shell?.autoUpdate?.state
    // The run whose end the outcome must answer, "" while one is running:
    // the running one publishes its outcome before it builds, and the last
    // ended record is still that of the run before it.
    readonly property string autoEnd: autoState?.running ? "" : autoState?.endedRun ?? ""
    readonly property bool autoEnabled: !!shell?.autoUpdate && shell.settings.autoUpdate === true
    readonly property var systemAvailable: shell?.autoUpdate?.systemAvailable ?? null
    readonly property bool systemUpgrade: shell?.autoUpdate?.systemUpgrade === true
    readonly property bool rightDue: !!shell?.autoUpdate && shell.autoUpdate.autoRight(shell.settings)
    readonly property string autoTime: autoEnabled ? shell.settings.autoTime : ""
    readonly property var accessOperation: shell?.autoUpdate?.access ?? null
    property string grantState: "unread"
    property double autoDue: 0
    // Whether an install run of this plugin's TUIs (shell.tui.state is keyed
    // by script name) has not yet asked its own check: until then its
    // transactions are its own, and that check, which tui/pipeline.sh asks
    // after its last package step, covers them. The log viewer installs
    // nothing.
    // Auto update has its own record and never asks for a check mid-run.
    readonly property bool installing: autoState?.running === true
        || (!runChecked && ["update", "update-source", "prepared"].some(name => (currentTuiState[name] || {}).running === true))
    // The reboot-notice system step, which the core probes again after its
    // run in core/system and after each plugin scan.
    readonly property var rebootStep: shell === null ? null : shell.system.state["reboot-notice"]
    readonly property string rebootRequest: shell === null || typeof shell.settings.rebootNotice !== "string" ? "" : shell.settings.rebootNotice
    readonly property bool pageViewed: shell !== null && shell.status.viewed
    property bool rebootOfferVisited: false
    property bool updateAfterRebootNotice: false
    // Another Update press must wait for the setup terminal to end.
    property bool rebootSetupRunning: false
    // The AUR command setting, which decides what the VGS row says installs
    // a new release package (UpdatesLogic.publishedNote).
    readonly property string aurCommand: shell === null || typeof shell.settings.aurCommand !== "string" ? "" : shell.settings.aurCommand

    onShellChanged: {
        start();
        offerRebootNotice();
    }
    onCurrentIntervalMsChanged: schedule()
    onAutoTimeChanged: {
        autoDue = Logic.nextAutoSlot(autoTime, Date.now());
        publishNow();
    }
    onSystemAvailableChanged: {
        if (!registered) return;
        if (systemAvailable !== false && (autoEnabled || pageViewed || grantState === "active")) readAutoAccess();
        else publishNow();
    }
    onRightDueChanged: {
        if (!registered) return;
        if (rightDue && grantState !== "checking") readAutoAccess();
        else publishNow();
    }
    onAccessOperationChanged: {
        if (registered && accessOperation !== null && (rightDue || pageViewed ||
                accessOperation.result !== "idle" || grantState === "checking")) readAutoAccess();
    }
    onAutoEndChanged: {
        if (!registered) return;
        readAutoOutcome();
        if (autoEnd !== "") preparedProc.send(["prepared"]);
    }
    onRebootStepChanged: {
        publishNow();
        offerRebootNotice();
    }
    onPageViewedChanged: {
        if (!pageViewed) rebootOfferVisited = false;
        if (pageViewed && registered) readAutoAccess();
        offerRebootNotice();
    }
    onRebootRequestChanged: {
        // Qt.callLater runs its callback when the engine returns to the event loop
        // (doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method). managerChoose
        // must read the new setting and report the user's press first. A
        // stored request or config edit is cleared without starting a step.
        if (rebootRequest !== "") Qt.callLater(clearRebootRequest);
    }
    onSystemUpgradeChanged: publishNow()
    onAurCommandChanged: publishNow()
    // Only a run that ends after this instance first read the state starts
    // a check: `shell` arrives with every run an earlier instance saw end,
    // and this handler can run before onShellChanged does, so the first read
    // is recorded and judged by nothing (UpdatesLogic.tuiRunEnded). It reads
    // the state from its source, since the binding may not have followed a
    // new `shell` yet. A run that asked its own check starts no second one;
    // one stopped before it asked, or a TUI that asks none, gets this one.
    onCurrentTuiStateChanged: {
        if (shell === null) return;
        const state = shell.tui.state;
        if (Logic.tuiRunEnded(lastTuiState, state)) {
            readOutcome();
            if (shell.autoUpdate) preparedProc.send(["prepared"]);
            if (runChecked) runChecked = false;
            else {
                rebasePackageLog();
                requestCheck("tui");
            }
        }
        lastTuiState = state;
    }

    // A prior ended record may arrive during a live run's restoration.
    // Only the end of the live run can release its transactions for a check.
    property var lastAutoState: null
    onAutoStateChanged: {
        if (!autoState) return;
        const state = { auto: autoState };
        const ended = Logic.tuiRunEnded(lastAutoState, state);
        lastAutoState = state;
        if (!ended || autoState.running) return;
        rebasePackageLog();
        requestCheck("tui");
    }

    // Time is the shared wall clock. Consume the slot before asking the
    // presenter, even on refusal. It claims the local date across restarts.
    Connections {
        target: Time
        enabled: root.autoTime !== ""
        function onNowChanged() { root.autoTick(Time.now.getTime()); }
    }

    function autoTick(now) {
        if (autoDue === 0 || now < autoDue) return;
        const due = autoDue;
        autoDue = Logic.nextAutoSlot(autoTime, now);
        if (now - due >= 60000) return;
        // The runner independently checks the grant before pacman. An
        // unreadable listing here must never block the user's mise step.
        if (rightDue) readAutoAccess();
        const reply = shell.autoUpdate.run();
        if (reply !== "ok") console.warn("updates: " + reply);
    }

    function start() {
        if (shell === null || registered) return;
        registered = true;
        shell.shortcut.register("toggle", "Open or close Updates", () => root.toggleWindow());
        shell.shortcut.register("update-all", "Update all", () => {
            const reply = root.updateAll();
            if (reply !== "ok") root.showUpdateRefusal(reply);
        });
        shell.ipc.handle("check", arg => root.requestCheck(arg === "run" ? "run" : "ipc"));
        shell.ipc.handle("retry", source => root.retrySource(source));
        shell.ipc.handle("update-all", () => root.updateAll());
        shell.ipc.handle("reboot-notice-answer", choice => root.answerRebootNotice(choice));
        shell.ipc.handle("reboot-notice-dismissed", () => {
            const reply = root.answerRebootNotice("");
            if (reply !== "ok") root.showUpdateRefusal(reply);
            return reply;
        });
        shell.ipc.handle("question-shown", kind => root.questionShown(kind));
        shell.ipc.handle("question-closed", () => root.questionClosed());
        shell.ipc.handle("prepared-show", () => Logic.preparedOwed(root.prepared) ? root.ask("prepared") : "refused: prepared=none");
        shell.ipc.handle("prepared-answer", answer => root.answerPrepared(JSON.parse(answer)));
        shell.ipc.handle("status", () => JSON.stringify(shell.status.values));
        // handleChoice reports only the user's Settings press, never a
        // config edit or reload (plugin API, status.handleChoice).
        shell.status.handleChoice("rebootNotice", value => root.takeRebootRequest(value));
        shell.status.handleActions(press => {
            if (press.key !== "autoAccess" || !root.accessOperation || !press.action ||
                    Logic.scheduleAccess(root.systemAvailable, root.autoEnabled, root.rightDue, root.grantState, root.accessOperation).autoAccess.action !== press.action)
                return "refused: action=autoAccess reason=unavailable";
            return root.shell.autoUpdate.retryAccess();
        });
        cacheReader.path = statusPath;
        readOutcome();
        if (shell.autoUpdate) {
            readAutoOutcome();
            preparedProc.send(["prepared"]);
            if (shell.autoUpdate.autoRight(shell.settings) || shell.status.viewed || (systemAvailable === null && autoEnabled)) readAutoAccess();
        }
        bootReader.path = bootPath;
        bootIdReader.path = bootIdPath;
        packageLogWatch.path = packageLogPath;
        if (lastTuiState === null) lastTuiState = shell.tui.state;
        publishNow();
    }

    function toggleWindow() {
        const reply = shell.surfaces.toggle("window", "{}");
        if (reply !== "ok") console.warn("updates: window " + reply);
        return reply;
    }

    function offerRebootNotice() {
        if (shell === null || updateAfterRebootNotice) return;
        if (!pageViewed || !rebootStep || rebootStep.state !== "needed") {
            if (waitingQuestion === "restart") waitingQuestion = "";
            if (question === "restart") shell.surfaces.hide("panel");
            return;
        }
        if (rebootOfferVisited || !Logic.offerRebootNotice(rebootStep, shell.settings.rebootNoticeAnswered)) return;
        const reply = ask("restart");
        if (reply === "ok") rebootOfferVisited = true;
        else if (reply !== "queued") console.warn("updates: reboot offer " + reply);
    }

    // Asking the open question again hands the panel its new content.
    function ask(kind, problem) {
        if (question !== "" && question !== kind) {
            waitingQuestion = kind;
            return "queued";
        }
        const payload = kind === "prepared" ? { question: kind, prepared: prepared, problem: problem ?? "" } : { question: kind };
        return shell.surfaces.summon("panel", JSON.stringify(payload));
    }

    // Any caller can summon the panel. A prompt that another question took
    // the place of was not answered: it waits and is asked again.
    function questionShown(kind) {
        if (question === "prepared" && kind !== question) waitingQuestion = question;
        question = kind;
        return "ok";
    }

    // The panel is gone. The prompt's owner clears `question` before it
    // hides it, so a prompt still open here was closed by the user. A shell
    // that stops closes the panel too, and runs no deferred call: the
    // prompt then stays owed for the next start.
    function questionClosed() {
        if (question === "prepared") Qt.callLater(closePrepared);
        question = "";
        Qt.callLater(askWaiting);
        return "ok";
    }

    function askWaiting() {
        const kind = waitingQuestion;
        waitingQuestion = "";
        if (kind === "prepared") offerPrepared();
        else if (kind === "restart" && updateAfterRebootNotice) ask(kind);
        else if (kind === "restart") offerRebootNotice();
    }

    function closePrepared() {
        if (prepared?.run) preparedProc.send(["prepared-close", prepared.run]);
    }

    function offerPrepared() {
        if (prepared === null || !prepared.open || repairBusy) return;
        const reply = ask("prepared");
        if (reply !== "ok" && reply !== "queued") console.warn("updates: prepared packages " + reply);
    }

    function answerPrepared(answer) {
        if (answer.action === "leave") {
            preparedProc.send(["prepared-leave", answer.base, answer.tree]);
            return "ok";
        }
        const request = Logic.tuiRequest(answer.action, [answer.base, answer.tree]);
        const reply = shell.tui.run(request.name, request.args);
        // The terminal takes the prompt's place. Its end reads the record
        // again and asks about what is still open.
        if (reply === "ok") question = "";
        return reply;
    }

    // A failed answer is not asked again over a prompt the user closed.
    function takePrepared(reading) {
        preparedUnread = reading === null;
        if (reading !== null) prepared = reading;
        publishNow();
        const problem = preparedUnread ? "VGS could not read the prepared packages. Use Update all to install them." : preparedProc.problem;
        preparedProc.problem = "";
        if (question !== "prepared") {
            if (problem === "") offerPrepared();
        } else if (Logic.preparedOwed(prepared)) ask("prepared", problem);
        else {
            question = "";
            shell.surfaces.hide("panel");
        }
    }

    function runAll() {
        const request = Logic.tuiRequest("all");
        return shell.tui.run(request.name, request.args);
    }

    function updateAll() {
        if (autoState?.running) {
            const start = Date.parse(autoState.startedAt);
            return "refused: auto-update=running" + (isFinite(start) ? " since=" + Timestamp.clock(start) : "");
        }
        if (rebootSetupRunning) return "busy";
        updateAfterRebootNotice = true;
        if (!Logic.offerRebootNotice(rebootStep, shell.settings.rebootNoticeAnswered)) return finishUpdateOffer();
        return ask("restart");
    }

    function finishUpdateOffer() {
        const reply = runAll();
        if (reply === "ok") updateAfterRebootNotice = false;
        return reply;
    }

    function showUpdateRefusal(reply) {
        const problem = Logic.replyLine(reply);
        if (problem === "") return;
        const shown = shell.surfaces.summon("window", JSON.stringify({ problem }));
        if (shown !== "ok") console.warn("updates: window " + shown);
    }

    function answerRebootNotice(choice) {
        if (choice !== "" && choice !== "both" && choice !== "vgsOnly") return "refused: reboot-notice=choice";
        const setup = choice === "vgsOnly" && Logic.rebootNoticeRequested(choice, shell.status.values.rebootNotice);
        if (choice !== "") {
            const stored = shell.configure.set("rebootNoticeAnswered", true);
            if (stored !== "ok") return stored;
        }
        if (setup) {
            // status.act's done is released with its asking instance (plugin
            // API). The service outlives the hidden panel and Updates window,
            // so the update starts only after the setup terminal ends.
            const update = updateAfterRebootNotice;
            rebootSetupRunning = true;
            const reply = shell.status.act("rebootNotice", undefined, undefined, () => {
                root.rebootSetupRunning = false;
                if (!update) return;
                const launched = root.finishUpdateOffer();
                if (launched !== "ok") root.showUpdateRefusal(launched);
            });
            if (reply !== "ok") rebootSetupRunning = false;
            return reply;
        }
        if (updateAfterRebootNotice) return finishUpdateOffer();
        return "ok";
    }

    // The core's `core/system` run shows its root commands and asks before
    // it changes anything, and the probe after it moves the field.
    function takeRebootRequest(request) {
        if (shell === null || request === "") return;
        if (Logic.rebootNoticeRequested(request, reported.rebootNotice)) {
            const reply = shell.status.act("rebootNotice");
            if (reply !== "ok") console.warn("updates: reboot notice " + reply);
        }
        clearRebootRequest();
    }

    function clearRebootRequest() {
        if (shell === null || rebootRequest === "") return;
        const cleared = shell.configure.unset("rebootNotice");
        if (cleared !== "ok") console.error("updates: " + cleared);
    }

    function retrySource(source) {
        if (checking) return "busy";
        if (snapshot === null || !Logic.retryableSource(snapshot.sources, source)
            || (partialReadings !== null && !Logic.retryableSource(partialReadings.rows, source)))
            return "refused: check=source";
        return requestCheck("retry", source);
    }

    function requestCheck(reason, source) {
        if (reason === "run") {
            runChecked = true;
            rebasePackageLog();
        }
        if (checking && phase !== "publishing") {
            if (!queued && (reason === "run" || reason === "tui" || reason === "log")) {
                queued = true;
                checkStream = null;
                publishNow();
            }
            return "queued";
        }
        checkSource = source ?? "";
        checkStream = null;
        phase = "startup";
        if (!publishNow()) {
            phase = "publishing";
            return "refused: check=status-unavailable";
        }
        beginAdmission();
        return "started";
    }

    function beginAdmission() {
        if (phase !== "startup" || !cacheRead || !bootRead) return;
        phase = "admission";
        connectivityProc.command = ["node", connectivityPath];
        connectivityProc.running = true;
    }

    function finishRefresh() {
        // A transaction or TUI completion replaces the check, keeping
        // admission and unfinished results unpublished for the old run.
        if (queued) {
            queued = false;
            checkSource = "";
            checkStream = null;
            phase = "startup";
            beginAdmission();
            return;
        }
        phase = "publishing";
        // Publish the complete result under the mask; clearing checking is
        // the final write. A refused write leaves the mask in place.
        if (!publishNow(true)) return;
        phase = "idle";
        schedule();
    }

    function maybeCheck() {
        if (!cacheRead || !bootRead) return;
        if (phase === "startup") { beginAdmission(); return; }
        if (Logic.shouldRunCheck(snapshot, checking, Date.now(), currentIntervalMs, failedAt < 0 ? null : failedAt, bootedAt)) requestCheck("due");
        else schedule();
    }

    function schedule() {
        const delay = Logic.nextTimerDelay(snapshot, checking, Date.now(), currentIntervalMs, failedAt < 0 ? null : failedAt, cacheRead, bootRead, bootedAt);
        if (delay === null) {
            cadence.stop();
            return;
        }
        cadence.interval = Math.max(1000, Math.min(delay, 2147483647));
        cadence.restart();
    }

    function acceptCache(text) {
        const judged = Logic.parseSnapshotText(text);
        if (!judged.ok) {
            console.warn("updates: cache refused: " + judged.error);
            return false;
        }
        snapshot = Object.assign(judged.snapshot, { cached: true });
        checkFailure = "";
        failedAt = -1;
        publishNow();
        schedule();
        return true;
    }

    function takeCheckFrame(line) {
        if (queued) return;
        const previous = partialReadings !== null ? partialReadings.rows : snapshot === null ? [] : snapshot.sources;
        checkStream = Logic.checkFrame(checkStream, line, previous, checkSource);
        if (checkSource === "" && checkStream.error === undefined && checkStream.snapshot === null) publishNow();
    }

    function recordRetryFailure(reason) {
        retryFailures = Object.assign({}, retryFailures, { [checkSource]: Logic.retryFailureText(reason) });
    }

    function finishCheck(done, stderr) {
        if (!queued) {
            const stream = checkStream;
            if (done !== null && done.code === 0 && stream !== null && stream.error === undefined && stream.snapshot !== null) {
                snapshot = Logic.checkSnapshot(snapshot, stream, checkSource);
                if (checkSource === "") {
                    partialReadings = null;
                    failedAt = -1;
                    checkFailure = "";
                    retryFailures = {};
                } else {
                    if (partialReadings !== null) {
                        const updated = Logic.completedReadings(stream);
                        partialReadings = Object.assign(updated, { completed: partialReadings.completed.concat(updated.completed) });
                    }
                    const failures = Object.assign({}, retryFailures);
                    delete failures[checkSource];
                    retryFailures = failures;
                }
            } else {
                const line = String(stderr || "").split("\n").find(line => line !== "") || "no-output";
                const failure = done === null ? "start=failed"
                    : done.code !== 0 ? "exit=" + done.code + " " + line
                    : stream?.error ?? "unparseable check completion";
                if (checkSource === "") {
                    // A check that reached no server (bin/check's refusal,
                    // Logic.unreachedCheck) read nothing to show over the
                    // kept results.
                    if (stream !== null && stream.completed?.length > 0 && line !== "updates-check: refused: " + Logic.UNREACHED_CHECK)
                        partialReadings = Logic.completedReadings(stream);
                    checkFailure = failure;
                    failedAt = Date.now();
                } else {
                    recordRetryFailure(failure);
                }
            }
        }
        checkStream = null;
        finishRefresh();
    }

    function takeOutcome(outcome) {
        if (outcome === null) {
            console.warn("updates: outcome refused: " + outcomePath);
            return;
        }
        lastRun = outcome;
        publishNow();
    }

    function rebasePackageLog() {
        packageLogSettle.stop();
        readPackageLog(true);
    }

    function readPackageLog(rebase) {
        if (rebase === true) packageLogRebase = true;
        if (!bootRead || !restartMarkerRead) return;
        if (packageLogReader.path !== "") {
            packageLogAgain = true;
            return;
        }
        packageLogReader.path = packageLogPath;
    }

    // An unreadable log keeps the last refresh mark but makes the restart
    // reading unavailable.
    function takePackageLog(reading) {
        // An empty path unloads the view (FileView.path,
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView),
        // so the service holds the mark and none of the log between reads.
        packageLogReader.path = "";
        if (packageLogAgain) {
            packageLogAgain = false;
            Qt.callLater(readPackageLog);
            return;
        }
        const rebase = packageLogRebase;
        packageLogRebase = false;
        judgeRestart(reading === null ? null : reading.changes);
        if (reading === null) return;
        const mark = reading.mark;
        const completed = !rebase && Logic.packageLogCompleted(packageLogMark, mark);
        packageLogMark = mark;
        if (completed && !installing) requestCheck("log");
    }

    function judgeRestart(changes) {
        if (rebootReader.running) {
            rebootReader.queued = changes;
            return;
        }
        if (changes === null || changes.length === 0) {
            takeRestartReading(changes === null);
            return;
        }
        rebootReader.input = changes.join("\n") + "\n";
        rebootReader.command = factsCommand.concat(["reboot"]);
        rebootReader.stdinEnabled = true;
        rebootReader.running = true;
    }

    function takeRestartReading(unread) {
        restartUnread = unread;
        publishNow();
    }

    function restoreRestartMarker(savedBoot, unread) {
        if (savedBoot !== "" && savedBoot === bootId) restartOwed = true;
        restartMarkerRead = true;
        restartMarkerUnread = unread;
        publishNow();
        readPackageLog(false);
    }

    function rememberRestartOwed() {
        const write = !restartOwed || restartMarkerUnread;
        restartOwed = true;
        if (write && bootId !== "") restartMarker.setText(bootId + "\n");
    }

    function readOutcome() {
        if (engineReader.running) engineReader.queued = true;
        if (outcomeReader.running) { outcomeReader.queued = true; return; }
        outcomeReader.command = factsCommand.concat(["outcome", outcomePath]);
        outcomeReader.running = true;
    }

    function readAutoOutcome() {
        if (engineReader.running) engineReader.queued = true;
        if (autoReader.running) { autoReader.queued = true; return; }
        autoReader.command = factsCommand.concat(["auto-outcome", autoDir, autoEnd, autoEnd === "" ? "" : autoState.endedAt ?? ""]);
        autoReader.running = true;
    }

    function checkAutoRepair() {
        if (!lastAuto?.restartHeld || repairBusy || outcomeReader.running || autoReader.running) return;
        if (engineReader.running) {
            engineReader.queued = true;
            return;
        }
        engineReader.running = true;
    }

    // A new press or page visit invalidates a previous listing. Only the
    // last requested read may answer, even when the presenter disappeared.
    function readAutoAccess() {
        if (accessOperation === null || systemAvailable === false) return;
        grantState = "checking";
        publishNow();
        if (grantReader.running) {
            grantReader.queued = true;
            return;
        }
        if (!accessOperation.pending) grantReader.running = true;
    }

    function publishNow(completed) {
        if (shell === null) return false;
        const notice = Logic.rebootNoticeValue(rebootStep);
        // Retry keeps the last committed reading visible until its source
        // result has a successful process exit and a committed snapshot.
        const reading = checkSource === "" && checkStream?.rows !== undefined ? checkStream : partialReadings;
        const retry = { source: checkSource, failures: retryFailures };
        const access = Logic.scheduleAccess(systemAvailable, autoEnabled, rightDue, grantState, accessOperation);
        const values = Object.assign(Logic.publishValues(snapshot, completed !== true && checking, Date.now(), currentIntervalMs, checkFailure, aurCommand, admission, reading, retry),
            { lastRun: Logic.pendingOutcome(lastRun, shellStartedAt, bootedAt),
                lastAuto: Logic.autoNamed(lastAuto, prepared, preparedUnread),
                systemSchedule: access.systemSchedule,
                aurOptions: access.aurOptions,
                snapshotOptions: systemUpgrade ? "present" : "absent",
                autoSupport: access.autoSupport,
                autoAccess: access.autoAccess,
                accessState: access.accessState,
                restartReading: { owed: restartOwed, unread: restartUnread || restartMarkerUnread, held: autoRepairHeld } },
            { rebootNotice: notice, rebootNotices: Logic.rebootNoticeChoices(notice), rebootNoticeOwner: Logic.rebootNoticeOwnerValue(rebootStep) });
        const writes = Logic.statusWrites(reported, values);
        const next = Object.assign({}, reported);
        for (const write of writes) {
            const reply = shell.status.set(write.key, write.value);
            if (!shell.status.isOk(reply)) {
                console.error("updates: " + reply);
                reported = next;
                return false;
            }
            next[write.key] = write.value;
        }
        reported = next;
        return true;
    }

    // Reads the cache once, when start() sets its path; without `preload` it
    // would never read.
    FileView {
        id: cacheReader
        printErrors: false
        onLoaded: {
            root.cacheRead = true;
            root.acceptCache(text());
            root.maybeCheck();
        }
        onLoadFailed: error => {
            root.cacheRead = true;
            if (error !== FileViewError.FileNotFound) console.warn("updates: cache unreadable: " + error);
            root.publishNow();
            root.maybeCheck();
        }
    }

    // Reads once at start and each TUI end. The runtime reader migrates the
    // file before the pure current-format judge accepts it.
    // Process collectors finish before exited/running=false:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    Process {
        id: outcomeReader
        property bool queued: false
        property var completion: null
        stdout: StdioCollector { id: outcomeOut }
        stderr: StdioCollector { id: outcomeErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (done !== null && done.code === 0) {
                if (outcomeOut.text.trim() === "null") { root.lastRun = null; root.publishNow(); }
                else root.takeOutcome(Logic.runOutcome(outcomeOut.text));
            } else console.warn("updates: outcome unreadable: " + (done === null ? "start=failed" : "exit=" + done.code) + " " + outcomeErr.text.trim());
            if (queued) { queued = false; root.readOutcome(); }
            else root.checkAutoRepair();
        }
    }

    // Reads and writes of the prepared record, one at a time. Each write
    // ends with a new reading, and only the last reading asked for counts.
    Process {
        id: preparedProc
        property var queued: []
        property string problem: ""
        property int code: -1
        stdout: StdioCollector { id: preparedOut }
        stderr: StdioCollector { id: preparedErr }
        onExited: exitCode => { code = exitCode; }
        onRunningChanged: {
            if (running) return;
            const failed = code !== 0;
            const read = command[2] === "prepared";
            code = -1;
            if (failed) console.warn("updates: " + command[2] + " " + preparedErr.text.trim());
            if (!read && failed) problem = "VGS could not save your answer. Try again.";
            if (!read) queued = queued.concat([["prepared"]]);
            else if (queued.length === 0) root.takePrepared(failed ? null : Logic.preparedReading(Logic.parsedJson(preparedOut.text)));
            next();
        }
        function send(request) {
            queued = queued.concat([request]);
            next();
        }
        function next() {
            if (running || queued.length === 0) return;
            command = [root.vgshellPath, "pkg"].concat(queued[0]);
            queued = queued.slice(1);
            running = true;
        }
    }

    // The installed CLI owns the noninteractive grant check. A failed
    // Process start reports only runningChanged, as for outcomeReader.
    Process {
        id: grantReader
        property bool queued: false
        property var completion: null
        command: [root.vgshellPath, "sudo", "auto-status"]
        stdout: StdioCollector { id: grantOut }
        stderr: StdioCollector { id: grantErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (queued) {
                queued = false;
                root.readAutoAccess();
                return;
            }
            root.grantState = root.shell.autoUpdate.autoGrantReport(done, grantOut.text, grantErr.text);
            root.publishNow();
        }
    }

    // The presenter replaces the outcome before publishing the end record.
    // Drop a startup read overtaken by that end, then take the newer answer.
    Process {
        id: autoReader
        property bool queued: false
        property var completion: null
        stdout: StdioCollector { id: autoOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (queued) {
                queued = false;
                root.readAutoOutcome();
                return;
            }
            try {
                if (done === null || done.code !== 0 || done.status !== 0) throw new Error("unreadable");
                root.lastAuto = JSON.parse(autoOut.text);
            } catch (error) {
                root.lastAuto = Logic.autoOutcome(undefined, root.autoEnd, null, null);
            }
            root.autoRepairHeld = root.lastAuto?.restartHeld === true;
            root.publishNow();
            root.checkAutoRepair();
        }
    }

    // A later outcome or a new transaction overtakes any reading in flight.
    Process {
        id: engineReader
        property bool queued: false
        property var completion: null
        command: root.factsCommand.concat(["engine-qt"])
        stdout: StdioCollector { id: engineOut }
        stderr: StdioCollector { id: engineErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            if (queued) {
                queued = false;
                root.checkAutoRepair();
                return;
            }
            if (root.repairBusy) return;
            root.autoRepairHeld = !Logic.compatibleEngine(done, engineOut.text, engineErr.text);
            root.publishNow();
        }
    }

    FileView {
        id: bootReader
        onLoaded: {
            root.bootedAt = Logic.parseBootTime(text());
            root.bootRead = true;
            if (root.bootedAt === null) console.warn("updates: boot time unreadable");
            root.publishNow();
            root.readPackageLog(false);
            root.maybeCheck();
        }
        onLoadFailed: error => {
            root.bootedAt = null;
            root.bootRead = true;
            console.warn("updates: boot time unreadable: " + error);
            root.readPackageLog(false);
            root.maybeCheck();
        }
    }

    // Linux's random/boot_id is stable for the boot even if the clock moves
    // (kernel documentation, sysctl/kernel § random).
    FileView {
        id: bootIdReader
        printErrors: false
        onLoaded: {
            root.bootId = Logic.bootIdentifier(text());
            if (root.bootId !== "") restartMarker.path = root.restartMarkerPath;
            else {
                console.warn("updates: boot id malformed");
                root.restoreRestartMarker("", true);
            }
        }
        onLoadFailed: error => {
            console.warn("updates: boot id unreadable: " + error);
            root.restoreRestartMarker("", true);
        }
    }

    FileView {
        id: restartMarker
        printErrors: false
        // The marker reaches disk before an owed reading is published.
        // Quickshell 0.3.1 FileView's atomic writer also creates missing parents.
        blockWrites: true
        atomicWrites: true
        onLoaded: {
            const savedBoot = Logic.bootIdentifier(text());
            if (savedBoot === "") console.warn("updates: restart marker malformed");
            root.restoreRestartMarker(savedBoot, savedBoot === "");
        }
        onLoadFailed: error => {
            const unread = error !== FileViewError.FileNotFound;
            if (unread) console.warn("updates: restart marker unreadable: " + error);
            root.restoreRestartMarker("", unread);
        }
        onSaved: root.restartMarkerUnread = false
        onSaveFailed: error => {
            root.restartMarkerUnread = true;
            console.warn("updates: restart marker unwritten: " + error);
        }
    }

    // Watches the package log for a transaction an install outside the
    // Updates window completed. The engine's view watches the file and its
    // folder, and reports the file again once it is created or replaced, so
    // a log missing at start or rotated keeps its watch (FileView::
    // onWatchedDirectoryChanged in the shipped engine's src/io/fileview.cpp).
    FileView {
        id: packageLogWatch
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: if (!root.installing) packageLogSettle.restart()
    }

    // A transaction's hooks write after its completed line, and a script's
    // next transaction follows within seconds: one read once the log has
    // been quiet this long takes the burst as one change, well inside the
    // minute an outside install may take to reach the count.
    Timer {
        id: packageLogSettle
        objectName: "packageLogSettle"
        interval: 5000
        repeat: false
        onTriggered: root.readPackageLog(false)
    }

    FileView {
        id: packageLogReader
        printErrors: false
        onLoaded: root.takePackageLog(Logic.packageLogFacts(text(), root.bootedAt))
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                // A system without pacman has no transaction log to read.
                const reading = Logic.packageLogFacts("", root.bootedAt);
                reading.changes = root.shell.requirements.missing.includes("pacman-conf") ? [] : null;
                root.takePackageLog(reading);
            } else {
                console.warn("updates: package log unreadable: " + error);
                root.takePackageLog(null);
            }
        }
    }

    // Process.started opens the channel for write(). Turning stdinEnabled
    // off closes it so facts can read to EOF. The collectors finish before
    // exited and the running change (Quickshell.Io/Process in 0.3.1).
    Process {
        id: rebootReader
        property string input: ""
        property var queued: undefined
        property var code: null
        stdout: StdioCollector { id: rebootOut }
        stderr: StdioCollector { id: rebootErr }
        onStarted: {
            write(input);
            input = "";
            stdinEnabled = false;
        }
        onExited: exitCode => { code = exitCode; }
        onRunningChanged: {
            if (running) return;
            const done = code;
            code = null;
            input = "";
            // An earlier positive still holds if another read found a
            // rotated or unreadable log while this one was being judged.
            const owed = done === 0 && rebootOut.text !== "";
            if (owed) root.rememberRestartOwed();
            if (queued !== undefined) {
                const latest = queued;
                queued = undefined;
                root.judgeRestart(latest);
                if (owed) root.publishNow();
                return;
            }
            if (done !== 0)
                console.warn("updates: reboot-packages=unread " + (done === null ? "start=failed" : "exit=" + done) + " " + rebootErr.text.trim());
            root.takeRestartReading(done !== 0);
        }
    }

    Process {
        id: connectivityProc
        stdout: StdioCollector { id: connectivityOut }
        property var completion: null
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const connectivity = Logic.connectivityAdmission(done, connectivityOut.text);
            if (root.checkSource === "") root.admission = connectivity;
            if (connectivity === "online") {
                root.phase = "check";
                const command = [root.checkScript, "--vgshell", root.vgshellPath];
                checkProc.command = root.checkSource === "" ? command : command.concat(["--source", root.checkSource]);
                checkProc.running = true;
            } else {
                if (root.checkSource === "") root.failedAt = Date.now();
                else if (!root.queued) root.recordRetryFailure(connectivity);
                root.finishRefresh();
            }
        }
    }

    // Process reports exited before running becomes false, after its
    // collectors finish (quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process).
    // SplitParser sends each newline-delimited frame while the process runs:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/SplitParser/
    Process {
        id: checkProc
        stdout: SplitParser { onRead: line => root.takeCheckFrame(line) }
        stderr: StdioCollector { id: checkErr }
        property var completion: null
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            root.finishCheck(done, checkErr.text);
        }
    }

    Timer {
        id: cadence
        repeat: false
        interval: root.currentIntervalMs
        onTriggered: {
            if (Logic.shouldRunCheck(root.snapshot, root.checking, Date.now(), root.currentIntervalMs, root.failedAt < 0 ? null : root.failedAt, root.bootedAt)) root.requestCheck("timer");
            else {
                root.publishNow();
                root.schedule();
            }
        }
    }
}
