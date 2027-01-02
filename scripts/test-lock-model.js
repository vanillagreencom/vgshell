#!/usr/bin/env node
// Table-driven checks for vgs.lock's pure decisions, LockModel.js: the
// pam_faillock pause
// read from the shipped stack, the line under the password field, the sleep
// hook's protocol lines, the sleep, lastSleep and lock statuses.
// Expected values are written by hand. Controls edit a copy of the module,
// one rule each, and require this suite to fail.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.lock", "LockModel.js");
const stack = fs.readFileSync(path.join(__dirname, "..", "shell", "plugins", "vgs.lock", "pam", "vgs-lock"), "utf8");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), JSON.parse(JSON.stringify(want)), message || "");

function verify(model) {
    // The shipped stack: ten failures, then two minutes.
    same(model.faillockPolicy(stack), { deny: 10, unlockSeconds: 120 }, "the shipped stack's pause");
    const stackWith = (pre, fail, success) => [pre, fail, success].map((args, i) =>
        "auth required pam_faillock.so " + ["preauth", "authfail", "authsucc"][i] + " " + args).join("\n");
    const terms = "deny=5 unlock_time=90";
    const POLICIES = [
        ["all three phases agree", stackWith(terms, terms, terms), { deny: 5, unlockSeconds: 90 }],
        ["all three phases must agree", stackWith(terms, terms, "deny=3 unlock_time=90"), null],
        ["the former shipped stack lacks an authsucc policy", stackWith(terms, terms, ""), null],
        ["an absent authsucc line has no policy", stackWith(terms, terms, terms).split("\n").slice(0, 2).join("\n"), null],
        ["a commented line is none", stackWith(terms, terms, terms).replace("\nauth required pam_faillock.so authsucc", "\n# auth required pam_faillock.so authsucc"), null],
        ["a line without unlock_time is none", "auth [default=die] pam_faillock.so authfail deny=5", null],
        ["deny=0 is no pause", stackWith(...Array(3).fill("deny=0 unlock_time=90")), null],
        ["no faillock is none", "auth required pam_unix.so", null]
    ];
    for (const [label, text, want] of POLICIES) same(model.faillockPolicy(text), want, label);

    const policy = model.faillockPolicy(stack);
    const FAILURES = [
        ["raw PAM diagnostic", 2, "pam: result=failed", policy, "Could not unlock the screen. Check your password and try again."],
        ["the first failure", 1, "", null, "Wrong password"],
        ["later failures count", 3, "", policy, "Wrong password (3)"],
        ["PAM's message wins before the pause", 2, "Authentication token is no longer valid.", policy, "Your password has expired. Ask the person who manages this computer."],
        ["a blank message is none", 1, "  ", policy, "Wrong password"],
        ["the deny-th failure tells the pause", 10, "", policy, "Too many wrong passwords. Wait 2 minutes before you try again."],
        ["the pause wins over PAM's message", 11, "Authentication failure", policy, "Too many wrong passwords. Wait 2 minutes before you try again."],
        ["one failure short is the count", 9, "", policy, "Wrong password (9)"],
        ["a one-minute pause", 3, "", { deny: 3, unlockSeconds: 60 }, "Too many wrong passwords. Wait a minute before you try again."],
        ["a pause in seconds", 3, "", { deny: 3, unlockSeconds: 90 }, "Too many wrong passwords. Wait 90 seconds before you try again."],
        ["no policy is no pause", 20, "", null, "Wrong password (20)"]
    ];
    for (const [label, failures, message, pol, want] of FAILURES)
        assert.equal(model.completionDecision("failed", true, failures - 1, pol, message).text, want, label);

    // Authentication always fails and has no tally of its own.
    let starts = 0, failures = 0, pauseMs = 0;
    function submit(elapsed, answer = () => "failed") {
        const attempt = model.submitDecision({ locked: true, checking: false, hasPassword: true, failures, pauseMs, elapsed }, policy);
        if (attempt.kind !== "start") return attempt.kind;
        failures = attempt.failures;
        starts += 1;
        const result = model.completionDecision(answer(), true, failures, policy, "");
        failures = result.failures;
        pauseMs = result.pauseMs;
        return result.kind;
    }
    for (let i = 0; i < policy.deny; i++) assert.equal(submit(0), "failed");
    assert.equal(pauseMs, 121000, "the monotonic pause includes PAM's final second");
    assert.equal(submit(0), "paused");
    assert.equal(submit(120999, () => assert.fail("a correct answer was checked during the pause")), "paused");
    assert.equal(starts, policy.deny, "no authentication started during the pause");
    assert.equal(submit(121000), "failed");
    assert.equal(failures, 1, "the first failure after the pause starts a fresh count");
    assert.equal(submit(0, () => "fault"), "fault");
    assert.equal(failures, 1, "a fault keeps the count unchanged");
    assert.equal(pauseMs, 0, "a fault never starts the pause");
    assert.equal(model.completionDecision("failed", false, failures, policy, ""), null, "an already settled check is ignored");
    assert.equal(submit(0, () => "success"), "success");
    assert.equal(failures, 0, "a successful check resets the count");
    const ready = { locked: true, checking: false, hasPassword: true, failures: 1, pauseMs: 0, elapsed: 0 };
    for (const override of [{ locked: false }, { checking: true }, { hasPassword: false }])
        assert.equal(model.submitDecision({ ...ready, ...override }, policy).kind, "ignored");

    const STRANDED = [
        ["failed start or unsized output", "unknown", false, false, "retry"],
        ["a pending request does not overlap", "locked", true, false, "retry"],
        ["a confirmed lock ends the check", "unknown", true, true, "done"],
        ["a stranded lock needs content", "locked", false, false, "restore"],
        ["normal startup ends the check", "unlocked", false, false, "done"]
    ];
    for (const [label, state, locked, secure, want] of STRANDED)
        assert.equal(model.strandedDecision(state, locked, secure), want, label);

    const LINES = [
        ["ready", "ready budget_ms=4000", { kind: "ready", budgetMs: 4000, reason: "" }],
        ["sleep", "sleep budget_ms=12000\n", { kind: "sleep", budgetMs: 12000, reason: "" }],
        ["unconfirmed", "unconfirmed budget_ms=4000", { kind: "unconfirmed", budgetMs: 4000, reason: "" }],
        ["released secure", "released reason=secure", { kind: "released", budgetMs: 0, reason: "secure" }],
        ["released timeout", "released reason=timeout", { kind: "released", budgetMs: 0, reason: "timeout" }],
        ["released closed", "released reason=closed", { kind: "released", budgetMs: 0, reason: "closed" }],
        ["released refused", "released reason=refused", { kind: "released", budgetMs: 0, reason: "refused" }],
        ["an unknown reason", "released reason=other", { kind: "unknown", budgetMs: 0, reason: "" }],
        ["a budget with no digits", "sleep budget_ms=", { kind: "unknown", budgetMs: 0, reason: "" }],
        ["a stray line", "boolean true", { kind: "unknown", budgetMs: 0, reason: "" }]
    ];
    for (const [label, line, want] of LINES) same(model.sleepLine(line), want, label);

    const STATES = [["off", 0, "info"], ["held", 0, "ok"], ["unconfirmed", 0, "info"], ["starting", 0, "info"], ["failed", 1, "warning"], ["failed", "not-started", "warning"], ["missing", ["systemd-inhibit"], "warning"]];
    for (const [state, code, tone] of STATES) {
        const value = model.sleepStatus(state, code);
        assert.equal(value.tone, tone, state);
        assert.ok(value.text.length > 0 && value.text.length <= 200, `${state}: a state text fits the status type`);
    }
    assert.equal(typeof model.sleepStatus("unconfirmed", 0).hint, "string", "the unconfirmed hook explains the wait under its chip");
    assert.match(model.sleepStatus("unconfirmed", 0).text, /could not read.*sleep state/, "an unreadable sleep state stays uncertain");
    assert.match(model.sleepStatus("unconfirmed", 0).hint, /Temporary unlock waits.*check the lock screen/, "the wait gives a safe step");
    assert.equal(model.sleepStatus("held", 0).hint, undefined, "a working hook carries no hint");
    assert.doesNotMatch(model.sleepStatus("failed", 7).text, /exit|7|=/, "the sleep status hides exit codes");
    assert.match(model.sleepStatus("failed", "not-started").hint, /Lock the screen yourself/, "a hook failure names the safe action");
    assert.match(model.sleepStatus("failed", "not-started").text, /could not start/, "a start failure names the failed step");
    assert.match(model.sleepStatus("failed", 1).text, /stopped/, "an ended hook explains the missed protection");
    assert.match(model.sleepStatus("failed", 1).hint, /check the lock screen/, "an ended hook asks for a check");
    assert.match(model.sleepStatus("missing", ["systemd-inhibit", "busctl"]).text, /Install them in Needs attention/, "missing tools name the install action");
    same(model.SLEEP_COMMANDS, ["systemd-inhibit", "dbus-monitor", "busctl"], "the hook's commands");

    assert.equal(model.lastSleep("secure").status.tone, "ok", "a confirmed lock is ok");
    assert.equal(model.lastSleep("secure").notice, null, "a confirmed lock sends no notice");
    for (const reason of ["refused", "timeout", "closed"]) {
        const value = model.lastSleep(reason);
        assert.equal(value.status.tone, "danger", reason);
        assert.ok(value.status.text.length > 0 && value.status.text.length <= 200, `${reason}: a text fits the status type`);
        same(Object.keys(value.notice).sort(), ["icon", "message", "title", "tone", "urgency"], `${reason}: the notice's options`);
        assert.equal(value.notice.tone, "danger", `${reason}: the notice is danger`);
        assert.equal(value.notice.urgency, "critical", `${reason}: the notice stays until dismissed`);
        assert.ok(value.notice.message.length > 0, `${reason}: the user is told why`);
        assert.match(value.notice.title, /could not confirm.*before sleep/, `${reason}: no claim about the state of the screen`);
        for (const text of [value.status.text + " " + value.status.hint, value.notice.message]) {
            assert.match(text, /lock key.*check the lock screen/, `${reason}: lock manually and check`);
            assert.doesNotMatch(text, /[Aa]nother lock|was not locked|slept unlocked/, `${reason}: no guessed cause or outcome`);
        }
    }
    assert.match(model.lastSleep("refused").notice.message, /did not hold/, "a refused lock did not hold");
    assert.match(model.lastSleep("timeout").status.text, /ran out of time/, "a timeout says the lock was not confirmed");
    assert.match(model.lastSleep("closed").notice.message, /lost contact/, "a closed connection lost contact");
    assert.throws(() => model.lastSleep("other"), /lastSleep: reason "other"/, "an unknown reason throws");

    same(model.lockStatus(false), { tone: "ok", text: "Ready" }, "no refusal is ready");
    assert.equal(model.lockStatus(true).tone, "warning", "a refusal warns");
    assert.match(model.lockStatus(true).text, /did not hold/, "a refusal says so");
    assert.match(model.lockStatus(true).hint, /lock key.*check the lock screen/, "a refusal explains what to do now");
    assert.doesNotMatch(model.lockStatus(true).text + model.lockStatus(true).hint, /Another lock/, "a refusal cannot identify a competing lock");
    assert.throws(() => model.sleepStatus("sleeping", 0), /sleepStatus: state "sleeping"/, "an unknown state throws");
}

verify(load(file));

const CONTROLS = [
    ["PAM diagnostics stay out of user text", 'return "Could not unlock the screen. Check your password and try again.";', 'return text;'],
    ["the pause starts at deny", "failures >= policy.deny", "failures > policy.deny"],
    ["the pause blocks an otherwise ready submission", "state.elapsed < state.pauseMs", "false"],
    ["a fault is not a denial", 'failures: failures, pauseMs: 0, text: "Could not check your password.', 'failures: failures + 1, pauseMs: 0, text: "Could not check your password.'],
    ["a settled check ignores another completion", "if (!checking) return null;", "if (false) return null;"],
    ["the last second remains in the pause", "(policy.unlockSeconds + 1) * 1000", "policy.unlockSeconds * 1000"],
    ["expiry resets only the paused series", "state.pauseMs === 0 ? state.failures : 0", "state.failures"],
    ["success resets the series", 'if (result === "success") return { kind: result, failures: 0,', 'if (result === "success") return { kind: result, failures: failures,'],
    ["only a ready submission starts", "!state.locked || state.checking || !state.hasPassword", "false"],
    ["all phases are required", "phases.preauth && phases.authfail && phases.authsucc ?", "phases.authfail ?"],
    ["all phases agree", "(policy.deny !== next.deny || policy.unlockSeconds !== next.unlockSeconds)", "false"],
    ["comments are no policy", 'var line = lines[i].replace(/#.*$/, "");', "var line = lines[i];"],
    ["deny=0 is no pause", " || Number(deny[1]) === 0", ""],
    ["an unknown stranded reading is retried", 'locked || state === "unknown"', "locked"],
    ["a pending restore does not overlap", 'locked || state === "unknown"', 'state === "unknown"'],
    ["a secure lock ends the retry", 'if (secure) return "done";', 'if (false) return "done";'],
    ["a whole minute reads in minutes", 'if (seconds % 60 === 0) return', "if (false) return"],
    ["the count shows after one failure", 'failures > 1 ? "Wrong password (" + failures + ")" : "Wrong password"', '"Wrong password"'],
    ["a released line names its reason", "released reason=(secure|refused|timeout|closed)$", "released reason=(secure|refused|timeout|closed|other)$"],
    ["a refused release is read", "released reason=(secure|refused|timeout|closed)$", "released reason=(secure|timeout|closed)$"],
    ["the budget is whole digits", "budget_ms=([0-9]+)$", "budget_ms=([0-9]*)$"],
    ["a timeout is danger", 'status: { tone: "danger", text: cause, hint: step }', 'status: { tone: "ok", text: cause, hint: step }'],
    ["a timeout tells the user", 'case "timeout": return warn("VGS ran out of time to confirm the lock.");', 'case "timeout": return { status: { tone: "danger", text: "VGS ran out of time to confirm the lock." }, notice: null };'],
    ["a confirmed lock sends no notice", 'last sleep" }, notice: null };', 'last sleep" }, notice: warn("x") };'],
    ["the notice stays until dismissed", 'icon: "lock-open", urgency: "critical" }', 'icon: "lock-open" }'],
    ["an unknown reason throws", '    throw new Error("lastSleep: reason "', '    return null;\n    throw new Error("lastSleep: reason "'],
    ["a refusal warns", 'if (refused !== true) return { tone: "ok", text: "Ready" };', 'return { tone: "ok", text: "Ready" };'],
    ["an unknown state throws", '    throw new Error("sleepStatus: state "', '    return null;\n    throw new Error("sleepStatus: state "']
];
const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "test-lock-model-")));
try {
    const source = fs.readFileSync(file, "utf8");
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length - 1, 1, `control pattern occurs once: ${label}`);
        const mutant = path.join(scratch, "LockModel.js");
        fs.writeFileSync(mutant, source.replace(needle, replacement));
        let red = false;
        try { verify(load(mutant)); } catch (e) { red = true; }
        assert.equal(red, true, `control passed the suite: ${label}`);
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}

console.log(`test-lock-model: ok controls=${CONTROLS.length}`);
