// Private scripted ports for the Session effect contract, 2026-09-30.
// No audio, provider, socket or tool runs. File gates advance callbacks only.
// The duplex speech port, 2026-10-01, emits one caption per transcript gate
// through the callbacks of the session it opened, live or closed. A
// hold-flush file holds the flush acknowledgement until the flush gate.
// With the chained plan installed in the engine copy, 2026-10-02, the brain
// port hands each turn to the daemon's real chained engine. Its scripted
// driver answers one reply per reply gate, so the words the bubble draws are
// the sentences the engine released and captioned.
// An input-unbroken or input-sound gate, 2026-11-20, dispatches that sound
// reading for the open capture, as Audio reports it.
// A no-answer file, 2026-12-28, ends the basic brain's next reply at the
// brain gate with brain-done alone, no words and no play, as a turn that
// finishes a task with nothing to say does; the reply consumes the file.
// A screen-task file, 2026-12-28, makes the next held action request a
// screen task (Tools.js screen.task) with the card's text, Start and the
// task's words as ToolRouter.sentence gives them; the request consumes it.
// loads: scripts/smoke/mutate.py scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py -- the fixture editors run the shared source reader
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

// Longer than the bubble's three lines at its widest card. No word repeats
// within either half, so its last lines read in another order no longer end
// the reply. Letters only: Speakable passes them to the caption unchanged.
const ALPHABET = ["alfa", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliett", "kilo", "lima",
    "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform", "victor", "whiskey", "xray", "yankee", "zulu"];
const REPLY = ["scripted reply"].concat(ALPHABET, ALPHABET.slice().reverse()).join(" ");
// Bubble's inputs live beside its private copy of this module.
const scenarioFile = path.join(__dirname, "scripted-fixture.json");
const scenario = fs.existsSync(scenarioFile) ? JSON.parse(fs.readFileSync(scenarioFile, "utf8")) : {};
// One gate table per daemon; the chained driver waits on the same gates.
let gates = null;
let gatesRoot = null;
// The daemon's effect record, which the speech row also writes.
let record = null;
// Set once the engine copy selects the chained plan.
let chained = false;

function ports(root, engine, state, input = () => {}) {
    fs.mkdirSync(root, { recursive: true });
    gatesRoot = root;
    const waiting = new Map();
    let collect = null;
    let capture = null;
    let captureMode = null;
    // The open capture's effect, whose identity its sound readings carry.
    let opened = null;
    let feedback = null;
    record = (kind, values) => fs.appendFileSync(path.join(root, "effects.jsonl"),
        JSON.stringify({ ...values, kind }) + "\n");
    const wait = (gate, done) => waiting.set(gate, done);
    gates = { wait, drop: gate => waiting.delete(gate) };
    const timer = setInterval(() => {
        const lost = path.join(root, "device-lost");
        if (capture !== null && fs.existsSync(lost)) {
            fs.unlinkSync(lost);
            fs.writeFileSync(path.join(root, "device-gone"), "");
            const failed = capture;
            capture = null;
            opened = null;
            failed('device-lost target="fixture.mic" from=default microphones=0[]');
        }
        for (const type of ["input-unbroken", "input-sound"]) {
            const reading = path.join(root, type);
            if (opened === null || !fs.existsSync(reading)) continue;
            fs.unlinkSync(reading);
            input({ type, gen: opened.gen, op: opened.op, device: "fixture.mic" });
        }
        // The engine's wait for a pause: about to send, then sent.
        for (const [gate, values] of [["input-soon", { on: true }], ["input-sent", { on: false, sent: true }]]) {
            const reading = path.join(root, gate);
            if (opened === null || !fs.existsSync(reading)) continue;
            fs.unlinkSync(reading);
            input({ type: "input-sending", gen: opened.gen, op: opened.op, ...values });
        }
        for (const [gate, done] of waiting) {
            const file = path.join(root, gate);
            if (!fs.existsSync(file)) continue;
            fs.unlinkSync(file);
            waiting.delete(gate);
            done();
        }
        const partial = path.join(root, "partial");
        if (collect !== null && fs.existsSync(partial)) {
            fs.unlinkSync(partial);
            collect("partial", "scripted draft");
        }
        const final = path.join(root, "final");
        if (collect !== null && fs.existsSync(final)) {
            fs.unlinkSync(final);
            const done = collect;
            collect = null;
            done("final", "scripted utterance");
        }
    }, 10); // Poll explicit gates, not a simulated provider latency.
    timer.unref();
    process.stdin.once("end", () => clearInterval(timer));
    return {
        capture: {
            open: (e, done, failed) => {
                if (scenario.traceCapture) {
                    const { visibility, barIndicator, indicator } = state();
                    record("capture-open", { ...e, visibility, barIndicator, indicator });
                } else {
                    record("capture-open", e);
                }
                captureMode = e.mode;
                if (fs.existsSync(path.join(root, "device-gone"))) wait("device-back", done);
                else { capture = failed; opened = e; done(); }
            },
            collect: (e, done) => { record("collect", e); collect = done; },
            close: (e, done) => {
                record("capture-close", e);
                capture = null;
                opened = null;
                gates.drop("device-back");
                const final = collect;
                collect = null;
                // Conversation speech arrives only through the explicit final gate.
                const silent = captureMode === "conversation" || fs.existsSync(path.join(root, "silent-capture"));
                if (fs.existsSync(path.join(root, "silent-capture"))) fs.unlinkSync(path.join(root, "silent-capture"));
                const finish = () => {
                    done({ speech: !silent });
                    if (final === null) return;
                    const deliver = () => { record("capture-final", e); final("final", silent ? "" : "scripted utterance"); };
                    if (fs.existsSync(path.join(root, "hold-final"))) wait("final", deliver);
                    else deliver();
                };
                if (fs.existsSync(path.join(root, "hold-close"))) wait("close", finish);
                else finish();
            }
        },
        brain: {
            send: (e, done) => {
                record("brain-send", e);
                for (const purpose of ["action", "release"]) gates.wait("approve-" + purpose, () => {
                    const id = crypto.randomUUID();
                    const idOfTool = scenario.approval === "approval-kind" ? "files.read" : "files.delete";
                    const fileOfTool = scenario.approval === "approval-path" ? "/home/fixture/other.txt" : "/home/fixture/draft.txt";
                    const screenTask = path.join(root, "screen-task");
                    const asksScreen = purpose === "action" && fs.existsSync(screenTask);
                    if (asksScreen) fs.unlinkSync(screenTask);
                    const asked = asksScreen
                        ? { id: "screen.task", args: { task: "Fill in this week's expense form in the open browser tab with the taxi receipt from Monday.", name: "Fill in the expense form" } }
                        : { id: idOfTool, args: { path: fileOfTool } };
                    const call = purpose === "action" ? require("./Tools.js").refine(asked).call : null;
                    // Execute the existing summary and canonical owners in this private fixture.
                    const file = path.join(__dirname, "ToolRouter.js");
                    const owner = require("node:vm").runInNewContext(fs.readFileSync(file, "utf8") + "\n({sentence, canonical})",
                        { require: require("node:module").createRequire(file), module: { exports: {} }, Buffer });
                    const { text, verb, details } = call === null ? { text: "Let Claude Code get file text until this conversation ends?", verb: "Yes", details: "" }
                        : owner.sentence(call, undefined);
                    const destructive = call !== null && require("./Tools.js").TABLE[call.id].effect === "destructive";
                    const digest = call === null ? "a".repeat(64) : crypto.createHash("sha256").update(call.id + "\n" + owner.canonical(call.args)).digest("hex");
                    record("approval-call", { gen: e.gen, op: e.op, id, purpose, call });
                    // Transcript is a single-line wire value; the held summary keeps its detail lines.
                    done("transcript", { role: "assistant", text: text.replaceAll("\n", " "), stage: "final", rev: 1 });
                    // The router offers Always allow on a keyed confirm with Policy's
                    // card line; the delete's line names its path.
                    const grant = call === null || asksScreen ? {} : { grantable: true, label: "Delete " + call.args.path };
                    done("approval", { purpose, id, digest, physical: purpose === "action",
                        text, verb, details, destructive, tool: call === null ? "fixture" : call.id, timeoutMs: 30000, cancellable: false, ...grant });
                });
                if (chained) { engine.brain.send(e, done); return; }
                // A reply-text file names the reply's words, a fail-brain
                // file fails the turn as a wire brain's stream error does,
                // and a no-answer file ends it with no words.
                wait("brain", () => {
                    record("brain-callback", e);
                    if (fs.existsSync(path.join(root, "fail-brain"))) { done("brain-failed", { reason: "brain=stream-error", restart: { kind: "none", category: "other" } }); return; }
                    const silent = path.join(root, "no-answer");
                    if (fs.existsSync(silent)) { fs.unlinkSync(silent); done("brain-done"); return; }
                    const words = path.join(root, "reply-text");
                    done("transcript", { role: "assistant", text: fs.existsSync(words) ? fs.readFileSync(words, "utf8").trim() : "scripted utterance", stage: "partial", rev: 1 });
                    done("play", { interruptible: true }); done("brain-done");
                });
            },
            cancel: (e, done) => {
                record("brain-cancel", e);
                if (chained) { engine.brain.cancel(e, done); return; }
                const late = waiting.get("brain");
                waiting.delete("brain");
                if (late !== undefined) wait("late-brain", late);
                done();
            },
            close: e => {
                record("brain-close", e);
                if (chained) engine.brain.close(e);
                else waiting.delete("brain");
            },
            reset: e => {
                record("brain-reset", e);
                if (chained) engine.brain.reset(e);
                else waiting.delete("brain");
            },
            // The chained plan's engine answers its own turn's results.
            outcome: e => { record("tool-outcome", e); if (chained) engine.brain.outcome(e); }
        },
        playback: {
            start: (e, done, failed) => {
                // Key and bubble rows gate replies. Conversation cues complete
                // independently so a close cannot retain the next capture.
                if (state().playback.kind === "feedback" && ["start", "stop"].includes(state().playback.cue)) {
                    record("feedback-" + state().playback.cue, e);
                    done();
                    return;
                }
                // A line is not the gated model reply. Consume the real
                // engine's process-free source and acknowledge its actual end.
                if (state().playback.kind === "feedback" && state().playback.cue === "line") {
                    const source = engine.playbackSource(e.source);
                    if (source === null) { failed("scripted-feedback-source"); return; }
                    record("feedback-line", e);
                    const stream = feedback = source.readable;
                    stream.once("end", () => {
                        if (feedback !== stream) return;
                        feedback = null;
                        done();
                    });
                    stream.once("error", () => {
                        if (feedback !== stream) return;
                        feedback = null;
                        failed("scripted-feedback-stream");
                    });
                    stream.resume();
                    return;
                }
                record("playback-start", e);
                wait("played", () => { record("playback-callback", e); done(); });
            },
            flush: (e, done) => {
                record("playback-flush", e);
                const stream = feedback;
                feedback = null;
                stream?.destroy();
                const late = waiting.get("played");
                waiting.delete("played");
                if (late !== undefined) wait("late-played", late);
                if (fs.existsSync(path.join(root, "hold-flush"))) wait("flush", done);
                else done();
            }
        },
        tools: {
            // A hold-tool file keeps the action running until the tool gate,
            // so a row can read the acting phase.
            start: (e, done) => {
                record("tool-start", e);
                if (fs.existsSync(path.join(root, "hold-tool"))) wait("tool", () => done("completed"));
                else done("completed");
            },
            cancel: () => { throw new Error("scripted: unexpected-tool"); },
            outcome: e => record("tool-outcome", e),
            sync: () => {}, close: () => {}
        },
        approval: {
            show: e => record("approval-show", e),
            end: e => record("approval-ended", e),
            refused: e => record("confirm-refused", e)
        },
        release: { confirmed: e => record("release-confirmed", e) },
        speech: {
            open: (e, events) => {
                record("speech-open", e);
                const caption = () => {
                    events.transcript({ role: "user", text: "scripted words", stage: "partial", rev: 1 });
                    wait("transcript", caption);
                };
                wait("transcript", caption);
                for (const [gate, reason] of [
                    ["speech-account", "live=server-error type=server_error code=insufficient_quota"],
                    ["speech-setup", "live=format"]
                ]) wait(gate, () => {
                    for (const owned of ["transcript", "speech-account", "speech-setup"]) gates.drop(owned);
                    events.failed(reason, require("./ChainedEngine.js").restartOf(reason, {}));
                });
            },
            close: e => {
                for (const gate of ["speech-account", "speech-setup"]) gates.drop(gate);
                record("speech-close", e);
            },
            flush: e => record("speech-flush", e),
            release: () => {}
        }
    };
}

// The chained plan: local recipients, a speech row that consumes released
// sentences and plays nothing (the scripted playback port stands in for
// Audio), and the scripted driver. The engine's own transfer, release, audit,
// Speakable and caption steps run unchanged.
function plan() {
    chained = true;
    return readyPlan();
}

// A local plan lets feedback use the real engine owner. The basic brain
// remains scripted until the bubble row selects plan(). Its guidance is the
// product's for a local chained brain, read from the backend this file was
// installed beside, so a turn with a home set composes as the product's does.
function readyPlan() {
    const brain = { provider: { id: "scripted", driver: "scripted" }, model: "", label: "Scripted", account: null, key: null,
        recipient: { kind: "local", provider: "scripted-brain", account: "" },
        guidance: require("./Guidance.js").compose("chained", "local", "") };
    return { kind: "ready",
        speech: { recipients: [{ kind: "local", provider: "scripted-speech", account: "" }],
            open: () => ({
                transcribe() { throw new Error("scripted: unexpected-transcription"); },
                async *speak(sentences) {
                    for await (const sentence of sentences)
                        record("speech-speak", { text: sentence.content, labels: sentence.labels });
                },
                close() {}
            }) },
        brain, entries: [brain], modelLists: [] };
}

// The wire brain's driver surface. Each response waits for the reply gate,
// then streams REPLY and stops; cancel or close ends a waiting response.
// With a long-request file in the gate folder, the response states a step at
// once, a second step behind the second-step gate and its answer behind the
// reply gate. A stream-failed file ends a waiting response as a stream that
// broke off does (WireBrain's brain=stream-failed), so the engine judges it.
const driver = { create() {
    let pending = null;
    let suspended = false;
    // Only a waiting response holds the reply gate.
    const end = () => {
        if (pending === null) return Promise.resolve();
        gates.drop("reply");
        gates.drop("second-step");
        gates.drop("stream-failed");
        const resolve = pending;
        pending = null;
        resolve?.({ value: undefined, done: true });
        return Promise.resolve();
    };
    return {
        start() {},
        // As WireBrain does, the request releases its items' labels.
        send(request) {
            if (suspended) throw new Error("scripted: brain-suspended");
            const labels = [...new Set(request.items.flatMap(item => item.labels))];
            const scriptedLong = gatesRoot !== null && fs.existsSync(path.join(gatesRoot, "long-request"));
            const steps = scriptedLong
                ? [{ kind: "text", text: "<step>Reading the Fidelity pages</step>" },
                    { gate: "second-step" },
                    { kind: "text", text: "<step>Searching records</step>" },
                    { gate: "reply" },
                    { kind: "text", text: "The balance is ready." },
                    { kind: "done", reason: "stop" }]
                : [{ gate: "reply" }, { kind: "text", text: scenario.reply ?? REPLY }, { kind: "done", reason: "stop" }];
            const events = { [Symbol.asyncIterator]() { return { next() {
                if (steps.length === 0) return Promise.resolve({ value: undefined, done: true });
                const step = steps.shift();
                if (step.gate === undefined) return Promise.resolve({ value: step, done: false });
                return new Promise((resolve, reject) => {
                    pending = resolve;
                    gates.wait("stream-failed", () => {
                        gates.drop(step.gate);
                        pending = null;
                        reject(new Error("jarvis: brain=stream-failed"));
                    });
                    gates.wait(step.gate, () => {
                        gates.drop("stream-failed");
                        pending = null;
                        resolve(steps.length ? { value: steps.shift(), done: false } : { value: undefined, done: true });
                    });
                });
            } }; } };
            return { release: { needed: [], withheld: [], labels }, events };
        },
        record() {},
        cancel: end,
        suspend() { suspended = true; return end(); },
        resume() { suspended = false; },
        close() { void end(); }
    };
} };

// Install only in a disposable daemon. The installed product has no fixture
// option, environment switch or import into scripts/.
function instrument(file, root, engine = "chained", mappedIndicator = false) {
    mutateFixture("instrumentation", ["--jarvis-instrument", file, root, engine, mappedIndicator ? "mapped" : "synthetic"]);
}

// Select the chained plan in a disposable engine copy beside an instrumented
// daemon, whose scripted-fixture.js it loads.
function chainedEngine(file) {
    prepareEngine(file, "chained");
}

function prepareEngine(file, mode) {
    mutateFixture("engine-preparation", ["--jarvis-scripted-engine", file, mode]);
}

function mutateFixture(operation, args) {
    const mutator = path.resolve(__dirname, "../../smoke/mutate.py");
    const result = require("node:child_process").spawnSync("python3",
        ["-I", "-B", mutator, ...args],
        { stdio: ["ignore", "ignore", "pipe"], encoding: "utf8", timeout: 60000, maxBuffer: 64 * 1024 });
    if (result.error !== undefined) throw result.error;
    if (result.status !== 0) throw new Error("scripted: " + operation + " " + result.stderr.trim());
}

// The bubble row owns these held requests. Other drivers retain the real
// router's approval and tool ports while using scripted capture and brain.
function heldApprovals(file) {
    mutateFixture("held-approvals", ["--jarvis-held-approvals", file]);
}

// Console data travels through the daemon's existing protocol and service.
// These process-free rows let keyboard checks record intents without opening
// or stopping a real task. Stop changes the selected fixture's process state.
// Their times count from the fixture's start, so History groups the two
// running tasks under Today and the failed one, three days older, under This
// week; the failures' fixed dates fall under Earlier.
const consoleStart = Date.now(), consoleMinute = 60000, consoleDay = 24 * 60 * consoleMinute;
let consoleRows = [
    { id: "console-first", goal: "Add the search field", agent: "Claude Code", state: "working", failure: null, createdAt: consoleStart - consoleMinute, endedAt: null },
    { id: "console-second", goal: "Check keyboard navigation", agent: "Codex", state: "working", failure: null, createdAt: consoleStart - 2 * consoleMinute, endedAt: null },
    { id: "console-third", goal: "Build the settings page", agent: "Pi", state: "failed", failure: 2, createdAt: consoleStart - 3 * consoleDay, endedAt: consoleStart - 3 * consoleDay + 5 * consoleMinute }
];
const consoleFailures = [
    { time: "2026-10-11T09:30:00.000Z", tool: "files.delete", effect: "destructive", decision: "refuse", outcome: "cancelled", refusal: null, cause: null },
    { time: "2026-10-11T09:35:00.000Z", tool: "release", effect: null, decision: "withhold", outcome: "cancelled", refusal: "source", cause: null },
    { time: "2026-10-11T09:40:00.000Z", tool: "release", effect: "external", decision: "send", outcome: "failed", refusal: null, cause: "voice-stopped" }
];
function consoleTasks() { return consoleRows; }
function consoleAudit() { return consoleFailures; }
function consoleIntent(message) {
    record("console-intent", { intent: message.intent, task: message.task });
    if (message.intent === "task-stop") consoleRows = consoleRows.map(row => row.id === message.task ? { ...row, state: "stopped", endedAt: Date.now() } : row);
    return consoleRows;
}
function consoleData(file) {
    mutateFixture("console-data", ["--jarvis-console-data", file]);
}

module.exports = { REPLY, ports, instrument, readyPlan, plan, driver, chainedEngine, heldApprovals, consoleTasks, consoleAudit, consoleIntent, consoleData };
if (require.main === module) {
    if (process.argv.length === 4 && process.argv[2] === "--console-data") consoleData(process.argv[3]);
    else if (process.argv.length === 4 && process.argv[2] === "--chained-engine") chainedEngine(process.argv[3]);
    else if (process.argv.length === 4 && process.argv[2] === "--held-approvals") heldApprovals(process.argv[3]);
    else if (process.argv.length >= 4 && process.argv.slice(4).every(flag => ["--mapped-indicator", "--duplex"].includes(flag))
            && new Set(process.argv.slice(4)).size === process.argv.length - 4)
        // --duplex snapshots the engine as a duplex voice, which takes no
        // typed message (Session.sayRefusal).
        instrument(process.argv[2], process.argv[3], process.argv.includes("--duplex") ? "duplex" : "chained", process.argv.includes("--mapped-indicator"));
    else throw new Error("scripted: arguments");
}
