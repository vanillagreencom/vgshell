#!/usr/bin/env node
// Synthetic task-runner cases from TaskRunner.js and task-run.py,
// 2026-10-01. Real task-run.py, real signals, the fixture agent
// scripts/fixtures/jarvis/task-agent.py and tmux on a private -S socket, all
// inside the J09 world. No vendor agent, account, terminal, network or live
// session. Every signal targets a group this suite recorded, never a name.
// --engine ABSOLUTE_HC_BINARY also starts two tasks in a scratch engine
// server whose configured shell is a receipt-writing stand-in, with no tmux
// on PATH, and stops that server at the end.
// loads: shell/plugins/vgs.jarvis/backend/* -- the controls read and run the backend files they list
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const cp = require("node:child_process");
const vm = require("node:vm");
const { once } = require("node:events");
const { seedTaskEvents } = require("./fixtures/jarvis/prepare.js");
const tree = path.resolve(__dirname, "..");
const backend = path.join(tree, "shell/plugins/vgs.jarvis/backend");
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

// Synthetic Codex notify producer. Official contract read 2026-10-07:
// https://learn.chatgpt.com/docs/config-file/config-advanced#notifications
// -c is TOML; notify appends one JSON argv containing agent-turn-complete.
// This fixture interprets the shipped profile; it runs no vendor program.
const codexFixture = `#!/usr/bin/env python3
import json, os, pathlib, subprocess, sys, time, tomllib
assert len(sys.argv) == 6 and sys.argv[1] == "--no-daemon" and sys.argv[2] == "-c" and sys.argv[4] == "--"
notify = tomllib.loads(sys.argv[3])["notify"]
brief = sys.argv[5]
if not brief.startswith("fixture-untrusted"):
    payload = {"type": "agent-turn-complete", "thread-id": "fixture-thread",
               "input-messages": ["PRIVATE_INPUT"], "last-assistant-message": "PRIVATE_REPLY"}
    subprocess.run(notify + [json.dumps(payload)], check=True)
# The test reads the file as soon as it exists, so it appears whole.
pathlib.Path("codex-ready.json.part").write_text(json.dumps({"argv": sys.argv[1:], "env": dict(os.environ)}))
os.replace("codex-ready.json.part", "codex-ready.json")
while not pathlib.Path("codex-release").exists():
    time.sleep(0.02)
if brief.startswith("fixture-outcome"):
    prefix = "- if the task succeeded: "
    command = next(line[len(prefix):] for line in brief.splitlines() if line.startswith(prefix))
    subprocess.run(["sh", "-c", command], check=True)
`;

function spawnFixture(file, args, { env, input }) {
    return new Promise((resolve, reject) => {
        const child = cp.spawn(file, args, { env, stdio: ["pipe", "pipe", "pipe"] });
        let stdout = "", stderr = "";
        child.stdout.on("data", chunk => { stdout += chunk; });
        child.stderr.on("data", chunk => { stderr += chunk; });
        // A refused terminal can exit without reading. Its status remains the answer.
        child.stdin.on("error", error => { if (error.code !== "EPIPE") reject(error); });
        child.on("error", reject);
        child.on("close", (code, signal) => resolve({ code, signal, stdout, stderr }));
        child.stdin.end(input);
    });
}

async function inside() {
    const root = process.env.JARVIS_TEST_ROOT;
    process.chdir(root);
    // The engine run takes tmux off PATH; explicit tmux cases use bootstrap/tmux by path.
    if (process.argv[3] === "--engine") fs.rmSync(path.join(root, "tools/tmux"));
    const env = { PATH: process.env.PATH, HOME: process.env.HOME, LANG: "C.UTF-8" };
    const spawnSyncTool = (file, args) => cp.spawnSync(file, args, { encoding: "utf8", timeout: 20000 });
    const Tasks = require(path.join(backend, "Tasks.js"));
    const Router = require(path.join(backend, "ToolRouter.js"));
    const directories = { state: path.join(root, "state/vgshell/jarvis"), runtime: path.join(process.env.XDG_RUNTIME_DIR, "tasks") };
    const engine = Tasks.publish(path.join(root, "data/vgshell/jarvis"), backend);
    const marks = path.join(root, "marks");
    fs.mkdirSync(marks);
    const cwd = path.join(root, "home");
    const groups = new Set();
    const runners = [];
    const launchers = [];
    let cases = 0, controls = 0, marker = 0;

    const { environment } = require("../shell/plugins/vgs.jarvis/backend/SessionCommand.js");
    const { load } = require("../bin/lib/qml-library.js");
    const setup = load(path.join(backend, "../SetupGate.js"), { "qs.Commons 1.0": {} });
    assert.deepEqual(environment({ HC_TERMINAL_ID: "t7", HC_TERMINAL_SOCKET: "/scratch/terminal.sock", XDG_SESSION_ID: "test-boot" }),
        { XDG_SESSION_ID: "test-boot" }, "startup clears the source terminal identity and keeps the boot identity");
    assert.match(setup.sessionStart(true, { kind: "answer", state: "stopped", reason: "never-started" }, "main").hint,
        /in a terminal/, "startup wording names a terminal");
    const missingEngine = "Jarvis could not start: hc-connect. Check the Jarvis session log.";
    assert.equal(setup.sessionStart(true, { kind: "answer", state: "failed", reason: "launch-failed", detail: missingEngine }, "main").hint,
        missingEngine, "the startup row forwards the package's engine refusal");
    cases += 3;

    // Execute the shipped Open and notice owners. The TUI capability
    // returns before launch completion, then delivers its documented result.
    const serviceFile = path.join(backend, "../Service.qml");
    const serviceSource = fs.readFileSync(serviceFile, "utf8");
    function taskOpenNotices(source) {
        const methods = ["taskOpened", "taskOpenFailed", "notice"].map(name => {
            const matches = [...source.matchAll(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
            assert.equal(matches.length, 1, "one shipped " + name + " method");
            return matches[0][0];
        }).join("\n");
        const task = "fixture-task_1";
        for (const [name, answer, reply, completion, failed] of [
            ["detach", "tmux", "ok", { code: 0, reason: null }, false],
            ["attach-ended", "tmux", "ok", { code: 1, reason: null }, true],
            ["launch-missing", "tmux", "ok", { code: null, reason: "launcher-missing" }, true],
            ["launch-failed", "tmux", "ok", { code: null, reason: "launcher-failed" }, true],
            ["record-vanished", "tmux", "ok", { code: null, reason: "vanished" }, true],
            ["immediate-refusal", "tmux", "refused: tui=task-view reason=launcher-missing", null, true],
            ["engine-detach", "engine", "ok", { code: 0, reason: null }, false],
            ["ended-refusal", "not-alive", "ok", null, true],
            ["floating", "floating", "ok", null, false]
        ]) {
            const notices = [], warnings = [], calls = [];
            let done;
            const shell = {
                tui: { run(name, args, callback) { calls.push([name, Array.from(args)]); done = callback; return reply; } },
                notify: { send(options) { notices.push(JSON.parse(JSON.stringify(options))); return "ok"; } }
            };
            vm.runInNewContext(methods + "\ntaskOpened(message);", {
                shell, locked: false, message: { answer, task }, console: { warn: text => warnings.push(text) }
            }, { filename: serviceFile });
            const tui = { tmux: "task-view", engine: "task-engine-view" }[answer];
            assert.deepEqual(calls, tui ? [[tui, [task]]] : [], name);
            if (completion !== null) {
                assert.equal(notices.length, 0, name + ": queued launch is not its outcome");
                assert.equal(warnings.length, 0, name + ": queued launch is quiet");
                assert.equal(typeof done, "function", name + ": completion is observed");
                done(completion);
            }
            assert.equal(notices.length, failed || answer === "floating" ? 1 : 0, name);
            assert.equal(warnings.length, failed ? 1 : 0, name);
            if (failed) {
                assert.equal(notices[0].tone, "danger", name);
                const reason = completion === null ? tui ? reply : answer
                    : completion.reason === null ? "exit-" + completion.code : completion.reason;
                // The smoke diagnostic collector consumes this keyed line.
                assert.equal(warnings[0], "jarvis: task-open=" + reason + " task=" + task, name);
            } else if (answer === "floating") assert.equal(notices[0].tone, "info", name);
        }
    }
    taskOpenNotices(serviceSource);
    cases += 9;
    for (const [name, needle, replacement] of [
        ["completion", '[message.task], result => {', '[message.task], undefined, result => {'],
        ["exit-failure", "result.code !== 0", "false"],
        ["reason-report", 'result.reason === null ? "exit-" + result.code : result.reason', '"exit-" + result.code'],
        ["detach-quiet", "result.code !== 0", "result.code === 0"],
        ["immediate-notice", 'if (reply !== "ok") taskOpenFailed(message.task, reply);', 'if (false) taskOpenFailed(message.task, reply);']
    ]) {
        assert.equal(serviceSource.split(needle).length, 2, name + " mutation match");
        assert.throws(() => taskOpenNotices(serviceSource.replace(needle, replacement)), assert.AssertionError, name + " must turn red");
        controls++;
    }

    // Execute the attach-only viewer against a private argv recorder.
    // The synthetic tmux command comes first on this test's PATH.
    const viewRoot = path.join(root, "task-view");
    const viewBin = path.join(viewRoot, "bin");
    const viewLog = path.join(viewRoot, "argv.json");
    const viewRuntime = path.join(viewRoot, "runtime");
    fs.mkdirSync(viewBin, { recursive: true });
    fs.mkdirSync(viewRuntime);
    const viewerFixture = `#!/usr/bin/env python3
import json, os, sys
with open(os.environ["VGS_TEST_TASK_VIEW_LOG"], "w") as output:
    json.dump(sys.argv[1:], output)
`;
    fs.writeFileSync(path.join(viewBin, "tmux"), viewerFixture, { mode: 0o755 });
    fs.writeFileSync(path.join(viewBin, "hc"), viewerFixture, { mode: 0o755 });
    const viewFile = path.join(backend, "../tui/task-view.sh");
    const viewSource = fs.readFileSync(viewFile, "utf8");
    function viewer(file) {
        const environment = { ...env, PATH: viewBin + ":" + env.PATH,
            XDG_RUNTIME_DIR: viewRuntime, VGS_TEST_TASK_VIEW_LOG: viewLog };
        const valid = ["fixture-task_1", "a".repeat(64)];
        for (const id of valid) {
            fs.rmSync(viewLog, { force: true });
            const result = cp.spawnSync("bash", [file, id], { env: environment, encoding: "utf8", timeout: 10000 });
            assert.equal(result.status, 0, result.stderr);
            assert.equal(result.stderr, "");
            assert.deepEqual(JSON.parse(fs.readFileSync(viewLog, "utf8")), ["-S",
                path.join(viewRuntime, "vgshell/jarvis/tmux.sock"), "attach-session", "-t", "=jarvis-" + id]);
        }
        const invalid = [[], [""], ["../task"], ["-task"], ["x;true"], ["x\nprivate"], ["a".repeat(65)], ["task", "extra"]];
        for (const args of invalid) {
            fs.rmSync(viewLog, { force: true });
            const result = cp.spawnSync("bash", [file, ...args], { env: environment, encoding: "utf8", timeout: 10000 });
            assert.equal(result.status, 2, JSON.stringify(args));
            assert.equal(result.stderr, "jarvis-task-view: arguments=id\n");
            assert.equal(fs.existsSync(viewLog), false, "a refused ID never invokes tmux");
        }
        cases += valid.length + invalid.length;
    }
    viewer(viewFile);
    for (const [name, needle, replacement] of [
        ["socket", "/vgshell/jarvis/tmux.sock", "/tmux.sock"],
        ["exact-target", '"=jarvis-$1"', '"jarvis-$1"'],
        ["id-only", "$# == 1", "$# -ge 1"],
        ["id-shape", "$1 =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$", "1 == 1"],
        ["id-bound", "{0,63}", "{0,127}"],
        ["argv", 'attach-session -t "=jarvis-$1"', 'attach-session -t "=jarvis-$1" "$1"']
    ]) {
        assert.equal(viewSource.split(needle).length, 2, "viewer " + name + " mutation match");
        const copy = path.join(viewRoot, name + ".sh");
        fs.writeFileSync(copy, viewSource.replace(needle, replacement));
        assert.throws(() => viewer(copy), assert.AssertionError, "viewer " + name + " must turn red");
        controls++;
    }

    {
        const id = "12345678-abcd-1234-abcd-123456789abc";
        const file = path.join(backend, "../tui/task-engine-view.sh");
        const environment = { ...env, PATH: viewBin + ":" + env.PATH, VGS_TEST_TASK_VIEW_LOG: viewLog };
        fs.rmSync(viewLog, { force: true });
        const result = cp.spawnSync("bash", [file, id], { env: environment, encoding: "utf8", timeout: 10000 });
        assert.equal(result.status, 0, result.stderr);
        assert.deepEqual(JSON.parse(fs.readFileSync(viewLog, "utf8")), ["attach", id.replace(/-/g, "")]);
        fs.rmSync(viewLog, { force: true });
        const refused = cp.spawnSync("bash", [file, "-" + id], { env: environment, encoding: "utf8", timeout: 10000 });
        assert.equal(refused.status, 2);
        assert.equal(fs.existsSync(viewLog), false, "an invalid ID never reaches hc");
        cases++;
    }

    // Real processes cross exec, a pipe and the producer's lock. Bound each wait.
    async function until(label, predicate, ms = 10000) {
        const deadline = Date.now() + ms;
        for (;;) {
            const value = await predicate();
            if (value) return value;
            if (Date.now() > deadline) assert.fail("timeout: " + label);
            await sleep(20);
        }
    }
    const readTask = (id, state = directories.state) => new Tasks.Store(state).read(id);
    const taskIds = (state = directories.state) => fs.existsSync(path.join(state, "tasks"))
        ? fs.readdirSync(path.join(state, "tasks")).filter(name => !name.startsWith(".")).sort() : [];
    // The launcher as a terminal runs it: in a session of its own.
    async function launch(file, spec) {
        const child = cp.spawn("python3", [file, "--spec", spec], { env, stdio: ["ignore", "pipe", "pipe"], detached: true });
        let stderr = "";
        child.stderr.on("data", chunk => { stderr += chunk; });
        const timer = setTimeout(() => child.kill("SIGKILL"), 20000);
        const [status, signal] = await once(child, "close");
        clearTimeout(timer);
        return { status, signal, stderr };
    }
    const groupState = pgid => { try { process.kill(-pgid, 0); return "present"; } catch (error) { return error.code; } };
    function producer(kind, id, data, state = directories.state) {
        const result = cp.spawnSync("node", [engine, "--state", state, id, kind],
            { env, input: JSON.stringify(data), encoding: "utf8", timeout: 10000 });
        assert.equal(result.status, 0, result.stderr);
    }

    // One world per scenario: a runner over the given modules, its ports and
    // what it did. mode/marker reach the fixture agent through its argv.
    function world(modules, options = {}) {
        const { Runner, Profiles } = modules;
        const seen = { kills: [], counts: [], failures: [], writes: [], opens: [], atStopped: [], display: [], launchers: [], prompts: [] };
        const launch = { mode: "children", marker: null };
        const row = account => ({ program: "fixture-agent", account, interrupt: { signal: "SIGINT" }, interruptMs: 300,
            argv: task => ["fixture-agent", launch.mode, launch.marker, task.brief] });
        const profiles = Profiles.table({ fixture: row({ variable: "FIXTURE_ACCOUNT" }), plain: row(null) });
        let runner = null;
        const display = { run(args) {
            seen.display.push(args);
            if (options.answer !== undefined) return Promise.resolve(options.answer);
            if (options.display !== undefined) return options.display(runner, args);
            // A terminal runs its command in a session of its own.
            const child = cp.spawn("python3", [path.join(backend, "task-run.py"), "--spec", args[0]],
                { env, stdio: ["ignore", "pipe", "pipe"], detached: true });
            // closed waits for the pipes too, which a surviving agent holds open.
            const entry = { child, stderr: "", closed: once(child, "close"), exited: once(child, "exit") };
            child.stderr.on("data", chunk => { entry.stderr += chunk; });
            child.on("close", () => runner.tuiState(false));
            seen.launchers.push(entry);
            launchers.push(child);
            runner.tuiState(true);
            return Promise.resolve("ok");
        } };
        runner = Runner.create({ directories: { ...directories, ...options.directories },
            engine: options.engine ?? engine, backend, profiles,
            settings: () => ({ taskTerminal: options.terminal ?? "floating" }), display,
            count: value => seen.counts.push(value), failed: error => seen.failures.push(error.message),
            promptsChanged: value => seen.prompts.push(value),
            accounts: (_agent, reference) => reference,
            environment: { ...env, XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR, XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME,
                XDG_STATE_HOME: process.env.XDG_STATE_HOME, VGSHELL_RUNNER_PID: "1", FIXTURE_SECRET: "x" },
            lookup: command => command === "fixture-agent" || (command === "tmux" && options.tmuxPresent !== false)
                || (command === "hc" && options.hc !== undefined),
            tmux: options.tmux ?? path.join(root, "bootstrap/tmux"),
            clock: { now: () => Date.now() + (options.offset ?? 0), set: setTimeout, clear: clearTimeout },
            processes: { ...Runner.PROCESSES, kill(target, signal) {
                seen.kills.push([target, signal]);
                if (options.onKill) options.onKill(target, signal);
                return Runner.PROCESSES.kill(target, signal);
            } },
            spawn: (file, args, spawnOptions) => {
                if (file === "hc" && options.hc !== undefined) return options.hc(args, spawnOptions);
                if (args[2] === "has-session") seen.opens.push(args);
                seen.writes.push(args.slice(3));
                if (options.beforeWrite) options.beforeWrite(args.slice(3));
                if (args[4] === "stopped") seen.atStopped.push(groupState(readTask(args[3], args[2]).identity.pgid));
                return spawnFixture(file, args, spawnOptions);
            } });
        runners.push(runner);
        if (options.tui !== "unknown") runner.tuiState(false);
        function start(args, mode = "children", release = () => "send") {
            launch.mode = mode;
            launch.marker = path.join(marks, String(++marker));
            const executor = runner.executor(async (...values) => release(...values));
            return new Promise(resolve => executor.start(Object.freeze({ id: "task.start",
                args: { goal: "Fixture goal", cwd, ...args } }), resolve)).then(answer => ({ ...answer,
                result: JSON.parse(answer.content), marker: launch.marker }));
        }
        async function started(answer) {
            assert.equal(answer.outcome, "completed", answer.content);
            const task = await until("started " + answer.result.task, () => {
                const record = readTask(answer.result.task);
                return record.process.kind === "alive" && record;
            }).catch(error => {
                throw new assert.AssertionError({ message: error.message + " launchers="
                    + JSON.stringify(seen.launchers.map(entry => entry.stderr)) });
            });
            groups.add(task.identity.pgid);
            const agent = await until("agent marker", () => fs.existsSync(answer.marker)
                && JSON.parse(fs.readFileSync(answer.marker, "utf8")));
            return { task, agent };
        }
        return { runner, seen, start, started, profiles };
    }
    const current = { Runner: require(path.join(backend, "TaskRunner.js")), Profiles: require(path.join(backend, "AgentProfiles.js")) };

    // A write larger than the pipe forces EPIPE when this child exits without reading.
    {
        const source = fs.readFileSync(__filename, "utf8");
        const start = "function " + "spawnFixture(";
        const end = "\nasync function inside()";
        assert.equal(source.split(start).length - 1, 1);
        assert.equal(source.split(end).length - 1, 1);
        const fixture = source.slice(source.indexOf(start), source.indexOf(end));
        const script = path.join(root, "spawn-fixture.cjs");
        const harness = `
const assert = require("node:assert/strict");
const cp = require("node:child_process");
${fixture}
const injected = process.argv[2] === "EIO";
if (injected) {
    const spawn = cp.spawn;
    cp.spawn = (...args) => {
        const child = spawn(...args);
        process.nextTick(() => child.stdin.destroy(Object.assign(new Error("fixture stdin"), { code: "EIO" })));
        return child;
    };
}
const answer = spawnFixture("python3", ["-I", "-c", "import os; os._exit(23)"],
    { env: { PATH: process.env.PATH, HOME: process.env.HOME, LANG: "C.UTF-8" }, input: Buffer.alloc(1024 * 1024) });
(async () => {
    if (injected) await assert.rejects(answer, { code: "EIO" });
    else assert.deepEqual(await answer, { code: 23, signal: null, stdout: "", stderr: "" });
})().catch(error => { console.error(error); process.exitCode = 1; });
`;
        const run = (text, kind) => {
            fs.writeFileSync(script, text);
            const result = cp.spawnSync(process.execPath, [script, kind], { env, encoding: "utf8", timeout: 10000 });
            assert.equal(result.error, undefined, result.stderr);
            assert.equal(result.signal, null, result.stderr);
            return result;
        };
        for (const kind of ["EPIPE", "EIO"]) {
            const good = run(harness, kind);
            assert.equal(good.status, 0, good.stderr);
            assert.equal(good.stdout, "");
            assert.equal(good.stderr, "");
            cases++;
        }
        const handler = 'child.stdin.on("error", error => { if (error.code !== "EPIPE") reject(error); });';
        const guard = 'if (error.code !== "EPIPE")';
        for (const [name, kind, needle, replacement, expected] of [
            ["stdin-early-exit", "EPIPE", handler, "", /code: 'EPIPE'/],
            ["stdin-other-error", "EIO", guard, 'if (false && error.code !== "EPIPE")', /ERR_ASSERTION/]
        ]) {
            assert.equal(harness.split(needle).length - 1, 1, name + " match");
            const mutant = harness.replace(needle, replacement);
            assert.notEqual(mutant, harness);
            const bad = run(mutant, kind);
            assert.equal(bad.status, 1, bad.stderr);
            assert.match(bad.stderr, expected);
            console.log("test-jarvis-task-runner: control=" + name + " killed");
            controls++;
        }
        fs.rmSync(script);
    }

    // Each control loads a private backend copy with one planted defect.
    async function control(name, file, needle, replacement, check) {
        const source = fs.readFileSync(path.join(backend, file), "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + " match");
        const changed = source.replace(needle, replacement);
        assert.notEqual(changed, source);
        const copy = path.join(root, "control-" + name);
        fs.mkdirSync(copy);
        for (const entry of ["Tasks.js", "task-event", "TaskRelay.js", "claude-hook", "TaskRunner.js", "AgentProfiles.js", "task-run.py",
            "Policy.js", "Tools.js", "Redact.js"])
            fs.copyFileSync(path.join(backend, entry), path.join(copy, entry));
        fs.writeFileSync(path.join(copy, file), changed);
        await assert.rejects(async () => check({ Runner: require(path.join(copy, "TaskRunner.js")),
            Profiles: require(path.join(copy, "AgentProfiles.js")), copy }), error => {
            assert.ok(error instanceof assert.AssertionError, name + " must turn red, not crash: " + error.stack);
            console.log("test-jarvis-task-runner: control=" + name + " killed by=" + JSON.stringify(error.message.split("\n")[0]));
            return true;
        });
        for (const runner of runners) runner.close();
        for (const child of launchers) if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
        // A launcher ended here may not have consumed its spec yet.
        fs.rmSync(path.join(directories.runtime, "tasks"), { recursive: true, force: true });
        // A mutant can leave a launched task this suite never read: end every
        // recorded live group by its recorded pgid.
        for (const task of new Tasks.Store(directories.state).list())
            if (task.process.kind === "alive") groups.add(task.identity.pgid);
        for (const pgid of groups) try { process.kill(-pgid, "SIGKILL"); } catch (error) { if (error.code !== "ESRCH") throw error; }
        controls++;
    }

    // Acceptance 2: one floating task at a time, refused before any record.
    async function oneFloating(modules) {
        const w = world(modules);
        const first = await w.started(await w.start({ agent: "fixture" }));
        const before = taskIds();
        const second = await w.start({ agent: "fixture" });
        assert.equal(second.outcome, "failed", "a second floating start is refused");
        assert.equal(second.result.reason, "task-floating-display-busy");
        assert.deepEqual(taskIds(), before, "a refused floating start creates no record");
        assert.equal(w.seen.display.length, 1);
        assert.equal(await w.runner.stop(first.task.id), "stopped");
        await w.seen.launchers[0].closed;
        const third = await w.started(await w.start({ agent: "fixture" }));
        assert.equal(await w.runner.stop(third.task.id), "stopped");
        await w.seen.launchers[1].closed;
        assert.deepEqual(w.seen.failures, []);
        w.runner.close();
        cases++;
    }
    await oneFloating(current);
    await control("floating-one-at-a-time", "TaskRunner.js",
        'if (kind === "floating" && tui !== "idle") return { reason: "floating-display-busy" };', "", oneFloating);

    async function openEnded(modules) {
        const w = world(modules);
        const id = "open-ended-" + (++marker);
        producer("create", id, { goal: "Ended fixture", cwd, agent: "fixture", account: "" });
        producer("exited", id, { code: 0 });
        assert.equal(await w.runner.open(id), "not-alive");
        assert.deepEqual(w.seen.opens, [], "ended task never runs has-session");
        assert.equal(await w.runner.open("no-such-open-task"), "task-unknown");
        w.runner.close();
        assert.equal(await w.runner.open(id), "daemon-ending");
        cases++;
    }
    await openEnded(current);
    await control("open-alive", "TaskRunner.js", 'if (task.process.kind !== "alive") return "not-alive";', "", openEnded);
    {
        const w = world(current);
        const { task } = await w.started(await w.start({ agent: "fixture" }));
        for (let press = 1; press <= 2; press++) {
            assert.equal(await w.runner.open(task.id), "floating");
            assert.equal(w.seen.opens.length, press);
            assert.deepEqual(w.seen.opens.at(-1), ["-S", path.join(directories.runtime, "tmux.sock"), "has-session", "-t", "=jarvis-" + task.id]);
        }
        assert.equal(await w.runner.stop(task.id), "stopped");
        await w.seen.launchers[0].closed;
        w.runner.close();
        cases++;
    }

    // Reports apply in message order: a run that ended before the reply's
    // continuation ran leaves the display idle, not busy.
    async function replyOrder(modules) {
        const w = world(modules, { display: (runner, args) => {
            runner.tuiState(true);
            runner.tuiState(false);
            return Promise.resolve("ok");
        } });
        try {
            const first = await w.start({ agent: "fixture" });
            assert.equal(first.outcome, "completed", first.content);
            const second = await w.start({ agent: "fixture" });
            assert.equal(second.outcome, "completed", "a reply cannot overwrite a later idle report: " + second.content);
        } finally {
            // This display runs no launcher, so no spec was consumed.
            for (const [spec] of w.seen.display) fs.rmSync(spec, { force: true });
        }
        w.runner.close();
        cases++;
    }
    await replyOrder(current);
    await control("reply-order", "TaskRunner.js", "if (reports === before) tui = \"busy\";", "tui = \"busy\";", replyOrder);

    // Acceptance 1: stopped is written only after the group reads empty. The
    // launcher is held stopped, so the killed leader stays an unreaped zombie
    // in its group until the launcher resumes.
    async function stopAfterEmpty(modules, resume = true) {
        let launcher = null, killed = false, resumed = false;
        // Resume on the first empty read after SIGKILL, not after a delay.
        const w = world(modules, { onKill: (target, signal) => {
            if (signal === "SIGKILL") killed = true;
            else if (signal === 0 && killed && resume && !resumed) { resumed = true; launcher.kill("SIGCONT"); }
        } });
        const { task, agent } = await w.started(await w.start({ agent: "fixture" }, "ignore-term"));
        launcher = w.seen.launchers[0].child;
        assert.equal(agent.children.length, 2);
        for (const pid of agent.children) assert.equal(fs.readFileSync("/proc/" + pid + "/stat", "utf8").split(") ")[1].split(" ")[2], String(task.identity.pgid));
        launcher.kill("SIGSTOP");
        const answer = await w.runner.stop(task.id);
        assert.deepEqual(w.seen.kills.filter(([, signal]) => signal !== 0),
            [[-task.identity.pgid, "SIGINT"], [-task.identity.pgid, "SIGTERM"], [-task.identity.pgid, "SIGKILL"]]);
        if (!resume) {
            assert.equal(answer, "stop-incomplete");
            assert.equal(readTask(task.id).process.kind, "alive", "an incomplete stop writes nothing");
            assert.equal(groupState(task.identity.pgid), "present");
            launcher.kill("SIGCONT");
        } else {
            assert.equal(answer, "stopped");
            assert.deepEqual(w.seen.atStopped, ["ESRCH"], "stopped follows the empty read");
        }
        await w.seen.launchers[0].closed;
        await until("launcher exit record", () => readTask(task.id).events.some(event => event.kind === "exited"));
        const record = readTask(task.id);
        assert.deepEqual(record.events.find(event => event.kind === "exited").data, { code: 137 });
        assert.equal(record.state, resume ? "stopped" : "failed");
        for (const pid of [agent.leader, ...agent.children]) await until("reaped " + pid, () => !fs.existsSync("/proc/" + pid));
        w.runner.close();
        cases++;
    }
    await stopAfterEmpty(current);
    await control("stopped-after-empty", "TaskRunner.js", "const probe = await settle(task.identity.pgid, window);",
        'const probe = signal === "SIGKILL" ? "empty" : await settle(task.identity.pgid, window);', stopAfterEmpty);
    await stopAfterEmpty(current, false);

    // Held Claude hooks run as recorded group leaders. A stopped hook cannot
    // remove its own prompt when only SIGKILL ends it; the controller owns it.
    async function stoppedPrompts(modules) {
        const Relay = require(path.join(modules.copy ?? backend, "TaskRelay.js"));
        const hook = path.join(modules.copy ?? backend, "claude-hook");
        const prompts = path.join(directories.runtime, "prompts");
        for (const [kind, frozen] of [["permission", false], ["question", false], ["permission", true], ["question", true]]) {
            const id = "held-stop-" + (++marker);
            const event = kind === "permission" ? "PermissionRequest" : "Stop";
            const input = { session_id: "fixture", transcript_path: "/fixture", cwd,
                hook_event_name: event, ...(kind === "permission" ? { tool_name: "Bash", tool_input: {} }
                    : { stop_hook_active: false, last_assistant_message: "Which\u202ebranch?" }) };
            const answer = kind === "permission" ? { v: 1, kind: "allow" } : { v: 1, kind: "reply", text: "main" };
            producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
            const child = cp.spawn(process.execPath, [hook, "--state", directories.state, "--prompts", prompts,
                "--window", "600000", id, event], { env, detached: true });
            const ended = once(child, "close");
            child.stdout.resume();
            child.stderr.resume();
            const deadline = setTimeout(() => child.kill("SIGKILL"), 20000);
            let w = world(modules);
            try {
                const stat = await modules.Runner.PROCESSES.stat(child.pid);
                groups.add(stat.pgid);
                producer("started", id, { pid: child.pid, ...stat });
                child.stdin.end(JSON.stringify(input));
                const prompt = await until("held " + kind, () => w.runner.held().find(item => item.task === id));
                assert.equal(prompt.kind, kind);
                if (kind === "question") assert.equal(prompt.text, "Which branch?", "an unseen character shows as a space");
                await w.runner.observe();
                assert.ok(w.seen.prompts.at(-1).some(item => item.id === prompt.id));
                w.runner.close();
                assert.equal(Relay.present(prompts, prompt), true, "daemon teardown preserves the live hook's prompt");
                w = world(modules);
                assert.ok(w.runner.held().some(item => item.id === prompt.id));
                await w.runner.observe();
                assert.ok(w.seen.prompts.at(-1).some(item => item.id === prompt.id));
                if (frozen) process.kill(child.pid, "SIGSTOP");
                assert.equal(await w.runner.stop(id), "stopped");
                assert.equal(groupState(stat.pgid), "ESRCH");
                assert.equal(w.runner.answer(id, prompt.id, answer), "prompt-unknown", "a stopped hook cannot accept an answer");
                assert.equal(Relay.present(prompts, prompt), false);
                assert.equal(fs.existsSync(path.join(prompts, id + "." + prompt.id + ".answer.json")), false);
                assert.equal(readTask(id).process.kind, "stopped");
                await w.runner.observe();
                assert.equal(w.runner.held().some(item => item.task === id), false);
                assert.equal(w.seen.prompts.at(-1).some(item => item.task === id), false, "publication removes the stopped prompt");
                assert.ok(w.seen.kills.some(([, signal]) => signal === (frozen ? "SIGKILL" : "SIGINT")));
                cases++;
            } finally {
                clearTimeout(deadline);
                w.runner.close();
                if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
                await ended;
                Relay.withdrawTask(prompts, id);
            }
        }
    }
    await stoppedPrompts(current);
    await control("stopped-prompts", "TaskRunner.js", "        Relay.withdrawTask(prompts, id);",
        "        if (false) Relay.withdrawTask(prompts, id);", stoppedPrompts);

    // The profile's interrupt, then SIGTERM once interruptMs passes.
    {
        const w = world(current);
        const { task } = await w.started(await w.start({ agent: "fixture" }, "ignore-int"));
        const [answer, again] = await Promise.all([w.runner.stop(task.id), w.runner.stop(task.id)]);
        assert.deepEqual([answer, again], ["stopped", "stop-in-flight"]);
        assert.deepEqual(w.seen.kills.filter(([, signal]) => signal !== 0).map(([, signal]) => signal), ["SIGINT", "SIGTERM"]);
        await w.seen.launchers[0].closed;
        assert.equal(readTask(task.id).state, "stopped");
        assert.equal(await w.runner.stop(task.id), "not-alive");
        assert.equal(await w.runner.stop("absent-task"), "task-unknown");
        w.runner.close();
        cases += 3;
    }

    // Identity is read before every signal: a reused pid or a dead group
    // ends as lost, and nothing is signalled.
    async function identityGate(modules) {
        const bystander = cp.spawn("sleep", ["30"], { detached: true, stdio: "ignore" });
        const exited = once(bystander, "exit");
        try {
            const stat = fs.readFileSync("/proc/" + bystander.pid + "/stat", "utf8").split(") ")[1].split(" ");
            const id = "reused-" + bystander.pid;
            producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
            producer("started", id, { pid: bystander.pid, pgid: Number(stat[2]), sid: Number(stat[3]), startTime: "1" });
            const w = world(modules);
            assert.equal(await w.runner.stop(id), "identity-mismatch", "a reused leader pid is not this task");
            assert.deepEqual(w.seen.kills, [], "no signal reaches a group whose identity failed");
            assert.equal(readTask(id).process.kind, "lost");
            assert.equal(groupState(bystander.pid), "present");
            w.runner.close();
            cases++;
        } finally { bystander.kill("SIGKILL"); await exited; }
    }
    await identityGate(current);
    await control("identity-before-signal", "TaskRunner.js", "const seen = await identity(task);", 'const seen = "match";', identityGate);
    {
        const gone = cp.spawn("true", [], { detached: true, stdio: "ignore" });
        const stat = fs.readFileSync("/proc/" + gone.pid + "/stat", "utf8").split(") ")[1].split(" ");
        await once(gone, "exit");
        producer("create", "ended-group", { goal: "Fixture goal", cwd, agent: "unknown-agent", account: "" });
        producer("started", "ended-group", { pid: gone.pid, pgid: Number(stat[2]), sid: Number(stat[3]), startTime: stat[19] });
        const w = world(current);
        assert.equal(await w.runner.stop("ended-group"), "already-ended");
        assert.deepEqual(w.seen.kills, []);
        assert.equal(readTask("ended-group").state, "lost", "an empty group before any signal is not a stop");
        w.runner.close();
        cases++;
    }

    // A gone process whose stat fields identify a group that no longer exists.
    async function goneIdentity() {
        const gone = cp.spawn("true", [], { detached: true, stdio: "ignore" });
        const stat = fs.readFileSync("/proc/" + gone.pid + "/stat", "utf8").split(") ")[1].split(" ");
        await once(gone, "exit");
        return { pid: gone.pid, pgid: Number(stat[2]), sid: Number(stat[3]), startTime: stat[19] };
    }

    // lost is compare-and-set: when the launcher's exit lands between the
    // controller's read and its lost, the producer answers stale and the
    // controller reads the task again instead of failing.
    async function staleLost(modules) {
        const ids = ["race-observe-" + (++marker), "race-stop-" + marker];
        for (const id of ids) {
            producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
            producer("started", id, await goneIdentity());
        }
        const landed = new Set();
        const w = world(modules, { beforeWrite: ([id, kind]) => {
            if (kind === "lost" && ids.includes(id) && !landed.has(id)) {
                landed.add(id);
                producer("exited", id, { code: 0 });
            }
        } });
        assert.equal(await w.runner.stop(ids[1]), "not-alive", "a stop that met the exit reads the task again");
        await w.runner.observe();
        for (const id of ids) assert.deepEqual(readTask(id).process, { kind: "exited", code: 0 }, id);
        assert.deepEqual(w.seen.failures, []);
        w.runner.close();
        cases += 2;
    }
    await staleLost(current);
    await control("stale-lost", "TaskRunner.js", 'if (answer !== null && answer.reason === "stale" && kind === "lost") return "stale";',
        "void 0;", staleLost);

    // The member rule: with the leader gone, the group's members in the
    // recorded session that started after it are the task's, and a stop ends them.
    async function members(modules) {
        const w = world(modules);
        const { task, agent } = await w.started(await w.start({ agent: "fixture" }));
        const launcher = w.seen.launchers[0];
        launcher.child.kill("SIGKILL");
        await launcher.exited;
        process.kill(agent.leader, "SIGKILL");
        await until("leader reaped", () => !fs.existsSync("/proc/" + agent.leader));
        assert.equal(readTask(task.id).process.kind, "alive");
        assert.equal(await w.runner.stop(task.id), "stopped", "members of a gone leader are the task's");
        assert.deepEqual(w.seen.kills.filter(([, signal]) => signal !== 0), [[-task.identity.pgid, "SIGINT"]]);
        for (const pid of agent.children) await until("member ended " + pid, () => !fs.existsSync("/proc/" + pid));
        w.runner.close();
        cases++;
    }
    await members(current);
    await control("member-rule", "TaskRunner.js", '>= BigInt(startTime))\n            ? "match" : "mismatch";',
        '>= BigInt(startTime))\n            ? "mismatch" : "mismatch";', members);
    async function memberSession(modules) {
        const bystander = cp.spawn("sleep", ["30"], { detached: true, stdio: "ignore" });
        const exited = once(bystander, "exit");
        try {
            const stat = fs.readFileSync("/proc/" + bystander.pid + "/stat", "utf8").split(") ")[1].split(" ");
            const id = "other-session-" + (++marker);
            producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
            producer("started", id, { ...await goneIdentity(), pgid: bystander.pid, sid: Number(stat[3]) + 1, startTime: "1" });
            const w = world(modules);
            assert.equal(await w.runner.stop(id), "identity-mismatch", "a member of another session is not the task's");
            assert.deepEqual(w.seen.kills, []);
            assert.equal(groupState(bystander.pid), "present");
            assert.equal(readTask(id).process.kind, "lost");
            w.runner.close();
            cases++;
        } finally { bystander.kill("SIGKILL"); await exited; }
    }
    await memberSession(current);
    await control("member-session", "TaskRunner.js", "members.every(member => member.sid === sid && ",
        "members.every(member => ", memberSession);

    // A leader's exit leaves its background children in the group: a stop
    // still admits the exited task and ends them.
    async function orphans(modules) {
        const w = world(modules);
        const answer = await w.start({ agent: "fixture" }, "orphan");
        const [status] = await w.seen.launchers[0].exited;
        assert.equal(status, 0);
        const task = readTask(answer.result.task);
        const agent = JSON.parse(fs.readFileSync(answer.marker, "utf8"));
        groups.add(task.identity.pgid);
        assert.deepEqual(task.process, { kind: "exited", code: 0 });
        assert.equal(groupState(task.identity.pgid), "present");
        assert.equal(await w.runner.stop(task.id), "stopped", "an exited task's surviving members stop");
        assert.equal(readTask(task.id).state, "stopped");
        for (const pid of agent.children) await until("orphan ended " + pid, () => !fs.existsSync("/proc/" + pid));
        assert.equal(await w.runner.stop(task.id), "not-alive");
        w.runner.close();
        cases++;
    }
    await orphans(current);
    await control("exited-members", "TaskRunner.js",
        'if (!alive && (task.process.kind !== "exited" || task.identity === null)) return "not-alive";',
        'if (!alive) return "not-alive";', orphans);

    // Past the event ceiling a stop and the launcher's exit go to the noisy
    // marker; both count as recorded, and neither fails the daemon.
    async function capped(modules) {
        const w = world(modules);
        const { task } = await w.started(await w.start({ agent: "fixture" }));
        seedTaskEvents(path.join(directories.state, "tasks", task.id, "events"), 2000, 2);
        assert.equal(await w.runner.stop(task.id), "stopped", "a stop past the event ceiling is recorded");
        const [status] = await w.seen.launchers[0].closed;
        assert.equal(status, 0);
        const record = readTask(task.id);
        assert.deepEqual([record.process.kind, record.noisy, record.terminal.kind], ["stopped", true, "stopped"]);
        assert.deepEqual(w.seen.failures, []);
        w.runner.close();
        cases++;
    }
    await capped(current);
    await control("capped-stop", "TaskRunner.js", 'answer.reason === "event-count" && Tasks.terminalKind(kind)', "false", capped);

    // Observation: lost where due, a stale spec removed, the live count published.
    async function observation(modules) {
        const bystander = cp.spawn("sleep", ["30"], { detached: true, stdio: "ignore" });
        const exited = once(bystander, "exit");
        const state = path.join(root, "state/observe-" + (++marker));
        try {
            const stat = fs.readFileSync("/proc/" + bystander.pid + "/stat", "utf8").split(") ")[1].split(" ");
            for (const id of ["mismatch", "stale"])
                producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" }, state);
            producer("started", "mismatch", { pid: bystander.pid, pgid: Number(stat[2]), sid: Number(stat[3]), startTime: "1" }, state);
            const spec = path.join(root, "run/observe/tasks/stale.json");
            fs.mkdirSync(path.dirname(spec), { recursive: true });
            fs.writeFileSync(spec, "{}", { mode: 0o600 });
            const old = new Tasks.Store(state).read("stale").createdAt;
            const w = world(modules, { directories: { state, runtime: path.join(root, "run/observe") },
                offset: 31000 - (Date.now() - old) });
            await w.runner.observe();
            assert.equal(readTask("mismatch", state).state, "lost", "observation writes lost on an identity mismatch");
            assert.equal(readTask("stale", state).state, "lost");
            assert.equal(fs.existsSync(spec), false, "a stale spec is removed");
            assert.equal(groupState(bystander.pid), "present");
            assert.deepEqual(w.seen.kills, []);
            w.runner.close();
            cases++;
        } finally { bystander.kill("SIGKILL"); await exited; }
    }
    await observation(current);
    await control("observe-identity", "TaskRunner.js", 'if (stopping.has(task.id) || await identity(task) === "match") live++;',
        "if (true) live++;", observation);
    {
        const state = path.join(root, "state/count");
        producer("create", "young", { goal: "Fixture goal", cwd, agent: "fixture", account: "" }, state);
        const w = world(current, { directories: { state } });
        await w.runner.observe();
        assert.deepEqual(w.seen.counts, [1], "a starting task inside the launch window is live");
        assert.equal(readTask("young", state).state, "starting");
        // A task TUI's end is observed at once.
        producer("lost", "young", { seq: 0 }, state);
        w.runner.tuiState(true);
        w.runner.tuiState(false);
        await until("count after the TUI ended", () => w.seen.counts.length === 2);
        assert.deepEqual(w.seen.counts, [1, 0]);
        w.runner.close();
        cases += 2;
    }

    // tmux: a private -S socket in the runtime directory, any number of tasks.
    {
        const w = world(current, { terminal: "tmux" });
        const tmux = args => cp.spawnSync(path.join(root, "bootstrap/tmux"),
            ["-S", path.join(directories.runtime, "tmux.sock"), ...args], { env, encoding: "utf8", timeout: 10000 });
        const one = await w.started(await w.start({ agent: "fixture", account: path.join(root, "account") }));
        const two = await w.started(await w.start({ agent: "plain" }));
        for (const { task, agent } of [one, two]) {
            assert.equal(tmux(["has-session", "-t", "jarvis-" + task.id]).status, 0);
            const previous = w.seen.opens.length;
            assert.equal(await w.runner.open(task.id), "tmux");
            assert.equal(w.seen.opens.length, previous + 1, "one has-session per press");
            assert.deepEqual(w.seen.opens.at(-1), ["-S", path.join(directories.runtime, "tmux.sock"), "has-session", "-t", "=jarvis-" + task.id]);
            const [pgid, sid] = fs.readFileSync("/proc/" + agent.leader + "/stat", "utf8").split(") ")[1].split(" ").slice(2, 4);
            assert.deepEqual([task.identity.pid, task.identity.pgid, task.identity.sid], [agent.leader, Number(pgid), Number(sid)]);
            assert.equal(agent.cwd, cwd);
            assert.ok(Object.hasOwn(agent.env, "TERM"), "the pane's TERM reaches the agent");
            assert.equal(Object.hasOwn(agent.env, "VGSHELL_RUNNER_PID") || Object.hasOwn(agent.env, "FIXTURE_SECRET"), false);
        }
        assert.equal(one.agent.env.FIXTURE_ACCOUNT, path.join(root, "account"));
        assert.equal(Object.hasOwn(two.agent.env, "FIXTURE_ACCOUNT"), false);
        assert.equal(fs.statSync(path.join(directories.runtime, "tmux.sock")).isSocket(), true);
        assert.equal(fs.statSync(directories.runtime).mode & 0o777, 0o700);
        assert.deepEqual(w.seen.display, [], "tmux tasks never open the floating TUI");
        for (const { task } of [one, two]) assert.equal(await w.runner.stop(task.id), "stopped");
        for (const { task } of [one, two])
            await until("tmux session ends", () => tmux(["has-session", "-t", "jarvis-" + task.id]).status !== 0);
        tmux(["kill-server"]);
        w.runner.close();
        cases++;
    }

    async function engineTasks(modules, run) {
        const requests = [];
        const w = world(modules, { terminal: "auto", tmuxPresent: false, hc: async (args, options) => {
            requests.push(args);
            return run(args, options);
        } });
        try {
            const active = [];
            for (const agent of ["fixture", "plain"]) {
                const answer = await w.start({ agent });
                assert.equal(answer.outcome, "completed", answer.content);
                const { task: id, terminal } = answer.result;
                assert.equal(terminal, "engine", "auto picks hc when available");
                assert.deepEqual(requests.filter(([verb]) => verb === "run").at(-1),
                    ["run", "--json", "--bg", "--no-parent", "--rm", "--cwd", cwd, "--name", id.replace(/-/g, ""), "--label", "vgs.task=" + id],
                    "the engine's shell entry gets no explicit program");
                active.push((await w.started(answer)).task);
            }
            assert.deepEqual(w.seen.display, [], "engine tasks never open the floating TUI");
            w.runner.tuiState(true);
            for (const task of active) {
                assert.equal(readTask(task.id).process.kind, "alive", "both terminals run at once");
                assert.equal(await w.runner.open(task.id), "engine");
            }
            for (const task of active) assert.equal(await w.runner.stop(task.id), "stopped");
        } finally { w.runner.close(); }
    }

    function fakeEngine() {
        const terminals = new Map();
        return async (args, options) => {
            const reply = value => ({ code: 0, signal: null, stdout: JSON.stringify(value), stderr: "" });
            const verb = args[0];
            if (verb === "run") {
                const name = args[args.indexOf("--name") + 1];
                const id = args[args.indexOf("--label") + 1].split("=")[1];
                const terminal = { name, state: "live", labels: { "vgs.task": id } };
                terminals.set(name, terminal);
                return reply(terminal);
            }
            if (verb === "send") {
                const child = cp.spawn("bash", ["-c", args.at(-1)], { env: options.env, stdio: "ignore", detached: true });
                launchers.push(child);
                await once(child, "spawn");
                return reply({ sent: true });
            }
            if (verb === "get") return reply(terminals.get(args.at(-1)));
            assert.fail("unexpected engine request " + verb);
        };
    }

    await engineTasks(current, fakeEngine());
    await control("engine-default-shell", "TaskRunner.js", '"--label", "vgs.task=" + id]',
        '"--label", "vgs.task=" + id, "bash"]', modules => engineTasks(modules, fakeEngine()));
    cases++;
    if (process.argv[3] === "--engine") {
        assert.equal(spawnSyncTool("bash", ["-c", "command -v tmux"]).status, 1, "tmux is absent from PATH");
        const config = path.join(process.env.XDG_CONFIG_HOME, "herdr-core");
        const socket = path.join(process.env.XDG_RUNTIME_DIR, "hc.sock");
        const shellEntry = path.join(root, "shell-entry");
        const receipt = path.join(root, "shell-entry-receipt");
        fs.mkdirSync(config);
        fs.writeFileSync(shellEntry, '#!/bin/bash\nprintf "shell\\n" >> "$1"\nexec /bin/bash --noprofile --norc\n', { mode: 0o700 });
        fs.writeFileSync(path.join(config, "config.toml"), `socket = ${JSON.stringify(socket)}\nshell = ${JSON.stringify([shellEntry, receipt])}\nnotes = false\n`);
        const started = spawnSyncTool("hc", ["server", "start"]);
        assert.equal(started.status, 0, started.stderr);
        try {
            await engineTasks(current, (args, options) => spawnFixture("hc", args, options));
            assert.equal(fs.readFileSync(receipt, "utf8"), "shell\nshell\n");
            const listing = spawnSyncTool("hc", ["ls", "--json"]);
            assert.equal(listing.status, 0, listing.stderr);
            assert.equal(JSON.parse(listing.stdout).terminals.length, 0, "the engine has no live task terminals after Stop");
            console.log("test-jarvis-task-runner: two scratch engine tasks used the configured shell and stopped with no tmux on PATH");
        } finally {
            const ended = spawnSyncTool("hc", ["server", "stop"]);
            assert.equal(ended.status, 0, ended.stderr);
        }
    }

    // Launch refusals: before a record where the start is refused, and a lost
    // record with no spec left behind where the launch itself failed.
    async function refused(options, args, reason, release, record) {
        const w = world(current, options);
        const before = taskIds();
        const answer = await w.start(args, "children", release);
        assert.equal(answer.outcome, "failed");
        assert.equal(answer.result.reason, reason);
        const added = taskIds().filter(id => !before.includes(id));
        assert.equal(added.length, record ? 1 : 0, reason);
        if (record) assert.equal(readTask(added[0]).state, "lost");
        assert.deepEqual(fs.existsSync(path.join(directories.runtime, "tasks"))
            ? fs.readdirSync(path.join(directories.runtime, "tasks")) : [], [], "no spec is left behind: " + reason + " "
            + (fs.existsSync(path.join(directories.runtime, "tasks")) ? fs.readdirSync(path.join(directories.runtime, "tasks"))
                .map(name => fs.readFileSync(path.join(directories.runtime, "tasks", name), "utf8").slice(0, 400)).join(" | ") : ""));
        w.runner.close();
        cases++;
    }
    await refused({ terminal: "tmux", tmuxPresent: false }, { agent: "fixture" }, "task-tmux-missing", undefined, false);
    await refused({}, { agent: "absent" }, "task-agent-unavailable", undefined, false);
    await refused({}, { agent: "plain", account: "/account" }, "task-account-unsupported", undefined, false);
    await refused({}, { agent: "fixture" }, "task-release-refused", () => "withhold", false);
    await refused({ tui: "unknown" }, { agent: "fixture" }, "task-floating-display-busy", undefined, false);
    await refused({ answer: "refused: tui=task reason=busy" }, { agent: "fixture" }, "task-floating-display-busy", undefined, true);
    await refused({ answer: "refused: tui=task reason=launcher-missing" }, {}, "task-floating-launch-refused", undefined, true);
    await refused({ terminal: "tmux", tmux: path.join(root, "tools/false") }, { agent: "fixture" }, "task-tmux-failed", undefined, true);
    async function engineLostStart(modules) {
        const requests = [];
        const w = world(modules, { terminal: "auto", tmuxPresent: false, hc: async args => {
            requests.push(args);
            return args[0] === "run" ? { code: null, signal: "SIGKILL", stdout: "", stderr: "" }
                : { code: 0, signal: null, stdout: "{}", stderr: "" };
        } });
        try {
            const answer = await w.start({ agent: "fixture" });
            assert.equal(answer.outcome, "failed");
            assert.equal(answer.result.reason, "task-engine-failed");
            const name = requests[0][requests[0].indexOf("--name") + 1];
            assert.deepEqual(requests.slice(1), [["kill", "--json", name]], "a timed-out start closes the terminal it may have made");
        } finally { w.runner.close(); }
    }
    await engineLostStart(current);
    await control("engine-lost-start", "TaskRunner.js", 'await hc(["kill", "--json", name]);', "", engineLostStart);
    cases++;
    {
        const w = world(current, { terminal: "auto", tmuxPresent: false });
        const { task } = await w.started(await w.start({}));
        assert.equal(task.agent, "fixture", "the first available profile is chosen");
        assert.equal(w.seen.display.length, 1, "auto without tmux opens the floating TUI");
        assert.equal(await w.runner.stop(task.id), "stopped");
        await w.seen.launchers[0].closed;
        const router = Router.create({ session: {}, state: () => ({}), dispatch() {}, context: () => ({}), audit: {}, result() {} });
        assert.doesNotThrow(() => router.register("task", w.runner.executor(() => "send")));
        assert.throws(() => w.runner.executor(null), { message: "jarvis: task=release-port" });
        w.runner.close();
        cases++;
    }
    {
        const w = world(current, { terminal: "floating", tmuxPresent: false,
            hc: () => assert.fail("explicit floating starts no engine terminal") });
        const { task } = await w.started(await w.start({}));
        assert.equal(w.seen.display.length, 1, "explicit floating opens the floating TUI with hc installed");
        assert.equal(await w.runner.stop(task.id), "stopped");
        await w.seen.launchers[0].closed;
        w.runner.close();
        cases++;
    }

    // The brief's own report command records the outcome, through paths that
    // need quoting, with no hand-written producer call.
    async function brief(modules) {
        const state = path.join(root, "state/it's a \"state\" $(dir)");
        const quotedEngine = Tasks.publish(path.join(root, "data/o'neil data"), backend);
        const w = world(modules, { directories: { state }, engine: quotedEngine });
        const answer = await w.start({ agent: "fixture" }, "report-ok");
        assert.equal(answer.outcome, "completed", answer.content);
        await w.seen.launchers[0].closed;
        const record = readTask(answer.result.task, state);
        assert.deepEqual([record.outcome.kind, record.state, record.engine], ["reported-ok", "reported-ok", quotedEngine]);
        w.runner.close();
        cases++;
    }
    await brief(current);
    await control("brief-quote", "AgentProfiles.js", "text.replace(/'/g, \"'\\\\''\")", "text", brief);
    const profileRows = [
        ["id", "Bad", {}],
        ["program", "ok", { program: "/usr/bin/agent" }],
        ["account", "ok", { account: { variable: "PATH" } }],
        ["signal", "ok", { interrupt: { signal: "SIGKILL" } }],
        ["interrupt", "ok", { interruptMs: 50 }],
        ["shape", "ok", { extra: true }]
    ];
    const good = { program: "agent", argv: () => ["agent"], account: null, interrupt: { signal: "SIGINT" }, interruptMs: 300 };
    for (const [name, id, change] of profileRows)
        assert.throws(() => current.Profiles.table({ [id]: { ...good, ...change } }), /jarvis: profiles=(row|id)/, name);
    const table = current.Profiles.table({ agent: { ...good, argv: () => ["other"] } });
    assert.throws(() => current.Profiles.command(table.agent, {}), { message: "jarvis: profiles=argv program=agent" });
    assert.equal(current.Profiles.TABLE.codex.program, "codex");
    cases += profileRows.length + 1;

    // The production table, real launcher and published producer run together.
    // A turn ends while its agent remains alive; only its explicit last step
    // reports success. With native hook trust withheld, process facts survive.
    async function codexProfile(modules) {
        const row = modules.Profiles.TABLE.codex;
        assert.ok(row, "the production Codex profile is present");
        assert.deepEqual(row.account, { variable: "CODEX_HOME" });
        assert.equal(row.interrupt.signal, "SIGINT");
        assert.equal(row.argv({ engine: "task-event", state: "state", id: "task", brief: "brief" })[1], "--no-daemon");
        for (const goal of ["fixture-turn", "fixture-outcome", "fixture-untrusted"]) {
            const taskCwd = path.join(root, "codex 'quoted' " + (++marker));
            fs.mkdirSync(taskCwd);
            const account = path.join(root, "codex account");
            const producerCopy = Tasks.publish(path.join(root, "codex-engine-" + marker), modules.copy ?? backend);
            const faults = [];
            let entry;
            const runner = modules.Runner.create({ directories, engine: producerCopy, backend,
                profiles: modules.Profiles.TABLE, settings: () => ({ taskTerminal: "floating" }),
                accounts: (agent, reference) => agent === "codex" && reference === "cli:work" ? account : null,
                environment: { ...env, CODEX_HOME: "/inherited-account", OPENAI_API_KEY: "PRIVATE_KEY",
                    VGSHELL_RUNNER_PID: "1" },
                display: { run(args) {
                    const child = cp.spawn("python3", [path.join(backend, "task-run.py"), "--spec", args[0]],
                        { env, stdio: ["ignore", "pipe", "pipe"], detached: true });
                    entry = { child, stderr: "", closed: once(child, "close") };
                    child.stderr.on("data", chunk => { entry.stderr += chunk; });
                    launchers.push(child);
                    return Promise.resolve("ok");
                } }, count() {}, failed: error => faults.push(error),
                clock: { now: Date.now, set: setTimeout, clear: clearTimeout } });
            runners.push(runner);
            runner.tuiState(false);
            const answer = await new Promise(resolve => runner.executor(() => "send").start({
                args: { agent: "codex", account: "cli:work", cwd: taskCwd, goal }
            }, resolve));
            assert.equal(answer.outcome, "completed", answer.content);
            const { task: id } = JSON.parse(answer.content);
            const started = await until("Codex started", () => {
                const task = readTask(id);
                return task.process.kind === "alive" && task;
            });
            groups.add(started.identity.pgid);
            await until("Codex notify acknowledged", () => fs.existsSync(path.join(taskCwd, "codex-ready.json")));
            const observed = JSON.parse(fs.readFileSync(path.join(taskCwd, "codex-ready.json"), "utf8"));
            assert.equal(observed.env.CODEX_HOME, account);
            assert.equal(observed.env.OPENAI_API_KEY, undefined);
            assert.equal(observed.env.VGSHELL_RUNNER_PID, undefined);
            assert.equal(observed.argv[0], "--no-daemon");
            assert.equal(observed.argv[1], "-c");
            assert.equal(observed.argv[3], "--");
            assert.ok(observed.argv[4].startsWith(goal + "\n\n"));
            const live = readTask(id);
            assert.equal(live.process.kind, "alive");
            assert.equal(live.turn.kind, goal === "fixture-untrusted" ? "working" : "turn-ended");
            assert.equal(live.outcome.kind, "none");
            assert.equal(live.state, goal === "fixture-untrusted" ? "working" : "waiting");
            assert.equal(JSON.stringify(live).includes("PRIVATE_"), false, "notify retains no message content");
            fs.writeFileSync(path.join(taskCwd, "codex-release"), "");
            const [status, signal] = await entry.closed;
            assert.equal(signal, null, entry.stderr);
            assert.equal(status, 0, entry.stderr);
            const ended = readTask(id);
            assert.deepEqual(ended.process, { kind: "exited", code: 0 });
            assert.equal(ended.outcome.kind, goal === "fixture-outcome" ? "reported-ok" : "none");
            assert.equal(ended.state, goal === "fixture-outcome" ? "reported-ok" : "exited");
            assert.deepEqual(faults, []);
            runner.close();
            cases++;
        }
    }
    await codexProfile(current);
    await control("codex-daemon", "AgentProfiles.js", '"codex", "--no-daemon", "-c"',
        '"codex", "-c"', codexProfile);
    await control("codex-account", "AgentProfiles.js", 'account: { variable: "CODEX_HOME" }',
        'account: { variable: "WRONG_HOME" }', codexProfile);
    await control("codex-turn", "task-event", 'args.splice(3, 2, "turn-ended");',
        'args.splice(3, 2, "working");', codexProfile);

    // Invalid callback input never reaches the event writer. Unknown event
    // types add no fact, even if the payload claims a successful outcome.
    async function codexNotify(modules, rows) {
        const producerCopy = Tasks.publish(path.join(root, "notify-engine-" + (++marker)), modules.copy ?? backend);
        const id = "codex-notify-" + marker;
        const created = cp.spawnSync("node", [producerCopy, "--state", directories.state, id, "create"],
            { env, input: JSON.stringify({ goal: "Fixture", cwd, agent: "codex", account: "" }), encoding: "utf8" });
        assert.equal(created.status, 0, created.stderr);
        for (const [payload, expected] of rows) {
            const result = cp.spawnSync("node", [producerCopy, "--state", directories.state, id, "--codex-notify", payload],
                { env, encoding: "utf8", timeout: 10000 });
            assert.equal(result.status, expected, result.stderr);
            assert.deepEqual(readTask(id).events, [], "a refused or unrelated callback writes no event");
            cases++;
        }
    }
    const notifyRows = [
        [JSON.stringify({ type: "other", outcome: "reported-ok" }), 0],
        ["{", 65], ["null", 65], ["[]", 65], ["{}", 65], ['{"type":false}', 65]
    ];
    await codexNotify(current, notifyRows);
    await control("codex-event-type", "task-event", 'if (event.type !== "agent-turn-complete") return 0;',
        'if (false && event.type !== "agent-turn-complete") return 0;', modules => codexNotify(modules, [notifyRows[0]]));
    await control("codex-payload-shape", "task-event", '|| typeof event.type !== "string")',
        '|| false)', modules => codexNotify(modules, [['{"type":false}', 65]]));
    {
        const id = "codex-long-notify";
        producer("create", id, { goal: "Fixture", cwd, agent: "codex", account: "" });
        const result = cp.spawnSync("node", [engine, "--state", directories.state, id, "--codex-notify",
            JSON.stringify({ type: "agent-turn-complete", "input-messages": ["PRIVATE_INPUT".repeat(2000)],
                "last-assistant-message": "PRIVATE_REPLY".repeat(2000) })], { env, encoding: "utf8", timeout: 10000 });
        assert.equal(result.status, 0, result.stderr);
        assert.equal(readTask(id).turn.kind, "turn-ended");
        assert.deepEqual(readTask(id).events.map(event => [event.kind, event.data]), [["turn-ended", {}]]);
        assert.equal(readTask(id).outcome.kind, "none");
        cases++;
    }

    // task-run.py directly: the spec is one-shot and judged; started is
    // recorded before exec; exit codes follow a signal death.
    async function taskRun(file, id, spec, mode = "children") {
        const mark = path.join(marks, String(++marker));
        const path0 = path.join(root, "specs", id + ".json");
        fs.mkdirSync(path.dirname(path0), { recursive: true });
        const value = spec ?? { v: 1, id, state: directories.state, engine, cwd,
            argv: ["fixture-agent", mode, mark, "brief"], env };
        fs.writeFileSync(path0, typeof value === "string" ? value : JSON.stringify(value), { mode: 0o600 });
        return { ...await launch(file, path0), spec: path0, mark };
    }
    async function launcher(modules) {
        const file = path.join(modules.copy ?? backend, "task-run.py");
        // A death by signal is recorded as 128+N; the launcher exits 0 so the
        // floating window closes without a failure prompt.
        const exits = [["exit-3", 3, 3], ["self-term", 143, 0]];
        for (const [mode, code, status] of exits) {
            const id = "run-" + mode + "-" + (++marker);
            producer("create", id, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
            const result = await taskRun(file, id, undefined, mode);
            assert.equal(result.status, status, "launcher status after " + mode + ": " + result.stderr);
            assert.deepEqual(readTask(id).events.map(event => event.kind), ["started", "exited"]);
            assert.deepEqual(readTask(id).events[1].data, { code }, "recorded code after " + mode);
            assert.equal(fs.existsSync(result.spec), false, "the spec is consumed");
            const again = await launch(file, result.spec);
            assert.equal(again.status, 65);
            assert.equal(again.stderr.trim(), "jarvis: task-run=spec-open cause=ENOENT");
        }
        const held = "run-held-" + (++marker);
        producer("create", held, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
        const broken = await taskRun(file, held, { v: 1, id: held, state: directories.state,
            engine: path.join(root, "absent-engine"), cwd, argv: ["fixture-agent", "exit-0", path.join(marks, held), "b"], env });
        assert.equal(broken.status, 74, broken.stderr);
        assert.match(broken.stderr, /^jarvis: task-run=record kind=started status=1 /);
        assert.equal(fs.existsSync(path.join(marks, held)), false, "a held child never execs without started");
        assert.deepEqual(readTask(held).events, []);
        // Past the event ceiling the exit goes to the noisy marker and counts.
        const full = "run-capped-" + (++marker);
        producer("create", full, { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
        seedTaskEvents(path.join(directories.state, "tasks", full, "events"), 1999);
        const ceiling = await taskRun(file, full, undefined, "exit-3");
        assert.equal(ceiling.status, 3, ceiling.stderr);
        assert.deepEqual([readTask(full).process, readTask(full).noisy], [{ kind: "exited", code: 3 }, true]);
        cases += exits.length + 2;
    }
    await launcher(current);
    await control("launcher-one-shot", "task-run.py", "    os.unlink(path)\n", "    pass\n", launcher);
    await control("launcher-signal-code", "task-run.py", "        code = 128 - code\n", "        code = -code\n", launcher);
    await control("launcher-signal-status", "task-run.py", "    return 0 if code >= 128 else code\n", "    return code\n", launcher);
    await control("launcher-capped-exit", "task-run.py", 'if result.returncode == 75 and kind == "exited":',
        "if False:", launcher);
    await control("launcher-held", "task-run.py", "        os.kill(pid, signal.SIGKILL)\n",
        "        os.write(release_write, b\"x\")\n", launcher);
    producer("create", "run-exec", { goal: "Fixture goal", cwd, agent: "fixture", account: "" });
    const missing = await taskRun(path.join(backend, "task-run.py"), "run-exec", { v: 1, id: "run-exec",
        state: directories.state, engine, cwd, argv: ["absent-agent"], env });
    assert.equal(missing.status, 127);
    assert.equal(missing.stderr.trim(), "jarvis: task-run=exec cause=ENOENT id=run-exec");
    assert.deepEqual(readTask("run-exec").events[1].data, { code: 127 });
    const specRows = [
        ["shape", JSON.stringify({ v: 1, id: "x", state: "/s", engine: "/e", cwd: "/c", argv: ["a"], env, extra: 1 }), 0o600, "spec-shape"],
        ["json", "{", 0o600, "spec-json"],
        ["relative", JSON.stringify({ v: 1, id: "x", state: "s", engine: "/e", cwd: "/c", argv: ["a"], env }), 0o600, "spec-shape"],
        ["mode", "{}", 0o644, "spec-file"],
        ["bytes", "x".repeat(65537), 0o600, "spec-bytes"]
    ];
    for (const [name, text, mode, reason] of specRows) {
        const file = path.join(root, "specs", "bad-" + name + ".json");
        fs.writeFileSync(file, text, { mode });
        fs.chmodSync(file, mode);
        const result = await launch(path.join(backend, "task-run.py"), file);
        assert.equal(result.status, 65, name);
        assert.equal(result.stderr.trim(), "jarvis: task-run=" + reason, name);
        assert.equal(fs.existsSync(file), reason === "spec-file", name + ": a judged spec is removed");
        cases++;
    }
    for (const runner of runners) runner.close();
    console.log("test-jarvis-task-runner: ok cases=" + cases + " controls=" + controls);
}

function main() {
    // A failed case can leave fixture groups and runners alive; end at once.
    if (process.argv[2] === "--inside") return inside().catch(error => { console.error(error); process.exit(1); });
    const parent = require("node:os").tmpdir();
    fs.mkdirSync(parent, { recursive: true });
    const root = fs.realpathSync(fs.mkdtempSync(path.join(parent, "jr-")));
    try {
        const engine = process.argv[2] === "--engine" ? process.argv[3] : undefined;
        assert.ok(process.argv.length === 2 || process.argv.length === 4 && engine && path.isAbsolute(engine),
            "expected --engine ABSOLUTE_HC_BINARY");
        const standins = path.join(root, "standins");
        fs.mkdirSync(standins);
        fs.copyFileSync(path.join(tree, "scripts/fixtures/jarvis/task-agent.py"), path.join(standins, "fixture-agent"));
        fs.chmodSync(path.join(standins, "fixture-agent"), 0o755);
        fs.writeFileSync(path.join(standins, "codex"), codexFixture, { mode: 0o755 });
        if (engine) fs.copyFileSync(engine, path.join(standins, "hc"));
        const result = cp.spawnSync("/bin/bash", [path.join(tree, "scripts/lib/jarvis-env.sh"), standins,
            "--", "node", __filename, "--inside", ...(engine ? ["--engine"] : [])], {
            env: { PATH: "/usr/bin:/bin", HOME: root, JARVIS_TEST_SCRATCH_ROOT: root,
                ...(engine ? { XDG_RUNTIME_DIR: parent } : {}) },
            encoding: "utf8", timeout: 300000
        });
        process.stdout.write(result.stdout || "");
        process.stderr.write(result.stderr || "");
        if (result.error) throw result.error;
        assert.equal(result.signal, null);
        process.exitCode = result.status;
    } finally { fs.rmSync(root, { recursive: true, force: true }); }
}
try { main(); } catch (error) { console.error(error); process.exitCode = 1; }
