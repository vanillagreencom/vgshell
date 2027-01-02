.pragma library
.import qs.Commons 1.0 as Commons
.import "SetupGate.js" as Gate
.import "Session.js" as Session

var FORWARD_WAIT_TEXT = "Waits for your main computer";

// The Tailscale service offers Connect only while it has read an installed,
// stopped client. Other readings and a disabled plugin have no live target.
function tailscaleConnectTarget(shell) {
    if (shell === null) return null;
    return shell.handoff.targets.find(target => target.key === "handoff:vgs.tailscale/connect"
        && target.kind === "action" && target.available) ?? null;
}

// One state classification for the widget from the service and Session.
// view() draws status and the existing recovery link. The console owns
// its own information and does not read the bar tooltip.
// Unsupported values refuse instead of manufacturing a ready state.
// `chip` is the Badge tone of the console header's status chip, which
// names the state by its `title`.

var LOOKS = {
    "off": { icon: "vgs-letter-j", tone: "neutral", stateDot: "warning", chip: "warning", title: "Not set up" },
    "loading": { icon: "vgs-letter-j", tone: "info", stateDot: "info", chip: "info", title: "Starting" },
    "ready": { icon: "vgs-letter-j", tone: "calm", stateDot: "", chip: "info", title: "Ready" },
    "listening": { icon: "vgs-letter-j", tone: "accent", stateDot: "success", chip: "accent", title: "Listening" },
    "working": { icon: "vgs-letter-j", tone: "info", stateDot: "info", chip: "info", title: "Working" },
    "speaking": { icon: "vgs-letter-j", tone: "accent", stateDot: "success", chip: "success", title: "Speaking" },
    "muted": { icon: "vgs-letter-j", tone: "neutral", stateDot: "warning", chip: "warning", title: "Microphone muted" },
    "problem": { icon: "vgs-letter-j", tone: "danger", stateDot: "danger", chip: "danger", title: "Problem" }
};
// Session's gate-down reasons (Session.js validate).
var GATE_TEXT = {
    "starting": { title: "Jarvis is starting", action: "Wait for Jarvis to start." },
    "unconfigured": { title: "Jarvis is not set up", action: "Open [Jarvis settings](page:vgs.jarvis/Settings/Attention)." },
    "node": { title: "Jarvis needs a newer Node", action: "Install it in the settings of Jarvis." },
    "lock-unknown": { title: "Jarvis is starting" },
    "locked": { title: "Jarvis is off while the screen is locked", action: "Unlock the screen to use Jarvis." }
};
// The orb's phases and names, and the J's ink and badge for each. The
// console groups several phases under one status (LOOKS). Hearing splits
// listening by the microphone level, without changing capture admission.
var STATES = {
    idle: { name: "Ready", tone: "calm", dot: "", form: "full" },
    listening: { name: "Listening", tone: "neutral", dot: "success", form: "full" },
    hearing: { name: "Listening", tone: "neutral", dot: "success", form: "full", drive: "capture" },
    sending: { name: "About to send", tone: "info", dot: "success", form: "full" },
    thinking: { name: "Thinking", tone: "info", dot: "", form: "full", band: "fast" },
    acting: { name: "Working", title: "Running a task", tone: "info", dot: "info", form: "arc", motion: "turning" },
    confirming: { name: "Waiting for you", title: "Waiting for confirmation", tone: "calm", dot: "warning", form: "full", motion: "beating" },
    speaking: { name: "Speaking", tone: "success", dot: "", form: "full", drive: "playback" },
    muting: { name: "Microphone muted", tone: "neutral", dot: "warning", form: "line" },
    error: { name: "Problem", tone: "danger", dot: "danger", form: "full" },
    down: { name: "Stopping", tone: "neutral", dot: "", form: "full" },
    offline: { name: "Offline", tone: "neutral", dot: "danger", form: "ring" },
    waiting: { name: FORWARD_WAIT_TEXT, tone: "info", dot: "info", form: "ring", band: "slow" },
    starting: { name: "Starting", tone: "info", dot: "", form: "full" },
    locked: { name: "Screen locked", tone: "danger", dim: true, dot: "", form: "full" },
    unconfigured: { name: "Not set up", tone: "warning", dim: true, dot: "", form: "full" }
};
// The required steps the service publishes (SetupGate.readiness), in
// the engine's order, and what the bar says while one is still to do.
var SETUP_TEXT = [
    ["setupVoice", { title: "Jarvis has no voice yet", action: "Set it up under [Voice](page:vgs.jarvis/Settings/setupVoice)." }],
    ["setupModel", { title: "Jarvis has no AI yet", action: "Set the [AI account](page:vgs.jarvis/Settings/brain)." }]
];
// The Voice step's state while the cloud voice has no key, or refused the
// one it has (SetupGate.voiceStep), and what the bar says then.
var VOICE_KEY_TEXT = { title: "Jarvis has no key for its voice", action: "Add one in [API key](page:vgs.jarvis/Settings/voiceAccount)." };
var KEY_REFUSED_ACTION = "Add a new key in [API key](page:vgs.jarvis/Settings/voiceAccount).";
var KEY_REFUSED_STEP = "Add a new voice key in [API key](page:vgs.jarvis/Settings/voiceAccount).";
// What the bar says of a refused key, naming the company of VOICE, the
// chosen cloud voice (AccountProviders.cloudVoice); null once the user has
// left the cloud voice whose refusal still stands.
function keyRefusedText(voice) {
    return { title: (voice === null ? "The voice service" : voice.company) + " refused your key", action: KEY_REFUSED_ACTION, step: KEY_REFUSED_STEP };
}
// A Session fault's kind of failure, by its origin and keyed reason: the first
// pattern that matches wins. Examples are the producers' own reasons:
// Session's thinking-timeout and device-lost, the engine's keyed brain and
// speech causes (ChainedEngine keyed: brain=stream-error, net=timeout,
// speech=local-ready-timeout), the home folder causes of a conversation's
// first turn (home=link, guidance=home-skills-too-large; a home text over
// its budget is no fault) and Audio's capture and
// playback failures (audio-start: ..., device-probe: ..., playback-busy).
// A model its app refused carries the model's name (ClaudeCode:
// brain=harness-model-refused model=claude-fable-5-1), and a lost device
// what was missing and what Audio's read held (device-lost target=...).
var MODEL_REFUSED = /^brain=harness-model-refused model=(.*)$/;
function modelFallbackNotice(choice, field) {
    return { title: "Another AI model answered", tone: "info", icon: "vgs-letter-j",
        message: "The AI app refused " + choice.saved + ". Jarvis answered with " + (choice.used || "the app's default model")
            + ". Your choice is kept. [Choose another model](page:vgs.jarvis/Settings/" + (field || "model") + ")." };
}
var FAULT_KINDS = [
    [/^thinking-timeout$/, "slow"],
    [/^device-lost /, "device"],
    [/^(home=|guidance=home-)/, "home"],
    [MODEL_REFUSED, "model"],
    [/^(brain|net)=/, "brain"],
    [/^speech=local-ready-timeout$/, "localVoice"],
    [/^speech=dictation-busy$/, "dictationBusy"],
    // The core's recording ended at voxtype's length limit before the stop,
    // and the sidecar captioned no words (ChainedEngine transcription).
    [/^speech=dictation-idle$/, "dictationEnded"],
    // Dictation hears the system default microphone, and there is none.
    [/^speech=dictation-audio-unavailable$/, "defaultDevice"],
    // Dictation itself is not running: Voice's page shows why.
    [/^speech=dictation-daemon-/, "dictation"],
    [/^speech=dictation-/, "dictationFailed"],
    // The ElevenLabs voice fails a reply's playback with its own keyed cause
    // (ElevenLabs.js), which Audio carries behind its source prefix.
    [/^(?:playback-source: jarvis: )?speech=elevenlabs-/, "elevenlabs"],
    [/^speech=/, "voice"],
    [/^capture-indicator-timeout$/, "indicator"],
    [/^(audio-start|device-probe|capture|playback)/, "audio"]
];
// A stopped fault names its user action. Automatic recovery is reported
// separately through Session's restart notice.
var ASK_AGAIN = "Talk to Jarvis again. See [Jarvis settings](page:vgs.jarvis/Settings).";
var FAULT_TEXT = {
    "slow": { title: "The AI model took too long to answer", action: ASK_AGAIN },
    "device": { title: "The microphone or speaker is gone", action: "Connect it again, or choose another under [Audio in Settings > Jarvis](page:vgs.jarvis/Settings).", step: "Reconnect your microphone or speaker in [Settings](page:vgs.jarvis/Settings)." },
    // The local voice hears the system default microphone, as dictation does.
    "defaultDevice": { title: "The microphone or speaker is gone", action: "Connect it again, or choose another default microphone in [System > Sound](page:vgs.sound).", step: "Reconnect your microphone or choose one in [Sound](page:vgs.sound)." },
    "home": { title: "Jarvis cannot use the home folder", action: "See what to change under [Home folder](page:vgs.jarvis/Settings/setupHome).", step: "Fix it under [Home folder](page:vgs.jarvis/Settings/setupHome)." },
    "brain": { title: "The AI model did not answer", action: ASK_AGAIN },
    "account": { title: "The AI account refused the request", action: "Check your [AI model account](page:vgs.jarvis/Settings/brain).", step: "Check your AI account in [AI model](page:vgs.jarvis/Settings/brain)." },
    "setup": { title: "The AI model is not set up correctly", action: "Check [AI model settings](page:vgs.jarvis/Settings/brain).", step: "Set up the AI model in [AI model](page:vgs.jarvis/Settings/brain)." },
    "voiceConnection": { title: "The voice service could not finish the request", action: "Talk to Jarvis again, or check [Jarvis settings](page:vgs.jarvis/Settings).", step: "" },
    "voiceAccount": { title: "The voice account refused the request", action: "Check your key under [API key](page:vgs.jarvis/Settings/voiceAccount).", step: "Check your voice key in [API key](page:vgs.jarvis/Settings/voiceAccount)." },
    "voiceSetup": { title: "The voice service is not set up correctly", action: "Check [Voice settings](page:vgs.jarvis/Settings/voice).", step: "Set up the voice in [Voice](page:vgs.jarvis/Settings/voice)." },
    "voiceNetwork": { title: "Jarvis Voice lost its connection", action: "Check your network, then talk to Jarvis again. See [Jarvis settings](page:vgs.jarvis/Settings).", step: "Check your network, then talk to Jarvis again." },
    "voiceInput": { title: "Jarvis Voice could not send your speech", action: "Talk to Jarvis again. See [Jarvis settings](page:vgs.jarvis/Settings).", step: "" },
    "voiceReply": { title: "The voice reply stopped too early", action: "Talk to Jarvis again. See [Jarvis settings](page:vgs.jarvis/Settings).", step: "" },
    "model": { title: "The AI app cannot use the model", action: "Choose another model under [AI model in Settings > Jarvis](page:vgs.jarvis/Settings).", step: "Choose another model in [AI model](page:vgs.jarvis/Settings/model)." },
    "localVoice": { title: "Local voice did not get ready in time", action: "See [Voice](page:vgs.jarvis/Settings/setupVoice).", step: "Finish local voice under [Voice](page:vgs.jarvis/Settings/setupVoice)." },
    "voice": { title: "Local voice stopped working", action: ASK_AGAIN },
    "elevenlabs": { title: "ElevenLabs did not speak the reply", action: ASK_AGAIN },
    "dictationBusy": { title: "Voice is recording", action: "Talk to Jarvis again when Voice stops recording." },
    "dictation": { title: "Dictation is not running", action: "See what to fix under [Dictation](page:vgs.voice/Settings/setup), then talk again.", step: "Start it under [Dictation](page:vgs.voice/Settings/setup)." },
    "dictationEnded": { title: "Jarvis did not hear your words", action: "The recording reached its length limit first. Talk to Jarvis again." },
    "dictationFailed": { title: "Dictation did not return your words", action: "Talk to Jarvis again." },
    "audio": { title: "The microphone or speaker stopped working", action: ASK_AGAIN },
    // A cloud voice refused the key at its handshake; the next key clears it.
    "keyRefused": { title: "The voice service refused your key", action: KEY_REFUSED_ACTION, step: KEY_REFUSED_STEP },
    "other": { title: "Jarvis stopped after a problem", action: ASK_AGAIN },
    "indicator": { title: "Jarvis could not open the microphone", action: "Try again.", step: "Try again." }
};
// What went wrong, in plain words, for each cause category the engine
// names (Session.FAULT_CATEGORIES): the title of the restart line, the
// restart notice and a fault row in the console's Problems list.
var FAULT_WORDS = {
    "connection": "Jarvis lost the connection",
    "reply-cut": "The reply stopped too early",
    "service": "The service had an error",
    "app-stopped": "The AI app stopped",
    "account": "The account refused the request",
    "model": "Jarvis cannot use the AI model",
    "setup": "Jarvis is not set up correctly",
    "other": FAULT_TEXT.other.title,
    "voice": "The voice service stopped working",
    "audio": "The microphone or speaker stopped working",
    "slow": "The AI model took too long to answer",
    "dictation": "Dictation did not record"
};
// The restart notice's one action, which opens the console's Problems list.
var PROBLEMS_ACTION = "problems";
var NEW_CONVERSATION_ACTION = "new-conversation";
var AUDIO_TEXT = { title: "Jarvis cannot read the microphones and speakers", action: "Check [Audio in Settings > Jarvis](page:vgs.jarvis/Settings)." };
var DAEMON_TEXT = { title: "Jarvis stopped after a problem", action: "See [Jarvis settings](page:vgs.jarvis/Settings)." };
// The tones Service.qml publishes for `daemon` and for `audio`.
var DAEMON_TONES = ["info", "warning", "danger"];
var AUDIO_TONES = ["info", "ok", "danger"];

function refuse(key, value) {
    throw new Error("jarvis widget: " + key + "=" + JSON.stringify(value) + " unexpected");
}

function hasOwn(object, key) {
    return Object.prototype.hasOwnProperty.call(object, key);
}

// A `daemon` or `audio` report, or null before the service published one.
function report(name, value, tones) {
    if (value === undefined) return null;
    if (value === null || typeof value !== "object" || typeof value.text !== "string"
            || tones.indexOf(value.tone) === -1)
        refuse(name, value);
    if (value.lines !== undefined && (!Array.isArray(value.lines) || value.lines.some(function (line) { return typeof line !== "string"; })))
        refuse(name, value);
    if (value.hint !== undefined && typeof value.hint !== "string") refuse(name, value);
    return value;
}

// KEYS, shell.shortcut.keys or null, as people read each key a tooltip
// names; TEXT is ShortcutLabels.shortcutText, from the callers' qs.Ui import.
// A name absent from the map is no key in effect: the nested smoke
// (jarvis-bubble row, 2026-10-10) read an empty map while the plugin is
// enabled or disabled, before the registry holds its binds.
function spelledKeys(keys, text) {
    var out = {};
    var names = ["talk", "voice-mute", "stop", "close", "confirm", "deny", "console"];
    for (var i = 0; i < names.length; i++) {
        var key = keys === null ? null : keys[names[i]];
        out[names[i]] = key === null || key === undefined ? null : text(key).text;
    }
    return out;
}

// Whether CAPTURE, Session's capture region, holds the microphone.
function microphoneOpen(capture) {
    switch (capture === null || typeof capture !== "object" ? undefined : capture.kind) {
    case "closed": return false;
    case "opening": case "open": case "closing": return true;
    default: refuse("capture", capture);
    }
}

// The service's current system input reading. Absence is the initial
// unpublished observation; an unbound or missing node stays unknown.
function microphoneMuted(value) {
    if (value === undefined) return null;
    if (value !== null && value.kind === "unavailable") return null;
    if (value === null || value.kind !== "ready" || typeof value.muted !== "boolean") refuse("microphoneMute", value);
    return value.muted;
}

// The overlay's line for SOUND, Session's sound region: what the open
// microphone sends that keeps Jarvis from hearing a turn, and where to
// change it. "" while the sound gives no such reading.
function inputLine(sound, usesSystemMic) {
    switch (sound === null || typeof sound !== "object" ? undefined : sound.kind) {
    case "none": return "";
    case "silent":
        return "Jarvis hears no sound from " + sound.device + ". [Microphone]("
            + (usesSystemMic ? "page:vgs.sound" : "page:vgs.jarvis/Settings/microphone") + ")";
    case "unbroken": return "Jarvis cannot tell when you stop speaking. Press Send, or turn on [Hold to talk](page:vgs.jarvis/Settings/holdToTalk).";
    default: refuse("sound", sound);
    }
}

// Whether GATE, Session's gate region, is down.
function gateDown(gate) {
    switch (gate === null || typeof gate !== "object" ? undefined : gate.kind) {
    case "up": return false;
    case "down":
        if (!hasOwn(GATE_TEXT, gate.reason)) refuse("gate", gate);
        return true;
    default: refuse("gate", gate);
    }
}

// A refused key keeps its specific action. Other speech failures use the
// engine's category for account/setup actions. Other net= reasons still
// belong to the brain when the speech port did not fail.
function faultKind(fault) {
    if (fault === null || typeof fault !== "object" || ["error", "voice-connection"].indexOf(fault.kind) === -1
            || typeof fault.reason !== "string" || Session.FAULT_CATEGORIES.indexOf(fault.category) === -1) refuse("fault", fault);
    if (fault.reason === "live=key-refused") return "keyRefused";
    if (fault.kind === "voice-connection") {
        if (fault.category === "account") return "voiceAccount";
        if (fault.category === "setup") return "voiceSetup";
        if (/^live=disconnected code=|^net=socket-not-open$/.test(fault.reason)) return "voiceNetwork";
        if (/^live=(input-overflow|send-backlog)$/.test(fault.reason)) return "voiceInput";
        if (/^live=response status=incomplete(?: |$)/.test(fault.reason)) return "voiceReply";
        return "voiceConnection";
    }
    if (/^(brain|net)=|^jarvis-keys: /.test(fault.reason)
            && ["account", "setup"].indexOf(fault.category) !== -1) return fault.category;
    for (var i = 0; i < FAULT_KINDS.length; i++)
        if (FAULT_KINDS[i][0].test(fault.reason)) return FAULT_KINDS[i][1];
    return "other";
}

// What FAULT, a Session fault that is not none, says: { title, action }.
// ENGINE is Session's engine word: a dictation engine hears the default
// microphone, not the Microphone setting. VOICE (keyRefusedText) names
// the company of a refused key.
function faultText(fault, engine, voice) {
    var kind = faultKind(fault);
    // A start can be refused after the last hello. Use the same cause and
    // recovery link the Voice step shows for the new setup reading.
    if (Object.prototype.hasOwnProperty.call(Gate.DICTATION_REPAIRS, fault.reason)) {
        var repair = Gate.DICTATION_REPAIRS[fault.reason];
        return { title: repair.text, action: repair.hint };
    }
    var held = /^brain=harness-account-refused provider=claude position=(\d+)$/.exec(fault.reason);
    if (kind === "account" && held !== null)
        return Session.accountRefusal("Claude Code", Number(held[1]), "[AI model](page:vgs.jarvis/Settings/brain)");
    if (kind === "brain" && fault.category === "model" && fault.reason === "brain=not-found status=404")
        return { title: "The model is unavailable for this request",
            action: "Choose another model under [AI model](page:vgs.jarvis/Settings/model) in Jarvis settings.",
            step: "Choose another model in [AI model](page:vgs.jarvis/Settings/model)." };
    if (kind === "keyRefused") return keyRefusedText(voice);
    if (kind === "elevenlabs" && fault.category === "account") return { title: FAULT_TEXT.elevenlabs.title,
        action: "Check your key and credits under [API key](page:vgs.jarvis/Settings/voiceAccount).",
        step: "Check your ElevenLabs key and credits in [API key](page:vgs.jarvis/Settings/voiceAccount)." };
    if (kind === "elevenlabs" && fault.category === "setup") return { title: FAULT_TEXT.elevenlabs.title,
        action: "Check the voice and key in [Voice settings](page:vgs.jarvis/Settings/voice).",
        step: "Check the ElevenLabs voice in [Voice](page:vgs.jarvis/Settings/voice)." };
    if (kind === "device" && engine === "dictation") kind = "defaultDevice";
    if (kind === "model") return { title: FAULT_TEXT.model.title + " " + MODEL_REFUSED.exec(fault.reason)[1], action: FAULT_TEXT.model.action,
        step: FAULT_TEXT.model.step };
    return FAULT_TEXT[kind];
}

// Publish the approval labels together. QML may settle separate bindings in
// either order when a hold clears; this record is null or complete strings.
function approvalPrompt(hold) {
    if (hold === null) return null;
    var lines = hold.text.split("\n");
    // A file request and a note's replacement draw their first two lines
    // whole and the rest, a text of any length, in a region that scrolls. A
    // file request of one line, as an application's launcher, names no
    // path: its question is the whole request.
    var filePrompt = hold.purpose === "action" && lines.length > 1
        && (hold.tool === "apps.open" || hold.tool.startsWith("files.") || hold.tool === "harness.files" || hold.tool === "memory.replace");
    // A note's second line is no path that repeats its name.
    return { filePrompt: filePrompt, nameShort: filePrompt && hold.tool !== "memory.replace", question: filePrompt ? lines[0] : hold.text,
        path: filePrompt && lines.length > 1 ? lines[1] : "",
        payload: filePrompt ? lines.slice(2).join("\n") : "", detail: filePrompt && lines.length > 2 };
}

// The width a wrapped text of the orb's card takes so no line of it ends
// with one word alone: the narrowest whole pixel at most WIDTH at which
// no paragraph of TEXT takes more lines than at WIDTH, so the words move
// down until the lines carry even lengths. WIDTH itself where no
// paragraph's last line holds one word, where the text takes more than
// MAXROWS lines (an elided text; 0 for no limit), or where a word is
// wider than WIDTH, which the label breaks within. ROWS(words, width) is
// the label's break into rows, qs.Ui's LineBreak.rows, and MEASURE(text)
// a line's drawn width; paragraphs part at line feeds, words at spaces.
function balancedWidth(text, width, maxRows, rows, measure) {
    if (!(width > 0) || text === "") return width;
    var paragraphs = text.split("\n").map(function (line) { return line.split(" "); });
    var counts = [];
    var total = 0;
    var lone = false;
    var widest = 0;
    for (var i = 0; i < paragraphs.length; i++) {
        var laid = rows(paragraphs[i], width);
        counts.push(laid.length);
        total += laid.length;
        var last = laid[laid.length - 1];
        if (laid.length > 1 && last.to - last.from === 1) lone = true;
        for (var j = 0; j < paragraphs[i].length; j++) widest = Math.max(widest, measure(paragraphs[i][j]));
    }
    if (!lone || (maxRows > 0 && total > maxRows) || widest > width) return width;
    var fits = function (at) {
        for (var k = 0; k < paragraphs.length; k++) if (rows(paragraphs[k], at).length > counts[k]) return false;
        return true;
    };
    // No line is narrower than its widest word.
    var low = Math.ceil(widest) - 1;
    var high = Math.floor(width);
    if (low >= high || !fits(high)) return width;
    while (high - low > 1) {
        var middle = Math.floor((low + high) / 2);
        if (fits(middle)) high = middle;
        else low = middle;
    }
    return high;
}

// The user's words as the card shows them past MAXROWS lines: their last
// lines, each starting at a word, led by an ellipsis where the earlier
// words give way, since while he speaks he checks his newest words. TEXT
// whole while it fits MAXROWS rows at WIDTH, or with no width yet. ROWS is
// the label's break into rows, qs.Ui's LineBreak.rows.
var ELLIPSIS = "\u2026";
function tailText(text, width, maxRows, rows) {
    if (!(width > 0) || text === "") return text;
    var words = text.split(" ");
    if (rows(words, width).length <= maxRows) return text;
    var fits = function (from) { return rows([ELLIPSIS].concat(words.slice(from)), width).length <= maxRows; };
    // The fewest words that give way: dropping more leaves fewer rows.
    var low = 0;
    var high = words.length - 1;
    while (high - low > 1) {
        var middle = Math.floor((low + high) / 2);
        if (fits(middle)) high = middle;
        else low = middle;
    }
    return ELLIPSIS + " " + words.slice(high).join(" ");
}

// Whether required step STEP offers its action: true for the voice step,
// the name of the one that applies for the AI model step, whose manifest
// entry declares named actions (SetupGate.readiness).
function offered(step) {
    return step.action === true || typeof step.action === "string";
}

// The Voice step's state while local voice did not get ready in time
// (SetupGate.TIMED_OUT): set up, so its hint, not Set it up, is the action.
function timedOut(step) {
    return step.text === "Timed out";
}

// Whether the daemon refuses the home folder the user chose: the step
// SetupGate publishes only then, the first in the engine's order, which
// offers no action and says what to change.
function homeRefused(values) {
    var home = values.setupHome;
    return !!home && home.tone === "warning" && typeof home.hint === "string" && home.hint !== "";
}

// What the bar says of a refused home folder: its step's own words.
function homeText(values) {
    return { title: values.setupHome.text, action: values.setupHome.hint };
}

// What the bar says while the gate is down unconfigured: the first
// required step VALUES still holds to do, as SetupGate offers its action.
// A refused key reads as a problem before this (stateView).
function unconfiguredText(values) {
    var voice = values.setupVoice;
    if (voice && voice.tone === "warning" && voice.action === "key") return VOICE_KEY_TEXT;
    if (voice && voice.text === Gate.UPDATE_FAILED)
        return { statusTitle: voice.text, action: SETUP_TEXT[0][1].action + " " + voice.hint };
    for (var i = 0; i < SETUP_TEXT.length; i++) {
        var step = values[SETUP_TEXT[i][0]];
        if (step && step.tone === "warning" && step.action === "signIn" && step.hint)
            return { statusTitle: "AI account signed out", action: step.hint };
        if (step && step.tone === "warning" && offered(step) && step.hint && timedOut(step))
            return { title: SETUP_TEXT[i][1].title, action: step.hint };
        // A step's chip word is no title: the bar names what Jarvis needs.
        if (step && step.tone === "warning" && !offered(step) && step.hint)
            return { title: step.text === Gate.TO_DO ? SETUP_TEXT[i][1].title : step.text, action: step.hint };
        if (step !== undefined && step !== null && offered(step)) return SETUP_TEXT[i][1];
    }
    return GATE_TEXT.unconfigured;
}

function setupChecking(values) {
    var checking = false;
    for (var i = 0; i < SETUP_TEXT.length; i++) {
        var step = values[SETUP_TEXT[i][0]];
        if (!step || offered(step) || (step.tone !== "info" && step.tone !== "ok")) return false;
        if (step.tone === "info") checking = true;
    }
    return checking;
}

function voiceLoading(values) {
    var voice = values.setupVoice;
    var model = values.setupModel;
    return !!voice && voice.tone === "info" && !offered(voice)
        && !!model && model.tone === "ok" && !offered(model);
}

var STOP = { label: "Stop Jarvis", icon: "square", intent: "stop" };
// In Stop's place while sound without a pause holds the words back.
var SEND = { label: "Send", icon: "arrow-up", intent: "send" };
var CLOSE = { label: "Close Jarvis", icon: "x", intent: "close" };
var MORE = { label: "More", icon: "ellipsis", intent: "more" };

function presentationEntries(state) {
    var hidden = state !== null && state.visibility.kind === "hidden";
    var hideBlock = Session.hideRefusal(state);
    return [{ label: hidden ? "Show Jarvis" : "Hide Jarvis", icon: hidden ? "eye" : "eye-off", intent: hidden ? "show" : "hide",
        disabledReason: hidden ? "" : hideBlock === "indicator"
            ? "Show the Jarvis icon in the bar of this display first"
            : hideBlock === "not-ready" ? "Wait for Jarvis to start" : "" }];
}

function muteEntries(micMuted, voiceMuted) {
    return [
        { label: voiceMuted ? "Unmute Jarvis's voice" : "Mute Jarvis's voice", icon: voiceMuted ? "volume-x" : "volume-2", intent: "voice-mute" },
        { label: micMuted === true ? "Unmute microphone" : "Mute microphone", icon: micMuted === true ? "mic-off" : "mic", intent: "microphone-mute",
            disabledReason: micMuted === null ? "Connect a microphone or choose one in Sound" : "" }
    ];
}

function menuEntries(micMuted, voiceMuted, state, skydive) {
    var entries = muteEntries(micMuted, voiceMuted);
    if (Session.canStop(state)) {
        if (skydive) entries.unshift({ label: "Stop Skydive", icon: STOP.icon, intent: STOP.intent, skydive: skydive });
        else entries.push(STOP);
    }
    if (Session.canClose(state)) entries.push(CLOSE);
    entries.push({ label: "New conversation", icon: "message-circle-plus", intent: "new-conversation" });
    return entries.concat(presentationEntries(state),
        [{ label: "Keyboard shortcuts", icon: "keyboard", page: "vgs.jarvis", tab: "Settings/Keys" }]);
}

// The bar can hold this entry past the task's end. Stop is a general intent,
// so a different action must never inherit an earlier task's click.
function menuIntent(entry, state, skydive) {
    if (entry.skydive && (!skydive || !Session.live(state, entry.skydive, "action", ["running"]) || !Session.canStop(state)))
        return "";
    return entry.intent;
}

function faultWords(category) {
    if (!hasOwn(FAULT_WORDS, category)) refuse("category", category);
    return FAULT_WORDS[category];
}

// What the bar and the bubble say while Session's restart region
// holds a restart that has not met a user turn yet: { title, action }, or
// null. LISTENING is whether the conversation opened again.
function restartLine(restart, listening) {
    if (restart === null || typeof restart !== "object") refuse("restart", restart);
    if (restart.kind === "none" || restart.kind === "spent") return null;
    if (restart.kind !== "restarted") refuse("restart", restart);
    return { title: faultWords(restart.category),
        action: listening ? "VGS restarted Jarvis. Say your request again." : "VGS restarted Jarvis. Talk to Jarvis to ask again." };
}

// The one notice of a restart of CATEGORY (Service.qml): a restart starts a
// new conversation, which keeps nothing said before it (D121). LISTENING is
// whether the conversation opened again. Its action opens the Problems list.
// It is transient: an action holds one of the shell's shared notify-send
// runs until the server closes the notification, which the notifications
// plugin does for a transient one when its card times out and keeps for
// History otherwise (NotificationLogic.heldAfterLeave). The action works
// while the card shows; the Problems list stays in the console after.
function restartNotice(category, listening) {
    return { title: "VGS restarted Jarvis", tone: "warning", icon: "vgs-letter-j", transient: true,
        message: faultWords(category) + ". "
            + (listening ? "This is a new conversation, so say your request again." : "Your next request starts a new conversation."),
        actions: [{ id: PROBLEMS_ACTION, label: "Show problems" }] };
}

// The call Session closed at its limit for sound without a pause.
function callClosedNotice() {
    return { title: "Jarvis closed the call", tone: "info", icon: "vgs-letter-j",
        message: "The sound never paused long enough, so your request was not sent." };
}

function continuedNotice() {
    return { title: "Jarvis used what you said in an earlier call", tone: "info", icon: "vgs-letter-j", transient: true,
        message: "Say “New conversation” to start fresh.",
        actions: [{ id: NEW_CONVERSATION_ACTION, label: "New conversation" }] };
}

function conversationResetNotice(reason) {
    if (["requested", "turn-limit"].indexOf(reason) === -1) refuse("conversation-reset", reason);
    return { title: "New conversation", tone: "info", icon: "message-circle-plus",
        message: reason === "turn-limit"
            ? "The conversation became too long, so Jarvis started a new one. It still answers your last message. You can still read the earlier messages in History."
            : "You can still read the earlier messages in History." };
}

function look(state, title, action) {
    var style = LOOKS[state];
    var recovery = [];
    if ((state === "problem" || state === "off") && typeof action === "string") {
        var parsed = Commons.PageReference.references(action);
        // Some faults only offer waiting or an automatic retry. Keep that
        // action, with the existing Settings route as its one recovery link.
        if (parsed.links.length === 0)
            parsed = Commons.PageReference.references(action + " Open [Settings > Jarvis](page:vgs.jarvis/Settings).");
        var first = parsed.links[0];
        recovery.push(parsed.text.slice(0, first.start) + first.reference + parsed.text.slice(first.end));
    }
    return { state: state, icon: style.icon, tone: style.tone, stateDot: style.stateDot,
        tooltip: "Jarvis: " + (title === undefined ? style.title : title), tooltipDetails: recovery };
}

function textLook(state, text) {
    var result = look(state, text.statusTitle, text.action);
    if (text.statusTitle !== undefined) result.statusTitle = text.statusTitle;
    return result;
}
function reportLook(state, value) { return look(state, undefined, value.hint === undefined ? DAEMON_TEXT.action : value.hint); }

// One status reading for the bar. Key hints and the console's model and
// voice information belong to their own views.
// How many tasks wait on the owner, as the bar's badge and the console's
// Owner Tasks both say it. The service counts them apart from the list, so
// a list with no room for its rows leaves the count whole.
function openTasks(values) {
    var counts = values.ownerAskCounts;
    return counts === undefined || counts === null ? 0 : counts.open;
}

function view(values, voice) {
    var out = stateView(values, voice);
    var detail = values.detail;
    var action = detail?.state.action;
    var task = values.screenTask;
    // ScreenTask publishes working for both tools. Only screen.task takes input.
    out.skydive = task?.phase === "working" && action?.kind === "running" && action.tool === "screen.task"
        ? { gen: action.gen, op: action.op } : null;
    out.meter = meter(out.state, detail?.state, values.level, out.skydive);
    if (out.state === "listening" && ["listening", "hearing", "sending"].indexOf(out.meter.key) === -1)
        out.tooltip = "Jarvis: " + (out.meter.title || out.meter.name) + ", listening";
    else if (["waiting", "offline", "sending"].indexOf(out.meter.key) !== -1)
        out.tooltip = "Jarvis: " + out.meter.name;
    // A restart's line follows the state's look, which a problem or a
    // closed gate replaces.
    if (detail !== undefined && detail !== null && out.state !== "problem" && out.state !== "off") {
        var restarted = restartLine(detail.state.restart, detail.state.conversation.kind !== "ended");
        if (restarted !== null) out.tooltipDetails = out.tooltipDetails.concat([restarted.title + ". " + restarted.action]);
    }
    if (detail !== undefined && detail !== null && detail.state.visibility.kind === "hidden") {
        out.icon = "vgs-letter-j-hidden";
        out.tooltip += " (hidden)";
    }
    if (out.skydive !== null) {
        out.icon = "mouse-pointer";
        out.tooltip = "Skydive is using your mouse and keyboard";
        out.tooltipDetails.unshift(Commons.PageReference.plain(task.name));
    }
    return out;
}

function stateView(values, voice) {
    var daemon = report("daemon", values.daemon, DAEMON_TONES);
    var audio = report("audio", values.audio, AUDIO_TONES);
    var detail = values.detail === undefined ? null : values.detail;
    if (detail !== null && (typeof detail !== "object" || typeof detail.phase !== "string"
            || detail.state === null || typeof detail.state !== "object")) refuse("detail", detail);
    var state = detail === null ? null : detail.state;
    var micMuted = microphoneMuted(values.microphoneMute) === true;
    if (state !== null && microphoneOpen(state.capture)) return look(micMuted ? "muted" : "listening");
    // Demand draws the badge before admission; otherwise a hidden startup
    // waits for a badge that itself waits for the microphone.
    if (state !== null && Session.captureWanted(state)) return look(micMuted ? "muted" : "listening");
    if (daemon !== null && (daemon.tone === "danger" || daemon.tone === "warning" && daemon.hint !== undefined)) return reportLook("problem", daemon);
    if (detail !== null && detail.phase === "error") return textLook("problem", faultText(state.fault, state.engine.kind, voice));
    if (audio !== null && audio.tone === "danger") return textLook("problem", AUDIO_TEXT);
    if (state === null) return textLook("loading", GATE_TEXT.starting);
    var down = gateDown(state.gate);
    if (down && state.gate.reason === "starting") return textLook("loading", GATE_TEXT.starting);
    if (micMuted) return look("muted");
    if ((!down || state.gate.reason === "unconfigured") && values.setupVoice?.text === Gate.UPDATING_VOICE.text)
        return textLook("loading", { statusTitle: Gate.UPDATING_VOICE.text });
    if (down && state.gate.reason === "unconfigured" && homeRefused(values)) return textLook("off", homeText(values));
    if (down && state.gate.reason === "unconfigured" && setupChecking(values)) return look("loading", "Checking setup");
    if ((!down || state.gate.reason === "unconfigured") && voiceLoading(values)) return look("loading",
        values.setupVoice && values.setupVoice.text === Gate.SETTING_UP.text ? "Setting up" : "Loading");
    if (down && state.gate.reason === "unconfigured" && values.setupVoice && values.setupVoice.text === Gate.KEY_REFUSED) return textLook("problem", keyRefusedText(voice));
    if (down) {
        if (state.gate.reason === "unconfigured") return textLook("off", unconfiguredText(values));
        if (state.gate.reason === "node") return textLook("off", GATE_TEXT.node);
        return look("off", state.gate.reason === "locked" ? "Screen locked" : "Checking screen lock");
    }
    switch (detail.phase) {
    case "thinking": case "confirming": case "acting": return look("working", STATES[detail.phase].title || STATES[detail.phase].name);
    case "speaking": return look("speaking");
    case "idle": return look("ready");
    default: refuse("phase", detail.phase);
    }
}

// Whether conversation row ROW is the answer {gen, at} a reply card names.
function isAnswer(row, answer) {
    return answer !== null && row.role === "assistant" && row.gen === answer.gen && row.at === answer.at;
}

// Whether Jarvis has finished the turn in STATE: its turn no longer thinks
// and its words are no longer spoken. A running tool and a held request run
// inside the thinking turn, whose phase reads acting or confirming, and keep
// its caption open, so its words are not the whole answer yet.
function turnSettled(state) {
    return state.turn.kind !== "thinking" && state.turn.kind !== "cancelling" && Session.phaseOf(state) !== "speaking";
}

// Bind a caption on receipt, before the next Session snapshot can start
// another turn in the same generation. Chained replies and relays carry
// no origin. Native replies carry the speech owner and the brain operation
// (ChainedEngine.voiceTranscript, Session.nativeOrigin).
function replyCaptionOf(message, state) {
    var turn = state.turn;
    var owner = null;
    if (message.role === "assistant" && turn.kind === "thinking"
            && (message.origin === null || message.origin === state.speech.op + ":reply-" + turn.op))
        owner = turn.op;
    return { gen: message.gen, role: message.role, text: message.text, turn: owner };
}

// What Jarvis's reply card under the bar J shows (Service.qml), or null:
// the card's whole decision, which the card only draws. While the orb is
// hidden, since the orb's own card shows Jarvis's words while it shows and
// each text shows once: a fault in its plain words (`fault`,
// {title, action}), or the newest row of conversation SESSION when it is
// Jarvis's, following CAPTION, the transcript status, until the turn
// settles (`follow`), or as the answer otherwise.
// `key` names one card, so a new answer replaces it; `answer` is the row
// the console opens at, null for a fault; `settled` is whether the turn has
// finished, when the card's hold may start. VOICE is the cloud voice the
// fault words name (AccountProviders.cloudVoice).
function replyCard(log, state, session, caption, voice) {
    if (state === null || !Array.isArray(log)) return null;
    if (state.visibility.kind !== "hidden") return null;
    var muted = state.voiceMute.kind === "on";
    var phase = Session.phaseOf(state);
    if (phase === "error") {
        var words = faultText(state.fault, state.engine.kind, voice);
        return { key: "fault:" + state.gen + ":" + state.fault.reason, answer: null, mode: "fault",
            fault: { title: words.title, action: words.action }, settled: true };
    }
    var rows = log.filter(function (row) { return row.session === session; });
    var last = rows.length === 0 ? null : rows[rows.length - 1];
    if (last === null || last.role !== "assistant") return null;
    if (state.approval.kind === "held" && last.gen === state.approval.gen
            && last.text.trim() === state.approval.text.replace(/\s+/g, " ").trim()) return null;
    // Session publishes the next turn before its user transcript. Let the
    // old answer close with its existing body, without starting Words again.
    if (state.turn.kind === "thinking" && caption?.role === "assistant" && caption.turn !== state.turn.op)
        return null;
    var settled = turnSettled(state);
    var speaking = !muted && phase === "speaking";
    // A pause can leave the same caption open while the brain works. Keep
    // Words alive through that gap so the next sentence extends its reveal.
    if (phase !== "speaking") speaking = !muted && state.turn.kind === "thinking";
    speaking = speaking && caption !== null && caption.role === "assistant" && caption.gen === last.gen;
    return { key: last.gen + ":" + last.at, answer: { gen: last.gen, at: last.at }, mode: speaking ? "follow" : "answer",
        fault: null, settled: settled };
}

// The orb's state in words: the name a pointer resting on the orb and a
// screen reader read, and the card's line at motion scale 0, when the orb
// stands still. FAULT is a fault's or a restart's { title, action }, or
// null; MICMUTED whether the system microphone is muted.
function orbState(state, micMuted) {
    if (state.forwardWait.kind === "waiting") return "waiting";
    if (micMuted) return "muting";
    if (state.turn.kind === "cancelling") return "down";
    var phase = Session.phaseOf(state);
    return phase === "error" && faultKind(state.fault) === "voiceNetwork" ? "offline" : phase;
}

function orbName(state, fault, micMuted) {
    if (state === null) return "";
    if (fault !== null) return fault.title;
    return STATES[orbState(state, micMuted)].name;
}

var CAPTURE_NOISE_FLOOR = 0.001;
var NORMAL_VOICE_FLOOR = 0.01;

// A capture request needs the same steady green dot before admission and
// while the microphone is open. The J still shows the work in progress.
function meter(status, state, levels, skydive) {
    // Raw RMS includes the room. Start at zero there and join the orb's
    // unaltered input at the bottom of the normal voice range.
    var capture = Number.isFinite(levels?.capture) ? levels.capture : 0;
    if (capture < NORMAL_VOICE_FLOOR)
        capture = NORMAL_VOICE_FLOOR * Math.max(0, capture - CAPTURE_NOISE_FLOOR) / (NORMAL_VOICE_FLOOR - CAPTURE_NOISE_FLOOR);
    var key;
    if (skydive) key = "acting";
    else switch (status) {
    case "loading": key = "starting"; break;
    case "off":
        key = state.gate.reason === "locked" ? "locked" : state.gate.reason === "lock-unknown" ? "down" : "unconfigured";
        break;
    case "problem": key = state?.fault.kind === "voice-connection" && faultKind(state.fault) === "voiceNetwork" ? "offline" : "error"; break;
    case "muted": key = "muting"; break;
    case "listening":
        key = orbState(state, false);
        if (key === "idle" || key === "listening") key = capture > 0 ? "hearing" : "listening";
        break;
    default: key = orbState(state, false);
    }
    var style = STATES[key];
    var level = style.drive === "capture" ? capture : levels?.[style.drive];
    var result = Object.assign({ key: key, motion: "none", level: Number.isFinite(level) ? Math.min(1, Math.max(0, level)) : 0 }, style);
    if (status === "listening") {
        result.dot = "success";
        result.form = "full";
        result.motion = "none";
    }
    return result;
}

// A fault's step for the user, one line that names the thing and what to
// do, with its one link: a fault's own `step`, "" where a retry repairs
// it. A fault a retry or a restart repairs (ASK_AGAIN, a restart's line)
// is the orb's red look alone, its words in the orb's name and in the
// console. A fault with no `step`, as Session's account refusal, gives its
// action where that names a page to act on.
function faultStep(fault) {
    if (fault === null) return "";
    if (typeof fault.step === "string") return fault.step;
    return fault.action !== ASK_AGAIN && Commons.PageReference.references(fault.action).links.length > 0 ? fault.action : "";
}

// The orb's card (Bubble.qml): one tagged value, the card's whole choice
// of content, which the bubble only draws and paces. The orb shows the
// state, so the card shows only what the orb cannot. `kind` is "none",
// "hold", "fault", "screen" or "state"; `status` its one line nearest the
// orb, a screen task's name or the orb's name (orbName): at motion scale
// 0, and while a pointer rests on the orb with no other box open;
// `mark` the receiver of a shared screen ("OpenAI"), "" for none; `body`
// what stands farther from the orb, { kind, text }, its kind "none",
// "question", "action", "input", "answer" or "heard"; `key` the turn the
// card belongs to, "" for none; `settled` whether that turn has ended
// (turnSettled). INPUT holds what the bubble reads and times itself:
//   state       Session's state, or null
//   held        whether a held request is drawn (the bubble's hold)
//   fault       { title, action } of a fault or a restart, or null
//   inputLine   inputLine()'s words, "" for none
//   screenTask  Service.screenTask: null or { name, phase, sharedWith }
//   heard       the user's words of this turn, until the answer starts
//   answer      Jarvis's muted words while they show
//   still       whether the orb stands still (motion scale 0)
//   pointed     whether a pointer has rested on the orb for the shared
//               hover delay
//   micMuted    whether the system microphone is muted, as orbName reads it
//   consoleOpen whether the console shows on the orb's output
// The console shows the conversation, so while it is open only a held
// request and a shared screen's line keep the card; a hidden orb keeps
// a held request, a fault's step and a shared screen's line.
var SCREEN_PHASES = ["starting", "working", "ending"];
var STILL_NAMES = ["listening", "sending", "thinking", "acting", "speaking"];
function screenMark(task) {
    return task !== null && SCREEN_PHASES.indexOf(task.phase) !== -1 ? task.sharedWith : "";
}
// A card's shape: what it is, its status, its mark and its body's kind.
// The body's words follow at once within one shape.
function cardShape(card) { return [card.kind, card.status, card.mark, card.body.kind].join("\n"); }

function overlayCard(input) {
    var none = { kind: "none", status: "", mark: "", body: { kind: "none", text: "" }, key: "", settled: true };
    var state = input.state;
    if (state === null) return none;
    var phase = Session.phaseOf(state);
    var hidden = state.visibility.kind === "hidden";
    var task = input.screenTask;
    var card = function (kind, status, mark, body, text) {
        return { kind: kind, status: status, mark: mark, body: { kind: body, text: text },
            key: String(state.gen), settled: turnSettled(state) };
    };
    // A screen task's request names the task, its receiver and Stop in its
    // own text (VGS-2948).
    if (input.held) return card("hold", "", "", "question", "");
    var step = faultStep(input.fault);
    if (step !== "" && !input.consoleOpen) return card("fault", "", "", "action", step);
    if (task !== null) return card("screen", task.name, screenMark(task), "none", "");
    if (hidden || input.consoleOpen) return none;
    // The one name of the orb's state, which its accessible name reads too.
    var name = orbName(state, input.fault, input.micMuted === true);
    var status = input.still && STILL_NAMES.indexOf(phase) !== -1 ? name : "";
    var body = input.inputLine !== "" ? ["input", input.inputLine]
        : input.answer !== "" ? ["answer", input.answer]
        : input.heard !== "" ? ["heard", input.heard] : ["none", ""];
    // A pointer resting on the orb names its state in the same box, while
    // no other box stands there: those already say what happens.
    if (status === "" && body[0] === "none" && input.pointed === true) status = name;
    if (status === "" && body[0] === "none") return none;
    return card("state", status, "", body[0], body[1]);
}
