// The package owner's build failures: the evidence a failed AUR build left,
// the one retry without package tests a check-only failure offers, the
// retry a requirement notice's run holds for later, and the typed outcome
// the owner hands its presenter. shell/Core/PackageReview.js judges the
// evidence and the outcome; PackageManagers.js alone builds the retry argv.
//
// The channel: `vgshell-tui present` exports VGS_TUI_OUTCOME, the run's
// private outcome file, VGS_TUI_OUTCOME_PID, its own pid, and
// VGS_TUI_RECORD_KEY and VGS_TUI_RECORD_RUN, the run's key and id. Loading
// this file removes all four from this process's environment, so nothing
// the owner starts, a nested `vgshell pkg run` included, inherits them, and
// keeps them only when this process is the presenter's own command: a
// script the presenter ran that runs the owner in turn reports for itself.
//
// A held retry: only a run keyed core/requirements-install or
// core/requirements-update that stopped at its check-only failure keeps
// one, as <key stem>@<run>.json in the private retry directory beneath the
// package review workspace; each key keeps its latest only. A new ordinary
// run of the key retires it, `vgshell pkg retry <run>` claims it by rename
// before anything runs, and it lapses with the run's ended record or the
// runtime directory. It holds the failed target, action, manager and
// config, never argv. Each retry takes the current helper's own review.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const cp = require("node:child_process");
const { load } = require("./qml-library.js");
const { refuse, onPath } = require("./judge-files.js");
const review = require("./pkg-review.js");
const outcomeChannel = require("./pkg-outcome.js");
const repo = path.resolve(__dirname, "../..");
const judge = load(path.join(repo, "shell/Core/PackageReview.js"));
const managers = load(path.join(repo, "shell/Core/PackageManagers.js"));

const CHANNEL_ENV = ["VGS_TUI_OUTCOME", "VGS_TUI_OUTCOME_PID", "VGS_TUI_RECORD_KEY", "VGS_TUI_RECORD_RUN"];
const REQUIREMENT_KEYS = ["core/requirements-install", "core/requirements-update"];
// The seconds a `--version` query may take. `paru --version` and
// `makepkg --version` on cachy (paru 2.2.0, makepkg 7.1.0), 2026-11-13:
// 4 ms and 8 ms in each of five runs; the bound leaves room for a loaded host.
const VERSION_TIMEOUT = 10;

const channel = (() => {
    const env = process.env;
    const own = env.VGS_TUI_OUTCOME_PID !== undefined && Number(env.VGS_TUI_OUTCOME_PID) === process.ppid;
    const held = own && env.VGS_TUI_OUTCOME && env.VGS_TUI_RECORD_KEY && env.VGS_TUI_RECORD_RUN
        ? { file: env.VGS_TUI_OUTCOME, key: env.VGS_TUI_RECORD_KEY, run: env.VGS_TUI_RECORD_RUN } : null;
    for (const name of CHANNEL_ENV) delete env[name];
    return held;
})();

const stem = key => key.replace("/", "@");

// One private directory for one build's evidence, in the review work
// root; the caller removes it.
function evidenceDir(prefix) {
    const dir = fs.mkdtempSync(path.join(review.workRoot(), prefix));
    fs.chmodSync(dir, 0o700);
    return dir;
}

// The version COMMAND reports, `paru v2.1.0 ...` or `makepkg (pacman)
// 7.1.0`, or null when it cannot say.
function versionOf(command, exact = false) {
    const r = cp.spawnSync(command, ["--version"], { encoding: "utf8", timeout: VERSION_TIMEOUT * 1000, stdio: ["ignore", "pipe", "ignore"],
        cwd: process.env.HOME || "/", env: { ...process.env, LC_ALL: "C" } });
    if (r.error !== undefined || r.status !== 0) return null;
    // paru 2.2.1 config.rs:1213–1218. A git build reports the same
    // release number but need not have that release's hook contract.
    if (exact) return /^paru v(\S+(?: \+git)?) - libalpm v\S+\s*$/.exec(r.stdout)?.[1] ?? null;
    const m = /^(?:\S+ v|makepkg \(pacman\) )([0-9]+\.[0-9]+\.[0-9]+)\b/.exec(r.stdout);
    return m === null ? null : m[1];
}

// The failed step's output pkg-run.sh --evidence left in DIR for a run that
// exited STATUS: { interval, cut }, `interval` null when its result line
// names another status or is absent, else { complete, text }, and `cut`
// the key that line names, or null without one.
function stepInterval(dir, status) {
    let interval = null;
    let result = null;
    try {
        result = /^step=[0-9]+ status=([0-9]+) cut=([a-z-]+)\n$/.exec(fs.readFileSync(path.join(dir, "result"), "utf8"));
    } catch (e) {
        if (e.code !== "ENOENT") throw e;
    }
    if (result !== null && Number(result[1]) === status) {
        interval = { complete: false, text: "" };
        if (result[2] === "ok") {
            // The cut is the owner's own private file; an unreadable one is
            // incomplete evidence.
            try {
                const file = path.join(dir, "interval");
                if (fs.lstatSync(file).size <= judge.FAILURE_INTERVAL_MAX) interval = { complete: true, text: fs.readFileSync(file, "utf8") };
            } catch (e) {
                interval = { complete: false, text: "" };
            }
        }
    }
    return { interval, cut: result === null ? null : result[2] };
}

// The evidence pkg-run.sh --evidence left in DIR for a run of BUILDER over
// TARGETS that exited STATUS, with SKIPPED, the bases the review skipped,
// as classifyInstallFailure reads it, and the cut key its result line
// names, or null without one.
function evidence(dir, builder, targets, status, skipped) {
    const { interval, cut } = stepInterval(dir, status);
    const env = {};
    for (const name of ["LC_ALL", "LC_MESSAGES", "LANG", "LANGUAGE"]) if (process.env[name] !== undefined) env[name] = process.env[name];
    const versions = { makepkg: versionOf("makepkg") };
    if (builder !== "makepkg") versions[builder] = versionOf(builder);
    return { evidence: { builder, versions, env, status, signal: null, interval, targets, skipped }, cut };
}

function retryDir() {
    const dir = path.join(review.workRoot(), "retry");
    try {
        fs.mkdirSync(dir, { mode: 0o700 });
    } catch (e) {
        if (e.code !== "EEXIST") throw e;
    }
    review.ownedDirectory(dir);
    return dir;
}

// Removes every retry KEY holds; another key's stays.
function retire(dir, key) {
    for (const name of fs.readdirSync(dir))
        if (name.startsWith(stem(key) + "@") && name.endsWith(".json")) fs.rmSync(path.join(dir, name), { force: true });
}

// A new ordinary run of a requirement key retires the retry it held.
function retireHeld() {
    if (channel !== null && REQUIREMENT_KEYS.includes(channel.key)) retire(retryDir(), channel.key);
}

// Holds the one retry of this run's check-only failure of TARGET for its
// requirement notice, replacing the key's earlier one. Answers the
// outcome's retry: available, or null when this run is no requirement's.
function hold(manager, action, target, config) {
    if (channel === null || !REQUIREMENT_KEYS.includes(channel.key)) return null;
    const dir = retryDir();
    const record = { version: 1, key: channel.key, run: channel.run, manager, action, target, config: config === undefined ? null : config };
    const name = stem(channel.key) + "@" + channel.run + ".json";
    const hidden = path.join(dir, "." + name + "." + crypto.randomBytes(6).toString("hex"));
    fs.writeFileSync(hidden, JSON.stringify(record), { flag: "wx", mode: 0o600 });
    retire(dir, channel.key);
    fs.renameSync(hidden, path.join(dir, name));
    return { originRun: channel.run, state: "available" };
}

// Claims the retry run RUN holds by rename before running anything. A
// missing retry or ended record refuses. Claiming consumes it even when
// the owner stops at the current recipe's review.
function claim(run) {
    const dir = retryDir();
    let claimed = null;
    for (const key of REQUIREMENT_KEYS) {
        const to = path.join(dir, ".claimed-" + crypto.randomBytes(6).toString("hex"));
        try {
            fs.renameSync(path.join(dir, stem(key) + "@" + run + ".json"), to);
        } catch (e) {
            if (e.code === "ENOENT") continue;
            throw e;
        }
        claimed = to;
        break;
    }
    if (claimed === null) refuse("retry=unavailable run=" + run);
    let record;
    try {
        record = JSON.parse(review.privateFile(claimed));
    } finally {
        fs.rmSync(claimed, { force: true });
    }
    if (record.version !== 1 || record.run !== run || !REQUIREMENT_KEYS.includes(record.key)) refuse("retry=unavailable run=" + run);
    const records = path.join(process.env.XDG_RUNTIME_DIR, "vgshell", "tui");
    if (!fs.existsSync(path.join(records, stem(record.key) + "@" + run + ".ended.json"))) refuse("retry=stale run=" + run);
    return record;
}

// The retry plan for a claimed or immediate failure of TARGET.
function retryPlan(manager, action, target, config, reviewCommand, skipReview, buildCommand) {
    const r = managers.retryPlan(manager, action, target, onPath, config);
    if (!r.ok) refuse(r.error);
    return managers.reviewedBuild(r.plan, reviewCommand, skipReview, config, buildCommand);
}

// After BUILDER's run over TARGETS failed with STATUS and left its evidence
// in DIR: a check-only failure asks Retry without tests or Stop, Stop
// selected. RETRY.run(target) runs the retry's steps once and answers their
// status; RETRY.hold(target), when given, holds it for the notice. Answers
// { status, outcome } for the run to exit with: Stop keeps STATUS, a retry
// its own status, a cancelled question the cancel's (pkg-review.js ui). A
// failure the classifier could not read prints
// `vgshell: build-failure=unclassified reason=<key> [cut=<key>]`, and a
// Stop prints `vgshell: build-failure=check-only answer=stop
// package=<base>`: the build's own output ended at paru's summary, before
// the question's lines, and that base failed only its own tests
// (pipeline.sh _updates_cause_of).
async function afterFailure({ dir, manager, builder, targets, status, retry, skipped = [] }) {
    const read = evidence(dir, builder, targets, status, skipped);
    const verdict = judge.classifyInstallFailure(read.evidence);
    if (verdict.kind === "unread")
        process.stderr.write("vgshell: build-failure=unclassified reason=" + verdict.reason + (read.cut === null || read.cut === "ok" ? "" : " cut=" + read.cut) + "\n");
    if (verdict.kind !== "check-only") return { status, outcome: failed(manager, builder, status, read.evidence.interval) };
    const answer = await review.ui("retry", verdict.target);
    if (answer.cancelled) return { status: answer.status, outcome: { kind: "package-cancelled", manager, status: answer.status } };
    if (answer.value === "Stop") {
        process.stderr.write("vgshell: build-failure=check-only answer=stop package=" + verdict.base + "\n");
        const held = retry.hold === undefined ? null : retry.hold(verdict.target);
        return { status, outcome: { kind: "package-check-failed", manager, helper: builder, package: verdict.target, status, retry: held } };
    }
    if (answer.value !== "Retry without tests") refuse("retry=choice-invalid");
    const again = await retry.run(verdict.target);
    // A result line, so Updates' result list says what the outcome's
    // testsSkipped says.
    if (again === 0) review.resultLine(verdict.target + " installed without its tests.");
    return again === 0
        ? { status: 0, outcome: { kind: "package-installed", manager, helper: builder, package: verdict.target, testsSkipped: true } }
        : { status: again, outcome: again >= 128 ? { kind: "package-cancelled", manager, status: again }
            : { kind: "package-check-failed", manager, helper: builder, package: verdict.target, status: again, retry: consumed() } };
}

// The outcome of a run of MANAGER that failed with STATUS, HELPER the AUR
// helper or null: cancelled for a signal's status, else failed, with the
// failed step's last lines (PackageReview.failureLines) when INTERVAL, a
// stepInterval or evidence interval, holds its complete output.
function failed(manager, helper, status, interval) {
    if (status >= 128) return { kind: "package-cancelled", manager, status };
    const lines = interval !== undefined && interval !== null && interval.complete ? judge.failureLines(interval.text) : [];
    return lines.length === 0 ? { kind: "package-failed", manager, helper, status } : { kind: "package-failed", manager, helper, status, lines };
}

// A retry this run consumed, named for the run that offered it.
function consumed(originRun) {
    const run = originRun !== undefined ? originRun : channel === null ? null : channel.run;
    return run === null ? null : { originRun: run, state: "consumed" };
}

// Whether this process is the presenter's own command, whose outcome
// report reaches a run's ended record.
function reporting() { return channel !== null; }

// Hands OUTCOME to the presenter, when this process is its command; the
// run then exits STATUS. A write that fails is reported and changes
// nothing else: the steps already ran.
function report(outcome, status) {
    if (channel === null) return;
    const failure = outcomeChannel.write(channel.file, outcome, channel.run, status);
    if (failure !== null) process.stderr.write("vgshell: package-outcome=unwritten reason=" + failure + "\n");
}

module.exports = { afterFailure, claim, consumed, evidenceDir, failed, hold, report, reporting, retireHeld, retryPlan, stepInterval, versionOf };
