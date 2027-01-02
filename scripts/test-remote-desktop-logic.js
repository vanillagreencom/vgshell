#!/usr/bin/env node
// Whom the notice at the end of remote sessions names.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const remote = load(path.join(__dirname, "..", "shell", "plugins", "vgs.remote-desktop", "Remote.js"));
const peer = (name, address) => ({ name, address });

assert.match(remote.disconnected({ peers: [peer("Anna", "192.0.2.7")] }), /^Anna was /);
assert.match(remote.disconnected({ peers: [peer("", "192.0.2.7")] }), /^192\.0\.2\.7 was /);
assert.match(remote.disconnected({ peers: [peer("Anna", "192.0.2.7"), peer("Ben", "192.0.2.8"), peer("", "192.0.2.9")] }), /^3 computers were /);

const root = path.join(__dirname, "../shell/plugins/vgs.remote-desktop");
const service = fs.readFileSync(path.join(root, "Service.qml"), "utf8");
const signIn = fs.readFileSync(path.join(root, "tui/sign-in.sh"), "utf8");
const plugin = load(path.join(__dirname, "../shell/Core/PluginLogic.js"));
const manifest = require(path.join(root, "manifest.json"));
for (const state of ["ready", "needed", "nixos", "denied", "absent", "unknown"]) {
    const step = remote.sshStep(true, state);
    const text = remote.hostingText(true, state, true, "");
    assert.ok(plugin.statusWrite(manifest, {}, "ssh", step).ok, state + " SSH step");
    if (step.hint) assert.ok(plugin.hintFits(step.hint), state + " SSH hint");
    assert.ok(plugin.statusWrite(manifest, {}, "hostingProblem", text || null).ok, state + " hosting");
}
for (const [state, recovery] of [
    ["denied", /blocks.*SSH server.*Check the SSH service/i],
    ["unknown", /could not read.*Settings/i]
]) {
    const step = remote.sshStep(true, state);
    assert.equal(step.available, false);
    assert.equal(step.action, undefined);
    assert.match(step.hint, recovery);
    const text = remote.hostingText(true, state, true, "");
    assert.match(text, recovery);
    assert.ok(text.length <= 200);
}
for (const state of ["needed", "nixos"]) {
    assert.equal(remote.sshStep(true, state).action, true);
    assert.match(remote.hostingText(true, state, true, ""), /Turn on SSH/);
}
assert.equal(remote.sshStep(true, "absent").action, "tools");
assert.equal(remote.sshStep(false, "unknown").hidden, true);
assert.equal(remote.sshStep(true, ""), null);
assert.equal(remote.hostingText(true, "ready", true, ""), "");

const calls = [];
const view = {
    profiles: [], Qt: { callLater() {} },
    shell: { run: { detached: argv => { calls.push(argv); return "ok"; } } },
    refuse: (key, message) => message
};
for (const name of ["connect", "checked"])
    vm.runInNewContext(service.match(new RegExp("    function " + name + "\\([^]*?\\n    \\}"))[0], view);
assert.match(view.connect("gone"), /no longer.*add.*Remote desktop/i);
const check = { profile: { name: "fixture", host: "studio" }, viewer: ["viewer"] };
assert.match(view.checked(check, { status: 0, code: 1 }), /no remote desktop server.*install gliff/i);
assert.equal(calls.length, 0);
for (const completion of [null, { status: 1, code: 1 }, { status: 0, code: 255 }])
    assert.equal(view.checked(check, completion), "ok");
assert.equal(calls.length, 3);
view.shell.run.detached = () => "refused: private-detail";
const launch = view.checked(check, null);
assert.match(launch, /could not start gliff.*try again/i);
assert.doesNotMatch(launch, /private-detail/);
assert.match(signIn, /public key .*private key.*Nothing was changed.*Check/i);
assert.match(signIn, /link to a file.*Nothing was changed.*Check/i);
assert.match(signIn, /no SSH agent.*start an SSH agent.*Set up sign-in/i);
assert.match(signIn, /SSH agent did not take.*Set up sign-in/i);
assert.match(signIn, /key was not copied.*Set up sign-in/i);
assert.match(signIn, /still cannot sign in.*with its key.*Check.*Set up sign-in/i);
console.log("test-remote-desktop-logic: ok");
