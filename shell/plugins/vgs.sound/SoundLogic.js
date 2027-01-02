.pragma library

// Pure decisions for vgs.sound: the icon and the text a level draws with,
// a volume step and its clamp, wheel notches, which streams are apps,
// which of them a new output takes, which sink a volume change reaches
// when the default output is a DSP sink, whether an IPC reply failed, the
// playing-apps status value and what the on-screen display shows. QML
// owns PipeWire, processes and timers; scripts/test-sound-logic.js runs
// this file under node.

// One notch of a mouse wheel, in the angle units a WheelEvent reports.
var WHEEL_NOTCH = 120;
// The application.name EasyEffects gives its output stream, and the sink
// it offers apps. Its output carries the processed sound to the device.
var EASYEFFECTS_APP = "EasyEffects";
var EASYEFFECTS_SINK = "easyeffects_sink";

function hasOwn(object, key) {
    return object !== null && typeof object === "object" && Object.prototype.hasOwnProperty.call(object, key);
}

// A volume as a whole percentage.
function percent(volume) {
    return Math.round(volume * 100);
}

// The Lucide icon of an output level: `volume-off` while PipeWire is not
// there, `volume-x` while muted, then `volume`, `volume-1` and `volume-2`
// as the level rises.
function levelIcon(available, volume, muted) {
    if (!available) return "volume-off";
    if (muted) return "volume-x";
    var level = percent(volume);
    if (level <= 0) return "volume";
    if (level < 50) return "volume-1";
    return "volume-2";
}

// A level as a user reads it: Muted, or its percentage.
function levelText(volume, muted) {
    return muted ? "Muted" : percent(volume) + "%";
}

// The Lucide icon of an input: `mic-off` while PipeWire is not there or
// the input is muted.
function inputIcon(available, muted) {
    return available && !muted ? "mic" : "mic-off";
}

// Owner-approved normalized peak limits, shared by the pane and flyout.
// The logarithmic display floor keeps the quiet zone visible; these are
// signal peaks, independent of the volume the user sets.
var INPUT_LEVEL_FLOOR = 0.001;
var INPUT_LEVEL_LOW = 0.03162277660168379;
var INPUT_LEVEL_HIGH = 0.5011872336272722;

function inputLevelPosition(peak) {
    return Math.max(0, Math.min(1, Math.log(Math.max(INPUT_LEVEL_FLOOR, peak) / INPUT_LEVEL_FLOOR)
        / Math.log(1 / INPUT_LEVEL_FLOOR)));
}

// Yellow at the quiet end, green at the low boundary and red from the
// high boundary. Normalizing stops to the filled span keeps the gradient
// fixed on the full track as the peak changes, rather than stretching it.
// COLORS holds the Theme inputMeter colours as { r, g, b } values.
function inputLevel(peak, colors) {
    var position = inputLevelPosition(peak);
    var low = inputLevelPosition(INPUT_LEVEL_LOW);
    var high = inputLevelPosition(INPUT_LEVEL_HIGH);
    var from = position <= low ? colors.low : colors.good;
    var to = position <= low ? colors.good : colors.high;
    var amount = position <= low ? position / low : Math.min(1, (position - low) / (high - low));
    var color = {
        r: from.r + (to.r - from.r) * amount,
        g: from.g + (to.g - from.g) * amount,
        b: from.b + (to.b - from.b) * amount,
        a: 1
    };
    return { position: position, color: color,
        lowStop: position > 0 ? Math.min(1, low / position) : 1,
        highStop: position > 0 ? Math.min(1, high / position) : 1,
        middleColor: position < low ? color : colors.good };
}

// The volume one step of STEP percent in DIRECTION, 1 up or -1 down, leads
// to from VOLUME: whole percentages, never below 0, and never above 100% by
// a step up. A level some other program set above 100% stays where it is
// on a step up, so a step up never lowers it.
function stepped(volume, direction, step) {
    if (direction !== 1 && direction !== -1)
        throw new Error("SoundLogic.stepped: direction " + JSON.stringify(direction) + " is not 1 or -1");
    if (!(typeof step === "number" && step > 0))
        throw new Error("SoundLogic.stepped: step " + JSON.stringify(step) + " is not a positive number");
    var now = percent(volume);
    var next = now + direction * step;
    if (direction > 0) next = Math.max(now, Math.min(next, 100));
    else next = Math.max(next, 0);
    return next / 100;
}

// Whole wheel notches in CARRY plus DELTA, and what is left over, so a
// touchpad's small deltas add up to a step: { steps, carry }, steps
// positive for a turn away from the user.
function wheelSteps(carry, delta) {
    var total = carry + delta;
    var steps = total > 0 ? Math.floor(total / WHEEL_NOTCH) : Math.ceil(total / WHEEL_NOTCH);
    return { steps: steps, carry: total - steps * WHEEL_NOTCH };
}

// The playing streams `pactl --format=json list sink-inputs` printed, as
// { ok: true, inputs: [{ index, app, linkGroup }] }, `app` the stream's
// application.name and `linkGroup` its node.link-group, "" when absent; or
// { ok: false, error } for text that is not that list.
function parseSinkInputs(text) {
    var rows;
    try {
        rows = JSON.parse(text);
    } catch (e) {
        return { ok: false, error: "json=" + e.message };
    }
    if (!Array.isArray(rows)) return { ok: false, error: "shape=not-a-list" };
    var inputs = [];
    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];
        if (row === null || typeof row !== "object" || typeof row.index !== "number" || row.index < 0 || Math.floor(row.index) !== row.index)
            return { ok: false, error: "input=" + i + " index=malformed" };
        var props = hasOwn(row, "properties") && row.properties !== null && typeof row.properties === "object" ? row.properties : {};
        inputs.push({
            index: row.index,
            app: typeof props["application.name"] === "string" ? props["application.name"] : "",
            linkGroup: typeof props["node.link-group"] === "string" ? props["node.link-group"] : ""
        });
    }
    return { ok: true, inputs: inputs };
}

// Whether a playing stream with application.name APP and node.link-group
// LINKGROUP is an app's: the Apps rows list it and a new output takes it.
// A stream without application.name is no app's; EasyEffects' output and a
// filter chain's output, which shares its node.link-group with the
// filter's sink, carry processed sound to a device, and moving one would
// rewire the processing.
function isAppStream(app, linkGroup) {
    return app !== "" && app !== EASYEFFECTS_APP && linkGroup === "";
}

// The indexes of the INPUTS a new output takes: the app streams alone.
function streamsToMove(inputs) {
    var out = [];
    for (var i = 0; i < inputs.length; i++)
        if (isAppStream(inputs[i].app, inputs[i].linkGroup)) out.push(inputs[i].index);
    return out;
}

// The notification rule excludes these same devices from WirePlumber's
// default selection. Wait for the bound properties before offering a node.
function offersDevice(node) {
    if (!node || !node.ready || !node.properties) return false;
    var marked = node.properties["vgs.jarvis.private"];
    return node.name !== "vgs-notification-mute-hold" && marked !== true && marked !== "true";
}

function deviceNodes(nodes, sink) {
    return nodes.filter(n => n !== null && n.audio !== null && !n.isStream && n.isSink === sink && offersDevice(n));
}

// A partial inventory at startup could look like a Bluetooth hotplug
// when the remaining sinks bind.
function outputsBound(nodes) {
    return nodes.every(n => n === null || n.audio === null || n.isStream || !n.isSink || n.ready);
}

// WirePlumber's BlueZ monitor names output nodes bluez_output.<device>.<node>
// in monitors/bluez/name-node.lua and lib/monitor-utils.lua. Several nodes
// can represent one device, and adding a second one does not reconnect it.
function bluetoothDevice(name) {
    var match = /^bluez_output\.(.+)\.[^.]+$/.exec(name);
    return match === null ? "" : match[1];
}

// The most recently added Bluetooth device's first sink, or its effective
// sink if WirePlumber already selected it. The registry appends new nodes
// in announcement order.
function newBluetoothOutput(previous, current, effective) {
    if (previous === null) return "";
    var seen = new Set(previous.map(bluetoothDevice));
    var candidate = "";
    var device = "";
    for (var i = 0; i < current.length; i++) {
        var key = bluetoothDevice(current[i]);
        if (key === "" || seen.has(key)) continue;
        seen.add(key);
        candidate = current[i];
        device = key;
    }
    return candidate !== "" && device === bluetoothDevice(effective) ? effective : candidate;
}

// The first entry is the original effective output (or ""), followed by
// automatic takeovers still live. Removing an earlier sink also removes
// its entry, so history never grows beyond the current graph.
function bluetoothOutputChange(previous, current, history, displaced, effective) {
    var active = history[history.length - 1];
    var live = [];
    var activeLive = "";
    if (history.length > 0) {
        live.push(current.includes(history[0]) ? history[0] : "");
        for (var i = 1; i < history.length; i++) {
            var name = liveBluetoothOutput(history[i], current, effective);
            if (name !== "" && !live.includes(name)) live.push(name);
            if (i === history.length - 1) activeLive = name;
        }
    }
    var restore = active !== undefined && active !== activeLive ? activeLive || live[live.length - 1] : "";
    if (live.length === 1) live = [];

    var next = newBluetoothOutput(previous, current, effective);
    if (next !== "")
        return { history: live, request: { kind: "connect", name: next, prior: restore || displaced } };
    if (restore)
        return { history: live, request: { kind: "restore", name: restore } };
    return { history: live, request: null };
}

function liveBluetoothOutput(name, current, effective) {
    if (current.includes(name)) return name;
    var key = bluetoothDevice(name);
    if (key === "") return "";
    if (current.includes(effective) && bluetoothDevice(effective) === key) return effective;
    return current.find(output => bluetoothDevice(output) === key) || "";
}

function rememberTakeover(history, available, prior, next) {
    if (history.length === 0) return [prior !== next && available.includes(prior) ? prior : "", next];
    var live = history.slice(1).filter(name => name !== next);
    return [history[0] === next ? "" : history[0]].concat(live, next);
}

// The sink a volume change reaches while SINKNAME is the default output.
// NODES are { name, stream, sink, app, linkGroup }, LINKS { source, target }
// node names. A DSP sink, a filter chain's sink or EasyEffects', changes
// what goes into its processing, so its volume would move while the
// speakers did not: the change goes to the device the DSP sink's output
// stream plays to, followed through a chain of them, else to SINKNAME
// itself.
// A filter chain's output stream shares the filter sink's node.link-group;
// EasyEffects' is the stream its app name names. "" for no default.
function volumeTarget(sinkName, nodes, links) {
    if (sinkName === "") return "";
    var byName = {};
    for (var i = 0; i < nodes.length; i++) byName[nodes[i].name] = nodes[i];
    var seen = {};
    var current = sinkName;
    while (!hasOwn(seen, current)) {
        seen[current] = true;
        var next = downstream(byName[current], nodes, links);
        if (next === "") return current;
        current = next;
    }
    return sinkName;
}

// The device sink SINK's processing plays to, or "" when SINK is no DSP
// sink or its output is not linked to a device sink.
function downstream(sink, nodes, links) {
    if (sink === undefined || sink.stream) return "";
    for (var i = 0; i < nodes.length; i++) {
        var node = nodes[i];
        if (!node.stream || node.sink !== true) continue;
        var feeds = sink.linkGroup !== "" && node.linkGroup === sink.linkGroup
            || sink.name === EASYEFFECTS_SINK && node.app === EASYEFFECTS_APP;
        if (!feeds) continue;
        for (var j = 0; j < links.length; j++) {
            if (links[j].source !== node.name) continue;
            for (var k = 0; k < nodes.length; k++)
                if (nodes[k].name === links[j].target && !nodes[k].stream && nodes[k].sink === true && nodes[k].name !== sink.name)
                    return nodes[k].name;
        }
    }
    return "";
}

// The `streams` status value: whether a new output takes the apps already
// playing, which needs pactl; PACTL is whether the last scan found it.
function streamsState(pactl) {
    if (pactl !== true)
        return { tone: "warning", text: "When you choose another output, apps that already play stay on the old one. Install pactl to move them too." };
    return { tone: "ok", text: "Apps that play now move to the output you choose." };
}

// Whether an IPC reply REPLY is a refusal or a failure: the capability's
// `refused:`, `unknown:` and `error:` lines.
function replyFailed(reply) {
    return /^(refused|unknown|error):/.test(String(reply));
}

function controlProblem(kind, reply) {
    if (!replyFailed(reply)) return "";
    if (kind === "pactl") {
        if (/^refused: notices=full limit=\d+$/.test(reply)) return "Close an open setup notice and try again.";
        return "VGS could not open setup for pactl. It could not tell why. Try again.";
    }
    if (reply === "refused: sound=unavailable") return "VGS cannot reach PipeWire. Check that PipeWire is running and try again.";
    if (reply === "refused: input=unavailable") return "This microphone is unavailable. Choose another microphone.";
    if (/^unknown: /.test(reply)) return kind === "input"
        ? "VGS could not find that microphone. Choose another microphone."
        : "VGS could not find that output device. Choose another output device.";
    return "VGS could not change the device. It could not tell why. Try again.";
}

// What the on-screen display shows for KIND, `output` or `input`, at
// VOLUME and MUTED: { icon, level, text }, a muted level empty.
function osdView(kind, volume, muted) {
    var text = levelText(volume, muted);
    if (kind === "output") return { icon: levelIcon(true, volume, muted), level: muted ? 0 : volume, text: text };
    if (kind === "input") return { icon: inputIcon(true, muted), level: muted ? 0 : volume, text: text };
    throw new Error("SoundLogic.osdView: kind " + JSON.stringify(kind) + " is not output or input");
}

// The bar widget's tooltip: the output's name and level, or why there is
// none.
function widgetTooltip(available, device, volume, muted) {
    if (!available) return "Sound is not available";
    if (device === "") return "No output device";
    return device + ": " + levelText(volume, muted);
}

// pactl's C-locale JSON producer gives source ports as an array, card
// ports keyed by name, and active_port as a name or null. device.name,
// not device.id (a PipeWire id), joins a source to its Pulse card.
// https://raw.githubusercontent.com/pulseaudio/pulseaudio/b096704c0/src/utils/pactl.c
function routeAvailability(port) {
    if (!port || !hasOwn(port, "availability")) return "missing";
    switch (port.availability) {
    case "available": return "available";
    case "not available": return "unavailable";
    case "availability unknown": return "unknown";
    default: return "unreadable";
    }
}

function textProperty(object, key) {
    return hasOwn(object, key) && typeof object[key] === "string" ? object[key] : "";
}

function parseInputRoutes(sourceText, cardText) {
    var sources, cards;
    try { sources = JSON.parse(sourceText); cards = JSON.parse(cardText); }
    catch (e) { return { state: "unreadable", reason: "json", sources: [] }; }
    if (!Array.isArray(sources) || !Array.isArray(cards))
        return { state: "unreadable", reason: "list", sources: [] };
    // This is one current inventory, never a cache of previously seen ids.
    var facts = [];
    var seen = {};
    for (var i = 0; i < sources.length; i++) {
        var source = sources[i];
        var name = textProperty(source, "name");
        if (name === "" || hasOwn(seen, name))
            return { state: "unreadable", reason: "source", sources: [] };
        seen[name] = true;
        var props = source.properties;
        var deviceName = textProperty(props, "device.name");
        var card = cards.find(c => textProperty(c, "name") === deviceName && deviceName !== "");
        var active = textProperty(source, "active_port");
        var port = Array.isArray(source.ports) ? source.ports.find(p => textProperty(p, "name") === active && active !== "") : null;
        var cardPort = card && hasOwn(card.ports, active) && active !== "" ? card.ports[active] : null;
        var availability = routeAvailability(port);
        // Only the exact active port on the exact card can fill a missing
        // source-port field. Another route on that card says nothing here.
        if (availability === "missing") availability = routeAvailability(cardPort);
        var route = textProperty(port, "description") || textProperty(cardPort, "description");
        var label = textProperty(source, "description") || name;
        // An ALSA PCI route can remove its redundant card prefix. This
        // names the route, never a built-in device. USB, Bluetooth and
        // virtual source descriptions retain the supplied device identity.
        if (route !== "" && textProperty(props, "device.api") === "alsa"
                && textProperty(props, "device.bus") === "pci"
                && label === textProperty(props, "device.description") + " " + route)
            label = route;
        facts.push({ name: name, label: label, availability: availability });
    }
    var result = { state: "ready", reason: "", sources: facts };
    return result;
}

// The one decision both views and the selection action use. A pending or
// failed read keeps names but invalidates every previous availability.
function inputDecision(name, label, metadata) {
    var state = metadata && typeof metadata.state === "string" ? metadata.state : "pending";
    var facts = metadata && Array.isArray(metadata.sources) ? metadata.sources : [];
    var fact = facts.find(s => s.name === name);
    var availability = state === "ready" ? (fact ? fact.availability : "missing") : state;
    return { name: name, label: fact ? fact.label : label, availability: availability,
        selectable: availability !== "unavailable" };
}

// A generation changes at every relevant event and disconnect. Both reads
// must finish in that same generation; source/card pairs from an old read
// must never replace a later event or disconnected state.
function currentInputRead(ending, connected, readGeneration, generation) {
    return !ending && connected && readGeneration === generation;
}

function showInputAvailabilityHint(availability) {
    return availability === "pending" || availability === "unreadable";
}

function inputHint(availability, pactlMissing) {
    if (pactlMissing || !showInputAvailabilityHint(availability)) return "";
    return availability === "pending" ? "Looking for microphones…"
        : "VGS could not check which microphones are connected. Open the Input device list to check again.";
}

function inputRouteEvent(line) {
    var event;
    try { event = JSON.parse(line); } catch (e) { return "unreadable"; }
    if (!event || typeof event.on !== "string" || ["new", "change", "remove"].indexOf(event.event) === -1)
        return "unreadable";
    return ["source", "card", "server"].indexOf(event.on) !== -1 ? "refresh" : "ignore";
}
