#!/usr/bin/env node
// Table-driven checks for vgs.power's pure decisions, PowerLogic.js:
// battery presence, battery and profile views, icon bands, time text,
// the profile view read from the daemon's reply, source-change profile
// choice, the setting a bar pick remembers, low-battery latches and the
// notice each latch sends, the logind resume signal line, and Wake on
// LAN's flag values, wired connection list and write rule; the power
// menu's availability reads, their replies and offers, and its 2000 ms
// confirmation hold over injected time; the battery's health, the hours of
// its charge history and what the last sleep on battery used.
// Controls edit one rule at a time in an exclusively owned temporary copy
// and require this suite to fail on each copy.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.power", "PowerLogic.js");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message);

function device(overrides) {
    return Object.assign({
        isPresent: true,
        isLaptopBattery: true,
        percentage: 0.51,
        state: 2,
        timeToEmpty: 5400,
        timeToFull: 0
    }, overrides || {});
}

function verify(logic) {
    assert.match(logic.chargeProblemText("read"), /charge limit.*out of date.*battery/i);
    assert.match(logic.chargeProblemText("write"), /charge limit.*switch.*again/i);
    assert.match(logic.profileProblem("refused: profile=unavailable"), /profiles.*check/i);
    assert.match(logic.profileProblem("refused: profile=performance reason=unavailable"), /another profile/i);
    assert.equal(logic.profileProblem("balanced"), "");
    assert.match(logic.setupProblem("refused: notices=full limit=4", "power profiles"), /close.*notice/i);
    assert.match(logic.setupProblem("refused: tui=core\/system reason=busy-other", "disk sleep"), /finish.*window/i);
    assert.match(logic.setupProblem("error: private", "disk sleep"), /disk sleep.*why.*try again/i);
    assert.equal(logic.setupProblem("satisfied", "power profiles"), "");
    assert.equal(logic.setupProblem("ok", "disk sleep"), "");
    assert.match(logic.sleepProblemText("unavailable", ["suspend"]), /Sleep mode.*another/i);
    assert.match(logic.sleepProblemText("unavailable", []), /power menu.*check/i);
    assert.match(logic.sleepProblemText("failed", []), /could not sleep.*why.*try again/i);
    const batteryPath = "/org/freedesktop/UPower/devices/battery_BAT0";
    same(logic.chargeDevicePaths("([objectpath '/org/freedesktop/UPower/devices/DisplayDevice', '/org/freedesktop/UPower/devices/mouse', '" + batteryPath + "'],)"),
        ["/org/freedesktop/UPower/devices/mouse", batteryPath], "charge discovery excludes the display composite");
    same(logic.chargeDevicePaths("(@ao [],)"), [], "charge discovery accepts no devices");
    for (const [error, absent] of [
        ["GDBus.Error:org.freedesktop.DBus.Error.ServiceUnknown: no service", true],
        ["GDBus.Error:org.freedesktop.DBus.Error.NameHasNoOwner: no owner", true],
        ["GDBus.Error:org.freedesktop.DBus.Error.AccessDenied: denied", false],
        ["GDBus.Error:org.freedesktop.UPower.Device.GeneralError: driver failed", false],
        ["", false]
    ]) assert.equal(logic.chargeServiceAbsent(error), absent, "optional UPower absence differs from an unread device");
    for (const [line, wanted] of [
        ["/org/freedesktop/UPower: org.freedesktop.UPower.DeviceAdded (objectpath '" + batteryPath + "',)", true],
        ["/org/freedesktop/UPower: org.freedesktop.UPower.DeviceRemoved (objectpath '" + batteryPath + "',)", true],
        [batteryPath + ": org.freedesktop.DBus.Properties.PropertiesChanged ('org.freedesktop.UPower.Device', {}, [])", true],
        ["The name org.freedesktop.UPower is owned by :1.10", true],
        ["The name org.freedesktop.UPower does not have an owner", true],
        ["/org/freedesktop/UPower: org.freedesktop.DBus.Mock.MethodCalled ('EnumerateDevices', [])", false],
        ["Monitoring signals from all objects owned by org.freedesktop.UPower", false],
        ["", false]
    ]) assert.equal(logic.chargeSignal(line), wanted, "charge monitor reacts only to source changes");
    const threshold = (changes = {}) => {
        const fields = Object.assign({ Type: "uint32 2", PowerSupply: "true", IsPresent: "true",
            ChargeThresholdSupported: "true", ChargeThresholdEnabled: "false", ChargeEndThreshold: "uint32 80" }, changes);
        return "({" + Object.entries(fields).map(([key, value]) => "'" + key + "': <" + value + ">").join(", ") + "},)";
    };
    for (const [label, fields, expected] of [
        ["supported off", {}, { path: batteryPath, enabled: false, end: 80 }],
        ["supported on", { ChargeThresholdEnabled: "true" }, { path: batteryPath, enabled: true, end: 80 }],
        ["unsupported", { ChargeThresholdSupported: "false" }, null],
        ["HID battery", { PowerSupply: "false" }, null],
        ["HID name cannot supply battery properties", { PowerSupply: "false", Model: '"\'PowerSupply\': <true>"' }, null],
        ["line power", { Type: "uint32 1" }, null],
        ["no battery", { IsPresent: "false" }, null],
        ["unread enabled", { ChargeThresholdEnabled: "" }, null],
        ["firmware limit", { ChargeEndThreshold: "uint32 0" }, { path: batteryPath, enabled: false, end: 0 }]
    ]) {
        const read = logic.chargeDevice(threshold(fields), batteryPath);
        same(read, expected, "charge device: " + label);
        const view = logic.chargeLimitView(read, false, "");
        assert.equal(view.supported, expected !== null, "charge toggle visibility: " + label);
        assert.equal(view.enabled, expected !== null && expected.enabled, "charge toggle readback: " + label);
    }
    same(logic.chargeLimitView(null, false, ""), { supported: false, enabled: false, end: 0, pending: false, problem: "" }, "no battery offers no charge toggle");
    for (const [code, text, allowed] of [
        [0, "('yes',)", true], [0, "('yes',)\n", true],
        [0, "('no',)", false], [0, "('na',)", false], [0, "('challenge',)", false],
        [1, "('yes',)", false], [-1, "('yes',)", false],
        [0, "yes", false], [0, "('yes',) extra", false], [0, "", false]
    ]) assert.equal(logic.sleepAllowed(code, text), allowed, `sleepAllowed: code=${code} text=${text}`);
    const sleepCases = [
        [{}, [], ["", "", ""]],
        [{ suspend: true }, ["suspend"], ["Suspend", "", ""]],
        [{ suspend: true, hibernate: true }, ["suspend", "hibernate"], ["Suspend", "Hibernate", ""]],
        [{ hibernate: true, "suspend-then-hibernate": true }, ["hibernate", "suspend-then-hibernate"], ["", "Hibernate", "SuspendThenHibernate"]]
    ];
    for (const [allowed, choices, methods] of sleepCases) {
        same(logic.sleepChoices(allowed).map(choice => choice.value), choices, "sleepChoices: yes-only offers");
        same(["suspend", "hibernate", "suspend-then-hibernate"].map(action => logic.sleepMethod(action, allowed)), methods, "sleepMethod: only supported fixed methods");
        assert.equal(logic.sleepMethod("reboot", allowed), "", "sleepMethod: unknown saved setting authorizes nothing");
    }
    const prepareForSleep = [
        ["the standard resume signal", "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)", true],
        ["the standard sleep signal", "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)", false],
        ["a different logind signal", "/org/freedesktop/login1: org.freedesktop.login1.Manager.Sleeping (false,)", false],
        ["a line with a trailing payload", "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,) extra", false],
        ["a partial signal line", "org.freedesktop.login1.Manager.PrepareForSleep (false,)", false],
        ["an empty line", "", false],
        ["a missing line", null, false]
    ];
    for (const [label, line, want] of prepareForSleep)
        assert.equal(logic.isPrepareForSleepResume(line), want, "isPrepareForSleepResume: " + label);

    const wakeDevices = [
        ["keyboard", 1344, 0, true],
        ["mouse", 1408, 0, true],
        ["keyboard and pointer", 1472, 0, true],
        ["gamepad", 1288, 0, false],
        ["headset", 1028, 0, false],
        ["LE keyboard", 0, 961, true],
        ["LE mouse", 0, 962, true],
        ["LE tablet", 0, 965, true],
        ["LE pen", 0, 967, true],
        ["LE touchpad", 0, 969, true],
        ["LE gamepad", 0, 964, false],
        ["unclassified HID", 0, 960, false]
    ];
    for (const [label, deviceClass, appearance, allowed] of wakeDevices)
        same(logic.bluetoothWakeReading(0, `({'WakeAllowed': <false>, 'Class': <uint32 ${deviceClass}>, 'Appearance': <uint16 ${appearance}>},)`),
            { state: "supported", current: false, allowed }, "Bluetooth wake: " + label);
    same(logic.bluetoothWakeReading(0, "({'WakeAllowed': <true>, 'Class': <uint32 1288>},)"),
        { state: "supported", current: true, allowed: false }, "Bluetooth wake: a gamepad's enabled state must change");
    same(logic.bluetoothWakeReading(0, "({'Class': <uint32 1344>},)"), { state: "unsupported" }, "Bluetooth wake: absent WakeAllowed is unsupported");
    same(logic.bluetoothWakeReading(1, ""), { state: "failed", reason: "read-failed" }, "Bluetooth wake: denied read remains failed");
    same(logic.bluetoothWakeReading(0, "garbage"), { state: "failed", reason: "read-invalid" }, "Bluetooth wake: malformed output cannot be ready");
    same(logic.bluetoothWakeReading(0, "({'WakeAllowed': <'false'>, 'Class': <uint32 1344>},)"),
        { state: "failed", reason: "read-invalid" }, "Bluetooth wake: typed WakeAllowed must be boolean");
    same(logic.bluetoothWakeReading(0, "({'Alias': <\"'WakeAllowed': <true>, 'Class': <uint32 1344>\">, 'Class': <uint32 1288>, 'WakeAllowed': <false>},)"),
        { state: "supported", current: false, allowed: false }, "Bluetooth wake: device name cannot supply a field");
    same(logic.bluetoothWakeReading(0, "({'ServiceData': <{'Class': <uint32 1344>, 'WakeAllowed': <true>}>, 'Class': <uint32 1288>, 'WakeAllowed': <false>},)"),
        { state: "supported", current: false, allowed: false }, "Bluetooth wake: nested service data cannot supply a field");
    for (const step of [null, { state: "ready" }]) {
        const checking = logic.wakeSourcesValue(step, { state: "checking" });
        assert.deepEqual([checking.pending, checking.action, checking.available], [true, undefined, undefined],
            "Wake sources publishes progress without offering setup while a probe is pending");
    }
    for (const state of ["needed", "nixos"])
        assert.equal(logic.wakeSourcesValue({ state, reason: "wake-mismatch" }, { state: "ready" }).action, true, "Wake setup offers the declared action: " + state);
    const absent = { state: "absent", reason: "no-device" };
    assert.equal(logic.wakeAbsent(absent), true);
    const empty = logic.wakeSourcesValue(absent, { state: "checking" });
    same([empty.tone, empty.action], ["ok", false], "A completed probe without wake devices needs no action");
    assert.equal(logic.wakeAbsent(null), false);
    for (const [state, reason] of [["denied", "permission-denied"], ["unknown", "sysfs-unreadable"]]) {
        const step = { state, reason };
        assert.equal(logic.wakeAbsent(step), false);
        const result = logic.wakeSourcesValue(step, { state: "ready" });
        assert.equal(result.available, false, "Wake setup preserves unavailable probe: " + state);
        assert.ok(result.hint.length > 0);
    }
    for (const error of ["Error: GDBus.Error:org.freedesktop.DBus.Error.AccessDenied: Rejected send message", "GDBus.Error:org.bluez.Error.NotAuthorized: Not authorized"])
        same(logic.bluetoothWakeFailure("write-failed", error), { state: "failed", reason: "permission-denied" }, "Bluetooth wake: explicit denial category");
    same(logic.bluetoothWakeFailure("read-invalid", ""), { state: "failed", reason: "read-invalid" }, "Bluetooth wake: invalid read keeps its cause");
    const refusedWake = logic.wakeSourcesValue({ state: "ready" }, { state: "failed", reason: "permission-denied" });
    assert.equal(refusedWake.available, false, "A denied Bluetooth write is unavailable");
    assert.equal(refusedWake.action, undefined, "A denied Bluetooth write cannot offer root setup as a fix");
    assert.ok(refusedWake.hint.length > 0, "A denied Bluetooth write gives its reason");
    assert.match(logic.wakeSourcesValue({ state: "unknown" }, { state: "ready" }).hint, /USB.*Plugins/);
    for (const reason of ["read-failed", "read-invalid", "write-failed"])
        assert.match(logic.wakeSourcesValue({ state: "ready" }, { state: "failed", reason }).hint, /Bluetooth.*paired/);
    assert.equal(logic.wakeSourcesValue({ state: "ready" }, { state: "ready" }).tone, "ok", "USB and Bluetooth converge to ready");
    assert.equal(logic.batteryPresent(device()), true, "a present laptop battery is present");
    assert.equal(logic.batteryPresent(device({ isPresent: false })), false, "an absent battery is not present");
    assert.equal(logic.batteryPresent(device({ isLaptopBattery: false })), false, "a UPS display device is not a laptop battery");
    assert.equal(logic.batteryPresent(null), false, "no display device is not present");

    same(logic.batteryView(device(), true), {
        present: true,
        level: 51,
        charging: false,
        state: "discharging",
        secondsToEmpty: 5400,
        secondsToFull: 0
    }, "batteryView: discharging laptop");
    same(logic.batteryView(device({ percentage: 0.876, state: 1, timeToEmpty: 0, timeToFull: 3600 }), false), {
        present: true,
        level: 88,
        charging: true,
        state: "charging",
        secondsToEmpty: 0,
        secondsToFull: 3600
    }, "batteryView: charging laptop");
    assert.equal(logic.batteryView(device({ state: 4 }), false).charging, false, "batteryView: AC power alone is not charging");
    assert.equal(logic.batteryView(device({ state: 5 }), false).charging, false, "batteryView: pending charge is not charging");
    same(logic.batteryView(device({ isLaptopBattery: false }), true), {
        present: false,
        level: 0,
        charging: false,
        state: "absent",
        secondsToEmpty: 0,
        secondsToFull: 0
    }, "batteryView: desktop or UPS display device");

    const icons = [
        [5, false, "battery-warning"],
        [10, false, "battery-warning"],
        [11, false, "battery-low"],
        [34, false, "battery-low"],
        [35, false, "battery-medium"],
        [79, false, "battery-medium"],
        [80, false, "battery-full"],
        [12, true, "battery-charging"]
    ];
    for (const [level, charging, want] of icons)
        assert.equal(logic.batteryIcon(level, charging), want, `batteryIcon ${level} ${charging}`);

    // The mock daemon's reply as gdbus 2.88.3 printed it, then one with a
    // hold on a profile, a profile outside the interface's three and no
    // performance profile.
    const three = "({'ActiveProfile': <'balanced'>, 'PerformanceDegraded': <''>, 'Profiles': <[{'Profile': <'power-saver'>, 'Driver': <'dbusmock'>}, {'Profile': <'balanced'>, 'Driver': <'dbusmock'>}, {'Profile': <'performance'>, 'Driver': <'dbusmock'>}]>, 'Actions': <@as []>, 'ActiveProfileHolds': <@a(aa{sv}) []>},)";
    const held = "({'ActiveProfileHolds': <[{'ApplicationId': <'acme'>, 'Profile': <'performance'>, 'Reason': <'r'>}]>, 'ActiveProfile': <'power-saver'>, 'Profiles': <[{'Profile': <'power-saver'>, 'Driver': <'x'>}, {'Profile': <'turbo'>, 'Driver': <'x'>}, {'Profile': <'balanced'>, 'Driver': <'x'>}]>},)";
    const unavailable = { available: false, active: "balanced", choices: [] };
    const views = [
        ["the daemon's three profiles in its order", three, { available: true, active: "balanced", choices: ["power-saver", "balanced", "performance"] }],
        ["a held profile is no offered profile", held, { available: true, active: "power-saver", choices: ["power-saver", "balanced"] }],
        ["a failed read", "", unavailable],
        ["a reply with no profile list", "({'ActiveProfile': <'balanced'>, 'Profiles': <@aa{sv} []>},)", unavailable],
        ["an active profile the daemon does not offer", held.replace("'ActiveProfile': <'power-saver'>", "'ActiveProfile': <'performance'>"), unavailable]
    ];
    for (const [label, text, want] of views) same(logic.profileView(text), want, "profileView: " + label);
    same(logic.profileMarked(logic.profileView(three), "performance"), { available: true, active: "performance", choices: ["power-saver", "balanced", "performance"] }, "profileMarked: marks the asked profile");
    assert.equal(logic.availableProfile("performance", ["power-saver", "balanced"]), "balanced", "automatic performance falls back when unavailable");
    assert.equal(logic.availableProfile("power-saver", ["power-saver", "balanced"]), "power-saver", "power saver stays available");
    assert.equal(logic.availableProfile("turbo", ["power-saver", "balanced", "performance"]), "balanced", "unknown profile falls back");

    const settings = { chargerProfile: "performance", batteryProfile: "power-saver" };
    assert.equal(logic.profileForSource(false, settings, ["power-saver", "balanced", "performance"]), "performance", "source change applies the charger profile");
    assert.equal(logic.profileForSource(true, settings, ["power-saver", "balanced", "performance"]), "power-saver", "source change applies the battery profile");
    assert.equal(logic.profileForSource(false, settings, ["power-saver", "balanced"]), "balanced", "source change falls back from performance");
    // The setting a bar pick remembers: [battery present, on battery, key].
    for (const [present, onBattery, want] of [
        [true, false, "chargerProfile"],
        [true, true, "batteryProfile"],
        [false, false, ""],
        [false, true, ""]
    ]) assert.equal(logic.rememberedSetting(present, onBattery), want, `rememberedSetting: present=${present} onBattery=${onBattery}`);

    assert.equal(logic.stateLabel({ present: true, charging: true, state: "charging" }), "Charging", "stateLabel: charging");
    assert.equal(logic.stateLabel({ present: true, charging: false, state: "discharging" }), "On battery", "stateLabel: discharging");
    assert.equal(logic.stateLabel({ present: true, charging: false, state: "fully-charged" }), "Fully charged", "stateLabel: full");
    assert.equal(logic.stateLabel({ present: true, charging: false, state: "pending-charge" }), "Plugged in, not charging", "stateLabel: pending charge");
    assert.equal(logic.timeText({ present: true, charging: false, state: "discharging", secondsToEmpty: 9000 }), "2 h 30 min left", "timeText: time to empty");
    assert.equal(logic.timeText({ present: true, charging: true, state: "charging", secondsToFull: 2400 }), "40 min to full", "timeText: time to full");
    assert.equal(logic.timeText({ present: true, charging: false, state: "pending-charge", secondsToFull: 2400 }), "", "timeText: pending charge has no time to full");
    assert.equal(logic.timeText({ present: true, charging: true, state: "charging", secondsToFull: 0 }), "", "timeText: unknown time");

    const laptop = { battery: { present: true, level: 51, charging: false, state: "discharging" }, profile: { available: true, active: "balanced" } };
    same(logic.widgetView(laptop, false), {
        shown: true,
        batteryShown: true,
        profileShown: false,
        batteryIcon: "battery-medium",
        profileIcon: "gauge",
        cupHost: "",
        levelText: "51%",
        tooltip: "51% On battery · Balanced",
        tooltipDetails: []
    }, "widgetView: laptop");
    same(logic.widgetView({ battery: { present: false }, profile: { available: true, active: "performance" } }, false), {
        shown: true,
        batteryShown: false,
        profileShown: true,
        batteryIcon: "battery-warning",
        profileIcon: "zap",
        cupHost: "",
        levelText: "0%",
        tooltip: "Performance",
        tooltipDetails: []
    }, "widgetView: desktop with profile");
    same(logic.widgetView({ battery: { present: false }, profile: { available: false, active: "balanced" } }, false).shown, false, "widgetView: nothing to draw");
    // The bar's items for each battery, profile service and barProfile:
    // a battery hides the profile item unless barProfile is on, and with
    // no battery barProfile changes nothing.
    for (const [battery, profiles, barProfile, want] of [
        [true, true, true, [true, true]],
        [true, true, undefined, [true, false]],
        [true, false, true, [true, false]],
        [false, true, false, [false, true]],
        [false, true, true, [false, true]],
        [false, false, true, [false, false]]
    ]) {
        const view = logic.widgetView({ battery: battery ? laptop.battery : { present: false }, profile: { available: profiles, active: "balanced" } }, barProfile);
        same([view.batteryShown, view.profileShown], want, `widgetView items: battery=${battery} profiles=${profiles} barProfile=${barProfile}`);
    }

    // Cup host with battery and profiles, profiles alone, and neither.
    for (const [label, awake, hosts] of [
        ["unpublished", undefined, ["", "", ""]],
        ["off", { active: false }, ["", "", ""]],
        ["on", { active: true }, ["battery", "profile", "alone"]]
    ]) {
        const active = awake?.active === true;
        const views = [
            { battery: laptop.battery, profile: laptop.profile, stayAwake: awake },
            { battery: { present: false }, profile: laptop.profile, stayAwake: awake },
            { battery: { present: false }, profile: { available: false, active: "balanced" }, stayAwake: awake }
        ].map(power => logic.widgetView(power, false));
        same(views.map(view => view.cupHost), hosts, "widgetView cup: " + label);
        same([views[0].batteryIcon, views[1].profileIcon], active ? ["coffee", "coffee"] : ["battery-medium", "gauge"], "widgetView cup replaces the host's icon: " + label);
        same(views.map(view => view.shown), [true, true, active], "widgetView shown: " + label);
        same(views.map(view => view.tooltipDetails), active ? [["Stay awake is on"], ["Stay awake is on"], []] : [[], [], []],
            "widgetView delivers an on-state detail, not a countdown: " + label);
    }
    const besideProfile = logic.widgetView({ battery: laptop.battery, profile: laptop.profile, stayAwake: { active: true } }, true);
    same([besideProfile.cupHost, besideProfile.batteryIcon, besideProfile.profileIcon], ["battery", "coffee", "gauge"], "widgetView cup: barProfile keeps the cup on the battery");
    // The critical reading, which sends the critical notice and ends Stay
    // awake: [level, discharging, critical threshold, critical].
    for (const [level, discharging, critical, want] of [
        [10, true, 10, true],
        [9, true, 10, true],
        [11, true, 10, false],
        [10.4, true, 10, true],
        [10.6, true, 10, false],
        [5, false, 10, false],
        [0, true, 0, true],
        [1, true, 0, false]
    ]) {
        const label = `level=${level} discharging=${discharging} critical=${critical}`;
        assert.equal(logic.batteryCritical(level, discharging, critical), want, "batteryCritical: " + label);
        assert.equal(logic.notices(logic.latchInitial(), level, discharging, 0, critical).notices.some(n => n.threshold === "critical"), want, "notices critical: " + label);
    }
    // Which battery view discharges, the reading Service.qml hands both
    // the notices and Stay awake's battery end: [present, state, want].
    for (const [present, state, want] of [
        [true, "discharging", true],
        [true, "charging", false],
        [true, "pending-charge", false],
        [true, "fully-charged", false],
        [false, "absent", false]
    ]) assert.equal(logic.batteryDischarging({ present: present, state: state, level: 5 }), want, `batteryDischarging: present=${present} state=${state}`);
    assert.equal(logic.batteryDischarging(null), false, "batteryDischarging: no battery view");

    let latch = logic.latchInitial();
    let result = logic.notices(latch, 19, true, 20, 10);
    same(result.notices, [{ threshold: "low", urgency: "normal", level: 19 }], "low crossing sends one normal notice");
    latch = result.latch;
    result = logic.notices(latch, 18, true, 20, 10);
    same(result.notices, [], "same discharge does not send low twice");
    latch = result.latch;
    result = logic.notices(latch, 21, true, 20, 10);
    same(result.notices, [], "a level bounce above low does not rearm while discharging");
    latch = result.latch;
    result = logic.notices(latch, 19, true, 20, 10);
    same(result.notices, [], "a level bounce below low sends no second low notice");
    latch = result.latch;
    result = logic.notices(latch, 9, true, 20, 10);
    same(result.notices, [{ threshold: "critical", urgency: "critical", level: 9 }], "critical crossing sends one critical notice");
    latch = result.latch;
    result = logic.notices(latch, 8, true, 20, 10);
    same(result.notices, [], "same discharge does not send critical twice");
    latch = logic.notices(latch, 30, false, 20, 10).latch;
    result = logic.notices(latch, 19, true, 20, 10);
    same(result.notices, [{ threshold: "low", urgency: "normal", level: 19 }], "charging rearms low");
    result = logic.notices(logic.latchInitial(), 8, true, 20, 10);
    same(result.notices, [{ threshold: "critical", urgency: "critical", level: 8 }], "starting below both thresholds sends only critical");
    same(result.latch, { low: true, critical: true }, "starting below both latches both thresholds");
    const low = logic.noticePayload({ threshold: "low", urgency: "normal", level: 19 });
    const critical = logic.noticePayload({ threshold: "critical", urgency: "critical", level: 9 });
    same([low.tone, low.icon, low.urgency], ["warning", "battery-low", "normal"], "noticePayload: the low notice is a warning");
    same([critical.tone, critical.icon, critical.urgency], ["danger", "battery-warning", "critical"], "noticePayload: the critical notice is danger");
    assert.ok(typeof low.title === "string" && low.title !== "", "noticePayload: the low notice has a title");
    assert.notEqual(low.title, critical.title, "noticePayload: each state has its own title");
    same(logic.sourceObserved({ ready: false, onBattery: false }, false, false, true), { state: { ready: false, onBattery: false }, apply: false }, "sourceObserved: waits for a ready reading");
    same(logic.sourceObserved({ ready: false, onBattery: false }, true, true, true), { state: { ready: true, onBattery: true }, apply: false }, "sourceObserved: seeds the first ready reading without applying");
    same(logic.sourceObserved({ ready: true, onBattery: true }, true, false, true), { state: { ready: true, onBattery: false }, apply: true }, "sourceObserved: later source changes apply");
    same(logic.sourceObserved({ ready: true, onBattery: false }, true, true, false), { state: { ready: true, onBattery: true }, apply: false }, "sourceObserved: a source change with no battery (a UPS) records the source and keeps the bar pick");

    // NetworkManager's flag names: magic arms the card, none disarms it.
    assert.equal(logic.wakeTarget(true), "magic", "wakeTarget: on is magic");
    assert.equal(logic.wakeTarget(false), "none", "wakeTarget: off is none, never ignore");
    same(logic.wiredConnections("aa-1:802-3-ethernet\nbb-2:802-11-wireless\ncc-3:802-3-ethernet\n\nweird\\:x:802-3-ethernet\n"), ["aa-1", "cc-3"], "wiredConnections: the wired rows alone, a line with an escaped colon skipped");
    same(logic.wiredConnections(""), [], "wiredConnections: no rows");

    // Each row restores its chosen marker and feeds readings, [present, on,
    // wired devices], in order; writes holds whether each one starts a pass.
    const W = "enp10s0:true", P = true, A = false, ON = true, OFF = false;
    // [label, chosen, readings, writes]
    const WAKE_READINGS = [
        ["the first reading with the setting off writes nothing", false, [[P, OFF, W]], [false]],
        ["the first reading with the setting on writes", false, [[P, ON, W]], [true]],
        ["the first reading with no wired device writes nothing", false, [[A, ON, ""]], [false]],
        ["a device change with the setting never set writes nothing", false, [[P, OFF, W], [P, OFF, W + ",enp11s0:false"]], [false, false]],
        ["a device that appears after a turn on writes", false, [[A, OFF, ""], [A, ON, ""], [P, ON, W]], [false, false, true]],
        ["a device that comes back while on writes", false, [[P, ON, W], [A, ON, ""], [P, ON, W]], [true, false, true]],
        ["a device change while on writes", false, [[P, ON, W], [P, ON, "enp10s0:false"]], [true, true]],
        ["a turn on writes", false, [[P, OFF, W], [P, ON, W]], [false, true]],
        ["a turn off writes", false, [[P, ON, W], [P, OFF, W]], [true, true]],
        ["a device change after a turn off writes", false, [[P, ON, W], [P, OFF, W], [P, OFF, W + ",enp11s0:false"]], [true, true, true]],
        ["a restart with a chosen Off writes a connection added later", true, [[P, OFF, W], [P, OFF, W + ",enp11s0:false"]], [true, true]],
        ["a restart with a chosen Off waits for a wired device", true, [[A, OFF, ""], [P, OFF, W]], [false, true]],
        ["a chosen Off with nothing changed writes nothing", true, [[P, OFF, W], [P, OFF, W]], [true, false]],
        ["a reading with nothing changed writes nothing", false, [[P, ON, W], [P, ON, W]], [true, false]],
        ["a turn off with no wired device writes once one comes back", false, [[P, ON, W], [A, ON, ""], [A, OFF, ""], [P, OFF, W]], [true, false, false, true]],
        ["a turn on and off with no wired device writes nothing once one appears", false, [[P, OFF, W], [A, OFF, ""], [A, ON, ""], [A, OFF, ""], [P, OFF, W]], [false, false, false, false, false]]
    ];
    for (const [label, chosen, readings, writes] of WAKE_READINGS) {
        let state = logic.wakeInitial(chosen);
        const got = readings.map(([present, on, devices]) => {
            const result = logic.wakeObserved(state, present, on, devices);
            state = result.state;
            return result.write;
        });
        same(got, writes, "wakeObserved: " + label);
    }

    for (const on of [true, false]) {
        assert.equal(logic.wakeProblemText("", on), "", "wakeProblemText: a pass that failed nowhere has no text");
        for (const failure of ["list", "read", "write"])
            assert.ok(logic.wakeProblemText(failure, on).length > 0, "wakeProblemText: a failed " + failure + " has text");
        assert.throws(() => logic.wakeProblemText("other", on), "wakeProblemText: an unknown failure is refused");
    }

    verifyMenu(logic);
    verifyHistory(logic);
    verifyLastSleep(logic);
}

// The day of charge history. The replies are GetHistory's as gdbus 2.88.3
// prints them, newest first, with made-up levels. Times are UTC hours of
// one day, so column 23 is the hour of NOW, 17:20.
process.env.TZ = "UTC";
const DAY = Date.UTC(2026, 0, 15) / 1000;
const at = hour => DAY + Math.round(hour * 3600);
const NOW = at(17 + 1 / 3);
const historyReply = rows => rows.length === 0 ? "(@a(udu) [],)\n"
    : "([" + rows.slice().reverse().map(([hour, level, state], i) => i === 0
        ? `(uint32 ${at(hour)}, ${level.toFixed(1)}, uint32 ${state})` : `(${at(hour)}, ${level.toFixed(1)}, ${state})`).join(", ") + "],)\n";
function verifyHistory(logic) {
    const view = (rows, level) => logic.historyView(logic.historyPoints(historyReply(rows)), level, NOW);
    const levels = (rows, level) => view(rows, level).values;
    const fill = (count, value) => new Array(count).fill(value);
    for (const [label, rows, level, want] of [
        ["a level that stays the same draws at that level", [[-60, 100, 4]], 100, fill(24, 100)],
        ["a step of one point holds the earlier level until it", [[-60, 80, 2], [9.5, 79, 2]], 79, fill(15, 80).concat(fill(9, 79))],
        ["a larger step leaves the hours nobody saw empty", [[-60, 80, 2], [0.5, 79, 2], [9.5, 60, 2]], 60, fill(6, 80).concat([79], fill(8, null), fill(9, 60))],
        ["the last reading of an hour is its level", [[-60, 71, 2], [16.1, 71, 2], [16.5, 70, 2], [16.9, 68, 2]], 67, fill(22, 71).concat([68, 67])],
        ["a restart of UPower adds no empty battery", [[-60, 71, 2], [12.5, 0, 0], [12.6, 71, 2]], 71, fill(24, 71)],
        ["hours before the first reading are empty", [[15.5, 40, 1], [16.5, 41, 1]], 41, fill(21, null).concat([40, 41, 41])],
        ["a reading ahead of the clock counts for nothing", [[-60, 71, 2], [20, 10, 2]], 71, fill(24, 71)]
    ]) {
        const drawn = view(rows, level);
        same(drawn, { state: "ready", start: at(-6), values: want }, "historyView: " + label);
    }
    // A battery that charged to its limit 8 days ago and stays there, as
    // UPower 1.91.6 answers: up_history_copy_array_timespan never returns the
    // oldest point it holds and cuts at 0.95 of the time asked, and a start
    // adds a zero point, then the level, to a file that holds seven days.
    const asked = rows => rows.slice(1).filter(([hour]) => NOW - at(hour) < Number(logic.HISTORY_ARGUMENTS[1]) * 0.95);
    for (const [label, rows, want] of [
        ["UPower ran all the time", [[-176, 0, 0], [-175, 80, 4]], { state: "ready", start: at(-6), values: fill(24, 80) }],
        ["UPower started in this hour", [[17.1, 0, 0], [17.2, 80, 4]], { state: "empty" }],
        ["UPower started three hours ago", [[14.3, 0, 0], [14.4, 80, 4]], { state: "ready", start: at(-6), values: fill(20, null).concat(fill(4, 80)) }]
    ]) same(view(asked(rows), 80), want, "historyView: 8 days at one level, " + label);
    // Two points out of order in the reply still read by their time.
    same(logic.historyPoints(`([(uint32 ${at(9)}, 60.0, uint32 2), (${at(12)}, 50.4, 2)],)`), [{ time: at(9), level: 60 }, { time: at(12), level: 50 }],
        "historyPoints: sorted by time, whole percent");
    for (const [label, rows] of [["no point", []], ["a daemon start alone", [[17.2, 0, 0]]], ["readings of this hour alone", [[17.1, 65, 2], [17.2, 64, 2]]]])
        same(view(rows, 64), { state: "empty" }, "historyView: " + label + " has no earlier reading");
    for (const text of ["", "()", "([(uint32 5, nan, uint32 2)],)", "([(uint32 5, 60.0, uint32 2)"])
        same(logic.historyView(logic.historyPoints(text), 64, NOW), { state: "failed" }, "historyView: an unreadable reply is no empty day: " + text);
    process.env.TZ = "Asia/Kolkata";
    assert.equal(logic.historyView([{ time: at(0), level: 50 }], 50, NOW).start, at(-6.5), "historyView: a column is an hour of the local clock");
    process.env.TZ = "UTC";

    const clock = ms => new Date(ms).toISOString().slice(11, 16);
    const drawn = view([[-60, 80, 2], [0.5, 79, 2], [9.5, 60, 2]], 59);
    for (const [index, want] of [[-1, ""], [0, "18:00 to 19:00, 80%"], [8, "02:00 to 03:00, no reading"], [22, "16:00 to 17:00, 60%"], [23, "17:00 to now, 59%"], [24, ""]])
        assert.equal(logic.historyHourText(drawn, index, clock), want, "historyHourText: column " + index);
    assert.equal(logic.historyHourText({ state: "empty" }, 0, clock), "", "historyHourText: no chart has no hour");
}

// The battery a sleep is judged on, and what a sleep used. The energy of a
// battery that holds 50 Wh when full: 1 Wh is 2 points.
const BATTERY_PATH = "/org/freedesktop/UPower/devices/battery_BAT0";
const batteryReply = changes => "({" + Object.entries(Object.assign({ Type: "uint32 2", PowerSupply: "true", IsPresent: "true", Model: "'Made up'",
    Energy: "32.0", EnergyFull: "50.0", Percentage: "64.0", State: "uint32 2", UpdateTime: "uint64 " + at(1) }, changes))
    .map(([key, value]) => "'" + key + "': <" + value + ">").join(", ") + "},)\n";
function verifyLastSleep(logic) {
    const read = changes => JSON.parse(JSON.stringify(logic.batteryReading(batteryReply(changes), BATTERY_PATH)));
    same(read({}), { path: BATTERY_PATH, energy: 32, energyFull: 50, state: 2, updated: at(1) }, "batteryReading: a system battery");
    for (const [label, changes] of [["a HID battery", { PowerSupply: "false" }], ["an empty bay", { IsPresent: "false" }], ["line power", { Type: "uint32 1" }]])
        assert.equal(read(changes), null, "batteryReading: " + label + " is none");
    const unusable = [["no energy", { Energy: "''" }], ["no full energy", { EnergyFull: "0.0" }]];
    for (const [label, changes] of unusable) assert.equal(read(changes).path, BATTERY_PATH, "batteryReading: a battery with " + label + " keeps its path");

    const asleep = at(1.01), awake = at(8.21);
    const before = read({});
    const after = changes => read(Object.assign({ Energy: "30.0", UpdateTime: "uint64 " + (awake + 1) }, changes));
    const sleep = { started: asleep, ended: awake, before: before };
    const used = { ended: awake, seconds: awake - asleep, used: 4 };
    for (const [label, pending, reading, want] of [
        ["a night on battery", sleep, after({}), { sleep: null, record: used }],
        ["the level says another step than the energy", sleep, after({ Percentage: "59.0" }), { sleep: null, record: used }],
        ["UPower read the battery just before VGS heard of the wake", sleep, after({ UpdateTime: "uint64 " + (awake - 2) }), { sleep: null, record: used }],
        ["the energy stayed", sleep, after({ Energy: "32.0" }), { sleep: null, record: Object.assign({}, used, { used: 0 }) }],
        ["charged and still charging", sleep, after({ State: "uint32 1" }), { sleep: null, record: null }],
        ["charged, then unplugged", sleep, after({ Energy: "33.0" }), { sleep: null, record: null }],
        ["it slept while it charged", Object.assign({}, sleep, { before: read({ State: "uint32 1" }) }), after({}), { sleep: null, record: null }],
        ["four minutes", Object.assign({}, sleep, { ended: asleep + 240 }), after({ UpdateTime: "uint64 " + (asleep + 241) }), { sleep: null, record: null }],
        ["the read is from before the wake", sleep, before, { sleep: sleep, record: null }],
        ["the computer still sleeps", Object.assign({}, sleep, { ended: 0 }), after({}), { sleep: Object.assign({}, sleep, { ended: 0 }), record: null }],
        ["the battery is unread", sleep, null, { sleep: sleep, record: null }],
        ["no sleep", null, after({}), { sleep: null, record: null }]
    ]) same(logic.sleepSettled(pending, reading), want, "sleepSettled: " + label);
    for (const [label, changes] of unusable)
        same(logic.sleepSettled(sleep, logic.batteryReading(batteryReply(Object.assign({ UpdateTime: "uint64 " + (awake + 1) }, changes)), BATTERY_PATH)),
            { sleep: sleep, record: null }, "sleepSettled: a reading with " + label + " settles nothing");
    const five = logic.sleepSettled(Object.assign({}, sleep, { ended: asleep + 300 }), after({ UpdateTime: "uint64 " + (asleep + 300) }));
    assert.equal(five.record.seconds, 300, "sleepSettled: five minutes count");

    same(logic.lastSleepRead(JSON.stringify(used) + "\n"), used, "a restart of the shell reads the record it wrote");
    for (const text of ["", "{", "null", "[]", "{}", JSON.stringify(Object.assign({}, used, { used: 101 })), JSON.stringify(Object.assign({}, used, { used: -1 })),
        JSON.stringify(Object.assign({}, used, { seconds: 10 })), JSON.stringify(Object.assign({}, used, { ended: "now" }))])
        assert.equal(logic.lastSleepRead(text), null, "lastSleepRead: no record in " + text);
    for (const [seconds, points, want] of [[25920, 4, "7 h 12 min, used 4%"], [3600, 3.6, "1 h, used 4%"], [25920, 0, "7 h 12 min, used under 1%"], [600, 0.4, "10 min, used under 1%"]])
        assert.equal(logic.lastSleepUse({ ended: awake, seconds: seconds, used: points }), want, "lastSleepUse: " + want);
    const ended = (hour, now) => logic.lastSleepEnd({ ended: at(hour) }, at(now) * 1000, ms => new Date(ms).toISOString().slice(11, 16), () => "Tue 13 Jan, 07:10");
    for (const [hour, now, want] of [[7, 17, "Ended today at 07:00"], [-1, 17, "Ended yesterday at 23:00"], [-41, 17, "Ended Tue 13 Jan, 07:10"]])
        assert.equal(ended(hour, now), want, "lastSleepEnd: " + want);

    for (const [line, starts] of [["/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)", true],
        ["/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)", false], ["", false], [null, false]])
        assert.equal(logic.isPrepareForSleepStart(line), starts, "isPrepareForSleepStart: " + line);

    const device = changes => Object.assign({ isPresent: true, isLaptopBattery: true, healthSupported: true, healthPercentage: 91.4 }, changes);
    for (const [label, devices, sole, health] of [
        ["one battery beside a mouse", [device({ isLaptopBattery: false }), device({})], true, 91],
        ["no battery", [device({ isLaptopBattery: false })], false, null],
        ["an empty bay", [device({ isPresent: false })], false, null],
        ["two batteries", [device({}), device({})], false, null],
        ["no health reported", [device({ healthSupported: false, healthPercentage: 0 })], true, null],
        ["more than new", [device({ healthPercentage: 103 })], true, 100]
    ]) {
        const found = logic.soleBattery(devices);
        assert.equal(found !== null, sole, "soleBattery: " + label);
        assert.equal(logic.batteryHealth(found), health, "batteryHealth: " + label);
    }
}

// The power menu: which reads a pass makes, which replies offer an
// action, the published reading, and the 2000 ms hold over injected
// monotonic time.
function verifyMenu(logic) {
    const keysOf = reads => reads.map(read => read.key);
    same(keysOf(logic.availabilityReads("")), ["suspend", "hibernate", "suspend-then-hibernate", "reboot", "poweroff", "logout"],
        "availabilityReads: no seat path asks no display manager");
    for (const seat of [undefined, "relative/Seat0", "/org/freedesktop/DisplayManager/Seat0 extra", "/"])
        assert.ok(keysOf(logic.availabilityReads(seat)).indexOf("switch-user") === -1, "availabilityReads: no read for seat " + seat);
    const seatRead = logic.availabilityReads("/org/freedesktop/DisplayManager/Seat0").find(read => read.key === "switch-user");
    same(seatRead.args, ["--system", "--dest", "org.freedesktop.DisplayManager", "--object-path", "/org/freedesktop/DisplayManager/Seat0",
        "--method", "org.freedesktop.DBus.Properties.Get", "org.freedesktop.DisplayManager.Seat", "CanSwitch"], "availabilityReads: the seat's CanSwitch");
    same(logic.availabilityReads("").find(read => read.key === "reboot").args.slice(-1), ["org.freedesktop.login1.Manager.CanReboot"], "availabilityReads: reboot asks CanReboot");
    same(logic.availabilityReads("").find(read => read.key === "poweroff").args.slice(-1), ["org.freedesktop.login1.Manager.CanPowerOff"], "availabilityReads: poweroff asks CanPowerOff");
    same(logic.availabilityReads("").find(read => read.key === "logout").args.slice(4), ["/org/freedesktop/login1/user/self",
        "--method", "org.freedesktop.DBus.Properties.Get", "org.freedesktop.login1.User", "Display"], "availabilityReads: logout asks the user's Display");

    for (const [judge, code, text, want] of [
        ["can", 0, "('yes',)", true], ["can", 0, "('challenge',)", false],
        ["session", 0, "(<('2', objectpath '/org/freedesktop/login1/session/_32')>,)\n", true],
        ["session", 0, "(<('c1', objectpath '/org/freedesktop/login1/session/c1')>,)", true],
        ["session", 0, "(<('', objectpath '/')>,)", false],
        ["session", 1, "(<('2', objectpath '/org/freedesktop/login1/session/_32')>,)", false],
        ["session", 0, "", false],
        ["true", 0, "(<true>,)\n", true], ["true", 0, "(<false>,)", false], ["true", 1, "(<true>,)", false], ["true", 0, "true", false]
    ]) assert.equal(logic.readAnswer(judge, code, text), want, `readAnswer: ${judge} code=${code} text=${text}`);
    assert.throws(() => logic.readAnswer("other", 0, ""), "readAnswer: an unknown judge is refused");

    const every = { logout: true, suspend: true, hibernate: true, "suspend-then-hibernate": true, reboot: true, poweroff: true, "switch-user": true };
    same(logic.actionsView(0, false, every), { state: "checking", offered: [] }, "actionsView: nothing before the first pass");
    same(logic.actionsView(1, false, every), { state: "failed", offered: [] }, "actionsView: a pass with no answer is failed");
    same(logic.actionsView(2, true, every).offered, ["logout", "suspend", "hibernate", "reboot", "poweroff", "switch-user"], "actionsView: menu order");
    same(logic.actionsView(1, true, { reboot: true, suspend: false, poweroff: true, "suspend-then-hibernate": true }),
        { state: "ready", offered: ["reboot", "poweroff"] }, "actionsView: only true offers, and no menu row for suspend then hibernate");
    const notices = {};
    for (const [id, kind] of [["reboot", "busy"], ["logout", "failed"], ["other", "unavailable"]]) {
        const notice = logic.actionFailurePayload(id, kind);
        notices[kind] = notice.message;
        assert.equal(notice.tone, "danger", "actionFailurePayload: a failed action is danger: " + id);
        assert.ok(typeof notice.title === "string" && notice.title.length > 0 && typeof notice.message === "string" && notice.message.length > 0, "actionFailurePayload: a notice has its text: " + id);
    }
    assert.equal(new Set(Object.values(notices)).size, 3, "actionFailurePayload: each kind has its own message");
    assert.match(notices.unavailable, /power menu.*available/i);
    assert.match(notices.failed, /why.*try again/i);
    assert.throws(() => logic.actionFailurePayload("reboot", "argv=[] exit=1 stderr=\"reason=busy\""), "actionFailurePayload: a log line is no kind");

    // Each row is [event, ...arguments]; a press carries its own time
    // and `at` asks whether the hold fires at that time, then reads the
    // phase and the fill.
    const press = (t, source, action) => ["pressAt", source, action, t];
    const play = rows => {
        let hold = logic.holdIdle();
        const fired = [];
        const trace = [];
        for (const row of rows) {
            const [event, a, b, t] = row;
            if (event === "pressAt") hold = logic.holdPress(hold, a, b, t);
            else if (event === "release") hold = logic.holdRelease(hold, a);
            else if (event === "cancel") hold = logic.holdCancel(hold);
            else if (event === "at") {
                const result = logic.holdFire(hold, a);
                hold = result.hold;
                if (result.fire !== "") fired.push([result.fire, a]);
                trace.push([a, hold.phase, logic.holdProgress(hold, a)]);
            } else throw new Error("unknown step " + event);
        }
        return { fired, trace, phase: hold.phase };
    };
    const HOLDS = [
        ["fires only at 2000 ms of continuous hold, from its press",
            [press(37, "key:space", "reboot"), ["at", 37], ["at", 1037], ["at", 2036], ["at", 2037], ["at", 2053]],
            [["reboot", 2037]], [[37, "holding", 0], [1037, "holding", 0.5], [2036, "holding", 1999 / 2000], [2037, "spent", 1], [2053, "spent", 1]], "spent"],
        ["fractional time: 1999.75 ms held is not yet due",
            [press(0.5, "key:space", "reboot"), ["at", 2000.25], ["at", 2000.5]],
            [["reboot", 2000.5]], [[2000.25, "holding", 1999.75 / 2000], [2000.5, "spent", 1]], "spent"],
        ["a frame that runs late fires once, late",
            [press(100, "pointer", "logout"), ["at", 2400], ["at", 2401]],
            [["logout", 2400]], [[2400, "spent", 1], [2401, "spent", 1]], "spent"],
        ["a release just before the deadline fires nothing",
            [press(0, "key:space", "suspend"), ["at", 1999], ["release", "key:space"], ["at", 2000]],
            [], [[1999, "holding", 1999 / 2000], [2000, "idle", 0]], "idle"],
        ["a cancel, for Escape or focus loss, fires nothing and needs a fresh press",
            [press(0, "key:space", "logout"), ["at", 1000], ["cancel"], ["at", 2000], press(2500, "key:space", "logout"), ["at", 4500],
                ["release", "key:space"], press(5000, "key:space", "logout"), ["at", 6999], ["at", 7000]],
            [["logout", 7000]], [[1000, "holding", 1000 / 2000], [2000, "spent", 0], [4500, "spent", 0], [6999, "holding", 1999 / 2000], [7000, "spent", 1]], "spent"],
        ["no selected action starts no hold",
            [press(0, "key:space", ""), ["at", 2000], ["at", 9000]],
            [], [[2000, "idle", 0], [9000, "idle", 0]], "idle"],
        ["a repeated press of the held source adds no time",
            [press(0, "key:space", "reboot"), press(500, "key:space", "reboot"), press(1000, "key:space", "reboot"), ["at", 2000]],
            [["reboot", 2000]], [[2000, "spent", 1]], "spent"],
        ["a second source cancels, and both must be released",
            [press(0, "key:space", "reboot"), press(1000, "key:return", "reboot"), ["at", 2000], ["release", "key:space"],
                press(2100, "key:space", "reboot"), ["release", "key:space"], ["at", 4100], ["release", "key:return"],
                press(4200, "pointer", "reboot"), ["at", 6199], ["at", 6200]],
            [["reboot", 6200]], [[2000, "spent", 0], [4100, "spent", 0], [6199, "holding", 1999 / 2000], [6200, "spent", 1]], "spent"],
        ["a fired hold stays spent until its source is released",
            [press(0, "key:space", "suspend"), ["at", 2000], press(2100, "key:space", "suspend"), ["at", 4100], ["release", "key:space"], ["at", 4200]],
            [["suspend", 2000]], [[2000, "spent", 1], [4100, "spent", 1], [4200, "idle", 0]], "idle"],
        ["a refusal after firing clears the fill",
            [press(0, "pointer", "hibernate"), ["at", 2000], ["cancel"], ["at", 2001]],
            [["hibernate", 2000]], [[2000, "spent", 1], [2001, "spent", 0]], "spent"],
        ["a release of a key the hold never saw changes nothing",
            [press(0, "key:space", "logout"), ["release", "key:return"], ["at", 2000]],
            [["logout", 2000]], [[2000, "spent", 1]], "spent"]
    ];
    for (const [label, rows, fired, trace, phase] of HOLDS) {
        const got = play(rows);
        same(got.fired, fired, "hold fires: " + label);
        same(got.trace, trace, "hold trace: " + label);
        assert.equal(got.phase, phase, "hold phase: " + label);
    }
    assert.equal(logic.holdRemaining(logic.holdIdle(), 0), -1, "holdRemaining: no hold");
    assert.equal(logic.holdRemaining(logic.holdPress(logic.holdIdle(), "pointer", "reboot", 500), 1500), 1000, "holdRemaining: the rest of the 2000 ms");
    assert.throws(() => logic.holdPress({ phase: "other" }, "pointer", "reboot", 0), "holdPress: an unknown phase is refused");
}

verify(load(file));

// Execute the service's request and completion methods. The Process and
// read boundary are supplied here; the sandbox row proves the D-Bus call.
function verifyChargeService(source) {
    for (const [arg, enabled, code] of [["on", false, 0], ["off", true, 0], ["on", false, 1], ["off", true, 1]]) {
        let reads = 0;
        const scope = {
            chargeDevice: { path: "/org/freedesktop/UPower/devices/battery_BAT0", enabled: enabled, end: 80 },
            chargeBus: ["--system", "--dest", "org.freedesktop.UPower"], chargeInterface: "org.freedesktop.UPower.Device",
            chargePending: false, chargeFailure: code === 0 ? "read" : "write", chargeWriter: { running: false },
            readChargeLimits() { reads++; }, console: { warn() {} }
        };
        scope.root = scope;
        vm.createContext(scope);
        for (const name of ["chargeLimitRequest", "finishChargeWrite"]) {
            const method = source.match(new RegExp("    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?\\n    \\}"));
            assert.ok(method, "charge service method is readable: " + name);
            vm.runInContext(method[0], scope);
        }
        assert.equal(scope.chargeLimitRequest(arg), "ok");
        assert.equal(scope.chargeFailure, "none", "an accepted request clears earlier feedback");
        same(scope.chargeWriter.command, ["gdbus", "call", "--system", "--dest", "org.freedesktop.UPower", "--object-path", scope.chargeDevice.path,
            "--method", "org.freedesktop.UPower.Device.EnableChargeThreshold", arg === "on" ? "true" : "false"], "charge request uses only UPower's boolean method");
        assert.equal(scope.chargeDevice.enabled, enabled, "a request does not mark the system state");
        assert.equal(scope.chargeLimitRequest(arg), "refused: charge-limit=busy");
        scope.finishChargeWrite(code);
        assert.equal(reads, 1, "success and refusal both read the system back");
        assert.equal(scope.chargeDevice.enabled, enabled, "completion retains the readback until another read arrives");
        assert.equal(scope.chargeFailure, code !== 0 ? "write" : "none", "only a refused write reports a problem");
        scope.chargePending = false;
        scope.chargeDevice = null;
        assert.equal(scope.chargeLimitRequest(arg), "refused: charge-limit=unsupported");
        assert.equal(scope.chargeLimitRequest("80"), "refused: charge-limit=invalid");
    }
}
const service = fs.readFileSync(path.join(path.dirname(file), "Service.qml"), "utf8");
function verifyProfileService(source) {
    const profiles = ["power-saver", "balanced", "performance"];
    const reply = active => "({'ActiveProfile': <'" + active + "'>, 'Profiles': <[" +
        profiles.map(name => "{'Profile': <'" + name + "'>}").join(", ") + "]>},)";
    const scope = {
        Logic: load(file), profileWanted: "", profileReadStale: false,
        failedProfile: "", profileWriting: "",
        profileReader: { running: false }, profileReaderOut: { text: "" },
        profileWriter: { running: false }, profilesBus: [], profilesInterface: "profiles",
        console: { warn() {} }, battery: {}, chargeLimit: {}, stayAwakeOn: false,
        wakeStep: null, systemBattery: null
    };
    scope.profile = scope.Logic.profileView(reply("balanced"));
    assert.equal(scope.Logic.profileView(reply("performance")).active, "performance");
    scope.root = scope;
    vm.createContext(scope);
    for (const method of ["writeProfile", "readProfiles"]) {
        const match = source.match(new RegExp("    function " + method + "\\([^]*?\\n    }"));
        vm.runInContext(match[0], scope);
    }
    function completed(id, code) {
        const callback = source.match(new RegExp("id: " + id + "[^]*?onExited: (code => \\{[^]*?\\n        })"));
        scope[id].running = false;
        vm.runInContext("(" + callback[1] + ")(" + code + ")", scope);
    }
    function read(active, code = 0) {
        assert.equal(scope.profileReader.running, true, "the service requested a read");
        scope.profileReaderOut.text = reply(active);
        completed("profileReader", code);
    }
    const view = source.match(/readonly property var view: (\([^]*?\}\))/)[1];
    const problem = () => vm.runInContext(view, scope).profileProblem;
    const failed = "VGS could not change the power profile. It could not tell why. Check the active profile and try again.";
    scope.writeProfile("performance");
    completed("profileWriter", 1);
    assert.equal(problem(), failed, "a failed write is visible before readback");
    read("balanced");
    assert.equal(problem(), failed, "a different active profile keeps the problem");
    scope.readProfiles();
    read("performance");
    assert.equal(scope.profile.active, "performance");
    assert.equal(scope.failedProfile, "");
    assert.equal(problem(), "", "a matching actual reading clears the problem");
    scope.writeProfile("balanced");
    completed("profileWriter", 1);
    read("balanced", 1);
    assert.equal(problem(), failed, "the unavailable fallback is not actual Balanced");
    scope.readProfiles();
    read("power-saver");
    scope.writeProfile("performance");
    assert.equal(problem(), "", "a new choice clears the old refusal");
    scope.writeProfile("power-saver");
    scope.writeProfile("balanced");
    completed("profileWriter", 1);
    assert.equal(problem(), "", "a superseded failure stays hidden");
    assert.equal(scope.profileWriter.command.at(-1), "<'balanced'>", "only the newest queued choice runs");
    completed("profileWriter", 1);
    assert.equal(problem(), failed, "the newest write failed");
    read("balanced");
    assert.equal(problem(), failed, "a read started before the latest failure cannot clear it");
    read("performance");
    assert.equal(problem(), failed, "the fresh read still differs");
    scope.readProfiles();
    read("balanced");
    assert.equal(problem(), "", "a later match clears the latest failure");
    scope.writeProfile("power-saver");
    completed("profileWriter", 1);
    assert.equal(problem(), failed, "the optimistic mark cannot clear the refusal");
    scope.writeProfile("performance");
    assert.equal(problem(), "", "a retry clears the refusal even before its read returns");
    completed("profileWriter", 0);
    read("power-saver");
    assert.equal(problem(), "", "the earlier read cannot revive a cleared failure");
    scope.writeProfile("balanced");
    scope.writeProfile("balanced");
    completed("profileWriter", 1);
    assert.equal(problem(), "", "a queued repeat supersedes even the same profile's failure");
    completed("profileWriter", 0);
    read("balanced");
    assert.equal(problem(), "", "the successful queued repeat has no refusal");
}
verifyProfileService(service);
verifyChargeService(service);
const chargeNeedle = "        readChargeLimits();\n    }\n\n    function applySourceProfile()";
assert.equal(service.split(chargeNeedle).length, 2, "charge readback control replaces one completion");
assert.throws(() => verifyChargeService(service.replace(chargeNeedle, "        /* readChargeLimits(); */\n    }\n\n    function applySourceProfile()")), "charge completion must read back");

// A transient read failure must clear on the next successful read. A
// write refusal belongs to the user action and survives that readback.
function verifyChargeReadRecovery(source) {
    for (const refusedWrite of [false, true]) {
        const scope = {
            Logic: load(file), chargeFailure: "none", chargePending: false,
            chargeDevice: { path: "/org/freedesktop/UPower/devices/battery_BAT0", enabled: true, end: 80 },
            chargeCandidate: null, chargeQueue: [], chargeReadStale: false,
            chargeReadingPath: "/org/freedesktop/UPower/devices/battery_BAT0",
            chargeWriter: { running: false },
            chargeErrors: { text: "GDBus.Error:org.freedesktop.DBus.Error.NoReply: daemon restarted during read" },
            chargeOutput: { text: "({'Type': <uint32 2>, 'PowerSupply': <true>, 'IsPresent': <true>, 'ChargeThresholdSupported': <true>, 'ChargeThresholdEnabled': <true>, 'ChargeEndThreshold': <uint32 80>},)" },
            batteryRead: null, batteryCandidate: null, settleSleep() {}, readChargeLimits() {}, console: { warn() {} }
        };
        scope.root = scope;
        vm.createContext(scope);
        for (const name of ["finishChargeRead", "finishChargeWrite"]) {
            const method = source.match(new RegExp("    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?\\n    \\}"));
            assert.ok(method, "charge recovery method is readable: " + name);
            vm.runInContext(method[0], scope);
        }
        const view = source.match(/readonly property var chargeLimit: ([^\n]+)/);
        assert.ok(view, "the service charge-limit binding is readable");
        const reading = () => vm.runInContext(view[1], scope);
        if (refusedWrite) {
            scope.chargePending = true;
            scope.finishChargeWrite(1);
        }
        const refusal = refusedWrite ? reading().problem : "";
        scope.finishChargeRead(1);
        assert.equal(reading().enabled, true, "a failed read retains the last system state");
        assert.ok(reading().problem.length > 0, "a failed read reports unavailable feedback");
        scope.finishChargeRead(0);
        assert.equal(reading().problem, refusal, "a successful read clears read feedback and retains only a write refusal");
        assert.equal(reading().enabled, true, "fresh readback retains the system state");
    }
}
verifyChargeReadRecovery(service);
const readRecoveryNeedle = 'if (chargeFailure === "read") chargeFailure = "none";';
assert.equal(service.split(readRecoveryNeedle).length, 2, "read recovery control replaces one completion");
assert.throws(() => verifyChargeReadRecovery(service.replace(readRecoveryNeedle, "/* " + readRecoveryNeedle + " */")), "fresh readback must clear stale read feedback");

// Execute the service's sleep and history methods over injected times. The
// sandbox row proves the signals, the D-Bus call and the file.
function serviceScope(names, members) {
    const scope = Object.assign({ Logic: load(file), warnings: [], reports: [] }, members);
    scope.console = { warn: line => scope.warnings.push(line) };
    scope.report = (key, value) => scope.reports.push([key, value]);
    scope.root = scope;
    vm.createContext(scope);
    for (const name of names) {
        const method = service.match(new RegExp("    function " + name + "\\([^\\n]*\\) \\{[\\s\\S]*?\\n    \\}"));
        assert.ok(method, "service method is readable: " + name);
        vm.runInContext(method[0], scope);
    }
    return scope;
}
{
    const night = at(1), wake = at(8);
    const earlier = { ended: at(-20), seconds: 3600, used: 2 };
    const steps = {
        start: scope => scope.sleepStarted(night),
        wake: scope => scope.sleepEnded(wake),
        soon: scope => scope.sleepEnded(night + 60),
        read: scope => { scope.batteryRead = { path: BATTERY_PATH, energy: 30, energyFull: 50, state: 2, updated: wake + 1 }; scope.settleSleep(); }
    };
    for (const [label, order, batteries, want, energyFull = 50] of [
        ["the wake, then UPower's reading", ["start", "wake", "read"], 1, { ended: wake, seconds: 25200, used: 4 }],
        ["UPower's reading, then the wake", ["start", "read", "wake"], 1, { ended: wake, seconds: 25200, used: 4 }],
        ["a second wake signal", ["start", "soon", "wake", "read"], 1, earlier],
        ["a short sleep", ["start", "soon", "read"], 1, earlier],
        ["a wake whose sleep the shell never saw", ["wake", "read"], 1, earlier],
        ["two batteries", ["start", "wake", "read"], 2, earlier],
        ["no full energy at the start", ["start", "wake", "read"], 1, earlier, 0]
    ]) {
        const scope = serviceScope(["sleepStarted", "sleepEnded", "settleSleep"], {
            systemBattery: batteries === 1 ? {} : null, sleep: null, lastSleep: earlier, lastSleepWriter: { running: false },
            batteryRead: { path: BATTERY_PATH, energy: 32, energyFull: energyFull, state: 2, updated: night - 30 }
        });
        for (const step of order) steps[step](scope);
        same(scope.lastSleep, want, "last sleep: " + label);
        same(scope.lastSleepWriter.running ? scope.Logic.lastSleepRead(scope.lastSleepWriter.environment.VGS_LAST_SLEEP) : null, want === earlier ? null : want,
            "last sleep: the file is written only after a sleep that counts: " + label);
    }
}
for (const [label, wanted, code, text, reads, state, warnings] of [
    ["an open flyout gets the day", BATTERY_PATH, 0, historyReply([[-60, 50, 2]]), 0, "ready", []],
    ["a closed flyout gets nothing", "", 0, historyReply([[-60, 50, 2]]), 0, null, []],
    ["another battery is read again", BATTERY_PATH + "x", 0, historyReply([[-60, 50, 2]]), 1, null, []],
    ["a refused call reports its exit alone", BATTERY_PATH, 1, "", 0, "failed", ["power: battery history read exit=1"]]
]) {
    let read = 0;
    const scope = serviceScope(["finishHistory"], { historyPath: wanted, historyReader: {}, battery: { level: 50 }, readHistory: () => { read++; } });
    scope.finishHistory(BATTERY_PATH, code, text);
    assert.equal(read, reads, "finishHistory: " + label);
    same(scope.reports.map(([key, value]) => [key, value.state]), state === null ? [] : [["batteryHistory", state]], "finishHistory: " + label);
    same(scope.warnings, warnings, "finishHistory: " + label);
}

// Execute the Overlay's own JavaScript methods and frame callback, with
// its ElapsedTimer and action IPC supplied by the test boundary. The nested
// row separately checks Qt's input and rendering wiring.
function verifyHoldFrames(source) {
    const logic = load(file);
    let at = 37.4;
    const actions = [];
    const scope = {
        Logic: logic, clock: { elapsedNs: () => at * 1e6 },
        hold: logic.holdIdle(), fill: 0, selected: "reboot", offered: ["reboot"],
        list: { activeFocus: true }, dismiss() {},
        shell: { ipc: { call: (_method, action) => { actions.push([at, action, scope.fill]); return "ok"; } } }
    };
    scope.root = scope;
    vm.createContext(scope);
    for (const name of ["now", "startHold", "releaseHold", "cancelHold", "resetHold", "due"]) {
        const method = source.match(new RegExp("    function " + name + "\\([^\\n]*\\) \\{(?:[^\\n]*\\}|[\\s\\S]*?\\n    \\})"));
        assert.ok(method, "Overlay method is readable: " + name);
        vm.runInContext(method[0], scope);
    }
    const frame = source.match(/FrameAnimation \{\s*running:[^\n]*\n\s*onTriggered: ([^\n]*)/);
    assert.ok(frame, "Overlay frame callback is readable");
    scope.startHold("key:32", "reboot");
    assert.equal(scope.hold.start, at, "the press starts its clock immediately");
    assert.equal(scope.fill, 0, "the fill starts at the press");
    for (const offset of [16, 1000, 1999.9, 2000, 2016]) {
        at = 37.4 + offset;
        vm.runInContext(frame[1], scope);
        assert.ok(Math.abs(scope.fill - Math.min(1, offset / 2000)) < 1e-10, "the actual frame reads press time: " + offset);
        assert.equal(actions.length, offset < 2000 ? 0 : 1, "action and fill finish on the same due frame: " + offset);
    }
    same(actions, [[2037.4, "reboot", 1]], "a full fill never waits another frame for its action");
    for (const cancellation of ["release", "focus", "escape"]) {
        scope.resetHold();
        scope.list.activeFocus = true;
        at = 4000;
        scope.startHold("key:32", "reboot");
        at = 5000;
        if (cancellation === "release") scope.releaseHold("key:32");
        else if (cancellation === "focus") scope.list.activeFocus = false;
        else scope.cancelHold();
        at = 6000;
        vm.runInContext(frame[1], scope);
        assert.equal(actions.length, 1, cancellation + " before the deadline fires nothing");
        assert.equal(scope.fill, 0, cancellation + " clears the fill");
    }
}
const overlay = fs.readFileSync(path.join(path.dirname(file), "Overlay.qml"), "utf8");
verifyHoldFrames(overlay);
for (const [label, needle, replacement] of [
    ["a fill-only frame cannot leave the action on a later timer", "onTriggered: root.due()", "onTriggered: root.fill = Logic.holdProgress(root.hold, root.now())"],
    ["the frame's fill cannot start late", "fill = Logic.holdProgress(hold, at);", "fill = Logic.holdProgress(hold, at - 100);"]
]) {
    assert.equal(overlay.split(needle).length, 2, "frame control must replace one operation: " + label);
    assert.throws(() => verifyHoldFrames(overlay.replace(needle, replacement)), undefined, label);
}

const CONTROLS = [
    ["HID batteries never offer charging control", "fields.PowerSupply !== \"true\"", "false"],
    ["unsupported batteries offer no control", "fields.ChargeThresholdSupported !== \"true\"", "false"],
    ["the hold is exactly 2000 ms, not less", "var HOLD_MS = 2000;", "var HOLD_MS = 1999;"],
    ["the hold is exactly 2000 ms, not more", "var HOLD_MS = 2000;", "var HOLD_MS = 3000;"],
    ["a release ends the hold", "if (hold.phase === \"holding\") return source === hold.source ? holdIdle() : hold;", "if (hold.phase === \"holding\") return hold;"],
    ["a cancel fires nothing", "if (hold.phase === \"holding\") return { phase: \"spent\", held: [hold.source], fired: false };", "if (false) return { phase: \"spent\", held: [hold.source], fired: false };"],
    ["a repeated press keeps the start", "return source === hold.source ? hold : { phase: \"spent\", held: [hold.source, source], fired: false };", "return source === hold.source ? { phase: \"holding\", action: hold.action, source: source, start: now } : { phase: \"spent\", held: [hold.source, source], fired: false };"],
    ["a second source cancels the hold", "return source === hold.source ? hold : { phase: \"spent\", held: [hold.source, source], fired: false };", "return hold;"],
    ["every held source is released before a fresh hold", "return held.length === 0 ? holdIdle() : { phase: \"spent\", held: held, fired: hold.fired };", "return holdIdle();"],
    ["no selection starts no hold", "return action === \"\" ? hold : { phase: \"holding\"", "return false ? hold : { phase: \"holding\""],
    ["the fill is linear in the time held", "Math.max(0, (now - hold.start) / HOLD_MS)", "Math.max(0, Math.sqrt((now - hold.start) / HOLD_MS))"],
    ["a refusal clears a fired fill", "if (hold.phase === \"spent\") return { phase: \"spent\", held: hold.held, fired: false };", "if (false) return hold;"],
    ["a log out read needs a session id", "/^\\(<\\('[^']+', objectpath", "/^\\(<\\('[^']*', objectpath"],
    ["switch user needs a seat path", "if (/^(\\/[A-Za-z0-9_]+)+$/.test(String(seatPath)))", "if (true)"],
    ["switch user needs CanSwitch true", "if (judge === \"true\") return code === 0 && /^\\(<true>,\\)\\s*$/.test(String(text));", "if (judge === \"true\") return code === 0;"],
    ["a pass with no answer is failed", "if (!answered) return { state: \"failed\", offered: [] };", "if (false) return { state: \"failed\", offered: [] };"],
    ["each failure kind has its own message", "unavailable: \"This action is unavailable. Open the power menu to see what is available.\",", "unavailable: \"Another power action is still running. Wait for it to finish.\","],
    ["an unknown failure kind is refused", "if (!hasOwn(messages, kind)) throw", "if (false) throw"],
    ["the menu offers only allowed actions", "return allowed[action.id] === true; })\n        .map(function (action) { return action.id; })", "return true; })\n        .map(function (action) { return action.id; })"],
    ["sleep capability needs yes", "return code === 0 && /^\\('yes',\\)\\s*$/.test(String(text));", "return code === 0;"],
    ["sleep request needs the selected capability", "entry !== undefined && allowed[action] === true ? entry.method", "entry !== undefined ? entry.method"],
    ["gamepad wake is disabled", "return { state: \"supported\", current: fields.WakeAllowed === \"true\", allowed: allowed };", "return { state: \"supported\", current: fields.WakeAllowed === \"true\", allowed: true };"],
    ["one notice per threshold latches low", "if (!next.low) out.push({ threshold: \"low\", urgency: \"normal\", level: n });\n        next.low = true;", "if (!next.low) out.push({ threshold: \"low\", urgency: \"normal\", level: n });\n        next.low = false;"],
    ["source change applies the new source", "var key = onBattery === true ? \"batteryProfile\" : \"chargerProfile\";", "var key = onBattery === true ? \"chargerProfile\" : \"chargerProfile\";"],
    ["charging reads the device state", "return onBattery !== true && device.state === STATE.Charging;", "return onBattery !== true;"],
    ["battery present needs a laptop battery", "return !!(device && device.isPresent === true && device.isLaptopBattery === true);", "return !!(device && device.isPresent === true);"],
    ["a profile the daemon does not offer falls back", "return choices.indexOf(name) === -1 ? PROFILE.balanced : name;", "return name;"],
    ["the choices are the daemon's Profiles alone", "var list = /'Profiles': <\\[(.*?)\\]>/.exec(source);", "var list = [source, source];"],
    ["an active profile outside the choices is unavailable", "if (active === null || choices.indexOf(active[1]) === -1)", "if (active === null)"],
    ["critical at start latches low", "        next.critical = true;\n        next.low = true;\n    } else if (n <= low) {", "        next.critical = true;\n        next.low = false;\n    } else if (n <= low) {"],
    ["a level bounce does not rearm low", "    if (discharging !== true) return { notices: out, latch: latchInitial() };\n    if (batteryCritical(level, discharging, criticalThreshold)) {", "    if (discharging !== true) return { notices: out, latch: latchInitial() };\n    if (n > low) next.low = false;\n    if (batteryCritical(level, discharging, criticalThreshold)) {"],
    ["the critical notice is danger", "tone: critical ? \"danger\" : \"warning\",", "tone: \"warning\","],
    ["each notice state has its own title", "title: critical ? \"Battery critical\" : \"Battery low\",", "title: \"Battery low\","],
    ["a bar pick with no battery remembers nothing", "if (batteryPresent !== true) return \"\";", "if (false) return \"\";"],
    ["a bar pick remembers the current source's profile", "return onBattery === true ? \"batteryProfile\" : \"chargerProfile\";\n}", "return \"chargerProfile\";\n}"],
    ["a source change with no battery applies nothing", "return { state: { ready: true, onBattery: onBattery === true }, apply: batteryPresent === true };", "return { state: { ready: true, onBattery: onBattery === true }, apply: true };"],
    ["off writes none", "    off: \"none\"\n", "    off: \"ignore\"\n"],
    ["the first pass waits for the setting on", "return { present: false, wired: \"\", written: false, chosen: chosen === true };", "return { present: false, wired: \"\", written: null, chosen: chosen === true };"],
    ["the state keeps the setting the last pass wrote", "written: write ? reading.on : previous.written", "written: reading.on"],
    ["a device change waits for a chosen value", "(previous.chosen && moved)", "moved"],
    ["a restart restores the chosen marker", "chosen: chosen === true", "chosen: false"],
    ["a wired list keeps the wired rows alone", "fields.length === 2 && fields[0] !== \"\" && fields[1] === \"802-3-ethernet\"", "fields.length === 2 && fields[0] !== \"\""],
    ["first ready source reading does not apply", "if (state.ready !== true) return { state: { ready: true, onBattery: onBattery === true }, apply: false };", "if (state.ready !== true) return { state: { ready: true, onBattery: onBattery === true }, apply: true };"],
    ["a battery hides the bar's profile item", "var profileShown = profile.available === true && (battery.present !== true || barProfile === true);", "var profileShown = profile.available === true;"],
    ["barProfile shows the bar's profile item beside a battery", "var profileShown = profile.available === true && (battery.present !== true || barProfile === true);", "var profileShown = profile.available === true && battery.present !== true;"],
    ["no battery shows the bar's profile item whatever barProfile says", "var profileShown = profile.available === true && (battery.present !== true || barProfile === true);", "var profileShown = profile.available === true && barProfile === true;"],
    ["the cup leads the battery item", "batteryShown ? \"battery\" : profileShown ? \"profile\" : \"alone\"", "profileShown ? \"profile\" : batteryShown ? \"battery\" : \"alone\""],
    ["the cup stands alone where no item shows", "shown: batteryShown || profileShown || awake === true,", "shown: batteryShown || profileShown,"],
    ["only a discharging battery is critical", "    return discharging === true\n        &&", "    return true\n        &&"],
    ["only a discharging battery view discharges", "battery.present === true && battery.state === \"discharging\");", "battery.present === true && true);"],
    ["the critical level itself is critical", "<= Math.max(0, Math.round(Number(criticalThreshold)))", "< Math.max(0, Math.round(Number(criticalThreshold)))"],
    ["the critical reading rounds the level", "&& Math.max(0, Math.round(Number(level))) <=", "&& Number(level) <="]
];

const source = fs.readFileSync(file, "utf8");
const controlRoot = fs.mkdtempSync(path.join(os.tmpdir(), "test-power-logic-controls-"));
try {
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        const mutant = path.join(controlRoot, "PowerLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        let failed = false;
        try {
            verify(load(mutant));
        } catch (e) {
            failed = true;
        }
        assert.ok(failed, `control "${label}": the suite passed on the mutated logic`);
    }
    const wakeHelper = /function isPrepareForSleepResume\(line\)\s*\{[\s\S]*?\n\}/g;
    const wakeMatches = [...source.matchAll(wakeHelper)];
    assert.equal(wakeMatches.length, 1, "control \"resume line is classified\": the helper body must occur once");
    const wakeMutant = path.join(controlRoot, "PowerLogic-resume-mutant.js");
    fs.writeFileSync(wakeMutant, source.replace(wakeHelper, "function isPrepareForSleepResume(line) {\n    return true;\n}"));
    let wakeFailed = false;
    try {
        verify(load(wakeMutant));
    } catch (e) {
        wakeFailed = true;
    }
    assert.ok(wakeFailed, "control \"resume line is classified\": the suite passed when every line was treated as a resume");
} finally {
    fs.rmSync(controlRoot, { recursive: true, force: true });
}
console.log(`test-power-logic: ok controls=${CONTROLS.length + 1}`);
