#!/usr/bin/env node
// The two helper contracts, including unresolved starts and late frames, and
// what an observed Cast attempt tells its consumer. Neither helper runs. The
// real service's stdin and lifetimes are exercised in the screen-mirroring
// sandbox row, and Capture's real picker and PipeWire in the Extend row.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const logic = load(path.join(__dirname, "..", "shell", "plugins", "vgs.screen-mirroring", "MirroringLogic.js"));
const plain = value => JSON.parse(JSON.stringify(value));

const sony = { id: "chromecast:abc", name: "Living Room TV", model: "Sony BRAVIA",
    protocol: "chromecast", protocols: ["airplay", "chromecast"] };
const roku = { id: "airplay:aa:bb:cc:dd:ee:ff", name: "Hotel Roku", model: "Roku Streaming Stick",
    protocol: "airplay", protocols: ["airplay"] };
const combined = { ...roku, protocol: "dlna", protocols: ["airplay", "dlna"] };
const discovery = logic.castLine(JSON.stringify({
    event: "state", session: null, devices: [combined,
        { ...combined, id: "dlna:abc", protocols: ["dlna"] },
        { ...combined, id: "sonos:abc", protocol: "sonos", protocols: ["sonos"] },
        { ...combined, id: "airplay:abc", protocols: ["dlna"] }]
}));
assert.deepEqual(plain(discovery.devices), [
    { id: roku.id, name: roku.name, model: roku.model, protocol: "airplay" }
], "protocol 9 keeps AirPlay on a combined receiver and excludes non-mirrors");

for (const [protocol, version, ok] of [
    [8, "0.4.0", true], [9, "0.5.0", true], [9, "1.0.0", true], [7, "0.4.0", false],
    [8, "0.3.9", false], [8, "0.4", false], ["8", "0.4.0", false]
]) {
    const report = logic.castLine(JSON.stringify({ event: "check", protocol, version }));
    assert.equal(report.ok, ok, "version and protocol floor");
    assert.equal(report.freshPicker, (protocol === 8 && version === "0.4.0")
        || (protocol === 9 && version === "0.5.0"), "only the verified helpers prove a fresh start");
}
for (const line of ["", "{", "null", "{\"event\":\"state\"}", "{\"event\":\"restoreToken\",\"token\":\"private\"}"])
    assert.equal(logic.castLine(line), null);
const snapshot = logic.castLine(JSON.stringify({
    event: "state", devices: [sony, sony, roku, null, { ...roku, protocols: ["airplay", "chromecast"] }],
    noCast: ["Android TV"], session: null, token: "private"
}));
assert.deepEqual(plain(snapshot.devices), [
    { id: sony.id, name: sony.name, model: sony.model, protocol: "chromecast" },
    { id: roku.id, name: roku.name, model: roku.model, protocol: "airplay" }
]);
assert.equal(snapshot.noCast, "Android TV");
assert.equal(logic.devices(Array.from({ length: 100 }, (_, id) => ({ ...sony, id: "chromecast:" + id }))).length, 64);

for (const [code, problem] of [
    ["avahi", "discovery"], ["missingDependency", "missing"], ["busy", "busy"],
    ["deviceNotFound", "unreachable"], ["encoderMissing", "encoder"], ["portalDenied", "cancelled"],
    ["authorizationTimeout", "timeout"], ["launchRefused", "refused"], ["deviceLost", "lost"],
    ["receiverStopped", "receiverStopped"], ["pipelineFailed", "failed"], ["__proto__", "failed"]
]) {
    const event = logic.castLine(JSON.stringify({ event: "error", code, detail: "private" }));
    assert.deepEqual(plain(event), { kind: "error", problem });
}
assert.equal(logic.castLine('{"event":"warning","code":"soundOnBoth"}').kind, "warning");

const pending = { device: sony.id, phase: "starting", since: "2026-12-29T06:29:00Z", owner: "fixture" };
const casting = { device: sony.id, kind: "mirror", phase: "casting" };
for (const [session, seen, phase, next] of [
    [null, false, "connecting", ""], [pending, false, "connecting", "connecting"],
    [{ ...casting, phase: "authorizing" }, true, "connecting", "authorizing"],
    [casting, true, "connecting", "mirroring"], [null, true, "mirroring", "ended"],
    [casting, true, "stopping", ""], [null, true, "stopping", ""],
    [{ ...casting, device: "other" }, true, "connecting", ""]
]) assert.equal(logic.castPhase(session, sony.id, seen, phase), next);

// Each mode reads its own Best for, with the other mode's set to the rival.
for (const [bestFor, rival, delay, latency] of [["film", "desktop", 1200, "800"], ["desktop", "film", 500, "500"]]) {
    for (const sound of ["tv", "local"]) {
        const settings = { bestFor, extendBestFor: rival, sound };
        const start = { cmd: "start", device: sony.id, protocol: "chromecast", audio: sound, fps: 60, delay };
        assert.deepEqual(plain(logic.castStart(sony, settings, false)), start);
        assert.deepEqual(plain(logic.castStart(sony, { bestFor: rival, extendBestFor: bestFor, sound }, true)), start);
        const args = ["-target-latency-ms", latency, "-resolution", "max", "-fps", "60", "-port-range", "60000-60002"];
        if (sound === "local") args.push("-no-audio");
        assert.deepEqual(plain(logic.airplayArgs(settings)), args);
    }
}

const prompt = "Enter the PIN shown on the receiver: ";
for (let offset = 1; offset < prompt.length; offset++) {
    const prefix = logic.prompt("", prompt.slice(0, offset));
    assert.equal(logic.prompt(prefix, prompt.slice(offset)), "code");
}
assert.equal(logic.prompt("", "Enter the receiver's configured password: "), "unsupported");
const stamp = "2026/12/29 06:29:00 ";
for (const [line, event] of [
    ["connected to: Hotel Roku", "connecting"], ["using saved credentials (file)", "saved"],
    ["screen capture started at 1920x1080 using h264", "connecting"],
    ["mirror session ready (data port: 7001)", "mirroring"],
    ["streaming error: write tcp: connection reset by peer", "lost"],
    ["streaming error: video data channel closed: EOF", "lost"],
    ["streaming error: capture: EOF", ""],
    ["streaming error: encoder failed", ""], ["stream ended", "ended"],
    ["pairing failed: private", "pairing"], ["pair-verify with saved creds failed: private", "unverified"],
    ["warning: audio capture failed: private", "audio"], ["audio streaming error: private", "audio"],
    ["debug: private", ""]
]) assert.equal(logic.airplayLine(stamp + line), event);
assert.equal(logic.airplayLine("unreachable"), "unreachable");
assert.equal(logic.airplayLine("unavailable"), "unavailable");
// A problem word with no message of its own leaves the menu silent.
const ends = ["displays", "failed", "lost", "locked", "bar", "receiverStopped", "timeout", "unreachable",
    "refused", "encoder", "missing", "busy"];
for (const extending of [false, true]) {
    const problems = ends.concat(extending ? ["picker"] : ["fillLost"]).map(problem => logic.message({ problem, name: "TV", extending }));
    assert.ok(problems.every(text => text !== ""), "each sender end has a message");
    assert.equal(new Set(problems).size, problems.length, "each sender end has its own message");
    // Naming the other mode would describe a session the user did not start.
    const other = extending ? /mirror/i : /extend/i;
    for (const text of problems.concat(Object.values(logic.words(extending)), logic.sharingNotice(extending, false)))
        assert.doesNotMatch(text, other, "a text names only its own mode");
}
// Each row is one cause, then the same cause with every later one added.
const blocks = [
    [["airplay", false, true, true], ["airplay", true, false, false]],
    [["chromecast", true, true, true], ["chromecast", true, false, false]],
    [["chromecast", false, false, true], ["chromecast", false, false, false]],
    [["chromecast", false, true, false]]
].map(row => row.map(block => logic.extendBlock(...block)));
assert.equal(logic.extendBlock("chromecast", false, true, true), "", "a fresh Google Cast start with a picker can extend");
for (const [reason, ...later] of blocks) {
    assert.notEqual(reason, "", "each cause locks the TV");
    for (const other of later) assert.equal(other, reason, "a later cause does not replace an earlier one");
}
assert.equal(new Set(blocks.map(row => row[0])).size, blocks.length, "each cause has its own reason");
for (const source of ["window", "area", "unknown", undefined])
    assert.equal(logic.survivesLock("mirroring", source), false);
assert.equal(logic.survivesLock("mirroring", "screen"), true);
assert.equal(logic.survivesLock("connecting", "screen"), false);
const privacy = "Anyone near the TV can see what you share.";
assert.equal(logic.sharingNotice(false, logic.survivesLock("mirroring", "screen")), privacy);
assert.equal(logic.sharingNotice(false, logic.survivesLock("mirroring", "unknown")), privacy + " Mirroring stops when the screen locks.");
assert.equal(logic.mayRetry(2, 29999, false, true), true);
assert.equal(logic.mayRetry(3, 9000, false, true), false);
assert.equal(logic.mayRetry(0, 30000, false, true), false);
assert.equal(logic.mayRetry(0, 1, true, true), false);
assert.equal(logic.mayRetry(0, 1, false, false), false);

const sent = [];
const chosen = [];
const owner = { choose: (id, mode) => chosen.push([id, mode]), sendPin: value => { sent.push(value); return true; } };
logic.attach(owner);
for (const pin of ["123", "12345", "123\n", 1234]) assert.equal(logic.submitPin(pin), false);
assert.equal(logic.submitPin("0123"), true);
logic.choose(sony.id, "extend");
assert.deepEqual(chosen, [[sony.id, "extend"]], "the chosen mode reaches the service");
logic.release(owner);
assert.equal(logic.submitPin("0123"), false);
assert.deepEqual(sent, ["0123"]);

// ShareSession's own functions and its reading of each node, over a graph
// and a portal the case moves by hand. Core's lease is one counter.
const shareSource = fs.readFileSync(path.join(__dirname, "..", "shell", "plugins", "vgs.capture", "ShareSession.qml"), "utf8");
const leased = "VGS-EXTEND-1-2-3";
const portal = { state: "ready", epoch: "t 1" };
function attemptWorld(mode) {
    const heard = [], later = [], handed = [];
    const timer = () => ({ interval: 0, running: false, restart() { this.running = true; }, stop() { this.running = false; } });
    const world = { heard, handed, released: 0, console, session: null, sourceAttempt: null, queuedSourceProbe: null, toolsMissing: [],
        boundSourceNodes: [], configurer: { running: false }, setup: { sourceProbe: null }, Pipewire: { ready: true, nodes: { values: [] } },
        sourceDeadline: timer(), epochCheck: timer(), deadline: timer(), Qt: { callLater: call => later.push(call) },
        begun() {}, handOff: (id, output) => { handed.push([id, output]); return false; },
        shell: { surfaces: { hide() {}, summon: () => "ok" } },
        // The picker's probe answers when the case says so.
        check() { world.setup.sourceProbe = world.queuedSourceProbe; world.queuedSourceProbe = null; } };
    world.root = world;
    let candidates = [];
    const reading = /\n    readonly property var sourceReadings: ([\s\S]*?\n    \}\))\n/.exec(shareSource);
    assert.ok(reading, "ShareSession reads its candidates");
    Object.defineProperty(world, "sourceReadings", { get: () => vm.runInContext(reading[1], world) });
    Object.defineProperty(world, "sourceCandidates", { get: () => candidates, set: rows => { candidates = rows; world.inspectSourceReadings(); } });
    vm.createContext(world);
    for (const name of ["observeSource", "endSourceAttempt", "loseProof", "publishSource", "probeSource", "recheckSource",
        "receiveSourceProbe", "readSourceRegistry", "bindSourceNodes", "inspectSourceReadings", "begin", "result", "cancel", "choose"]) {
        const found = new RegExp("\\n    (function " + name + "\\([^\\n]*\\n[\\s\\S]*?\\n    \\})\\n").exec(shareSource);
        assert.ok(found, "ShareSession has " + name);
        vm.runInContext(found[1], world);
    }
    const settle = () => { while (later.length > 0) later.shift()(); };
    Object.assign(world, {
        probe(answer) { const asked = world.setup.sourceProbe; world.setup.sourceProbe = null; world.receiveSourceProbe(asked, answer); settle(); },
        graph(...nodes) { world.Pipewire.nodes.values = nodes; world.readSourceRegistry(); settle(); },
        read(node) { node.ready = true; world.inspectSourceReadings(); settle(); },
        expire() { assert.ok(world.sourceDeadline.running, "a deadline runs");
            vm.runInContext(/id: sourceDeadline; onTriggered: (.*) \}\n/.exec(shareSource)[1], world); settle(); },
        // The check a doubted proof waits for.
        recheck() { assert.ok(world.epochCheck.running, "a check is due"); world.recheckSource(); },
        pick(id, output) {
            assert.equal(world.begin(JSON.stringify({ id, windows: [], remember: false })), "ok");
            assert.equal(world.choose(JSON.stringify({ id, choice: { type: "screen", output } })), "ok");
            return JSON.parse(world.result(id)).choice.output;
        }
    });
    world.release = world.observeSource(output => heard.push(["ready", output]),
        source => heard.push(source === null ? "unproved" : source.output), null,
        mode === "extend" ? done => { world.lease = done; return () => { world.released++; }; } : null,
        mode === "extend" ? cause => heard.push(["ended", cause]) : null);
    if (mode === "extend") world.lease("active", leased);
    return world;
}
const video = name => ({ audio: null, ready: false, properties: { "media.name": name } });
// The picker shares the TV's own screen, and its stream is proved.
function proved(mode) {
    const world = attemptWorld(mode);
    world.probe(portal);
    world.pick("own", leased);
    world.stream = video("xdph-streaming-1");
    world.graph(world.stream);
    world.read(world.stream);
    world.probe(portal);
    assert.deepEqual(plain(world.heard.splice(0)).slice(-1), [leased], mode + " proves the picked screen");
    return world;
}

// Each doubt about a proved source. Mirror's attempt ends with its proof.
// Extend goes on: `back` says whether a later reading proves it again.
const doubts = {
    "an unread node beside the stream": { mirror: true, back: true, act: w => { w.other = video("gst"); w.graph(w.stream, w.other); }, then: w => w.read(w.other) },
    "a probe without an answer": { back: true, act: w => { w.recheckSource(); w.probe(null); }, then: w => { w.recheck(); w.probe(portal); } },
    "a probe past its deadline": { back: true, act: w => { w.recheckSource(); w.expire(); }, then: w => { w.probe(null); w.recheck(); w.probe(portal); } },
    "a restarted portal": { act: w => { w.recheckSource(); w.probe({ state: "ready", epoch: "t 2" }); }, then: w => { w.recheckSource(); assert.equal(w.setup.sourceProbe, null); } },
    "a second stream": { act: w => { w.other = video("xdph-streaming-2"); w.graph(w.stream, w.other); w.read(w.other); }, then: w => w.graph(w.stream) },
    "a node that left unread": { act: w => { w.graph(w.stream, video("gst")); w.graph(w.stream); }, then: w => w.graph(w.stream) },
    "another app's share": { act: w => { assert.equal(w.pick("call", "DP-1"), "DP-1"); assert.deepEqual(w.handed.slice(-1), [["call", "DP-1"]]); },
        then: w => assert.equal(w.pick("later", "DP-1"), "DP-1") }
};
const leaseEnds = {
    "Stop": [w => w.release(), []],
    "the stream leaves": [w => w.graph(), [["ended", ""]]],
    "a screen is added": [w => w.lease("revoked", "displays"), [["ended", "displays"]]]
};
for (const [label, doubt] of Object.entries(doubts)) {
    const mirror = proved("mirror");
    doubt.act(mirror);
    assert.equal(mirror.heard[0], "unproved", "Mirror loses its proof at " + label);
    assert.equal(mirror.sourceAttempt !== null, doubt.mirror === true, "Mirror's attempt after " + label);
    for (const [end, [act, heard]] of Object.entries(leaseEnds)) {
        const world = proved("extend");
        doubt.act(world);
        assert.deepEqual(world.heard.splice(0), ["unproved"], "Extend is unproved, not ended, at " + label);
        doubt.then(world);
        assert.deepEqual(world.heard.splice(0), doubt.back ? [leased] : [], "the proof of Extend after " + label);
        assert.equal(world.released, 0, "Extend keeps its display at " + label);
        act(world);
        assert.deepEqual(plain(world.heard), heard, end + " after " + label);
        assert.equal(world.released, 1, end + " releases the display after " + label);
        assert.equal(world.sourceAttempt, null, end + " ends the attempt after " + label);
    }
}

// Before the stream opens, each doubt ends Extend, with the cause it has.
const early = {
    "the user closes the picker": [w => { w.begin('{"id":"own","windows":[],"remember":false}');
        vm.runInContext(/handle\("share-close", arg => (.*)\);\n/.exec(shareSource)[1], Object.assign(w, { pending: true, arg: '{"id":"own"}' })); }, "cancelled"],
    "the picker's deadline": [w => w.expire(), "timeout"],
    "a competing picker": [w => { w.begin('{"id":"own","windows":[],"remember":false}'); w.begin('{"id":"call","windows":[],"remember":false}'); }, ""],
    "another screen is chosen": [w => { w.begin('{"id":"own","windows":[],"remember":false}');
        assert.equal(w.choose('{"id":"own","choice":{"type":"screen","output":"DP-1"}}'), "refused: share=wrong-output"); }, ""]
};
for (const [label, [act, cause]] of Object.entries(early)) {
    const world = attemptWorld("extend");
    world.probe(portal);
    act(world);
    assert.deepEqual(plain(world.heard), [["ready", leased], ["ended", cause]], label);
    assert.equal(world.released, 1, label + " releases the display");
}
console.log("screen mirroring: helper contracts, source proof, stop, lock, retry and PIN checks passed");
