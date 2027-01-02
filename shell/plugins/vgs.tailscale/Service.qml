import QtQuick
import Quickshell
import Quickshell.Io
import "TailscaleLogic.js" as Logic

// The Tailscale service: the one owner of every `tailscale` process and of the
// poll (TailscaleLogic.js decides; this runs the effects). The widget, the
// flyout and the pane read what it publishes and start no process. They
// ask it through the plugin's own IPC, which `vgshell ipc call vgs.tailscale
// invoke <name> <arg>` reaches too:
//   lease {"id","open"}   a view opens or closes; an open view makes the
//                         poll fast; answers `ok` or a refusal
//   action {"kind","id"}  connect, disconnect, exit-node, switch, add-account, sign-in,
//                         cancel-login, logout or admin-console; answers
//                         `ok`, `busy` or a refusal
//   refresh               read Tailscale now; answers `ok`
//   suggest               read the suggested exit node now; answers `ok`,
//                         `busy` while one read runs, or a refusal
//   open                  summon the flyout
//
// The poll runs `tailscale status --json` every `pollSeconds` while no
// view is open, and every 3 s while one is or Tailscale is starting, one
// run at a time. While Tailscale runs with its network interface and `ss`
// is there (TailscaleLogic.inboundGate), the same poll then reads the
// socket table, `ss -Htan state established state listening`, before it
// ends, and publishes `inbound`, the peers connected to this machine; a
// poll that reads no table publishes the gate's state at once. A refresh
// also reads the accounts, `tailscale switch
// --list --json`, and a read that gave no list runs again once the access
// it ran under changes: the operator step or whether tailscaled answers
// (rereadAccounts). `tailscale exit-node suggest` runs when the exit node
// chooser asks and when the state turns running, one at a time. Each of
// those reads is killed 10 s after its start, a poll's at whichever of
// its two runs is running, and a refresh never moves that deadline. It
// publishes `connection` and `setup`, the lines the Settings page draws,
// `tailscale`, the connection, account and this device the views draw,
// and `devices`, `exitNodes` and `inbound`, each within its byte budget
// (TailscaleLogic.statusWrites); `devices` lists the starred devices, the
// `starred` setting, first.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    property bool registered: false
    property var leases: ({})
    readonly property int leaseCount: Object.keys(leases).length
    readonly property bool missing: commandMissing()
    // Below the manifest's floor only Add account and Sign in stop
    // (TailscaleLogic.FLOOR_KINDS); the reads and every other change run.
    readonly property bool outdated: shell !== null && shell.requirements.outdated.indexOf("tailscale") !== -1
    readonly property int scans: shell === null ? 0 : shell.requirements.revision
    readonly property int pollInterval: Logic.pollInterval(leaseCount > 0, snapshot.state, shell === null ? 30 : shell.settings.pollSeconds)
    // The `state` getter reads SystemSteps.steps, which SystemSteps replaces
    // only when a reading changes, and Capabilities.managerStep re-probes
    // after every core/system run (Allow, Enable), so this binding moves
    // once a step's state does.
    readonly property var steps: shell === null ? ({}) : shell.system.state
    // The access the next accounts read would run under.
    readonly property string accountsAccess: Logic.accountsAccess(stepState("tailscale-operator"), missing ? "" : snapshot.state)
    onAccountsAccessChanged: {
        // A read the access changed under ran under no one access, so its
        // fault belongs to none, as a read's started before any reading.
        if (accountsReader.running) accountsReader.access = "";
        rereadAccounts();
    }

    property var poll: Logic.pollIdle()
    // The polls started and the polls the watchdog killed, for the log
    // line of a kill and the smoke row's count of the stand-in's calls.
    property int pollsStarted: 0
    property int pollsKilled: 0
    property var snapshot: Logic.emptySnapshot("checking")
    // The peers connected to this machine as the last poll read them,
    // whole: statusWrites bounds the published copy, and each row keeps
    // its since time here.
    property var inbound: Logic.inboundIdle()
    property var accounts: []
    // Why the last accounts read gave no list, "" for one that did, and
    // `unread` before the first read ends.
    property string accountsFault: "unread"
    // The DNS name of the exit node the last suggestion read named, "" for
    // none, and why that read named none, "" for a read that did.
    property string suggestedName: ""
    property string suggestFault: ""
    // The suggestion reads started, for the smoke row's count of the
    // stand-in's calls.
    property int suggestsStarted: 0
    // The command that runs now, "" for none.
    property string action: ""
    // `idle`, `waiting` for the address, `opening` the page, or `opened`.
    property string login: "idle"
    // The lines the sign-in run printed that hold no address, which name
    // a failed run's cause.
    property string loginSaid: ""
    // The line the last failed command left, "" for none.
    property string problem: ""
    property bool setupPending: true
    property int setupRequest: 0
    property string pendingProfile: ""
    property int statusReads: 0
    property int accountReads: 0
    property int freshStatusAfter: 0
    property int freshAccountsAfter: 0
    readonly property bool checkingSetup: action !== "" || setupPending || statusReads < freshStatusAfter || accountReads < freshAccountsAfter

    readonly property var connection: Logic.connection(missing, snapshot)
    property var releaseConnectOffer: null
    // Jarvis uses withdrawal to time its next check of the main. Keep the
    // offer while Tailscale reports Off, including during a change or refresh.
    readonly property var connectOfferReason: {
        if (shell === null) return null;
        switch (connection.state) {
        case "stopped": return "";
        case "running": return "Tailscale is connected.";
        case "unavailable": return "Tailscale status is unavailable.";
        default: return connection.text;
        }
    }
    onConnectOfferReasonChanged: {
        if (releaseConnectOffer !== null) {
            releaseConnectOffer();
            releaseConnectOffer = null;
        }
        const reason = connectOfferReason;
        if (reason === null) return;
        const accept = reason === "" ? () => {
            const reply = root.act('{"kind":"connect"}');
            return { ok: reply === "ok", reason: Logic.replyText(reply) };
        } : null;
        releaseConnectOffer = shell.handoff.offer("connect", accept, reason);
    }

    readonly property var setup: checkingSetup && !missing ? null : Logic.setup({ missing: missing, state: snapshot.state,
        service: stepState("service-tailscaled"), operator: stepState("tailscale-operator") })
    readonly property var published: Logic.published(missing, snapshot, setup,
        { accounts: accounts, accountsRead: accountsFault === "", accountsPending: accountsReader.running || accountsReader.again,
            outdated: outdated, action: action, login: login, problem: problem,
            suggestion: Logic.suggestion(suggestedName, snapshot),
            backendPresent: stepState("service-tailscaled") !== "absent" })
    // A star reorders the last read's devices at once, with no new read.
    readonly property var connectFilter: Logic.connectFilter(Logic.devices(snapshot.peerRows, Logic.starredList(shell === null ? [] : shell.settings.starred)),
        shell === null ? "" : shell.settings.hideConnectTags)

    // Read from the source, since a change handler can run before the
    // bindings that read it.
    function commandMissing() { return shell === null || shell.requirements.missing.indexOf("tailscale") !== -1; }
    function socketsMissing() { return shell === null || shell.requirements.missing.indexOf("ss") !== -1; }

    function stepState(name) {
        const found = steps[name];
        return found === undefined ? "" : found.state;
    }

    function failureMessage(kind) {
        const action = kind === "access-denied" && Logic.stepOffered(stepState("tailscale-operator")) ? "allow"
            : kind === "service-off" && Logic.stepOffered(stepState("service-tailscaled")) ? "enable" : "";
        return Logic.failureText(kind, shell.manifest?.status.setup.actions[action]?.label);
    }

    function publish() {
        if (shell === null) return;
        const writes = Logic.statusWrites(connection, setup, published, connectFilter.devices, snapshot.exitNodes, inbound)
            .concat([["hideConnectTagsProblem", connectFilter.problem === "" ? null : connectFilter.problem],
                ["accountAdd", { tone: "info", text: "Add account", action: !outdated && stepState("tailscale-account-add") === "needed" }]]);
        for (const write of writes) {
            const reply = shell.status.set(write[0], write[1]);
            if (!shell.status.isOk(reply)) console.warn("tailscale: status " + write[0] + " " + reply);
        }
    }
    onPublishedChanged: publish()
    onSetupChanged: publish()
    onInboundChanged: publish()
    onConnectFilterChanged: publish()

    onShellChanged: {
        if (shell === null) return;
        if (!registered) {
            registered = true;
            shell.ipc.handle("lease", arg => root.lease(arg));
            shell.ipc.handle("second", arg => root.secondRequest(JSON.parse(arg)));
            shell.ipc.handle("action", arg => root.act(arg));
            shell.ipc.handle("refresh", () => root.refresh());
            shell.ipc.handle("suggest", () => root.suggest());
            shell.ipc.handle("open", arg => shell.surfaces.summon("panel", arg || "{}"));
            refresh();
        }
        publish();
    }
    // A scan ends each requirement install, so the command may be new.
    onScansChanged: refresh()
    onMissingChanged: {
        if (!missing) return;
        snapshot = Logic.emptySnapshot("checking");
        inbound = Logic.inboundIdle();
    }

    function refresh() {
        if (!registered) return "ok";
        const serial = ++setupRequest;
        setupPending = true;
        const readable = !commandMissing();
        freshStatusAfter = statusReads + (readable ? reader.running ? 2 : 1 : 0);
        if (!readable) freshAccountsAfter = accountReads;
        const reply = shell.system.refresh(() => {
            if (serial === root.setupRequest) root.setupPending = false;
        });
        if (reply !== "ok") {
            console.warn("tailscale: setup " + reply);
            problem = "VGS could not check Tailscale access. Reopen Tailscale to check again.";
        }
        if (!readable) return "ok";
        runPoll("refresh");
        requestAccounts();
        return "ok";
    }

    function lease(arg) {
        const request = JSON.parse(arg);
        if (typeof request.id !== "string" || request.id === "" || typeof request.open !== "boolean") return "refused: lease=value";
        const next = Object.assign({}, leases);
        if (request.open) next[request.id] = true;
        else delete next[request.id];
        leases = next;
        refresh();
        return "ok";
    }

    function runPoll(event) {
        const step = Logic.pollStep(poll, event);
        poll = step.state;
        for (const effect of step.effects) {
            switch (effect) {
            case "start":
                pollsStarted++;
                reader.completion = null;
                reader.running = true;
                break;
            case "arm":
                watchdog.restart();
                break;
            case "disarm":
                watchdog.stop();
                break;
            case "kill":
                pollsKilled++;
                console.warn("tailscale: poll killed after " + Logic.WATCHDOG_MS + " ms kills=" + pollsKilled);
                // One poll runs the status read, then the socket read:
                // the deadline ends whichever runs now.
                if (reader.running) reader.signal(9);
                else if (sockets.running) sockets.signal(9);
                break;
            default:
                throw new Error("tailscale: poll effect " + JSON.stringify(effect) + " is not one of start, arm, disarm, kill");
            }
        }
    }

    // Only an open view reads the second network. Its transient user unit
    // owns the connection and login deadline across shell restarts.
    // The timer and terminal can outlive the plugin snapshot. All callers
    // use the same bundled installation as bin/vgshell-tui.
    readonly property string secondHelper: Quickshell.shellDir + "/plugins/vgs.tailscale/bin/second-network"
    property bool secondBrowser: false
    property string secondNotice: ""
    property var secondQueued: null
    onLeaseCountChanged: {
        if (leaseCount > 0) secondRead();
        else {
            secondNotice = "";
            secondQueued = null;
            if (secondProcess.running && secondProcess.kind === "read") secondProcess.running = false;
            if (shell !== null) shell.status.set("second", null);
        }
    }

    function secondRead() {
        if (Logic.secondPoll(leaseCount, secondProcess.running || secondBrowser))
            secondRequest({ kind: "read" });
    }

    function secondRequest(request) {
        const kind = request.kind;
        if (leaseCount === 0 || ["read", "connect", "cancel", "remove", "launch"].indexOf(kind) === -1)
            return "refused";
        if (secondProcess.running && secondProcess.kind === "read" && secondQueued === null) {
            secondQueued = request;
            return "ok";
        }
        if (secondProcess.running || secondBrowser || (kind === "connect" && (browser.running || signIn.running)))
            return "busy";
        if (kind === "launch" && !shell.status.values.second?.rows.some(row => row.key === request.id && row.connects))
            return "refused";
        if (kind === "connect" || kind === "launch") {
            const tools = kind === "connect" ? ["pasta", "tailscaled", "python3", "systemctl", "systemd-run", "sh", "xdg-open"] : ["ssh"];
            const absent = tools.filter(tool => shell.requirements.missing.indexOf(tool) !== -1);
            if (absent.length > 0) return shell.requirements.offer(absent);
        }
        if (kind !== "read" && kind !== "cancel") secondNotice = "";
        secondProcess.kind = kind;
        secondProcess.peer = kind === "launch" ? request.id : "";
        secondProcess.command = [secondHelper, kind];
        secondProcess.stdinEnabled = kind === "launch";
        secondProcess.completion = null;
        secondProcess.running = true;
        secondDeadline.restart();
        return "ok";
    }

    function finishSecond(result, kind) {
        if (kind === "launch") {
            if (!/^vgs-second-[0-9a-f]{32}\.invalid$/.test(result.handle)
                    || shell.tui.ssh("Second network", result.handle, end => root.secondTerminalEnded(end)) !== "ok")
                secondTerminalEnded({ reason: "failed" });
            return;
        }
        if (kind === "connect" && result.url) {
            secondBrowser = true;
            browser.completion = null;
            browser.environment = ({ VGSHELL_RUNNER_PID: null, VGS_TAILSCALE_AUTH_URL: result.url });
            browserDeadline.restart();
            browser.running = true;
        }
        if (kind === "cancel" && secondNotice === "browser") result.state = "browser";
        if (kind !== "read" || result.state === "running" || result.state === "waiting") secondNotice = result.state;
        if (leaseCount === 0) return;
        const display = Logic.secondView(result, shell.settings.hideConnectTags);
        if (result.state === "off" && ["removed", "unconfirmed", "blocked", "browser"].indexOf(secondNotice) !== -1)
            display.state = secondNotice;
        if (result.state === "saved" && secondNotice === "browser") display.state = "browser";
        if (!shell.status.isOk(shell.status.set("second", display))) shell.status.set("second", null);
    }

    function secondTerminalEnded(end) {
        if (end.reason !== null && leaseCount > 0) {
            const view = shell.status.values.second;
            if (view && view.state === "running")
                shell.status.set("second", Object.assign({}, view, { terminalFailed: true }));
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.leaseCount > 0
        onTriggered: root.secondRead()
    }
    Timer {
        id: secondDeadline
        interval: 30000
        onTriggered: secondProcess.signal(9)
    }
    Process {
        id: secondProcess
        property string kind: ""
        property string peer: ""
        property var completion: null
        stdout: StdioCollector { id: secondOutput; waitForEnd: true }
        onStarted: {
            if (kind !== "launch") return;
            write(peer + "\n");
            peer = "";
            stdinEnabled = false;
        }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            secondDeadline.stop();
            peer = "";
            let result = { state: "failed" };
            if (root.codeOf(completion) === 0) {
                try { result = JSON.parse(secondOutput.text); } catch (error) {}
            }
            if (root.leaseCount > 0 || kind !== "read") root.finishSecond(result, kind);
            if (root.secondQueued !== null) {
                const next = root.secondQueued;
                root.secondQueued = null;
                root.secondRequest(next);
            }
        }
    }

    Timer {
        interval: root.pollInterval
        repeat: true
        running: root.registered && !root.missing
        onTriggered: root.runPoll("tick")
    }

    Timer {
        id: watchdog
        interval: Logic.WATCHDOG_MS
        repeat: false
        onTriggered: root.runPoll("deadline")
    }

    // The exit code of a run that ended on its own, -1 for one a signal
    // ended or that never started, which leaves `completion` null.
    function codeOf(completion) {
        return completion === null || completion.status !== 0 ? -1 : completion.code;
    }

    Process {
        id: reader
        property var completion: null
        command: ["tailscale", "status", "--json"]
        stdout: StdioCollector { id: statusText; waitForEnd: true }
        stderr: StdioCollector { id: statusErrors; waitForEnd: true }
        onExited: (code, status) => { reader.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            const next = Logic.snapshot(code, statusText.text, statusErrors.text);
            // One line a change into the state, not one a poll.
            if (next.state === "unavailable" && root.snapshot.state !== "unavailable")
                console.info("tailscale: status=unavailable code=" + code + " " + statusErrors.text.trim());
            const was = root.snapshot.state;
            root.snapshot = next;
            root.statusReads++;
            if (next.state !== "running") root.suggestedName = "";
            else if (was !== "running") root.suggest();
            const gate = Logic.inboundGate(next.state, next.tun, root.socketsMissing());
            if (gate === "read") {
                sockets.completion = null;
                sockets.running = true;
                return;
            }
            root.inbound = Logic.inboundHeld(gate, root.inbound);
            root.runPoll("exit");
        }
    }

    // The poll's second run: the socket table, read only after a status
    // read that names the peers it maps (TailscaleLogic.inbound). As for
    // `reader`, Process emits `exited` before `runningChanged`, and a run
    // that failed to start emits only `runningChanged`, so its completion
    // stays null (https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/).
    Process {
        id: sockets
        property var completion: null
        command: Logic.SS_ARGV
        stdout: StdioCollector { id: socketsText; waitForEnd: true }
        stderr: StdioCollector { id: socketsErrors; waitForEnd: true }
        onExited: (code, status) => { sockets.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            const next = Logic.inbound(code, socketsText.text, root.snapshot.inboundIndex, root.inbound, Date.now());
            // One line a change into the state, not one a poll.
            if (next.state === "unread" && root.inbound.state !== "unread")
                console.info("tailscale: inbound=unread code=" + code + " " + socketsErrors.text.trim());
            root.inbound = next;
            root.runPoll("exit");
        }
    }

    // Asks for an accounts reading taken after now; checkingSetup holds
    // until it ends.
    function requestAccounts() {
        freshAccountsAfter = accountReads + (accountsReader.running ? 2 : 1);
        readAccounts();
    }

    // The one decision to read again: a read that gave no list ran under an
    // access that is no longer the current one. A read that gave a list is
    // not repeated, and a read that failed under the current access is not
    // either, so no fault loops. It runs when the access changes and at the
    // end of each read, so a read that failed before the first step probe
    // or status poll landed runs again once both have.
    function rereadAccounts() {
        if (accountsReader.running || accountsAccess === "" || accountsFault === "" || accountsAccess === accountsReader.access) return;
        requestAccounts();
    }

    function readAccounts(profile) {
        if (profile !== undefined) accountsReader.nextProfile = profile;
        if (accountsReader.running) {
            accountsReader.again = true;
            return;
        }
        accountsReader.completion = null;
        accountsReader.access = accountsAccess;
        accountsReader.verifying = accountsReader.nextProfile;
        accountsReader.nextProfile = "";
        accountsDeadline.restart();
        accountsReader.running = true;
    }

    Timer {
        id: accountsDeadline
        interval: Logic.WATCHDOG_MS
        repeat: false
        onTriggered: accountsReader.signal(9)
    }

    Process {
        id: accountsReader
        property var completion: null
        property bool again: false
        property string nextProfile: ""
        property string verifying: ""
        // The access this read ran under (accountsAccess), "" for none:
        // started before any reading, or the access changed while it ran.
        property string access: ""
        // The access of the last fault logged, "" once a read gives a list.
        property string loggedAccess: ""
        command: ["tailscale", "switch", "--list", "--json"]
        stdout: StdioCollector { id: accountsText; waitForEnd: true }
        stderr: StdioCollector { id: accountsErrors; waitForEnd: true }
        onExited: (code, status) => { accountsReader.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            accountsDeadline.stop();
            const code = root.codeOf(completion);
            const read = Logic.accounts(code, accountsText.text);
            // One line a fault kind under an access: a re-read runs only
            // for a new access, and its fault keeps the earlier kind.
            if (read.fault === "") loggedAccess = "";
            else if (read.fault !== root.accountsFault || access !== loggedAccess) {
                loggedAccess = access;
                console.info("tailscale: accounts=" + read.fault + " access=" + access + " code=" + code + " " + accountsErrors.text.trim());
            }
            root.accountsFault = read.fault;
            root.accounts = read.rows;
            root.accountReads++;
            if (verifying !== "") {
                const selected = read.fault === "" && read.rows.some(row => row.id === verifying && row.current);
                root.pendingProfile = "";
                if (!selected) {
                    root.problem = read.fault === "" ? "Tailscale could not select this account. Check the accounts and try again."
                        : "VGS could not confirm which account is active. Reopen Tailscale to check again.";
                    root.finishAction();
                } else if (root.action === "sign-in") {
                    // up authenticates the selected profile and refuses a
                    // preference reset: tailscale v1.104.1 cli/up.go.
                    root.startLogin(["tailscale", "up", "--timeout", "0"]);
                } else root.finishAction();
                verifying = "";
            }
            if (again) {
                again = false;
                root.readAccounts();
            }
            // Last: readAccounts replaces `verifying`, so a read started
            // before the profile check above would drop that check.
            root.rereadAccounts();
        }
    }

    // One suggestion read at a time, only while Tailscale runs: the CLI
    // suggests from the nodes the running tailnet offers.
    function suggest() {
        if (!registered || commandMissing()) return "refused: suggest state=missing";
        if (snapshot.state !== "running") return "refused: suggest state=" + snapshot.state;
        if (suggester.running) return "busy";
        suggestsStarted++;
        suggester.completion = null;
        suggester.running = true;
        suggestDeadline.restart();
        return "ok";
    }

    Timer {
        id: suggestDeadline
        interval: Logic.WATCHDOG_MS
        repeat: false
        onTriggered: suggester.signal(9)
    }

    Process {
        id: suggester
        property var completion: null
        command: ["tailscale", "exit-node", "suggest"]
        stdout: StdioCollector { id: suggestText; waitForEnd: true }
        stderr: StdioCollector { id: suggestErrors; waitForEnd: true }
        onExited: (code, status) => { suggester.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            suggestDeadline.stop();
            const code = root.codeOf(completion);
            const read = Logic.suggested(code, suggestText.text);
            if (read.fault !== "" && read.fault !== root.suggestFault)
                console.info("tailscale: suggest=" + read.fault + " code=" + code + " " + suggestErrors.text.trim());
            root.suggestFault = read.fault;
            // A read that ends after Tailscale stopped running names nothing.
            root.suggestedName = root.snapshot.state === "running" ? read.name : "";
        }
    }

    // One command that changes Tailscale at a time. Opening the admin
    // console changes nothing and runs beside them.
    function act(arg) {
        const request = JSON.parse(arg);
        if (request.kind === "cancel-login") {
            if (login !== "idle") root.endLogin();
            return "ok";
        }
        if (request.kind === "admin-console") return openAdminConsole();
        if (action !== "") return "busy";
        if (commandMissing()) return "refused: action=" + request.kind + " state=missing";
        const plan = Logic.command(request, { state: snapshot.state, targets: snapshot.targets, accounts: accounts, outdated: outdated });
        if (plan.update === true) shell.requirements.offer(["tailscale"]);
        if (plan.refusal !== undefined) return plan.refusal;
        if (request.kind !== "add-account" && !published.writable) return "refused: action=" + request.kind + " access=unchecked";
        action = request.kind;
        setupPending = true;
        problem = "";
        if (request.kind === "add-account") {
            const reply = shell.status.act(plan.system, undefined, undefined, end => {
                if (end.code !== 0) root.problem = "The account was not added; review the result in the setup window.";
                root.finishAction();
            });
            if (reply !== "ok") {
                problem = reply === "busy" ? Logic.replyText(reply) : "VGS could not open the account setup window. Choose Add account to try again.";
                finishAction();
            }
            return reply;
        }
        pendingProfile = request.kind === "switch" || request.kind === "sign-in" ? request.id : "";
        actor.completion = null;
        actor.command = plan.argv;
        actionDeadline.restart();
        actor.running = true;
        return "ok";
    }

    function finishAction() {
        refresh();
        action = "";
    }

    Timer {
        id: actionDeadline
        interval: Logic.ACTION_MS
        repeat: false
        onTriggered: actor.signal(9)
    }

    Process {
        id: actor
        property var completion: null
        stderr: StdioCollector { id: actionErrors; waitForEnd: true }
        onExited: (code, status) => { actor.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            actionDeadline.stop();
            const code = root.codeOf(completion);
            // A stopped profile can be selected even when switch exits
            // nonzero. Verify the stable selected ID before up or success.
            if (root.pendingProfile !== "") {
                // A view refresh can overlap switch. Only its completion
                // requests a new read that can verify the selected profile.
                root.readAccounts(root.pendingProfile);
                return;
            }
            if (code !== 0) {
                const kind = code === -1 ? "timeout" : Logic.failureKind(actionErrors.text);
                console.warn("tailscale: " + root.action + " failed kind=" + kind + " " + actionErrors.text.trim());
                root.problem = root.failureMessage(kind);
            }
            root.finishAction();
        }
    }

    function openAdminConsole() {
        if (shell.requirements.missing.indexOf("xdg-open") !== -1) {
            shell.requirements.offer(["xdg-open"]);
            return "refused: admin-console=missing-tool";
        }
        const reply = shell.run.detached(Logic.command({ kind: "admin-console" }, { state: snapshot.state, targets: {}, accounts: [] }).argv);
        if (reply !== "ok") console.warn("tailscale: admin console " + reply);
        return reply;
    }

    // `tailscale up` reconnects an authenticated profile directly, or
    // prints an address and waits for the user to finish in the browser.
    function startLogin(argv) {
        if (signIn.running || browser.running || (secondProcess.running && secondProcess.kind === "connect")) return "busy";
        const missing = ["sh", "xdg-open"].filter(command => shell.requirements.missing.indexOf(command) !== -1);
        if (missing.length > 0) {
            shell.requirements.offer(missing);
            problem = "To open the sign-in page, install xdg-utils.";
            finishAction();
            return "refused: login=missing-tool";
        }
        login = "waiting";
        problem = "";
        loginSaid = "";
        signIn.completion = null;
        signIn.ended = false;
        signIn.command = argv;
        loginDeadline.restart();
        signIn.running = true;
        return "ok";
    }

    // Ends the sign-in run as the service's own stop, which is no failure.
    function endLogin() {
        if (signIn.ended) return;
        signIn.ended = true;
        loginDeadline.stop();
        browserDeadline.stop();
        loginCleanup.restart();
        browser.environment = ({});
        browser.running = false;
        signIn.running = false;
        finishLogin();
    }

    function finishLogin() {
        if (login === "idle" || signIn.running || browser.running) return;
        loginDeadline.stop();
        browserDeadline.stop();
        loginCleanup.stop();
        login = "idle";
        finishAction();
    }

    function loginLine(text) {
        if (signIn.ended || action !== "sign-in") return;
        const url = Logic.loginUrl(text);
        if (url === "") {
            if (loginSaid.length < Logic.LOGIN_SAID_MAX) loginSaid += text + "\n";
            return;
        }
        if (login !== "waiting") return;
        login = "opening";
        browser.completion = null;
        browser.environment = ({ VGSHELL_RUNNER_PID: null, VGS_TAILSCALE_AUTH_URL: url });
        browserDeadline.restart();
        browser.running = true;
    }

    Timer {
        id: browserDeadline
        objectName: "tailscale-browser-deadline"
        interval: Logic.WATCHDOG_MS
        repeat: false
        onTriggered: {
            if (signIn.ended) return;
            root.problem = "Your browser took too long to open. Try signing in again.";
            root.endLogin();
        }
    }

    Timer {
        id: loginCleanup
        // The managed-child cleanup grace is runtime.md's five seconds.
        interval: 5000
        repeat: false
        onTriggered: {
            if (browser.running) browser.signal(9);
            if (signIn.running) signIn.signal(9);
        }
    }

    Process {
        id: browser
        property var completion: null
        // Process FailedToStart logs argv. Keep the address out of that
        // diagnostic and out of descendants' environment. Fixed shell
        // source reads data only; it never evaluates the private address.
        command: ["sh", "-c", "set -- \"$VGS_TAILSCALE_AUTH_URL\"; unset VGS_TAILSCALE_AUTH_URL; exec xdg-open \"$1\""]
        // Drain neither channel into a log or status: browser errors may
        // repeat the authentication address.
        onStarted: browser.environment = ({})
        onExited: (code, status) => { browser.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            browserDeadline.stop();
            browser.environment = ({});
            if (root.secondBrowser) {
                root.secondBrowser = false;
                if (root.codeOf(completion) !== 0) {
                    root.secondNotice = "browser";
                    root.secondRequest({ kind: "cancel" });
                }
                return;
            }
            // v0.3.1 Process emits exited before runningChanged; failed
            // startup emits only runningChanged. Both owners must stop
            // before action release, so no old completion crosses a retry.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
            if (!signIn.ended && root.login === "opening") {
                if (root.codeOf(completion) === 0) root.login = "opened";
                else {
                    root.problem = completion === null ? "VGS could not start the browser tool. Check your default browser and sign in again."
                        : "The browser tool could not open the sign-in page. Check your default browser and sign in again.";
                    root.endLogin();
                }
            }
            root.finishLogin();
        }
    }

    Timer {
        id: loginDeadline
        interval: Logic.LOGIN_MS
        repeat: false
        onTriggered: {
            if (signIn.ended) return;
            root.problem = Logic.failureText("timeout");
            root.endLogin();
        }
    }

    Process {
        id: signIn
        property var completion: null
        // Whether the service ended this run itself.
        property bool ended: false
        stdout: SplitParser { onRead: text => root.loginLine(text) }
        stderr: SplitParser { onRead: text => root.loginLine(text) }
        onExited: (code, status) => { signIn.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const code = root.codeOf(completion);
            if (!ended && code !== 0) {
                const kind = code === -1 ? "timeout" : Logic.failureKind(root.loginSaid);
                console.warn("tailscale: login failed kind=" + kind + " " + root.loginSaid.trim());
                root.problem = root.failureMessage(kind);
                root.endLogin();
            }
            root.finishLogin();
        }
    }
}
