// One conversation owner: chained speech or duplex delegation to a cloud voice.
// Session owns identity and deadlines, Audio owns pacing and heard accounting,
// WireBrain owns history and ToolRouter owns actions. This owner connects them
// per live generation. D165 retires the brain at every close.
// Contract: docs/decisions/D089-jarvis-chained-engine-and-heard-prefix.md.
"use strict";
const { Readable, Writable } = require("node:stream");
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const Policy = require("./Policy.js");
const Providers = require("./Providers.js");
const { PROVIDERS, unlistedChoice } = require("../AccountProviders.js");
const Net = require("./net.js");
const Guidance = require("./Guidance.js");
const Speakable = require("./Speakable.js");
const Tools = require("./Tools.js");
const OpenAIChat = require("./OpenAIChat.js");
const AnthropicMessages = require("./AnthropicMessages.js");
const CodexHarness = require("./CodexHarness.js");
const CopilotHarness = require("./CopilotHarness.js");
const PiHarness = require("./PiHarness.js");
const ClaudeCode = require("./ClaudeCode.js");
const LocalSpeech = require("./LocalSpeech.js");
const { PCM_RATE } = require("./Audio.js");
const Realtime = require("./Realtime.js");
const GeminiLive = require("./GeminiLive.js");
const ElevenLabs = require("./ElevenLabs.js");
const TurnEnd = require("./TurnEnd.js");
const TaskVoice = require("./TaskVoice.js");
const Redact = require("./Redact.js");
const WebSearch = require("./WebSearch.js");
const ScreenTask = require("./ScreenTask.js");
const { SCREEN_RETRY } = require("./ToolRouter.js");

// Speech adapter rows in selection order. A row is {select({settings,
// accounts, directories})} answering {kind:"ready", recipients, voices,
// open({net, recipients})} or {kind:"unconfigured", cause, detail?}, voices
// its {label, value} offers, whose value is the speaker its adapter's speak
// takes. A row's transcribe yields
// partials, then {kind: "final", text}; a ready row with `dictation: true`
// takes each utterance's words from the core's dictation recording (D064)
// and ends it with {kind: "ended", speech}, whether its voice activity
// heard speech. The ElevenLabs voice speaks over the ready row, which still
// hears the user (selectSpoken).
const SPEECH = Object.freeze({ local: LocalSpeech.row });
const DRIVERS = Object.freeze({ "openai-chat": OpenAIChat, "anthropic-messages": AnthropicMessages,
    "codex-app-server": CodexHarness, "copilot-acp": CopilotHarness, "pi-rpc": PiHarness, "claude-code": ClaudeCode });
// A tool's id and its model-facing name. A harness shows a brain that name
// behind its own prefix, which ends before the name starts. Speakable keeps
// a sentence of a brain's reply that holds one out of speech.
const TOOL_NAMES = Object.freeze([...Object.keys(Tools.TABLE), ...Tools.wireNames(Object.keys(Tools.TABLE)).keys()]);
// The duplex voices by their Voice provider setting: the provider row, the
// account provider whose stored key serves that row's origin, and the
// adapter. Both adapters keep Realtime.js's contract.
const DUPLEX = Object.freeze({
    realtime: Object.freeze({ id: "openai-realtime", account: "openai", adapter: Realtime }),
    gemini: Object.freeze({ id: "gemini-live", account: "gemini", adapter: GeminiLive })
});
function duplexOf(id) { return Object.values(DUPLEX).find(row => row.id === id) ?? null; }
// The hello carries no language setting; empty selects English.
const LANGUAGE = "";
// Object-mode chunks queued toward Audio, below its playback allowance.
const SPEECH_CHUNKS = 16;
// Released sentence text waiting for synthesis, in UTF-16 code units. One
// response is bounded at its source; this bounds the text Speakable made.
const SENTENCE_TEXT = 8 * 1024 * 1024;
// Capture bytes held for transcription before Audio sees backpressure.
const CAPTURE_BYTES = 16 * 1024;
// Release records name the transfer leaving the machine.
const RELEASE_EFFECT = "external";
const WAITING_FOR_PERMISSION = Policy.item("I'm waiting for your permission.", ["desktop"]);
const REPLACED = "My previous unfinished request is replaced by the following request.\n";
const RELEASE_SOURCES = { clipboard: "clipboard text", file: "file text", screen: "screen content",
    web: "web page text", command: "command output", agent: "Jarvis answers and coding agent messages" };

function joinNames(names) {
    return names.length <= 2 ? names.join(" and ") : names.slice(0, -1).join(", ") + " and " + names.at(-1);
}

function releaseNames(recipients, speechOnly = false) {
    const audience = speechOnly ? recipients.speech : [recipients.brain, ...recipients.speech];
    return [...new Set(audience
        .filter(recipient => recipient.kind === "network" && !Net.endpoint(recipient.origin).loopback)
        .map(recipient => PROVIDERS.find(row => row.id === recipient.provider)?.label ?? recipient.provider))];
}

function releaseQuestion(recipients, labels, answer = false) {
    const names = releaseNames(recipients, answer);
    if (answer && labels.length === 1 && labels[0] === "agent")
        return "Jarvis has answered. May " + (joinNames(names) || "I") + " read it to you?";
    const agent = answer ? "Jarvis's answer" : "the coding agent's message";
    const sources = labels.map(label => label === "agent" ? agent : RELEASE_SOURCES[label]);
    return "Send " + joinNames(sources) + " to " + joinNames(names) + "?";
}
// The cause a failed duplex stream's closing release row keeps, by the
// adapters' keyed fault (Realtime.js, GeminiLive.js); any other fault keeps
// voice-stopped. Audit.js refuses any other cause.
const STREAM_CAUSES = Object.freeze({ "live=key-refused": "key-refused" });
// Owner ruling VGS-1320: longer than a few seconds gets one spoken progress line per stated step.
const PROGRESS_AFTER_MS = 4000;
// The one sentence a voice preview speaks.
const PREVIEW_LINE = "This is how I sound when I answer you.";
const HISTORY_TURNS = 40;
const EARLIER_EXCHANGES = 8;
const EARLIER_MS = 12 * 60 * 60 * 1000;
// Leave the frame at the end of the wait available for a continuation.
const FRAME_MS = 20;
// The pause before a recording beside a screen task is tried again after a
// failure, so a recorder that cannot start is no loop.
const CHANGE_RETRY_MS = 1000;
// What Jarvis says about words spoken while a screen task runs, by what
// ToolRouter.correct tells of them.
const TASK_LINES = Object.freeze({
    accepted: "I passed that on.",
    refused: "The task could not take that.",
    late: "That came too late for the task.",
    secret: "I kept that back, because it looks like a password or a key.",
    running: "The task is still running.",
    unclear: "If that was for the task, start with the word correction, in English.",
    further: "That needs a new permission, so I stopped the task."
});
const VOICE_GROWTH_MS = 6000;
const VOICE_TURN_CHARS = 65536;

function earcon(kind) {
    const frames = PCM_RATE * (kind === "start" ? 150 : 170) / 1000;
    const pcm = Buffer.alloc(frames * 2);
    const from = kind === "start" ? 180 : 255;
    const to = kind === "start" ? 255 : 180;
    for (let frame = 0; frame < frames; frame++) {
        const position = frame / (frames - 1);
        // A raised-cosine envelope has no abrupt attack or release. The
        // integrated pitch glide keeps the phase continuous through it.
        const envelope = Math.sin(Math.PI * position) ** 2;
        const phase = (from * frame + (to - from) * frame * position / 2) / PCM_RATE;
        pcm.writeInt16LE(Math.round(2600 * envelope * Math.sin(2 * Math.PI * phase)), frame * 2);
    }
    return pcm;
}

function fail(code) { throw new Error("jarvis: engine=" + code); }
// A dictation request that did not answer "ok", as Session's keyed fault:
// the word the core or the service refused with, or the port's own end.
function dictationFault(result) {
    if (result.kind !== "answer") return "speech=dictation-" + result.kind;
    return "speech=dictation-" + (/^refused: dictation=([a-z-]{1,40})/.exec(result.answer)?.[1] ?? "refused");
}
function unconfigured(cause, detail) { return detail === undefined ? { kind: "unconfigured", cause } : { kind: "unconfigured", cause, detail }; }
// The index in VOICES, a speech row's {label, value} offers, of the voice
// SETTING names. The first offer stands for the unset setting
// (docs/architecture/design-system.md § Settings pages), and so for a voice
// of another provider, which this row cannot speak.
function voiceIndex(voices, setting) {
    const at = voices.findIndex(voice => voice.value === setting);
    return at === -1 ? 0 : at;
}
// Session's fault carries the producer's keyed cause, never other text.
function keyed(error) {
    const message = error?.message ?? "";
    return /^jarvis(?:-[a-z]+)?: [a-z-]+=[^\n]*$/.test(message)
        ? message.replace(/^jarvis: /, "").slice(0, 180) : "engine=unexpected";
}

// The one table of a turn fault's keyed cause, first match winning. A cause
// has a class: transient, account (a 429 too, since a spent quota answers
// it), refused-model, setup, unknown (the cause lost the provider's class or
// status) or permanent, which every unlisted cause is. category is the word
// Session and the shell name it by. failover says a later plan entry takes
// the turn over; ended, that the brain's program ended. needs is what a
// transient cause's restart further asks (restartOf). scripts/test-jarvis-engine.js
// holds a row for each class.
function cause(kind, category, failover, more = {}) {
    return Object.freeze({ class: kind, category, failover, ended: false, needs: null, ...more });
}
const PERMANENT = cause("permanent", "other", false);
const UNKNOWN = cause("unknown", "other", false);
const SETUP = cause("setup", "setup", false);
const ACCOUNT = cause("account", "account", true);
// A generic 429 can limit a model rather than the whole account.
const ACCOUNT_WIDE = cause("account", "account", true, { accountWide: true });
const USAGE_LIMIT = Object.freeze({ ...ACCOUNT_WIDE, notice: "has reached its usage limit" });
const ACCOUNT_REFUSED = Object.freeze({ ...ACCOUNT_WIDE, refused: true });
const SERVICE = cause("transient", "service", true);
const WIRE_CAUSES = new Map([
    ["unauthorized 401", ACCOUNT_WIDE], ["billing 402", ACCOUNT], ["forbidden 403", ACCOUNT], ["rate-limited 429", ACCOUNT],
    ["provider-error 500", SERVICE], ["unavailable 503", SERVICE], ["timeout 504", SERVICE], ["overloaded 529", SERVICE],
    // A missing or inaccessible model can return not_found_error.
    // https://platform.claude.com/docs/en/api/errors
    ["not-found 404", cause("refused-model", "model", false)]
]);
// A program that ended: its start's own failure, setpriv finding no program
// (127) or Codex's missing home are setup; any other end restarts only a
// brain that answered before, since one that never answered may not start.
function programEnd(setup) {
    return match => setup.test(match.input) ? cause("setup", "setup", true, { ended: true })
        : cause("transient", "app-stopped", true, { ended: true, needs: "answered" });
}
const CAUSES = Object.freeze([
    // Session deadlines, Audio child failures and the speech adapters below
    // use Session's shared teardown before it opens a successor operation.
    [/^thinking-timeout$/, () => cause("transient", "slow", false)],
    [/^playback-timeout$|^(?:capture|playback)-exit-|^(?:playback-pipe-closed|capture-overflow)$|^(?:audio-start: audio-readiness|device-probe: discovery-exit:)/, () => cause("transient", "audio", false)],
    [/^(?:playback-source: jarvis: )?speech=local-(?:end-timeout|synthesis-timeout|synthesis-empty|backlog|exit(?: |$)|write(?: |$))/, () => cause("transient", "voice", false)],
    [/^speech=dictation-(?:timeout|failed)$/, () => cause("transient", "dictation", false)],
    [/^(?:playback-source: jarvis: )?speech=elevenlabs-http status=([0-9]+)$/, ([, status]) => Number(status) === 408 || Number(status) >= 500
        ? cause("transient", "voice", false) : [401, 402, 403, 429].includes(Number(status)) ? ACCOUNT : SETUP],
    [/^(?:playback-source: jarvis: )?speech=elevenlabs-(?:timeout|stream-failed|audio-empty)$/, () => cause("transient", "voice", false)],
    [/^playback-source: jarvis: net=request$/, () => cause("transient", "voice", false)],
    [/^(?:playback-source: jarvis: )?speech=elevenlabs-(?:no-key|voice|format|row|owner)$/, () => SETUP],
    // Realtime server-events distinguishes server_error from client errors;
    // incomplete max_output_tokens can retry, content_filter cannot.
    // https://developers.openai.com/api/reference/resources/realtime/server-events
    [/^live=(?:disconnected code=\d+|start-timeout|input-overflow|send-backlog)$/, () => cause("transient", "connection", false)],
    [/^net=socket-not-open$/, () => cause("transient", "connection", false)],
    [/^live=response-timeout$/, () => cause("transient", "reply-cut", false)],
    [/^live=response status=incomplete(?: reason=max_output_tokens)?$/, () => cause("transient", "reply-cut", false)],
    [/^live=(?:server-error|response status=failed) type=[A-Za-z0-9_.-]+ code=(?:insufficient_quota|rate_limit_exceeded|invalid_api_key)$/, () => ACCOUNT],
    [/^live=(?:server-error|response status=failed) type=server_error code=[A-Za-z0-9_.-]+$/, () => cause("transient", "service", false)],
    [/^live=key-refused$/, () => ACCOUNT],
    [/^live=(?:no-key|voice|driver|format)$/, () => SETUP],
    [/^brain=stream-(?:failed|truncated)$/, () => cause("transient", "reply-cut", true)],
    // The provider's error event names no class: it is read unread.
    [/^brain=stream-error$/, () => UNKNOWN],
    // A local server that is down refuses its connection too: setup to the user.
    [/^net=request$/, () => cause("transient", "connection", true, { needs: "remote" })],
    [/^brain=(?:harness-api-error|codex-turn-failed|http) status=([0-9]+)$/, ([, status]) => Number(status) === 408 || Number(status) >= 500 ? SERVICE
        : status === "401" ? ACCOUNT_WIDE : [402, 403, 429].includes(Number(status)) ? ACCOUNT : UNKNOWN],
    [/^brain=harness-account-refused(?: provider=[a-z-]+ position=\d+)?$/, () => ACCOUNT_REFUSED],
    // CodexErrorInfo's plain codes (CodexAppServer ERROR_CODES): a limit
    // or refusal of the account, a service fault, a model the account lacks.
    [/^brain=codex-turn-failed code=usageLimitExceeded$/, () => USAGE_LIMIT],
    [/^brain=codex-turn-failed code=unauthorized$/, () => ACCOUNT_WIDE],
    [/^brain=codex-turn-failed code=(?:rateLimitExceeded|apiKeySpendLimitExceeded|projectSpendLimitExceeded|organizationSpendLimitExceeded)$/, () => ACCOUNT],
    [/^brain=codex-turn-failed code=(?:serverOverloaded|internalServerError)$/, () => SERVICE],
    [/^brain=codex-turn-failed code=modelNotFound$/, () => cause("refused-model", "model", true)],
    [/^brain=([a-z-]+) status=([0-9]+)$/, ([, name, status]) => WIRE_CAUSES.get(name + " " + status) ?? PERMANENT],
    [/^brain=harness-model-refused(?: |$)/, () => cause("refused-model", "model", true)],
    [/^brain=copilot-signed-out(?: |$)/, () => ACCOUNT_WIDE],
    [/^brain=harness-ended(?: |$)/, () => cause("transient", "app-stopped", true, { ended: true })],
    [/^brain=harness-exit(?: |$)/, programEnd(/ (?:code=127|cause=\S+)$/)],
    [/^brain=(?:codex|copilot|pi)-exited(?: |$)/, programEnd(/ code=127 | cause=(?:home-missing|not-started)$/)],
    [/^brain=(?:codex|copilot|pi)-start-timeout$/, () => cause("transient", "app-stopped", true, { ended: true })],
    [/^brain=(?:codex|copilot|pi)-start(?: |$)/, () => SETUP],
    [/^(?:brain=(?:content-type|no-key|model-required)|net=(?:redirect|key-origin|key-plaintext))$/, () => SETUP],
    [/^jarvis-keys: /, () => SETUP],
    [/^brain=(?:codex-turn-failed|pi-stop-error|harness-error-during-execution|(?:codex|copilot|pi)-closed)$/, () => UNKNOWN],
    [/^brain=copilot-stop-(?!refusal$)/, () => UNKNOWN]
]);
function causeOf(reason) {
    for (const [pattern, of] of CAUSES) {
        const match = pattern.exec(reason);
        if (match !== null) return of(match);
    }
    return PERMANENT;
}
function failoverCause(reason) { return causeOf(reason).failover; }
// Session's answer to a turn fault: restart the conversation once, which
// Session counts per user conversation, or stop it. Only a transient cause
// restarts, and only after a turn that did nothing a second request could
// repeat: facts.acted is a routed call, a confirmed release, a fast call, a
// relay line or a voice preview. facts.answered says the faulted brain
// finished a reply before; facts.remote, its origin is not loopback.
function restartOf(reason, facts) {
    const judged = causeOf(reason);
    const restart = judged.class === "transient" && !facts.acted && (judged.needs === null || facts[judged.needs] === true);
    return { kind: restart ? "restart" : "none", category: judged.category };
}
function unrestarted(reason) { return { kind: "none", category: causeOf(reason).category }; }

function providerLabel(provider) {
    return PROVIDERS.find(row => row.id === provider)?.label ?? provider;
}

function brainLabel(entry) {
    const label = entry.model === "" ? entry.label : entry.label + " " + entry.model;
    return label.slice(0, 180);
}

function failoverLine(from, to, resend, notice = "is not answering") {
    const start = from + " " + notice + ", so I am continuing on " + to + ".";
    return start + (resend ? " It has not heard what we said before." : " It has not heard what we said before. Please say your request again.");
}

// The clock item a user turn carries, for DATE on this computer's clock: no
// tool reads the time, so without it "what time is it" needs a command the
// user must confirm (VGS-2861).
function clockLine(date) {
    return "[clock] It is " + date.toLocaleString("en-US", { weekday: "long", year: "numeric", month: "long",
        day: "numeric", hour: "numeric", minute: "2-digit", timeZoneName: "short" }) + " on this computer.";
}

// A test run's record of what a brain wrote: one {gen, op, text} line for
// each text event, before Speakable reads it. Claude tool blocks add an
// empty text with timing metadata. trace is {marker, file}, the
// daemon's VGS_TEST_RUN and VGS_JARVIS_TRACE. Only the test-run marker with a
// path opens the file, so no session of a user's writes a transcript to disk
// (docs/architecture/jarvis.md § Capture and records). The file is the
// run's own: made 0600, never through a link, and only added to. A run's
// environment is its caller's to set, and a path that is not absolute would
// land in the daemon's working folder, so it is refused.
function tracer(trace) {
    if (trace.marker !== "1" || trace.file === undefined) return null;
    if (typeof trace.file !== "string" || !path.isAbsolute(trace.file)) fail("trace-path");
    const { O_WRONLY, O_APPEND, O_CREAT, O_NOFOLLOW } = fs.constants;
    const failed = (step, error) => fail("trace-" + step + " cause=" + (error.code ?? "unknown"));
    let fd;
    try { fd = fs.openSync(trace.file, O_WRONLY | O_APPEND | O_CREAT | O_NOFOLLOW, 0o600); }
    catch (error) { failed("open", error); }
    return {
        write(turn, text, detail) {
            try { fs.writeSync(fd, JSON.stringify({ gen: turn.gen, op: turn.op, text, ...detail }) + "\n"); }
            catch (error) { failed("write", error); }
        },
        // Teardown can run again after a failure inside it.
        close() {
            if (fd !== null) fs.closeSync(fd);
            fd = null;
        }
    };
}

// One wake point per waiter; notify releases every current waiter.
function signal() {
    let waiters = [];
    return {
        wait: () => new Promise(resolve => waiters.push(resolve)),
        notify() { const current = waiters; waiters = []; for (const resolve of current) resolve(); }
    };
}

/**
 * Choose the conversation plan from snapshot settings. The first ready speech
 * row wins; the brain comes from the saved account through Accounts.choose,
 * the provider table and the key reference. The speech and brain steps are
 * judged apart, so an unconfigured plan carries `cause`, the first failing
 * step's, speech before brain, and `causes`, every failing step's in that
 * order, which the daemon publishes for the setup view. A dictation row
 * holds the plan with the service's dictation cause, settings.dictation,
 * while the core's recording cannot start; its sidecar still loads.
 * refused is the identity of the cloud voice key its provider refused, or null.
 */
function select(settings, accounts, directories, listed = () => ({ voices: null, known: null, reading: false }), models = () => ({ kind: "none" }), refused = null) {
    const { list = null, ...speech } = selectVoice(settings, accounts, directories, listed, refused);
    const dictation = speech.kind === "ready" && speech.dictation === true && settings.dictation !== ""
        ? unconfigured(settings.dictation) : { kind: "ready" };
    const brain = selectBrain(settings, accounts, models);
    const failing = [speech, dictation, brain].filter(step => step.kind !== "ready");
    if (failing.length > 0) return { ...failing[0], speech, causes: failing.map(step => step.cause), list, modelLists: brain.modelLists };
    return { kind: "ready", speech, brain: brain.brain, entries: brain.entries, list, modelLists: brain.modelLists };
}

// A home folder's own keyed cause, or null for any other failure.
function homeCause(error) {
    return /^jarvis: (home=[a-z-]{1,60}|guidance=home-[a-z-]{1,50})$/.exec(error?.message ?? "")?.[1] ?? null;
}

/**
 * The plan with the home folder's step judged before its own, as {plan,
 * cautions}. home is the daemon's judgement of the folder the user chose. A
 * folder the daemon refused, or whose text Guidance cannot read, holds the
 * engine with its cause first: Jarvis never answers without the persona the
 * user chose. cautions are the causes of the home texts over their budget,
 * in the largest consumer's guidance, the local brain's: each loads whole and
 * holds nothing (Guidance homeLayers).
 */
function heldByHome(plan, home) {
    let cause = null;
    let cautions = [];
    switch (home.kind) {
    case "none": break;
    case "refused": cause = home.cause; break;
    case "ready":
        try { cautions = Guidance.compose("chained", "local", LANGUAGE, home.path).overBudget; }
        catch (error) {
            cause = homeCause(error);
            if (cause === null) throw error;
        }
        break;
    default: fail("home-state");
    }
    if (cause === null) return { plan, cautions };
    return { plan: { ...unconfigured(cause), speech: plan.speech, causes: [cause, ...(plan.kind === "ready" ? [] : plan.causes)], list: plan.list, modelLists: plan.modelLists },
        cautions };
}

// A stored key's identity: its reference and the stored list's revision
// (Secrets.revision). Adding a key under a new name gives a new reference;
// storing one again under its name, or removing and adding it, gives a new
// revision, so the key the user pasted gets its own try.
function keyIdentity(key) { return JSON.stringify([key.reference, key.secrets.revision()]); }

// The stored key a cloud voice uses: the Voice key setting's account, a
// keyring key of the provider ACCOUNT names, which may travel to PROVIDER's
// origin. {kind: "ready", key, recipient}, or the cloud voices' shared
// cause. A key whose identity is REFUSED, which its provider refused at the
// handshake, holds the step until another key is chosen or the key is stored again.
function voiceKey(settings, accounts, account, provider, refused = null) {
    if (!settings.voiceAccount) return unconfigured("speech=live-account-unselected");
    let judge, resolved;
    try { judge = accounts(); resolved = judge.resolve(settings.voiceAccount); }
    catch (error) {
        if (!/^jarvis-(?:accounts|keys): /.test(error?.message ?? "")) throw error;
        return unconfigured("speech=live-account-unreadable");
    }
    if (resolved === null || resolved.provider !== account || resolved.source.kind !== "keyring")
        return unconfigured("speech=live-key-required");
    const reference = resolved.source.reference;
    Net.assertKeyTarget(provider.base, reference.origin);
    if (refused !== null && refused === keyIdentity({ secrets: judge.secrets, reference })) return unconfigured("speech=live-key-refused");
    return { kind: "ready", key: { secrets: judge.secrets, reference },
        recipient: { kind: "network", provider: resolved.provider, account: resolved.id, origin: Net.endpoint(provider.base).origin } };
}

// VOICE, a preview's voice, while SPEECH, the voice's plan, offers it, else
// null: a preview plays only a voice of the provider's own list.
function offeredVoice(speech, voice) {
    return typeof voice === "string" && Array.isArray(speech.voices) && speech.voices.some(offer => offer.value === voice) ? voice : null;
}

function selectVoice(settings, accounts, directories, listed, refused) {
    if (Object.hasOwn(DUPLEX, settings.voiceProvider)) {
        const duplex = DUPLEX[settings.voiceProvider];
        const provider = Providers.select(duplex.id);
        const key = voiceKey(settings, accounts, duplex.account, provider, refused);
        if (key.kind !== "ready") return key;
        const voices = duplex.adapter.VOICES;
        return { kind: "ready", id: duplex.id, provider, key: key.key,
            voices, voice: voices[voiceIndex(voices, settings.voice)].value, recipients: [key.recipient] };
    }
    if (settings.voiceProvider === "elevenlabs") return selectSpoken(settings, accounts, directories, listed);
    return selectHearing(settings, accounts, directories);
}

/**
 * The ElevenLabs voice: the ready speech row hears the user, captions and
 * turn detection included, and ElevenLabs speaks with the stored key. Its
 * recipients are that row's and ElevenLabs's. LISTED(reference) answers the
 * key's voice list as {voices, known, reading}: voices the offers of the
 * last read, null before one answered and [] after a failed one; known the
 * ids a read of this key listed in this daemon's life, null before any; and
 * whether a read is in flight. The speaker is one of the offers, else the
 * Voice setting while a read listed it, so another provider's voice name
 * never becomes a request path. With neither, the step waits for a read
 * still to answer, or holds with the failed read's cause, which a Talk
 * reads again (voicesHeld). `list` asks the engine to read the voices for
 * this key, whatever the rest of the step answers.
 */
function selectSpoken(settings, accounts, directories, listed) {
    const provider = Providers.select("elevenlabs");
    const key = voiceKey(settings, accounts, "elevenlabs", provider);
    if (key.kind !== "ready") return key;
    const list = { provider, key: key.key, recipient: key.recipient };
    const hearing = selectHearing(settings, accounts, directories);
    if (hearing.kind !== "ready") return { ...hearing, list };
    const read = listed(key.key.reference);
    const voices = read.voices ?? [];
    const speaker = voices.length !== 0 ? voices[voiceIndex(voices, settings.voice)].value
        : read.known?.has(settings.voice) ? settings.voice : null;
    if (speaker === null)
        return { ...unconfigured(read.voices === null || read.reading ? "speech=elevenlabs-voices-reading" : "speech=elevenlabs-voice"), list };
    return { ...hearing, id: "elevenlabs", voices, speaker, recipients: [...hearing.recipients, key.recipient],
        spoken: { provider, key: key.key }, list };
}

function selectHearing(settings, accounts, directories) {
    let speech = unconfigured("speech=no-adapter");
    for (const [id, row] of Object.entries(SPEECH)) {
        const answer = row.select({ settings, accounts, directories });
        if (answer.kind === "ready") return { ...answer, id, speaker: answer.voices[voiceIndex(answer.voices, settings.voice)].value };
        if (answer.kind !== "unconfigured") fail("speech-row");
        if (speech.cause === "speech=no-adapter") speech = answer;
    }
    return speech;
}

function selectedBrain(settings, accounts, id, model, position, models, modelLists) {
    const primary = position === 0;
    if (id === "") return primary ? unconfigured("brain=unselected") : null;
    let judge, choice;
    try {
        judge = accounts();
        const requested = model ?? settings.model ?? "";
        choice = judge.choose(id, requested, models(judge, id));
        if (choice.list !== undefined) modelLists.push({ judge, id: choice.list, catalog: choice.catalog });
    } catch (error) {
        // Only the account and key readers' keyed failures are a cause here.
        if (!/^jarvis-(?:accounts|keys): /.test(error?.message ?? "")) throw error;
        return primary ? unconfigured("brain=accounts-unreadable", error.message) : null;
    }
    if (choice.kind === "refused") return primary ? unconfigured("brain=" + choice.cause) : null;
    if (choice.kind !== "accepted") fail("brain-choice");
    const account = choice.account;
    const provider = Providers.select(account.provider);
    if (!Object.hasOwn(DRIVERS, provider.driver)) fail("driver");
    const target = Net.endpoint(provider.base);
    // A key or local server with a live catalog names its resolved model.
    // An Anthropic key and every sign-in program run the saved model and
    // effort, each "" for a program's own, and with no model saved the
    // choice unlistedChoice makes for the provider of the account resolved
    // here: a hello sent before the account reader's first answer could not
    // name it. On a hello that made the choice it changes nothing.
    const chosen = account.model !== "" ? { model: account.model, effort: "" }
        : model !== undefined ? unlistedChoice({ ...settings, model, effort: "" }, account.provider)
        : unlistedChoice(settings, account.provider);
    return { provider, model: chosen.model, effort: chosen.effort, id, position,
        label: providerLabel(account.provider),
        account: account.source,
        key: account.source.kind === "keyring" ? { secrets: judge.secrets, reference: account.source.reference } : null,
        recipient: { kind: "network", provider: provider.id, account: account.id, origin: target.origin },
        guidance: Guidance.compose("chained", target.loopback ? "local" : "text", LANGUAGE) };
}

function selectBrain(settings, accounts, models) {
    const modelLists = [];
    const first = selectedBrain(settings, accounts, settings.brain, undefined, 0, models, modelLists);
    const entries = first.kind === "unconfigured" ? [] : [first];
    if (Array.isArray(settings.fallbacks)) {
        for (const [index, fallback] of settings.fallbacks.entries()) {
            if (fallback === null || typeof fallback !== "object") continue;
            const entry = selectedBrain(settings, accounts, fallback.brain, fallback.model, index + 1, models, modelLists);
            if (entry !== null) entries.push(entry);
        }
    }
    // Each conversation freezes the entries ready when it opens.
    if (entries.length === 0) return { ...first, modelLists };
    return { kind: "ready", brain: entries[0], entries, modelLists };
}

/**
 * create({session, state, audit, router, accounts, policy, fault, captionLimit,
 * harness, directories}) owns the daemon's conversations. session is
 * the Session judge and state returns its current record; audit is the daemon's
 * writer; directories are the hello's state, data and runtime roots; router supplies
 * offer, route, observe and interrupted; accounts returns an Accounts judge;
 * policy returns {profile, cloudVision}; fault reports a speech failure that
 * no capture or turn remains to carry. captionLimit is the wire's transcript
 * bound. harness is {bridge, gate, env, runtime} for a harness brain: the
 * tool bridge, the HarnessGate, the environment its program is started from
 * and a function answering the runtime directory. tasks is the coding-task
 * port a relay turn needs: held() lists the held prompts, answer(task,
 * prompt, value) answers one, and interrupted(gen, ask), released(gen, ask)
 * and withheld(gen, text, ask) report back to TaskVoice. home answers the
 * daemon's judgement of the user's home folder: {kind: "none"}, {kind:
 * "ready", path} or {kind: "refused", cause}; rejudge has the daemon judge
 * the folder and the setup again. trace is {marker, file}, the daemon's
 * test-run marker and trace path, which tracer judges. request is the
 * daemon's shell request port, ShellRequests' send, which a dictation row's
 * utterances record through.
 */
function create({ session, state, audit, router, accounts, policy, fault, captionLimit, display = () => {}, harness = null, tasks = null, directories, dispatch, clock, configured = () => {}, fatal = error => { throw error; }, log = () => {}, home = () => ({ kind: "none" }), rejudge, replies = () => null, localTime = null, trace = {}, request = null, modelUsed = () => {}, renewal = () => {}, allow = () => {} }) {
    if (!Number.isSafeInteger(captionLimit) || captionLimit < 1) fail("caption-limit");
    const brainText = tracer(trace);
    let plan = unconfigured("engine=starting");
    let conversation = null;
    // The duplex voices, of any conversation, whose connections still wait
    // for the usage they owe (Realtime.js retire).
    const draining = new Set();
    // REVISIT(D165): Only completed exchanges cross generations. No adapter,
    // grant, tool result, pending work or heard prefix belongs to this list.
    const earlier = [];
    let expiry = null;
    let selectedHome;
    let configuredHome;
    const now = () => clock.wallNow?.() ?? clock.now();

    function expireWords() {
        if (expiry !== null) clock.clear(expiry);
        expiry = null;
        const at = now();
        while (earlier.length && earlier[0].expires <= at) earlier.shift();
        if (earlier.length) expiry = clock.set(expireWords, earlier[0].expires - at);
    }
    function clearWords() {
        earlier.length = 0;
        if (expiry !== null) clock.clear(expiry);
        expiry = null;
    }
    function checkHome() {
        const folder = homePath();
        if (selectedHome !== folder) clearWords();
        selectedHome = folder;
    }
    function remember(c, turn, words) {
        if (conversation !== c || turn.stopped || Redact.secret(words)) return;
        const question = Policy.item(words, ["speech"]);
        const reply = c.toolHistory || !turn.reply || Redact.secret(turn.reply)
            ? null : Policy.item(turn.reply, [...turn.labels]);
        // The brain finished. A flush can now retire the player without a
        // completion callback, so keep the question and the omission mark
        // now. Only the matching player's completion can add the reply.
        const pending = (turn.speaking && state().playback.kind !== "idle") || (c.live !== null && turn.replyStarted);
        const exchange = { gen: c.gen, expires: now() + EARLIER_MS, question, reply: pending ? null : reply };
        if (pending && reply !== null) turn.earlier = { exchange, reply };
        earlier.push(exchange);
        if (earlier.length > EARLIER_EXCHANGES) earlier.shift();
        expireWords();
    }
    function previousWords(c) {
        if (c.continued || c.turns !== 0 || earlier.length === 0) return [];
        checkHome();
        expireWords();
        return earlier.filter(exchange => exchange.gen !== c.gen)
            .map(({ question, reply }) => Policy.earlierWords(question, reply, c.recipients))
            .filter(item => item !== null);
    }

    function clearBrainHistory(c) {
        c.replaced = false;
        c.owner = null;
        c.historyLabels.clear();
        c.foreign = false;
        c.toolHistory = false;
        c.turns = 0;
        c.heard = null;
        c.results = [];
    }

    // The conversation's brain closes, and its next turn opens a new one
    // whose history starts again.
    function freshBrain(c) {
        c.brainOwner.value?.close();
        c.brainOwner.value = null;
        clearBrainHistory(c);
    }
    const answered = new WeakSet();
    // Conversation cues outlive only their playback operation. A stop cue
    // must never reopen the brain, network transport or microphone.
    let cue = null;
    // A main question borrows a receipt. Only its own confirmation can
    // consume it, and neither its text nor its callback belongs to a turn.
    let question = null;
    let pendingStarts = 0;
    let retired = null;
    let closed = false;
    let idleAt = null;
    let daemonSpeech = null;
    let speechState = { kind: "new" };
    // While a local voice setup run holds the local voice closed
    // (localSetup), { released }, the promise of its sidecar's exit; else
    // null. The sidecar holds local-setup.lock shared for its whole life,
    // which setup-local takes alone to replace a model, so no sidecar
    // starts until the run ends.
    let setup = null;
    // Whether the voice provider hears the user on this computer, which the
    // setup's cause holds while the run replaces the tier under it.
    let hearsHere = false;
    // The identity of the row the daemon's sidecar last started from.
    let speechIdentity = null;
    // The identity of the cloud voice key its provider refused at the
    // handshake (live=key-refused), which holds the plan with
    // speech=live-key-refused until a judge selects another key or none.
    let refusedKey = null;
    const homePath = () => { const judged = home(); return judged.kind === "ready" ? judged.path : null; };
    // Whether the home folder's own cause holds the plan.
    let homeHeld = false;
    // The causes of the home texts over their budget (heldByHome), which
    // every configuration answer carries.
    let cautions = [];
    // The settings of the last configure, which a voice list's answer
    // judges again.
    let lastSettings = null;
    // The ElevenLabs voices of one key: identity is its reference's JSON,
    // voices null before a read answered and [] after a failed one, known
    // the ids of its last read that listed any, and net the read in
    // flight's owner, or null.
    let voiceList = { identity: null, voices: null, known: null, net: null };
    let listReads = 0;
    // Ordinary hellos keep the selected catalog answers and reads in flight.
    const modelReads = new Map();
    let modelsFor = null;
    function modelOffers(judge, id) {
        const read = modelReads.get(id);
        if (read === undefined) return { kind: "none" };
        // Key-list edits are rare. The existing revision detects replacement
        // under the same reference without maintaining a second revision per key.
        if (read.revision === undefined || read.revision === judge.secrets.revision()) return read.answer;
        read.stop.abort();
        modelReads.delete(id);
        return { kind: "none" };
    }
    function cancelModels(keep = null) {
        for (const [id, read] of modelReads) {
            if (read.revision !== undefined && keep?.has(id) && read.answer.kind !== "failed") continue;
            read.stop.abort();
            modelReads.delete(id);
        }
    }
    function modelsHeld() {
        for (const read of modelReads.values()) {
            if (read.revision !== undefined && read.answer.kind === "failed") return true;
        }
        return plan.kind === "unconfigured" && plan.causes.some(cause => cause === "brain=models-unavailable" || cause === "brain=model-unavailable");
    }
    const listed = reference => voiceList.identity === JSON.stringify(reference)
        ? { voices: voiceList.voices, known: voiceList.known, reading: voiceList.net !== null }
        : { voices: null, known: null, reading: false };

    function configuration() {
        const local = plan.speech?.kind === "ready" && plan.speech.lifetime === "daemon";
        // A setup run holds Talk down with its cause, also once its install
        // removed the tier the plan read.
        const cause = setup !== null && hearsHere ? "speech=local-setting-up"
            : local && speechState.kind === "starting" ? "speech=local-loading"
            : local && speechState.kind === "refused" ? "speech=local-" + speechState.error.code.split(" ")[0] : null;
        if (plan.kind !== "ready") {
            const { speech, list, modelLists, ...answer } = plan;
            if (cause === null) return { ...answer, cautions };
            // One cause per step, in step order (JarvisProtocol setupCauses):
            // the home folder's that heldByHome put first keeps the lead, and
            // the sidecar's takes the speech step's place from the recording's.
            const home = answer.causes.filter(other => /^(home|guidance)=/.test(other));
            const rest = answer.causes.filter(other => !/^(home|guidance|speech)=/.test(other));
            return { ...answer, cause: home[0] ?? cause, causes: [...home, cause, ...rest], cautions };
        }
        if (cause === "speech=local-loading")
            return { kind: "loading", cause, causes: [cause], cautions };
        if (cause !== null) return { kind: "unconfigured", cause, causes: [cause], cautions };
        return { kind: "ready", cautions };
    }

    function startSpeech(row) {
        if (setup !== null) fail("local-setting-up");
        speechState = { kind: "starting" };
        speechIdentity = row.identity;
        const owner = row.open({ clock, changed: () => {
            if (!closed && owner.status().kind === "ready") {
                speechState = { kind: "ready" };
                configured(configuration());
            }
        } });
        daemonSpeech = owner;
        configured(configuration());
        void owner.closed.then(({ error }) => {
            if (closed || daemonSpeech !== owner) return;
            daemonSpeech = null;
            // A startup refusal revokes admission. An own-child fault
            // reloads on the next permitted request after the child is reaped.
            speechState = error.kind === "refused" || (speechState.kind === "starting" && error.code === "ready-timeout")
                ? { kind: "refused", error, publication: row.publication } : { kind: "unloaded" };
            configured(configuration());
        });
    }

    // Replace the daemon's sidecar with the plan's row when that row's
    // identity differs: the cloned voice setting changed, or a clone setup
    // or removal published. Never under a conversation, whose pending
    // speech the old sidecar holds; its end or the next one's open does.
    function reargue() {
        if (closed || setup !== null || conversation !== null || plan.speech?.kind !== "ready" || plan.speech.lifetime !== "daemon"
                || speechState.kind === "new" || speechIdentity === plan.speech.identity) return;
        daemonSpeech?.close();
        startSpeech(plan.speech);
    }
    // The daemon's sidecar for ROW, started when none runs; refused while a
    // local voice setup run holds the local voice closed.
    function daemonOwner(row) {
        if (setup !== null) fail("local-setting-up");
        if (daemonSpeech === null) startSpeech(row);
        return daemonSpeech;
    }

    function usage(event) {
        const result = audit.usage(event);
        if (result.kind !== "recorded") log("jarvis: engine=usage-write cause=" + result.cause);
    }
    // Lease loss and the daemon's close: no voice connection waits, and what
    // each still owes is written unread.
    function abandon() {
        for (const live of [...draining]) live.port.release();
    }

    function releaseEvent(c, identity, labels, decision, outcome) {
        return { kind: "release", gen: identity.gen, op: identity.op, tool: "release",
            args: { labels, recipients: c.recipients }, effect: RELEASE_EFFECT, decision, confirmed: "none", outcome };
    }
    // An asked or withheld item travels as its marker; its decision is kept.
    function record(c, identity, labels, decision) {
        if (audit.record(releaseEvent(c, identity, labels, decision, "completed")).kind !== "recorded") fail("audit-write");
    }
    // A duplex stream is one audited transfer under the speech session's
    // identity, opened by its connection's own pending row. Each frame is
    // judged by Policy.release; the first frame of each label set to the
    // current recipient set leaves one pending row before it is sent, and
    // later frames of that release ride on it, so a stream of ten frames a
    // second writes no row per frame. A failover's new recipient set starts
    // its releases afresh, its reconnection first. The stream's end closes
    // its rows with one row: completed, or failed with the stream cause
    // Audit keeps, never the fault's own text.
    function streamTransfer(c, identity, item, start) {
        const stream = c.stream !== null && c.stream.op === identity.op ? c.stream : null;
        if (stream === null) return transfer(c, identity, item, () => {
            closeStream(c, null);
            c.stream = { gen: identity.gen, op: identity.op, recipients: c.recipients, released: new Set() };
            return start();
        });
        if (stream.recipients !== c.recipients) {
            stream.recipients = c.recipients;
            stream.released = new Set();
        }
        // Policy.item keeps each label set in one canonical order.
        const labels = item.labels.join(",");
        if (Policy.claimed(item)) return transfer(c, identity, item, start);
        if (!stream.released.has(labels)) return transfer(c, identity, item, () => {
            stream.released.add(labels);
            return start();
        });
        sendable(c, item);
        return start();
    }
    function closeStream(c, reason) {
        const stream = c.stream;
        if (stream === null) return;
        c.stream = null;
        const ending = reason === null ? { outcome: "completed" }
            : { outcome: "failed", cause: Object.hasOwn(STREAM_CAUSES, reason) ? STREAM_CAUSES[reason] : "voice-stopped" };
        const result = audit.record({ ...releaseEvent(c, stream, ["speech"], "send", ending.outcome),
            ...(ending.cause === undefined ? {} : { cause: ending.cause }) });
        // The stream has already ended: a failed write is reported, not raised.
        if (result.kind !== "recorded") log("jarvis: engine=audit-write stream cause=" + result.cause);
    }
    // Every transfer is judged against the whole set, then audited first.
    function sendable(c, item) {
        const decision = Policy.release(item, c.recipients, c.grants);
        if (decision.kind !== "send") fail("release-" + item.labels.join("-"));
        return decision;
    }
    function transfer(c, identity, item, start) {
        const decision = sendable(c, item);
        const event = releaseEvent(c, identity, item.labels, "send", "pending");
        if (decision.forwardRef !== undefined) event.forwardRef = decision.forwardRef;
        const result = audit.before(event, start);
        if (result.kind !== "started") fail("audit-write");
        return result.value;
    }

    function eligibleEntry(failedAccounts) {
        return plan.entries.findIndex(item => !failedAccounts.has(item.recipient.account));
    }

    function open(gen) {
        if (closed) fail("closed");
        if (plan.kind !== "ready") fail("unconfigured");
        checkHome();
        const facts = policy();
        // Session keeps its spent restarts for this user conversation, even
        // when the fault closed the brain and discarded its history.
        const previous = state().failures?.length > 0 ? retired : null;
        const failedAccounts = previous?.failedAccounts ?? new Set();
        const entry = eligibleEntry(failedAccounts);
        if (entry === -1) fail("no-account");
        const activePlan = { ...plan, brain: plan.entries[entry] };
        const recipients = Policy.recipients({ conversation: "jarvis-" + gen, profile: facts.profile,
            cloudVision: facts.cloudVision, brain: activePlan.brain.recipient, speech: activePlan.speech.recipients });
        const net = Net.create(recipients);
        // late holds at most one call: the router runs one action at a time.
        // relay is the held prompt the user's next words answer, or null;
        // retried is that prompt once it was asked again after unjudged words.
        const c = { gen, plan: activePlan, entry, recipients, net, retired: new Set(), speech: null, spoken: null, liveOpen: null, brainOwner: { value: null }, guidance: null, owner: null, fleet: "", grants: [], heard: null, relay: null, retried: null, unmatched: null,
            decisions: new Set(), releasePending: null, late: new Map(), results: [], turn: null, last: null,
            collection: null, answerUtterance: null, rev: 0, quiet: Promise.resolve(), live: null, stream: null, replaced: false,
            turns: 0, historyLabels: new Set(), foreign: false, failedAccounts, continued: false, toolHistory: false, closingPlayback: null,
            voiceTurn: null, voiceCaption: null, captionFlush: null, change: null, telling: null, explained: null };
        try {
            const duplex = duplexOf(plan.speech.id);
            if (duplex !== null) {
                c.live = duplex.adapter.create({ provider: plan.speech.provider, clock, captionLimit, answerAtStart, answerHeld,
                    usage: event => usage({ account: c.plan.speech.key.reference.account, ...event }),
                    drains: count => { if (count === 0) draining.delete(c.live); else draining.add(c.live); },
                    // Each connection has a net owner of its own: one still
                    // waiting for its usage outlives the conversation's.
                    log, conversation: e => ({ net: { websocket: (item, options) => Net.create(c.recipients).websocket(item, options) },
                        key: plan.speech.key, language: LANGUAGE, voice: offeredVoice(plan.speech, e.voice) ?? plan.speech.voice,
                        preview: e.preview === true ? PREVIEW_LINE : null,
                        grants: () => c.grants, transfer: (item, start) => streamTransfer(c, e, item, start) }) });
                c.speech = { close: () => c.live.port.release({ wait: true }) };
            } else {
                reargue();
                c.speech = plan.speech.lifetime === "daemon" ? daemonOwner(plan.speech) : plan.speech.open({ net, recipients });
                // A failover replaces the net owner and the grants, so the
                // voice reads both at each request.
                if (plan.speech.spoken !== undefined) c.spoken = ElevenLabs.create({ provider: plan.speech.spoken.provider,
                    net: () => c.net, key: plan.speech.spoken.key, grants: () => c.grants, clock,
                    transfer: (item, start) => transfer(c, question?.identity ?? c.last, item, start) });
            }
        } catch (error) {
            c.brainOwner.value?.close();
            c.brainOwner.value = null;
            net.close();
            throw error;
        }
        return c;
    }
    // observe() ends a conversation before any effect of a newer generation.
    function current(gen) {
        if (gen !== state().gen) fail("stale-conversation");
        if (conversation !== null && conversation.gen !== gen) fail("conversation-generation");
        if (conversation === null) conversation = open(gen);
        else if (conversation.plan.speech.lifetime === "daemon" && daemonSpeech === null)
            conversation.speech = daemonOwner(conversation.plan.speech);
        return conversation;
    }
    // A close always revokes the program and its bridge. Only cancellation
    // and playback cleanup can still owe the retired generation a receipt.
    function end() {
        const c = conversation;
        if (c === null) return;
        log("jarvis: info conversation=closed gen=" + c.gen);
        // observe runs before SessionRunner consumes playback-flush. Keep the
        // old voice's account before release, and wait for Audio's close ack.
        if (state().playback.kind === "flushing" && state().playback.gen === c.gen) {
            let release;
            const quiet = new Promise(resolve => { release = resolve; });
            c.closingPlayback = { turn: c.last, account: cut(c, c.last), release, quiet };
        }
        conversation = null;
        discardVoice(c);
        if (c.change?.timer) clock.clear(c.change.timer);
        closeStream(c, null);
        cancelRelease(c);
        c.grants.length = 0;
        c.decisions.clear();
        // A task line the ending conversation cut off, by stop, lock, a
        // failed turn or a failed playback, goes back to TaskVoice, which
        // tells it the other way.
        if (c.last !== null) unheard(c, c.last);
        if (c.turn !== null) stop(c.turn);
        if (c.last !== null) c.last.speech?.end();
        for (const utterance of [c.collection?.utterance, c.answerUtterance])
            if (utterance) utterance.abort();
        const ownedBrain = c.brainOwner.value;
        let quiet = ownedBrain === null ? c.quiet : ownedBrain.cancel();
        c.brainOwner.value = null;
        ownedBrain?.close();
        if (c.closingPlayback !== null) quiet = Promise.all([quiet, c.closingPlayback.quiet]).then(() => undefined);
        if (c.plan.speech.lifetime !== "daemon") c.speech.close();
        c.spoken?.close();
        for (const door of c.retired) door.close();
        c.retired.clear();
        c.net.close();
        retired = { gen: c.gen, closed: quiet, failedAccounts: c.failedAccounts,
            playback: c.closingPlayback === null ? null : c };
        // After the teardown this observation runs, not inside it.
        queueMicrotask(reargue);
    }
    function cancelRelease(c) {
        if (c.releasePending === null) return;
        c.releasePending.resolve(false);
        c.releasePending = null;
    }
    function collecting(c, collection) {
        return collection !== null && session.collecting(state(), { gen: c.gen, op: collection.op });
    }

    // One capture as an adapter reads it: Audio writes the sink, and frames
    // hands each chunk on while running() holds. Each frame reaches the
    // adapter as a speech-labelled item, so a network adapter's own send
    // re-judges what it carries.
    function captured(running) {
        let held = null;
        let finished = false;
        let released = false;
        const wake = signal();
        const sink = new Writable({
            highWaterMark: CAPTURE_BYTES,
            // Frames after the adapter stopped reading have no consumer.
            write(chunk, encoding, done) {
                if (released || !running()) { done(); return; }
                held = { chunk, done };
                wake.notify();
            },
            final(done) { finished = true; wake.notify(); done(); },
            destroy(error, done) {
                finished = true;
                held = null;
                wake.notify();
                done(error);
            }
        });
        const frames = { [Symbol.asyncIterator]() { return { async next() {
            for (;;) {
                if (!running()) return { value: undefined, done: true };
                if (held !== null) {
                    const { chunk, done } = held;
                    held = null;
                    done();
                    return { value: Policy.item(chunk, ["speech"]), done: false };
                }
                if (finished) return { value: undefined, done: true };
                await wake.wait();
            }
        }, async return() {
            released = true;
            held?.done();
            held = null;
            return { value: undefined, done: true };
        } }; } };
        // A stopped reader wakes and ends; its held frame is dropped.
        return { sink, frames, drop() { held = null; wake.notify(); } };
    }

    // One utterance's dictation recording: begin asks the core to record
    // once Session admitted the capture, and stop hands back voxtype's words.
    // finish is "stop" or "cancel"; an end asked for while the start waits
    // runs once it answers. settle receives {kind: "text", text} or {kind:
    // "failed", cause} once, and nothing for a cancelled recording. Session's
    // collection deadline bounds the whole utterance, so it bounds each reply.
    function dictation(settle, started) {
        if (request === null) fail("dictation-port");
        const record = { phase: "new", end: null };
        const send = (kind, done) => request(kind, [], session.COLLECTION_TIMEOUT_MS, done);
        const ok = result => result.kind === "answer" && result.answer === "ok";
        function finish(how) {
            if (record.phase === "new" || record.phase === "starting") { record.end = how; return; }
            if (record.phase !== "recording") return;
            if (how === "cancel") {
                record.phase = "ended";
                // A recording already gone, as the service cancels at a lock,
                // answers a refusal that leaves nothing to undo.
                send("dictation.cancel", () => {});
                return;
            }
            record.phase = "stopping";
            send("dictation.stop", result => {
                record.phase = "ended";
                settle(ok(result) ? { kind: "text", text: result.data.text } : { kind: "failed", cause: dictationFault(result) });
            });
        }
        function begin() {
            if (record.phase !== "new") return;
            if (record.end === "cancel") {
                record.phase = "ended";
                return;
            }
            record.phase = "starting";
            pendingStarts++;
            send("dictation.start", result => {
                pendingStarts--;
                if (!ok(result)) {
                    record.phase = "ended";
                    if (record.end !== "cancel") settle({ kind: "failed", cause: dictationFault(result) });
                } else {
                    record.phase = "recording";
                    if (record.end !== null) finish(record.end);
                    else started?.();
                }
                checkIdle();
            });
        }
        return { begin, stop: () => finish("stop"), cancel: () => finish("cancel") };
    }

    // Pin the request and observed playback idle time to physical input.
    // A completed transcript can arrive after release or after a replacement.
    function answerAtStart() {
        const hold = state().approval;
        return hold.kind === "held" ? { gen: hold.gen, op: hold.op, id: hold.id, digest: hold.digest,
            beganAt: clock.now(), idleAt } : null;
    }

    function answerHeld(answer, text) {
        if (answer === null) return state().approval.kind === "held";
        const phrase = TaskVoice.phrase(text);
        if (["yes", "confirm", "yes confirm"].includes(phrase))
            dispatch({ type: "confirm", ...answer, source: "voice" });
        else if (["no", "cancel", "no cancel"].includes(phrase))
            dispatch({ type: "approval-cancel", ...answer, source: "voice" });
        else if (answer.id === question?.identity.id) withdraw(answer);
        return true;
    }

    // Speech to text. The capture sink exists while Audio holds the
    // recorder; one utterance yields partials and one final.
    function transcription(c, e) {
        const answer = answerAtStart();
        // A recording opened beside a running screen task is for that task
        // alone, whatever ends first.
        const task = changeable(c);
        const held = answer !== null && answer.id === question?.identity.id;
        let output = null;
        // running: transcribing; ending: the row's final came and the
        // dictation recording's words are awaited; concluded: final delivered
        // or failed; aborted: abandoned by the conversation or by its
        // replacement. begin starts the dictation recording once a turn takes
        // the words: a live collection, or the held request it answers.
        const utterance = { state: "running", collection: null, draft: null, sink: null, answers: answer !== null || task !== null,
            // Speech this recording still owes words for.
            speaking: task !== null && e.mode === "hold",
            // A next recording leaves words for the task on their way.
            replace() { if (task === null || !over()) utterance.abort(); }, abort() {
            if (utterance.state !== "running" && utterance.state !== "ending") return;
            utterance.state = "aborted";
            utterance.speaking = false;
            input.drop();
            void output?.return?.();
            record?.cancel();
        }, begin() { record?.begin(); } };
        // Audio's teardown ends the utterance. A conversation that ended
        // with it aborts the utterance in end().
        const input = captured(() => utterance.state === "running");
        const { sink, frames } = input;
        utterance.sink = sink;
        const over = () => sink.writableEnded || sink.destroyed;
        // The final words: the answer to a held request by its phrase, else
        // the collection's final.
        function concluded(text) {
            utterance.state = "concluded";
            log("jarvis: info input-final=" + (text.trim() === "" ? "empty" : "text") + " gen=" + e.gen + " capture=" + e.op);
            if (task !== null) {
                utterance.speaking = false;
                changed(c, task, text, e.mode === "hold");
                if (e.mode !== "hold") reopen();
                return;
            }
            if (answerHeld(answer, text)) return;
            const draft = utterance.draft;
            if (draft === null) utterance.collection?.done("final", text);
            else {
                const agreed = draftWords(draft.text) === draftWords(text) && spokenCommand(text) === null;
                dispatch({ type: "final", gen: e.gen, op: utterance.collection.op, text, agreed });
                if (agreed && c.turn?.voiceTurn === draft) {
                    c.turn.resendText = text;
                    closeVoice(c, draft);
                }
            }
        }
        // The next utterance beside the task takes a recorder of its own. One
        // that ended by itself is Audio's to report, and none follows it.
        function reopen() {
            if (!over() && conversation === c && session.live(state(), e, "capture", ["opening", "open"]))
                dispatch({ type: "capture-rebind", gen: e.gen, op: e.op });
        }
        // Neither the call nor the task ends with a recording that failed. A
        // hold ends with it. In an open call its recorder stays, unread, and
        // the next one follows after a pause.
        function lostWords() {
            const spoke = utterance.speaking;
            utterance.speaking = false;
            input.drop();
            if (e.mode === "hold") reopen();
            else clock.set(reopen, CHANGE_RETRY_MS);
            if (spoke) tell(c, task, TASK_LINES.refused);
        }
        function failedInput(reason, error = new Error("jarvis: " + reason)) {
            if (task !== null) { lostWords(); return; }
            // Audio reduces a stream error to provider-disconnected. Report
            // the keyed producer cause while Session still owns this input.
            const collection = utterance.collection;
            const bound = collecting(c, collection);
            const capturing = session.live(state(), e, "capture", ["opening", "open", "closing"]);
            if (bound) collection.failed(reason);
            else if (capturing) dispatch({ type: "capture-failed", gen: e.gen, op: e.op, reason });
            else if (answer !== null) {
                // Dictation's stop can answer after Audio destroyed this sink.
                // The utterance still owns its held answer, not the recorder's
                // later close operation. Session judges the unchanged hold.
                if (conversation === c && c.answerUtterance === utterance)
                    dispatch({ type: "approval-input-failed", gen: e.gen, op: answer.op,
                        id: answer.id, digest: answer.digest, reason });
                if (!sink.destroyed) sink.destroy();
                return;
            }
            if (!sink.destroyed) sink.destroy(error);
            else if (!bound && !capturing) fault("speech-transcribe: " + reason);
        }
        // The sidecar's latest caption of this utterance.
        let captioned = "";
        let near = false;
        function sending(on) {
            near = on;
            const words = captioned.trim();
            const eligible = on && e.mode === "conversation" && record !== null && utterance.collection !== null && utterance.draft === null
                && words !== "" && c.relay === null && !session.newConversationWords(words)
                && spokenCommand(words) === null;
            if (eligible) utterance.draft = { text: words, started: false, waiting: [] };
            dispatch({ type: "input-sending", gen: e.gen, op: e.op, on, draft: eligible ? words : undefined });
        }
        // The recorder's close and voxtype's stop reply can arrive in either
        // order. Neither a partial nor a terminal result alone owns the hold.
        let stopped = null;
        function finishAnswer() {
            if (utterance.state === "aborted" || !sink.question.closed || stopped === null) return;
            const agreed = sink.question.phase === "heard" && TaskVoice.phrase(captioned) === TaskVoice.phrase(stopped);
            concluded(agreed ? stopped : "");
        }
        // A refused recording supplies no final words, including an empty
        // transcript that could hide its failure.
        const record = c.plan.speech.dictation !== true ? null : dictation(result => {
            if (utterance.state !== "running" && utterance.state !== "ending") return;
            if (held) {
                stopped = result.kind === "text" ? result.text : "";
                finishAnswer();
                return;
            }
            if (result.kind === "text") {
                concluded(result.text);
                return;
            }
            // The core ends a recording one second before voxtype's own
            // length limit (D106), so an open conversation that waited
            // longer holds none once the user speaks, and the stop answers
            // idle: the words the sidecar captioned are then the utterance's.
            if (result.cause === "speech=dictation-idle" && utterance.state === "ending" && captioned.trim() !== "") {
                log("jarvis: info input-words=caption cause=dictation-idle gen=" + e.gen + " capture=" + e.op);
                concluded(captioned);
                return;
            }
            const running = utterance.state === "running";
            if (running) {
                input.drop();
                void output?.return?.();
            }
            utterance.state = "concluded";
            failedInput(result.cause);
        }, () => {
            if (held) observedDictation(answer, "recording", () => {
                if (sink.question.phase === "starting") sink.question.phase = "ready";
            });
        });
        if (held) sink.question = { phase: "quiet", quiet: 0, closed: false, begin: utterance.begin, close() {
            this.closed = true;
            if (this.phase !== "heard") {
                utterance.abort();
                withdraw(answer);
            } else finishAnswer();
        } };
        async function run() {
            let rev = 0;
            try {
                transfer(c, e, Policy.item("", ["speech"]), () => {
                    output = c.speech.transcribe(frames, { detect: e.mode !== "hold" })[Symbol.asyncIterator]();
                });
                for (;;) {
                    const step = await output.next();
                    if (utterance.state !== "running") return;
                    if (step.done) fail("transcript-unfinished");
                    const event = step.value;
                    if (event === null || typeof event !== "object") fail("transcript");
                    if (event.kind === "heard") {
                        utterance.speaking = task !== null;
                        utterance.collection?.done("collect-heard");
                    } else if (event.kind === "sending" && typeof event.on === "boolean") {
                        sending(event.on);
                    } else if (event.kind === "unbroken") {
                        dispatch({ type: "input-unbroken", gen: e.gen, op: e.op });
                    } else if (event.kind === "partial" && typeof event.text === "string") {
                        if (!Number.isSafeInteger(event.rev) || event.rev <= rev) fail("transcript-revision");
                        rev = event.rev;
                        captioned = event.text;
                        if (record === null || e.mode !== "conversation")
                            utterance.collection?.done("partial", event.text);
                        else if (near && utterance.draft === null) sending(true);
                    } else if (event.kind === "final" && record === null && typeof event.text === "string") {
                        void output.return?.();
                        concluded(event.text);
                        return;
                    } else if (event.kind === "ended" && record !== null && typeof event.speech === "boolean") {
                        void output.return?.();
                        // voxtype would still write words for silence, so an
                        // utterance with no speech is not stopped. Neither is
                        // a recording whose words no turn takes.
                        if (!event.speech || !utterance.answers && utterance.collection === null) {
                            record.cancel();
                            concluded("");
                        } else {
                            utterance.state = "ending";
                            record.stop();
                        }
                        return;
                    } else fail("transcript");
                }
            } catch (error) {
                if (utterance.state !== "running") return;
                utterance.state = "concluded";
                record?.cancel();
                failedInput(keyed(error), error);
            }
        }
        void run();
        return utterance;
    }

    // The running screen task that words said now can change, or null.
    function changeable(c) {
        const s = state();
        return c !== null && s.gen === c.gen && session.correctable(s) ? { gen: s.action.gen, op: s.action.op, brain: s.action.brain } : null;
    }

    // WORDS the user said beside TASK. The router judges them and hands the
    // task what its card allows; this owner says what became of them. id is
    // the cloud voice's own name for the words, or null.
    function changed(c, task, words, held, id = null) {
        if (words.trim() === "") { retell(c); return; }
        router.correct(words, { gen: task.gen, op: task.op, held }, told => {
            if (conversation !== c) return;
            const runs = changeable(c)?.op === task.op;
            switch (told) {
            case "stop": audit.cleanup("stop", () => dispatch({ type: "stop" })); break;
            case "further":
                if (id !== null) voiceTranscript(c, { role: "user", item: id, text: words, stage: "final" });
                dispatch({ type: "task-change", gen: task.gen, op: task.op, text: words, delegation: id });
                break;
            case "status": tell(c, task, TASK_LINES.running); break;
            case "unclear":
                if (c.explained !== task.op) {
                    c.explained = task.op;
                    tell(c, task, TASK_LINES.unclear);
                    break;
                }
                // fall through
            // Other talk with an open microphone gets no answer.
            case "other": if (held && runs) tell(c, task, TASK_LINES.running); break;
            default: tell(c, task, TASK_LINES[told]);
            }
        });
        retell(c);
    }
    // A line about the task's words. It waits while the user speaks, since a
    // line closes the local voice's microphone.
    function tell(c, task, text) {
        c.telling = { op: task.brain, text };
        retell(c);
    }
    function retell(c) {
        const telling = c.telling;
        if (telling === null || c.answerUtterance?.speaking || c.change !== null && c.change.parts.length !== 0) return;
        c.telling = null;
        const turn = c.turn;
        if (turn === null || turn.op !== telling.op || turn.stopped) return;
        if (turn.speaking) say(c, turn, telling.text, ["desktop"]);
        else line(c, turn, telling.text, ["desktop"], true);
    }

    // The explicit setup check uses the daemon-owned keyword detector.
    // It starts no conversation and sends no audio to a brain.
    function spotting(e) {
        if (plan.speech?.check !== true) fail("check-unavailable");
        const owner = daemonOwner(plan.speech);
        const { sink, frames } = captured(() => true);
        void owner.check(frames).outcome.then(result => {
            if (result.kind === "checked") dispatch({ type: "voice-checked", gen: e.gen, op: e.op, result: result.result });
            // Final detector work completes after Audio closes the sink.
            else if (result.kind === "failed")
                dispatch({ type: "voice-check-failed", gen: e.gen, op: e.op, reason: keyed(result.error) });
        });
        return sink;
    }

    // Text to speech for one brain turn: one Readable for Audio, fed by the
    // adapter from released sentences. Synthesis waits on Audio; the brain
    // is read to its end, so its deadline never waits on speech.
    // SPEAKER, a preview's voice, else the chosen one (offeredVoice).
    function speech(c, speaker) {
        const sentences = [];
        let queued = 0;
        const input = signal(), wanted = signal();
        let ended = false;
        const readable = new Readable({ objectMode: true, highWaterMark: SPEECH_CHUNKS,
            read() { wanted.notify(); } });
        // Audio reports a failed source as a failed playback, including one
        // destroyed before Audio attached its own listener.
        readable.on("error", () => {});
        let output = null;
        // A flush or a stopped turn closes the stream: the request in flight
        // ends now, not when its next audio arrives.
        readable.once("close", () => { ended = true; input.notify(); wanted.notify(); void output?.return?.(); });
        const sentenceInput = { [Symbol.asyncIterator]() { return { async next() {
            for (;;) {
                if (sentences.length !== 0) {
                    const value = sentences.shift();
                    queued -= value.item.content.length;
                    return { value: value.item, done: false };
                }
                if (ended) return { value: undefined, done: true };
                await input.wait();
            }
        }, async return() { ended = true; return { value: undefined, done: true }; } }; } };
        async function pump() {
            output = (c.spoken ?? c.speech).speak(sentenceInput, speaker ?? c.plan.speech.speaker)[Symbol.asyncIterator]();
            try {
                for (;;) {
                    const step = await output.next();
                    if (readable.destroyed) { void output.return?.(); return; }
                    if (step.done) { readable.push(null); return; }
                    if (!readable.push(step.value)) await wanted.wait();
                }
            } catch (error) { readable.destroy(error); }
        }
        void pump();
        return {
            readable, handed: false,
            queue(item) {
                if (queued + item.content.length > SENTENCE_TEXT) fail("speech-queue");
                queued += item.content.length;
                sentences.push({ item });
                input.notify();
            },
            end() { ended = true; input.notify(); }
        };
    }

    // Keep one caption-sized tail, starting at a word boundary. The
    // overlay uses the absolute word index to continue its reveal.
    function displayWords(turn, sentence) {
        const previous = turn.display ?? { first: 0, text: "" };
        const words = sentence.replace(/[\x00-\x1f\x7f]/g, " ").trim().split(/\s+/);
        const text = (previous.text ? previous.text + " " : "") + words.join(" ");
        const excess = text.length - captionLimit;
        const cut = excess > 0 ? text.indexOf(" ", excess - 1) + 1 : 0;
        const first = previous.first + (cut ? text.slice(0, cut).trim().split(" ").length : 0);
        turn.display = { first, text: text.slice(cut || Math.max(0, excess)) };
        if (state().voiceMute.kind === "on") {
            turn.displayed = true;
            display(turn.gen, turn.op, turn.display);
        }
    }

    function say(c, turn, sentence, labels = [...turn.labels], fromCall = false, spokenItem = null) {
        if (turn.stopped) return;
        if (turn.fixed !== undefined) {
            const key = normalizedLine(sentence);
            // Only a completed handoff can promise a check with main.
            // A setup answer can legitimately give the same advice on its own.
            if (!fromCall && key === HANDOFF_KEY) return;
            if (!fromCall && key === RETRY_KEY) return;
            if (turn.fixed.has(key)) return;
            if (fromCall || READINESS_KEYS.has(key)) turn.fixed.add(key);
        }
        // The answer drops every line that has not started; one that plays
        // finishes first, as Session holds the reply behind it.
        turn.pendingLine = null;
        turn.waitingLine = null;
        const item = spokenItem ?? Policy.item(sentence, labels);
        if (c.live !== null) {
            // The provider's transcript follows playback. Keep the released
            // words for the muted overlay, separate from the heard account.
            if (c.live.commentary(turn.delegation, item) && !Redact.secret(sentence)
                    && Policy.release(item, c.recipients, c.grants).kind === "send")
                displayWords(turn, sentence);
            return;
        }
        const queue = () => {
            if (turn.speech === null) {
                turn.speech = speech(c, turn.voice ?? null);
            }
            if (!turn.speaking) {
                turn.speaking = true;
                clearProgress(turn);
                turn.done("play", { interruptible: true });
            }
            turn.speech.queue(item);
        };
        if (c.spoken !== null && Policy.claimed(item)) {
            sendable(c, item);
            queue();
        } else transfer(c, turn, item, queue);
        caption(c, turn, sentence);
    }

    function normalizedLine(text) {
        return text.toLowerCase().replace(/[.!?]+$/u, "").replace(/\s+/gu, " ").trim();
    }
    function draftWords(text) {
        return normalizedLine(text).replace(/\bjavis\b/gu, "jarvis");
    }
    function spokenCommand(text) {
        return Tools.match(text) ?? Tools.match(text, true);
    }

    // A line, the acknowledgement or a progress line, is Jarvis's word while
    // the brain works, never its reply: it leaves through the reply's release
    // and audit, is never repeated in a turn, and a secret is never spoken.
    // It plays in a stream of its own, which Session admits as feedback, so
    // the microphone opens again once it has played; a line asked for while
    // one plays waits, replacing an older waiting one.
    // beside: a line about words said during a screen task. Each such word
    // gets its own, also a repeated line and one after the reply began.
    function line(c, turn, text, labels, beside = false) {
        if (turn.stopped || turn.speaking || turn.replyStarted && !beside || Redact.secret(text)) return false;
        if (state().approval.kind === "held") return false;
        const key = normalizedLine(text);
        if (key === "" || key === HANDOFF_KEY || key === RETRY_KEY || turn.lines.has(key) && !beside) return false;
        if (turn.voiceTurn !== undefined && !turn.voiceTurn.started) {
            voiceOutput(c, turn, allowed => { if (allowed) line(c, turn, text, labels, beside); });
            return true;
        }
        try {
            const speakable = Speakable.create(LANGUAGE);
            const sentences = [...speakable.push(text), ...speakable.finish()];
            if (sentences.length === 0) return false;
            // Only a stream Session admitted plays; a line it refused, as
            // while an approval is held, leaves no stream and the next line
            // asks again.
            if (c.live === null && turn.lineStream !== null) {
                turn.waitingLine = { text, labels, beside };
                return true;
            }
            turn.lines.add(key);
            const items = sentences.map(sentence => Policy.item(sentence, labels));
            // A line is no reply the user waits for: one the gate would ask
            // about or withhold is not spoken, and the turn goes on.
            if (items.some(item => Policy.release(item, c.recipients, c.grants).kind !== "send")) return false;
            // A duplex voice captions the words it speaks, as for a reply.
            if (c.live !== null) {
                for (const item of items) c.live.commentary(turn.delegation, item, { line: true });
                return true;
            }
            for (const [at, item] of items.entries()) {
                transfer(c, turn, item, () => {});
                caption(c, turn, sentences[at]);
            }
            turn.pendingLine = items;
            turn.done("feedback", { cue: "line" });
            return true;
        } catch (error) {
            failed(c, turn, error);
            return false;
        }
    }

    // Session admitted the turn's line: its stream is made once, holds the
    // line alone and ends with it.
    function lineAdmitted(c, turn) {
        const stream = speech(c);
        turn.lineStream = stream;
        for (const item of turn.pendingLine ?? []) stream.queue(item);
        turn.pendingLine = null;
        stream.end();
    }

    function progress(c, turn) {
        if (clock === undefined) return;
        turn.progressTimer = clock.set(() => {
            turn.progressTimer = null;
            turn.progressDue = true;
            if (conversation !== c || turn.stopped || turn.speaking || !session.live(state(), turn, "turn", ["thinking"])) return;
            if (turn.step !== null) line(c, turn, turn.step, [...turn.labels]);
        }, PROGRESS_AFTER_MS);
    }

    function stated(c, turn, stream) {
        for (const step of stream.steps()) {
            turn.step = step;
            if (turn.progressDue) line(c, turn, step, [...turn.labels]);
        }
    }

    // A failover's old net owner takes no new request: the voice asks c.net
    // at each sentence. A sentence ElevenLabs is still streaming was
    // released under the old set and keeps its transport to its last chunk;
    // the owner closes once it ends, or at end(). A sentence queued before
    // the switch but not yet requested is judged against the new set, where
    // the old grants fail: one with a label only a grant released is not
    // spoken, and the user hears the failover line next.
    function retire(c, door) {
        if (c.spoken === null) {
            door.close();
            return;
        }
        c.retired.add(door);
        void c.spoken.idle(door).then(() => {
            if (c.retired.delete(door)) door.close();
        });
    }

    function nextBrain(c) {
        return c.plan.entries.findIndex((entry, index) => index > c.entry && !c.failedAccounts.has(entry.recipient.account));
    }

    async function switchBrain(c, turn, index) {
        const old = c.plan.brain;
        c.entry = index;
        c.plan.brain = c.plan.entries[c.entry];
        cancelRelease(c);
        c.late.clear();
        clearBrainHistory(c);
        if (c.brainOwner.value !== null) {
            const brain = c.brainOwner.value;
            c.brainOwner.value = null;
            await brain.cancel();
            brain.close();
        }
        cancelRelease(c);
        if (conversation !== c) return null;
        // The voice's connections have net owners of their own and keep
        // waiting for the usage they owe.
        if (c.live !== null && c.liveOpen !== null) c.live.port.release({ wait: true });
        retire(c, c.net);
        c.grants.length = 0;
        c.decisions.clear();
        const facts = policy();
        c.recipients = Policy.recipients({ conversation: "jarvis-" + c.gen + "-" + c.entry, profile: facts.profile,
            cloudVision: facts.cloudVision, brain: c.plan.brain.recipient, speech: c.plan.speech.recipients });
        c.net = Net.create(c.recipients);
        c.guidance = null;
        // The recipient set changes, but the pending reply still belongs to
        // this delegation. Carry its identity, not the old voice's words.
        if (c.live !== null && c.liveOpen !== null)
            c.live.port.open(c.liveOpen.e, c.liveOpen.events, turn.stopped ? null : turn.delegation ?? null);
        return { from: brainLabel(old), to: brainLabel(c.plan.brain) };
    }

    // Jarvis's words are the sentences released for speech. Each one grows
    // the turn's caption segment under the conversation's rising revision; a
    // segment at the wire's bound closes and the rest starts the next one.
    function caption(c, turn, sentence) {
        let text = sentence.replace(/[\x00-\x1f\x7f]/g, " ");
        // A segment with no room for the separator and one character closes.
        if (turn.caption.length + 1 >= captionLimit) concluded(c, turn);
        if (turn.caption !== "") text = " " + text;
        while (text !== "") {
            if (turn.caption.length === captionLimit) {
                concluded(c, turn);
                text = text.trimStart();
                continue;
            }
            const room = captionLimit - turn.caption.length;
            turn.caption += text.slice(0, room);
            text = text.slice(room);
            captioned(c, turn, "partial");
        }
    }
    function captioned(c, turn, stage) {
        turn.done("transcript", { role: "assistant", text: turn.caption, stage, rev: ++c.rev });
    }
    // A reply's end, or a full segment, closes the open segment.
    function concluded(c, turn) {
        if (turn.caption !== "") captioned(c, turn, "final");
        turn.caption = "";
    }

    function stop(turn) {
        turn.stopped = true;
        if (turn.voiceTurn !== undefined) {
            const voice = turn.voiceTurn;
            const cancelled = voice.waiting.filter(entry => entry.turn === turn);
            voice.waiting = voice.waiting.filter(entry => entry.turn !== turn);
            for (const entry of cancelled) entry.deliver(false);
        }
        turn.pendingLine = null;
        turn.waitingLine = null;
        clearProgress(turn);
        turn.speech?.end();
    }
    function clearProgress(turn) {
        if (turn.progressTimer !== null && turn.progressTimer !== undefined) clock.clear(turn.progressTimer);
        turn.progressTimer = null;
    }
    function restartFor(c, turn, reason) {
        const recipient = c.plan.brain.recipient;
        return restartOf(reason, {
            acted: turn !== null && (turn.relay !== null || turn.fast !== undefined || turn.routed === true || turn.calls.length !== 0 || turn.released === true),
            answered: answered.has(c.brainOwner.value),
            remote: recipient.kind === "network" && !Net.endpoint(recipient.origin).loopback });
    }
    // Session owns output after the engine has concluded its last turn.
    // c.last alone is history, not evidence that its answer is pending.
    function pendingTurn(c) {
        const s = state();
        const pending = s.speech.kind === "open" && (s.speech.reply.kind !== "none"
            || s.playback.kind === "playing" && s.playback.source === s.speech.op)
            || s.playback.kind === "feedback" && s.playback.reply.kind === "waiting"
            || s.playback.kind === "flushing" && s.playback.reply.kind === "waiting"
            || s.playback.kind === "playing" && c.last?.op === s.playback.source;
        return c.turn ?? (pending ? c.last : null);
    }
    function failed(c, turn, error) {
        if (turn.stopped) return;
        if (turn.voiceTurn !== undefined && !turn.voiceTurn.started) {
            voiceOutput(c, turn, allowed => { if (allowed) failed(c, turn, error); });
            return;
        }
        stop(turn);
        if (c.turn === turn) c.turn = null;
        concluded(c, turn);
        const reason = keyed(error);
        faulted(c, turn.done, reason, restartFor(c, turn, reason));
    }
    // A failed turn ends its conversation in Session. Its brain closes here,
    // before Session's end reaches observe, so the end retains no faulted
    // brain and the next conversation starts fresh at the first eligible entry
    // (D121).
    function faulted(c, done, reason, restart) {
        freshBrain(c);
        done("brain-failed", { reason, restart });
    }

    // The brain's guidance with the home text as it reads now, and the
    // home's reply choices as the daemon last read them (Replies.js), null
    // before a reading. No hello
    // follows an edit inside the folder, so an entry the layout makes can be
    // gone from a home judged ready, the Jarvis package after kendex's render
    // is removed among them: that miss judges the home once and reads it again.
    function guidanceNow(c) {
        const folder = homePath();
        if (folder === null) return c.plan.brain.guidance;
        try { return c.plan.brain.guidance.withHome(folder, replies()); }
        catch (error) { if (error.message !== "jarvis: home=absent") throw error; }
        rejudge();
        const judged = home();
        if (judged.kind !== "ready") throw new Error("jarvis: " + (judged.kind === "refused" ? judged.cause : "home=absent"));
        return c.plan.brain.guidance.withHome(judged.path, replies());
    }

    function openBrain(c, owner, done) {
        try { c.guidance = guidanceNow(c); }
        catch (error) {
            if (homeCause(error) === null) throw error;
            const reason = keyed(error);
            faulted(c, done, reason, unrestarted(reason));
            return false;
        }
        // Off the runner's drain, the judgement's snapshot can end the
        // conversation at once, its turn stopped with it.
        if (conversation !== c) return false;
        c.brainOwner.value = DRIVERS[c.plan.brain.provider.driver].create({ provider: c.plan.brain.provider,
            model: c.plan.brain.model, effort: c.plan.brain.effort, net: c.net, recipients: c.recipients, key: c.plan.brain.key,
            usage,
            account: c.plan.brain.account, gen: c.gen, harness,
            traceTool: brainText === null ? undefined : timing => {
                if (c.turn?.phase === "streaming") brainText.write(c.turn, "", { kind: "tool-prefix", ...timing });
            },
            modelFallback: nextBrain(c) === -1, modelUsed });
        const tools = router.offer();
        c.fleet = fleetRoute(tools);
        c.brainOwner.value.start({ instructions: c.guidance.instructions, tools });
        c.owner = owner;
        return true;
    }

    // The fleet tools an offer holds, which Main Jarvis host and the
    // satellite's reading choose between (ComputerHelp, Satellite.js).
    function fleetRoute(tools) {
        return tools.filter(tool => tool.id.startsWith("fleet.")).map(tool => tool.id).join(",");
    }

    // The saved Always allow keys (the vgs.jarvis setting alwaysAllow).
    function allowed() {
        const saved = state().settings.alwaysAllow;
        return Array.isArray(saved) ? saved.map(row => row.grant) : [];
    }

    // Always allow covers the whole label, including later answers.
    function releaseLabel(c, labels) {
        return "Send " + joinNames(labels.map(label => RELEASE_SOURCES[label])) + " to " + joinNames(releaseNames(c.recipients));
    }

    async function requestRelease(c, identity, labels) {
        let needed = labels.filter(label => !c.decisions.has(label));
        if (needed.length === 0) return;
        if (identity.voiceTurn?.started === false && !await awaitVoice(c, identity)) return;
        if (c.releasePending !== null) fail("release-busy");
        const { keys, standing } = Policy.releaseGrants(c.recipients, needed, allowed());
        // A label a saved key covers is released as the user's Yes is.
        if (standing.length !== 0) {
            const saved = { identity, labels: standing, recipients: c.recipients, keys };
            if (!settle(c, saved, true, "none", standing.map(label => Policy.grantKind(keys[label])))) return;
            needed = needed.filter(label => !standing.includes(label));
            if (!needed.length) return;
        }
        // A relay's answer goes straight to speech. The saved key still
        // covers the whole recipient set, including the brain.
        const text = releaseQuestion(c.recipients, needed, identity.relay?.answer === true);
        const id = crypto.randomUUID();
        const digest = crypto.createHash("sha256").update(JSON.stringify({ labels: needed, recipients: c.recipients })).digest("hex");
        record(c, identity, needed, "ask");
        let resolve;
        const answered = new Promise(done => { resolve = done; });
        c.releasePending = { id, labels: needed, identity, recipients: c.recipients, keys, resolve, announced: false };
        dispatch({ type: "approval", gen: identity.gen, op: identity.op, purpose: "release", id, digest,
            text, physical: false, tool: "release", timeoutMs: session.RESPONSE_TIMEOUT_MS, cancellable: false,
            grantable: needed.every(label => Object.hasOwn(keys, label)),
            label: needed.every(label => Object.hasOwn(keys, label)) ? Policy.grantLine(releaseLabel(c, needed)) : "" });
        // A router outcome can request this while the runner drains effects.
        // Its queued proposal must be reduced before we inspect the hold.
        await Promise.resolve();
        const held = state().approval;
        if (c.releasePending?.id === id && (held.kind !== "held" || held.id !== id)) {
            c.releasePending = null;
            resolve(false);
        }
        await answered;
    }

    function decided(e, accepted) {
        const c = conversation;
        const pending = c?.releasePending;
        if (pending === undefined || pending === null || pending.id !== e.id || c.gen !== e.gen) return;
        if (state().turn.kind !== "thinking" || state().turn.op !== pending.identity.op) {
            c.releasePending = null;
            pending.resolve(false);
            return;
        }
        if (pending.recipients !== c.recipients) {
            c.releasePending = null;
            pending.resolve(false);
            return;
        }
        c.releasePending = null;
        const saves = accepted && e.always === true && pending.labels.every(label => Object.hasOwn(pending.keys, label));
        pending.resolve(settle(c, pending, accepted, !accepted ? "none" : e.confirmed === "voice" ? "voice" : "physical",
            saves ? pending.labels.map(label => Policy.grantKind(pending.keys[label])) : [], saves));
    }

    // The user's answer to a release of PENDING's labels, or a saved key's
    // (STANDING, the keys it went under): one audited row, then the
    // conversation's decision and, on a Yes, its grant. A Yes with Always
    // allow saves each label's key. True when the content may go.
    function settle(c, pending, accepted, confirmed, standing, saves = false) {
        const grant = { recipients: pending.recipients, labels: pending.labels };
        const result = audit.before({ ...releaseEvent(c, pending.identity, pending.labels,
            accepted ? "send" : "withhold", "pending"), confirmed,
            ...(standing.length === 0 ? {} : { standing }) }, () => {
            for (const label of pending.labels) c.decisions.add(label);
            if (accepted) c.grants.push(grant);
            for (const label of saves ? pending.labels : []) allow(pending.keys[label], Policy.grantLine(releaseLabel(c, [label])));
        });
        // A turn that sent content on the user's confirm is never restarted.
        if (result.kind === "started" && accepted && c.turn !== null && c.turn.op === pending.identity.op) c.turn.released = true;
        return result.kind === "started" && accepted;
    }

    function voiceOutput(c, turn, deliver, speaks = true) {
        const voice = turn.voiceTurn;
        if (voice === undefined || voice.started) { deliver(!turn.stopped); return; }
        voice.waiting.push({ turn, deliver, speaks });
        wakeVoice(c, voice);
    }

    function awaitVoice(c, turn) {
        return new Promise(resolve => voiceOutput(c, turn, resolve));
    }

    // When a pause since the last sound sends the words.
    function voiceEnd(voice) { return voice.last + TurnEnd.wait(voice.text) + FRAME_MS; }

    function wakeVoice(c, voice) {
        if (!voice.started && (voice.waits || voice.parts === undefined || voice.parts.length !== 0)) return;
        for (const { turn, deliver, speaks } of voice.waiting.splice(0)) {
            const allowed = conversation === c && c.turn === turn && !turn.stopped;
            if (allowed && speaks) closeVoice(c, voice);
            deliver(allowed);
        }
    }

    // Session's look while the pause runs: about to send for the last part
    // of the wait, then sent, also where a sound held no words.
    function pauseVoice(voice) {
        if (voice.pause !== null) clock.clear(voice.pause);
        voice.pause = null;
        if (voice.parts.length > 0 || !voice.waits) return;
        const end = voiceEnd(voice);
        const at = (when, next) => { voice.pause = clock.set(() => { voice.pause = null; next(); }, Math.max(0, when - clock.now())); };
        const sent = () => {
            if (clock.now() >= end) sentVoice(voice);
            else at(end, () => sentVoice(voice));
        };
        if (voice.soon) { sent(); return; }
        at(end - TurnEnd.SOON_MS, () => {
            voice.soon = true;
            dispatch({ type: "input-sending", ...voice.capture, on: true });
            sent();
        });
    }
    function sentVoice(voice) {
        if (voice.pause !== null) clock.clear(voice.pause);
        voice.pause = null;
        voice.soon = voice.waits = false;
        if (voice.reset && conversation?.voiceTurn === voice && state().gen === voice.capture.gen) {
            dispatch({ type: "new-conversation" });
            return;
        }
        dispatch({ type: "input-sending", ...voice.capture, on: false, sent: true });
        const c = conversation;
        if (c?.voiceTurn !== voice) return;
        voice.committed = voice.text !== "";
        wakeVoice(c, voice);
    }
    // The user speaks, or speaks on, or this input is over.
    function resumeVoice(voice) {
        if (voice.pause !== null) clock.clear(voice.pause);
        voice.pause = null;
        voice.soon = false;
        if (voice.waits) dispatch({ type: "input-sending", ...voice.capture, on: false });
    }

    function closeVoice(c, voice) {
        if (voice.started || conversation !== c) return;
        voice.started = true;
        if (voice.waits) sentVoice(voice);
        if (c.live === null) wakeVoice(c, voice);
        else if (voice.committed) voiceUserCaption(c, voice);
    }

    function discardVoice(c) {
        const voice = c.voiceTurn;
        c.voiceTurn = null;
        if (voice === null) return;
        resumeVoice(voice);
        for (const { deliver } of voice.waiting.splice(0)) deliver(false);
    }

    function voiceTranscript(c, record) {
        c.liveOpen?.transcript({ ...record, rev: ++c.rev });
    }

    function voiceUserCaption(c, voice) {
        const record = { role: "user", item: voice.id, text: voice.text, stage: "final" };
        if (c.captionFlush === null) voiceTranscript(c, record);
        else void c.captionFlush.then(() => {
            if (conversation === c) voiceTranscript(c, record);
        });
    }

    function finishVoiceCaption(c, turn, account, report, played = false) {
        if (c.voiceCaption === null || c.voiceCaption !== turn) return;
        c.voiceCaption = null;
        voiceTranscript(c, { role: "assistant", item: "reply-" + turn.op, stage: "final", text: account?.text(report, { caption: true, played }) ?? "" });
    }

    function voiceFrame(c, sink, capture, confirmedOverlap) {
        const now = clock.now();
        if (sink.inputSegment !== undefined && confirmedOverlap && state().playback.kind === "playing")
            dispatch({ type: "interrupt", preserveInput: true });
        if (sink.inputSegment === undefined) {
            const previous = c.voiceTurn;
            const speaking = state().playback.kind === "playing";
            // A late timer cannot let new sound join words whose wait is over.
            if (previous !== null && previous.waits && previous.parts.length === 0 && now >= voiceEnd(previous)) sentVoice(previous);
            // However long the words are, more join them while they wait.
            if (previous === null || previous.started || speaking || !previous.waits && now - previous.first >= VOICE_GROWTH_MS) {
                if (previous !== null || speaking) {
                    if (previous?.committed) closeVoice(c, previous);
                    // A relayed answer can be playing without a
                    // preceding microphone turn. Preserve the new input.
                    dispatch({ type: "interrupt", preserveInput: true });
                    discardVoice(c);
                }
                // waits: no pause has sent the words. since: the first sound
                // after the last pause that did.
                c.voiceTurn = { first: now, last: now, since: now, unbroken: false, text: "", id: null, delegation: null, parts: [],
                    started: false, committed: false, waiting: [], waits: true, pause: null, soon: false, capture };
            }
            const voice = c.voiceTurn;
            if (!voice.waits && voice.parts.length === 0) {
                voice.since = now;
                voice.unbroken = false;
            }
            voice.capture = capture;
            resumeVoice(voice);
            sink.inputSegment = { voice, result: null, closed: false };
            voice.parts.push(sink.inputSegment);
        }
        const voice = sink.inputSegment.voice;
        voice.last = now;
        // Audio's own report starts again at each short gap, as a television
        // has them. Only a pause that sends the words ends this count.
        if (voice.unbroken || voice.started || now - voice.since < TurnEnd.UNBROKEN_MS) return;
        voice.unbroken = true;
        if (!voice.waits) {
            // Sound after the send has held the answer back as long.
            voice.waits = true;
            resumeVoice(voice);
        }
        dispatch({ type: "input-unbroken", ...voice.capture });
    }

    // A cloud voice's segment beside a screen task. It interrupts nothing and
    // names no request: only the pause after the words has them judged.
    function changeFrame(c, sink, task, held) {
        if (c.change === null || c.change.task.op !== task.op) {
            if (c.change?.timer) clock.clear(c.change.timer);
            c.change = { task, held, text: "", id: null, last: 0, parts: [], timer: null };
        }
        if (c.change.timer !== null) clock.clear(c.change.timer);
        c.change.timer = null;
        sink.inputSegment = { change: c.change, result: null, closed: false };
        c.change.parts.push(sink.inputSegment);
    }
    function takeChange(c, change) {
        if (conversation !== c || c.change !== change) return;
        while (change.parts.length !== 0 && change.parts[0].closed && change.parts[0].result !== null) {
            const { id, text } = change.parts.shift().result;
            if (text === "") continue;
            change.text += (change.text === "" ? "" : " ") + text;
            change.id = id;
        }
        if (change.parts.length !== 0 || change.timer !== null) return;
        change.timer = clock.set(() => {
            c.change = null;
            changed(c, change.task, change.text, change.held, change.id);
        }, Math.max(0, voiceEnd(change) - clock.now()));
    }

    function voiceEnded(c, sink, committed) {
        const segment = sink.inputSegment;
        sink.inputSegment = undefined;
        if (segment === undefined) return;
        segment.closed = true;
        if (!committed && segment.result === null) segment.result = { id: null, text: "" };
        if (segment.change !== undefined) { takeChange(c, segment.change); return; }
        takeVoiceResults(c, segment.voice);
    }

    function recognized(c, segment, id, text) {
        if (segment.change !== undefined) {
            segment.result ??= { id, text: text.trim() };
            takeChange(c, segment.change);
            return;
        }
        const voice = segment.voice;
        if (conversation !== c || voice !== c.voiceTurn || segment.result !== null) return;
        segment.result = { id, text: text.trim() };
        takeVoiceResults(c, voice);
    }

    function takeVoiceResults(c, voice) {
        if (conversation !== c || voice !== c.voiceTurn) return;
        const old = voice.text;
        while (voice.parts.length !== 0 && voice.parts[0].closed && voice.parts[0].result !== null) {
            const part = voice.parts.shift();
            const result = part.result;
            if (result.text === "") continue;
            if (voice.text.length + result.text.length + (voice.text === "" ? 0 : 1) > VOICE_TURN_CHARS) fail("live=turn-size");
            voice.id ??= result.id;
            voice.delegation = result.id;
            voice.text += (voice.text === "" ? "" : " ") + result.text;
        }
        if (voice.text !== old) {
            if (old !== "") dispatch({ type: "interrupt", preserveInput: true });
            voice.committed = false;
            voice.waits = !voice.started;
            c.live.select(voice.delegation);
            // A recognized segment can still grow. Hold the reset phrase
            // locally until the same pause that commits a normal request.
            voice.reset = session.newConversationWords(voice.text);
            if (!voice.reset) c.liveOpen.events.delegation({ id: voice.delegation, text: voice.text, continuing: true });
        }
        if (!voice.started) pauseVoice(voice);
        wakeVoice(c, voice);
    }

    function withdraw(identity) {
        dispatch({ type: "approval-input-failed", ...identity, reason: "speech=question" });
    }

    // A command reply only acknowledges queuing. The core's observed
    // recording or idle state must belong to this question at delivery.
    function observedDictation(identity, phase, ready) {
        request("dictation.state", [phase], session.COLLECTION_TIMEOUT_MS, result => {
            if (question?.identity.id !== identity.id) return;
            if (result.kind !== "answer" || result.answer !== "ok") withdraw(identity);
            else ready();
        });
    }

    function checkIdle() {
        const held = question;
        if (held === null || held.checking || held.identity.op === undefined || pendingStarts !== 0
                || state().capture.kind !== "closed" || state().approval.id !== held.identity.id) return;
        held.checking = true;
        observedDictation(held.identity, "idle", () => dispatch({ type: "question-ready", ...held.identity }));
    }

    function offer(c, issue, value, submit, current, ref) {
        const s = state();
        // REVISIT(D163): Native duplex voices ask their model for a response.
        // Require a dedicated TTS route and a separate recording.
        if (question !== null || c.live !== null || !c.plan.speech.dictation || s.voiceMute.kind !== "off"
                || session.relayRefusal(s, true) !== null) return false;
        const exact = Object.freeze({ ...value });
        const remaining = () => Date.parse(exact.expires_at) - clock.wallNow();
        const timeoutMs = remaining();
        const live = () => issue.current() && current() && remaining() > 0 && state().voiceMute.kind === "off";
        if (!(timeoutMs >= 60000) || !live()) return false;
        const id = crypto.randomUUID();
        const identity = { gen: c.gen, id, digest: exact.digest };
        question = { identity, submit, live, remaining, announced: false };
        question.item = Policy.questionSpeech(exact, { ...issue, ref }, () => question?.identity === identity && live());
        if (question.item === null) {
            question = null;
            return false;
        }
        dispatch({ type: "approval", ...identity, text: exact.text, timeoutMs, purpose: "question",
            physical: false, tool: "question", cancellable: false, grantable: false });
        const hold = state().approval;
        if (hold.id !== id) {
            question = null;
            return false;
        }
        identity.op = hold.op;
        checkIdle();
        return () => { if (question?.identity === identity) withdraw(identity); };
    }

    function answerQuestion(e, accepted) {
        const held = question;
        if (held === null || held.identity.gen !== e.gen || held.identity.op !== e.target) return;
        question = null;
        conversation?.answerUtterance?.abort();
        if (!accepted || e.id !== held.identity.id || !held.live()) return;
        const method = e.confirmed === "voice" ? "voice" : "physical";
        void held.submit(e.answer, method, held.live);
    }

    router?.answerContext?.({
        foreign(turn) {
            if (conversation?.gen !== turn.gen) return;
            conversation.foreign = true;
            // A late result affects the new brain only when its next
            // request actually includes that result.
            if (conversation.turn?.op === turn.op) conversation.toolHistory = true;
        },
        issue(turn) {
            const c = conversation;
            if (c === null || c.gen !== turn.gen || c.turn?.op !== turn.op || !c.turn.captured
                    || c.foreign || [...c.historyLabels].some(label => !["speech", "desktop", "home"].includes(label)))
                return undefined;
            const recipients = c.recipients;
            const { stops } = state();
            const issue = Object.freeze({ recipients, gen: c.gen,
                current: () => conversation?.recipients === recipients && state().stops === stops,
                offer: (...args) => offer(c, issue, ...args) });
            return issue;
        }
    });

    // Every brain's tool arrives at the router, including a native approval.
    function admitVoiceTool(identity, release) {
        const c = conversation;
        const turn = c?.turn;
        if (!turn || turn.gen !== identity.gen || turn.op !== identity.op || turn.voiceTurn === undefined || turn.voiceTurn.started) return false;
        // An old terminal program can still call its bridge while its
        // cancellation owns the transport. The queued turn hasn't sent yet.
        if (turn.phase === "queued") { release(false); return true; }
        voiceOutput(c, turn, release, false);
        return true;
    }

    async function respond(c, turn, request) {
        try {
            const answering = c.brainOwner.value;
            let reply = answering.send(request, c.grants);
            if (reply.release.needed.some(label => !c.decisions.has(label))) {
                // send() only prepares a request. Returning its unstarted stream
                // releases that slot without putting an unsent turn in history.
                await reply.events.return();
                await requestRelease(c, turn, reply.release.needed);
                if (turn.stopped || conversation !== c) return;
                reply = c.brainOwner.value.send(request, c.grants);
            }
            if (reply.release.needed.length !== 0) record(c, turn, reply.release.needed, "withhold");
            if (reply.release.withheld.length !== 0) record(c, turn, reply.release.withheld, "withhold");
            const labels = Policy.labels([...c.historyLabels, ...reply.release.labels]);
            for (const label of labels) turn.labels.add(label);
            for (const label of reply.release.labels) c.historyLabels.add(label);
            // History can carry an earlier turn's untrusted content.
            router.observe(turn, labels);
            const events = reply.events[Symbol.asyncIterator]();
            const text = Speakable.create(LANGUAGE, { tools: TOOL_NAMES });
            const calls = [];
            // The first next asks the adapter to execute its prepared turn;
            // it establishes neither child readiness nor provider acceptance.
            const begin = () => {
                log("jarvis: info brain=turn-requested gen=" + turn.gen + " op=" + turn.op);
                const pending = events.next();
                c.replaced = false;
                if (turn.continuation && !c.continued) {
                    voiceOutput(c, turn, allowed => {
                        if (!allowed) return;
                        c.continued = true;
                        dispatch({ type: "continued", gen: turn.gen, op: turn.op });
                    }, false);
                }
                return pending;
            };
            // A request with no released content refuses before it is sent.
            let step = await (reply.release.labels.length === 0 ? begin()
                : transfer(c, turn, Policy.item("", reply.release.labels), begin));
            for (; !step.done; step = await events.next()) {
                if (turn.stopped) return;
                const event = step.value;
                switch (event.kind) {
                case "text":
                    if (turn.showAnswer) break;
                    brainText?.write(turn, event.text);
                    if (turn.reply !== null)
                        turn.reply = turn.reply.length + event.text.length <= VOICE_TURN_CHARS
                            ? turn.reply + event.text : null;
                    const sentences = text.push(event.text);
                    if (sentences.length !== 0 && turn.voiceTurn !== undefined && !turn.voiceTurn.started
                            && !await awaitVoice(c, turn)) return;
                    if (sentences.length !== 0) turn.replyStarted = true;
                    for (const sentence of sentences) say(c, turn, sentence);
                    stated(c, turn, text);
                    break;
                case "tool-call": calls.push(event); break;
                case "done":
                    answered.add(answering);
                    // History holds the calls once done is read: an interrupt
                    // from here on must answer them.
                    if (event.reason === "tool-calls") {
                        c.toolHistory = true;
                        turn.calls = calls;
                        turn.phase = "routing";
                    }
                    const rest = turn.showAnswer ? [] : text.finish();
                    if (turn.voiceTurn !== undefined && !turn.voiceTurn.started && !await awaitVoice(c, turn)) return;
                    if (rest.length !== 0) turn.replyStarted = true;
                    for (const sentence of rest) say(c, turn, sentence);
                    stated(c, turn, text);
                    if (turn.stopped) return;
                    if (event.reason === "tool-calls") next(c, turn);
                    else {
                        // A harness or wire brain can finish without any words.
                        // Only a known final result can stand in for its reply.
                        if (!turn.speaking && !turn.replyStarted && turn.completion !== undefined) {
                            if (state().voiceMute.kind === "on") caption(c, turn, turn.completion);
                            else say(c, turn, turn.completion, ["desktop"], true);
                        }
                        clearProgress(turn);
                        turn.phase = "done";
                        c.turn = null;
                        turn.speech?.end();
                        concluded(c, turn);
                        remember(c, turn, turn.resendText);
                        turn.done("brain-done");
                    }
                    return;
                default: fail("brain-event");
                }
            }
            fail("brain-unfinished");
        } catch (error) {
            const reason = keyed(error);
            if (turn.stopped) return;
            if (turn.voiceTurn !== undefined && !turn.voiceTurn.started && !await awaitVoice(c, turn)) return;
            const cause = causeOf(reason);
            const ended = c.plan.brain;
            if (cause.accountWide) c.failedAccounts.add(ended.recipient.account);
            const terminal = cause.refused
                ? new Error("jarvis: " + reason + " provider=" + ended.provider.id + " position=" + ended.position) : error;
            let backup = nextBrain(c);
            if (cause.failover && !(cause.ended && turn.replyStarted) && backup !== -1) {
                const resend = !turn.routed && !turn.speaking && typeof turn.resendText === "string";
                let switched = await switchBrain(c, turn, backup);
                while (switched !== null && !turn.stopped && conversation === c) {
                    try {
                        if (!openBrain(c, turn.owner, turn.done)) return;
                    } catch (openError) {
                        backup = nextBrain(c);
                        if (backup === -1) {
                            failed(c, turn, cause.refused ? terminal : openError);
                            return;
                        }
                        switched = await switchBrain(c, turn, backup);
                        continue;
                    }
                    // The backup did not receive the failed brain's history.
                    turn.continuation = false;
                    turn.reply = "";
                    turn.labels.clear();
                    turn.labels.add("desktop");
                    const refusal = cause.refused ? session.accountRefusal(ended.label, ended.position, "AI model") : null;
                    const notice = refusal !== null
                        ? refusal.title + ". I am continuing with " + c.plan.brain.label + " backup " + c.plan.brain.position + ". " + refusal.action
                            + " It has not heard what we said before." + (resend ? "" : " Please say your request again.")
                        : failoverLine(switched.from, switched.to, resend, cause.notice);
                    say(c, turn, notice, ["desktop"]);
                    if (resend) {
                        turn.phase = "streaming";
                        // The new brain's history holds the resent turn.
                        c.turns++;
                        void respond(c, turn, { kind: "user", items: [
                            ...(localTime === null ? [] : [Policy.item(clockLine(localTime()), ["desktop"])]),
                            Policy.item(turn.resendText, ["speech"])] });
                    } else {
                        turn.phase = "done";
                        c.turn = null;
                        turn.speech?.end();
                        concluded(c, turn);
                        turn.done("brain-done");
                    }
                    return;
                }
                return;
            }
            failed(c, turn, terminal);
        }
    }

    // Route a reply's calls one at a time through the router; their results
    // return through outcome() and answer the reply in one tool-results turn.
    function next(c, turn) {
        if (turn.stopped) return;
        const call = turn.calls.find(value => !turn.answers.has(value.id));
        if (call === undefined) {
            const after = c.guidance.afterToolResult;
            const results = { kind: "tool-results", ...(after === null ? {} : { instructions: after }),
                results: turn.calls.map(value => ({ id: value.id, ...turn.answers.get(value.id) })) };
            if (turn.showAnswer) {
                // Keep the call answered in history without asking the model
                // to narrate the location a second time.
                c.brainOwner.value.record(results);
                remember(c, turn, turn.resendText);
                turn.phase = "done";
                c.turn = null;
                turn.speech?.end();
                concluded(c, turn);
                turn.done("brain-done");
                return;
            }
            turn.phase = "streaming";
            void respond(c, turn, results);
            return;
        }
        if (call.tool === "screen.show") clearProgress(turn);
        turn.routing = call;
        router.route(call, { gen: turn.gen, op: turn.op });
    }

    // A relay turn: one fixed task line, never a brain request. relay.ask is
    // the prompt the line asks, or null; relay.about is the prompt an answer
    // turn asks again; relay.line is TaskVoice's own line,
    // null for the engine's reply to an answer; relay.done is set once the
    // line was heard to its end or reported back.
    // A short command Tools.match names: one call the router judges, audits
    // and reads back inside the thinking turn Session opened, with no model
    // call. Jarvis says what became of it, and the brain's next request
    // carries an account of it, as a late result does. A call that did not
    // act (failed, or refused) hands the same words to the brain with that
    // account, so the brain can find another way.
    const FAST_LINES = { completed: "Done.", unknown: "I asked for it, but I could not confirm it." };
    function fastTurn(c, e, done, call, voice) {
        if (c.turn !== null) fail("brain-busy");
        const request = { kind: "tool-call", id: crypto.randomUUID(), tool: call.id, arguments: call.args, proposer: "matcher" };
        const turn = { gen: e.gen, op: e.op, done, labels: new Set(["desktop"]), speech: null, stopped: false, speaking: false,
            delegation: e.delegation, relay: null, phase: "fast", calls: [request], answers: new Map(),
            routing: request, caption: "", fast: { e } };
        if (voice !== null) turn.voiceTurn = voice;
        c.turn = turn;
        c.last = turn;
        router.route(request, { gen: turn.gen, op: turn.op }, { spoken: e.spoken === true });
    }
    function fastAccount(text, call, outcome, item) {
        return Policy.summary("[done without you] The user said " + JSON.stringify(text) + ". Jarvis ran " + call.tool + " "
            + JSON.stringify(call.arguments) + " with no model call, which ended " + outcome + ": " + item.content,
        [Policy.item(text, ["speech"]), item]);
    }
    function fastDone(c, turn, outcome, item, line) {
        c.toolHistory = true;
        const call = turn.routing;
        turn.routing = null;
        c.results.push(fastAccount(turn.fast.e.text, call, outcome, item));
        if (!Object.hasOwn(FAST_LINES, outcome)) {
            c.turn = null;
            c.unmatched = turn.op;
            brain.send(turn.fast.e, turn.done);
            return;
        }
        fixedLine(c, turn, outcome === "unknown" && line === "input-sent" ? "Okay." : FAST_LINES[outcome]);
    }
    // A brain's call whose result Jarvis states in fixed words as it
    // arrives, whatever the brain then says; any other result is the
    // brain's to state. A wire brain's call arrives at outcome, a harness
    // program's at bridged. Answers false when saying it failed the turn.
    // A row's key is the result's outcome, or the line its executor names.
    const CALL_LINES = { "screen.task": ScreenTask.READINESS_LINES, "screen.show": ScreenTask.READINESS_LINES,
        "fleet.request": { completed: "Let me check my main brain for that." },
        "fleet.forward": { completed: "Let me check my main brain for that.",
            "remember-delivered": "I sent that to Jarvis main to remember.",
            "remember-queued": "I'm holding that for Jarvis main and will send it." } };
    const HANDOFF_KEY = normalizedLine(CALL_LINES["fleet.request"].completed);
    const RETRY_KEY = normalizedLine(SCREEN_RETRY.message);
    const READINESS_KEYS = new Set(Object.values(ScreenTask.READINESS_LINES).map(normalizedLine));
    function callLine(c, turn, tool, value) {
        const result = value.results?.[0];
        if (result?.line === "screen-audit-write") {
            failed(c, turn, new Error("jarvis: engine=audit-write"));
            return false;
        }
        // A read can check the action's effect without replacing its result.
        if (value.effect !== "read") turn.completion = undefined;
        if (value.final && tool === "screen.task") {
            turn.completion = ScreenTask.completionLine(value.outcome, result.item.content);
        } else if (value.final && value.outcome === "completed"
                && ["files.write", "files.mkdir", "files.move", "files.delete"].includes(tool)) {
            turn.completion = FAST_LINES.completed;
        }
        if (turn.showAnswer) return true;
        // A refused action or failed audit can return a JSON envelope.
        // Only a released explanation or the executor's own fixed line
        // can stand as the whole answer.
        const show = tool === "screen.show" && value.final && value.outcome !== "cancelled"
            ? result.item.labels.includes("screen") ? result.item.content
                : ScreenTask.completionLine(value.outcome, result.item.content)
            : undefined;
        const text = value.kind === "safety-refusal" ? value.message : show ?? (
            result.line === SCREEN_RETRY.line ? SCREEN_RETRY.message
            : CALL_LINES[tool]?.[result.line ?? value.outcome]);
        if (text === undefined) return true;
        try {
            const speakable = Speakable.create(LANGUAGE);
            const sentences = [...speakable.push(text), ...speakable.finish()];
            if (show !== undefined) {
                turn.showAnswer = true;
                turn.replyStarted = true;
                for (const label of result.item.labels) c.historyLabels.add(label);
            }
            for (const sentence of sentences) say(c, turn, sentence, show !== undefined ? result.item.labels : ["desktop"], true);
            return true;
        } catch (error) {
            failed(c, turn, error);
            return false;
        }
    }
    // Jarvis's own words as the whole turn: spoken, captioned and done.
    function fixedLine(c, turn, text) {
        try {
            const line = Speakable.create(LANGUAGE);
            for (const sentence of [...line.push(text), ...line.finish()]) say(c, turn, sentence);
            if (turn.stopped) return;
            turn.phase = "done";
            c.turn = null;
            turn.speech?.end();
            concluded(c, turn);
            if (turn.fast !== undefined) remember(c, turn, turn.fast.e.text);
            turn.done("brain-done");
        } catch (error) { failed(c, turn, error); }
    }

    function relayTurn(c, e, done, relay) {
        if (c.turn !== null) fail("brain-busy");
        const turn = { gen: e.gen, op: e.op, done, labels: new Set(), speech: null, stopped: false, speaking: false,
            delegation: undefined, phase: "relay", calls: [], answers: new Map(), routing: null,
            caption: "", relay };
        c.turn = turn;
        c.last = turn;
        return turn;
    }

    // The line leaves through the brain's own path: the release gate,
    // Speakable, captions and playback. A line the gate keeps from the
    // conversation's recipients goes to TaskVoice instead. Speakable reads it
    // as text, not as a brain's reply: a prompt holds the command the user
    // is asked to allow, as JSON, and every word of it is theirs to hear.
    async function relayLine(c, turn, text, labels, line) {
        try {
            if (tasks === null) fail("tasks-port");
            const item = line ?? Policy.item(text, labels);
            const sentences = line === undefined ? undefined : Policy.answerSentences(item, c.recipients,
                () => conversation === c && c.last === turn && !turn.stopped && !turn.relay.done);
            if (sentences === null || sentences?.length === 0) {
                unheard(c, turn);
                turn.phase = "done";
                c.turn = null;
                turn.done("brain-done");
                return;
            }
            const first = sentences?.[0] ?? item;
            let judged = Policy.release(first, c.recipients, c.grants);
            if (judged.kind === "ask") {
                await requestRelease(c, turn, judged.needed);
                if (turn.stopped || conversation !== c) return;
                judged = Policy.release(first, c.recipients, c.grants);
            }
            if (judged.kind === "send") {
                if (turn.relay.answer && state().voiceMute.kind === "on") unheard(c, turn);
                else if (c.live !== null && turn.delegation === undefined) {
                    turn.delegation = c.live.beginRelay();
                    if (turn.delegation === null) unheard(c, turn);
                }
                for (const label of item.labels) turn.labels.add(label);
                const speakable = Speakable.create(LANGUAGE);
                if (!turn.relay.done)
                    if (sentences === undefined) {
                        for (const sentence of [...speakable.push(text), ...speakable.finish()]) say(c, turn, sentence);
                    } else {
                        for (const sentence of sentences) say(c, turn, sentence.content, sentence.labels, false, sentence);
                    }
                if (turn.stopped) return;
            } else {
                record(c, turn, judged.kind === "ask" ? judged.needed : judged.labels, "withhold");
                turn.relay.done = true;
                tasks.withheld(c.gen, text, turn.relay.ask ?? turn.relay.about ?? null);
            }
            turn.phase = "done";
            c.turn = null;
            turn.speech?.end();
            concluded(c, turn);
            turn.done("brain-done");
        } catch (error) { failed(c, turn, error); }
    }

    // A relay line that ended before it was heard to its end: a prompt is
    // asked again, TaskVoice's own line is notified. Each line reports once.
    function unheard(c, turn) {
        const relay = turn.relay;
        if (!relay || relay.done) return;
        relay.done = true;
        if (relay.ask !== null) tasks.interrupted(c.gen, relay.ask);
        else if (relay.line !== null) tasks.withheld(c.gen, relay.line, null);
    }

    // The prompt the conversation asked, while its hook still holds it.
    // Answered elsewhere, expired or withdrawn, it no longer takes words.
    function relayPrompt(c) {
        const prompt = tasks.held().find(item => item.task === c.relay.task && item.id === c.relay.prompt) ?? null;
        if (prompt === null) c.relay = null;
        return prompt;
    }

    // The user's words answer the held prompt through the daemon's port,
    // never the brain; Jarvis says what became of them. answer is null for
    // words that answer nothing, which ask the prompt once more.
    function answerTurn(c, e, done, prompt, answer) {
        const turn = relayTurn(c, e, done, { ask: null, line: null, done: false });
        let reply;
        try {
            reply = answer === null ? TaskVoice.retry(prompt)
                : TaskVoice.answered(prompt, tasks.answer(prompt.task, prompt.id, answer));
        } catch (error) { failed(c, turn, error); return; }
        if (answer === null) c.retried = c.relay;
        // A re-ask carries the prompt, so a withheld one is notified as that prompt's card.
        if (reply.labels.includes("agent")) turn.relay.about = c.relay;
        if (!reply.keep) c.relay = null;
        void relayLine(c, turn, reply.text, reply.labels);
    }

    // Only the brain's own reply has a heard prefix to report.
    function heard(c, turn, text) {
        // Before respond releases the request, a queued or release-held turn
        // has no contributing brain labels. Its local acknowledgement is not
        // a native reply to account for, and must not invent a history label.
        if (turn.voiceTurn?.started === false && !turn.voiceTurn.committed) return;
        if (c.live !== null && turn.relay || turn.fast !== undefined || turn.labels.size === 0) return;
        c.heard = { turn, labels: [...turn.labels], text };
    }
    // A duplex reply's heard account for an interruption, or null when the
    // interruption cuts nothing: the session answers another request, or the
    // turn ended and all its words played out.
    function cut(c, turn) {
        if (!c || c.live === null || !turn) return null;
        const account = c.live.heard(turn.delegation);
        return account === null || turn.phase === "done" && !account.pending ? null : account;
    }
    function heardItem(value) {
        return Policy.item(value.text === ""
            ? "[interrupted] The user heard none of your last reply."
            : "[interrupted] The user heard only this part of your last reply: \"" + value.text + "\"", value.labels);
    }
    // An interrupted call's real outcome reaches the next user turn, labelled
    // as its result is.
    function lateItem(call, outcome, item) {
        return Policy.summary("[late result] Your interrupted call " + call.tool + " ended " + outcome + ": "
            + item.content, [item]);
    }

    const brain = {
        send(e, done) {
            const c = current(e.gen);
            if (c.live !== null && c.last?.relay?.answer) unheard(c, c.last);
            // The words of a changed screen task: the voice now answers them.
            if (c.live !== null && e.changed === true) c.live.select(e.delegation);
            // A voice preview: one fixed sentence in the chosen voice, never
            // a brain request. As a relay line it leaves the brain no heard
            // prefix, and as a done one no task line to report back.
            if (e.preview === true) {
                const turn = relayTurn(c, e, done, { ask: null, line: null, done: true });
                turn.preview = true;
                turn.voice = offeredVoice(c.plan.speech, e.voice);
                turn.labels.add("desktop");
                fixedLine(c, turn, PREVIEW_LINE);
                return;
            }
            if (e.relay !== undefined) {
                const turn = relayTurn(c, e, done, { ask: e.relay.ask, line: e.relay.ask === null ? e.relay.text : null, done: false });
                turn.relay.answer = e.relay.answer === true;
                void relayLine(c, turn, e.relay.text, e.relay.labels, e.relay.item);
                return;
            }
            if (c.relay !== null && e.changed !== true && e.text.trim() !== "") {
                let prompt, answer = null;
                try {
                    prompt = relayPrompt(c);
                    if (prompt !== null) answer = TaskVoice.answerOf(prompt, e.text);
                } catch (error) {
                    failed(c, relayTurn(c, e, done, { ask: null, line: null, done: false }), error);
                    return;
                }
                // After one re-ask, words that again answer nothing are the
                // user's own turn; TaskVoice may ask the prompt later.
                if (prompt !== null && answer === null && c.retried === c.relay) {
                    tasks.released(c.gen, c.relay);
                    c.relay = null;
                } else if (prompt !== null) {
                    answerTurn(c, e, done, prompt, answer);
                    return;
                }
            }
            // A fast call that did not act hands its turn back here unmatched.
            const voice = e.draft ? c.collection.utterance.draft
                : c.voiceTurn?.delegation === e.delegation ? c.voiceTurn : null;
            const whole = !e.draft && c.unmatched !== e.op && (voice === null || voice.parts.length === 0);
            const call = !whole ? null : e.spoken === true ? spokenCommand(e.text) : Tools.match(e.text);
            if (call?.kind === "lookup" && request !== null && router.offer().some(tool => tool.id === "apps.launch")) {
                // Only the live thinking turn may use a late desktop listing.
                request("desktop.list", [], session.COLLECTION_TIMEOUT_MS, reply => {
                    if (conversation !== c || !session.live(state(), e, "turn", ["thinking"])) return;
                    const found = reply.kind === "answer" && reply.answer === "ok"
                        ? Tools.application(call.name, reply.data) : null;
                    if (found !== null && (voice === null || voice.parts.length === 0)) {
                        if (voice !== null) closeVoice(c, voice);
                        return fastTurn(c, e, done, found, voice);
                    }
                    c.unmatched = e.op;
                    brain.send(e, done);
                });
                return;
            }
            if (call !== null && call.kind !== "lookup") {
                if (voice !== null) closeVoice(c, voice);
                fastTurn(c, e, done, call, voice);
                return;
            }
            // A brain keeps the tools it started with, as every driver takes
            // them at start: a turn after the fleet route changed opens a new
            // brain, whose history starts again.
            if (c.brainOwner.value !== null && fleetRoute(router.offer()) !== c.fleet) freshBrain(c);
            // REVISIT(D121): Revisit this bound only when the owner changes
            // history semantics, preserving the attempted next turn.
            if (c.turns >= HISTORY_TURNS && e.text.trim() !== "") {
                const pending = voice?.started === false || c.replaced;
                freshBrain(c);
                dispatch({ type: "conversation-reset", gen: e.gen, op: e.op, reason: "turn-limit", text: e.text, pending });
            }
            if (c.brainOwner.value === null) {
                // The home text is read at each conversation's first turn, so
                // the user's last edit is the one a brain gets. A text that
                // outgrew its bound since the setup answer fails this turn.
                // A driver that refuses to create, as for a missing key,
                // fails the turn too; openBrain itself throws, for its
                // failover caller's next entry.
                let opened;
                try { opened = openBrain(c, e.owner, done); }
                catch (error) {
                    const reason = keyed(error);
                    faulted(c, done, reason, unrestarted(reason));
                    return;
                }
                if (!opened) return;
            } else if (c.owner !== e.owner) fail("brain-owner");
            if (c.turn !== null) fail("brain-busy");
            const turn = { gen: e.gen, op: e.op, done, labels: new Set(), speech: null, stopped: false, speaking: false, delegation: e.delegation,
                relay: null, captured: e.spoken === true,
                phase: "queued", calls: [], answers: new Map(), routing: null, caption: "", resendText: e.text, owner: e.owner,
                routed: false, released: false, replyStarted: false, reply: "", continuation: false, progressTimer: null, progressDue: false, step: null, lines: new Set(),
                lineStream: null, pendingLine: null, waitingLine: null, fixed: new Set() };
            if (voice !== null) turn.voiceTurn = voice;
            if (e.text.trim() === "") {
                done("brain-done");
                return;
            }
            c.turn = turn;
            c.last = turn;
            const acknowledgement = Speakable.acknowledgement(e.text);
            // A location question has its own card and one spoken answer.
            if (e.changed === true) line(c, turn, TASK_LINES.further, ["desktop"]);
            else if (!acknowledgement.startsWith("Showing") || !router.offer().some(tool => tool.id === "screen.show"))
                line(c, turn, acknowledgement, ["speech"]);
            progress(c, turn);
            // A replaced duplex delegation waits for the prior adapter's cancellation.
            void c.quiet.then(async () => {
                if (!turn.stopped && conversation === c) {
                    if (c.brainOwner.value === null) {
                        if (!openBrain(c, e.owner, done)) return;
                    }
                    if (c.historyLabels.size !== 0) {
                        const prior = Policy.item("", [...c.historyLabels]);
                        const release = Policy.release(prior, c.recipients, c.grants);
                        if (release.kind === "ask") await requestRelease(c, turn, release.needed);
                        if (turn.stopped || conversation !== c) return;
                        if (Policy.release(prior, c.recipients, c.grants).kind !== "send") fail("history-release");
                    }
                    const items = previousWords(c);
                    turn.continuation = items.length !== 0;
                    if (c.heard !== null) items.push(heardItem(c.heard));
                    c.heard = null;
                    if (c.results.length !== 0) c.toolHistory = true;
                    items.push(...c.results);
                    c.results = [];
                    if (localTime !== null) items.push(Policy.item(clockLine(localTime()), ["desktop"]));
                    items.push(c.replaced ? Policy.item(REPLACED + e.text, ["speech", "desktop"]) : Policy.item(e.text, ["speech"]));
                    c.turns++;
                    turn.phase = "streaming";
                    return respond(c, turn, { kind: "user", items });
                }
            }).catch(error => failed(c, turn, error));
        },
        cancel(e, done) {
            const c = conversation;
            if (c === null || c.gen !== e.gen) {
                (retired !== null && retired.gen === e.gen ? retired.closed : Promise.resolve()).then(() => done());
                return;
            }
            const turn = c.turn;
            if (turn === null || turn.op !== e.target) { done(); return; }
            c.turn = null;
            if (turn.voiceTurn?.started === false && !turn.voiceTurn.committed && turn.phase !== "queued") c.replaced = true;
            stop(turn);
            // A relay turn was never the brain's: it hears no prefix of it.
            if (c.live === null && turn.relay === null) heard(c, turn, "");
            unheard(c, turn);
            const routing = turn.phase === "routing";
            const action = state().action;
            const running = routing && action.kind === "running" && action.gen === turn.gen && action.brain === turn.op
                ? turn.routing : null;
            if (running !== null) c.late.set(running.id, { call: running, op: turn.op });
            // A fast call that already started reports its real outcome to
            // the brain's next request.
            if (turn.phase === "fast" && turn.routing !== null) c.late.set(turn.routing.id, { call: turn.routing, op: turn.op, fast: turn.fast });
            // A queued or relay turn owns no adapter request. Its prior cancellation
            // still blocks the next turn and this cancellation's acknowledgement.
            const cancelled = c.brainOwner.value;
            c.quiet = (turn.phase === "fast" || turn.phase === "queued" || turn.phase === "relay" || cancelled === null ? c.quiet : cancelled.cancel()).then(() => {
                // A running call's real outcome follows on a later turn,
                // whichever brain asks next: a fleet-route change may have
                // replaced this one since.
                // Every call in history gets an answer, so the next request is
                // valid; a brain closed since keeps no history.
                if (routing && cancelled !== null && c.brainOwner.value === cancelled) cancelled.record({ kind: "tool-results", results: turn.calls.map(call => {
                    if (turn.answers.has(call.id)) return { id: call.id, ...turn.answers.get(call.id) };
                    return router.interrupted(call, running === call ? "running" : "not-started");
                }) });
                done();
            });
        },
        routed(e) {
            const c = conversation;
            const turn = c?.turn;
            if (turn !== null && turn !== undefined && turn.gen === e.gen && turn.op === e.op) {
                turn.routed = true;
                c.toolHistory = true;
            }
        },
        close(e) {
            const c = conversation;
            if (c === null || c.gen !== e.gen || c.owner !== e.target) return;
            freshBrain(c);
        },
        reset() {
            clearWords();
        },
        outcome(value) {
            const c = conversation;
            if (c === null || c.gen !== value.gen || value.results.length !== 1) return;
            const { id, item, image } = value.results[0];
            const turn = c.turn;
            if (turn !== null && turn.op === value.op && turn.phase === "fast" && turn.routing?.id === id) {
                fastDone(c, turn, value.outcome, item, value.results[0].line);
                return;
            }
            if (turn !== null && turn.op === value.op && turn.phase === "routing" && turn.routing?.id === id) {
                // A result's image stays with its text for the tool-results turn.
                turn.answers.set(id, image === undefined ? { item } : { item, image });
                const tool = turn.routing?.tool;
                turn.routing = null;
                if (callLine(c, turn, tool, value)) next(c, turn);
                return;
            }
            const late = c.late.get(id);
            if (late === undefined || late.op !== value.op) return;
            c.late.delete(id);
            if (late.fast !== undefined) c.results.push(fastAccount(late.fast.e.text, late.call, value.outcome, item));
            else c.results.push(lateItem(late.call, value.outcome, item));
        },
        // The tool bridge and native approval gate answer the program. Jarvis
        // presents their fixed lines while the program's reply streams.
        bridged(value, tool) {
            const c = conversation;
            const turn = c?.turn;
            if (c === null || c.gen !== value.gen || turn === null || turn.op !== value.op || turn.phase !== "streaming") return;
            c.toolHistory = true;
            callLine(c, turn, tool, value);
        },
        retained(value, labels) {
            const c = conversation;
            if (c === null || c.gen !== value.gen || c.turn?.op !== value.op) return;
            c.toolHistory = true;
            for (const label of labels) {
                c.historyLabels.add(label);
                c.turn.labels.add(label);
            }
        }
    };

    // Audio's flush report carries the heard prefix of this turn's speech.
    // Natural completion drained every sentence, so it changes nothing.
    function playback(port) {
        return {
            start(e, done, failed) {
                const c = conversation;
                const turn = c?.last;
                return port.start(e, (...result) => {
                    // A prompt heard to its end holds the conversation's
                    // next words; a flushed one is asked again later.
                    if (turn?.relay && conversation === c && c.last === turn && turn.op === e.source && turn.phase === "done"
                            && (c.live === null || !turn.relay.answer)) {
                        if (turn.relay.answer && !turn.relay.done) tasks.spoken?.(c.gen, turn.relay.line);
                        turn.relay.done = true;
                        if (turn.relay.ask !== null) c.relay = turn.relay.ask;
                    }
                    if (conversation === c && c?.live) {
                        const account = turn?.voiceTurn === undefined ? null : c.live.heard(turn.delegation);
                        c.live.played(e.source);
                        if (turn?.voiceTurn !== undefined) finishVoiceCaption(c, turn, account, null, true);
                        if (turn?.relay?.answer && turn.phase === "done" && !turn.relay.done
                                && c.live.heard(turn.delegation)?.pending === false) {
                            tasks.spoken?.(c.gen, turn.relay.line);
                            turn.relay.done = true;
                        }
                    }
                    if (conversation === c && turn?.earlier && c.last === turn && session.live(state(), e, "playback", ["playing"])
                            && (c.live === null ? e.source === turn.op : c.live.heard(turn.delegation)?.pending === false)) {
                        turn.earlier.exchange.reply = turn.earlier.reply;
                        turn.earlier = null;
                    }
                    done(...result);
                }, failed);
            },
            flush(e, done) {
                // The report belongs to the turn being flushed. Cue-only
                // teardown must not mark its later reply as interrupted.
                const c = conversation?.gen === e.gen ? conversation : retired?.gen === e.gen ? retired.playback : null;
                const turn = c?.closingPlayback?.turn ?? c?.last;
                if (turn) turn.earlier = null;
                // While a line's stream exists Session's playback is that
                // line's, handed to Audio or not yet: the flush ends it. Its
                // report is the line's, so a reply held behind it was heard
                // not at all.
                const flushedLine = turn !== undefined && turn !== null && turn.lineStream !== null && turn.lineStream !== undefined;
                if (flushedLine) {
                    if (!turn.lineStream.handed) turn.lineStream.readable.destroy();
                    turn.lineStream = null;
                    turn.waitingLine = null;
                }
                const speaking = turn?.speaking === true;
                // A duplex reply's account is read here: the speech port's
                // flush follows this effect and drops it. Until Audio
                // reports, the reply at the speaker counts as unheard.
                const account = c?.closingPlayback?.account ?? cut(c, turn);
                if (account !== null) heard(c, turn, account.text(null));
                let captionClosed;
                if (c !== null && c !== undefined && c.voiceCaption === turn)
                    c.captionFlush = new Promise(resolve => { captionClosed = resolve; });
                return port.flush(e, report => {
                    if (account !== null && c.last === turn) heard(c, turn, account.text(report));
                    if (captionClosed !== undefined) {
                        finishVoiceCaption(c, turn, account, report);
                        c.captionFlush = null;
                        captionClosed();
                    }
                    const own = speaking && c.live === null && c.last === turn && (report === null || report.source === turn.op);
                    if (own && turn.relay === null) heard(c, turn, report === null || flushedLine ? "" : report.heardText);
                    else if (own) unheard(c, turn);
                    c?.closingPlayback?.release();
                    if (retired?.playback === c) retired.playback = null;
                    done(report);
                });
            }
        };
    }

    function judge(settings) {
        hearsHere = !Object.hasOwn(DUPLEX, settings.voiceProvider);
        plan = select(settings, accounts, directories, listed, modelOffers, refusedKey);
        // Session applies a settings change after this judgement, clearing
        // its restart allowance. A catalog refresh alone keeps the refusals.
        const current = state?.();
        if (plan.kind === "ready" && current?.failures?.length && retired !== null
                && !session.changedSettings(current.settings, settings) && eligibleEntry(retired.failedAccounts) < 0) {
            const cause = plan.modelLists.some(list => list.catalog) ? "brain=key-models-reading"
                : modelsHeld() ? "brain=key-models-unavailable" : "brain=account-unavailable";
            plan = { ...plan, ...unconfigured(cause), causes: [cause] };
        }
        // Another key, or none, ends the hold: the next key gets its own try.
        if (plan.speech?.cause !== "speech=live-key-refused") refusedKey = null;
        const held = heldByHome(plan, home());
        homeHeld = held.plan !== plan;
        plan = held.plan;
        readModels(plan.modelLists);
        cautions = held.cautions;
        if (plan.speech?.kind === "ready" && plan.speech.lifetime === "daemon") {
            // A completed setup publication can repair an initial
            // refusal. Ordinary hellos leave that runtime unloaded.
            const published = speechState.kind === "refused" && speechState.publication !== plan.speech.publication;
            if (speechState.kind === "new" || published) startSpeech(plan.speech);
            else reargue();
        }
        return configuration();
    }

    // Read the ElevenLabs account's voices for LIST, the plan's key, once a
    // configure names it: each hello reads them again, so a voice made on
    // ElevenLabs's site since shows up, and one read runs per key at a time.
    // The read is its own recipient set, ElevenLabs alone, whose one item is
    // an empty request, released and audited as any transfer. A failed read
    // offers no voices, and the settings stay as the user left them.
    function readVoices(list) {
        const identity = JSON.stringify(list.key.reference);
        if (voiceList.identity === identity && voiceList.net !== null) return;
        voiceList.net?.close();
        const recipients = Policy.recipients({ conversation: "voices-" + (++listReads), profile: policy().profile,
            cloudVision: "never", brain: list.recipient, speech: [{ kind: "local", provider: "voice-list", account: list.recipient.account }] });
        const same = voiceList.identity === identity;
        const read = { identity, voices: same ? voiceList.voices : null, known: same ? voiceList.known : null, net: Net.create(recipients) };
        voiceList = read;
        const identityOf = { gen: state().gen, op: listReads };
        const transfer = (item, start) => {
            if (Policy.release(item, recipients).kind !== "send") fail("release-" + item.labels.join("-"));
            const result = audit.before(releaseEvent({ recipients }, identityOf, item.labels, "send", "pending"), start);
            if (result.kind !== "started") fail("audit-write");
            return result.value;
        };
        void ElevenLabs.voices({ provider: list.provider, net: read.net, key: list.key, transfer, clock })
            .catch(error => {
                // A key reader's cause keeps its own prefix.
                const reason = keyed(error);
                log(/^jarvis-[a-z]+: /.test(reason) ? reason : "jarvis: " + reason);
                return [];
            })
            .then(voices => {
                read.net.close();
                if (closed || voiceList !== read) return;
                // A failed read keeps the ids an earlier read listed, so the
                // chosen voice still speaks.
                voiceList = { identity, voices, known: voices.length !== 0 ? new Set(voices.map(voice => voice.value)) : read.known, net: null };
                // configure's own caller ends the daemon on a judge's
                // throw; this answer comes later, so it hands its own over.
                try {
                    if (lastSettings !== null) configured(judge(lastSettings));
                } catch (error) { fatal(error); }
            });
    }

    function readModels(lists) {
        for (const { judge: account, id, catalog } of lists) {
            if (modelReads.has(id)) continue;
            const read = { stop: new AbortController(), answer: { kind: "none" } };
            if (catalog) read.revision = account.secrets.revision();
            modelReads.set(id, read);
            const promise = catalog ? account.readKeyModel(id, read.stop.signal, audit) : account.readOffers(id, read.stop.signal, audit);
            promise.then(answer => {
                if (closed || modelReads.get(id) !== read) return;
                read.answer = answer;
                if (catalog && answer.kind === "failed") log("jarvis: engine=key-models-unavailable cause=" + answer.cause);
                try { configured(judge(lastSettings)); } catch (error) { fatal(error); }
            }).catch(error => {
                if (closed || modelReads.get(id) !== read) return;
                fatal(error);
            });
        }
    }

    return Object.freeze({
        restart(reason) {
            const c = conversation;
            if (c === null) return unrestarted(reason);
            const restart = restartFor(c, pendingTurn(c), reason);
            freshBrain(c);
            return restart;
        },
        /** Select setup admission; healthy loading can accept bounded capture. */
        configure(settings) {
            const choices = [[settings.brain, settings.model ?? ""],
                ...(Array.isArray(settings.fallbacks) ? settings.fallbacks : []).map(row => [row?.brain, row?.model ?? ""])];
            const identity = JSON.stringify(choices);
            if (identity !== modelsFor || modelsHeld())
                cancelModels(new Set(choices.filter(([, model]) => model === "").map(([id]) => id)));
            modelsFor = identity;
            lastSettings = settings;
            const answer = judge(settings);
            if (plan.list !== null && plan.list !== undefined) readVoices(plan.list);
            return answer;
        },
        /**
         * Whether the last configure left the home folder holding the plan.
         * No hello follows an edit inside the folder, so the daemon judges
         * it again at the user's next request.
         */
        homeHeld: () => homeHeld,
        /**
         * Whether the ElevenLabs voice holds the plan with a failed read of
         * the account's voices. No hello follows the network's return, so
         * the daemon configures again at the user's next request, which
         * reads the list again.
         */
        voicesHeld: () => plan.speech?.kind === "unconfigured" && plan.speech.cause === "speech=elevenlabs-voice",
        // A failed catalog or a model no longer offered is read again
        // by the daemon's existing Talk judgement, after the server recovers.
        modelsHeld,
        checkReady: () => plan.speech?.check === true && daemonSpeech?.status().kind === "ready",
        /**
         * A local voice setup run started (RUNNING true) or ended. A start
         * takes Talk down with the cause speech=local-setting-up, so Session
         * ends a live conversation or check, then closes the sidecar, and
         * none starts until the end. It resolves once that sidecar has
         * exited, so its shared hold on local-setup.lock is gone; a second
         * start answers with the first. The end judges again, which starts
         * the sidecar on the publication the run left.
         */
        localSetup(running) {
            if (!running) {
                if (setup === null) return Promise.resolve();
                setup = null;
                speechState = { kind: "new" };
                rejudge();
                return Promise.resolve();
            }
            if (setup !== null) return setup.released;
            const owner = daemonSpeech;
            daemonSpeech = null;
            // Unloaded, a judge starts none; the run's end makes it new.
            speechState = { kind: "unloaded" };
            setup = { released: owner === null ? Promise.resolve() : owner.closed.then(() => undefined) };
            // checkReady reads no sidecar now, so the snapshot ends a check too.
            configured(configuration());
            owner?.close();
            return setup.released;
        },
        observe(s) {
            const active = conversation?.turn;
            if (active?.voiceTurn !== undefined && s.action.kind === "running"
                    && s.action.gen === active.gen && s.action.brain === active.op)
                closeVoice(conversation, active.voiceTurn);
            if (s.settings?.home !== configuredHome) {
                configuredHome = s.settings?.home;
                clearWords();
            }
            const last = conversation?.last;
            if (last?.display && s.voiceMute.kind === "on" && s.gen === last.gen && !last.stopped
                    && s.conversation.kind === "active" && s.fault.kind === "none"
                    && (conversation.turn === last || conversation.live?.heard(last.delegation)?.pending)
                    && !last.displayed) {
                display(last.gen, last.op, last.display);
                last.displayed = true;
            }
            if (last && s.voiceMute.kind === "off") last.displayed = false;
            if (s.voiceMute.kind === "on" && conversation?.last?.relay?.answer) unheard(conversation, conversation.last);
            if (conversation !== null && (s.gen !== conversation.gen || s.conversation.kind === "ended")) end();
            if (conversation?.collection !== null && conversation?.collection !== undefined
                    && !collecting(conversation, conversation.collection)) {
                conversation.collection.utterance?.abort();
                conversation.collection = null;
            }
            const conversationCue = s.playback.kind === "feedback" && ["start", "stop"].includes(s.playback.cue);
            if (cue !== null && (s.playback.kind !== "feedback" || cue.gen !== s.gen || cue.source !== s.playback.source)) {
                cue.readable.destroy();
                cue = null;
            }
            if (conversationCue && cue === null)
                cue = { gen: s.gen, source: s.playback.source, readable: Readable.from([earcon(s.playback.cue)],
                    { objectMode: true, highWaterMark: SPEECH_CHUNKS }) };
            if (question !== null && s.approval.id === question.identity.id) {
                const held = question;
                checkIdle();
                if (!held.live() || !held.announced && held.remaining() < 60000) withdraw(held.identity);
                else if (!held.announced && s.playback.kind === "feedback" && s.playback.source === s.approval.op) {
                    held.announced = true;
                    try {
                        transfer(conversation, held.identity, held.item, () => {
                            const stream = speech(conversation);
                            stream.queue(held.item);
                            stream.end();
                            cue = { gen: s.gen, source: s.playback.source, readable: stream.readable, spoken: true,
                                question: held.item.content };
                        });
                    } catch { withdraw(held.identity); }
                }
            }
            const held = conversation?.releasePending;
            if (held && !held.announced && active?.op === held.identity.op && s.approval.id === held.id && s.voiceMute.kind === "off"
                    && (conversation.live !== null || s.playback.source === s.approval.op)) {
                held.announced = true;
                try {
                    if (conversation.live !== null) {
                        if (active.relay && active.delegation === undefined) active.delegation = conversation.live.beginRelay();
                        conversation.live.commentary(active.delegation, WAITING_FOR_PERMISSION, { line: true });
                    } else {
                        transfer(conversation, active, WAITING_FOR_PERMISSION, () => {
                            const stream = speech(conversation);
                            stream.queue(WAITING_FOR_PERMISSION);
                            stream.end();
                            cue = { gen: s.gen, source: s.playback.source, readable: stream.readable, spoken: true };
                        });
                    }
                } catch (error) { failed(conversation, active, error); }
            }
            if (s.playback.kind === "feedback" && s.playback.cue === "line") {
                const c = current(s.gen);
                if (c.turn !== null && c.turn.op === s.playback.source && c.turn.lineStream === null) lineAdmitted(c, c.turn);
            }
            // A line has played once Session's playback is idle again or
            // plays the reply it held; the waiting line then asks for its own.
            // A flush is the flush port's to settle.
            const lined = conversation?.turn;
            if (lined && lined.lineStream && s.playback.kind !== "flushing"
                    && !(s.playback.kind === "feedback" && s.playback.cue === "line" && s.playback.source === lined.op)) {
                lined.lineStream = null;
                const waiting = lined.waitingLine;
                lined.waitingLine = null;
                if (waiting !== null && session.live(s, lined, "turn", ["thinking"])) line(conversation, lined, waiting.text, waiting.labels, waiting.beside);
            }
            if (s.playback.kind !== "idle") idleAt = null;
            else if (idleAt === null && clock !== undefined) idleAt = clock.now();
        },
        release: {
            async query(item, identity) {
                const c = conversation;
                if (c === null || c.gen !== identity.gen) return false;
                const decision = Policy.release(item, c.recipients, c.grants);
                if (decision.kind === "ask") await requestRelease(c, identity, decision.needed);
                return conversation === c && state().turn.kind === "thinking" && state().turn.op === identity.op
                    && Policy.release(item, c.recipients, c.grants).kind === "send";
            },
            confirmed: e => e.purpose === "question" ? answerQuestion(e, true) : decided(e, true),
            ended: e => e.purpose === "question" ? answerQuestion(e, false) : decided(e, false),
            refused(e) {
                if (e.purpose === "question" && question?.identity.op === e.target) {
                    withdraw(question.identity);
                    return;
                }
                const c = conversation;
                const pending = c?.releasePending;
                if (pending === undefined || pending === null || c.gen !== e.gen) return;
                const result = audit.record({ ...releaseEvent(c, pending.identity, pending.labels, "withhold", "cancelled"),
                    refusal: e.reason });
                if (result.kind !== "recorded") throw new Error("jarvis: audit=write cause=" + result.cause);
            },
            /** The current generation's search borrows no authority from a plan. */
            search() {
                const c = conversation;
                if (c === null) return null;
                const key = WebSearch.keyFor({ recipients: c.recipients, brain: c.plan.brain, speech: c.plan.speech });
                return { key, net: c.net, grants: () => c.grants,
                    release: item => Policy.release(item, c.recipients, c.grants),
                    transfer: (item, start) => transfer(c, c.turn, item, start) };
            },
            async prepare(value, recipients) {
                const c = conversation;
                if (c === null || c.recipients !== recipients || c.gen !== value.gen) return null;
                const item = value.results[0].item;
                const judgements = [Policy.release(item, recipients, c.grants)];
                const image = value.results[0].image;
                if (image !== undefined) judgements.push(Policy.release(image.item, recipients, c.grants));
                const needed = [...new Set(judgements.filter(judge => judge.kind === "ask").flatMap(judge => judge.needed))];
                if (needed.length !== 0) await requestRelease(c, value, needed);
                if (conversation !== c || state().turn.kind !== "thinking" || state().turn.op !== value.op) return null;
                return c.grants;
            }
        },
        /** Whether the conversation's brain, or the next one's, takes images. */
        images() {
            const current = conversation !== null ? conversation.plan : plan;
            return current.kind === "ready" && current.brain.provider.images;
        },
        // Session either starts a collection before Audio opens its sink
        // or admits the microphone for a held answer.
        captureSink(e) {
            if (e.mode === "check") return spotting(e);
            const c = current(e.gen);
            if (c.live !== null) {
                const sink = c.live.captureSink(e);
                if (sink !== null) {
                    const open = e.mode === "conversation";
                    if (open) router.turnAdmission(admitVoiceTool);
                    sink.speechFrame = (onset, confirmedOverlap) => {
                        if (conversation !== c) return;
                        const task = sink.inputSegment === undefined && onset ? changeable(c) : null;
                        if (task !== null) changeFrame(c, sink, task, !open);
                        if (sink.inputSegment?.change !== undefined) sink.inputSegment.change.last = clock.now();
                        // A held request is the adapter's own, with no segment.
                        else if (open && (sink.inputSegment !== undefined || onset && state().approval.kind !== "held"))
                            voiceFrame(c, sink, { gen: e.gen, op: e.op }, confirmedOverlap);
                    };
                    sink.speechEnd = committed => voiceEnded(c, sink, committed);
                }
                return sink;
            }
            if (e.mode === "conversation") router.turnAdmission(admitVoiceTool);
            const utterance = transcription(c, e);
            const collection = c.collection;
            if (collecting(c, collection) && collection.utterance === null) {
                utterance.collection = collection;
                collection.utterance = utterance;
                utterance.begin();
            } else {
                c.answerUtterance?.replace();
                c.answerUtterance = utterance;
                if (utterance.answers && !utterance.sink.question) utterance.begin();
            }
            return utterance.sink;
        },
        collect(e, done, failed) {
            const c = current(e.gen);
            c.answerUtterance?.replace();
            c.answerUtterance = null;
            c.collection = { op: e.op, done, failed, utterance: null };
        },
        // Audio's {readable, spoken}: conversation cues and a voice preview are
        // not Jarvis's spoken words, so voice mute leaves them audible.
        playbackSource(op) {
            if (cue?.source === op && cue.spoken) return { readable: cue.readable, spoken: true, question: cue.question };
            if (cue?.source === op) return { readable: cue.readable, spoken: false };
            if (conversation?.live !== null && conversation?.live !== undefined) return conversation.live.playbackSource(op);
            const turn = conversation?.last;
            if (!turn || turn.op !== op) return null;
            if (turn.lineStream && !turn.lineStream.handed) {
                turn.lineStream.handed = true;
                return { readable: turn.lineStream.readable, spoken: true };
            }
            if (turn.speech === null || turn.speech.handed) return null;
            turn.speech.handed = true;
            return { readable: turn.speech.readable, spoken: turn.preview !== true };
        },
        playback, brain,
        // Session's engine word chooses its capture and speech paths.
        engine() {
            if (plan.kind === "ready" && duplexOf(plan.speech.id) !== null) return "duplex";
            return plan.speech?.kind === "ready" && plan.speech.dictation === true ? "dictation" : "chained";
        },
        // The selected voice provider's offers for the Voice setting; none
        // while no speech row is ready.
        voices() { return plan.speech?.kind === "ready" ? plan.speech.voices : []; },
        answering() {
            const current = conversation !== null ? conversation.plan.brain : plan.kind === "ready" ? plan.brain : null;
            return current === null ? "" : brainLabel(current);
        },
        speech: {
            open(e, events) {
                const c = current(e.gen);
                // A failover reopens the session for the conversation, which
                // speaks no preview a second time.
                const { preview, ...reopen } = e;
                const own = { ...events, renewal: () => renewal(c.gen),
                    recognized: (part, id, text) => recognized(c, part, id, text),
                    replacing: () => {
                        if (state().conversation.kind !== "interrupted"
                                && (c.turn !== null || cut(c, c.last) !== null))
                            dispatch({ type: "interrupt", preserveInput: true });
                    },
                    transcript: record => {
                        if (record.role === "assistant" && c.last?.voiceTurn !== undefined) {
                            if (record.stage === "final") return;
                            c.voiceCaption = c.last;
                            record = { ...record, item: "reply-" + c.last.op };
                        }
                        voiceTranscript(c, record);
                    }, segmentDiscarded: part => {
                        // A lost continuation invalidates the speculative
                        // answer even if the recorder already reported words.
                        if (part.change !== undefined) {
                            part.closed = true;
                            recognized(c, part, null, "");
                            return;
                        }
                        if (part.voice !== c.voiceTurn || part.result !== null) return;
                        dispatch({ type: "interrupt", preserveInput: true });
                        discardVoice(c);
                        dispatch({ type: "input-sending", ...part.voice.capture, on: false, sent: true });
                    }, inputEnded: result => {
                    // inputEnded is one aggregate per capture, not each native segment.
                    log("jarvis: info input-aggregate=" + (result.empty ? "empty" : "text") + " gen=" + e.gen + " capture=" + result.capture);
                    events.inputEnded(result);
                }, failed: reason => {
                    if (c.stream?.op === e.op) closeStream(c, reason);
                    if (c.last?.relay?.answer) unheard(c, c.last);
                    // The adapter has released its account, but Session still
                    // owns queued words and playback after the brain finishes.
                    const restart = restartFor(c, pendingTurn(c), reason);
                    freshBrain(c);
                    events.failed(reason, restart);
                    // A refused key holds Talk with its cause until the key changes.
                    if (reason === "live=key-refused" && !closed) {
                        refusedKey = keyIdentity(c.plan.speech.key);
                        rejudge();
                    }
                }, interrupted: value => {
                    const turn = c.last;
                    if (conversation === c && turn?.delegation === value.id) {
                        if (turn.relay?.answer) unheard(c, turn);
                        else heard(c, turn, value.text);
                    }
                } };
                c.liveOpen = { e: reopen, events: own, transcript: events.transcript };
                c.live.port.open(e, own);
            },
            close(e) {
                if (conversation?.liveOpen?.e?.op === e.target) conversation.liveOpen = null;
                conversation?.live?.port.close(e);
            },
            flush(e) {
                const c = conversation;
                if (c === null || c.live === null) return;
                if (!e.preserveInput) discardVoice(c);
                if (c.last) c.last.earlier = null;
                // With no reply at the speaker no playback flush read the
                // account: the words this interruption drops went unheard.
                const account = c.heard?.turn === c.last ? null : cut(c, c.last);
                if (c.last?.relay?.answer) unheard(c, c.last);
                if (c.last?.display) {
                    if (c.last.displayed) display(c.last.gen, c.last.op, { first: 0, text: "" });
                    c.last.display = null;
                }
                c.live.port.flush(e);
                if (c.captionFlush === null) finishVoiceCaption(c, c.last, account, null);
                if (account !== null) heard(c, c.last, account.text(null));
            },
            release() {
                conversation?.live?.port.release();
                abandon();
            }
        },
        close() {
            end();
            abandon();
            clearWords();
            cue?.readable.destroy();
            cue = null;
            closed = true;
            cancelModels();
            voiceList.net?.close();
            daemonSpeech?.close();
            brainText?.close();
        }
    });
}

module.exports = { clockLine, create, failoverCause, restartOf, releaseQuestion };
