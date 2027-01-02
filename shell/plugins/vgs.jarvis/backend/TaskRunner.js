// Coding-task launch and control. The `task` executor starts an agent through
// task-run.py in an engine terminal, private tmux server or the floating TUI. The
// controller checks a task's process-group identity, observes liveness and
// stops a group. Every record goes through the task's recorded producer
// (D072); this module never calls a Tasks.Store writer. Display is not
// control: the terminal only shows what task-run.py runs.
"use strict";
const fs = require("node:fs");
const fsp = require("node:fs/promises");
const path = require("node:path");
const crypto = require("node:crypto");
const cp = require("node:child_process");
const Tasks = require("./Tasks.js");
const Profiles = require("./AgentProfiles.js");
const Relay = require("./TaskRelay.js");
const Policy = require("./Policy.js");

const LAUNCH_MS = 20000;
// A task with no started record after this is lost; its spec is stale.
const LAUNCH_WINDOW_MS = 30000;
const OBSERVE_MS = 5000;
const ESCALATE_MS = 3000;
const POLL_MS = 50;
const OUTPUT_BYTES = 8192;
const HC_TIMEOUT_MS = 5000;
const UUID = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;

function json(text) {
    try { return JSON.parse(text); } catch { return null; }
}

function fail(reason) {
    throw new Error("jarvis: task=" + reason);
}

/** The first executable `command` on `search`, or null. */
function onPath(command, search) {
    for (const directory of (search || "").split(":")) {
        if (!path.isAbsolute(directory)) continue;
        const file = path.join(directory, command);
        try { fs.accessSync(file, fs.constants.X_OK); return file; }
        catch (error) { if (!["ENOENT", "EACCES", "ENOTDIR"].includes(error.code)) throw error; }
    }
    return null;
}

function spawnProcess(file, args, { env, input, timeout }) {
    return new Promise((resolve, reject) => {
        const child = cp.spawn(file, args, { env, timeout, killSignal: "SIGKILL", stdio: ["pipe", "pipe", "pipe"] });
        const output = { stdout: "", stderr: "" };
        for (const name of ["stdout", "stderr"]) {
            child[name].setEncoding("utf8");
            child[name].on("data", text => {
                if (output[name].length < OUTPUT_BYTES) output[name] += text.slice(0, OUTPUT_BYTES - output[name].length);
            });
        }
        // A child that exits before reading answers through its status.
        child.stdin.on("error", error => { if (error.code !== "EPIPE") reject(error); });
        child.on("error", reject);
        child.on("close", (code, signal) => resolve({ code, signal, ...output }));
        child.stdin.end(input);
    });
}

function parseStat(text) {
    const fields = text.slice(text.lastIndexOf(")") + 2).split(" ");
    return { pgid: Number(fields[2]), sid: Number(fields[3]), startTime: fields[19] };
}

async function statOf(pid) {
    try { return parseStat(await fsp.readFile("/proc/" + pid + "/stat", "utf8")); }
    catch (error) {
        if (error.code === "ENOENT" || error.code === "ESRCH") return null;
        throw new Error("jarvis: task=proc-read cause=" + (error.code || error.message));
    }
}

// The default process port: /proc reads and kill(2). Callers may wrap it.
const PROCESSES = {
    stat: statOf,
    async members(pgid) {
        const found = [];
        for (const name of await fsp.readdir("/proc")) {
            if (!/^[0-9]+$/.test(name)) continue;
            const value = await statOf(Number(name));
            if (value !== null && value.pgid === pgid) found.push({ pid: Number(name), ...value });
        }
        return found;
    },
    // "sent", "empty" (ESRCH) or "denied" (EPERM: the group is not ours).
    kill(target, signal) {
        try { process.kill(target, signal); return "sent"; }
        catch (error) {
            if (error.code === "ESRCH") return "empty";
            if (error.code === "EPERM") return "denied";
            throw error;
        }
    }
};

/**
 * create(options) owns task launch, observation and stop for one daemon.
 * directories {state, runtime}; engine: this daemon's published producer;
 * backend: the directory holding task-run.py; profiles: AgentProfiles.table;
 * settings() -> {taskTerminal}; display.run(args) -> Promise<answer> asks the
 * service to open the `task` TUI; count(n) receives the live-task count;
 * failed(error) receives an observation failure; accounts resolves an account
 * reference to its directory; promptsChanged publishes held hook prompts;
 * changed(views) receives every observation's Tasks.derive records.
 * environment, lookup, tmux,
 * clock {now,set,clear}, processes and spawn are injectable for tests.
 */
function create({ directories, engine, backend, profiles = Profiles.TABLE, settings, display, count, failed, accounts, promptsChanged, changed,
    environment = process.env, lookup = command => onPath(command, environment.PATH),
    tmux = "tmux", clock, processes = PROCESSES, spawn = spawnProcess }) {
    const { state, runtime } = directories;
    const store = new Tasks.Store(state);
    const specs = path.join(runtime, "tasks");
    const socket = path.join(runtime, "tmux.sock");
    const prompts = path.join(runtime, "prompts");
    const base = Profiles.base(environment);
    const stopping = new Set();
    // The `task` TUI as the service last reported it; unknown until it does.
    // reports counts those reports, so a reply never overrides a later one.
    let tui = "unknown";
    let reports = 0;
    let observing = null;
    let again = false;
    let timer = null;
    let published = 0;
    let publishedPrompts = "[]";
    let closed = false;

    const sleep = ms => new Promise(resolve => clock.set(resolve, ms));

    // "recorded", or "stale" for a lost observation the record has passed.
    async function write(task, kind, data = {}) {
        const result = await spawn(process.execPath, [task.engine, "--state", state, task.id, kind],
            { env: { PATH: environment.PATH || "/usr/bin:/bin", LANG: "C.UTF-8" }, input: JSON.stringify(data) });
        if (result.signal === null && result.code === 0) return "recorded";
        if (result.signal === null && result.code === 75) {
            const answer = json(result.stdout);
            // The noisy marker retains a terminal observation past the event ceiling.
            if (answer !== null && answer.reason === "event-count" && Tasks.terminalKind(kind)) return "recorded";
            if (answer !== null && answer.reason === "stale" && kind === "lost") return "stale";
        }
        fail("record kind=" + kind + " id=" + task.id + " status=" + result.code + " signal=" + result.signal
            + " cause=" + (result.stderr.trim().split("\n")[0] || "none"));
    }

    // match: the recorded group is this task's; empty: no member remains;
    // mismatch: the pid or group now belongs to something else.
    async function identity(task) {
        const { pid, pgid, sid, startTime } = task.identity;
        const leader = await processes.stat(pid);
        // A leader pid with other start ticks was reallocated: not this task.
        if (leader !== null)
            return leader.startTime === startTime && leader.pgid === pgid && leader.sid === sid ? "match" : "mismatch";
        // A pid is not reallocated while it names a live group, so members of
        // the recorded group in the recorded session started after the leader
        // are the task's own.
        const members = await processes.members(pgid);
        if (members.length === 0) return "empty";
        return members.every(member => member.sid === sid && BigInt(member.startTime) >= BigInt(startTime))
            ? "match" : "mismatch";
    }

    async function settle(pgid, window) {
        const deadline = clock.now() + window;
        for (;;) {
            const probe = processes.kill(-pgid, 0);
            if (probe !== "sent" || clock.now() >= deadline) return probe;
            await sleep(POLL_MS);
        }
    }

    // lost carries the event count this read saw; the producer refuses it as
    // stale once a later event, an exit or a stop landed.
    const lose = task => write(task, "lost", { seq: task.events.length });

    async function stopOnce(id) {
        const task = store.find(id);
        if (task === null) return "task-unknown";
        // A leader's exit can leave members of its group running. They are
        // still the task's under the identity member rule, and a stop ends them.
        const alive = task.process.kind === "alive";
        if (!alive && (task.process.kind !== "exited" || task.identity === null)) return "not-alive";
        const ended = async answer => !alive ? answer : await lose(task) === "stale" ? "stale" : answer;
        const row = Object.hasOwn(profiles, task.agent) ? profiles[task.agent] : null;
        const steps = [[row === null ? "SIGINT" : row.interrupt.signal, row === null ? ESCALATE_MS : row.interruptMs],
            ["SIGTERM", ESCALATE_MS], ["SIGKILL", ESCALATE_MS]];
        let signalled = false;
        for (const [signal, window] of steps) {
            const seen = await identity(task);
            if (closed) return "daemon-ending";
            if (seen === "mismatch") return ended("identity-mismatch");
            if (seen === "empty") break;
            const sent = processes.kill(-task.identity.pgid, signal);
            if (sent === "denied") return ended("identity-mismatch");
            if (sent === "empty") break;
            signalled = true;
            const probe = await settle(task.identity.pgid, window);
            if (probe === "denied") return ended("identity-mismatch");
            if (probe === "empty") break;
            if (closed) return "daemon-ending";
            if (signal === "SIGKILL") return "stop-incomplete";
        }
        // The group read empty. Before any signal that is an ended task, not a stop.
        if (!signalled) return alive ? ended("already-ended") : "not-alive";
        Relay.withdrawTask(prompts, id);
        await write(task, "stopped");
        return "stopped";
    }

    // A stale lost means the record moved under this stop: read it again.
    async function stopTask(id) {
        for (let attempt = 0; attempt < 3; attempt++) {
            const answer = await stopOnce(id);
            if (answer !== "stale") return answer;
        }
        return "task-changed";
    }

    /** Stop one task: answers "stopped" or a keyed refusal; one stop per task. */
    async function stop(id) {
        if (closed) return "daemon-ending";
        if (stopping.has(id)) return "stop-in-flight";
        stopping.add(id);
        try { return await stopTask(id); }
        catch (error) {
            // A record or /proc failure is the store's, as in observation.
            if (!closed) failed(error);
            return "stop-failed";
        }
        finally {
            stopping.delete(id);
            void observe();
        }
    }

    async function removeSpec(id) {
        try { await fsp.unlink(path.join(specs, id + ".json")); }
        catch (error) { if (error.code !== "ENOENT") throw error; }
    }

    // The service starts this daemon with no HC_* selector, so hc takes its default endpoint, as task-engine-view.sh does.
    const hc = args => spawn("hc", args, { env: base, input: "", timeout: HC_TIMEOUT_MS });
    const hcName = id => id.replace(/-/g, ""); // hc permits at most 32 name characters.

    /** Display lookup only. Either backend may still host an already running task. */
    async function open(id) {
        if (closed) return "daemon-ending";
        try {
            const task = store.find(id);
            if (task === null) return "task-unknown";
            if (task.process.kind !== "alive") return "not-alive";
            if (UUID.test(id) && lookup("hc")) {
                const result = await hc(["get", "--json", hcName(id)]);
                if (closed) return "daemon-ending";
                if (result.signal === null && result.code === 0) {
                    const terminal = json(result.stdout);
                    if (terminal?.state === "live" && terminal.labels?.["vgs.task"] === id) return "engine";
                }
            }
            // tmux(1): = makes the target an exact session name.
            // https://man.openbsd.org/tmux#COMMANDS
            const result = await spawn(tmux, ["-S", socket, "has-session", "-t", "=jarvis-" + id],
                { env: base, input: "" });
            if (closed) return "daemon-ending";
            if (result.signal !== null || ![0, 1].includes(result.code)) return "open-failed";
            return result.code === 0 ? "tmux" : "floating";
        } catch (error) {
            if (error.code === "ENOENT") return "floating";
            if (!closed) failed(error);
            return "open-failed";
        }
    }

    async function sweep() {
        let live = 0;
        let wrote = false;
        const views = store.list();
        for (const task of views) {
            if (closed) return;
            if (task.process.kind === "starting") {
                if (clock.now() - task.createdAt < LAUNCH_WINDOW_MS) { live++; continue; }
                await removeSpec(task.id);
                wrote = true;
                if (await lose(task) === "stale") again = true;
            } else if (task.process.kind === "alive") {
                if (stopping.has(task.id) || await identity(task) === "match") live++;
                else {
                    wrote = true;
                    if (await lose(task) === "stale") again = true;
                }
            }
        }
        if (closed) return;
        // A lost written here changed its task, so the views are read again.
        if (changed !== undefined) changed(wrote ? store.list() : views);
        const pending = held();
        const signature = JSON.stringify(pending);
        if (signature !== publishedPrompts) {
            publishedPrompts = signature;
            if (promptsChanged !== undefined) promptsChanged(pending);
        }
        if (live !== published) {
            published = live;
            count(live);
        }
        if ((live > 0 || pending.length > 0) && timer === null) timer = clock.set(() => { timer = null; void observe(); }, OBSERVE_MS);
    }

    /** Observe every task record: lost where due, then publish the live count. */
    function observe() {
        if (closed) return Promise.resolve();
        if (observing !== null) { again = true; return observing; }
        observing = (async () => {
            do { again = false; await sweep(); } while (again && !closed);
        })().catch(error => { if (!closed) failed(error); }).finally(() => { observing = null; });
        return observing;
    }

    /** The service's report of the `task` TUI. Its end is observed at once. */
    function tuiState(running) {
        reports++;
        const ended = tui === "busy" && !running;
        tui = running ? "busy" : "idle";
        if (ended) void observe();
    }

    function terminal() {
        const choice = settings().taskTerminal;
        switch (choice) {
        case "tmux": return lookup("tmux") ? "tmux" : null;
        case "floating": return "floating";
        case "auto": return lookup("hc") ? "engine" : lookup("tmux") ? "tmux" : "floating";
        default: fail("terminal value=" + choice);
        }
    }

    async function showEngine(id, cwd, file) {
        // The engine server's PATH may differ from the daemon's.
        const python = onPath("python3", environment.PATH);
        if (python === null) return "engine-failed";
        const argv = [python, path.join(backend, "task-run.py"), "--spec", file];
        if (argv.some(arg => /[\x00-\x1f\x7f]/.test(arg))) return "engine-failed";
        // No positional program: hc starts its configured guarded shell.
        // The shell then execs the launcher. Only paths to shipped code and
        // the private spec enter this shell line. The task itself stays in argv data.
        const name = hcName(id);
        const started = await hc(["run", "--json", "--bg", "--no-parent", "--rm", "--cwd", cwd,
            "--name", name, "--label", "vgs.task=" + id]);
        const terminal = json(started.stdout);
        if (started.signal === null && started.code === 0 && terminal?.name === name && terminal.state === "live") {
            // A failed exec leaves an interactive shell running; exit closes the --rm terminal.
            const sent = await hc(["send", "--json", name, "exec " + argv.map(Profiles.quote).join(" ") + " || exit 127"]);
            if (sent.signal === null && sent.code === 0) return null;
        }
        // A timed-out or unreadable start may still have made the terminal; its name is this task's alone.
        await hc(["kill", "--json", name]);
        return "engine-failed";
    }

    async function writeSpec(file, spec) {
        for (const directory of [runtime, specs]) {
            await fsp.mkdir(directory, { recursive: true, mode: 0o700 });
            await fsp.chmod(directory, 0o700);
        }
        const temporary = path.join(specs, "." + crypto.randomUUID() + ".tmp");
        await fsp.writeFile(temporary, JSON.stringify(spec), { flag: "wx", mode: 0o600 });
        try { await fsp.rename(temporary, file); }
        finally { await fsp.rm(temporary, { force: true }); }
    }

    // Show the launcher's terminal: null once it runs, else a keyed refusal.
    async function show(kind, id, cwd, file) {
        if (kind === "floating") {
            const before = reports;
            const answer = await display.run([file]);
            // A report that arrived with or after the reply is newer than it.
            if (answer === "ok") { if (reports === before) tui = "busy"; return null; }
            return / reason=busy$/.test(answer) ? "floating-display-busy" : "floating-launch-refused";
        }
        if (kind === "engine") return showEngine(id, cwd, file);
        const result = await spawn(tmux, ["-S", socket, "new-session", "-d", "-s", "jarvis-" + id, "-c", cwd, "--",
            "python3", path.join(backend, "task-run.py"), "--spec", file], { env: base, input: "" });
        return result.signal === null && result.code === 0 ? null : "tmux-failed";
    }

    async function launch(args, release) {
        if (closed) return { reason: "daemon-ending" };
        const offered = Profiles.available(lookup, profiles);
        const agent = args.agent ?? (offered.length > 0 ? offered[0].id : null);
        const entry = offered.find(item => item.id === agent);
        if (entry === undefined) return { reason: "agent-unavailable" };
        const account = args.account ?? "";
        if (account !== "" && entry.row.account === null) return { reason: "account-unsupported" };
        const value = account === "" ? "" : accounts === undefined ? null : accounts(agent, account);
        if (value === null) return { reason: "account-unknown" };
        const kind = terminal();
        if (kind === null) return { reason: "tmux-missing" };
        // The router runs one action at a time, so no second start overlaps.
        if (kind === "floating" && tui !== "idle") return { reason: "floating-display-busy" };
        if (await release(args.goal, agent, account) !== "send") return { reason: "release-refused" };
        const id = crypto.randomUUID();
        const task = { id, engine };
        await write(task, "create", { goal: args.goal, cwd: args.cwd, agent, account });
        const file = path.join(specs, id + ".json");
        let refusal = "launch-failed";
        try {
            const brief = Profiles.brief({ goal: args.goal, engine, state, id });
            await writeSpec(file, { v: 1, id, state, engine, cwd: args.cwd,
                argv: Profiles.command(entry.row, { id, brief, cwd: args.cwd, account: value, engine, state, prompts, node: process.execPath }),
                env: Profiles.environment(entry.row, value, environment) });
            refusal = await show(kind, id, args.cwd, file);
        } finally {
            if (refusal !== null) {
                await removeSpec(id);
                await write(task, "lost", { seq: 0 });
            }
        }
        void observe();
        return refusal === null ? { task: id, terminal: kind } : { reason: refusal };
    }

    /**
     * The router's `task` executor. release(goal, agent, account) is the
     * release gate's answer for the goal's recipients: "send" or a refusal.
     */
    function executor(release) {
        if (typeof release !== "function") fail("release-port");
        return {
            timeoutMs: LAUNCH_MS, cancellable: false, commands: [],
            start(call, done) {
                launch(call.args, release).then(result => done(result.reason === undefined
                    ? { outcome: "completed", content: JSON.stringify(result) }
                    : { outcome: "failed", content: JSON.stringify({ kind: "refuse", reason: "task-" + result.reason }) }),
                error => done({ outcome: "failed", content: JSON.stringify({ kind: "refuse",
                    reason: "task-failed", cause: error.message.slice(0, 180) }) }));
            }
        };
    }

    /** The unanswered hooks that hold a prompt for the user. */
    // The console, a notification and the voice ask by this text.
    function held() {
        return closed ? [] : Relay.pending(prompts, clock.now()).map(prompt => ({ ...prompt, text: Policy.visible(prompt.text) }));
    }

    /** Only the user's IPC answer enters here. The brain has no answer tool. */
    function answer(task, prompt, value) {
        return closed ? "daemon-ending" : Relay.answer(prompts, task, prompt, value, clock.now());
    }

    /** Teardown stops observation only. Tasks outlive the daemon. */
    function close() {
        closed = true;
        if (timer !== null) clock.clear(timer);
        timer = null;
    }

    return Object.freeze({ executor, stop, open, observe, tuiState, held, answer, close });
}

module.exports = { create, PROCESSES };
