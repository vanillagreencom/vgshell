#!/usr/bin/env node
// Table-driven checks for vgs.bluetooth's pure decisions
// (shell/plugins/vgs.bluetooth/BluetoothLogic.js): the rfkill reading, the
// power view and its lines, the power operation's state machine, the
// discovery leases, the pairing steps, the pairing dialog's prompts, the
// device rows, their connect-attempt feedback, the link to connected AirPods
// and the bar icon. A rename's
// byte count is qs.Commons' SettingValues.utf8Bytes, loaded beside it as
// the shell does. Each control edits a copy of the library and requires
// this suite to fail with the assertion its rule names.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.bluetooth", "BluetoothLogic.js");
const manifestFile = path.join(__dirname, "..", "shell", "plugins", "vgs.bluetooth", "manifest.json");
const producer = load(path.join(__dirname, "..", "shell", "Core", "PluginLogic.js"));
const setup = load(path.join(__dirname, "..", "shell", "Commons", "SetupState.js"));
const steps = load(path.join(__dirname, "..", "shell", "plugins", "vgs.settings", "Steps.js"), { "qs.Commons 1.0": { SetupState: setup } });
const running = { enabled: true, name: "Bluetooth", startState: "running" };
const utf8Bytes = load(path.join(__dirname, "..", "shell", "Commons", "SettingValues.js")).utf8Bytes;
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-bluetooth-logic-"));
const plain = value => JSON.parse(JSON.stringify(value));
const same = (got, want, message) => assert.deepEqual(plain(got), plain(want), message);
const manifest = source => {
    const loaded = producer.validateManifest(JSON.parse(fs.readFileSync(source, "utf8")), path.dirname(source));
    assert.equal(loaded.ok, true, "the manifest validates: " + (loaded.error || ""));
    return loaded.manifest;
};

function rfkillJson(radios) {
    return JSON.stringify({ rfkilldevices: radios.map((r, i) => ({ id: i, type: r[0], device: "x" + i, soft: r[1], hard: r[2] })) });
}

function verifyRfkill(logic) {
    const rows = [
        ["an unblocked radio", 0, rfkillJson([["bluetooth", "unblocked", "unblocked"]]), { state: "read", radios: 1, soft: false, hard: false }],
        ["a soft block", 0, rfkillJson([["bluetooth", "blocked", "unblocked"]]), { state: "read", radios: 1, soft: true, hard: false }],
        ["a hard block", 0, rfkillJson([["bluetooth", "unblocked", "blocked"]]), { state: "read", radios: 1, soft: false, hard: true }],
        ["a block on any of two radios", 0, rfkillJson([["bluetooth", "blocked", "blocked"], ["bluetooth", "unblocked", "unblocked"]]), { state: "read", radios: 2, soft: true, hard: true }],
        ["another radio type is not Bluetooth", 0, rfkillJson([["wlan", "blocked", "blocked"], ["bluetooth", "unblocked", "unblocked"]]), { state: "read", radios: 1, soft: false, hard: false }],
        ["no Bluetooth radio", 0, rfkillJson([["wlan", "unblocked", "unblocked"]]), { state: "read", radios: 0, soft: false, hard: false }],
        ["a failed run", 1, "", { state: "failed", reason: "exit=1" }],
        ["a failed start", -1, "", { state: "failed", reason: "exit=-1" }],
        ["output that is no JSON", 0, "ID TYPE", { state: "failed", reason: "unparsable" }],
        ["JSON with no device list", 0, "{}", { state: "failed", reason: "shape" }],
        ["a block value rfkill never prints", 0, rfkillJson([["bluetooth", "yes", "unblocked"]]), { state: "failed", reason: "shape" }],
    ];
    for (const [label, code, stdout, want] of rows) same(logic.rfkillReading(code, stdout), want, "rfkill: " + label);
}

const READ = (soft, hard) => ({ state: "read", radios: 1, soft, hard });
const IDLE = { phase: "idle", want: "", fallback: false, reason: "" };
const op = (phase, want, fallback, reason) => ({ phase, want, fallback, reason });

function powerInput(changes) {
    return Object.assign({ rfkillMissing: false, rfkill: READ(false, false), adapters: 1, powered: true, op: IDLE, step: "ready" }, changes);
}

function verifyView(logic) {
    const rows = [
        ["unblocked and powered reads on", {}, "on", true, true],
        ["a soft block reads off though BlueZ has not caught up", { rfkill: READ(true, false) }, "off", false, true],
        ["unblocked and unpowered reads off", { powered: false }, "off", false, true],
        ["a hard block wins and offers nothing", { rfkill: READ(true, true), powered: false }, "hard-blocked", false, false],
        ["a hard block wins over a missing adapter", { rfkill: READ(false, true), adapters: 0 }, "hard-blocked", false, false],
        ["no adapter with the service step needed", { adapters: 0, powered: false, step: "needed" }, "service-needed", false, false],
        ["no adapter on NixOS", { adapters: 0, powered: false, step: "nixos" }, "service-needed", false, false],
        ["no adapter with the service running", { adapters: 0, powered: false, step: "ready" }, "no-adapter", false, false],
        ["no adapter with no unit", { adapters: 0, powered: false, step: "absent" }, "no-adapter", false, false],
        ["rfkill missing wins", { rfkillMissing: true, rfkill: { state: "unread" } }, "rfkill-missing", false, false],
        ["an unblock running", { op: op("unblocking", "on", false, ""), powered: false }, "turning-on", true, false],
        ["a wait running", { op: op("waiting", "on", true, ""), powered: false }, "turning-on", true, false],
        ["a block running", { op: op("blocking", "off", false, "") }, "turning-off", false, false],
        ["a failed On", { op: op("failed", "on", false, "no-power"), powered: false }, "failed", false, true],
        ["a failed Off over a powered adapter reads the power", { op: op("failed", "off", false, "rfkill-failed"), powered: true }, "failed", true, true],
        ["an unreadable switch", { rfkill: { state: "failed", reason: "exit=1" } }, "rfkill-failed", true, true],
        ["an unread switch and a powered adapter", { rfkill: { state: "unread" } }, "on", true, true],
    ];
    for (const [label, changes, key, on, canToggle] of rows) {
        const view = logic.powerView(powerInput(changes));
        same([view.key, view.on, view.canToggle], [key, on, canToggle], "view: " + label);
        assert.ok(typeof view.text === "string" && view.text.length > 0, "view: " + label + " tells the user");
        assert.equal(Object.prototype.hasOwnProperty.call(view, "action"), false, "view: " + label + " carries no setup action");
    }
    assert.throws(() => logic.powerView(powerInput({ op: op("dancing", "", false, "") })), /power phase/, "an unknown phase is refused");

    // The lines under the switch: a hint for a state that explains itself,
    // an error for a failure or a refused press, none for on and off.
    const failedView = logic.powerView(powerInput({ op: op("failed", "on", false, "no-power"), powered: false }));
    assert.match(failedView.text, /adapter.*switch.*again/i, "a failed power-on explains what was missing and how to retry");
    const failedWrite = logic.powerView(powerInput({ op: op("failed", "off", false, "rfkill-failed") }));
    assert.match(failedWrite.text, /could not tell why.*try again/i);
    for (const [code, output, cause] of [[-1, "", /start/], [1, "", /could not tell why/], [0, "not a report", /read.*answer/]]) {
        const failedRead = logic.powerView(powerInput({ rfkill: logic.rfkillReading(code, output) }));
        assert.match(failedRead.text, cause);
        assert.match(failedRead.text, /open Settings.*check again/);
        assert.ok(producer.statusValueFits("state", { tone: failedRead.tone, text: failedRead.text }));
    }
    const lines = [
        ["on shows no line", logic.powerView(powerInput({})), "", { hint: "", error: "" }],
        ["a hard block is a hint", logic.powerView(powerInput({ rfkill: READ(false, true) })), "", { hint: "Turned off by a hardware switch", error: "" }],
        ["a failure is an error", failedView, "", { hint: "", error: failedView.text }],
        ["a refused press is an error", logic.powerView(powerInput({})), "Refused.", { hint: "", error: "Refused." }],
        ["before a view, only the press", null, "Refused.", { hint: "", error: "Refused." }],
    ];
    for (const [label, current, problem, want] of lines) same(logic.powerLine(current, problem), want, "powerLine: " + label);
    same([logic.publishedPower({}), logic.publishedPower(null), logic.publishedPower({ bluetooth: { power: { key: "on" } } })], [null, null, { key: "on" }], "the published power");
}

// The service step as its page reads it: the status judge admits the
// published value, and Needs attention holds it with its action (the
// declared system step), waiting for the missing tool or not at all. bluez, the manifest's
// org.bluez requirement, is missing exactly while the probe reads absent.
// An unknown step's hint is the recheck hint only for a reason a check
// again can change. Before the step's first report the core lends no step
// (null here), and the row is unreported, so Settings reads Checking.
function verifyServiceRow(logic) {
    const checked = manifest(manifestFile);
    assert.equal(checked.status.service.action.system, "service-bluetooth", "the service step's action is its system step");
    const bluez = checked.requirements.find(row => row.bus === "system" && row.name === "org.bluez");
    assert.notEqual(bluez, undefined, "bluez is declared as the system bus name org.bluez");
    assert.equal(bluez.optional, false, "bluez is a required tool, so its row installs it");
    // [label, step, reason, adapters, reading, action kind, hint kind, whether the step itself counts, reported]
    const rows = [
        ["an adapter means the service runs before the step reports", null, "", 1, "done", "none", "empty", false, true],
        ["ready with no adapter is running", "ready", "active", 0, "done", "none", "empty", false, true],
        ["needed with no adapter is an open setup step", "needed", "inactive", 0, "todo", "status", "empty", true, true],
        ["nixos with no adapter is an open setup step", "nixos", "unit-missing", 0, "todo", "status", "empty", true, true],
        ["absent with no adapter waits for the missing tool", "absent", "unit-missing", 0, "todo", "none", "own", false, true],
        ["denied with no adapter is not available", "denied", "unit-masked", 0, "unavailable", "none", "own", false, true],
        ["a step with no report is still checked", null, "", 0, "checking", "none", "empty", false, false],
        ["probe-failed is not available until a check again", "unknown", "probe-failed", 0, "unavailable", "none", "recheck", false, true],
        ["probe-timeout is not available until a check again", "unknown", "probe-timeout", 0, "unavailable", "none", "recheck", false, true],
        ["systemctl-failed is not available until a check again", "unknown", "systemctl-failed", 0, "unavailable", "none", "recheck", false, true],
        ["systemctl-missing is not available for good", "unknown", "systemctl-missing", 0, "unavailable", "none", "lasting", false, true],
        ["load-state is not available for good", "unknown", "load-state", 0, "unavailable", "none", "lasting", false, true],
        ["system-undetected is not available for good", "unknown", "system-undetected", 0, "unavailable", "none", "lasting", false, true],
        ["an adapter wins over a stopped step", "needed", "inactive", 2, "done", "none", "empty", false, true],
    ];
    const plugin = running;
    for (const [label, step, reason, adapters, reading, action, hint, needsOpen, reported] of rows) {
        const written = producer.statusWrite(checked, {}, "service", logic.serviceRow(step === null ? null : { state: step, reason: reason }, adapters));
        assert.equal(written.ok, true, "service row: " + label + " is admitted: " + (written.error || ""));
        const status = producer.statusRows(checked, written.values);
        const entry = status.find(row => row.key === "service");
        assert.equal(setup.stepReading(entry, plugin, []), reading, "service row: " + label);
        if (step === "unknown") {
            assert.equal(entry.value.text, hint === "recheck" ? "VGS could not check Bluetooth" : "Bluetooth unavailable", "service row: " + label + " explains the reading");
        }
        assert.equal(entry.report === "reported", reported, "service row: " + label + " reported");
        const hintKind = entry.hint === "" ? "empty" : entry.hint.endsWith(logic.RECHECK_HINT) ? "recheck" : step === "unknown" ? "lasting" : "own";
        assert.equal(hintKind, hint, "service row: " + label + " hint");
        if (hint === "recheck") assert.ok(entry.hint.length > logic.RECHECK_HINT.length, label + " explains why the check failed");
        if (hint === "lasting") assert.match(entry.hint, /Check/, label + " names what to check");
        const requirements = checked.requirements.map(row => Object.assign({}, row, { state: row === bluez && step === "absent" ? "missing" : "present" }));
        const problems = setup.setupProblems(status, requirements, plugin);
        // The missing tool's own row stands first and installs bluez.
        same(problems.filter(row => row.key !== "service").map(row => [row.key, row.kind, row.buttons[0].kind]), step === "absent" ? [["tool:org.bluez", "todo", "install"]] : [], "service row: " + label + " tools");
        const item = problems.find(row => row.key === "service");
        assert.equal(item === undefined, reading === "done", "service row: " + label + " leaves once done");
        assert.equal(item === undefined || item.buttons.length === 0 ? "none" : item.buttons[0].kind, action, "service row: " + label + " action");
        assert.equal(item !== undefined && item.kind !== "waiting", needsOpen, "service row: " + label + " counts");
    }
    assert.throws(() => logic.serviceRow({ state: "future", reason: "" }, 0), /service step/, "an unknown service step is refused");
    assert.throws(() => logic.serviceRow({ state: "unknown", reason: "future" }, 0), /unknown reason/, "an unlisted unknown reason is refused");
    // Every unknown reason its producers write for this step has a reading:
    // probe_service and probe_all in bin/vgshell-system, and the
    // systemUnknown reasons of the core's SystemSteps owner.
    const system = fs.readFileSync(path.join(__dirname, "..", "bin", "vgshell-system"), "utf8");
    const body = name => { const found = system.match(new RegExp("^" + name + "\\(\\) \\{[\\s\\S]*?^\\}", "m")); assert.notEqual(found, null, "bin/vgshell-system defines " + name); return found[0]; };
    // loads: bin/vgshell-system shell/Core/PluginLogic.js shell/Core/SystemSteps.qml -- the case reads the files it lists
    const core = ["shell/Core/PluginLogic.js", "shell/Core/SystemSteps.qml"].map(rel => fs.readFileSync(path.join(__dirname, "..", rel), "utf8")).join("\n");
    const reasons = new Set([
        ...[...body("probe_service").matchAll(/set_probe unknown ([a-z-]+)/g)].map(m => m[1]),
        ...[...body("probe_all").matchAll(/reason_of\[\$step\]=([a-z-]+)/g)].map(m => m[1]),
        ...[...core.matchAll(/systemUnknown\("([a-z-]+)"\)/g)].map(m => m[1]),
    ]);
    for (const floor of ["systemctl-missing", "system-undetected", "probe-failed"])
        assert.equal(reasons.has(floor), true, "the reason inventory finds " + floor);
    for (const reason of reasons)
        assert.doesNotThrow(() => logic.serviceRow({ state: "unknown", reason: reason }, 0), "service row: the unknown reason " + reason + " has a reading");
}

// Run a power scenario: each step is [kind, arg, seen]; answers the trail of
// [phase, effects(, reply)] after each step and the last op.
function powerTrail(logic, start, steps) {
    let current = start;
    const trail = [];
    for (const [kind, arg, seen] of steps) {
        let result;
        if (kind === "request") {
            const view = logic.powerView(powerInput({ op: current, powered: seen.powered, rfkill: seen.rfkill }));
            result = logic.powerRequest(current, arg, view);
            trail.push([result.op.phase, result.effects, result.reply]);
        } else {
            result = logic.powerEvent(current, arg, seen);
            trail.push([result.op.phase, result.effects]);
        }
        current = result.op;
    }
    return { op: current, trail };
}

function verifyPower(logic) {
    const wait = logic.POWER_WAIT_MS;
    assert.equal(wait, 2000, "the wait is two seconds");
    const SOFT = { powered: false, rfkill: READ(true, false) };
    const DOWN = { powered: false, rfkill: READ(false, false) };
    const UP = { powered: true, rfkill: READ(false, false) };

    let run = powerTrail(logic, logic.powerIdle(), [
        ["request", "on", SOFT],
        ["event", { type: "rfkill-exit", code: 0 }, DOWN],
        ["event", { type: "observed" }, UP],
    ]);
    same(run.trail, [
        ["unblocking", [{ type: "run", verb: "unblock" }], "ok"],
        ["waiting", [{ type: "read" }, { type: "arm", ms: wait }]],
        ["idle", [{ type: "disarm" }]],
    ], "on unblocks and waits for confirmed power");

    run = powerTrail(logic, logic.powerIdle(), [
        ["request", "on", SOFT],
        ["event", { type: "rfkill-exit", code: 0 }, DOWN],
        ["event", { type: "deadline" }, DOWN],
        ["event", { type: "observed" }, UP],
    ]);
    same(run.trail.map(t => [t[0], t[1]]), [
        ["unblocking", [{ type: "run", verb: "unblock" }]],
        ["waiting", [{ type: "read" }, { type: "arm", ms: wait }]],
        ["waiting", [{ type: "enable" }, { type: "arm", ms: wait }]],
        ["idle", [{ type: "disarm" }]],
    ], "on falls back to setting Powered when the auto power-on does not come");

    run = powerTrail(logic, logic.powerIdle(), [
        ["request", "on", SOFT],
        ["event", { type: "rfkill-exit", code: 0 }, DOWN],
        ["event", { type: "deadline" }, DOWN],
        ["event", { type: "deadline" }, DOWN],
    ]);
    same([run.op, run.trail[3][1]], [op("failed", "on", false, "no-power"), [{ type: "read" }]], "on fails after the fallback's wait");
    // A failure lasts until what was asked for is observed.
    same(logic.powerEvent(run.op, { type: "observed" }, DOWN), { op: run.op, effects: [] }, "a failed On stays while nothing is powered");
    same(logic.powerEvent(run.op, { type: "observed" }, UP), { op: logic.powerIdle(), effects: [] }, "an adapter that powers up late clears the failed On");
    const failedOff = op("failed", "off", false, "rfkill-failed");
    same(logic.powerEvent(failedOff, { type: "observed" }, UP), { op: failedOff, effects: [] }, "a failed Off stays while rfkill reads no block");
    same(logic.powerEvent(failedOff, { type: "observed" }, SOFT), { op: logic.powerIdle(), effects: [] }, "a block read later clears the failed Off");

    run = powerTrail(logic, logic.powerIdle(), [["request", "on", SOFT], ["event", { type: "rfkill-exit", code: 0 }, UP]]);
    same(run.trail[1], ["idle", [{ type: "read" }]], "a power that came before the exit ends the wait at once");
    run = powerTrail(logic, logic.powerIdle(), [["request", "on", SOFT], ["event", { type: "rfkill-exit", code: 1 }, DOWN]]);
    same(run.op, op("failed", "on", false, "rfkill-failed"), "a failed unblock fails");
    run = powerTrail(logic, logic.powerIdle(), [["request", "off", UP], ["event", { type: "rfkill-exit", code: 0 }, SOFT]]);
    same(run.trail, [["blocking", [{ type: "run", verb: "block" }], "ok"], ["idle", [{ type: "read" }]]], "off writes the soft block");
    run = powerTrail(logic, logic.powerIdle(), [["request", "off", UP], ["event", { type: "rfkill-exit", code: 2 }, UP]]);
    same(run.op, failedOff, "a failed block fails Off");
    for (const [want, seen] of [["on", SOFT], ["off", UP]]) {
        run = powerTrail(logic, logic.powerIdle(), [["request", want, seen], ["event", { type: "rfkill-exit", code: -1 }, seen]]);
        assert.equal(run.op.reason, "rfkill-not-started");
        assert.match(logic.powerView(powerInput({ op: run.op, powered: seen.powered })).text, /start.*try again/i);
    }

    // A failed operation lets the user try again, either way.
    const failedOn = op("failed", "on", false, "no-power");
    same(logic.powerRequest(failedOn, "on", logic.powerView(powerInput({ op: failedOn, powered: false }))).effects, [{ type: "run", verb: "unblock" }], "on again after a failure");
    same(logic.powerRequest(failedOn, "off", logic.powerView(powerInput({ op: failedOn, powered: false }))).effects, [{ type: "run", verb: "block" }], "off after a failure blocks");

    same(logic.powerRequest(IDLE, "on", logic.powerView(powerInput({}))), { op: IDLE, effects: [], reply: "ok" }, "on while on writes nothing");
    same(logic.powerRequest(IDLE, "off", logic.powerView(powerInput({ rfkill: READ(true, false), powered: false }))), { op: IDLE, effects: [], reply: "ok" }, "off while off writes nothing");
    const refusals = [
        ["a hard block", powerInput({ rfkill: READ(false, true) }), "on", "refused: power=on reason=hard-blocked"],
        ["a missing rfkill", powerInput({ rfkillMissing: true }), "off", "refused: power=off reason=rfkill-missing"],
        ["a running operation", powerInput({ op: op("blocking", "off", false, "") }), "on", "refused: power=on reason=turning-off"],
        ["no adapter", powerInput({ adapters: 0, step: "needed" }), "on", "refused: power=on reason=service-needed"],
        ["a word other than on or off", powerInput({}), "toggle", "refused: power=\"toggle\" want=on|off"],
    ];
    for (const [label, input, want, reply] of refusals) {
        const result = logic.powerRequest(input.op, want, logic.powerView(input));
        same([result.reply, result.effects], [reply, []], "power refuses " + label);
    }
    const power = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.bluetooth/Power.qml"), "utf8");
    const setPower = new Function("Logic", "owner", "on", "with (owner) {" + /function setPower\(on\) \{([\s\S]*?)\n    \}/.exec(power)[1] + "}");
    for (const [reply, on, cause, inPane = true] of [
        ["refused: power=on reason=hard-blocked", true, /hardware switch.*turn it on/i],
        ["refused: power=off reason=rfkill-missing", false, /Install rfkill/],
        ["refused: power=on reason=no-adapter", true, /adapter.*connected/],
        ["refused: power=on reason=service-needed", true, /service.*Turn on the service/],
        ["refused: power=on reason=service-needed", true, /service.*Bluetooth Settings/, false],
        ["refused: power=off reason=rfkill-missing", false, /rfkill.*Bluetooth Settings/, false],
        ["refused: power=on reason=turning-off", true, /wait.*try again/i],
        ["unknown: power", true, /service.*open it again/],
        ["error: PRIVATE-FIXTURE", false, /off.*could not tell why.*try again/i],
        ["ok", true, /^$/]
    ]) {
        const owner = { inPane, problem: "old", shell: { ipc: { call: (name, want) => {
            same([name, want], ["power", on ? "on" : "off"], "the request keeps its direction");
            return reply;
        } } } };
        assert.equal(setPower(logic, owner, on), reply);
        assert.match(owner.problem, cause);
        assert.doesNotMatch(owner.problem, /PRIVATE-FIXTURE/);
    }
    same(logic.powerEvent(IDLE, { type: "deadline" }, DOWN), { op: IDLE, effects: [] }, "a stale deadline changes nothing");
    same(logic.powerEvent(IDLE, { type: "observed" }, UP), { op: IDLE, effects: [] }, "an observation with no operation changes nothing");
    assert.throws(() => logic.powerEvent(IDLE, { type: "rfkill-exit", code: 0 }, UP), /no rfkill run/, "an exit with no run is an invariant breach");
    assert.throws(() => logic.powerEvent(IDLE, { type: "nap" }, UP), /power event/, "an unknown event is refused");
}

function verifyDiscovery(logic) {
    const ready = { powered: true, running: false };
    const running = { powered: true, running: true };
    const off = { powered: false, running: false };
    const first = logic.discoveryBegin(logic.discoveryIdle(), ready);
    same(first.effects, ["start"], "the first powered lease starts the search");
    const second = logic.discoveryBegin(first.state, running);
    same([first.id, second.id, second.effects], [1, 2, []], "leases share one search");
    const released = logic.discoveryEnd(second.state, first.id, running);
    same(released.effects, [], "the first release keeps the search");
    const duplicate = logic.discoveryEnd(released.state, first.id, running);
    same([duplicate.known, duplicate.effects, duplicate.state], [false, [], released.state], "an unknown lease is refused");
    const last = logic.discoveryEnd(released.state, second.id, running);
    same(last.effects, ["stop"], "the last release stops even an unconfirmed start");
    same(logic.discoveryTick(last.state, ready).effects, [], "no search with the page closed");
    const waiting = logic.discoveryBegin(last.state, off);
    same(waiting.effects, [], "no search while off");
    same(logic.discoveryTick(waiting.state, ready).effects, ["start"], "power starts a waiting lease");
    same(logic.discoveryTick(waiting.state, { ...off, running: true }).effects, ["stop"], "power loss stops the search");
    const replacement = logic.discoveryReplaced(waiting.state);
    same([replacement.effects, replacement.state], [["stop"], waiting.state], "replacement stops the old search and keeps the lease");
    same(logic.discoveryTick(replacement.state, ready).effects, ["start"], "the replacement starts a fresh search");
    const teardown = logic.discoveryTeardown(waiting.state);
    same([teardown.effects, teardown.state], [["stop"], logic.discoveryIdle()], "teardown stops the search and drops all leases");

    const lease = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.bluetooth/DiscoveryLease.qml"), "utf8");
    const sections = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.bluetooth/DeviceSections.qml"), "utf8");
    const failed = new Function("owner", "with (owner) { return " + /readonly property bool searchFailed: (.+)/.exec(sections)[1] + "; }");
    for (const file of ["Pane.qml", "Panel.qml"]) {
        const source = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.bluetooth", file), "utf8");
        const binding = new Function("discovery", "return " + /discoveryProblem: (.+)/.exec(source)[1]);
        let reply = "unknown: discovery";
        const calls = [], warnings = [];
        const owner = { active: true, leaseId: 0, problem: "", shell: { ipc: { call(name, arg) {
            calls.push([name, arg]);
            return arg === "begin" ? reply : "ok";
        } } } };
        for (const name of ["sync", "begin", "release"]) {
            const method = new RegExp("function " + name + "\\(\\) \\{([\\s\\S]*?)\\n    \\}").exec(lease);
            owner[name] = new Function("owner", "console", "with (owner) {" + method[1] + "}").bind(null, owner, { warn: line => warnings.push(line) });
        }
        const shown = () => failed({ search: { searchFailed: false }, discoveryProblem: binding(owner) });
        owner.sync();
        assert.equal(shown(), true, file);
        assert.match(binding(owner), /service.*reopen/);
        owner.active = false;
        owner.sync();
        assert.equal(shown(), false, file);
        reply = "error: PRIVATE-FIXTURE";
        owner.active = true;
        owner.sync();
        assert.match(binding(owner), /could not tell why.*reopen/);
        assert.doesNotMatch(JSON.stringify([warnings, owner.problem]), /PRIVATE-FIXTURE/);
        reply = "lease=9";
        owner.sync();
        assert.equal(shown(), false, file);
        owner.active = false;
        owner.sync();
        same(calls, [["discovery", "begin"], ["discovery", "begin"], ["discovery", "begin"], ["discovery", "end 9"]], file);
        assert.equal(owner.leaseId, 0);
    }
}

function verifyPairing(logic) {
    const step = (state, event) => logic.pairStep(state, event);
    let s = logic.pairIdle();
    let r = step(s, { type: "start", address: "AA", name: "Phone" });
    same([r.state.phase, r.state.name, r.effects], ["leasing", "Phone", ["begin-lease"]], "a pairing takes an agent lease first");
    s = r.state;
    same(step(s, { type: "lease", state: "pending" }).effects, [], "a pending lease waits");
    r = step(s, { type: "lease", state: "ready" });
    same([r.state.phase, r.effects], ["pairing", ["pair"]], "Pair is called once the agent is ready");
    s = r.state;
    same(step(s, { type: "start", address: "BB", name: "Mouse" }).state, s, "a second pairing keeps the first, its device and its name");
    assert.equal(logic.pairText(step(s, { type: "start", address: "BB", name: "Mouse" }).state), "Pairing with Phone", "the line names the first device");
    r = step(s, { type: "pair-ended", open: 1 });
    same([r.state.phase, r.effects], ["pairing", []], "a Pair that answered while a prompt is open keeps pairing");
    s = r.state;
    r = step(s, { type: "prompts", open: 0 });
    same([r.state.phase, r.effects], ["settling", ["arm-clock"]], "the prompt answered, the pairing settles");
    s = r.state;
    r = step(s, { type: "prompts", open: 1 });
    same([r.state.phase, r.effects], ["pairing", ["disarm-clock"]], "a new prompt while settling keeps pairing");
    s = step(r.state, { type: "prompts", open: 0 }).state;
    r = step(s, { type: "paired" });
    same([r.state.phase, r.effects], ["done", ["release-lease", "trust-connect", "arm-clock"]], "a paired device is trusted and connected and the lease released");
    const done = r.state;
    assert.equal(logic.pairText(done), "Paired with Phone", "a done pairing shows its line");
    r = step(done, { type: "elapsed" });
    same([r.state, r.effects, logic.pairText(r.state)], [logic.pairIdle(), [], ""], "a done line clears once its time passed");
    r = step(done, { type: "start", address: "BB", name: "Mouse" });
    same([r.state.phase, r.state.name, r.effects], ["leasing", "Mouse", ["disarm-clock", "begin-lease"]], "a start over a result line drops its clock");
    same(step(r.state, { type: "elapsed" }).state, r.state, "an elapse while leasing changes nothing");
    const wait = phase => logic.pairWaitMs(Object.assign(logic.pairIdle(), { phase }));
    for (const phase of ["settling", "done", "failed"]) assert.ok(Number.isFinite(wait(phase)) && wait(phase) > 0, "the clock waits a set time in " + phase);
    assert.ok(wait("failed") >= wait("done"), "a failed line shows no shorter than a done line");
    assert.throws(() => wait("pairing"), /pair phase/, "no clock waits while pairing");
    same(step(logic.pairIdle(), { type: "paired" }).effects, [], "a device paired with no pairing running does nothing");

    const fail = (events, reason, effects) => {
        let state = step(logic.pairIdle(), { type: "start", address: "AA", name: "Phone" }).state;
        let last = null;
        for (const event of events) {
            last = step(state, event);
            state = last.state;
        }
        same([state.phase, state.reason, last.effects], ["failed", reason, effects], "pairing fails as " + reason);
        assert.ok(logic.pairText(state).length > 0, "a failure tells the user: " + reason);
        last = step(state, { type: "elapsed" });
        same([last.state, last.effects, logic.pairText(last.state)], [logic.pairIdle(), [], ""], "a failed line clears once its time passed: " + reason);
    };
    fail([{ type: "lease", state: "refused" }], "agent-busy", ["release-lease", "arm-clock"]);
    fail([{ type: "lease", state: "ready" }, { type: "pair-ended", open: 0 }, { type: "elapsed" }], "not-paired", ["release-lease", "arm-clock"]);
    const starting = step(logic.pairIdle(), { type: "start", address: "AA", name: "Phone" }).state;
    const absent = step(logic.pairIdle(), { type: "start", absent: true });
    same(absent.effects, ["arm-clock"], "a stale request never starts an agent");
    assert.match(logic.pairText(absent.state), /list.*nearby/);
    const active = step(starting, { type: "lease", state: "ready" }).state;
    const lost = step(active, { type: "lease", state: "refused", refusal: "refused: agent=busy reason=ended code=1" });
    same([lost.state.phase, lost.effects], ["pairing", []], "losing the agent does not cancel a Pair in flight");
    const settled = step(lost.state, { type: "pair-ended", open: 0 }).state;
    assert.match(logic.pairText(step(settled, { type: "elapsed" }).state), /stopped.*try again/i);
    assert.equal(step(lost.state, { type: "paired" }).state.reason, "", "a successful Pair clears the agent's earlier failure");
    for (const [refusal, cause] of [
        ["refused: agent=busy reason=register-failed error=org.bluez.Error.AlreadyExists", /already registered/],
        ["refused: agent=busy reason=register-failed error=none", /register/],
        ["refused: agent=busy reason=default-failed error=none", /default/],
        ["refused: agent=busy reason=ended code=none", /start/],
        ["refused: agent=busy reason=ended code=1", /stopped/],
        ["refused: agent=busy reason=timeout", /timed out/],
        ["PRIVATE-FIXTURE", /could not tell why/]
    ]) {
        const refused = step(starting, { type: "lease", state: "refused", refusal });
        const line = logic.pairText(refused.state);
        assert.match(line, cause);
        assert.match(line, /try again/i);
        assert.doesNotMatch(JSON.stringify(refused), /PRIVATE-FIXTURE|org\.bluez|refused: agent/);
    }
    fail([{ type: "lease", state: "ready" }, { type: "cancel" }], "canceled", ["cancel-pair", "release-lease", "arm-clock"]);
    fail([{ type: "lease", state: "ready" }, { type: "gone" }], "gone", ["release-lease", "arm-clock"]);
    same(step(logic.pairIdle(), { type: "cancel" }).effects, [], "a cancel with no pairing does nothing");
    assert.equal(logic.pairText(logic.pairIdle()), "", "no pairing, no line");
    assert.equal(logic.pairActive(logic.pairIdle()), false, "an idle pairing is not active");
    assert.throws(() => step(logic.pairIdle(), { type: "dance" }), /pair event/, "an unknown event is refused");
}

function verifyPrompts(logic) {
    const entry = (kind, extra) => Object.assign({ id: 1, kind, code: "", service: "", entered: 0 }, extra);
    // Each kind's field, its accept answer and its dismissal, by hand.
    const kinds = [
        ["confirm", entry("confirm", { code: "004821" }), "", "", { answer: true }, { answer: false, cancels: true }],
        ["pin", entry("pin"), "PIN", "0000", { answer: "0000" }, { answer: false, cancels: true }],
        ["passkey-entry", entry("passkey-entry"), "Passkey", "123456", { answer: 123456 }, { answer: false, cancels: true }],
        ["passkey-display", entry("passkey-display", { code: "246810" }), "", "", { answer: true }, { answer: true, cancels: true }],
        ["authorize", entry("authorize"), "", "", { answer: true }, { answer: false, cancels: true }],
        ["cancel", entry("cancel"), "", "", { answer: true }, { answer: true, cancels: false }],
        ["rename", null, "Name", "  Desk  ", { answer: "Desk" }, { answer: null, cancels: false }],
    ];
    for (const [kind, request, field, text, accepted, dismissed] of kinds) {
        const view = logic.promptView(kind, "Phone", request, text);
        assert.equal(view.field, field, "prompt " + kind + ": its field");
        assert.ok(view.title.length > 0 && view.message.length > 0, "prompt " + kind + ": a title and a message");
        same(logic.promptAccept(kind, text, utf8Bytes), accepted, "prompt " + kind + ": its accept answer");
        same(logic.promptDismiss(kind), dismissed, "prompt " + kind + ": its dismissal");
        assert.ok(view.actions.some(a => a.role === "cancel"), "prompt " + kind + ": an action that dismisses it");
    }
    assert.ok(logic.promptView("confirm", "Phone", entry("confirm", { code: "004821" }), "").message.includes("004821"), "a confirm prompt shows its code");
    assert.ok(logic.promptView("passkey-display", "Phone", entry("passkey-display", { code: "246810", entered: 2 }), "").message.includes("246810"), "a code to type shows the code");
    same(logic.promptView("pin", "Phone", entry("pin"), " ").actions.map(a => a.enabled), [true, false], "a blank PIN disables Pair");
    same(logic.promptView("pin", "Phone", entry("pin"), "1").actions.map(a => a.enabled), [true, true], "a typed PIN enables Pair");
    same(logic.promptView("rename", "Phone", null, "").actions.map(a => a.enabled), [true, false], "a blank name disables Rename");
    same(logic.promptAccept("passkey-entry", "12a", utf8Bytes), { error: "Enter a number from 0 to 999999." }, "a passkey that is no number is refused");
    same(logic.promptAccept("passkey-entry", "1234567", utf8Bytes), { error: "Enter a number from 0 to 999999." }, "a passkey of seven digits is refused");
    same(logic.promptAccept("rename", "   ", utf8Bytes), { error: "Enter a name." }, "an empty name is refused as empty");
    same(logic.promptAccept("rename", "é".repeat(125), utf8Bytes), { error: "Enter a shorter name." }, "a long name is refused as too long");
    same([logic.aliasOf("é".repeat(124), utf8Bytes), logic.aliasOf("é".repeat(125), utf8Bytes), logic.aliasOf(" ", utf8Bytes)],
        [{ alias: "é".repeat(124) }, { refused: "too-long" }, { refused: "empty" }], "a rename is held to 248 bytes");
    assert.match(logic.promptRefusal("refused: request=1 reason=value want=pin"), /1 to 16/);
    assert.match(logic.promptRefusal("refused: request=1 reason=value want=passkey"), /0 to 999999/);
    assert.match(logic.promptRefusal("refused: request=1 reason=value want=boolean"), /yes or no/);
    assert.match(logic.promptRefusal("refused: request=1 reason=unknown"), /ended.*again/);
    const unknown = logic.promptRefusal("PRIVATE-FIXTURE");
    assert.match(unknown, /could not tell why.*try again/i);
    assert.doesNotMatch(unknown, /PRIVATE-FIXTURE/);
    const warnings = [];
    const answer = (file, owner) => {
        const source = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.bluetooth", file), "utf8");
        const body = /function answer\(value\) \{([\s\S]*?)\n    \}/.exec(source)[1];
        return new Function("Logic", "owner", "console", "value", "with (owner) {" + body + "}")
            .bind(null, logic, owner, { warn: text => warnings.push(text) });
    };
    const agent = { request: { id: 1 }, shell: { bluetoothAgent: { answer: () => "refused: request=1 reason=value want=pin" } } };
    const prompt = { kind: "pin", error: "" };
    const send = answer("Pane.qml", { prompt, pairing: { answer: answer("Pairing.qml", agent) } });
    send("PRIVATE-FIXTURE");
    assert.match(prompt.error, /1 to 16/);
    agent.request = null;
    send("PRIVATE-FIXTURE");
    assert.match(prompt.error, /ended.*again/);
    agent.request = { id: 1 };
    agent.shell.bluetoothAgent.answer = () => "error: PRIVATE-FIXTURE";
    send("PRIVATE-FIXTURE");
    assert.match(prompt.error, /could not tell why.*try again/i);
    assert.doesNotMatch(JSON.stringify([prompt.error, warnings]), /PRIVATE-FIXTURE/);
    assert.throws(() => logic.promptView("dance", "Phone", null, ""), /prompt kind/, "an unknown prompt kind is refused");
}

function verifyDeviceIdentity(logic) {
    // Quickshell aggregates BlueZ devices by adapter path, so two adapters
    // can report this address with different payloads and visibility.
    const address = "02:00:00:00:00:01";
    const first = { address, name: "First", deviceName: "First", paired: true, connected: true,
        trusted: true, batteryAvailable: true, battery: 0.25, state: "Connected" };
    const later = { address, name: "Later", deviceName: "Later", paired: true, connected: false,
        trusted: false, batteryAvailable: true, battery: 0.75, state: "Disconnected" };
    const nearby = { paired: false, trusted: false };
    const companion = name => ({ address: "02:00:00:00:00:02", name, deviceName: name, state: "Disconnected" });
    const payload = [address, "First", "Connected", 0.25, true, true];
    const cases = [
        ["two known devices", {}, {}, [], [[payload], []]],
        ["two nearby devices", nearby, nearby, [], [[], [[address, "First", "Connected", 0.25, true, false]]]],
        ["known before nearby", {}, nearby, [], [[payload], []]],
        ["nearby before known", nearby, {}, [], [[[address, "Later", "Disconnected", 0.75, false, false]], []], 1],
        ["nameless before known", { ...nearby, name: address, deviceName: address }, {}, [], [[[address, "Later", "Disconnected", 0.75, false, false]], []], 1],
        ["nearby before trusted", nearby, { paired: false, trusted: true }, [], [[[address, "Later", "Disconnected", 0.75, false, true]], []], 1],
        ["a discarded duplicate's name hides no LE device", {}, {}, [companion("LE_Later")],
            [[payload], [["02:00:00:00:00:02", "LE_Later", "Disconnected", null, false, false]]]],
    ];
    for (const [label, firstChanges, laterChanges, companions, want, index = 0] of cases) {
        const devices = [{ ...first, ...firstChanges }, { ...later, ...laterChanges }, ...companions];
        const selected = logic.deviceAt(devices, address);
        assert.strictEqual(selected, devices[index], "first address action identity: " + label);
        const rows = logic.deviceRows(devices, d => d.state, {}, { mine: [], nearby: [] }, 0, false, {});
        const fields = row => [row.key, row.text, row.state, row.battery, row.connected, row.trusted];
        same([rows.mine.map(fields), rows.nearby.map(fields)], want, "first address payload: " + label);
        for (const row of [...rows.mine, ...rows.nearby].filter(row => row.key === address)) {
            same([row.text, row.state, row.battery, row.connected, row.trusted],
                [selected.name, selected.state, selected.battery, selected.connected, selected.trusted],
                "first address display and action agree: " + label);
            assert.equal(logic.pressAction(row.state), logic.pressAction(selected.state), "first address press agrees: " + label);
        }
    }
}

function verifyOffers(logic) {
    const uuid = id => "0000" + id + "-0000-1000-8000-00805f9b34fb";
    // VGS-2938, Dec 28. The LE address types, flags, connectability and
    // which LE address carried FDDF are assumptions. The reading gives
    // the three names, addresses, two services and the classic Class.
    const classic = "C4:A9:B8:CB:8E:85";
    const fast = "7F:5D:ED:D6:2C:A0";
    const le = "C5:A9:B8:CB:8E:86";
    const other = "5A:FA:4C:F6:61:5E";
    const name = "JBL Vibe Beam 2";
    const advert = { AddressType: "random", AdvertisingFlags: [2], Connectable: false };
    const facts = {
        [classic]: { AddressType: "public", Class: 0x00240404 },
        [fast]: { AddressType: "random", UUIDs: [uuid("fe2c")], Connectable: true },
        [le]: { ...advert, UUIDs: [uuid("fddf")] },
        [other]: advert,
    };
    const adapter = {};
    const device = (address, label) => ({ address, name: label, state: "Disconnected", adapter });
    const ads = [device(fast, name + "-GFP"), device(le, name + "-LE"), device(other, name + "-LE")];
    const rows = (devices, reading, previous = { mine: [], nearby: [] }) =>
        logic.deviceRows(devices, d => d.state, {}, previous, 0, false, reading, adapter);
    const offers = list => list.nearby.map(row => [row.key, logic.clickAction(row, false),
        logic.drawnAction(row, false)?.text, logic.deviceMenu(row, false).map(entry => entry.key)]);
    const pair = key => [key, "pair", "Pair", ["pair"]];
    const unavailable = key => [key, null, null, []];
    same(offers(rows([ads[1]], facts)), [], "dual mode advertisement");
    same(offers(rows([ads[0]], facts)), [], "Fast Pair advertisement without flags");
    same(offers(rows(ads, facts)), [], "only advertisements while searching");
    same(offers(rows(ads.concat(device(classic, name)), facts)), [pair(classic)], "one classic entry for the earbuds");
    same(offers(rows([ads[1]], { [le]: { ...facts[le], AdvertisingFlags: [6], Connectable: true } })),
        [pair(le)], "a vendor service alone does not suppress an LE-only offer");
    const unknown = rows(ads, {});
    same(offers(unknown), [unavailable(other), unavailable(fast), unavailable(le)], "unread device offers no Pair");
    same(offers(rows([{ ...ads[0], adapter: {} }], facts)), [unavailable(fast)], "another adapter cannot supply facts");
    same(offers(rows(ads, facts, unknown)), [], "a classified advertisement leaves without grace");
    same(offers(rows(ads, { ...facts, [other]: { AddressType: "random" } })), [unavailable(other)], "missing flags keep the ambiguous entry");
    same(offers(rows([ads[2]], { [other]: { ...advert, AdvertisingFlags: [0] } })),
        [unavailable(other)], "zero flags keep the ambiguous entry");
    const known = rows([{ ...ads[0], paired: true }, { ...ads[1], trusted: true }, { ...ads[2], bonded: true }], facts);
    same(known.mine.map(row => row.key).sort(), [other, fast, le], "known advertisement stays in My Devices");
    const hid = { ...advert, UUIDs: [uuid("1812")], Connectable: true };
    const devices = [device("A", "Mouse"), device("B", "Keyboard"), device("C", "LE_Keyboard"), device("D", "Keyboard")];
    const reading = { A: hid, B: hid, C: { ...advert, AdvertisingFlags: [6], Connectable: true }, D: { Connectable: true } };
    const nearby = rows(devices, reading);
    same(offers(nearby), ["A", "B", "C", "D"].map(pair), "random HID, LE-only device and ambiguous names");
    same(offers(rows([], {}, nearby)), ["A", "B", "C", "D"].map(unavailable), "vanished devices lose Pair during grace");
    same(offers(rows(devices, { ...reading, A: { ...hid, Connectable: false }, C: { Connectable: false } }, nearby)),
        [unavailable("A"), pair("B"), unavailable("C"), pair("D")], "a nonconnectable device keeps its row and loses Pair");
}

function verifyDevices(logic) {
    const device = (address, name, extra) => Object.assign({ address, name, deviceName: name, icon: "", connected: false, paired: false, bonded: false, trusted: false, pairing: false, batteryAvailable: false, battery: 0, state: "Disconnected" }, extra);
    const stateOf = d => d.state;
    const lists = logic.deviceRows([
        device("00:00:00:00:00:03", "Zed Speaker", { paired: true, icon: "audio-card" }),
        device("00:00:00:00:00:01", "Headphones", { paired: true, connected: true, state: "Connected", icon: "audio-headphones", batteryAvailable: true, battery: 0.5 }),
        device("00:00:00:00:00:02", "Keyboard", { icon: "input-keyboard" }),
        device("00:00:00:00:00:04", "00:00:00:00:00:04", {}),
        device("00:00:00:00:00:05", "", {}),
        device("00:00:00:00:00:06", "", { trusted: true }),
        device("00:00:00:00:00:07", "1b2c3d4e-0000-1000-8000-00805f9b34fb", {}),
        device("00:00:00:00:00:08", "Watch", { bonded: true }),
        device("00:00:00:00:00:09", "Pen", { pairing: true }),
    ], stateOf, {}, { mine: [], nearby: [] }, 0, false, {});
    same(lists.mine.map(r => [r.key, r.text, r.iconName, r.iconState, r.stateText]), [
        ["00:00:00:00:00:06", "00:00:00:00:00:06", "bluetooth", "off", "Not paired"],
        ["00:00:00:00:00:01", "Headphones", "headphones", "on", "Connected"],
        ["00:00:00:00:00:08", "Watch", "bluetooth", "off", "Not connected"],
        ["00:00:00:00:00:03", "Zed Speaker", "speaker", "off", "Not connected"],
    ], "your devices: paired, bonded or trusted, sorted by name, a nameless one by address");
    assert.ok(lists.mine.concat(lists.nearby).every(r => r.secondary === undefined), "no row carries its state as a second line");
    same(lists.nearby.map(r => [r.key, r.text, r.iconName, r.iconState, r.stateText, r.busy]), [
        ["00:00:00:00:00:02", "Keyboard", "keyboard", "off", "Not paired", false],
        ["00:00:00:00:00:09", "Pen", "bluetooth", "off", "Pairing…", true],
    ], "nearby: only devices that name themselves, neither an address nor a UUID");
    same(lists.mine[1].battery, 0.5, "a battery level is carried");
    assert.ok(Number.isNaN(lists.mine[3].battery), "no battery reads as none");
    same(logic.deviceAt([device("A", "x"), device("B", "y")], "B").name, "y", "deviceAt finds by address");
    same(logic.deviceAt([device("A", "x")], "C"), null, "deviceAt answers null for none");
    // Each device: whether another pairing runs, then its click, the word
    // its row draws and its menu, the entries that repeat the click marked.
    const actions = [
        ["a paired device that is connected", { paired: true, connected: true, state: "Connected" }, false, "disconnect", null, ["disconnect*"]],
        ["a paired device that is not", { paired: true }, false, "connect", null, ["connect*"]],
        ["a paired device while another pairs", { paired: true }, true, "connect", null, ["connect*"]],
        ["a trusted device that never paired", { trusted: true }, false, "pair", "Pair", ["pair*", "connect"]],
        ["a trusted device that never paired, while another pairs", { trusted: true }, true, null, null, ["connect"]],
        ["a connected device that never paired", { trusted: true, connected: true, state: "Connected" }, false, "disconnect", null, ["disconnect*", "pair"]],
        ["a nearby device", {}, false, "pair", "Pair", ["pair*"]],
        ["a nearby device while another pairs", {}, true, null, null, []],
        ["a pairing device", { pairing: true }, false, null, null, []],
        ["a connecting device", { paired: true, state: "Connecting" }, false, null, null, []],
        ["a disconnecting device", { paired: true, connected: true, state: "Disconnecting" }, false, null, null, []],
    ];
    for (const [label, extra, pairing, click, drawn, menu] of actions) {
        const built = logic.deviceRows([device("00:00:00:00:00:B1", "Subject", extra)], stateOf, {}, { mine: [], nearby: [] }, 0, false,
            { "00:00:00:00:00:B1": { Connectable: true } });
        const subject = built.mine.concat(built.nearby)[0];
        const word = logic.drawnAction(subject, pairing);
        same([logic.clickAction(subject, pairing), word === null ? null : word.text, logic.deviceMenu(subject, pairing).map(e => e.key + (e.repeats ? "*" : ""))],
            [click, drawn, menu], "actions: " + label);
    }
    const managed = trusted => logic.manageMenu(logic.deviceRows([device("00:00:00:00:00:B2", "Subject", { paired: true, trusted })], stateOf, {}, { mine: [], nearby: [] }, 0, false, {}).mine[0], false).map(e => e.key);
    same(managed(true), ["connect", "rename", "untrust", "forget"], "a trusted device's menu");
    same(managed(false), ["connect", "rename", "trust", "forget"], "an untrusted device's menu");

    const address = "00:1B:66:AA:BB:01";
    const name = "Smoke Headphones";
    const speaker = () => device(address, name, { paired: true });
    let d = speaker();
    let attempts = {};
    let action = logic.pressAction(d.state);
    assert.equal(action, "connect", "a press on Disconnected starts a connect");
    attempts = logic.attemptPressed(attempts, address, action);
    d.state = "Connecting";
    let row = logic.deviceRows([d], stateOf, attempts, { mine: [], nearby: [] }, 0, false, {}).mine[0];
    same([row.stateText, row.busy, logic.clickAction(row, false)], ["Connecting…", true, null], "Connect shows the working state at once");

    d.state = "Disconnected";
    attempts = logic.settleAttempts(attempts, logic.stateMap([d], stateOf));
    row = logic.deviceRows([d], stateOf, attempts, { mine: [], nearby: [] }, 0, false, {}).mine[0];
    same([row.stateText, row.busy, row.failed, logic.clickAction(row, false), logic.failureText(row.text)],
        ["Did not connect", false, true, "connect", name + " did not answer. Check that it is on, nearby and not connected to another device."],
        "a failed connect shows one failure sentence and connects again on a click");

    const retry = logic.attemptPressed(attempts, address, logic.pressAction(d.state));
    assert.equal(retry[address], "pending", "a retry clears a failure to pending");
    const sameRetry = logic.settleAttempts(retry, Object.fromEntries([[address, "Connecting"]]));
    assert.equal(sameRetry, retry, "settleAttempts returns the same object when nothing changes");

    d = speaker();
    attempts = logic.attemptPressed({}, address, logic.pressAction(d.state));
    d.state = "Connecting";
    action = logic.pressAction(d.state);
    assert.equal(action, null, "a press while Connecting changes nothing");
    const during = attempts;
    if (action !== null) attempts = logic.attemptPressed(attempts, address, action);
    same(attempts, during, "a press while Connecting leaves attempts unchanged");

    d.connected = true;
    d.state = "Connected";
    attempts = logic.settleAttempts(attempts, logic.stateMap([d], stateOf));
    row = logic.deviceRows([d], stateOf, attempts, { mine: [], nearby: [] }, 0, false, {}).mine[0];
    same([attempts, row.stateText, row.busy, logic.clickAction(row, false), row.failed],
        [{}, "Connected", false, "disconnect", false], "a successful connect clears the attempt");
    d.connected = false;
    d.state = "Disconnected";
    attempts = logic.settleAttempts(attempts, logic.stateMap([d], stateOf));
    row = logic.deviceRows([d], stateOf, attempts, { mine: [], nearby: [] }, 0, false, {}).mine[0];
    same([attempts, row.stateText, row.busy, row.failed, logic.clickAction(row, false)],
        [{}, "Not connected", false, false, "connect"], "a later drop by itself is not a failed connect");

    // A page pairing's follow-up connect, pressed and settled as Pane.qml
    // runs it through DeviceSections.press.
    d = speaker();
    action = logic.pairFollowUp(d.state);
    attempts = action === null ? {} : logic.attemptPressed({}, address, action);
    d.state = "Connecting";
    attempts = logic.settleAttempts(attempts, logic.stateMap([d], stateOf));
    d.state = "Disconnected";
    attempts = logic.settleAttempts(attempts, logic.stateMap([d], stateOf));
    row = logic.deviceRows([d], stateOf, attempts, { mine: [], nearby: [] }, 0, false, {}).mine[0];
    same([row.stateText, row.failed, logic.clickAction(row, false), logic.failureText(row.text)],
        ["Did not connect", true, "connect", name + " did not answer. Check that it is on, nearby and not connected to another device."],
        "a page pairing's connect that fails shows the row's failure sentence");
    same(["Disconnected", "Connecting", "Connected", "Disconnecting"].map(logic.pairFollowUp), ["connect", null, null, null],
        "a pairing's follow-up connects only a device that reads Disconnected");

    same(logic.stateMap([device("A", "A", { state: "Connected" }), device("B", "B", { state: "Disconnecting" })], stateOf),
        { A: "Connected", B: "Disconnecting" }, "stateMap names every device state");
    assert.throws(() => logic.pressAction("Future"), /device state/, "an unknown device state is refused");
}

function verifyBar(logic) {
    const on = { key: "on", on: true, text: "On" }, off = { key: "off", on: false, text: "Off" };
    const rows = [
        ["before the service published", null, 0, false, { shown: false, icon: "bluetooth", tooltip: "Bluetooth" }],
        ["on with nothing connected", on, 0, false, { shown: true, icon: "bluetooth", tooltip: "Bluetooth: On" }],
        ["on with two connected", on, 2, false, { shown: true, icon: "bluetooth-connected", tooltip: "Bluetooth: 2 connected" }],
        ["off with devices still listed connected", off, 1, false, { shown: true, icon: "bluetooth-off", tooltip: "Bluetooth: Off" }],
        ["off with Hide when off", off, 0, true, { shown: false, icon: "bluetooth-off", tooltip: "Bluetooth: Off" }],
        ["on with Hide when off", on, 0, true, { shown: true, icon: "bluetooth", tooltip: "Bluetooth: On" }],
        ["no adapter", { key: "no-adapter", on: false, text: "No Bluetooth adapter found" }, 0, false, { shown: false, icon: "bluetooth-off", tooltip: "Bluetooth: No Bluetooth adapter found" }],
        ["the service stopped", { key: "service-needed", on: false, text: "The Bluetooth service is off." }, 0, false, { shown: false, icon: "bluetooth-off", tooltip: "Bluetooth: The Bluetooth service is off." }],
    ];
    for (const [label, power, connected, hide, want] of rows) same(logic.barView(power, connected, hide), want, "bar: " + label);
}

function verifyNearby(logic) {
    const make = (key, name) => ({ address: key, name, deviceName: name, state: "Disconnected" });
    const rows = (devices, previous, now) => logic.deviceRows(devices, d => d.state, {}, previous, now, false, {});
    const devices = Array.from({ length: 32 }, (_, i) => make("radio-" + i, "Device " + i));
    let state = rows(devices, { mine: [], nearby: [] }, 0);
    const keys = state.nearby.map(r => r.key);
    const labels = state.nearby.map(r => [r.text, r.iconName]);
    for (const connection of ["Connected", "Disconnecting", "Disconnected", "Connecting"]) {
        const mineUpdate = logic.deviceRows(devices.concat([{ ...make("paired", "Speaker"), paired: true, state: connection }]), d => d.state, {}, state, 1, true, {});
        assert.equal(mineUpdate.mine[0].state, connection, "My Devices updates immediately before the Nearby interval");
        assert.strictEqual(mineUpdate.nearby, state.nearby, "My Devices publication retains the same Nearby rows");
    }
    for (let tick = 1; tick <= 200; tick++) {
        const changed = devices.map((d, i) => ({ ...d, name: "Alias " + (200 - tick) + " " + (32 - i), icon: "audio-card", rssi: -tick })).reverse();
        state = rows(changed, state, tick * 50);
        same(state.nearby.map(r => r.key), keys, "nearby keeps device order under alias and RSSI churn");
        same(state.nearby.map(r => [r.text, r.iconName]), labels, "nearby keeps its presented name and icon");
    }
    state = rows(devices.slice(1), state, 10000);
    same(state.nearby.map(r => r.key), keys, "vanished Nearby row stays through grace");
    state = rows(devices.slice(1), state, 12999);
    same(state.nearby.map(r => r.key), keys, "vanished Nearby row stays through grace");
    state = rows([make("radio-0", "Returned")].concat(devices.slice(1)), state, 12999);
    same(state.nearby[0].text, "Device 0", "a return during grace keeps its presented name");
    state = rows(devices.slice(1), state, 13000);
    state = rows(devices.slice(1), state, 16000);
    same(state.nearby.map(r => r.key), keys.slice(1), "vanished Nearby row leaves at grace expiry");
    state = rows([make("radio-0", "Returned")].concat(devices.slice(1)), state, 16500);
    same(state.nearby.map(r => r.key), keys.slice(1).concat(keys[0]), "an expired device rejoins at the end");
    same(state.nearby.at(-1).text, "Returned", "an expired device gets a new presentation");
    const paired = devices.map(d => ({ ...d, paired: d.address === "radio-1" }));
    state = rows(paired, state, 17000);
    assert.equal(state.nearby.some(r => r.key === "radio-1"), false, "pairing moves a device to My Devices without grace");
    assert.equal(state.mine.some(r => r.key === "radio-1"), true, "the paired device appears in My Devices");
    const many = Array.from({ length: 300 }, (_, i) => make("many-" + String(i).padStart(3, "0"), "Device " + i));
    state = rows(many, { mine: [], nearby: [] }, 0);
    assert.equal(state.nearby.length, 256, "retained Nearby presentation has a ceiling");
    state = rows(many.slice(1), state, 1);
    state = rows(many.slice(1), state, 3001);
    assert.equal(state.nearby.at(-1).key, "many-256", "a waiting discovery joins after capacity opens");
}

function verifyNearbyNames(logic) {
    const address = "02:56:00:00:00:0C";
    const initial = "Nearby Radio 12";
    const device = name => ({ address, name, deviceName: name, state: "Disconnected" });
    const update = (name, state, now) => logic.deviceRows(name === null ? [] : [device(name)], d => d.state, {}, state, now, false, {});
    const cases = [
        ["continuous rename", [
            [500, "Settled Nearby Radio 12", initial, "before"],
            [3499, "Settled Nearby Radio 12", initial, "before"],
            [3500, "Settled Nearby Radio 12", "Settled Nearby Radio 12", "adopt"],
        ]],
        ["candidate changes again", [
            [500, "First candidate", initial, "before"],
            [2500, "Second candidate", initial, "before"],
            [5499, "Second candidate", initial, "before"],
            [5500, "Second candidate", "Second candidate", "adopt"],
        ]],
        ["return to displayed name cancels the hold", [
            [500, "Candidate", initial, "before"],
            [1500, initial, initial, "cancel"],
            [2000, "Candidate", initial, "before"],
            [4999, "Candidate", initial, "before"],
            [5000, "Candidate", "Candidate", "adopt"],
        ]],
        ["absence restarts candidate hold", [
            [500, "Candidate", initial, "before"],
            [1000, null, initial, "gone"],
            [2500, "Candidate", initial, "before"],
            [5499, "Candidate", initial, "before"],
            [5500, "Candidate", "Candidate", "adopt"],
        ]],
        // A new MAC-only device is hidden. This retained address row is
        // reached through real deviceRows calls: named, alias lost, resolved.
        ["named to address to resolved", [
            [500, address, initial, "before"],
            [3500, address, address, "adopt"],
            [4000, "Resolved Radio", address, "before"],
            [6999, "Resolved Radio", address, "before"],
            [7000, "Resolved Radio", "Resolved Radio", "adopt"],
        ]],
    ];
    for (const [label, events] of cases) {
        let state = update(initial, { mine: [], nearby: [] }, 0);
        for (const [now, name, expected, boundary] of events) {
            state = update(name, state, now);
            same(state.nearby.map(row => row.key), [address], "Nearby rename retains its row: " + label);
            const message = boundary === "adopt" ? "Nearby adopts a settled rename at its boundary"
                : boundary === "before" ? "Nearby holds a changed name before its boundary" : "Nearby rename: " + label;
            assert.equal(state.nearby[0].text, expected, message + ": " + label);
            if (boundary === "cancel" || boundary === "gone" || boundary === "adopt")
                assert.equal(state.nearby[0].pendingName, undefined, "Nearby clears completed or interrupted name hold: " + label);
        }
    }
}

function verifyAirpods(logic) {
    const hci0 = { adapterId: "hci0" }, hci1 = { adapterId: "hci1" };
    const local = "02:00:00:00:00:01", pro = "02:00:00:00:00:02", max = "02:00:00:00:00:03";
    const fact = model => ({ Modalias: "bluetooth:v004Cp" + model + "dB087", Local: local });
    const facts = { [pro]: fact("2027"), [max]: fact("200A") };
    const device = (address, state = "Connected", adapter = hci0) => ({ address, state, adapter });
    const keys = (devices, known = facts, adapter = hci0) => plain(logic.airpodsKeys(devices, d => d.state, known, adapter));
    const proKey = ["hci0", local, pro, "2027"].join(" "), maxKey = ["hci0", local, max, "200A"].join(" ");
    for (const [label, devices, known, adapter] of [
        ["no devices", [], facts, hci0],
        ["a device that left the list", [null], facts, hci0],
        ["another device", [device("02:00:00:00:00:04")], { ...facts, "02:00:00:00:00:04": {} }, hci0],
        ["no facts", [device(pro)], {}, hci0],
        ["no searching adapter", [device(pro)], facts, null],
        ["a device on another adapter", [device(pro, "Connected", hci1)], facts, hci0],
        ["a connecting device", [device(pro, "Connecting")], facts, hci0],
        ["a disconnecting device", [device(pro, "Disconnecting")], facts, hci0],
        ["a disconnected device", [device(pro, "Disconnected")], facts, hci0],
        ["another Apple model", [device(pro)], { [pro]: fact("200E") }, hci0],
        ["another maker's product with the same number", [device(pro)], { [pro]: { Modalias: "bluetooth:v054Cp2027d0100", Local: local } }, hci0],
    ]) {
        same(keys(devices, known, adapter), [], "no AirPods to serve: " + label);
        assert.equal(logic.airpodsTarget(keys(devices, known, adapter), proKey), "", "the link leaves: " + label);
    }
    same(keys([device(max), device(pro)]), [maxKey, proKey], "connected AirPods Max and Pro 3 can be served");
    same(logic.airpodsPair(proKey), { adapter: "hci0", local, address: pro, product: "2027" }, "a key names the link's ends");
    for (const [label, current, want] of [["the first pair", "", maxKey], ["a second pair leaves the first alone", proKey, proKey], ["the pair before left", "hci1 a b 2027", maxKey]])
        assert.equal(logic.airpodsTarget([maxKey, proKey], current), want, "the pair to serve: " + label);

    const shown = (address, product, mode, battery) => ({ address, product, mode, battery });
    for (const [label, key, report, want] of [
        ["nothing yet", proKey, {}, null],
        ["a mode", proKey, { mode: "anc" }, shown(pro, "2027", "anc", {})],
        ["a mode byte airpods.py does not know", proKey, { mode: "" }, shown(pro, "2027", "", {})],
        ["the battery before the mode", proKey, { battery: { left: 0 } }, shown(pro, "2027", null, { left: 0 })],
        ["no case", proKey, { mode: "off", battery: { left: 77, right: 72 } }, shown(pro, "2027", "off", { left: 77, right: 72 })],
        ["the Max with parts", maxKey, { mode: "anc", battery: { left: 77, case: 5 } }, shown(max, "200A", "anc", {})],
        ["the Max with parts alone", maxKey, { battery: { left: 77 } }, null],
    ]) same(logic.airpodsState(key, report), want, "AirPods state: " + label);

    const values = rows => rows.map(row => row.value);
    same(values(logic.listeningModes("2027")), ["anc", "transparency", "adaptive", "off"], "Pro 3 modes");
    same(values(logic.listeningModes("200A")), ["anc", "transparency", "off"], "Max modes");
    same(values(logic.batteryParts("2027")), ["left", "right", "case"], "Pro 3 parts");
    same([logic.batteryParts("200A"), logic.listeningModes(""), logic.batteryParts("")], [[], [], []], "no parts for the Max, and nothing without AirPods");
    assert.ok(["2027", "200A"].every(product => logic.listeningModes(product).concat(logic.batteryParts(product)).every(row => row.label)), "each mode and part has a label");

    const reply = (state, mode) => /^refused: .* (reason=no-airpods|want=)/.exec(logic.listeningReply(state, mode))?.[1] ?? logic.listeningReply(state, mode);
    for (const [label, state, mode, want] of [
        ["no link", null, "anc", "reason=no-airpods"],
        ["Pro 3 adaptive", shown(pro, "2027", "anc", {}), "adaptive", "ok"],
        ["Max adaptive", shown(max, "200A", "anc", {}), "adaptive", "want="],
        ["a word that is no mode", shown(pro, "2027", "anc", {}), "anc\noff", "want="],
        ["the unknown mode", shown(pro, "2027", "", {}), "", "want="],
    ]) assert.equal(reply(state, mode), want, "listening choice: " + label);
}

function verify(logic) {
    verifyRfkill(logic);
    verifyView(logic);
    verifyServiceRow(logic);
    verifyPower(logic);
    verifyDiscovery(logic);
    verifyPairing(logic);
    verifyPrompts(logic);
    verifyDevices(logic);
    verifyNearby(logic);
    verifyNearbyNames(logic);
    verifyOffers(logic);
    verifyBar(logic);
    verifyAirpods(logic);
    verifyPlacement(logic, manifestFile);
    verifyDeviceIdentity(logic);
}

function verifyPlacement(logic, source) {
    const checked = manifest(source);
    const rows = [
        ["ready with no adapter", "ready", 0, "no-adapter", false, false],
        ["needed with no adapter", "needed", 0, "service-needed", true, true],
        ["nixos with no adapter", "nixos", 0, "service-needed", true, true],
        ["absent with no adapter", "absent", 0, "no-adapter", false, true],
        ["denied with no adapter", "denied", 0, "no-adapter", false, false],
        ["unknown with no adapter", "unknown", 0, "no-adapter", false, false],
        ["adapter listed", "needed", 1, "on", false, false],
    ];
    for (const [label, step, adapters, powerKey, buttonOpen, needsOpen] of rows) {
        const power = logic.powerView(powerInput({ adapters, powered: adapters > 0, step }));
        assert.equal(power.key, powerKey, "power key: " + label);
        const status = producer.statusRows(checked, { power: { tone: power.tone, text: power.text }, service: logic.serviceRow({ state: step, reason: "systemctl-failed" }, adapters), bluetooth: { power } });
        same(steps.detailEntries(status, running).map(entry => entry.key), ["power"], "Details keeps the power reading: " + label);
        // The reading offers no press of its own: turning the service on is
        // the step's alone.
        assert.equal(steps.detailEntries(status, running)[0].action, null, "the power reading offers no action: " + label);
        const problems = setup.setupProblems(status, [], running);
        assert.equal(problems.some(row => row.key === "service" && row.buttons.length > 0), buttonOpen, "service button matches the open service step: " + label);
        same(setup.attentionCount(problems) > 0, needsOpen, "needs attention: " + label);
    }
}

verify(load(file));

// Each control: its rule, the text it edits, the edit, and the message of
// the assertion that must fail on the copy.
const controls = [
    ["duplicate addresses keep the first payload", "if (!own(addresses, key) || (!knownDevice(addresses[key]) && knownDevice(device)))", "if (true)", "first address payload", verifyDeviceIdentity],
    ["actions prefer a known device", "if (knownDevice(device)) return device;", "if (false) return device;", "first address action identity", verifyDeviceIdentity],
    ["last release stops the helper", 'effects.push(wanted ? "start" : "stop")', 'effects.push("start")', "the last release stops even an unconfirmed start"],
    ["only the last release stops", "state.leases.length > 0", "state.leases.length > 1", "the first powered lease starts the search"],
    ["power loss stops the search", "ctx.powered && state.leases.length > 0", "state.leases.length > 0", "no search while off"],
    ["replacement stops the old search", 'return { state: state, effects: ["stop"] };', 'return { state: state, effects: [] };', "replacement stops the old search"],
    ["teardown stops the search", 'return { state: discoveryIdle(), effects: ["stop"] };', 'return { state: discoveryIdle(), effects: [] };', "teardown stops the search"],
    ["on waits for confirmed power", 'return { op: opOf("waiting", "on", false, ""), effects: [{ type: "read" }, { type: "arm", ms: POWER_WAIT_MS }] };', "return { op: powerIdle(), effects: [{ type: \"read\" }] };", "on unblocks and waits for confirmed power"],
    ["on falls back to Powered", 'if (!op.fallback) return { op: opOf("waiting", "on", true, ""), effects: [{ type: "enable" }, { type: "arm", ms: POWER_WAIT_MS }] };', 'if (!op.fallback) return failed("on", "no-power");', "on falls back to setting Powered"],
    ["the fallback's wait can fail", 'return failed("on", "no-power");', "return { op: powerIdle(), effects: [] };", "on fails after the fallback's wait"],
    ["confirmed power ends the wait", 'if (op.phase === "waiting" && seen.powered) return { op: powerIdle(), effects: [{ type: "disarm" }] };', "", "on unblocks and waits for confirmed power"],
    ["an observed power clears a failure", 'if (op.phase === "failed" && reached(op.want, seen)) return { op: powerIdle(), effects: [] };', "", "an adapter that powers up late clears the failed On"],
    ["a failed Off waits for the block", "return seen.rfkill.state === \"read\" && seen.rfkill.soft;", "return true;", "a failed Off stays while rfkill reads no block"],
    ["a failed view reads the observed power", 'view("failed", { on: input.powered, text: FAILURE_TEXT[input.op.reason] })', 'view("failed", { text: FAILURE_TEXT[input.op.reason] })', "a failed Off over a powered adapter reads the power"],
    ["off writes the soft block", 'effects: [{ type: "run", verb: "block" }], reply: "ok" };', 'effects: [{ type: "run", verb: "unblock" }], reply: "ok" };', "off writes the soft block"],
    ["a failed block fails", 'return event.code === 0 ? { op: powerIdle(), effects: [{ type: "read" }] } : failed("off", "rfkill-failed");', 'return { op: powerIdle(), effects: [{ type: "read" }] };', "a failed block fails Off"],
    ["a hard block wins", "if (read && rfkill.hard)", "if (false)", "view: a hard block wins"],
    ["a refused press writes nothing", "if (!current.canToggle) return", "if (false) return", "power refuses a hard block"],
    ["a soft block reads off", "    if (read && rfkill.soft) return view(\"off\", {});\n", "", "view: a soft block reads off"],
    ["no adapter offers the service step", 'input.step === "needed" || input.step === "nixos" ? "service-needed" : "no-adapter"', '"no-adapter"', "view: no adapter with the service step needed"],
    ["a done service step stays open", 'return { tone: "ok", text: "Running" };', 'return { tone: "warning", text: "Running", action: true };', "service row: an adapter means the service runs before the step reports"],
    ["a missing bluez offers no Review", 'action: "tools", hint:', "hint:", "service row: absent with no adapter waits for the missing tool"],
    ["a masked unit waits on the user", 'available: false,\n            hint: "The computer blocks the Bluetooth service', 'hint: "The computer blocks the Bluetooth service', "service row: denied with no adapter is not available"],
    ["an unchecked service waits on the user", 'text: "VGS could not check Bluetooth", available: false, hint: RECHECK_REASONS', 'text: "VGS could not check Bluetooth", hint: RECHECK_REASONS', "service row: probe-failed is not available until a check again"],
    ["a step with no report reads as checked", "    if (step === null) return null;\n", "    if (step === null) return { tone: \"info\", text: \"VGS could not check Bluetooth\", available: false, hint: RECHECK_HINT };\n", "service row: a step with no report is still checked"],
    ["a lasting reason promises a check again", 'available: false, hint: LASTING_HINTS[step.reason] };', 'available: false, hint: RECHECK_HINT };', "service row: systemctl-missing is not available for good hint"],
    ["an open service step loses Turn on", 'return { tone: "warning", text: "Off", action: true };', 'return { tone: "warning", text: "Off" };', "service row: needed with no adapter is an open setup step"],
    ["the power reading carries Turn on again", "var out = { key: key, on: base.on, canToggle: base.canToggle, tone: base.tone, text: base.text, shows: base.shows };", "var out = { key: key, on: base.on, canToggle: base.canToggle, tone: base.tone, text: base.text, action: true, shows: base.shows };", "view: unblocked and powered reads on"],
    ["a hint line shows its text", 'hint: current.shows === "hint" ? current.text : "",', 'hint: "",', "powerLine: a hard block is a hint"],
    ["a refused press wins the error line", 'error: problem !== "" ? problem : current.shows === "error" ? current.text : ""', 'error: current.shows === "error" ? current.text : ""', "powerLine: a refused press is an error"],
    ["any radio's soft block counts", 'soft = soft || row.soft === "blocked";', 'soft = row.soft === "blocked";', "rfkill: a block on any of two radios"],
    ["only Bluetooth radios count", 'row.type !== "bluetooth"', "false", "rfkill: another radio type is not Bluetooth"],
    ["a failed rfkill read is no reading", 'if (code !== 0) return { state: "failed", reason: "exit=" + code };', "", "rfkill: a failed run"],
    ["an ended Pair with no prompt settles", 'return { state: pairWith(state, { phase: "settling", ended: true }), effects: ["arm-clock"] };', "return { state: pairWith(state, { ended: true }), effects: [] };", "pairing fails as not-paired"],
    ["an open prompt keeps the pairing", "if (event.open > 0) return { state: pairWith(state, { ended: true }), effects: [] };", "", "a Pair that answered while a prompt is open keeps pairing"],
    ["a paired device is trusted and connected", 'effects: ["release-lease", "trust-connect", "arm-clock"]', 'effects: ["release-lease", "arm-clock"]', "a paired device is trusted and connected"],
    ["a result line clears once its time passed", 'if (state.phase === "done" || state.phase === "failed") return { state: pairIdle(), effects: [] };', "", "a done line clears once its time passed"],
    ["a failed line clears too", 'state.phase === "done" || state.phase === "failed"', 'state.phase === "done"', "a failed line clears once its time passed"],
    ["a result line arms its clock", 'effects: ["cancel-pair", "release-lease", "arm-clock"]', 'effects: ["cancel-pair", "release-lease"]', "pairing fails as canceled"],
    ["a refused agent lease fails the pairing", 'if (event.state === "refused" && pairActive(state))', "if (false)", "pairing fails as agent-busy"],
    ["one pairing at a time keeps its name", "        if (pairActive(state)) return { state: state, effects: [] };\n        if (event.absent)", "        if (event.absent)", "a second pairing keeps the first, its device and its name"],
    ["a paired event needs a pairing", "        if (!pairActive(state)) return { state: state, effects: [] };\n        return { state: pairWith(state, { phase: \"done\", reason: \"\" })", "        return { state: pairWith(state, { phase: \"done\", reason: \"\" })", "a device paired with no pairing running does nothing"],
    ["a dismissed code to type is answered true", '"passkey-display": {\n        field: "", accept: "true", dismiss: true,', '"passkey-display": {\n        field: "", accept: "true", dismiss: false,', "prompt passkey-display: its dismissal"],
    ["a dismissed cancel ends no pairing", 'field: "", accept: "true", dismiss: true, cancels: false,', 'field: "", accept: "true", dismiss: true, cancels: true,', "prompt cancel: its dismissal"],
    ["the cancel prompt's OK dismisses it", 'actions: [{ label: "OK", role: "cancel" }]', 'actions: [{ label: "OK", role: "accept" }]', "prompt cancel: an action that dismisses it"],
    ["a passkey is a number", 'case "number":\n        if (!/^[0-9]{1,6}$/.test(fieldText)) return { error: "Enter a number from 0 to 999999." };\n        return { answer: Number(fieldText) };', 'case "number":\n        return { answer: fieldText };', "prompt passkey-entry: its accept answer"],
    ["an accept that needs the field is disabled while it is blank", "enabled: !(action.needsField === true && blank)", "enabled: true", "a blank PIN disables Pair"],
    ["an empty name is refused as empty", 'if (value === "") return { refused: "empty" };', "", "an empty name is refused as empty"],
    ["a rename is held to BlueZ's length", 'if (utf8Bytes(value) > ALIAS_MAX_BYTES) return { refused: "too-long" };', "", "a long name is refused as too long"],
    ["a nameless nearby device is hidden", "if (!known && !namesItself(d) && !own(oldByKey, address)) continue;", "", "nearby: only devices that name themselves"],
    ["Nearby holds its order", "    return { mine: mine, nearby: held };", "    if (oldRows.length > 0) held.reverse();\n    return { mine: mine, nearby: held };", "nearby keeps device order under alias and RSSI churn"],
    ["Nearby holds its presentation", "                    fresh.text = old.text;", "", "nearby keeps its presented name and icon"],
    ["Nearby does not adopt a candidate at once", "if (now - pending.since < NEARBY_NAME_HOLD_MS)", "if (false)", "nearby keeps its presented name and icon"],
    ["Nearby does not freeze a settled name", "if (now - pending.since < NEARBY_NAME_HOLD_MS)", "if (true)", "Nearby adopts a settled rename at its boundary"],
    ["absence interrupts the candidate hold", "                delete missing.pendingName;\n", "", "Nearby clears completed or interrupted name hold"],
    ["My Devices leaves Nearby for its timer", "    if (mineOnly) return { mine: mine, nearby: previous.nearby };\n", "", "My Devices publication retains the same Nearby rows"],
    ["Nearby holds a vanished row", "if (now - missingSince < NEARBY_GRACE_MS)", "if (false)", "vanished Nearby row stays through grace"],
    ["Nearby expires a vanished row", "if (now - missingSince < NEARBY_GRACE_MS)", "if (true)", "vanished Nearby row leaves at grace expiry"],
    ["Nearby bounds its presentation", "held.length < NEARBY_LIMIT", "true", "retained Nearby presentation has a ceiling"],
    ["a UUID is no name", "return !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(label);", "return true;", "nearby: only devices that name themselves"],
    ["Fast Pair stays out", 'if (services.indexOf("0000fe2c" + suffix) !== -1) return "hide";', '', "Fast Pair advertisement without flags"],
    ["dual mode advertisements stay out", 'if (flags && !(flags & 4)) return "hide";', '', "dual mode advertisement"],
    ["zero flags give no evidence", 'if (flags && !(flags & 4)) return "hide";', 'if (flags !== undefined && !(flags & 4)) return "hide";', "zero flags keep the ambiguous entry"],
    ["classic evidence wins", 'if (facts.AddressType === "public" && facts.Class !== undefined) return "pair";', '', "classic entry"],
    ["HID evidence wins", 'if (services.indexOf("00001812" + suffix) !== -1) return facts.Connectable === false ? "show" : "pair";', '', "random HID"],
    ["known devices stay visible", 'var offer = known ? "pair" : nearbyOffer(d.adapter === adapter ? facts[address] : undefined);', 'var offer = nearbyOffer(d.adapter === adapter ? facts[address] : undefined);', "known advertisement"],
    ["missing evidence blocks Pair", 'if (!facts) return "show";', 'if (!facts) return "pair";', "unread device"],
    ["a bonded device is yours", "return d.paired || d.bonded || d.trusted;", "return d.paired || d.trusted;", "your devices: paired, bonded or trusted"],
    ["a pairing device reads Pairing", 'if (pairing) return "Pairing…";', "", "nearby: only devices that name themselves"],
    ["today's toggle with no state read", 'case "Connecting":\n    case "Disconnecting": return null;', 'case "Connecting": return "connect";\n    case "Disconnecting": return null;', "a press while Connecting changes nothing"],
    ["the working state", 'if (state === "Connecting") return "Connecting…";', 'if (false) return "Connecting…";', "Connect shows the working state at once"],
    ["the failure from a timed-out connect", 'if (keep && old === "pending" && state === "Disconnected") next = "failed";', 'if (false) next = "failed";', "a failed connect shows one failure sentence and connects again on a click"],
    ["today's pairing records no connect", 'function pairFollowUp(state) { return pressAction(state) === "connect" ? "connect" : null; }', "function pairFollowUp(state) { return null; }", "a page pairing's connect that fails shows the row's failure sentence"],
    ["Pair hides while another device pairs", 'return pairing || !row.pairable ? null : "pair";', 'return "pair";', "actions: a trusted device that never paired, while another pairs"],
    ["a connected device disconnects, paired or not", 'if (row.state === "Connected") return "disconnect";', 'if (row.state === "Connected" && row.paired) return "disconnect";', "actions: a connected device that never paired"],
    ["a trusted device keeps Connect in its menu", "else if (row.paired || row.trusted) entries.push", "else if (row.paired) entries.push", "actions: a trusted device that never paired"],
    ["the bar hides with Hide when off while off", "!(hideWhenOff && !power.on)", "true", "bar: off with Hide when off"],
    ["a link only to connected AirPods", 'if (device.adapter !== adapter || stateOf(device) !== "Connected") continue;', "if (device.adapter !== adapter) continue;", "no AirPods to serve: a connecting device"],
    ["the bar shows connected only while on", "var linked = power.on && connected > 0;", "var linked = connected > 0;", "bar: off with devices still listed connected"],
];

function failsWith(mutantFile, message, check = verify) {
    try {
        check(load(mutantFile));
    } catch (e) {
        if (!(e instanceof assert.AssertionError)) return "threw " + e.constructor.name + ": " + e.message;
        return e.message.includes(message) ? "" : "failed elsewhere: " + e.message.split("\n")[0];
    }
    return "passed";
}

try {
    const source = fs.readFileSync(file, "utf8");
    for (const [label, needle, replacement, message, check] of controls) {
        const count = source.split(needle).length - 1;
        assert.equal(count, 1, "control pattern occurs once: " + label);
        const mutant = path.join(scratch, "BluetoothLogic.js");
        const changed = source.replace(needle, () => replacement);
        assert.notEqual(changed, source, "control changes the source: " + label);
        fs.writeFileSync(mutant, changed);
        const outcome = failsWith(mutant, message, check);
        assert.equal(outcome, "", "control " + JSON.stringify(label) + " must fail on " + JSON.stringify(message));
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}

const manifestScratch = path.join(os.tmpdir(), "test-bluetooth-manifest-" + process.pid);
fs.rmSync(manifestScratch, { recursive: true, force: true });
fs.mkdirSync(manifestScratch, { recursive: true });
try {
    const mutant = path.join(manifestScratch, "manifest.json");
    const doc = JSON.parse(fs.readFileSync(manifestFile, "utf8"));
    doc.status.power.action = { label: "Turn on the service", system: "service-bluetooth" };
    fs.writeFileSync(mutant, JSON.stringify(doc, null, 2));
    let failed = false;
    try {
        verifyPlacement(load(file), mutant);
    } catch (e) {
        failed = true;
    }
    assert.ok(failed, "control \"power action in manifest\": the placement check passed with the action back on power");
} finally {
    fs.rmSync(manifestScratch, { recursive: true, force: true });
}

console.log("test-bluetooth-logic: ok controls=" + (controls.length + 1));
