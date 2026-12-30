#!/usr/bin/env node
// The two helper contracts, including unresolved starts and late frames.
// Neither helper runs. The real service's stdin and lifetimes are exercised
// in the screen-mirroring sandbox row.
"use strict";
const assert = require("node:assert/strict");
const path = require("node:path");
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

for (const [bestFor, delay, latency] of [["film", 1200, "800"], ["desktop", 500, "500"]]) {
    for (const sound of ["tv", "local"]) {
        const settings = { bestFor, sound };
        assert.deepEqual(plain(logic.castStart(sony, settings)),
            { cmd: "start", device: sony.id, protocol: "chromecast", audio: sound, fps: 60, delay });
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
for (const source of ["window", "area", "unknown", undefined])
    assert.equal(logic.survivesLock("mirroring", source), false);
assert.equal(logic.survivesLock("mirroring", "screen"), true);
assert.equal(logic.survivesLock("connecting", "screen"), false);
const privacy = "Anyone near the TV can see what you share.";
assert.equal(logic.sharingNotice(logic.survivesLock("mirroring", "screen")), privacy);
assert.equal(logic.sharingNotice(logic.survivesLock("mirroring", "unknown")), privacy + " Mirroring stops when the screen locks.");
assert.equal(logic.mayRetry(2, 29999, false, true), true);
assert.equal(logic.mayRetry(3, 9000, false, true), false);
assert.equal(logic.mayRetry(0, 30000, false, true), false);
assert.equal(logic.mayRetry(0, 1, true, true), false);
assert.equal(logic.mayRetry(0, 1, false, false), false);

const sent = [];
const owner = { sendPin: value => { sent.push(value); return true; } };
logic.attach(owner);
for (const pin of ["123", "12345", "123\n", 1234]) assert.equal(logic.submitPin(pin), false);
assert.equal(logic.submitPin("0123"), true);
logic.release(owner);
assert.equal(logic.submitPin("0123"), false);
assert.deepEqual(sent, ["0123"]);
console.log("screen mirroring: helper contracts, stop, lock, retry and PIN checks passed");
