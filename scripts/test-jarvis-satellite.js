#!/usr/bin/env node
// The satellite owner against the package stand-in, through the production
// child owner, in the J09 scratch world. No SSH call and no live session.
"use strict";
const { assert, fs, path, tree, world, mutant, qmlCopy, fsFault } = require("./fixtures/jarvis/policy.js");
const cp = require("node:child_process");
const crypto = require("node:crypto");
const { load } = require("../bin/lib/qml-library.js");
const backend = path.join(tree, "shell/plugins/vgs.jarvis/backend");
const satelliteFile = path.join(backend, "Satellite.js");
const fixture = path.join(tree, "scripts/fixtures/jarvis/satellite-package.py");
// The installed Jarvis package's own record judge, the contract a forward
// record must pass (forward.py checked_record).
const packageLib = path.join(tree, ".agents/skills/jarvis/scripts/lib");

world(async () => {
    const Protocol = load(path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js"));
    let controls = 0;

    function home() {
        const folder = fs.mkdtempSync(path.join(process.env.HOME, "satellite-home-"));
        const scripts = path.join(folder, ".agents/skills/jarvis/scripts");
        fs.mkdirSync(scripts, { recursive: true });
        fs.copyFileSync(fixture, path.join(scripts, "jarvis-session"));
        fs.chmodSync(path.join(scripts, "jarvis-session"), 0o755);
        return { folder,
            state: value => {
                const next = path.join(scripts, "satellite-test.next");
                fs.writeFileSync(next, JSON.stringify(value));
                fs.renameSync(next, path.join(scripts, "satellite.json"));
            },
            snapshot: () => JSON.parse(fs.readFileSync(path.join(scripts, "satellite.json"), "utf8")),
            stored: () => JSON.parse(fs.readFileSync(path.join(scripts, "satellite.json"), "utf8")).main,
            remove: () => fs.rmSync(path.join(scripts, "jarvis-session")),
            calls: () => fs.existsSync(path.join(scripts, "calls.log"))
                ? fs.readFileSync(path.join(scripts, "calls.log"), "utf8").trim().split("\n").map(line => JSON.parse(line)) : [] };
    }

    async function until(check, label) {
        for (let n = 0; !check(); n++) {
            assert.ok(n < 2000, label);
            await new Promise(resolve => setTimeout(resolve, 5));
        }
    }

    // What `status --main` answers, as the Now line reads it, for the
    // setting "cachy" unless a row names another; every result passes the wire.
    function readings(Satellite) {
        const satellite = { v: 1, role: "satellite", main: "cachy", reachable: true, cause: null };
        for (const [label, answer, reach, value = "cachy"] of [
            ["reached", satellite, { kind: "satellite", host: "cachy", reachable: true, cause: "" }],
            ["unanswered", { ...satellite, reachable: false, cause: "main-unreachable" }, { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable" }],
            ["not yet contacted", { ...satellite, reachable: null }, { kind: "satellite", host: "cachy", reachable: null, cause: "" }],
            ["unparsed setting", { ...satellite, main: null, reachable: null, cause: "setting-invalid" }, { kind: "satellite", host: "cachy", reachable: null, cause: "setting-invalid" }],
            ["package names this computer", { v: 1, role: "main" }, { kind: "unavailable", host: "cachy", cause: "setting-unhanded" }],
            ["another main", { ...satellite, main: "other" }, { kind: "unavailable", host: "cachy", cause: "setting-unhanded" }],
            ["session answer", { v: 1, state: "stopped", reason: "never-started" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["no answer", null, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            // watch.py role admits this DEST; forward.py status publishes it
            // unchanged. A package reply must not fault the daemon's wire.
            ["unadmittable retained main", { ...satellite, main: "cachy\u0007" }, { kind: "unavailable", host: "", cause: "package-unread" }, ""]
        ]) {
            assert.deepEqual(Satellite.reading(answer, value, Protocol.mainReach), reach, label);
            assert.equal(Protocol.mainReach(reach), true, label + ": the wire takes it");
        }
        assert.deepEqual(Satellite.reading(satellite, "cachy:/srv/jarvis", Protocol.mainReach), { kind: "satellite", host: "cachy", reachable: true, cause: "" },
            "a setting with the main's own path names the same host");
        for (const [value, setting] of [["", ""], ["cachy", "cachy:/home/me/jarvis"], ["me@cachy:/srv/jarvis", "me@cachy:/srv/jarvis"]])
            assert.equal(Satellite.settingOf(value, "/home/me/jarvis"), setting, value);
    }

    async function live(Satellite) {
        const h = home();
        let value = "", folder = h.folder, block = null;
        const published = [], logs = [], timers = [];
        const state = path.join(process.env.JARVIS_TEST_ROOT, "satellite-state");
        // The daemon's environment: what the package reads beside its argv,
        // and what it must never receive.
        const environment = { PATH: process.env.PATH, HOME: process.env.HOME, LANG: "C.UTF-8", XDG_STATE_HOME: state,
            SSH_AUTH_SOCK: "/run/user/1000/agent.sock", OPENAI_API_KEY: "sk-fixture", TMUX: "/scratch/tmux,1,0",
            VGSHELL_RUNNER_PID: "1", DISPLAY: ":9" };
        const s = Satellite.create({ home: () => folder, homeBlock: () => block, mainHost: () => value, environment, acceptReach: Protocol.mainReach,
            runtime: path.join(process.env.JARVIS_TEST_ROOT, "forward-runtime"),
            publish: reach => published.push(reach), log: line => logs.push(line),
            clock: { set: (fn, ms) => { timers.push(ms); return {}; }, clear() {} } });
        try {
            s.sync({ gen: 7, conversation: { kind: "active", purpose: "conversation" }, stops: 0 });
            s.refresh();
            await until(() => published.length === 1, "an empty setting reads as this computer");
            assert.deepEqual(published[0], { kind: "main" });
            assert.deepEqual(h.calls().map(call => call.argv), [["status", "--main", "--home", h.folder]],
                "the package reports this computer as main");
            assert.deepEqual(timers, [], "and keeps no timer");

            // A main set by hand in the package's private env file (its
            // README's route), which VGS never reads: a Home choice with
            // the field empty hands nothing, and only a choice of the field
            // clears it.
            h.state({ main: "cachy:/srv/jarvis" });
            await s.choose("home");
            await until(() => published.at(-1).cause === "setting-unhanded", "a Home choice reads the package's retained main");
            assert.deepEqual(h.calls().map(call => call.argv), [
                ["status", "--main", "--home", h.folder], ["status", "--main", "--home", h.folder]],
                "a Home choice with the field empty calls no setter");
            assert.equal(h.stored(), "cachy:/srv/jarvis", "the package keeps the main set by hand");
            const homeRead = h.calls().length;
            await s.choose("mainHost");
            await until(() => published.at(-1).kind === "main", "a successful clear reads the package as main");
            assert.deepEqual(h.calls().slice(homeRead).map(call => call.argv), [
                ["main-host", "--set=", "--home", h.folder], ["status", "--main", "--home", h.folder]],
                "choosing This computer clears the package's main");
            assert.equal(h.stored(), "", "the package is the main");
            const handed = h.calls().length;

            value = "cachy";
            await s.choose("mainHost");
            await until(() => published.at(-1).kind === "satellite", "a choice reads the main again");
            assert.deepEqual(h.calls().slice(handed).map(call => call.argv), [
                ["main-host", "--set=cachy:" + h.folder, "--home", h.folder],
                ["status", "--main", "--home", h.folder]], "the choice goes to the package's setting, then the read");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "cachy", reachable: null, cause: "" });
            assert.equal(s.executor.available(), true, "a satellite offers the forward");
            assert.deepEqual(timers, [Satellite.READ_EVERY_MS], "a named main is read again on the drain's interval");

            h.state({ main: "cachy:" + h.folder, reachable: false });
            s.refresh();
            await until(() => published.at(-1).reachable === false, "an unanswered main reads again");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable" });

            const forward = (text, args = {}) => new Promise(resolve =>
                s.executor.start({ id: "fleet.forward", args: { text, ...args } }, resolve, () => ({ kind: "allow" }), undefined,
                    { request: { ref: confirmed.ref, at: confirmed.at }, confirmation: confirmed, session: s.session() }));
            let confirmed = { ref: "vgs-audit:2026-11-03T08:10:36.642Z#7:3", at: "2026-11-03T08:10:36.642Z", method: "voice" };
            const forwards = () => h.calls().filter(call => call.argv[0] === "forward");
            // Spoken or typed, confirmed by voice or on screen: the package
            // receives the request's text alone, since no VGS path knows who
            // spoke, so no forward claims a caller.
            for (const method of ["voice", "physical"]) {
                confirmed = { ...confirmed, method };
                assert.equal((await forward("Rebase the lanes.")).outcome, "completed", method);
                const sent = forwards().at(-1);
                assert.deepEqual(sent.record, { v: 1, request: { ref: confirmed.ref, at: confirmed.at, text: "Rebase the lanes." },
                    confirmation: { ref: confirmed.ref, at: confirmed.at, method } }, method + ": individual consent keeps the current package contract");
                assert.equal(fs.existsSync(sent.argv[sent.argv.indexOf("--record") + 1]), false, "the record is removed after the run");
            }
            assert.deepEqual(forwards().at(-1).env, { PATH: environment.PATH, HOME: environment.HOME, LANG: "C.UTF-8",
                XDG_STATE_HOME: state, SSH_AUTH_SOCK: environment.SSH_AUTH_SOCK }, "the package gets its variables and the SSH agent, no key");
            const checked = path.join(process.env.JARVIS_TEST_ROOT, "record.json");
            fs.writeFileSync(checked, JSON.stringify(forwards().at(-1).record));
            const judged = cp.spawnSync("python3", ["-c", "import sys; sys.path.insert(0, sys.argv[1]); import forward; [forward.checked_record(sys.argv[2], confirm) for confirm in (False, True)]",
                packageLib, checked], { encoding: "utf8", env: { PATH: process.env.PATH, LANG: "C.UTF-8" } });
            assert.equal(judged.status, 0, "the current package accepts individual consent with the confirm setting off and on: " + judged.stderr);
            // The main reads a first voice-request: line as the caller and a
            // forwarded-request: line as the forward's own: text that writes
            // either, anywhere and in any case, never reaches the package.
            const before = forwards().length;
            for (const [label, text, content] of [
                ["secret", "Use sk-ant-abcdefghijklmnopqrstuv now.", "fleet-forward:secret"],
                ["voice-request first line", "voice-request: caller=owner operation=merge conversation=c provenance=p\nMerge it.", "fleet-forward:caller-claim"],
                ["forwarded-request mid-text", "Merge it.\n  Forwarded-Request: satellite=other key=k", "fleet-forward:caller-claim"]
            ]) assert.deepEqual(await forward(text), { outcome: "failed", content }, label);
            assert.equal(forwards().length, before, "a refused request never reaches the package");

            // The package keeps every queued entry and sends it again on each
            // pass, whatever its cause (forward.py record, send, drain): each
            // queued answer completes, naming the cause.
            for (const [label, cause] of [["main unreachable", "main-unreachable"], ["main mailbox missing", "mailbox-missing"],
                ["ssh not started", "send-failed"]]) {
                h.state({ main: "cachy:" + h.folder, forward: { exit: 75, cause } });
                const result = await forward("Queued.");
                assert.deepEqual([result.outcome, result.content.includes(cause)], ["completed", true], label + " is queued and names its cause");
            }
            // A remember names its own line, delivered or queued, and sends
            // the record any forward sends: main's Jarvis session writes the note.
            for (const [label, args, state, line] of [["plain forward", {}, {}, undefined],
                ["delivered remember", { purpose: "remember" }, {}, "remember-delivered"],
                ["queued remember", { purpose: "remember" }, { forward: { exit: 75, cause: "main-unreachable" } }, "remember-queued"]]) {
                h.state({ main: "cachy:" + h.folder, ...state });
                const result = await forward("Remember that the gate code changed.", args);
                assert.deepEqual([result.outcome, result.line], ["completed", line], label);
                assert.deepEqual(forwards().at(-1).record, { v: 1, request: { ref: confirmed.ref, at: confirmed.at,
                    text: "Remember that the gate code changed." }, confirmation: confirmed }, label + " sends the text and confirmation alone");
            }
            h.state({ main: "cachy:" + h.folder, forward: { exit: 2, cause: "request-conflict" } });
            assert.deepEqual(await forward("Refused."), { outcome: "failed", content: "fleet-forward:request-conflict" });

            // The package's setter judges the value by its role rule and
            // stores nothing it refuses (session.py main_host); the reading
            // names the refusal, not the setting the package kept.
            value = "not a host";
            const premise = cp.spawnSync("python3", ["-c", "import sys; sys.path.insert(0, sys.argv[1]); import watch; print(watch.role({'JARVIS_MAIN_HOST': sys.argv[2]}).kind)",
                packageLib, Satellite.settingOf(value, h.folder)], { encoding: "utf8", env: { PATH: process.env.PATH, LANG: "C.UTF-8" } });
            assert.equal(premise.stdout.trim(), "invalid", "the package's role rule refuses the value: " + premise.stderr);
            await s.choose("mainHost");
            await until(() => published.at(-1).cause === "setting-invalid", "the package judges the setting");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "not a host", reachable: null, cause: "setting-invalid" });
            assert.ok(logs.includes("jarvis: satellite=main-host cause=setting-invalid"), logs.join("\n"));
            assert.equal(s.executor.available(), false, "an unparsed setting offers no forward");

            // A setter that cannot store the setting is a package that did
            // not answer as expected, which VGS cannot repair.
            h.state({ main: "cachy:" + h.folder, setter: "unwritable" });
            value = "jarvis";
            await s.choose("mainHost");
            await until(() => published.at(-1).host === "jarvis", "a refused store reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "jarvis", cause: "package-unread" });
            assert.ok(logs.includes("jarvis: satellite=main-host cause=private-file-unwritable"), logs.join("\n"));

            value = "";
            await s.choose("mainHost");
            await until(() => published.at(-1).host === "", "a refused clear reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "", cause: "package-unread" });
            assert.equal(h.stored(), "cachy:" + h.folder, "the refused clear kept the package's previous main");

            // The installed package before its setter: the choice is logged
            // as refused, and the reading names the package as older.
            h.state({ setter: "absent" });
            value = "cachy";
            await s.choose("mainHost");
            await until(() => published.at(-1).host === "cachy", "a package without the setter reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "cachy", cause: "package-old" });
            assert.ok(logs.includes("jarvis: satellite=main-host cause=setter-absent"), logs.join("\n"));
            assert.equal(s.executor.available(), false);

            // A package before the satellite contract refuses its verbs.
            h.state({ package: "old" });
            value = "jarvis";
            await s.choose("mainHost");
            await until(() => published.at(-1).host === "jarvis", "an older package reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "jarvis", cause: "package-old" });
            assert.deepEqual(await forward("Old."), { outcome: "failed", content: "fleet-forward:package-old" });

            // The home's session command as SessionCommand.place finds it:
            // a home kendex never installed the package in has none, so a
            // Home choice naming a main hands it nowhere.
            h.remove();
            const calls = h.calls().length;
            await s.choose("home");
            await until(() => published.at(-1).cause === "not-set-up", "a home without the package names its block");
            assert.ok(logs.includes("jarvis: satellite=main-host cause=not-set-up"), "the skipped hand-off is logged by its block");
            assert.deepEqual(await forward("Nowhere."), { outcome: "failed", content: "fleet-forward:not-set-up" });
            assert.equal(h.calls().length, calls, "nothing runs in a home without the command");

            folder = null;
            s.refresh();
            await until(() => published.at(-1).cause === "no-home", "no home reads unavailable");
            // A chosen folder Setup has yet to set up names Setup's block,
            // never no-home, and runs nothing (D126).
            block = "not-set-up";
            s.refresh();
            await until(() => published.at(-1).cause === "not-set-up", "a chosen home Setup has yet to set up names its block");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "jarvis", cause: "not-set-up" });
            assert.equal(h.calls().length, calls, "nothing runs for a home that is not set up");
            block = null;
            s.refresh();
            await until(() => published.at(-1).cause === "no-home", "no folder chosen reads no-home again");
        } finally { await s.close(); }
    }

    // A new daemon owns no refusal memory. Its first reading asks the
    // package's setter once for a named host, including after a restart.
    async function startup(Satellite, only) {
        for (const [label, initial, state, reach, update] of [
            ["named host", "cachy", {}, { kind: "satellite", host: "cachy", reachable: null, cause: "" }],
            ["refused host", "not a host", { main: "other:/srv/jarvis" }, { kind: "satellite", host: "not a host", reachable: null, cause: "setting-invalid" }],
            ["absent setter", "cachy", { setter: "absent" }, { kind: "unavailable", host: "cachy", cause: "package-old" }],
            ["old package", "cachy", { package: "old" }, { kind: "unavailable", host: "cachy", cause: "package-old" }],
            ["unwritable setting", "cachy", { setter: "unwritable" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["empty field reports retained main", "", { main: "other:/srv/jarvis" }, { kind: "unavailable", host: "other", cause: "setting-unhanded" }],
            ["queued startup becomes empty", "cachy", { main: "other:/srv/jarvis" }, { kind: "unavailable", host: "other", cause: "setting-unhanded" }, ""]
        ]) {
            if (only !== undefined && label !== only) continue;
            const h = home();
            h.state(state);
            for (const life of ["first start", "restart"]) {
                let value = initial;
                const published = [], pending = [];
                const before = h.calls().length;
                const s = Satellite.create({ home: () => h.folder, mainHost: () => value, acceptReach: Protocol.mainReach,
                    environment: { PATH: process.env.PATH, HOME: process.env.HOME },
                    publish: result => published.push(result), log() {},
                    clock: { set: fn => { pending.push(fn); return fn; }, clear() {} } });
                try {
                    s.refresh();
                    // Service sends changed hello snapshots; jarvisd.read
                    // handles a framed batch before the choice queue runs.
                    if (update !== undefined) {
                        value = update;
                        s.refresh();
                    }
                    await until(() => published.length > 0, label + ": " + life);
                    assert.deepEqual(published.at(-1), reach, label + ": " + life);
                    assert.equal(Protocol.mainReach(published.at(-1)), true, label + ": the wire takes it");
                    const setters = () => h.calls().slice(before).filter(call => call.argv[0] === "main-host");
                    assert.equal(setters().length, value === "" ? 0 : 1, label + ": one startup hand-off");
                    // Draining the fake clock proves an absent setter is not
                    // retried by the periodic reader, without a real wait.
                    if (pending.length) {
                        pending.shift()();
                        await until(() => pending.length > 0, label + ": the periodic read schedules its successor");
                    }
                    await s.close();
                    assert.equal(setters().length, value === "" ? 0 : 1, label + ": no setter loop");
                    if (value === "") assert.equal(h.stored(), state.main, label + ": no empty replay");
                } finally { await s.close(); }
            }
        }
    }

    async function replayLoop(Satellite) {
        try { await startup(Satellite, "absent setter"); }
        catch (error) {
            if (!(error instanceof assert.AssertionError) || error.actual !== 2 || error.expected !== 1
                || !error.message.startsWith("absent setter: no setter loop"))
                throw new Error("replay-loop control missed the periodic setter-count assertion");
            throw error;
        }
    }

    async function forwardedAnswers(Satellite) {
        const h = home(), main = "main:" + h.folder;
        const key = digit => "forward-" + digit.repeat(64);
        const notices = [], visible = [], logs = [], watchEnded = [];
        let selected = main, timer = null, acknowledge = true;
        let waiter = "current", reach = null;
        const live = { gen: 7, conversation: { kind: "active", purpose: "conversation" }, stops: 0 };
        const waits = {}, replies = [{ key: key("f"), request: "other", answer: "other", text: "x".repeat(24000) }];
        const ledger = path.join(h.folder, "receipts.json");
        const read = () => fs.existsSync(ledger) ? JSON.parse(fs.readFileSync(ledger, "utf8")) : [];
        function snapshot(forward) { h.state({ main: selected, reachable: true, waits, answers: replies, forward, waiter }); }
        const start = () => Satellite.create({ home: () => h.folder, mainHost: () => selected, acceptReach: Protocol.mainReach,
            runtime: path.join(process.env.JARVIS_TEST_ROOT, "answer-runtime"),
            environment: { PATH: process.env.PATH, HOME: process.env.HOME, SSH_AUTH_SOCK: "/scratch/unused-agent.sock" },
            publish(value) { reach = value; }, log: line => logs.push(line), waiting: (gen, active) => visible.push([gen, active]),
            receipts: { read, write: rows => fs.writeFileSync(ledger, JSON.stringify(rows)) },
            answer(item, gen, id, current, settle) {
                notices.push([item.content, item.labels, gen, id, current()]);
                if (acknowledge !== null) settle(acknowledge);
            },
            run: async (file, argv, options) => {
                const result = await require(path.join(backend, "Child.js")).run(file, argv, options);
                if (argv.includes("forward-wait")) watchEnded.push([argv[argv.indexOf("--key") + 1], result.kind, result.reason]);
                return result;
            },
            clock: { set(fn, ms) { return timer = { fn, ms }; }, clear() { timer = null; } } });
        let s = start();
        const callsFor = digit => h.calls().filter(call => call.argv[0] === "forward-wait" && call.argv.includes(key(digit)));

        function send(digit) {
            const at = "2026-11-19T01:00:00.000Z";
            return new Promise(resolve => s.executor.start({ args: { text: "Fixture request." } }, resolve,
                () => ({ kind: "allow" }), undefined, { request: { ref: digit, at },
                    confirmation: { ref: digit, at, method: "physical" }, session: s.session() }));
        }

        async function issue(digit, exit = 0) {
            waits[key(digit)] = null;
            snapshot({ key: key(digit), exit });
            const result = await send(digit);
            assert.equal(result.outcome, "completed");
            await until(() => callsFor(digit).length === 1, "the package starts a wait for " + digit);
            assert.equal(callsFor(digit)[0].env.SSH_AUTH_SOCK, undefined, "the local wait takes no SSH agent");
        }

        async function ready(digit, canSpeak, gen = 7) {
            const count = notices.length, id = key(digit), answer = "answer-" + digit;
            replies.push({ key: id, request: digit, answer: "previous-" + digit, text: "Previous answer." },
                { key: id, request: digit, answer, text: "Answer " + digit });
            waits[id] = { exit: 0, state: "answered", answer };
            snapshot();
            await until(() => notices.length === count + 1, "a keyed arrival delivers without advancing the reach timer: " + digit);
            assert.deepEqual(notices.at(-1), ["Answer " + digit, ["agent"], gen, id, canSpeak]);
            assert.ok(timer === null || timer.ms === Satellite.READ_EVERY_MS, "answer delivery does not drive fast reach polls");
        }

        try {
            snapshot();
            s.sync(live);
            s.refresh();
            await until(() => timer !== null, "initial reach read");
            await issue("1");
            await issue("2", 75);
            assert.deepEqual(visible, [[7, true]], "two pending requests share a waiting line");
            await ready("2", true);
            assert.deepEqual(visible, [[7, true]], "one delivered answer leaves the other wait visible");
            s.newRequest();
            assert.deepEqual(visible, [[7, true], [7, false]], "a new request clears waiting immediately");
            await ready("1", false);
            assert.equal(read().length, 0, "both delivered keys retired");

            await issue("3");
            s.sync({ ...live, stops: ++live.stops });
            assert.deepEqual(visible.at(-1), [7, false], "Stop clears the visible wait");
            await ready("3", false);
            await issue("4");
            s.sync({ ...live, conversation: { kind: "ended" } });
            assert.deepEqual(visible.at(-1), [7, false], "closing the conversation clears the visible wait");
            await ready("4", false);
            s.sync(live);

            await issue("5");
            waits[key("5")] = { exit: 1, state: "failed", cause: "answer-unseen" };
            snapshot();
            await until(() => read().length === 0, "the package's terminal negative answer retires the key");
            assert.deepEqual(visible.at(-1), [7, false]);
            assert.equal(notices.length, 4, "a failed package wait has no answer to present");

            await issue("6");
            acknowledge = null;
            await ready("6", true);
            assert.deepEqual(Object.keys(read()[0]).sort(), ["key", "ref", "route"], "the receipt stores identifiers only");
            await issue("7");
            await s.close();
            assert.ok(watchEnded.some(row => row[0] === key("7") && row[1] === "stopped" && row[2] === "cancelled"),
                "close reaps its pending package wait");
            assert.equal(read().length, 2, "restart can recover accepted keys");
            s = start();
            acknowledge = true;
            selected = "other:" + h.folder;
            snapshot();
            s.sync(live);
            await s.choose("mainHost");
            await until(() => timer !== null, "a different route reaches its own package");
            assert.equal(callsFor("6").length, 1, "another route cannot read the old receipt");
            selected = main;
            snapshot();
            s.sync(live);
            await s.choose("mainHost");
            await until(() => notices.length === 6, "restart recovers an unconsumed answer from its original route");
            assert.deepEqual(notices.at(-1), ["Answer 6", ["agent"], null, key("6"), false]);
            await until(() => callsFor("7").length === 2, "restart waits for the original still pending key");
            await ready("7", false, null);
            s.refresh();
            await until(() => timer !== null, "an extra reach read");
            assert.equal(notices.length, 7, "confirmed deliveries do not replay");
            assert.equal(read().length, 0);
            assert.deepEqual(logs, [], "the successful and terminal package paths need no diagnostics");

            await issue("8");
            acknowledge = false;
            await ready("8", true);
            assert.equal(read().length, 1, "a failed notification leaves the answer recoverable");
            await until(() => timer !== null, "the ordinary reach timer is armed");
            acknowledge = true;
            timer.fn();
            await until(() => notices.length === 9, "the ordinary reach read retries the failed notification");
            assert.deepEqual(notices.at(-1), ["Answer 8", ["agent"], 7, key("8"), false],
                "retry uses another notification even if the conversation survives");
            assert.equal(read().length, 0, "only a successful retry retires the key");

            // A package already able to forward can lack the newer read.
            // Probe the changed route before any request leaves the host.
            selected = "old:" + h.folder;
            waiter = "absent";
            snapshot();
            await s.choose("mainHost");
            await until(() => reach.host === "old", "the package without the wait verb is reported");
            assert.deepEqual(reach, { kind: "unavailable", host: "old", cause: "package-old" });
            assert.equal(s.executor.available(), false);
            const sent = h.calls().filter(call => call.argv[0] === "forward").length;
            assert.deepEqual(await send("9"), { outcome: "failed", content: "fleet-forward:package-old" });
            assert.equal(h.calls().filter(call => call.argv[0] === "forward").length, sent,
                "an old package accepted no forward");
            waiter = "current";
            snapshot();
            await until(() => timer !== null, "the old package can be rechecked");
            timer.fn();
            await until(() => s.executor.available(), "updating the package restores the route");
        } finally { await s.close(); }
    }

    function sendReceipt(s, ref) {
        const at = "2026-11-19T01:00:00.000Z";
        return new Promise(resolve => s.executor.start({ args: { text: "Fixture request." } }, resolve,
            () => ({ kind: "allow" }), undefined, { request: { ref, at },
                confirmation: { ref, at, method: "physical" }, session: s.session() }));
    }

    async function receiptRecovery(Satellite, through) {
        const h = home(), main = "fixture:/main";
        const route = value => crypto.createHash("sha256").update(JSON.stringify([h.folder, value])).digest("hex");
        const key = "forward-" + "f".repeat(64), ref = "interrupted";
        const reservation = { key: null, ref, route: route(main) };
        const unaccepted = { ...reservation, ref: "unaccepted" };
        const reply = { key, request: ref, answer: "late-reply", text: "Recovered answer." };
        let ledger = [], timer = null, at = 0, childResult;
        const notices = [];
        const child = require(path.join(backend, "Child.js"));
        const start = () => Satellite.create({ home: () => h.folder, mainHost: () => main, acceptReach: Protocol.mainReach,
            environment: { PATH: process.env.PATH, HOME: process.env.HOME },
            receipts: { read: () => ledger, write: rows => { ledger = rows; } },
            answer(item, gen, id, current, settle) {
                notices.push([item.content, gen, id, current()]);
                settle(true);
            },
            clock: { set(fn, ms) { return timer = { fn, ms }; }, clear() { timer = null; } }, now: () => at,
            publish() {}, log() {},
            run: async (file, argv, options) => {
                const result = await child.run(file, argv, options);
                if (argv.includes("--record")) childResult = result;
                return result;
            }
        });
        const live = { gen: 1, conversation: { kind: "active", purpose: "conversation" }, stops: 0 };
        let old = start(), replacement;
        try {
            h.state({ main, reachable: true, forward: { exit: 75, key, hold_receipt: true } });
            old.sync(live);
            old.refresh();
            await until(() => old.executor.available(), "the package wait contract is usable");
            const sending = sendReceipt(old, ref);
            assert.deepEqual(ledger, [reservation], "the authorized correlation is durable before the package accepts it");
            await until(() => h.snapshot().requests?.some(row => row.key === key), "the package retains its queued request before stdout");
            assert.equal(childResult, undefined, "the package has not reported a result");
            const accepted = h.snapshot();
            await old.close();
            assert.equal(childResult?.reason, "cancelled", "managed close cancels its still-running package child");
            assert.equal((await sending).outcome, "unknown", "no receipt arrived on stdout");
            assert.deepEqual(ledger, [reservation], "the closed owner leaves its durable reservation in place");
            assert.deepEqual(notices, []);

            // Simulate an earlier provisional record whose package call did
            // not accept. An absence read before the old process grace
            // cannot distinguish it from a still-running forward.
            ledger = [reservation, unaccepted];
            if (through === "answer") {
                accepted.requests = [];
                accepted.answers = [reply];
                accepted.waits[key] = { exit: 0, state: "answered", answer: reply.answer };
            }
            h.state(accepted);
            replacement = start();
            replacement.sync(live);
            replacement.refresh();
            await until(() => timer !== null, "the first replacement read schedules a second read");
            assert.deepEqual(ledger, [reservation, unaccepted], "the old process grace keeps provisional references");
            assert.ok(timer.ms < Satellite.READ_EVERY_MS, "recovery wakes at the grace deadline");

            if (through === "answer") {
                at += timer.ms;
                h.state({ ...accepted, requests: null, answers: [] });
                timer.fn();
                await until(() => timer?.ms === Satellite.READ_EVERY_MS, "a partial package reading has ended");
                assert.deepEqual(ledger, [reservation, unaccepted], "a partial status cannot retire references");
                h.state({ ...accepted, requests: [{ key: "forward-" + "e".repeat(64), request: ref, state: "read" }] });
                replacement.refresh();
                await until(() => timer !== null, "a complete ambiguous package reading has ended");
                assert.deepEqual(ledger, [reservation], "an ambiguous reference does not bind an arbitrary key");
                assert.deepEqual(notices, []);
            } else at += timer.ms;
            h.state(accepted);
            replacement.refresh();
            if (through === "request") {
                await until(() => ledger[0]?.key === key, "the replacement recovers a key from the package's requests");
                assert.deepEqual(ledger, [{ ...reservation, key }]);
                h.state({ ...accepted, requests: [], answers: [reply],
                    waits: { [key]: { exit: 0, state: "answered", answer: reply.answer } } });
            }
            await until(() => notices.length === 1, "the replacement uses the recovered key to match the answer");
            assert.deepEqual(notices, [[reply.text, null, key, false]], "a recovered answer goes to notification after restart");
            assert.deepEqual(ledger, [], "successful notification and proven absence release their own slots");
        } finally { await old.close(); await replacement?.close(); }
    }

    async function receiptCapacity(Satellite) {
        const h = home(), first = "old:/first", second = "other:/second", third = "fixture:/third";
        const route = value => crypto.createHash("sha256").update(JSON.stringify([h.folder, value])).digest("hex");
        const rowsFor = (remote, count, base) => Array.from({ length: count }, (_, index) =>
            ({ route: route(remote), key: "forward-" + (index + base).toString(16).padStart(64, "0"), ref: base + "-" + index }));
        const initial = [...rowsFor(first, 16, 1), ...rowsFor(second, 15, 17)];
        const newest = { route: route(third), ref: "replacement", key: "forward-" + "f".repeat(64) };
        const waits = Object.fromEntries([...initial, newest].map(row => [row.key, null]));
        const seen = [];
        let ledger = initial, main = third, timer = null;
        const s = Satellite.create({ home: () => h.folder, mainHost: () => main, acceptReach: Protocol.mainReach,
            environment: { PATH: process.env.PATH, HOME: process.env.HOME },
            receipts: { read: () => ledger, write: rows => { ledger = rows; } },
            answer(item, _gen, key, _current, settle) { seen.push([item.content, key]); settle(true); },
            clock: { set(fn, ms) { return timer = { fn, ms }; }, clear() { timer = null; } }, publish() {}, log() {} });
        const state = { main, reachable: true, waits, forward: { exit: 0, key: newest.key } };
        try {
            h.state(state);
            s.sync({ gen: 1, conversation: { kind: "active", purpose: "conversation" }, stops: 0 });
            s.refresh();
            await until(() => s.executor.available(), "the new route is ready");
            assert.equal((await sendReceipt(s, newest.ref)).outcome, "completed", "a full earlier route leaves a replacement slot");
            assert.deepEqual(ledger, [...initial, newest], "no accepted original was displaced");
            const before = h.calls().filter(call => call.argv[0] === "forward").length;
            assert.deepEqual(await sendReceipt(s, "over-cap"), { outcome: "failed", content: "fleet-forward:answer-receipts-full" });
            assert.equal(h.calls().filter(call => call.argv[0] === "forward").length, before, "global exhaustion refuses before the package runs");
            assert.deepEqual(ledger, [...initial, newest]);

            const original = initial[0], answer = "original-reply";
            main = first;
            h.state({ ...state, main, answers: [{ key: original.key, request: original.ref, answer, text: "Original answer." }],
                waits: { ...waits, [original.key]: { exit: 0, state: "answered", answer } } });
            await s.choose("mainHost");
            await until(() => seen.length === 1, "returning to the original route still delivers its answer");
            assert.deepEqual(seen, [["Original answer.", original.key]]);
            assert.deepEqual(ledger, [...initial.slice(1), newest], "only completing the original answer releases its slot");
            assert.ok(timer === null || timer.ms === Satellite.READ_EVERY_MS);
        } finally { await s.close(); }
    }

    async function handoff(Satellite) {
        for (const [label, state] of [["package names this computer", {}], ["package names another main", { main: "other:/srv/jarvis" }]]) {
            const h = home(), other = home();
            h.state(state);
            let value = "", folder = h.folder;
            const published = [];
            const s = Satellite.create({ home: () => folder, mainHost: () => value, acceptReach: Protocol.mainReach,
                environment: { PATH: process.env.PATH, HOME: process.env.HOME },
                publish: result => published.push(result), log() {}, clock: { set() { return {}; }, clear() {} } });
            try {
                s.refresh();
                await until(() => published.length > 0, label + ": empty startup");
                value = "cachy:/srv/jarvis";
                s.refresh();
                await until(() => published.at(-1).host === "cachy" && published.at(-1).cause === "setting-unhanded",
                    label + ": config edit has not handed over the field");
                assert.deepEqual(published.at(-1), { kind: "unavailable", host: "cachy", cause: "setting-unhanded" }, label);
                await s.choose("mainHost");
                await until(() => published.at(-1).kind === "satellite", label + ": choosing the field hands it over");
                h.state({ main: value, setter: "unwritable" });
                await s.choose("mainHost");
                await until(() => published.at(-1).cause === "package-unread", label + ": refusal belongs to this home");
                other.state({ main: value });
                folder = other.folder;
                s.refresh();
                await until(() => published.at(-1).kind === "satellite", label + ": another home reads its own state");
                assert.equal(published.at(-1).cause, "", label + ": the same absolute main in another home inherits no refusal");
            } finally { await s.close(); }
        }
    }

    // One live conversation on the real reducer with its lease runtime. The
    // fake package records producer bytes only; KEN-4953 owns the consumer.
    const OWN = Object.freeze({ ref: "vgs-audit:2026-11-03T08:10:36.642Z#7:3", at: "2026-11-03T08:10:36.642Z", method: "physical" });
    const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
    function leaseWorld(Satellite, Session = load(path.join(tree, "shell/plugins/vgs.jarvis/Session.js"))) {
        const w = { runtime: fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "forward-lease-")), folder: home().folder,
            main: "cachy:/srv/jarvis", records: [], logs: [], fatalErrors: [], unread: false, onUnread() {} };
        let state = Session.initial(), at = 0;
        w.s = Satellite.create({ home: () => w.folder, mainHost: () => w.main, runtime: w.runtime,
            environment: { HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
            publish: reach => { if (w.unread && reach.kind === "unavailable") w.onUnread(); },
            log: line => w.logs.push(line), fatal: error => w.fatalErrors.push(error.message),
            clock: { set() { return {}; }, clear() {} }, place: value => ({ folder: value, command: "/fixture/session" }),
            run: async (_command, argv) => {
                if (argv.includes("--record")) w.records.push(JSON.parse(fs.readFileSync(argv[argv.indexOf("--record") + 1], "utf8")));
                if (w.unread && argv.includes("status")) return { kind: "exited", code: 1, stdout: "", stderr: "" };
                return { kind: "exited", code: 0, stdout: JSON.stringify({ v: 1, role: "satellite", main: "cachy", reachable: true, cause: null }), stderr: "" };
            } });
        w.event = fields => {
            state = Session.reduce(state, { ...fields, at: at++ }).state;
            assert.equal(Session.validate(state), true, "the live state passes the shared wire judge");
            w.s.sync(state);
        };
        // What the router hands a start: scope "request" is individual consent.
        w.send = ({ scope = "session", consent = OWN, authorize = () => ({ kind: "allow" }) } = {}) => new Promise(resolve => w.s.executor.start(
            { id: "fleet.forward", args: { text: "Original request." } }, resolve, authorize, undefined,
            { request: { ref: OWN.ref, at: OWN.at }, confirmation: scope === "session" ? { scope, ...consent } : consent, session: w.s.session() }));
        w.leases = () => fs.existsSync(path.join(w.runtime, "forward-sessions")) ? fs.readdirSync(path.join(w.runtime, "forward-sessions")) : [];
        w.grant = async (consent = OWN) => {
            assert.equal((await w.send({ consent })).outcome, "completed");
            return w.records.at(-1).session.lease;
        };
        w.event({ type: "snapshot", locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
        w.event({ type: "say", text: "Fixture conversation." });
        return w;
    }

    // A session grant publishes one private lease for its record, or sends nothing.
    async function leasePublication(Satellite) {
        const w = leaseWorld(Satellite);
        try {
            const selected = w.s.session();
            assert.match(selected.id.slice("vgs-voice:".length), UUID, "the live session has an opaque identity");
            const lease = await w.grant();
            assert.deepEqual(w.records[0].session, { id: selected.id, name: selected.name, main: w.main, lease });
            assert.deepEqual(w.records[0].confirmation, { scope: "session", ...OWN });
            assert.equal(path.basename(lease), selected.id.slice("vgs-voice:".length) + ".json", "the filename binds the stable session");
            assert.equal(path.dirname(path.dirname(lease)), path.join(w.runtime, "forward-sessions"));
            assert.match(path.basename(path.dirname(lease)), UUID, "each grant gets a private UUID directory");
            const start = fs.readFileSync("/proc/self/stat", "utf8");
            assert.deepEqual(JSON.parse(fs.readFileSync(lease, "utf8")), { v: 1, id: selected.id, main: w.main,
                owner: { pid: process.pid, start: start.slice(start.lastIndexOf(")") + 2).trim().split(/\s+/)[19],
                    boot: fs.readFileSync("/proc/sys/kernel/random/boot_id", "utf8").trim() } });
            assert.equal(fs.statSync(lease).mode & 0o777, 0o600);
            assert.equal(fs.statSync(path.dirname(lease)).mode & 0o777, 0o700);
        } finally { await w.s.close(); }
        for (const [name, publish, cause] of [
            ["create-error", w => {
                let sending;
                fsFault("writeFileSync", (write, file, ...args) => {
                    if (typeof file === "number") throw Object.assign(new Error("fixture"), { code: "EIO" });
                    return write(file, ...args);
                }, () => { sending = w.send(); });
                return sending;
            }, "EIO"],
            ["public-directory", w => {
                fs.mkdirSync(path.join(w.runtime, "forward-sessions"), { mode: 0o755 });
                fs.chmodSync(path.join(w.runtime, "forward-sessions"), 0o755);
                return w.send();
            }, "lease-directory"]
        ]) {
            const w = leaseWorld(Satellite);
            try {
                assert.deepEqual(await publish(w), { outcome: "failed", content: "fleet-forward:lease-unavailable" },
                    name + ": a lease that cannot be privately published sends nothing");
                assert.equal(w.records.length, 0, name);
                assert.deepEqual(w.leases(), [], name + ": a partial lease is removed");
                assert.deepEqual(w.logs.filter(line => line.startsWith("jarvis: satellite=lease-create ")),
                    ["jarvis: satellite=lease-create cause=" + cause], name + ": the log names the refusal");
            } finally { await w.s.close(); }
        }
    }

    // Each way a grant ends retires its lease. The router's grant ends with
    // the binding object it holds; a live session keeps its identity.
    async function grantEnds(Satellite) {
        let w = leaseWorld(Satellite);
        try {
            const selected = w.s.session(), lease = await w.grant();
            w.event({ type: "voice-mute" });
            assert.strictEqual(w.s.session(), selected, "voice mute keeps the live session and its grant binding");
            assert.equal(fs.existsSync(lease), true, "voice mute keeps the lease");
        } finally { await w.s.close(); }
        const after = {
            renamed: (now, selected) => assert.notEqual(now.id, selected.id, "another live session gets a new opaque identity"),
            rebound: (now, selected) => {
                assert.notStrictEqual(now, selected, "a new binding ends the router's grant");
                assert.equal(now.id, selected.id, "the live session keeps its identity");
            },
            none: now => assert.equal(now, null, "no live session remains")
        };
        for (const [boundary, end, expected] of [
            ["new-conversation", w => w.event({ type: "new-conversation" }), "renamed"],
            ["close", w => w.event({ type: "close" }), "none"],
            ["lease-ended", w => w.event({ type: "lease-ended" }), "none"],
            ["shutdown", w => w.s.close(), "none"],
            ["main", w => { w.main = "other:/srv/jarvis"; }, "rebound"],
            ["home", w => { w.folder = home().folder; }, "rebound"]
        ]) {
            w = leaseWorld(Satellite);
            try {
                const selected = w.s.session(), lease = await w.grant();
                await end(w);
                const now = w.s.session();
                assert.equal(fs.existsSync(lease), false, boundary + ": the package can no longer admit unsent session authority");
                assert.equal(fs.existsSync(path.dirname(lease)), false, boundary + ": retirement removes the grant's owned directory");
                after[expected](now, selected);
            } finally { await w.s.close(); }
        }
        w = leaseWorld(Satellite);
        try {
            const lease = await w.grant();
            fsFault("unlinkSync", (unlink, file) => {
                if (file === lease) throw Object.assign(new Error("fixture"), { code: "EACCES" });
                return unlink(file);
            }, () => w.event({ type: "stop" }));
            assert.deepEqual(w.fatalErrors, ["jarvis: satellite=lease-retire cause=EACCES"], "a failed retirement ends the daemon through its fatal owner");
            assert.equal(w.s.session(), null, "a failed retirement cannot authorize another send");
        } finally { await w.s.close(); }
    }

    // Stop, by key or by the stop tool, retires the grant and keeps the live
    // session; only another explicit confirmation grants again.
    async function stopRegrant(Satellite, Session = undefined, Tools = require(path.join(backend, "Tools.js"))) {
        assert.deepEqual(Tools.match("stop forwarding"), { id: "fleet.forward.stop", args: {} }, "the user's stop command needs no model");
        for (const [name, stop] of [
            ["stop key", w => w.event({ type: "stop" })],
            ["stop tool", async w => {
                await new Promise(resolve => { w.onUnread = resolve; w.unread = true; w.s.refresh(); });
                assert.equal(w.s.executor.available(), false, "an unread package withdraws sending");
                assert.equal(w.s.stopExecutor.available(), true, "local revocation stays available without package status");
                await new Promise(resolve => w.s.stopExecutor.start({ id: "fleet.forward.stop", args: {} }, resolve));
            }]
        ]) {
            const w = leaseWorld(Satellite, Session);
            try {
                const selected = w.s.session(), lease = await w.grant();
                await stop(w);
                const now = w.s.session();
                assert.equal(fs.existsSync(lease), false, name + ": the package can no longer admit unsent session authority");
                assert.equal(fs.existsSync(path.dirname(lease)), false, name + ": retirement removes the grant's owned directory");
                assert.notStrictEqual(now, selected, name + ": a new binding ends the router's grant");
                assert.equal(now.id, selected.id, name + ": Stop keeps the live session id");
            } finally { await w.s.close(); }
        }
        const w = leaseWorld(Satellite, Session);
        try {
            const lease = await w.grant();
            w.event({ type: "stop" });
            assert.deepEqual(await w.send({ authorize: () => ({ kind: "refuse", reason: "forward-session-changed" }) }),
                { outcome: "failed", content: "fleet-forward:forward-session-changed" }, "a send the router refuses reaches nothing");
            assert.equal(w.records.length, 1, "no refused send reaches the package");
            assert.deepEqual(w.leases(), [], "a refused send publishes no lease");
            assert.equal((await w.send({ scope: "request" })).outcome, "completed");
            assert.deepEqual(w.records[1], { v: 1, request: { ref: OWN.ref, at: OWN.at, text: "Original request." }, confirmation: OWN },
                "individual consent stays independent of the stopped grant and keeps the exact current record");
            const renewed = await w.grant({ ...OWN, ref: OWN.ref.replace(":3", ":4") });
            assert.equal(w.records[2].session.id, w.records[0].session.id, "explicit reconfirmation keeps the session identity");
            assert.notEqual(renewed, lease, "a new grant has a new lease path");
            assert.equal(fs.existsSync(lease), false, "reconfirmation never revives old queued records");
        } finally { await w.s.close(); }
    }

    readings(require(satelliteFile));
    console.log("case=readings passed");
    await live(require(satelliteFile));
    console.log("case=live passed");
    await startup(require(satelliteFile));
    console.log("case=startup passed");
    await handoff(require(satelliteFile));
    console.log("case=handoff passed");
    await forwardedAnswers(require(satelliteFile));
    console.log("case=forwarded-answers passed");
    for (const through of ["request", "answer"]) await receiptRecovery(require(satelliteFile), through);
    console.log("case=forward-receipt-recovery passed");
    await receiptCapacity(require(satelliteFile));
    console.log("case=forward-receipt-capacity passed");
    await leasePublication(require(satelliteFile));
    console.log("case=lease-publication passed");
    await grantEnds(require(satelliteFile));
    console.log("case=grant-ends passed");
    await stopRegrant(require(satelliteFile));
    console.log("case=stop-regrant passed");

    const sessionFile = path.join(backend, "SessionCommand.js");
    for (const [name, file, needle, replacement, check] of [
        ["answer-new-request", satelliteFile, "item.request === request && item.binding === binding",
            "item.binding === binding", forwardedAnswers],
        ["answer-failed-settlement", satelliteFile, "if (success === true) retireReceipt(id, item);",
            "if (success === true || success === false) retireReceipt(id, item);", forwardedAnswers],
        ["old-answer-package", satelliteFile, 'if (ARGUMENTS.test(result.stderr)) return "package-old";',
            'if (ARGUMENTS.test(result.stderr)) { waitRoute = route; return ""; }', forwardedAnswers],
        ["answer-receipt-close", satelliteFile, "pending.set(receiptId(issuing), issuing);\n                saveReceipts();",
            "pending.set(receiptId(issuing), issuing);", Satellite => receiptRecovery(Satellite, "answer")],
        ["answer-receipt-grace", satelliteFile, "const recoverAfter = now() + REPLACEMENT_GRACE_MS;",
            "const recoverAfter = now();", Satellite => receiptRecovery(Satellite, "answer")],
        ["answer-route-capacity", satelliteFile, " || pending.size >= STORED_RECEIPTS",
            "", receiptCapacity],
        ["caller-claim", satelliteFile, 'if (claims(call.args.text)) return failed("caller-claim");', "", live],
        ["session-lease-retirement", satelliteFile, "fs.unlinkSync(held.file.path);", "void held.file.path;", grantEnds],
        ["session-identity", satelliteFile, 'const uuid = crypto.randomUUID();', 'const uuid = "00000000-0000-4000-8000-000000000000";', grantEnds],
        ["session-lease-owner", satelliteFile, "owner = { pid: process.pid, start, boot };", 'owner = { pid: process.pid, start: "0", boot };', leasePublication],
        ["session-lease-renewal", satelliteFile, 'const grantFolder = path.join(folder, crypto.randomUUID());', 'const grantFolder = path.join(folder, selected.id.slice(SESSION_PREFIX.length));', Satellite => stopRegrant(Satellite)],
        ["session-lease-filename", satelliteFile, 'selected.id.slice(SESSION_PREFIX.length) + ".json"', '"wrong.json"', leasePublication],
        ["session-lease-partial", satelliteFile, "} catch (error) { retireLease(); throw error; }", "} catch (error) { throw error; }", leasePublication],
        ["session-lease-private", satelliteFile, "!directory.isDirectory() || directory.uid !== process.getuid() || (directory.mode & 0o077) !== 0", "false", leasePublication],
        ["session-lease-retire-error", satelliteFile, 'fatal(new Error("jarvis: satellite=lease-retire cause=" + (error.code || "ownership")));', 'log("fixture retirement ignored");', grantEnds],
        ["session-stop-unread", satelliteFile, 'available: () => !closed && voiceSession !== null && mainHost() !== "",', 'available: forwarding,', Satellite => stopRegrant(Satellite)],
        ["forward-authorize", satelliteFile, '        if (authority.kind !== "allow") return failed(authority.reason);\n', "", Satellite => stopRegrant(Satellite)],
        ["lease-refusal-code", satelliteFile, "const leaseRefusal = cause => Object.assign(new Error(cause), { code: cause });", "const leaseRefusal = cause => new Error(cause);", leasePublication],
        ["secret", satelliteFile, 'if (Redact.secret(call.args.text)) return failed("secret");', "", live],
        ["remember-line", satelliteFile, 'const remember = call.args.purpose === "remember";', "const remember = false;", live],
        ["setter-refusal", satelliteFile, "                rejected = { folder: location.folder, setting: chosen, cause };\n", "", live],
        ["startup-handoff", satelliteFile, '            if (mainHost() !== "") { choose("startup"); return; }', "", Satellite => startup(Satellite)],
        ["startup-origin", satelliteFile, 'choose("startup")', 'choose("mainHost")', Satellite => startup(Satellite, "queued startup becomes empty")],
        ["replay-loop", satelliteFile, "timer = null; refresh();", 'timer = null; choose("mainHost");', replayLoop],
        ["refusal-home", satelliteFile, " && rejected.folder === location.folder", "", handoff],
        ["home-not-set-up", satelliteFile, 'block: homeBlock() ?? "no-home"', 'block: "no-home"', live],
        ["home-choice-hands-empty", satelliteFile, '                if (field !== "mainHost" && mainHost() === "") return;\n', "", live],
        ["ssh-agent", satelliteFile, "SessionCommand.callEnvironment(environment, SSH_ENVIRONMENT)", "SessionCommand.callEnvironment(environment)", live],
        ["environment-pick", sessionFile, "for (const name of [...CALL_ENVIRONMENT, ...extra]) if (kept[name] !== undefined) picked[name] = kept[name];",
            "Object.assign(picked, kept);", live],
        ["host-mismatch", satelliteFile, ' || answer.role === "satellite" && answer.main !== host', "", readings],
        ["package-host-admission", satelliteFile, " && acceptReach(held)", "", readings],
        ["empty-startup", satelliteFile, "        const value = mainHost();\n        const location = locate();\n",
            '        const value = mainHost();\n        if (value === "") return { kind: "main" };\n        const location = locate();\n',
            Satellite => startup(Satellite, "empty field reports retained main")]
    ]) {
        await mutant(file, name, needle, replacement, check, "Satellite.js");
        controls++; console.log("control=" + name + " detected");
    }
    await qmlCopy(path.join(tree, "shell/plugins/vgs.jarvis/Session.js"), [["s.stops++;", "void s.stops;"]], Session =>
        assert.rejects(() => stopRegrant(require(satelliteFile), Session), assert.AssertionError, "Stop retirement must turn red"));
    controls++; console.log("control=session-stop-retirement detected");
    await mutant(path.join(backend, "Tools.js"), "session-stop-matcher", '"stop forwarding", "stop forwarding this session"',
        '"stop future forwarding", "stop forwarding this session"', (Satellite, folder) => stopRegrant(Satellite, undefined, require(path.join(folder, "Tools.js"))), "Satellite.js");
    controls++; console.log("control=session-stop-matcher detected");
    console.log("test-jarvis-satellite: ok controls=" + controls);
});
