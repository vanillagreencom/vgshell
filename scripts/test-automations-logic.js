#!/usr/bin/env node
// The automations judge, shell/plugins/vgs.automations/AutomationsLogic.js,
// under node: the recurrence judge and its presets, the schedule compiler's
// OnCalendar= expressions and cron fields, the summary line, the next
// occurrences, the runner's guard and its rest, the runs it makes, the
// store, guard-state and streak judges, the unit and crontab text, the run
// records and history rows, pruning, the notifications a run sends with
// its failure streak, the notification server a notice is replaced on, and
// command admission from NetworkManager connectivity. Every expected value
// is written out by hand.
//
// The preview rows compare the judge's next ten occurrences with
// `systemd-analyze calendar --iterations` on the expressions it compiles,
// read-only, under UTC and under a zone with daylight saving. A rule
// OnCalendar= states exactly must give the same instants; a rule the guard
// narrows (an interval, an end) must give a subset of them, and a row names
// an instant the guard drops. The every-N-minutes and every-N-hours rows
// compare the next twelve with systemd's twelve and with the minutes the
// compiled cron fields match, walked one real minute at a time; cron runs a
// repeated local time twice, and the guard must answer its second pass
// `handled`. Without systemd-analyze the suite runs every other row and its
// controls, then exits 77: not a pass.
//
// The controls at the end edit a copy of the judge, one rule at a time, and
// require this suite to fail on each copy.
"use strict";
const assert = require("node:assert/strict");
const childProcess = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");
const Connectivity = require("../bin/lib/connectivity.js");
const modules = { "qs.Commons 1.0": { Duration: load(path.join(__dirname, "..", "shell", "Commons", "Duration.js")) } };

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.automations", "AutomationsLogic.js");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message === undefined ? JSON.stringify(want) : message);
const at = (iso) => Date.parse(iso);
const iso = (ms) => new Date(ms).toISOString().replace(".000Z", "Z");

function schedule(extra) {
    return Object.assign({ frequency: "daily", interval: 1, times: ["09:00"], start: "2026-01-01", end: { type: "never" } }, extra);
}
function automation(extra) {
    return Object.assign({ id: "backup", name: "Back up", command: "rsync -a ~/notes /mnt/b", enabled: true, schedule: schedule({}), timeoutSeconds: 3600, catchUp: false, requiresNetwork: false, workingDirectory: "", notifyEveryRun: false }, extra);
}

const WEEKDAYS = schedule({ frequency: "weekly", weekdays: ["mon", "tue", "wed", "thu", "fri"] });
const TWICE_DAILY = schedule({ times: ["08:30", "17:00"] });
// Every 2 weeks from Monday 5 January 2026: the weeks of 5 and 19 January.
const BIWEEKLY = schedule({ frequency: "weekly", interval: 2, weekdays: ["mon", "thu"], start: "2026-01-05" });
const MONTHLY_DATE = schedule({ frequency: "monthly", monthly: { by: "date", day: 31 } });
const SECOND_TUESDAY = schedule({ frequency: "monthly", monthly: { by: "weekday", week: 2, weekday: "tue" } });
const LAST_FRIDAY = schedule({ frequency: "monthly", monthly: { by: "weekday", week: -1, weekday: "fri" } });
const FIFTH_MONDAY = schedule({ frequency: "monthly", monthly: { by: "weekday", week: 5, weekday: "mon" } });
const YEARLY = schedule({ frequency: "yearly", yearly: { month: 3, day: 15 } });
const LEAP_DAY = schedule({ frequency: "yearly", yearly: { month: 2, day: 29 } });
const UNTIL = schedule({ end: { type: "date", date: "2026-01-04" } });
const FIVE_TIMES = schedule({ frequency: "weekly", weekdays: ["mon", "wed"], end: { type: "count", count: 5 } });
const EVERY_3_DAYS = schedule({ interval: 3, start: "2026-01-02" });
const EVERY_2_MONTHS = schedule({ frequency: "monthly", interval: 2, monthly: { by: "date", day: 1 }, start: "2026-02-10" });
// Every N seconds, minutes or hours: no times, slots from each local midnight.
function stepped(frequency, interval, extra) {
    return Object.assign({ frequency: frequency, interval: interval, start: "2026-01-01", end: { type: "never" } }, extra);
}
const EVERY_MINUTE = stepped("minutely", 1);
const EVERY_10_MINUTES = stepped("minutely", 10);
const EVERY_HOUR = stepped("hourly", 1);
const EVERY_2_HOURS = stepped("hourly", 2);
const EVERY_30_SECONDS = stepped("secondly", 30);
const UTC_MONTHLY = schedule({ frequency: "monthly", monthly: { by: "date", day: 1 }, times: ["00:00"], start: "2026-11-01", zone: "utc" });

// The compiler: [label, schedule, OnCalendar= expressions, cron fields, summary].
const COMPILED = [
    ["every 10 seconds", stepped("secondly", 10), ["*-*-* *:*:00/10"], [], "Every 10 seconds"],
    ["every 15 seconds", stepped("secondly", 15), ["*-*-* *:*:00/15"], [], "Every 15 seconds"],
    ["every 20 seconds", stepped("secondly", 20), ["*-*-* *:*:00/20"], [], "Every 20 seconds"],
    ["every 30 seconds", EVERY_30_SECONDS, ["*-*-* *:*:00/30"], [], "Every 30 seconds"],
    ["daily", schedule({}), ["*-*-* 09:00:00"], ["0 9 * * *"], "Every day at 09:00"],
    ["weekdays", WEEKDAYS, ["Mon,Tue,Wed,Thu,Fri *-*-* 09:00:00"], ["0 9 * * 1,2,3,4,5"], "Every weekday at 09:00"],
    ["several times a day", TWICE_DAILY, ["*-*-* 08:30:00", "*-*-* 17:00:00"], ["30 8 * * *", "0 17 * * *"], "Every day at 08:30 and 17:00"],
    ["every 2 weeks", BIWEEKLY, ["Mon,Thu *-*-* 09:00:00"], ["0 9 * * 1,4"], "Every 2 weeks on Monday and Thursday at 09:00"],
    ["weekdays named out of order", schedule({ frequency: "weekly", weekdays: ["sun", "mon"] }), ["Mon,Sun *-*-* 09:00:00"], ["0 9 * * 1,0"], "Weekly on Monday and Sunday at 09:00"],
    ["monthly by date", MONTHLY_DATE, ["*-*-31 09:00:00"], ["0 9 31 * *"], "Monthly on day 31 at 09:00"],
    ["monthly on the second Tuesday", SECOND_TUESDAY, ["Tue *-*-08..14 09:00:00"], ["0 9 * * 2"], "Monthly on the second Tuesday at 09:00"],
    ["monthly on the last Friday", LAST_FRIDAY, ["Fri *-*~07/1 09:00:00"], ["0 9 * * 5"], "Monthly on the last Friday at 09:00"],
    ["monthly on the fifth Monday", FIFTH_MONDAY, ["Mon *-*-29..31 09:00:00"], ["0 9 * * 1"], "Monthly on the fifth Monday at 09:00"],
    ["yearly", YEARLY, ["*-03-15 09:00:00"], ["0 9 15 3 *"], "Annually on 15 March at 09:00"],
    ["ends on a date", UNTIL, ["*-*-* 09:00:00"], ["0 9 * * *"], "Every day at 09:00, until 4 January 2026"],
    ["ends after 5", FIVE_TIMES, ["Mon,Wed *-*-* 09:00:00"], ["0 9 * * 1,3"], "Weekly on Monday and Wednesday at 09:00, 5 times"],
    ["ends after 1", schedule({ end: { type: "count", count: 1 } }), ["*-*-* 09:00:00"], ["0 9 * * *"], "Once on Thursday 1 January 2026 at 09:00"],
    ["once at midnight UTC", schedule({ frequency: "monthly", monthly: { by: "date", day: 1 }, times: ["00:00"], start: "2026-11-01", end: { type: "count", count: 1 }, zone: "utc" }), ["*-*-01 00:00:00 UTC"], ["0 0 1 * *"], "Once on Sunday 1 November 2026 at 00:00"],
    ["every 3 days", EVERY_3_DAYS, ["*-*-* 09:00:00"], ["0 9 * * *"], "Every 3 days at 09:00"],
    ["every 2 months", EVERY_2_MONTHS, ["*-*-01 09:00:00"], ["0 9 1 * *"], "Every 2 months on day 1 at 09:00"],
    ["every minute", EVERY_MINUTE, ["*-*-* *:00/1:00"], ["*/1 * * * *"], "Every minute"],
    ["every 10 minutes", EVERY_10_MINUTES, ["*-*-* *:00/10:00"], ["*/10 * * * *"], "Every 10 minutes"],
    ["every hour", EVERY_HOUR, ["*-*-* 00/1:00:00"], ["0 */1 * * *"], "Every hour"],
    ["every 2 hours until a date", stepped("hourly", 2, { end: { type: "date", date: "2026-01-04" } }), ["*-*-* 00/2:00:00"], ["0 */2 * * *"], "Every 2 hours, until 4 January 2026"],
    // A rest changes no slot the timer fires on; the summary says it.
    ["every 10 seconds with a rest", stepped("secondly", 10, { rest: 30 }), ["*-*-* *:*:00/10"], [], "Every 10 seconds, at least 30 seconds after the last run ends"],
    ["every 10 minutes with a rest until a date", stepped("minutely", 10, { rest: 120, end: { type: "date", date: "2026-01-04" } }), ["*-*-* *:00/10:00"], ["*/10 * * * *"], "Every 10 minutes, at least 2 minutes after the last run ends, until 4 January 2026"],
    ["every 2 hours with a rest of an hour", stepped("hourly", 2, { rest: 3600 }), ["*-*-* 00/2:00:00"], ["0 */2 * * *"], "Every 2 hours, at least 1 hour after the last run ends"],
    ["every 15 seconds with a rest of 90 seconds", stepped("secondly", 15, { rest: 90 }), ["*-*-* *:*:00/15"], [], "Every 15 seconds, at least 90 seconds after the last run ends"],
    ["a rest of 0", stepped("secondly", 30, { rest: 0 }), ["*-*-* *:*:00/30"], [], "Every 30 seconds"]
];

// Next occurrences under UTC: [label, schedule, after, the instants].
const NEXT = [
    ["seconds cross midnight", EVERY_30_SECONDS, "2026-01-05T23:59:40Z", ["2026-01-06T00:00:00Z", "2026-01-06T00:00:30Z", "2026-01-06T00:01:00Z"]],
    ["seconds wait for the start date", stepped("secondly", 15, { start: "2026-02-01" }), "2026-01-31T23:59:50Z", ["2026-02-01T00:00:00Z", "2026-02-01T00:00:15Z"]],
    ["seconds stop at the end date", stepped("secondly", 20, { end: { type: "date", date: "2026-01-05" } }), "2026-01-05T23:59:10Z", ["2026-01-05T23:59:20Z", "2026-01-05T23:59:40Z"]],
    ["daily", schedule({}), "2026-01-01T10:00:00Z", ["2026-01-02T09:00:00Z", "2026-01-03T09:00:00Z"]],
    ["the start date holds back an earlier day", schedule({ start: "2026-02-01" }), "2026-01-01T00:00:00Z", ["2026-02-01T09:00:00Z", "2026-02-02T09:00:00Z"]],
    ["every 2 weeks keeps the start week's parity", BIWEEKLY, "2026-01-06T00:00:00Z", ["2026-01-08T09:00:00Z", "2026-01-19T09:00:00Z", "2026-01-22T09:00:00Z", "2026-02-02T09:00:00Z"]],
    ["every 3 days counts from the start", EVERY_3_DAYS, "2026-01-01T00:00:00Z", ["2026-01-02T09:00:00Z", "2026-01-05T09:00:00Z", "2026-01-08T09:00:00Z"]],
    ["every 2 months counts from the start month", EVERY_2_MONTHS, "2026-01-01T00:00:00Z", ["2026-04-01T09:00:00Z", "2026-06-01T09:00:00Z"]],
    ["day 31 skips short months", MONTHLY_DATE, "2026-01-01T00:00:00Z", ["2026-01-31T09:00:00Z", "2026-03-31T09:00:00Z", "2026-05-31T09:00:00Z"]],
    ["the second Tuesday", SECOND_TUESDAY, "2026-01-01T00:00:00Z", ["2026-01-13T09:00:00Z", "2026-02-10T09:00:00Z", "2026-03-10T09:00:00Z"]],
    ["the last Friday", LAST_FRIDAY, "2026-01-01T00:00:00Z", ["2026-01-30T09:00:00Z", "2026-02-27T09:00:00Z"]],
    ["the fifth Monday only where a month has one", FIFTH_MONDAY, "2026-01-01T00:00:00Z", ["2026-03-30T09:00:00Z", "2026-06-29T09:00:00Z"]],
    ["yearly", YEARLY, "2026-01-01T00:00:00Z", ["2026-03-15T09:00:00Z", "2027-03-15T09:00:00Z"]],
    ["29 February in leap years alone", LEAP_DAY, "2026-01-01T00:00:00Z", ["2028-02-29T09:00:00Z", "2032-02-29T09:00:00Z"]],
    ["an end date stops it", UNTIL, "2026-01-02T10:00:00Z", ["2026-01-03T09:00:00Z", "2026-01-04T09:00:00Z"]],
    ["an end after five stops at the fifth", FIVE_TIMES, "2026-01-01T00:00:00Z", ["2026-01-05T09:00:00Z", "2026-01-07T09:00:00Z", "2026-01-12T09:00:00Z", "2026-01-14T09:00:00Z", "2026-01-19T09:00:00Z"]],
    ["an end after five counts from the start, not the preview", FIVE_TIMES, "2026-01-13T00:00:00Z", ["2026-01-14T09:00:00Z", "2026-01-19T09:00:00Z"]],
    ["several times a day in order", TWICE_DAILY, "2026-01-01T12:00:00Z", ["2026-01-01T17:00:00Z", "2026-01-02T08:30:00Z", "2026-01-02T17:00:00Z"]],
    ["every 10 minutes after the time", EVERY_10_MINUTES, "2026-01-05T08:15:00Z", ["2026-01-05T08:20:00Z", "2026-01-05T08:30:00Z", "2026-01-05T08:40:00Z"]],
    ["every 10 minutes from midnight across a day", EVERY_10_MINUTES, "2026-01-05T23:45:00Z", ["2026-01-05T23:50:00Z", "2026-01-06T00:00:00Z", "2026-01-06T00:10:00Z"]],
    ["every 10 minutes waits for its start date", stepped("minutely", 10, { start: "2026-02-01" }), "2026-01-15T12:00:00Z", ["2026-02-01T00:00:00Z", "2026-02-01T00:10:00Z"]],
    ["every 2 hours", EVERY_2_HOURS, "2026-01-05T09:00:00Z", ["2026-01-05T10:00:00Z", "2026-01-05T12:00:00Z", "2026-01-05T14:00:00Z"]],
    ["every 12 hours runs every day", stepped("hourly", 12), "2026-01-05T11:00:00Z", ["2026-01-05T12:00:00Z", "2026-01-06T00:00:00Z", "2026-01-06T12:00:00Z", "2026-01-07T00:00:00Z"]],
    ["every hour stops after its end date", stepped("hourly", 1, { end: { type: "date", date: "2026-01-04" } }), "2026-01-04T21:30:00Z", ["2026-01-04T22:00:00Z", "2026-01-04T23:00:00Z"]]
];

// The guard: [label, schedule, trigger time, handledThrough, catchUp, { run, slot, reason }].
const GUARD = [
    ["a seconds trigger uses its latest slot", EVERY_30_SECONDS, "2026-01-05T09:00:31Z", "2026-01-05T09:00:00Z", false, { run: true, slot: "2026-01-05T09:00:30Z", reason: "ran" }],
    ["a duplicate seconds trigger is handled", EVERY_30_SECONDS, "2026-01-05T09:00:32Z", "2026-01-05T09:00:30Z", false, { run: false, slot: "2026-01-05T09:00:30Z", reason: "handled" }],
    ["a trigger on time runs", schedule({}), "2026-01-05T09:00:01Z", "2026-01-04T09:00:00Z", false, { run: true, slot: "2026-01-05T09:00:00Z", reason: "ran" }],
    ["a trigger on the second Tuesday runs", SECOND_TUESDAY, "2026-02-10T09:00:00Z", "2026-01-13T09:00:00Z", false, { run: true, slot: "2026-02-10T09:00:00Z", reason: "ran" }],
    ["an off week of every 2 weeks runs nothing", BIWEEKLY, "2026-01-12T09:00:00Z", "2026-01-08T09:00:00Z", false, { run: false, slot: "2026-01-08T09:00:00Z", reason: "handled" }],
    ["an on week of every 2 weeks runs", BIWEEKLY, "2026-01-19T09:00:00Z", "2026-01-08T09:00:00Z", false, { run: true, slot: "2026-01-19T09:00:00Z", reason: "ran" }],
    ["cron's Tuesday outside the second week runs nothing", SECOND_TUESDAY, "2026-02-17T09:00:00Z", "2026-02-10T09:00:00Z", false, { run: false, slot: "2026-02-10T09:00:00Z", reason: "handled" }],
    ["a day after the end date runs nothing", UNTIL, "2026-01-05T09:00:00Z", "2026-01-04T09:00:00Z", false, { run: false, slot: "2026-01-04T09:00:00Z", reason: "handled" }],
    ["a trigger after the fifth run runs nothing", FIVE_TIMES, "2026-01-21T09:00:00Z", "2026-01-19T09:00:00Z", false, { run: false, slot: "2026-01-19T09:00:00Z", reason: "handled" }],
    ["the fifth run runs", FIVE_TIMES, "2026-01-19T09:00:00Z", "2026-01-14T09:00:00Z", false, { run: true, slot: "2026-01-19T09:00:00Z", reason: "ran" }],
    ["a late trigger without catch-up runs nothing", schedule({}), "2026-01-05T09:30:00Z", "2026-01-04T09:00:00Z", false, { run: false, slot: "2026-01-05T09:00:00Z", reason: "late" }],
    ["a trigger within the grace runs", schedule({}), "2026-01-05T09:09:59Z", "2026-01-04T09:00:00Z", false, { run: true, slot: "2026-01-05T09:00:00Z", reason: "ran" }],
    ["a late trigger with catch-up runs the missed occurrence", schedule({}), "2026-01-05T15:00:00Z", "2026-01-04T09:00:00Z", true, { run: true, slot: "2026-01-05T09:00:00Z", reason: "ran" }],
    ["catch-up runs nothing before the automation was enabled", schedule({}), "2026-01-05T15:00:00Z", "2026-01-05T12:00:00Z", true, { run: false, slot: "2026-01-05T09:00:00Z", reason: "handled" }],
    ["no handled time yet runs the occurrence due", schedule({}), "2026-01-05T09:00:00Z", null, false, { run: true, slot: "2026-01-05T09:00:00Z", reason: "ran" }],
    ["a trigger before the start runs nothing", schedule({ start: "2026-03-01" }), "2026-02-01T09:00:00Z", null, true, { run: false, slot: null, reason: "none" }],
    ["a trigger in the start's month before its day runs nothing", schedule({ start: "2026-03-15" }), "2026-03-14T10:00:00Z", null, true, { run: false, slot: null, reason: "none" }],
    ["an every-hour trigger 25 minutes late without catch-up runs nothing", EVERY_HOUR, "2026-01-05T09:25:00Z", "2026-01-05T08:00:00Z", false, { run: false, slot: "2026-01-05T09:00:00Z", reason: "late" }],
    ["an every-hour trigger 25 minutes late with catch-up runs it once", EVERY_HOUR, "2026-01-05T09:25:00Z", "2026-01-05T08:00:00Z", true, { run: true, slot: "2026-01-05T09:00:00Z", reason: "ran" }],
    ["an every-10-minutes trigger after two missed slots runs the latest once", EVERY_10_MINUTES, "2026-01-05T09:25:00Z", "2026-01-05T09:00:00Z", false, { run: true, slot: "2026-01-05T09:20:00Z", reason: "ran" }],
    ["a second every-10-minutes trigger in that slot runs nothing", EVERY_10_MINUTES, "2026-01-05T09:26:00Z", "2026-01-05T09:20:00Z", false, { run: false, slot: "2026-01-05T09:20:00Z", reason: "handled" }]
];

// The rest: [label, schedule, trigger time, handledThrough, the last run's
// end, { run, slot, reason }]. A rest of 0 is today's guard: a run that
// ended after the slot it would run holds nothing back.
const TEN_RESTING = stepped("secondly", 10, { rest: 30 });
const REST = [
    ["a rest of 0 runs a slot before the last run's end", stepped("secondly", 10, { rest: 0 }), "2026-01-05T09:00:23Z", "2026-01-05T09:00:10Z", "2026-01-05T09:00:22Z", { run: true, slot: "2026-01-05T09:00:20Z", reason: "ran" }],
    ["no rest runs a slot before the last run's end", stepped("secondly", 10), "2026-01-05T09:00:23Z", "2026-01-05T09:00:10Z", "2026-01-05T09:00:22Z", { run: true, slot: "2026-01-05T09:00:20Z", reason: "ran" }],
    ["a slot inside the rest runs nothing", TEN_RESTING, "2026-01-05T09:00:40Z", "2026-01-05T09:00:30Z", "2026-01-05T09:00:15Z", { run: false, slot: "2026-01-05T09:00:40Z", reason: "rest" }],
    ["the first slot past the rest runs", TEN_RESTING, "2026-01-05T09:00:50Z", "2026-01-05T09:00:40Z", "2026-01-05T09:00:15Z", { run: true, slot: "2026-01-05T09:00:50Z", reason: "ran" }],
    ["a slot as the rest ends runs", TEN_RESTING, "2026-01-05T09:00:50Z", "2026-01-05T09:00:40Z", "2026-01-05T09:00:20Z", { run: true, slot: "2026-01-05T09:00:50Z", reason: "ran" }],
    ["no ended run runs the slot due", TEN_RESTING, "2026-01-05T09:00:20Z", "2026-01-05T09:00:10Z", null, { run: true, slot: "2026-01-05T09:00:20Z", reason: "ran" }],
    ["a handled slot inside the rest stays handled", TEN_RESTING, "2026-01-05T09:00:41Z", "2026-01-05T09:00:40Z", "2026-01-05T09:00:15Z", { run: false, slot: "2026-01-05T09:00:40Z", reason: "handled" }],
    ["an every-10-minutes slot inside a rest of 10 minutes runs nothing", stepped("minutely", 10, { rest: 600 }), "2026-01-05T09:20:00Z", "2026-01-05T09:10:00Z", "2026-01-05T09:10:05Z", { run: false, slot: "2026-01-05T09:20:00Z", reason: "rest" }]
];

// The runs the guard makes: [label, schedule, after, the guard's last run
// end, the start of a run in progress at `after` (null when none), the runs
// after it]. Each run after the first rests from its start, the earliest
// its run can end.
const HOURLY_RESTING = stepped("hourly", 1, { rest: 7200 });
const NEXT_RUNS = [
    ["the first slot past a rest longer than the step", HOURLY_RESTING, "2026-01-05T14:00:30Z", "2026-01-05T14:00:30Z", null, ["2026-01-05T17:00:00Z", "2026-01-05T19:00:00Z"]],
    ["an end long past holds back no slot", HOURLY_RESTING, "2026-01-05T14:00:30Z", "2026-01-05T09:00:00Z", null, ["2026-01-05T15:00:00Z", "2026-01-05T17:00:00Z"]],
    ["a run in progress rests from now, not from the run before it", HOURLY_RESTING, "2026-01-05T14:05:00Z", "2026-01-05T11:00:30Z", "2026-01-05T14:00:00Z", ["2026-01-05T17:00:00Z", "2026-01-05T19:00:00Z"]],
    ["a run in progress since after now, the clock stepped back, rests from its start", HOURLY_RESTING, "2026-01-05T14:55:00Z", "2026-01-05T11:00:30Z", "2026-01-05T15:00:30Z", ["2026-01-05T18:00:00Z", "2026-01-05T20:00:00Z"]],
    ["a run in progress with no end before it rests from now", TEN_RESTING, "2026-01-05T09:00:05Z", null, "2026-01-05T09:00:00Z", ["2026-01-05T09:00:40Z", "2026-01-05T09:01:10Z"]],
    ["a slot as the rest ends runs", TEN_RESTING, "2026-01-05T09:00:20Z", "2026-01-05T09:00:20Z", null, ["2026-01-05T09:00:50Z", "2026-01-05T09:01:20Z"]],
    ["no ended run starts at the next slot", TEN_RESTING, "2026-01-05T09:00:00Z", null, null, ["2026-01-05T09:00:10Z", "2026-01-05T09:00:40Z", "2026-01-05T09:01:10Z"]],
    ["a rest shorter than the step skips no slot", stepped("secondly", 30, { rest: 10 }), "2026-01-05T09:00:00Z", "2026-01-05T08:59:59Z", null, ["2026-01-05T09:00:30Z", "2026-01-05T09:01:00Z", "2026-01-05T09:01:30Z"]],
    ["a rest of 0 keeps every slot", stepped("secondly", 10, { rest: 0 }), "2026-01-05T09:00:00Z", "2026-01-05T09:00:05Z", null, ["2026-01-05T09:00:10Z", "2026-01-05T09:00:20Z", "2026-01-05T09:00:30Z"]],
    ["a rest past the end date leaves no run", stepped("hourly", 1, { rest: 7200, end: { type: "date", date: "2026-01-05" } }), "2026-01-05T21:30:00Z", "2026-01-05T21:30:00Z", null, []]
];

// Refused schedules: [label, schedule, the defect].
const REFUSED = [
    ["no object", 3, "schedule: want=object"],
    ["an unsupported zone", schedule({ zone: "Pacific" }), "schedule.zone: want=local|utc"],
    ["an unknown frequency", schedule({ frequency: "fortnightly" }), "schedule.frequency: want=secondly|minutely|hourly|daily|weekly|monthly|yearly"],
    ["an outside-list seconds step", stepped("secondly", 5), "schedule.interval: want=10|15|20|30"],
    ["times on a seconds rule", stepped("secondly", 30, { times: ["09:00"] }), "schedule.times: unknown"],
    ["an end after N runs on a seconds rule", stepped("secondly", 30, { end: { type: "count", count: 6 } }), "schedule.end.type: want=never|date"],
    ["a 7-minute step", stepped("minutely", 7), "schedule.interval: want=1|2|3|4|5|6|10|12|15|20|30"],
    ["a 5-hour step", stepped("hourly", 5), "schedule.interval: want=1|2|3|4|6|8|12"],
    ["a 60-minute step", stepped("minutely", 60), "schedule.interval: want=1|2|3|4|5|6|10|12|15|20|30"],
    ["times on an every-N-minutes rule", stepped("minutely", 10, { times: ["09:00"] }), "schedule.times: unknown"],
    ["an end after N runs on an every-N-minutes rule", stepped("minutely", 10, { end: { type: "count", count: 6 } }), "schedule.end.type: want=never|date"],
    ["an end after N runs on an every-N-hours rule", stepped("hourly", 2, { end: { type: "count", count: 6 } }), "schedule.end.type: want=never|date"],
    ["an every-N-hours end before its start", stepped("hourly", 2, { end: { type: "date", date: "2025-12-31" } }), "schedule.end.date: want>=start"],
    ["an unknown key", schedule({ every: 2 }), "schedule.every: unknown"],
    ["a rest on a daily rule", schedule({ rest: 30 }), "schedule.rest: unknown"],
    ["a negative rest", stepped("secondly", 10, { rest: -1 }), "schedule.rest: want=0..86400"],
    ["a fractional rest", stepped("secondly", 10, { rest: 1.5 }), "schedule.rest: want=0..86400"],
    ["a rest past a day", stepped("minutely", 10, { rest: 86401 }), "schedule.rest: want=0..86400"],
    ["a rest as text", stepped("hourly", 1, { rest: "30" }), "schedule.rest: want=0..86400"],
    ["weekdays on a daily rule", schedule({ weekdays: ["mon"] }), "schedule.weekdays: unknown"],
    ["an interval of 0", schedule({ interval: 0 }), "schedule.interval: want=1..99"],
    ["a fractional interval", schedule({ interval: 1.5 }), "schedule.interval: want=1..99"],
    ["no weekdays", schedule({ frequency: "weekly", weekdays: [] }), "schedule.weekdays: want=non-empty list"],
    ["an unknown weekday", schedule({ frequency: "weekly", weekdays: ["mon", "funday"] }), "schedule.weekdays.1: want=mon|tue|wed|thu|fri|sat|sun"],
    ["a weekday twice", schedule({ frequency: "weekly", weekdays: ["mon", "mon"] }), "schedule.weekdays.1: duplicate"],
    ["a monthly rule without its day", schedule({ frequency: "monthly" }), "schedule.monthly: want=object"],
    ["a monthly day 32", schedule({ frequency: "monthly", monthly: { by: "date", day: 32 } }), "schedule.monthly.day: want=1..31"],
    ["a sixth week", schedule({ frequency: "monthly", monthly: { by: "weekday", week: 6, weekday: "tue" } }), "schedule.monthly.week: want=1..5|-1"],
    ["a monthly rule by something else", schedule({ frequency: "monthly", monthly: { by: "week" } }), "schedule.monthly.by: want=date|weekday"],
    ["30 February", schedule({ frequency: "yearly", yearly: { month: 2, day: 30 } }), "schedule.yearly.day: want=1..29"],
    ["no times", schedule({ times: [] }), "schedule.times: want=1..24 times"],
    ["a time past 23:59", schedule({ times: ["24:00"] }), "schedule.times.0: want=HH:MM"],
    ["times out of order", schedule({ times: ["10:00", "09:00"] }), "schedule.times.1: want=ascending and distinct"],
    ["a start that is no date", schedule({ start: "2026-02-30" }), "schedule.start: want=YYYY-MM-DD"],
    ["an end before the start", schedule({ end: { type: "date", date: "2025-12-31" } }), "schedule.end.date: want>=start"],
    ["an end after 0", schedule({ end: { type: "count", count: 0 } }), "schedule.end.count: want=1..999"],
    ["an unknown end", schedule({ end: { type: "sometime" } }), "schedule.end.type: want=never|date|count"],
    ["a rule with no occurrence", schedule({ frequency: "yearly", interval: 4, yearly: { month: 2, day: 29 }, start: "2025-01-01" }), "schedule: no occurrence"],
    ["an end date before the first occurrence", schedule({ frequency: "monthly", monthly: { by: "date", day: 20 }, start: "2026-01-01", end: { type: "date", date: "2026-01-10" } }), "schedule: no occurrence"]
];

// Refused stores: [label, text, the defect].
const STORE_REFUSED = [
    ["not JSON", "{", "store: not-json"],
    ["another version", JSON.stringify({ version: 3, automations: [] }), "store.version: want=2"],
    ["an unknown key", JSON.stringify({ version: 2, automations: [], x: 1 }), "store.x: unknown"],
    ["a missing key", JSON.stringify({ version: 2, automations: [(({ catchUp, ...rest }) => rest)(automation({}))] }), "store.automations.0.catchUp: missing"],
    ["an id with capitals", JSON.stringify({ version: 2, automations: [automation({ id: "Backup" })] }), "store.automations.0.id: want=lower-case letters, digits and inner dashes, 1..40"],
    ["a command with a NUL", JSON.stringify({ version: 2, automations: [automation({ command: "a\u0000b" })] }), "store.automations.0.command: want=command of 1..4096 without control characters except newline and tab"],
    ["a blank command", JSON.stringify({ version: 2, automations: [automation({ command: "  " })] }), "store.automations.0.command: want=command of 1..4096 without control characters except newline and tab"],
    ["a name with a control character", JSON.stringify({ version: 2, automations: [automation({ name: "a\u0007" })] }), "store.automations.0.name: want=printable line of 1..80"],
    ["a timeout past a day", JSON.stringify({ version: 2, automations: [automation({ timeoutSeconds: 86401 })] }), "store.automations.0.timeoutSeconds: want=1..86400"],
    ["a relative working directory", JSON.stringify({ version: 2, automations: [automation({ workingDirectory: "notes" })] }), "store.automations.0.workingDirectory: want=\"\" or an absolute path"],
    ["a bad schedule", JSON.stringify({ version: 2, automations: [automation({ schedule: schedule({ interval: 0 }) })] }), "store.automations.0.schedule.interval: want=1..99"],
    ["an id twice", JSON.stringify({ version: 2, automations: [automation({}), automation({})] }), "store.automations.1.id: duplicate"]
];

function verify(logic) {
    // Producer diagnostics never cross the display boundary.
    for (const diagnostic of ["run=busy", "id=unknown", "store=not-json", "directory=ENOENT", "spawn=EACCES", "definition=not-json", "schedule=invalid", "scheduler=none", "answer=not-json", "unexpected: key=value"]) {
        const text = logic.failureText(diagnostic);
        assert.ok(text.length > 0, "a failed operation must tell the user");
        assert.doesNotMatch(text, /[a-z][a-z-]*=|start-failed|output-unreadable/, "diagnostic fields stay in logs");
    }
    // bin/automations sync refuses scheduler=none when both schedulers fail.
    for (const [diagnostic, message] of [
        ["shell=unknown", /shell.*check/i], ["spawn=EACCES", /could not start.*check/i],
        ["start=failed", /could not start.*reopen/i], ["systemctl=failed", /systemd.*check/i],
        ["systemd-run=failed", /systemd.*check/i], ["crontab=failed", /cron.*check/i],
        ["answer=not-json", /could not read.*check.*before/i], ["file=unreadable", /could not read.*file.*check/i],
        ["unexpected: private", /could not tell why.*check/i]
    ]) assert.match(logic.failureText(diagnostic), message, diagnostic);
    const unavailable = logic.statusValues({ scheduler: "none", linger: "unknown", automations: [] }).scheduler;
    assert.match(unavailable.text, /no scheduler/i);
    assert.match(unavailable.hint, /check.*systemd.*cron/i);
    for (const [diagnostic, cause, recovery] of [
        ["scheduler=none", /scheduler is unavailable/, /Open Automations to check its status/],
        ["schedule=invalid", /schedule is invalid/, /Check its dates and times/]
    ]) {
        const text = logic.failureText(diagnostic);
        assert.match(text, cause, diagnostic + " names its cause");
        assert.match(text, recovery, diagnostic + " gives its recovery action");
    }

    process.env.TZ = "UTC";
    assert.equal(logic.scheduleError(schedule({})), "", "a missing zone keeps the local default");
    for (const [label, s, calendar, cron, summary] of COMPILED) {
        assert.equal(logic.scheduleError(s), "", "accepted: " + label);
        same(logic.calendarExpressions(s), calendar, "calendar: " + label);
        same(logic.cronFields(s), cron, "cron: " + label);
        assert.equal(logic.summaryText(s), summary, "summary: " + label);
    }
    assert.equal(logic.summaryText(schedule({ frequency: "weekly", weekdays: ["fri"], start: "2026-01-05", end: { type: "count", count: 1 } })), "Once on Friday 9 January 2026 at 09:00", "Once summary names the first occurrence, not the start");
    const hourlyTimes = Array.from({ length: 24 }, (_, hour) => String(hour).padStart(2, "0") + ":00");
    // listRows delivers the summary and the unmodified schedule to Automations.
    for (const [label, s, summary] of [
        ["24 clock times", schedule({ times: hourlyTimes }), "Every hour"],
        ["phase offset and an end date", schedule({ times: ["01:30", "07:30", "13:30", "19:30"], end: { type: "date", date: "2026-01-04" } }), "Every 6 hours, until 4 January 2026"],
        ["a gap across midnight", schedule({ times: ["00:00", "06:00", "12:00"] }), "Every day at 00:00, 06:00 and 12:00"],
        ["an irregular slot", schedule({ times: ["00:00", "06:00", "13:00", "18:00"] }), "Every day at 00:00, 06:00, 13:00 and 18:00"],
        ["a gap between days", schedule({ interval: 2, times: ["00:00", "12:00"] }), "Every 2 days at 00:00 and 12:00"]
    ]) {
        assert.equal(logic.scheduleError(s), "", label);
        const row = logic.listRows({ version: 2, automations: [automation({ schedule: s })] }, [], at("2026-01-01T00:01:00Z"))[0];
        assert.equal(row.summary, summary, label);
        same(row.schedule, s, label + ": the summary does not rewrite the schedule");
    }
    for (const [label, s, after, want] of NEXT)
        same(logic.nextOccurrences(s, at(after), want.length).map(iso), want, "next: " + label);
    same(logic.nextOccurrences(FIVE_TIMES, at("2026-01-19T10:00:00Z"), 3), [], "an ended rule has no next occurrence");
    process.env.TZ = "America/Los_Angeles";
    same(logic.nextOccurrences(UTC_MONTHLY, at("2026-10-31T00:00:00Z"), 3).map(iso), ["2026-11-01T00:00:00Z", "2026-12-01T00:00:00Z", "2027-01-01T00:00:00Z"], "UTC month starts stay fixed through Pacific daylight saving");
    same(logic.nextOccurrences(schedule({}), at("2026-10-31T00:00:00Z"), 1).map(iso), ["2026-10-31T16:00:00Z"], "a schedule without zone still uses local wall time");
    same(["2026-11-01T00:00:00Z", "2026-12-01T00:00:00Z", "2027-01-01T00:00:00Z"].map(value => {
        const d = new Date(at(value));
        return [d.getMonth() + 1, d.getDate(), d.getHours()];
    }), [[10, 31, 17], [11, 30, 16], [12, 31, 16]], "UTC preview instants render at local month end across the November clock change");
    same(logic.guard(UTC_MONTHLY, at("2026-11-01T00:00:00Z"), at("2026-10-01T00:00:00Z"), false, null), { run: true, slot: at("2026-11-01T00:00:00Z"), reason: "ran" }, "the UTC guard admits the exact scheduled instant");
    assert.deepEqual(logic.calendarExpressions(UTC_MONTHLY), ["*-*-01 00:00:00 UTC"], "the systemd timer uses UTC");
    same(logic.cronLines([automation({ schedule: schedule({ zone: "utc" }) }), automation({ id: "local", schedule: TWICE_DAILY })], a => ["/bin/runner", "run", a.id], ["X=1"]), [
        "30 8 * * * env 'X=1' '/bin/runner' 'run' 'local'",
        "0 17 * * * env 'X=1' '/bin/runner' 'run' 'local'",
        "CRON_TZ=UTC",
        "0 9 * * * env 'X=1' '/bin/runner' 'run' 'backup'",
        "CRON_TZ="
    ], "cron scopes UTC entries and restores the daemon timezone after them");
    process.env.TZ = "UTC";
    assert.throws(() => logic.nextOccurrences(schedule({}), 0, 51), /is not 1\.\.50/);
    same(logic.latestOccurrence(BIWEEKLY, at("2026-01-15T00:00:00Z")), at("2026-01-08T09:00:00Z"), "the latest skips the off week");
    for (const [label, s, now, handled, catchUp, want] of GUARD) {
        const got = logic.guard(s, at(now), handled === null ? null : at(handled), catchUp, null);
        same({ run: got.run, slot: got.slot === null ? null : iso(got.slot), reason: got.reason }, want, "guard: " + label);
    }
    for (const [label, s, now, handled, endedAt, want] of REST) {
        const got = logic.guard(s, at(now), at(handled), false, endedAt === null ? null : at(endedAt));
        same({ run: got.run, slot: got.slot === null ? null : iso(got.slot), reason: got.reason }, want, "rest: " + label);
    }
    for (const [label, s, after, endedAt, runningSince, want] of NEXT_RUNS) {
        const latest = runningSince === null ? null : { automation: "a", run: "live", outcome: "running", startedAt: at(runningSince), endedAt: null };
        const runs = logic.nextRuns(s, at(after), Math.max(1, want.length), endedAt === null ? null : at(endedAt), latest);
        same(runs.map(iso), want, "next runs: " + label);
        // The guard agrees on every calendar slot up to the last run: it
        // runs each listed slot and rests through the others. A run in
        // progress ends as soon as it can: at `after`, or at its start when
        // that is later.
        let ended = runningSince !== null ? Math.max(at(after), at(runningSince)) : endedAt === null ? null : at(endedAt);
        for (const slot of logic.nextOccurrences(s, at(after), 10).filter(c => runs.length > 0 && c <= runs[runs.length - 1])) {
            const decision = logic.guard(s, slot, slot - 1, false, ended);
            same([iso(slot), decision.run], [iso(slot), runs.indexOf(slot) !== -1], "the guard at a slot of: " + label);
            if (decision.run) ended = slot;
        }
    }
    assert.throws(() => logic.nextRuns(TEN_RESTING, 0, 51, null, null), /is not 1\.\.50/);
    assert.throws(() => logic.nextRuns(TEN_RESTING, 0, 1, null), /needs the newest run/, "no reader of upcoming runs omits the run in progress");
    for (const [label, s, want] of REFUSED) assert.equal(logic.scheduleError(s), want, "refused: " + label);

    // Presets from a start date and a time.
    same(logic.presetSchedule("weekdays", "2026-01-13", "09:00"), WEEKDAYS_FROM("2026-01-13"), "weekdays preset");
    same(logic.presetSchedule("biweekly", "2026-01-13", "07:15").weekdays, ["tue"]);
    same(logic.presetSchedule("biweekly", "2026-01-13", "07:15").interval, 2);
    same(logic.presetSchedule("monthly-date", "2026-01-13", "09:00").monthly, { by: "date", day: 13 });
    same(logic.presetSchedule("monthly-weekday", "2026-01-13", "09:00").monthly, { by: "weekday", week: 2, weekday: "tue" });
    same(logic.presetSchedule("monthly-weekday", "2026-01-30", "09:00").monthly, { by: "weekday", week: -1, weekday: "fri" }, "a fifth week reads as the last");
    same(logic.presetSchedule("yearly", "2026-01-13", "09:00").yearly, { month: 1, day: 13 });
    for (const preset of logic.PRESETS) assert.equal(logic.scheduleError(logic.presetSchedule(preset, "2026-01-13", "09:00")), "", "preset judged: " + preset);
    assert.throws(() => logic.presetSchedule("hourly", "2026-01-13", "09:00"), /is not one of/);
    assert.throws(() => logic.presetSchedule("daily", "2026-13-01", "09:00"), /is not YYYY-MM-DD/);

    // The store.
    for (const [label, text, want] of STORE_REFUSED) same(logic.parseStore(text), { ok: false, error: want }, "store: " + label);
    same(logic.parseStore(JSON.stringify({ version: 2, automations: [automation({ command: "echo one\necho two" })] })).ok, true, "a multi-line command is accepted");
    const one = { version: 2, automations: [automation({})] };
    same(logic.parseStore(logic.serializeStore(one)), { ok: true, store: one }, "a store reads back as written");
    for (const s of [stepped("secondly", 10, { rest: 30 }), stepped("secondly", 10)]) {
        const resting = { version: 2, automations: [automation({ schedule: s })] };
        same(logic.parseStore(logic.serializeStore(resting)), { ok: true, store: resting }, "a version 2 store reads back with its rest or none: " + JSON.stringify(s));
    }
    const added = logic.addAutomation(logic.emptyStore(), { name: "Back up notes!", command: "true", schedule: schedule({}) });
    same(added.automation, { name: "Back up notes!", command: "true", enabled: true, schedule: schedule({}), timeoutSeconds: 3600, catchUp: false, requiresNetwork: true, workingDirectory: "", notifyEveryRun: false, id: "back-up-notes" }, "add fills the defaults and derives the id");
    same(logic.addAutomation(added.store, { name: "Back up notes", command: "true", schedule: schedule({}) }).automation.id, "back-up-notes-2", "a derived id steps past a taken one");
    same(logic.addAutomation(added.store, { id: "back-up-notes", name: "x", command: "true", schedule: schedule({}) }), { ok: false, error: "definition.id: taken=back-up-notes" });
    same(logic.addAutomation(added.store, { name: "x", command: "true", schedule: schedule({}), colour: "red" }), { ok: false, error: "definition.colour: unknown" });
    same(logic.addAutomation(added.store, { name: "x", command: "true" }), { ok: false, error: "definition.schedule: missing" });
    same(logic.editAutomation(added.store, "back-up-notes", { enabled: false }).automation.enabled, false);
    same(logic.editAutomation(added.store, "back-up-notes", { id: "other" }), { ok: false, error: "definition.id: fixed=back-up-notes" });
    same(logic.editAutomation(added.store, "nope", {}), { ok: false, error: "id: unknown=nope" });
    same(logic.editAutomation(added.store, "back-up-notes", { timeoutSeconds: 0 }), { ok: false, error: "definition.timeoutSeconds: want=1..86400" });
    same(logic.removeAutomation(added.store, "back-up-notes").store.automations, []);
    same(logic.removeAutomation(added.store, "nope"), { ok: false, error: "id: unknown=nope" });
    same(logic.parseGuardState("{\"handledThrough\":5}"), { ok: true, handledThrough: 5, endedAt: null }, "a guard state written before the rest reads as no ended run");
    same(logic.parseGuardState("{\"handledThrough\":5,\"endedAt\":7}"), { ok: true, handledThrough: 5, endedAt: 7 });
    same(logic.parseGuardState("{\"handledThrough\":5,\"endedAt\":-1}"), { ok: false, error: "guard.endedAt: want=ms" });
    same(logic.parseGuardState("{\"handledThrough\":-1}"), { ok: false, error: "guard.handledThrough: want=ms" });
    same(logic.parseGuardState("{\"handledThrough\":1,\"x\":2}"), { ok: false, error: "guard.x: unknown" });

    // Units and the crontab.
    assert.equal(logic.timerUnit(automation({ schedule: TWICE_DAILY, catchUp: true })), [
        "# Written by vgs.automations sync from automations.json; sync replaces it.",
        "[Unit]", "Description=VGS automation backup", "", "[Timer]",
        "OnCalendar=*-*-* 08:30:00", "OnCalendar=*-*-* 17:00:00", "AccuracySec=1s", "Persistent=true", "",
        "[Install]", "WantedBy=timers.target", ""].join("\n"));
    assert.match(logic.timerUnit(automation({})), /\nPersistent=false\n/, "no catch-up is Persistent=false");
    const service = logic.serviceUnit(automation({}), ["/usr/bin/flock", "/home/a b/100%/$HOME/\"q\"\\"], ["XDG_STATE_HOME=/s/100%/$HOME/\"q\"\\", "AUTOMATION_NOTE=$5"]);
    assert.match(service, /\nExecStart="\/usr\/bin\/flock" "\/home\/a b\/100%%\/\$\$HOME\/\\"q\\"\\\\"\n/, "ExecStart quotes every argument as systemd reads it");
    assert.match(service, /\nEnvironment="XDG_STATE_HOME=\/s\/100%%\/\$HOME\/\\"q\\"\\\\" "AUTOMATION_NOTE=\$5"\n/, "Environment= keeps $ single, since systemd does not expand it there");
    assert.match(service, /\nType=oneshot\n/);
    assert.throws(() => logic.systemdQuote("ExecStart", "a\nb"), /control character/);
    assert.throws(() => logic.systemdQuote("Environment", "a\nb"), /control character/);
    same(["vgs-automation-backup.timer", "vgs-automation-backup.service", "vgs-automation-Backup.timer", "other.timer", "vgs-automation-backup.timer~"].map(logic.isOwnedUnit), [true, true, false, false, false]);
    const lines = logic.cronLines([automation({ schedule: TWICE_DAILY }), automation({ id: "paused", enabled: false })], a => ["/bin/runner", "run", a.id], ["XDG_STATE_HOME=/it's"]);
    same(lines, ["30 8 * * * env 'XDG_STATE_HOME=/it'\\''s' '/bin/runner' 'run' 'backup'", "0 17 * * * env 'XDG_STATE_HOME=/it'\\''s' '/bin/runner' 'run' 'backup'"], "a paused automation has no line, and one without catch-up no startup line");
    same(logic.cronLines([automation({ catchUp: true }), automation({ id: "paused", enabled: false, catchUp: true })], a => ["/bin/runner", "run", a.id], ["X=1"]),
        ["0 9 * * * env 'X=1' '/bin/runner' 'run' 'backup'", "@reboot env 'X=1' '/bin/runner' 'run' 'backup'"], "catch-up adds a startup line with the same command; a paused automation has none");
    assert.throws(() => logic.cronQuote("/100%"), /control character or %/);
    const B = logic.CRON_BEGIN, E = logic.CRON_END;
    same(logic.crontabWith("", ["a"]), { ok: true, text: [B, "a", E, ""].join("\n") });
    same(logic.crontabWith(["MAILTO=x", "1 * * * * mine", ""].join("\n"), ["a"]), { ok: true, text: ["MAILTO=x", "1 * * * * mine", B, "a", E, ""].join("\n") }, "the user's lines stay");
    same(logic.crontabWith(["mine", B, "old", E, "after", ""].join("\n"), ["new"]), { ok: true, text: ["mine", "after", B, "new", E, ""].join("\n") }, "the block is replaced");
    same(logic.crontabWith(["mine", B, "old", E, ""].join("\n"), []), { ok: true, text: "mine\n" }, "no lines drop the block");
    same(logic.crontabWith([B, "old", E, ""].join("\n"), []), { ok: true, text: "" });
    same(logic.crontabWith(["mine", B, "old", ""].join("\n"), []), { ok: false, error: "crontab: block=malformed" });
    same(logic.crontabWith([B, E, B, E, ""].join("\n"), []), { ok: false, error: "crontab: block=malformed" });

    // Run records and history.
    same(logic.parseRunFile("backup@1767225600000-42.started.json"), { id: "backup", run: "1767225600000-42", kind: "started" });
    same(logic.parseRunFile("backup@1767225600000-42.ended.json").kind, "ended");
    same(logic.parseRunFile("backup@1767225600000-42.log").kind, "log");
    same([".backup@1767225600000-42.ended.json.tmp-9", "backup@17-42.log", "Backup@1767225600000-42.log"].map(logic.parseRunFile), [null, null, null]);
    assert.equal(logic.runFile("backup", "1767225600000-42", "ended"), "backup@1767225600000-42.ended.json");
    const started = (id, run, startedAt) => ({ version: 1, automation: id, run: run, name: "N", command: "c", directory: "/h", trigger: "scheduled", slot: null, startedAt: startedAt, transcript: "/r/" + id + "@" + run + ".log" });
    const ended = (id, run, startedAt, outcome) => Object.assign(started(id, run, startedAt), { endedAt: startedAt + 10, durationMs: 10, outcome: outcome, exitCode: outcome === "succeeded" ? 0 : 1, signal: null, reason: "", transcriptBytes: 5, truncated: false, snippet: "" });
    assert.equal(logic.recordError(started("a", "1767225600000-1", 1), "started"), "");
    assert.equal(logic.recordError(ended("a", "1767225600000-1", 1, "succeeded"), "ended"), "");
    assert.equal(logic.recordError(Object.assign(ended("a", "1767225600000-1", 1, "succeeded"), { outcome: "running" }), "ended"), "record.outcome: want=succeeded|failed|timeout|failed-start|skipped");
    assert.equal(logic.recordError(Object.assign(started("a", "1767225600000-1", 1), { trigger: "cron" }), "started"), "record.trigger: want=scheduled|manual");
    assert.equal(logic.recordError(Object.assign(ended("a", "1767225600000-1", 5, "failed"), { endedAt: 4 }), "ended"), "record.endedAt: want=ms>=startedAt");
    const records = {
        "a@1767225600000-1": { started: started("a", "1767225600000-1", 1000), ended: ended("a", "1767225600000-1", 1000, "failed") },
        "a@1767225600000-2": { started: started("a", "1767225600000-2", 2000), ended: null },
        "a@1767225600000-3": { started: started("a", "1767225600000-3", 3000), ended: null },
        "b@1767225600000-4": { started: started("b", "1767225600000-4", 4000), ended: null },
        "c@1767225600000-5": { started: { unreadable: "c@1767225600000-5.started.json" }, ended: null },
        "d@1767225600000-6": { started: started("d", "1767225600000-7", 6000), ended: null }
    };
    const history = logic.historyRows(records, ["a"]);
    same(history.rows.map(r => [r.automation, r.run, r.outcome, r.tone, r.icon]), [
        ["b", "1767225600000-4", "vanished", "danger", "circle-x"],
        ["a", "1767225600000-3", "running", "warning", "loader"],
        ["a", "1767225600000-2", "vanished", "danger", "circle-x"],
        ["a", "1767225600000-1", "failed", "danger", "circle-x"]
    ], "the held lock keeps the newest open run running; older and unheld ones vanished");
    same(history.refused, [{ key: "c@1767225600000-5", error: "record.unreadable: unknown" }, { key: "d@1767225600000-6", error: "record.run: want=d@1767225600000-6" }]);
    const DAY = 24 * 60 * 60 * 1000;
    const now = 100 * DAY;
    const aged = [
        { automation: "a", run: "old", startedAt: now - 30 * DAY - 1, outcome: "failed" },
        { automation: "a", run: "edge", startedAt: now - 30 * DAY, outcome: "succeeded" },
        { automation: "a", run: "live", startedAt: now - 40 * DAY, outcome: "running" },
        { automation: "b", run: "gone", startedAt: now - 31 * DAY, outcome: "vanished" }
    ];
    same(logic.prunable(aged, now, 30), ["a@old", "b@gone"], "30 days keep the edge and a running run");
    same(logic.prunable(aged, now, 1), ["a@old", "a@edge", "b@gone"]);
    // Beside the day cutoff an automation keeps its newest 720 runs that are
    // not running: an every-minute rule's 722 ended or vanished runs within
    // the window lose their two oldest, its running run and another
    // automation's runs stay.
    const MINUTE = 60 * 1000;
    const busy = [{ automation: "m", run: "live", startedAt: now - MINUTE / 2, outcome: "running" }];
    for (let k = 1; k <= 722; k++) busy.push({ automation: "m", run: "r" + k, startedAt: now - k * MINUTE, outcome: k === 722 ? "vanished" : "succeeded" });
    busy.push({ automation: "d", run: "d1", startedAt: now - 2 * DAY, outcome: "succeeded" });
    same(logic.prunable(busy, now, 30), ["m@r721", "m@r722"], "an automation keeps its newest 720 runs and its running one");
    same(logic.prunable(busy.slice().reverse(), now, 30), ["m@r722", "m@r721"], "the cap reads start times, not the rows' order");
    assert.throws(() => logic.prunable(aged, now, 31), /is not 1\.\.30/);

    // Outcomes and snippets.
    const local = { trigger: "manual", requiresNetwork: false, snippet: "", durationMs: 10, previous: null };
    same([
        { started: false, timedOut: false, exitCode: null, signal: null, reason: "shell=unknown" },
        { started: true, timedOut: true, exitCode: null, signal: "SIGTERM", reason: "timeout=5s" },
        { started: true, timedOut: false, exitCode: 0, signal: null, reason: "" },
        { started: true, timedOut: false, exitCode: 2, signal: null, reason: "" },
        { started: true, timedOut: false, exitCode: null, signal: "SIGKILL", reason: "" }
    ].map(ending => logic.outcomeOf(ending, local)), [
        { outcome: "failed-start", reason: "shell=unknown" }, { outcome: "timeout", reason: "timeout=5s" },
        { outcome: "succeeded", reason: "" }, { outcome: "failed", reason: "" }, { outcome: "failed", reason: "" }]);
    // A scheduled network command that failed on name resolution just
    // after its start: [label, ending change, context change, the skip
    // reason or failed]. The judge may read connectivity only where a row
    // gives a reading; the context's own reader refuses.
    const dnsExit = { started: true, timedOut: false, exitCode: 128, signal: null, reason: "" };
    const unread = () => { throw new Error("connectivity read for a run that cannot skip on it"); };
    // A reading as the runner hands it: what NetworkManager's own check
    // saw, by the shared reader (connectivityCheck).
    const reads = value => () => Connectivity.connectivityCheck(value);
    const afterSuccess = { outcome: "succeeded", reason: "" };
    const afterDns = { outcome: "skipped", reason: "network-dns" };
    const dnsContext = { trigger: "scheduled", requiresNetwork: true, snippet: "Cloning\nfatal: unable to access 'https://github.com/x/y/': Could not resolve host: github.com", durationMs: 800, previous: afterSuccess, connectivity: unread };
    // The gates that keep the failure, each held on both of the judge's
    // branches: after a success, which skips with no reading, and after a
    // DNS skip, which reads. [label, ending change, context change].
    const gates = [
        ["a manual trigger", {}, { trigger: "manual" }],
        ["no network requirement", {}, { requiresNetwork: false }],
        ["past the window", {}, { durationMs: 60001 }],
        ["a signal", { exitCode: null, signal: "SIGTERM" }, {}],
        ["another failure", {}, { snippet: "rsync: Permission denied" }]
    ];
    for (const [label, ending, context, outcome] of [
        ["curl and git", {}, {}, "network-dns"],
        ["OpenSSH", {}, { snippet: "ssh: Could not resolve hostname github.com: Name or service not known\nfatal: Could not read from remote repository." }, "network-dns"],
        ["glibc", {}, { snippet: "ping: github.com: Temporary failure in name resolution" }, "network-dns"],
        ["at the window's end", {}, { durationMs: 60000 }, "network-dns"],
        ["no internet after a DNS skip", {}, { previous: afterDns, connectivity: reads(1) }, "network-offline"],
        ["a captive portal on a first run", {}, { previous: null, connectivity: reads(2) }, "network-offline"],
        ["limited after a failure: an outage with the router up", {}, { previous: { outcome: "failed", reason: "" }, connectivity: reads(3) }, "network-offline"],
        ["limited after a DNS skip", {}, { previous: afterDns, connectivity: reads(3) }, "network-offline"],
        ["no internet after an offline skip", {}, { previous: { outcome: "skipped", reason: "network-offline-late" }, connectivity: reads(1) }, "network-offline"],
        ["the internet up after a DNS skip", {}, { previous: afterDns, connectivity: reads(4) }, "failed"],
        ["the internet up on a first run", {}, { previous: null, connectivity: reads(4) }, "failed"],
        ["the internet up after a failure", {}, { previous: { outcome: "failed", reason: "" }, connectivity: reads(4) }, "failed"],
        ["UNKNOWN after a failure", {}, { previous: { outcome: "failed", reason: "" }, connectivity: reads(0) }, "failed"],
        ["no reading after an offline skip", {}, { previous: { outcome: "skipped", reason: "network-offline" }, connectivity: reads(null) }, "failed"]
    ].concat(...gates.map(([label, ending, context]) => [afterSuccess, afterDns].map(previous =>
        [label + " after " + previous.outcome, ending, Object.assign({}, context, { previous }), "failed"])))
    ) same(logic.outcomeOf(Object.assign({}, dnsExit, ending), Object.assign({}, dnsContext, context)),
        outcome === "failed" ? { outcome: "failed", reason: "" } : { outcome: "skipped", reason: outcome }, "a DNS failure: " + label);
    for (const previous of [afterSuccess, afterDns])
        same(logic.outcomeOf(Object.assign({}, dnsExit, { timedOut: true, exitCode: null, signal: "SIGTERM", reason: "timeout=5s" }), Object.assign({}, dnsContext, { previous })), { outcome: "timeout", reason: "timeout=5s" }, "a DNS failure: a timeout after " + previous.outcome);
    same(logic.snippetOf(["one", "", "two", "three", "four", "five", "six  "], ["out"]), "two\nthree\nfour\nfive\nsix", "the last five stderr lines");
    same(logic.snippetOf([], ["", "only stdout"]), "only stdout", "stdout when stderr is empty");
    same(logic.snippetOf(["x".repeat(500)], []).length, 400, "a snippet is capped");
    // A snippet line as plain text: [label, line, plain].
    for (const [label, line, plain] of [
        ["colour, whole", "\u001b[1;31merror:\u001b[0m disk full", "error: disk full"],
        ["colour in the 8-bit form", "\u009b31mred\u009b0m", "red"],
        ["a CSI sequence with intermediates", "a\u001b[2 qb", "ab"],
        ["a hyperlink keeps its text", "see \u001b]8;;https://x.test/a\u001b\\docs\u001b]8;;\u001b\\ now", "see docs now"],
        ["a title ended by BEL", "\u001b]0;make\u0007done", "done"],
        ["an OSC string to the line's end", "ok\u001b]0;never ended", "ok"],
        ["tput sgr0", "bold\u001b(B\u001b[m", "bold"],
        ["a lone ESC", "a\u001b", "a"],
        ["other control characters, a tab kept", "a\u0007b\tc\u007f\u0085d", "ab\tcd"]
    ]) same(logic.snippetOf([line], []), plain, "a snippet line as plain text: " + label);

    // Notifications: an error always; a start and a success only when asked.
    const failed = Object.assign(ended("backup", "1767225600000-1", 1000, "failed"), { exitCode: 3, snippet: "disk <full> & gone", transcript: "/r/t.log" });
    same(logic.notificationFor("end", automation({}), failed, null), { summary: "Back up failed", body: "disk <full> & gone", urgency: "critical", icon: "circle-x", tone: "danger", click: "open", open: "/r/t.log" });
    // A failed run's body: [label, stderr lines, stdout lines, body], the
    // snippet built as the engine builds it. The notice delivers the run's
    // cause as plain text, cut at 120 characters with an ellipsis; the
    // generic sentence only when the run printed nothing.
    const GENERIC = "The automation failed. Open Automations to read its output.";
    const REFUSAL = "refused: local edits on paths the update changes: docs/hosts/px13.md";
    for (const [label, stderr, stdout, want] of [
        ["stderr over stdout", [REFUSAL], ["Fetching origin"], REFUSAL],
        ["2026-11-01 git not-found cause before its advice", ["ERROR: Repository not found.", "fatal: Could not read from remote repository.", "", "Please make sure you have the correct access rights", "and the repository exists."], ["fail vgs fetch"], "ERROR: Repository not found."],
        ["2026-11-01 refusal before its mail follow-up", [REFUSAL, "mail to Jarvis failed; the next run retries it"], [], REFUSAL],
        ["an outcome marker wins over a later error", ["fail vgs fetch", "fatal: mail delivery failed", "will retry"], [], "fail vgs fetch"],
        ["the last error block keeps its first header", ["ERROR: earlier failure", "earlier advice", "ERROR: Repository not found.", "fatal: Could not read from remote repository.", "and the repository exists."], [], "ERROR: Repository not found."],
        ["stderr over a later stdout summary", ["From https://x.test/r", "   1a2b..3c4d  main -> origin/main"], ["=== 1 failed ==="], "1a2b..3c4d  main -> origin/main"],
        ["stdout when stderr is empty", [], ["Fetching origin", REFUSAL], REFUSAL],
        ["stdout when stderr is blank", ["", "  "], ["error: no route to host"], "error: no route to host"],
        ["trailing blank lines", ["error: no route to host", "", "   "], [], "error: no route to host"],
        ["no output", [], [], GENERIC],
        ["only blank lines", ["", " "], [" "], GENERIC],
        ["a line at the bound", ["y".repeat(120)], [], "y".repeat(120)],
        ["a long line", ["x".repeat(130)], [], "x".repeat(119) + "\u2026"],
        ["a long line cut after a space", ["x".repeat(118) + " yz"], [], "x".repeat(118) + "\u2026"],
        ["a long line cut inside a surrogate pair", ["a".repeat(118) + "\u{1f600}z"], [], "a".repeat(118) + "\u2026"],
        ["forced colour", ["\u001b[1;31merror:\u001b[0m disk full"], [], "error: disk full"],
        ["control characters", ["a\u0007b\tc\u001b[0m\u009b0md\r"], [], "ab cd"]
    ]) {
        const snippet = logic.snippetOf(stderr, stdout);
        same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { snippet: snippet }), null).body, want, "failure line: " + label);
        same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { snippet: snippet }), { notice: null, failures: 1, since: failed.startedAt, alertedAt: null }).body, want + " (2 failed runs since 00:00)", "failure line under a streak: " + label);
    }
    // A record holds a snippet the judge accepts as any string; its last
    // non-blank line still reaches the notice as plain text.
    same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { snippet: "\u001b[31mred\u001b[0m\u0007\tline\n\n \n" }), null).body, "red line", "a record's snippet line reads as plain text");
    same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { signal: "SIGTERM", exitCode: null, snippet: "Terminated" }), null).body, "The automation was stopped. Open Automations to read its output.", "a stopped run names the signal, not its output");
    same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { outcome: "timeout", durationMs: 61500, snippet: "" }), null).body, "Timed out after 1m 2s");
    same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { outcome: "failed-start", reason: "directory=ENOENT path=/x", snippet: "" }), null).body, "The work folder is unavailable. Choose another folder in Automations.");
    same(logic.notificationFor("end", automation({}), Object.assign({}, failed, { signal: "SIGKILL", exitCode: null, snippet: "" }), null).body, "The automation was stopped. Open Automations to read its output.");
    same(logic.notificationFor("end", automation({ notifyEveryRun: true }), failed, null).icon, "circle-x", "an error is an error with the toggle on");
    const good = Object.assign({}, failed, { outcome: "succeeded", exitCode: 0, durationMs: 4200, snippet: "Copying notes\nBacked up notes" });
    same(logic.notificationFor("end", automation({}), good, null), null, "no success notification without the toggle");
    same(logic.notificationFor("end", automation({ notifyEveryRun: true }), good, null), { summary: "Back up finished", body: "Backed up notes", urgency: "low", icon: "circle-check", tone: "success", click: "open", open: "/r/t.log" }, "an opted-in success names the job and gives its last output line");
    same(logic.notificationFor("start", automation({}), started("backup", "1767225600000-1", 1)), null, "no start notification without the toggle");
    same(logic.notificationFor("start", automation({ notifyEveryRun: true, command: "a < b" }), started("backup", "1767225600000-1", 1)), { summary: "Back up started", body: "The automation is running.", urgency: "low", icon: "play", tone: "warning", click: "none", open: "" });
    assert.throws(() => logic.notificationFor("middle", automation({}), failed), /is not start or end/);
    same(logic.notifySendArgs(logic.notificationFor("end", automation({}), failed, null), 17), [
        "--app-name=Automations", "--urgency=critical", "--print-id",
        "--hint=string:x-vgs-avatar:calendar-clock", "--hint=string:x-vgs-icon:circle-x", "--hint=string:x-vgs-tone:danger", "--hint=string:x-vgs-click:open",
        "--hint=string:x-vgs-open:/r/t.log", "--replace-id=17", "--", "Back up failed", "disk &lt;full&gt; &amp; gone"]);
    same(logic.notifySendArgs(logic.notificationFor("end", automation({}), Object.assign({}, failed, { snippet: "<b>bold</b> &amp; [Setup](page:vgs.automations)" }), null), null).slice(-1), ["&lt;b&gt;bold&lt;/b&gt; &amp;amp; [Setup](page:vgs.automations)"], "an output line reaches the server as plain text");
    same(logic.notifySendArgs({ summary: "-s", body: "--b", urgency: "low", icon: "play", tone: "warning", click: "none", open: "" }, null).slice(-3), ["--", "-s", "--b"], "the text follows --");

    // A failure streak, one rule for every automation: [label, the
    // automation's fields, the streak before, the run, whether notify-send
    // delivered the end's notification, the notification as { summary,
    // urgency, body } or null, the streak after]. The notice the run leaves
    // is the one notify-send printed when delivered, the streak's own when
    // nothing was sent, and none when a send failed. Days are local: in Los
    // Angeles the alert at 09:00 on 1 January and the failure at 23:00 that
    // evening fall on one local day and two UTC days.
    process.env.TZ = "America/Los_Angeles";
    const SERVER = "4b1d2c3e4f5a6b7c8d9e0f1a2b3c4d5e :1.7";
    const notice = { id: 41, server: SERVER };
    const failedAt = (iso, extra) => Object.assign(ended("backup", at(iso) + "-1", at(iso), "failed"), { transcript: "/r/t.log" }, extra);
    const first = failedAt("2026-01-01T17:00:00Z");
    const evening = failedAt("2026-01-02T07:00:00Z", { snippet: "Checking disk\nDisk still full" });
    const nextDay = failedAt("2026-01-02T08:30:00Z", { outcome: "timeout", durationMs: 61000 });
    const recovered = Object.assign({}, first, { outcome: "succeeded", exitCode: 0, startedAt: at("2026-01-02T09:00:00Z"), endedAt: at("2026-01-02T09:00:04Z"), durationMs: 4200 });
    const recoveryWithOutput = Object.assign({}, recovered, { snippet: "Copying notes\n\u001b[32mSaved <notes>\u001b[0m\t& index\n " });
    const FAILED = "The automation failed. Open Automations to read its output.";
    const opened = { notice: notice, failures: 1, since: first.startedAt, alertedAt: first.endedAt };
    const twice = { notice: notice, failures: 2, since: first.startedAt, alertedAt: first.endedAt };
    const unshown = { notice: null, failures: 1, since: first.startedAt, alertedAt: null };
    const reminded = { notice: notice, failures: 3, since: first.startedAt, alertedAt: nextDay.endedAt };
    for (const [label, fields, before, rec, delivered, want, after] of [
        ["the first failure alerts", {}, null, first, true,
            { summary: "Back up failed", urgency: "critical", body: FAILED }, opened],
        ["a later failure on the alert's local day sends nothing", {}, opened, evening, false,
            null, twice],
        ["a later failure on a new local day alerts with the count", {}, twice, nextDay, true,
            { summary: "Back up failed", urgency: "critical", body: "Timed out after 1m 1s (3 failed runs since Thu 1 Jan 2026 09:00)" }, reminded],
        ["an alert notify-send did not deliver opens a streak with no alert", {}, null, first, false,
            { summary: "Back up failed", urgency: "critical", body: FAILED }, unshown],
        ["a streak with no alert shown alerts on its day", {}, unshown, evening, true,
            { summary: "Back up failed", urgency: "critical", body: "Disk still full (2 failed runs since 09:00)" }, Object.assign({}, twice, { alertedAt: evening.endedAt })],
        ["a success after a streak names the recovery without output", {}, reminded, recovered, true,
            { summary: "Back up succeeded again", urgency: "low", body: "" }, null],
        ["a success after one failure gives the recovery's last output line", {}, opened, recoveryWithOutput, true,
            { summary: "Back up succeeded again", urgency: "low", body: "Saved <notes> & index" }, null],
        ["a success with no streak sends nothing", {}, null, recovered, false,
            null, null],
        ["every run: the first failure alerts", { notifyEveryRun: true }, null, first, true,
            { summary: "Back up failed", urgency: "critical", body: FAILED }, opened],
        ["every run: a same-day failure ends its start notice without an alert", { notifyEveryRun: true }, opened, evening, true,
            { summary: "Back up failed", urgency: "normal", body: "Disk still full (2 failed runs since 09:00)" }, twice],
        ["every run: a new-day failure alerts with the count", { notifyEveryRun: true }, twice, nextDay, true,
            { summary: "Back up failed", urgency: "critical", body: "Timed out after 1m 1s (3 failed runs since Thu 1 Jan 2026 09:00)" }, reminded],
        ["every run: recovered outranks finished", { notifyEveryRun: true }, reminded, recovered, true,
            { summary: "Back up succeeded again", urgency: "low", body: "" }, null],
        ["every run: a success with no streak finishes", { notifyEveryRun: true }, null, recovered, true,
            { summary: "Back up finished", urgency: "low", body: "" }, null]
    ]) {
        const n = logic.notificationFor("end", automation(fields), rec, before);
        same(n === null ? null : { summary: n.summary, urgency: n.urgency, body: n.body }, want, "notice: " + label);
        const left = delivered ? notice : n === null && before !== null ? before.notice : null;
        same(logic.streakAfter(rec, before, left, delivered), after, "streak: " + label);
    }
    // The runner replaces the streak's notice on the server that owns the
    // name now: a reminder and the recovered notice replace the alert.
    same(logic.notifySendArgs(logic.notificationFor("end", automation({}), nextDay, twice), logic.replaceIdFor(twice.notice, SERVER)).filter(a => /^--(urgency|replace-id)=/.test(a)), ["--urgency=critical", "--replace-id=41"]);
    same(logic.notifySendArgs(logic.notificationFor("end", automation({}), recovered, reminded), logic.replaceIdFor(reminded.notice, SERVER)).filter(a => /^--(urgency|replace-id)=/.test(a)), ["--urgency=low", "--replace-id=41"]);
    same(logic.notifySendArgs(logic.notificationFor("end", automation({}), recoveryWithOutput, opened), null).slice(-2), ["Back up succeeded again", "Saved &lt;notes&gt; &amp; index"], "recovery output reaches the server as plain text");
    process.env.TZ = "UTC";
    for (const streak of [reminded, unshown]) same(logic.parseStreak(logic.serializeStreak(streak)), { ok: true, streak: streak }, "a streak reads back as written");
    same(logic.serializeStreak(unshown), '{"notice":null,"failures":1,"since":' + first.startedAt + '}\n', "a streak with no alert shown names none");
    same(logic.parseStreak('{"notice":null,"failures":1,"since":0}'), { ok: true, streak: { notice: null, failures: 1, since: 0, alertedAt: null } }, "a file with no alert time reads as no alert shown");
    for (const [text, error] of [
        ["{", "streak: not-json"],
        ["[]", "streak: want=object"],
        ['{"notice":null,"failures":1,"since":0,"x":1}', "streak.x: unknown"],
        ['{"notice":41,"failures":1,"since":0}', "streak.notice: want={id,server}|null"],
        ['{"notice":{"id":0,"server":"b :1.7"},"failures":1,"since":0}', "streak.notice: want={id,server}|null"],
        ['{"notice":{"id":41},"failures":1,"since":0}', "streak.notice: want={id,server}|null"],
        ['{"notice":{"id":41,"server":""},"failures":1,"since":0}', "streak.notice: want={id,server}|null"],
        ['{"notice":{"id":41,"server":"b :1.7","x":1},"failures":1,"since":0}', "streak.notice: want={id,server}|null"],
        ['{"notice":null,"failures":0,"since":0}', "streak.failures: want=count"],
        ['{"notice":null,"failures":1}', "streak.since: want=ms"],
        ['{"notice":null,"failures":1,"since":0,"alertedAt":null}', "streak.alertedAt: want=ms"],
        ['{"notice":null,"failures":1,"since":0,"alertedAt":-1}', "streak.alertedAt: want=ms"]
    ]) same(logic.parseStreak(text), { ok: false, error: error }, "streak refused: " + text);

    // The notification server: the bus id and the name's owner from
    // busctl --json=short. A notice is replaced on its own server alone: a
    // restarted shell has a new unique name on the same bus, and a fresh
    // bus (a new login or a reboot) a new bus id though it may hand out the
    // same unique name again.
    const reply = value => JSON.stringify({ type: "s", data: [value] });
    same(logic.notificationServer(reply("4b1d2c3e4f5a6b7c8d9e0f1a2b3c4d5e"), reply(":1.7")), SERVER);
    for (const [bus, owner, why] of [
        [null, reply(":1.7"), "no bus id"],
        [reply("4b1d"), null, "no owner"],
        ["s \"4b1d\"", reply(":1.7"), "not json"],
        [JSON.stringify({ type: "u", data: [7] }), reply(":1.7"), "not a string"],
        [JSON.stringify({ type: "s", data: ["a", "b"] }), reply(":1.7"), "two values"],
        [reply(""), reply(":1.7"), "an empty id"],
        [reply("a b"), reply(":1.7"), "a space would join two pairs alike"]
    ]) same(logic.notificationServer(bus, owner), null, "no server: " + why);
    for (const [server, want, why] of [
        [SERVER, 41, "the same server"],
        ["4b1d2c3e4f5a6b7c8d9e0f1a2b3c4d5e :1.9", null, "a restarted shell on the same bus"],
        ["0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f0f :1.7", null, "a fresh bus handing out the same unique name"],
        [null, null, "an unknown server"]
    ]) same(logic.replaceIdFor(notice, server), want, "replace: " + why);
    same(logic.replaceIdFor(null, SERVER), null, "no notice replaces none");

    // The runner's readiness: only ready admits, an unreadable check waits
    // as unavailable, and grace expiry never admits.
    for (const readiness of ["ready", "not-ready", "unreadable"]) {
        for (const elapsed of [0, 59999, 60000, 900000]) {
            const result = logic.networkAdmission(true, readiness, elapsed);
            same(result.admit, readiness === "ready");
            same(result.diagnostic, readiness === "ready" ? null : readiness === "unreadable" ? "unavailable" : elapsed < 60000 ? "grace" : "offline");
            same(logic.networkAdmission(false, readiness, elapsed), { admit: true, diagnostic: null });
        }
    }
    same(logic.networkAdmission(true, "unreadable", 900000), { admit: false, diagnostic: "unavailable" });
    for (const [elapsed, seconds] of [[0, 5], [57000, 3], [59500, 1], [60000, 5], [900000, 5]])
        same(logic.networkWaitSeconds(elapsed), seconds);
    const oldAutomation = automation({ catchUp: true, command: "printf preserve", workingDirectory: "/tmp", notifyEveryRun: true });
    delete oldAutomation.requiresNetwork;
    const oldStore = { version: 1, automations: [oldAutomation] };
    const converted = logic.convertStoreV1(JSON.stringify(oldStore));
    same(converted, { ok: true, store: { version: 2, automations: [Object.assign({}, oldAutomation, { requiresNetwork: true })] } });
    same(logic.parseStore(JSON.stringify(oldStore)).ok, false, "current reader never accepts v1");
    for (const rejected of [converted.store, { version: 3, automations: [] }, { version: 1, automations: [automation({})] }, { version: 1, automations: [{ name: "Broken" }] }])
        same(logic.convertStoreV1(JSON.stringify(rejected)).ok, false, "conversion is not an old-form reader");
    for (const value of [null, 1, "true"]) same(logic.automationError(automation({ requiresNetwork: value }), "definition"), "definition.requiresNetwork: want=boolean");
    const pending = { version: 1, kind: "network", phase: "waiting", token: "token", owner: { pid: 42, startTime: "100", bootId: "boot" }, dueAt: at("2026-01-04T09:00:00Z"), trigger: "scheduled", diagnostic: "unavailable", definition: automation({ requiresNetwork: true }), engine: "/engine" };
    same(logic.parsePending(JSON.stringify(pending)), { ok: true, pending });
    for (const change of [{ dueAt: null }, { phase: "other" }, { diagnostic: "online" }, { owner: { pid: 42, startTime: 100, bootId: "boot" } }, { definition: oldAutomation }, { engine: "relative" }])
        same(logic.parsePending(JSON.stringify(Object.assign({}, pending, change))).ok, false);
    const waitingRows = logic.listRows({ version: 2, automations: [automation({ schedule: UNTIL })] }, [], at("2026-02-01T12:00:00Z"), { backup: pending });
    same([waitingRows[0].state, waitingRows[0].pending.dueAt, waitingRows[0].nextRun], ["waiting", pending.dueAt, null], "a waiting Once or ended schedule retains original due time");
    same(logic.refreshDelay({ automations: waitingRows }, 0), 5000, "waiting markers are reread for liveness");
    same(logic.statusValues({ scheduler: "systemd", linger: "yes", automations: waitingRows }).active, 1);
    const pausedStore = { version: 2, automations: [automation({ enabled: false })] };
    same(logic.listRows(pausedStore, [], 0, { backup: pending })[0].state, "paused");
    same(logic.listRows(pausedStore, [], 0, { backup: Object.assign({}, pending, { trigger: "manual" }) })[0].state, "waiting", "manual work may wait on a paused automation");
    const runningRows = [{ automation: "backup", outcome: "running", tone: "warning", run: "live", startedAt: 1, endedAt: null, transcript: "/run" }];
    same(logic.listRows({ version: 2, automations: [automation({})] }, runningRows, 0, { backup: pending })[0].pending, null);
    const skipped = { outcome: "skipped", reason: "network-dns", transcript: "/r/s.log" };
    const priorStreak = { failures: 3, since: 1, notice: null, alertedAt: null };
    same(logic.notificationFor("end", automation({}), skipped, priorStreak), null, "a skip sends no alert");
    same(logic.notificationFor("end", automation({ notifyEveryRun: true }), skipped, priorStreak), { summary: "Back up skipped", body: "The network was not ready", urgency: "low", icon: "circle-minus", tone: "info", click: "open", open: "/r/s.log" }, "under notifyEveryRun a skip ends its start notice");
    same(logic.streakAfter(skipped, priorStreak, null), priorStreak);
    same(["network-offline-late", "network-offline", "network-dns", "cancelled-before-start", "unknown"].map(logic.skipText), ["No internet connection", "No internet connection", "The network was not ready", "Cancelled before it started", ""]);

    // List rows, status and the refresh.
    const listed = logic.listRows({ version: 2, automations: [automation({}), automation({ id: "off", name: "Off", enabled: false }), automation({ id: "done", name: "Done", schedule: UNTIL })] },
        [{ automation: "backup", run: "r2", outcome: "failed", reason: "", tone: "danger", startedAt: 5, endedAt: 6, transcript: "/t2" }, { automation: "backup", run: "r1", outcome: "succeeded", reason: "", tone: "success", startedAt: 1, endedAt: 2, transcript: "/t1" },
            { automation: "done", run: "r3", outcome: "skipped", reason: "network-dns", tone: "neutral", startedAt: 7, endedAt: 8, transcript: "/t3" }],
        at("2026-02-01T12:00:00Z"));
    same(listed[2].lastRun.reason, "network-dns", "a list row's last run names why it was skipped");
    same(listed.map(r => [r.id, r.state, r.nextRun === null ? null : iso(r.nextRun), r.lastRun === null ? null : r.lastRun.run]), [["backup", "scheduled", "2026-02-02T09:00:00Z", "r2"], ["off", "paused", null, null], ["done", "ended", null, "r3"]]);
    const values = logic.statusValues({ scheduler: "cron", linger: "no", automations: listed });
    same(values, {
        scheduler: { tone: "warning", text: "Works, with the older scheduler cron" },
        // The Setup tone rule (design-system.md, Steps.js stepOpen): the
        // optional While logged out step reads info while it is open.
        linger: { tone: "info", text: "Automations run only while you are logged in", action: true },
        active: 1,
        nextRun: "Mon 2 Feb 2026 09:00",
        lastRuns: { tone: "danger", text: "Failing: Back up" }
    });
    assert.throws(() => logic.statusValues({ scheduler: "at", linger: "no", automations: [] }), /is not one of systemd, cron, none/);
    same(logic.statusValues({ scheduler: "systemd", linger: "yes", automations: [] }).lastRuns, { tone: "ok", text: "No automations" });
    same(logic.statusValues({ scheduler: "systemd", linger: "yes", automations: [] }).linger, { tone: "ok", text: "Automations also run while you are logged out" }, "lingering on offers no action");
    const lingerUnknown = logic.statusValues({ scheduler: "systemd", linger: "unknown", automations: [] }).linger;
    same([lingerUnknown.tone, Object.hasOwn(lingerUnknown, "action"), lingerUnknown.available, typeof lingerUnknown.hint === "string" && lingerUnknown.hint !== ""], ["info", false, false, true],
        "an unanswered loginctl offers no action and reads Not available with a hint");
    assert.equal(logic.refreshDelay({ automations: listed }, at("2026-02-02T08:00:00Z")), 3601000, "a second after the next run");
    // A rest longer than the step: the next run, the bar's and the refresh
    // are the first slot the guard runs. [label, history rows, now, the
    // guard ends, the state, the next run, the bar's next run].
    const resting = { version: 2, automations: [automation({ id: "rest", name: "Rest", schedule: HOURLY_RESTING })] };
    const inProgress = [{ automation: "rest", run: "live", outcome: "running", reason: "", tone: "warning", startedAt: at("2026-02-01T14:00:00Z"), endedAt: null, transcript: "/t" }];
    const LIST_REST = [
        ["the next run waits out the rest after the last run's end", [], "2026-02-01T12:00:30Z", { rest: at("2026-02-01T12:00:30Z") }, "scheduled", "2026-02-01T15:00:00Z", "Sun 1 Feb 2026 15:00"],
        ["no ended run takes no rest", [], "2026-02-01T12:00:30Z", { rest: null }, "scheduled", "2026-02-01T13:00:00Z", "Sun 1 Feb 2026 13:00"],
        ["an automation the guard states omit has no ended run", [], "2026-02-01T12:00:30Z", undefined, "scheduled", "2026-02-01T13:00:00Z", "Sun 1 Feb 2026 13:00"],
        ["a run in progress rests from now, not from the run before it", inProgress, "2026-02-01T14:05:00Z", { rest: at("2026-02-01T11:00:30Z") }, "running", "2026-02-01T17:00:00Z", "Sun 1 Feb 2026 17:00"]
    ];
    for (const [label, history, now, ends, state, next, bar] of LIST_REST) {
        const row = logic.listRows(resting, history, at(now), {}, ends)[0];
        same([row.state, iso(row.nextRun)], [state, next], "list: " + label);
        same(logic.statusValues({ scheduler: "systemd", linger: "yes", automations: [row] }).nextRun, bar, "the bar's next run: " + label);
        assert.equal(logic.refreshDelay({ automations: [row] }, at(now)), at(next) - at(now) + 1000, "the refresh: " + label);
    }
    assert.equal(logic.refreshDelay({ automations: [] }, 0), 24 * 60 * 60 * 1000, "at most a day");
    same(logic.changedKeys({ a: 1, b: { x: 1 } }, { a: 1, b: { x: 2 }, c: 3 }), ["b", "c"]);

    // The Engine status: a failure stays until the same operation succeeds.
    let failures = logic.withOutcome({}, "sync", "sync exit=1 Failed to reload");
    failures = logic.withOutcome(failures, "list", "");
    same(logic.engineProblem(failures), { tone: "danger", text: "The automation request failed. VGS could not tell why. Check the result in Automations before trying again." }, "a list that succeeds keeps the sync failure");
    failures = logic.withOutcome(failures, "prune", "prune exit=1 x");
    same(logic.engineProblem(failures ).text, "The automation request failed. VGS could not tell why. Check the result in Automations before trying again.", "the first operation's failure is named");
    failures = logic.withOutcome(failures, "sync", "");
    same(logic.engineProblem(failures), { tone: "danger", text: "The automation request failed. VGS could not tell why. Check the result in Automations before trying again." });
    same(logic.engineProblem(logic.withOutcome(failures, "prune", "")), { tone: "ok", text: "None" });
    same(logic.withOutcome({}, "list", "x".repeat(300)).list.length, 200);
    assert.throws(() => logic.withOutcome({}, "run", ""), /is not one of sync, list, prune/);

    // Daylight saving, as systemd reads it: a skipped time does not occur
    // that day, and a repeated time occurs once, at its first instant.
    process.env.TZ = "America/Los_Angeles";
    same(logic.nextOccurrences(schedule({ times: ["02:30"] }), at("2026-03-07T00:00:00Z"), 3).map(iso), ["2026-03-07T10:30:00Z", "2026-03-09T09:30:00Z", "2026-03-10T09:30:00Z"], "02:30 skipped on 8 March");
    same(logic.nextOccurrences(schedule({ times: ["01:30"] }), at("2026-10-31T12:00:00Z"), 2).map(iso), ["2026-11-01T08:30:00Z", "2026-11-02T09:30:00Z"], "01:30 once on 1 November");
    // Every N minutes and hours: 29 March skips 02:00 to 02:50 CET, and 25
    // October repeats 02:00 to 02:50, whose CEST instants alone occur.
    process.env.TZ = "Europe/Berlin";
    same(logic.nextOccurrences(EVERY_10_MINUTES, at("2026-03-29T00:35:00Z"), 3).map(iso), ["2026-03-29T00:40:00Z", "2026-03-29T00:50:00Z", "2026-03-29T01:00:00Z"], "01:50 CET is followed by 03:00 CEST");
    same(logic.nextOccurrences(EVERY_2_HOURS, at("2026-03-28T23:30:00Z"), 2).map(iso), ["2026-03-29T02:00:00Z", "2026-03-29T04:00:00Z"], "02:00 is skipped on 29 March");
    same(logic.nextOccurrences(EVERY_10_MINUTES, at("2026-10-25T00:35:00Z"), 3).map(iso), ["2026-10-25T00:40:00Z", "2026-10-25T00:50:00Z", "2026-10-25T02:00:00Z"], "02:50 CEST is followed by 03:00 CET");
    // cron runs a repeated wildcard time again in its second pass; the
    // guard finds that slot handled by the first.
    const repeated = [
        ["every 10 minutes at 02:00 CET", EVERY_10_MINUTES, "2026-10-25T01:00:00Z", "2026-10-25T00:50:00Z", { run: false, slot: "2026-10-25T00:50:00Z", reason: "handled" }],
        ["every 10 minutes at 02:40 CET", EVERY_10_MINUTES, "2026-10-25T01:40:00Z", "2026-10-25T00:50:00Z", { run: false, slot: "2026-10-25T00:50:00Z", reason: "handled" }],
        ["every hour at 02:00 CET", EVERY_HOUR, "2026-10-25T01:00:00Z", "2026-10-25T00:00:00Z", { run: false, slot: "2026-10-25T00:00:00Z", reason: "handled" }]
    ];
    for (const [label, s, now, handled, want] of repeated) {
        const got = logic.guard(s, at(now), at(handled), false, null);
        same({ run: got.run, slot: got.slot === null ? null : iso(got.slot), reason: got.reason }, want, "guard in the repeated hour: " + label);
    }
    process.env.TZ = "UTC";

    // The sync-job receiver's requests: [case, text, accepted action].
    for (const [label, text, action] of [
        ["a new sync job", JSON.stringify({ action: "new", available: ["rsync"] }), "new"],
        ["no engine here", JSON.stringify({ action: "new", available: [] }), "new"],
        ["a listed automation's Remove", JSON.stringify({ action: "remove", id: "backup" }), "remove"],
        ["an unlisted automation", JSON.stringify({ action: "remove", id: "other" }), null],
        ["an unknown engine", JSON.stringify({ action: "new", available: ["sh -c x"] }), null],
        ["a key too many", JSON.stringify({ action: "new", available: ["rsync"], command: "rm -rf ~" }), null],
        ["another action", JSON.stringify({ action: "run", id: "backup" }), null],
        ["not JSON", "remove backup", null]
    ]) {
        const got = logic.syncJobRequest(text, ["backup"]);
        same(got === null ? null : got.action, action, "sync job request: " + label);
    }
}

function WEEKDAYS_FROM(start) {
    return { interval: 1, times: ["09:00"], start: start, end: { type: "never" }, frequency: "weekly", weekdays: ["mon", "tue", "wed", "thu", "fri"] };
}

// ------------------------------------------------ systemd-analyze preview

// The rows compared with systemd: [label, schedule, zone, after, exact].
// An exact row's next ten instants equal systemd's; a narrowed row's are
// systemd's minus the ones the guard drops, and `dropped` names one.
const PREVIEW = [
    ["daily", schedule({}), "UTC", "2026-01-01T10:00:00Z", true],
    ["weekdays", WEEKDAYS, "UTC", "2026-01-01T10:00:00Z", true],
    ["several times a day", schedule({ times: ["06:00", "12:15", "23:59"] }), "UTC", "2026-01-01T10:00:00Z", true],
    ["monthly by date", MONTHLY_DATE, "UTC", "2026-01-01T10:00:00Z", true],
    ["monthly on the second Tuesday", SECOND_TUESDAY, "UTC", "2026-01-01T10:00:00Z", true],
    ["monthly on the last Friday", LAST_FRIDAY, "UTC", "2026-01-01T10:00:00Z", true],
    ["monthly on the fifth Monday", FIFTH_MONDAY, "UTC", "2026-01-01T10:00:00Z", true],
    ["yearly", YEARLY, "UTC", "2026-01-01T10:00:00Z", true],
    ["monthly UTC across the Pacific clock change", UTC_MONTHLY, "America/Los_Angeles", "2026-10-31T00:00:00Z", true],
    ["29 February", LEAP_DAY, "UTC", "2026-01-01T10:00:00Z", true],
    ["daily across daylight saving", schedule({ times: ["01:30", "02:30"] }), "America/Los_Angeles", "2026-03-05T10:00:00Z", true],
    ["daily across the fall back", schedule({ times: ["01:30"] }), "America/Los_Angeles", "2026-10-28T10:00:00Z", true],
    ["every 2 weeks with anchor parity", BIWEEKLY, "UTC", "2026-01-06T00:00:00Z", false, "2026-01-12T09:00:00Z"],
    ["every 3 days", EVERY_3_DAYS, "UTC", "2026-01-01T00:00:00Z", false, "2026-01-03T09:00:00Z"],
    ["ends on a date", UNTIL, "UTC", "2026-01-01T10:00:00Z", false, "2026-01-05T09:00:00Z"],
    ["ends after 5", FIVE_TIMES, "UTC", "2026-01-01T00:00:00Z", false, "2026-01-21T09:00:00Z"]
];

function systemdInstants(analyze, expression, zone, afterMs, count) {
    const out = childProcess.spawnSync(analyze, ["calendar", "--iterations=" + count, "--base-time=@" + Math.floor(afterMs / 1000), expression], { encoding: "utf8", env: { PATH: process.env.PATH, TZ: zone, LC_ALL: "C" } });
    assert.equal(out.status, 0, "systemd-analyze calendar " + expression + ": " + out.stderr);
    const instants = [];
    const lines = out.stdout.split("\n");
    for (let i = 0; i < lines.length; i++) {
        const m = /^\s*(?:Next elapse|Iteration #\d+): \w{3} (\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) (\S+)$/.exec(lines[i]);
        if (m === null) continue;
        // A zone other than UTC prints the instant again in UTC on the next line.
        const utc = m[2] === "UTC" ? m[1] : /^\s*\(in UTC\): \w{3} (\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) UTC$/.exec(lines[i + 1])[1];
        instants.push(Date.parse(utc.replace(" ", "T") + "Z"));
    }
    assert.equal(instants.length, count, "systemd-analyze printed " + count + " instants for " + expression);
    return instants;
}

// The every-N-minutes and every-N-hours rows: [label, schedule, zone, after].
// Each crosses a daylight saving change where its zone has one: Berlin
// moves 02:00 CET to 03:00 CEST on 29 March and 03:00 CEST back to 02:00
// CET on 25 October 2026; Lord Howe moves 02:00 back to 01:30 on 5 April
// and 02:00 on to 02:30 on 4 October 2026.
const STEPPED_PREVIEW = [
    ["every 10 seconds", stepped("secondly", 10), "UTC", "2026-01-05T08:15:55Z"],
    ["every 15 seconds", stepped("secondly", 15), "UTC", "2026-01-05T08:15:55Z"],
    ["every 20 seconds", stepped("secondly", 20), "UTC", "2026-01-05T08:15:55Z"],
    ["every 30 seconds", EVERY_30_SECONDS, "UTC", "2026-01-05T08:15:20Z"],
    ["seconds across Berlin spring", EVERY_30_SECONDS, "Europe/Berlin", "2026-03-29T00:59:40Z"],
    ["UTC seconds across the Pacific clock change", stepped("secondly", 30, { zone: "utc" }), "America/Los_Angeles", "2026-11-01T08:59:40Z"],
    ["every minute", EVERY_MINUTE, "UTC", "2026-01-05T08:15:00Z"],
    ["every 10 minutes", EVERY_10_MINUTES, "UTC", "2026-01-05T08:15:00Z"],
    ["every 2 hours", EVERY_2_HOURS, "UTC", "2026-01-05T09:00:00Z"],
    ["every 10 minutes, Berlin spring", EVERY_10_MINUTES, "Europe/Berlin", "2026-03-29T00:15:00Z"],
    ["every 2 hours, Berlin spring", EVERY_2_HOURS, "Europe/Berlin", "2026-03-28T19:30:00Z"],
    ["every 10 minutes, Berlin autumn", EVERY_10_MINUTES, "Europe/Berlin", "2026-10-25T00:15:00Z"],
    ["every 2 hours, Berlin autumn", EVERY_2_HOURS, "Europe/Berlin", "2026-10-24T19:30:00Z"],
    ["every 10 minutes, Lord Howe autumn", EVERY_10_MINUTES, "Australia/Lord_Howe", "2026-04-04T14:15:00Z"],
    ["every 2 hours, Lord Howe autumn", EVERY_2_HOURS, "Australia/Lord_Howe", "2026-04-04T09:30:00Z"],
    ["every 10 minutes, Lord Howe spring", EVERY_10_MINUTES, "Australia/Lord_Howe", "2026-10-03T14:45:00Z"],
    ["every 2 hours, Lord Howe spring", EVERY_2_HOURS, "Australia/Lord_Howe", "2026-10-03T09:30:00Z"]
];

// The instants after `afterMs` whose local minute and hour match a cron
// line of "M H * * *", M and H each `*`, `*/N` or a number, read one real
// minute at a time under the current TZ, as cron wakes each minute.
// `repeat` marks a minute whose local wall-clock time a minute in the two
// hours before it already showed: cron's second pass of a repeated hour.
function cronInstants(fields, afterMs, count) {
    const parts = fields.split(" ");
    assert.deepEqual(parts.slice(2), ["*", "*", "*"], "cron fields with a day, month or weekday: " + fields);
    const matches = (field, value) => field === "*" || (field.startsWith("*/") ? value % Number(field.slice(2)) === 0 : value === Number(field));
    const wall = (ms) => { const d = new Date(ms); return [d.getFullYear(), d.getMonth(), d.getDate(), d.getHours(), d.getMinutes()].join("-"); };
    const MINUTE = 60 * 1000;
    const seen = new Map();
    const out = [];
    const first = Math.floor(afterMs / MINUTE) * MINUTE + MINUTE;
    for (let ms = first - 120 * MINUTE; out.length < count; ms += MINUTE) {
        const key = wall(ms);
        const repeat = seen.has(key) && ms - seen.get(key) <= 120 * MINUTE;
        if (!repeat) seen.set(key, ms);
        const d = new Date(ms);
        if (ms >= first && matches(parts[0], d.getMinutes()) && matches(parts[1], d.getHours())) out.push({ ms, repeat });
        assert.ok(ms - first < 400 * 24 * 60 * MINUTE, "cron fields " + fields + " matched " + out.length + " minutes");
    }
    return out;
}

function compareStepped(logic, analyze) {
    let repeats = 0;
    for (const [label, s, zone, after] of STEPPED_PREVIEW) {
        process.env.TZ = zone;
        const count = s.frequency === "secondly" ? 3 : 12;
        const mine = Array.from(logic.nextOccurrences(s, at(after), count), iso);
        const expressions = logic.calendarExpressions(s);
        const lines = logic.cronFields(s);
        assert.equal(expressions.length, 1, "one OnCalendar= expression: " + label);
        same(mine, systemdInstants(analyze, expressions[0], zone, at(after), count).map(iso), "preview equals systemd's next " + count + ": " + label);
        if (s.frequency === "secondly") {
            same(lines, [], "cron cannot express seconds: " + label);
            continue;
        }
        assert.equal(lines.length, 1, "one cron line: " + label);
        // A wildcard hour and a second pass: twelve first-pass minutes may
        // need up to an hour more of the walk.
        const cron = cronInstants(lines[0], at(after), 24);
        same(cron.filter(c => !c.repeat).slice(0, 12).map(c => iso(c.ms)), mine, "preview equals cron's next 12 first passes: " + label);
        const last = at(mine[mine.length - 1]);
        for (const c of cron) {
            if (!c.repeat || c.ms > last) continue;
            const handled = Math.max(...cron.filter(o => !o.repeat && o.ms < c.ms).map(o => o.ms));
            assert.equal(logic.guard(s, c.ms, handled, false, null).reason, "handled", "cron's second pass at " + iso(c.ms) + " runs nothing: " + label);
            repeats += 1;
        }
    }
    process.env.TZ = "UTC";
    assert.ok(repeats > 0, "an autumn row reaches cron's second pass");
    return STEPPED_PREVIEW.length;
}

function comparePreview(logic, analyze) {
    let compared = 0;
    for (const [label, s, zone, after, exact, dropped] of PREVIEW) {
        process.env.TZ = zone;
        const mine = logic.nextOccurrences(s, at(after), 10);
        const theirs = [...new Set([].concat(...logic.calendarExpressions(s).map(e => systemdInstants(analyze, e, zone, at(after), 40))))].sort((a, b) => a - b);
        if (exact) {
            same(mine.map(iso), theirs.slice(0, 10).map(iso), "preview equals systemd: " + label);
        } else {
            for (const instant of mine) assert.ok(theirs.indexOf(instant) !== -1 || instant > theirs[theirs.length - 1], "preview " + iso(instant) + " is a systemd elapse: " + label);
            assert.ok(theirs.indexOf(at(dropped)) !== -1 && mine.indexOf(at(dropped)) === -1, "the guard drops systemd's " + dropped + ": " + label);
        }
        compared += 1;
    }
    process.env.TZ = "UTC";
    return compared + compareStepped(logic, analyze);
}

function which(command) {
    for (const dir of String(process.env.PATH || "").split(path.delimiter)) {
        const candidate = path.join(dir, command);
        try {
            fs.accessSync(candidate, fs.constants.X_OK);
            return candidate;
        } catch (_e) {
            // Keep looking.
        }
    }
    return null;
}

verify(load(file, modules));
const analyze = which("systemd-analyze");
const compared = analyze === null ? 0 : comparePreview(load(file, modules), analyze);

// ---------------------------------------------------------------- controls

const CONTROLS = [
    ["a sync job's Remove names any id", "typeof doc.id === \"string\" && ids.indexOf(doc.id) !== -1", "typeof doc.id === \"string\""],
    ["a notification carries its plugin avatar", '"--hint=string:x-vgs-avatar:calendar-clock", ', ""],
    ["a UTC recurrence searches by its selected date", "if (schedule.zone !== \"utc\") return localDate(ms);", "return localDate(ms);"],
    ["the optional While logged out step reads info", 'case "no": linger = { tone: "info"', 'case "no": linger = { tone: "warning"'],
    ["timeout notices round duration to seconds", "Math.round(rec.durationMs / 1000)", "Math.floor(rec.durationMs / 1000)"],
    ["an unavailable scheduler is not an invalid schedule", 'scheduler=none|systemctl=|systemd-run=|crontab=', 'systemctl=|systemd-run=|crontab='],
    ["diagnostics stay out of display text", 'function failureText(reason) {', 'function failureText(reason) { return String(reason);'],
    ["weekdays compile to their names", "weekdays = orderedWeekdays(s.weekdays).map(function (w) { return SYSTEMD_WEEKDAYS[WEEKDAYS.indexOf(w)]; }).join(\",\") + \" \";", "weekdays = \"\";"],
    ["every time of day compiles", "return s.times.map(function (time) { return weekdays + date + \" \" + time + \":00\" + calendarZoneSuffix(s); });", "return [weekdays + date + \" \" + s.times[0] + \":00\" + calendarZoneSuffix(s)];"],
    ["a monthly date compiles to its day", "date = \"*-*-\" + pad2(s.monthly.day);", "date = \"*-*-*\";"],
    ["a week of the month compiles to its seven days", "\"*-*-\" + pad2((s.monthly.week - 1) * 7 + 1) + \"..\" + pad2(Math.min(31, s.monthly.week * 7));", "\"*-*-*\";"],
    ["the last week compiles to the month's end", "date = s.monthly.week === -1 ? \"*-*~07/1\"", "date = s.monthly.week === -1 ? \"*-*-*\""],
    ["yearly compiles to its day", "date = \"*-\" + pad2(s.yearly.month) + \"-\" + pad2(s.yearly.day);", "date = \"*-*-\" + pad2(s.yearly.day);"],
    ["cron numbers Sunday 0", "return String((WEEKDAYS.indexOf(w) + 1) % 7); }).join(\",\");", "return String(WEEKDAYS.indexOf(w)); }).join(\",\");"],
    ["cron states the month of a yearly rule", "tail = s.yearly.day + \" \" + s.yearly.month + \" *\";", "tail = s.yearly.day + \" * *\";"],
    ["cron restores the daemon timezone after UTC jobs", "return local.concat(utc.length === 0 ? [] : [\"CRON_TZ=UTC\"], utc, utc.length === 0 ? [] : [\"CRON_TZ=\"]);", "return local.concat(utc.length === 0 ? [] : [\"CRON_TZ=UTC\"], utc);"],
    ["an interval counts weeks from the start's Monday", "case \"weekly\": return ((mondayNumber(y, m, d) - mondayNumber(start.y, start.m, start.d)) / 7) % n === 0;", "case \"weekly\": return true;"],
    ["an interval counts days from the start", "case \"daily\": return (day - first) % n === 0;", "case \"daily\": return true;"],
    ["an interval counts months from the start", "case \"monthly\": return ((y * 12 + m) - (start.y * 12 + start.m)) % n === 0;", "case \"monthly\": return true;"],
    ["nothing before the start", "if (day < first) return false;", "if (false) return false;"],
    ["nothing after the end date", "if (day > dayNumber(end.y, end.m, end.d)) return false;", "if (false) return false;"],
    ["nothing after the Nth occurrence", "if (last !== null && instant > last) return out;", "if (false) return out;"],
    ["the latest skips instants after the Nth", "if (last !== null && instant > last) continue;", "if (false) continue;"],
    ["a skipped local time does not occur", "if (at.getFullYear() !== y || at.getMonth() !== m - 1 || at.getDate() !== d || at.getHours() !== time.h || at.getMinutes() !== time.mi) return null;", "if (false) return null;"],
    ["a day of the week of the month", "if (s.monthly.week === -1 ? d > dim - 7 : Math.ceil(d / 7) === s.monthly.week) out.push(d);", "out.push(d);"],
    ["day 31 skips a short month", "if (s.monthly.by === \"date\") return s.monthly.day <= dim ? [s.monthly.day] : [];", "if (s.monthly.by === \"date\") return [Math.min(s.monthly.day, dim)];"],
    ["the guard skips a handled occurrence", "if (handledThrough !== null && slot <= handledThrough) return { run: false, slot: slot, reason: \"handled\" };", "if (false) return null;"],
    ["the guard skips a slot inside the rest", "if (until !== null && slot < until) return { run: false, slot: slot, reason: \"rest\" };", ""],
    ["a rest of 0 keeps the guard as it was", "return restMs(s) > 0 && endedAt !== null ? endedAt + restMs(s) : null;", "return endedAt !== null ? endedAt + restMs(s) : null;"],
    ["a slot as the rest ends runs", "Math.max(after, until - 1)", "Math.max(after, until)"],
    ["each next run rests from the one before", "        until = restUntil(s, next[0]);\n", "        until = null;\n"],
    ["the next run reads the last run's end", "var next = nextRuns(a.schedule, nowMs, 1, hasOwn(endedById, a.id) ? endedById[a.id] : null, last);", "var next = nextRuns(a.schedule, nowMs, 1, null, last);"],
    ["the next run reads the run in progress", "var next = nextRuns(a.schedule, nowMs, 1, hasOwn(endedById, a.id) ? endedById[a.id] : null, last);", "var next = nextRuns(a.schedule, nowMs, 1, hasOwn(endedById, a.id) ? endedById[a.id] : null, null);"],
    ["a run in progress rests from now", "    return latest !== null && latest.outcome === \"running\" ? Math.max(latest.startedAt, nowMs) : endedAt;", "    return endedAt;"],
    ["a run in progress rests from its start when that is later", "Math.max(latest.startedAt, nowMs)", "nowMs"],
    ["every reader of upcoming runs names the newest run", "    if (latest === undefined) throw new Error(\"automations: nextRuns needs the newest run, null when none\");\n", ""],
    ["the guard skips a late one without catch-up", "if (catchUp !== true && nowMs - slot > LATE_GRACE_MS) return { run: false, slot: slot, reason: \"late\" };", "if (false) return null;"],
    ["a schedule needs an occurrence", "if (occurrencesFrom(s, null, 1).length === 0) return \"schedule: no occurrence\";", "if (false) return \"\";"],
    ["times ascend", "if (t > 0 && s.times[t] <= s.times[t - 1]) return", "if (false) return"],
    ["an end date follows the start", "if (end.date < start) return \"schedule.end.date: want>=start\";", "if (false) return \"\";"],
    ["29 February is the longest February", "var most = daysInMonth(2000, yr.month);", "var most = 31;"],
    ["the summary names every weekday", "else head = every(s.interval, \"Weekly\", \"weeks\") + \" on \" + listText(", "else head = every(s.interval, \"Weekly\", \"weeks\") + \" on \" + String("],
    ["once has a plain summary", "if (s.end.type === \"count\" && s.end.count === 1) {", "if (false) {"],
    ["the summary names the end", "var tail = s.end.type === \"date\" ? \", until \" + longDate(s.end.date)", "var tail = s.end.type === \"never\" ? \", until \" + longDate(s.end.date)"],
    ["a store automation needs every key", "if (!hasOwn(a, AUTOMATION_KEYS[k])) return where + \".\" + AUTOMATION_KEYS[k] + \": missing\";", "if (false) return \"\";"],
    ["a command refuses control characters", "if (!isCommandText(a.command, COMMAND_MAX))", "if (typeof a.command !== \"string\")"],
    ["ids are distinct", "if (hasOwn(seen, doc.automations[i].id)) return { ok: false, error: \"store.automations.\" + i + \".id: duplicate\" };", "if (false) return null;"],
    ["add fills the defaults", "else if (hasOwn(AUTOMATION_DEFAULTS, key)) made[key] = AUTOMATION_DEFAULTS[key];", "else if (false) made[key] = null;"],
    ["a new automation needs the network", "catchUp: false, requiresNetwork: true, workingDirectory: \"\"", "catchUp: false, requiresNetwork: false, workingDirectory: \"\""],
    ["a derived id steps past a taken one", "for (var n = 2; taken.indexOf(id) !== -1; n++) id = base + \"-\" + n;", "var n = 2;"],
    ["an edit keeps the id", "if (hasOwn(changes, \"id\") && changes.id !== id) return { ok: false, error: \"definition.id: fixed=\" + id };", "if (false) return null;"],
    ["a unit argument doubles %", ".replace(/%/g, \"%%\")", ""],
    ["an ExecStart= argument doubles $", ".replace(/\\$/g, \"$$$$\")", ""],
    ["an Environment= word keeps $ single", "directive === \"Environment\" ? quoted : ", ""],
    ["catch-up is Persistent=true", "lines.push(\"Persistent=\" + (automation.catchUp ? \"true\" : \"false\"));", "lines.push(\"Persistent=true\");"],
    ["a paused automation has no cron line", "if (!automations[i].enabled) continue;", "if (false) continue;"],
    ["catch-up runs at startup under cron", "if (automations[i].catchUp) out.push(\"@reboot \" + command);", ""],
    ["only catch-up runs at startup under cron", "if (automations[i].catchUp) out.push(", "if (true) out.push("],
    ["cron refuses a %", "if (/[\\u0000-\\u001f\\u007f%]/.test(s)) throw", "if (/[\\u0000-\\u001f\\u007f]/.test(s)) throw"],
    ["the user's crontab lines stay", "var kept = begin === -1 ? rows : rows.slice(0, begin).concat(rows.slice(end + 1));", "var kept = [];"],
    ["a malformed block is refused", "return { ok: false, error: \"crontab: block=malformed\" };", "return { ok: true, text: \"\" };"],
    ["the held lock keeps a run running", "rows[r].outcome = live ? \"running\" : \"vanished\";", "rows[r].outcome = \"running\";"],
    ["only the newest open run is live", "var live = liveIds.indexOf(rows[r].automation) !== -1 && newestOpen[rows[r].automation] === rows[r].run;", "var live = liveIds.indexOf(rows[r].automation) !== -1;"],
    ["a record under another name is refused", "if (error === \"\" && keys[i] !== rec.automation + \"@\" + rec.run) error = \"record.run: want=\" + keys[i];", ""],
    ["prune keeps the retention window", "if (rows[i].startedAt < cutoff || hasOwn(beyondCap, key)) out.push(key);", "if (hasOwn(beyondCap, key)) out.push(key);"],
    ["prune keeps a running run", "if (rows[i].outcome === \"running\") continue;", ""],
    ["prune keeps an automation's newest runs", "if (kept[id] > HISTORY_RUNS_MAX) beyondCap[id + \"@\" + newest[n].run] = true;", ""],
    ["the cap counts the newest first", "newest.sort(function (a, b) { return b.startedAt - a.startedAt", "newest.sort(function (a, b) { return a.startedAt - b.startedAt"],
    ["a running run takes no place under the cap", "var newest = rows.filter(function (r) { return r.outcome !== \"running\"; });", "var newest = rows.slice();"],
    ["a step divides the hour or the day", "if (INTERVAL_STEPS[s.frequency].indexOf(s.interval) === -1) return", "if (false) return"],
    ["seconds compile to systemd's seconds step", "return [\"*-*-* *:*:00/\" + s.interval + calendarZoneSuffix(s)];", "return [\"*-*-* *:*:05/\" + s.interval + calendarZoneSuffix(s)];"],
    ["an every-N-minutes or hours rule has no times", "if (!stepped) allowed.push(\"times\");", "allowed.push(\"times\");"],
    ["an every-N-minutes or hours rule takes no end after N runs", "stepped ? [\"never\", \"date\"] : END_TYPES", "END_TYPES"],
    ["minutes step from minute 0", "for (mi = 0; mi < 60; mi += s.interval)", "for (mi = 0; mi < 60; mi += 1)"],
    ["hours step from hour 0", "for (h = 0; h < 24; h += s.interval) out.push({ h: h, mi: 0 });", "for (h = 0; h < 24; h += 1) out.push({ h: h, mi: 0 });"],
    ["an every-N-hours rule runs every day", "case \"hourly\": return true;", "case \"hourly\":"],
    ["minutes compile to systemd's minute step", "return [\"*-*-* *:00/\" + s.interval + \":00\" + calendarZoneSuffix(s)];", "return [\"*-*-* *:05/\" + s.interval + \":00\" + calendarZoneSuffix(s)];"],
    ["hours compile to systemd's hour step", "return [\"*-*-* 00/\" + s.interval + \":00:00\" + calendarZoneSuffix(s)];", "return [\"*-*-* 01/\" + s.interval + \":00:00\" + calendarZoneSuffix(s)];"],
    ["minutes compile to cron's minute step", "return [\"*/\" + s.interval + \" * * * *\"];", "return [\"*/\" + s.interval + \" */2 * * *\"];"],
    ["hours compile to cron's hour step", "return [\"0 */\" + s.interval + \" * * *\"];", "return [\"*/\" + s.interval + \" * * * *\"];"],
    ["the summary names the step", "head = every(s.interval, \"Every minute\", \"minutes\");", "head = every(s.interval, \"Every minute\", \"hours\");"],
    ["retention is at most 30 days", "if (!isWhole(value) || value < 1 || value > HISTORY_DAYS_MAX) throw", "if (!isWhole(value)) throw"],
    ["a timeout outranks the exit", "if (ending.timedOut === true) return {", "if (false) return {"],
    ["success needs exit 0", "if (ending.exitCode === 0 && ending.signal === null) return {", "if (ending.signal === null) return {"],
    ["the snippet keeps the last lines", "for (var i = lines.length - 1; i >= 0 && kept.length < SNIPPET_LINES; i--) {", "for (var i = 0; i < lines.length && kept.length < SNIPPET_LINES; i++) {"],
    ["the snippet reads stdout without stderr", "var text = fromErr.length > 0 ? fromErr.join(\"\\n\") : lastLines(stdoutLines).join(\"\\n\");", "var text = fromErr.join(\"\\n\");"],
    ["a start notifies only when asked", "if (automation.notifyEveryRun !== true) return null;\n        return { summary: automation.name + \" started\"", "return { summary: automation.name + \" started\""],
    ["a success without a streak notifies only when asked", "if (streak === null && automation.notifyEveryRun !== true) return null;", ""],
    ["an error is red with circle-x", "icon: \"circle-x\", tone: \"danger\"", "icon: \"circle-check\", tone: \"success\""],
    ["the text follows --", "return args.concat([\"--\", n.summary, n.body", "return args.concat([n.summary, n.body"],
    ["the body reaches the server as plain text", "n.body.replace(/&/g, \"&amp;\").replace(/</g, \"&lt;\").replace(/>/g, \"&gt;\")", "n.body"],
    ["a failure says its own last output line", "var line = lastOutputLine(rec.snippet);", "var line = \"\";"],
    ["a stopped run keeps its sentence", "if (rec.signal !== null) return \"The automation was stopped.", "if (false) return \"The automation was stopped."],
    ["the fallback output line is the last one", "last = line;", "if (last === \"\") last = line;"],
    ["git's not-found error keeps the cause before its advice", "if (isError && !previousError) error = line;", "if (isError) error = line;"],
    ["a refusal outranks its mail follow-up", "var line = outcome || error || last;", "var line = error || last;"],
    ["blank output lines are skipped", "if (line === \"\") continue;", ""],
    ["a tab in the output line reads as a space", "var line = plainOutput(lines[i]).replace(/\\t/g, \" \")", "var line = plainOutput(lines[i])"],
    ["a record's output line reads as plain text", "var line = plainOutput(lines[i]).replace(/\\t/g, \" \").trim();", "var line = lines[i].replace(/\\t/g, \" \").trim();"],
    ["a snippet line reads as plain text", "var line = plainOutput(lines[i]).replace(/\\s+$/, \"\");", "var line = lines[i].replace(/\\s+$/, \"\");"],
    ["escape sequences leave whole", "return String(line).replace(TERMINAL_ESCAPE, \"\")", "return String(line)"],
    ["an OSC string runs to its end", "(?:\\u001b\\]|\\u009d)[^\\u0007\\u001b\\u009c]*(?:\\u0007|\\u001b\\\\|\\u009c|$)|", ""],
    ["a CSI sequence runs to its final byte", "|(?:\\u001b\\[|\\u009b)[0-?]*[ -\\/]*[@-~]|", "|"],
    ["the 8-bit CSI introducer counts", "(?:\\u001b\\[|\\u009b)", "(?:\\u001b\\[)"],
    ["other control characters leave, a tab stays", ".replace(/[\\u0000-\\u0008\\u000a-\\u001f\\u007f-\\u009f]/g, \"\");", ".replace(/[\\u0000-\\u001f\\u007f-\\u009f]/g, \"\");"],
    ["a long output line ends in an ellipsis", "if (line.length <= FAILURE_LINE_MAX) return line;", "return line;"],
    ["the ellipsis keeps a surrogate pair whole", "if (/[\\ud800-\\udbff]/.test(line.charAt(cut - 1))) cut--;", ""],
    ["the ellipsis follows the last word", "cut).replace(/\\s+$/, \"\") + ", "cut) + "],
    ["a repeated failure puts its own line first", 'if (streak !== null) body += " (" + (streak.failures + 1) + " failed runs since " + sinceText(streak.since, rec.startedAt) + ")";', 'if (streak !== null) body = "Failed " + (streak.failures + 1) + " times since " + sinceText(streak.since, rec.startedAt) + "\\n" + body;'],
    ["a silent recovery says it succeeded again", 'streak === null ? " finished" : " succeeded again"', 'streak === null || lastOutputLine(rec.snippet) === "" ? " finished" : " succeeded again"'],
    ["a recovery carries its last output line", "body: lastOutputLine(rec.snippet),", 'body: streak === null ? lastOutputLine(rec.snippet) : "",'],
    ["an opted-in success carries its last output line", "body: lastOutputLine(rec.snippet),", 'body: streak === null ? "" : lastOutputLine(rec.snippet),'],
    ["a streak keeps its first failure's time", "since: streak === null ? rec.startedAt : streak.since", "since: rec.startedAt"],
    ["a streak counts its failures", "failures: streak === null ? 1 : streak.failures + 1,", "failures: 1,"],
    ["a streak keeps its notice", "notice: isNotice(notice) ? notice : null,", "notice: null,"],
    ["a notice names its server", "&& isWhole(value.id) && value.id > 0 && typeof value.server === \"string\" && value.server !== \"\";", "&& isWhole(value.id) && value.id > 0;"],
    ["a notice is replaced on its own server alone", "return notice !== null && server !== null && notice.server === server ? notice.id : null;", "return notice !== null ? notice.id : null;"],
    ["the server is the bus and the owner", "return bus === null || owner === null ? null : bus + \" \" + owner;", "return owner === null ? null : owner;"],
    ["a success ends the streak", "if (rec.outcome === \"succeeded\") return null;", ""],
    ["a streak from the same day names its time", "return sameLocalDay(sinceMs, nowMs) ? pad2(since.getHours())", "return false ? pad2(since.getHours())"],
    ["a streak from another day names its day", "return sameLocalDay(sinceMs, nowMs) ? pad2(since.getHours())", "return true ? pad2(since.getHours())"],
    ["a failure alerts at most once a local day", "    if (!alertDue(rec, streak)) {", "    if (false) {"],
    ["an alert's day is the local day", "return a.y === b.y && a.m === b.m && a.d === b.d;", "return Math.floor(aMs / DAY_MS) === Math.floor(bMs / DAY_MS);"],
    ["a delivered alert records its time", "alertedAt: delivered === true && alertDue(rec, streak) ? rec.endedAt", "alertedAt: delivered === true ? rec.endedAt"],
    ["an undelivered alert stays due", "alertedAt: delivered === true && alertDue", "alertedAt: alertDue"],
    ["a streak keeps its last alert", ": streak === null ? null : streak.alertedAt", ": null"],
    ["an every-run failure that is not due is no alert", "        urgency = \"normal\";", ""],
    ["a streak's alert time is ms", "if (hasOwn(doc, \"alertedAt\") && (!isWhole(doc.alertedAt) || doc.alertedAt < 0)) return", "if (false) return"],
    ["a streak names its alert time only when shown", "    if (streak.alertedAt !== null) doc.alertedAt = streak.alertedAt;", "    doc.alertedAt = streak.alertedAt;"],
    ["a streak needs its failure count", "if (!isWhole(doc.failures) || doc.failures < 1) return", "if (false) return"],
    ["a finish replaces the start","if (isWhole(replaceId) && replaceId > 0) args.push(\"--replace-id=\" + replaceId);", ""],
    ["a paused automation has no next run", "nextRun: a.enabled && next.length > 0 ? next[0] : null,", "nextRun: next.length > 0 ? next[0] : null,"],
    ["a success clears its own operation's failure alone", "if (failure === \"\") delete next[operation];", "if (failure === \"\") next = {};"],
    ["a failure is kept until its operation succeeds", "else next[operation] = String(failure).slice(0, 200);", "else next = { list: String(failure) };"],
    ["the Engine status names a failure", "if (hasOwn(failures, ENGINE_OPERATIONS[i])) return { tone: \"danger\", text: failureText(failures[ENGINE_OPERATIONS[i]]) };", "if (false) return null;"],
    ["v1 migration adds the network requirement", "converted.push(withKeys(old, { requiresNetwork: true }));", "converted.push(withKeys(old, { requiresNetwork: false }));"],
    ["waiting rows retain their due time", "pending: pending,", "pending: null,"],
    ["a failing last run is reported", "if (rows[i].lastRun !== null && OUTCOMES[rows[i].lastRun.outcome].error) failing.push(rows[i].name);", ""],
    ["a DNS skip needs the network requirement", "context.requiresNetwork === true && ", ""],
    ["a DNS skip needs a scheduled trigger", "context.trigger === \"scheduled\"", "true"],
    ["a DNS skip needs the command's own exit", "ending.signal === null && ending.exitCode !== null", "true"],
    ["a DNS skip ends within its window", "context.durationMs <= NETWORK_DNS_WINDOW_MS", "true"],
    ["a DNS skip names a resolver failure", "return NETWORK_DNS_PHRASES.some(", "return true || NETWORK_DNS_PHRASES.some("],
    ["a resume skip needs a resolver failure", "    if (!resolver) return failed;\n", "    if (context.previous !== null && context.previous.outcome === \"succeeded\") return { outcome: \"skipped\", reason: \"network-dns\" };\n    if (!resolver) return failed;\n"],
    ["a resume skip follows a success alone", "previous.outcome === \"succeeded\") return", "previous.outcome !== \"failed\") return"],
    ["a skip after a non-success reads connectivity", "return context.connectivity() === \"failed\" ?", "return null === \"failed\" ?"],
    ["a skip after a non-success needs no internet", "context.connectivity() === \"failed\" ?", "context.connectivity() !== null ?"],
    ["a skipped command ends its start notice", "if (event !== \"end\" || automation.notifyEveryRun !== true) return null;", "return null;"],
    ["a skip names its reason", "return hasOwn(SKIP_TEXT, reason) ? SKIP_TEXT[reason] : \"\";", "return \"\";"],
    ["a list row's last run keeps its reason", "reason: last.reason, ", ""]
];

const source = fs.readFileSync(file, "utf8");
const temp = path.join(os.tmpdir(), "automations-logic-control-" + process.pid);
fs.rmSync(temp, { recursive: true, force: true });
fs.mkdirSync(temp, { recursive: true });
try {
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        const mutant = path.join(temp, "AutomationsLogic.js");
        fs.writeFileSync(mutant, source.split(needle).join(replacement));
        let failed = false;
        try {
            const copy = load(mutant, modules);
            verify(copy);
            if (analyze !== null) comparePreview(copy, analyze);
        } catch (e) {
            failed = true;
        }
        assert.ok(failed, `control "${label}": the suite passed on a judge without that rule`);
    }
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
    process.env.TZ = "UTC";
}
if (analyze === null) {
    console.log(`test-automations-logic: status=not-measured missing=systemd-analyze rows=${COMPILED.length + NEXT.length + GUARD.length + REST.length + NEXT_RUNS.length + REFUSED.length} controls=${CONTROLS.length}`);
    process.exit(77);
}
console.log(`test-automations-logic: ok compiled=${COMPILED.length} next=${NEXT.length} guard=${GUARD.length} rest=${REST.length} runs=${NEXT_RUNS.length} refused=${REFUSED.length} stores=${STORE_REFUSED.length} preview=${compared} controls=${CONTROLS.length}`);
