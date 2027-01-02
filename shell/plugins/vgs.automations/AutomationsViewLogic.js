.pragma library
.import qs.Commons 1.0 as Commons

// UI-only decisions for the Automations window: draft fields, preset labels,
// friendly validation, templates, date and duration formatting, grouping
// history rows and building the engine definitions. AutomationsLogic.js is
// passed in as `logic` for date, time, weekday, ordinal and preset rules.

var OUTCOME_LABELS = {
    succeeded: "Done",
    skipped: "Skipped",
    failed: "Failed",
    "failed-start": "Could not start",
    timeout: "Time limit reached",
    running: "Running",
    vanished: "Stopped before the result was saved"
};

function outcomeLabel(outcome) {
    return OUTCOME_LABELS[outcome] || "Result unavailable";
}

var PRESETS = ["once", "daily", "weekdays", "weekly", "biweekly", "monthly-date", "monthly-weekday", "yearly", "custom"];
// The unit the Custom rule's Repeat every list names for each of the
// judge's FREQUENCIES.
var FREQUENCY_UNITS = { secondly: "seconds", minutely: "minutes", hourly: "hours", daily: "days", weekly: "weeks", monthly: "months", yearly: "years" };
var TEMPLATES = [
    {
        key: "heartbeat-weekly",
        label: "Weekly test",
        name: "Weekly test",
        command: "printf 'VGS automation heartbeat\\n'",
        preset: "weekly",
        time: "09:00",
        timeoutSeconds: 300,
        notifyEveryRun: true
    },
    {
        key: "downloads-review",
        label: "Review old downloads monthly",
        name: "Review old downloads",
        command: "find \"$HOME/Downloads\" -maxdepth 1 -type f -mtime +30 -print",
        preset: "monthly-date",
        time: "10:00",
        timeoutSeconds: 1800,
        notifyEveryRun: false
    }
];

function todayText(nowMs, logic) {
    var now = new Date(nowMs === undefined ? Date.now() : nowMs);
    return now.getFullYear() + "-" + logic.pad2(now.getMonth() + 1) + "-" + logic.pad2(now.getDate());
}

// A new draft's time: the next whole hour, so a Once left at its defaults
// still lies ahead when it is saved.
function nextHourText(nowMs, logic) {
    var now = new Date(nowMs === undefined ? Date.now() : nowMs);
    return logic.pad2((now.getHours() + 1) % 24) + ":00";
}

function nthWeekday(dateText, logic) {
    var d = logic.parseDate(dateText);
    if (d === null) return 1;
    var week = Math.ceil(d.d / 7);
    return week <= 4 ? week : -1;
}

function weekdayKey(dateText, logic) {
    var d = logic.parseDate(dateText);
    if (d === null) return logic.WEEKDAYS[0];
    return logic.WEEKDAYS[logic.weekdayOf(d.y, d.m, d.d)];
}

function blankDraft(nowMs, logic) {
    var today = todayText(nowMs, logic);
    var d = logic.parseDate(today);
    return {
        id: "",
        saved: false,
        name: "New automation",
        command: "",
        preset: "weekdays",
        frequency: "weekly",
        interval: 1,
        weekdays: logic.WEEKDAYS.slice(0, 5),
        monthlyMode: "date",
        monthlyDay: d.d,
        monthlyWeek: nthWeekday(today, logic),
        monthlyWeekday: weekdayKey(today, logic),
        yearlyMonth: d.m,
        yearlyDay: d.d,
        yearlyEdited: false,
        times: [nextHourText(nowMs, logic)],
        zone: "local",
        rest: 0,
        start: today,
        endType: "never",
        endDate: today,
        endCount: 10,
        enabled: true,
        timeoutSeconds: logic.TIMEOUT_DEFAULT,
        catchUp: false,
        requiresNetwork: true,
        workingDirectory: "",
        notifyEveryRun: false
    };
}

function clone(value) { return JSON.parse(JSON.stringify(value)); }

// A new sync job's draft, the editor's sync form: a draft whose `sync`
// holds the engine, the From and To folders and AVAILABLE, the engines
// this computer has, and whose command the form writes (syncCommand). A
// sync job copies local folders, so it needs no internet.
function syncDraft(available, nowMs, logic) {
    var draft = blankDraft(nowMs, logic);
    draft.name = "Copy a folder";
    draft.requiresNetwork = false;
    var engines = logic.SYNC_JOB_ENGINES.filter(function (engine) { return (available || []).indexOf(engine) !== -1; });
    draft.sync = { engine: engines.length > 0 ? engines[0] : logic.SYNC_JOB_ENGINES[0], from: "", to: "", available: engines };
    draft.command = "";
    return draft;
}

// TEXT as one word of a POSIX shell command: single-quoted, each quote in
// it closed, escaped and reopened, so no character of a path runs.
function shellWord(text) {
    return "'" + String(text).replace(/'/g, "'\\''") + "'";
}

// The command a sync draft's SYNC runs, "" until both folders are set.
// rsync copies the contents of From into To, so From ends in a slash
// (rsync(1), USAGE: "a trailing slash on the source"); it deletes nothing
// in To. unison syncs its two roots with no question (`-batch`, unison
// manual, Preferences).
function syncCommand(sync) {
    if (String(sync.from || "") === "" || String(sync.to || "") === "") return "";
    if (sync.engine === "unison") return "unison -batch " + shellWord(sync.from) + " " + shellWord(sync.to);
    return "rsync -a -- " + shellWord(String(sync.from).replace(/\/*$/, "/")) + " " + shellWord(sync.to);
}

function ordinal(n, logic) {
    return logic && logic.ORDINALS ? logic.ORDINALS[String(n)] : n === -1 ? "last" : n === 1 ? "first" : n === 2 ? "second" : n === 3 ? "third" : n === 4 ? "fourth" : "fifth";
}

function presetLabel(preset, start, logic) {
    var d = logic.parseDate(start) || logic.parseDate(todayText(Date.now(), logic));
    var weekday = logic.WEEKDAY_NAMES[logic.weekdayOf(d.y, d.m, d.d)];
    if (preset !== "once" && preset !== "custom") {
        var schedule = logic.presetSchedule(preset, start, "09:00");
        var summary = logic.summaryText(schedule);
        return summary.slice(0, summary.indexOf(" at "));
    }
    switch (preset) {
    case "once": return "Once";
    case "custom": return "Custom…";
    default: return weekday;
    }
}

function presetOptions(start, logic) {
    return PRESETS.map(function (preset) { return { key: preset, label: presetLabel(preset, start, logic) }; });
}

// The Repeat every list, one entry per frequency the judge accepts, in its
// order.
function frequencyChoices(logic) {
    return logic.FREQUENCIES.map(function (frequency) {
        if (FREQUENCY_UNITS[frequency] === undefined) throw new Error("automations: frequency " + JSON.stringify(frequency) + " has no unit");
        return { label: FREQUENCY_UNITS[frequency], value: frequency };
    });
}

// Whether the draft is a Custom every-N-seconds, minutes or hours rule,
// which has no times and no end after N runs.
function isStepDraft(draft, logic) {
    return draft.preset === "custom" && logic.isStepFrequency(draft.frequency);
}

// The draft changes a choice of frequency makes, as [key, value] pairs: the
// frequency, a step the rule takes when its interval is not one, and an end
// it takes when it ended after N runs.
function frequencyChanges(draft, frequency, logic) {
    var out = [["frequency", frequency]];
    if (!logic.isStepFrequency(frequency)) return out;
    var steps = logic.INTERVAL_STEPS[frequency];
    if (steps.indexOf(Number(draft.interval)) === -1) out.push(["interval", steps[0]]);
    if (draft.endType === "count") out.push(["endType", "never"]);
    return out;
}

function draftFromAutomation(row, logic) {
    var schedule = row.schedule;
    var draft = blankDraft(Date.now(), logic);
    draft.id = row.id;
    draft.saved = true;
    draft.name = row.name;
    draft.command = row.command;
    draft.enabled = row.enabled;
    draft.timeoutSeconds = row.timeoutSeconds;
    draft.catchUp = row.catchUp;
    draft.requiresNetwork = row.requiresNetwork;
    draft.workingDirectory = row.workingDirectory;
    draft.notifyEveryRun = row.notifyEveryRun;
    draft.frequency = schedule.frequency;
    draft.interval = schedule.interval;
    draft.zone = schedule.zone === undefined ? "local" : schedule.zone;
    draft.rest = schedule.rest === undefined ? 0 : schedule.rest;
    draft.weekdays = schedule.weekdays ? schedule.weekdays.slice() : draft.weekdays;
    if (schedule.times !== undefined) draft.times = schedule.times.slice();
    draft.start = schedule.start;
    draft.endType = schedule.end.type;
    draft.endDate = schedule.end.date || draft.start;
    draft.endCount = schedule.end.count || 10;
    if (schedule.monthly) {
        draft.monthlyMode = schedule.monthly.by;
        draft.monthlyDay = schedule.monthly.day || draft.monthlyDay;
        draft.monthlyWeek = schedule.monthly.week || draft.monthlyWeek;
        draft.monthlyWeekday = schedule.monthly.weekday || draft.monthlyWeekday;
    }
    if (schedule.yearly) {
        draft.yearlyMonth = schedule.yearly.month;
        draft.yearlyDay = schedule.yearly.day;
        var started = logic.parseDate(schedule.start);
        draft.yearlyEdited = started === null || started.m !== schedule.yearly.month || started.d !== schedule.yearly.day;
    }
    draft.preset = presetFromSchedule(schedule, logic);
    return draft;
}

function canonical(value) {
    if (Array.isArray(value)) return value.map(canonical);
    if (value !== null && typeof value === "object") {
        var out = {};
        var keys = Object.keys(value).sort();
        for (var i = 0; i < keys.length; i++) out[keys[i]] = canonical(value[keys[i]]);
        return out;
    }
    return value;
}

function sameSchedule(a, b) { return JSON.stringify(canonical(a)) === JSON.stringify(canonical(b)); }

function scheduleWithTimes(schedule, times) {
    var out = clone(schedule);
    out.times = times.slice();
    return out;
}

function isOnceSchedule(schedule, logic) {
    return schedule.frequency === "daily" && schedule.interval === 1
        && schedule.end && schedule.end.type === "count" && schedule.end.count === 1
        && logic.nextOccurrences(schedule, null, 1).length === 1;
}

function presetFromSchedule(schedule, logic) {
    if (logic.isStepFrequency(schedule.frequency)) return "custom";
    if (isOnceSchedule(schedule, logic)) return "once";
    var time = schedule.times && schedule.times.length > 0 ? schedule.times[0] : "09:00";
    for (var i = 0; i < logic.PRESETS.length; i++) {
        var preset = logic.PRESETS[i];
        var expected = scheduleWithTimes(logic.presetSchedule(preset, schedule.start, time), schedule.times || []);
        if (sameSchedule(schedule, expected)) return preset;
    }
    return "custom";
}

function endOf(draft) {
    if (draft.preset === "once") return { type: "count", count: 1 };
    if (draft.endType === "date") return { type: "date", date: draft.endDate };
    if (draft.endType === "count") return { type: "count", count: Number(draft.endCount) };
    return { type: "never" };
}

function scheduleWithZone(schedule, draft) {
    if (draft.zone !== undefined && draft.zone !== "local") schedule.zone = draft.zone;
    return schedule;
}

// A rest of 0 is the absent default, so a stepped rule saved without one
// keeps the schedule it was stored with.
function scheduleWithRest(schedule, draft) {
    if (Number(draft.rest) > 0) schedule.rest = Number(draft.rest);
    return schedule;
}

function scheduleFromDraft(draft, logic) {
    var time = draft.times.length > 0 ? draft.times[0] : "09:00";
    var schedule;
    if (draft.preset !== "custom" && draft.preset !== "once") {
        schedule = logic.presetSchedule(draft.preset, draft.start, time);
    } else if (draft.preset === "once") {
        schedule = { frequency: "daily", interval: 1, times: [time], start: draft.start, end: { type: "count", count: 1 } };
    } else if (logic.isStepFrequency(draft.frequency)) {
        return scheduleWithRest(scheduleWithZone({ frequency: draft.frequency, interval: Number(draft.interval), start: draft.start, end: endOf(draft) }, draft), draft);
    } else {
        schedule = { frequency: draft.frequency, interval: Number(draft.interval), times: [], start: draft.start, end: { type: "never" } };
        if (draft.frequency === "weekly") schedule.weekdays = draft.weekdays.slice();
        if (draft.frequency === "monthly") {
            schedule.monthly = draft.monthlyMode === "weekday"
                ? { by: "weekday", week: Number(draft.monthlyWeek), weekday: draft.monthlyWeekday }
                : { by: "date", day: Number(draft.monthlyDay) };
        }
        if (draft.frequency === "yearly") schedule.yearly = { month: Number(draft.yearlyMonth), day: Number(draft.yearlyDay) };
    }
    schedule.times = draft.times.slice();
    schedule.end = endOf(draft);
    return scheduleWithZone(schedule, draft);
}

function definitionFromDraft(draft, logic) {
    return {
        name: draft.name,
        command: draft.command,
        enabled: draft.enabled,
        schedule: scheduleFromDraft(draft, logic),
        timeoutSeconds: Number(draft.timeoutSeconds),
        catchUp: draft.catchUp,
        requiresNetwork: draft.requiresNetwork,
        workingDirectory: draft.workingDirectory,
        notifyEveryRun: draft.notifyEveryRun
    };
}

function validation(draft, logic, nowMs) {
    var errors = {};
    if (String(draft.name || "").trim() === "") errors.name = "Enter a name.";
    if (draft.sync !== undefined) {
        if (String(draft.sync.from || "").charAt(0) !== "/") errors.from = "Use the full path of the folder to copy from.";
        if (String(draft.sync.to || "").charAt(0) !== "/") errors.to = "Use the full path of the folder to copy to.";
        if ((draft.sync.available || []).indexOf(draft.sync.engine) === -1) errors.engine = "Install " + logic.syncEngineLabel(draft.sync.engine) + " to use this job.";
    } else if (String(draft.command || "").trim() === "") errors.command = "Enter a command.";
    if (logic.parseDate(draft.start) === null) errors.start = "Enter a start date that exists.";
    if (!isStepDraft(draft, logic) && (!Array.isArray(draft.times) || draft.times.length === 0)) errors.times = "Add at least one time.";
    if (draft.endType === "date") {
        if (logic.parseDate(draft.endDate) === null) errors.end = "Enter an end date that exists.";
        else if (draft.endDate < todayText(nowMs, logic)) errors.end = "Choose today or a later date.";
    }
    if (draft.frequency === "weekly" && draft.preset === "custom" && draft.weekdays.length === 0) errors.weekdays = "Choose at least one weekday.";
    if (String(draft.workingDirectory || "") !== "" && String(draft.workingDirectory).charAt(0) !== "/") errors.workingDirectory = "Enter the full path of the folder, starting with /.";
    if (draft.workingDirectoryMissing === true) errors.workingDirectory = "This folder does not exist.";
    if (Number(draft.timeoutSeconds) < logic.TIMEOUT_MIN || Number(draft.timeoutSeconds) > logic.TIMEOUT_MAX) errors.timeout = "Enter a time from 1 second to 24 hours.";
    // The Rest field takes five digits, more than the judge's limit.
    if (isStepDraft(draft, logic) && Number(draft.rest) > logic.REST_MAX) errors.rest = "Enter a pause from 0 to " + logic.REST_MAX + " seconds (" + logic.secondsText(logic.REST_MAX) + ").";
    var schedule = null;
    try {
        schedule = scheduleFromDraft(draft, logic);
        var defect = logic.scheduleError(schedule);
        if (defect !== "" && errors.times === undefined && errors.end === undefined && errors.rest === undefined) errors.schedule = friendlyScheduleError(defect);
        // A rule with no run ahead saves an automation that never runs,
        // since adding it marks every earlier occurrence handled.
        else if (defect === "" && logic.nextOccurrences(schedule, nowMs === undefined ? Date.now() : nowMs, 1).length === 0)
            errors.schedule = draft.preset === "once" ? "Choose a date and time that are still to come." : "With these settings it never runs again.";
    } catch (e) {
        console.warn("automations: schedule " + e.message);
        errors.schedule = friendlyScheduleError(e.message);
    }
    return { ok: Object.keys(errors).length === 0, errors: errors, schedule: schedule };
}

function friendlyScheduleError(defect) {
    if (defect.indexOf("times") !== -1) return "Check the times.";
    if (defect.indexOf("end") !== -1) return "Check when it ends.";
    if (defect.indexOf("weekday") !== -1) return "Check the weekdays.";
    return "Check the schedule.";
}

function summary(draft, logic) {
    var checked = validation(draft, logic, Date.now());
    if (checked.schedule === null || logic.scheduleError(checked.schedule) !== "") return "Complete the schedule first.";
    return logic.summaryText(checked.schedule);
}

function duplicateDraft(row, takenNames, logic) {
    var draft = draftFromAutomation(row, logic);
    var base = row.name + " copy";
    var name = base;
    for (var n = 2; takenNames.indexOf(name) !== -1; n++) name = base + " " + n;
    draft.id = "";
    draft.saved = false;
    draft.name = name;
    draft.enabled = false;
    return draft;
}

function templateDraft(template, nowMs, logic) {
    var draft = blankDraft(nowMs, logic);
    draft.name = template.name;
    draft.command = template.command;
    draft.preset = template.preset;
    draft.times = [template.time];
    draft.timeoutSeconds = template.timeoutSeconds;
    draft.notifyEveryRun = template.notifyEveryRun;
    var schedule = scheduleFromDraft(draft, logic);
    draft.frequency = schedule.frequency;
    draft.weekdays = schedule.weekdays || draft.weekdays;
    if (schedule.monthly) {
        draft.monthlyMode = schedule.monthly.by;
        draft.monthlyDay = schedule.monthly.day || draft.monthlyDay;
        draft.monthlyWeek = schedule.monthly.week || draft.monthlyWeek;
        draft.monthlyWeekday = schedule.monthly.weekday || draft.monthlyWeekday;
    }
    return draft;
}

function formatWhen(ms, showSeconds) {
    if (ms === null || ms === undefined) return "None";
    var at = new Date(ms);
    var weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
    var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    var hh = (at.getHours() < 10 ? "0" : "") + at.getHours();
    var mm = (at.getMinutes() < 10 ? "0" : "") + at.getMinutes();
    var ss = (at.getSeconds() < 10 ? "0" : "") + at.getSeconds();
    return weekdays[(at.getDay() + 6) % 7] + " " + at.getDate() + " " + months[at.getMonth()] + " " + hh + ":" + mm + (showSeconds ? ":" + ss : "");
}

// Why a waiting run cannot tell whether the internet is reachable, or "".
function networkExplanation(pending) {
    return pending !== null && pending.diagnostic === "unavailable"
        ? "VGS could not check internet access. Check your connection or cancel the waiting run"
        : "";
}

// Why a skipped run was skipped, " · " first, or "".
function skipSuffix(run, logic) {
    var text = run.outcome === "skipped" ? logic.skipText(run.reason) : "";
    return text === "" ? "" : " · " + text;
}

function historySecondary(row, logic) {
    if (row.outcome === "vanished") return formatWhen(row.startedAt) + " · Check the output before running it again";
    return formatWhen(row.startedAt) + " · " + (row.durationMs === null || row.durationMs === undefined
        ? "Running" : Commons.Duration.format(Math.round(row.durationMs / 1000))) + skipSuffix(row, logic);
}

function transcriptProblem(reply) {
    if (reply === "refused: transcript=missing") return "There is no output for this run. Choose another run in History.";
    if (reply === "refused: tui=transcript reason=busy") return "An output window is open or starting. Close it before opening another run’s output.";
    return "VGS could not open the output. Check your terminal and try again from History.";
}

// An automation's last run in its list row: the outcome, its time and,
// for a skip, why.
function lastRunText(lastRun, logic) {
    if (lastRun === null) return "No runs";
    return outcomeLabel(lastRun.outcome) + " " + formatWhen(lastRun.startedAt).split(" ").slice(-1)[0] + skipSuffix(lastRun, logic);
}

// A history row's identity across reads: the engine's own record key.
function historyKey(row) {
    return row.automation + "@" + row.run;
}

// The rows from `sinceMs` on, by day: each day's `start` is its first
// row's place among every day's rows, and `at` maps a row's historyKey to
// its place in the day.
function historyGroups(rows, sinceMs) {
    var out = [];
    var byKey = {};
    var count = 0;
    for (var i = 0; i < rows.length; i++) {
        if (rows[i].startedAt < sinceMs) continue;
        var at = new Date(rows[i].startedAt);
        var key = at.getFullYear() + "-" + (at.getMonth() + 1 < 10 ? "0" : "") + (at.getMonth() + 1) + "-" + (at.getDate() < 10 ? "0" : "") + at.getDate();
        if (byKey[key] === undefined) {
            byKey[key] = { key: key, label: longDate(key), start: count, rows: [], at: {} };
            out.push(byKey[key]);
        }
        byKey[key].at[historyKey(rows[i])] = byKey[key].rows.length;
        byKey[key].rows.push(rows[i]);
        count += 1;
    }
    return out;
}

function longDate(text) {
    var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text);
    if (match === null) return text;
    var months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
    return months[Number(match[2]) - 1] + " " + Number(match[3]) + ", " + match[1];
}

function firstOccurrence(previewJson) {
    try {
        var doc = JSON.parse(previewJson);
        return doc.occurrences && doc.occurrences.length > 0 ? doc.occurrences[0] : null;
    } catch (e) {
        return null;
    }
}

// The draft a save's reply lands on: the one the editor still holds when
// its key, which moves only when another draft loads, is the key the save
// was sent under, with the id the engine gave it; edits made while the save
// was in flight stay in the draft for the next save. Null when another
// draft has loaded since.
function saveCompletionDraft(currentDraft, requestDraft, requestKey, currentKey, stdoutText) {
    if (requestKey !== currentKey) return null;
    var line = String(stdoutText || "").trim().split("\n").pop();
    var id = requestDraft.saved ? requestDraft.id : line.slice(line.indexOf("=") + 1);
    var next = clone(currentDraft);
    next.id = id;
    next.saved = true;
    return next;
}

// Whether DRAFT holds a change the store does not: a new draft always does,
// and a saved one does while its definition differs from ROW's, the stored
// automation it edits, read back through the same draft. The editor's
// shared save bar shows while this holds. A draft whose schedule cannot be
// built is a change, since the stored one always can.
function draftChanged(draft, row, logic) {
    if (!draft.saved || row === undefined || row === null) return true;
    try {
        return JSON.stringify(canonical(definitionFromDraft(draft, logic))) !== JSON.stringify(canonical(definitionFromDraft(draftFromAutomation(row, logic), logic)));
    } catch (e) {
        return true;
    }
}

function startDateParts(date, logic) {
    var d = logic.parseDate(date);
    return d === null ? null : { month: d.m, day: d.d };
}

function timeoutAmount(seconds) {
    var value = Number(seconds);
    if (value >= 3600 && value % 3600 === 0) return { amount: value / 3600, unit: "hours" };
    return { amount: Math.max(1, Math.round(value / 60)), unit: "minutes" };
}

function timeoutSeconds(amount, unit) {
    var n = Number(amount);
    if (!isFinite(n) || n < 1) n = 1;
    return unit === "hours" ? Math.round(n) * 3600 : Math.round(n) * 60;
}
