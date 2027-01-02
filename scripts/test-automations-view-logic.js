#!/usr/bin/env node
// The Automations window's UI decisions: draft defaults, Google-Calendar
// preset mapping including Once, friendly validation, templates, duplicate
// naming and history grouping. Controls at the end edit a copy of the view
// judge and require this suite to fail on each copy.
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const modules = { "qs.Commons 1.0": { Duration: load(path.join(__dirname, "..", "shell", "Commons", "Duration.js")) } };

const repo = path.join(__dirname, "..");
const logicFile = path.join(repo, "shell/plugins/vgs.automations/AutomationsLogic.js");
const viewFile = path.join(repo, "shell/plugins/vgs.automations/AutomationsViewLogic.js");

function same(got, want, message) {
    assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message || JSON.stringify(want));
}

function run(view, logic) {
    assert.match(view.networkExplanation({ diagnostic: "unavailable" }), /could not check.*connection.*cancel/i);
    assert.equal(view.networkExplanation(null), "");
    assert.equal(view.networkExplanation({ diagnostic: "offline" }), "");
    assert.match(view.historySecondary({ startedAt: 0, durationMs: null, outcome: "vanished" }, logic), /check.*before.*again/i);
    assert.match(view.transcriptProblem("refused: tui=transcript reason=busy"), /open.*close/i);
    assert.match(view.transcriptProblem("refused: transcript=missing"), /no output.*another run/i);
    assert.doesNotMatch(view.transcriptProblem("refused: private-path"), /private-path/);
    const source = fs.readFileSync(path.join(path.dirname(viewFile), "Window.qml"), "utf8");
    const requests = [];
    const window = {
        View: view, shell: { tui: { run(name, args) { requests.push([name, args]); return "refused: private-path"; } } }
    };
    for (const name of ["openTranscript", "setNotice"])
        vm.runInNewContext(source.match(new RegExp("    function " + name + "\\([^]*?\\n    \\}"))[0], window);
    assert.equal(window.openTranscript(""), "refused: transcript=missing");
    assert.equal(requests.length, 0);
    assert.match(window.notice.text, /no output.*History/i);
    assert.equal(window.openTranscript("/example/run"), "refused: private-path");
    same(requests, [["transcript", ["/example/run"]]]);
    assert.doesNotMatch(JSON.stringify(window.notice), /private-path/);
    assert.equal(view.outcomeLabel("failed-start"), "Could not start");
    assert.equal(view.outcomeLabel("timeout"), "Time limit reached");
    assert.equal(view.outcomeLabel("unexpected: reason=unknown"), "Result unavailable");
    const now = Date.parse("2026-01-05T08:15:00Z");
    const historyStartedAt = new Date(2026, 0, 5, 8, 15).getTime();
    for (const [durationMs, text] of [[null, "Running"], [undefined, "Running"], [0, "0s"], [1500, "2s"], [61000, "1m 1s"], [3661000, "1h 1m"], [345600000, "4d 0h"]])
        assert.equal(view.historySecondary({ startedAt: historyStartedAt, durationMs }, logic), "Mon 5 Jan 08:15 · " + text);
    // A skipped run says why: [outcome, reason, the text after the duration].
    for (const [outcome, reason, suffix] of [["skipped", "network-offline-late", " · No internet connection"], ["skipped", "network-dns", " · The network was not ready"],
        ["skipped", "cancelled-before-start", " · Cancelled before it started"], ["skipped", "paused", ""], ["failed", "network-dns", ""], ["failed", "", ""]]) {
        const ran = { startedAt: historyStartedAt, durationMs: 1500, outcome, reason };
        assert.equal(view.historySecondary(ran, logic), "Mon 5 Jan 08:15 · 2s" + suffix, "history: " + outcome + " " + reason);
        assert.equal(view.lastRunText(ran, logic), view.outcomeLabel(outcome) + " 08:15" + suffix, "last run: " + outcome + " " + reason);
    }
    assert.equal(view.lastRunText(null, logic), "No runs");
    const draft = view.blankDraft(now, logic);
    assert.equal(draft.start, "2026-01-05");
    assert.equal(draft.times.length, 1);
    assert.equal(draft.zone, "local");
    assert.equal(draft.preset, "weekdays");
    assert.equal(draft.requiresNetwork, true);

    const once = view.blankDraft(now, logic);
    once.name = "Once";
    once.command = "true";
    once.preset = "once";
    once.times = ["09:00"];
    same(view.scheduleFromDraft(once, logic), {
        frequency: "daily",
        interval: 1,
        times: ["09:00"],
        start: "2026-01-05",
        end: { type: "count", count: 1 }
    }, "Once is expressed as one counted occurrence");
    assert.equal(view.validation(once, logic, now).ok, true);
    const pastOnce = view.clone(once);
    pastOnce.times = ["00:00"];
    const pastOnceValidation = view.validation(pastOnce, logic, now);
    assert.equal(pastOnceValidation.ok, false, "a Once already past is refused, since it would never run");
    same(Object.keys(pastOnceValidation.errors), ["schedule"], "the Once error belongs to the schedule");
    assert.equal(view.summary(once, logic), "Once on Monday 5 January 2026 at 09:00");

    const utcOnce = view.clone(once);
    utcOnce.zone = "utc";
    assert.equal(view.scheduleFromDraft(utcOnce, logic).zone, "utc", "the selected zone reaches the engine schedule");
    assert.equal("zone" in view.scheduleFromDraft(once, logic), false, "local stays the absent-zone default");
    let summaryZone = "";
    const summaryLogic = Object.create(logic);
    summaryLogic.summaryText = schedule => { summaryZone = schedule.zone; return "engine summary"; };
    assert.equal(view.summary(utcOnce, summaryLogic), "engine summary");
    assert.equal(summaryZone, "utc", "the engine owns the schedule summary's zone interpretation");

    const invalid = view.blankDraft(now, logic);
    invalid.command = " ";
    invalid.times = [];
    invalid.endType = "date";
    invalid.endDate = "2026-01-04";
    const errors = view.validation(invalid, logic, now).errors;
    assert.ok(Object.keys(errors).includes("command"), "a blank command is refused");
    assert.equal(errors.times, "Add at least one time.");
    assert.ok(Object.keys(errors).includes("end"), "an end date in the past is refused");

    const custom = view.blankDraft(now, logic);
    custom.command = "true";
    custom.preset = "custom";
    custom.frequency = "weekly";
    custom.interval = 2;
    custom.weekdays = ["fri", "mon"];
    custom.times = ["17:30", "09:00"].sort();
    const schedule = view.scheduleFromDraft(custom, logic);
    same(schedule.weekdays, ["fri", "mon"], "custom keeps the weekday choices the chip group owns");
    assert.equal(logic.scheduleError(schedule), "");
    custom.frequency = "yearly";
    custom.yearlyMonth = 3;
    custom.yearlyDay = 15;
    same(view.scheduleFromDraft(custom, logic).yearly, { month: 3, day: 15 }, "custom yearly keeps its month and day");
    custom.frequency = "weekly";

    const row = {
        id: "backup",
        name: "Backup",
        command: "true",
        enabled: true,
        timeoutSeconds: 60,
        catchUp: false,
        requiresNetwork: false,
        workingDirectory: "",
        notifyEveryRun: false,
        schedule: logic.presetSchedule("weekly", "2026-01-05", "09:00")
    };
    assert.equal(view.draftFromAutomation(Object.assign({}, row, { schedule: logic.presetSchedule("weekly", "2026-01-05", "09:00") }), logic).preset, "weekly", "a weekly preset matches its start weekday");
    assert.equal(view.draftFromAutomation(Object.assign({}, row, { schedule: { frequency: "weekly", interval: 1, weekdays: ["fri"], times: ["09:00"], start: "2026-01-05", end: { type: "never" } } }), logic).preset, "custom", "a weekly rule on another weekday is custom");
    assert.equal(view.draftFromAutomation(Object.assign({}, row, { schedule: { frequency: "monthly", interval: 1, monthly: { by: "date", day: 9 }, times: ["09:00"], start: "2026-01-05", end: { type: "never" } } }), logic).preset, "custom", "a monthly date on another day is custom");
    assert.equal(view.draftFromAutomation(Object.assign({}, row, { schedule: { frequency: "yearly", interval: 1, yearly: { month: 2, day: 5 }, times: ["09:00"], start: "2026-01-05", end: { type: "never" } } }), logic).preset, "custom", "a yearly rule on another date is custom");
    assert.equal(view.draftFromAutomation(Object.assign({}, row, { schedule: { frequency: "weekly", interval: 1, weekdays: ["fri"], times: ["09:00"], start: "2026-01-05", end: { type: "count", count: 1 } } }), logic).preset, "custom", "one later occurrence is custom, not Once");

    // A saved every-10-minutes record reopens as a Custom rule with no
    // times and rebuilds the schedule it was saved with.
    const tenMinutes = { frequency: "minutely", interval: 10, start: "2026-01-05", end: { type: "date", date: "2026-02-01" } };
    const reopened = view.draftFromAutomation(Object.assign({}, row, { schedule: tenMinutes }), logic);
    same([reopened.preset, reopened.frequency, reopened.interval, reopened.endType, reopened.endDate], ["custom", "minutely", 10, "date", "2026-02-01"], "the editor shows the saved interval rule");
    same(view.scheduleFromDraft(reopened, logic), tenMinutes, "the reopened legacy schedule keeps local time");
    const untimed = view.clone(reopened);
    untimed.times = [];
    const checked = view.validation(untimed, logic, now);
    same([checked.ok, checked.errors], [true, {}], "an interval rule needs no time of day");
    assert.equal(view.summary(untimed, logic), "Every 10 minutes, until 1 February 2026");
    const utcInterval = view.clone(reopened);
    utcInterval.zone = "utc";
    assert.equal(view.scheduleFromDraft(utcInterval, logic).zone, "utc", "an interval rule keeps its selected time zone");
    const legacySchedule = { frequency: "monthly", interval: 1, monthly: { by: "date", day: 1 }, times: ["00:00"], start: "2026-01-01", end: { type: "never" } };
    const legacyDraft = view.draftFromAutomation(Object.assign({}, row, { schedule: legacySchedule }), logic);
    assert.equal(legacyDraft.zone, "local", "a saved schedule without a zone reopens as local");
    const utcSchedule = Object.assign({}, legacySchedule, { zone: "utc" });
    const utcDraft = view.draftFromAutomation(Object.assign({}, row, { schedule: utcSchedule }), logic);
    assert.equal(utcDraft.zone, "utc", "a saved UTC schedule reopens with its zone");
    assert.equal(view.scheduleFromDraft(utcDraft, logic).zone, "utc", "editing preserves a saved UTC zone");
    const occurrence = Date.parse("2026-11-01T00:00:00Z");
    const local = new Date(occurrence);
    const weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    const localTime = (local.getHours() < 10 ? "0" : "") + local.getHours() + ":" + (local.getMinutes() < 10 ? "0" : "") + local.getMinutes();
    assert.equal(view.formatWhen(occurrence), weekdays[(local.getDay() + 6) % 7] + " " + local.getDate() + " " + months[local.getMonth()] + " " + localTime, "preview instants display in the user's local time");
    same(view.frequencyChoices(logic).map(c => [c.label, c.value]), [["seconds", "secondly"], ["minutes", "minutely"], ["hours", "hourly"], ["days", "daily"], ["weeks", "weekly"], ["months", "monthly"], ["years", "yearly"]], "Repeat every lists the judge's frequencies");
    same(logic.INTERVAL_STEPS.secondly, [10, 15, 20, 30], "the editor's seconds steps");
    const secondsSchedule = { frequency: "secondly", interval: 30, start: "2026-01-05", end: { type: "never" }, zone: "utc" };
    const secondsDraft = view.draftFromAutomation(Object.assign({}, row, { schedule: secondsSchedule }), logic);
    same([secondsDraft.preset, secondsDraft.frequency, secondsDraft.interval], ["custom", "secondly", 30], "seconds reopen in the Custom controls");
    same(view.scheduleFromDraft(secondsDraft, logic), secondsSchedule, "seconds round-trip without times");
    assert.equal(view.validation(secondsDraft, logic, now).ok, true);
    assert.equal(view.summary(secondsDraft, logic), "Every 30 seconds");
    // A rest set through the command survives an edit in the window, and a
    // rule saved without one keeps no rest key.
    assert.equal(secondsDraft.rest, 0, "a rule saved without a rest reopens with 0");
    assert.equal("rest" in view.scheduleFromDraft(secondsDraft, logic), false, "a rest of 0 stays the absent default");
    const restingSchedule = Object.assign({}, secondsSchedule, { interval: 10, rest: 30 });
    const restingRow = Object.assign({}, row, { schedule: restingSchedule });
    const restingDraft = view.draftFromAutomation(restingRow, logic);
    same([restingDraft.preset, restingDraft.rest], ["custom", 30], "a rule with a rest reopens with it");
    same(view.definitionFromDraft(Object.assign(view.clone(restingDraft), { name: "Renamed" }), logic).schedule, restingSchedule, "an edit in the window keeps the rest");
    assert.equal(view.summary(restingDraft, logic), "Every 10 seconds, at least 30 seconds after the last run ends");
    assert.equal(view.validation(restingDraft, logic, now).ok, true);
    // A rest above the judge's limit is the Rest field's error, not the
    // rule's.
    for (const [name, rest, keys] of [
        ["the limit", logic.REST_MAX, []],
        ["one second over the limit", logic.REST_MAX + 1, ["rest"]],
        ["the five digits the field takes", 99999, ["rest"]]
    ])
        same(Object.keys(view.validation(Object.assign(view.clone(restingDraft), { rest: rest }), logic, now).errors), keys, "a rest at " + name);
    assert.equal(view.draftChanged(restingDraft, restingRow, logic), false, "a reopened rest is no change");
    assert.equal(view.draftChanged(Object.assign(view.clone(restingDraft), { rest: 45 }), restingRow, logic), true, "a new rest is a change to save");
    assert.equal("rest" in view.scheduleFromDraft(Object.assign(view.clone(restingDraft), { frequency: "daily", interval: 1, times: ["09:00"] }), logic), false, "a day rule takes no rest");
    const secondRuns = logic.nextOccurrences(secondsSchedule, now, 3);
    same(secondRuns, [now + 30000, now + 60000, now + 90000], "the next-run preview advances every 30 seconds");
    for (const [offset, suffix] of [[0, ":00"], [30000, ":30"]])
        assert.equal(view.formatWhen(now + offset, true), view.formatWhen(now + offset) + suffix, "seconds are visible in the preview, including zero");
    const counted = Object.assign(view.clone(custom), { interval: 2, endType: "count" });
    same(view.frequencyChanges(counted, "secondly", logic), [["frequency", "secondly"], ["interval", 10], ["endType", "never"]], "seconds select an allowed step and drop a counted end");
    same(view.frequencyChanges(Object.assign(view.clone(custom), { interval: 30 }), "secondly", logic), [["frequency", "secondly"]], "seconds preserve an allowed step");
    same(view.frequencyChanges(counted, "minutely", logic), [["frequency", "minutely"], ["endType", "never"]], "minutes keep a step of 2 and drop the end after N runs");
    same(view.frequencyChanges(Object.assign(view.clone(custom), { interval: 7 }), "hourly", logic), [["frequency", "hourly"], ["interval", 1]], "hours take a step when 7 is none");
    same(view.frequencyChanges(counted, "daily", logic), [["frequency", "daily"]], "days keep the interval and the end");

    for (const requiresNetwork of [false, true]) {
        const networkRow = Object.assign({}, row, { requiresNetwork });
        const networkDraft = view.draftFromAutomation(networkRow, logic);
        assert.equal(networkDraft.requiresNetwork, requiresNetwork);
        assert.equal(view.definitionFromDraft(networkDraft, logic).requiresNetwork, requiresNetwork);
        assert.equal(view.duplicateDraft(networkRow, [], logic).requiresNetwork, requiresNetwork);
    }
    const copy = view.duplicateDraft(row, ["Backup copy"], logic);
    assert.equal(copy.name, "Backup copy 2");
    assert.equal(copy.saved, false);
    assert.equal(copy.enabled, false);

    const templated = view.templateDraft(view.TEMPLATES[0], now, logic);
    assert.equal(templated.name, "Weekly test");
    assert.equal(templated.command, "printf 'VGS automation heartbeat\\n'");
    for (const template of view.TEMPLATES) {
        assert.ok(!/[;&|]|\b(sudo|pkexec|polkit|faillock|systemd-ask-password)\b/.test(template.command), "template runs unattended without auth prompts: " + template.key);
    }
    assert.equal(view.validation(templated, logic, now).ok, true);

    same(view.historyGroups([
        { startedAt: Date.parse("2026-01-06T09:00:00Z"), automation: "b", run: "2", name: "B" },
        { startedAt: Date.parse("2026-01-06T08:59:00Z"), automation: "b", run: "1", name: "B" },
        { startedAt: Date.parse("2026-01-05T09:00:00Z"), automation: "a", run: "1", name: "A" },
        { startedAt: Date.parse("2025-12-01T09:00:00Z"), automation: "a", run: "0", name: "old" }
    ], Date.parse("2026-01-01T00:00:00Z")).map(g => [g.key, g.start, g.rows.map(r => r.name), g.at]), [
        ["2026-01-06", 0, ["B", "B"], { "b@2": 0, "b@1": 1 }],
        ["2026-01-05", 2, ["A"], { "a@1": 0 }]
    ], "each day places its rows among every day's rows and by key within the day");

    assert.match(view.presetLabel("monthly-weekday", "2026-01-30", logic), /last Friday/);
    assert.equal(view.firstOccurrence(JSON.stringify({ occurrences: [1, 2] })), 1);
    const current = view.blankDraft(now, logic);
    const request = view.clone(current);
    const saved = view.saveCompletionDraft(current, request, 1, 1, "added=made\n");
    assert.equal(saved.id, "made");
    const second = view.blankDraft(now + 86400000, logic);
    assert.equal(view.saveCompletionDraft(second, request, 1, 2, "added=made\n"), null, "an old save completion cannot mark another draft saved");
    const edited = view.clone(current);
    edited.name = "Edited while saving";
    const kept = view.saveCompletionDraft(edited, request, 3, 3, "added=made\n");
    assert.equal(kept.id, "made", "an edit while the add is in flight keeps the id the engine gave the draft");
    assert.equal(kept.saved, true);
    assert.equal(kept.name, "Edited while saving", "the edit stays for the next save");

    // A sync job: its command quotes each folder as one word, and the form
    // holds what the command needs. [case, sync, command].
    for (const [name, sync, command] of [
        ["rsync copies the contents of From", { engine: "rsync", from: "/home/u/Pictures", to: "/mnt/photos" }, "rsync -a -- '/home/u/Pictures/' '/mnt/photos'"],
        ["a From that ends in a slash keeps one", { engine: "rsync", from: "/a//", to: "/b/" }, "rsync -a -- '/a/' '/b/'"],
        ["a quote in a path stays text", { engine: "rsync", from: "/it's $(x)", to: "/b" }, "rsync -a -- '/it'\\''s $(x)/' '/b'"],
        ["unison syncs two roots", { engine: "unison", from: "/a", to: "/b" }, "unison -batch '/a' '/b'"],
        ["no command until both folders", { engine: "rsync", from: "/a", to: "" }, ""]
    ])
        assert.equal(view.syncCommand(sync), command, "sync command: " + name);
    const syncDraft = view.syncDraft(["rsync"], now, logic);
    same([syncDraft.sync.engine, syncDraft.sync.available, syncDraft.requiresNetwork, syncDraft.command], ["rsync", ["rsync"], false, ""]);
    same(Object.keys(view.validation(syncDraft, logic, now).errors).sort(), ["from", "to"], "a new sync job asks for both folders, not a command");
    const unisonDraft = Object.assign(view.clone(syncDraft), { sync: { engine: "unison", from: "/a", to: "/b", available: ["rsync"] } });
    same(Object.keys(view.validation(unisonDraft, logic, now).errors), ["engine"], "an engine this computer lacks is refused");

    // The editor's save bar: [case, draft, stored row, changed].
    const stored = Object.assign({}, row, { schedule: logic.presetSchedule("weekdays", "2026-01-05", "09:00") });
    const reread = view.draftFromAutomation(stored, logic);
    const renamed = Object.assign(view.clone(reread), { name: "Renamed" });
    const retimed = Object.assign(view.clone(reread), { times: ["10:00"] });
    for (const [name, draftValue, storedRow, changed] of [
        ["a new draft", view.blankDraft(now, logic), undefined, true],
        ["a saved draft as stored", reread, stored, false],
        ["a renamed draft", renamed, stored, true],
        ["a new time", retimed, stored, true],
        ["a saved draft whose row left the store", reread, undefined, true]
    ])
        assert.equal(view.draftChanged(draftValue, storedRow, logic), changed, "draft changed: " + name);
}

const view = load(viewFile, modules);
const logic = load(logicFile, modules);
run(view, logic);

const scratch = path.join(os.tmpdir(), "test-automations-view-logic-" + process.pid);
fs.rmSync(scratch, { recursive: true, force: true });
fs.mkdirSync(scratch, { recursive: true });
try {
    const controls = [
        ["network requirement survives editor save", "requiresNetwork: draft.requiresNetwork,", "requiresNetwork: false,"],
        ["history rounds duration to seconds", "Math.round(row.durationMs / 1000)", "Math.floor(row.durationMs / 1000)"],
        ["outcomes use plain display labels", "function outcomeLabel(outcome) {", "function outcomeLabel(outcome) { return outcome;"],
        ["Once no longer ends after one run", "if (draft.preset === \"once\") return { type: \"count\", count: 1 };", "if (draft.preset === \"once\") return { type: \"never\" };"],
        ["preset detection ignores the start date", "var expected = scheduleWithTimes(logic.presetSchedule(preset, schedule.start, time), schedule.times || []);", "var expected = scheduleWithTimes(logic.presetSchedule(preset, \"2026-01-09\", time), schedule.times || []);"],
        ["save completion ignores draft replacement", "if (requestKey !== currentKey) return null;", "if (false) return null;"],
        ["save completion drops the id after an edit in flight", "if (requestKey !== currentKey) return null;", "if (requestKey !== currentKey || currentDraft.name !== requestDraft.name) return null;"],
        ["yearly custom omits its chosen date", "if (draft.frequency === \"yearly\") schedule.yearly = { month: Number(draft.yearlyMonth), day: Number(draft.yearlyDay) };", "if (draft.frequency === \"yearly\") schedule.yearly = { month: 1, day: 1 };"],
        ["empty commands are accepted", "if (String(draft.command || \"\").trim() === \"\") errors.command = \"Enter a command.\";", "if (false) errors.command = \"Enter a command.\";"],
        ["a rule with no run ahead is accepted", "else if (defect === \"\" && logic.nextOccurrences(schedule, nowMs === undefined ? Date.now() : nowMs, 1).length === 0)", "else if (false)"],
        ["reopening an interval rule reads its times", "if (schedule.times !== undefined) draft.times = schedule.times.slice();", "draft.times = schedule.times.slice();"],
        ["an interval rule keeps its selected time zone", "scheduleWithZone({ frequency: draft.frequency, interval: Number(draft.interval), start: draft.start, end: endOf(draft) }, draft)", "{ frequency: draft.frequency, interval: Number(draft.interval), start: draft.start, end: endOf(draft) }"],
        ["an interval rule keeps its rest", "if (Number(draft.rest) > 0) schedule.rest = Number(draft.rest);", ""],
        ["a rest over the limit goes unjudged", "if (isStepDraft(draft, logic) && Number(draft.rest) > logic.REST_MAX) errors.rest", "if (false) errors.rest"],
        ["a rest over the limit is the rule's error","&& errors.rest === undefined) errors.schedule", ") errors.schedule"],
        ["a reopened rule keeps its rest","draft.rest = schedule.rest === undefined ? 0 : schedule.rest;", "draft.rest = 0;"],
        ["an interval rule needs a time", "if (!isStepDraft(draft, logic) && (!Array.isArray(draft.times)", "if ((!Array.isArray(draft.times)"],
        ["a frequency choice keeps an end after N runs", "if (draft.endType === \"count\") out.push([\"endType\", \"never\"]);", ""],
        ["a frequency choice keeps a step the rule cannot take", "if (steps.indexOf(Number(draft.interval)) === -1) out.push([\"interval\", steps[0]]);", ""],
        ["a skipped run says why", "var text = run.outcome === \"skipped\" ? logic.skipText(run.reason) : \"\";", "var text = \"\";"],
        ["only a skip says why", "var text = run.outcome === \"skipped\" ? logic.skipText(run.reason) : \"\";", "var text = logic.skipText(run.reason);"],
        ["a quote in a path ends the word", "return \"'\" + String(text).replace(/'/g, \"'\\\\''\") + \"'\";", "return \"'\" + String(text) + \"'\";"],
        ["rsync copies the From folder itself", "String(sync.from).replace(/\\/*$/, \"/\")", "String(sync.from)"],
        ["a sync job needs a command typed", "    } else if (String(draft.command || \"\").trim() === \"\") errors.command", "    }\n    if (String(draft.command || \"\").trim() === \"\") errors.command"],
        ["a saved draft never reads as changed", "!== JSON.stringify(canonical(definitionFromDraft(draftFromAutomation(row, logic), logic)));", "!== JSON.stringify(canonical(definitionFromDraft(draft, logic)));"],
        ["duplicates do not advance copy names", "for (var n = 2; takenNames.indexOf(name) !== -1; n++) name = base + \" \" + n;", "for (var n = 2; false; n++) name = base + \" \" + n;"]
    ];
    for (const [name, from, to] of controls) {
        const mutant = path.join(scratch, name.replace(/[^a-z0-9]+/gi, "-") + ".js");
        const text = fs.readFileSync(viewFile, "utf8");
        assert.equal(text.split(from).length - 1, 1, name + " match count");
        fs.writeFileSync(mutant, text.replace(from, to));
        assert.throws(() => run(load(mutant, modules), logic), undefined, name);
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}
