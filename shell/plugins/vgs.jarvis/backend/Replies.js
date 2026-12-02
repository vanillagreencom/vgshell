// The selected Jarvis home's reply choices, communication's Technical and
// Style, read through the Jarvis package's own settings reader,
// `jarvis-env.sh config HOME`
// (.agents/skills/jarvis/references/communication.md § Presentation),
// whose kendex settings precedence picks the layer a value comes from.
// Write through kendex's own settings command and use its read-back.
// The result belongs to the selection it ran for: a result for an older selection is dropped.
"use strict";
const Home = require("./Home.js");

// A recovery bound for a read that hangs, not a measured latency.
const READ_MS = 10000;
// The JSON of the package's dozen settings stays far below this.
const OUTPUT_BYTES = 64 * 1024;
// What the reader takes: the user's tools, home, kendex's config, data,
// state and cache folders, and the private env file the user selected,
// which the package's own sessions read too. No other inherited value
// reaches it: kendex lets an exported value win over the home's files, so
// a stray one would hide the home's choice.
const ENVIRONMENT = ["PATH", "HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR", "KENDEX_ENV_FILE"];
// The package's names of the two choices in its config answer.
const KEYS = Object.freeze({ technical: "COMMUNICATION_TECHNICAL", style: "JARVIS_STYLE" });
// A refusal's stable key on the reader's stderr: the package's own
// `jarvis: dependency=KEY` line (jarvis-env.sh) or kendex-env's leading
// `kendex-env: KEY` token (mailbox kendex-env.sh kendex_env_message). Only
// the key is kept: the rest of a line names files and lines of the home,
// and any other line can carry what the private env file holds.
const REFUSAL = /^(?:jarvis: (dependency=[a-z-]+)$|kendex-env: ([a-z-]+)(?: |$))/;

// The first keyed refusal line of STDERR, as key=VALUE, or null for none.
function refusalKey(stderr) {
    for (const line of stderr.split("\n")) {
        const match = REFUSAL.exec(line);
        if (match !== null) return match[1] !== undefined ? match[1] : "kendex-env=" + match[2];
    }
    return null;
}

/**
 * The reading of one finished read, CHILD Child.run's result, judged by
 * ACCEPT (JarvisProtocol.replies): {kind:"read", technical, style}, or
 * {kind:"unread", cause} with the cause the reader logs and never
 * publishes; null for a cancelled read, which answers nothing. The config
 * answer holds the home's other settings too, which stay unread here.
 */
function classify(child, accept) {
    if (child.kind === "stopped") return child.reason === "cancelled" ? null : { kind: "unread", cause: child.reason };
    if (child.kind !== "exited") return { kind: "unread", cause: "spawn=" + child.error };
    if (child.code === null) return { kind: "unread", cause: "signal" };
    if (child.code !== 0) {
        const key = refusalKey(child.stderr);
        return { kind: "unread", cause: "exit=" + child.code + (key === null ? "" : " key=" + key) };
    }
    let answer;
    try { answer = JSON.parse(child.stdout); } catch { return { kind: "unread", cause: "json" }; }
    if (answer === null || typeof answer !== "object" || Array.isArray(answer)) return { kind: "unread", cause: "json" };
    const reading = { kind: "read", technical: answer[KEYS.technical], style: answer[KEYS.style] };
    return accept(reading) ? reading : { kind: "unread", cause: "value" };
}

// kendex 1.26.0's `project settings set --help` defines the JSON answer
// and keyed refusal. Only the key and reason prefix can reach the UI.
function writeAnswer(child, key, requested, accept) {
    const refusal = { kind: "refused", key, cause: "unknown" };
    if (child.kind === "error") return { ...refusal, cause: "unavailable" };
    if (child.kind === "stopped")
        return { ...refusal, cause: child.reason === "timeout" || child.reason === "output-limit" ? child.reason : "interrupted" };
    if (child.kind !== "exited") return refusal;
    if (child.code === null) return { ...refusal, cause: "interrupted" };
    if (child.code !== 0) {
        // The v1.25.0 Debian release pinned in PackageManagers.js rejects
        // `set` before any write, as measured with KENDEX_UI=plain.
        if (child.code === 2 && child.stderr.split("\n", 1)[0] === "error: unexpected argument 'set' found")
            return { ...refusal, cause: "unsupported" };
        const match = /^Error: settings-set: (?:refused=([a-z-]+)|(unread-after-write)) key=([A-Z_]+)(?:[; \t]|$)/m.exec(child.stderr);
        if (match === null || match[3] !== KEYS[key]) return refusal;
        const named = { ...refusal, cause: match[1] || match[2] };
        return accept(named) ? named : refusal;
    }
    let answer;
    try { answer = JSON.parse(child.stdout); } catch { return refusal; }
    if (answer?.key !== KEYS[key] || answer.written !== requested) return refusal;
    const saved = { kind: "saved", key, written: answer.written, value: answer.read?.value, layer: answer.read?.layer };
    return accept(saved) ? saved : refusal;
}

/**
 * The one reply-choice reader of the daemon. Options:
 *   run(file, argv, options)  Child.run
 *   environment     the daemon's environment, ENVIRONMENT picks from it
 *   accept(reading) the wire judge of a reading (JarvisProtocol.replies)
 *   kendex()         the absolute path of kendex on PATH, or null
 *   acceptWrite(result) the wire judge of a write result (JarvisProtocol.replyWrite)
 *   publish(home, reading, write)  the reading and optional write for HOME
 *   log(line)
 * select(home) names the selected home, null for none; a new selection
 * ends the running read and reads the new home. request() reads the
 * selected home again, as each judgement of the home asks. current() is
 * the selected home's last read choices, {technical, style}, or null.
 * set(key, value, refusal) writes the selected choice, or publishes the
 * daemon's refusal. close() ends the active read and reaps any active write.
 */
function create({ run, environment, accept, publish, log, kendex, acceptWrite }) {
    let home = null;
    let selection = 0;
    let running = null;
    let writing = null;
    let write = null;
    let last = null;
    let closed = false;

    function runHome(argv, target, signal, extraEnv) {
        const env = { LANG: "C.UTF-8", ...extraEnv };
        for (const name of ENVIRONMENT) if (environment[name] !== undefined) env[name] = environment[name];
        return run("setpriv", ["--pdeathsig", "KILL", "--", ...argv],
            { env, cwd: target, limit: OUTPUT_BYTES, deadline: READ_MS, group: true, signal });
    }

    function read() {
        if (closed || home === null || writing !== null) return;
        if (running !== null && running.selection === selection) return;
        const target = home;
        const own = { selection, controller: new AbortController() };
        const found = Home.settingsReader(target);
        if (found.kind !== "found") {
            finish(own, target, { kind: "unread", cause: "reader=" + found.kind });
            return;
        }
        running = own;
        // Until the first answer for this home, its rows say it is read.
        if (last === null) publish(target, { kind: "reading" });
        void runHome(["bash", found.path, "config", target], target, own.controller.signal)
            .then(child => {
                if (running === own) running = null;
                const reading = classify(child, accept);
                if (reading !== null) finish(own, target, reading);
            }, error => {
                if (running === own) running = null;
                finish(own, target, { kind: "unread", cause: "thrown=" + (error.code || error.message) });
            });
    }

    // Publish a reading for the selection it ran for alone, and log one
    // keyed line when a home's reading turns unread, not at each read
    // again. The reader's output is never logged beyond a refusal's key
    // (REFUSAL): its environment holds the home's private env file.
    function finish(own, target, reading) {
        if (closed || own.selection !== selection || own.controller.signal.aborted) return;
        if (reading.kind === "unread" && (last === null || last.kind !== "unread")) log("jarvis: replies=unread cause=" + reading.cause);
        const published = reading.kind === "read" ? reading : { kind: "unread" };
        last = published;
        if (published.kind !== "read" || (write?.kind === "saved" && write.value !== published[write.key])) write = null;
        publish(target, published, write);
    }

    function set(key, value, refusal = null) {
        if (closed || writing !== null || last?.kind !== "read" || last[key] === value) return;
        const file = refusal === null ? kendex() : null;
        if (file === null) {
            write = { kind: "refused", key, cause: refusal ?? "unavailable" };
            publish(home, last, write);
            return;
        }
        running?.controller.abort();
        running = null;
        const target = home;
        const own = writing = { selection, controller: new AbortController() };
        own.work = runHome([file, "project", "settings", "set", KEYS[key], value, "--project-path", target],
            target, own.controller.signal, { KENDEX_UI: "plain" }).then(
                child => writeAnswer(child, key, value, acceptWrite),
                () => ({ kind: "refused", key, cause: "unknown" })).then(answer => {
            writing = null;
            if (closed || own.selection !== selection) { read(); return; }
            write = answer;
            if (answer.kind === "saved") last = { ...last, [key]: answer.value };
            publish(target, last, write);
        });
        write = { kind: "saving", key };
        publish(target, last, write);
    }

    return {
        select(next) {
            if (next === home) return;
            home = next;
            selection += 1;
            last = null;
            write = null;
            if (running !== null) running.controller.abort();
            running = null;
            if (writing !== null) writing.controller.abort();
            if (home === null) publish(null, { kind: "none" });
            else read();
        },
        request() { read(); },
        set,
        current() {
            return last !== null && last.kind === "read" ? { technical: last.technical, style: last.style } : null;
        },
        close() {
            closed = true;
            if (running !== null) running.controller.abort();
            if (writing !== null) {
                writing.controller.abort();
                return writing.work;
            }
        }
    };
}

module.exports = { create, classify, KEYS };
