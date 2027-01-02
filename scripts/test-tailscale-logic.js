#!/usr/bin/env node
// The Tailscale section's decisions under the same loader as QML, over the
// `tailscale status --json` shapes in scripts/fixtures/tailscale/: running,
// stopped, logged out, a tailnet with Mullvad nodes and the design's
// stand-in tailnet (sheet.json), the CLI's access-denied and service-off
// texts, the `switch --list --json` arrays and the `exit-node suggest`
// texts the packaged CLI prints. The field names are the ones one
// read of a live tailnet gave; every name, address, key and account is
// made up. Every mutation changes production behavior; the suite must
// turn red on it.
// loads: scripts/fixtures/tailscale/* -- the cases name their fixtures
// loads: shell/plugins/vgs.tailscale/bin/second-network -- the test runs the plugin helper
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { load } = require("../bin/lib/qml-library.js");
const PageReference = load(path.join(__dirname, "../shell/Commons/PageReference.js"));
const file = path.join(__dirname, "../shell/plugins/vgs.tailscale/TailscaleLogic.js");
const commons = { "qs.Commons 1.0": { SettingValues: load(path.join(__dirname, "../shell/Commons/SettingValues.js")) } };
const core = load(path.join(__dirname, "../shell/Core/PluginLogic.js"));
const manifest = JSON.parse(fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.tailscale/manifest.json"), "utf8"));
// The manifest as the core judges it, which the status judge reads.
const judged = core.validateManifest(manifest, path.join(__dirname, "../shell/plugins/vgs.tailscale")).manifest;
const serviceSource = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.tailscale/Service.qml"), "utf8");
const fixtures = path.join(__dirname, "fixtures/tailscale");
const text = name => fs.readFileSync(path.join(fixtures, name), "utf8");
// The core's ceiling for one plugin's published status
// (PluginLogic.STATUS_MAX_BYTES).
const STATUS_MAX_BYTES = core.STATUS_MAX_BYTES;
const plain = value => JSON.parse(JSON.stringify(value));

function suite(logic, service = serviceSource) {
    const read = name => plain(logic.snapshot(0, text(name), ""));
    const running = read("running.json");
    const mullvad = read("mullvad.json");
    // The devices the views draw from a read, with the STARRED node IDs.
    const devicesOf = (snapshot, starred = []) => plain(logic.devices(snapshot.peerRows, starred));

    // The recorded shapes.
    assert.equal(running.state, "running");
    assert.deepEqual(running.device, { name: "desk", address: "100.64.0.1", dnsName: "desk.tail-fixture.ts.net" });
    assert.equal(running.tailnet, "fixture.example");
    assert.equal(running.account, "owner@fixture.example");
    assert.deepEqual(running.exit, { id: "nFIXTURE0002CNTRL", name: "gateway" });
    assert.deepEqual(devicesOf(running).rows.map(row => [row.name, row.online]),
        [["100.64.0.4", true], ["attic box", true], ["gateway", true], ["laptop", true], ["backup", false]]);
    assert.equal(devicesOf(running).count, 5);
    const stopped = read("stopped.json");
    assert.equal(stopped.state, "stopped");
    assert.equal(stopped.exit, null);
    const loggedOut = read("logged-out.json");
    assert.equal(loggedOut.state, "signed-out");
    assert.deepEqual([devicesOf(loggedOut).rows, loggedOut.exitNodes.own, loggedOut.exitNodes.countries, loggedOut.account, loggedOut.tailnet], [[], [], [], "", ""]);
    assert.equal(plain(logic.snapshot(1, "", text("service-off.txt"))).state, "service-off");
    for (const [code, stdout] of [[1, ""], [-1, text("running.json")], [0, "not json"], [0, "[]"], [0, '{"BackendState":"Future"}']])
        assert.equal(logic.snapshot(code, stdout, "").state, "unavailable");

    // The exit-node target rule: the DNS name, else the host name, else
    // the first IPv4; a Mullvad node's IPv4; never the peer id.
    const mullvadTag = ["tag:mullvad-exit-node"];
    for (const [peer, want] of [
        [{ ID: "nA", DNSName: "gateway.tail-fixture.ts.net.", HostName: "gateway", TailscaleIPs: ["100.64.0.2"] }, "gateway.tail-fixture.ts.net"],
        [{ ID: "nB", DNSName: "", HostName: "attic box", TailscaleIPs: ["100.64.0.3"] }, "attic box"],
        [{ ID: "nC", DNSName: "", HostName: "", TailscaleIPs: ["fd7a:115c:a1e0::4", "100.64.0.4"] }, "100.64.0.4"],
        [{ ID: "nD", DNSName: "se-sto-wg-011.mullvad.ts.net.", HostName: "se-sto-wg-011", Tags: mullvadTag, TailscaleIPs: ["fd7a:115c:a1e0::b", "100.64.0.11"] }, "100.64.0.11"],
        [{ ID: "nE", DNSName: "ch-zrh-wg-012.mullvad.ts.net.", Tags: mullvadTag, TailscaleIPs: ["fd7a:115c:a1e0::c"] }, ""],
        [{ ID: "nF", TailscaleIPs: null }, ""]
    ]) assert.equal(logic.exitTarget(peer), want, "target of " + peer.ID);
    assert.deepEqual(running.exitNodes.own.map(row => [row.id, row.target, row.active]), [
        ["nFIXTURE0004CNTRL", "100.64.0.4", false], ["nFIXTURE0003CNTRL", "attic box", false],
        ["nFIXTURE0002CNTRL", "gateway.tail-fixture.ts.net", true]
    ]);
    // One Mullvad node a city: the one in use, else the highest ranked.
    assert.deepEqual(mullvad.exitNodes.own.map(row => [row.id, row.target]), [["nFIXTURE0002CNTRL", "gateway.tail-fixture.ts.net"]]);
    assert.deepEqual(mullvad.exitNodes.countries.map(country => [country.name, country.cities.map(city => [city.id, city.target, city.name])]), [
        ["Sweden", [["nFIXTURE0011CNTRL", "100.64.0.11", "Stockholm"]]], ["Switzerland", [["nFIXTURE0013CNTRL", "100.64.0.13", "Zurich"]]]
    ]);
    assert.deepEqual(mullvad.exit, { id: "nFIXTURE0013CNTRL", name: "Zurich, Switzerland" });
    assert.deepEqual(devicesOf(mullvad).rows.map(row => row.name), ["gateway", "laptop"]);
    const unaddressed = plain(logic.exitNodes([{ ID: "nG", ExitNodeOption: true, Tags: mullvadTag, TailscaleIPs: ["fd7a:115c:a1e0::d"] }]));
    assert.deepEqual(unaddressed, { own: [], countries: [], cityCount: 0, targets: {}, exit: null });
    const listedNodes = snapshot => snapshot.exitNodes.own.concat(...snapshot.exitNodes.countries.map(country => country.cities));
    for (const snapshot of [running, mullvad]) {
        const data = { state: "running", targets: snapshot.targets, accounts: [] };
        for (const node of listedNodes(snapshot)) {
            assert.notEqual(node.target, node.id);
            const argv = plain(logic.command({ kind: "exit-node", id: node.id }, data)).argv;
            assert.deepEqual(argv, ["tailscale", "set", "--exit-node=" + node.target]);
            assert.equal(argv.join(" ").includes(node.id), false, "the peer id reached the argv of " + node.id);
        }
    }

    // The design's stand-in tailnet (sheet.json): own exit nodes, Mullvad
    // by country then city with each country's best node, and the peers.
    const sheet = read("sheet.json");
    assert.deepEqual(sheet.exitNodes.own, [
        { id: "nSHEET0003CNTRL", target: "attic-nas.tail-fixture.ts.net", name: "attic-nas", os: "linux", icon: "laptop", online: true, active: false },
        { id: "nSHEET0002CNTRL", target: "gateway.tail-fixture.ts.net", name: "gateway", os: "linux", icon: "server", online: true, active: false }
    ]);
    assert.deepEqual(sheet.exitNodes.countries.map(country => [country.code, country.name, country.best, country.cities.map(city => [city.name, city.id, city.active])]), [
        ["DE", "Germany", { id: "nSHEET0021CNTRL", city: "Frankfurt" }, [["Berlin", "nSHEET0020CNTRL", false], ["Frankfurt", "nSHEET0021CNTRL", false]]],
        ["SE", "Sweden", { id: "nSHEET0024CNTRL", city: "Stockholm" },
            [["Gothenburg", "nSHEET0022CNTRL", false], ["Malmö", "nSHEET0023CNTRL", false], ["Stockholm", "nSHEET0024CNTRL", true]]],
        ["CH", "Switzerland", { id: "nSHEET0025CNTRL", city: "Zurich" }, [["Zurich", "nSHEET0025CNTRL", false]]],
        ["US", "United States", { id: "nSHEET0029CNTRL", city: "New York" },
            [["Ashburn", "nSHEET0026CNTRL", false], ["Chicago", "nSHEET0027CNTRL", false], ["Los Angeles", "nSHEET0028CNTRL", false], ["New York", "nSHEET0029CNTRL", false]]]
    ]);
    assert.equal(sheet.exitNodes.cityCount, 10);
    assert.deepEqual(sheet.exit, { id: "nSHEET0024CNTRL", name: "Stockholm, Sweden" });
    // Best available ranks only online nodes: an offline node of higher
    // rank loses the country.
    const offlineBest = plain(logic.exitNodes([
        { ID: "mA", Tags: mullvadTag, TailscaleIPs: ["100.64.2.1"], Online: false, ExitNodeOption: true, Location: { Country: "Sweden", CountryCode: "SE", City: "Stockholm", CityCode: "STO", Priority: 100 } },
        { ID: "mB", Tags: mullvadTag, TailscaleIPs: ["100.64.2.2"], Online: true, ExitNodeOption: true, Location: { Country: "Sweden", CountryCode: "SE", City: "Malmö", CityCode: "MMA", Priority: 10 } }
    ]));
    assert.deepEqual(offlineBest.countries[0].best, { id: "mB", city: "Malmö" });
    assert.deepEqual(devicesOf(sheet), {
        rows: [
            { id: "nSHEET0003CNTRL", name: "attic-nas", os: "linux", icon: "laptop", address: "100.64.0.3", dnsName: "attic-nas.tail-fixture.ts.net", online: true, connects: true, tags: [] },
            { id: "nSHEET0002CNTRL", name: "gateway", os: "linux", icon: "server", address: "100.64.0.2", dnsName: "gateway.tail-fixture.ts.net", online: true, connects: true, tags: ["tag:server"] },
            { id: "nSHEET0004CNTRL", name: "pixel", os: "android", icon: "smartphone", address: "100.64.0.4", dnsName: "pixel.tail-fixture.ts.net", online: true, connects: false, tags: [] },
            { id: "nSHEET0007CNTRL", name: "ipad", os: "iOS", icon: "smartphone", address: "100.64.0.7", dnsName: "ipad.tail-fixture.ts.net", online: false, connects: false, tags: [] },
            { id: "nSHEET0009CNTRL", name: "old-laptop", os: "windows", icon: "laptop", address: "100.64.0.9", dnsName: "old-laptop.tail-fixture.ts.net", online: false, connects: true, tags: [] }
        ],
        count: 5,
        online: 3
    });
    assert.equal(logic.devicesLine(devicesOf(sheet)), "3 of 5 online");
    // Starred devices lead, online first then by name among themselves,
    // and the rest keep their order; a star the tailnet does not hold
    // moves nothing.
    for (const [starred, want] of [
        [[], ["attic-nas", "gateway", "pixel", "ipad", "old-laptop"]],
        [["nSHEET0009CNTRL"], ["old-laptop", "attic-nas", "gateway", "pixel", "ipad"]],
        [["nSHEET0009CNTRL", "nSHEET0004CNTRL", "nSHEET0007CNTRL"], ["pixel", "ipad", "old-laptop", "attic-nas", "gateway"]],
        [["nGONE"], ["attic-nas", "gateway", "pixel", "ipad", "old-laptop"]]
    ]) assert.deepEqual(devicesOf(sheet, starred).rows.map(row => row.name), want, "order with " + JSON.stringify(starred));
    // The `starred` setting as a user's file may hold it.
    assert.deepEqual(manifest.settings.starred, []);
    for (const [value, want] of [
        [[], []], [["nA", "nB"], ["nA", "nB"]], [["nA", 7, "", null, "n".repeat(logic.TEXT_MAX + 1)], ["nA"]],
        ["nA", []], [undefined, []], [{ nA: true }, []]
    ]) assert.deepEqual(plain(logic.starredList(value)), want, "starred " + JSON.stringify(value));
    assert.equal(manifest.settings.hideConnectTags, "");
    for (const [setting, hidden, valid] of [
        ["", [], true], ["  ", [], true], ["tag:server", ["gateway"], true],
        [" tag:unused, tag:server ", ["gateway"], true], ["tag:server,tag:server", ["gateway"], true],
        ["tag:serve", [], true], ["tag:Server", [], true], ["tag:Server-2", [], true],
        ["server", [], false], ["tag:", [], false], ["tag:2server", [], false],
        ["tag:server_other", [], false], ["tag:sérver", [], false],
        ["tag:server,", [], false], ["tag:server,,tag:unused", [], false]
    ]) {
        const filtered = plain(logic.connectFilter(devicesOf(sheet), setting));
        assert.equal(filtered.problem === "", valid, "tag filter validity: " + setting);
        assert.deepEqual(filtered.devices, {
            ...devicesOf(sheet),
            rows: devicesOf(sheet).rows.map(row => ({ ...row, connects: row.connects && !hidden.includes(row.name) }))
        }, "only Connect changes for full matching peer tags: " + setting);
    }
    // Connect in terminal, by each OS value Tailscale reports, in its own
    // spelling: a device that runs an ssh server and has a DNS name. An
    // unknown value, such as one Tailscale adds later, offers none.
    for (const [os, dns, want] of [
        ["linux", "box.tail-fixture.ts.net.", true],
        ["macOS", "box.tail-fixture.ts.net.", true],
        ["windows", "box.tail-fixture.ts.net.", true],
        ["freebsd", "box.tail-fixture.ts.net.", true],
        ["openbsd", "box.tail-fixture.ts.net.", true],
        ["illumos", "box.tail-fixture.ts.net.", true],
        ["solaris", "box.tail-fixture.ts.net.", true],
        ["iOS", "box.tail-fixture.ts.net.", false],
        ["android", "box.tail-fixture.ts.net.", false],
        ["tvOS", "box.tail-fixture.ts.net.", false],
        ["js", "box.tail-fixture.ts.net.", false],
        ["", "box.tail-fixture.ts.net.", false],
        ["plan9", "box.tail-fixture.ts.net.", false],
        [undefined, "box.tail-fixture.ts.net.", false],
        ["linux", "", false],
        ["linux", undefined, false]
    ]) {
        const peer = { ID: "nOS", OS: os, DNSName: dns, TailscaleIPs: ["100.64.0.5"], Online: false };
        assert.equal(logic.peerRows([peer])[0].connects, want, "connects for OS " + JSON.stringify(os) + " and DNS name " + JSON.stringify(dns));
    }
    // The rows carry what their icon actions read: the address, the DNS
    // name, whether the device connects and whether it is starred.
    assert.deepEqual(plain(logic.deviceRows(devicesOf(sheet), ["nSHEET0002CNTRL"])).map(row => [row.key, row.text, row.address, row.dnsName, row.connects, row.starred]), [
        ["nSHEET0003CNTRL", "attic-nas", "100.64.0.3", "attic-nas.tail-fixture.ts.net", true, false],
        ["nSHEET0002CNTRL", "gateway", "100.64.0.2", "gateway.tail-fixture.ts.net", true, true],
        ["nSHEET0004CNTRL", "pixel", "100.64.0.4", "pixel.tail-fixture.ts.net", false, false],
        ["nSHEET0007CNTRL", "ipad", "100.64.0.7", "ipad.tail-fixture.ts.net", false, false],
        ["nSHEET0009CNTRL", "old-laptop", "100.64.0.9", "old-laptop.tail-fixture.ts.net", true, false]
    ]);

    // `tailscale exit-node suggest` has no JSON form: its text names the
    // node's DNS name, or no suggestion (runExitNodeSuggest,
    // cmd/tailscale/cli/exitnode.go at tailscale v1.104.1, the packaged CLI).
    assert.deepEqual(plain(logic.suggested(0, text("suggest.txt"))), { name: "se-sto-wg-001.mullvad.ts.net", fault: "" });
    assert.deepEqual(plain(logic.suggested(0, text("suggest-none.txt"))), { name: "", fault: "" });
    for (const [code, stdout, fault] of [[1, text("suggest.txt"), "failed"], [-1, "", "timeout"], [0, "", "unread"], [0, "Suggested exit node:\n", "unread"]])
        assert.deepEqual(plain(logic.suggested(code, stdout)), { name: "", fault: fault }, JSON.stringify([code, stdout]));
    assert.deepEqual(plain(logic.suggestion(logic.suggested(0, text("suggest.txt")).name, sheet)), { id: "nSHEET0024CNTRL", name: "Stockholm, Sweden" });
    assert.equal(logic.suggestion("", sheet), null);
    assert.equal(logic.suggestion("se-sto-wg-001.mullvad.ts.net", running), null, "a name no listed node holds suggests nothing");

    // Every command's argv, and the refusals. The accounts are what
    // `tailscale switch --list --json` prints (listProfilesJSON,
    // cmd/tailscale/cli/switch.go at tailscale v1.104.1).
    const listed = plain(logic.accounts(0, text("accounts.json")));
    const accounts = listed.rows;
    assert.equal(listed.fault, "");
    assert.deepEqual(accounts, [
        { id: "a1b2", tailnet: "example.com", account: "amelie@example.com", current: true },
        { id: "c3d4", tailnet: "example.org", account: "amelie@example.org", current: false }
    ]);
    assert.deepEqual(plain(logic.accounts(0, text("accounts-signed-out.json"))),
        { rows: [{ id: "c3d4", tailnet: "example.org", account: "amelie@example.org", current: false }], fault: "" });
    assert.deepEqual(plain(logic.accounts(0, "[]")), { rows: [], fault: "" });
    for (const [code, stdout, fault] of [[1, text("accounts.json"), "failed"], [0, "", "json"], [0, "{}", "json"]])
        assert.deepEqual(plain(logic.accounts(code, stdout)), { rows: [], fault: fault });
    const held = state => ({ state: state, targets: running.targets, accounts: accounts });
    for (const [request, state, want] of [
        [{ kind: "connect" }, "stopped", { argv: ["tailscale", "up"] }],
        [{ kind: "connect" }, "running", { refusal: "refused: action=connect state=running" }],
        [{ kind: "connect" }, "signed-out", { refusal: "refused: action=connect state=signed-out" }],
        [{ kind: "disconnect" }, "running", { argv: ["tailscale", "down"] }],
        [{ kind: "disconnect" }, "starting", { argv: ["tailscale", "down"] }],
        [{ kind: "disconnect" }, "stopped", { refusal: "refused: action=disconnect state=stopped" }],
        [{ kind: "exit-node", id: "" }, "running", { argv: ["tailscale", "set", "--exit-node="] }],
        [{ kind: "exit-node", id: "gateway.tail-fixture.ts.net" }, "running", { refusal: "refused: exit-node=absent" }],
        [{ kind: "exit-node", id: "nFIXTURE0002CNTRL" }, "stopped", { refusal: "refused: action=exit-node state=stopped" }],
        [{ kind: "switch", id: "c3d4" }, "running", { argv: ["tailscale", "switch", "c3d4"] }],
        [{ kind: "switch", id: "amelie@example.org" }, "running", { refusal: "refused: account=absent" }],
        [{ kind: "switch", id: "c3d4" }, "service-off", { refusal: "refused: action=switch state=service-off" }],
        [{ kind: "add-account" }, "signed-out", { system: "accountAdd" }],
        [{ kind: "add-account" }, "unavailable", { refusal: "refused: action=add-account state=unavailable" }],
        [{ kind: "sign-in", id: "c3d4" }, "signed-out", { argv: ["tailscale", "switch", "c3d4"] }],
        [{ kind: "sign-in", id: "absent" }, "signed-out", { refusal: "refused: account=absent" }],
        [{ kind: "login" }, "signed-out", { refusal: "refused: action=unknown" }],
        [{ kind: "restart" }, "running", { refusal: "refused: action=unknown" }],
        [null, "running", { refusal: "refused: action=malformed" }]
    ]) assert.deepEqual(plain(logic.command(request, held(state))), want);
    // Below the manifest's floor only Add account and Sign in are refused,
    // each with the update; every other request plans as it does on a
    // current Tailscale.
    for (const [request, state, want] of [
        [{ kind: "add-account" }, "running", { refusal: "refused: action=add-account state=outdated", update: true }],
        [{ kind: "sign-in", id: "c3d4" }, "signed-out", { refusal: "refused: action=sign-in state=outdated", update: true }],
        [{ kind: "connect" }, "stopped", { argv: ["tailscale", "up"] }],
        [{ kind: "disconnect" }, "running", { argv: ["tailscale", "down"] }],
        [{ kind: "exit-node", id: "" }, "running", { argv: ["tailscale", "set", "--exit-node="] }],
        [{ kind: "switch", id: "c3d4" }, "running", { argv: ["tailscale", "switch", "c3d4"] }],
        [{ kind: "logout" }, "running", { argv: ["tailscale", "logout"] }]
    ]) assert.deepEqual(plain(logic.command(request, Object.assign(held(state), { outdated: true }))), want, "outdated " + request.kind);

    // The poll: one run in flight, and only a start arms the watchdog.
    const idle = plain(logic.pollIdle());
    const started = plain(logic.pollStep(idle, "tick"));
    assert.deepEqual(started, { state: { flight: true, again: false }, effects: ["start", "arm"] });
    assert.deepEqual(plain(logic.pollStep(started.state, "tick")), { state: { flight: true, again: false }, effects: [] });
    const asked = plain(logic.pollStep(started.state, "refresh"));
    assert.deepEqual(asked, { state: { flight: true, again: true }, effects: [] });
    assert.deepEqual(plain(logic.pollStep(asked.state, "refresh")).effects, []);
    assert.deepEqual(plain(logic.pollStep(asked.state, "deadline")), { state: asked.state, effects: ["kill"] });
    assert.deepEqual(plain(logic.pollStep(idle, "deadline")).effects, []);
    assert.deepEqual(plain(logic.pollStep(asked.state, "exit")), { state: { flight: true, again: false }, effects: ["disarm", "start", "arm"] });
    assert.deepEqual(plain(logic.pollStep(started.state, "exit")), { state: idle, effects: ["disarm"] });
    assert.deepEqual(plain(logic.pollStep(idle, "refresh")).effects, ["start", "arm"]);
    assert.throws(() => logic.pollStep(idle, "later"));
    assert.equal(logic.WATCHDOG_MS, 10000);
    // The leased rate while a view is open or Tailscale is starting, and
    // the setting's once the state leaves `starting`.
    for (const [open, state, seconds, want] of [
        [false, "running", 10, 10000], [false, "running", 30, 30000], [false, "running", 60, 60000], [true, "running", 30, 3000], [true, "running", 60, 3000],
        [false, "starting", 30, 3000], [false, "starting", 60, 3000], [true, "starting", 60, 3000],
        [false, "stopped", 30, 30000], [false, "signed-out", 60, 60000], [false, "checking", 30, 30000]
    ]) assert.equal(logic.pollInterval(open, state, seconds), want, JSON.stringify([open, state, seconds]));

    // The CLI's failure texts.
    assert.equal(logic.failureKind(text("access-denied.txt")), "access-denied");
    assert.equal(logic.failureKind(text("service-off.txt")), "service-off");
    assert.equal(logic.failureKind("exit status 1"), "other");
    const kinds = ["access-denied", "service-off", "timeout", "other"];
    assert.equal(new Set(kinds.map(kind => logic.failureText(kind))).size, kinds.length);
    assert.throws(() => logic.failureText("future"));
    assert.match(logic.failureText("access-denied", "Let me control Tailscale"), /refused.*Let me control Tailscale/);
    assert.match(logic.failureText("service-off", "Turn on"), /off.*Turn on/);
    const message = service.match(/function failureMessage\(kind\) \{([^]*?)\n    \}/);
    const failureMessage = new Function("shell", "Logic", "stepState", "kind", message[1]);
    const offered = name => name === "service-tailscaled" ? "needed" : "nixos";
    assert.match(failureMessage({ manifest }, logic, offered, "service-off"), /Turn on/);
    assert.match(failureMessage({ manifest }, logic, offered, "access-denied"), /Let me control Tailscale/);
    assert.doesNotMatch(failureMessage({ manifest }, logic, () => "denied", "access-denied"), /Let me control Tailscale/);
    assert.match(logic.failureText("timeout"), /did not answer.*try again/i);
    assert.match(logic.failureText("other"), /why.*try again/i);
    assert.match(logic.replyText("refused: account=absent"), /account.*another/i);
    assert.match(logic.replyText("refused: exit-node=absent"), /exit node.*another/i);
    assert.match(logic.replyText("refused: exit-node=offline"), /offline.*another/i);
    assert.match(logic.replyText("refused: action=connect state=service-off", "Turn on"), /off.*Turn on/);
    assert.match(logic.replyText("refused: action=switch access=unchecked", "Let me control Tailscale"), /Let me control Tailscale/);
    assert.match(logic.replyText("refused: action=switch state=unavailable"), /status is unavailable.*Try again/);
    assert.match(logic.terminalProblem([{ connects: true }]), /Connect in terminal/);
    assert.doesNotMatch(logic.terminalProblem([{ connects: false }]), /Connect in terminal/);
    assert.match(logic.terminalProblem([]), /check.*again/i);
    assert.match(logic.replyText("refused: action=exit-node state=stopped"), /Connect.*exit node/i);
    assert.match(logic.replyText("refused: action=sign-in state=outdated"), /Update/);
    assert.match(logic.replyText("refused: action=connect state=signed-out"), /Sign in/);
    assert.doesNotMatch(logic.replyText("refused: action=private"), /private/);

    // The sign-in page's address.
    for (const [printed, want] of [
        ["\thttps://login.fixture.example/a/0123456789abcdef", "https://login.fixture.example/a/0123456789abcdef"],
        ["To authenticate, visit:", ""], ["", ""], ["http://login.fixture.example/a/0123", ""], ["file:///etc/passwd", ""]
    ]) assert.equal(logic.loginUrl(printed), want);

    // Setup: one step at a time, Allow while access is denied, and no
    // Ready over an operator the core could not read. The Setup tone rule
    // (design-system.md, Steps.js stepOpen): a step Tailscale needs reads
    // warning while its action is offered; the optional tool's absence and
    // a state the user cannot change here read info.
    const SETUP_ROWS = [
        [{ missing: true, state: "checking", service: "absent", operator: "absent" }, "", "info"],
        [{ missing: false, state: "service-off", service: "needed", operator: "unknown" }, "enable", "warning"],
        [{ missing: false, state: "service-off", service: "nixos", operator: "unknown" }, "enable", "warning"],
        [{ missing: false, state: "service-off", service: "absent", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "service-off", service: "denied", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "service-off", service: "unknown", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "running", service: "ready", operator: "needed" }, "allow", "warning"],
        [{ missing: false, state: "stopped", service: "ready", operator: "nixos" }, "allow", "warning"],
        [{ missing: false, state: "running", service: "ready", operator: "denied" }, "", "info"],
        [{ missing: false, state: "running", service: "ready", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "stopped", service: "ready", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "unavailable", service: "unknown", operator: "unknown" }, "", "info"],
        [{ missing: false, state: "running", service: "ready", operator: "ready" }, "", "ok"]
    ];
    for (const [context, action, tone] of SETUP_ROWS) {
        const shown = logic.setup(context);
        assert.deepEqual([shown.action, shown.tone], [action, tone], JSON.stringify(context));
        // The chip holds a short state, never a sentence; the sentence that
        // names why goes in the hint under it, which every line but Ready
        // carries and the published value keeps.
        assert.equal(shown.hint === "", tone === "ok", "a hint on every line but Ready: " + JSON.stringify(context));
        const written = logic.statusWrites({ tone: "ok", text: "" }, shown, logic.unread(), logic.devices([], []), logic.emptySnapshot("checking").exitNodes, logic.inboundIdle())[1][1];
        assert.equal(written.hint, shown.hint === "" ? undefined : shown.hint, "the published setup value keeps the hint");
        // A line that is not Ready and offers no step reads as unavailable.
        assert.equal(written.available, action === "" && tone !== "ok" ? false : undefined, "an unoffered line is Not available: " + JSON.stringify(context));
        assert.equal(core.statusWrite(judged, {}, "setup", written).ok, true, "the status judge admits the setup value: " + JSON.stringify(context));
    }
    // The line draws in Needs attention, apart from the tool's own row
    // under Extras, which installs it, so it links that row.
    const install = PageReference.parse(logic.setup({ missing: true }).hint);
    assert.deepEqual([install.page, install.tab], ["vgs.tailscale", "Settings/tool:tailscale"], "a missing Tailscale links the row that installs it");
    // Before the core's first probe a step has no reading (""): the setup
    // line is null, so its entry is unreported, never Ready or Not checked.
    // A missing command needs no step reading and still reads Not installed.
    for (const context of [
        { missing: false, state: "running", service: "", operator: "" },
        { missing: false, state: "running", service: "ready", operator: "" },
        { missing: false, state: "service-off", service: "", operator: "" }
    ]) assert.equal(logic.setup(context), null, "no step reading, no setup line: " + JSON.stringify(context));
    assert.deepEqual([logic.setup({ missing: true, state: "checking", service: "", operator: "" }).tone], ["info"], "a missing command needs no step reading");
    assert.deepEqual(plain(logic.statusWrites({ tone: "ok", text: "" }, null, logic.unread(), logic.devices([], []), logic.emptySnapshot("checking").exitNodes, logic.inboundIdle())[1]), ["setup", null], "a null line clears the setup entry");
    const unoffered = ["absent", "denied", "unknown"].map(service => logic.setup({ missing: false, state: "service-off", service: service, operator: "unknown" }).hint);
    assert.equal(new Set(unoffered).size, unoffered.length, "each service state that offers no step names its own why");

    // The connection line and the bar icon.
    const states = ["missing", "checking", "service-off", "unavailable", "signed-out", "needs-approval", "starting", "stopped", "running"];
    const lines = states.map(state => logic.connection(state === "missing", logic.emptySnapshot(state === "missing" ? "checking" : state)));
    assert.match(logic.connection(false, logic.snapshot(0, "{}", "")).text, /status is unavailable.*check again/i);
    assert.deepEqual(lines.map(shown => shown.state), states);
    assert.equal(new Set(lines.map(shown => shown.text)).size, states.length);
    assert.throws(() => logic.connection(false, logic.emptySnapshot("future")));
    const live = { accounts: accounts, action: "", login: "idle", problem: "" };
    const ready = logic.setup({ missing: false, state: "running", service: "ready", operator: "ready" });
    const denied = logic.setup({ missing: false, state: "running", service: "ready", operator: "needed" });
    // The action names its result for the user, and the sentence before it holds none of its words.
    assert.equal(manifest.status.accountAdd.action.system, "tailscale-account-add");
    const shown = plain(logic.published(false, running, ready, live));
    assert.deepEqual([shown.state, shown.tone, shown.writable], ["running", "ok", true]);
    assert.equal(logic.published(false, running, denied, live).writable, false);
    assert.equal(logic.published(false, running, null, live).writable, false, "a pending fresh setup read cannot lend cached access");
    assert.equal(logic.published(false, running, null, live).checkingSetup, true);
    assert.equal(logic.published(true, running, ready, live).writable, false,
        "a missing command takes no change, though it offers no step");
    // Locked values name the offered step and keep a link to its row.
    const steps = manifest.status.setup.actions;
    const locked = [
        [plain(logic.published(true, running, logic.setup({ missing: true, state: "running", service: "ready", operator: "ready" }), live)), ""],
        [plain(logic.published(false, logic.emptySnapshot("service-off"), logic.setup({ missing: false, state: "service-off", service: "needed", operator: "unknown" }), live)), steps.enable.label],
        [plain(logic.published(false, running, denied, live)), steps.allow.label]
    ];
    for (const [tailscale, step] of locked) {
        const reason = logic.lockReason(tailscale, step);
        assert.equal(tailscale.writable, false, tailscale.state);
        assert.ok(step === "" || reason.includes(step), "names the step: " + JSON.stringify(reason));
        for (const offered of [step, ""]) {
            const link = PageReference.parse(logic.lockReason(tailscale, offered));
            assert.deepEqual([link.page, link.tab], [manifest.id, tailscale.state === "missing" ? "Settings/tool:tailscale" : "Settings/setup"], "offered and unoffered reasons open the row that fixes them");
        }
    }
    // An outdated command keeps the connection line, its tone and every
    // connection control; only the account controls wait, each saying
    // why and opening the row of the tool that offers the update.
    const current = plain(logic.published(false, running, ready, live));
    const old = plain(logic.published(false, running, ready, Object.assign({}, live, { outdated: true })));
    assert.deepEqual([old.state, old.tone, old.writable, old.outdated], [current.state, current.tone, true, true]);
    assert.equal(logic.lockReason(old, ""), "", "the connection controls stay open below the floor");
    const busyValue = plain(logic.published(false, running, ready, Object.assign({}, live, { action: "connect" })));
    const checkingValue = plain(logic.published(false, running, null, live));
    const deniedValue = plain(logic.published(false, running, denied, live));
    const oldDenied = plain(logic.published(false, running, denied, Object.assign({}, live, { outdated: true })));
    const updateReason = logic.accountReason(old, "", "add-account");
    assert.deepEqual([PageReference.parse(updateReason).page, PageReference.parse(updateReason).tab], [manifest.id, "Settings/tool:tailscale"]);
    // Each row: the value, then the reason Add account and Sign in give.
    // Add runs while operator access is unset, since it sets that access.
    for (const [tag, value, add, signIn] of [
        ["current", current, "", ""],
        ["outdated", old, updateReason, updateReason],
        ["outdated and denied", oldDenied, updateReason, updateReason],
        ["busy", busyValue, logic.replyText("busy"), logic.replyText("busy")],
        ["checking", checkingValue, logic.lockReason(checkingValue, ""), logic.lockReason(checkingValue, "")],
        ["denied", deniedValue, "", logic.lockReason(deniedValue, steps.allow.label)]
    ]) {
        assert.equal(logic.accountReason(value, steps.allow.label, "add-account"), add, "add-account " + tag);
        assert.equal(logic.accountReason(value, steps.allow.label, "sign-in"), signIn, "sign-in " + tag);
    }
    assert.notEqual(logic.lockReason(checkingValue, ""), "");
    assert.notEqual(logic.lockReason(deniedValue, steps.allow.label), "");
    assert.throws(() => logic.accountReason(current, "", "switch"));
    // The account rows: the saved list once it was read, else the status
    // account as the one current row, so a failed read never draws an
    // empty card or reads as no saved account.
    const failedRead = Object.assign({}, live, { accounts: [], accountsRead: false });
    const signedOutSnap = Object.assign({}, running, { state: "signed-out" });
    for (const [tag, value, want] of [
        ["read", logic.published(false, running, ready, Object.assign({}, live, { accountsRead: true })),
            [["a1b2", "amelie@example.com", "example.com", "In use"], ["c3d4", "amelie@example.org", "example.org", ""]]],
        ["read empty", logic.published(false, running, ready, Object.assign({}, live, { accounts: [], accountsRead: true })), []],
        ["unread", logic.published(false, running, ready, failedRead), [["current", running.account, running.tailnet, "In use"]]],
        ["unread signed out", logic.published(false, signedOutSnap, ready, failedRead), [["current", running.account, running.tailnet, ""]]],
        ["unread with no status account", logic.published(false, Object.assign({}, running, { account: "" }), ready, failedRead), []]
    ]) assert.deepEqual(plain(logic.accountRows(value)).map(row => [row.key, row.text, row.secondary, row.badge]), want, tag);
    assert.notEqual(running.account, "", "the fixture names its status account");
    assert.equal(plain(logic.unread()).accountsRead, false);
    // The access an accounts read runs under: the operator step while
    // tailscaled answers, none while it does not or has no reading.
    for (const [state, operator, want] of [
        ["running", "ready", "ready"], ["stopped", "needed", "needed"], ["signed-out", "denied", "denied"],
        ["needs-approval", "unknown", "unknown"], ["starting", "nixos", "nixos"],
        ["service-off", "ready", ""], ["unavailable", "needed", ""], ["checking", "ready", ""], ["running", "", ""]
    ]) assert.equal(logic.accountsAccess(operator, state), want, state + " under operator " + JSON.stringify(operator));
    // Signed out, the control the sentence names: Sign in over a read
    // list; over an unread list none while a change runs or a fresh
    // reading is pending, the offered setup step, else Add account.
    for (const [tag, read, setupLine, step, action, want] of [
        ["read", true, ready, "", "", "sign-in"],
        ["read while checking", true, null, "", "", "sign-in"],
        ["unread while checking, step offered", false, null, steps.allow.label, "", ""],
        ["unread while checking", false, null, "", "", ""],
        ["unread while Add account runs", false, null, "", "add-account", ""],
        ["unread while Add account runs, step offered", false, null, steps.allow.label, "add-account", ""],
        ["unread, step offered", false, denied, steps.allow.label, "", "setup"],
        ["unread, no step", false, ready, "", "", "add-account"]
    ]) {
        const value = plain(logic.published(false, signedOutSnap, setupLine, Object.assign({}, live, { accountsRead: read, action: action })));
        const hint = logic.stateHint(value, step);
        assert.equal(hint.control, want, tag);
        assert.notEqual(hint.text, "", tag + " says what is going on");
        // A hint that names no control gives the reason the card's faded
        // controls show.
        if (want === "") assert.equal(hint.text, logic.lockReason(value, step), tag + " matches the controls' reason");
    }
    // Distinct lock causes retain distinct reasons.
    const causes = locked.map(([tailscale]) => logic.lockReason(tailscale, ""));
    assert.equal(new Set(causes).size, causes.length, "each cause says its own why");
    assert.equal(plain(logic.unread()).state, "checking");
    for (const [tailscale, want] of [
        [null, { shown: false }], [plain(logic.published(true, running, ready, live)), { shown: false }],
        [shown, { shown: true, icon: "earth" }],
        [plain(logic.published(false, Object.assign({}, running, { exit: null }), ready, live)), { shown: true, icon: "route" }],
        [plain(logic.published(false, stopped, ready, live)), { shown: true, icon: "route-off" }],
        [plain(logic.published(false, logic.emptySnapshot("service-off"), ready, live)), { shown: true, icon: "route-off" }]
    ]) {
        const view = logic.barView(tailscale);
        for (const key of Object.keys(want)) assert.equal(view[key], want[key], key + " of " + (tailscale === null ? "null" : tailscale.state));
    }

    assert.equal(logic.lockReason(shown, steps.allow.label), "");
    for (const [state, action, login, spinning, warning] of [
        ["starting", "", "idle", true, false], ["running", "connect", "idle", true, false],
        ["signed-out", "", "waiting", true, false], ["signed-out", "", "idle", false, false],
        ["needs-approval", "", "idle", false, true], ["unavailable", "", "idle", false, true]
    ]) {
        const value = logic.published(false, logic.emptySnapshot(state), ready, { accounts: [], action, login, problem: "" });
        const icon = logic.barView(value);
        assert.deepEqual([icon.spinning, icon.warning], [spinning, warning], state);
    }
    assert.equal(logic.barView(Object.assign({}, shown, { backendPresent: false })).shown, false);
    assert.equal(logic.barView(logic.published(false, running, ready, Object.assign({}, live, { backendPresent: false }))).shown, false);
    assert.equal(logic.barView(logic.published(false, running, denied, live)).warning, true);
    // A drawn line holds no markup start and no control character.
    assert.equal(logic.line("a<b>\u0007c\n"), "ab>c");
    assert.equal(logic.line(7), "");
    assert.equal(logic.line("x".repeat(500)).length, logic.TEXT_MAX);

    // Who is connected to this machine (design VGS-2203 §§ 1, 4 and 8):
    // the address index over the design's tailnet, then one socket table a
    // case, each over the same listeners.
    {
    assert.equal(sheet.tun, true);
    assert.equal(plain(logic.snapshot(0, text("sheet.json").replace('"TUN": true', '"TUN": false'), "")).tun, false);
    assert.deepEqual(sheet.inboundIndex.ports, [51260, 45962], "each family's PeerAPI port");
    assert.deepEqual(sheet.inboundIndex.addresses["100.64.0.3"], { id: "nSHEET0003CNTRL", name: "attic-nas", icon: "laptop", user: "Amelie Example" });
    assert.equal(sheet.inboundIndex.addresses["fd7a:115c:a1e0::9"].id, "nSHEET0009CNTRL", "an IPv6 address maps its peer");
    assert.equal(sheet.inboundIndex.addresses["100.64.0.2"].user, "", "a tagged peer has no user");
    assert.equal("100.64.0.1" in sheet.inboundIndex.addresses, false, "this machine is no peer");
    const T = 1700000000000;
    const idle = logic.inboundIdle();
    const LISTENERS = ["LISTEN 0 128 0.0.0.0:22 0.0.0.0:*", "LISTEN 0 128 [::]:22 [::]:*", "LISTEN 0 4096 100.64.0.1%tailscale0:51260 0.0.0.0:*",
        "LISTEN 0 4096 127.0.0.1:41234 0.0.0.0:*", "LISTEN 0 4096 *:8080 *:*"];
    const sockets = (rows, previous = idle, now = T) => plain(logic.inbound(0, LISTENERS.concat(rows).join("\n") + "\n", sheet.inboundIndex, previous, now));
    const peersOf = value => value.rows.map(row => [row.id, row.kinds]);
    for (const [name, rows, want] of [
        ["an inbound SSH connection is counted", ["ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514"], [["nSHEET0003CNTRL", ["ssh"]]]],
        ["an inbound connection to another listening port is counted as that port", ["ESTAB 0 0 100.64.0.1:8080 100.64.0.4:40000"], [["nSHEET0004CNTRL", [8080]]]],
        ["an outbound connection to a peer's port 22 is not counted", ["ESTAB 0 0 100.64.0.1:52020 100.64.0.7:22"], []],
        ["a 100.64/10 remote that is no peer is not counted", ["ESTAB 0 0 100.64.0.1:22 100.100.1.1:50000"], []],
        ["two connections from one peer are counted once with both kinds",
            ["ESTAB 0 0 100.64.0.1:8080 100.64.0.3:40112", "ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514", "ESTAB 0 0 100.64.0.1:22 100.64.0.3:51516"],
            [["nSHEET0003CNTRL", ["ssh", 8080]]]],
        ["an IPv4-mapped row on a `*` listener is counted", ["ESTAB 0 0 [::ffff:100.64.0.1]:8080 [::ffff:100.64.0.3]:40112"], [["nSHEET0003CNTRL", [8080]]]],
        ["a `%iface` listener holds the PeerAPI port of a connection with no scope", ["ESTAB 0 0 100.64.0.1:51260 100.64.0.4:39000"], [["nSHEET0004CNTRL", ["tailscale"]]]],
        ["an IPv6 peer on a `[::]` listener is counted", ["ESTAB 0 0 [fd7a:115c:a1e0::1]:22 [fd7a:115c:a1e0::9]:51000"], [["nSHEET0009CNTRL", ["ssh"]]]],
        ["an outbound ephemeral port a loopback-only service also listens on is not counted", ["ESTAB 0 0 100.64.0.1:41234 100.64.0.9:22"], []],
        ["a peer connected from both families is one peer",
            ["ESTAB 0 0 100.64.0.1:22 100.64.0.9:51000", "ESTAB 0 0 [fd7a:115c:a1e0::1]:22 [fd7a:115c:a1e0::9]:51002"], [["nSHEET0009CNTRL", ["ssh"]]]]
    ]) {
        const value = sockets(rows);
        assert.deepEqual([value.state, peersOf(value), value.count], ["read", want, want.length], name);
    }
    // The recorded tables the smoke row plants.
    const recorded = plain(logic.inbound(0, text("inbound.ss"), sheet.inboundIndex, idle, T));
    assert.deepEqual(recorded, { state: "read", count: 2, rows: [
        { id: "nSHEET0003CNTRL", name: "attic-nas", icon: "laptop", user: "Amelie Example", kinds: ["ssh", 8080], since: T },
        { id: "nSHEET0004CNTRL", name: "pixel", icon: "smartphone", user: "Amelie Example", kinds: ["tailscale"], since: T }] });
    assert.deepEqual(plain(logic.inbound(0, text("outbound.ss"), sheet.inboundIndex, idle, T)), { state: "read", rows: [], count: 0 }, "outbound connections alone count no one");
    // A since time is the first read that saw the peer; an unread keeps
    // the rows and their times; a read drops a peer that left, which
    // starts over when it comes back.
    const later = sockets(["ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514", "ESTAB 0 0 100.64.0.1:8080 100.64.0.4:40000"], recorded, T + 60000);
    assert.deepEqual(later.rows.map(row => [row.id, row.since]), [["nSHEET0003CNTRL", T], ["nSHEET0004CNTRL", T]]);
    for (const [code, output] of [[1, ""], [-1, text("inbound.ss")], [0, "UNCONN 0 0 0.0.0.0:68 0.0.0.0:*\n"], [0, "ESTAB 0 0 100.64.0.1\n"], [0, "ESTAB 0 0 100.64.0.1:22 100.64.0.3:x\n"]]) {
        const failed = plain(logic.inbound(code, output, sheet.inboundIndex, later, T + 90000));
        assert.deepEqual(failed, { state: "unread", rows: later.rows, count: 2 }, "an unread run keeps the rows: " + code + " " + JSON.stringify(output));
    }
    const kept = plain(logic.inbound(0, text("outbound.ss"), sheet.inboundIndex, plain(logic.inboundHeld("unread", later)), T + 120000));
    assert.deepEqual(kept, { state: "read", rows: [], count: 0 }, "a read drops the peers it no longer shows");
    const left = sockets(["ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514"], later, T + 120000);
    assert.deepEqual(left.rows.map(row => [row.id, row.since]), [["nSHEET0003CNTRL", T]]);
    const back = sockets(["ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514", "ESTAB 0 0 100.64.0.1:8080 100.64.0.4:40000"], left, T + 180000);
    assert.deepEqual(back.rows.map(row => [row.id, row.since]), [["nSHEET0003CNTRL", T], ["nSHEET0004CNTRL", T + 180000]]);
    // The gate, and the value each tag that reads no table publishes.
    for (const [state, tun, missing, tag] of [
        ["running", true, false, "read"], ["running", false, false, "userspace"], ["running", true, true, "no-ss"], ["running", false, true, "userspace"],
        ["unavailable", true, false, "unread"], ["stopped", true, false, "off"], ["checking", false, false, "off"], ["starting", true, false, "off"],
        ["signed-out", true, false, "off"], ["needs-approval", true, false, "off"], ["service-off", true, false, "off"]
    ]) assert.equal(logic.inboundGate(state, tun, missing), tag, [state, tun, missing].join(" "));
    assert.deepEqual(plain(logic.inboundHeld("unread", later)), { state: "unread", rows: later.rows, count: 2 });
    for (const tag of ["off", "userspace", "no-ss"]) assert.deepEqual(plain(logic.inboundHeld(tag, later)), { state: tag, rows: [], count: 0 }, tag + " clears the times");
    assert.throws(() => logic.inboundHeld("read", later), /inbound tag "read"/);
    // What the views draw of it.
    const clock = ms => "at" + (ms - T) / 60000;
    const recordedView = plain(logic.inboundView(recorded, clock));
    assert.deepEqual(recordedView, { shown: true, secondary: "2 devices · SSH, Tailscale, port 8080", info: false, offer: false, rows: [
        { key: "nSHEET0003CNTRL", text: "attic-nas", iconName: "laptop", secondary: "Amelie Example · SSH, port 8080 · seen since at0" },
        { key: "nSHEET0004CNTRL", text: "pixel", iconName: "smartphone", secondary: "Amelie Example · Tailscale · seen since at0" }] });
    const tagged = sockets(["ESTAB 0 0 100.64.0.1:8080 100.64.0.2:40000"]);
    assert.deepEqual(plain(logic.inboundView(tagged, clock)).rows.map(row => row.secondary), ["Port 8080 · seen since at0"], "a tagged peer names no user");
    assert.equal(logic.inboundView(tagged, clock).secondary, "1 device · Port 8080");
    for (const [value, want] of [
        [plain(logic.inbound(0, text("outbound.ss"), sheet.inboundIndex, idle, T)), { shown: true, secondary: "No one right now", info: false, offer: false }],
        [plain(logic.inboundHeld("unread", later)), { shown: true, secondary: "Could not check connections. VGS checks again while this view is open.", info: false, offer: false }],
        [plain(logic.inboundHeld("userspace", later)), { shown: true, secondary: logic.USERSPACE_TEXT, info: true, offer: false }],
        [plain(logic.inboundHeld("no-ss", later)), { shown: true, secondary: "To see connections, install iproute2.", info: false, offer: true }],
        [idle, { shown: false, secondary: "", info: false, offer: false }],
        [undefined, { shown: false, secondary: "", info: false, offer: false }]
    ]) assert.deepEqual(plain(logic.inboundView(value, clock)), Object.assign({ rows: [] }, want), JSON.stringify(value));
    assert.throws(() => logic.inboundView({ state: "later", rows: [], count: 0 }, clock), /inbound state "later"/);
    assert.deepEqual(plain(logic.inboundBadge(recorded)), { count: "2", label: "Tailscale, 2 devices connected to this one", detail: "2 devices connected to this one" });
    assert.deepEqual(plain(logic.inboundBadge(tagged)), { count: "1", label: "Tailscale, 1 device connected to this one", detail: "1 device connected to this one" });
    assert.equal(logic.inboundBadge(logic.inboundHeld("unread", tagged)).count, "1", "an unread socket/status read cannot hide the held count");
    for (const value of [undefined, idle, plain(logic.inboundHeld("unread", idle)), kept])
        assert.deepEqual(plain(logic.inboundBadge(value)), { count: "", label: "Tailscale", detail: "" }, "no badge: " + JSON.stringify(value));
    assert.equal(logic.kindsLine(["ssh", "tailscale", 8080]), "SSH, Tailscale, port 8080");
    }

    // The largest tailnet stays under the status ceiling, with its counts.
    const wide = "w".repeat(400);
    const crowd = [];
    for (let i = 0; i < 300; i++) {
        crowd.push({ ID: "n" + String(i).padStart(63, "0"), DNSName: String(i).padStart(4, "0") + "." + "d".repeat(248) + ".", HostName: wide,
            TailscaleIPs: ["100.64.1." + (i % 250)], Online: i % 3 !== 0, ExitNodeOption: true, ExitNode: i === 299 });
        // City "9ww…" sorts last of the 300, past the 160 kept.
        crowd.push({ ID: "m" + i, DNSName: wide, HostName: wide, Tags: mullvadTag, TailscaleIPs: ["100.64.2." + (i % 250)], Online: true,
            ExitNodeOption: true, ExitNode: i === 9, Location: { City: i + wide, Country: wide, Priority: i } });
    }
    const peers = {};
    crowd.forEach((peer, index) => { peers["nodekey:" + index] = peer; });
    const largest = plain(logic.snapshot(0, JSON.stringify({ BackendState: "Running", Self: { HostName: wide, UserID: 1, TailscaleIPs: ["100.64.0.1"] },
        CurrentTailnet: { Name: wide }, User: { 1: { LoginName: wide } }, Peer: peers }), ""));
    const cities = largest.exitNodes.countries.reduce((all, country) => all.concat(country.cities), []);
    assert.equal(cities.length, logic.CITY_MAX);
    assert.equal(largest.exitNodes.cityCount, 300);
    assert.deepEqual(cities.filter(city => city.active).map(city => city.id), ["m9"], "the city in use is kept past the bound");
    assert.equal(largest.exitNodes.own.length, logic.PEER_MAX);
    assert.deepEqual(largest.exitNodes.own.filter(row => row.active).map(row => row.id), ["n" + "299".padStart(63, "0")], "the node in use is kept");
    assert.equal(devicesOf(largest).rows.length, logic.PEER_MAX);
    assert.deepEqual([devicesOf(largest).count, devicesOf(largest).online], [300, 200], "the counts cover every device, kept or not");
    // An offline device sorts past the cut until it is starred.
    const offline = "n" + "0".padStart(63, "0");
    assert.equal(devicesOf(largest).rows.some(row => row.id === offline), false);
    assert.equal(devicesOf(largest, [offline]).rows[0].id, offline, "a starred device is kept past the bound");
    assert.equal(largest.inboundIndex.addresses["100.64.1.49"].id, "n" + "299".padStart(63, "0"), "the address index covers peers past the device list");
    // The largest inbound value: every peer connected, each name and user
    // at its ceiling.
    const crowdIndex = { addresses: {}, ports: [] };
    const crowdLines = ["LISTEN 0 128 *:22 *:*"];
    for (let i = 0; i < 300; i++) {
        const address = "100.64." + (3 + Math.floor(i / 250)) + "." + (i % 250);
        crowdIndex.addresses[address] = { id: "p" + String(i).padStart(63, "0"), name: "w".repeat(logic.TEXT_MAX), icon: "smartphone", user: "u".repeat(logic.TEXT_MAX) };
        crowdLines.push("ESTAB 0 0 100.64.0.1:22 " + address + ":40000", "ESTAB 0 0 100.64.0.1:8080 " + address + ":40001");
    }
    crowdLines.push("LISTEN 0 128 *:8080 *:*");
    const crowdInbound = plain(logic.inbound(0, crowdLines.join("\n"), crowdIndex, logic.inboundIdle(), 1700000000000));
    assert.deepEqual([crowdInbound.rows.length, crowdInbound.count], [logic.PEER_MAX, 300], "the rows stop at the ceiling and the count covers every peer");
    const manyAccounts = plain(logic.accounts(0, JSON.stringify(Array.from({ length: 40 }, (_, i) => ({ id: "a".repeat(63) + (i % 10), tailnet: wide, account: wide, selected: false }))))).rows;
    assert.equal(manyAccounts.length, logic.ACCOUNT_MAX);
    const bigValue = plain(logic.published(false, largest, ready, { accounts: manyAccounts, action: "exit-node", login: "opened", problem: wide.slice(0, 200) }));
    const written = logic.statusWrites({ tone: "ok", text: "" }, denied, bigValue, devicesOf(largest), largest.exitNodes, crowdInbound);
    const bytes = Buffer.byteLength(JSON.stringify(Object.fromEntries(written)));
    assert.ok(bytes < STATUS_MAX_BYTES, "the largest status is " + bytes + " bytes, the ceiling " + STATUS_MAX_BYTES);
    // Each data value within its own budget, and the budgets together
    // under the ceiling, so every mix of old and new values fits.
    const writtenValues = Object.fromEntries(written);
    for (const [key, budget] of [["tailscale", logic.TAILSCALE_BYTES], ["devices", logic.DEVICES_BYTES], ["exitNodes", logic.EXIT_NODES_BYTES], ["inbound", logic.INBOUND_BYTES]]) {
        const size = Buffer.byteLength(JSON.stringify(writtenValues[key]));
        assert.ok(size <= budget, key + " is " + size + " bytes, its budget " + budget);
    }
    assert.ok(logic.TAILSCALE_BYTES + logic.DEVICES_BYTES + logic.EXIT_NODES_BYTES + logic.INBOUND_BYTES < STATUS_MAX_BYTES);
    assert.ok(writtenValues.inbound.rows.length < crowdInbound.rows.length, "the largest inbound value is cut to its budget");
    assert.equal(writtenValues.inbound.count, 300);
    // The bound drops rows and keeps the counts and the city in use.
    assert.ok(writtenValues.devices.rows.length < devicesOf(largest).rows.length, "the largest devices value is cut to its budget");
    assert.deepEqual([writtenValues.devices.count, writtenValues.devices.online], [300, 200]);
    assert.equal(writtenValues.exitNodes.cityCount, 300);
    assert.deepEqual(writtenValues.exitNodes.countries.reduce((all, country) => all.concat(country.cities), []).filter(city => city.active).map(city => city.id), ["m9"]);

    // Execute the production writer against the core judge, including
    // shrink/grow transitions and a null setup that clears its state entry.
    const publishBody = /function publish\(\) \{([\s\S]*?)\n    \}\n    onPublishedChanged/.exec(service);
    assert.ok(publishBody);
    const publish = new Function("shell", "connection", "setup", "published", "snapshot", "Logic", "stepState", "outdated", "inbound", "connectFilter", publishBody[1]);
    let values = {};
    const shell = { status: { isOk: core.statusReplyOk, set(key, value) {
        const result = core.statusWrite(manifest, values, key, value);
        assert.equal(result.ok, true, key + ": " + result.error);
        values = plain(result.values);
        assert.ok(Buffer.byteLength(JSON.stringify(values)) <= STATUS_MAX_BYTES);
        return "ok";
    } } };
    for (const [data, snap, setupLine] of [[bigValue, largest, ready], [shown, running, denied], [bigValue, largest, denied], [shown, running, null]]) {
        const original = JSON.stringify([data, snap]);
        publish(shell, { tone: data.tone, text: data.text }, setupLine, data, snap, logic, () => "needed", false, snap === largest ? crowdInbound : logic.inboundIdle(), logic.connectFilter(devicesOf(snap), ""));
        assert.equal(JSON.stringify([data, snap]), original);
        assert.equal(values.devices.count, devicesOf(snap).count);
        assert.equal(values.exitNodes.cityCount, snap.exitNodes.cityCount);
        assert.deepEqual(values.exitNodes.own.filter(row => row.active), snap.exitNodes.own.filter(row => row.active));
        for (const row of values.exitNodes.own) assert.deepEqual(row, snap.exitNodes.own.find(input => input.id === row.id));
        assert.equal(values.inbound.count, snap === largest ? 300 : 0);
        assert.deepEqual(Object.keys(values), setupLine === null ? ["connection", "tailscale", "devices", "exitNodes", "inbound", "accountAdd"] : ["connection", "setup", "tailscale", "devices", "exitNodes", "inbound", "accountAdd"]);
    }
}

// Execute the production stop body with children that have not acknowledged
// termination. Injected time tests ownership of the first cleanup deadline;
// the QML service cases cover Process completion and action release.
function loginStop(service) {
    const body = /function endLogin\(\) \{([\s\S]*?)\n    \}\n\n    function finishLogin/.exec(service);
    assert.ok(body, "the production sign-in stop is readable");
    const stop = new Function("signIn", "browser", "loginDeadline", "browserDeadline", "loginCleanup", "finishLogin", body[1]);
    const signIn = { ended: false, get running() { return true; }, set running(value) { assert.equal(value, false); } };
    const browser = { environment: {}, get running() { return true; }, set running(value) { assert.equal(value, false); } };
    let now = 100;
    let deadline = null;
    const producerStops = [];
    const invoke = () => stop(signIn, browser, { stop() { producerStops.push("login"); } }, { stop() { producerStops.push("browser"); } },
        { restart() { deadline = now + 5000; } }, () => {});
    invoke();
    const first = deadline;
    assert.notEqual(first, null, "first stop arms cleanup while children remain owned");
    now += 2000;
    invoke();
    assert.equal(deadline, first, "repeated Cancel cannot postpone owned-child cleanup");
    assert.deepEqual(producerStops.sort(), ["browser", "login"], "first stop ends both producer deadlines once");
    for (const owner of ["browserDeadline", "loginDeadline"]) {
        const handler = new RegExp("id: " + owner + "[\\s\\S]*?onTriggered: \\{([\\s\\S]*?)\\n        \\}").exec(service);
        assert.ok(handler, owner + " has a production timeout handler");
        const root = { problem: "", endLogin() { assert.fail("a cancelled run cannot end again"); } };
        new Function("root", "signIn", "Logic", handler[1])(root, signIn, { failureText() { return "timeout"; } });
        assert.equal(root.problem, "", "late " + owner + " cannot turn cancellation into failure");
    }
}

// Run the actual fixed command in a private PATH, with no inherited session.
// A caller's exported generic variable must not re-export the private URL.
function openerPrivacy(service) {
    const command = /id: browser\n[\s\S]*?\n        command: (\[[^\n]+\])/.exec(service);
    assert.ok(command, "the production opener argv is readable");
    const argv = JSON.parse(command[1]);
    const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "tailscale-opener-"));
    const privateUrl = "https://login.example.test/private-$(literal-data)";
    try {
        fs.symlinkSync("/bin/sh", path.join(scratch, "sh"));
        fs.writeFileSync(path.join(scratch, "xdg-open"), '#!/bin/sh\nprintf "argv=%s\\n" "$1"\n/usr/bin/env\n', { mode: 0o700, flag: "wx" });
        const result = execFileSync(argv[0], argv.slice(1), {
            env: { PATH: scratch, VGS_TEST_RUN: "1", VGS_TAILSCALE_AUTH_URL: privateUrl, url: "public-caller-value" },
            encoding: "utf8", timeout: 10000, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "pipe"]
        }).trim().split("\n");
        assert.equal(result[0], "argv=" + privateUrl, "the address remains one literal opener argument");
        assert.equal(result.slice(1).some(line => line.includes(privateUrl)), false, "descendants inherit no private address");
    } finally { fs.rmSync(scratch, { recursive: true, force: true }); }
}

openerPrivacy(serviceSource);
loginStop(serviceSource);
suite(load(file, commons));
// Evaluate the helper binding as two shell snapshots with one installed tree.
const helper = /readonly property string secondHelper: (.+)/.exec(serviceSource)[1];
const installed = path.resolve(__dirname, "../shell");
for (const snapshot of ["old", "new"]) {
    const resolved = new Function("Quickshell", "Qt", "return " + helper)(
        { shellDir: installed }, { resolvedUrl: relative => "file:///snapshots/" + snapshot + "/" + relative });
    assert.equal(resolved, path.join(installed, "plugins/vgs.tailscale/bin/second-network"));
}
const second = load(file, commons);
const secondView = plain(second.secondView({ state: "running", vpn: "passing", network: "other.example",
    peers: [{ ID: "nA", DNSName: "desk.other.example.", OS: "linux", Online: true }] }));
assert.equal(secondView.rows[0].secondary, "other.example");
assert.equal(secondView.rows[0].dnsName, "desk.other.example");
assert.equal(secondView.rows[0].connects, true);
assert.equal(secondView.rows[0].starred, false);
assert.equal(second.secondView({ state: "running", vpn: "unknown", network: "other.example",
    peers: [{ ID: "nA", DNSName: "desk.other.example.", OS: "linux" }] }).rows[0].connects, false);
assert.equal(second.secondView({ state: "removed" }).rows.length, 0);
assert.equal(second.secondView({ state: "unknown", url: "https://login.tailscale.com/a/123" }).url, undefined);
assert.equal(second.secondView({ state: "running", peers: [] }).rows.length, 0);
assert.equal(second.secondPoll(0, false), false);
assert.equal(second.secondPoll(1, false), true);
assert.equal(second.secondPoll(1, true), false);
// No production process or network. The fixed service and LocalAPI edges
// are replaced before the driver sees the synthetic account.
execFileSync("/usr/bin/python3", ["-I", "-B", "-c", String.raw`
import importlib.machinery, json, os, pathlib, tempfile, sys
from unittest.mock import Mock
with tempfile.TemporaryDirectory(dir=os.environ["XDG_RUNTIME_DIR"]) as scratch:
    for tool in ("pasta", "tailscaled"):
        stub = pathlib.Path(scratch) / tool
        stub.write_text("#!/bin/sh\nexit 1\n")
        stub.chmod(0o700)
    os.environ["PATH"] = scratch
    d = importlib.machinery.SourceFileLoader("second", sys.argv[1]).load_module()
    assert d.PASTA == scratch + "/pasta" and d.DAEMON == scratch + "/tailscaled"
    os.environ["XDG_RUNTIME_DIR"] = os.environ["XDG_STATE_HOME"] = scratch
    os.umask(0o077)
    d.run = Mock()
    d.VPN_FILES = [pathlib.Path(scratch) / name for name in ("helper", "record", "cache", "unit")]
    d.run.side_effect = FileNotFoundError
    assert d.vpn() == "off" and not d.run.called
    d.VPN_FILES[1].touch()
    assert d.vpn() == "unknown" and not d.run.called
    d.VPN_FILES[0].touch()
    assert d.vpn() == "unknown" and d.run.called
    d.run.side_effect = None
    for line, expected in [
        ("state=off reason=disarmed blocked=0 tunnel= profile= peers=", "off"),
        ("state=off reason=rule-missing blocked=0 tunnel= profile= peers=", "unknown"),
        ("state=passing reason=tunnel-up blocked=4 tunnel=wg0 profile=11111111-1111-1111-1111-111111111111 peers=", "passing"),
        ("state=holding reason=tunnel-down blocked=0 tunnel=wg0 profile=11111111-1111-1111-1111-111111111111 peers=", "holding"),
        ("state=passing reason=portal-open blocked=1 tunnel=wg0 profile=11111111-1111-1111-1111-111111111111 peers=", "unknown"),
        ("state=passing reason=tunnel-up", "unknown"),
        ("", "unknown"),
    ]:
        d.run.return_value = line
        assert d.vpn() == expected
    d.run.reset_mock()
    d.run.return_value = "state=off reason=rule-missing blocked=0 tunnel= profile= peers="
    assert d.connect()["state"] == "blocked"
    assert all("systemd-run" not in str(call) for call in d.run.call_args_list)
    for url in ("http://login.tailscale.com/a/abc", "https://login.tailscale.com.evil/a/abc",
                "https://login.tailscale.com/a/abc?next=x", "https://login.tailscale.com/a/abc\n"):
        assert not d.login_url(url)
    assert d.login_url("https://login.tailscale.com/a/0123456789abcdef")
    for status, headers, ok in [
        (101, {"Upgrade": "ts-dial", "Connection": "upgrade"}, True),
        (200, {"Dial-Self": "true"}, False), (302, {}, False),
        (101, {"Upgrade": "other", "Connection": "upgrade"}, False),
        (101, {"Upgrade": "ts-dial", "Connection": "upgrade", "Dial-Self": "true"}, False),
    ]:
        assert d.upgraded(status, headers) == ok
    d.vpn = Mock(return_value="off")
    owner = {"InvocationID": "a" * 32, "ControlGroup": "/user/" + d.UNIT}
    missing = "LoadState=not-found\nActiveState=inactive"
    sysunit = "\n".join(["LoadState=loaded", "Transient=yes", "ActiveState=active", "PartOf=" + d.SESSION,
        "ControlGroup=" + owner["ControlGroup"], "InvocationID=" + owner["InvocationID"],
        "ExecStart={ path=" + str(d.SCRIPT) + " ; argv[]=" + str(d.SCRIPT) + " start " + str(d.storage()) + " ; ignore_errors=no }"])
    d.control = Mock(return_value=sysunit)
    assert d.unit()["InvocationID"] == owner["InvocationID"]
    d.control.return_value = sysunit.replace("start ", "other ")
    try:
        d.unit()
        raise AssertionError("wrong unit")
    except ValueError:
        pass
    for name in (d.UNIT, d.TIMER):
        d.control.reset_mock()
        d.control.side_effect = lambda *args: "loaded" if "--value" in args else sysunit.replace("start ", "other ")
        try:
            d.stop_loaded(name)
            raise AssertionError("foreign unit accepted")
        except ValueError:
            assert not any(call.args[0] == "stop" for call in d.control.call_args_list)
    token = "c" * 32
    (d.runtime() / "pending").write_text(token)
    expiry = sysunit.replace("start " + str(d.storage()), "expire " + token)
    timer = sysunit + "\nTriggers=" + d.EXPIRY
    d.control.side_effect = [timer, expiry.replace(token, "d" * 32)]
    try:
        d.stop_loaded(d.TIMER)
        raise AssertionError("stale expiry accepted")
    except ValueError:
        assert d.control.call_args.args[-1] == d.EXPIRY
    d.control.side_effect = [timer, expiry, ""]
    d.stop_loaded(d.TIMER)
    assert d.control.call_args.args == ("stop", d.TIMER)
    d.control.side_effect = [sysunit.replace("ActiveState=active", "ActiveState=failed"), ""]
    d.stop_loaded(d.UNIT)
    assert d.control.call_args.args == ("stop", d.UNIT)
    d.unit = Mock(return_value=owner)
    d.control = Mock(return_value=missing)
    status = {"BackendState": "Running", "TUN": False, "CurrentTailnet": {"Name": "private.example"},
              "Self": {"ID": "nSelf"}, "Peer": {"nodekey:private": {
              "ID": "nTest", "TailscaleIPs": ["100.64.1.2"], "DNSName": "private.example."}}}
    d.api = Mock(side_effect=lambda unit, method, *args: status if method == "status" else {"ShieldsUp": True})
    d.unit.side_effect = [None, owner]
    d.control.side_effect = ["active", missing]
    d.run.reset_mock()
    d.run.return_value = ""
    d.socket_path = Mock()
    d.socket_path.return_value.parent = pathlib.Path(scratch) / "vgs-second"
    status.update(BackendState="NeedsLogin", AuthURL="https://login.tailscale.com/a/0123456789abcdef")
    assert d.connect() == {"state": "waiting", "url": status["AuthURL"]}
    assert "--on-active=5min" in d.run.call_args_list[0].args
    assert "--timer-property=RemainAfterElapse=no" in d.run.call_args_list[0].args
    assert "--property=PartOf=" + d.SESSION in d.run.call_args_list[1].args
    assert "--property=Restart=no" in d.run.call_args_list[1].args
    assert "--setenv=PATH=" + scratch in d.run.call_args_list[1].args
    assert d.api.call_args_list[-3].args[1:] == ("login-interactive", True)
    assert "private.example" not in str(d.run.call_args_list)
    d.unit.side_effect = d.control.side_effect = None
    d.control.reset_mock()
    d.unit.return_value = owner
    status.update(BackendState="Running", AuthURL="")
    assert d.view()["network"] == "private.example"
    assert "nodekey" not in json.dumps(d.view())
    marker = d.launch("nTest")["handle"]
    assert "nTest" not in marker and "private" not in marker
    d.os.execvp = Mock()
    d.terminal(marker)
    argv = d.os.execvp.call_args.args[1]
    assert all(value not in str(argv) for value in ("nTest", "private.example", "100.64.1.2"))
    assert any(value.startswith("ProxyCommand=") and marker in value for value in argv)
    assert "ClearAllForwardings=yes" in argv and "ControlPath=none" in argv and "/dev/null" in argv
    record = d.ticket_for(marker, True)
    assert record[-1] == "100.64.1.2"
    d.proxy(record)
    assert d.api.call_args.args[1:3] == ("dial", True)
    assert d.api.call_args.args[3]["Dial-Port"] == "22"
    assert d.api.call_args.args[3]["Dial-Host"] == "100.64.1.2"
    try:
        d.ticket_for(marker, True)
        raise AssertionError("replayed ticket")
    except FileNotFoundError:
        pass
    marker = d.launch("nTest")["handle"]
    owner["InvocationID"] = "b" * 32
    try:
        d.ticket_for(marker, True)
        raise AssertionError("stale ticket")
    except ValueError:
        pass
    pending = d.runtime() / "pending"
    pending.write_text("new")
    d.expire("old")
    assert pending.exists() and not d.control.called
    d.expire("new")
    assert not pending.exists() and not d.control.called
    root = d.storage()
    root.mkdir(parents=True, exist_ok=True)
    import base64
    def saved(key, node="nSelf"):
        prefs = json.dumps({"Config": {"PrivateNodeKey": key, "NodeID": node}}).encode()
        entry = {"_current-profile": base64.b64encode(b"profile-test").decode(),
                 "profile-test": base64.b64encode(prefs).decode()}
        (root / "state").write_text(json.dumps(entry))
    saved("privkey:" + "0" * 64)
    assert not d.confirmed(owner)
    saved("privkey:" + "1" * 64, "nMismatch")
    assert not d.confirmed(owner)
    saved("privkey:" + "1" * 64)
    assert d.confirmed(owner)
    assert d.api.call_args.args[1:] == ("logout", True)
    (root / "known_hosts").write_text("test")
    d.unit.return_value = None
    # A fired timer may still be visible while the expiry service is gone.
    d.control.side_effect = [timer + "\nSubState=elapsed", missing]
    assert d.remove()["state"] == "unconfirmed" and not root.exists()
    assert d.control.call_args.args[-1] == d.UNIT
    root.mkdir()
    (root / "known_hosts").write_text("test")
    pending.write_text(token)
    d.control.side_effect = [timer, expiry, OSError("timer stop failed"), missing]
    assert d.remove()["state"] == "unconfirmed" and not root.exists() and not pending.exists()
    d.control.side_effect = None
    root.mkdir()
    (root / "foreign").write_text("preserve")
    try:
        d.remove()
        raise AssertionError("foreign file cleanup")
    except ValueError:
        assert (root / "foreign").exists()
`, path.join(__dirname, "../shell/plugins/vgs.tailscale/bin/second-network")], {
    env: { PATH: "/usr/bin", TMPDIR: os.tmpdir(), HOME: os.tmpdir(), XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR }, timeout: 10000,
    stdio: ["ignore", "pipe", "inherit"]
});
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "tailscale-logic-"));
try {
    const source = fs.readFileSync(file, "utf8");
    for (const [name, needle, replacement] of [
        ["a missing command takes no change", 'writable: !missing && setupLine !== null && setupLine.tone === "ok",', 'writable: setupLine !== null && setupLine.tone === "ok",'],
        ["a writable value gives no reason", 'if (tailscale.writable) return "";', ''],
        ["a service that is off is told apart", 'tailscale.state === "service-off" ? "The', 'false ? "The'],
        ["the reason names the step", 'return step === "" ? cause +', 'return true ? cause +'],
        ["an unoffered setup line waits on the user", '        else if (setupLine.tone !== "ok") setupValue.available = false;\n', ''],
        ["a blocked service opens its step", 'cause + "; review [Tailscale service](page:vgs.tailscale/Settings/setup)."', 'cause + "; review [Tailscale in Details](page:vgs.tailscale/Details)."'],
        ["a target equal to the peer id", "targets[peer.ID] = { target: target,", "targets[peer.ID] = { target: peer.ID,"],
        ["a Mullvad node goes by its IPv4", "if (isMullvad(peer)) return address;", ""],
        ["the DNS name comes before the host name", 'if (dns !== "") return dns;', ""],
        ["the first IPv4, not the first address", "/^\\d{1,3}(\\.\\d{1,3}){3}$/.test(addresses[i])", "true"],
        ["one poll in flight", "if (state.flight) return { state: { flight: true,", "if (false) return { state: { flight: true,"],
        ["a refresh does not arm the watchdog", 'again: state.again || event === "refresh" }, effects: [] };', 'again: state.again || event === "refresh" }, effects: ["arm"] };'],
        ["the watchdog kills a poll in flight", 'effects: state.flight ? ["kill"] : [] };', "effects: [] };"],
        ["an open view polls fast", "return open || state === \"starting\" ? FAST_POLL_MS : idleSeconds * 1000;", "return idleSeconds * 1000;"],
        ["access denied is told apart", '{ kind: "access-denied", pattern: /access denied/i }', '{ kind: "access-denied", pattern: /prefs denied/i }'],
        ["a needed operator offers Allow", 'you can too, without a password.", "allow");', 'you can too, without a password.", "");'],
        ["a missing optional tool reads info", 'if (context.missing) return setupState("info"', 'if (context.missing) return setupState("warning"'],
        ["an offered service step reads warning", 'return setupState("warning", "Off"', 'return setupState("info", "Off"'],
        ["a service the user cannot turn on reads info", 'return setupState("info", unoffered.text', 'return setupState("warning", unoffered.text'],
        ["each unoffered service state names why", '    denied: { text: "Off", hint: "An administrator turned Tailscale off. VGS does not change that." }\n', ''],
        ["another account's operator reads info", 'return setupState("info", "Another user controls it"', 'return setupState("warning", "Another user controls it"'],
        ["the published setup value keeps its hint", 'if (setupLine.hint !== "") setupValue.hint = setupLine.hint;', ''],
        ["an unread operator is not Ready", 'context.operator !== "ready"', 'context.operator === "unread"'],
        ["an operator with no reading reads Ready", '    if (context.operator === "") return null;\n', ''],
        ["a service with no reading reads Not checked", '        if (context.service === "") return null;\n', ''],
        ["an exit node goes by its target", '"--exit-node=" + node.target]', '"--exit-node=" + node.id]'],
        ["the exit nodes are bounded", "var kept = rows.slice(0, max);", "var kept = rows.slice(0);"],
        ["the node in use survives the bound", "kept[kept.length - 1] = active;", ""],
        ["one Mullvad node a city", "return a.rank > held.rank;", "return false;"],
        ["the node in use keeps its city", "if (a.active !== held.active) return a.active;", ""],
        ["only an https sign-in page opens", "/https:\\/\\/[^\\s\"'<>]+/", "/[a-z]+:\\/\\/[^\\s\"'<>]+/"],
        ["a drawn line holds no markup start", "\\u007f<]/g", "\\u007f]/g"],
        ["absent service hides", ' || tailscale.backendPresent === false', ''],
        ["exit node uses a distinct icon", '(tailscale.exit === null ? "route" : "earth")', '"route"'],
        ["starting spins", 'tailscale.state === "starting" || ', ''],
        ["access needed warns", ' || !tailscale.writable', ''],
        ["a starting state polls fast", 'return open || state === "starting" ? FAST_POLL_MS', 'return open ? FAST_POLL_MS'],
        ["the suggested name drops its final dot", 'return { name: found[1].replace(/\\.$/, "").toLowerCase(), fault: "" };', 'return { name: found[1].toLowerCase(), fault: "" };'],
        ["no suggestion is read, not unread", 'if (lines.indexOf("No exit node suggestion is available.") !== -1) return { name: "", fault: "" };', ''],
        ["the selected account is the current one", 'current: item.selected === true', 'current: false'],
        ["a device carries its DNS name", 'dnsName: dnsLine(peer), online: peer.Online === true', 'dnsName: "", online: peer.Online === true'],
        ["a phone offers no connect", '"linux", "macos", "windows"', '"linux", "macos", "windows", "android"'],
        ["Tailscale's macOS spelling connects", 'return typeof peer.OS === "string" ? peer.OS.toLowerCase() : "";', 'return typeof peer.OS === "string" ? peer.OS : "";'],
        ["a device with no DNS name offers no connect", ' && dnsLine(peer) !== "";', ';'],
        ["a row carries whether it connects", 'dnsName: row.dnsName, connects: row.connects === true', 'dnsName: row.dnsName, connects: false'],
        ["a listed tag hides only Connect", 'connects: row.connects && !hidden', 'connects: row.connects'],
        ["the city in use survives the bound", 'var kept = keepActive(all, CITY_MAX);', 'var kept = all.slice(0, CITY_MAX);'],
        ["best available is the highest ranked", 'if (country.best === null || beats(ranked, country.best.node))', 'if (country.best === null)'],
        ["best available ranks online nodes first", 'var ranked = { active: false, online: node.online, rank: node.rank };', 'var ranked = { active: false, online: true, rank: node.rank };'],
        ["the devices value keeps its budget", 'while (bytes(devicesOut) > DEVICES_BYTES', 'while (bytes(devicesOut) > 2 * DEVICES_BYTES'],
        ["the floor stops only the account requests", 'var FLOOR_KINDS = ["add-account", "sign-in"];', 'var FLOOR_KINDS = ["add-account", "sign-in", "connect"];'],
        ["the floor stops the account requests", '    if (data.outdated === true && FLOOR_KINDS.indexOf(request.kind) !== -1)\n        return { refusal: "refused: action=" + request.kind + " state=outdated", update: true };\n', ''],
        ["the add transaction waits on no operator access", '    return tailscale.checkingSetup ? CHECKING_TEXT : "";\n}', '    return lockReason(tailscale, step);\n}'],
        ["an unread list draws the status account", '    if (!tailscale.accountsRead)\n', '    if (false)\n'],
        ["an accounts read needs tailscaled to answer", 'return REACHED.indexOf(state) !== -1 ? operator : "";', 'return operator;'],
        ["a pending reading over an unread list names no control", '        if (tailscale.checkingSetup) return hintState(', '        if (false) return hintState('],
        ["a running change over an unread list names no control", '        if (tailscale.action !== "") return hintState(', '        if (false) return hintState('],
        ["the remote must be a peer", "        if (!has(index.addresses, connection.remote.address)) return;\n", ""],
        ["a connection needs a listener on its port", "        if (!listened) return;\n", ""],
        ["a listener on another address holds no port", "&& (listener.address === connection.local.address || WILDCARDS.indexOf(listener.address) !== -1);", "&& true;"],
        ["a wildcard listener holds its port", " || WILDCARDS.indexOf(listener.address) !== -1);", ");"],
        ["an IPv4-mapped address reads as its IPv4", "return { address: mapped === null ? host : mapped[1],", "return { address: host,"],
        ["a scope suffix is dropped", '        host = host.split("%")[0];\n', ""],
        ["one peer counts once", "var peer = index.addresses[connection.remote.address];", "var peer = Object.assign({}, index.addresses[connection.remote.address], { id: connection.remote.address + \"/\" + connection.local.port });"],
        ["each kind once a peer", "if (found[peer.id].kinds.indexOf(kind) === -1) found[peer.id].kinds.push(kind);", "found[peer.id].kinds.push(kind);"],
        ["the PeerAPI port reads Tailscale", 'return ports.indexOf(port) !== -1 ? "tailscale" : port;', "return port;"],
        ["a since time carries over", "since: has(since, id) ? since[id] : now", "since: now"],
        ["an unread keeps the rows", 'case "unread": return { state: "unread", rows: previous.rows, count: previous.count };', 'case "unread": return { state: "unread", rows: [], count: 0 };'],
        ["a failed run is unread", "var table = code === 0 ? sockets(text) : null;", "var table = sockets(text);"],
        ["a line in another state is unread", "        else return null;\n    }\n    return out;", "    }\n    return out;"],
        ["userspace networking is told apart", '    if (!tun) return "userspace";\n', ""],
        ["a failed status read keeps the rows", '    if (state === "unavailable") return "unread";\n', ""],
        ["missing ss is told apart", 'return ssMissing ? "no-ss" : "read";', 'return "read";'],
        ["the index covers IPv6 addresses", "if (typeof address === \"string\" && address !== \"\") addresses[address.toLowerCase()] = entry;", "if (typeof address === \"string\" && address.indexOf(\":\") === -1) addresses[address.toLowerCase()] = entry;"],
        ["a tagged peer has no user", "user: isTagged(peer) ? \"\" : userName(", "user: false ? \"\" : userName("],
        ["the inbound value keeps its budget", "while (bytes(inboundOut) > INBOUND_BYTES", "while (bytes(inboundOut) > 2 * INBOUND_BYTES"],
        ["an unread read hides the held count", '(value.state === "read" || value.state === "unread")', 'value.state === "read"'],
        ["starred devices lead the list", "return Number(has(lifted, b.id)) - Number(has(lifted, a.id)) || onlineFirst(a, b);", "return onlineFirst(a, b);"],
        ["a starred row draws starred", "starred: starred.indexOf(row.id) !== -1 };", "starred: false };"],
        ["the star list keeps only node IDs", "return Array.isArray(value) ? value.filter(validId) : [];", "return Array.isArray(value) ? value : [];"],
        ["the online count covers every device", 'online: all.filter(function (row) { return row.online; }).length', 'online: all.slice(0, PEER_MAX).filter(function (row) { return row.online; }).length']
    ]) {
        assert.equal(source.split(needle).length - 1, 1, name + " mutation must match once");
        const mutant = path.join(scratch, "TailscaleLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, replacement));
        assert.throws(() => suite(load(mutant, commons)), undefined, "control: " + name);
        console.log("tailscale-logic: control=" + name + " red");
    }
} finally { fs.rmSync(scratch, { recursive: true, force: true }); }
console.log("tailscale-logic: passed");
