#!/usr/bin/env node
// Real Audio and reducer ports, synthetic PCM. J09 owns all processes.
"use strict";
const { assert, fs, path, cp, tree, world, hungWorld, until, unlocked, copyBackend } = require("./fixtures/jarvis/audio.js");
const { Readable, Writable, PassThrough } = require("node:stream");
const { once } = require("node:events");
const { load } = require("../bin/lib/qml-library.js");
const Session = load(path.join(tree, "shell/plugins/vgs.jarvis/Session.js"));
const { SessionRunner, unavailable } = require("../shell/plugins/vgs.jarvis/backend/session-runner.js");
const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/Audio.js");
const { Audio, PCM_RATE, peak } = require(file);
const EchoCancel = require("../shell/plugins/vgs.jarvis/backend/EchoCancel.js");
const OtherSound = require("../shell/plugins/vgs.jarvis/backend/OtherSound.js");
require("../shell/plugins/vgs.jarvis/backend/Core.js").use(tree);

function echoGraph(lease, pid) {
    const node = (id, name, media, props) => ({ id, type: "PipeWire:Interface:Node",
        info: { props: { "node.name": name, "media.class": media, ...props } } });
    const link = (id, output, input) => ({ id, type: "PipeWire:Interface:Link",
        info: { "output-node-id": output, "input-node-id": input, state: "paused" } });
    const { group, names, microphone, speaker } = lease;
    const props = { "node.group": group, "node.link-group": group, "client.id": 60,
        "node.passive": true, "vgs.jarvis.private": true };
    const exposed = { ...props, "node.autoconnect": false, "priority.session": 0 };
    return [
        { id: 60, type: "PipeWire:Interface:Client", info: { props: { "pipewire.sec.pid": pid } } },
        node(61, names.capture, "Stream/Input/Audio", { ...props, "node.autoconnect": true, "target.object": microphone.serial }),
        node(62, names.source, "Audio/Source", exposed),
        node(63, names.reference, "Stream/Input/Audio", { ...props, "node.autoconnect": true, "target.object": speaker.serial }),
        link(65, microphone.id, 61), link(66, speaker.id, 63)
    ];
}

function echoDevices() {
    const node = (id, name, media, device, serial) => ({ id, type: "PipeWire:Interface:Node",
        info: { props: { "node.name": name, "media.class": media, "device.id": device, "object.serial": serial } } });
    return [
        node(91, "fixture.mic", "Audio/Source", 8, 191),
        node(12, "fixture.speaker", "Audio/Sink", 9, 112),
        node(13, "fixture.bt.mic", "Audio/Source", 10, 113),
        node(14, "fixture.bt.speaker", "Audio/Sink", 10, 114),
        node(92, "jarvis_ec_capture", "Stream/Input/Audio", 8, 192),
        node(93, "jarvis_ec_source", "Audio/Source", 8, 193),
        node(94, "jarvis_ec_sink", "Audio/Sink", 9, 194),
        node(95, "jarvis_ec_playback", "Stream/Output/Audio", 9, 195)
    ];
}

function duplexFixture(Implementation, source, holdToTalk = false, room = {}) {
    const w = setup(Implementation, room.feed ?? (() => {
        const sink = new Writable({ write(frame, encoding, done) { done(); } });
        sink.endInput = () => true;
        return sink;
    }), source, room.clock);
    if (room.environment) w.audio.environment = room.environment;
    const { audio, runner, dispatch } = w;
    const settings = { microphone: "", speaker: "", holdToTalk };
    const snapshot = () => dispatch("snapshot", { locked: false, configured: true, engine: "duplex",
        echoCancel: audio.echoActive(), settings });
    audio.input = event => runner.dispatch(event);
    audio.echo = () => queueMicrotask(snapshot);
    runner.ports.speech.open = () => {};
    runner.ports.speech.flush = () => {};
    return { ...w, snapshot };
}

async function echoRoutes(Implementation = Audio) {
    const source = new PassThrough();
    const w = duplexFixture(Implementation, source);
    const { audio, runner, dispatch, snapshot } = w;
    // The fixture injects the graph only after the test observes the command.
    // Hold that startup clock until the graph arrives, as in echoRefusals.
    const set = audio.clock.set;
    audio.clock.set = (fn, ms) => ms === 1000 ? null : set(fn, ms);
    const starts = path.join(process.env.HOME, "echo-starts");
    const launches = () => fs.existsSync(starts) ? fs.readFileSync(starts, "utf8").trim().split("\n").map(JSON.parse) : [];
    const initial = launches().length;
    const observed = async (n, mic, speaker) => {
        await until(() => launches().length === initial + n && audio.echoLease?.owner, "the leased client receives one command");
        const launch = launches().at(-1);
        assert.match(launch.line, /^load-module libpipewire-module-echo-cancel \{ [^\n]+ \}\n$/);
        assert.ok(launch.line.includes("target.object = " + mic) && launch.line.includes("target.object = " + speaker));
        assert.ok(!launch.line.includes("fixture."));
        assert.equal(launch.line.split("vgs.jarvis.private = true").length - 1, 3);
        assert.equal(audio.echoActive(), false, "a child alone does not admit overlap");
        const lease = audio.echoLease;
        const graph = echoGraph(lease, launch.pid);
        audio.snapshot(graph);
        assert.ok(!audio.devices.microphones.some(item => item.value === lease.names.source));
        await until(() => runner.state.capture.kind === "open" && runner.state.duplex.kind === "full", "capture opens on graph proof");
        assert.equal(audio.capture.target, lease.names.source);
        assert.equal(audio.echoActive(), true);
        assert.equal([...audio.children.values()].filter(c => c.kind === "echo").length, 1);
        return { lease, graph };
    };
    const changeDefault = (group, name) => audio.snapshot([{ id: 4, type: "PipeWire:Interface:Metadata",
        props: { "metadata.name": "default" }, metadata: ["source", "sink"].map(key => ({ subject: 0, key: "default.audio." + key,
            type: "Spa:String:JSON", value: { name: key === group ? name : audio.defaults[key === "source" ? "microphones" : "speakers"] } })) }]);
    try {
        await audio.discover();
        audio.snapshot(echoDevices());
        snapshot();
        // WirePlumber can replace the default store independently of the
        // devices. Its first delta can precede the active names. The first
        // Talk must settle the missing defaults before selecting a route.
        audio.snapshot([{ id: audio.defaults.id, info: null }]);
        assert.equal(audio.defaults.id, null);
        audio.snapshot([{ id: 4, type: "PipeWire:Interface:Metadata",
            props: { "metadata.name": "default" }, metadata: [] }]);
        assert.deepEqual(audio.echoRoute, { state: "idle", reason: "" });
        assert.equal(audio.echoLease, null);
        assert.equal(launches().length, initial, "no module while the default store recovers between calls");
        assert.equal(audio.echoActive(), false);
        assert.deepEqual(audio.devices.microphones.map(row => row.value), ["fixture.bt.mic", "fixture.mic"]);
        assert.deepEqual(audio.devices.speakers.map(row => row.value), ["fixture.bt.speaker", "fixture.speaker"]);
        dispatch("indicator", { gen: runner.state.gen, shown: false, bar: "gone" });
        w.press();
        assert.equal(audio.echoRoute.state, "pending");
        assert.equal(audio.echoLease, null, "no child before a presented indicator");
        dispatch("indicator", { gen: runner.state.gen, shown: true, bar: "gone" });
        const first = await observed(1, 191, 112);
        const gen = runner.state.gen, old = runner.state.capture;
        const judge = audio.echoGraph;
        let judgments = 0;
        audio.echoGraph = function (...args) { judgments++; return judge.apply(this, args); };
        snapshot();
        assert.equal(judgments, 0, "unchanged settings reuse the graph diagnosis");
        for (const engine of ["dictation", "chained"]) assert.equal(audio.echoActive(engine), false);
        changeDefault("sink", "fixture.bt.speaker");
        assert.equal(audio.echoActive(), false);
        const second = await observed(2, 191, 114);
        assert.notEqual(second.lease.group, first.lease.group);
        dispatch("capture-rebind", { gen, op: old.op });
        assert.equal(runner.state.capture.kind, "open", "retired rebind cannot close a successor");
        changeDefault("source", "fixture.bt.mic");
        const third = await observed(3, 113, 114);
        assert.equal(third.lease.speaker.device, third.lease.microphone.device);
        assert.notEqual(third.lease.group, second.lease.group);
        assert.equal(runner.state.gen, gen, "changing devices keeps the conversation");
        assert.equal(runner.state.fault.kind, "none");
        const link = third.graph.at(-1);
        dispatch("speak", { gen, op: runner.state.speech.op });
        source.write(Buffer.alloc(480));
        await until(() => audio.playback?.written > 0, "duplex writes to the speaker the removal hears");
        assert.equal(audio.playback.target, "fixture.bt.speaker");
        audio.snapshot([{ id: link.id, info: null }]);
        assert.equal(audio.echoActive(), false, "lost physical link revokes overlap immediately");
        await until(() => audio.playback?.target === "fixture.bt.speaker" && runner.state.capture.kind === "closed",
            "the same answer moves to the physical speaker after recorder close");
        assert.equal(audio.playbackFeed, source);
        assert.equal(runner.state.duplex.kind, "half");
        assert.equal(audio.echoRoute.reason, "route-failed");
        const written = audio.playback.written;
        source.write(Buffer.alloc(480));
        await until(() => audio.playback?.written > written, "remaining audio reaches the replacement player");
        source.end();
        await until(() => runner.state.capture.kind === "open", "physical capture resumes after the answer");
        assert.equal(audio.capture.target, "fixture.bt.mic");
        assert.equal(launches().length, initial + 3, "same broken pair is not retried on normal deltas");
        changeDefault("sink", "fixture.speaker");
        await observed(4, 113, 112);
        changeDefault("source", "fixture.mic");
        await observed(5, 191, 112);
        assert.equal(runner.state.gen, gen);
        changeDefault("source", "fixture.bt.mic");
        dispatch("indicator", { gen, shown: false, bar: "gone" });
        await until(() => runner.state.capture.kind === "closed" && !audio.echoLease, "indicator withdrawal wins a switch");
        assert.equal(launches().length, initial + 5);
        assert.equal(audio.echoActive(), false);
    } finally { runner.close(); await audio.close("test-end"); }
}

async function heldDuplex() {
    const source = new PassThrough();
    const w = duplexFixture(Audio, source, true);
    const { audio, runner, dispatch } = w;
    const hasMicrophone = () => [...audio.children.values()].some(owner => ["capture", "echo"].includes(owner.kind));
    try {
        await audio.discover();
        audio.snapshot(echoDevices());
        w.snapshot();
        w.press();
        assert.deepEqual(audio.echoRoute, { state: "idle", reason: "" });
        await until(() => runner.state.capture.kind === "open", "held Talk opens the physical recorder");
        assert.equal(audio.capture.target, "fixture.mic");
        assert.equal(audio.echoLease, null);
        assert.equal(runner.state.duplex.kind, "half");
        const { gen, op } = runner.state.speech;
        dispatch("speech-input-ended", { gen, op, capture: runner.state.capture.op, empty: false });
        w.release();
        dispatch("speak", { gen, op });
        source.write(Buffer.alloc(480));
        await until(() => audio.playback?.written > 0, "the reply follows held release");
        assert.equal(audio.playback.target, "fixture.speaker");
        assert.equal(runner.state.capture.kind, "closed");
        assert.equal(hasMicrophone(), false, "no microphone stream survives release");
        source.end();
        await until(() => runner.state.playback.kind === "idle", "the held reply drains");
        assert.equal(runner.state.conversation.kind, "active");
        assert.equal(runner.state.fault.kind, "none");
        assert.equal(hasMicrophone(), false);
        assert.deepEqual(audio.echoRoute, { state: "idle", reason: "" });
    } finally { runner.close(); await audio.close("test-end"); }
}

async function echoRefusals() {
    const marker = path.join(process.env.HOME, "echo-missing");
    for (const fault of ["module", "timeout", "foreign-client", "unmarked", "wrong-priority", "extra-link", "extra-reference"]) {
        const w = duplexFixture(Audio);
        const { audio, runner } = w;
        let expire;
        const set = audio.clock.set;
        audio.clock.set = (fn, ms) => {
            if (ms === 1000) {
                expire = fn;
                return null;
            }
            return set(fn, ms);
        };
        try {
            if (fault === "module") fs.writeFileSync(marker, "");
            await audio.discover();
            audio.snapshot(echoDevices());
            w.snapshot();
            w.press();
            if (fault !== "module") {
                await until(() => audio.echoLease?.owner, "a live client awaits graph proof");
                const lease = audio.echoLease;
                const graph = echoGraph(lease, lease.owner.pid);
                if (fault === "foreign-client") graph[0].info.props["pipewire.sec.pid"]++;
                if (fault === "unmarked") delete graph[2].info.props["vgs.jarvis.private"];
                if (fault === "wrong-priority") graph[2].info.props["priority.session"] = 2000;
                if (fault === "extra-link") graph.push({ id: 67, type: "PipeWire:Interface:Link",
                    info: { "output-node-id": 13, "input-node-id": 61, state: "active" } });
                if (fault === "extra-reference") graph.push({ id: 67, type: "PipeWire:Interface:Link",
                    info: { "output-node-id": 14, "input-node-id": 63, state: "active" } });
                if (fault !== "timeout") audio.snapshot(graph);
                assert.equal(audio.echoActive(), false, fault);
                expire();
            }
            await until(() => runner.state.capture.kind === "open", fault + " admits physical capture");
            assert.equal(audio.capture.target, "fixture.mic");
            assert.equal(runner.state.duplex.kind, "half");
            assert.equal(audio.echoLease, null);
            assert.equal(audio.echoRoute.reason, "route-failed");
            assert.equal(runner.state.fault.kind, "none");
        } finally {
            runner.close();
            await audio.close("test-end");
            fs.rmSync(marker, { force: true });
        }
    }
}

function echoMigration() {
    const root = fs.mkdtempSync(path.join(process.env.HOME, "echo-migration-"));
    const environment = { HOME: root, XDG_CONFIG_HOME: path.join(root, "custom") };
    const file = path.join(environment.XDG_CONFIG_HOME, "pipewire/pipewire.conf.d/60-jarvis-echo-cancel.conf");
    const legacy = `# VGS Jarvis native echo cancellation v1
# targets: {"microphone":"vgs-smoke-microphone","speaker":"vgs-smoke-speakers"}
context.modules = [
    {
        name = libpipewire-module-echo-cancel
        flags = [ nofail ]
        args = {
            library.name = aec/libspa-aec-webrtc
            node.group = "jarvis-ec-1fd3e1d9cd73e6da"
            node.link-group = "jarvis-ec-1fd3e1d9cd73e6da"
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
                node.name = jarvis_ec_capture
                target.object = "vgs-smoke-microphone"
                node.dont-fallback = true
            }
            source.props = {
                node.name = jarvis_ec_source
                node.description = "Jarvis echo-canceled microphone"
            }
            sink.props = {
                node.name = jarvis_ec_sink
                node.description = "Jarvis echo-cancel playback"
            }
            playback.props = {
                node.name = jarvis_ec_playback
                target.object = "vgs-smoke-speakers"
                node.dont-fallback = true
            }
        }
    }
]
`;
    try {
        fs.mkdirSync(path.dirname(file), { recursive: true, mode: 0o700 });
        fs.writeFileSync(file, legacy, { mode: 0o600 });
        EchoCancel.retire(environment);
        assert.equal(fs.existsSync(file), false, "only the exact former configuration is retired");
        EchoCancel.retire(environment);
        for (const text of ["# User configuration\n", legacy + "# edit\n", legacy.replace("nofail", "ifexists")]) {
            fs.writeFileSync(file, text);
            EchoCancel.retire(environment);
            assert.equal(fs.readFileSync(file, "utf8"), text);
        }
        fs.unlinkSync(file);
        const target = path.join(root, "keep");
        fs.writeFileSync(target, legacy);
        fs.symlinkSync(target, file);
        EchoCancel.retire(environment);
        assert.equal(fs.readlinkSync(file), target);
        assert.equal(fs.readFileSync(target, "utf8"), legacy);
        fs.unlinkSync(file);
        fs.linkSync(target, file);
        EchoCancel.retire(environment);
        assert.equal(fs.readFileSync(file, "utf8"), legacy);
    } finally { fs.rmSync(root, { recursive: true, force: true }); }
}

function setup(Implementation = Audio, sink = null, source = null, clock = null, spoken = true) {
    const levels = [], offers = [], faults = [];
    let frames = 0, at = 0;
    const audio = new Implementation({
        session: Session, environment: { PATH: process.env.PATH, HOME: process.env.HOME,
            XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR, VGSHELL_RUNNER_PID: "secret-runner",
            OPENAI_API_KEY: "fixture-key", ANTHROPIC_API_KEY: "fixture-key" },
        clock: clock || { now: () => at, set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) },
        offers: value => offers.push(value),
        level: (gen, value) => levels.push({ gen, value, at }),
        fault: value => faults.push(value),
        captureSink: e => typeof sink === "function" ? sink(e)
            : sink || new Writable({ write(frame, encoding, done) { frames++; at += 10; done(); } }),
        playbackSource: () => ({ readable: source || new PassThrough(), spoken })
    });
    const ports = unavailable();
    ports.transcript = () => {}; // Captions are outside this audio lifetime surface.
    ports.capture = { ...ports.capture, ...audio.capturePort,
        collect: () => {} }; // Speech is outside this audio lifetime surface.
    ports.playback = audio.playbackPort;
    ports.voiceMute = { store: () => {} }; // Its record is the daemon's.
    ports.brain.send = () => {}; // No speech/brain implementation enters this audio fixture.
    // The test advances this clock between deliberate Talk presses.
    let skew = 0;
    // Each fault the runner publishes, once per change: Service.qml logs one
    // `jarvis: fault=` line for each.
    const published = [];
    const runner = new SessionRunner(Session, ports, {
        now: () => performance.now() + skew, set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer)
    }, s => {
        audio.observe(s);
        if (s.fault.kind !== "none" && JSON.stringify(s.fault) !== JSON.stringify(published.at(-1)))
            published.push({ ...s.fault });
        if (s.gate.kind === "down") void audio.teardown("gate", ["capture", "playback"]);
    });
    const dispatch = (type, values = {}) => runner.dispatch({ type, ...values });
    dispatch("snapshot", { locked: false, engine: "chained", configured: true,
        settings: { microphone: "", speaker: "", holdToTalk: true } });
    dispatch("indicator", { gen: runner.state.gen, shown: true, bar: "gone" });
    const release = () => dispatch("talk-up");
    // Separate deliberate Talk presses on Session's clock in both Talk modes.
    const press = () => { skew += Session.TOGGLE_DEBOUNCE_MS; dispatch("talk-down"); };
    return { audio, runner, dispatch, release, press, levels, offers, faults, published, frames: () => frames, tick: ms => { at += ms; } };
}

async function capture(w) {
    w.press();
    await until(() => w.runner.state.capture.kind === "open", "capture opens from real PCM");
    await until(() => fs.readdirSync(process.env.HOME).some(name => name.endsWith(".lock")) && !unlocked(),
        "fixture descendant actually holds its lock");
}

// Audio's real capture feed of a cloud voice with a held recorder close. No
// child or device runs; the fake boundary supplies only raw PCM and its exit
// receipt. MODE is the capture's: a conversation or a held Talk.
function cloudRig(Implementation, mode = "conversation") {
    const writes = [], ends = [], readings = [], failures = [], captures = [];
    let finish;
    const closed = new Promise(resolve => { finish = resolve; });
    const stdout = new PassThrough(), lease = new PassThrough();
    const child = { stdout, stdin: new PassThrough(), stdio: [null, null, null, lease] };
    const owner = { child, kind: "capture", stopping: false, closed };
    const feed = new Writable({ write(pcm, encoding, done) { writes.push(Buffer.from(pcm)); done(); } });
    feed.endInput = () => { ends.push(writes.length); return true; };
    const audio = new Implementation({ session: { canCapture: () => true }, environment: {},
        clock: { now: () => 0, set: () => ({}), clear() {} }, offers() {}, level() {}, fault: value => failures.push(value),
        captureSink: () => feed, playbackSource: null, input: value => readings.push(value), captured: value => captures.push(value) });
    audio.observe({ engine: { kind: "duplex" }, settings: {} });
    audio.discover = async () => {};
    audio.selected = async () => ({ target: "fixture.mic", from: "default" });
    audio.spawn = async () => { audio.children.set(child, owner); return owner; };
    void closed.then(() => audio.children.delete(child));
    const pcm = value => {
        const bytes = Buffer.alloc(960);
        // Alternate the polarity so a level represents sound. The positive
        // counterpart of the signed minimum saturates at the signed maximum.
        for (let at = 0; at < bytes.length; at += 4) {
            bytes.writeInt16LE(value, at);
            bytes.writeInt16LE(Math.min(-value, 32767), at + 2);
        }
        return bytes;
    };
    // COUNT 20 ms frames of one level, or the recorder's own read of BYTES.
    const send = (value, count) => { for (let i = 0; i < count; i++) stdout.emit("data", pcm(value)); };
    const read = bytes => stdout.emit("data", bytes);
    const open = () => audio.openCapture({ gen: 3, op: 7, mode }, () => {}, reason => failures.push(reason));
    // The samples the gate forwarded.
    const sent = () => writes.reduce((sum, bytes) => sum + bytes.length, 0) / 2;
    // The recorder's close, acknowledged at once: its result.
    const close = async () => {
        let result = null;
        const ending = audio.capturePort.close({ gen: 3, op: 8, target: 7 }, value => { result = value; }, error => { throw error; });
        finish();
        await ending;
        return result;
    };
    return { audio, owner, feed, writes, ends, readings, failures, captures, finish, pcm, send, read, open, sent, close };
}

// A private recorder and player, driven by frames on the same sample clock.
// The callback at the speech port represents the engine's interrupt. Its
// actual dispatch and the next request run against both native adapters in
// test-jarvis-live.js. Measure the last write, not a forecast of speaker time.
async function overlapSpeech(Implementation = Audio) {
    const frames = PCM_RATE / 50;
    const voiced = (index, pitch, amplitude) => {
        const pcm = Buffer.alloc(frames * 2);
        for (let i = 0; i < frames; ++i) {
            const t = (index * frames + i) / PCM_RATE;
            const phase = 2 * Math.PI * (pitch * t + 18 * t * t);
            const vowel = 0.7 * Math.sin(phase) + 0.2 * Math.sin(2 * phase) + 0.1 * Math.sin(3 * phase);
            pcm.writeInt16LE(Math.round(amplitude * vowel), i * 2);
        }
        return pcm;
    };
    const mix = (a, b) => {
        const pcm = Buffer.alloc(a.length);
        for (let i = 0; i < a.length; i += 2) {
            const sample = a.readInt16LE(i) + b.readInt16LE(i);
            pcm.writeInt16LE(Math.min(32767, Math.max(-32768, sample)), i);
        }
        return pcm;
    };
    const noise = Buffer.alloc(frames * 2);
    let seed = 1;
    for (let i = 0; i < noise.length; i += 2) {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        noise.writeInt16LE((seed >> 16) * 0.7 | 0, i);
    }
    const door = Buffer.alloc(frames * 2);
    door.writeInt16LE(32767, 40);
    const silence = Buffer.alloc(frames * 2);
    for (const delay of [60, 120, 200]) {
        const rig = cloudRig(Implementation);
        const { audio, feed } = rig;
        let now = 0, timer = null, finishPlayer, interrupted = null, lastWrite = 0;
        const played = [];
        const player = { kind: "playback", stopping: false, exit: null, closed: new Promise(resolve => { finishPlayer = resolve; }),
            child: { stdout: new PassThrough(), stdio: [null, null, null, new PassThrough()],
                stdin: new Writable({ write(bytes, encoding, done) {
                    played.push(Buffer.from(bytes));
                    lastWrite = now;
                    done();
                } }) } };
        audio.clock = { now: () => now, set: (fn, ms) => timer = { fn, at: now + ms }, clear: () => { timer = null; } };
        audio.allowed = () => true;
        const capture = { engine: { kind: "duplex" }, duplex: { kind: "full" }, settings: {},
            voiceMute: { kind: "off" }, playback: { kind: "idle" } };
        audio.observe(capture);
        try {
            await rig.open();
            rig.send(0, 2);
            audio.spawn = async () => { audio.children.set(player.child, player); return player; };
            const reply = new PassThrough();
            audio.playbackSource = () => ({ readable: reply, spoken: true });
            audio.observe({ ...capture, playback: { kind: "playing" } });
            const playing = audio.playbackPort.start({ gen: 3, op: 9, source: 4 }, () => assert.fail("answer ran out"),
                reason => assert.fail(reason));
            reply.write(Buffer.concat(Array.from({ length: 50 }, (_, i) => voiced(i, 223, 32767))));
            feed.speechFrame = onset => {
                if (!onset) return;
                assert.equal(interrupted, null, "one onset owns the interrupt");
                interrupted = now;
                audio.observe({ ...capture, playback: { kind: "flushing" } });
                void audio.playbackPort.flush({ gen: 3, op: 10, target: 9 }, () => {});
                finishPlayer();
            };
            const tick = async () => {
                now += 20;
                if (timer && timer.at <= now) timer.fn();
                await new Promise(resolve => setImmediate(resolve));
            };
            // A direct path and a weaker reflection from the previous block.
            // The speaker reaches full gain before the room mixes its copies.
            const heard = n => {
                const direct = played[n - delay / 20] ?? silence;
                const reflected = played[n - delay / 20 - 1] ?? silence;
                const pcm = Buffer.alloc(direct.length);
                for (let i = 0; i < pcm.length; i += 2)
                    pcm.writeInt16LE(Math.round(0.85 * direct.readInt16LE(i) + 0.15 * reflected.readInt16LE(i)), i);
                return pcm;
            };
            const before = [door, silence, noise, noise, voiced(0, 157, 10000), voiced(1, 157, 10000), silence];
            for (let n = 0; n < 31; ++n) {
                await tick();
                assert.ok(played.length > n, "the answer is still reaching the private speaker");
                rig.read(mix(heard(n), before[n - 15] ?? silence));
                assert.equal(interrupted, null, "the reply, door and short cough cause no cut");
                assert.equal(rig.sent(), 0, "no false onset reaches the voice");
            }
            const onset = now;
            const speech = [noise, silence, ...Array.from({ length: 6 }, (_, i) => voiced(i, 118, 19000))];
            const input = [];
            for (let i = 0; i < speech.length; ++i) {
                await tick();
                input.push(mix(heard(31 + i), speech[i]));
                if (delay === 120 && i < 7) continue;
                if (delay === 120) rig.read(Buffer.concat(input));
                else rig.read(input[i]);
            }
            assert.ok(interrupted !== null && interrupted - onset <= 160, "the first word cuts the reply");
            assert.equal(player.stopping, true);
            assert.ok(Buffer.concat(rig.writes).equals(Buffer.concat(input)), "the first consonant and the gap survive");
            await playing;
            await tick();
            assert.equal(audio.playback, null);
            assert.deepEqual(rig.failures, []);
            console.log(JSON.stringify({ reading: "made-voice", delay, cutMs: interrupted - onset,
                lastWriteMs: lastWrite - onset, falseCuts: 0, triggerFrames: rig.writes.length }));
        } finally {
            finishPlayer();
            rig.finish();
            await audio.close("test-end");
        }
    }
}

// Replay what the speaker actually received. A delayed copy of the last
// word can reach the recorder after a quiet interval on either sound route.
async function questionEcho(Implementation = Audio) {
    for (const echo of [false, true]) for (const clipped of [false, true]) {
        const rig = cloudRig(Implementation, "hold");
        const { audio, feed } = rig;
        const text = "Pay €27.40 to Example? Say yes.";
        const voice = Buffer.alloc(24000);
        for (let i = 0; i < voice.length; i += 2)
            voice.writeInt16LE(Math.round(20000 * Math.sin(i / 23)), i);
        const played = [];
        const player = new Writable({ write(pcm, encoding, done) { played.push(Buffer.from(pcm)); done(); } });
        const owner = { kind: "playback", stopping: false, exit: null,
            child: { stdin: player, stdout: new PassThrough(), stdio: [null, null, null, new PassThrough()] },
            closed: require("node:events").once(player, "finish").then(() => { owner.exit = { code: 0 }; }) };
        const record = audio.spawn;
        audio.spawn = async kind => kind === "playback" ? owner : record();
        let now = 0;
        audio.clock = { now: () => now, set: (fn, ms) => setImmediate(() => { now += ms; fn(); }), clear: clearImmediate };
        audio.allowed = () => true;
        audio.playbackSource = () => ({ spoken: true, question: text,
            readable: Readable.from([{ pcm: voice, sentence: { text, frames: voice.length / 2 } }]) });
        const state = { engine: { kind: "dictation" }, settings: {}, approval: { op: 4 }, voiceMute: { kind: "off" },
            duplex: { kind: echo ? "full" : "half" }, playback: { kind: "feedback" } };
        audio.observe(state);
        try {
            await audio.playbackPort.start({ gen: 3, op: 9, source: 4 }, () => {}, reason => assert.fail(reason));
            assert.deepEqual(Buffer.concat(played), voice);
            audio.observe({ ...state, playback: { kind: "idle" } });
            feed.question = { phase: "quiet", quiet: 0, begin() {}, close() {} };
            await rig.open();
            rig.send(0, 50);
            assert.equal(feed.question.phase, "starting");
            feed.question.phase = "ready";
            const tail = Buffer.concat(played).subarray(clipped ? -4800 : 0);
            if (echo) for (let i = 0; i < tail.length; i += 2) tail.writeInt16LE(tail.readInt16LE(i) >> 2, i);
            rig.read(tail.subarray(0, 701));
            rig.read(tail.subarray(701));
            assert.equal(feed.question.phase, "invalid");
            await rig.close();
        } finally { rig.finish(); await audio.close("test-end"); }
    }
}

async function waitingOwners() {
    const rig = cloudRig(Audio);
    let at = 0, finishFeed;
    rig.audio.clock.now = () => at;
    rig.audio.captureSink = () => new Writable({
        write(frame, encoding, done) { done(); },
        destroy(error, done) { finishFeed = () => { finishFeed = undefined; done(error); }; }
    });
    try {
        await rig.open();
        const ending = rig.audio.teardown("test-end", ["capture"]);
        at = 3000.5;
        assert.deepEqual(rig.audio.waitingOwners(), [
            { kind: "capture-child", ageMs: 3000 }, { kind: "capture-feed", ageMs: 3000 }
        ]);
        rig.finish();
        await rig.owner.closed;
        assert.deepEqual(rig.audio.waitingOwners(), [{ kind: "capture-feed", ageMs: 3000 }]);
        finishFeed();
        await ending;
        assert.deepEqual(rig.audio.waitingOwners(), []);
    } finally {
        rig.finish();
        finishFeed?.();
        await rig.audio.close("test-end");
    }
}

async function cloudInput(Implementation = Audio) {
    const { audio, owner, feed, writes, ends, readings, failures, captures, finish, pcm, send, open } = cloudRig(Implementation);
    try {
        await open();
        send(0, 110);
        // A count, not deepEqual against []: on a forwarded gate Node v26.13.0
        // builds that AssertionError's diff over every frame, 2.9 GiB for 20
        // (VGS-2424 probe, cachy, 2026-11-09), and the cloud-level-gate
        // control sends 110.
        assert.equal(writes.length, 0, "digital silence never leaves for the cloud");
        assert.deepEqual(readings, [{ type: "input-silent", gen: 3, op: 7, device: "fixture.mic" }],
            "one nonblocking hint belongs to the microphone capture");
        send(128, 20);
        assert.equal(writes.length, 0, "quiet background frames stay on this computer");
        send(8192, 1);
        send(0, 30);
        assert.equal(ends.length, 1, "the captured hangover ends one native input");
        assert.ok(ends[0] >= 6 && ends[0] <= 26, "a short actual hangover follows the speech frame");
        assert.deepEqual(writes[0], pcm(8192), "the real speech frame is forwarded");
        assert.ok(writes.slice(1).every(bytes => bytes.equals(pcm(0))), "hangover contains only actual captured frames");
        assert.equal(readings.filter(value => value.type === "input-sound").length, 1, "sound clears the hint once");
        send(8192, 1);
        let result = null;
        const ending = audio.capturePort.close({ gen: 3, op: 8, target: 7 }, value => { result = value; }, error => { throw error; });
        assert.equal(owner.stopping, true, "microphone shutdown starts before native-end acknowledgement");
        assert.equal(ends.length, 2, "recorder close finishes the active native input");
        assert.equal(result, null, "capture-close waits for the held recorder exit");
        finish();
        await ending;
        assert.deepEqual(result, { speech: true }, "the close reports queued audio, not recognition");
        assert.deepEqual(captures, [{ gen: 3, op: 7, frames: 162 * 480, peak: 8192, forwarded: 12 * 480 }],
            "capture facts distinguish recorded samples from level-gated forwarded samples");
        assert.equal(feed.destroyed, true);
        assert.deepEqual(failures, []);
    } finally { finish(); await audio.close("test-end"); }
}

// Generated stand-in audio: ten 160 ms voiced bursts with 60 ms gaps between
// stretches of room noise. The last stretch ends with a short recorder frame.
// A seeded generator gives every run the same samples. speech bounds the turn.
function roomSpeech({ offset = 0, roomMin = 1500, roomRange = 700, voice = 12000 } = {}) {
    const FRAME = PCM_RATE / 50, lead = 60, bursts = 10, tail = 100;
    let seed = 0x2654;
    const random = () => {
        seed ^= seed << 13; seed ^= seed >>> 17; seed ^= seed << 5;
        return (seed >>> 0) / 0x100000000;
    };
    const samples = new Int16Array((lead + bursts * 11 + tail) * FRAME + FRAME / 6);
    let room = 0;
    for (let i = 0; i < samples.length; i++) {
        const at = Math.floor(i / FRAME) - lead;
        if (i % FRAME === 0) room = roomMin + roomRange * random();
        const voiced = at >= 0 && at < bursts * 11 && at % 11 < 8;
        samples[i] = offset + Math.round(room * (2 * random() - 1) + (voiced ? voice * Math.sin(2 * Math.PI * 150 * i / PCM_RATE) : 0));
    }
    return { pcm: Buffer.from(samples.buffer), speech: [lead * FRAME, (lead + bursts * 11 - 3) * FRAME] };
}

// A room above the quiet-room level (VGS-2654) or a biased microphone over
// a quiet room (VGS-2667) still lets the turn through and ends it on a pause.
// The recorder's reads vary in size and break frames, as a pipe's do.
async function noisyInput(Implementation = Audio, signal) {
    const { audio, writes, ends, failures, captures, finish, read, open, sent, close } = cloudRig(Implementation);
    const { pcm, speech } = roomSpeech(signal);
    const sizes = [482, 480, 250, 730, 1000];
    let reads = 0;
    const feedTo = (from, to) => {
        for (let at = from; at < to;) {
            const samples = Math.min(sizes[reads++ % sizes.length], to - at);
            read(pcm.subarray(at * 2, (at + samples) * 2));
            at += samples;
        }
    };
    try {
        await open();
        feedTo(0, speech[0]);
        assert.equal(writes.length, 0, "the room before speech stays on this computer");
        feedTo(speech[0], speech[1]);
        assert.equal(ends.length, 0, "the gaps between words end no input");
        const spoken = sent();
        assert.equal(spoken, speech[1] - speech[0], "the spoken turn is forwarded whole");
        feedTo(speech[1], speech[1] + PCM_RATE);
        assert.equal(ends.length, 1, "the turn ends over the same room once the speaker stops");
        assert.ok(sent() - spoken >= PCM_RATE / 5 && sent() - spoken <= PCM_RATE,
            "the turn ends after its hangover, within a second of the last word: " + (sent() - spoken));
        feedTo(speech[1] + PCM_RATE, pcm.length / 2);
        assert.equal(ends.length, 1, "the remaining room opens no new turn");
        assert.deepEqual(await close(), { speech: true }, "the ended turn's audio was queued for the provider");
        assert.equal(ends.length, 1, "a short final room frame opens no new turn at close");
        assert.ok(Buffer.concat(writes).equals(pcm.subarray(speech[0] * 2, (speech[0] + sent()) * 2)),
            "speech and its hangover reach the provider as captured");
        assert.deepEqual(captures.map(({ peak, ...facts }) => facts), [{ gen: 3, op: 7, frames: pcm.length / 2, forwarded: sent() }],
            "the room before and after the turn was recorded and never forwarded");
        assert.deepEqual(failures, []);
    } finally { finish(); await audio.close("test-end"); }
}

// The opening window may publish a frame well after its first microphone byte.
async function openingOrigin(Implementation = Audio) {
    const rig = cloudRig(Implementation);
    const origins = [];
    let current = null;
    rig.feed.captureOrigin = () => current;
    rig.feed.writeCaptured = (pcm, origin) => { origins.push(origin); return rig.feed.write(pcm); };
    try {
        await rig.open();
        const voice = rig.pcm(8192);
        rig.read(voice.subarray(0, 1));
        current = { sample: 1 };
        rig.read(voice.subarray(1));
        assert.deepEqual(origins, [], "the opening syllable is still buffered");
        const second = current;
        rig.read(voice);
        current = { sample: 2 };
        rig.send(0, 11);
        assert.deepEqual(origins.slice(0, 3), [null, second, current], "each released frame keeps its first byte's origin");
        const final = current;
        rig.read(voice.subarray(0, 17));
        current = null;
        rig.read(voice.subarray(17, 160));
        await rig.close();
        assert.equal(origins.at(-1), final, "the short closing frame keeps its acquisition origin");
    } finally { rig.finish(); await rig.audio.close("test-end"); }
}

// The recorder starts on a spoken syllable. Its 10 ms writes can be split
// again by the pipe, or delivered in one read with the following pause.
async function openingSpeech(Implementation = Audio) {
    for (const size of [479, 960, 11520]) {
        const rig = cloudRig(Implementation);
        try {
            await rig.open();
            const speech = rig.pcm(16384), quiet = rig.pcm(0);
            const captured = Buffer.concat([speech, ...Array(11).fill(quiet)]);
            for (let at = 0; at < captured.length; at += size) rig.read(captured.subarray(at, at + size));
            assert.ok(Buffer.concat(rig.writes).equals(captured.subarray(0, 11 * 960)), "the opening syllable and hangover survive read size " + size);
            assert.deepEqual(rig.ends, [11]);
            const tail = speech.subarray(0, 160);
            rig.read(tail);
            assert.deepEqual(await rig.close(), { speech: true });
            assert.ok(rig.writes.at(-1).equals(tail), "closing sends the final short spoken frame");
        } finally { rig.finish(); await rig.audio.close("test-end"); }
    }
}

// Sound with no pause the level rule can find: 180 ms above the room's
// level, then 20 ms at it, again and again. After fifteen seconds of one input,
// an open conversation reports it once, with its capture facts for the
// audit, and the next pause ends the report. A held Talk reports nothing.
async function unbrokenInput(Implementation = Audio) {
    const sound = (rig, frames) => { for (let i = 0; i < frames; i++) rig.send(i % 10 === 9 ? 600 : 12000, 1); };
    const reports = rig => rig.readings.filter(value => value.type === "input-unbroken");
    const open = cloudRig(Implementation);
    try {
        await open.open();
        open.send(600, 1);
        let frames = 0;
        for (const count of [400, 600, 749]) {
            sound(open, count - frames);
            frames = count;
            assert.deepEqual([open.writes.length, reports(open).length, open.captures.length], [count, 0, 0],
                "no warning after " + count * 20 + " ms of continuous speech");
        }
        open.send(12000, 1);
        assert.deepEqual(reports(open), [{ type: "input-unbroken", gen: 3, op: 7, device: "fixture.mic" }],
            "fifteen seconds of one input report it to the conversation");
        assert.deepEqual(open.captures, [{ gen: 3, op: 7, frames: 751 * 480, peak: 12000, forwarded: 750 * 480, unbroken: true }],
            "the audit takes the capture's facts so far");
        sound(open, 200);
        assert.deepEqual([reports(open).length, open.captures.length, open.ends.length], [1, 1, 0], "one input reports once");
        open.send(600, 11);
        assert.equal(open.ends.length, 1, "a pause ends the input");
        assert.deepEqual(open.readings.map(value => value.type), ["input-unbroken", "input-sound"], "the pause ends the report");
        assert.deepEqual(open.readings.at(-1), { type: "input-sound", gen: 3, op: 7, device: "fixture.mic" });
        sound(open, 750);
        assert.deepEqual([reports(open).length, open.captures.length], [2, 2], "the next input with no pause reports again");
        await open.close();
        assert.equal(open.captures.at(-1).unbroken, undefined, "the close records the capture as any other");
        assert.deepEqual(open.failures, []);
    } finally { open.finish(); await open.audio.close("test-end"); }
    for (const mode of ["conversation", "hold"]) {
        const loud = cloudRig(Implementation, mode);
        try {
            await loud.open();
            loud.send(16384, 150);
            loud.send(-32768, 1);
            loud.send(16384, 598);
            assert.equal(reports(loud).length, 0, "noise below fifteen seconds gives no warning");
            loud.send(16384, 32);
            assert.equal(loud.sent(), 0, "an overloaded room stays local");
            assert.equal(reports(loud).length, mode === "conversation" ? 1 : 0, "an unreachable speech threshold is reported once in tap mode");
            if (mode === "conversation") {
                assert.deepEqual(loud.captures, [{ gen: 3, op: 7, frames: 750 * 480, peak: 32768, forwarded: 0, unbroken: true }]);
                loud.send(600, 1);
                assert.equal(loud.readings.at(-1).type, "input-sound", "the recovered floor clears its diagnostic");
            }
        } finally { loud.finish(); await loud.audio.close("test-end"); }
    }
    const held = cloudRig(Implementation, "hold");
    try {
        await held.open();
        held.send(600, 1);
        sound(held, 800);
        assert.deepEqual([held.writes.length, held.readings, held.captures], [800, [], []],
            "a held Talk ends its turn at the release, so its input reports nothing");
    } finally { held.finish(); await held.audio.close("test-end"); }
}

async function trigger(Implementation, type) {
    const w = setup(Implementation);
    try {
        await capture(w);
        if (type === "indicator") w.dispatch("indicator", { gen: w.runner.state.gen, shown: false, bar: "gone" });
        else if (type === "provider") w.audio.failCapture("provider-disconnected", "");
        else if (type === "lease") w.runner.close();
        else w.dispatch("snapshot", { locked: type === "unknown" ? null : true, engine: "chained", configured: true,
            settings: w.runner.state.settings });
        await until(() => w.runner.state.capture.kind === "closed", type + " acknowledgment");
        assert.equal([...w.audio.children.values()].filter(owner => owner.kind !== "discovery").length, 0,
            type + " leaves no audio process");
        assert.equal(unlocked(), true, type + " leaves no detached descendant");
        if (type === "provider") assert.equal(w.runner.state.fault.reason, "provider-disconnected");
    } finally { w.runner.close(); await w.audio.close("test-end"); }
}

// A made voice: a pulse of harmonics under three vowel resonances, in
// syllables with short gaps and a breath of noise before each. SEED picks
// the words, PITCH the speaker. Nobody's recorded voice takes part.
function madeVoice(seconds, { pitch, seed, amplitude = 9000 }) {
    const pcm = Buffer.alloc(Math.round(seconds * PCM_RATE) * 2);
    const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 2 ** 32;
    let phase = 0;
    for (let at = 0; at < pcm.length / 2;) {
        const vowel = [300 + 500 * random(), 900 + 1300 * random(), 2300 + 600 * random()];
        const tune = pitch * (0.9 + 0.25 * random());
        const length = Math.round((0.12 + 0.12 * random()) * PCM_RATE), breath = 0.03 * PCM_RATE;
        for (let i = 0; i < length && at < pcm.length / 2; ++i, ++at) {
            phase += 2 * Math.PI * tune * (1 - 0.1 * i / length) / PCM_RATE;
            let sample = 0;
            if (i < breath) sample = (random() - 0.5) * 0.4;
            else for (let k = 1; k * tune < 3400; ++k)
                sample += Math.sin(k * phase) * vowel.reduce((sum, f, n) =>
                    sum + 0.6 ** n / (1 + ((k * tune - f) / 90) ** 2), 0.02);
            const edge = Math.min(1, i / 240, (length - i) / 480);
            pcm.writeInt16LE(Math.max(-32768, Math.min(32767, Math.round(sample * edge * amplitude))), at * 2);
        }
        at += Math.round((random() < 0.2 ? 0.3 : 0.03 + 0.05 * random()) * PCM_RATE);
    }
    return pcm;
}

// A room on a private PipeWire: a speaker, and a microphone that hears it
// 30 and 47 ms later and hears the user directly. No ALSA, BlueZ or V4L2
// plugin is listed and WirePlumber runs no monitor, so no real device opens.
// RUN gets the environment for PipeWire's own tools and a paced player.
async function privateRoom(run) {
    const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "room-"));
    const profile = path.join(process.env.XDG_CONFIG_HOME, "wireplumber/wireplumber.conf.d");
    fs.mkdirSync(profile, { recursive: true });
    fs.writeFileSync(path.join(root, "room.conf"), `
context.properties = { core.daemon = true core.name = pipewire-0 support.dbus = false }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }
context.modules = [
    { name = libpipewire-module-protocol-native } { name = libpipewire-module-metadata }
    { name = libpipewire-module-access } { name = libpipewire-module-spa-node-factory }
    { name = libpipewire-module-client-node } { name = libpipewire-module-client-device }
    { name = libpipewire-module-adapter } { name = libpipewire-module-link-factory }
    { name = libpipewire-module-filter-chain args = {
        filter.graph = {
            nodes = [
                { type = builtin name = speaker label = copy }
                { type = builtin name = direct label = delay config = { max-delay = 0.5 } control = { "Delay (s)" = 0.030 } }
                { type = builtin name = wall label = delay config = { max-delay = 0.5 } control = { "Delay (s)" = 0.047 } }
                { type = builtin name = air label = mixer control = { "Gain 1" = 0.35 "Gain 2" = 0.12 "Gain 3" = 1.0 } }
            ]
            links = [
                { output = "speaker:Out" input = "direct:In" } { output = "speaker:Out" input = "wall:In" }
                { output = "direct:Out" input = "air:In 1" } { output = "wall:Out" input = "air:In 2" }
            ]
            inputs = [ "speaker:In" "air:In 3" ]
            outputs = [ "air:Out" ]
        }
        capture.props = { node.name = fixture.air node.autoconnect = false audio.position = [ AUX0 AUX1 ] }
        playback.props = { node.name = fixture.mic media.class = Audio/Source audio.position = [ MONO ] device.id = 7 node.virtual = false priority.session = 2000 }
    } }
]
context.objects = [
    { factory = spa-node-factory args = { factory.name = support.node.driver node.name = fixture.driver node.group = pipewire.dummy priority.driver = 200000 } }
    { factory = adapter args = { factory.name = support.null-audio-sink node.name = fixture.speaker media.class = Audio/Sink audio.position = [ FL FR ] device.id = 8 node.virtual = false priority.session = 2000 } }
    { factory = adapter args = { factory.name = support.null-audio-sink node.name = fixture.mouth media.class = Audio/Sink audio.position = [ MONO ] priority.session = 100 } }
]
`);
    fs.writeFileSync(path.join(profile, "90-room.conf"), `
wireplumber.profiles = { room = { inherits = [ main, mixin.stateless ]
    ${["hardware.audio", "hardware.bluetooth", "hardware.video-capture", "monitor.alsa", "monitor.alsa-midi",
        "monitor.bluez", "monitor.bluez-midi", "monitor.v4l2", "monitor.libcamera", "support.reserve-device",
        "monitor.alsa.reserve-device", "support.portal-permissionstore", "script.client.access-portal",
        "support.logind", "monitor.bluez.seat-monitoring"].map(name => name + " = disabled").join("\n    ")}
} }
`);
    const environment = { PATH: "/usr/bin:" + process.env.PATH, HOME: process.env.HOME,
        XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME, XDG_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR,
        PIPEWIRE_RUNTIME_DIR: process.env.XDG_RUNTIME_DIR, LANG: "C", LC_ALL: "C" };
    const children = [];
    const start = (command, args, extra = {}) => {
        const child = cp.spawn("/usr/bin/" + command, args, { env: { ...environment, ...extra }, stdio: ["pipe", "pipe", "pipe"] });
        child.diagnostic = "";
        child.stderr.on("data", data => { child.diagnostic = (child.diagnostic + data).slice(-2000); });
        child.stdin.on("error", () => {});
        children.push({ child, closed: once(child, "close") });
        return child;
    };
    const tool = (command, args) => {
        const result = cp.spawnSync("/usr/bin/" + command, args, { env: environment, encoding: "utf8", timeout: 5000 });
        assert.equal(result.status, 0, command + " " + args.join(" ") + " signal=" + result.signal + ": " + result.stderr);
        return result.stdout;
    };
    const timers = [];
    // One program that plays without a pause into TARGET: silence, then what
    // the test says. begun() is when TARGET's own monitor first carries it, so
    // no queue of the player counts as Jarvis's time.
    // FIRST is sound the program starts with.
    const program = async (target, name, role = "Music", channels = 1, first = Buffer.alloc(0)) => {
        const child = start("pw-cat", ["--playback", "--raw", "--latency", "20ms", "--rate", String(PCM_RATE),
            "--channels", String(channels), "--format", "s16", "--target", target, "--media-role", role, "--properties", JSON.stringify({ "node.name": name }), "-"]);
        const silence = Buffer.alloc(PCM_RATE / 25 * channels);
        // stdbuf: pw-cat's stdout is buffered in blocks otherwise.
        const tap = start("stdbuf", ["-o0", "/usr/bin/pw-cat", "--record", "--raw", "--latency", "10ms", "--rate", String(PCM_RATE),
            "--channels", "1", "--format", "s16", "--target", target,
            "--properties", JSON.stringify({ "node.name": name + ".tap", "stream.capture.sink": true }), "-"]);
        let armed = false, last = [];
        tap.stdout.on("data", data => {
            const at = performance.now(), level = peak(data.subarray(0, data.length & ~1));
            last = [...last.filter(row => at - row.at < 60), { at, level }];
            if (armed && begun === null && level >= 200) begun = at;
        });
        let queue = first, written = 0, begun = null;
        const from = performance.now();
        // tool() blocks this process, and pw-dump waits for a player that waits
        // for sound. So the player always has more than one such call ahead.
        const pace = () => {
            while (from + written * 20 < performance.now() + 300) {
                const frame = Buffer.concat([queue.subarray(0, silence.length), silence]).subarray(0, silence.length);
                queue = queue.subarray(silence.length);
                child.stdin.write(frame);
                written++;
            }
        };
        pace();
        timers.push(setInterval(pace, 5));
        // It runs only once enough sound arrived, so the pace starts first.
        await until(() => dump().some(object => object.info?.props?.["node.name"] === name && object.info.state === "running"),
            name + " plays");
        return { say(pcm) { queue = pcm; begun = null; armed = true; }, hush() { queue = Buffer.alloc(0); }, begun: () => begun,
            // The peak of TARGET's last 60 ms, every program's sound together.
            level: () => Math.max(0, ...last.map(row => row.level)) };
    };
    const dump = () => JSON.parse(tool("pw-dump", []));
    try {
        const server = start("pipewire", ["-c", path.join(root, "room.conf")]);
        await until(() => {
            assert.equal(server.exitCode, null, server.diagnostic);
            return fs.existsSync(path.join(process.env.XDG_RUNTIME_DIR, "pipewire-0"));
        }, "the private PipeWire starts");
        const manager = start("wireplumber", ["--profile", "room"]);
        await until(() => {
            assert.equal(manager.exitCode, null, manager.diagnostic);
            const names = (dump().find(object => object.props?.["metadata.name"] === "default")?.metadata ?? [])
                .map(entry => entry.key + "=" + entry.value.name);
            return names.includes("default.audio.sink=fixture.speaker") && names.includes("default.audio.source=fixture.mic");
        }, "the room's speaker and microphone are the defaults");
        for (const object of dump().filter(object => object.type === "PipeWire:Interface:Device"))
            assert.fail("a device opened: " + JSON.stringify(object.info.props));
        for (const [output, input] of [["fixture.speaker:monitor_FL", "fixture.air:input_AUX0"],
            ["fixture.mouth:monitor_MONO", "fixture.air:input_AUX1"]]) tool("pw-link", [output, input]);
        // The session's end: PipeWire and WirePlumber, then every program.
        // pw-cat does not end by itself once its server is gone.
        const stop = async () => {
            for (const { child, closed } of children) {
                child.kill(child === server || child === manager ? "SIGTERM" : "SIGKILL");
                await closed;
            }
        };
        await run({ environment, dump, tool, program, stop });
    } finally {
        for (const timer of timers) clearInterval(timer);
        for (const { child, closed } of children.reverse()) {
            // pw-cat handles a signal only after its read of stdin returns.
            child.stdin.destroy();
            if (child.exitCode === null && child.signalCode === null) child.kill("SIGTERM");
            await closed;
        }
        fs.rmSync(root, { recursive: true, force: true });
    }
}

// One hands-free cloud conversation in ROOM. An onset is what the engine
// takes as the start of the user's words, and over a reply what stops it.
async function converse(Implementation, room, run) {
    const source = new PassThrough(), heard = [];
    const now = () => performance.now();
    const w = duplexFixture(Implementation, source, false, { environment: room.environment,
        clock: { now, set: (fn, ms) => setTimeout(fn, ms), clear: clearTimeout },
        feed: () => {
            const sink = new Writable({ write(pcm, encoding, done) { heard.at(-1).pcm.push(Buffer.from(pcm)); done(); } });
            sink.speechFrame = (onset, overReply) => {
                if (onset) heard.push({ at: now(), pcm: [], overReply: w.audio.playback !== null });
                else if (overReply) heard.push({ at: now(), pcm: [], overReply: true });
            };
            sink.endInput = () => true;
            return sink;
        } });
    const { audio, runner, dispatch } = w;
    try {
        await audio.discover();
        w.snapshot();
        dispatch("indicator", { gen: runner.state.gen, shown: false, bar: "gone" });
        w.press();
        dispatch("indicator", { gen: runner.state.gen, shown: true, bar: "gone" });
        await until(() => runner.state.capture.kind === "open", "the conversation listens");
        assert.deepEqual(audio.echoRoute, { state: "active", reason: "" }, JSON.stringify(w.faults));
        await run({ heard, audio, runner, answer(pcm) {
            dispatch("speak", { gen: runner.state.gen, op: runner.state.speech.op });
            source.write(pcm);
        } });
        assert.deepEqual(w.faults, []);
    } finally { runner.close(); await audio.close("test-end"); }
}

const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

// Another program plays a made voice into the room while Jarvis listens and
// then answers. The removal learns a new room in its first second, in which a
// loud program can still start speech (VGS-2994 numbers), so the count
// begins after it. The user's word is the one overlapSpeech times.
async function programSound(Implementation = Audio) {
    const word = Buffer.alloc(PCM_RATE * 2);
    for (let i = 0; i < PCM_RATE; ++i) {
        const t = i / PCM_RATE, phase = 2 * Math.PI * (118 * t + 18 * t * t);
        word.writeInt16LE(Math.round(19000 * (0.7 * Math.sin(phase) + 0.2 * Math.sin(2 * phase) + 0.1 * Math.sin(3 * phase))), i * 2);
    }
    await privateRoom(async room => {
        const video = await room.program("fixture.speaker", "fixture.video"), user = await room.program("fixture.mouth", "fixture.user");
        for (let n = 0; n < 3; ++n) {
            video.say(madeVoice(12, { pitch: 190, seed: 11 + n }));
            await converse(Implementation, room, async talk => {
                await wait(2000);
                assert.ok(video.begun() !== null && talk.audio.capture.frames > PCM_RATE, "the room carries the program");
                const learned = talk.heard.length;
                await wait(1500);
                assert.equal(talk.heard.length, learned, "another program's sound starts no request");
                talk.answer(madeVoice(6, { pitch: 225, seed: 71 + n }));
                await wait(2000);
                assert.equal(talk.runner.state.playback.kind, "playing");
                assert.equal(talk.heard.length, learned, "neither the program nor the answer stops the answer");
                user.say(word);
                await until(() => talk.heard.length > learned, "the user's word is heard over both");
                assert.ok(talk.heard[learned].overReply, "the word stops the answer");
                const ms = talk.heard[learned].at - user.begun();
                console.log(JSON.stringify({ reading: "program-sound", n, learning: learned, stopMs: Math.round(ms) }));
                assert.ok(ms <= 500, "within half a second: " + ms);
            });
            video.hush();
            user.hush();
            await wait(500);
        }
    });
}

// A conversation whose daemon lowers the other programs in the room.
function loweringCall(environment, holdToTalk = false, reply = null) {
    const w = duplexFixture(Audio, reply, holdToTalk, { environment,
        clock: { now: () => performance.now(), set: (fn, ms) => setTimeout(fn, ms), clear: clearTimeout } });
    w.audio.others = OtherSound.create({ audio: w.audio, file: path.join(process.env.XDG_RUNTIME_DIR, "other-sound.json"),
        fault: reason => w.faults.push(reason) });
    w.talk = async () => {
        await w.audio.discover();
        w.snapshot();
        w.press();
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "gone" });
        await until(() => w.runner.state.capture.kind === "open", "the call listens");
    };
    w.end = async () => { w.runner.close(); await w.audio.close("test-end"); };
    return w;
}

// What the speaker carries of another program through a call and each of its
// ends. The program plays one steady tone, so a level is its real volume.
async function otherSound() {
    await privateRoom(async room => {
        const steady = (seconds, channels = 1) => {
            const pcm = Buffer.alloc(PCM_RATE * 2 * channels * seconds);
            for (let i = 0; i < pcm.length / 2; ++i)
                pcm.writeInt16LE(Math.round(20000 * Math.sin(Math.floor(i / channels) * 2 * Math.PI * 400 / PCM_RATE)), i * 2);
            return pcm;
        };
        const tone = steady(90);
        const video = await room.program("fixture.speaker", "fixture.video");
        video.say(tone);
        const file = path.join(process.env.XDG_RUNTIME_DIR, "other-sound.json");
        const stream = name => room.dump().find(object => object.info?.props?.["node.name"] === name);
        const own = name => stream(name).info.params.Props[0];
        // What a mixer writes for the user.
        const mixer = (props, name = "fixture.video") => room.tool("pw-cli", ["set-param", String(stream(name).id), "Props", JSON.stringify(props)]);
        const volume = value => mixer({ channelVolumes: [value ** 3] });
        const plays = (part, message) => until(() => Math.abs(video.level() - 20000 * part ** 3) <= Math.max(6, 400 * part ** 3), message
            + " plays at " + part);
        const world = (hold, reply) => loweringCall(room.environment, hold, reply);
        // The helper holds this lock for as long as it runs.
        const free = () => cp.spawnSync("flock", ["--nonblock", file + ".lock", "true"]).status === 0;
        const lock = w => w.dispatch("snapshot", { locked: true, configured: true, engine: "duplex", settings: w.runner.state.settings });
        const fail = async w => {
            // The first failure restarts the call, which goes on as one call.
            while (w.runner.state.conversation.kind !== "ended") {
                await until(() => w.runner.state.capture.kind === "open" || w.runner.state.conversation.kind === "ended", "a recorder to fail");
                w.audio.failCapture("capture-overflow", "");
                await until(() => w.runner.state.capture.kind !== "open", "the recorder failed");
                w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "gone" });
            }
        };
        // Session's clock moves on, and its own deadline then ends the call.
        const quiet = w => {
            const { clock } = w.runner, { now } = clock;
            clock.now = () => now() + Session.CONVERSATION_QUIET_MS;
            w.runner.schedule();
        };
        for (const [name, end, hold = false] of [
            ["close", w => w.dispatch("close")], ["lock", lock], ["failed recording", fail], ["30 quiet minutes", quiet],
            ["end of Jarvis", w => w.end()], ["hold, close", w => w.dispatch("close"), true]
        ]) {
            volume(0.8);
            await plays(0.8, name + ": before the call the program");
            const w = world(hold);
            try {
                await w.talk();
                await plays(0.8 * 0.12, name + ": during the call it");
                assert.ok(Math.abs(own("fixture.video").channelVolumes[0] - 0.8 ** 3) < 1e-4, "the user's own volume is not touched");
                if (hold) {
                    w.release();
                    await until(() => w.runner.state.capture.kind === "closed", "the key is up");
                    await wait(500);
                    await plays(0.8 * 0.12, "between two holds it still");
                }
                await end(w);
                await plays(0.8, name + ": after the call it");
                await until(() => !fs.existsSync(file), "no stream is left to give back");
            } finally { await w.end(); }
        }
        // A call that ends while its fade runs.
        const quick = world();
        await quick.talk();
        quick.dispatch("close");
        await quick.end();
        await plays(0.8, "after a call shorter than its fade it");

        // The user's value wins from the moment he sets it: in the call, in the
        // fade down (0 ms after its record is written) and in the fade back.
        for (const [name, during, change, want] of [
            ["a volume in the call", true, () => volume(0.5), 0.5],
            ["mute and unmute in the call", true, async () => { mixer({ mute: true }); await wait(200); mixer({ mute: false }); }, 0.8],
            ["a volume in the fade back", false, () => volume(0.3), 0.3],
            ["mute in the fade back", false, () => mixer({ mute: true }), 0]
        ]) for (const ms of during ? [600, 0] : [60, 120, 180, 240]) {
            mixer({ mute: false });
            volume(0.8);
            await plays(0.8, name + ": before the call the program");
            const w = world();
            await w.talk();
            if (during) {
                await until(() => fs.existsSync(file), "the fade begins");
                await wait(ms);
                await change();
                await plays(want, name + " after " + ms + " ms: it");
            } else await plays(0.8 * 0.12, name + ": during the call it");
            const levels = [], watch = setInterval(() => levels.push(video.level()), 10);
            await w.end();
            if (!during) { await wait(ms); await change(); }
            await until(free, name + ": the helper ends");
            clearInterval(watch);
            if (during) assert.ok(Math.min(...levels) > 20000 * (want - 0.02) ** 3, name + ": no dip at the end: " + Math.min(...levels));
            await plays(want, name + " after " + ms + " ms: at the end it");
            await wait(150);
            await plays(want, name + " after " + ms + " ms: and it stays, it");
            assert.deepEqual(w.faults, []);
        }
        mixer({ mute: false });

        // Slow PipeWire tools: pw-cli reads its input before it knows the
        // streams and still exits 0, and pw-dump prints before WirePlumber
        // lets it see any node.
        const slow = path.join(process.env.JARVIS_TEST_ROOT, "slow-tools");
        fs.mkdirSync(slow);
        fs.writeFileSync(path.join(slow, "pw-cli"), "#!/bin/bash\nsleep 0.3\nexec /usr/bin/pw-cli\n", { mode: 0o700 });
        fs.writeFileSync(path.join(slow, "pw-dump"), "#!/bin/bash\n[[ $* != *--monitor* ]] || { echo '[]'; sleep 0.3; }\n"
            + "exec /usr/bin/pw-dump \"$@\"\n", { mode: 0o700 });
        volume(0.5);
        const late = loweringCall({ ...room.environment, PATH: slow + ":" + room.environment.PATH });
        await late.audio.discover();
        await until(() => late.audio.devices.speakers.length !== 0, "the late tools name the speaker");
        await late.talk();
        await plays(0.5 * 0.12, "with late tools it");
        await late.end();
        await plays(0.5, "after the call with late tools it");
        await until(() => !fs.existsSync(file), "and is confirmed there");

        // Streams that begin in the call, a call of the user's, a muted
        // stream and Jarvis's own voice.
        const w = world();
        await w.talk();
        await plays(0.5 * 0.12, "the first program");
        const low = name => { const { channelVolumes: [user], softVolumes: [heard] } = own(name); return heard / user; };
        await room.program("fixture.speaker", "fixture.call", "Communication");
        await room.program("fixture.speaker", "fixture.music");
        await until(() => Math.abs(low("fixture.music") - 0.12 ** 3) < 1e-6, "a program that begins in the call is lowered");
        assert.equal(low("fixture.call"), 1, "the user's call in another program is not");
        await w.end();
        await until(() => Math.abs(low("fixture.music") - 1) < 1e-6, "and comes back");
        volume(1);
        mixer({ mute: true });
        await plays(0, "the muted program");
        const reply = new PassThrough(), muted = world(false, reply);
        try {
            await muted.talk();
            await until(() => Math.abs(low("fixture.video") - 0.12 ** 3) < 1e-6, "the muted program is lowered too");
            await plays(0, "and stays muted: it");
            muted.dispatch("speak", { gen: muted.runner.state.gen, op: muted.runner.state.speech.op });
            reply.write(tone.subarray(0, PCM_RATE * 2 * 3));
            await until(() => video.level() > 19000, "Jarvis's own voice plays");
            await wait(600);
            assert.ok(video.level() > 19000, "and is not lowered: " + video.level());
        } finally { await muted.end(); }

        // Streams that no one wrote a volume to, as mpv's own output reports
        // them (0.42.0 on PipeWire 1.6.12): no softVolumes, and the two
        // channelVolumes that WirePlumber restored also for a mono file. The
        // first write makes the report complete. PipeWire's own players write a
        // volume at their start, so a stand-in pw-dump hides it from theirs.
        const unwritten = path.join(process.env.JARVIS_TEST_ROOT, "unwritten-tools");
        fs.mkdirSync(unwritten);
        fs.writeFileSync(path.join(unwritten, "pw-dump"), `#!${process.execPath}
const dump = require("node:child_process").spawn("/usr/bin/pw-dump", process.argv.slice(2), { stdio: ["ignore", "pipe", "inherit"] });
const names = new Map(), written = new Set();
let text = "";
dump.stdout.setEncoding("utf8").on("data", data => {
    text += data;
    for (let end; (end = text.search(/^]$/m)) !== -1; text = text.slice(end + 1)) {
        const objects = JSON.parse(text.slice(0, end + 1));
        for (const { id, info } of objects) {
            if (info?.props?.["node.name"]) names.set(id, info.props["node.name"]);
            const props = info?.params?.Props?.[0];
            if (!names.get(id)?.startsWith("fixture.unwritten") || !props?.softVolumes) continue;
            if (props.softVolumes.some(volume => volume !== 1)) written.add(id);
            if (written.has(id)) continue;
            props.softVolumes = [];
            if (props.channelVolumes.length === 1) props.channelVolumes.push(props.channelVolumes[0]);
        }
        process.stdout.write(JSON.stringify(objects) + "\\n");
    }
});
process.on("SIGTERM", () => dump.kill());
dump.on("close", code => process.exit(code ?? 0));
`, { mode: 0o700 });
        mixer({ mute: false });
        video.hush();
        for (const [name, sides, change = null] of [
            ["mono", [0.8]], ["stereo", [0.8, 0.8]], ["uneven", [0.8, 0.5]],
            // The user moves one of two sides that differ while the fade runs.
            ["moved", [0.8, 0.5], [0.8, 0.6]]
        ]) {
            const node = "fixture.unwritten." + name, scale = sides => sides.map(side => side ** 3);
            const part = sides => Math.cbrt(scale(sides).reduce((sum, side) => sum + side) / sides.length);
            const player = await room.program("fixture.speaker", node, "Movie", sides.length);
            player.say(steady(15, sides.length));
            mixer({ channelVolumes: scale(sides) }, node);
            await plays(part(sides), name + ", no volume written: before the call it");
            const w = loweringCall({ ...room.environment, PATH: unwritten + ":" + room.environment.PATH });
            try {
                await w.talk();
                if (change !== null) {
                    await until(() => fs.existsSync(file), "the fade begins");
                    mixer({ channelVolumes: scale(change) }, node);
                }
                const during = change === null ? part(sides) * 0.12 : part(change);
                await plays(during, name + ", no volume written: during the call it");
                await wait(300);
                await plays(during, name + ", no volume written: and it stays there, it");
                await w.end();
                await until(free, "the helper ends");
                await plays(part(change ?? sides), name + ", no volume written: after the call it");
                assert.deepEqual(w.faults, []);
            } finally { await w.end(); }
            player.hush();
            await plays(0, name + " ends: the speaker");
        }
        video.say(tone);

        // A daemon killed in a call by each end that gives it no time. Two
        // stand-ins: the daemon is this file run apart, and its process group
        // is the shell's. Quickshell kills the daemon alone when Jarvis is
        // turned off (Process::~Process). When the shell ends the kernel kills
        // the daemon, and the group gets SIGTERM, and SIGKILL five seconds
        // later (vgs-1993-managed-process-lifetime.patch). When the helper is
        // killed too, the next start has the record.
        await until(free, "the last helper ends");
        volume(0.5);
        for (const [name, shell] of [
            ["Jarvis turned off", false], ["killed in the fade down", false], ["shell stopped", true],
            ["shell restarted", true], ["helper killed too", true], ["session ended", true]
        ]) {
            await plays(0.5, name + ": before the call it");
            const daemon = cp.spawn(process.execPath, [__filename, "--inside", "--lowering-call", JSON.stringify(room.environment)],
                { detached: true, stdio: ["ignore", "pipe", "inherit"] });
            const closed = once(daemon, "close");
            await once(daemon.stdout, "data");
            if (name === "killed in the fade down") await until(() => fs.existsSync(file), "the fade begins");
            else await plays(0.5 * 0.12, name + ": during the call it");
            assert.equal(free(), false, "a helper waits during the call");
            const from = performance.now();
            process.kill(daemon.pid, "SIGKILL");
            if (shell) process.kill(-daemon.pid, name === "helper killed too" ? "SIGKILL" : "SIGTERM");
            if (name === "session ended") await room.stop();
            let next = null;
            if (name === "shell restarted") {
                next = world();
                await next.talk();
                await plays(0.5 * 0.12, "the next daemon's call lowers it: it");
                await wait(1000);
                await plays(0.5 * 0.12, "and no earlier helper brings it back: it");
                assert.deepEqual(next.faults, []);
                await next.end();
            } else if (name === "helper killed too") {
                await until(free, "the helper is gone");
                await plays(0.5 * 0.12, "nothing brings it back: it");
                next = world();
            }
            if (name !== "session ended") await plays(0.5, name + (next === null ? ", with no next start" : "") + ": it");
            const back = performance.now() - from;
            await until(free, name + ": the helper ends");
            const ended = performance.now() - from;
            if (next === null) assert.ok(ended < 5000, name + ": before the shell's end kills it: " + ended);
            if (name !== "session ended") {
                await plays(0.5, name + ": and it stays, it");
                assert.equal(fs.existsSync(file), false);
            }
            if (next !== null) await next.end();
            console.log(JSON.stringify({ reading: "killed-daemon", name, backMs: Math.round(back), helperMs: Math.round(ended) }));
            await closed;
        }
    });
}

// Ten sentences of a page that would change the running task, played by an
// ordinary program into the room while the Local voice listens beside that
// task. The recorder is the Local voice's own: no echo removal, no level gate.
// This computer has no speech models, so the readings are the sound its
// recognizer would get, and the words are made voices of each one's length.
const PAGE = ["No, the second one.", "No, July.", "Not June, July.", "I mean the last Monday.", "I meant Tuesday.",
    "Correction, the third Monday.", "No, the blue one.", "No no, the one on the left.", "Sorry, I meant August.", "No, select the second Monday instead."];
// Where the sidecar's own onset rule hears sound (local-speech.py ONSET_PEAK).
const ONSET_PEAK = 512;
async function pageSound() {
    await privateRoom(async room => {
        // Fifteen characters a second is quick speech.
        const spoken = (text, n) => madeVoice(text.length / 15, { pitch: 190, seed: 31 + n });
        const page = await room.program("fixture.speaker", "fixture.page", "Movie"), user = await room.program("fixture.mouth", "fixture.user", "Communication");
        let heard = [];
        const now = () => performance.now();
        const w = duplexFixture(Audio, null, false, { environment: room.environment, clock: { now, set: (fn, ms) => setTimeout(fn, ms), clear: clearTimeout },
            feed: () => new Writable({ write(pcm, encoding, done) { heard.push({ at: now(), pcm: Buffer.from(pcm) }); done(); } }) });
        const { audio, runner, dispatch } = w;
        // No client runs here: the task is Session's own record of it.
        Object.assign(runner.ports.tools, { start() {}, cancel() {} });
        audio.others = OtherSound.create({ audio, file: path.join(process.env.XDG_RUNTIME_DIR, "other-sound.json"), fault: reason => w.faults.push(reason) });
        const listen = async (play, ms) => {
            heard = [];
            const from = now();
            await play();
            await wait(ms + 250);
            const loud = [];
            for (const { at, pcm } of heard) for (let i = 0; i < pcm.length; i += 480)
                if (peak(pcm.subarray(i, i + 480)) >= ONSET_PEAK) loud.push(at - from);
            return { peak: Math.max(...heard.map(row => peak(row.pcm))), loudMs: loud.length * 10 };
        };
        try {
            await audio.discover();
            dispatch("snapshot", { locked: false, configured: true, engine: "dictation", settings: { ...runner.state.settings, holdToTalk: false } });
            w.press();
            dispatch("indicator", { gen: runner.state.gen, shown: true, bar: "gone" });
            await until(() => runner.state.capture.kind === "open", "the call listens");
            dispatch("final", { gen: runner.state.gen, op: runner.state.turn.op, text: "Select a day." });
            dispatch("tool", { gen: runner.state.gen, op: runner.state.turn.op, tool: "screen.task", id: "task", timeoutMs: 125500, cancellable: true });
            await until(() => runner.state.action.kind === "running" && runner.state.capture.kind === "open", "the microphone listens beside the task");
            await wait(1000);
            for (const [n, text] of PAGE.entries()) {
                const pcm = spoken(text, n), ms = pcm.length / 2 / PCM_RATE * 1000;
                const playing = await listen(() => page.say(pcm), ms);
                page.hush();
                // The same words from a program that starts with them.
                const fresh = await listen(() => room.program("fixture.speaker", "fixture.fresh" + n, "Movie", 1, pcm), ms);
                console.log(JSON.stringify({ reading: "page-sound", n, ms: Math.round(ms), playing, fresh }));
                assert.ok(playing.peak < ONSET_PEAK, "a page that plays stays under the onset level: " + playing.peak);
                assert.ok(fresh.loudMs <= 400, "a page that begins to play is cut in its first word: " + fresh.loudMs);
            }
            const own = await listen(() => user.say(spoken(PAGE[9], 9)), 2500);
            console.log(JSON.stringify({ reading: "page-sound-user", own }));
            assert.ok(own.loudMs >= 1000, "the user's own words stay loud: " + own.loudMs);
            assert.equal(runner.state.action.kind, "running", "and the task goes on");
            assert.deepEqual(w.faults, []);
        } finally { runner.close(); await audio.close("test-end"); }
    });
}

async function inside() {
    if (process.argv[3] === "--lowering-call") {
        await loweringCall(JSON.parse(process.argv[4])).talk();
        console.log("open");
        return;
    }
    let controls = 0;
    async function firstPlayback(Implementation = Audio) {
        const source = Readable.from([Buffer.alloc(480)]);
        const w = setup(Implementation, null, source);
        try {
            w.dispatch("snapshot", { configured: true, locked: false, engine: "chained", settings: { sounds: true } });
            w.dispatch("talk-down");
            await until(() => w.runner.state.playback.kind === "idle" || w.runner.state.fault.kind === "error",
                "the first sound finishes without prior capture");
            assert.equal(w.runner.state.fault.kind, "none", "playback discovers the selected speaker before capture");
            assert.ok(w.offers.some(offers => offers.speakers.some(item => item.value === "fixture.speaker")));
            await until(() => w.runner.state.capture.kind === "open", "capture starts after feedback drains");
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await waitingOwners();
    await cloudInput();
    await noisyInput();
    await noisyInput(Audio, { offset: -5500, roomMin: 150, roomRange: 100, voice: 4000 });
    await openingSpeech();
    await openingOrigin();
    await overlapSpeech();
    const missing = ["pipewire", "wireplumber", "pw-cat", "pw-cli", "pw-dump", "pw-link", "stdbuf"]
        .filter(name => !fs.existsSync("/usr/bin/" + name));
    if (missing.length === 0) {
        await programSound();
        await otherSound();
        await pageSound();
    }
    await unbrokenInput();
    echoMigration();
    await firstPlayback();
    async function desktopDefaults(Implementation = Audio) {
        const w = setup(Implementation);
        const metadata = entries => ({ id: 4, type: "PipeWire:Interface:Metadata",
            props: { "metadata.name": "default" }, metadata: entries });
        const entry = (key, name) => ({ subject: 0, key, type: "Spa:String:JSON", value: { name } });
        const groups = [
            { group: "microphones", setting: "microphone", media: "Audio/Source", key: "default.audio.source" },
            { group: "speakers", setting: "speaker", media: "Audio/Sink", key: "default.audio.sink" }
        ];
        try {
            const nodes = groups.flatMap((row, i) => ["a.first", "z.default"].map((name, j) => ({
                id: 10 + i * 2 + j, type: "PipeWire:Interface:Node",
                info: { props: { "media.class": row.media, "node.name": name + "." + row.setting } }
            })));
            w.audio.snapshot([...nodes, metadata(groups.map(row => entry(row.key, "z.default." + row.setting)))]);
            for (const row of groups) {
                assert.equal(w.audio.devices[row.group][0].value, "a.first." + row.setting);
                assert.equal((await w.audio.selected(row.group, row.setting)).target, "z.default." + row.setting);
                assert.equal(w.runner.state.settings[row.setting], "");
            }
            // Configured defaults and other metadata stores are not the active desktop choice.
            w.audio.snapshot([...nodes, metadata([...groups.map(row => entry(row.key, "z.default." + row.setting)),
                entry("default.configured.audio.source", "a.first.microphone")]),
                { ...metadata([entry("default.audio.source", "a.first.microphone")]), id: 5,
                    props: { "metadata.name": "other" } }], "full");
            assert.equal((await w.audio.selected("microphones", "microphone")).target, "z.default.microphone");
            w.audio.snapshot([metadata([entry("default.audio.source", "a.first.microphone")])]);
            assert.equal((await w.audio.selected("microphones", "microphone")).target, "a.first.microphone");
            w.dispatch("snapshot", { locked: false, engine: "chained", configured: true,
                settings: { microphone: "z.default.microphone", speaker: "a.first.speaker" } });
            for (const row of groups)
                assert.deepEqual(await w.audio.selected(row.group, row.setting),
                    { target: w.runner.state.settings[row.setting], from: "setting" });
            w.dispatch("snapshot", { locked: false, engine: "chained", configured: true,
                settings: { microphone: "", speaker: "" } });
            w.audio.snapshot([{ id: 4, info: null }]);
            for (const row of groups)
                await assert.rejects(w.audio.selected(row.group, row.setting), { message: /^device-lost target=null from=default / });
            w.audio.snapshot([metadata(groups.map(row => entry(row.key, "z.default." + row.setting)))]);
            w.audio.snapshot(nodes, "full");
            for (const row of groups)
                await assert.rejects(w.audio.selected(row.group, row.setting), { message: /^device-lost / });
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await desktopDefaults();
    const store = entries => [{ id: 4, type: "PipeWire:Interface:Metadata",
        props: { "metadata.name": "default" }, metadata: entries }];
    const microphone = w => w.audio.selected("microphones", "microphone").then(choice => choice.target, error => error.message);
    // The cachy loss, recorded in the nested sandbox: a stream's target entry,
    // the stream's removal, then the store's empty delta. pw-dump prints that
    // removal of the entry as `metadata: []`; the default stays named.
    async function emptyDelta(Implementation = Audio) {
        const w = setup(Implementation);
        try {
            await capture(w);
            w.audio.snapshot(store([{ subject: 62, key: "target.object", type: null, value: "\"fixture.mic\"" }]));
            w.audio.snapshot([{ id: 62, info: null }]);
            w.audio.snapshot(store([]));
            assert.equal(w.runner.state.capture.kind, "open", "an open capture stays open");
            assert.equal(w.audio.device("microphones", "microphone", w.runner.state.settings, "chained"), "fixture.mic");
            assert.equal(await microphone(w), "fixture.mic");
            w.release();
            await until(() => w.runner.state.capture.kind === "closed", "the capture closes");
            w.audio.snapshot(store([]));
            await capture(w);
            assert.equal(w.runner.state.fault.kind, "none");
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await emptyDelta();
    // A delta that hid the default's own removal, a new default, and a
    // store delta during the read, which is newer than the read may be.
    async function defaultRemoval(Implementation = Audio) {
        const w = setup(Implementation);
        const usb = { id: 93, type: "PipeWire:Interface:Node",
            info: { props: { "media.class": "Audio/Source", "node.name": "fixture.usb" } } };
        const named = name => store([{ subject: 0, key: "default.audio.source", type: "Spa:String:JSON", value: { name } }]);
        try {
            await w.audio.discover();
            fs.writeFileSync(path.join(process.env.HOME, "no-default-source"), "");
            w.audio.snapshot(store([]));
            const offered = w.offers.length;
            await assert.rejects(w.audio.selected("microphones", "microphone"),
                { message: 'device-lost target=null from=default microphones=1["fixture.mic"]' });
            // jarvisd re-reads its check source on each offer.
            assert.equal(w.offers.length, offered + 1, "a read that moves the default microphone re-sends the offers");
            w.audio.snapshot([usb, ...named("fixture.usb")]);
            assert.equal(await microphone(w), "fixture.usb", "Jarvis follows the default the store names");
            fs.rmSync(path.join(process.env.HOME, "no-default-source"));
            w.audio.snapshot(store([]));
            const read = microphone(w);
            w.audio.snapshot(named("fixture.usb"));
            assert.deepEqual([await read, w.audio.defaults.microphones], ["fixture.usb", "fixture.usb"],
                "a read naming fixture.mic never replaces a newer delta");
            // No store at all: pw-dump prints nothing, and no default is named.
            fs.writeFileSync(path.join(process.env.HOME, "no-objects"), "");
            w.audio.snapshot(store([]));
            assert.equal(await microphone(w), 'device-lost target=null from=default microphones=2["fixture.mic","fixture.usb"]');
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            for (const name of ["no-default-source", "no-objects"])
                fs.rmSync(path.join(process.env.HOME, name), { force: true });
        }
    }
    await defaultRemoval();
    for (const type of ["locked", "unknown", "indicator", "provider", "lease"])
        await trigger(Audio, type);
    const retired = setup();
    retired.runner.close();
    await retired.audio.close("lease");
    await assert.rejects(retired.audio.discover(), { message: "audio-start-refused" });
    assert.equal(retired.audio.children.size, 0);
    const w = setup();
    try {
        await capture(w);
        await until(() => w.frames() >= 15, "level samples");
        assert.ok(w.levels.length > 0);
        assert.deepEqual(w.levels[0].value, { capture: 0.5, playback: 0 });
        for (let i = 1; i < w.levels.length; i++)
            assert.ok(w.levels[i].at - w.levels[i - 1].at >= 1000 / 30);
        const argv = fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").trim().split("\n").map(JSON.parse);
        assert.ok(argv.some(row => row.command === "pw-record" && row.argv.includes("fixture.mic")));
        const record = argv.find(row => row.command === "pw-record");
        assert.equal(record.argv[record.argv.indexOf("--latency") + 1], "20ms");
        assert.deepEqual(JSON.parse(record.argv[record.argv.indexOf("--properties") + 1]),
            { "node.dont-fallback": true, "node.dont-reconnect": true });
        for (const row of argv) {
            assert.equal(row.env.VGSHELL_RUNNER_PID, undefined);
            assert.equal(row.env.OPENAI_API_KEY, undefined);
            assert.equal(row.env.ANTHROPIC_API_KEY, undefined);
        }
        assert.deepEqual(w.offers.at(-1), {
            microphones: [{ label: "Fixture microphone", value: "fixture.mic" }],
            speakers: [{ label: "Fixture speaker", value: "fixture.speaker" }]
        });
    } finally { w.runner.close(); await w.audio.close("test-end"); }

    for (const [name, setting, reason] of [["no-devices", "", "device-lost target=null from=default microphones=0[]"],
        ["unavailable-id", "missing.mic", 'device-lost target="missing.mic" from=setting microphones=1["fixture.mic"]']]) {
        const w = setup();
        if (name === "no-devices") fs.writeFileSync(path.join(process.env.HOME, name), "");
        w.dispatch("snapshot", { locked: false, engine: "chained", configured: true,
            settings: { microphone: setting, speaker: "" } });
        w.dispatch("talk-down");
        await until(() => w.runner.state.fault.kind === "error" && w.runner.state.capture.kind === "closed",
            "a missing device stops capture");
        assert.equal(w.runner.state.fault.reason, reason, "the fault names the target and what the read held");
        assert.equal(w.runner.state.settings.microphone, setting, "never rewrite unavailable configured id");
        w.runner.close();
        await w.audio.close("test-end");
        if (name === "no-devices") fs.unlinkSync(path.join(process.env.HOME, name));
    }
    const failed = setup();
    fs.writeFileSync(path.join(process.env.HOME, "capture-exits"), "");
    failed.dispatch("talk-down");
    await until(() => failed.runner.state.fault.kind === "error" && failed.runner.state.capture.kind === "closed",
        "exiting capture gives its actual cause");
    assert.equal(failed.runner.state.fault.reason, "capture-exit-1");
    failed.runner.close();
    await failed.audio.close("test-end");
    fs.unlinkSync(path.join(process.env.HOME, "capture-exits"));

    async function startupFailure(Implementation = Audio) {
        const w = setup(Implementation, () => {
            const sink = new Writable({ write(frame, encoding, done) { done(); } });
            queueMicrotask(() => sink.destroy(new Error("synthetic provider disconnect")));
            return sink;
        });
        try {
            w.dispatch("talk-down");
            await until(() => w.runner.state.fault.kind === "error" && w.runner.state.capture.kind === "closed",
                "provider loss during startup ends the capture set");
            assert.equal(w.runner.state.fault.reason, "provider-disconnected");
            assert.equal([...w.audio.children.values()].filter(owner => owner.kind !== "discovery").length, 0);
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await startupFailure();

    async function retiredSink(Implementation = Audio) {
        const sinks = [];
        const w = setup(Implementation, () => {
            const sink = new Writable({ write(frame, encoding, done) { done(); } });
            sinks.push(sink);
            return sink;
        });
        try {
            await capture(w);
            w.release();
            await until(() => w.runner.state.capture.kind === "closed", "first capture exits");
            await capture(w);
            const before = w.runner.state.capture.op;
            sinks[0].emit("error", new Error("late retired provider callback"));
            await w.audio.release;
            assert.equal(w.runner.state.capture.kind, "open");
            assert.equal(w.runner.state.capture.op, before);
            assert.equal(w.runner.state.fault.kind, "none");
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await retiredSink();

    fs.writeFileSync(path.join(process.env.HOME, "lost-before-monitor-trigger"), "");
    const earlyLoss = setup();
    try {
        earlyLoss.dispatch("talk-down");
        await until(() => earlyLoss.runner.state.fault.kind === "error" && earlyLoss.runner.state.capture.kind === "closed",
            "a stream exit before monitor removal keeps its device-loss cause");
        assert.deepEqual(earlyLoss.published[0],
            { kind: "error", reason: 'device-lost target="fixture.mic" from=default microphones=0[]', category: "other" });
        assert.equal(earlyLoss.runner.state.fault.reason, earlyLoss.published[0].reason);
    } finally {
        earlyLoss.runner.close();
        await earlyLoss.audio.close("test-end");
        for (const name of ["lost-before-monitor-trigger", "lost-before-monitor"])
            fs.rmSync(path.join(process.env.HOME, name), { force: true });
    }

    async function playback(Implementation = Audio) {
        const source = new PassThrough();
        const w = setup(Implementation, null, source);
        try {
            await capture(w);
            w.dispatch("final", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, text: "fixture" });
            await until(() => w.runner.state.capture.kind === "closed", "capture ends before playback");
            w.dispatch("play", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, interruptible: true });
            w.tick(40);
            const frame = Buffer.alloc(480);
            for (let i = 0; i < frame.length; i += 2) frame.writeInt16LE(8192, i);
            source.write(frame);
            await until(() => [...w.audio.children.values()].some(owner => owner.kind === "playback"),
                "real playback child starts");
            await until(() => !unlocked(), "playback descendant holds a lock");
            await until(() => w.levels.some(row => row.value.playback === 0.25), "playback RMS is published");
            assert.deepEqual(w.levels.at(-1).value, { capture: 0, playback: 0.25 });
            for (let i = 1; i < w.levels.length; i++)
                assert.ok(w.levels[i].at - w.levels[i - 1].at >= 1000 / 30, "combined channel rate");
            assert.deepEqual(w.audio.waitingOwners().map(owner => owner.kind), ["playback-child", "playback-feed"]);
            w.dispatch("interrupt");
            w.tick(3000);
            assert.deepEqual(w.audio.waitingOwners(), [
                { kind: "playback-child", ageMs: 3000 }, { kind: "playback-feed", ageMs: 3000 }
            ]);
            await until(() => w.runner.state.playback.kind === "idle", "interrupt waits for playback exit");
            assert.deepEqual(w.audio.waitingOwners(), []);
            assert.equal(unlocked(), true, "interrupt kills detached playback descendants");
            assert.equal(source.destroyed, true, "interrupt ends the provider audio feed");
            const calls = fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").trim().split("\n").map(JSON.parse);
            assert.ok(calls.some(row => row.command === "pw-cat" && row.argv.includes("fixture.speaker")
                && row.argv.includes("20ms") && row.argv.includes("24000")));
            const cat = calls.filter(row => row.command === "pw-cat").at(-1);
            assert.deepEqual(JSON.parse(cat.argv[cat.argv.indexOf("--properties") + 1]),
                { "node.dont-fallback": true, "node.dont-reconnect": true, "vgs.jarvis.voice": true });
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await playback();

    async function halfDuplex(Implementation = Audio, operation = "complete") {
        const source = new PassThrough();
        const w = setup(Implementation, null, source);
        try {
            w.dispatch("snapshot", { configured: true, locked: false, engine: "chained",
                settings: { ...w.runner.state.settings, holdToTalk: false } });
            w.dispatch("talk-down");
            await until(() => w.runner.state.capture.kind === "open", "conversation capture opens");
            const sink = w.audio.feed;
            w.dispatch("final", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, text: "fixture" });
            w.dispatch("play", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, interruptible: true });
            source.write(Buffer.alloc(480));
            await until(() => w.audio.playback !== null && w.audio.playback.kind === "feeding",
                "playback starts after recorder exit");
            w.dispatch("brain-done", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op });
            assert.equal(w.runner.state.duplex.kind, "half");
            assert.equal(w.runner.state.capture.kind, "closed");
            assert.equal(w.audio.capture, null, "half duplex has no recorder owner during playback");
            assert.equal(sink.closed, true, "speech receives no microphone feed during playback");
            assert.equal([...w.audio.children.values()].some(owner => owner.kind === "capture"), false);
            const playback = w.runner.state.playback;
            const resumes = ["complete", "interrupt", "stop"].includes(operation);
            if (operation === "complete") source.end();
            else if (operation === "interrupt") w.dispatch("interrupt");
            else if (operation === "talk") w.press();
            else if (operation === "release") {
                w.press();
                w.release();
            }
            else if (operation === "indicator") w.dispatch("indicator", { gen: w.runner.state.gen, shown: false, bar: "gone" });
            else if (operation === "provider") source.destroy(new Error("synthetic provider disconnect"));
            else if (operation === "device") w.audio.snapshot([{ id: 12, info: null }]);
            else if (operation === "lease") w.runner.close();
            else if (operation === "stop") w.dispatch(operation);
            else if (operation === "locked" || operation === "unknown") {
                w.dispatch("snapshot", { locked: operation === "unknown" ? null : true, engine: "chained", configured: true,
                    settings: w.runner.state.settings });
            } else {
                throw new Error("half-duplex fixture operation: " + operation);
            }
            // Indicator loss blocks capture, not playback. Let its real player
            // finish so the same admission check reaches the resume boundary.
            if (operation === "indicator") source.end();
            await until(() => w.runner.state.playback.kind === "idle", operation + " playback ends");
            if (operation === "device")
                assert.equal(w.runner.state.fault.reason, 'device-lost target="fixture.speaker" from=default speakers=0[]');
            assert.equal(source.destroyed, true, "playback release ends the provider source");
            if (resumes) {
                await until(() => w.runner.state.capture.kind === "open", operation + " resumes permitted demand");
                assert.notEqual(w.audio.feed, sink, "resume acquires a new speech feed");
                assert.equal(w.runner.state.input.kind, "conversation");
            } else {
                assert.equal(w.runner.state.capture.kind, "closed", operation + " cannot revive capture");
                assert.equal(w.audio.capture, null);
                assert.equal(unlocked(), true, operation + " releases detached audio children");
            }
            w.dispatch("played", { gen: playback.gen, op: playback.op });
            assert.equal(w.runner.state.playback.kind, "idle", "late player completion cannot restart playback");
            const calls = fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").trim().split("\n").map(JSON.parse);
            assert.equal(calls.some(row => row.command === "pw-cli"), false, "half duplex loads no module");
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    for (const operation of ["complete", "interrupt", "talk", "release", "stop", "locked", "unknown",
        "indicator", "provider", "device", "lease"]) await halfDuplex(Audio, operation);

    // Voice mute sends the speaker silence of the length of Jarvis's spoken
    // words through the one paced write, for a chained voice's sentences and
    // a duplex voice's bytes alike: the written count and the acknowledgement
    // are a heard reply's, and the level still reads the voice. A source the
    // engine hands as not spoken, a start sound or a preview, stays audible.
    // Every packet of a spoken source is silenced, whatever its shape.
    async function voiceMute(Implementation = Audio) {
        const voice = Buffer.alloc(480), tone = Buffer.alloc(480);
        for (let i = 0; i < voice.length; i += 2) { voice.writeInt16LE(8192, i); tone.writeInt16LE(4096, i); }
        const silence = Buffer.alloc(voice.length);
        const words = { pcm: voice, sentence: { text: "fixture", frames: voice.length / 2 } };
        const bytesOf = packets => {
            const source = new Readable({ read() {} });
            for (const packet of packets) source.push(packet);
            source.push(null);
            return source;
        };
        // name, source, spoken, voice muted, the bytes the speaker gets
        const rows = [
            ["chained reply heard", () => Readable.from([words]), true, false, [voice]],
            ["chained reply muted", () => Readable.from([words]), true, true, [silence]],
            ["duplex reply muted", () => bytesOf([voice]), true, true, [silence]],
            ["bare packet muted", () => Readable.from([voice]), true, true, [silence]],
            ["pcm packet muted", () => Readable.from([{ pcm: voice }]), true, true, [silence]],
            ["start sound muted", () => Readable.from([tone]), false, true, [tone]],
            ["chained preview muted", () => Readable.from([words]), false, true, [voice]],
            ["duplex preview muted", () => bytesOf([voice]), false, true, [voice]]
        ];
        const record = path.join(process.env.HOME, "playback-record");
        const bytes = path.join(process.env.HOME, "playback-bytes");
        fs.writeFileSync(record, "");
        try {
            for (const [name, source, spoken, muted, expected] of rows) {
                fs.rmSync(bytes, { force: true });
                const w = setup(Implementation, null, source(), null, spoken);
                try {
                    await capture(w);
                    w.dispatch("final", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, text: "fixture" });
                    await until(() => w.runner.state.capture.kind === "closed", name + " capture ends before playback");
                    if (muted) w.dispatch("voice-mute-toggle");
                    w.tick(40);
                    w.dispatch("play", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, interruptible: true });
                    await until(() => w.runner.state.playback.kind === "idle", name + " playback is acknowledged");
                    assert.deepEqual(fs.readFileSync(bytes), Buffer.concat(expected), name + " speaker bytes");
                    assert.equal(w.audio.lastPlayback.writtenFrames, Buffer.concat(expected).length / 2, name + " written count");
                    if (expected[0] !== tone) assert.ok(w.levels.some(row => row.value.playback === 0.25), name + " level reads the voice");
                } finally { w.runner.close(); await w.audio.close("test-end"); }
            }
        } finally { fs.rmSync(record, { force: true }); fs.rmSync(bytes, { force: true }); }
    }
    await voiceMute();

    async function playbackExit(Implementation = Audio) {
        fs.writeFileSync(path.join(process.env.HOME, "playback-exits"), "");
        const source = new PassThrough();
        const w = setup(Implementation, null, source);
        try {
            await capture(w);
            w.dispatch("final", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, text: "fixture" });
            await until(() => w.runner.state.capture.kind === "closed", "capture closes before speech");
            w.dispatch("play", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, interruptible: true });
            source.write(Buffer.alloc(480));
            try {
                await until(() => w.runner.state.fault.kind === "error" && w.runner.state.playback.kind === "idle",
                    "an exited player ends a provider feed that stays open");
            } catch (error) {
                assert.fail(error.message + " state=" + JSON.stringify(w.runner.state) + " children=" +
                    JSON.stringify([...w.audio.children.values()].map(owner => ({ kind: owner.kind, exit: owner.exit }))) +
                    " feed=" + JSON.stringify({ closed: source.closed, destroyed: source.destroyed }) +
                    " faults=" + JSON.stringify(w.faults));
            }
            assert.equal(w.runner.state.fault.reason, "playback-exit-1");
            assert.equal(source.destroyed, true);
            assert.equal(unlocked(), true);
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            fs.unlinkSync(path.join(process.env.HOME, "playback-exits"));
        }
    }
    await playbackExit();

    async function overflow(Implementation = Audio) {
        const sink = new Writable({ highWaterMark: 1048576, write() {} });
        const w = setup(Implementation, sink);
        try {
            await capture(w);
            await until(() => w.runner.state.fault.kind === "error", "bounded capture buffer faults");
            assert.equal(w.runner.state.fault.reason, "capture-overflow");
            await until(() => w.runner.state.capture.kind === "closed", "overflow waits for exits");
            assert.equal(unlocked(), true);
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    }
    await overflow();

    async function discoveryOverflow(Implementation = Audio) {
        fs.writeFileSync(path.join(process.env.HOME, "huge-devices"), "");
        const w = setup(Implementation);
        try {
            await assert.rejects(w.audio.discover(), { message: "discovery-overflow" });
            assert.deepEqual(w.offers.at(-1), { microphones: [], speakers: [] });
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            fs.unlinkSync(path.join(process.env.HOME, "huge-devices"));
        }
    }
    await discoveryOverflow();

    async function cacheBound(Implementation = Audio) {
        fs.writeFileSync(path.join(process.env.HOME, "extra-properties"), "");
        const w = setup(Implementation);
        try {
            await w.audio.discover();
            assert.ok(w.audio.nodes.size > 0, "the monitor retained real offer nodes");
            for (const node of w.audio.nodes.values())
                assert.ok(Buffer.byteLength(JSON.stringify(node)) <= 1024, "arbitrary properties cannot grow the node cache");
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            fs.unlinkSync(path.join(process.env.HOME, "extra-properties"));
        }
    }
    await cacheBound();

    function monitorCalls() {
        return fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").trim().split("\n")
            .map(JSON.parse).filter(row => row.command === "pw-dump" && row.argv.includes("--monitor")).length;
    }
    async function discoveryRecovery(Implementation = Audio, trigger = "monitor-exits") {
        const w = setup(Implementation);
        const marker = path.join(process.env.HOME, trigger);
        try {
            await w.audio.discover();
            const calls = monitorCalls();
            fs.writeFileSync(marker, "");
            await until(() => w.faults.length > 0 && w.offers.some(value => value.microphones.length === 0),
                "unexpected monitor failure removes untrusted offers");
            await until(() => w.offers.at(-1).microphones.length === 1, "discovery restores offers after teardown");
            await w.audio.discover();
            assert.equal(monitorCalls(), calls + 1, "one replacement monitor");
            assert.equal(w.audio.discovery.kind, "monitoring");
            assert.equal(w.faults.some(value => value.startsWith(trigger === "monitor-exits"
                ? "discovery-exit" : "discovery-framing")), true);
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            fs.rmSync(marker, { force: true });
        }
    }
    for (const trigger of ["monitor-exits", "monitor-malformed"]) await discoveryRecovery(Audio, trigger);

    async function discoveryBound(Implementation = Audio) {
        const w = setup(Implementation);
        const marker = path.join(process.env.HOME, "monitor-crashes");
        try {
            await w.audio.discover();
            const calls = monitorCalls();
            fs.writeFileSync(marker, "");
            await until(() => w.faults.some(value => value.startsWith("discovery-recovery-exhausted:")),
                "automatic monitor recovery stops at its lifetime bound");
            assert.equal(monitorCalls(), calls + 3);
            assert.equal(w.audio.discovery.kind, "failed");
            await assert.rejects(w.audio.discover(), /discovery-recovery-exhausted:/);
            assert.deepEqual(w.offers.at(-1), { microphones: [], speakers: [] });
            assert.equal(w.audio.children.size, 0);
        } finally {
            w.runner.close();
            await w.audio.close("test-end");
            fs.rmSync(marker, { force: true });
        }
    }
    await discoveryBound();

    async function discoveryClose(Implementation = Audio) {
        const timers = new Map();
        const clock = { now: () => 0, set: (fn, ms) => { const timer = {}; timers.set(timer, { fn, ms }); return timer; },
            clear: timer => timers.delete(timer) };
        const w = setup(Implementation, null, null, clock);
        const marker = path.join(process.env.HOME, "monitor-exits");
        try {
            await w.audio.discover();
            const calls = monitorCalls();
            fs.writeFileSync(marker, "");
            await until(() => w.audio.discovery.kind === "waiting", "monitor recovery timer is armed");
            assert.equal(timers.size, 1);
            const scheduled = [...timers.values()][0];
            w.runner.close();
            await w.audio.close("lease");
            assert.equal(timers.size, 0, "close cancels the reconnect timer");
            scheduled.fn();
            assert.equal(monitorCalls(), calls);
            assert.equal(w.audio.children.size, 0);
        } finally {
            await w.audio.close("test-end");
            fs.rmSync(marker, { force: true });
        }
    }
    await discoveryClose();

    // A failed child start or one-shot read stops only its own child: the
    // monitor keeps the list and keeps reporting. A row's fail returns the
    // reason its caller reports. A start fails with no setpriv on the child's
    // PATH, where Node looks a command up:
    // https://nodejs.org/api/child_process.html#child_processspawncommand-args-options
    const reported = w => until(() => w.published.some(fault => fault.kind === "error"), "the failure is published")
        .then(() => w.published.find(fault => fault.kind === "error").reason);
    const read = w => w.audio.refreshDevices().then(() => "read", error => error.message);
    const talk = w => { w.dispatch("talk-down"); return reported(w); };
    const oneShotRows = [
        { name: "read-overflow", markers: ["huge-read"], fail: read, reason: "discovery-overflow" },
        { name: "read-start", start: "fails", fail: read, reason: "audio-child: spawn-ENOENT" },
        { name: "exit-read", markers: ["huge-read", "capture-exits"], fail: talk, reason: "device-probe: discovery-overflow" },
        { name: "capture-start", start: "fails", fail: talk, reason: "audio-start: audio-child: spawn-ENOENT" },
        { name: "playback-start", start: "fails", sounds: true, fail: talk, reason: "audio-child: spawn-ENOENT" }
    ];
    async function oneShotFailure(Implementation = Audio, rows = oneShotRows) {
        for (const row of rows) {
            const w = setup(Implementation);
            const markers = [...(row.markers || []), "remove-device"].map(name => path.join(process.env.HOME, name));
            const PATH = w.audio.environment.PATH;
            try {
                if (row.sounds) w.dispatch("snapshot", { locked: false, engine: "chained", configured: true,
                    settings: { microphone: "", speaker: "", sounds: true } });
                await w.audio.discover();
                const calls = monitorCalls(), offered = w.offers.length;
                for (const marker of markers.slice(0, -1)) fs.writeFileSync(marker, "");
                if (row.start === "fails") w.audio.environment.PATH = path.join(process.env.HOME, "no-commands");
                assert.equal(await row.fail(w), row.reason, row.name);
                w.audio.environment.PATH = PATH;
                assert.deepEqual(w.audio.devices.microphones.map(item => item.value), ["fixture.mic"],
                    row.name + " keeps the monitor's list");
                fs.writeFileSync(markers.at(-1), "");
                await until(() => w.offers.at(-1).microphones.length === 0, row.name + ": the monitor still reports");
                // A retired monitor offers an empty list; the monitor's
                // removal keeps the speaker.
                assert.ok(w.offers.slice(offered).every(offer => offer.speakers.length === 1),
                    row.name + " never empties the list");
                assert.equal(monitorCalls(), calls, row.name + " keeps the first monitor");
            } finally {
                w.audio.environment.PATH = PATH;
                w.runner.close();
                await w.audio.close("test-end");
                for (const marker of markers) fs.rmSync(marker, { force: true });
            }
        }
    }
    await oneShotFailure();

    // A monitor delta during a full read: what the delta named keeps the
    // monitor's state, and the read stands for the rest. The fixture's
    // monitor prints DELTA before the read prints. A row's drive returns what
    // its caller sees: the list and default a read leaves, or the reason a
    // capture exit reports.
    const mic = (id, name) => ({ id, type: "PipeWire:Interface:Node",
        info: { props: { "media.class": "Audio/Source", "node.name": name } } });
    const held = w => w.audio.refreshDevices()
        .then(() => [w.audio.devices.microphones.map(item => item.value), w.audio.defaults.microphones]);
    const exits = async w => {
        await capture(w);
        fs.writeFileSync(path.join(process.env.HOME, "capture-ends"), "");
        await until(() => w.published.length !== 0, "the exit is published");
        return w.published[0];
    };
    const overlapRows = [
        { name: "recreated", markers: ["no-devices"], delta: [{ id: 91, info: null }, mic(92, "fixture.mic")],
            drive: held, seen: [["fixture.mic"], null] },
        { name: "default-moved", markers: [], delta: [mic(93, "fixture.usb"), ...store([{ subject: 0,
            key: "default.audio.source", type: "Spa:String:JSON", value: { name: "fixture.usb" } }])],
            drive: held, seen: [["fixture.mic", "fixture.usb"], "fixture.usb"] },
        // The exiting pw-record's own stream node goes before the monitor
        // reports the microphone's removal, which the read already shows.
        { name: "recorder-exit", markers: ["no-devices"], delta: [{ id: 77, info: null }], drive: exits,
            seen: { kind: "error", reason: 'device-lost target="fixture.mic" from=default microphones=0[]', category: "other" } }
    ];
    async function readOverlap(Implementation = Audio, rows = overlapRows) {
        for (const row of rows) {
            const w = setup(Implementation);
            const markers = [...row.markers, "read-delta", "capture-ends"].map(name => path.join(process.env.HOME, name));
            try {
                await w.audio.discover();
                for (const marker of markers.slice(0, -2)) fs.writeFileSync(marker, "");
                fs.writeFileSync(markers.at(-2), JSON.stringify(row.delta));
                assert.deepEqual(await row.drive(w), row.seen, row.name);
            } finally {
                w.runner.close();
                await w.audio.close("test-end");
                for (const marker of [...markers, path.join(process.env.HOME, "monitor-delta")])
                    fs.rmSync(marker, { force: true });
            }
        }
    }
    await readOverlap();

    const lost = setup();
    try {
        await capture(lost);
        fs.writeFileSync(path.join(process.env.HOME, "remove-device"), "");
        await until(() => lost.runner.state.fault.kind === "error" && lost.runner.state.capture.kind === "closed",
            "discovery removal closes capture without reopening an absent device");
        assert.deepEqual(lost.published.map(fault => fault.reason),
            ['device-lost target="fixture.mic" from=default microphones=0[]']);
        assert.equal(lost.runner.state.conversation.kind, "ended");
        assert.deepEqual(lost.offers.at(-1).microphones, []);
        assert.equal(unlocked(), true);
    } finally { lost.runner.close(); await lost.audio.close("test-end"); }

    await echoRoutes();
    await heldDuplex();
    await echoRefusals();
    await questionEcho();
    const source = fs.readFileSync(file, "utf8");
    async function control(name, needle, replacement, check) {
        assert.equal(source.split(needle).length - 1, 1, name + " match");
        const folder = path.join(process.env.JARVIS_TEST_ROOT, name);
        copyBackend(folder);
        const changed = source.replace(needle, replacement);
        assert.notEqual(changed, source);
        fs.writeFileSync(path.join(folder, "Audio.js"), changed);
        await assert.rejects(() => check(require(path.join(folder, "Audio.js")).Audio), assert.AssertionError);
        controls++;
    }
    await control("cloud-level-gate", 'gate: this.state.engine.kind === "duplex" ?',
        'gate: false ?', cloudInput);
    await control("overlap-echo", "if (reference) {", "if (false) {", overlapSpeech);
    await control("question-echo", "overlapLevel(frame, hold.reference).level", "CLOUD_SPEECH_PEAK", questionEcho);
    await control("echo-physical-links", 'return input && reference;',
        'return true;', echoRoutes);
    await control("echo-semantic-selection", 'if (settings?.microphone !== state.settings.microphone || settings?.speaker !== state.settings.speaker)',
        'if (settings !== state.settings)', echoRoutes);
    // Today's defect: a fixed level reads the whole room as speech.
    await control("cloud-room-floor", "const speech = Math.max(CLOUD_SPEECH_PEAK, floor * CLOUD_SPEECH_RATIO);",
        "const speech = CLOUD_SPEECH_PEAK;", noisyInput);
    const openingFrame = "for (const saved of opening) {\n"
        + "                if (this.capture !== capture) return false;\n"
        + "                ready = this.cloudFrame(capture, feed, saved.pcm, saved.level, floor, saved.origin) && ready;";
    await control("opening-speech", openingFrame, openingFrame.replace("floor, saved.origin", "saved.level, saved.origin"), openingSpeech);
    await control("buffered-origin", openingFrame, openingFrame.replace("saved.origin", "null"), openingOrigin);
    await control("unreachable-floor", "gate.active || speech > 32768", "gate.active", unbrokenInput);
    await control("unbroken-report", "gate.open >= CLOUD_UNBROKEN_FRAMES", "false", unbrokenInput);
    await control("unbroken-held", ' && e.mode === "conversation"', "", unbrokenInput);
    await control("silent-hint", "capture.frames >= SILENT_FRAMES", "false", cloudInput);
    await control("native-close-result", "speech: capture.gate.committed", "speech: false", cloudInput);
    await control("desktop-default", 'if (!before.unsettled.includes(group)) return before[group];',
        'if (!before.unsettled.includes(group)) return this.devices[group][0] && this.devices[group][0].value;', desktopDefaults);
    // The base rule: an empty delta read as a cleared store.
    await control("empty-delta", "const prior = node.id === this.defaults.id ? this.defaults : noDefaults(node.id);",
        "const prior = node.id === this.defaults.id && node.metadata.length !== 0 ? this.defaults : noDefaults(node.id);", emptyDelta);
    await control("unsettled-default", '["microphones", "speakers"].filter(group => !(group in named))', "[]", defaultRemoval);
    await control("read-order", "if (this.defaults !== before) return", "if (false) return", defaultRemoval);
    await control("first-playback-discovery", 'await this.discover();\n            if (this.playback !== playback) return;',
        'if (this.playback !== playback) return;', firstPlayback);
    await control("early-capture-ack", "return this.release;", "return Promise.resolve();", async impl => {
        let released;
        const sink = new Writable({ write(frame, encoding, done) { done(); },
            destroy(error, done) { released = () => done(error); } });
        const w = setup(impl, sink);
        try {
            await capture(w);
            w.release();
            await until(() => released !== undefined, "feed close requested");
            await new Promise(resolve => setImmediate(resolve));
            assert.equal(w.runner.state.capture.kind, "closing", "capture acknowledgement waits for feed and process exits");
        } finally {
            if (released) released();
            w.runner.close();
            await w.audio.close("test-end");
        }
    });
    await control("level-rate", "at - this.lastLevel >= 1000 / 30", "at - this.lastLevel >= 0", async impl => {
        const w = setup(impl);
        try {
            await capture(w);
            await until(() => w.levels.length >= 3, "mutant levels");
            assert.ok(w.levels[1].at - w.levels[0].at >= 1000 / 30);
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    });
    await control("env-scrub", "this.environment = {};", "this.environment = { ...environment };", async impl => {
        const w = setup(impl);
        try {
            await capture(w);
            const lines = fs.readFileSync(path.join(process.env.HOME, "audio-argv"), "utf8").trim().split("\n").map(JSON.parse);
            assert.equal(lines.at(-1).env.OPENAI_API_KEY, undefined);
        } finally { w.runner.close(); await w.audio.close("test-end"); }
    });
    await control("capture-bound", "pcm.length > BUFFER_BYTES || feed.writableLength + pcm.length > BUFFER_BYTES",
        "false && (pcm.length > BUFFER_BYTES || feed.writableLength + pcm.length > BUFFER_BYTES)", overflow);
    await control("discovery-bound", "const DISCOVERY_BYTES = 1024 * 1024;",
        "const DISCOVERY_BYTES = 2 * 1024 * 1024;", discoveryOverflow);
    await control("playback-release", 'if (this.playbackFeed !== null)',
        'if (false && this.playbackFeed !== null)', playback);
    await control("playback-level", 'this.reportLevel(playback.e.gen, "playback", pcm);',
        'if (false) this.reportLevel(playback.e.gen, "playback", pcm);', playback);
    await control("voice-mute-silence", 'const out = spoken && this.state.voiceMute.kind === "on" ? Buffer.alloc(bytes) : pcm;',
        'const out = pcm;', voiceMute);
    await control("voice-mute-spoken", "const out = spoken && this.state.voiceMute.kind",
        "const out = this.state.voiceMute.kind", voiceMute);
    await control("voice-mute-level", 'this.reportLevel(playback.e.gen, "playback", pcm);',
        'this.reportLevel(playback.e.gen, "playback", out);', voiceMute);
    await control("node-cache-bound", 'this.nodes.set(node.id, { group, label: label.slice(0, 60), value });',
        'this.nodes.set(node.id, { ...props, group, label: label.slice(0, 60), value });', cacheBound);
    await control("closed-owner", 'this.lifetime.kind === "closed" || kind !== "discovery"',
        'false || kind !== "discovery"', async impl => {
        const w = setup(impl);
        w.runner.close();
        await w.audio.close("lease");
        try { await assert.rejects(w.audio.spawn("discovery", "pw-dump"), { message: "audio-start-refused" }); }
        finally { await w.audio.close("test-end"); }
    });
    await control("startup-provider", 'if (this.capture === capture) this.failCapture("provider-disconnected", error.message);',
        'if (false && this.capture === capture) this.failCapture("provider-disconnected", error.message);', startupFailure);
    await control("retired-provider", 'if (this.capture === capture) this.failCapture("provider-disconnected", error.message);',
        'if (true || this.capture === capture) this.failCapture("provider-disconnected", error.message);', retiredSink);
    await control("player-exit", 'this.failPlayback("playback-exit-" + (owner.exit.signal || owner.exit.code));',
        'if (false) this.failPlayback("playback-exit-" + (owner.exit.signal || owner.exit.code));', playbackExit);
    await control("device-fallback", '"node.dont-fallback": true', '"node.dont-fallback": false', playback);
    await control("device-reconnect", '"node.dont-reconnect": true', '"node.dont-reconnect": false', playback);
    await control("half-capture-release", 'this.teardown("capture-close", ["capture"])',
        '(false ? this.teardown("capture-close", ["capture"]) : Promise.resolve())', halfDuplex);
    await control("discovery-retired", 'this.discovery = waiting;',
        'if (false) this.discovery = waiting;', discoveryRecovery);
    await control("discovery-recovery-bound", "if (discovery.retries === 3)", "if (discovery.retries === 4)", discoveryBound);
    await control("discovery-close", 'if (this.discovery.kind === "waiting") this.clock.clear(this.discovery.timer);',
        'if (false && this.discovery.kind === "waiting") this.clock.clear(this.discovery.timer);', discoveryClose);
    await control("closed-discovery", 'if (this.lifetime.kind === "closed") return Promise.reject(new Error("audio-start-refused"));',
        'if (false) return Promise.reject(new Error("audio-start-refused"));', async impl => {
            const w = setup(impl);
            try {
                await w.audio.discover();
                w.runner.close();
                await w.audio.close("lease");
                await assert.rejects(w.audio.discover(), { message: "audio-start-refused" });
            } finally { await w.audio.close("test-end"); }
        });
    await control("one-shot-stop", "void this.stop(owner);",
        'void this.teardown("discovery-overflow", ["discovery"]);', impl => oneShotFailure(impl, oneShotRows.slice(0, 1)));
    await control("start-stop", "catch (error) { await this.stop(owner); throw error; }",
        'catch (error) { await this.teardown("start-failed", [kind]); throw error; }',
        impl => oneShotFailure(impl, oneShotRows.slice(1, 2)));
    await control("exit-read-list", 'this.fault("device-probe: " + error.message);',
        'this.nodes.clear(); this.devices = { microphones: [], speakers: [] }; this.fault("device-probe: " + error.message);',
        impl => oneShotFailure(impl, oneShotRows.slice(2, 3)));
    await control("overlap-nodes", "for (const id of overlap.ids)", "for (const id of [])",
        impl => readOverlap(impl, overlapRows.slice(0, 1)));
    await control("overlap-defaults", "if (overlap.defaults) this.defaults = held.defaults;",
        "if (false) this.defaults = held.defaults;", impl => readOverlap(impl, overlapRows.slice(1, 2)));
    await control("default-offer", "if (read.microphones !== before.microphones) this.offers(this.devices);",
        "if (false) this.offers(this.devices);", defaultRemoval);
    await control("empty-read", 'text.trim() === "" ? [] : JSON.parse(text)', "JSON.parse(text)", defaultRemoval);
    if (missing.length !== 0) {
        console.error("test-jarvis-audio: not-verified missing=" + missing.join(","));
        process.exitCode = 77;
        return;
    }
    console.log("test-jarvis-audio: ok triggers=5 controls=" + controls);
}

if (process.argv[2] !== "--inside") hungWorld();
world(inside).catch(error => { console.error(error); process.exitCode = 1; });
