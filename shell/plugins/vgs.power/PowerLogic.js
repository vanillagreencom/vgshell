.pragma library

// Pure decisions for vgs.power: whether the display device is a laptop
// battery, the battery and profile view published as plugin status, icon
// bands, time text, profile mapping, low-battery latches and the
// discharging and critical readings they share with Stay awake's end, the
// profile to apply when the power source changes, the setting a bar pick
// remembers, Wake on LAN's value, connection list and write rule, the
// power menu's availability reads, offers and confirmation hold, Stay
// awake's durations and time left, the battery's health, the hours of its
// charge history and what the last sleep on battery used.
// QML owns UPower, the gdbus and nmcli runs that reach the power profiles
// daemon and NetworkManager, settings writes, IPC and notices.

var PROFILE = {
    saver: "power-saver",
    balanced: "balanced",
    performance: "performance"
};

var STATE = {
    Unknown: 0,
    Charging: 1,
    Discharging: 2,
    Empty: 3,
    FullyCharged: 4,
    PendingCharge: 5,
    PendingDischarge: 6
};

function hasOwn(object, key) {
    return object !== null && typeof object === "object" && Object.prototype.hasOwnProperty.call(object, key);
}

function levelOf(device) {
    if (device === null || device === undefined) return 0;
    return Math.max(0, Math.min(100, Math.round(Number(device.percentage || 0) * 100)));
}

function batteryPresent(device) {
    return !!(device && device.isPresent === true && device.isLaptopBattery === true);
}

function stateName(state) {
    switch (state) {
    case STATE.Charging: return "charging";
    case STATE.Discharging: return "discharging";
    case STATE.Empty: return "empty";
    case STATE.FullyCharged: return "fully-charged";
    case STATE.PendingCharge: return "pending-charge";
    case STATE.PendingDischarge: return "pending-discharge";
    default: return "unknown";
    }
}

function charging(device, onBattery) {
    if (!batteryPresent(device)) return false;
    return onBattery !== true && device.state === STATE.Charging;
}

function batteryView(device, onBattery) {
    var present = batteryPresent(device);
    return {
        present: present,
        level: present ? levelOf(device) : 0,
        charging: present ? charging(device, onBattery) : false,
        state: present ? stateName(device.state) : "absent",
        secondsToEmpty: present ? Math.max(0, Math.round(Number(device.timeToEmpty || 0))) : 0,
        secondsToFull: present ? Math.max(0, Math.round(Number(device.timeToFull || 0))) : 0
    };
}

// UPower's EnumerateDevices reply, as gdbus prints its object-path array.
// The display device is a composite reading, never a threshold target.
// https://upower.freedesktop.org/docs/UPower.html
function chargeDevicePaths(text) {
    var paths = [];
    var source = String(text), match;
    var pattern = /'(\/org\/freedesktop\/UPower\/devices\/[A-Za-z0-9_]+)'/g;
    while ((match = pattern.exec(source)) !== null)
        if (match[1] !== "/org/freedesktop/UPower/devices/DisplayDevice" && paths.indexOf(match[1]) === -1) paths.push(match[1]);
    return paths;
}

function chargeSignal(line) {
    var text = String(line);
    return /^\/org\/freedesktop\/UPower(?:\/[A-Za-z0-9_]+)*: (?:org\.freedesktop\.UPower\.Device(?:Added|Removed)|org\.freedesktop\.DBus\.Properties\.PropertiesChanged) /.test(text)
        || text.indexOf("The name org.freedesktop.UPower ") === 0;
}

// Device names are untrusted strings. Strip their values before reading
// primitive properties, and ignore nested dictionaries and variants.
function dbusProperties(text, names) {
    var source = String(text).replace(/'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"/g, function (token) {
        return token[0] === "'" && names.indexOf(token.slice(1, -1)) !== -1 ? token : "''";
    });
    if (!/^\(\{[\s\S]*\},\)\s*$/.test(source)) return null;
    var fields = {}, depth = 0, match;
    var tokens = /[{}]|'([A-Za-z]+)': <([^<>]*)>/g;
    while ((match = tokens.exec(source)) !== null) {
        if (match[0] === "{") depth++;
        else if (match[0] === "}") depth--;
        else if (depth === 1) fields[match[1]] = match[2];
    }
    return fields;
}

// The named properties of a present system battery's GetAll reply, or null.
// UPower defines laptop batteries as Type=2 and PowerSupply=true; HID
// batteries may also have Type=2.
// https://upower.freedesktop.org/docs/Device.html
function systemBattery(text, names) {
    var fields = dbusProperties(text, ["Type", "PowerSupply", "IsPresent"].concat(names));
    return fields === null || fields.Type !== "uint32 2" || fields.PowerSupply !== "true" || fields.IsPresent !== "true" ? null : fields;
}

// Only a system battery with the threshold API is eligible. A missing end
// threshold means firmware chooses the limit, so it must never become an
// invented percentage.
function chargeDevice(text, path) {
    var fields = systemBattery(text, ["ChargeThresholdSupported", "ChargeThresholdEnabled", "ChargeEndThreshold"]);
    if (fields === null || fields.ChargeThresholdSupported !== "true") return null;
    if (fields.ChargeThresholdEnabled !== "true" && fields.ChargeThresholdEnabled !== "false") return null;
    var end = /^uint32 ([0-9]+)$/.exec(fields.ChargeEndThreshold || "");
    var value = end === null ? 0 : Number(end[1]);
    return { path: path, enabled: fields.ChargeThresholdEnabled === "true", end: value > 0 && value <= 100 ? value : 0 };
}

function chargeLimitView(device, pending, problem) {
    return { supported: device !== null, enabled: device !== null && device.enabled,
        end: device === null ? 0 : device.end, pending: pending === true, problem: String(problem || "") };
}

function chargeLimitHint(limit) {
    return limit.end > 0 ? "Stops at " + limit.end + "%" : "The battery decides when to stop";
}

function chargeServiceAbsent(stderr) {
    return /org\.freedesktop\.DBus\.Error\.(?:ServiceUnknown|NameHasNoOwner)\b/.test(String(stderr));
}

function chargeProblemText(failure) {
    switch (failure) {
    case "none": return "";
    case "read": return "VGS could not read the charge limit. The switch may be out of date. VGS checks again when the battery reports a change.";
    case "write": return "VGS could not change the charge limit. It could not tell why. Use the switch to try again.";
    default: throw new Error("power: charge-failure=" + JSON.stringify(failure));
    }
}

// The one system battery of Quickshell's device list, or null: health, the
// chart and the last sleep each describe one battery, so a computer with
// two shows none of them.
function soleBattery(devices) {
    var found = devices.filter(batteryPresent);
    return found.length === 1 ? found[0] : null;
}

// Quickshell 0.3.1 reads UPower's Capacity as healthPercentage, 0 to 100,
// and healthSupported is false while it is 0:
// https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.UPower/UPowerDevice
function batteryHealth(device) {
    return device !== null && device.healthSupported === true ? Math.min(100, Math.round(device.healthPercentage)) : null;
}

// The path of a present system battery and what a sleep is judged on, from
// its GetAll reply, or null for any other device. Energy is in Wh and
// UpdateTime, `updated`, in epoch seconds.
function batteryReading(text, path) {
    var fields = systemBattery(text, ["Energy", "EnergyFull", "State", "UpdateTime"]);
    if (fields === null) return null;
    var number = function (key) { return Number(String(fields[key]).replace(/^uint(?:32|64) /, "")); };
    return { path: path, energy: number("Energy"), energyFull: number("EnergyFull"), state: number("State"), updated: number("UpdateTime") };
}

// Whether READING, a batteryReading or null, can judge a sleep. UPower
// 1.91.6 answers EnergyFull 0 where the driver has neither energy_full nor
// charge_full (src/linux/up-device-supply-battery.c), and still keeps that
// battery's charge history.
function energyKnown(reading) {
    return reading !== null && isFinite(reading.energy) && reading.energyFull > 0 && isFinite(reading.updated);
}

var HOUR = 3600;
var HISTORY_HOURS = 24;
// A steady level adds no point, so the window's first hours take their
// level from an older one: ask for 30 days, of which UPower answers 95%.
// The reply comes from its list in memory; seven days is the age limit of
// its file alone. Once a reply would hold as many points as the last
// argument, about 350 for each day, UPower averages those that are a few
// minutes apart (up_history_set_charge_data, up_history_copy_array_timespan,
// up_history_array_to_file and up_history_array_limit_resolution in
// src/up-history.c, UPower 1.91.6).
var HISTORY_ARGUMENTS = ["charge", "2592000", "10000"];

// The points of GetHistory's reply as gdbus prints it,
// ([(uint32 TIME, LEVEL, uint32 STATE), (TIME, LEVEL, STATE), ...],), by
// time, in whole percent; null for any other text. UPower adds a zero
// point of state 0 at each start of the daemon (up_history_load_data),
// which is no reading.
function historyPoints(text) {
    var points = [];
    var rest = String(text).replace(/\((?:uint32 )?(\d+), (\d+(?:\.\d+)?), (?:uint32 )?(\d+)\)(?:, )?/g, function (point, time, level, state) {
        if (Number(state) !== STATE.Unknown) points.push({ time: Number(time), level: Math.round(Number(level)) });
        return "";
    });
    if (!/^\((?:@a\(udu\) )?\[\],\)\s*$/.test(rest)) return null;
    return points.sort(function (a, b) { return a.time - b.time; });
}

// The last 24 hours of the local clock from POINTS, with LEVEL, the level
// at NOW in epoch seconds, as the newest point: `start` is the first
// hour's epoch second and the last value is the hour NOW is in. An hour
// takes its last point. An hour with none keeps the level before it while
// the next point is at most 1% away; past a larger step nobody read the
// level in between, and the hour is null.
function historyView(points, level, now) {
    if (points === null) return { state: "failed" };
    var hour = new Date(now * 1000).setMinutes(0, 0, 0) / 1000;
    var known = points.filter(function (point) { return point.time < now; });
    if (known.length === 0 || known[0].time >= hour) return { state: "empty" };
    known.push({ time: now, level: level });
    var start = hour - (HISTORY_HOURS - 1) * HOUR;
    var values = [], last = -1;
    for (var i = 0; i < HISTORY_HOURS; i++) {
        var from = start + i * HOUR;
        while (last + 1 < known.length && known[last + 1].time < from + HOUR) last++;
        var held = last >= 0 && (known[last].time >= from || Math.abs(known[last + 1].level - known[last].level) <= 1);
        values.push(held ? known[last].level : null);
    }
    return { state: "ready", start: start, values: values };
}

// The words for one hour of a ready view, "" for none. CLOCK writes epoch
// milliseconds as the shell's clock time.
function historyHourText(view, index, clock) {
    if (view === null || view.state !== "ready" || index < 0 || index >= view.values.length) return "";
    var from = view.start + index * HOUR;
    var until = index === view.values.length - 1 ? "now" : clock((from + HOUR) * 1000);
    var level = view.values[index];
    return clock(from * 1000) + " to " + until + ", " + (level === null ? "no reading" : level + "%");
}

// Shorter sleeps say nothing about what a night costs.
var SLEEP_MIN = 300;
// UPower reads the battery when the same logind signal reaches it, so its
// reading can be older than the moment VGS hears of the wake. A sleep that
// counts is longer than this, so no reading from before it passes.
var WAKE_SLACK = 60;

// SLEEP is null or { started, ended, before }: epoch seconds, `ended` 0
// while the computer sleeps, and the batteryReading its start found.
// READING is the newest one. Answers the sleep still to settle, or null,
// and the record of one that settled as use, or null. A sleep counts when
// the battery discharged at both ends and holds no more energy after it.
// `used` is in points of a full battery, whatever the level says.
function sleepSettled(sleep, reading) {
    if (sleep === null || sleep.ended === 0 || !energyKnown(reading) || reading.updated < sleep.ended - WAKE_SLACK) return { sleep: sleep, record: null };
    var seconds = sleep.ended - sleep.started;
    var before = sleep.before;
    if (seconds < SLEEP_MIN || before.state !== STATE.Discharging || reading.state !== STATE.Discharging || reading.energy > before.energy)
        return { sleep: null, record: null };
    return { sleep: null, record: { ended: sleep.ended, seconds: seconds, used: (before.energy - reading.energy) / reading.energyFull * 100 } };
}

// The record of last-sleep.json, sleepSettled's as JSON, or null for text
// that holds no sleep that counts.
function lastSleepRead(text) {
    var record;
    try {
        record = JSON.parse(text);
    } catch (e) {
        return null;
    }
    var within = function (key, least, most) { return hasOwn(record, key) && typeof record[key] === "number" && record[key] >= least && record[key] <= most; };
    return within("ended", 1, Infinity) && within("seconds", SLEEP_MIN, Infinity) && within("used", 0, 100) ? record : null;
}

function lastSleepUse(record) {
    var used = Math.round(record.used);
    return durationWords(record.seconds) + ", used " + (used === 0 ? "under 1" : used) + "%";
}

// CLOCK and MOMENT are the shell's wordings of epoch milliseconds: the
// clock time alone, and the day with it for a moment before yesterday.
function lastSleepEnd(record, now, clock, moment) {
    var ended = record.ended * 1000;
    var today = new Date(now).setHours(0, 0, 0, 0);
    if (ended >= today) return "Ended today at " + clock(ended);
    if (ended >= new Date(today).setDate(new Date(today).getDate() - 1)) return "Ended yesterday at " + clock(ended);
    return "Ended " + moment(ended, now);
}

function validProfile(name) {
    return name === PROFILE.saver || name === PROFILE.balanced || name === PROFILE.performance;
}

function profileWriteProblem(failedProfile) {
    return failedProfile ? "VGS could not change the power profile. It could not tell why. Check the active profile and try again." : "";
}

function profileProblem(reply) {
    if (validProfile(reply)) return "";
    if (reply === "refused: profile=unavailable") return "VGS could not read the power profiles. Open Plugins to check the power profiles service.";
    if (/^refused: profile=\S+ reason=unavailable$/.test(reply)) return "This profile is no longer available. Choose another profile.";
    return "VGS could not set the power profile. It could not tell why. Try again.";
}

function setupProblem(reply, feature) {
    if (reply === "ok" || reply === "satisfied") return "";
    if (/^refused: notices=full limit=\d+$/.test(reply)) return "Close an open setup notice and try again.";
    if (/^refused: tui=\S+ reason=busy-other$/.test(reply)) return "Finish the open window first, then try again.";
    if (reply === "refused: action=diskSleep reason=not-offered") return "Disk sleep setup is no longer offered. Open Plugins to check again.";
    return "VGS could not open setup for " + feature + ". It could not tell why. Try again.";
}

function availableProfile(name, choices) {
    return choices.indexOf(name) === -1 ? PROFILE.balanced : name;
}

// The profile view from TEXT, the daemon's reply to Properties.GetAll as
// gdbus prints it, GVariant text such as
// ({'ActiveProfile': <'balanced'>, 'Profiles': <[{'Profile': <'power-saver'>, 'Driver': <'x'>}, ...]>, ...},).
// The choices are the daemon's Profiles in its order, less a name outside
// the three its interface defines. Profiles are available while the active
// one is among them; any other text, an empty one for a failed read
// included, is the unavailable view.
function profileView(text) {
    var source = String(text || "");
    var active = /'ActiveProfile': <'([^']*)'>/.exec(source);
    var list = /'Profiles': <\[(.*?)\]>/.exec(source);
    var choices = [];
    var entry = /'Profile': <'([^']*)'>/g;
    var found;
    while (list !== null && (found = entry.exec(list[1])) !== null)
        if (validProfile(found[1]) && choices.indexOf(found[1]) === -1) choices.push(found[1]);
    if (active === null || choices.indexOf(active[1]) === -1)
        return { available: false, active: PROFILE.balanced, choices: [] };
    return { available: true, active: active[1], choices: choices };
}

// VIEW with NAME as its active profile.
function profileMarked(view, name) {
    return { available: view.available, active: name, choices: view.choices };
}

function batteryIcon(level, isCharging) {
    if (isCharging) return "battery-charging";
    if (level <= 10) return "battery-warning";
    if (level < 35) return "battery-low";
    if (level < 80) return "battery-medium";
    return "battery-full";
}

function profileIcon(profile) {
    if (profile === PROFILE.saver) return "leaf";
    if (profile === PROFILE.performance) return "zap";
    return "gauge";
}

function profileLabel(profile) {
    if (profile === PROFILE.saver) return "Power saver";
    if (profile === PROFILE.performance) return "Performance";
    return "Balanced";
}

function stateLabel(battery) {
    return stateView(battery).label;
}

function stateView(battery) {
    if (!battery || battery.present !== true) return { label: "No battery", icon: "battery", tone: "textMuted" };
    if (battery.state === "fully-charged") return { label: "Fully charged", icon: batteryIcon(100, false), tone: "success" };
    if (battery.charging) return { label: "Charging", icon: batteryIcon(battery.level, true), tone: "accent" };
    if (battery.state === "discharging") return { label: "On battery", icon: batteryIcon(battery.level, false), tone: "textMuted" };
    if (battery.state === "pending-charge") return { label: "Plugged in, not charging", icon: "battery-warning", tone: "warning" };
    return { label: "Battery present", icon: "battery", tone: "textMuted" };
}

function timeText(battery) {
    if (!battery || battery.present !== true) return "";
    if (battery.state === "discharging") return durationText(battery.secondsToEmpty, "left");
    if (battery.charging) return durationText(battery.secondsToFull, "to full");
    return "";
}

function durationText(seconds, suffix) {
    var text = durationWords(seconds);
    return text === "" ? "" : text + " " + suffix;
}

function durationWords(seconds) {
    var minutes = Math.round(Math.max(0, Number(seconds || 0)) / 60);
    if (minutes <= 0) return "";
    var hours = Math.floor(minutes / 60);
    var rest = minutes % 60;
    return hours > 0 ? hours + " h" + (rest > 0 ? " " + rest + " min" : "") : rest + " min";
}

// The bar shows the profile item where there is no battery, and beside the
// battery only while the `barProfile` setting is on; the flyout still
// shows and changes the profile either way. While Stay awake is on, the
// cup is the first shown item's icon, or stands alone where neither
// shows.
var CUP = "coffee";
function widgetView(power, barProfile) {
    var battery = power && power.battery ? power.battery : { present: false };
    var profile = power && power.profile ? power.profile : { available: false, active: PROFILE.balanced };
    var awake = power && power.stayAwake && power.stayAwake.active === true;
    var parts = [];
    if (battery.present === true) parts.push(String(battery.level) + "% " + stateLabel(battery));
    if (profile.available === true) parts.push(profileLabel(profile.active));
    var batteryShown = battery.present === true;
    var profileShown = profile.available === true && (battery.present !== true || barProfile === true);
    var cupHost = !awake ? "" : batteryShown ? "battery" : profileShown ? "profile" : "alone";
    return {
        shown: batteryShown || profileShown || awake === true,
        batteryShown: batteryShown,
        profileShown: profileShown,
        batteryIcon: cupHost === "battery" ? CUP : batteryIcon(Number(battery.level || 0), battery.charging === true),
        profileIcon: cupHost === "profile" ? CUP : profileIcon(profile.active),
        cupHost: cupHost,
        levelText: String(Number(battery.level || 0)) + "%",
        tooltip: parts.length > 0 ? parts.join(" · ") : "Stay awake",
        tooltipDetails: awake && parts.length > 0 ? ["Stay awake is on"] : []
    };
}

// Whether BATTERY, a batteryView, is a present battery discharging: the
// one reading that arms the low and critical notices and Stay awake's
// battery end. A charging, pending or absent battery is not.
function batteryDischarging(battery) {
    return !!(battery && battery.present === true && battery.state === "discharging");
}

// Whether a battery at LEVEL percent that is DISCHARGING is at or below
// the critical threshold: the reading that sends the critical notice
// (notices) and ends Stay awake.
function batteryCritical(level, discharging, criticalThreshold) {
    return discharging === true
        && Math.max(0, Math.round(Number(level))) <= Math.max(0, Math.round(Number(criticalThreshold)));
}

function latchInitial() {
    return { low: false, critical: false };
}

function notices(previous, level, discharging, lowThreshold, criticalThreshold) {
    var latch = previous && typeof previous === "object" ? previous : latchInitial();
    var next = { low: latch.low === true, critical: latch.critical === true };
    var out = [];
    var low = Math.max(0, Math.round(Number(lowThreshold)));
    var n = Math.max(0, Math.round(Number(level)));
    if (discharging !== true) return { notices: out, latch: latchInitial() };
    if (batteryCritical(level, discharging, criticalThreshold)) {
        if (!next.critical) out.push({ threshold: "critical", urgency: "critical", level: n });
        next.critical = true;
        next.low = true;
    } else if (n <= low) {
        if (!next.low) out.push({ threshold: "low", urgency: "normal", level: n });
        next.low = true;
    }
    return { notices: out, latch: next };
}

// What the notify capability sends for one of notices(): the low notice
// is a warning and the critical one danger, each titled by its state, so
// the two cards differ by the tone their icon draws in and by the title.
function noticePayload(notice) {
    var critical = notice.threshold === "critical";
    return {
        title: critical ? "Battery critical" : "Battery low",
        message: "Battery is down to " + notice.level + "%",
        tone: critical ? "danger" : "warning",
        icon: critical ? "battery-warning" : "battery-low",
        urgency: notice.urgency
    };
}

// The setting a bar pick of a profile writes, so the next change of the
// power source applies that pick again: the current source's profile
// while a battery is present, and "" with no battery. Without a battery
// a source change applies no profile (sourceObserved), so neither
// setting would ever act, and the Settings page draws neither field (the
// manifest's shownWhen).
function rememberedSetting(batteryPresent, onBattery) {
    if (batteryPresent !== true) return "";
    return onBattery === true ? "batteryProfile" : "chargerProfile";
}

// The Details line that says how Power sets the profile on this machine:
// with a battery it follows the power source, without one it keeps the
// one profile chosen from the bar. Settings draws a text value on one
// elided line with no link, so it stays short and plain.
function profileRuleText(batteryPresent) {
    return batteryPresent === true
        ? "Changes when you connect or disconnect the charger"
        : "You choose one in the bar";
}

function profileForSource(onBattery, settings, choices) {
    var key = onBattery === true ? "batteryProfile" : "chargerProfile";
    var wanted = settings && hasOwn(settings, key) ? settings[key] : PROFILE.balanced;
    return availableProfile(wanted, choices);
}

// Whether a power source reading applies the new source's profile. The
// first ready reading only records the source. A later change applies
// only while a laptop battery is present: UPower also changes OnBattery
// when a UPS is the display device (upower's up-daemon.c), and with no
// battery Settings draws neither source field and a bar pick remembers
// neither, so the bar pick stands.
function sourceObserved(previous, ready, onBattery, batteryPresent) {
    var state = previous && typeof previous === "object" ? previous : { ready: false, onBattery: false };
    if (ready !== true) return { state: state, apply: false };
    if (state.ready !== true) return { state: { ready: true, onBattery: onBattery === true }, apply: false };
    if (state.onBattery === (onBattery === true)) return { state: state, apply: false };
    return { state: { ready: true, onBattery: onBattery === true }, apply: batteryPresent === true };
}

// Wake on LAN as NetworkManager's 802-3-ethernet.wake-on-lan flags. Off is
// `none`: NetworkManager applies it as an ethtool call with no wake option,
// which turns Wake on LAN off, while `ignore` makes no call and leaves the
// network card armed. nmcli takes `none` and prints it back as `none`
// (wake_on_lan_enable in src/core/devices/nm-device-ethernet.c,
// nmp_ethtool_ioctl_set_wake_on_lan in src/libnm-platform/nmp-ethtool-ioctl.c
// and the wake-on-lan entry of src/libnmc-setting/nm-meta-setting-desc.c,
// NetworkManager 1.58.1).
var WAKE = {
    on: "magic",
    off: "none"
};

function wakeTarget(on) {
    return on === true ? WAKE.on : WAKE.off;
}

function isPrepareForSleepResume(line) {
    return typeof line === "string"
        && line === "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)";
}

function isPrepareForSleepStart(line) {
    return line === "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)";
}

// logind's Can methods return a string. Only yes authorizes an unattended
// request; challenge needs an interactive authorization dialog.
// https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html
function sleepAllowed(code, text) {
    return code === 0 && /^\('yes',\)\s*$/.test(String(text));
}

var SLEEP_ACTIONS = [
    { value: "suspend", label: "Sleep", method: "Suspend" },
    { value: "hibernate", label: "Hibernate", method: "Hibernate" },
    { value: "suspend-then-hibernate", label: "Sleep, then hibernate", method: "SuspendThenHibernate" }
];

function sleepChoices(allowed) {
    return SLEEP_ACTIONS.filter(function (action) { return allowed[action.value] === true; })
        .map(function (action) { return { value: action.value, label: action.label }; });
}

function sleepMethod(action, allowed) {
    var entry = SLEEP_ACTIONS.find(function (entry) { return entry.value === action; });
    return entry !== undefined && allowed[action] === true ? entry.method : "";
}

function sleepProblemText(kind, choices) {
    if (kind === "failed") return "The computer could not sleep. VGS could not tell why. Try again.";
    if (kind === "unavailable") return choices.length > 0
        ? "This sleep mode is unavailable. Open Sleep mode and choose another option."
        : "No sleep mode is available. Open the power menu to check again.";
    throw new Error("power: sleep failure kind=" + kind);
}

// The power menu's actions in menu order. Each id is a verb of
// `vgshell power`, which the service runs as its one route.
var POWER_ACTIONS = [
    { id: "logout", label: "Log out", icon: "log-out", failed: "Could not log out" },
    { id: "suspend", label: "Sleep", icon: "moon", failed: "Could not go to sleep" },
    { id: "hibernate", label: "Hibernate", icon: "snowflake", failed: "Could not hibernate" },
    { id: "reboot", label: "Restart", icon: "rotate-ccw", failed: "Could not restart" },
    { id: "poweroff", label: "Shut down", icon: "power-off", failed: "Could not shut down" },
    { id: "switch-user", label: "Switch user", icon: "users", failed: "Could not switch user" }
];

// The notice for an action that did not run: `busy` while another run
// holds the route, `unavailable` for an action not offered, `failed` for a
// run of the route that failed.
function actionFailurePayload(id, kind) {
    var action = POWER_ACTIONS.find(function (entry) { return entry.id === id; });
    var messages = {
        busy: "Another power action is still running. Wait for it to finish.",
        unavailable: "This action is unavailable. Open the power menu to see what is available.",
        failed: "VGS could not finish this action. It could not tell why. Try again."
    };
    if (!hasOwn(messages, kind)) throw new Error("power: action failure kind=" + kind);
    return {
        title: action === undefined ? "Could not run the power action" : action.failed,
        message: messages[kind],
        tone: "danger",
        icon: "circle-alert"
    };
}

var LOGIND = ["--system", "--dest", "org.freedesktop.login1", "--object-path", "/org/freedesktop/login1"];

// The gdbus call arguments of one availability pass, each with the key
// its answer sets and the judge that reads it. logind's Can methods
// answer for the sleep actions, reboot and power off. Log out needs the
// user's graphical session, logind's User.Display, the property
// `vgshell power logout` ends; user/self names the caller's user, and a
// shell that uwsm runs in the user manager is that user's too:
// https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html
// Switch user needs LightDM's seat, which XDG_SEAT_PATH names, to answer
// CanSwitch true; with no seat path there is nothing to ask.
// https://github.com/canonical/lightdm/blob/e06f2aed1317c82312bd45ed8af027c348933f11/src/display-manager-service.c#L410-L420
function availabilityReads(seatPath) {
    var reads = SLEEP_ACTIONS.concat([{ value: "reboot", method: "Reboot" }, { value: "poweroff", method: "PowerOff" }])
        .map(function (entry) {
            return { key: entry.value, judge: "can", args: LOGIND.concat(["--method", "org.freedesktop.login1.Manager.Can" + entry.method]) };
        });
    reads.push({ key: "logout", judge: "session", args: ["--system", "--dest", "org.freedesktop.login1",
        "--object-path", "/org/freedesktop/login1/user/self",
        "--method", "org.freedesktop.DBus.Properties.Get", "org.freedesktop.login1.User", "Display"] });
    if (/^(\/[A-Za-z0-9_]+)+$/.test(String(seatPath)))
        reads.push({ key: "switch-user", judge: "true", args: ["--system", "--dest", "org.freedesktop.DisplayManager",
            "--object-path", seatPath,
            "--method", "org.freedesktop.DBus.Properties.Get", "org.freedesktop.DisplayManager.Seat", "CanSwitch"] });
    return reads;
}

// Whether one read's reply offers its action. gdbus prints a Get reply
// as the variant it holds, `(<value>,)`; Display is a (so) pair whose
// empty id, with object path /, means no graphical session.
function readAnswer(judge, code, text) {
    if (judge === "can") return sleepAllowed(code, text);
    if (judge === "session") return code === 0 && /^\(<\('[^']+', objectpath '[^']+'\)>,\)\s*$/.test(String(text));
    if (judge === "true") return code === 0 && /^\(<true>,\)\s*$/.test(String(text));
    throw new Error("power: read judge=" + judge);
}

// The menu's published reading: `checking` before the first pass ends,
// `failed` when no read of the last pass answered, else `ready` with the
// offered action ids in menu order.
function actionsView(passes, answered, allowed) {
    if (passes === 0) return { state: "checking", offered: [] };
    if (!answered) return { state: "failed", offered: [] };
    return { state: "ready", offered: POWER_ACTIONS.filter(function (action) { return allowed[action.id] === true; })
        .map(function (action) { return action.id; }) };
}

// The confirmation hold of the power menu. An action fires only after
// HOLD_MS of one continuous hold: a press of a source, a key or the
// pointer, on the selected offered action. Its phases:
//   idle      nothing held; a fresh press with an action starts a hold.
//   holding   { action, source, start }: one source held since `start`.
//   spent     { held, fired }: a hold that fired or was cancelled while
//             the sources in `held` stayed down; nothing starts again
//             until every one is released, so holds never chain.
// `now` is a monotonic reading in milliseconds; the caller supplies it.
var HOLD_MS = 2000;

function holdIdle() {
    return { phase: "idle" };
}

function holdPress(hold, source, action, now) {
    if (hold.phase === "idle")
        return action === "" ? hold : { phase: "holding", action: action, source: source, start: now };
    if (hold.phase === "holding")
        return source === hold.source ? hold : { phase: "spent", held: [hold.source, source], fired: false };
    if (hold.phase === "spent")
        return hold.held.indexOf(source) !== -1 ? hold : { phase: "spent", held: hold.held.concat([source]), fired: hold.fired };
    throw new Error("power: hold phase=" + hold.phase);
}

function holdRelease(hold, source) {
    if (hold.phase === "idle") return hold;
    if (hold.phase === "holding") return source === hold.source ? holdIdle() : hold;
    if (hold.phase === "spent") {
        var held = hold.held.filter(function (s) { return s !== source; });
        return held.length === 0 ? holdIdle() : { phase: "spent", held: held, fired: hold.fired };
    }
    throw new Error("power: hold phase=" + hold.phase);
}

// A cancel keeps the held source, which must be released before a fresh
// hold, and clears a fired hold's full fill, as after a refusal.
function holdCancel(hold) {
    if (hold.phase === "holding") return { phase: "spent", held: [hold.source], fired: false };
    if (hold.phase === "spent") return { phase: "spent", held: hold.held, fired: false };
    return hold;
}

// The milliseconds left before a hold is due, 0 once it is, -1 with no
// hold.
function holdRemaining(hold, now) {
    return hold.phase === "holding" ? Math.max(0, hold.start + HOLD_MS - now) : -1;
}

// A due hold fires once: the action to request, and the spent hold that
// keeps its source down.
function holdFire(hold, now) {
    if (holdRemaining(hold, now) !== 0) return { hold: hold, fire: "" };
    return { hold: { phase: "spent", held: [hold.source], fired: true }, fire: hold.action };
}

// The fill, 0 to 1, linear in the time held.
function holdProgress(hold, now) {
    if (hold.phase === "holding") return Math.min(1, Math.max(0, (now - hold.start) / HOLD_MS));
    return hold.phase === "spent" && hold.fired ? 1 : 0;
}

// The UUIDs of the wired connections in nmcli's terse UUID,TYPE table.
// nmcli escapes a colon inside a field; a UUID and a connection type hold
// none, so each line splits on its one colon.
function wiredConnections(text) {
    return String(text).split("\n").map(function (line) { return line.split(":"); })
        .filter(function (fields) { return fields.length === 2 && fields[0] !== "" && fields[1] === "802-3-ethernet"; })
        .map(function (fields) { return fields[0]; });
}

// The state between Wake on LAN readings: the last reading's wired
// devices, the setting the last pass wrote, and whether a pass has ever
// started from the user's choice, restored from the plugin's settings.
function wakeInitial(chosen) {
    return { present: false, wired: "", written: false, chosen: chosen === true };
}

// Whether a Wake on LAN reading starts a pass over the wired connections.
// VGS writes no connection until the user sets the switch, so a value set
// outside VGS stays. A pass runs while a wired device is present, when the
// setting differs from the one the last pass wrote, which holds a change
// made while no device was present until one is. Once chosen, either
// value is reapplied when wired devices change, since NetworkManager adds
// a connection for a device that appears or connects with none. The saved
// marker keeps a chosen Off distinct from the untouched default at restart.
function wakeObserved(previous, present, on, wired) {
    var reading = { present: present === true, on: on === true, wired: String(wired) };
    var moved = previous.present !== reading.present || previous.wired !== reading.wired;
    var write = reading.present && (reading.on !== previous.written || (previous.chosen && moved));
    return { state: { present: reading.present, wired: reading.wired, written: write ? reading.on : previous.written,
        chosen: previous.chosen || write }, write: write };
}

// What the Wake on LAN field says after a pass that failed at `failure`:
// listing the connections, reading one or writing one, with the step that
// starts a new pass from where the switch is now (`on`); "" for none.
function wakeProblemText(failure, on) {
    if (failure === "") return "";
    var retry = on === true ? " Turn Wake on LAN off and on to try again." : " Turn Wake on LAN on and off to try again.";
    if (failure === "list") return "VGS could not check your wired network." + retry;
    if (failure === "read") return "VGS could not read the Wake on LAN setting of a wired network." + retry;
    if (failure === "write") return "VGS could not save Wake on LAN for a wired network." + retry;
    throw new Error("wakeProblemText: failure " + JSON.stringify(failure) + " has no text");
}

// BlueZ 5.87 exposes WakeAllowed only when the device supports wake
// (src/device.c, dev_property_wake_allowed_exist). GetAll also supplies
// Class/Appearance, which Quickshell 0.3.1 does not expose. Icon alone
// loses the combined keyboard/pointing class (src/dbus-common.c).
function bluetoothWakeReading(code, text) {
    if (code !== 0) return { state: "failed", reason: "read-failed" };
    var fields = dbusProperties(text, ["WakeAllowed", "Class", "Appearance"]);
    if (fields === null) return { state: "failed", reason: "read-invalid" };
    if (!hasOwn(fields, "WakeAllowed")) return { state: "unsupported" };
    if (fields.WakeAllowed !== "true" && fields.WakeAllowed !== "false") return { state: "failed", reason: "read-invalid" };
    var kind = hasOwn(fields, "Class") ? /^(?:uint32 )?(\d+)$/.exec(fields.Class) : null;
    var appearance = hasOwn(fields, "Appearance") ? /^(?:uint16 )?(\d+)$/.exec(fields.Appearance) : null;
    if ((hasOwn(fields, "Class") && kind === null) || (hasOwn(fields, "Appearance") && appearance === null))
        return { state: "failed", reason: "read-invalid" };
    var deviceClass = kind === null ? 0 : Number(kind[1]);
    var look = appearance === null ? 0 : Number(appearance[1]);
    var allowed = deviceClass !== 0 ? (deviceClass & 0x1f00) === 0x0500 && (deviceClass & 0xc0) !== 0
        : (look & 0xffc0) === 0x03c0 && [1, 2, 5, 7, 9].indexOf(look & 0x3f) !== -1;
    return { state: "supported", current: fields.WakeAllowed === "true", allowed: allowed };
}

// probe_wake_sources reports no-device only after reading the USB inventory.
function wakeAbsent(step) {
    return !!step && step.state === "absent" && step.reason === "no-device";
}

function wakeSourcesValue(step, bluetooth) {
    if (!step) return { tone: "info", text: "Checking", pending: true };
    if (wakeAbsent(step)) return { tone: "ok", text: "Nothing can wake it", action: false };
    if (step.state === "needed" || step.state === "nixos")
        return { tone: "info", text: "Not allowed yet", action: true, hint: "Choose Allow first. Then VGS can use these settings." };
    if (step.state !== "ready") return { tone: "info", text: "Not available", available: false,
        hint: step.state === "denied" ? "This computer does not let VGS change what USB devices may do"
            : "VGS could not check which USB devices can wake the computer. Open Plugins to check again." };
    if (bluetooth.state === "failed") return { tone: "info", text: "Not available", available: false,
        hint: bluetooth.reason === "permission-denied" ? "VGS is not allowed to change which Bluetooth devices can wake the computer."
            : bluetooth.reason === "write-failed" ? "VGS could not change which Bluetooth devices can wake the computer. Check Bluetooth. VGS tries again when the paired devices change."
            : "VGS could not check which Bluetooth devices can wake the computer. Check Bluetooth. VGS checks again when the paired devices change." };
    return bluetooth.state === "ready" ? { tone: "ok", text: "Ready" } : { tone: "info", text: "Checking", pending: true };
}

function bluetoothWakeFailure(reason, stderr) {
    // dbus-daemon's denied Set and BlueZ's explicit authorization refusal
    // are permission failures, never a reason to run the root setup again.
    var permissionErrors = ["org.freedesktop.DBus.Error.AccessDenied", "org.bluez.Error.NotAuthorized"];
    return { state: "failed", reason: permissionErrors.some(function (name) { return String(stderr).indexOf(name) !== -1; })
        ? "permission-denied" : reason };
}
