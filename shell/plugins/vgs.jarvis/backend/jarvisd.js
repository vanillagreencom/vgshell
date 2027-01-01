#!/usr/bin/env node
// jarvisd --tree ABSOLUTE_VGS_TREE
// Stdin is the service's lease. EOF exits 0; a partial line or a refused
// message exits 65. Task-store or confirmation-audit failure exits 74. Node below 22 or a
// voice mute or hidden record or retired-state cleanup failure exits 78. Stdout carries status/state
// messages and shell requests judged by JarvisProtocol; the daemon-owned diagnostic writer adds wall time.
// A reply for a request that awaits none exits 65 like any refused message.
// Startup validates coding-task records and publishes their durable producer,
// then TaskRunner observes them; tasks outlive this process and EOF stops
// only that observation. A task-stop intent answers with task-answer.
// Device discovery is read-only. The conversation owner raises the gate only for a
// ready speech adapter and brain; the local row is ready only after local setup
// published its runtime. EOF closes the audio owner and waits for all child exits.
"use strict";
const path = require("node:path");
const fs = require("node:fs");
const { StringDecoder } = require("node:string_decoder");
const Tasks = require("./Tasks.js");
const cp = require("node:child_process");

// The daemon's stderr has two writers. exitWith writes a line the daemon
// ends on and sets the exit status it ends with; the service records that
// line as the end cause (Service.qml stderr). diagnostic writes every line
// the daemon goes on past: a `jarvis: info ` line as it is, and any other
// keyed `jarvis: KEY=...` line as `jarvis: warn KEY=...`, which the service
// logs and never records. scripts/test-jarvis-daemon.js holds that no other
// code writes the daemon's stderr.
function stderrLine(line) {
    process.stderr.write(line.replace(/\n$/, "") + " time=" + new Date().toISOString() + "\n");
}

function diagnostic(line) {
    stderrLine(line.startsWith("jarvis: info ") ? line : "jarvis: warn " + line.replace(/^jarvis: /, ""));
}

function exitWith(code, line) {
    stderrLine(line);
    process.exitCode = code;
}

function refuse(code, reason) {
    exitWith(code, reason);
    process.stdin.destroy();
}

if (Number(process.versions.node.split(".")[0]) < 22) {
    refuse(78, "jarvis: node=" + process.versions.node + " need=22");
} else if (process.argv.length !== 4 || process.argv[2] !== "--tree" || !path.isAbsolute(process.argv[3])) {
    refuse(2, "jarvis: arguments=expected-tree");
} else {
    require("./Core.js").use(process.argv[3]);
    const Audit = require("./Audit.js");
    const ToolRouter = require("./ToolRouter.js");
    const ShellRequests = require("./ShellRequests.js");
    const Executors = require("./Executors.js");
    const Input = require("./Input.js");
    const Browser = require("./Browser.js");
    const Memory = require("./Memory.js");
    const Files = require("./Files.js");
    const Shell = require("./Shell.js");
    const TaskRunner = require("./TaskRunner.js");
    const TaskVoice = require("./TaskVoice.js");
    const Desktop = require("./Desktop.js");
    const ToolBridge = require("./ToolBridge.js");
    const HarnessGate = require("./HarnessGate.js");
    const ChainedEngine = require("./ChainedEngine.js");
    const { Accounts, accountRoots } = require("./Accounts.js");
    const Denied = require("./Denied.js");
    const Home = require("./Home.js");
    const OwnerAsks = require("./OwnerAsks.js");
    const Satellite = require("./Satellite.js");
    const Guidance = require("./Guidance.js");
    const Drift = require("./Drift.js");
    const Replies = require("./Replies.js");
    const Child = require("./Child.js");
    const { load } = require(path.join(process.argv[3], "bin/lib/qml-library.js"));
    const { commandFile, onPath } = require(path.join(process.argv[3], "bin/lib/judge-files.js"));
    const Protocol = load(path.join(__dirname, "../JarvisProtocol.js"));
    const Dispatch = load(path.join(process.argv[3], "shell/Core/Dispatch.js"));
    const Launch = load(path.join(process.argv[3], "shell/Commons/DesktopLaunch.js"));
    const Session = Protocol.Session;
    const { SessionRunner, unavailable } = require("./session-runner.js");
    const { Audio } = require("./Audio.js");
    const decoder = new StringDecoder("utf8");
    let tail = "";
    let context = null;
    let ending = false;
    let seq = 0;
    let audit = null;
    let requests = null;
    let engine = null;
    let executors = null;
    let observeScreen = null;
    let reloadScreen = null;
    let input = null;
    let browser = null;
    let memory = null;
    let ownerAsks = null;
    let ownerAsksClosed = Promise.resolve();
    let satellite = null;
    let satelliteClosed = Promise.resolve();
    let answerWrites = Promise.resolve();
    const answerNotices = new Map();
    // The Home folder setting and the ready home the last role reading was
    // for: a hello that changes either reads the role and the main again.
    let satelliteKey = null;
    let memoryReconcileHome = null;
    let memoryReconcileQueued = false;
    let files = null;
    let shell = null;
    let requirementsScan = -1;
    const clock = { now: () => performance.now(), wallNow: Date.now,
        set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) };
    let tasks = null;
    let publishedTasks = null;
    let publishedVoices = null;
    let voice = null;
    let bridge = null;
    let gate = null;
    // The user's home folder as it was last judged: path is the folder the
    // setting names, or null, and state what the engine and help read.
    let homeFolder = { path: null, state: { kind: "none" } };
    let homes = [];
    let drift = null;
    let replies = null;

    // Each judgement names the folder again and writes nothing in it
    // (D126): a folder Setup has not set up, like any refused folder, holds
    // the engine with its keyed cause, and the gate guards it while the
    // setting names it.
    function judgeHome(setting) {
        let folder = null;
        try {
            folder = Home.resolve(setting, process.env.HOME);
            if (folder === null) return { path: null, state: { kind: "none" } };
            Home.judge(folder);
            return { path: folder, state: { kind: "ready", path: folder } };
        } catch (error) {
            const cause = /^jarvis: (home=[a-z-]{1,60})$/.exec(error.message)?.[1];
            if (cause === undefined) throw error;
            diagnostic("jarvis: " + cause + "\n");
            return { path: folder, state: { kind: "refused", cause } };
        }
    }

    function configured(configuration) {
        if (ending) return;
        // The offers go before the status that answers a hello, so the
        // status's reader holds them.
        publishVoices();
        write({ v: 1, type: "status", gen: runner.state.gen, revision: context.revision,
            daemon: context.locked ? "locked" : "ready",
            causes: configuration.kind === "ready" ? [] : configuration.causes, cautions: configuration.cautions });
        // A selected healthy loading plan can accept bounded capture. The
        // loading cause remains until the same child reports model readiness.
        // Session still owns lock, fault and indicator admission.
        lastConfiguration = configuration;
        snapshot();
    }
    // The engine's last configuration, which each snapshot carries; null
    // before the first.
    let lastConfiguration = null;
    // Hand Session the engine's last configuration and the source a
    // microphone check hears now (Audio.device).
    function snapshot() {
        runner.dispatch({ type: "snapshot", locked: context.locked, engine: engine.engine(),
            configured: lastConfiguration.kind === "ready" || lastConfiguration.kind === "loading", checkReady: engine.checkReady(),
            checkSource: audio.device("microphones", "microphone", context.settings, engine.engine()),
            echoCancel: audio.echoActive(engine.engine()), settings: context.settings });
    }

    // Judge the home and the engine again; the status carries each failing
    // setup step's cause, and each home text over its budget, for the
    // shell's setup view.
    function judgeSetup() {
        homeFolder = judgeHome(context.settings.home);
        if (ownerAsks !== null) ownerAsks.setHome(homeFolder.state.kind === "ready" ? homeFolder.state.path : null, context.settings.home);
        const key = context.settings.home + "\n" + (homeFolder.state.kind === "ready" ? homeFolder.state.path : "");
        if (satellite !== null && key !== satelliteKey) {
            satelliteKey = key;
            satellite.refresh();
        }
        rememberHome();
        publishHomes();
        publishInstructions();
        if (drift !== null) drift.select(homeFolder.state.kind === "ready" ? homeFolder.state.path : null);
        // Each judgement reads the reply choices again, so a change in the
        // home's settings reaches a later conversation
        // (.agents/skills/jarvis/references/communication.md § Presentation).
        // The read runs in the background, and a conversation that starts
        // meanwhile composes its guidance from the last reading
        // (ChainedEngine.js guidanceNow), so the first conversation after an
        // edit can still use the previous reading.
        if (replies !== null) {
            replies.select(homeFolder.state.kind === "ready" ? homeFolder.state.path : null);
            replies.request();
        }
        publishStartText();
        configured(engine.configure(context.settings));
        scheduleMemoryReconcile();
    }

    function rememberHome() {
        if (homeFolder.state.kind !== "ready" || homes[0] === homeFolder.state.path) return;
        homes = Home.remember(homes, homeFolder.state.path, process.env.HOME);
        storeHomes(homes);
    }

    function scheduleMemoryReconcile() {
        if (memory === null || homeFolder.state.kind !== "ready" || memoryReconcileHome === homeFolder.state.path
                || memoryReconcileQueued) return;
        const target = homeFolder.state.path;
        memoryReconcileQueued = true;
        setImmediate(() => {
            memoryReconcileQueued = false;
            if (ending || memory === null || homeFolder.state.kind !== "ready" || homeFolder.state.path !== target) return;
            if (memory.reconcileStart()) memoryReconcileHome = target;
        });
    }

    function teardown(reason) {
        if (drift !== null) drift.close();
        const repliesClosed = replies?.close();
        if (ownerAsks !== null) ownerAsksClosed = ownerAsks.close();
        if (satellite !== null) satelliteClosed = satellite.close();
        if (voice !== null) voice.close();
        // The bridge ends its connections while the router can still drop their results.
        if (bridge !== null) bridge.close();
        if (gate !== null) gate.close();
        if (shell !== null) shell.close();
        runner.close();
        if (engine !== null) engine.close();
        const executorsClosed = executors?.close();
        if (input !== null) input.close();
        if (files !== null) files.close();
        if (browser !== null) {
            try { browser.close(); }
            catch (error) { exitWith(74, error.message); }
        }
        if (memory !== null) {
            try { memory.close(); }
            catch (error) { exitWith(74, error.message); }
        }
        if (requests !== null) requests.close();
        // Audio emits its capture audit synchronously while this writer is open.
        const released = audio.close(reason);
        if (audit !== null) audit.close();
        if (tasks !== null) tasks.close();
        return Promise.all([released, repliesClosed, executorsClosed]);
    }

    function fatal(error) {
        ending = true;
        void teardown("protocol");
        refuse(error.message.startsWith("jarvis: tasks=") || error.message.startsWith("jarvis: task=")
            || error.message.startsWith("jarvis: audit=") ? 74
            : /^jarvis: (voice-mute=|hidden=|state=retired-mute-)/.test(error.message) ? 78 : 65, error.message);
    }

    // Adapt the shared request result to the task display's text contract.
    function taskTui(args) {
        if (ending || context === null) return Promise.resolve("refused: daemon=ending");
        return new Promise(resolve => {
            requests.send("tui.run", args, 20000, result => {
                switch (result.kind) {
                case "answer": resolve(result.answer); break;
                case "busy": resolve("refused: request=tui.run reason=busy"); break;
                case "timeout": resolve("refused: request=tui.run reason=timeout"); break;
                case "refused": resolve(result.reason); break;
                default: throw new Error("jarvis: requests=result-kind");
                }
            });
        });
    }

    // Typed and spoken answers alike: a locked session answers no prompt.
    function answerTask(task, prompt, value) {
        const answer = context.locked ? "session-locked" : tasks.answer(task, prompt, value);
        return answer;
    }

    // The one producer of the protected path snapshot, rebuilt for every
    // judge from trusted roots: the daemon's XDG roots, the plugin directory
    // it runs from and the account roots, since roots and links can change
    // between calls. A failed build throws; no default stands in.
    function trustedRoots() {
        const home = process.env.HOME;
        if (typeof home !== "string" || home === "") throw new Error("jarvis: paths=home");
        return { home,
            config: process.env.XDG_CONFIG_HOME || path.join(home, ".config"),
            data: process.env.XDG_DATA_HOME || path.join(home, ".local/share"),
            state: process.env.XDG_STATE_HOME || path.join(home, ".local/state"),
            runtime: process.env.XDG_RUNTIME_DIR, install: path.dirname(__dirname),
            jarvisHome: homeFolder.path === null ? null : Home.guard(homeFolder.path),
            accountRoots: accountRoots(context.directories.state, process.env) };
    }

    function denied() { return Denied.create(trustedRoots());
    }

    // Policy refuses every path-bearing call as path-context without it, and
    // the daemon logs the cause as one keyed line.
    function deniedOrNull() {
        try { return denied(); } catch (error) {
            const cause = /^jarvis(?:-[a-z]+)?: ([a-z-]+=[a-z0-9-]+)/.exec(error.message)?.[1] ?? error.code ?? "unknown";
            diagnostic("jarvis: denied=unavailable cause=" + cause + "\n");
            return null;
        }
    }

    // hyprctl finds this session's socket from these alone.
    function hyprctlEnvironment() {
        const environment = { PATH: process.env.PATH || "/usr/bin:/bin", LANG: "C.UTF-8" };
        for (const name of ["XDG_RUNTIME_DIR", "HYPRLAND_INSTANCE_SIGNATURE"])
            if (process.env[name] !== undefined) environment[name] = process.env[name];
        return environment;
    }

    function intentIdentity(message) {
        if (context === null || message.revision !== context.revision)
            throw new Error("jarvis: protocol=identity");
    }

    function readRecord(area, name, limit, judge, absent) {
        let fd;
        try {
            fd = fs.openSync(path.join(context.directories.state, name),
                fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK);
            if (!fs.fstatSync(fd).isFile()) throw new Error("jarvis: " + area + "=record-not-file");
            const bytes = Buffer.alloc(limit + 1);
            const size = fs.readSync(fd, bytes, 0, bytes.length, 0);
            if (size > limit) throw new Error("jarvis: " + area + "=record-size");
            let value;
            try { value = JSON.parse(bytes.subarray(0, size).toString("utf8")); }
            catch { throw new Error("jarvis: " + area + "=record-json"); }
            return judge(value);
        } catch (error) {
            if (error.code === "ENOENT") return absent;
            if (error.message.startsWith("jarvis: " + area + "=")) throw error;
            throw new Error("jarvis: " + area + "=read-failed");
        } finally {
            if (fd !== undefined) {
                try { fs.closeSync(fd); } catch { throw new Error("jarvis: " + area + "=read-close-failed"); }
            }
        }
    }

    function storeRecord(area, name, value) {
        const directory = context.directories.state;
        const file = path.join(directory, "." + name + "-" + process.pid);
        let fd;
        let owned = false;
        try {
            fs.mkdirSync(directory, { recursive: true, mode: 0o700 });
            fd = fs.openSync(file, "wx", 0o600);
            owned = true;
            fs.writeFileSync(fd, JSON.stringify(value) + "\n");
            fs.closeSync(fd);
            fd = undefined;
            fs.renameSync(file, path.join(directory, name));
        } catch (error) {
            if (error.message.startsWith("jarvis: " + area + "=")) throw error;
            throw new Error("jarvis: " + area + "=write-failed");
        } finally {
            if (fd !== undefined) {
                try { fs.closeSync(fd); } catch { throw new Error("jarvis: " + area + "=write-close-failed"); }
            }
            if (owned) {
                try { fs.unlinkSync(file); }
                catch (error) { if (error.code !== "ENOENT") throw new Error("jarvis: " + area + "=cleanup-failed"); }
            }
        }
    }

    // The retired microphone mute record grants no state. Unlink the entry
    // itself so a link cannot delete its target; never read or restore it.
    function retireMute() {
        try { fs.unlinkSync(path.join(context.directories.state, "mute.json")); }
        catch (error) {
            if (error.code !== "ENOENT") throw new Error("jarvis: state=retired-mute-remove-failed");
        }
    }

    // Jarvis's voice mute keeps one field, { muted }.
    function readMuted(area, name) {
        return readRecord(area, name, 64, value => {
            if (value === null || typeof value !== "object" || Array.isArray(value)
                    || Object.keys(value).join(",") !== "muted" || typeof value.muted !== "boolean")
                throw new Error("jarvis: " + area + "=record-shape");
            return value.muted;
        }, false);
    }

    const readVoiceMute = () => readMuted("voice-mute", "voice-mute.json");
    function storeVoiceMute(muted) { storeRecord("voice-mute", "voice-mute.json", { muted }); }

    function readHidden() {
        return readRecord("hidden", "hidden.json", 64, value => {
            if (value === null || typeof value !== "object" || Array.isArray(value)
                    || Object.keys(value).join(",") !== "hidden" || typeof value.hidden !== "boolean")
                throw new Error("jarvis: hidden=record-shape");
            return value.hidden;
        }, false);
    }

    function storeHidden(hidden) { storeRecord("hidden", "hidden.json", { hidden }); }

    function readHomes() {
        try {
            return readRecord("homes", "homes.json", 40960, value => {
                if (value === null || typeof value !== "object" || Array.isArray(value)
                        || Object.keys(value).join(",") !== "homes" || !Array.isArray(value.homes))
                    throw new Error("jarvis: homes=record-shape");
                // An entry outside this HOME, past the offer bounds or whose
                // folder is gone is a stale offer, dropped without a fault.
                return Home.remembered(value.homes, process.env.HOME);
            }, []);
        } catch (error) {
            const reason = /^jarvis: homes=([a-z-]+)$/.exec(error.message);
            if (reason !== null) {
                diagnostic(error.message + "\n");
                return [];
            }
            throw error;
        }
    }

    function storeHomes(value) {
        try { storeRecord("homes", "homes.json", { homes: value }); }
        catch (error) {
            const reason = /^jarvis: homes=([a-z-]+)$/.exec(error.message);
            if (reason !== null) diagnostic(error.message + "\n");
            else throw error;
        }
    }

    function publishHomes() {
        write({ v: 1, type: "homes", gen: runner.state.gen, revision: context.revision,
            homes: Home.offers(homes, process.env.HOME),
            current: homeFolder.state.kind === "ready" ? Home.relativeHome(homeFolder.state.path, process.env.HOME) : "" });
    }

    // The Voice setting's offers, sent when they change: a provider or tier
    // whose voices cannot be read offers none, and the setting stays.
    function publishVoices() {
        const voices = engine.voices().map(voice => ({ label: voice.label, value: voice.value }));
        const signature = JSON.stringify(voices);
        if (signature === publishedVoices) return;
        publishedVoices = signature;
        write({ v: 1, type: "voices", gen: runner.state.gen, revision: context.revision, voices });
    }

    function publishInstructions() {
        let instructions = { kind: "unreadable" };
        if (homeFolder.state.kind === "none") {
            instructions = { kind: "none" };
        } else if (homeFolder.state.kind === "ready" || homeFolder.state.cause === "home=not-set-up") {
            try {
                if (homeFolder.state.kind === "ready") {
                    const { text } = Home.read(homeFolder.path, "AGENTS.md", null);
                    instructions = { kind: text.trim() === "" ? "empty" : "set",
                        overBudget: Buffer.byteLength(text) > Guidance.AGENTS_BUDGET };
                } else if (Home.instructionsMissing(homeFolder.path)) {
                    instructions = { kind: "missing" };
                }
            } catch (error) {
                if (error.message === "jarvis: home=absent") instructions = { kind: "missing" };
                else if (!/^jarvis: home=[a-z-]{1,60}$/.test(error.message)) throw error;
            }
        }
        write({ v: 1, type: "instructions", gen: runner.state.gen, revision: context.revision, instructions });
    }

    // The package drift reading of the home it ran for: the service binds
    // it to its own Home folder setting by this path.
    function publishDrift(folder, reading) {
        if (ending || context === null) return;
        write({ v: 1, type: "home-drift", gen: runner.state.gen, revision: context.revision,
            home: folder === null ? "" : Home.relativeHome(folder, process.env.HOME), drift: reading });
    }

    // The reply choices of the home they were read in, bound by the
    // service to its own Home folder setting as the drift reading is.
    function publishReplies(folder, reading, result = null) {
        if (ending || context === null) return;
        write({ v: 1, type: "replies", gen: runner.state.gen, revision: context.revision,
            home: folder === null ? "" : Home.relativeHome(folder, process.env.HOME), replies: reading,
            ...(result === null ? {} : { write: result }) });
    }

    // The wall time of the last finished drift reading, which spaces the
    // daily one across daemon restarts: { checkedAt }.
    function readDriftTime() {
        return readRecord("home-drift", "home-drift.json", 128, value => {
            if (value === null || typeof value !== "object" || Array.isArray(value)
                    || Object.keys(value).join(",") !== "checkedAt" || !Number.isSafeInteger(value.checkedAt))
                throw new Error("jarvis: home-drift=record-shape");
            return value.checkedAt;
        }, null);
    }

    // About how many tokens each home layer and the whole start text cost,
    // read again at each judgement. The guidance is the local brain's, the
    // largest, whose budgets the Setup cautions judge (ChainedEngine
    // heldByHome), so the total and its caution agree. A home the daemon
    // refused, or whose text cannot be read, has no reading.
    function publishStartText() {
        let size = { kind: "unreadable" };
        if (homeFolder.state.kind !== "refused") {
            try {
                const read = Guidance.compose("chained", "local", "", homeFolder.state.kind === "ready" ? homeFolder.state.path : null).size;
                size = { kind: "read", tokens: Guidance.tokens(read.start),
                    layers: read.home.map(layer => ({ layer: layer.layer, tokens: Guidance.tokens(layer.bytes) })) };
            } catch (error) {
                if (!/^jarvis: (home=[a-z-]{1,60}|guidance=home-[a-z-]{1,50})$/.test(error.message)) throw error;
            }
        }
        write({ v: 1, type: "start-text", gen: runner.state.gen, revision: context.revision, size });
    }

    function fault(reason) {
        if (!ending && context !== null) write({ v: 1, type: "audio-fault", gen: runner.state.gen,
            revision: context.revision, reason: String(reason).replace(/[\x00-\x1f\x7f]/g, " ").slice(0, 180) });
    }

    // One burst of released sentences needs only its last snapshot.
    // Keep a single pending message through stdout backpressure.
    let pendingDisplay = null;
    function writeDisplay() {
        if (ending || pendingDisplay === null) return;
        if (process.stdout.writableNeedDrain) {
            process.stdout.once("drain", writeDisplay);
            return;
        }
        const message = pendingDisplay;
        pendingDisplay = null;
        if (message.gen === runner.state.gen && runner.state.voiceMute.kind === "on") write(message);
    }
    function display(gen, op, words) {
        if (pendingDisplay === null) queueMicrotask(writeDisplay);
        pendingDisplay = { v: 1, type: "display", gen, op, ...words, revision: context.revision };
    }

    function write(message) {
        const wire = JSON.stringify(message);
        Protocol.accept(wire, "daemon");
        if (process.stdout.writableLength + Buffer.byteLength(wire + "\n") > Protocol.MAX_LINE_BYTES) {
            ioFailed("stdout", { code: "overflow" });
            return;
        }
        if (!process.stdout.write(wire + "\n")) process.stdin.pause();
    }

    function memoryInboxMessage(entries = null) {
        return { v: 1, type: "memory-inbox", gen: runner.state.gen, revision: context.revision,
            entries: Protocol.memoryInboxEntries(entries === null ? memory.pending() : entries) };
    }

    function publishAnswer(key, content, settle, screenOnly = false) {
        // Finish every chunk of one card before starting another. A package
        // answer can exceed both the wire line bound and stdout's buffer.
        const text = content.replace(/[\x00-\x09\x0b-\x1f\x7f]/g, " ");
        answerWrites = answerWrites.then(async () => {
            for (let i = 0; i < text.length; i += Protocol.FORWARD_CHARS) {
                if (ending) return;
                if (process.stdout.writableNeedDrain) await new Promise(resolve => process.stdout.once("drain", resolve));
                if (ending) return;
                const more = i + Protocol.FORWARD_CHARS < text.length;
                if (!more) answerNotices.set(key, settle);
                write({ v: 1, type: "forward-answer", gen: runner.state.gen, revision: context.revision,
                    key, text: text.slice(i, i + Protocol.FORWARD_CHARS), more,
                    ...(screenOnly ? { screen_only: true } : {}) });
            }
        }).catch(fatal);
    }

    function writeMemoryInbox(entries = null) {
        if (ending || context === null || memory === null) return;
        try { write(memoryInboxMessage(entries)); }
        catch (error) { diagnostic("jarvis: memory=inbox-publish\n"); }
    }
    function refreshAudioSnapshot() {
        if (!ending && context !== null && lastConfiguration !== null
                && (audio.device("microphones", "microphone", context.settings, engine.engine()) !== runner.state.checkSource
                    || audio.echoActive(engine.engine()) !== (runner.state.duplex.kind === "full"))) snapshot();
    }
    const audio = new Audio({
        session: Session, environment: process.env, clock: {
            now: () => performance.now(), set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer)
        },
        offers: devices => {
            if (ending || context === null) return;
            write({ v: 1, type: "devices", gen: runner.state.gen, revision: context.revision, ...devices });
            // A new default microphone reaches Session after Audio's own
            // update, so a check result never outlives the source it heard.
            queueMicrotask(refreshAudioSnapshot);
        },
        level: (gen, level) => {
            if (!ending && context !== null) write({ v: 1, type: "level", gen,
                revision: context.revision, level });
        },
        fault, captureSink: null, playbackSource: null, input: event => runner.dispatch(event),
        captured: event => {
            const result = audit === null ? { kind: "refuse", cause: "writer-absent" } : audit.capture(event);
            if (result.kind !== "recorded") diagnostic("jarvis: audit=write kind=capture cause=" + result.cause);
            diagnostic("jarvis: info capture=" + (event.unbroken === true ? "unbroken" : "closed") + " gen=" + event.gen + " op=" + event.op
                + " frames=" + event.frames + " peak=" + event.peak + " forwarded=" + event.forwarded);
        },
        echo: reading => {
            if (ending || context === null) return;
            write({ v: 1, type: "echo-cancel", gen: runner.state.gen, revision: context.revision, ...reading });
            queueMicrotask(refreshAudioSnapshot);
        }
    });
    const ports = unavailable();
    ports.talkWaiting = reason => {
        const owners = audio.waitingOwners().map(owner => owner.kind + "_ms=" + owner.ageMs);
        diagnostic(["jarvis: info talk-wait=" + reason, ...owners].join(" "));
    };
    ports.capture = { ...ports.capture, ...audio.capturePort };
    ports.playback = audio.playbackPort;
    ports.voiceMute = { store: storeVoiceMute };
    ports.hidden = { store: storeHidden };
    ports.callNotice = reason => write({ v: 1, type: "call-notice", gen: runner.state.gen, revision: context.revision, reason });
    // Session's fault rows reach the audit owner the first hello creates. A
    // refused row is logged by its key and never holds the session.
    ports.audit = { fault(e) {
        const result = audit === null ? { kind: "refuse", cause: "writer-absent" } : audit.fault(e);
        if (result.kind !== "recorded") diagnostic("jarvis: audit=write kind=fault cause=" + result.cause + "\n");
    } };
    ports.transcript = e => {
        if (!ending && context !== null) write({ v: 1, type: "transcript", gen: e.gen,
            revision: context.revision, role: e.role, source: e.source, origin: e.origin,
            text: e.text.replace(/[\x00-\x1f\x7f]/g, " ").slice(-Protocol.TRANSCRIPT_CHARS), stage: e.stage, rev: e.rev });
    };
    const runner = new SessionRunner(Session, ports, {
        now: () => performance.now(), set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer)
    }, (state, phase, talk) => {
        // Only the reducer's fixed outcome and refusal code belong in the log.
        if (talk !== undefined) {
            const reason = talk.outcome === "refused" ? " reason=" + talk.reason : "";
            diagnostic("jarvis: info talk=" + talk.outcome + reason);
        }
        audio.observe(state);
        observeScreen?.(state);
        if (engine !== null) engine.observe(state);
        if (voice !== null) voice.session(state);
        if (state.gate.kind === "down" && !Session.canCapture(state)) void audio.teardown("gate", ["capture", "playback"]);
        if (!ending && context !== null) write({ v: 1, type: "state", gen: state.gen,
            revision: context.revision, seq: ++seq, state, phase, brain: engine === null ? "" : engine.answering() });
    });

    function read(chunk) {
        if (ending) return;
        try {
            const framed = Protocol.feed(tail, chunk);
            tail = framed.tail;
            for (const line of framed.lines) {
                const message = Protocol.accept(line, "shell");
                if (message.type === "forward-notice") {
                    intentIdentity(message);
                    const settle = answerNotices.get(message.key);
                    answerNotices.delete(message.key);
                    settle?.(message.delivery !== "failed", message.delivery === "shown");
                    continue;
                }
                // The Jarvis console's open state sets the owner-asks read period
                // (OwnerAsks.setConsole).
                if (message.type === "intent" && ["owner-asks-refresh", "owner-asks-section", "owner-ask-action", "console-shown", "console-hidden"].includes(message.intent)) {
                    intentIdentity(message);
                    if (message.intent === "owner-ask-action") {
                        if (context.locked) write({ v: 1, type: "owner-ask-answer", gen: runner.state.gen, revision: context.revision,
                            result: { v: 1, requestId: message.request.requestId, kind: "not-sent", state: null,
                                cause: "Unlock your session first." } });
                        else ownerAsks.act(message.request);
                    } else if (message.intent === "owner-asks-section") ownerAsks.setSection(message.section);
                    else if (message.intent === "console-shown" || message.intent === "console-hidden") ownerAsks.setConsole(message.intent === "console-shown");
                    else ownerAsks.refresh();
                    continue;
                }
                // The Jarvis main screen's end: the package's role may have
                // changed in the same home, so it is read again.
                if (message.type === "intent" && message.intent === "main-host-read") {
                    intentIdentity(message);
                    satellite.refresh();
                    continue;
                }
                // The Settings tab's opening, or a finished update, asks for the
                // selected home's package drift (Drift.js); another tab of the
                // Jarvis page and a Voice start never do.
                if (message.type === "intent" && message.intent === "home-drift") {
                    intentIdentity(message);
                    drift.request();
                    continue;
                }
                if (message.type === "intent" && message.intent === "reply-set") {
                    intentIdentity(message);
                    if (homeFolder.state.kind === "ready" && message.home === Home.relativeHome(homeFolder.state.path, process.env.HOME))
                        replies.set(message.key, message.value, context.locked ? "locked" : satellite.main() ? null : "main-only");
                    continue;
                }
                if (message.type === "intent" && message.intent === "task-open") {
                    intentIdentity(message);
                    void (context.locked ? Promise.resolve("session-locked") : tasks.open(message.task)).then(answer => {
                        if (!ending) write({ v: 1, type: "task-open", gen: runner.state.gen,
                            revision: context.revision, task: message.task, answer });
                    });
                    continue;
                }
                if (message.type === "intent" && message.intent === "task-stop") {
                    intentIdentity(message);
                    const task = message.task;
                    void tasks.stop(task).then(answer => {
                        if (!ending) write({ v: 1, type: "task-answer", gen: runner.state.gen,
                            revision: context.revision, task, answer });
                    });
                    continue;
                }
                if (message.type === "intent" && (message.intent === "memory-confirm" || message.intent === "memory-discard")) {
                    intentIdentity(message);
                    try {
                        if (memory === null) throw new Error("jarvis: memory=unavailable");
                        if (message.intent === "memory-confirm") memory.confirm(message.id, message.hash);
                        else memory.discard(message.id, message.hash);
                    } catch (error) {
                        const cause = /^jarvis: memory=([a-z-]+)$/.exec(error.message)?.[1] ?? "intent";
                        diagnostic("jarvis: memory=" + cause + "\n");
                    }
                    writeMemoryInbox();
                    continue;
                }
                if (message.type === "intent" && message.intent === "task-respond") {
                    intentIdentity(message);
                    const answer = answerTask(message.task, message.prompt, message.answer);
                    write({ v: 1, type: "task-response", gen: runner.state.gen,
                        revision: context.revision, task: message.task, prompt: message.prompt, answer });
                    void tasks.observe();
                    continue;
                }
                if (message.type === "screen-reloaded") {
                    intentIdentity(message);
                    reloadScreen?.();
                    continue;
                }
                if (message.type === "requirements-scan") {
                    intentIdentity(message);
                    if (message.scan > requirementsScan) {
                        requirementsScan = message.scan;
                        void shell.refresh();
                    }
                    continue;
                }
                if (message.type === "tui-state") {
                    intentIdentity(message);
                    tasks.tuiState(message.running);
                    continue;
                }
                // A local voice setup run (ChainedEngine localSetup): a start
                // is answered once the sidecar has exited; an end needs none.
                if (message.type === "local-setup") {
                    intentIdentity(message);
                    if (!message.running) engine.localSetup(false);
                    else void engine.localSetup(true).then(() => {
                        if (!ending) write({ v: 1, type: "local-setup", gen: runner.state.gen, revision: context.revision });
                    });
                    continue;
                }
                if (message.type === "reply") {
                    intentIdentity(message);
                    requests.reply(message);
                    continue;
                }
                if (message.type === "indicator") {
                    if (context === null || message.revision !== context.revision)
                        throw new Error("jarvis: protocol=indicator-identity");
                    // Orb mapping is service lifetime input; a positive bar
                    // frame belongs to the generation its badge presented.
                    runner.dispatch({ type: "indicator", gen: message.gen, shown: message.shown, bar: message.bar });
                    continue;
                }
                if (message.type === "intent") {
                    intentIdentity(message);
                    // Key edges are ordered input, not asynchronous completions.
                    // The observed gen can lag a down followed immediately by up.
                    if (message.intent === "confirm" || message.intent === "cancel") {
                        runner.dispatch({ type: message.intent === "cancel" ? "approval-cancel" : "confirm",
                            gen: message.gen, id: message.id, digest: message.digest, source: message.source });
                    } else if (message.intent === "always") {
                        runner.dispatch({ type: "always", gen: message.gen, id: message.id, digest: message.digest, always: message.always });
                    } else {
                        // No hello follows an edit inside the home folder, nor
                        // the network's return after a failed read of the
                        // ElevenLabs voices or a local model catalog. A request made while one holds
                        // the engine judges it again first: a repaired folder
                        // takes the request, and the voices are read again.
                        if ((message.intent === "talk-down" || message.intent === "say") && (engine.homeHeld() || engine.voicesHeld() || engine.modelsHeld())) judgeSetup();
                        const dispatch = () => {
                            runner.dispatch(message.intent === "voice-mute" ? { type: "voice-mute-toggle" }
                                : message.intent === "say" ? { type: "say", text: message.text }
                                : message.intent === "preview" ? { type: "preview", voice: message.voice }
                                : { type: message.intent });
                        };
                        if (message.intent === "stop") audit.cleanup(message.intent, dispatch);
                        else dispatch();
                    }
                    continue;
                }
                if (message.type === "shown") {
                    intentIdentity(message);
                    const hold = runner.state.approval;
                    runner.dispatch({ type: "shown", gen: message.gen, op: hold.op, id: message.id });
                    continue;
                }
                if (context !== null && (message.revision !== context.revision
                        || JSON.stringify(message.directories) !== JSON.stringify(context.directories)))
                    throw new Error("jarvis: protocol=identity");
                const first = context === null;
                let taskEvent = null;
                if (first) {
                    taskEvent = Tasks.publish(message.directories.data, __dirname);
                    // A crash between an exit record and prune can leave an
                    // extra ended task. Recovery uses the same locked writer.
                    const recovered = cp.spawnSync(process.execPath,
                        [taskEvent, "--state", message.directories.state, "--prune"], {
                            env: { PATH: process.env.PATH || "/usr/bin:/bin", LANG: "C.UTF-8" },
                            encoding: "utf8", maxBuffer: 8192
                        });
                    if (recovered.error) throw new Error("jarvis: tasks=recovery:" + recovered.error.code);
                    if (recovered.status !== 0) throw new Error("jarvis: tasks=recovery status="
                        + recovered.status + " signal=" + recovered.signal + " cause=" + recovered.stderr.trim());
                }
                context = message;
                if (first) {
                    ownerAsks = OwnerAsks.create({ Protocol, environment: process.env,
                        log: line => diagnostic(line + "\n"),
                        publish: snapshot => {
                            if (!ending) write({ v: 1, type: "owner-asks", gen: runner.state.gen, revision: context.revision, snapshot });
                        },
                        publishPage: page => {
                            if (!ending) write({ v: 1, type: "owner-asks-page", gen: runner.state.gen, revision: context.revision, ...page });
                        },
                        answer: result => {
                            if (!ending) write({ v: 1, type: "owner-ask-answer", gen: runner.state.gen, revision: context.revision, result });
                        } });
                    homes = readHomes();
                    publishHomes();
                    drift = Drift.create({ run: Child.run, kendex: () => commandFile("kendex"), environment: process.env,
                        clock: { wallNow: Date.now, set: clock.set, clear: clock.clear },
                        load: () => {
                            try { return readDriftTime(); }
                            catch (error) {
                                // An unreadable time reads the home again now and
                                // replaces the record; it skips no reading.
                                if (!/^jarvis: home-drift=/.test(error.message)) throw error;
                                diagnostic(error.message);
                                return null;
                            }
                        },
                        store: at => storeRecord("home-drift", "home-drift.json", { checkedAt: at }),
                        publish: publishDrift, log: diagnostic });
                    replies = Replies.create({ run: Child.run, environment: process.env, accept: Protocol.replies,
                        publish: publishReplies, log: diagnostic, kendex: () => commandFile("kendex"), acceptWrite: Protocol.replyWrite });
                    const auditFailures = rows => {
                        if (!ending) write({ v: 1, type: "audit-failures", gen: runner.state.gen,
                            revision: context.revision, rows });
                    };
                    audit = Audit.create({ state: context.directories.state, changed: auditFailures });
                    auditFailures(audit.failures());
                    fs.mkdirSync(context.directories.runtime, { recursive: true, mode: 0o700 });
                    // A Yes with Always allow, audited, asks the shell to save
                    // the key in the plugin's alwaysAllow setting; only the
                    // shell writes settings (configuration.md). A forward's
                    // row also keeps the Yes that saved it (D148).
                    const allow = (grant, label, confirmation) => {
                        if (!ending) write({ v: 1, type: "allow", gen: runner.state.gen, revision: context.revision, grant, label,
                            ...(confirmation === undefined ? {} : { confirmation }) });
                    };
                    const router = ToolRouter.create({ session: Session, state: () => runner.state,
                        dispatch: event => runner.dispatch(event), audit,
                        context: () => ({ profile: context.settings.safetyLevel, locked: context.locked, allowed: context.settings.alwaysAllow.map(row => row.grant),
                            // The hello's rows passed Protocol.grantList, so a
                            // forward row holds its confirmation.
                            get saved() { return new Map(context.settings.alwaysAllow.filter(row => row.confirmation !== undefined)
                                .map(row => [row.grant, row.confirmation])); },
                            get denied() { return deniedOrNull(); } }),
                        allow,
                        result: value => gate.deliver(value) || bridge.deliver(value) || runner.ports.brain.outcome(value),
                        routed: turn => engine?.brain.routed(turn),
                        release: (item, turn) => engine.release.query(item, turn),
                        forwarding: () => satellite?.session() ?? null });
                    // A harness brain opens the bridge's session for its conversation;
                    // until one is selected no socket exists.
                    bridge = ToolBridge.create({ router, state: () => runner.state, audit,
                        directory: context.directories.runtime, release: { prepare: (value, recipients) => engine.release.prepare(value, recipients) },
                        answered: (value, tool) => engine.brain.bridged(value, tool),
                        sent: (value, labels) => engine.brain.retained(value, labels) });
                    gate = HarnessGate.create({ router, state: () => runner.state,
                        refused: value => engine.brain.bridged(value) });
                    router.register("harness", gate.executor);
                    // Executor owners register only after their real probes.
                    Object.assign(runner.ports, router.ports);
                    shell = Shell.install({ router, roots: trustedRoots, failed: fatal,
                        status: availability => {
                            if (!ending) write({ v: 1, type: "shell-status", gen: runner.state.gen,
                                revision: context.revision, availability });
                        } });
                    requests = ShellRequests.create({ Protocol, clock, write: fields =>
                        write({ v: 1, type: "request", gen: runner.state.gen, revision: context.revision, ...fields }) });
                    executors = Executors.register(router, { find: commandFile, environment: process.env, clock,
                        desktop: { Dispatch, Launch, request: requests.send, clock,
                            environment: hyprctlEnvironment(), commands: ["gio"].filter(onPath) },
                        // The engine exists before the first turn that could route a capture.
                        web: { conversation: () => engine?.release.search() ?? null, audit,
                            cap: () => context.settings.weeklyOpenaiCap },
                        vision: { directory: path.join(context.directories.runtime, "vision"), state: () => runner.state,
                            route: () => engine.images() ? "image" : "text",
                            privateWindows: () => context.settings.privateWindows },
                        // The present release judge alone decides whether
                        // Skydive's words may go to the brain with no question.
                        screen: { directory: path.join(context.directories.runtime, "screen"), data: context.directories.data,
                            bindSession: observe => { observeScreen = observe; },
                            bindReload: reload => { reloadScreen = reload; },
                            state: () => runner.state, settings: () => context.settings, locked: () => context.locked !== false, request: requests.send,
                            released: item => engine.release.search()?.release(item).kind === "send",
                            publish: value => {
                                if (!ending) write({ v: 1, type: "screen-task", gen: runner.state.gen, revision: context.revision, screenTask: value });
                            } } });
                    const environment = hyprctlEnvironment();
                    for (const name of ["WAYLAND_DISPLAY", "YDOTOOL_SOCKET"])
                        if (process.env[name] !== undefined) environment[name] = process.env[name];
                    input = Input.create({ request: requests.send, environment, runtime: context.directories.runtime, find: commandFile,
                        commands: ["wtype", "wlrctl", "ydotool"].filter(onPath) });
                    void input.ready().then(record => {
                        if (ending) return;
                        router.register("input", record);
                        router.register("typing", input.textRecord);
                        if (record.commands.length > 0)
                            write({ v: 1, type: "input-ready", gen: runner.state.gen, revision: context.revision, commands: record.commands });
                    });
                    // The package's role reading (Satellite.js) is the one
                    // answer to whether this computer is Jarvis main; a role
                    // not yet read is not main.
                    const jarvisMain = () => satellite !== null && satellite.main();
                    browser = Browser.install({ router, environment: process.env, main: jarvisMain,
                        answer: (item, gen, current) => voice.answer(item, undefined, gen, current),
                        log: line => diagnostic(line + "\n"),
                        shared: { "vgs-diagnose": require("./Core.js").diagnoseSkill() },
                        home: () => homeFolder.state.kind === "ready" ? homeFolder.state.path : null });
                    satellite = Satellite.create({ environment: process.env, acceptReach: Protocol.mainReach,
                        saved: scope => require("./Policy.js").standingForward(scope, context.settings.alwaysAllow.map(row => row.grant)),
                        receipts: { read: () => readRecord("forward-receipts", "forward-receipts.json", 65536, value => value, []),
                            write: rows => storeRecord("forward-receipts", "forward-receipts.json", rows) },
                        runtime: context.directories.runtime, fatal,
                        // Role reads can use the session command before Setup
                        // finishes. Forwarding and answer waits use a ready home.
                        home: () => context.settings.home === "" ? null : context.settings.home,
                        ready: () => homeFolder.state.kind === "ready",
                        log: line => diagnostic(line + "\n"),
                        waiting: (gen, waiting) => {
                            if (!ending) runner.dispatch({ type: "forward-wait", gen, waiting });
                        },
                        answer: (item, gen, key, current, settle) => voice.answer(item,
                            { gen, current, spoken: () => settle(true),
                                open: (screenOnly, displayed) => publishAnswer(key, item.content, (success, shown) => {
                                    displayed?.(shown);
                                    settle(success);
                                }, screenOnly) }),
                        publish: (reach, home) => {
                            if (!ending) write({ v: 1, type: "main-reach", gen: runner.state.gen, revision: context.revision, home, reach });
                        } });
                    router.register("satellite", satellite.executor);
                    router.register("satellite-stop", satellite.stopExecutor);
                    files = Files.install({ router, denied, clock });
                    memory = Memory.install({ router, directory: path.join(context.directories.state, "memory"),
                        home: () => homeFolder.state.kind === "ready" ? homeFolder.state.path : null,
                        main: jarvisMain,
                        memoryNotes: () => context.settings.memoryNotes,
                        log: line => diagnostic(line + "\n"),
                        notify: entries => writeMemoryInbox(entries) });
                    if (memory.kind === "refused") {
                        diagnostic("jarvis: " + memory.cause + "\n");
                        write({ v: 1, type: "memory", gen: runner.state.gen, revision: context.revision, cause: memory.cause });
                        memory = null;
                    }
                    const routerSync = runner.ports.tools.sync;
                    runner.ports.tools.sync = state => {
                        if (satellite !== null) satellite.sync(state);
                        routerSync(state);
                        if (browser !== null) browser.sync(state);
                    };
                    // The daemon, not the model, writes every task line and
                    // runs its notification, outside the router and policy.
                    voice = TaskVoice.create({ session: Session, state: () => runner.state,
                        dispatch: event => runner.dispatch(event), log: line => diagnostic(line + "\n"),
                        screen: (content, displayed) => publishAnswer("forward-" + require("node:crypto").randomBytes(32).toString("hex"),
                            content, (_success, shown) => displayed(shown), true),
                        notify: (title, body, signal) => {
                            const file = commandFile("notify-send");
                            return file === null ? null : Desktop.runCommand(file, "notify-send",
                                Desktop.ARGV["notify.notification"]({ title, body }), { environment: process.env, signal, clock });
                        } });
                    // The task executor needs an agent profile and a release port
                    // for the task's recipients. Task handoff orchestration owns
                    // that separate release decision. Until it registers the executor,
                    // TaskRunner only observes and stops recorded tasks.
                    tasks = TaskRunner.create({ directories: context.directories, engine: taskEvent, backend: __dirname,
                        settings: () => context.settings,
                        accounts: (agent, reference) => {
                            const account = new Accounts(context.directories.state, process.env).resolve(reference);
                            return account !== null && account.provider === agent && account.source.kind === "cli"
                                ? account.source.directory : null;
                        },
                        changed: views => {
                            voice.observe(views);
                            const rows = Tasks.rows(views);
                            const signature = JSON.stringify(rows);
                            if (!ending && signature !== publishedTasks) {
                                publishedTasks = signature;
                                write({ v: 1, type: "task-list", gen: runner.state.gen, revision: context.revision, rows });
                            }
                        },
                        promptsChanged: prompts => {
                            voice.prompts(prompts);
                            if (!ending) write({ v: 1, type: "task-prompts", gen: runner.state.gen,
                                revision: context.revision, prompts });
                        },
                        display: { run: taskTui },
                        count: count => {
                            if (!ending) write({ v: 1, type: "tasks", gen: runner.state.gen,
                                revision: context.revision, count });
                        },
                        failed: fatal,
                        clock: { now: Date.now, set: (fn, ms) => setTimeout(fn, ms).unref(), clear: timer => clearTimeout(timer) } });
                    const state = context.directories.state;
                    engine = ChainedEngine.create({ session: Session, state: () => runner.state, audit, router,
                        accounts: () => new Accounts(state, process.env), request: requests.send,
                        policy: () => ({ profile: "standard", cloudVision: context.settings.cloudVision }), fault,
                        display,
                        captionLimit: Protocol.TRANSCRIPT_CHARS, dispatch: event => runner.dispatch(event), clock, configured, fatal,
                        log: line => diagnostic(line + "\n"),
                        modelUsed: choice => write({ v: 1, type: "model-fallback", gen: runner.state.gen, revision: context.revision, ...choice }),
                        renewal: gen => write({ v: 1, type: "voice-renewal", gen, revision: context.revision }), allow,
                        harness: { bridge, gate, env: process.env, runtime: () => context.directories.runtime },
                        tasks: { held: () => tasks.held(),
                            answer: (task, prompt, value) => {
                                const answer = answerTask(task, prompt, value);
                                void tasks.observe();
                                return answer;
                            },
                            interrupted: (gen, ask) => voice.interrupted(gen, ask), released: (gen, ask) => voice.released(gen, ask),
                            spoken: (gen, text) => voice.spoken(gen, text),
                            withheld: (gen, text, ask) => voice.withheld(gen, text, ask) },
                        trace: { marker: process.env.VGS_TEST_RUN, file: process.env.VGS_JARVIS_TRACE },
                        directories: context.directories, home: () => homeFolder.state, rejudge: judgeSetup,
                        replies: () => replies.current(), localTime: () => new Date() });
                    const actionApproval = runner.ports.approval;
                    runner.ports.approval = {
                        show: e => { if (e.purpose === "action") actionApproval.show(e); },
                        end: e => e.purpose === "action" ? actionApproval.end(e) : engine.release.ended(e),
                        refused: e => e.purpose === "action" ? actionApproval.refused(e) : engine.release.refused(e)
                    };
                    runner.ports.release = engine.release;
                    runner.ports.brain = engine.brain;
                    runner.ports.restart = engine.restart;
                    runner.ports.speech = engine.speech;
                    runner.ports.capture = { ...runner.ports.capture, collect: engine.collect };
                    runner.ports.playback = engine.playback(audio.playbackPort);
                    audio.captureSink = engine.captureSink;
                    audio.playbackSource = engine.playbackSource;
                }
                if (first) retireMute();
                if (first) {
                    try { require("./EchoCancel.js").retire(process.env); }
                    catch { diagnostic("jarvis: echo-cancel=migration-failed"); }
                }
                if (first) audio.others = require("./OtherSound.js").create({ audio, fault,
                    file: path.join(context.directories.runtime, "other-sound.json") });
                if (first && readVoiceMute()) runner.dispatch({ type: "voice-mute" });
                if (first && readHidden()) runner.dispatch({ type: "hidden" });
                judgeSetup();
                write({ v: 1, type: "echo-cancel", gen: runner.state.gen, revision: context.revision, ...audio.echoRoute });
                if (memory !== null) writeMemoryInbox();
                if (first) void audio.discover().catch(error => {
                    if (!ending) audio.fault(error.message);
                });
                if (first) void tasks.observe();
            }
        } catch (error) {
            fatal(error);
        }
    }
    process.stdout.on("drain", () => { if (!ending) process.stdin.resume(); });
    function ioFailed(channel, error) {
        if (ending) return;
        ending = true;
        const released = teardown(channel);
        refuse(74, "jarvis: " + channel + "=" + error.code);
        // Node's standard output can retain a blocked write after destroy.
        // Audio exits first; a failed pipe cannot keep the daemon alive.
        void Promise.all([released, ownerAsksClosed, satelliteClosed]).then(() => process.exit(74));
    }
    process.stdout.on("error", error => ioFailed("stdout", error));
    process.stdin.on("error", error => ioFailed("stdin", error));
    process.stdin.on("data", chunk => read(decoder.write(chunk)));
    function terminate() {
        if (ending) return;
        ending = true;
        void Promise.all([teardown("lease"), ownerAsksClosed, satelliteClosed]).then(() => process.exit(process.exitCode ?? 0));
    }
    process.once("SIGTERM", terminate);
    process.once("SIGINT", terminate);
    process.stdin.on("end", () => {
        read(decoder.end());
        if (ending) return;
        ending = true;
        void teardown("lease");
        if (tail !== "") refuse(65, "jarvis: protocol=unterminated-line");
        // No child or handle holds the process alive after lease loss.
    });
}
