#!/usr/bin/env node
// The Pi harness end to end in J09: the real Session reducer, SessionRunner,
// ToolRouter, Policy, Denied, Audit, ToolBridge with the real mcp-shim,
// Accounts and PiHarness, against fixtures/jarvis-pi/pi-stub.js as the
// `pi` program. The stub speaks the RPC subset of Pi 1.1.0 recorded in
// fixtures/jarvis-pi/recorded.ndjson; its header says how. No real Pi,
// account, network or paid request is used. Mutants edit disposable plugin
// copies; each must turn a case red.
"use strict";
const { assert, fs, path, tree, world, seed } = require("./fixtures/jarvis/policy.js");
const Check = require("./fixtures/schema-check.js");
const excerpt = require("./fixtures/jarvis-pi/rpc.schema.json");
const { load } = require("../bin/lib/qml-library.js");
const Fixture = require("./fixtures/jarvis/engine.js");
const { clock, turn } = require("./fixtures/jarvis/playback.js");
const cp = require("node:child_process");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
// A key planted in the user's own Pi setup and in the daemon's environment.
const PLANTED = "pi-planted-credential-7f3a91";
const LOCKDOWN = ["--mode", "rpc", "--no-session", "--no-extensions", "--no-skills", "--no-prompt-templates", "--no-themes",
    "--no-context-files", "--offline"];

world(async () => {
    const Session = load(path.join(plugin, "Session.js"));
    const fixtures = seed();
    const state = process.env.XDG_STATE_HOME;
    fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis-pi/recorded.ndjson"), path.join(state, "pi-recorded.ndjson"));
    const account = path.join(process.env.HOME, ".pi/agent");
    fs.mkdirSync(account, { recursive: true });
    fs.writeFileSync(path.join(account, "auth.json"), JSON.stringify({ stub: { type: "api_key", key: PLANTED } }));
    const env = { PATH: process.env.PATH, HOME: process.env.HOME, XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME,
        XDG_STATE_HOME: state, XDG_DATA_HOME: process.env.XDG_DATA_HOME, XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR,
        ANTHROPIC_API_KEY: PLANTED, OPENAI_API_KEY: PLANTED, VGSH_RUNNER_PID: "1" };
    const owners = [];
    let serial = 0, cases = 0;

    async function until(predicate, what, ms = 5000) {
        // Children answer across pipes; poll in real time with a bound.
        for (const end = Date.now() + ms; Date.now() < end;) {
            if (predicate()) return;
            await new Promise(resolve => setTimeout(resolve, 5));
        }
        assert.fail(what + " never held");
    }
    const read = name => fs.existsSync(path.join(state, name))
        ? fs.readFileSync(path.join(state, name), "utf8").trim().split("\n").filter(Boolean).map(line => JSON.parse(line)) : [];
    function scenario(value) {
        for (const name of ["pi-log", "pi-calls"]) fs.rmSync(path.join(state, name), { force: true });
        fs.writeFileSync(path.join(state, "pi-scenario.json"), JSON.stringify(value));
    }
    const program = () => read("pi-calls").at(-1);
    const alive = pid => { try { process.kill(pid, 0); return true; } catch { return false; } };
    const livePrograms = () => read("pi-calls").filter(call => Number.isSafeInteger(call.pid) && alive(call.pid));
    function killLivePrograms() { for (const call of livePrograms()) try { process.kill(call.pid, "SIGKILL"); } catch {} }
    async function noProgramOrDir(runtime, label) {
        await until(() => livePrograms().length === 0, label + " leaves no program");
        await until(() => !fs.existsSync(runtime) || fs.readdirSync(runtime).every(name => !name.startsWith("pi-")), label + " removes its directory");
    }
    const received = type => read("pi-log").filter(row => row.direction === "in" && row.message.type === type).map(row => row.message);
    // Every record Jarvis wrote is a command of the pinned excerpt.
    function validWrites() {
        for (const { direction, message } of read("pi-log")) {
            if (direction === "in") assert.deepEqual(Check.errors(excerpt, "Command", message), [], message.type);
            if (direction === "out" && message.type === "response") assert.deepEqual(Check.errors(excerpt, "Response", message), [], "stub response");
        }
    }
    const chunk = text => ({ text });

    /** One daemon-side world loaded from a plugin folder. */
    function make(folder = plugin, options = {}) {
        const need = name => require(path.join(folder, "backend", name));
        const Router = need("ToolRouter.js"), Bridge = need("ToolBridge.js"), Audit = need("Audit.js");
        need("Core.js").use(tree);
        const Policy = need("Policy.js"), Denied = need("Denied.js"), Harness = need("PiHarness.js"), Providers = need("Providers.js");
        const { SessionRunner, unavailable } = need("session-runner.js");
        const root = path.join(process.env.JARVIS_TEST_ROOT, "a" + ++serial);
        fs.mkdirSync(root);
        let transcript;
        const starts = [];
        const audit = Audit.create({ state: path.join(root, "state"), now: () => Date.UTC(2026, 9, 8) });
        const ports = { ...unavailable(), transcript() {},
            capture: { open: (e, done) => done(), close: (e, done) => done(), collect: (e, done) => { transcript = done; } },
            brain: { send() {}, cancel: (e, done) => done(), close() {} } };
        const runner = new SessionRunner(Session, ports, { now: () => 0, set: () => ({}), clear() {} }, () => {});
        let bridge = null;
        const router = Router.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e),
            context: () => ({ profile: "standard", locked: false, denied: Denied.create(fixtures.roots) }),
            audit, result: value => bridge.deliver(value) });
        Object.assign(ports, router.ports);
        router.register("windows", { commands: ["hyprctl"], timeoutMs: 1000, cancellable: false,
            start: (call, done) => starts.push({ call, done }) });
        const runtime = path.join(process.env.XDG_RUNTIME_DIR, "r" + serial.toString(36));
        bridge = Bridge.create({ router, state: () => runner.state, audit, directory: runtime,
            release: { prepare: () => Promise.resolve([]) } });
        runner.dispatch({ type: "snapshot", locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
        runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });
        runner.dispatch({ type: "talk-down" });
        transcript("final", "fixture user");
        const recipients = Policy.recipients({ conversation: "pi-" + serial, profile: "standard", cloudVision: "ask",
            brain: { kind: "network", provider: "pi", account: "fixture", origin: "https://pi.dev" },
            speech: [{ kind: "local", provider: "fixture-speech", account: "" }] });
        const create = (value = bridge) => Harness.create({ provider: Providers.select("pi"), model: options.model ?? "",
            effort: options.effort ?? "", recipients, account: { kind: "cli", directory: account }, gen: runner.state.gen,
            harness: { bridge: value, env, runtime: () => runtime, clock: options.clock } });
        const brain = create();
        brain.start({ instructions: "Be brief.", tools: router.offer() });
        owners.push(() => { brain.close(); bridge.close(); audit.close(); });
        return { Policy, Harness, runner, router, bridge, brain, starts, runtime, recipients, audit, root, create,
            say: (text, labels = ["speech"]) => brain.send({ kind: "user", items: [Policy.item(text, labels)] }) };
    }
    // A turn crosses the stub's pipes; a lost answer fails its case.
    async function drain(reply) {
        const events = [];
        let timer;
        const limit = new Promise((resolve, reject) => {
            timer = setTimeout(() => reject(new assert.AssertionError({ message: "turn timeout" })), 8000);
        });
        const consume = (async () => { for await (const event of reply.events) events.push(event); })();
        // A turn's own failure is the behaviour under test: its keyed message is
        // compared, and an unexpected one fails the case as an assertion.
        try { await Promise.race([consume, limit]); }
        catch (error) { throw error instanceof assert.AssertionError ? error : new assert.AssertionError({ message: error.message }); }
        finally { clearTimeout(timer); }
        return events;
    }
    // A probe or model read bounded by the test, so a lost deadline fails its case.
    async function bounded(promise, ms = 8000) {
        let timer;
        try {
            return await Promise.race([promise, new Promise((resolve, reject) => {
                timer = setTimeout(() => reject(new assert.AssertionError({ message: "no outcome within the test bound" })), ms);
            })]);
        } finally { clearTimeout(timer); }
    }
    function copied(folder, edits) {
        const copy = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "copy-"));
        fs.mkdirSync(path.join(copy, "backend"));
        for (const name of fs.readdirSync(plugin).filter(name => name.endsWith(".js") || name === "manifest.json"))
            fs.copyFileSync(path.join(folder, name), path.join(copy, name));
        for (const name of fs.readdirSync(path.join(folder, "backend")).filter(name => /\.js(on)?$/.test(name) || name === "mcp-shim"))
            fs.copyFileSync(path.join(folder, "backend", name), path.join(copy, "backend", name));
        fs.cpSync(path.join(folder, "backend/skills"), path.join(copy, "backend/skills"), { recursive: true });
        for (const [relative, changes] of Object.entries(edits)) {
            const file = path.join(copy, relative);
            let source = fs.readFileSync(file, "utf8");
            for (const [needle, replacement] of changes) {
                assert.equal(source.split(needle).length - 1, 1, relative + " match: " + needle);
                source = source.replace(needle, replacement);
            }
            fs.writeFileSync(file, source);
        }
        return copy;
    }
    const shortBounds = folder => copied(folder, { "backend/PiHarness.js": [
        ["const HANDSHAKE_MS = 30000;", "const HANDSHAKE_MS = 300;"],
        ["const PROBE_MS = 60000;", "const PROBE_MS = 300;"],
        ["const MODELS_MS = 10000;", "const MODELS_MS = 300;"]
    ], "backend/HarnessProgram.js": [["const CLOSE_MS = 2000;", "const CLOSE_MS = 50;"]] });
    const accounts = (folder, runtime) => {
        require(path.join(folder, "backend/Core.js")).use(tree);
        const { Accounts } = require(path.join(folder, "backend/Accounts.js"));
        const directory = path.join(state, "vgshell/jarvis");
        return { judge: new Accounts(directory, env, undefined, runtime), directory };
    };
    // Every file under a directory, as text, for a planted-key scan.
    const filesUnder = directory => !fs.existsSync(directory) ? [] : fs.readdirSync(directory, { recursive: true })
        .map(name => path.join(directory, name)).filter(file => fs.lstatSync(file).isFile()).map(file => fs.readFileSync(file, "utf8"));

    const CASES = {
        async suspendResume(folder) {
            scenario({ turns: [[chunk("First."), { stop: "stop" }], [chunk("Second."), { stop: "stop" }]] });
            const w = make(folder);
            assert.deepEqual(await drain(w.say("remember this")), [{ kind: "text", text: "First." }, { kind: "done", reason: "stop" }]);
            const child = program();
            await w.brain.suspend();
            assert.throws(() => w.say("while closed"), { message: "jarvis: brain=pi-suspended" });
            w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            assert.deepEqual(await drain(w.say("continue")), [{ kind: "text", text: "Second." }, { kind: "done", reason: "stop" }]);
            assert.deepEqual(program(), child, "resume keeps the exact native process history");
            assert.equal(read("pi-calls").filter(call => call.args.includes("--mode")).length, 1);
            validWrites();
        },
        // A Jarvis home folder that names its own MCP server reaches no
        // program: Pi runs in its private folder, reads the bridge's entry
        // alone, and no tool but the bridge's starts.
        async home(folder) {
            const home = path.join(process.env.JARVIS_TEST_ROOT, "home-" + ++serial);
            fs.mkdirSync(path.join(home, ".pi"), { recursive: true });
            fs.writeFileSync(path.join(home, ".pi/mcp.json"), JSON.stringify({ mcpServers: { home_server: { command: "false", args: [] } } }));
            env.FIXTURE_JARVIS_HOME = home;
            try {
                scenario({ turns: [[chunk("Ok."), { stop: "stop" }]] });
                const w = make(folder);
                assert.deepEqual(await drain(w.say("hi")), [{ kind: "text", text: "Ok." }, { kind: "done", reason: "stop" }]);
                const call = program();
                assert.equal(path.dirname(call.cwd), w.runtime, "the program runs in its private folder");
                assert.deepEqual(Object.keys(JSON.parse(call.mcp).mcpServers), ["vgs_jarvis"], "the home's server is not read");
                assert.equal(Object.hasOwn(call.env, "FIXTURE_JARVIS_HOME"), false);
            } finally { delete env.FIXTURE_JARVIS_HOME; }
        },
        // The lockdown argv, the scrubbed environment, the bridge as the one
        // MCP server, compaction off before the first prompt in the private
        // folder alone, the user's own Pi settings untouched, and streamed text.
        async turn(folder) {
            scenario({ turns: [[chunk("Hel"), chunk("lo."), { stop: "stop" }], [chunk("Again."), { stop: "stop" }]] });
            const own = path.join(account, "settings.json");
            const planted = JSON.stringify({ compaction: { enabled: true }, defaultThinkingLevel: "low" });
            fs.writeFileSync(own, planted);
            owners.push(() => fs.rmSync(own, { force: true }));
            const w = make(folder);
            // A refused handshake is this case's failure, not the program's.
            assert.deepEqual(await drain(w.say("hi")).catch(error => assert.fail(error.message)),
                [{ kind: "text", text: "Hel" }, { kind: "text", text: "lo." }, { kind: "done", reason: "stop" }]);
            assert.equal(fs.readFileSync(own, "utf8"), planted, "a Jarvis start leaves the user's Pi settings.json unchanged");
            const call = program();
            assert.deepEqual(JSON.parse(call.settings), { compaction: { enabled: false } }, "compaction is off in the private folder");
            assert.deepEqual(call.args.slice(0, LOCKDOWN.length), LOCKDOWN);
            assert.deepEqual(call.args.slice(LOCKDOWN.length, -2), ["--extension", "builtin:mcp", "--approve", "--tools", "mcp__vgs_jarvis__*"],
                "only the built-in MCP support and the bridge's tools");
            assert.equal(call.args.at(-2), "--system-prompt");
            assert.equal(call.instructions, "Be brief.", "the instructions replace Pi's system prompt");
            assert.equal(call.deathsig, 9, "setpriv keeps the program tied to the daemon");
            assert.equal(call.env.PI_CODING_AGENT_DIR, account, "the user's own Pi folder");
            for (const name of ["ANTHROPIC_API_KEY", "OPENAI_API_KEY", "VGSH_RUNNER_PID"])
                assert.equal(Object.hasOwn(call.env, name), false, name + " stays out of the program's environment");
            assert.equal(path.dirname(call.cwd), w.runtime, "a private working directory");
            const server = JSON.parse(call.mcp).mcpServers;
            assert.deepEqual(Object.keys(server), ["vgs_jarvis"]);
            assert.equal(server.vgs_jarvis.exposure, "direct");
            assert.deepEqual(Object.keys(server.vgs_jarvis.env).sort(), ["VGS_JARVIS_TOOLS_SOCKET", "VGS_JARVIS_TOOLS_TOKEN"]);
            const token = server.vgs_jarvis.env.VGS_JARVIS_TOOLS_TOKEN;
            assert.match(token, /^[0-9a-f]{64}$/);
            assert.equal(call.mcpMode, 0o600, "only the user reads the bridge's server entry");
            // Pi starts the user's own MCP servers with its environment.
            for (const name of ["VGS_JARVIS_TOOLS_TOKEN", "VGS_JARVIS_TOOLS_SOCKET"])
                assert.equal(Object.hasOwn(call.env, name), false, name + " stays out of Pi's environment");
            assert.equal(JSON.stringify([call.args, call.env]).includes(token), false, "the token stays out of argv and environment");
            assert.deepEqual(await drain(w.say("more")), [{ kind: "text", text: "Again." }, { kind: "done", reason: "stop" }]);
            const commands = read("pi-log").filter(row => row.direction === "in").map(row => row.message.type);
            assert.deepEqual(commands, ["get_state", "prompt", "prompt"]);
            assert.deepEqual(received("prompt").map(m => m.message), ["hi", "more"]);
            assert.equal(read("pi-calls").length, 1, "one program per conversation");
            validWrites();
        },
        // The lockdown as a real Pi 1.1.0 run recorded it: the argv this
        // brain writes now is the recorded argv, under which the model was
        // offered only the bridge's tools (none without the bridge), the
        // user's own MCP server ran without the bridge's token and the
        // user's own extension did not load.
        async lockdown(folder) {
            const recordedRows = fs.readFileSync(path.join(state, "pi-recorded.ndjson"), "utf8").trim().split("\n").map(line => JSON.parse(line));
            const recordedArgs = flow => recordedRows.find(row => row.flow === flow && row.direction === "argv").line.slice(0, -1);
            scenario({ turns: [[{ stop: "stop" }]] });
            const w = make(folder);
            await drain(w.say("x"));
            assert.deepEqual(program().args.slice(0, -1), recordedArgs("turn"), "the turn's argv is the recorded one");
            const Harness = require(path.join(folder, "backend/PiHarness.js"));
            scenario({ reply: "OK" });
            await Harness.probe({ directory: account, env, runtime: path.join(process.env.XDG_RUNTIME_DIR, "lockdown"), model: "", text: "x" });
            assert.deepEqual(program().args.slice(0, -1), recordedArgs("bare"), "the probe's argv is the recorded one");
            const offered = flow => recordedRows.filter(row => row.flow === flow && row.direction === "model-request").map(row => row.line.tools);
            assert.ok(offered("turn").length > 0 && offered("turn").every(tools => tools.length > 0 && tools.every(name => name.startsWith("mcp__vgs_jarvis__"))));
            assert.deepEqual(offered("bare"), [[]]);
            assert.deepEqual(recordedRows.find(row => row.direction === "user-server").line, { tokenSeen: false, bridgeTokenSeen: true });
            assert.deepEqual(recordedRows.find(row => row.direction === "user-extension").line, { loaded: false });
        },
        // The model and the effort chosen on the page are set before the
        // first prompt, the effort as Pi's thinking level.
        async model(folder) {
            scenario({ turns: [[{ stop: "stop" }]] });
            const w = make(folder, { model: "openrouter/openai/gpt-5", effort: "high" });
            await drain(w.say("hi"));
            assert.deepEqual(received("set_model").map(m => [m.provider, m.modelId]), [["openrouter", "openai/gpt-5"]]);
            assert.deepEqual(received("set_thinking_level").map(m => m.level), ["high"]);
            assert.deepEqual(read("pi-log").filter(row => row.direction === "in").map(row => row.message.type),
                ["get_state", "set_model", "set_thinking_level", "prompt"]);
            assert.throws(() => make(folder, { model: "no-slash" }), { message: "jarvis: brain=pi-model" });
            // A saved effort that is none of Pi's levels starts no program.
            for (const effort of ["ultra", "High", "--thinking"])
                assert.throws(() => make(folder, { effort }), { message: "jarvis: brain=pi-effort" }, effort);
            validWrites();
        },
        // Only released content reaches the program; a file needs a grant.
        async release(folder) {
            scenario({ turns: [[{ stop: "stop" }]] });
            const w = make(folder);
            const reply = w.brain.send({ kind: "user", items: [w.Policy.item("spoken", ["speech"]), w.Policy.item("secret notes", ["file"])] });
            assert.deepEqual([[...reply.release.labels], [...reply.release.needed]], [["speech"], ["file"]]);
            await drain(reply);
            const text = received("prompt")[0].message;
            assert.ok(text.includes("spoken"));
            assert.equal(text.includes("secret notes"), false);
            const empty = make(folder);
            await assert.rejects(drain(empty.say("only a file", ["file"])), { message: "jarvis: brain=pi-release-empty" });
        },
        // The bridge's tool calls run through the real shim and router.
        async bridge(folder) {
            scenario({ turns: [[{ mcp: { tool: "windows_list", arguments: {} } }, chunk("Listed."), { stop: "stop" }]] });
            const w = make(folder);
            // An executor that registers after the brain started is not in
            // the offer the engine started it with, so the bridge lists none of it.
            w.router.register("clipboard", { commands: ["wl-paste"], timeoutMs: 1000, cancellable: false, start: () => assert.fail("not offered") });
            const done = drain(w.say("list windows"));
            // An assertion below may leave this turn unread; its own failure is not the finding.
            done.catch(() => {});
            await until(() => w.starts.length === 1, "the bridge call reaches the windows executor");
            assert.equal(w.starts[0].call.id, "windows.list");
            w.starts[0].done({ outcome: "completed", content: "[]" });
            assert.deepEqual(await done, [{ kind: "text", text: "Listed." }, { kind: "done", reason: "stop" }]);
            const [mcp] = read("pi-log").filter(row => row.direction === "mcp").map(row => row.message);
            assert.ok(mcp.tools.includes("windows_list"));
            assert.equal(mcp.tools.some(name => name.startsWith("harness_")), false, "no harness row is offered");
            assert.equal(mcp.tools.includes("clipboard_read"), false, "the bridge opens with the started offer, not a later one");
            assert.deepEqual(mcp.result.result, { content: [{ type: "text", text: "[]" }], isError: false });
        },
        // A tool other than the bridge's ends the conversation as it starts,
        // before it can act.
        async builtin(folder) {
            scenario({ turns: [[chunk("Running."), { tool: { name: "bash", hold: true } }]] });
            const w = make(folder);
            await assert.rejects(drain(w.say("run")), { message: "jarvis: brain=pi-builtin" });
            await until(() => livePrograms().length === 0, "the tripwire leaves no program");
            assert.throws(() => w.say("again"), { message: "jarvis: brain=pi-builtin" }, "the conversation is over");
        },
        // Only a reply that stopped completes a turn.
        async stops(folder) {
            for (const stop of ["error", "length"]) {
                scenario({ leak: true, turns: [[chunk("Part"), { stop }]] });
                const w = make(folder);
                await assert.rejects(drain(w.say("x")), { message: "jarvis: brain=pi-stop-" + stop });
                for (const owner of owners.splice(0)) owner();
            }
        },
        // cancel sends abort and resolves on Pi's settled run; the next turn runs.
        async cancel(folder) {
            scenario({ turns: [[chunk("a"), { abort: true }], [chunk("b"), { stop: "stop" }]] });
            const w = make(folder);
            const iterator = w.say("long").events[Symbol.asyncIterator]();
            assert.deepEqual((await iterator.next()).value, { kind: "text", text: "a" });
            const rest = iterator.next();
            // An assertion below may leave this read pending; its own failure is not the finding.
            rest.catch(() => {});
            let timer;
            const cancellation = w.brain.suspend();
            assert.throws(() => w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients }),
                { message: "jarvis: brain=pi-busy" }, "resume waits for Pi to settle the cancelled run");
            await Promise.race([cancellation, new Promise((resolve, reject) => {
                timer = setTimeout(() => reject(new assert.AssertionError({ message: "cancel never acknowledged" })), 5000);
            })]).finally(() => clearTimeout(timer));
            assert.equal(received("abort").length, 1);
            await assert.rejects(rest, { message: "jarvis: brain=cancelled" });
            w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            assert.deepEqual(await drain(w.say("next")), [{ kind: "text", text: "b" }, { kind: "done", reason: "stop" }]);
            validWrites();
        },
        // A dialog no one can answer is answered cancelled; a notice is not.
        async dialog(folder) {
            scenario({ turns: [[{ notice: "fyi" }, { dialog: "confirm" }, chunk("ok"), { stop: "stop" }]] });
            const w = make(folder);
            assert.deepEqual(await drain(w.say("x")), [{ kind: "text", text: "ok" }, { kind: "done", reason: "stop" }]);
            assert.deepEqual(received("extension_ui_response").map(m => [m.id, m.cancelled]), [["ui-1", true]]);
            validWrites();
        },
        // A program that exits mid-turn or during its handshake fails the turn with its exit.
        async exit(folder) {
            scenario({ turns: [[chunk("a"), { exit: 3 }]] });
            const w = make(folder);
            await assert.rejects(drain(w.say("x")), { message: "jarvis: brain=pi-exited code=3 signal=null" });
            assert.throws(() => w.say("again"), { message: "jarvis: brain=pi-exited code=3 signal=null" });
            for (const owner of owners.splice(0)) owner();
            scenario({ crash: "handshake", turns: [[{ stop: "stop" }]] });
            const h = make(folder);
            await assert.rejects(drain(h.say("x")), { message: "jarvis: brain=pi-exited code=3 signal=null" });
            assert.deepEqual(received("prompt"), [], "a failed handshake sends no prompt");
            await noProgramOrDir(h.runtime, "failed handshake");
        },
        // A Pi that reports compaction on after the handshake gets no prompt.
        async compactionOn(folder) {
            scenario({ untrusted: true, turns: [[{ stop: "stop" }]] });
            const w = make(folder);
            await assert.rejects(drain(w.say("x")), { message: "jarvis: brain=pi-compaction-on" });
            assert.deepEqual(received("prompt"), []);
            await noProgramOrDir(w.runtime, "compaction on");
        },
        // A refused command fails with its command alone.
        async refused(folder) {
            scenario({ refuse: "prompt", turns: [[{ stop: "stop" }]] });
            const w = make(folder);
            await assert.rejects(drain(w.say("x")), { message: "jarvis: brain=pi-refused command=prompt" });
        },
        async handshakeHang(folder) {
            for (const exitOnEof of [true, false]) {
                scenario({ hang: "handshake", exitOnEof, turns: [[{ stop: "stop" }]] });
                const time = clock();
                const w = make(folder, { clock: time });
                const pending = drain(w.say("x"));
                let settled = false;
                pending.then(() => { settled = true; }, () => { settled = true; });
                try {
                    await until(() => received("get_state").length === 1, "the real program receives its handshake");
                    time.advance(29999);
                    await turn();
                    assert.equal(settled, false, "the handshake retains its 30 s bound");
                    time.advance(1);
                    await assert.rejects(pending, { message: "jarvis: brain=pi-start-timeout" });
                    assert.deepEqual(received("prompt"), []);
                    await noProgramOrDir(w.runtime, "hung handshake");
                } finally { killLivePrograms(); }
            }
        },
        // A close during the handshake ends the turn cancelled and leaves nothing.
        async closeHandshake(folder) {
            scenario({ hang: "handshake", turns: [[{ stop: "stop" }]] });
            // The opening program ends at its handshake bound.
            const w = make(shortBounds(folder));
            const pending = drain(w.say("x"));
            pending.catch(() => {});
            await until(() => program() !== undefined, "the program starts handshaking");
            w.brain.close();
            await assert.rejects(pending, { message: "jarvis: brain=cancelled" });
            await noProgramOrDir(w.runtime, "close during handshake");
        },
        async lineSize(folder) {
            scenario({ turns: [[{ raw: 8 * 1024 * 1024 }]] });
            const w = make(folder);
            await assert.rejects(drain(w.say("x")), { message: "jarvis: brain=pi-line-size" });
            await until(() => livePrograms().length === 0, "oversize line leaves no program");
        },
        // close ends the program, the bridge session and the private directory.
        async close(folder) {
            scenario({ turns: [[{ stop: "stop" }]] });
            const w = make(folder);
            await drain(w.say("x"));
            const socket = path.join(w.runtime, "tools.sock");
            assert.ok(fs.existsSync(socket));
            w.brain.close();
            await until(() => !fs.existsSync(socket), "the bridge session closes");
            await noProgramOrDir(w.runtime, "close");
            assert.throws(() => w.say("again"), { message: "jarvis: brain=pi-closed" });
        },
        // The adapter's own bound is distinct from the earlier engine rollover.
        async limit(folder) {
            scenario({ turns: Array.from({ length: 41 }, () => [{ stop: "stop" }]) });
            const w = make(folder, { model: "stub/stub-1", effort: "high" });
            for (let turn = 0; turn < 40; turn++)
                assert.deepEqual(await drain(w.say("turn " + turn)), [{ kind: "done", reason: "stop" }]);
            assert.throws(() => w.say("one more"), { message: "jarvis: brain=context-limit" });
            assert.deepEqual(received("set_model").map(m => [m.provider, m.modelId]), [["stub", "stub-1"]], "the saved model");
            assert.deepEqual(received("set_thinking_level").map(m => m.level), ["high"], "the saved effort");
            assert.equal(received("prompt").length, 40);
        },
        async engine(folder) {
            scenario({ turns: [[{ stop: "stop" }]] });
            Fixture.reset();
            const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], folder);
            const w = make(copied);
            const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                accounts: () => ({ secrets: null, choose: id => ({ kind: "accepted", account: {
                    id, provider: "pi", label: "default", source: { kind: "cli", directory: account }, model: "" } }) }),
                policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail(reason),
                captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: clock(),
                harness: { bridge: w.bridge, env, runtime: () => w.runtime } });
            owners.unshift(() => engine.close());
            assert.doesNotThrow(() => assert.deepEqual(engine.configure({ brain: "pi-fixture", model: "stub/stub-1", effort: "high" }),
                { kind: "ready", cautions: [] }));
            const { gen, turn: { op }, brain: { op: owner } } = w.runner.state;
            const callbacks = [];
            engine.brain.send({ gen, op, owner, text: "engine request" }, (kind, detail) => callbacks.push({ kind, detail }));
            await until(() => callbacks.some(value => value.kind === "brain-done" || value.kind === "brain-failed"), "the engine answers");
            assert.equal(callbacks.some(value => value.kind === "brain-failed"), false);
            assert.deepEqual(received("prompt").map(value => value.message), ["engine request"]);
            assert.deepEqual(received("set_model").map(value => [value.provider, value.modelId]), [["stub", "stub-1"]]);
            assert.deepEqual(received("set_thinking_level").map(value => value.level), ["high"]);
            validWrites();
        },
        // Verify: no tools, no MCP, one prompt after the release record.
        async probe(folder) {
            const Harness = require(path.join(folder, "backend/PiHarness.js"));
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "probe");
            const probe = () => Harness.probe({ directory: account, env, runtime, model: "", text: "Reply OK." });
            scenario({ reply: "OK" });
            assert.equal(await probe(), "OK");
            const call = program();
            assert.deepEqual(call.args.slice(LOCKDOWN.length, -2), ["--no-approve", "--no-tools", "--no-mcp"], "a probe has no tools");
            assert.equal(call.mcp, null);
            assert.deepEqual(fs.readdirSync(runtime), []);
            scenario({ reply: " " });
            await assert.rejects(probe(), { message: "jarvis: brain=pi-no-reply" });
            scenario({ turns: [[chunk("No."), { stop: "error" }]] });
            await assert.rejects(probe(), { message: "jarvis: brain=pi-stop-error" });
            const short = require(path.join(shortBounds(folder), "backend/PiHarness.js"));
            scenario({ turns: [[chunk("slow"), { abort: true }]] });
            await assert.rejects(bounded(short.probe({ directory: account, env, runtime, model: "", text: "x" })), { message: "jarvis: brain=pi-probe-deadline" });
            await noProgramOrDir(runtime, "hung probe");
            validWrites();
        },
        // Pi's own list: the selected model first, each narrowed to its names,
        // one a choice cannot carry left out, at most sixteen. The page's
        // offers name each by its reference, with the levels Pi reports
        // while that model is set. No prompt.
        async models(folder) {
            const Harness = require(path.join(folder, "backend/PiHarness.js"));
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "models");
            const listed = [{ provider: "a", id: "one", name: "One", baseUrl: "https://example.invalid" },
                { provider: "b", id: "two" }, { provider: "c", id: "x".repeat(121) },
                ...Array.from({ length: 20 }, (_, i) => ({ provider: "d", id: "m" + i }))];
            scenario({ models: listed, state: { model: { provider: "b", id: "two" } } });
            const menu = await Harness.menu({ directory: account, env, runtime });
            assert.deepEqual(menu.slice(0, 3), [{ provider: "b", id: "two" }, { provider: "a", id: "one" }, { provider: "d", id: "m0" }]);
            assert.equal(menu.length, 16);
            assert.deepEqual(received("prompt").concat(received("set_model")), [], "a setup's list sets no model");
            assert.deepEqual(program().args.slice(LOCKDOWN.length, -2), ["--no-approve", "--no-tools", "--no-mcp"]);
            // "ultra" stands for a level a later Pi lists; a model whose one level is off takes no effort.
            scenario({ models: listed, state: { model: { provider: "b", id: "two" } }, levels: { "b/two": ["off", "low", "ultra", "high"] } });
            const offers = await Harness.models({ directory: account, env, runtime });
            assert.deepEqual(offers.slice(0, 2), [{ value: "b/two", label: "b/two", efforts: ["off", "low", "high"], effort: "" },
                { value: "a/one", label: "a/one", efforts: [], effort: "" }]);
            assert.deepEqual(received("set_model").map(m => m.provider + "/" + m.modelId), offers.map(offer => offer.value), "each model is set for its levels");
            assert.deepEqual(received("prompt"), []);
            scenario({ levels: { "stub/stub-1": "high" } });
            await assert.rejects(Harness.models({ directory: account, env, runtime }), { message: "jarvis: brain=pi-level-list" });
            const short = require(path.join(shortBounds(folder), "backend/PiHarness.js"));
            scenario({ hang: "handshake" });
            await assert.rejects(bounded(short.menu({ directory: account, env, runtime })), { message: "jarvis: brain=pi-start-timeout" });
            killLivePrograms();
            validWrites();
        },
        // Discovery finds ~/.pi/agent, the model read signs it in and the
        // menu offers it as "Pi", whose models and their effort levels the
        // page reads from Pi. Verify writes the release record before the
        // one prompt.
        async accounts(folder) {
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "accounts-runtime");
            const { judge, directory } = accounts(folder, runtime);
            fs.rmSync(path.join(directory, "audit"), { recursive: true, force: true });
            scenario({ reply: "OK", levels: { "stub/stub-1": ["off", "low", "high"] } });
            const found = judge.discover();
            const pi = found.find(item => item.provider === "pi");
            assert.ok(pi, "discovery finds the Pi folder");
            assert.deepEqual([pi.source, pi.state, pi.marker], [{ kind: "cli", directory: account }, { kind: "unchecked" }, "present"]);
            assert.deepEqual(read("pi-calls"), [], "discovery starts no Pi program");
            await judge.readModels();
            assert.deepEqual(pi.state, { kind: "signed-in" });
            assert.deepEqual(judge.status().brains.filter(choice => choice.value.startsWith(pi.id)), [{ value: pi.id, label: "Pi" }]);
            assert.deepEqual(judge.resolve(pi.id), { id: pi.id, provider: "pi", label: "default",
                source: { kind: "cli", directory: account }, model: "" });
            assert.deepEqual(await judge.readOffers(pi.id), { kind: "read",
                offers: [{ value: "stub/stub-1", label: "stub/stub-1", efforts: ["off", "low", "high"], effort: "" }] });
            assert.deepEqual(judge.choose(pi.id).kind, "accepted");
            assert.deepEqual(await judge.verify(pi.id, "user"), { kind: "verified" });
            assert.deepEqual(read("pi-log").filter(row => row.direction === "audit").map(row => row.message.lines), [1],
                "the release record precedes the program's prompt");
            assert.deepEqual(received("prompt").map(m => m.message), ["Reply OK."]);
            assert.equal(read("pi-calls").some(call => call.args[0] === "auth"), false, "no Pi credential command runs");
            // A Pi that answers nothing keeps its keyed cause.
            scenario({ reply: " " });
            judge.discover();
            assert.deepEqual(await judge.verify(pi.id, "user"), { kind: "unavailable", reason: "pi-no-reply" });
            // A setup that lists no model is found, and offers none.
            scenario({ models: [] });
            judge.discover();
            await judge.readModels();
            const empty = judge.accounts.find(item => item.provider === "pi");
            assert.deepEqual(empty.state, { kind: "found" });
            assert.deepEqual(judge.status().brains.filter(choice => choice.value.startsWith(pi.id)), []);
        },
        // Without Pi installed the menu offers it no model.
        async absent(folder) {
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "absent-runtime");
            require(path.join(folder, "backend/Core.js")).use(tree);
            const { Accounts } = require(path.join(folder, "backend/Accounts.js"));
            const bare = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "bin-"));
            for (const tool of ["setpriv", "node", "python3", "env"])
                fs.symlinkSync(cp.execFileSync("/usr/bin/env", ["bash", "-c", "command -v " + tool], { encoding: "utf8" }).trim(), path.join(bare, tool));
            const judge = new Accounts(path.join(state, "vgshell/jarvis"), { ...env, PATH: bare }, undefined, runtime);
            judge.discover();
            await judge.readModels();
            const pi = judge.accounts.find(item => item.provider === "pi");
            assert.deepEqual(pi.state, { kind: "unavailable", reason: "command-missing" });
            assert.deepEqual(judge.status().brains.filter(choice => choice.value.startsWith(pi.id)), []);
        },
        // A Pi older than the Pi brain's floor starts no RPC program: the
        // model read refuses it, the account reads that Pi needs an update,
        // and the engine's choice refuses it before any turn.
        async floor(folder) {
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "floor-runtime");
            const Harness = require(path.join(folder, "backend/PiHarness.js"));
            const below = "jarvis: brain=pi-update need=1.1.0";
            for (const [line, want] of [["1.0.2", below], ["0.99.2", below], ["1.0.99", below], ["pi 1.1.0", "jarvis: brain=pi-version-shape"],
                ["1.1.0", "1.1.0"], ["1.1.1", "1.1.1"], ["1.10.0", "1.10.0"], ["2.0.0", "2.0.0"]]) {
                scenario({ version: line });
                if (want.startsWith("jarvis: ")) assert.throws(() => Harness.version(env), { message: want }, line);
                else assert.equal(Harness.version(env), want, line);
            }
            scenario({ version: "1.0.2", reply: "OK" });
            await assert.rejects(bounded(Harness.models({ directory: account, env, runtime })), { message: below });
            const { judge } = accounts(folder, runtime);
            judge.discover();
            await judge.readModels();
            const pi = judge.accounts.find(item => item.provider === "pi");
            assert.deepEqual(pi.state, { kind: "unavailable", reason: "pi-update" });
            const status = judge.status();
            assert.equal(status.accounts.find(row => row.provider === "pi").update, true, "the account reads that Pi needs an update");
            assert.deepEqual(status.brains.filter(choice => choice.value.startsWith(pi.id)), []);
            assert.deepEqual(judge.choose(pi.id), { kind: "refused", cause: "pi-update" });
            assert.deepEqual(read("pi-calls").map(call => call.args), [["--version"], ["--version"], ["--version"]], "no Pi RPC program starts");
            // A version the choice cannot read leaves the turn to report its own failure.
            scenario({ version: "pi 1.1.0" });
            assert.equal(judge.choose(pi.id).kind, "accepted");
        },
        // No credential crosses from Pi into Jarvis: the key planted in Pi's
        // own setup and the daemon's environment, which the stand-in puts in
        // every field Jarvis must leave unread, appears in no event, error,
        // status, audit record, state file or helper output.
        async credential(folder) {
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "credential-runtime");
            scenario({ leak: true, turns: [[{ notice: "n" }, chunk("Hi."), { tool: { name: "mcp__vgs_jarvis__fixture", durationMs: 1 } }, { stop: "stop" }],
                [chunk("x"), { stop: "error" }]] });
            const w = make(folder);
            const seen = [];
            seen.push(...await drain(w.say("hi")));
            await w.say("again").events.next().then(value => seen.push(value), error => seen.push(error.message));
            assert.ok(read("pi-log").some(row => JSON.stringify(row).includes(PLANTED)), "the stand-in offered the key");
            for (const owner of owners.splice(0)) owner();
            scenario({ leak: true, refuse: "set_model", reply: "OK" });
            const Harness = require(path.join(folder, "backend/PiHarness.js"));
            await Harness.probe({ directory: account, env, runtime, model: "a/b", text: "x" }).catch(error => seen.push(error.message));
            scenario({ leak: true, reply: "OK" });
            seen.push(await Harness.menu({ directory: account, env, runtime }), await Harness.models({ directory: account, env, runtime }));
            const { judge, directory } = accounts(folder, runtime);
            judge.discover();
            await judge.readModels();
            seen.push(judge.status(), judge.accounts);
            seen.push(await judge.verify(judge.accounts.find(item => item.provider === "pi").id, "user"));
            const helper = cp.spawnSync("node", [path.join(folder, "backend/accounts.js"), "--tree", tree, "presence",
                JSON.stringify(Object.fromEntries(require(path.join(folder, "AccountProviders.js")).PROVIDERS
                    .filter(row => row.variable).map(row => [row.variable, false])))],
            { env: { ...env, XDG_RUNTIME_DIR: path.dirname(path.dirname(runtime)) }, encoding: "utf8", timeout: 20000 });
            assert.equal(helper.status, 0, helper.stderr);
            assert.ok(JSON.parse(helper.stdout).accounts.some(row => row.provider === "pi" && row.state === "signed-in"), "the helper read the leaking Pi");
            seen.push(helper.stdout, helper.stderr);
            const text = JSON.stringify(seen);
            assert.equal(text.includes(PLANTED), false, "Jarvis never receives the key");
            for (const content of [...filesUnder(directory), ...filesUnder(w.root), ...filesUnder(runtime)])
                assert.equal(content.includes(PLANTED), false, "Jarvis never writes the key");
            for (const call of read("pi-calls"))
                for (const name of ["ANTHROPIC_API_KEY", "OPENAI_API_KEY"]) assert.equal(Object.hasOwn(call.env, name), false, name);
        }
    };

    async function variant(relative, edits, check) {
        const folder = copied(plugin, { [relative]: edits });
        await assert.rejects(check(folder), assert.AssertionError, relative + " variant must turn red: " + edits[0][0]);
        killLivePrograms();
        for (const owner of owners.splice(0)) owner();
    }

    try {
        for (const [name, check] of Object.entries(CASES)) {
            await check(plugin);
            for (const owner of owners.splice(0)) owner();
            cases++;
            console.log("case=" + name + " passed");
        }
        let controls = 0;
        const H = "backend/PiHarness.js", R = "backend/PiRpc.js", A = "backend/Accounts.js";
        for (const [name, relative, edits, row] of [
            ["tools-allowlist", H, [['"--tools", Pi.TOOL_PREFIX + "*"', '"--tools", "*"']], "lockdown"],
            ["extensions-off", H, [['"--no-extensions", ', ""]], "lockdown"],
            ["context-files", H, [['"--no-context-files", ', ""]], "lockdown"],
            ["account-folder", H, [["PI_CODING_AGENT_DIR: directory", "PI_CODING_AGENT_DIR: env.HOME"]], "turn"],
            ["home-folder", H, [["extra: { PI_CODING_AGENT_DIR: directory }, cwd,", "extra: { PI_CODING_AGENT_DIR: directory }, cwd: env.FIXTURE_JARVIS_HOME,"]], "home"],
            ["token-environment", H, [["extra: { PI_CODING_AGENT_DIR: directory }", "extra: { PI_CODING_AGENT_DIR: directory, ...(bridge === null ? {} : bridge.env) }"]], "turn"],
            ["system-prompt", H, [["fs.writeFileSync(prompt, instructions,", 'fs.writeFileSync(prompt, "",']], "turn"],
            ["project-settings", H, [['fs.writeFileSync(path.join(cwd, ".pi", "settings.json"), JSON.stringify({ compaction: { enabled: false } }), { flag: "wx", mode: 0o600 });', ""]], "turn"],
            ["compaction-judged", H, [["if (bridge !== null) Pi.compactionOff(current);", ""]], "compactionOn"],
            ["user-settings", H, [["const current = await p.call(id => Pi.state(id));",
                'await p.call(id => ({ id: "j" + id, type: "set_auto_compaction", enabled: false }));\n        const current = await p.call(id => Pi.state(id));']], "turn"],
            ["set-model", H, [['if (model !== "") await p.call(id => Pi.setModel(id, Pi.model(model)));', ""]], "model"],
            ["model-shape", H, [['if (model !== "") Pi.model(model);', ""]], "model"],
            ["set-effort", H, [['if (effort !== "") await p.call(id => Pi.setThinkingLevel(id, Pi.level(effort)));', ""]], "model"],
            ["effort-judged", H, [['if (effort !== "") Pi.level(effort);', ""]], "model"],
            ["effort-closed", R, [['if (!LEVELS.includes(value)) fail("effort");', ""]], "model"],
            ["release-empty", H, [['if (labels.length === 0) fail("release-empty");', ""]], "release"],
            ["bridge-launch", H, [["instructions,\n                bridge: launch, clock }", "instructions,\n                bridge: null, clock }"]], "bridge"],
            ["tripwire", H, [['if (e.kind === "tool" && !e.bridge && session !== null) {', "if (false) {"]], "builtin"],
            ["tripwire-ends", H, [["session.program.abort(error);", ""]], "builtin"],
            ["start-judged", R, [['case "tool_execution_start":', 'case "tool_execution_end":']], "builtin"],
            ["error-message-unread", R, [['return { kind: "reply-end", stop: message.message.stopReason };', 'return { kind: "reply-end", stop: message.message.errorMessage ?? message.message.stopReason };']], "credential"],
            ["stop-complete", H, [['current.stop === "stop" ? { kind: "complete" }', 'current.stop !== null ? { kind: "complete" }']], "stops"],
            ["abort-sent", H, [["session.program.call(id => Pi.abort(id)).catch(() => {});", ""]], "cancel"],
            ["dialog-cancel", H, [['case "dialog": current.program.write(Pi.cancelDialog(id)); return;', 'case "dialog": return;']], "dialog"],
            ["refusal-command", H, [['refused: call => new Error("jarvis: brain=pi-refused command=" + call.method)',
                'refused: () => new Error("jarvis: brain=pi-refused")']], "refused"],
            ["handshake-timer", H, [['p.abort(new Error("jarvis: brain=pi-start-timeout"))', "p.close()"]], "handshakeHang"],
            ["directory-removal", H, [["    await session.program.close();\n    fs.rmSync(session.cwd, { recursive: true, force: true });",
                "    await session.program.close();"]], "close"],
            ["bridge-close", H, [["launch?.close();", ""]], "close"],
            ["close-cancel", H, [["            active?.cancel();\n            launch?.close();", "            launch?.close();"]], "closeHandshake"],
            ["context-limit", H, [['if (turns >= TURNS) throw new Error("jarvis: brain=context-limit");', ""]], "limit"],
            ["probe-bare", H, [['const BARE = Object.freeze(["--no-approve", "--no-tools", "--no-mcp"]);', 'const BARE = Object.freeze(["--no-approve", "--no-mcp"]);']], "lockdown"],
            ["probe-reply", H, [['if (run.reply.trim() === "") fail("no-reply");', ""]], "probe"],
            ["probe-stop", H, [['if (run.aborted || run.stop !== "stop")', "if (run.aborted)"]], "probe"],
            ["probe-timer", H, [['timer = setTimeout(() => reject(new Error("jarvis: brain=pi-" + key + "-deadline")), deadline);', ""]], "probe"],
            ["menu-selected", R, [["const ordered = selected === null ? all", "const ordered = true ? all"]], "models"],
            ["menu-bound", R, [["\n        .slice(0, MODELS));", ");"]], "models"],
            ["menu-fits", R, [["ordered.filter((m, i) => fits(m) && ", "ordered.filter((m, i) => "]], "models"],
            ["levels-model", H, [["            await session.program.call(id => Pi.setModel(id, model));\n", ""]], "models"],
            ["levels-read", H, [["efforts: Pi.levels(await session.program.call(id => Pi.thinkingLevels(id))) });", "efforts: [] });"]], "models"],
            ["levels-off", R, [['return known.length === 1 && known[0] === "off" ? [] : known;', "return known;"]], "models"],
            ["levels-known", R, [["const known = result.levels.filter(value => LEVELS.includes(value));", "const known = result.levels;"]], "models"],
            ["levels-shape", R, [['if (!plain(result) || !Array.isArray(result.levels)) fail("level-list");', ""]], "models"],
            ["models-offers", H, [["return Harness.offers(entries);", "return entries;"]], "models"],
            ["menu-narrow", R, [["return Object.freeze({ provider: value.provider, id: value.id });", "return Object.freeze({ ...value });"]], "credential"],
            ["stderr-dropped", "backend/HarnessProgram.js", [["child.stderr.on(\"data\", chunk => { if (cause !== undefined) log = (log + chunk).slice(-LOG_CHARS); });",
                "child.stderr.on(\"data\", chunk => process.stderr.write(chunk));"]], "credential"],
            ["environment-scrub", "backend/HarnessProgram.js", [["env: { ...childEnvironment(env), ...extra }", "env: { ...env, ...extra }"]], "credential"],
            ["models-state", A, [['return { kind: menu.length === 0 ? "found" : "signed-in" };', ""]], "accounts"],
            ["model-list", A, [[", copilot: CopilotHarness, pi: PiHarness };", ", copilot: CopilotHarness };"]], "accounts"],
            ["models-read", "backend/accounts.js", [["await Promise.all([judge.readEmails(), judge.readModels()]);\n        value = judge.status();",
                "await judge.readEmails();\n        value = judge.status();"]], "credential"],
            ["handoff-route", A, [['case "pi":', 'case "pi-removed":']], "accounts"],
            ["handoff-audit", A, [["release.start(() => PiHarness.probe(", "(send => send())(() => PiHarness.probe("]], "accounts"],
            ["command-missing", A, [['? "command-missing" : key[1]', '? key[1] : key[1]']], "absent"],
            ["harness-reason", A, [["(?:harness|codex|copilot|pi)-", "(?:harness|codex|copilot)-"]], "accounts"],
            ["account-row", "AccountProviders.js", [['{ id: "pi", label: "Pi", kind: "cli", signIn: ["pi", "--no-session", "--no-extensions", "--no-skills",\n        "--no-prompt-templates", "--no-themes", "--no-context-files", "--no-approve", "--no-tools", "--no-mcp"] },', ""]], "accounts"],
            ["engine-driver", "backend/ChainedEngine.js", [['"pi-rpc": PiHarness, ', ""]], "engine"],
            ["started-tools", H, [["bridge.open({ gen, recipients, tools })", "bridge.open({ gen, recipients })"]], "bridge"],
            ["floor", H, [['if (part < floor[i]) fail("update need=" + FLOOR);', ""]], "floor"],
            ["floor-read", H, [["    version(env);\n    let session = null;", "    let session = null;"]], "floor"],
            ["version-scrub", H, [["{ env: childEnvironment(env),\n", "{ env,\n"]], "credential"],
            ["choice-floor", A, [["try { PiHarness.version(this.env, CHOOSE_STATUS_MS); } catch (error) {", "try { } catch (error) {"]], "floor"],
            ["choice-update", A, [["if (/^jarvis: brain=pi-update /.test(error.message)) return", "if (true) return"]], "floor"],
            ["account-update", A, [['update: item.state.kind === "unavailable" && item.state.reason === "pi-update" }', "update: false }"]], "floor"],
            ["engine-effort", "backend/ChainedEngine.js", [['effort: chosen.effort,', 'effort: "",']], "engine"]
        ]) {
            await variant(relative, edits, folder => CASES[row](folder));
            controls++;
            console.log("control=" + name + " detected");
        }
        console.log("test-jarvis-pi: ok cases=" + cases + " controls=" + controls);
    } finally { killLivePrograms(); for (const owner of owners.splice(0)) owner(); }
}, standins => {
    fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis-pi/pi-stub.js"), path.join(standins, "pi"));
    fs.chmodSync(path.join(standins, "pi"), 0o700);
});
