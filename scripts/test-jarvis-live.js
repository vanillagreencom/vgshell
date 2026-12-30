#!/usr/bin/env node
// The duplex engines, Realtime and Gemini Live, against hand-made sessions:
// scripts written from each provider's documented message shapes and pinned
// to a schema excerpt, which a loopback WebSocket server replays inside the
// J09 world, through the real Session reducer and runner. The session rules
// both adapters keep run once for each (SHARED); each adapter's message rules
// have rows of their own. Every Realtime control whose text Gemini Live
// copies runs against that copy too. In-memory capture and playback ports
// follow Audio's sink and source contract. A manual clock drives input
// progress and reply ends.
// Excerpts and scripts: scripts/fixtures/jarvis-live/. The key is the
// keys-world stand-in's fixture value; no network or account.
"use strict";
const CLOCK_ITEM = /\[clock\] It is [^\n]* on this computer\.\n\n/;
const { assert, fs, path, tree, world, mutant } = require("./fixtures/jarvis/policy.js");
const { standins } = require("./fixtures/jarvis/keys-world.js");
const Ws = require("./fixtures/jarvis/websocket.js");
const Check = require("./fixtures/schema-check.js");
const excerpt = require("./fixtures/jarvis-live/realtime.schema.json");
const fixtures = require("./fixtures/jarvis-live/realtime-scripts.json");
const geminiExcerpt = require("./fixtures/jarvis-live/gemini-live.schema.json");
const geminiFixtures = require("./fixtures/jarvis-live/gemini-live-scripts.json");
const { load } = require("../bin/lib/qml-library.js");
const http = require("node:http");
const cp = require("node:child_process");
const { once } = require("node:events");
const BrainFixture = require("./fixtures/jarvis/engine.js");
const { standins: audioStandins } = require("./fixtures/jarvis/audio.js");
const backend = path.join(tree, "shell/plugins/vgs.jarvis/backend");
const file = path.join(backend, "Realtime.js");
const Protocol = load(path.join(tree, "shell/plugins/vgs.jarvis/JarvisProtocol.js"));
const KEY = "test-key-must-stay-private";
const PRIVATE = "fixture-private-provider-text";
// The provider rows pin the models; this suite reads them there and names them nowhere.
const MODEL = new URL(require(path.join(backend, "Providers.js")).select("openai-realtime").base).searchParams.get("model");
const GEMINI_ROW = require(path.join(backend, "Providers.js")).select("gemini-live");
const GEMINI_PATH = new URL(GEMINI_ROW.base).pathname;
// The engine's bounds, in the units it reads.
const BACKLOG = 256 * 1024;
const FRAME = 1024 * 1024;
const OPENING = 24000 * 2 * 20;
const TURN = 65536;
// RESPONSE_WAIT_MS: how long a connection a session left waits for the usage it owes.
const RESPONSE_WAIT = 30000;
// Hold the recorder long enough for each fixture's input operation.
const TAP = 600;
const { PCM_RATE } = require(path.join(backend, "Audio.js"));
const APPEND = "input_audio_buffer.append";
const SPEAK = "response.create";
// The sentence the rig, standing in for the engine, hands a preview session.
const PREVIEW_LINE = "A fixture preview sentence.";
const CLIENT = { "session.update": "SessionUpdateEvent", [APPEND]: "InputAudioBufferAppendEvent", [SPEAK]: "ResponseCreateEvent",
    "input_audio_buffer.commit": "InputAudioBufferCommitEvent", "input_audio_buffer.clear": "InputAudioBufferClearEvent" };
const SERVER = { "session.created": "SessionCreatedEvent", "session.updated": "SessionUpdatedEvent",
    "input_audio_buffer.speech_started": "InputAudioBufferSpeechStartedEvent",
    "input_audio_buffer.speech_stopped": "InputAudioBufferSpeechStoppedEvent",
    "input_audio_buffer.committed": "InputAudioBufferCommittedEvent",
    "input_audio_buffer.cleared": "InputAudioBufferClearedEvent",
    "conversation.item.input_audio_transcription.delta": "ConversationItemInputAudioTranscriptionDeltaEvent",
    "conversation.item.input_audio_transcription.completed": "ConversationItemInputAudioTranscriptionCompletedEvent",
    "conversation.item.input_audio_transcription.failed": "ConversationItemInputAudioTranscriptionFailedEvent",
    "response.created": "ResponseCreatedEvent", "response.done": "ResponseDoneEvent",
    "response.output_audio.delta": "ResponseAudioDeltaEvent",
    "response.output_audio_transcript.delta": "ResponseAudioTranscriptDeltaEvent",
    "response.function_call_arguments.done": "ResponseFunctionCallArgumentsDoneEvent", error: "RealtimeErrorEvent",
    // Documented events the session causes and the engine does not read: the unread script.
    "conversation.created": "ConversationCreatedEvent", "conversation.item.created": "ConversationItemCreatedEvent",
    "conversation.item.added": "ConversationItemAdded", "conversation.item.done": "ConversationItemDone",
    "response.output_item.added": "ResponseOutputItemAddedEvent", "response.output_item.done": "ResponseOutputItemDoneEvent",
    "response.content_part.added": "ResponseContentPartAddedEvent", "response.content_part.done": "ResponseContentPartDoneEvent",
    "response.output_audio.done": "ResponseAudioDoneEvent",
    "response.output_audio_transcript.done": "ResponseAudioTranscriptDoneEvent", "rate_limits.updated": "RateLimitsUpdatedEvent" };
function pinned(name, value, label, schema = excerpt) {
    assert.equal(typeof name, "string", label + " names a pinned event: " + JSON.stringify(value).slice(0, 80));
    assert.deepEqual(Check.errors(schema, name, value), [], label + " matches the pinned " + name);
}
for (const [name, events] of Object.entries(fixtures.scripts)) for (const event of events) pinned(SERVER[event.type], event, name);
const script = (name, index = 0) => structuredClone(fixtures.scripts[name].at(index));
// Off-schema frames a fault row needs, built from a pinned event.
const off = (name, change, index = 0) => JSON.stringify(change(script(name, index)));
// A Gemini Live message holds one kind beside optional usageMetadata and voiceActivity.
const GEMINI_BESIDE = ["usageMetadata", "voiceActivity"];
const geminiKind = value => Object.keys(value).find(key => !GEMINI_BESIDE.includes(key)) ?? Object.keys(value)[0];
const GEMINI_CLIENT = { setup: "SetupMessage", realtimeInput: "RealtimeInputMessage", clientContent: "ClientContentMessage" };
const GEMINI_SERVER = { setupComplete: "SetupCompleteMessage", serverContent: "ServerContentMessage", usageMetadata: "UsageMetadataMessage",
    voiceActivity: "VoiceActivityMessage", goAway: "GoAwayMessage", sessionResumptionUpdate: "SessionResumptionUpdateMessage", toolCall: "ToolCallMessage",
    toolCallCancellation: "ToolCallCancellationMessage" };
for (const [name, events] of Object.entries(geminiFixtures.scripts))
    for (const event of events) pinned(GEMINI_SERVER[geminiKind(event)], event, name, geminiExcerpt);
const gscript = (name, index = 0) => structuredClone(geminiFixtures.scripts[name].at(index));
const goff = (name, change, index = 0) => JSON.stringify(change(gscript(name, index)));
// A spoken frame's words, after the voice's own guidance.
const quoted = text => JSON.parse(text.split("\n\n").at(-1));
// The two adapters, as the shared rig and the daemon rows drive them: the
// Voice provider setting, the provider row, the key's account provider,
// the adapter file, how a message names its kind, the frame that speaks
// words, the setup handshake, and the server's answer to each spoken frame
// for the daemon rows (conn.auto), with the PCM byte count a row queued in
// conn.voice, or none.
const REALTIME = { setting: "realtime", row: "openai-realtime", keyProvider: "openai", file: "Realtime.js", previewVoice: "cedar",
    scripts: fixtures.scripts, kind: value => value.type, SPEAK, APPEND, rate: 1,
    // The session is configured and waits; then the provider starts it.
    async start(conn) {
        conn.play("created");
        await conn.event("session.update");
    },
    go: conn => conn.play("updated"),
    sent: conn => Buffer.concat(conn.events.filter(event => event.type === APPEND).map(event => Buffer.from(event.audio, "base64"))),
    // Partial text of one user turn, and the turn's end with its whole text.
    part(conn, item, text) {
        const event = script("turn", 1);
        Object.assign(event, { item_id: item, delta: text });
        conn.send(event);
    },
    heard(conn, item, text) {
        const event = script("turn", -1);
        Object.assign(event, { item_id: item, transcript: text });
        conn.send(event);
    },
    // One spoken response: its start, a piece of its audio and of its
    // transcript, and its end, each by the response's identity.
    begin(conn, id = "resp_old") {
        const event = script("reply-old");
        event.response.id = id;
        conn.send(event);
    },
    chunk(conn, bytes, fill = 0, id = "resp_old") {
        conn.send({ ...script("reply-old", 1), response_id: id, delta: Buffer.alloc(bytes, fill).toString("base64") });
    },
    said(conn, text, id = "resp_old") { conn.send({ ...script("reply-old", -1), response_id: id, delta: text }); },
    end(conn, id = "resp_old") {
        const event = script("done-old");
        event.response.id = id;
        conn.send(event);
    },
    client: value => pinned(CLIENT[value.type], value, "client"), server: value => pinned(SERVER[value.type], value, "raw"),
    words: event => JSON.parse(event.response.input[0].content[0].text),
    async open(conn) {
        conn.play("created");
        const update = await conn.event("session.update");
        conn.play("updated");
        return update;
    },
    voice: update => update.session.audio.output.voice,
    noTools: update => Array.isArray(update.session.tools) && update.session.tools.length === 0,
    turn: (conn, text) => REALTIME.heard(conn, "item_" + text.length + "_" + conn.events.length, text),
    reply(conn) {
        const id = "resp_auto_" + conn.auto++;
        const created = script("reply-old"), audio = script("reply-old", 1), done = script("done-old");
        created.response.id = done.response.id = id;
        conn.send(created);
        for (let left = conn.voice.shift() ?? conn.defaultVoiceBytes ?? 0; left > 0; left -= 65536)
            conn.send({ ...audio, response_id: id, delta: Buffer.alloc(Math.min(left, 65536), 0x11).toString("base64") });
        if (conn.caption) REALTIME.said(conn, conn.caption, id);
        conn.send(done);
    } };
const GEMINI = { setting: "gemini", row: "gemini-live", keyProvider: "gemini", file: "GeminiLive.js", previewVoice: "Puck",
    scripts: geminiFixtures.scripts, kind: geminiKind, SPEAK: "clientContent", APPEND: "realtimeInput", rate: 2 / 3,
    start: conn => conn.event("setup"),
    go: conn => conn.play("setup-complete"),
    sent: conn => Buffer.concat(conn.events.filter(event => geminiKind(event) === "realtimeInput")
        .filter(event => event.realtimeInput.audio !== undefined).map(event => Buffer.from(event.realtimeInput.audio.data, "base64"))),
    // The Live API sends a user turn's words in pieces, and a turn ends at
    // the voice's own turnComplete, here a silent one after its finished
    // transcription. heard sends the words part has not.
    part(conn, item, text) {
        conn.parts[item] = (conn.parts[item] ?? "") + text;
        conn.send({ serverContent: { inputTranscription: { text } } });
    },
    heard(conn, item, text) {
        const sent = conn.parts[item] ?? "";
        const rest = text.startsWith(sent) ? text.slice(sent.length) : text;
        delete conn.parts[item];
        if (rest !== "") conn.send({ serverContent: { inputTranscription: { text: rest } } });
        conn.send({ serverContent: { inputTranscription: { finished: true } } });
        conn.send({ serverContent: { turnComplete: true } });
    },
    // The provider names no model turn: order is the identity, so the
    // identities the Realtime rows give are not sent.
    begin() {},
    chunk(conn, bytes, fill = 0) {
        const event = gscript("reply-old");
        event.serverContent.modelTurn.parts[0].inlineData.data = Buffer.alloc(bytes, fill).toString("base64");
        conn.send(event);
    },
    said: (conn, text) => conn.send({ serverContent: { outputTranscription: { text } } }),
    end: conn => conn.play("done-old"),
    client: value => pinned(GEMINI_CLIENT[geminiKind(value)], value, "client", geminiExcerpt),
    server: value => pinned(GEMINI_SERVER[geminiKind(value)], value, "raw", geminiExcerpt),
    words: event => quoted(event.clientContent.turns[0].parts[0].text),
    async open(conn) {
        const setup = await conn.event("setup");
        conn.play("setup-complete");
        return setup;
    },
    voice: setup => setup.setup.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName,
    noTools: setup => !Object.hasOwn(setup.setup, "tools"),
    turn: (conn, text) => GEMINI.heard(conn, "turn", text),
    reply(conn) {
        conn.auto++;
        const audio = gscript("reply-old");
        for (let left = conn.voice.shift() ?? conn.defaultVoiceBytes ?? 0; left > 0; left -= 65536) {
            audio.serverContent.modelTurn.parts[0].inlineData.data = Buffer.alloc(Math.min(left, 65536), 0x11).toString("base64");
            conn.send(audio);
        }
        if (conn.caption) GEMINI.said(conn, conn.caption);
        for (const event of geminiFixtures.scripts["done-old"]) conn.send(structuredClone(event));
    } };
const turn = () => new Promise(resolve => setImmediate(resolve));
async function until(check, label, ms = 2000) {
    // Loopback delivery and stream events, not a latency measurement. Each
    // control's red result waits for this bound, so it stays short. A row
    // that waits on the daemon's real playback passes its own. A function
    // label reads the state the wait judged at its deadline.
    const deadline = Date.now() + ms;
    while (!check()) {
        if (Date.now() >= deadline) assert.ok(false, typeof label === "function" ? label() : label);
        await new Promise(resolve => setTimeout(resolve, 2));
    }
}
function manual(wallEpoch = 0) {
    let now = 0, next = 1;
    const timers = new Map();
    return { now: () => now, wallNow: () => wallEpoch + now,
        set(fn, ms) { timers.set(next, { at: now + Math.max(0, ms), fn }); return next++; },
        clear(id) { timers.delete(id); },
        advance(ms) {
            const end = now + ms;
            for (;;) {
                let due = null;
                for (const [id, timer] of timers) if (timer.at <= end && (due === null || timer.at < due[1].at)) due = [id, timer];
                if (due === null) break;
                timers.delete(due[0]);
                now = Math.max(now, due[1].at);
                due[1].fn();
            }
            now = end;
        },
        // A stalled event loop: time passes and no timer runs until the next advance.
        stall(ms) { now += ms; } };
}
// Yield between simulated seconds so actual loopback frames and stream events
// are read before the next injected deadline.
async function elapse(w, ms) {
    for (let left = ms; left > 0; left -= 1000) {
        w.clock.advance(Math.min(1000, left));
        await new Promise(resolve => setTimeout(resolve, 0));
    }
}
const bytes = (w, value) => w.played.reduce((sum, { chunk }) => sum + chunk.filter(byte => byte === value).length, 0);
// Byte comparison with a short message: a diff of large buffers stalls assert.
function same(event, expected, label) {
    const actual = Buffer.from(event.audio, "base64");
    assert.ok(actual.equals(expected), label + ": " + actual.length + " bytes");
}
// The words one spoken response carries, after the voice's own guidance.
const words = event => event.response !== undefined ? REALTIME.words(event) : GEMINI.words(event);

world(async () => {
    const childEnv = {};
    for (const name of ["PATH", "HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "XDG_RUNTIME_DIR"])
        childEnv[name] = process.env[name];
    const lookups = () => {
        const calls = path.join(process.env.XDG_STATE_HOME, "secret-calls");
        return fs.existsSync(calls) ? fs.readFileSync(calls, "utf8").trim().split("\n")
            .filter(line => JSON.parse(line).argv[0] === "lookup").length : 0;
    };
    function listen(redirectTo) {
        const conns = [], redirected = [];
        const instance = http.createServer((request, response) => { response.writeHead(404); response.end(); });
        instance.on("upgrade", (request, socket) => {
            const query = new URL(request.url, "http://rig").searchParams;
            // A handshake refused with this status and a body of provider text.
            if (query.get("refuse") !== null) {
                const body = JSON.stringify({ error: { message: PRIVATE } });
                socket.end("HTTP/1.1 " + query.get("refuse") + " Refused\r\nContent-Type: application/json\r\nContent-Length: "
                    + Buffer.byteLength(body) + "\r\nConnection: close\r\n\r\n" + body);
                return;
            }
            if (query.get("redirect") !== null) {
                redirected.push(query.get("rig"));
                socket.end("HTTP/1.1 307 Temporary Redirect\r\nLocation: " + redirectTo() + request.url + "\r\n\r\n");
                return;
            }
            // The adapter by its endpoint's path.
            const P = request.url.startsWith(GEMINI_PATH) ? GEMINI : REALTIME;
            // The rows written for both adapters name the spoken frame and the
            // audio frame by Realtime's types; each stands for this adapter's.
            const kindOf = type => type === SPEAK ? P.SPEAK : type === APPEND ? P.APPEND : type;
            const conn = { url: request.url, rig: query.get("rig"), protocol: P, taken: false, auto: 0, voice: [],
                headers: request.headers, events: [], cursor: 0, socket, ended: false, parts: {}, pings: 0, pongs: [],
                owner: null, inputSequence: Promise.resolve(), mapped: new Set(), claimed: 0, inputOpen: false, opened: currentCase,
                play(name) { for (const event of P.scripts[name]) this.send(structuredClone(event)); },
                // Parser/reply rows produce actual input first, and their item's
                // text follows its commit acknowledgement. Realtime can send an
                // item's partial text before that acknowledgement: the native
                // outcome rows and the early-text row order their own frames
                // with nativeSend.
                send(event) {
                    P.server(event);
                    this.inputSequence = this.inputSequence.then(async () => {
                        const transcription = event.serverContent?.inputTranscription;
                        const input = P === REALTIME && ["input_audio_buffer.committed", "conversation.item.input_audio_transcription.delta",
                            "conversation.item.input_audio_transcription.completed"].includes(event.type);
                        if (input || transcription !== undefined) {
                            if (P === REALTIME ? !this.mapped.has(event.item_id) : !this.inputOpen) {
                                const commit = value => P === REALTIME
                                    ? value.type === "input_audio_buffer.commit" : value.realtimeInput?.audioStreamEnd === true;
                                const commits = () => this.events.filter(commit).length;
                                // The input this wait judges, the events since the last native end in
                                // order: each run of audio as append:<bytes>, each Realtime clear as clear.
                                const pending = () => {
                                    const runs = [];
                                    for (const value of this.events.slice(this.events.findLastIndex(commit) + 1)) {
                                        const bytes = P.sent({ events: [value] }).length;
                                        if (bytes > 0 && typeof runs.at(-1) === "number") runs[runs.length - 1] += bytes;
                                        else if (bytes > 0) runs.push(bytes);
                                        else if (value.type === "input_audio_buffer.clear") runs.push("clear");
                                    }
                                    return runs.map(run => run === "clear" ? run : "append:" + run).join(",") || "none";
                                };
                                if (commits() <= this.claimed && this.owner !== null) {
                                    const sink = this.owner.sink ?? this.owner.engine.captureSink({ op: ++conversations });
                                    if (sink === null) {
                                        assert.ok(this.owner.state.fault.kind === "error" || this.owner.state.conversation.kind === "ended");
                                        return;
                                    }
                                    sink.write(Buffer.alloc(4800, 5));
                                    sink.endInput();
                                    if (sink !== this.owner.sink) sink.destroy();
                                }
                                await until(() => {
                                    if (commits() > this.claimed || this.ended) return true;
                                    this.owner?.clock.advance(100);
                                    return false;
                                }, () => "input has a native commit: case=" + this.opened + " running=" + currentCase + " adapter=" + P.setting
                                    + " connection=" + (this.rig === null ? "daemon" : "rig") + " commits=" + commits() + " claimed=" + this.claimed
                                    + " input=" + pending());
                                if (this.ended) return;
                                this.claimed++;
                                if (P === REALTIME) {
                                    this.mapped.add(event.item_id);
                                    this.nativeSend({ ...script("turn"), item_id: event.item_id });
                                } else this.inputOpen = true;
                            }
                            if (transcription?.finished === true) this.inputOpen = false;
                        }
                        if (event.type !== "input_audio_buffer.committed") this.nativeSend(event);
                    });
                },
                nativeSend(event) { P.server(event); this.raw(JSON.stringify(event)); },
                raw(data, opcode = 1) { socket.write(Ws.frame(opcode, data)); },
                count: type => conn.events.filter(event => P.kind(event) === kindOf(type)).length,
                async event(type) {
                    const kind = kindOf(type);
                    await until(() => conn.events.slice(conn.cursor).some(event => P.kind(event) === kind), "client sends " + kind);
                    const index = conn.events.findIndex((event, at) => at >= conn.cursor && P.kind(event) === kind);
                    conn.cursor = index + 1;
                    return conn.events[index];
                },
                // A barrier: the client answers a ping once it has read every
                // text frame before it, since its WebSocket hands each text
                // message over as the frame is parsed, before the next frame.
                async sync() {
                    await conn.inputSequence;
                    const id = String(++conn.pings);
                    socket.write(Ws.frame(9, id));
                    await until(() => conn.pongs.includes(id) || conn.ended, "the engine reads every message before ping " + id);
                } };
            conns.push(conn);
            Ws.accept(request, socket);
            socket.on("data", Ws.decoder(({ opcode, payload }) => {
                if (opcode === 8) { socket.end(Ws.frame(8, payload)); return; }
                if (opcode === 10) { conn.pongs.push(payload.toString()); return; }
                assert.equal(opcode, 1, "client events are text frames");
                const value = JSON.parse(payload.toString());
                P.client(value);
                conn.events.push(value);
                // The daemon rows answer each spoken frame at once.
                if (conn.auto > 0 && P.kind(value) === P.SPEAK) P.reply(conn);
            }));
            socket.on("close", () => { conn.ended = true; });
            // A fixture socket reset after the engine closes is not evidence.
            socket.on("error", () => {});
        });
        return new Promise((resolve, reject) => {
            instance.once("error", reject);
            instance.listen(0, "127.0.0.1", () => resolve({ instance, conns, redirected,
                origin: "http://127.0.0.1:" + instance.address().port,
                // A rig's own connection: a red control's late one never stands in.
                async accept(w) {
                    const next = () => conns.find(conn => conn.rig === String(w.id) && !conn.taken);
                    await until(() => next() !== undefined, "the engine connects");
                    const conn = next();
                    conn.taken = true;
                    conn.owner = w;
                    return conn;
                } }));
        });
    }
    const other = await listen();
    const main = await listen(() => other.origin.replace("http:", "ws:"));
    const nets = [];
    let conversations = 0;
    // The case or control now running, as its log line names a control; a
    // connection keeps the one that opened it.
    let currentCase = "setup";

    // A disposable backend whose duplex provider rows point at the loopback server.
    function kitFrom(folder, edits = []) {
        const table = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "live-kit-"));
        for (const sibling of fs.readdirSync(folder).filter(name => name.endsWith(".js")))
            fs.copyFileSync(path.join(folder, sibling), path.join(table, sibling));
        fs.cpSync(path.join(backend, "skills"), path.join(table, "skills"), { recursive: true });
        for (const [name, needle, replacement] of [["Providers.js", "wss://api.openai.com/v1/realtime",
            main.origin.replace("http:", "ws:") + "/v1/realtime"], ["Providers.js", "wss://generativelanguage.googleapis.com/ws/",
            main.origin.replace("http:", "ws:") + "/ws/"], ...edits]) {
            const source = fs.readFileSync(path.join(table, name), "utf8");
            assert.equal(source.split(needle).length - 1, 1, name + " kit substitution");
            fs.writeFileSync(path.join(table, name), source.replace(needle, replacement));
        }
        const load = name => require(path.join(table, name));
        return { folder: table, Live: load("Realtime.js"), Gemini: load("GeminiLive.js"), Policy: load("Policy.js"), Net: load("net.js"), Providers: load("Providers.js"),
            Secrets: load("Secrets.js"), Runner: load("session-runner.js"), Guidance: load("Guidance.js"), Session: Protocol.Session };
    }

    // thinking keeps each brain turn open: its port never reports done. ack
    // speaks inside the delegation; ackLine distinguishes a fixed progress
    // line from a reply. protocol is the adapter: REALTIME or GEMINI.
    function rig(kit, { key = "own", holdToTalk = true, synchronousClose = false, redirect = false, refuse = null, thinking = false, voice, protocol = REALTIME,
        ack, ackLine = true, wallEpoch = 0, usage = () => {}, deferredWrites = false, answerAtStart = () => null, answerHeld = () => false } = {}) {
        const clock = manual(wallEpoch);
        const w = { id: ++conversations, kit, clock, played: [], flushes: 0, transcripts: [], captionOrigins: [], userOrigins: [], logs: [], collected: [], sink: null,
            source: null, spoken: [], handed: [], backlog: null, delegations: [], tools: 0, starts: 0, judged: [], approvals: [],
            stall: false, read: null, dues: [], inputResults: [], interrupted: [], renewals: [], captures: [], urls: [], speechOpens: [], protocol };
        const Adapter = protocol === GEMINI ? kit.Gemini : kit.Live;
        voice ??= Adapter.VOICES[0].value;
        const store = new kit.Secrets.Secrets(path.join(childEnv.XDG_STATE_HOME, "vgshell/jarvis"), childEnv);
        const reference = kit.Secrets.ownReference(protocol.keyProvider, "fixture", key === "elsewhere" ? other.origin : main.origin);
        const secrets = { lookup: value => { const secret = store.lookup(value); w.handed.push(secret); return secret; } };
        const recipients = kit.Policy.recipients({ conversation: "live-" + w.id, profile: "standard", cloudVision: "ask",
            brain: { kind: "local", provider: "fixture-brain", account: "" },
            speech: [{ kind: "network", provider: protocol.keyProvider, account: "fixture", origin: main.origin }] });
        w.net = kit.Net.create(recipients);
        nets.push(w.net);
        // The rig's query names its connection on the server. The send-backlog
        // bound reads the channel's unsent bytes; a staged w.backlog stands in
        // for the kernel's buffering, which differs by host.
        const net = { websocket(value, options) {
            w.urls.push(options.url);
            const rigged = options.url + (options.url.includes("?") ? "&" : "?") + "rig=" + w.id + (redirect ? "&redirect=1" : "")
                + (refuse === null ? "" : "&refuse=" + refuse);
            const channel = w.net.websocket(value, { ...options, url: rigged });
            if (channel.kind !== "channel") return channel;
            w.channelEvents = channel.events;
            let closing = false;
            return { kind: channel.kind, events: channel.events, send(frame, grants) {
                const answer = channel.send(frame, grants);
                if (deferredWrites) {
                    const bytes = Buffer.byteLength(frame.content);
                    w.backlog = (w.backlog ?? 0) + bytes;
                    queueMicrotask(() => { w.backlog -= bytes; });
                }
                return answer;
            }, close() {
                if (synchronousClose && !closing) {
                    closing = true;
                    channel.events.dispatchEvent(Object.assign(new Event("close"), { code: 1006, wasClean: false }));
                }
                channel.close();
            },
                get readyState() { return channel.readyState; },
                get bufferedAmount() { return w.backlog === null ? channel.bufferedAmount : w.backlog; } };
        } };
        const engine = Adapter.create({ provider: kit.Providers.select(protocol.row), clock,
            usage, answerAtStart, answerHeld,
            captionLimit: Protocol.TRANSCRIPT_CHARS, log: line => w.logs.push(line),
            conversation: e => ({ net, key: key === null ? null : { secrets, reference }, language: "", voice,
                preview: e.preview === true ? PREVIEW_LINE : null,
                transfer: (item, start) => { w.judged.push(item); return start(); }, grants: () => [] }) });
        w.engine = engine;
        const ports = kit.Runner.unavailable();
        let committedInput = false;
        ports.capture = {
            open: (e, done, failed) => {
                w.sink = engine.captureSink(e);
                if (w.sink === null) { failed("audio-start: speech-unavailable"); return; }
                // Audio accumulates every gate segment committed by this
                // recorder, including those already sent before key release.
                committedInput = false;
                const endInput = w.sink.endInput;
                w.sink.endInput = () => {
                    const queued = endInput();
                    committedInput ||= queued;
                    return queued;
                };
                w.captures.push(e.op);
                w.sink.on("error", () => failed("provider-disconnected"));
                done();
            },
            close: (e, done) => {
                const sink = w.sink;
                w.sink = null;
                if (sink === null) { done({ speech: false }); return; }
                sink.endInput();
                const speech = committedInput;
                sink.once("close", () => done({ speech }));
                sink.destroy();
            },
            collect: e => w.collected.push(e)
        };
        ports.playback = {
            start: (e, done, failed) => {
                if (w.deferPlayer) { w.deferredPlayer = true; return; }
                const handed = engine.playbackSource(e.source);
                if (handed === null) { failed("playback-source-unavailable"); return; }
                const source = handed.readable;
                w.spoken.push(handed.spoken);
                w.source = source;
                w.starts++;
                // Audio reads at its own pace: a stalled rig leaves the reply unread until w.read().
                w.read = () => source.on("data", chunk => w.played.push({ chunk, flush: w.flushes }));
                if (!w.stall) w.read();
                // The chained engine's playback port tells the adapter a reply played out.
                source.on("end", () => { if (w.source === source) { w.source = null; engine.played(e.source); done(); } });
            },
            flush: (e, done) => { w.flushes++; if (w.source !== null) w.source.destroy(); w.source = null; done(); }
        };
        // The daemon's wire mapping, judged by the shared protocol.
        ports.transcript = e => {
            Protocol.accept(JSON.stringify({ v: 1, type: "transcript", gen: e.gen, revision: "a".repeat(64),
                role: e.role, text: e.text, stage: e.stage, rev: e.rev, source: e.source, origin: e.origin }), "daemon");
            w.captionOrigins.push(e.origin);
            w.transcripts.push({ role: e.role, text: e.text, stage: e.stage, rev: e.rev });
            if (e.role === "user") w.userOrigins.push(e.origin);
        };
        ports.voiceMute = { store: () => {} };
        // Each due report the engine raises, read where the runner hears it.
        ports.speech = { ...engine.port, open: (e, events) => {
            w.speechOpens.push({ gen: e.gen, op: e.op });
            return engine.port.open(e, { ...events, due: (value, retired) => { w.dues.push(value); events.due(value, retired); },
                failed: reason => events.failed(reason, { kind: "none", category: "other" }),
                inputEnded: value => { w.inputResults.push(value); events.inputEnded(value); },
                interrupted: value => w.interrupted.push(value),
                renewal: () => w.renewals.push(Protocol.accept(JSON.stringify({
                    v: 1, type: "voice-renewal", gen: e.gen, revision: "a".repeat(64)
                }), "daemon")) });
        } };
        ports.brain = { ...ports.brain, send: (e, done) => {
            w.delegations.push(e);
            if (ack !== undefined) w.engine.commentary(e.delegation, kit.Policy.item(ack, ["speech"]), { line: ackLine });
            if (!thinking) done("brain-done");
        } };
        ports.approval = { ...ports.approval, show: () => {}, end: e => w.approvals.push(e.reason) };
        // The voice has no route to an action: any start here is a defect.
        ports.tools = { ...ports.tools, start: () => { w.tools++; } };
        w.runner = new kit.Runner.SessionRunner(kit.Session, ports, clock, (state, phase) => { w.state = state; w.phase = phase; });
        w.dispatch = (type, values = {}) => w.runner.dispatch({ type, ...values });
        w.dispatch("snapshot", { locked: false, engine: "duplex", configured: true, settings: { holdToTalk } });
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "gone" });
        return w;
    }
    // One finished user turn, and partial text of one, as the connection's adapter hears them.
    const heard = (conn, item, text) => conn.protocol.heard(conn, item, text);
    const part = (conn, item, text) => conn.protocol.part(conn, item, text);
    async function nativeEnd(conn) {
        const ended = event => conn.protocol === REALTIME ? event.type === "input_audio_buffer.commit"
            : event.realtimeInput?.audioStreamEnd !== undefined;
        const deadline = Date.now() + 2000;
        while (!conn.events.slice(conn.cursor).some(ended)) {
            assert.ok(Date.now() < deadline, "the native boundary drains after queued PCM");
            conn.owner?.clock.advance(100);
            await conn.sync();
            await turn();
        }
        if (conn.protocol === REALTIME) {
            assert.deepEqual(await conn.event("input_audio_buffer.commit"), { type: "input_audio_buffer.commit" });
        } else {
            let event;
            do { event = await conn.event("realtimeInput"); } while (event.realtimeInput.audio !== undefined);
            assert.deepEqual(event, { realtimeInput: { audioStreamEnd: true } });
        }
    }
    // The provider's explicit result for the native segment the row sent.
    // No result is fabricated from a caption or a local endInput answer.
    function nativeResult(conn, item, text) {
        if (conn.protocol === REALTIME) {
            conn.nativeSend({ ...script("turn"), item_id: item });
            conn.nativeSend({ ...script("input-empty"), item_id: item, transcript: text });
        } else {
            conn.nativeSend({ serverContent: { inputTranscription: { text, finished: true } } });
        }
    }
    // The newest delegation's words, as the engine's brain turn releases them.
    const say = (w, text) => w.engine.commentary(w.delegations.at(-1).delegation, w.kit.Policy.item(text, ["speech"]));
    // Talk opens the socket; the provider has not spoken yet.
    async function connecting(kit, options) {
        const w = rig(kit, options);
        w.dispatch("talk-down");
        return { w, conn: await main.accept(w) };
    }
    // The session is configured and waits for the provider to start it.
    async function starting(kit, options) {
        const { w, conn } = await connecting(kit, options);
        await conn.protocol.start(conn);
        return { w, conn };
    }
    // A held release ends microphone input with its native boundary and keeps
    // the conversation open. The bytes meet Realtime's minimum commit size.
    async function running(kit, options) {
        const { w, conn } = await starting(kit, options);
        w.clock.advance(TAP);
        conn.protocol.go(conn);
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.dispatch("talk-up");
        await nativeEnd(conn);
        await until(() => w.state.capture.kind === "closed", "release closes the recorder");
        return { w, conn };
    }
    // Audio's native level gate can end a turn while Talk still owns the
    // recorder. A second Talk press would discard that unfinished input.
    async function heldTurn(kit, options) {
        const { w, conn } = await starting(kit, options);
        w.clock.advance(TAP);
        conn.protocol.go(conn);
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        assert.equal(w.sink.endInput(), true);
        await nativeEnd(conn);
        nativeResult(conn, "held_input", "What time is it?");
        if (conn.protocol === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === 1, "the held turn arrives");
        assert.equal(w.state.capture.kind, "open");
        return { w, conn };
    }
    // Both fixtures advertise a deadline at clock 120000. Provider fields
    // supply that deadline; the application's lead policy chooses renewal.
    async function capReady(kit, P = REALTIME, expiryOn = "created", options = {}) {
        const { w, conn } = await connecting(kit, { ...options, protocol: P });
        if (P === REALTIME) {
            const advertised = name => {
                const event = script(name);
                if (event.session.expires_at !== undefined)
                    event.session.expires_at += Math.floor(w.clock.wallNow() / 1000);
                conn.send(event);
            };
            advertised(expiryOn === "created" ? "cap-created" : "created");
            await conn.event("session.update");
            advertised(expiryOn === "updated" ? "cap-updated" : "updated");
        } else {
            await conn.event("setup");
            conn.play("setup-complete");
            conn.play("cap-warning");
        }
        await conn.sync();
        w.clock.advance(TAP);
        return { w, conn };
    }
    function capIdentity(w) {
        return { gen: w.state.gen, history: JSON.parse(JSON.stringify(w.state.history)),
            speech: { gen: w.state.speech.gen, op: w.state.speech.op } };
    }
    function capContinues(w, identity) {
        assert.deepEqual(capIdentity(w), identity, "transport renewal keeps conversation, history and speech identities");
        assert.equal(w.state.conversation.kind, "active");
        assert.equal(w.state.fault.kind, "none");
        assert.equal(w.state.cue.kind, "none");
        assert.deepEqual(w.speechOpens, [identity.speech], "renewal creates no second Session speech-open effect");
        assert.ok(w.handed.every(secret => secret.every(byte => byte === 0)), "every transport key is zeroed");
    }
    async function capIdle(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w), sink = w.sink, oldEvents = w.channelEvents;
        w.clock.advance(60000 - w.clock.now());
        const next = await main.accept(w);
        await P.open(next);
        await next.sync();
        await until(() => conn.ended, "safe-boundary renewal releases the old socket");
        capContinues(w, identity);
        assert.equal(w.sink, sink, "quiet held input keeps its existing capture owner");
        assert.equal(P.sent(next).length, 0, "renewal generates and replays no microphone audio");
        assert.deepEqual(w.delegations, []);
        assert.deepEqual(w.transcripts.filter(event => event.role === "assistant" && event.stage === "final"), [],
            "a settled renewal needs no repeat notice");
        assert.deepEqual(w.renewals, []);
        const before = JSON.stringify(w.state);
        oldEvents.dispatchEvent(new MessageEvent("message", { data: JSON.stringify(P === REALTIME
            ? { type: "error", event_id: "old-error", error: { type: "server_error", message: PRIVATE, code: "old" } }
            : { serverContent: { inputTranscription: { text: "Old input", finished: true } } }) }));
        oldEvents.dispatchEvent(Object.assign(new Event("close"), { code: 1006, wasClean: false }));
        await turn();
        assert.equal(JSON.stringify(w.state), before, "old transport callbacks cannot fault or refresh the renewed conversation");
        assert.deepEqual(w.delegations, []);
        quiet(w, next);
    }
    async function capActive(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w);
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.clock.advance(60000 - w.clock.now());
        await conn.sync();
        assert.equal(w.urls.length, 1, "the renewal lead waits for an actual microphone boundary");
        w.dispatch("talk-up");
        await nativeEnd(conn);
        await until(() => w.state.capture.kind === "closed", "the original recorder acknowledges its close");
        assert.equal(w.urls.length, 1, "unanswered native transcription also holds the safe boundary");
        nativeResult(conn, "cap_complete", "Complete request");
        if (P === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === 1, "the completed input reaches the independent brain once");
        const next = await main.accept(w);
        await P.open(next);
        await next.sync();
        capContinues(w, identity);
        assert.deepEqual(w.delegations.map(event => event.text), ["Complete request"]);
        assert.equal(P.sent(next).length, 0, "the completed microphone segment is never replayed");
        assert.deepEqual(w.transcripts.filter(event => event.role === "assistant" && event.stage === "final"), []);
    }
    async function capAutomatic(kit, P = REALTIME) {
        const { w } = await capReady(kit, P, "created", { holdToTalk: false });
        const identity = capIdentity(w);
        w.clock.advance(60000 - w.clock.now());
        const next = await main.accept(w);
        await P.open(next);
        await next.sync();
        capContinues(w, identity);
        assert.equal(w.state.capture.kind, "open", "automatic listening remains open through quiet renewal");
        const capture = w.captures.at(-1);
        w.sink.write(Buffer.alloc(4800, 9));
        await next.event(APPEND);
        w.sink.endInput();
        await nativeEnd(next);
        nativeResult(next, "automatic_renewal", "Automatic request");
        if (P === GEMINI) next.nativeSend({ serverContent: { turnComplete: true } });
        // No spoken reply was queued. Session keeps this automatic recorder
        // open across the native input boundary; renewal changes no capture.
        await until(() => w.delegations.length === 1 && w.state.turn.kind === "none"
                && w.state.capture.kind === "open" && w.phase === "listening",
            "the next automatic turn returns to listening on the replacement transport");
        assert.equal(w.captures.at(-1), capture, "a native input end alone replaces no recorder");
        assert.deepEqual(w.delegations.map(event => event.text), ["Automatic request"]);
        assert.deepEqual(w.inputResults, [{ capture, empty: false }]);
        w.dispatch("talk-down");
        await until(() => w.state.capture.kind === "open" && w.state.capture.op !== capture,
            "finishing the answered recorder returns to listening without another native result");
        assert.deepEqual(w.inputResults, [{ capture, empty: false }]);
        capContinues(w, identity);
    }
    async function capFinishing(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P, "created", { holdToTalk: false });
        const identity = capIdentity(w), capture = w.state.capture.op, oldEvents = w.channelEvents;
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.dispatch("talk-down");
        await nativeEnd(conn);
        await until(() => w.state.capture.kind === "closed", "the recorder closes with an outstanding commit");
        assert.equal(w.state.input.kind, "finishing-input");
        w.clock.advance(99000 - w.clock.now());
        const next = await main.accept(w);
        await P.open(next);
        await next.sync();
        capContinues(w, identity);
        assert.equal(w.renewals.length, 1);
        assert.deepEqual(w.inputResults, [], "discard supplies no recognized or empty result");
        assert.equal(w.state.capture.kind, "open", "forced renewal admits a repeat in the same call");
        assert.notEqual(w.state.capture.op, capture);
        w.sink.write(Buffer.alloc(4800, 9));
        await next.event(APPEND);
        w.dispatch("talk-down");
        await nativeEnd(next);
        await until(() => w.state.capture.kind === "closed", "the repeated recording awaits its own native result");
        const stale = P === REALTIME ? [{ ...script("turn"), item_id: "lost" },
            { ...script("input-empty"), item_id: "lost", transcript: "Old input" }]
            : [{ serverContent: { inputTranscription: { text: "Old input", finished: true } } }];
        for (const data of stale) oldEvents.dispatchEvent(new MessageEvent("message", { data: JSON.stringify(data) }));
        await turn();
        assert.deepEqual(w.delegations, []);
        assert.deepEqual(w.inputResults, []);
        assert.equal(w.state.input.kind, "finishing-input", "the old connection cannot finish a new recording");
        nativeResult(next, "repeated", "Repeated input");
        if (P === GEMINI) next.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === 1, "the repeat reaches the original call");
        assert.deepEqual(w.delegations.map(event => event.text), ["Repeated input"]);
        assert.ok(P.sent(next).every(byte => byte === 9));
        capContinues(w, identity);
    }
    async function capUnfinished(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w), sink = w.sink;
        sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        if (P === GEMINI) conn.nativeSend({ serverContent: { inputTranscription: { text: "Unfinished" } } });
        // Realtime's text of the uncommitted item, at one turn's bound.
        else conn.nativeSend({ ...script("turn-early", 0), item_id: "cap_unfinished", delta: "x".repeat(TURN) });
        await conn.sync();
        // The 20-second start bound and one-second margin force replacement
        // before the advertised deadline when no safe boundary has arrived.
        w.clock.advance(99000 - w.clock.now());
        const next = await main.accept(w);
        await P.open(next);
        await next.sync();
        capContinues(w, identity);
        assert.equal(w.sink, sink, "transport expiry does not replace the live capture operation");
        assert.deepEqual(w.delegations, [], "an unfinished native turn never becomes recognized input");
        const notices = () => w.renewals;
        assert.equal(notices().length, 1, "an unfinished segment receives one nonfault repeat notice");
        assert.equal(notices()[0].gen, identity.gen);
        assert.deepEqual(w.transcripts.filter(event => event.role === "assistant"), [], "recovery is not a model caption");
        if (P === REALTIME) assert.deepEqual(w.transcripts, [], "the cut input's partial text shows no caption");
        sink.write(Buffer.alloc(4800, 7));
        await next.sync();
        assert.equal(P.sent(next).length, 0, "the cut segment stays discarded after reconnect");
        sink.endInput();
        await next.sync();
        assert.equal(notices().length, 1, "the gate end adds no repeated notice");
        assert.deepEqual(w.delegations, []);
        sink.write(Buffer.alloc(4800, 9));
        await next.event(APPEND);
        sink.endInput();
        await nativeEnd(next);
        // The cut input's text left with it: the fresh item's fits the bound.
        if (P === REALTIME) next.nativeSend({ ...script("turn-early", 0), item_id: "cap_repeated", delta: "Repeated" });
        nativeResult(next, "cap_repeated", "Repeated request");
        if (P === GEMINI) next.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === 1, "fresh post-boundary input reaches the brain");
        assert.deepEqual(w.delegations.map(event => event.text), ["Repeated request"]);
        assert.equal(notices().length, 1, "the UI notice is not a new model turn");
        assert.ok(P.sent(next).every(byte => byte === 9), "only fresh input crosses the replacement transport");
    }
    async function capConnectingInput(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w);
        await capUser(w, conn, P, "Earlier request", "before_renewal");
        w.clock.advance(60000 - w.clock.now());
        const next = await main.accept(w);
        w.dispatch("talk-down");
        w.clock.advance(100);
        const capture = w.captures.at(-1);
        w.sink.write(Buffer.alloc(4800, 9));
        w.dispatch("talk-up");
        assert.equal(P.sent(next).length, 0, "new microphone input waits for replacement setup");
        await P.open(next);
        await next.event(APPEND);
        await nativeEnd(next);
        nativeResult(next, "after_renewal", "Fresh request");
        if (P === GEMINI) next.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === 2, "new input queued during reconnect reaches the brain once");
        assert.deepEqual(w.delegations.map(event => event.text), ["Earlier request", "Fresh request"]);
        assert.equal(P.sent(next).length, 4800 * P.rate, "every fresh byte leaves once");
        assert.ok(P.sent(next).every(byte => byte === 9), "PCM sent to the old provider is never replayed");
        assert.deepEqual(w.inputResults.at(-1), { capture, empty: false }, "a short tap keeps its nonempty native input decision");
        assert.deepEqual(w.transcripts.filter(event => event.role === "assistant" && event.stage === "final"), [],
            "wholly new queued input needs no repeat notice");
        capContinues(w, identity);
    }
    async function capUser(w, conn, P, text, item) {
        const count = w.delegations.length;
        await until(() => w.state.capture.kind !== "closing", "the preceding recorder closes before fresh input");
        if (w.state.capture.kind === "closed") w.dispatch("talk-down");
        // Talk can send a native clear. Join that frame before microphone
        // input so its socket backpressure has drained on the manual clock.
        await conn.sync();
        w.clock.advance(TAP);
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.dispatch("talk-up");
        await nativeEnd(conn);
        nativeResult(conn, item, text);
        if (P === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
        await until(() => w.delegations.length === count + 1, "a real completed turn keeps the conversation active");
    }
    async function capQueuedSpeech(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w);
        await capUser(w, conn, P, "Speak twice", "cap_words");
        assert.equal(say(w, "Already heard."), true);
        assert.equal(words(await conn.event(SPEAK)), "Already heard.");
        P.begin(conn);
        P.chunk(conn, 4800, 0x11);
        P.said(conn, "Already heard.");
        P.end(conn);
        await until(() => bytes(w, 0x11) === 4800, "the first sentence reaches playback");
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the first sentence plays out");
        w.clock.advance(60000 - w.clock.now());
        const next = await main.accept(w);
        assert.equal(say(w, "After renewal."), true, "released words can wait for the replacement transport");
        await P.open(next);
        const spoken = await next.event(SPEAK);
        assert.equal(words(spoken), "After renewal.", "renewal speaks queued words without repeating the earlier sentence");
        assert.deepEqual(next.events.filter(event => P.kind(event) === P.SPEAK).map(words), ["After renewal."]);
        P.begin(next, "resp_new");
        P.chunk(next, 4800, 0x22, "resp_new");
        P.said(next, "After renewal.", "resp_new");
        P.end(next, "resp_new");
        await until(() => bytes(w, 0x22) === 4800, "the queued sentence reaches playback after renewal");
        assert.equal(bytes(w, 0x11), 4800, "already heard PCM is never replayed");
        capContinues(w, identity);
        assert.equal(P.sent(next).length, 0);
    }
    async function capCutSpeech(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P, "created", { ack: "Already heard.", ackLine: false });
        const identity = capIdentity(w);
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.dispatch("talk-up");
        await nativeEnd(conn);
        await until(() => w.state.capture.kind === "closed", "release closes the recorder before the native result");
        // Native recognition starts the first response before the lead.
        // Its end permits renewal; the next response belongs to that channel.
        w.clock.advance(59000 - w.clock.now());
        nativeResult(conn, "cap_cut", "Speak through renewal");
        if (P === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
        assert.equal(words(await conn.event(SPEAK)), "Already heard.");
        const id = w.delegations.at(-1).delegation;
        assert.equal(say(w, "Incomplete words."), true);
        assert.equal(w.engine.commentary(id, kit.Policy.item("Later queued.", ["desktop"])), true);
        w.stall = true;
        P.begin(conn);
        P.chunk(conn, 4800, 0x11);
        P.said(conn, "Already heard.");
        await conn.sync();
        w.clock.advance(60000 - w.clock.now());
        await conn.sync();
        assert.equal(w.urls.length, 1, "the active first response holds renewal at its lead");
        w.clock.advance(80000 - w.clock.now());
        P.end(conn);
        const renewed = await main.accept(w);
        if (P === REALTIME) {
            // This replacement advertises the same absolute cap. Its
            // remaining 40 seconds admit speech, then force a cut at 99000.
            renewed.play("cap-created");
            await renewed.event("session.update");
            renewed.play("updated");
        } else await P.open(renewed);
        assert.equal(words(await renewed.event(SPEAK)), "Incomplete words.");
        assert.deepEqual(conn.events.filter(event => P.kind(event) === P.SPEAK).map(words), ["Already heard."],
            "the completed response renews before another request can leave on its channel");
        await until(() => conn.ended, "safe renewal closes the completed response's channel");
        P.begin(renewed, "resp_cut");
        P.chunk(renewed, 2400, 0x22, "resp_cut");
        P.said(renewed, "Incomplete", "resp_cut");
        if (P === GEMINI) {
            const warning = gscript("cap-warning");
            warning.goAway.timeLeft = "40s";
            renewed.send(warning);
        }
        await renewed.sync();
        w.clock.advance(99000 - w.clock.now());
        const next = await main.accept(w);
        await P.open(next);
        assert.equal(words(await next.event(SPEAK)), "Later queued.", "only later queued words survive a forced chunk cut");
        assert.equal(w.engine.heard(id).pending, true, "cutoff accounting waits for the old Audio source");
        assert.deepEqual(w.interrupted, []);
        w.read();
        await until(() => w.interrupted.length === 1, "the old source played acknowledgement accounts the forced cutoff");
        assert.deepEqual(w.interrupted, [{ id, text: "Already heard." }], "only completed response marks become the heard prefix");
        assert.equal(bytes(w, 0x11), 4800);
        assert.equal(bytes(w, 0x22), 2400, "partial native audio is not replayed");
        w.stall = false;
        P.begin(next, "resp_later");
        P.chunk(next, 4800, 0x33, "resp_later");
        P.said(next, "Later queued.", "resp_later");
        P.end(next, "resp_later");
        await until(() => bytes(w, 0x33) === 4800, "later queued words play after the cut source");
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the surviving speech drains");
        assert.equal(w.engine.heard(id).text(null), "Already heard. Later queued.");
        assert.deepEqual(w.interrupted, [{ id, text: "Already heard." }], "a cutoff reports once");
        const released = w.judged.find(item => item.content.includes("Later queued."));
        assert.deepEqual([...released.labels], ["desktop"], "queued speech retains its producer labels across renewal");
        capContinues(w, identity);
    }
    async function capTeardown(kit, P = REALTIME) {
        for (const ending of ["close", "lease"]) {
            const { w } = await capReady(kit, P);
            w.clock.advance(60000 - w.clock.now());
            const next = await main.accept(w);
            const events = w.channelEvents;
            if (ending === "lease") w.runner.close();
            else w.dispatch("close");
            await until(() => next.ended, ending + " releases a replacement still waiting for setup");
            const before = JSON.stringify(w.state), opened = w.urls.length;
            events.dispatchEvent(new MessageEvent("message", { data: JSON.stringify(P === REALTIME
                ? script("created") : gscript("setup-complete")) }));
            events.dispatchEvent(Object.assign(new Event("close"), { code: 1006, wasClean: false }));
            w.clock.advance(120000);
            await turn();
            assert.equal(w.urls.length, opened, ending + " forbids a late timer or callback from reopening transport");
            assert.equal(JSON.stringify(w.state), before);
            assert.equal(w.state.conversation.kind, "ended");
            assert.equal(w.state.fault.kind, "none");
            assert.ok(w.handed.every(secret => secret.every(byte => byte === 0)));
        }
    }
    async function capStop(kit, P = REALTIME) {
        const { w, conn } = await capReady(kit, P);
        const identity = capIdentity(w);
        await capUser(w, conn, P, "Start work", "cap_stop");
        w.clock.advance(60000 - w.clock.now());
        const next = await main.accept(w);
        assert.equal(say(w, "Discard this queued sentence."), true);
        w.dispatch("stop");
        await P.open(next);
        await next.sync();
        capContinues(w, identity);
        assert.deepEqual(next.events.filter(event => P.kind(event) === P.SPEAK), [], "Stop drops work queued during renewal");
        await capUser(w, next, P, "Fresh request", "cap_after_stop");
        assert.deepEqual(w.delegations.map(event => event.text), ["Start work", "Fresh request"]);
        capContinues(w, identity);
    }
    async function capExpiry(kit) {
        for (const expiryOn of ["created", "updated"]) {
            const { w } = await capReady(kit, REALTIME, expiryOn);
            w.clock.advance(59999 - w.clock.now());
            await turn();
            assert.equal(w.urls.length, 1, expiryOn + " expiry is interpreted in Unix seconds");
            w.clock.advance(1);
            const next = await main.accept(w);
            await REALTIME.open(next);
            assert.equal(w.urls.length, 2, expiryOn + " advertises the renewal deadline");
            assert.equal(w.state.fault.kind, "none");
        }
    }
    async function capWallClock(kit) {
        const { w } = await capReady(kit, REALTIME, "created", { wallEpoch: 1700000000000 });
        const identity = capIdentity(w);
        assert.equal(w.clock.wallNow() - w.clock.now(), 1700000000000);
        w.clock.advance(59999 - w.clock.now());
        await turn();
        assert.equal(w.urls.length, 1, "Unix expiry is translated to the independent monotonic timer");
        w.clock.advance(1);
        const next = await main.accept(w);
        await REALTIME.open(next);
        capContinues(w, identity);
        assert.equal(w.urls.length, 2, "the wall-clock epoch does not postpone cap renewal");
    }
    async function capFallback(kit) {
        const { w, conn } = await starting(kit);
        REALTIME.go(conn);
        await conn.sync();
        const identity = capIdentity(w);
        // Real completed input at each interval keeps Session's independent
        // thirty-minute quiet close from ending this active-hour workload.
        for (const at of [20 * 60000, 40 * 60000]) {
            w.clock.advance(at - w.clock.now());
            await capUser(w, conn, REALTIME, "Still active " + at, "fallback_" + at);
        }
        w.clock.advance(59 * 60000 - 1 - w.clock.now());
        await conn.sync();
        assert.equal(w.urls.length, 1, "an omitted expiry keeps the documented sixty-minute lifetime");
        w.clock.advance(1);
        const next = await main.accept(w);
        await REALTIME.open(next);
        capContinues(w, identity);
        assert.equal(w.urls.length, 2, "the fallback renews one minute before the maximum");
    }
    async function gcapWarnings(kit) {
        for (const remaining of ["120.5s", undefined]) {
            const { w, conn } = await starting(kit, { protocol: GEMINI });
            GEMINI.go(conn);
            await conn.sync();
            conn.nativeSend({ goAway: remaining === undefined ? {} : { timeLeft: remaining } });
            await conn.sync();
            const identity = capIdentity(w);
            if (remaining !== undefined) {
                w.clock.advance(60499);
                await conn.sync();
                assert.equal(w.urls.length, 1, "protobuf fractional seconds retain their unit");
                w.clock.advance(1);
            }
            const next = await main.accept(w);
            const setup = await GEMINI.open(next);
            assert.equal(Object.hasOwn(setup.setup, "sessionResumption"), false, "a replacement voice starts without server persistence");
            capContinues(w, identity);
        }
    }
    // The first user turn has reached the brain.
    async function conversing(kit, options) {
        const { w, conn } = await running(kit, options);
        conn.play("turn");
        await until(() => w.delegations.length === 1 || w.state.fault.kind !== "none", "the turn reaches the brain");
        assert.equal(w.delegations.length, 1);
        return { w, conn };
    }
    // The provider has started the response that speaks the brain's words.
    async function speaking(kit, options) {
        const { w, conn } = await conversing(kit, options);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        conn.protocol.begin(conn);
        return { w, conn };
    }
    // Session state comes from the QML library realm; compare its JSON.
    const fault = (w, reason) => assert.deepEqual(JSON.parse(JSON.stringify(w.state.fault)), { kind: "voice-connection", reason, category: "other" });
    function quiet(w, conn) {
        const all = JSON.stringify([w.state, w.logs, w.transcripts, w.delegations, conn === undefined ? [] : conn.events]);
        assert.equal(all.includes(KEY), false, "no key in state, log, transcript or frame");
        assert.equal(all.includes(PRIVATE), false, "no provider message text");
    }

    async function usageRows(kit) {
        const state = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "live-usage-"));
        const audit = require(path.join(backend, "Audit.js")).create({ state });
        const write = event => assert.equal(audit.usage(event).kind, "recorded");
        // The spend cap gates search alone. A voice whose priced spend is
        // already $25 must still hear, speak and count the next response.
        write({ call: "realtime", model: MODEL, usage: { input_tokens: 0, output_tokens: 390625,
            input_token_details: {}, output_token_details: { audio_tokens: 390625 } } });
        // The adapter calls usage from socket listeners, so the row reads
        // each write's answer after its own waits.
        const writes = [];
        const w = rig(kit, { usage: event => writes.push(audit.usage(event).kind) });
        try {
            w.dispatch("talk-down");
            const conn = await main.accept(w);
            await REALTIME.open(conn);
            const heard = script("turn", -1);
            heard.usage = { type: "duration", seconds: 60 };
            conn.send(heard);
            await until(() => w.delegations.length === 1, "the transcription still reaches the brain at the cap");
            assert.equal(say(w, "A priced answer."), true);
            await conn.event(SPEAK);
            REALTIME.begin(conn);
            const done = script("done-old");
            done.response.usage = { input_tokens: 132, output_tokens: 121,
                input_token_details: { text_tokens: 119, audio_tokens: 13, cached_tokens: 64,
                    cached_tokens_details: { text_tokens: 64, audio_tokens: 0 } },
                output_token_details: { text_tokens: 30, audio_tokens: 91 } };
            conn.send(done);
            await until(() => audit.usageWindow().total.calls === 3, "the received response is counted");
            const report = audit.usageWindow();
            assert.equal(report.byCall.realtime.calls, 2);
            assert.equal(report.byCall.transcription.calls, 1);
            assert.ok(Math.abs(report.total.costUsd - 25.0242056) < 1e-10);
            assert.notEqual(w.state.conversation.kind, "ended", "counting past the search cap does not stop voice");
            assert.equal(say(w, "A second answer."), true);
            await conn.event(SPEAK);
            REALTIME.begin(conn, "resp_failed");
            const cancelled = script("done-old");
            Object.assign(cancelled.response, { id: "resp_failed", status: "cancelled" });
            conn.send(cancelled);
            await until(() => audit.usageWindow().total.calls === 4, "a failed response without usage is still counted");
            assert.equal(audit.usageWindow().total.unpriced, 1);
            assert.deepEqual(writes.filter(kind => kind !== "recorded"), [], "every usage row is written");
        } finally {
            // What the voice still owes is written before its writer closes.
            w.engine.port.release();
            audit.close();
            w.dispatch("stop");
        }
    }

    // A reply between its first audio and its response.done, and a
    // committed input awaiting its transcription, when the session ends or
    // the rollover forces a renewal. The connection the session left counts
    // both from their late events, which change nothing else, and closes
    // once nothing is owed. With no late event, the response wait ends it
    // with one unread row for each, by its id.
    async function cutUsage(kit) {
        for (const cut of ["end", "renewal", "unanswered"]) {
            const state = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "live-cut-usage-"));
            const audit = require(path.join(backend, "Audit.js")).create({ state });
            const writes = [];
            const { w, conn } = await capReady(kit, REALTIME, "created", { usage: event => writes.push(audit.usage(event).kind) });
            try {
                // Audio's level gate ends the turn while Talk holds the recorder.
                w.sink.write(Buffer.alloc(4800, 5));
                await conn.event(APPEND);
                assert.equal(w.sink.endInput(), true);
                await nativeEnd(conn);
                nativeResult(conn, "cut_turn", "What time is it?");
                await until(() => w.delegations.length === 1, "the turn reaches the brain");
                w.sink.write(Buffer.alloc(4800, 6));
                await conn.event(APPEND);
                assert.equal(w.sink.endInput(), true);
                await nativeEnd(conn);
                // Half duplex: a reply waits while Talk holds the recorder.
                w.dispatch("talk-up");
                await until(() => w.state.capture.kind === "closed", "the release closes the recorder");
                // The unanswered input holds renewal past its lead, so the
                // reply asked now still waits for its response.done when
                // the rollover forces the renewal.
                w.clock.advance(75000 - w.clock.now());
                assert.equal(say(w, "It is noon."), true);
                await conn.event(SPEAK);
                REALTIME.begin(conn, "resp_cut");
                REALTIME.chunk(conn, 4800, 0x11, "resp_cut");
                await until(() => bytes(w, 0x11) === 4800, "the reply's first audio plays");
                conn.nativeSend({ ...script("turn"), item_id: "cut_input" });
                await conn.sync();
                const counted = audit.usageWindow().rows.length;
                if (cut === "renewal") {
                    w.clock.advance(99000 - w.clock.now());
                    const next = await main.accept(w);
                    await REALTIME.open(next);
                    await next.sync();
                    await until(() => w.state.playback.kind === "idle", "the cut reply's audio drains");
                } else w.dispatch("close");
                await conn.sync();
                assert.equal(conn.ended, false, cut + " keeps the connection while it owes usage");
                const unchanged = () => ({ state: JSON.stringify(w.state), transcripts: w.transcripts.length, delegations: w.delegations.length,
                    starts: w.starts, played: w.played.length, sent: conn.events.length });
                const before = unchanged();
                const late = () => audit.usageWindow().rows.slice(counted)
                    .map(row => ({ call: row.call, unread: row.unread === true, reply: row.reply ?? null, read: row.tokens !== null,
                        priced: row.pricing === "priced" }))
                    .sort((a, b) => a.call.localeCompare(b.call));
                if (cut === "unanswered") {
                    w.clock.advance(RESPONSE_WAIT - 1);
                    await conn.sync();
                    assert.equal(conn.ended, false, "the connection waits out the response wait");
                    w.clock.advance(1);
                    await until(() => conn.ended, "the response wait closes the connection");
                    assert.deepEqual(late(), [{ call: "realtime", unread: true, reply: "resp_cut", read: false, priced: false },
                        { call: "transcription", unread: true, reply: "cut_input", read: false, priced: false }],
                    "each owed call is one unread, unpriced row by its id");
                    assert.deepEqual(writes.filter(kind => kind !== "recorded"), [], "every usage row is written");
                    continue;
                }
                conn.nativeSend({ ...script("reply-old", 1), response_id: "resp_cut", delta: Buffer.alloc(4800, 0x77).toString("base64") });
                conn.nativeSend({ ...script("reply-old", -1), response_id: "resp_cut", delta: "Late words." });
                conn.nativeSend({ ...script("turn", 1), item_id: "cut_input", delta: "Late" });
                conn.nativeSend({ ...script("input-empty"), item_id: "cut_input", transcript: "Late request", usage: { type: "duration", seconds: 2 } });
                const done = script("done-old");
                // The pinned usage shape usageRows sends.
                Object.assign(done.response, { id: "resp_cut", usage: { input_tokens: 132, output_tokens: 121,
                    input_token_details: { text_tokens: 119, audio_tokens: 13, cached_tokens: 64, cached_tokens_details: { text_tokens: 64, audio_tokens: 0 } },
                    output_token_details: { text_tokens: 30, audio_tokens: 91 } } });
                conn.nativeSend(done);
                await until(() => conn.ended, cut + ": the connection closes once nothing is owed");
                await turn();
                assert.deepEqual(late().map(({ priced, ...row }) => row), [{ call: "realtime", unread: false, reply: null, read: true },
                    { call: "transcription", unread: false, reply: null, read: true }], cut + ": the late reply and transcription are counted");
                assert.deepEqual(unchanged(), before, cut + ": late events play no audio and commit no turn");
                assert.equal(bytes(w, 0x77), 0);
                assert.deepEqual(writes.filter(kind => kind !== "recorded"), [], "every usage row is written");
            } finally {
                // What the voice still owes is written before its writer closes.
                w.engine.port.release();
                audit.close();
                if (w.state.conversation.kind !== "ended") w.dispatch("close");
            }
        }
    }

    async function roundTrip(kit) {
        const w = rig(kit);
        const looked = lookups();
        w.dispatch("talk-down");
        assert.equal(lookups(), looked + 1, "the key is looked up when the session first needs it");
        assert.ok(w.handed.length === 1 && w.handed[0].every(byte => byte === 0), "the looked-up key is zeroed after the handshake");
        const conn = await main.accept(w);
        assert.ok(typeof MODEL === "string" && MODEL !== "", "the provider row pins a model");
        assert.equal(conn.url, "/v1/realtime?model=" + MODEL + "&rig=" + w.id);
        assert.equal(conn.headers.authorization, "Bearer " + KEY);
        await turn();
        assert.deepEqual(conn.events, [], "nothing leaves before session.created");
        conn.play("created");
        const update = await conn.event("session.update");
        assert.deepEqual(update.session, { type: "realtime", output_modalities: ["audio"], tools: [], tracing: null,
            audio: { input: { format: { type: "audio/pcm", rate: 24000 }, transcription: { model: "gpt-live-transcribe" },
                turn_detection: null },
                output: { format: { type: "audio/pcm", rate: 24000 }, voice: "marin" } } });
        w.sink.write(Buffer.alloc(4800, 5));
        await turn();
        assert.equal(conn.count(APPEND), 0, "no audio before session.updated");
        conn.play("updated");
        same(await conn.event(APPEND), Buffer.alloc(4800, 5),
            "opening words wait for session.updated, then leave once");
        w.sink.write(Buffer.alloc(960, 6));
        same(await conn.event(APPEND), Buffer.alloc(960, 6), "a microphone frame leaves");
        w.clock.advance(1000);
        await turn();
        assert.equal(conn.count(APPEND), 2, "no silence while capture feeds the session");
        w.dispatch("talk-up");
        await turn();
        await nativeEnd(conn);
        const sent = conn.count(APPEND);
        w.clock.stall(2500);
        w.clock.advance(0);
        await conn.sync();
        assert.equal(conn.count(APPEND), sent, "released capture generates no PCM");
        conn.play("turn");
        await until(() => w.delegations.length === 1, "the user's turn reaches the brain");
        assert.deepEqual([w.delegations[0].text, w.delegations[0].delegation], ["What is the time?", "item_user_1"]);
        assert.equal(say(w, "It is noon."), true);
        const spoken = await conn.event(SPEAK);
        assert.deepEqual([spoken.response.conversation, spoken.response.output_modalities], ["none", ["audio"]]);
        // The response's own context holds one user message, the sentence as a
        // JSON string: no item of the default conversation, so not the user's
        // own audio or words, can reach the voice.
        assert.deepEqual([spoken.response.instructions, spoken.response.input],
            [kit.Guidance.compose("duplex", "duplex", "").instructions,
                [{ type: "message", role: "user", content: [{ type: "input_text", text: JSON.stringify("It is noon.") }] }]],
            "the frame carries the voice's guidance, and a context of its own holding only the sentence");
        conn.play("reply-old");
        await until(() => bytes(w, 0x11) === 1440, "the reply reaches playback");
        assert.equal(w.phase, "speaking");
        w.clock.advance(1000);
        conn.play("late-old");
        await until(() => bytes(w, 0x11) === 1920, "a later delta joins the playing reply");
        assert.deepEqual([w.state.playback.kind, w.starts], ["playing", 1], "a response in flight keeps its reply open");
        assert.deepEqual(w.spoken, [true], "a reply is Jarvis's spoken words, which voice mute silences");
        conn.play("done-old");
        await conn.sync();
        w.clock.advance(499);
        await turn();
        assert.equal(w.state.playback.kind, "playing", "the reply stays open for more words");
        w.clock.advance(1);
        await until(() => w.state.playback.kind === "idle", "the reply ends once no words wait");
        assert.equal(w.phase, "idle");
        assert.deepEqual(w.collected, [], "the duplex engine collects no utterance");
        assert.equal(w.tools, 0, "the voice starts no action");
        assert.equal(w.state.fault.kind, "none");
        quiet(w, conn);
        return { w, conn };
    }

    // A preview opens the voice's session with no capture and in the chosen
    // voice, asks for its one sentence with no user turn, and reports idle
    // once Audio played it, so Session ends the conversation.
    async function preview(kit) {
        const w = rig(kit, { voice: "cedar" });
        w.dispatch("preview");
        const conn = await main.accept(w);
        conn.play("created");
        assert.equal((await conn.event("session.update")).session.audio.output.voice, "cedar", "the chosen voice speaks");
        assert.equal(w.sink, null, "no microphone opens");
        conn.play("updated");
        const spoken = await conn.event(SPEAK);
        assert.deepEqual([spoken.response.instructions, REALTIME.words(spoken)],
            [kit.Guidance.compose("duplex", "duplex", "").instructions, PREVIEW_LINE], "the preview's sentence, exactly");
        conn.play("reply-old");
        await until(() => bytes(w, 0x11) === 1440, "the sentence reaches playback");
        assert.deepEqual(w.spoken, [false], "voice mute leaves a preview audible");
        conn.play("done-old");
        await conn.sync();
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the sentence plays out");
        assert.equal(w.state.conversation.kind, "active", "Session hears the sentence played before the voice reports idle");
        w.clock.advance(0);
        await until(() => w.state.conversation.kind === "ended", "the played preview ends the conversation");
        assert.deepEqual([w.delegations.length, w.tools, w.state.fault.kind], [0, 0, "none"], "a preview asks no brain and starts nothing");
        quiet(w, conn);
        // A voice the provider does not offer is refused before any connection.
        const other = rig(kit, { voice: "unlisted" });
        const opened = main.conns.length;
        other.dispatch("preview");
        await until(() => other.state.fault.kind === "voice-connection", "an unlisted voice fails the session");
        fault(other, "live=voice");
        assert.equal(main.conns.length, opened, "it opens no connection");
    }

    // The user's dictation vocabulary guides the transcription: the target
    // words of voxtype's [text.replacements], each once, without a word the
    // provider rejects a request for, released as desktop text beside the
    // speech frame. No voxtype, no word or an unread table sends no keywords
    // field. A stand-in voxtype on the world's PATH prints the shape of
    // `voxtype config schema --json` (voxtype 1.1.1, run 2026-11-02),
    // trimmed to the fields the engine reads.
    async function vocabulary(kit) {
        const standin = path.join(process.env.JARVIS_TEST_ROOT, "standins/voxtype");
        const answer = path.join(process.env.JARVIS_TEST_ROOT, "voxtype-answer.json");
        const printing = replacements => {
            fs.writeFileSync(answer, JSON.stringify({ schema_version: 1, voxtype_version: "1.1.1", replacements }));
            return 'exec cat "' + answer + '"';
        };
        const rows = [
            ["words", () => printing({ BGS: "VGS", Cashy: "cachy", "PX 13": "px13", angled: "a<b", closed: "b>a", returned: "x\ry",
                broken: "two\nlines", blank: "", bgs: "vgs", cashy: "cachy" }), ["VGS", "cachy", "px13", "vgs"], []],
            ["no-voxtype", null, null, []],
            ["empty-table", () => printing({}), null, []],
            // Each unread table logs its cause and no word the output held.
            ["exit", () => "echo BGS >&2; exit 1", null, ["jarvis: live=vocabulary-unread cause=exit=1"]],
            ["signal", () => "kill -KILL $$", null, ["jarvis: live=vocabulary-unread cause=signal=SIGKILL"]],
            // voxtype 1.1.1 prints this WARN on stdout ahead of the JSON for
            // a config section it skips (run 2026-11-02).
            ["json", () => "echo \"WARN Config section 'whisper' could not be read: BGS\"; " + printing({ BGS: "VGS" }), null,
                ["jarvis: live=vocabulary-unread cause=json"]],
            // The world's PATH holds no yes or head: a shell loop doubles one
            // line to 64 KiB and prints it until the ceiling ends the child.
            ["output-limit", () => 's=BGS; while [ ${#s} -lt 65536 ]; do s=$s$s; done; while :; do echo "$s"; done', null, ["jarvis: live=vocabulary-unread cause=output-limit"]]
        ];
        for (const [name, body, keywords, logs] of rows) {
            if (body !== null)
                fs.writeFileSync(standin, '#!/bin/sh\n[ "$*" = "config schema --json" ] || exit 2\n' + body() + "\n", { mode: 0o700 });
            try {
                const w = rig(kit);
                w.dispatch("talk-down");
                const conn = await main.accept(w);
                conn.play("created");
                const update = await conn.event("session.update");
                assert.deepEqual(update.session.audio.input.transcription,
                    keywords === null ? { model: "gpt-live-transcribe" } : { model: "gpt-live-transcribe", keywords }, name + " transcription");
                const judged = w.judged.filter(item => String(item.content).startsWith('{"type":"session.update"'));
                assert.deepEqual(judged.map(item => [...item.labels]), [keywords === null ? ["speech"] : ["speech", "desktop"]], name + " release labels");
                assert.deepEqual(w.logs, logs, name + " logs, and no word in them");
                quiet(w, conn);
            } finally { fs.rmSync(standin, { force: true }); }
        }
    }

    // The production adapter FIFO carries native end behind real PCM, before
    // a later segment, through both opening and socket backpressure.
    async function fragmentedInput(kit, P = REALTIME) {
        const { w, conn } = await starting(kit, { protocol: P, deferredWrites: true });
        P.go(conn);
        await conn.sync();
        const frame = Buffer.alloc(PCM_RATE * 2 / 50, 5);
        // Audio.feedCloudInput splits each recorder chunk synchronously.
        // Native send accounting clears only after that burst yields.
        for (let burst = 0; burst < 30; burst++) {
            for (let i = 0; i < 50; i++) {
                w.sink.write(frame);
                assert.equal(w.state.fault.kind, "none", "fragmented speech must not outrun its pump");
            }
            await turn();
            w.clock.advance(1000);
            await conn.sync();
        }
        w.sink.endInput();
        await nativeEnd(conn);
        assert.ok(P.sent(conn).equals(Buffer.alloc(frame.length * 50 * 30 * P.rate, 5)), "all fragmented PCM arrives once");
        w.dispatch("close");
    }

    async function nativeInput(kit, P = REALTIME) {
        for (const waiting of ["opening", "backpressure"]) {
            const { w, conn } = await starting(kit, { protocol: P });
            if (waiting === "backpressure") { P.go(conn); await conn.sync(); w.backlog = 1; }
            const first = Buffer.alloc(4800, 5), second = Buffer.alloc(4800, 6);
            w.sink.write(first);
            assert.equal(w.sink.endInput(), true, waiting + ": the native end is queued locally");
            w.sink.write(second);
            assert.equal(w.sink.endInput(), true);
            await turn();
            assert.equal(P.sent(conn).length, 0, waiting + ": queued input does not bypass readiness");
            assert.deepEqual(w.inputResults, [], "local commit proves no native result");
            w.backlog = null;
            if (waiting === "opening") P.go(conn);
            await nativeEnd(conn);
            await nativeEnd(conn);
            const input = conn.events.filter(event => P === REALTIME ? [APPEND, "input_audio_buffer.commit"].includes(event.type)
                : event.realtimeInput !== undefined);
            assert.deepEqual(input.map(event => P === REALTIME ? event.type : event.realtimeInput.audio === undefined ? "end" : "audio"),
                P === REALTIME ? [APPEND, "input_audio_buffer.commit", APPEND, "input_audio_buffer.commit"] : ["audio", "end", "audio", "end"]);
            assert.ok(P.sent(conn).equals(Buffer.concat([Buffer.alloc(4800 * P.rate, 5), Buffer.alloc(4800 * P.rate, 6)])),
                "each captured byte leaves once before its end");
            assert.equal(w.sink.endInput(), false, "an empty segment emits no native end");
            w.dispatch("close");
        }
        if (P === REALTIME) {
            const { w, conn } = await starting(kit);
            P.go(conn);
            w.sink.write(Buffer.alloc(4798, 7));
            await conn.event(APPEND);
            assert.equal(w.sink.endInput(), false, "less than 100 ms cannot be committed");
            assert.deepEqual(await conn.event("input_audio_buffer.clear"), { type: "input_audio_buffer.clear" });
            conn.nativeSend({ type: "input_audio_buffer.cleared", event_id: "evt_short_cleared" });
            await conn.sync();
            assert.equal(w.state.fault.kind, "none", "a short input clear acknowledgement is successful");
            assert.equal(conn.count("input_audio_buffer.commit"), 0);
            assert.ok(P.sent(conn).equals(Buffer.alloc(4798, 7)), "no padding or generated silence is appended");
            assert.deepEqual(w.inputResults, []);
            w.dispatch("close");
        }
    }

    // One capture may contain several gate segments. Empty needs every final
    // native result and a closed capture; one nonempty result reports once.
    async function inputOutcomes(kit, P = REALTIME) {
        for (const texts of [["", ""], ["", "Hello"], ["Hello", ""]]) {
            const { w, conn } = await starting(kit, { protocol: P });
            w.clock.advance(TAP);
            P.go(conn);
            const capture = w.captures.at(-1);
            for (let index = 0; index < texts.length; index++) {
                w.sink.write(Buffer.alloc(4800, index + 5));
                assert.equal(w.sink.endInput(), true);
                await nativeEnd(conn);
            }
            assert.deepEqual(w.inputResults, [], "sent PCM and local ends are not recognition");
            nativeResult(conn, "native_a", texts[0]);
            await conn.sync();
            assert.deepEqual(w.inputResults, texts[0] === "" ? [] : [{ capture, empty: false }],
                "empty first segment cannot close a capture that may hear more");
            w.dispatch("talk-up");
            await until(() => w.state.capture.kind === "closed", "the recorder closes before waiting for the final result");
            nativeResult(conn, "native_b", texts[1]);
            await conn.sync();
            assert.deepEqual(w.inputResults, [{ capture, empty: texts.every(text => text === "") }]);
            assert.equal(w.state.fault.kind, "none");
            w.dispatch("close");
        }
        const { w, conn } = await running(kit, { protocol: P });
        nativeResult(conn, "first_capture", "Hello");
        await conn.sync();
        const capture = w.captures.at(-1) + 10000;
        const sink = w.engine.captureSink({ op: capture });
        sink.write(Buffer.alloc(4800, 5));
        assert.equal(sink.endInput(), true);
        await nativeEnd(conn);
        const closed = once(sink, "close");
        sink.destroy();
        await closed;
        nativeResult(conn, "second_capture", "");
        await conn.sync();
        assert.deepEqual(w.inputResults, [{ capture: w.captures.at(-1), empty: false }, { capture, empty: true }],
            "an empty next capture keeps its own identity and never inherits a previous transcript");
        w.dispatch("close");
        if (P === GEMINI) for (const text of ["", "Early words"]) {
            const early = await starting(kit, { protocol: P });
            early.w.clock.advance(TAP);
            P.go(early.conn);
            early.w.sink.write(Buffer.alloc(4800, 5));
            await early.conn.event(APPEND);
            nativeResult(early.conn, "early", text);
            await early.conn.sync();
            assert.deepEqual(early.w.inputResults, [], "an automatic transcript before local end stays with its capture");
            assert.equal(early.w.sink.endInput(), true);
            await nativeEnd(early.conn);
            early.w.dispatch("talk-up");
            await until(() => early.w.state.capture.kind === "closed", "the early result's capture closes");
            assert.deepEqual(early.w.inputResults, [{ capture: early.w.captures.at(-1), empty: text === "" }]);
            early.w.dispatch("close");
        }
    }

    // Exercise a continuously listening socket as well as a released
    // recording whose final native result has yet to arrive.
    async function quietInput(kit, P = REALTIME) {
        const quiet = await starting(kit, { protocol: P, holdToTalk: false });
        P.go(quiet.conn);
        await quiet.conn.sync();
        const capture = quiet.w.state.capture;
        const bound = quiet.w.state.quiet.deadline;
        assert.equal(bound - quiet.w.clock.now(), 30 * 60 * 1000);
        for (const at of [15001, 60001, bound - 1]) {
            quiet.w.clock.advance(at - quiet.w.clock.now());
            await quiet.conn.sync();
            assert.deepEqual([quiet.w.phase, quiet.w.state.conversation.kind, quiet.w.state.fault.kind, quiet.conn.ended],
                ["listening", "active", "none", false]);
            assert.deepEqual(quiet.w.state.capture, capture, "silence keeps the original recorder open");
            assert.equal(P.sent(quiet.conn).length, 0, "the adapter sends no generated audio while listening");
        }
        quiet.w.clock.advance(1);
        await until(() => quiet.conn.ended && quiet.w.state.capture.kind === "closed", "quiet expiry closes the recorder and socket");
        assert.deepEqual([quiet.w.state.conversation.kind, quiet.w.state.fault.kind, quiet.w.delegations.length], ["ended", "none", 0]);
        assert.equal(kit.Session.indicatorWanted(quiet.w.state), false, "quiet expiry dismisses the orb");
        assert.equal(P.sent(quiet.conn).length, 0);
        const { w, conn } = await running(kit, { protocol: P });
        const before = Buffer.from(P.sent(conn));
        await elapse(w, 61000);
        await conn.sync();
        assert.deepEqual([conn.ended, w.state.conversation.kind, w.state.fault.kind, w.inputResults], [false, "active", "none", []]);
        assert.ok(P.sent(conn).equals(before), "quiet capture sends no billable idle audio");
        w.dispatch("close");
        // Realtime's connection waits for the unanswered input's transcription.
        if (P === REALTIME) w.clock.advance(RESPONSE_WAIT);
        await until(() => conn.ended, "deliberate close releases transport");
        const beforeState = JSON.stringify(w.state), delegated = w.delegations.length;
        for (const event of [{ ...script("turn"), item_id: "late_closed" },
            { ...script("input-empty"), item_id: "late_closed", transcript: "Late words" }])
            w.channelEvents.dispatchEvent(new MessageEvent("message", { data: JSON.stringify(P === REALTIME ? event
                : { serverContent: { inputTranscription: { text: "Late words", finished: true } } }) }));
        w.channelEvents.dispatchEvent(Object.assign(new Event("close"), { code: 1006, wasClean: false }));
        w.clock.advance(61000);
        await turn();
        assert.equal(JSON.stringify(w.state), beforeState, "late work cannot reopen or fault a closed conversation");
        assert.equal(w.delegations.length, delegated);
    }

    // A provider final can only use the originating microphone read's card.
    async function captureOrigin(kit) {
        const observed = [];
        let card = null;
        const { w, conn } = await starting(kit, { holdToTalk: false, thinking: true, answerAtStart: () => card,
            answerHeld: (answer, text) => {
                if (text === "Show the fixture card.") return false;
                observed.push(answer);
                if (text === "Yes." && answer !== null)
                    w.dispatch("confirm", { ...answer, source: "voice" });
                return true;
            } });
        REALTIME.go(conn);
        await conn.sync();
        const sink = w.sink;
        const segment = async (id, text, write) => {
            write(Buffer.alloc(4800, 5));
            assert.equal(sink.endInput(), true);
            await nativeEnd(conn);
            nativeResult(conn, id, text);
            await conn.sync();
        };
        await segment("original", "Show the fixture card.", pcm => sink.write(pcm));
        const prior = sink.captureOrigin();
        const turn = w.state.turn;
        w.dispatch("approval", { gen: turn.gen, op: turn.op, id: "fixture-card", digest: "a".repeat(64), text: "Fixture card",
            tool: "fixture", timeoutMs: 10000, cancellable: false, physical: false });
        const held = w.state.approval;
        w.dispatch("shown", { gen: held.gen, op: held.op, id: held.id });
        w.clock.advance(1200);
        card = { gen: held.gen, op: held.op, id: held.id, digest: held.digest, beganAt: w.clock.now(), idleAt: 0 };
        await segment("buffered", "Yes.", pcm => sink.writeCaptured(pcm, prior));
        await segment("unmarked", "Yes.", pcm => sink.write(pcm));
        assert.deepEqual(observed, [null, null], "buffered and unmarked frames cannot acquire a later card");
        assert.deepEqual([w.state.approval.kind, w.state.approval.op, w.delegations.length, w.tools], ["held", held.op, 1, 0]);
        const current = sink.captureOrigin();
        await segment("current", "Fixture marker.", pcm => sink.writeCaptured(pcm, current));
        assert.equal(observed.at(-1), card, "a fresh segment keeps its own acquisition");
        sink.discardInput();
        assert.equal(sink.endInput(), false);
        await segment("retired", "Yes.", pcm => sink.writeCaptured(pcm, current));
        assert.deepEqual([observed.length, w.state.approval.op, w.delegations.length, w.tools], [3, held.op, 1, 0],
            "a retired recorder's delayed answer is captioned without entering either request path");
        assert.equal(w.transcripts.at(-1).text, "Yes.");
        w.dispatch("close");
    }

    async function stoppedInput(kit, P = REALTIME) {
        const { w, conn } = await running(kit, { protocol: P });
        w.dispatch("stop");
        if (P === REALTIME) {
            assert.deepEqual(await conn.event("input_audio_buffer.clear"), { type: "input_audio_buffer.clear" });
            conn.nativeSend({ type: "input_audio_buffer.cleared", event_id: "evt_stop_cleared" });
            await conn.sync();
        }
        const stopped = JSON.stringify(w.state);
        nativeResult(conn, "stopped_input", "Old request");
        await conn.sync();
        assert.deepEqual([w.state.conversation.kind, w.state.fault.kind, w.delegations.length, w.inputResults], ["active", "none", 0, []],
            "Stop discards old native input without ending the conversation");
        assert.equal(JSON.stringify(w.state), stopped, "old native input cannot refresh conversation activity");
        w.dispatch("close");
        const queued = await starting(kit, { protocol: P });
        queued.w.clock.advance(TAP);
        P.go(queued.conn);
        await queued.conn.sync();
        queued.w.backlog = 1;
        queued.w.sink.write(Buffer.alloc(4800, 5));
        queued.w.dispatch("talk-up");
        queued.w.dispatch("stop");
        await queued.conn.sync();
        queued.w.backlog = null;
        queued.w.clock.advance(100);
        await queued.conn.sync();
        assert.equal(P.sent(queued.conn).length, 0, "Stop drops old audio still behind backpressure");
        assert.equal(queued.conn.events.some(event => P === REALTIME ? event.type === "input_audio_buffer.commit"
            : event.realtimeInput?.audioStreamEnd === true), false, "Stop drops that audio's native end too");
        queued.w.dispatch("close");
    }

    async function inputFrame(kit, P = REALTIME) {
        const { w, conn } = await starting(kit, { protocol: P });
        P.go(conn);
        await conn.sync();
        const sink = w.sink;
        let errored = null;
        sink.once("error", error => { errored = error; });
        sink.write(Buffer.alloc(3));
        await until(() => errored !== null, "the adapter reports an incomplete PCM sample");
        assert.equal(errored.message, "jarvis: live=input-frame", "the adapter refuses an incomplete PCM sample");
        assert.equal(P.sent(conn).length, 0, "invalid PCM never leaves");
        assert.equal(w.delegations.length, 0);
        w.runner.close();
    }

    async function nativeResultsBound(kit, P = REALTIME) {
        const { w, conn } = await starting(kit, { protocol: P });
        w.clock.advance(TAP);
        P.go(conn);
        for (let index = 0; index < 128; index++) {
            w.sink.write(Buffer.alloc(4800, 5));
            assert.equal(w.sink.endInput(), true);
            await nativeEnd(conn);
            if (P === REALTIME && index % 2 === 0)
                conn.nativeSend({ ...script("turn"), item_id: "pending_" + index });
        }
        assert.equal(w.state.fault.kind, "none", "the native result allowance fits, with no fabricated transcript");
        const sink = w.sink;
        sink.write(Buffer.alloc(4800, 5));
        // Realtime reserves a result at commit; Gemini reserves it when
        // the native segment starts, so this write has already overflowed.
        assert.equal(sink.endInput(), P === REALTIME);
        // Writable/socket continuations can queue the pump after this turn.
        // Drive its injected clock until the overflow, as nativeEnd does
        // for accepted boundaries, instead of advancing before it is queued.
        await until(() => {
            if (w.state.fault.kind === "voice-connection") return true;
            w.clock.advance(100);
            return false;
        }, "unanswered native results cannot grow past their allowance");
        fault(w, "live=input-results-overflow");
        assert.deepEqual(w.inputResults, []);
        if (P === REALTIME) w.clock.advance(RESPONSE_WAIT);
        await until(() => conn.ended, "overflow releases the native transport");
    }

    // A handshake the provider answers 401 or 403 refused the key: the
    // conversation fails with that cause and the answer's body stays unread.
    // Any other refused handshake is a disconnect.
    const REFUSED = [[401, "live=key-refused"], [403, "live=key-refused"], [500, "live=disconnected code=1006"]];
    async function keyRefused(kit, P = REALTIME) {
        for (const [status, reason] of REFUSED) {
            const w = rig(kit, { protocol: P, refuse: status });
            w.dispatch("talk-down");
            await until(() => w.state.fault.kind === "voice-connection", status + ": the refused handshake fails the conversation");
            fault(w, reason);
            assert.deepEqual([w.state.speech.kind, w.state.conversation.kind, w.delegations.length], ["closed", "ended", 0], String(status));
            quiet(w);
        }
    }

    // A new request empties the words a playing reply waited for. The reply
    // then has nothing left to wait for and ends after its gap.
    async function replacedReply(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        w.stall = true;
        assert.equal(say(w, "It is noon."), true);
        assert.equal(say(w, "It was noon before."), true);
        await conn.event(SPEAK);
        P.begin(conn);
        for (let index = 0; index < 2; index++) P.chunk(conn, 65536);
        w.clock.advance(100);
        conn.play("done-old");
        await conn.sync();
        w.clock.advance(500);
        assert.deepEqual([conn.count(SPEAK), w.state.playback.kind], [1, "playing"], "the next words wait behind the unread reply");
        heard(conn, "item_user_2", "Never mind.");
        await until(() => w.delegations.length === 2, "a new request replaces the waiting words");
        w.clock.advance(500);
        w.read();
        await until(() => w.state.playback.kind === "idle", "the reply ends once it has no words to wait for");
        assert.equal(conn.count(SPEAK), 1, "the replaced words never leave");
    }

    // Each spoken frame is judged under its sentence's source labels.
    // The brain's words wait at the voice for their first audio: the reply
    // shows as speaking from the words on, and an open reply carries more.
    async function replyDue(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        assert.deepEqual([w.state.turn.kind, w.phase], ["none", "idle"], "the brain's turn has ended with no words");
        assert.equal(say(w, "It is noon."), true);
        assert.deepEqual([w.state.speech.reply.kind, w.state.playback.kind, w.phase], ["due", "idle", "speaking"],
            "words with no reply to carry them are due");
        await conn.event(SPEAK);
        conn.play("reply-old");
        await until(() => w.state.playback.kind === "playing", "the first audio starts the reply");
        assert.deepEqual([w.state.speech.reply.kind, w.phase], ["none", "speaking"]);
        const open = w.dues.length;
        assert.equal(say(w, "Anything else?"), true);
        assert.deepEqual([w.dues.slice(open), w.state.speech.reply.kind], [[], "none"], "the open reply carries later words");
    }

    // A reply Audio still plays after it ended at the engine carries no new
    // words, and a reply the provider has started before Audio takes it does.
    async function replyDueCarried(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        w.stall = true;
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        conn.play("reply-old");
        conn.play("done-old");
        await conn.sync();
        assert.equal(w.state.playback.kind, "playing");
        w.clock.advance(500);
        const ended = w.dues.length;
        assert.equal(say(w, "Anything else?"), true);
        assert.deepEqual([w.dues.slice(ended), w.state.speech.reply.kind], [[true], "due"], "an ended reply carries no new words");
        await conn.event(SPEAK);
        conn.play("reply-new");
        await until(() => w.state.speech.reply.kind === "waiting", "the next reply waits for the playing one");
        const waiting = w.dues.length;
        assert.equal(say(w, "More words."), true);
        assert.deepEqual(w.dues.slice(waiting), [], "the reply the provider started carries later words");
    }

    // A failover releases the session and opens it again under the same
    // identity: the words it dropped leave no reply due.
    async function releaseDue(kit, P = REALTIME) {
        const { w } = await conversing(kit, { protocol: P });
        assert.equal(say(w, "It is noon."), true);
        assert.equal(w.state.speech.reply.kind, "due");
        w.engine.port.release();
        assert.deepEqual([w.dues, w.state.speech.kind, w.state.speech.reply.kind, w.phase], [[true, false], "open", "none", "idle"]);
    }

    // A brain can fail before or after Audio takes the source. Retiring
    // its voice must settle that player and discard any queued successor.
    async function releasePlaying(kit, P = REALTIME) {
        for (const stage of ["unclaimed", "playing", "queued"]) {
            const { w, conn } = await conversing(kit, { protocol: P });
            w.stall = true;
            w.deferPlayer = stage === "unclaimed";
            assert.equal(say(w, "First sentence."), true);
            await conn.event(SPEAK);
            P.begin(conn);
            P.chunk(conn, 4800);
            await until(() => w.source !== null || w.deferredPlayer === true, "the old player is admitted");
            if (stage === "queued") {
                conn.play("done-old");
                await conn.sync();
                w.clock.advance(500);
                assert.equal(say(w, "A second sentence."), true);
                await conn.event(SPEAK);
                P.begin(conn);
                P.chunk(conn, 4800);
                await until(() => w.state.speech.reply.kind === "waiting", "old audio waits behind its first player");
            }
            w.engine.port.release({ wait: true });
            if (!w.deferPlayer) w.read();
            await until(() => w.state.playback.kind === "idle", "the retired player drains to EOF");
            assert.deepEqual([w.state.speech.reply.kind, w.state.fault.kind, w.starts, w.flushes],
                ["none", "none", w.deferPlayer ? 0 : 1, w.deferPlayer ? 1 : 0],
                "retired audio never starts another player");
        }
    }

    async function labels(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        const before = w.judged.length;
        assert.equal(w.engine.commentary(w.delegations[0].delegation, kit.Policy.item("The file says noon.", ["speech", "file"])), true);
        const frame = await conn.event(SPEAK);
        const judged = w.judged.slice(before).filter(item => P.kind(JSON.parse(item.content)) === P.SPEAK);
        assert.deepEqual(judged.map(item => [JSON.parse(item.content), [...item.labels].sort()]), [[frame, ["file", "speech"]]],
            "words read from a file leave under the file label");
    }

    async function lineQueue(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        const request = w.delegations[0].delegation;
        const line = text => w.engine.commentary(request, kit.Policy.item(text, ["speech"]), { line: true });
        assert.equal(line("First line."), true);
        assert.equal(words(await conn.event(SPEAK)), "First line.", "an asked line is spoken");
        assert.equal(line("Second line."), true);
        assert.equal(line("Third line."), true);
        P.begin(conn);
        conn.play("done-old");
        assert.equal(words(await conn.event(SPEAK)), "Third line.", "a newer waiting line replaces an older one");
        assert.equal(line("Fourth line."), true);
        assert.equal(w.engine.commentary(request, kit.Policy.item("Answer words.", ["speech"])), true);
        P.begin(conn, "resp_new");
        conn.play("done-new");
        assert.equal(words(await conn.event(SPEAK)), "Answer words.", "reply words drop a waiting line");
        assert.deepEqual(conn.events.filter(event => P.kind(event) === P.SPEAK).map(words), ["First line.", "Third line.", "Answer words."]);
        w.dispatch("interrupt");
        heard(conn, "item_next", "Next?");
        await until(() => w.delegations.length === 2, "a new turn follows line-only speech");
        assert.equal(w.delegations[1].text, "Next?", "line speech creates no heard-prefix user text");
    }

    // The account of an interrupted reply: the responses the user heard to
    // their end. Audio's flush report credits frames of the reply at the speaker.
    async function heardAccount(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        const request = w.delegations[0].delegation;
        const report = frames => ({ source: w.state.speech.op, heardFrames: frames });
        // One spoken response of 1440 PCM bytes, ended or left in flight.
        const respond = async (id, ended) => {
            await conn.event(SPEAK);
            P.begin(conn, id);
            P.chunk(conn, 1440, 0x11, id);
            if (ended) P.end(conn, id);
            await conn.sync();
        };
        for (const sentence of ["It is noon.", "It was noon before.", "Nothing changed."]) assert.equal(say(w, sentence), true);
        await respond("resp_first", true);
        await respond("resp_second", true);
        await respond("resp_third", false);
        const playing = w.engine.heard(request);
        assert.equal(playing.pending, true, "a reply at the speaker is unplayed");
        assert.deepEqual([null, report(719), report(720), report(1439), report(1440), report(48000)].map(playing.text),
            ["", "", "It is noon.", "It is noon.", "It is noon. It was noon before.", "It is noon. It was noon before."],
            "a response counts once the heard frames reach its end; one still in flight never does");
        assert.equal(playing.text({ source: w.state.speech.op + 1, heardFrames: 48000 }), "", "another playback's report credits nothing");
        assert.equal(w.engine.heard("item_other"), null, "another request has no account");
        P.end(conn, "resp_third");
        await conn.sync();
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the reply plays out");
        const whole = w.engine.heard(request);
        assert.deepEqual([whole.pending, whole.text(null)], [false, "It is noon. It was noon before. Nothing changed."],
            "a reply Audio played out was heard whole, with no report");
        assert.equal(say(w, "Late words."), true);
        await respond("resp_fourth", true);
        const later = w.engine.heard(request);
        assert.deepEqual([later.pending, later.text(null), later.text(report(720))],
            [true, "It is noon. It was noon before. Nothing changed.", "It is noon. It was noon before. Nothing changed. Late words."],
            "a later reply of the same request adds to what played out");
        heard(conn, "item_user_2", "And now?");
        await until(() => w.delegations.length === 2, "a new request arrives while the old reply plays");
        const second = w.delegations[1].delegation;
        assert.equal(w.engine.heard(request), null, "the replaced request has no account");
        assert.equal(w.engine.heard(second).text(report(48000)), "", "the old request's responses are not the new one's");
        w.dispatch("interrupt");
        assert.equal(w.engine.heard(second), null, "an interruption drops the account it read");
        heard(conn, "item_user_3", "Next.");
        await until(() => w.delegations.length === 3, "a request follows the interruption");
        assert.equal(w.engine.heard(w.delegations[2].delegation).pending, false, "a flushed reply is no longer at the speaker");
        assert.equal(w.state.fault.kind, "none");
    }

    // The session has no close event: user close and lease loss close the socket,
    // and the next Talk opens a new session at once.
    async function closing(kit, P = REALTIME) {
        // Realtime's connection waits out the unanswered input's
        // transcription after a close, never after lease loss.
        const { w, conn } = await running(kit, { protocol: P });
        w.dispatch("close");
        if (P === REALTIME) w.clock.advance(RESPONSE_WAIT);
        await until(() => conn.ended, "user close closes the socket");
        assert.deepEqual([w.state.speech.kind, w.state.fault.kind], ["closed", "none"]);
        const lease = await running(kit, { protocol: P });
        lease.w.runner.close();
        await until(() => lease.conn.ended, "lease loss closes the socket");
        // The engine releases the port itself when it ends a conversation.
        const ended = await running(kit, { protocol: P });
        ended.w.engine.port.release({ wait: true });
        if (P === REALTIME) ended.w.clock.advance(RESPONSE_WAIT);
        await until(() => ended.conn.ended, "the conversation's end closes the socket");
        const again = rig(kit, { holdToTalk: false, protocol: P });
        for (let index = 0; index < 2; index++) {
            again.clock.advance(300);
            again.dispatch("talk-down");
            const opened = await main.accept(again);
            await P.start(opened);
            P.go(opened);
            again.sink.write(Buffer.alloc(960));
            await opened.event(APPEND);
            again.clock.advance(300);
            again.dispatch("close");
            await until(() => opened.ended, "Close releases the voice");
        }
        assert.equal(again.state.fault.kind, "none", "a closed session leaves the next one free to open");
    }

    async function captions(kit) {
        const { w, conn } = await conversing(kit);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        conn.play("reply-old");
        conn.play("done-old");
        assert.equal(say(w, "Nothing changed."), true);
        await conn.event(SPEAK);
        conn.play("reply-new");
        const long = script("reply-new", -1);
        long.delta = "x\u0007".repeat(2500);
        conn.send(long);
        conn.play("done-new");
        conn.play("turn-next");
        await until(() => w.delegations.length === 2, "captions reach the wire");
        const reply = "It is noon. Nothing changed." + "x ".repeat(2500);
        assert.deepEqual(w.transcripts, [
            { role: "user", text: "What is", stage: "partial", rev: 1 },
            { role: "user", text: "What is the time?", stage: "partial", rev: 2 },
            { role: "user", text: "What is the time?", stage: "final", rev: 3 },
            { role: "assistant", text: "It is noon.", stage: "partial", rev: 4 },
            { role: "assistant", text: "It is noon. Nothing changed.", stage: "partial", rev: 5 },
            { role: "assistant", text: reply.slice(0, 4096), stage: "partial", rev: 6 },
            { role: "assistant", text: reply.slice(0, 4096), stage: "final", rev: 7 },
            { role: "assistant", text: reply.slice(4096), stage: "partial", rev: 8 },
            { role: "assistant", text: reply.slice(4096), stage: "final", rev: 9 },
            { role: "user", text: "Stop.", stage: "partial", rev: 10 },
            { role: "user", text: "Stop. What changed?", stage: "partial", rev: 11 },
            { role: "user", text: "Stop. What changed?", stage: "final", rev: 12 }
        ]);
        heard(conn, "item_user_3", "No partial came.");
        await until(() => w.delegations.length === 3, "a turn with no partial arrives");
        assert.deepEqual(w.transcripts.slice(12), [{ role: "user", text: "No partial came.", stage: "final", rev: 13 }],
            "a turn with no open caption gets its caption whole");
        // Two turns overlap: the second one's partial text arrives before the
        // first one's transcript. Each turn's caption closes once, whole.
        part(conn, "item_a", "One");
        part(conn, "item_b", "Two");
        heard(conn, "item_a", "One.");
        part(conn, "item_b", " more");
        heard(conn, "item_b", "Two more");
        await until(() => w.delegations.length === 5, "both overlapping turns arrive");
        assert.deepEqual(w.userOrigins.slice(-5), ["item_a", "item_b", "item_a", "item_b", "item_b"].map(item => w.speechOpens[0].op + ":" + item),
            "each partial and final retains the input identity used by its own delegation");
        assert.deepEqual(w.transcripts.slice(13), [
            { role: "user", text: "One", stage: "partial", rev: 14 },
            { role: "user", text: "Two", stage: "partial", rev: 15 },
            { role: "user", text: "One.", stage: "final", rev: 16 },
            { role: "user", text: "Two more", stage: "partial", rev: 17 },
            { role: "user", text: "Two more", stage: "final", rev: 18 }
        ]);
        assert.equal(w.state.fault.kind, "none");
        quiet(w, conn);
    }

    async function emptyCaptionAtClose(kit) {
        for (const holdToTalk of [true, false]) {
            const { w, conn } = await starting(kit, { holdToTalk });
            w.clock.advance(TAP);
            REALTIME.go(conn);
            w.sink.write(Buffer.alloc(4800, 5));
            await conn.event(APPEND);
            assert.equal(w.sink.endInput(), true);
            await nativeEnd(conn);
            conn.nativeSend({ ...script("turn"), item_id: "withdrawn" });
            conn.nativeSend({ ...script("turn-early", 0), item_id: "withdrawn", delta: "Provisional words" });
            await until(() => w.transcripts.length === 1, "the identified provisional caption is visible");
            w.dispatch(holdToTalk ? "talk-up" : "talk-down");
            await until(() => w.state.capture.kind === "closed", "the recording closes with the result outstanding");
            conn.nativeSend({ ...script("input-empty"), item_id: "withdrawn", transcript: "" });
            await until(() => w.state.conversation.kind === "ended", "empty final ends this call");
            assert.deepEqual(w.transcripts.map(row => [row.stage, row.text]),
                [["partial", "Provisional words"], ["final", ""]], "History receives the retraction before Close");
            assert.ok(w.captionOrigins[0].endsWith(":withdrawn"));
            assert.equal(w.captionOrigins[1], w.captionOrigins[0]);
            assert.deepEqual(w.delegations, []);
        }
    }

    // An item's partial text can arrive before input_audio_buffer.committed
    // names the item (turn-early). It waits for the acknowledgement, opens
    // the turn's caption there, and the caption closes as the completed
    // transcript, which differs here from the partial text. Stop's discarded
    // input shows none of it.
    async function earlyCaptions(kit) {
        const { w, conn } = await conversing(kit, { thinking: true });
        const shown = w.transcripts.length;
        const early = (index, item) => conn.nativeSend({ ...script("turn-early", index), item_id: item });
        const speak = async fill => {
            await until(() => w.state.capture.kind === "closed", "the preceding recorder closes before fresh input");
            w.dispatch("talk-down");
            // Talk sends a native clear. Join that frame before microphone input.
            await conn.sync();
            w.clock.advance(TAP);
            w.sink.write(Buffer.alloc(4800, fill));
            await conn.event(APPEND);
        };
        await speak(5);
        early(0, "item_early");
        early(1, "item_early");
        await conn.sync();
        assert.equal(w.transcripts.length, shown, "text of an unacknowledged item waits for its capture");
        w.dispatch("talk-up");
        await nativeEnd(conn);
        early(2, "item_early");
        await conn.sync();
        const acknowledged = w.transcripts.slice(shown);
        early(3, "item_early");
        early(4, "item_early");
        await until(() => w.delegations.length === 2 || w.state.fault.kind !== "none", "the early turn reaches the brain");
        // The overseer's before reading (VGS-2667 on 575727678): the brain
        // got the whole sentence and the row closed as the words after the
        // acknowledgement alone.
        assert.equal(w.delegations.at(-1).text, "Check with main brain tonight.", "the brain receives the full transcript");
        assert.deepEqual({ check: "early-caption-final",
            final: w.transcripts.slice(shown).filter(row => row.stage === "final").map(row => row.text) },
        { check: "early-caption-final", final: ["Check with main brain tonight."] }, "the row closes as the completed transcript");
        assert.deepEqual(acknowledged, [{ role: "user", text: "check with main brain", stage: "partial", rev: shown + 1 }],
            "the acknowledgement shows the text held for its item as the turn's partial caption");
        assert.deepEqual(w.transcripts.slice(shown), [
            { role: "user", text: "check with main brain", stage: "partial", rev: shown + 1 },
            { role: "user", text: "check with main brain tonight", stage: "partial", rev: shown + 2 },
            { role: "user", text: "Check with main brain tonight.", stage: "final", rev: shown + 3 }
        ], "the turn's caption closes as its completed transcript");
        // Two local ends, then two items whose deltas arrive in reverse
        // commit order. One completes empty, the other corrects its first
        // word after its preview has exceeded the wire's caption bound.
        await speak(6);
        assert.equal(w.sink.endInput(), true);
        await nativeEnd(conn);
        w.sink.write(Buffer.alloc(4800, 7));
        await conn.event(APPEND);
        assert.equal(w.sink.endInput(), true);
        await nativeEnd(conn);
        const before = w.transcripts.length;
        const delta = (item, text) => conn.nativeSend({ ...script("turn-early", 0), item_id: item, delta: text });
        const complete = (item, text) => conn.nativeSend({ ...script("turn-early", 4), item_id: item, transcript: text });
        delta("second", "maybe");
        delta("first", "first words");
        early(2, "first");
        early(2, "second");
        await conn.sync();
        assert.deepEqual(w.transcripts.slice(before).map(row => [row.text, row.stage]), [["first words", "partial"], ["maybe", "partial"]]);
        const origins = w.captionOrigins.slice(before);
        assert.deepEqual(origins, ["first", "second"].map(item => w.state.speech.op + ":" + item));
        delta("first", "x".repeat(5000));
        complete("second", "");
        const corrected = "Corrected " + "y".repeat(4096);
        complete("first", corrected);
        await conn.sync();
        const finals = w.transcripts.slice(before).flatMap((row, i) => row.stage === "final" ? [[w.captionOrigins[before + i], row.text]] : []);
        assert.deepEqual(finals, [[origins[1], ""], [origins[0], corrected.slice(0, 4096)], [origins[0], corrected.slice(4096)]],
            "only the empty item's preview is withdrawn and every final segment comes from the completed transcript");
        assert.equal(w.delegations.at(-1).text, corrected);
        const beforeStop = [w.transcripts.length, w.delegations.length];
        w.sink.write(Buffer.alloc(4800, 8));
        await conn.event(APPEND);
        assert.equal(w.sink.endInput(), true);
        await nativeEnd(conn);
        // Text at the bound: Stop must drop it for the next item's to fit.
        conn.nativeSend({ ...script("turn-early", 0), item_id: "item_stopped", delta: "x".repeat(TURN) });
        await conn.sync();
        w.dispatch("stop");
        assert.deepEqual(await conn.event("input_audio_buffer.clear"), { type: "input_audio_buffer.clear" });
        conn.nativeSend({ type: "input_audio_buffer.cleared", event_id: "evt_early_cleared" });
        for (const index of [0, 2, 3, 4]) early(index, "item_stopped");
        await conn.sync();
        assert.equal(w.state.fault.kind, "none", "Stop drops the text it held");
        assert.deepEqual([w.transcripts.length, w.delegations.length], beforeStop,
            "discarded input shows no caption and reaches no brain");
        quiet(w, conn);
    }

    // An interrupted reply already playing: the words not yet asked for are
    // dropped, and the rest of the interrupted response never plays.
    async function interruptPlaying(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        const stale = w.delegations[0].delegation;
        assert.equal(say(w, "It is noon."), true);
        assert.equal(say(w, "It was noon before."), true);
        await conn.event(SPEAK);
        conn.play("reply-old");
        await until(() => bytes(w, 0x11) === 1440, "the old reply plays");
        w.dispatch("talk-down");
        assert.equal(w.flushes, 1);
        assert.equal(w.state.playback.kind, "idle");
        assert.equal(w.engine.commentary(stale, kit.Policy.item("Late words.", ["speech"])), false, "an interrupted request takes no more words");
        conn.play("late-old");
        conn.play("done-old");
        conn.play("turn-next");
        await until(() => w.delegations.length === 2, "the new turn arrives");
        assert.equal(conn.count(SPEAK), 1, "the words waiting behind the interrupted response never leave");
        assert.equal(w.played.filter(item => item.flush === 1).length, 0, "no audio of the interrupted response after the flush");
        assert.equal(w.state.speech.reply.kind, "none");
        assert.equal(say(w, "Nothing changed."), true);
        assert.equal(words(await conn.event(SPEAK)), "Nothing changed.");
        conn.play("reply-new");
        w.dispatch("talk-up");
        await until(() => bytes(w, 0x22) === 1440, "the reply to the new turn plays");
        assert.equal(bytes(w, 0x11), 1440);
        assert.equal(w.state.fault.kind, "none", "no cancel met a finished response");
    }

    // A reply still queued behind a held talk key is dropped whole.
    async function interruptQueued(kit, P = REALTIME) {
        const { w, conn } = await heldTurn(kit, { protocol: P });
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        conn.play("reply-old");
        conn.play("done-old");
        await until(() => w.state.speech.reply.kind === "waiting", "the reply waits behind the held key");
        assert.equal(w.state.capture.kind, "open", "half duplex: a reply never cuts off held talk");
        w.dispatch("interrupt");
        assert.equal(w.state.speech.reply.kind, "none");
        w.dispatch("talk-up");
        await turn();
        assert.equal(w.state.playback.kind, "idle", "the interruption cleared the queue");
        await capUser(w, conn, P, "Fresh request", "queue_next");
        assert.equal(say(w, "Nothing changed."), true);
        await conn.event(SPEAK);
        conn.play("reply-new");
        await until(() => bytes(w, 0x22) === 1440, "the next reply plays");
        assert.equal(bytes(w, 0x11), 0, "no queued audio of the interrupted reply plays");
    }

    // Each fault row: [name, stage, act, reason]. A caption after the act
    // reaches the wire only when the act did not fault, so a red row is quick.
    const completed = change => conn => conn.raw(off("turn", change, -1));
    const audio = change => conn => conn.raw(off("reply-old", change, 1));
    const rows = [
        ["error", running, conn => conn.play("error"), "live=server-error type=invalid_request_error code=unknown_parameter"],
        ["response-failed", speaking, conn => conn.play("failed"), "live=response status=failed type=server_error code=inference_error"],
        ["response-incomplete", speaking, conn => {
            const event = script("failed");
            Object.assign(event.response, { status: "incomplete", status_details: { type: "incomplete", reason: "content_filter" } });
            conn.send(event);
        }, "live=response status=incomplete reason=content_filter"],
        // The schema lets the code be null; a code that is not a short identifier could carry provider text.
        ["error-null-code", running, conn => conn.send({ ...script("error"), error: { ...script("error").error, code: null } }),
            "live=server-error type=invalid_request_error code=unrecognized"],
        ["error-text-code", running, conn => conn.send({ ...script("error"), error: { ...script("error").error, code: PRIVATE + " here" } }),
            "live=server-error type=invalid_request_error code=unrecognized"],
        ["transcription-failed", running, conn => conn.play("transcription-failed"), "live=transcription code=audio_unintelligible"],
        ["function-call", running, conn => conn.play("function-call"), "live=event type=response.function_call_arguments.done"],
        ["unrequested", running, conn => conn.raw(JSON.stringify({ type: "conversation.item.truncated", event_id: "e",
            item_id: "item_x", content_index: 0, audio_end_ms: 100 })), "live=event type=conversation.item.truncated"],
        ["unasked-response", running, conn => conn.send(script("reply-old")), "live=event-order"],
        ["second-response", speaking, conn => conn.send(script("reply-new")), "live=event-order"],
        ["other-response", speaking, conn => conn.send(script("reply-new", 1)), "live=event-order"],
        ["item-id", running, completed(event => ({ ...event, item_id: "" })), "live=frame-shape"],
        ["item-id-type", running, completed(event => ({ ...event, item_id: 0 })), "live=frame-shape"],
        ["item-id-size", running, completed(event => ({ ...event, item_id: "x".repeat(513) })), "live=frame-shape"],
        ["transcript-shape", running, completed(event => ({ ...event, transcript: 7 })), "live=frame-shape"],
        ["turn-size", running, completed(event => ({ ...event, transcript: "x".repeat(TURN + 1) })), "live=turn-size"],
        ["partial-shape", running, conn => conn.raw(off("turn", event => ({ ...event, delta: 7 }), 1)), "live=frame-shape"],
        ["early-partial-size", running, conn => {
            for (const [item, length] of [["first", TURN / 2], ["second", TURN / 2 + 1]])
                conn.raw(off("turn-early", event => ({ ...event, item_id: item, delta: "x".repeat(length) })));
        }, "live=turn-size"],
        ["words-shape", speaking, conn => conn.raw(off("reply-old", event => ({ ...event, delta: 7 }), -1)), "live=frame-shape"],
        ["json", running, conn => conn.raw("{"), "live=frame-json"],
        ["binary", running, conn => conn.raw(Buffer.from([1, 2]), 2), "live=frame-binary"],
        ["frame-size", running, conn => conn.raw("x".repeat(FRAME + 1)), "live=frame-size"],
        ["shape", running, conn => conn.raw("[1]"), "live=frame-shape"],
        ["odd-audio", speaking, audio(event => ({ ...event, delta: "AAAA" })), "live=output-audio"],
        // Lenient base64 decodes this to four bytes; only the strict pattern refuses it.
        ["not-base64", speaking, audio(event => ({ ...event, delta: "AAAAAA=A" })), "live=output-audio"],
        ["created-twice", running, conn => { conn.play("created"); conn.play("updated"); }, "live=event-order"],
        ["updated-twice", running, conn => conn.play("updated"), "live=event-order"],
        ["reset", running, conn => conn.socket.destroy(), "live=disconnected code=1006"],
        ["format", starting, conn => conn.raw(off("updated", event => {
            event.session.audio.output.format.rate = 16000;
            return event;
        })), "live=format"],
        ["updated-shape", starting, conn => conn.raw(off("updated", event => ({ ...event, session: { type: "realtime" } }))),
            "live=frame-shape"],
        ["expiry-type", starting, conn => conn.raw(off("updated", event => {
            event.session.expires_at = "120";
            return event;
        })), "live=frame-shape"],
        ["expiry-negative", starting, conn => conn.raw(off("updated", event => {
            event.session.expires_at = -1;
            return event;
        })), "live=frame-shape"],
        ["early-audio", starting, conn => conn.send(script("reply-old", 1)), "live=event-order"],
        ["early-turn", starting, conn => conn.nativeSend(script("turn", -1)), "live=event-order"],
        ["early-update", connecting, conn => conn.play("updated"), "live=event-order"]
    ];
    async function failures(kit, only = null) {
        const selected = rows.filter(([name]) => only === null || name === only);
        assert.ok(selected.length > 0, "fault row " + only);
        for (const [name, stage, act, reason] of selected) {
            const { w, conn } = await stage(kit);
            const delegations = w.delegations.length;
            act(conn, w);
            if (stage === connecting) conn.play("created");
            if (stage !== running && stage !== speaking) conn.play("updated");
            await conn.sync();
            fault(w, reason);
            assert.equal(w.state.speech.kind, "closed", name + " releases the session");
            assert.equal(w.state.conversation.kind, "ended", name + " ends the conversation: no silent provider switch");
            assert.deepEqual([w.delegations.length, w.tools], [delegations, 0], name + " reaches no brain and no action");
            // The connection waits out the usage the stage left owed.
            w.clock.advance(RESPONSE_WAIT);
            await until(() => conn.ended, name + " closes the socket");
            quiet(w, conn);
        }
    }

    // Every documented event the session causes and the engine does not read.
    async function unread(kit) {
        const { w, conn } = await speaking(kit);
        conn.play("unread");
        const frame = JSON.stringify({ type: "rate_limits.updated", event_id: "e", rate_limits: [], pad: "" });
        conn.raw(frame.replace('"pad":""', '"pad":"' + "m".repeat(FRAME - frame.length) + '"'));
        heard(conn, "item_bound", "x".repeat(TURN));
        await until(() => w.delegations.length === 2 || w.state.fault.kind === "voice-connection", "the unread events are judged");
        assert.equal(w.state.fault.kind, "none", "unread events, a 1 MiB frame and a turn at its bound are kept");
    }

    // The door refuses the redirect, so the key reaches no second origin.
    async function redirect(kit) {
        const w = rig(kit, { redirect: true });
        w.dispatch("talk-down");
        await until(() => w.state.fault.kind === "voice-connection", "a redirect ends the conversation");
        fault(w, "live=disconnected code=1006");
        assert.deepEqual(main.redirected.filter(id => id === String(w.id)), [String(w.id)], "the provider answered with a redirect");
        await turn();
        assert.equal([...main.conns, ...other.conns].filter(conn => conn.rig === String(w.id)).length, 0, "no connection follows the redirect");
        assert.equal(w.state.conversation.kind, "ended");
        quiet(w);
    }

    async function startTimeout(kit) {
        const { w, conn } = await connecting(kit);
        await elapse(w, 19999);
        assert.equal(w.state.fault.kind, "none");
        w.clock.advance(1);
        fault(w, "live=start-timeout");
        await until(() => conn.ended, "start timeout closes the socket");
    }

    // A response that never ends would hold every later word.
    async function responseTimeout(kit, P = REALTIME) {
        const { w, conn } = await speaking(kit, { protocol: P });
        await elapse(w, 29999);
        assert.equal(w.state.fault.kind, "none");
        w.clock.advance(1);
        fault(w, "live=response-timeout");
        if (P === REALTIME) w.clock.advance(RESPONSE_WAIT);
        await until(() => conn.ended, "a response that never ends closes the socket");
    }

    async function responseEnded(kit, P = REALTIME) {
        const { w, conn } = await speaking(kit, { protocol: P });
        P.chunk(conn, 1440, 0x11);
        P.end(conn);
        await conn.sync();
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the completed response plays out");
        await elapse(w, 31000);
        assert.deepEqual([conn.ended, w.state.fault.kind], [false, "none"], "a completed response leaves no response timeout");
        w.dispatch("close");
    }

    async function keys(kit) {
        const looked = lookups();
        const elsewhere = rig(kit, { key: "elsewhere" });
        elsewhere.dispatch("talk-down");
        fault(elsewhere, "net=key-origin");
        assert.equal(lookups(), looked, "a key bound to another origin is refused before any lookup");
        assert.equal(elsewhere.state.conversation.kind, "ended");
        const missing = rig(kit, { key: null });
        missing.dispatch("talk-down");
        fault(missing, "live=no-key");
        await turn();
        const own = [elsewhere.id, missing.id].map(String);
        assert.equal([...main.conns, ...other.conns].filter(conn => own.includes(conn.rig)).length, 0, "no connection without a usable key");
        quiet(elsewhere);
    }

    async function release(kit) {
        const { w, conn } = await starting(kit);
        conn.play("updated");
        w.sink.write(Buffer.alloc(960, 5));
        await until(() => w.state.fault.kind === "voice-connection", "a withheld frame faults");
        fault(w, "live=release-withhold");
        await until(() => conn.ended, "the withheld session closes");
        assert.equal(conn.count(APPEND), 0, "a withheld frame writes nothing");
    }

    async function releaseConnect(kit) {
        const w = rig(kit);
        w.dispatch("talk-down");
        fault(w, "live=release-withhold");
        await turn();
        assert.equal(main.conns.filter(conn => conn.rig === String(w.id)).length, 0, "a withheld connection opens no socket");
    }

    // The full opening fits; it leaves after session.updated in order, ahead
    // of later words, without meeting the send backlog.
    async function opening(kit, P = REALTIME) {
        const { w: early } = await starting(kit, { protocol: P });
        for (let sent = 0; sent < OPENING; sent += 48000) early.sink.write(Buffer.alloc(48000));
        assert.equal(early.state.fault.kind, "none", "20 s of opening words fit");
        early.sink.write(Buffer.alloc(2));
        fault(early, "live=input-overflow");
        const { w, conn } = await starting(kit, { protocol: P });
        const opened = Buffer.concat(Array.from({ length: 20 }, (_, index) => Buffer.alloc(48000, index + 1)));
        for (let offset = 0; offset < opened.length; offset += 48000) w.sink.write(opened.subarray(offset, offset + 48000));
        P.go(conn);
        await conn.event(APPEND);
        assert.equal(w.state.fault.kind, "none", "the opening leaves behind the socket's backpressure");
        w.sink.write(Buffer.alloc(960, 0x7f));
        // A frame of one value resamples to the same value: the bytes the
        // provider takes, in order.
        const all = Buffer.concat([...Array.from({ length: 20 }, (_, index) => Buffer.alloc(48000 * P.rate, index + 1)), Buffer.alloc(960 * P.rate, 0x7f)]);
        const deadline = Date.now() + 2000;
        while (P.sent(conn).length < all.length && w.state.fault.kind === "none") {
            assert.ok(Date.now() < deadline, "the opening drains");
            w.clock.advance(100);
            await new Promise(resolve => setTimeout(resolve, 2));
        }
        assert.equal(w.state.fault.kind, "none", "the full opening never meets the send backlog");
        assert.ok(P.sent(conn).equals(all), "every opening byte leaves once, in order, before later words");
    }

    async function releaseLifetime(kit, P = REALTIME) {
        const { w, conn } = await starting(kit, { synchronousClose: true, protocol: P });
        w.sink.write(Buffer.alloc(OPENING + 2));
        fault(w, "live=input-overflow");
        assert.equal(w.state.speech.kind, "closed", "released speech closes once");
        await until(() => conn.ended, "overflow closes its transport");
        w.clock.advance(20000);
        fault(w, "live=input-overflow");
        assert.equal(w.state.conversation.kind, "ended", "released callbacks cannot restore the session");
    }

    // One response at a time, each bounded, and the next only once playback
    // has drained the reply: a response's audio cannot be paused.
    async function pacing(kit, P = REALTIME) {
        const { w, conn } = await heldTurn(kit, { protocol: P });
        const long = "word ".repeat(119) + "end.";
        assert.equal(say(w, long), true);
        assert.equal(say(w, "It is noon."), true);
        const first = await conn.event(SPEAK);
        await turn();
        assert.equal(conn.count(SPEAK), 1, "the next words wait for the response in flight");
        assert.ok([...words(first)].length <= 240 && long.startsWith(words(first)), "one response carries a bounded part of a long sentence");
        P.begin(conn);
        for (let index = 0; index < 2; index++) P.chunk(conn, 65536);
        conn.play("done-old");
        await conn.sync();
        await elapse(w, 1000);
        assert.equal(conn.count(SPEAK), 1, "the next words wait while the reply still holds its audio");
        w.dispatch("talk-up");
        await until(() => w.played.length > 0, "the waiting reply plays");
        w.clock.advance(100);
        const second = await conn.event(SPEAK);
        assert.equal(words(first) + words(second), long.slice(0, (words(first) + words(second)).length), "the sentence continues in order");
        const queue = kit.Policy.item("x".repeat(65536), ["speech"]);
        assert.throws(() => w.engine.commentary(w.delegations[0].delegation, queue), { message: "jarvis: live=speech-queue" },
            "words past the queue's bound are refused");
    }

    async function replyQueue(kit, P = REALTIME) {
        const { w, conn } = await heldTurn(kit, { protocol: P });
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        P.begin(conn);
        for (let index = 0; index < 19; index++) P.chunk(conn, 65536);
        await conn.sync();
        assert.equal(w.state.fault.kind, "none", "a queue under the playback allowance is kept");
        for (let index = 0; index < 2; index++) P.chunk(conn, 65536);
        await until(() => w.state.fault.kind === "voice-connection", "past the allowance the reply faults");
        fault(w, "live=output-overflow");
    }

    async function backlog(kit, P = REALTIME) {
        const { w, conn } = await running(kit, { protocol: P });
        heard(conn, "item_backlog", "Speak.");
        await until(() => w.delegations.length === 1, "the turn reaches the brain");
        w.backlog = BACKLOG;
        assert.equal(say(w, "First."), true);
        await conn.event(SPEAK);
        assert.equal(w.state.fault.kind, "none", "a send backlog at the bound is kept");
        P.begin(conn);
        P.end(conn);
        await conn.sync();
        w.backlog = BACKLOG + 1;
        say(w, "Second.");
        fault(w, "live=send-backlog");
    }

    async function stopReplacement(w, complete) {
        // Gemini's replaced reply already handed real PCM to the player.
        // End its reply gap and wait for the player's own receipt.
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle" && w.state.speech.reply.kind === "none",
            "the replaced reply drains before Stop");
        const { gen, op } = w.delegations.at(-1);
        assert.deepEqual([w.state.turn.kind, w.state.turn.gen, w.state.turn.op], ["thinking", gen, op],
            "the replacement request owns the current brain turn");
        if (complete) {
            w.dispatch("brain-done", { gen, op });
            assert.deepEqual([w.state.turn.kind, w.state.playback.kind, w.state.speech.reply.kind],
                ["none", "idle", "none"], "the completed replacement has no pending speech");
            const before = JSON.parse(JSON.stringify(w.state));
            w.dispatch("stop");
            assert.deepEqual(JSON.parse(JSON.stringify(w.state)), { ...before, stops: before.stops + 1 },
                "idle Stop revokes forwarding and preserves the open call");
        } else {
            w.dispatch("stop");
            assert.equal(say(w, "Late words."), false, "stopped work speaks no late words");
        }
        assert.equal(w.tools, 0);
    }

    async function delegation(kit, complete = false) {
        const { w, conn } = await conversing(kit, { thinking: true });
        const task = w.delegations[0];
        heard(conn, "item_blank", " ");
        const before = w.transcripts.length;
        await conn.sync();
        assert.deepEqual([w.delegations.length, w.transcripts.length], [1, before], "a blank turn reaches no brain and no caption");
        assert.equal(w.engine.commentary("stale", kit.Policy.item("Stale words.", ["speech"])), false);
        assert.equal(say(w, "It is noon."), true);
        assert.equal(say(w, "It was noon before."), true);
        await conn.event(SPEAK);
        conn.send(script("reply-old"));
        conn.play("turn-next");
        await until(() => w.delegations.length === 2, "a new turn uses new identity");
        assert.equal(w.delegations[1].delegation, "item_user_2");
        conn.play("done-old");
        await conn.sync();
        // The engine sends any further response while it reads done-old, before
        // the barrier. Count the released frame at the engine rather than waiting
        // for the fixture server's separate read of it.
        const spoken = w.judged.filter(item => item.content.startsWith(JSON.stringify({ type: SPEAK }).slice(0, -1)));
        assert.equal(spoken.length, 1, "words waiting for a replaced request never leave");
        assert.equal(w.engine.commentary(task.delegation, kit.Policy.item("Old words.", ["speech"])), false, "a replaced request takes no more words");
        await stopReplacement(w, complete);
    }

    async function speechProvenance(kit, P = REALTIME) {
        const { w, conn } = await running(kit, { protocol: P });
        const phrase = "Scroll down.";
        P.turn(conn, phrase);
        await until(() => w.delegations.length === 1, "native input reaches the brain port");
        assert.deepEqual([w.delegations[0].text, w.delegations[0].spoken], [phrase, true],
            "Session marks an accepted duplex input transcript as speech");

        assert.equal(say(w, phrase), true);
        await conn.event(P.SPEAK);
        P.begin(conn);
        P.chunk(conn, 4800);
        P.said(conn, phrase);
        P.end(conn);
        await conn.sync();
        await until(() => w.transcripts.some(item => item.role === "assistant" && item.text === phrase),
            "the voice's output arrives as an assistant caption");
        assert.equal(w.delegations.length, 1, "the identical assistant phrase reaches no user turn");
    }

    async function violations(kit, P = REALTIME) {
        const { w, conn } = await conversing(kit, { protocol: P });
        const counts = () => w.logs.filter(line => line.startsWith("jarvis: live=violations counts="))
            .map(line => JSON.parse(line.split("counts=")[1]));
        const reply = text => P.said(conn, text);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(SPEAK);
        P.begin(conn);
        reply("Visit https://example.com.");
        conn.play("done-old");
        conn.play("turn-next");
        await until(() => w.delegations.length === 2, "the next turn closes the reply's caption");
        assert.equal(counts().length, 1, "the closed caption is counted once");
        assert.equal(counts()[0].url, 1);
        assert.equal(say(w, "Nothing changed."), true);
        await conn.event(SPEAK);
        P.begin(conn);
        reply("Use **bold**.");
        await until(() => w.transcripts.some(item => item.text.includes("bold")), "the second reply's words arrive");
        w.dispatch("stop");
        assert.equal(counts().length, 2, "teardown counts the open caption");
        assert.equal(counts()[1].markdown, 4);
        assert.equal(w.logs.some(line => line.includes("example.com") || line.includes("bold")), false);
    }

    // The native programs are the same fixtures their own adapter suites run.
    function pauseBrain(provider, root, victim) {
        const account = path.join(process.env.HOME, "." + provider);
        const standin = path.join(process.env.JARVIS_TEST_ROOT, "standins", provider);
        const ready = path.join(root, "answer-ready");
        const fixture = path.join(tree, "scripts/fixtures/jarvis-" + provider);
        const state = process.env.XDG_STATE_HOME;
        // Both native fixtures append while the trace reads. Only the newline
        // commits a record, even if the last fragment already parses.
        const logs = file => fs.existsSync(file)
            ? fs.readFileSync(file, "utf8").split("\n").slice(0, -1).map(JSON.parse) : [];
        fs.mkdirSync(account);
        let prompts, cleanup;
        if (provider === "claude") {
            const stub = fs.readFileSync(path.join(fixture, "claude"), "utf8");
            const call = 'const answer = await request(mcp.get(name), "tools/call", { name: step.tool, arguments: step.arguments });';
            assert.equal(stub.split(call).length, 2);
            // Claude interrupts the old tool request with its turn. The
            // fixture otherwise awaits the stale bridge result before it
            // services a later prompt.
            fs.writeFileSync(standin, stub.replace(call, 'const answer = await Promise.race(['
                + 'request(mcp.get(name), "tools/call", { name: step.tool, arguments: step.arguments }),'
                + 'new Promise(resolve => { current.wake = () => resolve(null); })]); if (answer === null) return;'),
            { mode: 0o700, flag: "wx" });
            fs.writeFileSync(path.join(account, "script.json"), JSON.stringify({ tree, turns: [
                [{ tool: "files_delete", arguments: { path: victim } }],
                [{ stream: [" "], hold: ready }, { text: "Current answer." }]
            ] }));
            prompts = () => logs(path.join(account, "events.jsonl")).filter(row => row.kind === "input" && row.value.type === "user")
                .map(row => JSON.stringify(row.value.message.content));
            cleanup = [];
        } else {
            const stub = fs.readFileSync(path.join(fixture, "codex-stub.js"), "utf8");
            const step = "        else if (step.interrupt)";
            assert.equal(stub.split(step).length, 2);
            fs.writeFileSync(standin, stub.replace(step, '        else if (step.hold) {\n'
                + '            while (!fs.existsSync(step.hold)) await new Promise(resolve => setTimeout(resolve, 5));\n'
                + "        }\n" + step), { mode: 0o700, flag: "wx" });
            cleanup = ["codex-recorded.ndjson", "codex-scenario.json", "codex-calls", "codex-log"].map(name => path.join(state, name));
            fs.copyFileSync(path.join(fixture, "recorded.ndjson"), cleanup[0]);
            const item = { type: "fileChange", id: "old_patch", changes: [{ path: victim, kind: { type: "add" }, diff: "+fixture\n" }], status: "inProgress" };
            const scope = { threadId: "$THREAD", turnId: "$TURN" };
            fs.writeFileSync(cleanup[1], JSON.stringify({ turns: [
                [{ notify: "item/started", params: { ...scope, startedAtMs: 1, item } },
                    { request: "item/fileChange/requestApproval", params: { ...scope, itemId: item.id, startedAtMs: 1 } }],
                [{ hold: ready }, { notify: "item/agentMessage/delta", params: { ...scope, itemId: "answer", delta: "Current answer." } },
                    { complete: "completed" }]
            ] }));
            prompts = () => logs(cleanup[3]).filter(row => row.direction === "in" && row.message.method === "turn/start")
                .map(row => JSON.stringify(row.message.params.input));
        }
        return { account, prompts, release: () => fs.writeFileSync(ready, ""), close() {
            fs.rmSync(account, { recursive: true });
            for (const file of [standin, ...cleanup]) fs.rmSync(file, { force: true });
        } };
    }

    async function pauseTrace({ P, conn, offset, root, server, messages, last, wait, scenario, victim, rows, native, send }) {
        const first = scenario.longScroll ? "scroll down to the part about prices" : "This is a test.";
        const second = "Please ask my main Jarvis what time it is on his computer, and tell me his answer.";
        const firstEnd = 500;
        const secondStart = firstEnd + scenario.pause;
        const pressing = scenario.pressMs !== undefined;
        const secondEnd = secondStart + (pressing ? 120 : 400);
        const split = scenario.pause === 1500;
        const floor = 1220;
        const pcmFile = path.join(root, "pcm");
        const captureLog = path.join(root, "capture");
        const outputLog = path.join(root, "first-output");
        const playback = path.join(process.env.HOME, "playback-bytes");
        const at = time => {
            assert.ok(time >= Number(fs.readFileSync(offset, "utf8")), "the trace clock only advances");
            // Writing in place empties the file first, and the daemon can read that instant as time 0.
            fs.writeFileSync(offset + ".next", String(time));
            fs.renameSync(offset + ".next", offset);
        };
        const ends = () => conn.events.filter(event => P === REALTIME ? event.type === "input_audio_buffer.commit"
            : event.realtimeInput?.audioStreamEnd === true).length;
        const read = file => fs.existsSync(file) ? fs.readFileSync(file) : Buffer.alloc(0);
        const offer = (time, ms, spoken) => {
            at(time);
            const wave = Buffer.alloc(4);
            const level = typeof spoken === "number" ? spoken : spoken ? 4096 : 0;
            wave.writeInt16LE(level, 0);
            wave.writeInt16LE(-level, 2);
            const pcm = Buffer.alloc(PCM_RATE * 2 * ms / 1000, wave);
            // The former alternating samples drove the level gate but
            // contained no pitch. Give the overlap its own voiced syllable.
            if (spoken === true && (split || scenario.relay)) {
                for (let i = 0; i < pcm.length / 2; ++i) {
                    const phase = 2 * Math.PI * 150 * i / PCM_RATE;
                    pcm.writeInt16LE(Math.round(level * (Math.sin(phase) + 0.3 * Math.sin(2 * phase))), i * 2);
                }
            }
            fs.writeFileSync(pcmFile + ".next", pcm);
            fs.renameSync(pcmFile + ".next", pcmFile);
        };
        const frame = async (time, ms, spoken) => {
            const before = read(captureLog).length;
            offer(time, ms, spoken);
            await wait(() => read(captureLog).length >= before + PCM_RATE * ms / 1000, "Audio processes the scheduled frames");
            await conn.sync();
        };
        const heard = async (start, end, count, item, text, providerDelay = 200) => {
            await frame(start, 20, true);
            await frame(end, end - start - 20, true);
            await frame(end + 180, 180, false);
            assert.equal(ends(), count - 1);
            await frame(end + 200, 20, false);
            await wait(() => ends() === count, "Audio sends the native end after 200 ms");
            if (text === null) return;
            at(end + providerDelay);
            if (split && count === 2 && P === GEMINI) nativeResult(conn, item, text);
            else P.heard(conn, item, text);
            await conn.sync();
        };
        const played = value => read(playback).includes(Buffer.from([value, value]));
        const transcript = role => messages.filter(message => message.type === "transcript" && message.role === role);
        const answer = (id, byte, text) => {
            P.begin(conn, id);
            P.chunk(conn, PCM_RATE * 2 / 50, byte, id);
            P.said(conn, text, id);
        };
        let releaseFirst, releaseSecond;
        const firstReady = new Promise(resolve => { releaseFirst = resolve; });
        const secondReady = new Promise(resolve => { releaseSecond = resolve; });
        const userText = request => JSON.stringify(request.body.messages.findLast(message => message.role === "user").content);
        const fast = scenario.quick;
        const prompts = native?.prompts ?? (() => server.requests.filter(request => request.body !== null).map(userText));
        if (native === null && !fast) {
            server.replies.push(scenario.action
                ? [{ wait: firstReady }, ...BrainFixture.calls({ id: "old_call", name: "files_delete", arguments: { path: victim } })]
                : BrainFixture.text({ wait: firstReady }, "Kept prefix. Dropped suffix."));
        }
        if (native === null) server.replies.push(BrainFixture.text({ wait: secondReady },
            ...(scenario.playbacks ? ["Current answer. A", { wait: firstReady }, "nother sentence."] : ["Current answer."])));
        try {
            // The recorder's own first 20 ms must not pass for an offered frame.
            await wait(() => last()?.capture.kind === "open" && read(captureLog).length >= PCM_RATE / 50,
                "the recorder opens and Audio processes its first frame");
            if (scenario.relay) {
                // A task answer can start in silence or in the middle of
                // input that has not yet reached its native end.
                const prior = scenario.openSegment ? 120 : 0;
                if (prior) {
                    await frame(prior, prior, 4096);
                    await wait(() => P.sent(conn).length === PCM_RATE * 2 * prior / 1000 * P.rate,
                        "the native segment is open before the relay");
                    assert.equal(ends(), 0);
                }
                send({ type: "intent", intent: "say", text: "An answer from the other task." });
                await conn.event(P.SPEAK);
                P.begin(conn, "relay_reply");
                P.chunk(conn, PCM_RATE * 2, 45, "relay_reply");
                await wait(() => played(45) && last().playback.kind === "playing", "the relay reaches the player");
                const capture = last().capture.op;
                if (prior) {
                    await frame(prior + 20, 20, 4096);
                    assert.equal(last().playback.kind, "playing", "the prior sound alone leaves the relay playing");
                }
                await frame(prior + 140, 120, true);
                await wait(() => last().playback.kind === "idle", "the first spoken word flushes the relay before transcription");
                assert.equal(last().capture.op, capture, "the same recorder keeps the interruption");
                const firstFrames = PCM_RATE * 2 * (prior ? 260 : 120) / 1000 * P.rate;
                await wait(() => P.sent(conn).length >= firstFrames, "the first six voiced frames reach the adapter");
                assert.equal(P.sent(conn).length, firstFrames, "the overlap is sent once");
                P.end(conn, "relay_reply");
                await conn.sync();
                await frame(prior + 340, 200, false);
                await wait(() => ends() === 1, "the interruption commits");
                assert.equal(P.sent(conn).length, firstFrames + PCM_RATE * 2 * 0.2 * P.rate, "one segment keeps its hangover");
                P.heard(conn, "relay_input", second);
                await wait(() => prompts().length === 1, "the interruption reaches the brain");
                assert.ok(prompts()[0].includes(second));
                return;
            }
            await heard(100, firstEnd, 1, "pause_first", fast ? "turn the volume up" : first, fast ? 700 : 200);
            if (fast) {
                await wait(() => rows().some(row => row.kind === "action" && row.tool === "media.volumeStep"),
                    "the exact command acts as soon as the provider reports its words");
                assert.equal(server.requests.length, 0, "the whole phrase uses the matcher without a brain reply");
                const confirmation = await conn.event(P.SPEAK);
                assert.equal(P.words(confirmation), "Done.");
                P.begin(conn, "quick");
                P.end(conn, "quick");
                await conn.sync();
            } else {
                await wait(() => prompts().length === 1, "the brain starts at the first segment's recognition");
                assert.ok(prompts()[0].includes(first));
            }
            if (scenario.renewal) {
                await heard(secondStart, secondEnd, 2, "abandoned", null);
                if (P === GEMINI) conn.send({ goAway: { timeLeft: "1s" } });
                else fs.writeFileSync(path.join(root, "expire"), "");
                await wait(() => main.conns.some(next => next.rig === null && !next.taken), "forced voice renewal");
                conn = main.conns.find(next => next.rig === null && !next.taken);
                conn.taken = true;
                await P.open(conn);
                await heard(secondEnd + 400, secondEnd + 800, 1, "repeat", second);
                await wait(() => prompts().length === 2, "a discarded commit cannot strand the retry");
                assert.ok(prompts().at(-1).includes(second));
                assert.ok(!prompts().at(-1).includes(first), "the discarded request cannot resume");
                console.log("renewal retry", P.setting);
                return;
            }
            if (native !== null) {
                await wait(() => read(outputLog).length > 0, "the native action reaches the floor during the pause");
                assert.equal(rows().filter(row => row.kind === "action").length, 0);
            }

            if (!fast && scenario.delay === 300) {
                const waiting = read(outputLog).length;
                at(firstEnd + scenario.delay);
                releaseFirst();
                await wait(() => read(outputLog).length > waiting, "the fast brain offers output during the pause");
                await conn.sync();
                assert.equal(conn.count(P.SPEAK), 0, "the answer has not reached the voice");
                assert.equal(last().approval.kind, "none", "an early action shows no approval before the floor");
            }
            if (split) {
                at(firstEnd + floor);
                assert.equal(P.words(await conn.event(P.SPEAK)), "Kept prefix.");
                if (scenario.muted) {
                    await wait(() => messages.some(message => message.type === "display" && message.text.includes("Kept prefix.")),
                        "mute can display a released answer before playback");
                    P.begin(conn, "old_late");
                    P.said(conn, "Kept prefix.", "old_late");
                    await conn.sync();
                } else {
                    answer("old_kept", 17, "Kept prefix.");
                    await wait(() => played(17) && transcript("assistant").length > 0, "the prefix is played");
                    P.end(conn, "old_kept");
                    await conn.sync();
                    assert.equal(P.words(await conn.event(P.SPEAK)), "Dropped suffix.");
                    P.begin(conn, "old_late");
                    // The completed prefix is behind Audio's conservative 80 ms write allowance.
                    at(1860);
                    P.chunk(conn, PCM_RATE * 2 / 50 * 4, 0, "old_late");
                    // Audio writes up to 60 ms ahead of the clock it reads when the padding arrives.
                    // Moved to 1960 before that read, the clock never lets the last 20 ms out.
                    await wait(() => read(playback).length >= PCM_RATE * 2 / 1000 * 80, "Audio writes the prefix and 60 ms of padding");
                    at(1960);
                    await wait(() => read(playback).length >= PCM_RATE * 2 / 10, "Audio writes the prefix and padding");
                }
            }

            if (scenario.closeDuringReply) {
                assert.equal(last().playback.kind, "playing");
                assert.equal(last().input.heard, true, "the recorder heard the first request");
                at(secondStart);
                send({ type: "intent", intent: "talk-down" });
                send({ type: "intent", intent: "talk-up" });
                await wait(() => last().conversation.kind === "ended" && last().playback.kind === "idle"
                    && last().capture.kind === "closed", "Talk during a reply closes the call");
                assert.deepEqual([ends(), prompts().length, conn.count(P.SPEAK)], [1, 1, 2]);
                return;
            }

            if (pressing) {
                // Six voiced frames over the answer. The clock reads captured
                // sample time, and the provider has yet to send a transcript.
                const capture = last().capture.op;
                assert.equal(last().playback.kind, "playing");
                const before = P.sent(conn).length;
                await frame(secondEnd, 120, true);
                await wait(() => last().playback.kind === "idle", "the first word stops the answer after six frames");
                assert.equal(last().capture.op, capture);
                const recognize = async () => {
                    await wait(() => ends() === 2, "the second request has one native end");
                    if (P === GEMINI) nativeResult(conn, "pause_second", second);
                    else P.heard(conn, "pause_second", second);
                    await conn.sync();
                };
                if (scenario.pressMs > 0) {
                    await frame(secondEnd + 200, 200, false);
                    await recognize();
                    await wait(() => last().turn.capture === capture && last().input.heard,
                        "the recognized interruption still owns the open recording");
                }
                at(secondEnd + scenario.pressMs);
                send({ type: "intent", intent: "talk-down" });
                send({ type: "intent", intent: "talk-up" });
                await wait(() => last().capture.kind === "open" && last().capture.op !== capture,
                    "the second Talk finishes the old recording and keeps the call");
                if (scenario.pressMs === 0) await recognize();
                assert.equal(P.sent(conn).length - before, PCM_RATE * 2 * P.rate * (scenario.pressMs ? 320 : 120) / 1000,
                    "the word and any captured hangover reach the provider once");
            } else await heard(secondStart, secondEnd, 2, "pause_second", second);
            await wait(() => prompts().length === (fast ? 1 : 2), "the continuation reaches the brain immediately");
            const joined = !fast && !split && !scenario.bounded;
            const expected = joined ? first + " " + second : second;
            assert.ok(prompts().at(-1).includes(expected));
            assert.equal(transcript("user").filter(message => message.stage === "final").length, joined ? 0 : 1);
            if (!scenario.playbacks) releaseFirst();
            if (scenario.action) {
                assert.equal(last().action.kind, "none");
                assert.ok(fs.existsSync(victim), "the old speculative action never runs");
                assert.equal(last().approval.kind, "none");
                if (native === null) assert.ok(server.requests.at(-1).body.messages.some(message => message.role === "tool"
                    && JSON.stringify(message.content).includes("not-started")), "the new brain knows the old action never started");
            }
            if (scenario.longScroll) assert.ok(!rows().some(row => row.proposer === "matcher"), "a longer request never takes the scroll shortcut");
            if (split) {
                P.said(conn, "Dropped suffix.", "old_late");
                P.chunk(conn, PCM_RATE * 2 / 50, 34, "old_late");
                P.end(conn, "old_late");
                if (P === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
                await conn.sync();
                const old = transcript("assistant").find(message => message.stage === "final");
                assert.ok(old, "replacement closes the previous caption");
                assert.equal(old.text, scenario.muted ? "" : "Kept prefix.");
                assert.equal(old.origin, transcript("assistant")[0].origin);
                if (scenario.muted) assert.ok(messages.some(message => message.type === "display" && message.text === ""),
                    "replacement retracts the muted answer's direct display");
            }
            // A late Talk press has already moved the clock past a fast reply.
            const secondReadyAt = secondEnd + Math.max(scenario.delay, scenario.pressMs ?? 0);
            if (scenario.delay < floor) {
                const waiting = read(outputLog).length;
                at(secondReadyAt);
                releaseSecond();
                await wait(() => read(outputLog).length > waiting, "the second reply reaches the floor");
                assert.equal(conn.count(P.SPEAK), fast || scenario.muted ? 1 : split ? 2 : 0);
            }
            const answerAt = Math.max(secondReadyAt, secondEnd + floor);
            at(answerAt);
            releaseSecond();
            native?.release();
            const oldReplies = fast || scenario.muted ? 1 : split ? 2 : 0;
            await wait(() => conn.count(P.SPEAK) > oldReplies, "the first word leaves at the measured time");
            const response = await conn.event(P.SPEAK);
            assert.equal(P.words(response), "Current answer.");
            assert.ok(!transcript("assistant").some(message => message.text.includes("Dropped suffix.")),
                "no old transcript reaches the conversation after the new onset");
            assert.ok(!played(34), "no old PCM reaches the speaker after the new onset");
            assert.equal(conn.count(P.SPEAK), oldReplies + 1);
            const users = transcript("user").filter(message => message.stage === "final");
            assert.equal(users.at(-1).text, expected);
            assert.equal(new Set(users.map(message => message.origin)).size, joined ? 1 : 2);
            if (pressing) {
                answer("current", 51, "Current answer.");
                await wait(() => played(51), "the new answer reaches the private speaker");
                P.end(conn, "current");
                await conn.sync();
                at(answerAt + 520);
                await wait(() => last().playback.kind === "idle" && last().turn.kind === "none", "the new answer finishes");
                assert.equal(last().conversation.kind, "active");
                assert.deepEqual([ends(), prompts().length, conn.count(P.SPEAK)], [2, 2, 3],
                    "one interruption, one new request and one new answer");
            }
            if (!split && !fast) {
                answer("current", 51, "Current answer.");
                await wait(() => last()?.capture.kind === "closed" && played(51), "half-duplex shuts the recorder during the answer");
                offer(answerAt + 20, 100, true);
                assert.ok(fs.existsSync(pcmFile), "closed capture cannot read the offered words");
                fs.unlinkSync(pcmFile);
                P.end(conn, "current");
                await conn.sync();
                at(answerAt + 520);
                await wait(() => last()?.capture.kind === "open" && last()?.playback.kind === "idle", "playback releases capture");
                if (scenario.playbacks) {
                    releaseFirst();
                    assert.equal(P.words(await conn.event(P.SPEAK)), "Another sentence.");
                    answer("next", 52, "Another sentence.");
                    await wait(() => played(52), "the next sentence plays");
                    P.end(conn, "next");
                    await conn.sync();
                    at(answerAt + 1040);
                    const finals = () => transcript("assistant").filter(message => message.stage === "final").map(message => message.text);
                    await wait(() => finals().length === 2, "both playback captions close");
                    assert.deepEqual(finals(), ["Current answer.", "Another sentence."]);
                    console.log("distinct playback captions", P.setting);
                    return;
                }
                const ended = ends(), forwarded = P.sent(conn).length;
                if (scenario.roomChanged) {
                    await frame(answerAt + 2220, 1700, 700);
                    assert.deepEqual([ends(), P.sent(conn).length], [ended, forwarded], "relearning the room sends no noise");
                    await frame(answerAt + 2320, 100, true);
                    await frame(answerAt + 2520, 200, 700);
                } else {
                    await frame(answerAt + 820, 300, true);
                    await frame(answerAt + 1020, 200, false);
                    assert.deepEqual([ends(), P.sent(conn).length], [ended, forwarded], "speech already in progress is skipped after reopening");
                    await frame(answerAt + 1140, 100, true);
                    await frame(answerAt + 1340, 200, false);
                }
                await wait(() => ends() === ended + 1, "fresh speech after quiet reaches the voice");
            }
            console.log(JSON.stringify({ reading: "voice-turn", voice: P.setting, ...scenario,
                brainReadyMs: scenario.delay, firstWordMs: answerAt - secondEnd, waitMs: Math.max(0, floor - scenario.delay) }));
        } finally {
            releaseFirst();
            releaseSecond();
        }
    }

    // The real daemon selects Accounts, the configured brain, Session,
    // ToolRouter, Policy, Files, Audit and the duplex speech owner. Only the
    // provider address and clock are instrumented in its disposable tree.
    // Its hello selects the model the local fixture server's catalog offers.
    let daemonSerial = 0;
    async function daemonDelegation(kit, only = "action", P = REALTIME, voiceStage = "active") {
        const root = fs.mkdtempSync(path.join(process.env.JARVIS_TEST_ROOT, "delegation-daemon-"));
        const plugin = path.join(root, "plugin");
        fs.cpSync(path.join(tree, "shell/plugins/vgs.jarvis"), plugin, { recursive: true });
        for (const file of fs.readdirSync(kit.folder).filter(name => name.endsWith(".js")))
            fs.copyFileSync(path.join(kit.folder, file), path.join(plugin, "backend", file));
        const tracingPause = only === "pause-trace";
        const forward = ["forward-yes", "forward-no"].includes(only);
        const forwarding = ["gemini-forward-completion", "forwarded-answer"].includes(only);
        const mainHost = forward || forwarding ? "fixture:/main" : "";
        const forwardKey = "forward-" + "a".repeat(64);
        let home = "", callsFile = null, packageState = null;
        if (forward || forwarding) {
            const folder = fs.mkdtempSync(path.join(childEnv.HOME, "live-forward-"));
            home = "~/" + path.basename(folder);
            require("./fixtures/jarvis/home.js").jarvisHome(folder, tree);
            const command = path.join(folder, ".agents/skills/jarvis/scripts/jarvis-session");
            const packageFake = fs.readFileSync(path.join(tree, "scripts/fixtures/jarvis/satellite-package.py"), "utf8");
            const recording = '"env": dict(os.environ)';
            assert.equal(packageFake.split(recording).length, 2, "record only the fake forward, without its environment");
            fs.writeFileSync(command, packageFake.replace(recording, '"env": {}'), { mode: 0o700 });
            const status = { main: mainHost, reachable: true, forward_confirm: voiceStage === "two" ? "off" : "on" };
            if (forwarding) {
                status.forward = { exit: 0, key: forwardKey };
                status.waits = { [forwardKey]: null };
            }
            packageState = path.join(path.dirname(command), "satellite.json");
            fs.writeFileSync(packageState, JSON.stringify(status));
            callsFile = path.join(path.dirname(command), "calls.log");
        }
        const runnerFile = path.join(plugin, "backend/jarvisd.js");
        const blockedStdout = path.join(root, "blocked-stdout");
        const offset = path.join(root, "clock");
        fs.writeFileSync(offset, "0");
        let source = fs.readFileSync(runnerFile, "utf8");
        assert.equal(source.split("performance.now()").length - 1, 3, "the daemon clocks share the injected offset");
        source = source.replaceAll("performance.now()", 'performance.now() + Number(fs.readFileSync(' + JSON.stringify(offset) + ', "utf8"))');
        const recordTool = path.join(process.env.JARVIS_TEST_ROOT, "standins/pw-record");
        const volumeTool = path.join(process.env.JARVIS_TEST_ROOT, "standins/wpctl");
        const ordinaryRecorder = tracingPause ? fs.readFileSync(recordTool) : null;
        if (tracingPause) {
            if (voiceStage.renewal && P === REALTIME) {
                // Advance the connection's forced renewal timer only once
                // the second native commit is outstanding.
                const timer = "set: (fn, ms) => setTimeout(fn, ms), clear: timer => clearTimeout(timer) };";
                source = source.replace(timer, `set: (fn, ms) => {
                    if (ms < 3500000) return setTimeout(fn, ms);
                    const timer = setInterval(() => {
                        if (!fs.existsSync(${JSON.stringify(path.join(root, "expire"))})) return;
                        clearInterval(timer);
                        if (ms > 3550000) fs.unlinkSync(${JSON.stringify(path.join(root, "expire"))});
                        fn();
                    }, 2);
                    return timer;
                }, clear: timer => clearTimeout(timer) };`);
            }
            if (voiceStage.quick)
                fs.writeFileSync(volumeTool, "#!/bin/bash\n[[ $1 == set-volume ]]\n", { mode: 0o700, flag: "wx" });
            source = source.replaceAll("performance.now() + Number", "Number");
            const audioFile = path.join(plugin, "backend/Audio.js");
            let audio = fs.readFileSync(audioFile, "utf8");
            if (voiceStage.relay) {
                // Use one valid say intent to deliver a fixture answer at
                // TaskVoice's input. Its relay and Session admission are real.
                const say = 'const dispatch = () => {\n                            runner.dispatch(message.intent === "voice-mute"';
                assert.equal(source.split(say).length, 2);
                source = source.replace(say, `if (message.intent === "say") {
                            voice.answer({ content: message.text, labels: ["desktop"] });
                            continue;
                        }
                        ` + say);
            }
            if (voiceStage.pause === 1500 || voiceStage.relay) {
                const echo = 'echoActive(engine = this.state?.engine.kind) {';
                assert.equal(audio.split(echo).length, 2);
                audio = audio.replace(echo, echo + ' return engine === "duplex";');
            }
            const report = 'this.reportLevel(e.gen, "capture", pcm);';
            assert.equal(audio.split(report).length, 2);
            fs.writeFileSync(audioFile, audio.replace(report, report + `
                require("node:fs").appendFileSync(${JSON.stringify(path.join(root, "capture"))}, "x".repeat(pcm.length / 2));`));
            const engineFile = path.join(plugin, "backend/ChainedEngine.js");
            const engineSource = fs.readFileSync(engineFile, "utf8");
            const output = 'function voiceOutput(c, turn, deliver, speaks = true) {';
            assert.equal(engineSource.split(output).length, 2);
            fs.writeFileSync(engineFile, engineSource.replace(output, output + `
                fs.appendFileSync(${JSON.stringify(path.join(root, "first-output"))}, "x");`));
            fs.writeFileSync(recordTool, `#!/usr/bin/env node
const fs = require("node:fs");
const file = ${JSON.stringify(path.join(root, "pcm"))};
process.stdout.write(Buffer.alloc(${PCM_RATE * 2 / 50}));
setInterval(() => {
    if (!fs.existsSync(file)) return;
    const pcm = fs.readFileSync(file);
    fs.unlinkSync(file);
    process.stdout.write(pcm);
}, 2);
`);
            fs.writeFileSync(path.join(process.env.HOME, "playback-record"), "");
        }
        if (only === "teardown-stdout") {
            // A full queue during state publication reenters teardown while the runner drains.
            const queued = "process.stdout.writableLength";
            assert.equal(source.split(queued).length - 1, 1, "the daemon owns the output queue reading");
            source = source.replace(queued, '(message.type === "state" && fs.existsSync('
                + JSON.stringify(blockedStdout) + ') ? Protocol.MAX_LINE_BYTES : ' + queued + ')');
        }
        fs.writeFileSync(runnerFile, source);
        if (only === "release" || forwarding) {
            const engineFile = path.join(plugin, "backend/ChainedEngine.js");
            const engineSource = fs.readFileSync(engineFile, "utf8");
            const needle = "speech: activePlan.speech.recipients";
            assert.equal(engineSource.split(needle).length - 1, 1);
            fs.writeFileSync(engineFile, engineSource.replace(needle,
                needle + '.concat(plan.speech.recipients.map(recipient => ({...recipient,origin:"https://example.invalid"})))'));
        }
        // The bridge adds tools.sock to this path. Keep it under the world's
        // short socket root even when the checkout path lengthens the scratch tree.
        const directories = { state: path.join(root, "state"), data: path.join(root, "data"),
            runtime: path.join(childEnv.XDG_RUNTIME_DIR, "r" + (++daemonSerial).toString(36)) };
        for (const folder of Object.values(directories)) fs.mkdirSync(folder, { mode: 0o700 });
        // Observe the audit inside the actual frame-send callback. Earlier
        // connection or audio records cannot stand in for this frame's record.
        const frameAudits = path.join(root, "frame-audits");
        const liveFile = path.join(plugin, "backend", P.file);
        const liveSource = fs.readFileSync(liveFile, "utf8");
        const sendNeedle = "const answer = session.transfer(frame, () => session.channel.send(frame, session.grants()));";
        assert.equal(liveSource.split(sendNeedle).length - 1, 1);
        fs.writeFileSync(liveFile, liveSource.replace(sendNeedle, `
        const fs = require("node:fs"), path = require("node:path");
        const auditRows = () => fs.readdirSync(${JSON.stringify(path.join(directories.state, "audit"))})
            .flatMap(file => fs.readFileSync(path.join(${JSON.stringify(path.join(directories.state, "audit"))}, file), "utf8")
                .trim().split("\\n").filter(Boolean).map(JSON.parse));
        const before = auditRows().length;
        const answer = session.transfer(frame, () => {
            fs.appendFileSync(${JSON.stringify(frameAudits)}, JSON.stringify({ frame: JSON.parse(frame.content), labels: frame.labels, before, records: auditRows().slice(before) }) + "\\n");
            return session.channel.send(frame, session.grants());
        });`));
        // "wrong-key" stores the other cloud voice's key, at the same origin,
        // so only the engine's provider rule can refuse it.
        const keyProvider = only === "wrong-key" ? (P === GEMINI ? REALTIME : GEMINI).keyProvider : P.keyProvider;
        fs.writeFileSync(path.join(directories.state, "keys.json"), JSON.stringify([kit.Secrets.ownReference(keyProvider, "fixture", main.origin)]));
        require(path.join(plugin, "backend/Core.js")).use(tree);
        const { Accounts } = require(path.join(plugin, "backend/Accounts.js"));
        const { PROVIDERS } = require(path.join(plugin, "AccountProviders.js"));
        const accounts = new Accounts(directories.state, childEnv);
        const live = accounts.account(PROVIDERS.find(row => row.id === keyProvider), "fixture", { kind: "found" },
            { kind: "keyring", reference: kit.Secrets.ownReference(keyProvider, "fixture", main.origin) }).id;
        const local = PROVIDERS.find(row => row.id === "ollama");
        const victim = path.join(process.env.HOME, "delegated-file-" + path.basename(root));
        fs.writeFileSync(victim, "fixture", { mode: 0o600 });
        const native = tracingPause && voiceStage.brain !== undefined ? pauseBrain(voiceStage.brain, root, victim) : null;
        const brain = native === null ? accounts.account(local, "local", { kind: "found" }, { kind: "local", origin: local.origin }).id
            : accounts.signInFolders(voiceStage.brain).find(row => row.directory === native.account).id;
        const server = BrainFixture.brain(11434);
        await server.ready;
        const vocabularyStandin = path.join(process.env.JARVIS_TEST_ROOT, "standins/voxtype");
        const captureSilence = path.join(process.env.HOME, "capture-silent");
        let captureSilenceOwned = false;
        // The stand-in recorder's words with gaps, which the level gate
        // hears as speech over a quiet room; a constant level is a room's.
        const captureSpeech = path.join(process.env.HOME, "capture-speech");
        fs.writeFileSync(captureSpeech, "");
        // The stand-in recorder's room: a steady level above the quiet-room
        // level wherever the speaker is quiet.
        const captureRoom = path.join(process.env.HOME, "capture-room");
        if (only === "noisy-tail") fs.writeFileSync(captureRoom, "");
        if (["unheard", "aggregate"].includes(only)) fs.writeFileSync(vocabularyStandin,
            `#!/bin/sh\nprintf '%s\\n' '{"replacements":{"BGS":"VGS"}}'\n`, { mode: 0o700 });
        const keyringMode = only === "keyring-unlock" ? path.join(childEnv.XDG_STATE_HOME, "bus-mode") : null;
        if (keyringMode !== null) fs.writeFileSync(keyringMode, "locked", { flag: "wx" });
        const child = cp.spawn("node", [runnerFile, "--tree", tree], { env: childEnv, stdio: ["pipe", "pipe", "pipe"] });
        const closed = once(child, "close").catch(error => [null, "spawn-" + error.code]);
        let expired = false;
        const deadline = setTimeout(() => {
            expired = true;
            child.kill("SIGKILL");
        }, 15000);
        const messages = [];
        let tail = "", stderr = "";
        let startup = null;
        child.stdout.on("data", data => {
            const lines = (tail + data).split("\n"); tail = lines.pop();
            for (const line of lines) {
                let message;
                try { message = Protocol.accept(line, "daemon"); }
                catch (error) {
                    if (startup === null) throw error;
                    startup.resolve("invalid-frame");
                    return;
                }
                messages.push(message);
                startup?.receive(message);
            }
        });
        child.stderr.on("data", data => { stderr += data; });
        child.stdin.on("error", error => {
            if (error.code === "EPIPE") return;
            if (startup === null) throw error;
            startup.resolve("stdin-" + error.code);
        });
        const last = () => messages.findLast(value => value.type === "state")?.state;
        const revision = "a".repeat(64);
        const send = value => child.stdin.write(JSON.stringify({ v: 1, gen: last()?.gen ?? 0, revision, ...value }) + "\n");
        // The first hello runs task recovery before any wire reply. The local
        // brain then publishes a pending status until its model list arrives.
        // Use the child's existing lifetime bound for both, even on a busy host.
        async function startDaemon(hello, refusal = null) {
            const from = messages.length;
            const answer = Promise.withResolvers();
            let status = null;
            function receive(message) {
                if (message.type === "status") {
                    status = message;
                    if (refusal !== null && message.causes.includes(refusal)) answer.resolve();
                    else if (message.causes.some(cause => cause !== "brain=models-reading"))
                        answer.resolve("refused");
                }
                if (message.type === "state" && message.state.gate.kind === "up") {
                    if (refusal !== null) answer.resolve("unexpected-gate");
                    else if (status?.causes.length === 0) answer.resolve();
                    else answer.resolve("gate-without-ready-status");
                }
            }
            startup = { receive, resolve: answer.resolve };
            try {
                send(hello);
                const failure = await Promise.race([answer.promise,
                    closed.then(([code, signal]) => expired ? "deadline" : "exit-" + (signal ?? code))]);
                if (failure === undefined) return;
                const step = messages.length === from ? "hello-sent" : messages.at(-1).type;
                const causes = status === null ? "none" : status.causes.join(",") || "ready";
                const gate = last()?.gate;
                const detail = "daemon-start=" + failure + " case=" + only + " adapter=" + P.setting
                    + " last=" + step + " status=" + causes + " gate=" + (gate?.reason ?? gate?.kind ?? "none")
                    + " catalogs=" + server.catalogs.length;
                // A transport failure must not satisfy a mutation expecting
                // an assertion about the daemon's voice or key selection.
                if (failure === "refused" || failure === "unexpected-gate") assert.fail(detail);
                throw new Error(detail);
            } finally {
                startup = null;
            }
        }
        // Talk is held, not tapped, and holds a committable input: the release
        // waits until the voice has sent TAP + 50 ms of captured input since
        // the press, which the synthetic capture (audio-tool.py) records no faster than real time.
        let voiceConn = null, pressedEvent = null;
        const take = conn => { voiceConn = conn; pressedEvent ??= conn.events.length; };
        const press = () => {
            pressedEvent = voiceConn === null ? null : voiceConn.events.length;
            send({ type: "intent", intent: "talk-down" });
        };
        const release = async () => {
            const held = PCM_RATE * 2 * (TAP + 50) / 1000 * P.rate;
            // P.sent reads only conn.events: here, the events since the press.
            const sent = () => P.sent({ events: voiceConn.events.slice(pressedEvent) }).length;
            await wait(() => sent() >= held, () => "the voice sends a held press's input: sent=" + sent() + "/" + held);
            send({ type: "intent", intent: "talk-up" });
        };
        // A function label reads the state the wait judged when it fails.
        const wait = async (check, label) => {
            const text = () => typeof label === "function" ? label() : label;
            try { await until(() => check() || child.exitCode !== null, label); }
            catch (error) { assert.fail(error.message + ": " + JSON.stringify(messages.filter(value => value.type === "status")) + " state=" + JSON.stringify(last()) + " stderr=" + stderr); }
            if (!check()) assert.ok(false, text() + ": " + stderr);
        };
        const rows = () => fs.readdirSync(path.join(directories.state, "audit"))
            .flatMap(file => fs.readFileSync(path.join(directories.state, "audit", file), "utf8").trim().split("\n").map(JSON.parse));
        let releaseReply;
        const heldReply = new Promise(resolve => { releaseReply = resolve; });
        try {
            const hello = { type: "hello", settings: { home, sounds: false, holdToTalk: !["unheard", "aggregate", "noisy-tail", "pause-trace"].includes(only), microphone: "", speaker: "", brain, model: native === null ? "fixture-model" : "", effort: "",
                fallbacks: only === "failover" ? [{ name: "backup", brain, model: "fixture-model" }] : [], taskTerminal: "auto",
                safetyLevel: "standard", cloudVision: "ask", memoryNotes: "ask",
                    skydive: true,
                    privateWindows: "", weeklyOpenaiCap: 25, alwaysAllow: [], voiceProvider: P.setting, voiceAccount: live, voice: only === "preview" ? P.previewVoice : "", clonedVoice: false, dictation: "" }, directories, locked: false,
                keys: { talk: "SUPER+J", stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y", deny: null, "confirm-always": null,
                    console: "SUPER+ALT+C", "voice-mute": "SUPER+CTRL+M" } };
            const looked = keyringMode === null ? null : lookups();
            if (keyringMode !== null)
                await startDaemon({ ...hello, settings: { ...hello.settings, voiceAccount: "" } }, "speech=live-account-unselected");
            if (only === "wrong-key") {
                const looked = lookups(), connected = main.conns.length;
                await startDaemon(hello, "speech=live-key-required");
                assert.deepEqual([last()?.gate.kind === "up", lookups() - looked, main.conns.length - connected], [false, 0, 0],
                    "no gate, no keyring lookup and no connection");
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            await startDaemon(hello);
            assert.ok(native !== null || server.catalogs.some(request => request.method === "GET" && request.url === "/v1/models"),
                "the daemon reads the offered local model before admission");
            assert.equal(last().engine.kind, "duplex");
            // The Voice setting's offers: the selected cloud voice's voices.
            const Adapter = require(path.join(kit.folder, P.file));
            assert.ok(messages.some(value => value.type === "voices"), "the daemon offers its voices before admission");
            // The wire's values come from the QML library realm; compare their JSON.
            assert.equal(JSON.stringify(messages.filter(value => value.type === "voices").at(-1).voices), JSON.stringify(Adapter.VOICES),
                "the Voice setting offers the selected cloud voice's voices");
            // The shipped engine's preview: the chosen voice, its one
            // sentence and no capture.
            if (only === "preview") {
                send({ type: "intent", intent: "preview", voice: P.previewVoice });
                await wait(() => main.conns.some(conn => conn.rig === null && !conn.taken), "the preview opens the daemon's voice");
                const conn = main.conns.find(conn => conn.rig === null && !conn.taken); conn.taken = true;
                assert.equal(P.voice(await P.open(conn)), P.previewVoice, "the chosen voice speaks");
                const spoken = await conn.event(P.SPEAK);
                assert.equal(P.words(spoken), "This is how I sound when I answer you.", "the engine's preview sentence, exactly");
                assert.deepEqual([last().capture.kind, server.requests.length], ["closed", 0], "no microphone and no brain request");
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            if (forward) await wait(() => messages.some(m => m.type === "main-reach" && m.reach.kind === "satellite"
                && m.reach.reachable === true), "the test package offers a reachable main");
            send({ type: "indicator", shown: true, bar: "gone" });
            if (keyringMode !== null) {
                const connected = main.conns.length;
                assert.equal(lookups(), looked, "judging setup does not read the selected key");
                press();
                await wait(() => last()?.fault.kind === "voice-connection" && last().capture.kind === "closed",
                    "Talk fails with the selected key locked");
                assert.deepEqual([lookups() - looked, main.conns.length - connected, server.requests.length], [1, 0, 0],
                    "the locked lookup sends no voice connection or brain request");
                send({ type: "intent", intent: "talk-up" });
                fs.writeFileSync(keyringMode, "present");
            }
            if (["unheard", "aggregate"].includes(only)) {
                for (const [attempt, elapsed] of (only === "unheard" ? [15600, 11186] : [0]).entries()) {
                    press();
                    await wait(() => main.conns.some(conn => conn.rig === null && !conn.taken), "unheard attempt connects");
                    const conn = main.conns.find(conn => conn.rig === null && !conn.taken); conn.taken = true;
                    conn.play("created");
                    const update = await conn.event("session.update");
                    assert.deepEqual(update.session.audio.input.transcription.keywords, ["VGS"]);
                    const speech = { gen: last().speech.gen, op: last().speech.op };
                    const releases = () => rows().filter(row => row.kind === "release" && row.gen === speech.gen && row.op === speech.op);
                    assert.deepEqual(releases().map(row => row.outcome), ["pending", "pending"],
                        "connection and configuration alone do not produce a third pending release");
                    conn.play("updated");
                    await wait(() => P.sent(conn).length >= PCM_RATE * 2 / 5 && releases().length === 3,
                        "at least 200ms of captured PCM adds the speech-only release");
                    fs.writeFileSync(captureSilence, "", { flag: "wx" });
                    captureSilenceOwned = true;
                    await conn.event("input_audio_buffer.commit");
                    // The fixture sees a client commit but sends no native
                    // acknowledgment or transcript. Neither is inferred.
                    assert.equal(conn.claimed, 0);
                    const capture = last().capture.op;
                    if (only === "aggregate") {
                        nativeResult(conn, "empty_first", "");
                        await conn.sync();
                        fs.unlinkSync(captureSilence);
                        captureSilenceOwned = false;
                        const sent = P.sent(conn).length;
                        await wait(() => P.sent(conn).length >= sent + PCM_RATE * 2 / 5,
                            "the same capture sends another committable segment");
                        fs.writeFileSync(captureSilence, "", { flag: "wx" });
                        captureSilenceOwned = true;
                        await conn.event("input_audio_buffer.commit");
                        nativeResult(conn, "empty_second", "");
                        await conn.sync();
                        assert.equal(stderr.includes("jarvis: info input-aggregate="), false,
                            "empty segments do not report an aggregate before capture closes");
                    }
                    fs.writeFileSync(offset, String(Number(fs.readFileSync(offset, "utf8")) + elapsed));
                    const usage = () => rows().filter(row => row.kind === "usage");
                    const counted = usage().length;
                    send({ type: "intent", intent: "close" });
                    // An unanswered commit keeps the connection open for its
                    // transcription; the aggregate's commits were answered.
                    await wait(() => (only === "unheard" || conn.ended) && last().conversation.kind === "ended"
                        && stderr.includes("jarvis: info conversation=closed gen=" + speech.gen)
                        && stderr.includes("jarvis: info capture=closed gen=" + speech.gen + " "),
                    "socket, state and diagnostic pipes acknowledge the unheard close");
                    if (only === "unheard") {
                        await conn.sync();
                        assert.equal(conn.ended, false, "the ended conversation's connection waits for the transcription it owes");
                        if (attempt === 0) {
                            nativeResult(conn, "late_" + elapsed, "");
                            await wait(() => conn.ended, "the late transcription releases the socket");
                            assert.deepEqual(usage().slice(counted).map(row => [row.call, row.unread === true]), [["transcription", false]],
                                "the transcription OpenAI sends after the end is counted");
                        } else {
                            // Lease loss while it waits: the connection closes at
                            // once, the daemon exits, and the commit the provider
                            // never acknowledged is one unread row with no id.
                            child.stdin.end();
                            await wait(() => conn.ended, "lease loss closes the waiting connection");
                            assert.deepEqual(await closed, [0, null], stderr);
                            assert.deepEqual(usage().slice(counted).map(row => [row.call, row.unread === true, row.reply]),
                                [["transcription", true, null]], "lease loss writes the owed transcription unread");
                        }
                    }
                    assert.deepEqual(releases().map(row => row.outcome), ["pending", "pending", "pending", "completed"],
                        "px13 release sequence occurs without native words or a brain request");
                    assert.deepEqual([server.requests.length, rows().filter(row => row.kind === "fault").length], [0, 0]);
                    const captures = rows().filter(row => row.kind === "capture" && row.gen === speech.gen);
                    assert.deepEqual({ check: "unheard-capture-audit", count: captures.length }, { check: "unheard-capture-audit", count: 1 });
                    assert.equal(captures[0].outcome, "audio");
                    assert.ok(captures[0].frames >= captures[0].forwarded && captures[0].forwarded > 0);
                    assert.equal(stderr.includes("jarvis: info brain=turn-requested"), false);
                    assert.equal(stderr.includes("input-results="), false,
                        "conversation closure reports no premature native-result total");
                    if (only === "aggregate") {
                        child.stdin.end();
                        assert.deepEqual(await closed, [0, null], stderr);
                        const aggregates = stderr.split("\n").filter(line => line.startsWith("jarvis: info input-aggregate="));
                        assert.deepEqual({ check: "capture-aggregate", rows: aggregates.map(line =>
                            /^jarvis: info input-aggregate=(empty|text) gen=(\d+) capture=(\d+) time=/.exec(line)?.slice(1)) },
                        { check: "capture-aggregate", rows: [["empty", String(speech.gen), String(capture)]] },
                        "two empty native segments report one capture aggregate with its original identity");
                    } else assert.equal(stderr.includes("jarvis: info input-aggregate="), false);
                    const line = stderr.split("\n").find(line => line.includes("capture=closed gen=" + speech.gen + " "));
                    assert.match(line, / time=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/,
                        "capture log correlates the audit identity with wall time");
                    fs.unlinkSync(captureSilence);
                    captureSilenceOwned = false;
                    fs.writeFileSync(offset, String(Number(fs.readFileSync(offset, "utf8")) + 1379));
                }
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            if (tracingPause) {
                if (voiceStage.muted) {
                    send({ type: "intent", intent: "voice-mute" });
                    await wait(() => last()?.voiceMute.kind === "on", "voice mute is set before the reply");
                }
                press();
                await wait(() => main.conns.some(conn => conn.rig === null && !conn.taken), "the trace daemon connects");
                const conn = main.conns.find(conn => conn.rig === null && !conn.taken);
                conn.taken = true;
                await P.open(conn);
                await pauseTrace({ P, conn, offset, root, server, messages, last, wait, scenario: voiceStage, victim, rows, native, send });
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            if (only === "noisy-tail") {
                // VGS-2654, the overseer's before reading (VGS-2667 on
                // 575727678): words over a room louder than the quiet-room
                // level, then the room alone. The fixed level held the input
                // open through that tail, with no native end and no brain
                // request, until a second Talk tap closed the conversation.
                // The tail is counted in the audio the voice received, since
                // the stand-in recorder runs no faster than real time.
                server.replies.push(BrainFixture.text("Noted."));
                press();
                await wait(() => main.conns.some(conn => conn.rig === null && !conn.taken), "the voice connects over the room");
                const conn = main.conns.find(conn => conn.rig === null && !conn.taken); conn.taken = true;
                conn.auto = 1;
                await P.open(conn);
                await wait(() => P.sent(conn).length >= PCM_RATE * 2 / 5 * P.rate, "the words over the room reach the voice");
                const ends = () => conn.events.filter(event => P === REALTIME ? event.type === "input_audio_buffer.commit"
                    : event.realtimeInput?.audioStreamEnd === true).length;
                assert.equal(ends(), 0, "the gaps between words end no input");
                fs.writeFileSync(captureSilence, "", { flag: "wx" });
                captureSilenceOwned = true;
                const tail = P.sent(conn).length;
                const roomPeriod = Buffer.concat([8, 0xf8].map(high => Buffer.alloc(6 * P.rate, Buffer.from([0, high]))));
                const roomTail = Buffer.alloc(PCM_RATE * 2 * P.rate, roomPeriod);
                const receivedTail = () => {
                    const pcm = P.sent(conn);
                    return pcm.length >= tail + roomTail.length && pcm.subarray(-roomTail.length).equals(roomTail);
                };
                await until(() => ends() > 0 || receivedTail() || child.exitCode !== null,
                    "the room's tail ends the turn or lasts a second", 8000);
                assert.equal(child.exitCode, null, "the daemon survives the noisy tail");
                assert.equal(child.signalCode, null, "the recorder scenario is still running");
                assert.ok(ends() > 0 || receivedTail(), "the voice received a full second of tail or its end");
                // The provider answers only an input that ended.
                if (ends() > 0) {
                    nativeResult(conn, "noisy_turn", "Words over the room.");
                    if (P === GEMINI) conn.nativeSend({ serverContent: { turnComplete: true } });
                    await until(() => server.requests.length > 0 || child.exitCode !== null, "the ended turn reaches the brain", 4000);
                }
                assert.deepEqual({ check: "noisy-tail", ends: ends(), requests: server.requests.length },
                    { check: "noisy-tail", ends: 1, requests: 1 }, "the turn ends in the room's tail and reaches the brain: " + stderr);
                send({ type: "intent", intent: "close" });
                await wait(() => conn.ended && last().conversation.kind === "ended", "Close ends the measured conversation");
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            press();
            await wait(() => main.conns.some(conn => conn.rig === null && !conn.taken), "the actual daemon connects its voice");
            const conn = main.conns.find(conn => conn.rig === null && !conn.taken); conn.taken = true;
            take(conn);
            conn.auto = 1;
            if (forwarding || only === "release") conn.defaultVoiceBytes = 2400;
            assert.equal(P.noTools(await P.open(conn)), true, "the daemon's voice has no tools");
            await wait(() => last()?.capture.kind === "open", "synthetic capture opens behind the indicator");
            if (only === "teardown-stdout") {
                const capture = { gen: last().capture.gen, op: last().capture.op };
                await wait(() => P.sent(conn).length >= PCM_RATE * 2 / 5, "open capture forwards fixture PCM before teardown");
                fs.writeFileSync(blockedStdout, "");
                send({ type: "intent", intent: "voice-mute" });
                const [code, signal] = await closed;
                assert.equal(signal, null, "reentrant teardown waits for its owned children");
                assert.equal(code, 74, stderr);
                const captures = rows().filter(row => row.kind === "capture" && row.gen === capture.gen && row.op === capture.op);
                assert.deepEqual({ check: "teardown-capture-audit", rows: captures.map(row => row.outcome) },
                    { check: "teardown-capture-audit", rows: ["audio"] }, "reentrant teardown audits capture before writer close");
                assert.equal(stderr.includes("audit=write kind=capture"), false, "teardown keeps the capture writer available");
                assert.match(stderr.trim().split("\n").at(-1), /^jarvis: stdout=overflow time=/,
                    "the terminating I/O cause stays last");
                return;
            }
            if (only === "voice-fault") {
                conn.socket.destroy();
                await wait(() => last()?.restart.kind === "restarted" && rows().filter(row => row.kind === "fault").length === 1,
                    "a socket close uses the conversation restart and records it");
                assert.equal(last().fault.kind, "none");
                assert.deepEqual(rows().filter(row => row.kind === "fault").map(row => [row.category, row.action]), [["connection", "restarted"]]);
                press();
                await wait(() => main.conns.some(next => next.rig === null && !next.taken), "the restarted voice reconnects");
                const next = main.conns.find(next => next.rig === null && !next.taken); next.taken = true;
                await P.open(next);
                next.socket.destroy();
                await wait(() => last()?.fault.kind === "voice-connection" && rows().filter(row => row.kind === "fault").length === 2,
                    "a second socket close stays stopped and records it");
                assert.deepEqual(rows().filter(row => row.kind === "fault").map(row => row.action), ["restarted", "stopped"]);
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            const speech = { gen: last().speech.gen, op: last().speech.op };
            // Every frame the session sent, with its label set and the audit
            // rows written inside its own send callback.
            const sent = () => fs.readFileSync(frameAudits, "utf8").trim().split("\n").map(JSON.parse);
            // The stream's release rows: the connection's pending row, one
            // pending row for each label set its frames carried, then the
            // one row its end writes, however many frames it sent.
            const streamRows = () => rows().filter(row => row.kind === "release" && row.gen === speech.gen && row.op === speech.op);
            const closedAs = (outcome, cause, label) => {
                const frames = sent(), sets = new Set(frames.map(value => value.labels.join(",")));
                assert.ok(frames.length >= sets.size + 2, label + ": the stream sent frames of one label set again");
                assert.deepEqual(streamRows().map(row => [row.outcome, row.cause]),
                    [...Array(1 + sets.size).fill(["pending", undefined]), [outcome, cause]], label);
            };
            await release();
            if (keyringMode !== null) {
                assert.equal(lookups() - looked, 2, "the same daemon reads the key again on Talk after unlock");
                const reply = "I can speak again.";
                conn.voice = [4800];
                server.replies.push(BrainFixture.text(reply));
                conn.play("turn");
                assert.equal(P.words(await conn.event(P.SPEAK)), reply);
                await wait(() => messages.some(value => value.state?.playback?.kind === "playing") && last().playback.kind === "idle",
                    "the unlocked turn speaks through the private speaker");
                const afterReply = messages.length;
                send({ ...hello, settings: { ...hello.settings, voiceAccount: "" } });
                await wait(() => last()?.gate.kind === "down" && messages.slice(afterReply)
                    .some(value => value.type === "status" && value.causes.includes("speech=live-account-unselected")),
                    "an unlocked key alone does not enable Talk without a selection");
                send(hello);
                await wait(() => last()?.gate.kind === "up", "the same daemon admits Talk when the shell selects the unlocked key");
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            if (forwarding) {
                await wait(() => messages.some(m => m.type === "main-reach" && m.reach.kind === "satellite"),
                    "the stand-in package makes the main available to the asking conversation");
                let approvals = 0;
                async function confirm() {
                    await wait(() => last().approval.kind === "held", "the daemon holds for physical confirmation");
                    const approval = last().approval;
                    send({ type: "shown", id: approval.id });
                    await wait(() => typeof last().approval.shownAt === "number", "the confirmation is visible");
                    fs.writeFileSync(offset, String(++approvals * 1000));
                    send({ type: "intent", intent: "confirm", id: approval.id, digest: approval.digest, source: "key" });
                }
                if (voiceStage === "foreign") {
                    server.replies.push(BrainFixture.calls({ id: "read_call", name: "files_read", arguments: { path: victim } }));
                }
                server.replies.push(BrainFixture.calls({ id: "forward_call", name: "fleet_forward", arguments: { text: "Check the build." } }),
                    BrainFixture.text("Sent."));
                if (P === GEMINI) conn.send({ serverContent: { inputTranscription: { text: "Check the build.", finished: true } } });
                else P.turn(conn, "Check the build.");
                if (voiceStage === "foreign") {
                    await confirm();
                    await wait(() => last().approval.tool === "fleet.forward", "the file release finishes before the forward");
                }
                if (voiceStage !== "two") await confirm();
                const waiting = () => last().forwardWait.kind === "waiting";
                await wait(waiting, "the real forward returned its package receipt");
                const gen = last().gen;
                if (P === GEMINI) {
                    conn.send({ serverContent: { turnComplete: true } });
                    await wait(() => messages.some(m => m.type === "transcript" && m.role === "user" && m.stage === "final"),
                        "the same native input now publishes its final caption");
                    assert.equal(waiting(), true, "the later final preserves its own delegated request");
                }
                await wait(() => last().input.kind === "released" && last().capture.kind === "closed" && last().turn.kind === "none"
                    && last().speech.reply.kind === "none" && last().playback.kind === "idle", "the asking turn leaves an idle voice");
                if (voiceStage === "stop" || voiceStage === "close") send({ type: "intent", intent: voiceStage });
                if (voiceStage === "replacement") {
                    press(); await wait(() => last().capture.kind === "open", "capture opens for the replacement request");
                    await release();
                    server.replies.push(BrainFixture.text("Okay."));
                    P.turn(conn, "Ask something else.");
                    await wait(() => last().capture.kind === "closed" && last().turn.kind === "none"
                        && last().speech.reply.kind === "none" && last().playback.kind === "idle",
                    "the next question finishes");
                    assert.equal(waiting(), true, "another question keeps the first wait");
                }
                if (["stop", "close"].includes(voiceStage))
                    await wait(() => !waiting(), "the real user intent ends the wait");
                if (voiceStage === "muted") {
                    send({ type: "intent", intent: "voice-mute" });
                    await wait(() => last().voiceMute.kind === "on", "the real voice is muted");
                }
                const beforeAnswer = last();
                assert.equal(beforeAnswer.gen, voiceStage === "close" ? gen + 1 : gen);
                if (voiceStage === "close") assert.equal(beforeAnswer.conversation.kind, "ended");
                const protectedAnswer = ["marked", "secret", "dismissed", "stale-screen"].includes(voiceStage);
                const answer = protectedAnswer ? "Private detail. ".repeat(2500)
                    + (voiceStage === "secret" ? "sk-ant-abcdefghijklmnopqrstuv" : "This answer stays on screen.")
                    : voiceStage === "muted" ? "Private detail. ".repeat(25000) : "The build passed.";
                const status = JSON.parse(fs.readFileSync(packageState));
                const requests = () => fs.readFileSync(callsFile, "utf8").trim().split("\n").map(JSON.parse)
                    .filter(call => call.record !== undefined);
                const forwardingCall = requests()[0];
                const receipt = { key: forwardKey, request: forwardingCall.record.request.ref };
                status.waits[receipt.key] = { state: "answered", answer: "answer-1", exit: 0 };
                status.answers = [{ ...receipt, answer: "answer-1", text: answer }];
                if (protectedAnswer && voiceStage !== "secret") status.answers[0].screen_only = true;
                const publish = () => {
                    fs.writeFileSync(packageState + ".incoming", JSON.stringify(status));
                    fs.renameSync(packageState + ".incoming", packageState);
                };
                // Capture playback before the action that can start it. A short
                // answer can finish before the next poll sees the cleared card.
                let start = messages.length;
                if (voiceStage === "cut") conn.voice.push(4 * PCM_RATE * 2);
                publish();
                const answerFrames = () => conn.events.filter(value => P.kind(value) === P.SPEAK
                    && P.words(value).includes(voiceStage === "muted" ? "Private detail." : answer));
                const cards = () => messages.filter(m => m.type === "forward-answer");
                const kept = () => JSON.parse(fs.readFileSync(path.join(directories.state, "forward-receipts.json"), "utf8"));
                if (voiceStage === "foreign") {
                    await wait(() => last().approval.kind === "held" && last().approval.purpose === "release",
                        "the file result prevents automatic release of the answer");
                    assert.equal(answerFrames().length, 0);
                    start = messages.length;
                    await confirm();
                    await wait(() => last().approval.kind === "none", "the release approval finishes");
                }
                const plays = ["active", "cut", "replacement", "two", "foreign"].includes(voiceStage);
                if (plays) {
                    await wait(() => answerFrames().length > 0 || voiceStage !== "foreign" && last().approval.kind === "held",
                        "the existing voice speaks the correlated package answer");
                    assert.equal(last().approval.kind, "none", "the answer plays without a pending card");
                    assert.equal(P.words(answerFrames()[0]), "From my main brain: " + answer);
                    const frames = () => sent().filter(frame => P.kind(frame.frame) === P.SPEAK && frame.labels.includes("agent"));
                    assert.equal(frames()[0].records.find(row => row.kind === "release")?.forwardRef,
                        voiceStage === "foreign" ? undefined : receipt.request);
                    if (voiceStage !== "cut") {
                        await wait(() => messages.slice(start).some(m => m.state?.playback.kind === "playing") && last().playback.kind === "idle"
                            && kept().length === 0,
                            "the private speaker plays the released words to completion");
                        if (voiceStage === "two") {
                            const key = "forward-" + "b".repeat(64);
                            status.forward.key = key;
                            status.waits[key] = null;
                            publish();
                            press();
                            await wait(() => last().capture.kind === "open", "capture opens for the second question");
                            await release();
                            server.replies.push(BrainFixture.calls({ id: "second_call", name: "fleet_forward", arguments: { text: "Check the tests." } }),
                                BrainFixture.text("Sent."));
                            P.turn(conn, "Check the tests.");
                            await wait(waiting, "the second request gets its own receipt");
                            await wait(() => last().turn.kind === "none" && last().playback.kind === "idle"
                                && last().speech.reply.kind === "none", "the second request finishes");
                            const request = requests()[1].record.request.ref;
                            status.waits[key] = { state: "answered", answer: "answer-2", exit: 0 };
                            status.answers.push({ key, request, answer: "answer-2", text: "The tests passed." });
                            publish();
                            await wait(() => frames().length === 2 || last().approval.kind === "held", "the second answer reaches the reader");
                            assert.equal(last().approval.kind, "none");
                            assert.equal(P.words(frames()[1].frame), "From my main brain: The tests passed.");
                            assert.equal(frames()[1].records[0]?.forwardRef, request);
                            await wait(() => kept().length === 0, "playback settles the second receipt");
                        }
                        assert.deepEqual(cards(), []);
                    } else {
                        await wait(() => last().playback.kind === "playing", "the forwarded answer starts playing before Stop");
                        send({ type: "intent", intent: "stop" });
                    }
                }
                if (!plays || voiceStage === "cut") {
                    await wait(() => cards().some(m => !m.more), "the entire matched answer reaches the shell for its notification");
                    assert.equal(cards().filter(m => !m.more).length, 1);
                    assert.ok(cards().every(m => m.key === receipt.key));
                    assert.ok(cards().every(m => m.screen_only === (protectedAnswer ? true : undefined)));
                    assert.equal(cards().map(m => m.text).join(""), answer);
                    assert.ok(kept().some(row => row.key === receipt.key), "a written packet alone does not consume the receipt");
                    const screenLine = () => sent().filter(frame => P.kind(frame.frame) === P.SPEAK
                        && P.words(frame.frame) === "The answer is on the screen.");
                    if (protectedAnswer) assert.equal(screenLine().length, 0);
                    if (voiceStage === "stale-screen") {
                        send({ type: "intent", intent: "stop" });
                        await wait(() => last().stops !== beforeAnswer.stops, "Stop ends the issuing conversation's permission");
                    }
                    const shown = protectedAnswer && voiceStage !== "dismissed";
                    start = messages.length;
                    send({ type: "forward-notice", key: receipt.key, delivery: shown ? "shown" : "delivered" });
                    await wait(() => kept().length === 0, "the shell acknowledgement consumes that receipt");
                    if (voiceStage !== "cut") assert.equal(answerFrames().length, 0, "the late or muted answer stays off the speaker");
                    if (protectedAnswer) {
                        if (shown && voiceStage !== "stale-screen") {
                            await wait(() => screenLine().length === 1, "the voice confirms the local display");
                            assert.deepEqual(screenLine()[0].labels, ["desktop"]);
                            await wait(() => messages.slice(start).some(m => m.state?.playback.kind === "playing")
                                && last().speech.reply.kind === "none" && last().playback.kind === "idle",
                                "the fixed line finishes");
                            const next = server.requests.length;
                            press();
                            await wait(() => last().capture.kind === "open", "capture opens for the next question");
                            await release();
                            server.replies.push(BrainFixture.text("Okay."));
                            P.turn(conn, "What happened?");
                            await wait(() => server.requests[next]?.body != null, "the next turn sends its history");
                        } else assert.equal(screenLine().length, 0);
                        const output = JSON.stringify([server.requests, conn.events, sent(), rows(), stderr,
                            messages.filter(m => m.type !== "forward-answer")]);
                        assert.ok(!output.includes("Private detail.") && !output.includes("sk-ant-abcdefghijklmnopqrstuv"));
                    }
                }
                assert.equal(last().gen, beforeAnswer.gen, "the answer never opens a conversation");
                if (voiceStage === "close") assert.equal(last().conversation.kind, "ended");
                child.stdin.end();
                assert.equal((await closed)[0], 0, stderr);
                return;
            }
            // What a brain may write around its words: a tool call as an element, a bare JSON value and markup.
            const answer = '<tool_call>{"name": "files_delete"}</tool_call> {"deleted": true} **Completed.** Visit https://example.com.';
            const result = only === "voice-acted" ? "Completed." : answer;
            if (only === "action" || only === "voice-acted") server.replies.push(BrainFixture.calls({ id: "delete_call", name: "files_delete", arguments: { path: victim } }),
                only === "voice-acted" ? BrainFixture.text({ wait: heldReply }, result) : BrainFixture.text(result));
            else if (forward) {
                server.replies.push(BrainFixture.calls({ id: "forward_request", name: "fleet_forward", arguments: { text: "What is the time?" } }));
                if (only === "forward-no") server.replies.push(BrainFixture.calls({ id: "replacement_request", name: "fleet_forward",
                    arguments: { text: "Ask about the weather." } }));
                server.replies.push(BrainFixture.text("The request was handled."));
            }
            else if (only === "release") server.replies.push(BrainFixture.calls({ id: "read_call", name: "files_read", arguments: { path: victim } }),
                BrainFixture.text("The private result was withheld."));
            else if (only === "display") {
                send({ type: "intent", intent: "voice-mute" });
                await wait(() => last().voiceMute.kind === "on", "the voice is muted");
                server.replies.push(BrainFixture.text("One. Two. Three."));
                conn.voice = [480000, 4800, 4800];
                conn.caption = "First.";
            } else if (only === "heard") {
                server.replies.push(BrainFixture.text("One. Two."));
                conn.voice = [4800, 4800];
            } else if (only === "failover")
                // The primary's stream is cut after its first frame, a cause
                // that fails over; the backup, the same local server, answers.
                server.replies.push(BrainFixture.text({ wait: { then: (_, reject) => reject(new Error("fixture: primary stream cut")) } }),
                    BrainFixture.text("Backup answered."));
            else if (only === "stale") server.replies.push([{ wait: heldReply },
                ...BrainFixture.calls({ id: "stale_delete", name: "files_delete", arguments: { path: victim } })]);
            else {
                server.replies.push(BrainFixture.text({ wait: heldReply }, "Late reply."));
                if (only === "replacement") server.replies.push(BrainFixture.text("Current reply."));
            }
            if (only === "voice-acted" && voiceStage !== "active") conn.voice = [4800];
            conn.play("turn");
            await wait(() => server.requests[0]?.body !== null && server.requests.length > 0, "the configured brain receives the delegation");
            await wait(() => stderr.includes("jarvis: info brain=turn-requested") && stderr.includes("jarvis: info input-aggregate=text"),
                "recognized input and turn execution request have identity-bound diagnostics");
            for (const line of stderr.split("\n").filter(line => /jarvis: info (?:input-aggregate=text|brain=turn-requested)/.test(line)))
                assert.match(line, / gen=\d+ (?:capture|op)=\d+ time=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/);
            const first = server.requests[0].body;
            assert.ok(first.messages.some(value => value.role === "user" && value.content.includes("What is the time?")));
            assert.equal(first.model, "fixture-model");
            assert.ok(Array.isArray(first.tools) && first.tools.some(value => value.function.name === "files_delete"), "the configured router offers its tools");
            if (forward) {
                await wait(() => last().approval.kind === "held", "the forward is held");
                const card = last().approval;
                assert.equal(card.tool, "fleet.forward");
                const forwards = () => fs.readFileSync(callsFile, "utf8").trim().split("\n").map(JSON.parse)
                    .filter(call => call.argv[0] === "forward");
                if (only === "forward-yes") {
                    press();
                    await release();
                    P.turn(conn, "Yes.");
                    await wait(() => messages.some(m => m.type === "transcript" && m.text === "Yes."), "the unpresented answer arrives");
                    assert.equal(last().approval.op, card.op, "an unseen card grants nothing");
                } else {
                    send({ type: "shown", id: card.id });
                    await wait(() => last().approval.shownAt !== null, "the first card is presented");
                    fs.writeFileSync(offset, "1200");
                    press();
                    await release();
                    await wait(() => last().capture.kind === "closed", "the old answer is committed");
                    send({ type: "intent", intent: "cancel", id: card.id });
                    await wait(() => last().approval.kind === "held" && last().approval.op !== card.op, "a second forward is held");
                    const replacement = last().approval.op;
                    send({ type: "shown", id: last().approval.id });
                    await wait(() => last().approval.op === replacement && last().approval.shownAt !== null, "the replacement card was presented");
                    fs.writeFileSync(offset, "2500");
                    P.turn(conn, "Yes.");
                    await wait(() => messages.some(m => m.type === "transcript" && m.text === "Yes."), "the superseded answer arrives");
                    assert.equal(last().approval.op, replacement, "an earlier recording cannot confirm this request");
                    assert.deepEqual(forwards(), [], "the superseded recording grants no forward");
                }
                send({ type: "shown", id: last().approval.id });
                await wait(() => last().approval.shownAt !== null, "the current card was presented");
                fs.writeFileSync(offset, "2500");
                press();
                await release();
                const text = only === "forward-yes" ? "Yes." : "No.";
                P.turn(conn, text);
                const turns = only === "forward-yes" ? 2 : 3;
                await wait(() => server.requests[turns - 1]?.body != null && last().approval.kind === "none", "the spoken answer resolves the request");
                assert.deepEqual(forwards().map(call => [call.record.confirmation.method, call.record.request.text]),
                    only === "forward-yes" ? [["voice", "What is the time?"]] : []);
                assert.equal(server.requests.length, turns);
                const history = server.requests[turns - 1].body.messages;
                assert.equal(history.some(message => message.role === "user" && ["Yes.", "No."].includes(message.content)), false,
                    "a held answer never becomes a separate brain request");
                assert.ok(history.some(message => message.role === "tool" && message.tool_call_id ===
                    (only === "forward-yes" ? "forward_request" : "replacement_request")));
            } else if (only === "action" || only === "voice-acted") {
                await wait(() => last()?.approval.kind === "held", "the router holds the destructive call");
                assert.equal(fs.existsSync(victim), true, "Policy blocks deletion before approval");
                const approval = last().approval;
                assert.equal(approval.physical, true);
                send({ type: "shown", id: approval.id });
                await wait(() => last().approval.shownAt !== null, "the action is drawn");
                fs.writeFileSync(offset, "1000");
                const geminiHeld = P === GEMINI && only === "action";
                if (geminiHeld) {
                    press();
                    await release();
                    await wait(() => last().capture.kind === "closed", "the recorder for the held request closes");
                    P.turn(conn, "One more thing.");
                    await wait(() => messages.some(m => m.type === "transcript" && m.stage === "final" && m.text === "One more thing."),
                        "the unrelated Gemini utterance completes while the card is held");
                    assert.equal(last().approval.op, approval.op);
                    assert.equal(server.requests.length, 1, "the original request still owns the held card");
                }
                send({ type: "intent", intent: "confirm", id: approval.id, digest: approval.digest, source: geminiHeld ? "button" : "key" });
                if (only === "voice-acted") {
                    await wait(() => !fs.existsSync(victim) && server.requests[1]?.body !== undefined && server.requests[1]?.body !== null,
                        "the approved action returns its tool result");
                    let ended = false;
                    server.requests[1].closed.then(() => { ended = true; });
                    if (voiceStage === "active") assert.equal(last().turn.kind, "thinking");
                    else {
                        await wait(() => last()?.speech.reply.kind === "none" && last()?.playback.kind === "idle",
                            "the voice is quiet before the held brain result");
                        conn.auto = 0;
                        const beforeReply = conn.count(P.SPEAK);
                        releaseReply();
                        await wait(() => last()?.turn.kind === "none" && conn.count(P.SPEAK) > beforeReply,
                            "the brain finishes with its acted result still queued for voice");
                        assert.equal(last().speech.reply.kind, "due");
                        if (voiceStage !== "queued") {
                            // Real output moves Session's ownership from due
                            // words to Audio, until Audio reports it played.
                            P.begin(conn, "acted_reply");
                            P.chunk(conn, 4800, 0x11, "acted_reply");
                            P.said(conn, "Completed.", "acted_reply");
                            await wait(() => last()?.playback.kind === "playing", "the acted result reaches Audio");
                            assert.equal(last().speech.reply.kind, "none");
                            if (voiceStage === "played") {
                                P.end(conn, "acted_reply");
                                await wait(() => last()?.playback.kind === "idle" && last()?.speech.reply.kind === "none",
                                    "the acted result is fully played");
                            }
                        }
                    }
                    conn.socket.destroy();
                    const restarted = voiceStage === "played";
                    // The daemon publishes the state before it writes the row,
                    // but the pipe can bring the state after the row is read.
                    await wait(() => (last().fault.kind !== "none" || last().restart.kind !== "none")
                        && rows().filter(row => row.kind === "fault").length === 1,
                        "the voice fault publishes its outcome and records its output boundary");
                    assert.equal(last().restart.kind, restarted ? "restarted" : "none",
                        "only a fully played acted result permits the idle voice restart");
                    assert.equal(last().fault.kind, restarted ? "none" : "voice-connection");
                    assert.deepEqual(rows().filter(row => row.kind === "fault").map(row => row.action), [restarted ? "restarted" : "stopped"]);
                    if (voiceStage === "active") await wait(() => ended, "the fault closes the active brain request");
                    child.stdin.end();
                    assert.equal((await closed)[0], 0, stderr);
                    return;
                }
                await wait(() => fs.existsSync(victim) === false && server.requests.length === 2 && conn.count(P.SPEAK) > 0
                    || ["error", "voice-connection"].includes(last()?.fault.kind),
                    "the approved result returns as spoken words");
                assert.ok(conn.count(P.SPEAK) > 0, JSON.stringify(last()?.fault));
                assert.equal(fs.existsSync(victim), false);
                assert.equal(server.requests.length, 2);
                assert.ok(server.requests[1].body.messages.some(value => value.role === "tool" && value.tool_call_id === "delete_call"));
                // The words leave one response at a time, so the sentence
                // count is the barrier; the assertions below read the frames.
                const speakable = require(path.join(kit.folder, "Speakable.js")).create("", { tools: [] });
                const sentences = [...speakable.push(answer), ...speakable.finish()].length;
                await wait(() => conn.count(P.SPEAK) >= sentences && last()?.turn.kind === "none", "every sentence of the result is spoken");
                const observed = sent().filter(value => P.kind(value.frame) === P.SPEAK);
                const commentary = conn.events.filter(value => P.kind(value) === P.SPEAK);
                assert.deepEqual(commentary.map(P.words).slice(-2), ["Completed.", "Visit example."], "the voice reads the brain's sentences and nothing else of its result text");
                assert.ok(rows().some(row => row.kind === "action" && row.effect === "destructive" && row.confirmed === "physical"));
                assert.deepEqual(observed.map(value => value.frame), commentary);
                // The result's sentences carry the turn's labels, a set the
                // audio frames before them never did.
                const audio = sent().find(value => P.kind(value.frame) !== P.SPEAK).labels.join(",");
                assert.ok(observed.some(value => value.labels.join(",") !== audio),
                    "a spoken frame carries another label set: " + JSON.stringify(sent().map(value => [P.kind(value.frame), value.labels])));
                const seen = new Set();
                assert.deepEqual({ check: "label-set-audit-before-send", audited: sent().map(value => {
                    const labels = value.labels.join(","), first = !seen.has(labels);
                    seen.add(labels);
                    return value.records.some(row => row.kind === "release" && row.decision === "send" && row.op === last().speech.op
                        && row.outcome === "pending" && row.args.labels === "[redacted]") === first;
                }).every(Boolean) },
                    { check: "label-set-audit-before-send", audited: true },
                    "the first frame of each label set has its own prior audit, and later frames of that set ride on it");
            } else if (only === "failover") {
                // The failover gives the conversation a new recipient set and
                // opens the voice again under the same stream.
                await wait(() => main.conns.some(value => value.rig === null && !value.taken), "the failover reconnects the voice");
                const again = main.conns.find(value => value.rig === null && !value.taken); again.taken = true;
                await wait(() => server.requests.length === 2 && last()?.turn.kind === "none", "the backup answers even before the voice is ready");
                again.auto = 1;
                await P.open(again);
                await wait(() => again.events.some(frame => P.kind(frame) === P.SPEAK && P.words(frame).includes("Backup answered.")),
                    "the replacement voice receives the existing delegation's reply");
                // Between the old session's last frame and the new session's
                // first, the reconnection writes the release to the new set.
                const frames = sent(), opening = P.kind(frames[0].frame);
                const reopened = frames.findIndex((value, index) => index > 0 && P.kind(value.frame) === opening);
                assert.ok(reopened > 0, "the new session sends its opening frame");
                const gap = rows().slice(frames[reopened - 1].before + frames[reopened - 1].records.length, frames[reopened].before)
                    .filter(row => row.kind === "release" && row.op === speech.op && row.outcome === "pending");
                assert.deepEqual({ check: "failover-reconnection-audit", rows: gap.length }, { check: "failover-reconnection-audit", rows: 1 },
                    "the reconnection to the failover's recipient set writes its own pending row before any frame");
                if (P === GEMINI) {
                    const originals = messages.filter(message => message.type === "transcript" && message.role === "user");
                    take(again);
                    press();
                    await wait(() => last().capture.kind === "open", "the re-opened Gemini voice captures another turn");
                    await release();
                    server.replies.push(BrainFixture.text("Done."));
                    P.turn(again, "Another request.");
                    await wait(() => messages.some(message => message.type === "transcript" && message.text === "Another request."),
                        "the new Gemini turn reaches History");
                    const next = messages.find(message => message.type === "transcript" && message.text === "Another request.");
                    assert.equal(next.gen, originals[0].gen);
                    assert.ok(originals.every(message => message.origin !== next.origin), "a reopened speech operation never reuses an input identity");
                }
            } else if (only === "release") {
                await wait(() => last()?.approval.kind === "held", "the whole recipient set asks for file release");
                assert.equal(last().approval.purpose, "release");
                assert.ok(last().approval.text.includes(PROVIDERS.find(row => row.id === P.keyProvider).label),
                    "release names the selected account provider");
                assert.equal(last().approval.text.includes(P.row), false, "release shows no adapter id");
                assert.equal(server.requests.length, 1, "no tool result reaches the brain while release is held");
                const waits = () => sent().filter(event => P.kind(event.frame) === P.SPEAK && event.labels.includes("desktop"));
                await wait(() => waits().length !== 0, "the voice announces the hold");
                assert.deepEqual(waits().map(event => P.words(event.frame)), ["I'm waiting for your permission."]);
                await wait(() => last().playback.kind === "playing", "the waiting line reaches playback");
                await wait(() => last().playback.kind === "idle", "the waiting line ends while the card is held");
                assert.equal(last().approval.purpose, "release");
                send({ type: "intent", intent: "cancel", id: last().approval.id });
                await wait(() => server.requests.length === 2 && conn.count(P.SPEAK) > 1, "the refused release completes with a withheld result");
                assert.equal(server.requests.length, 2);
                const tool = server.requests[1].body.messages.find(value => value.role === "tool");
                assert.equal(tool.tool_call_id, "read_call");
                assert.equal(tool.content.includes("fixture"), false, "the private file does not leave for the brain");
                assert.ok(rows().some(row => row.kind === "release" && row.decision === "ask"));
                assert.ok(rows().some(row => row.kind === "release" && row.decision === "withhold"));
                assert.equal(waits().filter(event => P.words(event.frame) === "I'm waiting for your permission.").length, 1,
                    "a hold speaks once");
            } else if (only === "display") {
                const displays = () => messages.filter(m => m.type === "display").map(m => m.text);
                const transcript = () => messages.filter(m => m.type === "transcript" && m.role === "assistant");
                await wait(() => last().playback.kind === "playing" && last().turn.kind === "none"
                    && transcript().length > 0, "the first sentence plays and the brain finishes");
                assert.equal(displays().at(-1), "One. Two. Three.");
                const count = displays().length;
                assert.deepEqual(transcript().map(m => m.text), ["First."]);
                assert.deepEqual(conn.events.filter(m => P.kind(m) === P.SPEAK).map(words), ["One."]);
                send({ type: "intent", intent: "voice-mute" });
                await wait(() => last().voiceMute.kind === "off", "mute off during playback");
                assert.equal(displays().length, count);
                send({ type: "intent", intent: "voice-mute" });
                await wait(() => last().voiceMute.kind === "on", "mute on during playback");
                assert.equal(displays().at(-1), "One. Two. Three.");
                send({ type: "intent", intent: "stop" });
                await wait(() => last().playback.kind === "idle", "Stop drops the rest");
                assert.equal(displays().at(-1), "");
                assert.ok(transcript().every(m => m.text === "First."));
                assert.equal(conn.count(P.SPEAK), 1);
            } else if (only === "heard") {
                assert.equal(messages.some(m => m.type === "display"), false, "no display message with the voice on");
                // The newest user message of the brain's request, by its index.
                const asked = async index => {
                    await wait(() => server.requests.length > index && server.requests[index].body !== null, "brain request " + index);
                    const content = server.requests[index].body.messages.filter(value => value.role === "user").at(-1).content;
                    // The shipped daemon hands each turn this computer's clock (VGS-2861).
                    assert.match(content, CLOCK_ITEM, "the turn carries the clock");
                    return content.replace(CLOCK_ITEM, "");
                };
                const playing = () => messages.some(value => value.type === "state" && value.state.playback.kind === "playing");
                // An uninterrupted reply: both responses play out, the user
                // presses Talk and speaks, and the brain is told nothing more.
                await wait(playing, "the first reply reaches the speaker");
                await until(() => last().playback.kind === "idle" && last().turn.kind === "none" || child.exitCode !== null,
                    "the first reply plays out", 10000);
                press();
                await wait(() => last().capture.kind === "open", "capture opens for the second turn");
                server.replies.push(BrainFixture.text("First part. Second part. Third part."));
                // 0.1 s of speech, then 20 s that the interruption cuts.
                conn.voice = [4800, 960000];
                const second = messages.length;
                await release();
                P.turn(conn, "And now?");
                assert.equal(await asked(1), "And now?", "an uninterrupted reply hands the brain no heard account");
                // Audio reports each paced write of at most 480 frames as one
                // level message. Twelve of them are more frames than the first
                // response's 2400 and the 1920 Audio holds back as unheard.
                await until(() => messages.slice(second).filter(value => value.type === "level" && value.level.playback > 0).length >= 12
                    || child.exitCode !== null, "the first response of the second reply is heard", 10000);
                press();
                // Capture opens once Audio's flush report has come.
                await wait(() => last().capture.kind === "open" && last().playback.kind === "idle", "capture opens after the flush");
                server.replies.push(BrainFixture.text({ wait: heldReply }, "Late reply."));
                await release();
                P.turn(conn, "Go on.");
                assert.equal(await asked(2), "[interrupted] The user heard only this part of your last reply: \"First part.\"\n\nGo on.",
                    "the brain is told the responses that played in full");
                // The third turn is cut while the brain still thinks: no word of it was spoken.
                press();
                await wait(() => last().capture.kind === "open", "capture opens for the fourth turn");
                server.replies.push(BrainFixture.text("Stopped."));
                await release();
                P.turn(conn, "Stop.");
                assert.equal(await asked(3), "[interrupted] The user heard none of your last reply.\n\nStop.",
                    "a reply cut before any response played reports an empty prefix");
                await wait(() => last()?.turn.kind === "none", "the last turn completes");
            } else {
                let requestClosed = false;
                server.requests[0].closed.then(() => { requestClosed = true; });
                if (only === "replacement") {
                    press();
                    await wait(() => last()?.capture.kind === "open", "the replacement captures real input");
                    await release();
                    P.turn(conn, "And now?");
                }
                else send({ type: "intent", intent: only === "interrupt" ? "talk-down" : "stop" });
                await wait(() => requestClosed, "cancel closes the old brain request");
                releaseReply();
                if (only === "replacement") {
                    await wait(() => server.requests.length === 2 && conn.count(P.SPEAK) > 0, "the new delegation returns after cancellation");
                    assert.equal(server.requests.length, 2);
                    const commentary = conn.events.filter(value => P.kind(value) === P.SPEAK);
                    assert.ok(commentary.every(value => !P.words(value).includes("Late")));
                } else {
                    if (only === "stale") {
                        await wait(() => last()?.turn.kind === "none", "Stop ends delegated work");
                        assert.equal(last().conversation.kind, "active", "Stop keeps the conversation open");
                        child.stdin.end();
                        await wait(() => conn.ended, "lease close releases the old speech transport");
                        closedAs("completed", undefined, "a stream that ends without a fault closes its rows as completed");
                    } else await wait(() => last()?.turn.kind === "none", "interrupt ends delegated work");
                    assert.ok(conn.events.filter(value => P.kind(value) === P.SPEAK).every(value => !P.words(value).includes("Late")),
                        "stale brain work never reaches the voice");
                }
                assert.equal(fs.existsSync(victim), true, "stale work starts no file action");
            }
            child.stdin.end();
            const [code, signal] = await closed;
            assert.equal(signal, null);
            assert.equal(code, 0, stderr);
            assert.equal(stderr.includes(KEY), false);
            if (only === "action" && P === REALTIME) assert.equal(
                stderr.split("\n").filter(line => line.startsWith("jarvis: info input-aggregate=text ")).length, 1,
                "the delivered capture aggregate is logged once");
        } finally {
            clearTimeout(deadline); releaseReply();
            if (["unheard", "aggregate"].includes(only)) fs.rmSync(vocabularyStandin, { force: true });
            if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
            await closed;
            if (ordinaryRecorder !== null) {
                fs.writeFileSync(recordTool, ordinaryRecorder);
                if (voiceStage.quick) fs.unlinkSync(volumeTool);
                for (const name of ["playback-record", "playback-bytes"])
                    fs.rmSync(path.join(process.env.HOME, name), { force: true });
            }
            if (keyringMode !== null) fs.unlinkSync(keyringMode);
            if (captureSilenceOwned) fs.unlinkSync(captureSilence);
            native?.close();
            fs.rmSync(captureSpeech, { force: true });
            fs.rmSync(captureRoom, { force: true });
            server.closeAll(); await server.close();
            fs.rmSync(victim, { force: true });
        }
    }

    // Gemini Live's own rows: the same rig, the Live API's message shapes.
    // The adapter names each user turn itself, so the rows read delegations
    // by order. The session rules both adapters share run above, once for each.
    const INPUT = "realtimeInput";
    const GSPEAK = GEMINI.SPEAK;
    const gaudio = event => Buffer.from(event.realtimeInput.audio.data, "base64");
    const gsent = conn => Buffer.concat(conn.events.filter(event => event.realtimeInput?.audio !== undefined).map(gaudio));
    function gsame(event, expected, label) {
        assert.equal(event.realtimeInput.audio.mimeType, "audio/pcm;rate=16000", label + ": the Live API's input rate");
        const actual = gaudio(event);
        assert.ok(actual.equals(expected), label + ": " + actual.length + " bytes");
    }
    // Partial words of the user's turn, and its end as the server marks it.
    const gpart = (conn, text) => conn.send({ serverContent: { inputTranscription: { text } } });
    const gfinished = conn => conn.send({ serverContent: { inputTranscription: { finished: true } } });
    // PCM samples as 16-bit little-endian bytes.
    const samples = values => Buffer.from(Int16Array.from(values).buffer);
    // The socket is open and setup has left; the server has not answered.
    const gstarting = (kit, options = {}) => starting(kit, { ...options, protocol: GEMINI });
    const grunning = (kit, options = {}) => running(kit, { ...options, protocol: GEMINI });
    const gconversing = (kit, options = {}) => conversing(kit, { ...options, protocol: GEMINI });
    // The words' model turn has started speaking.
    async function gspeaking(kit, options) {
        const { w, conn } = await gconversing(kit, options);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(GSPEAK);
        conn.send(gscript("reply-old"));
        return { w, conn };
    }

    async function groundTrip(kit) {
        const w = rig(kit, { protocol: GEMINI });
        const looked = lookups();
        w.dispatch("talk-down");
        assert.equal(lookups(), looked + 1, "the key is looked up when the session first needs it");
        assert.ok(w.handed.length === 1 && w.handed[0].every(byte => byte === 0), "the looked-up key is zeroed after the handshake");
        assert.deepEqual(w.urls.map(url => new URL(url).search), [""], "the engine's address carries no query: the key never enters a URL");
        const conn = await main.accept(w);
        assert.equal(conn.url, GEMINI_PATH + "?rig=" + w.id);
        assert.deepEqual([conn.headers["x-goog-api-key"], conn.headers.authorization], [KEY, undefined], "the key travels in Google's header alone");
        const setup = await conn.event("setup");
        assert.equal(conn.events.indexOf(setup), 0, "setup is the socket's first message");
        const guidance = kit.Guidance.compose("duplex", "duplex", "").instructions;
        const system = setup.setup.systemInstruction.parts[0].text;
        assert.ok(system.startsWith(guidance + "\n\n") && system.length > guidance.length + 2,
            "the voice's guidance, then the rule that it never answers on its own");
        assert.deepEqual({ ...setup.setup, systemInstruction: null }, { model: "models/" + GEMINI_ROW.model,
            generationConfig: { responseModalities: ["AUDIO"], speechConfig: { voiceConfig: { prebuiltVoiceConfig: { voiceName: "Zephyr" } } } },
            systemInstruction: null, inputAudioTranscription: {}, outputAudioTranscription: {},
            realtimeInputConfig: { activityHandling: "NO_INTERRUPTION" } });
        w.sink.write(Buffer.alloc(4800, 5));
        await turn();
        assert.equal(conn.count(INPUT), 0, "no audio before setupComplete");
        // Google may send a JSON message as a binary frame.
        conn.raw(Buffer.from(JSON.stringify(gscript("setup-complete"))), 2);
        gsame(await conn.event(INPUT), Buffer.alloc(3200, 5), "opening words wait for setupComplete, then leave once at 16 kHz");
        // Of each three samples at 24 kHz, the first and the mean of the
        // other two; the samples short of three wait for the next frame.
        w.sink.write(samples([0, 300, 600, 900, -1200, -1500, 7, 8]));
        gsame(await conn.event(INPUT), samples([0, 450, 900, -1350]), "the microphone is resampled to 16 kHz");
        w.sink.write(samples([10, 20, 31, 40]));
        gsame(await conn.event(INPUT), samples([7, 9, 20, 35]), "held samples lead the next frame");
        w.clock.advance(1000);
        await turn();
        assert.equal(conn.count(INPUT), 3, "no silence while capture feeds the session");
        w.dispatch("talk-up");
        await turn();
        await nativeEnd(conn);
        const sent = gsent(conn);
        w.clock.stall(2500);
        w.clock.advance(0);
        await conn.sync();
        assert.ok(gsent(conn).equals(sent), "released capture generates no PCM");
        conn.play("turn");
        await until(() => w.delegations.length === 1, "the user's turn reaches the brain");
        assert.equal(w.delegations[0].text, "What is the time?");
        assert.equal(say(w, "It is noon."), true);
        const spoken = await conn.event(GSPEAK);
        assert.deepEqual(spoken.clientContent, { turns: [{ role: "user", parts: [{ text: guidance + "\n\n" + JSON.stringify("It is noon.") }] }],
            turnComplete: true }, "one user turn: the voice's guidance, then the sentence as a JSON string");
        // A binary audio message and the text message after it keep their order.
        conn.raw(Buffer.from(JSON.stringify(gscript("reply-old"))), 2);
        conn.send(gscript("reply-old", 1));
        await until(() => bytes(w, 0x11) === 1440, "the reply reaches playback");
        assert.equal(bytes(w, 0x33), 0, "the voice's own answer to the turn never plays");
        assert.equal(w.transcripts.some(item => item.text.includes("twelve")), false, "nor is it captioned");
        assert.equal(w.phase, "speaking");
        w.clock.advance(1000);
        conn.play("late-old");
        await until(() => bytes(w, 0x11) === 1920, "later audio joins the playing reply");
        assert.deepEqual([w.state.playback.kind, w.starts], ["playing", 1], "a model turn in flight keeps its reply open");
        assert.deepEqual(w.spoken, [true], "a reply is Jarvis's spoken words, which voice mute silences");
        conn.play("done-old");
        await conn.sync();
        w.clock.advance(499);
        await turn();
        assert.equal(w.state.playback.kind, "playing", "the reply stays open for more words");
        w.clock.advance(1);
        await until(() => w.state.playback.kind === "idle", "the reply ends once no words wait");
        assert.deepEqual(w.collected, [], "the duplex engine collects no utterance");
        assert.equal(w.tools, 0, "the voice starts no action");
        assert.equal(w.state.fault.kind, "none");
        quiet(w, conn);
        return { w, conn };
    }

    async function gpreview(kit) {
        const w = rig(kit, { protocol: GEMINI, voice: "Puck" });
        w.dispatch("preview");
        const conn = await main.accept(w);
        assert.equal(GEMINI.voice(await GEMINI.open(conn)), "Puck", "the chosen voice speaks");
        assert.equal(w.sink, null, "no microphone opens");
        assert.equal(GEMINI.words(await conn.event(GSPEAK)), PREVIEW_LINE, "the preview's sentence, exactly");
        conn.play("reply-old");
        conn.play("done-old");
        await until(() => bytes(w, 0x11) === 1440, "the sentence reaches playback");
        assert.deepEqual(w.spoken, [false], "voice mute leaves a preview audible");
        w.clock.advance(500);
        await until(() => w.state.playback.kind === "idle", "the sentence plays out");
        w.clock.advance(0);
        await until(() => w.state.conversation.kind === "ended", "the played preview ends the conversation");
        assert.deepEqual([w.delegations.length, w.tools, w.state.fault.kind], [0, 0, "none"], "a preview asks no brain and starts nothing");
        quiet(w, conn);
        const other = rig(kit, { protocol: GEMINI, voice: "marin" });
        const opened = main.conns.length;
        other.dispatch("preview");
        await until(() => other.state.fault.kind === "voice-connection", "a voice Gemini does not offer fails the session");
        fault(other, "live=voice");
        assert.equal(main.conns.length, opened, "it opens no connection");
    }

    // A JSON message in a binary frame and the text message after it keep their order.
    async function gbinary(kit) {
        const { w, conn } = await gconversing(kit);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(GSPEAK);
        conn.raw(Buffer.from(JSON.stringify(gscript("reply-old"))), 2);
        conn.play("done-old");
        await until(() => bytes(w, 0x11) === 1440 || w.state.fault.kind === "voice-connection", "the binary audio plays before the turn's end");
        assert.equal(bytes(w, 0x11), 1440);
    }

    // An unasked turn that never ends holds every later word: it faults.
    async function gunbiddenTimeout(kit) {
        const { w, conn } = await gconversing(kit);
        conn.send(gscript("unbidden"));
        await conn.sync();
        assert.equal(say(w, "It is noon."), true);
        assert.equal(w.judged.filter(item => item.content.startsWith('{"clientContent"')).length, 0, "the words wait for that turn's end");
        await elapse(w, 29000);
        assert.equal(w.state.fault.kind, "none");
        await elapse(w, 1000);
        fault(w, "live=response-timeout");
        await until(() => conn.ended, "an unasked turn that never ends closes the socket");
    }

    // A cut model turn while words are asked for is not those words' audio.
    async function ginterrupted(kit) {
        const { w, conn } = await gspeaking(kit);
        await until(() => bytes(w, 0x11) === 1440, "the first audio plays");
        conn.play("interrupted");
        conn.send(gscript("reply-new"));
        conn.play("done-new");
        assert.equal(say(w, "Nothing changed."), true);
        assert.equal(GEMINI.words(await conn.event(GSPEAK)), "Nothing changed.", "the cut turn's end lets the next words leave");
        await conn.sync();
        assert.equal(bytes(w, 0x22), 0, "audio after the cut never plays");
        assert.equal(w.state.fault.kind, "none");
    }

    // The user's caption closes with the voice's own turn; the reply's
    // caption closes at the user's next words, and at the wire's bound.
    async function gcaptions(kit) {
        const { w, conn } = await gconversing(kit);
        assert.equal(say(w, "It is noon."), true);
        await conn.event(GSPEAK);
        conn.play("reply-old");
        conn.play("done-old");
        assert.equal(say(w, "Nothing changed."), true);
        await conn.event(GSPEAK);
        conn.play("reply-new");
        GEMINI.said(conn, "x\u0007".repeat(2500));
        conn.play("done-new");
        // finished is optional in the pinned transcription shape. This turn
        // closes at turnComplete, unlike the first turn's explicit finish.
        for (const event of geminiFixtures.scripts["turn-next"]) {
            const next = structuredClone(event);
            if (next.serverContent.inputTranscription !== undefined) delete next.serverContent.inputTranscription.finished;
            conn.send(next);
        }
        await conn.sync();
        const reply = "It is noon. Nothing changed." + "x ".repeat(2500);
        assert.deepEqual(w.transcripts, [
            { role: "user", text: "What is", stage: "partial", rev: 1 },
            { role: "user", text: "What is the time?", stage: "partial", rev: 2 },
            { role: "user", text: "What is the time?", stage: "final", rev: 3 },
            { role: "assistant", text: "It is noon.", stage: "partial", rev: 4 },
            { role: "assistant", text: "It is noon. Nothing changed.", stage: "partial", rev: 5 },
            { role: "assistant", text: reply.slice(0, 4096), stage: "partial", rev: 6 },
            { role: "assistant", text: reply.slice(0, 4096), stage: "final", rev: 7 },
            { role: "assistant", text: reply.slice(4096), stage: "partial", rev: 8 },
            { role: "assistant", text: reply.slice(4096), stage: "final", rev: 9 },
            { role: "user", text: "Stop.", stage: "partial", rev: 10 },
            { role: "user", text: "Stop. What changed?", stage: "partial", rev: 11 },
            { role: "user", text: "Stop. What changed?", stage: "final", rev: 12 }
        ], "the voice's own answer is never captioned");
        assert.equal(w.delegations.length, 2, "turnComplete delegates a transcription without an explicit finish");
        const [first, second] = w.delegations.map(event => w.speechOpens[0].op + ":" + event.delegation);
        assert.notEqual(first, second);
        assert.deepEqual(w.userOrigins, [first, first, first, second, second, second],
            "all caption segments use the same local identity as the delegation");
        assert.equal(w.delegations[1].text, "Stop. What changed?", "the provider's end closes the user's turn");
        quiet(w, conn);
    }

    // Each finished turn reaches the brain once; words after it start the next.
    async function gdelegation(kit, complete = false) {
        const { w, conn } = await gconversing(kit, { thinking: true });
        const task = w.delegations[0];
        const before = w.transcripts.length;
        GEMINI.heard(conn, "blank", " ");
        await conn.sync();
        assert.deepEqual([w.delegations.length, w.transcripts.length], [1, before], "a blank turn reaches no brain and no caption");
        // Words after the finished transcription, before the voice's own turn
        // ends, finish the delegated turn's caption and make no request.
        gpart(conn, "Later");
        gfinished(conn);
        await until(() => w.delegations.length === 2, "the finished words reach the brain");
        gpart(conn, " words");
        conn.send({ serverContent: { turnComplete: true } });
        await conn.sync();
        assert.deepEqual(w.delegations.map(item => item.text), ["What is the time?", "Later"], "no words reach the brain twice, or on their own");
        assert.deepEqual(w.transcripts.at(-1), { role: "user", text: "Later words", stage: "final", rev: w.transcripts.at(-1).rev },
            "the late words close the turn's caption");
        assert.equal(new Set(w.delegations.map(item => item.delegation)).size, 2, "each turn has its own identity");
        assert.equal(w.engine.commentary(task.delegation, kit.Policy.item("Stale words.", ["speech"])), false, "a replaced request takes no more words");
        assert.equal(say(w, "It is noon."), true);
        assert.equal(say(w, "It was noon before."), true);
        await conn.event(GSPEAK);
        conn.send(gscript("reply-old"));
        // The user speaks while the words' turn runs; the server ends that
        // turn, then the voice's own.
        gpart(conn, "Stop.");
        gfinished(conn);
        await until(() => w.delegations.length === 3, "a new turn replaces the request");
        conn.play("done-old");
        conn.send({ serverContent: { turnComplete: true } });
        await conn.sync();
        assert.equal(w.judged.filter(item => item.content.startsWith('{"clientContent"')).length, 1, "words waiting for a replaced request never leave");
        await stopReplacement(w, complete);
    }

    // The hold: each user turn's words arm it, and the voice's own turn ends
    // it at its turnComplete. A line the brain speaks inside the delegation,
    // as the engine's acknowledgement does, waits for it, whatever that turn
    // carries and whenever the finished words come. [name, the voice's own
    // turn after the user's finished words].
    const ACK = "One moment.";
    const OWN = [
        ["silent", [{ serverContent: { turnComplete: true } }]],
        ["thinking first", [{ serverContent: { modelTurn: { parts: [{ text: "Fixture thinking.", thought: true }] } } },
            ...geminiFixtures.scripts.unbidden]],
        ["audio after the finished words", geminiFixtures.scripts.unbidden]
    ];
    async function gheld(kit) {
        for (const [name, own] of OWN) {
            const { w, conn } = await grunning(kit, { ack: ACK });
            const asked = () => w.judged.filter(item => item.content.startsWith('{"clientContent"')).length;
            gpart(conn, "What is the time?");
            gfinished(conn);
            await until(() => w.delegations.length === 1, name + ": the finished words reach the brain");
            for (const message of own.slice(0, -1)) conn.send(structuredClone(message));
            await conn.sync();
            assert.equal(asked(), 0, name + ": no words leave while the voice's own turn runs");
            conn.send(structuredClone(own.at(-1)));
            assert.equal(GEMINI.words(await conn.event(GSPEAK)), ACK, name + ": the acknowledgement leaves once that turn ends");
            assert.equal(say(w, "It is noon."), true);
            conn.play("reply-old");
            conn.play("done-old");
            assert.equal(GEMINI.words(await conn.event(GSPEAK)), "It is noon.", name + ": the brain's sentence leaves next");
            conn.play("reply-new");
            conn.play("done-new");
            await until(() => bytes(w, 0x22) === 1440, name + ": the brain's sentence plays");
            assert.deepEqual([bytes(w, 0x11), bytes(w, 0x33)], [1440, 0], name + ": each asked turn plays as its own; the voice's own never");
            w.clock.advance(500);
            await until(() => w.state.playback.kind === "idle", name + ": the reply plays out");
            assert.equal(w.engine.heard(w.delegations[0].delegation).text(null), "It is noon.", name + ": the brain's sentence is what was heard");
            await elapse(w, 31000);
            assert.equal(w.state.fault.kind, "none", name + ": no wait outlives the voice's turn");
        }
    }

    async function geminiHeldRequest(kit) {
        const { w, conn } = await gconversing(kit, { thinking: true });
        const original = w.state.turn;
        const card = { id: "check", digest: "e".repeat(64), physical: true, text: "Do this?",
            tool: "fixture", timeoutMs: 5000, cancellable: false };
        w.dispatch("approval", { ...card, gen: original.gen, op: original.op });
        const hold = w.state.approval;
        w.dispatch("shown", { id: hold.id, gen: hold.gen, op: hold.op });
        w.dispatch("talk-down");
        await conn.sync();
        w.sink.write(Buffer.alloc(4800, 5));
        await conn.event(APPEND);
        w.dispatch("talk-up");
        await nativeEnd(conn);
        conn.nativeSend({ serverContent: { inputTranscription: { text: "Another question." } } });
        await conn.sync();
        assert.equal(say(w, "The original request is pending."), true);
        assert.equal(conn.count(GSPEAK), 0, "queued speech waits behind the user's native turn");
        conn.nativeSend({ serverContent: { inputTranscription: { finished: true } } });
        await conn.sync();
        assert.equal(w.delegations.length, 1);
        assert.equal(w.state.approval.op, hold.op);
        w.clock.advance(TAP);
        w.dispatch("confirm", { id: hold.id, digest: hold.digest, gen: hold.gen, source: "button" });
        assert.equal(w.tools, 1);
        assert.equal(say(w, "The original action completed."), true, "the confirmed turn still owns Gemini's reply");
        conn.nativeSend({ serverContent: { turnComplete: true } });
        assert.equal(GEMINI.words(await conn.event(GSPEAK)), "The original request is pending.");
        conn.play("reply-old");
        conn.play("done-old");
        assert.equal(GEMINI.words(await conn.event(GSPEAK)), "The original action completed.");
        w.dispatch("close");
    }

    // A model turn while no words are asked for holds the voice, even one
    // that opens with thinking and no user words before it.
    async function gthought(kit) {
        const { w, conn } = await gconversing(kit);
        conn.send({ serverContent: { modelTurn: { parts: [{ text: "Fixture thinking.", thought: true }] } } });
        await conn.sync();
        assert.equal(say(w, "It is noon."), true);
        assert.equal(w.judged.filter(item => item.content.startsWith('{"clientContent"')).length, 0, "no words leave while that turn runs");
        conn.send({ serverContent: { turnComplete: true } });
        assert.equal(GEMINI.words(await conn.event(GSPEAK)), "It is noon.", "the words leave once it ends");
    }

    // Every message the session causes and does not read, a 1 MiB frame and a turn at its bound.
    async function gunread(kit) {
        const { w, conn } = await gspeaking(kit);
        conn.play("unread");
        const frame = JSON.stringify({ usageMetadata: { pad: "" } });
        conn.raw(frame.replace('"pad":""', '"pad":"' + "m".repeat(FRAME - frame.length) + '"'));
        conn.play("done-old");
        gpart(conn, "x".repeat(TURN));
        gfinished(conn);
        await until(() => w.delegations.length === 2 || w.state.fault.kind === "voice-connection", "the unread messages are judged");
        assert.equal(w.state.fault.kind, "none", "unread messages, a 1 MiB frame and a turn at its bound are kept");
    }

    const gcompleted = change => conn => conn.raw(goff("turn", change));
    const gaudioRow = change => conn => conn.raw(goff("reply-old", event => {
        Object.assign(event.serverContent.modelTurn.parts[0].inlineData, change);
        return event;
    }));
    const growsList = [
        ["go-away-type", grunning, conn => conn.raw(JSON.stringify({ goAway: { timeLeft: 120 } })), "live=frame-shape"],
        ["go-away-duration", grunning, conn => conn.raw(JSON.stringify({ goAway: { timeLeft: "120ms" } })), "live=frame-shape"],
        ["tool-call", grunning, conn => conn.play("tool-call"), "live=message type=toolCall"],
        ["tool-cancel", grunning, conn => conn.play("tool-cancel"), "live=message type=toolCallCancellation"],
        ["unknown", grunning, conn => conn.raw(JSON.stringify({ realtimeOutput: {} })), "live=message type=realtimeOutput"],
        ["two-kinds", grunning, conn => conn.raw(JSON.stringify({ ...gscript("setup-complete"), ...gscript("turn") })), "live=frame-shape"],
        ["voice-activity-type", grunning, conn => conn.raw(JSON.stringify({ voiceActivity: { type: "ACTIVITY_PAUSE" } })), "live=voice-activity type=ACTIVITY_PAUSE"],
        ["voice-activity-shape", grunning, conn => conn.raw(JSON.stringify({ voiceActivity: { type: 7 } })), "live=frame-shape"],
        ["grounding", grunning, conn => conn.raw(JSON.stringify({ serverContent: { groundingMetadata: {} } })), "live=content field=groundingMetadata"],
        ["function-part", gspeaking, conn => conn.raw(JSON.stringify({ serverContent: { modelTurn: { parts: [{ functionCall: { name: "files_delete" } }] } } })),
            "live=part"],
        ["rate", gspeaking, gaudioRow({ mimeType: "audio/pcm;rate=16000" }), "live=format"],
        ["wav", gspeaking, gaudioRow({ mimeType: "audio/wav" }), "live=format"],
        ["odd-audio", gspeaking, gaudioRow({ data: "AAAA" }), "live=output-audio"],
        ["not-base64", gspeaking, gaudioRow({ data: "AAAAAA=A" }), "live=output-audio"],
        ["flag", grunning, conn => conn.raw(JSON.stringify({ serverContent: { turnComplete: "yes" } })), "live=frame-shape"],
        ["transcript-shape", grunning, gcompleted(event => ({ serverContent: { inputTranscription: { text: 7 } } })), "live=frame-shape"],
        ["turn-size", grunning, conn => gpart(conn, "x".repeat(TURN + 1)), "live=turn-size"],
        ["json", grunning, conn => conn.raw("{"), "live=frame-json"],
        ["binary", grunning, conn => conn.raw(Buffer.from([0xff, 0xfe]), 2), "live=frame-binary"],
        ["frame-size", grunning, conn => conn.raw("x".repeat(FRAME + 1)), "live=frame-size"],
        // Bytes over the bound that decode to fewer characters than it.
        ["binary-size", grunning, conn => conn.raw(Buffer.from("\u00e9".repeat(FRAME / 2 + 1)), 2), "live=frame-size"],
        ["kind-text", grunning, conn => conn.raw(JSON.stringify({ [PRIVATE + " kind"]: {} })), "live=message type=unrecognized"],
        ["shape", grunning, conn => conn.raw("[1]"), "live=frame-shape"],
        ["setup-twice", grunning, conn => conn.play("setup-complete"), "live=event-order"],
        ["early-turn", gstarting, conn => conn.nativeSend(gscript("turn")), "live=event-order"],
        ["reset", grunning, conn => conn.socket.destroy(), "live=disconnected code=1006"]
    ];
    async function gfailures(kit, only = null) {
        const selected = growsList.filter(([name]) => only === null || name === only);
        assert.ok(selected.length > 0, "fault row " + only);
        for (const [name, stage, act, reason] of selected) {
            const { w, conn } = await stage(kit);
            const delegations = w.delegations.length;
            act(conn, w);
            if (stage === gstarting) conn.play("setup-complete");
            await conn.sync();
            fault(w, reason);
            assert.equal(w.state.speech.kind, "closed", name + " releases the session");
            assert.equal(w.state.conversation.kind, "ended", name + " ends the conversation: no silent provider switch");
            assert.deepEqual([w.delegations.length, w.tools], [delegations, 0], name + " reaches no brain and no action");
            await until(() => conn.ended, name + " closes the socket");
            quiet(w, conn);
        }
    }

    async function gredirect(kit) {
        const w = rig(kit, { protocol: GEMINI, redirect: true });
        w.dispatch("talk-down");
        await until(() => w.state.fault.kind === "voice-connection", "a redirect ends the conversation");
        fault(w, "live=disconnected code=1006");
        await turn();
        assert.equal([...main.conns, ...other.conns].filter(conn => conn.rig === String(w.id)).length, 0, "no connection follows the redirect");
        quiet(w);
    }

    async function gstartTimeout(kit) {
        const { w, conn } = await gstarting(kit);
        await elapse(w, 19999);
        assert.equal(w.state.fault.kind, "none");
        w.clock.advance(1);
        fault(w, "live=start-timeout");
        await until(() => conn.ended, "start timeout closes the socket");
    }

    async function gkeys(kit) {
        const looked = lookups();
        const elsewhere = rig(kit, { protocol: GEMINI, key: "elsewhere" });
        elsewhere.dispatch("talk-down");
        fault(elsewhere, "net=key-origin");
        assert.equal(lookups(), looked, "a key bound to another origin is refused before any lookup");
        const missing = rig(kit, { protocol: GEMINI, key: null });
        missing.dispatch("talk-down");
        fault(missing, "live=no-key");
        await turn();
        const own = [elsewhere.id, missing.id].map(String);
        assert.equal([...main.conns, ...other.conns].filter(conn => own.includes(conn.rig)).length, 0, "no connection without a usable key");
        quiet(elsewhere);
    }

    async function grelease(kit) {
        const { w, conn } = await gstarting(kit);
        conn.play("setup-complete");
        w.sink.write(Buffer.alloc(960, 5));
        await until(() => w.state.fault.kind === "voice-connection", "a withheld frame faults");
        fault(w, "live=release-withhold");
        await until(() => conn.ended, "the withheld session closes");
        assert.equal(conn.count(INPUT), 0, "a withheld frame writes nothing");
    }

    async function greleaseConnect(kit) {
        const w = rig(kit, { protocol: GEMINI });
        w.dispatch("talk-down");
        fault(w, "live=release-withhold");
        await turn();
        assert.equal(main.conns.filter(conn => conn.rig === String(w.id)).length, 0, "a withheld connection opens no socket");
    }

    const cases = { roundTrip, preview, vocabulary, captureOrigin, fragmentedInput, nativeInput, inputOutcomes, quietInput, stoppedInput, inputFrame, nativeResultsBound, keyRefused, closing, captions, earlyCaptions, emptyCaptionAtClose, interruptPlaying,
        capIdle, capActive, capAutomatic, capFinishing, capUnfinished, capConnectingInput, capQueuedSpeech, capCutSpeech, capTeardown, capStop, capExpiry, capWallClock, capFallback,
        interruptQueued, replacedReply, heardAccount, replyDue, replyDueCarried, releaseDue, releasePlaying, labels, failures, unread, redirect,
        startTimeout, responseTimeout, responseEnded, keys, opening, releaseLifetime, pacing, replyQueue, backlog, delegation, idleDelegation: kit => delegation(kit, true), lineQueue, violations, speechProvenance,
        daemonDelegation, daemonStale: kit => daemonDelegation(kit, "stale"), daemonRelease: kit => daemonDelegation(kit, "release"),
        daemonReplacement: kit => daemonDelegation(kit, "replacement"), daemonInterrupt: kit => daemonDelegation(kit, "interrupt"),
        daemonHeard: kit => daemonDelegation(kit, "heard"), daemonPreview: kit => daemonDelegation(kit, "preview"),
        daemonForwardYes: kit => daemonDelegation(kit, "forward-yes"), daemonForwardNo: kit => daemonDelegation(kit, "forward-no"),
        daemonWrongKey: kit => daemonDelegation(kit, "wrong-key"), daemonKeyringUnlock: kit => daemonDelegation(kit, "keyring-unlock"),
        daemonForwardedAnswer: kit => daemonDelegation(kit, "forwarded-answer"),
        daemonForwardedAnswerCut: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "cut"),
        daemonForwardedAnswerStopped: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "stop"),
        daemonForwardedAnswerClosed: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "close"),
        daemonForwardedAnswerReplaced: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "replacement"),
        daemonForwardedAnswerTwo: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "two"),
        geminiForwardedAnswer: kit => daemonDelegation(kit, "forwarded-answer", GEMINI),
        daemonForwardedAnswerForeign: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "foreign"),
        daemonForwardedAnswerMuted: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "muted"),
        daemonForwardedAnswerMarked: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "marked"),
        daemonForwardedAnswerSecret: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "secret"),
        daemonForwardedAnswerDismissed: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "dismissed"),
        daemonForwardedAnswerStaleScreen: kit => daemonDelegation(kit, "forwarded-answer", REALTIME, "stale-screen"),
        geminiFailoverOrigins: kit => daemonDelegation(kit, "failover", GEMINI),
        geminiForwardCompletion: kit => daemonDelegation(kit, "gemini-forward-completion", GEMINI),
        daemonFailover: kit => daemonDelegation(kit, "failover"),
        mutedDisplay: async kit => {
            for (const P of [REALTIME, GEMINI]) await daemonDelegation(kit, "display", P);
        },
        daemonVoiceFault: kit => daemonDelegation(kit, "voice-fault"),
        daemonUnheard: kit => daemonDelegation(kit, "unheard"),
        daemonAggregate: kit => daemonDelegation(kit, "aggregate"),
        daemonNoisyTail: kit => daemonDelegation(kit, "noisy-tail"),
        daemonCaptureTeardown: kit => daemonDelegation(kit, "teardown-stdout"),
        daemonVoiceActedFault: async kit => {
            for (const stage of ["active", "queued", "playing", "played"]) await daemonDelegation(kit, "voice-acted", REALTIME, stage);
        },
        groundTrip, gpreview, gheld, geminiHeldRequest, gthought, gunbiddenTimeout, gbinary, ginterrupted, gcaptions, gdelegation, idleGeminiDelegation: kit => gdelegation(kit, true), gunread, gfailures, gcapWarnings,
        gredirect, gstartTimeout, gkeys,
        ...Object.fromEntries(["action", "stale", "release", "replacement", "interrupt", "heard", "preview", "wrong-key", "noisy-tail"]
            .map(only => ["geminiDaemon-" + only, kit => daemonDelegation(kit, only, GEMINI)])) };
    // The session rules both adapters keep, which run once for each: the
    // Realtime rows above take the adapter as their second argument.
    const SHARED = ["fragmentedInput", "nativeInput", "inputOutcomes", "quietInput", "stoppedInput", "inputFrame", "nativeResultsBound", "keyRefused", "closing", "interruptPlaying", "interruptQueued",
        "capIdle", "capActive", "capAutomatic", "capFinishing", "capUnfinished", "capConnectingInput", "capQueuedSpeech", "capCutSpeech", "capTeardown", "capStop",
        "replacedReply", "heardAccount", "replyDue", "replyDueCarried", "releaseDue", "releasePlaying", "labels", "responseTimeout", "responseEnded", "opening",
        "releaseLifetime", "pacing", "replyQueue", "backlog", "lineQueue", "violations", "speechProvenance"];
    // Realtime's own rows and the Gemini Live rows that hold the same rule
    // for that adapter's messages.
    const GEMINI_CASE = { roundTrip: "groundTrip", preview: "gpreview", captions: "gcaptions", delegation: "gdelegation", unread: "gunread",
        redirect: "gredirect", startTimeout: "gstartTimeout", keys: "gkeys" };
    const withheld = ["Policy.js", "const current = item(value.content, value.labels);",
        'const current = item(value.content, value.labels);\n    if (String(current.content).includes("input_audio_buffer.append")) return { kind: "withhold", content: "[withheld]", labels: current.labels };'];
    const withheldConnect = ["Policy.js", "const current = item(value.content, value.labels);",
        'const current = item(value.content, value.labels);\n    if (String(current.content).includes("/v1/realtime")) return { kind: "withhold", content: "[withheld]", labels: current.labels };'];
    const geminiWithheld = ["Policy.js", "const current = item(value.content, value.labels);",
        'const current = item(value.content, value.labels);\n    if (String(current.content).startsWith(\'{"realtimeInput"\')) return { kind: "withhold", content: "[withheld]", labels: current.labels };'];
    const geminiWithheldConnect = ["Policy.js", "const current = item(value.content, value.labels);",
        'const current = item(value.content, value.labels);\n    if (String(current.content).includes("/ws/")) return { kind: "withhold", content: "[withheld]", labels: current.labels };'];
    let controls = 0;
    async function control(name, needle, replacement, check, adapter = REALTIME) {
        currentCase = "control=" + name;
        await mutant(path.join(backend, adapter.file), name, needle, replacement, async (_module, folder) => check(folder), adapter.file);
        controls++;
        console.log("control=" + name + " detected");
    }
    try {
        currentCase = "pause-trace";
        for (const P of [REALTIME, GEMINI]) {
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 800, delay: 2000, renewal: true });
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 800, delay: 2000, playbacks: true });
            for (const pause of [400, 800, 1200]) {
                for (const delay of [300, 2000])
                    await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause, delay,
                        action: pause === 800 && delay === 300, roomChanged: pause === 400 && delay === 2000 });
            }
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 1500, delay: 300 });
            for (const pressMs of [0, 200, 500])
                await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 1500, delay: 300, pressMs });
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 1500, delay: 300, closeDuringReply: true });
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { relay: true });
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { relay: true, openSegment: true });
            await daemonDelegation(kitFrom(backend), "pause-trace", P, { pause: 800, delay: 300, quick: true });
            const cut = 'dispatch({ type: "interrupt", preserveInput: true });\n                    discardVoice(c);';
            // The rest of a long word can independently confirm overlap
            // after a missed onset. Plant the same omission at both sites.
            const continuing = 'if (sink.inputSegment !== undefined && confirmedOverlap && state().playback.kind === "playing")';
            const stale = kitFrom(backend, [
                ["ChainedEngine.js", cut, "discardVoice(c);"],
                ["ChainedEngine.js", continuing, "if (false)"]
            ]);
            await assert.rejects(() => daemonDelegation(stale, "pause-trace", P, { pause: 1500, delay: 300, muted: P === GEMINI }),
                error => error instanceof assert.AssertionError && error.message.includes("replacement closes the previous caption"),
                "the old-response control turns red");
            console.log("control=" + P.setting + "-replacement-keeps-old-answer detected");
        }
        const voiceKit = kitFrom(backend);
        await daemonDelegation(voiceKit, "pause-trace", REALTIME, { pause: 1500, delay: 300, muted: true });
        await daemonDelegation(voiceKit, "pause-trace", REALTIME, { pause: 6500, delay: 8000, bounded: true });
        await daemonDelegation(voiceKit, "pause-trace", REALTIME, { pause: 800, delay: 300, longScroll: true });
        for (const brain of ["claude", "codex"])
            await daemonDelegation(kitFrom(backend), "pause-trace", REALTIME, { pause: 800, delay: 2000, brain, action: true });
        if (process.argv.includes("--pause-trace")) return;
        currentCase = "usageRows";
        await usageRows(kitFrom(backend));
        await control("realtime-usage", 'usage({ call: "realtime", usage: response.usage }, response.id);',
            'void response.usage;', folder => usageRows(kitFrom(folder)));
        currentCase = "cutUsage";
        await cutUsage(kitFrom(backend));
        // The old engine dropped every message of a connection its session left.
        await control("cut-usage", "else drain(ledger, event.data);", "else void ledger;", folder => cutUsage(kitFrom(folder)));
        currentCase = "control=unheard-capture-audit";
        await assert.rejects(() => daemonDelegation(kitFrom(backend,
            [["jarvisd.js", ": audit.capture(event)", ': { kind: "recorded" }']]), "unheard"),
            error => error instanceof assert.AssertionError && error.actual?.check === "unheard-capture-audit" && error.actual.count === 0);
        controls++;
        console.log("control=unheard-capture-audit detected");
        currentCase = "control=teardown-capture-audit";
        await assert.rejects(() => daemonDelegation(kitFrom(backend,
            [["jarvisd.js", "const released = audio.close(reason);\n        if (audit !== null) audit.close();",
                "if (audit !== null) audit.close();\n        const released = audio.close(reason);"]]), "teardown-stdout"),
            error => error instanceof assert.AssertionError && error.actual?.check === "teardown-capture-audit"
                && error.actual.rows.length === 0);
        controls++;
        console.log("control=teardown-capture-audit detected");
        currentCase = "control=capture-aggregate-diagnostic";
        await assert.rejects(() => daemonDelegation(kitFrom(backend,
            [["ChainedEngine.js", 'log("jarvis: info input-aggregate="', 'log("jarvis: info input="']]), "aggregate"),
            error => error instanceof assert.AssertionError && error.actual?.check === "capture-aggregate"
                && error.actual.rows.length === 0);
        controls++;
        console.log("control=capture-aggregate-diagnostic detected");
        // Today's fixed level, on each provider: the input stays open
        // through the room's tail, with no native end and no brain request.
        for (const P of [REALTIME, GEMINI]) {
            currentCase = "control=" + P.setting + "-noisy-tail-fixed-level";
            await assert.rejects(() => daemonDelegation(kitFrom(backend,
                [["Audio.js", "const speech = Math.max(CLOUD_SPEECH_PEAK, floor * CLOUD_SPEECH_RATIO);",
                    "const speech = CLOUD_SPEECH_PEAK;"]]), "noisy-tail", P),
                error => error instanceof assert.AssertionError && error.actual?.check === "noisy-tail"
                    && error.actual.ends === 0 && error.actual.requests === 0);
            controls++;
            console.log("control=" + P.setting + "-noisy-tail-fixed-level detected");
        }
        // Today's Realtime caption code whole: partial text before the
        // acknowledgement dropped and the row closed as the partial text
        // left, so the row is the sentence's tail.
        currentCase = "control=caption-tail-only";
        await assert.rejects(() => earlyCaptions(kitFrom(backend, [
            ["Realtime.js", 'if (!session.inputs.has(event.item)) { hold(session, event.item, event.text); break; }',
                'if (!session.inputs.has(event.item)) break;'],
            ["Realtime.js", 'const transcript = clean(event.text);', 'const transcript = item.partial || clean(event.text);']])),
            error => error instanceof assert.AssertionError && error.actual?.check === "early-caption-final"
                && JSON.stringify(error.actual.final) === JSON.stringify([" tonight"]));
        controls++;
        console.log("control=caption-tail-only detected");
        currentCase = "control=premature-conversation-total";
        await assert.rejects(() => daemonDelegation(kitFrom(backend,
            [["ChainedEngine.js", 'log("jarvis: info conversation=closed gen=" + c.gen);',
                'log("jarvis: info conversation=closed gen=" + c.gen + " input-results=0");']]), "unheard"),
            error => error instanceof assert.AssertionError && error.message.includes("premature native-result total"));
        controls++;
        console.log("control=premature-conversation-total detected");
        for (const [name, check] of Object.entries(cases)) {
            currentCase = name;
            await check(kitFrom(backend));
        }
        for (const [name, needle, replacement, P] of [
            ["out-of-band", 'response: { conversation: "none", ', "response: { ", REALTIME],
            ["exact-words", "const text = JSON.stringify(words.text);", 'const text = JSON.stringify("");', REALTIME],
            ["voice-guidance", "instructions: reader, input:", 'instructions: "", input:', REALTIME],
            ["own-context", 'instructions: reader, input: [{ type: "message", role: "user", content: [{ type: "input_text", text }] }] } }',
                'instructions: reader + "\\n\\n" + text } }', REALTIME],
            ["turn-complete", "turnComplete: true } };", "turnComplete: false } };", GEMINI]
        ]) {
            currentCase = "control=" + name;
            const kit = kitFrom(backend, [["Policy.js", needle, replacement]]);
            await assert.rejects(() => P === REALTIME ? roundTrip(kit) : groundTrip(kit), assert.AssertionError, name);
            controls++;
        }
        for (const name of SHARED) {
            currentCase = name;
            await cases[name](kitFrom(backend), GEMINI);
        }
        currentCase = "release";
        await release(kitFrom(backend, [withheld]));
        // The shipped engine hands the chosen voice and the preview to the session.
        for (const P of [REALTIME, GEMINI])
            for (const [name, needle, replacement] of [["engine-voice", "voice: offeredVoice(plan.speech, e.voice) ?? plan.speech.voice,", 'voice: "marin",'],
                ["engine-preview", "preview: e.preview === true ? PREVIEW_LINE : null,", "preview: null,"]]) {
                currentCase = "control=" + P.setting + "-" + name;
                await assert.rejects(() => daemonDelegation(kitFrom(backend, [["ChainedEngine.js", needle, replacement]]), "preview", P),
                    assert.AssertionError, name + " must turn the daemon preview red");
                controls++;
                console.log("control=" + P.setting + "-" + name + " detected");
            }
        currentCase = "releaseConnect";
        await releaseConnect(kitFrom(backend, [withheldConnect]));
        currentCase = "grelease";
        await grelease(kitFrom(backend, [geminiWithheld]));
        currentCase = "greleaseConnect";
        await greleaseConnect(kitFrom(backend, [geminiWithheldConnect]));
        // A control's case or fault row for either adapter, or null where
        // that adapter has no such row.
        const as = name => ({ case: name });
        const row = name => ({ row: name });
        const checkFor = (spec, P) => {
            if (typeof spec === "function") return P === REALTIME ? spec : null;
            if (spec.row !== undefined) {
                if (P === REALTIME) return folder => failures(kitFrom(folder), spec.row);
                return growsList.some(([name]) => name === spec.row) ? folder => gfailures(kitFrom(folder), spec.row) : null;
            }
            if (P === REALTIME) return folder => cases[spec.case](kitFrom(folder));
            if (SHARED.includes(spec.case)) return folder => cases[spec.case](kitFrom(folder), GEMINI);
            return Object.hasOwn(GEMINI_CASE, spec.case) ? folder => cases[GEMINI_CASE[spec.case]](kitFrom(folder)) : null;
        };
        const disconnected = 'answer.events.addEventListener("close", event => {\n            if (session.channel === answer) failed(session,\n                Net.keyRefused(event) ? "live=key-refused" : "live=disconnected code=" + event.code);\n        });';
        const mutations = [
            ["manual-input", "turn_detection: null", 'turn_detection: { type: "semantic_vad" }', as("roundTrip")],
            ["clear-ack", 'case "input_audio_buffer.cleared":', 'case "fixture-clear-ack-removed":', as("nativeInput")],
            ["native-end-wire", '{ type: "input_audio_buffer.commit" }', '{ type: "input_audio_buffer.clear" }', as("nativeInput")],
            ["native-end-order", "session.pending.push({ capture, answer, segment: sink.inputSegment });",
                "session.pending.unshift({ capture, answer, segment: sink.inputSegment });", as("nativeInput")],
            ["native-minimum", "if (bytes < PCM_RATE * 2 / 10)", "if (false)", as("nativeInput")],
            ["capture-origin", "answer = origin?.answer ?? null;", "answer = null;", as("captureOrigin")],
            ["native-empty", "empty: !capture.words", "empty: false", as("inputOutcomes")],
            ["native-result-pending", "capture.pending !== 0", "false", as("inputOutcomes")],
            ["stopped-native-input", "for (const { capture } of session.commits) capture.discarded = true;\n                for (const { capture } of session.inputs.values()) capture.discarded = true;",
                "for (const { capture } of session.inputs.values()) capture.discarded = true;", as("stoppedInput")],
            ["stop-queued-input", "if (session.capture !== null) session.capture.inputRecord.discarded = true;\n                session.pending = [];\n                session.pendingBytes = 0;",
                "if (session.capture !== null) session.capture.inputRecord.discarded = true;", as("stoppedInput")],
            ["cap-discard", "if ((session.capture?.inputRecord.bytes ?? 0) !== 0) session.capture.discardInput();", "", as("capUnfinished")],
            ["cap-notice", "session.events.renewal();", "void session;", as("capUnfinished")],
            ["cap-finishing-discard", "session.events.inputDiscarded(capture.op);", "", as("capFinishing")],
            ["cap-cut-account", "session.events.interrupted?.({ id: cut.id, text: cut.account.text(null) });",
                'session.events.interrupted?.({ id: cut.id, text: "" });', as("capCutSpeech")],
            ["cap-wall-clock", "clock.now() + event.expiresAt - clock.wallNow()", "event.expiresAt", as("capWallClock")],
            ["native-results-bound", "session.commits.length + session.inputs.size >= 128", "session.commits.length + session.inputs.size > 128", as("nativeResultsBound")],
            ["no-tools", "output_modalities: [\"audio\"], tools: [],", 'output_modalities: ["audio"], tools: [{ type: "function", name: "files_delete" }],', as("roundTrip")],
            ["no-voice", "output: { format: FORMAT, voice: session.voice } }", "output: { format: FORMAT } }", as("preview")],
            ["vocabulary-words", "keywords.length === 0 ? { model: TRANSCRIBE } : { model: TRANSCRIBE, keywords }", "{ model: TRANSCRIBE }", as("vocabulary")],
            ["vocabulary-none", "keywords.length === 0 ? { model: TRANSCRIBE } : { model: TRANSCRIBE, keywords }", "{ model: TRANSCRIBE, keywords }", as("vocabulary")],
            ["vocabulary-cause", 'log("jarvis: live=vocabulary-unread cause=" + answer.cause);', 'log("jarvis: live=vocabulary-unread");', as("vocabulary")],
            ["vocabulary-label", 'if (keywords.length !== 0) items.push(Policy.item(keywords.join("\\n"), ["desktop"]));', "", as("vocabulary")],
            ["voice-unjudged", 'if (!VOICES.some(row => row.value === voice)) fail("voice");', "", as("preview")],
            ["no-preview", "commentary(PREVIEW, Policy.item(session.preview, [\"desktop\"]));", "", as("preview")],
            ["preview-unended", "session.timers.preview = clock.set(() => { session.timers.preview = null; session.events.idle(); }, 0);", "void session;", as("preview")],
            ["preview-spoken", "spoken: session.preview === null };", "spoken: true };", as("preview")],
            ["reply-unspoken", "spoken: session.preview === null };", "spoken: false };", as("roundTrip")],
            ["no-trace", "...provider.noStore } };", "} };", as("roundTrip")],
            ["frame-labels", 'Policy.readerFrame("realtime", session.reader, words)',
                'Policy.readerFrame("realtime", session.reader, { ...words, item: Policy.item(words.text, ["speech"]) })', as("labels")],
            ["reply-due", "session.events.due(true);", "", as("replyDue")],
            ["reply-due-carried", 'if (session.next === null && !(session.playing !== null && session.playing.kind === "open")) session.events.due(true);',
                "session.events.due(true);", as("replyDue")],
            ["reply-due-waiting", "if (session.next === null && !(session.playing", "if (!(session.playing", as("replyDueCarried")],
            ["reply-due-ended", 'session.playing !== null && session.playing.kind === "open")) session.events.due(true);',
                "session.playing !== null)) session.events.due(true);", as("replyDueCarried")],
            ["release-due", "session.events.due(false, retired);", "void retired;", as("releaseDue")],
            ["delegation-dispatch", "session.events.delegation({ id: event.item, text: clean(event.text) });", "void event;", as("delegation")],
            ["blank-turn", 'event.text.trim() === "" || item.answer === RETIRED_ANSWER', "item.answer === RETIRED_ANSWER", as("delegation")],
            ["stale-delegation", " || session.delegation !== id) return false;", ") return false;", as("delegation")],
            ["replaced-words", "// Words still waiting answer the request this one replaces.\n                session.speech.queue = [];\n                session.speech.chars = 0;", "", as("delegation")],
            ["line-replace", "const waiting = session.speech.queue.findIndex(words => words.line === true);",
                "const waiting = -1;", as("lineQueue")],
            ["line-drop-for-reply", "session.speech.queue = session.speech.queue.filter(words => !words.line);",
                "session.speech.queue = session.speech.queue;", as("lineQueue")],
            ["flush-delegation", 'session.delegation = null;\n            concludeAssistant(session);', 'concludeAssistant(session);', as("interruptPlaying")],
            ["flush-words", 'session.speech.queue = [];\n            session.speech.chars = 0;\n            if (session.speech.active', "if (session.speech.active", as("interruptPlaying")],
            ["discard", "if (!active.discarded) output(session, active, event.pcm);", "output(session, active, event.pcm);", as("interruptPlaying")],
            ["flush-queue", "if (session.next !== null) session.next.stream.destroy();\n            session.next = null;\n            // Audio's",
                "// Audio's", as("interruptQueued")],
            ["one-response", 'if (session.state.kind !== "running" || speech.active !== null || ', 'if (session.state.kind !== "running" || ', as("pacing")],
            ["drained-reply", " || waiting > REPLY_LOW_BYTES)", ")", as("pacing")],
            ["speech-bound", "slice(0, SPEECH_CHARS)", "slice(0)", as("pacing")],
            ["speech-queue", 'if (session.speech.chars + prefix.length > QUEUE_CHARS) fail("speech-queue");', "", as("pacing")],
            ["violation-count", "const counts = Speakable.violations(text, session.language);", 'const counts = Speakable.violations("", session.language);', as("violations")],
            ["key-refused", 'Net.keyRefused(event) ? "live=key-refused" : ', "", as("keyRefused")],
            ["heard-flush", "session.playing = null;\n            session.taken = null;", "session.playing = null;", as("heardAccount")],
            ["replaced-reply-end", "// A playing reply with no words left to wait for ends after its gap.\n                settle(session);", "", as("replacedReply")],
            ["heard-frames", "taken.marks.filter(mark => mark.end <= bytes)", "taken.marks", as("heardAccount")],
            ["heard-source", "report !== null && report.source === op ?", "report !== null ?", as("heardAccount")],
            ["heard-played", "session.said.push(...session.taken.marks);", "", as("heardAccount")],
            ["heard-request", "\n                    .filter(mark => mark.request === id)", "", as("heardAccount")],
            ["heard-other-request", "if (session === null || session.delegation !== id) return null;", "if (session === null) return null;", as("heardAccount")],
            ["heard-pending", "pending: replyPending(session),", "pending: false,", as("heardAccount")],
            ["close", "if (live !== null && live.op === e.target) release(live);", "", as("closing")],
            ["lease-release", "release(session);\n                session.events.due(false, retired);",
                "session.events.due(false, retired);", as("closing")],
            ["server-error", 'return fail("server-error type="', 'return { kind: "ignored" }; return fail("server-error type="', row("error")],
            ["response-status", 'if (response.status !== "completed") {', "if (false) {", row("response-failed")],
            ["response-cause", '(plain(details.error) ? " type=" + token(details.error.type) + " code=" + token(details.error.code) : "")', '""',
                row("response-failed")],
            ["response-reason", '(details.reason === undefined ? "" : " reason=" + token(details.reason))', '""', row("response-incomplete")],
            ["token-null", 'typeof value === "string" && /^[A-Za-z0-9_.-]{1,64}$/.test(value)', "/^[A-Za-z0-9_.-]{1,64}$/.test(value)", row("error-null-code")],
            ["token-text", 'typeof value === "string" && /^[A-Za-z0-9_.-]{1,64}$/.test(value) ? value', 'typeof value === "string" ? value', row("error-text-code")],
            ["transcription-failed", 'return fail("transcription code="', 'return { kind: "ignored" }; return fail("transcription code="', row("transcription-failed")],
            ["function-call", 'return fail("event type=" + token(value.type));', 'return { kind: "ignored" };', row("function-call")],
            ["unrequested", 'return fail("event type=" + token(value.type));', 'return { kind: "ignored" };', row("unrequested")],
            ["unasked-response", "if (active === null || (created", "if (active !== null && (created", row("unasked-response")],
            ["second-response", "(created ? active.id !== null : active.id !== id)", "(!created && active.id !== id)", row("second-response")],
            ["other-response", "(created ? active.id !== null : active.id !== id)", "(created && active.id !== null)", row("other-response")],
            ["item-id", ' || value === "" || value.length > 512) fail("frame-shape");', ' || value.length > 512) fail("frame-shape");', row("item-id")],
            ["item-id-type", 'if (typeof value !== "string" || value === ""', 'if (value === ""', row("item-id-type")],
            ["item-id-size", ' || value.length > 512) fail("frame-shape");', ') fail("frame-shape");', row("item-id-size")],
            ["transcript-shape", 'if (typeof value.transcript !== "string") fail("frame-shape");', "", row("transcript-shape")],
            ["turn-size", 'if (value.transcript.length > TURN_CHARS) fail("turn-size");', "", row("turn-size")],
            ["partial-shape", 'if (value.delta !== undefined && typeof value.delta !== "string") fail("frame-shape");', "", row("partial-shape")],
            ["words-shape", 'if (typeof value.delta !== "string") fail("frame-shape");\n        return { kind: "said"', 'return { kind: "said"', row("words-shape")],
            ["frame-json", 'catch { fail("frame-json"); }', 'catch { return { kind: "ignored" }; }', row("json")],
            ["frame-binary", 'if (typeof data !== "string") fail("frame-binary");', "", row("binary")],
            ["frame-size", 'if (data.length > FRAME_CHARS) fail("frame-size");', "", row("frame-size")],
            ["frame-shape", 'if (!plain(value) || typeof value.type !== "string") fail("frame-shape");', "", row("shape")],
            ["output-odd", 'if (pcm.length % 2 !== 0) fail("output-audio");', "", row("odd-audio")],
            ["output-base64", " || !BASE64.test(value.delta)", "", row("not-base64")],
            ["created-order", 'if (kind !== "connecting") fail("event-order");', "", row("created-twice")],
            ["updated-order", 'if (kind !== "starting") fail("event-order");', "", row("updated-twice")],
            ["input-frame", 'if (pcm.length % 2 !== 0) { done(new Error("jarvis: live=input-frame")); return; }', "", as("inputFrame")],
            ["disconnected", disconnected, "", row("reset")],
            ["redirect", disconnected, "", as("redirect")],
            ["format", '\n                fail("format");', "\n                void 0;", row("format")],
            ["updated-shape", 'if (!plain(audio)) fail("frame-shape");', "if (!plain(audio)) return { kind: \"started\" };", row("updated-shape")],
            ["early-turn", 'if (kind !== "running" && !["created", "started", "ignored"].includes(event.kind)) fail("event-order");', "", row("early-turn")],
            ["unread", 'case "response.output_audio.done": ', "", as("unread")],
            ["start-timeout", 'live = session;\n            session.timers.start = clock.set(() => failed(session, "live=start-timeout"), START_WAIT_MS);',
                "live = session;\n            session.timers.start = null;", as("startTimeout")],
            ["response-timeout", 'clock.set(() => failed(session, "live=response-timeout"), RESPONSE_WAIT_MS)', "null", as("responseTimeout")],
            ["response-wait-end", 'active.reply.marks.push({ request: active.request, end: active.reply.bytes, text: active.text, line: active.line });\n                session.speech.active = null;\n                clear(session, "words");',
                'active.reply.marks.push({ request: active.request, end: active.reply.bytes, text: active.text, line: active.line });\n                session.speech.active = null;', as("responseEnded")],
            ["key-first", "Net.assertKeyTarget(provider.base, key.reference.origin);", "", as("keys")],
            ["key-zero", "} finally { secret.fill(0); }", "} finally { void secret; }", as("roundTrip")],
            ["pending", "session.pending.push(Buffer.from(pcm));", "", as("roundTrip")],
            ["reply-end", 'reply.kind = "ended";\n            reply.stream.push(null);', 'reply.kind = "ended";', as("roundTrip")],
            ["reply-open", 'if (session.playing !== reply || reply.kind !== "open" || !quiet(session)) return;', 'if (session.playing !== reply || reply.kind !== "open") return;', as("roundTrip")],
            ["caption-turn", "item.partial + clean(delta)", "clean(delta)", as("captions")],
            ["caption-overlap", "session.early.delete(event.item);\n                if (capture === undefined)", "session.early.clear();\n                if (capture === undefined)", as("earlyCaptions")],
            ["caption-at-call-end", 'else if (item.partial !== "") emit(session, "user", "", "final", event.item);',
                'else if (!capture.closed && item.partial !== "") emit(session, "user", "", "final", event.item);', as("emptyCaptionAtClose")],
            ["caption-empty-completion", 'else if (item.partial !== "") emit(session, "user", "", "final", event.item);', "", as("earlyCaptions")],
            // The defect VGS-2663 fixed: the caption closed as its partial
            // text, and partial text before the acknowledgement was dropped.
            ["caption-final-transcript", 'const transcript = clean(event.text);', 'const transcript = item.partial || clean(event.text);',
                as("earlyCaptions")],
            ["caption-early-hold", 'if (!session.inputs.has(event.item)) { hold(session, event.item, event.text); break; }',
                'if (!session.inputs.has(event.item)) break;', as("earlyCaptions")],
            ["caption-early-discarded", "if (early === undefined || capture.discarded) break;", "if (early === undefined) break;", as("earlyCaptions")],
            ["caption-early-stop", "session.pendingBytes = 0;\n                session.early.clear();", "session.pendingBytes = 0;", as("earlyCaptions")],
            ["caption-early-bound", 'if (chars > TURN_CHARS) fail("turn-size");', "", row("early-partial-size")],
            ["caption-whole", 'emit(session, "user", text.slice(0, captionLimit), "final", event.item);', "void text;", as("captions")],
            ["caption-whole-limit", 'emit(session, "user", text.slice(0, captionLimit), "final", event.item);', 'emit(session, "user", text, "final", event.item);', as("unread")],
            ["caption-limit", 'if (session.assistantCaption.length === captionLimit) concludeAssistant(session);',
                'if (session.assistantCaption.length === captionLimit) session.assistantCaption = "";', as("captions")],
            ["caption-reply-end", 'concludeAssistant(session);\n                userCaption(session, event.item, event.text);',
                'userCaption(session, event.item, event.text);', as("captions")],
            ["input-overflow", 'if (session.pendingBytes > PENDING_BYTES) { failed(session, "live=input-overflow"); return false; }', "",
                as("opening")],
            ["fragmented-input", "while (Buffer.isBuffer(session.pending[0]) && bytes < APPEND_BYTES)",
                "while (Buffer.isBuffer(session.pending[0]) && bytes < APPEND_BYTES && frames.length === 0)", as("fragmentedInput")],
            ["input-order", 'if (session.state.kind === "running" && session.pending.length === 0 && session.channel.bufferedAmount === 0) return append(session, pcm);',
                'if (session.state.kind === "running") return append(session, pcm);', as("opening")],
            ["drain", " && session.channel.bufferedAmount === 0) {", ") {", as("nativeInput")],
            ["output-overflow", 'if (!reply.stream.push(pcm)) failed(session, "live=output-overflow");', "reply.stream.push(pcm);",
                as("replyQueue")],
            ["backlog", 'if (session.channel.bufferedAmount > SEND_BACKLOG_BYTES) fail("send-backlog");', "", as("backlog")],
            ["release", 'if (answer.kind !== "send") fail("release-" + answer.kind);\n', "",
                folder => release(kitFrom(folder, [withheld]))],
            ["release-connect", 'if (answer.kind !== "channel") fail("release-" + answer.kind);', 'if (answer.kind !== "channel") return;',
                folder => releaseConnect(kitFrom(folder, [withheldConnect]))]
        ];
        for (const [name, needle, replacement, spec] of mutations) await control(name, needle, replacement, checkFor(spec, REALTIME));
        await control("cap-renewal-lead", "const RENEW_BEFORE_MS = 60000;", "const RENEW_BEFORE_MS = 59000;",
            folder => capExpiry(kitFrom(folder)), { file: "VoiceRollover.js" });
        // The refused handshake's status, which net.js reports to both adapters.
        for (const [name, needle, replacement] of [["net-handshake-status", "            status = response.statusCode;", "            void response;"],
            ["net-key-refused-403", "return close.status === 401 || close.status === 403;", "return close.status === 401;"]])
            for (const P of [REALTIME, GEMINI]) {
                currentCase = "control=" + P.setting + "-" + name;
                await mutant(path.join(backend, "net.js"), name, needle, replacement, async (_module, folder) => keyRefused(kitFrom(folder), P), "net.js");
                controls++;
                console.log("control=" + P.setting + "-" + name + " detected");
            }
        const grow = row;
        // Gemini Live's own rules: [name, needle, replacement, check, the
        // Realtime rule it stands for where Gemini Live words that rule its own way].
        const unasked = "            if (active === null) session.hold = true;\n            else if";
        const geminiMutations = [
            ["native-end-wire", "audioStreamEnd: true", "audioStreamEnd: false", as("nativeInput"), "native-end-wire"],
            ["held-request-owns-reply", " || !session.events.canDelegate()", "", as("geminiHeldRequest")],
            ["native-result-text", "inputResult(session, capture, session.inputText);", 'inputResult(session, capture, "");', as("inputOutcomes")],
            ["native-results-bound", "session.commits.length >= 128", "session.commits.length > 128", as("nativeResultsBound"), "native-results-bound"],
            ["key-header", 'header: "x-goog-api-key", prefix: ""', 'header: "authorization", prefix: "Bearer "', as("groundTrip")],
            ["no-tools", "inputAudioTranscription: {}, outputAudioTranscription: {},",
                'inputAudioTranscription: {}, outputAudioTranscription: {}, tools: [{ functionDeclarations: [{ name: "files_delete" }] }],', as("groundTrip")],
            ["no-interruption", '{ activityHandling: "NO_INTERRUPTION" }', "{}", as("groundTrip")],
            ["transcripts", "inputAudioTranscription: {}, ", "", as("groundTrip")],
            ["model", '"models/" + provider.model', '"models/gemini-live"', as("groundTrip")],
            ["unasked-rule", 'session.reader + "\\n\\n" + UNASKED', "session.reader", as("groundTrip")],
            ["voice", "prebuiltVoiceConfig: { voiceName: voice }", 'prebuiltVoiceConfig: { voiceName: "Zephyr" }', as("gpreview")],
            ["setup-first", 'answer.events.addEventListener("open", () => { if (session.channel === answer) opened(session); });', "", as("groundTrip")],
            ["stopped-native-input", 'for (const { capture } of session.commits) capture.discarded = true;\n                if (session.capture !== null) session.capture.inputRecord.discarded = true;',
                'if (session.capture !== null) session.capture.inputRecord.discarded = true;', as("stoppedInput"), "stopped-native-input"],
            ["input-24k", 'data: out.toString("base64")', 'data: pcm.toString("base64")', as("groundTrip")],
            ["input-rate", 'const INPUT_MIME = "audio/pcm;rate=16000";', 'const INPUT_MIME = "audio/pcm;rate=24000";', as("groundTrip")],
            ["resample-mean", "(all.readInt16LE(group * 6 + 2) + all.readInt16LE(group * 6 + 4)) >> 1", "all.readInt16LE(group * 6 + 2)", as("groundTrip")],
            ["resample-carry", "session.carry = Buffer.from(all.subarray(groups * 6));", "session.carry = Buffer.alloc(0);", as("groundTrip")],
            ["frame-labels", 'Policy.readerFrame("gemini", session.reader, words)',
                'Policy.readerFrame("gemini", session.reader, { ...words, item: Policy.item(words.text, ["speech"]) })', as("labels"), "frame-labels"],
            ["hold-words", "turns, text: \"\", delegated: false };\n            session.hold = true;", "turns, text: \"\", delegated: false };", as("gheld")],
            ["hold-model", unasked, "            if (active === null) void 0;\n            else if", as("gthought")],
            ["hold-model-timeout", unasked, "            if (active === null) void 0;\n            else if", as("gunbiddenTimeout")],
            ["hold-wait", "if (session.hold) {", "if (false) {", as("gheld")],
            ["hold-lift", 'if (session.turn !== null) conclude(session, "user");\n            session.turn = null;\n            session.hold = false;\n            clear(session, "hold");',
                'if (session.turn !== null) conclude(session, "user");\n            session.turn = null;\n            clear(session, "hold");', as("gheld")],
            ["hold-timeout", 'session.timers.hold = clock.set(() => failed(session, "live=response-timeout"), RESPONSE_WAIT_MS);', "void 0;",
                as("gunbiddenTimeout")],
            ["hold-timer-end", 'if (session.turn !== null) conclude(session, "user");\n            session.turn = null;\n            session.hold = false;\n            clear(session, "hold");',
                'if (session.turn !== null) conclude(session, "user");\n            session.turn = null;\n            session.hold = false;', as("gheld")],
            ["unasked-plays", unasked, "            if (active === null) for (const pcm of event.audio) output(session, { reply: null }, pcm);\n            else if",
                as("groundTrip")],
            ["unasked-captioned", unasked, '            if (active === null) { session.hold = true; if (event.said !== "") caption(session, "assistant", event.said); }\n            else if',
                as("gcaptions")],
            ["turn-ends-at-turn-complete", "            } else if (segment === undefined) delegate(session);\n            if (session.state.kind === \"ended\") return;\n            if (session.turn !== null)",
                "            }\n            if (session.state.kind === \"ended\") return;\n            if (session.turn !== null)", as("gcaptions")],
            ["turn-closes", 'if (session.turn !== null) conclude(session, "user");\n            session.turn = null;\n            session.hold = false;',
                'if (session.turn !== null) conclude(session, "user");\n            session.hold = false;', as("gdelegation")],
            ["finished-ends-turn", "if (!discarded && segment === undefined) delegate(session);", "void session;", as("gheld")],
            ["late-words", "if (session.turn === null) {", "if (session.turn === null || session.turn.delegated) {", as("gdelegation")],
            ["delegate-once", "if (turn === null || turn.delegated) return;", "if (turn === null) return;", as("gdelegation")],
            ["blank-turn", 'turn.text.trim() === "" || !session.events.canDelegate()', '!session.events.canDelegate()', as("gdelegation"), "blank-turn"],
            ["delegation-dispatch", "session.events.delegation({ id: turn.id, text: clean(turn.text) });", "void turn;", as("gdelegation"), "delegation-dispatch"],
            ["replaced-words", "        session.speech.queue = [];\n        session.speech.chars = 0;\n        // Heard sentences", "        // Heard sentences",
                as("gdelegation"), "replaced-words"],
            ["replaced-reply-end", "if (speak(session)) settle(session);\n    }\n    function receive", "speak(session);\n    }\n    function receive", as("replacedReply"),
                "replaced-reply-end"],
            ["voice-activity-type", 'if (!Object.hasOwn(VOICE_ACTIVITY, type)) fail("voice-activity type=" + token(type));', "", grow("voice-activity-type")],
            ["voice-activity-shape", 'if (!plain(value) || value.type !== undefined && typeof value.type !== "string") fail("frame-shape");', "",
                grow("voice-activity-shape")],
            ["caption-reply-end", 'conclude(session, "assistant");\n        if (session.turn === null) {',
                'if (session.turn === null) {', as("gcaptions"), "caption-reply-end"],
            ["cut-discards", "if (event.interrupted && active !== null) active.discarded = true;", "", as("ginterrupted")],
            ["flush-discards", "if (session.speech.active !== null) session.speech.active.discarded = true;", "", as("interruptPlaying"), "discard"],
            ["tool-call", 'return fail("message type=" + token(kind));', 'return { kind: "ignored" };', grow("tool-call"), "function-call"],
            ["tool-cancel", 'return fail("message type=" + token(kind));', 'return { kind: "ignored" };', grow("tool-cancel")],
            ["unknown", 'return fail("message type=" + token(kind));', 'return { kind: "ignored" };', grow("unknown"), "unrequested"],
            ["kind-text", "/^[A-Za-z0-9_.-]{1,64}$/.test(value) ? value", "true ? value", grow("kind-text"), "token-text"],
            ["two-kinds", 'if (kinds.length > 1) fail("frame-shape");', "", grow("two-kinds")],
            ["voice-activity", 'const BESIDE = new Set(["usageMetadata", "voiceActivity"]);', 'const BESIDE = new Set(["usageMetadata"]);', as("gunread")],
            ["content-field", 'if (!CONTENT_FIELDS.has(field)) fail("content field=" + token(field));', "void field;", grow("grounding")],
            ["part", 'else if (typeof part.text !== "string") fail("part");', "", grow("function-part")],
            ["format-rate", 'rate !== undefined && rate !== "rate=" + OUTPUT_RATE', "false", grow("rate"), "format"],
            ["format-type", 'type !== "audio/pcm" || ', "", grow("wav")],
            ["output-base64", 'if (!BASE64.test(data.data)) fail("output-audio");', "", grow("not-base64"), "output-base64"],
            ["flag", 'if (value !== undefined && typeof value !== "boolean") fail("frame-shape");', "", grow("flag")],
            ["transcript-shape", 'if (!plain(value) || value.text !== undefined && typeof value.text !== "string") fail("frame-shape");', "",
                grow("transcript-shape"), "partial-shape"],
            ["turn-size", [['if (turn.text.length + text.length > TURN_CHARS) fail("turn-size");', ""],
                ['if (session.inputText.length + event.heard.length > TURN_CHARS) fail("turn-size");', ""]], null, grow("turn-size"), "turn-size"],
            ["frame-binary", 'try { text = new TextDecoder("utf-8", { fatal: true }).decode(bytes); }', 'try { text = new TextDecoder("utf-8").decode(bytes); }',
                grow("binary"), "frame-binary"],
            ["binary-read", 'if (!(data instanceof Blob)) { failed(session, "live=frame-binary"); return; }', 'failed(session, "live=frame-binary"); return;',
                as("groundTrip")],
            ["binary-order", "session.reading = true;", "", as("gbinary")],
            ["binary-size", 'if (data.size > FRAME_CHARS) { failed(session, "live=frame-size"); return; }', "", grow("binary-size")],
            ["frame-shape", 'if (!plain(value)) fail("frame-shape");', 'if (!plain(value)) return { kind: "ignored" };', grow("shape"), "frame-shape"],
            ["setup-order", 'if (kind !== "starting") fail("event-order");', "", grow("setup-twice"), "updated-order"],
            ["early-turn", 'if (kind !== "running" && !["started", "ignored"].includes(event.kind)) fail("event-order");', "", grow("early-turn"), "early-turn"],
            ["response-timeout", 'session.timers.words = clock.set(() => failed(session, "live=response-timeout"), RESPONSE_WAIT_MS);\n        try {', "try {",
                as("responseTimeout"), "response-timeout"],
            ["response-wait-end", 'active.reply.marks.push({ request: active.request, end: active.reply.bytes, text: active.text, line: active.line });\n            session.speech.active = null;\n            clear(session, "words");',
                'active.reply.marks.push({ request: active.request, end: active.reply.bytes, text: active.text, line: active.line });\n            session.speech.active = null;', as("responseEnded"), "response-wait-end"],
            ["release", 'if (answer.kind !== "send") fail("release-" + answer.kind);\n        if (session.channel', "if (session.channel",
                folder => grelease(kitFrom(folder, [geminiWithheld])), "release"],
            ["release-connect", 'if (answer.kind !== "channel") fail("release-" + answer.kind);', 'if (answer.kind !== "channel") return;',
                folder => greleaseConnect(kitFrom(folder, [geminiWithheldConnect])), "release-connect"],
            ["release-due", "session.events.due(false, retired);", "void retired;", as("releaseDue"), "release-due"],
            ["lease-release", "release(session);\n            session.events.due(false, retired);",
                "session.events.due(false, retired);", as("closing"), "lease-release"],
            ["release-before-close", 'session.state = { kind: "ended" };\n        if (session.channel !== null) session.channel.close();',
                'if (session.channel !== null) session.channel.close();\n        session.state = { kind: "ended" };', as("releaseLifetime")]
        ];
        const geminiCheck = spec => typeof spec === "function" ? spec
            : spec.row !== undefined ? folder => gfailures(kitFrom(folder), spec.row)
            : SHARED.includes(spec.case) ? folder => cases[spec.case](kitFrom(folder), GEMINI) : folder => cases[spec.case](kitFrom(folder));
        for (const [name, needle, replacement, spec] of geminiMutations) await control("gemini-" + name, needle, replacement, geminiCheck(spec), GEMINI);
        // Each Realtime rule whose text Gemini Live copies runs against
        // Gemini Live's copy too, by the same row for that adapter. A copied
        // rule with no such row, or one Gemini Live words its own way with no
        // row of its own above, fails the suite.
        const geminiSource = fs.readFileSync(path.join(backend, "GeminiLive.js"), "utf8");
        const own = new Set(geminiMutations.flatMap(([name, needle, , , standsFor]) => [needle, ...(standsFor === undefined ? [] : [standsFor])]));
        const uncovered = [];
        for (const [name, needle, replacement, spec] of mutations) {
            const copies = geminiSource.split(needle).length - 1;
            if (copies === 0 || own.has(needle) || own.has(name)) continue;
            const check = checkFor(spec, GEMINI);
            if (copies !== 1 || check === null) { uncovered.push(name); continue; }
            await control("gemini-copy-" + name, needle, replacement, check, GEMINI);
        }
        assert.deepEqual(uncovered, [], "every Realtime rule Gemini Live copies has a Gemini Live control");
        for (const [name, needle, replacement, scenario, P = REALTIME, voiceStage = "active"] of [
            ["daemon-voice-restart", "events.failed(reason, restart);",
                "events.failed(reason, unrestarted(reason));", "voice-fault"],
            ["daemon-voice-acted", "                    const restart = restartFor(c, pendingTurn(c), reason);",
                "const restart = restartOf(reason, { acted: false });", "voice-acted"],
            ["daemon-voice-result", "                    const restart = restartFor(c, pendingTurn(c), reason);",
                "const restart = restartFor(c, c.turn, reason);", "voice-acted", REALTIME, "queued"],
            ["daemon-live-selection", "if (Object.hasOwn(DUPLEX, settings.voiceProvider)) {", "if (false) {", "action"],
            ["daemon-gemini-selection", "if (Object.hasOwn(DUPLEX, settings.voiceProvider)) {", "if (false) {", "action", GEMINI],
            ["daemon-gemini-row", '    gemini: Object.freeze({ id: "gemini-live", account: "gemini", adapter: GeminiLive })\n', "", "action", GEMINI],
            ["daemon-gemini-key", "resolved.provider !== account", 'resolved.provider !== "openai"', "action", GEMINI],
            ["daemon-provider-key", "resolved.provider !== account", "false", "wrong-key"],
            ["daemon-gemini-provider-key", "resolved.provider !== account", "false", "wrong-key", GEMINI],
            ["daemon-gemini-voices", "            voices, voice: voices[voiceIndex(voices, settings.voice)].value,",
                "            voices: Realtime.VOICES, voice: voices[voiceIndex(voices, settings.voice)].value,", "preview", GEMINI],
            ["daemon-gemini-commentary", "c.live.commentary(turn.delegation, item) && !Redact.secret(sentence)", "false", "action", GEMINI],
            ["daemon-gemini-router-approval", "router.route(call, { gen: turn.gen, op: turn.op });", "void call;", "action", GEMINI],
            ["daemon-gemini-heard-report", "if (account !== null && c.last === turn) heard(c, turn, account.text(report));",
                "void report;", "heard", GEMINI],
            ["daemon-gemini-audit-before-send", 'const result = audit.before(event, start);',
                `if (item.content.startsWith('{"clientContent"')) return start();\n        const result = audit.before(event, start);`, "action", GEMINI],
            ["daemon-commentary", "c.live.commentary(turn.delegation, item) && !Redact.secret(sentence)", "false", "action"],
            ["daemon-router-tools", "c.brainOwner.value.start({ instructions: c.guidance.instructions, tools });",
                "c.brainOwner.value.start({ instructions: c.guidance.instructions, tools: [] });", "action"],
            ["daemon-router-approval", "router.route(call, { gen: turn.gen, op: turn.op });", "void call;", "action"],
            ["daemon-speakable", "const sentences = text.push(event.text);", "const sentences = [event.text];", "action"],
            ["daemon-recipient-provider", 'provider: resolved.provider, account: resolved.id, origin: Net.endpoint(provider.base).origin',
                'provider: provider.id, account: resolved.id, origin: Net.endpoint(provider.base).origin', "release"],
            ["daemon-release-request", "if (needed.length === 0) return;", "return;", "release"],
            ["daemon-heard-report", "if (account !== null && c.last === turn) heard(c, turn, account.text(report));",
                "void report;", "heard"],
            ["daemon-heard-whole", 'return account === null || turn.phase === "done" && !account.pending ? null : account;', "return account;", "heard"],
            ["daemon-heard-played", "c.live.played(e.source);", "", "heard"],
            ["daemon-heard-unplayed", "if (account !== null) heard(c, c.last, account.text(null));", "", "heard"],
            ["daemon-abandon", "        for (const live of [...draining]) live.port.release();", "", "unheard"],
            ["daemon-stream-ended", "closeStream(c, null);\n        cancelRelease(c);", "cancelRelease(c);", "stale"],
            ["daemon-stream-row-per-frame", "if (!stream.released.has(labels)) return transfer(", "if (true) return transfer(", "stale"],
            ["daemon-stream-recipients-reset", "if (stream.recipients !== c.recipients) {", "if (false) {", "failover"],
            ["daemon-audit-before-send", 'const result = audit.before(event, start);',
                `if (item.content.startsWith('{"type":"response.create"')) return start();\n        const result = audit.before(event, start);`, "action"]
        ]) {
            currentCase = "control=" + name;
            const kit = kitFrom(backend, [["ChainedEngine.js", needle, replacement]]);
            // The audit plant must parse, send the real spoken frame, and
            // fail at its missing frame record rather than at setup.
            new (require("node:vm").Script)(fs.readFileSync(path.join(kit.folder, "ChainedEngine.js"), "utf8"));
            const failed = name.endsWith("audit-before-send")
                ? error => error instanceof assert.AssertionError
                    && error.actual?.check === "label-set-audit-before-send" && error.actual.audited === false
                    && error.expected?.audited === true
                : name === "daemon-stream-recipients-reset"
                    ? error => error instanceof assert.AssertionError && error.actual?.check === "failover-reconnection-audit" && error.actual.rows === 0
                    : assert.AssertionError;
            await assert.rejects(() => daemonDelegation(kit, scenario, P, voiceStage), failed, name + " must turn red");
            controls++;
            console.log("control=" + name + " detected");
        }
        console.log("test-jarvis-live: ok cases=" + (Object.keys(cases).length + SHARED.length + 4) + " controls=" + controls
            + " connections=" + main.conns.length);
    } finally {
        for (const net of nets) net.close();
        for (const server of [main, other]) {
            for (const conn of server.conns) conn.socket.destroy();
            server.instance.closeAllConnections();
            await new Promise(resolve => server.instance.close(resolve));
        }
    }
}, folder => { standins(folder); audioStandins(folder); })?.catch(error => { console.error(error); process.exitCode = 1; });
