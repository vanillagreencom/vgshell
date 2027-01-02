.pragma library

// Qt shares the library across this plugin's surfaces. As in VpnLogic.js,
// the field calls its owner directly. No secret crosses the IPC boundary.
var owner = null;
function attach(service) { owner = service; }
function release(service) { if (owner === service) owner = null; }
function view(panel) {
    const service = owner;
    if (service === null) return null;
    service.openView(panel);
    return () => { if (owner === service) service.closeView(panel); };
}
function choose(id, mode) { return owner !== null && owner.choose(id, mode); }
function setReceiver(on) { return owner === null ? "unavailable" : owner.setReceiver(on); }
function receiverPin() { return owner === null ? "" : owner.receiverPin; }
function receiverBlock() { return owner === null ? "unavailable" : owner.receiverBlock; }
function submitPin(pin) {
    if (owner === null || typeof pin !== "string" || !/^[0-9]{4}$/.test(pin)) return false;
    return owner.sendPin(pin);
}

// The helper reports the listener's device ID only after a successful bind.
function receiverLine(line) {
    if (line === "clear") return { kind: "clear" };
    const ready = /^ready ([A-Za-z0-9][A-Za-z0-9._-]{0,62}) ((?:[a-f0-9]{2}:){5}[a-f0-9]{2})$/.exec(line);
    if (ready) return { kind: "ready", name: ready[1], id: "airplay:" + ready[2] };
    const pin = /^pin ([0-9]{4})$/.exec(line);
    return pin ? { kind: "pin", pin: pin[1] } : null;
}

function remoteDevices(rows, localId) {
    return localId === "" ? rows : rows.filter(row => row.id.toLowerCase() !== localId);
}

// The delay is a playback reserve in milliseconds. Below 500 ms the Roku
// lost sound. Let each helper choose the frame size and the bitrate.
const reserve = {
    film: { chromecast: 1200, airplay: 800 },
    desktop: { chromecast: 500, airplay: 500 }
};

function bestFor(settings, extending) { return extending ? settings.extendBestFor : settings.bestFor; }

function castStart(device, settings, extending) {
    return { cmd: "start", device: device.id, protocol: "chromecast",
        audio: settings.sound, fps: 60, delay: reserve[bestFor(settings, extending)].chromecast };
}

function airplayArgs(settings) {
    const args = ["-target-latency-ms", String(reserve[bestFor(settings, false)].airplay),
        "-resolution", "max", "-fps", "60", "-port-range", "60000-60002"];
    if (settings.sound === "local") args.push("-no-audio");
    return args;
}

// cast-helper v0.5.0, protocol 9, PROTOCOL.md (DLNA and Sonos). The
// preferred protocol can be DLNA on a receiver with an AirPlay id.
// Protocol 8 (v0.4.0) also lists the supported routes in protocols.
function compatible(report) {
    if (!Number.isInteger(report.protocol) || report.protocol < 8 || typeof report.version !== "string") return false;
    const version = /^(\d+)\.(\d+)\.(\d+)$/.exec(report.version);
    return version !== null && (Number(version[1]) > 0 || Number(version[2]) >= 4);
}

// The names a person finds the optional tools under, for the commands the
// manifest lists.
const TOOL_NAMES = { uxplay: "UxPlay", "avahi-browse": "Avahi", python3: "Python" };
function toolNames(commands) {
    const names = commands.map(command => TOOL_NAMES[command]);
    return names.length < 2 ? names.join("") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1];
}

function label(value) {
    return typeof value === "string" ? value.replace(/[\x00-\x1f\x7f]/g, " ").trim().slice(0, 96) : "";
}

function devices(rows) {
    const result = [];
    for (const row of rows) {
        if (result.length === 64) break;
        if (!row || typeof row.id !== "string" || row.id.length > 160 || /[\x00-\x1f\x7f]/.test(row.id)) continue;
        const protocol = row.id.startsWith("chromecast:") ? "chromecast" : "airplay";
        if (!row.id.startsWith(protocol + ":") || row.id.length === protocol.length + 1) continue;
        if (!Array.isArray(row.protocols) || !row.protocols.includes(protocol)) continue;
        if (protocol === "airplay" && row.protocols.includes("chromecast")) continue;
        if (result.some(item => item.id === row.id)) continue;
        const name = label(row.name);
        if (name) result.push({ id: row.id, protocol: protocol, name: name, model: label(row.model) });
    }
    return result;
}

const errors = {
    avahi: "discovery", missingDependency: "missing", busy: "busy", deviceNotFound: "unreachable",
    encoderMissing: "encoder", portalDenied: "cancelled", authorizationTimeout: "timeout",
    launchRefused: "refused", deviceLost: "lost", receiverStopped: "receiverStopped", pipelineFailed: "failed"
};

function castLine(line) {
    let report;
    try { report = JSON.parse(line); } catch (error) { return null; }
    if (!report || typeof report !== "object") return null;
    // cast-helper 0.4.0 and 0.5.0 main.go handle/start pass the supplied options
    // through, and session.go requests the portal with that restoreToken.
    // castStart omits the token and this client never issues move, the
    // command that supplies the helper's cached token.
    if (report.event === "check") return { kind: "check", ok: compatible(report),
        freshPicker: (report.protocol === 8 && report.version === "0.4.0")
            || (report.protocol === 9 && report.version === "0.5.0") };
    if (report.event === "error") {
        const known = Object.prototype.hasOwnProperty.call(errors, report.code);
        return { kind: "error", problem: known ? errors[report.code] : "failed" };
    }
    if (report.event === "warning" && report.code === "soundOnBoth") return { kind: "warning" };
    if (report.event !== "state" || !Array.isArray(report.devices)) return null;
    const session = report.session;
    if (session !== null && (!session || typeof session.device !== "string")) return null;
    return { kind: "state", devices: devices(report.devices),
        noCast: Array.isArray(report.noCast) ? label(report.noCast[0]) : "",
        session: session === null ? null : { device: session.device, phase: session.phase, kind: session.kind } };
}

// An unsolicited state can precede start. A null ends only the session
// whose pending lookup or mirror we have seen. Stop wins over every line.
function castPhase(session, id, seen, phase) {
    if (phase === "stopping") return "";
    if (session === null) return seen ? "ended" : "";
    if (session.device !== id || (session.kind !== undefined && session.kind !== "mirror")) return "";
    if (session.phase === "starting") return "connecting";
    if (session.kind !== "mirror") return "";
    if (session.phase === "authorizing") return "authorizing";
    return session.phase === "casting" ? "mirroring" : "";
}

// doubletake 0.7.0 cmd/doubletake/main.go: credentialOrPrompt prints
// without a newline. Keep only the unfinished prefix of an exact prompt.
const pinPrompt = "Enter the PIN shown on the receiver: ";
function prompt(prefix, chunk) {
    const text = prefix + chunk;
    if (text === pinPrompt) return "code";
    if (pinPrompt.startsWith(text)) return text;
    return "unsupported";
}

// Only fixed evidence from the helper's own stderr. Never forward its
// detail, device names, credentials, addresses or restore tokens.
function airplayLine(line) {
    if (line === "unreachable" || line === "unavailable") return line;
    const stamp = /^\d{4}\/\d{2}\/\d{2} \d{2}:\d{2}:\d{2} /.exec(line);
    if (stamp === null) return "";
    const text = line.slice(stamp[0].length);
    if (text === "using saved credentials (file)") return "saved";
    if (text.startsWith("pair-verify with saved creds failed: ") || text.startsWith("saved credentials predate ")) return "unverified";
    if (text.startsWith("connected to: ") || text.startsWith("screen capture started at ")) return "connecting";
    if (text.startsWith("mirror session ready (data port: ")) return "mirroring";
    // doubletake 0.7.0 internal/airplay/mirror.go reports a receiver
    // closing the video channel as an ordinary EOF, even on exit 0.
    if (text.startsWith("streaming error: video data channel closed: ")) return "lost";
    if (text.startsWith("streaming error: ") && /connection reset|broken pipe|i\/o timeout|network is unreachable|connection refused|unexpected EOF/i.test(text)) return "lost";
    if (text.startsWith("pairing failed: ")) return "pairing";
    if (text.startsWith("warning: audio capture failed: ") || text.startsWith("audio streaming error: ") || text.startsWith("audio disabled (")) return "audio";
    if (text === "stream ended") return "ended";
    return "";
}

// Neither supported helper reports the source type outside debug output.
// Capture's observation must still prove the running source at lock.
function survivesLock(phase, source) {
    return phase === "mirroring" && source === "screen";
}

// Why Extend cannot use a TV of this protocol, or "". The picker must
// show the TV's own screen, and only a verified cast-helper opens it.
// The Capture plugin offers that picker. Only text names it.
function extendBlock(protocol, castMissing, pickerOffered, freshPicker) {
    if (protocol !== "chromecast") return "Extend works with Google Cast TVs only";
    if (castMissing) return "Install Google Cast support to extend to this TV";
    if (!pickerOffered) return "Turn on Capture to extend to this TV";
    return freshPicker ? "" : "Update cast-helper to extend to a TV";
}

const modeWords = {
    mirror: { heading: "Mirror this screen to", active: "Mirroring", stop: "Stop mirroring",
        confirm: "Choose what to share", retry: "Choose what to share to start again.", bar: "Show the bar first." },
    extend: { heading: "Extend to", active: "Extending", stop: "Stop extending",
        confirm: "Press Share in the window that opens", retry: "Start again, then press Share.", bar: "Show the bar first." }
};
function words(extending) { return extending === true ? modeWords.extend : modeWords.mirror; }

function sharingNotice(extending, continues) {
    if (extending === true) return "The TV is a second display. Your windows come back when you stop.";
    const privacy = "Anyone near the TV can see what you share.";
    return continues === true ? privacy : privacy + " Mirroring stops when the screen locks.";
}

function mayRetry(attempts, elapsed, locked, presented) {
    return attempts < 3 && elapsed < 30000 && !locked && presented;
}

// TOOLS are the missing commands that sharing needs; cast-helper can also
// report a missing part that the manifest does not list, so they can be empty.
function message(mirror, tools) {
    const name = mirror.name;
    const text = words(mirror.extending);
    switch (mirror.problem) {
    case "unreachable": return "Cannot reach " + name + ".";
    case "lost": return "The connection to " + name + " was lost. Check the network and reconnect.";
    case "locked": return text.active + " stopped when the screen locked. Unlock it and choose the TV again.";
    case "fillLost": return "Mirroring stopped when the screen changed. Choose the TV again.";
    case "displays": return text.active + " stopped when a display was added or removed. Choose the TV again.";
    case "picker": return text.active + " stopped because Capture stopped. Turn on Capture and choose the TV again.";
    case "bar": return text.bar;
    case "receiverStopped": return text.active + " was stopped on the TV. Choose it to start again.";
    case "refused": return "The TV refused. Allow casting in its settings.";
    case "encoder": return "This computer cannot encode video for the TV. Use an HDMI cable instead.";
    case "timeout": return text.retry;
    case "pairing": return "Pairing failed. Check the code on the TV and try again.";
    case "firewall": return "Your firewall blocks AirPlay to the TV.";
    case "doubletake": return "To share to this TV with AirPlay, install doubletake.";
    case "discovery": return "VGS could not find TVs on this network. Check the connection and reopen Screen mirroring.";
    case "update": return "Update cast-helper to find TVs.";
    case "missing": return "To share to a TV, install " + (toolNames(tools || []) || "what is missing") + ".";
    case "busy": return "The TV is busy. Wait until it is free and try again.";
    case "unavailable": return "VGS could not start AirPlay. It could not tell why. Check the TV and try again.";
    case "failed": return text.active + " stopped. VGS could not tell why. Try again.";
    default: return "";
    }
}
