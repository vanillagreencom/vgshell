// The one owner of the Jarvis package's satellite contract: the
// fleet.forward executor and the reading of this computer's role, the
// main's reachability and the package's forward consent mode. The
// package's main-host setting alone holds the role (KEN-4874); VGS keeps no
// copy of it. Every call is the home's session command by argv
// (SessionCommand.place); the package owns the SSH connection, the outbox,
// retries and the answer.
"use strict";
const fs = require("node:fs");
const crypto = require("node:crypto");
const os = require("node:os");
const path = require("node:path");
const { performance } = require("node:perf_hooks");
const Child = require("./Child.js");
const Home = require("./Home.js");
const Redact = require("./Redact.js");
const Policy = require("./Policy.js");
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
// The first stderr line of a refused forward or wait (forward.py main).
const REFUSED = /^jarvis-session: (forward|forward-wait)=refused cause=([a-z0-9-]{1,60})/;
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

// KEN-6722 (kendex#8405), forward.py spoken_question and checked_answer.
// Keep the mailbox's seconds-resolution UTC deadline and the exact UTF-8
// text. An invisible control, markup or a replacement character can make
// the spoken or displayed question differ from the bytes being approved.
const ENVELOPE = /^[A-Za-z0-9._-]{1,128}$/;
function instant(value) {
    if (typeof value !== "string" || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(value)) return NaN;
    const at = Date.parse(value);
    return Number.isFinite(at) && new Date(at).toISOString() === value.replace("Z", ".000Z") ? at : NaN;
}

function question(row, main = false) {
    const { id, text, expires_at } = row;
    if (typeof id !== "string" || !ENVELOPE.test(id) || row.screen_only !== undefined
            || typeof text !== "string" || !text || text.trim() !== text || [...text].length > 600
            || /[\p{C}\p{Zl}\p{Zp}\uFFFD<>`]/u.test(text) || Redact.secret(text)
            || !Number.isFinite(instant(expires_at))) return null;
    const digest = crypto.createHash("sha256").update(text).digest("hex");
    if (!main && row.digest !== digest) return null;
    return Object.freeze({ id, text, digest, expires_at });
}

function sameQuestion(a, b) {
    return a != null && b != null && a.id === b.id && a.text === b.text
        && a.digest === b.digest && a.expires_at === b.expires_at;
}

function session(run, environment, location, args, deadline, signal) {
    return run("setpriv", ["--pdeathsig", "KILL", "--", location.command, ...args, "--home", location.folder],
        { env: args[0] === "forward-wait" ? SessionCommand.callEnvironment(environment)
            : SessionCommand.callEnvironment(environment, SSH_ENVIRONMENT), cwd: location.folder,
            limit: args[0] === "status" ? STATUS_BYTES : OUTPUT_BYTES, deadline, group: true, signal });
}

// A question borrows the live request's authority. Its own lifetime ends
// on a changed reading, even if the same ID returns. A busy or declined
// offer spends that ID too. Bound retained IDs independently of the outbox.
function approval({ issue, key, confirmationRef = issue.ref, current, refresh, location, run, environment, signal, now, log }) {
    const seen = new Set();
    let active = null;
    let withdraw = null;
    function update(...candidates) {
        if (current() && candidates.some(next => sameQuestion(active, next))) return;
        active = null;
        const release = withdraw;
        withdraw = null;
        release?.();
        if (!current()) return;
        for (const next of candidates) {
            if (next === null || seen.has(next.id) || seen.size >= 128) continue;
            seen.add(next.id);
            if (instant(next.expires_at) - now() >= 60000) {
                offer(next);
                return;
            }
        }
    }
    function offer(next) {
        active = next;
        let spent = false;
        const valid = () => active === next && current() && now() < instant(next.expires_at);
        async function submit(answer, method, live) {
            if (spent) return false;
            spent = true;
            if (active === next) withdraw = null;
            try {
                if (!valid() || !live() || !["yes", "no"].includes(answer)
                        || !["voice", "physical"].includes(method)) return false;
                if (await refresh() === false) return false;
                if (!valid() || !live()) return false;
                const record = { v: 1, key, question: next.id, digest: next.digest, answer,
                    confirmation: { ref: confirmationRef, at: new Date(now()).toISOString(), method } };
                const folder = fs.mkdtempSync(path.join(os.tmpdir(), "vgs-jarvis-answer-"));
                try {
                    const file = path.join(folder, "record.json");
                    fs.writeFileSync(file, JSON.stringify(record), { mode: 0o600, flag: "wx" });
                    if (!valid() || !live()) return false;
                    active = null;
                    const result = await session(run, environment, location, ["forward-answer", "--record", file], FORWARD_MS, signal);
                    if (result.kind !== "exited" || result.code !== 0) return false;
                    const reply = JSON.parse(result.stdout);
                    return reply?.v === 1 && reply.state === "accepted" && reply.key === key
                        && reply.question === next.id && reply.answer === answer
                        && typeof reply.envelope === "string" && ENVELOPE.test(reply.envelope);
                } finally { fs.rmSync(folder, { recursive: true, force: true }); }
            } catch {
                log("jarvis: spoken-answer=unread");
                return false;
            } finally { if (active === next) active = null; }
        }
        const release = issue.offer(next, submit, valid, issue.ref);
        if (release === false) active = null;
        else if (active === next) withdraw = release;
        else release();
    }
    return update;
}

// A main request can use the local session command only while a fresh
// status confirms that this home is still main and opted in.
async function mainApproval(location, run, environment, signal) {
    const result = await session(run, environment, location, ["status", "--main"], LOCAL_MS, signal);
    if (result.kind !== "exited" || result.code !== 0) return false;
    const status = JSON.parse(result.stdout);
    return status?.v === 1 && status.role === "main" && status.spoken_approval === "on";
}

/**
 * The host part of the package's JARVIS_MAIN_HOST value, as its role names
 * it: DEST of DEST:/abs/home (watch.py role), or the whole of an invalid
 * value with no colon.
 */
function hostOf(value) {
    const colon = value.indexOf(":");
    return colon === -1 ? value : value.slice(0, colon);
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
 * The satellite reading's cause for MODE, the package's resolved
 * forward_confirm (forward.py status: "on", "off" or "invalid"), which an
 * older package omits
 * (.agents/skills/jarvis/references/agent-reach.md § Status): "" for a
 * mode that admits the route, else why none does.
 */
function confirmCause(mode) {
    if (mode === "on" || mode === "off") return "";
    return mode === undefined ? "package-old" : "forward-confirm-invalid";
}

/**
 * The scope a standing forward grant names on the route through FOLDER to
 * MAIN in MODE, {home, main}, or null where the package accepts no standing
 * record. Only on mode takes one (forward.py checked_record), and only a
 * package whose `status --main` reports `standing` true for both its
 * forward and its watch-loop drain (kendex#7509): an older drain keeps
 * retrying a queued standing forward after its grant is removed. The home
 * is canonical as `jarvis-session forward` resolves `--home` (forward.py
 * main), so the key matches the package's.
 */
function standingScope(answer, mode, folder, main) {
    const support = answer.standing;
    if (mode !== "on" || support === null || typeof support !== "object"
            || support.forward !== true || support.drain !== true) return null;
    return Object.freeze({ home: fs.realpathSync(folder), main });
}

/**
 * The reading `status --main` ANSWER gives for VALUE, the package's own
 * JARVIS_MAIN_HOST (`main-host --get`): {kind:"main"} for an empty value
 * the status confirms; {kind:"satellite", host, reachable, cause,
 * checkedAt} while the status names VALUE's main, with reachable null and
 * cause "setting-invalid" for a value the package's role rule parses as no
 * host; else {kind:"unavailable", host, cause:"package-unread"}, as for a
 * status that changed between the two reads. acceptReach, the wire's
 * judge, holds the package's text to what the wire carries.
 */
function reading(answer, value, acceptReach) {
    const host = hostOf(value);
    const unread = { kind: "unavailable", host: acceptReach({ kind: "unavailable", host, cause: "package-unread" }) ? host : "", cause: "package-unread" };
    if (answer === null || typeof answer !== "object" || answer.v !== 1) return unread;
    let reach = null;
    if (value === "") {
        if (answer.role === "main") reach = { kind: "main" };
    } else if (answer.role === "satellite" && answer.cause === "setting-invalid") {
        reach = { kind: "satellite", host, reachable: null, cause: "setting-invalid", checkedAt: null };
    } else if (answer.role === "satellite" && answer.main === host && [true, false, null].includes(answer.reachable)) {
        // checked_at is the watch loop's last collection, null before the
        // first (.agents/skills/jarvis/references/agent-reach.md § Status); the wire judges its form.
        reach = { kind: "satellite", host, reachable: answer.reachable,
            cause: answer.reachable === false ? "main-unreachable" : "", checkedAt: answer.checked_at ?? null };
    }
    return reach !== null && acceptReach(reach) ? reach : unread;
}

function validAnswerMark(row) {
    return row.screen_only === undefined || row.screen_only === true;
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
        if (!add(row) || typeof row.answer !== "string" || !REF.test(row.answer)
                || typeof row.text !== "string" || !validAnswerMark(row)) return null;
    return byRef;
}

/**
 * The role value `status --main` ANSWER names for a package before
 * main-host: "" for Jarvis main, the main's host for a satellite, or null
 * where it names neither.
 */
function statusValue(answer) {
    if (answer === null || typeof answer !== "object") return null;
    if (answer.role === "main") return "";
    return answer.role === "satellite" && typeof answer.main === "string" && answer.main !== "" ? answer.main : null;
}

/**
 * home() gives the Home folder setting or null. SessionCommand.place
 * places it for role reads even before Setup is complete. ready() admits
 * forwarding and answer waits only after Home.judge accepts the home.
 * publish(reach, setting) receives each reading with the exact Home folder
 * setting it answers, or an empty string for no selection. acceptReach is
 * the wire judge.
 * receipts holds identifiers only. waiting receives changes to the visible
 * wait. answer receives agent-labelled content and a predicate for speech.
 * Its last argument retires the receipt on success or leaves its answer
 * available for notification on the next reach read. fatal ends the daemon
 * if it cannot safely retire a lease or save a receipt. saved(scope)
 * answers whether a saved Always allow key covers forwards on a route's
 * standing scope (Policy.standingForward), which Stop forwarding names.
 */
function create({ home, ready = () => true, environment, runtime, publish, acceptReach, log,
    waiting = () => {}, answer = null, receipts = null, saved = () => false,
    fatal = error => { throw error; }, clock = CLOCK, now = () => performance.now(), utc = Date.now,
    run = Child.run, place = SessionCommand.place }) {
    let last = null;
    let readHome = null;
    let publishedHome = null;
    // The role the package last confirmed: its JARVIS_MAIN_HOST from
    // `main-host --get`, with the home it was read in, once `status --main`
    // agreed with it; {folder, value}, or null while no home has. A later
    // read that does not answer keeps it (jarvis.md), so Jarvis main keeps
    // its memory writes and fleet.request, and a satellite its local Stop
    // forwarding, while sending waits for a reading that names the main.
    let role = null;
    let controller = null;
    let timer = null;
    const reads = new Set();
    // The newest refresh's work. A read it replaced resolves to its route.
    let latestRead = null;
    // The forward route the last completed read admitted: the role's exact
    // destination {home, main} with the package's consent mode and the
    // scope a standing grant names (standingScope), or null. The router
    // compares them at start and at a held card's approval.
    let admitted = null;
    // The consent mode the last completed read gave, kept across reads that
    // do not answer: a D134 grant lives only while it is "on".
    let grantMode = null;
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
    let waitFailure = "package-unread";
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
        item.approval?.(null);
        saveReceipts();
        showWait();
    }

    function current(item) {
        return !closed && item.binding === binding && binding !== null
            && item.route === selectedRoute();
    }

    function showWait() {
        const gen = [...pending.values()].find(item => item.key !== null && item.answerId === undefined
            && item.route === waitRoute && current(item))?.gen ?? null;
        if (gen === waitingGen) return;
        if (waitingGen !== null) waiting(waitingGen, false);
        waitingGen = gen;
        if (gen !== null) waiting(gen, true);
    }

    function selectedRoute() {
        return ready() && satellite() ? routeOf(role.folder, role.value) : null;
    }

    function asking(item) {
        return item.issue?.offer !== undefined && item.issue.current() && current(item)
            && pending.get(receiptId(item)) === item && item.answerId === undefined && !item.retryNotice;
    }

    function cancelOtherWaits(route) {
        for (const [item, job] of waiters)
            if (item.route !== route) job.controller.abort();
    }

    async function waitForAnswer(location, id, item, job) {
        const { signal } = job.controller;
        const startedAt = performance.now();
        const args = ["forward-wait", "--key", item.key, "--timeout", String(WAIT_SECS)];
        if (job.questions) args.push("--question", item.seen ?? "none");
        const result = await callSession(location, args, WAIT_MS, signal);
        if (closed || signal.aborted || item.route !== selectedRoute()) return;
        if (result.kind !== "exited") {
            item.approval?.(null);
            log("jarvis: satellite=forward-wait cause=" + result.reason);
            return;
        }
        if (result.code === 2 && refusal("forward-wait", result.stderr) === "key-unknown") {
            retireReceipt(id, item);
            return;
        }
        if (result.code === 2 && ARGUMENTS.test(result.stderr)) {
            if (job.questions) {
                item.questions = false;
                item.unavailable = true;
                item.approval?.(null);
                return "renew";
            }
            waitRoute = null;
            waitFailure = "package-old";
            showWait();
            return;
        }
        let state;
        try { state = JSON.parse(result.stdout); } catch { state = null; }
        if (state?.v === 1 && state.key === item.key && validAnswerMark(state)) {
            if (job.questions && result.code === 0 && state.state === "question" && state.answer === null
                    && state.cause === null && state.screen_only === undefined) {
                const id = state.question?.id;
                if (typeof id !== "string" || !ENVELOPE.test(id) || id === "none" || id === item.seen) {
                    item.unavailable = true;
                    item.questions = false;
                } else {
                    item.seen = id;
                    item.waited = question(state.question);
                }
                item.approval?.(null);
                refresh();
                return "renew";
            }
            if (result.code === 1 && state.state === "failed" && state.answer === null
                    && ["answer-unseen", "stop", "answered-already", "destination-changed", "destination-unrecorded"].includes(state.cause)) {
                retireReceipt(id, item);
                return;
            }
            if (result.code === 0 && state.state === "answered" && typeof state.answer === "string"
                    && /^[!-~]{1,128}$/.test(state.answer) && state.cause === null) {
                item.answerId = state.answer;
                item.waited = null;
                item.approval?.(null);
                if (state.screen_only === true) item.screenOnly = true;
                refresh();
                return;
            }
            if (result.code === 75 && ["queued", "delivered", "read"].includes(state.state)
                    && state.answer === null && performance.now() - startedAt >= WAIT_SECS * 1000) return "renew";
        }
        item.approval?.(null);
        log("jarvis: satellite=forward-wait cause=unread");
    }

    function checkQuestion(location, item, snapshot) {
        const age = utc() - instant(snapshot.checked_at);
        const enabled = asking(item) && !item.unavailable && snapshot.spoken_approval === "on"
            && snapshot.reachable === true && snapshot.cause === null
            && age >= 0 && age <= READ_EVERY_MS + FORWARD_MS;
        if (enabled !== item.questions) {
            item.questions = enabled;
            const job = waiters.get(item);
            if (job !== undefined) {
                job.restart = true;
                job.controller.abort();
            }
        }
        const keys = enabled ? statusKeys(snapshot) : null;
        const row = keys?.get(item.ref)?.length === 1
            ? snapshot.requests.find(row => row.key === item.key && row.request === item.ref) : null;
        const next = row?.question && row.screen_only === undefined && row.state !== "queued" ? question(row.question) : null;
        if (!sameQuestion(next, item.waited)) {
            item.waited = null;
            item.approval?.(null);
            return;
        }
        item.checked = instant(snapshot.checked_at);
        item.approval ??= approval({ issue: item.issue, key: item.key,
            current: () => asking(item) && utc() >= item.checked && utc() - item.checked <= READ_EVERY_MS + FORWARD_MS,
            refresh, location, run, environment, signal: shutdown.signal, now: utc, log });
        item.approval(next);
    }

    function collectAnswers(location, route, snapshot) {
        for (const [id, item] of pending) {
            if (item.route !== route || item.key === null || item.delivering) continue;
            // A protected reading survives a retry even when a later
            // snapshot omits the mark or the wait has not yet returned.
            if (Array.isArray(snapshot.answers) && snapshot.answers.some(row =>
                row?.key === item.key && row.request === item.ref && row.screen_only === true)) item.screenOnly = true;
            if (item.answerId !== undefined) {
                const matches = Array.isArray(snapshot.answers)
                    ? snapshot.answers.filter(row => row?.key === item.key && row.answer === item.answerId)
                    : [];
                if (matches.length !== 1 || matches[0].request !== item.ref
                        || !validAnswerMark(matches[0])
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
                    const live = () => !item.retryNotice && current(item) && item.delivering === settle;
                    const value = Policy.requestAnswer(matches[0].text, item.issue, live, item.screenOnly);
                    answer(value, item.gen, item.key, live, settle);
                } catch {
                    settle(false);
                    log("jarvis: satellite=answer cause=delivery");
                }
            } else {
                if (item.issue?.offer !== undefined) checkQuestion(location, item, snapshot);
                startWait(location, id, item);
            }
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
        if (closed || waiters.has(item)) return;
        const job = { controller: new AbortController(), work: null, questions: item.questions };
        waiters.set(item, job);
        job.work = waitForAnswer(location, id, item, job).then(outcome => {
            waiters.delete(item);
            if ((job.restart || outcome === "renew") && item.route === selectedRoute()) startWait(location, id, item);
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
        const destination = ready() && satellite() ? role : null;
        const folder = destination?.folder ?? null;
        const main = destination?.value ?? null;
        if (binding !== null && (binding.home !== folder || binding.main !== main)) stopForwarding();
        if (closed || folder === null || main === null) return null;
        if (binding === null) binding = Object.freeze({ id: voiceSession.id, name: voiceSession.name, home: folder, main });
        return binding;
    }

    function stopForwarding() {
        retireLease();
        binding = null;
        for (const item of pending.values()) item.approval?.(null);
        showWait();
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

    // The home's session command, {folder, command}, or {kind: "blocked",
    // block} (SessionCommand.place).
    const currentHome = () => home() ?? "";

    function locate(folder = currentHome()) {
        if (folder === "") return { kind: "blocked", block: "no-home" };
        try { return place(folder, environment.HOME); }
        catch (error) {
            log("jarvis: satellite=place cause=" + (error.code || "unexpected"));
            return { kind: "blocked", block: "home-unreadable" };
        }
    }

    const callSession = (location, args, deadline, signal) => session(run, environment, location, args, deadline, signal);

    // The package's documented key-unknown refusal proves the local
    // forward-wait read before a request goes to main. This probe starts
    // no network work and times out even if its key happens to exist.
    async function waitCapability(location, route, signal) {
        if (waitRoute === route) return "";
        const result = await callSession(location, ["forward-wait", "--key", PROBE_KEY, "--timeout", "1"], LOCAL_MS, signal);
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

    // One local read ARGS of the home's package: {answer}, its parsed
    // JSON, {cancelled} for an ended read, or {reach}, the reading
    // that names why there is none. A package older than the satellite
    // contract refuses the verb on every read, which the reading names;
    // any other failure of a session program that is there is logged
    // under KEY.
    async function local(location, args, key, signal) {
        const result = await callSession(location, args, LOCAL_MS, signal);
        if (signal.aborted || result.kind === "stopped" && result.reason === "cancelled") return { cancelled: true };
        if (result.kind !== "exited" || result.code !== 0) {
            if (result.kind === "exited" && ARGUMENTS.test(result.stderr)) return { reach: { kind: "unavailable", host: "", cause: "package-old" } };
            log("jarvis: satellite=" + key + " cause=" + (result.kind === "exited" ? "exit-" + result.code : result.reason));
            return { reach: { kind: "unavailable", host: "", cause: "package-unread" } };
        }
        try { return { answer: JSON.parse(result.stdout.trim()) }; }
        catch {
            log("jarvis: satellite=" + key + " cause=unparsed");
            return { reach: { kind: "unavailable", host: "", cause: "package-unread" } };
        }
    }

    // The role the package's setting gives (main-host --get, session.py
    // main_host), then the main's reachability (status --main), which
    // starts no SSH call: the reading, or null for a cancelled read.
    async function read(setting, signal, readAt) {
        const location = locate(setting);
        if (location.kind === "blocked") {
            role = null;
            syncRoute();
            return { kind: "unavailable", host: "", cause: location.block };
        }
        const stored = await local(location, ["main-host", "--get"], "main-host", signal);
        if (closed || signal.aborted || stored.cancelled || setting !== currentHome()) return null;
        // A package before main-host (its renders of 2026-11-02..03) still
        // holds a satellite's role in JARVIS_MAIN_HOST (watch.py role), which
        // its status --main names. Only a package that refuses that verb too
        // predates the role, and reads package-old.
        const old = stored.reach !== undefined && stored.reach.cause === "package-old";
        if (stored.reach !== undefined && !old) return stored.reach;
        let value = old ? null : stored.answer?.JARVIS_MAIN_HOST;
        if (!old && typeof value !== "string") {
            log("jarvis: satellite=main-host cause=unparsed");
            return { kind: "unavailable", host: "", cause: "package-unread" };
        }
        const status = await local(location, ["status", "--main"], "status", signal);
        if (closed || signal.aborted || status.cancelled || setting !== currentHome() || location.folder !== selected()) return null;
        if (status.reach !== undefined) return status.reach;
        // That package's status names the main's host alone, which stands
        // in for the value it cannot read.
        if (old) value = statusValue(status.answer);
        if (value === null) return { kind: "unavailable", host: "", cause: "package-unread" };
        let reach = reading(status.answer, value, acceptReach);
        if (reach.kind === "unavailable") return reach;
        role = { folder: location.folder, value };
        const unconfirmed = reach.kind === "satellite" && reach.cause !== "setting-invalid" ? confirmCause(status.answer.forward_confirm) : null;
        const mode = unconfirmed === "" ? status.answer.forward_confirm : null;
        let scope = null;
        if (mode !== null) {
            // A home the package cannot resolve offers no Always allow; the
            // card still asks for the request.
            try { scope = standingScope(status.answer, mode, location.folder, role.value); }
            catch (error) { log("jarvis: satellite=standing cause=" + (error.code || "unexpected")); }
        }
        admitted = mode === null ? null : Object.freeze({ home: role.folder, main: role.value, mode, standing: scope });
        // Only on mode creates a grant, and Stop is not offered outside it,
        // so leaving on retires the grant: a later on needs a new
        // confirmation (docs/architecture/jarvis.md § Consent).
        if (grantMode === "on" && mode !== "on") stopForwarding();
        grantMode = mode;
        // Chat names why a satellite whose main is named cannot forward. A
        // home Setup has not finished offers no forward, so its reading
        // names no consent cause.
        if (unconfirmed !== null && unconfirmed !== "" && ready()) reach = { ...reach, cause: unconfirmed };
        const route = syncRoute();
        if (!closed && answer !== null && route !== null && reach.cause !== "setting-invalid") {
            const cause = await waitCapability(location, route, signal);
            if (closed || signal.aborted || route !== selectedRoute()) return null;
            // The wait verb can be missing on a confirmed satellite. Its
            // refusal disables forwarding without changing the role.
            waitFailure = cause;
            if (cause === "" && waitRoute === route) {
                recoverReceipts(route, status.answer, readAt);
                collectAnswers(location, route, status.answer);
            }
        }
        return reach;
    }

    function show(reach, setting) {
        if (publishedHome === setting && JSON.stringify(reach) === JSON.stringify(last)) return;
        publishedHome = setting;
        last = reach;
        publish(reach, setting);
    }

    function stopRead() {
        if (timer !== null) clock.clear(timer);
        timer = null;
        if (controller !== null) controller.abort();
        controller = null;
    }

    function syncRoute() {
        const route = selectedRoute();
        cancelOtherWaits(route);
        if (route !== waitRoute) {
            waitRoute = null;
            waitFailure = "package-unread";
        }
        currentSession();
        showWait();
        return route;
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

    // Each changed hello, forward and Jarvis main screen's end reads again.
    // A satellite or an unread package also gets the ordinary drain interval,
    // with an earlier read when receipt recovery clears its grace period.
    // The work resolves to the forward route this read, or the newer read
    // that replaced it, admitted, or to undefined for a read that did not
    // complete for the selected home.
    function refresh() {
        if (closed) return;
        const setting = currentHome();
        if (setting !== readHome) {
            readHome = setting;
            // The shell discards its previous reading on every selection.
            // Returning to the same home also needs a new publication, even
            // when the intervening selection's read never finished.
            publishedHome = null;
        }
        syncRoute();
        stopRead();
        const own = controller = new AbortController();
        const readAt = now();
        const work = read(setting, own.signal, readAt).catch(error => {
            if (closed || own !== controller) return null;
            log("jarvis: satellite=status cause=" + (error.code || "unexpected"));
            return { kind: "unavailable", host: "", cause: "package-unread" };
        }).then(reach => {
            if (closed) return;
            // Only a newer refresh replaces an open controller. Its read
            // answers for the selected home in place of this one.
            if (own !== controller) return latestRead;
            controller = null;
            if (reach?.kind !== "satellite" || waitFailure !== "")
                for (const item of pending.values()) {
                    item.waited = null;
                    item.approval?.(null);
                }
            if (reach === null || setting !== currentHome()) return;
            // Sending waits for a reading that names the main.
            if (reach.kind !== "satellite") admitted = null;
            show(reach, setting);
            if (satellite() || reach.kind === "unavailable" && reach.cause === "package-unread")
                timer = clock.set(() => { timer = null; refresh(); }, nextReadDelay(readAt));
            return forwardRoute();
        }).finally(() => reads.delete(work));
        reads.add(work);
        latestRead = work;
        return work;
    }

    // The role the package last confirmed for the selected home.
    function confirmed() { return role !== null && role.folder === selected(); }

    // The folder the Home folder setting names, resolved as place resolves
    // it (Home.resolve), so it compares with the folder a read stored; null
    // for no setting or one Home refuses.
    function selected() {
        const setting = currentHome();
        if (setting === "") return null;
        try { return Home.resolve(setting, environment.HOME); }
        catch (error) {
            if (!/^jarvis: home=/.test(error.message)) throw error;
            return null;
        }
    }
    function satellite() { return confirmed() && role.value !== ""; }
    function main() { return confirmed() && role.value === ""; }

    const failed = cause => ({ outcome: "failed", content: "fleet-forward:" + cause });

    // The cause the package names for a queued forward, or "".
    function queuedCause(stdout) {
        let cause = "";
        try { cause = JSON.parse(stdout.trim()).cause; } catch { return ""; }
        return typeof cause === "string" && /^[a-z0-9-]{1,60}$/.test(cause) ? cause : "";
    }

    function retainAccepted(issuing, result, issue) {
        if (result.kind !== "exited" || (result.code !== 0 && result.code !== 75)) return;
        let receipt;
        try { receipt = JSON.parse(result.stdout); } catch { receipt = null; }
        if (receipt?.v === 1 && receipt.request === issuing.ref && typeof receipt.key === "string"
                && KEY.test(receipt.key) && receipt.state === (result.code === 0 ? "delivered" : "queued")) {
            issuing.key = receipt.key;
            if (issue !== undefined) issuing.issue = { ...issue, ref: issuing.ref };
            saveReceipts();
            showWait();
        } else log("jarvis: satellite=answer cause=receipt-unread");
    }

    // The router supplies the request's own row and, in on mode, the
    // accepted consent and the exact trusted live-session binding, never
    // model metadata.
    async function forward(call, confirmed, authorize) {
        if (closed) return failed("closed");
        if (Redact.secret(call.args.text)) return failed("secret");
        if (claims(call.args.text)) return failed("caller-claim");
        const location = locate();
        if (location.kind === "blocked") return failed(location.block);
        if (!ready()) return failed("not-set-up");
        // The router owns the binding's currency; nothing awaits between
        // this answer and the spawn, and a refused binding publishes no lease.
        const authority = authorize();
        if (authority.kind !== "allow") return failed(authority.reason);
        // Off mode hands over no session binding (no consent to cite), yet
        // its answer still belongs to this live conversation.
        const bound = confirmed.session ?? currentSession();
        const issuing = answer === null || voiceSession === null || bound === null ? null : {
            binding: bound, gen: voiceSession.gen, ref: confirmed.request.ref,
            route: routeOf(bound.home, bound.main), key: null, recoverAfter: Infinity
        };
        if (issuing !== null) {
            if (issuing.route !== selectedRoute()) return failed("package-unread");
            if (issuing.route !== waitRoute) return failed(waitFailure || "package-unread");
            const retained = [...pending.values()].filter(item => item.route === issuing.route).length;
            if (forwards.size >= RECEIPTS || pending.size >= STORED_RECEIPTS || retained >= RECEIPTS)
                return failed("answer-receipts-full");
            if (pending.has(receiptId(issuing))) return failed("request-conflict");
        }
        // Off mode carries no confirmation (the package's forward.py
        // checked_record asks for one only while forward_confirm is on).
        const record = { v: 1, request: { ...confirmed.request, text: call.args.text } };
        if (confirmed.confirmation !== undefined) record.confirmation = confirmed.confirmation;
        if (confirmed.confirmation?.scope === "session") {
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
            result = await callSession(location, ["forward", "--record", recordFile], FORWARD_MS, shutdown.signal);
            if (!closed && issuing !== null) retainAccepted(issuing, result, confirmed.issue);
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
                + ". The Jarvis package keeps sending it.",
                ...(remember ? { line: "remember-queued" } : {}) };
        }
        if (result.code === 2 && ARGUMENTS.test(result.stderr.split("\n")[0])) return failed("package-old");
        const named = result.code === 2 ? refusal("forward", result.stderr) : undefined;
        if (named !== undefined) return failed(named);
        return { outcome: "unknown", content: "Unknown: the Jarvis package ended with exit " + result.code + ", so the request may be in this computer's outbox or not." };
    }

    // Offering a forward requires a usable main, an admitted consent mode
    // and the package's keyed read.
    const forwarding = () => !closed && ready() && satellite() && last !== null && last.kind === "satellite"
        && last.cause !== "setting-invalid" && admitted !== null
        && (answer === null || waitRoute !== null && waitRoute === selectedRoute());
    const forwardRoute = () => !closed && ready() && satellite() ? admitted : null;

    return {
        // A held card's approval reads the role and status again (two
        // local reads) before the forward starts. That read probes
        // forward-wait only for a changed folder or main, which also changes
        // the admitted route, so the rejudge refuses and no forward runs.
        executor: { commands: [], timeoutMs: FORWARD_MS + 2 * LOCAL_MS + 1000, cancellable: false,
            // Read at offer, route and start.
            available: forwarding,
            async readForwardRoute() { return await refresh() ?? null; },
            forwardRoute,
            start(call, done, authorize, origin, confirmed) {
                const work = forward(call, confirmed, authorize);
                forwards.add(work);
                void work.then(result => { done(result); refresh(); },
                    error => done(failed(error.code || "unexpected"))).finally(() => forwards.delete(work));
            } },
        // Stop retires only a D134 grant, which off mode never creates, so
        // off mode does not offer it. An unread mode keeps it available.
        stopExecutor: { commands: [], timeoutMs: LOCAL_MS, cancellable: false,
            available: () => !closed && voiceSession !== null && satellite() && admitted?.mode !== "off",
            start(_call, done) {
                // Stop ends this conversation's permission alone; a saved
                // Always allow key still sends a clean turn's request (D148).
                const standing = admitted?.standing ? saved(admitted.standing) === true : false;
                stopForwarding();
                done({ outcome: "completed", content: "Completed: the forwarding permission for this conversation ended."
                    + (standing ? " Always allow is still saved for Jarvis main, so requests still go there without a question. Remove it under Always allowed in Jarvis settings." : "") });
            } },
        refresh, sync, main, session: currentSession,
        close() {
            if (closeWork !== null) return closeWork;
            closed = true;
            shutdown.abort();
            const work = [...waiters.values()].map(job => job.work);
            cancelOtherWaits(null);
            stopForwarding();
            voiceSession = null;
            stopRead();
            closeWork = Promise.allSettled([...reads, ...work, ...forwards]).then(() => pending.clear());
            return closeWork;
        }
    };
}

/**
 * One reading of the role for SETTING, the Home folder setting, through
 * this owner's own read, for the service while its daemon does not run
 * and so reports no role (Service.qml): the Jarvis session's boot and
 * Start then still follow the package's setting. ENVIRONMENT is the
 * caller's; acceptReach is the wire's main-reach judge.
 */
async function readOnce({ setting, environment, acceptReach, log }) {
    // The daemon's readiness judgment (jarvisd.js judgeHome), so a home
    // Setup has not finished reads the same here as from the daemon.
    let ready = false;
    try {
        const folder = Home.resolve(setting, environment.HOME);
        if (folder !== null) { Home.judge(folder); ready = true; }
    } catch (error) {
        if (!/^jarvis: home=/.test(error.message)) throw error;
    }
    let reader = null;
    const reach = await new Promise(resolve => {
        reader = create({ home: () => setting === "" ? null : setting, ready: () => ready, environment, runtime: null, acceptReach, log,
            clock: { set: () => null, clear() {} }, publish: resolve });
        reader.refresh();
    });
    await reader.close();
    return reach;
}

module.exports = { create, reading, readOnce, READ_EVERY_MS, approval, question, ENVELOPE, mainApproval };

// `node Satellite.js --tree TREE read SETTING` prints that one reading as
// a JSON line; a refused argument exits 2 with its keyed line.
if (require.main === module) {
    const [flag, tree, verb, setting] = process.argv.slice(2);
    if (flag !== "--tree" || !path.isAbsolute(tree || "") || verb !== "read" || typeof setting !== "string" || process.argv.length !== 6) {
        process.stderr.write("jarvis: satellite=arguments\n");
        process.exitCode = 2;
    } else {
        require("./Core.js").use(tree);
        const Protocol = require(path.join(tree, "bin/lib/qml-library.js")).load(path.join(__dirname, "../JarvisProtocol.js"));
        readOnce({ setting, environment: process.env, acceptReach: Protocol.mainReach, log: line => process.stderr.write(line + "\n") })
            .then(reach => process.stdout.write(JSON.stringify(reach) + "\n"),
                error => { process.stderr.write("jarvis: satellite=read cause=" + (error.code || "unexpected") + "\n"); process.exitCode = 1; });
    }
}
