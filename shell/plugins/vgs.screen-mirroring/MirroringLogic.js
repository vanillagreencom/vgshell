.pragma library

// Qt shares the library across this plugin's surfaces. As in VpnLogic.js,
// the field calls its owner directly. No secret crosses the IPC boundary.
var owner = null;
function attach(service) { owner = service; }
function release(service) { if (owner === service) owner = null; }
function view() {
    const service = owner;
    if (service === null) return null;
    service.openView();
    return () => { if (owner === service) service.closeView(); };
}
function choose(id) { return owner !== null && owner.choose(id); }
function submitPin(pin) {
    if (owner === null || typeof pin !== "string" || !/^[0-9]{4}$/.test(pin)) return false;
    return owner.sendPin(pin);
}

// The delay is a playback reserve in milliseconds. Below 500 ms the Roku
// lost sound. Let each helper choose the frame size and the bitrate.
const reserve = {
    film: { chromecast: 1200, airplay: 800 },
    desktop: { chromecast: 500, airplay: 500 }
};

function castStart(device, settings) {
    return { cmd: "start", device: device.id, protocol: "chromecast",
        audio: settings.sound, fps: 60, delay: reserve[settings.bestFor].chromecast };
}

function airplayArgs(settings) {
    const args = ["-target-latency-ms", String(reserve[settings.bestFor].airplay),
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

function sharingNotice(continues) {
    const privacy = "Anyone near the TV can see what you share.";
    return continues === true ? privacy : privacy + " Mirroring stops when the screen locks.";
}

function mayRetry(attempts, elapsed, locked, presented) {
    return attempts < 3 && elapsed < 30000 && !locked && presented;
}

function message(mirror) {
    const name = mirror.name;
    switch (mirror.problem) {
    case "unreachable": return "Cannot reach " + name + ".";
    case "lost": return "The connection to " + name + " was lost.";
    case "locked": return "Mirroring stopped when the screen locked.";
    case "fillLost": return "Mirroring stopped when the screen changed.";
    case "bar": return "Show the bar to mirror this screen.";
    case "receiverStopped": return "Mirroring was stopped on the TV.";
    case "refused": return "The TV refused. Allow casting in its settings.";
    case "encoder": return "This computer cannot encode video for the TV.";
    case "timeout": return "Choose a screen to start again.";
    case "pairing": return "Pairing failed. Check the code on the TV and try again.";
    case "firewall": return "Your firewall blocks AirPlay to this computer.";
    case "doubletake": return "AirPlay needs one more program.";
    case "discovery": return "VGS could not find TVs on this network.";
    case "update": return "Update cast-helper to find TVs.";
    case "missing": return "Mirroring to a TV needs one more program.";
    case "busy": return "The TV is busy.";
    case "unavailable": return "VGS could not start AirPlay.";
    case "failed": return "Mirroring stopped. Try again.";
    default: return "";
    }
}
