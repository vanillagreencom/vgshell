#!/usr/bin/env node
// The package CLI through the production child owner; no provider or desktop.
"use strict";
const assert = require("node:assert/strict"), fs = require("node:fs"), os = require("node:os"), path = require("node:path"), cp = require("node:child_process");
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
    const names = ["ownerAskOperation", "setOwnerAskOperation", "unconfirmOwnerAsk", "ownerAsksIntent", "publishOwnerAsks", "recordOwnerAskReply", "start", "ended", "refuseStart", "restartRefused", "broken", "publishEchoCancel", "publishMainReach"];
    const methods = names.map(name => {
        const match = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(match, "shipped Service method " + name); return match[0];
    }).join("\n");
    const sent = [], work = [], warnings = [], status = statusWith(values);
    // The Qt Timer surface the copied methods call: start, stop and restart.
    const timer = { start() {}, stop() {}, restart() {} };
    const root = { shell: { status, settings: { home: "" }, manifest: { ...manifest, __revision: "a".repeat(64) } },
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
        root, Protocol, StatusPublication: policy, Conversation, Gate,
        console: { warn: message => warnings.push(message) }
    }));
    // A QML binding reads its inputs again on each access.
    const silent = source.match(/^    readonly property bool daemonSilent: (.*)$/m);
    assert.ok(silent, "shipped Service binding daemonSilent");
    Object.defineProperty(root, "daemonSilent", { get: vm.runInNewContext("(function() { with(root) { return " + silent[1] + "; } })", { root }) });
    function callback(name) {
        const match = source.match(new RegExp("^    " + name + ": \\{\\n([\\s\\S]*?)^    \\}", "m"));
        assert.ok(match, "shipped Service callback " + name);
        return vm.runInNewContext("(function() { with(root) { " + match[1] + " } })", { root });
    }
    return { root, status, sent, work, warnings, homeChanged: callback("onSelectedHomeChanged"), destroyed: callback("Component.onDestruction"),
        admit: request => root.ownerAsksIntent("owner-ask-action", JSON.stringify(request)),
        answer(result) {
            const message = Protocol.accept(JSON.stringify({ v: 1, type: "owner-ask-answer", gen: 0, revision: "a".repeat(64), result }), "daemon");
            return root.publishOwnerAsks(message);
        } };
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
    return { timers,
        set(fn, ms) { timers.set(++serial, { fn, ms }); for (const resolve of waiters.splice(0)) resolve({ id: serial, ms }); return serial; },
        clear(id) { timers.delete(id); },
        scheduled: () => new Promise(resolve => waiters.push(resolve)),
        pending() { assert.equal(timers.size, 1, "one periodic read is pending"); return timers.values().next().value.ms; },
        fire() { const [id, entry] = timers.entries().next().value; timers.delete(id); entry.fn(); } };
}
function client(extra = {}) {
    const snapshots = [], answers = [], logs = [], time = clock();
    const owner = OwnerAsks.create({ Protocol, environment, log: s => logs.push(s), clock: time, ...extra,
        publish: s => { snapshots.push(s); if (extra.publish) extra.publish(s); },
        answer: s => { answers.push(s); if (extra.answer) extra.answer(s); } });
    return { owner, snapshots, answers, logs, time, current: () => snapshots[snapshots.length - 1] };
}
(async () => {
    // The partial page captured in KEN-6325.
    const partialPage = { v: 1, homeId: "home-id", revision: "example-revision", observedAt: "2026-12-05T10:49:17+00:00",
        activeCount: 0, snoozedCount: 0, rows: [], nextCursor: null, complete: true,
        unread: ["ssh:vg-control · project-list · registration-unreadable unreadable"] };
    assert.deepEqual(plain(Protocol.ownerAsksPage(partialPage, "active", null)), partialPage);
    const { unread, ...clearPage } = partialPage;
    assert.deepEqual(plain(Protocol.ownerAsksPage(clearPage, "active", null)), clearPage);
    const summaries = [...Array(8).fill("🦉".repeat(160)), "1 more unread destinations"];
    assert.deepEqual(plain(Protocol.ownerAsksPage({ ...partialPage, unread: summaries }, "active", null)).unread, summaries);
    for (const malformed of [[], [3], ["🦉".repeat(161)], Array(10).fill("Unavailable source")]) {
        assert.throws(() => Protocol.ownerAsksPage({ ...partialPage, unread: malformed }, "active", null), /protocol=owner-asks-page$/);
    }
    assert.throws(() => Protocol.ownerAsksPage({ ...partialPage, unknown: true }, "active", null), /protocol=shape-owner-asks-page$/);

    const folder = home("first", 7), c = client();
    await c.owner.setHome(folder);
    assert.equal(c.current().kind, "ready");
    assert.equal(c.current().active.length, 3);
    assert.equal(c.current().activeCount, 7, "canonical count exceeds the visible page");
    const publications = c.snapshots.length;
    await c.owner.refresh(false);
    assert.equal(c.snapshots.length, publications, "an unchanged periodic read retains published controls and unread count");
    // Each Chat open asks for this read; the open's first frame draws the
    // published page, so no publication may drop the count it settles on.
    await c.owner.refresh();
    const reread = c.snapshots.slice(publications).map(s => [s.kind, s.activeCount]);
    assert.deepEqual(reread, [["ready", 7]], "an open's reread keeps the ready first page and its count, and republishes it");
    await c.owner.page("active", c.current().activeNextCursor, c.current().revision);
    assert.equal(c.current().active[0].id, "ask-3");
    assert.equal(c.current().active.length, 3, "paging replaces rather than accumulates rows");
    assert.equal(c.current().activeCount, 7);
    await c.owner.page("active", c.current().activeNextCursor, c.current().revision);
    assert.equal(c.current().active.length, 1);
    assert.equal(c.current().activeNextCursor, null);
    await c.owner.page("active", null, c.current().revision);
    assert.equal(c.current().active[0].id, "jarvis-briefing");
    const request = (action, id, text = "") => ({ action, id, requestId: "request-" + action,
        expectedRevision: c.current().active.concat(c.current().snoozed).find(row => row.id === id).revision,
        text, until: action === "later" ? new Date(Date.now() + 86400000).toISOString() : null });
    const reply = request("reply", "jarvis-briefing", "Keep this in the original thread.\nOwner answer.");
    await c.owner.act(reply);
    assert.equal(c.answers[c.answers.length - 1].kind, "accepted");
    const calls = fs.readFileSync(path.join(folder, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n").map(JSON.parse);
    const call = calls.find(call => call.argv[1] === "reply");
    assert.equal(call.input.text, reply.text);
    assert.equal(call.argv.includes(reply.text), false, "owner text travels only through stdin");
    await c.owner.act(request("done", "fleet-update", "px13 is back after its restart."));
    assert.equal(c.current().active.find(row => row.id === "fleet-update").state, "checking");
    assert.equal(c.current().activeCount, 7, "Done does not close an unverified ask");
    control("--verify", folder, "fleet-update");
    await c.owner.refresh();
    assert.equal(c.current().activeCount, 6);
    assert.equal(c.current().active.some(row => row.id === "fleet-update"), false);
    await c.owner.act(request("later", "tracker-design"));
    assert.equal(c.current().activeCount, 5);
    assert.equal(c.current().snoozedCount, 1);
    assert.equal(c.current().snoozed[0].id, "tracker-design");
    assert.equal(c.current().snoozed[0].state, "snoozed");

    const oldPage = c.current();
    assert.notEqual(oldPage.activeNextCursor, null);
    control("--verify", folder, "ask-3");
    control("--verify", folder, "tracker-design");
    await c.owner.page("active", oldPage.activeNextCursor, oldPage.revision);
    assert.equal(c.current().kind, "unavailable");
    assert.match(c.current().cause, /changed.*Refresh/, "a stale continuation tells the owner how to reload the list");
    await c.owner.refresh();
    assert.equal(c.current().kind, "ready");
    assert.deepEqual([c.current().activeCursor, c.current().snoozedCursor], [null, null]);
    assert.deepEqual(plain(c.current().active.map(row => row.id)), ["jarvis-briefing", "ask-4", "ask-5"]);
    assert.deepEqual(plain(c.current().snoozed), [], "Refresh also reads the current snoozed page");

    for (const mode of ["unavailable", "malformed"]) {
        control("--mode", folder, mode); await c.owner.refresh();
        assert.equal(c.current().kind, "unavailable", "unread source never becomes empty success");
        assert.equal(Object.hasOwn(c.current(), "activeCount"), false);
    }
    control("--mode", folder, "ready"); await c.owner.refresh();
    const accepted = c.current();
    const envelope = { v: 1, gen: 0, revision: "a".repeat(64) };
    let packagePage = partialPage;
    const partial = client({ run: async (_file, argv) => ({ kind: "exited", code: 0, stderr: "", stdout: JSON.stringify(
        argv.includes("snoozed") ? { ...packagePage, rows: [] } : packagePage) }) });
    try {
        await partial.owner.setHome(folder);
        for (const page of [partialPage, { ...clearPage, unread, activeCount: 1, rows: [accepted.active[0]] }, clearPage]) {
            packagePage = page;
            await partial.owner.refresh();
            const frame = JSON.stringify({ ...envelope, type: "owner-asks", snapshot: partial.current() });
            const snapshot = plain(Protocol.accept(frame, "daemon").snapshot);
            assert.equal(snapshot.kind, "ready");
            assert.deepEqual(snapshot.active, plain(page.rows));
            assert.deepEqual(snapshot.unread, page.unread);
        }
    } finally { await partial.owner.close(); }

    for (const [direction, frame] of [
        ["shell", { type: "intent", intent: "owner-asks-refresh" }],
        ["shell", { type: "intent", intent: "owner-asks-page", view: "active", cursor: null, expectedRevision: accepted.revision }],
        ["shell", { type: "intent", intent: "owner-ask-action", request: reply }],
        ["daemon", { type: "owner-asks", snapshot: accepted }],
        ["daemon", { type: "owner-ask-answer", result: { v: 1, requestId: reply.requestId, kind: "unknown", state: null, cause: "The action was not confirmed." } }],
        ["daemon", { type: "owner-ask-answer", result: { v: 1, requestId: reply.requestId, kind: "not-sent", state: null, cause: "The session is locked." } }]
    ]) {
        const line = JSON.stringify({ ...envelope, ...frame });
        Protocol.accept(line, direction);
        assert.throws(() => Protocol.accept(line, direction === "shell" ? "daemon" : "shell"), "the other endpoint cannot produce this message");
        assert.throws(() => Protocol.accept(JSON.stringify({ ...envelope, ...frame, extra: true }), direction), "wire shape stays exact");
    }
    assert.throws(() => Protocol.ownerAskAnswer({ v: 1, requestId: "public", kind: "unknown", state: null, cause: "Not confirmed." }, "done"),
        "unknown is local transport state, never a fabricated public package acknowledgement");
    for (const mutate of [
        value => { value.active.push({ ...value.active[0] }); },
        value => { value.activeNextCursor = value.activeCursor = "same"; },
        value => { value.active[0].link.url = "file:///private"; },
        value => { value.active[0].link = { label: value.active[0].link.label }; },
        value => { value.active[0].actions.done = { allowed: false, reason: "" }; },
        value => { value.active[0].futureField = { label: "Used only by the package" }; }
    ]) {
        const value = JSON.parse(JSON.stringify(accepted)); mutate(value);
        assert.throws(() => Protocol.ownerAsksSnapshot(value));
    }
    const linked = accepted.active.find(row => row.link !== null);
    const mixed = { v: 1, homeId: "home", revision: "1", observedAt: new Date().toISOString(), activeCount: 2, snoozedCount: 0,
        rows: [linked, { ...linked, id: "unposted", link: null }], nextCursor: null, complete: true };
    assert.doesNotThrow(() => Protocol.ownerAsksPage(mixed, "active", null), "an ask never posted on a tracker has no link");
    const checking = { ...linked, state: "checking", statusText: "The asker is reviewing your answer." };
    const expected = { ...mixed, rows: [checking, mixed.rows[1]] };
    const extended = { ...expected, rows: [{ ...checking, futureField: { label: "Used only by the package" } }, mixed.rows[1]] };
    assert.deepEqual(plain(Protocol.ownerAsksPage(extended, "active", null)), expected);
    for (const askType of ["task", "decision"]) {
        const typed = { ...mixed, rows: [{ ...linked, askType }, mixed.rows[1]] };
        assert.deepEqual(plain(Protocol.ownerAsksPage(typed, "active", null)), typed, "the reader keeps the ask's " + askType + " type");
        assert.deepEqual(plain(Protocol.ownerAsksPage(typed, "active", null, true)), typed, "the wire carries the " + askType + " type");
    }
    for (const askType of ["", "Task", "question", null, 1])
        assert.throws(() => Protocol.ownerAsksPage({ ...mixed, rows: [{ ...linked, askType }], activeCount: 1 }, "active", null), /protocol=owner-ask-row$/);
    const invalidExtended = { ...extended, rows: [{ ...extended.rows[0], id: "" }, extended.rows[1]] };
    assert.throws(() => Protocol.ownerAsksPage(invalidExtended, "active", null), /protocol=owner-ask-row$/);
    assert.doesNotThrow(() => Protocol.ownerAsksPage({ ...mixed, observedAt: "2026-11-28T03:34:38.990240+00:00" }, "active", null),
        "the package can report an observation time with microsecond precision");
    // A synthetic bug report with the decision and Markdown example an ask can carry.
    const what = [
        "Choose a shorter title for the reading shelf card.",
        "",
        "**Bug:** The title of the reading shelf wraps on small catalog cards.",
        "At the narrow card width, the second line crowds the opening-hours label. The cards appear in a single row.",
        "",
        "**Recommended:** Use `Shared reading shelf` as the catalog title.",
        "",
        "**Alternative:** Keep `Community book exchange` and give the title room.",
        "The longer title pushes the opening-hours label down and out of alignment.",
        "",
        "**Decision:** Pick a catalog title that readers can understand on its own.",
        "The sample shows the catalog record for the reported card, including the text from the printed sign.",
        "Volunteers can compare the small card with the sign near the entrance before the next printing.",
        "",
        "```json",
        "{",
        '  "collection": "Shared reading shelf",',
        '  "location": "Library entrance",',
        '  "sign": "Take a book, leave a book",',
        '  "catalogTitle": "Shared reading shelf",',
        '  "access": "Open to all visitors during library hours",',
        '  "categories": ["Fiction", "Nonfiction", "Children\'s books"],',
        '  "additions": "Leave a book in good condition on the shelf",',
        '  "loans": "Take a book home without checking it out",',
        '  "returns": "Return books here or pass them along to someone else",',
        '  "capacity": "Leave enough room for visitors to browse",',
        '  "labels": "Use large, clear print for the shelf sign",',
        '  "audience": "Visitors who are new to the library or to book exchanges",',
        '  "examples": ["A paperback novel", "An illustrated guide", "A picture book"],',
        '  "hours": "Follow the posted library schedule",',
        '  "care": "Keep books away from the front door on rainy days",',
        '  "review": "Read the narrow card and check that the opening-hours label lines up with adjacent cards",',
        '  "sortOrder": "Group books by audience with the covers facing outward",',
        '  "overflow": "Set aside spare books to rotate onto the shelf when there is room",',
        '  "contacts": ["Library desk", "Volunteer coordinator"],',
        '  "supplies": ["Shelf labels", "Bookends", "Catalog cards"],',
        '  "placement": "Use a reachable shelf alongside the library notice board",',
        '  "reminder": "Compare the old and new cards side by side under the same display settings",',
        [
            '  "description": "The shared reading shelf is open to everyone.',
            "Visitors can take any book they would like to read, leave a book for someone else,",
            "or do both on different visits. Families can browse the shelf together and choose",
            "books to bring home. The library sorts the books from time to time so each section",
            "is easy to reach. Books scattered about may be returned to a shelf with room.",
            'The shelf has a mix of titles and will change as readers bring books from their own collections."'
        ].join(" "),
        "}",
        "```",
        "",
        "Reply with the catalog title to use on the fixed card."
    ].join("\n");
    const withWhat = what => ({ ...mixed, rows: [{ ...linked, what }, mixed.rows[1]] });
    assert.equal(Protocol.ownerAsksPage(withWhat(what), "active", null).rows[0].what, what);
    const separated = "First line\u2028Second line\u2029Another paragraph";
    assert.equal(Protocol.ownerAsksPage(withWhat(separated), "active", null).rows[0].what, separated);
    for (const invalid of ["", "text\u0000", "text\t", "text\r\n", "text\u007f", "text\u0085"])
        assert.throws(() => Protocol.ownerAsksPage(withWhat(invalid), "active", null), /protocol=owner-ask-row$/);
    const remainingBytes = 16 * 1024 - Buffer.byteLength(JSON.stringify(withWhat(what)));
    const atLimit = what + "é".repeat(Math.floor(remainingBytes / 2)) + "x".repeat(remainingBytes % 2);
    assert.equal(Protocol.ownerAsksPage(withWhat(atLimit), "active", null).rows[0].what, atLimit);
    assert.throws(() => Protocol.ownerAsksPage(withWhat(atLimit + "x"), "active", null), /protocol=owner-asks-page$/);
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
    await c.owner.close();
    assert.equal(c.time.timers.size, 0);

    const backlog = client();
    await backlog.owner.setHome(home("large-backlog", 70));
    assert.equal(backlog.current().activeCount, 70, "a legitimate backlog above64 is still browsable");
    assert.equal(backlog.current().active.length, 3);
    await backlog.owner.page("active", backlog.current().activeNextCursor, backlog.current().revision);
    assert.equal(backlog.current().active[0].id, "ask-3");
    assert.equal(backlog.current().activeCount, 70);
    await backlog.owner.close();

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
    const listCalls = () => fs.readFileSync(path.join(cadenceHome, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n")
        .map(JSON.parse).filter(call => call.argv[1] === "list").length;
    const listed = listCalls();
    await cadence.owner.refresh();
    assert.ok(listCalls() > listed, "Refresh reads at once while a periodic read is pending");
    assert.equal(cadence.time.pending(), 60000);
    await cadence.owner.close();
    assert.equal(cadence.time.timers.size, 0);

    const threadWarning = 'jarvis-session: owner-asks-failure={"detail":"The Slack threads could not be read.","key":["slack/slack","exit","1"]}';
    const redactionWarning = 'jarvis-session: owner-asks-failure={"detail":"unavailable","key":["owner-asks-presentation-threads","diagnostic-redaction-unavailable"]}';
    const askFailure = 'jarvis-session: owner-asks-failure={"detail":"The mailbox read timed out.","key":["mailbox/lane-mail","timeout","None"]}';
    const lockFailure = 'jarvis-session: owner-asks-failure={"detail":"The mailbox lock could not be acquired.","key":["mailbox/lane-mail","refusal","lock-failed"]}';
    const firstReadCause = "Your asks could not be read. Press Refresh to try again.";
    const recovering = client(), recoveringHome = home("recovering-list", 3);
    failList(recoveringHome, 1, '{"v":1,"kind":"unavailable","cause":"The mailbox read timed out."}\n',
        ["Unrelated child stderr", threadWarning, askFailure, "More unrelated child stderr", ""].join("\n"));
    await recovering.owner.setHome(recoveringHome);
    assert.deepEqual(recovering.current(), { kind: "unavailable", cause: firstReadCause });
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
    assert.equal(recovering.current().activeCount, 3);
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
    assert.deepEqual(exhausted.current(), { kind: "unavailable", cause: firstReadCause });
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
            return client({ publish: snapshot => h.root.publishOwnerAsks({ type: "owner-asks", snapshot }), answer: result => h.answer(result),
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
            assert.equal(control("--state", uncertainHome).rows.find(row => row.id === request.id).revision, "2", "fixture really acted");
            assert.equal(h.status.values.ownerAskAnswer.kind, "unknown", mode);
            assert.deepEqual(plain(h.status.values.ownerAskAnswer.request), original, "the caller cannot mutate canonical recovery");
            assert.equal(h.admit(request), "refused: owner-ask=unconfirmed");
            assert.equal(h.admit({ ...original, requestId: "new-identity", expectedRevision: "2" }), "refused: owner-ask=unconfirmed");
            control("--mode", uncertainHome, "unavailable");
            await uncertain.owner.refresh();
            assert.equal(h.status.values.ownerAsks.kind, "unavailable");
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
            assert.equal(h.status.values.ownerAsks.kind, "unavailable");
            control("--mode", uncertainHome, "ready");
            assert.equal(h.admit(original), "ok");
            assert.equal(h.sent.at(-1).operation.kind, "retry-pending");
            await h.work.at(-1);
            assert.equal(h.status.values.ownerAskAnswer.kind, "answered");
            assert.equal(h.status.values.ownerAskAnswer.result.kind, "accepted", "the restarted child reaches the package idempotency lookup");
            const state = control("--state", uncertainHome);
            assert.equal(state.rows.find(row => row.id === original.id).revision, "2", "retry does not apply the action twice");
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
    const clearNeedle = 'const asks = StatusPublication.write(shell.status, "ownerAsks", { kind: "reading" });';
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
    const bulky = JSON.parse(JSON.stringify(accepted));
    bulky.active = []; bulky.snoozed = [];
    for (const view of ["active", "snoozed"]) {
        for (let index = 0; index < 16; index++) bulky[view].push({ ...accepted.active[0], id: view + index,
            what: "W".repeat(200), state: view === "active" ? "open" : "snoozed",
            snoozedUntil: view === "active" ? null : new Date(Date.now() + 86400000).toISOString() });
        bulky[view + "Count"] = 16; bulky[view + "Cursor"] = null; bulky[view + "NextCursor"] = null;
    }
    Protocol.ownerAsksSnapshot(bulky);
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
    const quotaSource = fs.readFileSync(publicationFile, "utf8"), quotaNeedle = 'var OPTIONAL = ["ownerAsksAnswered", "ownerAsks"];';
    assert.equal(quotaSource.split(quotaNeedle).length, 2);
    fs.writeFileSync(path.join(mutationRoot, "StatusPublication.js"), quotaSource.replace(quotaNeedle, 'var OPTIONAL = ["ownerAsksAnswered"];'));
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

    // The console's answered questions: Service records each Reply the
    // package accepted, with the question and asker from the page it was
    // sent from, in shell memory under its home.
    const asked = { ...accepted.active[0], id: retainedRequest.id, what: "Q".repeat(250) + "\nSecond line",
        askedBy: { id: "overseer", name: "VGS overseer" } };
    const askPage = { ...accepted, active: [asked], snoozed: [], activeCount: 1, snoozedCount: 0,
        activeCursor: null, activeNextCursor: null, snoozedCursor: null, snoozedNextCursor: null };
    Protocol.ownerAsksSnapshot(askPage);
    const answeredRows = h => h.status.values.ownerAsksAnswered === undefined ? [] : plain(h.status.values.ownerAsksAnswered.rows);
    const answeredLogs = h => h.warnings.filter(line => line.startsWith("jarvis: owner-asks answered="));
    const priorRow = { requestId: "prior", id: "older-ask", what: "Earlier question?", askedBy: "Jarvis",
        askedAt: asked.askedAt, repliedAt: 1, text: "Earlier reply." };
    function sendReply(h, requestId, text = "One reply.") {
        assert.equal(h.admit({ ...retainedRequest, requestId, text }), "ok");
        assert.equal(h.answer({ ...receipt("accepted"), requestId }), true);
    }
    function answeredContract(source) {
        const h = service(source, { ownerAsks: askPage });
        const before = Date.now();
        sendReply(h, "answered-1", "🦉".repeat(600));
        const [row] = answeredRows(h);
        assert.ok(row.repliedAt >= before && row.repliedAt <= Date.now());
        assert.deepEqual({ ...row, repliedAt: 0 }, { requestId: "answered-1", id: retainedRequest.id, what: "Q".repeat(200),
            askedBy: "VGS overseer", askedAt: asked.askedAt, repliedAt: 0, text: "🦉".repeat(500) },
            "the question's first line and the reply, each cut whole characters short");
        assert.equal(h.status.values.ownerAsksAnswered.home, "");
        sendReply(h, "answered-1", "🦉".repeat(600));
        assert.deepEqual(answeredRows(h).map(held => held.requestId), ["answered-1"], "a replayed receipt records once");
    }
    answeredContract(serviceSource);
    for (const [action, kind] of [["reply", "refused"], ["reply", "not-sent"], ["reply", "unknown"], ["done", "accepted"], ["later", "accepted"]]) {
        const h = service(serviceSource, { ownerAsks: askPage });
        const request = { ...retainedRequest, requestId: action + "-" + kind, action, text: action === "reply" ? "One reply." : "",
            until: action === "later" ? new Date(Date.now() + 86400000).toISOString() : null };
        assert.equal(h.admit(request), "ok");
        h.answer({ ...receipt(kind), requestId: request.requestId,
            state: kind !== "accepted" ? null : action === "done" ? "checking" : action === "later" ? "snoozed" : "open" });
        assert.equal(h.status.values.ownerAsksAnswered, undefined, action + "/" + kind + " records nothing");
    }
    for (const [name, page] of [["off the page", { ...askPage, active: [{ ...asked, id: "another-ask" }] }],
        ["page reading", { kind: "reading" }], ["page released", null]]) {
        const h = service(serviceSource, { ownerAsks: page });
        sendReply(h, "unread-row");
        assert.equal(h.status.values.ownerAskAnswer.kind, "answered", name);
        assert.equal(h.status.values.ownerAsksAnswered, undefined, name);
        assert.deepEqual(answeredLogs(h), ["jarvis: owner-asks answered=unrecorded cause=row-unread"], name);
    }
    const many = service(serviceSource, { ownerAsks: askPage });
    for (let index = 1; index <= 21; index++) sendReply(many, "reply-" + index);
    const newest = Array.from({ length: 20 }, (_, index) => "reply-" + (21 - index));
    assert.deepEqual(answeredRows(many).map(row => row.requestId), newest, "the newest 20 replies stay");
    many.root.start();
    assert.deepEqual(answeredRows(many).map(row => row.requestId), newest, "a daemon restart keeps the record");
    const moved = service(serviceSource, { ownerAsks: askPage, ownerAsksAnswered: { home: "/elsewhere", rows: [priorRow] } });
    sendReply(moved, "after-move");
    assert.deepEqual([moved.status.values.ownerAsksAnswered.home, answeredRows(moved).map(row => row.requestId)], ["", ["after-move"]],
        "a write under another home starts fresh");
    // Near the core's cap: the answered operation fits, the longer record
    // does not, and the ask page keeps its place.
    const crowded = service(serviceSource, { ownerAsks: askPage, ownerAsksAnswered: { home: "", rows: [priorRow] } });
    const crowdedReceipt = { ...receipt("accepted"), requestId: "crowded" };
    assert.equal(crowded.admit({ ...retainedRequest, requestId: "crowded" }), "ok");
    const pending = plain(crowded.status.values.ownerAskAnswer);
    assert.equal(crowded.status.set("ownerAskAnswer", { ...pending, kind: "answered", result: crowdedReceipt }), "ok");
    fillStatus(crowded.status, (status, key, value) => status.set(key, value));
    assert.equal(crowded.status.set("ownerAskAnswer", pending), "ok");
    assert.equal(crowded.answer(crowdedReceipt), true);
    assert.equal(crowded.status.values.ownerAskAnswer.kind, "answered");
    assert.deepEqual(answeredRows(crowded), [priorRow], "a refused write keeps the previous list");
    assert.deepEqual(plain(crowded.status.values.ownerAsks), plain(askPage), "the record never releases the ask page");
    assert.deepEqual(answeredLogs(crowded), ["jarvis: owner-asks answered=refused"]);
    // The record holds at most 8 KiB of the shared quota, counted in UTF-8
    // as the core counts it, whatever the script: the oldest rows give way.
    const recordBytes = h => Buffer.byteLength(JSON.stringify(h.status.values.ownerAsksAnswered));
    const wideAsked = { ...asked, what: "語".repeat(250) };
    const widePage = { ...askPage, active: [wideAsked] };
    Protocol.ownerAsksSnapshot(widePage);
    const heavy = service(serviceSource, { ownerAsks: widePage });
    for (let index = 1; index <= 20; index++) sendReply(heavy, "heavy-" + index, "🦉".repeat(500));
    const heavyRows = answeredRows(heavy);
    assert.ok(heavyRows.length > 1 && heavyRows.length < 20, "the fixture reaches the byte bound before the row bound");
    assert.deepEqual(heavyRows.map(row => row.requestId), Array.from({ length: heavyRows.length }, (_, index) => "heavy-" + (20 - index)),
        "the newest rows stay");
    assert.ok(recordBytes(heavy) <= 8192, "the record stays within 8 KiB");
    assert.ok(8192 - recordBytes(heavy) <= Buffer.byteLength(JSON.stringify(heavyRows[0])), "only the rows past 8 KiB go");
    // Near the quota, a full conversation or a full ask page takes the
    // record's room: the record is released first, and both stay.
    const heavyRecord = plain(heavy.status.values.ownerAsksAnswered);
    for (const [key, grown, small] of [["conversation", fullConversation, Conversation.start()], ["ownerAsks", bulky, { kind: "reading" }]]) {
        const status = statusWith({ ownerAsks: bulky, conversation: fullConversation, ownerAsksAnswered: null });
        fillStatus(status, (held, name, value) => held.set(name, value));
        assert.equal(status.set(key, small), "ok");
        assert.equal(status.set("ownerAsksAnswered", heavyRecord), "ok");
        assert.equal(core.statusWrite(manifest, status.values, key, grown).ok, false, key + " needs the record's room");
        assert.equal(publication.write(status, key, grown), "ok", key);
        assert.deepEqual([plain(status.values.conversation), plain(status.values.ownerAsks), status.values.ownerAsksAnswered],
            [plain(fullConversation), plain(bulky), null], key + ": the record yields before the page");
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
            assert.equal(control("--state", target).revision, 1, "refusal has no effect");
            const calls = fs.readFileSync(path.join(target, ".owner-asks-fixture-calls.jsonl"), "utf8").trim().split("\n").map(JSON.parse);
            assert.equal(calls.filter(call => call.argv[1] !== "list").length, 1, "backend page state does not replace the package judge");
        } finally { await canonical.owner.close(); }
    }

    // Execute the shipped Service callback: a dead daemon must not leave
    // ready rows/counts that still invite a reply against its old source.
    function serviceEndContract(source) {
        const h = service(source, { ownerAsks: accepted });
        h.root.ended({ status: 0, code: 78 });
        assert.equal(h.status.values.ownerAsks.kind, "unavailable");
        assert.equal(Object.hasOwn(h.status.values.ownerAsks, "activeCount"), false, "a dead source publishes no canonical count");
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
    const endNeedle = 'if (!publishOwnerAsks({ type: "owner-asks", snapshot: { kind: "unavailable",';
    assert.equal(serviceSource.split(endNeedle).length, 2);
    assert.throws(() => serviceEndContract(serviceSource.replace(endNeedle, 'if (false && !publishOwnerAsks({ type: "owner-asks", snapshot: { kind: "unavailable",')),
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
    assert.equal(stale.snapshots.some(snapshot => snapshot.homeId === "late"), false);
    const closing = stale.owner.close();
    assert.equal(held[1].options.signal.aborted, true);
    held[1].resolve({ kind: "stopped", reason: "cancelled", stdout: "", stderr: "" });
    await second; await closing;
    assert.equal(stale.time.timers.size, 0);
    console.log("test-jarvis-owner-asks: ok");
})().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => fs.rmSync(root, { recursive: true, force: true }));
