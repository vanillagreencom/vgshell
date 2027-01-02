#!/usr/bin/env node
// The package CLI through the production child owner; no provider or desktop.
"use strict";
const assert = require("node:assert/strict"), fs = require("node:fs"), os = require("node:os"), path = require("node:path"), cp = require("node:child_process");
const { once } = require("node:events");
const { load, closure } = require("../bin/lib/qml-library.js");
const tree = path.resolve(__dirname, "..");
require("../shell/plugins/vgs.jarvis/backend/Core.js").use(tree);
const Protocol = load(path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js"));
const OwnerAsks = require("../shell/plugins/vgs.jarvis/backend/OwnerAsks.js");
const Child = require("../shell/plugins/vgs.jarvis/backend/Child.js");
const vm = require("node:vm");
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const core = load(path.join(tree, "shell/Core/PluginLogic.js"), { "qs.Commons 1.0": { PageReference } });
const publicationFile = path.join(tree, "shell/plugins/vgs.jarvis/StatusPublication.js");
const publication = load(publicationFile);
const manifest = JSON.parse(fs.readFileSync(path.join(tree, "shell/plugins/vgs.jarvis/manifest.json"), "utf8"));
const DesktopLaunch = load(path.join(tree, "shell/Commons/DesktopLaunch.js"));
const wired = fields => Protocol.accept(JSON.stringify({ v: 1, gen: 0, revision: "a".repeat(64), ...fields }), "daemon");
const Conversation = load(path.join(tree, "shell/plugins/vgs.jarvis/Conversation.js"));
const serviceFile = path.join(tree, "shell/plugins/vgs.jarvis/Service.qml");
const serviceSource = fs.readFileSync(serviceFile, "utf8");
const Gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const plain = value => JSON.parse(JSON.stringify(value));
function statusWith(values = {}) {
    const status = { values: {}, isOk: core.statusReplyOk, set(key, value) {
        const result = core.statusWrite(manifest, this.values, key, value);
        if (result.ok) this.values = result.values;
        return result.ok ? "ok" : result.error;
    } };
    for (const [key, value] of Object.entries(values)) assert.equal(status.set(key, value), "ok");
    return status;
}
function service(source = serviceSource, values = {}, policy = publication) {
    const names = ["ownerAskOperation", "setOwnerAskOperation", "unconfirmOwnerAsk", "ownerAsksIntent", "publishOwnerAsks", "showOwnerTasks", "showTaskSection", "ownerTaskOf", "ownerTaskText", "openOwnerTask", "start", "ended", "refuseStart", "restartRefused", "broken", "publishEchoCancel", "publishMainReach"];
    const methods = names.map(name => {
        const match = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(match, "shipped Service method " + name); return match[0];
    }).join("\n");
    const sent = [], work = [], warnings = [], opened = [], status = statusWith(values);
    // The Qt Timer surface the copied methods call: start, stop and restart.
    const timer = { start() {}, stop() {}, restart() {} };
    const root = { shell: { status, settings: { home: "" }, manifest: { ...manifest, __revision: "a".repeat(64) },
            compositor: { releaseCaptureRules() {} },
            run: { detached(argv) { opened.push(plain(argv)); return "ok"; } } },
        ownerTasks: policy.tasksEmpty(), taskSection: "open",
        selectedHome: "", lifetime: { kind: "ready" }, cause: "", locked: false, roleReading: null,
        voiceProvider: "local", echoCancel: null,
        child: { running: true }, childSerial: 1, retries: 0, startRefusal: null, outputTail: "", errorTail: "",
        helloDeadline: timer, stopDeadline: timer, startWait: timer, retry: { ...timer },
        cancelDictation() {}, shellStatus() { return true; }, publishDaemon() {}, publishSetup() { return true; },
        publishInput() { return true; }, publishHomes() { return true; }, publish() { return true; },
        notice() {}, resolveHomePath() {},
        send(fields) { sent.push({ fields, operation: plain(status.values.ownerAskAnswer) }); }
    };
    Object.assign(root, vm.runInNewContext("(function() { with(root) { " + methods + "\nreturn {" + names.join(",") + "}; } })()", {
        root, Protocol, StatusPublication: policy, Conversation, Gate, DesktopLaunch,
        console: { warn: message => warnings.push(message) }
    }));
    // A QML binding reads its inputs again on each access.
    const silent = source.match(/^    readonly property bool daemonSilent: (.*)$/m);
    assert.ok(silent, "shipped Service binding daemonSilent");
    Object.defineProperty(root, "daemonSilent", { get: vm.runInNewContext("(function() { with(root) { return " + silent[1] + "; } })", { root }) });
    function callback(name) {
        const match = source.match(new RegExp("^    " + name + ": \\{\\n([\\s\\S]*?)^    \\}", "m"));
        assert.ok(match, "shipped Service callback " + name);
        return vm.runInNewContext("(function() { with(root) { " + match[1] + " } })", { root, StatusPublication: policy });
    }
    return { root, status, sent, work, warnings, opened, homeChanged: callback("onSelectedHomeChanged"), destroyed: callback("Component.onDestruction"),
        admit: request => root.ownerAsksIntent("owner-ask-action", JSON.stringify(request)),
        // The daemon's three messages, each through the shipped wire judge.
        hear: snapshot => root.publishOwnerAsks(wired({ type: "owner-asks", snapshot })),
        page: page => root.publishOwnerAsks(wired({ type: "owner-asks-page", ...page })),
        answer: result => root.publishOwnerAsks(wired({ type: "owner-ask-answer", result })) };
}
const fixture = path.join(__dirname, "fixtures/jarvis/owner-asks.js");
const root = fs.mkdtempSync(path.join(os.tmpdir(), "owner-asks-"));
const environment = { PATH: "/usr/bin:/bin", HOME: root, LANG: "C.UTF-8" };
function control(...args) {
    const result = cp.spawnSync(process.execPath, [fixture, ...args], { env: environment, encoding: "utf8" });
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim() === "" ? null : JSON.parse(result.stdout);
}
const commandAt = folder => path.join(folder, ".agents/skills/jarvis/scripts/jarvis-session");
function home(name, count) {
    const folder = path.join(root, name), command = commandAt(folder);
    control("--seed", folder, String(count));
    fs.mkdirSync(path.dirname(command), { recursive: true });
    fs.copyFileSync(fixture, command); fs.chmodSync(command, 0o700);
    return folder;
}
function failList(folder, code, stdout, stderr) {
    fs.writeFileSync(commandAt(folder), "#!/usr/bin/env node\n"
        + `process.stdout.write(${JSON.stringify(stdout)});\n`
        + `process.stderr.write(${JSON.stringify(stderr)});\n`
        + `process.exitCode = ${code};\n`);
}
// Timers keep their period; scheduled() resolves at the next set, so a test
// awaits the read that schedules it rather than a sleep.
function clock() {
    let serial = 0;
    const timers = new Map(), waiters = [];
    return { timers, now: () => Date.now(),
        set(fn, ms) { timers.set(++serial, { fn, ms }); for (const resolve of waiters.splice(0)) resolve({ id: serial, ms }); return serial; },
        clear(id) { timers.delete(id); },
        scheduled: () => new Promise(resolve => waiters.push(resolve)),
        pending() { assert.equal(timers.size, 1, "one periodic read is pending"); return timers.values().next().value.ms; },
        fire() { const [id, entry] = timers.entries().next().value; timers.delete(id); entry.fn(); } };
}
function client(extra = {}) {
    const snapshots = [], pages = [], answers = [], logs = [], time = clock();
    const owner = OwnerAsks.create({ Protocol, environment, log: s => logs.push(s), clock: time, ...extra,
        publish: s => { snapshots.push(s); if (extra.publish) extra.publish(s); },
        publishPage: page => { pages.push(page); if (extra.publishPage) extra.publishPage(page); },
        answer: s => { answers.push(s); if (extra.answer) extra.answer(s); } });
    return { owner, snapshots, pages, answers, logs, time, current: () => snapshots[snapshots.length - 1] };
}
// The production daemon owner and the shipped service methods, joined by
// the shipped wire judge: what the console and the bar read is `list` and
// `counts`.
function joined(run, extra = {}) {
    const h = service();
    const c = client({ publish: h.hear, publishPage: h.page, answer: h.answer, ...(run === undefined ? {} : { run }), ...extra });
    h.root.send = fields => {
        if (fields.intent === "owner-ask-action") h.work.push(c.owner.act(fields.request));
    };
    return { h, c, list: () => plain(h.status.values.ownerAsks), counts: () => plain(h.status.values.ownerAskCounts),
        ids: section => plain(h.status.values.ownerAsks.sections[section].rows.map(row => row.id)),
        row: (section, id) => plain(h.status.values.ownerAsks.sections[section].rows.find(row => row.id === id)) };
}
const listCalls = folder => fs.readFileSync(path.join(folder, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n").filter(Boolean)
    .map(JSON.parse).filter(call => call.argv[1] === "list");

// Compare the actual watch target with the installed package, including
// the canonical path through a linked parent that Home.hold accepts.
function packageDirectory(folder, env) {
    const result = cp.spawnSync("python3", ["-B", "-c", `
from pathlib import Path
import sys
sys.path.insert(0, sys.argv[1])
from home import home_state
print(home_state(Path(sys.argv[2]).resolve(strict=True)))
`, path.join(tree, ".agents/skills/jarvis/scripts/lib"), folder], { env, encoding: "utf8" });
    assert.deepEqual([result.status, result.stderr], [0, ""]);
    return result.stdout.trim();
}

// watch.py publishes one opaque revision by replacing the record.
function replaceRecord(directory, revision, at = 1234567890) {
    const record = path.join(directory, "owner-asks.changed");
    fs.writeFileSync(record + ".next", `at=${at} revision=${revision}\n`);
    fs.renameSync(record + ".next", record);
}

async function awaitProgress(done) {
    let timeout;
    try {
        const hung = new Promise((_, reject) => {
            timeout = setTimeout(() => reject(new Error("owner task operation hung")), 60000);
        });
        await Promise.race([done, hung]);
    } finally {
        clearTimeout(timeout);
    }
}

// harness.sh cpu_some_us and host_cpu_some_us count microseconds in
// which at least one runnable task waited for a CPU. Missing PSI is
// unmeasured. The three-second target is evidence only.
function pressure() {
    function read(file, pattern) {
        try { return pattern.exec(fs.readFileSync(file, "utf8"))?.[1]; }
        catch { return undefined; }
    }
    const group = read("/proc/self/cgroup", /^0::(\/.*)$/m);
    const total = file => Number(read(file, /^some .*\btotal=(\d+)$/m));
    return {
        world: group === undefined ? NaN : total(path.join("/sys/fs/cgroup", group, "cpu.pressure")),
        host: total("/proc/pressure/cpu"),
        load: read("/proc/loadavg", /^(\S+)/) ?? "unmeasured"
    };
}

function reportLatency(start, before) {
    const ms = performance.now() - start;
    const after = pressure();
    const percent = key => {
        const waited = after[key] - before[key];
        return waited >= 0 && ms > 0 ? (waited / ms / 10).toFixed(1) : "unmeasured";
    };
    console.log(`owner-tasks resolution_ms=${ms.toFixed(1)} target_ms=3000 cpu_some_pct=${percent("world")} host_cpu_some_pct=${percent("host")} load=${after.load}`);
}

// A resolution on the package side must reach both status values without
// advancing the periodic clock. The timer-only control holds the old
// status until that clock fires.
async function resolution(folder, env, timerOnly) {
    const directory = packageDirectory(folder, env);
    fs.mkdirSync(directory, { recursive: true });
    const handles = [];
    const j = joined(undefined, { environment: env, watch(target, options, callback) {
        assert.equal(target, directory);
        if (timerOnly) throw Object.assign(new Error("watch unavailable"), { code: "ENOSPC" });
        const handle = fs.watch(target, options, callback);
        handles.push(handle);
        return handle;
    } });
    try {
        j.c.owner.setConsole(true);
        await j.c.owner.setHome(folder);
        assert.equal(j.c.time.pending(), 60000);
        assert.equal(handles.length, timerOnly ? 0 : 1);
        assert.equal(fs.existsSync(path.join(directory, "owner-asks.changed")), false);
        for (const [index, id] of ["jarvis-briefing", "tracker-design"].entries()) {
            assert.ok(j.ids("open").includes(id));
            assert.equal(j.counts().open, 3 - index);
            const done = j.c.time.scheduled();
            const resolved = () => assert.deepEqual([j.ids("open").includes(id), j.counts().open], [false, 2 - index]);
            const before = pressure();
            const start = performance.now();
            control("--verify", folder, id);
            replaceRecord(directory, index);
            if (timerOnly) {
                assert.equal(listCalls(folder).length, index + 1);
                assert.deepEqual([j.ids("open").includes(id), j.counts().open], [true, 3 - index]);
                assert.throws(resolved, assert.AssertionError, "timer-only control must miss the resolution");
                j.c.time.fire();
            }
            await awaitProgress(done);
            resolved();
            if (!timerOnly) reportLatency(start, before);
            assert.equal(listCalls(folder).length, index + 2);
            assert.equal(j.c.time.pending(), 60000);
        }
        assert.equal(handles.length, timerOnly ? 0 : 1);
        assert.deepEqual(j.c.logs, []);
    } finally {
        const closed = handles.map(handle => once(handle, "close"));
        await j.c.owner.close();
        await awaitProgress(Promise.all(closed));
        assert.equal(j.c.time.timers.size, 0);
    }
}

async function watchLifecycle() {
    const folder = home("watch-lifetime", 3), other = home("watch-other", 3);
    const directory = packageDirectory(folder, environment);
    const handles = [], callbacks = [];
    let entered, release, reads = 0;
    const held = new Promise(resolve => { entered = resolve; });
    const c = client({
        watch(target, options, callback) {
            const handle = fs.watch(target, options, callback);
            handles.push(handle);
            callbacks.push(callback);
            return handle;
        },
        async run(...args) {
            reads++;
            const result = await Child.run(...args);
            if (reads === 2) await new Promise(resolve => { release = resolve; entered(); });
            return result;
        }
    });
    try {
        await c.owner.setHome(folder);
        assert.deepEqual([handles.length, c.logs, c.time.pending()], [0, [], 300000]);
        fs.mkdirSync(directory, { recursive: true });
        const read = c.time.scheduled();
        c.time.fire();
        assert.equal(handles.length, 1, "the timed read attaches before the child starts");
        await awaitProgress(held);
        const changed = callbacks[0];
        // Hold the first page across a burst. Drive the same real watch
        // callback with a missing filename and a duplicate notification.
        for (const revision of ["a", "b", "c"]) {
            replaceRecord(directory, revision);
            changed("rename", "owner-asks.json");
            changed("rename", null);
            changed("rename", "owner-asks.changed");
        }
        assert.equal(reads, 2);
        release();
        await awaitProgress(read);
        assert.equal(reads, 3, "one follow-up read covers the burst");
        assert.equal(handles.length, 1);
        replaceRecord(directory, "c", 1234567891);
        changed("rename", "owner-asks.changed");
        changed("change", null);
        assert.equal(reads, 3);
        const removed = once(handles[0], "close");
        fs.unlinkSync(path.join(directory, "owner-asks.changed"));
        fs.rmdirSync(directory);
        await awaitProgress(removed);
        assert.equal(c.time.pending(), 300000);
        fs.mkdirSync(directory);
        const retry = c.time.scheduled();
        c.time.fire();
        await awaitProgress(retry);
        assert.equal(handles.length, 2);
        fs.mkdirSync(packageDirectory(other, environment), { recursive: true });
        const switched = once(handles[1], "close");
        await c.owner.setHome(other);
        await awaitProgress(switched);
        assert.equal(handles.length, 3);
        replaceRecord(directory, "old");
        callbacks[1]("rename", "owner-asks.changed");
        assert.equal(reads, 5, "a late event cannot read the new home");
        assert.deepEqual(c.logs, []);
        const closed = once(handles[2], "close");
        await c.owner.close();
        await awaitProgress(closed);
        replaceRecord(packageDirectory(other, environment), "late");
        callbacks[2]("rename", "owner-asks.changed");
        assert.equal(reads, 5, "shutdown discards an already queued event");
    } finally {
        release?.();
        await c.owner.close();
    }
}

(async () => {
    const linked = path.join(root, "linked-parent");
    fs.symlinkSync(root, linked);
    for (const [folder, env] of [
        [home("watch-plain", 3), environment],
        [path.join(linked, path.basename(home("watch-linked", 3))), environment],
        [home("watch-xdg", 3), { ...environment, XDG_STATE_HOME: path.join(root, "xdg-state") }]
    ]) await resolution(folder, env, false);
    await resolution(home("watch-timer-only", 3), environment, true);
    await watchLifecycle();
    // The partial page captured in KEN-6325.
    const partialPage = { v: 1, homeId: "home-id", revision: "example-revision", observedAt: "2026-12-05T10:49:17+00:00",
        activeCount: 0, snoozedCount: 0, rows: [], nextCursor: null, complete: true,
        unread: ["ssh:vg-control · project-list · registration-unreadable unreadable"] };
    assert.deepEqual(plain(Protocol.ownerAsksPage(partialPage, "active", null)), partialPage);
    const summaries = [...Array(8).fill("🦉".repeat(160)), "1 more unread destinations"];
    assert.deepEqual(plain(Protocol.ownerAsksPage({ ...partialPage, unread: summaries }, "active", null)).unread, summaries);
    for (const malformed of [[], [3], ["🦉".repeat(161)], Array(10).fill("Unavailable source")])
        assert.throws(() => Protocol.ownerAsksPage({ ...partialPage, unread: malformed }, "active", null), /protocol=owner-asks-unread$/);
    assert.throws(() => Protocol.ownerAsksPage({ ...partialPage, unknown: true }, "active", null), /protocol=shape-owner-asks-page$/);

    // One package row, and what VGS holds of it.
    const offered = { allowed: true, reason: "" };
    const packageRow = { id: "one", revision: "r1", kind: "jarvis-ask", what: "Choose one.", askedBy: { id: "overseer", name: "vgs overseer" },
        askedAt: "2026-12-05T10:49:17.990240+00:00", link: null, threadRef: "thread:one", state: "open", snoozedUntil: null,
        actions: { reply: offered, done: offered, later: offered } };
    const heldRow = { id: "one", revision: "r1", kind: "jarvis-ask", askType: "decision", title: "", what: "Choose one.", summary: "",
        asker: "vgs overseer", askedAt: packageRow.askedAt, state: "open", until: null, statusText: "", links: [], answer: null, actions: packageRow.actions };
    const pageOf = (row, view = "active") => ({ v: 1, homeId: "home", revision: "r1", observedAt: "2026-12-05T10:49:17Z",
        activeCount: view === "active" ? 1 : 0, snoozedCount: view === "snoozed" ? 1 : 0, rows: [row], nextCursor: null, complete: true });
    const readRow = (row, view) => plain(Protocol.ownerAsksPage(pageOf(row, view), view ?? "active", null).rows[0]);
    const place = { label: "Slack thread", url: "https://example.slack.com/archives/C0/p1" };
    const given = { text: "Use A.", at: "2026-12-05T11:00:00Z" };
    const { actions: _a, snoozedUntil: _s, threadRef: _t, ...answeredFields } = packageRow;
    // VGS-3028: one answered task with tabs in both texts hid the whole page.
    for (const [view, fields, held] of [
        ["answered", { state: "answered", answer: { ...given, channel: "slack" } }, { actions: null }],
        ["active", {}, {}],
        ["snoozed", { state: "snoozed", snoozedUntil: given.at }, { until: given.at }]
    ]) {
        const plainRow = { ...packageRow, ...fields };
        const marked = { ...plainRow, id: "two", what: "A\tB\nC", summary: "D\tE\nF", title: "A\u0000B",
            askedBy: { ...plainRow.askedBy, name: "A\u0085B" }, statusText: "A\rB",
            links: [{ ...place, kind: "slack", label: "A\u007fB" }, { ...place, kind: "linear", label: "A\tB" }] };
        const page = { ...pageOf(plainRow, view), rows: [plainRow, marked],
            activeCount: view === "active" ? 2 : 0, snoozedCount: view === "snoozed" ? 2 : 0 };
        const rows = Protocol.ownerAsksPage(page, view, null).rows;
        const expected = { ...heldRow, ...held, state: plainRow.state, answer: plainRow.answer ?? null };
        assert.deepEqual(plain(wired({ type: "owner-asks-page", view, first: true, rows }).rows),
            [expected, { ...expected, id: "two", what: "A B\nC", summary: "D E\nF", title: "A B",
                asker: "A B", statusText: "A B", links: [{ ...place, kind: "slack", label: "A B" },
                    { ...place, kind: "linear", label: "A B" }] }], view);
    }
    for (const [name, row, view, change] of [
        ["a plain row", {}, "active", {}],
        ["metadata VGS does not read", { futureField: { label: "Later" } }, "active", {}],
        ["an older package's one link has no kind", { link: { ...place, label: "Slack\tthread" } }, "active", { links: [{ kind: "other", ...place }] }],
        ["each place keeps its kind", { link: place, links: [{ kind: "slack", ...place }, { kind: "linear", ...place }] }, "active",
            { links: [{ kind: "slack", ...place }, { kind: "linear", ...place }] }],
        ["the issue's title and text", { title: "Choose one.", summary: "Choose one.", askType: "task" }, "active",
            { title: "Choose one.", summary: "Choose one.", askType: "task" }],
        ["the owner's answer", { state: "checking", answer: given }, "active", { state: "checking", answer: { ...given, channel: "" } }],
        ["a tab the owner typed", { state: "checking", answer: { ...given, text: "A\tor\r\nB" } }, "active",
            { state: "checking", answer: { ...given, text: "A or \nB", channel: "" } }],
        ["a snoozed row", { state: "snoozed", snoozedUntil: given.at }, "snoozed", { state: "snoozed", until: given.at }]
    ]) assert.deepEqual(readRow({ ...packageRow, ...row }, view), { ...heldRow, ...change }, name);
    assert.deepEqual(readRow({ ...answeredFields, state: "answered", answer: { ...given, channel: "slack" } }, "answered"),
        { ...heldRow, state: "answered", answer: { ...given, channel: "slack" }, actions: null }, "an answered row offers nothing");
    for (const [name, row, view, reason] of [
        ["no id", { id: "" }, "active", "owner-ask-row"],
        ["a file link", { links: [{ kind: "other", label: "File", url: "file:///private" }] }, "active", "owner-ask-link"],
        ["an unknown place", { links: [{ kind: "mail", ...place }] }, "active", "owner-ask-link"],
        ["a refusal with no reason", { actions: { ...packageRow.actions, done: { allowed: false, reason: "" } } }, "active", "owner-ask-offer"],
        ["an unknown type", { askType: "question" }, "active", "owner-ask-row"],
        ["a snoozed row among the active", { state: "snoozed", snoozedUntil: given.at }, "active", "owner-ask-row"],
        ["an answered row with no answer", { state: "answered" }, "answered", "owner-ask-reply"],
        ["empty text", { what: "" }, "active", "owner-ask-row"],
        ["a non-string summary", { summary: null }, "active", "owner-ask-row"],
        ["a tab in the link target", { links: [{ kind: "slack", ...place, url: place.url + "\t" }] }, "active", "owner-ask-link"]
    ]) assert.throws(() => readRow({ ...packageRow, ...row }, view), new RegExp("protocol=" + reason + "$"), name);
    assert.throws(() => Protocol.ownerAsksPage(pageOf({ ...packageRow, what: "W".repeat(16 * 1024) }), "active", null), /protocol=owner-asks-page$/,
        "a page past the package's own bound");

    // The package's text is repaired before it reaches the wire.
    for (const what of ["text\u0000", "text\t", "text\r\n", "text\u007f", "text\u0085"])
        assert.throws(() => wired({ type: "owner-asks-page", view: "active", first: true, rows: [{ ...heldRow, what }] }), /protocol=owner-ask-row$/);

    // The wire: each message from its one endpoint, its shape exact.
    const reply = { action: "reply", id: "one", requestId: "request-reply", expectedRevision: "r1", text: "One reply.", until: null };
    const readyRead = { kind: "ready", at: given.at, asked: false, revision: "r1", snoozedCount: 0, views: ["active"], older: false };
    // kendex#8353: both boundaries must keep a named partial reading whole.
    const unreadPlaces = ["the control computer", "the build computer"];
    const namedPage = { ...partialPage, unreadPlaces };
    const namedRead = { ...readyRead, unread: partialPage.unread, unreadPlaces };
    const checkPlaces = judge => assert.deepEqual(plain(judge.ownerAsksPage(namedPage, "active", null).unreadPlaces), unreadPlaces);
    checkPlaces(Protocol);
    for (const [read, value] of [
        [page => Protocol.ownerAsksPage(page, "active", null), partialPage],
        [snapshot => Protocol.ownerAsksSnapshot(snapshot), { ...readyRead, unread: partialPage.unread }]
    ]) {
        const { unread, ...whole } = value;
        assert.throws(() => read({ ...whole, unreadPlaces }), /protocol=shape-owner-asks-/);
        for (const places of [null, [], [null], [""], ["a", "a"], ["a\n"], ["a\u0085"], ["a\u2028"], ["🦉".repeat(65)], Array.from({ length: 10 }, (_, i) => String(i))])
            assert.throws(() => read({ ...value, unreadPlaces: places }), /protocol=owner-asks-unread$/);
        const names = ["🦉".repeat(64), "b", "c", "d", "e", "f", "g", "h", "i"];
        assert.deepEqual(plain(read({ ...value, unreadPlaces: names }).unreadPlaces), names);
    }
    for (const waitsOn of [null, "", "both", false]) {
        assert.throws(() => readRow({ ...packageRow, waitsOn }), /protocol=owner-ask-row$/);
        assert.throws(() => wired({ type: "owner-asks-page", view: "active", first: true, rows: [{ ...heldRow, waitsOn }] }), /protocol=owner-ask-row$/);
    }
    // Both tasks have an answer in Slack. The package alone says who acts
    // next, even when an older reader would put both in Open.
    const slackRows = ["asker", "owner"].map(waitsOn => ({ ...packageRow, id: waitsOn, waitsOn, answer: { ...given, channel: "slack" } }));
    const slackPage = { ...pageOf(packageRow), rows: slackRows, activeCount: 2 };
    function checkSlack(judge) {
        const h = service();
        const rows = judge.ownerAsksPage(slackPage, "active", null).rows;
        h.page({ view: "active", first: true, rows });
        h.hear(readyRead);
        const { open, answered } = h.status.values.ownerAsks.sections;
        assert.deepEqual(plain([open.rows.map(row => row.id), answered.rows.map(row => row.id)]), [["owner"], ["asker"]]);
    }
    checkSlack(Protocol);
    for (const [direction, frame] of [
        ["shell", { type: "intent", intent: "owner-asks-refresh" }],
        ["shell", { type: "intent", intent: "owner-asks-section", section: "answered" }],
        ["shell", { type: "intent", intent: "owner-ask-action", request: reply }],
        ["daemon", { type: "owner-asks-page", view: "active", first: true, rows: [heldRow] }],
        ["daemon", { type: "owner-asks", snapshot: readyRead }],
        ["daemon", { type: "owner-asks", snapshot: namedRead }],
        ["daemon", { type: "owner-asks", snapshot: { kind: "kept", at: given.at, asked: false, views: ["active", "snoozed"] } }],
        ["daemon", { type: "owner-asks", snapshot: { kind: "unavailable", reason: "failed", at: given.at, asked: true } }],
        ["daemon", { type: "owner-ask-answer", result: { v: 1, requestId: "one", kind: "unknown", state: null, cause: "The action was not confirmed." } }],
        ["daemon", { type: "owner-ask-answer", result: { v: 1, requestId: "one", kind: "not-sent", state: null, cause: "The session is locked." } }]
    ]) {
        const line = JSON.stringify({ v: 1, gen: 0, revision: "a".repeat(64), ...frame });
        Protocol.accept(line, direction);
        assert.throws(() => Protocol.accept(line, direction === "shell" ? "daemon" : "shell"), "the other endpoint cannot produce this message");
        assert.throws(() => Protocol.accept(JSON.stringify({ ...JSON.parse(line), extra: true }), direction), "wire shape stays exact");
    }
    for (const views of [[], ["answered"], ["active", "active"], ["active", "other"]]) {
        assert.throws(() => Protocol.ownerAsksSnapshot({ ...readyRead, views }), /protocol=owner-asks-ready$/);
        assert.throws(() => Protocol.ownerAsksSnapshot({ kind: "kept", at: given.at, asked: false, views }), /protocol=owner-asks-kept$/);
    }
    assert.throws(() => Protocol.ownerAskAnswer({ v: 1, requestId: "public", kind: "unknown", state: null, cause: "Not confirmed." }, "done"),
        "unknown is local transport state, never a fabricated public package acknowledgement");

    // Every page of a view arrives as one list. Seven tasks are three pages.
    const folder = home("first", 7), j = joined();
    await j.c.owner.setHome(folder);
    assert.deepEqual(j.c.snapshots.map(s => s.kind), ["reading", "ready"]);
    assert.deepEqual(j.c.pages.map(page => [page.view, page.first, page.rows.length]), [["active", true, 3], ["active", false, 3], ["active", false, 1]]);
    assert.deepEqual(j.ids("open"), ["jarvis-briefing", "tracker-design", "fleet-update", "ask-3", "ask-4", "ask-5", "ask-6"], "one list, in the package's order");
    assert.deepEqual(j.counts(), { open: 7, snoozed: 0 });
    // The console's sender line takes the package name verbatim (owner_asks.py asker).
    assert.deepEqual(j.list().sections.open.rows.slice(0, 3).map(row => row.asker), ["Jarvis", "kendex overseer", "vgs overseer"]);
    assert.equal(j.list().sections.answered.read, false, "Open reads no other section");
    assert.deepEqual(plain(j.row("open", "tracker-design").places), ["slack", "linear"]);
    assert.equal(j.row("open", "tracker-design").status, "Reply in the Slack thread with one of the offered options.");
    assert.deepEqual([j.row("open", "ask-3").status, plain(j.row("open", "ask-3").places)], ["", ["other"]]);
    // A timed read says nothing until it ends, and changes nothing the console reads.
    const before = JSON.stringify(j.h.status.values), told = j.c.snapshots.length;
    await j.c.owner.refresh(false);
    assert.deepEqual(j.c.snapshots.slice(told).map(s => s.kind), ["ready"]);
    assert.equal(JSON.stringify(j.h.status.values), before, "an unchanged timed read changes no published value");

    // The section on show is read as it opens, and with each timed read after.
    j.c.owner.setSection("answered");
    await j.c.time.scheduled();
    assert.deepEqual(j.ids("answered"), ["closed-slack", "closed-console"]);
    assert.equal(j.list().sections.answered.read, true);
    assert.deepEqual(j.row("answered", "closed-slack").answer.channel, "slack");
    assert.equal(j.row("answered", "closed-slack").actions, null);
    // An answer from Slack: the asker has not closed the task, so it stays
    // in Open with the answer, and once only.
    control("--answer", folder, "ask-3", "Go on.");
    await j.c.owner.refresh(false);
    assert.equal(j.row("open", "ask-3").answer.text, "Go on.");
    assert.equal(j.ids("answered").includes("ask-3"), false, "an id in two views shows once");

    // An accepted reply moves the task before any read, by the receipt alone.
    const request = (action, id, text = "") => ({ action, id, requestId: "request-" + action + "-" + id,
        expectedRevision: j.row("open", id).revision, text, until: action === "later" ? new Date(Date.now() + 86400000).toISOString() : null });
    const seen = [];
    const publishAnswer = j.h.root.publishOwnerAsks;
    j.h.root.publishOwnerAsks = message => {
        const kept = publishAnswer(message);
        if (message.type === "owner-ask-answer") seen.push([j.ids("open"), j.ids("answered"), j.counts()]);
        return kept;
    };
    const sentReply = request("reply", "jarvis-briefing", "Keep this in the original thread.\nOwner answer.");
    assert.equal(j.h.admit(sentReply), "ok");
    await j.h.work.at(-1);
    j.h.root.publishOwnerAsks = publishAnswer;
    assert.equal(seen[0][0].includes("jarvis-briefing"), false);
    assert.equal(seen[0][1][0], "jarvis-briefing", "the newest answer stands first");
    assert.deepEqual(seen[0][2], { open: 6, snoozed: 0 });
    assert.equal(j.row("answered", "jarvis-briefing").answer.text, sentReply.text, "the next read confirms it");
    assert.equal(j.row("answered", "jarvis-briefing").actions.reply, "", "a task its asker has not closed still takes a reply");
    const sentCall = fs.readFileSync(path.join(folder, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n").map(JSON.parse).find(call => call.argv[1] === "reply");
    assert.equal(sentCall.input.text, sentReply.text);
    assert.equal(sentCall.argv.includes(sentReply.text), false, "owner text travels only through stdin");
    // A task with an instruction line keeps asking for the owner, answered or not.
    assert.equal(j.h.admit(request("reply", "tracker-design", "A")), "ok");
    await j.h.work.at(-1);
    assert.equal(j.row("open", "tracker-design").answer.text, "A");
    assert.equal(j.ids("answered").includes("tracker-design"), false);
    assert.equal(j.h.admit(request("later", "ask-4")), "ok");
    await j.h.work.at(-1);
    assert.deepEqual(j.counts(), { open: 5, snoozed: 1 });
    j.c.owner.setSection("snoozed");
    await j.c.time.scheduled();
    assert.deepEqual(j.ids("snoozed"), ["ask-4"]);
    assert.notEqual(j.row("snoozed", "ask-4").until, null);
    // Its snooze ends while Open is on show: the older snoozed view goes.
    j.c.owner.setSection("open");
    const stateFile = path.join(folder, ".owner-asks-fixture.json"), planted = JSON.parse(fs.readFileSync(stateFile, "utf8"));
    Object.assign(planted.rows.find(row => row.id === "ask-4"), { state: "open", snoozedUntil: null });
    planted.revision++;
    fs.writeFileSync(stateFile, JSON.stringify(planted));
    await j.c.owner.refresh(false);
    assert.equal(j.ids("open").includes("ask-4"), true, "a task that needs the owner never hides under an older snooze");
    assert.deepEqual(j.ids("snoozed"), []);
    control("--verify", folder, "ask-5");
    await j.c.owner.refresh();
    assert.equal(j.ids("open").includes("ask-5"), false, "the asker alone closes a task");

    // A view of an older revision neither hides a task nor lends it an
    // answer: each section shows only what its own walk read.
    {
        const target = home("revisions", 3), v = joined();
        const open = async section => { const read = v.c.time.scheduled(); v.c.owner.setSection(section); if (section === "open") return v.c.owner.refresh(false); await read; };
        const held = section => [v.list().sections[section].read, v.ids(section), v.list().sections[section].hidden];
        const snooze = async id => {
            assert.equal(v.h.admit({ action: "later", id, requestId: "snooze-" + id, expectedRevision: v.row("open", id).revision, text: "",
                until: new Date(Date.now() + 86400000).toISOString() }), "ok");
            await v.h.work.at(-1);
        };
        await v.c.owner.setHome(target);
        // Answered in Slack, then snoozed: Answered opens with Snoozed unread.
        control("--answer", target, "fleet-update", "px13 is back.");
        await v.c.owner.refresh(false);
        await snooze("fleet-update");
        await open("answered");
        assert.deepEqual([held("answered"), held("snoozed"), v.counts().snoozed], [[true, ["closed-slack", "closed-console"], 0], [true, ["fleet-update"], 0], 1],
            "a snoozed task never stands in Answered");
        // Snoozed was read, and its asker closes the task afterwards.
        await open("snoozed");
        control("--verify", target, "fleet-update");
        await open("answered");
        assert.deepEqual([held("answered"), held("snoozed"), v.counts().snoozed], [[true, ["fleet-update", "closed-slack", "closed-console"], 0], [true, [], 0], 0],
            "an older snooze never hides an answer");
        // The same while Open is on show: the closed task is not on offer.
        await snooze("jarvis-briefing");
        await open("snoozed");
        const gone = v.row("snoozed", "jarvis-briefing");
        control("--verify", target, "jarvis-briefing");
        await open("open");
        assert.deepEqual([held("snoozed"), held("answered")], [[false, [], 0], [false, [], 0]], "a section waits for its own walk");
        assert.equal(v.h.root.ownerTaskText(JSON.stringify({ id: gone.id, revision: gone.revision })), "refused: owner-ask=changed");
        // The owner answers in Slack, and answers again there.
        control("--answer", target, "tracker-design", "A");
        await open("answered");
        assert.equal(v.row("open", "tracker-design").answer.text, "A");
        await open("open");
        control("--answer", target, "tracker-design", "B");
        await v.c.owner.refresh(false);
        assert.equal(v.row("open", "tracker-design").answer, null, "an older answer never stands under a newer task");
        await open("answered");
        assert.equal(v.row("open", "tracker-design").answer.text, "B");
        await v.c.owner.close();
    }

    // The console reads one whole text, and opens one place, by id and revision.
    const at = row => JSON.stringify({ id: row.id, revision: row.revision, place: 1 });
    const fleet = j.row("open", "fleet-update"), design = j.row("open", "tracker-design");
    assert.equal(fleet.text, "Restart px13 after its update");
    assert.equal(fleet.more, true);
    assert.equal(JSON.parse(j.h.root.ownerTaskText(at(fleet))).text,
        "Restart px13 after its update\n\nThe update waits for a restart. Save your work first.\n\nCompletion evidence: px13 answers after its restart.");
    assert.equal(j.h.root.openOwnerTask(at(design)), "ok");
    assert.deepEqual(j.h.opened, [["gio", "open", "https://linear.app/vanillagreen/issue/VGS-2185"]], "each place opens its own address");
    for (const [name, ask, answer] of [
        ["another revision", JSON.stringify({ id: fleet.id, revision: "older", place: 0 }), "refused: owner-ask=changed"],
        ["an unknown task", JSON.stringify({ id: "none", revision: fleet.revision, place: 0 }), "refused: owner-ask=changed"],
        ["no JSON", "fleet-update", "refused: owner-ask=json"], ["null", "null", "refused: owner-ask=changed"]
    ]) for (const call of ["ownerTaskText", "openOwnerTask"]) assert.equal(j.h.root[call](ask), answer, call + ": " + name);
    assert.equal(j.h.root.openOwnerTask(JSON.stringify({ id: design.id, revision: design.revision, place: 2 })), "refused: owner-ask=place");
    function lockedContract(source) {
        const h = service(source);
        h.root.ownerTasks = j.h.root.ownerTasks;
        h.root.locked = true;
        assert.equal(h.root.ownerTaskText(at(fleet)), "refused: owner-ask=locked");
        assert.equal(h.root.openOwnerTask(at(design)), "refused: owner-ask=locked");
        assert.deepEqual(h.opened, []);
    }
    lockedContract(serviceSource);
    const lockNeedle = 'if (locked) return { reply: "refused: owner-ask=locked", row: null };';
    assert.equal(serviceSource.split(lockNeedle).length, 2);
    assert.throws(() => lockedContract(serviceSource.replace(lockNeedle, "")), assert.AssertionError, "control: a locked session reads no task");

    // A list that was read once stays through a read that fails.
    const listed = j.ids("open");
    for (const mode of ["unavailable", "malformed"]) {
        control("--mode", folder, mode); await j.c.owner.refresh();
        assert.deepEqual([j.list().kind, j.list().trouble.kind, j.ids("open")], ["ready", "failed", listed], mode);
    }
    control("--mode", folder, "ready"); await j.c.owner.refresh();
    assert.equal(j.list().trouble, null);

    // The list changes during the walk: the walk starts once more, and what
    // it read before goes nowhere. A change in every walk keeps the old list,
    // and where there is none says that the tasks could not be read.
    const changedLog = "jarvis: owner-asks=list cause=changed";
    for (const [name, listed, changes, kinds, openCount, trouble, logs] of [
        ["one change", true, 1, ["reading", "ready"], 8, null, []],
        ["a change in each walk", true, Infinity, ["reading", "kept"], 7, null, [changedLog]],
        ["a change in each walk of the first read", false, Infinity, ["reading", "kept", "reading", "kept"], 0, "failed", [changedLog]]
    ]) {
        const target = home("changing-" + changes + "-" + listed, 7);
        let left = 0;
        const walk = joined((file, argv, options) => {
            if (argv.includes("--cursor") && left > 0) {
                left--;
                const file = path.join(target, ".owner-asks-fixture.json"), state = JSON.parse(fs.readFileSync(file, "utf8"));
                state.revision++;
                state.rows.push({ ...state.rows[0], id: "new-" + state.revision, what: "New " + state.revision });
                fs.writeFileSync(file, JSON.stringify(state));
            }
            return Child.run(file, argv, options);
        });
        if (!listed) left = changes;
        await walk.c.owner.setHome(target);
        const told = listed ? walk.c.snapshots.length : 0;
        left = changes;
        await walk.c.owner.refresh();
        assert.deepEqual(walk.c.snapshots.slice(told).map(s => s.kind), kinds, name);
        assert.equal(walk.ids("open").length, openCount, name);
        assert.deepEqual([walk.list().trouble?.kind ?? null, walk.list().reading], [trouble, false], name);
        assert.deepEqual(walk.c.logs, logs, name + ": its cause goes to the log once");
        await walk.c.owner.close();
    }

    // What the package's own page() says of a cursor from an older list, and
    // of a row past its page bound, which comes with no diagnostic.
    const refusals = cp.spawnSync("python3", ["-c", `
import base64, json, sys
sys.path.insert(0, sys.argv[1])
import owner_asks
rows = [{"id": "one", "what": "One", "link": None}, {"id": "two", "what": "W" * 17000, "link": None}]
for revision in ("older", "now"):
    state = {"homeId": "home", "sequence": 1, "pageSnapshots": {"active": {"sequence": 1, "revision": "now", "observedAt": "", "activeCount": 2, "snoozedCount": 0, "rows": rows}}}
    cursor = base64.urlsafe_b64encode(json.dumps(["home", revision, "active", 1]).encode()).decode()
    try: owner_asks.OwnerAsks.page(None, state, "active", cursor)
    except owner_asks.Unavailable as error: print(json.dumps({"v": 1, "kind": "unavailable", "cause": str(error)}))
`, path.join(tree, ".agents/skills/jarvis/scripts/lib")], { env: { ...environment, PYTHONDONTWRITEBYTECODE: "1" }, encoding: "utf8" });
    assert.deepEqual([refusals.status, refusals.stderr], [0, ""]);
    const [olderCursor, oversized] = refusals.stdout.trim().split("\n");
    assert.notEqual(oversized, undefined);

    // The second page fails: a refused cursor alone starts a second walk;
    // any other failure is a failed read, once, over the old list.
    for (const [name, result, kinds, walks, log] of [
        ["a stale cursor", { kind: "exited", code: 1, stdout: olderCursor + "\n", stderr: "" }, ["reading", "kept"], 2, "changed"],
        ["a row past the page bound", { kind: "exited", code: 1, stdout: oversized + "\n", stderr: "" }, ["reading", "unavailable"], 1, "exit-1"],
        ["a timeout", { kind: "stopped", reason: "timeout", stdout: "", stderr: "" }, ["reading", "unavailable"], 1, "timeout"],
        ["prose", { kind: "exited", code: 0, stdout: "unreadable\n", stderr: "" }, ["reading", "unavailable"], 1, "unreadable"],
        ["two lines", { kind: "exited", code: 0, stdout: "{}\n{}\n", stderr: "" }, ["reading", "unavailable"], 1, "unreadable"],
        ["a refused call", { kind: "exited", code: 2, stdout: "", stderr: "" }, ["reading", "unavailable"], 1, "exit-2"]
    ]) {
        const target = home("page-" + name.replaceAll(" ", "-"), 7);
        let slow = false;
        const walk = joined((file, argv, options) => slow && argv.includes("--cursor")
            ? Promise.resolve(result) : Child.run(file, argv, options));
        await walk.c.owner.setHome(target);
        const calls = listCalls(target).length, told = walk.c.snapshots.length;
        slow = true;
        await walk.c.owner.refresh();
        assert.deepEqual([walk.c.snapshots.slice(told).map(s => s.kind), listCalls(target).length - calls], [kinds, walks], name);
        assert.deepEqual([walk.list().trouble?.kind ?? null, walk.ids("open").length], [log === "changed" ? null : "failed", 7], name);
        await walk.c.owner.refresh();
        assert.deepEqual(walk.c.logs, ["jarvis: owner-asks=list cause=" + log], name + ": its cause goes to the log once");
        await walk.c.owner.close();
    }

    // A task and its answer show each character that draws nothing as a space.
    const unseen = client({ run: async () => ({ kind: "exited", code: 0, stderr: "", stdout: JSON.stringify(pageOf({ ...packageRow,
        title: "a\u202eb", what: "c\u200bd\ne", summary: "f\u2028g", askedBy: { ...packageRow.askedBy, name: "h\u2066i" }, statusText: "j\u00adk",
        answer: { ...given, text: "l\u200fm" }, links: [{ ...place, kind: "slack", label: "n\u{e0041}o" }] })) }) });
    await unseen.owner.setHome(home("unseen", 3));
    const [shownTask] = plain(unseen.pages[0].rows);
    assert.deepEqual([shownTask.title, shownTask.what, shownTask.summary, shownTask.asker, shownTask.statusText, shownTask.answer.text, shownTask.links],
        ["a b", "c d\ne", "f g", "h i", "j k", "l m", [{ ...place, kind: "slack", label: "n o" }]]);
    await unseen.owner.close();

    const badPage = client({ run: async (_file, argv) => {
        const page = pageOf(packageRow);
        const second = argv.includes("--cursor");
        const rows = second ? [{ ...packageRow, id: "two" }, { ...packageRow, id: "private-id", what: "private text", summary: null }] : page.rows;
        return { kind: "exited", code: 0, stdout: JSON.stringify({ ...page, activeCount: 3, rows,
            complete: second, nextCursor: second ? null : "private-cursor" }), stderr: "" };
    } });
    await badPage.owner.setHome(home("bad-page", 3));
    assert.equal(badPage.current().kind, "unavailable");
    assert.equal(badPage.pages.length, 1);
    assert.deepEqual(badPage.logs, ["jarvis: owner-asks=list cause=unaccepted rule=owner-ask-row view=active page=2 row=2"]);
    await badPage.owner.close();

    // A home without its session program: a failed read where the package was
    // installed, and nothing to log where Setup has yet to install it.
    for (const [block, logs] of [["package", ["jarvis: owner-asks=list cause=home-blocked=package"]], ["not-set-up", []]]) {
        const blocked = client({ place: () => ({ kind: "blocked", block }) });
        await blocked.owner.setHome(root);
        await blocked.owner.refresh(false);
        assert.deepEqual([blocked.current().kind, blocked.logs], ["unavailable", logs], block);
        await blocked.owner.close();
    }

    // The owner marks two tasks done one after the other. The first answer
    // ends the revision the rows carry, so the list settles until the read
    // after it ends; Retry reads at once meanwhile, and a request that comes
    // by another way than the console still gets the package's own answer.
    {
        const target = home("after-answer", 4), held = [];
        let holding = false;
        const busy = joined((file, argv, options) => {
            if (!holding || argv[5] !== "list") return Child.run(file, argv, options);
            return new Promise(resolve => { held.push(options.signal); options.signal.addEventListener("abort", () => resolve({ kind: "stopped", reason: "cancelled", stdout: "", stderr: "" })); });
        });
        await busy.c.owner.setHome(target);
        const press = (id, revision) => busy.h.admit({ action: "done", id, requestId: "done-" + id + "-" + revision, expectedRevision: revision, text: "", until: null });
        const offered = id => busy.row("open", id).revision;
        const until = async (test, what) => { for (let turn = 0; !test(); turn++) { assert.ok(turn < 400, what); await new Promise(resolve => setTimeout(resolve, 25)); } };
        const answers = () => busy.c.answers.map(answer => answer.kind);
        assert.equal(busy.list().settling, false);
        holding = true;
        assert.equal(press("jarvis-briefing", offered("jarvis-briefing")), "ok");
        await until(() => held.length === 1, "the read after the first answer starts");
        assert.deepEqual([answers(), busy.list().settling], [["accepted"], true], "the rows on offer are of the revision the answer ended");
        assert.equal(press("fleet-update", offered("fleet-update")), "ok");
        await until(() => held.length === 2, "the read after the second answer starts");
        assert.deepEqual([answers(), busy.list().settling, held[0].aborted], [["accepted", "refused"], true, true]);
        holding = false;
        const retry = busy.c.owner.refresh();
        assert.deepEqual([busy.c.snapshots.at(-1).kind, busy.list().reading, busy.list().settling, held[1].aborted], ["reading", true, true, true], "Retry reads at once");
        await retry;
        assert.equal(busy.list().settling, false, "the read that ends settles the list");
        assert.equal(press("fleet-update", offered("fleet-update")), "ok");
        await busy.h.work.at(-1);
        assert.deepEqual([answers().at(-1), busy.list().settling], ["accepted", false], "the second task is done");
        // A daemon that ends and another home end it too.
        for (const end of [h => h.root.ended({ status: 0, code: 1 }), h => { h.root.shell.settings.home = h.root.selectedHome = "another"; h.homeChanged(); }]) {
            const h = service(serviceSource, { ownerAskAnswer: { kind: "first-pending", home: "", request: reply, result: null } });
            h.answer({ v: 1, requestId: reply.requestId, kind: "accepted", state: "checking", cause: "" });
            assert.equal(h.status.values.ownerAsks.settling, true);
            end(h);
            assert.equal(h.status.values.ownerAsks.settling, false);
        }
        const unsent = service(serviceSource, { ownerAsks: null, ownerAskAnswer: { kind: "first-pending", home: "", request: reply, result: null } });
        unsent.answer({ v: 1, requestId: reply.requestId, kind: "not-sent", state: null, cause: "Unlock the screen first." });
        assert.equal(unsent.root.ownerTasks.settling, false, "no read follows an action that was not sent");
        await busy.c.owner.close();
        await Promise.all(busy.h.work);
    }

    // The same home written another way: the service drops the list for the
    // new text, and the daemon reads it again at once.
    {
        const target = home("renamed", 3), renamed = joined();
        await renamed.c.owner.setHome(target, "~/renamed");
        renamed.h.root.shell.settings.home = renamed.h.root.selectedHome = target;
        renamed.h.homeChanged();
        assert.deepEqual([renamed.ids("open"), renamed.counts().open], [[], 0]);
        await renamed.c.owner.setHome(target, target);
        assert.deepEqual([renamed.ids("open").length, renamed.counts().open], [3, 3]);
        const reads = listCalls(target).length;
        await renamed.c.owner.setHome(target, target);
        assert.equal(listCalls(target).length, reads, "an unchanged setting reads nothing");
        await renamed.c.owner.close();
    }

    // A read that ran ends the notice of a stopped daemon or a missing home,
    // also where the list changed under it.
    for (const kind of ["stopped", "home", "failed"]) {
        const at = given.at, trouble = { kind, places: [], at, again: false };
        const views = { active: [heldRow], snoozed: null, answered: null };
        const kept = change => publication.tasksHeard({ ...publication.tasksEmpty(), views, trouble, ...change }, { kind: "kept", at, asked: false, views: ["active"] }).trouble;
        assert.equal(kept({})?.kind ?? null, kind === "failed" ? "failed" : null, kind);
        assert.deepEqual(plain(kept({ views: { active: null, snoozed: null, answered: null } })), { kind: "failed", places: [], at, again: false }, kind + " over no list");
    }

    // One source times out, then answers. The warning names its computer,
    // Retry shows the read it runs, and a second failure says when.
    {
        const target = home("partial", 3), partial = joined();
        control("--mode", target, "partial");
        await partial.c.owner.setHome(target);
        const first = partial.list().trouble;
        assert.deepEqual([first.kind, first.places, first.again], ["unread", ["vg-control", "vg-build"], false]);
        assert.equal(partial.ids("open").length, 3, "the rows the package could read still show");
        const states = [];
        const hear = partial.h.root.publishOwnerAsks;
        partial.h.root.publishOwnerAsks = message => {
            const kept = hear(message);
            if (message.type === "owner-asks") states.push([partial.list().reading, partial.list().trouble === null ? null : partial.list().trouble.again]);
            return kept;
        };
        await partial.c.owner.refresh(false);
        await partial.c.owner.refresh();
        await partial.c.owner.refresh(false);
        control("--mode", target, "ready");
        await partial.c.owner.refresh();
        partial.h.root.publishOwnerAsks = hear;
        assert.deepEqual(states, [[false, false], [true, false], [false, true], [false, true], [true, true], [false, null]],
            "a timed read shows no reading and claims no retry");
        const unreadLog = "jarvis: owner-asks=list unread=" + JSON.stringify([...Array(6).fill("ssh:admin@vg-control · mailbox-read · timeout"),
            ...Array(2).fill("ssh:admin@vg-build · mailbox-read · refused"), "3 more unread sources"]);
        assert.deepEqual(partial.c.logs, [unreadLog, "jarvis: owner-asks=list recovered"], "the sources stay in the log, once per change");
        await partial.c.owner.close();
    }

    // kendex#8353 names can differ across pages. Preserve their first appearance
    // through the last view, even when the first page only has diagnostics.
    {
        const target = home("named-places", 7);
        control("--mode", target, "partial");
        const named = joined(async (file, argv, options) => {
            const result = await Child.run(file, argv, options);
            const page = JSON.parse(result.stdout);
            const view = argv[argv.indexOf("--view") + 1];
            if (view === "active" && argv.includes("--cursor"))
                page.unreadPlaces = page.complete ? ["the control computer", "the build computer"] : ["the control computer"];
            if (view === "snoozed") page.unreadPlaces = ["the build computer", "the office"];
            if (view === "answered") page.unreadPlaces = ["a", "b", "c", "d", "e", "f", "g"];
            return { ...result, stdout: JSON.stringify(page) };
        });
        await named.c.owner.setHome(target);
        assert.deepEqual(named.list().trouble.places, unreadPlaces);
        named.c.owner.setSection("answered");
        await named.c.time.scheduled();
        assert.deepEqual(named.list().trouble.places, [...unreadPlaces, "the office", "a", "b", "c", "d", "e", "f"]);
        assert.deepEqual(named.c.logs, ["jarvis: owner-asks=list unread=" + JSON.stringify(named.c.current().unread)]);
        await named.c.owner.close();
    }

    // A package older than the answered view still lists its open tasks.
    {
        const target = home("older", 3), older = joined();
        control("--mode", target, "older");
        await older.c.owner.setHome(target);
        older.c.owner.setSection("answered");
        await older.c.time.scheduled();
        assert.deepEqual([older.list().older, older.list().sections.answered.read, older.ids("open").length, older.list().trouble], [true, true, 3, null]);
        await older.c.owner.close();
    }

    // The pure list judge: the sections, one line per task and the room.
    const task = change => ({ ...plain(heldRow), ...change });
    const heldTasks = (views, change = {}) => ({ ...publication.tasksEmpty(), views: { active: [], snoozed: null, answered: null, ...views }, ...change });
    // An empty section can come from the QML library's VM rather than the fixture.
    const sectionsOf = held => Object.fromEntries(Object.entries(publication.taskSections(held)).map(([name, rows]) => [name, Array.from(rows, row => row.id)]));
    const checking = change => task({ state: "checking", answer: { ...given, channel: "" }, ...change });
    const closed = change => task({ state: "answered", actions: null, answer: { ...given, channel: "slack" }, ...change });
    assert.deepEqual(sectionsOf(heldTasks({
        active: [task({ id: "open" }), checking({ id: "waits" }), checking({ id: "asks", statusText: "Type yes in the Slack thread." }), task({ id: "slack" }),
            checking({ id: "newer", answer: { ...given, at: "2026-12-06T11:00:00Z", channel: "" } })],
        snoozed: [task({ id: "later", state: "snoozed", until: given.at })],
        answered: [closed({ id: "slack" }), closed({ id: "waits" }), closed({ id: "later" }), closed({ id: "gone" })]
    })), { open: ["open", "asks", "slack"], answered: ["newer", "waits", "gone"], snoozed: ["later"] }, "each id once, by the first rule that holds");
    assert.deepEqual(sectionsOf(heldTasks({
        active: [checking({ id: "owner", waitsOn: "owner" }), checking({ id: "asker", waitsOn: "asker", statusText: "Please wait." })]
    })), { open: ["owner"], answered: ["asker"], snoozed: [] }, "waitsOn takes precedence over checking and instructions");
    const lost = publication.taskSections(heldTasks({ active: [checking({ id: "older", answer: { ...given, channel: "" } }), checking({ id: "lost", answer: null })],
        answered: [closed({ id: "lost", answer: { ...given, at: "2026-12-07T11:00:00Z", channel: "slack" } })] })).answered;
    assert.deepEqual(plain(lost.map(row => [row.id, row.answer.at])), [["lost", "2026-12-07T11:00:00Z"], ["older", given.at]], "a waiting task keeps the answer its own row left out");
    // The owner's third picture: a title and its evidence line ran together.
    const evidence = "Install the update on px13.\n\nRequired evidence: The version px13 shows after its restart.";
    for (const [name, row, line, more, whole] of [
        ["one line", { what: "Choose one." }, "Choose one.", false, "Choose one."],
        ["a text of two paragraphs", { what: evidence }, "Install the update on px13.", true, evidence],
        ["a text that opens with its title", { title: "Choose **one**.", what: "Choose one. Then say why." }, "Choose **one**.", true, "Choose one. Then say why."],
        ["a title of its own", { title: "Pick a name", what: "The shelf needs one." }, "Pick a name", true, "Pick a name\n\nThe shelf needs one."],
        ["a title that is the text", { title: "Choose one.", what: "Choose one.", summary: "Choose one." }, "Choose one.", false, "Choose one."],
        ["a deadline beside no title", { what: "Choose one.", summary: "Deadline: Friday." }, "Choose one.", true, "Choose one.\n\nDeadline: Friday."],
        ["a long line", { what: "word ".repeat(100).trim() }, "word ".repeat(60).trim() + "…", true, "word ".repeat(100).trim()]
    ]) {
        assert.deepEqual(plain(publication.taskLine(task(row))), { text: line, more }, name);
        assert.equal(publication.taskText(task(row)), whole, name);
    }
    // Past the room a section says how many it leaves out, and Open has it first.
    const many = Array.from({ length: 200 }, (_, index) => task({ id: "task-" + index, what: "W".repeat(200) }));
    const crowded = publication.taskStatus(heldTasks({ active: many, answered: [closed({ id: "gone" })] }), "answered");
    const openShown = crowded.list.sections.open;
    assert.ok(openShown.rows.length > 40 && openShown.rows.length + openShown.hidden === 200, "no task is lost without the count that says so");
    assert.deepEqual([crowded.list.sections.answered.rows.length, crowded.list.sections.answered.hidden], [0, 1]);
    assert.ok(Buffer.byteLength(JSON.stringify(crowded.list)) < 33 * 1024);
    assert.equal(crowded.counts.open, 200, "the badge counts the tasks the rows leave out");
    const shared = publication.taskStatus(heldTasks({ active: many.slice(0, 40), answered: many.map(row => closed({ id: "a-" + row.id })), snoozed: [task({ id: "later", state: "snoozed", until: given.at })] }), "snoozed");
    assert.deepEqual([shared.list.sections.snoozed.rows.length, shared.list.sections.answered.hidden > 0], [1, true], "the section on show has the room next");

    // What the quota and shutdown cases publish.
    const accepted = publication.taskStatus(j.h.root.ownerTasks, "open").list;
    function doneChecks(judge) {
        assert.throws(() => judge.ownerAskAnswer({ v: 1, requestId: "done", kind: "accepted", state: "closed", cause: "" }, "done"));
    }
    doneChecks(Protocol);
    const protocolFile = path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js");
    const mutationRoot = path.join(root, "control");
    fs.mkdirSync(mutationRoot);
    for (const file of closure(protocolFile)) fs.copyFileSync(file, path.join(mutationRoot, path.basename(file)));
    const source = fs.readFileSync(protocolFile, "utf8"), needle = 'action === "done" && value.state !== "checking"';
    assert.equal(source.split(needle).length, 2);
    fs.writeFileSync(path.join(mutationRoot, "JarvisProtocol.js"), source.replace(needle, 'false && ' + needle));
    assert.throws(() => doneChecks(load(path.join(mutationRoot, "JarvisProtocol.js"))), assert.AssertionError,
        "control: dropping the Done/checking invariant must fail this assertion");
    // Isolate each old reading in the disposable judge: the new row field
    // went unread and the new page field failed the exact keys check.
    const priorReader = line => {
        assert.equal(source.split(line).length, 2);
        fs.writeFileSync(path.join(mutationRoot, "JarvisProtocol.js"), source.replace(line, ""));
        return load(path.join(mutationRoot, "JarvisProtocol.js"));
    };
    const oldRows = priorReader('if (row.waitsOn !== undefined) task.waitsOn = row.waitsOn;');
    assert.throws(() => checkSlack(oldRows), assert.AssertionError);
    const oldPages = priorReader('if (value.unreadPlaces !== undefined) fields.push("unreadPlaces");');
    assert.throws(() => checkPlaces(oldPages), /protocol=shape-owner-asks-page$/);
    await j.c.owner.close();
    assert.equal(j.c.time.timers.size, 0);

    const backlog = joined();
    await backlog.c.owner.setHome(home("large-backlog", 70));
    assert.deepEqual([backlog.counts().open, backlog.ids("open").length + backlog.list().sections.open.hidden], [70, 70], "more tasks than one page hold one list");
    await backlog.c.owner.close();

    // The console's open state sets the period of the one periodic read.
    const cadenceHome = home("cadence", 3), cadence = client();
    await cadence.owner.setHome(cadenceHome);
    assert.equal(cadence.time.pending(), 300000, "with the console closed the list is read every five minutes");
    cadence.owner.setConsole(true);
    assert.equal(cadence.time.pending(), 60000, "opening the console moves the pending read to the open period");
    let scheduled = cadence.time.scheduled();
    cadence.time.fire();
    assert.equal((await scheduled).ms, 60000, "while open each periodic read schedules the next a minute on");
    cadence.owner.setConsole(false);
    assert.equal(cadence.time.pending(), 300000, "closing the console returns the pending read to five minutes");
    scheduled = cadence.time.scheduled();
    cadence.time.fire();
    cadence.owner.setConsole(true);
    assert.equal((await scheduled).ms, 60000, "a read in flight schedules its successor at the period set meanwhile");
    const calls = listCalls(cadenceHome).length;
    await cadence.owner.refresh();
    assert.ok(listCalls(cadenceHome).length > calls, "Retry reads at once while a periodic read is pending");
    // A section waits for the read that runs, never stops it, and is read after it.
    const running = cadence.owner.refresh(false), told2 = cadence.snapshots.length;
    cadence.owner.setSection("snoozed");
    await running;
    await cadence.time.scheduled();
    assert.deepEqual(cadence.snapshots.slice(told2).map(s => [s.kind, plain(s.views)]), [["ready", ["active"]], ["ready", ["active", "snoozed"]]]);
    assert.equal(cadence.time.pending(), 60000);
    await cadence.owner.close();
    assert.equal(cadence.time.timers.size, 0);

    const threadWarning = 'jarvis-session: owner-asks-failure={"detail":"The Slack threads could not be read.","key":["slack/slack","exit","1"]}';
    const redactionWarning = 'jarvis-session: owner-asks-failure={"detail":"unavailable","key":["owner-asks-presentation-threads","diagnostic-redaction-unavailable"]}';
    const askFailure = 'jarvis-session: owner-asks-failure={"detail":"The mailbox read timed out.","key":["mailbox/lane-mail","timeout","None"]}';
    const lockFailure = 'jarvis-session: owner-asks-failure={"detail":"The mailbox lock could not be acquired.","key":["mailbox/lane-mail","refusal","lock-failed"]}';
    const failedRead = s => assert.deepEqual([s.kind, s.reason], ["unavailable", "failed"]);
    const recovering = client(), recoveringHome = home("recovering-list", 3);
    failList(recoveringHome, 1, '{"v":1,"kind":"unavailable","cause":"The mailbox read timed out."}\n',
        ["Unrelated child stderr", threadWarning, askFailure, "More unrelated child stderr", ""].join("\n"));
    await recovering.owner.setHome(recoveringHome);
    failedRead(recovering.current());
    const firstReadLog = "jarvis: owner-asks=list cause=exit-1 stderr=" + askFailure;
    assert.deepEqual(recovering.logs, [firstReadLog], "log the package diagnostic alone beside the failed list exit");
    assert.equal(recovering.time.pending(), 300000, "a startup failure while closed keeps the ordinary closed-console period");
    recovering.owner.setConsole(true);
    const retryDelay = recovering.time.pending();
    assert.ok(retryDelay > 0 && retryDelay <= 3000, "the first failed read retries within a few seconds");
    fs.copyFileSync(fixture, commandAt(recoveringHome));
    scheduled = recovering.time.scheduled();
    recovering.time.fire();
    assert.equal((await scheduled).ms, 60000, "a successful first retry cancels the unused retry");
    assert.equal(recovering.current().kind, "ready");
    failList(recoveringHome, 1, "", "");
    scheduled = recovering.time.scheduled();
    recovering.time.fire();
    assert.equal((await scheduled).ms, 60000, "a failed ordinary poll keeps the open-console period");
    assert.equal(recovering.current().kind, "unavailable");
    await recovering.owner.close();

    const exhausted = client(), exhaustedHome = home("exhausted-list", 3);
    // Render can exit zero with a framed cause. Any such answer to list is a failed read.
    failList(exhaustedHome, 0, 'kendex-owner-asks-v1\n{"cause":"The request reached its deadline during the mailbox read."}\n', "");
    exhausted.owner.setConsole(true);
    await exhausted.owner.setHome(exhaustedHome);
    failedRead(exhausted.current());
    assert.equal(exhausted.time.pending(), retryDelay);
    exhausted.owner.setConsole(false);
    assert.equal(exhausted.time.pending(), 300000, "the fast delay applies while the console is open");
    exhausted.owner.setConsole(true);
    assert.equal(exhausted.time.pending(), retryDelay);
    for (const delay of [retryDelay, 60000, 60000]) {
        scheduled = exhausted.time.scheduled();
        exhausted.time.fire();
        assert.equal((await scheduled).ms, delay, "rescheduling preserves the two-attempt allowance");
    }
    control("--mode", exhaustedHome, "unavailable");
    fs.copyFileSync(fixture, commandAt(exhaustedHome));
    await exhausted.owner.refresh();
    assert.equal(exhausted.current().kind, "unavailable", "a package refusal leaves the list unavailable");
    assert.equal(exhausted.time.pending(), 60000, "an argument refusal uses the ordinary period");
    await exhausted.owner.close();

    const unsupported = client(), unsupportedHome = home("unsupported-list", 3);
    failList(unsupportedHome, 2, "", "jarvis-session: arguments=invalid\n");
    unsupported.owner.setConsole(true);
    await unsupported.owner.setHome(unsupportedHome);
    assert.deepEqual(unsupported.current(), { kind: "unsupported" });
    assert.equal(unsupported.time.pending(), 60000, "a missing command skips the startup retries");
    await unsupported.owner.close();

    // A failing periodic list logs once per change of cause and once when it
    // reads again; the state the user sees stays unavailable meanwhile.
    let failure = { kind: "exited", code: 1, stdout: "", stderr: "Unrelated child stderr\n" + threadWarning + "\n" };
    const noisy = client({ run: (file, argv, options) => failure === null ? Child.run(file, argv, options) : Promise.resolve(failure) });
    await noisy.owner.setHome(home("failing-list", 3));
    for (const stderr of [threadWarning + "\n", redactionWarning + "\n", ""]) {
        failure = { ...failure, stderr };
        await noisy.owner.refresh(false);
        assert.equal(noisy.current().kind, "unavailable", "a failing list still reads unavailable");
    }
    assert.deepEqual(noisy.logs, ["jarvis: owner-asks=list cause=exit-1"], "advisory stderr alone leaves the generic exit cause");
    failure = { kind: "exited", code: 3, stdout: "", stderr: "" };
    await noisy.owner.refresh(false); await noisy.owner.refresh(false);
    assert.deepEqual(noisy.logs.slice(1), ["jarvis: owner-asks=list cause=exit-3"], "a new cause logs once");
    failure = null;
    await noisy.owner.refresh(false); await noisy.owner.refresh(false);
    assert.equal(noisy.current().kind, "ready");
    assert.deepEqual(noisy.logs.slice(2), ["jarvis: owner-asks=list recovered"], "the first complete read after a failure logs once");
    failure = { kind: "exited", code: 1, stdout: "", stderr: "" };
    await noisy.owner.refresh(false);
    assert.deepEqual(noisy.logs.slice(3), ["jarvis: owner-asks=list cause=exit-1"], "a failure after recovery logs again");
    await noisy.owner.setHome(home("failing-other", 3));
    assert.deepEqual(noisy.logs.slice(4), ["jarvis: owner-asks=list cause=exit-1"], "another home's failure is its own");
    for (const requestId of ["failing-done-1", "failing-done-2"])
        await noisy.owner.act({ action: "done", id: "tracker-design", requestId, expectedRevision: "1", text: "", until: null });
    assert.deepEqual(noisy.logs.slice(5), ["jarvis: owner-asks=done cause=exit-1", "jarvis: owner-asks=done cause=exit-1"],
        "each failed action the user pressed logs");
    const beforeDiagnostic = noisy.logs.length;
    for (const stderr of [askFailure, askFailure.replace("read timed out", "read reached its deadline"), lockFailure]) {
        failure = { ...failure, stderr: stderr + "\n" };
        await noisy.owner.refresh(false);
    }
    assert.deepEqual(noisy.logs.slice(beforeDiagnostic), [firstReadLog, "jarvis: owner-asks=list cause=exit-1 stderr=" + lockFailure],
        "each distinct package key logs once even when its detail changes");
    await noisy.owner.close();

    // The package has acted before either losing its acknowledgement or
    // reaching the child's deadline. Only a judged package receipt can
    // prove acceptance/refusal; rereading checking does not forge a receipt.
    async function uncertainContract(source, mode, action) {
        const uncertainHome = home(mode + "-" + action + "-" + (source === serviceSource ? "real" : "control"), 3);
        const h = service(source);
        h.root.shell.settings.home = uncertainHome;
        h.root.selectedHome = uncertainHome;
        function connect() {
            return client({ publish: h.hear, publishPage: h.page, answer: h.answer,
                run(file, argv, options) {
                    if (argv[5] === "list" || mode !== "receipt-timeout") return Child.run(file, argv, options);
                    let deadline;
                    return Child.run(file, argv, { ...options,
                        clock: { set(fn, ms) { assert.equal(ms, 15000); deadline = fn; return 1; }, clear() {} },
                        attach(child) {
                            let progress = "";
                            child.stderr.on("data", bytes => { progress += bytes.toString(); if (progress.includes("fixture: receipt-written")) deadline(); });
                        }
                    });
                } });
        }
        let uncertain = connect();
        h.root.send = fields => {
            h.sent.push({ fields, operation: plain(h.status.values.ownerAskAnswer) });
            h.work.push(uncertain.owner.act(fields.request));
        };
        try {
            await uncertain.owner.setHome(uncertainHome);
            control("--mode", uncertainHome, mode);
            const request = { action, id: "tracker-design", requestId: "uncertain-" + mode + "-" + action,
                expectedRevision: "1", text: action === "reply" ? "One owner reply." : "",
                until: action === "later" ? new Date(Date.now() + 86400000).toISOString() : null };
            const original = { ...request };
            assert.equal(h.admit(request), "ok");
            assert.equal(h.sent[0].operation.kind, "first-pending", "recovery is published before forwarding");
            assert.equal(h.admit(original), "refused: owner-ask=pending");
            if (action === "later") request.until = new Date(Date.now() + 172800000).toISOString();
            else request.text = "Changed caller object.";
            await h.work.at(-1);
            assert.equal(control("--state", uncertainHome).revision, 2, "fixture really acted");
            assert.equal(h.status.values.ownerAskAnswer.kind, "unknown", mode);
            assert.deepEqual(plain(h.status.values.ownerAskAnswer.request), original, "the caller cannot mutate canonical recovery");
            assert.equal(h.admit(request), "refused: owner-ask=unconfirmed");
            assert.equal(h.admit({ ...original, requestId: "new-identity", expectedRevision: "2" }), "refused: owner-ask=unconfirmed");
            control("--mode", uncertainHome, "unavailable");
            await uncertain.owner.refresh();
            assert.equal(h.status.values.ownerAsks.trouble.kind, "failed");
            const shown = () => [h.status.values.ownerAsks.sections.open.rows.length, h.status.values.ownerAskCounts.open], listed = shown();
            assert.ok(listed[0] > 1);
            // Recreate the actual backend owner while the existing Service and
            // core status survive. The public package keeps its receipt on disk.
            await uncertain.owner.close();
            h.root.child.running = false;
            h.root.ended({ status: 0, code: 1 });
            assert.equal(h.status.values.ownerAskAnswer.kind, "unknown");
            const childSerial = h.root.childSerial;
            h.root.start();
            assert.equal(h.root.childSerial, childSerial + 1);
            assert.notEqual(h.status.values.ownerAskAnswer, null, "start cannot erase a possibly applied action");
            assert.deepEqual(plain(h.status.values.ownerAskAnswer.request), original, "start cannot erase a possibly applied action");
            assert.equal(h.sent.length, 1, "restart never replays an action");
            uncertain = connect();
            await uncertain.owner.setHome(uncertainHome);
            h.root.lifetime = { kind: "ready" };
            h.root.cause = "";
            assert.deepEqual([h.status.values.ownerAsks.trouble.kind, shown()], ["failed", listed], "a restart keeps the last list and its count under the callout");
            control("--mode", uncertainHome, "ready");
            assert.equal(h.admit(original), "ok");
            assert.equal(h.sent.at(-1).operation.kind, "retry-pending");
            await h.work.at(-1);
            assert.equal(h.status.values.ownerAskAnswer.kind, "answered");
            assert.equal(h.status.values.ownerAskAnswer.result.kind, "accepted", "the restarted child reaches the package idempotency lookup");
            const state = control("--state", uncertainHome);
            assert.equal(state.revision, 2, "retry does not apply the action twice");
            assert.deepEqual(Object.keys(state.receipts), [original.requestId]);
            const actions = fs.readFileSync(path.join(uncertainHome, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n")
                .map(JSON.parse).filter(call => call.argv[1] !== "list");
            assert.equal(actions.length, 2, "only the original and deliberate identical retry reach the public command");
            assert.deepEqual(actions[1].input, actions[0].input);
            assert.equal(h.admit({ ...original, requestId: "new-stale-request" }), "ok");
            await h.work.at(-1);
            assert.equal(h.status.values.ownerAskAnswer.result.kind, "refused", "the package alone judges a new stale revision");
            if (mode === "receipt-malformed" && action === "reply") {
                control("--mode", uncertainHome, mode);
                const next = { ...original, requestId: "next-reply", expectedRevision: "2" };
                assert.equal(h.admit(next), "ok");
                await h.work.at(-1);
                assert.equal(h.status.values.ownerAskAnswer.kind, "unknown");
                const other = home("uncertain-home-change", 3);
                h.root.shell.settings.home = other;
                h.root.selectedHome = other;
                h.homeChanged();
                assert.deepEqual(shown(), [0, 0], "another home shows no task of the last one");
                assert.equal(h.status.values.ownerAskAnswer, null, "Home change releases recovery ownership");
                h.answer({ v: 1, requestId: next.requestId, kind: "accepted", state: "open", cause: "" });
                assert.equal(h.status.values.ownerAskAnswer, null, "an old receipt cannot populate an empty Home owner");
                await uncertain.owner.setHome(other);
            }
        } finally {
            await uncertain.owner.close();
            h.destroyed();
            assert.equal(h.status.values.ownerAskAnswer, null, "actual Service teardown clears its action");
        }
    }
    for (const mode of ["receipt-malformed", "receipt-timeout"])
        for (const action of ["reply", "done", "later"]) await uncertainContract(serviceSource, mode, action);
    const serviceControl = path.join(mutationRoot, "Service.qml");
    const clearNeedle = 'if (!publishMainReach(shell.settings.home, null)) return;';
    assert.equal(serviceSource.split(clearNeedle).length - 1, 1);
    fs.writeFileSync(serviceControl, serviceSource.replace(clearNeedle,
        'setOwnerAskOperation(null);\n        ' + clearNeedle));
    await assert.rejects(() => uncertainContract(fs.readFileSync(serviceControl, "utf8"), "receipt-malformed", "reply"), assert.AssertionError,
        "control: clearing recovery on a child restart must fail the package regression");

    // Use the actual core judge, not a second byte-limit implementation.
    // Ask pages arrive first. A later conversation at its existing bound
    // must publish while the optional page becomes explicitly unavailable.
    let fullConversation = Conversation.start();
    for (let gen = 0; gen < 64; gen++) fullConversation = Conversation.update(fullConversation,
        { gen, role: "assistant", text: "語".repeat(4000), stage: "final", at: gen, session: "one" });
    assert.ok(Buffer.byteLength(JSON.stringify(fullConversation)) > 23000);
    const bulky = plain(publication.taskStatus(heldTasks({ active: many }), "open").list);
    function quotaContract(policy) {
        const status = statusWith();
        assert.equal(policy.write(status, "ownerAsks", bulky), "ok");
        // Transcript plus a full published audit window are independently
        // valid data statuses. They put the combined publication over quota.
        assert.equal(policy.write(status, "transcript", { text: "語".repeat(4096) }), "ok");
        const failures = Array.from({ length: 20 }, () => ({ time: new Date().toISOString(), tool: "語".repeat(128),
            effect: "destructive", decision: "refuse", outcome: "cancelled", refusal: "identity", cause: null }));
        Protocol.accept(JSON.stringify({ v: 1, type: "audit-failures", gen: 0, revision: "a".repeat(64), rows: failures }), "daemon");
        assert.equal(policy.write(status, "auditFailures", failures), "ok");
        assert.notEqual(status.values.ownerAsks, null, "asks are retained before conversation growth");
        assert.equal(policy.write(status, "conversation", fullConversation), "ok");
        assert.equal(status.values.ownerAsks, null, "quota pressure explicitly removes optional asks");
        assert.equal(JSON.stringify(status.values.conversation), JSON.stringify(fullConversation));
        assert.equal(policy.write(status, "noSuchStatus", []), "refused: status=noSuchStatus reason=undeclared");
        assert.equal(policy.write(status, "conversation", "x".repeat(70000)), "refused: status=conversation reason=size", "unrelated oversize still refuses");
        assert.equal(policy.write(status, "ownerAsks", bulky), "ok");
        assert.equal(status.values.ownerAsks, null, "incoming pages also yield to retained conversation");
    }
    quotaContract(publication);
    const quotaSource = fs.readFileSync(publicationFile, "utf8"), quotaNeedle = 'var OPTIONAL = ["ownerAsks"];';
    assert.equal(quotaSource.split(quotaNeedle).length, 2);
    fs.writeFileSync(path.join(mutationRoot, "StatusPublication.js"), quotaSource.replace(quotaNeedle, 'var OPTIONAL = [];'));
    assert.throws(() => quotaContract(load(path.join(mutationRoot, "StatusPublication.js"))), assert.AssertionError,
        "control: retaining asks over conversation growth must fail");

    const retainedRequest = { action: "reply", id: "tracker-design", requestId: "canonical-recovery", expectedRevision: "1", text: "One reply.", until: null };
    const operation = kind => ({ kind, home: "", request: retainedRequest, result: null });
    const receipt = kind => ({ v: 1, requestId: retainedRequest.requestId, kind,
        state: kind === "accepted" ? "open" : null, cause: kind === "accepted" ? "" : "The action was not confirmed." });
    for (const [phase, incoming, expected] of [
        ["first-pending", "accepted", "answered"], ["first-pending", "refused", "answered"],
        ["first-pending", "unknown", "unknown"], ["first-pending", "not-sent", "answered"],
        ["retry-pending", "accepted", "answered"], ["retry-pending", "refused", "answered"],
        ["retry-pending", "unknown", "unknown"], ["retry-pending", "not-sent", "unknown"]
    ]) {
        const h = service(serviceSource, { ownerAskAnswer: operation(phase) });
        assert.equal(h.answer(receipt(incoming)), true);
        assert.equal(h.status.values.ownerAskAnswer.kind, expected, phase + "/" + incoming);
        assert.deepEqual(plain(h.status.values.ownerAskAnswer.request), retainedRequest);
        if (expected === "answered") assert.equal(h.status.values.ownerAskAnswer.result.kind, incoming);
        else assert.equal(h.status.values.ownerAskAnswer.result, null);
    }
    // A valid memory-inbox publication can use more than the entire status
    // quota. Find the boundary with its real Protocol and core judges.
    function fillStatus(status, write = publication.write) {
        function entries(length) {
            return Array.from({ length: 4 }, (_, i) => ({ id: "00000000-0000-4000-8000-" + String(i).padStart(12, "0"),
                target: "note-" + i + ".md", kind: "propose", title: "Memory note", labels: ["file"],
                text: "x".repeat(Math.max(0, Math.min(Protocol.MEMORY_TEXT_MAX, length - i * Protocol.MEMORY_TEXT_MAX))), hash: "a".repeat(64), problem: "" }));
        }
        let low = 0, high = 4 * Protocol.MEMORY_TEXT_MAX;
        while (low < high) {
            const middle = Math.ceil((low + high) / 2), value = entries(middle);
            Protocol.accept(JSON.stringify({ v: 1, type: "memory-inbox", gen: 0, revision: "a".repeat(64), entries: value }), "daemon");
            const result = write(status, "memoryInbox", value);
            if (result === "ok") low = middle;
            else { assert.equal(result, "refused: status=memoryInbox reason=size"); high = middle - 1; }
        }
        assert.equal(write(status, "memoryInbox", entries(low)), "ok");
    }
    const full = service(serviceSource, { ownerAsks: null });
    fillStatus(full.status);
    assert.equal(full.admit(retainedRequest), "refused: status=ownerAskAnswer reason=size");
    assert.equal(full.sent.length, 0, "no action runs without a retained recovery reservation");
    assert.equal(full.status.values.ownerAskAnswer, undefined);
    function receiptQuotaContract(policy, incoming, phase) {
        const h = service(serviceSource, { ownerAsks: bulky, ownerAskAnswer: operation(phase) }, policy);
        fillStatus(h.status);
        assert.equal(h.status.values.ownerAsks, null, "optional page eviction cannot evict the operation");
        const before = plain(h.status.values.ownerAskAnswer);
        assert.equal(h.answer(receipt(incoming)), true);
        const expected = incoming === "not-sent" && phase === "first-pending" ? "not-sent" : "unknown";
        assert.equal(h.status.values.ownerAskAnswer.kind, expected, "a refused receipt publication cannot count as retained");
        assert.deepEqual(plain(h.status.values.ownerAskAnswer.request), retainedRequest);
        assert.equal(h.status.values.ownerAskAnswer.result, null);
        assert.ok(Buffer.byteLength(JSON.stringify(h.status.values.ownerAskAnswer)) < Buffer.byteLength(JSON.stringify(before)));
        h.answer(receipt("accepted"));
        assert.equal(h.status.values.ownerAskAnswer.kind, expected, "late answers cannot settle a non-pending operation");
        if (expected === "unknown") {
            // Other legitimate statuses can consume the room released by the
            // shorter tag. A retry must reserve again before it can run.
            fillStatus(h.status);
            assert.equal(h.admit(retainedRequest), "refused: status=ownerAskAnswer reason=size");
            assert.equal(h.sent.length, 0);
            assert.equal(h.status.values.ownerAskAnswer.kind, "unknown");
            assert.equal(publication.write(h.status, "memoryInbox", []), "ok");
            assert.equal(h.admit(retainedRequest), "ok");
            assert.deepEqual(plain(h.sent[0].fields.request), retainedRequest);
        } else {
            assert.equal(publication.write(h.status, "memoryInbox", []), "ok");
            assert.equal(h.admit({ ...retainedRequest, requestId: "after-not-sent" }), "ok", "known not-sent releases the action identity");
        }
    }
    for (const phase of ["first-pending", "retry-pending"])
        for (const incoming of ["accepted", "refused", "unknown", "not-sent"]) receiptQuotaContract(publication, incoming, phase);
    const receiptQuotaNeedle = "    return reply;\n}";
    assert.equal(quotaSource.split(receiptQuotaNeedle).length - 1, 1);
    fs.writeFileSync(path.join(mutationRoot, "StatusPublication.js"), quotaSource.replace(receiptQuotaNeedle,
        '    if (key === "ownerAskAnswer" && reply === "refused: status=" + key + " reason=size") return status.set("ownerAsks", null);\n' + receiptQuotaNeedle));
    assert.throws(() => receiptQuotaContract(load(path.join(mutationRoot, "StatusPublication.js")), "accepted", "first-pending"), assert.AssertionError,
        "control: reporting an optional page clear as a retained receipt must fail");

    // The rows gave way to another reading. The service still holds the
    // tasks, so the badge keeps its count and the next read, changed or
    // not, publishes the rows again.
    {
        const h = service();
        const deliver = () => { h.page({ view: "active", first: true, rows: many.slice(0, 32) }); return h.hear(readyRead); };
        assert.equal(deliver(), true);
        fillStatus(h.status);
        assert.equal(h.status.values.ownerAsks, null);
        assert.equal(h.status.values.ownerAskCounts.open, 32);
        assert.equal(publication.write(h.status, "memoryInbox", []), "ok");
        assert.equal(deliver(), true);
        assert.equal(h.status.values.ownerAsks.sections.open.rows.length, 32);
    }

    const identities = service(serviceSource, { ownerAskAnswer: operation("unknown") });
    for (const change of [
        { action: "done" }, { id: "another-ask" }, { requestId: "another-request" },
        { expectedRevision: "2" }, { text: "Changed reply." }
    ]) assert.equal(identities.admit({ ...retainedRequest, ...change }), "refused: owner-ask=unconfirmed");
    const laterRequest = { ...retainedRequest, action: "later", text: "", until: new Date(Date.now() + 86400000).toISOString() };
    const laterIdentity = service(serviceSource, { ownerAskAnswer: { ...operation("unknown"), request: laterRequest } });
    assert.equal(laterIdentity.admit({ ...laterRequest, until: new Date(Date.now() + 172800000).toISOString() }), "refused: owner-ask=unconfirmed");
    assert.equal(identities.sent.length + laterIdentity.sent.length, 0, "each changed primitive refuses before forwarding");
    identities.root.locked = true;
    assert.equal(identities.admit(retainedRequest), "refused: owner-ask=locked");
    identities.root.locked = false;
    for (const [key, value] of [["lifetime", { kind: "starting" }], ["cause", "jarvis: daemon=ended"], ["child", { running: false }]]) {
        const previous = identities.root[key]; identities.root[key] = value;
        assert.equal(identities.admit(retainedRequest), "refused: jarvis=not-ready");
        identities.root[key] = previous;
    }
    assert.equal(identities.root.ownerAsksIntent("owner-ask-action", "broken"), "refused: owner-ask=json");
    assert.match(identities.admit({ ...retainedRequest, extra: true }), /^refused: jarvis: protocol=/);
    assert.equal(identities.status.values.ownerAskAnswer.kind, "unknown");
    const transport = service(serviceSource, { ownerAskAnswer: operation("retry-pending") });
    transport.root.broken("jarvis: protocol=broken");
    assert.equal(transport.status.values.ownerAskAnswer.kind, "unknown", "a broken wire preserves possible application");
    const wrongReceipt = service(serviceSource, { ownerAskAnswer: operation("first-pending") });
    wrongReceipt.answer({ ...receipt("accepted"), requestId: "another-request" });
    assert.equal(wrongReceipt.status.values.ownerAskAnswer.kind, "first-pending");

    for (const kind of ["stale", "disallowed", "past-later"]) {
        const target = home("package-refuses-" + kind, 3), canonical = client();
        if (kind === "disallowed") {
            const stateFile = path.join(target, ".owner-asks-fixture.json"), state = JSON.parse(fs.readFileSync(stateFile, "utf8"));
            state.rows.find(row => row.id === retainedRequest.id).actions.done = { allowed: false, reason: "This ask is waiting for another answer." };
            fs.writeFileSync(stateFile, JSON.stringify(state));
        }
        try {
            await canonical.owner.setHome(target);
            const request = { ...retainedRequest, requestId: "package-" + kind,
                action: kind === "disallowed" ? "done" : kind === "past-later" ? "later" : "reply",
                text: kind === "stale" ? retainedRequest.text : "", expectedRevision: kind === "stale" ? "old" : "1",
                until: kind === "past-later" ? new Date(Date.now() - 1000).toISOString() : null };
            await canonical.owner.act(request);
            assert.equal(canonical.answers.at(-1).kind, "refused", "the public package judges " + kind);
            assert.deepEqual(canonical.logs, ["jarvis: owner-asks=" + request.action + " refused=" + JSON.stringify(canonical.answers.at(-1).cause)], "its own words go to the log");
            assert.equal(control("--state", target).revision, 1, "refusal has no effect");
            const calls = fs.readFileSync(path.join(target, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n").map(JSON.parse);
            assert.equal(calls.filter(call => call.argv[1] !== "list").length, 1, "backend page state does not replace the package judge");
        } finally { await canonical.owner.close(); }
    }

    // Execute the shipped Service callback: a dead daemon's last list stays
    // only under the notice that no one reads it now.
    function serviceEndContract(source) {
        const h = service(source);
        h.page({ view: "active", first: true, rows: [heldRow] });
        h.hear(readyRead);
        h.root.ended({ status: 0, code: 78 });
        assert.equal(h.status.values.ownerAsks.trouble?.kind, "stopped");
        assert.equal(h.status.values.ownerAsks.sections.open.rows.length, 1);
    }
    serviceEndContract(serviceSource);

    // The shipped start refusal: a hello the service's own check refuses for
    // one setting's value stops at once with no retry, since a retry sends
    // the same hello, names that setting, and starts again once it changes.
    function startRefusalContract(source) {
        const h = service(source, { ownerAsks: accepted });
        let retried = 0;
        h.root.retry = { start() { retried++; }, stop() {} };
        h.root.shell.settings = { home: "", fallbacks: [{ brain: "cli:fixture", model: "" }] };
        h.root.refuseStart("jarvis: protocol=setting-fallbacks");
        h.root.ended({ status: 0, code: 1 });
        assert.deepEqual([h.root.lifetime.kind, retried], ["problem", 0], "a refused start stops with no retry");
        const words = Gate.startCause(h.root.cause);
        assert.deepEqual([words.kind, PageReference.parse(words.action).tab], ["setting-refused", "Settings/fallbacks"], "the cause names the setting");
        h.root.restartRefused();
        assert.equal(retried, 0, "an unchanged setting starts nothing");
        h.root.shell.settings = { ...h.root.shell.settings, fallbacks: [] };
        h.root.restartRefused();
        assert.deepEqual([retried, h.root.startRefusal, h.root.retries], [1, null, 0], "a changed setting starts again");
        // The setting can change while the refused child is still ending:
        // ended() alone starts once and ends the refusal.
        const early = service(source, { ownerAsks: accepted });
        let restarted = 0;
        early.root.retry = { start() { restarted++; }, stop() {} };
        early.root.shell.settings = { home: "", fallbacks: [{ brain: "cli:fixture", model: "" }] };
        early.root.refuseStart("jarvis: protocol=setting-fallbacks");
        early.root.shell.settings = { ...early.root.shell.settings, fallbacks: [] };
        early.root.ended({ status: 0, code: 1 });
        assert.deepEqual([restarted, early.root.startRefusal, early.root.lifetime.kind], [1, null, "retry"], "a setting changed before the child ends starts once");
    }
    startRefusalContract(serviceSource);
    const endNeedle = 'if (!publishOwnerAsks({ type: "owner-asks", snapshot: { kind: "unavailable", reason: "stopped",';
    assert.equal(serviceSource.split(endNeedle).length, 2);
    assert.throws(() => serviceEndContract(serviceSource.replace(endNeedle, 'if (false && !publishOwnerAsks({ type: "owner-asks", snapshot: { kind: "unavailable", reason: "stopped",')),
        assert.AssertionError, "control: retaining ended daemon asks must fail");

    // A held real-owner child callback from the old home cannot publish
    // into the selected home, even when cancellation races its completion.
    const held = [], stale = client({ run: (file, argv, options) => new Promise(resolve => held.push({ argv, options, resolve })) });
    const first = stale.owner.setHome(folder);
    const other = home("other", 3);
    const second = stale.owner.setHome(other);
    assert.equal(held[0].options.signal.aborted, true);
    const page = { v: 1, homeId: "late", revision: "late", observedAt: new Date().toISOString(), activeCount: 0, snoozedCount: 0, rows: [], nextCursor: null, complete: true };
    held[0].resolve({ kind: "exited", code: 0, stdout: JSON.stringify(page), stderr: "" });
    await first;
    assert.deepEqual([stale.pages, stale.snapshots.map(snapshot => snapshot.kind)], [[], ["reading", "cleared", "reading"]]);
    const closing = stale.owner.close();
    assert.equal(held[1].options.signal.aborted, true);
    held[1].resolve({ kind: "stopped", reason: "cancelled", stdout: "", stderr: "" });
    await second; await closing;
    assert.equal(stale.time.timers.size, 0);
    // One name for the list in every text the owner reads: "Your tasks".
    // The older names are gone from the plugin, and the files that draw the
    // list or speak of it say no "asks" either, a word the wire alone keeps.
    const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
    const said = (file, text) => file.endsWith(".json") ? text.match(/"(?:[^"\\]|\\.)*"/g)
        : text.split("\n").filter(line => !/^\s*\/\//.test(line)).join("\n").match(/"(?:[^"\\\n]|\\.)*"/g) ?? [];
    const oldNames = (file, text, own) => said(file, text).filter(words => /\bNeeds you\b|\bneed you\b|\bDecisions\b|\bowner asks?\b/i.test(words) && !/^"Jarvis needs you to repeat that/.test(words)
        || own && / /.test(words) && !/^"(refused|jarvis|jarvis-session): /.test(words) && /\basks?\b(?! again)/i.test(words));
    const listFiles = ["Console.qml", "OwnerTasks.qml", "TaskReply.qml", "ConsoleHistory.qml", "Widget.qml", "StatusPublication.js", "backend/OwnerAsks.js"];
    const files = ["", "backend"].flatMap(folder => fs.readdirSync(path.join(plugin, folder)).filter(name => /\.(qml|js|json|md)$/.test(name)).map(name => path.join(folder, name)));
    assert.ok(listFiles.every(file => files.includes(file)), "every file of the list is read");
    for (const file of files)
        assert.deepEqual(oldNames(file, fs.readFileSync(path.join(plugin, file), "utf8"), listFiles.includes(file)), [], file);
    for (const [file, text] of [["Console.qml", 'label: "Needs you"'], ["Widget.qml", '+ " asks need you"'], ["OwnerTasks.qml", 'text: "Your asks are unavailable"']])
        assert.equal(oldNames(file, text, true).length, 1, "control: an older name is found: " + text);
    assert.equal(manifest.status.ownerAsks.label, "Your tasks");
    console.log("test-jarvis-owner-asks: ok");
})().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => fs.rmSync(root, { recursive: true, force: true }));
