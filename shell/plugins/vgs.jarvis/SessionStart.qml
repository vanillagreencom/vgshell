import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "SetupGate.js" as Gate

// The user's Jarvis session as the Jarvis package's session command owns it
// (backend/session-control.js). At shell start, or when the user enables
// Jarvis, this instance reads the session; once SetupGate.role reads the
// package's role, its build makes the one automatic call: on Jarvis main,
// while Start with the computer is on, the package starts the session for a
// boot it has not handled, and answers the session as it is for any
// other; with Go on with the last conversation, a record the package saved before
// a machine restart is resumed instead. A satellite, or a computer whose
// role is unknown, starts no session by itself, offers no Start and makes
// no retry. The Start and Try again actions ask for a start, Stop asks for a
// plain stop, a changed home replaces a session that lives on Jarvis
// main, and each opening of the Jarvis page reads the session again. Account, Model and Effort are Jarvis Voice's:
// a change of them reaches no session, and turning Jarvis off leaves the
// session running. A read starts nothing. Each answer is the Jarvis
// session row reading of its model and start time; on a satellite the
// Jarvis main row stands in its place.
Item {
    id: root
    property var shell: null
    // The home the last call read, as JSON; "" before the build's.
    property string judged: ""
    property var roleReading: null
    onRoleReadingChanged: {
        settleRole();
        publish();
    }
    // The build waits for the role: the service starts a session by itself
    // only once SetupGate.role reads Jarvis main, and never while it is
    // unknown. True from the first read until the role is known.
    property bool buildPending: false
    // The selected home's role must arrive before a change can stop the
    // session in sessionHome and replace it.
    property bool changePending: false
    // The home setting whose session the row shows. It follows the selected
    // home only once a call for that home is applied: a selection that
    // failed its check leaves the session, and so this, where it was.
    property string sessionHome: ""
    // The block of that failed selection, "" for none. A read of the
    // session that stays keeps it on the row.
    property string unapplied: ""
    // The helper's last answer, null before the first or during its retry.
    property var result: null
    // Status rechecks home placement, but cannot reconstruct Start's
    // account check or refusal. A stopped read keeps that failed attempt.
    property var startFailure: null
    // The running call's verb and the home setting it is for.
    property var current: null
    // Only a start this owner issued may follow an asynchronous launch.
    property var following: null
    // Jarvis package scripts/lib/session.py: CALL_SECONDS = 55 bounds its
    // launch worker. Following never extends that worker's launch window.
    readonly property int launchWaitMs: 55000
    // The calls that wait for the running one, oldest first.
    property var waiting: []
    property string output: ""
    property string errors: ""
    property int exitCode: 0
    readonly property string program: String(Qt.resolvedUrl("backend/session-control.js")).replace(/^file:\/\//, "")
    readonly property bool wanted: shell !== null && shell.settings.startAtBoot
    onWantedChanged: {
        if (!wanted) startFailure = null;
        publish();
    }
    readonly property bool pageViewed: shell !== null && shell.status.viewed
    onPageViewedChanged: if (pageViewed && judged !== "") call("status", sessionHome, [sessionHome])
    // The row's Repair restores the home's package: its end reads the
    // session again, so the row follows what the repair left.
    readonly property var repairEndedAt: shell === null || shell.tui.state["repair-home"] === undefined ? null : shell.tui.state["repair-home"].endedAt
    onRepairEndedAtChanged: if (repairEndedAt !== null && judged !== "") call("status", sessionHome, [sessionHome])
    onShellChanged: {
        if (shell === null) return;
        // A new `shell` is any changed setting, so only a change of what a
        // call reads makes one. The handler reads `shell`, not a binding of
        // it: Qt defines no order between a binding and this handler.
        const settings = shell.settings;
        const read = JSON.stringify({ home: settings.home });
        if (judged === "") {
            // The TUI steps behind the row's Start, Try again and Stop
            // (tui/start-session.sh, tui/stop-session.sh). Start's text is
            // the app account its screen asked for in a home with no
            // record, "" otherwise.
            shell.ipc.handle("start-session", account => {
                const now = root.shell.settings;
                const role = root.selectedRole();
                if (role !== "main") return "refused: role=" + role;
                root.call("start", now.home, [account, now.home, now.bootSession === "new" ? "new" : "resume"]);
                return "ok";
            });
            shell.ipc.handle("stop-session", () => {
                const role = root.selectedRole();
                if (role !== "main") return "refused: role=" + role;
                if (root.sessionHome === "") return "refused: session=no-home";
                root.call("stop", root.sessionHome, [root.sessionHome]);
                return "ok";
            });
            shell.ipc.handle("session-record", () => root.recordState());
            shell.ipc.handle("session-apps", () => JSON.stringify(root.apps()));
            sessionHome = settings.home;
            call("status", settings.home, [settings.home]);
            buildPending = true;
        } else if (read !== judged) {
            buildPending = false;
            changePending = true;
            following = null;
            startFailure = null;
        }
        judged = read;
        settleRole();
        publish();
    }

    function reachFor(home) {
        return roleReading !== null && roleReading.home === home ? roleReading.reach : null;
    }

    function selectedRole() {
        return shell === null ? "unknown" : Gate.role(reachFor(shell.settings.home));
    }

    function canStart(home) {
        return selectedRole() === "main" && shell.settings.home === home;
    }

    function settleRole() {
        if (shell === null) return;
        const settings = shell.settings;
        const role = Gate.role(reachFor(settings.home));
        if (role !== "main") following = null;
        if (role === "unknown") return;
        const mode = settings.bootSession === "new" ? "new" : "resume";
        if (buildPending) {
            buildPending = false;
            if (role === "main") call("build", settings.home, [settings.home, mode, settings.startAtBoot ? "on" : "off"]);
        } else if (changePending) {
            changePending = false;
            if (role === "main") call("change", settings.home, [sessionHome, settings.home, mode]);
            else call("status", settings.home, [settings.home]);
        }
    }

    // Whether the session's home holds a record that names its app and
    // account, as the package's status last read it (session-control.js):
    // "recorded", "none", or "unknown" before an answer or while the home
    // is blocked. A start that found no record answers its block with
    // `record: "none"`. Start asks for an app only on "none"
    // (tui/start-session.sh).
    function recordState() {
        if (result === null) return "unknown";
        if (result.kind === "blocked") return result.record === "none" ? "none" : "unknown";
        if (result.kind !== "answer") return "unknown";
        return result.names === null ? "none" : "recorded";
    }

    // The signed-in apps Start offers a home with no record: the AI model
    // choices (Accounts.qml `brains`) whose account is an app, which the
    // account list names `cli:` (backend/Accounts.js identity), or null
    // while the account check has not answered or failed, which its Apps
    // and local models list marks with a danger search row
    // (AccountStatus.searchRow).
    function apps() {
        const offers = shell.status.values["brains"];
        const rows = shell.status.values["apps"];
        if (!Array.isArray(offers) || !Array.isArray(rows) || rows.some(row => row.id === "search" && row.state.tone === "danger")) return null;
        return offers.filter(offer => offer.value.indexOf("cli:") === 0).map(offer => ({ value: offer.value, label: offer.label }));
    }

    function warn(message) {
        console.warn("jarvis-session: " + message + " time=" + new Date().toISOString());
    }

    // False when the status judge refuses the row, which then keeps its
    // last value.
    function publish() {
        if (shell === null) return true;
        const wanted = shell.settings.startAtBoot;
        const reach = reachFor(shell.settings.home);
        const role = Gate.role(reach);
        // Start with the computer shows while this computer is Jarvis main
        // (the manifest's shownWhen); its stored value stays.
        const starts = shell.status.set("startsSession", role === "main" ? "present" : "absent");
        const modes = shell.status.set("sessionModes", Gate.sessionModes(wanted, role));
        const value = Gate.sessionStart(wanted, result, role);
        // The extra status lines draw as badges, which do not draw links.
        if (value.lines !== undefined) value.lines = value.lines.map(PageReference.plain);
        const row = shell.status.set("sessionStart", value);
        const main = shell.status.set("jarvisMain", Gate.jarvisMain(reach));
        if ([starts, modes, row, main].every(reply => shell.status.isOk(reply))) return true;
        warn("status=refused starts=" + starts + " modes=" + modes + " row=" + row + " main=" + main);
        return false;
    }

    function call(verb, home, args, retried) {
        const starts = verb === "build" || verb === "change" || verb === "start";
        // After a refused change, Stop still acts on the session the row shows.
        const staleStop = verb === "stop" && (home !== sessionHome || selectedRole() !== "main");
        if ((starts && !canStart(home)) || staleStop) {
            if (!helper.running) takeNext();
            return;
        }
        if (verb !== "status") {
            following = null;
            if (helper.running) current.superseded = true;
        }
        if (helper.running) {
            // A queued call can stand in for a status read of its own home.
            if (verb !== "status" || !waiting.some(item => item.home === home))
                waiting = waiting.concat([{ verb: verb, home: home, args: args, retried: retried }]);
            return;
        }
        // A queued change names the session's home as it is when it runs.
        if (verb === "change") args = [sessionHome].concat(args.slice(1));
        current = { verb: verb, home: home, args: args, retried: retried === true,
            follow: verb === "status" && following !== null && home === following.home ? following : null };
        output = "";
        errors = "";
        helper.command = ["node", program, "--tree", Quickshell.shellDir + "/..", verb].concat(args);
        helper.running = true;
    }

    function answered() {
        // Status can read a failure left in a satellite's saved session.
        // Actions can only have been issued while this computer was main.
        const logFailure = current.verb !== "status" || Gate.role(reachFor(current.home)) === "main";
        let answer;
        try { answer = JSON.parse(output); }
        catch (error) {
            // The helper's keyed line goes to the log; the row says it failed.
            if (logFailure) warn("control=no-answer verb=" + current.verb + " exit=" + exitCode + " cause=" + errors.split("\n")[0].slice(0, 180));
            answer = { kind: "failed" };
        }
        // A block to fix or a failure keeps its keyed cause in the log, as
        // the helper wrote it (session-control.js `jarvis: session-<verb>=`).
        // A choice blocking an enabled boot start needs the same diagnosis.
        const bootBlocked = current.verb === "build" && wanted && answer.kind === "answer" && answer.state === "blocked";
        const block = answer.kind === "blocked" ? answer.block : bootBlocked ? answer.reason : null;
        const failed = answer.kind === "failed" || (answer.kind === "answer" && answer.state === "failed");
        if (logFailure && (failed || (block !== null && ((current.verb === "build" && wanted) || Gate.SESSION_CHOICES.indexOf(block) === -1))))
            warn(current.verb + "=" + (block !== null ? "blocked block=" + block : answer.kind === "failed" ? "failed" : "failed reason=" + answer.reason)
                + (errors === "" ? "" : " cause=" + errors.split("\n")[0].slice(0, 180)));
        const attempt = !canStart(current.home) ? null : answer.startAttempt === true && !current.superseded ? current
            : current.follow !== null && current.follow === following ? following : null;
        if (attempt !== null && !attempt.retried && answer.kind === "answer" && answer.state === "failed"
                && (answer.reason === "launch-failed" || answer.reason === "handover-failed")) {
            // Replaying build would reuse the package's consumed boot claim;
            // replaying change would only read the session it already stopped.
            // Start takes ACCOUNT HOME MODE; build's and change's carry no
            // account, so the retry starts on the record.
            const args = attempt.verb === "start" ? attempt.args.slice(0, 3)
                : [""].concat(attempt.verb === "change" ? attempt.args.slice(1, 3) : attempt.args.slice(0, 2));
            result = null;
            publish();
            call("start", attempt.home, args.concat(["retry"]), true);
            return;
        }
        if (attempt !== null) {
            if (answer.kind === "answer" && (answer.state === "starting" || answer.state === "handing-over")) {
                if (following === null) following = Object.assign({}, attempt, { until: Date.now() + launchWaitMs });
            } else following = null;
        }
        if (current.verb !== "status" || (answer.kind === "answer" && answer.state !== "stopped")) startFailure = null;
        // Status re-probes placement faults.
        if (wanted && (current.verb === "build" || current.verb === "start")
                && (answer.kind === "failed" || (answer.kind === "blocked" && (answer.block === "no-account" || answer.block === "not-app"))
                    || (answer.kind === "answer" && (answer.state === "failed" || answer.state === "blocked"))))
            startFailure = answer;
        if (current.verb === "status" && wanted && startFailure !== null && answer.kind === "answer" && answer.state === "stopped") answer = startFailure;
        let again = false;
        if (answer.kind === "answer" && answer.unapplied !== undefined) unapplied = answer.unapplied;
        else if (answer.kind !== "failed" && current.verb === "status" && unapplied !== "") {
            // A read of the session a refused selection left in place.
            if (answer.kind === "answer" && Gate.sessionLive(answer.state)) answer = Object.assign({}, answer, { unapplied: unapplied });
            else {
                // That session is gone: the row follows the selected home.
                unapplied = "";
                sessionHome = shell.settings.home;
                again = true;
            }
        } else if (answer.kind !== "failed") {
            // An applied call: the session, or none, is the selected home's.
            unapplied = "";
            sessionHome = current.home;
        }
        result = answer;
        publish();
        if (again) call("status", sessionHome, [sessionHome]);
        takeNext();
    }

    function followStart() {
        if (following === null) return;
        if (!canStart(following.home)) {
            following = null;
            return;
        }
        if (Date.now() >= following.until) {
            warn(following.verb + "=failed reason=follow-timeout");
            following = null;
            return;
        }
        if (!helper.running) call("status", following.home, [following.home]);
    }

    // QtQuick Timer owns each interval; Process.running is checked before
    // each read (Quickshell 0.3.1 guide/introduction and Io/Process).
    Timer { interval: 1000; repeat: true; running: root.following !== null; onTriggered: root.followStart() }

    // The oldest call that waits for the one that answered, if any.
    function takeNext() {
        if (waiting.length === 0) return;
        const next = waiting[0];
        waiting = waiting.slice(1);
        Qt.callLater(() => root.call(next.verb, next.home, next.args, next.retried));
    }

    Process {
        id: helper
        // The package's command takes the shell's session environment, which
        // the helper passes on less the shell's own marks: the session is the
        // user's own program.
        stdout: StdioCollector { onStreamFinished: root.output = text }
        stderr: StdioCollector { onStreamFinished: root.errors = text }
        onExited: (code, status) => root.exitCode = code
        onRunningChanged: if (!running) root.answered()
    }
}
