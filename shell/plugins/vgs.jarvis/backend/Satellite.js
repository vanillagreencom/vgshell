// The one owner of the Jarvis package's satellite contract: the
// fleet.forward executor, the hand-off of Main Jarvis host to the package's
// main-host setting, and the read of the main's reachability. Every call is
// the home's session command by argv (SessionCommand.place); the package
// owns the SSH connection, the outbox, retries and the answer.
"use strict";
const fs = require("node:fs");
const crypto = require("node:crypto");
const os = require("node:os");
const path = require("node:path");
const { performance } = require("node:perf_hooks");
const Child = require("./Child.js");
const Redact = require("./Redact.js");
const SessionCommand = require("./SessionCommand.js");

// Above the package's 45 s budget for one forward run (forward.py
// DRAIN_SECONDS), so the package records why before this bound ends it.
const FORWARD_MS = 50000;
// A recovery bound for a hung local read or write; the status read starts
// no SSH call (the package's workflows/session.md).
const LOCAL_MS = 5000;
const OUTPUT_BYTES = 16 * 1024;
// The package returns complete answers in status --main. Bound the shared
// snapshot and refuse an oversized one whole.
const STATUS_BYTES = 16 * 1024 * 1024;
// forward-wait owns each key's read. Its one-hour timeout gives the
// caller a recovery point. A helper that misses it is retried on reach.
const WAIT_SECS = 3600;
const WAIT_MS = WAIT_SECS * 1000 + LOCAL_MS;
// Limit the selected route's wait helpers independently of the stored
// correlations. A full route leaves room for a new selection.
const RECEIPTS = 16;
const STORED_RECEIPTS = RECEIPTS * 2;
// The managed launcher lets the old group run for five seconds after TERM
// (docs/architecture/runtime.md § Process). A status read during that
// grace may miss a forward that is still reaching the package outbox.
const REPLACEMENT_GRACE_MS = 5000;
const KEY = /^forward-[a-f0-9]{64}$/;
const PROBE_KEY = "forward-" + "0".repeat(64);
const ROUTE = /^[a-f0-9]{64}$/;
const REF = /^[!-~]{1,128}$/;
const routeOf = (folder, main) => crypto.createHash("sha256").update(JSON.stringify([folder, main])).digest("hex");
const receiptId = item => item.route + item.ref;
// The package's watch loop drains the outbox every FORWARD_EVERY_SECS (60,
// watch.py), so the reading changes no more often.
const READ_EVERY_MS = 60000;
// Beside a session call's own variables (SessionCommand.callEnvironment):
// the agent the forward's SSH call signs with.
const SSH_ENVIRONMENT = ["SSH_AUTH_SOCK"];
// A refused call's first stderr line, by its verb: a forward that queued no
// entry and sent nothing (forward.py main), or a main-host setting the
// setter stored nothing of (session.py main_host).
const REFUSED = /^jarvis-session: (forward|forward-wait|main-host)=refused cause=([a-z0-9-]{1,60})/;
// The package's argparse refusal of a verb or flag it lacks (session.py
// Arguments.error): an installed package older than the call.
const ARGUMENTS = /^jarvis-session: arguments=invalid/;
// The lines the main reads as a request's caller and its provenance: a
// first line `voice-request: caller=...` (the package's agent-reach.md
// § Main and satellites) and the `forwarded-request:` line forward.py
// appends. Text holding either line could claim the owner.
const CLAIM = /^(voice-request|forwarded-request):/;
// Python's str.splitlines boundaries, where a line the main reads can start.
const LINES = /\r\n|[\n\r\v\f\x1c-\x1e\x85\u2028\u2029]/;
const CLOCK = { set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) };
const SESSION_PREFIX = "vgs-voice:";

/**
 * The host part of a Main Jarvis host value, as the package's role names
 * it: DEST of DEST:/abs/home (watch.py role), or the bare host.
 */
function hostOf(value) {
    const colon = value.indexOf(":");
    return colon === -1 ? value : value.slice(0, colon);
}

/**
 * The package's setting for VALUE in the home FOLDER: "" for this machine,
 * a value holding ":/" unchanged, and a bare host as HOST:FOLDER, the main
 * home at the same path. The package judges the result.
 */
function settingOf(value, folder) {
    return value === "" || value.includes(":/") ? value : value + ":" + folder;
}

/** The cause of VERB's refusal in a call's STDERR, or undefined. */
function refusal(verb, stderr) {
    const match = REFUSED.exec(stderr.split("\n")[0]);
    return match !== null && match[1] === verb ? match[2] : undefined;
}

/** Whether TEXT holds a line, trimmed and case-folded, that opens as CLAIM does. */
function claims(text) {
    return text.split(LINES).some(line => CLAIM.test(line.trim().toLowerCase()));
}

/**
 * The reading for VALUE, the Main Jarvis host setting, when its setter
 * refused it with CAUSE (session.py main_host): a value the package's role
 * rule judges no host reads as an unparsed setting; a setting it could not
 * read or store, or a setter that did not answer, as a package that did
 * not answer as expected.
 */
function refused(cause, value) {
    return cause === "setting-invalid" ? { kind: "satellite", host: hostOf(value), reachable: null, cause }
        : { kind: "unavailable", host: hostOf(value), cause: cause === "setter-absent" ? "package-old" : "package-unread" };
}

/**
 * The reading `status --main` ANSWER gives for VALUE, the Main Jarvis host
 * setting: main only when both name this computer; {kind:"satellite", host,
 * reachable, cause} while the package names VALUE's main; else
 * {kind:"unavailable", host, cause}, "setting-unhanded" when the package
 * names this computer or another main, naming the package's host while
 * VALUE is empty; "package-unread" for any other answer.
 */
function reading(answer, value, acceptReach) {
    const host = hostOf(value);
    if (answer === null || typeof answer !== "object" || answer.v !== 1) return { kind: "unavailable", host, cause: "package-unread" };
    if (value === "") {
        if (answer.role === "main") return { kind: "main" };
        if (answer.role === "satellite") {
            const held = { kind: "unavailable", host: answer.main, cause: "setting-unhanded" };
            // The package's stored host bypasses the VGS setting's admission.
            // Use publication's wire judge before returning that new input.
            if (answer.main !== "" && acceptReach(held)) return held;
        }
        return { kind: "unavailable", host, cause: "package-unread" };
    }
    if (answer.role === "satellite" && answer.cause === "setting-invalid") return refused("setting-invalid", value);
    if (answer.role === "main" || answer.role === "satellite" && answer.main !== host)
        return { kind: "unavailable", host, cause: "setting-unhanded" };
    if (answer.role !== "satellite" || ![true, false, null].includes(answer.reachable))
        return { kind: "unavailable", host, cause: "package-unread" };
    return { kind: "satellite", host, reachable: answer.reachable,
        cause: answer.reachable === false ? "main-unreachable" : "" };
}

function statusKeys(snapshot) {
    if (!Array.isArray(snapshot.requests) || !Array.isArray(snapshot.answers)) return null;
    const byRef = new Map(), seen = new Set();
    function add(row) {
        if (typeof row?.key !== "string" || !KEY.test(row.key) || seen.has(row.key)
                || typeof row.request !== "string" || !REF.test(row.request)) return false;
        seen.add(row.key);
        const matches = byRef.get(row.request);
        if (matches === undefined) byRef.set(row.request, [row.key]);
        else matches.push(row.key);
        return true;
    }
    for (const row of snapshot.requests)
        if (!add(row) || !["queued", "delivered", "read"].includes(row.state)) return null;
    for (const row of snapshot.answers)
        if (!add(row) || typeof row.answer !== "string" || !REF.test(row.answer) || typeof row.text !== "string") return null;
    return byRef;
}

/**
 * create({home, homeBlock, mainHost, environment, publish, acceptReach, log}) builds the owner.
 * home() answers the ready home folder or null; homeBlock() answers, while
 * home() is null, "not-set-up" for a chosen folder Setup has yet to set up
 * (D126), else null for no folder; mainHost() the Main Jarvis
 * host setting; environment is the daemon's; publish(reach) receives each
 * reading; acceptReach is the wire's main-reach judge. runtime is the
 * daemon's private runtime directory; fatal ends it if a lease or receipt
 * cannot be recorded safely. receipts holds identifiers only. waiting
 * receives changes to the visible wait. answer receives agent-labelled
 * content and an eligibility predicate for speech. Its last argument
 * settles delivery: true retires the receipt, false leaves its answer
 * available for notification on the next ordinary reach read.
 */
function create({ home, homeBlock = () => null, mainHost, environment, runtime, publish, acceptReach, log,
    waiting = () => {}, answer = null, receipts = null,
    fatal = error => { throw error; }, clock = CLOCK, now = () => performance.now(), run = Child.run, place = SessionCommand.place }) {
    let last = null;
    let controller = null;
    let timer = null;
    const reads = new Set();
    let setting = Promise.resolve();
    let started = false;
    // While a choice runs its setter, no read starts: the choice reads after.
    let choosing = false;
    // The setting the last choice's setter refused, {folder, setting, cause}, or
    // null: the package kept its previous value, so its status names that
    // one, and the reading names the refusal until the next choice.
    let rejected = null;
    let closed = false;
    let voiceSession = null;
    let binding = null;
    let lease = null;
    let owner = null;
    const pending = new Map();
    const waiters = new Map();
    const forwards = new Set();
    const shutdown = new AbortController();
    let waitRoute = null;
    let request = {};
    let waitingGen = null;
    let closeWork = null;

    if (receipts !== null) {
        const rows = receipts.read();
        if (!Array.isArray(rows) || rows.length > STORED_RECEIPTS) throw new Error("jarvis: satellite=receipt-record");
        const byRoute = new Map(), keys = new Set();
        const recoverAfter = now() + REPLACEMENT_GRACE_MS;
        for (const row of rows) {
            if (!row || Object.keys(row).sort().join(",") !== "key,ref,route"
                    || row.key !== null && (typeof row.key !== "string" || !KEY.test(row.key))
                    || typeof row.route !== "string" || !ROUTE.test(row.route)
                    || typeof row.ref !== "string" || !REF.test(row.ref))
                throw new Error("jarvis: satellite=receipt-record");
            const id = receiptId(row), keyId = row.route + row.key;
            if (pending.has(id) || keys.has(keyId)) throw new Error("jarvis: satellite=receipt-duplicate");
            if (row.key !== null) keys.add(keyId);
            const count = (byRoute.get(row.route) ?? 0) + 1;
            if (count > RECEIPTS) throw new Error("jarvis: satellite=receipt-record");
            byRoute.set(row.route, count);
            pending.set(id, { ...row, gen: null, recoverAfter });
        }
    }

    function saveReceipts() {
        try { receipts?.write([...pending.values()].map(({ key, route, ref }) => ({ key, route, ref }))); }
        catch (error) { fatal(error); throw error; }
    }

    function retireReceipt(id, item) {
        if (closed || pending.get(id) !== item) return;
        pending.delete(id);
        saveReceipts();
        showWait();
    }

    function current(item) {
        return !closed && item.request === request && item.binding === binding && binding !== null
            && binding.home === home() && binding.main === settingOf(mainHost(), binding.home);
    }

    function showWait() {
        const gen = [...pending.values()].find(item => item.key !== null && item.answerId === undefined
            && item.route === waitRoute && current(item))?.gen ?? null;
        if (gen === waitingGen) return;
        if (waitingGen !== null) waiting(waitingGen, false);
        waitingGen = gen;
        if (gen !== null) waiting(gen, true);
    }

    function newRequest() {
        request = {};
        showWait();
    }

    function selectedRoute() {
        const folder = home();
        const value = mainHost();
        return folder === null || value === "" ? null : routeOf(folder, settingOf(value, folder));
    }

    function cancelOtherWaits(route) {
        for (const [item, job] of waiters)
            if (item.route !== route) job.controller.abort();
    }

    async function waitForAnswer(location, id, item, job) {
        const { signal } = job.controller;
        const startedAt = performance.now();
        const result = await session(location, ["forward-wait", "--key", item.key, "--timeout", String(WAIT_SECS)], WAIT_MS, signal);
        if (closed || signal.aborted || item.route !== selectedRoute()) return;
        if (result.kind !== "exited") {
            log("jarvis: satellite=forward-wait cause=" + result.reason);
            return;
        }
        if (result.code === 2 && refusal("forward-wait", result.stderr) === "key-unknown") {
            retireReceipt(id, item);
            return;
        }
        if (result.code === 2 && ARGUMENTS.test(result.stderr)) {
            waitRoute = null;
            showWait();
            show({ kind: "unavailable", host: hostOf(mainHost()), cause: "package-old" });
            return;
        }
        let state;
        try { state = JSON.parse(result.stdout); } catch { state = null; }
        if (state?.v === 1 && state.key === item.key) {
            if (result.code === 1 && state.state === "failed" && state.answer === null
                    && ["answer-unseen", "stop", "answered-already"].includes(state.cause)) {
                retireReceipt(id, item);
                return;
            }
            if (result.code === 0 && state.state === "answered" && typeof state.answer === "string"
                    && /^[!-~]{1,128}$/.test(state.answer) && state.cause === null) {
                item.answerId = state.answer;
                refresh();
                return;
            }
            if (result.code === 75 && ["queued", "delivered", "read"].includes(state.state)
                    && state.answer === null && performance.now() - startedAt >= WAIT_SECS * 1000) return "renew";
        }
        log("jarvis: satellite=forward-wait cause=unread");
    }

    function collectAnswers(location, route, snapshot) {
        for (const [id, item] of pending) {
            if (item.route !== route || item.key === null || item.delivering) continue;
            if (item.answerId !== undefined) {
                const matches = Array.isArray(snapshot.answers)
                    ? snapshot.answers.filter(row => row?.key === item.key && row.answer === item.answerId)
                    : [];
                if (matches.length !== 1 || matches[0].request !== item.ref
                        || typeof matches[0].text !== "string" || !matches[0].text.trim()) {
                    log("jarvis: satellite=answer cause=unread");
                    // Recheck the key through its owner if a ready answer
                    // disappeared between the wait and the snapshot.
                    delete item.answerId;
                    showWait();
                    continue;
                }
                const settle = success => {
                    if (closed || pending.get(id) !== item || item.delivering !== settle) return;
                    if (success === true) retireReceipt(id, item);
                    else {
                        item.delivering = null;
                        item.retryNotice = true;
                    }
                };
                item.delivering = settle;
                showWait();
                try {
                    answer({ content: matches[0].text, labels: ["agent"] }, item.gen, item.key,
                        () => !item.retryNotice && current(item), settle);
                } catch {
                    settle(false);
                    log("jarvis: satellite=answer cause=delivery");
                }
            } else startWait(location, id, item);
        }
    }

    // status --main lists every open request and every kept answer
    // (Jarvis package forward.py status). A partial or unjudged snapshot
    // gives no absence evidence. Use the router's unique audit reference
    // only to recover a key, then use the ordinary keyed answer route.
    function recoverReceipts(route, snapshot, readAt) {
        const unresolved = [...pending].filter(([, item]) => item.route === route && item.key === null && readAt >= item.recoverAfter);
        if (unresolved.length === 0) return;
        const keys = statusKeys(snapshot);
        if (keys === null) return;
        let changed = false;
        for (const [id, item] of unresolved) {
            const matches = keys.get(item.ref);
            if (matches === undefined) pending.delete(id);
            else if (matches.length === 1) item.key = matches[0];
            else continue;
            changed = true;
        }
        if (changed) {
            saveReceipts();
            showWait();
        }
    }

    function startWait(location, id, item) {
        if (closed || choosing || waiters.has(item)) return;
        const job = { controller: new AbortController(), work: null };
        waiters.set(item, job);
        job.work = waitForAnswer(location, id, item, job).then(outcome => {
            waiters.delete(item);
            if (outcome === "renew" && item.route === selectedRoute()) startWait(location, id, item);
        }, () => {
            waiters.delete(item);
            if (!job.controller.signal.aborted && !closed) log("jarvis: satellite=forward-wait cause=unexpected");
        });
    }

    function retireLease() {
        const held = lease;
        lease = null;
        if (held === null) return;
        try {
            const parent = fs.lstatSync(held.folder, { throwIfNoEntry: false });
            if (parent === undefined) return;
            if (held.parent !== null && (parent.dev !== held.parent.dev || parent.ino !== held.parent.ino))
                throw new Error("ownership");
            if (held.file !== null) {
                const found = fs.lstatSync(held.file.path, { throwIfNoEntry: false });
                if (found !== undefined) {
                    if (found.dev !== held.file.dev || found.ino !== held.file.ino) throw new Error("ownership");
                    fs.unlinkSync(held.file.path);
                }
            }
            fs.rmdirSync(held.folder);
        } catch (error) {
            closed = true;
            stopRead();
            fatal(new Error("jarvis: satellite=lease-retire cause=" + (error.code || "ownership")));
        }
    }

    // The binding object is the router's revocation token: a new one, even
    // for the same generation (a main setting change or Stop), ends its grant.
    function currentSession() {
        if (closed || voiceSession === null) return null;
        const folder = home();
        const main = folder === null || mainHost() === "" ? null : settingOf(mainHost(), folder);
        if (binding !== null && (binding.home !== folder || binding.main !== main)) stopForwarding();
        if (closed || folder === null || main === null) return null;
        if (binding === null) binding = Object.freeze({ id: voiceSession.id, name: voiceSession.name, home: folder, main });
        return binding;
    }

    function stopForwarding() {
        retireLease();
        binding = null;
        newRequest();
    }

    function sync(state) {
        if (closed) return;
        if (state.conversation.kind === "ended" || state.conversation.purpose === "preview"
                || voiceSession !== null && voiceSession.gen !== state.gen) {
            stopForwarding();
            voiceSession = null;
        }
        if (closed || state.conversation.kind === "ended" || state.conversation.purpose === "preview") return;
        if (voiceSession === null) {
            const uuid = crypto.randomUUID();
            voiceSession = { gen: state.gen, id: SESSION_PREFIX + uuid, name: "Jarvis Voice " + uuid, stops: state.stops };
        } else if (voiceSession.stops !== state.stops) {
            voiceSession.stops = state.stops;
            stopForwarding();
        }
        currentSession();
    }

    // liveLease's own refusals carry their cause as the code forward logs.
    const leaseRefusal = cause => Object.assign(new Error(cause), { code: cause });

    function liveLease(selected, confirmation) {
        if (lease !== null && lease.confirmation === confirmation.ref) return lease.file.path;
        retireLease();
        // Linux proc_pid_stat(5): field 2 can contain spaces and ')'; after
        // its last ')' field 22 is index 19. boot_id is constant per boot
        // (docs.kernel.org/admin-guide/sysctl/kernel.html#random).
        if (owner === null) {
            const stat = fs.readFileSync("/proc/self/stat", "utf8");
            const start = stat.slice(stat.lastIndexOf(")") + 2).trim().split(/\s+/)[19];
            const boot = fs.readFileSync("/proc/sys/kernel/random/boot_id", "utf8").trim();
            if (!/^[0-9]+$/.test(start) || !/^[0-9a-f-]{36}$/.test(boot)) throw leaseRefusal("owner-unread");
            owner = { pid: process.pid, start, boot };
        }
        const folder = path.join(runtime, "forward-sessions");
        fs.mkdirSync(folder, { recursive: true, mode: 0o700 });
        const directory = fs.lstatSync(folder);
        if (!directory.isDirectory() || directory.uid !== process.getuid() || (directory.mode & 0o077) !== 0)
            throw leaseRefusal("lease-directory");
        // The filename binds the session; a fresh parent binds the grant so
        // reconfirmation cannot revive stopped queued records (D134).
        const grantFolder = path.join(folder, crypto.randomUUID());
        const file = path.join(grantFolder, selected.id.slice(SESSION_PREFIX.length) + ".json");
        fs.mkdirSync(grantFolder, { mode: 0o700 });
        lease = { folder: grantFolder, parent: null, file: null, confirmation: confirmation.ref };
        let fd = null;
        try {
            lease.parent = fs.lstatSync(grantFolder);
            fd = fs.openSync(file, "wx", 0o600);
            const found = fs.fstatSync(fd);
            lease.file = { path: file, dev: found.dev, ino: found.ino };
            // REVISIT(D134): Kendex's forward/drain checks this lease once
            // before each send attempt; unlink is Stop/end, owner is crash identity.
            fs.writeFileSync(fd, JSON.stringify({ v: 1, id: selected.id, main: selected.main, owner }));
        } catch (error) { retireLease(); throw error; }
        finally { if (fd !== null) fs.closeSync(fd); }
        return file;
    }

    // The ready home's session command, {folder, command}, or {kind:
    // "blocked", block} (SessionCommand.place).
    function locate() {
        const folder = home();
        if (folder === null) return { kind: "blocked", block: homeBlock() ?? "no-home" };
        try { return place(folder, environment.HOME); }
        catch (error) {
            log("jarvis: satellite=place cause=" + (error.code || "unexpected"));
            return { kind: "blocked", block: "home-unreadable" };
        }
    }

    function session(location, args, deadline, signal) {
        return run("setpriv", ["--pdeathsig", "KILL", "--", location.command, ...args, "--home", location.folder],
            { env: args[0] === "forward-wait" ? SessionCommand.callEnvironment(environment)
                : SessionCommand.callEnvironment(environment, SSH_ENVIRONMENT), cwd: location.folder,
                limit: args[0] === "status" ? STATUS_BYTES : OUTPUT_BYTES, deadline, group: true, signal });
    }

    // The package's documented key-unknown refusal proves the local
    // forward-wait read before a request goes to main. This probe starts
    // no network work and times out even if its key happens to exist.
    async function waitCapability(location, route, signal) {
        if (waitRoute === route) return "";
        const result = await session(location, ["forward-wait", "--key", PROBE_KEY, "--timeout", "1"], LOCAL_MS, signal);
        if (closed || signal.aborted || route !== selectedRoute()) return "package-unread";
        if (result.kind === "exited" && result.code === 2) {
            if (ARGUMENTS.test(result.stderr)) return "package-old";
            if (refusal("forward-wait", result.stderr) === "key-unknown") {
                waitRoute = route;
                showWait();
                return "";
            }
        }
        return "package-unread";
    }

    async function read(signal, readAt) {
        const value = mainHost();
        const location = locate();
        if (location.kind !== "blocked" && rejected !== null && rejected.folder === location.folder
            && rejected.setting === settingOf(value, location.folder)) return refused(rejected.cause, value);
        if (location.kind === "blocked") return { kind: "unavailable", host: hostOf(value), cause: location.block };
        const result = await session(location, ["status", "--main"], LOCAL_MS, signal);
        if (result.kind === "stopped" && result.reason === "cancelled") return null;
        if (result.kind !== "exited" || result.code !== 0) {
            // A package older than the satellite contract refuses the verb
            // on every read, which the reading names; any other failure of
            // a session program that is there is logged.
            if (result.kind === "exited" && ARGUMENTS.test(result.stderr)) return { kind: "unavailable", host: hostOf(value), cause: "package-old" };
            log("jarvis: satellite=status cause=" + (result.kind === "exited" ? "exit-" + result.code : result.reason));
            return { kind: "unavailable", host: hostOf(value), cause: "package-unread" };
        }
        let snapshot = null;
        try { snapshot = JSON.parse(result.stdout.trim()); }
        catch { log("jarvis: satellite=status cause=unparsed"); }
        const reach = reading(snapshot, value, acceptReach);
        const route = routeOf(location.folder, settingOf(value, location.folder));
        if (answer !== null && !closed && !signal.aborted && reach.kind === "satellite"
                && reach.cause !== "setting-invalid" && route === selectedRoute()) {
            const cause = await waitCapability(location, route, signal);
            if (closed || signal.aborted || route !== selectedRoute()) return null;
            if (cause !== "" || waitRoute !== route)
                return { kind: "unavailable", host: reach.host, cause: cause || "package-old" };
            recoverReceipts(route, snapshot, readAt);
            collectAnswers(location, route, snapshot);
        }
        return reach;
    }

    function show(reach) {
        if (JSON.stringify(reach) === JSON.stringify(last)) return;
        last = reach;
        publish(reach);
    }

    function stopRead() {
        if (timer !== null) clock.clear(timer);
        timer = null;
        if (controller !== null) controller.abort();
        controller = null;
    }

    function nextReadDelay(readAt) {
        const at = now(), route = selectedRoute();
        let delay = READ_EVERY_MS;
        for (const item of pending.values()) {
            if (item.route === route && item.key === null && item.recoverAfter > readAt && Number.isFinite(item.recoverAfter))
                delay = Math.min(delay, Math.max(1, Math.ceil(item.recoverAfter - at)));
        }
        return delay;
    }

    // Hand a named host once at startup, then read again now, ending a read
    // under way, and every READ_EVERY_MS while the setting names a main.
    // Each changed hello, choice and forward reads again.
    function refresh() {
        if (closed || choosing) return;
        cancelOtherWaits(selectedRoute());
        currentSession();
        showWait();
        if (!started) {
            started = true;
            // main-host --set judges before writing (KEN-4874, session.py
            // main_host). Replaying a named host recovers its refusal after
            // restart. Never replay an empty field: the package may hold a
            // main set by hand. A missing setter is attempted only once.
            if (mainHost() !== "") { choose("startup"); return; }
        }
        stopRead();
        const own = controller = new AbortController();
        const readAt = now();
        const work = read(own.signal, readAt).catch(error => {
            if (closed || own !== controller) return null;
            log("jarvis: satellite=status cause=" + (error.code || "unexpected"));
            return { kind: "unavailable", host: hostOf(mainHost()), cause: "package-unread" };
        }).then(reach => {
            if (closed || own !== controller) return;
            controller = null;
            if (reach !== null) show(reach);
            if (mainHost() !== "") timer = clock.set(() => { timer = null; refresh(); }, nextReadDelay(readAt));
        }).finally(() => reads.delete(work));
        reads.add(work);
    }

    // Hand Main Jarvis host, as the setting reads now, to the package of the
    // ready home, one choice at a time in the order chosen, then read once.
    // FIELD is "startup" or the setting the user chose, "mainHost" or
    // "home". Keep that origin through the queue: a changed hello can clear
    // the field before the startup operation runs. Only a
    // choice of Main Jarvis host clears the package's main: a Home choice
    // while the field is empty hands nothing, since that home's package
    // may name a main set by hand in its private env file (the package's
    // README), which VGS never reads.
    function choose(field) {
        started = true;
        setting = setting.then(async () => {
            if (closed) return;
            choosing = true;
            try {
                stopRead();
                cancelOtherWaits(selectedRoute());
                showWait();
                if (field !== "mainHost" && mainHost() === "") return;
                rejected = null;
                const location = locate();
                if (location.kind === "blocked") {
                    // A home without the package holds no setting to clear,
                    // so only a named main is a hand-off lost.
                    if (mainHost() !== "") log("jarvis: satellite=main-host cause=" + location.block);
                    return;
                }
                const chosen = settingOf(mainHost(), location.folder);
                const result = await session(location, ["main-host", "--set=" + chosen], LOCAL_MS, shutdown.signal);
                if (closed) return;
                if (result.kind === "exited" && result.code === 0) return;
                // A setter that is absent stores nothing and identifies an
                // older package even if its status names a different main.
                if (result.kind === "exited" && ARGUMENTS.test(result.stderr)) {
                    log("jarvis: satellite=main-host cause=setter-absent");
                    rejected = { folder: location.folder, setting: chosen, cause: "setter-absent" };
                    return;
                }
                const named = result.kind === "exited" && result.code === 2 ? refusal("main-host", result.stderr) : undefined;
                const cause = named !== undefined ? named : result.kind !== "exited" ? result.reason : "exit-" + result.code;
                log("jarvis: satellite=main-host cause=" + cause);
                rejected = { folder: location.folder, setting: chosen, cause };
            } finally {
                choosing = false;
                refresh();
            }
        }).catch(error => log("jarvis: satellite=main-host cause=" + (error.code || "unexpected")));
        return setting;
    }

    const failed = cause => ({ outcome: "failed", content: "fleet-forward:" + cause });

    // The cause the package names for a queued forward, or "".
    function queuedCause(stdout) {
        let cause = "";
        try { cause = JSON.parse(stdout.trim()).cause; } catch { return ""; }
        return typeof cause === "string" && /^[a-z0-9-]{1,60}$/.test(cause) ? cause : "";
    }

    function retainAccepted(issuing, result) {
        if (result.kind !== "exited" || (result.code !== 0 && result.code !== 75)) return;
        let receipt;
        try { receipt = JSON.parse(result.stdout); } catch { receipt = null; }
        if (receipt?.v === 1 && receipt.request === issuing.ref && typeof receipt.key === "string"
                && KEY.test(receipt.key) && receipt.state === (result.code === 0 ? "delivered" : "queued")) {
            issuing.key = receipt.key;
            saveReceipts();
            showWait();
        } else log("jarvis: satellite=answer cause=receipt-unread");
    }

    // The router supplies the request's own row, the accepted consent and
    // the exact trusted live-session binding, never model metadata.
    async function forward(call, confirmed, authorize) {
        if (closed) return failed("closed");
        if (Redact.secret(call.args.text)) return failed("secret");
        if (claims(call.args.text)) return failed("caller-claim");
        const location = locate();
        if (location.kind === "blocked") return failed(location.block);
        // The router owns the binding's currency; nothing awaits between
        // this answer and the spawn, and a refused binding publishes no lease.
        const authority = authorize();
        if (authority.kind !== "allow") return failed(authority.reason);
        const issuing = answer === null || voiceSession === null || confirmed.session == null ? null : {
            request, binding: confirmed.session, gen: voiceSession.gen, ref: confirmed.request.ref,
            route: routeOf(confirmed.session.home, confirmed.session.main), key: null, recoverAfter: Infinity
        };
        if (issuing !== null) {
            if (issuing.route !== waitRoute) return failed(last?.cause === "package-old" ? "package-old" : "package-unread");
            const retained = [...pending.values()].filter(item => item.route === issuing.route).length;
            if (forwards.size >= RECEIPTS || pending.size >= STORED_RECEIPTS || retained >= RECEIPTS)
                return failed("answer-receipts-full");
            if (pending.has(receiptId(issuing))) return failed("request-conflict");
        }
        const record = { v: 1, request: { ...confirmed.request, text: call.args.text }, confirmation: confirmed.confirmation };
        if (confirmed.confirmation.scope === "session") {
            try {
                record.session = { id: confirmed.session.id, name: confirmed.session.name, main: confirmed.session.main,
                    lease: liveLease(confirmed.session, confirmed.confirmation) };
            }
            catch (error) {
                log("jarvis: satellite=lease-create cause=" + (error.code || "unavailable"));
                return failed("lease-unavailable");
            }
        }
        // The request as the user made it, spoken or typed: no VGS path knows
        // who spoke, so the record names no caller.
        const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "vgs-jarvis-forward-"));
        let result;
        try {
            const recordFile = path.join(scratch, "record.json");
            fs.writeFileSync(recordFile, JSON.stringify(record), { mode: 0o600, flag: "wx" });
            if (issuing !== null) {
                pending.set(receiptId(issuing), issuing);
                saveReceipts();
            }
            result = await session(location, ["forward", "--record", recordFile], FORWARD_MS, shutdown.signal);
            if (!closed && issuing !== null) retainAccepted(issuing, result);
        } finally {
            if (issuing !== null) issuing.recoverAfter = now();
            fs.rmSync(scratch, { recursive: true, force: true });
        }
        if (result.kind === "error") return failed("spawn");
        if (result.kind !== "exited")
            return { outcome: "unknown", content: "Unknown: the forward ended before the Jarvis package answered, so the request may be in this computer's outbox or not." };
        // A remember's own line says it went to main, never that it is saved.
        const remember = call.args.purpose === "remember";
        if (result.code === 0)
            return { outcome: "completed", content: "Completed: the request reached Jarvis main.",
                ...(remember ? { line: "remember-delivered" } : {}) };
        if (result.code === 75) {
            // A queued entry stays queued whatever its cause, and the
            // package's watch loop sends every queued entry again on each
            // pass (forward.py record, send, drain), so the answer states
            // only that. The cause may be this computer's own, such as an
            // ssh that could not start (forward.py host), so it blames no one.
            const cause = queuedCause(result.stdout);
            return { outcome: "completed", content: "Completed: the request is queued in this computer's outbox and not delivered yet"
                + (cause === "" ? "" : "; the Jarvis package's last attempt ended with " + cause)
                + ". The Jarvis package keeps sending it while its Jarvis session runs.",
                ...(remember ? { line: "remember-queued" } : {}) };
        }
        if (result.code === 2 && ARGUMENTS.test(result.stderr.split("\n")[0])) return failed("package-old");
        const named = result.code === 2 ? refusal("forward", result.stderr) : undefined;
        if (named !== undefined) return failed(named);
        return { outcome: "unknown", content: "Unknown: the Jarvis package ended with exit " + result.code + ", so the request may be in this computer's outbox or not." };
    }

    // A satellite whose package reads the main this setting names.
    const forwarding = () => !closed && mainHost() !== "" && last !== null && last.kind === "satellite"
        && last.cause !== "setting-invalid" && (answer === null || waitRoute !== null && waitRoute === selectedRoute());

    return {
        executor: { commands: [], timeoutMs: FORWARD_MS + 1000, cancellable: false,
            // Read at offer, route and start.
            available: forwarding,
            start(call, done, authorize, origin, confirmed) {
                const work = forward(call, confirmed, authorize);
                forwards.add(work);
                void work.then(result => { done(result); refresh(); },
                    error => done(failed(error.code || "unexpected"))).finally(() => forwards.delete(work));
            } },
        stopExecutor: { commands: [], timeoutMs: LOCAL_MS, cancellable: false,
            available: () => !closed && voiceSession !== null && mainHost() !== "",
            start(_call, done) {
                stopForwarding();
                done({ outcome: "completed", content: "Completed: forwarding from this conversation stopped." });
            } },
        refresh, choose, sync, newRequest, session: currentSession,
        close() {
            if (closeWork !== null) return closeWork;
            closed = true;
            shutdown.abort();
            const work = [...waiters.values()].map(job => job.work);
            cancelOtherWaits(null);
            stopForwarding();
            voiceSession = null;
            stopRead();
            closeWork = Promise.allSettled([setting, ...reads, ...work, ...forwards]).then(() => pending.clear());
            return closeWork;
        }
    };
}

module.exports = { create, reading, settingOf, READ_EVERY_MS };
