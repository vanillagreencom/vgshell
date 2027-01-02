.pragma library

// Pure decisions for vgs.lock: the line under the password field, the sleep
// watcher's protocol and the status the service publishes. QML owns the
// lock, PAM, the processes and the password; the password never passes
// through here.

// PAM judges the same tally at each phase; an omitted argument uses the
// module's default, not the args of an earlier line.
function faillockPolicy(text) {
    var lines = String(text).split("\n");
    var policy = null;
    var phases = {};
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].replace(/#.*$/, "");
        var phase = /\bpam_faillock\.so\s+(preauth|authfail|authsucc)\b/.exec(line);
        if (!phase) continue;
        var deny = /\bdeny=([0-9]+)\b/.exec(line);
        var unlock = /\bunlock_time=([0-9]+)\b/.exec(line);
        if (!deny || !unlock || Number(deny[1]) === 0 || phases[phase[1]]) return null;
        var next = { deny: Number(deny[1]), unlockSeconds: Number(unlock[1]) };
        if (policy !== null && (policy.deny !== next.deny || policy.unlockSeconds !== next.unlockSeconds)) return null;
        policy = next;
        phases[phase[1]] = true;
    }
    return phases.preauth && phases.authfail && phases.authsucc ? policy : null;
}

// A pause of SECONDS in words, whole minutes when it is one.
function pauseText(seconds) {
    if (seconds % 60 === 0) return seconds / 60 === 1 ? "a minute" : seconds / 60 + " minutes";
    return seconds + " seconds";
}

function pauseMessage(policy) {
    return "Too many wrong passwords. Wait " + pauseText(policy.unlockSeconds) + " before you try again.";
}

function submitDecision(state, policy) {
    if (!state.locked || state.checking || !state.hasPassword) return { kind: "ignored" };
    if (state.elapsed < state.pauseMs) return { kind: "paused", text: pauseMessage(policy) };
    return { kind: "start", failures: state.pauseMs === 0 ? state.failures : 0 };
}

function completionDecision(result, checking, failures, policy, message) {
    if (!checking) return null;
    if (result === "success") return { kind: result, failures: 0, pauseMs: 0, text: "" };
    if (result === "fault")
        return { kind: result, failures: failures, pauseMs: 0, text: "Could not check your password. Try again." };
    if (result !== "failed") throw new Error("completionDecision: result " + result);
    failures += 1;
    if (policy !== null && failures >= policy.deny) {
        // pam_faillock 1.7.1 compares whole seconds and includes the last second.
        return { kind: result, failures: failures, pauseMs: (policy.unlockSeconds + 1) * 1000, text: pauseMessage(policy) };
    }
    return { kind: result, failures: failures, pauseMs: 0, text: failureText(failures, message) };
}

function strandedDecision(state, locked, secure) {
    if (secure) return "done";
    if (locked || state === "unknown") return "retry";
    return state === "locked" ? "restore" : "done";
}

// Before the pause, show PAM's last error when it sent one, else the count.
function failureText(failures, message) {
    var text = String(message || "").trim();
    if (text !== "") {
        console.warn("lock: pam=" + text);
        if (/token is no longer valid|password.*expired/i.test(text)) return "Your password has expired. Ask the person who manages this computer.";
        return "Could not unlock the screen. Check your password and try again.";
    }
    return failures > 1 ? "Wrong password (" + failures + ")" : "Wrong password";
}

// The commands the before-sleep hook runs, which the manifest declares.
var SLEEP_COMMANDS = ["systemd-inhibit", "dbus-monitor", "busctl"];

// One line of bin/sleep-watch as { kind, budgetMs, reason }: `ready
// budget_ms=N` once the delay inhibitor holds, the listener is live and
// logind confirms PreparingForSleep=false; an initial true emits sleep
// without ready, and an unreadable state emits `unconfirmed budget_ms=N`
// instead, the inhibitor and listener held all the same. `sleep
// budget_ms=N` when logind prepares for sleep, `released reason=R` when it
// lets go; kind "unknown" for any other line, budgetMs 0 where the line
// names none.
function sleepLine(line) {
    var text = String(line).trim();
    var match = /^(ready|unconfirmed|sleep) budget_ms=([0-9]+)$/.exec(text);
    if (match) return { kind: match[1], budgetMs: Number(match[2]), reason: "" };
    match = /^released reason=(secure|refused|timeout|closed)$/.exec(text);
    if (match) return { kind: "released", budgetMs: 0, reason: match[1] };
    return { kind: "unknown", budgetMs: 0, reason: "" };
}

// The `sleep` status. STATE is "off" when the setting turns it off,
// "missing" while DETAIL, a list of SLEEP_COMMANDS, is not installed,
// "starting" before the inhibitor holds, "held" while it holds,
// "unconfirmed" while it holds but logind's sleep state is unread, so
// temporary access waits, or "failed" when the hook ended before holding
// it, DETAIL its exit code or "not-started" for a hook that could not
// start.
function sleepStatus(state, detail) {
    switch (state) {
    case "off": return { tone: "info", text: "The screen stays unlocked when the computer sleeps" };
    case "missing": return { tone: "warning", text: "To lock the screen before sleep, VGS needs " + detail.join(" and ") + ". Install " + (detail.length === 1 ? "it" : "them") + " in Needs attention." };
    case "held": return { tone: "ok", text: "The screen locks before sleep" };
    // The chip holds a short reading; the wait goes in the line under it.
    case "unconfirmed": return { tone: "info", text: "VGS could not read the sleep state", hint: "Temporary unlock waits while VGS checks again. Before sleep, use the lock key and check the lock screen." };
    case "starting": return { tone: "info", text: "Preparing to lock before sleep" };
    case "failed": {
        const cause = detail === "not-started" ? "VGS could not start the sleep check." : "The sleep check stopped.";
        return { tone: "warning", text: cause, hint: "Lock the screen yourself before sleep and check the lock screen" };
    }
    }
    throw new Error("sleepStatus: state " + JSON.stringify(state) + " is not off, missing, starting, held, unconfirmed or failed");
}

// What the hook's last release, REASON of sleepLine, says of the last
// suspend: the `lastSleep` status as { tone, text }, and for anything but
// a confirmed lock `notice`, the shell.notify.send options of the
// notification the user sees once back at the desktop, critical so it stays
// until dismissed; null for a confirmed lock.
function lastSleep(reason) {
    const warn = cause => {
        const step = "Before sleep, use the lock key and check the lock screen";
        return {
            status: { tone: "danger", text: cause, hint: step },
            notice: { title: "VGS could not confirm the lock before sleep", message: cause + " " + step + ".", tone: "danger", icon: "lock-open", urgency: "critical" }
        };
    };
    switch (reason) {
    case "secure": return { status: { tone: "ok", text: "The screen was locked before the last sleep" }, notice: null };
    case "refused": return warn("The lock did not hold.");
    case "timeout": return warn("VGS ran out of time to confirm the lock.");
    case "closed": return warn("VGS lost contact with the lock.");
    }
    throw new Error("lastSleep: reason " + JSON.stringify(reason) + " is not secure, refused, timeout or closed");
}

// The `lock` status: REFUSED when the compositor refused or ended the
// last lock this plugin asked for, until a later lock is confirmed.
function lockStatus(refused) {
    if (refused !== true) return { tone: "ok", text: "Ready" };
    return { tone: "warning", text: "The last lock did not hold.", hint: "Use the lock key again and check the lock screen" };
}
