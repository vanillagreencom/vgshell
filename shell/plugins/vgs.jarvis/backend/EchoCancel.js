// The former setup's file format is used only by its one-way migration.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const Core = require("./Core.js");
const { O_RDONLY, O_NOFOLLOW, O_NONBLOCK } = fs.constants;
const FILE = "60-jarvis-echo-cancel.conf";
const HEADER = "# VGS Jarvis native echo cancellation v1";
const LEGACY = Object.freeze({ capture: "jarvis_ec_capture", source: "jarvis_ec_source",
    sink: "jarvis_ec_sink", playback: "jarvis_ec_playback" });

function targets(value) {
    if (value === null || typeof value !== "object" || Array.isArray(value)
            || Object.keys(value).sort().join(",") !== "microphone,speaker"
            || ![value.microphone, value.speaker].every(name => typeof name === "string"
                && /^[^\x00-\x1f\x7f]{1,200}$/.test(name) && !Object.values(LEGACY).includes(name)))
        throw new Error("echo-cancel-targets");
    return { microphone: value.microphone, speaker: value.speaker };
}

function group(value) {
    return "jarvis-ec-" + crypto.createHash("sha256").update(JSON.stringify(targets(value))).digest("hex").slice(0, 16);
}

// Native keys and copied node.group/node.link-group:
// https://github.com/PipeWire/pipewire/blob/1.6.10/src/modules/module-echo-cancel.c
// WebRTC controls: spa/plugins/aec/aec-webrtc.cpp in that release. These are
// the owner's comparison candidate, not a measured acoustic improvement.
function argumentsText(value) {
    const chosen = targets(value);
    return `library.name = aec/libspa-aec-webrtc
            node.group = "${group(chosen)}"
            node.link-group = "${group(chosen)}"
            audio.rate = 48000
            audio.channels = 1
            audio.position = [ MONO ]
            monitor.mode = false
            aec.args = {
                webrtc.noise_suppression = false
                webrtc.gain_control = false
                webrtc.high_pass_filter = true
            }
            capture.props = {
                node.name = ${LEGACY.capture}
                target.object = ${JSON.stringify(chosen.microphone)}
                node.dont-fallback = true
            }
            source.props = {
                node.name = ${LEGACY.source}
                node.description = "Jarvis echo-canceled microphone"
            }
            sink.props = {
                node.name = ${LEGACY.sink}
                node.description = "Jarvis echo-cancel playback"
            }
            playback.props = {
                node.name = ${LEGACY.playback}
                target.object = ${JSON.stringify(chosen.speaker)}
                node.dont-fallback = true
            }
`.trim();
}

function render(value) {
    const chosen = targets(value);
    return HEADER + "\n# targets: " + JSON.stringify(chosen) + "\n" + `context.modules = [
    {
        name = libpipewire-module-echo-cancel
        flags = [ nofail ]
        args = {
            ${argumentsText(chosen)}
        }
    }
]
`;
}

function location(environment) {
    const root = environment.XDG_CONFIG_HOME || (environment.HOME ? path.join(environment.HOME, ".config") : "");
    if (!path.isAbsolute(root) || path.normalize(root) !== root || /[\x00-\x1f\x7f]/.test(root))
        throw new Error("echo-cancel-config-path");
    const file = path.join(root, "pipewire", "pipewire.conf.d", FILE);
    if (Buffer.byteLength(file) > 4096) throw new Error("echo-cancel-config-path");
    return file;
}

function readAt(parent) {
    let fd;
    try {
        fd = fs.openSync(Core.anchored().child(parent, FILE), O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
        const stat = fs.fstatSync(fd);
        if (!stat.isFile() || stat.uid !== process.getuid() || stat.nlink !== 1 || stat.size > 16384)
            return { state: "foreign", reason: "foreign-file" };
        const buffer = Buffer.alloc(16385);
        const size = fs.readSync(fd, buffer, 0, buffer.length, 0);
        if (size > 16384) return { state: "foreign", reason: "foreign-file" };
        const text = buffer.subarray(0, size).toString("utf8");
        if (!text.startsWith(HEADER + "\n# targets: ")) return { state: "foreign", reason: "foreign-file" };
        let chosen;
        try { chosen = targets(JSON.parse(text.split("\n")[1].slice("# targets: ".length))); }
        catch { return { state: "foreign", reason: "config-changed" }; }
        if (!buffer.subarray(0, size).equals(Buffer.from(render(chosen)))) return { state: "foreign", reason: "config-changed" };
        return { state: "installed", reason: "", targets: chosen, stat, text };
    } catch (error) {
        if (error.code === "ENOENT") return { state: "absent", reason: "not-installed" };
        if (error.code === "ELOOP") return { state: "foreign", reason: "foreign-file" };
        return { state: "unavailable", reason: "config-unreadable" };
    } finally { if (fd !== undefined) fs.closeSync(fd); }
}

// D107. The old module may still be live until the next PipeWire start.
// Never use the file or its nodes to grant overlap, even during migration.
function retire(environment) {
    const held = Core.anchored().directory(path.dirname(location(environment)));
    if (held.kind !== "directory") return;
    try {
        const parent = fs.fstatSync(held.fd);
        if (parent.uid !== process.getuid() || (parent.mode & 0o022) !== 0) return;
        const before = readAt(held.fd);
        if (before.state !== "installed") return;
        const current = readAt(held.fd);
        if (current.state !== "installed" || current.stat.ino !== before.stat.ino
                || current.stat.dev !== before.stat.dev || current.text !== before.text) return;
        fs.unlinkSync(Core.anchored().child(held.fd, FILE));
        fs.fsyncSync(held.fd);
    } finally { fs.closeSync(held.fd); }
}

// pw-cli loads a module in its own context. Keep the client alive, pass only
// a fresh local group and checked object serials, and never interpolate names
// from a device, a setting or a graph into the interpreter.
// https://docs.pipewire.org/page_man_pw-cli_1.html
// https://github.com/PipeWire/pipewire/blob/1.6.12/src/modules/module-echo-cancel.c
function route(microphone, speaker) {
    if (![microphone, speaker].every(node => Number.isSafeInteger(node.serial) && node.serial > 0))
        throw new Error("echo-cancel-serial");
    const group = "jarvis-ec-" + crypto.randomUUID();
    const names = { capture: group + "-capture", source: group + "-source",
        sink: group + "-sink", playback: group + "-playback" };
    const privateNode = "vgs.jarvis.private = true node.passive = true";
    const passive = privateNode + " node.autoconnect = false priority.session = 0";
    const physical = privateNode + " node.dont-fallback = true node.dont-reconnect = true";
    const line = [
        "load-module libpipewire-module-echo-cancel { library.name = aec/libspa-aec-webrtc",
        "node.group = " + group + " node.link-group = " + group,
        "audio.rate = 48000 audio.channels = 1 audio.position = [ MONO ] monitor.mode = false",
        "aec.args = { webrtc.noise_suppression = false webrtc.gain_control = false webrtc.high_pass_filter = true }",
        "capture.props = { node.name = " + names.capture + " target.object = " + microphone.serial + " " + physical + " }",
        "source.props = { node.name = " + names.source + " " + passive + " }",
        "sink.props = { node.name = " + names.sink + " " + passive + " }",
        "playback.props = { node.name = " + names.playback + " target.object = " + speaker.serial + " " + physical + " }",
        "}"
    ].join(" ") + "\n";
    return { group, names, microphone, speaker, line };
}

function reserved(name, marked) {
    return marked || Object.values(LEGACY).includes(name);
}

module.exports = { retire, route, reserved };
