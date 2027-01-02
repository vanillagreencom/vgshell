#!/usr/bin/env node
// The chained engine through the real Session, runner, Audio, router, audit,
// release gate and wire brain, with scripted speech adapters and a loopback
// brain inside the J09 world. Every request body is read at the server.
"use strict";
const { assert, fs, path, cp, tree, world, until: wait } = require("./fixtures/jarvis/audio.js");
const { EventEmitter, once } = require("node:events");
const diagnostics = require("node:diagnostics_channel");
const http = require("node:http");
const net = require("node:net");
const { clock, turn } = require("./fixtures/jarvis/playback.js");
const Fixture = require("./fixtures/jarvis/engine.js");
const Frames = require("./fixtures/jarvis-brain/openai-chat-frames.js");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const { utterance, text, calls, control } = Fixture;
// The ollama row's default port: free inside the private network namespace.
const PORT = 11434;
// Bounds a missing observation, not a latency: each rig runs real capture and
// player children, which a loaded host can delay.
const OBSERVE_MS = 15000;
const until = (check, message) => wait(check, message, OBSERVE_MS);
const INTERRUPTED = "[interrupted] The user heard none of your last reply.";
// A synthetic screen image the vision stand-in answers with.
const PNG = Buffer.from("89504e470d0a1a0a0000000d49484452", "hex");
const heardOnly = prefix => "[interrupted] The user heard only this part of your last reply: \"" + prefix + "\"";
// A reply that opens its stream, then waits for the case's gate.
const pause = held => [{ delta: { role: "assistant", content: "" }, finish_reason: null }, { wait: held.wait }];
function gate() {
    let open;
    const wait = new Promise(resolve => { open = resolve; });
    return { wait, open };
}

// The connections this process's fetch holds open for reuse. undici publishes
// each one on undici:client:connected (undici docs/api/DiagnosticsChannel.md);
// checked on Node 26.15.1.
const pooled = new Set();
diagnostics.subscribe("undici:client:connected", ({ socket }) => {
    pooled.add(socket);
    socket.once("close", () => pooled.delete(socket));
});
// Ends a case's connections on both sides. A connection only the server
// closed stays in the client's pool until the client reads its end, and a
// next case that sends at once fails on it with net=request.
async function dropConnections(server) {
    server.closeAll();
    await Promise.all([...pooled].map(socket => new Promise(resolve => {
        socket.once("close", resolve);
        socket.destroy();
    })));
}

// The shipped daemon's audit port, which Session's fault records reach.
const AUDIT_PORT = /ports\.audit = (\{ fault\(e\) \{\n[\s\S]*?\n    \} \});\n/g;
// One expression of the shipped daemon's wiring, evaluated in the rig's scope.
function shipped(source, pattern, scope, what) {
    const found = [...source.matchAll(pattern)];
    assert.equal(found.length, 1, "one shipped daemon " + what);
    return vm.runInContext("(" + found[0][1] + ")", scope);
}

function rig(kit, server, options = {}) {
    const changes = new EventEmitter();
    // Speech consumption and Session transitions acknowledge these waits.
    // The parent world owns their hang bound, rather than a per-event clock.
    const observed = async (check, message) => {
        // Missing-event mutants must fail inside assert.rejects, so only an
        // explicit control invocation uses the bounded absence detector.
        if (options.mutation === true) return until(check, message);
        while (!check()) await once(changes, "change");
    };
    Object.defineProperty(control.spoken, "push", { value(...sentences) {
        const count = Array.prototype.push.apply(this, sentences);
        changes.emit("change");
        return count;
    } });
    const backend = name => require(path.join(kit.folder, "backend", name));
    const Session = load(path.join(kit.folder, "Session.js"));
    const Protocol = load(path.join(kit.folder, "JarvisProtocol.js"));
    const { SessionRunner, unavailable } = backend("session-runner.js");
    const { Audio } = backend("Audio.js");
    const Audit = backend("Audit.js");
    const Router = backend("ToolRouter.js");
    const Denied = backend("Denied.js");
    const audioClock = clock();
    // Session deadlines run on an injected clock that only the case advances.
    let at = 0;
    const timers = new Map();
    const runnerClock = { now: () => at, wallNow: () => at,
        set: (fn, ms) => { const key = {}; timers.set(key, { fn, at: at + ms }); return key; },
        clear: key => timers.delete(key) };
    const advanceRunner = ms => {
        at += ms;
        for (const [key, timer] of [...timers]) if (timer.at <= at) { timers.delete(key); timer.fn(); }
    };
    const state = options.state ?? fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "state-"));
    const workspace = options.actionApproval ? fs.mkdtempSync(path.join(process.env.HOME, "workspace-")) : null;
    const audit = Audit.create({ state, now: () => Date.UTC(2026, 9, 1) });
    const faults = [], executions = [], held = [], partials = [], captions = [];
    const audio = new Audio({ session: Session, environment: { PATH: process.env.PATH, HOME: process.env.HOME,
        XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR }, clock: audioClock, offers: () => {}, level: () => {},
    fault: reason => faults.push(reason), captureSink: null, playbackSource: null });
    const writes = [];
    const spawn = audio.spawn.bind(audio);
    audio.spawn = async (...args) => {
        const owner = await spawn(...args);
        if (args[0] === "playback") {
            const write = owner.child.stdin.write.bind(owner.child.stdin);
            owner.child.stdin.write = (pcm, ...rest) => {
                writes.push({ at: performance.now(), source: audio.playback.e.source, pcm: Buffer.from(pcm) });
                return write(pcm, ...rest);
            };
        }
        return owner;
    };
    const ports = { ...unavailable(), voiceMute: { store() {} } };
    const notices = [];
    ports.callNotice = reason => notices.push([runner.state.gen, runner.state.conversation.kind, reason]);
    ports.capture = { ...ports.capture, ...audio.capturePort };
    ports.transcript = e => captions.push([e.gen, e.role, e.stage, e.rev, e.text]);
    let engine = null;
    let voice = null;
    const runner = new SessionRunner(Session, ports, runnerClock, s => {
        audio.observe(s);
        if (engine !== null) engine.observe(s);
        if (voice !== null) voice.session(s);
        if (s.gate.kind === "down") void audio.teardown("gate", ["capture", "playback"]);
        if (s.turn.kind === "collecting" && s.turn.partial !== "" && partials.at(-1) !== s.turn.partial)
            partials.push(s.turn.partial);
        changes.emit("change");
    });
    const daemonSource = fs.readFileSync(path.join(kit.folder, "backend/jarvisd.js"), "utf8");
    // A harness program takes the shipped daemon's result route and wiring,
    // so its bridge and native approval answers reach the engine as in jarvisd.
    const daemon = options.bridge ? vm.createContext({ runner, audit, router: null, engine: null, gate: null, bridge: null,
        context: { directories: { runtime: fs.mkdtempSync(path.join(process.env.XDG_RUNTIME_DIR, "b-")) } } }) : null;
    const result = daemon === null ? value => runner.ports.brain.outcome(value)
        : shipped(daemonSource, /result: (value => gate\.deliver\(value\)[^\n]*?),\n/g, daemon, "result route");
    // The keys a Yes with Always allow asked the shell to save.
    const saved = [];
    const allow = (grant, label) => saved.push({ grant, label });
    const router = Router.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e), audit, allow,
        context: () => ({ profile: "standard", locked: false, allowed: (runner.state.settings.alwaysAllow ?? []).map(row => row.grant),
            denied: options.actionApproval ? Denied.create({
            home: process.env.HOME, config: process.env.XDG_CONFIG_HOME, data: process.env.XDG_DATA_HOME,
            state: options.deniedState ?? process.env.XDG_STATE_HOME, runtime: process.env.XDG_RUNTIME_DIR, install: kit.folder, accountRoots: [], jarvisHome: null
        }) : null }),
        result, routed: turn => engine?.brain.routed(turn) });
    Object.assign(ports, router.ports);
    if (daemon !== null) {
        daemon.router = router;
        daemon.bridge = backend("ToolBridge.js").create(shipped(daemonSource,
            /bridge = ToolBridge\.create\((\{[\s\S]*?\})\);\n/g, daemon, "bridge"));
        daemon.gate = backend("HarnessGate.js").create(shipped(daemonSource,
            /gate = HarnessGate\.create\((\{[\s\S]*?\})\);\n/g, daemon, "harness gate"));
    }
    // The callback stands in for a command-ready executor; it never starts hyprctl.
    router.register("compositor", { commands: ["hyprctl"], timeoutMs: 30000, cancellable: false, start(call, done) {
        executions.push(call);
        if (options.holdTools) held.push(done);
        else done({ outcome: "completed", content: "focused " + call.args.window });
    } });
    router.register("clipboard", { commands: ["wl-paste"], timeoutMs: 30000, cancellable: false, start(call, done) {
        executions.push(call);
        done({ outcome: "completed", content: "clipboard words" });
    } });
    router.register("vision", { commands: ["grim"], timeoutMs: 30000, cancellable: false, start(call, done) {
        executions.push(call);
        done({ outcome: "completed", content: "screen text", image: { type: "image/png", bytes: PNG } });
    } });
    router.register("harness", daemon?.gate.executor ?? { commands: [], timeoutMs: 30000, cancellable: false, start(call, done) {
        executions.push(call);
        done({ outcome: "completed", content: "harness acted" });
    } });
    // The files executor stands in for a command-ready one; it touches nothing.
    if (options.filesExecutor) router.register("files", { commands: [], timeoutMs: 30000, cancellable: false, start(call, done) {
        executions.push(call);
        done({ outcome: "completed", content: "fixture deleted" });
    } });
    // The guidance stand-in hands no request anywhere: fleet.request ends
    // with the case's result.
    if (options.unready) router.register("screen-task", { commands: [], timeoutMs: 30000, cancellable: false,
        preflight: async () => ({ failure: () => ({ outcome: "failed", content: options.unready.text, line: options.unready.end,
            screenTask: { end: options.unready.end } }) }),
        start() { assert.fail("an unready screen task cannot start"); } });
    if (options.screenResult) router.register("screen-task", { commands: [], timeoutMs: 30000, cancellable: true,
        cancel(call) { held.push(call); },
        start(call, done) {
            executions.push(call);
            if (options.loseScreenAudit) {
                fs.renameSync(path.join(state, "audit"), path.join(state, "audit-saved"));
                fs.writeFileSync(path.join(state, "audit"), "not a directory\n");
            }
            done(options.screenResult);
        } });
    // A client that works until the case ends it, and takes what it is given.
    const task = { changes: [], cancelled: [], end: null };
    if (options.screenTask) router.register("screen-task", { commands: [], timeoutMs: 125500, cancellable: true,
        start(call, done) {
            executions.push(call);
            task.end = (outcome, content, end) => done({ outcome, content, screenTask: { end } });
        },
        cancel() { task.cancelled.push(runner.state.action.cancellation.kind); },
        correct(call, words, done) { task.changes.push({ words, done }); } });
    if (options.checkWindows) router.register("windows", { commands: ["hyprctl"], timeoutMs: 30000, cancellable: false,
        start(call, done) {
            executions.push(call);
            done({ outcome: "completed", content: "Draft window" });
        } });
    if (options.fleet) router.register("guidance", { commands: [], timeoutMs: 30000, cancellable: false, fleet: () => true,
        start(call, done) {
            executions.push(call);
            done(options.fleet);
        } });
    // An on-mode route: each forward waits on its own card.
    const forwardRoute = Object.freeze({ home: "/fixture/home", main: "main:/fixture/home", mode: "on" });
    if (options.forward) router.register("satellite", { commands: [], timeoutMs: 30000, cancellable: false, available: () => true,
        forwardRoute: () => forwardRoute, readForwardRoute: async () => forwardRoute,
        start(call, done) {
            executions.push(call);
            done(options.forward);
        } });
    // The fleet route the case changes between turns: the main's session
    // takes fleet.request, a satellite's package fleet.forward.
    if (options.route) {
        const inert = { commands: [], timeoutMs: 30000, cancellable: false, start(call, done) { done({ outcome: "completed", content: "fixture" }); } };
        router.register("guidance", { ...inert, fleet: () => options.route.main });
        router.register("satellite", { ...inert, available: () => !options.route.main });
    }
    // The action approval case uses an inert executor, with no process.
    if (options.actionApproval) router.register("sandbox", { commands: ["bwrap"], timeoutMs: 30000,
        cancellable: false, start(call, done) {
            executions.push(call);
            done({ outcome: "completed", content: "fixture result" });
        } });
    // Accounts.choose has its own suite; this stand-in names a loopback row.
    const accounts = () => options.accounts ?? ({ secrets: null, choose: (id, model) => ({ kind: "accepted", account: { id, provider: "ollama", label: "local",
        source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model: model || "fixture-model" } }) });
    const configured = answer => runner.dispatch({ type: "snapshot", locked: false, engine: engine.engine(),
        configured: answer.kind === "ready" || answer.kind === "loading", settings: runner.state.settings });
    const dictation = Fixture.dictation(backend("ShellRequests.js"), Protocol, runnerClock);
    const tasks = options.tasks ? taskWorld(kit, runner, Session, faults) : null;
    voice = tasks?.voice ?? null;
    engine = kit.Engine.create({ session: Session, state: () => runner.state, audit, router, accounts,
        policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => faults.push(reason),
        captionLimit: options.captionLimit ?? Protocol.TRANSCRIPT_CHARS, dispatch: e => runner.dispatch(e), clock: runnerClock,
        display: options.display,
        directories: options.directories, configured, tasks: tasks?.port ?? null, allow,
        request: (kind, ...args) => kind === "dictation.state" ? options.dictationState(...args) : dictation.send(kind, ...args),
        ...(options.harnessEnv === undefined ? {} : { harness: { bridge: daemon.bridge, gate: daemon.gate,
            env: options.harnessEnv, runtime: () => daemon.context.directories.runtime } }),
        ...(options.home === undefined ? {} : { home: options.home }),
        ...(options.replies === undefined ? {} : { replies: options.replies }),
        ...(options.log === undefined ? {} : { log: options.log }),
        ...(options.localTime === undefined ? {} : { localTime: options.localTime }),
        ...(options.trace === undefined ? {} : { trace: options.trace }),
        ...(options.rejudge === undefined ? {} : { rejudge: options.rejudge }) });
    if (daemon !== null) daemon.engine = engine;
    ports.release = engine.release;
    ports.restart = engine.restart;
    const actionApproval = ports.approval;
    const wiring = [...daemonSource.matchAll(/runner\.ports\.approval = (\{\n[\s\S]*?\n                    \});/g)];
    assert.equal(wiring.length, 1, "one shipped daemon approval wiring");
    ports.approval = vm.runInNewContext("(" + wiring[0][1] + ")", { engine, actionApproval });
    // Each turn fault as the engine hands it to Session, restart answer and all.
    const failed = [];
    ports.brain = { ...engine.brain, send: (e, done) => engine.brain.send(e, (type, values) => {
        if (type === "brain-failed") failed.push(values);
        done(type, values);
    }) };
    // Session's fault records reach the real audit store through the shipped daemon's port.
    const auditLines = [];
    ports.audit = shipped(daemonSource, AUDIT_PORT, vm.createContext({ audit, diagnostic: line => auditLines.push(line) }), "audit port");
    ports.capture.collect = engine.collect;
    ports.playback = engine.playback(audio.playbackPort);
    audio.captureSink = engine.captureSink;
    audio.playbackSource = engine.playbackSource;
    const configure = settings => {
        const answer = engine.configure(settings);
        runner.dispatch({ type: "snapshot", locked: false, engine: engine.engine(),
            configured: answer.kind === "ready" || answer.kind === "loading", settings });
        return answer;
    };
    const configuration = configure({ holdToTalk: options.holdToTalk ?? true, sounds: options.sounds === true,
        microphone: "", speaker: "", brain: "fixture-account", fallbacks: options.fallbacks ?? [], dictation: options.dictation ?? "",
        ...options.settings });
    if (options.later !== true) assert.equal(configuration.kind, options.directories ? "loading" : "ready");
    runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });
    const rows = () => {
        const file = path.join(state, "audit/2026-10-01.jsonl");
        return fs.existsSync(file) ? fs.readFileSync(file, "utf8").trim().split("\n").map(line => JSON.parse(line)) : [];
    };
    return { Session, runnerNow: runnerClock.now, runner, router, audio, audioClock, engine, audit, faults, failed, auditLines, executions, held, partials, captions, rows, configure,
        state, workspace, server, advanceRunner, writes, task, timers, tasks, dictation, bridge: daemon?.bridge, harnessGate: daemon?.gate, saved, notices,
        s: () => runner.state, observed,
        async close() {
            daemon?.bridge.close();
            daemon?.gate.close();
            tasks?.close();
            runner.close();
            engine.close();
            dictation.close();
            audit.close();
            await audio.close("test-end");
        } };
}

// Coding-task records and held prompts through the real producer, relay,
// TaskRunner and TaskVoice, wired to the engine by the shipped daemon's
// tasks port. Each task is alive as a sleeping group this world started, so
// observation keeps it without a launch. Notifications are recorded, not run.
function taskWorld(kit, runner, Session, faults) {
    const backend = path.join(kit.folder, "backend");
    const Tasks = require(path.join(backend, "Tasks.js"));
    const Relay = require(path.join(backend, "TaskRelay.js"));
    const TaskRunner = require(path.join(backend, "TaskRunner.js"));
    const TaskVoice = require(path.join(backend, "TaskVoice.js"));
    const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "tasks-"));
    const directories = { state: path.join(root, "state"), runtime: path.join(root, "run") };
    const producer = Tasks.publish(path.join(root, "data"), backend);
    const env = { PATH: process.env.PATH, LANG: "C.UTF-8" };
    const notes = [], logs = [], screens = [];
    const voice = TaskVoice.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e),
        screen: (content, displayed) => screens.push({ content, displayed }),
        notify: (title, body) => { notes.push([title, body]); return Promise.resolve({ kind: "exited", code: 0 }); },
        log: line => logs.push(line) });
    const tasks = TaskRunner.create({ directories, engine: producer, backend, settings: () => ({ taskTerminal: "floating" }),
        display: { run: () => Promise.resolve("refused") }, count() {}, failed: error => faults.push(error.message),
        changed: views => voice.observe(views), promptsChanged: list => voice.prompts(list),
        environment: env, lookup: () => false, clock: { now: Date.now, set: () => ({}), clear() {} } });
    const daemon = fs.readFileSync(path.join(backend, "jarvisd.js"), "utf8");
    const wiring = [...daemon.matchAll(/tasks: (\{ held: [\s\S]*?withheld\(gen, text, ask\) \}),\n/g)];
    assert.equal(wiring.length, 1, "one shipped daemon tasks port");
    const port = vm.runInNewContext("(" + wiring[0][1] + ")", { tasks, voice, answerTask: (...args) => tasks.answer(...args) });
    const event = (id, kind, data = {}) => {
        const result = cp.spawnSync(process.execPath, [producer, "--state", directories.state, id, kind],
            { env, input: JSON.stringify(data), encoding: "utf8", timeout: 10000 });
        assert.equal(result.status, 0, result.stderr);
    };
    const prompts = path.join(directories.runtime, "prompts");
    const groups = [];
    return { voice, port, notes, logs, screens, prompts, Relay, TaskVoice,
        task(id) {
            const group = cp.spawn("sleep", ["600"], { detached: true, stdio: "ignore" });
            groups.push(group);
            const stat = fs.readFileSync("/proc/" + group.pid + "/stat", "utf8").split(") ")[1].split(" ");
            event(id, "create", { goal: "Fixture goal", cwd: process.env.HOME, agent: "fixture", account: "" });
            event(id, "started", { pid: group.pid, pgid: Number(stat[2]), sid: Number(stat[3]), startTime: stat[19] });
        },
        event,
        ask: (id, detail) => Relay.ask(prompts, id, detail, Date.now(), 600000),
        observe: () => tasks.observe(),
        close() {
            voice.close();
            tasks.close();
            for (const group of groups) group.kill("SIGKILL");
        }
    };
}

// Model a deliberate one-second hold on the injected clock.
function release(w) {
    w.advanceRunner(1000);
    w.runner.dispatch({ type: "talk-up" });
}

// One utterance through real capture: down, partials, up, final.
async function say(w, script, { waitPartial = true, over = () => false } = {}) {
    control.utterances.push(script);
    const before = w.server.requests.length;
    w.runner.dispatch({ type: "talk-down" });
    if (w.s().playback.kind === "feedback") await playOut(w);
    // An early final leaves collection; the case's own assertions judge it.
    const collecting = () => w.s().turn.kind === "collecting";
    await settled(() => w.s().capture.kind === "open" || w.s().turn.kind === "thinking", over,
        "capture opens from real fixture PCM");
    if (waitPartial && script.partials.length)
        await settled(() => w.partials.at(-1) === script.partials.at(-1) || !collecting(), over, "partials reach Session");
    release(w);
    return before;
}
// Waits for an observation or for a state from which it can no longer come,
// then asserts the observation: a defect turns red once it settles, and the
// observation bound is left for a slow host.
async function settled(observed, over, message) {
    let seen = false;
    await until(() => (seen = observed()) || over(), message);
    assert.ok(seen, message);
}
// A harness program's side of the tool bridge: the shim's hello, then MCP
// through initialize and its notification, on the session's socket.
async function harnessProgram(launch) {
    const socket = net.createConnection({ path: launch.env.VGS_JARVIS_TOOLS_SOCKET });
    socket.setEncoding("utf8");
    socket.on("error", () => {});
    const lines = [];
    let tail = "";
    socket.on("data", chunk => {
        tail += chunk;
        for (let end; (end = tail.indexOf("\n")) >= 0; tail = tail.slice(end + 1)) lines.push(JSON.parse(tail.slice(0, end)));
    });
    const next = async what => {
        await until(() => lines.length !== 0, what);
        return lines.shift();
    };
    const send = message => socket.write(JSON.stringify(message) + "\n");
    send({ v: 1, type: "hello", token: launch.env.VGS_JARVIS_TOOLS_TOKEN });
    assert.deepEqual(await next("the bridge admits the program"), { v: 1, type: "ready" });
    send({ jsonrpc: "2.0", id: 0, method: "initialize",
        params: { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "fixture-harness", version: "0" } } });
    assert.equal((await next("the bridge answers initialize")).id, 0);
    send({ jsonrpc: "2.0", method: "notifications/initialized" });
    return { next, send, close: () => socket.destroy() };
}
async function requested(w, count, label, over = () => false) {
    await settled(() => w.server.requests.length >= count && w.server.requests[count - 1].body !== null, over, label);
    return w.server.requests[count - 1].body;
}
function quietTurn(w) {
    const s = w.s();
    return s.turn.kind === "none" && s.playback.kind === "idle" && s.approval.kind === "none"
        && s.action.kind === "none" && s.capture.kind === "closed";
}

function statusBrain(port, behavior) {
    const requests = [];
    const queue = Array.isArray(behavior) ? behavior.slice() : [behavior];
    const server = http.createServer((request, response) => {
        requests.push(request.url);
        request.resume();
        const behavior = queue.length > 1 ? queue.shift() : queue[0];
        const send = async () => {
            if (behavior.wait !== undefined) await behavior.wait;
            return true;
        };
        if (behavior.kind === "status") {
            void send().then(() => {
                response.writeHead(behavior.status, { "content-type": "application/json" });
                response.end("{}");
            });
        } else if (behavior.kind === "frames") {
            void send().then(() => {
                response.writeHead(200, { "content-type": "text/event-stream" });
                for (const frame of behavior.frames) response.write(Frames.encode(frame, "failover"));
                response.end();
            });
        } else if (behavior.kind === "reset") {
            // The connection closes with no response: the client reads no answer.
            request.socket.destroy();
        } else if (behavior.kind === "stream-failed") {
            response.writeHead(200, { "content-type": "text/event-stream" });
            response.write("data: ");
            response.destroy();
        } else if (behavior.kind === "refusal") {
            response.writeHead(200, { "content-type": "text/event-stream" });
            response.write('data: {"choices":[{"index":0,"delta":{"refusal":"No."},"finish_reason":null}]}\n\n');
            response.write("data: [DONE]\n\n");
            response.end();
        } else if (behavior.kind === "content-filter") {
            response.writeHead(200, { "content-type": "text/event-stream" });
            response.write('data: {"choices":[{"index":0,"delta":{},"finish_reason":"content_filter"}]}\n\n');
            response.write("data: [DONE]\n\n");
            response.end();
        } else throw new Error("statusBrain behavior");
    });
    return { requests, ready: new Promise((resolve, reject) => {
        server.once("error", reject);
        server.listen(port, "127.0.0.1", resolve);
    }), close: () => new Promise(resolve => server.close(resolve)) };
}

async function feeding(w, frames) {
    await until(() => w.audio.playback !== null && w.audio.playback.kind === "feeding"
        && w.audio.playback.received >= frames, "playback receives synthesized PCM");
}
// Advance the injected playback clock one node period at a time.
async function advance(w, periods) {
    for (let i = 0; i < periods; i++) {
        w.audioClock.advance(20);
        await turn();
    }
}
// A brain turn's acknowledgement plays first and Session holds the reply
// behind it: play the line out until the reply's own playback starts.
async function replyPlays(w, label) {
    await wait(() => {
        if (w.s().playback.kind === "playing") return true;
        w.audioClock.advance(20);
        return false;
    }, label, OBSERVE_MS, 1);
}
// Each poll advances the injected playback clock one node period. Child pipes
// and the stand-in player's exit cross real I/O, so the poll is short.
async function playOut(w, over = () => false) {
    let idle = false;
    await wait(() => {
        if ((idle = w.s().playback.kind === "idle") || over()) return true;
        w.audioClock.advance(20);
        return false;
    }, "playback completes", OBSERVE_MS, 1);
    assert.ok(idle, "playback completes");
}
const user = body => body.messages.filter(message => message.role === "user").map(message => message.content);
async function afterClose(w) {
    await until(() => w.s().turn.kind === "none", "the answer completes");
    await playOut(w);
    w.runner.dispatch({ type: "close" });
    const next = await say(w, utterance("And next?"));
    w.server.replies.push(text(""));
    return user(await requested(w, next + 1, "the turn after close")).at(-1);
}
const assistantCaptions = w => w.captions.filter(row => row[1] === "assistant");

// Delay consumption at the adapter boundary, inside the unchanged observation
// bound, so a finished brain request cannot stand in for synthesized speech.
async function slowSpeech(check) {
    const select = Fixture.row.select;
    const pending = new Set();
    Fixture.row.select = (...args) => {
        const selected = select(...args);
        if (selected.kind !== "ready") return selected;
        return { ...selected, open(context) {
            const adapter = selected.open(context);
            return { ...adapter, speak(sentences, speaker) {
                const delayed = { async *[Symbol.asyncIterator]() {
                    for await (const sentence of sentences) {
                        const delay = new Promise(resolve => setTimeout(resolve, 100));
                        pending.add(delay);
                        await delay;
                        pending.delete(delay);
                        yield sentence;
                    }
                } };
                return adapter.speak(delayed, speaker);
            } };
        } };
    };
    try { await check(); } finally {
        Fixture.row.select = select;
        await Promise.all(pending);
        await turn();
    }
}

// The shipped daemon's stdout as ROWS. Its dictation requests are answered
// as Service.qml answers them, with TEXT as the recording's words.
function readDaemon(child, rows, send, text) {
    let tail = "";
    child.stdout.on("data", data => {
        tail += data;
        const lines = tail.split("\n");
        tail = lines.pop();
        for (const row of lines.filter(Boolean).map(JSON.parse)) {
            rows.push(row);
            if (row.type !== "request") continue;
            assert.equal(row.kind.startsWith("dictation."), true, "the daemon asks the service only for its recording");
            send({ type: "reply", gen: row.gen, revision: row.revision, id: row.id, kind: row.kind, answer: "ok",
                data: row.kind === "dictation.stop" ? { text } : null });
        }
    });
}

// The real local row and sidecar wire with the interpreter stand-in. Session
// and Audio still own conversation admission and faults in this rig.
async function daemonSpeech(server, edits = [], scenario = "ready", firstEnding = "close") {
    Fixture.reset();
    server.replies.length = 0;
    const kit = Fixture.copy(process.env.JARVIS_TEST_ROOT, edits);
    const engineFile = path.join(kit.folder, "backend/ChainedEngine.js");
    const source = fs.readFileSync(engineFile, "utf8");
    const needle = 'const SPEECH = Object.freeze({ scripted: require(' + JSON.stringify(require.resolve("./fixtures/jarvis/engine.js")) + ').row });';
    assert.equal(source.split(needle).length - 1, 1);
    fs.writeFileSync(engineFile, source.replace(needle, "const SPEECH = Object.freeze({ local: LocalSpeech.row });"));
    fs.copyFileSync(path.join(tree, "shell/plugins/vgs.jarvis/artifacts.json"), path.join(kit.folder, "artifacts.json"));
    delete require.cache[engineFile];
    kit.Engine = require(engineFile);
    const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "daemon-speech-"));
    const local = path.join(root, "local"), state = path.join(root, "state");
    fs.mkdirSync(path.join(local, "venv/bin"), { recursive: true });
    fs.mkdirSync(state);
    fs.copyFileSync(path.join(__dirname, "fixtures/jarvis-local-speech/standin.py"), path.join(local, "venv/bin/python"));
    fs.chmodSync(path.join(local, "venv/bin/python"), 0o700);
    const scripts = { start: scenario, utterances: Array.from({ length: 6 }, () => ({ speech: true })),
        speech: Array.from({ length: 20 }, () => ({ rate: 16000, samples: 4800 })) };
    fs.writeFileSync(path.join(local, "scenario.json"), JSON.stringify(scripts));
    if (scenario === "held")
        assert.equal(cp.spawnSync("python3", ["-I", "-c", "import os,sys;os.mkfifo(sys.argv[1])", path.join(local, "ready-gate")]).status, 0);
    fs.writeFileSync(path.join(state, "local-ready.json"), JSON.stringify({ tier: "small", data: fs.realpathSync(local) }));
    const logs = () => fs.existsSync(path.join(local, "log.jsonl")) ? fs.readFileSync(path.join(local, "log.jsonl"), "utf8")
        .trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const starts = () => logs().filter(row => row.start).map(row => row.start);
    const alive = pid => { try { process.kill(pid, 0); return true; } catch (error) { if (error.code === "ESRCH") return false; throw error; } };
    const w = rig(kit, server, { directories: { state, data: root, runtime: root }, mutation: edits.length !== 0 });
    // The local row's words come from the core's recording.
    w.dictation.text = "Fixture request.";
    try {
        assert.equal(w.s().gate.kind, "up");
        await until(() => starts().length === 1, "sidecar starts before any conversation");
        if (scenario === "held") {
            w.runner.dispatch({ type: "snapshot", locked: null, engine: w.engine.engine(), configured: true, settings: w.s().settings });
            w.runner.dispatch({ type: "talk-down" });
            assert.equal(w.s().gate.reason, "lock-unknown");
            assert.equal(w.s().capture.kind, "closed");
            assert.equal(w.s().conversation.kind, "ended");
            w.runner.dispatch({ type: "snapshot", locked: false, engine: w.engine.engine(), configured: true, settings: w.s().settings });
            // The unknown lock retired the prior frame. Present the fresh orb.
            w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: true, bar: "gone" });
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.s().capture.kind === "open", "bounded loading capture opens");
            release(w);
            await until(() => w.s().capture.kind === "closed", "bounded loading capture releases");
            assert.equal(w.s().turn.kind, "collecting");
            const before = server.requests.length;
            w.advanceRunner(60000);
            await w.observed(() => w.s().fault.kind === "error", "existing loading deadline is visible");
            assert.equal(["speech=collect-timeout", "speech=local-ready-timeout"].includes(w.s().fault.reason), true);
            assert.equal(w.s().conversation.kind, "ended");
            assert.equal(w.s().capture.kind, "closed");
            await until(() => !alive(starts()[0].pid), "deadline reaps the failed starting child");
            assert.equal(w.configure(w.s().settings).cause, "speech=local-ready-timeout", "ready timeout becomes a setup refusal");
            assert.equal(starts().length, 1, "deadline does not automatically restart");
            assert.equal(server.requests.length, before, "deadline does not replay an utterance");
            return;
        }
        if (["not-ready", "memory-refused", "memory-unavailable"].includes(scenario)) {
            const expected = { "not-ready": "speech=local-runtime-not-ready",
                "memory-refused": "speech=local-memory-insufficient", "memory-unavailable": "speech=local-memory-unavailable" }[scenario];
            await until(() => !alive(starts()[0].pid), "admission refusal closes child");
            assert.equal(w.configure(w.s().settings).cause, expected);
            assert.equal(starts().length, 1);
            fs.writeFileSync(path.join(local, "scenario.json"), JSON.stringify({ ...scripts, start: "ready" }));
            assert.equal(w.configure(w.s().settings).cause, expected);
            assert.equal(w.s().gate.kind, "down");
            assert.equal(starts().length, 1, "ordinary hello does not retry an unpublished runtime");
            // setup-local publishes with rename after its inference probe.
            // Republish identical marker bytes: the publication is new.
            const marker = path.join(state, "local-ready.json"), replacement = path.join(state, ".local-ready-repaired");
            fs.copyFileSync(marker, replacement);
            fs.renameSync(replacement, marker);
            assert.equal(w.configure(w.s().settings).cause, "speech=local-loading");
            await until(() => w.configure(w.s().settings).kind === "ready", "completed setup publication restores model readiness");
            assert.equal(w.configure(w.s().settings).kind, "ready");
            assert.equal(starts().length, 2);
            return;
        }
        await until(() => w.configure(w.s().settings).kind === "ready", "model ready ends the loading cause");
        assert.deepEqual(w.engine.voices().map(voice => voice.value), ["ljspeech"], "the ready small tier offers its Piper voice");
        const pid = starts()[0].pid;
        for (const ending of [firstEnding, "brain-failed", "close"]) {
            const before = await say(w, utterance("Fixture request."),
                { over: () => starts().length === 1 && !alive(pid) && w.s().gate.kind === "down" });
            const body = await requested(w, before + 1, "first request in conversation");
            assert.equal(user(body).at(-1).split("\n\n").at(-1), "Fixture request.");
            assert.equal(starts().length, 1, "conversation starts no new sidecar");
            if (ending === "brain-failed")
                w.runner.dispatch({ type: "brain-failed", gen: w.s().gen, op: w.s().turn.op, reason: "brain=fixture-failed",
                    restart: { kind: "none", category: "other" } });
            else w.runner.dispatch({ type: "close" });
            await until(() => w.s().conversation.kind === "ended", "conversation ends");
            await until(() => w.s().brain.kind === "closed" && w.s().capture.kind === "closed", "conversation children acknowledge closure");
            assert.equal(alive(pid), true, "conversation end retains healthy sidecar");
            assert.equal(starts().length, 1);
        }
        // A faulted child is reaped. Recovery loads on the next permitted
        // request; a healthy conversation fault above never paid that load.
        process.kill(pid, "SIGKILL");
        await until(() => !alive(pid), "daemon reaps faulted child");
        assert.equal(w.configure(w.s().settings).kind, "ready");
        assert.equal(starts().length, 1, "hello does not restart a failed child");
        const before = await say(w, utterance("Fixture request."));
        await requested(w, before + 1, "request after sidecar fault",
            () => w.s().fault.kind === "error");
        assert.equal(starts().length, 2);
        assert.notEqual(starts()[1].pid, pid);
        // The cloned voice setting ends the conversation and replaces the
        // sidecar with one handed the recording; an unchanged one keeps it.
        const gen = w.s().gen;
        w.configure({ ...w.s().settings, clonedVoice: true });
        assert.deepEqual([w.s().conversation.kind, w.s().gen > gen], ["ended", true], "the setting ends the conversation");
        await turn();
        await until(() => starts().length === 3, "the setting restarts the sidecar");
        assert.deepEqual(starts()[2].argv.slice(-2), ["--reference", path.join(state, "voice-reference.wav")]);
        await turn();
        await until(() => !alive(starts()[1].pid), "the replaced sidecar ends");
        w.configure(w.s().settings);
        assert.equal(starts().length, 3, "an unchanged setting keeps the sidecar");
        // A clone setup that publishes under an open conversation replaces
        // the sidecar only once that conversation ends.
        await until(() => w.s().conversation.kind === "ended" && w.s().capture.kind === "closed"
            && w.s().brain.kind === "closed" && w.s().turn.kind === "none" && w.s().playback.kind === "idle"
            && w.configure(w.s().settings).kind === "ready",
        "the cloned sidecar is ready after the old conversation acknowledges teardown");
        const asked = await say(w, utterance("Fixture request."));
        await requested(w, asked + 1, "request beside the cloned sidecar");
        const marker = path.join(state, "clone-ready.json");
        fs.writeFileSync(marker + ".new", "{}");
        fs.renameSync(marker + ".new", marker);
        // A replacement would answer loading at once; the open one keeps its ready sidecar.
        assert.deepEqual([w.configure(w.s().settings).kind, w.s().conversation.kind], ["ready", "active"], "the open conversation keeps its sidecar");
        await turn();
        assert.equal(starts().length, 3, "no sidecar starts under the open conversation");
        w.runner.dispatch({ type: "close" });
        await until(() => starts().length === 4, "the conversation's end replaces the sidecar");
        assert.deepEqual(starts()[3].argv.slice(-2), ["--reference", path.join(state, "voice-reference.wav")]);
        w.configure({ ...w.s().settings, clonedVoice: false });
        await until(() => starts().length === 5, "turning it off restarts the sidecar");
        assert.equal(starts()[4].argv.includes("--reference"), false);
        fs.rmSync(marker);
        // A tier whose marker is gone offers no voices, and the setting stays.
        fs.rmSync(path.join(state, "local-ready.json"));
        w.configure({ ...w.s().settings, voice: "ljspeech" });
        assert.deepEqual([w.engine.voices(), w.s().settings.voice], [[], "ljspeech"]);
    } finally {
        await w.close();
        // A control can leave a replaced sidecar running; its handle would
        // keep this world alive past its bound.
        await turn();
        try { await until(() => starts().every(row => !alive(row.pid)), "daemon teardown releases speech child"); }
        finally {
            for (const row of starts()) if (alive(row.pid)) process.kill(row.pid, "SIGKILL");
            server.closeAll();
        }
    }
}

// A local voice setup run over a live local conversation with the stand-in
// sidecar (ChainedEngine localSetup): its start ends the conversation and
// answers only once the sidecar is reaped, a judge during the run starts
// none, and its end starts the sidecar on the publication the run left.
async function localSetupRun(server, edits = []) {
    Fixture.reset();
    server.replies.length = 0;
    const kit = Fixture.copy(process.env.JARVIS_TEST_ROOT, edits);
    const engineFile = path.join(kit.folder, "backend/ChainedEngine.js");
    const source = fs.readFileSync(engineFile, "utf8");
    const needle = 'const SPEECH = Object.freeze({ scripted: require(' + JSON.stringify(require.resolve("./fixtures/jarvis/engine.js")) + ').row });';
    assert.equal(source.split(needle).length - 1, 1);
    fs.writeFileSync(engineFile, source.replace(needle, "const SPEECH = Object.freeze({ local: LocalSpeech.row });"));
    fs.copyFileSync(path.join(tree, "shell/plugins/vgs.jarvis/artifacts.json"), path.join(kit.folder, "artifacts.json"));
    const launches = [], launchFile = path.join(kit.folder, "backend/setup-launch.js");
    fs.writeFileSync(launchFile, "module.exports = {};\n");
    require(launchFile).spawn = (...args) => {
        const child = cp.spawn(...args), attempt = { child, closed: false };
        attempt.done = new Promise(resolve => child.once("close", () => { attempt.closed = true; resolve(); }));
        launches.push(attempt);
        return child;
    };
    // Only this disposable adapter records launches; forward every real child unchanged.
    const speechFile = path.join(kit.folder, "backend/LocalSpeech.js"), speech = fs.readFileSync(speechFile, "utf8");
    const spawnNeedle = 'const cp = require("node:child_process");';
    assert.equal(speech.split(spawnNeedle).length - 1, 1);
    fs.writeFileSync(speechFile, speech.replace(spawnNeedle, 'const cp = require("./setup-launch.js");'));
    delete require.cache[speechFile];
    delete require.cache[engineFile];
    kit.Engine = require(engineFile);
    const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "local-setup-"));
    const local = path.join(root, "local"), state = path.join(root, "state");
    fs.mkdirSync(path.join(local, "venv/bin"), { recursive: true });
    fs.mkdirSync(state);
    fs.copyFileSync(path.join(__dirname, "fixtures/jarvis-local-speech/standin.py"), path.join(local, "venv/bin/python"));
    fs.chmodSync(path.join(local, "venv/bin/python"), 0o700);
    fs.writeFileSync(path.join(local, "scenario.json"), JSON.stringify({ start: "ready",
        utterances: Array.from({ length: 2 }, () => ({ speech: true })), speech: [] }));
    const marker = path.join(state, "local-ready.json");
    fs.writeFileSync(marker, JSON.stringify({ tier: "small", data: fs.realpathSync(local) }));
    const w = rig(kit, server, { directories: { state, data: root, runtime: root }, rejudge: () => w.configure(w.s().settings) });
    w.dictation.text = "Fixture request.";
    try {
        await until(() => w.engine.checkReady(), "sidecar is ready before any conversation");
        assert.equal(launches.length, 1, "one sidecar starts before any conversation");
        const first = launches[0];
        // Whether setup-local could take the lock alone now.
        const lockFree = () => cp.spawnSync("python3", ["-I", "-c", "import fcntl,sys\nfcntl.flock(open(sys.argv[1], 'a'), fcntl.LOCK_EX | fcntl.LOCK_NB)",
            path.join(state, "local-setup.lock")]).status === 0;
        assert.equal(lockFree(), false, "the sidecar holds the setup lock");
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().conversation.kind === "active" && w.s().capture.kind === "open", "a live local conversation");
        const answer = w.engine.localSetup(true).then(() => first.closed);
        assert.deepEqual([w.s().gate.kind, w.s().conversation.kind], ["down", "ended"], "the start ends the live conversation");
        assert.equal(w.engine.localSetup(true) instanceof Promise, true);
        assert.equal(await answer, true, "the answer follows the sidecar's exit");
        assert.equal(lockFree(), true, "the answer follows the lock's release");
        assert.deepEqual(w.configure(w.s().settings).causes, ["speech=local-setting-up"]);
        assert.equal(launches.length, 1, "no sidecar starts during setup");
        w.runner.dispatch({ type: "talk-down" });
        assert.equal(w.s().conversation.kind, "ended", "Talk waits for the setup");
        // setup-local publishes the replacement with rename.
        const replacement = path.join(state, ".local-ready-replaced");
        fs.writeFileSync(replacement, JSON.stringify({ tier: "medium", data: fs.realpathSync(local) }));
        fs.renameSync(replacement, marker);
        assert.deepEqual(w.configure(w.s().settings).causes, ["speech=local-setting-up"]);
        assert.equal(launches.length, 1, "no sidecar starts on the held publication");
        w.engine.localSetup(false);
        assert.equal(w.s().gate.kind, "up", "the end judges again");
        assert.equal(launches.length, 2, "the setup end starts one replacement");
        await until(() => w.engine.checkReady(), "the end starts the sidecar on the new publication");
    } finally {
        try {
            await w.close();
            await until(() => launches.every(attempt => attempt.closed), "daemon teardown releases speech child");
        }
        finally {
            for (const { child, closed } of launches) if (!closed) child.kill("SIGKILL");
            await Promise.all(launches.map(attempt => attempt.done));
            server.closeAll();
        }
    }
}

// Run the shipped daemon, Session, Audio and local adapter. Only Accounts'
// separately tested selection boundary is replaced by the loopback account.
// The FIFO holds the child before its real ready frame and input read loop.
async function loadingTalk(server, ending = "ready", edits = []) {
    server.replies.length = 0;
    const kit = Fixture.copy(process.env.JARVIS_TEST_ROOT);
    const engineFile = path.join(kit.folder, "backend/ChainedEngine.js");
    const speechNeedle = 'const SPEECH = Object.freeze({ scripted: require(' + JSON.stringify(require.resolve("./fixtures/jarvis/engine.js")) + ').row });';
    let source = fs.readFileSync(engineFile, "utf8");
    assert.equal(source.split(speechNeedle).length, 2);
    fs.writeFileSync(engineFile, source.replace(speechNeedle, "const SPEECH = Object.freeze({ local: LocalSpeech.row });"));
    fs.copyFileSync(path.join(tree, "shell/plugins/vgs.jarvis/artifacts.json"), path.join(kit.folder, "artifacts.json"));
    for (const [file, needle, replacement] of edits) {
        const name = path.join(kit.folder, file), original = fs.readFileSync(name, "utf8");
        // A plain Error: a stale needle fails the control's harness, never
        // reads as the AssertionError that detection is.
        if (original.split(needle).length !== 2) throw new Error("loading control: " + file + " needle matches " + (original.split(needle).length - 1) + " times");
        fs.writeFileSync(name, original.replace(needle, replacement));
    }
    const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "loading-"));
    const daemonFile = path.join(kit.folder, "backend/jarvisd.js");
    const retryClock = path.join(root, "retry-clock");
    if (ending === "fault") {
        const daemon = fs.readFileSync(daemonFile, "utf8");
        const before = "const runner = new SessionRunner(Session, ports, {\n        now: () => performance.now(),";
        assert.equal(daemon.split(before).length, 2, "one disposable daemon Session clock");
        fs.writeFileSync(retryClock, "0");
        fs.writeFileSync(daemonFile, daemon.replace(before, before.replace("performance.now()",
            'Math.max(performance.now(), Number(fs.readFileSync(' + JSON.stringify(retryClock) + ', "utf8")))')));
    }
    const local = path.join(root, "local"), state = path.join(root, "state");
    fs.mkdirSync(path.join(local, "venv/bin"), { recursive: true });
    fs.mkdirSync(state);
    fs.copyFileSync(path.join(__dirname, "fixtures/jarvis-local-speech/standin.py"), path.join(local, "venv/bin/python"));
    fs.chmodSync(path.join(local, "venv/bin/python"), 0o700);
    fs.writeFileSync(path.join(local, "scenario.json"), JSON.stringify({ start: "held", utterances: [{ speech: true }],
        checks: [ending === "check-ready" ? { afterFrames: 1 } : {}] }));
    assert.equal(cp.spawnSync("python3", ["-I", "-c", "import os,sys;os.mkfifo(sys.argv[1])", path.join(local, "ready-gate")]).status, 0);
    if (ending !== "missing") fs.writeFileSync(path.join(state, "local-ready.json"), JSON.stringify({ tier: "small", data: fs.realpathSync(local) }));
    if (ending === "device") fs.writeFileSync(path.join(process.env.HOME, "no-devices"), "");
    const preload = path.join(root, "accounts.js");
    fs.writeFileSync(preload, 'require(' + JSON.stringify(path.join(kit.folder, "backend/Core.js")) + ').use(' + JSON.stringify(tree) + ');\n' +
        'require(' + JSON.stringify(path.join(kit.folder, "backend/Accounts.js")) + ').Accounts.prototype.choose = id => ({ kind: "accepted", account: { id, provider: "ollama", label: "local", source: { kind: "local", origin: "http://127.0.0.1:11434" }, model: "fixture-model" } });');
    const child = cp.spawn("node", ["--require", preload, daemonFile, "--tree", tree], {
        env: { PATH: process.env.PATH, HOME: process.env.HOME, XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR }, stdio: ["pipe", "pipe", "pipe"] });
    const closed = once(child, "close");
    let childDone = false;
    closed.then(() => { childDone = true; });
    const rows = [], logs = () => fs.existsSync(path.join(local, "log.jsonl"))
        ? fs.readFileSync(path.join(local, "log.jsonl"), "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const starts = () => logs().filter(row => row.start);
    const states = () => rows.filter(row => row.type === "state");
    const s = () => states().at(-1)?.state;
    const status = () => rows.filter(row => row.type === "status").at(-1);
    let error = "";
    readDaemon(child, rows, fields => send(fields), "Captured once.");
    child.stderr.on("data", data => { error += data; });
    child.stdin.on("error", e => { if (e.code !== "EPIPE") throw e; });
    const send = fields => child.stdin.write(JSON.stringify({ v: 1, gen: s()?.gen ?? 0, revision: "a".repeat(64), ...fields }) + "\n");
    const hello = (locked = false) => send({ type: "hello", locked,
        settings: { home: ending === "home-missing" ? "~/absent-" + path.basename(root) : "", sounds: false, holdToTalk: true, microphone: "", speaker: "", brain: ending === "brain" || ending.startsWith("check-") ? "" : "fixture-account", model: "", effort: "", fallbacks: [], taskTerminal: "auto", voiceProvider: "local", voiceAccount: "", voice: "", clonedVoice: false, dictation: "", safetyLevel: "standard", cloudVision: "ask", memoryNotes: "ask",
            skydive: true, skydiveDisplays: "focused",
            privateWindows: "bitwarden", weeklyOpenaiCap: 25, alwaysAllow: [] },
        keys: { talk: null, stop: null, confirm: null, deny: null, "confirm-always": null, console: null, "voice-mute": null }, directories: { state, data: root, runtime: process.env.XDG_RUNTIME_DIR } });
    const intent = name => send({ type: "intent", intent: name });
    const before = server.requests.length;
    let tryPassed = false;
    try {
        hello(ending === "locked");
        await settled(() => status() && s(), () => childDone, "shipped daemon publishes admission: " + error);
        if (ending === "home-missing") {
            // A home Setup has not made holds the engine while the local
            // voice loads: each step's cause, the home's first, crosses the
            // wire, and the ready voice leaves the home's alone.
            assert.deepEqual(status().causes, ["home=missing", "speech=local-loading"]);
            assert.equal(s().gate.kind, "down");
            await until(() => starts().length === 1, "the held engine still loads its local voice");
            fs.writeFileSync(path.join(local, "ready-gate"), "R");
            await settled(() => status().causes.length === 1, () => childDone, "the ready voice keeps the home's cause: " + error);
            assert.deepEqual(status().causes, ["home=missing"]);
            tryPassed = true;
            return;
        }
        if (ending.startsWith("check-")) {
            await until(() => starts().length === 1, "the setup check has one local speech owner");
            fs.writeFileSync(path.join(local, "ready-gate"), "R");
            await until(() => s().check.kind === "ready", "local voice can be checked without a brain");
            assert.equal(s().gate.kind, "down");
            if (ending === "check-silent") fs.writeFileSync(path.join(process.env.HOME, "capture-silent"), "");
            intent("voice-check");
            await until(() => s().check.kind === "waiting", "the check waits for the indicator");
            assert.equal(s().capture.kind, "closed");
            send({ type: "indicator", shown: true, bar: "gone" });
            await until(() => s().check.kind === "recording", "selected stand-in microphone opens");
            await until(() => s().check.kind === "done", "the microphone check finishes", OBSERVE_MS);
            assert.equal(s().check.result, ending.slice(6));
            await until(() => s().capture.kind === "closed", "the check's owned recorder exits");
            assert.deepEqual([s().conversation.kind, s().turn.kind, s().brain.kind, server.requests.length],
                ["ended", "none", "closed", before]);
            assert.equal(starts().length, 1);
            assert.equal(logs().some(row => row.listen), false, "check audio never reaches transcription");
            tryPassed = true;
            return;
        }
        if (["missing", "brain", "locked"].includes(ending)) {
            assert.equal(s().gate.kind, "down");
            send({ type: "indicator", shown: true, bar: "gone" });
            intent("talk-down");
            // The hello is an ordered wire barrier after the refused intent.
            const count = rows.filter(row => row.type === "status").length;
            hello(ending === "locked");
            await until(() => rows.filter(row => row.type === "status").length > count, "refused Talk settles");
            assert.equal(s().capture.kind, "closed");
            assert.equal(s().conversation.kind, "ended");
            assert.equal(server.requests.length, before);
            if (ending === "missing") assert.equal(starts().length, 0);
            tryPassed = true;
            return;
        }
        assert.equal(s().gate.kind, "up", "healthy loading admits Talk");
        assert.deepEqual(status().causes, ["speech=local-loading"]);
        await until(() => starts().length === 1, "one daemon-owned child starts");
        intent("talk-down");
        await until(() => s().conversation.kind === "active", "Talk starts one conversation");
        send({ type: "indicator", shown: false, bar: "gone" });
        await until(() => s().indicator.kind === "gone" && s().input.kind === "held", "unmapped indicator settles");
        assert.equal(s().capture.kind, "closed", "capture waits for the presented indicator");
        send({ type: "indicator", shown: true, bar: "gone" });
        if (ending === "device") {
            await until(() => s().fault.kind !== "none" && s().capture.kind === "closed",
                "loading capture refuses a missing device and settles its capture");
            assert.match(s().fault.reason, /^device-lost target=null from=default /);
            assert.equal(s().capture.kind, "closed");
            assert.equal(server.requests.length, before);
            tryPassed = true;
            return;
        }
        await until(() => s().capture.kind === "open", "real Audio captures before model ready");
        assert.equal(logs().some(row => row.ready), false);
        const identity = { gen: s().gen, op: s().turn.op };
        assert.equal(s().turn.kind, "collecting");
        assert.deepEqual(status().causes, ["speech=local-loading"]);
        // At least one PCM period reaches the existing sink before release.
        await until(() => fs.existsSync(path.join(process.env.HOME, "audio-argv")) &&
            fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").includes('"command": "pw-record"'), "fixture recorder starts");
        intent("talk-up");
        await until(() => s().capture.kind === "closed", "release closes the same capture before ready");
        assert.equal(s().input.kind, "finishing-input");
        assert.equal(s().turn.kind, "collecting");
        assert.deepEqual({ gen: s().gen, op: s().turn.op }, identity);
        assert.equal(server.requests.length, before, "no transcription or brain turn before real ready");
        if (ending === "fault") {
            process.kill(starts()[0].start.pid, "SIGKILL");
            await until(() => s().restart.kind === "restarted", "own-child failure uses the shared recovery during loading");
            assert.equal(s().fault.kind, "none");
            assert.equal(s().restart.category, "voice");
            assert.equal(s().failures.includes("collect-failed:voice"), true);
            assert.equal(s().capture.kind, "closed");
            hello();
            await until(() => status().causes.length === 0, "own-child fault is unloaded, not setup refusal");
            assert.equal(starts().length, 1, "hello does not automatically retry the child");
            assert.equal(server.requests.length, before);
            const debounce = load(path.join(kit.folder, "Session.js")).TOGGLE_DEBOUNCE_MS;
            fs.writeFileSync(retryClock, String(s().toggleAt + debounce + 1));
            intent("talk-down");
            await until(() => starts().length === 2 && s().capture.kind === "open", "next permitted request reloads the reaped loading child");
            assert.deepEqual(status().causes, ["speech=local-loading"], "replacement loading is published by its daemon owner");
            assert.equal(s().fault.kind, "none");
            assert.equal(s().turn.kind, "collecting");
            assert.equal(server.requests.length, before, "faulted utterance is not replayed during recovery");
            tryPassed = true;
            return;
        }
        if (ending === "lease") {
            child.stdin.end();
            const [code, signal] = await closed;
            assert.equal(code, 0, error);
            assert.equal(signal, null);
            assert.equal(server.requests.length, before, "lease ends without replaying the held utterance");
            tryPassed = true;
            return;
        }
        if (ending === "stop") intent("stop");
        else if (ending === "lock") hello(true);
        if (ending !== "ready") await settled(() => s().turn.kind === "none" && s().capture.kind === "closed",
            () => childDone, "loading cancellation ends its utterance");
        fs.writeFileSync(path.join(local, "ready-gate"), "R");
        await settled(() => status().causes.length === 0,
            () => starts().length > 1, "actual ready clears loading status");
        if (ending === "ready") {
            const body = await requested({ server }, before + 1, "one held utterance reaches the real wire brain",
                () => starts().length > 1);
            // The shipped daemon hands each turn this computer's clock first (VGS-2861).
            assert.deepEqual(user(body).map(text => text.replace(/^\[clock\] It is [^\n]* on this computer\.\n\n/, "")), ["Captured once."]);
            const readyIndex = rows.findIndex(row => row.type === "status" && row.causes.length === 0);
            const readyState = rows.slice(readyIndex + 1).find(row => row.type === "state").state;
            assert.equal(readyState.turn.kind, "collecting");
            assert.deepEqual({ gen: readyState.gen, op: readyState.turn.op }, identity, "ready snapshot preserves collecting identity before final starts its brain operation");
            assert.equal(server.requests.length, before + 1);
            const ends = logs().filter(row => row.end);
            assert.equal(ends.length, 1);
            assert.ok(ends[0].samples > 0, "queued utterance contains actual fixture PCM");
        } else {
            await settled(() => logs().some(row => row.abort),
                () => server.requests.length > before,
                "cancelled loading utterance abort reaches the same child");
            assert.equal(s().conversation.kind, ending === "stop" ? "active" : "ended");
            if (ending === "stop") assert.equal(s().gen, identity.gen, "Stop keeps the conversation identity");
            assert.equal(s().turn.kind, "none");
            assert.equal(server.requests.length, before, "ready does not replay cancelled Talk");
        }
        assert.equal(starts().length, 1, "loading Talk starts no second child");
        tryPassed = true;
    } finally {
        child.stdin.end();
        if (!tryPassed && !childDone) child.kill("SIGKILL");
        const timer = setTimeout(() => child.kill("SIGKILL"), OBSERVE_MS);
        try {
            const [code, signal] = await closed;
            if (tryPassed) {
                assert.equal(signal, null);
                assert.equal(code, 0, error);
            }
        }
        finally {
            clearTimeout(timer); server.closeAll();
            for (const file of ["no-devices", "capture-silent"]) fs.rmSync(path.join(process.env.HOME, file), { force: true });
        }
    }
}

async function cases(kit, server, only = null, mutation = false) {
    const Protocol = load(path.join(kit.folder, "JarvisProtocol.js"));
    const run = async (name, check, options) => {
        if (only !== null && only !== name) return;
        Fixture.reset(options?.fixture);
        server.replies.length = 0;
        const w = rig(kit, server, { ...options, mutation });
        try { await check(w); } finally {
            await w.close();
            await dropConnections(server);
        }
    };

    const failoverAccounts = (primary = "llama-server") => ({ secrets: null, choose(id) {
        if (id === "refused") return { kind: "refused", cause: "signed-out" };
        if (id === "fixture-account") return { kind: "accepted", account: { id, provider: primary, label: "primary",
            source: { kind: "local", origin: "http://127.0.0.1:8080" }, model: "primary-model" } };
        return { kind: "accepted", account: { id, provider: "ollama", label: "backup",
            source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model: "backup-model" } };
    } });

    for (const [name, behavior] of [
        ["wire-401", { kind: "status", status: 401 }],
        ["wire-402", { kind: "status", status: 402 }],
        ["wire-403", { kind: "status", status: 403 }],
        ["wire-408", { kind: "status", status: 408 }],
        ["wire-429", { kind: "status", status: 429 }],
        ["wire-500", { kind: "status", status: 500 }],
        ["wire-503", { kind: "status", status: 503 }],
        ["wire-504", { kind: "status", status: 504 }],
        ["wire-529", { kind: "status", status: 529 }]
    ]) await run("failover-" + name, async w => {
        const primary = statusBrain(8080, behavior);
        await primary.ready;
        try {
            const before = await say(w, utterance("Try the backup."));
            server.replies.push(text("Backup answered."));
            const body = await requested(w, before + 1, "backup receives the refused request after " + name);
            assert.deepEqual(user(body), ["Try the backup."]);
            await until(() => w.s().turn.kind === "none", "backup answer finishes");
            await playOut(w);
            await w.observed(() => control.spoken.length >= 2, "failover line and backup answer are spoken");
            const line = control.spoken.find(sentence => sentence.includes("not answering"));
            assert.equal(line, "llama-server primary-model is not answering, so I am continuing on Ollama backup-model. It has not heard what we said before.");
            assert.equal(primary.requests.length, 1, "primary was opened once");
            assert.equal(w.s().fault.kind, "none");
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    for (const [name, behavior] of [
        ["model-refusal", { kind: "refusal" }],
        ["content-filter", { kind: "content-filter" }]
    ]) await run("failover-control-" + name, async w => {
        const primary = statusBrain(8080, behavior);
        await primary.ready;
        try {
            const before = await say(w, utterance("Do not switch."));
            await until(() => w.s().fault.kind === "error", "non-failover refusal ends the turn");
            assert.equal(server.requests.length, before, "backup was not opened");
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    await run("failover-skips-refused-entry", async w => {
        const primary = statusBrain(8080, [{ kind: "status", status: 403 }, { kind: "status", status: 403 }]);
        await primary.ready;
        try {
            const before = await say(w, utterance("Skip bad backup."));
            server.replies.push(text("Usable backup."));
            const body = await requested(w, before + 1, "usable backup receives request");
            assert.deepEqual(user(body), ["Skip bad backup."]);
            await until(() => w.s().turn.kind === "none", "usable backup answer finishes");
            await playOut(w);
            const line = control.spoken.find(sentence => sentence.includes("not answering"));
            assert.equal(line, "llama-server primary-model is not answering, so I am continuing on Ollama backup-model. It has not heard what we said before.");
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [
        { name: "refused", brain: "refused", model: "nope" },
        { name: "backup", brain: "backup", model: "backup-model" }
    ] });

    await run("failover-list-used-up", async w => {
        const primary = statusBrain(8080, { kind: "status", status: 403 });
        await primary.ready;
        try {
            await say(w, utterance("No backup."));
            await until(() => w.s().fault.kind === "error", "last failover cause ends the turn");
            assert.equal(w.s().fault.reason, "brain=forbidden status=403");
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [] });

    const sameAccountBase = failoverAccounts();
    const sameAccountFirst = { accounts: { ...sameAccountBase, choose(id, model) {
        const choice = sameAccountBase.choose(id);
        if (id === "fixture-account" && model === "other-model") choice.account.model = model;
        return choice;
    } }, fallbacks: [
        { name: "same account", brain: "fixture-account", model: "other-model" },
        { name: "distinct account", brain: "backup", model: "backup-model" }
    ] };

    await run("failover-skips-failed-account", async w => {
        const primary = statusBrain(8080, { kind: "status", status: 401 });
        await primary.ready;
        try {
            const before = await say(w, utterance("Use a different account."));
            server.replies.push(text("Backup answered."));
            const body = await requested(w, before + 1, "the distinct account gets the request");
            assert.deepEqual(user(body), ["Use a different account."]);
            assert.equal(primary.requests.length, 1, "a different model does not retry failed authentication");
        } finally { await primary.close(); }
    }, sameAccountFirst);

    await run("failover-retries-model-after-429", async w => {
        const primary = statusBrain(8080, [{ kind: "status", status: 429 },
            { kind: "frames", frames: text("The other model answered.") }]);
        await primary.ready;
        try {
            const before = await say(w, utterance("Try a different model."));
            await until(() => primary.requests.length === 2, "the next model on the account gets the request");
            await until(() => w.s().turn.kind === "none", "the next model finishes");
            assert.equal(w.s().fault.kind, "none");
            assert.equal(w.engine.answering(), "llama-server other-model");
            assert.equal(server.requests.length, before, "no switch to an unrelated account");
        } finally { await primary.close(); }
    }, sameAccountFirst);

    await run("failover-stays-on-backup", async w => {
        const primary = statusBrain(8080, { kind: "status", status: 403 });
        await primary.ready;
        try {
            let before = await say(w, utterance("First."));
            server.replies.push(text("Backup first."));
            await requested(w, before + 1, "first backup request");
            await until(() => w.s().turn.kind === "none", "first turn ends");
            await playOut(w);
            before = await say(w, utterance("Second."));
            server.replies.push(text("Backup second."));
            const body = await requested(w, before + 1, "second turn stays on backup");
            assert.deepEqual(user(body).slice(-1), ["Second."]);
            await until(() => w.s().turn.kind === "none", "second turn ends");
            await playOut(w);
            assert.equal(primary.requests.length, 1, "primary is not retried in the same conversation");
            w.runner.dispatch({ type: "close" });
            await until(() => w.s().conversation.kind === "ended", "conversation ends");
            before = await say(w, utterance("New."));
            server.replies.push(text("Backup new."));
            await requested(w, before + 1, "the fresh conversation falls back after trying its primary");
            assert.equal(primary.requests.length, 2);
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    await run("failover-after-tool-asks-repeat", async w => {
        const held = gate();
        const primary = statusBrain(8080, { kind: "status", status: 403, wait: held.wait });
        await primary.ready;
        const first = await say(w, utterance("Use the tool."));
        try {
            await until(() => primary.requests.length === 1, "primary request starts");
            const routed = w.router.route({ kind: "tool-call", id: "wire-call", tool: "windows.focus", arguments: { window: "0x1f" } },
                { gen: w.s().gen, op: w.s().turn.op });
            assert.notEqual(routed.kind, "refuse", "tool route is accepted");
            held.open();
            await until(() => w.s().turn.kind === "none", "tool failover line ends the turn");
            await playOut(w);
            await w.observed(() => control.spoken.length >= 1, "repeat line is spoken");
            const line = control.spoken.find(sentence => sentence.includes("Please say"));
            assert.equal(line, "llama-server primary-model is not answering, so I am continuing on Ollama backup-model. It has not heard what we said before. Please say your request again.");
            assert.equal(server.requests.length, first, "request is not resent after a tool ran");
            const next = await say(w, utterance("Different question."));
            server.replies.push(text("Backup answer."));
            assert.deepEqual(user(await requested(w, next + 1, "the backup's first turn")), ["Different question."]);
            await until(() => w.s().turn.kind === "none", "the backup answers");
            await playOut(w);
            w.configure({ ...w.s().settings, brain: "backup", fallbacks: [] });
            assert.match(await afterClose(w), /Different question\..*Backup answer\..*And next\?/s);
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    for (const [name, request, options] of [
        ["failover-after-bridge-call-asks-repeat", { kind: "tool-call", id: "bridge-call", tool: "windows.focus", arguments: { window: "0x1f" } }, {}],
        ["failover-after-harness-approval-asks-repeat", { kind: "approval", id: "harness-approval", tool: "harness.files",
            arguments: { write: [path.join(process.env.HOME, "workspace-file")], move: [], remove: [], diff: "fixture" } }, { actionApproval: true }]
    ]) await run(name, async w => {
        const held = gate();
        const primary = statusBrain(8080, { kind: "status", status: 429, wait: held.wait });
        await primary.ready;
        try {
            const before = await say(w, utterance("Run once."));
            await until(() => primary.requests.length === 1, "primary request starts");
            const routed = w.router.route(request, { gen: w.s().gen, op: w.s().turn.op });
            assert.notEqual(routed.kind, "refuse", "action route is accepted: " + JSON.stringify(routed));
            held.open();
            await until(() => w.s().turn.kind === "none", "failover repeat line ends the turn");
            await playOut(w);
            const line = control.spoken.find(sentence => sentence.includes("Please say"));
            assert.equal(line, "llama-server primary-model is not answering, so I am continuing on Ollama backup-model. It has not heard what we said before. Please say your request again.");
            assert.equal(server.requests.length, before, "backup does not receive a request after a routed action");
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }], ...options });

    // A reply the provider filtered: a permanent cause, which no restart
    // takes, so Session keeps today's fault whatever its restart rule.
    const filtered = [Frames.delta({ role: "assistant", content: "" }), Frames.delta({}, "content_filter"), "[DONE]"];
    const ended = w => w.s().conversation.kind === "ended" && w.s().brain.kind === "closed";

    function observeBrainDisposal(check) {
        return async w => {
            const wire = require(path.join(kit.folder, "backend/OpenAIChat.js"));
            const create = wire.create;
            let last = null;
            const closed = new Set();
            wire.create = options => {
                const brain = create(options);
                last = brain;
                return { ...brain, close() { closed.add(brain); brain.close(); } };
            };
            try { await check(w, () => closed.has(last)); }
            finally { wire.create = create; }
        };
    }

    // A failed turn ends its conversation with its brain: the next
    // conversation's brain holds none of the faulted one's history (D121),
    // and the fault's row keeps only the cause's head word.
    await run("failed-turn-fresh-brain", observeBrainDisposal(async (w, disposed) => {
        const first = await say(w, utterance("Remember the blue door."));
        server.replies.push(text(""));
        await requested(w, first + 1, "the first request");
        await until(() => w.s().turn.kind === "none", "the first turn completes");
        const second = await say(w, utterance("Which door?"));
        const gen = w.s().gen;
        server.replies.push(filtered);
        await requested(w, second + 1, "the second request");
        await until(() => w.failed.length === 1, "the filtered reply fails the turn");
        assert.deepEqual(w.failed[0], { reason: "brain=finish reason=content-filter", restart: { kind: "none", category: "other" } });
        await until(() => ended(w), "the fault ends the conversation");
        assert.ok(disposed(), "the fault disposes of its native brain before the next Talk");
        const next = await say(w, utterance("Hello again."));
        server.replies.push(text(""));
        const again = user(await requested(w, next + 1, "the next conversation's request")).at(-1);
        assert.match(again, /Remember the blue door\..*Hello again\./s);
        assert.doesNotMatch(again, /Which door/);
        await until(() => w.s().turn.kind === "none", "the fresh brain answers");
        assert.deepEqual(w.failed.length, 1);
        assert.deepEqual(w.rows().filter(row => row.kind === "fault").map(({ time, ...row }) => row),
            [{ kind: "fault", gen, cause: "brain=finish", category: "other", action: "stopped" }]);
        assert.deepEqual(w.auditLines, []);
    }));

    // A turn that used up the failover list leaves the last entry's brain
    // nowhere: the next conversation starts at the plan's first entry.
    await run("failover-exhausted-starts-primary", observeBrainDisposal(async (w, disposed) => {
        const primary = statusBrain(8080, { kind: "status", status: 403 });
        await primary.ready;
        try {
            const before = await say(w, utterance("Try both."));
            server.replies.push(filtered);
            await requested(w, before + 1, "the backup receives the refused request");
            await until(() => w.failed.length === 1, "the backup's refusal fails the turn");
            await until(() => ended(w), "the fault ends the conversation");
            assert.equal(primary.requests.length, 1);
            assert.ok(disposed(), "the exhausted backup closes before the next Talk");
            const next = await say(w, utterance("Again."));
            server.replies.push(text(""));
            await requested(w, next + 1, "the next conversation reaches the backup after the primary refuses");
            assert.equal(primary.requests.length, 2, "the next conversation starts at the primary");
        } finally { await primary.close(); }
    }), { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    // The failover's resent turn is the new brain's first: the engine starts
    // fresh at the history bound before the brain refuses the next turn.
    await run("failover-resend-history-bound", async w => {
        const primary = statusBrain(8080, { kind: "status", status: 403 });
        await primary.ready;
        try {
            let before = await say(w, utterance("turn 1"));
            server.replies.push(text(""));
            assert.deepEqual(user(await requested(w, before + 1, "the backup receives the resent turn")), ["turn 1"]);
            await until(() => w.s().turn.kind === "none", "the resent turn completes");
            await playOut(w);
            for (let index = 2; index <= 40; index++) {
                before = await say(w, utterance("turn " + index));
                server.replies.push(text(""));
                const body = await requested(w, before + 1, "turn " + index);
                assert.equal(user(body).length, index, "the backup's history holds every turn since the failover");
                await until(() => w.s().turn.kind === "none", "turn " + index + " completes");
            }
            const epoch = w.s().history.epoch;
            before = await say(w, utterance("one more"));
            server.replies.push(text(""));
            assert.deepEqual(user(await requested(w, before + 1, "the turn past the bound", () => w.failed.length !== 0)), ["one more"],
                "only the attempted next turn reaches the fresh brain");
            assert.deepEqual(w.failed, [], "the bound leaves no fault");
            assert.deepEqual({ ...w.s().history }, { kind: "reset", epoch: epoch + 1, reason: "turn-limit" });
        } finally { await primary.close(); }
    }, { accounts: failoverAccounts(), fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });

    // A driver that refuses to create its brain on a conversation's first
    // turn fails that turn; nothing escapes the runner's dispatch.
    await run("first-turn-create-refused", async w => {
        assert.doesNotThrow(() => w.runner.dispatch({ type: "say", text: "Hello." }), "the refusal stays inside the turn");
        await until(() => w.failed.length === 1, "the refusal fails the turn");
        assert.deepEqual(w.failed[0], { reason: "brain=no-key", restart: { kind: "none", category: "setup" } });
        assert.equal(w.s().fault.reason, "brain=no-key");
    }, { accounts: { secrets: null, choose: id => ({ kind: "accepted", account: { id, provider: "openai", label: "keyless",
        source: { kind: "local", origin: "https://api.openai.com" }, model: "fixture-model" } }) } });

    // A transient fault restarts its conversation once, unless its turn did
    // something a second request could repeat: a routed call, or content sent
    // on the user's confirm. A program's exit restarts only a brain that
    // answered before, and a refused connection only a remote brain's.
    async function cutReply(w, words, beforeRequest = async () => {}, whileStreaming = async () => {}) {
        const held = gate();
        const before = await say(w, utterance(words));
        server.replies.push(pause(held));
        await beforeRequest(w);
        await requested(w, before + 1, "the request streams");
        await whileStreaming(w);
        held.open();
    }
    async function confirmRelease(w) {
        await w.observed(() => w.s().approval.kind === "held", "the clipboard text waits for consent");
        const held = w.s().approval;
        w.runner.dispatch({ type: "shown", gen: held.gen, op: held.op, id: held.id });
        w.advanceRunner(1000);
        w.runner.dispatch({ type: "confirm", gen: held.gen, id: held.id, digest: held.digest, source: "button" });
    }
    const remoteVoice = { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } };
    for (const routed of [false, true]) await run("restart-deadline-" + (routed ? "routed" : "clean"), async w => {
        const held = gate();
        try {
            const before = await say(w, utterance("Focus the editor."));
            server.replies.push(pause(held));
            await requested(w, before + 1, "the request remains active at its deadline");
            if (routed) {
                const result = w.router.route({ kind: "tool-call", id: "deadline-call", tool: "windows.focus", arguments: { window: "0x1f" } },
                    { gen: w.s().gen, op: w.s().turn.op });
                assert.notEqual(result.kind, "refuse");
                await until(() => w.executions.length === 1, "the routed call has acted before the deadline");
            }
            w.advanceRunner(w.s().turn.deadline - w.runnerNow());
            assert.equal(w.s().restart.kind, routed ? "none" : "restarted", "Session consumes the engine's real side-effect facts");
            assert.equal(w.s().fault.kind, routed ? "error" : "none");
            assert.deepEqual(w.rows().filter(row => row.kind === "fault").map(row => [row.cause, row.category, row.action]),
                [["session=thinking-timeout", "slow", routed ? "stopped" : "restarted"]]);
        } finally { held.open(); }
    });
    for (const [name, turns, reason, restart, category, options] of [
        ["restart-after-cut-reply", w => cutReply(w, "Focus the editor."), "brain=stream-truncated", "restart", "reply-cut"],
        ["restart-none-after-tool", w => cutReply(w, "Focus the editor.", undefined, async () => {
            const routed = w.router.route({ kind: "tool-call", id: "wire-call", tool: "windows.focus", arguments: { window: "0x1f" } },
                { gen: w.s().gen, op: w.s().turn.op });
            assert.notEqual(routed.kind, "refuse", "the tool route is accepted");
            await until(() => w.executions.length === 1, "the call runs");
        }), "brain=stream-truncated", "none", "reply-cut"],
        // The brain's second turn ends as a harness program's exit does.
        ["restart-after-answered-exit", async w => {
            const Wire = require(path.join(kit.folder, "backend/OpenAIChat.js"));
            const create = Wire.create;
            Wire.create = options => {
                const brain = create(options);
                let sends = 0;
                return { ...brain, send(request, grants) {
                    const reply = brain.send(request, grants);
                    if (++sends === 1) return reply;
                    return { release: reply.release, events: (async function* () {
                        await reply.events.return();
                        throw new Error("jarvis: brain=harness-exit code=1");
                    })() };
                } };
            };
            try {
                const first = await say(w, utterance("Hello."));
                server.replies.push(text("Hello there."));
                await requested(w, first + 1, "the first turn's request");
                await until(() => w.s().turn.kind === "none", "the brain answers the first turn");
                await playOut(w);
                await say(w, utterance("Again."));
                await until(() => w.failed.length === 1, "the program's exit fails the second turn");
            } finally { Wire.create = create; }
        }, "brain=harness-exit code=1", "restart", "app-stopped"],
        ["restart-none-loopback-request", async w => {
            const primary = statusBrain(8080, { kind: "reset" });
            await primary.ready;
            try {
                await say(w, utterance("Focus the editor."));
                await until(() => w.failed.length === 1, "the closed connection fails the turn");
                assert.equal(primary.requests.length, 1, "the loopback brain received the request");
            } finally { await primary.close(); }
        }, "net=request", "none", "connection", { accounts: failoverAccounts(), fallbacks: [] }]
    ]) await run(name, async w => {
        await turns(w);
        await until(() => w.failed.length === 1, "the fault fails the turn");
        assert.deepEqual(w.failed[0], { reason, restart: { kind: restart, category } });
    }, options);

    await run("feedback-start", async w => {
        control.utterances.push(utterance(""));
        w.runner.dispatch({ type: "voice-mute-toggle" });
        w.runner.dispatch({ type: "talk-down" });
        const owner = w.s().playback;
        assert.equal(owner.kind, "feedback");
        await until(() => w.writes.length !== 0, "the start sound reaches the stand-in player");
        assert.equal(w.s().capture.kind, "closed", "no microphone overlaps the start sound");
        assert.equal(control.frames, 0);
        assert.equal(w.writes.some(write => write.pcm.some(byte => byte !== 0)), true, "the start sound stays audible with voice mute on");
        w.runner.dispatch({ type: "stop" });
        assert.equal(w.s().playback.op, owner.op, "Stop leaves a startup cue alone");
        await playOut(w);
        assert.equal(w.audio.lastPlayback.writtenFrames, 3600, "the whole start sound is played");
        assert.equal(w.audio.lastPlayback.heardText, "", "a local sound is not assistant words");
        assert.deepEqual(w.captions, []);
        assert.deepEqual(control.spoken, [], "no cue text reaches the speech provider");
        await until(() => w.s().capture.kind === "open", "capture opens after the cue");
        w.runner.dispatch({ type: "close" });
        w.runner.dispatch({ type: "played", gen: owner.gen, op: owner.op });
        assert.notEqual(w.s().capture.kind, "open", "a late completion cannot reopen the closed call");
    }, { sounds: true, holdToTalk: false });

    for (const trigger of ["close", "lock", "settings"]) {
        await run("feedback-stop-" + trigger, async w => {
            w.runner.dispatch({ type: "talk-down" });
            const owner = w.s().playback;
            await until(() => w.writes.length !== 0, "the start cue begins");
            if (trigger === "lock") w.runner.dispatch({ type: "snapshot", configured: true, locked: true,
                engine: "chained", settings: w.s().settings });
            else if (trigger === "settings") w.configure({ ...w.s().settings, brain: "changed" });
            else w.runner.dispatch({ type: trigger });
            if (trigger === "close") await playOut(w);
            await until(() => w.s().playback.kind === "idle", "cue teardown is acknowledged");
            w.advanceRunner(1);
            w.runner.dispatch({ type: "played", gen: owner.gen, op: owner.op });
            assert.equal(w.s().capture.kind, "closed");
            assert.equal(w.audio.capture, null);
            assert.equal(control.frames, 0);
            assert.deepEqual(control.spoken, []);
            assert.deepEqual(w.faults, []);
        }, { sounds: true, holdToTalk: false });
    }

    // One spoken exchange with Sounds on: no tone and no filler line plays
    // before or after the answer, however long the brain takes; the
    // answer is all Jarvis says.
    await run("exchange-no-cue", async w => {
        const first = await say(w, utterance("Are you there?"));
        await requested(w, first + 1, "the request starts after the user finishes");
        await until(() => w.s().capture.kind === "closed", "capture closes for the answer");
        await playOut(w);
        const startWrites = w.writes.length;
        w.advanceRunner(5000);
        await advance(w, 6);
        assert.equal(w.s().playback.kind, "idle", "no cue plays while the brain works");
        assert.equal(w.writes.length, startWrites, "nothing reaches the player before the answer");
        server.replies.push(text("Yes I am here."));
        await until(() => w.s().turn.kind === "none", "the brain finishes independently of playback");
        await playOut(w);
        w.advanceRunner(5000);
        await advance(w, 6);
        assert.ok(w.writes.slice(startWrites).every(write => write.pcm.every(byte => byte === 0x11)), "only the answer's voice plays");
        assert.equal(w.audio.lastPlayback.writtenFrames, 4 * Fixture.WORD_FRAMES);
        assert.equal(w.audio.lastPlayback.heardText, "Yes I am", "only aligned assistant words enter heard accounting");
        assert.deepEqual(control.spoken, ["Yes I am here."], "the answer has no filler before it");
        assert.deepEqual(w.faults, []);
        if (only === null) {
            const request = server.requests[first];
            const responseWrite = w.writes.find(write => write.at >= request.firstByteAt && write.pcm.every(byte => byte === 0x11));
            assert.ok(responseWrite, "the provider byte is followed by a real player write");
            assert.equal(control.inputEnds.length, 1, "the utterance's capture input iterator ended");
            assert.ok(control.inputEnds[0] <= control.finalTimes[0] && control.finalTimes[0] <= request.receivedAt,
                "input end, final transcript, and request belong to this utterance in order");
            console.log("diagnostic=jarvis-overhead capture-input-end-to-loopback-request-ms=" +
                (request.receivedAt - control.inputEnds[0]).toFixed(3) + " final-transcript-to-loopback-request-ms=" +
                (request.receivedAt - control.finalTimes[0]).toFixed(3) + " provider-byte-emitted-to-player-pipe-write-ms=" +
                (responseWrite.at - request.firstByteAt).toFixed(3));
        }
    }, { sounds: true });

    // Voice mute silences Jarvis's spoken words only: a voice preview and the
    // stop sound still reach the player, and the reply keeps its written
    // count.
    await run("voice-mute-spoken-only", async w => {
        const kinds = (from, keep = () => true) => [...new Set(w.writes.slice(from).filter(keep).map(write => write.pcm.every(byte => byte === 0) ? "silence"
            : write.pcm.every(byte => byte === 0x11) ? "voice" : "tone"))].sort();
        w.runner.dispatch({ type: "voice-mute-toggle" });
        w.runner.dispatch({ type: "preview", voice: "fixture" });
        await w.observed(() => control.spoken.length === 1, "the preview speaks");
        await playOut(w);
        assert.deepEqual(kinds(0), ["voice"], "a muted preview plays its voice");
        const turnFrom = w.writes.length;
        const first = await say(w, utterance("Are you there?"));
        await requested(w, first + 1, "the request starts after the user finishes");
        await until(() => w.s().capture.kind === "closed", "capture closes for the answer");
        await playOut(w);
        server.replies.push(text("Yes I am here."));
        await until(() => w.s().turn.kind === "none", "the brain finishes independently of playback");
        await playOut(w);
        assert.equal(w.audio.lastPlayback.writtenFrames, 4 * Fixture.WORD_FRAMES, "a muted reply keeps its written count");
        assert.deepEqual(kinds(turnFrom), ["silence"], "only the muted reply writes during a held exchange");
        const reply = w.writes.at(-1).source;
        assert.deepEqual(kinds(turnFrom, write => write.source === reply), ["silence"], "the spoken reply's source is silence");
        const stopFrom = w.writes.length;
        w.runner.dispatch({ type: "close" });
        await playOut(w);
        assert.deepEqual(kinds(stopFrom), ["tone"], "the stop sound stays audible with voice mute on");
        assert.deepEqual(w.faults, []);
    }, { sounds: true });

    // Text that stays silent, as a brain writes before a tool call, is no
    // speech. The trace shows the engine has read the text, since it is
    // written before Speakable reads.
    const silenced = path.join(fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "silenced-")), "brain.jsonl");
    await run("feedback-silenced-text", async w => {
        const first = await say(w, utterance("Hello."));
        await requested(w, first + 1, "the request reaches the server");
        const held = gate();
        server.replies.push(text('<tool_call>{"name": "windows_focus"}</tool_call> Calling `mcp__vgs-jarvis__windows_focus` now. ', { wait: held.wait }));
        await until(() => fs.readFileSync(silenced, "utf8").includes("Calling"), "the engine reads the silenced text");
        await turn();
        assert.deepEqual(control.spoken, [], "none of the silenced text is spoken");
        held.open();
        w.runner.dispatch({ type: "stop" });
    }, { sounds: true, trace: { marker: "1", file: silenced } });

    for (const purpose of ["action", "release"]) await run("voice-approval-" + purpose, async w => {
        const first = await say(w, utterance("Do the fixture."));
        await requested(w, first + 1, "the quiet request starts");
        server.replies.push(calls(purpose === "action"
            ? { id: "call_action", name: "shell_argv", arguments: { argv: ["true"], cwd: w.workspace, network: false } }
            : { id: "call_release", name: "clipboard_read", arguments: {} }));
        await w.observed(() => w.s().approval.kind === "held", "the request asks");
        const h = w.s().approval;
        assert.equal(h.purpose, purpose);
        assert.equal(h.physical, false);
        if (purpose === "release") await playOut(w);
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(1100);
        control.utterances.push(utterance("Yes."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "Talk admits the voice answer after flush");
        assert.equal(w.s().turn.kind, "thinking");
        release(w);
        await requested(w, first + 2, "voice approval continues the same brain turn");
        const writes = w.writes.length;
        server.replies.push(text("Done."));
        await until(() => w.s().turn.kind === "none", "the approved reply completes");
        await playOut(w);
        assert.deepEqual(control.spoken, purpose === "release" ? ["I'm waiting for your permission.", "Done."] : ["Done."]);
        assert.ok(w.writes.slice(writes).some(write => write.pcm.includes(0x11)), "later speech acquires a fresh player");
        assert.equal(w.s().approval.kind, "none");
        assert.deepEqual(w.faults, []);
        await say(w, utterance("Another turn."));
        const body = await requested(w, first + 3, "the next request follows the completed approved reply");
        assert.equal(user(body).at(-1), "Another turn.", "approval line teardown adds no interrupted speech context");
        server.replies.push(text(""));
        await until(() => w.s().turn.kind === "none", "the next request completes");
    }, { sounds: true, actionApproval: purpose === "action", fixture: purpose === "release"
        ? { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] }
        : undefined });

    await run("feedback-off", async w => {
        const first = await say(w, utterance("Hello."));
        await requested(w, first + 1, "a silent request reaches the brain");
        w.advanceRunner(1200);
        assert.deepEqual(w.writes, [], "sounds off starts no feedback playback");
        server.replies.push(text(""));
        await until(() => w.s().turn.kind === "none", "the silent reply finishes");
    });

    await run("spoken-lines", async w => {
        const firstHold = gate(), secondHold = gate();
        const first = await say(w, utterance("Check the Fidelity pages for my balance."));
        server.replies.push(text("<step>Reading the Fidelity pages</step>", { wait: firstHold.wait },
            "<step>Searching records</step>", { wait: secondHold.wait }, "The balance is ready."));
        await requested(w, first + 1, "the long request reaches the brain");
        await w.observed(() => control.spoken.includes("Checking the Fidelity pages."), "the acknowledgement speaks");
        assert.deepEqual([w.s().playback.kind, w.s().playback.cue], ["feedback", "line"],
            "a spoken line closes capture without changing the thinking phase first");
        assert.equal(w.s().turn.kind, "thinking");
        await playOut(w);
        w.advanceRunner(3999);
        assert.equal(control.spoken.includes("Reading the Fidelity pages"), false, "a short request has no progress line");
        w.advanceRunner(1);
        await w.observed(() => control.spoken.includes("Reading the Fidelity pages"), "the threshold speaks the latest step");
        await playOut(w);
        firstHold.open();
        await w.observed(() => control.spoken.includes("Searching records"), "a later step after the threshold speaks at once");
        secondHold.open();
        await until(() => w.s().turn.kind === "none", "the long reply completes");
        await playOut(w);
        assert.deepEqual(control.spoken.filter(line => line === "Reading the Fidelity pages").length, 1, "a progress line is not repeated");
        const releases = w.rows().filter(row => row.kind === "release" && row.decision === "send");
        assert.ok(releases.length >= 3, "acknowledgement and progress lines pass the release path");
    });

    await run("progress-short-request", async w => {
        const stepGate = gate(), answerGate = gate();
        const first = await say(w, utterance("Check the short status."));
        server.replies.push(text({ wait: stepGate.wait }, "<step>Reading short status</step>", { wait: answerGate.wait }, "Done."));
        await requested(w, first + 1, "the short request reaches the brain");
        await w.observed(() => control.spoken.length !== 0, "the acknowledgement speaks");
        await playOut(w);
        w.advanceRunner(1000);
        stepGate.open();
        await turn();
        w.advanceRunner(1999);
        answerGate.open();
        await until(() => w.s().turn.kind === "none", "the short request completes before the progress threshold");
        await playOut(w);
        assert.equal(control.spoken.includes("Reading short status"), false, "a short request has no progress line");
    });

    await run("progress-repeat", async w => {
        const stepA = gate(), repeatA = gate(), stepB = gate(), answer = gate();
        const first = await say(w, utterance("Check the repeated status."));
        server.replies.push(text({ wait: stepA.wait }, "<step>Reading repeated status</step>",
            { wait: repeatA.wait }, "<step>Reading repeated status</step>",
            { wait: stepB.wait }, "<step>Searching later status</step>",
            { wait: answer.wait }, "Done."));
        await requested(w, first + 1, "the repeated request reaches the brain");
        await w.observed(() => control.spoken.length !== 0, "the acknowledgement speaks");
        await playOut(w);
        w.advanceRunner(1000);
        stepA.open();
        await turn();
        w.advanceRunner(3000);
        await w.observed(() => control.spoken.includes("Reading repeated status"), "the first progress line speaks");
        await playOut(w);
        repeatA.open();
        await turn();
        await playOut(w);
        assert.equal(control.spoken.filter(line => line === "Reading repeated status").length, 1,
            "a repeated stated step does not speak twice");
        stepB.open();
        await w.observed(() => control.spoken.includes("Searching later status"), "the changed step speaks once");
        answer.open();
        await until(() => w.s().turn.kind === "none", "the repeated request completes");
        assert.equal(control.spoken.filter(line => line === "Reading repeated status").length, 1);
        assert.equal(control.spoken.filter(line => line === "Searching later status").length, 1);
    });

    // A step change while a line plays neither cuts it nor piles up: the
    // newest step waits alone and plays once the line has played.
    await run("progress-one-waits", async w => {
        const steps = gate(), answer = gate();
        const first = await say(w, utterance("Check the stacked status."));
        server.replies.push(text("<step>Reading stacked status</step>", { wait: steps.wait },
            "<step>Comparing stacked rows</step> <step>Counting stacked totals</step>",
            { wait: answer.wait }, "Done."));
        await requested(w, first + 1, "the stacked request reaches the brain");
        await w.observed(() => control.spoken.length !== 0, "the acknowledgement speaks");
        await playOut(w);
        w.advanceRunner(4000);
        await w.observed(() => control.spoken.includes("Reading stacked status"), "the first progress line speaks");
        steps.open();
        await turn();
        await turn();
        assert.deepEqual(w.s().playback.cue, "line", "the playing line is not cut");
        assert.equal(control.spoken.includes("Comparing stacked rows"), false, "a replaced step never waits");
        assert.equal(control.spoken.includes("Counting stacked totals"), false, "the newest step waits for the line");
        await playOut(w);
        await w.observed(() => control.spoken.includes("Counting stacked totals"), "the one waiting line plays next");
        answer.open();
        await until(() => w.s().turn.kind === "none", "the stacked request completes");
        await playOut(w);
        assert.deepEqual(control.spoken, ["Checking the stacked status.", "Reading stacked status", "Counting stacked totals", "Done."]);
        assert.deepEqual(w.faults, []);
    });

    // A line Session refused while an approval was held leaves no stream:
    // a later step still speaks once the hold is answered.
    await run("progress-after-refused-line", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push([...text("<step>Reading the clipboard</step>").slice(0, 2),
            ...calls({ id: "call_1", name: "clipboard_read", arguments: {} }).slice(1)]);
        await w.observed(() => w.s().approval.kind === "held", "clipboard release is held");
        const h = w.s().approval;
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(4000);
        await turn();
        assert.equal(control.spoken.includes("Reading the clipboard"), false, "no line plays over a held approval");
        assert.deepEqual([w.s().playback.kind, w.s().playback.cue], ["feedback", "line"], "the card does not cut the line that plays");
        await playOut(w);
        assert.equal(w.audio.lastPlayback.writtenFrames, 5 * Fixture.WORD_FRAMES, "the waiting line plays to its end beside the card");
        assert.deepEqual(control.spoken, ["Reading your clipboard.", "I'm waiting for your permission."]);
        assert.equal(w.s().approval.kind, "held", "the card waits");
        w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
        await w.observed(() => w.s().approval.kind === "none", "the clipboard hold releases");
        const held = gate();
        server.replies.push(text("<step>Comparing the clipboard</step>", { wait: held.wait }, "Done."));
        await requested(w, first + 2, "the granted result reaches the brain");
        await w.observed(() => control.spoken.includes("Comparing the clipboard"), "a later step speaks after the hold");
        held.open();
        await until(() => w.s().turn.kind === "none", "the turn completes");
        assert.deepEqual(w.faults, []);
    }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    // Always allow on a release card: a Yes with the box checked saves the
    // key once its row is audited; a later conversation sends to the same
    // recipients with no card and a row that names the key; removing the
    // key asks again. The card's line and the saved one name every receiver.
    const longVoice = "a-voice-service-with-a-long-name-of-its-own";
    await run("release-always-allow", async w => {
        const line = "Send clipboard text to " + longVoice + " and ElevenLabs";
        const ask = async (before, label) => {
            await say(w, utterance("Read my clipboard."));
            server.replies.push(calls({ id: "call_" + label, name: "clipboard_read", arguments: {} }), text(""));
            await requested(w, before + 1, label + " request");
        };
        const close = async () => {
            await until(() => w.s().turn.kind === "none", "the turn completes");
            await playOut(w);
            w.runner.dispatch({ type: "close" });
            await until(() => w.s().conversation.kind === "ended" && w.s().brain.kind === "closed", "the conversation closes");
        };
        await ask(server.requests.length, "first");
        await w.observed(() => w.s().approval.kind === "held", "the first release asks");
        const h = w.s().approval;
        assert.equal(h.grantable, true, "the card offers Always allow");
        assert.equal(h.label, line, "the card names what the key covers and every receiver");
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(1000);
        w.runner.dispatch({ type: "always", gen: h.gen, id: h.id, digest: h.digest, always: true });
        w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
        await w.observed(() => w.saved.length === 1, "the Yes with Always allow saves the key");
        const key = "release:clipboard:recipient=" + longVoice + "|fixture|http%3A//192.0.2.1%3A9:recipient=elevenlabs|fixture|http%3A//192.0.2.2%3A9";
        assert.deepEqual(w.saved[0].grant, key, "the key names the label and the recipients");
        assert.equal(w.saved[0].label, line, "the Settings row names the same");
        await close();
        w.configure({ ...w.s().settings, alwaysAllow: w.saved.slice() });
        const asks = w.rows().filter(row => row.kind === "release" && row.decision === "ask").length;
        await ask(server.requests.length, "standing");
        await until(() => w.s().turn.kind === "none", "the standing release sends with no card");
        assert.equal(w.rows().filter(row => row.kind === "release" && row.decision === "ask").length, asks, "no card");
        assert.ok(w.rows().some(row => row.kind === "release" && row.decision === "send"
            && JSON.stringify(row.standing) === JSON.stringify(["release:clipboard"])), "the audit names the saved key's kind alone");
        await close();
        w.configure({ ...w.s().settings, alwaysAllow: [] });
        // The retained clipboard history, or the call's own result, asks
        // again.
        const before = server.requests.length;
        server.replies.push(calls({ id: "call_removed", name: "clipboard_read", arguments: {} }), text(""));
        await say(w, utterance("Read my clipboard."));
        await until(() => w.s().approval.kind === "held" || w.s().turn.kind === "none" && server.requests.length > before,
            "the removed key's request settles");
        assert.equal(w.s().approval.kind, "held", "a removed key asks again");
    }, { fixture: { recipients: [{ kind: "network", provider: longVoice, account: "fixture", origin: "http://192.0.2.1:9" },
        { kind: "network", provider: "elevenlabs", account: "fixture", origin: "http://192.0.2.2:9" }] } });

    await run("history-resume-release", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({ id: "retained_clipboard", name: "clipboard_read", arguments: {} }), text("Clipboard words."));
        async function grant() {
            await w.observed(() => w.s().approval.kind === "held", "retained content waits for consent");
            const held = w.s().approval;
            w.runner.dispatch({ type: "shown", gen: held.gen, op: held.op, id: held.id });
            w.advanceRunner(1000);
            w.runner.dispatch({ type: "confirm", gen: held.gen, id: held.id, digest: held.digest, source: "button" });
        }
        await grant();
        await requested(w, first + 2, "the originally granted result");
        await until(() => w.s().turn.kind === "none", "first request completes");
        await playOut(w);
        const epoch = w.s().history.epoch;
        w.advanceRunner(w.s().quiet.deadline - w.runnerNow());
        await until(() => w.s().brain.kind === "closed", "quiet expiry settles");
        const before = await say(w, utterance("What did the clipboard say?"));
        server.replies.push(calls({ id: "new_clipboard", name: "clipboard_read", arguments: {} }), text(""));
        const body = await requested(w, before + 1, "the new question reaches the fresh brain",
            () => w.s().approval.kind === "held");
        assert.equal(w.s().history.epoch, epoch + 1);
        assert.match(user(body).at(-1), /Read my clipboard/);
        assert.doesNotMatch(JSON.stringify(body), /clipboard words|retained_clipboard/i);
        await w.observed(() => w.s().approval.kind === "held", "a new read needs its own consent");
        assert.equal(server.requests.length, before + 1);
        await grant();
        await requested(w, before + 2, "newly granted content reaches the brain");
    }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    // Talk while a reply waits behind a line: the line is cut and the reply
    // was heard not at all, which the brain's next request says.
    await run("line-held-reply-interrupt", async w => {
        const first = await say(w, utterance("Show me the windows."));
        await requested(w, first + 1, "the request starts");
        await w.observed(() => control.spoken.includes("Showing the windows."), "the acknowledgement speaks");
        await feeding(w, 2 * Fixture.WORD_FRAMES);
        await advance(w, 6);
        server.replies.push(text("Hello there."));
        await until(() => w.s().turn.kind === "none" && w.s().playback.reply?.kind === "waiting", "the reply waits behind the line");
        control.utterances.push(utterance("Enough."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "Talk cuts the line and opens capture");
        release(w);
        server.replies.push(text(""));
        const body = await requested(w, first + 2, "the request after the interruption");
        assert.deepEqual(user(body), ["Show me the windows.", INTERRUPTED + "\n\nEnough."], "the held reply was heard not at all");
        assert.deepEqual(w.faults, []);
    });

    // Each user turn carries this computer's clock, so a time question
    // needs no command the user must confirm (VGS-2861).
    const clockAt = new Date(Date.UTC(2026, 11, 8, 7, 45));
    await run("clock-item", async w => {
        const first = await say(w, utterance("What time is it?"));
        server.replies.push(text("It is a quarter to eight."));
        const body = await requested(w, first + 1, "the request reaches the brain");
        const line = kit.Engine.clockLine(clockAt);
        assert.match(line, /^\[clock\] It is (?:Monday, December 7|Tuesday, December 8), 2026.* on this computer\.$/,
            "the clock line names the day, date and time");
        assert.deepEqual(user(body), [line + "\n\nWhat time is it?"], "the turn carries the clock before the words");
        assert.deepEqual(w.faults, []);
    }, { localTime: () => clockAt });

    await run("spoken-lines-secret", async w => {
        const held = gate();
        const first = await say(w, utterance("Check sk-abcdefghijklmnopqrstu."));
        server.replies.push(text({ wait: held.wait }, "<step>Reading sk-abcdefghijklmnopqrstu</step>", "Done."));
        await requested(w, first + 1, "the secret request reaches the brain");
        w.advanceRunner(4000);
        held.open();
        await until(() => w.s().turn.kind === "none", "the secret-line turn completes");
        await playOut(w);
        assert.deepEqual(control.spoken, ["Done."], "a secret transcript and its progress line are never said");
    });

    await run("line-interrupt", async w => {
        const first = await say(w, utterance("Show me the windows."));
        await requested(w, first + 1, "the first request starts");
        await w.observed(() => control.spoken.includes("Showing the windows."), "the acknowledgement line enters Audio");
        control.utterances.push(utterance("Enough."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "interruption flushes cue playback before capture");
        release(w);
        server.replies.push(text(""));
        const body = await requested(w, first + 2, "the interrupted cue's next request");
        assert.deepEqual(user(body), ["Show me the windows.", INTERRUPTED + "\n\nEnough."], "no line becomes assistant heard context");
        assert.deepEqual(control.spoken, ["Showing the windows."]);
        assert.deepEqual(w.faults, []);
    }, { sounds: true });

    // The home folder's text follows the shipped guidance in the brain's
    // instructions and is read again when a new brain starts. A
    // text that outgrew its budget since the setup answer reaches the brain
    // whole and fails no turn; a skill set that outgrew its entry bound fails
    // that turn with its cause, and no request leaves without the whole
    // persona.
    const homeFolder = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "home-"));
    for (const set of [".agents/skills/jarvis", "skills/alpha", "memory"]) fs.mkdirSync(path.join(homeFolder, set), { recursive: true });
    fs.writeFileSync(path.join(homeFolder, "memory/MEMORY.md"), "");
    fs.writeFileSync(path.join(homeFolder, ".agents/skills/jarvis/SKILL.md"), "# Jarvis\n");
    fs.writeFileSync(path.join(homeFolder, ".agents/skills/jarvis/persona.md"), "# Persona\n");
    fs.writeFileSync(path.join(homeFolder, "skills/alpha/SKILL.md"), "---\njarvis-voice: true\n---\n# Alpha skill\n");
    fs.writeFileSync(path.join(homeFolder, "AGENTS.md"), "HOME-MARKER-ONE\n");
    // The home's reply choices as the daemon last read them (Replies.js),
    // null before a reading: a brain that starts after a change follows it.
    let replyChoices = null;
    await run("home-text", async w => {
        // One whole exchange, then the conversation's end: the system text its first request carried.
        const exchange = async words => {
            const before = await say(w, utterance(words));
            const body = await requested(w, before + 1, words + ": the request reaches the server");
            server.replies.push(text("Ok."));
            await until(() => w.s().turn.kind === "none", words + ": the reply completes");
            await playOut(w);
            w.runner.dispatch({ type: "close" });
            await until(() => w.s().conversation.kind === "ended" && w.s().playback.kind === "idle", words + ": the conversation ends");
            assert.equal(body.messages[0].role, "system");
            return body.messages[0].content;
        };
        const first = await exchange("Hello.");
        assert.deepEqual(["HOME-MARKER-ONE", "- own/alpha: Alpha skill"].map(line => first.includes(line)), [true, true]);
        assert.equal(first.includes("reply choices"), false, "no reading yet sends no reply choices");
        fs.writeFileSync(path.join(homeFolder, "AGENTS.md"), "HOME-MARKER-TWO\n");
        replyChoices = { technical: "on", style: "fun" };
        const reopened = await exchange("Again.");
        assert.deepEqual([reopened.includes("HOME-MARKER-ONE"), reopened.includes("HOME-MARKER-TWO")], [false, true],
            "a new call reads the updated instructions");
        assert.equal(reopened.includes("Technical on, Style fun."), true, "a new call follows the home's reply choices");
        w.runner.dispatch({ type: "new-conversation" });
        const next = await exchange("Start over.");
        assert.deepEqual([next.includes("HOME-MARKER-ONE"), next.includes("HOME-MARKER-TWO")], [false, true], "the last edit is the one a brain gets");
        fs.writeFileSync(path.join(homeFolder, "AGENTS.md"), "x".repeat(8193));
        fs.writeFileSync(path.join(homeFolder, "memory/MEMORY.md"), "m".repeat(4097));
        w.runner.dispatch({ type: "new-conversation" });
        const over = await exchange("Once more.");
        assert.deepEqual([over.includes("x".repeat(8193)), over.includes("m".repeat(4097))], [true, true], "texts over their budget reach the brain whole");
        assert.equal(w.s().fault.kind, "none", "a text over its budget fails no turn");
        for (let index = 0; index < 257; index++) {
            const folder = path.join(homeFolder, "skills/s" + index);
            fs.mkdirSync(folder);
            fs.writeFileSync(path.join(folder, "SKILL.md"), "# S\n");
        }
        w.runner.dispatch({ type: "new-conversation" });
        const fourth = await say(w, utterance("And again."));
        await settled(() => w.s().fault.kind !== "none", () => w.server.requests.length > fourth, "the overfull skill set fails the turn");
        assert.equal(w.s().fault.reason, "guidance=home-skills-too-large");
        assert.equal(w.server.requests.length, fourth, "no request leaves without the whole persona");
    }, { home: () => ({ kind: "ready", path: homeFolder }), replies: () => replyChoices });

    // Partials draw; the final alone reaches the brain. Brain text reaches
    // speech only through Speakable, and a played reply adds no context.
    await run("turn-loop", async w => {
        const first = await say(w, utterance("What time is it?", ["what", "what time"]));
        const body = await requested(w, first + 1, "the final transcript reaches the brain");
        assert.deepEqual(w.partials, ["what", "what time"], "partials reach Session in revision order");
        assert.deepEqual(user(body), ["What time is it?"]);
        assert.equal(body.messages[0].role, "system");
        assert.ok(Array.isArray(body.tools), "router offers reach the brain as a tool list");
        assert.ok(body.tools.some(tool => tool.function.name === "windows_focus"), "router offers reach the brain");
        server.replies.push(text("It is **noon**. ", "Anything else?"));
        await until(() => w.s().turn.kind === "none", "the reply reaches speech");
        await playOut(w);
        assert.deepEqual(control.spoken, ["It is noon.", "Anything else?"], "only Speakable sentences reach speech");
        assert.equal(w.audio.lastPlayback.writtenFrames, (3 + 2) * Fixture.WORD_FRAMES, "every sentence's PCM played");
        const second = await say(w, utterance("Thanks."));
        server.replies.push(text(""));
        const next = await requested(w, second + 1, "the second turn");
        assert.deepEqual(next.messages.slice(1).map(message => [message.role, message.content]), [
            ["user", "What time is it?"], ["assistant", "It is **noon**. Anything else?"], ["user", "Thanks."]],
        "a fully played reply adds no heard context");
        await until(() => w.s().turn.kind === "none", "the empty reply completes");
        const gen = w.s().gen;
        assert.deepEqual(w.captions.filter(row => row[1] === "user").map(row => [row[2], row[4]]),
            [["final", "What time is it?"], ["final", "Thanks."]], "user finals replace the drafts and reach the shell");
        assert.ok(control.detections.length > 0 && control.detections.every(value => value === false), "hold does not detect a turn end");
        assert.deepEqual(assistantCaptions(w), [[gen, "assistant", "partial", 1, "It is noon."],
            [gen, "assistant", "partial", 2, "It is noon. Anything else?"],
            [gen, "assistant", "final", 3, "It is noon. Anything else?"]],
        "each released sentence grows the reply's caption, final at its end");
        const releases = w.rows().filter(row => row.kind === "release");
        assert.ok(releases.length >= 5 && releases.every(row => row.decision === "send" && row.outcome === "pending"
            && row.effect === "external"), "each utterance, request and sentence is audited before transfer");
        assert.deepEqual([...control.labels], ["speech"], "frames and sentences reach the adapter as labelled items");
    });

    // A test run's trace holds the brain's text as it wrote it, each text
    // event under its turn, while only its sentences reach speech: the one
    // that names a tool does not. Without the marker no file is made.
    for (const marker of ["1", undefined]) {
        const file = path.join(fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "brain-trace-")), "brain.jsonl");
        await run("brain-trace", async w => {
            const first = await say(w, utterance("Read my notes."));
            await requested(w, first + 1, "first request");
            const reply = ["Calling `mcp__vgs-jarvis__files_read` now. ", "Your notes say **noon**."];
            server.replies.push(text(...reply));
            await until(() => w.s().turn.kind === "none", "the reply completes");
            await playOut(w);
            assert.deepEqual(control.spoken.slice(-1), ["Your notes say noon."], "a sentence that names a tool is not spoken");
            assert.equal(control.spoken.some(sentence => sentence.includes("Calling") || sentence.includes("mcp")), false,
                "the tool status line is not spoken");
            if (marker !== "1") {
                assert.equal(fs.existsSync(file), false, "without the test-run marker the path is ignored");
                return;
            }
            const rows = fs.readFileSync(file, "utf8").split("\n").filter(Boolean).map(line => JSON.parse(line));
            assert.equal(rows.map(row => row.text).join(""), reply.join(""), "the trace holds the text as the brain wrote it");
            assert.deepEqual([...new Set(rows.map(row => row.gen))], [w.s().gen], "under the conversation's generation");
            assert.equal(new Set(rows.map(row => row.op)).size, 1, "and one turn");
        }, { trace: { marker, file } });
    }

    // Barge-in during speech, after the reply completed: the next request
    // carries exactly the heard prefix, read at the loopback server.
    for (const closed of [false, true]) await run(closed ? "barge-in-close" : "barge-in", async w => {
        const first = await say(w, utterance("What time is it?"));
        await requested(w, first + 1, "first request");
        server.replies.push(text("Hello there. ", "The time is noon."));
        await until(() => w.s().turn.kind === "none", "the reply completes before the interruption");
        await feeding(w, 2 * Fixture.WORD_FRAMES);
        await advance(w, 6);
        assert.equal(w.audio.playback.written, 1440 + 6 * 480, "the paced writer reached the planned count");
        if (closed) {
            w.runner.dispatch({ type: "close" });
            await until(() => w.s().conversation.kind === "ended" && w.s().playback.kind === "idle",
                "ordinary close acknowledges interrupted playback");
        }
        control.utterances.push(utterance("Stop there."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens after the flush");
        assert.equal(w.audio.lastPlayback.heardText, "Hello", "Audio's lower bound covers one word");
        release(w);
        server.replies.push(text("Stopped."));
        const body = await requested(w, first + 2, "the request after barge-in");
        if (closed) {
            assert.equal(user(body).length, 1);
            assert.match(user(body)[0], /What time is it\?.*answer.*Stop there\./s);
            assert.doesNotMatch(user(body)[0], /Hello|noon|interrupted/);
        } else assert.deepEqual(body.messages.slice(1).map(message => [message.role, message.content]), [
            ["user", "What time is it?"], ["assistant", "Hello there. The time is noon."],
            ["user", heardOnly("Hello") + "\n\nStop there."]], "the brain is told exactly the heard prefix");
        assert.deepEqual(control.spoken.slice(0, 2), ["Hello there.", "The time is noon."]);
        await until(() => w.s().turn.kind === "none" && w.s().playback.kind !== "idle", "the answer speaks");
        await playOut(w);
        const third = await say(w, utterance("Next."));
        server.replies.push(text(""));
        const later = await requested(w, third + 1, "the turn after");
        assert.equal(user(later).at(-1), "Next.", "the heard prefix is told once");
    });

    // Barge-in mid-stream: the cancelled turn stays unanswered and its
    // partial reply never enters history; the server sees the stream close.
    await run("barge-in-streaming", async w => {
        const first = await say(w, utterance("Tell me a story."));
        await requested(w, first + 1, "first request");
        const held = gate();
        server.replies.push(text("First part. ", { wait: held.wait }, "Second part."));
        await feeding(w, 2 * Fixture.WORD_FRAMES);
        await advance(w, 6);
        control.utterances.push(utterance("Enough."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens after cancel and flush");
        await server.requests[first].closed;
        held.open();
        release(w);
        server.replies.push(text("Fine."));
        const body = await requested(w, first + 2, "the request after barge-in");
        assert.deepEqual(body.messages.slice(1).map(message => [message.role, message.content]), [
            ["user", "Tell me a story."], ["user", heardOnly("First") + "\n\nEnough."]]);
        assert.equal(w.s().brain.kind, "acquired", "the interrupted conversation keeps its brain");
    });

    // Stop during thinking keeps the conversation and reports no heard audio.
    await run("cancel-thinking", async w => {
        const first = await say(w, utterance("Open the door."));
        await requested(w, first + 1, "first request");
        const held = gate();
        server.replies.push(pause(held));
        const gen = w.s().gen;
        w.runner.dispatch({ type: "stop" });
        await server.requests[first].closed;
        await until(() => w.s().turn.kind === "none" && w.s().playback.kind === "idle", "Stop acknowledges cancellation");
        assert.deepEqual([w.s().conversation.kind, w.s().gen, w.s().cue.kind], ["active", gen, "none"]);
        assert.equal(w.audio.lastPlayback === null || w.audio.lastPlayback.heardText === "", true,
            "no reply audio played before the interruption");
        held.open();
        await say(w, utterance("Never mind."));
        server.replies.push(text("Okay."));
        const body = await requested(w, first + 2, "the request after cancel");
        assert.deepEqual(user(body), ["Open the door.", INTERRUPTED + "\n\nNever mind."], "the brain is told it heard nothing");
    });

    // Stop in the same runner drain precedes the native request's microtask.
    // There is no native reply or history item to describe as unheard.
    await run("cancel-queued", async w => {
        const before = server.requests.length;
        w.runner.dispatch({ type: "say", text: "Unsent request." });
        w.runner.dispatch({ type: "stop" });
        await until(() => quietTurn(w), "queued cancellation and local feedback acknowledge cleanup");
        assert.equal(server.requests.length, before, "the cancelled queued request never leaves");
        server.replies.push(text("Okay."));
        w.runner.dispatch({ type: "say", text: "Current request." });
        const body = await requested(w, before + 1, "the current request after queued cancellation",
            () => w.s().fault.kind === "error");
        assert.deepEqual(user(body), ["Current request."], "an unsent turn supplies no unlabelled heard-prefix item");
    });

    // A tool call goes through the real router to a stand-in executor and
    // returns as one tool-results turn with the local class's restated rule.
    await run("tool-round", async w => {
        const first = await say(w, utterance("Focus the editor."));
        server.replies.push(calls({ id: "call_1", name: "windows_focus", arguments: { window: "0x1f" } }), text("Focused it."));
        const body = await requested(w, first + 2, "the tool-results request");
        await requested(w, first + 1, "first request");
        assert.deepEqual(w.executions.map(call => [call.id, call.args]), [["windows.focus", { window: "0x1f" }]]);
        const after = require(path.join(kit.folder, "backend/Guidance.js")).compose("chained", "local", "").afterToolResult;
        assert.deepEqual(body.messages.slice(-3).map(message => [message.role, message.content]), [
            ["assistant", null], ["tool", "focused 0x1f"], ["system", after]], "the local class restates its rule after results");
        await replyPlays(w, "the final reply speaks");
        await playOut(w);
        assert.deepEqual(control.spoken.slice(-1), ["Focused it."]);
        assert.deepEqual(assistantCaptions(w).map(row => row.slice(2)), [["partial", 1, "Focused it."], ["final", 2, "Focused it."]],
        "a tool round's reply is captioned once, at its end");
        assert.deepEqual(w.faults, []);
    });

    // A request handed to the Jarvis session's mailbox: a completed one is
    // The tool result owns the fixed sentence even when the brain echoes it.
    for (const [end, line] of [
        ["display", "The display could not be read, so the task did not start."],
        ["missing", "Skydive isn’t installed on this computer."],
        ["version", "This computer has the wrong version of Skydive, so set up Skydive again in the Jarvis settings."],
        ["signed-out", "Sign in to Codex to use Skydive."]
    ]) await run("screen-" + end, async w => {
        const first = await say(w, utterance("Answer the open mail."));
        const call = calls({ id: "call_screen", name: "screen_task", arguments: { task: "Answer the open mail.", name: "Answer mail" } });
        server.replies.push([...text(line + " " + line + " ").slice(0, -2), ...call.slice(1)],
            text(line + " " + line + " I can use the browser."));
        await requested(w, first + 2, "the failure reaches the brain");
        await until(() => w.s().turn.kind === "none", "the turn completes");
        await playOut(w);
        assert.deepEqual(control.spoken, [line, "I can use the browser."]);
        assert.equal(assistantCaptions(w).filter(row => row[2] === "final").at(-1)[4], control.spoken.join(" "));
        assert.deepEqual(w.faults, []);
    }, { unready: { end, text: line } });

    const completedScreen = { outcome: "completed", content: 'Skydive finished the task. It reported: "Saved the draft."',
        labels: ["desktop", "screen"], screenTask: { end: "done" } };
    for (const [name, result, answer, expected] of [
        ["silent", completedScreen, "", "Skydive finished the task."],
        ["read-after", completedScreen, "", "Skydive finished the task."],
        ["refined-read", completedScreen, "", "Skydive finished the task."],
        ["muted", completedScreen, "", "Skydive finished the task."],
        ["spoken", completedScreen, "The draft is saved.", "The draft is saved."],
        ["blocked", { outcome: "failed", content: "Skydive could not finish the task.", screenTask: { end: "blocked" } },
            "", "Skydive could not finish the task."],
        ["folder", null, "", "Done."],
        ["stop", completedScreen, "", ""]
    ]) await run("completion-" + name, async w => {
        if (name === "muted") w.runner.dispatch({ type: "voice-mute-toggle" });
        const first = await say(w, utterance("Please finish the requested work."));
        const call = result === null
            ? { id: "folder", name: "files_mkdir", arguments: { path: path.join(w.workspace, "new") } }
            : { id: "screen", name: "screen_task", arguments: { task: "Save the draft.", name: "Save draft" } };
        const end = gate();
        server.replies.push(calls(call));
        const read = name === "read-after" ? { id: "check", name: "windows_list", arguments: {} }
            : name === "refined-read" ? { id: "check", name: "shell_argv", arguments: { argv: ["pwd"], cwd: w.workspace, network: false } }
            : null;
        if (read) server.replies.push(calls(read));
        server.replies.push(name === "stop" ? pause(end) : text(answer));
        // Standard safety admits a new folder without a card.
        if (result !== null) await confirmRelease(w);
        await requested(w, first + (read ? 3 : 2), "the brain receives the result");
        const expectedCalls = [result ? "screen.task" : "files.mkdir"];
        if (read) expectedCalls.push(read.name.replace("_", "."));
        assert.deepEqual(w.executions.map(call => call.id), expectedCalls);
        if (name === "stop") {
            w.runner.dispatch({ type: "stop" });
            end.open();
        }
        await until(() => w.s().turn.kind === "none", "the turn ends");
        await playOut(w);
        assert.deepEqual(control.spoken, name === "muted" || expected === "" ? [] : [expected]);
        assert.deepEqual(assistantCaptions(w).filter(row => row[2] === "final").map(row => row[4]), expected ? [expected] : []);
        assert.deepEqual(w.faults, []);
    }, { screenResult: result, actionApproval: true, filesExecutor: true, checkWindows: name === "read-after" });

    // The executor stands in for Skydive. Exercise the voice turn, approval,
    // audit, reply and history with the same calls a wire brain can batch.
    const location = "The paper size is below the margins.";
    const question = { task: "Show me the paper size.", name: "the paper size" };
    for (const [name, outcome, end, content] of [
        ["done", "completed", "done", location],
        ["blocked", "failed", "blocked", location],
        ["withheld", "completed", "done", "I can’t share what’s on the screen."],
        ["declined", null, null, null]
    ]) await run("show-" + name, async w => {
        const first = await say(w, utterance(question.task));
        const call = { id: "show", name: "screen_show", arguments: question };
        server.replies.push(calls(call, { ...call, id: "again" },
            { id: "act", name: "screen_task", arguments: { task: "Change the paper size.", name: "Change size" } },
            { id: "focus", name: "windows_focus", arguments: { window: "0x1f" } }));
        await w.observed(() => w.s().approval.kind === "held", "the location question waits for consent");
        const card = w.s().approval;
        assert.deepEqual([card.tool, card.verb, card.grantable, card.details], ["screen.show", "Show", false, ""]);
        assert.equal(card.text, "Show the paper size?\nOpenAI sees this screen. Nothing is clicked or typed.\n" + question.task);
        assert.deepEqual(w.executions, []);
        if (outcome === null) {
            server.replies.push(text("I stopped."));
            w.runner.dispatch({ type: "approval-cancel", gen: card.gen, id: card.id });
        } else if (name === "done") {
            w.runner.dispatch({ type: "shown", gen: card.gen, op: card.op, id: card.id });
            w.advanceRunner(1100);
            control.utterances.push(utterance("Yes."));
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.s().capture.kind === "open", "the show card admits spoken consent");
            release(w);
        } else await confirmRelease(w);
        await until(() => w.s().turn.kind === "none", "the location question ends with one card");
        assert.deepEqual(w.executions, outcome === null ? [] : [{ id: "screen.show", args: question }]);
        assert.equal(server.requests.length, first + (outcome === null ? 2 : 1));
        if (outcome !== null) assert.equal(w.s().playback.source, card.brain);
        await playOut(w);
        assert.deepEqual(control.spoken, [content ?? "I stopped."]);
        assert.deepEqual(assistantCaptions(w).filter(row => row[2] === "final").map(row => row[4]), control.spoken);
        const actions = w.rows().filter(row => row.kind === "action");
        assert.equal(actions.filter(row => row.outcome === "pending").length, outcome === null ? 1 : 2);
        assert.deepEqual(actions.filter(row => row.refusal === "turn-limit").map(row => row.tool),
            ["screen.show", "screen.task", "windows.focus"]);
        assert.deepEqual(actions.filter(row => row.screenTask).map(row => row.screenTask), end ? [{ end }] : []);
        assert.ok(!JSON.stringify(actions).includes(location));
        if (name === "done") {
            assert.equal(actions.find(row => row.screenTask).confirmed, "voice");
            assert.ok(control.labels.has("screen"), "the explanation keeps the screen label through speech");
            await say(w, utterance("Thank you."));
            const body = await requested(w, first + 2, "the turn after a show retains its tool result");
            assert.equal(body.messages.find(message => message.role === "tool").content, location);
            server.replies.push(text(""));
            await until(() => w.s().turn.kind === "none", "the new turn ends");
        }
        assert.deepEqual(w.faults, []);
    }, { screenResult: { outcome, content, screenTask: { end }, ...(content === location ? { labels: ["desktop", "screen"] } : {}) } });

    await run("show-audit-refusal", async w => {
        const first = await say(w, utterance(question.task));
        server.replies.push(calls({ id: "show", name: "screen_show", arguments: question }));
        await confirmRelease(w);
        await until(() => w.s().fault.kind === "error", "the refused audit ends the turn");
        assert.equal(w.s().fault.reason, "engine=audit-write");
        assert.deepEqual(w.held, [{ id: "screen.show", args: question }], "the executor clears its marks");
        assert.equal(server.requests.length, first + 1);
        assert.deepEqual(control.spoken, []);
        assert.deepEqual(assistantCaptions(w), []);
    }, { loseScreenAudit: true, screenResult: { outcome: "completed", content: location, labels: ["desktop", "screen"], screenTask: { end: "done" } } });

    await run("screen-setup-answer", async w => {
        await say(w, utterance("How do I use Skydive?"));
        server.replies.push(text("Sign in to Codex to use Skydive."));
        await until(() => w.s().turn.kind === "none", "the setup answer completes");
        await playOut(w);
        assert.deepEqual(control.spoken, ["Sign in to Codex to use Skydive."]);
    });

    // Only the tool result can announce the handoff. A model may write the
    // line before its call, repeat it after the result, or do both.
    const ASKING = "Let me check my main brain for that.";
    const FLEET_ROW = { outcome: "completed", content: "Completed: the request is in the Jarvis session's mailbox as row 1792200000001." };
    for (const [name, result, reply, spoken, route = "request", before = ""] of [
        ["completed-echo", FLEET_ROW,
            "Let me check my main brain for that. It reads its mail next.", [ASKING, "It reads its mail next."]],
        ["before-and-after", FLEET_ROW, ASKING + " " + ASKING, [ASKING], "request", ASKING + " " + ASKING],
        ["before-and-after", FLEET_ROW, ASKING + " " + ASKING, [ASKING], "forward", ASKING + " " + ASKING],
        ["completed-silent", { outcome: "completed", content: "Completed: the request is in the Jarvis session's mailbox as row 1792200000002." },
            "", [ASKING]],
        ["failed", { outcome: "failed", content: "fleet-request:mail-tool-absent" },
            "The mail tool is missing.", ["The mail tool is missing."], "request", ASKING],
        ["unknown", { outcome: "unknown", content: "Unknown: lane-mail ended without a receipt." },
            "I could not confirm the request.", ["I could not confirm the request."]],
        ["completed-silent", { outcome: "completed", content: "Completed: the request reached Jarvis main." },
            "", [ASKING], "forward"],
        ["remember-delivered", { outcome: "completed", content: "Completed: the request reached Jarvis main.", line: "remember-delivered" },
            "", ["I sent that to your main computer to remember."], "forward"],
        ["remember-queued", { outcome: "completed", content: "Completed: the request is queued in this computer's outbox and not delivered yet.",
            line: "remember-queued" }, "", ["I'm holding that for your main computer and will send it."], "forward"]
    ]) await run("fleet-" + route + "-" + name, async w => {
        const first = await say(w, utterance("Ask my fleet to update the docs."));
        const call = calls({ id: "call_fleet", name: "fleet_" + route, arguments: { text: "Update the docs." } });
        server.replies.push(before === "" ? call : [...text(before + " ").slice(0, -2), ...call.slice(1)], text(reply));
        await w.observed(() => w.s().approval.kind === "held", "the request for the Jarvis session waits for the user");
        assert.deepEqual(assistantCaptions(w), [], "the brain cannot announce a handoff before confirmation");
        const h = w.s().approval;
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(1000);
        w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
        const body = await requested(w, first + 2, "the result reaches the brain");
        assert.deepEqual(w.executions.map(call => [call.id, call.args]), [["fleet." + route, { text: "Update the docs." }]]);
        assert.equal(body.messages.find(message => message.role === "tool").content, result.content, "the row id stays in the result");
        await until(() => w.s().turn.kind === "none", "the turn completes");
        await playOut(w);
        assert.deepEqual(control.spoken, spoken);
        const said = assistantCaptions(w).filter(row => row[2] === "final").at(-1)[4].split(/(?<=\.) /u);
        assert.deepEqual(said, spoken, "the transcript shows what was spoken");
        if (name === "completed-silent" && route === "forward") {
            w.runner.dispatch({ type: "close" });
            assert.equal(w.s().conversation.kind, "ended", "Close dismisses the call after handoff");
            assert.equal(w.executions.length, 1, "closing the call leaves the delivered request alone");
        }
        assert.deepEqual(w.faults, []);
    }, route === "forward" ? { forward: result } : { fleet: result });

    // The brain's tools follow the fleet route: a satellite reading that
    // changes between two turns hands the next turn the other fleet tool.
    for (const closed of [false, true]) {
    const route = { main: true };
    await run(closed ? "fleet-route-resume" : "fleet-route", async w => {
        const fleetTools = body => body.tools.map(tool => tool.function.name).filter(name => name.startsWith("fleet_"));
        const first = await say(w, utterance("What time is it?"));
        assert.deepEqual(fleetTools(await requested(w, first + 1, "the first turn")), ["fleet_request"], "the main offers its session's mailbox");
        if (!closed) server.replies.push(calls({ id: "route_read", name: "clipboard_read", arguments: {} }));
        server.replies.push(text("Noon."));
        await until(() => w.s().turn.kind === "none", "the first turn completes");
        await playOut(w);
        if (closed) {
            w.advanceRunner(w.s().quiet.deadline - w.runnerNow());
            await until(() => w.s().conversation.kind === "ended", "close retires the old fleet offer");
        }
        route.main = false;
        const second = await say(w, utterance("Ask my fleet."));
        assert.deepEqual(fleetTools(await requested(w, second + 1, "the second turn")), ["fleet_forward"], "a satellite offers the forward");
        server.replies.push(text("New route answer."));
        await until(() => w.s().turn.kind === "none", "the second turn completes");
        if (!closed) {
            const followup = await afterClose(w);
            assert.match(followup, /Ask my fleet\..*New route answer\..*And next\?/s);
            assert.doesNotMatch(followup, /clipboard words|Noon/);
        }
        assert.deepEqual(w.faults, []);
    }, { route });
    }

    // The same request from a harness program, answered through the tool
    // bridge while the brain's reply streams: Jarvis's fixed line, said once,
    // though the brain says nothing after it.
    await run("fleet-request-bridged", async w => {
        const first = await say(w, utterance("Ask my fleet to update the docs."));
        const streaming = gate();
        server.replies.push([...pause(streaming), ...text("").slice(1)]);
        await requested(w, first + 1, "the brain's reply streams");
        const launch = await w.bridge.open({ gen: w.s().gen, recipients: control.opened.at(-1).recipients });
        const program = await harnessProgram(launch);
        try {
            program.send({ jsonrpc: "2.0", id: 1, method: "tools/call",
                params: { name: "fleet_request", arguments: { text: "Update the docs." } } });
            await w.observed(() => w.s().approval.kind === "held", "the request for the Jarvis session waits for the user");
            const h = w.s().approval;
            w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
            w.advanceRunner(1000);
            w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
            const answer = await program.next("the program receives the result");
            assert.deepEqual([answer.id, answer.result.content[0].text], [1, FLEET_ROW.content], "the row id stays in the result");
            assert.deepEqual(w.executions.map(call => [call.id, call.args]), [["fleet.request", { text: "Update the docs." }]]);
            streaming.open();
            await until(() => w.s().turn.kind === "none", "the turn completes");
            await playOut(w);
            assert.deepEqual(control.spoken, [ASKING]);
            const said = assistantCaptions(w).filter(row => row[2] === "final").at(-1)[4].split(/(?<=\.) /u);
            assert.deepEqual(said, [ASKING], "the transcript shows what was spoken");
            assert.deepEqual(w.faults, []);
        } finally {
            program.close();
            launch.close();
        }
    }, { fleet: FLEET_ROW, bridge: true });

    await run("harness-command-safety-refusal", async w => {
        const first = await say(w, utterance("Run the fixture action."));
        const streaming = gate();
        server.replies.push([...pause(streaming), ...text("").slice(1)]);
        await requested(w, first + 1, "the brain's reply streams");
        const line = "Running a command outside the sandbox needs Trusted under Permissions in Jarvis settings.";
        const replies = [];
        try {
            for (const cwd of [w.workspace, "invalid-relative-directory"]) {
                w.harnessGate.ask(w.s().gen, { tool: "harness.command", arguments: { command: "fixture action", cwd } }, {
                    accept() { assert.fail("a refused request cannot start"); },
                    decline() { replies.push("declined"); }
                });
            }
        } finally { streaming.open(); }
        assert.deepEqual(replies, ["declined", "declined"]);
        await until(() => w.s().turn.kind === "none", "the turn completes");
        await playOut(w);
        assert.deepEqual(control.spoken, [line], "only the authoritative Permissions explanation is spoken");
        assert.equal(assistantCaptions(w).filter(row => row[2] === "final").at(-1)[4], line);
        assert.deepEqual(w.faults, []);
    }, { actionApproval: true, bridge: true });

    // A short command takes the local fast path: one call through the real
    // router and audit, no brain request, a fixed spoken line, and an
    // account of it in the brain's next request.
    const FAST_ACCOUNT = "[done without you] The user said \"Please go to workspace three.\". Jarvis ran workspaces.focus "
        + "{\"workspace\":3} with no model call, which ended completed: focused undefined";
    await run("fast-path", async w => {
        const first = await say(w, utterance("Please go to workspace three."));
        await settled(() => w.s().playback.kind === "playing",
            () => w.server.requests.length > first, "the fast path's line speaks");
        await playOut(w);
        await until(() => w.s().turn.kind === "none", "the fast turn ends");
        assert.equal(w.server.requests.length, first, "no brain request: no model call");
        assert.deepEqual(w.executions.map(call => [call.id, call.args]), [["workspaces.focus", { workspace: 3 }]]);
        assert.deepEqual(control.spoken, ["Done."]);
        assert.deepEqual(assistantCaptions(w).map(row => row.slice(2)), [["partial", 1, "Done."], ["final", 2, "Done."]]);
        assert.deepEqual(w.rows().filter(row => row.kind === "action").map(row => [row.tool, row.decision, row.outcome, row.proposer]),
            [["workspaces.focus", "allow", "pending", "matcher"], ["workspaces.focus", "allow", "completed", "matcher"]],
            "Policy allowed the call and the audit names the matcher before and after it ran");
        const second = await say(w, utterance("Thanks."));
        server.replies.push(text("You are welcome."));
        const body = await requested(w, second + 1, "the next words reach the brain");
        assert.deepEqual(user(body), [FAST_ACCOUNT + "\n\nThanks."], "the brain hears what was done without it, once");
        await replyPlays(w, "the brain's reply speaks");
        await playOut(w);
        assert.deepEqual(w.faults, []);
    });

    await run("fast-path-spoken-only", async w => {
        const phrase = "Scroll down.";
        const observation = { target: { kind: "application", id: "fixture.browser", window: "0x1f" } };
        w.router.register("input", { commands: ["wlrctl"], timeoutMs: 30000, cancellable: false,
            observe: () => observation,
            start(call, done, authorize) {
                assert.equal(authorize(observation).kind, "allow");
                w.executions.push(call.id);
                done({ outcome: "completed", content: "Fixture scrolled." });
            } });
        const first = await say(w, utterance(phrase));
        await settled(() => w.s().playback.kind === "playing",
            () => w.server.requests.length > first || w.s().approval.kind === "held", "the spoken phrase acts without a question");
        await playOut(w);
        assert.equal(w.server.requests.length, first, "the spoken phrase makes no model call");
        assert.deepEqual(w.executions, ["input.scroll"]);

        server.replies.push(text(phrase));
        w.runner.dispatch({ type: "say", text: phrase });
        const body = await requested(w, first + 1, "the same typed phrase reaches the model");
        assert.equal(user(body).at(-1).split("\n\n").at(-1), phrase);
        await replyPlays(w, "the brain speaks the same phrase");
        await playOut(w);
        assert.deepEqual(w.executions, ["input.scroll"], "typed text and model output start no input");
    });

    // A completed transport and a partial delivery both leave the
    // application effect unknown. Only the first gets a short answer.
    await run("fast-path-input-line", async w => {
        const observation = { target: { kind: "application", id: "fixture.browser", window: "0x1f" } };
        let line;
        w.router.register("input", { commands: ["wlrctl"], timeoutMs: 30000, cancellable: false,
            observe: () => observation,
            start(call, done, authorize) {
                assert.equal(authorize(observation).kind, "allow");
                done({ outcome: "unknown", content: "Fixture result.", line });
            } });
        for (const [marker, answer] of [["input-sent", "Okay."], [undefined, "I asked for it, but I could not confirm it."]]) {
            line = marker;
            const first = await say(w, utterance("Scroll down."));
            await settled(() => w.s().playback.kind === "playing",
                () => server.requests.length > first || w.s().approval.kind === "held", "the matcher speaks");
            await playOut(w);
            assert.equal(server.requests.length, first);
            assert.equal(control.spoken.at(-1), answer);
            assert.equal(w.rows().filter(row => row.kind === "action" && row.tool === "input.scroll").at(-1).outcome, "unknown");
        }
    });

    // An application name is not a desktop id. Only a single exact match
    // from a complete list can supply the id of an installed action.
    if (only === null || only === "fast-path-installed") {
        const original = Fixture.dictation;
        const entry = { id: "org.example.Editor", name: "Text Editor", startupClass: "Editor" };
        let list = { entries: [entry], complete: true };
        Fixture.dictation = (...args) => {
            const port = original(...args);
            const send = port.send;
            port.send = (kind, values, timeout, done) => {
                if (kind !== "desktop.list") return send(kind, values, timeout, done);
                assert.deepEqual(values, []);
                port.calls.push(kind);
                queueMicrotask(() => done({ kind: "answer", answer: "ok", data: list }));
            };
            return port;
        };
        try {
            await run("fast-path-installed", async w => {
                const words = "Open Text Editor.";
                w.router.register("apps", { commands: ["hyprctl"], timeoutMs: 30000, cancellable: false,
                    start(call, done) {
                        w.executions.push(call);
                        done({ outcome: "completed", content: "Fixture mapped." });
                    } });
                const first = await say(w, utterance(words));
                await settled(() => w.s().playback.kind === "playing", () => server.requests.length > first,
                    "a unique name launches from the list");
                await playOut(w);
                assert.equal(server.requests.length, first);
                assert.deepEqual(w.executions, [{ id: "apps.launch", args: { desktop: entry.id } }]);
                for (const entries of [[], [entry, { ...entry, id: "duplicate" }]]) {
                    list = { entries, complete: true };
                    const before = await say(w, utterance(words));
                    server.replies.push(text("Which application?"));
                    const body = await requested(w, before + 1, "an unresolved name reaches the brain");
                    assert.equal(user(body).at(-1).split("\n\n").at(-1), words);
                    await replyPlays(w, "the brain answers");
                    await playOut(w);
                    assert.equal(w.executions.length, 1);
                }
                assert.deepEqual(w.dictation.calls, Array(3).fill("desktop.list"));
            });
        } finally { Fixture.dictation = original; }
    }

    // Words the matcher does not name reach the brain unchanged.
    await run("fast-path-unmatched", async w => {
        const first = await say(w, utterance("Bow to workspace three."));
        const body = await requested(w, first + 1, "the misheard words reach the brain");
        assert.deepEqual(user(body), ["Bow to workspace three."]);
        assert.deepEqual(w.executions, []);
        server.replies.push(text("Which workspace?"));
        await replyPlays(w, "the brain's reply speaks");
        await playOut(w);
    });

    // The fast path's line was never the brain's reply: cutting it off
    // adds no heard prefix.
    await run("fast-path-barge-in", async w => {
        const first = await say(w, utterance("Please go to workspace three."));
        await until(() => w.s().turn.kind === "none" && w.s().playback.kind !== "idle", "the fast path's line plays");
        control.utterances.push(utterance("Stop there."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens after the flush");
        release(w);
        server.replies.push(text("Stopped."));
        const body = await requested(w, first + 1, "the request after the barge-in");
        assert.deepEqual(user(body), [FAST_ACCOUNT + "\n\nStop there."]);
        await replyPlays(w, "the brain's reply speaks");
        await playOut(w);
    });

    // A fast call that did not act hands the same words to the brain, with
    // its account: the rig has no media executor, so the router refuses.
    await run("fast-path-refused", async w => {
        const first = await say(w, utterance("Please mute the sound."));
        const body = await requested(w, first + 1, "the brain gets the words the fast call could not serve",
            () => w.s().turn.kind === "none" && w.server.requests.length === first);
        const said = user(body);
        assert.equal(said.length, 1);
        assert.ok(said[0].startsWith("[done without you] The user said \"Please mute the sound.\". Jarvis ran media.mute "
            + "{\"muted\":true} with no model call, which ended cancelled: "), said[0]);
        assert.ok(said[0].endsWith("\n\nPlease mute the sound."), said[0]);
        assert.deepEqual(w.rows().filter(row => row.kind === "action").map(row => [row.tool, row.decision, row.outcome, row.proposer]),
            [["media.mute", "refuse", "cancelled", "matcher"]]);
        server.replies.push(text("I cannot reach the sound here."));
        await replyPlays(w, "the brain's reply speaks");
        await playOut(w);
        assert.deepEqual(control.spoken.slice(-1), ["I cannot reach the sound here."], "no fast line before the brain's");
    });

    // A fast call still running when the user speaks again reports its real
    // outcome to the brain's next request.
    await run("fast-path-interrupted", async w => {
        const first = await say(w, utterance("Please go to workspace three."));
        await until(() => w.held.length === 1, "the stand-in executor holds the fast call");
        control.utterances.push(utterance("Wait."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens while the call runs");
        w.held[0]({ outcome: "completed", content: "workspace shown late" });
        await turn();
        release(w);
        server.replies.push(text("Waiting."));
        const body = await requested(w, first + 1, "the request after the interruption");
        assert.deepEqual(user(body), [FAST_ACCOUNT.replace("focused undefined", "workspace shown late") + "\n\nWait."],
            "the real outcome reaches the next request as the fast call's, with no heard prefix");
        await replyPlays(w, "the brain's reply speaks");
        await playOut(w);
        assert.deepEqual(w.faults, []);
    }, { holdTools: true });

    // A segment closes at the wire's bound; a failed reply closes its words.
    await run("caption-segments", async w => {
        const first = await say(w, utterance("What time is it?"));
        await requested(w, first + 1, "first request");
        server.replies.push(text("It is noon. ", "Anything else?"));
        await until(() => w.s().turn.kind === "none", "the reply completes");
        const second = await say(w, utterance("And tomorrow?"));
        await requested(w, second + 1, "second request");
        server.replies.push(text("Bye, now. Go. More").slice(0, 2));
        await until(() => w.failed.length === 1, "the cut reply fails");
        // A segment closes once it reaches the 12-character bound, a longer
        // sentence splits at it, and the failed reply closes its words.
        assert.deepEqual(assistantCaptions(w).map(row => row.slice(2)), [
            ["partial", 1, "It is noon."], ["final", 2, "It is noon."], ["partial", 3, "Anything els"], ["final", 4, "Anything els"],
            ["partial", 5, "e?"], ["final", 6, "e?"], ["partial", 7, "Bye, now."], ["partial", 8, "Bye, now. Go"],
            ["final", 9, "Bye, now. Go"], ["partial", 10, "."], ["final", 11, "."]], "segments split at the bound");
    }, { captionLimit: 12 });

    // An interrupted call that runs on is answered "running" and its real
    // outcome reaches the next user turn, never the turn it interrupted; a
    // call that never started is answered "not-started".
    await run("stale-outcome", async w => {
        const first = await say(w, utterance("Focus the editors."));
        server.replies.push(calls({ id: "call_1", name: "windows_focus", arguments: { window: "0x1f" } },
            { id: "call_2", name: "windows_focus", arguments: { window: "0x2b" } }));
        await until(() => w.held.length === 1, "the stand-in executor holds the first call");
        control.utterances.push(utterance("Wait."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens while the tool runs");
        const later = gate();
        server.replies.push([...pause(later), ...text("Waiting.").slice(1)]);
        release(w);
        // A fault ends the conversation: no later request or reply comes.
        const faulted = () => w.s().fault.kind === "error";
        const body = await requested(w, first + 2, "the request after the interruption", faulted);
        assert.deepEqual(body.messages.slice(2).map(message => [message.role, message.content]), [
            ["assistant", null], ["tool", "{\"kind\":\"interrupted\",\"outcome\":\"running\"}"],
            ["tool", "{\"kind\":\"interrupted\",\"outcome\":\"not-started\"}"],
            ["user", INTERRUPTED + "\n\nWait."]], "a running call and an unstarted one get distinct answers");
        w.held[0]({ outcome: "completed", content: "focused late" });
        await turn();
        later.open();
        await settled(() => w.s().turn.kind === "none" && w.s().playback.kind !== "idle", faulted, "the second reply speaks");
        await playOut(w);
        assert.deepEqual(w.faults, []);
        assert.equal(w.s().fault.kind, "none", "the late outcome reached no live turn");
        assert.equal(w.executions.length, 1, "the unrouted call never started");
        const third = await say(w, utterance("Thanks."));
        server.replies.push(text(""));
        const last = await requested(w, third + 1, "the third request");
        assert.equal(user(last).at(-1), "[late result] Your interrupted call windows.focus ended completed: focused late\n\nThanks.",
            "the real outcome reaches the next user turn once");
        await settled(() => w.s().turn.kind === "none", faulted,
            "the third reply completes its turn before the fourth utterance");
        const fourth = await say(w, utterance("Bye."));
        server.replies.push(text(""));
        assert.equal(user(await requested(w, fourth + 1, "the fourth request")).at(-1), "Bye.");
    }, { holdTools: true });

    // A duplex delegation cancels the turn and sends the next one in one
    // drain. After the fleet route changed while a call ran, that send
    // replaces the brain before the cancellation's continuation runs; the
    // running call's real outcome still reaches the next user turn, once.
    const replacedRoute = { main: true };
    await run("stale-outcome-replaced", async w => {
        // The brain port as a duplex Session's drain drives it (Session.js
        // delegation): the delegation's brain-send right after its
        // brain-cancel, here an empty one, which opens the new brain alone.
        const port = w.runner.ports.brain;
        let delegated = false;
        w.runner.ports.brain = { ...port, cancel(e, done) {
            port.cancel(e, done);
            if (delegated) return;
            delegated = true;
            port.send({ gen: e.gen, op: e.target + 1000, owner: w.s().brain.op, text: "" }, () => {});
        } };
        const first = await say(w, utterance("Focus the editors."));
        server.replies.push(calls({ id: "call_1", name: "windows_focus", arguments: { window: "0x1f" } }));
        await until(() => w.held.length === 1, "the stand-in executor holds the call");
        replacedRoute.main = false;
        control.utterances.push(utterance("Wait."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens while the tool runs");
        assert.equal(delegated, true, "the interruption cancelled the routing turn");
        server.replies.push(text("Waiting."));
        release(w);
        const faulted = () => w.s().fault.kind === "error";
        const fleetTools = body => body.tools.map(tool => tool.function.name).filter(name => name.startsWith("fleet_"));
        assert.deepEqual(fleetTools(await requested(w, first + 2, "the request after the interruption", faulted)), ["fleet_forward"],
            "the new brain offers the new fleet route");
        w.held[0]({ outcome: "completed", content: "focused late" });
        await turn();
        await settled(() => w.s().turn.kind === "none" && w.s().playback.kind !== "idle", faulted, "the second reply speaks");
        await playOut(w);
        const third = await say(w, utterance("Thanks."));
        server.replies.push(text("I saw focused late."));
        assert.equal(user(await requested(w, third + 1, "the third request")).at(-1),
            "[late result] Your interrupted call windows.focus ended completed: focused late\n\nThanks.",
            "the real outcome reaches the next user turn");
        await settled(() => w.s().turn.kind === "none", faulted, "the third reply completes its turn");
        await playOut(w);
        const fourth = await say(w, utterance("Bye."));
        server.replies.push(text(""));
        assert.equal(user(await requested(w, fourth + 1, "the fourth request")).at(-1), "Bye.", "once");
        const followup = await afterClose(w);
        assert.match(followup, /Wait\..*Waiting\..*Thanks\..*answer.*And next\?/s);
        assert.doesNotMatch(followup, /focused late/);
        assert.deepEqual(w.faults, []);
    }, { holdTools: true, route: replacedRoute });

    // A tool result's image reaches the brain beside its text, for a brain
    // whose row takes images; an engine with no ready brain takes none.
    await run("screen-image", async w => {
        assert.equal(w.engine.images(), true, "the ollama row takes images");
        const first = await say(w, utterance("What is on screen?"));
        server.replies.push(calls({ id: "call_1", name: "vision_screen", arguments: {} }), text("A terminal."));
        const body = await requested(w, first + 2, "the tool-results request");
        assert.deepEqual(body.messages.slice(-3, -1), [{ role: "tool", tool_call_id: "call_1", content: "screen text" },
            { role: "user", content: [{ type: "text", text: "Image from tool call call_1:" },
                { type: "image_url", image_url: { url: "data:image/png;base64," + PNG.toString("base64") } }] }]);
        await replyPlays(w, "the final reply speaks");
        await playOut(w);
        const idle = kit.Engine.create({ session: load(path.join(kit.folder, "Session.js")), state: () => w.s(), audit: null,
            router: null, accounts: () => null, policy: () => null, fault: () => {}, captionLimit: Protocol.TRANSCRIPT_CHARS });
        assert.equal(idle.images(), false, "no ready brain takes no image");
    });

    // History taints later turns: a screen read in one turn makes the next
    // turn's persistent call ask for approval.
    await run("history-taint", async w => {
        const first = await say(w, utterance("What is on screen?"));
        server.replies.push(calls({ id: "call_1", name: "vision_screen", arguments: {} }), text(""));
        await requested(w, first + 2, "the tool-results request");
        await until(() => w.s().turn.kind === "none", "the first turn completes");
        const second = await say(w, utterance("Close it."));
        server.replies.push(calls({ id: "call_2", name: "windows_close", arguments: { window: "0x2a" } }));
        await requested(w, second + 1, "the second request");
        await w.observed(() => w.s().approval.kind === "held" || w.executions.length > 1, "the router judges the call");
        assert.equal(w.s().approval.kind, "held", "earlier screen content still taints the conversation");
        assert.deepEqual(w.executions.map(call => call.id), ["vision.screen"]);
    });

    await run("toggle-turns", async w => {
        control.utterances.push(utterance("First turn.", [], null, { afterFrames: 3 }),
            utterance("Second turn.", [], null, { afterFrames: 3 }),
            utterance("never ends", [], null, { afterFrames: 100000 }));
        const before = server.requests.length;
        const reply = gate();
        server.replies.push([...pause(reply), ...text("One.").slice(1)], text("Two."));
        w.runner.dispatch({ type: "talk-down" });
        try {
            const body = await requested(w, before + 1, "the first toggle turn");
            assert.deepEqual(user(body), ["First turn."]);
            await playOut(w);
            await until(() => w.s().capture.kind !== "closing", "the first recorder acknowledges closure");
            assert.equal(w.s().capture.kind, "closed");
            assert.equal(control.finals, 1);
        } finally { reply.open(); }
        await replyPlays(w, "the first reply speaks");
        await playOut(w);
        // A final that leaves the turn collecting did not reach the brain.
        const next = await requested(w, before + 2, "the second toggle turn",
            () => control.finals === 2 && w.s().turn.kind === "collecting");
        assert.equal(user(next).at(-1), "Second turn.");
        assert.ok(control.detections.length > 0 && control.detections.every(value => value === true),
            "toggle sends local turn-detection admission to each utterance");
    }, { holdToTalk: false });

    // A press closes the call and drops the words the recorder still holds.
    for (const [name, words] of [["empty", ""], ["speech", "What time is it?"]]) {
        await run("second-talk-" + name, async w => {
            const before = server.requests.length;
            control.utterances.push(utterance(words, words === "" ? [] : [words]));
            w.dictation.text = words;
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.s().capture.kind === "open", "the initial press opens the microphone");
            w.runner.dispatch({ type: "talk-up" });
            w.advanceRunner(w.Session.TOGGLE_DEBOUNCE_MS);
            if (words !== "") await until(() => control.frames > 0, "the local voice heard the words");
            w.runner.dispatch({ type: "talk-down" });
            w.runner.dispatch({ type: "talk-up" });
            assert.equal(w.s().conversation.kind, "ended", "the press closes the call");
            await until(() => w.s().capture.kind === "closed", "the recorder closes");
            await turn();
            assert.equal(server.requests.length, before, "the words are dropped");
            assert.equal(w.dictation.calls.includes("dictation.stop"), false);
        }, { holdToTalk: false, fixture: { dictation: words !== "" } });
    }

    // A transcription that fails after its capture closed ends its turn.
    await run("transcribe-failure", async w => {
        control.utterances.push(utterance("lost", [], null, { failAfterClose: true }));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture opens");
        release(w);
        // A failure the service heard is one the turn no longer can.
        await settled(() => w.s().turn.kind !== "collecting",
            () => w.faults.includes("speech-transcribe: speech=fixture-failed"), "the failure reaches the turn");
        assert.deepEqual({ ...w.s().fault }, { kind: "error", reason: "speech=fixture-failed", category: "other" });
        assert.equal(server.requests.length, before);
    });

    // The thinking deadline bounds the brain, not speech: a reply that plays
    // longer than it leaves no timeout.
    await run("long-speech", async w => {
        const first = await say(w, utterance("Read a long list."));
        await requested(w, first + 1, "first request");
        await w.observed(() => control.spoken.length !== 0, "the acknowledgement speaks");
        await playOut(w);
        server.replies.push(text("One. ", "Two. ", "Three."));
        // The last sentence is released only at the reply's end and reaches
        // speech a tick later; nothing advances the playback clock, so a turn
        // still open then waits on speech.
        await settled(() => w.s().turn.kind === "none",
            () => control.spoken.length === 3 || w.audio.playbackFeed?.readableLength > 0 && w.s().turn.kind === "thinking",
            "the brain finishes while speech still waits on playback");
        assert.equal(w.s().playback.kind, "playing");
        w.advanceRunner(120000);
        assert.equal(w.s().fault.kind, "none", "no thinking timeout fires during speech");
        await playOut(w);
    });

    // Explicit Close releases transport and speech and retires the current history.
    await run("conversation-end", async w => {
        const first = await say(w, utterance("Count to ten."));
        await requested(w, first + 1, "first request");
        const held = gate();
        server.replies.push(pause(held));
        w.runner.dispatch({ type: "close" });
        await server.requests[first].closed;
        held.open();
        assert.equal(control.closed, 1, "the speech adapter is closed");
        const old = control.opened[0];
        await assert.rejects(old.net.request({ content: "x", labels: ["speech"] }, { url: "http://127.0.0.1:" + PORT + "/v1" }),
            { message: "jarvis: net=closed" }, "the conversation's transport is closed");
        await until(() => w.s().brain.kind === "closed", "Session closes the brain owner");
        const second = await say(w, utterance("Hello again."));
        server.replies.push(text(""));
        const body = await requested(w, second + 1, "the next conversation");
        assert.deepEqual(user(body), ["Hello again."],
            "Talk after Close starts fresh even when the cancelled turn finishes late");
        assert.notEqual(control.opened[1].recipients, old.recipients);
    });

    for (const closed of [false, true]) await run("history-reset-" + (closed ? "closed" : "open"), async w => {
        const first = await say(w, utterance("Remember the blue door."));
        server.replies.push(text(""));
        await requested(w, first + 1, "remembered request");
        await until(() => w.s().turn.kind === "none", "remembered request completes");
        await playOut(w);
        if (closed) {
            w.advanceRunner(w.s().quiet.deadline - w.runnerNow());
            await until(() => w.s().capture.kind === "closed" && w.s().brain.kind === "closed", "quiet expiry retires the brain");
        }
        const epoch = w.s().history.epoch;
        w.runner.dispatch({ type: "new-conversation" });
        assert.equal(w.s().history.epoch, epoch + 1);
        assert.equal(w.s().conversation.kind, closed ? "ended" : "active");
        const next = await say(w, utterance("Which door?"));
        server.replies.push(text(""));
        assert.deepEqual(user(await requested(w, next + 1, "request after explicit reset")), ["Which door?"]);
    });

    // A session-setting change ends the conversation and drops its context
    // and recipient set before a new one starts.
    await run("settings-change", async w => {
        const first = await say(w, utterance("Remember blue."));
        server.replies.push(text(""));
        await requested(w, first + 1, "first request");
        await until(() => w.s().turn.kind === "none", "the first turn completes");
        const old = control.opened[0];
        assert.deepEqual(w.configure({ holdToTalk: true, microphone: "", speaker: "", brain: "other-account" }), { kind: "ready", cautions: [] });
        await assert.rejects(old.net.request({ content: "x", labels: ["speech"] }, { url: "http://127.0.0.1:" + PORT + "/v1" }),
            { message: "jarvis: net=closed" }, "the old transport closes at the change");
        const second = await say(w, utterance("What did I say?"));
        server.replies.push(text(""));
        const body = await requested(w, second + 1, "the request after the change");
        assert.match(user(body).at(-1), /Remember blue/);
        assert.ok(user(body).at(-1).endsWith("What did I say?"));
        assert.equal(control.opened[1].recipients.brain.account, "other-account");
    });

    // A preview speaks one fixed sentence in the chosen voice with no brain
    // request, and a changed voice ends the conversation, as a changed
    // provider does: a Realtime voice cannot change once it has spoken.
    await run("voice-preview", async w => {
        const before = w.server.requests.length;
        w.runner.dispatch({ type: "preview", voice: "fixture" });
        await w.observed(() => control.spoken.length === 1, "the preview speaks");
        await playOut(w);
        assert.deepEqual([control.speakers, w.server.requests.length], [["fixture"], before], "the first voice, no brain request");
        const first = await say(w, utterance("Remember blue."));
        server.replies.push(text(""));
        await requested(w, first + 1, "first request");
        await until(() => w.s().turn.kind === "none", "the first turn completes");
        const old = control.opened[0];
        const gen = w.s().gen;
        w.configure({ ...w.s().settings, voice: "other" });
        await assert.rejects(old.net.request({ content: "x", labels: ["speech"] }, { url: "http://127.0.0.1:" + PORT + "/v1" }),
            { message: "jarvis: net=closed" }, "the voice change closes the conversation's transport");
        assert.deepEqual([w.s().conversation.kind, w.s().gen > gen], ["ended", true]);
        // The ended turn's acknowledgement is flushed first; a preview waits for a quiet speaker.
        await until(() => w.s().playback.kind === "idle", "the ended conversation's playback is flushed");
        w.runner.dispatch({ type: "preview", voice: "other" });
        await w.observed(() => control.spoken.filter(line => line === control.spoken[0]).length === 2, "the preview speaks again");
        await playOut(w);
        assert.deepEqual([control.speakers.at(-1), control.spoken.at(-1)], ["other", control.spoken[0]], "the same sentence in the new voice");
    });

    // Release markers: a remote speech recipient makes the set non-offline,
    // so a clipboard result travels as its marker and the ask is audited.
    await run("release-markers", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({ id: "call_1", name: "clipboard_read", arguments: {} }), text(""));
        await w.observed(() => w.s().approval.kind === "held", "clipboard release is held before transfer");
        assert.equal(server.requests.length, first + 1, "the recipient has no tool result before the decision");
        assert.equal(w.s().approval.purpose, "release");
        w.runner.dispatch({type: "approval-cancel", gen: w.s().gen, id: w.s().approval.id});
        const body = await requested(w, first + 2, "the tool-results request");
        assert.equal(body.messages.find(message => message.role === "tool").content, "[withheld: clipboard content]");
        assert.equal(JSON.stringify(body).includes("clipboard words"), false);
        assert.ok(w.rows().some(row => row.kind === "release" && row.decision === "ask"), "the ask decision is audited");
    }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    // The cloned voice's recording sits in Jarvis's private state, which the
    // file judge protects: a brain turn that names it is refused before any
    // executor, and no byte of it enters an item Policy.release sends. The
    // state root is the default one inside the home (setup-local roots), so
    // only that protection, not the home bound, withholds it.
    const defaultState = path.join(process.env.HOME, ".local/state");
    await run("cloned-voice-reference-withheld", async w => {
        const reference = path.join(defaultState, "vgshell/jarvis/voice-reference.wav");
        fs.mkdirSync(path.dirname(reference), { recursive: true });
        fs.writeFileSync(reference, "RIFF fixture recording", { mode: 0o600 });
        try {
            const first = await say(w, utterance("Read my voice recording."));
            server.replies.push(calls({ id: "call_reference", name: "files_read", arguments: { path: reference } }), text(""));
            const body = await requested(w, first + 2, "the tool-results request");
            assert.equal(JSON.stringify(server.requests).includes("fixture recording"), false, "no byte of the recording leaves");
            assert.deepEqual(w.executions, [], "no executor reads it");
            assert.equal(body.messages.some(message => message.role === "tool"), true, "the brain reads the refusal");
            assert.ok(w.rows().some(row => row.kind === "action" && row.tool === "files.read" && row.decision === "refuse"),
                "the refusal is audited");
        } finally { fs.rmSync(reference); }
    }, { actionApproval: true, filesExecutor: true, deniedState: defaultState });

    // A progress line is the brain's text: it carries the turn's labels to
    // the voice, as a reply sentence does, whether the threshold timer or a
    // later step speaks it.
    for (const path of ["timer", "late"]) await run("progress-line-labels-" + path, async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({ id: "call_1", name: "clipboard_read", arguments: {} }));
        await w.observed(() => w.s().approval.kind === "held", "clipboard release is held before transfer");
        const h = w.s().approval;
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(1000);
        // The acknowledgement plays to its end beside the card.
        await playOut(w);
        w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
        await w.observed(() => w.s().approval.kind === "none", "the clipboard hold releases before progress timing");
        const held = gate();
        if (path === "late") w.advanceRunner(3000);
        server.replies.push(text("<step>Reading the clipboard words</step>", { wait: held.wait }, "Done."));
        await requested(w, first + 2, "the granted result reaches the brain");
        if (path === "timer") {
            await turn();
            w.advanceRunner(3000);
        }
        await w.observed(() => control.spoken.includes("Reading the clipboard words"), "the step speaks");
        assert.ok(control.labels.has("clipboard"), "the line keeps the turn's clipboard label");
        held.open();
        await until(() => w.s().turn.kind === "none", "the turn completes");
        assert.deepEqual(w.faults, []);
    }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    await run("release-grants", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({id: "call_1", name: "clipboard_read", arguments: {}}), text(""));
        await w.observed(() => w.s().approval.kind === "held", "release question arrives");
        const h = w.s().approval;
        w.runner.dispatch({type: "shown", gen: h.gen, op: h.op, id: h.id});
        w.advanceRunner(1000);
        w.runner.dispatch({type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button"});
        const body = await requested(w, first + 2, "granted result reaches brain");
        assert.equal(body.messages.find(m => m.role === "tool").content, "clipboard words");
        await until(() => w.s().turn.kind === "none", "first turn completes");
        const second = await say(w, utterance("Read it again."));
        server.replies.push(calls({id: "call_2", name: "clipboard_read", arguments: {}}), text(""));
        await requested(w, second + 2, "same label reuses conversation grant");
        assert.equal(w.rows().filter(r => r.kind === "release" && r.decision === "ask").length, 1);
        await until(() => w.s().turn.kind === "none", "second turn completes");
        w.runner.dispatch({type: "close"});
        const third = await say(w, utterance("Read it in a new conversation."));
        server.replies.push(calls({id: "call_3", name: "clipboard_read", arguments: {}}), text(""));
        await w.observed(() => w.s().approval.kind === "held", "new conversation asks again");
        assert.equal(server.requests.length, third + 1, "the fresh question can leave before its clipboard result is granted");
        assert.match(user(server.requests[third].body).at(-1), /Read my clipboard/);
        assert.doesNotMatch(JSON.stringify(server.requests[third].body), /clipboard words/i);
        w.runner.dispatch({type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "key"});
        assert.equal(w.s().approval.kind, "held", "stale grant answer is refused");
    }, {fixture: {recipients: [{kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9"}]}});

    await run("voice-release", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({id: "call_voice", name: "clipboard_read", arguments: {}}), text(""));
        await w.observed(() => w.s().approval.kind === "held", "the release question is held");
        const h = w.s().approval;
        w.runner.dispatch({type: "shown", gen: h.gen, op: h.op, id: h.id});
        // The acknowledgement plays to its end before the voice answers.
        await playOut(w);
        w.advanceRunner(1100);
        control.utterances.push(utterance("Yes."));
        const finals = control.finals;
        w.runner.dispatch({type: "talk-down"});
        await until(() => w.s().capture.kind === "open", "answer capture opens without a new brain turn");
        assert.equal(w.s().approval.id, h.id);
        assert.equal(w.s().turn.kind, "thinking");
        release(w);
        const body = await requested(w, first + 2, "final voice answer releases the result",
            () => w.s().approval.kind === "held" && w.s().capture.kind === "closed" && control.finals > finals);
        assert.equal(body.messages.find(m => m.role === "tool").content, "clipboard words");
        assert.deepEqual(user(body), ["Read my clipboard."], "confirmation is not a new user turn");
        assert.ok(w.rows().some(row => row.kind === "release" && row.confirmed === "voice" && row.decision === "send"));
    }, {fixture: {recipients: [{kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9"}]}});

    await run("voice-toggle-held-answer", async w => {
        control.utterances.push(utterance("Read my clipboard.", [], null, { afterFrames: 3 }),
            utterance("Yes."), utterance("Yes."));
        const first = server.requests.length;
        server.replies.push(calls({ id: "toggle_voice", name: "clipboard_read", arguments: {} }), text(""));
        w.runner.dispatch({ type: "talk-down" });
        await w.observed(() => w.s().approval.kind === "held", "release holds the request");
        const h = w.s().approval;
        await playOut(w);
        await until(() => w.s().capture.kind === "open", "toggle listens for the held answer");
        const prior = w.s().capture.op;
        w.advanceRunner(1);
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        w.advanceRunner(1100);
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().input.kind === "held" && w.s().capture.kind === "open", "Talk admits its answer capture");
        assert.notEqual(w.s().capture.op, prior, "Talk replaces the automatic answer capture");
        assert.equal(w.s().approval.id, h.id, "audio taken before display cannot release the hold");
        assert.equal(server.requests.length, first + 1);
        release(w);
        const body = await requested(w, first + 2, "fresh Toggle answer releases the result");
        assert.equal(body.messages.find(m => m.role === "tool").content, "clipboard words");
        assert.deepEqual(user(body), ["Read my clipboard."]);
    }, { holdToTalk: false, fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    for (const order of ["before-display", "after-playback"]) {
        await run("voice-" + order, async w => {
            if (order === "after-playback") {
                const prior = await say(w, utterance("Say ready."));
                server.replies.push(text("Ready."));
                await requested(w, prior + 1, "prior reply starts");
                await until(() => w.s().turn.kind === "none", "prior reply is released");
                await replyPlays(w, "prior reply plays");
                w.advanceRunner(2000);
                await playOut(w);
            }
            const first = await say(w, utterance("Read my clipboard."));
            server.replies.push(calls({ id: "timing_voice", name: "clipboard_read", arguments: {} }), text(""));
            await w.observed(() => w.s().approval.kind === "held", "timing question is held");
            const h = w.s().approval;
            if (order === "after-playback") {
                w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
                w.advanceRunner(700);
            } else w.advanceRunner(1100);
            const finals = control.finals;
            control.utterances.push(utterance("Yes."));
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.s().capture.kind === "open", "rejected answer uses real capture");
            if (order === "before-display") {
                w.advanceRunner(100);
                w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
            }
            w.advanceRunner(1100); // The final is late enough; its start is not.
            release(w);
            await until(() => control.finals > finals && w.s().capture.kind === "closed", "the answer final arrives after capture closes");
            await turn();
            assert.equal(w.s().approval.kind, "held", "the real engine refuses an answer with unsafe start timing");
            assert.equal(w.s().approval.id, h.id);
            assert.equal(w.s().turn.kind, "thinking");
            assert.equal(server.requests.length, first + 1, "rejected voice starts no brain turn or content transfer");
            assert.equal(w.rows().filter(row => row.kind === "release" && row.confirmed === "voice").length, 0);
            assert.equal(w.rows().at(-1).refusal, "voice-timing", "the release owner records the timing refusal");
        }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });
    }

    await run("release-refusal", async w => {
        const first = await say(w, utterance("Read my clipboard."));
        server.replies.push(calls({ id: "refusal_release", name: "clipboard_read", arguments: {} }), text(""));
        await w.observed(() => w.s().approval.kind === "held", "refusal question is held");
        const h = w.s().approval;
        w.runner.dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
        assert.equal(w.s().approval.id, h.id, "early button keeps its hold");
        assert.equal(server.requests.length, first + 1, "early button releases no content");
        const record = w.rows().at(-1);
        assert.equal(record.kind, "release");
        assert.equal(record.refusal, "early", "Session refusal reaches the conversation audit owner");
        assert.equal(record.outcome, "cancelled");
        assert.deepEqual(record.args, { labels: "[redacted]", recipients: "[redacted]" });
        assert.equal(JSON.stringify(record).includes(h.id), false);
        assert.equal(JSON.stringify(record).includes("clipboard words"), false);
        const before = w.rows().length;
        assert.deepEqual(w.audit.record({ ...record, refusal: "private planted transcript" }),
            { kind: "refuse", reason: "audit-write", cause: "refusal" }, "unknown refusal text never reaches the audit file");
        assert.equal(w.rows().length, before);
    }, { fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });

    await run("release-decisions", async w => {
        const blocked = gate();
        const first = await say(w, utterance("Keep thinking.")); server.replies.push(pause(blocked));
        await requested(w, first + 1, "a live turn starts");
        const Policy = require(path.join(kit.folder, "backend/Policy.js"));
        const recipients = control.opened[0].recipients;
        const grant = { recipients, labels: ["agent"] };
        for (const protectedAnswer of [
            Policy.requestAnswer("Private detail.", undefined, () => true, true),
            Policy.requestAnswer("https://fixture:password@example.invalid/", undefined, () => true)
        ]) {
            assert.equal(Policy.release(protectedAnswer, recipients, [grant]).kind, "withhold");
            assert.equal(Policy.answerLine(protectedAnswer), null);
            assert.equal(Policy.answerSentences(protectedAnswer, recipients, () => true), null);
        }
        const result = labels => ({gen: w.s().gen, op: w.s().turn.op, results: [{item: Policy.item("private mixed content", labels)}]});
        const answer = w.engine.release.prepare(result(["clipboard", "file", "web"]), recipients);
        await w.observed(() => w.s().approval.kind === "held", "mixed labels share a question");
        assert.match(w.s().approval.label, /^Send clipboard text, file text and web page text to /);
        w.runner.dispatch({type: "approval-cancel", gen: w.s().gen, id: w.s().approval.id});
        assert.deepEqual(await answer, []);
        let repeated;
        const again = w.engine.release.prepare(result(["clipboard", "file"]), recipients).then(value => { repeated = value; });
        if (mutation) await w.observed(() => repeated !== undefined || w.s().approval.kind === "held", "the repeated label receives its prior decision");
        else await again;
        assert.deepEqual(repeated, []);
        await again;
        assert.equal(w.s().approval.kind, "none", "declined labels do not ask again");
        const changed = w.engine.release.prepare(result(["screen"]), recipients);
        await w.observed(() => w.s().approval.kind === "held", "another label asks once");
        w.configure({...w.s().settings, brain: "different-account"});
        assert.equal(await changed, null, "settings cancel the pending prompt and grant context");
        blocked.open();
    }, {fixture: {recipients: [{kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9"}]}});

    // A failed audit write refuses the brain request and the speech text.
    await run("audit-refusal-line", async w => {
        const block = () => {
            fs.renameSync(path.join(w.state, "audit"), path.join(w.state, "audit-saved"));
            fs.writeFileSync(path.join(w.state, "audit"), "not a directory\n");
        };
        control.utterances.push(utterance("Hello."));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture opens");
        block();
        release(w);
        await settled(() => w.s().fault.kind === "error",
            () => server.requests.length > before || w.s().turn.kind === "thinking",
            "the acknowledgement audit failure ends the turn");
        assert.equal(w.s().fault.reason, "engine=audit-write");
        assert.equal(server.requests.length, before, "no request left without its audit record");
        fs.rmSync(path.join(w.state, "audit"));
        fs.renameSync(path.join(w.state, "audit-saved"), path.join(w.state, "audit"));
        assert.deepEqual(w.configure({ holdToTalk: true, microphone: "", speaker: "", brain: "other-account" }), { kind: "ready", cautions: [] });
        await say(w, utterance("Again."));
        server.replies.push(text(""));
        assert.deepEqual(user(await requested(w, before + 1, "the next turn")), ["Again."],
            "the failed line leaves no stuck turn");
    });

    await run("audit-refusal-speech", async w => {
        const first = await say(w, utterance("Hello."));
        await requested(w, first + 1, "first request");
        const held = gate();
        server.replies.push([...pause(held), ...text("Hi there.").slice(1)]);
        fs.renameSync(path.join(w.state, "audit"), path.join(w.state, "audit-saved"));
        fs.writeFileSync(path.join(w.state, "audit"), "not a directory\n");
        held.open();
        await until(() => w.s().fault.kind === "error", "the turn fails");
        assert.equal(w.s().fault.reason, "engine=audit-write");
        assert.deepEqual(control.spoken, [], "no text reaches speech without its audit record");
        assert.deepEqual(assistantCaptions(w), [],
            "no reply text is captioned without its release");
    });

    // The fortieth turn retains all context. The next starts fresh and
    // preserves the attempted message under the new transcript epoch.
    await run("context-bound", async w => {
        w.router.register("memory", { commands: [], timeoutMs: 1000, cancellable: false,
            start(call, done) { done({ outcome: "completed", content: "Monday at nine" }); } });
        for (let index = 1; index <= 40; index++) {
            const before = await say(w, utterance(index === 1 ? "What is on my calendar?" : "turn " + index));
            if (index === 1) server.replies.push(calls({ id: "calendar", name: "memory_search", arguments: { query: "Calendar" } }));
            server.replies.push(text(""));
            const body = await requested(w, before + (index === 1 ? 2 : 1), "turn " + index);
            assert.equal(user(body).length, index, "context survives through the allowed turn");
            assert.ok(body.messages.some(message => message.role === "tool" && message.content === "Monday at nine"));
            await until(() => w.s().turn.kind === "none", "turn " + index + " completes");
        }
        const epoch = w.s().history.epoch;
        const before = await say(w, utterance("one more"));
        server.replies.push(text("Independent answer."));
        const body = await requested(w, before + 1, "attempted turn after automatic reset");
        assert.deepEqual(user(body), ["one more"], "only the attempted next turn reaches the fresh brain");
        assert.equal(w.s().conversation.kind, "active");
        assert.equal(w.s().fault.kind, "none", "the bound leaves no fault");
        assert.deepEqual({ ...w.s().history }, { kind: "reset", epoch: epoch + 1, reason: "turn-limit" });
        assert.equal(w.captions.filter(row => row[1] === "user" && row[2] === "final" && row[4] === "one more").length, 2,
            "the reset republishes the attempted user turn");
        const followup = await afterClose(w);
        assert.match(followup, /one more.*Independent answer\..*And next\?/s);
        assert.doesNotMatch(followup, /Monday at nine/);
    });

    // Playback backpressure pauses the brain stream; no sentence is dropped.
    await run("backpressure", async w => {
        const first = await say(w, utterance("Read a long list."));
        await requested(w, first + 1, "first request");
        await w.observed(() => control.spoken.length !== 0, "the acknowledgement speaks");
        await playOut(w);
        const sentences = Array.from({ length: 40 }, (_, index) => "Item number " + (index + 1) + ".");
        server.replies.push(text(...sentences.map(sentence => sentence + " ")));
        // Nothing advances the playback clock: the source fills to its mark.
        await until(() => w.audio.playbackFeed !== null
            && w.audio.playbackFeed.readableLength >= w.audio.playbackFeed.readableHighWaterMark, "the source fills");
        await until(() => w.s().turn.kind === "none", "the brain is read to its end");
        // Audio holds one chunk and the adapter one sentence beyond the mark.
        const bound = w.audio.playbackFeed.readableHighWaterMark + 2;
        const listed = () => control.spoken.filter(sentence => sentence.startsWith("Item number "));
        assert.ok(listed().length <= bound, "a stalled player pauses synthesis: " + listed().length);
        await playOut(w);
        assert.equal(listed().length, 40);
        assert.deepEqual(w.faults, []);
        assert.equal(w.s().fault.kind, "none");
    });

    // A partial revision that does not increase is an adapter fault.
    await run("partial-revision", async w => {
        control.utterances.push(utterance("x", [], [{ kind: "partial", text: "a", rev: 2 },
            { kind: "partial", text: "b", rev: 1 }, { kind: "final", text: "x" }]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        // A later revision reached Session; the held capture then waits for a final.
        await settled(() => w.s().fault.kind === "error", () => w.partials.includes("b"), "the capture fails");
        assert.equal(w.s().fault.reason, "engine=transcript-revision");
        assert.equal(w.s().fault.category, "other");
        assert.equal(w.s().restart.kind, "none", "malformed adapter output never restarts");
        assert.equal(server.requests.length, before);
    });

    // Automatic input reopens without a collection while the brain thinks.
    // Its adapter protocol fault keeps the same permanent cause.
    // Closing during capture retires the transcription without a final.
    await run("close-capture", async w => {
        control.utterances.push(utterance("private words", ["private"]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.partials.at(-1) === "private", "transcription runs");
        w.runner.dispatch({ type: "close" });
        assert.equal(w.s().conversation.kind, "ended");
        // A delivered final ends the transcription without abandoning it.
        await settled(() => control.aborted === 1, () => control.finals === 1, "the transcription is abandoned");
        assert.equal(server.requests.length, before, "closed words never reach the brain");
    });

    await run("stop-capture", async w => {
        control.utterances.push(utterance("Keep recording.", ["Keep"]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.partials.at(-1) === "Keep", "transcription runs");
        const capture = { ...w.s().capture };
        w.runner.dispatch({ type: "stop" });
        assert.deepEqual({ ...w.s().capture }, capture, "idle Stop keeps the same listening recorder");
        release(w);
        server.replies.push(text(""));
        assert.deepEqual(user(await requested(w, before + 1, "the recording after Stop")), ["Keep recording."]);
    });

    // The adapter's final result decides a short tap even with no partial captions.
    for (const [name, words] of [["empty", ""], ["speech", "Brief request."]]) await run("held-tap-" + name, async w => {
        control.utterances.push(utterance(words));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "the held microphone opens");
        w.runner.dispatch({ type: "talk-up" });
        assert.deepEqual(w.partials, [], "no partial caption decides the result");
        if (words === "") {
            await settled(() => w.s().conversation.kind === "ended", () => server.requests.length > before,
                "the explicit empty final closes the conversation");
            assert.equal(server.requests.length, before);
        } else {
            const body = await requested(w, before + 1, "a nonempty final starts the request",
                () => w.s().conversation.kind === "ended");
            assert.equal(user(body).at(-1), words);
            assert.equal(w.s().conversation.kind, "active");
            server.replies.push(text(""));
        }
        await until(() => w.s().capture.kind === "closed", "the short release closes the microphone");
        assert.deepEqual(w.faults, []);
    });

    // A dictation row: the core records each utterance once Session admitted
    // its capture, and the words its stop hands back are the user's turn.
    // The row's own final only says whether it heard speech.
    const dictating = { fixture: { dictation: true } };
    await run("dictation-hold-turn", async w => {
        w.dictation.text = "Open the voxtype browser.";
        w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: false, bar: "gone" });
        control.utterances.push(utterance("Open the sidecar browser."));
        w.runner.dispatch({ type: "talk-down" });
        await turn();
        assert.deepEqual(w.dictation.calls, [], "no recording before the indicator is presented");
        const before = server.requests.length;
        w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: true, bar: "gone" });
        await until(() => w.s().capture.kind === "open", "the presented indicator opens the capture");
        assert.deepEqual(w.dictation.calls, ["dictation.start"]);
        release(w);
        const body = await requested(w, before + 1, "the recording's words reach the brain",
            () => w.dictation.calls.includes("dictation.stop") && quietTurn(w));
        assert.deepEqual(user(body), ["Open the voxtype browser."], "the recording's words are the user's turn");
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.stop"]);
        server.replies.push(text(""));
        await until(() => w.s().turn.kind === "none", "the turn completes");
    }, dictating);

    // The local voice gets Jarvis's conversation cues even when the core
    // suppresses voxtype's recording tones.
    await run("dictation-conversation-cues", async w => {
        control.utterances.push(utterance("Hello."));
        w.runner.dispatch({ type: "talk-down" });
        assert.deepEqual([w.s().playback.kind, w.s().playback.cue], ["feedback", "start"]);
        assert.equal(w.s().capture.kind, "closed");
        await playOut(w);
        await until(() => w.s().capture.kind === "open", "the capture opens after the start cue");
        assert.ok(w.writes.some(write => write.pcm.some(byte => byte !== 0)));
        w.runner.dispatch({ type: "close" });
        await until(() => w.s().capture.kind === "closed", "closing ends the capture");
        assert.equal(w.s().conversation.kind, "ended");
        await until(() => w.s().playback.kind === "feedback", "stop cue starts after capture closes");
        assert.equal(w.s().playback.cue, "stop");
        await playOut(w);
        assert.equal(w.audio.lastPlayback.writtenFrames, 4080);
        assert.equal(w.audio.capture, null, "the stop cue keeps no capture alive");
    }, { ...dictating, sounds: true, holdToTalk: false });

    // Each end that drops the utterance cancels its recording: no stop, and
    // no words reach the brain.
    for (const trigger of ["close", "lock", "daemon-end"]) await run("dictation-cancel-" + trigger, async w => {
        w.dictation.text = "Words that never leave.";
        control.utterances.push(utterance("Words that never leave.", ["Words"]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.partials.at(-1) === "Words", "the utterance is heard");
        await until(() => w.dictation.calls.length === 1, "the recording starts");
        // Its answer comes on a later turn, as a reply line does.
        await new Promise(resolve => setImmediate(resolve));
        if (trigger === "close") w.runner.dispatch({ type: "close" });
        else if (trigger === "lock") w.runner.dispatch({ type: "snapshot", configured: true, locked: true,
            engine: w.engine.engine(), settings: w.s().settings });
        let daemonEnded = false;
        if (trigger === "daemon-end") { w.engine.close(); daemonEnded = true; }
        await settled(() => w.dictation.calls.includes("dictation.cancel"),
            () => daemonEnded && w.dictation.calls.length === 1 || w.s().capture.kind === "closed" && w.s().turn.kind === "none",
            trigger + " cancels the recording");
        release(w);
        await turn();
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.cancel"], trigger + ": never stopped");
        assert.equal(server.requests.length, before, trigger + ": no words reach the brain");
    }, dictating);

    // An end asked for while the start is unanswered runs once it answers:
    // a dropped utterance's recording is cancelled, never stopped, and a Hold
    // released then is stopped and its words are the turn.
    for (const trigger of ["close", "lock"]) await run("dictation-pending-" + trigger, async w => {
        w.dictation.hold = true;
        w.dictation.text = "Words that never leave.";
        control.utterances.push(utterance("Words that never leave.", ["Words"]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.dictation.calls.length === 1 && w.partials.at(-1) === "Words", "the start waits for its answer");
        if (trigger === "close") w.runner.dispatch({ type: "close" });
        else w.runner.dispatch({ type: "snapshot", configured: true, locked: true, engine: w.engine.engine(), settings: w.s().settings });
        await until(() => w.s().turn.kind === "none" && w.s().capture.kind === "closed", trigger + " cancels the collection");
        assert.equal(w.s().conversation.kind, "ended");
        w.dictation.release();
        await turn();
        await settled(() => w.dictation.calls.includes("dictation.cancel"),
            () => w.dictation.held.length === 0 && w.dictation.calls.length === 1 && w.s().turn.kind === "none",
            trigger + " cancels the recording once the start answers");
        release(w);
        await turn();
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.cancel"], trigger + ": never stopped");
        assert.equal(server.requests.length, before, trigger + ": no words reach the brain");
    }, dictating);
    await run("dictation-pending-release", async w => {
        w.dictation.hold = true;
        w.dictation.text = "Released early.";
        control.utterances.push(utterance("Released early."));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.dictation.calls.length === 1 && w.s().capture.kind === "open", "the start waits for its answer");
        release(w);
        await until(() => control.finals === 1, "the row's end comes before the start answers");
        assert.deepEqual(w.dictation.calls, ["dictation.start"]);
        w.dictation.release();
        await turn();
        const body = await requested(w, before + 1, "the released Hold's words reach the brain",
            () => w.dictation.held.length === 0 && w.dictation.calls.length === 1 && w.s().capture.kind === "closed");
        assert.deepEqual(user(body), ["Released early."]);
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.stop"]);
        server.replies.push(text(""));
        await until(() => w.s().turn.kind === "none", "the turn completes");
    }, dictating);

    // A transient recording failure uses its one allowance, then stops with
    // its keyed cause. No failed recording supplies words to the brain.
    await run("dictation-stop-refused", async w => {
        w.dictation.stop = "refused: dictation=failed reason=stop code=1";
        const before = server.requests.length;
        for (const attempt of [0, 1]) {
            await say(w, utterance("Lost words."));
            await until(() => attempt === 0 ? w.s().restart.kind === "restarted" : w.s().fault.kind === "error",
                "the refused recording recovers once, then stops");
            await until(() => w.s().capture.kind === "closed", "the failed recording releases capture");
            assert.equal(w.s().fault.kind, attempt === 0 ? "none" : "error");
        }
        assert.deepEqual([w.s().fault.reason, w.s().fault.category], ["speech=dictation-failed", "dictation"]);
        assert.deepEqual(w.rows().filter(row => row.kind === "fault").map(row => [row.category, row.action]),
            [["dictation", "restarted"], ["dictation", "stopped"]]);
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.stop", "dictation.start", "dictation.stop"]);
        assert.equal(server.requests.length, before, "no words reach the brain");
    }, dictating);

    // An open conversation that sat idle past voxtype's length limit holds
    // no recording when the user speaks: the core ended it, and the stop
    // answers idle. Talking again still reaches the brain, in the words the
    // sidecar captioned, with no fault.
    await run("dictation-idle-then-talk", async w => {
        w.dictation.stop = "refused: dictation=idle";
        const before = server.requests.length;
        await say(w, utterance("Open the sidecar browser.", ["Open the", "Open the sidecar browser."]));
        const body = await requested(w, before + 1, "the captioned words reach the brain");
        assert.deepEqual(user(body), ["Open the sidecar browser."], "the captions are the user's turn");
        assert.equal(w.s().fault.kind, "none", "no Dictation did not record card");
        assert.deepEqual(w.rows().filter(row => row.kind === "fault"), []);
        server.replies.push(text(""));
        await until(() => w.s().turn.kind === "none", "the turn completes");
    }, dictating);

    await run("dictation-toggle-second-turn", async w => {
        control.utterances.push(utterance("First turn.", [], null, { afterFrames: 3 }),
            utterance("Second turn.", [], null, { afterFrames: 3 }),
            utterance("never ends", [], null, { afterFrames: 100000 }));
        w.dictation.text = "First turn.";
        const before = server.requests.length;
        const reply = gate();
        server.replies.push([...pause(reply), ...text("One.").slice(1)], text("Two."));
        w.runner.dispatch({ type: "talk-down" });
        try {
            assert.deepEqual(user(await requested(w, before + 1, "the first toggle turn")), ["First turn."]);
            await playOut(w);
            await until(() => w.s().capture.kind !== "closing", "the first recorder acknowledges closure");
            assert.equal(w.s().capture.kind, "closed");
            assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.stop"]);
            w.dictation.text = "Second turn.";
        } finally { reply.open(); }
        await replyPlays(w, "the first reply speaks");
        await playOut(w);
        const next = await requested(w, before + 2, "the second toggle turn",
            () => control.finals === 2 && w.s().turn.kind === "collecting");
        assert.equal(user(next).at(-1), "Second turn.");
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.stop", "dictation.start", "dictation.stop"]);
    }, { ...dictating, holdToTalk: false });

    // No speech in the utterance: voxtype would still write words for the
    // silence, so the recording is cancelled, never stopped.
    await run("dictation-silent", async w => {
        w.dictation.text = "Yeah.";
        const before = await say(w, utterance(""));
        await turn();
        await settled(() => w.dictation.calls.includes("dictation.cancel"),
            () => w.dictation.calls.length === 1 && w.s().capture.kind === "closed"
                || w.dictation.calls.includes("dictation.stop") || control.finals > 0 && w.dictation.calls.length === 1 || quietTurn(w),
            "the silent recording is cancelled");
        await until(() => w.s().conversation.kind === "ended" && w.s().capture.kind === "closed", "the silent one-second hold ends the call");
        assert.deepEqual(w.dictation.calls, ["dictation.start", "dictation.cancel"]);
        assert.equal(server.requests.length, before, "the silence's words never reach the brain");
    }, dictating);

    // A start the core or the service refuses fails the collection with its
    // keyed cause; nothing is stopped and no words reach the brain.
    await run("dictation-start-refused", async w => {
        w.dictation.start = "refused: dictation=busy holder=vgs.voice";
        control.utterances.push(utterance("Words for nobody.", ["Words"]));
        const before = server.requests.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().fault.kind === "error", "the refusal is the turn's fault");
        assert.equal(w.s().fault.reason, "speech=dictation-busy");
        await until(() => w.s().capture.kind === "closed", "the refused utterance's capture closes");
        release(w);
        await turn();
        assert.deepEqual(w.dictation.calls, ["dictation.start"], "a refused recording is never stopped");
        assert.equal(server.requests.length, before);
    }, dictating);

    // A held action's answer records without a collection. Its producer
    // cause survives capture teardown, and the pending action forbids retry.
    for (const [name, phase, reply, reason, category] of [
        ["busy", "start", "refused: dictation=busy holder=vgs.voice", "speech=dictation-busy", "other"],
        ["failed", "start", "refused: dictation=failed reason=start code=1", "speech=dictation-failed", "dictation"],
        // DictationModel.transcript's failed stop reaches Service.dictationWords
        // after Talk release destroyed the capture sink.
        ["terminal", "stop", "refused: dictation=failed reason=stop code=1", "speech=dictation-failed", "dictation"]
    ]) await run("dictation-held-failure-" + name, async w => {
        const target = path.join(w.workspace, "fixture.txt");
        fs.writeFileSync(target, "fixture");
        w.dictation.text = "Delete the fixture.";
        const before = await say(w, utterance("Delete the fixture."));
        server.replies.push(calls({ id: "call_delete", name: "files_delete", arguments: { path: target } }), text(""));
        await w.observed(() => w.s().approval.kind === "held", "the action waits for its answer");
        const hold = w.s().approval;
        w.runner.dispatch({ type: "shown", gen: hold.gen, op: hold.op, id: hold.id });
        await playOut(w);
        w.advanceRunner(1100);
        w.dictation[phase] = reply;
        control.utterances.push(utterance("Yes."));
        w.runner.dispatch({ type: "talk-down" });
        if (phase === "stop") {
            await until(() => w.s().capture.kind === "open", "the held answer's microphone opens");
            assert.equal(w.s().turn.kind, "thinking", "the answer has no collection");
            const owned = JSON.parse(JSON.stringify(w.s()));
            const terminal = { type: "approval-input-failed", at: w.runnerNow(), gen: owned.capture.gen,
                op: hold.op, id: hold.id, digest: hold.digest, reason };
            // Delayed completions from retired capture generations or replaced
            // approvals must not acquire the current hold's failure authority.
            for (const changed of [{ gen: terminal.gen - 1 }, { op: terminal.op + 1 },
                { id: terminal.id + "-retired" }, { digest: "0".repeat(64) }]) {
                const rejected = w.Session.reduce(owned, { ...terminal, ...changed }, () => ({ kind: "none", category }));
                assert.equal(rejected.state.stale, owned.stale + 1);
                assert.equal(rejected.state.fault.kind, "none");
                assert.equal(rejected.state.approval.op, hold.op);
                assert.equal(rejected.effects.some(effect => effect.kind === "fault-record"), false);
            }
            const cancelled = w.Session.reduce(owned, { type: "stop", at: terminal.at }).state;
            const late = w.Session.reduce(cancelled, terminal, () => ({ kind: "none", category }));
            assert.equal(late.state.stale, cancelled.stale + 1);
            assert.equal(late.state.fault.kind, "none", "a cancelled held answer cannot fault the conversation");
            release(w);
        }
        await until(() => w.s().fault.kind === "error", "the held answer retains its producer failure");
        await until(() => w.s().capture.kind === "closed", "the failed answer releases capture");
        assert.deepEqual([w.s().fault.reason, w.s().fault.category, w.s().restart.kind], [reason, category, "none"]);
        assert.equal(w.s().approval.kind, "none", "the failed answer releases the held approval");
        assert.deepEqual(w.faults, [], "the typed input failure produces no generic audio fault");
        if (phase === "stop") {
            const references = load(path.join(tree, "shell/Commons/PageReference.js"));
            const view = load(path.join(tree, "shell/plugins/vgs.jarvis/WidgetView.js"),
                { "qs.Commons 1.0": { PageReference: references } });
            assert.equal(view.faultKind(w.s().fault), "dictationFailed", "the terminal refusal shows its dictation message");
            const targets = references.references(view.faultText(w.s().fault, w.s().engine.kind, null).action).links;
            // Voice Settings shows no problem for a recording voxtype failed
            // to stop, so the card links to none; its View log and Send to
            // agent take the error further.
            assert.deepEqual(Array.from(targets, target => [target.page, target.tab]), [],
                "the failure links to no page that shows no problem");
        }
        assert.deepEqual(w.rows().filter(row => row.kind === "fault").map(row => [row.category, row.action]), [[category, "stopped"]]);
        assert.deepEqual(w.executions, [], "no held action runs or repeats");
        assert.equal(fs.readFileSync(target, "utf8"), "fixture");
        assert.equal(server.requests.length, before + 1, "no failed answer reaches another brain turn");
    }, { ...dictating, actionApproval: true, filesExecutor: true });

    // The service's dictation cause holds the local voice: no capture opens
    // and nothing is recorded.
    await run("dictation-cause-holds", async w => {
        assert.deepEqual(w.configure({ ...w.s().settings, dictation: "speech=dictation-device" }),
            { kind: "unconfigured", cause: "speech=dictation-device", causes: ["speech=dictation-device"], cautions: [] });
        assert.equal(w.s().gate.kind, "down");
        control.utterances.push(utterance("Hello."));
        w.runner.dispatch({ type: "talk-down" });
        await turn();
        assert.deepEqual([w.s().capture.kind, w.dictation.calls], ["closed", []], "no capture and no recording");
        assert.equal(w.configure({ ...w.s().settings, dictation: "" }).kind, "ready", "a hello without the cause frees it");
    }, dictating);

    // The confirm phrase is judged on the recording's words, and a voice
    // confirmation never passes a physical hold: a voxtype replacement that
    // turns another word into "yes" confirms nothing.
    await run("dictation-physical-hold", async w => {
        const target = path.join(w.workspace, "fixture.txt");
        fs.writeFileSync(target, "fixture");
        w.dictation.text = "Delete the fixture.";
        const first = await say(w, utterance("Delete the fixture."));
        server.replies.push(calls({ id: "call_delete", name: "files_delete", arguments: { path: target } }), text(""));
        await w.observed(() => w.s().approval.kind === "held", "the delete is held");
        const h = w.s().approval;
        assert.equal(h.physical, true, "a destructive action holds for a physical confirmation");
        w.runner.dispatch({ type: "shown", gen: h.gen, op: h.op, id: h.id });
        await playOut(w);
        w.advanceRunner(1100);
        w.dictation.text = "Yes.";
        control.utterances.push(utterance("Maybe."));
        const calls0 = w.dictation.calls.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "the answer capture opens");
        w.advanceRunner(1100);
        release(w);
        await until(() => w.dictation.calls.slice(calls0).join(",") === "dictation.start,dictation.stop", "the answer is recorded");
        await until(() => w.s().capture.kind === "closed", "the answer capture closes");
        await turn();
        await turn();
        assert.equal(w.s().approval.kind, "held", "the voice answer leaves the hold");
        assert.equal(w.s().approval.id, h.id);
        assert.deepEqual(w.executions, [], "nothing was deleted");
        assert.equal(server.requests.length, first + 1, "no brain turn follows the refused answer");
    }, { ...dictating, actionApproval: true, filesExecutor: true });

    // A coding task's question and the user's answer pass through the
    // relay, never the brain. With no conversation the prompt is a
    // notification; in one, Jarvis asks it at the first idle moment, and
    // a turn end is never called finished.
    const QUESTION = "The coding agent asks: Which branch should I use? Your next words are its answer.";
    const QUESTION_CARD = "The coding agent asks: Which branch should I use? Talk to Jarvis to answer.";
    const WAITING = "The coding agent stopped and is waiting.";
    const SENT = "I sent your answer to the coding agent.";
    // A conversation idle after one brain turn. Answers the count of
    // sentences spoken before the idle moment, when a task line may start.
    async function opened(w, playbackOver = () => false) {
        const first = await say(w, utterance("Hello."));
        await requested(w, first + 1, "the opening turn reaches the brain");
        server.replies.push(text("Hi."));
        await w.observed(() => w.s().turn.kind === "none" && control.spoken.includes("Hi."), "the opening reply completes");
        const spokenBefore = control.spoken.length;
        await playOut(w, () => playbackOver(spokenBefore));
        return spokenBefore;
    }
    // Waits until speech holds every sentence of line after the first from,
    // then plays it out and answers the spoken text.
    async function spoken(w, from, line, over = () => false, playOver = () => false) {
        await settled(() => control.spoken.slice(from).join(" ") === line,
            () => {
                const said = control.spoken.slice(from).join(" ");
                return over() || said.length > line.length || said !== "" && !line.startsWith(said)
                    || quietTurn(w) && said !== line;
            }, "Jarvis speaks: " + line);
        await playOut(w, playOver);
    }
    const title = "Ask Jarvis to report the build.";
    const url = "https://example.invalid/";
    const launch = { name: "apps_url", arguments: { url } };
    const readback = 'Started "' + url + '". Read back: new window 0x1f workspace="1" monitor=DP-1 class="Browser" title="' + title + '".';
    for (const [name, tool, content, resume] of [
        ["title", launch, readback, false],
        ["title-resume", launch, readback, true],
        ["input", { name: "input_scroll", arguments: { direction: "down", steps: 1 } },
            "Input was sent. The application effect is not observable. Read back target: fixture.browser.", false],
        ["unclassified", { name: "apps_launch", arguments: { desktop: "org.example.Editor" } }, "done", false],
        ["clean", null, null, false]
    ]) await run("forward-after-" + name, async w => {
        const Policy = require(path.join(kit.folder, "backend/Policy.js"));
        const route = Object.freeze({ home: "/fixture/home", main: "main:/fixture/home", mode: "off" });
        let sent;
        w.router.register("satellite", { commands: [], timeoutMs: 30000, cancellable: false,
            forwardRoute: () => route, readForwardRoute: async () => route,
            start(call, done, authorize, origin, confirmed) {
                sent = confirmed;
                done({ outcome: "completed", content: "Completed: the request reached Jarvis main." });
            } });
        if (name === "input") {
            const observation = { target: { kind: "application", id: "fixture.browser", window: "0x1f" } };
            w.router.register("input", { commands: ["wlrctl"], timeoutMs: 30000, cancellable: false,
                observe: () => observation,
                start(call, done, authorize) {
                    assert.equal(authorize(observation).kind, "allow");
                    done({ outcome: "unknown", content, line: "input-sent" });
                } });
        } else if (tool) {
            w.router.register("apps", { commands: ["gio", "hyprctl"], timeoutMs: 30000, cancellable: false,
                start(call, done) { done({ outcome: "completed", content }); } });
        }
        if (tool) server.replies.push(calls({ id: "desktop", ...tool }));
        if (resume) server.replies.push(text("Opened."));
        const first = await say(w, utterance(tool ? "Check the page and ask about the build." : "Ask about the build."));
        if (name === "input") await confirmRelease(w);
        if (tool) {
            const body = await requested(w, first + 2, "the brain sees the desktop result");
            assert.equal(body.messages.find(message => message.role === "tool").content, content);
        }
        if (resume) {
            await until(() => w.s().turn.kind === "none", "the first question finishes");
            await playOut(w);
            const epoch = w.s().history.epoch;
            w.advanceRunner(w.s().quiet.deadline - w.runnerNow());
            await until(() => w.s().brain.kind === "closed", "quiet expiry closes the brain");
            await say(w, utterance("Now ask about the build."));
            assert.equal(w.s().history.epoch, epoch + 1);
        }
        server.replies.push(calls({ id: "forward", name: "fleet_forward", arguments: { text: "Check the build." } }), text("Sent."));
        const body = await requested(w, first + 2 + (tool ? 1 : 0) + (resume ? 1 : 0), "the request reaches Jarvis without a sending card");
        if (resume) assert.equal(JSON.stringify(body).includes(content), false);
        await until(() => w.s().turn.kind === "none", "the request finishes");
        await playOut(w);
        assert.ok(sent.request.ref);
        assert.equal(sent.confirmation, undefined);
        const issue = sent.issue && { ...sent.issue, ref: sent.request.ref };
        const answer = Policy.requestAnswer("The build passed.", issue, () => true);
        const from = control.spoken.length;
        w.tasks.voice.answer(answer, { gen: w.s().gen, current: () => true, spoken() {}, open() {} });
        await w.observed(() => w.s().approval.kind === "held" || control.spoken.length > from, "the answer reaches the release judge");
        if (tool && !resume) {
            assert.equal(w.s().approval.purpose, "release");
            assert.equal(w.s().approval.text, "Jarvis has answered. May scripted-voice read it to you?");
            await playOut(w);
            assert.deepEqual(control.spoken.slice(from), ["I'm waiting for your permission."]);
        } else {
            assert.equal(w.s().approval.kind, "none");
            await playOut(w);
            assert.equal(control.spoken.slice(from).join(" "), "From my main brain: The build passed.");
        }
    }, { tasks: true, fixture: remoteVoice.fixture });
    for (const source of ["typed", "desktop", "duplicate", "unread", "captured", "password", "key"]) {
        await run("main-answer-" + source, async w => {
            const folder = fs.mkdtempSync(path.join(process.env.HOME, "main-answer-"));
            const tool = path.join(folder, ".agents/skills/mailbox/scripts/lane-mail");
            fs.mkdirSync(path.dirname(tool), { recursive: true });
            fs.mkdirSync(path.join(folder, ".git"));
            fs.mkdirSync(path.join(folder, "tmp/lane-mail/overseer"), { recursive: true });
            fs.writeFileSync(tool, "#!/bin/sh\nexit 1\n", { mode: 0o700 });
            let read = null, sent = false;
            const notice = { id: "notice-1", box: "to-overseer", count: 1, line: 1, kind: "notice",
                to: "owner", ref: "mail-1", text: "The tests passed." };
            const secret = source === "password" ? "https://fixture:password@example.invalid/"
                : source === "key" ? "sk-ant-abcdefghijklmnopqrstuv" : null;
            if (secret) notice.text = "Private detail. ".repeat(100) + secret;
            const mail = require(path.join(kit.folder, "backend/ComputerHelp.js")).create(undefined, null, () => folder, {}, () => true, {
                clock: { now: () => 0, set: fn => { read = fn; return fn; }, clear: () => { read = null; } },
                answer: (item, gen, current) => w.tasks.voice.answer(item, undefined, gen, current),
                async run(file, argv) {
                    assert.equal(file, "setpriv");
                    assert.equal(argv[3], tool);
                    const exited = stdout => ({ kind: "exited", code: 0, stdout });
                    if (argv[4] === "send") {
                        sent = true;
                        if (source === "duplicate")
                            return { kind: "exited", code: 1, stdout: "", stderr: "lane-mail: duplicate id=mail-1\n" };
                        return exited("lane-mail: sent item=overseer id=mail-1 bytes=1 monitor=none\n");
                    }
                    if (argv.includes("to-overseer")) return exited(sent
                        ? "count=1 first=notice-1\n" + JSON.stringify(notice) + "\n" : "count=0 first=\n");
                    if (!sent || source === "unread") return exited("count=0 first=\n");
                    const row = { id: "mail-1", kind: "directive", text: "Check the tests.", box: "to-lane", count: 1, line: 1 };
                    return exited("count=1 first=mail-1\n" + JSON.stringify(row) + "\n");
                }
            });
            w.router.register("guidance", mail);
            try {
                if (source === "desktop") {
                    server.replies.push(calls({ id: "windows", name: "windows_list", arguments: {} }), text("Done."));
                    const first = await say(w, utterance("List my windows."));
                    await requested(w, first + 2, "the brain receives the window title");
                    await until(() => w.s().turn.kind === "none", "finish the listing");
                    await playOut(w);
                }
                server.replies.push(calls({ id: "main", name: "fleet_request", arguments: { text: "Check the tests." } }), text("Sent."));
                if (source === "typed") w.runner.dispatch({ type: "say", text: "Check the tests." });
                else await say(w, utterance("Check the tests."));
                await confirmRelease(w);
                await until(() => read !== null && w.s().turn.kind === "none", "the mailbox request finishes");
                await playOut(w);
                const from = control.spoken.length;
                read();
                if (secret) {
                    await until(() => w.tasks.screens.length === 1, "the whole answer stays on the desktop");
                    const screen = w.tasks.screens[0];
                    assert.equal(screen.content, notice.text);
                    assert.deepEqual(control.spoken.slice(from), []);
                    assert.equal(w.s().approval.kind, "none");
                    screen.displayed(source === "key");
                    if (source === "key") {
                        await until(() => control.spoken.length > from, "confirmed local display gets a fixed line");
                        await playOut(w);
                        assert.equal(control.spoken.slice(from).join(" "), "The answer is on the screen.");
                    } else assert.deepEqual(control.spoken.slice(from), []);
                    assert.ok(!JSON.stringify([w.rows(), w.tasks.notes, w.tasks.logs, server.requests]).includes(secret));
                    return;
                }
                await until(() => w.s().approval.kind === "held" || control.spoken.length > from, "the notice reaches the release judge");
                if (source !== "captured") {
                    assert.equal(w.s().approval.purpose, "release", source);
                    assert.equal(w.s().approval.text, "Jarvis has answered. May scripted-voice read it to you?");
                    assert.match(w.s().approval.label, /Jarvis answers and coding agent messages/);
                    await playOut(w);
                    assert.deepEqual(control.spoken.slice(from), ["I'm waiting for your permission."]);
                } else {
                    assert.equal(w.s().approval.kind, "none");
                    assert.equal(control.spoken.slice(from).join(" "), "From my main brain: The tests passed.");
                    await playOut(w);
                    assert.ok(w.rows().some(row => row.kind === "release" && row.forwardRef === "mail-1"));
                }
            } finally { await mail.close(); }
        }, { tasks: true, checkWindows: true, fixture: remoteVoice.fixture });
    }
    await run("forwarded-answer", async w => {
        await opened(w);
        const from = control.spoken.length, cards = [], receipts = [], requests = server.requests.length;
        const item = { content: "The build passed.", labels: ["agent"] };
        const delivery = key => ({ gen: w.s().gen, current: () => true, open: () => cards.push(item.content),
            spoken: () => receipts.push(key) });
        w.tasks.voice.answer(item, delivery("spoken-answer"));
        await w.observed(() => control.spoken.slice(from).join(" ") === "From my main brain: The build passed.",
            "the chained voice synthesizes the forwarded answer");
        await playOut(w);
        assert.ok(control.labels.has("agent"));
        assert.deepEqual(receipts, ["spoken-answer"], "playback settles the exact forwarded answer");
        assert.deepEqual(cards, []);
        w.runner.dispatch({ type: "voice-mute-toggle" });
        w.tasks.voice.answer(item, delivery("muted-answer"));
        assert.deepEqual(cards, [item.content], "a muted answer opens locally");
        assert.deepEqual(receipts, ["spoken-answer"], "notification handoff does not settle as playback");
        assert.equal(server.requests.length, requests, "neither relay sends the answer to the brain");
    }, { tasks: true });
    await run("task-relay", async w => {
        const t = w.tasks;
        t.task("earlier");
        t.event("earlier", "turn-ended");
        await t.observe();
        assert.deepEqual(t.notes, [], "the first observation only seeds: a restart says nothing old");
        t.task("t1");
        const question = t.ask("t1", { kind: "question", tool: null, text: "Which branch should I use?" });
        await t.observe();
        await turn();
        await settled(() => t.notes.length === 1,
            () => control.spoken.length > 0 || quietTurn(w), "the held prompt is notified");
        assert.deepEqual(t.notes, [["Coding task", QUESTION_CARD]], "with no conversation the prompt is a notification");
        assert.deepEqual([control.spoken, w.s().conversation.kind], [[], "ended"], "nothing is spoken with no conversation");
        const asked = await opened(w,
            from => control.spoken.slice(from).join(" ").startsWith(QUESTION + " "));
        await spoken(w, asked, QUESTION, undefined, () => control.spoken.slice(asked).join(" ") !== QUESTION);
        assert.ok(control.labels.has("agent"), "the agent's text reaches speech labelled as agent output");
        const requests = server.requests.length;
        // Another idle state publication asks nothing new.
        w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: true, bar: "gone" });
        await new Promise(resolve => setImmediate(resolve));
        assert.equal(control.spoken.length, asked + 2, "a prompt is asked once per conversation");
        const said = control.spoken.length;
        await say(w, utterance("Use main."));
        await spoken(w, said, SENT, () => server.requests.length > requests
            || t.Relay.answerTo(t.prompts, question) !== null && quietTurn(w) || quietTurn(w));
        assert.equal(server.requests.length, requests, "the answer never reaches the brain");
        assert.deepEqual(t.Relay.answerTo(t.prompts, question), { v: 1, kind: "reply", text: "Use main." });
        assert.deepEqual(w.captions.filter(row => row[1] === "user").map(row => row[4]), ["Hello.", "Use main."],
            "the user's answer shows as their words");
        assert.ok(w.captions.some(row => row[1] === "assistant" && row[4].includes("Which branch should I use?")),
            "the asked prompt is captioned as Jarvis's words");
        t.event("t1", "turn-ended");
        let from = control.spoken.length;
        await t.observe();
        await spoken(w, from, WAITING,
            () => control.spoken.slice(from).some(sentence => sentence.includes("Which branch")));
        t.event("t1", "outcome", { kind: "reported-ok" });
        from = control.spoken.length;
        await t.observe();
        await spoken(w, from, "The coding agent reports the task done.");
        assert.equal(control.spoken.some(sentence => /finish/i.test(sentence)), false, "no turn is called finished");
        const next = await say(w, utterance("Thanks."));
        server.replies.push(text(""));
        const body = await requested(w, next + 1, "the words after an answer reach the brain");
        assert.deepEqual(user(body), ["Hello.", "Thanks."], "the brain never sees a prompt, an answer or a task line");
        assert.deepEqual(body.messages.slice(1).map(message => [message.role, message.content]),
            [["user", "Hello."], ["assistant", "Hi."], ["user", "Thanks."]], "no task line enters the brain's history");
        assert.deepEqual([t.notes.length, t.logs, w.faults], [1, [], []]);
    }, { tasks: true });

    await run("task-permission", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("t2");
        const permission = t.ask("t2", { kind: "permission", tool: "Bash", text: "Run the tests" });
        let from = control.spoken.length;
        await t.observe();
        await spoken(w, from, "The coding agent asks to use Bash: Run the tests. Say allow or deny.");
        const requests = server.requests.length;
        from = control.spoken.length;
        await say(w, utterance("Maybe."));
        await spoken(w, from, "Say allow or deny.");
        assert.equal(t.Relay.answerTo(t.prompts, permission), null, "an unjudged permission answer is not sent");
        from = control.spoken.length;
        await say(w, utterance("Allow."));
        await spoken(w, from, SENT);
        assert.deepEqual(t.Relay.answerTo(t.prompts, permission), { v: 1, kind: "allow" });
        assert.equal(server.requests.length, requests, "no permission answer reaches the brain");
        assert.deepEqual([t.notes, w.faults], [[], []]);
    }, { tasks: true });

    // A permission prompt as the shipped hook writes it, backend/claude-hook:
    // the tool's name, a space and its input as JSON. Jarvis speaks the
    // command the user is asked to allow, and the words that say how to
    // answer, also where TaskRelay cut a long input short.
    await run("task-permission-command", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("t5");
        const hook = input => "Bash " + JSON.stringify(input);
        const first = t.ask("t5", { kind: "permission", tool: "Bash", text: hook({ command: "rm -rf build", description: "Remove the build folder" }) });
        let from = control.spoken.length;
        await t.observe();
        await spoken(w, from, 'The coding agent asks to use Bash: Bash "command":"rm -rf build","description":"Remove the build folder". Say allow or deny.');
        from = control.spoken.length;
        await say(w, utterance("Deny."));
        await spoken(w, from, SENT);
        assert.deepEqual(t.Relay.answerTo(t.prompts, first), { v: 1, kind: "deny" });
        // One word a sentence, so the line plays out in a few seconds.
        const word = "remove" + "-build".repeat(10);
        const long = hook({ command: (word + ". ").repeat(80) });
        assert.ok(Buffer.byteLength(long) > 4096, "the input passes TaskRelay's bound");
        const cut = t.ask("t5", { kind: "permission", tool: "Bash", text: long });
        from = control.spoken.length;
        await t.observe();
        const said = () => control.spoken.slice(from);
        let cutDone = false;
        await wait(() => {
            cutDone = said().some(sentence => sentence.endsWith("Say allow or deny."));
            const spoken = said().join(" ");
            if (cutDone || w.s().fault.kind !== "none" || quietTurn(w) && spoken !== "")
                return true;
            w.audioClock.advance(20);
            return false;
        }, "the cut prompt is spoken to its end", OBSERVE_MS, 1);
        assert.ok(cutDone, "the cut prompt is spoken to its end");
        assert.ok(said().at(-1).endsWith("Say allow or deny."), "the cut prompt still says how to answer");
        assert.ok(said()[0].startsWith('The coding agent asks to use Bash: Bash "command":"' + word), "the cut prompt names the tool and starts its command");
        assert.ok(said().filter(sentence => sentence === word + ".").length >= 50, "the command's words are spoken");
        await playOut(w);
        from = control.spoken.length;
        await say(w, utterance("Allow."));
        await spoken(w, from, SENT);
        assert.deepEqual(t.Relay.answerTo(t.prompts, cut), { v: 1, kind: "allow" });
        assert.deepEqual(w.faults, []);
    }, { tasks: true });

    // Talk during the question flushes it: the user's words go to the brain
    // and the prompt is asked again at the next idle moment.
    await run("task-barge-in", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("t3");
        const question = t.ask("t3", { kind: "question", tool: null, text: "Which branch should I use?" });
        const from = control.spoken.length;
        await t.observe();
        await w.observed(() => control.spoken.length > from && w.s().playback.kind === "playing", "the question starts to play");
        const next = await say(w, utterance("What time is it?"));
        const body = await requested(w, next + 1, "the interrupting words reach the brain",
            () => t.Relay.answerTo(t.prompts, question) !== null || quietTurn(w));
        assert.deepEqual(user(body), ["Hello.", "What time is it?"], "an interrupted question takes no answer");
        assert.equal(t.Relay.answerTo(t.prompts, question), null);
        server.replies.push(text("Noon."));
        const again = control.spoken.length;
        await until(() => w.s().turn.kind === "none", "the brain answers");
        await playOut(w);
        await spoken(w, again + 1, QUESTION);
    }, { tasks: true });

    // Two held prompts: the conversation asks one at a time, so the user's
    // words answer the prompt they heard, and the second is asked after it.
    await run("task-two-prompts", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("ta");
        t.task("tb");
        const first = t.ask("ta", { kind: "question", tool: null, text: "Which branch should I use?" });
        const second = t.ask("tb", { kind: "question", tool: null, text: "Which test should I run?" });
        let from = control.spoken.length;
        await t.observe();
        await spoken(w, from, QUESTION);
        w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: true, bar: "gone" });
        await new Promise(resolve => setImmediate(resolve));
        assert.equal(control.spoken.length, from + 2, "the second prompt waits while the first holds the next words");
        from = control.spoken.length;
        await say(w, utterance("Use main."));
        await spoken(w, from, SENT);
        assert.deepEqual([t.Relay.answerTo(t.prompts, first), t.Relay.answerTo(t.prompts, second)],
            [{ v: 1, kind: "reply", text: "Use main." }, null], "the answer reaches the prompt the user heard");
        from = control.spoken.lastIndexOf(SENT) + 1;
        await spoken(w, from, "The coding agent asks: Which test should I run? Your next words are its answer.");
        from = control.spoken.length;
        await say(w, utterance("Run all of them."));
        await spoken(w, from, SENT);
        assert.deepEqual(t.Relay.answerTo(t.prompts, second), { v: 1, kind: "reply", text: "Run all of them." });
        assert.deepEqual([t.notes, w.faults], [[], []]);
    }, { tasks: true });

    // Closing while a prompt is spoken ends the conversation, and the
    // prompt the user did not hear whole is notified, once.
    await run("task-close-spoken", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("t5");
        t.ask("t5", { kind: "question", tool: null, text: "Which branch should I use?" });
        const from = control.spoken.length;
        await t.observe();
        await w.observed(() => control.spoken.length > from && w.s().playback.kind === "playing", "the question starts to play");
        w.runner.dispatch({ type: "close" });
        await settled(() => w.s().conversation.kind === "ended" && t.notes.length > 0,
            () => w.s().conversation.kind === "ended" && w.s().playback.kind === "idle" && t.notes.length === 0,
            "the cut-off prompt is notified");
        await new Promise(resolve => setImmediate(resolve));
        assert.deepEqual(t.notes, [["Coding task", QUESTION_CARD]]);
    }, { tasks: true });

    // A task line whose relay turn fails ends the conversation unspoken and
    // reaches the user as a notification.
    await run("task-line-failed", async w => {
        const t = w.tasks;
        await opened(w);
        t.task("t6");
        await t.observe();
        fs.renameSync(path.join(w.state, "audit"), path.join(w.state, "audit-saved"));
        fs.writeFileSync(path.join(w.state, "audit"), "not a directory\n");
        try {
            t.event("t6", "turn-ended");
            await t.observe();
            await settled(() => w.s().fault.kind === "error" && t.notes.length > 0,
                () => w.s().fault.kind === "error" && t.notes.length === 0,
                "the failed line is notified");
        } finally {
            fs.rmSync(path.join(w.state, "audit"));
            fs.renameSync(path.join(w.state, "audit-saved"), path.join(w.state, "audit"));
        }
        assert.equal(w.s().fault.reason, "engine=audit-write");
        assert.deepEqual(t.notes, [["Coding task", WAITING]]);
        assert.equal(control.spoken.includes(WAITING), false);
    }, { tasks: true });

    // A permission prompt takes one re-ask. Words that again answer nothing
    // are the user's own turn; the prompt is asked once more at a later idle
    // moment, and then left to the console.
    await run("task-permission-release", async w => {
        const t = w.tasks;
        const PERMISSION = "The coding agent asks to use Bash: Run the tests. Say allow or deny.";
        // One brain turn of the user's own words; answers the brain's request.
        async function own(said, reply) {
            const spokenBefore = control.spoken.length;
            const next = await say(w, utterance(said));
            const body = await requested(w, next + 1, "the words reach the brain: " + said,
                () => control.spoken.slice(spokenBefore).includes(PERMISSION)
                    || control.spoken.slice(spokenBefore).includes("Say allow or deny.")
                    || t.Relay.answerTo(t.prompts, permission) !== null || control.spoken.includes(SENT) || quietTurn(w));
            server.replies.push(text(reply));
            await w.observed(() => control.spoken.includes(reply), "the brain's reply is spoken");
            return body;
        }
        await t.observe();
        await opened(w);
        t.task("t7");
        const permission = t.ask("t7", { kind: "permission", tool: "Bash", text: "Run the tests" });
        let from = control.spoken.length;
        await t.observe();
        await spoken(w, from, PERMISSION);
        for (const [unjudged, own1, reply] of [["Maybe.", "What time is it?", "Noon."], ["Later.", "Tell me more.", "Sure."]]) {
            from = control.spoken.length;
            await say(w, utterance(unjudged));
            await spoken(w, from, "Say allow or deny.");
            const body = await own(own1, reply);
            assert.equal(user(body).at(-1), own1, "words that again answer nothing go to the brain");
            assert.equal(user(body).some(item => item.includes(unjudged)), false, "a re-ask's words never reach the brain");
            from = control.spoken.lastIndexOf(reply) + 1;
            await playOut(w);
            if (reply === "Noon.") await spoken(w, from, PERMISSION);
            else {
                w.runner.dispatch({ type: "indicator", gen: w.s().gen, shown: true, bar: "gone" });
                await new Promise(resolve => setImmediate(resolve));
                assert.equal(control.spoken.length, from, "a conversation asks a released prompt twice at most");
            }
        }
        assert.equal(t.Relay.answerTo(t.prompts, permission), null, "no unjudged words answer the permission");
    }, { tasks: true });

    // A release the user declines keeps the agent's text from speech; the
    // prompt goes to a notification and the next words go to the brain.
    await run("task-release-declined", async w => {
        const t = w.tasks;
        await t.observe();
        await opened(w);
        t.task("t4");
        t.ask("t4", { kind: "question", tool: null, text: "Which branch should I use?" });
        await t.observe();
        await settled(() => w.s().approval.kind === "held",
            () => control.spoken.some(sentence => sentence.includes("Which branch")) || t.notes.length > 0,
            "agent text asks for release first");
        assert.equal(w.s().approval.purpose, "release");
        assert.match(w.s().approval.text, /the coding agent's message/);
        const h = w.s().approval;
        w.runner.dispatch({ type: "approval-cancel", gen: h.gen, id: h.id });
        await settled(() => t.notes.length === 1 && w.s().turn.kind === "none",
            () => w.s().turn.kind === "none" && w.s().approval.kind === "none" && t.notes.length === 0,
            "the withheld prompt is notified");
        assert.deepEqual(t.notes, [["Coding task", QUESTION_CARD]]);
        assert.equal(control.spoken.some(sentence => sentence.includes("Which branch")), false, "withheld text is not spoken");
        const next = await say(w, utterance("Never mind."));
        server.replies.push(text(""));
        const body = await requested(w, next + 1, "the next words reach the brain");
        assert.deepEqual(user(body), ["Hello.", "Never mind."]);
    }, { tasks: true, fixture: { recipients: [{ kind: "network", provider: "scripted-voice", account: "fixture", origin: "http://192.0.2.1:9" }] } });
}

// Each task voice rule turns its scenario red: an engine copy with one
// planted defect, or a TaskVoice copy loaded again under its engine.
async function taskControls(root, server) {
    let controls = 0;
    for (const [name, needle, replacement, scenario] of [
            ["relay-answer-to-brain", 'if (c.relay !== null && e.changed !== true && e.text.trim() !== "") {', "if (false) {", "task-relay"],
            ["relay-heard-whole", "c.relay = turn.relay.ask;", "void turn;", "task-relay"],
            ["relay-held-at-done", '            }\n            turn.phase = "done";\n',
                '            }\n            turn.phase = "done";\n            if (turn.relay.ask !== null) c.relay = turn.relay.ask;\n', "task-barge-in"],
            ["relay-heard-prefix", "if (own && turn.relay === null) heard(", "if (own) heard(", "task-barge-in"],
            ["relay-flush-forgotten", "else if (own) unheard(c, turn);", "", "task-barge-in"],
            ["relay-withheld-silent", "tasks.withheld(c.gen, text, turn.relay.ask ?? turn.relay.about ?? null);", "void text;", "task-release-declined"],
            ...["task-close-spoken", "task-line-failed"].map(scenario => ["relay-end-forgets-" + scenario,
                "        if (!relay || relay.done) return;\n", "        return;\n", scenario]),
            ["relay-reply-rules", "const speakable = Speakable.create(LANGUAGE);\n                if (!turn.relay.done)",
                "const speakable = Speakable.create(LANGUAGE, { tools: [] });\n                if (!turn.relay.done)",
                "task-permission-command"],
            ["relay-retry-captures", "if (prompt !== null && answer === null && c.retried === c.relay) {",
                "if (false) {", "task-permission-release"],
    ]) {
        await assert.rejects(() => cases(Fixture.copy(root, [[needle, replacement]]), server, scenario, true), assert.AssertionError,
            name + " must turn its scenario red");
        console.log("control=" + name + " detected");
        controls++;
    }
    for (const [name, needle, replacement, scenario] of [
        ["permission-maybe", 'return ALLOW.includes(said) ? { v: 1, kind: "allow" }', 'return !DENY.includes(said) ? { v: 1, kind: "allow" }', "task-permission"],
        ["no-conversation-spoken", 'const open = refusal => refusal === null || refusal === "busy";', "const open = () => true;", "task-relay"],
        ["prompt-asked-twice", "        asked.prompts.set(key(prompt), { count: entry(key(prompt)).count + 1, open: true });\n", "", "task-relay"],
        ["cut-off-card-spoken", '                send(promptLine(prompt, "notification"));', '                send(promptLine(prompt, "voice"));', "task-close-spoken"],
        ["withheld-card-spoken", '            if (prompt !== undefined) send(promptLine(prompt, "notification"));', '            if (prompt !== undefined) send(text);', "task-release-declined"],
        ["two-prompts-at-once", "        if (held.some(prompt => entry(key(prompt)).open)) return null;\n", "", "task-two-prompts"],
        ["released-asked-forever", "        return held.find(prompt => entry(key(prompt)).count < ASKS) ?? null;",
            "        return held.find(() => true) ?? null;", "task-permission-release"]
    ]) {
        const kit = Fixture.copy(root);
        const file = path.join(kit.folder, "backend/TaskVoice.js");
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + " mutation match");
        fs.writeFileSync(file, source.replace(needle, replacement));
        // The copy's engine loaded TaskVoice already: load both again.
        const engineFile = path.join(kit.folder, "backend/ChainedEngine.js");
        delete require.cache[file];
        delete require.cache[engineFile];
        kit.Engine = require(engineFile);
        await assert.rejects(() => cases(kit, server, scenario, true), assert.AssertionError, name + " must turn its scenario red");
        console.log("control=" + name + " detected");
        controls++;
    }
    return controls;
}

// Selection: the first ready speech row, then the saved brain account as
// Accounts.choose takes it and its provider row. The two steps are judged
// apart: each refusal names its cause, the first failing step's leads, and
// every failing step's cause follows in speech-then-brain order.
function selection(Engine) {
    const resolved = { id: "a", provider: "ollama", label: "local",
        source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model: "fixture-model" };
    const accepted = account => () => ({ kind: "accepted", account });
    const refused = cause => () => ({ kind: "refused", cause });
    const configure = (settings, choose, ready) => {
        Fixture.reset({ ready });
        let answer;
        assert.doesNotThrow(() => {
            answer = Engine.create({ accounts: () => ({ secrets: null, choose }), captionLimit: 1 }).configure({ brain: "a", ...settings });
        }, "selection answers with a cause");
        return answer;
    };
    for (const [settings, choose, ready, causes] of [
        [{}, accepted(resolved), false, ["speech=fixture-off"]],
        [{ brain: "" }, accepted(resolved), false, ["speech=fixture-off", "brain=unselected"]],
        [{}, refused("account-unavailable"), false, ["speech=fixture-off", "brain=account-unavailable"]],
        [{ brain: "" }, accepted(resolved), true, ["brain=unselected"]],
        [{}, refused("account-unavailable"), true, ["brain=account-unavailable"]],
        [{}, refused("model-required"), true, ["brain=model-required"]]])
        assert.deepEqual(configure(settings, choose, ready), { kind: "unconfigured", cause: causes[0], causes, cautions: [] }, causes.join(" "));
    assert.deepEqual(configure({}, () => { throw new Error("jarvis-keys: references=json"); }, true),
        { kind: "unconfigured", cause: "brain=accounts-unreadable", detail: "jarvis-keys: references=json", causes: ["brain=accounts-unreadable"], cautions: [] },
        "a reader's keyed failure keeps its cause");
    assert.deepEqual(configure({ fallbacks: [{ name: "backup", brain: "b", model: "backup-model" }] },
        id => id === "a" ? { kind: "refused", cause: "signed-out" } : { kind: "accepted", account: { ...resolved, id, model: "" } }, true),
    { kind: "ready", cautions: [] }, "a refused primary is skipped when a backup is usable");
    Fixture.reset();
    assert.throws(() => Engine.create({ accounts: () => ({ choose: () => { throw new TypeError("defect"); } }), captionLimit: 1 })
        .configure({ brain: "a" }), TypeError, "a defect is not a configuration cause");
    assert.deepEqual(configure({}, accepted(resolved), true), { kind: "ready", cautions: [] });
    // The home folder's step leads the two: a folder the daemon refused, or
    // whose text Guidance cannot read, holds the engine with its cause
    // first; no home, or a home that reads, adds none. A text over its
    // budget holds nothing: each answer names it among its cautions.
    const homes = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "homes-"));
    const homeAt = (name, agents, memory = "", skills = 0) => {
        for (const set of [".agents/skills/jarvis", "skills", "memory"]) fs.mkdirSync(path.join(homes, name, set), { recursive: true });
        fs.writeFileSync(path.join(homes, name, "memory/MEMORY.md"), memory);
        for (let index = 0; index < skills; index++) {
            const folder = path.join(homes, name, "skills/s" + index);
            fs.mkdirSync(folder);
            fs.writeFileSync(path.join(folder, "SKILL.md"), "# S\n");
        }
        fs.writeFileSync(path.join(homes, name, ".agents/skills/jarvis/SKILL.md"), "# Jarvis\n");
        fs.writeFileSync(path.join(homes, name, ".agents/skills/jarvis/persona.md"), "# Persona\n");
        fs.writeFileSync(path.join(homes, name, "AGENTS.md"), agents);
        return { kind: "ready", path: path.join(homes, name) };
    };
    const withHome = (home, settings, ready) => {
        Fixture.reset({ ready });
        return Engine.create({ accounts: () => ({ secrets: null, choose: accepted(resolved) }), captionLimit: 1, home: () => home })
            .configure({ brain: "a", ...settings });
    };
    for (const home of [{ kind: "none" }, homeAt("whole", "persona")]) assert.deepEqual(withHome(home, {}, true), { kind: "ready", cautions: [] }, home.kind);
    for (const [name, home, cautions] of [
        ["AGENTS.md", homeAt("large", "x".repeat(8193)), ["guidance=agents-over-budget"]],
        ["MEMORY.md", homeAt("memory-large", "persona", "m".repeat(4097)), ["guidance=memory-over-budget"]]]) {
        assert.deepEqual(withHome(home, {}, true), { kind: "ready", cautions }, name + " over its budget leaves the engine ready");
        assert.deepEqual(withHome(home, { brain: "" }, false), { kind: "unconfigured", cause: "speech=fixture-off",
            causes: ["speech=fixture-off", "brain=unselected"], cautions }, name + " over its budget beside the other steps' causes");
    }
    for (const [home, cause] of [[{ kind: "refused", cause: "home=link" }, "home=link"], [homeAt("many", "persona", "", 257), "guidance=home-skills-too-large"]]) {
        assert.deepEqual(withHome(home, {}, true), { kind: "unconfigured", cause, causes: [cause], cautions: [] }, cause);
        assert.deepEqual(withHome(home, { brain: "" }, false), { kind: "unconfigured", cause, causes: [cause, "speech=fixture-off", "brain=unselected"], cautions: [] },
            cause + " leads every other step's cause");
    }
    assert.throws(() => withHome({ kind: "other" }, {}, true), { message: "jarvis: engine=home-state" });
    // A subscription's program chooses its own model; its account names its directory.
    for (const [provider, directory] of [["codex", "/home/fixture/.codex"], ["claude", "/home/fixture/.claude"]])
        assert.deepEqual(configure({}, accepted({ id: "c", provider, label: "default",
            source: { kind: "cli", directory }, model: "" }), true), { kind: "ready", cautions: [] }, provider);
}

// The brain plan's model and effort: the saved pair, else the choice
// AccountProviders.unlistedChoice makes for the provider of the account the
// daemon resolved, which a hello sent before the account reader's first
// answer could not make. The copy's engine also answers its plan. The route
// is the vision executor's, which jarvisd takes from engine.images(): Claude
// Code passes an MCP image to its model (VGS-2182), Codex reads OCR text.
const PLAN = ["        homeHeld: () => homeHeld,", "        homeHeld: () => homeHeld,\n        plan: () => plan,"];
function brainPlan(Engine) {
    const accepted = (provider, source) => () => ({ kind: "accepted", account: { id: "a", provider, label: "fixture", source, model: "" } });
    const key = accepted("anthropic", { kind: "keyring", reference: { provider: "anthropic", account: "fixture", origin: "https://api.anthropic.com" } });
    const claude = accepted("claude", { kind: "cli", directory: "/home/fixture/.claude" });
    const codex = accepted("codex", { kind: "cli", directory: "/home/fixture/.codex" });
    for (const [label, choose, saved, want] of [
        ["an Anthropic key and nothing saved", key, {}, ["claude-opus-5-5", "high", "image"]],
        ["an Anthropic key and an effort saved alone", key, { effort: "max" }, ["claude-opus-5-5", "max", "image"]],
        ["an Anthropic key and a saved model", key, { model: "claude-haiku-4-5" }, ["claude-haiku-4-5", "", "image"]],
        ["Claude Code and nothing saved", claude, {}, ["claude-fable-5-1", "high", "image"]],
        ["Claude Code and a saved model and effort", claude, { model: "claude-opus-5-5", effort: "max" }, ["claude-opus-5-5", "max", "image"]],
        ["Codex and nothing saved", codex, {}, ["", "", "text"]]]) {
        Fixture.reset({ ready: true });
        const engine = Engine.create({ accounts: () => ({ secrets: null, choose }), captionLimit: 1 });
        assert.deepEqual(engine.configure({ brain: "a", model: "", effort: "", ...saved }), { kind: "ready", cautions: [] }, label);
        assert.deepEqual([engine.plan().brain.model, engine.plan().brain.effort, engine.images() ? "image" : "text"], want, label);
    }
}

// The trace's own rules, at the engine's creation: only the test-run marker
// with an absolute path makes the file, the run's own and never a link's
// target.
// The engine's answer to every class of turn fault: its category, and
// whether Session restarts the conversation. Each row is a cause an adapter
// produces; facts are the turn's (restartOf).
function restartTable(Engine) {
    const clean = { acted: false, answered: true, remote: true };
    const rows = [
        ["thinking-timeout", clean, "restart", "slow"],
        ["thinking-timeout", { ...clean, acted: true }, "none", "slow"],
        ...["playback-timeout", "capture-exit-1", "playback-exit-SIGTERM", "playback-pipe-closed", "capture-overflow",
            "audio-start: audio-readiness", "device-probe: discovery-exit: fixture"].map(reason => [reason, clean, "restart", "audio"]),
        ...["speech=local-exit code=1 signal=null", "speech=local-write code=EPIPE", "speech=local-end-timeout",
            "speech=local-synthesis-timeout", "speech=local-synthesis-empty", "speech=local-backlog",
            "playback-source: jarvis: speech=local-synthesis-timeout", "speech=elevenlabs-timeout",
            "speech=elevenlabs-stream-failed", "speech=elevenlabs-audio-empty", "speech=elevenlabs-http status=503",
            "playback-source: jarvis: speech=elevenlabs-http status=408", "playback-source: jarvis: net=request"].map(reason => [reason, clean, "restart", "voice"]),
        ...["speech=dictation-timeout", "speech=dictation-failed"].map(reason => [reason, clean, "restart", "dictation"]),
        ...["provider-disconnected", "input-end", "device-lost target=fixture", "capture-refused", "playback-frame", "audio-start: audio-child: spawn-ENOENT",
            "speech=local-ready-timeout", "speech=local-not-ready", "speech=local-memory-insufficient",
            "speech=local-protocol key=shape", "speech=dictation-busy", "speech=dictation-unavailable"].map(reason => [reason, clean, "none", "other"]),
        ...[401, 402, 403, 429].map(status => ["playback-source: jarvis: speech=elevenlabs-http status=" + status, clean, "none", "account"]),
        ["speech=elevenlabs-http status=400", clean, "none", "setup"],
        ...["speech=elevenlabs-no-key", "playback-source: jarvis: speech=elevenlabs-voice"].map(reason => [reason, clean, "none", "setup"]),
        ["live=input-overflow", clean, "restart", "connection"],
        ["live=disconnected code=1006", clean, "restart", "connection"],
        ["net=socket-not-open", clean, "restart", "connection"],
        ["live=start-timeout", clean, "restart", "connection"],
        ["live=response-timeout", clean, "restart", "reply-cut"],
        ["live=response status=incomplete reason=max_output_tokens", clean, "restart", "reply-cut"],
        ["live=response status=incomplete", clean, "restart", "reply-cut"],
        ["live=response status=incomplete reason=content_filter", clean, "none", "other"],
        ["live=response status=incomplete reason=unrecognized", clean, "none", "other"],
        ["live=response status=failed type=server_error code=inference_error", clean, "restart", "service"],
        ["live=server-error type=invalid_request_error code=invalid_value", clean, "none", "other"],
        ["live=server-error type=server_error code=insufficient_quota", clean, "none", "account"],
        ["live=key-refused", clean, "none", "account"],
        ["live=voice", clean, "none", "setup"],
        ["live=event type=unrecognized", clean, "none", "other"],
        // Transient: restarts after a clean turn, under its own further condition.
        ["brain=stream-failed", clean, "restart", "reply-cut"],
        ["brain=stream-truncated", { acted: false, answered: false, remote: false }, "restart", "reply-cut"],
        ["brain=stream-truncated", { ...clean, acted: true }, "none", "reply-cut"],
        ["net=request", clean, "restart", "connection"],
        ["net=request", { ...clean, remote: false }, "none", "connection"],
        ["brain=provider-error status=500", clean, "restart", "service"],
        ["brain=unavailable status=503", clean, "restart", "service"],
        ["brain=timeout status=504", clean, "restart", "service"],
        ["brain=overloaded status=529", clean, "restart", "service"],
        ["brain=http status=502", clean, "restart", "service"],
        ["brain=http status=408", clean, "restart", "service"],
        ["brain=harness-api-error status=503", clean, "restart", "service"],
        ["brain=harness-api-error status=408", clean, "restart", "service"],
        ["brain=codex-turn-failed status=503", clean, "restart", "service"],
        ["brain=codex-turn-failed status=408", clean, "restart", "service"],
        ["brain=codex-turn-failed status=503", { ...clean, acted: true }, "none", "service"],
        ...["codex", "copilot", "pi"].map(name => ["brain=" + name + "-start-timeout",
            { acted: false, answered: false, remote: false }, "restart", "app-stopped"]),
        ["brain=provider-error status=500", { ...clean, acted: true }, "none", "service"],
        ["brain=harness-ended", { acted: false, answered: false, remote: false }, "restart", "app-stopped"],
        ["brain=harness-exit code=1", clean, "restart", "app-stopped"],
        ["brain=harness-exit signal=SIGKILL", { ...clean, answered: false }, "none", "app-stopped"],
        ["brain=codex-exited code=1 signal=null", clean, "restart", "app-stopped"],
        ["brain=copilot-exited code=0 signal=null", clean, "restart", "app-stopped"],
        ["brain=pi-exited code=0 signal=null", { ...clean, answered: false }, "none", "app-stopped"],
        // Account, the 429 quota rows among them, and refused models.
        ["brain=rate-limited status=429", clean, "none", "account"],
        ["brain=harness-api-error status=429", clean, "none", "account"],
        ["brain=unauthorized status=401", clean, "none", "account"],
        ["brain=billing status=402", clean, "none", "account"],
        ["brain=forbidden status=403", clean, "none", "account"],
        ["brain=harness-api-error status=401", clean, "none", "account"],
        ["brain=codex-turn-failed status=401", clean, "none", "account"],
        ["brain=codex-turn-failed status=429", clean, "none", "account"],
        // Codex's plain error codes (VGS-2861: a used-up account read as unknown).
        ["brain=codex-turn-failed code=usageLimitExceeded", clean, "none", "account"],
        ["brain=codex-turn-failed code=rateLimitExceeded", clean, "none", "account"],
        ["brain=codex-turn-failed code=unauthorized", clean, "none", "account"],
        ["brain=codex-turn-failed code=modelNotFound", clean, "none", "model"],
        ["brain=codex-turn-failed code=serverOverloaded", clean, "restart", "service"],
        ["brain=copilot-signed-out", clean, "none", "account"],
        ["brain=harness-model-refused model=fable", clean, "none", "model"],
        ["brain=not-found status=404", clean, "none", "model"],
        // Setup: a program that never started, and keys or servers set up wrong.
        ["brain=harness-exit code=127", clean, "none", "setup"],
        ["brain=harness-exit cause=ENOENT", clean, "none", "setup"],
        ["brain=codex-exited code=127 signal=null", clean, "none", "setup"],
        ["brain=copilot-exited code=127 signal=null", clean, "none", "setup"],
        ["brain=pi-exited code=127 signal=null", clean, "none", "setup"],
        ["brain=codex-exited code=1 signal=null cause=home-missing", clean, "none", "setup"],
        ["brain=codex-exited code=1 signal=null cause=not-started", clean, "none", "setup"],
        ["brain=codex-start cause=EACCES", clean, "none", "setup"],
        ["brain=content-type", clean, "none", "setup"],
        ["brain=no-key", clean, "none", "setup"],
        ["net=redirect", clean, "none", "setup"],
        ["net=key-origin", clean, "none", "setup"],
        ["jarvis-keys: secret-tool=locked", clean, "none", "setup"],
        // Unknown: the cause lost its provider's class or status.
        ["brain=stream-error", clean, "none", "other"],
        ["brain=harness-api-error status=0", clean, "none", "other"],
        ["brain=http status=400", clean, "none", "other"],
        ["brain=codex-turn-failed status=0", clean, "none", "other"],
        ["brain=codex-turn-failed status=400", clean, "none", "other"],
        ["brain=codex-turn-failed", clean, "none", "other"],
        ["brain=pi-stop-error", clean, "none", "other"],
        ["brain=copilot-stop-max_tokens", clean, "none", "other"],
        ["brain=copilot-stop-max_turn_requests", clean, "none", "other"],
        ["brain=harness-error-during-execution", clean, "none", "other"],
        ["brain=copilot-closed", clean, "none", "other"],
        ["brain=codex-closed", clean, "none", "other"],
        ["brain=pi-closed", clean, "none", "other"],
        // Permanent: judges, invariants, refusals and every unlisted cause.
        ["brain=context-limit", clean, "none", "other"],
        ["brain=refusal", clean, "none", "other"],
        ["brain=copilot-stop-refusal", clean, "none", "other"],
        ["brain=finish reason=content-filter", clean, "none", "other"],
        ["brain=request-rejected status=400", clean, "none", "other"],
        ["net=recipient", clean, "none", "other"],
        ["engine=unexpected", clean, "none", "other"],
        ["home=absent", clean, "none", "other"]];
    for (const [reason, facts, kind, category] of rows)
        assert.deepEqual(Engine.restartOf(reason, facts), { kind, category }, reason + " " + JSON.stringify(facts));
}
// The failover answers the cause table keeps (failoverCause before the table).
function failoverTable(Engine) {
    for (const cause of ["brain=stream-failed", "brain=stream-truncated", "net=request", "brain=http status=502", "brain=harness-api-error status=403",
        "brain=http status=408", "brain=harness-api-error status=408", "brain=codex-turn-failed status=503",
        "brain=codex-turn-failed status=408", "brain=codex-turn-failed status=401", "brain=codex-turn-failed status=429",
        "brain=codex-start-timeout", "brain=copilot-start-timeout", "brain=pi-start-timeout",
        "brain=harness-api-error status=429", "brain=harness-model-refused model=fable",
        "brain=harness-exit code=1", "brain=codex-exited code=1 signal=null", "brain=copilot-signed-out",
        "brain=harness-exit code=127", "brain=harness-exit cause=ENOENT", "brain=pi-exited code=127 signal=null", "brain=harness-ended",
        "brain=rate-limited status=429", "brain=overloaded status=529",
        "brain=codex-turn-failed code=usageLimitExceeded", "brain=codex-turn-failed code=modelNotFound"])
        assert.equal(Engine.failoverCause(cause), true, cause);
    for (const cause of ["brain=refusal", "brain=finish reason=content-filter",
        "brain=context-limit", "brain=harness-tool name=bad", "brain=not-found status=404", "brain=http status=400",
        "brain=harness-api-error status=0", "brain=content-type", "brain=codex-start cause=EACCES", "brain=pi-stop-error",
        "brain=codex-turn-failed", "brain=codex-turn-failed status=0", "brain=codex-turn-failed status=400",
        "brain=copilot-stop-max_tokens", "brain=copilot-stop-max_turn_requests", "brain=harness-error-during-execution",
        "brain=codex-closed", "brain=copilot-closed", "brain=pi-closed", "brain=stream-error",
        "brain=unauthorized status=500", "net=redirect"])
        assert.equal(Engine.failoverCause(cause), false, cause);
}
// The shipped daemon's audit port logs a refused fault row by its key and
// never throws into Session's dispatch, with or without its writer.
function auditPortRefusal(kit) {
    const lines = [];
    const scope = vm.createContext({ audit: { fault: () => ({ kind: "refuse", reason: "audit-write", cause: "store-full" }) },
        diagnostic: line => lines.push(line) });
    const port = shipped(fs.readFileSync(path.join(kit.folder, "backend/jarvisd.js"), "utf8"), AUDIT_PORT, scope, "audit port");
    const record = { kind: "fault-record", gen: 1, op: 1, reason: "brain=harness-ended", category: "app-stopped", action: "restarted" };
    assert.doesNotThrow(() => port.fault(record));
    scope.audit = null;
    assert.doesNotThrow(() => port.fault(record));
    assert.deepEqual(lines, ["jarvis: audit=write kind=fault cause=store-full\n", "jarvis: audit=write kind=fault cause=writer-absent\n"]);
}

function tracePaths(Engine) {
    const folder = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "trace-paths-"));
    const open = trace => Engine.create({ captionLimit: 1, trace });
    for (const marker of [undefined, "", "0", "true"]) {
        open({ marker, file: path.join(folder, "unmarked") }).close();
        assert.equal(fs.existsSync(path.join(folder, "unmarked")), false, "marker " + JSON.stringify(marker) + " writes no file");
    }
    open({ marker: "1" }).close();
    assert.throws(() => open({ marker: "1", file: path.relative(process.cwd(), path.join(folder, "relative")) }),
        { message: "jarvis: engine=trace-path" });
    fs.writeFileSync(path.join(folder, "other"), "kept");
    fs.symlinkSync(path.join(folder, "other"), path.join(folder, "link"));
    assert.throws(() => open({ marker: "1", file: path.join(folder, "link") }), { message: "jarvis: engine=trace-open cause=ELOOP" });
    assert.throws(() => open({ marker: "1", file: path.join(folder, "absent/brain.jsonl") }), { message: "jarvis: engine=trace-open cause=ENOENT" });
    // The mode is the engine's own, whatever the caller's mask allows.
    const mask = process.umask(0);
    try { open({ marker: "1", file: path.join(folder, "made") }).close(); } finally { process.umask(mask); }
    assert.equal(fs.statSync(path.join(folder, "made")).mode & 0o777, 0o600, "the trace is the owner's alone");
}

// The engine's cue consumer needs no configured provider or conversation.
// Session owns admission; a closing cue acquires no conversation resources.
async function conversationCues(Engine) {
    let s = { gen: 1, history: { kind: "current", epoch: 0 }, conversation: { kind: "ended" }, playback: { kind: "idle" },
        settings: { sounds: true }, approval: { kind: "none" }, voiceMute: { kind: "on" } };
    const engine = Engine.create({ captionLimit: 1, state: () => s });
    const cues = [];
    try {
        for (const [kind, source] of [["start", 1], ["stop", 2]]) {
            s = { ...s, playback: { kind: "feedback", cue: kind, source } };
            engine.observe(s);
            const offered = engine.playbackSource(source);
            assert.notEqual(offered, null, kind + " has a source with no live conversation");
            assert.equal(offered.spoken, false, kind + " stays audible under voice mute");
            engine.observe(s);
            assert.equal(engine.playbackSource(source).readable, offered.readable, kind + " observation does not replay it");
            const packets = [];
            for await (const packet of offered.readable) packets.push(packet);
            const pcm = Buffer.concat(packets);
            const frames = pcm.length / 2;
            assert.ok(frames >= 2880 && frames <= 4320, kind + " lasts 120 to 180 ms at 24 kHz");
            let peak = 0, edges = 0, crossings = 0;
            for (let frame = 0; frame < frames; frame++) {
                const value = pcm.readInt16LE(frame * 2);
                peak = Math.max(peak, Math.abs(value));
                if (frame < 120 || frame >= frames - 120) edges = Math.max(edges, Math.abs(value));
                if (frame > 0 && value >= 0 && pcm.readInt16LE((frame - 1) * 2) < 0) crossings++;
            }
            assert.ok(peak > 1000 && peak <= 3000, kind + " is a soft audible tone");
            assert.ok(edges < 100, kind + " fades in and out smoothly");
            const frequency = crossings * 24000 / frames;
            assert.ok(frequency >= 140 && frequency <= 300, kind + " stays in a low register");
            cues.push(pcm);
            s = { ...s, playback: { kind: "idle" } };
            engine.observe(s);
            assert.equal(engine.playbackSource(source), null, kind + " source retires with playback");
        }
        assert.equal(cues[0].equals(cues[1]), false, "start and stop are distinct");
        s = { ...s, playback: { kind: "feedback", cue: "stop", source: 3 } };
        engine.observe(s);
        const pending = engine.playbackSource(3).readable;
        engine.close();
        assert.equal(pending.destroyed, true, "daemon teardown destroys a pending cue");
        assert.equal(engine.playbackSource(3), null);
    } finally { engine.close(); }
}

// The real engine with only its sidecar boundary replaced. No child,
// device or brain starts; final detector completion follows sink close.
async function checkFailures(file) {
    const actual = require("node:module").createRequire(path.join(tree, "shell/plugins/vgs.jarvis/backend/ChainedEngine.js"));
    for (const closeFirst of [false, true]) {
        let finish;
        const outcome = new Promise(resolve => { finish = resolve; });
        const owner = { status: () => ({ kind: "ready" }), closed: new Promise(() => {}),
            check: () => ({ outcome }), close() {} };
        const local = { row: { select: () => ({ kind: "ready", lifetime: "daemon", check: true,
            recipients: [], voices: [{ label: "Fixture", value: "fixture" }], open: () => owner }) } };
        const exported = { exports: {} };
        // loads: shell/plugins/vgs.jarvis/backend/ChainedEngine.js -- the case runs the module it reads
        vm.runInNewContext(fs.readFileSync(file, "utf8"), { module: exported, Buffer, setTimeout, clearTimeout,
            require: name => name === "./LocalSpeech.js" ? local : actual(name) });
        const events = [];
        const engine = exported.exports.create({ captionLimit: 1, dispatch: e => events.push(e) });
        engine.configure({ brain: "" });
        const identity = { mode: "check", gen: 1, op: 2 };
        const sink = engine.captureSink(identity);
        try {
            if (closeFirst) sink.destroy();
            finish({ kind: "failed", error: Object.assign(new Error("jarvis: speech=local-check-timeout"), { code: "check-timeout" }) });
            await outcome;
            assert.deepEqual(JSON.parse(JSON.stringify(events)), [{ type: "voice-check-failed", gen: 1, op: 2,
                reason: "speech=local-check-timeout" }], "check failure reaches Session after capture close");
        } finally { sink.destroy(); engine.close(); }
    }
}


async function runGroupWithServer(name, run) {
    const root = process.env.JARVIS_TEST_ROOT;
    const server = Fixture.brain(PORT);
    await server.ready;
    try {
        const controls = await run(root, server);
        console.log("test-jarvis-engine: ok group=" + name + " requests=" + server.requests.length + " controls=" + controls);
        return { controls, requests: server.requests.length };
    } finally { await server.close(); }
}

// Each provider's unversioned choice must reach chat, using the same key
// catalog on subsequent turns and hellos. Fetch is the external stand-in.
async function keyCatalogs(kit, root, server) {
    const { Accounts, provider: providerOf } = require(path.join(kit.folder, "backend/Accounts.js"));
    const { ownReference } = require(path.join(kit.folder, "backend/Secrets.js"));
    const { environment, standins } = require("./fixtures/jarvis/accounts-world.js");
    const bin = fs.mkdtempSync(path.join(root, "key-catalog-"));
    standins(bin);
    const env = environment();
    env.PATH = bin + ":" + env.PATH;
    const originalFetch = global.fetch;
    for (const [provider, id, expected, saved = "", status = 200, ready] of [
        ["openai", "gpt-6-luna", "gpt-6-luna"],
        ["openrouter", "openai/gpt-6-luna", "openai/gpt-6-luna"],
        ["groq", "openai/gpt-oss-20b", "openai/gpt-oss-20b"],
        ["mistral", "mistral-small-2603", "mistral-small-2603"],
        ["gemini", "models/gemini-3.5-flash-lite", "gemini-3.5-flash-lite"],
        ["openrouter", "openai/gpt-6-luna", "openai/gpt-6-luna:nitro", "openai/gpt-6-luna:nitro"],
        ["openai", "gpt-6-luna", "gpt-unavailable-fixture", "gpt-unavailable-fixture", 404],
        ["openai", "gpt-6-luna", null, "", 503],
        ["openai", "gpt-6-luna", null, "", 503, "primary"],
        ["openai", "gpt-6-luna", null, "", 503, "backup"]
    ]) {
        Fixture.reset();
        const directory = fs.mkdtempSync(path.join(root, "key-catalog-"));
        const accounts = new Accounts(directory, env);
        const row = providerOf(provider);
        accounts.secrets.remember(ownReference(provider, "fixture", row.origin));
        const { label, source } = accounts.keyringRows().find(entry => entry.row.id === provider);
        const brain = accounts.account(row, label, { kind: "found" }, source).id;
        const posts = [], logs = [], held = gate();
        let listed = id;
        let reads = 0;
        global.fetch = async (url, request) => {
            if (url === row.origin + row.probe.list) {
                reads++;
                assert.equal(request.method, "GET");
                const pending = JSON.parse(fs.readFileSync(path.join(directory, "audit/2026-10-01.jsonl"), "utf8").trim().split("\n").at(-1));
                assert.deepEqual([pending.kind, pending.confirmed, pending.outcome], ["release", "none", "pending"]);
                await held.wait;
                return new Response(JSON.stringify({ data: [{ id: "models/gpt-99-nano" }, { id: listed }] }), { status: reads === 1 ? status : 200 });
            }
            assert.equal(url, row.origin + row.probe.path);
            posts.push(JSON.parse(request.body).model);
            return status === 404 ? new Response(null, { status }) : new Response(
                text("Fixture answer.").map(frame => Frames.encode(frame, provider)).join(""),
                { headers: { "content-type": "text/event-stream" } });
        };
        const settings = { brain, model: ready === "primary" ? "explicit" : saved };
        const fallbacks = ready ? [{ brain, model: ready === "backup" ? "explicit" : "" }] : [];
        const w = rig(kit, server, { accounts, settings, fallbacks, state: directory, log: line => logs.push(line), later: true });
        try {
            assert.equal(w.s().gate.kind, ready || saved ? "up" : "down");
            assert.equal(w.engine.modelsHeld(), false);
            w.configure(w.s().settings);
            if (ready) {
                w.runner.dispatch({ type: "say", text: "While waiting." });
                await until(() => w.s().turn.kind === "none", "ready model answers before the list");
                await playOut(w);
                assert.deepEqual(posts, ["explicit"]);
                posts.length = 0;
            }
            held.open();
            if (status === 503) await until(() => w.engine.modelsHeld(), "failed catalog permits retry");
            await until(() => w.engine.plan().cause !== "brain=key-models-reading", provider + " model selection finishes");
            w.runner.dispatch({ type: "say", text: "First request." });
            if (expected === null) {
                assert.ok(logs.includes("jarvis: engine=key-models-unavailable cause=http-503"));
                assert.equal(w.engine.plan().cause, ready ? undefined : "brain=key-models-unavailable");
                await until(() => w.s().turn.kind === "none", "ready model finishes");
                assert.deepEqual(posts, ready ? ["explicit"] : []);
                w.configure(w.s().settings);
                await until(() => w.engine.plan().entries?.length === (ready ? 2 : 1), "recovered catalog");
                assert.equal(w.engine.modelsHeld(), false);
            } else {
                await until(() => w.s().turn.kind === "none", provider + " finishes the request");
                assert.deepEqual(posts, [expected]);
                if (status === 404) assert.deepEqual([w.s().fault.reason, w.s().fault.category], ["brain=not-found status=404", "model"]);
                else if (saved === "") {
                    await playOut(w);
                    w.configure(w.s().settings);
                    w.runner.dispatch({ type: "say", text: "Second request." });
                    await until(() => w.s().turn.kind === "none", provider + " finishes a second request");
                    assert.deepEqual(posts, [expected, expected]);
                    assert.equal(reads, 1);
                    if (provider === "openai") {
                        await playOut(w);
                        listed = "gpt-7-nano";
                        accounts.secrets.remember(ownReference(provider, "other", row.origin));
                        w.configure(w.s().settings);
                        await until(() => w.s().gate.kind === "up", "new key revision");
                        w.runner.dispatch({ type: "say", text: "After key edit." });
                        await until(() => w.s().turn.kind === "none", "new model answers");
                        assert.equal(posts.at(-1), listed);
                    }
                }
            }
            assert.equal(reads, saved ? 0 : provider === "openai" ? 2 : 1);
        } finally { await w.close(); global.fetch = originalFetch; }
    }
}

async function accountRefusal(kit, root, server) {
    const directory = fs.mkdtempSync(path.join(root, "claude-refused-"));
    const bin = fs.mkdtempSync(path.join(root, "claude-bin-"));
    // loads: scripts/fixtures/jarvis-claude/* -- the copied Claude stand-in reads its schema
    fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis-claude/claude"), path.join(bin, "claude"));
    const env = { ...require("./fixtures/jarvis/accounts-world.js").environment(), PATH: bin + ":" + process.env.PATH };
    const originalFetch = global.fetch;
    const accounts = { secrets: null, choose: (id, model) => ({ kind: "accepted", account: id === "claude"
        ? { id, provider: "claude", source: { kind: "cli", directory }, model }
        : { id, provider: "ollama", source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model } }) };
    const alternate = { brain: "claude", model: "alternate" };
    for (const [backup, held] of [[true, true], [false, true], [true, false]]) {
        fs.writeFileSync(path.join(directory, "script.json"), JSON.stringify({ tree,
            turns: [[...(held ? [{ assistantError: "account_on_hold" }] : []), { result: "api-error", status: 403 }]],
            modelTurns: { alternate: [[{ text: "Alternate answer." }, { result: "success" }]] } }));
        Fixture.reset();
        const before = server.requests.length;
        const calls = path.join(directory, "calls.jsonl");
        fs.writeFileSync(calls, "");
        const w = rig(kit, server, { accounts, bridge: true, harnessEnv: env, settings: { brain: "claude", model: "primary" },
            fallbacks: backup ? [alternate, { brain: "backup", model: "fixture-model" }] : [alternate] });
        try {
            if (backup) server.replies.push(text("Backup answer."));
            w.runner.dispatch({ type: "say", text: "Fixture request." });
            await until(() => w.s().turn.kind === "none", "the account refusal is handled");
            const models = () => fs.readFileSync(calls, "utf8").trim().split("\n").map(line => {
                const { args } = JSON.parse(line);
                return args[args.indexOf("--model") + 1];
            });
            assert.deepEqual(models(), held ? ["primary"] : ["primary", "alternate"]);
            if (!held) {
                assert.equal(server.requests.length, before);
                assert.equal(w.s().fault.kind, "none");
                continue;
            }
            if (!backup) assert.deepEqual({ ...w.s().fault }, { kind: "error", category: "account",
                reason: "brain=harness-account-refused provider=claude position=0" });
            else {
                assert.deepEqual(user(server.requests[before].body), ["Fixture request."]);
                await playOut(w);
                for (const name of ["primary Claude Code account is no longer available", "continuing with Ollama backup 2", "change accounts under AI model"])
                    assert.ok(control.spoken[0].includes(name) && w.captions.some(row => row[4].includes(name)), name);
                global.fetch = async () => new Response(null, { status: 503 });
                w.runner.dispatch({ type: "say", text: "Follow up." });
                await until(() => w.s().restart.kind === "restarted", "backup service fault restarts the conversation");
                global.fetch = originalFetch;
                server.replies.push(text("Backup again."));
                w.runner.dispatch({ type: "say", text: "Continue." });
                await until(() => w.s().turn.kind === "none", "restarted conversation answers");
                assert.deepEqual(models(), ["primary"]);
                assert.equal(server.requests.length, before + 2);
            }
        } finally { global.fetch = originalFetch; await w.close(); await dropConnections(server); server.replies.length = 0; }
    }
}

// The real Accounts judge and local server catalog during engine configure.
// The LM Studio port is free beside this suite's Ollama inference fixture.
async function localCatalog(kit, root, only) {
    const { Accounts } = require(path.join(kit.folder, "backend/Accounts.js"));
    const env = require("./fixtures/jarvis/accounts-world.js").environment();
    const directory = fs.mkdtempSync(path.join(root, "catalog-"));
    const audit = require(path.join(kit.folder, "backend/Audit.js")).create({ state: directory });
    const judge = new Accounts(directory, env);
    const local = judge.localRows().find(item => item.row.id === "lm-studio");
    const id = judge.account(local.row, local.label, { kind: "found" }, local.source).id;
    let reply, requests = [];
    const server = http.createServer((request, response) => {
        assert.equal(request.method, "GET");
        assert.equal(request.url, "/v1/models");
        const closed = gate();
        response.once("close", closed.open);
        requests.push({ response, closed });
        if (reply.hold) return;
        response.writeHead(reply.status ?? 200, { "content-type": "application/json" });
        response.end(JSON.stringify({ data: reply.data ?? [{ id: "fixture-model" }] }));
    });
    await new Promise(resolve => server.listen(local.row.port, "127.0.0.1", resolve));
    try {
        for (const row of [
            { name: "missing", model: "", cause: "brain=model-required", count: 0 },
            { name: "chosen", model: "fixture-model", kind: "ready" },
            { name: "unknown", model: "absent", cause: "brain=model-unavailable" },
            { name: "empty", model: "fixture-model", data: [], cause: "brain=model-unavailable" },
            { name: "failed", model: "fixture-model", status: 503, cause: "brain=models-unavailable" },
            { name: "recovered", model: "fixture-model", status: 503, cause: "brain=models-unavailable", recover: true },
            { name: "backup", model: "absent", fallbacks: [{ brain: id, model: "fixture-model" }], kind: "ready" },
            { name: "reconfigure", model: "fixture-model", hold: true },
            { name: "account-change", model: "fixture-model", hold: true, accountChange: true },
            { name: "unchanged-pending", model: "fixture-model", hold: true, identical: true },
            { name: "close", model: "fixture-model", hold: true }
        ].filter(row => only === undefined || row.name === only)) {
            Fixture.reset({ ready: true });
            reply = row;
            const observed = [], faults = [];
            const engine = kit.Engine.create({ accounts: () => judge, captionLimit: 1, audit,
                configured: value => observed.push(value), fatal: error => faults.push(error) });
            const count = requests.length;
            try {
                const answer = engine.configure({ brain: id, model: row.model, effort: "", fallbacks: row.fallbacks ?? [] });
                if (row.count === 0) {
                    assert.deepEqual(answer, { kind: "unconfigured", cause: row.cause, causes: [row.cause], cautions: [] });
                    assert.equal(requests.length, count);
                    assert.equal(engine.modelsHeld(), false);
                    continue;
                }
                assert.equal(answer.cause, "brain=models-reading");
                assert.equal(engine.modelsHeld(), false, "a read in flight is not restarted by Talk");
                await until(() => requests.length === count + 1 || faults.length !== 0, "one account catalog read");
                assert.equal(faults.length, 0, "catalog reads use the existing audit writer");
                if (row.hold) {
                    if (row.identical) {
                        assert.equal(engine.configure({ brain: id, model: row.model, effort: "" }).cause, "brain=models-reading");
                        assert.equal(requests.length, count + 1, "an identical hello keeps the same catalog operation");
                    }
                    if (row.name === "close") engine.close();
                    else if (row.accountChange) assert.equal(engine.configure({ brain: "", model: row.model, effort: "" }).cause, "brain=unselected");
                    else assert.equal(engine.configure({ brain: id, model: "", effort: "" }).cause, "brain=model-required");
                    let closed = false;
                    void requests.at(-1).closed.wait.then(() => { closed = true; });
                    await until(() => closed, "close and reconfigure abort the catalog connection");
                    // Complete the aborted request's promise callbacks before
                    // judging publication. This waits on the event queue, not time.
                    await new Promise(resolve => setImmediate(resolve));
                    assert.deepEqual(observed, [], "an obsolete catalog answer cannot publish setup");
                } else {
                    await until(() => observed.length !== 0 || faults.length !== 0, "catalog answers configure");
                    assert.equal(faults.length, 0);
                    if (row.kind === "ready") {
                        assert.deepEqual(observed.at(-1), { kind: "ready", cautions: [] });
                        assert.equal(engine.plan().brain.model, "fixture-model");
                        assert.deepEqual(engine.configure({ brain: id, model: row.model, effort: "", fallbacks: row.fallbacks ?? [] }),
                            { kind: "ready", cautions: [] }, "an identical hello preserves admitted model readiness");
                    } else assert.deepEqual(observed.at(-1), { kind: "unconfigured", cause: row.cause, causes: [row.cause], cautions: [] });
                    assert.equal(requests.length, count + 1, "a primary and backup on one server share their read");
                    assert.equal(engine.modelsHeld(), row.kind !== "ready");
                    if (row.recover) {
                        reply = {};
                        const daemon = fs.readFileSync(path.join(kit.folder, "backend/jarvisd.js"), "utf8");
                        const rule = [...daemon.matchAll(/^ *(if \(\(message\.intent === "talk-down" \|\| message\.intent === "say"\) && [^\n]*judgeSetup\(\);)$/gm)];
                        assert.equal(rule.length, 1);
                        vm.runInNewContext(rule[0][1], { message: { intent: "talk-down" }, engine,
                            judgeSetup: () => engine.configure({ brain: id, model: row.model, effort: "" }) });
                        await until(() => observed.length === 2, "Talk reads the recovered catalog");
                        assert.deepEqual(observed.at(-1), { kind: "ready", cautions: [] });
                        assert.equal(engine.plan().brain.model, "fixture-model");
                        assert.equal(engine.modelsHeld(), false);
                    }
                }
                assert.equal(faults.length, 0);
            } finally { engine.close(); }
        }
    } finally { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); audit.close(); }
}

async function groupSelection(root, server) {
    let controls = 0;
    // Without local setup's marker the stock table's local row is the cause.
    const stock = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/ChainedEngine.js"));
    await conversationCues(stock);
    for (const [name, needle, replacement] of [
        ["conversation-cue-muted", 'if (cue?.source === op) return { readable: cue.readable, spoken: false };',
            'if (cue?.source === op) return { readable: cue.readable, spoken: true };']]) {
        const { Engine } = Fixture.copy(root, [[needle, replacement]]);
        await assert.rejects(() => conversationCues(Engine), assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    const bare = fs.mkdtempSync(path.join(root, "stock-"));
    assert.deepEqual(stock.create({ accounts: () => ({ secrets: null, choose: () => ({ kind: "refused", cause: "account-unavailable" }) }),
        captionLimit: 1, directories: { state: bare, data: bare, runtime: bare } }).configure({ brain: "a" }),
    { kind: "unconfigured", cause: "speech=local-not-set-up", causes: ["speech=local-not-set-up", "brain=account-unavailable"], cautions: [] },
    "the stock daemon stays unconfigured and judges the brain too");
    const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/ChainedEngine.js");
    await checkFailures(file);
    const original = fs.readFileSync(file, "utf8");
    const needle = 'else if (result.kind === "failed")\n                dispatch({ type: "voice-check-failed"';
    assert.equal(original.split(needle).length, 2, "one check failure dispatch rule");
    const mutantRoot = fs.mkdtempSync(path.join(root, "jarvis-check-failure-"));
    try {
        const mutant = path.join(mutantRoot, "closed-check-failure.js");
        fs.writeFileSync(mutant, original.replace(needle, 'else if (result.kind === "failed" && !sink.destroyed)\n                dispatch({ type: "voice-check-failed"'));
        await assert.rejects(() => checkFailures(mutant), assert.AssertionError,
            "dropping a closed capture failure turns the check red");
    } finally { fs.rmSync(mutantRoot, { recursive: true, force: true }); }
    console.log("control=closed-check-failure detected");
    controls++;
    // A wait that never observes fails typed; one that settles on another
    // state fails its own assertion, so a control names which it met.
    await assert.rejects(wait(() => false, "unobserved", 20), { operator: "until" });
    await assert.rejects(settled(() => false, () => true, "settled elsewhere"), error => error.operator === "==");
    selection(Fixture.copy(root).Engine);
    await keyCatalogs(Fixture.copy(root, [PLAN]), root, server);
    await accountRefusal(Fixture.copy(root), root, server);
    await localCatalog(Fixture.copy(root, [PLAN]), root);
    for (const [name, needle, replacement, scenario] of [
        ["local-model-configured", 'const requested = model ?? settings.model ?? "";', 'const requested = "";', "chosen"],
        ["local-catalog-read", "        readModels(plan.modelLists);", "", "chosen"],
        ["local-catalog-audit", "account.readOffers(id, read.stop.signal, audit)", "account.readOffers(id, read.stop.signal)", "chosen"],
        ["local-catalog-cancel", "            read.stop.abort();\n            modelReads.delete(id);", "            modelReads.delete(id);", "reconfigure"],
        ["local-catalog-held", 'return plan.kind === "unconfigured" && plan.causes.some(cause => cause === "brain=models-unavailable" || cause === "brain=model-unavailable");',
            'return false;', "recovered"],
        ["local-catalog-unchanged", "if (identity !== modelsFor || modelsHeld())\n                cancelModels", "if (true)\n                cancelModels", "chosen"],
        ["local-catalog-close", "            cancelModels();\n            voiceList.net?.close();", "            voiceList.net?.close();", "close"]
    ]) {
        await assert.rejects(() => localCatalog(Fixture.copy(root, [PLAN, [needle, replacement]]), root, scenario),
            assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    const catalogRetry = Fixture.copy(root, [PLAN]);
    const daemonFile = path.join(catalogRetry.folder, "backend/jarvisd.js");
    const daemonSource = fs.readFileSync(daemonFile, "utf8");
    const retryNeedle = " || engine.modelsHeld()";
    assert.equal(daemonSource.split(retryNeedle).length - 1, 1);
    fs.writeFileSync(daemonFile, daemonSource.replace(retryNeedle, ""));
    await assert.rejects(() => localCatalog(catalogRetry, root, "recovered"), assert.AssertionError, "local-catalog-talk must turn red");
    console.log("control=local-catalog-talk detected");
    controls++;
    const borrowedAudit = Fixture.copy(root, [PLAN]);
    const accountFile = path.join(borrowedAudit.folder, "backend/Accounts.js");
    const accountSource = fs.readFileSync(accountFile, "utf8");
    const auditClose = "if (ownsAudit) audit.close();";
    assert.equal(accountSource.split(auditClose).length - 1, 1);
    fs.writeFileSync(accountFile, accountSource.replace(auditClose, "audit.close();"));
    await assert.rejects(() => localCatalog(borrowedAudit, root, "recovered"), assert.AssertionError,
        "local-catalog-borrowed-audit must turn red");
    console.log("control=local-catalog-borrowed-audit detected");
    controls++;
    brainPlan(Fixture.copy(root, [PLAN]).Engine);
    assert.throws(() => brainPlan(Fixture.copy(root, [PLAN, ["unlistedChoice(settings, account.provider);",
        "{ model: settings.model, effort: settings.effort };"]]).Engine), assert.AssertionError, "brain-plan-unlisted must turn red");
    console.log("control=brain-plan-unlisted detected");
    controls++;
    // The old text route: a claude row without images must turn the route red.
    const textRoute = fs.mkdtempSync(path.join(root, "claude-text-route-"));
    const tracked = path.join(tree, "shell/plugins/vgs.jarvis");
    fs.cpSync(path.join(tracked, "backend"), path.join(textRoute, "backend"), { recursive: true });
    for (const name of ["AccountProviders.js", "Session.js", "JarvisProtocol.js", "manifest.json"])
        fs.copyFileSync(path.join(tracked, name), path.join(textRoute, name));
    const rows = path.join(textRoute, "backend/Providers.js");
    const claudeRow = 'claude: { driver: "claude-code", base: "https://api.anthropic.com", key: "none", images: true,';
    const rowSource = fs.readFileSync(rows, "utf8");
    assert.equal(rowSource.split(claudeRow).length - 1, 1, "the claude row match");
    fs.writeFileSync(rows, rowSource.replace(claudeRow, claudeRow.replace("images: true", "images: false")));
    assert.throws(() => brainPlan(Fixture.copy(root, [PLAN], textRoute).Engine), assert.AssertionError,
        "brain-plan-claude-text-route must turn red");
    console.log("control=brain-plan-claude-text-route detected");
    controls++;
    for (const [name, needle, replacement = ""] of [
        ["speech-first", "const failing = [speech, dictation, brain]", "const failing = [brain, dictation, speech]"],
        ["home-step", "        plan = held.plan;\n"],
        ["home-cautions", "        cautions = held.cautions;\n"],
        ["ready-cautions", 'return { kind: "ready", cautions };', 'return { kind: "ready" };'],
        ["home-refused", 'case "refused": cause = home.cause; break;', 'case "refused": break;'],
        ["home-text-judged", 'try { cautions = Guidance.compose("chained", "local", LANGUAGE, home.path).overBudget; }', "try { void home.path; }"],
        ["home-first", 'causes: [cause, ...(plan.kind === "ready" ? [] : plan.causes)]', 'causes: [...(plan.kind === "ready" ? [] : plan.causes), cause]'],
        ["home-state", 'default: fail("home-state");', "default: break;"],
        ["every-cause", "causes: failing.map(step => step.cause)", "causes: [failing[0].cause]"],
        ["first-speech-cause", 'if (speech.cause === "speech=no-adapter") speech = answer;'],
        ["accounts-unreadable", 'return primary ? unconfigured("brain=accounts-unreadable", error.message) : null;'],
        ["unselected", 'if (id === "") return primary ? unconfigured("brain=unselected") : null;'],
        ["refused-cause", 'return primary ? unconfigured("brain=" + choice.cause) : null;', 'return primary ? unconfigured("brain=account-unavailable") : null;'],
        ["harness-driver", '"codex-app-server": CodexHarness, '],
        ["claude-driver", ', "claude-code": ClaudeCode });', " });"]]) {
        const { Engine } = Fixture.copy(root, [[needle, replacement]]);
        assert.throws(() => selection(Engine), assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    tracePaths(Fixture.copy(root).Engine);
    failoverTable(Fixture.copy(root).Engine);
    restartTable(Fixture.copy(root).Engine);
    for (const [name, needle, replacement] of [
        ["elevenlabs-http-restart", 'speech=elevenlabs-http status=([0-9]+)$/, ([, status]) => Number(status) === 408 || Number(status) >= 500',
            'speech=elevenlabs-http status=([0-9]+)$/, ([, status]) => false'],
        ["elevenlabs-account-cause", '[401, 402, 403, 429].includes(Number(status)) ? ACCOUNT : SETUP',
            '[401, 402, 403, 429].includes(Number(status)) ? SETUP : SETUP'],
        ["elevenlabs-stream-cause", 'speech=elevenlabs-(?:timeout|stream-failed|audio-empty)',
            'speech=elevenlabs-(?:(?!)timeout|stream-failed|audio-empty)'],
        ["elevenlabs-setup-cause", '[/^(?:playback-source: jarvis: )?speech=elevenlabs-(?:no-key|voice|format|row|owner)$/, () => SETUP]',
            '[/^(?:playback-source: jarvis: )?speech=elevenlabs-(?:no-key|voice|format|row|owner)$/, () => PERMANENT]'],
        ["slow-restart-cause", '[/^thinking-timeout$/, () => cause("transient", "slow", false)]', '[/^thinking-timeout$/, () => PERMANENT]'],
        ["audio-restart-cause", 'cause("transient", "audio", false)', 'PERMANENT'],
        ["local-restart-cause", 'speech=local-(?:end-timeout', 'speech=local-(?:(?!)end-timeout'],
        ["dictation-restart-cause", '[/^speech=dictation-(?:timeout|failed)$/, () => cause("transient", "dictation", false)]',
            '[/^speech=dictation-(?:timeout|failed)$/, () => PERMANENT]'],
        ["start-timeout-cause",
            '[/^brain=(?:codex|copilot|pi)-start-timeout$/, () => cause("transient", "app-stopped", true, { ended: true })]',
            '[/^brain=(?:codex|copilot|pi)-start-timeout$/, () => UNKNOWN]'],
        ["provider-status-cause", "Number(status) >= 500 ? SERVICE", "false ? SERVICE"],
        ["request-timeout-cause", "Number(status) === 408 || Number(status) >= 500 ? SERVICE", "Number(status) >= 500 ? SERVICE"],
        ["unknown-failover", 'const UNKNOWN = cause("unknown", "other", false);', 'const UNKNOWN = cause("unknown", "other", true);'],
        ["unclassified-restart", 'const PERMANENT = cause("permanent", "other", false);', 'const PERMANENT = cause("transient", "other", false);'],
        ["unknown-restart", 'const UNKNOWN = cause("unknown", "other", false);', 'const UNKNOWN = cause("transient", "other", false);'],
        ["restart-acted", "judged.class === \"transient\" && !facts.acted && ", "judged.class === \"transient\" && "],
        ["restart-needs", "(judged.needs === null || facts[judged.needs] === true)", "true"],
        ["restart-quota", "[\"rate-limited 429\", ACCOUNT]", "[\"rate-limited 429\", SERVICE]"],
        ["voice-restart-cause", '[/^live=(?:disconnected code=\\d+|start-timeout|input-overflow|send-backlog)$/, () => cause("transient", "connection", false)]',
            '[/^live=(?:disconnected code=\\d+|start-timeout|input-overflow|send-backlog)$/, () => PERMANENT]'],
        ["restart-stream-error", "[/^brain=stream-error$/, () => UNKNOWN]", "[/^brain=stream-error$/, () => cause(\"transient\", \"reply-cut\", true)]"],
        ["restart-setup-exit", "programEnd(/ code=127 | cause=(?:home-missing|not-started)$/)", "programEnd(/ cause=(?:home-missing|not-started)$/)"]]) {
        const { Engine } = Fixture.copy(root, [[needle, replacement]]);
        assert.throws(() => { restartTable(Engine); failoverTable(Engine); }, assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    auditPortRefusal(Fixture.copy(root));
    for (const [name, needle, replacement] of [
        ["trace-unmarked", 'if (trace.marker !== "1" || trace.file === undefined) return null;', "if (trace.file === undefined) return null;"],
        ["trace-relative", 'if (typeof trace.file !== "string" || !path.isAbsolute(trace.file)) fail("trace-path");', ""],
        ["trace-link", "O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o600", "O_WRONLY | O_APPEND | O_CREAT, 0o600"],
        ["trace-open-cause", 'catch (error) { failed("open", error); }', "catch (error) { throw error; }"],
        ["trace-mode", "O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o600", "O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o644"]]) {
        const { Engine } = Fixture.copy(root, [[needle, replacement]]);
        assert.throws(() => tracePaths(Engine), assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    assert.deepEqual(server.faults, [], "selection requests matched the pinned schema");
    return controls + await keyRefusedGroup(root);
}

async function groupCases(root, server) {
    let controls = 0;
    await cases(Fixture.copy(root), server);
    for (const scenario of ["feedback-silenced-text", "spoken-lines", "progress-one-waits",
        "progress-after-refused-line", "progress-line-labels-timer", "progress-line-labels-late", "voice-preview"]) {
        await slowSpeech(() => cases(Fixture.copy(root), server, scenario));
        console.log("control=slow-speech scenario=" + scenario + " delay_ms=100 observed");
    }
    for (const [name, needle, replacement] of [
        ["home-text-stale", "try { return c.plan.brain.guidance.withHome(folder, replies()); }", "try { return c.plan.brain.guidance; }"],
        ["home-text-cut", '            const reason = keyed(error);\n            faulted(c, done, reason, unrestarted(reason));\n            return false;\n', "            c.guidance = c.plan.brain.guidance;\n"]
    ]) {
        await assert.rejects(() => cases(Fixture.copy(root, [[needle, replacement]]), server, "home-text"), assert.AssertionError,
            name + " must turn home-text red");
        console.log("control=" + name + " detected");
        controls++;
    }
    {
        // The refusal for size Guidance no longer makes: a MEMORY.md over its
        // budget refused whole holds the engine and fails the turn.
        const kit = Fixture.copy(root);
        const file = path.join(kit.folder, "backend/Guidance.js");
        const needle = 'const memory = whole("memory/MEMORY.md", MEMORY_BUDGET, "guidance=memory-over-budget");';
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length - 1, 1, "home-memory-refusal mutation match");
        fs.writeFileSync(file, source.replace(needle, needle + '\n    if (Buffer.byteLength(memory) > MEMORY_BUDGET) throw new Error("jarvis: guidance=home-memory-too-large");'));
        // The copy's engine loaded Guidance already: load both again.
        const engineFile = path.join(kit.folder, "backend/ChainedEngine.js");
        delete require.cache[file];
        delete require.cache[engineFile];
        kit.Engine = require(engineFile);
        assert.throws(() => selection(kit.Engine), assert.AssertionError, "home-memory-refusal must turn selection red");
        await assert.rejects(() => cases(kit, server, "home-text"), assert.AssertionError, "home-memory-refusal must turn home-text red");
        console.log("control=home-memory-refusal detected");
        controls++;
    }
    assert.deepEqual(server.faults, [], "case requests matched the pinned schema");
    return controls;
}

async function daemonSpeechOnce(server) {
    let controls = 0;
    await daemonSpeech(server);
    await daemonSpeech(server, [], "ready", "brain-failed");
    await daemonSpeech(server, [], "not-ready");
    await daemonSpeech(server, [], "memory-refused");
    await daemonSpeech(server, [], "memory-unavailable");
    await assert.rejects(() => daemonSpeech(server,
        [['error.kind === "refused"', 'false']], "memory-refused"), assert.AssertionError,
        "a startup memory refusal cannot restore readiness");
    console.log("control=memory refusal admitted detected");
    controls++;
    await daemonSpeech(server, [], "held");
    await localSetupRun(server);
    for (const [name, edits] of [
        ["setup answers before the sidecar exits", [["owner.closed.then(() => undefined)", "Promise.resolve()"]]],
        ["setup keeps the conversation", [["            configured(configuration());\n            owner?.close();", "            owner?.close();"]]],
        ["setup run starts a sidecar", [["            speechState = { kind: \"unloaded\" };", "            speechState = { kind: \"new\" };"],
            ["        if (setup !== null) fail(\"local-setting-up\");\n        speechState = { kind: \"starting\" };", "        speechState = { kind: \"starting\" };"]]],
        ["setup end starts nothing", [["                speechState = { kind: \"new\" };\n                rejudge();\n", "                speechState = { kind: \"new\" };\n"]]]
    ]) {
        await assert.rejects(() => localSetupRun(server, edits), assert.AssertionError, name + " control must fail");
        console.log("control=" + name + " detected");
        controls++;
    }
    return controls;
}

async function groupDaemonSpeech(root, server, mine, last) {
    let controls = last ? await daemonSpeechOnce(server) : 0;
    for (const [name, edits] of mine([
        ["ready before model load", [['speechState.kind === "new" || published) startSpeech(plan.speech);', 'false) startSpeech(plan.speech);']]],
        ["new arguments keep the sidecar", [['|| speechState.kind === "new" || speechIdentity === plan.speech.identity) return;', '|| true) return;']]],
        ["replaced sidecar kept", [['        daemonSpeech?.close();\n        startSpeech(plan.speech);\n    }', '        startSpeech(plan.speech);\n    }']]],
        ["restart under a conversation", [['if (closed || setup !== null || conversation !== null || plan.speech',
            'if (closed || setup !== null || plan.speech']]],
        ["conversation unloads local speech", [['if (c.plan.speech.lifetime !== "daemon") c.speech.close();', 'c.speech.close();']]],
        ["faulted child kept", [["daemonSpeech = null;\n            // A startup", "// A startup"]]],
        ["admission refusal admitted", [['{ kind: "refused", error, publication: row.publication }', '{ kind: "unloaded" }']]],
        ["ordinary hello retries refusal", [['speechState.publication !== plan.speech.publication', 'true']]],
        ["setup publication ignored", [['speechState.publication !== plan.speech.publication', 'false']]]
    ])) {
        await assert.rejects(() => daemonSpeech(server, edits, ["admission refusal admitted", "ordinary hello retries refusal", "setup publication ignored"].includes(name) ? "not-ready" : "ready"),
            assert.AssertionError, name + " control must fail");
        console.log("control=" + name + " detected");
        controls++;
    }
    if (last) {
        await assert.rejects(() => daemonSpeech(server,
            [['if (c.plan.speech.lifetime !== "daemon") c.speech.close();', 'c.speech.close();']], "ready", "brain-failed"),
            assert.AssertionError, "conversation fault unload control must fail");
        console.log("control=conversation fault unloads local speech detected");
        controls++;
    }
    assert.deepEqual(server.faults, [], "daemon-speech requests matched the pinned schema");
    return controls;
}

async function groupDaemonLoading(root, server) {
    let controls = 0;
    for (const ending of ["ready", "stop", "lock", "lease", "fault", "locked", "missing", "brain", "device", "home-missing", "check-ready", "check-silent", "check-not-heard"])
        await loadingTalk(server, ending);
    for (const [name, file, needle, replacement] of [
        ["loading admission removed", "backend/jarvisd.js", ' || lastConfiguration.kind === "loading"', ""],
        ["loading ready too early", "backend/ChainedEngine.js", 'return { kind: "loading", cause, causes: [cause], cautions };', 'return { kind: "ready", cautions };'],
        ["loading ignores presented indicator", "Session.js", ': s.indicator.kind === "shown");', ": true);"],
        ["loading starts a second child", "backend/ChainedEngine.js", 'if (daemonSpeech === null) startSpeech(row);', "startSpeech(row);"],
        ["replacement loading unpublished", "backend/ChainedEngine.js", 'daemonSpeech = owner;\n        configured(configuration());', 'daemonSpeech = owner;'],
        ["ready timeout reads ready", "backend/ChainedEngine.js", ' || (speechState.kind === "starting" && error.code === "ready-timeout")', ""],
        ["loading cancellation replays", "backend/ChainedEngine.js", '                conversation.collection.utterance?.abort();\n                conversation.collection = null;',
            '                conversation.collection = null;'],
        ["loading leads the home's cause", "backend/ChainedEngine.js", "causes: [...home, cause, ...rest]", "causes: [cause, ...home, ...rest]"]
    ]) {
        const ending = name === "loading cancellation replays" ? "stop" : name === "replacement loading unpublished" ? "fault" : name === "ready timeout reads ready" ? "held"
            : name === "loading leads the home's cause" ? "home-missing" : "ready";
        await assert.rejects(() => loadingTalk(server, ending, [[file, needle, replacement]]), assert.AssertionError, name);
        console.log("control=" + name + " detected");
        controls++;
    }
    assert.deepEqual(server.faults, [], "daemon-loading requests matched the pinned schema");
    return controls;
}

async function groupPlants(root, server, mine, last) {
    let controls = 0;
    // Each control plants one defect in a disposable engine copy.
    const plants = [
        ["deadline-restart-answer", '            return restart;', '            return unrestarted(reason);', "restart-deadline-clean"],
        ["deadline-routed-facts", 'return c.turn ?? (pending ? c.last : null);', 'return pending ? c.last : null;', "restart-deadline-routed"],
        ["start-earcon-silenced", 'pcm.writeInt16LE(Math.round(2600 * envelope * Math.sin(2 * Math.PI * phase)), frame * 2);',
            'pcm.writeInt16LE(0, frame * 2);', "feedback-start"],
        ["acknowledgement", 'line(c, turn, acknowledgement, ["speech"]);',
            '', "spoken-lines"],
        ["show-acknowledgement", 'if (!acknowledgement.startsWith("Showing") || !router.offer().some(tool => tool.id === "screen.show"))',
            "if (true)", "show-done"],
        ["step-drain", "for (const step of stream.steps()) {",
            "for (const step of []) {", "spoken-lines"],
        ["progress-threshold", "const PROGRESS_AFTER_MS = 4000;", "const PROGRESS_AFTER_MS = 0;", "progress-short-request"],
        ["progress-repeat", " || turn.lines.has(key)", "", "progress-repeat"],
        ["progress-one-waits", "                turn.waitingLine = { text, labels, beside };\n                return true;",
            "                turn.waitingLine = null;\n                return true;", "progress-one-waits"],
        ["progress-secret", "if (turn.stopped || turn.speaking || turn.replyStarted && !beside || Redact.secret(text)) return false;",
            "if (turn.stopped || turn.speaking || turn.replyStarted) return false;", "spoken-lines-secret"],
        ["progress-timer-labels", "if (turn.step !== null) line(c, turn, turn.step, [...turn.labels]);",
            'if (turn.step !== null) line(c, turn, turn.step, ["speech"]);', "progress-line-labels-timer"],
        ["progress-late-labels", "if (turn.progressDue) line(c, turn, step, [...turn.labels]);",
            'if (turn.progressDue) line(c, turn, step, ["speech"]);', "progress-line-labels-late"],
        ["line-feedback", 'turn.done("feedback", { cue: "line" });',
            'turn.done("feedback");', "spoken-lines"],
        ["release-grant", "if (accepted) c.grants.push(grant);", "void grant;", "release-grants"],
        ["dictation-idle-fault", 'if (result.cause === "speech=dictation-idle" && utterance.state === "ending" && captioned.trim() !== "") {',
            "if (false) {", "dictation-idle-then-talk"],
        ["release-always-unsaved", "allow(pending.keys[label], Policy.grantLine(releaseLabel(pending.recipients, [label])));", "void label;", "release-always-allow"],
        ["release-wait-silent", "stream.queue(WAITING_FOR_PERMISSION);", "stream.queue(Policy.item('Other words.', ['desktop']));",
            "progress-after-refused-line"],
        ["release-standing-ignored", "const { keys, standing } = Policy.releaseGrants(c.recipients, needed, allowed());",
            "const { keys, standing } = Policy.releaseGrants(c.recipients, needed, []);", "release-always-allow"],
        ["release-decline-once", "for (const label of pending.labels) c.decisions.add(label);", "void pending.labels;", "release-decisions"],
        ["voice-confirmation", 'dispatch({ type: "confirm", ...answer, source: "voice" });',
            'dispatch({ type: "confirm", ...answer, source: "model" });', "voice-release"],
        ["voice-final-time", 'dispatch({ type: "confirm", ...answer, source: "voice" });',
            'dispatch({ type: "confirm", ...answer, beganAt: clock.now(), source: "voice" });', "voice-before-display"],
        ["voice-idle-across-playback", 'if (s.playback.kind !== "idle") idleAt = null;',
            'if (false) idleAt = null;', "voice-after-playback"],
        ["release-refusal-record", 'refusal: e.reason });', 'refusal: undefined });', "release-refusal"],
        ["replies-dropped", "try { return c.plan.brain.guidance.withHome(folder, replies()); }", "try { return c.plan.brain.guidance.withHome(folder); }", "home-text"],
        ["router-offers", "c.brainOwner.value.start({ instructions: c.guidance.instructions, tools });", "c.brainOwner.value.start({ instructions: c.guidance.instructions, tools: [] });", "turn-loop"],
        ["heard-omitted", "if (c.heard !== null) items.push(heardItem(c.heard));", "", "barge-in"],
        ["heard-once", "                    c.heard = null;\n                    if (c.results.length !== 0) c.toolHistory = true;",
            "                    if (c.results.length !== 0) c.toolHistory = true;", "barge-in"],
        ["full-reply-heard", 'heard(c, turn, report === null || flushedLine ? "" : report.heardText);',
            'heard(c, turn, "Hello there. The time is noon.");', "barge-in"],
        ["cancel-heard", '            if (c.live === null && turn.relay === null) heard(c, turn, "");\n', "", "cancel-thinking"],
        ["queued-heard", ' || turn.labels.size === 0) return;', ') return;', "cancel-queued"],
        ["partial-to-brain", 'utterance.collection?.done("partial", event.text);', 'utterance.collection?.done("final", event.text);', "turn-loop"],
        ["tool-names-spoken", "const text = Speakable.create(LANGUAGE, { tools: TOOL_NAMES });", "const text = Speakable.create(LANGUAGE, { tools: [] });", "brain-trace"],
        ["trace-not-written", "                    brainText?.write(turn, event.text);\n", "", "brain-trace"],
        ["trace-after-speakable", "brainText?.write(turn, event.text);", "for (const sentence of Speakable.create(LANGUAGE).push(event.text)) brainText?.write(turn, sentence);", "brain-trace"],
        ["unlabelled-frames", 'return { value: Policy.item(chunk, ["speech"]), done: false };',
            'return { value: Policy.item(chunk, ["desktop"]), done: false };', "turn-loop"],
        ["result-identity", 'if (turn !== null && turn.op === value.op && turn.phase === "routing" && turn.routing?.id === id) {',
            "if (turn !== null) {", "stale-outcome"],
        ["interrupted-answers", "if (routing && cancelled !== null && c.brainOwner.value === cancelled) cancelled.record(", "if (false) cancelled.record(", "stale-outcome"],
        ["not-started", 'return router.interrupted(call, running === call ? "running" : "not-started");', 'return router.interrupted(call, "running");', "stale-outcome"],
        ["late-replaced-brain", "if (running !== null) c.late.set(", "if (false) c.late.set(", "stale-outcome-replaced"],
        ["late-result", "c.results.push(lateItem(late.call, value.outcome, item));", "void lateItem;", "stale-outcome"],
        ["fleet-line-absent", "CALL_LINES[tool]?.", "CALL_LINES[tool === 'fleet.request' ? '' : tool]?.", "fleet-request-completed-silent"],
        ["remember-line-absent", "result.line ?? value.outcome", "value.outcome", "fleet-forward-remember-delivered"],
        ["fleet-route-kept", "fleetRoute(router.offer()) !== c.fleet", "false", "fleet-route"],
        ["fleet-route-retains-tool-history", "        c.toolHistory = false;", "        void c.toolHistory;", "fleet-route"],
        ["fixed-line-repeated", "            if (turn.fixed.has(key)) return;\n", "", "screen-signed-out"],
        ["silent-completion", "if (!turn.speaking && !turn.replyStarted && turn.completion !== undefined)", "if (false)", "completion-silent"],
        ["fleet-line-early", "            if (!fromCall && key === HANDOFF_KEY) return;\n", "", "fleet-request-before-and-after"],
        ["fast-match", "const call = !whole ? null : e.spoken === true ? spokenCommand(e.text) : Tools.match(e.text);",
            "const call = null;", "fast-path"],
        ["fast-account", "c.results.push(fastAccount(turn.fast.e.text, call, outcome, item));", "", "fast-path"],
        ["input-uncertain", 'line === "input-sent"', "true", "fast-path-input-line"],
        ["fast-fallthrough", "if (!Object.hasOwn(FAST_LINES, outcome)) {", "if (false) {", "fast-path-refused"],
        ["fast-late-account", "if (late.fast !== undefined) c.results.push(", "if (false) c.results.push(", "fast-path-interrupted"],
        ["fast-proposer", ', proposer: "matcher" };', " };", "fast-path"],
        ["fast-heard", "if (c.live !== null && turn.relay || turn.fast !== undefined || turn.labels.size === 0) return;",
            "if (c.live !== null && turn.relay || turn.labels.size === 0) return;", "fast-path-barge-in"],
        ["fast-late", 'if (turn.phase === "fast" && turn.routing !== null) c.late.set(', "if (false) c.late.set(", "fast-path-interrupted"],
        ["history-taint", "router.observe(turn, labels);", "void reply;", "history-taint"],
        ["toggle-detection", 'transcribe(frames, { detect: e.mode !== "hold" })',
            'transcribe(frames, { detect: false })', "toggle-turns"],
        ["speech-gates-brain", '                        clearProgress(turn);\n                        turn.phase = "done";\n                        c.turn = null;\n                        turn.speech?.end();\n                        concluded(c, turn);',
            '                        clearProgress(turn);\n                        turn.phase = "done";\n                        c.turn = null;\n                        turn.speech?.end();\n                        await new Promise(resolve => turn.speech.readable.once("close", resolve));\n                        concluded(c, turn);', "long-speech"],
        ["net-not-closed", "        c.retired.clear();\n        c.net.close();",
            "        c.retired.clear();", "conversation-end"],
        ["observe-teardown", "if (conversation !== null && (s.gen !== conversation.gen || s.conversation.kind === \"ended\")) end();", "void s;", "settings-change"],
        ["tap-empty-invented-speech", 'if (draft === null) utterance.collection?.done("final", text);',
            'if (draft === null) utterance.collection?.done("final", text || "invented speech");', "held-tap-empty"],
        ["after-tool-rule", "...(after === null ? {} : { instructions: after }),", "", "tool-round"],
        ["image-answer", "turn.answers.set(id, image === undefined ? { item } : { item, image });", "turn.answers.set(id, { item });", "screen-image"],
        ["images-ready", 'return current.kind === "ready" && current.brain.provider.images;', "return true;", "screen-image"],
        ["context-rollover-disabled", "c.turns >= HISTORY_TURNS", "false", "context-bound"],
        ["context-rollover-early", "const HISTORY_TURNS = 40;", "const HISTORY_TURNS = 39;", "context-bound"],
        ["readable-backpressure", "if (!readable.push(step.value)) await wanted.wait();", "readable.push(step.value);", "backpressure"],
        ["collection-loses-keyed-cause", 'if (bound) collection.failed(reason);', 'if (bound) collection.failed("provider-disconnected");', "partial-revision"],
        ["partial-revision", "event.rev <= rev", "false", "partial-revision"],
        ["end-aborts-transcription", "            if (utterance) utterance.abort();", "            void utterance;", "close-capture"],
        ["caption-revision", "text: turn.caption, stage, rev: ++c.rev", "text: turn.caption, stage, rev: 1", "turn-loop"],
        ["caption-before-release", "        } else transfer(c, turn, item, queue);\n        caption(c, turn, sentence);",
            "        } else {\n            caption(c, turn, sentence);\n            transfer(c, turn, item, queue);\n        }", "audit-refusal-speech"],
        ["audit-skipped", 'const result = audit.before(event, start);\n        if (result.kind !== "started") fail("audit-write");\n        return result.value;',
            "const result = audit.before(event, () => {});\n        void result;\n        return start();", "audit-refusal-line"],
        ["caption-dropped", "        caption(c, turn, sentence);\n", "", "turn-loop"],
        ["caption-final", "                        concluded(c, turn);\n                        remember(c, turn, turn.resendText);",
            "                        remember(c, turn, turn.resendText);", "turn-loop"],
        ["caption-separator", "        if (turn.caption.length + 1 >= captionLimit) concluded(c, turn);\n", "", "caption-segments"],
        ["caption-bound", "const room = captionLimit - turn.caption.length;", "const room = Infinity;", "caption-segments"],
        ["caption-failure-final", "        concluded(c, turn);\n        const reason = keyed(error);", "        const reason = keyed(error);", "caption-segments"],
        ["speakable-bypass", "for (const sentence of sentences) say(c, turn, sentence);",
            "say(c, turn, event.text);", "turn-loop"],
        ["line-refused-retry", 'if (state().approval.kind === "held") return false;',
            'if (state().approval.kind === "held") turn.pendingLine = [Policy.item(text, labels)];\n'
            + "        if (turn.pendingLine !== null) return false;", "progress-after-refused-line"],
        ["line-flush-heard", 'report === null || flushedLine ? "" : report.heardText', 'report === null ? "" : report.heardText', "line-held-reply-interrupt"],
        ["preview-speaker", ".speak(sentenceInput, speaker ?? c.plan.speech.speaker)", '.speak(sentenceInput, "fixture")', "voice-preview"],
        ["preview-unspoken", "fixedLine(c, turn, PREVIEW_LINE);", 'turn.done("brain-done");', "voice-preview"],
        ["voice-mute-preview", "spoken: turn.preview !== true }", "spoken: true }", "voice-mute-spoken-only"],
        ["voice-mute-reply", "spoken: turn.preview !== true }", "spoken: false }", "voice-mute-spoken-only"],
        ["dictation-reply-dropped", 'settle(ok(result) ? { kind: "text", text: result.data.text }',
            'settle(ok(result) ? { kind: "text", text: "" }', "dictation-hold-turn"],
        ...["close", "lock", "daemon-end"].map(trigger => ["dictation-abort-records-on-" + trigger,
            "            record?.cancel();\n        }, begin() {", "        }, begin() {",
            "dictation-cancel-" + trigger]),
        ["dictation-silence-stopped", 'if (!event.speech || !utterance.answers && utterance.collection === null) {',
            'if (answer === null && utterance.collection === null) {', "dictation-silent"],
        ["dictation-voice-as-key", 'dispatch({ type: "confirm", ...answer, source: "voice" });',
            'dispatch({ type: "confirm", ...answer, source: "key" });', "dictation-physical-hold"],
        ["dictation-cause-ignored", 'speech.kind === "ready" && speech.dictation === true && settings.dictation !== ""', "false", "dictation-cause-holds"],
        ...["close", "lock", "release"].map(trigger => ["dictation-pending-end-lost-" + trigger,
            "if (record.end !== null) finish(record.end);", "if (record.end !== null) return;", "dictation-pending-" + trigger]),
        ["dictation-stop-refusal-read-empty", 'settle(ok(result) ? { kind: "text", text: result.data.text } : { kind: "failed", cause: dictationFault(result) });',
            'settle({ kind: "text", text: ok(result) ? result.data.text : "" });', "dictation-stop-refused"],
        ["dictation-refusal-unheard", "            failedInput(result.cause);", "            void result;", "dictation-held-failure-failed"],
        ["dictation-held-completion-lost", '            else if (answer !== null) {', '            else if (answer !== null && !sink.destroyed) {', "dictation-held-failure-terminal"],
        ...["failed-turn-fresh-brain", "failover-exhausted-starts-primary"].map(scenario => ["failed-turn-keeps-brain-" + scenario,
            '        freshBrain(c);\n        done("brain-failed", { reason, restart });',
            '        c.brainOwner.value = null;\n        clearBrainHistory(c);\n        done("brain-failed", { reason, restart });', scenario]),
        ["failover-resend-uncounted", "                        c.turns++;\n                        void respond(", "                        void respond(", "failover-resend-history-bound"],
        ["first-turn-create-escapes", "                let opened;\n                try { opened = openBrain(c, e.owner, done); }\n                catch (error) {\n"
            + "                    const reason = keyed(error);\n                    faulted(c, done, reason, unrestarted(reason));\n                    return;\n                }\n"
            + "                if (!opened) return;", "                if (!openBrain(c, e.owner, done)) return;", "first-turn-create-refused"],
        ["restart-after-routed-call", "|| turn.routed === true ", "", "restart-none-after-tool"],
        ["restart-unanswered-brain", "                    answered.add(answering);\n", "", "restart-after-answered-exit"],
        ["restart-loopback-remote", 'remote: recipient.kind === "network" && !Net.endpoint(recipient.origin).loopback',
            'remote: recipient.kind === "network" && Net.endpoint(recipient.origin).loopback', "restart-none-loopback-request"],
        ["restart-answer-dropped", 'done("brain-failed", { reason, restart });', 'done("brain-failed", { reason, restart: unrestarted(reason) });', "restart-after-cut-reply"],
    ];
    for (const [name, needle, replacement, scenario] of mine(plants)) {
        // The copy asserts its match outside the measured run.
        const kit = Fixture.copy(root, [[needle, replacement]]);
        let failure = null;
        try { await cases(kit, server, scenario, true); }
        catch (error) { failure = error; }
        assert.ok(failure instanceof assert.AssertionError, name + " must turn an assertion red: " + failure);
        console.log("control=" + name + " detected operator=" + failure.operator + ": " + failure.message.split("\n")[0]);
        controls++;
    }
    if (!last) return controls;
    // Without the daemon's bridge answer port a harness program's request
    // never reaches the engine's fixed line.
    const bridgeKit = Fixture.copy(root);
    const daemonFile = path.join(bridgeKit.folder, "backend/jarvisd.js");
    const daemonSource = fs.readFileSync(daemonFile, "utf8");
    const answeredNeedle = ",\n                        answered: (value, tool) => engine.brain.bridged(value, tool)";
    assert.equal(daemonSource.split(answeredNeedle).length, 2, "one bridge answer wiring control match");
    fs.writeFileSync(daemonFile, daemonSource.replace(answeredNeedle, ""));
    await assert.rejects(() => cases(bridgeKit, server, "fleet-request-bridged", true), error => {
        assert.ok(error instanceof assert.AssertionError, "dropping the daemon's bridge answer port must fail the bridged fixed line: " + error);
        console.log("control=fleet-line-bridged-wiring detected by=" + JSON.stringify(error.message.split("\n").slice(0, 6).join(" ")));
        return true;
    });
    controls++;
    // Without the daemon's audit port a fault keeps no row.
    const auditKit = Fixture.copy(root);
    const auditFile = path.join(auditKit.folder, "backend/jarvisd.js");
    const auditSource = fs.readFileSync(auditFile, "utf8");
    const faultNeedle = ": audit.fault(e);";
    assert.equal(auditSource.split(faultNeedle).length, 2, "one audit port control match");
    fs.writeFileSync(auditFile, auditSource.replace(faultNeedle, ': { kind: "recorded" };'));
    await assert.rejects(() => cases(auditKit, server, "failed-turn-fresh-brain", true), error => {
        assert.ok(error instanceof assert.AssertionError, "a daemon port that drops the fault must fail its row: " + error);
        console.log("control=fault-row-unwired detected by=" + JSON.stringify(error.message.split("\n")[0]));
        return true;
    });
    controls++;
    return controls;
}

async function groupTasks(root, server) {
    let controls = 0;
    // The state root's protection is what withholds the recording.
    const deniedKit = Fixture.copy(root);
    const deniedFile = path.join(deniedKit.folder, "backend/Denied.js");
    const deniedSource = fs.readFileSync(deniedFile, "utf8");
    const stateNeedle = 'path.join(data, "vgshell"), path.join(state, "vgshell"),';
    assert.equal(deniedSource.split(stateNeedle).length, 2, "one state root protection match");
    fs.writeFileSync(deniedFile, deniedSource.replace(stateNeedle, 'path.join(data, "vgshell"),'));
    let deniedFailure = null;
    try { await cases(deniedKit, server, "cloned-voice-reference-withheld", true); }
    catch (error) { deniedFailure = error; }
    assert.ok(deniedFailure instanceof assert.AssertionError, "state root control must turn an assertion red: " + deniedFailure);
    console.log("control=state root unprotected detected: " + deniedFailure.message.split("\n")[0]);
    controls++;
    controls += await taskControls(root, server);
    const toggleKit = Fixture.copy(root);
    const sessionFile = path.join(toggleKit.folder, "Session.js");
    const sessionSource = fs.readFileSync(sessionFile, "utf8");
    const closeNeedle = '            flushPlayback(s, effects);\n        closeCapture(s, effects);\n    } else {';
    assert.equal(sessionSource.split(closeNeedle).length, 2, "one held-answer capture control match");
    fs.writeFileSync(sessionFile, sessionSource.replace(closeNeedle, '            flushPlayback(s, effects);\n    } else {'));
    await assert.rejects(() => cases(toggleKit, server, "voice-toggle-held-answer", true), assert.AssertionError,
        "retaining the automatic answer capture must fail the fresh-answer assertion");
    console.log("control=voice-toggle-held-answer detected");
    controls++;
    for (const [name, needle, replacement, scenario] of [
        // A card that cuts the line it arrives over, as before.
        ["approval-cuts-line", 'var purpose = e.purpose === "release" ? "release" : "action";',
            'var purpose = e.purpose === "release" ? "release" : "action";\n        if (s.playback.kind === "feedback") flushPlayback(s, effects);',
            "progress-after-refused-line"]
    ]) {
        const kit = Fixture.copy(root);
        const file = path.join(kit.folder, "Session.js");
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + " mutation match");
        fs.writeFileSync(file, source.replace(needle, replacement));
        await assert.rejects(() => cases(kit, server, scenario, true), assert.AssertionError,
            name + " must turn the playback assertion red");
        console.log("control=" + name + " detected");
        controls++;
    }
    const refusalKit = Fixture.copy(root);
    const daemonFile = path.join(refusalKit.folder, "backend/jarvisd.js");
    const daemonSource = fs.readFileSync(daemonFile, "utf8");
    const refusalNeedle = 'e.purpose === "action" ? actionApproval.refused(e) : engine.release.refused(e)';
    assert.equal(daemonSource.split(refusalNeedle).length, 2, "one release refusal wiring control match");
    fs.writeFileSync(daemonFile, daemonSource.replace(refusalNeedle,
        'e.purpose === "action" ? actionApproval.refused(e) : undefined'));
    await assert.rejects(() => cases(refusalKit, server, "release-refusal", true), assert.AssertionError,
        "dropping daemon release refusal delivery must fail its audit assertion");
    console.log("control=release-refusal-wiring detected");
    controls++;
    const auditKit = Fixture.copy(root);
    const auditFile = path.join(auditKit.folder, "backend/Audit.js");
    const auditSource = fs.readFileSync(auditFile, "utf8");
    const auditNeedle = "!CONFIRM_REFUSALS.includes(refusal)";
    assert.equal(auditSource.split(auditNeedle).length, 2, "one refusal category control match");
    fs.writeFileSync(auditFile, auditSource.replace(auditNeedle, "(false && " + auditNeedle + ")"));
    await assert.rejects(() => cases(auditKit, server, "release-refusal", true), assert.AssertionError,
        "copying arbitrary refusal text must fail its sanitization assertion");
    console.log("control=release-refusal-category detected");
    controls++;
    return controls;
}

// The ElevenLabs voice: the scripted row hears the user and a loopback
// stand-in of ElevenLabs's two endpoints speaks, which a plugin copy's
// elevenlabs row names. Its routes, query and body follow the reading of
// ElevenLabs's API reference on VGS-1202 (2026-10-12); the PCM and the
// voices are synthetic, and the key is a fixture value.
const ELEVEN_PORT = 9443;
const ELEVEN_ORIGIN = "http://127.0.0.1:" + ELEVEN_PORT;
const ELEVEN_KEY = "test-key-must-stay-private";
// One synthetic sentence: 100 ms of 24 kHz PCM.
const ELEVEN_FRAMES = 2400;
const ELEVEN_SETTINGS = Object.freeze({ voiceProvider: "elevenlabs", voiceAccount: "eleven-key", voice: "VoiceA" });
const PREVIEW = "This is how I sound when I answer you.";
const BASE_NEEDLE = 'base: "https://api.elevenlabs.io",';

// A plugin copy whose elevenlabs row names the stand-in, each backend edit
// [file, needle, replacement] planted once, then the scripted speech table
// and ENGINE's edits.
function elevenKit(root, engine = [], backend = []) {
    const from = fs.mkdtempSync(path.join(root, "elevenlabs-plugin-"));
    const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
    fs.cpSync(path.join(plugin, "backend"), path.join(from, "backend"), { recursive: true });
    for (const name of ["AccountProviders.js", "Session.js", "JarvisProtocol.js", "manifest.json"])
        fs.copyFileSync(path.join(plugin, name), path.join(from, name));
    for (const [file, needle, replacement] of [["Providers.js", BASE_NEEDLE, 'base: "' + ELEVEN_ORIGIN + '",'], ...backend]) {
        const target = path.join(from, "backend", file);
        const source = fs.readFileSync(target, "utf8");
        assert.equal(source.split(needle).length - 1, 1, file + " edit match: " + needle.slice(0, 60));
        fs.writeFileSync(target, source.replace(needle, replacement));
    }
    return Fixture.copy(root, engine, from);
}

// The stand-in: a voice list read answers PAGES in order, the last
// repeating; a sentence answers its plan by text, ELEVEN_FRAMES of PCM by
// default, {frames} of PCM, or {hold} with no answer.
function elevenStandIn() {
    const records = [];
    const speech = new Map();
    const state = { pages: [{ voices: [{ voice_id: "VoiceA", name: "Rachel", category: "premade" }], has_more: false }], served: 0, gate: null };
    const server = http.createServer(async (request, response) => {
        const record = { method: request.method, url: request.url, headers: request.headers, body: "", closed: false };
        request.socket.once("close", () => { record.closed = true; });
        records.push(record);
        const chunks = [];
        for await (const chunk of request) chunks.push(chunk);
        record.body = Buffer.concat(chunks).toString("utf8");
        if (request.method === "GET") {
            const page = state.pages[Math.min(state.served++, state.pages.length - 1)];
            if (page.status !== undefined) {
                response.writeHead(page.status, { "content-type": "application/json", connection: "close" });
                response.end("{}");
                return;
            }
            response.writeHead(200, { "content-type": "application/json" });
            response.end(JSON.stringify(page));
            return;
        }
        record.text = JSON.parse(record.body).text;
        const plan = speech.get(record.text) ?? { frames: ELEVEN_FRAMES };
        if (plan.hold) return;
        // A case's gate holds every sentence until it opens.
        if (state.gate !== null) await state.gate;
        response.writeHead(200, { "content-type": "application/octet-stream" });
        response.end(Buffer.alloc(plan.frames * 2, 0x22), () => { record.answered = true; });
    });
    const ready = new Promise((resolve, reject) => {
        server.once("error", reject);
        server.listen(ELEVEN_PORT, "127.0.0.1", resolve);
    });
    return { records, speech, state, ready, posts: () => records.filter(record => record.method === "POST"),
        reset() {
            records.length = 0;
            speech.clear();
            state.pages = [{ voices: [{ voice_id: "VoiceA", name: "Rachel", category: "premade" }], has_more: false }];
            state.served = 0;
            state.gate = null;
        },
        close: () => { server.closeAllConnections(); return new Promise(resolve => server.close(resolve)); } };
}

// The engine's accounts: the brain on the loopback model server, and the
// stored ElevenLabs key the Voice key setting names.
const elevenAccounts = Object.freeze({
    secrets: { lookup: () => Buffer.from(ELEVEN_KEY), revision: () => "fixture" },
    choose: id => ({ kind: "accepted", account: { id, provider: "ollama", label: "local",
        source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model: "fixture-model" } }),
    resolve: id => id === "eleven-key" ? { id, provider: "elevenlabs", label: "voice", model: "",
        source: { kind: "keyring", reference: { provider: "elevenlabs", account: "voice", origin: ELEVEN_ORIGIN,
            attributes: { service: "vgs-jarvis" } } } } : null
});

// Selection with the ElevenLabs voice: it needs a stored ElevenLabs key, the
// ready row that hears the user, and a voice the account's list names. While
// the list is read the step loads; a failed read holds it until a Talk reads
// the list again (voicesHeld), and a voice no read listed, as another
// provider's, never becomes a request path. ElevenLabs gets only released
// reply text. Its recipients are that row's and ElevenLabs's.
async function spokenSelection(Engine, eleven) {
    const keyring = provider => ({ kind: "keyring", reference: { provider, account: "voice", origin: ELEVEN_ORIGIN,
        attributes: { service: "vgs-jarvis" } } });
    const elevenOnly = id => id === "eleven-key" ? { id, provider: "elevenlabs", label: "voice", source: keyring("elevenlabs"), model: "" }
        : id === "openai-key" ? { id, provider: "openai", label: "voice", source: keyring("openai"), model: "" } : null;
    // Each engine's answers: configure's own, then each one a list's answer
    // judges again.
    const engines = [];
    const fatals = [];
    const configure = (settings, { ready = true, resolve = elevenOnly, pages = null } = {}) => {
        Fixture.reset({ ready });
        eleven.reset();
        if (pages !== null) eleven.state.pages = pages;
        const answers = [];
        const engine = Engine.create({ accounts: () => ({ secrets: elevenAccounts.secrets, choose: elevenAccounts.choose, resolve }),
            captionLimit: 1, state: () => ({ gen: 0 }), clock: { set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) },
            policy: () => ({ profile: "standard", cloudVision: "ask" }), audit: { before: (event, start) => ({ kind: "started", value: start() }) },
            configured: answer => answers.push(answer), fatal: error => fatals.push(error) });
        engines.push(engine);
        answers.push(engine.configure({ brain: "a", holdToTalk: false, ...ELEVEN_SETTINGS, ...settings }));
        return { answers, engine };
    };
    const cause = value => [value.kind, value.cause];
    const listedOnce = async answers => {
        await until(() => answers.length === 2, "the list's answer judges the plan again");
        return answers[1];
    };
    try {
        for (const [label, settings, options, want] of [
            ["no key chosen", { voiceAccount: "" }, {}, ["unconfigured", "speech=live-account-unselected"]],
            ["a key of another provider", { voiceAccount: "openai-key" }, {}, ["unconfigured", "speech=live-key-required"]],
            ["a key no longer stored", { voiceAccount: "gone" }, {}, ["unconfigured", "speech=live-key-required"]],
            ["the key reader's keyed failure", {}, { resolve: () => { throw new Error("jarvis-keys: references=json"); } }, ["unconfigured", "speech=live-account-unreadable"]]])
            assert.deepEqual(cause(configure(settings, options).answers[0]), want, label);
        // [label, settings, options, the first answer, the answer once the
        // list answered, the speaker then].
        for (const [label, settings, options, first, listed, speaker] of [
            ["the hearing row not set up", {}, { ready: false }, ["unconfigured", "speech=fixture-off"], ["unconfigured", "speech=fixture-off"], null],
            ["no voice chosen", { voice: "" }, {}, ["unconfigured", "speech=elevenlabs-voices-reading"], ["ready", undefined], "VoiceA"],
            ["a listed voice", {}, {}, ["unconfigured", "speech=elevenlabs-voices-reading"], ["ready", undefined], "VoiceA"],
            ["another provider's voice name", { voice: "Kore" }, {}, ["unconfigured", "speech=elevenlabs-voices-reading"], ["ready", undefined], "VoiceA"],
            ["a failed read with no voice listed before", {}, { pages: [{ status: 500 }] }, ["unconfigured", "speech=elevenlabs-voices-reading"],
                ["unconfigured", "speech=elevenlabs-voice"], null]]) {
            const { answers, engine } = configure(settings, options);
            assert.deepEqual(cause(answers[0]), first, label + ": before the list answers");
            assert.deepEqual(cause(await listedOnce(answers)), listed, label + ": once the list answered");
            assert.equal(engine.plan().speech.speaker ?? null, speaker, label + ": the speaker");
            assert.equal(engine.voicesHeld(), listed[1] === "speech=elevenlabs-voice", label + ": held for a Talk to read again");
        }
        const { answers, engine } = configure({});
        await listedOnce(answers);
        assert.deepEqual([engine.plan().speech.id, engine.plan().speech.recipients],
            ["elevenlabs", [{ kind: "local", provider: "scripted-speech", account: "" },
                { kind: "network", provider: "elevenlabs", account: "eleven-key", origin: ELEVEN_ORIGIN }]],
            "the hearing row's recipients and ElevenLabs's");
        assert.equal(engine.engine(), "chained", "the scripted row records no dictation: ElevenLabs keeps the hearing row's engine");
        // A later failed read keeps the voice an earlier read listed.
        eleven.state.pages = [{ status: 500 }];
        eleven.state.served = 0;
        engine.configure({ brain: "a", holdToTalk: false, ...ELEVEN_SETTINGS });
        await until(() => answers.length === 3, "the failed read judges the plan again");
        assert.deepEqual([cause(answers[2]), engine.voices(), engine.plan().speech.speaker], [["ready", undefined], [], "VoiceA"],
            "a failed read offers no voices and keeps the voice");
        // A judgement the list's answer makes that throws goes to the
        // daemon's fatal port, as configure's own throw does.
        let reads = 0;
        configure({}, { resolve: id => {
            if (++reads > 1) throw new TypeError("fixture defect");
            return elevenOnly(id);
        } });
        await until(() => fatals.length === 1, "the list's judgement hands its throw over");
        assert.equal(fatals[0].message, "fixture defect");
        // Local stays local whatever key is stored.
        const local = configure({ voiceProvider: "local" }).engine.plan().speech;
        assert.deepEqual([local.id, local.recipients.length], ["scripted", 1], "Local never speaks through ElevenLabs");
    } finally { for (const engine of engines) engine.close(); }
}
// A cloud voice key its provider refuses at the handshake holds Talk with
// speech=live-key-refused until a judge selects another key or none, or the
// key is stored again under its name (a new list revision): the
// shipped adapter fails live=key-refused, the stream's closing release row
// keeps key-refused, and the engine has the daemon judge again. Any other
// refused handshake holds nothing. The handshake stand-in answers on a
// loopback port; no provider is reached.
const REFUSED_VOICES = [
    { setting: "realtime", account: "openai", base: "wss://api.openai.com/v1/realtime", path: "/v1/realtime", status: 401 },
    { setting: "gemini", account: "gemini", base: "wss://generativelanguage.googleapis.com/ws/", path: "/ws/", status: 403 }
];
const SHORT_HISTORY = [["const HISTORY_TURNS = 40;", "const HISTORY_TURNS = 1;"]];
async function dictationPause(root, server) {
    const eleven = elevenStandIn();
    await eleven.ready;
    try {
        for (const external of [false, true]) for (const [draft, final, resumed, rollover] of [
            ["Javis volume up", "Jarvis volume up", false],
            ["Javis what day is it?", "Jarvis what day is it?", false, true],
            ["First words", "Final words", false, true],
            ["Javis what time is it?", "Jarvis what time is it?", false],
            ["What time is it?", "What day is it?", false],
            ["Select the first Monday in June", "Select the first Monday in June or July?", true]
        ]) {
            Fixture.reset({ dictation: true });
            eleven.reset();
            const edits = rollover ? SHORT_HISTORY : [];
            // A draft that is not kept asks for a Skydive task, which must not start.
            const same = draft.startsWith("Javis");
            const w = rig(external ? elevenKit(root, edits) : Fixture.copy(root, edits), server, { holdToTalk: false, screenTask: !same,
                ...(external ? { settings: ELEVEN_SETTINGS, accounts: elevenAccounts, later: true } : {}) });
            try {
                await until(() => w.s().gate.kind === "up", "voice ready");
                let sink;
                const ports = w.runner.ports;
                ports.capture = { ...ports.capture,
                    open(e, done) { queueMicrotask(() => { sink = w.engine.captureSink(e); done(); }); },
                    close(e, done) { sink.end(); done({ speech: true }); } };
                if (rollover) {
                    control.utterances.push(utterance("First turn.", [], null, { afterFrames: 1 }));
                    w.dictation.text = "First turn.";
                    server.replies.push(text(""));
                }
                const events = [{ kind: "heard" }, { kind: "partial", text: draft, rev: 1 }, { kind: "sending", on: true }];
                if (resumed) events.push({ kind: "sending", on: false }, { kind: "partial", text: final, rev: 2 });
                control.utterances.push(utterance(final, [], [...events, { kind: "ended", speech: true }], { afterFrames: events.length + 1 }));
                w.runner.dispatch({ type: "talk-down" });
                await until(() => w.s().capture.kind === "open", "open recorder");
                if (rollover) {
                    // The adapter counts its final before dictation.stop
                    // answers. The first turn is still collecting then,
                    // but its sink already drops frames.
                    const firstSink = sink;
                    sink.write(Buffer.alloc(960));
                    await w.observed(() => sink !== firstSink && w.s().capture.kind === "open"
                        && w.s().turn.kind === "collecting", "the next recording is open");
                    assert.equal(control.finals, 1, "the history is full");
                    w.captions.length = 0;
                }
                w.dictation.text = final;
                const first = server.requests.length;
                const command = final === "Jarvis volume up";
                if (command) w.router.register("media", { commands: ["wpctl"], timeoutMs: 1000, cancellable: false,
                    start(call, done) { w.executions.push(call); done({ outcome: "completed", content: "fixture volume" }); } });
                server.replies.push(same ? text("Kept.") : calls({ id: "old", name: "screen_task", arguments: DAY }));
                for (let i = 0; i < 3; i++) sink.write(Buffer.alloc(960));
                await w.observed(() => w.s().sending.kind === "soon", "the pause begins");
                assert.deepEqual([w.s().capture.kind, w.s().turn.kind], ["open", "thinking"]);
                assert.deepEqual(user(await requested(w, first + 1, "thinking before dictation ends")), [draft]);
                await turn();
                assert.deepEqual([w.captions, control.spoken, eleven.posts(), w.executions, w.partials], [[], [], [], [], []]);
                assert.equal(w.s().approval.kind, "none");
                if (resumed) {
                    sink.write(Buffer.alloc(960));
                    await until(() => w.s().turn.kind === "collecting", "resumed speech cancels thinking");
                }
                if (!same) server.replies.push(text("Kept."));
                for (let i = resumed ? 4 : 3; i <= events.length; i++) sink.write(Buffer.alloc(960));
                await until(() => w.s().turn.kind === "none" && w.captions.length > 0, "the final answer");
                if (command) {
                    assert.deepEqual(w.executions.map(call => call.id), ["media.volumeStep"]);
                    assert.equal(server.requests.length, first + 1);
                    continue;
                }
                assert.equal(server.requests.length, first + (same ? 1 : 2));
                if (!same) assert.deepEqual(user(server.requests.at(-1).body), rollover ? [final] : [draft, REPLACED + final]);
                assert.deepEqual(w.captions.filter(row => row[1] === "user").map(row => row[4]), [final]);
                assert.deepEqual(w.executions, []);
                assert.equal(w.rows().some(row => row.kind === "action" && row.tool === "screen.task"), false);
                await until(() => external ? eleven.posts().length > 0 : control.spoken.length > 0, "the voice answers");
                assert.deepEqual(external ? eleven.posts().map(row => row.text) : control.spoken, ["Kept."]);
            } finally {
                await w.close();
                await dropConnections(server);
            }
        }
    } finally { await eleven.close(); }
}

const REPLACED = "My previous unfinished request is replaced by the following request.\n";
// Both providers report the first words on the open capture before they
// deliver the recognized segment. Keep the brain and the turn gate real.
async function groupToggleSpeech(root, server) {
    await dictationPause(root, server);
    const kit = Fixture.copy(root);
    const TurnEnd = require(path.join(kit.folder, "backend/TurnEnd.js"));
    for (const [words, wait] of [["Turn the lights on.", 1200], ["What is this for?", 1200], ["", 1200], ["Open the browser and", 3000], ["So I need, um...", 3000]])
        assert.equal(TurnEnd.wait(words), wait, words);
    const adapters = {
        realtime: require(path.join(kit.folder, "backend/Realtime.js")),
        gemini: require(path.join(kit.folder, "backend/GeminiLive.js"))
    };
    const replacements = [];
    for (const { setting, account: provider, base } of REFUSED_VOICES) {
        const accounts = { ...elevenAccounts, resolve: id => ({ id, provider, source: { kind: "keyring",
            reference: { provider, account: id, origin: new URL(base.replace("wss:", "https:")).origin } } }) };
        const apps = { claude: "ClaudeCode", codex: "CodexHarness", copilot: "CopilotHarness", pi: "PiHarness" };
        for (const scenario of ["rollover", "slow-first", "blank-first", "replacement", ...Object.keys(apps), "press", "finished", "unfinished", "joined", "long", "send-in-noise", "noise-after-the-send",
            "reset", "prefix", "stop-reset-held", "stop-reset-soon"]) {
            let events, sink;
            const answers = [];
            const active = scenario === "rollover" ? Fixture.copy(root, SHORT_HISTORY) : kit;
            const adapter = active === kit ? adapters[setting]
                : require(path.join(active.folder, "backend", setting === "realtime" ? "Realtime.js" : "GeminiLive.js"));
            adapter.create = () => ({
                port: { open(e, callbacks) { events = callbacks; }, close() {}, release() {}, flush() {} },
                captureSink: () => ({}), select() {}, heard: () => null,
                commentary(id, item) { answers.push(item.content); return true; }
            });
            Fixture.reset();
            const app = apps[scenario];
            const remote = scenario === "replacement" || app !== undefined;
            const requests = [];
            const original = global.fetch;
            const brain = remote ? { ...accounts, choose: id => ({ kind: "accepted",
                account: app ? { id, provider: scenario, model: "fixture-model", source: { kind: "cli", directory: root } }
                    : { ...accounts.resolve(id), model: "fixture-model" } }) } : accounts;
            const displays = [];
            const w = rig(active, remote ? { requests } : server, { accounts: brain, holdToTalk: false, display: (...args) => displays.push(args),
                settings: { voiceProvider: setting, voiceAccount: "voice" } });
            try {
                const ports = w.runner.ports;
                ports.speech = w.engine.speech;
                ports.capture = {
                    open(e, done) { sink = w.engine.captureSink(e); done(); },
                    close(e, done) { done({ speech: true }); }
                };
                const say = (id, words) => {
                    sink.speechFrame(true);
                    const segment = sink.inputSegment;
                    sink.speechEnd(true);
                    events.recognized(segment, id, words);
                };
                const sound = ms => {
                    for (let at = 0; at < ms; at += 100) {
                        sink.speechFrame(sink.inputSegment === undefined);
                        w.advanceRunner(100);
                    }
                    sink.speechFrame(false);
                };
                const ended = (id, words) => {
                    const segment = sink.inputSegment;
                    sink.speechEnd(true);
                    events.recognized(segment, id, words);
                };
                const where = setting + " " + scenario;
                w.runner.dispatch({ type: "talk-down" });
                w.advanceRunner(1000);
                if (scenario === "rollover") {
                    server.replies.push(text(""));
                    say("first", "First turn.");
                    w.advanceRunner(1240);
                    await until(() => w.s().turn.kind === "none", where);
                    const epoch = w.s().history.epoch;
                    const first = server.requests.length;
                    w.captions.length = 0;
                    say("second", "What time is it?");
                    assert.deepEqual(user(await requested(w, first + 1, where)), ["What time is it?"]);
                    assert.equal(w.s().history.epoch, epoch + 1);
                    assert.deepEqual(w.captions, []);
                    w.runner.dispatch({ type: "stop" });
                    w.advanceRunner(2000);
                    assert.deepEqual(w.captions, []);
                    continue;
                }
                if (scenario.endsWith("-first")) {
                    const first = server.requests.length;
                    const slow = scenario === "slow-first";
                    say("first", slow ? "What time is it?" : "");
                    if (slow) await requested(w, first + 1, where);
                    w.advanceRunner(1500);
                    say("second", "In London?");
                    await requested(w, first + (slow ? 2 : 1), where);
                    server.replies.push(text("Done."));
                    w.advanceRunner(1240);
                    await until(() => w.s().turn.kind === "none", where);
                    assert.deepEqual(w.captions.filter(row => row[1] === "user").map(row => row[4]),
                        [slow ? "What time is it? In London?" : "In London?"], where);
                    continue;
                }
                if (remote) {
                    w.runner.dispatch({ type: "voice-mute" });
                    // Capture the labelled prompt at each app's driver boundary.
                    if (app) {
                        const driver = require(path.join(kit.folder, "backend", app + ".js"));
                        driver.create = () => ({
                            start() {}, close() {}, cancel: async () => {},
                            send({ items }) {
                                requests.push({ body: { messages: [{ role: "user", content: items.map(item => item.content).join("\n") }] } });
                                return { release: { labels: ["speech"], needed: [], withheld: [] },
                                    events: (async function* () {
                                        yield { kind: "text", text: requests.length === 1 ? "Discard me." : "Keep me." };
                                        yield { kind: "done", reason: "stop" };
                                    })() };
                            }
                        });
                    } else global.fetch = async (url, request) => {
                        assert.equal(new URL(url).origin, brain.resolve("fixture-account").source.reference.origin);
                        requests.push({ body: JSON.parse(request.body) });
                        const answer = requests.length === 1 ? "<step>Reading the old request</step>Discard me." : "Keep me.";
                        return new Response(text(answer).map(frame => Frames.encode(frame, provider)).join(""),
                            { headers: { "content-type": "text/event-stream" } });
                    };
                    say("first", "Tell me about the");
                    await requested(w, 1, where);
                    await turn();
                    w.advanceRunner(3000);
                    const before = [w.captions.slice(), displays.slice(), answers.slice()];
                    say("second", "history of the moon.");
                    const body = await requested(w, 2, where);
                    replacements.push({ provider: app ?? provider, words: user(body).slice(-1), before, captions: w.captions.slice(),
                        answers: answers.slice(), actions: w.executions.slice() });
                    w.advanceRunner(1240);
                    await until(() => w.s().turn.kind === "none", where);
                    assert.deepEqual(answers, ["Keep me."], where);
                    assert.deepEqual(displays.map(args => args[2].text), ["Keep me."], where);
                    say("third", "And Mars?");
                    assert.equal(user(await requested(w, 3, where)).at(-1), "And Mars?");
                    continue;
                }
                if (scenario.startsWith("stop-reset-")) {
                    const prior = server.requests.length;
                    server.replies.push(text("Monday is free."));
                    say("prior", "What about Monday?");
                    await requested(w, prior + 1, "the earlier question reaches the brain");
                    w.advanceRunner(1500);
                    await until(() => w.s().turn.kind === "none", "the earlier answer completes");
                    w.runner.dispatch({ type: "close" });
                    w.runner.dispatch({ type: "talk-down" });
                }
                const first = server.requests.length;
                if (scenario === "reset" || scenario === "prefix" || scenario.startsWith("stop-reset-")) {
                    say("first", "New conversation.");
                    events.inputEnded({ capture: w.s().capture.op, empty: false });
                    const epoch = w.s().history.epoch;
                    w.advanceRunner(scenario === "stop-reset-held" ? 100 : 1000);
                    assert.equal(w.s().history.epoch, epoch, where + ": waits for the pause");
                    if (scenario.startsWith("stop-reset-")) {
                        assert.equal(w.s().sending.kind, scenario === "stop-reset-held" ? "held" : "soon");
                        w.runner.dispatch({ type: "stop" });
                        w.advanceRunner(1500);
                        w.advanceRunner(0);
                        assert.equal(w.s().history.epoch, epoch, where + ": Stop cancels the reset");
                        assert.equal(w.s().conversation.kind, "active");
                        assert.equal(w.s().sending.kind, "none");
                        assert.equal(server.requests.length, first);
                        say("followup", "And Tuesday?");
                        const request = user(await requested(w, first + 1, "the follow-up after Stop")).at(-1);
                        assert.match(request, /What about Monday\?.*And Tuesday\?/s);
                        assert.doesNotMatch(request, /New conversation/);
                    } else if (scenario === "prefix") {
                        say("second", "Is that a command?");
                        const body = await requested(w, first + 1, "the joined words");
                        assert.deepEqual(user(body), ["New conversation. Is that a command?"]);
                        assert.equal(w.s().history.epoch, epoch);
                    } else {
                        w.advanceRunner(500);
                        assert.equal(w.s().history.epoch, epoch + 1);
                        assert.equal(w.s().conversation.kind, "active");
                        assert.equal(server.requests.length, first);
                    }
                    continue;
                }
                const words = ["press", "finished", "noise-after-the-send"].includes(scenario) ? "What time is it?" : "Tell me about the";
                say("first", words);
                events.inputEnded({ capture: w.s().capture.op, empty: false });
                assert.deepEqual(user(await requested(w, first + 1, "the brain has the words")), [words]);
                if (scenario === "press") {
                    w.runner.dispatch({ type: "talk-down" });
                    assert.equal(w.s().conversation.kind, "ended", where + ": the press closes the call");
                    w.advanceRunner(4000);
                    await turn();
                    assert.deepEqual(answers, [], where);
                    continue;
                }
                if (scenario === "joined") {
                    w.advanceRunner(2800);
                    say("second", "history of the moon.");
                    const body = await requested(w, first + 2, "the joined request");
                    assert.equal(user(body).at(-1), REPLACED + "Tell me about the history of the moon.", where);
                }
                // A request longer than any one join, still inside its wait.
                if (scenario === "long") {
                    w.advanceRunner(300);
                    sound(4000);
                    ended("second", "history of the");
                    await requested(w, first + 2, "the longer request");
                    w.advanceRunner(2500);
                    say("third", "moon.");
                    const body = await requested(w, first + 3, "the whole request");
                    assert.equal(user(body).at(-1), REPLACED + "Tell me about the history of the moon.", where);
                }
                // A television: sound with short gaps, no pause that sends.
                if (scenario === "send-in-noise") {
                    for (let at = 0; at < 14300; at += 1300) {
                        w.advanceRunner(300);
                        sound(1000);
                        ended("gap-" + at, "");
                    }
                    assert.equal(w.Session.canSend(w.s()), false, where + ": no Send before 15 s");
                    w.advanceRunner(300);
                    sound(1000);
                    assert.deepEqual([w.Session.phaseOf(w.s()), w.Session.canSend(w.s())], ["listening", true], where + ": gaps do not restart the count");
                    const noisy = sink;
                    const segment = noisy.inputSegment;
                    w.runner.dispatch({ type: "send" });
                    noisy.speechEnd(true);
                    w.advanceRunner(500);
                    events.recognized(segment, "second", "history of the moon.");
                    const body = await requested(w, first + 2, "the rest of the words");
                    assert.equal(user(body).at(-1), REPLACED + "Tell me about the history of the moon.", where);
                    assert.deepEqual([w.s().turn.kind, w.s().capture.kind, sink === noisy], ["thinking", "closed", true],
                        where + ": the noise cannot reach the sent request");
                }
                if (scenario === "noise-after-the-send") {
                    for (const ms of [600, 640]) w.advanceRunner(ms);
                    const look = () => [w.Session.phaseOf(w.s()), w.Session.offersStop(w.s()), w.Session.canSend(w.s())];
                    assert.deepEqual(look(), ["thinking", true, false], where);
                    sound(14800);
                    assert.deepEqual(look(), ["thinking", true, false], where + ": sound after the send changes nothing at first");
                    sound(200);
                    assert.deepEqual(look(), ["listening", false, true], where + ": then Send frees the answer it holds back");
                    ended("noise", "");
                }
                server.replies.push(text("Done."));
                const wait = scenario === "unfinished" ? 3000 : scenario === "send-in-noise" ? 720 : 1220;
                w.advanceRunner(wait - 20);
                await turn();
                assert.deepEqual(answers, [], where + ": no answer before the wait ends");
                w.advanceRunner(40);
                await until(() => w.s().turn.kind === "none", "the reply finishes");
                assert.deepEqual(answers, ["Done."], where);
                assert.equal(w.s().capture.kind, "open", where + ": the call listens again");
                assert.deepEqual(w.faults, []);
            } finally {
                global.fetch = original;
                await w.close();
                await dropConnections(server);
            }
        }
    }
    assert.deepEqual(replacements.map(({ provider, words }) => [provider, words]),
        ["openai", "ClaudeCode", "CodexHarness", "CopilotHarness", "PiHarness", "gemini", "ClaudeCode", "CodexHarness", "CopilotHarness", "PiHarness"]
            .map(provider => [provider, [REPLACED + "Tell me about the history of the moon."]]));
    for (const { provider, before, captions, answers, actions } of replacements)
        assert.deepEqual([before, captions, answers, actions], [[[], [], []], [], [], []], provider);
    return 0;
}

// A confirmed screen task that runs, and what the user says beside it.
const DAY = { task: "Show the calendar for June and select the first Monday.", name: "Select a day" };
const SAYS = { accepted: "I passed that on.", late: "That came too late for the task.", refused: "The task could not take that.",
    running: "The task is still running.", unclear: "If that was for the task, start with the word correction, in English.",
    further: "That needs a new permission, so I stopped the task." };
async function screenTaskRuns(w, server) {
    server.replies.push(calls({ id: "day", name: "screen_task", arguments: DAY }));
    await w.observed(() => w.s().approval.kind === "held", "the task waits for its card");
    const held = w.s().approval;
    w.runner.dispatch({ type: "shown", gen: held.gen, op: held.op, id: held.id });
    w.advanceRunner(1000);
    w.runner.dispatch({ type: "confirm", gen: held.gen, id: held.id, digest: held.digest, source: "button" });
    assert.equal(w.s().action.tool, "screen.task");
    return { ...w.s().action, requests: server.requests.length };
}

// An adapter whose own final waits for late.wait, while a case sets one.
async function lateFinals(check) {
    const { select } = Fixture.row, late = { wait: null };
    Fixture.row.select = (...args) => {
        const selected = select(...args);
        return { ...selected, open(context) {
            const adapter = selected.open(context);
            return { ...adapter, transcribe(frames, options) {
                const { wait } = late, output = adapter.transcribe(frames, options);
                return { [Symbol.asyncIterator]() { return this; }, return: () => output.return(), async next() {
                    const step = await output.next();
                    if (step.value?.kind === "final") await wait;
                    return step;
                } };
            } };
        } };
    };
    try { await check(late); } finally { Fixture.row.select = select; }
}

// The local voice: one recording an utterance, in both Talk modes, with the
// words from the row's own final and from the core's dictation recording.
async function localCorrections(kit, server, only = null) {
    // A recording in which nobody speaks, for as long as it stays open.
    const quiet = () => utterance("");
    const run = async (name, hold, check, fixture = {}) => {
        if (only !== null && only !== name) return;
        for (const dictation of [false, true]) {
            Fixture.reset({ dictation, ...fixture });
            server.replies.length = 0;
            const w = rig(kit, server, { screenTask: true, holdToTalk: hold });
            const spoken = [];
            // With an open call the recorder opens by itself, so its script
            // must stand before; with the key each press brings its own.
            const says = async words => {
                w.dictation.text = words;
                const calls = w.dictation.calls.length;
                control.utterances.unshift(utterance(words, [], hold ? null : [{ kind: "heard" }, dictation ? { kind: "ended", speech: true } : { kind: "final", text: words }],
                    hold ? {} : { afterFrames: 2 }));
                if (hold) {
                    w.runner.dispatch({ type: "talk-down" });
                    await until(() => w.s().capture.kind === "open", name + ": the key opens the microphone");
                    if (dictation) await until(() => w.dictation.calls.length > calls, name + ": the recording runs");
                    await turn();
                    release(w);
                } else w.runner.dispatch({ type: "capture-rebind", gen: w.s().capture.gen, op: w.s().capture.op });
            };
            const hears = async line => {
                await until(() => control.spoken.length > spoken.length, name + ": Jarvis says " + line);
                spoken.push(line);
                assert.deepEqual(control.spoken, spoken, name);
                await playOut(w);
                assert.equal(w.s().playback.kind, "idle");
            };
            try {
                control.utterances.push(utterance("Select a day.", [], null, hold ? {} : { afterFrames: 1 }));
                w.dictation.text = "Select a day.";
                w.runner.dispatch({ type: "talk-down" });
                await until(() => w.s().capture.kind === "open" || w.s().turn.kind === "thinking", "the call listens");
                if (dictation) await until(() => w.dictation.calls.length !== 0, "the recording runs");
                if (hold) release(w);
                await until(() => w.s().turn.kind === "thinking", "the request");
                if (!hold) control.utterances.push(...Array.from({ length: 12 }, quiet));
                const task = await screenTaskRuns(w, server);
                if (!hold) await until(() => w.s().capture.kind === "open", name + ": the microphone listens beside the task");
                else await until(() => w.s().capture.kind === "closed", name + ": the microphone waits for the key");
                const unchanged = () => {
                    assert.deepEqual([w.s().action.op, w.s().action.kind, w.s().turn.op, w.s().approval.kind, w.s().fault.kind, server.requests.length],
                        [task.op, "running", task.brain, "none", "none", task.requests], name + ": the task goes on");
                    assert.deepEqual(w.faults, []);
                };
                await check(w, { task, says, hears, unchanged, dictation });
            } finally {
                await w.close();
                await dropConnections(server);
            }
        }
    };
    for (const hold of [false, true]) {
        const mode = hold ? "-hold" : "-open";
        await run("inside" + mode, hold, async (w, { says, hears, unchanged }) => {
            for (const words of ["No, the second one.", "No, the third one."]) {
                const count = w.task.changes.length;
                await says(words);
                await until(() => w.task.changes.length > count, "the words reach the task: " + words);
                assert.equal(w.task.changes.at(-1).words, words);
                assert.equal(control.spoken.length, count, "nothing is said before OpenAI has the words");
                w.task.changes.at(-1).done("accepted");
                await hears(SAYS.accepted);
                unchanged();
                if (!hold) await until(() => w.s().capture.kind === "open", "the call listens again");
            }
            await says("No, July.");
            await until(() => w.task.changes.length === 3, "a third change");
            w.task.changes.at(-1).done("refused");
            await hears(SAYS.refused);
            unchanged();
            assert.deepEqual(w.task.cancelled, []);
        });
        await run("talk" + mode, hold, async (w, { says, hears, unchanged }) => {
            await says("How far are you?");
            await hears(SAYS.running);
            unchanged();
            // With an open microphone the next recording is what follows talk.
            const over = async left => {
                await until(() => control.utterances.length < left && w.s().capture.kind === "open", "the talk is over");
                await turn();
            };
            let left = control.utterances.length;
            await says("Can you pass me the salt?");
            // Someone who held the key talked to Jarvis and gets a line.
            if (hold) await hears(SAYS.running);
            else await over(left);
            unchanged();
            await says("No, " + (hold ? "la azul." : "the dentist."));
            await hears(SAYS.unclear);
            unchanged();
            // How to say it is told once in a task.
            if (!hold) await until(() => w.s().capture.kind === "open", "the call listens again");
            left = control.utterances.length;
            await says("No, " + (hold ? "la verde." : "the plumber."));
            if (hold) await hears(SAYS.running);
            else await over(left);
            assert.equal(control.spoken.filter(line => line === SAYS.unclear).length, 1);
            unchanged();
            assert.deepEqual([w.task.changes, w.task.cancelled], [[], []], "nothing of it reached the task");
        });
        await run("stop" + mode, hold, async (w, { says }) => {
            const { stops } = w.s();
            await says("Stop.");
            await until(() => w.task.cancelled.length === 1, "the spoken Stop ends the task");
            assert.deepEqual([w.task.cancelled, w.s().stops, w.s().conversation.kind, w.task.changes], [["requested"], stops + 1, "active", []]);
            assert.ok(w.rows().some(row => row.kind === "cleanup" && row.tool === "stop"), "a spoken Stop leaves the row of a pressed one");
        });
        await run("further" + mode, hold, async (w, { task, says, hears }) => {
            await says("No, send it to Bob.");
            await until(() => w.task.cancelled.length === 1, "the task is ended first");
            assert.deepEqual(w.task.cancelled, ["changed"]);
            w.advanceRunner(500);
            for (let i = 0; i < 20; i++) await turn();
            assert.deepEqual([w.s().action.op, w.s().approval.kind, server.requests.length], [task.op, "none", task.requests],
                "no request and no card before the task has ended");
            const end = "The task on the screen was stopped, because the user asked for a change that needs a new permission.";
            w.task.end("unknown", end, "changed");
            const body = await requested(w, task.requests + 1, "the words are a new request");
            assert.ok(user(body).at(-1).endsWith(end + "\n\nNo, send it to Bob."), "the end of the task, then the user's words alone");
            await hears(SAYS.further);
            server.replies.push(calls({ id: "send", name: "screen_task", arguments: { task: "Send the day to Bob.", name: "Send the day" } }));
            await w.observed(() => w.s().approval.kind === "held", "the new request has a card of its own");
            assert.deepEqual([w.s().action.kind, w.s().approval.details.endsWith("Send the day to Bob.")], ["none", true]);
            assert.deepEqual(w.task.changes, []);
        });
        // A recording that fails is that recording's end alone.
        await run("failure" + mode, hold, async (w, { says, hears, unchanged, dictation }) => {
            const bad = utterance("", [], [{ kind: "nonsense" }], { afterFrames: 1 });
            control.utterances.unshift(bad);
            if (dictation) w.dictation.start = "refused: dictation=busy";
            if (hold) {
                w.runner.dispatch({ type: "talk-down" });
                await hears(SAYS.refused);
                // The key is still down, and the failed hold is over: no
                // second recording and no second line.
                for (let i = 0; i < 20; i++) await turn();
                assert.deepEqual([w.s().capture.kind, w.s().input.kind, control.spoken.length], ["closed", "released", 1]);
                release(w);
            } else {
                w.runner.dispatch({ type: "capture-rebind", gen: w.s().capture.gen, op: w.s().capture.op });
                await until(() => !control.utterances.includes(bad) && w.s().capture.kind === "open", "the recording fails");
                for (let i = 0; i < 20; i++) await turn();
            }
            unchanged();
            if (dictation) w.dictation.start = "ok";
            // The next try comes after a pause, not in a loop.
            if (!hold) { w.advanceRunner(1000); await until(() => w.s().capture.kind === "open", "the call listens again"); }
            await says("No, the second one.");
            await until(() => w.task.changes.length === 1, "a later recording works");
            unchanged();
        });
        // A recorder that ends by itself, as with its headset gone, leaves the
        // task without a microphone. No other one follows before the task ends.
        await run("recorder" + mode, hold, async (w, { task, unchanged }) => {
            const marker = path.join(process.env.HOME, "capture-exits"), exits = w.audio.captureExited;
            let count = 0;
            w.audio.captureExited = function (...args) { count++; return exits.apply(this, args); };
            fs.writeFileSync(marker, "");
            try {
                control.utterances.unshift(quiet());
                if (hold) w.runner.dispatch({ type: "talk-down" });
                else w.runner.dispatch({ type: "capture-rebind", gen: w.s().capture.gen, op: w.s().capture.op });
                await until(() => count === 1 && w.s().input.kind === "released", "the recorder ends");
                await new Promise(done => setTimeout(done, 300));
                w.advanceRunner(1000);
                await turn();
                assert.deepEqual([count, w.s().capture.kind], [1, "closed"], "no loop of recorders");
                if (hold) release(w);
                unchanged();
            } finally { fs.unlinkSync(marker); }
            server.replies.push(text("Done."));
            w.task.end("completed", "Skydive finished the task.", "done");
            await requested(w, task.requests + 1, "the brain gets the end of the task");
            await until(() => w.s().playback.kind === "playing", "the reply plays");
            await playOut(w);
            if (!hold) await until(() => w.s().capture.kind === "open", "the call listens again");
            assert.deepEqual([w.s().conversation.kind, w.s().fault.kind], ["active", "none"]);
        });
    }
    await run("silent-hold", true, async (w, { unchanged }) => {
        control.utterances.push(quiet());
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "the key opens the microphone");
        release(w);
        await until(() => w.s().capture.kind === "closed", "the key is up");
        for (let i = 0; i < 20; i++) await turn();
        unchanged();
        assert.equal(w.s().conversation.kind, "active");
        assert.deepEqual(control.spoken, []);
    });
    // Both of two quick holds change the task: a press leaves the words of the
    // recording before it on their way.
    await lateFinals(late => run("two-holds", true, async (w, { says, unchanged, dictation }) => {
        const words = gate(), send = w.dictation.send;
        if (dictation) w.dictation.send = (kind, ...args) => {
            if (kind === "dictation.stop") void words.wait.then(() => send(kind, ...args));
            else send(kind, ...args);
        };
        else late.wait = words.wait;
        await says("No, the second one.");
        await until(() => w.s().capture.kind === "closed", "the first recording is over");
        w.dictation.send = send;
        late.wait = null;
        control.utterances.push(utterance("No, July."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "the key opens the microphone again");
        words.open();
        await until(() => w.task.changes.length === 1, "the words of the first hold reach the task");
        release(w);
        if (dictation) w.dictation.text = "No, July.";
        await until(() => w.task.changes.length === 2, "the words of the second hold reach the task");
        assert.deepEqual(w.task.changes.map(change => change.words), ["No, the second one.", "No, July."]);
        unchanged();
    }));
    await run("late", true, async (w, { task, hears }) => {
        control.utterances.push(utterance("No, the second one."));
        w.dictation.text = "No, the second one.";
        const starts = w.dictation.calls.length;
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "the key opens the microphone");
        if (control.dictation) await until(() => w.dictation.calls.length > starts, "the recording runs");
        await turn();
        w.task.end("completed", "Skydive finished the task.", "done");
        await requested(w, task.requests + 1, "the brain gets the end of the task");
        await hears(SAYS.late);
        assert.deepEqual(w.task.changes, []);
        release(w);
        assert.deepEqual([w.s().conversation.kind, w.s().turn.op], ["active", task.brain]);
    });
}

// The cloud voices: their segments beside a task interrupt nothing, and the
// pause after them judges the words.
async function cloudCorrections(kit, server) {
    const adapters = { realtime: require(path.join(kit.folder, "backend/Realtime.js")), gemini: require(path.join(kit.folder, "backend/GeminiLive.js")) };
    for (const { setting, account: provider, base } of REFUSED_VOICES) for (const hold of [false, true]) {
        const accounts = { ...elevenAccounts, resolve: id => ({ id, provider, source: { kind: "keyring",
            reference: { provider, account: id, origin: new URL(base.replace("wss:", "https:")).origin } } }) };
        let events, sink;
        const answers = [], selected = [], flushed = [];
        adapters[setting].create = () => ({
            port: { open(e, callbacks) { events = callbacks; }, close() {}, release() {}, flush(e) { flushed.push(e); } },
            captureSink: () => ({}), select(id) { selected.push(id); }, heard: () => null,
            commentary(id, item) { answers.push([id, item.content]); return true; }
        });
        Fixture.reset();
        server.replies.length = 0;
        const w = rig(kit, server, { accounts, screenTask: true, holdToTalk: hold, settings: { voiceProvider: setting, voiceAccount: "voice" } });
        const where = setting + (hold ? " hold" : " open");
        try {
            w.runner.ports.speech = w.engine.speech;
            w.runner.ports.capture = { open(e, done) { sink = w.engine.captureSink(e); done(); }, close(e, done) { done({ speech: true }); } };
            w.runner.dispatch({ type: "talk-down" });
            w.advanceRunner(1000);
            if (hold) {
                // Without a task a held key keeps the adapter's own request.
                sink.speechFrame?.(true);
                assert.equal(sink.inputSegment, undefined, where);
                const capture = w.s().capture.op;
                events.inputEnded({ capture, empty: false });
                w.runner.dispatch({ type: "talk-up" });
                events.delegation({ id: "request", text: "Select a day." });
            } else {
                sink.speechFrame(true);
                const segment = sink.inputSegment;
                sink.speechEnd(true);
                events.recognized(segment, "request", "Select a day.");
                w.advanceRunner(1300);
            }
            const task = await screenTaskRuns(w, server);
            const before = selected.length;
            const says = (id, ...parts) => {
                if (hold) w.runner.dispatch({ type: "talk-down" });
                assert.equal(w.s().capture.kind, "open", where);
                for (const [index, words] of parts.entries()) {
                    sink.speechFrame(true, true);
                    const segment = sink.inputSegment;
                    sink.speechEnd(true);
                    w.advanceRunner(300);
                    events.recognized(segment, id + index, words);
                }
                events.inputEnded({ capture: w.s().capture.op, empty: false });
                if (hold) w.runner.dispatch({ type: "talk-up" });
            };
            const unchanged = () => assert.deepEqual([w.s().action.op, w.s().turn.op, w.s().turn.kind, w.s().conversation.kind, selected.length, flushed.length, w.task.cancelled.length, server.requests.length],
                [task.op, task.brain, "thinking", "active", before, 0, 0, task.requests], where + ": nothing is interrupted");
            says("change-", "No, the second", "one.");
            unchanged();
            assert.deepEqual(w.task.changes, [], where + ": the words wait for the pause");
            assert.equal(w.Session.offersStop(w.s()), true);
            w.advanceRunner(1300);
            assert.deepEqual(w.task.changes.map(change => change.words), ["No, the second one."], where);
            w.task.changes[0].done("accepted");
            assert.deepEqual(answers, [["request", SAYS.accepted]], where);
            unchanged();
            says("talk-", "The dog needs to go out.");
            w.advanceRunner(1300);
            assert.equal(answers.length, hold ? 2 : 1, where);
            // A sound with no words is nothing.
            says("noise-", "");
            w.advanceRunner(1300);
            unchanged();
            says("more-", "No, send it", "to Bob.");
            w.advanceRunner(1300);
            assert.deepEqual([w.task.cancelled, w.s().action.op, server.requests.length], [["changed"], task.op, task.requests], where);
            w.task.end("unknown", "The task on the screen was stopped.", "changed");
            const body = await requested(w, task.requests + 1, "the words are a new request");
            assert.ok(user(body).at(-1).endsWith("\n\nNo, send it to Bob."), where);
            assert.equal(selected.at(-1), "more-1", where + ": the voice answers the new request");
            assert.deepEqual(answers.at(-1), ["more-1", SAYS.further], where);
            assert.ok(w.captions.some(row => row[1] === "user" && row[4] === "No, send it to Bob."), where);
            assert.deepEqual(w.faults, []);
        } finally {
            await w.close();
            await dropConnections(server);
        }
    }
}

async function groupCorrections(root, server) {
    const kit = Fixture.copy(root);
    await localCorrections(kit, server);
    await cloudCorrections(kit, server);
    let controls = 0;
    for (const [name, needle, replacement, check] of [
        ["correction-as-request", "whatever ends first.\n        const task = changeable(c);", "whatever ends first.\n        const task = null;", kit => localCorrections(kit, server, "inside-hold")],
        ["correction-failure-ends-call", "if (task !== null) { lostWords(); return; }", "", kit => localCorrections(kit, server, "failure-hold")],
        ["correction-interrupts", "const task = sink.inputSegment === undefined && onset ? changeable(c) : null;", "const task = null;", kit => cloudCorrections(kit, server)]
    ]) {
        await assert.rejects(() => check(Fixture.copy(root, [[needle, replacement]])), assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
    return controls;
}

async function keyRefusedHold(root, handshake, engineEdits = []) {
    const origin = "http://127.0.0.1:" + handshake.address().port;
    const from = fs.mkdtempSync(path.join(root, "key-refused-plugin-"));
    const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
    fs.cpSync(path.join(plugin, "backend"), path.join(from, "backend"), { recursive: true });
    for (const name of ["AccountProviders.js", "Session.js", "JarvisProtocol.js", "manifest.json"])
        fs.copyFileSync(path.join(plugin, name), path.join(from, name));
    const providers = path.join(from, "backend/Providers.js");
    let table = fs.readFileSync(providers, "utf8");
    for (const voice of REFUSED_VOICES) {
        assert.equal(table.split(voice.base).length - 1, 1, "provider base edit match: " + voice.base);
        table = table.replace(voice.base, origin.replace("http:", "ws:") + voice.path);
    }
    fs.writeFileSync(providers, table);
    const { Engine } = Fixture.copy(root, engineEdits, from);
    for (const voice of REFUSED_VOICES) {
        const keyOf = id => ({ id, provider: voice.account, label: id, model: "",
            source: { kind: "keyring", reference: { provider: voice.account, account: id, origin, attributes: { service: "vgs-jarvis" } } } });
        const answers = [], records = [], failures = [];
        let settings = null;
        // Secrets.revision: a new one for each write of the stored list.
        let revision = 1;
        // The stream failure rejudges and closes an acquired conversation,
        // so its state port must supply the complete Session contract.
        const sessionState = load(path.join(from, "Session.js")).initial();
        const engine = Engine.create({ captionLimit: 1, state: () => sessionState,
            accounts: () => ({ secrets: { lookup: () => Buffer.from("test-key-must-stay-private"), revision: () => String(revision) }, choose: elevenAccounts.choose,
                resolve: id => ["key 1", "key 2"].includes(id) ? keyOf(id) : null }),
            clock: { now: () => performance.now(), wallNow: Date.now,
                set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) },
            policy: () => ({ profile: "standard", cloudVision: "ask" }),
            audit: { before: (event, start) => ({ kind: "started", value: start() }), record: event => { records.push(event); return { kind: "recorded" }; } },
            configured: answer => answers.push(answer), rejudge: () => answers.push(engine.configure(settings)) });
        const judged = key => {
            settings = { brain: "a", holdToTalk: false, voiceProvider: voice.setting, voiceAccount: key, voice: "" };
            return engine.configure(settings);
        };
        const cause = answer => [answer.kind, answer.cause, answer.causes?.[0]];
        const talk = async (op, status, label) => {
            handshake.status = status;
            const before = failures.length;
            engine.speech.open({ gen: 0, op }, { failed: reason => failures.push(reason), idle() {}, due() {}, delegation() {} });
            await until(() => failures.length === before + 1, label + ": the refused handshake fails the stream");
            return failures.at(-1);
        };
        let primary;
        try {
            assert.deepEqual(cause(judged("key 1")), ["ready", undefined, undefined], voice.setting + ": key 1 is ready");
            const published = answers.length;
            assert.equal(await talk(1, voice.status, voice.setting), "live=key-refused", voice.setting + ": the adapter's cause");
            assert.deepEqual([records.at(-1).outcome, records.at(-1).cause], ["failed", "key-refused"], voice.setting + ": the stream's closing row");
            assert.equal(answers.length, published + 1, voice.setting + ": the daemon judges again");
            assert.deepEqual(cause(answers.at(-1)), ["unconfigured", "speech=live-key-refused", "speech=live-key-refused"],
                voice.setting + ": the refused key holds Talk");
            assert.deepEqual(cause(judged("key 1")), ["unconfigured", "speech=live-key-refused", "speech=live-key-refused"],
                voice.setting + ": the same key stays held");
            assert.deepEqual(cause(judged("key 2")), ["ready", undefined, undefined], voice.setting + ": another key is ready");
            assert.deepEqual(cause(judged("key 1")), ["ready", undefined, undefined], voice.setting + ": the hold ended with the key change");
            assert.equal(await talk(3, voice.status, voice.setting + " again"), "live=key-refused", voice.setting + ": key 1 refused again");
            assert.deepEqual(cause(judged("key 1")), ["unconfigured", "speech=live-key-refused", "speech=live-key-refused"],
                voice.setting + ": key 1 held again");
            revision += 1;
            assert.deepEqual(cause(judged("key 1")), ["ready", undefined, undefined], voice.setting + ": key 1 stored again under its name is ready");
            const another = await talk(2, 500, voice.setting + " 500");
            assert.deepEqual([another, records.at(-1).cause], ["live=disconnected code=1006", "voice-stopped"], voice.setting + ": another refusal");
            assert.deepEqual(cause(judged("key 1")), ["ready", undefined, undefined], voice.setting + ": another refusal holds nothing");
        } catch (error) {
            primary = error;
            throw error;
        } finally {
            try { await engine.close(); }
            catch (cleanup) {
                if (primary !== undefined)
                    throw new AggregateError([primary, cleanup], "keyRefusedHold: primary and engine cleanup failed", { cause: primary });
                throw cleanup;
            }
        }
    }
}
async function keyRefusedGroup(root) {
    let controls = 0;
    const handshake = http.createServer((request, response) => { response.writeHead(404); response.end(); });
    handshake.status = 401;
    // The refusal's body is provider text, which no cause carries.
    handshake.on("upgrade", (request, socket) => socket.end("HTTP/1.1 " + handshake.status + " Refused\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"));
    await new Promise(resolve => handshake.listen(0, "127.0.0.1", resolve));
    try {
        await keyRefusedHold(root, handshake);
        for (const [name, needle, replacement] of [
            ["key-refused-unheld", "refusedKey = keyIdentity(c.plan.speech.key);", "void c;"],
            ["key-refused-unjudged", "refusedKey = keyIdentity(c.plan.speech.key);\n                        rejudge();",
                "refusedKey = keyIdentity(c.plan.speech.key);"],
            ["key-refused-stored-again", "JSON.stringify([key.reference, key.secrets.revision()])", "JSON.stringify(key.reference)"],
            ["key-refused-kept", 'if (plan.speech?.cause !== "speech=live-key-refused") refusedKey = null;', "void plan;"],
            ["key-refused-stream-cause", ', "live=key-refused": "key-refused" });', " });"],
            ["key-refused-any-fault", 'if (reason === "live=key-refused" && !closed) {', "if (!closed) {"]]) {
            await assert.rejects(() => keyRefusedHold(root, handshake, [[needle, replacement]]), assert.AssertionError, name + " must turn red");
            console.log("control=" + name + " detected");
            controls++;
        }
    } finally {
        handshake.closeAllConnections();
        await new Promise(resolve => handshake.close(resolve));
    }
    return controls;
}

const SPOKEN_CONTROLS = [
    ["elevenlabs-selected", 'if (settings.voiceProvider === "elevenlabs") return selectSpoken(', 'if (false) return selectSpoken('],
    ["elevenlabs-key-provider", 'voiceKey(settings, accounts, "elevenlabs", provider)', 'voiceKey(settings, accounts, "openai", provider)'],
    ["elevenlabs-hearing", "const hearing = selectHearing(settings, accounts, directories);\n    if (hearing.kind !== \"ready\")",
        "const hearing = { kind: \"ready\", recipients: [], voices: [] };\n    if (hearing.kind !== \"ready\")"],
    ["elevenlabs-recipient", "recipients: [...hearing.recipients, key.recipient],", "recipients: hearing.recipients,"],
    ["elevenlabs-reading-as-failed", 'read.voices === null || read.reading ? "speech=elevenlabs-voices-reading" : "speech=elevenlabs-voice"', '"speech=elevenlabs-voice"'],
    ["elevenlabs-unlisted-voice", ": read.known?.has(settings.voice) ? settings.voice : null;", ": settings.voice || null;"],
    ["elevenlabs-failed-read-drops-voice", "known: voices.length !== 0 ? new Set(voices.map(voice => voice.value)) : read.known", "known: voices.length !== 0 ? new Set(voices.map(voice => voice.value)) : null"],
    ["elevenlabs-never-held", 'voicesHeld: () => plan.speech?.kind === "unconfigured" && plan.speech.cause === "speech=elevenlabs-voice",', "voicesHeld: () => false,"],
    ["elevenlabs-list-throw-dropped", "if (lastSettings !== null) configured(judge(lastSettings));\n                } catch (error) { fatal(error); }",
        "if (lastSettings !== null) configured(judge(lastSettings));\n                } catch (error) { void error; }"]
];

async function elevenCases(kit, server, eleven, only = null) {
    const run = async (name, check, options = {}) => {
        if (only !== null && only !== name) return;
        Fixture.reset();
        server.replies.length = 0;
        eleven.reset();
        options.before?.();
        const logs = [];
        // The plan waits for the account's voices, so the rig's first
        // configure answers before it is ready.
        const w = rig(kit, server, { settings: ELEVEN_SETTINGS, accounts: elevenAccounts, log: line => logs.push(line), later: true, ...options });
        w.logs = logs;
        try { await check(w); } finally {
            await w.close();
            await dropConnections(server);
        }
    };
    const spoken = () => eleven.posts().map(record => record.text);
    const voiced = w => until(() => w.s().gate.kind === "up", "the plan is ready once the voices answered");

    // The account's voices reach the Voice setting through the engine's
    // offers, the user's own first, from keyed GETs that follow the next
    // page's token, each released and audited first. A preview speaks the
    // fixed sentence in the chosen voice through ElevenLabs, with no brain
    // request.
    await run("elevenlabs-voices", async w => {
        await until(() => w.engine.voices().length === 2, "the account's voices are offered");
        await voiced(w);
        assert.deepEqual(w.engine.voices(), [{ label: "My voice (cloned)", value: "Clone1" }, { label: "Rachel", value: "VoiceA" }]);
        const lists = eleven.records.filter(record => record.method === "GET");
        assert.deepEqual(lists.map(record => [record.url, record.headers["xi-api-key"], record.body]), [
            ["/v2/voices?page_size=100", ELEVEN_KEY, ""], ["/v2/voices?page_size=100&next_page_token=next", ELEVEN_KEY, ""]]);
        assert.deepEqual(w.rows().filter(row => row.kind === "release").map(row => [row.decision, row.outcome, row.effect]),
            lists.map(() => ["send", "pending", "external"]), "each page is audited before it leaves");
        const requests = w.server.requests.length;
        w.runner.dispatch({ type: "preview", voice: "VoiceA" });
        await settled(() => spoken().includes(PREVIEW), () => w.s().turn.kind === "none" && w.s().playback.kind === "idle", "the preview speaks");
        await playOut(w);
        const preview = eleven.posts().find(record => record.text === PREVIEW);
        assert.deepEqual([preview.url, preview.headers["xi-api-key"], w.server.requests.length],
            ["/v1/text-to-speech/VoiceA/stream?output_format=pcm_24000", ELEVEN_KEY, requests], "the chosen voice, no brain request");
    }, { before: () => {
        eleven.state.pages = [{ voices: [{ voice_id: "VoiceA", name: "Rachel", category: "premade" }], has_more: true, next_page_token: "next" },
            { voices: [{ voice_id: "Clone1", name: "My voice", category: "cloned" }], has_more: false, next_page_token: null }];
    } });

    // A list that fails later offers no voices and keeps the voice an
    // earlier read listed: the reply still speaks in it.
    await run("elevenlabs-voices-failed", async w => {
        await voiced(w);
        w.configure({ ...w.s().settings });
        await until(() => w.logs.includes("jarvis: speech=elevenlabs-voices-http status=500"), "the failed read is logged keyed");
        assert.deepEqual(w.engine.voices(), [], "a failed list offers none");
        await voiced(w);
        const first = await say(w, utterance("Say hello."));
        await requested(w, first + 1, "the request");
        server.replies.push(text("Hello there."));
        await until(() => spoken().includes("Hello there."), "the reply speaks");
        await playOut(w);
        assert.equal(eleven.posts().find(record => record.text === "Hello there.").url, "/v1/text-to-speech/VoiceA/stream?output_format=pcm_24000");
    }, { before: () => {
        eleven.state.pages = [{ voices: [{ voice_id: "VoiceA", name: "Rachel", category: "premade" }], has_more: false }, { status: 500 }];
    } });

    // A first read that fails holds a user with no chosen voice; no hello
    // follows the network's return, so a Talk, through the shipped daemon's
    // talk-down rule, reads the list again, and the plan speaks the first
    // listed voice.
    await run("elevenlabs-voices-retried", async w => {
        await until(() => w.logs.includes("jarvis: speech=elevenlabs-voices-http status=500"), "the first read fails");
        await until(() => w.engine.voicesHeld(), "the failed read holds the plan");
        assert.equal(w.s().gate.kind, "down", "Jarvis is not ready meanwhile");
        const daemon = fs.readFileSync(path.join(kit.folder, "backend/jarvisd.js"), "utf8");
        const rule = [...daemon.matchAll(/^ *(if \(\(message\.intent === "talk-down" \|\| message\.intent === "say"\) && [^\n]*judgeSetup\(\);)$/gm)];
        assert.equal(rule.length, 1, "one shipped talk-down judgement");
        vm.runInNewContext(rule[0][1], { message: { intent: "talk-down" }, engine: w.engine, judgeSetup: () => w.configure({ ...w.s().settings }) });
        await voiced(w);
        assert.deepEqual(w.engine.voices(), [{ label: "My voice (cloned)", value: "Clone1" }, { label: "Rachel", value: "VoiceA" }]);
        const first = await say(w, utterance("Say hello."));
        await requested(w, first + 1, "the request");
        server.replies.push(text("Hello there."));
        await until(() => spoken().includes("Hello there."), "the reply speaks");
        await playOut(w);
        assert.equal(eleven.posts().find(record => record.text === "Hello there.").url, "/v1/text-to-speech/Clone1/stream?output_format=pcm_24000",
            "the first listed voice");
    }, { settings: { ...ELEVEN_SETTINGS, voice: "" }, before: () => {
        eleven.state.pages = [{ status: 500 }, { voices: [{ voice_id: "Clone1", name: "My voice", category: "cloned" },
            { voice_id: "VoiceA", name: "Rachel", category: "premade" }], has_more: false }];
    } });

    // Barge-in: the brain is told exactly the sentences ElevenLabs played
    // whole, as for the local voices, and the sentence still requested ends
    // at once.
    await run("elevenlabs-barge-in", async w => {
        await voiced(w);
        const first = await say(w, utterance("Check the time."));
        await requested(w, first + 1, "first request");
        await until(() => spoken().length !== 0, "the acknowledgement speaks through ElevenLabs");
        await playOut(w);
        eleven.speech.set("The time is noon.", { frames: 24000 });
        eleven.speech.set("Goodbye now.", { hold: true });
        server.replies.push(text("Hello there. ", "The time is noon. ", "Goodbye now."));
        await until(() => w.s().turn.kind === "none", "the reply completes before the interruption");
        await until(() => spoken().includes("Goodbye now."), "the last sentence is requested");
        await feeding(w, ELEVEN_FRAMES);
        await advance(w, 8);
        control.utterances.push(utterance("Stop there."));
        w.runner.dispatch({ type: "talk-down" });
        await until(() => w.s().capture.kind === "open", "capture reopens after the flush");
        assert.equal(w.audio.lastPlayback.heardText, "Hello there.", "a sentence counts once it played whole");
        const held = eleven.posts().find(record => record.text === "Goodbye now.");
        await until(() => held.closed, "the barge-in ends the request in flight");
        release(w);
        server.replies.push(text("Stopped."));
        const body = await requested(w, first + 2, "the request after barge-in");
        assert.equal(user(body).at(-1), heardOnly("Hello there.") + "\n\nStop there.", "the brain is told exactly the heard prefix");
    });

    // The conversation's end ends the request in flight.
    await run("elevenlabs-end", async w => {
        await voiced(w);
        const first = await say(w, utterance("Show me something."));
        await requested(w, first + 1, "first request");
        await until(() => spoken().length !== 0, "the acknowledgement speaks through ElevenLabs");
        await playOut(w);
        eleven.speech.set("Wait for me.", { hold: true });
        server.replies.push(text("Wait for me."));
        await until(() => spoken().includes("Wait for me."), "the reply is requested");
        w.runner.dispatch({ type: "close" });
        const held = eleven.posts().find(record => record.text === "Wait for me.");
        await until(() => held.closed, "the end closes the request in flight");
    });

    // A failover while ElevenLabs still streams a sentence: the sentence
    // released under the old set keeps its transport to its last chunk, the
    // conversation stays, and the failover line and the backup's answer
    // speak after it.
    await run("elevenlabs-failover", async w => {
        await voiced(w);
        const primary = statusBrain(8080, { kind: "status", status: 429 });
        await primary.ready;
        try {
            const gate = { open: null };
            eleven.state.gate = new Promise(resolve => { gate.open = resolve; });
            const before = await say(w, utterance("Check the backup."));
            await until(() => spoken().length !== 0, "the acknowledgement is requested");
            const acknowledgement = eleven.posts()[0];
            server.replies.push(text("Backup answered."));
            await requested(w, before + 1, "the backup receives the request while the acknowledgement streams");
            gate.open();
            await until(() => acknowledgement.answered, "the held sentence completes");
            await until(() => w.s().turn.kind === "none", "the backup's answer finishes");
            await playOut(w);
            await until(() => spoken().includes("Backup answered."), "the backup's answer speaks");
            assert.equal(spoken().some(sentence => sentence.includes("is not answering")), true, "the failover line speaks");
            assert.deepEqual([w.s().fault.kind, w.s().conversation.kind], ["none", "active"], "the conversation stays");
        } finally { await primary.close(); }
    }, { accounts: { ...elevenAccounts, choose: id => id === "fixture-account"
        ? { kind: "accepted", account: { id, provider: "llama-server", label: "primary", source: { kind: "local", origin: "http://127.0.0.1:8080" }, model: "primary-model" } }
        : { kind: "accepted", account: { id, provider: "ollama", label: "backup", source: { kind: "local", origin: "http://127.0.0.1:" + PORT }, model: "backup-model" } } },
    fallbacks: [{ name: "backup", brain: "backup", model: "backup-model" }] });
}

const FLUSH_RETURNS = ["void output?.return?.(); });", "});"];
async function groupElevenLabs(root, server, mine, last) {
    let controls = 0;
    const eleven = elevenStandIn();
    await eleven.ready;
    try {
        if (last) await spokenSelection(elevenKit(root, [PLAN]).Engine, eleven);
        for (const [name, needle, replacement] of mine(SPOKEN_CONTROLS)) {
            await assert.rejects(() => spokenSelection(elevenKit(root, [PLAN, [needle, replacement]]).Engine, eleven), assert.AssertionError, name + " must turn red");
            console.log("control=" + name + " detected");
            controls++;
        }
        if (last) await elevenCases(elevenKit(root), server, eleven);
        // Closing flushes playback too: the end closes the request in
        // flight on its own, which the end control below takes away.
        if (last) await elevenCases(elevenKit(root, [FLUSH_RETURNS]), server, eleven, "elevenlabs-end");
        for (const [name, scenario, engine, backend] of mine([
            ["elevenlabs-voices-unread", "elevenlabs-voices", [["            if (plan.list !== null && plan.list !== undefined) readVoices(plan.list);\n", ""]], []],
            ["elevenlabs-preview-voice", "elevenlabs-voices", [[".speak(sentenceInput, speaker ?? c.plan.speech.speaker)", '.speak(sentenceInput, "VoiceB")']], []],
            ["elevenlabs-list-unaudited", "elevenlabs-voices", [['const result = audit.before(releaseEvent({ recipients }, identityOf, item.labels, "send", "pending"), start);',
                'const result = { kind: "started", value: start() };']], []],
            ["elevenlabs-failed-list-drops-voice", "elevenlabs-voices-failed", [["known: voices.length !== 0 ? new Set(voices.map(voice => voice.value)) : read.known",
                "known: voices.length !== 0 ? new Set(voices.map(voice => voice.value)) : null"]], []],
            ["elevenlabs-talk-rereads-not", "elevenlabs-voices-retried", [['voicesHeld: () => plan.speech?.kind === "unconfigured" && plan.speech.cause === "speech=elevenlabs-voice",',
                "voicesHeld: () => false,"]], []],
            ["elevenlabs-daemon-talk-rereads-not", "elevenlabs-voices-retried", [], [["jarvisd.js", "(engine.homeHeld() || engine.voicesHeld() || engine.modelsHeld())", "engine.homeHeld()"]]],
            ["elevenlabs-heard-uncredited", "elevenlabs-barge-in", [], [["ElevenLabs.js",
                "yield { pcm: held, sentence: { text: item.content, frames: held.length / 2 } };", "yield { pcm: held };"]]],
            ["elevenlabs-flush-keeps-request", "elevenlabs-barge-in", [FLUSH_RETURNS], []],
            ["elevenlabs-end-keeps-request", "elevenlabs-end", [FLUSH_RETURNS, ["        c.spoken?.close();\n        for (const door of c.retired) door.close();\n        c.retired.clear();\n        c.net.close();\n", ""]], []],
            ["elevenlabs-failover-closes-voice", "elevenlabs-failover", [["        retire(c, c.net);\n", "        c.net.close();\n"]], []]])) {
            await assert.rejects(() => elevenCases(elevenKit(root, engine, backend), server, eleven, scenario), error => {
                assert.ok(error instanceof assert.AssertionError, name + " must turn " + scenario + " red: " + error);
                console.log("control=" + name + " detected by=" + JSON.stringify(error.message.split("\n")[0]));
                return true;
            });
            controls++;
        }
    } finally { await eleven.close(); }
    return controls;
}

// A real routed receipt, card and played PCM. Replace the stand-in's
// recorder pipe so one read can contain the end of yes and the next word.
async function questionCase(kit, server, scenario) {
    Fixture.reset({ dictation: true });
    server.replies.length = 0;
    const handsFree = scenario === "hands-free" || scenario === "pending-start";
    const observations = [];
    const w = rig(kit, server, { holdToTalk: !handsFree, tasks: scenario === "notice",
        dictationState: (args, ms, done) => observations.push({ args, done }) });
    function observe(phase, answer = "ok") {
        const reading = observations.shift();
        assert.deepEqual(reading?.args, [phase]);
        reading.done({ kind: "answer", answer, data: null });
    }
    const replies = [];
    let issue;
    let current = true;
    const textOfQuestion = "Pay €27.40 to Example? Say yes.";
    const digest = require("node:crypto").createHash("sha256").update(textOfQuestion).digest("hex");
    const question = { id: "step-1", text: textOfQuestion, digest, expires_at: "1970-01-01T00:05:00Z" };
    try {
        const route = Object.freeze({ home: "/fixture/home", main: "main:/fixture/home", mode: "off" });
        w.router.register("satellite", { commands: [], timeoutMs: 30000, cancellable: false,
            forwardRoute: () => route, readForwardRoute: async () => route,
            start(call, done, authorize, origin, confirmed) {
                issue = { ...confirmed.issue, ref: confirmed.request.ref };
                done({ outcome: "completed", content: "Sent." });
            } });
        server.replies.push(calls({ id: "forward", name: "fleet_forward", arguments: { text: "Ask about a bill." } }), text("Sent."));
        w.dictation.text = "Ask about a bill.";
        if (handsFree) {
            control.utterances.push(utterance(w.dictation.text, [], null, { afterFrames: 3 }),
                utterance("idle", [], null, { afterFrames: 100000 }));
            w.runner.dispatch({ type: "talk-down" });
            await replyPlays(w, "the spoken request reaches the executor");
            if (scenario === "pending-start") w.dictation.hold = true;
        } else {
            await say(w, utterance(w.dictation.text));
            await until(() => issue && w.s().turn.kind === "none", "the spoken request reaches the executor");
        }
        await playOut(w);
        if (handsFree) {
            await until(() => w.s().capture.kind === "open" && w.s().turn.kind === "collecting"
                && w.dictation.calls.length === 3, "an idle conversation recorder is open");
            assert.equal(w.s().capture.mode, "conversation");
        }
        const offer = () => issue.offer(question, (answer, method, live) => {
            if (live()) replies.push([answer, method]);
        }, () => current, issue.ref);
        const retire = offer();
        assert.equal(typeof retire, "function");
        assert.equal(offer(), false, "one slot");
        const hold = w.s().approval;
        assert.equal(hold.text, textOfQuestion);
        assert.equal(hold.grantable, false);
        if (handsFree) {
            if (scenario === "pending-start") {
                await until(() => w.s().capture.kind === "closed", "the old Audio recorder closes");
                assert.deepEqual(observations, [], "do not request idle before queuing the old cancellation");
                w.dictation.release();
            }
            await until(() => w.s().capture.kind === "closed" && w.dictation.calls.length === 4,
                "retire the idle recording before presentation");
            assert.equal(w.dictation.calls.at(-1), "dictation.cancel");
        }
        const from = control.spoken.length;
        w.runner.dispatch({ type: "shown", gen: hold.gen, op: hold.op, id: hold.id });
        if (scenario === "stale") {
            current = false;
            retire();
            assert.equal(w.s().approval.kind, "none", "the retired offer frees the slot before another event");
            observe("idle");
            assert.deepEqual(control.spoken.slice(from), []);
            return;
        }
        w.advanceRunner(scenario === "late" ? 245000 : 1000);
        assert.equal(w.s().playback.kind, "idle", "the cancel reply alone does not start speech");
        assert.deepEqual(control.spoken.slice(from), []);
        observe("idle", scenario === "unread" ? "refused: dictation=state" : "ok");
        if (scenario === "late" || scenario === "unread") {
            assert.equal(w.s().approval.kind, "none");
            assert.deepEqual(control.spoken.slice(from), []);
            assert.deepEqual(replies, []);
            return;
        }
        await playOut(w);
        assert.deepEqual(control.spoken.slice(from), [textOfQuestion]);
        assert.ok(w.rows().some(row => row.kind === "release" && row.forwardRef === issue.ref));
        assert.equal(w.s().approval.played, true);
        const played = Buffer.concat(w.writes.filter(write => write.source === hold.op).map(write => write.pcm));
        assert.ok(played.length > 0);
        w.advanceRunner(1100);
        if (scenario === "notice") {
            current = false;
            retire();
            assert.equal(w.s().approval.kind, "none", "the final notice has the slot");
            const Policy = require(path.join(kit.folder, "backend/Policy.js"));
            const answer = Policy.requestAnswer("The payment is ready.", issue, () => true);
            w.tasks.voice.answer(answer, { gen: w.s().gen, current: () => true, spoken() {}, open() {} });
            await w.observed(() => control.spoken.length > from + 1, "the final notice speaks without new input");
            await playOut(w);
            assert.deepEqual(replies, []);
            return;
        } else if (scenario === "press") {
            w.runner.dispatch({ type: "confirm", gen: hold.gen, id: hold.id, digest, source: "button" });
            assert.deepEqual(replies, [["yes", "physical"]]);
        } else {
            const spawn = w.audio.spawn.bind(w.audio);
            const mic = new (require("node:stream").PassThrough)();
            w.audio.spawn = async (...args) => {
                const owner = await spawn(...args);
                if (args[0] === "capture") owner.child.stdout = mic;
                return owner;
            };
            const reply = scenario === "no" ? "No." : "Yes.";
            w.dictation.text = scenario === "wait" ? "Yes ... wait." : reply;
            if (scenario === "idle") w.dictation.stop = "refused: dictation=idle";
            if (scenario === "early") w.dictation.hold = true;
            control.utterances.push(utterance(reply, [scenario === "clipped" ? "Yes ... wait." : reply]));
            const before = w.dictation.calls.length;
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.audio.capture?.kind === "open", "the held recorder starts");
            const feed = w.audio.feed;
            const frames = control.frames;
            if (scenario === "overlap") mic.write(played.subarray(-4800));
            mic.write(Buffer.alloc(24000));
            if (scenario === "overlap") {
                assert.equal(w.dictation.calls.length, before);
            } else {
                mic.write(Buffer.alloc(24000));
                await until(() => w.dictation.calls.length > before, "quiet starts dictation");
                if (scenario !== "early") {
                    await until(() => observations.length > 0, "the command reply requests observed recording");
                    assert.equal(feed.question.phase, "starting");
                    if (scenario === "refused") {
                        observe("recording", "refused: dictation=state");
                        assert.equal(w.s().approval.kind, "none");
                        assert.deepEqual(replies, []);
                        return;
                    }
                    if (scenario !== "queued") observe("recording");
                }
                const voice = Buffer.alloc(9600);
                for (let i = 0; i < voice.length; i += 2)
                    voice.writeInt16LE(Math.round(10000 * Math.sin(i / 29)), i);
                if (scenario === "echo") mic.write(played.subarray(-4800));
                else if (scenario === "replay") mic.write(played);
                else if (scenario === "gap") mic.write(Buffer.concat([voice, Buffer.alloc(9600), voice]));
                else mic.write(voice);
                if (scenario === "early") w.dictation.release();
                if (scenario === "queued") observe("recording");
                if (handsFree || ["yes", "no", "wait", "clipped", "idle"].includes(scenario))
                    await until(() => control.frames > frames, "the sidecar receives the onset");
            }
            assert.deepEqual(replies, [], "speech alone never submits before Talk release");
            release(w);
            await until(() => w.s().approval.kind === "none", "the recording discharges its hold");
            w.audio.spawn = spawn;
            assert.deepEqual(replies, handsFree ? [["yes", "voice"]]
                : ["yes", "no"].includes(scenario) ? [[scenario, "voice"]] : [], scenario);
        }
        assert.equal(w.s().approval.kind, "none");
        assert.equal(w.audio.questionReference, null);
        if (handsFree) return;
        const before = server.requests.length;
        w.dictation.stop = "ok";
        w.dictation.text = "Ask again.";
        await say(w, utterance("Ask again."));
        const body = await requested(w, before + 1, "the next brain request");
        assert.equal(JSON.stringify(body).includes(textOfQuestion), false, "question stays out of history");
    } finally {
        await w.close();
        await dropConnections(server);
    }
}

async function groupQuestions(root, server) {
    const kit = Fixture.copy(root);
    for (const scenario of ["hands-free", "pending-start", "yes", "no", "press", "wait", "clipped", "gap", "early",
        "queued", "refused", "unread", "echo", "replay", "overlap", "idle", "late", "stale", "notice"])
        await questionCase(kit, server, scenario);
    const controls = [
        ["clipped", "TaskVoice.phrase(captioned) === TaskVoice.phrase(stopped)", "true"],
        ["queued", 'if (held) observedDictation(answer, "recording", () => {',
            'if (held) sink.question.phase = "ready"; if (held) observedDictation(answer, "recording", () => {'],
        ["hands-free", 'observedDictation(held.identity, "idle", () => dispatch({ type: "question-ready", ...held.identity }));',
            'dispatch({ type: "question-ready", ...held.identity });'],
        ["pending-start", "pendingStarts !== 0", "false"],
        ["notice", "if (question?.identity === identity) withdraw(identity);", "void identity;"]
    ];
    for (const [scenario, needle, replacement] of controls) {
        const mutant = Fixture.copy(root, [[needle, replacement]]);
        await assert.rejects(() => questionCase(mutant, server, scenario), assert.AssertionError);
        console.log("control=question-" + scenario + " detected");
    }
    return controls.length;
}

// NAME's planted faults over COUNT groups, each in a world of its own: most of
// their time waits out OBSERVE_MS for an observation the fault withholds, so
// side by side they add no processor load. RUN takes each table through mine,
// which deals every row to one part, and does its other work in the last part.
const parts = (name, run, count) => Object.fromEntries(Array.from({ length: count }, (_, part) => [name + "-" + (part + 1),
    (root, server) => run(root, server, rows => rows.filter((_, row) => row % count === part), part === count - 1)]));

// Read the next request at the provider, including items the driver joins
// into one user message. The call notice follows Session's published state.
async function groupContinuation(root, server) {
    const kit = Fixture.copy(root);
    const hour = 60 * 60 * 1000;
    const turn = async (w, words, reply = "Okay.") => {
        const before = server.requests.length;
        server.replies.push(text(reply));
        w.runner.dispatch({ type: "say", text: words });
        const body = await requested(w, before + 1, words, () => w.s().turn.kind === "none");
        await until(() => w.s().turn.kind === "none", "answer completes");
        await playOut(w);
        assert.deepEqual(w.failed, []);
        return user(body).at(-1);
    };
    const close = w => w.runner.dispatch({ type: "close" });
    const check = async (test, options = {}, copied = kit) => {
        Fixture.reset();
        const w = rig(copied, server, options);
        try { await test(w); }
        finally { await w.close(); await dropConnections(server); }
    };
    const locked = async w => {
        await turn(w, "Which day is free?", "Monday.");
        close(w);
        const snapshot = { type: "snapshot", engine: w.s().engine.kind, settings: w.s().settings, configured: true };
        w.runner.dispatch({ ...snapshot, locked: true });
        w.advanceRunner(hour);
        const count = server.requests.length;
        w.runner.dispatch({ type: "say", text: "While locked." });
        assert.deepEqual([server.requests.length, w.notices, w.s().conversation.kind], [count, [], "ended"]);
        w.runner.dispatch({ ...snapshot, locked: false });
        const request = await turn(w, "And what about Tuesday?");
        assert.match(request, /Which day is free\?.*Monday\..*And what about Tuesday\?/s);
        assert.deepEqual(w.notices, [[w.s().gen, "active", "continued"]]);
        await turn(w, "And Friday?");
        assert.equal(w.notices.length, 1);
    };
    await check(locked);
    // Audio can flush a completed answer without calling the natural
    // completion port. The next conversation still needs the question.
    for (const ending of ["stop", "interrupt", "close", "tool"]) await check(async w => {
        const first = server.requests.length;
        const question = "What is on my calendar Monday?";
        let late;
        const start = w.audio.playbackPort.start;
        w.audio.playbackPort.start = (e, done, failed) => {
            if (e.kind === "playback-start" && w.s().playback.kind === "playing") late = done;
            return start(e, done, failed);
        };
        if (ending === "tool") server.replies.push(calls({ id: "old_read", name: "clipboard_read", arguments: {} }));
        server.replies.push(text("Hello there. ", "The clipboard says blue."));
        w.runner.dispatch({ type: "say", text: question });
        await requested(w, first + (ending === "tool" ? 2 : 1), "the answer starts");
        await until(() => w.s().turn.kind === "none", "the model finishes before the cut");
        await replyPlays(w, "the answer owns playback");
        await feeding(w, 2 * Fixture.WORD_FRAMES);
        await advance(w, 6);
        assert.equal(w.s().playback.kind, "playing");
        w.runner.dispatch({ type: ending === "tool" ? "close" : ending });
        await until(() => w.s().playback.kind === "idle", "Audio acknowledges the flush");
        assert.equal(w.audio.lastPlayback.heardText, "Hello");
        if (ending === "stop") assert.equal(w.s().conversation.kind, "active");
        if (ending !== "close" && ending !== "tool") close(w);
        const request = await turn(w, "And what about Tuesday?");
        assert.match(request, /What is on my calendar Monday\?.*answer.*And what about Tuesday\?/s, ending);
        assert.doesNotMatch(request, /Hello|clipboard|blue|old_read|interrupted/i, ending);
        assert.deepEqual(w.notices, [[w.s().gen, "active", "continued"]]);
        // A retired player's completion cannot promote the omitted answer.
        late();
        close(w);
        const later = await turn(w, "And Wednesday?");
        assert.doesNotMatch(later, /Hello|clipboard|blue|old_read|interrupted/i, ending);
        assert.equal(later.match(/calendar Monday/g).length, 1);
    });
    await check(async w => {
        for (let i = 1; i <= 9; i++) {
            await turn(w, "Question " + i, "Reply " + i);
            if (i === 5) close(w);
            w.advanceRunner(hour / 6);
        }
        close(w);
        const request = await turn(w, "Which one?");
        assert.deepEqual(request.match(/(?:Question|Reply) \d+/g),
            Array.from({ length: 8 }, (_, index) => ["Question " + (index + 2), "Reply " + (index + 2)]).flat());
        close(w);
        w.advanceRunner(10 * hour + 40 * 60 * 1000);
        const later = await turn(w, "Which next?");
        assert.doesNotMatch(later, /Question 2|Reply 2/);
        assert.match(later, /Question 3.*Reply 3.*Which one\?/s);
        close(w);
        w.advanceRunner(12 * hour);
        assert.equal(await turn(w, "Start here."), "Start here.");
        assert.equal(w.notices.length, 3);
    });
    await check(async w => {
        await turn(w, "Remember purple.");
        close(w);
        const before = server.requests.length;
        const epoch = w.s().history.epoch;
        await say(w, utterance("New conversation."));
        await until(() => quietTurn(w), "spoken reset completes");
        assert.equal(server.requests.length, before);
        assert.equal(w.s().history.epoch, epoch + 1);
        assert.equal(await turn(w, "Which color?"), "Which color?");
        assert.deepEqual(w.notices, []);
    });
    for (const [tool, args, content] of [
        ["memory_search", { query: "Calendar" }, "Monday at nine"],
        ["vision_screen", {}, "screen text"],
        ["browser", { command: "read", args: {} }, "web page words"],
        ["files_read", { path: path.join(process.env.HOME, "calendar") }, "fixture deleted"]
    ]) await check(async w => {
        if (tool === "memory_search" || tool === "browser")
            w.router.register(tool === "memory_search" ? "memory" : "browser", { commands: tool === "browser" ? ["agent-browser"] : [], timeoutMs: 1000, cancellable: false,
                start(call, done) { done({ outcome: "completed", content }); } });
        const before = server.requests.length;
        server.replies.push(calls({ id: "old_call", name: tool, arguments: args }), text("Result " + content + "."));
        w.runner.dispatch({ type: "say", text: "What is on my calendar Monday?" });
        const result = await requested(w, before + 2, tool, () => w.s().turn.kind === "none");
        assert.ok(JSON.stringify(result).includes(content), tool);
        await until(() => w.s().turn.kind === "none", "tool reply completes");
        await playOut(w);
        await turn(w, "What did you say?", "Again " + content + ".");
        close(w);
        const request = await turn(w, "And what about Tuesday?");
        assert.match(request, /What is on my calendar Monday\?.*answer.*What did you say\?.*answer.*And what about Tuesday\?/s);
        assert.equal(request.includes(content), false);
        assert.doesNotMatch(request, /old_call|Again |Result |89504e47|iVBOR/);
    }, { filesExecutor: true, actionApproval: true });
    await check(async w => {
        await turn(w, "What was the code?", "sk-abcdefghijklmnop.");
        close(w);
        control.recipients = [{ kind: "network", provider: "scripted-voice", account: "remote", origin: "http://192.0.2.1:9" }];
        w.configure({ ...w.s().settings, model: "other-model", voice: "other" });
        const request = await turn(w, "How about tomorrow?");
        assert.match(request, /What was the code\?.*answer.*How about tomorrow\?/s);
        assert.doesNotMatch(request, /abcdefghijklmnop/);
        assert.equal(server.requests.at(-1).body.model, "other-model");
        assert.equal(control.opened.at(-1).recipients.offline, false);
        assert.deepEqual(w.notices, [[w.s().gen, "active", "continued"]]);
        close(w);
        w.configure({ ...w.s().settings, home: "/another" });
        assert.equal(await turn(w, "New home."), "New home.");
    });
    // A real OpenAI driver with a stand-in fetch reads the request after
    // both model and voice change. Its tool body must stay on the old route.
    const { ownReference } = require(path.join(kit.folder, "backend/Secrets.js"));
    const reference = ownReference("openai", "fixture", "https://api.openai.com");
    const accounts = {
        secrets: { revision: () => "fixture", lookup: () => Buffer.from("synthetic") },
        choose(id) {
            return { kind: "accepted", account: id === "cloud"
                ? { id, provider: "openai", model: "cloud-model", source: { kind: "keyring", reference } }
                : { id, provider: "ollama", model: "local-model", source: { kind: "local", origin: "http://127.0.0.1:" + PORT } } };
        }
    };
    await check(async w => {
        const before = server.requests.length;
        server.replies.push(calls({ id: "private_clip", name: "clipboard_read", arguments: {} }), text("The clipboard says blue."));
        w.runner.dispatch({ type: "say", text: "What is on my clipboard?" });
        const result = await requested(w, before + 2, "local clipboard response");
        assert.equal(result.messages.find(m => m.role === "tool").content, "clipboard words");
        await until(() => w.s().turn.kind === "none", "local answer completes");
        await playOut(w);
        close(w);
        const original = global.fetch;
        const sent = [];
        const Policy = require(path.join(kit.folder, "backend/Policy.js"));
        const judge = Policy.release;
        const releases = [];
        Policy.release = (item, recipients, grants) => {
            if (typeof item.content === "string" && item.content.includes("Has it changed?"))
                releases.push({ item, recipients });
            return judge(item, recipients, grants);
        };
        global.fetch = async (url, request) => {
            assert.equal(url, "https://api.openai.com/v1/chat/completions");
            sent.push(JSON.parse(request.body));
            return new Response(text("Please check again.").map(frame => Frames.encode(frame, "openai")).join(""),
                { headers: { "content-type": "text/event-stream" } });
        };
        try {
            control.recipients = [{ kind: "network", provider: "scripted-voice", account: "new-voice", origin: "http://192.0.2.1:9" }];
            w.configure({ ...w.s().settings, brain: "cloud", model: "cloud-model", voice: "other" });
            w.runner.dispatch({ type: "say", text: "Has it changed?" });
            await until(() => w.s().turn.kind === "none", "cloud answer completes");
            assert.deepEqual(w.failed, []);
            assert.equal(sent.length, 1);
            assert.equal(sent[0].model, "cloud-model");
            assert.match(user(sent[0]).at(-1), /What is on my clipboard\?.*answer.*Has it changed\?/s);
            assert.doesNotMatch(JSON.stringify(sent[0]), /private_clip|clipboard words|clipboard says blue/);
            const release = releases.find(entry => entry.item.content === JSON.stringify(sent[0]));
            assert.deepEqual(release.item.labels, ["speech", "desktop"]);
            assert.equal(release.recipients.brain.provider, "openai");
            assert.equal(release.recipients.speech[0].provider, "scripted-voice");
            assert.ok(releases.some(entry => entry.item.content.includes("What is on my clipboard?")
                && entry.recipients === release.recipients));
        } finally { global.fetch = original; Policy.release = judge; }
    }, { accounts });
    const state = fs.mkdtempSync(path.join(root, "restart-"));
    await check(async w => { await turn(w, "Before restart."); close(w); }, { state });
    await check(async w => {
        assert.equal(await turn(w, "After restart."), "After restart.");
        assert.deepEqual(w.notices, []);
    }, { state });
    const missing = Fixture.copy(root, [["const items = previousWords(c);", "const items = [];"]]);
    await assert.rejects(() => check(locked, {}, missing), assert.AssertionError);
    console.log("control=earlier-words-omitted detected");
    return 1;
}

const GROUPS = Object.freeze({ selection: groupSelection, cases: groupCases, continuation: groupContinuation, ...parts("daemon-speech", groupDaemonSpeech, 2),
    "daemon-loading": groupDaemonLoading, ...parts("plants", groupPlants, 5), tasks: groupTasks,
    ...parts("elevenlabs", groupElevenLabs, 2), "toggle-speech": groupToggleSpeech, corrections: groupCorrections, questions: groupQuestions });

async function runGroup(name) {
    await runGroupWithServer(name, GROUPS[name]);
}

function runChild(name) {
    const started = performance.now();
    const child = cp.spawn(process.execPath, [__filename, "--group", name], {
        env: { PATH: process.env.PATH, HOME: process.env.HOME }, stdio: ["ignore", "pipe", "pipe"]
    });
    let stdout = "", stderr = "";
    child.stdout.on("data", data => { stdout += data; });
    child.stderr.on("data", data => { stderr += data; });
    return new Promise(resolve => child.on("close", (code, signal) => resolve({ name, code, signal, stdout, stderr,
        secs: ((performance.now() - started) / 1000).toFixed(2) })));
}

async function roster() {
    const results = await Promise.all(Object.keys(GROUPS).map(runChild));
    let controls = 0;
    const failed = [];
    const notMeasured = [];
    for (const result of results) {
        process.stdout.write("test-jarvis-engine: group=" + result.name + " secs=" + result.secs + " exit=" + result.code + "\n");
        if (result.stdout) process.stdout.write(result.stdout);
        if (result.stderr) process.stderr.write(result.stderr);
        const ok = result.stdout.match(new RegExp("test-jarvis-engine: ok group=" + result.name + " requests=\\d+ controls=(\\d+)"));
        if (result.code === 77 && result.signal === null && ok === null) notMeasured.push(result.name);
        else if (result.code !== 0 || result.signal !== null || ok === null) failed.push(result.name);
        else controls += Number(ok[1]);
    }
    if (failed.length !== 0) {
        console.error("test-jarvis-engine: failed groups=" + [...failed, ...notMeasured].join(","));
        process.exitCode = 1;
        return;
    }
    if (notMeasured.length !== 0) {
        console.log("test-jarvis-engine: not-measured groups=" + notMeasured.join(","));
        process.exitCode = 77;
        return;
    }
    console.log("test-jarvis-engine: ok groups=" + results.length + " controls=" + controls);
}

const args = process.argv[2] === "--inside" ? process.argv.slice(3) : process.argv.slice(2);
if (args[0] === "--group") {
    const name = args[1] ?? "";
    if (args.length !== 2 || !Object.hasOwn(GROUPS, name)) {
        console.error("test-jarvis-engine: unknown group=" + name);
        process.exitCode = 1;
    } else world(() => runGroup(name)).catch(error => { console.error(error); process.exitCode = 1; });
} else if (args.length === 0) {
    roster().catch(error => { console.error(error); process.exitCode = 1; });
} else {
    console.error("test-jarvis-engine: unknown arguments " + args.join(" "));
    process.exitCode = 1;
}
