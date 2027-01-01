#!/usr/bin/env node
// Whom the notice at the end of remote sessions names.
"use strict";
const assert = require("node:assert/strict");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const remote = load(path.join(__dirname, "..", "shell", "plugins", "vgs.remote-desktop", "Remote.js"));
const peer = (name, address) => ({ name, address });

assert.match(remote.disconnected({ peers: [peer("Anna", "192.0.2.7")] }), /^Anna was /);
assert.match(remote.disconnected({ peers: [peer("", "192.0.2.7")] }), /^192\.0\.2\.7 was /);
assert.match(remote.disconnected({ peers: [peer("Anna", "192.0.2.7"), peer("Ben", "192.0.2.8"), peer("", "192.0.2.9")] }), /^3 computers were /);

console.log("test-remote-desktop-logic: ok");
