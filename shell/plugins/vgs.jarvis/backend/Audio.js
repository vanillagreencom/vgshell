// One owner for capture, paced playback, heard-prefix reports and the sidecar feed.
// Speech consumers supply PCM sinks/sources. Audio never transcribes
// or changes a default device. Session admits overlap only for its judged EC route.
// playbackSource(op) answers null or {readable, spoken}: spoken is true when
// the readable carries Jarvis's spoken words, which voice mute silences, and
// false for a conversation start/stop sound or a voice preview.
"use strict";
const cp = require("node:child_process");
const path = require("node:path");
const { Readable } = require("node:stream");
const EchoCancel = require("./EchoCancel.js");

const PCM_RATE = 24000;
const SENTENCE_FRAMES = PCM_RATE * 30;
const BUFFER_BYTES = 64 * 1024;
const PLAYBACK_LEAD_MS = 60;
const NODE_LATENCY_MS = 20;
// An absent module may leave pw-cli running without ever publishing nodes.
// Bound that startup wait, not a successful route's lifetime (VGS-2972).
const ECHO_WAIT_MS = 1000;
const PLAYBACK_QUEUE_BYTES = PCM_RATE * 2 * 30;
const TRANSCRIPT_BYTES = 64 * 1024;
const DISCOVERY_BYTES = 1024 * 1024;
const STREAM_PROPERTIES = JSON.stringify({ "node.dont-fallback": true, "node.dont-reconnect": true });

/**
 * The largest high-water mark a playback source may declare, in its own units:
 * bytes, or chunks in object mode. A Duplex shares the allowance across its two
 * queues. Producers that cannot pause their provider size their queue by it.
 */
function sourceLimit(objectMode, duplex) {
    const unit = objectMode ? BUFFER_BYTES : 1;
    return Math.floor((PLAYBACK_QUEUE_BYTES - (duplex ? 3 : 2) * BUFFER_BYTES) / unit / (duplex ? 2 : 1));
}

// The captured peak, of 32768, at or below which the microphone sent only
// silence: a muted or dead source sends zeros, and a live one's own noise
// passes it within seconds. A classification floor, about -60 dBFS, chosen
// by rule and not measured on a device.
const SILENT_PEAK = 32;
// A classification window, chosen in captured samples rather than elapsed
// time: a source that sends only digital silence for this window gets a hint.
const SILENT_FRAMES = PCM_RATE * 2;
// Cloud input uses a plain level rule, not a recognizer. A frame is speech
// when its peak stands CLOUD_SPEECH_RATIO times above the room's floor, and
// never below CLOUD_SPEECH_PEAK, which rejects a quiet room's noise; 200 ms
// of captured hangover keeps endings. A fixed level alone never found the
// end of a turn in a room louder than it (laptop, 2026-11-19, VGS-2654).
// These are rule parameters, not measured noise or latency claims.
const CLOUD_SPEECH_PEAK = 512;
const CLOUD_SPEECH_RATIO = 3;
const CLOUD_HANGOVER_FRAMES = PCM_RATE / 5;
// Bound the gate's frame independently of pipe read coalescing under load.
const CLOUD_FRAME_BYTES = PCM_RATE * 2 / 50;
// The room's floor is the lowest 20 ms frame of the last 1.5 s: speech falls
// to the room's level between words within it, and steady noise never does.
const CLOUD_FLOOR_FRAMES = PCM_RATE * 3 / 2;
// Allow a long spoken request before warning that the gate has found no
// pause. The warning does not end the input.
const CLOUD_UNBROKEN_FRAMES = PCM_RATE * 15;

// A peak can be a door, a cough or a copy of the answer. Require 120 ms
// of pitched sound within 160 ms, leaving room for a consonant or a gap.
const OVERLAP_FRAMES = 8;
const VOICED_FRAMES = 6;
// Keep the last half second of the actual speaker write, allowing for its
// lead, a delayed room reflection and a recorder read spanning several frames.
const REFERENCE_RATE = PCM_RATE / 4;
const REFERENCE_SAMPLES = REFERENCE_RATE / 2;

/** The largest sample magnitude of whole 16-bit little-endian PCM. */
function peak(pcm) {
    let most = 0;
    for (let i = 0; i + 1 < pcm.length; i += 2) most = Math.max(most, Math.abs(pcm.readInt16LE(i)));
    return most;
}

// A microphone can add a constant bias to every sample. Measure the peak
// around the frame's mean so that bias does not raise the gate's room floor.
// The extrema and the mean need just one scan, and the forwarded PCM is raw.
function cloudLevel(pcm) {
    let low = Infinity, high = -Infinity, sum = 0;
    for (let i = 0; i < pcm.length; i += 2) {
        const sample = pcm.readInt16LE(i);
        low = Math.min(low, sample);
        high = Math.max(high, sample);
        sum += sample;
    }
    const mean = sum / (pcm.length / 2);
    return Math.max(high - mean, mean - low);
}

// At 6 kHz the whole pitch range fits one 20 ms block. Average before
// decimating so the short blocks need less work at each possible delay.
function waveform(pcm) {
    const signal = new Float64Array(pcm.length / 8);
    for (let i = 0; i < signal.length; ++i) {
        const at = i * 8;
        signal[i] = (pcm.readInt16LE(at) + pcm.readInt16LE(at + 2)
            + pcm.readInt16LE(at + 4) + pcm.readInt16LE(at + 6)) / 4;
    }
    return signal;
}

// Look for a repeated cycle between 75 and 350 Hz. A single transient
// cannot supply that evidence, however high its peak.
function voiced(signal) {
    let positive = 0, negative = 0;
    for (let i = 1; i < signal.length; ++i) {
        if (signal[i - 1] <= 0 && signal[i] > 0) positive++;
        if (signal[i - 1] >= 0 && signal[i] < 0) negative++;
    }
    if (positive < 2 || negative < 2) return false;
    for (let lag = Math.ceil(REFERENCE_RATE / 350); lag <= REFERENCE_RATE / 75; ++lag) {
        let cross = 0, energy = 0;
        for (let i = lag; i < signal.length; ++i) {
            const a = signal[i], b = signal[i - lag];
            cross += a * b;
            energy += a * a + b * b;
        }
        if (2 * cross > 0.75 * energy) return true;
    }
    return false;
}

// Compare against every possible delay, not the current packet. Use the
// strongest delayed copy to discount the answer locally. A spoken word can
// be present at the same time. Never send the estimated waveform upstream.
function overlapLevel(frame, reference) {
    const signal = waveform(frame);
    const mean = signal.reduce((sum, value) => sum + value, 0) / signal.length;
    let energy = 0;
    for (let i = 0; i < signal.length; ++i) {
        signal[i] -= mean;
        energy += signal[i] ** 2;
    }
    if (!energy) return { level: 0, voice: false };
    if (reference) {
        let best = 0, delay = 0, scale = 0, average = 0;
        const { samples } = reference;
        for (let start = 0; start <= samples.length - signal.length; ++start) {
            let sum = 0, power = 0, cross = 0;
            for (let i = 0; i < signal.length; ++i) {
                const sample = samples[start + i];
                sum += sample;
                power += sample * sample;
                cross += sample * signal[i];
            }
            power -= sum * sum / signal.length;
            if (power <= 0 || cross * cross <= best * power) continue;
            best = cross * cross / power;
            delay = start;
            scale = cross / power;
            average = sum / signal.length;
        }
        // With most of the energy explained by playback, a faint periodic
        // remainder is more likely to be another reflection than a speaker.
        if (best > energy * 0.9) return { level: 0, voice: false };
        for (let i = 0; i < signal.length; ++i)
            signal[i] -= scale * (samples[delay + i] - average);
    }
    let level = 0;
    for (const value of signal) level = Math.max(level, Math.abs(value));
    return { level, voice: level >= CLOUD_SPEECH_PEAK && voiced(signal) };
}

// What a monitor knows before a store names a default, and after the store
// is removed or replaced. UNSETTLED lists the groups a delta may have removed.
function noDefaults(id) {
    return { id, microphones: null, speakers: null, unsettled: [] };
}

function defaultStore(node) {
    return node.type === "PipeWire:Interface:Metadata" && Boolean(node.props) && node.props["metadata.name"] === "default";
}

// The defaults NODE, a default store, names: WirePlumber publishes the active
// ones on subject 0. pw-dump emits decoded JSON values.
// https://github.com/PipeWire/wireplumber/blob/master/src/scripts/default-nodes/apply-default-node.lua
function storeDefaults(node) {
    if (!Array.isArray(node.metadata) || node.metadata.length > 4096) throw new Error("discovery-default");
    const named = {};
    for (const entry of node.metadata) {
        if (entry.subject !== 0) continue;
        const group = entry.key === "default.audio.source" ? "microphones"
            : entry.key === "default.audio.sink" ? "speakers" : null;
        if (group === null) continue;
        const value = entry.value && entry.value.name;
        if (entry.type !== "Spa:String:JSON" || typeof value !== "string"
                || !/^[^\x00-\x1f\x7f]{1,200}$/.test(value))
            throw new Error("discovery-default");
        named[group] = value;
    }
    return named;
}

class Audio {
    constructor({ session, environment, clock, offers, level, fault, captureSink, playbackSource, input = () => {}, echo = () => {}, captured = () => {} }) {
        this.session = session;
        this.environment = {};
        for (const key of ["PATH", "HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME",
            "XDG_RUNTIME_DIR", "PIPEWIRE_RUNTIME_DIR", "PIPEWIRE_REMOTE", "LANG", "LC_ALL"])
            if (environment[key] !== undefined) this.environment[key] = environment[key];
        this.clock = clock;
        this.offers = offers;
        this.level = level;
        this.fault = fault;
        this.captureSink = captureSink;
        this.playbackSource = playbackSource;
        this.input = input;
        this.echo = echo;
        this.captured = captured;
        this.others = null;
        this.echoRoute = { state: "idle", reason: "" };
        this.echoLease = null;
        this.failedPair = null;
        this.children = new Map();
        this.closingFeeds = new Set();
        this.state = null;
        this.lifetime = { kind: "open" };
        this.devices = { microphones: [], speakers: [] };
        this.discovery = { kind: "idle", retries: 0 };
        this.nodes = new Map();
        this.graph = new Map();
        // One record per full read in flight of what monitor deltas touched
        // during it: the object ids they named and whether the defaults moved.
        this.reads = new Set();
        this.defaults = noDefaults(null);
        this.capture = null;
        this.resumeCapture = null;
        this.playback = null;
        this.feed = null;
        this.playbackFeed = null;
        this.lastPlayback = null;
        this.questionReference = null;
        this.lastLevel = -Infinity;
        this.levels = { capture: 0, playback: 0 };
        this.release = Promise.resolve();
        this.capturePort = {
            open: (e, done, failed) => this.openCapture(e, done, failed),
            close: (e, done, failed) => {
                const capture = this.capture, feed = this.feed;
                let endError;
                // The recorder stops independently of native turn completion.
                // This records audio sent/queued, never words recognized.
                let result = {};
                try {
                    if (capture?.gate !== null && capture?.gate !== undefined) {
                        if (capture.e.mode === "conversation" && this.state.playback?.kind === "playing")
                            this.resumeCapture = { gen: capture.e.gen,
                                floor: capture.gate.peaks.length === 0 ? 0 : Math.min(...capture.gate.peaks), frames: 0 };
                        if (!capture.rebinding && capture.gate.tail.length && capture.gate.opening === null) {
                            const bytes = capture.gate.tail;
                            const tail = bytes.subarray(0, bytes.length - bytes.length % 2);
                            if (tail.length) this.cloudFrame(capture, feed, tail, cloudLevel(tail), Math.min(...capture.gate.peaks), capture.gate.origin);
                        }
                        this.finishCloudInput(capture, feed);
                        result = { speech: capture.gate.committed };
                    }
                } catch (error) { endError = error; }
                return this.teardown("capture-close", ["capture"]).then(() => {
                    if (endError) return failed(endError);
                    done(result);
                    feed?.question?.close();
                });
            }
        };
        this.playbackPort = {
            start: (e, done, failed) => this.startPlayback(e, done, failed),
            flush: (e, done) => {
                const release = this.teardown("interrupt", ["playback"]);
                const result = this.lastPlayback;
                return release.then(() => done(result !== null && result.gen === e.gen
                    && result.op === e.target ? result : null));
            }
        };
    }

    observe(state) {
        const prior = this.state;
        const settings = prior?.settings;
        this.state = state;
        if (this.questionReference?.source !== state.approval?.op) this.questionReference = null;
        // The module has its own physical capture stream. A held press
        // admits only the recorder, and release must leave no microphone.
        const duplex = state.engine.kind === "duplex" && state.conversation?.kind !== "ended"
            && state.conversation?.purpose === "conversation" && state.gate?.kind === "up"
            && state.settings.holdToTalk !== true && state.input?.kind === "conversation";
        if (!duplex || prior?.gen !== state.gen) {
            this.failedPair = null;
            this.retireEcho();
        }
        if (duplex && (prior?.gen !== state.gen || prior?.conversation?.kind === "ended"))
            this.publishEcho("pending", "connecting");
        if (this.echoLease !== null && !this.session.canCapture(state)) {
            // The module also owns a microphone stream. Do not leave its
            // lease standing when the capture indicator withdraws.
            this.retireEcho();
        }
        if (settings?.microphone !== state.settings.microphone || settings?.speaker !== state.settings.speaker)
            this.judgeEcho();
        if (this.playback?.waiting && this.allowed("playback")) this.playback.wake?.();
        this.others?.observe(state);
    }

    allowed(kind) {
        const s = this.state;
        return this.lifetime.kind === "open" && s !== null
            && (kind === "playback" ? this.session.canPlayback(s) : this.session.canCapture(s))
            && (!(kind === "playback" ? this.capture !== null : this.playback !== null) || this.echoActive());
    }

    async spawn(kind, command, args = []) {
        if (this.lifetime.kind === "closed" || kind !== "discovery" && kind !== "volume"
                && !this.allowed(kind === "playback" ? "playback" : "capture"))
            throw new Error("audio-start-refused");
        const child = cp.spawn("setpriv", ["--pdeathsig", "KILL", "--", "python3", "-I",
            path.join(__dirname, "audio-child.py"), "outer", String(process.pid), command, ...args], {
            env: this.environment, stdio: ["pipe", "pipe", "pipe", "pipe", "pipe"]
        });
        const owner = { child, kind, stopping: false, since: this.clock.now(), diagnostic: "", exit: null,
            target: args.includes("--target") ? args[args.indexOf("--target") + 1] : null };
        this.children.set(child, owner);
        if (kind === "echo") child.stdout.resume();
        child.stdin.on("error", error => {
            if (kind === "echo") return; // The lease exit owns this failure.
            if (!owner.stopping && error.code !== "EPIPE") this.fault("audio-write-" + error.code);
        });
        child.stdio[3].on("error", error => {
            if (!owner.stopping && error.code !== "EPIPE") this.fault("audio-lease-" + error.code);
        });
        child.stderr.on("data", data => {
            owner.diagnostic = (owner.diagnostic + data.toString("utf8")).slice(-4096);
        });
        // close includes pipe closure, not just the direct child's exit.
        const closed = new Promise(resolve => {
            child.once("error", error => { owner.diagnostic = "spawn-" + error.code; });
            child.once("close", (code, signal) => {
                owner.exit = { code, signal };
                this.children.delete(child);
                resolve();
            });
        });
        owner.closed = closed;
        child.stdio[3].write("S");
        closed.then(() => {
            if (this.lifetime.kind === "open" && (kind === "capture" || kind === "playback")) this.offers(this.devices);
        });
        const ready = new Promise((resolve, reject) => {
            child.stdio[4].once("error", reject);
            child.stdio[4].once("data", data => {
                if (command === "pw-cli" && /^R[1-9]\d{0,9}$/.test(data.toString())) {
                    owner.pid = Number(data.toString().slice(1));
                    resolve();
                } else if (command !== "pw-cli" && data.equals(Buffer.from("R"))) resolve();
                else reject(new Error("audio-readiness"));
            });
            closed.then(() => reject(new Error("audio-child: " + owner.diagnostic.trim())));
        });
        // A failed start stops only this child; its caller owns the rest.
        try { await ready; }
        catch (error) { await this.stop(owner); throw error; }
        if (owner.stopping || this.lifetime.kind === "closed") throw new Error("audio-ended");
        return owner;
    }

    // Read-only node discovery. node.name is the stable target accepted by
    // pw-cat; the transient object id is never saved as a setting.
    discover() {
        if (this.lifetime.kind === "closed") return Promise.reject(new Error("audio-start-refused"));
        const prior = this.discovery;
        switch (prior.kind) {
        case "starting":
        case "monitoring":
            return prior.ready;
        case "retiring":
            return prior.closed.then(() => this.discover());
        case "failed":
            return Promise.reject(prior.error);
        case "waiting":
            this.clock.clear(prior.timer);
            break;
        case "idle":
            break;
        default:
            throw new Error("discovery-state: " + prior.kind);
        }
        const discovery = { kind: "starting", retries: prior.retries, ready: null };
        this.discovery = discovery;
        discovery.ready = this.monitor(discovery);
        return discovery.ready;
    }

    retireDiscovery(discovery, error) {
        if (discovery.kind === "retiring" || this.discovery !== discovery || this.lifetime.kind === "closed") return;
        discovery.kind = "retiring";
        discovery.closed = this.teardown("discovery-failed", ["discovery"]).then(() => {
            if (this.lifetime.kind === "closed") return;
            // pw-dump's monitor ends when its PipeWire connection ends.
            // Bound reconnection over this Audio lifetime, including flapping.
            if (discovery.retries === 3) {
                const exhausted = new Error("discovery-recovery-exhausted: " + error.message);
                this.discovery = { kind: "failed", error: exhausted };
                this.fault(exhausted.message);
                return;
            }
            const waiting = { kind: "waiting", retries: discovery.retries + 1, timer: null };
            this.discovery = waiting;
            waiting.timer = this.clock.set(() => {
                if (this.lifetime.kind === "closed" || this.discovery !== waiting) return;
                void this.discover().catch(error => this.fault(error.message));
            }, 250 * Math.pow(2, discovery.retries));
        });
        this.devices = { microphones: [], speakers: [] };
        this.nodes.clear();
        this.graph.clear();
        this.defaults = noDefaults(null);
        this.judgeEcho();
        this.offers(this.devices);
        this.failCapture("discovery-failed", error.message);
        this.fault(error.message);
    }

    async monitor(discovery) {
        let owner;
        try { owner = await this.spawn("discovery", "pw-dump", ["--monitor", "--no-colors"]); }
        catch (error) { this.retireDiscovery(discovery, error); throw error; }
        return new Promise((resolve, reject) => {
            let tail = "", size = 0, depth = 0, quoted = false, escaped = false, started = false;
            const { StringDecoder } = require("node:string_decoder");
            const decoder = new StringDecoder("utf8");
            const failed = error => {
                reject(error);
                this.retireDiscovery(discovery, error);
            };
            owner.child.stdout.on("data", data => {
                if (owner.stopping) return;
                try {
                    for (const char of decoder.write(data)) {
                        if (!started && /\s/.test(char)) continue;
                        if (!started && char !== "[") throw new Error("discovery-framing");
                        started = true;
                        tail += char;
                        size += Buffer.byteLength(char);
                        if (size > DISCOVERY_BYTES) throw new Error("discovery-overflow");
                        if (quoted) {
                            if (escaped) escaped = false;
                            else if (char === "\\") escaped = true;
                            else if (char === '"') quoted = false;
                        } else if (char === '"') quoted = true;
                        else if (char === "[" || char === "{") depth++;
                        else if (char === "]" || char === "}") depth--;
                        if (depth === 0 && !quoted) {
                            this.snapshot(JSON.parse(tail));
                            tail = "";
                            size = 0;
                            started = false;
                            discovery.kind = "monitoring";
                            resolve();
                        }
                    }
                } catch (error) { failed(error); }
            });
            // Only the lease end stops the monitor quietly. Any other end
            // retires discovery, so the next read starts a new monitor.
            owner.closed.then(() => {
                if (this.lifetime.kind === "closed") reject(new Error("discovery-ended"));
                else failed(new Error("discovery-exit: " + owner.diagnostic.trim()));
            });
        });
    }

    // OVERLAP is a full read's record of what monitor deltas touched while
    // it ran; null means none came.
    snapshot(snapshot, mode = "delta", overlap = null) {
        if (!Array.isArray(snapshot) || snapshot.length > 4096) throw new Error("discovery-shape");
        const held = { nodes: this.nodes, graph: this.graph, defaults: this.defaults };
        if (mode === "full") {
            this.nodes = new Map();
            this.graph = new Map();
            this.defaults = noDefaults(null);
        }
        for (const node of snapshot) {
            if (!Number.isSafeInteger(node.id)) throw new Error("discovery-id");
            if (mode === "delta") for (const read of this.reads) read.ids.add(node.id);
            if (node.info === null) {
                this.nodes.delete(node.id);
                this.graph.delete(node.id);
                if (node.id === this.defaults.id) this.defaults = noDefaults(null);
            }
            // A new store can arrive before WirePlumber names either device.
            // A later delta holds only changed entries. Removed entries are
            // freed unprinted (pw-dump.c metadata_property and metadata_dump), so
            // a delta, even `metadata: []`, may hide the removal of any
            // default it does not name. WirePlumber removes one when no node
            // is available, which can leave its node listed (rescan.lua,
            // apply-default-node.lua). settled() reads the store before use.
            // https://github.com/PipeWire/pipewire/blob/master/src/tools/pw-dump.c
            else if (defaultStore(node)) {
                const named = storeDefaults(node);
                const prior = node.id === this.defaults.id ? this.defaults : noDefaults(node.id);
                this.defaults = { ...prior, ...named,
                    unsettled: ["microphones", "speakers"].filter(group => !(group in named)) };
            }
            else if (node.type === "PipeWire:Interface:Node") {
                const prior = this.nodes.get(node.id);
                const props = node.info && node.info.props;
                if (!props) continue;
                const group = props["media.class"] === undefined ? (prior && prior.group)
                    : props["media.class"] === "Audio/Source" ? "microphones"
                    : props["media.class"] === "Audio/Sink" ? "speakers" : null;
                this.graphNode(node);
                if (!group) { this.nodes.delete(node.id); continue; }
                const value = props["node.name"] === undefined ? (prior && prior.value) : props["node.name"];
                if (typeof value === "string" && EchoCancel.reserved(value, this.graph.get(node.id).private)) {
                    this.nodes.delete(node.id);
                    continue;
                }
                const label = props["node.description"] || props["node.nick"] || (prior && prior.label) || value;
                if (typeof value !== "string" || !/^[^\x00-\x1f\x7f]{1,200}$/.test(value)
                        || typeof label !== "string" || !/^[^\x00-\x1f\x7f]+$/.test(label))
                    throw new Error("discovery-device");
                if (!this.nodes.has(node.id) && this.nodes.size >= 4096) throw new Error("discovery-nodes");
                // Retain only bounded offer data, never arbitrary properties
                // another client can add or remove indefinitely.
                this.nodes.set(node.id, { group, label: label.slice(0, 60), value });
            }
            else if (node.type === "PipeWire:Interface:Link" || node.type === "PipeWire:Interface:Client") {
                this.graphObject(node);
            }
        }
        if (mode === "delta" && this.defaults !== held.defaults)
            for (const read of this.reads) read.defaults = true;
        // What a delta named during the read keeps the monitor's state. The
        // delta may be newer than the read, and the monitor prints any later
        // change to that object as a further delta: a removal at once, any
        // other change after its sync (pw-dump.c registry_event_global_remove,
        // on_core_done).
        if (overlap !== null) {
            for (const id of overlap.ids)
                if (held.nodes.has(id)) this.nodes.set(id, held.nodes.get(id));
                else this.nodes.delete(id);
            for (const objectId of overlap.ids)
                if (held.graph.has(objectId)) this.graph.set(objectId, held.graph.get(objectId));
                else this.graph.delete(objectId);
            if (overlap.defaults) this.defaults = held.defaults;
        }
        const devices = { microphones: [], speakers: [] };
        for (const { group, label, value } of this.nodes.values()) {
            if (devices[group].some(item => item.value === value)) throw new Error("discovery-duplicate");
            devices[group].push({ label, value });
        }
        for (const group of Object.keys(devices)) {
            devices[group].sort((a, b) => a.value < b.value ? -1 : a.value > b.value ? 1 : 0);
            devices[group] = devices[group].slice(0, 32);
        }
        this.devices = devices;
        this.judgeEcho();
        this.others?.settle();
        this.offers(devices);
        if (this.feed?.question && this.choice("microphones", "microphone", this.state.settings,
                this.state.engine.kind).target !== this.capture.target)
            this.feed.question.phase = "invalid";
        if (this.capture !== null && !this.capture.rebinding && this.capture.from !== "echo-cancel" && this.capture.target !== null
                && !devices.microphones.some(item => item.value === this.capture.target))
            this.failCapture(this.lost("microphones", this.capture), "");
        if (this.playback !== null && this.playback.from !== "echo-cancel" && this.playback.target !== null
                && !devices.speakers.some(item => item.value === this.playback.target))
            this.failPlayback(this.lost("speakers", this.playback));
    }

    // GROUP's device under SETTING: the setting's, else the default, as
    // { target, from } with target null while no store names a default.
    choice(group, setting, settings, engine) {
        if (engine === "duplex" && this.echoRoute.state === "active")
            return { target: group === "microphones" ? this.echoLease.names.source : this.echoLease.speaker.name, from: "echo-cancel" };
        const configured = group === "microphones" && engine === "dictation" ? "" : settings[setting] || "";
        return configured === "" ? { target: this.defaults[group], from: "default" } : { target: configured, from: "setting" };
    }

    // The device of GROUP that ENGINE (a Session engine kind) uses under
    // SETTINGS: the one SETTING names, else the default, null before
    // discovery names it. A dictation engine's words are voxtype's, which
    // records the default source, so its captions, turn end and microphone check
    // hear that source too. The daemon's snapshot carries the microphone,
    // so Session keeps a microphone check's result with the source it heard.
    device(group, setting, settings, engine) {
        return this.choice(group, setting, settings, engine).target;
    }

    // The default of GROUP, read from the store when a delta may have
    // removed it. The read answers this use. It replaces the held defaults
    // only when no store delta came during it, which may be newer.
    async settled(group) {
        const before = this.defaults;
        if (!before.unsettled.includes(group)) return before[group];
        const stores = (await this.dump(["PipeWire:Interface:Metadata"])).filter(defaultStore);
        const store = stores.find(node => node.id === before.id) || stores[0];
        const read = store === undefined ? noDefaults(null) : { ...noDefaults(store.id), ...storeDefaults(store) };
        if (this.defaults !== before) return this.defaults.unsettled.includes(group) ? read[group] : this.defaults[group];
        if (read.id === before.id) {
            this.defaults = read;
            this.judgeEcho();
            // The daemon's check source follows the default microphone.
            if (read.microphones !== before.microphones) this.offers(this.devices);
        }
        return read[group];
    }

    async selected(group, setting) {
        const choice = this.choice(group, setting, this.state.settings, this.state.engine.kind);
        if (choice.from === "default") choice.target = await this.settled(group);
        if (choice.from !== "echo-cancel" && !this.devices[group].some(item => item.value === choice.target))
            throw new Error(this.lost(group, choice));
        return choice;
    }

    // A physical device is identified by its serial, not a recycled object id.
    echoTargets() {
        const chosen = {};
        for (const [group, setting] of [["microphones", "microphone"], ["speakers", "speaker"]]) {
            const choice = this.choice(group, setting, this.state.settings, "physical");
            const nodes = [...this.graph.values()].filter(node => node.kind === "node" && node.name === choice.target);
            if (nodes.length !== 1 || !this.physical(nodes[0], group)
                    || !this.devices[group].some(node => node.value === choice.target)) return null;
            chosen[setting] = nodes[0];
        }
        return chosen;
    }

    physical(node, group) {
        return node.media === (group === "microphones" ? "Audio/Source" : "Audio/Sink")
            && node.device !== null && node.virtual !== true && !EchoCancel.reserved(node.name, node.private)
            && Number.isSafeInteger(node.serial) && node.serial > 0;
    }

    graphNode(node) {
        const prior = this.graph.get(node.id), props = node.info.props;
        const read = (key, field) => props[key] === undefined ? prior?.[field] ?? null : props[key];
        const bounded = value => typeof value === "string" && value.length <= 200 ? value : null;
        // PipeWire can report no softVolumes until something writes a volume,
        // for mpv's own output for one. The stream then plays at channelVolumes.
        const sound = node.info.params?.Props?.find(row => row.channelVolumes?.length > 0);
        this.graphSet(node.id, { kind: "node", id: node.id,
            sound: sound ? { mute: sound.mute, channelVolumes: sound.channelVolumes, softMute: sound.softMute,
                softVolumes: sound.softVolumes?.length > 0 ? sound.softVolumes : sound.channelVolumes } : prior?.sound ?? null,
            name: bounded(read("node.name", "name")), media: bounded(read("media.class", "media")),
            role: bounded(read("media.role", "role")), voice: [true, "true"].includes(read("vgs.jarvis.voice", "voice")),
            state: bounded(node.info.state ?? prior?.state), group: bounded(read("node.group", "group")), linkGroup: bounded(read("node.link-group", "linkGroup")),
            target: String(read("target.object", "target")), serial: read("object.serial", "serial"),
            client: read("client.id", "client"), passive: read("node.passive", "passive"),
            private: [true, "true"].includes(read("vgs.jarvis.private", "private")),
            autoconnect: read("node.autoconnect", "autoconnect"), priority: read("priority.session", "priority"),
            device: /^\d{1,20}$/.test(String(read("device.id", "device"))) ? String(read("device.id", "device")) : null,
            virtual: [true, "true"].includes(read("node.virtual", "virtual")) });
    }

    graphObject(node) {
        const prior = this.graph.get(node.id), info = node.info;
        if (!info) return;
        if (node.type === "PipeWire:Interface:Client") {
            const pid = info.props?.["pipewire.sec.pid"] ?? prior?.pid;
            this.graphSet(node.id, { kind: "client", pid: Number.isSafeInteger(pid) ? pid : null });
        } else {
            // pw-dump's link info carries node ids and link state, including
            // paused passive EC links. The native module keeps those streams
            // passive until an application uses its source or sink.
            // https://github.com/PipeWire/pipewire/blob/1.6.10/src/tools/pw-dump.c
            const read = (key, field) => info[key] === undefined ? prior?.[field] ?? null : info[key];
            const output = read("output-node-id", "output"), input = read("input-node-id", "input"), state = read("state", "state");
            this.graphSet(node.id, { kind: "link", output: Number.isSafeInteger(output) ? output : null,
                input: Number.isSafeInteger(input) ? input : null,
                state: typeof state === "string" && state.length <= 30 ? state : null });
        }
    }

    graphSet(id, value) {
        if (!this.graph.has(id) && this.graph.size >= 4096) throw new Error("discovery-graph");
        this.graph.set(id, value);
    }

    publishEcho(state, reason = "") {
        if (this.echoRoute.state === state && this.echoRoute.reason === reason) return;
        this.echoRoute = { state, reason };
        this.echo(this.echoRoute);
    }

    async prepareEcho(capture) {
        if (this.state.engine.kind !== "duplex" || this.state.conversation?.purpose !== "conversation"
                || this.state.settings.holdToTalk === true || capture.e.mode !== "conversation" || this.echoLease !== null) return;
        for (const [group, setting] of [["microphones", "microphone"], ["speakers", "speaker"]]) {
            if (!this.state.settings[setting] && this.defaults.unsettled.includes(group)) await this.settled(group);
            if (this.capture !== capture || !this.allowed("capture")) return;
        }
        const pair = this.echoTargets();
        capture.pair = pair ? pair.microphone.serial + ":" + pair.speaker.serial : null;
        if (pair === null) {
            this.publishEcho("unavailable", "targets-missing");
            return;
        }
        // Missing modules and broken routes do not retry on their own node
        // removals, normal stream state deltas or each reply.
        if (this.failedPair === capture.pair) return;
        const route = EchoCancel.route(pair.microphone, pair.speaker);
        const lease = { ...route, key: capture.pair, owner: null, timer: null, settle: null };
        this.echoLease = lease;
        this.publishEcho("pending", "connecting");
        const ready = new Promise(resolve => { lease.settle = resolve; });
        const fail = () => {
            if (this.echoLease === lease) this.retireEcho("route-failed");
        };
        lease.timer = this.clock.set(fail, ECHO_WAIT_MS);
        void this.spawn("echo", "pw-cli").then(owner => {
            if (this.echoLease !== lease) return;
            lease.owner = owner;
            owner.closed.then(fail);
            owner.child.stdin.write(lease.line, error => { if (error) fail(); });
        }).catch(fail);
        await ready;
        // On a refusal, wait for the failed child to release before selecting
        // a physical recorder. A later generation owns its own attempt.
        await this.release;
    }

    retireEcho(reason = "") {
        const lease = this.echoLease;
        if (lease === null) {
            if (!reason && this.echoRoute.state === "pending") this.publishEcho("idle");
            return;
        }
        this.echoLease = null;
        this.clock.clear(lease.timer);
        lease.settle();
        void this.teardown("echo-retired", ["echo"]);
        if (reason) {
            this.failedPair = reason === "route-failed" ? lease.key : null;
            if (reason === "targets-changed" && this.state.playback.kind === "idle")
                this.publishEcho("pending", "connecting");
            else this.publishEcho("unavailable", reason);
        } else this.publishEcho("idle");

        // Invalidate the recorder before any more PCM can reach the provider.
        // Session still owns its close receipt and any successor admission.
        const capture = this.capture;
        if (capture?.from === "echo-cancel" && this.lifetime.kind === "open"
                && this.session.live(this.state, capture.e, "capture", ["opening", "open"])) this.rebindCapture(capture);
        if (this.playback?.from === "echo-cancel" && this.state?.playback?.kind === "playing")
            this.retargetPlayback(this.playback);
    }

    rebindCapture(capture) {
        if (capture.rebinding) return;
        capture.rebinding = true;
        if (capture.owner !== null) this.stop(capture.owner);
        queueMicrotask(() => {
            if (this.capture === capture)
                this.input({ type: "capture-rebind", gen: capture.e.gen, op: capture.e.op });
        });
    }

    judgeEcho() {
        const lease = this.echoLease, capture = this.capture;
        if (lease === null && (capture?.pair === undefined || capture.rebinding)) return;
        const pair = this.echoTargets();
        const key = pair ? pair.microphone.serial + ":" + pair.speaker.serial : null;
        if (lease === null) {
            if (capture.pair !== key && capture.target !== null) {
                this.failedPair = null;
                this.rebindCapture(capture);
            }
            return;
        }
        if (key !== lease.key) {
            this.retireEcho(pair === null ? "targets-missing" : "targets-changed");
            return;
        }
        if (!this.echoGraph(lease, pair)) {
            if (this.echoRoute.state === "active") this.retireEcho("route-failed");
            return;
        }
        if (this.echoRoute.state !== "active") {
            this.clock.clear(lease.timer);
            lease.settle();
            this.publishEcho("active");
        }
    }

    // pw-cli's local module is invisible to a remote pw-dump. The three
    // exported nodes must all belong to one client of the leased child.
    // VGS-2972 private graph, PipeWire 1.6.12: the module's client is
    // distinct from pw-cli's control client, though both have the same PID.
    echoGraph(lease, pair) {
        if (!lease.owner || lease.owner.stopping || lease.owner.exit !== null) return false;
        const objects = [...this.graph.values()];
        const nodes = {};
        const media = { capture: "Stream/Input/Audio", source: "Audio/Source", reference: "Stream/Input/Audio" };
        for (const [role, name] of Object.entries(lease.names)) {
            const found = objects.filter(node => node.kind === "node" && node.name === name);
            if (found.length !== 1) return false;
            const node = found[0];
            if (node.group !== lease.group || node.linkGroup !== lease.group || node.media !== media[role]
                    || node.private !== true || node.passive !== true || !Number.isSafeInteger(node.client)
                    || this.graph.get(node.client)?.pid !== lease.owner.pid
                    || node.client !== (nodes.capture?.client ?? node.client)) return false;
            const exposed = role === "source";
            if (node.autoconnect !== !exposed || (exposed && node.priority !== 0)) return false;
            nodes[role] = node;
        }
        if (nodes.capture.target !== String(pair.microphone.serial)
                || nodes.reference.target !== String(pair.speaker.serial)) return false;
        if (this.defaults.microphones === nodes.source.name) return false;
        let input = false, reference = false;
        for (const link of objects) {
            if (link.kind !== "link") continue;
            const connected = link.state === "active" || link.state === "paused";
            if (link.input === nodes.capture.id) {
                if (link.output !== pair.microphone.id || !connected) return false;
                input = true;
            }
            if (link.input === nodes.reference.id) {
                if (link.output !== pair.speaker.id || !connected) return false;
                reference = true;
            }
            if (link.output === nodes.source.id && this.graph.get(link.input)?.name !== lease.group + "-recorder")
                return false;
        }
        return input && reference;
    }

    echoActive(engine = this.state?.engine.kind) {
        if (engine !== "duplex" || this.echoRoute.state !== "active") return false;
        const { names: { source }, speaker } = this.echoLease;
        if (this.capture?.target != null && this.capture.target !== source) return false;
        if (this.playback?.target != null && this.playback.target !== speaker.name) return false;
        // A retired physical recorder/player still owns its child until close.
        return ![...this.children.values()].some(owner => (owner.kind === "capture" && owner.target !== source)
            || (owner.kind === "playback" && owner.target !== speaker.name));
    }

    // OtherSound tells Jarvis's player from other programs' by its mark.
    streamProperties(choice, role) {
        return JSON.stringify({ ...JSON.parse(STREAM_PROPERTIES), ...(role === "player" && { "vgs.jarvis.voice": true }),
            ...(choice.from === "echo-cancel" && { "node.name": this.echoLease.group + "-" + role }) });
    }

    // A device-lost reason: what was missing, where it came from, and what
    // the last read of GROUP held, bounded. JSON keeps a name control-free.
    lost(group, { target, from }) {
        const names = this.devices[group].slice(0, 3).map(item => item.value.slice(0, 60));
        return "device-lost target=" + JSON.stringify(target === null ? null : target.slice(0, 200)) + " from=" + from
            + " " + group + "=" + this.devices[group].length + JSON.stringify(names);
    }

    async openCapture(e, done, failed) {
        let capture = null;
        try {
            await this.release;
            if (!this.allowed("capture")) throw new Error("capture-refused");
            const resume = this.resumeCapture?.gen === e.gen ? this.resumeCapture : null;
            this.resumeCapture = null;
            capture = { kind: "opening", owner: null, e, failed, target: null, from: null, sound: "waiting", frames: 0, peak: 0, forwarded: 0,
                gate: this.state.engine.kind === "duplex" ? { active: false, remaining: 0, committed: false, open: 0, unbroken: false,
                    peaks: [], next: 0, tail: Buffer.alloc(0), origin: null, opening: [], openingPeak: 0,
                    resume, quiet: 0 } : null };
            this.capture = capture;
            await this.discover();
            if (!this.allowed("capture") || this.capture !== capture) return;
            await this.prepareEcho(capture);
            if (!this.allowed("capture") || this.capture !== capture || capture.rebinding) return;
            const choice = await this.selected("microphones", "microphone");
            if (!this.allowed("capture") || this.capture !== capture) return;
            if (choice.from === "echo-cancel" && this.echoRoute.state !== "active") {
                this.rebindCapture(capture);
                return;
            }
            const target = choice.target;
            capture.target = target;
            capture.from = choice.from;
            if (this.captureSink === null) throw new Error("speech-unavailable");
            const feed = this.captureSink(e);
            this.feed = feed;
            if (feed === null) throw new Error("speech-unavailable");
            if (feed.question) {
                feed.question.reference = this.questionReference;
                if (!feed.question.reference) feed.question.phase = "invalid";
            }
            feed.on("error", error => {
                if (this.capture === capture) this.failCapture("provider-disconnected", error.message);
            });
            if (!this.allowed("capture") || this.capture !== capture) return;
            const owner = await this.spawn("capture", "pw-record", [
                "--raw", "--latency", String(NODE_LATENCY_MS) + "ms", "--rate", String(PCM_RATE), "--channels", "1", "--format", "s16",
                "--target", target,
                "--properties", this.streamProperties(choice, "recorder"), "-"
            ]);
            if (this.capture !== capture || capture.rebinding) {
                this.stop(owner);
                return;
            }
            capture.owner = owner;
            capture.kind = "open";
            let tail = Buffer.alloc(0);
            let opened = false;
            owner.child.stdout.on("data", data => {
                if (owner.stopping || capture.rebinding || this.capture !== capture) return;
                // Observe the recorder before its first sample can publish capture-opened.
                const origin = feed.captureOrigin?.() ?? null;
                const frame = Buffer.concat([tail, data]);
                tail = frame.subarray(frame.length - frame.length % 2);
                const pcm = frame.subarray(0, frame.length - frame.length % 2);
                if (!opened && pcm.length !== 0) {
                    opened = true;
                    if (this.allowed("capture")) done();
                }
                if (this.capture !== capture) return;
                if (pcm.length > BUFFER_BYTES || feed.writableLength + pcm.length > BUFFER_BYTES) {
                    this.failCapture("capture-overflow", "");
                    return;
                }
                const inputPeak = peak(pcm);
                capture.frames += pcm.length / 2;
                capture.peak = Math.max(capture.peak, inputPeak);
                if (feed.question && !this.questionInput(feed.question, pcm)) return;
                if (capture.gate === null) {
                    capture.forwarded += pcm.length / 2;
                    if (!feed.write(pcm)) owner.child.stdout.pause();
                } else {
                    try { if (!this.feedCloudInput(capture, feed, data, origin)) owner.child.stdout.pause(); }
                    catch (error) { this.failCapture("input-end", error.message); }
                }
                if (this.capture !== capture) return;
                this.reportLevel(e.gen, "capture", pcm);
                if (e.mode !== "check") {
                    if (inputPeak > SILENT_PEAK) {
                        if (capture.sound === "silent") this.input({ type: "input-sound", gen: e.gen, op: e.op, device: target });
                        capture.sound = "heard";
                    } else if (capture.sound === "waiting" && capture.frames >= SILENT_FRAMES) {
                        capture.sound = "silent";
                        this.input({ type: "input-silent", gen: e.gen, op: e.op, device: target });
                    }
                }
            });
            feed.on("drain", () => { if (!owner.stopping) owner.child.stdout.resume(); });
            owner.closed.then(() => {
                if (this.capture !== capture || owner.stopping || capture.rebinding) return;
                if (capture.from === "echo-cancel") this.retireEcho("route-failed");
                else void this.captureExited(capture, owner);
            });
            if (!this.allowed("capture")) await this.teardown("capture-refused", ["capture"]);
        } catch (error) {
            if (capture !== null && (this.capture !== capture || capture.rebinding)) return;
            if (capture?.from === "echo-cancel") {
                this.retireEcho("route-failed");
                return;
            }
            if (capture !== null) capture.kind = "failed";
            await this.teardown("capture-failed", ["capture"]);
            failed(error.message.startsWith("device-lost ") ? error.message : "audio-start: " + error.message);
        }
    }

    // The core's independent recorder starts only after this held source
    // measures quiet. A coalesced read spanning start cannot prove onset
    // after the acknowledgement. A second burst can change a first "yes".
    questionInput(hold, pcm) {
        if (hold.phase === "quiet" || hold.phase === "starting") {
            if (peak(pcm) >= CLOUD_SPEECH_PEAK) {
                hold.quiet = 0;
                if (hold.phase === "starting") hold.phase = "invalid";
            } else if (hold.phase === "quiet") {
                hold.quiet += pcm.length / 2;
                if (hold.quiet >= PCM_RATE) {
                    hold.phase = "starting";
                    hold.begin();
                }
            }
            return false;
        }
        // A late reflection can supply the final word even after quiet.
        // Compare the same 20 ms frames used for overlapping playback.
        const bytes = hold.tail ? Buffer.concat([hold.tail, pcm]) : pcm;
        let offset = 0;
        while (offset + CLOUD_FRAME_BYTES <= bytes.length) {
            const frame = bytes.subarray(offset, offset + CLOUD_FRAME_BYTES);
            if (peak(frame) >= CLOUD_SPEECH_PEAK && overlapLevel(frame, hold.reference).level < CLOUD_SPEECH_PEAK)
                hold.phase = "invalid";
            offset += CLOUD_FRAME_BYTES;
        }
        hold.tail = Buffer.from(bytes.subarray(offset));
        // Count quiet samples across read boundaries, even when the pipe
        // coalesces the gap and the next word into a single read.
        for (let i = 0; i < pcm.length && hold.phase !== "invalid"; i += 2) {
            if (Math.abs(pcm.readInt16LE(i)) >= CLOUD_SPEECH_PEAK) {
                if (hold.phase === "heard" && hold.quiet >= CLOUD_HANGOVER_FRAMES) hold.phase = "invalid";
                else hold.phase = "heard";
                hold.quiet = 0;
            } else hold.quiet++;
        }
        return hold.phase === "heard";
    }

    finishCloudInput(capture, feed) {
        const gate = capture.gate;
        if (!gate.active) return;
        gate.active = false;
        gate.candidate = null;
        gate.remaining = 0;
        gate.open = 0;
        const committed = feed.endInput();
        feed.speechEnd?.(committed);
        gate.committed = committed || gate.committed;
    }

    feedCloudInput(capture, feed, pcm, origin) {
        let ready = true;
        const gate = capture.gate;
        // The earliest byte owns a frame, including a sample split across pipe reads.
        const firstOrigin = gate.tail.length ? gate.origin : origin;
        const bytes = gate.tail.length ? Buffer.concat([gate.tail, pcm]) : pcm;
        const end = bytes.length - bytes.length % CLOUD_FRAME_BYTES;
        gate.tail = Buffer.from(bytes.subarray(end));
        gate.origin = end === 0 ? firstOrigin : origin;
        for (let offset = 0; offset < end; offset += CLOUD_FRAME_BYTES) {
            if (this.capture !== capture) return false;
            const frame = bytes.subarray(offset, offset + CLOUD_FRAME_BYTES);
            const frameOrigin = offset === 0 ? firstOrigin : origin;
            const level = cloudLevel(frame);
            const replying = capture.e.mode === "conversation" && this.state.duplex?.kind === "full"
                && (this.state.playback?.kind === "playing" || gate.reference?.until >= this.clock.now());
            // The answer's own level is not the room floor. An echo held
            // through the quiet interval must not drown out the next word.
            if (!replying) {
                gate.reference = null;
                gate.candidate = null;
                gate.peaks[gate.next] = level;
                gate.next = (gate.next + 1) % (CLOUD_FLOOR_FRAMES * 2 / CLOUD_FRAME_BYTES);
            }
            const floor = gate.peaks.length === 0 ? 0 : Math.min(...gate.peaks);
            // After half-duplex playback the first sound could be the tail
            // of speech the closed recorder missed. Relearn the room while
            // waiting so a change in steady noise cannot keep capture closed.
            if (gate.resume !== null) {
                gate.resume.frames += frame.length / 2;
                const baseline = gate.resume.frames < CLOUD_FLOOR_FRAMES ? gate.resume.floor : floor;
                const threshold = Math.max(CLOUD_SPEECH_PEAK, baseline * CLOUD_SPEECH_RATIO);
                gate.quiet = level < threshold ? gate.quiet + frame.length / 2 : 0;
                if (gate.quiet < CLOUD_HANGOVER_FRAMES) continue;
                gate.resume = null;
            }
            if (replying) {
                ready = this.overlapFrame(capture, feed, frame, floor, frameOrigin) && ready;
                continue;
            }
            if (gate.opening === null) {
                ready = this.cloudFrame(capture, feed, frame, level, floor, frameOrigin) && ready;
                continue;
            }
            // Speech may precede the first room sample. Keep at most one
            // floor window locally until a gap distinguishes the opening
            // speech from steady noise. Store only the frame's own bytes.
            gate.opening.push({ pcm: Buffer.from(frame), level, origin: frameOrigin });
            gate.openingPeak = Math.max(gate.openingPeak, level);
            if (floor >= CLOUD_SPEECH_PEAK && gate.openingPeak < floor * CLOUD_SPEECH_RATIO && gate.next !== 0) continue;
            const opening = gate.opening;
            gate.opening = null;
            for (const saved of opening) {
                if (this.capture !== capture) return false;
                ready = this.cloudFrame(capture, feed, saved.pcm, saved.level, floor, saved.origin) && ready;
            }
        }
        return ready;
    }

    overlapFrame(capture, feed, frame, floor, origin) {
        const gate = capture.gate;
        const { level, voice } = overlapLevel(frame, gate.reference);
        // A forwarded answer can start during an open segment. Count new
        // evidence for this reply even then, without resending its input.
        const reply = this.state.playback?.kind === "playing" ? this.state.playback : null;
        if (gate.reply !== reply?.op) {
            gate.reply = reply?.op;
            gate.candidate = null;
        }
        if (gate.active && !reply) return this.cloudFrame(capture, feed, frame, level, floor, origin);
        const threshold = Math.max(CLOUD_SPEECH_PEAK, floor * CLOUD_SPEECH_RATIO);
        const candidate = gate.candidate ??= [];
        if (!gate.active && !candidate.length && level < threshold) return true;
        const voiced = voice && level >= threshold;
        candidate.push(gate.active ? { voice: voiced } : { pcm: Buffer.from(frame), origin, level, voice: voiced });
        if (candidate.length > OVERLAP_FRAMES) candidate.shift();
        const confirmed = candidate.filter(saved => saved.voice).length >= VOICED_FRAMES;
        if (gate.active) {
            if (confirmed) gate.candidate = null;
            return this.cloudFrame(capture, feed, frame, level, floor, origin, confirmed);
        }
        if (!confirmed) return true;
        gate.candidate = null;
        gate.opening = null;
        let ready = true;
        for (const saved of candidate) {
            if (this.capture !== capture) return false;
            ready = this.cloudFrame(capture, feed, saved.pcm, saved.level, floor, saved.origin) && ready;
        }
        return ready;
    }

    cloudFrame(capture, feed, frame, level, floor, origin, confirmedOverlap = false) {
        const gate = capture.gate, e = capture.e;
        const speech = Math.max(CLOUD_SPEECH_PEAK, floor * CLOUD_SPEECH_RATIO);
        const samples = frame.length / 2;
        if (level >= speech) {
            feed.speechFrame?.(!gate.active, confirmedOverlap);
            gate.active = true;
            gate.remaining = CLOUD_HANGOVER_FRAMES;
        } else gate.remaining = Math.max(0, gate.remaining - samples);
        let ready = true;
        if (gate.active) {
            if (feed.writableLength + frame.length > BUFFER_BYTES) {
                this.failCapture("capture-overflow", "");
                return false;
            }
            capture.forwarded += samples;
            ready = feed.writeCaptured ? feed.writeCaptured(frame, origin) : feed.write(frame);
            if (gate.remaining === 0) this.finishCloudInput(capture, feed);
        }
        // A floor that requires a speech peak above nominal full scale
        // signals an overloaded room even if the gate never opens.
        gate.open = gate.active || speech > 32768 ? gate.open + samples : 0;
        if (gate.unbroken && gate.open === 0) {
            gate.unbroken = false;
            this.input({ type: "input-sound", gen: e.gen, op: e.op, device: capture.target });
        } else if (!gate.unbroken && gate.open >= CLOUD_UNBROKEN_FRAMES && e.mode === "conversation") {
            gate.unbroken = true;
            this.captured({ gen: e.gen, op: e.op, frames: capture.frames, peak: capture.peak, forwarded: capture.forwarded, unbroken: true });
            this.input({ type: "input-unbroken", gen: e.gen, op: e.op, device: capture.target });
        }
        return ready;
    }

    // A stream exit and a node-removal message arrive on separate pipes.
    // Read a fresh snapshot before deciding whether the selected device was
    // lost. This one-shot read belongs to the same discovery owner.
    async captureExited(capture, owner) {
        await this.teardown("capture-failed", ["capture"]);
        if (!this.session.live(this.state, capture.e, "capture", ["opening", "open"])) return;
        try {
            await this.refreshDevices();
            if (!this.session.live(this.state, capture.e, "capture", ["opening", "open"])) return;
            capture.failed(this.devices.microphones.some(item => item.value === capture.target)
                ? "capture-exit-" + (owner.exit.signal || owner.exit.code) : this.lost("microphones", capture));
        } catch (error) {
            // The monitor's list stands: a failed read stopped only its own child.
            this.fault("device-probe: " + error.message);
            if (this.session.live(this.state, capture.e, "capture", ["opening", "open"]))
                capture.failed("device-probe: " + error.message);
        }
    }

    // A full read replaces the held list except where a monitor delta came
    // during it; snapshot() keeps the monitor's state there.
    async refreshDevices() {
        const overlap = { ids: new Set(), defaults: false };
        this.reads.add(overlap);
        let read;
        try { read = await this.dump([]); }
        finally { this.reads.delete(overlap); }
        this.snapshot(read, "full", overlap);
    }

    // One pw-dump read of the objects ARGS match, a one-shot child of the
    // discovery owner. A failed read stops only this child.
    async dump(args) {
        const owner = await this.spawn("discovery", "pw-dump", args);
        const chunks = [];
        let bytes = 0, overflow = false;
        owner.child.stdout.on("data", data => {
            bytes += data.length;
            if (bytes > DISCOVERY_BYTES) {
                overflow = true;
                void this.stop(owner);
            } else chunks.push(data);
        });
        await owner.closed;
        if (overflow) throw new Error("discovery-overflow");
        if (owner.stopping) throw new Error("discovery-ended");
        if (owner.exit.code !== 0) throw new Error("discovery-exit: " + owner.diagnostic.trim());
        // pw-dump prints nothing when no object matches (pw-dump.c dump_objects).
        const text = Buffer.concat(chunks).toString("utf8");
        const read = text.trim() === "" ? [] : JSON.parse(text);
        if (!Array.isArray(read) || read.length > 4096) throw new Error("discovery-shape");
        return read;
    }

    failCapture(reason, diagnostic) {
        const capture = this.capture;
        if (capture === null || capture.kind === "failed" || (capture.owner !== null && capture.owner.stopping)) return;
        capture.kind = "failed";
        void this.teardown(reason, ["capture"]).then(() => capture.failed(reason));
        if (diagnostic !== "") this.fault(reason + ": " + diagnostic.slice(0, 200));
    }

    reportLevel(gen, channel, pcm) {
        if (pcm.length === 0) return;
        let square = 0;
        for (let i = 0; i < pcm.length; i += 2) square += (pcm.readInt16LE(i) / 32768) ** 2;
        this.levels[channel] = Math.min(1, Math.sqrt(square / (pcm.length / 2)));
        const at = this.clock.now();
        if (at - this.lastLevel >= 1000 / 30) {
            this.lastLevel = at;
            this.level(gen, { ...this.levels });
        }
    }

    /** Return a lower bound, never received PCM or an estimate of word timing. */
    playbackResult(playback) {
        const heardFrames = Math.max(0, playback.written - Math.ceil(
            PCM_RATE * (PLAYBACK_LEAD_MS + NODE_LATENCY_MS) / 1000));
        let end = 0;
        for (const word of playback.words) {
            if (word.frame > heardFrames) break;
            end = word.end;
        }
        return Object.freeze({ gen: playback.e.gen, op: playback.e.op, source: playback.e.source,
            writtenFrames: playback.written, heardFrames, heardText: playback.text.slice(0, end).trimEnd() });
    }

    // One waiter belongs to the playback operation, whether blocked on input,
    // the clock or pw-cat. Teardown wakes it and removes every listener/timer.
    waitPlayback(playback, stream, event, ms, submit) {
        return new Promise((resolve, reject) => {
            let timer = null;
            let finished = false;
            const finish = error => {
                if (finished) return;
                finished = true;
                if (timer !== null) this.clock.clear(timer);
                if (stream !== null) {
                    if (event !== null) stream.removeListener(event, ready);
                    stream.removeListener("close", ready);
                    stream.removeListener("end", ready);
                    stream.removeListener("error", finish);
                }
                playback.wake = null;
                if (error) reject(error); else resolve();
            };
            const ready = () => finish();
            playback.wake = ready;
            if (stream !== null) {
                if (event !== null) stream.once(event, ready);
                stream.once("close", ready);
                stream.once("end", ready);
                stream.once("error", finish);
            } else if (ms !== null) timer = this.clock.set(ready, ms);
            if (submit !== undefined) {
                try { submit(finish); }
                catch (error) { finish(error); }
            }
        });
    }

    playbackPacket(playback, packet) {
        const pcm = Buffer.isBuffer(packet) ? packet : packet && packet.pcm;
        if (!Buffer.isBuffer(pcm) || pcm.length > BUFFER_BYTES || pcm.length % 2 !== 0)
            throw new Error("playback-frame");
        const sentence = Buffer.isBuffer(packet) ? undefined : packet && packet.sentence;
        if (sentence !== undefined) {
            if (sentence === null || typeof sentence.text !== "string" || sentence.text.trim() === ""
                    || !Number.isSafeInteger(sentence.frames) || sentence.frames < pcm.length / 2
                    || sentence.frames > SENTENCE_FRAMES || playback.received < playback.sentenceEnd)
                throw new Error("playback-sentence");
            const separator = playback.text === "" ? "" : " ";
            if (Buffer.byteLength(playback.text + separator + sentence.text) > TRANSCRIPT_BYTES)
                throw new Error("playback-transcript-overflow");
            const base = playback.text.length + separator.length;
            const words = sentence.words === undefined
                ? [{ frame: sentence.frames, end: sentence.text.length }] : sentence.words;
            if (!Array.isArray(words) || words.length === 0 || playback.words.length + words.length > 4096)
                throw new Error("playback-words");
            let frame = 0, end = 0;
            for (const word of words) {
                // Providers supply actual alignment, not proportional guesses.
                // A missing alignment credits only the completed sentence.
                if (word === null || typeof word !== "object"
                        || !Number.isSafeInteger(word.frame) || word.frame <= frame || word.frame > sentence.frames
                        || !Number.isSafeInteger(word.end) || word.end <= end || word.end > sentence.text.length
                        || (word.end < sentence.text.length
                            && !/\s/u.test(sentence.text[word.end - 1]) && !/\s/u.test(sentence.text[word.end])))
                    throw new Error("playback-words");
                frame = word.frame;
                end = word.end;
                playback.words.push({ frame: playback.received + frame, end: base + end });
            }
            if (frame !== sentence.frames || end !== sentence.text.length) throw new Error("playback-words");
            playback.text += separator + sentence.text;
            playback.sentenceEnd = playback.received + sentence.frames;
        }
        playback.received += pcm.length / 2;
        return pcm;
    }

    // Keep the one provider stream and its packet position across route loss.
    // A new player waits for both the old player and the recorder to close.
    retargetPlayback(playback) {
        playback.target = null;
        playback.from = null;
        const retiring = [...this.children.values()].filter(owner => owner.kind === "playback");
        this.release = Promise.all([this.release, ...retiring.map(owner => this.stop(owner))]).then(() => {});
        playback.wake?.();
    }

    async openPlayer(playback) {
        while (this.playback === playback) {
            await this.release;
            if (this.playback !== playback) return null;
            if (!this.allowed("playback")) {
                playback.waiting = true;
                await this.waitPlayback(playback, null, null, null);
                playback.waiting = false;
                continue;
            }
            const choice = await this.selected("speakers", "speaker");
            if (this.playback !== playback) return null;
            if (choice.from === "echo-cancel" && this.echoRoute.state !== "active") continue;
            playback.target = choice.target;
            playback.from = choice.from;
            let owner;
            try {
                owner = await this.spawn("playback", "pw-cat", [
                    "--playback", "--raw", "--latency", String(NODE_LATENCY_MS) + "ms", "--rate", String(PCM_RATE),
                    "--channels", "1", "--format", "s16", "--target", choice.target,
                    "--properties", this.streamProperties(choice, "player"), "-"
                ]);
            } catch (error) {
                if (this.playback !== playback) return null;
                if (playback.from === "echo-cancel") this.retireEcho("route-failed");
                if (playback.target === null) continue;
                throw error;
            }
            owner.child.stdout.resume();
            if (this.playback !== playback) return null;
            if (owner.stopping) continue;
            if (!this.allowed("playback")) throw new Error("playback-refused");
            playback.kind = "feeding";
            playback.owner = owner;
            owner.closed.then(() => {
                if (this.playback !== playback || playback.kind !== "feeding" || owner.stopping) return;
                if (playback.from === "echo-cancel") this.retireEcho("route-failed");
                else this.failPlayback("playback-exit-" + (owner.exit.signal || owner.exit.code));
            });
            return owner;
        }
        return null;
    }

    async writePlayback(playback, owner, frame, spoken) {
        let offset = 0;
        while (offset < frame.length && this.playback === playback) {
            if (owner.stopping) {
                owner = await this.openPlayer(playback);
                if (owner === null) return;
            }
            const now = this.clock.now();
            // Rebase after starvation or a stalled event loop. No catch-up burst.
            playback.frontier = Math.max(playback.frontier === null ? now : playback.frontier, now);
            const available = Math.floor((now + PLAYBACK_LEAD_MS - playback.frontier) * PCM_RATE / 1000);
            const needed = Math.min((frame.length - offset) / 2, PCM_RATE * NODE_LATENCY_MS / 1000);
            if (available < needed) {
                await this.waitPlayback(playback, null, null,
                    Math.max(1, Math.ceil(playback.frontier - now - PLAYBACK_LEAD_MS + needed * 1000 / PCM_RATE)));
                continue;
            }
            const bytes = needed * 2;
            const pcm = frame.subarray(offset, offset + bytes);
            // Voice mute writes silence of the same length for spoken words,
            // so pacing, the written count and the acknowledgement run as for
            // a heard reply, and the level below still reads the voice for
            // the speaking look.
            const out = spoken && this.state.voiceMute.kind === "on" ? Buffer.alloc(bytes) : pcm;
            const gate = this.capture?.gate;
            if (playback.question !== undefined || spoken && gate && this.state.duplex?.kind === "full") {
                const prior = playback.question !== undefined ? this.questionReference : gate.reference;
                const samples = prior?.samples ?? new Float64Array(REFERENCE_SAMPLES);
                const chunk = waveform(out);
                samples.copyWithin(0, chunk.length);
                samples.set(chunk, samples.length - chunk.length);
                if (playback.question !== undefined) this.questionReference = { source: playback.e.source, samples };
                else gate.reference = { samples, until: playback.frontier + REFERENCE_SAMPLES * 1000 / REFERENCE_RATE };
            }
            // Node calls the write callback when this chunk is handled. Keep
            // only one paced chunk pending; Session owns a stalled player's
            // deadline. Flush also wakes this waiter before the late callback.
            // https://nodejs.org/api/stream.html#writablewritechunk-encoding-callback
            const written = this.waitPlayback(playback, owner.child.stdin, null, null,
                acknowledged => owner.child.stdin.write(out, acknowledged));
            playback.written += bytes / 2;
            playback.frontier += bytes * 1000 / (PCM_RATE * 2);
            offset += bytes;
            this.reportLevel(playback.e.gen, "playback", pcm);
            await written;
            if (this.playback !== playback) return;
            if (owner.stopping) continue;
            if (owner.exit !== null || owner.child.stdin.destroyed)
                throw new Error("playback-pipe-closed");
        }
    }

    async startPlayback(e, done, failed) {
        if (this.playback !== null) { failed("playback-busy"); return; }
        // Install the operation before the first await. An immediate flush must
        // retire startup too, even before there is a source or audio child.
        const playback = { kind: "starting", e, failed, target: null, from: null, wake: null, owner: null, waiting: false,
            written: 0, received: 0, frontier: null, text: "", words: [], sentenceEnd: 0 };
        this.playback = playback;
        try {
            await this.release;
            if (this.playback !== playback) return;
            if (!this.allowed("playback")) throw new Error("playback-refused");
            // A start earcon precedes the first capture, which otherwise
            // starts device discovery. Both paths share that one owner.
            await this.discover();
            if (this.playback !== playback) return;
            if (!this.allowed("playback")) throw new Error("playback-refused");
            if (this.playbackSource === null) throw new Error("playback-source-unavailable");
            const handed = this.playbackSource(e.source);
            if (handed === null) throw new Error("playback-source-unavailable");
            const { readable: source, spoken } = handed;
            playback.question = handed.question;
            if (!(source instanceof Readable)) throw new Error("playback-source");
            this.playbackFeed = source;
            source.on("error", error => {
                if (this.playback === playback) this.failPlayback("playback-source: " + error.message);
            });
            if (this.playback !== playback) {
                await this.teardown("playback-retired", ["playback"]);
                return;
            }
            const unit = source.readableObjectMode ? BUFFER_BYTES : 1;
            const duplex = source.writableHighWaterMark !== undefined;
            const queueLimit = sourceLimit(source.readableObjectMode, duplex);
            // A compliant stream can cross its high-water mark by one chunk.
            const queueAllowance = queueLimit + BUFFER_BYTES / unit;
            if (!Number.isSafeInteger(source.readableHighWaterMark) || source.readableHighWaterMark > queueLimit
                    || (duplex && (!Number.isSafeInteger(source.writableHighWaterMark)
                        || source.writableHighWaterMark > queueLimit))
                    || source.readableEncoding !== null)
                throw new Error("playback-source-buffer");
            while (this.playback === playback) {
                if (playback.owner === null || playback.owner.stopping) {
                    if (!await this.openPlayer(playback)) return;
                }
                if (source.readableLength > queueAllowance || (duplex && source.writableLength > queueAllowance))
                    throw new Error("playback-source-buffer");
                const packet = source.read(source.readableObjectMode ? undefined
                    : Math.min(BUFFER_BYTES, source.readableLength || BUFFER_BYTES));
                if (packet === null) {
                    if (source.readableEnded) break;
                    if (source.destroyed) throw new Error("playback-source-closed");
                    await this.waitPlayback(playback, source, "readable");
                    continue;
                }
                const pcm = this.playbackPacket(playback, packet);
                await this.writePlayback(playback, playback.owner, pcm, spoken);
            }
            const owner = playback.owner;
            if (this.playback !== playback || owner.stopping) return;
            if (playback.received < playback.sentenceEnd) throw new Error("playback-sentence-incomplete");
            if (playback.question !== undefined && (playback.text !== playback.question
                    || playback.written !== playback.received || !playback.written))
                throw new Error("playback-question-incomplete");
            playback.kind = "draining";
            owner.child.stdin.end();
            await owner.closed;
            if (this.playback !== playback) return;
            // A lost route can retire the player after the last packet.
            // There is no source left to reopen, but Session still owns the
            // play operation until its close acknowledgement.
            if (!owner.stopping && owner.exit.code !== 0) throw new Error("playback-exit-" + (owner.exit.signal || owner.exit.code));
            await this.teardown("playback-complete", ["playback"]);
            done(this.playbackResult(playback));
        } catch (error) {
            if (this.playback !== playback) return;
            await this.teardown("playback-failed", ["playback"]);
            failed(error.message);
        }
    }

    failPlayback(reason) {
        const playback = this.playback;
        if (playback === null || playback.kind === "failed") return;
        playback.kind = "failed";
        void this.teardown("playback-failed", ["playback"]).then(() => playback.failed(reason));
    }

    // Mark an owner before closing its pipes so its callbacks cannot treat a
    // requested stop as a device failure or reopen capture.
    stop(owner) {
        if (!owner.stopping) owner.since = this.clock.now();
        owner.stopping = true;
        owner.child.stdio[3].end();
        owner.child.stdin.destroy();
        return owner.closed;
    }

    // A destroyed feed still holds release until its close event. Keep the
    // same receipt for teardown and the waiting-Talk diagnostic.
    closeFeed(kind, feed) {
        const owner = { kind, since: this.clock.now() };
        this.closingFeeds.add(owner);
        return new Promise(resolve => feed.once("close", () => {
            this.closingFeeds.delete(owner);
            resolve();
        }));
    }

    waitingOwners() {
        const now = this.clock.now();
        const owners = [];
        for (const child of this.children.values()) {
            if (child.kind !== "capture" && child.kind !== "playback") continue;
            const ageMs = Math.floor(now - child.since);
            owners.push({ kind: child.kind + "-child", ageMs });
            // The live feed was handed to this operation before it spawned.
            // Once stopping, the feed's own close receipt supplies its age.
            const feed = child.kind === "capture" ? this.feed : this.playbackFeed;
            if (!child.stopping && feed !== null && !feed.closed)
                owners.push({ kind: child.kind + "-feed", ageMs });
        }
        for (const feed of this.closingFeeds)
            owners.push({ kind: feed.kind + "-feed", ageMs: Math.floor(now - feed.since) });
        return owners;
    }

    // The release path for every owner of KINDS and the state they feed.
    teardown(reason, kinds) {
        const owners = [...this.children.values()].filter(owner => kinds.includes(owner.kind));
        const feeds = [];
        for (const owner of owners) this.stop(owner);
        if (kinds.includes("capture")) {
            const capture = this.capture;
            this.levels.capture = 0;
            if (this.capture !== null && this.capture.kind !== "failed") this.capture.kind = "retired";
            this.capture = null;
            if (this.feed !== null) {
                if (!this.feed.closed) feeds.push(this.closeFeed("capture", this.feed));
                this.feed.destroy();
                this.feed = null;
            }
            if (capture !== null) this.captured({ gen: capture.e.gen, op: capture.e.op,
                frames: capture.frames, peak: capture.peak, forwarded: capture.forwarded });
        }
        if (kinds.includes("playback")) {
            this.levels.playback = 0;
            if (this.playback !== null) {
                this.lastPlayback = this.playbackResult(this.playback);
                if (this.playback.kind !== "failed") this.playback.kind = "retired";
                if (this.playback.wake !== null) this.playback.wake();
            }
            this.playback = null;
            if (this.playbackFeed !== null) {
                if (!this.playbackFeed.closed) feeds.push(this.closeFeed("playback", this.playbackFeed));
                this.playbackFeed.destroy();
                this.playbackFeed = null;
            }
        }
        const release = Promise.all(owners.map(owner => owner.closed).concat(feeds)).then(() => {});
        this.release = Promise.all([this.release, release]).then(() => {});
        return this.release;
    }

    close(reason) {
        this.lifetime = { kind: "closed" };
        if (this.discovery.kind === "waiting") this.clock.clear(this.discovery.timer);
        this.retireEcho();
        this.others?.observe(null);
        return this.teardown(reason, ["capture", "playback", "discovery", "volume"]);
    }
}

module.exports = { Audio, sourceLimit, peak, SILENT_PEAK, PCM_RATE, SENTENCE_FRAMES };
