#!/usr/bin/env node
// Test-only package command, copied to HOME/.agents/skills/jarvis/scripts/jarvis-session.
// --seed HOME [COUNT], --state HOME, --mode HOME MODE, --verify HOME ID and
// --answer HOME ID TEXT are fixture controls. --verify closes a task, as
// its asker does, and --answer is an answer the owner gave in Slack, which
// leaves the task open. MODE "partial" answers the seeded rows with
// repeated unread source summaries, as a package that could not reach
// every mailbox does, "partial-slow" takes ten seconds over it, so a
// capture can show the read running, "older" is a package without the answered view, and
// "refuse" refuses every action as a changed list. Product callers use only
// the actual owner-asks CLI and the main's `main-host --get` and
// `status --main`. The answers follow the package's references/owner-asks.md.
"use strict";
const fs = require("node:fs"), path = require("node:path");
const args = process.argv.slice(2);
const output = value => process.stdout.write(JSON.stringify(value) + "\n");
const fileAt = home => path.join(home, ".owner-asks-fixture.json");
const callsAt = home => path.join(home, ".owner-asks-fixture-calls.jsonl");
function write(home, value) {
    fs.writeFileSync(fileAt(home) + ".next", JSON.stringify(value), { mode: 0o600 });
    fs.renameSync(fileAt(home) + ".next", fileAt(home));
}
const slack = name => ({ kind: "slack", label: "Slack thread", url: "https://example.slack.com/archives/C0FIXTURE/" + name });
const linear = id => ({ kind: "linear", label: "Owner Task issue", url: "https://linear.app/vanillagreen/issue/" + id });
function seed(home, count = 3) {
    fs.mkdirSync(home, { recursive: true });
    const ago = hours => new Date(Date.now() - hours * 3600000).toISOString();
    const allowed = { allowed: true, reason: "" };
    const common = { askedAt: ago(1), state: "open", snoozedUntil: null, link: null,
        actions: { reply: allowed, done: allowed, later: allowed } };
    // A row's own `link` is the legacy one, which `links` replaces.
    const rows = [
        { id: "jarvis-briefing", kind: "jarvis-ask", askType: "decision", what: "Choose the voice for tomorrow's briefing",
            askedBy: { id: "jarvis", name: "Jarvis" }, link: { label: "Briefing thread", url: "https://example.invalid/briefing" } },
        // A reserved approval: only its Slack thread settles it.
        { id: "tracker-design", kind: "jarvis-ask", askType: "decision", what: "Review the console design",
            askedBy: { id: "overseer", name: "kendex overseer" }, links: [slack("p1"), linear("VGS-2185")],
            statusText: "Reply in the Slack thread with one of the offered options." },
        // The one task, which Mark done answers.
        { id: "fleet-update", kind: "jarvis-ask", askType: "task", title: "Restart px13 after its update",
            what: "Restart px13 after its update\n\nThe update waits for a restart. Save your work first.\n\nCompletion evidence: px13 answers after its restart.",
            askedBy: { id: "overseer", name: "vgs overseer" }, links: [linear("VGS-2186")] }
    ];
    for (let i = rows.length; i < count; i++) rows.push({ ...rows[0], id: "ask-" + i, what: "Review ask " + i });
    const answered = count === 0 ? [] : [
        { id: "closed-slack", kind: "jarvis-ask", askType: "decision", what: "Which folder holds the release notes?", askedBy: { id: "overseer", name: "vgs overseer" },
            askedAt: ago(30), link: null, links: [slack("p2")], answer: { text: "Use docs/releases.", at: ago(26), channel: "slack" } },
        { id: "closed-console", kind: "jarvis-ask", askType: "task", what: "Sign in to the package registry", askedBy: { id: "jarvis", name: "Jarvis" },
            askedAt: ago(52), link: null, answer: { text: "", at: ago(50), channel: "console" } }
    ];
    // A list seeded over another is a change of that list.
    const revision = fs.existsSync(fileAt(home)) ? JSON.parse(fs.readFileSync(fileAt(home), "utf8")).revision + 1 : 1;
    write(home, { revision, mode: "ready", receipts: {}, answered, rows: rows.slice(0, count).map(row => ({ ...common, ...row, threadRef: "thread:" + row.id })) });
    fs.writeFileSync(callsAt(home), "", { mode: 0o600 });
}
if (args[0] === "--seed") { seed(args[1], args[2] === undefined ? 3 : Number(args[2])); process.exit(0); }
if (args[0] === "--state") { output(JSON.parse(fs.readFileSync(fileAt(args[1]), "utf8"))); process.exit(0); }
// What the answered view keeps of ROW, under ANSWER.
function answeredRow(row, answer) {
    const kept = Object.fromEntries(["id", "kind", "what", "askedBy", "askedAt", "link", "links", "askType", "title", "summary"]
        .filter(key => row[key] !== undefined).map(key => [key, row[key]]));
    return { ...kept, answer };
}
function keepAnswer(state, row, text, channel) {
    const answer = { text, at: new Date().toISOString(), channel };
    state.answered = [answeredRow(row, answer)].concat(state.answered.filter(held => held.id !== row.id));
    return answer;
}
if (["--mode", "--verify", "--answer"].includes(args[0])) {
    const home = args[1], state = JSON.parse(fs.readFileSync(fileAt(home), "utf8"));
    if (args[0] === "--mode") state.mode = args[2];
    else if (args[0] === "--answer") { keepAnswer(state, state.rows.find(row => row.id === args[2]), args[3], "slack"); state.revision++; }
    else { state.rows = state.rows.filter(row => row.id !== args[2]); state.revision++; }
    write(home, state); process.exit(0);
}
const home = args.includes("--home") ? args[args.indexOf("--home") + 1] : null;
// The package of a main answers `main-host --get` with an empty
// JARVIS_MAIN_HOST and `status --main` with its role alone, as
// satellite-package.py stands in for it; any other answer reads as a
// package that did not answer (Satellite.js read).
if (args[0] === "main-host" && args.includes("--get")) {
    output({ JARVIS_MAIN_HOST: "" });
    process.exit(0);
}
if (args[0] === "status" && args.includes("--main")) {
    output({ v: 1, role: "main" });
    process.exit(0);
}
if (args[0] !== "owner-asks") {
    output({ v: 1, state: "stopped", reason: "never-started", detail: "", home, harness: null, account: null });
    process.exit(0);
}
if (home === null) process.exit(2);
const state = JSON.parse(fs.readFileSync(fileAt(home), "utf8"));
const verb = args[1];
const input = verb === "list" ? null : JSON.parse(fs.readFileSync(0, "utf8"));
fs.appendFileSync(callsAt(home), JSON.stringify({ argv: args, input }) + "\n");
if (state.mode === "unavailable") { output({ v: 1, kind: "unavailable", cause: "The owner-asks route is unavailable." }); process.exit(2); }
// Within the protocol's nine summaries: eight sources and one overflow.
const UNREAD = [...Array(6).fill("ssh:admin@vg-control · mailbox-read · timeout"),
    ...Array(2).fill("ssh:admin@vg-build · mailbox-read · refused"), "3 more unread sources"];
if (state.mode === "malformed") { process.stdout.write("unreadable\n"); process.exit(0); }
if (verb === "list") {
    if (state.mode === "partial-slow") Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 10000);
    const view = args[args.indexOf("--view") + 1];
    if (view === "answered" && state.mode === "older") { process.stderr.write("jarvis-session: arguments=invalid\n"); process.exit(2); }
    const revision = String(state.revision);
    const rows = (view === "answered" ? state.answered.map(row => ({ ...row, state: "answered" }))
        : state.rows.filter(row => (row.state === "snoozed") === (view === "snoozed"))).map(row => ({ ...row, revision }));
    const cursor = args.includes("--cursor") ? args[args.indexOf("--cursor") + 1] : null;
    const at = cursor === null ? 0 : Number(cursor.split(":")[1]);
    if (cursor !== null && cursor.split(":")[0] !== revision) { output({ v: 1, kind: "unavailable", cause: "The page cursor is stale or invalid; refresh from the first page." }); process.exit(1); }
    const page = rows.slice(at, at + 3);
    const next = at + page.length < rows.length ? revision + ":" + (at + page.length) : null;
    output({ v: 1, homeId: "fixture-home", revision, observedAt: new Date().toISOString(),
        activeCount: state.rows.filter(row => row.state !== "snoozed").length,
        snoozedCount: state.rows.filter(row => row.state === "snoozed").length, rows: page, nextCursor: next, complete: next === null,
        ...(state.mode.startsWith("partial") ? { unread: UNREAD } : {}) });
} else {
    if (state.receipts[input.requestId] !== undefined) { output(state.receipts[input.requestId]); process.exit(0); }
    const id = args[args.indexOf("--id") + 1], row = state.rows.find(row => row.id === id);
    let receipt;
    if (!row || String(state.revision) !== input.expectedRevision || state.mode === "refuse") receipt = { v: 1, requestId: input.requestId, kind: "refused", state: row ? row.state : null, cause: "The ask list changed; refresh it before acting." };
    else if (!row.actions[verb].allowed) receipt = { v: 1, requestId: input.requestId, kind: "refused", state: row.state, cause: row.actions[verb].reason };
    else if (verb === "later" && Date.parse(input.until) <= Date.now()) receipt = { v: 1, requestId: input.requestId, kind: "refused", state: row.state, cause: "Choose a future date and time." };
    else {
        state.revision++;
        if (verb === "later") { row.state = "snoozed"; row.snoozedUntil = input.until; }
        else if (verb === "reply" || verb === "done") {
            const { text, at } = keepAnswer(state, row, input.text, "console");
            Object.assign(row, { state: "checking", snoozedUntil: null, answer: { text, at } });
        } else process.exit(2);
        receipt = { v: 1, requestId: input.requestId, kind: "accepted", state: row.state, cause: "" };
    }
    state.receipts[input.requestId] = receipt;
    write(home, state);
    if (state.mode === "receipt-malformed") { process.stdout.write("unreadable\n"); process.exit(0); }
    if (state.mode === "receipt-timeout") {
        process.stderr.write("fixture: receipt-written\n");
        setInterval(() => {}, 1000);
        return;
    }
    output(receipt);
}
