"use strict";
// The selected home's package is the sole owner of asks and their state.
// This owner holds no ask: it walks the package's pages, hands each on as it
// comes and says what the walk came to. It runs one cancellable operation.
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const Child = require("./Child.js");
const Policy = require("./Policy.js");
const SessionCommand = require("./SessionCommand.js");

const COMMAND_MS = 15000;
const OUTPUT_BYTES = 128 * 1024;
// Periodic reads pick up cross-machine changes; they are not a latency
// claim. With the console open a read is at most a minute old, matching the
// jarvis package's 60-second reuse window for an unchanged list. A shorter
// period would only rerun the package to answer the same collection. With it
// closed the list is not on screen, so the read slows to five minutes. An
// open console and Retry read at once either way.
const CLOSED_REFRESH_MS = 300000;
const OPEN_REFRESH_MS = 60000;
// A first read can reach a package dependency before it is ready.
const FIRST_READ_RETRY_MS = 2500;
const FIRST_READ_RETRIES = 2;
// A walk the list changed under starts once more, then waits for the next read.
const WALKS = 2;
// The one refusal that says the list moved on under a walk, in the package's
// words: it gives a stale cursor no key of its own (owner_asks.py page), and
// test-jarvis-owner-asks.js reads these words from the package itself.
const STALE_CURSOR = "The page cursor is stale or invalid; refresh from the first page.";
const CLOCK = { now: () => Date.now(), set: (fn, ms) => setTimeout(fn, ms), clear: handle => clearTimeout(handle) };
const CHANGE_RECORD = "owner-asks.changed";

// Jarvis home.py home_state hashes the canonical folder's filesystem bytes.
function stateDirectory(folder, env) {
    const canonical = fs.realpathSync.native(folder, { encoding: "buffer" });
    const key = crypto.createHash("sha256").update(canonical).digest("hex");
    const state = env.XDG_STATE_HOME || path.join(env.HOME, ".local/state");
    return path.resolve(folder, state, "kendex/jarvis", key);
}

// watch.py writes one line with an epoch and a UUID. Only the opaque
// revision distinguishes replacements, including two in the same second.
function changeRevision(directory) {
    const { O_RDONLY, O_NONBLOCK, O_NOFOLLOW } = fs.constants;
    let fd;
    try {
        fd = fs.openSync(path.join(directory, CHANGE_RECORD), O_RDONLY | O_NONBLOCK | O_NOFOLLOW);
        if (!fs.fstatSync(fd).isFile()) return null;
        const bytes = Buffer.alloc(256);
        const size = fs.readSync(fd, bytes);
        if (size === bytes.length) return null;
        return /^at=\d+ revision=(\S+)\n$/.exec(bytes.toString("utf8", 0, size))?.[1] ?? null;
    } catch (error) {
        if (error.code === "ENOENT") return null;
        throw error;
    } finally {
        if (fd !== undefined) fs.closeSync(fd);
    }
}

// Only owner_asks.py's diagnostic() redacts dependency text before emitting it.
function listDiagnostic(stderr) {
    const prefix = "jarvis-session: owner-asks-failure=";
    for (const line of stderr.split("\n")) {
        if (!line.startsWith(prefix) || /[\x00-\x1f\x7f-\x9f]/.test(line)) continue;
        try {
            const key = JSON.parse(line.slice(prefix.length))?.key;
            if (!Array.isArray(key) || (key.length !== 2 && key.length !== 3) || key.some(part => typeof part !== "string")) continue;
            // Sources.home_threads can warn before a required source fails.
            // diagnostic() uses the caller's operation if redaction is unavailable.
            if (key[0] === "slack/slack" || key[0] === "owner-asks-presentation-threads") continue;
            return { key: JSON.stringify(key), line };
        } catch { continue; }
    }
    return null;
}

// Whether STDOUT is the package's refusal of a cursor from an older list.
function staleCursor(stdout) {
    try {
        const result = JSON.parse(stdout);
        return result?.kind === "unavailable" && result.cause === STALE_CURSOR;
    } catch { return false; }
}

// A task's texts as the console shows them, from ownerTask's row.
function shown(row) {
    const { visible } = Policy;
    return { ...row, title: visible(row.title), what: visible(row.what), summary: visible(row.summary), asker: visible(row.asker),
        statusText: visible(row.statusText), links: row.links.map(link => ({ ...link, label: visible(link.label) })),
        answer: row.answer === null ? null : { ...row.answer, text: visible(row.answer.text) } };
}

function create({ Protocol, environment, publish, publishPage, answer, log, clock = CLOCK, run = Child.run,
    place = SessionCommand.place, watch = fs.watch }) {
    let home = null;
    // The text of the Home folder setting that named it.
    let setting;
    // The last home that had a list, whose tasks the service may still hold.
    let listed = null;
    let generation = 0;
    let controller = null;
    let timer = null;
    let closed = false;
    let activeRequest = null;
    let consoleShown = false;
    // The section of Owner Tasks on show, and the views a read walks for it:
    // the active one, for the count, and beside it each view that says which
    // tasks the section holds. A snoozed task never stands in Answered, so
    // Answered needs all three.
    const VIEWS = { open: ["active"], snoozed: ["active", "snoozed"], answered: ["active", "snoozed", "answered"] };
    let section = "open";
    // Whether an operation runs, and whether the section changed meanwhile
    // to one whose view the operation's own read may have passed.
    let running = false;
    let sectionMissed = false;
    let watcher = null;
    let changePending = false;
    let firstReadRetries = 0;
    // The last list failure or partial reading logged for this home, so a
    // periodic read logs once per cause rather than at every poll.
    let listCause = null;
    const pending = new Set();

    function show(value) { publish(Protocol.ownerAsksSnapshot(value)); }

    function stopWatching() {
        const previous = watcher;
        watcher = null;
        previous?.close();
    }

    // The main's directory may not exist yet. A missed watch costs only
    // latency, and the next list tries again. Attach before the first page
    // so a replacement during the walk gets a fresh first-page read.
    function follow(folder, env) {
        if (watcher !== null) return;
        try {
            const directory = stateDirectory(folder, env);
            let seen;
            const current = watch(directory, { persistent: false }, (_event, name) => {
                if (current !== watcher) return;
                // Node fs.watch can omit the name and follows the old inode
                // after directory removal. Drop that watch for the next list.
                if (name && name !== CHANGE_RECORD && name !== path.basename(directory)) return;
                try {
                    if (!fs.existsSync(directory)) return stopWatching();
                    const revision = changeRevision(directory);
                    if (revision === null || revision === seen) return;
                    seen = revision;
                } catch {
                    return stopWatching();
                }
                if (running) changePending = true;
                else start(false);
            });
            watcher = current;
            current.on("error", () => { if (current === watcher) stopWatching(); });
            current.on("close", () => { if (current === watcher) watcher = null; });
            seen = changeRevision(directory);
        } catch {
            stopWatching();
        }
    }

    function begin() {
        generation++;
        if (timer !== null) clock.clear(timer);
        timer = null;
        if (controller !== null) controller.abort();
        controller = new AbortController();
        running = false;
        return { home, generation, signal: controller.signal };
    }

    const live = token => !closed && token.home === home && token.generation === generation && !token.signal.aborted;
    function schedule() {
        const retry = consoleShown && firstReadRetries > 0;
        const delay = retry ? FIRST_READ_RETRY_MS : consoleShown ? OPEN_REFRESH_MS : CLOSED_REFRESH_MS;
        timer = clock.set(() => {
            timer = null;
            if (retry) firstReadRetries--;
            refresh(false);
        }, delay);
    }
    function later(token) {
        if (!live(token) || home === null) return;
        schedule();
    }
    // A list failure logs on a change of cause and once at the next complete
    // read. Actions are the user's own presses, so each failed action logs.
    function report(token, verb, cause, diagnostic = null) {
        if (verb !== "list") { log("jarvis: owner-asks=" + verb + " cause=" + cause); return; }
        note(token, diagnostic === null ? cause : cause + " " + diagnostic.key,
            "cause=" + cause + (diagnostic === null ? "" : " stderr=" + diagnostic.line));
    }
    // Keep the package's diagnostic summaries in the log.
    function reportRead(token, unread) {
        const words = unread === undefined ? null : "unread=" + JSON.stringify(unread);
        note(token, words, words ?? "recovered");
    }
    function note(token, key, words) {
        if (!live(token) || key === listCause) return;
        listCause = key;
        log("jarvis: owner-asks=list " + words);
    }
    function track(work, token) {
        running = true;
        const settled = work.catch(error => {
            if (!live(token)) return;
            log("jarvis: owner-asks=failed cause=" + (error.code || "unexpected"));
            show({ kind: "unavailable", reason: "failed", at: now(), asked: false });
        }).finally(() => {
            pending.delete(settled);
            if (!live(token)) return;
            running = false;
            if (sectionMissed || changePending) start(false);
            else later(token);
        });
        pending.add(settled);
        return settled;
    }

    async function command(token, verb, args, input) {
        let location;
        try { location = place(token.home, environment.HOME); }
        catch (error) {
            report(token, verb, "home-unreadable");
            return { kind: "unavailable" };
        }
        if (location.kind === "blocked") {
            // A home that is not set up yet holds no list, and Setup shows
            // that step. Any other block is a read that failed.
            if (location.block !== "not-set-up") report(token, verb, "home-blocked=" + location.block);
            return { kind: "blocked" };
        }
        let result;
        const childEnvironment = SessionCommand.callEnvironment(environment);
        if (verb === "list") follow(location.folder, childEnvironment);
        try {
            result = await run("setpriv", ["--pdeathsig", "KILL", "--", location.command,
                "owner-asks", verb, "--home", location.folder, ...args], {
                env: childEnvironment, cwd: location.folder,
                input, deadline: COMMAND_MS, limit: OUTPUT_BYTES, group: true, signal: token.signal
            });
        } catch (error) {
            report(token, verb, "child-error");
            return { kind: verb === "list" ? "unavailable" : "unknown" };
        }
        if (!live(token)) return { kind: "stale" };
        if (result.kind !== "exited" || result.code !== 0) {
            const code = verb === "list" && result.kind === "exited" ? result.code : null;
            // Older packages reject owner-asks as an unknown command.
            if (code === 2 && result.stderr.trim() === "jarvis-session: arguments=invalid") return { kind: "unsupported" };
            if (code === 1 && staleCursor(result.stdout)) return { kind: "changed" };
            report(token, verb, result.kind === "exited" ? "exit-" + result.code : result.reason, code === 1 ? listDiagnostic(result.stderr) : null);
            return { kind: code === 2 ? "package-refused" : verb === "list" ? "unavailable" : "unknown" };
        }
        try {
            const text = result.stdout.trim();
            if (text.indexOf("\n") !== -1) throw new Error("lines");
            return { kind: "value", value: JSON.parse(text) };
        } catch (error) {
            report(token, verb, "unreadable");
            return { kind: verb === "list" ? "unavailable" : "unknown" };
        }
    }

    const now = () => new Date(clock.now()).toISOString();

    // Every page of VIEW at one revision, each handed on as it comes. A
    // REVISION that is not null is the one the read's earlier views had.
    async function walk(token, view, revision, places) {
        const ids = new Set();
        let cursor = null, unread, pageNumber = 0;
        for (;;) {
            pageNumber++;
            const result = await command(token, "list", ["--view", view, ...(cursor === null ? [] : ["--cursor", cursor])]);
            if (result.kind !== "value") return result;
            let page;
            try {
                page = Protocol.ownerAsksPage(result.value, view, cursor);
                if (revision !== null && page.revision !== revision) return { kind: "changed" };
                for (const row of page.rows) {
                    if (ids.has(row.id)) throw new Error("repeated");
                    ids.add(row.id);
                }
                if (page.complete && view !== "answered" && ids.size !== (view === "active" ? page.activeCount : page.snoozedCount))
                    throw new Error("count");
            } catch (error) {
                // Log only the protocol rule and the position, never the cursor or task.
                const rule = /^jarvis: protocol=([a-z-]+)$/.exec(error.message)?.[1];
                const row = Number.isSafeInteger(error.row) ? " row=" + error.row : "";
                report(token, "list", rule ? "unaccepted rule=" + rule + " view=" + view + " page=" + pageNumber + row : "unaccepted");
                return { kind: "unavailable" };
            }
            revision = page.revision;
            // A page full of rows can leave its unread sources out.
            unread = unread ?? page.unread;
            for (const place of page.unreadPlaces ?? []) {
                if (places.size === Protocol.OWNER_ASK_PLACES) break;
                places.add(place);
            }
            publishPage({ view, first: cursor === null, rows: page.rows.map(shown) });
            if (page.complete) return { kind: "walked", revision, unread, snoozedCount: page.snoozedCount };
            cursor = page.nextCursor;
        }
    }

    async function walkAll(token, views) {
        let revision = null, unread, snoozedCount = 0, older = false;
        const places = new Set();
        for (const view of views) {
            const result = await walk(token, view, revision, places);
            if (result.kind === "walked") {
                revision = result.revision;
                unread = unread ?? result.unread;
                snoozedCount = result.snoozedCount;
            } else if (view === "answered" && result.kind === "unsupported") {
                older = true;
                publishPage({ view, first: true, rows: [] });
            } else return result;
        }
        return { kind: "walked", revision, unread, snoozedCount, older, places };
    }

    // ASKED is a read the owner asked for, which the console shows running.
    async function read(token, asked) {
        sectionMissed = false;
        changePending = false;
        const views = VIEWS[section];
        for (let walks = 0; walks < WALKS; walks++) {
            const result = await walkAll(token, views);
            if (!live(token)) return;
            if (result.kind === "changed") continue;
            if (result.kind === "walked") {
                firstReadRetries = 0;
                reportRead(token, result.unread);
                show({ kind: "ready", at: now(), asked, revision: result.revision, snoozedCount: result.snoozedCount, views, older: result.older,
                    ...(result.places.size === 0 ? {} : { unreadPlaces: Array.from(result.places) }),
                    ...(result.unread === undefined ? {} : { unread: result.unread }) });
                return;
            }
            if (["unsupported", "package-refused", "blocked"].includes(result.kind)) firstReadRetries = 0;
            show(result.kind === "unsupported" ? { kind: "unsupported" } : { kind: "unavailable", reason: "failed", at: now(), asked });
            return;
        }
        report(token, "list", "changed");
        show({ kind: "kept", at: now(), asked, views });
    }

    function start(asked) {
        const token = begin();
        return track(read(token, asked), token);
    }

    function refresh(asked = true) {
        if (closed || activeRequest !== null) return;
        if (home === null) {
            begin();
            show({ kind: "unavailable", reason: "home", at: now(), asked });
            return;
        }
        if (asked) {
            firstReadRetries = FIRST_READ_RETRIES;
            show({ kind: "reading" });
        }
        return start(asked);
    }

    // A section's read waits for the one that runs, and never stops it.
    function setSection(value) {
        if (closed || value === section) return;
        section = value;
        sectionMissed = running && section !== "open";
        if (section !== "open" && home !== null && !running) return start(false);
    }

    function act(request) {
        Protocol.ownerAskAction(request);
        if (closed) return;
        request = Object.freeze({ ...request });
        if (activeRequest !== null) {
            answer({ v: 1, requestId: request.requestId, kind: "not-sent", state: null,
                cause: "Wait for your last action to finish." });
            return;
        }
        if (home === null) {
            answer({ v: 1, requestId: request.requestId, kind: "not-sent", state: null,
                cause: "Set a Home folder in Jarvis settings before answering." });
            return;
        }
        // The package checks requestId before revision/action availability.
        // A replay must reach it even after this child lost its old page.
        const token = begin();
        activeRequest = request.requestId;
        firstReadRetries = 0;
        const work = (async () => {
            const body = { requestId: request.requestId, expectedRevision: request.expectedRevision };
            if (request.action === "later") body.until = request.until;
            else body.text = request.text;
            // The action ends with the package's answer: Retry and the next
            // action need not wait for the read after it, and stop it.
            const result = await command(token, request.action, ["--id", request.id], JSON.stringify(body) + "\n")
                .finally(() => { if (live(token)) activeRequest = null; });
            if (!live(token)) return;
            let receipt;
            try {
                if (result.kind !== "value") throw new Error("unavailable");
                receipt = Protocol.ownerAskAnswer(result.value, request.action);
                if (receipt.requestId !== request.requestId) throw new Error("identity");
            } catch (error) {
                receipt = { v: 1, requestId: request.requestId, kind: "unknown", state: null,
                    cause: "Jarvis could not confirm the action. Check the task before you try again." };
            }
            if (receipt.kind === "refused") log("jarvis: owner-asks=" + request.action + " refused=" + JSON.stringify(receipt.cause));
            answer(receipt);
            if (live(token)) await read(token, false);
        })();
        return track(work, token);
    }

    // VALUE is the home folder, or null, and NAMED the setting's own text. The
    // service drops its list for each new text, so each is read again.
    function setHome(value, named) {
        if (closed || value === home && named === setting && generation > 0) return;
        stopWatching();
        changePending = false;
        setting = named;
        if (value !== home) listCause = null;
        // The service keeps the last list while its home cannot be read.
        if (value !== null && listed !== null && value !== listed) show({ kind: "cleared" });
        home = value;
        listed = value ?? listed;
        activeRequest = null;
        return refresh();
    }
    // A change of state moves the pending periodic read to the new period
    // from now; a read in flight schedules its successor when it ends.
    function setConsole(shown) {
        if (closed || shown === consoleShown) return;
        consoleShown = shown;
        if (!shown) section = "open";
        if (timer === null) return;
        clock.clear(timer);
        schedule();
    }
    function close() {
        if (!closed) {
            closed = true;
            stopWatching();
            begin();
        }
        return Promise.allSettled(Array.from(pending));
    }
    return { setHome, setConsole, setSection, refresh, act, close };
}

module.exports = { create, COMMAND_MS, OUTPUT_BYTES, CLOSED_REFRESH_MS, OPEN_REFRESH_MS };
