// Loopback stand-ins for the self-test's conversations (jarvis-selftest.sh
// --talk): the AI model, OpenAI Realtime, Gemini Live and ElevenLabs, all on
// 127.0.0.1:PORT inside the run's private network. No key is checked and
// nothing is recognized: the text of each microphone segment is the next line
// of SEGMENTS, which the driver writes before it speaks. The message shapes
// are the recorded ones of scripts/fixtures/jarvis-live. Usage:
//   node talk-server.js PORT SEGMENTS LOG
// The model answers after the ms in the file SEGMENTS.answer: a time longer
// than any pause that sends lets a cloud voice's thinking be pressed too.
// LOG gets one JSON line a request, connection and spoken sentence.
"use strict";
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { accept, frame, decoder } = require("./websocket.js");
const live = name => require(path.join(__dirname, "../jarvis-live", name + "-scripts.json")).scripts;
const REALTIME = live("realtime"), GEMINI = live("gemini-live");

// A service's own time, held still so a run measures Jarvis: how long the
// words take to come back and the voice to start.
const HEARD_MS = 250, VOICE_MS = 150;
const RATE = 24000;
const SPEECH_MS = 1500;

const [port, segments, logFile] = process.argv.slice(2);
const log = value => fs.appendFileSync(logFile, JSON.stringify({ at: Date.now(), ...value }) + "\n");
function nextSegment() {
    const lines = fs.existsSync(segments) ? fs.readFileSync(segments, "utf8").split("\n").filter(line => line !== "") : [];
    const text = lines.shift() ?? "";
    fs.writeFileSync(segments, lines.map(line => line + "\n").join(""));
    return text;
}
// A tone at speaking level, which the speaker's recorder times.
function speech() {
    const pcm = Buffer.alloc(RATE * 2 * SPEECH_MS / 1000);
    for (let at = 0; at < pcm.length / 2; at++) pcm.writeInt16LE(Math.round(9000 * Math.sin(2 * Math.PI * 220 * at / RATE)), at * 2);
    return pcm;
}
const copy = value => structuredClone(value);

function realtime(send) {
    let item = 0, reply = 0;
    send(copy(REALTIME.created[0]));
    return message => {
        if (message.type === "session.update") send(copy(REALTIME.updated[0]));
        else if (message.type === "input_audio_buffer.commit") {
            const id = "item_" + ++item, text = nextSegment();
            log({ kind: "heard", text });
            send({ ...copy(REALTIME.turn[0]), item_id: id });
            setTimeout(() => send({ ...copy(REALTIME.turn.at(-1)), item_id: id, transcript: text }), HEARD_MS);
        } else if (message.type === "response.create") {
            const id = "resp_" + ++reply, text = JSON.parse(message.response.input[0].content[0].text);
            log({ kind: "spoken", text });
            const named = value => ({ ...copy(value), response: { ...copy(value.response), id } });
            send(named(REALTIME["reply-old"][0]));
            setTimeout(() => {
                const pcm = speech();
                for (let at = 0; at < pcm.length; at += 48000)
                    send({ ...copy(REALTIME["reply-old"][1]), response_id: id, delta: pcm.subarray(at, at + 48000).toString("base64") });
                send({ ...copy(REALTIME["reply-old"].at(-1)), response_id: id, delta: text });
                send(named(REALTIME["done-old"][0]));
            }, VOICE_MS);
        }
    };
}

function gemini(send) {
    return message => {
        if (message.setup !== undefined) send(copy(GEMINI["setup-complete"][0]));
        else if (message.realtimeInput?.audioStreamEnd === true) {
            const text = nextSegment();
            log({ kind: "heard", text });
            setTimeout(() => {
                if (text !== "") send({ serverContent: { inputTranscription: { text } } });
                send({ serverContent: { inputTranscription: { finished: true } } });
                send({ serverContent: { turnComplete: true } });
            }, HEARD_MS);
        } else if (message.clientContent !== undefined) {
            const text = message.clientContent.turns[0].parts[0].text;
            log({ kind: "spoken", text });
            setTimeout(() => {
                const pcm = speech();
                for (let at = 0; at < pcm.length; at += 48000) {
                    const audio = copy(GEMINI["reply-old"][0]);
                    audio.serverContent.modelTurn.parts[0].inlineData.data = pcm.subarray(at, at + 48000).toString("base64");
                    send(audio);
                }
                send({ serverContent: { outputTranscription: { text: "Here is the answer." } } });
                for (const event of GEMINI["done-old"]) send(copy(event));
            }, VOICE_MS);
        }
    };
}

function chat(body, response) {
    const user = body.messages.filter(message => message.role === "user").map(message =>
        typeof message.content === "string" ? message.content : message.content.map(part => part.text ?? "").join(" "));
    log({ kind: "brain", text: user.at(-1) ?? "", users: user.length });
    let gone = false;
    response.on("close", () => { gone = true; });
    setTimeout(() => {
        if (gone) return;
        log({ kind: "answered" });
        response.writeHead(200, { "content-type": "text/event-stream" });
        const chunk = (delta, reason) => response.write("data: " + JSON.stringify({ id: "talk", object: "chat.completion.chunk",
            created: 1, model: body.model, choices: [{ index: 0, delta, finish_reason: reason }] }) + "\n\n");
        chunk({ role: "assistant", content: "Here is the answer." }, null);
        chunk({}, "stop");
        response.end("data: [DONE]\n\n");
    }, Number(fs.readFileSync(segments + ".answer", "utf8")));
}

const server = http.createServer((request, response) => {
    const chunks = [];
    request.on("data", chunk => chunks.push(chunk));
    request.on("end", () => {
        const json = value => { response.writeHead(200, { "content-type": "application/json" }); response.end(JSON.stringify(value)); };
        const url = new URL(request.url, "http://stand-in");
        if (url.pathname === "/v1/chat/completions") chat(JSON.parse(Buffer.concat(chunks)), response);
        else if (url.pathname === "/v1/models") json({ object: "list", data: [{ id: "stand-in", object: "model", created: 1, owned_by: "talk" }] });
        else if (url.pathname === "/v2/voices") json({ voices: [{ voice_id: "Prem1", name: "Calm guide", category: "premade" }], has_more: false, next_page_token: null });
        else if (/^\/v1\/text-to-speech\/[^/]+\/stream$/.test(url.pathname)) {
            log({ kind: "spoken", text: JSON.parse(Buffer.concat(chunks)).text });
            setTimeout(() => { response.writeHead(200, { "content-type": "audio/pcm" }); response.end(speech()); }, VOICE_MS);
        } else { log({ kind: "unknown", method: request.method, path: url.pathname }); response.writeHead(404).end(); }
    });
});
server.on("upgrade", (request, socket) => {
    const send = value => { if (!socket.destroyed) socket.write(frame(1, JSON.stringify(value))); };
    accept(request, socket);
    log({ kind: "connected", path: new URL(request.url, "http://stand-in").pathname });
    const receive = request.url.startsWith("/ws/") ? gemini(send) : realtime(send);
    socket.on("data", decoder(({ opcode, payload }) => {
        if (opcode === 8) socket.end(frame(8, payload));
        else if (opcode === 9) socket.write(frame(10, payload));
        else if (opcode === 1) receive(JSON.parse(payload.toString("utf8")));
    }));
    socket.on("error", () => {});
});
server.listen(Number(port), "127.0.0.1", () => log({ kind: "ready" }));
