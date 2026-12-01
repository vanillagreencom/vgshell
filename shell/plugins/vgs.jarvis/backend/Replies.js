// The selected Jarvis home's reply choices, communication's Technical and
// Style, read only through the Jarvis package's own settings reader,
// `jarvis-env.sh config HOME`
// (.agents/skills/jarvis/references/communication.md § Presentation),
// whose kendex settings precedence picks the layer a value comes from.
// VGS keeps no copy of the choices and writes neither the
// settings file nor the private env file. A reading binds to the
// selection it ran for: a result for an older selection is dropped.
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

/**
 * The one reply-choice reader of the daemon. Options:
 *   run(file, argv, options)  Child.run
 *   environment     the daemon's environment, ENVIRONMENT picks from it
 *   accept(reading) the wire judge of a reading (JarvisProtocol.replies)
 *   publish(home, reading)  the reading for HOME, an absolute path or null
 *   log(line)
 * select(home) names the selected home, null for none; a new selection
 * ends the running read and reads the new home. request() reads the
 * selected home again, as each judgement of the home asks. current() is
 * the selected home's last read choices, {technical, style}, or null.
 * close() ends the running read.
 */
function create({ run, environment, accept, publish, log }) {
    let home = null;
    let selection = 0;
    let running = null;
    let last = null;
    let closed = false;

    function read() {
        if (closed || home === null) return;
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
        const env = { LANG: "C.UTF-8" };
        for (const name of ENVIRONMENT) if (environment[name] !== undefined) env[name] = environment[name];
        void run("setpriv", ["--pdeathsig", "KILL", "--", "bash", found.path, "config", target],
            { env, cwd: target, limit: OUTPUT_BYTES, deadline: READ_MS, group: true, signal: own.controller.signal })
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
        if (closed || own.selection !== selection) return;
        if (reading.kind === "unread" && (last === null || last.kind !== "unread")) log("jarvis: replies=unread cause=" + reading.cause);
        const published = reading.kind === "read" ? reading : { kind: "unread" };
        last = published;
        publish(target, published);
    }

    return {
        select(next) {
            if (next === home) return;
            home = next;
            selection += 1;
            last = null;
            if (running !== null) running.controller.abort();
            running = null;
            if (home === null) publish(null, { kind: "none" });
            else read();
        },
        request() { read(); },
        current() {
            return last !== null && last.kind === "read" ? { technical: last.technical, style: last.style } : null;
        },
        close() {
            closed = true;
            if (running !== null) running.controller.abort();
            running = null;
        }
    };
}

module.exports = { create, classify, KEYS };
