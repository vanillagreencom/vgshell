#!/usr/bin/env node
// The Jarvis console's History list: History.entries filters, searches and
// orders conversations, coding tasks and problems, folds problems that say
// the same into one, and History.groups puts them under Today, This week and
// Earlier. Every refusal cause and every failed screen reading's reason the
// audit records has its own sentence.
// Exit 77: the Europe/Berlin zone the group bounds are read in is missing.
"use strict";
// The bounds fall on local midnight, so the zone is pinned before any Date
// is read; Berlin's 2026 change to summer time is on 29 March.
process.env.TZ = "Europe/Berlin";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const Module = require("node:module");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const PageReference = load(path.resolve(__dirname, "../shell/Commons/PageReference.js"));
const History = load(path.resolve(__dirname, "../shell/plugins/vgs.jarvis/History.js"), { "qs.Commons 1.0": { PageReference } });

const offset = iso => new Date(Date.parse(iso)).getTimezoneOffset();
if (offset("2026-01-15T12:00:00Z") !== -60 || offset("2026-07-15T12:00:00Z") !== -120) {
    console.error("test-jarvis-history: unavailable tz=Europe/Berlin");
    process.exit(77);
}
const at = Date.parse;
const plain = value => JSON.parse(JSON.stringify(value));

// A neutral world: one of each kind, on different days before Tuesday
// 31 March 2026, 12:00 in Berlin (CEST, UTC+2).
const failure = { time: "2026-03-27T21:59:59.000Z", tool: "files.delete", effect: "destructive", decision: "refuse",
    outcome: "cancelled", refusal: "identity", cause: null };
const world = {
    sessions: [
        { id: "s-today", title: "Plan the trip", started: at("2026-03-31T07:00:00Z"), expired: false,
            turns: [{ role: "user", text: "Plan the trip" }, { role: "assistant", text: "Here is a route." }] },
        { id: "s-old", title: "Old chat", started: at("2026-03-01T10:00:00Z"), expired: false,
            turns: [{ role: "user", text: "Old chat" }] }
    ],
    tasks: [{ id: "t-week", goal: "Fix the console", agent: "runtime", state: "done", failure: null,
        createdAt: at("2026-03-28T10:00:00Z"), endedAt: null }],
    problems: [failure]
};
const empty = { sessions: [], tasks: [], problems: [] };
const problemKey = "problem:Deleting a file was refused.\nThe request changed before approval.\nAsk Jarvis again";

// [kind, query, sources, keys newest first]
const filters = [
    ["all", "", world, ["conversation:s-today", "task:t-week", problemKey, "conversation:s-old"]],
    ["conversation", "", world, ["conversation:s-today", "conversation:s-old"]],
    ["task", "", world, ["task:t-week"]],
    ["problem", "", world, [problemKey]],
    ["all", "route", world, ["conversation:s-today"]],
    ["all", "nothing has these words", world, []],
    ...["all", "conversation", "task", "problem"].map(kind => [kind, "", empty, []])
];
for (const [kind, query, sources, keys] of filters) {
    const rows = plain(History.entries(sources, query, kind));
    const label = kind + " " + JSON.stringify(query);
    assert.deepEqual(rows.map(row => row.key), keys, label);
    assert.ok(rows.every(row => kind === "all" || row.kind === kind), label + ": only its kind");
    assert.ok(rows.every((row, index) => index === 0 || rows[index - 1].at >= row.at), label + ": newest first");
}
const shown = plain(History.entries(world, "", "all"));
assert.deepEqual(shown.map(row => row.at), [at("2026-03-31T07:00:00Z"),
    at("2026-03-28T10:00:00Z"), at("2026-03-27T21:59:59.000Z"), at("2026-03-01T10:00:00Z")], "each kind's time");
assert.equal(shown.find(row => row.kind === "problem").row.at, at(failure.time), "a problem carries its record's time");
assert.throws(() => History.entries(world, "", "tasks"), /^Error: jarvis history: kind="tasks" unexpected$/);

// Keys survive a republish: a task changes state, a newer task, another
// failure and a repeat of the first arrive, and every earlier row keeps its
// key.
const republished = plain(world);
republished.tasks[0].state = "failed";
republished.tasks.unshift({ ...republished.tasks[0], id: "t-new", createdAt: at("2026-03-31T09:00:00Z") });
republished.problems.unshift({ ...failure, time: "2026-03-31T08:30:00.000Z", tool: "files.move" }, { ...failure, time: "2026-03-31T08:00:00.000Z" });
const again = History.entries(republished, "", "all").map(row => row.key);
for (const key of shown.map(row => row.key)) assert.ok(again.includes(key), "key kept: " + key);
assert.equal(new Set(again).size, again.length, "keys are distinct");

// Problems that say the same fold into the newest one's place with their
// count and first time; one that differs in what was asked, in the cause or
// in the action stands apart, whatever order the rows come in.
const repeats = [
    { ...failure, time: "2026-03-31T09:30:00.000Z", refusal: "terminal-text", tool: "input.text" },
    { ...failure, time: "2026-03-31T09:00:00.000Z" },
    { ...failure, time: "2026-03-31T08:30:00.000Z", refusal: "close" },
    { ...failure, time: "2026-03-31T08:00:00.000Z", tool: "files.move" },
    { ...failure, time: "2026-03-27T10:00:00.000Z" },
    { ...failure, time: "2026-03-01T10:00:00.000Z" }
];
for (const rows of [repeats, repeats.slice().reverse()]) {
    const folded = plain(History.entries({ ...empty, problems: rows }, "", "problem"));
    assert.deepEqual(folded.map(({ at, row }) => [at, row.since, row.count]), [
        [at(repeats[0].time), at(repeats[0].time), 1], [at(repeats[1].time), at(repeats[5].time), 3],
        [at(repeats[2].time), at(repeats[2].time), 1], [at(repeats[3].time), at(repeats[3].time), 1]
    ], "only the three that say the same fold");
    assert.equal(folded[0].row.settings, true, "the one the owner can settle stands by itself");
    assert.deepEqual(plain(History.groups(folded, at("2026-03-31T10:00:00Z"))).map(group => [group.name, group.rows.length]), [["Today", 4]]);
    assert.deepEqual(plain(History.entries({ ...empty, problems: rows }, "moving a file", "all")).map(entry => entry.row.count), [1]);
    assert.deepEqual(plain(History.entries({ ...empty, problems: rows }, "changed before", "all")).map(entry => entry.row.count), [3, 1],
        "a search finds a fold whole");
}
// [count, since, at, the line's time], WORDED standing for Timestamp.text.
const worded = value => value;
for (const [count, since, last, line] of [
    [1, "4m ago", "4m ago", "4m ago"],
    [2, "4m ago", "4m ago", "2 times, 4m ago"],
    [8, "Fri 4 Dec, 00:17", "Fri 4 Dec, 01:43", "8 times, Fri 4 Dec, 00:17 to 01:43"],
    [3, "Thu 3 Dec, 23:50", "Fri 4 Dec, 00:10", "3 times, Thu 3 Dec, 23:50 to Fri 4 Dec, 00:10"],
    [3, "Fri 4 Dec, 00:10", "5m ago", "3 times, Fri 4 Dec, 00:10 to 5m ago"],
    [3, "50m ago", "5m ago", "3 times, 50m ago to 5m ago"],
    [8, "Fri 4 Dec, 12:17 AM", "Fri 4 Dec, 1:43 PM", "8 times, Fri 4 Dec, 12:17 AM to 1:43 PM"],
    [2, "Thu 3 Dec 2025, 11:50 PM", "Fri 4 Dec, 12:10 AM", "2 times, Thu 3 Dec 2025, 11:50 PM to Fri 4 Dec, 12:10 AM"],
    [2, "Today, 9:05 AM", "Today, 9:50 AM", "2 times, Today, 9:05 AM to 9:50 AM"],
    [2, "Yesterday, 23:50", "Today, 00:10", "2 times, Yesterday, 23:50 to Today, 00:10"]
]) assert.equal(History.problemTime({ count, since, at: last }, worded), line);

// The audit's own code lists, read by running its source with one more
// export, so a cause it starts to record without a sentence here fails.
const auditFile = path.resolve(__dirname, "../shell/plugins/vgs.jarvis/backend/Audit.js");
const audit = new Module(auditFile, module);
audit.filename = auditFile;
audit._compile(fs.readFileSync(auditFile, "utf8")
    + "\nmodule.exports = { refusals: [...ACTION_REFUSALS], releases: CONFIRM_REFUSALS, streams: STREAM_CAUSES,"
    + " visionReasons: VISION_REASONS, visionCommand: VISION_COMMAND.source, create, eventRecord };\n", auditFile);
const { refusals, releases, streams, visionReasons, visionCommand, create, eventRecord } = audit.exports;
const event = { kind: "action", gen: 1, op: 1, tool: "fleet.forward", args: {}, effect: "external", decision: "refuse",
    confirmed: "none", outcome: "cancelled" };
const recorded = change => {
    const row = eventRecord({ ...event, ...change }, failure.time);
    return History.problem({ ...row, refusal: row.refusal ?? null, cause: row.cause ?? null });
};
for (const cause of ["gate", "close", "protected-path"]) assert.ok(refusals.includes(cause), "the audit records " + cause);
const unnamed = recorded({ refusal: "planted: detail" });
assert.match(recorded({ refusal: "input-daemon-unavailable", tool: "input.click" }).body, /ydotoold.*ydotool/);
const helps = { "": 0, "Ask Jarvis again": 0, "Jarvis settings": 0 };
for (const refusal of refusals) {
    const shown = recorded({ refusal });
    assert.notEqual(shown.body, unnamed.body, "no sentence for refusal " + refusal);
    helps[shown.action]++;
    assert.equal(shown.settings, shown.action === "Jarvis settings", refusal);
}
assert.ok(Object.keys(helps).length === 3 && Object.values(helps).every(count => count > 0), JSON.stringify(helps));
for (const refusal of releases)
    assert.notEqual(recorded({ kind: "release", decision: "withhold", refusal }).body, unnamed.body, "no sentence for release refusal " + refusal);
for (const cause of streams)
    assert.equal(typeof recorded({ kind: "release", decision: "send", outcome: "failed", cause }).body, "string", "no sentence for stream cause " + cause);
// Each reason a failed screen reading stores, a program's ends spelled out
// from Audit's own pattern, goes through the writer, the wire judge and its
// sentence. An exit code stays in the store, and a word outside the set
// never crosses the wire.
const Protocol = load(path.resolve(__dirname, "../shell/plugins/vgs.jarvis/JarvisProtocol.js"));
const wired = row => Protocol.accept(JSON.stringify({ v: 1, type: "audit-failures", gen: 1, revision: "a".repeat(64), rows: [row] }), "daemon").rows[0];
const ends = /^\^\(([a-z|]+)\)-\(([^()]+)\)\$$/.exec(visionCommand);
const programs = ends[1].split("|").flatMap(name => ends[2].split("|").map(end => name + "-" + end.replace("[0-9]{1,3}", "127")));
assert.ok(programs.includes("tesseract-exit=127") && programs.includes("slurp-cancelled"), JSON.stringify(programs));
const state = fs.mkdtempSync(path.join(os.tmpdir(), "jarvis-history-"));
const writer = create({ state });
try {
    for (const reason of [...visionReasons, ...programs]) {
        assert.equal(writer.record({ ...event, tool: "vision.window", effect: "read", decision: "allow", outcome: "failed", reason }).kind, "recorded", reason);
        const row = wired(writer.failures().at(-1));
        assert.equal(row.cause, reason.replace("=127", ""));
        const shown = History.problem(row);
        assert.notEqual(shown.body, unnamed.body, "no sentence for reading reason " + reason);
        assert.notEqual(shown.title, "Voice stopped.", reason);
        assert.equal(shown.action, reason === "area-cancelled" ? ""
            : ["private-window", "ocr-unavailable", "policy-profile"].includes(reason) ? "Jarvis settings" : "Ask Jarvis again", reason);
        assert.throws(() => wired({ ...row, tool: "files.read" }), /audit-row/, "only a screen reading carries " + reason);
    }
    const row = writer.failures().at(-1);
    for (const cause of ["planted text", "grim-exit=1", "grim-planted"]) assert.throws(() => wired({ ...row, cause }), /audit-row/, cause);
} finally { writer.close(); fs.rmSync(state, { recursive: true, force: true }); }
// What the owner refused himself and what Jarvis never does offer no retry.
for (const [refusal, action] of [["cancel", ""], ["protected-path", ""], ["close", "Ask Jarvis again"], ["gate", "Ask Jarvis again"],
    ["terminal-text", "Jarvis settings"]]) assert.equal(recorded({ refusal }).action, action, refusal);

// [now, entry times, groups as [name, times]]. Each bound is planted on
// both sides; on and after the change to summer time a calendar day is not
// 24 hours, so a bound reckoned in hours lands an hour off local midnight.
const groups = [
    ["2026-03-31T10:00:00Z", [
        "2026-03-31T09:00:00Z", "2026-03-30T22:00:00.000Z", "2026-03-30T21:59:59.999Z",
        "2026-03-24T23:00:00.000Z", "2026-03-24T22:59:59.999Z"
    ], [
        ["Today", ["2026-03-31T09:00:00Z", "2026-03-30T22:00:00.000Z"]],
        ["This week", ["2026-03-30T21:59:59.999Z", "2026-03-24T23:00:00.000Z"]],
        ["Earlier", ["2026-03-24T22:59:59.999Z"]]
    ]],
    ["2026-03-29T10:00:00Z", ["2026-03-28T23:00:00.000Z", "2026-03-28T22:59:59.999Z"], [
        ["Today", ["2026-03-28T23:00:00.000Z"]],
        ["This week", ["2026-03-28T22:59:59.999Z"]]
    ]],
    ["2026-03-31T10:00:00Z", ["2026-03-01T10:00:00Z"], [["Earlier", ["2026-03-01T10:00:00Z"]]]],
    ["2026-03-31T10:00:00Z", ["2026-03-31T09:00:00Z"], [["Today", ["2026-03-31T09:00:00Z"]]]],
    ["2026-03-31T10:00:00Z", [], []]
];
for (const [now, times, expected] of groups) {
    const rows = times.map(time => ({ key: time, at: at(time) }));
    assert.deepEqual(plain(History.groups(rows, at(now))).map(group => [group.name, group.rows.map(row => row.key)]), expected, now);
}

console.log("test-jarvis-history: ok");
