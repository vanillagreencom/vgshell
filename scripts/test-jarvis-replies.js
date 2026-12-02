#!/usr/bin/env node
// The reply choices of the selected Jarvis home (backend/Replies.js): each
// answer of the Jarvis package's settings reader becomes one reading, read
// through the package's own `jarvis-env.sh config HOME`
// (.agents/skills/jarvis/references/communication.md § Presentation), and
// a result for a home no longer selected is dropped. The real package and
// its mailbox library, the tree's own kendex install in a ready home
// (fixtures/jarvis/home.js), answer the read: kendex's settings precedence
// is theirs, so the home's kendex.settings.toml and its private env file
// decide the value, never a variable the daemon inherited.
"use strict";
const { assert, fs, path, tree, world, mutant } = require("./fixtures/jarvis/policy.js");
const { jarvisHome, MAILBOX_LIBRARY } = require("./fixtures/jarvis/home.js");
const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/Replies.js");
require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Core.js")).use(tree);
const Replies = require(file);
const Child = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Child.js"));
const Protocol = require(path.join(tree, "bin/lib/qml-library.js")).load(path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js"));

const exited = (code, stdout, stderr = "") => ({ kind: "exited", code, signal: null, stdout, stderr });
const config = values => JSON.stringify({ JARVIS_MAIN_HOST: "", JARVIS_LOG_DIR: "/home/u/.local/state/jarvis", ...values });

// Each child result and the reading it is, one row per contract case.
const READINGS = [
    ["the package's defaults", exited(0, config({ COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "concise" })), { kind: "read", technical: "off", style: "concise" }],
    ["technical and fun", exited(0, config({ COMMUNICATION_TECHNICAL: "on", JARVIS_STYLE: "fun" })), { kind: "read", technical: "on", style: "fun" }],
    ["friendly", exited(0, config({ COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "friendly" })), { kind: "read", technical: "off", style: "friendly" }],
    ["a value the wire does not carry", exited(0, config({ COMMUNICATION_TECHNICAL: "engineer", JARVIS_STYLE: "concise" })), { kind: "unread", cause: "value" }],
    ["an older package with neither key", exited(0, config({})), { kind: "unread", cause: "value" }],
    ["prose", exited(0, "COMMUNICATION_TECHNICAL=on\n"), { kind: "unread", cause: "json" }],
    ["a list", exited(0, "[]"), { kind: "unread", cause: "json" }],
    ["a refused load", exited(1, ""), { kind: "unread", cause: "exit=1" }],
    // A refusal's stable key is kept, the rest of its stderr never is.
    ["a missing dependency", exited(1, "", "jarvis: dependency=mailbox-missing\n"), { kind: "unread", cause: "exit=1 key=dependency=mailbox-missing" }],
    ["a refused settings file", exited(1, "", "kendex-env: value-syntax file=/home/u/jarvis/kendex.settings.toml key=JARVIS_STYLE\n"),
        { kind: "unread", cause: "exit=1 key=kendex-env=value-syntax" }],
    ["a keyed line after another", exited(1, "", "bash: warning: setlocale\nkendex-env: private-env-blocked arg1=/home/u/jarvis/.env.local\n"),
        { kind: "unread", cause: "exit=1 key=kendex-env=private-env-blocked" }],
    ["an unkeyed refusal", exited(1, "", "OPENAI_API_KEY=synthetic-key: unbound variable\n"), { kind: "unread", cause: "exit=1" }],
    ["a signal", { kind: "exited", code: null, signal: "SIGKILL", stdout: "", stderr: "" }, { kind: "unread", cause: "signal" }],
    ["a read past its bound", { kind: "stopped", reason: "timeout", stdout: "", stderr: "" }, { kind: "unread", cause: "timeout" }],
    ["a read past its output bound", { kind: "stopped", reason: "output-limit", stdout: "", stderr: "" }, { kind: "unread", cause: "output-limit" }],
    ["a read that never started", { kind: "error", reason: "spawn", error: "ENOENT", stdout: "", stderr: "" }, { kind: "unread", cause: "spawn=ENOENT" }]
];

function readings(logic) {
    for (const [name, child, reading] of READINGS) {
        assert.deepEqual(logic.classify(child, Protocol.replies), reading, name);
        const published = reading.kind === "read" ? reading : { kind: "unread" };
        assert.equal(Protocol.replies(published), true, name + ": the wire carries the reading");
    }
    assert.equal(logic.classify({ kind: "stopped", reason: "cancelled", stdout: "", stderr: "" }, Protocol.replies), null, "a cancelled read answers nothing");
}

// SETTINGS as the home's kendex.settings.toml [env], with PRIVATE as its
// private env file, each absent when null.
function writeSettings(folder, settings, privateEnv = null) {
    const env = entries => "[env]\n" + Object.entries(entries).map(([key, value]) => key + " = " + JSON.stringify(value)).join("\n") + "\n";
    fs.rmSync(path.join(folder, "kendex.settings.toml"), { force: true });
    fs.rmSync(path.join(folder, ".env.local"), { force: true });
    if (settings !== null) fs.writeFileSync(path.join(folder, "kendex.settings.toml"), env(settings));
    if (privateEnv !== null) fs.writeFileSync(path.join(folder, ".env.local"), Object.entries(privateEnv).map(([key, value]) => key + "=" + value).join("\n") + "\n");
}

// An owner over RUN, recording what it publishes and logs. ENVIRONMENT is
// the daemon's: it carries choices of its own, which must not reach the
// package.
function owner(logic, run, kendex = null) {
    const published = [], logs = [];
    const environment = { ...process.env, COMMUNICATION_TECHNICAL: "on", JARVIS_STYLE: "fun", OPENAI_API_KEY: "synthetic-key" };
    const replies = logic.create({ run, environment, accept: Protocol.replies, kendex: () => kendex, acceptWrite: Protocol.replyWrite,
        publish: (home, reading, write) => published.push(write == null ? [home, reading] : [home, reading, write]), log: line => logs.push(line) });
    return { replies, published, logs };
}
const settle = () => new Promise(resolve => setImmediate(resolve));
async function until(test, what) {
    for (let i = 0; i < 400; i++) {
        if (test()) return;
        await new Promise(resolve => setTimeout(resolve, 25));
    }
    assert.fail(what);
}

// The package itself answers: the home's settings decide, its private env
// file wins over them as kendex's precedence sets, a change is read on the
// next request, and the daemon's own variables never reach the read.
async function packageAnswers(logic) {
    const home = jarvisHome(fs.mkdtempSync(path.join(process.env.HOME, "home-")), tree);
    writeSettings(home, { COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "friendly" });
    const t = owner(logic, Child.run);
    t.replies.select(home);
    assert.deepEqual(t.published[0], [home, { kind: "reading" }], "a first read says the choices are being read");
    await until(() => t.published.length === 2, "the package answers");
    assert.deepEqual(t.published[1], [home, { kind: "read", technical: "off", style: "friendly" }], "the home's settings, not the daemon's variables");
    assert.deepEqual(t.replies.current(), { technical: "off", style: "friendly" }, "the engine reads the home's choices");
    writeSettings(home, { COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "friendly" }, { COMMUNICATION_TECHNICAL: "on" });
    t.replies.request();
    await until(() => t.published.length === 3, "a request reads again");
    assert.deepEqual(t.published[2], [home, { kind: "read", technical: "on", style: "friendly" }], "the private env file wins over the settings file");
    writeSettings(home, null);
    t.replies.request();
    await until(() => t.published.length === 4, "a request reads again");
    assert.deepEqual(t.published[3], [home, { kind: "read", technical: "off", style: "concise" }], "a home with no choice reads the package's defaults");
    assert.deepEqual(t.logs, [], "a read that answers logs nothing");
    // A home without the mailbox library the reader sources: the package
    // refuses, and the reading is unread with its cause and the package's
    // key for the refusal logged once.
    fs.rmSync(path.join(home, MAILBOX_LIBRARY), { recursive: true });
    t.replies.request();
    await until(() => t.published.length === 5, "a refused read answers");
    assert.deepEqual(t.published[4], [home, { kind: "unread" }], "a refused read is unread");
    assert.equal(t.replies.current(), null, "the engine reads no choices from an unread home");
    assert.deepEqual(t.logs, ["jarvis: replies=unread cause=exit=1 key=dependency=mailbox-missing"], "the refusal is logged by the package's key");
    t.replies.close();
}

async function packageWrites(logic) {
    const home = jarvisHome(fs.mkdtempSync(path.join(process.env.HOME, "write home-")), tree);
    const kendex = path.join(home, "kendex");
    const initial = { kind: "read", technical: "off", style: "concise" };
    fs.writeFileSync(kendex, `#!${process.execPath}
const assert = require("node:assert/strict");
const args = process.argv.slice(2);
const [project, settings, set, key, value, flag, target] = args;
assert.deepEqual(args, ["project", "settings", "set", key, value, "--project-path", process.cwd()]);
assert.equal(process.env.COMMUNICATION_TECHNICAL, undefined);
assert.equal(process.env.OPENAI_API_KEY, undefined);
if (key === "COMMUNICATION_TECHNICAL" && value === "on") {
    console.log(JSON.stringify({ key, written: value, read: { value: "on", layer: "root-settings" } }));
} else if (key === "JARVIS_STYLE" && value === "fun") {
    console.log(JSON.stringify({ key, written: value, read: { value: "friendly", layer: "private-file" } }));
} else {
    console.error("Error: settings-set: refused=unread key=" + key + "; private detail must never reach VGS");
    process.exitCode = 1;
}
`, { mode: 0o700 });
    const t = owner(logic, Child.run, kendex);
    t.replies.select(home);
    await until(() => t.published.length === 2, "the home is read before editing");
    assert.deepEqual(t.published.at(-1), [home, initial]);
    const rows = [
        ["technical", "on", { ...initial, technical: "on" }, { kind: "saved", key: "technical", written: "on", value: "on", layer: "root-settings" }],
        ["style", "fun", { ...initial, technical: "on", style: "friendly" }, { kind: "saved", key: "style", written: "fun", value: "friendly", layer: "private-file" }],
        ["technical", "off", { ...initial, technical: "on", style: "friendly" }, { kind: "refused", key: "technical", cause: "unread" }]
    ];
    for (const [key, value, reading, outcome] of rows) {
        const before = t.published.at(-1)[1];
        const count = t.published.length;
        t.replies.set(key, value);
        assert.deepEqual(t.published.at(-1), [home, before, { kind: "saving", key }]);
        await until(() => t.published.length === count + 2, "the settings command answers");
        assert.deepEqual(t.published.at(-1), [home, reading, outcome]);
        assert.deepEqual(t.replies.current(), { technical: reading.technical, style: reading.style });
    }
    await t.replies.close();
}

// The owner's lifetime over a fake run: [home] a home with the package's
// reader planted, never run.
async function lifetime(logic) {
    const base = fs.mkdtempSync(path.join(process.env.HOME, "life-"));
    const plant = name => {
        const folder = path.join(base, name);
        fs.mkdirSync(path.join(folder, ".agents/skills/jarvis/scripts/lib"), { recursive: true });
        fs.writeFileSync(path.join(folder, ".agents/skills/jarvis/scripts/lib/jarvis-env.sh"), "exit 0\n");
        return folder;
    };
    const first = plant("first"), second = plant("second"), bare = path.join(base, "bare");
    fs.mkdirSync(bare);
    const calls = [];
    const t = owner(logic, (fileName, argv, options) => new Promise(resolve => calls.push({ file: fileName, argv, options, resolve })));
    t.replies.select(first);
    assert.equal(calls.length, 1, "a selection reads its home");
    assert.deepEqual([calls[0].file, ...calls[0].argv], ["setpriv", "--pdeathsig", "KILL", "--", "bash",
        path.join(first, ".agents/skills/jarvis/scripts/lib/jarvis-env.sh"), "config", first], "the package's own reader, by argv");
    assert.equal(calls[0].options.cwd, first, "the read runs in the home");
    assert.deepEqual(Object.keys(calls[0].options.env).filter(key => ["COMMUNICATION_TECHNICAL", "JARVIS_STYLE", "OPENAI_API_KEY"].includes(key)), [],
        "no inherited choice or credential reaches the read");
    t.replies.request();
    assert.equal(calls.length, 1, "a request while the home is read starts no second read");
    t.replies.select(second);
    assert.equal(calls[0].options.signal.aborted, true, "a new selection ends the old read");
    calls[0].resolve(exited(0, config({ COMMUNICATION_TECHNICAL: "on", JARVIS_STYLE: "fun" })));
    await settle();
    assert.equal(t.published.some(([home, reading]) => home === first && reading.kind === "read"), false, "a late result for an old home is dropped");
    calls[1].resolve(exited(0, config({ COMMUNICATION_TECHNICAL: "on", JARVIS_STYLE: "concise" })));
    await settle();
    assert.deepEqual(t.published.at(-1), [second, { kind: "read", technical: "on", style: "concise" }], "the selected home's reading");
    t.replies.request();
    assert.equal(t.published.at(-1)[1].kind, "read", "a read again keeps the last reading while it runs");
    calls[2].resolve(exited(1, ""));
    await settle();
    t.replies.request();
    calls[3].resolve(exited(1, ""));
    await settle();
    assert.deepEqual(t.logs, ["jarvis: replies=unread cause=exit=1"], "a home that turns unread logs once, not at each read again");
    t.replies.select(bare);
    assert.equal(calls.length, 4, "a home without the reader runs nothing");
    assert.deepEqual(t.published.at(-1), [bare, { kind: "unread" }], "a home without the reader is unread");
    assert.equal(t.logs.at(-1), "jarvis: replies=unread cause=reader=absent", "its cause is logged");
    t.replies.select(null);
    assert.deepEqual(t.published.at(-1), [null, { kind: "none" }], "no home reads none");
    assert.equal(t.replies.current(), null, "no home, no choices");
    t.replies.select(first);
    t.replies.close();
    assert.equal(calls.at(-1).options.signal.aborted, true, "close ends the running read");
    const count = t.published.length;
    calls.at(-1).resolve(exited(0, config({ COMMUNICATION_TECHNICAL: "on", JARVIS_STYLE: "fun" })));
    await settle();
    assert.equal(t.published.length, count, "a closed owner publishes no late reading");
}

async function writeLifetime(logic) {
    const first = jarvisHome(fs.mkdtempSync(path.join(process.env.HOME, "first-")), tree);
    const second = jarvisHome(fs.mkdtempSync(path.join(process.env.HOME, "second-")), tree);
    const calls = [];
    const t = owner(logic, (file, argv, options) => new Promise(resolve => calls.push({ options, resolve })), "/standin/kendex");
    const reading = exited(0, config({ COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "concise" }));
    const saved = exited(0, JSON.stringify({ key: "JARVIS_STYLE", written: "fun", read: { value: "fun", layer: "root-settings" } }));
    t.replies.select(first);
    calls[0].resolve(reading);
    await settle();
    t.replies.request();
    t.replies.set("style", "fun");
    assert.equal(calls[1].options.signal.aborted, true, "the old read cannot overwrite a write");
    calls[1].resolve(reading);
    await settle();
    assert.deepEqual(t.published.at(-1)[2], { kind: "saving", key: "style" }, "a late read cannot clear the pending result");
    t.replies.set("technical", "on");
    t.replies.request();
    assert.equal(calls.length, 3, "reads and writes cannot overlap a write");
    t.replies.select(second);
    assert.equal(calls[2].options.signal.aborted, true, "a new home cancels the old write");
    calls[2].resolve(saved);
    await settle();
    assert.deepEqual(t.published.at(-1), [second, { kind: "reading" }], "the old write's result never reaches either home");
    calls[3].resolve(reading);
    await settle();
    t.replies.set("style", "fun");
    const closed = t.replies.close();
    assert.equal(calls[4].options.signal.aborted, true, "closing cancels the write");
    const count = t.published.length;
    calls[4].resolve(saved);
    await closed;
    assert.equal(t.published.length, count, "closing reaps the writer without publishing");
}

async function failedWrites(logic) {
    const home = jarvisHome(fs.mkdtempSync(path.join(process.env.HOME, "write failure-")), tree);
    const reading = { kind: "read", technical: "off", style: "concise" };
    const configAnswer = exited(0, config({ COMMUNICATION_TECHNICAL: "off", JARVIS_STYLE: "concise" }));
    const detail = "private diagnostic";
    const unsupported = "error: unexpected argument 'set' found";
    let result;
    const t = owner(logic, (_file, argv) => Promise.resolve(argv[3] === "bash" ? configAnswer : result), "/standin/kendex");
    t.replies.select(home);
    await settle();

    for (const [child, cause] of [
        [{ kind: "stopped", reason: "timeout", stdout: detail, stderr: detail }, "timeout"],
        [{ kind: "stopped", reason: "output-limit", stdout: detail, stderr: detail }, "output-limit"],
        [{ kind: "exited", code: null, signal: "SIGTERM", stdout: detail, stderr: detail }, "interrupted"],
        [exited(2, "", unsupported + "\n\nUsage: kendex project settings\n"), "unsupported"],
        [exited(3, "", unsupported), "unknown"],
        [exited(2, "", detail), "unknown"]
    ]) {
        result = child;
        t.replies.set("style", "fun");
        await settle();
        assert.deepEqual(t.published.at(-1), [home, reading, { kind: "refused", key: "style", cause }]);
        assert.deepEqual(t.replies.current(), { technical: "off", style: "concise" });
    }
    await t.replies.close();
}

world(async () => {
    readings(Replies);
    await lifetime(Replies);
    await packageAnswers(Replies);
    await packageWrites(Replies);
    await writeLifetime(Replies);
    await failedWrites(Replies);
    let controls = 0;
    const fails = async check => {
        await mutant(file, check.name, check.needle, check.replacement, logic => check.run(logic));
        controls++;
    };
    await fails({ name: "value-unjudged", needle: 'return accept(reading) ? reading : { kind: "unread", cause: "value" };', replacement: "return reading;", run: readings });
    await fails({ name: "late-result", needle: "if (closed || own.selection !== selection || own.controller.signal.aborted) return;",
        replacement: "if (closed) return;", run: lifetime });
    await fails({ name: "inherited-choice", needle: 'const env = { LANG: "C.UTF-8", ...extraEnv };', replacement: 'const env = { ...environment, LANG: "C.UTF-8", ...extraEnv };', run: packageAnswers });
    await fails({ name: "read-back-discarded", needle: "[key]: answer.value", replacement: "[key]: answer.written", run: packageWrites });
    await fails({ name: "unread-logged-each-read", needle: ' && (last === null || last.kind !== "unread")', replacement: "", run: lifetime });
    await fails({ name: "read-once", needle: "        request() { read(); },\n", replacement: "        request() {},\n", run: packageAnswers });
    console.log("jarvis-replies: readings=" + READINGS.length + " controls=" + controls);
});
