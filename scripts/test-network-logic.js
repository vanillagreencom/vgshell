#!/usr/bin/env node
// The network snapshot decisions under the same loader as QML. Every
// mutation changes production behavior; the suite must turn red on it.
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const file = path.join(__dirname, "../shell/plugins/vgs.network/NetworkLogic.js");
const nmcliFile = path.join(__dirname, "../shell/Commons/Nmcli.js");
const settingsFile = path.join(__dirname, "../shell/Commons/SettingValues.js");
const commons = { "qs.Commons 1.0": { Nmcli: load(nmcliFile), SettingValues: load(settingsFile), Reply: load(path.join(__dirname, "../shell/Commons/Reply.js")) } };
function activateSuite(source) {
    const match = source.match(/function activate\(row\) \{([\s\S]*?)\n    \}\n    function join\(row\)/);
    assert.ok(match);
    const activate = new Function("row", "Logic", "network", "busy", "join", "action", match[1]);
    const logic = load(file, commons);
    for (const [security, known, connected, want] of [
        ["Wpa2Eap", true, false, "connect"], ["WpaEap", true, false, "connect"],
        ["Wpa2Eap", false, false, "join"], ["WpaEap", false, false, "join"],
        ["Wpa2Eap", true, true, "disconnect"], ["Wpa2Psk", false, false, "connect"]
    ]) {
        const calls = [];
        const row = { security, known, connected };
        activate(row, logic, { writable: true }, false, value => calls.push(["join", value]), (kind, value) => calls.push([kind, value]));
        assert.deepEqual(calls, [[want, row]]);
    }
}
const body = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.network/NetworkBody.qml"), "utf8");
const release = fs.readFileSync(path.join(__dirname, "../shell/Ui/KillSwitchOff.qml"), "utf8");
const replies = load(path.join(__dirname, "../shell/Commons/Reply.js"));

// Network reaches the shared control with no VPN, profile list or setup
// reading. Run the actual button and dialog actions over a terminal double.
function releaseSuite(source) {
    const fallback = body.match(/readonly property var network: ([^\n]+)/);
    assert.ok(fallback);
    const unavailable = vm.runInNewContext(fallback[1], { values: {} });
    assert.equal(unavailable.state, "unavailable");
    assert.equal(unavailable.text, "");
    assert.equal(unavailable.wifiInterface, "");
    const binding = body.match(/KillSwitchOff \{[^}]*system: ([^\n]+)/);
    assert.ok(binding);
    const calls = [];
    let done;
    const offer = body.match(/KillSwitchOff \{[^}]*showButton: ([^\n]+)/);
    assert.ok(offer);
    const connectivity = body.match(/readonly property string connectivity: ([^\n]+)/);
    assert.ok(connectivity);
    const network = { state: "unavailable" };
    const system = { state: {}, turnOffKillSwitch(callback) { calls.push("release"); done = callback; return "ok"; } };
    const context = vm.createContext({
        Reply: replies, visible: true, pending: false, releasing: false, observedBlock: false, question: null, result: null,
        host: {}, release: { height: 40, mapToItem() { return { y: 20 }; }, forceActiveFocus() {} },
        Qt: { callLater() {} }, system: vm.runInNewContext(binding[1], { root: { shell: { system } } })
    });
    context.root = context;
    for (const name of ["ask", "askOff", "answer", "turnOff", "clear"]) {
        const method = source.match(new RegExp("    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?\\n    \\}"));
        assert.ok(method, name);
        vm.runInContext(method[0], context);
    }
    for (const name of ["step", "setup", "available"]) {
        const binding = source.match(new RegExp("readonly property \\w+ " + name + ": ([^\\n]+)"));
        assert.ok(binding, "the recovery view binds " + name);
        Object.defineProperty(context, name, { get: () => vm.runInContext(binding[1], context) });
    }
    Object.defineProperties(context, {
        asking: { get: () => context.question !== null },
        showButton: { get: () => vm.runInNewContext(offer[1], {
            root: { connectionState: network.state, connectivity: vm.runInNewContext(connectivity[1], { network }) },
            asking: context.asking, pending: context.pending,
            releasing: context.releasing, result: context.result
        }) }
    });
    const button = source.match(/objectName: "vpn-kill-switch-off"\s+visible: ([^\n]+)/);
    assert.ok(button);
    const shown = () => vm.runInContext(button[1], context);
    const hint = source.match(/visible: (release\.visible && root\.hint !== "")/);
    assert.ok(hint);
    context.hint = "Recovery";
    Object.defineProperty(context.release, "visible", { get: shown });
    system.state["vpn-kill-switch"] = { state: "ready", reason: "granted" };
    for (const [state, connectivity, expected] of [
        ["connected", "Full", false], ["limited", "Limited", true],
        ["connected", "None", true], ["connected", "Unknown", true],
        ["connected", undefined, true], ["unavailable", "Full", true],
        ["offline", "Full", true], ["portal", "Portal", true]
    ]) {
        Object.assign(network, { state, connectivity });
        assert.equal(shown(), expected, state + " " + connectivity);
        assert.equal(vm.runInContext(hint[1], context), expected, "hint: " + state + " " + connectivity);
    }
    network.state = "unavailable";
    for (const [step, expected] of [
        [{ state: "needed", reason: "never-set-up" }, false],
        [{ state: "needed", reason: "not-set-up" }, true],
        [{ state: "ready", reason: "granted" }, true],
        [{ state: "unknown", reason: "setup-unreadable" }, true],
        [undefined, true]
    ]) {
        system.state["vpn-kill-switch"] = step;
        assert.equal(shown(), expected, JSON.stringify(step));
    }
    system.state["vpn-kill-switch"] = { state: "needed", reason: "never-set-up" };
    context.observedBlock = true;
    assert.equal(shown(), true, "a holding rule takes precedence over a setup report");
    context.observedBlock = false;
    system.state["vpn-kill-switch"] = { state: "unknown", reason: "setup-unreadable" };
    const click = source.match(/objectName: "vpn-kill-switch-off"[\s\S]*?onClicked: ([^\n]+)/);
    assert.ok(click);
    context.host = null;
    vm.runInContext(click[1], context);
    assert.equal(context.asking, false, "a control without a host cannot open a question");
    context.host = {};
    vm.runInContext(click[1], context);
    assert.equal(context.asking, true);
    Object.assign(network, { state: "connected", connectivity: "Full" });
    assert.equal(shown(), true, "a new full reading keeps the question");
    assert.deepEqual(calls, []);
    context.answer(false);
    assert.equal(shown(), false, "Cancel ends the offer on a full connection");
    assert.deepEqual(calls, []);
    network.connectivity = "Unknown";
    vm.runInContext(click[1], context);
    context.answer(true);
    network.connectivity = "Full";
    assert.equal(shown(), true, "a new full reading keeps a pending request");
    context.answer(true);
    assert.deepEqual(calls, ["release"]);
    assert.equal(context.pending, true);
    assert.equal(context.result, null);
    system.state["vpn-kill-switch"] = { state: "ready", reason: "granted" };
    done({ code: 0, reason: null });
    assert.equal(context.pending, false);
    assert.equal(shown(), true, "a later block must remain recoverable after verified off");
    assert.equal(context.result.text, "The VPN kill switch was turned off.");
    vm.runInContext(click[1], context);
    assert.equal(context.asking, true, "the same button can ask again without reopening the pane");
    context.answer(false);
    context.clear();
    assert.equal(context.result, null);
    assert.equal(shown(), false, "a full connection hides recovery after the result clears");
    network.connectivity = "None";
    assert.equal(shown(), true, "reopening restores recovery");
    vm.runInContext(click[1], context);
    context.answer(true);
    context.clear();
    done({ code: 0, reason: null });
    assert.equal(context.result, null, "a closed view discards a late result");
}
releaseSuite(release);
assert.throws(() => releaseSuite(release.replace("if (accepted && !releasing)", "if (!releasing)")), "Cancel must never release");

const service = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.network/Service.qml"), "utf8");
const dnsReading = service.match(/function dnsReading\(\) \{[^]*?\n    \}/)[0];
const publishDns = service.match(/function publish\(\) \{[^]*?\n    \}/)[0];
const dnsStatus = {};
const dnsLogic = load(file, commons);
for (const [state, reason, serviceState, serviceReason, start, message] of [
    ["unknown", "resolved-inactive", "needed", "inactive", true, /stopped/],
    ["unknown", "resolved-inactive", "absent", "unit-missing", false, /missing/],
    ["unknown", "resolved-inactive", "denied", "unit-masked", false, /masked/],
    ["unknown", "resolved-inactive", "denied", "resolv-conf-not-stub", false, /manage DNS.*\/etc\/resolv.conf/],
    ["unknown", "resolv-conf-not-stub", "ready", "active", false, /\/etc\/resolv.conf.*stub-resolv.conf/],
    ["nixos", "resolved-inactive", "needed", "inactive", false, /NixOS/],
    ["needed", "not-set", "ready", "active", false, /^$/]
]) {
    const dnsSteps = { "service-resolved": { state: serviceState, reason: serviceReason } };
    for (const provider of ["cloudflare", "google", "custom"]) dnsSteps["dns-" + provider] = { state, reason };
    const dns = vm.runInNewContext(dnsReading + "\ndnsReading()", { dnsSteps });
    assert.equal(dns.startResolver === true, start, serviceReason);
    const shell = { status: { set(key, value) { dnsStatus[key] = value; return "ok"; }, isOk: reply => reply === "ok" } };
    vm.runInNewContext(publishDns + "\npublish()", { shell, dns, snapshot: {}, state: "connected", nmcliPresent: true,
        hotspot: {}, Logic: dnsLogic });
    assert.equal(dnsStatus.dnsResolver.action, start, serviceReason);
    assert.match(dns.disabledReason || dns.hint, message);
    if (serviceReason === "resolv-conf-not-stub") assert.doesNotMatch(dns.disabledReason, /stub-resolv.conf/);
}
const joinForm = fs.readFileSync(path.join(__dirname, "../shell/plugins/vgs.network/NetworkJoin.qml"), "utf8");
function refusalSuite(bodySource, formSource, serviceSource) {
    const Logic = load(file, commons);
    const run = (source, name, context) => {
        const fn = source.match(new RegExp("function " + name + "\\([^]*?\\n    \\}"));
        assert.ok(fn, name);
        return vm.runInNewContext(fn[0] + "\n" + name, context);
    };
    const reply = "refused: device=absent";
    const panel = { Logic, network: { state: "connected" }, localProblem: "", addressDevice: "wlan0",
        shell: { ipc: { call() { return reply; } } } };
    panel.answered = run(bodySource, "answered", panel);
    run(bodySource, "readAddresses", panel)();
    assert.equal(panel.localProblem, Logic.actionProblem(reply));
    const form = { Logic, canSubmit: true, shell: {}, password: { text: "private-data", clear() { this.text = ""; } },
        owner: "form", interfaceName: "wlan0", ssid: { text: "network" }, target: null, enterprise: false,
        identity: { text: "" }, domain: { text: "" }, root: { finish() {} } };
    Logic.attachService({ startJoin() { return reply; } });
    run(formSource, "submit", form)();
    assert.equal(form.notice, Logic.actionProblem(reply));
    assert.equal(form.password.text, "");
    assert.match(bodySource, /Reply\.saveRefusal\("showDisconnected", reply\)/);
    assert.match(bodySource, /label: "Show icon when not connected"/);
    assert.match(bodySource, /text: "Auto-join networks"/);
    assert.match(bodySource, /linkText: visible \? "Use it for the internet"/);
    assert.match(bodySource, /Reply\.openSettingsFile\(.*save,/);
    assert.match(bodySource, /hintLink: root\.failedSave\?\.action/);
    assert.match(serviceSource, /const notice = Logic\.joinProblem\(value\)/);
}
refusalSuite(body, joinForm, service);
function portalSuite(source) {
    const connectivity = source.match(/^        connectivity: (.*),$/m);
    assert.ok(connectivity);
    for (const checkedConnectivity of ["Full", "Limited", "None", "Unknown"]) {
        const published = connectivityProblem => vm.runInNewContext(connectivity[1], { checkedConnectivity, connectivityProblem });
        assert.equal(published(""), checkedConnectivity);
        assert.equal(published("failed"), "Unknown", "a failed check cannot hide recovery behind a stale Full");
    }
    const open = source.match(/function openPortal\(\) \{[\s\S]*?\n    \}/);
    const check = source.match(/function checkConnectivity\(\) \{[\s\S]*?\n    \}/);
    const finish = source.match(/function finishConnectivity\(text, code\) \{[\s\S]*?\n    \}/);
    const remember = source.match(/function rememberPortal\(key\) \{[\s\S]*?\n    \}/)?.[0] || "";
    const offered = source.match(/readonly property bool portalAvailable: (.*)/);
    assert.ok(open && check && finish && offered);
    const offer = new Function("portalConnectionKey", "state", "portalRemembered", "return " + offered[1]);
    for (const [key, state, expected] of [["wlan0", "portal", true], ["wlan0", "limited", false],
        ["wlan0", "connected", false], ["", "portal", false]]) assert.equal(offer(key, state, false), expected);
    for (const [available, missing, launchReply, expected] of [
        [false, [], "ok", "refused: portal=unavailable"],
        [true, ["xdg-open"], "ok", "refused: portal=missing-tool"],
        [true, [], "ok", "ok"], [true, [], "refused: run=failed", "refused: run=failed"]
    ]) {
        const calls = [];
        const offers = [];
        let randomReads = 0;
        const context = { portalAvailable: available, problem: "", Logic: load(file, commons), state: "portal",
            console: { warn() {} }, Date: { now: () => { throw new Error("clock read"); } }, Math: { random: () => ++randomReads / 4 },
            shell: { requirements: { missing, offer(value) { offers.push(value); } },
                run: { detached(argv) { calls.push(argv); return launchReply; } } } };
        vm.createContext(context);
        vm.runInContext(open[0], context);
        assert.equal(context.openPortal(), expected);
        assert.deepEqual(JSON.parse(JSON.stringify(calls)), available && missing.length === 0
            ? [["xdg-open", "http://captive.apple.com/hotspot-detect.html?4"]] : []);
        assert.deepEqual(JSON.parse(JSON.stringify(offers)), available && missing.length !== 0 ? [["xdg-open"]] : []);
        assert.equal(context.problem !== "", available && missing.length === 0 && launchReply !== "ok");
        if (context.problem) assert.match(context.problem, /sign-in page.*Choose Sign in again/);
        if (available && missing.length === 0) {
            assert.equal(context.openPortal(), launchReply);
            assert.equal(calls[1][1], "http://captive.apple.com/hotspot-detect.html?8");
            assert.equal(randomReads, 2);
        }
        context.shell = null;
        assert.equal(context.openPortal(), "refused: portal=unavailable");
    }
    for (const [key, supported, enabled, present, running, pending, expected] of [
        ["wlan0", true, true, true, false, null, true], ["", true, true, true, false, null, false],
        ["wlan0", false, true, true, false, null, false], ["wlan0", true, false, true, false, null, false],
        ["wlan0", true, true, false, false, null, false], ["wlan0", true, true, true, true, null, false],
        ["wlan0", true, true, true, false, {}, false]
    ]) {
        const probe = { running };
        const context = { portalConnectionKey: key, access: "allowed", connectivityGeneration: 3, connectivityRequest: pending,
            nmcliPresent: present, connectivityProbe: probe, Logic: load(file, commons),
            Networking: { canCheckConnectivity: supported, connectivityCheckEnabled: enabled } };
        vm.createContext(context);
        vm.runInContext(check[0], context);
        context.checkConnectivity();
        assert.equal(probe.running, running || expected);
        assert.deepEqual(JSON.parse(JSON.stringify(context.connectivityRequest)), expected ? { key, generation: 3 } : pending);
    }
    const deniedProbe = { running: false };
    const denied = { portalConnectionKey: "wlan0", access: "denied", Logic: load(file, commons), connectivityGeneration: 3, connectivityRequest: null,
        nmcliPresent: true, connectivityProbe: deniedProbe,
        Networking: { canCheckConnectivity: true, connectivityCheckEnabled: true } };
    vm.createContext(denied);
    vm.runInContext(check[0], denied);
    denied.checkConnectivity();
    assert.equal(deniedProbe.running, false);
    assert.equal(denied.connectivityRequest, null);
    denied.access = "auth";
    denied.checkConnectivity();
    assert.equal(deniedProbe.running, false);
    assert.equal(denied.connectivityRequest, null);
    const logic = load(file, commons);
    for (const [text, code, expected] of [["portal\n", 0, "Portal"], ["full\n", 0, "Full"],
        ["limited", 0, "Limited"], ["none", 0, "None"], ["unknown", 0, "Unknown"],
        ["portal", 1, "Unknown"], ["garbage", 0, "Unknown"]]) assert.equal(logic.checkedConnectivity(text, code), expected);
    for (const [key, generation, request, text, code, expected, retry] of [
        ["wlan0", 3, { key: "wlan0", generation: 3 }, "portal", 0, "Portal", false],
        ["wlan0", 3, { key: "wlan0", generation: 3 }, "full", 0, "Full", false],
        ["wlan1", 3, { key: "wlan0", generation: 3 }, "portal", 0, "Unknown", true],
        ["wlan0", 5, { key: "wlan0", generation: 3 }, "portal", 0, "Unknown", true],
        ["wlan0", 3, null, "portal", 0, "Unknown", false],
        ["wlan0", 3, { key: "wlan0", generation: 3 }, "portal", 1, "Unknown", false]
    ]) {
        let retries = 0;
        const context = { portalConnectionKey: key, connectivityGeneration: generation, connectivityRequest: request,
            checkedConnectivity: "Unknown", portalRemembered: false, connectivityProblem: "", Logic: logic,
            Networking: { connectivityCheckEnabled: true }, checkConnectivity() {}, console: { warn() {} },
            Qt: { callLater() { retries++; } } };
        context.root = context;
        vm.createContext(context);
        vm.runInContext(remember + "\n" + finish[0], context);
        context.finishConnectivity(text, code);
        assert.equal(context.checkedConnectivity, expected);
        assert.equal(context.connectivityRequest, null);
        assert.equal(retries, Number(retry));
    }
    const recovery = { portalConnectionKey: "wlan0", connectivityGeneration: 3,
        connectivityRequest: null, checkedConnectivity: "Portal", portalRemembered: true, connectivityProblem: "",
        Logic: logic, Networking: { connectivityCheckEnabled: true }, console: { warn() {} }, Qt: { callLater() {} } };
    recovery.root = recovery;
    vm.createContext(recovery);
    vm.runInContext(remember + "\n" + finish[0], recovery);
    for (const [text, code, expected, failed] of [["", 1, "Portal", true], ["full", 0, "Full", false]]) {
        recovery.connectivityRequest = { key: "wlan0", generation: 3 };
        recovery.finishConnectivity(text, code);
        assert.equal(recovery.checkedConnectivity, expected);
        assert.equal(recovery.connectivityProblem !== "", failed);
    }
    const polling = source.match(/running: (root.portalConnectionKey[^]*?)\n        onTriggered/);
    const interval = source.match(/readonly property int connectivityInterval: ([^\n]*)/);
    assert.ok(polling && interval);
    assert.match(source, /interval: root\.connectivityInterval/);
    const polls = new Function("Logic", "root", "Networking", "return " + polling[1]).bind(null, logic);
    const delay = new Function("state", "leaseCount", "return " + interval[1]);
    for (const [key, value, state, failed, leases, enabled, expected, milliseconds] of [
        ["wlan0", "Portal", "portal", false, 0, true, true, 10000],
        ["wlan0", "Full", "connected", false, 0, true, false, 300000],
        ["wlan0", "Full", "connected", false, 1, true, true, 10000],
        ["wlan0", "Full", "connected", true, 0, true, true, 300000],
        ["wlan0", "Unknown", "connected", false, 0, true, true, 300000],
        ["wlan0", "Limited", "limited", false, 0, true, true, 300000],
        ["wlan0", "Limited", "limited", false, 1, true, true, 10000],
        ["", "Unknown", "connected", true, 0, true, false, 300000],
        ["wlan0", "Portal", "portal", false, 0, false, false, 10000]
    ]) {
        const root = { portalConnectionKey: key, checkedConnectivity: value, state, leaseCount: leases,
            connectivityProblem: failed ? "unavailable" : "", access: "allowed", nmcliPresent: true };
        assert.equal(polls(root, { canCheckConnectivity: true, connectivityCheckEnabled: enabled }), expected);
        assert.equal(delay(state, leases), milliseconds);
    }
    for (const [access, present] of [["denied", true], ["auth", true], ["allowed", false]]) assert.equal(polls({ portalConnectionKey: "wlan0",
        checkedConnectivity: "Unknown", state: "connected", leaseCount: 0, connectivityProblem: "unavailable", access, nmcliPresent: present },
        { canCheckConnectivity: true, connectivityCheckEnabled: true }), false);
    const seed = source.match(/property string checkedConnectivity: ([^\n]*)/);
    const follow = source.match(/onNativeConnectivityChanged: \{([^]*?)\n    \}/);
    const appears = source.match(/onNmcliPresentChanged: \{([^]*?)\n    \}/);
    const observation = source.match(/readonly property var portalObservation: ([^]*?)\n    readonly property string portalConnectionKey:/);
    const link = source.match(/readonly property string portalConnectionKey: ([^\n]*)/);
    const change = source.match(/function observePortalLinks\(\) \{([^]*?)\n    \}/);
    const enable = source.match(/function onConnectivityCheckEnabledChanged\(\) \{([^]*?)\n        \}/);
    assert.ok(seed && follow && appears && observation && link && change && enable);
    assert.equal(new Function("nativeConnectivity", "return " + seed[1])("Portal"), "Portal");
    const context = { nativeConnectivity: "Unknown", checkedConnectivity: "Unknown", connectivityGeneration: 0,
        portalConnectionKey: "", previousPortalObservation: null, portalRemembered: false,
        Networking: { wifiEnabled: true, connectivityCheckEnabled: true },
        connectivityProblem: "unavailable", nmcliPresent: true, access: "allowed", checks: 0, publish() {},
        Logic: logic, checkConnectivity() {}, console: { warn() {} }, Qt: { callLater() { context.checks++; } } };
    context.root = context;
    vm.createContext(context);
    vm.runInContext([remember, finish[0], `function follow() {${follow[1]}}`, `function appears() {${appears[1]}}`,
        `function changeLink() {${change[1]}}`, `function enableChecks() {${enable[1]}}`].join("\n"), context);
    const observe = new Function("devices", "DeviceType", "Networking", "hotspotOwnsRadio", "Logic", "return " + observation[1]);
    const linkKey = new Function("portalObservation", "return " + link[1]);
    function device(name, type, network, connected = true) {
        return { name, type, connected, networks: { values: network ? [{ name: network, connected: true }] : [] } };
    }
    function discover(...devices) {
        context.portalObservation = observe(devices, { Wifi: "wifi", Wired: "wired" }, context.Networking, false, logic);
        context.portalConnectionKey = linkKey(context.portalObservation);
        context.changeLink();
    }
    function join(name) { discover(...(name ? [device("wlan0", "wifi", name)] : [])); }
    function current() {
        const state = logic.state("running", true, true, "allowed", context.portalConnectionKey !== "", context.checkedConnectivity,
            context.Networking.connectivityCheckEnabled, true, true);
        return [state, offer(context.portalConnectionKey, state, context.portalRemembered)];
    }
    function native(reading) {
        context.nativeConnectivity = reading;
        context.follow();
    }
    const hotel = device("wlan0", "wifi", "Hotel Wi-Fi");
    native("Portal");
    discover(device("wlan0", "wifi"));
    assert.deepEqual(current(), ["portal", true], "Sign in with the active Wi-Fi row still loading");
    native("Limited");
    context.connectivityRequest = { key: context.portalConnectionKey, generation: context.connectivityGeneration };
    for (const [stage, devices] of [
        ["its active Wi-Fi row", [hotel]],
        ["a second connected device", [hotel, device("eth0", "wired")]]
    ]) {
        discover(...devices);
        assert.deepEqual(current(), ["limited", true], "Sign in after startup discovers " + stage);
    }
    context.finishConnectivity("full", 0);
    assert.deepEqual(current(), ["limited", true], "a superseded probe cannot hide Sign in after device discovery");
    native("Full");
    native("Limited");
    assert.deepEqual(current(), ["limited", false], "Full clears the Portal remembered through startup");
    const ethernet = device("eth0", "wired");
    const unplugged = device("eth0", "wired", null, false);
    for (const limitedBeforeActivation of [true, false]) {
        discover(hotel, unplugged);
        native("Portal");
        if (limitedBeforeActivation) native("Limited");
        discover(hotel, ethernet);
        if (!limitedBeforeActivation) native("Limited");
        assert.deepEqual(current(), ["limited", false], "Sign in clears when an already-visible Ethernet device connects");
    }
    discover();
    join("Hotel Wi-Fi");
    for (const [result, state, visible] of [["Portal", "portal", true], ["Limited", "limited", true],
        ["Full", "connected", false], ["Limited", "limited", false]]) {
        native(result);
        assert.equal(context.checkedConnectivity, result);
        assert.equal(context.connectivityProblem, "");
        assert.deepEqual(current(), [state, visible], `Sign in after a native ${result} result`);
    }
    for (const [result, state, visible] of [["portal", "portal", true], ["limited", "limited", true], ["full", "connected", false]]) {
        context.connectivityRequest = { key: context.portalConnectionKey, generation: context.connectivityGeneration };
        context.finishConnectivity(result, 0);
        assert.deepEqual(current(), [state, visible], `Sign in after an explicit ${result} result`);
    }
    native("Portal");
    const hotelKey = context.portalConnectionKey;
    context.connectivityRequest = { key: hotelKey, generation: context.connectivityGeneration };
    join("Office Wi-Fi");
    assert.notEqual(context.portalConnectionKey, hotelKey, "two networks on the same Wi-Fi adapter have distinct keys");
    context.finishConnectivity("portal", 0);
    native("Limited");
    assert.deepEqual(current(), ["limited", false], "a replacement link inherits neither the earlier Portal nor its late probe");
    native("Portal");
    join("");
    join("Office Wi-Fi");
    native("Limited");
    assert.deepEqual(current(), ["limited", false], "rejoining after disconnect starts with no portal memory");
    native("Portal");
    for (const enabled of [false, true]) {
        context.Networking.connectivityCheckEnabled = enabled;
        context.enableChecks();
    }
    native("Limited");
    assert.deepEqual(current(), ["limited", false], "disable and enable clears earlier Portal evidence");
    context.checks = 0;
    context.appears();
    assert.equal(context.checks, 1);

}
portalSuite(service);
for (const [before, after] of [
    ["!portalAvailable", "false"],
    ['shell.requirements.missing.includes("xdg-open")', "false"],
    ['portalConnectionKey === "" ||', ""],
    ["!Networking.canCheckConnectivity ||", ""],
    ["!Networking.connectivityCheckEnabled ||", ""],
    ["|| !nmcliPresent", ""],
    ['!Logic.canCheckAccess(access) ||', ""],
    ['Logic.canCheckAccess(root.access) && ', ""],
    ["&& root.nmcliPresent", ""],
    ["connectivityProbe.running ||", ""],
    ["connectivityRequest !== null", "false"],
    ["pending.key !== portalConnectionKey ||", ""],
    ["pending.generation !== connectivityGeneration", "false"],
    ['if (value === "Unknown")', "if (false)"],
    ['root.connectivityProblem !== "" ||', ""],
    ['root.checkedConnectivity === "Unknown"\n            ||', "false ||"],
    ['? 10000 : 300000', '? 10000 : 10000'],
    ['connectivityInterval: state === "portal" || leaseCount > 0', 'connectivityInterval: leaseCount > 0'],
    ['connectivityInterval: state === "portal" || leaseCount > 0', 'connectivityInterval: state === "portal" || false'],
    ['interval: root.connectivityInterval', 'interval: 10000'],
    ['|| root.leaseCount > 0)', ')'],
    ['property string checkedConnectivity: nativeConnectivity', 'property string checkedConnectivity: "Unknown"'],
    ['onNativeConnectivityChanged: {\n        connectivityGeneration++;\n        checkedConnectivity = nativeConnectivity;', 'onNativeConnectivityChanged: {\n        connectivityGeneration++;\n        checkedConnectivity = "Unknown";'],
    ['else Qt.callLater(root.checkConnectivity);', 'else void 0;'],
    ['Math.random().toString(16).slice(2)', 'String(Date.now())'],
    ['Math.random().toString(16).slice(2)', '"4"'],
    ['state === "portal"', '["portal", "limited"].includes(state)']
]) {
    assert.ok(service.includes(before));
    assert.throws(() => portalSuite(service.replace(before, after)));
}
console.log("network-logic: control=portal launch and native checks red");
function promptDescriptionSuite(source) {
    const dialog = source.slice(source.indexOf('objectName: "network-prompt"'));
    const description = dialog.match(/Accessible\.description: ([^\n]+)/);
    assert.ok(description);
    const read = new Function("root", "return " + description[1]);
    for (const [name, reason, expected] of [
        ["VGS Smoke Wi-Fi", "saved-password-failure", "VGS Smoke Wi-Fi. saved-password-failure"],
        ["<b>Hotel</b>", "", "<b>Hotel</b>"], ["", "", ""]
    ]) assert.equal(read({ promptName: name, network: { problem: reason } }), expected);
    assert.equal(read({ promptName: "Hotel", localProblem: "busy", network: { problem: "old" } }), "Hotel. busy");
}
promptDescriptionSuite(body);
assert.throws(() => promptDescriptionSuite(body.replace('Accessible.description: [root.promptName, root.localProblem || root.network.problem || ""].filter(Boolean).join(". ")', 'Accessible.description: ""')));
console.log("network-logic: control=dialog description names network red");
function promptReasonSuite(serviceSource, bodySource) {
    const failed = serviceSource.match(/function failed\(n, reason\) \{[\s\S]*?\n    \}/);
    const hint = bodySource.match(/Callout \{\s*objectName: "network-problem"[\s\S]*?visible: ([^\n]*)/);
    const message = bodySource.match(/objectName: "network-prompt-reason"[\s\S]*?text: ([^\n]*)/);
    assert.ok(failed && hint && message);
    const failure = bodySource.match(/Callout \{\s*id: unavailableNotice[^}]*\}/);
    const action = bodySource.match(/Callout \{\s*objectName: "network-problem"[^}]*\}/);
    const content = bodySource.match(/Column \{\s*id: content[^}]*\}/);
    assert.ok(failure && action && content);
    const read = (control, key) => {
        const binding = control[0].match(new RegExp(key + ": ([^\\n]+)"));
        assert.ok(binding, key);
        return new Function("root", "Logic", "return " + binding[1]);
    };
    const logic = load(file, commons);
    const root = { network: { state: "unavailable", text: "service-state", problem: "action-failure" },
        localProblem: "refused-action", shareTarget: null, joinTarget: undefined };
    const unavailable = bodySource.match(/readonly property bool unavailable: ([^\n]+)/);
    assert.ok(unavailable);
    const failedRead = new Function("network", "return " + unavailable[1]);
    const calls = [];
    root.shell = { ipc: { call: (...args) => { calls.push(args); return "ok"; } } };
    root.answered = reply => reply;
    for (const state of ["unavailable", "connected"]) {
        root.network.state = state;
        root.unavailable = failedRead(root.network);
        assert.equal(read(failure, "visible")(root), state === "unavailable");
        assert.equal(read(content, "visible")(root), state !== "unavailable");
        assert.equal(read(failure, "tone")(root), "warning");
        assert.equal(read(action, "tone")(root), "danger");
        assert.equal(read(action, "text")(root), "refused-action");
    }
    root.network.state = "unavailable";
    root.unavailable = true;
    assert.equal(read(failure, "text")(root, logic), root.network.text);
    assert.equal(read(failure, "title")(root), root.localProblem);
    root.network.text = "";
    assert.equal(read(failure, "text")(root, logic), logic.stateText("unavailable"));
    assert.ok(read(failure, "linkText")(root));
    read(failure, "onActivated")(root);
    assert.deepEqual(calls, [["refresh", ""]]);
    const visible = new Function("text", "root", "return " + hint[1]);
    const reasonText = new Function("root", "return " + message[1]);
    assert.equal(reasonText({ localProblem: "busy", network: { problem: "old" } }), "busy");
    for (const known of [true, false]) {
        const n = { name: "Hotel", security: 2 };
        const context = { operation: { network: n, kind: "connect", key: "hotel", known },
            problem: "", prompt: null, securityVariants: { Wpa2Psk: 2 }, failureVariants: { NoSecrets: 1 },
            Logic: load(file, commons), finishOperation() { context.operation = null; } };
        vm.createContext(context);
        vm.runInContext(failed[0], context);
        context.failed(n, 1);
        assert.equal(context.prompt.name, "Hotel");
        // The reason states the failure alone: the line under it asks for
        // the password, so a request here would ask twice.
        assert.equal(context.problem, known ? "NetworkManager needed a password to connect." : "");
        assert.equal(reasonText({ network: { problem: context.problem } }), context.problem);
        assert.equal(visible(context.problem, { prompting: true, network: { state: "connected" } }), false);
        assert.equal(visible(context.problem, { prompting: false, network: { state: "connected" } }), known);
        context.operation = { network: n, kind: "connect", key: "hotel", known };
        n.security = 3;
        context.securityVariants.Wpa2Eap = 3;
        context.failed(n, 1);
        assert.equal(context.prompt, null);
        assert.match(context.problem, /identity and domain.*administrator/);
    }
}
promptReasonSuite(service, body);
for (const [control, tone, wrong] of [
    ['id: unavailableNotice', 'warning', 'danger'],
    ['objectName: "network-problem"', 'danger', 'warning']
]) {
    const binding = new RegExp("(" + control + '[^}]*tone: )"' + tone + '"');
    const mutant = body.replace(binding, '$1"' + wrong + '"');
    assert.notEqual(mutant, body);
    assert.throws(() => promptReasonSuite(service, mutant), { code: "ERR_ASSERTION" });
}
for (const [before, after] of [
    ['visible: root.unavailable', 'visible: false'],
    ['text: root.network.text || Logic.stateText("unavailable")', 'text: root.localProblem'],
    ['title: root.localProblem', 'title: ""'],
    ['visible: !root.unavailable && root.shareTarget', 'visible: root.shareTarget'],
    ['linkText: "Try again"', 'linkText: ""'],
    ['onActivated: root.answered(root.shell.ipc.call("refresh", ""))', 'onActivated: root.answered("ok")']
]) {
    assert.equal(body.split(before).length, 2, before);
    assert.throws(() => promptReasonSuite(service, body.replace(before, after)), { code: "ERR_ASSERTION" }, before);
}
assert.throws(() => promptReasonSuite(service, body.replace('visible: text !== "" && !root.prompting', 'visible: text !== ""')));
assert.throws(() => promptReasonSuite(service, body.replace('text: root.localProblem || root.network.problem || ""', 'text: ""')));
const firstTimeReason = service.replace(/(problem = pending\.known \? [^\n]* : )"";/, '$1"unexpected-reason";');
assert.notEqual(firstTimeReason, service);
assert.throws(() => promptReasonSuite(firstTimeReason, body));
const twoRequests = service.replace('Logic.promptReason(reasonName)', '"Enter the Wi-Fi password again."');
assert.notEqual(twoRequests, service);
assert.throws(() => promptReasonSuite(twoRequests, body));
console.log("network-logic: control=prompt reason drawn once, asks nothing and absent for first join red");
activateSuite(body);
assert.equal(body.split("!row.known && Logic.supportsEnterprise").length - 1, 1);
assert.throws(() => activateSuite(body.replace("!row.known && Logic.supportsEnterprise", "Logic.supportsEnterprise")));
console.log("network-logic: control=saved enterprise reconnect red");
function joinAdapterSuite(source) {
    const join = source.match(/function join\(row\) \{[\s\S]*?\n    \}/);
    const close = source.match(/function closeJoin\(\) \{[\s\S]*?\n    \}/);
    const changed = source.match(/onNetworkChanged: \{([\s\S]*?)\n    \}\n    function answered/);
    assert.ok(join && close && changed);
    // Execute the production handlers with the form's binding delivered
    // before the network-change handler. Smoke owns the real device removal.
    for (const [target, nextInterface, enabled, present, closed] of [
        [null, "wlan1", true, true, true], [{ interface: "wlan0" }, "wlan1", true, true, true],
        [null, "wlan0", false, true, true], [null, "wlan0", true, false, true],
        [null, "wlan0", true, true, false]
    ]) {
        let clears = 0;
        const state = { unavailable: false, network: { writable: true, wifiInterface: "wlan0", wifiEnabled: true, hasWifi: true },
            busy: false, shell: { requirements: { missing: [] } }, joinTarget: undefined, joinInterface: "",
            joinLoader: { item: null }, closeShare() {}, promptKey: "" };
        vm.createContext(state);
        vm.runInContext(join[0] + "\n" + close[0] + "\nfunction changed() {" + changed[1] + "\n}", state);
        state.join(target);
        assert.equal(state.joinInterface, "wlan0");
        state.joinLoader.item = { interfaceName: nextInterface, clear() { clears++; } };
        state.network = { writable: true, wifiInterface: nextInterface, wifiEnabled: enabled, hasWifi: present };
        state.changed();
        assert.equal(clears, Number(closed));
        assert.equal(state.joinInterface, closed ? "" : "wlan0");
        assert.equal(state.joinTarget, closed ? undefined : target);
    }
}
joinAdapterSuite(body);
const adapterGuard = "joinTarget !== undefined && joinInterface !== network.wifiInterface";
assert.equal(body.split(adapterGuard).length - 1, 1);
assert.throws(() => joinAdapterSuite(body.replace(adapterGuard, "joinLoader.item !== null && joinLoader.item.interfaceName !== network.wifiInterface")));
console.log("network-logic: control=adapter binding delivered before close red");
function initialFocusSuite(source) {
    const binding = source.match(/readonly property Item initialFocus: ([^]*?)\n    readonly property string promptName:/);
    assert.ok(binding);
    const initialFocus = new Function("prompting", "showHotspot", "expanded", "password", "hotspotSwitch", "radio", "list", "root", "unavailable", "unavailableNotice", "release",
        "return " + binding[1]);
    const password = {}, hotspotSwitch = { visible: true, enabled: true }, radio = { visible: true, enabled: true };
    const list = { visible: true, enabled: true }, root = {}, unavailableNotice = { firstStop: {} }, off = { visible: true };
    const release = { focusItem: off };
    for (const [name, expanded, prompting, showHotspot, wifi, networks, expected] of [
        ["Settings starts on Wi-Fi", true, false, false, radio, list, radio],
        ["the flyout starts on its list", false, false, false, radio, list, list],
        ["hidden Wi-Fi switch", true, false, false, { visible: false, enabled: true }, list, list],
        ["disabled Wi-Fi switch", true, false, false, { visible: true, enabled: false }, list, list],
        ["no switch or list", true, false, false, { visible: false, enabled: false }, { visible: false, enabled: true }, off],
        ["hotspot setup", true, false, true, radio, list, hotspotSwitch],
        ["the password prompt takes priority", true, true, true, radio, list, password]
    ]) assert.equal(initialFocus(prompting, showHotspot, expanded, password, hotspotSwitch, wifi, networks, root, false, unavailableNotice, release), expected, name);
    assert.equal(initialFocus(false, false, true, password, hotspotSwitch, radio, list, root, true, unavailableNotice, release), unavailableNotice.firstStop);
}
initialFocusSuite(body);
assert.throws(() => initialFocusSuite(body.replace("expanded && radio.visible && radio.enabled", "false")));
function routerSuite(logic) {
    const uuid = "f335780d-aa58-419e-89ac-2ec0bc473ed9";
    const devices = ["nmcli", "-t", "-f",
        "GENERAL.DEVICE,GENERAL.TYPE,GENERAL.STATE,GENERAL.CON-PATH,GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY,IP4.ROUTE,DHCP4.OPTION",
        "device", "show"];
    const profile = ["nmcli", "-t", "-f", "ipv4.never-default,ipv4.ignore-auto-routes", "connection", "show", "uuid", uuid];
    const allowed = "ipv4.never-default:no\nipv4.ignore-auto-routes:no\n";
    const modify = ["nmcli", "device", "modify", "wlan0", "+ipv4.routes", "0.0.0.0/0 10.110.0.1"];
    const restore = ["nmcli", "device", "reapply", "wlan0"];
    // The internal DHCP client prints option 121 as pairs, with option 3
    // still in the lease. The next hop need not be the advertised router.
    const hotel = [
        "GENERAL.DEVICE:wlan0", "GENERAL.TYPE:wifi", "GENERAL.STATE:100 (connected)",
        "GENERAL.CON-PATH:/org/freedesktop/NetworkManager/ActiveConnection/17", "GENERAL.CON-UUID:" + uuid,
        "IP4.ADDRESS[1]:10.110.0.73/24", "IP4.GATEWAY:",
        "IP4.ROUTE[1]:dst = 10.110.0.0/24, nh = 0.0.0.0, mt = 600",
        "IP4.ROUTE[2]:dst = 192.0.2.0/24, nh = 10.110.0.2, mt = 600",
        "DHCP4.OPTION[1]:expiry = 1798000000", "DHCP4.OPTION[2]:ip_address = 10.110.0.73",
        "DHCP4.OPTION[3]:rfc3442_classless_static_routes = 192.0.2.0/24 10.110.0.2 198.51.100.0/24 10.110.0.2",
        "DHCP4.OPTION[4]:routers = 10.110.0.1", "DHCP4.OPTION[5]:vendor_encapsulated_options = 01\\:02",
        "GENERAL.DEVICE:tun0", "GENERAL.TYPE:tun", "GENERAL.STATE:100 (connected)",
        "GENERAL.CON-PATH:/org/freedesktop/NetworkManager/ActiveConnection/18", "GENERAL.CON-UUID:72238f35-f325-4209-9620-8044f4085423",
        "IP4.ADDRESS[1]:192.0.2.3/32", "IP4.GATEWAY:", ""
    ].join("\n");
    const installed = hotel.replace("IP4.GATEWAY:", "IP4.GATEWAY:10.110.0.1")
        .replace("DHCP4.OPTION[1]:", "IP4.ROUTE[3]:dst = 0.0.0.0/0, nh = 10.110.0.1, mt = 600\nDHCP4.OPTION[1]:");
    const step = (request, text, code = 0, generation = 1) => logic.routerStep(request, code, text, generation);
    const argv = request => Array.from(request.argv);
    const discover = logic.routerRequest("wlan0", 1, null);
    assert.deepEqual(argv(discover), devices);
    for (const [name, reply] of [
        ["no router", hotel.replace("routers = 10.110.0.1", "requested_routers = 1")],
        ["no classless routes", hotel.replace("rfc3442_classless_static_routes", "requested_rfc3442_classless_static_routes")],
        ["already used", installed],
        ["default in the second pair", hotel.replace("198.51.100.0/24", "0.0.0.0/0")],
        ["incomplete pair", hotel.replace("198.51.100.0/24 10.110.0.2", "198.51.100.0/24")],
        ["invalid prefix", hotel.replace("198.51.100.0/24", "198.51.100.0/33")],
        ["no address", hotel.replace("IP4.ADDRESS[1]:10.110.0.73/24", "")],
        ["multiple addresses", hotel.replace("IP4.GATEWAY:", "IP4.ADDRESS[2]:10.110.0.74/24\nIP4.GATEWAY:")],
        ["unconnected", hotel.replace("100 (connected)", "30 (disconnected)")],
        ["absent activation", hotel.replace("ActiveConnection/17", "")],
        ["missing profile", hotel.replace(uuid, "")],
        ["incomplete device", hotel.replace("IP4.GATEWAY:", "")],
        ["duplicate option", hotel.replace("vendor_encapsulated_options = 01\\:02", "routers = 10.110.0.1")],
        ["other gateway", hotel + "IP4.GATEWAY:192.0.2.4\n"],
        ["tunnel default without gateway", hotel + "IP4.ROUTE[1]:dst = 0.0.0.0/0, nh = 0.0.0.0, mt = 50\n"],
        ["unknown route", hotel + "IP4.ROUTE[1]:unknown\n"],
        ["missing route", hotel.replace("IP4.ROUTE[2]", "IP4.ROUTE[3]")],
        ...["10.110.0.1 10.110.0.2", "10.110.0.0", "10.110.0.73", "10.110.0.255", "10.111.0.1", "10.110.0.01",
            "10.110.0.256", "10.110.0.1;other", "10.110.0.1/24"].map(value => [value, hotel.replace("routers = 10.110.0.1", "routers = " + value)])
    ]) assert.equal(step(discover, reply).phase, "none", name);
    const inspect = step(discover, hotel);
    assert.deepEqual(argv(inspect), profile);
    for (const reply of ["", allowed.replace("never-default:no", "never-default:yes"), allowed.replace("auto-routes:no", "auto-routes:yes")])
        assert.equal(step(inspect, reply).phase, "none");
    assert.equal(step(discover, hotel, 1).phase, "read-failed");
    assert.equal(step(inspect, allowed, 1).phase, "read-failed");
    assert.equal(step(discover, hotel, 0, 2).phase, "none");
    assert.equal(step(inspect, allowed, 0, 2).phase, "none");
    const offered = step(inspect, allowed);
    assert.equal(offered.phase, "offer");
    const confirm = logic.routerRequest("wlan0", 1, offered.lease);
    assert.deepEqual(argv(confirm), profile);
    assert.equal(step(confirm, allowed, 1).phase, "failed");
    assert.match(logic.routerProblem(step(confirm, allowed, 1)), /could not read.*profile/);
    assert.match(logic.routerProblem(step(discover, hotel, 1)), /could not read.*routes/);
    const recheck = step(confirm, allowed);
    for (const request of [confirm, recheck]) {
        const result = step(request, "", 0, 2);
        assert.equal(result.phase, "failed");
        assert.equal(result.reason, "invalidated");
        assert.match(logic.routerProblem(result), /could no longer confirm the router change/);
    }
    assert.deepEqual(argv(recheck), devices);
    const switched = hotel.replace("ActiveConnection/17", "ActiveConnection/19");
    const renewed = hotel.replace("1798000000", "1798003600");
    for (const reply of [switched, renewed, hotel.replaceAll("10.110.0.73", "10.110.0.74"), hotel.replace("routers = 10.110.0.1", "routers = 10.110.0.2"), installed])
        assert.equal(step(recheck, reply).phase, "failed");
    assert.equal(step(recheck, switched).reason, "changed");
    assert.equal(step(recheck, "").reason, "unconfirmed");
    assert.equal(step(confirm, "").reason, "unconfirmed");
    assert.equal(step(confirm, allowed.replace("never-default:no", "never-default:yes")).reason, "changed");
    const writing = step(recheck, hotel);
    assert.deepEqual(argv(writing), modify);
    const verify = step(writing, "");
    const restored = request => logic.routerProblem(step(request, "", 0));
    for (const request of [writing, verify]) {
        const rollback = step(request, "", 0, 2);
        assert.equal(rollback.reason, "invalidated");
        assert.match(restored(rollback), /could no longer confirm.*reapplied/);
        assert.match(logic.routerProblem(step(rollback, "", 1)), /could no longer confirm.*could not reapply.*Reconnect/);
    }
    assert.match(restored(step(writing, "", 1)), /could not apply.*reapplied/);
    assert.match(restored(step(verify, installed, 1)), /could not verify.*reapplied/);
    assert.match(logic.routerProblem(step(step(verify, hotel), "", 1)), /could not verify.*could not reapply.*Reconnect/);
    assert.deepEqual(argv(verify), devices);
    assert.equal(step(verify, installed).phase, "applied");
    for (const change of [
        step(writing, "", 1), step(writing, "", 0, 2), step(verify, installed, 1), step(verify, installed, 0, 2), step(verify, hotel),
        step(verify, installed.replace("ActiveConnection/17", "ActiveConnection/19")),
        step(verify, installed.replace("1798000000", "1798003600")), step(verify, installed.replace("nh = 10.110.0.1", "nh = 10.110.0.2"))
    ]) {
        assert.deepEqual(argv(change), restore);
        assert.equal(step(change, "", 0, 2).phase, "failed");
        assert.equal(step(change, "", 1).phase, "restore-failed");
    }
}
function detailsSuite(logic) {
    const plain = value => JSON.parse(JSON.stringify(value));
    // Every field `nmcli -t device show` prints for a joined Wi-Fi device,
    // out of drawn order, with an empty one and one no view may draw.
    assert.deepEqual(plain(logic.details(["GENERAL.DEVICE:wlan0", "GENERAL.TYPE:wifi", "IP6.DNS[1]:2001\\:db8\\:\\:53",
        "IP6.GATEWAY:fe80\\:\\:1", "IP6.ADDRESS[1]:fe80\\:\\:2/64", "IP4.DNS[1]:192.0.2.1", "IP4.DNS[2]:192.0.2.53", "IP4.GATEWAY:192.0.2.1",
        "IP4.ADDRESS[1]:192.0.2.2/24", "GENERAL.HWADDR:02\\:00\\:5E\\:00\\:53\\:01", "GENERAL.STATE:100 (connected)",
        "GENERAL.CONNECTION:Office", "WIFI.PSK:no"].join("\n"))), [
        { label: "Hardware address", value: "02:00:5E:00:53:01" }, { label: "IPv4 address", value: "192.0.2.2/24" },
        { label: "IPv4 gateway", value: "192.0.2.1" }, { label: "IPv4 DNS servers", value: "192.0.2.1\n192.0.2.53" },
        { label: "IPv6 address", value: "fe80::2/64" }, { label: "IPv6 gateway", value: "fe80::1" }, { label: "IPv6 DNS servers", value: "2001:db8::53" }
    ]);
    assert.deepEqual(plain(logic.details("IP4.ADDRESS[1]:192.0.2.2/24\nIP4.GATEWAY:\nIP6.GATEWAY:")), [{ label: "IPv4 address", value: "192.0.2.2/24" }]);
    // Each step is a request, a link the shell reads, the next read or its
    // answer; the rows a joined Office shows follow it.
    const office = [["wlan0", ["Office"]], ["eth0", []]], cafe = [["wlan0", ["Cafe"]], ["eth0", []]], none = [["wlan0", null], ["eth0", []]];
    const rows = value => [{ label: "IPv4 address", value }];
    const row = { name: "Office", interface: "wlan0", security: "Wpa2Psk", strength: 57, known: true, connected: true, changing: false };
    const facts = (book, over) => plain(logic.networkFacts(Object.assign({}, row, over), book.readings.wlan0 || null));
    const shown = book => facts(book).slice(3).map(fact => fact.value);
    const ask = (links, name) => book => logic.askDetails(book, links, name);
    const start = links => book => logic.startDetails(book, links);
    const answer = value => book => logic.answerDetails(book, value === null ? null : rows(value));
    const relink = links => book => logic.relinkDetails(book, links);
    for (const [name, steps, state, addresses] of [
        ["a read answers its own link", [ask(office, "wlan0"), start(office), answer("a")], "ready", ["a"]],
        ["a request during another device's read waits its turn",
            [ask(office, "eth0"), start(office), ask(office, "wlan0"), start(office), answer("eth"), start(office), answer("a")], "ready", ["a"]],
        ["a repeated request keeps the addresses it already has",
            [ask(office, "wlan0"), start(office), answer("a"), ask(office, "wlan0"), start(office)], "loading", ["a"]],
        ["a failed read keeps no address", [ask(office, "wlan0"), start(office), answer("a"), ask(office, "wlan0"), start(office), answer(null)], "failed", []],
        ["a disconnect drops the addresses", [ask(office, "wlan0"), start(office), answer("a"), relink(none)], undefined, []],
        ["another device's change keeps the addresses",
            [ask(office, "wlan0"), start(office), answer("a"), relink([["wlan0", ["Office"]], ["eth0", null]])], "ready", ["a"]],
        ["an answer from the network before is not shown",
            [ask(cafe, "wlan0"), start(cafe), relink(office), ask(office, "wlan0"), answer("old")], "loading", []],
        ["an answer from an earlier connection to the same network is not shown",
            [ask(office, "wlan0"), start(office), relink(none), relink(office), ask(office, "wlan0"), answer("old")], "loading", []],
        ["the current connection is read after a stale answer",
            [ask(office, "wlan0"), start(office), relink(none), relink(office), ask(office, "wlan0"), answer("old"), start(office), answer("new")], "ready", ["new"]],
        ["the other network's addresses stay off this row", [ask(cafe, "wlan0"), start(cafe), answer("cafe")], "ready", []]
    ]) {
        const book = steps.reduce((at, step) => step(at), logic.NO_DETAILS);
        assert.equal((book.readings.wlan0 || {}).state, state, name);
        assert.deepEqual(shown(book), addresses, name);
    }
    // An open device's details, then an open network's, without a device.
    const listed = { wifiInterface: "wlan0", ethernet: [{ name: "eth0" }] }, gone = { wifiInterface: "wlan0", ethernet: [] };
    for (const [name, network, tool, device, open, want] of [
        ["a listed device is read", listed, true, "eth0", null, { kind: "device", device: "eth0" }],
        ["a device that left is not", gone, true, "eth0", null, { kind: "none", device: "" }],
        ["a connected network's device is read", listed, true, "", row, { kind: "device", device: "wlan0" }],
        ["a network that is not connected has none", listed, false, "", Object.assign({}, row, { connected: false }), { kind: "none", device: "" }],
        ["a missing tool is said for a connected network", listed, false, "", row, { kind: "missing-tool", device: "" }],
        ["closed details read none", listed, true, "", null, { kind: "none", device: "" }]
    ]) assert.deepEqual(plain(logic.addressSource(network, tool, device, open)), want, name);
    const read = [ask(office, "wlan0"), start(office), answer("a")].reduce((at, step) => step(at), logic.NO_DETAILS);
    for (const [over, status] of [[{}, "Connected"], [{ connected: false }, "Saved"], [{ connected: false, known: false }, "Not connected"],
        [{ connected: false, changing: true }, "Connecting…"]]) {
        const want = [{ label: "Status", value: status }, { label: "Security", value: "WPA2" }, { label: "Signal strength", value: "57%" }];
        assert.deepEqual(facts(read, over), over.connected === false ? want : want.concat(rows("a")));
    }
}
function suite(logic) {
    // This exercises the shared endpoint itself. QML smoke owns proof that
    // the real service Process outlives the form during UUID cleanup.
    const calls = [];
    const owner = {
        startJoin: (...args) => { calls.push(args); return "ok"; },
        cancelJoin: id => calls.push(id),
        startHotspot: (...args) => { calls.push(args); return "ok"; },
        cancelHotspotInput: id => calls.push(id)
    };
    const request = { owner: "form", interface: "wlan0", name: "Hidden" };
    const feed = () => {};
    const done = () => {};
    assert.equal(logic.submitJoin(request, feed, done), "unavailable");
    logic.attachService(owner);
    assert.equal(logic.submitJoin(request, feed, done), "ok");
    assert.equal(calls[0][0], request);
    assert.equal(calls[0][1], feed);
    assert.equal(calls[0][2], done);
    logic.closeJoin("form");
    assert.equal(calls[1], "form");
    logic.releaseService({});
    assert.equal(logic.submitJoin(request, feed, done), "ok");
    assert.equal(logic.submitHotspot("configure", "form", feed), "ok");
    assert.deepEqual(calls[3], ["configure", "form", feed]);
    logic.closeHotspot("form");
    assert.equal(calls[4], "form");
    logic.releaseService(owner);
    assert.equal(logic.submitJoin(request, feed, done), "unavailable");
    assert.equal(logic.submitHotspot("start", "panel", null), "unavailable");
    const reply = fields => JSON.stringify(Object.assign({ state: "inactive", saved: true, written: false, version: 3, name: "Travel", device: "" }, fields));
    const hotspot = logic.hotspotReply(reply({ password: "dummy" }));
    assert.equal(JSON.stringify(hotspot), '{"state":"inactive","saved":true,"written":false,"version":3,"name":"Travel","device":"","reason":""}');
    for (const bad of [{ saved: 1 }, { device: "../wlan0" }, { written: "yes" }, { version: -1 }, { version: 1.5 }]) {
        assert.equal(logic.hotspotReply(reply(Object.assign({ state: "active" }, bad))).state, "unknown", JSON.stringify(bad));
    }
    // The occupied device follows NetworkManager's live activation alone, and
    // any completed read resolves the hold on the station's client controls.
    // Before that read the connected link stays published for the bar.
    const cold = { resolved: false, device: "" };
    assert.equal(JSON.stringify(logic.hotspotRadio(cold, "wlan0", false)), '{"owned":false,"held":true}');
    assert.equal(JSON.stringify(logic.hotspotRadio(cold, "wlan0", true)), '{"owned":true,"held":true}');
    for (const [state, device, previous, owned] of [["active", "wlan0", cold, true], ["connecting", "wlan0", cold, true],
        ["stopping", "wlan0", cold, true], ["active", "vgs-ap0", cold, false], ["inactive", "", { resolved: true, device: "wlan0" }, false],
        ["unknown", "", { resolved: true, device: "wlan0" }, true], ["unknown", "", cold, false]]) {
        const ownership = logic.hotspotOwnership(previous, { state, device });
        assert.equal(JSON.stringify(logic.hotspotRadio(ownership, "wlan0", false)), JSON.stringify({ owned, held: owned }), state + " " + JSON.stringify(previous));
    }
    assert.equal(JSON.stringify(logic.hotspotRadio(logic.hotspotOwnership(cold, logic.hotspotReply("")), "wlan0", false)), '{"owned":false,"held":false}');
    const stale = logic.hotspotStale(logic.hotspotReply(reply({ state: "active", device: "wlan0" })));
    const viewOf = (reading, problem = "") => logic.hotspotView(reading, { state: "ready", reason: "configured" }, "", true, true, true, problem, [], false);
    const foreign = logic.hotspotReply(reply({ state: "unknown", saved: false, reason: "foreign-profile", name: "" }));
    const blocked = viewOf(foreign);
    assert.match(blocked.disabledReason, /profile.*name.*settings.*account.*Check.*NetworkManager/i);
    assert.doesNotMatch(blocked.disabledReason, /forget|delete|remove/i);
    assert.equal(blocked.setup, false);
    assert.equal(blocked.saved, false);
    const notice = body.match(/readonly property string hotspotNotice: (.*\n.*)/)[1];
    const joined = new Function("hotspot", "expanded", "canToggleHotspot", "return " + notice);
    assert.equal(joined(viewOf(foreign, blocked.disabledReason), true, false), blocked.disabledReason);
    assert.equal(joined(viewOf(foreign, blocked.disabledReason), false, false), blocked.disabledReason);
    for (const kind of ["configure", "start", "stop"]) {
        const refused = logic.hotspotFailure(kind, "foreign-profile", false);
        assert.equal(refused, blocked.disabledReason);
        assert.equal(viewOf(foreign, refused).problem, refused);
    }
    for (const [kind, reason, expected] of [
        ["start", "activation-failed", /start.*why.*try again/i],
        ["start", "activation-refused", /refused.*start.*check.*try again/i],
        ["start", "channel-unavailable", /channel.*disconnect.*try again/i],
        ["start", "device-unavailable", /card.*check.*try again/i],
        ["start", "permission-denied", /denied.*Check.*permission/i],
        ["configure", "profile-write-failed", /save.*why.*check/i],
        ["stop", "stop-failed", /stop.*check.*try again/i],
        ["stop", "timeout", /stop.*time.*check/i],
        ["start", "timeout", /start.*time.*check/i],
        ["stop", "unreadable", /could not confirm.*stop.*check/i],
        ["start", "unavailable", /could not confirm.*start.*check/i],
        ["stop", "unexpected", /stop.*why.*check/i],
        ["start", "unexpected", /start.*why.*check/i]
    ]) assert.match(logic.hotspotFailure(kind, reason, false), expected, reason);
    for (const reason of ["activation-refused", "activation-failed", "radio-changed", "timeout", "no-reply", "permission-denied", "networkmanager-unreadable"]) {
        assert.match(logic.hotspotFailure("configure", reason, true), /name and password are saved/, reason);
        assert.doesNotMatch(logic.hotspotFailure("configure", reason, false), /name and password are saved/, reason);
    }
    for (const kind of ["start", "stop"]) {
        const lost = logic.hotspotFailure(kind, "no-reply", false);
        assert.match(lost, /did not answer.*checking.*wait/i);
        assert.doesNotMatch(lost, /refused|did not start|did not stop/i);
    }
    assert.match(viewOf(logic.hotspotReply("")).disabledReason, /could not read.*checking/i);
    assert.match(viewOf(logic.hotspotReply(reply({ state: "unknown", reason: "permission-denied" }))).disabledReason, /denied.*Check.*permission/i);
    for (const [reason, pattern] of [
        ["busy", /system change.*wait/i], ["refused: tui=core/system reason=busy-other", /wait/i],
        ["launcher-failed", /setup window.*try again/i], ["launcher-missing", /xdg-terminal-exec/],
        ["refused: tui=core/system reason=launcher-missing", /xdg-terminal-exec/],
        ["refused: system=action reason=unreported", /Reopen Network/],
        ["vanished", /could not confirm.*check/i], ["", /did not finish.*why.*check/i]
    ]) assert.match(logic.hotspotSetupProblem(reason), pattern, reason);
    const setup = { Logic: logic, hotspotFeed: null, finishHotspot(message) { setup.message = message; } };
    setup.root = setup;
    vm.runInNewContext(service.match(/    function prepareHotspot\([^]*?\n    \}/)[0], setup);
    for (const [reply, end, pattern] of [
        ["busy", null, /wait/i],
        ["ok", { code: null, reason: "vanished" }, /could not confirm/],
        ["ok", { code: 1, reason: null }, /could not tell why/],
        ["refused: tui=core/system reason=launcher-missing", null, /xdg-terminal-exec/]
    ]) {
        setup.shell = { status: { act(key, first, second, done) { if (end) done(end); return reply; }, isOk: value => value === "ok" } };
        setup.message = "";
        setup.prepareHotspot({ kind: "start" });
        assert.match(setup.message, pattern, reply);
    }
    assert.deepEqual([stale.state, stale.saved, stale.name, stale.device], ["unknown", true, "Travel", ""]);
    assert.notEqual(logic.hotspotView(stale, { state: "ready", reason: "configured" }, "", true, true, true, "", [], false).disabledReason, "");
    // A profile NetworkManager found no password for counts as unsaved, so
    // the flyout opens Settings and Settings asks for the password.
    const missing = logic.hotspotView(hotspot, { state: "ready", reason: "configured" }, "", true, true, true, "", [], true);
    assert.equal(missing.saved, false);
    assert.equal(logic.hotspotInput("Travel", "", missing), "");
    assert.equal(logic.hotspotInput("Travel", "", hotspot), "start");
    assert.equal(logic.hotspotInput("Other", "", hotspot), "");
    assert.equal(logic.hotspotInput("Other", "abcdefgh", hotspot), "configure");
    assert.equal(logic.hotspotInput("Other", "abcdefg", hotspot), "");
    assert.equal(logic.hotspotInput("Other", "ábcdefgh", hotspot), "");
    assert.equal(logic.hotspotInput("Other", "a".repeat(64), hotspot), "");
    assert.equal(logic.hotspotNameValid("é".repeat(16)), true);
    assert.equal(logic.hotspotNameValid("é".repeat(17)), false);
    assert.equal(logic.hotspotNameValid("a\ud800"), false);
    assert.equal(logic.hotspotNameValid("a\n"), false);
    const singleRadio = { state: "ready", reason: "single-radio" };
    for (const [linked, warning] of [[true, "Starting the hotspot will disconnect Wi-Fi."], [false, ""]]) {
        const view = logic.hotspotView(hotspot, singleRadio, "", true, true, linked, "", [], false);
        assert.equal(view.warning, warning);
        assert.equal(view.disabledReason, "");
    }
    // Each refusal the setup probe reports names its own cause in both views.
    // A confirmed refusal also shows while the flyout checkbox opens Settings.
    const fallback = logic.hotspotView(hotspot, { state: "denied", reason: "unmapped" }, "", true, true, true, "", [], false).disabledReason;
    for (const [state, reason, confirmed] of [["denied", "single-radio-firewall", true], ["denied", "firewalld-active", true],
        ["unknown", "firewall-unreadable", false], ["unknown", "radio-unreadable", false]]) {
        const view = logic.hotspotView(Object.assign({}, hotspot, { saved: false }), { state, reason }, "", true, true, true, "", [], false);
        assert.ok(view.disabledReason !== "" && view.disabledReason !== fallback, reason);
        assert.equal(view.refused, confirmed, reason);
    }
    const tools = logic.hotspotView(hotspot, { state: "ready", reason: "configured" }, "", true, true, true, "", ["dnsmasq"], false);
    assert.deepEqual(tools.tools, ["dnsmasq"]);
    assert.notEqual(tools.disabledReason, "");
    for (const [security, supported] of [["WpaEap", true], ["Wpa2Eap", true], ["Wpa3SuiteB192", false], ["Wpa2Psk", false], ["Unknown", false]]) assert.equal(logic.supportsEnterprise(security), supported);
    assert.equal(logic.enumName(7, { NoSecrets: 7, WifiAuthTimeout: 8 }), "NoSecrets");
    assert.equal(logic.enumName(99, { NoSecrets: 7 }), "Unknown");
    // Share accepts just the helper's one complete refusal record. A
    // malformed record or a crash must never echo data onto the page.
    const unknown = logic.shareFailure(-1, "");
    assert.match(unknown, /could not tell why/);
    const messages = new Set();
    for (const reason of ["device-unreadable", "list-unreadable", "profile-unreadable", "profile-missing",
        "password-unavailable", "encoder-failed", "invalid-matrix", "unsupported-security"]) {
        const record = "network-share: refused: " + reason + "\n";
        const message = logic.shareFailure(1, record);
        assert.notEqual(message, unknown, reason);
        messages.add(message);
        assert.equal(logic.shareFailure(0, record), unknown);
        assert.equal(logic.shareFailure(1, record + "private-data"), unknown);
        assert.equal(logic.shareFailure(1, record + record), unknown);
    }
    assert.equal(messages.size, 8);
    for (const text of ["", "private-data", "network-share: refused: unknown\n", "network-share: refused: __proto__\n"]) {
        assert.equal(logic.shareFailure(1, text), unknown);
    }
    for (const [row, want] of [[null, false], [{ known: false, security: "Wpa2Psk" }, false], [{ known: true, security: "Wpa2Eap" }, false], [{ known: true, security: "Unknown" }, false], ...["Open", "Owe", "StaticWep", "WpaPsk", "Wpa2Psk", "Sae"].map(security => [{ known: true, security }, true])]) assert.equal(logic.shareable(row), want);
    for (const [kind, connected, known, changing, observed, want] of [
        ["connect", true, true, false, true, "complete"], ["psk", true, true, false, true, "complete"],
        ["connect", false, true, true, true, "pending"], ["connect", false, true, false, false, "pending"],
        ["connect", false, true, false, true, "terminal"], ["psk", false, true, false, true, "terminal"],
        ["disconnect", false, true, false, true, "complete"], ["disconnect", true, true, false, false, "pending"],
        ["forget", false, false, false, false, "complete"], ["forget", false, true, false, false, "pending"]
    ]) assert.equal(logic.operationResult(kind, connected, known, changing, observed), want);
    for (const [raw, want] of [[0, 0], [0.82, 82], [1, 100], [-1, 0], [2, 100], [NaN, 0], [undefined, 0]]) assert.equal(logic.strength(raw), want);
    for (const [percent, want] of [
        [0, "wifi-zero"], [10, "wifi-zero"], [24, "wifi-zero"], [25, "wifi-low"], [37, "wifi-low"], [49, "wifi-low"],
        [50, "wifi-high"], [62, "wifi-high"], [74, "wifi-high"], [75, "wifi"], [82, "wifi"], [100, "wifi"]
    ]) assert.equal(logic.wifiIcon(percent), want, "wifiIcon(" + percent + ")");
    const rows = [
        { key: "z", name: "Z", connected: false, known: false, strength: 90 },
        { key: "saved", name: "Saved", connected: false, known: true, strength: 10 },
        { key: "active", name: "Active", connected: true, known: true, strength: 5 },
        { key: "a", name: "A", connected: false, known: false, strength: 90 }
    ];
    assert.deepEqual(Array.from(logic.ordered(rows), row => row.key), ["active", "saved", "a", "z"]);
    assert.equal(rows[0].key, "z");
    for (const [security, label] of Object.entries({ Wpa3SuiteB192: "WPA3 Enterprise", Sae: "WPA3", Wpa2Eap: "WPA2 Enterprise", Wpa2Psk: "WPA2", WpaEap: "WPA Enterprise", WpaPsk: "WPA", StaticWep: "WEP", DynamicWep: "WEP Enterprise", Leap: "LEAP", Owe: "Open, but encrypted", Open: "Open", Unknown: "Unknown security" })) assert.equal(logic.securityLabel(security), label);
    for (const [reason, security, known, want] of [
        ["NoSecrets", "Wpa2Psk", false, true], ["NoSecrets", "Wpa2Psk", true, true],
        ["WifiAuthTimeout", "Sae", true, true], ["WifiClientFailed", "WpaPsk", true, true],
        ["WifiAuthTimeout", "Wpa2Psk", false, false], ["WifiNetworkLost", "Wpa2Psk", true, false],
        ["WifiClientDisconnected", "Wpa2Psk", true, false], ["NoSecrets", "Wpa2Eap", true, false],
        ["NoSecrets", "StaticWep", false, false], ["Unknown", "Open", true, false]
    ]) assert.equal(logic.shouldReprompt(reason, security, known), want);
    for (const [text, code, want] of [
        ["LoadState=not-found\nActiveState=inactive", 0, "absent"],
        ["LoadState=loaded\nActiveState=inactive", 0, "stopped"],
        ["LoadState=loaded\nActiveState=active", 0, "running"],
        ["LoadState=loaded\nActiveState=failed", 0, "stopped"],
        ["LoadState=loaded\nActiveState=future", 0, "unavailable"],
        ["", 0, "unavailable"], ["LoadState=not-found", 1, "unavailable"]
    ]) assert.equal(logic.serviceProbe(text, code), want);
    for (const [text, code, want] of [
        ["org.freedesktop.NetworkManager.network-control:yes", 0, "allowed"],
        ["org.freedesktop.NetworkManager.network-control:no", 0, "denied"],
        ["org.freedesktop.NetworkManager.network-control:auth", 0, "auth"],
        ["org.freedesktop.NetworkManager.network-control:yes", 1, "unavailable"], ["", 0, "unavailable"]
    ]) assert.equal(logic.permission(text, code), want);
    for (const [service, backend, managed, access, connected, connectivity, checks, wifi, hasWifi, want] of [
        ["absent", false, true, "unavailable", false, "Unknown", false, false, false, "absent"],
        ["stopped", true, true, "allowed", false, "Full", true, true, true, "stopped"],
        ["running", true, false, "allowed", false, "Full", true, true, true, "unmanaged"],
        ["running", true, true, "denied", false, "Full", true, true, true, "denied"],
        ["running", true, true, "auth", false, "Full", true, true, true, "auth"],
        ["running", true, true, "allowed", true, "Limited", true, true, true, "limited"],
        ["running", true, true, "allowed", true, "Limited", false, true, true, "connected"],
        ["running", true, true, "allowed", true, "Portal", true, true, true, "portal"],
        ["unavailable", false, true, "unavailable", false, "Unknown", false, false, false, "unavailable"],
        ["unavailable", true, true, "allowed", false, "Unknown", false, true, true, "unavailable"],
        ["running", true, true, "allowed", false, "Full", true, false, true, "radio-off"],
        ["running", true, true, "allowed", false, "Full", true, true, true, "offline"],
        ["running", true, true, "unavailable", false, "Unknown", false, true, true, "offline"],
        ["running", true, true, "unavailable", true, "Full", true, true, true, "connected"]
    ]) assert.equal(logic.state(service, backend, managed, access, connected, connectivity, checks, wifi, hasWifi), want);
    const states = ["absent", "stopped", "unmanaged", "denied", "auth", "limited", "portal", "connected", "radio-off", "offline", "unavailable"];
    assert.equal(new Set(states.map(s => logic.stateText(s))).size, states.length);
    for (const s of ["absent", "stopped", "unmanaged", "denied", "auth", "unavailable"]) assert.equal(logic.writable(s), false);
    for (const s of ["connected", "offline", "radio-off", "limited", "portal"]) assert.equal(logic.writable(s), true);
    for (const [managed, connected, link, want] of [
        [false, true, true, "unmanaged"], [false, false, false, "unmanaged"],
        [true, true, true, "connected"], [true, false, true, "disconnected"], [true, false, false, "no-cable"]
    ]) assert.equal(logic.ethernetState(managed, connected, link), want);
    const wired = ["connected", "disconnected", "no-cable", "unmanaged"];
    assert.equal(new Set(wired.map(s => logic.ethernetText(s))).size, wired.length);
    assert.deepEqual(Array.from(logic.ethernetOrdered([
        { name: "enp11s0", state: "no-cable" }, { name: "enp9s0", state: "disconnected" }, { name: "enp12s0", state: "connected" }
    ]), row => row.name), ["enp12s0", "enp11s0", "enp9s0"]);
    const ethernet = [{ name: "enp11s0", state: "no-cable" }, { name: "enp10s0", state: "connected" }];
    const wifi = [{ name: "Cafe", connected: false }, { name: "Home", connected: true }];
    assert.match(logic.summary({ state: "connected", wifi: [], ethernet }), /enp10s0/);
    assert.doesNotMatch(logic.summary({ state: "connected", wifi: [], ethernet }), /enp11s0/);
    assert.match(logic.summary({ state: "connected", wifi, ethernet }), /Home/);
    assert.equal(logic.summary({ state: "offline", wifi: [], ethernet: [{ name: "enp11s0", state: "no-cable" }] }), logic.stateText("offline"));
    assert.equal(logic.summary({ state: "limited", wifi, ethernet }), logic.stateText("limited"));
    for (const [reply, want] of [
        ["ok", /^$/], ["busy", /^Wait until the current network change is finished\.$/], ["refused: network=absent", /no longer available/],
        ["refused: network=unmanaged", /does not manage.*Check.*device settings/], ["refused: network=denied", /denied.*Check.*access/],
        ["refused: network=auth", /authorization.*Check.*access/], ["refused: device=absent", /device/],
        ["refused: device=unavailable", /Wi-Fi/], ["refused: action=unknown", /action/],
        ["refused: portal=unavailable", /sign-in/], ["refused: router=unavailable", /router/],
        ["unavailable", /service/], ["private-data", /could not tell why/]
    ]) {
        const message = logic.actionProblem(reply);
        assert.match(message, want);
        assert.doesNotMatch(message, /private-data/);
    }
    assert.equal(logic.actionProblem("refused: network=absent", "absent"), logic.stateText("absent"));
    assert.match(logic.joinProblem({ kind: "refused", phase: "create" }), /denied.*save/);
    assert.match(logic.joinProblem({ kind: "failed", phase: "create" }), /save.*could not tell why/);
    assert.match(logic.joinProblem({ kind: "timeout", phase: "activate", cleanup: "failed" }), /in time.*may still be saved/);
    assert.match(logic.joinProblem({ kind: "refused", phase: "activate", cleanup: "failed" }), /denied.*connect.*may still be saved/);
    assert.match(logic.joinProblem({ kind: "invalid", phase: "input" }), /check.*fields/i);
    assert.match(logic.joinProblem({ kind: "start-failed" }), /start/);
    assert.equal(logic.joinProblem({ kind: "canceled" }), "");
    assert.equal(logic.joinProblem({ kind: "ok" }), "");
    assert.doesNotMatch(logic.joinProblem({ kind: "private-data" }), /private-data/);
    assert.match(logic.promptReason("WifiAuthTimeout"), /in time/);
    assert.match(logic.promptReason("WifiClientFailed"), /Wi-Fi.*failed/);
    detailsSuite(logic);
    routerSuite(logic);
}
suite(load(file, commons));
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "network-logic-"));
try {
    const source = fs.readFileSync(file, "utf8");
    for (const [name, needle, replacement] of [
        ["network service endpoint release", 'if (networkService === owner) networkService = null;', 'networkService = owner;'],
        ["hotspot password minimum", '{8,63}', '{7,63}'],
        ["single-radio warning before dropping the station", 'inactive && stationConnected && mode === "single-radio"', 'false'],
        ["enterprise security routing", 'return security === "WpaEap" || security === "Wpa2Eap";', 'return false;'],
        ["strength uses the upstream share", " * 100)", ")"],
        ["the full Wi-Fi glyph starts at 75", "percent >= 75", "percent >= 76"],
        ["the two-arc Wi-Fi glyph starts at 50", "percent >= 50", "percent >= 51"],
        ["the one-arc Wi-Fi glyph starts at 25", "percent >= 25", "percent > 25"],
        ["connected ordering", "Number(b.connected) - Number(a.connected)", "0"],
        ["security label", 'Wpa2Psk: "WPA2"', 'Wpa2Psk: "Open"'],
        ["saved credential reprompt", '(known && (reason === "WifiAuthTimeout" || reason === "WifiClientFailed"))', 'false'],
        ["stopped state", 'return "stopped";', 'return "absent";'],
        ["denied access", 'if (!canCheckAccess(access)) return access;', 'if (!canCheckAccess(access)) return "offline";'],
        ["limited connectivity", 'return "limited";', 'return "connected";'],
        ["permission refusal", 'if (value === "no") return "denied";', 'if (value === "no") return "allowed";'],
        ["authorization required", 'if (value === "auth") return "auth";', 'if (value === "auth") return "allowed";'],
        ["operation recovery", 'return "terminal";', 'return "pending";'],
        ["share requires a saved profile", '!!row.known && (supportsPsk', 'true && (supportsPsk'],
        ["details fields under their own labels", 'entry.field.test(columns[0])', 'true'],
        ["a changed Wi-Fi activation is taken back", 'after && after.identity === lease.identity', 'after'],
        ["a request during another read waits", 'book.queue.concat([name])', 'book.running === null ? book.queue.concat([name]) : book.queue'],
        ["an earlier connection's answer is dropped", '{ name: run.name, link: "" } : run', 'run : run'],
        ["a changed link drops its addresses", '.filter(name => book.readings[name].link === linkOf(links, name))', ''],
        ["addresses only for the network they were read on", 'row.connected && reading.link === JSON.stringify([row.interface, [row.name]])', 'row.connected'],
        ["a wired device without a link has no cable", 'return link ? "disconnected" : "no-cable";', 'return "disconnected";'],
        ["connected wired devices first", 'Number(b.state === "connected") - Number(a.state === "connected")', '0'],
        ["the summary names the connected wired device", 'row => row.state === "connected");', 'row => true);']
    ]) {
        assert.equal(source.split(needle).length - 1, 1, name + " mutation must match once");
        const mutant = path.join(scratch, "NetworkLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, replacement));
        assert.throws(() => suite(load(mutant, commons)), undefined, "control: " + name);
        console.log("network-logic: control=" + name + " red");
    }
} finally { fs.rmSync(scratch, { recursive: true, force: true }); }
console.log("network-logic: passed");
