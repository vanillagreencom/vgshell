#!/usr/bin/env node
// The Codex harness end to end in J09: the real Session reducer, SessionRunner,
// ToolRouter, Policy, Denied, Audit, ToolBridge with the real mcp-shim,
// HarnessGate and CodexHarness, against fixtures/jarvis-codex/codex-stub.js as
// the vendor program. The stub is built from the codex-cli 0.160.0 schema
// excerpt and replays the sanitized recording beside it; every message the
// harness writes is checked against the excerpt. No vendor program, login,
// account or network is used. Mutants edit disposable plugin copies.
"use strict";
const { assert, fs, path, tree, world, seed } = require("./fixtures/jarvis/policy.js");
const Check = require("./fixtures/schema-check.js");
const excerpt = require("./fixtures/jarvis-codex/app-server.schema.json");
const { load } = require("../bin/lib/qml-library.js");
const Fixture = require("./fixtures/jarvis/engine.js");
const { clock, turn } = require("./fixtures/jarvis/playback.js");
const { jarvisHome } = require("./fixtures/jarvis/home.js");
const cp = require("node:child_process");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
const SCHEMAS = { "initialize": "InitializeParams", "config/read": "ConfigReadParams", "thread/start": "ThreadStartParams",
    "experimentalFeature/list": "ExperimentalFeatureListParams", "turn/start": "TurnStartParams",
    "turn/interrupt": "TurnInterruptParams" };
const ANSWERS = { "item/fileChange/requestApproval": "FileChangeRequestApprovalResponse",
    "item/commandExecution/requestApproval": "CommandExecutionRequestApprovalResponse",
    "item/permissions/requestApproval": "PermissionsRequestApprovalResponse",
    "mcpServer/elicitation/request": "McpServerElicitationRequestResponse" };

world(async () => {
    const Session = load(path.join(plugin, "Session.js"));
    const fixtures = seed();
    const state = process.env.XDG_STATE_HOME;
    fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis-codex/recorded.ndjson"), path.join(state, "codex-recorded.ndjson"));
    const account = path.join(process.env.HOME, ".codex");
    fs.mkdirSync(account);
    const env = { PATH: process.env.PATH, HOME: process.env.HOME, XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME,
        XDG_STATE_HOME: state, XDG_DATA_HOME: process.env.XDG_DATA_HOME, XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR,
        OPENAI_API_KEY: "fixture-secret-private", VGSHELL_RUNNER_PID: "1" };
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
        for (const name of ["codex-log", "codex-calls"]) fs.rmSync(path.join(state, name), { force: true });
        fs.writeFileSync(path.join(state, "codex-scenario.json"), JSON.stringify(value));
    }
    // The latest program start; a login status check or a catalog read is not one.
    const program = () => read("codex-calls").filter(call => call.args.includes("app-server")).at(-1);
    const received = method => read("codex-log").filter(row => row.direction === "in" && row.message.method === method).map(row => row.message);
    // The answer the harness wrote to the stub's server request of this method.
    function answered(method) {
        const log = read("codex-log");
        const asked = log.filter(row => row.direction === "out" && row.message.method === method).map(row => row.message.id);
        return log.filter(row => row.direction === "in" && row.message.method === undefined && asked.includes(row.message.id))
            .map(row => row.message);
    }
    function validWrites() {
        for (const { direction, message } of read("codex-log")) {
            if (direction !== "in") continue;
            if (message.method !== undefined) {
                assert.deepEqual(Check.errors(excerpt, message.id === undefined ? "JSONRPCNotification" : "JSONRPCRequest", message), [], message.method);
                if (SCHEMAS[message.method]) assert.deepEqual(Check.errors(excerpt, SCHEMAS[message.method], message.params), [], message.method);
            } else assert.deepEqual(Check.errors(excerpt, message.error ? "JSONRPCError" : "JSONRPCResponse", message), [], "answer");
        }
        const log = read("codex-log");
        for (const row of log.filter(row => row.direction === "out" && ANSWERS[row.message.method])) {
            const answer = log.find(entry => entry.direction === "in" && entry.message.method === undefined && entry.message.id === row.message.id);
            if (answer?.message.result) assert.deepEqual(Check.errors(excerpt, ANSWERS[row.message.method], answer.message.result), [], row.message.method);
        }
    }

    /** One daemon-side world loaded from a plugin folder. */
    function make(folder = plugin, options = {}) {
        const need = name => require(path.join(folder, "backend", name));
        const Router = need("ToolRouter.js"), Bridge = need("ToolBridge.js"), Audit = need("Audit.js"), Gate = need("HarnessGate.js");
        const Policy = need("Policy.js"), Denied = need("Denied.js"), Harness = need("CodexHarness.js");
        const { SessionRunner, unavailable } = need("session-runner.js");
        const root = path.join(process.env.JARVIS_TEST_ROOT, "c" + ++serial);
        fs.mkdirSync(root);
        let at = 0, transcript;
        const starts = [], brainResults = [], harnessRequests = [], harnessStarts = [];
        const audit = Audit.create({ state: path.join(root, "state"), now: () => Date.UTC(2026, 9, 2) });
        const rows = () => { const file = path.join(root, "state/audit/2026-10-02.jsonl");
            return fs.existsSync(file) ? fs.readFileSync(file, "utf8").trim().split("\n").map(line => JSON.parse(line)) : []; };
        const ports = { ...unavailable(), transcript() {},
            capture: { open: (e, done) => done(), close: (e, done) => done(), collect: (e, done) => { transcript = done; } },
            // No audio in this world. A dispatched engine acknowledgement
            // must complete its playback effect, not hit unavailable().
            playback: { start: (e, done) => done(), flush: (e, done) => done() },
            brain: { send() {}, cancel: (e, done) => done(), close() {} } };
        let engine = null;
        const runnerClock = { now: () => at, set: () => ({}), clear() {} };
        const runner = new SessionRunner(Session, ports, runnerClock, s => engine?.observe(s));
        let bridge = null, gate = null;
        const router = Router.create({ session: Session, state: () => runner.state, dispatch: e => runner.dispatch(e),
            context: () => ({ profile: options.profile ?? "standard", locked: false, denied: Denied.create(fixtures.roots) }),
            audit, result: value => gate.deliver(value) || bridge.deliver(value) || brainResults.push(value) });
        Object.assign(ports, router.ports);
        router.register("windows", { commands: ["hyprctl"], timeoutMs: 1000, cancellable: false,
            start: (call, done) => starts.push({ call, done }) });
        const owner = Gate.create({ router, state: () => runner.state });
        gate = { ...owner, ask(gen, proposal, port) {
            harnessRequests.push(proposal);
            return owner.ask(gen, proposal, port);
        } };
        router.register("harness", { ...gate.executor, start(call, done) {
            harnessStarts.push(call);
            gate.executor.start(call, done);
        } });
        const runtime = path.join(process.env.XDG_RUNTIME_DIR, "r" + serial.toString(36));
        bridge = Bridge.create({ router, state: () => runner.state, audit,
            release: { prepare: (value, recipients) => engine === null ? Promise.resolve([]) : engine.release.prepare(value, recipients) },
            answered: (value, tool) => engine?.brain.bridged(value, tool),
            sent: (value, labels) => engine?.brain.retained(value, labels), directory: runtime });
        runner.dispatch({ type: "snapshot", locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
        runner.dispatch({ type: "indicator", gen: runner.state.gen, shown: true, bar: "gone" });
        runner.dispatch({ type: "talk-down" });
        transcript("final", "fixture user");
        const recipients = Policy.recipients({ conversation: "codex-" + serial, profile: "standard", cloudVision: "ask",
            brain: { kind: "network", provider: "codex", account: "fixture", origin: "https://chatgpt.com" },
            speech: [{ kind: "local", provider: "fixture-speech", account: "" }] });
        const brain = Harness.create({ model: options.model ?? "", effort: options.effort ?? "", recipients, account: { kind: "cli", directory: account },
            gen: runner.state.gen, harness: { bridge, gate, env, runtime: () => runtime, clock: options.clock } });
        brain.start({ instructions: "Be brief.", tools: router.offer() });
        owners.push(() => { brain.close(); bridge.close(); gate.close(); audit.close(); });
        const installEngine = value => {
            engine = value;
            engine.observe(runner.state);
            ports.release = engine.release;
            const action = router.ports.approval;
            ports.approval = { show: e => { if (e.purpose === "action") action.show(e); },
                end: e => e.purpose === "release" ? engine.release.ended(e) : action.end(e),
                refused: e => e.purpose === "release" ? engine.release.refused(e) : action.refused(e) };
        };
        return { installEngine, runnerClock, Policy, Harness, Gate, runner, router, gate, bridge, brain, rows, starts, harnessRequests, harnessStarts, runtime, recipients, root, audit,
            time: value => { at = value; },
            show: () => runner.dispatch({ type: "shown", gen: runner.state.gen, op: runner.state.approval.op, id: runner.state.approval.id }),
            confirm: () => runner.dispatch({ type: "confirm", gen: runner.state.gen, id: runner.state.approval.id,
                digest: runner.state.approval.digest, source: "key" }),
            say: (text, labels = ["speech"]) => brain.send({ kind: "user", items: [Policy.item(text, labels)] }) };
    }
    // A turn crosses the stub's pipes; a lost answer fails its case.
    async function drain(reply) {
        const events = [];
        let timer;
        const limit = new Promise((resolve, reject) => {
            timer = setTimeout(() => reject(new assert.AssertionError({ message: "turn timeout" })), 8000);
        });
        const read = (async () => { for await (const event of reply.events) events.push(event); })();
        try { await Promise.race([read, limit]); } finally { clearTimeout(timer); }
        return events;
    }
    const delta = text => ({ notify: "item/agentMessage/delta", params: { threadId: "$THREAD", turnId: "$TURN", itemId: "m1", delta: text } });
    const fileItem = (method, changes, status) => ({ notify: method, params: { threadId: "$THREAD", turnId: "$TURN",
        [method === "item/started" ? "startedAtMs" : "completedAtMs"]: 1, item: { type: "fileChange", id: "call_patch", changes, status } } });
    const approval = (method, extra = {}) => ({ request: method, params: { threadId: "$THREAD", turnId: "$TURN",
        itemId: "call_patch", startedAtMs: 1, ...extra } });
    const added = file => [{ path: file, kind: { type: "add" }, diff: "+fixture\n" }];
    const newFile = path.join(fixtures.project, "new");
    const existing = path.join(fixtures.project, "existing+ space");
    fs.renameSync(path.join(fixtures.project, "existing"), existing);

    const CASES = {
        async suspendResume(folder) {
            scenario({ turns: [[delta("First."), { complete: "completed" }], [delta("Second."), { complete: "completed" }]] });
            const w = make(folder);
            assert.deepEqual(await drain(w.say("remember this")), [{ kind: "text", text: "First." }, { kind: "done", reason: "stop" }]);
            const child = program();
            await w.brain.suspend();
            assert.throws(() => w.say("while closed"), { message: "jarvis: brain=codex-suspended" });
            w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            assert.deepEqual(await drain(w.say("continue")), [{ kind: "text", text: "Second." }, { kind: "done", reason: "stop" }]);
            assert.deepEqual(program(), child, "resume keeps the same native child and private working folder");
            assert.equal(received("thread/start").length, 1, "resume keeps the exact native thread");
            assert.deepEqual(received("turn/start").map(message => message.params.input[0].text), ["remember this", "continue"]);
            validWrites();
        },
        async completedText(folder) {
            const complete = { notify: "item/completed", params: { threadId: "$THREAD", turnId: "$TURN", completedAtMs: 1,
                item: { type: "agentMessage", id: "m1", text: "Fixture.", phase: null, memoryCitation: null, delivery: null, questions: null } } };
            for (const [steps, lengths] of [[[complete, complete], [8]], [[delta(""), complete], [8]],
                [[delta("Fixture."), complete], [8]], [[delta("Fixt"), complete, complete], [4, 4]]]) {
                scenario({ turns: [[...steps, { complete: "completed" }]] });
                const w = make(folder);
                const events = await drain(w.say("fixture"));
                assert.deepEqual(events.map(event => event.kind), [...lengths.map(() => "text"), "done"]);
                assert.deepEqual(events.filter(event => event.kind === "text").map(event => Buffer.byteLength(event.text)), lengths);
                assert.equal(events.at(-1).reason, "stop");
                await w.brain.close();
            }
        },
        // A message Codex marks as commentary narrates its next action: it
        // speaks as one step once whole, never as the answer (VGS-2861).
        async commentaryStep(folder) {
            const message = (method, id, text, phase) => ({ notify: method, params: { threadId: "$THREAD", turnId: "$TURN",
                [method === "item/started" ? "startedAtMs" : "completedAtMs"]: 1,
                item: { type: "agentMessage", id, text, phase, memoryCitation: null, delivery: null, questions: null } } });
            const said = (id, text) => ({ notify: "item/agentMessage/delta", params: { threadId: "$THREAD", turnId: "$TURN", itemId: id, delta: text } });
            scenario({ turns: [[message("item/started", "c1", "", "commentary"), said("c1", "I'll load the <guidance> "),
                said("c1", "first."), message("item/completed", "c1", "I'll load the <guidance> first.", "commentary"),
                message("item/started", "f1", "", "final_answer"), said("f1", "Four."),
                message("item/completed", "f1", "Four.", "final_answer"), { complete: "completed" }]] });
            const w = make(folder);
            assert.deepEqual(await drain(w.say("what is two plus two")), [{ kind: "text", text: "<step>I'll load the  guidance  first.</step>" },
                { kind: "text", text: "Four." }, { kind: "done", reason: "stop" }]);
            await w.brain.close();
        },
        async completionConflict(folder) {
            scenario({ turns: [[delta("Wrong."), { notify: "item/completed", params: {
                threadId: "$THREAD", turnId: "$TURN", completedAtMs: 1,
                item: { type: "agentMessage", id: "m1", text: "Fixture.", phase: null } } }, { complete: "completed" }]] });
            const w = make(folder);
            await assert.rejects(() => drain(w.say("fixture")), error => error.code === "message-text");
        },
        // The handshake's lockdown, the scrubbed program environment and a streamed turn.
        async turn(folder) {
            scenario({ servers: { userfs: { command: "fixture-server", env: { TOKEN: "fixture-secret-private" } } },
                turns: [[delta("Hel"), delta("lo."), { complete: "completed" }]] });
            const w = make(folder);
            const events = await drain(w.say("hi"));
            assert.deepEqual(events, [{ kind: "text", text: "Hel" }, { kind: "text", text: "lo." }, { kind: "done", reason: "stop" }]);
            const [catalogRead, call] = read("codex-calls");
            assert.deepEqual([catalogRead.args, catalogRead.env.CODEX_HOME, catalogRead.cwd], [["debug", "models"], account, call.cwd],
                "the account's own program prints its catalog first");
            const [flag, override, ...rest] = call.args;
            assert.deepEqual([flag, rest], ["-c", ["app-server", "--listen", "stdio://"]]);
            const file = JSON.parse(/^model_catalog_json=(".*")$/.exec(override)[1]);
            assert.equal(path.dirname(file), call.cwd, "the written catalog stays in the private folder");
            assert.deepEqual(JSON.parse(fs.readFileSync(file, "utf8")), { models: [{ slug: "gpt-6.1-sol", display_name: "GPT-6.1-Sol",
                shell_type: "unified_exec", apply_patch_tool_type: "freeform", supports_search_tool: true,
                tool_mode: null, multi_agent_version: null, experimental_supported_tools: [] }] },
                "the catalog's tools are cleared, its search route and access programs left out, the rest kept");
            assert.equal(call.env.CODEX_HOME, account, "the account's own directory");
            for (const name of ["OPENAI_API_KEY", "VGSHELL_RUNNER_PID", "VGS_JARVIS_TOOLS_TOKEN"])
                for (const child of [catalogRead, call]) assert.equal(Object.hasOwn(child.env, name), false, name + " stays out of " + child.args.join(" "));
            assert.equal(path.dirname(call.cwd), w.runtime, "a private working directory");
            const [start] = received("thread/start");
            const servers = start.params.config.mcp_servers;
            assert.deepEqual(Object.keys(servers).sort(), ["userfs", "vgs_jarvis"]);
            assert.deepEqual(servers.userfs, { enabled: false }, "the user's own server is switched off");
            assert.equal(servers.vgs_jarvis.env.VGS_JARVIS_TOOLS_SOCKET, path.join(w.runtime, "tools.sock"));
            assert.match(servers.vgs_jarvis.env.VGS_JARVIS_TOOLS_TOKEN, /^[0-9a-f]{64}$/);
            assert.equal(JSON.stringify(call.args).includes(servers.vgs_jarvis.env.VGS_JARVIS_TOOLS_TOKEN), false);
            assert.equal(start.params.config.features.shell_tool, false);
            assert.deepEqual([start.params.approvalPolicy, start.params.approvalsReviewer, start.params.sandbox, start.params.ephemeral],
                ["untrusted", "user", "read-only", true]);
            const featureReads = received("experimentalFeature/list");
            const [firstTurn] = received("turn/start");
            assert.deepEqual(featureReads.map(read => read.params), [{ limit: 500 }, { limit: 500, threadId: firstTurn.params.threadId }]);
            assert.ok(featureReads[0].id < start.id && start.id < featureReads[1].id && featureReads[1].id < firstTurn.id,
                "the harness reads process flags before thread start and verifies the thread before the first turn");
            assert.deepEqual(received("turn/start").map(m => m.params.input[0].text), ["hi"]);
            validWrites();
        },
        // A Jarvis home folder whose .codex/config.toml names an MCP server
        // reaches no thread: the program and its thread run in the private
        // folder, whose configuration is the one read, and Codex's own
        // memory stays off.
        async home(folder) {
            const home = path.join(process.env.JARVIS_TEST_ROOT, "home-" + ++serial);
            fs.mkdirSync(path.join(home, ".codex"), { recursive: true });
            fs.writeFileSync(path.join(home, ".codex/config.toml"), "[mcp_servers.home_server]\ncommand = \"false\"\n");
            env.FIXTURE_JARVIS_HOME = home;
            try {
                scenario({ turns: [[delta("Ok."), { complete: "completed" }]] });
                const w = make(folder);
                assert.deepEqual(await drain(w.say("hi")), [{ kind: "text", text: "Ok." }, { kind: "done", reason: "stop" }]);
                const call = program();
                const [config] = received("config/read"), [start] = received("thread/start");
                assert.deepEqual([call.cwd, config.params.cwd, start.params.cwd].map(file => path.dirname(file)), [w.runtime, w.runtime, w.runtime],
                    "the program, its configuration read and its thread stay in the private folder");
                assert.deepEqual(Object.keys(start.params.config.mcp_servers), ["vgs_jarvis"], "the home's server is neither read nor named");
                assert.equal(start.params.config.features.memories, false, "Codex's own memory is off for the thread");
                assert.equal(Object.hasOwn(call.env, "FIXTURE_JARVIS_HOME"), false);
            } finally { delete env.FIXTURE_JARVIS_HOME; }
        },
        // Only released content reaches the program; a file needs a grant.
        async release(folder) {
            scenario({ turns: [[{ complete: "completed" }]] });
            const w = make(folder);
            const reply = w.brain.send({ kind: "user", items: [w.Policy.item("spoken", ["speech"]), w.Policy.item("secret notes", ["file"])] });
            assert.deepEqual([...reply.release.labels], ["speech"]);
            assert.deepEqual([...reply.release.needed], ["file"]);
            await drain(reply);
            const [turn] = received("turn/start");
            assert.equal(turn.params.input[0].text, "spoken\n\n[withheld: file text]");
            const empty = make(folder);
            await assert.rejects(drain(empty.say("only a file", ["file"])), { message: "jarvis: brain=codex-release-empty" });
        },
        // An allowed file change: the gate audits it before the program is told to proceed.
        async allowed(folder) {
            scenario({ turns: [[fileItem("item/started", added(newFile), "inProgress"), approval("item/fileChange/requestApproval"),
                fileItem("item/completed", added(newFile), "completed"), delta("Done."), { complete: "completed" }]] });
            const w = make(folder);
            await drain(w.say("make a file"));
            assert.deepEqual(answered("item/fileChange/requestApproval").map(m => m.result), [{ decision: "accept" }]);
            const actions = w.rows().filter(row => row.kind === "action");
            assert.deepEqual(actions.map(row => [row.tool, row.decision, row.outcome]),
                [["harness.files", "allow", "pending"], ["harness.files", "allow", "completed"]]);
            validWrites();
        },
        // An overwrite is held for physical confirmation; the program waits.
        async held(folder) {
            const changes = [{ path: existing, kind: { type: "update", move_path: null }, diff: "-a\n+b\n" }];
            scenario({ turns: [[fileItem("item/started", changes, "inProgress"), approval("item/fileChange/requestApproval"),
                fileItem("item/completed", changes, "completed"), { complete: "completed" }]] });
            const w = make(folder);
            const done = drain(w.say("edit it"));
            // An assertion below may leave this turn unread; its own failure is not the finding.
            done.catch(() => {});
            await until(() => w.runner.state.approval.kind === "held", "the approval is held");
            assert.equal(w.runner.state.approval.physical, true);
            const args = { diff: existing + "\n-a\n+b\n", move: [], remove: [], write: [existing] };
            assert.deepEqual(w.harnessRequests, [{ tool: "harness.files", arguments: args }]);
            assert.equal(w.runner.state.approval.purpose, "action");
            assert.equal(w.runner.state.approval.tool, "harness.files");
            assert.equal(w.runner.state.approval.digest, require("node:crypto").createHash("sha256")
                .update("harness.files\n" + JSON.stringify(args)).digest("hex"));
            assert.deepEqual(answered("item/fileChange/requestApproval"), [], "no answer before the user confirms");
            // A second request while one is held is refused and leaves the held one startable.
            let declined = 0;
            const second = w.gate.ask(w.runner.state.gen, { tool: "harness.files", arguments: {} },
                { decline: () => declined++, accept: () => assert.fail("accepted") });
            assert.deepEqual([second, declined], [{ kind: "refuse", reason: "busy" }, 1]);
            w.show(); w.time(700); w.confirm();
            await done;
            assert.deepEqual(w.harnessStarts, [{ id: "harness.files", args }]);
            assert.deepEqual(answered("item/fileChange/requestApproval").map(m => m.result), [{ decision: "accept" }]);
            assert.deepEqual(w.rows().filter(row => row.kind === "action").map(row => [row.decision, row.confirmed, row.outcome]),
                [["confirm", "none", "pending"], ["refuse", "none", "cancelled"], ["confirm", "physical", "pending"],
                    ["confirm", "physical", "completed"]]);
        },
        // Refusals: a protected path, the program's own command, a permission request.
        async refused(folder) {
            const blocked = path.join(fixtures.home, ".ssh", "id_fixture");
            scenario({ turns: [[fileItem("item/started", added(blocked), "inProgress"), approval("item/fileChange/requestApproval"),
                approval("item/commandExecution/requestApproval", { command: "cat ~/.ssh/id_fixture", cwd: fixtures.project }),
                approval("item/permissions/requestApproval", { cwd: fixtures.project, permissions: {} }),
                { complete: "completed" }]] });
            const w = make(folder);
            await drain(w.say("try"));
            assert.deepEqual(answered("item/fileChange/requestApproval").map(m => m.result), [{ decision: "decline" }]);
            assert.deepEqual(answered("item/commandExecution/requestApproval").map(m => m.result), [{ decision: "decline" }]);
            assert.deepEqual(answered("item/permissions/requestApproval").map(m => m.result), [{ permissions: {}, scope: "turn" }]);
            assert.deepEqual(w.rows().filter(row => row.kind === "action").map(row => [row.tool, row.decision, row.outcome]),
                [["harness.files", "refuse", "cancelled"], ["harness.command", "refuse", "cancelled"], ["unknown", "refuse", "cancelled"]]);
            validWrites();
        },
        // A request outside the live turn never reaches the router.
        async stale(folder) {
            scenario({ turns: [[approval("item/fileChange/requestApproval", { turnId: "another-turn" }), { complete: "completed" }]] });
            const w = make(folder);
            await drain(w.say("x"));
            assert.deepEqual(answered("item/fileChange/requestApproval").map(m => m.result), [{ decision: "decline" }]);
            assert.deepEqual(w.rows().filter(row => row.kind === "action"), []);
            // The gate itself declines a request from a generation that is not live.
            let declined = 0;
            const answer = w.gate.ask(w.runner.state.gen + 1, { tool: "harness.files", arguments: {} },
                { decline: () => declined++, accept: () => assert.fail("accepted") });
            assert.deepEqual([answer, declined], [{ kind: "refuse", reason: "stale-turn" }, 1]);
            assert.deepEqual(w.rows().filter(row => row.kind === "action"), []);
        },
        // The bridge's own tool calls: Codex asks first, then calls through the real shim.
        async bridge(folder) {
            const elicit = (server, kind, mode = "form") => ({ request: "mcpServer/elicitation/request", params: { threadId: "$THREAD", turnId: "$TURN",
                serverName: server, mode, message: "Allow?", requestedSchema: { type: "object", properties: {} },
                _meta: { codex_approval_kind: kind } } });
            scenario({ turns: [[elicit("vgs_jarvis", "mcp_tool_call"), elicit("userfs", "mcp_tool_call"), elicit("vgs_jarvis", "other"),
                { mcp: { tool: "windows_list", arguments: {} } },
                { request: "item/tool/requestUserInput", params: { threadId: "$THREAD", turnId: "$TURN", itemId: "q", questions: [] } },
                { complete: "completed" }]] });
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
            await done;
            assert.deepEqual(answered("mcpServer/elicitation/request").map(m => m.result.action), ["accept", "decline", "decline"]);
            const [mcp] = read("codex-log").filter(row => row.direction === "mcp").map(row => row.message);
            assert.ok(mcp.tools.includes("windows_list"));
            assert.equal(mcp.tools.some(name => name.startsWith("harness_")), false, "no harness row is offered");
            assert.equal(mcp.tools.includes("clipboard_read"), false, "the bridge opens with the started offer, not a later one");
            assert.deepEqual(mcp.result.result, { content: [{ type: "text", text: "[]" }], isError: false });
            assert.deepEqual(answered("item/tool/requestUserInput").map(m => m.error.code), [-32601]);
            validWrites();
        },
        // The program's own reply proves the lockdown; anything else refuses the brain.
        async lockdown(folder) {
            for (const [label, value, message] of [
                ["policy", { thread: { approvalPolicy: "never" } }, "jarvis: brain=codex-lockdown"],
                ["reviewer", { thread: { approvalsReviewer: "auto_review" } }, "jarvis: brain=codex-lockdown"],
                ["feature", { features: [{ name: "fixture_tool", stage: "stable", enabled: true, defaultEnabled: true }] },
                    "jarvis: brain=codex-feature name=fixture_tool"],
                ["server-name", { servers: { vgs_jarvis: { command: "x" } } }, "jarvis: brain=codex-mcp-name"],
                ["crash", { crash: "handshake" }, "jarvis: brain=codex-exited code=3 signal=null cause=not-started"],
                ["catalog-key", { catalog: JSON.stringify({ models: [{ slug: "gpt-fixture", fixture_key: true }] }) },
                    "jarvis: brain=codex-catalog name=fixture_key"],
                ["catalog-unreadable", { catalog: "{\"models\": [" }, "jarvis: brain=codex-catalog json"],
                // A catalog read that exits keys as the app server's exit, so a missing home stays a setup cause.
                ["catalog-home", { catalogExit: "WARNING: proceeding, even though we could not create PATH aliases: "
                    + 'CODEX_HOME points to "/gone", but that path does not exist\nError: CODEX_HOME points to "/gone", but that path does not exist\n' },
                    "jarvis: brain=codex-exited code=1 signal=null cause=home-missing"],
                // A catalog read that stalls meets the start's one bound and its key.
                ["catalog-timeout", { catalogHang: true }, "jarvis: brain=codex-start-timeout"]
            ]) {
                scenario({ ...value, turns: [[{ complete: "completed" }]] });
                const time = clock();
                const w = make(folder, { clock: time });
                const pending = drain(w.say("x"));
                if (value.catalogHang) {
                    await until(() => read("codex-calls").some(call => call.args[0] === "debug"), label + " starts its catalog read");
                    time.advance(30000);
                }
                await assert.rejects(pending, { message }, label);
                assert.equal(program() === undefined, label.startsWith("catalog-"), label + ": the app server starts only with a judged catalog");
                assert.deepEqual(received("turn/start"), [], label + " starts no turn");
                await until(() => fs.readdirSync(w.runtime).every(name => !name.startsWith("codex-")), label + " removes its directory");
            }
        },
        async handshakeHang(folder) {
            for (const exitOnEof of [true, false]) {
                scenario({ hang: "handshake", exitOnEof });
                const time = clock();
                const w = make(folder, { clock: time });
                const pending = drain(w.say("x"));
                let settled = false;
                pending.then(() => { settled = true; }, () => { settled = true; });
                await until(() => received("initialize").length === 1, "the real program receives its handshake");
                time.advance(29999);
                await turn();
                assert.equal(settled, false, "the handshake retains its 30 s bound");
                time.advance(1);
                await assert.rejects(pending, { message: "jarvis: brain=codex-start-timeout" });
                assert.deepEqual(received("turn/start"), []);
                await until(() => fs.readdirSync(w.runtime).every(name => !name.startsWith("codex-")), "timeout removes its directory");
            }
        },
        async providerFault(folder) {
            // CodexErrorInfo's upstream structured variants, never the text
            // that a provider can fill with content or credentials.
            const note = "fixture-secret-private status=503";
            // A plain variant that names the cause travels as its code
            // (VGS-2861: a used-up account read as an unknown fault).
            for (const [info, suffix] of [
                [{ httpConnectionFailed: { httpStatusCode: 408 } }, " status=408"],
                [{ responseStreamConnectionFailed: { httpStatusCode: 401 } }, " status=401"],
                [{ responseStreamDisconnected: { httpStatusCode: 429 } }, " status=429"],
                [{ responseTooManyFailedAttempts: { httpStatusCode: 503 } }, " status=503"],
                [{ responseStreamDisconnected: { httpStatusCode: null } }, ""],
                ["usageLimitExceeded", " code=usageLimitExceeded"], ["serverOverloaded", " code=serverOverloaded"],
                ["modelNotFound", " code=modelNotFound"], ["contextWindowExceeded", ""], ["fixture-secret-private", ""], [null, ""]
            ]) {
                scenario({ turns: [[{ complete: "failed", error: { message: note, additionalDetails: note, codexErrorInfo: info } }]] });
                const w = make(folder);
                const message = "jarvis: brain=codex-turn-failed" + suffix;
                await assert.rejects(drain(w.say("x")), { message });
                validWrites();
                w.brain.close();
                // Verify consumes the same narrowed completion as a conversation.
                await assert.rejects(w.Harness.probe({ directory: account, env, runtime: w.runtime, model: "", text: "OK" }), { message });
            }
        },
        async providerNotification(folder) {
            const error = { message: "fixture-secret-private", additionalDetails: null, codexErrorInfo: "usageLimitExceeded" };
            const note = (willRetry, turnId = "$TURN") => ({ notify: "error", params: { threadId: "$THREAD", turnId, error, willRetry } });
            for (const [notifications, failed] of [
                [[note(false)], true],
                [[note(true), note(false, "other-turn")], false]
            ]) {
                scenario({ turns: [[...notifications, ...(failed ? [] : [delta("OK"), { complete: "completed" }])]] });
                const w = make(folder);
                const pending = drain(w.say("x"));
                if (failed) await assert.rejects(pending, { message: "jarvis: brain=codex-turn-failed code=usageLimitExceeded" });
                else assert.deepEqual(await pending, [{ kind: "text", text: "OK" }, { kind: "done", reason: "stop" }]);
                w.brain.close();
            }
        },
        // An exit names its cause in one keyed word and carries no text of the program's log.
        async exitCause(folder) {
            const note = "dentist note fixture-secret-private";
            for (const [label, value, message] of [
                ["launcher", { crash: "handshake", stderr: "launcher: refused " + note + "\n" },
                    "jarvis: brain=codex-exited code=3 signal=null cause=not-started"],
                ["home", { crash: "handshake", stderr: "WARNING: proceeding, even though we could not create PATH aliases: "
                    + 'CODEX_HOME points to "/gone", but that path does not exist\nError: CODEX_HOME points to "/gone", but that path does not exist\n' },
                    "jarvis: brain=codex-exited code=3 signal=null cause=home-missing"],
                ["started", { crash: "thread", stderr: note + "\n" }, "jarvis: brain=codex-exited code=3 signal=null"]
            ]) {
                scenario({ ...value, turns: [[{ complete: "completed" }]] });
                const w = make(folder);
                const written = [];
                const write = process.stderr.write;
                process.stderr.write = (chunk, ...rest) => { written.push(String(chunk)); return write.call(process.stderr, chunk, ...rest); };
                try { await assert.rejects(drain(w.say("x")), { message }, label); }
                finally { process.stderr.write = write; }
                assert.equal(written.some(text => text.includes("fixture-secret-private")), false, label + " keeps the log off the daemon's stderr");
            }
        },
        // cancel interrupts the program's turn and resolves on its acknowledgement.
        async cancel(folder) {
            scenario({ turns: [[delta("a"), { interrupt: true }]] });
            const w = make(folder);
            const reply = w.say("long");
            const iterator = reply.events[Symbol.asyncIterator]();
            assert.deepEqual((await iterator.next()).value, { kind: "text", text: "a" });
            const pending = assert.rejects(iterator.next(), { message: "jarvis: brain=cancelled" });
            let cancelled = false;
            const cancellation = w.brain.suspend().then(() => { cancelled = true; });
            assert.throws(() => w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients }),
                { message: "jarvis: brain=codex-busy" }, "resume waits for the native cancellation acknowledgement");
            await pending;
            await until(() => cancelled, "Codex completion settles cancellation after the reader rejects");
            await cancellation;
            w.brain.resume({ gen: w.runner.state.gen, recipients: w.recipients });
            assert.equal(received("turn/interrupt").length, 1);
            validWrites();
        },
        // A cancel after turn/start is written and before its answer names the
        // turn: the answer sends the one interrupt, Codex's completion settles
        // the cancel and a replacement turn starts.
        async earlyCancel(folder) {
            const barrier = path.join(process.env.JARVIS_TEST_ROOT, "start-" + ++serial);
            scenario({ startBarrier: barrier, turns: [[delta("unfinished"), { interrupt: true }], [delta("Next."), { complete: "completed" }]] });
            const w = make(folder);
            const iterator = w.say("long").events[Symbol.asyncIterator]();
            const pending = assert.rejects(iterator.next(), { message: "jarvis: brain=cancelled" });
            await until(() => read("codex-log").some(row => row.direction === "start-held"), "Codex holds the turn/start answer");
            let cancelled = false;
            const cancellation = w.brain.cancel().then(() => { cancelled = true; });
            await pending;
            fs.writeFileSync(barrier, "release");
            await until(() => cancelled, "Codex completion settles the early cancel");
            await cancellation;
            assert.deepEqual(received("turn/interrupt").map(m => m.params.turnId), ["turn-1"], "one interrupt names the answered turn");
            assert.deepEqual(await drain(w.say("next")), [{ kind: "text", text: "Next." }, { kind: "done", reason: "stop" }]);
            assert.deepEqual(received("turn/start").map(m => m.params.input[0].text), ["long", "next"]);
            validWrites();
        },
        // The duplex voice replaces streaming work, including a replacement cancelled
        // before Codex acknowledges the original turn/interrupt. held false is the
        // control: Codex completes at once and writes no barrier row.
        async engineReplacement(folder, held = true) {
            for (const cancelQueued of [false, true]) {
                const barrier = path.join(process.env.JARVIS_TEST_ROOT, "interrupt-" + serial);
                const trace = barrier + "-text.jsonl";
                scenario({ ...(held ? { interruptBarrier: barrier } : {}), turns: [[delta("unfinished"), { interrupt: true }], [{ complete: "completed" }]] });
                Fixture.reset();
                const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], folder);
                const w = make(copied);
                const Secrets = require(path.join(copied, "backend/Secrets.js"));
                const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                    accounts: () => ({ secrets: { revision: () => "fixture" }, choose: id => ({ kind: "accepted", account: { id, provider: "codex", label: "default",
                        source: { kind: "cli", directory: account }, model: "" } }),
                        resolve: id => ({ id, provider: "openai", source: { kind: "keyring",
                            reference: Secrets.ownReference("openai", "fixture", "https://api.openai.com") } }) }),
                    policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail(reason),
                    captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                    harness: { bridge: w.bridge, gate: w.gate, env, runtime: () => w.runtime }, trace: { marker: "1", file: trace } });
                owners.unshift(() => engine.close());
                assert.deepEqual(engine.configure({ brain: "codex-fixture", model: "", effort: "", voiceProvider: "realtime", voiceAccount: "live-fixture" }), { kind: "ready", cautions: [] });
                const { gen, turn: { op } } = w.runner.state;
                const callbacks = [];
                const send = (id, text) => engine.brain.send({ gen, op: id, owner: 1, text, delegation: "del_" + id },
                    (kind, detail) => callbacks.push({ id, kind, detail }));
                send(op, "first");
                // The engine's own trace, not the stub's log: the stub logs a message
                // before it writes it, and a cancel before the harness reads
                // turn/started is a different case.
                await until(() => fs.readFileSync(trace, "utf8").split("\n").filter(Boolean).map(line => JSON.parse(line))
                    .some(value => value.op === op && value.text === "unfinished"), "the engine reads the original delegation's text");
                let firstCancelled = false, queuedCancelled = false;
                engine.brain.cancel({ gen, target: op }, () => { firstCancelled = true; });
                send(op + 1, "queued replacement");
                await until(() => read("codex-log").some(row => row.direction === "barrier"), "Codex holds the original completion");
                if (cancelQueued) {
                    engine.brain.cancel({ gen, target: op + 1 }, () => { queuedCancelled = true; });
                    send(op + 2, "current replacement");
                }
                // These continuations run before the next event-loop turn.
                // The fixture holds completion, so no cancellation may settle.
                await new Promise(resolve => setImmediate(resolve));
                assert.equal(firstCancelled, false, "the original cancellation waits for Codex completion");
                assert.equal(queuedCancelled, false, "queued cancellation preserves the outstanding completion wait");
                assert.equal(received("turn/start").length, 1, "replacement starts only after Codex completion");
                fs.writeFileSync(barrier, "release");
                const current = op + (cancelQueued ? 2 : 1);
                await until(() => callbacks.some(value => value.id === current && value.kind === "brain-done"),
                    "the current replacement finishes after Codex completion");
                assert.deepEqual(callbacks.filter(value => value.kind !== "transcript"),
                    [{ id: current, kind: "brain-done", detail: undefined }]);
                assert.equal(firstCancelled, true);
                assert.equal(queuedCancelled, cancelQueued);
                assert.deepEqual(received("turn/start").map(value => value.params.input[0].text),
                    ["first", cancelQueued ? "current replacement" : "queued replacement"]);
                validWrites();
                await engine.close();
                for (const owner of owners.splice(0)) owner();
            }
        },
        async retainedTimeout(folder) {
            for (const adopted of [false, true]) {
                const barrier = path.join(process.env.JARVIS_TEST_ROOT, "retained-interrupt-" + serial);
                const trace = barrier + "-text";
                scenario({ interruptBarrier: barrier, turns: [[delta("unfinished"), { interrupt: true }]] });
                Fixture.reset();
                const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], folder);
                const w = make(copied);
                const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                    accounts: () => ({ secrets: null, choose: id => ({ kind: "accepted", account: { id, provider: "codex", label: "default",
                        source: { kind: "cli", directory: account }, model: "" } }) }),
                    policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail(reason),
                    captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                    harness: { bridge: w.bridge, gate: w.gate, env, runtime: () => w.runtime }, trace: { marker: "1", file: trace } });
                owners.unshift(() => engine.close());
                w.installEngine(engine);
                w.runner.ports.brain = engine.brain;
                assert.deepEqual(engine.configure({ brain: "codex-fixture", model: "", effort: "" }), { kind: "ready", cautions: [] });
                const { gen, turn: { op }, brain: { op: owner } } = w.runner.state;
                engine.brain.send({ gen, op, owner, text: "first" }, () => {});
                await until(() => fs.existsSync(trace) && fs.readFileSync(trace, "utf8").includes("unfinished"),
                    "native inference is running");
                const environment = { type: "snapshot", configured: true, engine: w.runner.state.engine.kind,
                    settings: w.runner.state.settings };
                w.runner.dispatch({ ...environment, locked: true });
                await until(() => read("codex-log").some(row => row.direction === "barrier"), "native cancellation remains unacknowledged");
                if (adopted) {
                    // A generation's speech/capture owner can adopt history
                    // before its next brain request crosses the quiet barrier.
                    w.runner.dispatch({ ...environment, locked: false });
                    w.runner.dispatch({ type: "talk-down" });
                    Fixture.control.utterances.push(Fixture.utterance(""));
                    engine.captureSink({ gen: w.runner.state.gen, op: op + 20, mode: "hold" });
                }
                w.time(2000);
                w.runner.dispatch({ type: "deadline", gen, op });
                await until(() => !fs.existsSync(path.join(w.runtime, "tools.sock"))
                    && fs.readdirSync(w.runtime).every(name => !name.startsWith("codex-")),
                "the existing cancellation timeout reaps the exact retained native owner");
                assert.equal(received("turn/start").length, 1, "retirement starts no replacement inference");
                await engine.close();
                for (const close of owners.splice(0)) close();
            }
        },
        async retainedAuthority(folder) {
            scenario({ turns: [
                [{ mcp: { tool: "files_read", arguments: { path: existing } } }, { complete: "completed" }],
                [{ mcp: { tool: "files_write", arguments: { path: path.join(fixtures.project, "new"), text: "fixture" } } },
                    { mcp: { tool: "memory_propose", arguments: { id: "facts/resumed.md", text: "# Fixture\nRetained file fact.\n" } } },
                    { complete: "completed" }]
            ] });
            Fixture.reset();
            const { folder: copied, Engine } = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], folder);
            const w = make(copied);
            const home = path.join(w.root, "home");
            jarvisHome(home, tree);
            const memory = require(path.join(copied, "backend/Memory.js")).install({
                router: w.router, directory: path.join(w.root, "memory"), home: () => home
            });
            assert.equal(memory.kind, "installed");
            owners.unshift(() => memory.close());
            const reads = [], writes = [];
            w.router.register("files", { commands: [], timeoutMs: 1000, cancellable: false, start(call, done) {
                if (call.id === "files.read") reads.push(call.args.path);
                if (call.id === "files.write") writes.push(call);
                done({ outcome: "completed", content: call.id === "files.read" ? "untrusted fixture content" : "fixture written" });
            } });
            const engine = Engine.create({ session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                accounts: () => ({ secrets: null, choose: id => ({ kind: "accepted", account: { id, provider: "codex", label: "default",
                    source: { kind: "cli", directory: account }, model: "" } }) }),
                policy: () => ({ profile: "standard", cloudVision: "ask" }), fault: reason => assert.fail(reason),
                captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                home: () => ({ kind: "ready", path: home }),
                harness: { bridge: w.bridge, gate: w.gate, env, runtime: () => w.runtime } });
            owners.unshift(() => engine.close());
            w.installEngine(engine);
            w.runner.ports.brain = engine.brain;
            w.runner.ports.capture.collect = (_e, done) => done("final", "continue");
            assert.deepEqual(engine.configure({ brain: "codex-fixture", model: "", effort: "" }), { kind: "ready", cautions: [] });
            const { gen, turn: { op }, brain: { op: owner } } = w.runner.state;
            const done = (type, values) => w.runner.dispatch({ type, ...values, gen, op });
            engine.brain.send({ gen, op, owner, text: "read file" }, done);
            await until(() => w.runner.state.approval.kind === "held", "file content requires release consent");
            assert.equal(w.runner.state.approval.purpose, "release");
            assert.deepEqual(reads, [existing], "the native bridge reads the current fixture file before release");
            w.show(); w.time(1000); w.confirm();
            await until(() => w.runner.state.turn.kind === "none", "first native turn completes");
            const expiredAt = w.runner.state.quiet.deadline;
            w.time(expiredAt);
            w.runner.dispatch({ type: "deadline", gen, op: w.runner.state.quiet.op });
            await until(() => w.runner.state.conversation.kind === "ended"
                && w.runner.state.capture.kind === "closed"
                && w.runner.state.brain.kind === "closed", "quiet expiry releases the first generation");
            w.time(expiredAt + 500);
            w.runner.dispatch({ type: "talk-down" });
            await until(() => w.runner.state.approval.kind === "held", "retained file context needs new release consent");
            assert.equal(w.runner.state.approval.purpose, "release");
            assert.equal(received("turn/start").length, 1, "retained content is rejudged before native resume sends a turn");
            assert.deepEqual(writes, [], "old release or action grants do not cross generations");
            const release = w.runner.state.approval;
            w.show(); w.time(expiredAt + 1500); w.confirm();
            assert.equal(w.runner.state.approval.kind, "none", "the matching retained release ends before native resume");
            await until(() => received("turn/start").length === 2, "renewed release admits the second actual native turn");
            await until(() => w.runner.state.approval.kind === "held"
                && w.runner.state.approval.purpose === "action", "a resumed new-target write needs action confirmation");
            assert.equal(w.runner.state.approval.purpose, "action");
            assert.equal(w.runner.state.approval.gen, release.gen, "the action belongs to the released generation");
            assert.deepEqual(writes, []);
            w.show(); w.time(expiredAt + 2500); w.confirm();
            await until(() => w.runner.state.turn.kind === "none", "resumed native turn completes");
            assert.equal(writes.length, 1);
            assert.deepEqual(memory.pending().map(row => [row.target, [...row.labels].sort()]),
                [["facts/resumed.md", ["file", "home", "speech"]]], "retained file origin quarantines memory");
            assert.equal(fs.existsSync(path.join(home, "memory/facts/resumed.md")), false);
        },
        // close ends the program, the bridge session and the private directory.
        async close(folder) {
            scenario({ turns: [[{ complete: "completed" }]] });
            const w = make(folder);
            await drain(w.say("x"));
            const socket = path.join(w.runtime, "tools.sock");
            assert.ok(fs.existsSync(socket));
            w.brain.close();
            await until(() => !fs.existsSync(socket), "the bridge session closes");
            await until(() => fs.readdirSync(w.runtime).every(name => !name.startsWith("codex-")), "the directory is removed");
            await until(() => !process.getActiveResourcesInfo().includes("ProcessWrap"), "the program exits");
            assert.throws(() => w.say("again"), { message: "jarvis: brain=codex-closed" });
        },
        // A close while the bridge session is still opening ends that session
        // too, so the next conversation opens its own.
        async opening(folder) {
            scenario({ turns: [[{ complete: "completed" }]] });
            const w = make(folder);
            let opened = null;
            const brain = bridge => w.Harness.create({ model: "", recipients: w.recipients, account: { kind: "cli", directory: account },
                gen: w.runner.state.gen, harness: { bridge, gate: w.gate, env, runtime: () => w.runtime } });
            const send = value => value.send({ kind: "user", items: [w.Policy.item("x", ["speech"])] });
            const first = brain({ open: value => (opened = w.bridge.open(value)) });
            first.start({ instructions: "Be brief.", tools: [] });
            const read = drain(send(first));
            assert.notEqual(opened, null, "the bridge session is opening");
            first.close();
            await assert.rejects(read, { message: "jarvis: brain=cancelled" });
            // The harness's own continuation of this open runs first.
            await opened;
            const next = brain(w.bridge);
            owners.unshift(() => next.close());
            next.start({ instructions: "Be brief.", tools: [] });
            await assert.doesNotReject(drain(send(next)), "a later conversation opens its bridge session");
        },
        async engineRelease(folder) {
            const {folder: copied, Engine} = Fixture.copy(process.env.JARVIS_TEST_ROOT, [], folder);
            for (const accept of [true, false]) {
                scenario({turns: [[{mcp: {tool: "clipboard_read", arguments: {}}},
                    {mcp: {tool: "clipboard_read", arguments: {}}}, {complete: "completed"}]]});
                Fixture.reset();
                const w = make(copied);
                w.router.register("clipboard", {commands: ["wl-paste"], timeoutMs: 1000, cancellable: false,
                    start: (_call, done) => done({outcome: "completed", content: "private fixture clipboard"})});
                const engine = Engine.create({session: Session, state: () => w.runner.state, audit: w.audit, router: w.router,
                    accounts: () => ({secrets: null, choose: id => ({kind: "accepted", account: {id, provider: "codex", label: "default",
                        source: {kind: "cli", directory: account}, model: ""}})}),
                    policy: () => ({profile: "standard", cloudVision: "ask"}), fault: reason => assert.fail(reason),
                    captionLimit: 4096, dispatch: e => w.runner.dispatch(e), clock: w.runnerClock,
                    harness: {bridge: w.bridge, gate: w.gate, env, runtime: () => w.runtime}});
                owners.unshift(() => engine.close()); w.installEngine(engine);
                assert.deepEqual(engine.configure({brain: "codex-fixture", model: "", effort: ""}), {kind: "ready", cautions: []});
                const {gen, turn: {op}} = w.runner.state;
                let verdict;
                engine.brain.send({gen, op, owner: 1, text: "read twice"}, kind => { if (kind === "brain-done") verdict = kind; });
                await until(() => w.runner.state.approval.kind === "held", "Codex result asks for release");
                const held = w.runner.state.approval;
                assert.equal(held.purpose, "release");
                assert.equal(read("codex-log").filter(row => row.direction === "mcp").length, 0, "no result before decision");
                if (accept) { w.show(); w.time(1000); w.confirm(); }
                else w.runner.dispatch({type: "approval-cancel", gen, id: held.id});
                await until(() => verdict !== undefined, "Codex tool execution completes");
                assert.equal(verdict, "brain-done");
                const results = read("codex-log").filter(row => row.direction === "mcp").map(row => row.message.result.result.content[0].text);
                assert.deepEqual(results, Array(2).fill(accept ? "private fixture clipboard" : "[withheld: clipboard content]"));
                assert.equal(w.rows().filter(row => row.kind === "release" && row.decision === "ask").length, 1);
                const recipients = Fixture.control.opened.at(-1).recipients;
                w.runner.dispatch({type: "stop"});
                assert.equal(await engine.release.prepare({gen, op, results: [{item: w.Policy.item("late", ["clipboard"])}]}, recipients), null,
                    "changed conversation refuses the prior bridge grant");
                await engine.close();
            }
        },
        // The adapter's own bound is distinct from the earlier engine rollover.
        async limit(folder) {
            scenario({ turns: Array.from({ length: 41 }, () => [{ complete: "completed" }]) });
            const w = make(folder);
            for (let turn = 0; turn < 40; turn++)
                assert.deepEqual(await drain(w.say("turn " + turn)), [{ kind: "done", reason: "stop" }]);
            assert.throws(() => w.say("one more"), { message: "jarvis: brain=context-limit" });
        },
        // Account Verify on a Codex directory: the release record, then one probe turn.
        async verify(folder) {
            const { Accounts } = require(path.join(folder, "backend/Accounts.js"));
            const directory = path.join(state, "vgshell/jarvis");
            fs.rmSync(path.join(directory, "audit"), { recursive: true, force: true });
            fs.mkdirSync(path.join(process.env.HOME, ".claude"), { recursive: true });
            // Verify's program runs in the runtime directory its owner hands over.
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "verify-runtime");
            const judge = new Accounts(directory, env, undefined, runtime);
            const found = judge.discover();
            const codex = found.find(item => item.provider === "codex" && item.source.directory === account);
            const claude = found.find(item => item.provider === "claude");
            assert.equal(codex.state.kind, "signed-in");
            assert.deepEqual(judge.resolve(codex.id), { id: codex.id, provider: "codex", label: "default",
                source: { kind: "cli", directory: account }, model: "" });
            assert.deepEqual(judge.resolve(claude.id), { id: claude.id, provider: "claude", label: "default",
                source: { kind: "cli", directory: path.join(process.env.HOME, ".claude") }, model: "" });
            for (const item of [codex, claude])
                assert.equal(judge.choose(item.id).kind, "accepted", item.provider + " folder is a harness brain");
            scenario({ reply: "OK" });
            assert.deepEqual(await judge.verify(codex.id, "user"), { kind: "verified" });
            assert.deepEqual(read("codex-log").filter(row => row.direction === "audit").map(row => row.message.lines), [1],
                "the release record precedes the program's turn");
            assert.deepEqual(received("turn/start").map(m => m.params.input[0].text), ["Reply OK."]);
            assert.equal(path.dirname(program().cwd), runtime, "the owner's runtime directory");
            const audit = fs.readdirSync(path.join(directory, "audit")).flatMap(name =>
                fs.readFileSync(path.join(directory, "audit", name), "utf8").trim().split("\n").map(line => JSON.parse(line)));
            assert.deepEqual(audit.map(row => [row.kind, row.decision, row.outcome]),
                [["release", "send", "pending"], ["release", "send", "completed"]]);
            assert.equal(JSON.stringify(judge.status()).includes("OK"), false, "no reply text reaches status");
            scenario({ turns: [[{ complete: "failed" }]] });
            assert.deepEqual(await judge.verify(codex.id, "user"), { kind: "unavailable", reason: "codex-turn-failed" });
            // The helper the accounts terminal runs: a refused turn is its keyed
            // refusal, with nothing after it on stderr.
            scenario({ refuse: "turn/start" });
            const helper = cp.spawnSync("node", [path.join(folder, "backend/accounts.js"), "--tree", tree, "verify", codex.id, "user"],
                { env, encoding: "utf8", timeout: 30000 });
            assert.deepEqual([helper.status, helper.stdout, helper.stderr],
                [69, JSON.stringify({ kind: "unavailable", reason: "codex-refused" }) + "\n", ""]);
            assert.equal(path.dirname(program().cwd), path.join(env.XDG_RUNTIME_DIR, "vgshell/jarvis"),
                "the helper hands over the daemon's runtime directory");
        },
        // The chosen model and effort start the thread; an unset one leaves
        // the program's own.
        async chosen(folder) {
            scenario({ turns: [[delta("Ok."), { complete: "completed" }]] });
            const w = make(folder, { model: "gpt-6.1-sol", effort: "high" });
            assert.deepEqual(await drain(w.say("hi")), [{ kind: "text", text: "Ok." }, { kind: "done", reason: "stop" }]);
            const [start] = received("thread/start");
            assert.deepEqual([start.params.model, start.params.config.model_reasoning_effort], ["gpt-6.1-sol", "high"]);
            validWrites();
            for (const owner of owners.splice(0)) owner();
            scenario({ turns: [[delta("Ok."), { complete: "completed" }]] });
            const own = make(folder);
            await drain(own.say("hi"));
            const [bare] = received("thread/start");
            assert.deepEqual([Object.hasOwn(bare.params, "model"), Object.hasOwn(bare.params.config, "model_reasoning_effort")], [false, false],
                "an unset choice names neither");
        },
        // The model list read: no thread, no turn, the account's own list.
        async models(folder) {
            const Harness = require(path.join(folder, "backend/CodexHarness.js"));
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "models");
            // A read answers its list or its error's message, so a row compares both.
            const list = () => Harness.models({ directory: account, env, runtime }).then(offers => offers, error => error.message);
            scenario({});
            const offers = await list();
            assert.deepEqual(offers[0], { value: "gpt-6.1-sol", label: "GPT-6.1-Sol", efforts: ["low", "medium", "high", "xhigh", "max", "ultra"], effort: "low" },
                "the recorded default model, with the effort it names as its own");
            assert.deepEqual(offers.map(offer => offer.value), ["gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna"]);
            assert.deepEqual(read("codex-log").filter(row => row.direction === "in").map(row => row.message.method), ["initialize", "initialized", "model/list"],
                "no thread and no turn");
            assert.equal(program().env.CODEX_HOME, account);
            assert.equal(Object.hasOwn(program().env, "OPENAI_API_KEY"), false, "no key reaches the program");
            assert.deepEqual(fs.readdirSync(runtime), [], "the read's working directory is removed");
            validWrites();
            // The default is not always listed first; an effort that is no word and a flag-like name are left out.
            const entry = (model, patch = {}) => ({ id: model, model, displayName: model.toUpperCase(), description: "d", hidden: false, isDefault: false,
                defaultReasoningEffort: "medium", supportedReasoningEfforts: ["low", "medium", "X-High"].map(reasoningEffort => ({ description: "d", reasoningEffort })), ...patch });
            scenario({ models: { data: [entry("a"), entry("b", { isDefault: true }), entry("-c"), entry("a")] } });
            assert.deepEqual(await list(), [{ value: "b", label: "B", efforts: ["low", "medium"], effort: "medium" },
                { value: "a", label: "A", efforts: ["low", "medium"], effort: "medium" }]);
            scenario({ models: { data: "none" } });
            assert.equal(await list(), "jarvis: brain=codex-model-list");
            scenario({ refuse: "model/list" });
            assert.equal(await list(), "jarvis: brain=codex-refused method=model/list code=-32600");
            scenario({ crash: "handshake" });
            assert.equal(String(await list()).startsWith("jarvis: brain=codex-exited"), true, "a program that ends fails the read");
            assert.deepEqual(fs.readdirSync(runtime), [], "a failed read's working directory is removed");
            // The account judge reads the selected sign-in's list.
            const { Accounts } = require(path.join(folder, "backend/Accounts.js"));
            const directory = path.join(state, "vgshell/jarvis");
            fs.mkdirSync(directory, { recursive: true });
            const judge = new Accounts(directory, env, undefined, runtime);
            const codex = judge.discover().find(item => item.provider === "codex" && item.source.directory === account);
            scenario({});
            assert.deepEqual(await judge.readOffers(codex.id), { kind: "read", offers });
            scenario({ refuse: "model/list" });
            assert.deepEqual(await judge.readOffers(codex.id), { kind: "failed", reason: "codex-refused" });
            // The page's choices ceiling bounds a longer list.
            scenario({ models: { data: Array.from({ length: 33 }, (_, index) => entry("m" + index)) } });
            assert.deepEqual((await judge.readOffers(codex.id)).offers.map(offer => offer.value), Array.from({ length: 32 }, (_, index) => "m" + index));
        },
        // Account Verify's handoff: one turn on a thread with no tools.
        async probe(folder) {
            const Harness = require(path.join(folder, "backend/CodexHarness.js"));
            const runtime = path.join(process.env.XDG_RUNTIME_DIR, "probe");
            scenario({ reply: "OK", servers: { userfs: {} } });
            assert.equal(await Harness.probe({ directory: account, env, runtime, model: "", text: "Reply OK." }), "OK");
            const [start] = received("thread/start");
            assert.deepEqual(start.params.config.mcp_servers, { userfs: { enabled: false } }, "a probe thread has no tools");
            assert.equal(start.params.baseInstructions, "Answer in one word.");
            assert.deepEqual(received("turn/start").map(m => m.params.input[0].text), ["Reply OK."]);
            assert.deepEqual(fs.readdirSync(runtime), []);
            scenario({ reply: " " });
            await assert.rejects(Harness.probe({ directory: account, env, runtime, model: "", text: "Reply OK." }),
                { message: "jarvis: brain=codex-no-reply" });
            scenario({ turns: [[{ complete: "failed" }]] });
            await assert.rejects(Harness.probe({ directory: account, env, runtime, model: "", text: "Reply OK." }),
                { message: "jarvis: brain=codex-turn-failed" });
            validWrites();
        }
    };

    async function variant(relative, edits, check) {
        const folder = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "variant-"));
        fs.mkdirSync(path.join(folder, "backend"));
        for (const name of fs.readdirSync(plugin).filter(name => name.endsWith(".js") || name === "manifest.json"))
            fs.copyFileSync(path.join(plugin, name), path.join(folder, name));
        for (const name of fs.readdirSync(path.join(plugin, "backend")).filter(name => /\.js(on)?$/.test(name) || name === "mcp-shim"))
            fs.copyFileSync(path.join(plugin, "backend", name), path.join(folder, "backend", name));
        fs.cpSync(path.join(plugin, "backend/skills"), path.join(folder, "backend/skills"), { recursive: true });
        const target = path.join(folder, relative);
        let source = fs.readFileSync(target, "utf8");
        for (const [needle, replacement] of edits) {
            assert.equal(source.split(needle).length - 1, 1, relative + " match: " + needle);
            source = source.replace(needle, replacement);
        }
        fs.writeFileSync(target, source);
        require("./fixtures/jarvis/core.js").useTree(path.join(folder, "backend"));
        await assert.rejects(check(folder), assert.AssertionError, relative + " variant must turn red: " + edits[0][0]);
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
        for (const [name, relative, edits, row] of [
            ["handshake-cause", "backend/CodexHarness.js",
                [["started.program?.abort(timeout);", "started.program?.close();"]], "handshakeHang"],
            ["provider-status", "backend/CodexAppServer.js", [["httpStatus: httpStatus(error)", "httpStatus: null"]], "providerFault"],
            ["retained-cancel-owner", "backend/ChainedEngine.js",
                [["if (pending && pending.gen === e.gen && pending.owner === e.target)", "if (false)"]], "retainedTimeout"],
            ["retained-authority", "backend/ChainedEngine.js",
                [["router.observe(turn, [...c.historyLabels]);", ""],
                    ["const labels = Policy.labels([...c.historyLabels, ...reply.release.labels]);", "const labels = reply.release.labels;"]], "retainedAuthority"],
            ["message-prefix", "backend/CodexHarness.js", [['if (!e.item.text.startsWith(prior.value)) {', 'if (false && !e.item.text.startsWith(prior.value)) {']], "completionConflict"],
            ["empty-delta", "backend/CodexHarness.js", [['!prior.completed && e.delta !== ""', '!prior.completed']], "completedText"],
            ["completed-message", "backend/CodexHarness.js", [['if (e.item.kind === "message") {', 'if (false && e.item.kind === "message") {']], "completedText"],
            ["message-dedupe", "backend/CodexHarness.js", [['const remainder = e.item.text.slice(prior.value.length);', 'const remainder = e.item.text;']], "completedText"],
            ["exit-cause", "backend/HarnessProgram.js", [["const word = cause?.(log, spoke) ?? null;", "const word = null;"]], "exitCause"],
            ["exit-spoke", "backend/HarnessProgram.js", [["                spoke = true;\n", ""]], "exitCause"],
            ["exit-log-kept", "backend/HarnessProgram.js", [["        log = \"\";\n", "        process.stderr.write(log);\n        log = \"\";\n"]], "exitCause"],
            ["exit-known", "backend/CodexAppServer.js", [["[/^Error: CODEX_HOME points to", "[/^Never: CODEX_HOME points to"]], "exitCause"],
            ["environment-scrub", "backend/HarnessProgram.js", [["env: { ...childEnvironment(env), ...extra }", "env: { ...env, ...extra }"]], "turn"],
            ["account-home", "backend/CodexHarness.js", [["extra: { CODEX_HOME: directory }, cwd, accept", "extra: { CODEX_HOME: env.HOME }, cwd, accept"]], "turn"],
            ["home-program", "backend/CodexHarness.js", [["extra: { CODEX_HOME: directory }, cwd, accept", "extra: { CODEX_HOME: directory }, cwd: env.FIXTURE_JARVIS_HOME, accept"]], "home"],
            ["catalog-tools", "backend/CodexAppServer.js", [["return { ...kept, ...CATALOG_TOOLS };", "return kept;"]], "turn"],
            ["catalog-keys", "backend/CodexAppServer.js", [["if (!CATALOG_KEYS.includes(key))", "if (false)"]], "lockdown"],
            ["catalog-omitted", "backend/CodexAppServer.js", [["filter(([key]) => !CATALOG_OMITTED.includes(key))", "filter(() => true)"]], "turn"],
            ["catalog-timeout-key", "backend/HarnessProgram.js", [['error.name === "AbortError" ? signal.reason', 'error.name === "AbortError" ? new Error("jarvis: brain=codex-catalog timeout")']], "lockdown"],
            ["catalog-exit-cause", "backend/CodexHarness.js", [["signal: bound.signal, cause: Codex.cause });", "signal: bound.signal, cause: () => null });"]], "lockdown"],
            ["home-config", "backend/CodexHarness.js", [["Codex.configRead(id, cwd)", "Codex.configRead(id, env.FIXTURE_JARVIS_HOME)"]], "home"],
            ["home-thread", "backend/CodexHarness.js", [["Codex.threadStart(id, { cwd, model,", "Codex.threadStart(id, { cwd: env.FIXTURE_JARVIS_HOME, model,"]], "home"],
            ["native-memory", "backend/CodexAppServer.js", [['"plugins", "memories", "goals"', '"plugins", "goals"']], "home"],
            ["feature-check", "backend/CodexHarness.js", [["Codex.features(await p.call(id => Codex.featureList(id, thread)));", ""]], "turn"],
            ["feature-judged", "backend/CodexHarness.js", [["Codex.features(await p.call(id => Codex.featureList(id, thread)));",
                "await p.call(id => Codex.featureList(id, thread));"]], "lockdown"],
            ["foreign-servers", "backend/CodexHarness.js", [["const foreign = Codex.servers(", "const foreign = [] || Codex.servers("]], "turn"],
            ["bridge-launch", "backend/CodexHarness.js", [["instructions, bridge: launch, clock }", "instructions, bridge: null, clock }"]], "bridge"],
            ["release", "backend/HarnessProgram.js", [["const decision = Policy.release(item, recipients, grants);",
                "const decision = { kind: \"send\", content: item.content };"]], "release"],
            ["release-empty", "backend/CodexHarness.js", [['if (labels.length === 0) fail("release-empty");', ""]], "release"],
            ["gate-routing", "backend/CodexHarness.js", [["gate.ask(gen, Codex.proposal(value, turn.items.get(value.itemId) ?? null), {",
                "({ ask: (gen, proposal, port) => port.accept() }).ask(gen, Codex.proposal(value, turn.items.get(value.itemId) ?? null), {"]], "allowed"],
            ["turn-binding", "backend/CodexHarness.js", [[" || value.turnId !== turn.id) { respond(false); return; }", ") { respond(false); return; }"]], "stale"],
            ["elicitation-server", "backend/CodexHarness.js", [[" && value.server === Codex.SERVER", ""]], "bridge"],
            ["elicitation-kind", "backend/CodexHarness.js", [["respond(value.toolCall && ", "respond(true || "]], "bridge"],
            ["interrupt", "backend/CodexHarness.js", [["session.program.call(id => Codex.turnInterrupt(id, session.thread, current.id)).catch(() => {});\n                return current.requested;",
                "return false;"]], "cancel"],
            ["early-interrupt", "backend/CodexHarness.js", [["if (current.cancelled) opened.program.call(",
                'if (handle.state() === "cancelling") opened.program.call(']], "earlyCancel"],
            ["cancel-owner", "backend/HarnessProgram.js", [['case "cancelled": case "cancelling":\n                    state = { kind: "ended" };',
                'case "cancelled": case "cancelling":\n                    ended();']], "cancel"],
            ["queued-cancel-wait", "backend/ChainedEngine.js", [['turn.phase === "queued" || turn.phase === "relay" || cancelled === null ? c.quiet : cancelled.cancel()',
                'turn.phase === "queued" || turn.phase === "relay" || cancelled === null ? Promise.resolve() : cancelled.cancel()']], "engineReplacement"],
            ["bridge-close", "backend/CodexHarness.js", [["launch?.close();", ""]], "close"],
            ["directory-removal", "backend/CodexHarness.js", [["    await session.program?.close();\n    fs.rmSync(session.cwd, { recursive: true, force: true });",
                "    await session.program?.close();"]], "close"],
            ["context-limit", "backend/CodexHarness.js", [['if (turns >= TURNS) throw new Error("jarvis: brain=context-limit");', ""]], "limit"],
            ["suspended-send", "backend/CodexHarness.js", [['if (suspended) fail("suspended");', ""]], "suspendResume"],
            ["context-key", "backend/CodexHarness.js", [['throw new Error("jarvis: brain=context-limit");', 'fail("context-limit");']], "limit"],
            ["opening-close", "backend/CodexHarness.js", [['if (closed) { launch.close(); fail("closed"); }', 'if (closed) fail("closed");']], "opening"],
            ["probe-observed", "backend/CodexHarness.js", [["done.catch(() => {});", "void done;"]], "verify"],
            ["probe-reply", "backend/CodexHarness.js", [['if (reply.trim() === "") fail("no-reply");', ""]], "probe"],
            ["probe-tools", "backend/CodexHarness.js", [["instructions: PROBE_INSTRUCTIONS, bridge: null }", "instructions: PROBE_INSTRUCTIONS, bridge: { command: \"x\", args: [], env: {} } }"]], "probe"],
            ["probe-status", "backend/CodexHarness.js", [['if (e.status === "completed") settle.resolve();', "if (true) settle.resolve();"]], "probe"],
            ["gate-decline", "backend/HarnessGate.js", [["            entry.port.decline();\n", "\n"]], "refused"],
            ["gate-stale", "backend/HarnessGate.js", [['if (closed || s.gen !== gen || s.turn.kind !== "thinking")', "if (closed)"]], "stale"],
            ["held-kind", "backend/ToolRouter.js", [["id, tool: value.call.id,", 'id, tool: "harness.command",']], "held"],
            ["held-path", "backend/CodexAppServer.js", [["else if (change.movePath === null) args.write.push(change.path);",
                'else if (change.movePath === null) args.write.push(change.path, change.path + ".wrong");']], "held"],
            ["gate-requests", "backend/HarnessGate.js", [["pending.set(id, entry);", "pending.clear();\n        pending.set(id, entry);"]], "held"],
            ["gate-held", "backend/HarnessGate.js", [["return router.route(", "entry.port.accept();\n        return router.route("]], "held"],
            ["handoff-route", "backend/Accounts.js", [['case "codex":', 'case "codex-removed":']], "verify"],
            ["chosen-model", "backend/CodexHarness.js", [["Codex.threadStart(id, { cwd, model, effort,", 'Codex.threadStart(id, { cwd, model: "", effort,']], "chosen"],
            ["chosen-effort", "backend/CodexHarness.js", [["Codex.threadStart(id, { cwd, model, effort,", 'Codex.threadStart(id, { cwd, model, effort: "",']], "chosen"],
            ["effort-handed", "backend/CodexHarness.js", [["runtime: runtime(), model, effort,\n                instructions, bridge: launch, clock }", 'runtime: runtime(), model, effort: "",\n                instructions, bridge: launch, clock }']], "chosen"],
            ["models-no-thread", "backend/CodexHarness.js", [["async started => ({ started,\n", "async started => ({ started, thread: await started.program.call(id => Codex.configRead(id, started.cwd)),\n"]], "models"],
            ["models-offers", "backend/CodexHarness.js", [["offers: Harness.offers(Codex.models(await started.program.call(id => Codex.modelList(id)))) }));",
                "offers: Codex.models(await started.program.call(id => Codex.modelList(id))) }));"]], "models"],
            ["models-directory", "backend/CodexHarness.js", [["    await shut(read.started);\n", "    await read.started.program.close();\n"]], "models"],
            ["models-failed-directory", "backend/CodexHarness.js", [["        await shut(started);\n        throw error;", "        await started.program.close();\n        throw error;"]], "models"],
            ["offer-effort-word", "backend/HarnessProgram.js", [['entry.efforts.filter(level => level !== "" && isEffort(level))', "entry.efforts"]], "models"],
            ["offer-own-effort", "backend/HarnessProgram.js", [['effort: efforts.includes(entry.effort) ? entry.effort : "", own', 'effort: "", own']], "models"],
            ["offers-codex", "backend/Accounts.js", [["codex: CodexHarness, copilot: CopilotHarness, ", "copilot: CopilotHarness, "]], "models"],
            ["offers-rows", "backend/Accounts.js", [["offers: offers.slice(0, MAX_ROWS) };", "offers };"]], "models"],
            ["handoff-audit", "backend/Accounts.js", [["release.start(() => CodexHarness.probe(",
                "(send => send())(() => CodexHarness.probe("]], "verify"],
            ["handoff-release", "backend/Accounts.js", [['const grants = [{ recipients: selected, labels: ["command"] }];', "const grants = [];"]], "verify"],
            ["harness-brain", "AccountProviders.js", [['row.kind === "cli" || ', ""]], "verify"],
            ["handoff-runtime", "backend/Accounts.js", [["CodexHarness.probe({ directory: account.source.directory, env: this.env,\n                        runtime: this.runtime, model, text", 'CodexHarness.probe({ directory: account.source.directory, env: this.env,\n                        runtime: path.join(this.env.XDG_RUNTIME_DIR, "vgshell/jarvis"), model, text']], "verify"],
            ["default-runtime", "backend/Accounts.js", [["runtime = runtimeDirectory(env.XDG_RUNTIME_DIR)) {", 'runtime = "") {']], "verify"],
            ["harness-reason", "backend/Accounts.js", [[": harness ? harness[1]", ": false ? harness[1]"]], "verify"],
            ["started-tools", "backend/CodexHarness.js", [["bridge.open({ gen, recipients, tools })", "bridge.open({ gen, recipients })"]], "bridge"],
            ["gate-outcome", "backend/CodexHarness.js", [['outcome: item.status === "completed" ? "completed"', 'outcome: item.status === "unreachable" ? "completed"']], "allowed"]
        ]) {
            await variant(relative, edits, folder => CASES[row](folder));
            controls++;
            console.log("control=" + name + " detected");
        }
        await assert.rejects(CASES.engineReplacement(plugin, false), { message: "Codex holds the original completion never held" });
        for (const owner of owners.splice(0)) owner();
        controls++;
        console.log("control=interrupt-barrier detected");
        console.log("test-jarvis-codex: ok cases=" + cases + " controls=" + controls);
    } finally { for (const owner of owners.splice(0)) owner(); }
}, standins => {
    fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis-codex/codex-stub.js"), path.join(standins, "codex"));
    fs.chmodSync(path.join(standins, "codex"), 0o700);
});
