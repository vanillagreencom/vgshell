import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import qs.Commons
import "LockModel.js" as LockModel

// The lock's service. It asks the core for the one session lock and hands
// it LockView, which the core's lock host builds on every screen; the core
// keeps the session locked when this plugin is disabled, rebuilt or gone,
// and the compositor keeps it locked when the shell dies. Within the shell,
// a password PAM accepts, checked through this plugin's own stack in
// pam/, unlocks. The default-off temporary-unlock setting permits renewable
// password-free access through session IPC (D160). With restore on, another client of the session
// can take the lock over and release it (D062).
//
// Entry points, each named to the core as the lock's cause: the shortcut
// `lock` (SUPER+DELETE in the manifest) and the IPC function `vgshell ipc
// call vgs.lock invoke lock ''`, which `vgshell lock` calls, are manual; the
// lock stage watch after `idleLockSeconds` without input is idle, with the
// ticket the watch handed it, so a running screensaver can stay over the
// lock; the before-sleep hook bin/sleep-watch under a logind delay
// inhibitor is sleep. At start it reads Hyprland's monitors and locks again
// a session a shell that died left locked, and a rebuilt holder hands its
// lock screen over again; both are restore. Manual, sleep and restore
// always show the lock screen.
//
// A lock the compositor refuses or ends, as while another locker such as
// hyprlock holds the session or releases it under this lock, drops the
// core's request (SessionLock); the service publishes it in the `lock`
// status, and a sleep waiting on it is released as refused. A suspend that went ahead unconfirmed is published in
// `lastSleep`, logged, and sent as a notification once the user is back at the
// desktop.
//
// The password lives in `password` while it is typed and in PAM's answer
// while it is checked, and is never logged, published or answered over IPC.
// `checks` counts the checks started, for the status reply, and each start
// logs `lock: check=started`, which outlives the instance and the shell.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    property var registeredWith: null

    // Whether the session is locked, read through the core's shared
    // `session` state (D056): from a lock request until the compositor lets
    // go. The `lock` capability is this plugin's authority to lock, unlock
    // and hand over its screen.
    readonly property bool locked: shell !== null && shell.session.locked
    readonly property bool secure: shell !== null && shell.lock.secure
    readonly property int compositorEnds: shell === null ? 0 : shell.lock.compositorEnds
    readonly property int idleLockSeconds: shell === null ? 0 : shell.settings.idleLockSeconds
    // The lock stage's owner in the core's record: the watch is taken
    // again when this plugin becomes the owner or stops being it.
    readonly property string lockStageOwner: {
        const row = shell === null ? undefined : shell.idle.stages.find(stage => stage.stage === "lock");
        return row === undefined ? "" : row.plugin;
    }
    readonly property bool lockBeforeSleep: shell !== null && shell.settings.lockBeforeSleep === true
    readonly property bool delegateAllowed: shell !== null && shell.settings.allowDelegateUnlock === true
    readonly property bool delegateActive: shell !== null && shell.lock.temporary
    // The hook's commands the last scan did not find; a rescan after the
    // requirement notice installs them starts the hook.
    readonly property var sleepMissing: shell === null ? [] : shell.requirements.missing.filter(command => LockModel.SLEEP_COMMANDS.indexOf(command) !== -1)

    // The lock screen drawn on each screen, as LockView reports it.
    property var views: []

    function viewShown(view) {
        if (views.indexOf(view) === -1) views = views.concat([view]);
    }

    function viewGone(view) {
        views = views.filter(v => v !== view);
    }

    // The field's text on every screen, one value so every screen shows it.
    property string password: ""
    property bool checking: false
    property int checks: 0
    property int failures: 0
    property double pauseMs: 0
    property string failure: ""
    property string answer: ""
    property string pamError: ""
    // pam_faillock's pause, read from the plugin's own PAM stack.
    property var faillock: null
    property var idleDisposer: null
    // The theme's current background image, the target of the state
    // directory's `background` link, read at each lock; "" for none.
    property string backgroundPath: ""

    // Compositor ends seen, and whether the last lock asked for was refused.
    property int seenEnds: -1
    property bool refused: false

    // Retry less often after the initial wait, but do not give up while
    // an output can still appear behind an already locked compositor.
    property int strandedTries: 20
    property bool strandedDone: false

    // The before-sleep hook: `off`, `missing`, `starting`, `held`,
    // `unconfirmed` or `failed` with its detail; whether a sleep waits for the lock to be
    // confirmed; the exit the hook's run recorded, null before one; and the
    // notice of a missed suspend still to send, null for none.
    property string sleepState: "off"
    property var sleepDetail: null
    property bool sleepPending: false
    // Secure acknowledgement ends sleepPending before actual sleep. Only
    // a fresh non-preparing hook's ready event permits temporary access.
    property bool sleepReady: false
    property var sleepExit: null
    property var missedSleep: null

    onShellChanged: {
        if (shell === null) return;
        if (registeredWith === null) {
            registeredWith = shell;
            shell.shortcut.register("lock", "Lock the session", () => root.lock("manual"));
            shell.ipc.handle("lock", () => root.lock("manual"));
            shell.ipc.handle("status", () => root.statusJson());
            shell.ipc.handle("delegate-unlock", arg => root.delegateAccess(arg, false));
            shell.ipc.handle("delegate-renew", arg => root.delegateAccess(arg, true));
        }
        if (seenEnds < 0) seenEnds = shell.lock.compositorEnds;
        // A holder rebuilt while locked hands the lock screen over again.
        if (shell.lock.locked && !shell.lock.hasContent) lock("restore");
        watchIdle();
        publishLock();
        publishSleep();
        publishDelegate();
        strandedCheck();
    }
    onIdleLockSecondsChanged: watchIdle()
    onLockStageOwnerChanged: watchIdle()
    // A changed setting or a scan that changed what is missing, such as
    // after the requirement notice installed a command, takes the hook
    // again at once rather than at the next retry.
    onLockBeforeSleepChanged: retrySleep()
    onSleepMissingChanged: retrySleep()
    onDelegateAllowedChanged: {
        if (!delegateAllowed && delegateActive) endTemporary("revoked");
        publishDelegate();
    }
    onDelegateActiveChanged: publishDelegate()
    onLockedChanged: {
        if (locked) return;
        reset();
        showMissedSleep();
        if (delegateActive) temporaryNotice();
    }
    onSecureChanged: {
        if (!secure) return;
        finishStrandedCheck();
        refused = false;
        publishLock();
        confirmSleep();
    }
    onCompositorEndsChanged: {
        if (seenEnds < 0 || compositorEnds <= seenEnds) return;
        seenEnds = compositorEnds;
        refused = true;
        publishLock();
        if (sleepPending) {
            sleepPending = false;
            sleepWatch.write("refused\n");
        }
    }

    // `ok`, or the core's refusal. The compositor answers later: a refusal
    // shows in the `lock` status and the IPC `status` reply's `refusals`.
    // CAUSE is one of the core's lock causes; an idle lock passes TICKET.
    function lock(cause, ticket) {
        if (shell === null) return "refused: lock=not-ready";
        if (!backgroundProc.running) backgroundProc.running = true;
        return shell.lock.lock(lockView, cause === "idle" ? { cause: cause, ticket: ticket } : { cause: cause });
    }

    // IpcHandler carries arguments, not a peer identity. This permission
    // applies to all callers reaching session IPC, never to a claimed name:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/IpcHandler/
    // REVISIT(D160): Isolating one delegate needs a protected identity.
    function delegateAccess(arg, renew) {
        const action = renew ? "delegate-renew" : "delegate-unlock";
        function refuse(reason, seconds) {
            console.info("lock: " + action + "=refused reason=" + reason + " authority=session-ipc" + (seconds === undefined ? "" : " seconds=" + seconds));
            return "refused: " + action + "=" + reason;
        }
        if (!delegateAllowed) return refuse("disabled");
        // External desk tools produce one bounded numeric JSON field. No
        // prompt, caller claim or secret is accepted or echoed on failure.
        if (typeof arg !== "string" || arg.length > 64 || !/^[\x20-\x7e]*$/.test(arg)) return refuse("argument");
        let request;
        try { request = JSON.parse(arg); } catch (e) { return refuse("argument"); }
        if (request === null || typeof request !== "object" || Array.isArray(request)
            || Object.keys(request).length !== 1 || !Object.prototype.hasOwnProperty.call(request, "seconds")
            || !Number.isInteger(request.seconds) || request.seconds < 1 || request.seconds > 60) return refuse("argument");
        const seconds = request.seconds;
        if (!renew && delegateActive) return refuse("busy", seconds);
        if (!renew && (!locked || !secure)) return refuse("not-secure", seconds);
        if (checking) return refuse("checking", seconds);
        if (lockBeforeSleep && !sleepReady) return refuse("sleep", seconds);
        if (!renew) reset();
        const reply = renew ? shell.lock.renewFor(seconds * 1000) : shell.lock.unlockFor(seconds * 1000);
        if (reply !== "ok") {
            console.info("lock: " + action + "=refused reason=core authority=session-ipc seconds=" + seconds + " reply=" + reply);
            return reply;
        }
        console.info("lock: " + action + "=granted authority=session-ipc seconds=" + seconds);
        return "ok";
    }

    function temporaryNotice() {
        const notice = shell.notify.send({ title: "Temporary desktop access", message: "The desktop will lock again after this step or when its time limit ends.", tone: "info", icon: "lock-open", urgency: "normal", transient: true });
        if (notice !== "ok") console.warn("lock: delegate-notice=refused reply=" + notice);
    }

    // End an active release early with a lock request of cause
    // `release-end`, which the core takes as the end of the release and
    // which shows the lock screen. REASON is `revoked` or `sleep-hook`. A
    // refused request leaves the release running, save `lock=released`:
    // this instance is being disposed, and the core relocks a disposed
    // owner's release itself.
    function endTemporary(reason) {
        const reply = lock("release-end");
        if (reply === "ok") console.info("lock: delegate-release=ending reason=" + reason);
        else if (reply === "refused: lock=released") console.info("lock: delegate-release=disposed reason=" + reason);
        else console.error("lock: delegate-release=refused reason=" + reason + " reply=" + reply);
    }

    Process {
        id: backgroundProc
        command: ["readlink", "-e", "--", Paths.stateDir + "/background"]
        stdout: StdioCollector { id: backgroundOut; waitForEnd: true }
        onExited: code => root.backgroundPath = code === 0 ? backgroundOut.text.trim() : ""
    }

    function reset() {
        // Abort can complete a conversation. Disarm it before calling PAM.
        checking = false;
        if (pam.active) pam.abort();
        password = "";
        answer = "";
        pamError = "";
        failure = "";
    }

    // Check PASSWORD through PAM. The answer is held until PAM asks for it.
    function submit(password) {
        const attempt = LockModel.submitDecision({
            locked: locked, checking: checking || pam.active, hasPassword: password.length !== 0,
            failures: failures, pauseMs: pauseMs, elapsed: pauseMs === 0 ? 0 : pauseClock.elapsedMs()
        }, faillock);
        if (attempt.kind === "ignored") return;
        root.password = "";
        if (attempt.kind === "paused") {
            failure = attempt.text;
            return;
        }
        failures = attempt.failures;
        pauseMs = 0;
        failure = "";
        answer = password;
        pamError = "";
        checking = true;
        checks += 1;
        console.info("lock: check=started");
        if (!pam.start()) settleCheck("fault");
    }

    function settleCheck(result) {
        const completion = LockModel.completionDecision(result, checking, failures, faillock, pamError);
        if (completion === null) return;
        answer = "";
        checking = false;
        failures = completion.failures;
        failure = completion.text;
        // PAM may refuse first; once our pause starts, no check can
        // extend its tally. Start our wait after PAM has answered.
        pauseMs = completion.pauseMs;
        if (pauseMs > 0) pauseClock.restart();
        if (completion.kind === "success") {
            const reply = shell.lock.unlock();
            if (reply !== "ok") console.error("lock: unlock=refused reply=" + reply);
        }
    }

    function fail() { settleCheck("failed"); }

    // QS 0.3.1 ElapsedTimer uses QElapsedTimer; a wall clock edit cannot
    // shorten the pause, and time asleep can only extend it.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ElapsedTimer/
    ElapsedTimer { id: pauseClock }

    function respond() {
        if (checking && pam.active && pam.responseRequired) pam.respond(answer);
    }

    // The lock stage watch at `idleLockSeconds`, taken again when the
    // setting changes; the core holds no watch while it is Never. The core
    // refuses the watch while another plugin owns the stage, which the
    // plugin page lists as a problem.
    function watchIdle() {
        if (idleDisposer !== null) idleDisposer();
        idleDisposer = null;
        if (shell === null) return;
        try {
            idleDisposer = shell.idle.watchStage("lock", (idle, ticket) => {
                if (!idle || root.locked) return;
                const reply = root.lock("idle", ticket);
                if (reply !== "ok") console.warn("lock: idle " + reply);
            });
        } catch (e) {
            console.info("lock: idle watch " + e.message);
        }
    }

    function statusJson() {
        return JSON.stringify({ locked: locked, secure: secure, refusals: seenEnds < 0 ? 0 : seenEnds, checking: checking, checks: checks, failures: failures, idleLockSeconds: idleLockSeconds, sleep: sleepState, strandedDone: strandedDone, delegateAllowed: delegateAllowed, delegateActive: delegateActive });
    }

    // Each status value last published, as JSON by key, so an unchanged
    // one is written once.
    property var published: ({})

    function publish(key, value) {
        if (shell === null) return;
        const text = JSON.stringify(value);
        if (published[key] === text) return;
        const reply = shell.status.set(key, value);
        if (!shell.status.isOk(reply)) {
            console.warn("lock: status " + reply);
            return;
        }
        const next = Object.assign({}, published);
        next[key] = text;
        published = next;
    }

    function publishLock() {
        publish("lock", LockModel.lockStatus(refused));
    }

    function publishDelegate() {
        publish("temporaryAccess", { tone: "info", text: delegateActive ? "Temporary access is active" : delegateAllowed ? "Allowed" : "Off" });
    }

    // ------------------------------------------------------------ stranded

    function strandedCheck() {
        if (shell === null || strandedDone || strandedProc.running) return;
        if (locked) { strandedReading("unknown"); return; }
        strandedProc.running = true;
    }

    function finishStrandedCheck() {
        strandedDone = true;
        strandedRetry.stop();
    }

    function strandedReading(state) {
        if (shell === null || strandedDone) return;
        const action = LockModel.strandedDecision(state, locked, secure);
        if (action === "done") { finishStrandedCheck(); return; }
        if (action === "restore") {
            console.info("lock: session=stranded; locking it again");
            lock("restore");
        }
        if (strandedDone) return;
        if (strandedTries > 0) strandedTries -= 1;
        strandedRetry.restart();
    }

    Process {
        id: strandedProc
        command: ["hyprctl", "-j", "monitors"]
        stdout: StdioCollector { id: strandedOut; waitForEnd: true }
        property var recorded: null
        onExited: code => { recorded = code; }
        // As with sleepWatch, a failed start has no exited signal.
        onRunningChanged: {
            if (running) return;
            const code = recorded;
            recorded = null;
            root.strandedReading(code === 0 ? SessionLockState.read(strandedOut.text) : "unknown");
        }
    }

    Timer {
        id: strandedRetry
        interval: root.strandedTries > 0 ? 500 : 5000
        onTriggered: root.strandedCheck()
    }

    // --------------------------------------------------------------- sleep

    function publishSleep() {
        if (shell === null) return;
        let state = sleepState, detail = sleepDetail;
        if (!lockBeforeSleep) state = "off";
        else if (sleepMissing.length > 0) { state = "missing"; detail = sleepMissing; }
        else if (state === "off" || state === "missing") state = "starting";
        publish("sleep", LockModel.sleepStatus(state, detail));
        // The requirement notice installs what the hook needs in one click.
        // No press raises it, so it rests after Not now.
        if (state === "missing") shell.requirements.suggest(sleepMissing);
    }

    function retrySleep() {
        sleepRetry.stop();
        publishSleep();
    }

    function confirmSleep() {
        if (!sleepPending || !secure) return;
        sleepPending = false;
        sleepWatch.write("secure\n");
    }

    function released(reason) {
        const record = LockModel.lastSleep(reason);
        publish("lastSleep", record.status);
        if (record.notice === null) return;
        console.warn("lock: sleep=unlocked reason=" + reason);
        missedSleep = record.notice;
        if (!locked) showMissedSleep();
    }

    // A refused send keeps the warning, so the next unlock sends it again.
    function showMissedSleep() {
        if (missedSleep === null || shell === null) return;
        const reply = shell.notify.send(missedSleep);
        if (reply !== "ok") {
            console.error("lock: notice " + reply);
            return;
        }
        missedSleep = null;
    }

    // Process destruction kills systemd-inhibit alone when this service
    // is removed. Its child still needs TERM to run sleep-watch's EXIT
    // trap and end dbus-monitor while the shell itself keeps running.
    Process {
        id: sleepWatch
        running: root.shell !== null && root.lockBeforeSleep && root.sleepMissing.length === 0 && !sleepRetry.running
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=sleep", "--mode=delay", "--who=VGS", "--why=Lock the screen before sleep", "setpriv", "--pdeathsig", "TERM", "--", String(Qt.resolvedUrl("bin/sleep-watch")).replace(/^file:\/\//, "")]
        stdout: SplitParser {
            onRead: line => {
                const event = LockModel.sleepLine(line);
                if (event.kind === "ready") {
                    root.sleepReady = true;
                    root.sleepState = "held";
                    root.publishSleep();
                } else if (event.kind === "unconfirmed") {
                    // The hook still delays and announces each sleep; only
                    // temporary access waits for its later `ready`.
                    console.info("lock: sleep-ready=unconfirmed; temporary access is refused until the hook reads the sleep state");
                    root.sleepState = "unconfirmed";
                    root.publishSleep();
                } else if (event.kind === "sleep") {
                    root.sleepReady = false;
                    root.sleepState = "held";
                    root.publishSleep();
                    root.sleepPending = true;
                    root.lock("sleep");
                    root.confirmSleep();
                } else if (event.kind === "released") {
                    root.released(event.reason);
                } else {
                    console.warn("lock: sleep-watch line unknown: " + line);
                }
            }
        }
        onExited: code => { sleepWatch.recorded = code; }
        property var recorded: null
        // A command that fails to start emits only runningChanged, so the
        // end is read there: no exit recorded is a failed start. Each end
        // reads its own exit and clears it, since a failed start need not
        // report `running` true first. A hook that
        // held and exited 0 ran a sleep and is taken again at once; any
        // other end is a failure, retried a minute later or at once by
        // retrySleep. The status records the failure, so the log line is
        // info: a session without logind fails once a minute.
        onRunningChanged: {
            root.sleepReady = false;
            // With the hook gone, logind's delay no longer waits for a
            // lock, so a release must not run on into a suspend.
            if (!running && root.shell !== null && root.lockBeforeSleep && root.delegateActive) root.endTemporary("sleep-hook");
            if (running) {
                root.sleepState = "starting";
                root.publishSleep();
                return;
            }
            const code = recorded;
            recorded = null;
            root.sleepPending = false;
            if (root.shell === null || !root.lockBeforeSleep || root.sleepMissing.length > 0) {
                root.sleepState = "off";
                root.publishSleep();
                return;
            }
            const cycled = root.sleepState === "held" && code === 0;
            root.sleepState = cycled ? "starting" : "failed";
            root.sleepDetail = code === null ? "not-started" : code;
            if (!cycled) console.info("lock: sleep-watch ended; exit=" + root.sleepDetail + ", retried in 60 s");
            root.publishSleep();
            sleepRetry.interval = cycled ? 2000 : 60000;
            sleepRetry.restart();
        }
    }

    Timer {
        id: sleepRetry
        interval: 2000
    }

    // ----------------------------------------------------------------- PAM

    FileView {
        path: String(Qt.resolvedUrl("pam/vgs-lock")).replace(/^file:\/\//, "")
        onLoaded: {
            root.faillock = LockModel.faillockPolicy(text());
            if (root.faillock === null) console.error("lock: pam=vgs-lock has no consistent pam_faillock policy");
        }
        onLoadFailed: error => console.error("lock: pam=vgs-lock unreadable error=" + error)
    }

    // Quickshell clears PAM's message before it reports the result, so an
    // error message is kept as it arrives.
    PamContext {
        id: pam
        config: "vgs-lock"
        configDirectory: String(Qt.resolvedUrl("pam")).replace(/^file:\/\//, "")
        onResponseRequiredChanged: root.respond()
        onPamMessage: {
            if (pam.messageIsError && pam.message !== "") root.pamError = pam.message;
            root.respond();
        }
        onCompleted: result => {
            if (result === PamResult.Failed) root.fail();
            else root.settleCheck(result === PamResult.Success ? "success" : "fault");
        }
    }

    Component {
        id: lockView
        LockView {
            service: root
        }
    }
}
