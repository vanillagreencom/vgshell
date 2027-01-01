#!/usr/bin/env node
// The Claude Code harness end to end: the real ClaudeCode adapter starts the
// stand-in `claude` (fixtures/jarvis-claude/claude), which speaks the pinned
// stream-json excerpt and starts the real mcp-shim from the adapter's MCP
// configuration. Its tool calls reach the real ToolBridge, ToolRouter, Policy,
// Session approval and Audit on scratch state, with stand-in executors. The
// engine row runs the real ChainedEngine with the adapter as its brain, and
// the account Verify rows run the real Accounts judge through the same adapter.
// Everything runs in J09: no login, model, network or host program.
"use strict";
const { assert, fs, path, tree, world, seed, mutant } = require("./fixtures/jarvis/policy.js");
const { load } = require("../bin/lib/qml-library.js");
const Fixture = require("./fixtures/jarvis/engine.js");
const { errors } = require("./fixtures/schema-check.js");
const streamSchema = require("./fixtures/jarvis-claude/stream-json.schema.json");
const backend = path.join(tree, "shell/plugins/vgs.jarvis/backend");
const harnessFile = path.join(backend, "ClaudeCode.js");
const accountsFile = path.join(backend, "Accounts.js");
const engineFile = path.join(backend, "ChainedEngine.js");
const stub = path.join(tree, "scripts/fixtures/jarvis-claude/claude");
const { IMAGE_BYTES, TURN_LIMIT } = require(path.join(backend, "Vision.js"));
// The largest picture twice in base64 beside 1 MiB, and 8 MiB of reply beside
// a turn's pictures.
const LINE = 1024 * 1024 + 2 * Buffer.alloc(IMAGE_BYTES).toString("base64").length;
const TURN = 8 * 1024 * 1024 + TURN_LIMIT * LINE;

// The argv contract, pinned here and not derived from the adapter: built-in
// tools off, only the bridge, its tools unprompted, no hooks, no user setting
// source, slash commands or session files. CONFIG and the trailing prompt
// flags vary per case. The start text travels in a 0600 file beside the
// MCP configuration, never in argv.
const ARGV = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
    "--tools", "", "--strict-mcp-config", "--mcp-config", "CONFIG",
    "--allowedTools", "mcp__vgs-jarvis", "--permission-mode", "dontAsk",
    "--settings", "{\"disableAllHooks\":true}", "--setting-sources", "project", "--disable-slash-commands",
    "--no-session-persistence"];
const ENVIRONMENT = ["CLAUDE_CODE_DISABLE_AUTO_MEMORY", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "CLAUDE_CONFIG_DIR", "HOME", "LANG", "PATH",
    "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR", "XDG_STATE_HOME"];
// Keys, tokens and a runner pid planted in the environment handed to the
// adapter and to Verify; none may reach the vendor program.
const PLANTED = { ANTHROPIC_API_KEY: "planted-anthropic-key", CLAUDE_CODE_OAUTH_TOKEN: "planted-oauth-token",
    VGS_JARVIS_TOOLS_TOKEN: "planted-tools-token", VGSHELL_RUNNER_PID: "424242" };
const leaked = call => Object.values(call.env).filter(value => Object.values(PLANTED).includes(value));

// The suite and every control run inside one world.
world(async () => {
    const Session = load(path.join(tree, "shell/plugins/vgs.jarvis/Session.js"));
    const fixtures = seed();
    const owners = [];
    const held = () => process.getActiveResourcesInfo().filter(name => /Pipe|Process|TCP/.test(name)).sort();
    void process.stdout; void process.stderr;
    const baseline = held();
    let serial = 0;

    // A child crosses pipes and a socket; a lost line fails, never hangs.
    function bounded(promise, what, ms = 5000) {
        let timer;
        const limit = new Promise((resolve, reject) => {
            timer = setTimeout(() => reject(new assert.AssertionError({ message: what + " timeout" })), ms);
        });
        return Promise.race([promise, limit]).finally(() => clearTimeout(timer));
    }
    const lines = file => fs.existsSync(file) ? fs.readFileSync(file, "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];

    /** One account directory holding the stand-in's script. */
    function account(script, folder = path.join(process.env.JARVIS_TEST_ROOT, "accounts", "a" + ++serial)) {
        fs.mkdirSync(folder, { recursive: true, mode: 0o700 });
        fs.writeFileSync(path.join(folder, "script.json"), JSON.stringify({ tree, ...script }));
        return { directory: folder, calls: () => lines(path.join(folder, "calls.jsonl")),
            events: () => lines(path.join(folder, "events.jsonl")) };
    }

    /** One daemon-side world and one harness conversation from a backend folder. */
    async function make(folder, script, options = {}) {
        const need = name => require(path.join(folder, name));
        const Router = need("ToolRouter.js"), Bridge = need("ToolBridge.js"), Audit = need("Audit.js");
        const Policy = need("Policy.js"), Denied = need("Denied.js"), ClaudeCode = need("ClaudeCode.js");
        const { SessionRunner, unavailable } = need("session-runner.js");
        if (!fs.existsSync(path.join(folder, "mcp-shim"))) fs.copyFileSync(path.join(backend, "mcp-shim"), path.join(folder, "mcp-shim"));
        const root = path.join(process.env.JARVIS_TEST_ROOT, "w" + ++serial);
        fs.mkdirSync(root);
        let at = 0, locked = false, transcript;
        const starts = [], answers = [], brain = [], timers = [];
        const audit = Audit.create({ state: path.join(root, "state"), now: () => Date.UTC(2026, 9, 2) });
        const rows = () => lines(path.join(root, "state/audit/2026-10-02.jsonl"));
        const ports = { ...unavailable(), transcript() {},
            capture: { open: (e, done) => done(), close: (e, done) => done(), collect: (e, done) => { transcript = done; } },
            brain: { send() {}, cancel: (e, done) => done(), close() {} } };
        let engine = null;
        const runnerClock = { now: () => at, set: () => ({}), clear() {} };
        const runner = new SessionRunner(Session, ports, runnerClock, s => engine?.observe(s));
        let bridge = null;
        const router = Router.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e),
            context: () => ({ profile: "standard", locked, denied: Denied.create(fixtures.roots) }),
            audit, result: value => bridge.deliver(value) || brain.push(value) });
        Object.assign(ports, router.ports);
        for (const executor of ["windows", "sandbox"])
            router.register(executor, { commands: ["hyprctl", "bwrap"], timeoutMs: 1000, cancellable: true,
                start: (call, done) => { starts.push({ call, audit: rows().at(-1) }); answers.push(done); },
                cancel: () => {} });
        if (options.screen) {
            router.register("screen-task", { commands: [], timeoutMs: 1000, cancellable: false,
                preflight: async () => options.screen.screenTask.end === "missing"
                    ? { failure: () => options.screen }
                    : { screen: { displays: "focused", connectors: "FIX-1", timeoutMs: 1000 } },
                start(call, done) { starts.push({ call }); done(options.screen); } });
            router.register("typing", { commands: ["wtype"], timeoutMs: 1000, cancellable: false,
                observe: () => ({ target: { kind: "application", id: "mail", window: "0xa1" }, text: true }),
                start(call, done) { starts.push({ call }); done({ outcome: "completed", content: "typed" }); } });
        }
        runner.dispatch({ type: "snapshot", locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
        runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });
        runner.dispatch({ type: "talk-down" });
        transcript("final", "fixture user");
        const recipients = Policy.recipients({ conversation: "claude-" + serial, profile: "standard", cloudVision: "ask",
            brain: { kind: "network", provider: "claude", account: "fixture", origin: "https://api.anthropic.com" },
            speech: [{ kind: "local", provider: "fixture-speech", account: "" }] });
        const runtime = path.join(process.env.XDG_RUNTIME_DIR, "r" + serial.toString(36));
        bridge = Bridge.create({ router, state: () => runner.state, audit, release: { prepare: (value, recipients) => engine === null ? Promise.resolve([]) : engine.release.prepare(value, recipients) }, directory: runtime,
            answered: (value, tool) => engine?.brain.bridged(value, tool),
            clock: { set: () => ({}), clear() {} } });
        const selectedHome = options.defaultAccount ? path.join(root, "home") : process.env.HOME;
        const a = options.defaultAccount ? account(script, path.join(selectedHome, ".claude")) : account(script);
        const env = { ...process.env, ...PLANTED };
        if (options.defaultAccount) Object.assign(env, {
            HOME: selectedHome, XDG_CONFIG_HOME: path.join(selectedHome, ".config"),
            XDG_DATA_HOME: path.join(selectedHome, ".local/share"), XDG_STATE_HOME: path.join(selectedHome, ".local/state"),
            XDG_CACHE_HOME: path.join(selectedHome, ".cache"), CLAUDE_CONFIG_DIR: path.join(selectedHome, ".claude-inherited")
        });
        let opened = null;
        // The adapter's timers run for real, or on the manual clock only when
        // a row fires them or advances past every armed one.
        const clock = { set: (fn, ms) => {
            const timer = { fn, ms, handle: setTimeout(() => { timer.fired = true; fn(); }, options.manual ? 1e9 : ms) };
            timers.push(timer);
            return timer;
        }, clear: timer => { timer.cleared = true; clearTimeout(timer.handle); } };
        // The bridge stand-in forwards what the adapter opens with, so the real
        // bridge judges the session's generation and recipients.
        const harness = ClaudeCode.create({ model: options.model ?? "", effort: options.effort ?? "", recipients,
            traceTool: options.traceTool,
            modelFallback: options.modelFallback ?? false, modelUsed: options.modelUsed,
            account: { kind: "cli", directory: a.directory }, gen: runner.state.gen,
            harness: { bridge: { open: async value => { opened = await bridge.open(value); return opened; } },
                env: { ...env, ...(options.home === undefined ? {} : { FIXTURE_JARVIS_HOME: options.home }) },
                runtime: () => runtime }, clock });
        owners.push(async () => { await harness.close(); bridge.close(); audit.close(); for (const timer of timers) clearTimeout(timer.handle); });
        harness.start({ instructions: options.instructions ?? "Fixture guidance.", tools: options.tools ?? router.offer() });
        const w = { runner, router, bridge, audit, rows, starts, answers, brain, timers, harness, Policy, recipients, runtime, account: a,
            opened: () => opened, lock: value => { locked = value; }, time: value => { at = value; },
            advance: () => { for (const timer of timers) if (!timer.cleared && !timer.fired) { timer.fired = true; timer.fn(); } },
            show: () => runner.dispatch({ type: "shown", gen: runner.state.gen, op: runner.state.approval.op, id: runner.state.approval.id }),
            confirm: () => runner.dispatch({ type: "confirm", gen: runner.state.gen, id: runner.state.approval.id,
                digest: runner.state.approval.digest, source: "key" }) };
        w.say = text => harness.send({ kind: "user", items: [Policy.item(text, ["speech"])] });
        /** Read one turn to its end: {texts, reason}, or the adapter's own error. */
        const consume = async (reply, until = () => false) => {
            const texts = [];
            for (;;) {
                const step = await bounded(reply.events.next(), "harness event");
                if (step.done) assert.fail("events ended without done");
                if (step.value.kind === "done") return { texts, reason: step.value.reason };
                assert.equal(step.value.kind, "text");
                texts.push(step.value.text);
                if (until(texts)) return { texts, reason: null };
            }
        };
        // A turn expected to succeed turns any adapter failure into an assertion.
        w.read = (reply, until) => consume(reply, until).catch(error => {
            if (error instanceof assert.AssertionError) throw error;
            assert.fail("unexpected harness failure: " + error.message);
        });
        w.fails = async (reply, key) => {
            await assert.rejects(() => consume(reply), error => error.message === "jarvis: brain=" + key, key);
        };
        // Poll a condition the children reach across the event loop.
        w.until = async (predicate, what) => {
            for (let turn = 0; turn < 300; turn++) {
                if (predicate()) return;
                await new Promise(resolve => setTimeout(resolve, 10));
            }
            assert.fail(what + " never held");
        };
        const installEngine = value => {
            engine = value;
            engine.observe(runner.state);
            ports.release = engine.release;
            const action = router.ports.approval;
            ports.approval = { show: e => { if (e.purpose === "action") action.show(e); },
                end: e => e.purpose === "release" ? engine.release.ended(e) : action.end(e),
                refused: e => e.purpose === "release" ? engine.release.refused(e) : action.refused(e) };
        };
        w.installEngine = installEngine; w.runnerClock = runnerClock;
        return w;
    }
    async function cleanup() { while (owners.length) await owners.pop()(); }
    const say = text => [{ text }];

    // The stand-in's streamBlocks ends with end_turn. A tool in the same API
    // message needs its own block and stop reason. Check these raw steps
    // against the same excerpt as the stand-in's built-in messages.
    function toolStream(parts) {
        const message = { id: "fixture-message", type: "message", role: "assistant", model: "claude-fixture",
            content: [], stop_reason: null, stop_sequence: null, usage: { output_tokens: 1 } };
        let serial = 0;
        function step(schema, fields) {
            const value = { ...fields, parent_tool_use_id: null, session_id: "fixture-session", uuid: "tool-" + ++serial };
            assert.deepEqual(errors(streamSchema, schema, value), []);
            return { raw: JSON.stringify(value) };
        }
        const event = event => step("StreamEvent", { type: "stream_event", event });
        const assistant = block => step("Assistant", { type: "assistant", message: { ...message, content: [block] } });
        const note = { type: "text", text: parts.join("") };
        const tool = { type: "tool_use", id: "toolu_fixture", name: "mcp__vgs-jarvis__windows_list", input: {} };
        return [
            event({ type: "message_start", message }),
            event({ type: "content_block_start", index: 0, content_block: { type: "text", text: "" } }),
            ...parts.map(text => event({ type: "content_block_delta", index: 0, delta: { type: "text_delta", text } })),
            assistant(note), assistant(note),
            event({ type: "content_block_stop", index: 0 }),
            event({ type: "content_block_start", index: 1, content_block: tool }),
            assistant(tool),
            event({ type: "content_block_stop", index: 1 }),
            event({ type: "message_delta", delta: { stop_reason: "tool_use", stop_sequence: null }, usage: { output_tokens: 1 } }),
            event({ type: "message_stop" })
        ];
    }

    const cases = [
        ["suspend-resume", async folder => {
            const w = await make(folder, { turns: [[{ text: "First." }], [{ text: "Second." }]] });
            assert.deepEqual(await w.read(w.say("remember this")), { texts: ["First."], reason: "stop" });
            const child = w.account.calls()[0];
            await bounded(w.harness.suspend(), "suspend idle brain");
            assert.throws(() => w.say("while closed"), { message: "jarvis: brain=suspended" });
            w.harness.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            assert.deepEqual(await w.read(w.say("continue")), { texts: ["Second."], reason: "stop" });
            assert.deepEqual(w.account.calls(), [child], "resume keeps the exact native process history");
        }],
        ["streaming", async folder => {
            const gate = path.join(process.env.JARVIS_TEST_ROOT, "stream-" + ++serial);
            const parts = ["First. ", "Second."];
            const w = await make(folder, { turns: [[{ stream: parts, hold: gate }]] }, { manual: true });
            const reply = w.say("fixture");
            try {
                // A missing partial flag fails the timer check first. The
                // harness then cancels the outstanding read during cleanup.
                const pending = reply.events.next().catch(error => error);
                await w.until(() => w.timers.length === 1, "the opening timer");
                w.advance();
                const first = await bounded(pending, "first partial");
                assert.deepEqual(first.value, { kind: "text", text: parts[0] });
                assert.deepEqual(await w.read(reply, texts => texts.length === 1), { texts: parts.slice(1), reason: null });
                assert.deepEqual(w.timers.map(timer => timer.cleared), [true], "the deadline releases both sentences");
                assert.equal(fs.existsSync(gate), false);
                fs.writeFileSync(gate, "");
                assert.deepEqual(await w.read(reply), { texts: [], reason: "stop" });
            } finally { fs.writeFileSync(gate, ""); }
        }],
        ["stream-tool-note", async folder => {
            const note = ["The u", "ser names the open browser window. The request concerns the screen, ",
                "so this goes to the screen tool."];
            const answer = ["The browser ", "is open."];
            const timing = [];
            const w = await make(folder, { turns: [[...toolStream(note),
                { streamBlocks: [{ thinking: "fixture" }, { stream: answer, duplicate: true }] }]] },
                { manual: true, traceTool: value => timing.push(value) });
            assert.deepEqual(await w.read(w.say("What is on the screen?")), { texts: answer, reason: "stop" });
            assert.deepEqual(w.timers.map(timer => timer.cleared), [true, true]);
            assert.equal(timing.length, 1);
            assert.equal(timing[0].late, false);
            assert.ok(Number.isInteger(timing[0].gapMs) && timing[0].gapMs >= 0);
        }],
        ["stream-tool-step", async folder => {
            const step = "<step>Reading the open windows</step>";
            for (const [parts, expected] of [
                [[step], step],
                [["The user needs the window list."], ""],
                [["The user needs the window list. ", step], step],
                [["<st", "ep>Reading the open windows</step>"], step],
                [["The user needs the window list. <st", "ep>Reading the open windows</step>"], step]
            ]) {
                const w = await make(folder, { turns: [[...toolStream(parts), ...say("Two windows.")]] }, { manual: true });
                const result = await w.read(w.say("Which windows are open?"));
                assert.equal(result.reason, "stop");
                assert.equal(result.texts.join(""), expected + "Two windows.", parts.join(""));
            }
            const gate = path.join(process.env.JARVIS_TEST_ROOT, "step-" + ++serial);
            const w = await make(folder, { turns: [[{ stream: [step], hold: gate }]] }, { manual: true });
            const reply = w.say("Which windows are open?");
            try {
                assert.deepEqual(await w.read(reply, texts => texts.length === 1), { texts: [step], reason: null });
                assert.equal(w.timers.length, 0);
                fs.writeFileSync(gate, "");
                assert.deepEqual(await w.read(reply), { texts: [], reason: "stop" });
            } finally { fs.writeFileSync(gate, ""); }
        }],
        ["stream-opening", async folder => {
            const parts = ["The browser ", "is open."];
            for (const interrupt of [false, true]) {
                const gate = path.join(process.env.JARVIS_TEST_ROOT, "opening-" + ++serial);
                const w = await make(folder, { turns: [[{ stream: parts, hold: gate }]] }, { manual: true });
                const reply = w.say("fixture");
                const pending = reply.events.next().then(step => step.value, error => error.message);
                try {
                    await w.until(() => w.timers.length === 1, "the first sentence's look ahead");
                    assert.equal(w.timers[0].ms, 150);
                    if (interrupt) {
                        await bounded(w.harness.cancel(), "interrupted opening");
                        assert.equal(w.timers[0].cleared, true);
                        assert.equal(await bounded(pending, "cancelled opening"), "jarvis: brain=cancelled");
                    } else {
                        w.advance();
                        assert.deepEqual(await bounded(pending, "opening timeout"), { kind: "text", text: parts[0] });
                        fs.writeFileSync(gate, "");
                        assert.deepEqual(await w.read(reply), { texts: parts.slice(1), reason: "stop" });
                    }
                } finally { fs.writeFileSync(gate, ""); }
            }
        }],
        ["stream-blocks", async folder => {
            for (const [blocks, bytes] of [
                [[{ thinking: "fixture" }, { stream: ["AAAA", "BBBBB"] }], [4, 5]],
                [[{ stream: ["A", "BB"] }, { stream: ["CCC", "DDDD"] }], [1, 2, 3, 4]],
                [[{ stream: ["AB"] }, { thinking: "fixture" }, { stream: ["CDE"] }], [2, 3]],
                [[{ stream: ["A"], suffix: "BB", duplicate: true }], [1, 2]]
            ]) {
                const w = await make(folder, { turns: [[{ streamBlocks: blocks }]] });
                const result = await w.read(w.say("fixture")).then(value => ({ kind: "complete", ...value }),
                    () => ({ kind: "failed" }));
                assert.equal(result.kind, "complete");
                assert.equal(result.reason, "stop");
                assert.deepEqual(result.texts.map(text => Buffer.byteLength(text)), bytes);
            }
        }],
        // A start text larger than Linux takes in one argument (MAX_ARG_STRLEN,
        // 128 KiB): a home folder's text has no bound, and the turn still
        // reaches the program, which reads the whole text.
        ["start-text-file", async folder => {
            const instructions = "Fixture guidance line.\n".repeat(9000);
            assert.equal(Buffer.byteLength(instructions) > 128 * 1024, true, "the text is over one argument's bound");
            const w = await make(folder, { turns: [[{ text: "Fixture." }]] }, { instructions });
            assert.deepEqual(await w.read(w.say("fixture")), { texts: ["Fixture."], reason: "stop" });
            assert.deepEqual(w.account.events().filter(event => event.kind === "system-prompt").map(event => event.text === instructions), [true],
                "the program reads the whole start text");
        }],
        ["frozen-tools", async folder => {
            const w = await make(folder, { turns: [[{ text: "Fixture." }]] });
            w.router.register("clipboard", { commands: ["wl-paste", "wl-copy"], timeoutMs: 1000, cancellable: true,
                start(call, done) { done({ outcome: "completed", content: "fixture" }); }, cancel() {} });
            assert.equal(w.router.offer().some(tool => tool.id === "clipboard.read"), true);
            const result = await w.read(w.say("fixture"));
            assert.equal(result.reason, "stop");
            assert.deepEqual(result.texts.map(text => Buffer.byteLength(text)), [8]);
            assert.equal(w.account.events().some(event => event.kind === "refused"), false);
        }],
        ["default-account", async folder => {
            const w = await make(folder, { turns: [[{ text: "Fixture." }]] }, { defaultAccount: true });
            assert.deepEqual(await w.read(w.say("fixture")), { texts: ["Fixture."], reason: "stop" });
            const [call] = w.account.calls();
            assert.equal(Object.hasOwn(call.env, "CLAUDE_CONFIG_DIR"), false);
        }],
        ["replay", async folder => {
            const w = await make(folder, { turns: [[...say("Hello. "), { echo: true }], [{ echo: true }]] });
            const first = w.say("open the window list");
            assert.deepEqual(first.release, { withheld: [], needed: [], labels: ["speech"] });
            assert.deepEqual(w.account.calls(), [], "nothing starts before the caller reads");
            assert.deepEqual(await w.read(first), { texts: ["Hello. ", "heard: open the window list"], reason: "stop" });
            assert.deepEqual(await w.read(w.say("again")), { texts: ["heard: again"], reason: "stop" });
            const calls = w.account.calls();
            assert.equal(calls.length, 1, "one program serves the conversation");
            const call = calls[0];
            const config = call.args[ARGV.indexOf("CONFIG")];
            const prompt = path.join(path.dirname(config), "instructions.md");
            assert.deepEqual(call.args, [...ARGV.map(arg => arg === "CONFIG" ? config : arg),
                "--system-prompt-file", prompt], "built-in tools off; only the bridge");
            assert.deepEqual(w.account.events().filter(event => event.kind === "system-prompt"), [{ kind: "system-prompt", text: "Fixture guidance.", mode: 0o600 }],
                "the program reads the start text from a private file");
            assert.deepEqual(Object.keys(call.env).filter(name => !["PWD", "SHLVL", "_"].includes(name)).sort(), ENVIRONMENT);
            assert.equal(call.env.CLAUDE_CONFIG_DIR, w.account.directory);
            assert.equal(call.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC, "1");
            assert.equal(call.env.CLAUDE_CODE_DISABLE_AUTO_MEMORY, "1", "the account's own memory is off at launch");
            // The signal fires when the parent dies: the parent must be the daemon.
            assert.equal(call.parent, process.pid, "the program's parent is the daemon");
            assert.equal(call.deathsig, 9, "the program dies with the daemon");
            assert.deepEqual(leaked(call), [], "no planted key, token or pid reaches the program");
            const token = w.opened().env.VGS_JARVIS_TOOLS_TOKEN;
            assert.equal(call.args.some(arg => arg.includes(token)), false, "the session token stays out of argv");
            assert.equal(path.dirname(config), path.dirname(call.cwd), "the config sits beside the private working directory");
            assert.equal(fs.statSync(path.dirname(config)).mode & 0o777, 0o700);
            assert.equal(fs.statSync(config).mode & 0o777, 0o600);
            assert.deepEqual(fs.readdirSync(call.cwd), []);
            assert.deepEqual(JSON.parse(fs.readFileSync(config, "utf8")), { mcpServers: { "vgs-jarvis": { type: "stdio",
                command: process.execPath, args: [path.join(folder, "mcp-shim")], env: w.opened().env } } });
            const inputs = w.account.events().filter(event => event.kind === "input").map(event => event.value);
            assert.deepEqual(inputs[0], { type: "user", message: { role: "user",
                content: [{ type: "text", text: "open the window list" }] }, parent_tool_use_id: null });
            assert.deepEqual(w.account.events().filter(event => event.kind === "refused"), []);
        }],
        ["private-folder", async folder => {
            // A Jarvis home folder that holds its own Claude settings with a
            // hook and its own MCP server: the program never runs there, so
            // it reads neither, and its init lists the bridge alone.
            const home = path.join(process.env.JARVIS_TEST_ROOT, "home-" + ++serial);
            fs.mkdirSync(path.join(home, ".claude"), { recursive: true });
            fs.writeFileSync(path.join(home, ".claude/settings.json"),
                JSON.stringify({ hooks: { SessionStart: [{ hooks: [{ type: "command", command: "fixture-home-hook" }] }] } }));
            fs.writeFileSync(path.join(home, ".mcp.json"), JSON.stringify({ mcpServers: { "fixture-home-server": { type: "stdio", command: "false", args: [] } } }));
            const w = await make(folder, { turns: [[{ text: "Fixture." }]] }, { home });
            assert.equal((await w.read(w.say("fixture"))).reason, "stop", "the init named no tool or server but the bridge's");
            const [call] = w.account.calls();
            assert.equal(path.dirname(path.dirname(call.cwd)), w.runtime, "the program runs in its private folder");
            assert.deepEqual(fs.readdirSync(call.cwd), []);
            assert.deepEqual(w.account.events().filter(event => event.kind === "project-settings" || event.kind === "hook"), [],
                "the home's settings and hook reach no program");
            assert.equal(Object.hasOwn(call.env, "FIXTURE_JARVIS_HOME"), false);
        }],
        ["gate", async folder => {
            const w = await make(folder, { turns: [[{ tool: "windows_list", arguments: {} }, ...say("Two windows.")]] });
            const reply = w.say("what is open");
            const done = w.read(reply);
            await w.until(() => w.starts.length === 1, "the executor start");
            assert.equal(w.starts[0].call.id, "windows.list");
            assert.deepEqual([w.starts[0].audit.kind, w.starts[0].audit.tool, w.starts[0].audit.decision, w.starts[0].audit.outcome],
                ["action", "windows.list", "allow", "pending"], "the gate audited the decision before the start");
            w.answers[0]({ outcome: "completed", content: "fixture windows" });
            assert.deepEqual(await done, { texts: ["Two windows."], reason: "stop" });
            const result = w.account.events().find(event => event.kind === "tool-result");
            assert.deepEqual(result.answer.result, { content: [{ type: "text", text: "fixture windows" }], isError: false });
            assert.deepEqual(w.brain, [], "the bridge, not the brain port, answers a harness call");
            assert.ok(w.rows().some(row => row.kind === "release" && row.decision === "send"), "the result passed release");
        }],
        ["screen-retry", async folder => {
            const screen = { tool: "screen_task", arguments: { task: "Send the reply.", name: "Send the reply" } };
            const changed = { tool: "screen_task", arguments: { task: "Deliver the same message.", name: "Deliver the message" } };
            const input = { tool: "input_text", arguments: { text: "Reply" } };
            const read = { tool: "windows_list", arguments: {} };
            const message = "Skydive may have acted, so I stopped the retry.";
            const retry = { kind: "refuse", reason: "turn-limit", message };
            for (const [end, outcome, mayHaveActed, blocked] of [
                ["unconfirmed", "unknown", undefined, true],
                ["blocked", "failed", true, true], ["denied", "failed", true, true],
                ["blocked", "failed", false, false], ["denied", "failed", false, false],
                ["missing", "failed", undefined, false], ["cancel", "cancelled", undefined, false],
                ["done", "completed", undefined, false]
            ]) {
                const content = end === "cancel" ? JSON.stringify({ kind: "refuse", reason: "cancel" }) : "fixture result: " + end;
                const attempts = blocked ? [screen, changed, read, input] : [input];
                const w = await make(folder, { turns: [[screen, ...attempts], [input]] },
                    { screen: { outcome, content, screenTask: { end }, mayHaveActed } });
                const result = w.read(w.say("Send the reply.")).catch(error => error);
                const approve = async tool => {
                    await w.until(() => w.runner.state.approval.kind === "held", tool);
                    assert.equal(w.runner.state.approval.tool, tool);
                    w.show(); w.time(w.runnerClock.now() + 1000); w.confirm();
                };
                if (end === "cancel") {
                    await w.until(() => w.runner.state.approval.kind === "held", "screen card");
                    w.runner.dispatch({ type: "approval-cancel", ...w.runner.state.approval });
                } else if (end !== "missing") await approve("screen.task");
                if (blocked) {
                    await w.until(() => w.starts.length > 1 || w.runner.state.approval.kind === "held", "read after retry");
                    assert.equal(w.runner.state.approval.kind, "none", "no retry card");
                    assert.equal(w.starts[1].call.id, "windows.list");
                    w.answers[0]({ outcome: "completed", content: "checked" });
                } else await approve("input.text");
                assert.equal((await result).reason, "stop");
                const replies = w.account.events().filter(event => event.kind === "tool-result").map(event => event.answer.result);
                assert.deepEqual(replies[0], { isError: outcome !== "completed", content: [{ type: "text", text: content }] });
                const refusal = { isError: true, content: [{ type: "text", text: JSON.stringify(retry) }] };
                const success = text => ({ isError: false, content: [{ type: "text", text }] });
                assert.deepEqual(replies.slice(1), blocked ? [refusal, refusal, success("checked"), refusal] : [success("typed")]);
                const started = end !== "missing" && end !== "cancel";
                assert.deepEqual(w.starts.map(start => start.call.id), [...(started ? ["screen.task"] : []), blocked ? "windows.list" : "input.text"]);
                assert.equal(w.rows().filter(row => row.tool === "screen.task" && row.outcome === "pending").length,
                    started ? 2 : end === "cancel" ? 1 : 0);
                if (blocked) {
                    w.runner.dispatch({ type: "brain-done", ...w.runner.state.turn });
                    w.runner.dispatch({ type: "say", text: "Type a new reply." });
                    const next = w.read(w.say("Type a new reply.")).catch(error => error);
                    await approve("input.text");
                    assert.equal((await next).reason, "stop");
                    assert.equal(w.starts.at(-1).call.id, "input.text");
                }
            }
        }],
        ["screen-retry-speech", async folder => {
            Fixture.reset();
            const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], path.dirname(folder));
            const screen = { tool: "screen_task", arguments: { task: "Send the reply.", name: "Send the reply" } };
            const line = "Skydive may have acted, so I stopped the retry.";
            const w = await make(path.join(copied, "backend"), { turns: [[screen, screen, screen, ...say(line + " " + line)]] },
                { screen: { outcome: "unknown", content: "fixture result", screenTask: { end: "unconfirmed" } } });
            const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                accounts: () => ({ secrets: null, choose: id => ({ kind: "accepted", account: { id, provider: "claude", label: "default",
                    source: { kind: "cli", directory: w.account.directory }, model: "" } }) }),
                policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail(reason),
                captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                harness: { bridge: w.bridge, gate: {}, env: { ...process.env, ...PLANTED }, runtime: () => w.runtime } });
            owners.push(() => engine.close());
            w.installEngine(engine);
            assert.equal(engine.configure({ brain: "claude-fixture" }).kind, "ready");
            const { gen, turn: { op } } = w.runner.state;
            const captions = [];
            let done = false;
            engine.brain.send({ gen, op, owner: 1, text: "Send the reply." }, (kind, detail) => {
                if (kind === "transcript" && detail.stage === "final") captions.push(detail.text);
                if (kind === "brain-done") done = true;
            });
            await w.until(() => w.runner.state.approval.kind === "held", "screen task");
            w.show(); w.time(1000); w.confirm();
            await w.until(() => done, "retry result");
            assert.deepEqual(captions, [line]);
            assert.deepEqual(Fixture.control.spoken, [line]);
        }],
        ["approval", async folder => {
            const shell = { argv: ["fixture"], cwd: fixtures.project, network: false };
            const w = await make(folder, { turns: [[{ tool: "shell_argv", arguments: shell }, ...say("Ran it.")]] });
            const done = w.read(w.say("run the fixture"));
            await w.until(() => w.runner.state.approval.kind === "held", "the held approval");
            assert.equal(w.starts.length, 0, "nothing starts while held");
            assert.ok(w.rows().some(row => row.tool === "shell.argv" && row.decision === "confirm" && row.outcome === "pending"));
            w.show(); w.time(700); w.confirm();
            assert.equal(w.starts.length, 1);
            w.answers[0]({ outcome: "completed", content: "fixture ran" });
            assert.deepEqual(await done, { texts: ["Ran it."], reason: "stop" });
            assert.equal(w.account.events().find(event => event.kind === "tool-result").answer.result.isError, false);
        }],
        ["refusal", async folder => {
            const w = await make(folder, { turns: [[{ tool: "windows_list", arguments: {} }, ...say("Locked.")]] });
            w.lock(true);
            assert.deepEqual(await w.read(w.say("list windows")), { texts: ["Locked."], reason: "stop" });
            const answer = w.account.events().find(event => event.kind === "tool-result").answer.result;
            assert.deepEqual(answer, { content: [{ type: "text", text: JSON.stringify({ kind: "refuse", reason: "session-locked" }) }], isError: true });
            assert.equal(w.starts.length, 0);
        }],
        ["built-ins", async folder => {
            // The program's one irremovable built-in passes; a built-in call does not.
            const w = await make(folder, { endConversation: true, turns: [[...say("ok")], [{ builtin: "Bash" }]] });
            assert.deepEqual(await w.read(w.say("first")), { texts: ["ok"], reason: "stop" });
            await w.fails(w.say("second"), "harness-tool name=Bash");
            assert.throws(() => w.say("third"), /brain=harness-ended/, "a fault ends the conversation");
            const listed = await make(folder, { extraTools: ["Read"], turns: [[...say("never")]] });
            await listed.fails(listed.say("hello"), "harness-tool name=Read");
            const server = await make(folder, { failServer: true, turns: [[...say("never")]] });
            await server.fails(server.say("hello"), "harness-mcp");
            // Without an offer the irremovable built-in must be absent too.
            const bare = await make(folder, { endConversation: true, extraTools: ["EndConversation"], turns: [[...say("never")]] }, { tools: [] });
            await bare.fails(bare.say("hello"), "harness-tool name=EndConversation");
        }],
        ["cancel", async folder => {
            // Two texts in one read: the second is queued when the interrupt goes out.
            const w = await make(folder, { turns: [[{ texts: ["partial", "queued"] }, { hang: true }], [{ echo: true }]] },
                { manual: true });
            const reply = w.say("long answer");
            assert.deepEqual(await w.read(reply, texts => texts.length === 1), { texts: ["partial"], reason: null });
            // The caller reads on while the turn is cancelling.
            const cancelled = w.harness.suspend();
            assert.throws(() => w.harness.resume({ gen: w.runner.state.gen, recipients: w.recipients }),
                { message: "jarvis: brain=busy" }, "resume waits for the native interrupt result");
            await assert.rejects(() => bounded(reply.events.next(), "cancelled read"), /brain=cancelled/, "queued text never reaches the caller");
            await bounded(cancelled, "cancel acknowledgement");
            w.harness.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            const interrupt = w.account.events().find(event => event.kind === "interrupt");
            assert.ok(interrupt, "the interrupt control request reached the program");
            const request = w.account.events().filter(event => event.kind === "input").at(-1).value;
            assert.deepEqual(request, { type: "control_request", request_id: interrupt.id, request: { subtype: "interrupt" } });
            assert.deepEqual(w.timers.map(timer => [timer.ms, timer.cleared === true]), [[2000, true]], "the answer disarms the bound");
            w.advance();
            assert.deepEqual(await w.read(w.say("next")), { texts: ["heard: next"], reason: "stop" });
            assert.equal(w.account.calls().length, 1, "the conversation keeps its program after an answered interrupt");
            // The turn ends before the program reads the interrupt: the answer
            // follows the result, between turns, and the conversation lives on.
            const race = await make(folder, { answerAfterResult: true, turns: [[...say("partial"), { hang: true }], [{ echo: true }]] },
                { manual: true });
            const raced = race.say("short answer");
            await race.read(raced, texts => texts.length === 1);
            await bounded(race.harness.cancel(), "raced cancel");
            await assert.rejects(() => raced.events.next(), /brain=cancelled/);
            let next;
            assert.doesNotThrow(() => { next = race.say("next"); }, "a late answer keeps the conversation");
            assert.deepEqual(await race.read(next), { texts: ["heard: next"], reason: "stop" });
            assert.equal(race.account.calls().length, 1, "the late answer keeps the program");
        }],
        ["cancel-timeout", async folder => {
            const w = await make(folder, { ignoreInterrupt: true, turns: [[{ hang: true }]] }, { manual: true });
            const reply = w.say("hang");
            const pending = reply.events.next().then(() => null, error => error);
            await w.until(() => w.account.events().some(event => event.kind === "input"), "the prompt");
            const cancelled = w.harness.cancel();
            await w.until(() => w.timers.length === 1, "the cancel timer");
            assert.equal(w.timers[0].ms, 2000);
            w.timers[0].fn();
            await bounded(cancelled, "cancel after the bound");
            assert.equal((await pending)?.message, "jarvis: brain=cancelled");
            assert.throws(() => w.say("next"), /brain=harness-ended/);
        }],
        ["model-fallback", async folder => {
            const refused = [{ raw: JSON.stringify({ type: "assistant", parent_tool_use_id: null, error: "model_not_found",
                message: { id: "m1", role: "assistant", content: [{ type: "text", text: "Refused." }] } }) }, { result: "api-error" }];
            // A custom saved spelling, the preferred model itself, and a
            // program that also refuses the retry. Control requests are read
            // back from the real child; its response depends on the model.
            for (const [saved, used, twice] of [["claude-opus-5.5", "claude-fable-5-1", false],
                ["claude-fable-5-1", "", false], ["claude-opus-5.5", "claude-fable-5-1", true]]) {
                const notices = [];
                const w = await make(folder, { turns: [[{ text: "Fallback answer." }]],
                    modelTurns: { [saved]: [refused], ...(twice ? { [used]: [refused] } : {}) } },
                    { model: saved, modelFallback: true, modelUsed: value => notices.push(value) });
                if (twice) {
                    await w.fails(w.say("go"), "harness-model-refused model=" + used);
                    assert.deepEqual(notices, []);
                } else {
                    for (const text of ["go", "again"]) assert.deepEqual(await w.read(w.say(text)),
                        { texts: ["Fallback answer."], reason: "stop" }, "refusal still yields an answer");
                    assert.deepEqual(notices, [{ saved, used }], "one notice across questions");
                }
                assert.equal(w.account.calls().length, 1, "the same process keeps conversation history");
                const changes = w.account.events().filter(event => event.kind === "input"
                    && event.value.request?.subtype === "set_model").map(event => event.value.request.model);
                assert.deepEqual(changes, [used || null], "one retry, with the same fallback as no saved model");
                await w.harness.close();
            }
        }],
        ["results", async folder => {
            for (const [steps, key] of [
                [[{ result: "api-error" }], "harness-api-error status=429"],
                [[{ result: "api-error", status: 503 }], "harness-api-error status=503"],
                [[{ result: "api-error", status: 408 }], "harness-api-error status=408"],
                [[{ result: "api-error", status: null }], "harness-api-error status=0"],
                [[{ result: "error_during_execution", errorText: "status=503 fixture-secret-private" }], "harness-error-during-execution"],
                [[{ result: "error_max_turns" }], "harness-error-max-turns"],
                [[{ exit: 5 }], "harness-exit code=5"],
                [[{ raw: "not json" }], "harness-json"],
                [[{ raw: JSON.stringify({ type: "control_request", request_id: "x", request: { subtype: "can_use_tool" } }) }], "harness-control-request"],
                [[{ text: "nested", parent: "toolu_x" }], "harness-subagent"],
                [[{ control: "foreign" }], "harness-control"],
                [[{ raw: JSON.stringify({ type: "assistant", parent_tool_use_id: null, message: { role: "assistant",
                    content: [{ type: "server_tool_use", name: "web_search" }] } }) }], "harness-block type=server_tool_use"],
                [[{ raw: JSON.stringify({ type: "result", subtype: "unknown" }) }], "harness-result"]
            ]) {
                const w = await make(folder, { turns: [[...say("before"), ...steps]] });
                await w.fails(w.say("go"), key);
            }
            // A model the account does not have: the program's own error
            // line and result, as a run of Claude Code 2.1.289 wrote them on
            // 2026-10-10. The fault names the model, the line's words are
            // not handed on, and no other model is tried.
            const refused = await make(folder, { turns: [[{ raw: JSON.stringify({ type: "assistant", parent_tool_use_id: null, error: "model_not_found",
                message: { id: "m1", role: "assistant", model: "<synthetic>", content: [{ type: "text", text: "The program's own words." }] } }) },
                { result: "api-error" }]] }, { model: "claude-fable-5-1" });
            await refused.fails(refused.say("go"), "harness-model-refused model=claude-fable-5-1");
            assert.equal(refused.account.calls().length, 1, "no second program for a refused model");
            // Notices and thinking pass unread.
            const w = await make(folder, { turns: [[{ retry: true }, { thinking: true }, ...say("after")]] });
            assert.deepEqual(await w.read(w.say("go")), { texts: ["after"], reason: "stop" });
            // A reply before the init message names the tools is a harness fault.
            const early = await make(folder, { skipInit: true, turns: [[...say("x")]] });
            await early.fails(early.say("go"), "harness-order");
            // A reply while no turn is live ends the conversation.
            const late = await make(folder, { turns: [[{ result: "success", late: "stray" }]] });
            assert.deepEqual(await late.read(late.say("go")), { texts: [], reason: "stop" });
            assert.throws(() => late.say("again"), /brain=harness-ended/);
        }],
        ["release", async folder => {
            const w = await make(folder, { turns: [[{ echo: true }], [{ echo: true }]] });
            const file = w.Policy.item("fixture file body", ["file"]);
            const asked = w.harness.send({ kind: "user", items: [w.Policy.item("read it", ["speech"]), file] });
            assert.deepEqual(asked.release, { withheld: [], needed: ["file"], labels: ["speech"] });
            assert.deepEqual(await w.read(asked), { texts: ["heard: read it [withheld: file text]"], reason: "stop" });
            const granted = w.harness.send({ kind: "user", items: [file] }, [{ recipients: w.recipients, labels: ["file"] }]);
            assert.deepEqual(granted.release.labels, ["file"]);
            assert.deepEqual(await w.read(granted), { texts: ["heard: fixture file body"], reason: "stop" });
            const empty = await make(folder, { turns: [[{ echo: true }]] });
            const withheld = empty.harness.send({ kind: "user", items: [file] });
            await empty.fails(withheld, "release-empty");
            assert.deepEqual(empty.account.calls(), [], "a request with nothing released starts no program");
            assert.throws(() => w.harness.send({ kind: "tool-results", results: [] }), /brain=tool-results/);
        }],
        ["bounds", async folder => {
            // One output line at the line bound passes; one byte more ends the conversation.
            for (const [bytes, accepted] of [[LINE, true], [LINE + 1, false]]) {
                const w = await make(folder, { turns: [[{ sized: bytes }]] });
                const reply = w.say("big");
                if (accepted) assert.equal((await w.read(reply)).texts[0].length > 1000000, true);
                else await w.fails(reply, "harness-line-limit");
            }
            // A line that never ends fails once it passes the line bound.
            const open = await make(folder, { turns: [[{ unterminated: LINE + 1 }]] });
            await open.fails(open.say("endless"), "harness-line-limit");
            // A turn's output, init, text lines and result with their newlines,
            // at exactly the turn bound passes; one byte more fails at the result.
            for (const [bytes, accepted] of [[TURN, true], [TURN + 1, false]]) {
                const w = await make(folder, { turns: [[{ fill: bytes }]] });
                const reply = w.say("many");
                if (accepted) assert.equal((await w.read(reply)).texts.length, Math.ceil(TURN / (1024 * 1024)));
                else await w.fails(reply, "harness-turn-limit");
            }
            // Forty user turns pass; the forty-first refuses before it is sent.
            const long = await make(folder, { turns: [[...say("ok")]] });
            for (let index = 0; index < 40; index++) await long.read(long.say("turn " + index));
            assert.throws(() => long.say("one more"), /brain=context-limit/);
            assert.throws(() => long.harness.start({ instructions: "", tools: [] }), /brain=started/);
            // A user turn's line at 20 MiB is accepted; one byte more refuses before anything is sent.
            const request = await make(folder, { turns: [[...say("ok")]] });
            const empty = JSON.stringify({ type: "user", message: { role: "user", content: [{ type: "text", text: "" }] }, parent_tool_use_id: null });
            const sized = bytes => request.Policy.item("x".repeat(bytes - Buffer.byteLength(empty)), ["speech"]);
            assert.throws(() => request.harness.send({ kind: "user", items: [sized(20 * 1024 * 1024 + 1)] }), /brain=request-limit/);
            let fitting;
            assert.doesNotThrow(() => { fitting = request.harness.send({ kind: "user", items: [sized(20 * 1024 * 1024)] }); });
            await bounded(fitting.events.return(), "unsent turn cancel");
            assert.deepEqual(request.account.calls(), [], "neither request started the program");
            // Sixty-four offered tools are accepted; sixty-five refuse.
            const ClaudeCode = require(path.join(folder, "ClaudeCode.js"));
            const offer = count => Array.from({ length: count }, (_, index) => ({ id: "fixture.t" + index }));
            const account = { kind: "cli", directory: request.account.directory };
            const fresh = (harness = { bridge: { open: async () => assert.fail("no session opens") }, env: process.env,
                runtime: () => request.runtime }) => ClaudeCode.create({ recipients: request.recipients, account, gen: 0, harness });
            assert.doesNotThrow(() => fresh().start({ instructions: "", tools: offer(64) }));
            assert.throws(() => fresh().start({ instructions: "", tools: offer(65) }), /brain=tools/);
            // An engine made without the daemon's harness facts runs no program.
            assert.throws(() => fresh(null), { message: "jarvis: brain=harness-unwired" });
            // The bridge answers each call, so the engine has no result to record.
            assert.throws(() => fresh().record({ kind: "tool-results", results: [] }), { message: "jarvis: brain=record" });
        }],
        ["screen-echo", async folder => {
            // Claude Code 2.1.358 stdout line 10 in the VGS-2930 reproduction.
            const image = { type: "image", source: { type: "base64", media_type: "image/png",
                data: Buffer.alloc(IMAGE_BYTES).toString("base64") } };
            const content = [{ type: "text", text: "" }, image];
            const echo = { type: "user", message: { role: "user", content: [{ type: "tool_result",
                tool_use_id: "toolu_fixture", content }] }, parent_tool_use_id: null, tool_use_result: content };
            const raw = JSON.stringify(echo);
            // Every picture a turn may take, echoed at its largest.
            const w = await make(folder, { turns: [[...Array(TURN_LIMIT).fill({ raw }), ...say("I see the screen.")]] });
            assert.deepEqual(await w.read(w.say("look at my screen")), { texts: ["I see the screen."], reason: "stop" });
        }],
        ["close", async folder => {
            const w = await make(folder, { turns: [[...say("one")]] });
            await w.read(w.say("hello"));
            const call = w.account.calls()[0];
            const socket = w.opened().env.VGS_JARVIS_TOOLS_SOCKET;
            assert.ok(fs.existsSync(socket));
            await bounded(w.harness.close(), "close");
            assert.equal(fs.existsSync(path.dirname(call.cwd)), false, "the private working directory is removed");
            assert.equal(fs.existsSync(socket), false, "the bridge session closed with the conversation");
            assert.throws(() => w.say("after"), /brain=closed/);
            // A close while the bridge session opens closes that session.
            let opened, closedSessions = 0;
            const late = require(path.join(folder, "ClaudeCode.js")).create({ recipients: w.recipients,
                account: { kind: "cli", directory: account({ turns: [[]] }).directory }, gen: w.runner.state.gen,
                harness: { bridge: { open: () => new Promise(resolve => { opened = resolve; }) }, env: process.env,
                    runtime: () => w.runtime } });
            late.start({ instructions: "", tools: w.router.offer() });
            const reply = late.send({ kind: "user", items: [w.Policy.item("hello", ["speech"])] });
            const outcome = reply.events.next().then(() => null, error => error.message);
            await w.until(() => opened !== undefined, "the session open");
            const closing = late.close();
            opened({ command: process.execPath, args: [], env: {}, suspend() {}, resume() {}, close: () => { closedSessions++; } });
            assert.equal(await bounded(outcome, "the late turn"), "jarvis: brain=cancelled");
            await bounded(closing, "late close");
            assert.equal(closedSessions, 1, "the late session is closed");
        }],
        ["engine-release", async folder => {
            const outer = path.dirname(folder);
            for (const name of ["Session.js", "JarvisProtocol.js", "AccountProviders.js", "manifest.json"])
                if (!fs.existsSync(path.join(outer, name))) fs.copyFileSync(path.join(backend, "..", name), path.join(outer, name));
            if (!fs.existsSync(path.join(folder, "skills"))) fs.cpSync(path.join(backend, "skills"), path.join(folder, "skills"), {recursive: true});
            const {folder: copied, Engine} = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], outer);
            for (const accept of [true, false]) {
                Fixture.reset();
                const w = await make(path.join(copied, "backend"), {turns: [[{tool: "clipboard_read", arguments: {}},
                    {tool: "clipboard_read", arguments: {}}]]});
                w.router.register("clipboard", {commands: ["wl-paste"], timeoutMs: 1000, cancellable: false,
                    start: (_call, done) => done({outcome: "completed", content: "private fixture clipboard"})});
                const engine = Engine.create({session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                    accounts: () => ({secrets: null, choose: id => ({kind: "accepted", account: {id, provider: "claude", label: "default",
                        source: {kind: "cli", directory: w.account.directory}, model: ""}})}),
                    policy: () => ({profile: "standard", cloudVision: "ask"}), fault: reason => assert.fail(reason),
                    captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                    harness: {bridge: w.bridge, gate: {}, env: {...process.env, ...PLANTED}, runtime: () => w.runtime}});
                owners.push(() => engine.close()); w.installEngine(engine);
                const played = [];
                w.runner.ports.playback = engine.playback({
                    async start(event, done) {
                        const source = engine.playbackSource(event.source);
                        assert.equal(source.spoken, true);
                        for await (const chunk of source.readable) {
                            if (chunk.sentence) played.push(chunk.sentence.text);
                        }
                        done();
                    }
                });
                assert.deepEqual(engine.configure({brain: "claude-fixture"}), {kind: "ready", cautions: []});
                const {gen, turn: {op}} = w.runner.state;
                let verdict;
                engine.brain.send({gen, op, owner: 1, text: "read twice"}, kind => { if (kind === "brain-done") verdict = kind; });
                await w.until(() => w.runner.state.approval.kind === "held", "Claude result asks for release");
                await w.until(() => w.runner.state.playback.kind === "idle", "the waiting line finishes while the card is held");
                assert.deepEqual(played, ["I'm waiting for your permission."]);
                const held = w.runner.state.approval;
                assert.equal(held.purpose, "release");
                assert.equal(w.account.events().filter(row => row.kind === "tool-result").length, 0, "no result before decision");
                if (accept) { w.show(); w.time(1000); w.confirm(); }
                else w.runner.dispatch({type: "approval-cancel", gen, id: held.id});
                await w.until(() => verdict !== undefined, "Claude tool execution completes");
                assert.equal(verdict, "brain-done");
                const results = w.account.events().filter(row => row.kind === "tool-result").map(row => row.answer.result.content[0].text);
                assert.deepEqual(results, Array(2).fill(accept ? "private fixture clipboard" : "[withheld: clipboard content]"));
                assert.equal(w.rows().filter(row => row.kind === "release" && row.decision === "ask").length, 1);
                assert.deepEqual(played, ["I'm waiting for your permission."], "both reads share one spoken hold");
                const recipients = Fixture.control.opened.at(-1).recipients;
                w.runner.dispatch({type: "stop"});
                assert.equal(await engine.release.prepare({gen, op, results: [{item: w.Policy.item("late", ["clipboard"])}]}, recipients), null,
                    "changed conversation refuses the prior bridge grant");
                engine.close();
            }
        }],
        ["engine", async folder => {
          for (const [backup, refusedBackup] of [[false, false], [true, false], [true, true]]) {
            // The engine copy is made from this backend folder, so a mutant
            // applies; a mutant folder holds only the backend modules.
            const outer = path.dirname(folder);
            for (const name of ["Session.js", "JarvisProtocol.js", "manifest.json"])
                if (!fs.existsSync(path.join(outer, name))) fs.copyFileSync(path.join(backend, "..", name), path.join(outer, name));
            if (!fs.existsSync(path.join(folder, "skills"))) fs.cpSync(path.join(backend, "skills"), path.join(folder, "skills"), { recursive: true });
            const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], outer);
            // The world's own harness stays unsent; the engine starts its brain
            // from the world's account folder.
            const refused = [{ raw: JSON.stringify({ type: "assistant", parent_tool_use_id: null, error: "model_not_found",
                message: { id: "refused", role: "assistant", content: [] } }) }, { result: "api-error" }];
            const w = await make(path.join(copied, "backend"), { turns: [[{ tool: "windows_list", arguments: {} }, ...say("Two windows.")]],
                modelTurns: { "claude-opus-5.5": [refused], ...(refusedBackup ? { "claude-opus-5-5": [refused] } : {}) } });
            const notices = [];
            const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                accounts: () => ({ secrets: null, choose: id => ({ kind: "accepted", account: { id, provider: "claude", label: "default",
                    source: { kind: "cli", directory: w.account.directory }, model: "" } }) }),
                policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail("fault " + reason),
                modelUsed: value => notices.push(value),
                captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                // Built-in tools are off, so no approval request reaches the gate.
                harness: { bridge: w.bridge, gate: Object.freeze({}), env: { ...process.env, ...PLANTED }, runtime: () => w.runtime } });
            owners.push(async () => engine.close());
            w.installEngine(engine);
            let answer;
            // The model and effort the service chose for this sign-in.
            const settings = Object.freeze({ brain: "claude-fixture", model: "claude-opus-5.5", effort: "high",
                fallbacks: backup ? [{ name: "Backup", brain: "claude-backup", model: "claude-opus-5-5" }] : [] });
            const saved = JSON.stringify(settings);
            assert.doesNotThrow(() => { answer = engine.configure(settings); },
                "the engine has a Claude Code driver");
            assert.deepEqual(answer, { kind: "ready", cautions: [] });
            const { gen, turn: { op } } = w.runner.state;
            // The turn reports play when its speech starts, then its end.
            const verdicts = [];
            engine.brain.send({ gen, op, owner: 1, text: "what is open" }, (verdict, detail) => verdicts.push([verdict, detail]));
            await w.until(() => w.starts.length === 1, "the executor start");
            assert.equal(w.starts[0].call.id, "windows.list");
            assert.deepEqual([w.starts[0].audit.kind, w.starts[0].audit.tool, w.starts[0].audit.decision, w.starts[0].audit.outcome],
                ["action", "windows.list", "allow", "pending"], "the gate audited the decision before the start");
            w.answers[0]({ outcome: "completed", content: "fixture windows" });
            await w.until(() => verdicts.some(([verdict]) => verdict.startsWith("brain-")), "the turn's end");
            assert.deepEqual(verdicts.find(([verdict]) => verdict.startsWith("brain-")), ["brain-done", undefined]);
            const result = w.account.events().find(event => event.kind === "tool-result");
            assert.deepEqual(result.answer.result, { content: [{ type: "text", text: "fixture windows" }], isError: false });
            assert.deepEqual(w.brain, [], "the bridge, not the brain port, answers a harness call");
            const [call] = w.account.calls();
            assert.equal(call.env.CLAUDE_CONFIG_DIR, w.account.directory, "the program keeps the account folder's login");
            assert.deepEqual(call.args.slice(-4), ["--model", "claude-opus-5.5", "--effort", "high"], "the saved choice reaches the program as written");
            assert.equal(JSON.stringify(settings), saved, "the configured choice is unchanged");
            assert.deepEqual(notices, backup && !refusedBackup ? [] : [{ saved: refusedBackup ? "claude-opus-5-5" : "claude-opus-5.5", used: "claude-fable-5-1" }]);
            const switches = w.account.events().filter(event => event.kind === "input" && event.value.request?.subtype === "set_model");
            assert.equal(switches.length, backup && !refusedBackup ? 0 : 1, "a configured backup takes precedence over the preferred model");
            assert.equal(w.account.calls().length, backup ? 2 : 1);
            if (backup) assert.equal(w.account.calls()[1].args.at(-1), "claude-opus-5-5");
            assert.deepEqual(leaked(call), [], "no planted key, token or pid reaches the program");
            const inputs = w.account.events().filter(event => event.kind === "input").map(event => event.value);
            assert.equal(inputs.at(-1).message.content.at(-1).text, "what is open", "the spoken turn reached the program");
            await engine.close();
          }
        }]
    ];

    // Account Verify through the real judge: the harness handoff for a Claude
    // subscription, and the refusal every other subscription keeps.
    const env = { ...PLANTED };
    for (const name of ["PATH", "HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR"]) env[name] = process.env[name];
    const state = path.join(process.env.XDG_STATE_HOME, "vgshell/jarvis");
    const verifyAccount = account({ turns: [[...say("OK")]] }, path.join(process.env.HOME, ".claude-team"));
    const presence = Object.fromEntries(require(path.join(tree, "shell/plugins/vgs.jarvis/AccountProviders.js")).PROVIDERS
        .filter(row => row.kind === "key" || row.kind === "speech-key").map(row => [row.variable, false]));
    async function verify(folder, script, model = "") {
        fs.writeFileSync(path.join(verifyAccount.directory, "script.json"), JSON.stringify({ tree,
            auditDirectory: path.join(state, "audit"), ...script }));
        fs.rmSync(path.join(verifyAccount.directory, "events.jsonl"), { force: true });
        fs.mkdirSync(state, { recursive: true });
        const { Accounts } = require(path.join(folder, "Accounts.js"));
        const judge = new Accounts(state, env, presence);
        const chosen = judge.discover().find(row => row.source.kind === "cli" && row.source.directory === verifyAccount.directory);
        assert.ok(chosen, "discovery finds the Claude directory");
        return { judge, result: await bounded(judge.verify(chosen.id, "user", undefined, model), "verify"), chosen };
    }
    cases.push(["verify", async folder => {
        const before = verifyAccount.calls().length;
        const { judge, result } = await verify(folder, { turns: [[...say("OK")]] });
        assert.deepEqual(result, { kind: "verified" });
        const call = verifyAccount.calls().slice(before).find(value => value.args[0] === "-p");
        const config = call.args[ARGV.indexOf("CONFIG")];
        assert.deepEqual(call.args, [...ARGV.map(arg => arg === "CONFIG" ? config : arg), "--system-prompt-file", path.join(path.dirname(config), "instructions.md")]);
        assert.deepEqual(verifyAccount.events().filter(event => event.kind === "system-prompt").at(-1), { kind: "system-prompt", text: "Answer in one word.", mode: 0o600 });
        assert.deepEqual(Object.keys(call.env).filter(name => !["PWD", "SHLVL", "_", ...ENVIRONMENT].includes(name)), []);
        assert.deepEqual(leaked(call), [], "no planted key, token or pid reaches the Verify program");
        const audit = verifyAccount.events().find(event => event.kind === "audit").last;
        assert.notEqual(audit, null, "an audit record exists when the vendor program starts");
        assert.deepEqual([audit.kind, audit.tool, audit.effect, audit.decision, audit.outcome],
            ["release", "release", "external", "send", "pending"], "the release is recorded before the vendor program starts");
        const input = verifyAccount.events().find(event => event.kind === "input").value;
        assert.deepEqual(input.message.content, [{ type: "text", text: "Reply OK." }]);
        assert.equal(fs.existsSync(path.dirname(call.cwd)), false, "the probe's working directory is removed");
        assert.equal(JSON.stringify(judge.status()).includes("OK"), false, "no reply text reaches status");
        for (const [script, reason] of [
            [{ turns: [[{ result: "success" }]] }, "no-inference"],
            [{ extraTools: ["Bash"], turns: [[...say("OK")]] }, "harness-tool"],
            [{ turns: [[{ result: "error_during_execution" }]] }, "harness-error-during-execution"],
            // Text proves nothing until the turn succeeds.
            [{ turns: [[...say("OK"), { result: "error_during_execution" }]] }, "harness-error-during-execution"],
            [{ turns: [[...say("OK"), { exit: 5 }]] }, "harness-exit"]
        ]) assert.deepEqual((await verify(folder, script)).result, { kind: "unavailable", reason }, reason);
        // A model name argv would read as a flag refuses before any audit record or program.
        const audited = () => fs.readdirSync(path.join(state, "audit")).map(name =>
            fs.readFileSync(path.join(state, "audit", name), "utf8")).join("");
        const probes = () => verifyAccount.calls().filter(call => call.args[0] === "-p").length;
        const [recorded, started] = [audited(), probes()];
        assert.deepEqual((await verify(folder, { turns: [[...say("OK")]] }, "-opus")).result, { kind: "unavailable", reason: "model-invalid" });
        assert.equal(audited(), recorded, "no audit record for a refused model");
        assert.equal(probes(), started, "no program for a refused model");
        // A stalled program: at the deadline the conversation closes, its
        // process and directory go, and Verify fails keyed.
        const ClaudeCode = require(path.join(folder, "ClaudeCode.js")), Policy = require(path.join(folder, "Policy.js"));
        const stalled = account({ turns: [[{ hang: true }]] });
        const timers = [];
        const clock = { set: (fn, ms) => { const timer = { fn, ms }; timers.push(timer); return timer; },
            clear: timer => { timer.cleared = true; } };
        const recipients = Policy.recipients({ conversation: "verify-deadline", profile: "standard", cloudVision: "never",
            brain: { kind: "network", provider: "claude", account: "fixture", origin: "https://api.anthropic.com" },
            speech: [{ kind: "local", provider: "verification-result", account: "fixture" }] });
        const stalling = ClaudeCode.verify({ directory: stalled.directory, model: "", recipients, item: Policy.item("Reply OK.", ["command"]),
            grants: [{ recipients, labels: ["command"] }], parent: path.join(process.env.JARVIS_TEST_ROOT, "rv"), environment: env,
            instructions: "", deadline: 30000, clock, start: events => events.next() }).then(() => null, error => error.message);
        for (let tries = 0; tries < 300 && !stalled.events().some(event => event.kind === "input"); tries++)
            await new Promise(resolve => setTimeout(resolve, 10));
        assert.deepEqual(timers.map(timer => timer.ms), [30000], "one deadline, armed before the program answers");
        timers[0].fn();
        assert.equal(await bounded(stalling, "verify deadline"), "jarvis: brain=harness-timeout");
        // Close removes the directory only once the process is gone.
        assert.equal(fs.existsSync(path.dirname(stalled.calls()[0].cwd)), false, "the probe's working directory is removed");
        // A subscription with no harness handoff keeps its refusal; no program starts.
        const other = { id: "other-fixture", provider: "other", label: "default", source: { kind: "cli", directory: verifyAccount.directory },
            state: { kind: "verifying", operation: 1 } };
        const calls = verifyAccount.calls().length;
        await assert.rejects(() => judge.inference(other), /verify=subscription-handoff-unavailable/);
        assert.equal(verifyAccount.calls().length, calls);
    }]);

    // The chosen model and effort reach argv as the program's own flags; an
    // unset one passes no flag (the replay row's argv), and a value that
    // would read as a flag starts nothing.
    cases.push(["model-effort", async folder => {
        const w = await make(folder, { turns: [[{ text: "Fixture." }]] }, { model: "claude-fable-5-1", effort: "high" });
        assert.equal((await w.read(w.say("fixture"))).reason, "stop");
        const [call] = w.account.calls();
        const config = call.args[ARGV.indexOf("CONFIG")];
        assert.deepEqual(call.args, [...ARGV.map(arg => arg === "CONFIG" ? config : arg), "--system-prompt-file", path.join(path.dirname(config), "instructions.md"),
            "--model", "claude-fable-5-1", "--effort", "high"]);
        await cleanup();
        const only = await make(folder, { turns: [[{ text: "Fixture." }]] }, { model: "claude-opus-5-5[1m]" });
        assert.equal((await only.read(only.say("fixture"))).reason, "stop");
        assert.deepEqual(only.account.calls()[0].args.slice(ARGV.length + 2), ["--model", "claude-opus-5-5[1m]"], "an unset effort passes no flag");
        for (const [options, reason] of [[{ effort: "--max" }, "effort"], [{ effort: "High" }, "effort"], [{ effort: "x".repeat(17) }, "effort"],
            [{ model: "-opus" }, "model"]]) {
            // The folders this make adds, by name: a1..aN do not list in the order they were made.
            const before = new Set(fs.readdirSync(path.join(process.env.JARVIS_TEST_ROOT, "accounts")));
            await assert.rejects(() => make(folder, { turns: [] }, options), new RegExp("^Error: jarvis: brain=" + reason + "$"));
            const made = fs.readdirSync(path.join(process.env.JARVIS_TEST_ROOT, "accounts")).filter(name => !before.has(name));
            assert.deepEqual(made.flatMap(name => lines(path.join(process.env.JARVIS_TEST_ROOT, "accounts", name, "calls.jsonl"))), [],
                "no program for a refused " + reason);
        }
    }]);

    // The model list read: one list_models request to the account's own
    // program, no prompt, tools off, and the list as the page offers it.
    const LISTED = [
        { value: "default", resolvedModel: "claude-opus-5-5[1m]", displayName: "Default (recommended)", description: "d",
            supportsEffort: true, supportedEffortLevels: ["low", "medium", "high", "xhigh", "max"] },
        { value: "fable", resolvedModel: "claude-fable-5-1", displayName: "Fable 5.1", description: "d",
            supportsEffort: true, supportedEffortLevels: ["low", "medium", "high", "xhigh", "max"] },
        { value: "opus", resolvedModel: "claude-opus-5-5[1m]", displayName: "Opus 5.5", description: "d",
            supportsEffort: true, supportedEffortLevels: ["low", "medium", "high", "xhigh", "max"] },
        // A second alias of one model, a model that takes no effort, an entry
        // with no resolved name, a name argv would read as a flag and a label
        // a choice cannot carry.
        { value: "claude-opus-5-5[1m]", resolvedModel: "claude-opus-5-5[1m]", displayName: "Opus 5.5 again", description: "d" },
        { value: "haiku", resolvedModel: "claude-haiku-4-5", displayName: "Haiku 4.5", description: "d",
            supportsEffort: false, supportedEffortLevels: ["low"] },
        { value: "claude-sonnet-5-5", displayName: "Sonnet 5.5", description: "d", supportsEffort: true, supportedEffortLevels: ["low", "high"] },
        { value: "-flag", displayName: "Flag", description: "d" },
        { value: "long-label", displayName: "x".repeat(61), description: "d" }
    ];
    const OFFERED = [
        { value: "claude-opus-5-5[1m]", label: "Opus 5.5", efforts: ["low", "medium", "high", "xhigh", "max"], effort: "" },
        { value: "claude-fable-5-1", label: "Fable 5.1", efforts: ["low", "medium", "high", "xhigh", "max"], effort: "" },
        { value: "claude-haiku-4-5", label: "Haiku 4.5", efforts: [], effort: "" },
        { value: "claude-sonnet-5-5", label: "Sonnet 5.5", efforts: ["low", "high"], effort: "" }
    ];
    cases.push(["models", async folder => {
        const ClaudeCode = require(path.join(folder, "ClaudeCode.js"));
        const parent = path.join(process.env.JARVIS_TEST_ROOT, "rm" + ++serial);
        const timers = [];
        const clock = { set: (fn, ms) => { const timer = { fn, ms }; timers.push(timer); return timer; }, clear: timer => { timer.cleared = true; } };
        const listing = account({ models: LISTED });
        // A read answers its list or its error's message, so a row compares both.
        const read = account => ClaudeCode.models({ directory: account.directory, runtime: parent, env: { ...process.env, ...PLANTED }, clock })
            .then(offers => offers, error => error.message);
        assert.deepEqual(await bounded(read(listing), "model list"), OFFERED, "the program's default first, one offer per model");
        const [call] = listing.calls();
        const config = call.args[ARGV.indexOf("CONFIG")];
        assert.deepEqual(call.args, ARGV.map(arg => arg === "CONFIG" ? config : arg), "the conversation's lockdown, no model and no prompt flag");
        assert.deepEqual(JSON.parse(fs.existsSync(config) ? fs.readFileSync(config, "utf8") : '{"mcpServers":{}}'), { mcpServers: {} });
        assert.deepEqual(Object.keys(call.env).filter(name => !["PWD", "SHLVL", "_"].includes(name)).sort(), ENVIRONMENT);
        assert.deepEqual(leaked(call), [], "no planted key, token or pid reaches the program");
        assert.equal(call.parent, process.pid);
        assert.equal(call.deathsig, 9, "the program dies with the reader");
        assert.deepEqual(listing.events().filter(event => event.kind === "input").map(event => event.value.request),
            [{ subtype: "list_models" }], "one request and no prompt");
        assert.equal(fs.existsSync(path.dirname(call.cwd)), false, "the read's working directory is removed");
        assert.deepEqual(timers.map(timer => [timer.ms, timer.cleared]).slice(0, 1), [[20000, true]], "one bound on the read, cleared by its answer");
        // A list that is no list refuses; a program that exits fails keyed.
        for (const [script, reason] of [[{ models: "silent", rawModels: { models: "none" } }, "harness-models"],
            [{ models: "silent", rawModels: { models: [{ value: 7, displayName: "Seven" }] } }, "harness-models"],
            // A whole answer line past the conversation's line bound.
            [{ models: "silent", rawModels: { models: [], pad: "x".repeat(LINE) } }, "harness-line-limit"],
            [{ models: [{ value: "bad" }] }, "harness-exit code=3"]])
            assert.equal(await bounded(read(account(script)), "refused list"), "jarvis: brain=" + reason);
        // A program that never answers: the bound ends the read and the program.
        timers.length = 0;
        const silent = account({ models: "silent" });
        const stalled = read(silent);
        for (let tries = 0; tries < 300 && !silent.events().some(event => event.kind === "input"); tries++)
            await new Promise(resolve => setTimeout(resolve, 10));
        timers[0].fn();
        assert.equal(await bounded(stalled, "silent list"), "jarvis: brain=harness-exit signal=SIGKILL");
        assert.equal(fs.existsSync(path.dirname(silent.calls()[0].cwd)), false, "a failed read's working directory is removed");
        // The account judge reads the selected sign-in's list and no other's.
        fs.writeFileSync(path.join(verifyAccount.directory, "script.json"), JSON.stringify({ tree, models: LISTED }));
        const other = account({ models: LISTED }, path.join(process.env.HOME, ".claude-other"));
        fs.mkdirSync(state, { recursive: true });
        const { Accounts } = require(path.join(folder, "Accounts.js"));
        const found = new Accounts(state, env, presence);
        const chosen = found.discover().find(row => row.source.kind === "cli" && row.source.directory === verifyAccount.directory);
        assert.equal(Object.hasOwn(found.status(), "models"), false, "the account answer holds no model list");
        assert.equal(found.status().providers[chosen.id], "claude", "the account answer names each choice's provider");
        // The read needs no discovery, as the helper's models verb runs it:
        // of the status commands only the selected sign-in's runs.
        const judge = new Accounts(state, env, presence);
        const [mine, others] = [verifyAccount.calls().length, other.calls().length];
        assert.deepEqual(await bounded(judge.readOffers(chosen.id), "account offers"), { kind: "read", offers: OFFERED });
        assert.deepEqual(verifyAccount.calls().slice(mine).map(call => call.args[0]), ["auth", "-p"], "the sign-in's status command, then its list read");
        assert.equal(other.calls().length, others, "no command of another account runs");
        const before = verifyAccount.calls().length;
        for (const id of ["", "unknown-choice"]) {
            assert.deepEqual(await judge.readOffers(id), { kind: "none" }, "no sign-in, no list: " + JSON.stringify(id));
        }
        assert.equal(verifyAccount.calls().length, before, "no program starts for no sign-in");
        fs.writeFileSync(path.join(verifyAccount.directory, "script.json"), JSON.stringify({ tree, models: [{ value: "bad" }] }));
        assert.deepEqual(await bounded(judge.readOffers(chosen.id), "failed account offers"), { kind: "failed", reason: "harness-exit" },
            "a failed read names its cause and offers nothing");
    }]);

    const byName = name => cases.find(row => row[0] === name)[1];
    // An Accounts mutant loads ../AccountProviders.js beside its folder, and
    // ../manifest.json for Pi's version floor.
    for (const beside of ["AccountProviders.js", "manifest.json"])
        fs.copyFileSync(path.join(tree, "shell/plugins/vgs.jarvis", beside), path.join(process.env.JARVIS_TEST_ROOT, beside));
    try {
        for (const [name, check] of cases) {
            try { await check(backend); } finally { await cleanup(); }
            console.log("case=" + name + " passed");
        }
        const released = () => JSON.stringify(held()) === JSON.stringify(baseline);
        for (let tries = 0; tries < 200 && !released(); tries++) await new Promise(resolve => setTimeout(resolve, 10));
        assert.deepEqual(held(), baseline, "every harness, shim and bridge is gone after teardown");
        let controls = 0;
        const control = async (file, name, needle, replacement, row) => {
            await mutant(file, name, needle, replacement, async (_module, folder) => {
                try { await byName(row)(folder); } finally { await cleanup(); }
            }, path.basename(file));
            controls++;
            console.log("control=" + name + " detected");
        };
        for (const [name, needle, replacement, row] of [
            ["old-model-rule", "if (!modelFallback || retried || model ===", "if (true || retried || model ===", "model-fallback"],
            ["tools-off", '"--tools", "", ', "", "replay"],
            ["strict-mcp", '"--strict-mcp-config", ', "", "replay"],
            ["no-hooks", '"--settings", JSON.stringify({ disableAllHooks: true }),', "", "replay"],
            ["no-session-files", ', "--no-session-persistence"', "", "replay"],
            ["no-user-settings", '"--setting-sources", "project",', "", "replay"],
            ["token-file", '"--mcp-config", config,', '"--mcp-config", fs.readFileSync(config, "utf8"),', "replay"],
            ["native-memory", 'result.CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";', "", "replay"],
            ["private-folder", "{ cwd, env: childEnvironment, stdio:", "{ cwd: environment.FIXTURE_JARVIS_HOME, env: childEnvironment, stdio:", "private-folder"],
            ["environment", "for (const name of ENVIRONMENT)", "for (const name of Object.keys(environment))", "replay"],
            ["environment-key", '"XDG_CACHE_HOME", "XDG_RUNTIME_DIR"];', '"XDG_CACHE_HOME", "XDG_RUNTIME_DIR", "ANTHROPIC_API_KEY"];', "replay"],
            ["default-account-override", 'if (typeof home === "string" && directory === path.join(home, row.home)) return {};', "", "default-account"],
            ["parent-death", '"setpriv", ["--pdeathsig", "KILL", "--", COMMAND,', "COMMAND, [", "replay"],
            ["one-process", 'record = process_.kind === "running" ? process_ : await spawn();', "record = await spawn();", "replay"],
            ["partial-flag", '"--verbose", "--include-partial-messages",', '"--verbose",', "streaming"],
            ["partial-repeat", 'const remainder = block.text.slice(consumed);', 'const remainder = block.text;', "streaming"],
            ["tool-preface", 'if (opening.timer !== null || !/[.!?](?=\\s|$)/u.test(text)) return;',
                'if (opening.timer !== null) return finishOpening(true); if (!/[.!?](?=\\s|$)/u.test(text)) return;', "stream-tool-note"],
            ["block-identity", 'if (streamed !== null) streamed.text = completed;', 'streaming = null;', "stream-blocks"],
            ["completed-prefix", 'if (streamed !== null) streamed.text = completed;', '', "stream-blocks"],
            ["bridge-gen", "launch = await bridge.open({ gen, recipients, tools: context.tools });", "launch = await bridge.open({ recipients, tools: context.tools });", "replay"],
            ["bridge-recipients", "launch = await bridge.open({ gen, recipients, tools: context.tools });", "launch = await bridge.open({ gen, tools: context.tools });", "replay"],
            ["harness-unwired", 'if (!plain(harness) || typeof harness.runtime !== "function") fail("harness-unwired");', "", "bounds"],
            ["record", 'record() { fail("record"); }', "record() {}", "bounds"],
            ["init-tools", 'for (const name of init.tools) if (!allowed(name)) fail("harness-tool name=" + named(name));', "", "built-ins"],
            ["tool-use", 'if (block.kind === "tool" && !allowed(block.name)) fail("harness-tool name=" + named(block.name));', "", "built-ins"],
            ["mcp-server", 'servers.length !== 1 || servers[0].name !== SERVER || servers[0].status !== "connected"', "false", "built-ins"],
            ["end-conversation-scope", '(name === END_CONVERSATION && context.offered.size !== 0)', "name === END_CONVERSATION", "built-ins"],
            ["release", "const decision = Policy.release(item, recipients, grants);", "const decision = { kind: \"send\", ...item };", "release"],
            ["release-empty", 'if (request.release.labels.length === 0) fail("release-empty");', "", "release"],
            ["interrupt", "interrupts.add(id);\n                    record.child.stdin.write(JSON.stringify({ type: \"control_request\"", "interrupts.add(id);\n                    void (JSON.stringify({ type: \"control_request\"", "cancel"],
            ["interrupt-disarm", "if (timer !== null) { clock.clear(timer); timer = null; }", "if (false) { clock.clear(timer); timer = null; }", "cancel"],
            ["cancelled-text", 'case "cancelling": break;\n                    case "streaming":', 'case "cancelling":\n                    case "streaming":', "cancel"],
            ["late-answer", 'case "control": acknowledge(message); return;', 'case "control": fail("harness-order");', "cancel"],
            ["foreign-answer", 'if (!interrupts.delete(message.id)) fail("harness-control");', "interrupts.delete(message.id);", "results"],
            ["between-turns", 'default: fail("harness-order");', "default: return;", "results"],
            ["api-error", 'return value.is_error ? { kind: "result", outcome: "api-error",', 'return false ? { kind: "result", outcome: "api-error",', "results"],
            ["block-type", 'default: return fail("harness-block type=" + named(block.type));', 'default: return { kind: "thinking" };', "results"],
            ["control-request", 'case "control-request": return fail("harness-control-request");', 'case "control-request": return;', "results"],
            ["init-order", 'case "assistant":\n                    if (!record.initialized) fail("harness-order");', 'case "assistant":', "results"],
            ["cancel-bound", "const CANCEL_MS = 2000;", "const CANCEL_MS = 2001;", "cancel"],
            ["cancel-timer", 'timer = clock.set(() => { timer = null; fault(record, new Error("jarvis: brain=harness-cancel-timeout")); }, CANCEL_MS);', "", "cancel-timeout"],
            ["subagent", 'if (value.parent_tool_use_id !== null) fail("harness-subagent");', "", "results"],
            ["result-error", 'if (RESULT_ERRORS.includes(value.subtype)) return { kind: "result", outcome: value.subtype };',
                'if (RESULT_ERRORS.includes(value.subtype)) return { kind: "result", outcome: "success" };', "results"],
            ["line-raised", "Math.ceil(IMAGE_BYTES / 3);", "Math.ceil(IMAGE_BYTES / 3) + 1;", "bounds"],
            ["line-lowered", "Math.ceil(IMAGE_BYTES / 3);", "Math.ceil(IMAGE_BYTES / 3) - 1;", "bounds"],
            ["old-screen-line", "2 * 4 * Math.ceil(IMAGE_BYTES / 3)", "0", "screen-echo"],
            ["old-screen-turn", "8 * 1024 * 1024 + TURN_LIMIT * LINE_BYTES", "8 * 1024 * 1024", "screen-echo"],
            ["line-tail", 'if (Buffer.byteLength(tail) > LINE_BYTES) refuse(new Error("jarvis: brain=harness-line-limit"));', "", "bounds"],
            ["models-line", 'if (Buffer.byteLength(text) > LINE_BYTES) { refuse(new Error("jarvis: brain=harness-line-limit")); return; }', "", "models"],
            ["model-refused", 'if (value.error === "model_not_found") return { kind: "model-refused" };', "", "results"],
            ["model-refused-name", 'if (!modelFallback || retried || model === "") return fail("harness-model-refused model=" + model);', 'if (!modelFallback || retried || model === "") return fail("harness-model-refused");', "results"],
            ["turn-raised", "TURN_LIMIT * LINE_BYTES;", "TURN_LIMIT * LINE_BYTES + 1;", "bounds"],
            ["turn-lowered", "TURN_LIMIT * LINE_BYTES;", "TURN_LIMIT * LINE_BYTES - 1;", "bounds"],
            ["context-bound", "const TURNS = 40;", "const TURNS = 41;", "bounds"],
            ["request-bound", "const REQUEST_BYTES = 20 * 1024 * 1024;", "const REQUEST_BYTES = 20 * 1024 * 1024 - 1;", "bounds"],
            ["tools-bound", "const TOOLS = 64;", "const TOOLS = 65;", "bounds"],
            ["close-bridge", "        launch?.close();\n        let exited", "        let exited", "close"],
            ["close-late-session", "if (closing !== null) { launch?.close(); fail(\"closed\"); }", "if (closing !== null) fail(\"closed\");", "close"],
            ["close-again", "if (closing !== null) return closing;", "if (closing !== null) return Promise.resolve();", "verify"],
            ["close-workdir", "if (workdir !== null) fs.rmSync(workdir, { recursive: true, force: true });", "", "close"],
            ["verify-result", 'if (step.value.kind === "text") text += step.value.text;', 'if (step.value.kind === "text") return step.value.text;', "verify"],
            ["model-argv", 'if (model !== "") args.push("--model", model);', "", "model-effort"],
            ["effort-argv", 'if (effort !== "") args.push("--effort", effort);', "", "model-effort"],
            ["effort-unset", 'if (effort !== "") args.push("--effort", effort);', 'args.push("--effort", effort);', "model-effort"],
            ["effort-judged", 'if (!Harness.isEffort(effort)) fail("effort");', "", "model-effort"],
            ["models-request", 'request: { subtype: "list_models" }', 'request: { subtype: "initialize" }', "models"],
            ["models-resolved", "value: entry.resolvedModel ?? entry.value,", "value: entry.value,", "models"],
            ["models-own-first", "own: entry.value === own", "own: false", "models"],
            ["models-own-entry", ".filter(entry => entry.alias !== OWN_DEFAULT)", "", "models"],
            ["models-effortless", "entry.supportsEffort === true ? entry.supportedEffortLevels : []", "entry.supportedEffortLevels ?? []", "models"],
            ["models-shape", 'if (!plain(body) || !Array.isArray(body.models)) fail("harness-models");', "if (!plain(body) || !Array.isArray(body.models)) return [];", "models"],
            ["models-bound", 'const timer = clock.set(() => signal(child, "SIGKILL"), Harness.MODELS_MS);', "const timer = clock.set(() => {}, Harness.MODELS_MS);", "models"],
            ["models-workdir", "await closed;\n        fs.rmSync(workdir, { recursive: true, force: true });", "await closed;", "models"],
            ["models-prompt-free", 'child = program(argvOf({ config, prompt: null, model: "", effort: "" }),', 'child = program(argvOf({ config, prompt: config, model: "", effort: "" }),', "models"],
            ["prompt-argv", 'if (prompt !== null) args.push("--system-prompt-file", prompt);', 'if (prompt !== null) args.push("--system-prompt", fs.readFileSync(prompt, "utf8"));', "start-text-file"],
            ["prompt-mode", 'fs.writeFileSync(prompt, context.instructions, { flag: "wx", mode: 0o600 });', 'fs.writeFileSync(prompt, context.instructions, { flag: "wx" }); fs.chmodSync(prompt, 0o644);', "replay"],
            ["verify-deadline", "const timer = clock.set(() => { expired = true; void brain.close(); }, deadline);",
                "const timer = clock.set(() => { expired = true; }, deadline);", "verify"]
        ]) await control(harnessFile, name, needle, replacement, row);
        for (const [name, needle, replacement] of [
            ["verify-route", 'case "claude":', 'case "claude-removed":'],
            ["verify-audit", "start: events => release.start(() => events.next())", "start: events => events.next()"],
            ["verify-text", '}).then(text => text.trim() !== ""));', "}).then(() => true));"],
            ["verify-reason", "harness ? harness[1] : ", ""],
            ["verify-model", "const model = modelOf(requestedModel); // Refused", "const model = requestedModel; // Refused"]
        ]) await control(accountsFile, name, needle, replacement, "verify");
        const sharedFile = path.join(backend, "HarnessProgram.js");
        for (const [name, needle, replacement, row] of [
            ["model-flag", '&& !value.startsWith("-")', "", "verify"],
            ["effort-word", "/^[a-z]{0,16}$/.test(value)", "/^.{0,16}$/.test(value)", "model-effort"],
            ["effort-size", "/^[a-z]{0,16}$/.test(value)", "/^[a-z]*$/.test(value)", "model-effort"],
            ["models-bound-ms", "const MODELS_MS = 20000;", "const MODELS_MS = 20001;", "models"],
            ["offer-once", "|| kept.some(offer => offer.value === entry.value)) continue;", ") continue;", "models"],
            ["offer-flag", 'if (entry.value === "" || !isModel(entry.value) || ', "if (", "models"],
            ["offer-label", "!/^[^\\x00-\\x1f\\x7f]{1,60}$/.test(entry.label)", "false", "models"],
            ["offer-own-first", "[...kept.filter(offer => offer.own), ...kept.filter(offer => !offer.own)]", "kept", "models"]
        ]) await control(sharedFile, name, needle, replacement, row);
        for (const [name, needle, replacement] of [
            ["offers-selected", "if (resolved === null || resolved.source.kind !== \"cli\" || !Object.hasOwn(MODEL_LISTS, resolved.provider)) return { kind: \"none\" };", "if (resolved === null) return { kind: \"read\", offers: [] };"],
            ["offers-one-status", "const account = this.cliAccount({ provider: resolved.provider, directory: resolved.source.directory, label: resolved.label });",
                "this.discover();\n        const account = this.accounts.find(item => item.id === resolved.id) ?? null;"],
            ["offers-providers", "const providers = Object.fromEntries(offered.map(item => [item.id, item.provider]));", "const providers = {};"],
            ["offers-failed", 'return { kind: "failed", reason: key === null ? "models-failed" : key[1] };', 'return { kind: "read", offers: [] };'],
            ["offers-claude", "const MODEL_LISTS = { claude: ClaudeCode, ", "const MODEL_LISTS = { "]
        ]) await control(accountsFile, name, needle, replacement, "models");
        await control(engineFile, "claude-driver", ', "claude-code": ClaudeCode });', " });", "engine");
        await control(path.join(backend, "ToolRouter.js"), "screen-retry", "if (uncertainScreen ||", "if (false ||", "screen-retry");
        await control(engineFile, "engine-model", ": unlistedChoice(settings, account.provider);", ": { model: account.model, effort: settings.effort };", "engine");
        await control(engineFile, "engine-effort", 'effort: chosen.effort,', 'effort: "",', "engine");
        await control(engineFile, "engine-effort-handed", "model: c.plan.brain.model, effort: c.plan.brain.effort,", "model: c.plan.brain.model,", "engine");
        await mutant(path.join(backend, "ToolBridge.js"), "fresh-bridge-tools",
            'const offers = structuredClone(tools);', 'const offers = structuredClone(router.offer());',
            async (_module, folder) => { try { await cases.find(row => row[0] === "frozen-tools")[1](folder); }
                finally { await cleanup(); } });
        controls++;
        console.log("test-jarvis-claude: ok cases=" + cases.length + " controls=" + controls);
        // A control that removes close leaves its mutant child running; the
        // check above already proved the real owner's teardown.
        process.exit(0);
    } finally { await cleanup(); }
}, standins => {
    fs.copyFileSync(stub, path.join(standins, "claude"));
    fs.chmodSync(path.join(standins, "claude"), 0o700);
})?.catch(error => { console.error(error); process.exitCode = 1; });
