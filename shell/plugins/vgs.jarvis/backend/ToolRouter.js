// One leased router owns serial calls, immutable approval snapshots and grants.
// Session judges confirmation; Policy judges actions; Audit gates each start.
"use strict";
const crypto = require("node:crypto");
const path = require("node:path");
const Tools = require("./Tools.js");
const Policy = require("./Policy.js");
const Redact = require("./Redact.js");
const { providerLabel } = require("../AccountProviders.js");
const RESULT_BYTES = 16 * 1024;
const GRANT_SCOPES = 64;
const SCREEN_RETRY = Object.freeze({ reason: "turn-limit", line: "screen-retry",
    message: "Skydive may have acted, so I stopped the retry." });
// The bare reason reads as a tool that ran out of time.
const UNANSWERED = "The user did not answer the permission card in time, so no permission was given and nothing was started.";

function canonical(value) {
    if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]";
    if (value !== null && typeof value === "object")
        return "{" + Object.keys(value).sort().map(key => JSON.stringify(key) + ":" + canonical(value[key])).join(",") + "}";
    return JSON.stringify(value);
}

function spendKey(turn, tool) {
    return turn.gen + ":" + turn.op + ":" + tool;
}

// The setting the package reads a standing forward grant from (forward.py
// STANDING_SETTING): the plugin's alwaysAllow (D148).
const FORWARD_SETTING = "vgs.jarvis.alwaysAllow";
const SCREEN_TASK_WAY = "Skydive clicks and types until it is done or you stop it.";

// A forward route is its destination and consent mode (Satellite.js): two
// reads naming the same three are the same route. Its standing scope
// follows the destination and grants nothing a held card's own Yes needs.
function sameRoute(a, b) {
    return a !== null && a !== undefined && b !== null && b !== undefined
        && a.home === b.home && a.main === b.main && a.mode === b.mode;
}

// grant is the live-session binding a session grant request names. details
// is what the card leaves for its More: a screen task's whole words.
function sentence(call, scope, grant, screen, browser) {
    const all = screen?.displays === "all";
    const template = screen === undefined ? Tools.TABLE[call.id].sentence
        : Tools.TABLE[call.id].sentence
            .replace("OpenAI sees this screen", (all ? "OpenAI sees all displays" : "OpenAI sees this screen") + " (" + screen.connectors + ")")
            .replace("sees this display and clicks and types on it", (all ? "sees all displays (" : "sees this display (") + screen.connectors
                + ") and clicks and types on " + (all ? "them" : "it"));
    let verb = template.split(" ", 1)[0];
    // A value that stands above one of the card's own lines, as one line.
    const oneLine = value => value.replace(/\r\n|[\r\n\t]/g, " ");
    const filled = field => {
        const value = call.args[field];
        // Without cwd the sandbox runs the command in a new empty folder (Sandbox.js run).
        if (value === undefined) return field === "cwd" && Tools.TABLE[call.id].executor === "sandbox" ? "a new empty folder" : "default";
        if (field === "name" && call.id === "screen.task") return Policy.taskName(value);
        return typeof value === "string" ? value : canonical(value);
    };
    let text = template.replace(/\{(\w+)\}/g, (_, field) => filled(field));
    const args = call.args;
    let details = "";
    const name = file => path.basename(file) || file;
    // The text a write saves, whole and last on its card, or that there is none.
    const written = (label, value, thing) => value.trim() === "" ? "\nThe " + thing + " will have no text." : "\n" + label + "\n" + value;
    switch (call.id) {
    // The executor resolves the window in use and a class when it acts.
    case "windows.close":
        text = args.window === "active" ? "Close the window you are using now?"
            : args.window.startsWith("class:") ? "Close the " + args.window.slice("class:".length) + " window that you used last?"
            : "Close the window with the address " + args.window + "?";
        break;
    case "memory.replace": text = "Replace the note " + args.id + "?\nOnce the new text is saved, the old text is gone."
        + written("New text:", args.text, "note"); break;
    case "fleet.request": text = "Send this to Jarvis in the terminal?\n" + args.text; break;
    // The key judge trims the space around each key, so a chord can hold a
    // line break, which would start a line of its own.
    case "input.key": text = "Press " + oneLine(args.chord) + "?"; break;
    case "input.click": text = "Click with the " + args.button + " mouse button at " + args.x + ", " + args.y + "?"; break;
    case "input.scroll":
        text = "Scroll " + args.direction + " by " + args.steps
            + (args.x === undefined ? " where the pointer is?" : " at " + args.x + ", " + args.y + "?");
        break;
    case "apps.open": text = "Open " + name(args.path) + "?\n" + args.path; break;
    case "files.list": text = "List files in " + name(args.path) + "?\n" + args.path; break;
    case "files.read": text = "Read " + name(args.path) + "?\n" + args.path; break;
    case "files.search": text = "Search " + name(args.path) + "?\n" + args.path + "\nSearch for:\n" + args.query; break;
    case "files.write": text = "Write " + name(args.path) + "?\n" + args.path + "\nA file with this name is replaced."
        + written("Text:", args.text, "file"); break;
    case "files.mkdir": text = "Create the folder " + name(args.path) + "?\n" + args.path; break;
    case "files.move": text = "Move " + name(args.from) + " to " + name(args.to) + "?\n" + args.from + " → " + args.to; break;
    case "files.delete": text = "Delete " + name(args.path) + "?\n" + args.path
        + "\nA folder is deleted with everything in it. You cannot undo this."; break;
    // A command's or a task's card asks the act; the command or the task,
    // whole, and where it runs stand on the lines under it.
    // Tools.refine refuses a command that does not say whether it uses the
    // network, so the sentence on it always holds: with it the command
    // shares this computer's own network, servers included, and without it
    // the command reaches none (Sandbox.js runtime).
    case "shell.argv": text = "Run this command?\n" + filled("argv") + "\nin " + filled("cwd")
        + "\nIt " + (args.network ? "can use the internet and your local network." : "cannot use the internet."); break;
    case "shell.line": text = "Run these commands?\n" + filled("line") + "\nin " + filled("cwd")
        + "\nThey " + (args.network ? "can use the internet and your local network." : "cannot use the internet."); break;
    // The names stand on a line of their own, which no folder's name fills.
    case "task.start": {
        const names = [...(args.agent === undefined ? [] : [providerLabel(args.agent)]), ...(args.account === undefined ? [] : ["the account " + args.account])];
        text = "Start this task?\n" + filled("goal") + "\nin " + filled("cwd") + (names.length === 0 ? "" : "\nwith " + names.join(" and "));
        break;
    }
    // Tools.refine admits only the catalog's actions and browser commands.
    case "windows.fullscreen":
    case "windows.float": verb = args.action; break;
    case "browser": {
        verb = args.command;
        let question = "Click on this website?";
        if (browser.submit || args.command === "submit") {
            verb = "send";
            question = "Send this form?";
        } else if (args.command === "fill") {
            verb = "type";
            question = "Type this text on this website?";
        } else if (browser.name) {
            // The page supplies only the quoted label, never a line of its own.
            const label = browser.name.replace(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}“”"]/gu, " ").trim();
            if (label) question = Policy.grantLine(["Click “", { value: label }, "” on this website?"]);
        }
        text = question + "\n" + browser.id;
        break;
    }
    case "harness.command": verb = "Run"; break;
    case "harness.files": {
        const groups = [["write", args.write], ["move", args.move], ["delete", args.remove]].filter(([, files]) => files.length > 0);
        verb = groups.length === 1 ? groups[0][0] : "Change files";
        const actions = groups.map(([verb, files]) => verb + " " + files.map(name).join(", ")).join("; ");
        const targets = groups.map(([verb, files]) => verb + ": " + files.join(", ")).join("; ");
        text = "Let the AI app " + (actions || "change files") + "?\n" + targets + "\nChanges:\n" + args.diff;
        break;
    }
    // A screen task's card says what OpenAI sees; how Skydive works and the
    // task's own words stand under More, its details.
    case "screen.task": verb = "Start"; details = SCREEN_TASK_WAY + "\n" + args.task; break;
    case "fleet.forward":
        // A session grant names both ends, the tainted turns it does not
        // cover (D148) and what it leaves to main (D134).
        // Its first request stands quoted above those lines, and no mark of its
        // own closes the quotation.
        if (grant !== undefined) text = "Send requests from this conversation to your main computer without asking again?"
            + "\nFrom: " + grant.id + "\nTo: " + grant.main
            + "\nFirst request: “" + oneLine(args.text).replace(/["“”„«»\u201f\u2033\u275d\u275e\u301d-\u301f\uff02]/g, "'") + "”"
            + "\nJarvis still asks after it reads a file, the screen, a web page or an AI agent’s answer."
            + "\nYour yes covers only the sending. Anything that deletes, costs money or makes a commitment to someone"
            + " needs a separate yes to Jarvis on your main computer."
            + "\nThe answers come back here. To end this, say “stop forwarding”, press Stop or close the conversation.";
        break;
    }
    if (scope !== undefined) text += "\nYour yes also lets Jarvis click and type " + (call.id === "browser" ? "on " : "in ")
            + scope.slice(scope.indexOf(":") + 1)
            + " until this conversation ends, without asking again.";
    if (call.id === "browser" && args.command === "fill") text += "\nText:\n" + args.args.text;
    return { verb: verb[0].toUpperCase() + verb.slice(1), details: Policy.visible(details), text: Policy.visible(text) };
}

/**
 * create({session, state, dispatch, context, audit, result}) owns the daemon's
 * action lifetime. state/dispatch belong to SessionRunner. context returns
 * current trusted profile, locked and denied facts, never model metadata.
 * result receives {gen, op, outcome, final, kind:"tool-results", results:[{id,item,image?,line?}]},
 * image {type, item} an executor's picture labelled as its text item;
 * line the executor's name for the fixed line Jarvis says (ChainedEngine CALL_LINES);
 * final is false only for a timeout whose actual completion is still to come.
 * A generation change clears grants. Each new turn starts with clean taint.
 * context's allowed lists the saved Always allow keys and its saved maps a
 * saved forward key to the confirmation that saved it; allow(grant, label,
 * confirmation) saves a new one once the user's Yes with Always allow is
 * audited, a forward's with that Yes's own confirmation.
 */
function create({ session, state, dispatch, context, audit, result, routed = () => {}, release = null, forwarding = () => null, allow = () => {} }) {
    const registry = new Map();
    let pending = null;
    // The last screen task that ended, for words said into its end.
    let finished = null;
    let grants = new Set();
    let generation = null;
    let forwardGrant = null;
    let turnOp = null;
    let taint = { kind: "clean" };
    let originLabels = new Set(["home"]);
    let conversationLabels = new Set(["home"]);
    // The rows marked once and any uncertain screen task, each as "gen:op:tool".
    const spent = new Set();
    let closed = false;
    let turnAdmission = null;
    let answerContext = null;

    function sync(s) {
        // A forward or screen task still reading status has proposed no action.
        // Let a replacement turn run local revocation while the old read settles.
        if (pending !== null && pending.id === undefined
                && (Tools.TABLE[pending.call.id].forward === true || pending.executor.preflight !== undefined)
                && (s.gen !== pending.turn.gen || s.turn.kind !== "thinking" || s.turn.op !== pending.turn.op))
            pending = null;
        if (generation !== s.gen || s.conversation.kind === "ended") {
            grants = new Set();
            forwardGrant = null;
            generation = s.gen;
            conversationLabels = new Set(["home"]);
        }
        if (s.turn.kind === "thinking" && turnOp !== s.turn.op) {
            turnOp = s.turn.op;
            spent.clear();
            taint = { kind: "clean" };
            originLabels = new Set(["home"]);
        }
    }

    function observeLabels(labels) {
        for (const label of labels) {
            taint = Policy.observe(taint, label);
            originLabels.add(label);
            conversationLabels.add(label);
        }
    }

    // The audit names the local matcher as an action's proposer (Tools.match).
    function proposer(value) { return value.proposer === undefined ? {} : { proposer: value.proposer }; }

    // A capture's facts (target box, size, hash) enter the audit; its image never does.
    function record(value, decision, outcome, refusal) {
        const capture = value.answer?.capture;
        const screenTask = value.answer?.screenTask;
        const failure = outcome === "failed" && Tools.TABLE[value.call.id]?.executor === "vision" ? value.answer?.content : undefined;
        return audit.record({ kind: "action", gen: value.turn.gen, op: value.turn.op,
            tool: value.call.id, args: value.call.args, effect: value.decision?.effect ?? null,
            decision, confirmed: value.confirmed ?? "none", outcome, ...proposer(value),
            ...(refusal === undefined ? {} : { refusal }),
            ...(value.standing === undefined ? {} : { standing: [value.standing] }),
            ...(failure === undefined ? {} : { failure }),
            ...(screenTask === undefined ? {} : { screenTask }),
            ...(capture === undefined ? {} : { capture }) });
    }

    // One result item shape for every answer a brain receives for a call. A
    // home skill or labelled memory result passes whole: the user wrote it
    // for the brain to read. Only a refined home source gets that treatment.
    function answer(content, labels) {
        const bytes = Buffer.from(content);
        const bounded = labels.includes("home") || bytes.length <= RESULT_BYTES ? content
            : new TextDecoder().decode(bytes.subarray(0, RESULT_BYTES - 32), { stream: true }) + "\n[result clipped]";
        return Policy.item(bounded, labels.length === 0 ? ["desktop"] : labels);
    }

    // final is false only while Session still holds a timed-out action, whose
    // actual completion delivers again under the same call id.
    function deliver(value, outcome, content, labels = [], final = true, image = undefined, line = undefined, fixed = false) {
        const s = state();
        // A desktop label says nothing about who wrote the result. A launch
        // can return a page title, and new executors default to foreign.
        const home = value.refined?.source === "home" && labels.length === 1 && labels[0] === "home";
        const request = outcome !== "cancelled" && (value.call.id === "fleet.request" || value.call.id === "fleet.forward");
        const local = labels.length === 0 && (fixed || request);
        if (image !== undefined || !(home || local)) answerContext?.foreign(value.turn);
        if (s.gen === value.turn.gen && s.turn.kind === "thinking" && s.turn.op === value.turn.op)
            observeLabels(labels);
        const item = answer(content, labels);
        result({ gen: value.turn.gen, op: value.turn.op, outcome, final, kind: "tool-results",
            effect: value.refined?.effect,
            results: [{ id: value.request, item, ...(image === undefined ? {}
                : { image: Object.freeze({ type: image.type, item: Policy.item(image.bytes, item.labels) }) }),
                ...(line === undefined ? {} : { line }) }] });
    }

    /**
     * Content the live thinking turn's request carries, by its source labels.
     * History can hold an earlier turn's web, file, screen or agent content.
     */
    function observe(turn, labels) {
        const s = state();
        if (s.gen !== turn.gen || s.turn.kind !== "thinking" || s.turn.op !== turn.op) return;
        observeLabels(labels);
    }

    /**
     * Answer a brain call an interruption left without a result: "not-started"
     * never reached route; "running" started and reports its outcome later.
     */
    function interrupted(request, progress) {
        if (progress !== "not-started" && progress !== "running") throw new Error("jarvis: router=interrupted");
        return { id: request.id, item: answer(JSON.stringify({ kind: "interrupted", outcome: progress }), []) };
    }

    function refuse(value, { reason, safetyLevel, message, line }, final = true) {
        const written = record(value, "refuse", "cancelled", reason);
        const refusal = written.kind === "refuse" ? { kind: "refuse", reason: written.reason }
            : { kind: "refuse", reason, ...(safetyLevel === undefined ? {} : { safetyLevel }), ...(message === undefined ? {} : { message }) };
        // Input refusals can carry a reason from the target observation.
        const fixed = (value.refined === undefined || value.refined.input === null)
            && (message === undefined || message === UNANSWERED || message === SCREEN_RETRY.message);
        deliver(value, "cancelled", JSON.stringify(refusal), [], final, undefined, written.kind === "refuse" ? undefined : line, fixed);
        return refusal;
    }

    function decide(value, input, correction) {
        // A read for a different destination or consent mode cannot carry
        // this proposal through either the start or pre-delivery rejudge.
        if (value.forwardRoute && !sameRoute(value.forwardRoute, value.executor.forwardRoute?.()))
            return { kind: "refuse", reason: "policy-changed" };
        const facts = context();
        const decision = Policy.decide(value.call, { profile: facts.profile, locked: facts.locked,
            // A getter, so the snapshot is built only when Policy reads it.
            get denied() { return facts.denied; }, taint, grants: [...grants], allowed: facts.allowed, input,
            spoken: value.spoken,
            forwardMode: value.forwardRoute?.mode, forwardScope: value.forwardRoute?.standing ?? null,
            forwardGranted: forwardGrant !== null && forwardGrant.binding === value.binding,
            ...(correction === undefined ? {} : { correction }) });
        if (value.refined.input === null || decision.kind === "refuse") return decision;
        const inputTarget = Policy.inputApprovalTarget(input.target);
        if (value.refined.input === "browser")
            return { ...decision, inputTarget, browser: { id: input.target.id, submit: input.target.submit, name: input.name } };
        return { ...decision, inputTarget };
    }

    function judge(value, confirmed = false) {
        // A held card may outlive an edit to the package. Its consent can
        // only be used after a new read proves the same mode and destination.
        if (confirmed && value.forwardRoute) {
            return readForwardRoute(value.executor).then(current => sameRoute(current, value.forwardRoute)
                ? decide(value) : { kind: "refuse", reason: "policy-changed" });
        }
        const input = value.executor.observe === undefined ? undefined : value.executor.observe(value.call);
        return input instanceof Promise ? input.then(facts => decide(value, facts), () => ({ kind: "refuse", reason: "input-observation" })) : decide(value, input);
    }

    /**
     * Executor owners register once after confinement and command probes pass.
     * commands lists commands actually present. start(call, done, authorize) receives a
     * frozen {id,args}; done is {outcome:"completed"|"failed"|"unknown",content,line?}
     * or an input executor's pre-delivery {outcome:"refused",reason}.
     * Browser input reports deliveryAcknowledged only with a valid vendor acknowledgement.
     * Input executors supply observe(call) for fresh trusted target/key facts.
     * Desktop input calls synchronous authorize(input) during preparation.
     * Both input executors call it immediately before delivery.
     * optional available() must return literal true at offer, route and start;
     * optional withheld is the sentence a call gets while it does not.
     * The guidance executor's optional topics() lists the help topics it can
     * read now, each one the help row's own rule admits, and its optional
     * fleet() must return literal true at offer for the fleet.request row.
     * The satellite executor reads the package's route through readForwardRoute()
     * and returns its current token through forwardRoute(). A forward receives
     * its own request row in the fifth argument and any accepted consent.
     * The screen executor's preflight(call) reads local readiness before a card.
     * It returns the screen task's scope, an empty object for a show, or a
     * failure function that records the end.
     * Its correct(call, words, done) hands the running client a change.
     */
    function register(id, executor) {
        if (closed || registry.has(id) || !Object.values(Tools.TABLE).some(row => row.executor === id)
                || typeof executor.start !== "function" || !Number.isFinite(executor.timeoutMs) || executor.timeoutMs <= 0
                || typeof executor.cancellable !== "boolean" || !Array.isArray(executor.commands)
                || !executor.commands.every(command => typeof command === "string")
                || (executor.cancellable && typeof executor.cancel !== "function")
                || (executor.observe !== undefined && typeof executor.observe !== "function")
                || (executor.preflight !== undefined && (id !== "screen-task" || typeof executor.preflight !== "function"))
                || (executor.correct !== undefined && (id !== "screen-task" || typeof executor.correct !== "function"))
                || (executor.readForwardRoute !== undefined && (id !== "satellite" || typeof executor.readForwardRoute !== "function"))
                || (executor.forwardRoute !== undefined && (id !== "satellite" || typeof executor.forwardRoute !== "function"))
                || (executor.topics !== undefined && (id !== "guidance" || typeof executor.topics !== "function"))
                || (executor.available !== undefined && typeof executor.available !== "function"))
            throw new Error("jarvis: router=executor");
        registry.set(id, Object.freeze({ ...executor, commands: Object.freeze(executor.commands.slice()) }));
    }

    function available(refined) {
        const executor = registry.get(refined.executor);
        return executor !== undefined && (executor.available === undefined || executor.available() === true) && (refined.command === null || executor.commands.includes(refined.command)
            || (refined.alternatives || []).some(command => executor.commands.includes(command))) ? executor : null;
    }

    // A harness program proposes its own actions; no brain is offered them.
    // Nor the fleet.request row while the home holds no mail tool to hand
    // it with. Other rows depend on their executor's own availability.
    function offer() {
        if (closed) return [];
        const fleet = registry.get("guidance")?.fleet;
        return Object.entries(Tools.TABLE).filter(([id, row]) => row.proposer === undefined && available(row) !== null
                && (id !== "fleet.request" || fleet === undefined || fleet() === true))
            .map(([id, row]) => {
                const parameters = structuredClone(row.schema);
                if (id === "help" && registry.get("guidance").topics !== undefined) {
                    const topics = registry.get("guidance").topics();
                    if (!Array.isArray(topics) || !topics.every(topic => Tools.refine({ id, args: { topic } }).kind === "call"))
                        throw new Error("jarvis: router=help-topics");
                    parameters.properties.topic = { type: "string", enum: topics };
                }
                return { id, description: row.sentence, parameters };
            });
    }

    /**
     * Route a brain's tool call, kind "tool-call", or a harness program's
     * approval request, kind "approval". Each reaches only its own rows.
     * A tool call the engine's local matcher proposed carries proposer
     * "matcher" and passes the same gate. There is deliberately no
     * confirmation API.
     */
    function route(request, turn, origin) {
        const value = { request: request.id, call: { id: request.tool, args: request.arguments }, turn,
            spoken: request.proposer === "matcher" && origin?.spoken === true,
            ...(request.proposer === undefined ? {} : { proposer: request.proposer }) };
        if (!Number.isSafeInteger(turn.gen) || turn.gen < 0 || !Number.isSafeInteger(turn.op) || turn.op < 1)
            throw new Error("jarvis: router=turn");
        if (request.kind !== "tool-call" && request.kind !== "approval") throw new Error("jarvis: router=request-kind");
        if (request.proposer !== undefined && (request.proposer !== "matcher" || request.kind !== "tool-call"))
            throw new Error("jarvis: router=proposer");
        // Wait before taking a target, auditing, or judging permission.
        // Resuming re-enters the same stale-turn check even after cancellation.
        let resumed;
        if (request.proposer !== "matcher" && turnAdmission?.(turn, live => { resumed = routeReady(request, value, live); }))
            return resumed ?? { kind: "waiting" };
        return routeReady(request, value);
    }

    function routeReady(request, value, live = true) {
        const turn = value.turn;
        if (closed) return refuse(value, { reason: "router-closed" });
        // Arriving calls cannot outrun Session's monotonic deadline judge.
        dispatch({ type: "deadline", gen: turn.gen, op: turn.op });
        const s = state();
        if (!live || s.gen !== turn.gen || s.turn.kind !== "thinking" || s.turn.gen !== turn.gen || s.turn.op !== turn.op)
            return refuse(value, { reason: "stale-turn" });
        // pending reserves a proposal queued by a synchronous runner callback.
        if (!session.canPropose(s) || pending !== null) return refuse(value, { reason: "busy" });
        const row = typeof request.tool === "string" && Object.hasOwn(Tools.TABLE, request.tool) ? Tools.TABLE[request.tool] : null;
        if ((request.kind === "approval") !== (row !== null && row.proposer === "harness"))
            return refuse(value, { reason: "unknown-tool" });
        const refined = Tools.refine(value.call);
        if (refined.kind === "refuse") return refuse(value, refined);
        value.call = refined.call;
        value.refined = refined;
        // A location question spends the turn's permission to act even
        // when the user declines. Reads can still check a result.
        if (refined.effect !== "read" && spent.has(spendKey(turn, "screen.show")))
            return refuse(value, { reason: "turn-limit" });
        // Once Skydive may have acted, another tool or a reworded task can
        // repeat the same input.
        if (refined.effect !== "read" && spent.has(spendKey(turn, "screen.task")))
            return refuse(value, SCREEN_RETRY);
        if (row.once !== undefined && spent.has(spendKey(turn, value.call.id))) return refuse(value, { reason: "turn-limit" });
        value.executor = available(refined);
        const withheld = registry.get(refined.executor)?.withheld;
        if (value.executor === null && withheld !== undefined) return refuse(value, { reason: "executor-unavailable", message: withheld });
        if (value.executor === null) return refuse(value, { reason: "executor-unavailable" });
        if (row.forward === true) {
            pending = value;
            return admitForward(value);
        }
        const decision = judge(value);
        if (value.executor.preflight !== undefined && decision.kind === "confirm") {
            pending = value;
            return value.executor.preflight(value.call).then(result => resumed(value, undefined, result));
        }
        if (row.outbound !== undefined) {
            // Release asks before an action occupies Session's serial slot.
            // This is the engine's existing content judge/approval owner,
            // not an executor approval or a second action-policy table.
            pending = value;
            const item = Policy.item(value.call.args[row.outbound], [...conversationLabels]);
            return Promise.resolve(decision).then(async judged => {
                if (judged.kind === "refuse") return judged;
                if (release === null || !await release(item, turn)) return { kind: "refuse", reason: "release-withheld" };
                return judged;
            }).then(judged => resumed(value, judged), () => {
                if (pending === value) pending = null;
                return refuse(value, { reason: "release-failed" });
            });
        }
        if (decision instanceof Promise) {
            pending = value;
            return decision.then(answer => resumed(value, answer));
        }
        return propose(value, decision);
    }

    async function readForwardRoute(executor) {
        try { return await executor.readForwardRoute?.() ?? null; }
        catch { return null; }
    }

    async function admitForward(value) {
        value.forwardRoute = await readForwardRoute(value.executor);
        return resumed(value);
    }

    // Asynchronous admissions resume through the same live-turn judge.
    function resumed(value, decision, preflight) {
        if (closed) return { kind: "refuse", reason: "router-closed" };
        // Only sync retires a pending admission while the router is open:
        // a replacement turn took the slot.
        if (pending !== value) return refuse(value, { reason: "stale-turn" });
        pending = null;
        const turn = value.turn;
        dispatch({ type: "deadline", gen: turn.gen, op: turn.op });
        const current = state();
        if (current.gen !== turn.gen || current.turn.kind !== "thinking" || current.turn.op !== turn.op)
            return refuse(value, { reason: "stale-turn" });
        if (preflight !== undefined) {
            if (!session.canPropose(current)) return refuse(value, { reason: "busy" });
            if (available(value.refined) !== value.executor)
                return refuse(value, { reason: "executor-unavailable", message: value.executor.withheld });
            decision = decide(value);
            if (decision.kind === "confirm" && preflight.failure !== undefined) {
                value.decision = decision;
                value.answer = preflight.failure();
                const written = record(value, "refuse", "failed");
                if (written.kind === "refuse") return refuse(value, written);
                deliver(value, "failed", value.answer.content, [], true, undefined, value.answer.line);
                return { kind: "refuse", reason: value.answer.screenTask.end };
            }
            value.screen = preflight.screen;
        }
        if (value.forwardRoute !== undefined) {
            // D134's revocable session binding is separate from the chosen
            // route. Off mode has no session authority to request or use.
            if (value.forwardRoute?.mode === "on") {
                value.binding = forwarding();
                const scoped = value.call.args.scope === "session";
                if (scoped && value.binding === null) return refuse(value, { reason: "forward-session-unavailable" });
                value.grantRequested = scoped && (forwardGrant === null || forwardGrant.binding !== value.binding);
            }
            decision = decide(value);
        }
        return propose(value, decision);
    }

    function propose(value, decision) {
        const turn = value.turn;
        value.decision = decision;
        if (decision.kind === "refuse") return refuse(value, decision);
        if (decision.kind === "confirm" && decision.inputTarget === null)
            return refuse(value, { reason: "input-identity" });
        if (decision.scope !== undefined && !grants.has(decision.scope) && grants.size >= GRANT_SCOPES)
            return refuse(value, { reason: "grant-limit" });
        const id = crypto.randomUUID();
        value.id = id;
        pending = value;
        // A proposal spends its slot even when its card expires or is refused.
        if (Tools.TABLE[value.call.id].once === "admission") spent.add(spendKey(turn, value.call.id));
        routed(turn);
        const proposal = { gen: turn.gen, op: turn.op, id, tool: value.call.id,
            timeoutMs: value.screen?.timeoutMs ?? value.executor.timeoutMs, cancellable: value.executor.cancellable };
        switch (decision.kind) {
        case "allow":
            dispatch({ type: "tool", ...proposal });
            return { kind: "proposed", id };
        case "confirm": {
            const digest = crypto.createHash("sha256").update(value.call.id + "\n" + canonical(value.call.args)
                + (decision.inputTarget === undefined ? "" : "\n" + decision.inputTarget)
                + (value.screen === undefined ? "" : "\n" + canonical(value.screen))
                + (value.binding === undefined ? "" : "\n" + canonical(value.binding))).digest("hex");
            const { text: summary, verb, details } = sentence(value.call, decision.scope,
                value.grantRequested ? value.binding : undefined, value.screen, decision.browser);
            // Outside content could have written the short text of a tainted
            // turn's request, so there the card shows all of it.
            const text = details && taint.kind === "tainted" ? summary + "\n" + details : summary;
            if (Buffer.byteLength(text) > RESULT_BYTES) { pending = null; return refuse(value, { reason: "approval-size" }); }
            const written = record(value, "confirm", "pending");
            if (written.kind === "refuse") { pending = null; return refuse(value, written); }
            dispatch({ type: "approval", ...proposal, digest, text, verb, details, destructive: decision.effect === "destructive", physical: decision.physical,
                grantable: decision.grant !== undefined, label: decision.grant === undefined ? "" : decision.line });
            return { kind: "held", id, digest };
        }
        default: throw new Error("jarvis: router=decision");
        }
    }

    function start(e, done) {
        const value = pending;
        if (value === null || value.id !== e.id) throw new Error("jarvis: router=start-identity");
        if (available(value.refined) !== value.executor) {
            value.refusal = { reason: "executor-unavailable", message: value.executor.withheld };
            done("failed");
            return;
        }
        const fresh = judge(value, e.confirmed !== undefined);
        if (fresh instanceof Promise) {
            fresh.then(answer => {
                if (closed || pending !== value) return;
                startJudged(e, done, value, answer);
            });
            return;
        }
        startJudged(e, done, value, fresh);
    }

    function authorize(value, e, fresh) {
        dispatch({ type: "deadline", gen: e.gen, op: e.op });
        const freshState = state();
        if (closed || pending !== value || freshState.gen !== value.turn.gen || freshState.gate.kind !== "up"
                || freshState.turn.kind !== "thinking" || freshState.turn.op !== value.turn.op
                || freshState.action.kind !== "running" || freshState.action.gen !== e.gen || freshState.action.op !== e.op
                || freshState.action.limit.kind !== "pending") return { kind: "refuse", reason: "stale-action" };
        if (value.binding !== undefined && value.binding !== forwarding())
            return { kind: "refuse", reason: "forward-session-changed" };
        const prior = value.decision;
        const accepted = e.confirmed !== undefined;
        if (fresh.kind === "refuse") return fresh;
        if ((accepted || value.spoken) && prior.inputTarget !== undefined && fresh.inputTarget !== prior.inputTarget)
            return { kind: "refuse", reason: "input-target-changed" };
        if (accepted && prior.browser?.name !== fresh.browser?.name)
            return { kind: "refuse", reason: "input-target-changed" };
        const authorized = fresh.kind === "allow" && fresh.effect === prior.effect
            || accepted && fresh.kind === "confirm" && fresh.effect === prior.effect
                && fresh.physical === prior.physical && fresh.scope === prior.scope;
        if (!authorized) {
            return { kind: "refuse", reason: "policy-changed" };
        }
        return { kind: "allow" };
    }

    function startJudged(e, done, value, fresh) {
        const authority = authorize(value, e, fresh);
        if (authority.kind === "refuse") { value.refusal = authority; done("failed"); return; }
        const prior = value.decision;
        const accepted = e.confirmed !== undefined;
        value.confirmed = !accepted ? "none" : e.confirmed === "voice" ? "voice" : "physical";
        value.action = { gen: e.gen, op: e.op };
        // The standing grant this action goes under: a saved key that allowed
        // it, or the key the user's Yes with Always allow saves.
        const saves = accepted && e.always === true && prior.grant !== undefined;
        const hasInput = value.refined.input !== null;
        const savingKind = saves ? Policy.grantKind(prior.grant) : undefined;
        // The audit names only the key's kind, never its target or paths.
        if (fresh.kind === "allow" && fresh.grant !== undefined) value.standing = Policy.grantKind(fresh.grant);
        else if (!hasInput) value.standing = savingKind;
        // sync replaces this set when the originating conversation ends.
        const conversationGrants = grants;
        const settleApproval = confirmation => {
            if (!accepted) return;
            if (prior.scope !== undefined && grants === conversationGrants) grants.add(prior.scope);
            if (saves) {
                allow(prior.grant, prior.line, confirmation);
                value.standing = savingKind;
            }
        };
        const forwards = Tools.TABLE[value.call.id].forward === true;
        // A saved forward key sends under the confirmation that saved it,
        // read before the start's row so a removed key starts nothing.
        let standingConsent;
        if (forwards && !accepted && fresh.grant !== undefined) {
            const saved = context().saved?.get(fresh.grant);
            if (saved === undefined) { value.refusal = { kind: "refuse", reason: "policy-changed" }; done("failed"); return; }
            standingConsent = Object.freeze({ ref: saved.ref, at: saved.at, method: saved.method,
                scope: "standing", setting: FORWARD_SETTING, key: fresh.grant });
        }
        const action = { kind: "action", gen: value.turn.gen, op: value.turn.op,
            tool: value.call.id, args: value.call.args, effect: fresh.effect, decision: prior.kind,
            ...(value.standing === undefined ? {} : { standing: [value.standing] }),
            confirmed: value.confirmed, outcome: "pending", ...proposer(value) };
        const launch = recorded => {
            const request = forwards ? Object.freeze({ ref: "vgs-audit:" + recorded.time + "#" + value.turn.gen + ":" + value.turn.op,
                at: recorded.time }) : undefined;
            // The Yes this start's row records; a forward's Always allow
            // saves it as the grant's confirmation (D148).
            const own = forwards && accepted ? Object.freeze({ ...request, method: value.confirmed }) : undefined;
            if (!hasInput) settleApproval(own);
            try {
                const origin = Tools.TABLE[value.call.id].origin === true
                    ? Object.freeze({ labels: Policy.labels([...conversationLabels]),
                        tainted: Policy.TAINT_SOURCES.some(label => conversationLabels.has(label)) })
                    : undefined;
                let forward;
                const issue = (forwards || value.call.id === "fleet.request") && taint.kind === "clean"
                    ? answerContext?.issue(value.turn) : undefined;
                if (forwards) {
                    if (value.forwardRoute.mode === "off") forward = Object.freeze({ request });
                    else {
                        // D134 grants cite the original accepted confirmation.
                        // Every request still keeps its own row.
                        if (accepted && value.grantRequested)
                            forwardGrant = { binding: value.binding, confirmation: own };
                        const granted = !accepted || value.grantRequested;
                        const consent = standingConsent !== undefined ? standingConsent
                            : granted && forwardGrant !== null && forwardGrant.binding === value.binding
                                ? { scope: "session", ...forwardGrant.confirmation } : own;
                        if (consent === undefined) throw new Error("jarvis: router=forward-consent");
                        forward = Object.freeze({ request, confirmation: Object.freeze(consent), session: value.binding });
                    }
                }
                if (issue !== undefined) forward = Object.freeze({ ...forward, issue });
                value.executor.start(value.call, answer => {
                    if (closed) return;
                    if (answer?.outcome === "refused" && hasInput && typeof answer.reason === "string" && answer.reason !== "") {
                        value.refusal ??= { kind: "refuse", reason: answer.reason };
                        done("failed");
                        return;
                    }
                    if (!answer || !["completed", "failed", "unknown"].includes(answer.outcome) || typeof answer.content !== "string"
                            || (answer.labels !== undefined && (!Array.isArray(answer.labels) || !answer.labels.every(label => typeof label === "string")))
                            || (answer.image !== undefined && (answer.outcome !== "completed" || answer.image === null
                                || answer.image.type !== "image/png" || !(answer.image.bytes instanceof Uint8Array))))
                        throw new Error("jarvis: router=outcome");
                    // A hosted answer's citation envelope is useful only
                    // whole. A clipped JSON result would silently lose links.
                    if (Tools.TABLE[value.call.id].structured === true && Buffer.byteLength(answer.content) > RESULT_BYTES)
                        answer = { outcome: "failed", content: "failed: The tool result is too large to return with all its sources." };
                    // For browser input a lost acknowledgement leaves the outcome
                    // unknown and cannot settle either kind of grant.
                    if (hasInput && value.refusal === undefined && answer.outcome !== "failed"
                            && (value.refined.input !== "browser" || answer.deliveryAcknowledged === true)) settleApproval();
                    value.answer = answer;
                    done(answer.outcome);
                }, input => {
                    const answer = authorize(value, e, decide(value, input));
                    if (answer.kind === "refuse") value.refusal = answer;
                    return answer;
                }, value.screen ?? origin, forward);
            } catch (error) {
                value.answer = { outcome: "failed", content: "executor-failed" };
                done("failed");
            }
        };
        // A cleanup row (Tools.TABLE) acts even when its audit store is full.
        // Every other action still needs a successful before-write.
        const cleanup = Tools.TABLE[value.call.id].cleanup;
        value.cleanup = cleanup !== undefined;
        const admitted = value.cleanup ? audit.cleanup(cleanup, launch) : audit.before(action, launch);
        if (admitted.kind === "refuse") {
            value.refusal = admitted;
            done("failed");
        }
    }

    /**
     * The user's words during the running screen task SAID.gen and SAID.op
     * name, held while the Talk key was down. The engine calls this with what
     * the microphone gave it, and no tool, page or model output has a way
     * here. told hears once what the words are to the task ("stop", "status",
     * "other", "unclear" or "further", Policy's), or what became of a choice
     * inside its card: "accepted", "refused", "late" or "secret".
     */
    function correct(words, said, told) {
        dispatch({ type: "deadline", gen: said.gen, op: said.op });
        const named = value => value?.action?.op === said.op && value.action.gen === said.gen && value.call.id === "screen.task";
        const value = named(pending) ? pending : named(finished) ? finished : null;
        if (closed || value === null) { told("other"); return; }
        const decision = decide(value, undefined, { words, held: said.held });
        const change = decision.words === "inside" || decision.words === "further";
        const live = value === pending && session.correctable(state());
        if (!change) {
            // A refusal that names no words is the lock's or the profile's.
            told(decision.words === undefined ? "refused" : live || decision.words === "stop" ? decision.words : "other");
            return;
        }
        // The change goes under the Yes of the task's own card.
        const row = (outcome, correction) => ({ kind: "action", gen: value.turn.gen, op: value.turn.op, tool: value.call.id,
            args: value.call.args, effect: decision.effect, decision: "allow", confirmed: value.confirmed, outcome, correction });
        const lost = how => { audit.record(row("cancelled", how)); told(how); };
        if (!live) { lost("late"); return; }
        if (decision.words === "further") { told("further"); return; }
        if (Redact.secret(words)) { told("secret"); return; }
        // The start's own checks, which take no confirm here: the first Yes
        // answered the first card alone.
        if (authorize(value, said, decision).kind !== "allow") { lost("refused"); return; }
        const sent = audit.before(row("pending", "sent"), () =>
            value.executor.correct(value.call, words, how => how === "accepted" ? told(how) : lost(how)));
        if (sent.kind === "refuse") told("refused");
    }

    function outcome(e) {
        const value = pending;
        if (value === null || value.turn.gen !== e.gen || value.turn.op !== e.target)
            throw new Error("jarvis: router=outcome-identity");
        // Unknown timeout retains Session's serial slot until actual completion.
        const final = state().action.kind === "none";
        // The engine can route the next call of a batch during delivery.
        if (final) pending = null;
        if (final && value.call.id === "screen.task") finished = value;
        if (value.refusal !== undefined) refuse(value, value.refusal, final);
        else {
            const uncertainScreen = value.call.id === "screen.task"
                && (e.outcome === "unknown" || value.answer?.mayHaveActed === true);
            if (uncertainScreen || (Tools.TABLE[value.call.id].once === "outcome" && e.outcome !== "failed"))
                spent.add(spendKey(value.turn, value.call.id));
            const written = record(value, value.decision.kind, e.outcome);
            const withheld = written.kind === "refuse" && !value.cleanup;
            const lostShow = value.call.id === "screen.show" && (withheld || value.answer === undefined);
            if (lostShow)
                value.executor.cancel(value.call);
            let labels = value.refined.source === null ? [] : [value.refined.source];
            // Search failures contain only local cap/transport facts: its
            // executor never reads a provider's failed-response body.
            if (e.outcome === "failed" && Tools.TABLE[value.call.id].failureSource !== undefined)
                labels = [Tools.TABLE[value.call.id].failureSource];
            if (written.kind !== "refuse" && value.answer?.labels !== undefined) {
                if (value.refined.labelled !== true) throw new Error("jarvis: router=labels");
                labels = Policy.labels(value.answer.labels);
                if (!labels.includes(value.refined.source)) throw new Error("jarvis: router=labels");
            }
            deliver(value, e.outcome, withheld ? JSON.stringify(written)
                : value.answer?.content ?? "tool-outcome:" + e.outcome, labels, final,
                withheld ? undefined : value.answer?.image, lostShow && withheld ? "screen-audit-write" : withheld ? undefined : value.answer?.line,
                withheld || value.answer === undefined);
        }
    }

    const ports = {
        tools: { sync, start, outcome,
            cancel() { if (pending !== null) pending.executor.cancel(pending.call); },
            close() {
                if (closed) return;
                audit.cleanup("teardown", () => {
                    if (pending !== null) {
                        record(pending, pending.decision?.kind ?? "refuse", "unknown");
                        pending = null;
                    }
                    closed = true;
                    grants.clear();
                    forwardGrant = null;
                    registry.clear();
                });
            } },
        approval: {
            show(e) {
                if (pending === null || pending.id !== e.id) throw new Error("jarvis: router=approval-identity");
                // Session publishes the immutable text before this effect runs.
            },
            end(e) {
                if (pending === null || pending.id !== e.id) throw new Error("jarvis: router=approval-identity");
                const value = pending;
                pending = null;
                refuse(value, e.reason === "timeout" ? { ...e, message: UNANSWERED } : e);
            },
            refused(e) {
                const value = pending !== null && pending.id === e.id ? pending
                    : { turn: { gen: e.gen, op: e.op }, call: { id: "unknown", args: {} } };
                const written = record(value, "refuse", "cancelled", e.reason);
                if (written.kind === "refuse")
                    throw new Error("jarvis: audit=write cause=" + written.cause);
            }
        }
    };
    return Object.freeze({ register, offer, route, correct, observe, interrupted, ports,
        answerContext(context) { answerContext = context; },
        turnAdmission(admit) { turnAdmission = admit; } });
}

module.exports = { create, SCREEN_RETRY };
