.pragma library

// The daemon owns this value. Time enters only through event.at (monotonic
// milliseconds). Adapter callbacks carry the gen/op returned in their effect.
// Cleanup acknowledgments and a running tool's outcome retain their original
// identity across stop; content callbacks do not. A duplex engine owns one
// speech session per conversation; its callbacks carry the session's gen/op.
// A dictation engine is the chained engine whose final words come from the
// core's dictation recording (D064).
var SESSION_SETTINGS = ["holdToTalk", "voiceProvider", "voice", "clonedVoice", "language", "brain", "model", "effort", "fallbacks", "customBaseUrl", "home", "cloudVision", "account", "voiceAccount"];
// A thinking turn's bound on a stalled brain: a running tool call holds it
// past the call's own limit and a finished one starts a fresh interval, so a
// brain that keeps working outlives one interval.
var RESPONSE_TIMEOUT_MS = 60000;
var COLLECTION_TIMEOUT_MS = 60000;
var VOICE_CHECK_MS = 3000;
var PLAYBACK_TIMEOUT_MS = 300000;
var APPROVAL_TIMEOUT_MS = 60000;
// The review interval counts from the shell's `shown`, which Bubble sends
// only once the compositor presents a frame that drew the request.
var APPROVAL_DRAW_MS = 700;
var VOICE_QUIET_MS = 1000;
var CONVERSATION_QUIET_MS = 30 * 60 * 1000;
var TOGGLE_DEBOUNCE_MS = 250;
// How much longer sound without a pause that sends may go on once it is
// reported. The report counts 15 s from the utterance's first speech and can
// wait for a last pause of 3 s to end. The local voice's sidecar keeps 120 s
// of an utterance, up to 8 s of them from before the speech, and fails past that.
var UNBROKEN_CLOSE_MS = 90000;
var TRANSCRIPT_CHARS = 4096;
// A line of Always allow in UTF-16 units: what the key covers, and who
// receives it, whole. PluginLogic's STATUS_TEXT_MAX bounds the longest line
// a Settings row takes, and backend/Policy.js grantLine fits each to it.
var GRANT_LINE_MAX = 200;
// The engine's cause categories (ChainedEngine's cause table), which a
// brain-failed event names and the restart region keeps for the shell's
// plain words (WidgetView.FAULT_WORDS).
var FAULT_CATEGORIES = ["connection", "reply-cut", "service", "app-stopped", "account", "model", "setup", "other", "voice", "audio", "slow", "dictation"];
var EVENTS = [
    "snapshot", "indicator", "hide", "show", "hidden", "talk-down", "talk-up", "talk-cancel", "talk-timeout", "close", "voice-mute", "voice-mute-toggle",
    "stop", "cancel", "interrupt", "capture-opened", "capture-rebind", "capture-closed", "capture-failed", "playback-failed", "partial",
    "final", "say", "collect-heard", "collect-failed", "brain-done", "brain-failed", "cancelled", "play", "played",
    "flushed", "tool", "tool-done", "approval", "question-ready", "shown", "always", "confirm", "approval-cancel", "approval-input-failed", "deadline", "lease-ended",
    "speak", "speech-due", "transcript", "speech-idle", "speech-failed", "feedback", "delegation", "relay", "voice-check", "voice-checked", "voice-check-failed", "input-silent", "input-sound", "input-unbroken", "input-sending", "send",
    "preview", "speech-input-ended", "speech-input-discarded", "new-conversation", "conversation-reset", "continued", "forward-wait", "task-change"
];

// The engine speaks this notice and the widget links its setting. Only a
// provider label and the configured position identify the account.
function accountRefusal(label, position, setting) {
    var role = position === 0 ? "primary " + label + " account" : label + " backup " + position;
    return { title: "The " + role + " is no longer available",
        action: "You can change accounts under " + setting + " in Jarvis settings." };
}

function initial() {
    return {
        gen: 0, nextOp: 1, stale: 0, settings: {}, stops: 0,
        gate: { kind: "down", reason: "starting" },
        voiceMute: { kind: "off" }, capture: { kind: "closed" },
        turn: { kind: "none" }, brain: { kind: "closed" }, playback: { kind: "idle" },
        action: { kind: "none" }, approval: { kind: "none" }, fault: { kind: "none" }, cue: { kind: "none" },
        conversation: { kind: "ended" }, forwardWait: { kind: "none" }, history: { kind: "current", epoch: 0 },
        input: { kind: "released" }, sent: { kind: "none" }, quiet: { kind: "none" }, sound: { kind: "none" }, sending: { kind: "none" },
        indicator: { kind: "gone" }, barIndicator: { kind: "gone" }, visibility: { kind: "shown" },
        duplex: { kind: "half" }, toggleAt: null,
        engine: { kind: "chained" }, speech: { kind: "closed" }, check: { kind: "unavailable" }, checkSource: null,
        restart: { kind: "none" }, failures: []
    };
}

// A reply can wait behind a spoken line or a player that is still flushing.
// Finishing that cleanup alone needs no Stop, but its waiting reply does.
function playbackReply(s) {
    return s.playback.kind === "playing" || s.playback.reply?.kind === "waiting";
}

// One phase judge for the wire and the shell.
function phaseOf(s) {
    if (s.check.kind === "recording" && s.capture.kind === "open") return "listening";
    if (s.gate.kind === "down") return "down";
    if (s.fault.kind !== "none") return "error";
    if (s.approval.kind === "held") return "confirming";
    if (s.action.kind === "running") return "acting";
    // A duplex reply speaks from the moment its words go to the voice, as a
    // chained reply does from its play, before the voice's first audio, and
    // as one held behind a spoken line does.
    if (playbackReply(s) || s.speech.kind === "open" && s.speech.reply.kind === "due") return "speaking";
    // The brain starts on the words while they can still grow. Until
    // they are sent the user is heard, not answered.
    if (s.sending.kind === "soon") return "sending";
    if (s.sending.kind === "held") return "listening";
    if (s.turn.kind === "thinking" || s.turn.kind === "cancelling" || s.input.kind === "finishing-input" || s.sent.kind !== "none") return "thinking";
    if (s.capture.kind === "open") return "listening";
    return "idle";
}

// Demand precedes capture admission. Waiting for capture here would wait
// forever for the indicator that must be presented before capture opens.
function indicatorWanted(s) {
    return canClose(s);
}

// Only a call, fault or running microphone check owns an overlay. A
// retired recorder, player or worker may still owe its cleanup receipt.
function canClose(s) {
    return s !== null && (s.conversation.kind !== "ended" || s.fault.kind !== "none"
        || ["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1);
}

function canStop(s) {
    if (!canClose(s) || s.fault.kind !== "none") return false;
    return s.forwardWait.kind === "waiting" || previewConversation(s) || s.turn.kind === "thinking" || s.approval.kind === "held"
        || s.action.kind === "running" && ["available", "changed"].indexOf(s.action.cancellation.kind) !== -1
        || playbackReply(s) || s.speech.kind === "open" && s.speech.reply.kind !== "none"
        || wordsWait(s) || s.input.kind === "finishing-input" || s.sent.kind !== "none"
        || ["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1;
}

// Whether words said now can still change the running action: a confirmed
// screen task in its own live turn, before its time limit and before anything
// asked it to stop. The microphone then listens beside it.
function correctable(s) {
    return s.action.kind === "running" && s.action.tool === "screen.task" && s.action.cancellation.kind === "available"
        && s.action.limit.kind === "pending" && s.turn.kind === "thinking" && s.turn.op === s.action.brain
        && s.approval.kind === "none" && s.conversation.kind === "active";
}

// Whether the running action is a screen task of the turn that still waits
// for it, or one that ends because the user changed it. A recording or a
// held key is then the task's own, and neither ends the call.
function besideTask(s) {
    return s.action.kind === "running" && s.action.tool === "screen.task"
        && (s.turn.kind === "thinking" && s.turn.op === s.action.brain || s.action.cancellation.kind === "changed");
}

// Whether spoken words still wait for the pause that sends them. The view
// keeps the words and Stop back until then; the Stop key works throughout.
function wordsWait(s) { return s.sending.kind !== "none"; }
function offersStop(s) { return canStop(s) && !wordsWait(s); }

// Send stands beside the orb only while sound without a pause keeps the
// words from going by themselves.
function canSend(s) {
    return s.conversation.kind !== "ended" && s.sound.kind === "unbroken" && s.capture.kind === "open"
        && s.input.kind === "conversation";
}

function operation(s) { return s.nextOp++; }

function effect(s, effects, kind, values) {
    var e = { kind: kind, gen: s.gen, op: operation(s) };
    for (var key of Object.keys(values || {})) e[key] = values[key];
    effects.push(e);
    return e;
}

function closeCapture(s, effects) {
    if (s.capture.kind !== "open" && s.capture.kind !== "opening") return;
    // Conversation retirement may already have advanced s.gen; cleanup
    // still belongs to the recorder's acquired generation.
    var e = effect(s, effects, "capture-close", { gen: s.capture.gen, target: s.capture.op });
    s.capture = { kind: "closing", gen: e.gen, op: e.op };
    wordsSent(s);
    if (s.input.kind === "conversation") s.input.heard = false;
}

// The words went, or nothing holds them any more. A duplex recorder can span
// replies, so this can end the wait and the report while it stays open.
function wordsSent(s) {
    s.sending = { kind: "none" };
    if (s.sound.kind === "unbroken") s.sound = { kind: "none" };
}

function cancelTurn(s, effects, at) {
    // Whatever ends the turn drops the words that waited for the task's end.
    if (s.action.kind === "running" && s.action.cancellation.kind === "changed") s.action.cancellation = { kind: "requested" };
    if (s.playback.kind === "flushing") s.playback.reply = { kind: "none" };
    if (s.turn.kind === "thinking") {
        var old = s.turn;
        s.turn = { kind: "cancelling", gen: old.gen, op: old.op, deadline: at + 2000 };
        effect(s, effects, "brain-cancel", { gen: old.gen, target: old.op });
    } else if (s.turn.kind === "collecting") s.turn = { kind: "none" };
}

// The engine finalizes a closed session on its own; a later callback from it
// is stale. Lease loss aborts instead of waiting for the provider.
function closeSpeech(s, effects, mode) {
    if (s.speech.kind !== "open") return;
    effect(s, effects, "speech-close", { gen: s.speech.gen, target: s.speech.op, mode: mode });
    s.speech = { kind: "closed" };
}

function closeBrain(s, effects) {
    if (s.brain.kind === "closed") return;
    effect(s, effects, "brain-close", { gen: s.brain.gen, target: s.brain.op });
    s.brain = { kind: "closed" };
}

// The epoch identifies the console entry independently of earlier exchanges.
function resetHistory(s, reason) {
    s.history = reason === null ? { kind: "current", epoch: s.history.epoch + 1 }
        : { kind: "reset", epoch: s.history.epoch + 1, reason: reason };
}

function flushPlayback(s, effects) {
    if (s.playback.kind === "flushing") s.playback.reply = { kind: "none" };
    if (["playing", "feedback"].indexOf(s.playback.kind) === -1) return;
    var old = s.playback;
    var e = effect(s, effects, "playback-flush", { gen: old.gen, target: old.op });
    s.playback = { kind: "flushing", gen: e.gen, op: e.op, reply: { kind: "none" } };
}

function dropApproval(s, effects, reason, at) {
    if (s.approval.kind !== "held") return;
    if (s.approval.purpose === "question") {
        s.input = { kind: "released" };
        closeCapture(s, effects);
        if (s.playback.source === s.approval.op) flushPlayback(s, effects);
    }
    effect(s, effects, "approval-ended", { gen: s.approval.gen, target: s.approval.op,
        id: s.approval.id, purpose: s.approval.purpose, reason: reason });
    s.approval = { kind: "none" };
    if (s.turn.kind === "thinking") s.turn.deadline = at + RESPONSE_TIMEOUT_MS;
}

// The running action has its own limit; its turn's interval ends no sooner
// than a full interval after that limit.
function holdThinking(s) {
    if (s.turn.kind === "thinking" && s.turn.op === s.action.brain)
        s.turn.deadline = Math.max(s.turn.deadline, s.action.limit.deadline + RESPONSE_TIMEOUT_MS);
}

function requestToolCancel(s, effects) {
    if (s.action.kind !== "running" || s.action.cancellation.kind !== "available") return;
    effect(s, effects, "tool-cancel", { gen: s.action.gen, target: s.action.op, tool: s.action.tool });
    s.action.cancellation = { kind: "requested" };
}

function previewConversation(s) {
    return s.conversation.kind !== "ended" && s.conversation.purpose === "preview";
}

function end(s, effects, at, reason, stopTool) {
    var soundedClose = s.conversation.kind !== "ended" && !previewConversation(s) && s.settings.sounds === true && s.fault.kind === "none"
        && (reason === "close" || reason === "idle" || reason === "unbroken");
    s.cue = soundedClose ? { kind: "pending", cue: "stop" } : { kind: "none" };
    s.forwardWait = { kind: "none" };
    s.quiet = { kind: "none" };
    s.sound = { kind: "none" };
    s.sending = { kind: "none" };
    if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) s.check = { kind: "ready" };
    if (s.conversation.kind !== "ended") {
        s.gen++;
        s.conversation = { kind: "ended" };
    }
    s.input = { kind: "released" };
    s.sent = { kind: "none" };
    closeCapture(s, effects);
    cancelTurn(s, effects, at);
    if (s.turn.kind === "none") closeBrain(s, effects);
    flushPlayback(s, effects);
    closeSpeech(s, effects, reason === "lease" ? "abort" : "graceful");
    dropApproval(s, effects, reason, at);
    if (stopTool) requestToolCancel(s, effects);
}

// REVISIT(D165): Every close retires the exact brain, even during cancellation.
function closeCall(s, effects, at, reason) {
    if (!canClose(s)) return;
    end(s, effects, at, reason, true);
    closeBrain(s, effects);
    resetHistory(s, null);
    s.fault = { kind: "none" };
    s.restart = { kind: "none" };
    s.failures = [];
}

// Releasing Hold to talk and the Send button commit through the recorder and
// provider. A pending final owns the decision until the recorder proves
// silence or words arrive.
function finishInput(s, effects, at) {
    if (s.input.heard) {
        // An earlier request's words can be all this recorder heard. Send
        // then has nothing to wait for.
        if (wordsWait(s)) awaitAnswer(s, s.capture.op);
        else s.input = releasedInput(s);
        closeCapture(s, effects);
        return;
    }
    if (["opening", "open"].indexOf(s.capture.kind) === -1) {
        closeCall(s, effects, at, "recording-ended");
        return;
    }
    s.input = { kind: "finishing-input", source: s.capture.op };
    closeCapture(s, effects);
}

// A finished recording held no words. A silent hold ends the call; Send in a
// noisy room leaves it open.
function emptyInput(s, effects, at) {
    if (s.settings.holdToTalk === true) closeCall(s, effects, at, "recording-ended");
    else s.input = releasedInput(s);
}

// The engine's answer whether a failed turn's cause may restart: { kind:
// "restart" | "none", category }.
function restartAnswer(restart) {
    return exact(restart, ["kind", "category"]) && ["restart", "none"].indexOf(restart.kind) !== -1
        && FAULT_CATEGORIES.indexOf(restart.category) !== -1;
}

// A failed turn ends its conversation. A cause the engine may restart, in a
// user conversation that has not restarted this kind and that Talk could start
// again (canEngage), ends it with no fault instead; an open conversation, one
// that listens between turns, opens again through start(). Every failure
// leaves one record of its cause and what Session did.
function failConversation(s, effects, e, fault) {
    var key = e.type + ":" + e.restart.category;
    var restarting = s.conversation.kind !== "ended" && s.input.kind !== "check"
        && e.restart.kind === "restart" && s.failures.indexOf(key) === -1 && !previewConversation(s) && canEngage(s);
    var open = s.input.kind === "conversation" || s.input.kind === "finishing-input" && s.settings.holdToTalk !== true;
    effect(s, effects, "fault-record", { reason: e.reason, category: e.restart.category,
        action: restarting ? "restarted" : "stopped" });
    if (!restarting) {
        s.fault = Object.assign({}, fault, { category: e.restart.category });
        end(s, effects, e.at, "brain-failed", true);
        return;
    }
    var failures = s.failures.concat([key]);
    end(s, effects, e.at, "brain-failed", true);
    closeBrain(s, effects);
    s.fault = { kind: "none" };
    if (open) start(s, effects, "conversation", e.at);
    s.failures = failures;
    s.restart = { kind: "restarted", category: e.restart.category };
}

function canEngage(s) {
    return s.gate.kind === "up" && s.fault.kind === "none";
}

function canCheck(s) {
    return s !== null && ["ready", "again", "done", "failed"].indexOf(s.check.kind) !== -1 && s.fault.kind === "none"
        && (s.gate.kind === "up" || s.gate.reason === "unconfigured")
        && s.turn.kind === "none" && s.playback.kind === "idle" && s.action.kind !== "running" && s.approval.kind !== "held";
}

function captureWanted(s) {
    var checking = s.input.kind === "check" && (s.gate.kind === "up" || s.gate.reason === "unconfigured")
        && s.fault.kind === "none" && ["waiting", "recording"].indexOf(s.check.kind) !== -1;
    return (canEngage(s) || checking)
        // The shell can acknowledge screen.ready only after the recorder closes.
        && !(s.action.kind === "running" && s.action.tool === "screen.show")
        // The words of a changed task go before any later ones.
        && !(s.action.kind === "running" && s.action.cancellation.kind === "changed")
        && !(s.approval.purpose === "release" && s.speech.kind === "open"
            && (s.speech.reply.kind !== "none" || s.playback.kind === "playing"))
        && ((s.playback.kind === "idle" || overlapping(s) && s.playback.kind === "playing")
            || s.playback.kind === "flushing" && overlapping(s))
        && s.cue.kind === "none" && s.turn.kind !== "cancelling"
        && (s.engine.kind === "duplex" || s.turn.kind !== "thinking" || wordsWait(s) || s.approval.kind === "held" || correctable(s))
        && ["held", "conversation", "check"].indexOf(s.input.kind) !== -1
        && (s.sent.kind === "none" || s.input.kind !== "conversation")
        && (s.conversation.kind !== "ended" && !previewConversation(s) || checking);
}

function canCapture(s) {
    // Show requests the orb before transferring admission. During that
    // handoff the current generation's presented listening bar still owns it.
    return captureWanted(s) && (s.visibility.kind !== "shown"
        ? barPresented(s) && s.barIndicator.kind === "listening" : s.indicator.kind === "shown");
}

// A pending Talk can outlive its first frame or a retired device. Use the
// same admission checks as reconcile, including the listening bar during Show.
function talkWait(s) {
    if (s === null || !canEngage(s) || (s.input.kind !== "held" && s.input.kind !== "conversation")
            || s.capture.kind === "open") return null;
    if (s.capture.kind === "opening") return "capture-opening";
    if (s.capture.kind === "closing") return "capture-closing";
    if (s.turn.kind === "cancelling") return "cancelling";
    if (s.playback.kind === "flushing") return "playback-flushing";
    if (!captureWanted(s)) return s.playback.kind === "idle" ? "thinking" : "playback";
    if (!canCapture(s)) return s.visibility.kind === "shown" ? "orb" : "bar";
    return null;
}

function barPresented(s) {
    return s.barIndicator.kind !== "gone" && s.barIndicator.gen === s.gen;
}

function hideRefusal(s) {
    return s === null ? "not-ready" : !barPresented(s) ? "indicator" : null;
}

// Audio alone judges the connected native EC route. The engine name alone
// cannot admit overlap, and checks and conversation tones stay exclusive.
function overlapping(s) {
    return s.duplex.kind === "full" && s.engine.kind === "duplex" && s.input.kind !== "check";
}

function sayRefusal(s) {
    if (s === null || s.gate.kind !== "up") return "down";
    if (s.engine.kind === "duplex") return "duplex";
    if (previewConversation(s)) return null;
    if (s.approval.kind === "held") return "held";
    if (s.playback.kind !== "idle") return "speaking";
    // Only a spoken change reaches a screen task: typing in the console
    // takes the keyboard there, which ends the task.
    if (correctable(s)) return "task";
    if (s.action.kind === "running" || s.turn.kind === "thinking" || s.turn.kind === "cancelling") return "busy";
    return null;
}

function captionText(value) {
    var text = String(value).replace(/[\x00-\x1f\x7f]/g, " ").slice(-TRANSCRIPT_CHARS);
    return text.trim() === "" ? "" : text;
}

// Prompts need the chained answer path. An answer needs only an idle
// speaking route. Continuous conversation capture can be idle between
// turns, unlike a held microphone or a collection that already has words.
function relayRefusal(s, answer) {
    if (s.gate.kind !== "up") return "down";
    if (s.engine.kind === "duplex" && answer !== true) return "duplex";
    if (s.fault.kind !== "none") return "fault";
    if (s.conversation.kind === "ended" || previewConversation(s)) return "ended";
    var listening = answer === true && s.input.kind === "conversation" && s.capture.kind === "open" && s.capture.mode === "conversation";
    if (s.playback.kind !== "idle" || s.approval.kind !== "none" || s.action.kind !== "none"
            || s.turn.kind !== "none" && !(listening && s.turn.kind === "collecting" && !s.turn.heard && s.turn.partial.trim() === "")
            || !listening && (s.input.kind !== "released" || s.capture.kind !== "closed")
            || s.engine.kind === "duplex" && (s.speech.kind !== "open" || s.speech.reply.kind !== "none")) return "busy";
    return null;
}

// Why a voice preview cannot start now, or null. It speaks between turns,
// never over one, and a duplex voice speaks it in a session of its own.
function previewRefusal(s) {
    if (s === null || s.gate.kind !== "up") return "down";
    if (s.turn.kind !== "none" || s.playback.kind !== "idle" || s.approval.kind !== "none" || s.action.kind !== "none"
            || ["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1
            || s.engine.kind === "duplex" && s.conversation.kind !== "ended") return "busy";
    return null;
}

function relayAsk(ask) {
    return ask === null || exact(ask, ["task", "prompt", "kind"]) && typeof ask.task === "string"
        && typeof ask.prompt === "string" && ["permission", "question"].indexOf(ask.kind) !== -1;
}

function userTranscript(s, effects, text, rev, origin, source) {
    var shown = captionText(text);
    return shown === "" ? null : effect(s, effects, "transcript", { role: "user", text: shown, stage: "final", rev: rev,
        source: source, origin: origin });
}

// Each native caption and its delegation carry the provider's same input
// item. A new speech owner can reuse an item name.
function nativeOrigin(s, item) { return s.speech.op + ":" + item; }
function turnOrigin(value) {
    return Number.isSafeInteger(value) && value >= 1
        || typeof value === "string" && /^[1-9]\d{0,15}:[\s\S]{1,512}$/.test(value);
}

// A new user turn consumes the restart notice, while failures retains
// each kind the same user conversation has already retried.
function spendRestart(s) {
    if (s.restart.kind === "restarted") s.restart = { kind: "spent" };
}

// A conversation the user starts allows the restart again, unless the
// restart region still holds a restart no user turn has met: then the new
// conversation continues the restarted one and starts spent. That covers the
// conversation after a restart that left no input open, and the one after a
// reopened conversation that ended before a user turn.
function userConversation(s) {
    if (s.restart.kind !== "restarted") s.failures = [];
    s.restart = s.restart.kind === "restarted" ? { kind: "spent" } : { kind: "none" };
}

function commitUserText(s, effects, request, at, rev) {
    promotePreview(s, effects, at);
    if (s.conversation.kind === "interrupted") s.conversation = { kind: "active", purpose: s.conversation.purpose };
    if (s.conversation.kind === "ended") {
        s.gen += 1;
        s.conversation = { kind: "active", purpose: "conversation" };
        userConversation(s);
    }
    spendRestart(s);
    if (s.input.kind === "held" || s.input.kind === "finishing-input") s.input = releasedInput(s);
    closeCapture(s, effects);
    var caption = userTranscript(s, effects, request.text, rev, null, "conversation");
    if (request.agreed) s.turn.origin = s.turn.op;
    else think(s, effects, request, at);
    if (caption !== null) caption.origin = s.turn.op;
}

function activity(s, at) {
    if (s.conversation.kind === "ended") return;
    s.quiet = { kind: "waiting", gen: s.gen,
        op: s.quiet.kind === "waiting" ? s.quiet.op : operation(s), deadline: at + CONVERSATION_QUIET_MS };
}

function releasedInput(s) {
    return s.conversation.kind !== "ended" && !previewConversation(s) && s.settings.holdToTalk !== true
        ? { kind: "conversation", heard: false } : { kind: "released" };
}

// After Send a cloud voice's microphone waits for the answer: the noise that
// made Send necessary would start a new request and cancel the sent one.
// `began` says that a turn works on the sent words, or has finished them. A
// card's answer keeps the wait, and an interrupt waits for the next turn.
function awaitAnswer(s, source) {
    s.input = releasedInput(s);
    if (s.input.kind === "conversation" && s.engine.kind === "duplex")
        s.sent = { kind: "waiting", source: source, began: s.turn.kind === "thinking" };
}

function promotePreview(s, effects, at) {
    if (!previewConversation(s)) return;
    if (s.conversation.kind !== "interrupted") interrupt(s, effects, at);
    // The preview's provider session has its own voice/idle behavior. A user
    // conversation takes a fresh speech owner, within this generation.
    closeSpeech(s, effects, "abort");
    s.conversation = { kind: "active", purpose: "conversation" };
    userConversation(s);
}

// One thinking turn of the conversation's brain owner. A relay turn holds the
// owner too, so a later user turn keeps the conversation's history.
function think(s, effects, values, at) {
    activity(s, at);
    if (s.sent.kind === "waiting") s.sent.began = true;
    var brain = effect(s, effects, "brain-send", values);
    if (s.brain.kind === "closed") s.brain = { kind: "acquired", gen: brain.gen, op: brain.op };
    brain.owner = s.brain.op;
    s.turn = { kind: "thinking", gen: brain.gen, op: brain.op, deadline: at + RESPONSE_TIMEOUT_MS,
        origin: values.preview === true ? "preview" : values.delegation === undefined ? brain.op : nativeOrigin(s, values.delegation) };
}

function canPlayback(s) {
    return canEngage(s) && ["playing", "feedback"].indexOf(s.playback.kind) !== -1
        && (s.capture.kind === "closed" || overlapping(s) && s.playback.kind === "playing"
            && ["opening", "open"].indexOf(s.capture.kind) !== -1);
}

// A duplex reply plays when the conversation is live. Half duplex never runs
// capture and playback together. A held release speaks before its answer.
function canSpeak(s) {
    return canEngage(s) && s.conversation.kind === "active" && s.playback.kind === "idle"
        && (s.input.kind !== "held" || s.approval.purpose === "release");
}

// Only the held release can start its own fixed line. The approval's
// operation separates it from the brain turn's acknowledgement and reply.
function announceRelease(s, at) {
    if (s.approval.purpose !== "question" && (s.approval.purpose !== "release" || s.approval.tool !== "release")
            || s.engine.kind === "duplex"
            || s.playback.kind !== "idle" || s.voiceMute.kind === "on" || !canEngage(s)) return;
    s.playback = { kind: "feedback", gen: s.gen, op: operation(s), source: s.approval.op, cue: "line",
        admission: { kind: "waiting" }, deadline: at + PLAYBACK_TIMEOUT_MS, reply: { kind: "none" } };
}

function reconcile(s, effects, at) {
    var question = s.approval.purpose === "question";
    if (question) {
        var hold = s.approval;
        if (s.voiceMute.kind === "on" || s.input.kind === "held" && !canCapture(s))
            dropApproval(s, effects, "interrupted", at);
        else if (!hold.played && hold.shownAt !== null && s.playback.kind === "idle") {
            if (hold.deadline - at < APPROVAL_TIMEOUT_MS) dropApproval(s, effects, "timeout", at);
            else if (hold.recordingClosed && at - hold.shownAt >= APPROVAL_DRAW_MS)
                announceRelease(s, at);
        }
    }
    if (s.sent.kind === "waiting" && s.sent.began && s.turn.kind === "none" && s.action.kind === "none" && s.playback.kind === "idle"
            && (s.speech.kind !== "open" || s.speech.reply.kind === "none")) s.sent = { kind: "none" };
    // Without capture demand there is no indicator ownership to transfer.
    if (s.visibility.kind === "showing" && !captureWanted(s)) s.visibility = { kind: "shown" };
    if (previewConversation(s) && s.engine.kind !== "duplex" && s.turn.kind === "none" && s.playback.kind === "idle")
        end(s, effects, at, "preview", false);
    // Conversation cues wait for capture cleanup and the old player.
    // The stop cue owns only playback; the conversation is already ended.
    if (s.cue.kind === "pending" && s.playback.kind === "idle") {
        var cue = operation(s);
        s.playback = { kind: "feedback", gen: s.gen, op: cue, source: cue, cue: s.cue.cue,
            admission: { kind: "waiting" }, deadline: at + PLAYBACK_TIMEOUT_MS, reply: { kind: "none" } };
        s.cue = { kind: "none" };
    }
    if (s.speech.kind === "open" && s.speech.reply.kind === "waiting" && canSpeak(s)) {
        s.playback = { kind: "playing", gen: s.gen, op: operation(s), source: s.speech.op,
            interruptible: true, admission: { kind: "waiting" }, deadline: at + PLAYBACK_TIMEOUT_MS };
        s.speech.reply = { kind: "none" };
    }
    // The session opens with the conversation's first capture, before it.
    if (s.engine.kind === "duplex" && s.speech.kind === "closed" && canCapture(s)) {
        var speech = effect(s, effects, "speech-open", {});
        s.speech = { kind: "open", gen: speech.gen, op: speech.op, reply: { kind: "none" } };
    }
    if (!canCapture(s)) closeCapture(s, effects);
    else if (s.capture.kind === "closed") {
        var mode = s.input.kind === "held" ? "hold" : s.input.kind;
        var e = effect(s, effects, "capture-open", { mode: mode });
        s.capture = { kind: "opening", gen: e.gen, op: e.op, mode: mode };
        s.sound = { kind: "none" };
        if (mode === "check") s.check = { kind: "waiting", gen: e.gen, op: e.op, deadline: at + COLLECTION_TIMEOUT_MS };
    }
    // The duplex voice model owns turn-taking; no utterance is collected.
    if (!question && s.engine.kind !== "duplex" && canCapture(s) && s.input.kind !== "check"
            && (s.capture.kind === "opening" || s.capture.kind === "open") && s.turn.kind === "none") {
        var collect = effect(s, effects, "collect", {});
        s.turn = { kind: "collecting", gen: collect.gen, op: collect.op, partial: "", heard: false, deadline: null };
    }
    if (["playing", "feedback"].indexOf(s.playback.kind) !== -1 && s.playback.admission.kind === "waiting" && canPlayback(s)) {
        effect(s, effects, "playback-start", { gen: s.playback.gen, op: s.playback.op, source: s.playback.source });
        s.playback.admission = { kind: "started" };
    }
}

function start(s, effects, mode, at, soundStart = false) {
    if (!canEngage(s)) return;
    promotePreview(s, effects, at);
    if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) end(s, effects, at, "talk", false);
    if (s.conversation.kind === "ended") {
        s.gen++;
        s.conversation = { kind: "active", purpose: "conversation" };
        userConversation(s);
        if (soundStart && s.settings.sounds === true) s.cue = { kind: "pending", cue: "start" };
        if (mode === "held") {
            // A successor hold can preempt the retired call's closing tone.
            s.cue = { kind: "none" };
            if (s.playback.kind === "feedback" && s.playback.cue === "stop") flushPlayback(s, effects);
        }
    } else if (s.conversation.kind === "interrupted") s.conversation = { kind: "active", purpose: s.conversation.purpose };
    s.input = mode === "held" ? { kind: "held", since: at, heard: false } : { kind: "conversation", heard: false };
    activity(s, at);
    reconcile(s, effects, at);
}

// A device loss's reason, whose key Audio follows with what was missing
// and what its read held.
function deviceLost(reason) {
    return reason.indexOf("device-lost ") === 0;
}

// A callback must match its owner, not merely the newest allocated number.
// Draining operations remain live only for their cleanup/outcome event.
function live(s, e, region, kinds) {
    var owner = s[region];
    return kinds.indexOf(owner.kind) !== -1 && e.gen === owner.gen && e.op === owner.op;
}

// A draft borrows its collector's identity until dictation settles.
function collecting(s, e) {
    return live(s, e, "turn", ["collecting"]) || s.turn.kind === "thinking"
        && s.turn.origin !== s.turn.op && s.turn.origin === e.op && s.turn.gen === e.gen;
}

// A native voice checks before it replaces the reply and queued words for
// the previous delegation. Session applies the same rule to the callback.
function canDelegate(s, e) {
    return s.engine.kind === "duplex" && live(s, e, "speech", ["open"])
        && canEngage(s) && s.approval.kind !== "held";
}

function stale(s) { s.stale++; }

function changedSettings(a, b) {
    for (var key of SESSION_SETTINGS) {
        if (key === "fallbacks") {
            if (JSON.stringify(a[key] ?? []) !== JSON.stringify(b[key] ?? [])) return true;
        } else if (a[key] !== b[key]) return true;
    }
    return false;
}

function canPropose(s) {
    return s.conversation.kind === "active" && s.action.kind === "none" && s.approval.kind === "none";
}

function toolDuration(e) {
    if (!Number.isFinite(e.timeoutMs) || e.timeoutMs <= 0)
        throw new Error("jarvis: session=tool-deadline tool=" + e.tool);
}

function interrupt(s, effects, at, preserveInput) {
    if (s.conversation.kind === "ended") return;
    s.conversation = { kind: "interrupted", purpose: s.conversation.purpose };
    if (s.sent.kind === "waiting") s.sent.began = false;
    cancelTurn(s, effects, at);
    // A continuing recorder must hear the rest while the old brain cancels.
    // The engine already serializes the next send on that cancellation.
    if (preserveInput && s.turn.kind === "cancelling") s.turn = { kind: "none" };
    flushPlayback(s, effects);
    // A duplex engine drops its waiting words and the rest of the interrupted
    // reply. The brain's next turn carries the part Audio reports as heard.
    if (s.speech.kind === "open") {
        effect(s, effects, "speech-flush", preserveInput
            ? { gen: s.speech.gen, target: s.speech.op, preserveInput: true } : { gen: s.speech.gen, target: s.speech.op });
        s.speech.reply = { kind: "none" };
    }
    dropApproval(s, effects, "interrupt", at);
}

// A failed turn's fault stays shown until the next Talk press, which ends
// what is left of that conversation so the press starts a new one.
function recover(s, effects, at) {
    if (s.fault.kind === "none" || s.gate.kind !== "up") return;
    closeCall(s, effects, at, "recovery");
}

function toggle(s, effects, at) {
    s.toggleAt = at;
    if (s.conversation.kind === "ended") {
        start(s, effects, "conversation", at, true);
        return { outcome: "started" };
    }
    closeCall(s, effects, at, "close");
    return { outcome: "closed" };
}

// The diagnostic belongs to this press, outside the state and effect stream.
// A bounce leaves any fault visible. A fresh press can recover that fault.
function talkDown(s, effects, at) {
    if (s.gate.kind === "down") return { outcome: "refused", reason: s.gate.reason };
    if (s.input.kind === "held") return { outcome: "refused", reason: "held" };
    if (s.toggleAt !== null && at - s.toggleAt < TOGGLE_DEBOUNCE_MS)
        return { outcome: "refused", reason: "debounce" };
    recover(s, effects, at);
    // REVISIT(D163): Only a new press after the question and quiet interval
    // can own its one recording. A second press cannot replace a pending final.
    if (s.approval.purpose === "question") {
        if (!s.approval.played || at - s.approval.playedAt < VOICE_QUIET_MS || s.approval.since !== null)
            return { outcome: "refused", reason: "held" };
        s.approval.since = at;
    }
    if (s.approval.kind === "held" || s.settings.holdToTalk === true && correctable(s)) {
        // A spoken answer can cut a line that holds no reply. A reply, or
        // a line it waits behind, plays out before captureWanted admits it.
        if (s.playback.kind === "feedback" && s.playback.cue === "line" && s.playback.reply.kind === "none")
            flushPlayback(s, effects);
        closeCapture(s, effects);
    } else {
        if (s.settings.holdToTalk !== true) return toggle(s, effects, at);
        interrupt(s, effects, at);
        requestToolCancel(s, effects);
    }
    start(s, effects, "held", at);
    return { outcome: "started" };
}

// Only a whole spoken request can reset the conversation. A cloud voice
// can still extend a recognized segment until its pause commits the words.
function newConversationWords(text) {
    return /^\s*new\s+conversation[.!?]*\s*$/i.test(text);
}

function newConversation(s, effects, at) {
    var open = s.conversation.kind !== "ended" && !previewConversation(s);
    var heldInput = s.input.kind === "held" && s.approval.purpose !== "question";
    var priorGen = s.gen;
    end(s, effects, at, "new-conversation", true);
    if (s.gen === priorGen) s.gen++;
    closeBrain(s, effects);
    resetHistory(s, "requested");
    effect(s, effects, "brain-reset", {});
    s.cue = { kind: "none" };
    s.fault = { kind: "none" };
    s.restart = { kind: "none" };
    s.failures = [];
    s.input = { kind: "released" };
    if (open) {
        s.conversation = { kind: "active", purpose: "conversation" };
        s.input = heldInput ? { kind: "held", since: at, heard: false } : releasedInput(s);
        activity(s, at);
    }
}

function expire(s, effects, at, restartFor) {
    if (s.quiet.kind === "waiting" && at >= s.quiet.deadline) {
        if (s.turn.kind === "thinking" || s.turn.kind === "cancelling" || s.action.kind === "running"
                || s.approval.kind === "held" || s.playback.kind !== "idle") activity(s, at);
        else closeCall(s, effects, at, "idle");
    }
    if (s.sound.kind === "unbroken" && at >= s.sound.deadline) {
        if (["listening", "sending"].indexOf(phaseOf(s)) === -1) s.sound = { kind: "none" };
        else {
            effect(s, effects, "call-notice", { reason: "unbroken" });
            closeCall(s, effects, at, "unbroken");
        }
    }
    if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1 && at >= s.check.deadline) {
        if (s.check.kind === "recording") {
            s.input = { kind: "released" };
            closeCapture(s, effects);
            s.check = { kind: "finishing", gen: s.check.gen, op: s.check.op, deadline: at + COLLECTION_TIMEOUT_MS };
        } else {
            end(s, effects, at, "check-timeout", false);
            s.check = { kind: "failed", reason: "check-timeout", device: s.checkSource };
        }
    }
    if (["playing", "feedback"].indexOf(s.playback.kind) !== -1 && s.playback.deadline !== null && at >= s.playback.deadline) {
        if (s.playback.kind === "feedback" && s.playback.cue === "stop") flushPlayback(s, effects);
        else {
            failConversation(s, effects, { type: "playback-failed", at: at, reason: "playback-timeout", restart: restartFor("playback-timeout") },
                { kind: "error", reason: "playback-timeout" });
        }
    }
    if (s.turn.kind === "thinking" && s.approval.kind !== "held" && s.turn.deadline !== null && at >= s.turn.deadline) {
        failConversation(s, effects, { type: "brain-failed", at: at, reason: "thinking-timeout", restart: restartFor("thinking-timeout") },
            { kind: "error", reason: "thinking-timeout" });
    } else if (s.turn.kind === "cancelling" && at >= s.turn.deadline) {
        closeBrain(s, effects);
        s.turn = { kind: "none" };
    }
    if (s.approval.kind === "held" && at >= s.approval.deadline) {
        if (s.approval.purpose !== "question") s.input = releasedInput(s);
        dropApproval(s, effects, "timeout", at);
        closeCapture(s, effects);
    }
    if (s.action.kind === "running" && s.action.limit.kind === "pending" && at >= s.action.limit.deadline) {
        requestToolCancel(s, effects);
        effect(s, effects, "tool-outcome", { gen: s.action.gen, target: s.action.brain,
            source: s.action.op, tool: s.action.tool, outcome: "unknown" });
        // Expiry does not prove that the tool's external effects have ended.
        s.action.limit = { kind: "expired" };
        if (besideTask(s) && s.input.kind === "held") s.input = releasedInput(s);
    }
}

// Return a new state and ordered effects. The input state/event are untouched.
// The router supplies authorized proposals. Session owns confirmation identity
// and timing, not the typed call or the policy decision.
function reduce(state, e, restartFor) {
    if (EVENTS.indexOf(e.type) === -1) throw new Error("jarvis: session=event type=" + e.type);
    if (!Number.isFinite(e.at) || e.at < 0) throw new Error("jarvis: session=clock");
    var s = JSON.parse(JSON.stringify(state));
    var effects = [];
    var talk;
    var question = s.approval.purpose === "question";
    var expiredApproval = s.approval.kind === "held" && e.at >= s.approval.deadline
        ? s.approval : null;
    // A late callback cannot outrun a delayed event-loop timer.
    if (e.type !== "deadline") expire(s, effects, e.at, restartFor);
    switch (e.type) {
    case "snapshot": {
        if (["chained", "dictation", "duplex"].indexOf(e.engine) === -1) throw new Error("jarvis: session=engine");
        var settingsChanged = changedSettings(s.settings, e.settings) || s.engine.kind !== e.engine;
        var devicesChanged = s.settings.microphone !== e.settings.microphone || s.settings.speaker !== e.settings.speaker;
        // A check's result belongs to the source it heard: another source,
        // such as a new default microphone, asks for the check again and
        // says why. An unknown source, before discovery, changes nothing.
        var source = typeof e.checkSource === "string" ? e.checkSource : null;
        if (source !== null && ["done", "failed", "kept"].indexOf(s.check.kind) !== -1 && s.check.device !== source) s.check = { kind: "again" };
        // A check under way heard the source it started on, which Audio may
        // still record: a move to another ends it and asks again.
        else if (source !== null && s.checkSource !== null && source !== s.checkSource
                && ["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) {
            end(s, effects, e.at, "check-source", false);
            s.check = { kind: "again" };
        }
        s.checkSource = source;
        if (devicesChanged && s.fault.kind === "error" && deviceLost(s.fault.reason))
            s.fault = { kind: "none" };
        if (devicesChanged && s.approval.purpose === "question") dropApproval(s, effects, "devices", e.at);
        if (settingsChanged || devicesChanged && ["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) {
            var before = s.gen;
            end(s, effects, e.at, "settings", true);
            if (s.gen === before) s.gen++;
            s.fault = { kind: "none" };
            if (settingsChanged) {
                resetHistory(s, null);
                s.restart = { kind: "none" };
                s.failures = [];
            }
        }
        s.settings = JSON.parse(JSON.stringify(e.settings));
        if (s.settings.sounds !== true) s.cue = { kind: "none" };
        if (s.settings.sounds !== true && s.playback.kind === "feedback" && s.playback.cue !== "line") flushPlayback(s, effects);
        s.engine = { kind: e.engine };
        s.duplex = { kind: e.engine === "duplex" && e.echoCancel === true ? "full" : "half" };
        if (e.locked !== false) {
            // A new press after unlock belongs to a new call. Its debounce
            // and presentation must never come from the locked desktop.
            end(s, effects, e.at, "gate", true);
            s.toggleAt = null;
            s.indicator = { kind: "gone" };
            s.barIndicator = { kind: "gone" };
            s.gate = { kind: "down", reason: e.locked === null ? "lock-unknown" : "locked" };
        } else if (!e.configured) {
            if (e.checkReady !== true || ["waiting", "recording", "finishing"].indexOf(s.check.kind) === -1)
                end(s, effects, e.at, "gate", true);
            s.gate = { kind: "down", reason: "unconfigured" };
        } else s.gate = { kind: "up" };
        // A voice that cannot check, a cloud one, keeps a check that ended,
        // so a change of voice provider on the same devices keeps its result.
        if (e.checkReady !== true) {
            if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) end(s, effects, e.at, "voice-unavailable", false);
            s.check = s.check.kind === "done" || s.check.kind === "kept" ? { kind: "kept", result: s.check.result, device: s.check.device } : { kind: "unavailable" };
        } else if (s.check.kind === "unavailable") s.check = { kind: "ready" };
        else if (s.check.kind === "kept") s.check = { kind: "done", result: s.check.result, device: s.check.device };
        break;
    }
    case "indicator":
        if (s.gate.reason === "locked" || s.gate.reason === "lock-unknown") break;
        s.indicator = { kind: e.shown ? "shown" : "gone" };
        if (["gone", "present", "listening"].indexOf(e.bar) === -1) throw new Error("jarvis: session=bar-indicator");
        // A loss always withdraws; a positive frame belongs to the
        // generation whose badge the host actually drew.
        s.barIndicator = e.bar === "gone" || e.gen !== s.gen ? { kind: "gone" } : { kind: e.bar, gen: e.gen };
        if (s.visibility.kind === "showing" && e.shown === true && e.gen === s.gen)
            s.visibility = { kind: "shown" };
        if (!canCapture(s) && s.input.kind === "check" && s.capture.kind !== "closed") end(s, effects, e.at, "indicator", false);
        break;
    case "hide":
        if (hideRefusal(s) !== null || s.visibility.kind === "hidden") break;
        s.visibility = { kind: "hidden" };
        effect(s, effects, "hidden-store", { hidden: true });
        break;
    case "show":
        if (s.visibility.kind !== "hidden") break;
        // Demand survives indicator loss; only admitted bar capture needs
        // transfer. Otherwise request the orb without granting capture.
        s.visibility = { kind: s.indicator.kind === "shown" || !canCapture(s) ? "shown" : "showing" };
        effect(s, effects, "hidden-store", { hidden: false });
        break;
    // The daemon restores its own record. Unlike an interactive Hide it
    // needs no current widget and writes nothing; admission still waits.
    case "hidden":
        s.visibility = { kind: "hidden" };
        break;
    case "voice-check":
        if (!canCheck(s)) break;
        end(s, effects, e.at, "voice-check", false);
        s.check = { kind: "waiting", gen: s.gen, op: operation(s), deadline: e.at + COLLECTION_TIMEOUT_MS };
        s.input = { kind: "check" };
        break;
    case "voice-checked":
        if (!live(s, e, "check", ["finishing"])) { stale(s); break; }
        if (["ready", "silent", "not-heard"].indexOf(e.result) === -1) throw new Error("jarvis: session=check-result");
        s.check = { kind: "done", result: e.result, device: s.checkSource };
        break;
    case "voice-check-failed":
        if (!live(s, e, "check", ["waiting", "recording", "finishing"])) { stale(s); break; }
        end(s, effects, e.at, "check-failed", false);
        s.check = { kind: "failed", reason: e.reason, device: s.checkSource };
        break;
    case "talk-down":
        talk = talkDown(s, effects, e.at);
        break;
    case "talk-timeout": {
        if (e.gen !== s.gen) { stale(s); break; }
        // A late deadline cannot close a recorder that has since acquired
        // its indicator, or a call still waiting for device cleanup.
        var wait = talkWait(s);
        if (wait !== "orb" && wait !== "bar") break;
        var fault = { kind: "error", reason: "capture-indicator-timeout" };
        failConversation(s, effects, { type: e.type, at: e.at, reason: fault.reason,
            restart: { kind: "none", category: "audio" } }, fault);
        break;
    }
    case "talk-up":
        if (s.settings.holdToTalk !== true && s.approval.kind !== "held") break;
        if (s.input.kind !== "held") break;
        s.toggleAt = s.input.since;
        // A silent hold beside a screen task holds no request to end.
        if (s.approval.kind !== "held" && s.fault.kind === "none" && (s.input.heard || !correctable(s)))
            finishInput(s, effects, e.at);
        else {
            s.input = { kind: "released" };
            closeCapture(s, effects);
        }
        break;
    case "talk-cancel":
        if (s.input.kind !== "held") break;
        // Closing capture can finalize the native audio buffer. Retire its
        // speech connection first so an expired hold submits no turn.
        closeSpeech(s, effects, "abort");
        closeCall(s, effects, e.at, "hold-expired");
        break;
    case "close":
        closeCall(s, effects, e.at, "close");
        break;
    case "continued":
        if (live(s, e, "turn", ["thinking"]) && s.conversation.kind === "active" && canEngage(s))
            effect(s, effects, "call-notice", { reason: "continued" });
        else stale(s);
        break;
    case "new-conversation":
        newConversation(s, effects, e.at);
        break;
    case "conversation-reset":
        if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        if (e.reason !== "turn-limit" || typeof e.text !== "string" || e.text.trim() === "")
            throw new Error("jarvis: session=conversation-reset");
        resetHistory(s, e.reason);
        // The pending voice publishes its settled words under the new epoch.
        if (!e.pending) userTranscript(s, effects, e.text, 1, s.turn.origin, "context-reset");
        activity(s, e.at);
        break;
    // Voice mute changes no other region: Audio's paced write reads it and
    // sends silence, so the reply, its playback and its deadline run as when
    // heard. Only these two events change it; talk, stop and a new
    // conversation keep it. voice-mute applies the restored record and
    // stores nothing.
    case "voice-mute-toggle":
        s.voiceMute = { kind: s.voiceMute.kind === "on" ? "off" : "on" };
        effect(s, effects, "voice-mute-store", { muted: s.voiceMute.kind === "on" });
        break;
    case "voice-mute":
        s.voiceMute = { kind: "on" };
        break;
    case "stop":
        // Stop keeps Talk live, but ends its forwarding grant (D134).
        s.stops++;
        if (!canStop(s)) break;
        s.forwardWait = { kind: "none" };
        if (previewConversation(s)) {
            end(s, effects, e.at, "preview", true);
            break;
        }
        if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) s.check = { kind: "ready" };
        interrupt(s, effects, e.at);
        requestToolCancel(s, effects);
        closeCapture(s, effects);
        s.cue = { kind: "none" };
        if (s.conversation.kind !== "ended") s.conversation = { kind: "active", purpose: s.conversation.purpose };
        if (!question) s.input = releasedInput(s);
        s.sent = { kind: "none" };
        s.fault = { kind: "none" };
        activity(s, e.at);
        break;
    case "forward-wait":
        if (typeof e.waiting !== "boolean") throw new Error("jarvis: session=forward-wait");
        if (e.gen !== s.gen || s.conversation.kind === "ended" || previewConversation(s)) { stale(s); break; }
        s.forwardWait = { kind: e.waiting ? "waiting" : "none" };
        break;
    case "lease-ended":
        end(s, effects, e.at, "lease", true);
        resetHistory(s, null);
        // EOF is teardown, not an interactive cancellation. No adapter may
        // retain the daemon while waiting for an acknowledgment.
        closeBrain(s, effects);
        if (s.turn.kind === "cancelling") s.turn = { kind: "none" };
        break;
    case "cancel":
        if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) end(s, effects, e.at, "cancel", false);
        s.input = { kind: "released" };
        s.sent = { kind: "none" };
        closeCapture(s, effects);
        cancelTurn(s, effects, e.at);
        dropApproval(s, effects, "cancel", e.at);
        break;
    case "interrupt":
        if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) end(s, effects, e.at, "interrupt", false);
        interrupt(s, effects, e.at, e.preserveInput === true);
        break;
    case "capture-opened":
        if (!live(s, e, "capture", ["opening"])) { stale(s); break; }
        s.capture.kind = "open";
        if (s.capture.mode === "check") s.check = { kind: "recording", gen: e.gen, op: e.op, deadline: e.at + VOICE_CHECK_MS };
        if (s.turn.kind === "collecting") s.turn.deadline = null;
        break;
    case "capture-rebind":
        // A changed audio route retires the recorder alone. Its close receipt
        // must pass the current indicator and playback gates before reopening.
        // Each utterance beside a screen task takes a recorder of its own.
        if (!live(s, e, "capture", ["opening", "open"]) || s.engine.kind !== "duplex" && !correctable(s) || s.capture.mode === "check") {
            stale(s);
            break;
        }
        // A hold beside a task has one recording. Another one under the same
        // press would fail as the first did, for as long as the key is down.
        if (s.engine.kind !== "duplex" && s.input.kind === "held") s.input = releasedInput(s);
        closeCapture(s, effects);
        break;
    case "capture-failed": {
        if (!live(s, e, "capture", ["opening", "open", "closing"])) { stale(s); break; }
        var retiredCapture = s.capture.gen !== s.gen;
        if (s.capture.kind === "closing") s.capture = { kind: "closed" };
        // Cleanup keeps its recorder identity across a conversation end.
        // Its late failure acknowledges closure, never faults the successor.
        if (retiredCapture) { stale(s); break; }
        // The task goes on without the microphone. Its end opens the call's own
        // again, which reports a device that is still missing.
        if (s.engine.kind !== "duplex" && besideTask(s)) {
            s.capture = { kind: "closed" };
            s.input = { kind: "released" };
            break;
        }
        if (s.turn.kind === "collecting") s.turn = { kind: "none" };
        e = Object.assign({}, e, { restart: restartFor(e.reason) });
        failConversation(s, effects, e, { kind: "error", reason: e.reason });
        break;
    }
    case "capture-closed":
        if (!live(s, e, "capture", ["closing"])) { stale(s); break; }
        s.capture = { kind: "closed" };
        if (s.engine.kind === "duplex" && s.input.kind === "finishing-input") {
            if (typeof e.speech !== "boolean") throw new Error("jarvis: session=capture-speech");
            if (!e.speech) emptyInput(s, effects, e.at);
        }
        break;
    case "collect-heard":
        if (!live(s, e, "turn", ["collecting"])) { stale(s); break; }
        s.turn.heard = true;
        activity(s, e.at);
        break;
    case "partial":
        if (!live(s, e, "turn", ["collecting"])) { stale(s); break; }
        s.turn.partial = e.text;
        if (String(e.text).trim() !== "") activity(s, e.at);
        break;
    case "delegation":
    case "final":
        if (e.type === "delegation") {
            if (!canDelegate(s, e)) { stale(s); break; }
            if (e.continuing !== true && newConversationWords(e.text)) {
                newConversation(s, effects, e.at);
                break;
            }
            cancelTurn(s, effects, e.at);
            if (e.continuing !== true) requestToolCancel(s, effects);
            // A new request drops the words the voice held for the old one.
            if (s.speech.reply.kind === "due") s.speech.reply = { kind: "none" };
            if (s.conversation.kind === "interrupted") s.conversation = { kind: "active", purpose: s.conversation.purpose };
            spendRestart(s);
            think(s, effects, { text: e.text, delegation: e.id, spoken: true }, e.at);
            if (e.continuing === true && s.capture.kind === "open" && s.capture.mode === "conversation" && s.sending.kind === "none")
                s.sending = { kind: "held" };
        } else {
            if (!collecting(s, e)) { stale(s); break; }
            var draft = s.turn.kind === "thinking";
            if (draft && !e.agreed && !newConversationWords(e.text)) cancelTurn(s, effects, e.at);
            if (String(e.text).trim() === "") {
                if (!draft) s.turn = { kind: "none" };
                if (s.input.kind === "finishing-input") emptyInput(s, effects, e.at);
                wordsSent(s);
                break;
            }
            if (newConversationWords(e.text)) {
                newConversation(s, effects, e.at);
                break;
            }
            var request = { text: e.text, spoken: true };
            if (draft && e.agreed) request.agreed = true;
            commitUserText(s, effects, request, e.at, e.op);
        }
        activity(s, e.at);
        break;
    case "say":
        if (sayRefusal(s) !== null) break;
        if (["waiting", "recording", "finishing"].indexOf(s.check.kind) !== -1) end(s, effects, e.at, "say", false);
        recover(s, effects, e.at);
        commitUserText(s, effects, { text: e.text }, e.at, 1);
        break;
    // A preview speaks the engine's fixed sentence as a turn of its own; a
    // duplex voice opens its session for it with no capture.
    case "preview":
        if (previewRefusal(s) !== null) break;
        recover(s, effects, e.at);
        // A new conversation takes a new gen; one between turns keeps its own.
        if (s.conversation.kind === "ended") {
            s.gen += 1;
            s.conversation = { kind: "active", purpose: "preview" };
        } else if (s.conversation.kind !== "active") s.conversation = { kind: "active", purpose: s.conversation.purpose };
        activity(s, e.at);
        // A preview names one offer of the Voice list; the engine plays the
        // chosen voice for a voice its provider does not offer.
        var preview = { preview: true, voice: e.voice };
        if (s.engine.kind === "duplex") {
            var opened = effect(s, effects, "speech-open", preview);
            s.speech = { kind: "open", gen: opened.gen, op: opened.op, reply: { kind: "none" } };
        } else think(s, effects, preview, e.at);
        break;
    // A task line the daemon wrote speaks as a turn of its own: no user
    // words, and the engine never hands it to the brain.
    case "relay":
        if (typeof e.text !== "string" || e.text.trim() === "" || !relayAsk(e.ask))
            throw new Error("jarvis: session=relay");
        if (relayRefusal(s, e.answer) !== null) { stale(s); break; }
        s.conversation = { kind: "active", purpose: s.conversation.purpose };
        var relay = { text: e.text, ask: e.ask, labels: e.labels };
        if (e.answer === true) {
            relay.answer = true;
            if (e.item !== undefined) relay.item = e.item;
            if (s.turn.kind === "collecting") closeCapture(s, effects);
        }
        think(s, effects, { relay: relay }, e.at);
        break;
    // A transcription that fails after its capture closed still owns the turn.
    case "collect-failed":
        if (!collecting(s, e)) { stale(s); break; }
        s.turn = { kind: "none" };
        e = Object.assign({}, e, { restart: restartFor(e.reason) });
        failConversation(s, effects, e, { kind: "error", reason: e.reason });
        break;
    // A held answer outlives physical capture closure. Its terminal failure
    // belongs to the unchanged approval, never a replacement hold or generation.
    case "approval-input-failed":
        if (e.gen !== s.gen || !live(s, e, "approval", ["held"])
                || e.id !== s.approval.id || e.digest !== s.approval.digest) { stale(s); break; }
        if (s.approval.purpose === "question") {
            dropApproval(s, effects, "input", e.at);
            break;
        }
        e = Object.assign({}, e, { type: "capture-failed", restart: restartFor(e.reason) });
        failConversation(s, effects, e, { kind: "error", reason: e.reason });
        break;
    case "brain-done":
    case "brain-failed":
        if (e.type === "brain-failed" && !restartAnswer(e.restart)) throw new Error("jarvis: session=brain-failed");
        if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        s.turn = { kind: "none" };
        if (e.type === "brain-done") activity(s, e.at);
        if (e.type === "brain-done" && ["playing", "feedback"].indexOf(s.playback.kind) !== -1)
            s.playback.deadline = e.at + PLAYBACK_TIMEOUT_MS;
        if (e.type === "brain-done" && (s.playback.kind === "flushing" || s.playback.kind === "feedback")
                && s.playback.reply.kind === "waiting")
            s.playback.reply.deadline = e.at + PLAYBACK_TIMEOUT_MS;
        if (e.type === "brain-failed") failConversation(s, effects, e, { kind: "error", reason: e.reason });
        break;
    case "cancelled":
        if (!live(s, e, "turn", ["cancelling"])) { stale(s); break; }
        // An acknowledged cancel leaves the adapter idle. A live conversation
        // keeps it, so the next turn keeps the brain's history.
        if (s.conversation.kind === "ended") closeBrain(s, effects);
        s.turn = { kind: "none" };
        break;
    case "play":
        if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        if (s.playback.kind === "feedback" && s.playback.cue === "line") {
            s.playback.reply = { kind: "waiting", gen: e.gen, source: e.op, interruptible: e.interruptible, deadline: null };
            break;
        }
        // Audio closes asynchronously. The reply keeps its one admission
        // request until the old player's matching flush acknowledgment.
        if (s.playback.kind === "flushing" && s.conversation.kind === "active") {
            s.playback.reply = { kind: "waiting", gen: e.gen, source: e.op,
                interruptible: e.interruptible, deadline: null };
            break;
        }
        if (s.playback.kind !== "idle" || s.conversation.kind === "interrupted") break;
        s.playback = { kind: "playing", gen: s.gen, op: operation(s), source: e.op,
            interruptible: e.interruptible, admission: { kind: "waiting" }, deadline: null };
        break;
    case "played":
        if (!live(s, e, "playback", ["playing", "feedback"])) { stale(s); break; }
        if (s.approval.purpose === "question" && s.playback.source === s.approval.op) {
            s.approval.played = true;
            s.approval.playedAt = e.at;
        }
        var behindLine = s.approval.kind === "held" && s.playback.source !== s.approval.op;
        var lineReply = s.playback.kind === "feedback" ? s.playback.reply : { kind: "none" };
        s.playback = lineReply.kind === "waiting" && lineReply.gen === s.gen && s.conversation.kind === "active" && canEngage(s)
            ? { kind: "playing", gen: lineReply.gen, op: operation(s), source: lineReply.source,
                interruptible: lineReply.interruptible, admission: { kind: "waiting" }, deadline: lineReply.deadline }
            : { kind: "idle" };
        if (behindLine) announceRelease(s, e.at);
        activity(s, e.at);
        break;
    case "flushed":
        if (!live(s, e, "playback", ["flushing"])) { stale(s); break; }
        var reply = s.playback.reply;
        s.playback = reply.kind === "waiting" && reply.gen === s.gen && s.conversation.kind === "active" && canEngage(s)
            ? { kind: "playing", gen: reply.gen, op: operation(s), source: reply.source,
                interruptible: reply.interruptible, admission: { kind: "waiting" }, deadline: reply.deadline }
            : { kind: "idle" };
        break;
    case "playback-failed":
        if (!live(s, e, "playback", ["playing", "feedback"])) { stale(s); break; }
        // A failed closing tone cannot reopen the closed conversation's UI.
        if (s.playback.kind === "feedback" && s.playback.cue === "stop") {
            s.playback = { kind: "idle" };
            break;
        }
        e = Object.assign({}, e, { restart: restartFor(e.reason) });
        failConversation(s, effects, e, { kind: "error", reason: e.reason });
        break;
    // A spoken line of the thinking turn, Jarvis's word while the brain
    // works. Jarvis plays no tone around an answer.
    case "feedback":
        if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        if (e.cue !== "line") throw new Error("jarvis: session=feedback-cue");
        if (!canEngage(s) || s.conversation.kind !== "active" || s.approval.kind !== "none") break;
        if (s.playback.kind !== "idle") break;
        s.playback = { kind: "feedback", gen: s.gen, op: operation(s), source: e.op, cue: "line",
            admission: { kind: "waiting" }, deadline: null, reply: { kind: "none" } };
        break;
    case "tool":
        if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        if (!canPropose(s)) break;
        toolDuration(e);
        wordsSent(s);
        var tool = effect(s, effects, "tool-start", { tool: e.tool, id: e.id });
        s.action = { kind: "running", gen: tool.gen, op: tool.op, tool: e.tool,
            brain: e.op, limit: { kind: "pending", deadline: e.at + e.timeoutMs },
            cancellation: { kind: e.cancellable ? "available" : "unavailable" } };
        holdThinking(s);
        break;
    case "tool-done":
        if (!live(s, e, "action", ["running"])) { stale(s); break; }
        if (["completed", "failed", "unknown"].indexOf(e.outcome) === -1)
            throw new Error("jarvis: session=tool-outcome");
        effect(s, effects, "tool-outcome", { gen: s.action.gen, target: s.action.brain,
            source: s.action.op, tool: s.action.tool, outcome: e.outcome });
        if (s.turn.kind === "thinking" && s.turn.op === s.action.brain) s.turn.deadline = e.at + RESPONSE_TIMEOUT_MS;
        // A key still down was held for the task. A call that lost its
        // microphone beside the task listens again.
        if (besideTask(s) && ["held", "released"].indexOf(s.input.kind) !== -1) s.input = releasedInput(s);
        var change = s.action.cancellation;
        s.action = { kind: "none" };
        activity(s, e.at);
        if (change.kind !== "changed" || !canEngage(s)) break;
        var request = { text: change.text, spoken: true, changed: true };
        if (change.delegation === null) commitUserText(s, effects, request, e.at, e.op);
        else {
            spendRestart(s);
            think(s, effects, Object.assign(request, { delegation: change.delegation }), e.at);
        }
        break;
    // The user changed the running task beyond its card. The task ends first,
    // and only its own end sends the words (tool-done), so no card for them
    // can show while the old task still runs.
    case "task-change":
        if (!live(s, e, "action", ["running"]) || !correctable(s)) { stale(s); break; }
        if (typeof e.text !== "string" || e.text.trim() === "" || e.delegation !== null && typeof e.delegation !== "string")
            throw new Error("jarvis: session=task-change");
        cancelTurn(s, effects, e.at);
        requestToolCancel(s, effects);
        s.action.cancellation = { kind: "changed", text: e.text, delegation: e.delegation };
        // The key can be down again when the words are judged.
        if (s.input.kind === "held") s.input = releasedInput(s);
        activity(s, e.at);
        break;
    case "approval":
        var offer = e.purpose === "question";
        if (offer) {
            if (e.gen !== s.gen || relayRefusal(s, true) !== null || s.engine.kind === "duplex"
                    || s.voiceMute.kind === "on" || e.timeoutMs < APPROVAL_TIMEOUT_MS || s.cue.kind !== "none") break;
            s.input = { kind: "released" };
            closeCapture(s, effects);
            cancelTurn(s, effects, e.at);
        } else if (!live(s, e, "turn", ["thinking"])) { stale(s); break; }
        if (!canPropose(s)) break;
        toolDuration(e);
        wordsSent(s);
        var purpose = e.purpose === "release" ? "release" : "action";
        if (offer) purpose = "question";
        // A line that plays finishes: the card waits beside it, and the
        // answer's capture opens once playback is idle (captureWanted).
        var hold = effect(s, effects, "approval-show", { id: e.id, digest: e.digest, purpose: purpose });
        // A request a saved key can cover offers Always allow, unchecked,
        // with the line that names what the key covers.
        var grantable = !offer && e.grantable === true && typeof e.label === "string" && e.label !== "";
        s.approval = { kind: "held", purpose: purpose, gen: hold.gen, op: hold.op, id: e.id, digest: e.digest,
            deadline: e.at + (offer ? e.timeoutMs : APPROVAL_TIMEOUT_MS), shownAt: null, physical: e.physical,
            text: e.text, tool: e.tool, timeoutMs: e.timeoutMs, cancellable: e.cancellable,
            brain: offer ? hold.op : e.op, grantable: grantable, always: false, pressNeeded: false, label: grantable ? e.label : "",
            verb: purpose === "action" ? e.verb ?? "Confirm" : "Confirm", details: e.details ?? "", destructive: purpose === "action" && e.destructive === true };
        // The held request has its own full interval. The scheduler selects
        // that interval, then thinking gets a fresh interval after a decision.
        if (offer) {
            s.approval.recordingClosed = false;
            s.approval.played = false;
            s.approval.playedAt = s.approval.since = null;
            break;
        }
        s.turn.deadline = s.approval.deadline + RESPONSE_TIMEOUT_MS;
        announceRelease(s, e.at);
        break;
    case "question-ready":
        // Audio's close receipt alone cannot prove the core's independent
        // recorder is idle. The engine reads that state after capture closes.
        if (s.approval.purpose !== "question" || !live(s, e, "approval", ["held"]) || s.capture.kind !== "closed"
                || e.id !== s.approval.id || e.digest !== s.approval.digest) { stale(s); break; }
        s.approval.recordingClosed = true;
        break;
    case "shown":
        if (!live(s, e, "approval", ["held"])) { stale(s); break; }
        if (e.id !== s.approval.id) { stale(s); break; }
        if (s.approval.shownAt === null) s.approval.shownAt = e.at;
        break;
    // The card's Always allow box, for this hold alone; any accepted answer,
    // a key, a button or the voice, carries it. As with an answer, a box set
    // before the card was drawn for APPROVAL_DRAW_MS counts for nothing.
    case "always":
        if (typeof e.always !== "boolean") throw new Error("jarvis: session=always");
        if (s.approval.kind !== "held" || e.gen !== s.approval.gen || e.id !== s.approval.id
                || e.digest !== s.approval.digest || !s.approval.grantable
                || s.approval.shownAt === null || e.at - s.approval.shownAt < APPROVAL_DRAW_MS) { stale(s); break; }
        s.approval.always = e.always;
        break;
    case "approval-cancel":
        // A No on the question needs the same proof as a Yes. Plain cancel
        // also carries withdrawal when the shell loses the presented card.
        if (s.approval.purpose !== "question" || e.source === undefined) {
            if (s.approval.kind !== "held" || e.id !== s.approval.id || e.gen !== s.approval.gen
                    || e.source === "voice" && (e.op !== s.approval.op || e.digest !== s.approval.digest)) { stale(s); break; }
            if (s.approval.purpose !== "question") s.input = releasedInput(s);
            dropApproval(s, effects, "cancel", e.at);
            activity(s, e.at);
            closeCapture(s, effects);
            break;
        }
        // fall through
    case "confirm": {
        var approval = s.approval;
        var reason = approval.kind !== "held" ? (expiredApproval !== null ? "expired" : "no-hold")
            : e.gen !== approval.gen || e.id !== approval.id || e.digest !== approval.digest ? "identity"
            : e.source === "voice" && e.op !== approval.op ? "identity"
            : ["key", "button", "voice"].indexOf(e.source) === -1 ? "source"
            : approval.shownAt === null || e.at - approval.shownAt < APPROVAL_DRAW_MS ? "early"
            : approval.purpose === "question" && (!approval.played || s.input.kind !== "released" || s.capture.kind !== "closed"
                || (approval.since !== null) !== (e.source === "voice")
                || e.source === "voice" && e.beganAt < approval.since) ? "voice-timing"
            : e.source === "voice" && approval.physical ? "voice-physical"
            : e.source === "voice" && (!Number.isFinite(e.beganAt) || !Number.isFinite(e.idleAt)
                || e.beganAt < approval.shownAt || e.beganAt > e.at
                || e.idleAt < 0 || e.beganAt - e.idleAt < VOICE_QUIET_MS
                || s.playback.kind !== "idle") ? "voice-timing" : null;
        if (reason !== null) {
            // Clear the box only for the call that owns this answer.
            // A late voice transcript can still carry the previous hold.
            var matched = approval.kind === "held" && reason !== "identity";
            if (matched) {
                s.approval.always = false;
                if (e.source === "voice" && approval.physical) s.approval.pressNeeded = true;
            }
            effect(s, effects, "confirm-refused", { reason: reason, id: e.id,
                gen: matched ? approval.gen : s.gen, target: matched ? approval.brain : null,
                purpose: matched ? approval.purpose : "action" });
            break;
        }
        s.approval = { kind: "none" };
        if (s.turn.kind === "thinking") s.turn.deadline = e.at + RESPONSE_TIMEOUT_MS;
        s.input = releasedInput(s);
        activity(s, e.at);
        closeCapture(s, effects);
        if (approval.purpose === "question") {
            effect(s, effects, "release-confirmed", { id: approval.id, purpose: approval.purpose,
                target: approval.op, confirmed: e.source, answer: e.type === "confirm" ? "yes" : "no" });
            break;
        }
        if (approval.purpose === "release") {
            effect(s, effects, "release-confirmed", { id: approval.id, target: approval.brain, confirmed: e.source,
                always: approval.always });
            break;
        }
        var accepted = effect(s, effects, "tool-start", { tool: approval.tool,
            id: approval.id, confirmed: e.source, always: approval.always });
        s.action = { kind: "running", gen: accepted.gen, op: accepted.op, tool: approval.tool,
            brain: approval.brain, limit: { kind: "pending", deadline: e.at + approval.timeoutMs },
            cancellation: { kind: approval.cancellable ? "available" : "unavailable" } };
        holdThinking(s);
        break;
    }
    case "speak":
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        wordsSent(s);
        // New output after an interruption answers new input.
        if (s.conversation.kind === "interrupted") s.conversation = { kind: "active", purpose: s.conversation.purpose };
        s.speech.reply = { kind: "waiting" };
        activity(s, e.at);
        break;
    // The voice holds words no reply carries yet, or has dropped them. A
    // waiting reply's own audio already holds the speaker.
    case "speech-due":
        if (typeof e.due !== "boolean") throw new Error("jarvis: session=speech-due");
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        if (e.due) wordsSent(s);
        if (e.retired !== undefined) {
            // Unclaimed audio was discarded. Cancel a player that was
            // admitted but has not acquired its old source; a handed source
            // drains to EOF and retains its player until then.
            s.speech.reply = { kind: "none" };
            if (e.retired === "unclaimed" && s.playback.kind === "playing" && s.playback.source === e.op)
                flushPlayback(s, effects);
        } else if (e.due && s.speech.reply.kind === "none") s.speech.reply = { kind: "due" };
        else if (!e.due && s.speech.reply.kind === "due") s.speech.reply = { kind: "none" };
        break;
    case "transcript":
        // The duplex session captions both speakers; a chained thinking turn
        // captions only the words it released for speech.
        if (!live(s, e, "speech", ["open"]) && !(e.role === "assistant" && live(s, e, "turn", ["thinking"]))) {
            stale(s);
            break;
        }
        effect(s, effects, "transcript", { role: e.role, text: e.text, stage: e.stage, rev: e.rev,
            origin: e.item !== undefined ? nativeOrigin(s, e.item) : null,
            source: previewConversation(s) || (s.turn.kind === "thinking" && s.turn.op === e.op && s.turn.origin === "preview")
                ? "preview" : "conversation" });
        if (String(e.text).trim() !== "") activity(s, e.at);
        break;
    case "input-silent":
    case "input-sound":
        if (!live(s, e, "capture", ["open"])) { stale(s); break; }
        if (typeof e.device !== "string" || e.device === "") throw new Error("jarvis: session=input-device");
        // A short gap in steady noise is no pause: the report stands until
        // the words go or the call closes, so its button never flickers. A
        // cloud voice's words can also be none at all; a gap then ends it.
        if (s.sound.kind === "unbroken" && (s.engine.kind !== "duplex" || wordsWait(s))) break;
        s.sound = e.type === "input-silent" ? { kind: "silent", device: e.device } : { kind: "none" };
        break;
    // Audio's level gate or the voice's owner has found no pause that sends
    // the words: a reading the overlay words, never a fault. Sound beside
    // words that went holds nothing back.
    case "input-unbroken":
        if (!live(s, e, "capture", ["open"])) { stale(s); break; }
        if (s.turn.kind === "thinking" && !wordsWait(s)) break;
        if (s.sound.kind !== "unbroken") s.sound = { kind: "unbroken", deadline: e.at + UNBROKEN_CLOSE_MS };
        break;
    // The engine's wait for a pause: `on` shortly before the words go, off
    // when the user speaks or speaks on, `sent` when the wait is over.
    case "input-sending":
        if (typeof e.on !== "boolean" || e.on && e.sent === true) throw new Error("jarvis: session=input-sending");
        if (s.sent.kind === "waiting" && e.sent === true && e.gen === s.gen && e.op === s.sent.source) {
            // No words came of the recording Send closed.
            if (!s.sent.began) s.sent = { kind: "none" };
            break;
        }
        if (!live(s, e, "capture", ["open"]) || s.capture.mode !== "conversation") { stale(s); break; }
        // Words beside a screen task hold back neither its Stop nor its limit.
        if (correctable(s)) break;
        if (s.engine.kind === "dictation" && s.turn.kind === "collecting" && e.on && e.draft) {
            var collection = s.turn.op;
            think(s, effects, { text: e.draft, spoken: true, draft: true }, e.at);
            s.turn.origin = collection;
        } else if (!e.on && s.turn.kind === "thinking" && typeof s.turn.origin === "number" && s.turn.origin !== s.turn.op) {
            var resumed = s.turn.origin;
            cancelTurn(s, effects, e.at);
            s.turn = { kind: "collecting", gen: s.gen, op: resumed, partial: "", heard: true, deadline: null };
        }
        if (e.sent === true) wordsSent(s);
        else s.sending = { kind: e.on ? "soon" : s.engine.kind === "duplex" ? "held" : "none" };
        break;
    case "send":
        if (canSend(s)) finishInput(s, effects, e.at);
        break;
    case "speech-input-ended":
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        if (typeof e.empty !== "boolean") throw new Error("jarvis: session=input-ended");
        // Recognition can precede either finishing gesture. Automatic input
        // loses this evidence when its recorder closes, even across replies.
        if ((s.input.kind === "held" || s.input.kind === "conversation") && ["opening", "open"].indexOf(s.capture.kind) !== -1
                && s.capture.op === e.capture && !e.empty) {
            s.input.heard = true;
            activity(s, e.at);
            break;
        }
        if (s.input.kind !== "finishing-input" || s.input.source !== e.capture) { stale(s); break; }
        if (e.empty) emptyInput(s, effects, e.at);
        else { awaitAnswer(s, e.capture); activity(s, e.at); }
        break;
    case "speech-input-discarded":
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        if (s.input.kind === "finishing-input" && s.input.source === e.capture) {
            s.input = releasedInput(s);
            activity(s, e.at);
        } else if (s.sent.kind === "waiting" && s.sent.source === e.capture) {
            // A turn on the words recognized before the loss still answers.
            if (!s.sent.began) s.sent = { kind: "none" };
        } else if (["opening", "open"].indexOf(s.capture.kind) !== -1 && s.capture.op === e.capture) {
            // The old recorder has committed audio but cannot get its
            // result. Repeat on a fresh recorder under the same call.
            s.input = releasedInput(s);
            closeCapture(s, effects);
        } else stale(s);
        break;
    case "speech-idle":
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        if (previewConversation(s)) {
            end(s, effects, e.at, "preview", false);
            break;
        }
        // Session owns the shared quiet deadline; a provider idle event
        // cannot shorten it or close a still-open conversation.
        break;
    case "speech-failed":
        if (!live(s, e, "speech", ["open"])) { stale(s); break; }
        if (!restartAnswer(e.restart)) throw new Error("jarvis: session=speech-failed");
        // A failed engine has already released its session.
        s.speech = { kind: "closed" };
        // Only duplex speech opens this port; a brain's failure has its own
        // event even under duplex. Keep the origin, not a guess from net=.
        failConversation(s, effects, e, { kind: "voice-connection", reason: e.reason });
        break;
    case "deadline":
        if (live(s, e, "turn", ["collecting", "thinking", "cancelling"])
                || live(s, e, "check", ["waiting", "recording", "finishing"])
                || live(s, e, "playback", ["playing", "feedback"])
                || live(s, e, "approval", ["held"]) || live(s, e, "action", ["running"])
                || live(s, e, "quiet", ["waiting"]) || s.sound.kind === "unbroken" && live(s, e, "capture", ["open"]))
            expire(s, effects, e.at, restartFor);
        else stale(s);
        break;
    }
    reconcile(s, effects, e.at);
    // The brain's time counts from the send, not while words wait.
    if (s.turn.kind === "thinking") {
        if (wordsWait(s)) s.turn.deadline = null;
        else if (s.turn.deadline === null) s.turn.deadline = e.at + RESPONSE_TIMEOUT_MS;
    }
    return talk === undefined ? { state: s, effects: effects } : { state: s, effects: effects, talk: talk };
}

// The state wire contains this exact record. This table is its sole region
// shape definition; both endpoints use it through JarvisProtocol.
var REGIONS = {
    gate: { down: "reason", up: "" }, voiceMute: { off: "", on: "" },
    capture: { closed: "", opening: "gen op mode", open: "gen op mode", closing: "gen op" },
    turn: { none: "", collecting: "gen op partial heard deadline", thinking: "gen op origin deadline", cancelling: "gen op deadline" },
    brain: { closed: "", acquired: "gen op" },
    playback: { idle: "", playing: "gen op source interruptible admission deadline",
        feedback: "gen op source cue admission deadline reply", flushing: "gen op reply" },
    action: { none: "", running: "gen op tool brain limit cancellation" }, cue: { none: "", pending: "cue" },
    approval: { none: "", held: "purpose gen op id digest deadline shownAt physical text tool timeoutMs cancellable brain grantable always label verb details destructive pressNeeded" },
    fault: { none: "", error: "reason category", "voice-connection": "reason category" }, conversation: { ended: "", active: "purpose", interrupted: "purpose" },
    history: { current: "epoch", reset: "epoch reason" }, forwardWait: { none: "", waiting: "" },
    input: { released: "", held: "since heard", conversation: "heard", check: "", "finishing-input": "source" }, sent: { none: "", waiting: "source began" },
    quiet: { none: "", waiting: "gen op deadline" }, sound: { none: "", silent: "device", unbroken: "deadline" }, sending: { none: "", held: "", soon: "" },
    indicator: { gone: "", shown: "" }, barIndicator: { gone: "", present: "gen", listening: "gen" },
    visibility: { shown: "", showing: "", hidden: "" }, duplex: { half: "", full: "" },
    engine: { chained: "", dictation: "", duplex: "" }, speech: { closed: "", open: "gen op reply" },
    restart: { none: "", restarted: "category", spent: "" },
    check: { unavailable: "", kept: "result device", ready: "", again: "", waiting: "gen op deadline", recording: "gen op deadline", finishing: "gen op deadline", done: "result device", failed: "reason device" }
};

function exact(value, names) {
    return value !== null && typeof value === "object" && !Array.isArray(value)
        && Object.keys(value).sort().join(",") === names.slice().sort().join(",");
}

function validate(s) {
    if (!exact(s, Object.keys(REGIONS).concat(["gen", "nextOp", "stale", "stops", "settings", "toggleAt", "checkSource", "failures"]))) return false;
    if (!Array.isArray(s.failures) || s.failures.some(function (key) {
        return typeof key !== "string" || key.split(":").length !== 2 || !/^(brain|speech|capture|collect|playback)-failed:/.test(key)
            || FAULT_CATEGORIES.indexOf(key.split(":")[1]) === -1;
    }) || s.failures.length !== new Set(s.failures).size) return false;
    if (s.checkSource !== null && typeof s.checkSource !== "string") return false;
    for (var name of ["gen", "nextOp", "stale", "stops"])
        if (!Number.isSafeInteger(s[name]) || s[name] < (name === "nextOp" ? 1 : 0)) return false;
    if (s.settings === null || typeof s.settings !== "object" || Array.isArray(s.settings)) return false;
    if (s.toggleAt !== null && (!Number.isFinite(s.toggleAt) || s.toggleAt < 0)) return false;
    for (var region of Object.keys(REGIONS)) {
        var r = s[region];
        if (r === null || !Object.prototype.hasOwnProperty.call(REGIONS[region], r.kind)) return false;
        var fields = REGIONS[region][r.kind] === "" ? [] : REGIONS[region][r.kind].split(" ");
        if (region === "approval" && r.kind === "held" && r.purpose === "question")
            fields.push("recordingClosed", "played", "playedAt", "since");
        if (!exact(r, ["kind"].concat(fields))) return false;
        for (var f of fields) {
            if (["gen", "op", "brain", "source", "epoch"].indexOf(f) !== -1) {
                if (!Number.isSafeInteger(r[f]) || r[f] < (["op", "brain", "source"].indexOf(f) !== -1 ? 1 : 0)) return false;
            } else if (f === "device") {
                if (r[f] !== null && typeof r[f] !== "string") return false;
            } else if (f === "played") {
                if (typeof r.played !== "boolean" || r.played !== (r.playedAt !== null)) return false;
            } else if (f === "playedAt" || f === "since") {
                if (r.purpose === "question" && r[f] === null) continue;
                if (!Number.isFinite(r[f]) || r[f] < 0) return false;
            } else if (f === "deadline" || f === "shownAt") {
                if (f === "deadline" && r[f] === null && (region === "playback" || r.kind === "collecting" || r.kind === "thinking")) continue;
                if (!(f === "shownAt" && r[f] === null) && (!Number.isFinite(r[f]) || r[f] < 0)) return false;
            } else if (f === "timeoutMs") {
                if (!Number.isFinite(r[f]) || r[f] <= 0) return false;
            } else if (f === "origin") {
                if (r.origin !== "preview" && !turnOrigin(r.origin)) return false;
            } else if (["interruptible", "physical", "cancellable", "heard", "grantable", "always", "destructive", "pressNeeded", "recordingClosed", "began"].indexOf(f) !== -1) {
                if (typeof r[f] !== "boolean") return false;
            } else if (f === "cancellation") {
                if (r[f] !== null && r[f].kind === "changed") {
                    if (!exact(r[f], ["kind", "text", "delegation"]) || typeof r[f].text !== "string"
                            || r[f].delegation !== null && typeof r[f].delegation !== "string") return false;
                } else if (!exact(r[f], ["kind"]) || ["available", "unavailable", "requested"].indexOf(r[f].kind) === -1) return false;
            } else if (f === "admission") {
                if (!exact(r[f], ["kind"]) || ["waiting", "started"].indexOf(r[f].kind) === -1) return false;
            } else if (f === "reply") {
                if (region === "playback" && r[f] && r[f].kind === "waiting") {
                    if (!exact(r[f], ["kind", "gen", "source", "interruptible", "deadline"])
                            || !Number.isSafeInteger(r[f].gen) || r[f].gen < 0
                            || !Number.isSafeInteger(r[f].source) || r[f].source < 1
                            || typeof r[f].interruptible !== "boolean"
                            || (r[f].deadline !== null && (!Number.isFinite(r[f].deadline) || r[f].deadline < 0))) return false;
                    continue;
                }
                if (!exact(r[f], ["kind"]) || ["none", "waiting", "due"].indexOf(r[f].kind) === -1) return false;
                if (region === "playback" && r[f].kind !== "none") return false;
            } else if (f === "limit") {
                if (r[f] === null || typeof r[f] !== "object") return false;
                if (!exact(r[f], r[f].kind === "pending" ? ["kind", "deadline"] : ["kind"])) return false;
                if (["pending", "expired"].indexOf(r[f].kind) === -1) return false;
                if (r[f].kind === "pending" && (!Number.isFinite(r[f].deadline) || r[f].deadline < 0)) return false;
            } else if (typeof r[f] !== "string") return false;
        }
        if (region === "approval" && r.kind === "held" && ["action", "release", "question"].indexOf(r.purpose) === -1) return false;
        if (region === "approval" && r.purpose === "question" && (r.grantable || r.always || r.destructive || r.cancellable
                || r.tool !== "question" || r.brain !== r.op || r.played && (!r.recordingClosed || r.shownAt === null))) return false;
        if (region === "approval" && r.kind === "held" && (r.label.length > GRANT_LINE_MAX || (r.label !== "") !== r.grantable
                || !/^[^\x00-\x1f\x7f]{1,60}$/.test(r.verb) || r.purpose === "release" && r.destructive)) return false;
        if (region === "conversation" && r.kind !== "ended" && ["conversation", "preview"].indexOf(r.purpose) === -1) return false;
        if (region === "history" && r.kind === "reset" && ["requested", "turn-limit"].indexOf(r.reason) === -1) return false;
        if (region === "capture" && fields.indexOf("mode") !== -1
                && ["hold", "conversation", "check"].indexOf(r.mode) === -1) return false;
        if (region === "sound" && r.kind === "silent" && (typeof r.device !== "string" || r.device === "")) return false;
        if (region === "check" && (r.kind === "done" || r.kind === "kept") && ["ready", "silent", "not-heard"].indexOf(r.result) === -1) return false;
        if (region === "playback" && r.kind === "feedback" && ["start", "stop", "line"].indexOf(r.cue) === -1) return false;
        if (region === "cue" && r.kind === "pending" && ["start", "stop"].indexOf(r.cue) === -1) return false;
        if (region === "restart" && r.kind === "restarted" && FAULT_CATEGORIES.indexOf(r.category) === -1) return false;
        if (region === "fault" && r.kind !== "none" && FAULT_CATEGORIES.indexOf(r.category) === -1) return false;
        if (region === "gate" && r.kind === "down"
                && ["starting", "unconfigured", "node", "lock-unknown", "locked"].indexOf(r.reason) === -1) return false;
    }
    return true;
}
