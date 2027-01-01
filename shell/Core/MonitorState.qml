import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "MonitorLogic.js" as Monitors
import "PluginLogic.js" as Logic

// Owns the outputs reading behind the `monitors` capability: the outputs
// `hyprctl -j monitors all` lists, read while `active`. MonitorLogic.js
// judges the reply. The user's own Hyprland config sets
// every output. Hyprland posts `monitoradded`, `monitorremoved`,
// `monitoraddedv2` and `monitorremovedv2` when an output comes or goes and
// `configreloaded` after each reload, and the outputs are read again on
// each; a monitor event marks them unread until that read answers
// (`layerHeld`). A failed read is logged, returns `outputs` to null and is
// read again a second later (`outputsRetry`).
// `support`, what each panel takes, comes
// from `hyprctl systeminfo`: Hyprland v0.56.2 prints it nowhere else, in
// no JSON form, and only for the outputs that are on and mirror nothing.
// That call runs lspci on Hyprland's main loop and holds the compositor
// while it does (22-36 ms per call in the nested sandbox, host cachy,
// 2026-10-06), so it is read only while a hold from
// `wantSupport` stands, and then only when the outputs list a panel it
// lacks or `monitoraddedv2` puts a panel on a connector; a trial that names
// a colour mode with no panel read asks for one read. Each v2 event drops
// the panel of its connector, and no reload reads it again. The plugin
// that owns `hyprland.monitors`
// may run a guarded trial: the guard is detached from Quickshell, and the
// token file is the only state it shares with the shell.
Scope {
    id: root

    // Whether anything needs the outputs: a plugin or the Hyprland layer
    // holds `monitors`.
    property bool active: false
    // parseOutputs's outputs, null until read while active and after a
    // failed read.
    property var outputs: null
    // Whether a monitor event's outputs read is still to answer. `outputs`
    // keeps the list it would replace, since plugins and trial() read it.
    // HyprctlReader answers only the last read asked for, which started
    // after the event, so a successful answer clears the mark.
    property bool outputsPending: false
    // The keyed error of the last failed outputs read, logged once while
    // the same error repeats, since outputsRetry reads again each second.
    property string outputsFailure: ""
    // Whether a configuration reload must wait, for the Hyprland layer's
    // writes and reloads and HyprlandState's bind edit reload: while the
    // outputs are unread, from a monitor event until its read answers, and
    // while they list FALLBACK (Monitors.fallbackLit), since a reload then
    // aborts Hyprland 0.57. The layer can render again between the event
    // and the answer. FALLBACK's own removal posts `monitorremoved`, so its
    // read lifts the hold: Hyprland v0.57.0 src/state/FallbackState.cpp
    // line 137 calls CMonitor::onDisconnect, whose scope guard posts it
    // (src/output/Monitor.cpp lines 386-390).
    // REVISIT(VGS-2136): remove the hold once the oldest Hyprland VGS
    // supports carries hyprwm/Hyprland#16927.
    readonly property bool layerHeld: {
        if (outputsPending || temporaryHeld) return true;
        const answer = Monitors.fallbackLit(outputs);
        return !answer.ok || answer.lit;
    }
    // parseSupport's support, null until read while active and after a
    // failed read.
    property var support: null
    property bool supportFailed: false
    // The `wantSupport` holds that stand.
    property int supportHolds: 0
    readonly property bool supportWanted: active && supportHolds > 0
    property string ownerId: ""
    property var trialState: ({ phase: "idle", token: "", deadline: 0, failure: "" })
    property string restoreLua: ""
    property var restoreRules: ({})
    // Whether a trial's detached guard may still be restoring, read from
    // the trial directory, since a guard outlives the shell that started it
    // (MonitorLogic.guardRecheck): `unread` until a listing answers,
    // `pending` from a trial's arming and while a guard's token or claim
    // stands, `rereading` while the outputs read that follows the guard
    // runs, `settled` once it answered. layoutRules is null and trial()
    // refuses until `settled`.
    property string guard: "unread"
    // The name of the token this shell's last trial armed its guard with,
    // "" once that guard is done or Keep claimed it; whether this shell's
    // deadline timer has fired for it; and the listings since that, or since
    // activation.
    property string ownToken: ""
    property bool ownDue: false
    property int guardChecks: 0
    // The rule set the trial's Keep saves.
    property var keptRules: ({})
    property string trialLua: ""
    property string tokenPath: ""
    readonly property string trialDir: Paths.stateDir + "/display-trials"
    readonly property string guardPath: Quickshell.shellDir + "/../bin/vgshell-display-guard"
    readonly property string hyprlandSignature: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    // One reservation blocks trials, persistent layout copies and both
    // reload writers, including startup recovery and the final fresh read.
    property bool layerWriting: false
    property bool bindReloading: false
    property string recovery: "unread"
    property string disconnectedOutput: ""
    property var lease: null
    property int leaseSerial: 0
    readonly property string leaseDir: Paths.stateDir + "/display-leases"
    readonly property bool temporaryHeld: (recovery !== "settled" && recovery !== "absent") || lease !== null
    readonly property bool canArm: lease?.phase === "reserving" && !layerWriting && !bindReloading
    onCanArmChanged: if (canArm) readOutputs()

    onActiveChanged: {
        if (active) {
            guardChecks = 0;
            startRecovery();
            readOutputs();
            listGuards();
            return;
        }
        outputs = null;
        outputsPending = false;
        outputsFailure = "";
        outputsRetry.stop();
        support = null;
        supportFailed = false;
        guard = "unread";
        guardCheck.stop();
        if (lease !== null) releaseLease(lease.id);
    }

    onSupportWantedChanged: readMissingSupport()
    onOutputsChanged: readMissingSupport()

    // The capability. A `wantSupport` hold is released by the function it
    // returns or with the instance.
    function provider(ctx) {
        return Object.freeze({
            get outputs() { return root.outputs === null ? null : Logic.frozenJson(root.outputs); },
            get outputsFailed() { return root.outputsFailure !== ""; },
            get support() { return root.support === null ? null : Logic.frozenJson(root.support); },
            get supportFailed() { return root.supportFailed; },
            get trialState() { return Logic.frozenJson(root.trialState); },
            get temporaryMode() { return root.lease !== null; },
            get canFill() {
                return root.recovery === "settled" && root.outputs !== null
                    && root.outputs.some(output => Monitors.fillPlan(root.outputs, output.name) !== null);
            },
            primaryOutputs: rules => Logic.frozenJson(Monitors.primaryOutputs(root.outputs || [], rules)),
            layoutRules: saved => root.layoutRules(saved),
            overridden: rules => root.overridden(rules),
            trial: (rules, saved) => root.trial(ctx.id, rules, saved),
            keep: (token, done) => root.keep(ctx.id, token, done),
            revert: token => root.revert(ctx.id, token),
            wantSupport: () => root.holdSupport(ctx)
        });
    }

    function holdSupport(ctx) {
        let held = true;
        const release = () => {
            if (!held) return;
            held = false;
            root.supportHolds -= 1;
        };
        supportHolds += 1;
        ctx.onDispose(release);
        return release;
    }

    function record() {
        return { active: root.active };
    }

    function readOutputs() {
        reader.read(Monitors.OUTPUTS_REQUEST, lease?.id || "");
    }

    function fill(ctx, output, done) {
        if (typeof output !== "string") return null;
        return reserveLease(ctx, "fill", output, done);
    }

    function extend(ctx, done) {
        return reserveLease(ctx, "extend", "", done);
    }

    function reserveLease(ctx, kind, output, done) {
        if (!ctx.active || typeof done !== "function" || lease !== null
                || recovery !== "settled" || trialState.phase !== "idle" || guard !== "settled" || layerHeld) return null;
        const id = [Quickshell.processId, Date.now(), ++leaseSerial].join("-");
        if (kind === "extend") output = "VGS-EXTEND-" + id;
        // The hold precedes the read. A writer already in flight must
        // finish before that read can authorize a plan.
        lease = { id: id, kind: kind, phase: "reserving", output: output, done: done, ctx: ctx, added: [] };
        const release = () => root.releaseLease(id);
        lease.dispose = ctx.onDispose(release);
        return release;
    }

    function setLeasePhase(phase) {
        lease = Object.assign({}, lease, { phase: phase });
    }

    function armLease() {
        const plan = outputsPending ? null : lease.kind === "extend"
            ? Monitors.extendPlan(outputs, lease.output) : Monitors.fillPlan(outputs, lease.output);
        if (plan === null) return finishLease();
        setLeasePhase("arming");
        // execDetached returns void. The guard's matching status and lock
        // are the acknowledgement, never the launch call itself.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/Quickshell/
        Quickshell.execDetached({ command: [guardPath, "--lease", leaseDir, hyprlandSignature,
            String(Quickshell.processId), lease.id, JSON.stringify(plan)], environment: { VGSHELL_RUNNER_PID: null } });
        // Let the guard acquire its lock. A check with a free lock fences
        // an absent or late launch, so a failed spawn cannot strand a picker.
        leaseCheck.interval = 2000;
        leaseCheck.restart();
    }

    function releaseLease(id) {
        if (lease?.id !== id || lease.phase === "releasing" || lease.phase === "rereading") return;
        if (lease.phase === "reserving") return finishLease();
        setLeasePhase("releasing");
        requestRelease();
        checkLease();
    }

    // Core ends the lease on its own reading. An Extend consumer hears it
    // now, with CAUSE from MonitorLogic.leaseEndCause or "", and hears
    // nothing more: its sender must stop while the guard still restores the
    // displays, which `temporaryMode` covers until finishLease. A Fill
    // consumer waits for finishLease, since its picker answer may leave
    // only after the mode is back.
    function revokeLease(cause) {
        const ended = lease;
        if (ended.kind === "extend" && ended.done !== null && ended.ctx.active) {
            lease = Object.assign({}, ended, { done: null });
            ended.done("revoked", cause);
        }
        // The consumer may have released it, and a reserving one is gone.
        releaseLease(ended.id);
    }

    function requestRelease() {
        Quickshell.execDetached({ command: [guardPath, "--lease-release", leaseDir, hyprlandSignature, lease.id],
            environment: { VGSHELL_RUNNER_PID: null } });
    }

    function finishLease() {
        const ended = lease;
        lease = null;
        leaseCheck.stop();
        ended.dispose();
        if (ended.done !== null && ended.ctx.active) ended.done("released");
        if (recovery === "checking") checkLease();
    }

    function startRecovery() {
        recovery = "checking";
        recoveryDeadline.restart();
        checkLease();
    }

    function checkLease() {
        if (probe.running || (lease === null && recovery !== "checking")) return;
        if (lease !== null && !["arming", "active", "releasing"].includes(lease.phase)) return;
        // A reconnected display can arrive while another trial or reload
        // is finishing. Hold new work and let that writer finish first.
        if (lease === null && (layerWriting || bindReloading || trialState.phase !== "idle" || guard === "pending")) {
            leaseCheck.interval = 1000;
            leaseCheck.restart();
            return;
        }
        leaseCheck.stop();
        probe.request = lease?.id || "";
        probe.command = lease === null ? [guardPath, "--lease-recover", leaseDir, hyprlandSignature]
            : [guardPath, "--lease-check", leaseDir, hyprlandSignature, lease.id];
        probe.running = true;
    }

    function guardReply(id, text) {
        let result;
        try { result = JSON.parse(text); } catch (error) { result = null; }
        const absent = result?.state === "absent" && typeof result.output === "string" && result.output !== "";
        if (id === "") {
            if (recovery !== "checking") return;
            if (result?.state === "idle" || absent) {
                disconnectedOutput = absent ? result.output : "";
                recovery = "rereading";
                readOutputs();
                return;
            }
        } else if (lease?.id === id && result?.id === id) {
            if (result.state === "refused" || result.state === "released" || absent) {
                if (absent) {
                    disconnectedOutput = result.output;
                    recovery = "rereading";
                }
                setLeasePhase("rereading");
                readOutputs();
                return;
            }
            if (result.state === "active" && lease.phase !== "releasing") {
                if (lease.phase === "arming") {
                    if (lease.kind === "extend") {
                        if (result.output !== lease.output) return revokeLease("");
                        setLeasePhase("confirming");
                        readOutputs();
                        return;
                    }
                    setLeasePhase("active");
                    readOutputs();
                    lease.done("active");
                }
                return;
            }
        }
        // A busy guard or failed read never releases the hold. Retry while
        // waiting for a terminal status, including after a lost release.
        if (lease?.phase === "releasing") requestRelease();
        leaseCheck.interval = 1000;
        leaseCheck.restart();
    }

    Timer { id: leaseCheck; onTriggered: root.checkLease() }
    // The guard's READBACK_SECONDS bounds its compositor queries. A
    // missing executable, blocked read or previous guard that never exits
    // must finish admission with a refusal. The old greeter copy stands.
    Timer {
        id: recoveryDeadline
        interval: 20000
        onTriggered: {
            if (root.recovery === "settled") return;
            root.recovery = "failed";
            leaseCheck.stop();
            if (probe.running) probe.signal(9);
            console.error("monitors: display-lease recovery=unconfirmed, refusing trials and greeter layout copy");
        }
    }
    // A status change wakes the checker. The guard's lock distinguishes
    // a live writer from a stale file left by one that died during apply.
    WatchedFile {
        id: leaseStatus
        path: root.leaseDir + "/" + root.hyprlandSignature + ".status.json"
        onChanged: read()
        onLoaded: content => {
            if (root.lease === null) return;
            let status;
            try { status = JSON.parse(content); } catch (error) { status = null; }
            if (status?.id === root.lease.id && status.state !== "arming") root.checkLease();
        }
    }
    Process {
        id: probe
        property string request: ""
        property int completion: -1
        stdout: StdioCollector { id: probeOutput }
        onExited: code => completion = code
        onRunningChanged: {
            if (running) return;
            const answer = completion === 0 ? probeOutput.text : "";
            completion = -1;
            root.guardReply(request, answer);
        }
    }

    function readSupport() {
        supportReader.read(Monitors.SUPPORT_REQUEST, null);
    }

    function readMissingSupport() {
        if (supportWanted && outputs !== null && Monitors.supportMissing(outputs, support).length > 0) readSupport();
    }

    function mustOwn(id) {
        return id === ownerId ? "" : "refused: monitors-owner=" + ownerId + " caller=" + id;
    }

    // The layout the login screen copies, SAVED over what Hyprland applied,
    // or null while the outputs are unread or a trial holds or its guard may
    // still hold them, so no trial reaches the copy.
    function layoutRules(saved) {
        if (outputs === null || trialState.phase !== "idle" || guard !== "settled" || temporaryHeld) return null;
        return Logic.frozenJson(Monitors.layoutRules(outputs, saved));
    }

    // List the trial directory, once more after a listing in flight, since
    // that one may predate the change asked about.
    function listGuards() {
        guardCheck.stop();
        if (guardLister.running) {
            guardLister.again = true;
            return;
        }
        guardLister.completion = null;
        guardLister.running = true;
    }

    function guardsListed() {
        if (!active) return;
        if (guardLister.again) {
            guardLister.again = false;
            listGuards();
            return;
        }
        if (guardLister.completion !== 0) {
            // Unlisted is not settled: the next activation or trial lists again.
            guard = "unread";
            console.error("monitors: trial-guards=unlisted " + (guardLister.completion === null ? "start=failed" : "exit=" + guardLister.completion) + " dir=" + trialDir);
            return;
        }
        const next = Monitors.guardRecheck(guardNames.text.split("\n").filter(name => name !== ""),
            { now: Math.floor(Date.now() / 1000), own: ownToken, due: ownDue, checks: guardChecks });
        guardChecks += 1;
        if (next !== null) {
            guard = "pending";
            guardCheck.interval = next * 1000;
            guardCheck.restart();
            return;
        }
        // The read after the guard is the layout, whatever it shows.
        ownToken = "";
        guard = "rereading";
        readOutputs();
    }

    function overridden(rules) {
        if (outputs === null) return {};
        const out = {};
        for (const id of Object.keys(rules || {})) {
            const output = outputs.find(o => o.identifier === id || o.name === id);
            if (output !== undefined) out[id] = Monitors.overridden(rules[id], output, outputs);
        }
        return out;
    }

    // Apply RULES for 15 s over the owner's SAVED rules; Keep hands back the
    // set to save.
    function trial(id, rules, saved) {
        const ownership = mustOwn(id);
        if (ownership !== "") return ownership;
        if (recovery === "failed") return "refused: monitors-lease=recovery-unconfirmed";
        if (temporaryHeld) return "refused: monitors-lease=active";
        if (outputs === null) return "refused: monitors=unread";
        if (trialState.phase !== "idle") return "refused: monitors-trial=active";
        // A restore is captured only from outputs no guard may still change.
        if (guard !== "settled") {
            if (guard === "unread") listGuards();
            else if (guard === "rereading") readOutputs();
            return "refused: monitors-trial=settling";
        }
        if (Monitors.supportNeeded(rules) && Monitors.supportMissing(outputs, support).length > 0) readSupport();
        const trial = Monitors.trialPlan(saved, rules, outputs, support);
        if (!trial.ok) return trial.error;
        const now = Math.floor(Date.now() / 1000);
        // From here a guard may restore, so the copy waits until it is done,
        // a Keep claims the token, or no guard starts. The previous trial's
        // deadline timer must not mark this one due.
        guard = "pending";
        deadline.stop();
        tokenPath = trialDir + "/" + now + "-" + Math.floor(Math.random() * 1000000) + ".token";
        trialLua = trial.lua;
        restoreLua = trial.restore;
        restoreRules = trial.restoreRules;
        keptRules = Logic.clone(trial.kept);
        trialState = { phase: "arming", token: tokenPath, deadline: now + Monitors.TRIAL_SECONDS, failure: "" };
        tokenInit.command = ["bash", "-c", "[[ -x \"$2\" ]] && mkdir -p -- \"${1%/*}\" && : >\"$1\"", "vgs-display-token", tokenPath, guardPath];
        tokenInit.running = true;
        return "ok";
    }

    function keep(id, token, done) {
        const ownership = mustOwn(id);
        if (ownership !== "") return ownership;
        if (token !== trialState.token || trialState.phase !== "holding") return "refused: monitors-token=unknown";
        keeper.done = typeof done === "function" ? done : null;
        keeper.rules = Logic.clone(keptRules);
        keeper.command = ["bash", "-c", "mv -- \"$1\" \"$1.keep\" && rm -f -- \"$1.keep\"", "vgs-display-keep", token];
        keeper.running = true;
        trialState = { phase: "keeping", token: token, deadline: 0, failure: "" };
        return "pending";
    }

    function revert(id, token) {
        const ownership = mustOwn(id);
        if (ownership !== "") return ownership;
        if (token !== trialState.token || trialState.phase === "idle") return "refused: monitors-token=unknown";
        const lua = restoreLua;
        // The deadline timer keeps running: it marks this shell's own token
        // due, which a refused eval leaves to the guard.
        trialState = { phase: "reverting", token: token, deadline: 0, failure: "" };
        // A refused eval runs no callback, and the trial must still end,
        // since the Hyprland layer holds its writes while one runs. Its
        // token stays unclaimed, so the detached guard restores at the
        // deadline; only a queued restore claims it.
        const queued = Compositor.monitorEval(lua, answer => endRevert(answer));
        if (queued !== "ok") {
            endRevert(queued);
            return queued;
        }
        reverter.command = ["bash", "-c", "mv -- \"$1\" \"$1.revert\" && rm -f -- \"$1.revert\"", "vgs-display-revert", token];
        reverter.running = true;
        return "ok";
    }

    // A refused eval leaves the token to the guard. A queued one's claim
    // runs beside the eval, and the directory is listed once it ended: its
    // rename either took the token, or found the guard's claim.
    function endRevert(answer) {
        trialState = { phase: "idle", token: "", deadline: 0, failure: answer === "ok" ? "" : answer };
        keptRules = {};
        readOutputs();
        if (!reverter.running) listGuards();
    }

    Connections {
        target: root.active ? Hyprland : null
        function onRawEvent(event) {
            // Hyprland posts each v2 event beside its first form, so the
            // pair drops a panel once.
            switch (event.name) {
            case "configreloaded":
                if (root.lease !== null) root.revokeLease("");
                root.readOutputs();
                return;
            case "monitoraddedv2":
                root.support = Monitors.supportWithout(root.support, event.data);
                if (root.supportWanted) root.readSupport();
                break;
            case "monitorremovedv2":
                root.support = Monitors.supportWithout(root.support, event.data);
                break;
            case "monitoradded":
            case "monitorremoved":
                break;
            default:
                return;
            }
            // Marked before the read starts, so the hold stands until it
            // answers.
            if (root.lease !== null) {
                if (Monitors.expectedAddition(root.lease, event)) root.lease.added.push(event.name);
                else root.revokeLease(Monitors.leaseEndCause(root.lease, event));
            }
            root.outputsPending = true;
            if (root.recovery === "failed" || root.recovery === "absent") root.startRecovery();
            root.readOutputs();
        }
    }

    HyprctlReader {
        id: reader
        label: "outputs"
        onReadDone: (request, text, failure) => {
            if (!root.active) return;
            const read = failure === "" ? Monitors.parseOutputs(text) : { ok: false, error: failure };
            if (!read.ok) {
                if (root.lease?.phase === "reserving") root.finishLease();
                else if (root.lease?.kind === "extend") root.revokeLease("");
                root.outputs = null;
                if (read.error !== root.outputsFailure) console.error("monitors: " + read.error);
                root.outputsFailure = read.error;
                outputsRetry.restart();
            } else {
                outputsRetry.stop();
                root.outputsFailure = "";
                if (JSON.stringify(read.outputs) !== JSON.stringify(root.outputs)) root.outputs = read.outputs;
                // Cleared only once the outputs are stored: layerHeld
                // evaluates again on each set, and cleared first it would
                // read the outputs from before the event, dropping the hold
                // for a step when the answer lists FALLBACK.
                root.outputsPending = false;
                // HyprctlReader answers only the last read asked for, which
                // started after the guard.
                if (root.guard === "rereading") root.guard = "settled";
                if (root.recovery === "rereading") {
                    // The guard checked the survivors and kept the journal.
                    // If the connector returned during the read, recover it
                    // before allowing a reload or a persistent copy.
                    const returned = root.disconnectedOutput !== ""
                        && root.outputs.some(output => output.name === root.disconnectedOutput);
                    root.recovery = returned ? "checking" : root.disconnectedOutput === "" ? "settled" : "absent";
                    recoveryDeadline.stop();
                    if (returned) root.startRecovery();
                }
                if (root.lease?.id === request) {
                    if (root.lease.phase === "rereading") root.finishLease();
                    else if (root.canArm) root.armLease();
                    else if (root.lease.kind === "extend" && ["confirming", "active"].includes(root.lease.phase)) {
                        if (!Monitors.extended(root.outputs, root.lease.output)) root.revokeLease("");
                        else if (root.lease.phase === "confirming") {
                            root.setLeasePhase("active");
                            root.lease.done("active", root.lease.output);
                        }
                    }
                }
            }
        }
    }

    // A failed outputs read holds the layer (`layerHeld`) until outputs are
    // read, and no monitor event may follow, so it is read again. One
    // second bounds a persistent failure to one hyprctl process a second
    // and lifts the hold at most a second after Hyprland answers again.
    Timer {
        id: outputsRetry
        interval: 1000
        onTriggered: root.readOutputs()
    }

    HyprctlReader {
        id: supportReader
        label: "support"
        onReadDone: (request, text, failure) => {
            if (!root.active) return;
            const read = failure === "" ? Monitors.parseSupport(text) : { ok: false, error: failure };
            root.supportFailed = !read.ok;
            if (!read.ok) {
                root.support = null;
                console.error("monitors: " + read.error);
            } else if (JSON.stringify(read.support) !== JSON.stringify(root.support)) {
                root.support = read.support;
            }
        }
    }

    Process {
        id: tokenInit
        property var completion: null
        onExited: code => completion = code
        onRunningChanged: {
            if (running) return;
            if (root.trialState.phase !== "arming") return;
            if (completion !== 0) {
                root.guard = "settled";
                root.trialState = { phase: "idle", token: "", deadline: 0, failure: "guard=failed" };
                return;
            }
            const guardCommand = [root.guardPath, String(root.trialState.deadline), root.trialState.token, root.hyprlandSignature, root.restoreLua, JSON.stringify(root.restoreRules)];
            if (!guardPath.length) {
                root.guard = "settled";
                root.trialState = { phase: "idle", token: "", deadline: 0, failure: "guard=missing" };
                return;
            }
            Quickshell.execDetached({ command: guardCommand, environment: { VGSHELL_RUNNER_PID: null } });
            root.ownToken = root.trialState.token.slice(root.trialDir.length + 1);
            root.ownDue = false;
            root.trialState = { phase: "holding", token: root.trialState.token, deadline: root.trialState.deadline, failure: "" };
            deadline.interval = Math.max(1, root.trialState.deadline - Math.floor(Date.now() / 1000)) * 1000;
            deadline.restart();
            // The answer can come after Keep or Revert ended this trial;
            // its failure then belongs to no trial.
            const token = root.trialState.token;
            Compositor.monitorEval(root.trialLua, answer => {
                if (answer !== "ok" && root.trialState.phase === "holding" && root.trialState.token === token)
                    root.trialState = { phase: "holding", token: token, deadline: root.trialState.deadline, failure: answer };
                else if (answer !== "ok") console.warn("monitors: trial eval " + answer + " after its trial ended");
                root.readOutputs();
            });
        }
    }

    Timer {
        id: deadline
        // The guard's sleep for this shell's own token ends now, on the same
        // clock, so listings count from here.
        onTriggered: {
            root.ownDue = true;
            root.guardChecks = 0;
            if (root.trialState.phase === "holding") {
                root.trialState = { phase: "idle", token: "", deadline: 0, failure: "deadline" };
                root.keptRules = {};
                root.readOutputs();
                // The detached guard owns the actual restore.
                root.listGuards();
            } else if (root.guard === "pending" && root.trialState.phase === "idle") {
                root.listGuards();
            }
        }
    }

    Process {
        id: keeper
        property var done: null
        property var rules: ({})
        property var completion: null
        onExited: code => completion = code
        onRunningChanged: {
            if (running) return;
            const callback = done;
            const saved = rules;
            done = null;
            rules = {};
            // Kept, no guard restores. Claimed, the guard took the token
            // before Keep and restores.
            if (completion === 0) {
                root.ownToken = "";
                root.guard = "settled";
            }
            if (root.trialState.phase === "keeping") root.trialState = { phase: "idle", token: "", deadline: 0, failure: completion === 0 ? "" : "claimed" };
            root.keptRules = {};
            if (completion !== 0) root.listGuards();
            if (callback !== null) callback(completion === 0 ? { ok: true, rules: saved } : { ok: false, error: "refused: monitors-token=claimed" });
        }
    }
    Process {
        id: reverter
        onRunningChanged: if (!running && root.guard === "pending" && root.trialState.phase === "idle") root.listGuards()
    }

    // The trial directory's entries, one per line; a missing directory has
    // none. Its stdout is complete once running turns false
    // (StdioCollector.waitForEnd, as the keeper's and copier's runs read it).
    Process {
        id: guardLister
        property var completion: null
        property bool again: false
        command: ["bash", "-c", "[[ -e $1 ]] || exit 0; cd -- \"$1\" && shopt -s nullglob dotglob && printf '%s\\n' *", "vgs-display-guards", root.trialDir]
        stdout: StdioCollector { id: guardNames; waitForEnd: true }
        onExited: code => completion = code
        onRunningChanged: if (!running) root.guardsListed()
    }

    // One second past a pending guard's deadline, then each second while it
    // may still be at work, until MonitorLogic.GUARD_GRACE_SECONDS past it.
    Timer {
        id: guardCheck
        onTriggered: root.listGuards()
    }
}
