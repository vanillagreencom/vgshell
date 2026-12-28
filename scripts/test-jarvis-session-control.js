#!/usr/bin/env node
// backend/session-control.js, run as the shell runs it, against a stand-in
// for the Jarvis package's `jarvis-session`
// (scripts/fixtures/jarvis/session-package.py) in a scratch home of the
// J09 world: the stand-in records each call and answers what the case
// wrote, and starts nothing. No package, vendor program, account, tmux
// server or live session; a `claude` stand-in answers `auth status` for
// ~/.claude alone. A control runs a private copy of the plugin with one
// planted defect. `node test-jarvis-session-control.js CHECK` runs that
// one check and no control, as against another tree's plugin copied here.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const cp = require("node:child_process");
const crypto = require("node:crypto");
const tree = path.resolve(__dirname, "..");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
const standIn = path.join(tree, "scripts/fixtures/jarvis/session-package.py");

function inside() {
    const root = process.env.JARVIS_TEST_ROOT;
    const home = process.env.HOME;
    const folder = path.join(home, "Jarvis");
    const other = path.join(home, "Other");
    const bare = path.join(home, "Bare");
    const account = path.join(home, ".claude");
    const scripts = at => path.join(at, ".agents/skills/jarvis/scripts");
    for (const directory of [scripts(folder), scripts(other), bare, account]) fs.mkdirSync(directory, { recursive: true });
    for (const at of [folder, other]) {
        fs.copyFileSync(standIn, path.join(scripts(at), "jarvis-session"));
        fs.chmodSync(path.join(scripts(at), "jarvis-session"), 0o755);
    }
    // An account's id as the Jarvis page saves it (Accounts.js identity).
    const claude = "cli:" + crypto.createHash("sha256").update(JSON.stringify(["claude", account])).digest("hex").slice(0, 32);
    require(path.join(plugin, "backend/Core.js")).use(tree);
    const { Accounts } = require(path.join(plugin, "backend/Accounts.js"));
    const judge = new Accounts(path.join(process.env.XDG_STATE_HOME, "vgshell/jarvis"), process.env);
    const local = judge.localRows().map(({ row, label, source }) => judge.account(row, label, { kind: "found" }, source).id)[0];
    assert.equal(typeof local, "string");
    let cases = 0, controls = 0;

    // The stand-in's answers in a home, and the calls it took since.
    function answers(at, value) {
        fs.writeFileSync(path.join(scripts(at), "answers.json"), JSON.stringify(value));
        fs.rmSync(path.join(scripts(at), "calls.log"), { force: true });
    }
    const calls = at => fs.existsSync(path.join(scripts(at), "calls.log"))
        ? fs.readFileSync(path.join(scripts(at), "calls.log"), "utf8").split("\n").filter(Boolean).map(line => JSON.parse(line)) : [];
    const said = (state, reason, more = {}) => ({ exit: 0, object: { state, reason, ...more } });
    // One helper run from DIRECTORY, a plugin tree, with the variables a
    // shell restarted from a tmux pane would hand it; `errors` keeps its
    // stderr.
    let errors = "";
    function helper(directory, args) {
        const result = cp.spawnSync(process.execPath, [path.join(directory, "backend/session-control.js"), "--tree", tree, ...args], {
            env: { ...process.env, XDG_SESSION_ID: "7", TMUX: "/scratch/other,1,0", TMUX_PANE: "%9", VGSHELL_RUNNER_PID: "1" },
            encoding: "utf8", timeout: 30000 });
        assert.equal(result.status, 0, "the helper answers: " + result.stderr);
        errors = result.stderr;
        return JSON.parse(result.stdout);
    }
    const startWords = (mode, origin, at = folder) =>
        ["start", "--harness", "claude", "--account", account, "--mode", mode, "--origin", origin, "--home", at];
    // A start on the record: its harness and no account, so the package
    // keeps the record's own (jarvis-session start).
    const recordWords = (mode, origin, at = folder, harness = "claude") =>
        ["start", "--harness", harness, "--mode", mode, "--origin", origin, "--home", at];
    const status = at => ["status", "--home", at];
    const record = at => ({ home: at, harness: "claude", account });

    // The build with the boot setting on, on Jarvis main: one `start
    // --origin boot` a build, on the record, in the home, with the user's
    // session and none of the shell's own marks, after the package's role
    // reads main. A second build, a shell restart, asks the package again
    // and makes no other call: the package's receipt decides, not VGS.
    function boot(directory) {
        answers(folder, { status: said("stopped", "ended", record(folder)), start: said("running", "existing", record(folder)) });
        for (const round of [1, 2]) {
            const result = helper(directory, ["build", "~/Jarvis", "resume", "on"]);
            assert.equal(result.kind, "answer", "round " + round);
            assert.deepEqual(calls(folder).map(call => call.argv), Array(round).fill([status(folder), recordWords("resume", "boot"), status(folder)]).flat(),
                "round " + round + ": one boot start a build and no other call");
        }
        for (const call of calls(folder))
            assert.deepEqual([call.cwd, call.session, call.leaked], [folder, "7", []], "the command's folder and environment");
        cases++;
    }
    // With the setting off a build reads the session and starts nothing,
    // and shows a session started by hand as it is.
    function bootOff(directory) {
        answers(folder, { status: said("running", "existing", record(folder)) });
        const result = helper(directory, ["build", "~/Jarvis", "resume", "off"]);
        assert.deepEqual([result.kind, result.state, result.names], ["answer", "running", { home: "~/Jarvis", account: "Claude Code, beijuan@vanillagreen.com" }]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder)], "a build with the setting off only reads");
        cases++;
    }
    // An Off an earlier build recorded: a build makes no start of its own
    // beyond the boot one, and the row's Start lifts the Off with `app-on`,
    // the one origin the package's start takes past it.
    function offStart(directory) {
        answers(folder, { status: said("off", "app-off", record(folder)), start: said("starting", "launching") });
        helper(directory, ["start", "", "~/Jarvis", "new"]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder), recordWords("new", "app-on"), status(folder)], "Start from the Off row");
        answers(folder, { status: said("off", "app-off", record(folder)), start: said("off", "app-off") });
        helper(directory, ["build", "~/Jarvis", "new", "off"]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder)], "turning Jarvis on again starts nothing");
        cases++;
    }
    // Start: on the record while one names the app, else with the app the
    // Start screen asked for in a home with no record.
    function manual(directory) {
        answers(folder, { status: said("stopped", "ended", record(folder)), start: said("running", "new-requested") });
        helper(directory, ["start", "", folder, "new"]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder), recordWords("new", "manual"), status(folder)], "on the record");
        answers(folder, { status: said("stopped", "never-started"), start: said("running", "new-no-record") });
        helper(directory, ["start", claude, folder, "new"]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder), startWords("new", "manual"), status(folder)], "with the app the screen asked for");
        cases++;
    }
    // A Start while the record names its app passes no account, whatever
    // account the call names: Account is Jarvis Voice's, and the session's
    // app and account stay the package's.
    function startRecord(directory) {
        const prior = path.join(home, ".codex-prior");
        answers(folder, { status: said("stopped", "ended", { home: folder, harness: "codex", account: prior }), start: said("starting", "launching") });
        helper(directory, ["start", claude, "~/Jarvis", "resume"]);
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder), recordWords("resume", "manual", folder, "codex"), status(folder)],
            "Start passes the record's harness and no account");
        cases++;
    }
    // Stop is a plain stop, which records no Off: the next boot or Start
    // starts Jarvis again.
    function stop(directory) {
        answers(folder, { stop: said("stopping", "stop-requested") });
        assert.equal(helper(directory, ["stop", "~/Jarvis"]).state, "stopping");
        assert.deepEqual(calls(folder).map(call => call.argv), [["stop", "--home", folder]]);
        cases++;
    }
    // A changed home while a session lives: the new home is checked and
    // its role read, then the old home's session stops and the new one
    // starts on the new home's record.
    function change(directory) {
        answers(folder, { status: said("running", "resumed", record(folder)), stop: said("stopping", "stop-requested") });
        answers(other, { status: said("stopped", "ended", record(other)), start: said("starting", "launching") });
        assert.equal(helper(directory, ["change", "~/Jarvis", "~/Other", "resume"]).state, "stopped");
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder), ["stop", "--home", folder]]);
        assert.deepEqual(calls(other).map(call => call.argv), [status(other), recordWords("resume", "manual", other), status(other)]);
        cases++;
    }
    // A new home that fails its check keeps the old session, says so and
    // stops nothing.
    function changeRefused(directory) {
        for (const [target, block, recorded] of [["~/Bare", "not-set-up", false], ["~/Absent", "not-set-up", false], ["~/Other", "no-account", false]]) {
            answers(folder, { status: said("running", "resumed", record(folder)), stop: said("stopping", "stop-requested") });
            answers(other, { status: said("stopped", "never-started"), start: said("starting", "launching") });
            const result = helper(directory, ["change", "~/Jarvis", target, "resume"]);
            assert.deepEqual([result.kind, result.state, result.unapplied], ["answer", "running", block], block + " " + target);
            assert.equal(calls(folder).some(call => call.argv[0] === "stop" || call.argv[0] === "start"), false, block + ": the old session stays");
            assert.equal(calls(other).some(call => call.argv[0] === "start"), false, block + ": the new home starts nothing");
            cases++;
        }
        // An old home whose command does not answer may hold a live
        // session: the change fails and touches neither home.
        answers(folder, { status: { exit: 3, object: { state: "running", reason: "resumed" } }, stop: said("stopping", "stop-requested") });
        answers(other, { status: said("stopped", "never-started"), start: said("starting", "launching") });
        assert.deepEqual(helper(directory, ["change", "~/Jarvis", "~/Other", "resume"]), { kind: "failed" });
        assert.deepEqual([calls(folder).map(call => call.argv), calls(other)], [[status(folder)], []], "an unread old home is left as it is");
        cases++;
        // The home the session already runs in replaces nothing.
        answers(folder, { status: said("running", "resumed", record(folder)), stop: said("stopping", "stop-requested"),
            start: said("running", "existing") });
        assert.equal(helper(directory, ["change", "~/Jarvis", "~/Jarvis", "resume"]).state, "running");
        assert.deepEqual(calls(folder).map(call => call.argv), [status(folder)], "the same home stops and starts nothing");
        cases++;
        // With no live session a change only reads the new home, even one
        // whose record could start.
        answers(folder, { status: said("stopped", "stopped"), stop: said("stopped", "stopped") });
        answers(other, { status: said("stopped", "ended", record(other)), start: said("starting", "launching") });
        helper(directory, ["change", "~/Jarvis", "~/Other", "resume"]);
        assert.deepEqual([calls(folder).map(call => call.argv), calls(other).map(call => call.argv)], [[status(folder)], [status(other)]]);
        cases++;
    }
    // The verbs' argument shapes: build and change carry no account, and
    // stop records no Off. A shape outside them exits 2 with the keyed line
    // and runs nothing.
    function shapes(directory) {
        answers(folder, { status: said("stopped", "ended", record(folder)), stop: said("stopping", "stop-requested") });
        for (const args of [["build", claude, "~/Jarvis", "resume", "on"], ["build", "~/Jarvis", "later", "on"], ["build", "~/Jarvis", "resume", "maybe"],
            ["change", "~/Jarvis", claude, "~/Other", "resume"], ["stop", "~/Jarvis", "app-off"], ["start", claude, "~/Jarvis", "resume", "again"]]) {
            const run = cp.spawnSync(process.execPath, [path.join(directory, "backend/session-control.js"), "--tree", tree, ...args], { encoding: "utf8", timeout: 30000 });
            assert.deepEqual([run.status, run.stderr], [2, "jarvis: session-control=arguments\n"], args.join(" "));
            cases++;
        }
        assert.deepEqual(calls(folder), [], "a refused shape runs nothing");
    }
    // What no call can use, and the block that names it.
    function blocks(directory) {
        answers(folder, { status: said("stopped", "never-started"), start: said("starting", "launching") });
        const rows = [
            ["no-home", ["build", "", "resume", "on"]], ["not-set-up", ["status", "~/Absent"]], ["no-home", ["status", "/outside"]],
            ["not-set-up", ["status", "~/Bare"]], ["not-set-up", ["build", "~/Bare", "resume", "on"]],
            ["no-account", ["build", "~/Jarvis", "resume", "on"]], ["no-account", ["start", "", "~/Jarvis", "resume"]],
            ["no-account", ["start", "cli:" + "0".repeat(32), "~/Jarvis", "resume"]], ["not-app", ["start", local, "~/Jarvis", "resume"]]
        ];
        for (const [block, args] of rows) {
            const selected = block === "no-account" || block === "not-app";
            assert.deepEqual(helper(directory, args), selected ? { kind: "blocked", block, record: "none" } : { kind: "blocked", block }, block + " " + args[0]);
            assert.equal(calls(folder).some(call => call.argv[0] === "start"), false, block + " starts nothing");
            cases++;
        }
    }
    // Each cause the session row names, as the helper reads it: a status
    // outside the contract reads `unread` with its keyed stderr line, the
    // package's trust question is its own answer with its line unchanged,
    // and a way to the command Jarvis cannot follow, or a command missing
    // from a home Kendex installed or from one VGS made, is its own block,
    // with no run of the command. Every row is read before any is judged,
    // so a run against another tree prints each row it reads. No row reads
    // home-unreadable: the world's user namespace opens a mode 000 folder.
    function causes(directory) {
        const file = path.join(scripts(other), "jarvis-session");
        const trust = "Do you trust the files in this folder?";
        const homes = path.join(home, "causes");
        const at = name => path.join(homes, name);
        fs.rmSync(homes, { recursive: true, force: true });
        // A link on the way to the command.
        fs.mkdirSync(path.join(at("Linked"), ".agents/skills"), { recursive: true });
        fs.symlinkSync(path.join(other, ".agents/skills/jarvis"), path.join(at("Linked"), ".agents/skills/jarvis"));
        // A file where a folder on the way should be.
        fs.mkdirSync(path.join(at("Kind"), ".agents/skills"), { recursive: true });
        fs.writeFileSync(path.join(at("Kind"), ".agents/skills/jarvis"), "");
        // A home Kendex installed, its command with no execute bit.
        fs.mkdirSync(scripts(at("Kendex")), { recursive: true });
        fs.writeFileSync(path.join(at("Kendex"), ".kendex-lock.json"), JSON.stringify({ entries: { jarvis: { kind: "skill", name: "jarvis" } } }));
        fs.copyFileSync(standIn, path.join(scripts(at("Kendex")), "jarvis-session"));
        fs.chmodSync(path.join(scripts(at("Kendex")), "jarvis-session"), 0o644);
        fs.mkdirSync(at("Made"));
        // A folder kendex never installed the package in: Setup's to set up.
        for (const name of ["AGENTS.md", "memory/MEMORY.md"]) {
            fs.mkdirSync(path.dirname(path.join(at("Made"), name)), { recursive: true });
            fs.writeFileSync(path.join(at("Made"), name), "");
        }
        const statusRows = [
            ["exit-2", { exit: 2, object: { state: "stopped", reason: "never-started" } }, { kind: "blocked", block: "unread" }, "jarvis: session-status=exit=2"],
            ["no-line", { exit: 0, raw: "" }, { kind: "blocked", block: "unread" }, "jarvis: session-status=unaccepted"],
            ["two-lines", { exit: 0, raw: "a\nb\n" }, { kind: "blocked", block: "unread" }, "jarvis: session-status=unaccepted"],
            ["format-version", { exit: 0, object: { state: "stopped", reason: "never-started", v: 2 } }, { kind: "blocked", block: "unread" }, "jarvis: session-status=unaccepted"],
            ["trust-required", { exit: 1, object: { state: "blocked", reason: "trust-required", detail: trust } },
                { kind: "answer", state: "blocked", reason: "trust-required", detail: trust, names: null }, ""]
        ];
        const read = [], expected = [], ran = [];
        for (const [name, entry, reads, line] of statusRows) {
            answers(other, { status: entry });
            read.push([name, helper(directory, ["status", "~/Other"]), errors.split("\n")[0]]);
            expected.push([name, reads, line]);
            ran.push(...calls(other).map(call => call.argv));
        }
        answers(other, { status: said("stopped", "never-started") });
        fs.chmodSync(file, 0o644);
        const homeRows = [["link", "~/causes/Linked", "home-link"], ["kind", "~/causes/Kind", "home-kind"],
            ["kendex-no-execute", "~/causes/Kendex", "package"], ["no-lock-no-execute", "~/Other", "not-set-up"], ["no-package", "~/causes/Made", "not-set-up"]];
        for (const [name, setting, block] of homeRows) {
            read.push([name, helper(directory, ["status", setting]), errors.split("\n")[0]]);
            expected.push([name, { kind: "blocked", block }, ""]);
        }
        fs.chmodSync(file, 0o755);
        for (const [name, reads, line] of read)
            console.log("test-jarvis-session-control: cause=" + name + " reads=" + JSON.stringify(reads) + " stderr=" + JSON.stringify(line));
        assert.deepEqual(read, expected, "each cause reads its own row");
        assert.deepEqual([ran, calls(other)], [statusRows.map(() => status(other)), []], "one status run a row, and a refused command file is not run");
        fs.rmSync(homes, { recursive: true });
        cases += read.length;
    }
    // The recorded session's account reads by its provider and sign-in
    // email, read now, and by its provider alone while that email is
    // unknown: never by its folder's name, `.1copilot` among them.
    function names(directory) {
        const copilot = path.join(home, ".1copilot");
        fs.mkdirSync(copilot, { recursive: true });
        const rows = [
            ["signed-in", "claude", account, "Claude Code, beijuan@vanillagreen.com"],
            ["signed-out", "claude", path.join(home, ".claude-work"), "Claude Code"],
            ["no-email", "copilot", copilot, "GitHub Copilot"],
            ["unlisted", "other-app", account, "other-app"]
        ];
        for (const [name, harness, directoryOf, label] of rows) {
            answers(folder, { status: said("running", "existing", { home: folder, harness, account: directoryOf }) });
            assert.deepEqual(helper(directory, ["status", "~/Jarvis"]).names, { home: "~/Jarvis", account: label }, name);
            cases++;
        }
        fs.rmSync(copilot, { recursive: true });
    }
    // A start outside the contract is a failure, never a state: a pair the
    // table does not hold, another exit status, two lines, no object.
    function outside(directory) {
        const good = said("stopped", "never-started");
        const rows = [
            ["unknown-pair", { exit: 0, object: { state: "running", reason: "launching" } }],
            ["exit", { exit: 3, object: { state: "running", reason: "resumed" } }],
            ["two-lines", { exit: 0, raw: '{"v":1}\n{"v":1}\n' }],
            ["no-object", { exit: 0, raw: "" }],
            ["no-newline", { exit: 0, raw: '{"v":1,"state":"running","reason":"resumed","home":null,"harness":null,"account":null,"detail":""}' }]
        ];
        for (const [name, start] of rows) {
            answers(folder, { status: good, start });
            assert.deepEqual(helper(directory, ["start", claude, "~/Jarvis", "resume"]), { kind: "failed" }, name);
            cases++;
        }
        // A line the Settings page cannot draw as a hint, or a name with a
        // control character, is outside the contract too.
        const launch = more => ({ exit: 1, object: { state: "failed", reason: "launch-failed", detail: "The app ended.", ...more } });
        for (const [name, more, kind] of [["detail-fits", { detail: "x".repeat(200) }, "answer"], ["detail-long", { detail: "x".repeat(201) }, "failed"],
            ["detail-tab", { detail: "The app\tended." }, "failed"], ["detail-line-separator", { detail: "The app\u2028ended." }, "failed"],
            ["home-control", { home: folder + "\u0007" }, "failed"]]) {
            answers(folder, { status: good, start: launch(more) });
            assert.equal(helper(directory, ["start", claude, "~/Jarvis", "resume"]).kind, kind, name);
            cases++;
        }
        // A refusal's own object is the answer, with its line for the user.
        answers(folder, { status: good, start: { exit: 1, object: { state: "blocked", reason: "sign-in-required", detail: "Sign in to the app." } } });
        const refused = helper(directory, ["start", claude, "~/Jarvis", "resume"]);
        assert.deepEqual([refused.state, refused.reason, refused.detail], ["blocked", "sign-in-required", "Sign in to the app."]);
        cases++;
    }

    // A running session's model and start time pass on as the package
    // gives them; a field it does not give, or gives as null, stays absent.
    function fields(directory) {
        const since = "2026-10-17T11:02:00-07:00";
        answers(folder, { status: said("running", "existing", { home: folder, harness: "claude", account, model: "claude-fable-5-1", since }) });
        const given = helper(directory, ["status", "~/Jarvis"]);
        assert.deepEqual([given.model, given.since], ["claude-fable-5-1", since], "the fields pass on");
        for (const more of [{}, { model: null, since: null }]) {
            answers(folder, { status: said("running", "existing", more) });
            const none = helper(directory, ["status", "~/Jarvis"]);
            assert.deepEqual(["model", "since"].filter(field => Object.hasOwn(none, field)), [], "absent or null stays absent");
        }
        cases++;
    }
    // A field outside the contract makes the whole answer outside it.
    function fieldsOutside(directory) {
        const rows = [
            ["model-empty", { model: "" }], ["model-long", { model: "m".repeat(101) }], ["model-control", { model: "a\u0007" }],
            ["since-not-iso", { since: "11:02" }], ["since-no-zone", { since: "2026-10-17T11:02:00" }], ["since-number", { since: 1 }]
        ];
        for (const [name, more] of rows) {
            answers(folder, { status: said("running", "existing", more) });
            assert.deepEqual(helper(directory, ["status", "~/Jarvis"]), { kind: "blocked", block: "unread" }, name);
            cases++;
        }
        answers(folder, { status: said("running", "existing", { model: "m".repeat(100), since: "2026-10-17T18:02:00.5Z" }) });
        assert.equal(helper(directory, ["status", "~/Jarvis"]).kind, "answer", "the longest model and a UTC time are inside");
        cases++;
    }
    // The record decides the session's app and account: boot passes its
    // harness and no account, whatever the mode; a home with no record, or
    // a record with no account, waits for the Start screen's question.
    function bootResume(directory) {
        const prior = path.join(home, ".codex-prior");
        const history = { home: folder, harness: "codex", account: prior };
        for (const [name, mode, bootSetting, more, words, block] of [
            ["the record resumes on its own account", "resume", "on", history, recordWords("resume", "boot", folder, "codex")],
            ["a new session keeps the record's app", "new", "on", history, recordWords("new", "boot", folder, "codex")],
            ["no record waits for Start", "resume", "on", {}, null, "no-account"],
            ["a record with no account waits for Start", "resume", "on", { ...history, account: null }, null, "no-account"],
            ["boot off only reads", "resume", "off", history, null]
        ]) {
            answers(folder, { status: said("stopped", "ended", more), start: said("starting", "launching") });
            const result = helper(directory, ["build", "~/Jarvis", mode, bootSetting]);
            assert.deepEqual(calls(folder).map(call => call.argv), words !== null ? [status(folder), words, status(folder)] : [status(folder)], name + ": argv");
            // A start the record names no app for says so, from the status
            // it read, so the Start screen asks for the app.
            assert.deepEqual(block === undefined ? result.kind : result, block === undefined ? "answer" : { kind: "blocked", block, record: "none" }, name + ": result");
        }
        cases++;
    }

    function automaticRetry(directory) {
        const prior = path.join(home, ".codex-prior");
        const history = { home: folder, harness: "codex", account: prior };
        const recordedStart = recordWords("resume", "manual", folder, "codex");
        for (const [name, setting, mode, state, reason, retry, words, block] of [
            ["launch retry resumes the record", "", "resume", "failed", "launch-failed", true, recordedStart],
            ["handover retry resumes the record", "", "resume", "failed", "handover-failed", true, recordedStart],
            ["a Start resumes the record", "", "resume", "failed", "launch-failed", false, recordedStart],
            ["the record wins over a named account", claude, "resume", "failed", "launch-failed", true, recordedStart],
            ["a new session keeps the record's app", "", "new", "failed", "launch-failed", true, recordWords("new", "manual", folder, "codex")],
            ["no record with no app chosen stays blocked", "", "resume", "stopped", "never-started", false, null, "no-account"]
        ]) {
            answers(folder, { status: said(state, reason, state === "stopped" ? {} : history), start: said("starting", "launching") });
            const result = helper(directory, ["start", setting, "~/Jarvis", mode].concat(retry ? ["retry"] : []));
            assert.deepEqual(calls(folder).map(call => call.argv), words === null ? [status(folder)] : [status(folder), words, status(folder)], name + ": argv");
            assert.deepEqual(block === undefined ? result.kind : result, block === undefined ? "answer" : { kind: "blocked", block, record: "none" }, name + ": result");
        }
        for (const [name, args, attempted] of [
            ["manual launch", ["start", "", "~/Jarvis", "resume"], true],
            ["boot launch", ["build", "~/Jarvis", "resume", "on"], true],
            ["boot off status", ["build", "~/Jarvis", "resume", "off"], false],
            ["selection without live session", ["change", "~/Jarvis", "~/Jarvis", "resume"], false],
            ["status", ["status", "~/Jarvis"], false]
        ]) {
            answers(folder, { status: said("failed", "launch-failed", history), start: said("failed", "launch-failed") });
            const result = helper(directory, args);
            assert.equal(result.startAttempt === true, attempted, name + ": only an actual start marks its failure for retry");
        }
        cases++;
    }

    const checks = { boot, bootOff, offStart, manual, startRecord, stop, change, changeRefused, shapes, blocks, causes, names, outside, fields, fieldsOutside, bootResume, automaticRetry };
    const only = process.argv[3];
    if (only !== undefined) {
        assert.ok(Object.hasOwn(checks, only), "no check " + only);
        checks[only](plugin);
        console.log("test-jarvis-session-control: ok check=" + only + " cases=" + cases);
        return;
    }
    for (const check of Object.values(checks)) check(plugin);

    // A copy of the plugin tree FROM with one text of FILE replaced.
    function planted(name, file, needle, replacement, from = plugin) {
        const source = fs.readFileSync(path.join(from, file), "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + " match");
        const copy = path.join(root, name);
        fs.cpSync(from, copy, { recursive: true });
        fs.writeFileSync(path.join(copy, file), source.replace(needle, () => replacement));
        return copy;
    }
    // The stall bound, on a copy whose bound is short: a command that
    // waits on a child holding its output open ends as a failure at the
    // bound, not when that child lets go. The child holds it for an hour, so
    // a run that waits for it ends at the helper call's own hang bound; the
    // namespace's end stops the child. A control holds it for less, since
    // its run ends only then.
    const quick = planted("quick-bound", "backend/session-control.js", "const COMMAND_MS = 60000;", "const COMMAND_MS = 400;");
    function stalled(directory, hold = 3600) {
        answers(folder, { stop: { ...said("stopping", "stop-requested"), hold } });
        assert.deepEqual([helper(directory, ["stop", "~/Jarvis"]), errors.split("\n")[0]],
            [{ kind: "failed" }, "jarvis: session-stop=timeout"], "the bound ends the run while a child holds the output");
        cases++;
    }
    stalled(quick);
    // A status the bound ends reads `unread`, its keyed line naming the time-out.
    function statusStalled(directory) {
        answers(folder, { status: { ...said("stopped", "never-started"), hold: 5 } });
        assert.deepEqual([helper(directory, ["status", "~/Jarvis"]), errors.split("\n")[0]],
            [{ kind: "blocked", block: "unread" }, "jarvis: session-status=timeout"]);
        cases++;
    }
    statusStalled(quick);

    function control(name, file, needle, replacement, check, from = plugin) {
        const copy = planted("control-" + name, file, needle, replacement, from);
        assert.throws(() => check(copy), error => {
            assert.ok(error instanceof assert.AssertionError, name + " must turn red, not crash: " + error.stack);
            console.log("test-jarvis-session-control: control=" + name + " killed by=" + JSON.stringify(error.message.split("\n")[0]));
            return true;
        });
        controls++;
    }
    const C = "backend/session-control.js";
    const S = "backend/SessionCommand.js";
    control("duplicate-start", C, 'if (started.state === "blocked" || started.state === "failed") return answer(started, true);',
        'if (started.state === "blocked" || started.state === "failed") return answer(started, true);\n        await run(at, words);', boot);
    control("boot-setting", C, 'boot === "on" ? "boot" : null', '"boot"', bootOff);
    control("app-on", C, 'now.state === "off" ? "app-on" : "manual"', '"manual"', offStart);
    control("origin-manual", C, '"app-on" : "manual")', '"app-on" : "boot")', manual);
    control("mode", C, '["--mode", mode, "--origin", origin]', '["--mode", "resume", "--origin", origin]', manual);
    control("environment", S, "const { TMUX, TMUX_PANE, VGSHELL_RUNNER_PID, ...kept } = from;", "const kept = from;", boot);
    control("plain-stop", C, 'await run(at, ["stop"]);', 'await run(at, ["stop", "--origin", "app-off"]);', stop);
    control("check-before-stop", C, 'if (probe.kind === "blocked") return { ...await answer(before), unapplied: probe.block };', "", changeRefused);
    control("stop-old-home", C, 'if (await run(from, ["stop"]) === null) return failed;', "", change);
    control("live-only", C, "if (!live) return", "if (false) return", changeRefused);
    control("bound-ends-run", C, "                child.stdout.destroy();\n                outside(\"timeout\");", "", copy => stalled(copy, 5), quick);
    control("old-home-unread", C, 'const before = from.kind === "blocked" ? from : await run(from, ["status"]);',
        'const before = from.kind === "blocked" ? from : await read(from);', changeRefused);
    control("same-home", C, 'if (at.kind !== "blocked" && at.folder === from.folder) return answer(before);', "", changeRefused);
    control("record-none", C, '    return { ...who, record: "none" };', "    return who;", bootResume);
    control("argument-shapes", C, "const shapes = { status: 1, build: 3, start: [3, 4], change: 3, stop: 1 };",
        "const shapes = { status: 1, build: [3, 4], start: [3, 4, 5], change: [3, 4], stop: [1, 2] };", shapes);
    control("detail-length", C, " || value.detail.length > DETAIL_MAX", "", outside);
    control("printable", C, "value[field] !== null && UNPRINTABLE.test(value[field])", "false", outside);
    control("contract-pair", C, "|| !STATES[value.state].includes(value.reason)", "", outside);
    control("exit-status", C, "signal === null && (code === 0 || code === 1) ? accepted(out) : null", "accepted(out)", outside);
    control("one-line", C, "if (!/^[^\\n]+\\n$/.test(text)) return null;", "text = text.split(\"\\n\")[0];", outside);
    control("version", C, "|| value.v !== 1", "", causes);
    control("unread-block", C, '?? blocked("unread")', '?? blocked("package")', causes);
    control("keyed-line", C, 'process.stderr.write("jarvis: session-" + words[0] + "=" + cause + "\\n");', "", causes);
    control("trust-state", C, '"app-missing", "trust-required"]', '"app-missing"]', causes);
    control("home-blocks", S, 'if (command.kind !== "absent") return { kind: "blocked", block: BLOCKS[command.kind] };', "", causes);
    control("package-installed", S, 'installed ? "package" : "not-set-up"', '"package"', causes);
    control("account-label", C, "account: await label(value.harness, value.account)", "account: value.account", names);
    control("home-not-set-up", S, 'if (found === undefined) return { kind: "blocked", block: "not-set-up" };', 'if (found === undefined) return { kind: "blocked", block: "no-home" };', blocks);
    control("fields-pass-on", C, '...Object.fromEntries(["model", "since"]', '...Object.fromEntries([]', fields);
    control("model-checked", C, "if (model !== null && !named(model)) return null;", "", fieldsOutside);
    control("since-checked", C, "ISO.test(since)", "true", fieldsOutside);
    control("record-account", C, "recorded(answer) ? { harness: answer.harness, directory: null } : account(setting)", "account(setting)", startRecord);
    control("record-no-account", C, "{ harness: answer.harness, directory: null }", "{ harness: answer.harness, directory: answer.account }", bootResume);
    control("launch-attempt", C, '...(startAttempt ? { startAttempt: true } : {})', '...(false ? { startAttempt: true } : {})', automaticRetry);
    control("not-app", C, 'resolved.source.kind === "cli" ? { harness: resolved.provider, directory: resolved.source.directory } : blocked("not-app")',
        "{ harness: resolved.provider, directory: String(resolved.source.directory) }", blocks);
    // No control plants a file without its execute bit as a package: the
    // start of such a file fails too, so the block reads the same.
    console.log("test-jarvis-session-control: ok cases=" + cases + " controls=" + controls);
}

function main() {
    if (process.argv[2] === "--inside") return inside();
    // The caller's JARVIS_TEST_SCRATCH_ROOT holds the scratch root of an
    // evidence run, as jarvis-env.sh takes it.
    const parent = process.env.JARVIS_TEST_SCRATCH_ROOT ?? require("node:os").tmpdir();
    fs.mkdirSync(parent, { recursive: true });
    const root = fs.realpathSync(fs.mkdtempSync(path.join(parent, "js-")));
    try {
        const standins = path.join(root, "standins");
        fs.mkdirSync(standins);
        // Claude Code's `auth status` (Accounts.js login) for ~/.claude
        // alone; any other folder is signed out.
        fs.writeFileSync(path.join(standins, "claude"), [
            "#!/bin/bash",
            '[[ "$*" == "auth status" ]] || exit 2',
            'if [[ ${CLAUDE_CONFIG_DIR:-"$HOME/.claude"} == "$HOME/.claude" ]]; then echo \'{"loggedIn":true,"email":"beijuan@vanillagreen.com","subscriptionType":"max"}\'; exit 0; fi',
            "echo '{\"loggedIn\":false}'; exit 1", ""].join("\n"), { mode: 0o755 });
        const result = cp.spawnSync("/bin/bash", [path.join(tree, "scripts/lib/jarvis-env.sh"), standins,
            "--", "node", __filename, "--inside", ...process.argv.slice(2)], {
            env: { PATH: "/usr/bin:/bin", HOME: root, JARVIS_TEST_SCRATCH_ROOT: root },
            encoding: "utf8", timeout: 300000
        });
        process.stdout.write(result.stdout || "");
        process.stderr.write(result.stderr || "");
        if (result.error) throw result.error;
        assert.equal(result.signal, null);
        process.exitCode = result.status;
    } finally { fs.rmSync(root, { recursive: true, force: true }); }
}
try { main(); } catch (error) { console.error(error); process.exitCode = 1; }
