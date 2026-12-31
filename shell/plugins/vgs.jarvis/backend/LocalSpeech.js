// The local speech row of the chained engine: one daemon-owned sidecar,
// started from the runtime local setup published, in a private network
// namespace and under the daemon's parent-death signal. Audio's PCM is
// resampled to the models' 16 kHz and each voice's rate back to Audio's.
// Contract: docs/architecture/jarvis.md.
"use strict";
const cp = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");
const { PCM_RATE, SENTENCE_FRAMES } = require("./Audio.js");

const SIDECAR = path.join(__dirname, "local-speech.py");
const ARTIFACTS = path.join(__dirname, "../artifacts.json");
// The cloned voice's recording and setup-local's marker for it, in the state root.
const REFERENCE = "voice-reference.wav";
const CLONE_MARKER = "clone-ready.json";
const MODEL_RATE = 16000;
// The sidecar's frame bounds, both directions.
const HEADER_BYTES = 4096;
const PAYLOAD_BYTES = 64 * 1024;
// Requests written but not yet read by the sidecar: its 120 s utterance bound.
const BACKLOG_BYTES = 120 * MODEL_RATE * 4;
// One sentence's synthesized samples, as received.
const SENTENCE_BYTES = 8 * 1024 * 1024;
// Below Audio's 64 KiB object-mode chunk bound.
const CHUNK_FRAMES = 24000;
// Taps per polyphase branch, and the passband as a fraction of the lower Nyquist rate.
const TAPS = 64;
const PASSBAND = 0.9;
const STDERR_BYTES = 4096;
const READY_MS = 60000;
const END_MS = 60000;
const SYNTHESIS_MS = 60000;
const CLOCK = Object.freeze({ set: setTimeout, clear: clearTimeout });
const RECIPIENTS = Object.freeze([Object.freeze({ kind: "local", provider: "local-speech", account: "" })]);
const CAUSE = /^[a-z-]+(?: [a-z]+=[0-9A-Za-z._-]+)*$/;
// The keys of each sidecar message and whether it carries a payload.
const SHAPES = Object.freeze({
    ready: [["type"], false], partial: [["id", "rev", "text", "type"], false],
    heard: [["id", "type"], false], sending: [["id", "on", "type"], false], unbroken: [["id", "type"], false],
    ended: [["id", "speech", "type"], false], audio: [["id", "type"], true],
    spoken: [["id", "rate", "type"], false], failed: [["cause", "type"], false],
    checked: [["id", "result", "type"], false]
});

function failure(cause, kind = "fault") { return Object.assign(new Error("jarvis: speech=local-" + cause), { code: cause, kind }); }
function unconfigured(cause, detail) { return detail === undefined ? { kind: "unconfigured", cause } : { kind: "unconfigured", cause, detail }; }
function gcd(a, b) { return b === 0 ? a : gcd(b, a % b); }

/**
 * A streaming polyphase resampler: a Blackman-windowed sinc low-pass at the
 * lower rate's band, so decimation folds nothing into the speech band. Output
 * k is the input at time k / to, so a whole stream yields ceil(n * to / from).
 */
class Resampler {
    constructor(from, to) {
        const g = gcd(from, to);
        this.up = to / g;
        this.down = from / g;
        const length = TAPS * this.up;
        const cutoff = PASSBAND * Math.min(from, to) / 2 / (from * this.up);
        const centre = (length - 1) / 2;
        this.h = new Float64Array(length);
        for (let n = 0; n < length; n++) {
            const x = n - centre;
            const ideal = x === 0 ? 2 * cutoff : Math.sin(2 * Math.PI * cutoff * x) / (Math.PI * x);
            const window = 0.42 - 0.5 * Math.cos(2 * Math.PI * n / (length - 1)) + 0.08 * Math.cos(4 * Math.PI * n / (length - 1));
            this.h[n] = ideal * window * this.up;
        }
        this.delay = Math.floor(centre);
        this.buffer = new Float32Array(0);
        this.base = 0;
        this.received = 0;
        this.produced = 0;
    }
    at(i) { return i < 0 || i >= this.received ? 0 : this.buffer[i - this.base]; }
    // Outputs while their newest input sample is below limit, or up to count.
    run(limit, count) {
        const out = [];
        for (;;) {
            if (count !== undefined && this.produced >= count) break;
            const n = this.produced * this.down + this.delay;
            const newest = Math.floor(n / this.up);
            if (count === undefined && newest >= limit) break;
            const phase = n - newest * this.up;
            let y = 0;
            for (let j = 0; j < TAPS; j++) y += this.at(newest - j) * this.h[phase + j * this.up];
            out.push(y);
            this.produced++;
        }
        // The oldest sample the next output reads; never past what arrived.
        const keep = Math.min(this.received, Math.floor((this.produced * this.down + this.delay) / this.up) - TAPS + 1);
        if (keep > this.base) {
            this.buffer = this.buffer.slice(Math.min(keep - this.base, this.buffer.length));
            this.base = keep;
        }
        return Float32Array.from(out);
    }
    push(samples) {
        const joined = new Float32Array(this.buffer.length + samples.length);
        joined.set(this.buffer);
        joined.set(samples, this.buffer.length);
        this.buffer = joined;
        this.received += samples.length;
        return this.run(this.received);
    }
    flush() { return this.run(0, Math.ceil(this.received * this.up / this.down)); }
}

function fromPcm(bytes) {
    const out = new Float32Array(bytes.length / 2);
    for (let i = 0; i < out.length; i++) out[i] = bytes.readInt16LE(2 * i) / 32768;
    return out;
}
function toPcm(samples) {
    const out = Buffer.alloc(samples.length * 2);
    for (let i = 0; i < samples.length; i++)
        out.writeInt16LE(Math.round(Math.max(-1, Math.min(1, samples[i])) * 32767), 2 * i);
    return out;
}
function floats(samples) {
    const out = Buffer.alloc(samples.length * 4);
    for (let i = 0; i < samples.length; i++) out.writeFloatLE(samples[i], 4 * i);
    return out;
}
function encode(header, payload = Buffer.alloc(0)) {
    const head = Buffer.from(JSON.stringify(header), "utf8");
    const prefix = Buffer.alloc(8);
    prefix.writeUInt32BE(head.length, 0);
    prefix.writeUInt32BE(payload.length, 4);
    return Buffer.concat([prefix, head, payload]);
}

/** Frames from the sidecar's stdout; a violation throws its key. */
function reader(receive) {
    let pending = Buffer.alloc(0);
    return chunk => {
        pending = Buffer.concat([pending, chunk]);
        while (pending.length >= 8) {
            const head = pending.readUInt32BE(0), size = pending.readUInt32BE(4);
            if (head === 0 || head > HEADER_BYTES || size > PAYLOAD_BYTES) throw new Error("frame=too-large");
            if (pending.length < 8 + head + size) return;
            let header;
            try { header = JSON.parse(pending.subarray(8, 8 + head).toString("utf8")); }
            catch { throw new Error("header=invalid"); }
            const payload = pending.subarray(8 + head, 8 + head + size);
            pending = pending.subarray(8 + head + size);
            if (header === null || typeof header !== "object" || Array.isArray(header) || !Object.hasOwn(SHAPES, header.type))
                throw new Error("message=invalid");
            const [keys, carries] = SHAPES[header.type];
            const actual = Object.keys(header).sort();
            const expected = header.type === "failed" && Object.hasOwn(header, "id") ? ["cause", "id", "type"] : keys;
            if (actual.join() !== expected.join() || (payload.length !== 0) !== carries)
                throw new Error("message=invalid type=" + header.type);
            receive(header, payload);
        }
    };
}

/**
 * Start one sidecar attempt. transcribe and speak follow the chained
 * engine's adapter contract for a dictation row: transcribe yields partials
 * and ends with {kind: "ended", speech}. Every failure is a keyed
 * speech=local-* error.
 */
function open(state, data, clock = CLOCK, changed = () => {}, extra = []) {
    const environment = { LC_ALL: "C.UTF-8" };
    for (const key of ["PATH", "HOME"]) if (process.env[key] !== undefined) environment[key] = process.env[key];
    const child = cp.spawn("unshare", ["--map-current-user", "--net", "--", "setpriv", "--pdeathsig", "KILL", "--",
        path.join(data, "venv/bin/python"), "-I", SIDECAR, "--state", state, "--data", data,
        "--parent", String(process.pid), ...extra], { env: environment, stdio: ["pipe", "pipe", "pipe"] });
    // starting: before the sidecar's ready; ended: every request fails with error.
    let life = { kind: "starting" };
    let resolveClosed;
    const closed = new Promise(resolve => { resolveClosed = resolve; });
    let next = 0;
    let stderr = "";
    const pending = new Map();
    let readyTimer = clock.set(() => end(failure("ready-timeout"), false), READY_MS);

    function end(error, abnormal) {
        if (life.kind === "ended") return;
        life = { kind: "ended", error };
        clock.clear(readyTimer);
        for (const request of pending.values()) request.settle({ kind: "failed", error });
        pending.clear();
        child.stdin.destroy();
        child.kill("SIGKILL");
        // A line the daemon goes on past (jarvisd.js diagnostic).
        if (abnormal && stderr.trim() !== "")
            process.stderr.write("jarvis: warn speech-sidecar=" + JSON.stringify(stderr.trim()) + "\n");
        changed();
    }
    function write(header, payload) {
        if (life.kind === "ended") throw life.error;
        child.stdin.write(encode(header, payload));
        if (child.stdin.writableLength > BACKLOG_BYTES) {
            end(failure("backlog"), true);
            throw life.error;
        }
    }
    // An answer for a request this side already settled crossed it; an id
    // never issued is a violation.
    function request(header, kind) {
        if (!Number.isSafeInteger(header.id) || header.id <= 0 || header.id > next) throw new Error("id=invalid");
        const value = pending.get(header.id);
        if (value !== undefined && value.kind !== kind) throw new Error("message=kind type=" + header.type);
        return value;
    }
    const receive = reader((header, payload) => {
        switch (header.type) {
        case "ready":
            if (life.kind !== "starting") throw new Error("ready=repeated");
            life = { kind: "ready" };
            clock.clear(readyTimer);
            changed();
            return;
        case "failed": {
            if (typeof header.cause !== "string" || !CAUSE.test(header.cause) || header.cause.length > 120)
                throw new Error("cause=invalid");
            if (!Object.hasOwn(header, "id")) {
                end(failure(header.cause, life.kind === "starting" ? "refused" : "fault"), false);
                return;
            }
            request(header, pending.get(header.id)?.kind)?.settle({ kind: "failed", error: failure(header.cause) });
            return;
        }
        case "heard":
            request(header, "utterance")?.heard();
            return;
        case "sending":
            if (typeof header.on !== "boolean") throw new Error("sending=invalid");
            request(header, "utterance")?.tell({ kind: "sending", on: header.on });
            return;
        case "unbroken":
            request(header, "utterance")?.tell({ kind: "unbroken" });
            return;
        case "partial": {
            if (typeof header.text !== "string" || !Number.isSafeInteger(header.rev) || header.rev < 1)
                throw new Error("partial=invalid");
            const utterance = request(header, "utterance");
            if (utterance !== undefined) utterance.partial(header);
            return;
        }
        case "ended":
            if (typeof header.speech !== "boolean") throw new Error("ended=invalid");
            request(header, "utterance")?.settle({ kind: "ended", speech: header.speech });
            return;
        case "checked":
            if (!["ready", "silent", "not-heard"].includes(header.result)) throw new Error("check=invalid");
            request(header, "check")?.settle({ kind: "checked", result: header.result });
            return;
        case "audio": {
            if (payload.length % 4 !== 0) throw new Error("audio=partial-sample");
            const speech = request(header, "speech");
            if (speech === undefined) return;
            speech.bytes += payload.length;
            if (speech.bytes > SENTENCE_BYTES) speech.settle({ kind: "failed", error: failure("sentence-audio") });
            else speech.chunks.push(Buffer.from(payload));
            return;
        }
        case "spoken": {
            if (!Number.isSafeInteger(header.rate) || header.rate <= 0 || header.rate > 192000) throw new Error("rate=invalid");
            const speech = request(header, "speech");
            if (speech === undefined) return;
            if (speech.bytes === 0) speech.settle({ kind: "failed", error: failure("synthesis-empty") });
            else speech.settle({ kind: "spoken", rate: header.rate, bytes: Buffer.concat(speech.chunks) });
            return;
        }
        default: throw new Error("message=invalid");
        }
    });
    child.stdout.on("data", chunk => {
        if (life.kind === "ended") return;
        try { receive(chunk); }
        catch (error) { end(failure("protocol " + error.message.replace(/^([a-z-]+)=/, "key=$1 value=")), true); }
    });
    child.stderr.on("data", chunk => { stderr = (stderr + chunk.toString("utf8")).slice(-STDERR_BYTES); });
    child.stdin.on("error", error => end(failure("write code=" + error.code), true));
    child.on("error", error => end(failure("spawn code=" + error.code), true));
    child.on("close", (code, signal) => {
        end(code === 77 ? failure("not-ready", "refused") : failure("exit code=" + code + " signal=" + signal), true);
        resolveClosed({ code, signal, error: life.error });
    });

    // One pending request; settle runs once and removes it.
    function track(kind, settled) {
        const id = ++next;
        const value = { kind, chunks: [], bytes: 0, timer: null, settle(outcome) {
            if (pending.get(id) !== value) return;
            pending.delete(id);
            if (value.timer !== null) clock.clear(value.timer);
            settled(outcome);
        }, bound(ms, cause) {
            if (pending.get(id) === value)
                value.timer = clock.set(() => end(failure(cause), false), ms);
        } };
        pending.set(id, value);
        if (life.kind === "ended") value.settle({ kind: "failed", error: life.error });
        return { id, value };
    }
    function sendAudio(id, samples) {
        const step = PAYLOAD_BYTES / 4;
        for (let at = 0; at < samples.length; at += step)
            write({ type: "audio", id }, floats(samples.subarray(at, at + step)));
    }

    return {
        status: () => life,
        closed,
        transcribe(frames, { detect = false } = {}) {
            let resolve;
            const outcome = new Promise(done => { resolve = done; });
            const { id, value } = track("utterance", resolve);
            let rev = 0, partial = null, terminal = null, wake = null;
            let onset = false;
            const notify = () => { wake?.(); wake = null; };
            value.heard = () => { onset = true; notify(); };
            // The turn end's reports, few in an utterance and each in order.
            const told = [];
            value.tell = event => { told.push(event); notify(); };
            value.partial = header => {
                if (header.rev <= rev) throw new Error("partial=revision");
                rev = header.rev;
                // Keep only the newest undrawn snapshot, never a growing queue.
                partial = { kind: "partial", text: header.text, rev };
                notify();
            };
            void outcome.then(result => { terminal = result; stop(); notify(); });
            const input = frames[Symbol.asyncIterator]();
            // running: sending capture; ended: this side stopped reading frames.
            let sending = { kind: "running" };
            function stop() {
                if (sending.kind === "ended") return;
                sending = { kind: "ended" };
                void input.return?.();
            }
            (async () => {
                write({ type: "listen", id, detect });
                const resampler = new Resampler(PCM_RATE, MODEL_RATE);
                let carry = Buffer.alloc(0);
                for (;;) {
                    const step = await input.next();
                    if (sending.kind === "ended") return;
                    if (step.done) break;
                    let bytes = Buffer.concat([carry, step.value.content]);
                    // A read can split a sample; its first byte waits for the next.
                    carry = bytes.subarray(bytes.length - (bytes.length % 2));
                    bytes = bytes.subarray(0, bytes.length - carry.length);
                    sendAudio(id, resampler.push(fromPcm(bytes)));
                }
                // A half sample left when capture ended is not a sample.
                sendAudio(id, resampler.flush());
                write({ type: "end", id });
                value.bound(END_MS, "end-timeout");
            })().catch(error => value.settle({ kind: "failed", error }));
            let answered = false;
            return {
                [Symbol.asyncIterator]() { return this; },
                async next() {
                    if (answered) return { value: undefined, done: true };
                    while (!onset && terminal === null && partial === null && told.length === 0) await new Promise(done => { wake = done; });
                    if (onset) {
                        onset = false;
                        return { value: { kind: "heard" }, done: false };
                    }
                    if (terminal === null && told.length !== 0) return { value: told.shift(), done: false };
                    if (terminal === null) {
                        const event = partial;
                        partial = null;
                        return { value: event, done: false };
                    }
                    const result = terminal;
                    answered = true;
                    switch (result.kind) {
                    case "ended": return { value: { kind: "ended", speech: result.speech }, done: false };
                    case "failed": throw result.error;
                    case "abandoned": return { value: undefined, done: true };
                    default: throw new Error("jarvis: speech=local-outcome");
                    }
                },
                async return() {
                    if (pending.get(id) === value) {
                        value.settle({ kind: "abandoned" });
                        if (life.kind !== "ended") write({ type: "abort", id });
                    }
                    return { value: undefined, done: true };
                }
            };
        },
        /**
         * Check the setup phrase on this computer. The outcome resolves
         * after frames end with {kind:"checked", result}, or on abandonment
         * or failure. It never resolves early when the phrase is heard. Frames
         * before the models are ready are dropped: no word can be spotted
         * then, and queueing them would grow the backlog unread.
         */
        check(frames) {
            let resolve;
            const outcome = new Promise(done => { resolve = done; });
            const { id, value } = track("check", resolve);
            const input = frames[Symbol.asyncIterator]();
            // waiting: no frame sent; sent: the request is open in the sidecar.
            let stream = { kind: "waiting" };
            function abort() {
                if (pending.get(id) !== value) return;
                value.settle({ kind: "abandoned" });
                if (stream.kind === "sent" && life.kind !== "ended") write({ type: "abort", id });
            }
            void outcome.then(() => input.return?.());
            (async () => {
                // The setup check must report silence even if its source
                // sends no frames.
                if (life.kind === "ready") {
                    write({ type: "check", id });
                    stream = { kind: "sent", resampler: new Resampler(PCM_RATE, MODEL_RATE), carry: Buffer.alloc(0) };
                }
                for (;;) {
                    const step = await input.next();
                    if (pending.get(id) !== value) return;
                    if (step.done) {
                        if (stream.kind !== "sent") { abort(); return; }
                        sendAudio(id, stream.resampler.flush());
                        write({ type: "end", id });
                        value.bound(END_MS, "check-timeout");
                        return;
                    }
                    if (life.kind !== "ready") continue;
                    if (stream.kind === "waiting") {
                        write({ type: "check", id });
                        stream = { kind: "sent", resampler: new Resampler(PCM_RATE, MODEL_RATE), carry: Buffer.alloc(0) };
                    }
                    let bytes = Buffer.concat([stream.carry, step.value.content]);
                    stream.carry = bytes.subarray(bytes.length - (bytes.length % 2));
                    bytes = bytes.subarray(0, bytes.length - stream.carry.length);
                    sendAudio(id, stream.resampler.push(fromPcm(bytes)));
                }
            })().catch(error => value.settle({ kind: "failed", error }));
            return { outcome, abort };
        },
        // SPEAKER names one of the voice artifact's speakers. The sidecar
        // judges the name against the voice it loaded, so a voice of a tier
        // published after this plan fails the sentence, never the sidecar.
        async *speak(sentences, speaker) {
            if (typeof speaker !== "string" || speaker === "") throw failure("speaker");
            for await (const item of sentences) {
                const text = Buffer.from(item.content, "utf8");
                if (item.content.trim() === "") throw failure("sentence-empty");
                if (text.length > PAYLOAD_BYTES) throw failure("sentence-too-long");
                let resolve;
                const outcome = new Promise(done => { resolve = done; });
                const { id, value } = track("speech", resolve);
                write({ type: "speak", id, speaker }, text);
                value.bound(SYNTHESIS_MS, "synthesis-timeout");
                const result = await outcome;
                if (result.kind !== "spoken") throw result.error;
                const native = new Float32Array(result.bytes.length / 4);
                for (let i = 0; i < native.length; i++) native[i] = result.bytes.readFloatLE(4 * i);
                const resampler = new Resampler(result.rate, PCM_RATE);
                const pcm = toPcm(result.rate === PCM_RATE ? native : Float32Array.from([...resampler.push(native), ...resampler.flush()]));
                const frames = pcm.length / 2;
                // No word alignment is supplied. Credit the whole text only
                // after the final bounded segment, never for preceding PCM.
                const textAt = Math.max(0, Math.ceil((frames - SENTENCE_FRAMES) / CHUNK_FRAMES) * CHUNK_FRAMES);
                for (let at = 0; at < frames; at += CHUNK_FRAMES) {
                    const chunk = pcm.subarray(2 * at, 2 * Math.min(frames, at + CHUNK_FRAMES));
                    yield at === textAt ? { pcm: chunk, sentence: { text: item.content, frames: frames - textAt } } : { pcm: chunk };
                }
            }
        },
        close() { end(failure("closed"), false); }
    };
}

// A file's publication: setup replaces a marker by rename only after its
// probe passed, so a new inode or time is a new publication.
function published(file) {
    const stat = fs.fstatSync(file, { bigint: true });
    return [stat.dev, stat.ino, stat.mtimeNs, stat.ctimeNs].join(":");
}

/**
 * Ready when local setup published a marker naming a declared tier for this
 * data root. The sidecar asks setup's readiness judge before it loads, so a
 * stale marker refuses readiness with speech=local-not-ready. `voices` are
 * the speakers of the tier's text-to-speech artifact, in sid order, as
 * {label, value} offers whose value is the speaker's name. Its final words
 * come from the core's dictation recording (D064). While settings.clonedVoice
 * is on, the sidecar gets the recording, which it speaks in once setup's
 * clone judge reads ready. `identity` is the sidecar's arguments and that
 * judge's marker publication: the engine restarts a sidecar whose identity
 * differs, after the setting changes or a clone setup or removal ends.
 */
function select({ settings, directories }) {
    const state = directories.state;
    const data = path.join(directories.data, "local");
    let marker, root, publication;
    try {
        const file = fs.openSync(path.join(state, "local-ready.json"), "r");
        try {
            marker = JSON.parse(fs.readFileSync(file, "utf8"));
            // Read identity from the same file as the marker.
            publication = published(file);
        } finally { fs.closeSync(file); }
    }
    catch (error) {
        if (error.code === "ENOENT") return unconfigured("speech=local-not-set-up");
        return unconfigured("speech=local-not-ready", error.code ?? "marker-json");
    }
    try { root = fs.realpathSync(data); }
    catch (error) { return unconfigured("speech=local-not-ready", error.code); }
    const artifacts = JSON.parse(fs.readFileSync(ARTIFACTS, "utf8"));
    const tiers = artifacts.tiers;
    if (marker === null || typeof marker !== "object" || typeof marker.tier !== "string"
            || !Object.hasOwn(tiers, marker.tier) || marker.data !== root)
        return unconfigured("speech=local-not-ready", "marker-stale");
    // The tier's voice is its one artifact that declares speakers.
    const voice = artifacts.artifacts.find(artifact => tiers[marker.tier].artifacts.includes(artifact.id)
        && artifact.speakers !== undefined);
    const voices = voice.speakers.map(speaker => ({ label: speaker.label, value: speaker.name }));
    const extra = settings.clonedVoice === true ? ["--reference", path.join(state, REFERENCE)] : [];
    const identity = JSON.stringify([extra, extra.length === 0 ? null : clonePublication(state)]);
    return { kind: "ready", lifetime: "daemon", check: true, dictation: true, publication, identity, recipients: RECIPIENTS, voices,
        open: ({ clock = CLOCK, changed } = {}) => open(state, data, clock, changed, extra) };
}

// The clone marker's publication, or the error code of a marker no read finds.
function clonePublication(state) {
    let file;
    try { file = fs.openSync(path.join(state, CLONE_MARKER), "r"); }
    catch (error) { return error.code; }
    try { return published(file); } finally { fs.closeSync(file); }
}

module.exports = { row: Object.freeze({ select }) };
