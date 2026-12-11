#!/usr/bin/env node
// The Jarvis console's History list: History.entries filters, searches and
// orders conversations, coding tasks, problems and answered questions, and
// History.groups puts them under Today, This week and Earlier.
// Exit 77: the Europe/Berlin zone the group bounds are read in is missing.
"use strict";
// The bounds fall on local midnight, so the zone is pinned before any Date
// is read; Berlin's 2026 change to summer time is on 29 March.
process.env.TZ = "Europe/Berlin";
const assert = require("node:assert/strict");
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
    problems: [failure],
    answered: [{ requestId: "r-1", id: "tracker-design", what: "Which colour for the header?", askedBy: "VGS overseer",
        askedAt: "2026-03-30T08:00:00Z", repliedAt: at("2026-03-30T09:00:00Z"), text: "Use the accent." }]
};
const empty = { sessions: [], tasks: [], problems: [], answered: [] };
const problemKey = "problem:" + at("2026-03-27T21:59:59.000Z") + ":Deleting a file was refused.";

// [kind, query, sources, keys newest first]
const filters = [
    ["all", "", world, ["conversation:s-today", "answered:r-1", "task:t-week", problemKey, "conversation:s-old"]],
    ["conversation", "", world, ["conversation:s-today", "conversation:s-old"]],
    ["task", "", world, ["task:t-week"]],
    ["problem", "", world, [problemKey]],
    ["answered", "", world, ["answered:r-1"]],
    ["answered", "colour", world, ["answered:r-1"]],
    ["answered", "overseer", world, ["answered:r-1"]],
    ["answered", "accent", world, ["answered:r-1"]],
    ["all", "accent", world, ["answered:r-1"]],
    ["all", "route", world, ["conversation:s-today"]],
    ["all", "nothing has these words", world, []],
    ...["all", "conversation", "task", "problem", "answered"].map(kind => [kind, "", empty, []])
];
for (const [kind, query, sources, keys] of filters) {
    const rows = plain(History.entries(sources, query, kind));
    const label = kind + " " + JSON.stringify(query);
    assert.deepEqual(rows.map(row => row.key), keys, label);
    assert.ok(rows.every(row => kind === "all" || row.kind === kind), label + ": only its kind");
    assert.ok(rows.every((row, index) => index === 0 || rows[index - 1].at >= row.at), label + ": newest first");
}
const shown = plain(History.entries(world, "", "all"));
assert.deepEqual(shown.map(row => row.at), [at("2026-03-31T07:00:00Z"), at("2026-03-30T09:00:00Z"),
    at("2026-03-28T10:00:00Z"), at("2026-03-27T21:59:59.000Z"), at("2026-03-01T10:00:00Z")], "each kind's time");
assert.equal(shown.find(row => row.kind === "problem").row.at, at(failure.time), "a problem carries its record's time");
assert.throws(() => History.entries(world, "", "tasks"), /^Error: jarvis history: kind="tasks" unexpected$/);

// Keys survive a republish: a task changes state, a newer task and a newer
// failure arrive, and every earlier row keeps its key.
const republished = plain(world);
republished.tasks[0].state = "failed";
republished.tasks.unshift({ ...republished.tasks[0], id: "t-new", createdAt: at("2026-03-31T09:00:00Z") });
republished.problems.unshift({ ...failure, time: "2026-03-31T08:00:00.000Z" });
const again = History.entries(republished, "", "all").map(row => row.key);
for (const key of shown.map(row => row.key)) assert.ok(again.includes(key), "key kept: " + key);
assert.equal(new Set(again).size, again.length, "keys are distinct");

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

// [record, home, rows]: the record shows only under the home it was written for.
const record = { home: "/home/a", rows: world.answered };
for (const [held, home, rows] of [
    [record, "/home/a", world.answered], [record, "/home/b", []], [undefined, "/home/a", []], [null, "/home/a", []]
]) assert.deepEqual(plain(History.answered(held, home)), plain(rows), JSON.stringify([held, home]));

console.log("test-jarvis-history: ok");
