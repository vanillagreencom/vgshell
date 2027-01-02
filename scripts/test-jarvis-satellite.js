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

    // What `status --main` answers for VALUE, the package's own setting
    // (`main-host --get`), "cachy:/srv/jarvis" unless a row names another;
    // every result passes the wire.
    function readings(Satellite) {
        const at = "2026-11-26T09:41:00Z";
        const satellite = { v: 1, role: "satellite", main: "cachy", reachable: true, cause: null, checked_at: at };
        const reached = { kind: "satellite", host: "cachy", reachable: true, cause: "", checkedAt: at };
        for (const [label, answer, reach, value = "cachy:/srv/jarvis"] of [
            ["reached", satellite, reached],
            ["unanswered", { ...satellite, reachable: false, cause: "main-unreachable" }, { ...reached, reachable: false, cause: "main-unreachable" }],
            ["not yet checked", { ...satellite, reachable: null, checked_at: null }, { ...reached, reachable: null, checkedAt: null }],
            ["unparsed setting", { ...satellite, main: null, reachable: null, cause: "setting-invalid", checked_at: null },
                { kind: "satellite", host: "cachy", reachable: null, cause: "setting-invalid", checkedAt: null }, "cachy"],
            ["this computer", { v: 1, role: "main" }, { kind: "main" }, ""],
            // The two reads disagree only when the setting changed between
            // them: neither answer is the role.
            ["status names this computer", { v: 1, role: "main" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["status names a main while the setting is empty", satellite, { kind: "unavailable", host: "", cause: "package-unread" }, ""],
            ["another main", { ...satellite, main: "other" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["an unread check time", { ...satellite, checked_at: "yesterday" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["session answer", { v: 1, state: "stopped", reason: "never-started" }, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            ["no answer", null, { kind: "unavailable", host: "cachy", cause: "package-unread" }],
            // watch.py role admits this DEST; forward.py status publishes it
            // unchanged. A package reply must not fault the daemon's wire.
            ["unadmittable main", { ...satellite, main: "cachy\u0007" }, { kind: "unavailable", host: "", cause: "package-unread" }, "cachy\u0007:/srv/jarvis"]
        ]) {
            assert.deepEqual(Satellite.reading(answer, value, Protocol.mainReach), reach, label);
            assert.equal(Protocol.mainReach(reach), true, label + ": the wire takes it");
        }
    }

    async function live(Satellite) {
        const h = home();
        let folder = h.folder;
        const published = [], logs = [], timers = [];
        const state = path.join(process.env.JARVIS_TEST_ROOT, "satellite-state");
        // The daemon's environment: what the package reads beside its argv,
        // and what it must never receive.
        const environment = { PATH: process.env.PATH, HOME: process.env.HOME, LANG: "C.UTF-8", XDG_STATE_HOME: state,
            SSH_AUTH_SOCK: "/run/user/1000/agent.sock", OPENAI_API_KEY: "sk-fixture", TMUX: "/scratch/tmux,1,0",
            VGSHELL_RUNNER_PID: "1", DISPLAY: ":9" };
        let isReady = true;
        const s = Satellite.create({ home: () => folder, ready: () => isReady, environment, acceptReach: Protocol.mainReach,
            runtime: path.join(process.env.JARVIS_TEST_ROOT, "forward-runtime"),
            publish: reach => published.push(reach), log: line => logs.push(line),
            clock: { set: (fn, ms) => { timers.push(ms); return {}; }, clear() {} } });
        const reads = [["main-host", "--get", "--home", h.folder], ["status", "--main", "--home", h.folder]];
        try {
            s.sync({ gen: 7, conversation: { kind: "active", purpose: "conversation" }, stops: 0 });
            s.refresh();
            await until(() => published.length === 1, "an empty package setting reads as this computer");
            assert.deepEqual(published[0], { kind: "main" });
            assert.deepEqual(h.calls().map(call => call.argv), reads, "the package's own setting, then its status");
            assert.deepEqual(timers, [], "and keeps no timer");
            assert.equal(s.main(), true, "this computer is Jarvis main");
            assert.equal(s.executor.available(), false, "Jarvis main forwards nothing");

            // The package alone holds the role: a main set in its private
            // env file, by its own setter or by hand, is the role VGS reads.
            h.state({ main: "cachy:" + h.folder });
            s.refresh();
            await until(() => published.at(-1).kind === "satellite", "the package's main is read");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "cachy", reachable: null, cause: "", checkedAt: null });
            assert.equal(s.main(), false, "a satellite is not Jarvis main");
            assert.equal(s.executor.available(), true, "a satellite offers the forward");
            assert.deepEqual(timers, [Satellite.READ_EVERY_MS], "a named main is read again on the drain's interval");

            // The package's resolved forward_confirm admits the route to
            // the role's exact destination. A mode that admits none
            // withdraws the offer, and the reading names why. Stop retires
            // only an on-mode grant, so off mode does not offer it.
            const offRoute = s.executor.forwardRoute();
            assert.deepEqual(offRoute, { home: h.folder, main: "cachy:" + h.folder, mode: "off", standing: null }, "the package default admits the route");
            for (const [confirm, want, cause] of [["on", "on", ""], [null, null, "package-old"], ["invalid", null, "forward-confirm-invalid"], ["off", "off", ""]]) {
                h.state({ main: "cachy:" + h.folder, forward_confirm: confirm });
                const read = await s.executor.readForwardRoute();
                const label = "forward_confirm " + confirm + ": ";
                assert.equal(read?.mode ?? null, want, label + "the admitted mode");
                assert.deepEqual(s.executor.forwardRoute(), read, label + "the current route is the one read");
                assert.equal(s.executor.available(), want !== null, label + "the forward is offered only under an admitted mode");
                assert.equal(s.stopExecutor.available(), want !== "off", label + "Stop is offered unless the mode is off");
                assert.deepEqual([published.at(-1).kind, published.at(-1).cause], ["satellite", cause], label + "the role stands and the reading names the cause");
            }
            // A home Setup has not finished offers no forward, so its
            // reading names no consent cause.
            isReady = false;
            h.state({ main: "cachy:" + h.folder, forward_confirm: null });
            await s.executor.readForwardRoute();
            assert.deepEqual([published.at(-1).kind, published.at(-1).cause], ["satellite", ""], "a home Setup has not finished names no consent cause");
            assert.equal(s.executor.available(), false, "a home Setup has not finished offers no forward");
            // The shell's own read while the daemon is stopped judges the
            // home as the daemon does: this fixture home is not set up.
            const once = await Satellite.readOnce({ setting: h.folder, environment, acceptReach: Protocol.mainReach, log: line => logs.push(line) });
            assert.deepEqual([once.kind, once.cause], ["satellite", ""], "the standalone read names no consent cause for a home Setup has not finished");
            isReady = true;
            h.state({ main: "cachy:" + h.folder });
            await s.executor.readForwardRoute();
            // A refresh issued while a route read is open replaces that
            // read, which then answers with the newer read's route.
            const replaced = s.executor.readForwardRoute();
            s.refresh();
            assert.deepEqual(await replaced, offRoute, "a replaced route read answers with the read that replaced it");
            h.state({ main: "other:" + h.folder });
            assert.equal((await s.executor.readForwardRoute()).main, "other:" + h.folder, "another main is another route");
            h.state({ main: "cachy:" + h.folder });
            await s.executor.readForwardRoute();

            h.state({ main: "cachy:" + h.folder, reachable: false, checked_at: "2026-11-26T09:41:00Z" });
            s.refresh();
            await until(() => published.at(-1).reachable === false, "an unanswered main reads again");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable", checkedAt: "2026-11-26T09:41:00Z" });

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
            // Off mode hands the request with no confirmation, which the
            // package's judge accepts only while its setting is off.
            assert.equal((await new Promise(resolve => s.executor.start({ id: "fleet.forward", args: { text: "Off-mode request." } },
                resolve, () => ({ kind: "allow" }), undefined, { request: { ref: confirmed.ref, at: confirmed.at } }))).outcome, "completed");
            assert.deepEqual(forwards().at(-1).record, { v: 1, request: { ref: confirmed.ref, at: confirmed.at, text: "Off-mode request." } },
                "an off-mode record carries its request alone");
            fs.writeFileSync(checked, JSON.stringify(forwards().at(-1).record));
            const offJudged = cp.spawnSync("python3", ["-c", "import sys; sys.path.insert(0, sys.argv[1]); import forward; forward.checked_record(sys.argv[2], False)",
                packageLib, checked], { encoding: "utf8", env: { PATH: process.env.PATH, LANG: "C.UTF-8" } });
            assert.equal(offJudged.status, 0, "the current package accepts an off-mode record: " + offJudged.stderr);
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

            // A value the package's role rule parses as no host still makes
            // a satellite (.agents/skills/jarvis/references/agent-reach.md § Main and satellites), which
            // forwards nothing.
            const premise = cp.spawnSync("python3", ["-c", "import sys; sys.path.insert(0, sys.argv[1]); import watch; print(watch.role({'JARVIS_MAIN_HOST': sys.argv[2]}).kind)",
                packageLib, "not a host"], { encoding: "utf8", env: { PATH: process.env.PATH, LANG: "C.UTF-8" } });
            assert.equal(premise.stdout.trim(), "invalid", "the package's role rule refuses the value: " + premise.stderr);
            h.state({ main: "not a host" });
            s.refresh();
            await until(() => published.at(-1).cause === "setting-invalid", "the package's unparsed setting is read");
            assert.deepEqual(published.at(-1), { kind: "satellite", host: "not a host", reachable: null, cause: "setting-invalid", checkedAt: null });
            assert.equal(s.executor.available(), false, "an unparsed setting offers no forward");

            // A setting the package cannot read is a package that did not
            // answer as expected, which VGS cannot repair.
            h.state({ main: "cachy:" + h.folder, setter: "unreadable" });
            s.refresh();
            await until(() => published.at(-1).cause === "package-unread", "an unreadable setting reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "", cause: "package-unread" });
            assert.ok(logs.includes("jarvis: satellite=main-host cause=exit-2"), logs.join("\n"));
            assert.equal(s.executor.available(), false, "an unread package offers no forward");

            // A package before the satellite contract refuses its verbs.
            h.state({ package: "old" });
            s.refresh();
            await until(() => published.at(-1).cause === "package-old", "an older package reads again");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "", cause: "package-old" });
            assert.deepEqual(await forward("Old."), { outcome: "failed", content: "fleet-forward:package-old" });
            assert.deepEqual(h.calls().filter(call => call.argv[0] === "main-host" && call.argv[1] !== "--get"), [],
                "VGS never writes the package's setting");

            // The home's session command as SessionCommand.place finds it:
            // a home kendex never installed the package in has none, so it
            // holds no role.
            h.remove();
            const calls = h.calls().length;
            s.refresh();
            await until(() => published.at(-1).cause === "not-set-up", "a home without the package names its block");
            assert.deepEqual(await forward("Nowhere."), { outcome: "failed", content: "fleet-forward:not-set-up" });
            assert.equal(h.calls().length, calls, "nothing runs in a home without the command");

            folder = null;
            s.refresh();
            await until(() => published.at(-1).cause === "no-home", "no home reads unavailable");
            // A chosen folder Setup has yet to set up names Setup's block,
            // never no-home, and runs nothing (D126), as session-control
            // places it.
            folder = fs.mkdtempSync(path.join(process.env.HOME, "satellite-unset-"));
            s.refresh();
            await until(() => published.at(-1).cause === "not-set-up", "a chosen home Setup has yet to set up names its block");
            assert.deepEqual(published.at(-1), { kind: "unavailable", host: "", cause: "not-set-up" });
            assert.equal(h.calls().length, calls, "nothing runs for a home that is not set up");
            folder = null;
            s.refresh();
            await until(() => published.at(-1).cause === "no-home", "no folder chosen reads no-home again");
        } finally { await s.close(); }
    }

    async function forwardedAnswers(Satellite) {
        const h = home(), main = "main:" + h.folder;
        const key = digit => "forward-" + digit.repeat(64);
        const notices = [], visible = [], logs = [], watchEnded = [];
        let selected = main, timer = null, acknowledge = true;
        let waiter = "current", reach = null;
        const live = { gen: 7, conversation: { kind: "active", purpose: "conversation" }, stops: 0 };
        const marks = new Map(), waitMarks = new Map();
        const waits = {}, replies = [{ key: key("f"), request: "other", answer: "other", text: "x".repeat(24000) }];
        const ledger = path.join(h.folder, "receipts.json");
        const read = () => fs.existsSync(ledger) ? JSON.parse(fs.readFileSync(ledger, "utf8")) : [];
        // On mode, as most records this world sends cite a confirmation.
        function snapshot(forward) { h.state({ main: selected, reachable: true, waits, answers: replies, forward, waiter, forward_confirm: "on" }); }
        const start = () => Satellite.create({ home: () => h.folder, acceptReach: Protocol.mainReach,
            runtime: path.join(process.env.JARVIS_TEST_ROOT, "answer-runtime"),
            environment: { PATH: process.env.PATH, HOME: process.env.HOME, SSH_AUTH_SOCK: "/scratch/unused-agent.sock" },
            publish(value) { reach = value; }, log: line => logs.push(line), waiting: (gen, active) => visible.push([gen, active]),
            receipts: { read, write: rows => fs.writeFileSync(ledger, JSON.stringify(rows)) },
            answer(item, gen, id, current, settle) {
                marks.set(id, item.screen_only);
                notices.push([item.content, item.labels, gen, id, current()]);
                if (acknowledge !== null) settle(acknowledge);
            },
            run: async (file, argv, options) => {
                const result = await require(path.join(backend, "Child.js")).run(file, argv, options);
                if (argv.includes("forward-wait")) watchEnded.push([argv[argv.indexOf("--key") + 1], result.kind, result.reason]);
                const mark = waitMarks.get(argv[argv.indexOf("--key") + 1]);
                if (argv.includes("forward-wait") && result.code === 0 && mark !== undefined)
                    return { ...result, stdout: JSON.stringify({ ...JSON.parse(result.stdout), screen_only: mark }) };
                return result;
            },
            clock: { set(fn, ms) { return timer = { fn, ms }; }, clear() { timer = null; } } });
        let s = start();
        const callsFor = digit => h.calls().filter(call => call.argv[0] === "forward-wait" && call.argv.includes(key(digit)));

        // An off-mode forward (the package default) arrives with its
        // request alone: no confirmation and no session binding.
        function send(digit, off) {
            const at = "2026-11-19T01:00:00.000Z";
            return new Promise(resolve => s.executor.start({ args: { text: "Fixture request." } }, resolve,
                () => ({ kind: "allow" }), undefined, off ? { request: { ref: digit, at } } : { request: { ref: digit, at },
                    confirmation: { ref: digit, at, method: "physical" }, session: s.session() }));
        }

        async function issue(digit, exit = 0, off = false) {
            waits[key(digit)] = null;
            snapshot({ key: key(digit), exit });
            const result = await send(digit, off);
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
            await issue("1", 0, true);
            await issue("2", 75);
            waitMarks.set(key("1"), true);
            assert.deepEqual(visible, [[7, true]], "two pending requests share a waiting line");
            await ready("2", true);
            assert.equal(marks.get(key("2")), undefined);
            assert.deepEqual(visible, [[7, true]], "one delivered answer leaves the other wait visible");
            await ready("1", true);
            assert.equal(marks.get(key("1")), true, "a wait alone can protect the answer");
            assert.deepEqual(visible, [[7, true], [7, false]], "the final answer clears the wait");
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
            s.refresh();
            await until(() => timer !== null, "a different route reaches its own package");
            assert.equal(callsFor("6").length, 1, "another route cannot read the old receipt");
            selected = main;
            snapshot();
            s.sync(live);
            s.refresh();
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

            await issue("a");
            const marked = { key: key("a"), request: "a", answer: "answer-a", text: "Private detail.", screen_only: true };
            replies.push(marked);
            waits[marked.key] = { exit: 0, state: "answered", answer: marked.answer };
            snapshot();
            await until(() => marks.has(marked.key), "the snapshot marks the answer");
            assert.equal(marks.get(marked.key), true);

            await issue("b");
            const malformed = { key: key("b"), request: "b", answer: "answer-b", text: "Private detail.", screen_only: false };
            replies.push(malformed);
            waits[malformed.key] = { exit: 0, state: "answered", answer: malformed.answer };
            waitMarks.set(malformed.key, false);
            snapshot();
            await until(() => logs.includes("jarvis: satellite=forward-wait cause=unread"), "a malformed wait is rejected");
            assert.equal(marks.has(malformed.key), false);
            waitMarks.set(malformed.key, true);
            s.refresh();
            await until(() => logs.includes("jarvis: satellite=answer cause=unread"), "a malformed snapshot is rejected");
            assert.equal(marks.has(malformed.key), false);
            waitMarks.delete(malformed.key);
            delete malformed.screen_only;
            snapshot();
            s.refresh();
            await until(() => marks.has(malformed.key), "a valid re-read recovers the answer");
            assert.equal(marks.get(malformed.key), true, "a true mark survives an unmarked re-read");

            // A package already able to forward can lack the newer read.
            // Probe the changed route before any request leaves the host.
            selected = "old:" + h.folder;
            waiter = "absent";
            snapshot();
            s.refresh();
            await until(() => reach.host === "old", "the package without the wait verb is reported");
            assert.deepEqual(reach, { kind: "satellite", host: "old", reachable: true, cause: "", checkedAt: null });
            assert.equal(s.main(), false, "the missing wait verb cannot make a satellite the main");
            assert.equal(s.stopExecutor.available(), true, "a satellite can still revoke a sending grant");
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
        let ledger = [], timer = null, at = 0, childResult, folder = h.folder;
        const notices = [];
        const child = require(path.join(backend, "Child.js"));
        const start = () => Satellite.create({ home: () => folder, acceptReach: Protocol.mainReach,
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

            at += timer.ms;
            if (through === "answer") {
                const otherHome = home();
                otherHome.state(accepted);
                h.state({ ...accepted, main: "fixture:/another-main-home" });
                // The same answer in another local home or under the same
                // host at another remote path cannot claim this receipt.
                for (const [label, selection] of [["another local home", otherHome.folder], ["another remote home", h.folder]]) {
                    folder = selection;
                    replacement.refresh();
                    await until(() => timer !== null, label + ": the package's role is read");
                    assert.deepEqual(ledger, [reservation, unaccepted], label + ": the original route keeps both receipts");
                    assert.deepEqual(notices, [], label + ": the answer is not delivered");
                }
                h.state({ ...accepted, requests: null, answers: [] });
                replacement.refresh();
                await until(() => timer?.ms === Satellite.READ_EVERY_MS, "a partial package reading has ended");
                assert.deepEqual(ledger, [reservation, unaccepted], "a partial status cannot retire references");
                h.state({ ...accepted, requests: [{ key: "forward-" + "e".repeat(64), request: ref, state: "read" }] });
                replacement.refresh();
                await until(() => timer !== null, "a complete ambiguous package reading has ended");
                assert.deepEqual(ledger, [reservation], "an ambiguous reference does not bind an arbitrary key");
                assert.deepEqual(notices, []);
            }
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
        const s = Satellite.create({ home: () => h.folder, acceptReach: Protocol.mainReach,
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
            s.refresh();
            await until(() => seen.length === 1, "returning to the original route still delivers its answer");
            assert.deepEqual(seen, [["Original answer.", original.key]]);
            assert.deepEqual(ledger, [...initial.slice(1), newest], "only completing the original answer releases its slot");
            assert.ok(timer === null || timer.ms === Satellite.READ_EVERY_MS);
        } finally { await s.close(); }
    }

    // One live conversation on the real reducer with its lease runtime. The
    // fake package records producer bytes only; KEN-4953 owns the consumer.
    const OWN = Object.freeze({ ref: "vgs-audit:2026-11-03T08:10:36.642Z#7:3", at: "2026-11-03T08:10:36.642Z", method: "physical" });
    const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
    function leaseWorld(Satellite, Session = load(path.join(tree, "shell/plugins/vgs.jarvis/Session.js"))) {
        const w = { runtime: fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "forward-lease-")), folder: home().folder,
            main: "cachy:/srv/jarvis", confirm: "on", records: [], logs: [], fatalErrors: [], unread: false, onUnread() {}, published: [], statusReads: 0 };
        let state = Session.initial(), at = 0;
        w.s = Satellite.create({ home: () => w.folder, runtime: w.runtime,
            environment: { HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
            publish: reach => { w.published.push(reach); if (w.unread && reach.kind === "unavailable") w.onUnread(); },
            log: line => w.logs.push(line), fatal: error => w.fatalErrors.push(error.message),
            clock: { set() { return {}; }, clear() {} }, place: value => ({ folder: value, command: "/fixture/session" }),
            run: async (_command, argv) => {
                if (argv.includes("--record")) w.records.push(JSON.parse(fs.readFileSync(argv[argv.indexOf("--record") + 1], "utf8")));
                if (argv.includes("main-host")) return { kind: "exited", code: 0, stdout: JSON.stringify({ JARVIS_MAIN_HOST: w.main }), stderr: "" };
                w.statusReads++;
                if (w.unread && argv.includes("status")) return { kind: "exited", code: 1, stdout: "", stderr: "" };
                return { kind: "exited", code: 0, stdout: JSON.stringify({ v: 1, role: "satellite", main: w.main.split(":")[0], reachable: true,
                    cause: null, checked_at: null, forward_confirm: w.confirm }), stderr: "" };
            } });
        // The package's role, read as the daemon reads it at a hello: the
        // status read has answered and its reading is taken, published or,
        // unchanged, not.
        w.read = async () => {
            const before = w.statusReads;
            w.s.refresh();
            await until(() => w.statusReads > before, "the role reads");
            await new Promise(resolve => setImmediate(resolve));
        };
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
        w.ready = w.read().then(() => {
            w.event({ type: "snapshot", locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
            w.event({ type: "say", text: "Fixture conversation." });
        });
        return w;
    }

    // A session grant publishes one private lease for its record, or sends nothing.
    async function leasePublication(Satellite) {
        const w = leaseWorld(Satellite);
        await w.ready;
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
            await w.ready;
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
        await w.ready;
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
            ["main", async w => { w.main = "other:/srv/jarvis"; await w.read(); }, "rebound"],
            ["home", async w => { w.folder = home().folder; await w.read(); }, "rebound"],
            // Stop is not offered outside on mode, so leaving it retires the
            // grant, and a return to on needs a new confirmation.
            ["confirm-off", async w => { w.confirm = "off"; await w.read(); }, "rebound"]
        ]) {
            w = leaseWorld(Satellite);
            await w.ready;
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
        await w.ready;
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
            await w.ready;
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
        await w.ready;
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

    // A read that does not answer, on Jarvis main as on a satellite, is
    // read again on the drain's interval until it answers, and a later one
    // keeps the role the package confirmed: Jarvis main keeps its memory
    // writes and fleet.request (jarvisd's main()).
    async function roleRetry(Satellite) {
        const h = home();
        const published = [], pending = [];
        h.state({ setter: "unreadable" });
        const s = Satellite.create({ home: () => h.folder, environment: { PATH: process.env.PATH, HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
            publish: reach => published.push(reach), log() {}, clock: { set: fn => { pending.push(fn); return fn; }, clear() {} } });
        try {
            s.refresh();
            await until(() => published.length === 1, "a first read that does not answer is published");
            assert.deepEqual(published[0], { kind: "unavailable", host: "", cause: "package-unread" });
            assert.equal(s.main(), false, "no role is confirmed yet");
            assert.equal(pending.length, 1, "a first read that does not answer is read again on the drain's interval");
            h.state({});
            pending.shift()();
            await until(() => published.length === 2, "the read again answers");
            assert.deepEqual(published[1], { kind: "main" });
            assert.deepEqual([s.main(), pending.length], [true, 0], "a confirmed main needs no timer");
            h.state({ setter: "unreadable" });
            s.refresh();
            await until(() => published.length === 3, "a later read that does not answer is published");
            assert.equal(s.main(), true, "a later read that does not answer keeps the confirmed main");
            assert.equal(pending.length, 1, "and is read again on the drain's interval");
        } finally { await s.close(); }
    }

    // A package before main-host still holds a satellite's role, which its
    // status --main names: only a package that refuses that verb too reads
    // package-old, which SetupGate.role reads as Jarvis main.
    async function oldPackage(Satellite) {
        for (const [label, state, want] of [
            ["a satellite before main-host", { setter: "absent", main: "cachy:/srv/jarvis", reachable: true, checked_at: "2026-11-26T09:41:00Z" },
                { kind: "satellite", host: "cachy", reachable: true, cause: "", checkedAt: "2026-11-26T09:41:00Z" }],
            ["Jarvis main before main-host", { setter: "absent" }, { kind: "main" }],
            ["a package before the satellite contract", { package: "old" }, { kind: "unavailable", host: "", cause: "package-old" }]]) {
            const h = home();
            h.state(state);
            const published = [];
            const s = Satellite.create({ home: () => h.folder, environment: { PATH: process.env.PATH, HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
                publish: reach => published.push(reach), log() {}, clock: { set: () => null, clear() {} } });
            try {
                s.refresh();
                await until(() => published.length === 1, label + ": read");
                assert.deepEqual(published[0], want, label);
                assert.equal(s.main(), want.kind === "main", label + ": Jarvis main only where the status says so");
            } finally { await s.close(); }
        }
    }

    // The daemon hands the Home folder setting as the user wrote it, a
    // `~/` path among them: the role a read confirms for the placed folder
    // is this setting's, so Jarvis main keeps memory writes and
    // fleet.request, and a satellite forwards.
    async function tildeSetting(Satellite) {
        for (const [label, state, isMain] of [["Jarvis main", {}, true], ["a satellite", { main: "cachy:/srv/jarvis", reachable: true }, false]]) {
            const h = home();
            h.state(state);
            const setting = "~/" + path.relative(process.env.HOME, h.folder);
            const published = [];
            const s = Satellite.create({ home: () => setting, environment: { PATH: process.env.PATH, HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
                publish: reach => published.push(reach), log() {}, clock: { set: () => null, clear() {} } });
            try {
                s.refresh();
                await until(() => published.length === 1, label + ": read");
                assert.equal(s.main(), isMain, label + ": main() for a ~/ setting");
                assert.equal(s.executor.available(), !isMain, label + ": the forward for a ~/ setting");
            } finally { await s.close(); }
        }
    }

    // The shell drops its reading on selection change. Returning to a home
    // needs a new reply even if the other home's package never answered.
    async function homePublication(Satellite) {
        const main = path.join(process.env.HOME, "fixture-main");
        const remote = path.join(process.env.HOME, "fixture-satellite");
        const started = Promise.withResolvers(), held = Promise.withResolvers();
        const published = [];
        let setting = main;
        const reply = answer => ({ kind: "exited", code: 0, stdout: JSON.stringify(answer), stderr: "" });
        const s = Satellite.create({ home: () => setting, environment: { HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
            publish: (reach, home) => published.push([home, reach]), log() {},
            place: folder => ({ folder, command: "/fixture/session" }),
            run: async (_file, argv, { cwd }) => {
                if (argv.includes("main-host")) return reply({ JARVIS_MAIN_HOST: cwd === main ? "" : "cachy:/srv/jarvis" });
                if (cwd === main) return reply({ v: 1, role: "main" });
                started.resolve();
                return held.promise;
            } });
        const flush = () => new Promise(resolve => setImmediate(resolve));
        const mainReply = [main, { kind: "main" }];
        try {
            s.refresh();
            await flush();
            assert.deepEqual(published, [mainReply]);
            setting = remote;
            s.refresh();
            await started.promise;
            assert.deepEqual(published, [mainReply], "an unfinished read cannot report a role for the selection");
            setting = main;
            s.refresh();
            await flush();
            assert.deepEqual(published, [mainReply, mainReply], "after a cancelled selection the shell gets a new reply");
            held.resolve(reply({ v: 1, role: "satellite", main: "cachy", reachable: true }));
            await flush();
            assert.deepEqual(published, [mainReply, mainReply], "the old home's late result stays unpublished");
            s.refresh();
            await flush();
            assert.deepEqual(published, [mainReply, mainReply], "an unchanged selection keeps one reading");
        } finally {
            held.resolve(reply({ v: 1, role: "main" }));
            await s.close();
        }
    }

    // The installed package's own forward, minus its SSH: the real
    // Forwarder with every host call finding the main unreachable, so a
    // forward it accepts stays queued. ARGS: {lib, home, main, state,
    // action: "forward" with record, or "drain"}. It prints the answer and
    // the outbox entries, or the refusal's key.
    const PACKAGE_FORWARD = `
import json, sys
from pathlib import Path
args = json.loads(sys.argv[1])
sys.path.insert(0, args["lib"])
import forward, watch
# Each drain pass is the watch loop's next one, past its retry interval.
watch.FORWARD_EVERY_SECS = 0
f = object.__new__(forward.Forwarder)
# jarvis-session resolves --home as forward.py main does.
f.home = str(Path(args["home"]).resolve(strict=True))
f.destination, f.forward_confirm, f.reach, f.deadline = args["main"], "on", None, float("inf")
f.spoken_approval, f.main_spoken = "off", False
f.settings = {"JARVIS_MAIN_HOST": args["main"], "JARVIS_FORWARD_CONFIRM": "on"}
f.role = watch.role(f.settings)
f.outbox = forward.Outbox(f.home, Path(args["state"]))
f.host = lambda script, call, data=None: (forward.UNREACHABLE, "fixture")
try:
    answer = f.forward(args["record"]) if args["action"] == "forward" else f.send()
    print(json.dumps({"answer": answer, "entries": f.outbox.read()["entries"]}))
except forward.Refusal as refusal:
    print(json.dumps({"refused": refusal.args[0]}))
`;

    // A route takes a standing scope only from a package whose forward and
    // drain both report standing support in on mode, with the home resolved
    // as the package resolves it. A grant saved from it passes the
    // package's own checks; a standing record cites it until its row is
    // removed or the main changes, and sends nothing an operation needs.
    async function standingConsent(Satellite) {
        const Policy = require(path.join(backend, "Policy.js"));
        const real = fs.mkdtempSync(path.join(process.env.HOME, "standing-home-"));
        const linked = path.join(process.env.HOME, "standing-link-" + crypto.randomUUID());
        fs.symlinkSync(real, linked);
        const main = "cachy:/srv/jarvis";
        const config = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "standing-config-"));
        const state = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "standing-state-"));
        const records = [];
        let support, mode, allowed = [];
        const reply = answer => ({ kind: "exited", code: 0, stdout: JSON.stringify(answer), stderr: "" });
        const s = Satellite.create({ home: () => linked, saved: scope => Policy.standingForward(scope, allowed), environment: { HOME: process.env.HOME }, acceptReach: Protocol.mainReach,
            publish() {}, log() {}, clock: { set() { return {}; }, clear() {} },
            place: folder => ({ folder, command: "/fixture/session" }),
            run: async (_file, argv) => {
                if (argv.includes("main-host")) return reply({ JARVIS_MAIN_HOST: main });
                if (argv.includes("--record")) {
                    records.push(JSON.parse(fs.readFileSync(argv[argv.indexOf("--record") + 1], "utf8")));
                    return reply({ v: 1, request: records.at(-1).request.ref, key: "forward-" + "0".repeat(64), state: "delivered", forwarded: "1", cause: null });
                }
                return reply({ v: 1, role: "satellite", main: "cachy", reachable: true, cause: null, checked_at: null,
                    forward_confirm: mode, ...(support === undefined ? {} : { standing: support }) });
            } });
        const scope = { home: fs.realpathSync(real), main };
        const both = { forward: true, drain: true };
        let route;
        try {
            for (const [label, value, readMode, want] of [
                ["a package before the field", undefined, "on", null],
                ["a drain that has not collected", { forward: true, drain: null }, "on", null],
                ["an older drain", { forward: true, drain: false }, "on", null],
                ["a forward that takes none", { forward: false, drain: true }, "on", null],
                ["an unread field", true, "on", null],
                ["off mode, where the package refuses a standing record", both, "off", null],
                ["both take one", both, "on", scope]
            ]) {
                [support, mode] = [value, readMode];
                route = await s.executor.readForwardRoute();
                assert.deepEqual(route, { home: linked, main, mode: readMode, standing: want }, "standing scope: " + label);
            }
            const call = { id: "fleet.forward", args: { text: "Rebase the lanes." } };
            const key = Policy.decide(call, { profile: "standard", locked: false, taint: { kind: "clean" },
                forwardMode: route.mode, forwardScope: route.standing }).grant;
            // Save: the daemon's audited Yes reaches the shell, which keeps
            // the row grantList admits in the user shell.json.
            const own = { ref: "vgs-audit:2026-11-30T08:10:36.642Z#7:3", at: "2026-11-30T08:10:36.642Z", method: "voice" };
            const allow = Protocol.accept(JSON.stringify({ v: 1, type: "allow", gen: 7, revision: "a".repeat(64), grant: key,
                label: "Send any request to your main computer, " + main, confirmation: own }), "daemon");
            const settings = path.join(config, "vgshell/shell.json");
            fs.mkdirSync(path.dirname(settings), { recursive: true });
            const saveRows = rows => fs.writeFileSync(settings, JSON.stringify({ version: 1,
                plugins: [{ id: "vgs.jarvis", alwaysAllow: Protocol.grantList(rows) }] }));
            saveRows([{ grant: allow.grant, label: allow.label, confirmation: allow.confirmation }]);
            // Reuse: the router's standing consent, through the executor.
            const standing = { ...own, scope: "standing", setting: "vgs.jarvis.alwaysAllow", key };
            const request = { ref: "vgs-audit:2026-11-30T09:00:00.000Z#8:1", at: "2026-11-30T09:00:00.000Z" };
            assert.equal((await new Promise(resolve => s.executor.start(call, resolve, () => ({ kind: "allow" }), undefined,
                { request, confirmation: standing, session: null }))).outcome, "completed");
            assert.deepEqual(records.at(-1), { v: 1, request: { ...request, text: call.args.text }, confirmation: standing },
                "a standing record cites the saved confirmation and names no session, caller or operation");
            const recordFile = path.join(state, "record.json");
            fs.writeFileSync(recordFile, JSON.stringify(records.at(-1)));
            const packageRun = (action, destination = main) => {
                const run = cp.spawnSync("python3", ["-I", "-c", PACKAGE_FORWARD, JSON.stringify({ lib: packageLib, home: linked,
                    main: destination, state, action, record: recordFile })], { encoding: "utf8",
                    // The package runs system tools such as date (watch.py epoch).
                    env: { PATH: "/usr/bin:/bin", LANG: "C.UTF-8", HOME: process.env.HOME, XDG_CONFIG_HOME: config } });
                assert.equal(run.status, 0, "the package driver runs: " + run.stderr);
                return JSON.parse(run.stdout);
            };
            const sent = packageRun("forward");
            assert.equal(sent.answer?.state, "queued", "the package accepts the standing record: " + JSON.stringify(sent));
            const entry = sent.entries.find(item => item.request === request.ref);
            assert.equal(entry.text.split("\n")[0], "forwarded-confirmation: caller=unproved",
                "the main reads a sent request whose caller is unproved, approving no operation");
            assert.deepEqual(packageRun("forward", "other:/srv/jarvis"), { refused: "stop" }, "another main does not take the grant");
            // Removal: the next drain pass closes the queued forward, and a
            // new forward under the removed grant is refused.
            saveRows([]);
            const drained = packageRun("drain");
            assert.deepEqual(drained.entries.find(item => item.request === request.ref).cause, "stop", "removing the row stops a queued retry");
            fs.rmSync(path.join(state, "forward.json"));
            assert.deepEqual(packageRun("forward"), { refused: "stop" }, "a removed grant sends nothing");
            // Stop forwarding names what it ended, and a saved key it left:
            // the result the brain receives and speaks.
            const stop = () => new Promise(resolve => s.stopExecutor.start({ id: "fleet.forward.stop", args: {} }, resolve));
            const ended = "Completed: the forwarding permission for this conversation ended.";
            assert.deepEqual(await stop(), { outcome: "completed", content: ended }, "with no saved key, Stop names the conversation's permission");
            allowed = [key];
            assert.deepEqual(await stop(), { outcome: "completed", content: ended
                + " Always allow is still saved for Jarvis main, so requests still go there without a question. Remove it under Always allowed in Jarvis settings." },
                "with a saved key, Stop says it stays and where to remove it");
        } finally { await s.close(); }
    }

    // While the daemon does not run, the service reads the role once
    // through this owner's own read, by its command line: one JSON line.
    function readAlone() {
        const h = home();
        const once = setting => {
            const run = cp.spawnSync(process.execPath, [satelliteFile, "--tree", tree, "read", setting],
                { encoding: "utf8", timeout: 20000, env: { PATH: process.env.PATH, HOME: process.env.HOME, LANG: "C.UTF-8" } });
            assert.equal(run.status, 0, "the one-shot read answers: " + run.stderr);
            assert.match(run.stdout, /^\{[^\n]*\}\n$/, "the one-shot read prints its reading as one JSON line");
            return JSON.parse(run.stdout);
        };
        h.state({});
        assert.deepEqual(once(h.folder), { kind: "main" }, "a package that names no main reads as Jarvis main");
        h.state({ main: "cachy:" + h.folder, reachable: true, checked_at: "2026-11-26T09:41:00Z" });
        assert.deepEqual(once(h.folder), { kind: "satellite", host: "cachy", reachable: true, cause: "", checkedAt: "2026-11-26T09:41:00Z" },
            "a package that names a main reads as its satellite");
        assert.deepEqual(once(""), { kind: "unavailable", host: "", cause: "no-home" }, "no home holds no role");
    }

    async function spokenApproval(Satellite, edge = "yes") {
        const folder = fs.mkdtempSync(path.join(process.env.HOME, "spoken-"));
        const key = "forward-" + "a".repeat(64), ref = "vgs-audit:2026-11-06T19:30:00.000Z#7:1";
        const text = "Pay €19.50 to Café des Arts?";
        const digest = crypto.createHash("sha256").update(text).digest("hex");
        const clock = Date.parse("2026-11-06T19:30:00Z");
        const ask = { id: "ask-1", kind: "ask", from: "overseer", to: "owner", reserved: true, ask_type: "decision",
            options: ["yes", "no"], delivery_id: "spoken-ask-0123456789ab", wait: 5, ref: "directive-1",
            re_delivery_id: key, at: "2026-11-06T19:30:00Z", deadline: "2026-11-06T19:35:00Z", text };
        const judged = cp.spawnSync("python3", ["-I", "-B", "-c",
            "import sys, json; sys.path.insert(0, sys.argv[1]); import forward; print(json.dumps(forward.spoken_question(json.load(sys.stdin), int(sys.argv[2]))))",
            packageLib, String(clock / 1000)], { input: JSON.stringify(ask), encoding: "utf8",
            env: { PATH: process.env.PATH, LANG: "C.UTF-8" } });
        assert.equal(judged.status, 0, judged.stderr);
        const question = JSON.parse(judged.stdout);
        assert.deepEqual(question, { id: ask.id, text, digest, expires_at: ask.deadline });
        let utc = clock, statusReads = 0, live = true, watcher;
        const offers = [], records = [], delivered = [], cursors = [], withdrawals = [];
        const row = { key, request: ref, state: "read", question: null, cause: null, forwarded: ask.ref,
            queued_at: ask.at, delivered_at: ask.at, attempts: 1 };
        const status = { v: 1, role: "satellite", main: "main", reachable: true, cause: null, forward_confirm: "off",
            standing: { forward: true, drain: true }, last_answer: null,
            checked_at: "2026-11-06T19:30:00Z", spoken_approval: "off", requests: [row], answers: [] };
        const value = (data, code = 0) => ({ kind: "exited", code, stdout: JSON.stringify(data), stderr: "" });
        const session = Satellite.create({ home: () => folder, environment: { HOME: process.env.HOME },
            place: () => ({ folder, command: "/fixture/session" }), acceptReach: Protocol.mainReach,
            publish() {}, log() {}, answer(item, gen, id, current, settle) { delivered.push(item); settle(true); },
            clock: { set() {}, clear() {} }, utc: () => utc,
            async run(file, argv, options) {
                const arg = name => argv[argv.indexOf(name) + 1];
                if (argv[4] === "main-host") return value({ JARVIS_MAIN_HOST: "main:/fixture" });
                if (argv[4] === "status") {
                    statusReads++;
                    return value(status, edge === "failed" && offers.length ? 1 : 0);
                }
                if (argv[4] === "forward") return value({ v: 1, key, request: ref, state: "delivered", forwarded: ask.ref, cause: null });
                if (argv[4] === "forward-answer") {
                    const file = arg("--record");
                    assert.equal(fs.statSync(file).mode & 0o777, 0o600);
                    const record = JSON.parse(fs.readFileSync(file, "utf8"));
                    const checked = cp.spawnSync("python3", ["-I", "-B", "-c",
                        "import sys, json; sys.path.insert(0, sys.argv[1]); import forward; print(json.dumps(forward.checked_answer(sys.argv[2])))",
                        packageLib, file], { env: { PATH: process.env.PATH, LANG: "C.UTF-8" }, encoding: "utf8" });
                    records.push({ file, record, checked });
                    if (edge === "refused") return { kind: "exited", code: 2, stdout: "",
                        stderr: "jarvis-session: forward-answer=refused cause=question-answered\n" };
                    if (edge === "uncertain") return value({ v: 1, key, question: record.question,
                        answer: record.answer, state: "unconfirmed", cause: "send-failed" }, 75);
                    return value({ v: 1, key, question: record.question, answer: record.answer,
                        state: "accepted", envelope: "answer-1" });
                }
                assert.equal(argv[4], "forward-wait");
                if (arg("--key") !== key) return { ...value({}, 2), stderr: "jarvis-session: forward-wait=refused cause=key-unknown" };
                cursors.push(argv.includes("--question") ? arg("--question") : null);
                return new Promise(resolve => {
                    watcher = data => resolve(value({ v: 1, key, cause: null, answer: null, ...data }));
                    options.signal.addEventListener("abort", () => resolve({ kind: "stopped", reason: "cancelled" }), { once: true });
                });
            } });
        try {
            session.sync({ gen: 7, stops: 0, conversation: { kind: "active", purpose: "conversation" } });
            await session.refresh();
            await new Promise(resolve => session.executor.start({ args: { text: "Fixture." } }, resolve,
                () => ({ kind: "allow" }), undefined, { request: { ref }, issue: { current: () => live,
                    offer(...args) {
                        offers.push(args);
                        return edge === "busy" ? false : () => withdrawals.push(delivered.length);
                    } } }));
            await until(() => cursors.length === 1, "off wait");
            assert.deepEqual(cursors, [null]);
            status.spoken_approval = "on";
            await session.refresh();
            await until(() => cursors.length === 2, "an old wait upgrades");
            assert.deepEqual(cursors, [null, "none"]);
            if (edge === "secret") question.text = "sk-abcdefghijklmnop";
            if (edge === "too-long") question.text = "x".repeat(601);
            if (edge === "invisible") question.text += "\u202e";
            if (edge === "screen") question.screen_only = true;
            if (edge === "short") question.expires_at = "2026-11-06T19:30:59Z";
            if (edge === "bad-date") question.expires_at = "2026-11-06T19:35:00+00:00";
            question.digest = crypto.createHash("sha256").update(question.text).digest("hex");
            if (edge === "digest") question.digest = "0".repeat(64);
            if (edge === "missing") delete question.digest;
            row.question = { ...question };
            if (edge === "duplicate") status.requests.push({ ...row });
            if (edge === "wrong-key") row.key = "forward-" + "b".repeat(64);
            if (edge === "wrong-ref") row.request = "other";
            if (edge === "stale") status.checked_at = "2026-11-06T19:25:00Z";
            if (edge === "mismatch") row.question.text = "Changed.";
            const before = statusReads;
            watcher({ state: "question", question });
            await until(() => statusReads > before && cursors.length >= 3, "question wakes a fresh status and a new wait");
            if (edge !== "failed") await session.refresh();
            if (["secret", "too-long", "invisible", "screen", "short", "bad-date", "digest", "missing", "duplicate",
                "wrong-key", "wrong-ref", "stale", "mismatch"].includes(edge)) {
                assert.equal(offers.length, 0, edge);
                return;
            }
            assert.equal(cursors[2], question.id);
            assert.equal(offers.length, 1, edge);
            const [offered, submit, current, audit] = offers[0];
            assert.deepEqual(offered, question);
            assert.equal(audit, ref);
            if (edge === "busy") {
                assert.equal(current(), false);
                return;
            }
            assert.ok(current(), edge);
            if (edge === "off") status.spoken_approval = "off";
            if (edge === "changed" || edge === "handoff")
                row.question = { ...question, text: "Pay €99?", digest: crypto.createHash("sha256").update("Pay €99?").digest("hex") };
            if (edge === "expired") utc = Date.parse(question.expires_at);
            if (edge === "stop") session.stopExecutor.start({}, () => {});
            if (edge === "revoked") live = false;
            if (edge === "final") status.requests = [];
            if (edge === "answer-first") {
                status.requests = [];
                status.answers = [{ key, request: ref, answer: "final-1", text: "Done.", screen_only: true }];
                watcher({ state: "answered", answer: "final-1" });
                await until(() => delivered.length === 1, "the wait reports the final answer before the choice");
                assert.equal(current(), false);
            }
            if (["off", "changed", "revoked", "final", "failed"].includes(edge)) await session.refresh();
            if (["off", "changed", "revoked", "final", "failed", "answer-first", "stop"].includes(edge))
                assert.deepEqual(withdrawals, [0], edge + " withdraws the question immediately");
            const ok = edge === "yes";
            assert.deepEqual(await Promise.all([submit("yes", "voice", () => edge !== "interrupted"),
                submit("no", "physical", () => true)]), [ok, false], edge);
            assert.equal(records.length, ok || ["refused", "uncertain"].includes(edge) ? 1 : 0, edge);
            if (records.length) {
                assert.deepEqual(records[0].record, { v: 1, key, question: question.id, digest, answer: "yes",
                    confirmation: { ref, at: "2026-11-06T19:30:00.000Z", method: "voice" } });
                const { checked } = records[0];
                assert.equal(checked.status, 0, checked.stderr);
                assert.deepEqual(JSON.parse(checked.stdout), records[0].record);
                assert.deepEqual(withdrawals, [], "submission consumes the card");
                assert.equal(fs.existsSync(records[0].file), false);
            }
            assert.equal(current(), false);
            if (ok) {
                status.requests = [];
                status.answers = [{ key, request: ref, answer: "final-1", text: "Done.", screen_only: true }];
                watcher({ state: "answered", answer: "final-1" });
                await until(() => delivered.length === 1, "the final answer survives submission");
                assert.equal(delivered[0].screen_only, true);
            }
        } finally { await session.close(); }
    }
    const Satellite = require(satelliteFile);
    for (const edge of ["yes", "refused", "uncertain", "answer-first", "busy", "changed", "handoff", "off", "expired", "revoked", "interrupted", "stop",
        "failed", "final", "secret", "too-long", "invisible", "screen", "short", "bad-date", "digest", "missing",
        "duplicate", "wrong-key", "wrong-ref", "stale", "mismatch"]) await spokenApproval(Satellite, edge);
    console.log("case=spoken-approval passed");

    readAlone();
    console.log("case=read-alone passed");
    await oldPackage(require(satelliteFile));
    console.log("case=old-package passed");
    await tildeSetting(require(satelliteFile));
    console.log("case=tilde-setting passed");
    await homePublication(require(satelliteFile));
    console.log("case=home-publication passed");
    readings(require(satelliteFile));
    console.log("case=readings passed");
    await live(require(satelliteFile));
    console.log("case=live passed");
    await roleRetry(require(satelliteFile));
    console.log("case=role-retry passed");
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
    await standingConsent(require(satelliteFile));
    console.log("case=standing-consent passed");

    const sessionFile = path.join(backend, "SessionCommand.js");
    for (const [name, file, needle, replacement, check] of [
        ["spoken-approval-withdrawal", satelliteFile, "        release?.();", "        void release;",
            implementation => spokenApproval(implementation, "answer-first")],
        ["spoken-approval-digest", satelliteFile, "if (!main && row.digest !== digest)", "if (false)",
            implementation => spokenApproval(implementation, "digest")],
        ["spoken-approval-handoff", satelliteFile, "                if (await refresh() === false) return false;", "                await Promise.resolve();",
            implementation => spokenApproval(implementation, "handoff")],
        ["answer-stopped", satelliteFile, "item.binding === binding && binding !== null",
            "binding !== null", forwardedAnswers],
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
        ["session-stop-unread", satelliteFile, 'available: () => !closed && voiceSession !== null && satellite() && admitted?.mode !== "off",', "available: forwarding,", Satellite => stopRegrant(Satellite)],
        ["forward-authorize", satelliteFile, '        if (authority.kind !== "allow") return failed(authority.reason);\n', "", Satellite => stopRegrant(Satellite)],
        ["lease-refusal-code", satelliteFile, "const leaseRefusal = cause => Object.assign(new Error(cause), { code: cause });", "const leaseRefusal = cause => new Error(cause);", leasePublication],
        ["secret", satelliteFile, 'if (Redact.secret(call.args.text)) return failed("secret");', "", live],
        ["remember-line", satelliteFile, 'const remember = call.args.purpose === "remember";', "const remember = false;", live],
        ["role-from-package", satelliteFile, "stored.answer?.JARVIS_MAIN_HOST;", '"";', live],
        ["role-selection-return", satelliteFile, "            publishedHome = null;\n", "", homePublication],
        ["role-kept-unread", satelliteFile, 'function satellite() { return confirmed() && role.value !== ""; }',
            'function satellite() { return last !== null && last.kind === "satellite"; }', Satellite => stopRegrant(Satellite)],
        ["role-retry", satelliteFile, ' || reach.kind === "unavailable" && reach.cause === "package-unread"', "", roleRetry],
        ["main-kept", satelliteFile, 'function main() { return confirmed() && role.value === ""; }', 'function main() { return last !== null && last.kind === "main"; }', roleRetry],
        ["old-package-status", satelliteFile, '        const old = stored.reach !== undefined && stored.reach.cause === "package-old";', '        const old = false;', oldPackage],
        ["ssh-agent", satelliteFile, "SessionCommand.callEnvironment(environment, SSH_ENVIRONMENT)", "SessionCommand.callEnvironment(environment)", live],
        ["environment-pick", sessionFile, "for (const name of [...CALL_ENVIRONMENT, ...extra]) if (kept[name] !== undefined) picked[name] = kept[name];",
            "Object.assign(picked, kept);", live],
        ["host-mismatch", satelliteFile, ' && answer.main === host && [true, false, null]', " && [true, false, null]", readings],
        ["package-host-admission", satelliteFile, "    return reach !== null && acceptReach(reach) ? reach : unread;", "    return reach !== null ? reach : unread;", readings]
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
