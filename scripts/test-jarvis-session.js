#!/usr/bin/env node
// Pure Session contracts. All time is injected; no process, socket or audio
// device exists here. Callbacks use the identity of the production owner.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");
const { SessionRunner, unavailable } = require("../shell/plugins/vgs.jarvis/backend/session-runner.js");
const TaskVoice = require("../shell/plugins/vgs.jarvis/backend/TaskVoice.js");
const file = path.resolve(__dirname, "../shell/plugins/vgs.jarvis/Session.js");
const Session = load(file);
const Composer = load(path.resolve(__dirname, "../shell/plugins/vgs.jarvis/Composer.js"));
const copy = value => JSON.parse(JSON.stringify(value));
const event = (type, at = 10, extra = {}) => ({ type, at, ...(type === "indicator" ? { bar: "gone" } : {}), ...extra });
const snapshot = (extra = {}) => ({ type: "snapshot", at: 0, locked: false, configured: true,
    engine: "chained", settings: {}, ...extra });
const callback = (type, owner, at = 20, extra = {}) => event(type, at, {
    gen: owner.gen, op: owner.op, ...extra });
const step = (logic, state, input, restartFor = () => STOPPED) => copy(logic.reduce(state,
    input.type === "indicator" ? { gen: state.gen, ...input } : input, restartFor));
const kinds = result => result.effects.map(effect => effect.kind);
const has = (result, kind) => kinds(result).includes(kind);
const LOST = 'device-lost target="fixture.mic" from=default microphones=0[]';
// The engine's restart answers a brain-failed event carries (ChainedEngine's
// cause table): one it may restart, one it may not.
const RESTART = { kind: "restart", category: "connection" };
const STOPPED = { kind: "none", category: "account" };
const failure = (s, at, restart, reason = "net=request") => callback("brain-failed", s.turn, at, { reason, restart });
const record = (r, kind) => r.effects.filter(e => e.kind === kind);
function assertNoConversationCue(s) {
    assert.deepEqual(s.cue, { kind: "none" });
    assert.notEqual(s.playback.cue, "start");
    assert.notEqual(s.playback.cue, "stop");
}
function ready(logic, settings = {}, engine = "chained") {
    let s = step(logic, logic.initial(), snapshot({ settings, engine })).state;
    return step(logic, s, event("indicator", 1, { shown: true })).state;
}
function listening(logic, holdToTalk = true, engine = "chained", settings = {}) {
    let s = ready(logic, { ...settings, holdToTalk }, engine);
    s = step(logic, s, event("talk-down")).state;
    if (s.playback.kind === "feedback") s = step(logic, s, callback("played", s.playback, 11)).state;
    return step(logic, s, callback("capture-opened", s.capture, 20)).state;
}
function thinking(logic, holdToTalk = true) {
    let s = listening(logic, holdToTalk);
    s = step(logic, s, callback("final", s.turn, 30, { text: "test" })).state;
    return step(logic, s, callback("capture-closed", s.capture, 31)).state;
}
function speaking(logic, holdToTalk = true) {
    const s = thinking(logic, holdToTalk);
    return step(logic, s, callback("play", s.turn, 40, { interruptible: true })).state;
}
function between(logic) {
    const s = thinking(logic);
    return step(logic, s, callback("brain-done", s.turn, 40)).state;
}
function acting(logic, cancellable = true) {
    const s = thinking(logic);
    return step(logic, s, callback("tool", s.turn, 40, {
        tool: "fixture", id: "tool", timeoutMs: 100, cancellable })).state;
}
function held(logic, physical = true, purpose = "action") {
    const s = thinking(logic);
    return step(logic, s, callback("approval", s.turn, 40, { id: "held", digest: "a".repeat(64), purpose,
        physical, text: "Fixture", tool: "fixture", timeoutMs: 100, cancellable: true })).state;
}
function confirm(logic, s, at, extra = {}) {
    return step(logic, s, callback("confirm", s.approval, at, {
        id: s.approval.id, digest: s.approval.digest, source: "key", ...extra }));
}
function duplexListening(logic, holdToTalk = true) { return listening(logic, holdToTalk, "duplex"); }
function hiddenListening(logic, engine = "chained") {
    let s = listening(logic, true, engine);
    s = step(logic, s, event("indicator", 21, { shown: true, bar: "listening" })).state;
    s = step(logic, s, event("hide", 22)).state;
    return step(logic, s, event("indicator", 23, { shown: false, bar: "listening" })).state;
}
function echoListening(logic) {
    const s = duplexListening(logic, false);
    return step(logic, s, snapshot({ at: 21, engine: "duplex", settings: s.settings, echoCancel: true })).state;
}
function duplexReleased(logic) {
    let s = duplexListening(logic);
    const capture = s.capture.op;
    s = step(logic, s, event("talk-up", 610)).state;
    s = step(logic, s, callback("capture-closed", s.capture, 611, { speech: true })).state;
    return step(logic, s, callback("speech-input-ended", s.speech, 611, {capture, empty: false})).state;
}
function duplexSpeaking(logic) {
    const s = duplexReleased(logic);
    return step(logic, s, callback("speak", s.speech, 612)).state;
}
function duplexThinking(logic) {
    const s = duplexReleased(logic);
    return step(logic, s, callback("delegation", s.speech, 612, { id: "request", text: "context" })).state;
}
// The step that starts a confirmed screen task, or TOOL, in a running turn.
function correctable(logic, holdToTalk, engine, tool = "screen.task") {
    let s;
    if (engine === "duplex") {
        s = duplexListening(logic, holdToTalk);
        if (holdToTalk) s = duplexThinking(logic);
        else s = step(logic, s, callback("delegation", s.speech, 30, { id: "request", text: "test" })).state;
    } else {
        s = listening(logic, holdToTalk, engine);
        s = step(logic, s, callback("final", s.turn, 30, { text: "test" })).state;
        s = step(logic, s, callback("capture-closed", s.capture, 31)).state;
    }
    return step(logic, s, callback("tool", s.turn, engine === "duplex" && holdToTalk ? 620 : 40, { tool, id: "tool", timeoutMs: 125500, cancellable: true }));
}
function lineReply(logic) {
    let s = thinking(logic);
    s = step(logic, s, callback("feedback", s.turn, 40, { cue: "line" })).state;
    return step(logic, s, callback("play", s.turn, 41, { interruptible: true })).state;
}
// A typed request over a playing voice preview flushes the preview, and the
// new turn's reply waits behind that flush.
function pendingReply(logic) {
    let s = ready(logic);
    s = step(logic, s, event("preview", 30, { voice: "fixture" })).state;
    s = step(logic, s, callback("play", s.turn, 31, { interruptible: true })).state;
    s = step(logic, s, event("say", 32, { text: "hello" })).state;
    return step(logic, s, callback("play", s.turn, 42, { interruptible: true })).state;
}

// The question uses the existing approval effects. Its answer never reaches
// the brain or tool executor, including a No from the card or recorder.
function question(logic, seed = between(logic), timeoutMs = 180000) {
    return step(logic, seed, event("approval", 50, { gen: seed.gen, purpose: "question",
        id: "11111111-1111-4111-8111-111111111111", digest: "a".repeat(64), text: "Pay the bill?",
        tool: "question", timeoutMs, physical: false, cancellable: false, grantable: false })).state;
}
function idleQuestion(logic, s, at = 90, extra = {}) {
    return step(logic, s, callback("question-ready", s.approval, at, {
        id: s.approval.id, digest: s.approval.digest, ...extra })).state;
}
function drawnQuestion(logic, seed) {
    const s = idleQuestion(logic, question(logic, seed));
    return step(logic, s, callback("shown", s.approval, 100, { id: s.approval.id })).state;
}
function spokenQuestion(logic) {
    const s = drawnQuestion(logic);
    const playing = step(logic, s, callback("deadline", s.approval, 800)).state;
    return step(logic, playing, callback("played", playing.playback, 900)).state;
}
function answer(logic, s, type, extra = {}, at = 2500) {
    return step(logic, s, callback(type, s.approval, at, {
        id: s.approval.id, digest: s.approval.digest, source: "button", ...extra }));
}
const table = [
    ["question-clock", logic => {
        let at = 100;
        let timer;
        const plays = [];
        const ports = unavailable();
        ports.playback.start = e => plays.push(e.source);
        const runner = new SessionRunner(logic, ports, {
            now: () => at, set: (fn, ms) => (timer = { fn, due: at + ms }), clear: () => { timer = null; }
        }, () => {});
        runner.state = question(logic);
        const hold = runner.state.approval;
        runner.dispatch(callback("shown", hold, at, { id: hold.id }));
        assert.equal(timer.due, hold.deadline, "a pending core recording cannot spin the review timer");
        runner.dispatch(callback("question-ready", hold, at, { id: hold.id, digest: hold.digest }));
        assert.equal(timer.due, 800);
        assert.deepEqual(plays, []);
        at = timer.due;
        timer.fn();
        assert.deepEqual(plays, [hold.op]);
        assert.equal(timer.due, hold.deadline);
    }],
    ["question-presentation", logic => {
        const listeningNow = listening(logic, false);
        const offered = question(logic, listeningNow);
        assert.equal(offered.approval.purpose, "question");
        assert.equal(offered.capture.kind, "closing");
        assert.equal(offered.turn.kind, "none");
        assert.equal(offered.approval.deadline, 180050);
        assert.equal(offered.approval.grantable, false);
        assert.equal(logic.validate(offered), true);
        const stale = step(logic, offered, callback("shown", offered.approval, 100, { id: "previous" })).state;
        assert.equal(stale.approval.shownAt, null);
        const unshown = step(logic, stale, callback("capture-closed", stale.capture, 801));
        assert.equal(has(unshown, "playback-start"), false);
        const drawn = step(logic, offered, callback("shown", offered.approval, 100, { id: offered.approval.id })).state;
        assert.equal(idleQuestion(logic, drawn, 110).approval.recordingClosed, false, "Audio must close first");
        const closed = step(logic, drawn, callback("capture-closed", drawn.capture, 799));
        assert.equal(has(closed, "playback-start"), false);
        for (const wrong of [{}, { op: 1 }, { id: "other" }, { digest: "b".repeat(64) }, { gen: drawn.gen - 1 }]) {
            const pending = Object.keys(wrong).length ? idleQuestion(logic, closed.state, 800, wrong) : closed.state;
            assert.equal(has(step(logic, pending, callback("deadline", drawn.approval, 801)), "playback-start"), false);
        }
        const idle = idleQuestion(logic, closed.state, 799);
        const playing = step(logic, idle, callback("deadline", drawn.approval, 800));
        assert.equal(playing.state.playback.cue, "line");
        assert.deepEqual(record(playing, "playback-start").map(e => e.source), [offered.approval.op]);
        assert.equal(has(playing, "capture-open"), false);
        const stalePlay = step(logic, playing.state, callback("played", playing.state.playback, 900, { op: 1 }));
        assert.equal(stalePlay.state.approval.played, false);
        const played = step(logic, playing.state, callback("played", playing.state.playback, 900));
        assert.equal(played.state.approval.played, true);
        assert.equal(has(played, "capture-open"), false, "no continuous reopening");
        const resumed = answer(logic, played.state, "confirm");
        assert.equal(resumed.state.capture.mode, "conversation", "toggle mode resumes after a decision");
        assert.equal(has(answer(logic, played.state, "approval-cancel", { source: undefined }), "capture-open"), false);
        assert.equal(has(step(logic, played.state, event("stop", 1000)), "capture-open"), false);
        assert.equal(has(step(logic, played.state, callback("deadline", offered.approval, offered.approval.deadline)), "capture-open"), false);
        const short = question(logic, between(logic), 60500);
        const late = step(logic, short, callback("shown", short.approval, 600, { id: short.approval.id }));
        assert.equal(late.state.approval.kind, "none");
        const reviewed = step(logic, idleQuestion(logic, short), callback("shown", short.approval, 100, { id: short.approval.id })).state;
        assert.equal(has(step(logic, reviewed, callback("deadline", reviewed.approval, 800)), "playback-start"), false);
        for (const busy of [thinking(logic), acting(logic), speaking(logic), held(logic), listening(logic)])
            assert.deepEqual(question(logic, busy).approval, busy.approval);
    }],
    ["question-press", logic => {
        const s = spokenQuestion(logic);
        assert.equal(logic.validate(s), true);
        assert.equal(has(step(logic, s, event("say", 1200, { text: "yes" })), "brain-send"), false);
        for (const [type, expected] of [["confirm", "yes"], ["approval-cancel", "no"]]) for (const source of ["key", "button"]) {
            const r = answer(logic, s, type, { source });
            assert.equal(r.state.approval.kind, "none");
            assert.equal(r.state.action.kind, "none");
            assert.deepEqual(record(r, "release-confirmed").map(e => [e.answer, e.confirmed, e.target, e.purpose]),
                [[expected, source, s.approval.op, "question"]]);
            assert.equal(has(step(logic, r.state, callback(type, s.approval, 2501, {
                id: s.approval.id, digest: s.approval.digest, source })), "release-confirmed"), false);
            for (const wrong of [{ id: "other" }, { digest: "b".repeat(64) }, { gen: s.gen - 1 }])
                assert.equal(has(answer(logic, s, type, { source, ...wrong }), "release-confirmed"), false);
            assert.equal(has(answer(logic, drawnQuestion(logic), type, { source }), "release-confirmed"), false);
            assert.equal(has(answer(logic, s, type, { source }, s.approval.deadline), "release-confirmed"), false);
        }
        const cancel = answer(logic, s, "approval-cancel", { source: undefined, digest: undefined });
        assert.equal(has(cancel, "approval-ended"), true);
        assert.equal(has(cancel, "release-confirmed"), false);
    }],
    ["question-recording", logic => {
        const shown = drawnQuestion(logic);
        const playing = step(logic, shown, callback("deadline", shown.approval, 800)).state;
        const played = spokenQuestion(logic);
        for (const [s, at] of [[shown, 200], [playing, 801], [played, 1899]]) {
            const tooSoon = step(logic, s, event("talk-down", at));
            assert.equal(tooSoon.talk.outcome, "refused");
            assert.equal(tooSoon.state.input.kind, "released");
            assert.equal(has(tooSoon, "capture-open"), false);
        }
        const started = step(logic, played, event("talk-down", 1900));
        assert.equal(started.state.input.kind, "held");
        assert.deepEqual(record(started, "capture-open").map(e => e.mode), ["hold"]);
        assert.equal(has(started, "collect"), false);
        const open = step(logic, started.state, callback("capture-opened", started.state.capture, 1901)).state;
        const lost = step(logic, open, event("indicator", 1950, { shown: false }));
        assert.equal(lost.state.approval.kind, "none");
        assert.equal(has(lost, "capture-close"), true);
        const closing = step(logic, open, event("talk-up", 2200)).state;
        const closed = step(logic, closing, callback("capture-closed", closing.capture, 2300)).state;
        assert.equal(closed.capture.kind, "closed");
        assert.equal(step(logic, closed, event("talk-down", 2400)).talk.outcome, "refused");
        for (const [type, expected] of [["confirm", "yes"], ["approval-cancel", "no"]]) {
            const voice = { source: "voice", beganAt: 1900, idleAt: 900 };
            for (const before of [played, open, closing]) {
                assert.equal(has(answer(logic, before, type, voice), "release-confirmed"), false);
                if (before !== played) assert.equal(has(answer(logic, before, type), "release-confirmed"), false);
            }
            for (const wrong of [{ op: 1 }, { beganAt: 1899 }, { idleAt: 901 }])
                assert.equal(has(answer(logic, closed, type, { ...voice, ...wrong }), "release-confirmed"), false);
            const result = answer(logic, closed, type, voice);
            assert.deepEqual(record(result, "release-confirmed").map(e => [e.answer, e.confirmed]), [[expected, "voice"]]);
            assert.equal(result.state.approval.kind, "none");
        }
    }],
    ["question-withdrawal", logic => {
        const s = spokenQuestion(logic);
        for (const stop of [event("stop", 1000), event("interrupt", 1000), event("close", 1000),
            snapshot({ at: 1000, locked: true, settings: s.settings }), event("voice-mute", 1000),
            callback("deadline", s.approval, s.approval.deadline),
            callback("approval-input-failed", s.approval, 1000, { id: s.approval.id, digest: s.approval.digest, reason: "speech=question" })]) {
            const r = step(logic, s, stop);
            assert.equal(r.state.approval.kind, "none", stop.type);
            assert.equal(has(r, "approval-ended"), true, stop.type);
            assert.equal(has(r, "release-confirmed"), false, stop.type);
            if (stop.type === "approval-input-failed") assert.equal(r.state.conversation.kind, "active");
        }
        const playing = step(logic, drawnQuestion(logic), callback("deadline", s.approval, 800)).state;
        const lost = answer(logic, playing, "approval-cancel", { source: undefined, digest: undefined });
        assert.equal(has(lost, "playback-flush"), true);
        const late = step(logic, lost.state, callback("played", playing.playback, 2600));
        assert.equal(late.state.approval.kind, "none");
        assert.equal(has(late, "release-confirmed"), false);
    }],
    ["spoken-authority", logic => {
        const text = "Scroll down.";
        const local = listening(logic);
        const duplex = duplexReleased(logic);
        for (const [state, input, spoken] of [
            [local, callback("final", local.turn, 30, { text }), true],
            [duplex, callback("delegation", duplex.speech, 612, { id: "native-request", text }), true],
            [ready(logic), event("say", 30, { text, spoken: true }), undefined]
        ]) {
            const sends = record(step(logic, state, input), "brain-send");
            assert.deepEqual(sends.map(send => [send.text, send.spoken]), [[text, spoken]]);
        }
        const stale = callback("final", local.turn, 30, { text, op: local.turn.op + 1 });
        assert.equal(has(step(logic, local, stale), "brain-send"), false);
    }],
    ["retired-capture-failure", logic => {
        const s = duplexListening(logic, false);
        const failed = step(logic, s, callback("speech-failed", s.speech, 30,
            { reason: "live=input-overflow", restart: RESTART }));
        const cleanup = failed.state.capture;
        assert.equal(cleanup.kind, "closing");
        const late = step(logic, failed.state, callback("capture-failed", cleanup, 31, { reason: "provider-disconnected" }));
        assert.equal(late.state.gen, failed.state.gen, "old cleanup cannot restart the successor");
        assert.equal(late.state.fault.kind, "none");
        assert.equal(late.state.conversation.kind, "active");
        assert.deepEqual(late.state.failures, failed.state.failures);
        assert.equal(record(late, "fault-record").length, 0);
    }],
    ["all-failure-routes", logic => {
        // Audio, LocalSpeech, ElevenLabs and Session's injected deadlines
        // produce these failures. The engine's classification is exercised
        // independently by restartTable in test-jarvis-engine.js.
        const rows = [
            ["capture-failed", l => listening(l, false), "capture", "capture-exit-1", "audio"],
            ["collect-failed", l => listening(l, false), "turn", "speech=local-end-timeout", "voice"],
            ["playback-failed", l => speaking(l, false), "playback", "playback-pipe-closed", "audio"],
            ["deadline", l => thinking(l, false), "turn", "thinking-timeout", "slow"],
            ["deadline", l => { const s = speaking(l, false); return step(l, s, callback("brain-done", s.turn, 45)).state; }, "playback", "playback-timeout", "audio"]
        ];
        for (const [type, seed, region, reason, category] of rows) {
            const s = seed(logic);
            const at = type === "deadline" ? s[region].deadline : 50;
            for (const kind of ["restart", "none"]) {
                const requested = [];
                const r = step(logic, s, callback(type, s[region], at, { reason }), failed => {
                    requested.push(failed);
                    return { kind, category };
                });
                assert.deepEqual(requested, [reason], type + ": uses the engine's cause judge");
                assert.equal(r.state.conversation.kind, kind === "restart" ? "active" : "ended", reason);
                assert.equal(r.state.fault.kind, kind === "restart" ? "none" : "error", reason);
                assert.deepEqual(record(r, "fault-record").map(e => [e.reason, e.category, e.action]),
                    [[reason, category, kind === "restart" ? "restarted" : "stopped"]]);
                assert.equal(logic.validate(r.state), true);
                if (kind === "restart") assert.equal(r.state.brain.kind, "closed", "the retired generation owns no retained brain");
            }
        }
    }],
    ["restart-per-kind", logic => {
        let s = thinking(logic, false);
        let r = step(logic, s, failure(s, 40, RESTART));
        s = step(logic, r.state, callback("capture-closed", r.state.capture, 41)).state;
        s = step(logic, s, callback("capture-opened", s.capture, 42)).state;
        s = step(logic, s, callback("final", s.turn, 43, { text: "another request" })).state;
        r = step(logic, s, failure(s, 44, { kind: "restart", category: "service" }));
        assert.equal(r.state.fault.kind, "none", "a different kind retains its own allowance");
        assert.deepEqual(r.state.failures, ["brain-failed:connection", "brain-failed:service"]);
        s = step(logic, r.state, callback("capture-closed", r.state.capture, 45)).state;
        s = step(logic, s, callback("capture-opened", s.capture, 46)).state;
        s = step(logic, s, callback("final", s.turn, 47, { text: "repeat failure" })).state;
        r = step(logic, s, failure(s, 48, RESTART));
        assert.equal(r.state.fault.kind, "error", "the first kind cannot retry twice");
        assert.equal(record(r, "fault-record")[0].action, "stopped");
    }],
    ["hidden-admission", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            let s = step(logic, ready(logic, {}, engine), event("hidden", 2)).state;
            const demand = step(logic, s, event("talk-down", 10));
            s = demand.state;
            assert.equal(logic.captureWanted(s), true, "badge demand exists before capture admission");
            assert.equal(has(demand, "capture-open"), false, "an orb alone never admits hidden capture");
            for (const bar of ["gone", "present"]) {
                const refused = step(logic, s, event("indicator", 11, { shown: true, bar }));
                assert.equal(has(refused, "capture-open"), false, bar + ": a listening badge is required");
                assert.equal(refused.state.capture.kind, "closed");
            }
            const admitted = step(logic, s, event("indicator", 12, { shown: false, bar: "listening" }));
            assert.equal(has(admitted, "capture-open"), true, engine + ": badge admits without orb");
            for (const opened of [false, true]) {
                let active = admitted.state;
                if (opened) active = step(logic, active, callback("capture-opened", active.capture, 13)).state;
                const lost = step(logic, active, event("indicator", 14, { shown: true, bar: "gone" }));
                assert.equal(lost.state.capture.kind, "closing", "loss retires opening and open recorders");
                assert.equal(lost.effects.find(e => e.kind === "capture-close").target, active.capture.op);
                assert.deepEqual(lost.state.history, active.history);
                assert.deepEqual(lost.state.conversation, active.conversation);
                assert.equal(lost.state.gen, active.gen);
                const returned = step(logic, lost.state, event("indicator", 15, { shown: false, bar: "listening" }));
                assert.equal(has(returned, "capture-open"), false, "a returned badge cannot bypass retirement");
                const stale = step(logic, returned.state, callback("capture-closed", { ...lost.state.capture, op: active.capture.op }, 16));
                assert.equal(stale.state.capture.kind, "closing");
                const closed = step(logic, stale.state, callback("capture-closed", lost.state.capture, 17));
                assert.equal(has(closed, "capture-open"), true, "only the matching close admits replacement");
            }
            const locked = step(logic, admitted.state, snapshot({ at: 20, settings: admitted.state.settings, engine, locked: true }));
            assert.equal(locked.state.capture.kind, "closing");
            assert.equal(locked.state.visibility.kind, "hidden");
            const oldFrame = step(logic, s, event("indicator", 12, { shown: false, bar: "listening", gen: s.gen - 1 }));
            assert.equal(has(oldFrame, "capture-open"), false, "old generation badge grants nothing");
            assert.equal(oldFrame.state.barIndicator.kind, "gone");
            const next = step(logic, admitted.state, event("new-conversation", 30));
            const cleaned = step(logic, next.state, callback("capture-closed", next.state.capture, 31));
            assert.equal(has(cleaned, "capture-open"), false, "new generation waits for its own badge frame");
        }
    }],
    ["show-handoff", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const hidden = hiddenListening(logic, engine);
            const requested = step(logic, hidden, event("show", 24));
            assert.deepEqual(requested.state.capture, hidden.capture, "Show cannot retire a still-indicated recorder");
            assert.equal(requested.state.visibility.kind, "showing", "the orb has not presented yet");
            assert.equal(logic.validate(requested.state), true);
            assert.equal(logic.phaseOf(requested.state), "listening");
            assert.deepEqual(requested.state.turn, hidden.turn, "Show cannot finalize an utterance");
            assert.deepEqual(requested.effects.map(e => [e.kind, e.hidden]), [["hidden-store", false]]);
            assert.deepEqual(step(logic, requested.state, event("show", 25)).effects, []);
            const waiting = step(logic, requested.state, event("indicator", 25, { shown: false, bar: "listening" }));
            assert.equal(waiting.state.visibility.kind, "showing", "an unpresented orb never completes the handoff");
            assert.deepEqual(waiting.state.capture, hidden.capture);
            const presented = step(logic, waiting.state, event("indicator", 26, { shown: true, bar: "listening" }));
            assert.equal(presented.state.visibility.kind, "shown");
            assert.deepEqual(presented.state.capture, hidden.capture, "the actual orb frame retains the same recorder");
            assert.deepEqual(presented.effects, []);
            const barGone = step(logic, presented.state, event("indicator", 27, { shown: true, bar: "gone" }));
            assert.deepEqual(barGone.state.capture, hidden.capture, "the presented orb now owns admission");
            const orbGone = step(logic, barGone.state, event("indicator", 28, { shown: false, bar: "listening" }));
            assert.equal(orbGone.state.capture.kind, "closing", "shown capture never falls back to the bar");
            for (const bar of ["gone", "present"]) {
                const lost = step(logic, requested.state, event("indicator", 25, { shown: false, bar }));
                assert.equal(lost.state.capture.kind, "closing", bar + ": the handoff needs the real listening frame");
                assert.equal(lost.effects.find(e => e.kind === "capture-close").target, hidden.capture.op);
                const arrived = step(logic, lost.state, event("indicator", 26, { shown: true, bar: "gone" }));
                assert.equal(arrived.state.visibility.kind, "shown");
                assert.equal(has(arrived, "capture-open"), false, "presentation cannot bypass recorder retirement");
                const closed = step(logic, arrived.state, callback("capture-closed", lost.state.capture, 27));
                assert.equal(has(closed, "capture-open"), true);
            }
            const stale = step(logic, requested.state, event("indicator", 25, { shown: true, bar: "listening", gen: hidden.gen - 1 }));
            assert.equal(stale.state.visibility.kind, "showing", "an old orb frame cannot complete the handoff");
            assert.equal(stale.state.capture.kind, "closing");
            const cancelled = step(logic, requested.state, event("hide", 25));
            assert.equal(cancelled.state.visibility.kind, "hidden");
            assert.deepEqual(cancelled.state.capture, hidden.capture);
            const locked = step(logic, requested.state, snapshot({ at: 25, engine, settings: hidden.settings, locked: true }));
            assert.equal(locked.state.capture.kind, "closing");
            assert.equal(locked.state.visibility.kind, "shown", "no capture demand leaves no presentation handoff");
            for (const [name, active] of [["transferring", requested.state], ["transferred", presented.state]]) {
                const ended = step(logic, active, event("lease-ended", 30));
                const close = ended.effects.find(e => e.kind === "capture-close");
                assert.equal(close.gen, hidden.capture.gen, name + ": cleanup retains the acquired recorder's generation");
                assert.equal(close.target, hidden.capture.op);
                assert.equal(ended.state.gen, hidden.gen + 1, "lease loss retires the conversation generation");
                const staleClose = step(logic, ended.state, callback("capture-closed", { ...ended.state.capture, gen: ended.state.gen }, 31));
                assert.equal(staleClose.state.capture.kind, "closing", "the new conversation generation cannot acknowledge old capture cleanup");
                const closed = step(logic, staleClose.state, callback("capture-closed", ended.state.capture, 32));
                assert.equal(closed.state.capture.kind, "closed");
                assert.equal(has(closed, "capture-open"), false, "teardown cannot reopen capture");
            }

            let pending = step(logic, ready(logic, { holdToTalk: true }, engine), event("hidden", 2)).state;
            pending = step(logic, pending, event("indicator", 3, { shown: false })).state;
            pending = step(logic, pending, event("talk-down", 10)).state;
            const lost = step(logic, hidden, event("indicator", 24, { shown: false, bar: "gone" })).state;
            const retired = step(logic, lost, callback("capture-closed", lost.capture, 25)).state;
            for (const [name, unadmitted] of [
                ["no frame", pending],
                ["unbadged frame", step(logic, pending, event("indicator", 11, { shown: false, bar: "present" })).state],
                ["stale badge", step(logic, pending, event("indicator", 11, { shown: false, bar: "listening", gen: pending.gen - 1 })).state],
                ["retiring recorder", lost],
                ["retired recorder", retired]
            ]) {
                assert.equal(logic.captureWanted(unadmitted), true, name + ": input still demands capture");
                const shown = step(logic, unadmitted, event("show", 30));
                assert.equal(shown.state.visibility.kind, "shown", name + ": no admitted bar owner needs transfer");
                assert.deepEqual(shown.state.capture, unadmitted.capture, name + ": Show grants no capture");
                assert.deepEqual(shown.state.conversation, unadmitted.conversation);
                assert.deepEqual(shown.state.input, unadmitted.input);
                assert.deepEqual(shown.state.turn, unadmitted.turn);
                assert.deepEqual(shown.effects.map(e => [e.kind, e.hidden]), [["hidden-store", false]]);
                const badge = step(logic, shown.state, event("indicator", 31, { shown: false, bar: "listening" }));
                assert.deepEqual(badge.state.capture, unadmitted.capture, name + ": shown capture cannot fall back to a badge");
                const orb = step(logic, badge.state, event("indicator", 32, { shown: true, bar: "gone" }));
                if (unadmitted.capture.kind === "closing") {
                    assert.deepEqual(orb.state.capture, unadmitted.capture, name + ": the orb waits for recorder retirement");
                    const closed = step(logic, orb.state, callback("capture-closed", orb.state.capture, 33));
                    assert.equal(has(closed, "capture-open"), true);
                } else assert.equal(has(orb, "capture-open"), true, name + ": only the presented orb admits capture");
            }
        }
    }],
    ["hidden-choice", logic => {
        const base = ready(logic);
        assert.equal(logic.hideRefusal(base), "indicator");
        assert.equal(step(logic, base, event("hide", 2)).state.visibility.kind, "shown");
        let s = step(logic, base, event("indicator", 2, { shown: true, bar: "present" })).state;
        const hidden = step(logic, s, event("hide", 3));
        assert.equal(hidden.state.visibility.kind, "hidden");
        assert.deepEqual(hidden.effects.map(e => [e.kind, e.hidden]), [["hidden-store", true]]);
        assert.deepEqual({ ...hidden.state, visibility: s.visibility, nextOp: s.nextOp }, s, "Hide changes only its held choice");
        assert.deepEqual(step(logic, hidden.state, event("hide", 4)).effects, [], "repeated Hide stores nothing");
        const shown = step(logic, hidden.state, event("show", 5));
        assert.equal(shown.state.visibility.kind, "shown");
        assert.deepEqual(shown.effects.map(e => [e.kind, e.hidden]), [["hidden-store", false]]);
        assert.deepEqual(step(logic, shown.state, event("show", 6)).effects, []);
        const restored = step(logic, logic.initial(), event("hidden", 0));
        assert.equal(restored.state.visibility.kind, "hidden");
        assert.deepEqual(restored.effects, [], "restore never writes the record or opens capture");
        for (const type of ["talk-down", "stop", "new-conversation", "voice-mute-toggle", "lease-ended"]) {
            const result = step(logic, hidden.state, event(type, 20));
            assert.equal(result.state.visibility.kind, "hidden", type + ": independent held choice");
            assert.equal(has(result, "hidden-store"), false);
        }
        for (const seed of [speaking(logic), held(logic)]) {
            s = step(logic, seed, event("indicator", 50, { shown: true, bar: "present" })).state;
            const result = step(logic, s, event("hide", 51));
            assert.deepEqual(result.state.playback, s.playback, "hiding leaves speech and its cue ownership");
            assert.deepEqual(result.state.approval, s.approval, "hiding never dismisses a held ask");
            assert.deepEqual(result.state.quiet, s.quiet, "hiding does not refresh quiet lifetime");
        }
    }],
    ["hidden-cues", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            let s = step(logic, ready(logic, { sounds: true }, engine), event("hidden", 2)).state;
            s = step(logic, s, event("voice-mute", 3)).state;
            const opened = step(logic, s, event("talk-down", 10));
            assert.equal(opened.state.playback.cue, "start", engine + ": hidden still plays its start cue");
            assert.equal(has(opened, "capture-open"), false);
            s = step(logic, opened.state, callback("played", opened.state.playback, 11)).state;
            assert.equal(s.capture.kind, "closed", "a cue is no capture indicator");
            s = step(logic, s, event("indicator", 12, { shown: false, bar: "listening" })).state;
            s = step(logic, s, callback("capture-opened", s.capture, 13)).state;
            const quiet = copy(s.quiet), history = copy(s.history);
            const shown = step(logic, s, event("show", 14));
            assert.deepEqual(shown.state.quiet, quiet);
            assert.deepEqual(shown.state.history, history);
            assert.equal(has(shown, "playback-start"), false, "Show plays no cue");
            const closing = step(logic, s, event("close", 400));
            assert.equal(closing.state.visibility.kind, "hidden");
            assert.equal(closing.state.voiceMute.kind, "on");
            const closed = step(logic, closing.state, callback("capture-closed", closing.state.capture, 401));
            assert.equal(closed.state.playback.cue, "stop", engine + ": hidden keeps normal closing cue");
            assert.equal(has(closed, "playback-start"), true);
        }
    }],
    ["history-close", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, false, engine);
            const closed = step(logic, s, event("close", 400));
            assert.equal(closed.state.history.epoch, s.history.epoch + 1, engine + ": closing retires context");
            let next = step(logic, closed.state, callback("capture-closed", closed.state.capture, 401)).state;
            next = step(logic, next, event("talk-down", 700)).state;
            assert.deepEqual(next.history, closed.state.history, engine + ": Talk starts with fresh context");
            assert.ok(next.gen > s.gen);
            assert.equal(next.conversation.kind, "active");
            const quiet = listening(logic, false, engine);
            assert.equal(step(logic, quiet, callback("deadline", quiet.quiet, quiet.quiet.deadline)).state.history.epoch,
                quiet.history.epoch + 1, "quiet expiry retires the brain context");
            for (const boundary of [event("lease-ended", 710), snapshot({ at: 710, engine, settings: { ...next.settings, model: "changed" } })]) {
                const reset = step(logic, next, boundary).state;
                assert.deepEqual(reset.history, { kind: "current", epoch: next.history.epoch + 1 });
            }
        }
    }],
    ["spoken-new-conversation", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, true, engine);
            const input = engine === "duplex" ? callback("delegation", s.speech, 30, { id: "spoken" })
                : callback("final", s.turn, 30);
            const reset = step(logic, s, { ...input, text: " New conversation. " });
            assert.deepEqual(reset.state.history, { kind: "reset", epoch: s.history.epoch + 1, reason: "requested" });
            assert.equal(has(reset, "brain-send"), false);
            assert.ok(has(reset, "brain-reset"));
            const longer = step(logic, s, { ...input, text: "Tell me about a new conversation." });
            assert.ok(has(longer, "brain-send"));
            const current = step(logic, longer.state, callback("continued", longer.state.turn, 31));
            assert.deepEqual(record(current, "call-notice").map(e => e.reason), ["continued"]);
            assert.equal(has(step(logic, reset.state, callback("continued", longer.state.turn, 31)), "call-notice"), false);
        }
    }],
    ["new-conversation", logic => {
        const rows = [
            [ready(logic), false, "released"],
            [listening(logic, false), true, "conversation"],
            [listening(logic, false, "chained", { sounds: true }), true, "conversation"],
            [listening(logic, true), true, "held"],
            [between(logic), true, "released"],
            [speaking(logic), true, "released"],
            [acting(logic), true, "released"],
            [held(logic), true, "released"],
            [duplexListening(logic, false), true, "conversation"],
            [duplexReleased(logic), true, "released"],
            [duplexSpeaking(logic), true, "released"]
        ];
        for (const [s, open, input] of rows) {
            const reset = step(logic, s, event("new-conversation", 1000));
            assert.deepEqual(reset.state.history, { kind: "reset", epoch: s.history.epoch + 1, reason: "requested" });
            assert.equal(reset.state.gen, s.gen + 1);
            assert.equal(reset.state.conversation.kind, open ? "active" : "ended");
            assert.equal(reset.state.input.kind, input);
            assert.equal(reset.state.cue.kind, "none");
            assert.equal(reset.state.fault.kind, "none");
            assert.equal(reset.state.approval.kind, "none");
            assert.equal(reset.effects.filter(e => e.kind === "brain-reset").length, 1);
            assert.equal(has(reset, "capture-open"), false, "old resources close before a reset opens capture");
            assert.equal(has(reset, "playback-start"), false, "reset adds no conversation cue");
            if (s.speech.kind === "open") {
                assert.equal(reset.effects.find(e => e.kind === "speech-close").target, s.speech.op);
                const late = step(logic, reset.state, callback("transcript", s.speech, 1001,
                    { role: "assistant", text: "old", stage: "final", rev: 1 }));
                assert.equal(has(late, "transcript"), false, "old speech cannot repopulate fresh history");
            }
            if (s.turn.kind === "thinking") {
                assert.equal(reset.effects.find(e => e.kind === "brain-cancel").target, s.turn.op);
                assert.equal(reset.effects.find(e => e.kind === "brain-close").target, s.brain.op);
                const late = step(logic, reset.state, callback("brain-done", s.turn, 1001));
                assert.equal(late.state.stale, reset.state.stale + 1);
            }
            if (s.action.kind === "running") assert.equal(has(reset, "tool-cancel"), true);
        }
        const s = listening(logic, false);
        const reset = step(logic, s, event("new-conversation", 1000));
        const cleaned = step(logic, reset.state, callback("capture-closed", reset.state.capture, 1001));
        assert.equal(cleaned.state.capture.kind, "opening", "automatic capture resumes only after old recorder acknowledgment");
        assert.equal(cleaned.effects.find(e => e.kind === "capture-open").gen, reset.state.gen);
    }],
    ["turn-limit-reset", logic => {
        const s = thinking(logic);
        const text = "Keep this attempted message";
        for (const extra of [{}, { gen: s.turn.gen + 1 }, { op: s.turn.op + 1 }]) {
            const result = step(logic, s, callback("conversation-reset", s.turn, 40, { reason: "turn-limit", text, ...extra }));
            const live = Object.keys(extra).length === 0;
            assert.equal(result.state.history.epoch, s.history.epoch + (live ? 1 : 0));
            assert.deepEqual(result.state.turn, s.turn, "the attempted thinking operation survives");
            assert.equal(result.state.gen, s.gen);
            assert.equal(result.state.conversation.kind, "active");
            assert.equal(result.state.fault.kind, "none");
            assert.equal(result.state.cue.kind, "none");
            assert.equal(has(result, "brain-close"), false);
            assert.equal(has(result, "speech-close"), false);
            assert.equal(has(result, "playback-start"), false);
            const transcript = result.effects.find(e => e.kind === "transcript");
            if (live) {
                assert.equal(result.state.history.reason, "turn-limit");
                assert.ok(transcript, "the attempted user message survives the history reset");
                assert.deepEqual([transcript.role, transcript.text, transcript.stage], ["user", text, "final"]);
            } else assert.equal(transcript, undefined);
        }
    }],
    ["default-talk", logic => {
        for (const settings of [{}, { holdToTalk: false }]) {
            const s = ready(logic, settings);
            const pressed = step(logic, s, event("talk-down", 100));
            assert.deepEqual(pressed.talk, { outcome: "started" });
            assert.deepEqual([pressed.state.input.kind, pressed.state.conversation.kind, pressed.state.capture.kind],
                ["conversation", "active", "opening"]);
            const opened = step(logic, pressed.state, callback("capture-opened", pressed.state.capture, 101));
            const released = step(logic, opened.state, event("talk-up", 102));
            assert.deepEqual(released, { state: opened.state, effects: [] }, "default release leaves listening demand");
            assert.deepEqual(step(logic, released.state, event("talk-down", 349)),
                { ...released, talk: { outcome: "refused", reason: "debounce" } }, "repeat inside debounce is inert");
            const again = step(logic, released.state, event("talk-down", 350));
            assert.deepEqual(again.talk, { outcome: "closed" });
            assert.deepEqual([again.state.conversation.kind, again.state.capture.kind], ["ended", "closing"]);
        }
        for (const s of [thinking(logic, false), speaking(logic, false)]) {
            const closed = step(logic, s, event("talk-down", 400));
            assert.deepEqual(closed.talk, { outcome: "closed" });
            assert.equal(closed.state.conversation.kind, "ended", "default Talk closes during reply or work");
            assert.equal(has(closed, "brain-cancel"), true);
            assert.equal(has(closed, "capture-open"), false);
            if (s.playback.kind === "playing") assert.equal(has(closed, "playback-flush"), true);
        }
    }],
    ["press-closes-the-call", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const duplex = engine === "duplex";
            const opening = step(logic, ready(logic, { holdToTalk: false }, engine), event("talk-down", 10)).state;
            const quiet = listening(logic, false, engine);
            const spoken = duplex
                ? step(logic, quiet, callback("speech-input-ended", quiet.speech, 30, { capture: quiet.capture.op, empty: false })).state
                : step(logic, step(logic, quiet, callback("collect-heard", quiet.turn, 30)).state,
                    callback("partial", quiet.turn, 31, { text: "What time" })).state;
            // A cloud voice hands words on while its microphone still records.
            const recording = duplex ? step(logic, spoken, callback("delegation", quiet.speech, 40,
                { id: "first", text: "What time is it?", continuing: true })).state
                : step(logic, spoken, callback("final", quiet.turn, 40, { text: "What time is it?" })).state;
            const thought = duplex ? recording : step(logic, recording, callback("capture-closed", recording.capture, 41)).state;
            const speaks = duplex ? step(logic, thought, callback("speak", thought.speech, 50)).state
                : step(logic, thought, callback("play", thought.turn, 50, { interruptible: true })).state;
            const works = step(logic, thought, callback("tool", thought.turn, 50,
                { tool: "fixture", id: "tool", timeoutMs: 1000, cancellable: true })).state;
            const stopped = step(logic, thought, event("stop", 50)).state;
            for (const [name, s] of Object.entries({ opening, quiet, spoken, recording, thought, speaks, works, stopped })) {
                const where = engine + " " + name;
                assert.notEqual(s.conversation.kind, "ended", where + ": the call is open before the press");
                const pressed = step(logic, s, event("talk-down", 1000));
                assert.deepEqual(pressed.talk, { outcome: "closed" }, where);
                assert.deepEqual([pressed.state.conversation.kind, pressed.state.input.kind], ["ended", "released"], where);
                assert.equal(["opening", "open"].includes(pressed.state.capture.kind), false, where);
                assert.equal(has(pressed, "brain-send"), false, where);
                // Words the recorder or the voice still reports belong to the closed call.
                let late = pressed.state;
                for (const e of duplex ? [
                    callback("speech-input-ended", s.speech, 1001, { capture: s.capture.op ?? 1, empty: false }),
                    callback("delegation", s.speech, 1002, { id: "late", text: "Late words", continuing: true })]
                    : [callback("final", s.turn, 1001, { text: "Late words" })]) {
                    const r = step(logic, late, e);
                    assert.equal(has(r, "brain-send"), false, where + ": late words are dropped");
                    assert.equal(r.state.conversation.kind, "ended", where);
                    late = r.state;
                }
            }
        }
    }],
    ["about-to-send", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, false, engine);
            const near = step(logic, s, callback("input-sending", s.capture, 500, { on: true })).state;
            assert.equal(logic.phaseOf(near), "sending", engine);
            assert.equal(logic.wordsWait(near), true, engine + ": the words and Stop wait for the send");
            assert.equal(logic.validate(near), true);
            const on = step(logic, near, callback("input-sending", near.capture, 900, { on: false })).state;
            assert.equal(logic.phaseOf(on), "listening", engine + ": more speech turns the orb back");
            assert.equal(step(logic, near, event("talk-down", 1000)).state.conversation.kind, "ended");
        }
        const local = listening(logic, false, "dictation");
        const draft = step(logic, local, callback("input-sending", local.capture, 500, { on: true, draft: "What time is it?" }));
        assert.deepEqual([draft.state.turn.kind, draft.state.capture.kind, draft.state.turn.deadline],
            ["thinking", "open", null]);
        assert.equal(has(draft, "brain-send"), true);
        assert.equal(has(draft, "transcript"), false);
        const resumed = step(logic, draft.state, callback("input-sending", local.capture, 900, { on: false }));
        assert.equal(has(resumed, "brain-cancel"), true);
        assert.deepEqual([resumed.state.turn.op, resumed.state.capture.op], [local.turn.op, local.capture.op]);
        const accepted = step(logic, draft.state, callback("final", local.turn, 1250, { text: "What time is it?", agreed: true }));
        assert.equal(has(accepted, "brain-send"), false);
        assert.equal(has(accepted, "transcript"), true);
        assert.equal(accepted.state.capture.kind, "closing");
        const late = step(logic, accepted.state, callback("final", local.turn, 1251, { text: "Late words" }));
        assert.deepEqual(late.effects, []);
        assert.equal(late.state.turn.op, accepted.state.turn.op);
        // A cloud brain already works on the words during the pause.
        const s = duplexListening(logic, false);
        const request = { id: "first", text: "What time is it?", continuing: true };
        const early = step(logic, s, callback("delegation", s.speech, 400, request)).state;
        assert.equal(logic.phaseOf(early), "listening", "work on words that can still grow does not show");
        const near = step(logic, early, callback("input-sending", s.capture, 500, { on: true })).state;
        assert.equal(logic.phaseOf(near), "sending");
        const on = step(logic, near, callback("input-sending", s.capture, 600, { on: false })).state;
        assert.equal(logic.phaseOf(on), "listening");
        assert.equal(logic.canStop(on), true, "the Stop key still stops the early work");
        const sent = step(logic, near, callback("input-sending", s.capture, 1220, { on: false, sent: true })).state;
        assert.deepEqual([logic.phaseOf(sent), logic.wordsWait(sent)], ["thinking", false]);
        // A whole-phrase command and an answer that starts end the wait themselves.
        for (const [type, owner, extra, phase] of [["speak", near.speech, {}, "speaking"], ["speech-due", near.speech, { due: true }, "speaking"],
            ["tool", near.turn, { tool: "fixture", id: "tool", timeoutMs: 1000, cancellable: true }, "acting"]])
            assert.equal(logic.phaseOf(step(logic, near, callback(type, owner, 700, extra)).state), phase, type);
    }],
    ["unbroken-sound", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, false, engine);
            assert.equal(logic.canSend(s), false, engine + ": Send never shows in a call that hears pauses");
            const loud = step(logic, s, callback("input-unbroken", s.capture, 15000)).state;
            assert.equal(logic.canSend(loud), true, engine);
            const sent = step(logic, loud, event("send", 20000)).state;
            assert.deepEqual([sent.conversation.kind, sent.input.kind, sent.capture.kind], ["active", "finishing-input", "closing"], engine);
            assert.deepEqual(step(logic, s, event("send", 20000)).state, s, engine + ": Send does nothing while it is not shown");
            // Noise that falls and rises around the level.
            let swaying = engine === "duplex" ? step(logic, loud, callback("input-sending", s.capture, 15001, { on: false })).state : loud;
            for (const [type, at] of [["input-sound", 16000], ["input-unbroken", 40000], ["input-sound", 41000]]) {
                swaying = step(logic, swaying, callback(type, loud.capture, at, { device: "fixture.mic" })).state;
                assert.equal(logic.canSend(swaying), true, engine + " " + type + ": Send keeps its place");
            }
            const quiet = step(logic, loud, callback("input-sending", loud.capture, 16000, { on: false, sent: true })).state;
            assert.equal(logic.canSend(quiet), false, engine + ": a pause that sends takes Send with it");
            for (const [name, from, at, open] of [["before the limit", loud, 104999, true], ["at the limit", loud, 105000, false],
                ["swaying noise at the limit", swaying, 105000, false],
                ["after a pause", quiet, 105000, true]]) {
                const r = step(logic, from, event("indicator", at, { shown: true }));
                assert.equal(r.state.conversation.kind, open ? "active" : "ended", engine + " " + name);
                assert.equal(has(r, "brain-send"), false, engine + " " + name + ": nothing is sent");
                assert.equal(r.state.fault.kind, "none", engine + " " + name + ": no error");
                assert.deepEqual(record(r, "call-notice").map(e => e.reason), open ? [] : ["unbroken"], engine + " " + name);
            }
        }
    }],
    ["send-in-noise", logic => {
        const loud = s => step(logic, step(logic, s, callback("input-sending", s.capture, 14999, { on: false })).state,
            callback("input-unbroken", s.capture, 15000)).state;
        // The microphone must not hear the noise again before the answer.
        for (const heard of [false, true]) {
            const s = echoListening(logic), source = s.capture.op;
            const words = callback("speech-input-ended", s.speech, 20003, { capture: source, empty: false });
            let r = step(logic, loud(heard ? step(logic, s, { ...words, at: 30 }).state : s), event("send", 20000)).state;
            r = step(logic, r, callback("capture-closed", r.capture, 20001, { speech: true })).state;
            if (!heard) r = step(logic, r, words).state;
            assert.equal(r.capture.kind, "closed", "the microphone waits for the words");
            r = step(logic, r, callback("delegation", s.speech, 20004, { id: "first", text: "What time is it?", continuing: true })).state;
            assert.deepEqual([logic.phaseOf(r), r.capture.kind], ["thinking", "closed"]);
            r = step(logic, r, callback("speech-due", s.speech, 20005, { due: true })).state;
            r = step(logic, r, callback("brain-done", r.turn, 20006)).state;
            assert.equal(r.capture.kind, "closed", "the answer still waits to play");
            r = step(logic, r, callback("speak", s.speech, 20007)).state;
            assert.deepEqual([r.playback.kind, r.capture.kind], ["playing", "closed"]);
            r = step(logic, r, callback("played", r.playback, 20008)).state;
            assert.deepEqual([r.conversation.kind, r.input.kind, r.capture.kind], ["active", "conversation", "opening"]);
        }
        // Noise with no words in it leaves the call open.
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = loud(listening(logic, false, engine));
            let r = step(logic, s, event("send", 20000)).state;
            r = step(logic, r, callback("capture-closed", r.capture, 20001, { speech: true })).state;
            r = step(logic, r, engine === "duplex" ? callback("speech-input-ended", s.speech, 20002, { capture: s.capture.op, empty: true })
                : callback("final", s.turn, 20002, { text: "" })).state;
            assert.deepEqual([r.conversation.kind, r.input.kind, r.capture.kind], ["active", "conversation", "opening"], engine);
        }
        const s = echoListening(logic), source = s.capture.op;
        const earlier = step(logic, s, callback("speech-input-ended", s.speech, 30, { capture: source, empty: false })).state;
        let r = step(logic, loud(earlier), event("send", 20000)).state;
        r = step(logic, r, callback("capture-closed", r.capture, 20001, { speech: true })).state;
        assert.deepEqual([r.sent.kind, r.capture.kind, logic.phaseOf(r), logic.canStop(r)], ["waiting", "closed", "thinking", true]);
        const discarded = step(logic, r, callback("speech-input-discarded", s.speech, 20002, { capture: source })).state;
        assert.equal(discarded.capture.kind, "opening", "lost words listen again");
        assert.deepEqual([step(logic, r, event("stop", 20002)).state.capture.kind], ["opening"], "Stop listens again");
        r = step(logic, r, event("input-sending", 20002, { gen: s.gen, op: source, on: false, sent: true })).state;
        assert.deepEqual([r.sent.kind, r.capture.kind], ["none", "opening"], "a wait that ends without words listens again");
        // A failure that restarts opens the call again, as without Send.
        const waiting = loud(listening(logic, false, "dictation"));
        r = step(logic, waiting, event("send", 20000)).state;
        r = step(logic, r, callback("capture-closed", r.capture, 20001)).state;
        r = step(logic, r, callback("collect-failed", waiting.turn, 21000, { reason: "speech=dictation-timeout" }), () => RESTART).state;
        assert.deepEqual([r.conversation.kind, r.capture.kind, r.fault.kind], ["active", "opening", "none"]);
        // Words of an earlier request and noise that holds none.
        const quiet = step(logic, earlier, callback("input-unbroken", s.capture, 15000)).state;
        r = step(logic, quiet, event("send", 20000)).state;
        r = step(logic, r, callback("capture-closed", r.capture, 20001, { speech: true })).state;
        assert.equal(r.capture.kind, "opening", "Send over no waiting words listens again");
    }],
    ["send-over-a-running-turn", logic => {
        // The words before the noise already run when Send goes; the rest
        // replaces their turn.
        const s = duplexListening(logic, false), source = s.capture.op;
        const words = (state, at, id) => step(logic, step(logic, state, callback("speech-input-ended", s.speech, at, { capture: source, empty: false })).state,
            callback("delegation", s.speech, at, { id, text: "Open the browser " + id, continuing: true })).state;
        const loud = step(logic, words(s, 1000, "a"), callback("input-unbroken", s.capture, 16000)).state;
        const send = state => {
            const r = step(logic, state, event("send", 20000)).state;
            return step(logic, r, callback("capture-closed", r.capture, 20001, { speech: true })).state;
        };
        let r = step(logic, send(loud), event("interrupt", 20600, { preserveInput: true })).state;
        assert.deepEqual([r.turn.kind, r.capture.kind, logic.phaseOf(r)], ["none", "closed", "thinking"], "an interrupt opens no microphone");
        r = step(logic, r, callback("delegation", s.speech, 20600, { id: "b", text: "Open the browser and the news", continuing: true })).state;
        assert.deepEqual([r.turn.kind, r.capture.kind], ["thinking", "closed"], "the longer request keeps its answer");
        const sent = r;
        assert.equal(step(logic, sent, callback("brain-done", sent.turn, 21000)).state.capture.kind, "opening", "a finished turn listens again");
        const failed = step(logic, sent, callback("brain-failed", sent.turn, 21000, { reason: "net=request", restart: { kind: "restart", category: "connection" } })).state;
        assert.deepEqual([failed.conversation.kind, failed.capture.kind], ["active", "opening"], "a failure that restarts listens again");
        // Every answer of a card leaves the wait to the end of the turn.
        const id = "card", digest = "a".repeat(64);
        const card = step(logic, step(logic, sent, callback("approval", sent.turn, 22000, { id, digest, purpose: "action", physical: false,
            text: "Fixture", tool: "fixture", timeoutMs: 1000, cancellable: true })).state, event("indicator", 22000, { shown: true })).state;
        const shown = step(logic, card, callback("shown", card.approval, 22010, { id })).state;
        const answer = { id, digest };
        const talking = step(logic, shown, event("talk-down", 23500)).state;
        assert.deepEqual([talking.input.kind, talking.capture.kind], ["held", "opening"], "Talk still records the card's answer");
        const spoken = step(logic, talking, callback("capture-opened", talking.capture, 23510)).state;
        for (const [name, state, e] of [["yes", shown, callback("confirm", shown.approval, 24000, { ...answer, source: "button" })],
            ["no", shown, callback("approval-cancel", shown.approval, 24000, answer)],
            ["timeout", shown, callback("deadline", shown.approval, 82000)],
            ["spoken yes", spoken, callback("confirm", spoken.approval, 24500, { ...answer, source: "voice", beganAt: 24000, idleAt: 0 })]]) {
            let done = step(logic, state, e).state;
            assert.equal(done.approval.kind, "none", name);
            if (done.capture.kind === "closing") done = step(logic, done, callback("capture-closed", done.capture, e.at + 1, { speech: true })).state;
            assert.equal(done.capture.kind, "closed", name + " opens no microphone");
            assert.equal(done.turn.kind, "thinking", name);
        }
    }],
    ["thinking-limit-starts-at-the-send", logic => {
        const s = duplexListening(logic, false);
        const early = step(logic, s, callback("delegation", s.speech, 1000, { id: "a", text: "Open the browser", continuing: true })).state;
        assert.equal(logic.validate(early), true);
        const loud = step(logic, early, callback("input-unbroken", s.capture, 16000)).state;
        const late = step(logic, loud, event("indicator", 105999, { shown: true })).state;
        assert.deepEqual([late.conversation.kind, late.turn.kind, logic.canSend(late)], ["active", "thinking", true], "waiting words never run out of time");
        const limit = step(logic, late, event("indicator", 106000, { shown: true }));
        assert.deepEqual([limit.state.conversation.kind, record(limit, "call-notice").length], ["ended", 1]);
        const sent = step(logic, early, callback("input-sending", s.capture, 40000, { on: false, sent: true })).state;
        assert.equal(sent.turn.deadline, 100000, "the brain has its full time from the send");
        const button = step(logic, loud, event("send", 50000)).state;
        assert.equal(button.turn.deadline, 110000);
        // Noise beside words that went offers nothing to send, until the
        // engine says it holds the answer back.
        const beside = step(logic, sent, callback("input-unbroken", s.capture, 56000)).state;
        assert.deepEqual([logic.phaseOf(beside), logic.canSend(beside), logic.offersStop(beside), beside.sound.kind], ["thinking", false, true, "none"]);
        const again = step(logic, step(logic, sent, callback("input-sending", s.capture, 56000, { on: false })).state,
            callback("input-unbroken", s.capture, 56000)).state;
        assert.deepEqual([logic.phaseOf(again), logic.canSend(again), logic.offersStop(again)], ["listening", true, false]);
    }],
    ["default-turns", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            let s = listening(logic, false, engine, { sounds: true });
            assertNoConversationCue(s);
            const gen = s.gen;
            if (engine === "duplex") s = step(logic, s, callback("speak", s.speech, 30)).state;
            else s = step(logic, s, callback("final", s.turn, 30, { text: "first" })).state;
            assertNoConversationCue(s);
            s = step(logic, s, callback("capture-closed", s.capture, 31)).state;
            assertNoConversationCue(s);
            if (engine !== "duplex") {
                s = step(logic, s, callback("play", s.turn, 40, { interruptible: true })).state;
                if (s.capture.kind === "closing") s = step(logic, s, callback("capture-closed", s.capture, 41)).state;
                s = step(logic, s, callback("brain-done", s.turn, 42)).state;
            }
            s = step(logic, s, callback("played", s.playback, 43)).state;
            assert.deepEqual([s.conversation.kind, s.input.kind, s.capture.kind, s.gen],
                ["active", "conversation", "opening", gen], engine + ": reply completion listens again");
            assertNoConversationCue(s);
        }
    }],
    ["hold-start-without-cue", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = ready(logic, { holdToTalk: true, sounds: true }, engine);
            const started = step(logic, s, event("talk-down"));
            assertNoConversationCue(started.state);
            assert.equal(has(started, "playback-start"), false, engine);
            assert.equal(started.effects.find(e => e.kind === "capture-open")?.mode, "hold", engine);
        }
    }],
    ["hold-release", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, true, engine, { sounds: true });
            assert.deepEqual(s.input, { kind: "held", since: 10, heard: false }, "new hold has no native nonempty result");
            assert.deepEqual(step(logic, s, event("talk-down", 21)),
                { state: s, effects: [], talk: { outcome: "refused", reason: "held" } }, "held repeat is inert");
            const released = step(logic, s, event("talk-up", 610));
            assert.deepEqual([released.state.input.kind, released.state.capture.kind, released.state.conversation.kind, released.state.gen],
                ["finishing-input", "closing", "active", s.gen], engine + ": release waits for its final");
            assert.equal(logic.indicatorWanted(released.state), true, "open conversation retains orb");
            assertNoConversationCue(released.state);
            assert.equal(has(released, "speech-close"), false);
            assert.deepEqual(step(logic, released.state, event("talk-up", 611)), { state: released.state, effects: [] });
            let closed = step(logic, released.state, callback("capture-closed", released.state.capture, 612, { speech: true })).state;
            assertNoConversationCue(closed);
            closed = engine === "duplex" ? step(logic, closed, callback("speak", closed.speech, 613)).state
                : step(logic, closed, callback("final", closed.turn, 613, { text: "held words" })).state;
            if (engine !== "duplex") closed = step(logic, closed, callback("play", closed.turn, 614, { interruptible: true })).state;
            assert.equal(closed.playback.kind, "playing", "reply proceeds after release");
            closed = step(logic, closed, callback("played", closed.playback, 615)).state;
            assert.equal(closed.capture.kind, "closed", "checked release keeps microphone closed after reply");
            assert.equal(closed.conversation.kind, "active");
            assertNoConversationCue(closed);
        }
        const idle = ready(logic, { holdToTalk: true });
        assert.deepEqual(step(logic, idle, event("talk-up")), { state: idle, effects: [] }, "release alone grants no hold");
    }],
    ["hold-bounce", logic => {
        const held = listening(logic, true);
        const finishing = step(logic, held, event("talk-up", 40)).state;
        const bounce = { outcome: "refused", reason: "debounce" };
        assert.deepEqual(step(logic, finishing, event("talk-down", 41)), {state: finishing, effects: [], talk: bounce});
        const ended = step(logic, finishing, callback("final", finishing.turn, 42, {text: ""})).state;
        assert.deepEqual(step(logic, ended, event("talk-down", 43)), {state: ended, effects: [], talk: bounce});
        assert.equal(step(logic, ended, event("talk-down", 260)).state.conversation.kind, "active");
    }],
    ["talk-after-lock", logic => {
        const before = listening(logic, false);
        const gate = (at, locked) => snapshot({ at, locked, settings: before.settings });
        const locked = step(logic, before, gate(21, true)).state;
        assert.deepEqual(locked.history, before.history);
        const stale = step(logic, locked, event("indicator", 22, { shown: true, gen: before.gen })).state;
        const unlocked = step(logic, stale, gate(23, false)).state;
        const pressed = step(logic, unlocked, event("talk-down", 24));
        assert.deepEqual(pressed.talk, { outcome: "started" });
        assert.equal(logic.talkWait(pressed.state), "capture-closing");
        const retired = step(logic, pressed.state, callback("capture-closed", locked.capture, 25));
        assert.equal(has(retired, "capture-open"), false);
        assert.equal(logic.talkWait(retired.state), "orb");
        const frame = step(logic, retired.state, event("indicator", 26, { shown: true }));
        assert.equal(has(frame, "capture-open"), true);
        assert.equal(logic.talkWait(frame.state), "capture-opening");
        assert.equal(logic.talkWait(step(logic, frame.state, callback("capture-opened", frame.state.capture, 27)).state), null);
    }],
    ["lock-after-quiet", logic => {
        const initial = copy(logic.initial());
        const first = step(logic, initial, snapshot({ locked: true })).state;
        assert.deepEqual(first.history, initial.history);
        const s = listening(logic, false, "chained", { sounds: true });
        const quiet = step(logic, s, callback("deadline", s.quiet, s.quiet.deadline)).state;
        assert.equal(quiet.conversation.kind, "ended");
        assert.equal(quiet.playback.cue, "stop");
        const lock = snapshot({ at: s.quiet.deadline + 1, locked: true, settings: s.settings });
        const locked = step(logic, quiet, lock);
        assert.deepEqual(locked.state.history, quiet.history);
        assert.equal(locked.state.playback.kind, "flushing");
        assert.equal(record(locked, "playback-flush").length, 1);
        const repeated = step(logic, locked.state, { ...lock, at: lock.at + 1 });
        assert.deepEqual(repeated.state, locked.state);
        assert.deepEqual(repeated.effects, []);
    }],
    ["talk-indicator-timeout", logic => {
        for (const hidden of [false, true]) {
            let s = step(logic, logic.initial(), snapshot()).state;
            if (hidden) s = step(logic, s, event("hidden", 1)).state;
            s = step(logic, s, event("talk-down", 10)).state;
            assert.equal(logic.talkWait(s), hidden ? "bar" : "orb");
            const timeout = event("talk-timeout", 3010, { gen: s.gen });
            const failed = step(logic, s, timeout);
            assert.deepEqual(failed.state.fault, { kind: "error", category: "audio", reason: "capture-indicator-timeout" });
            assert.equal(failed.state.conversation.kind, "ended");
            const retry = step(logic, failed.state, event("talk-down", 3020)).state;
            const late = step(logic, retry, { ...timeout, at: 3030 });
            assert.equal(late.state.conversation.kind, "active");
            assert.equal(late.state.fault.kind, "none");
            const shown = step(logic, s, event("indicator", 20, { shown: !hidden, bar: hidden ? "listening" : "gone" })).state;
            assert.equal(step(logic, shown, timeout).state.capture.kind, "opening");
        }
    }],
    ["hold-interrupt", logic => {
        for (const s of [speaking(logic), duplexSpeaking(logic)]) {
            const r = step(logic, s, event("talk-down", 700));
            assert.deepEqual([r.state.conversation.kind, r.state.input.kind, r.state.gen], ["active", "held", s.gen]);
            assert.equal(has(r, "playback-flush"), true);
            assert.equal(has(r, "capture-open"), false, "capture waits for flush and cancel acknowledgments");
            let next = step(logic, r.state, callback("flushed", r.state.playback, 701)).state;
            if (next.turn.kind === "cancelling") next = step(logic, next, callback("cancelled", next.turn, 702)).state;
            assert.equal(next.capture.kind, "opening");
            if (s.engine.kind === "duplex") assert.equal(r.effects.find(e => e.kind === "speech-flush").target, s.speech.op);
        }
    }],
    ["silent-tap-before-capture", logic => {
        let s = step(logic, logic.initial(), snapshot({ settings: { holdToTalk: true, sounds: true } })).state;
        s = step(logic, s, event("talk-down")).state;
        const early = step(logic, s, event("talk-up", 11));
        assert.equal(early.state.conversation.kind, "ended", "tap before a presented indicator closes");
        assertNoConversationCue(early.state);
        const shown = step(logic, early.state, event("indicator", 12, { shown: true }));
        assert.equal(has(shown, "capture-open") || has(shown, "playback-start"), false);
    }],
    ["silent-tap-local", logic => {
        for (const engine of ["chained", "dictation"]) for (const text of ["", "spoken words"]) for (const at of [100, 1000]) {
            const s = listening(logic, true, engine, { sounds: true });
            const tapped = step(logic, s, event("talk-up", at));
            assert.deepEqual([tapped.state.input.kind, tapped.state.capture.kind], ["finishing-input", "closing"]);
            assertNoConversationCue(tapped.state);
            const closed = step(logic, tapped.state, callback("capture-closed", tapped.state.capture, at + 1)).state;
            const result = step(logic, closed, callback("final", s.turn, at + 2, { text }));
            assert.equal(result.state.conversation.kind, text === "" ? "ended" : "active");
            assert.equal(has(result, "brain-send"), text !== "");
            assert.equal(result.state.fault.kind, "none");
            assertNoConversationCue(result.state);
        }
    }],
    ["silent-tap-cloud", logic => {
        for (const speech of [false, true]) for (const empty of [false, true]) {
            const s = listening(logic, true, "duplex", { sounds: true });
            let r = step(logic, s, event("talk-up", 400));
            assert.equal(r.state.input.source, s.capture.op, "tap names admitted capture");
            assertNoConversationCue(r.state);
            r = step(logic, r.state, callback("capture-closed", r.state.capture, 401, { speech }));
            assertNoConversationCue(r.state);
            if (!speech) {
                assert.deepEqual([r.state.conversation.kind, r.state.fault.kind], ["ended", "none"], "no committed audio closes normally");
                continue;
            }
            assert.deepEqual([r.state.input.kind, r.state.conversation.kind], ["finishing-input", "active"]);
            const old = step(logic, r.state, callback("speech-input-ended", s.speech, 402, { capture: s.capture.op + 100, empty: true }));
            assert.equal(old.state.input.kind, "finishing-input", "another capture cannot decide this tap");
            assert.equal(old.state.stale, r.state.stale + 1);
            const delayed = step(logic, r.state, callback("speech-idle", s.speech, 60000));
            assert.equal(delayed.state.conversation.kind, "active", "missing captions and provider idle are no empty result");
            const result = step(logic, delayed.state, callback("speech-input-ended", s.speech, 60001, { capture: s.capture.op, empty }));
            assert.equal(result.state.conversation.kind, empty ? "ended" : "active");
            assert.equal(result.state.input.kind, "released");
            assert.equal(result.state.fault.kind, "none");
            assertNoConversationCue(result.state);
        }
    }],
    ["automatic-native-result", logic => {
        const s = echoListening(logic), source = s.capture.op;
        const words = step(logic, s, callback("speech-input-ended", s.speech, 30, { capture: source, empty: false }));
        assert.equal(words.state.input.heard, true);
        const speaking = step(logic, words.state, callback("speak", s.speech, 31)).state;
        assert.equal(speaking.capture.op, source);
        const listened = step(logic, speaking, callback("played", speaking.playback, 32)).state;
        const loud = step(logic, step(logic, listened, callback("input-sending", listened.capture, 398, { on: false })).state,
            callback("input-unbroken", listened.capture, 399)).state;
        const finish = step(logic, loud, event("send", 400));
        assert.deepEqual([finish.state.input, finish.state.capture.kind], [{ kind: "conversation", heard: false }, "closing"]);
        assert.deepEqual(finish.state.sent, { kind: "waiting", source, began: false });
        const fresh = step(logic, echoListening(logic), callback("input-unbroken", s.capture, 399)).state;
        const pending = step(logic, fresh, event("send", 400)).state;
        assert.deepEqual(pending.input, { kind: "finishing-input", source });
        for (const extra of [{ capture: source + 100 }, { gen: s.gen + 1 }, { op: s.speech.op + 1 }]) {
            const stale = step(logic, pending, callback("speech-input-discarded", s.speech, 801, { capture: source, ...extra }));
            assert.deepEqual(stale.state.input, pending.input);
            assert.equal(stale.state.stale, pending.stale + 1);
        }
        const discarded = step(logic, pending, callback("speech-input-discarded", s.speech, 802, { capture: source }));
        assert.deepEqual([discarded.state.input, discarded.state.gen, discarded.state.history],
            [{ kind: "conversation", heard: false }, s.gen, s.history]);
        const repeated = step(logic, discarded.state, callback("capture-closed", pending.capture, 803, { speech: false }));
        assert.equal(repeated.state.capture.kind, "opening", "discard lets the next recorder take the repeated input");
        for (const holdToTalk of [true, false]) {
            const open = duplexListening(logic, holdToTalk);
            const cut = step(logic, open, callback("speech-input-discarded", open.speech, 50, { capture: open.capture.op }));
            assert.deepEqual([cut.state.capture.kind, cut.state.input.kind, cut.state.gen],
                ["closing", holdToTalk ? "released" : "conversation", open.gen]);
            const up = step(logic, cut.state, event("talk-up", 60));
            const ack = step(logic, up.state, callback("capture-closed", up.state.capture, 70, { speech: true }));
            assert.deepEqual([ack.state.conversation.kind, ack.state.capture.kind], ["active", holdToTalk ? "closed" : "opening"]);
        }
    }],
    // Realtime/Gemini report inputEnded once for the original capture op.
    // empty:false is an actual nonempty native transcript, not PCM admission
    // or a caption guess (Realtime/GeminiLive inputResult/reportInput).
    ["cloud-native-result-order", logic => {
        for (const capturePhase of ["opening", "open"]) for (const order of ["before-release", "after-release"]) {
            let s = step(logic, ready(logic, { holdToTalk: true, sounds: true }, "duplex"), event("talk-down")).state;
            if (capturePhase === "open") s = step(logic, s, callback("capture-opened", s.capture, 20)).state;
            const capture = copy(s.capture), speech = copy(s.speech), gen = s.gen;
            assert.deepEqual(s.input, { kind: "held", since: 10, heard: false });
            for (const extra of [{ capture: capture.op + 100 }, { gen: speech.gen + 1 }, { op: speech.op + 100 }]) {
                const old = step(logic, s, callback("speech-input-ended", speech, 25, { capture: capture.op, empty: false, ...extra }));
                assert.equal(old.state.input.heard, false, "another capture or speech owner cannot mark this hold heard");
                assert.equal(old.state.quiet.deadline, s.quiet.deadline);
                assert.equal(old.state.stale, s.stale + 1);
            }
            if (order === "before-release") {
                const heard = step(logic, s, callback("speech-input-ended", speech, 30, { capture: capture.op, empty: false }));
                assert.deepEqual(heard.state.input, { kind: "held", since: 10, heard: true });
                assert.equal(logic.validate(heard.state), true);
                assert.equal(heard.state.quiet.deadline, 30 + 30 * 60 * 1000);
                // A native adapter may delegate in the same event that
                // reports its final transcript, before physical key release.
                const delegated = step(logic, heard.state, callback("delegation", speech, 31, { id: "native-request", text: "spoken request" }));
                assert.equal(delegated.effects.find(e => e.kind === "brain-send").text, "spoken request");
                s = delegated.state;
            }
            const released = step(logic, s, event("talk-up", 100));
            assert.equal(released.state.input.kind, order === "before-release" ? "released" : "finishing-input",
                order + ": a short spoken hold keeps the conversation");
            assert.deepEqual([released.state.conversation.kind, released.state.capture.kind, released.state.gen, released.state.cue.kind],
                ["active", "closing", gen, "none"]);
            assert.equal(released.state.playback.kind, "idle", "short spoken release has no closing tone");
            s = step(logic, released.state, callback("capture-closed", released.state.capture, 101, { speech: true })).state;
            if (order === "after-release") {
                const heard = step(logic, s, callback("speech-input-ended", speech, 102, { capture: capture.op, empty: false }));
                assert.equal(heard.state.input.kind, "released");
                const delegated = step(logic, heard.state, callback("delegation", speech, 103, { id: "native-request", text: "spoken request" }));
                assert.equal(delegated.effects.find(e => e.kind === "brain-send").text, "spoken request");
                s = delegated.state;
            }
            assert.deepEqual([s.conversation.kind, s.capture.kind, s.turn.kind, s.speech.op, s.gen, s.cue.kind],
                ["active", "closed", "thinking", speech.op, gen, "none"], order + ": the native request retains its live conversation");
        }
    }],
    ["tap-failure", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = listening(logic, true, engine);
            const tapped = step(logic, s, event("talk-up", 100)).state;
            const failed = step(logic, tapped, callback("capture-failed", tapped.capture, 101, { reason: "capture=failed" }));
            assert.deepEqual([failed.state.conversation.kind, failed.state.fault.reason], ["ended", "capture=failed"]);
            assert.equal(failed.state.fault.kind, "error", "a real capture failure is not silence");
        }
    }],
    ["control-states", logic => {
        const active = listening(logic);
        for (const name of ["minimize", "restore"])
            assert.throws(() => step(logic, active, event(name, 50)), new RegExp("session=event type=" + name));
        for (const [s, stop, close] of [[logic.initial(), false, false], [ready(logic), false, false],
            [listening(logic), false, true], [between(logic), false, true], [thinking(logic), true, true],
            [speaking(logic), true, true], [held(logic), true, true], [acting(logic), true, true]]) {
            assert.deepEqual([logic.canStop(s), logic.canClose(s)], [stop, close]);
            const closed = step(logic, s, event("close", 52));
            assert.equal(logic.indicatorWanted(closed.state), false, "exit starts before cleanup acknowledges");
            assert.equal(logic.canStop(closed.state) || logic.canClose(closed.state), false);
            assert.deepEqual(step(logic, closed.state, event("close", 53)), {state: closed.state, effects: []});
        }
        const idle = listening(logic, false);
        const stopped = step(logic, idle, event("stop", 50));
        assert.deepEqual(stopped, { state: {...idle, stops: idle.stops + 1}, effects: [] }, "the idle key revokes only its grant");
        const closed = step(logic, idle, event("close", 51));
        assert.equal(closed.state.conversation.kind, "ended");
        const working = step(logic, acting(logic), event("stop", 52));
        assert.equal(logic.canStop(working.state), false, "accepted cancellation is not offered twice");
    }],
    ["stop-retains-conversation", logic => {
        for (const holdToTalk of [false, true]) {
            const recording = listening(logic, holdToTalk);
            const request = step(logic, recording, callback("final", recording.turn, 30, { text: "test" })).state;
            const before = step(logic, request, callback("play", request.turn, 40, { interruptible: true })).state;
            const r = step(logic, before, event("stop", 700));
            assert.deepEqual([r.state.gen, r.state.conversation.kind, r.state.cue.kind], [before.gen, "active", "none"]);
            assert.equal(r.state.conversation.purpose, "conversation", "Stop retains the actual conversation purpose");
            assert.equal(has(r, "brain-cancel"), true);
            assert.equal(has(r, "playback-flush"), true);
            assert.equal(has(r, "brain-close"), false, "Stop preserves conversation owner");
            assert.equal(has(r, "speech-close"), false);
            let s = step(logic, r.state, callback("flushed", r.state.playback, 701)).state;
            s = step(logic, s, callback("cancelled", s.turn, 702)).state;
            assert.deepEqual(s.brain, before.brain, "acknowledged cancellation preserves brain history");
            assert.equal(s.capture.kind, "closing", "the first recorder must still acknowledge closure");
            const retired = s.capture;
            const closed = step(logic, s, callback("capture-closed", retired, 703));
            assert.equal(has(closed, "capture-open"), !holdToTalk, "only automatic capture resumes on the recorder acknowledgment");
            s = closed.state;
            if (!holdToTalk) assert.notEqual(s.capture.op, retired.op, "the new recorder has its own identity");
            assert.equal(s.capture.kind, holdToTalk ? "closed" : "opening");
            assert.equal(logic.indicatorWanted(s), true);
        }
        const s = duplexSpeaking(logic);
        const r = step(logic, s, event("stop", 700));
        assert.equal(r.effects.find(e => e.kind === "speech-flush").target, s.speech.op);
        assert.deepEqual(r.state.speech, { ...s.speech, reply: { kind: "none" } });
    }],
    ["quiet-close", logic => {
        assert.equal(logic.CONVERSATION_QUIET_MS, 30 * 60 * 1000);
        for (const engine of ["chained", "dictation", "duplex"]) for (const hold of [false, true]) {
            let s = listening(logic, hold, engine, { sounds: true });
            const bound = s.quiet.deadline;
            const openedAt = bound - logic.CONVERSATION_QUIET_MS;
            const recorder = s.capture;
            for (const at of [openedAt + 15001, openedAt + 60001, bound - 1]) {
                const early = step(logic, s, callback("deadline", s.quiet, at));
                s = early.state;
                assert.deepEqual([logic.phaseOf(s), s.conversation.kind, s.fault.kind], ["listening", "active", "none"],
                    engine + " stays listening at " + (at - openedAt) + " ms");
                assert.deepEqual(s.capture, recorder, "silence keeps the original recorder open");
                assert.equal(logic.indicatorWanted(s), true);
                assert.equal(s.quiet.deadline, bound, "silence does not extend the quiet deadline");
                assert.deepEqual(early.effects, []);
                assertNoConversationCue(s);
            }
            const r = step(logic, s, callback("deadline", s.quiet, bound));
            assert.deepEqual([r.state.conversation.kind, r.state.fault.kind, r.state.quiet.kind], ["ended", "none", "none"]);
            assert.equal(has(r, "capture-close"), true);
            assert.equal(has(r, "playback-start"), false, "quiet close awaits capture acknowledgment");
            const closed = step(logic, r.state, callback("capture-closed", r.state.capture, bound + 1));
            assert.equal(logic.indicatorWanted(closed.state), false, "the orb closes without waiting for the cue to finish");
            assert.equal(closed.state.playback.cue, "stop", "quiet close has normal closing cue");
            assert.equal(has(closed, "playback-start"), true);
            s = step(logic, closed.state, callback("played", closed.state.playback, bound + 2)).state;
            const repeated = step(logic, s, callback("deadline", r.state.quiet, bound + 3));
            assert.equal(has(repeated, "playback-start"), false, "one close has one cue");
            assert.equal(repeated.state.fault.kind, "none");
        }
    }],
    ["quiet-activity", logic => {
        const listeningState = listening(logic, false);
        for (const [type, text, resets] of [["partial", "heard", true], ["partial", "", false]]) {
            const r = step(logic, listeningState, callback(type, listeningState.turn, 1000, { text }));
            assert.equal(r.state.quiet.deadline, resets ? 1000 + 30 * 60 * 1000 : listeningState.quiet.deadline);
        }
        const cloud = duplexListening(logic, false);
        const rows = [
            [cloud, callback("transcript", cloud.speech, 1000, { role: "user", text: "heard", stage: "partial", rev: 1 }), true],
            [cloud, callback("input-silent", cloud.capture, 1000, { device: "fixture.mic" }), false],
            [cloud, snapshot({ at: 1000, engine: "duplex", settings: cloud.settings }), false],
            [cloud, callback("speech-idle", cloud.speech, 1000), false]
        ];
        for (const [s, e, resets] of rows) {
            const r = step(logic, s, e);
            assert.equal(r.state.quiet.deadline, resets ? 1000 + 30 * 60 * 1000 : s.quiet.deadline, e.type);
        }
        for (const s of [thinking(logic), acting(logic), held(logic), speaking(logic)]) {
            const kept = copy(s);
            // Isolate quiet expiry while each independent owner is still live.
            kept.quiet.deadline = 50;
            const r = step(logic, kept, callback("deadline", kept.quiet, 50));
            assert.equal(r.state.conversation.kind, "active", "work in flight is not quiet");
            assert.equal(r.state.quiet.deadline, 50 + 30 * 60 * 1000);
        }
        const said = step(logic, between(logic), event("say", 1000, { text: "typed" }));
        assert.equal(said.state.quiet.deadline, 1000 + 30 * 60 * 1000);
        const completed = thinking(logic);
        assert.equal(step(logic, completed, callback("brain-done", completed.turn, 1000)).state.quiet.deadline, 1000 + 30 * 60 * 1000,
            "a reply without playback finishes real work");
        const playedState = speaking(logic);
        assert.equal(step(logic, playedState, callback("played", playedState.playback, 1000)).state.quiet.deadline, 1000 + 30 * 60 * 1000);
        const tool = acting(logic);
        assert.equal(step(logic, tool, callback("tool-done", tool.action, 1000, { outcome: "completed" })).state.quiet.deadline, 1000 + 30 * 60 * 1000);
    }],
    ["digital-silence", logic => {
        const s = duplexListening(logic, false);
        const quiet = step(logic, s, callback("input-silent", s.capture, 30, { device: "fixture.mic" }));
        assert.deepEqual(quiet.state.sound, { kind: "silent", device: "fixture.mic" });
        assert.deepEqual([quiet.state.fault.kind, quiet.state.conversation.kind, quiet.state.capture.kind, quiet.state.quiet.deadline],
            ["none", "active", "open", s.quiet.deadline]);
        const loud = step(logic, quiet.state, callback("input-sound", s.capture, 31, { device: "fixture.mic" }));
        assert.deepEqual(loud.state.sound, { kind: "none" });
        const old = step(logic, quiet.state, callback("input-sound", { ...s.capture, op: s.capture.op + 1 }, 32, { device: "other" }));
        assert.deepEqual(old.state.sound, quiet.state.sound, "old capture cannot clear current observation");
        const ended = step(logic, quiet.state, event("close", 400));
        assert.deepEqual(ended.state.sound, { kind: "none" });
    }],
    ["unbroken-input", logic => {
        const s = duplexListening(logic, false);
        const unbroken = step(logic, s, callback("input-unbroken", s.capture, 30, { device: "fixture.mic" }));
        assert.deepEqual(unbroken.state.sound, { kind: "unbroken", deadline: 90030 });
        assert.deepEqual([unbroken.state.fault.kind, unbroken.state.conversation.kind, unbroken.state.capture.kind, unbroken.state.quiet.deadline],
            ["none", "active", "open", s.quiet.deadline], "an input with no pause is a reading: no fault, no close and no activity");
        assert.equal(logic.validate(unbroken.state), true, "the reading travels on the state wire");
        const words = step(logic, unbroken.state, callback("input-sending", s.capture, 30, { on: false })).state;
        assert.equal(logic.canSend(words), true);
        const paused = step(logic, words, callback("input-sound", s.capture, 31, { device: "fixture.mic" }));
        assert.deepEqual(paused.state.sound, unbroken.state.sound, "a gap in the noise leaves the reading");
        const empty = step(logic, unbroken.state, callback("input-sound", s.capture, 31, { device: "fixture.mic" }));
        assert.deepEqual(empty.state.sound, { kind: "none" }, "noise that ends over no words takes the reading with it");
        const old = step(logic, s, callback("input-unbroken", { ...s.capture, op: s.capture.op + 1 }, 32, { device: "other" }));
        assert.deepEqual([old.state.sound, old.state.stale], [s.sound, s.stale + 1], "another capture's report is stale");
        const ended = step(logic, unbroken.state, event("close", 400));
        assert.deepEqual(ended.state.sound, { kind: "none" });
    }],
    ["collection-delay", logic => {
        let s = listening(logic);
        s = step(logic, s, event("talk-up", 610)).state;
        s = step(logic, s, callback("capture-closed", s.capture, 611)).state;
        assert.equal(s.turn.deadline, null, "closed capture has no guessed transcription deadline");
        const bound = 60000;
        const delayed = step(logic, s, callback("deadline", s.turn, bound));
        assert.deepEqual([delayed.state.turn.kind, delayed.state.turn.deadline, delayed.state.fault.kind, delayed.state.conversation.kind],
            ["collecting", null, "none", "active"], "recognizer delay neither invents empty input nor faults");
        const final = step(logic, delayed.state, callback("final", s.turn, bound + 1, { text: "late words" }));
        assert.equal(final.effects.find(e => e.kind === "brain-send").text, "late words");
    }],
    ["indicator-admission", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const s = step(logic, logic.initial(), snapshot({ engine })).state;
            const demand = step(logic, s, event("talk-down"));
            assert.equal(logic.indicatorWanted(s), false);
            assert.equal(logic.indicatorWanted(demand.state), true);
            assert.equal(has(demand, "capture-open"), false);
            const shown = step(logic, demand.state, event("indicator", 11, { shown: true }));
            assert.equal(has(shown, "capture-open"), true);
            assert.equal(has(shown, "collect"), engine !== "duplex");
            const gone = step(logic, shown.state, event("indicator", 12, { shown: false }));
            assert.equal(gone.state.capture.kind, "closing");
            const ended = step(logic, gone.state, event("close", 400)).state;
            const closed = step(logic, ended, callback("capture-closed", ended.capture, 401));
            assert.equal(logic.indicatorWanted(closed.state), false);
        }
        for (const [locked, reason] of [[null, "lock-unknown"], [true, "locked"], [false, "unconfigured"]]) {
            const s = step(logic, logic.initial(), snapshot({ locked, configured: false })).state;
            assert.deepEqual(step(logic, s, event("talk-down")),
                { state: s, effects: [], talk: { outcome: "refused", reason } });
        }
    }],
    ["half-duplex", logic => {
        let s = listening(logic, false);
        s = step(logic, s, callback("final", s.turn, 30, { text: "request" })).state;
        const reply = step(logic, s, callback("play", s.turn, 40, { interruptible: true }));
        assert.deepEqual([reply.state.capture.kind, reply.state.playback.admission.kind], ["closing", "waiting"]);
        assert.equal(has(reply, "playback-start"), false);
        const closed = step(logic, reply.state, callback("capture-closed", reply.state.capture, 41));
        assert.equal(has(closed, "playback-start"), true);
        assert.equal(closed.state.capture.kind, "closed");
        const done = step(logic, closed.state, callback("brain-done", closed.state.turn, 42)).state;
        assert.equal(step(logic, done, callback("played", done.playback, 43)).state.capture.kind, "opening");
        s = duplexListening(logic);
        const waiting = step(logic, s, callback("speak", s.speech, 30));
        assert.deepEqual([waiting.state.speech.reply.kind, waiting.state.playback.kind], ["waiting", "idle"]);
        const released = step(logic, waiting.state, event("talk-up", 610));
        assert.equal(has(released, "playback-start"), false);
        assert.equal(has(step(logic, released.state, callback("capture-closed", released.state.capture, 611, { speech: true })), "playback-start"), true);
    }],
    ["toggle-capture-after-reply", logic => {
        for (const engine of ["chained", "dictation"]) {
            const readyState = ready(logic, { holdToTalk: false }, engine);
            const pressed = step(logic, readyState, event("talk-down"));
            assert.equal(record(pressed, "capture-open").length, 1);
            const opened = step(logic, pressed.state, callback("capture-opened", pressed.state.capture));
            const final = step(logic, opened.state, callback("final", opened.state.turn, 30, { text: "request" }));
            assert.equal(has(final, "brain-send"), true);
            assert.equal(has(final, "capture-open"), false);
            const thinking = step(logic, final.state, callback("capture-closed", final.state.capture, 31));
            assert.equal(thinking.state.turn.kind, "thinking");
            assert.equal(has(thinking, "capture-open"), false, engine + ": thinking leaves the microphone closed");

            const line = step(logic, thinking.state, callback("feedback", thinking.state.turn, 40, { cue: "line" }));
            const quiet = step(logic, line.state, callback("played", line.state.playback, 41));
            assert.equal(has(quiet, "capture-open"), false, engine + ": an acknowledgement is not the reply");
            const reply = step(logic, quiet.state, callback("play", quiet.state.turn, 42, { interruptible: true }));
            const done = step(logic, reply.state, callback("brain-done", reply.state.turn, 43));
            assert.equal(has(done, "capture-open"), false, engine + ": playback still owns audio");
            const played = step(logic, done.state, callback("played", done.state.playback, 44));
            assert.equal(record(played, "capture-open").length, 1);
            assert.equal(has(played, "collect"), true);
        }
    }],
    ["echo-route-admission", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) for (const echoCancel of [false, true]) {
            let s = listening(logic, false, engine);
            s = step(logic, s, snapshot({ at: 21, engine, settings: s.settings, echoCancel })).state;
            if (engine !== "duplex") {
                s = step(logic, s, callback("final", s.turn, 22, { text: "request" })).state;
            }
            const reply = step(logic, s, callback(engine === "duplex" ? "speak" : "play",
                engine === "duplex" ? s.speech : s.turn, 30, { interruptible: true }));
            const full = engine === "duplex" && echoCancel;
            assert.equal(reply.state.duplex.kind, full ? "full" : "half");
            assert.equal(reply.state.capture.kind, full ? "open" : "closing");
            assert.equal(has(reply, "playback-start"), full, engine + ": overlap requires judged cloud route");
            if (full) {
                assert.equal(reply.state.capture.op, s.capture.op, "reply retains the admitted recorder");
                assert.equal(logic.phaseOf(reply.state), "speaking");
            }
        }
    }],
    ["echo-route-loss", logic => {
        const s = echoListening(logic);
        const playing = step(logic, s, callback("speak", s.speech, 30)).state;
        for (const boundary of [snapshot({ at: 31, engine: "duplex", settings: s.settings, echoCancel: false }),
            snapshot({ at: 31, engine: "duplex", settings: s.settings, echoCancel: true, locked: true }),
            event("indicator", 31, { shown: false })]) {
            const lost = step(logic, playing, boundary);
            assert.equal(lost.state.capture.kind, "closing");
            assert.equal(has(lost, "capture-open"), false);
            const staleAck = step(logic, lost.state, callback("capture-closed", { ...lost.state.capture, op: s.capture.op }, 32));
            assert.equal(staleAck.state.capture.kind, "closing", "old recorder callback cannot release a newer close");
            const closed = step(logic, staleAck.state, callback("capture-closed", lost.state.capture, 33));
            assert.equal(closed.state.capture.kind, "closed");
        }
        let waiting = step(logic, playing, event("stop", 31)).state;
        const speech = waiting.speech;
        waiting = step(logic, waiting, callback("speak", speech, 32)).state;
        assert.equal(waiting.playback.kind, "flushing");
        const flushed = step(logic, waiting, callback("flushed", waiting.playback, 33));
        assert.equal(has(flushed, "playback-start"), false, "capture teardown still holds admission");
        const released = step(logic, flushed.state, callback("capture-closed", flushed.state.capture, 34));
        assert.equal(has(released, "playback-start"), true, "new output waits for both owned cleanup acknowledgments");
    }],
    ["echo-route-indicator", logic => {
        let s = step(logic, logic.initial(), snapshot({ engine: "duplex", echoCancel: true })).state;
        const requested = step(logic, s, event("talk-down"));
        assert.equal(has(requested, "capture-open"), false);
        const shown = step(logic, requested.state, event("indicator", 11, { shown: true }));
        assert.equal(has(shown, "capture-open"), true);
        s = step(logic, logic.initial(), snapshot({ engine: "duplex", echoCancel: true, settings: { sounds: true } })).state;
        s = step(logic, s, event("indicator", 1, { shown: true })).state;
        const cue = step(logic, s, event("talk-down", 10));
        assert.equal(cue.state.playback.kind, "feedback");
        assert.equal(cue.state.capture.kind, "closed", "conversation cues remain exclusive under EC");
        assert.equal(has(step(logic, cue.state, callback("played", cue.state.playback, 11)), "capture-open"), true);
    }],
    ["approval-identity", logic => {
        const h = held(logic);
        const s = step(logic, h, callback("shown", h.approval, 50, { id: h.approval.id })).state;
        const earlyVoice = { source: "voice", beganAt: 51, idleAt: 0 };
        for (const [extra, at, reason, pressNeeded = false] of [
            [{ id: "other" }, 750, "identity"], [{ digest: "b".repeat(64) }, 750, "identity"],
            [{ gen: s.gen + 1 }, 750, "identity"], [{ source: "model" }, 750, "source"],
            [{}, 749, "early"], [earlyVoice, 749, "early", true],
            [{ ...earlyVoice, op: s.approval.op + 1 }, 749, "identity"],
            [{ ...earlyVoice, digest: "b".repeat(64) }, 749, "identity"],
            [{ source: "voice", beganAt: 1050, idleAt: 0 }, 1750, "voice-physical", true]
        ]) {
            const r = confirm(logic, s, at, extra);
            assert.equal(r.effects.find(e => e.kind === "confirm-refused")?.reason, reason);
            assert.equal(r.state.approval.pressNeeded, pressNeeded, "the current physical request's spoken Yes shows the press hint");
            assert.equal(has(r, "tool-start"), false);
            assert.equal(r.state.approval.kind, "held");
        }
        const no = { id: s.approval.id, digest: s.approval.digest, source: "voice" };
        const staleNo = step(logic, s, callback("approval-cancel", s.approval, 749, { ...no, digest: "b".repeat(64) }));
        assert.deepEqual(staleNo.state.approval, s.approval, "a stale spoken No leaves the request and hint alone");
        const denied = step(logic, s, callback("approval-cancel", s.approval, 749, no));
        assert.deepEqual(denied.state.approval, { kind: "none" }, "a matching spoken No closes the request");
        assert.equal(has(denied, "tool-start"), false);
        const expired = confirm(logic, s, s.approval.deadline, earlyVoice);
        assert.equal(expired.effects.find(e => e.kind === "confirm-refused")?.reason, "expired");
        assert.deepEqual(expired.state.approval, { kind: "none" });
        assert.equal(has(expired, "tool-start"), false);
        const accepted = confirm(logic, s, 750);
        assert.equal(accepted.state.action.kind, "running");
        assert.equal(accepted.effects.find(e => e.kind === "tool-start").confirmed, "key");
        assert.equal(has(step(logic, accepted.state, callback("confirm", s.approval, 751, { id: s.approval.id,
            digest: s.approval.digest, source: "key" })), "tool-start"), false, "confirmation is single use");
        assert.equal(step(logic, h, callback("shown", h.approval, 50, { id: "wrong" })).state.approval.shownAt, null);
        assert.equal(step(logic, h, callback("approval-cancel", h.approval, 50, { id: "wrong" })).state.approval.kind, "held");
        assert.equal(step(logic, h, callback("approval-cancel", h.approval, 50, { id: h.approval.id })).state.approval.kind, "none");
    }],
    // A card that arrives while Jarvis speaks a line does not cut it: the
    // line plays to its end beside the card, and only then is playback idle.
    ["card-waits-for-line", logic => {
        let s = thinking(logic);
        s = step(logic, s, callback("feedback", s.turn, 40, { cue: "line" })).state;
        assert.equal(s.playback.admission.kind, "started", "the line plays");
        const line = s.playback;
        const asked = step(logic, s, callback("approval", s.turn, 41, { id: "held", digest: "a".repeat(64), purpose: "release",
            physical: false, text: "Let Codex get screen content until this conversation ends?", tool: "release", timeoutMs: 100, cancellable: false, grantable: true }));
        assert.equal(asked.state.approval.kind, "held", "the card shows");
        assert.equal(has(asked, "playback-flush"), false, "the card does not cut the line");
        assert.deepEqual([asked.state.playback.kind, asked.state.playback.op], ["feedback", line.op]);
        const announced = step(logic, asked.state, callback("played", line, 42));
        assert.equal(announced.state.playback.source, asked.state.approval.op, "the hold owns the next line");
        assert.equal(has(announced, "playback-start"), true);
        assert.equal(has(announced, "capture-open"), false);
        const played = step(logic, announced.state, callback("played", announced.state.playback, 43));
        assert.equal(played.state.playback.kind, "idle", "the hold speaks only once");
        assert.equal(played.state.approval.kind, "held", "the card waits beside it");
        const extra = step(logic, played.state, callback("feedback", played.state.turn, 44, { cue: "line" }));
        assert.equal(has(extra, "playback-start"), false, "other lines cannot play through a hold");
        const shown = step(logic, asked.state, callback("shown", asked.state.approval, 42, { id: "held" })).state;
        const approved = confirm(logic, shown, 800).state;
        assert.equal(step(logic, approved, callback("played", line, 801)).state.playback.kind, "idle",
            "a decision during the first line leaves no waiting announcement");
        const accepted = confirm(logic, step(logic, announced.state,
            callback("shown", announced.state.approval, 43, { id: "held" })).state, 800).state;
        const queued = step(logic, accepted, callback("play", accepted.turn, 801, { interruptible: true })).state;
        assert.equal(queued.playback.reply.source, accepted.turn.op, "a quick approval queues the actual reply");
        assert.equal(step(logic, queued, callback("played", queued.playback, 802)).state.playback.kind, "playing");
        const talked = step(logic, asked.state, event("talk-down", 42));
        assert.equal(has(talked, "playback-flush"), true, "a Talk press to answer cuts a line that holds no reply");
        assert.equal(talked.state.approval.kind, "held", "and keeps the card");
        // A reply that plays as the card arrives, or a line a reply waits
        // behind, plays on through a Talk press: cutting it would leave the
        // turn's later words with no player.
        const card = (s, at) => step(logic, s, callback("approval", s.turn, at, { id: "held", digest: "a".repeat(64), purpose: "action",
            physical: false, text: "Fixture", tool: "fixture", timeoutMs: 100, cancellable: true })).state;
        for (const [name, playing] of [["reply", speaking(logic)], ["line holding a reply", lineReply(logic)]]) {
            const before = card(playing, 50);
            const pressed = step(logic, before, event("talk-down", 60));
            assert.equal(has(pressed, "playback-flush"), false, "Talk keeps the playing " + name);
            assert.deepEqual([pressed.state.playback.kind, pressed.state.playback.op], [before.playback.kind, before.playback.op],
                "the " + name + " keeps playing");
        }
    }],
    ["approval-action", logic => {
        const s = thinking(logic);
        for (const [purpose, metadata, expected] of [
            ["action", { verb: "Delete", destructive: true }, ["Delete", true]],
            ["action", { verb: "Open", destructive: false }, ["Open", false]],
            ["release", {}, ["Confirm", false]],
        ]) {
            const { state } = step(logic, s, callback("approval", s.turn, 40, {
                id: "held", digest: "a".repeat(64), purpose, physical: false, text: "Fixture",
                tool: "fixture", timeoutMs: 100, cancellable: true, ...metadata }));
            assert.equal(logic.validate(state), true, "the button metadata crosses the state wire");
            assert.deepEqual([state.approval.verb, state.approval.destructive], expected);
        }
    }],
    // Always allow: the card's box is the hold's alone, with the line that
    // names what its key covers. Every accepted answer, a key, a button or
    // the voice, carries it to the owner that saves the key after its audit.
    // A box set before the card was drawn for APPROVAL_DRAW_MS, or before
    // a refused answer, carries nothing.
    ["always-allow", logic => {
        const line = "Run any command in /" + "f".repeat(180);
        const ask = (purpose, grantable, physical = false) => {
            const t = thinking(logic);
            const h = step(logic, t, callback("approval", t.turn, 40, { id: "held", digest: "a".repeat(64), purpose,
                physical, text: "Fixture", tool: purpose === "release" ? "release" : "fixture", timeoutMs: 100,
                cancellable: true, grantable, label: grantable ? line : "" })).state;
            return step(logic, h, callback("shown", h.approval, 50, { id: h.approval.id })).state;
        };
        const box = (s, always, at = 800, extra = {}) => step(logic, s, callback("always", s.approval, at,
            { id: s.approval.id, digest: s.approval.digest, always, ...extra })).state;
        const started = r => r.effects.find(e => e.kind === "tool-start" || e.kind === "release-confirmed");
        const named = ask("action", true);
        assert.deepEqual([named.approval.label, ask("action", false).approval.label], [line, ""],
            "the card names what Always allow covers");
        assert.deepEqual([line, line + "f"].map(label => logic.validate({ ...named, approval: { ...named.approval, label } })), [true, false],
            "a line of 200 units crosses the state wire whole, a longer one never");
        for (const [purpose, source, extra, physical] of [["action", "button", {}, false], ["action", "voice", { beganAt: 1500, idleAt: 0 }, false],
            ["release", "key", {}, false], ["action", "key", {}, true]]) {
            const checked = box(ask(purpose, true, physical), true);
            assert.equal(checked.approval.always, true, purpose + ": the box is checked");
            assert.equal(started(confirm(logic, checked, 2000, { source, ...extra })).always, true, purpose + " " + source + " carries Always allow");
            assert.equal(started(confirm(logic, box(checked, false), 2000, { source, ...extra })).always, false, "an unchecked box saves nothing");
        }
        assert.equal(box(ask("action", false), true).approval.always, false, "a hold no key covers takes no box");
        const other = box(ask("action", true), true, 800, { digest: "b".repeat(64) });
        assert.equal(other.approval.always, false, "another hold's box changes nothing");
        const replacement = box(ask("release", true), true);
        const late = confirm(logic, replacement, 2000, { source: "voice",
            id: "previous-hold", beganAt: 1500, idleAt: 0 });
        assert.equal(late.effects.find(e => e.kind === "confirm-refused")?.reason, "identity");
        assert.equal(late.effects.find(e => e.kind === "confirm-refused")?.target, null);
        assert.equal(late.state.approval.always, true, "a late answer leaves the replacement's choice checked");
        assert.equal(started(confirm(logic, late.state, 2000)).always, true, "the replacement's own Yes preserves its choice");
        const inside = box(ask("action", true), true, 60);
        assert.equal(inside.approval.always, false, "a box set before the card is drawn is not taken");
        assert.equal(started(confirm(logic, inside, 2000)).always, false, "and a later Yes saves nothing");
        const refused = confirm(logic, box(ask("action", true), true), 51);
        assert.equal(started(refused), undefined, "an early answer starts nothing");
        assert.equal(refused.state.approval.always, false, "a refused answer clears the box");
        assert.equal(started(confirm(logic, refused.state, 2000)).always, false, "so a later Yes saves nothing");
    }],
    ["approval-timing", logic => {
        let s = held(logic, false);
        s = step(logic, s, callback("shown", s.approval, 2500, { id: s.approval.id })).state;
        const early = confirm(logic, s, 3199, { source: "voice", beganAt: 2501, idleAt: 0 });
        assert.equal(early.effects.find(e => e.kind === "confirm-refused")?.reason, "early");
        assert.equal(early.state.approval.pressNeeded, false, "a request that allows voice shows no press hint");
        for (const extra of [{}, { beganAt: 2000, idleAt: 0 }, { beganAt: 3000, idleAt: 2001 }, { beganAt: 4500, idleAt: 0 }])
            assert.equal(confirm(logic, s, 4000, { source: "voice", ...extra }).effects.find(e => e.kind === "confirm-refused").reason, "voice-timing");
        assert.equal(confirm(logic, s, 4000, { source: "voice", beganAt: 3000, idleAt: 0 }).state.action.kind, "running");
        const expired = confirm(logic, s, s.approval.deadline);
        assert.equal(expired.effects.find(e => e.kind === "confirm-refused").reason, "expired");
        assert.equal(expired.state.fault.kind, "none");
        for (const purpose of ["action", "release"]) {
            const h = held(logic, false, purpose);
            const drawn = step(logic, h, callback("shown", h.approval, 50, { id: h.approval.id })).state;
            const r = confirm(logic, drawn, 750);
            assert.equal(has(r, purpose === "release" ? "release-confirmed" : "tool-start"), true);
            assert.equal(has(r, purpose === "release" ? "tool-start" : "release-confirmed"), false);
        }
    }],
    ["approval-answer-lifetime", logic => {
        for (const ending of ["confirm", "approval-cancel", "deadline", "stop"]) {
            const h = held(logic, false);
            let s = step(logic, h, event("talk-down", 50)).state;
            s = step(logic, s, callback("capture-opened", s.capture, 51)).state;
            s = step(logic, s, callback("shown", s.approval, 52, { id: h.approval.id })).state;
            const at = ending === "deadline" ? s.approval.deadline : 752;
            const r = ending === "confirm" ? confirm(logic, s, at) : ending === "stop" ? step(logic, s, event("stop", at))
                : step(logic, s, callback(ending, s.approval, at, { id: h.approval.id }));
            assert.equal(r.state.approval.kind, "none", ending);
            assert.equal(r.state.capture.kind, "closing", ending + " closes held answer recording");
            assert.equal(r.state.input.kind, "released");
        }
    }],
    ["approval-default-resume", logic => {
        for (const decision of ["confirm", "approval-cancel", "deadline"]) {
            let s = thinking(logic, false);
            s = step(logic, s, callback("approval", s.turn, 40, { id: "held", digest: "a".repeat(64), physical: false,
                text: "Fixture", tool: "fixture", timeoutMs: 100, cancellable: true })).state;
            s = step(logic, s, event("talk-down", 50)).state;
            s = step(logic, s, callback("capture-closed", s.capture, 51)).state;
            s = step(logic, s, callback("capture-opened", s.capture, 52)).state;
            s = step(logic, s, callback("shown", s.approval, 53, { id: s.approval.id })).state;
            const at = decision === "deadline" ? s.approval.deadline : 753;
            const r = decision === "confirm" ? confirm(logic, s, at)
                : step(logic, s, callback(decision, s.approval, at, { id: s.approval.id }));
            assert.equal(r.state.input.kind, "conversation", decision + ": default Talk keeps listening demand");
            assert.equal(r.state.capture.kind, "closing", decision + ": old answer capture closes");
            const next = step(logic, r.state, callback("capture-closed", r.state.capture, at + 1));
            assert.equal(next.state.capture.kind, "closed", decision + ": answer cleanup does not reopen capture mid-turn");
            assert.equal(next.state.conversation.kind, "active");
            const done = step(logic, next.state, callback("brain-done", next.state.turn, at + 2));
            assert.equal(has(done, "capture-open"), true, decision + ": default resumes once thinking ends");
        }
    }],
    ["tool-lifetime", logic => {
        for (const cancellable of [false, true]) for (const outcome of ["completed", "failed", "unknown"]) {
            const s = acting(logic, cancellable);
            assert.equal(has(step(logic, s, event("interrupt", 50)), "tool-cancel"), false);
            const stopped = step(logic, s, event("stop", 50));
            assert.equal(has(stopped, "tool-cancel"), cancellable);
            assert.equal(has(step(logic, stopped.state, event("stop", 51)), "tool-cancel"), false, "cancel requested once");
            const r = step(logic, stopped.state, callback("tool-done", s.action, 52, { outcome }));
            const result = r.effects.find(e => e.kind === "tool-outcome");
            assert.deepEqual([result.outcome, result.source, result.target, result.gen], [outcome, s.action.op, s.action.brain, s.action.gen]);
            assert.equal(r.state.action.kind, "none");
            assert.equal(r.state.gen, s.gen);
        }
        for (const s of [acting(logic), held(logic)])
            assert.equal(has(step(logic, s, callback("tool", s.turn, 50, { tool: "second", timeoutMs: 100, cancellable: true })), "tool-start"), false);
    }],
    ["tool-deadline", logic => {
        const s = acting(logic);
        assert.equal(has(step(logic, s, callback("deadline", s.action, 139)), "tool-outcome"), false);
        const expired = step(logic, s, callback("deadline", s.action, 140));
        assert.deepEqual([expired.state.action.kind, expired.state.action.limit.kind], ["running", "expired"]);
        assert.equal(expired.effects.find(e => e.kind === "tool-outcome").outcome, "unknown");
        assert.equal(has(step(logic, expired.state, callback("deadline", s.action, 141)), "tool-outcome"), false);
        const long = step(logic, thinking(logic), callback("tool", thinking(logic).turn, 40, { tool: "fixture", timeoutMs: 120000, cancellable: true })).state;
        assert.equal(long.turn.deadline, 180040);
        const done = step(logic, long, callback("tool-done", long.action, 50000, { outcome: "completed" })).state;
        assert.equal(done.turn.deadline, 110000);
        assert.equal(step(logic, done, callback("deadline", done.turn, 110000)).state.fault.reason, "thinking-timeout");
    }],
    ["brain-lifetime", logic => {
        const first = thinking(logic);
        let s = step(logic, first, callback("brain-done", first.turn, 40)).state;
        assert.deepEqual(s.brain, first.brain);
        s = step(logic, s, event("talk-down", 50)).state;
        s = step(logic, s, callback("capture-opened", s.capture, 51)).state;
        const next = step(logic, s, callback("final", s.turn, 52, { text: "next" }));
        assert.notEqual(next.state.turn.op, first.turn.op);
        assert.equal(next.effects.find(e => e.kind === "brain-send").owner, first.brain.op);
        for (const e of [event("close", 400), event("lease-ended", 400), snapshot({ at: 400, settings: { ...first.settings, model: "changed" } })]) {
            const completed = step(logic, first, callback("brain-done", first.turn, 40)).state;
            const closed = step(logic, completed, e);
            assert.equal(closed.effects.find(effect => effect.kind === "brain-close").target, first.brain.op);
            assert.equal(has(step(logic, closed.state, e), "brain-close"), false);
        }
    }],
    ["cancel-and-lease", logic => {
        const s = thinking(logic);
        const cancelled = step(logic, s, event("cancel", 100));
        assert.equal(cancelled.state.turn.deadline, 2100);
        const ack = step(logic, cancelled.state, callback("cancelled", cancelled.state.turn, 200));
        assert.deepEqual(ack.state.brain, s.brain, "live cancellation retains brain");
        const timeout = step(logic, cancelled.state, callback("deadline", cancelled.state.turn, 2100));
        assert.equal(timeout.state.brain.kind, "closed");
        const lease = step(logic, s, event("lease-ended", 100));
        assert.deepEqual([lease.state.conversation.kind, lease.state.turn.kind, lease.state.brain.kind], ["ended", "none", "closed"]);
        assert.equal(has(lease, "brain-cancel"), true);
        const cloud = duplexListening(logic);
        assert.equal(step(logic, cloud, event("lease-ended", 100)).effects.find(e => e.kind === "speech-close").mode, "abort");
    }],
    ["stale-callbacks", logic => {
        const s = listening(logic);
        for (const extra of [{ op: s.turn.op + 1 }, { gen: s.turn.gen + 1 }]) {
            const r = step(logic, s, callback("partial", s.turn, 21, { text: "old", ...extra }));
            assert.deepEqual([r.state.turn.partial, r.state.stale, r.effects], ["", s.stale + 1, []]);
        }
        for (const before of [thinking(logic), speaking(logic), duplexListening(logic)]) {
            const r = step(logic, before, event("close", 400));
            const callbacks = before.engine.kind === "duplex" ? ["speak", "speech-due", "transcript", "speech-idle", "speech-failed", "delegation", "speech-input-ended", "speech-input-discarded"]
                : ["brain-done", "brain-failed", "play", "transcript"];
            for (const type of callbacks) {
                const late = step(logic, r.state, callback(type, before.engine.kind === "duplex" ? before.speech : before.turn, 401,
                    { text: "late", role: "assistant", stage: "partial", rev: 1, due: true, empty: true, capture: 1, reason: "failed", id: "old", restart: RESTART }));
                assert.equal(late.state.stale, r.state.stale + 1, type);
                assert.equal(has(late, "capture-open") || has(late, "playback-start") || has(late, "brain-send"), false, type);
            }
        }
        const h = listening(logic);
        let r = step(logic, h, event("talk-up", 610)).state;
        r = step(logic, r, callback("capture-closed", r.capture, 611)).state;
        r = step(logic, r, event("talk-down", 612)).state;
        const late = step(logic, r, callback("final", h.turn, 613, { text: "old recording" }));
        assert.equal(has(late, "brain-send"), false);
        assert.deepEqual(late.state.capture, r.capture);
    }],
    ["faults-and-recovery", logic => {
        const s = thinking(logic);
        const late = step(logic, s, callback("brain-done", s.turn, s.turn.deadline));
        assert.deepEqual([late.state.turn.kind, late.state.fault.reason, late.state.stale], ["cancelling", "thinking-timeout", s.stale + 1]);
        const failed = step(logic, s, callback("brain-failed", s.turn, 40, { reason: "brain=failed", restart: STOPPED })).state;
        assert.equal(failed.fault.reason, "brain=failed");
        const recovered = step(logic, failed, event("talk-down", 400));
        assert.deepEqual([recovered.state.fault.kind, recovered.state.conversation.kind, recovered.state.capture.kind], ["none", "active", "opening"]);
        assert.ok(recovered.state.gen > failed.gen);
        const cloud = duplexListening(logic);
        const error = step(logic, cloud, callback("speech-failed", cloud.speech, 40, { reason: "live=failed", restart: STOPPED }));
        assert.deepEqual([error.state.fault.reason, error.state.speech.kind, error.state.conversation.kind], ["live=failed", "closed", "ended"]);
        const playing = speaking(logic);
        const failedPlayback = step(logic, playing, callback("playback-failed", playing.playback, 50, { reason: "playback=failed" }));
        assert.deepEqual([failedPlayback.state.fault.reason, failedPlayback.state.playback.kind], ["playback=failed", "flushing"]);
        const done = step(logic, playing, callback("brain-done", playing.turn, 100)).state;
        assert.equal(done.playback.deadline, 300100);
        assert.equal(step(logic, done, callback("deadline", done.playback, 300100)).state.fault.reason, "playback-timeout");
    }],
    ["collect-failed", logic => {
        let s = listening(logic);
        s = step(logic, s, event("talk-up", 610)).state;
        s = step(logic, s, callback("capture-closed", s.capture, 611)).state;
        const failed = step(logic, s, callback("collect-failed", s.turn, 612, { reason: "speech=failed" }));
        assert.deepEqual([failed.state.turn.kind, failed.state.conversation.kind, failed.state.fault.reason], ["none", "ended", "speech=failed"]);
        const late = step(logic, failed.state, callback("collect-failed", s.turn, 613, { reason: "late" }));
        assert.equal(late.state.stale, failed.state.stale + 1);
        assert.equal(late.state.fault.reason, "speech=failed");
    }],
    ["phase-priority", logic => {
        for (const [s, expected] of [[ready(logic), "idle"], [listening(logic), "listening"], [thinking(logic), "thinking"],
            [speaking(logic), "speaking"], [held(logic), "confirming"], [acting(logic), "acting"], [logic.initial(), "down"]])
            assert.equal(logic.phaseOf(s), expected);
        const s = speaking(logic);
        const failed = step(logic, s, callback("playback-failed", s.playback, 50, { reason: "failed" })).state;
        assert.equal(logic.phaseOf(failed), "error");
    }],
    ["fault-close", logic => {
        for (const holdToTalk of [false, true]) {
            let s = listening(logic, holdToTalk);
            s = step(logic, s, callback("capture-failed", s.capture, 50, { reason: LOST })).state;
            assert.equal(s.fault.kind, "error");
            const old = s.capture;
            assert.equal(logic.canStop(s), false);
            assert.equal(step(logic, s, event("stop", 99)).state.fault.kind, "error");
            s = step(logic, s, event("close", 100)).state;
            s = step(logic, s, callback("capture-closed", s.capture, 101)).state;
            for (const e of [event("cancel", 102), event("indicator", 103, { shown: false }),
                snapshot({ at: 104, settings: s.settings }), callback("capture-failed", old, 105, { reason: LOST })]) {
                const r = step(logic, s, e);
                assert.equal(r.state.input.kind, "released", "closed call stays inactive");
                assert.equal(has(r, "capture-open"), false);
                s = r.state;
            }
            assert.equal(s.fault.kind, "none");
            assert.equal(s.capture.kind, "closed");
            assert.equal(step(logic, s, event("talk-down", 500)).state.conversation.kind, "active");
        }
    }],
    ["device-selection", logic => {
        let s = listening(logic);
        s = step(logic, s, callback("capture-failed", s.capture, 50, { reason: LOST })).state;
        s = step(logic, s, callback("capture-closed", s.capture, 51)).state;
        assert.equal(s.capture.kind, "closed", "an absent device has no automatic reopen");
        const selected = step(logic, s, snapshot({ at: 100, settings: { ...s.settings, microphone: "replacement" } }));
        assert.deepEqual([selected.state.fault.kind, selected.state.capture.kind, selected.state.gen], ["none", "closed", s.gen]);
        assert.equal(step(logic, selected.state, event("talk-down", 400)).state.capture.kind, "opening");
    }],
    ["voice-check", logic => {
        let s = step(logic, logic.initial(), snapshot({ configured: false, checkReady: true, checkSource: "mic-a" })).state;
        assert.equal(logic.canCheck(s), true);
        s = step(logic, s, event("voice-check", 10)).state;
        assert.equal(logic.indicatorWanted(s), true);
        assert.equal(s.capture.kind, "closed");
        s = step(logic, s, event("indicator", 11, { shown: true })).state;
        s = step(logic, s, callback("capture-opened", s.capture, 20)).state;
        assert.equal(s.check.deadline, 3020);
        assert.equal(s.turn.kind, "none", "check opens no brain turn");
        const finishing = step(logic, s, callback("deadline", s.check, 3020)).state;
        for (const result of ["ready", "silent", "not-heard"]) {
            const checked = step(logic, finishing, callback("voice-checked", finishing.check, 3021, { result })).state;
            assert.deepEqual(checked.check, { kind: "done", result, device: "mic-a" });
            const cloud = step(logic, checked, snapshot({ at: 3022, configured: false, checkReady: false, checkSource: "mic-a" })).state;
            assert.deepEqual(cloud.check, { kind: "kept", result, device: "mic-a" });
            const echo = step(logic, checked, snapshot({ at: 3022, engine: "duplex", echoCancel: true,
                configured: false, checkReady: false, checkSource: "jarvis_ec_source" })).state;
            assert.equal(echo.check.kind, "unavailable", "the old physical check cannot claim the EC source was checked");
            assert.equal(echo.checkSource, "jarvis_ec_source");
            const moved = step(logic, checked, snapshot({ at: 3022, configured: false, checkReady: true, checkSource: "mic-b" })).state;
            assert.equal(moved.check.kind, "again");
        }
        for (const e of [event("stop", 30), event("cancel", 30), event("interrupt", 30), event("lease-ended", 30),
            event("indicator", 30, { shown: false }), snapshot({ at: 30, locked: true, checkReady: true })]) {
            const r = step(logic, s, e);
            assert.equal(r.state.capture.kind, "closing");
            assert.equal(["waiting", "recording", "finishing"].includes(r.state.check.kind), false);
        }
        const moved = step(logic, s, snapshot({ at: 30, configured: false, checkReady: true, checkSource: "mic-b" })).state;
        assert.equal(moved.check.kind, "again");
        const failed = step(logic, finishing, callback("voice-check-failed", finishing.check, 3021, { reason: "speech=failed" })).state;
        assert.deepEqual(failed.check, { kind: "failed", reason: "speech=failed", device: "mic-a" });
        assert.equal(failed.fault.kind, "none");
        assert.equal(logic.canCheck(failed), true);
        for (const owner of [step(logic, logic.initial(), snapshot({ configured: false, checkReady: true, checkSource: "mic-a" })).state,
            finishing]) {
            const waiting = owner.check.kind === "ready" ? step(logic, owner, event("voice-check", 10)).state : owner;
            const timed = step(logic, waiting, callback("deadline", waiting.check, waiting.check.deadline));
            assert.deepEqual(timed.state.check, { kind: "failed", reason: "check-timeout", device: "mic-a" });
            assert.equal(timed.state.fault.kind, "none");
        }
    }],
    ["text-and-captions", logic => {
        const s = listening(logic);
        const partial = step(logic, s, callback("partial", s.turn, 21, { text: "draft" }));
        assert.equal(has(partial, "brain-send"), false);
        const final = step(logic, partial.state, callback("final", s.turn, 22, { text: "final words" }));
        const caption = final.effects.find(e => e.kind === "transcript");
        assert.deepEqual([caption.role, caption.stage, caption.text, caption.rev], ["user", "final", "final words", s.turn.op]);
        assert.ok(kinds(final).indexOf("transcript") < kinds(final).indexOf("brain-send"));
        const turn = thinking(logic);
        const words = { role: "assistant", text: "Reply", stage: "partial", rev: 1 };
        const captioned = step(logic, turn, callback("transcript", turn.turn, 40, words));
        assert.equal(captioned.effects.find(e => e.kind === "transcript").text, "Reply");
        assert.equal(has(step(logic, turn, callback("transcript", turn.turn, 40, { ...words, role: "user" })), "transcript"), false);
        const finished = step(logic, turn, callback("brain-done", turn.turn, 41)).state;
        assert.equal(has(step(logic, finished, callback("transcript", turn.turn, 42, words)), "transcript"), false);
        const typed = step(logic, ready(logic), event("say", 20, { text: "typed words" }));
        assert.equal(typed.state.conversation.kind, "active");
        assert.equal(typed.effects.find(e => e.kind === "brain-send").text, "typed words");
        assert.equal(typed.state.capture.kind, "closed");
        for (const [text, expected] of [["line\nfeed", "line feed"], ["x".repeat(4097), "x".repeat(4096)]])
            assert.equal(step(logic, s, callback("final", s.turn, 22, { text })).effects.find(e => e.kind === "transcript").text, expected);
        assert.equal(has(step(logic, s, callback("final", s.turn, 22, { text: "" })), "transcript"), false);
        for (const [state, reason] of [[logic.initial(), "down"], [ready(logic, {}, "duplex"), "duplex"], [held(logic), "held"],
            [speaking(logic), "speaking"], [thinking(logic), "busy"], [acting(logic), "busy"]]) {
            assert.equal(logic.sayRefusal(state), reason);
            assert.equal(has(step(logic, state, event("say", 50, { text: "typed" })), "brain-send"), false);
        }
    }],
    ["preview-and-relay", logic => {
        for (const s of [ready(logic), between(logic)]) {
            const preview = step(logic, s, event("preview", 50, { voice: "VoiceA" }));
            assert.equal(preview.effects.find(e => e.kind === "brain-send").preview, true);
            assert.equal(has(preview, "transcript") || has(preview, "capture-open"), false);
            assert.deepEqual(preview.state.conversation, { kind: "active", purpose: s.conversation.kind === "ended" ? "preview" : "conversation" });
        }
        const cloud = step(logic, ready(logic, {}, "duplex"), event("preview", 50, { voice: "marin" }));
        assert.equal(cloud.effects.find(e => e.kind === "speech-open").voice, "marin");
        assert.equal(has(cloud, "capture-open"), false);
        const s = between(logic);
        const ask = { task: "t1", prompt: "p1", kind: "question" };
        const relay = step(logic, s, event("relay", 50, { text: "Question", ask }));
        assert.deepEqual(relay.effects.find(e => e.kind === "brain-send").relay, { text: "Question", ask });
        assert.equal(relay.effects.find(e => e.kind === "brain-send").owner, s.brain.op);
        assert.equal(has(relay, "transcript"), false);
        for (const busy of [listening(logic), thinking(logic), speaking(logic), held(logic), acting(logic)]) {
            assert.equal(logic.previewRefusal(busy), "busy");
            assert.equal(has(step(logic, busy, event("preview", 50, { voice: "VoiceA" })), "brain-send"), false);
            assert.equal(logic.relayRefusal(busy), "busy");
        }
        const answer = event("relay", 31, { answer: true, ask: null, labels: ["agent"], text: "Answer" });
        for (const idle of [listening(logic, false), duplexListening(logic, false)]) {
            assert.equal(idle.capture.kind, "open");
            assert.equal(step(logic, idle, answer).effects.find(e => e.kind === "brain-send")?.relay.answer, true,
                idle.engine.kind + " admits its answer while listening between turns");
        }
        const quiet = listening(logic, false);
        const collecting = step(logic, quiet, callback("partial", quiet.turn, 30, { text: "My question" })).state;
        const protectedTurn = step(logic, collecting, answer);
        assert.deepEqual(protectedTurn.state.turn, collecting.turn);
        assert.equal(has(protectedTurn, "capture-close") || has(protectedTurn, "brain-send"), false);
    }],
    ["answer-preserves-detected-speech", logic => {
        const quiet = listening(logic, false, "dictation");
        assert.equal(logic.relayRefusal(quiet, true), null, "an idle microphone can receive an answer");
        const heard = step(logic, quiet, callback("collect-heard", quiet.turn, 30)).state;
        assert.equal(heard.turn.partial, "", "no caption has arrived");
        assert.equal(logic.relayRefusal(heard, true), "busy");
        const answer = step(logic, heard, event("relay", 31, { answer: true, ask: null, labels: ["agent"], text: "Answer" }));
        assert.deepEqual(answer.state.turn, heard.turn);
        assert.equal(has(answer, "capture-close") || has(answer, "brain-send"), false);
        const final = step(logic, answer.state, callback("final", quiet.turn, 32, { text: "My next request" }));
        assert.equal(final.effects.find(e => e.kind === "brain-send").text, "My next request");
    }],
    ["forwarded-answer-retired-conversation", logic => {
        for (const when of ["deadline", "after-admission", "after-playback"]) {
            const initial = between(logic);
            let at = initial.quiet.deadline - 1;
            const deferred = [], deliveries = [];
            const ports = unavailable();
            let relay = null;
            ports.brain.send = effect => { relay = effect; };
            const runner = new SessionRunner(logic, ports, { now: () => at, set: () => ({}), clear() {} }, () => voice.session());
            runner.state = initial;
            const voice = TaskVoice.create({ session: logic, state: () => runner.state,
                dispatch: input => runner.dispatch(input), defer: fn => deferred.push(fn),
                notify: () => assert.fail("a forwarded answer has its own notification route"), log() {} });
            voice.answer({ content: "The build is ready.", labels: ["agent"] }, {
                gen: initial.gen, current: () => runner.state.gen === initial.gen,
                open: () => deliveries.push("notification"), spoken: () => deliveries.push("spoken")
            });
            assert.equal(deferred.length, 1, "the call appeared eligible before dispatch");
            if (when === "deadline") at = initial.quiet.deadline;
            deferred.shift()();
            if (when === "deadline") {
                assert.equal(relay, null, "the quiet deadline rejects the relay before the engine sees it");
            } else {
                assert.equal(relay?.gen, initial.gen, "the engine received the admitted relay");
                if (when === "after-playback") voice.spoken(relay.gen, relay.relay.text);
                runner.dispatch({ type: "close" });
                voice.withheld(relay.gen, relay.relay.text, null);
                voice.spoken(relay.gen, relay.relay.text);
            }
            assert.equal(runner.state.conversation.kind, "ended");
            assert.deepEqual(deliveries, [when === "after-playback" ? "spoken" : "notification"], when);
            voice.close();
            runner.close();
        }
    }],
    ["preview-native-completion", logic => {
        let r = step(logic, ready(logic, { sounds: true }, "duplex"), event("preview", 50, { voice: "marin" }));
        assert.deepEqual(r.state.conversation, { kind: "active", purpose: "preview" });
        assert.equal(has(r, "capture-open") || has(r, "playback-start"), false);
        const speech = copy(r.state.speech);
        r = step(logic, r.state, callback("speak", speech, 51));
        assert.equal(r.state.playback.kind, "playing");
        r = step(logic, r.state, callback("played", r.state.playback, 52));
        assert.equal(r.state.conversation.purpose, "preview", "native played precedes its own preview idle report");
        r = step(logic, r.state, callback("speech-idle", speech, 53));
        assert.deepEqual([r.state.conversation.kind, r.state.speech.kind, r.state.capture.kind, r.state.cue.kind, r.state.playback.kind],
            ["ended", "closed", "closed", "none", "idle"], "native preview completes without capture or conversation cue");
        assert.equal(r.effects.find(e => e.kind === "speech-close")?.target, speech.op);
        assert.equal(has(r, "capture-open") || has(r, "playback-start"), false);
        const late = step(logic, r.state, callback("speech-idle", speech, 54));
        assert.equal(late.state.stale, r.state.stale + 1);
        assert.equal(has(late, "capture-open") || has(late, "playback-start"), false);
    }],
    ["preview-chained-completion", logic => {
        for (const engine of ["chained", "dictation"]) for (const order of ["brain-first", "played-first"]) {
            let s = ready(logic, { sounds: true }, engine);
            s = step(logic, s, event("preview", 50, { voice: "VoiceA" })).state;
            assert.equal(s.conversation.purpose, "preview");
            const brain = copy(s.turn);
            s = step(logic, s, callback("play", brain, 51, { interruptible: true })).state;
            const playback = copy(s.playback);
            const first = order === "brain-first" ? callback("brain-done", brain, 52) : callback("played", playback, 52);
            const second = order === "brain-first" ? callback("played", playback, 53) : callback("brain-done", brain, 53);
            s = step(logic, s, first).state;
            assert.equal(s.conversation.kind, "active", "temporary preview waits for turn and playback completion");
            const done = step(logic, s, second);
            assert.deepEqual([done.state.conversation.kind, done.state.brain.kind, done.state.capture.kind, done.state.cue.kind, done.state.playback.kind],
                ["ended", "closed", "closed", "none", "idle"]);
            assert.equal(has(done, "capture-open") || has(done, "playback-start"), false);
        }
        let s = between(logic);
        const original = copy(s.conversation), gen = s.gen;
        s = step(logic, s, event("preview", 50, { voice: "VoiceA" })).state;
        s = step(logic, s, callback("play", s.turn, 51, { interruptible: true })).state;
        s = step(logic, s, callback("brain-done", s.turn, 52)).state;
        const done = step(logic, s, callback("played", s.playback, 53));
        assert.deepEqual(done.state.conversation, original, "preview inside real chained conversation keeps that conversation");
        assert.equal(done.state.gen, gen);
        assert.equal(done.state.brain.kind, "acquired");
    }],
    ["preview-stop", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) for (const playing of [false, true]) for (const intent of ["stop", "close"]) {
            let s = step(logic, ready(logic, { sounds: true }, engine), event("preview", 50, { voice: "VoiceA" })).state;
            const oldSpeech = copy(s.speech);
            if (playing) s = engine === "duplex" ? step(logic, s, callback("speak", s.speech, 51)).state
                : step(logic, s, callback("play", s.turn, 51, { interruptible: true })).state;
            const stopped = step(logic, s, event(intent, 52));
            assert.deepEqual([stopped.state.conversation.kind, stopped.state.capture.kind, stopped.state.speech.kind, stopped.state.cue.kind],
                ["ended", "closed", "closed", "none"], "closing the preview leaves no conversation cue");
            assert.equal(has(stopped, "capture-open") || has(stopped, "playback-start"), false);
            let after = stopped.state;
            if (after.playback.kind === "flushing") after = step(logic, after, callback("flushed", after.playback, 53)).state;
            if (after.turn.kind === "cancelling") after = step(logic, after, callback("cancelled", after.turn, 54)).state;
            const settled = step(logic, after, event("indicator", 55, { shown: true }));
            assert.deepEqual([settled.state.conversation.kind, settled.state.capture.kind, settled.state.cue.kind, settled.state.playback.kind],
                ["ended", "closed", "none", "idle"], "preview cleanup leaves no orphan cue or microphone");
            assert.equal(has(settled, "capture-open") || has(settled, "playback-start"), false);
            if (engine === "duplex") assert.equal(step(logic, settled.state, callback("speech-idle", oldSpeech, 56)).state.stale, settled.state.stale + 1);
        }
    }],
    ["preview-talk-promotion", logic => {
        for (const holdToTalk of [false, true]) {
            let s = step(logic, ready(logic, { sounds: true, holdToTalk }, "duplex"), event("preview", 50, { voice: "marin" })).state;
            const oldSpeech = copy(s.speech), gen = s.gen;
            s = step(logic, s, callback("speak", oldSpeech, 51)).state;
            const promoted = step(logic, s, event("talk-down", 100));
            if (!holdToTalk) {
                assert.equal(promoted.state.conversation.kind, "ended", "a second toggle Talk closes a preview");
                assertNoConversationCue(promoted.state);
                continue;
            }
            assert.deepEqual(promoted.state.conversation, { kind: "active", purpose: "conversation" });
            assert.equal(promoted.state.gen, gen);
            assert.equal(promoted.effects.find(e => e.kind === "speech-close")?.target, oldSpeech.op);
            assertNoConversationCue(promoted.state);
            assert.equal(has(promoted, "capture-open"), false, "promotion waits for old preview playback cleanup");
            const admitted = step(logic, promoted.state, callback("flushed", promoted.state.playback, 101));
            s = admitted.state;
            assert.equal(has(admitted, "capture-open"), true);
            assertNoConversationCue(s);
            assert.equal(s.speech.kind, "open");
            assert.notEqual(s.speech.op, oldSpeech.op, "real conversation takes its own speech owner");
            const stale = step(logic, s, callback("speech-idle", oldSpeech, 103));
            assert.deepEqual(stale.state.conversation, { kind: "active", purpose: "conversation" });
            assert.equal(stale.state.stale, s.stale + 1);
            assert.equal(has(stale, "speech-close") || has(stale, "playback-start"), false);
        }
    }],
    ["preview-typed-promotion", logic => {
        let s = step(logic, ready(logic, { sounds: true }), event("preview", 50, { voice: "VoiceA" })).state;
        s = step(logic, s, callback("play", s.turn, 51, { interruptible: true })).state;
        s = step(logic, s, callback("brain-done", s.turn, 52)).state;
        const gen = s.gen;
        assert.equal(logic.sayRefusal(s), null);
        const promoted = step(logic, s, event("say", 100, { text: "typed request" }));
        assert.deepEqual(promoted.state.conversation, { kind: "active", purpose: "conversation" });
        assert.equal(promoted.state.gen, gen);
        assert.equal(promoted.effects.find(e => e.kind === "brain-send")?.text, "typed request");
        assert.equal(promoted.state.playback.kind, "flushing");
        assertNoConversationCue(promoted.state);
        s = step(logic, promoted.state, callback("flushed", promoted.state.playback, 101)).state;
        assert.equal(s.playback.kind, "idle");
        assert.deepEqual([s.conversation.purpose, s.turn.kind, s.capture.kind, s.cue.kind], ["conversation", "thinking", "closed", "none"]);
    }],
    ["voice-mute-and-cues", logic => {
        const s = speaking(logic);
        const muted = step(logic, s, event("voice-mute-toggle", 41));
        assert.deepEqual(muted.state.voiceMute, { kind: "on" });
        assert.deepEqual(muted.effects.map(e => [e.kind, e.muted]), [["voice-mute-store", true]]);
        assert.deepEqual({ ...muted.state, voiceMute: s.voiceMute, nextOp: s.nextOp }, s);
        assert.deepEqual(step(logic, logic.initial(), event("voice-mute", 1)).effects, []);
        for (const engine of ["chained", "dictation", "duplex"]) for (const sounds of [true, false]) for (const holdToTalk of [false, true]) {
            let s = ready(logic, { sounds, holdToTalk }, engine);
            s = step(logic, s, event("voice-mute", 2)).state;
            const started = step(logic, s, event("talk-down", 10));
            s = started.state;
            if (sounds && !holdToTalk) {
                assert.equal(s.playback.cue, "start");
                assert.equal(has(started, "playback-start"), true);
                assert.equal(has(started, "capture-open"), false);
                s = step(logic, s, callback("played", s.playback, 11)).state;
            } else assert.equal(s.playback.kind, "idle");
            s = step(logic, s, callback("capture-opened", s.capture, 12)).state;
            const closing = step(logic, s, event("close", 400));
            assert.equal(closing.state.conversation.kind, "ended");
            assert.equal(has(closing, "playback-start"), false);
            const closed = step(logic, closing.state, callback("capture-closed", closing.state.capture, 401));
            assert.equal(closed.state.voiceMute.kind, "on");
            assert.equal(closed.state.playback.kind, sounds ? "feedback" : "idle");
            assert.equal(has(closed, "playback-start"), sounds);
            if (sounds) {
                assert.equal(closed.state.playback.cue, "stop");
                const failed = step(logic, closed.state, callback("playback-failed", closed.state.playback, 402, { reason: "playback=failed" }));
                assert.deepEqual([failed.state.conversation.kind, failed.state.fault.kind, failed.state.playback.kind], ["ended", "none", "idle"]);
            }
        }
    }],
    ["hold-preempts-stop-cue", logic => {
        const s = listening(logic, true, "chained", { sounds: true });
        const closing = step(logic, s, event("close", 400)).state;
        for (const captureClosed of [false, true]) {
            const before = captureClosed ? step(logic, closing, callback("capture-closed", closing.capture, 401)).state : closing;
            assert.equal(before.playback.cue, "stop");
            const held = step(logic, before, event("talk-down", 410));
            assert.equal(held.state.input.kind, "held");
            assert.equal(has(held, "playback-flush"), true);
            assert.equal(has(held, "capture-open"), false);
            let settled = step(logic, held.state, callback("flushed", held.state.playback, 411));
            if (!captureClosed) {
                assert.equal(has(settled, "capture-open"), false);
                settled = step(logic, settled.state, callback("capture-closed", settled.state.capture, 412));
            }
            assert.equal(settled.effects.find(e => e.kind === "capture-open")?.mode, "hold");
            assertNoConversationCue(settled.state);
        }
    }],
    ["cue-cleanup", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const started = step(logic, ready(logic, { sounds: true, holdToTalk: false }, engine), event("talk-down")).state;
            const ending = step(logic, started, event("talk-down", 400));
            assert.equal(ending.state.conversation.kind, "ended");
            assert.equal(ending.state.playback.kind, "flushing");
            assert.equal(ending.state.cue.cue, "stop");
            const late = step(logic, ending.state, callback("played", started.playback, 401));
            assert.equal(has(late, "capture-open") || has(late, "playback-start"), false);
            const flushed = step(logic, ending.state, callback("flushed", ending.state.playback, 402));
            assert.equal(flushed.state.playback.cue, "stop");
            assert.equal(has(flushed, "playback-start"), true);
            const stopped = step(logic, started, event("stop", 11));
            assert.deepEqual(stopped.state.playback, started.playback, "Stop leaves the opening sound playing");
            const noCue = step(logic, stopped.state, callback("flushed", stopped.state.playback, 12));
            assert.equal(has(noCue, "playback-start"), false);
        }
    }],
    ["feedback-reply-ownership", logic => {
        const line = lineReply(logic);
        assert.equal(line.playback.reply.kind, "waiting");
        assert.equal(logic.phaseOf(line), "speaking");
        const reply = step(logic, line, callback("played", line.playback, 43));
        assert.equal(reply.state.playback.kind, "playing");
        assert.equal(reply.state.playback.source, line.turn.op);
        for (const done of [false, true]) {
            let s = pendingReply(logic);
            assert.equal(s.playback.reply.kind, "waiting");
            if (done) s = step(logic, s, callback("brain-done", s.turn, 43)).state;
            assert.equal(logic.phaseOf(s), "speaking", "the queued reply keeps its speaking indication");
            assert.equal(logic.canStop(s), true, "the queued reply can be stopped after the brain finishes");
            const r = step(logic, s, callback("flushed", s.playback, 44));
            assert.equal(r.state.playback.kind, "playing");
            assert.equal(r.state.playback.deadline, done ? 300043 : null);
            for (const type of ["stop", "cancel", "interrupt", "lease-ended"]) {
                const cancelled = step(logic, s, event(type, 44)).state;
                const ack = step(logic, cancelled, callback("flushed", cancelled.playback, 45));
                assert.equal(has(ack, "playback-start"), false, type + " drops pending speech");
            }
        }
    }],
    ["show-capture", logic => {
        // A live voice delegates its turn while the default conversation
        // listens. Confirmation closes the recorder even with echo cancel.
        for (const start of [duplexListening(logic, false), echoListening(logic)]) {
            const turn = step(logic, start, callback("delegation", start.speech, 30, { id: "request", text: "Where is it?" })).state;
            for (const tool of ["screen.task", "screen.show"]) {
                const held = step(logic, turn, callback("approval", turn.turn, 40, {
                    id: "held", digest: "a".repeat(64), physical: false, text: "Fixture", tool, timeoutMs: 1000, cancellable: true
                })).state;
                const shown = step(logic, held, callback("shown", held.approval, 50, { id: held.approval.id })).state;
                assert.equal(shown.capture.kind, "open");
                const accepted = confirm(logic, shown, 800);
                assert.equal(has(accepted, "capture-close"), true);
                const closed = step(logic, accepted.state, callback("capture-closed", accepted.state.capture, 801));
                if (tool === "screen.task") {
                    assert.equal(has(closed, "capture-open"), true);
                    continue;
                }
                const show = closed.state;
                assert.equal(logic.captureWanted(show), false);
                assert.equal(show.capture.kind, "closed");
                assert.equal(has(closed, "capture-open"), false);
                assert.equal(logic.canStop(show), true);
                for (const [end, outcome] of [["report", "completed"], ["refused", "failed"], ["crash", "unknown"],
                    ["stop", "unknown"], ["limit", "unknown"], ["lock", "unknown"]]) {
                    let active = show;
                    let at = 802;
                    if (end === "stop" || end === "limit" || end === "lock") {
                        const trigger = end === "stop" ? event("stop", at)
                            : end === "limit" ? callback("deadline", show.action, show.action.limit.deadline)
                            : snapshot({ at, engine: "duplex", settings: show.settings, locked: true });
                        const interrupted = step(logic, show, trigger);
                        assert.equal(has(interrupted, "tool-cancel"), true, end);
                        assert.equal(has(interrupted, "capture-open"), false, end);
                        active = interrupted.state;
                        at = trigger.at + 1;
                        if (active.turn.kind === "cancelling") active = step(logic, active, callback("cancelled", active.turn, at++)).state;
                    }
                    const finished = step(logic, active, callback("tool-done", show.action, at, { outcome }));
                    assert.equal(finished.state.action.kind, "none", end);
                    assert.equal(has(finished, "capture-open"), end !== "lock", end);
                    if (end === "lock") {
                        assert.equal(finished.state.capture.kind, "closed");
                        const unlocked = step(logic, finished.state, snapshot({ at: at + 1, engine: "duplex", settings: show.settings }));
                        assert.equal(has(unlocked, "capture-open"), false);
                        const talk = step(logic, unlocked.state, event("talk-down", at + 2)).state;
                        assert.equal(has(step(logic, talk, event("indicator", at + 3, { shown: true })), "capture-open"), true);
                    } else {
                        const resumed = step(logic, finished.state, callback("capture-opened", finished.state.capture, at + 1)).state;
                        assert.equal(resumed.capture.kind, "open", end);
                        assert.notEqual(resumed.capture.op, shown.capture.op, end);
                    }
                }
            }
        }
    }],
    // The microphone and the keys while a confirmed screen task runs.
    ["correction-capture", logic => {
        for (const engine of ["chained", "dictation"]) {
            const open = correctable(logic, false, engine);
            assert.equal(has(open, "capture-open"), true, "an open call listens for a change");
            const s = step(logic, open.state, callback("capture-opened", open.state.capture, 46)).state;
            assert.equal(s.turn.kind, "thinking");
            assert.equal(has(open, "collect"), false, "the words are no request of their own");
            // The recorder's own readings touch neither the time limit nor Stop.
            for (const [type, extra] of [["input-sending", { on: true }], ["input-sending", { on: false }], ["input-unbroken", {}]]) {
                const heard = step(logic, s, callback(type, s.capture, 47, extra)).state;
                assert.equal(heard.turn.deadline, s.turn.deadline, type);
                assert.equal(logic.offersStop(heard), true, type);
                assert.deepEqual(heard.sound, { kind: "none" }, type);
            }
            // Each utterance gets a recorder of its own under the same task.
            const again = step(logic, s, callback("capture-rebind", s.capture, 48));
            assert.equal(has(again, "capture-close"), true);
            const next = step(logic, again.state, callback("capture-closed", again.state.capture, 49));
            assert.equal(has(next, "capture-open"), true);
            assert.deepEqual([next.state.action, next.state.turn], [s.action, s.turn]);
            // Jarvis's own line closes the microphone while it plays.
            const line = step(logic, s, callback("feedback", s.turn, 48, { cue: "line" }));
            assert.equal(has(line, "capture-close"), true);
            assert.equal(has(line, "playback-start"), false);
            const press = step(logic, s, event("talk-down", 1000));
            assert.equal(press.state.conversation.kind, "ended", "with Hold to talk off the press closes the call");
            assert.equal(has(press, "tool-cancel"), true);
        }
        for (const tool of ["screen.show", "fixture"]) {
            const other = correctable(logic, false, "chained", tool);
            assert.equal(has(other, "capture-open"), false, tool);
            assert.equal(logic.correctable(other.state), false, tool);
            assert.equal(has(step(logic, other.state, callback("task-change", other.state.action, 50, { text: "No, send it.", delegation: null })), "tool-cancel"), false, tool);
        }
    }],
    ["correction-hold", logic => {
        for (const engine of ["chained", "dictation", "duplex"]) {
            const task = correctable(logic, true, engine).state;
            assert.equal(task.capture.kind, "closed", "the microphone waits for the key");
            const press = step(logic, task, event("talk-down", 1000));
            assert.deepEqual([has(press, "tool-cancel"), has(press, "brain-cancel"), has(press, "capture-open")], [false, false, true], engine);
            assert.equal(press.talk.outcome, "started");
            const s = step(logic, press.state, callback("capture-opened", press.state.capture, 1001)).state;
            assert.deepEqual([s.capture.mode, s.turn.kind, s.action.kind], ["hold", "thinking", "running"]);
            // A silent hold, or one whose recorder never opened, ends nothing.
            for (const held of [s, press.state]) {
                const up = step(logic, held, event("talk-up", 1500));
                assert.deepEqual([up.state.conversation.kind, up.state.input.kind, up.state.action.kind], ["active", "released", "running"], engine);
                assert.equal(has(up, "tool-cancel"), false);
                assert.equal(has(up, "capture-close"), true);
            }
            // A recording that failed under the key ends that hold: another one
            // would fail and speak its line again for as long as it is down.
            if (engine !== "duplex") {
                const failed = step(logic, s, callback("capture-rebind", s.capture, 1200)).state;
                const closed = step(logic, failed, callback("capture-closed", failed.capture, 1201));
                assert.equal(has(closed, "capture-open"), false, engine);
                const up = step(logic, closed.state, event("talk-up", 1500)).state;
                assert.deepEqual([up.conversation.kind, up.action.kind, up.turn.kind], ["active", "running", "thinking"], engine);
                assert.equal(has(step(logic, up, event("talk-down", 2000)), "capture-open"), true, "the next press records again");
            }
            // The task can end under the key. The hold was for the task, so
            // its release closes no call and sends no request.
            const done = step(logic, s, callback("tool-done", s.action, 1400, { outcome: "completed" }));
            assert.equal(has(done, "capture-close"), true);
            const closed = step(logic, done.state, callback("capture-closed", done.state.capture, 1401, { speech: false })).state;
            const up = step(logic, closed, event("talk-up", 1500));
            assert.deepEqual([up.state.conversation.kind, up.state.turn.kind, has(up, "brain-send")], ["active", "thinking", false], engine);
            const stopped = step(logic, s, event("stop", 1500));
            assert.equal(has(stopped, "tool-cancel"), true, "Stop still ends the task");
            // The time limit can pass under the key, before the client ended.
            const expired = step(logic, s, callback("deadline", s.action, s.action.limit.deadline)).state;
            assert.equal(step(logic, expired, event("talk-up", s.action.limit.deadline + 1)).state.conversation.kind, "active", engine);
        }
    }],
    // A microphone that is lost beside a task ends neither the task nor the
    // call, also while words wait for the task's end. Nothing opens it again
    // before the task has ended. The call's own microphone then reports a
    // device that is still missing, as it does without a task.
    ["correction-device", logic => {
        for (const engine of ["chained", "dictation"]) for (const holdToTalk of [false, true]) for (const further of [false, true]) {
            const where = engine + " hold=" + holdToTalk + " further=" + further;
            let s = correctable(logic, holdToTalk, engine).state;
            if (holdToTalk) s = step(logic, s, event("talk-down", 1000)).state;
            s = step(logic, s, callback("capture-opened", s.capture, 1001)).state;
            const task = s.action;
            if (further) s = step(logic, s, callback("task-change", task, 1002, { text: "No, send it to Bob.", delegation: null })).state;
            const lost = step(logic, s, callback("capture-failed", s.capture, 1003, { reason: LOST }));
            assert.deepEqual([lost.state.conversation.kind, lost.state.fault.kind, lost.state.action, lost.state.turn], ["active", "none", s.action, s.turn], where);
            assert.deepEqual([lost.state.capture.kind, has(lost, "capture-open"), has(lost, "tool-cancel"), has(lost, "fault-record")], ["closed", false, false, false], where);
            const waits = holdToTalk ? step(logic, lost.state, event("talk-up", 1100)) : step(logic, lost.state, event("deadline", 1100));
            assert.deepEqual([waits.state.conversation.kind, has(waits, "capture-open")], ["active", false], where);
            const done = step(logic, waits.state, callback("tool-done", task, 1200, { outcome: "completed" }));
            assert.equal(has(done, "brain-send"), further, where);
            if (holdToTalk) continue;
            const over = step(logic, done.state, callback("brain-done", done.state.turn, 1300));
            assert.equal(has(over, "capture-open"), true, where + ": the call listens again");
            const missing = step(logic, over.state, callback("capture-failed", over.state.capture, 1301, { reason: LOST }));
            assert.equal(missing.state.fault.reason, LOST, where);
        }
        // The cloud voice's microphone is the call's own.
        const s = correctable(logic, false, "duplex").state;
        assert.equal(step(logic, s, callback("capture-failed", s.capture, 1003, { reason: LOST })).state.fault.reason, LOST);
    }],
    // A change that goes further: the task ends, and only its own end lets
    // the words start a turn. No card can stand between the two.
    ["correction-further", logic => {
        for (const [engine, delegation] of [["chained", null], ["dictation", null], ["duplex", "spoken-item"]]) for (const holdToTalk of [false, true]) {
            let s = correctable(logic, holdToTalk, engine).state;
            if (s.capture.kind === "opening") s = step(logic, s, callback("capture-opened", s.capture, 46)).state;
            const changed = step(logic, s, callback("task-change", s.action, 50, { text: "No, send it to Bob.", delegation }));
            assert.deepEqual(record(changed, "tool-cancel").map(e => e.target), [s.action.op]);
            assert.equal(changed.state.action.cancellation.kind, "changed", "the client's end names the change");
            assert.equal(has(changed, "brain-cancel"), true);
            assert.equal(has(changed, "brain-send"), false, "the words wait for the end of the task");
            assert.equal(logic.captureWanted(changed.state), false);
            assert.equal(logic.canPropose(changed.state), false, "no card before the task ended");
            assert.equal(logic.canStop(changed.state), true);
            assert.equal(logic.validate(changed.state), true);
            let waiting = step(logic, changed.state, callback("cancelled", changed.state.turn, 51)).state;
            if (waiting.capture.kind === "closing") waiting = step(logic, waiting, callback("capture-closed", waiting.capture, 52, { speech: true })).state;
            assert.equal(waiting.capture.kind, "closed");
            const card = step(logic, waiting, callback("approval", s.turn, 53, { id: "early", digest: "a".repeat(64), physical: false,
                text: "Fixture", tool: "screen.task", timeoutMs: 100, cancellable: true }));
            assert.equal(card.state.approval.kind, "none");
            const done = step(logic, waiting, callback("tool-done", s.action, 60, { outcome: "unknown" }));
            const order = kinds(done).filter(kind => ["tool-outcome", "brain-send"].includes(kind));
            assert.deepEqual(order, ["tool-outcome", "brain-send"], "the brain hears the end of the task first");
            const [send] = record(done, "brain-send");
            assert.deepEqual([send.text, send.spoken, send.changed, send.delegation ?? null], ["No, send it to Bob.", true, true, delegation]);
            assert.deepEqual([done.state.turn.kind, done.state.action.kind], ["thinking", "none"]);
            assert.equal(record(done, "transcript").length, engine === "duplex" ? 0 : 1, "the user's words show once");
            assert.equal(logic.canPropose(done.state), true);
            // Whatever ends the wait drops the words.
            for (const input of [event("stop", 55), event("close", 55), event("interrupt", 55), snapshot({ at: 55, engine, settings: s.settings, locked: true }),
                event("lease-ended", 55)]) {
                const dropped = step(logic, waiting, input).state;
                assert.equal(has(step(logic, dropped, callback("tool-done", s.action, 60, { outcome: "unknown" })), "brain-send"), false, input.type);
            }
            // The words can be judged while the key is down again. Its
            // silent release closes no call and keeps them.
            if (holdToTalk) {
                const held = step(logic, s, event("talk-down", 1000)).state;
                const again = step(logic, held, callback("task-change", s.action, 1100, { text: "No, send it to Bob.", delegation })).state;
                const up = step(logic, again, event("talk-up", 1200)).state;
                assert.deepEqual([up.conversation.kind, up.action.cancellation.kind], ["active", "changed"], engine);
                assert.equal(has(step(logic, up, callback("tool-done", s.action, 1300, { outcome: "unknown" })), "brain-send"), true, engine);
            }
            const late = step(logic, done.state, callback("task-change", s.action, 61, { text: "No, pay it.", delegation }));
            assert.equal(has(late, "brain-cancel"), false, "words of an ended task change nothing");
        }
        const s = correctable(logic, false, "chained").state;
        const expired = step(logic, s, callback("deadline", s.action, s.action.limit.deadline)).state;
        assert.equal(logic.correctable(expired), false, "the time limit does not move");
        assert.equal(logic.correctable(step(logic, s, event("stop", 50)).state), false);
    }],
    // Without a task a silent hold over a running turn closes the call.
    ["silent-hold-over-turn", logic => {
        const s = step(logic, duplexListening(logic, true), callback("delegation", duplexListening(logic, true).speech, 30, { id: "request", text: "test" })).state;
        assert.deepEqual([s.input.kind, s.turn.kind], ["held", "thinking"]);
        const up = step(logic, s, event("talk-up", 700)).state;
        assert.equal(step(logic, up, callback("capture-closed", up.capture, 701, { speech: false })).state.conversation.kind, "ended");
    }],
    ["correction-typed", logic => {
        const s = correctable(logic, true, "chained").state;
        assert.equal(logic.sayRefusal(s), "task");
        assert.equal(has(step(logic, s, event("say", 50, { text: "No, the blue one." })), "brain-send"), false);
        assert.equal(logic.sayRefusal(step(logic, s, event("stop", 50)).state), "busy");
        // The console's own words for a task, not those for other work.
        assert.notEqual(Composer.refusalText("task"), Composer.refusalText("busy"));
        assert.deepEqual(copy(Composer.draft("", "No, the blue one.", s)), { ok: false, reason: Composer.refusalText("task") });
    }],
    ["duplex-owner", logic => {
        const s = duplexListening(logic);
        const first = step(logic, s, callback("delegation", s.speech, 30, { id: "old", text: "first" }));
        const next = step(logic, first.state, callback("delegation", s.speech, 31, { id: "new", text: "second" }));
        assert.equal(next.effects.find(e => e.kind === "brain-send").owner, first.state.brain.op);
        assert.equal(has(next, "brain-cancel"), true);
        assert.equal(next.state.speech.op, s.speech.op);
        assert.equal(step(logic, next.state, callback("brain-done", first.state.turn, 32)).state.stale, next.state.stale + 1);
        const due = step(logic, duplexThinking(logic), callback("speech-due", duplexThinking(logic).speech, 620, { due: true })).state;
        assert.equal(logic.phaseOf(due), "speaking");
        const stopped = step(logic, due, event("stop", 621));
        assert.equal(stopped.state.speech.reply.kind, "none");
        assert.equal(stopped.state.conversation.kind, "active");
        assert.equal(stopped.state.speech.kind, "open");
        assert.equal(step(logic, due, callback("speech-idle", due.speech, 622)).state.speech.reply.kind, "due", "provider idle cannot invent reply completion");
    }],
    ["retired-inputs", logic => {
        for (const type of ["mute", "unmute", "mute-toggle", "wake"])
            assert.throws(() => logic.reduce(logic.initial(), event(type)), /session=event/);
        for (const key of ["mute", "followUp"]) {
            const s = copy(logic.initial());
            s[key] = { kind: "off" };
            assert.equal(logic.validate(s), false, key + " has no live state reader");
        }
        for (const kind of ["armed", "woken", "follow-up", "tapped"]) {
            const s = copy(logic.initial()); s.input = { kind };
            assert.equal(logic.validate(s), false);
        }
        assert.equal(logic.sayRefusal(ready(logic)), null, "typed input has no microphone privacy gate");
    }],
    // One automatic restart per user conversation (VGS-2408): a cause the
    // engine may restart ends the conversation with no fault and reopens an
    // open one; the restarted conversation's next failure shows the fault.
    ["voice-restart-once", logic => {
        for (const restart of [RESTART, STOPPED]) {
            const s = duplexListening(logic, false);
            const failed = (state, at) => callback("speech-failed", state.speech, at, { reason: "live=input-overflow", restart });
            const first = step(logic, s, failed(s, 40));
            const allowed = restart.kind === "restart";
            assert.equal(first.state.fault.kind, allowed ? "none" : "voice-connection");
            assert.equal(first.state.restart.kind, allowed ? "restarted" : "none");
            assert.deepEqual(record(first, "fault-record").map(e => [e.reason, e.category, e.action]),
                [["live=input-overflow", restart.category, allowed ? "restarted" : "stopped"]]);
            if (!allowed) continue;
            const second = step(logic, first.state, failed(first.state, 50));
            assert.equal(second.state.fault.kind, "voice-connection", "a second voice fault cannot restart");
            assert.equal(second.state.conversation.kind, "ended");
            assert.deepEqual(record(second, "fault-record").map(e => e.action), ["stopped"]);
        }
    }],
    ["restart-once", logic => {
        let s = thinking(logic, false);
        s = step(logic, s, snapshot({ at: 32, settings: { ...s.settings, sounds: true } })).state;
        assert.equal(s.input.kind, "conversation", "an open conversation listens between turns");
        const r = step(logic, s, failure(s, 40, RESTART));
        assert.deepEqual([r.state.fault, r.state.restart, r.state.conversation, r.state.input],
            [{ kind: "none" }, { kind: "restarted", category: "connection" }, { kind: "active", purpose: "conversation" }, { kind: "conversation", heard: false }]);
        assert.ok(r.state.gen > s.gen, "the restart is a new conversation");
        assert.notEqual(logic.phaseOf(r.state), "error");
        assert.equal(logic.captureWanted(r.state), true, "the open conversation listens again");
        assertNoConversationCue(r.state);
        assert.deepEqual(record(r, "fault-record"), [{ kind: "fault-record", gen: s.gen, op: r.effects.find(e => e.kind === "fault-record").op,
            reason: "net=request", category: "connection", action: "restarted" }]);
        assert.equal(r.effects.find(e => e.kind === "brain-close").target, s.brain.op, "the failed brain closes");
        // The restarted conversation's first user turn spends the allowance.
        const said = step(logic, r.state, event("say", 50, { text: "again" }));
        assert.equal(has(said, "brain-send"), true);
        assert.deepEqual(said.state.restart, { kind: "spent" });
        const second = step(logic, said.state, failure(said.state, 60, RESTART, "brain=stream-failed"));
        assert.deepEqual([second.state.fault, second.state.conversation.kind, second.state.restart],
            [{ kind: "error", reason: "brain=stream-failed", category: "connection" }, "ended", { kind: "spent" }]);
        assert.equal(logic.phaseOf(second.state), "error", "the second failure shows today's fault");
        assert.deepEqual(record(second, "fault-record").map(e => [e.reason, e.category, e.action]), [["brain=stream-failed", "connection", "stopped"]]);
        assert.equal(has(second, "capture-open"), false);
    }],
    ["restart-allowance", logic => {
        const spent = s => {
            const r = step(logic, s, failure(s, 40, RESTART)).state;
            const said = step(logic, r, event("say", 50, { text: "again" })).state;
            return step(logic, said, failure(said, 60, RESTART)).state;
        };
        const failed = spent(thinking(logic, false));
        assert.equal(failed.fault.kind, "error");
        // Talk clears the fault and starts a conversation the user asked for.
        const talk = step(logic, failed, event("talk-down", 400)).state;
        assert.deepEqual([talk.fault.kind, talk.conversation.kind, talk.restart], ["none", "active", { kind: "none" }]);
        const typed = step(logic, failed, event("say", 400, { text: "typed" })).state;
        assert.deepEqual(typed.restart, { kind: "none" }, "a typed message from an ended conversation starts a user conversation");
        const fresh = step(logic, spent(thinking(logic, false)), event("new-conversation", 400)).state;
        assert.deepEqual(fresh.restart, { kind: "none" });
        const settled = spent(thinking(logic, false));
        const changed = step(logic, settled, snapshot({ at: 400, settings: { ...settled.settings, model: "changed" } })).state;
        assert.deepEqual(changed.restart, { kind: "none" }, "a settings change starts fresh");
        const device = step(logic, settled, snapshot({ at: 400, settings: { ...settled.settings, microphone: "changed" } })).state;
        assert.deepEqual(device.restart, { kind: "spent" }, "a device change alone is no new user conversation");
        // The renewed allowance restarts once more.
        let again = step(logic, talk, callback("capture-closed", talk.capture, 401)).state;
        again = step(logic, again, callback("capture-opened", again.capture, 402)).state;
        again = step(logic, again, callback("final", again.turn, 403, { text: "next" })).state;
        assert.equal(again.turn.kind, "thinking");
        assert.deepEqual(step(logic, again, failure(again, 404, RESTART)).state.restart, { kind: "restarted", category: "connection" });
    }],
    ["restart-closed-inputs", logic => {
        const typed = step(logic, ready(logic, { holdToTalk: true }), event("say", 20, { text: "typed" })).state;
        for (const [label, s] of [["hold-to-talk", thinking(logic, true)], ["typed", typed]]) {
            assert.notEqual(s.input.kind, "conversation", label + ": no open input");
            const r = step(logic, s, failure(s, 40, RESTART));
            assert.deepEqual([r.state.fault, r.state.restart, r.state.conversation.kind, r.state.input.kind],
                [{ kind: "none" }, { kind: "restarted", category: "connection" }, "ended", "released"], label);
            assert.equal(logic.captureWanted(r.state), false, label + ": nothing listens");
            assert.equal(has(r, "capture-open") || has(r, "brain-send"), false, label);
            assert.equal(record(r, "fault-record")[0].action, "restarted", label);
            // The next conversation the user starts is the restarted one.
            const pressed = step(logic, r.state, event("talk-down", 400)).state;
            assert.deepEqual([pressed.conversation.kind, pressed.restart], ["active", { kind: "spent" }], label);
            const said = step(logic, r.state, event("say", 400, { text: "again" }));
            assert.deepEqual([said.state.turn.kind, said.state.restart], ["thinking", { kind: "spent" }], label);
            // Its failure shows today's fault; the conversation after that
            // allows a restart again.
            const second = step(logic, said.state, failure(said.state, 410, RESTART, "brain=stream-failed"));
            assert.deepEqual([second.state.fault, second.state.conversation.kind],
                [{ kind: "error", reason: "brain=stream-failed", category: "connection" }, "ended"], label);
            assert.deepEqual(record(second, "fault-record").map(e => e.action), ["stopped"], label);
            assert.equal(has(second, "capture-open"), false, label);
            const after = step(logic, second.state, event("talk-down", 500)).state;
            assert.deepEqual([after.fault.kind, after.conversation.kind, after.restart], ["none", "active", { kind: "none" }], label);
        }
    }],
    // Each way the user starts a conversation, a voice preview's promotion
    // included, gives the restart region the same next value.
    ["restart-user-start", logic => {
        const previewed = s => {
            let p = step(logic, s, event("preview", 390, { voice: "VoiceA" })).state;
            p = step(logic, p, callback("play", p.turn, 391, { interruptible: true })).state;
            return step(logic, p, callback("brain-done", p.turn, 392)).state;
        };
        const routes = [
            ["talk", s => step(logic, s, event("talk-down", 400)).state],
            ["typed", s => step(logic, s, event("say", 400, { text: "typed" })).state],
            ["preview-talk", s => step(logic, previewed(s), event("talk-down", 400)).state],
            ["preview-typed", s => step(logic, previewed(s), event("say", 400, { text: "typed" })).state]
        ];
        const cases = [
            [{ kind: "restarted", category: "connection" }, { kind: "spent" }],
            [{ kind: "spent" }, { kind: "none" }],
            [{ kind: "none" }, { kind: "none" }]
        ];
        for (const [route, enter] of routes) for (const [before, after] of cases) {
            const label = route + " from " + before.kind;
            const s = { ...ready(logic, { holdToTalk: route === "preview-talk" }), restart: before };
            assert.equal(s.conversation.kind, "ended", label);
            if (route.startsWith("preview")) assert.deepEqual([previewed(s).conversation.purpose, previewed(s).restart], ["preview", before], label);
            const started = enter(s);
            assert.deepEqual([started.conversation, started.restart], [{ kind: "active", purpose: "conversation" }, after], label);
        }
    }],
    ["restart-none-keeps-fault", logic => {
        for (const s of [thinking(logic, false), thinking(logic, true)]) {
            const r = step(logic, s, failure(s, 40, STOPPED, "brain=unauthorized status=401"));
            assert.deepEqual([r.state.fault, r.state.conversation.kind, r.state.restart],
                [{ kind: "error", reason: "brain=unauthorized status=401", category: "account" }, "ended", { kind: "none" }]);
            assert.equal(logic.canEngage(r.state), false);
            assert.equal(has(r, "capture-open"), false);
            assert.deepEqual(record(r, "fault-record").map(e => [e.gen, e.reason, e.category, e.action]),
                [[s.gen, "brain=unauthorized status=401", "account", "stopped"]]);
        }
    }],
    ["restart-gates", logic => {
        // A held approval ends with its conversation; the restart starts
        // no tool and confirms no release.
        const open = thinking(logic, false);
        for (const purpose of ["action", "release"]) {
            const held = step(logic, open, callback("approval", open.turn, 35, { id: "held", digest: "a".repeat(64), purpose,
                physical: true, text: "Fixture", tool: "fixture", timeoutMs: 100, cancellable: true })).state;
            assert.equal(held.approval.kind, "held");
            const r = step(logic, held, failure(held, 40, RESTART));
            assert.deepEqual([r.state.approval.kind, r.state.action.kind, r.state.restart.kind], ["none", "none", "restarted"], purpose);
            assert.equal(r.effects.find(e => e.kind === "approval-ended").target, held.approval.op, purpose);
            assert.equal(has(r, "tool-start") || has(r, "release-confirmed"), false, purpose);
            const late = step(logic, r.state, callback("confirm", held.approval, 1000, { id: "held", digest: "a".repeat(64), source: "key" }));
            assert.equal(has(late, "tool-start") || has(late, "release-confirmed"), false, purpose + ": the old hold confirms nothing");
        }
        // A locked screen cancels the turn: its failure is stale and opens nothing.
        const locked = step(logic, open, snapshot({ at: 35, settings: open.settings, locked: true })).state;
        assert.equal(locked.turn.kind, "cancelling");
        const late = step(logic, locked, callback("brain-failed", open.turn, 40, { reason: "net=request", restart: RESTART }));
        assert.deepEqual([late.state.conversation.kind, late.state.restart, late.state.stale], ["ended", { kind: "none" }, locked.stale + 1]);
        assert.equal(has(late, "capture-open") || has(late, "fault-record"), false);
        // A voice preview is no user conversation and never restarts.
        const preview = step(logic, ready(logic), event("preview", 50, { voice: "VoiceA" })).state;
        const previewed = step(logic, preview, failure(preview, 60, RESTART));
        assert.deepEqual([previewed.state.fault.kind, previewed.state.restart], ["error", { kind: "none" }]);
        assert.equal(record(previewed, "fault-record")[0].action, "stopped");
    }],
    // A gate that refuses Talk refuses the reopen, so the failure takes
    // today's path: its fault, a stopped record and no restart.
    ["restart-refused-reopen", logic => {
        const open = thinking(logic, false);
        const refused = { ...open, fault: { kind: "error", reason: "capture=failed", category: "other" } };
        assert.deepEqual([refused.turn.kind, refused.fault.kind, logic.canEngage(refused)], ["thinking", "error", false]);
        const r = step(logic, refused, failure(refused, 40, RESTART));
        assert.deepEqual([r.state.fault, r.state.conversation.kind, r.state.restart],
            [{ kind: "error", reason: "net=request", category: "connection" }, "ended", { kind: "none" }]);
        assert.deepEqual(record(r, "fault-record").map(e => e.action), ["stopped"]);
        assert.equal(has(r, "capture-open"), false);
    }],
    ["restart-refused-shape", logic => {
        const s = thinking(logic, false);
        for (const restart of [undefined, null, true, {}, { kind: "restart" }, { kind: "retry", category: "connection" },
            { kind: "restart", category: "unknown" }, { kind: "none", category: "other", extra: 1 }])
            assert.throws(() => logic.reduce(s, failure(s, 40, restart)), /session=brain-failed/, JSON.stringify(restart));
        for (const category of ["connection", "reply-cut", "service", "app-stopped", "account", "model", "setup", "other"])
            assert.equal(step(logic, s, failure(s, 40, { kind: "none", category })).state.fault.kind, "error", category);
    }],
    ["invalid-inputs", logic => {
        for (const at of [-1, NaN, Infinity]) assert.throws(() => logic.reduce(logic.initial(), event("stop", at)), /session=clock/);
        const s = thinking(logic);
        for (const timeoutMs of [0, -1, Infinity, null, "120"])
            assert.throws(() => logic.reduce(s, callback("tool", s.turn, 40, { tool: "fixture", timeoutMs, cancellable: true })), /session=tool-deadline/);
        assert.throws(() => logic.reduce(acting(logic), callback("tool-done", acting(logic).action, 50, { outcome: "finished" })), /session=tool-outcome/);
        assert.throws(() => logic.reduce(ready(logic), snapshot({ engine: undefined })), /session=engine/);
    }]
];

table.push(["tool-safety-level-keeps-call", logic => {
    const s = held(logic);
    const change = step(logic, s, event("snapshot", 25, { locked: false, configured: true,
        engine: s.engine.kind, settings: { ...s.settings, safetyLevel: "trusted" } }));
    assert.equal(change.state.gen, s.gen);
    assert.equal(change.state.approval.id, s.approval.id);
    assert.equal(change.state.settings.safetyLevel, "trusted");
}]);

for (const key of ["holdToTalk", "voiceProvider", "voice", "clonedVoice", "language", "brain", "model", "effort", "fallbacks", "customBaseUrl", "home", "cloudVision", "account", "voiceAccount"])
    table.push(["settings-" + key, logic => {
        const s = held(logic);
        const value = key === "holdToTalk" ? false : key === "fallbacks" ? [{ brain: "changed" }] : "changed";
        const r = step(logic, s, snapshot({ at: 50, settings: { ...s.settings, [key]: value } }));
        assert.deepEqual([r.state.gen, r.state.conversation.kind, r.state.approval.kind], [s.gen + 1, "ended", "none"]);
        assert.equal(r.effects.find(e => e.kind === "approval-ended").target, s.approval.op);
    }]);

const shapeCases = [
    ["fault-category", logic => { const s = thinking(logic); return step(logic, s, failure(s, 40, STOPPED)).state; },
        s => { s.fault.category = "unknown"; }],
    ["extra-state", logic => copy(logic.initial()), s => { s.extra = 1; }],
    ["counter", thinking, s => { s.stale = 0.5; }],
    ["settings", thinking, s => { s.settings = []; }],
    ["owner", thinking, s => { s.turn.op = 0; }],
    ["deadline", thinking, s => { s.turn.deadline = -1; }],
    ["capture-mode", listening, s => { s.capture.mode = "armed"; }],
    ["quiet-deadline", listening, s => { s.quiet.deadline = -1; }],
    ["silent-device", listening, s => { s.sound = { kind: "silent", device: "" }; }],
    ["finishing-input", listening, s => { s.input = { kind: "finishing-input", source: 0 }; }],
    ["held-heard", listening, s => { s.input.heard = "true"; }],
    ["held-missing-heard", listening, s => { delete s.input.heard; }],
    ["conversation-purpose", listening, s => { s.conversation.purpose = "unknown"; }],
    ["conversation-missing-purpose", listening, s => { delete s.conversation.purpose; }],
    ["history-epoch", listening, s => { s.history.epoch = -1; }],
    ["history-reset-reason", listening, s => { s.history = { kind: "reset", epoch: 1, reason: "unknown" }; }],
    ["history-reset-missing-reason", listening, s => { s.history = { kind: "reset", epoch: 1 }; }],
    ["speech-provisional-preview", duplexListening, s => { s.speech.preview = true; }],
    ["playback-admission", speaking, s => { s.playback.admission = { kind: "unknown" }; }],
    ["tool-cancel", acting, s => { s.action.cancellation = { kind: "unknown" }; }],
    ["tool-limit", acting, s => { s.action.limit = { kind: "pending", deadline: -1 }; }],
    ["reply-source", pendingReply, s => { s.playback.reply.source = 0; }],
    ["reply-shape", pendingReply, s => { s.playback.reply.extra = true; }],
    ["echo", listening, s => { s.duplex = { kind: "echo" }; }],
    ["hidden-shape", listening, s => { s.visibility = { kind: "hidden", saved: true }; }],
    ["bar-indicator-shape", listening, s => { s.barIndicator = { kind: "configured" }; }],
    ["bar-indicator-generation", listening, s => { s.barIndicator = { kind: "present", gen: -1 }; }],
    ["restart-missing", listening, s => { delete s.restart; }],
    ["restart-category", listening, s => { s.restart = { kind: "restarted", category: "unknown" }; }],
    ["restart-spent-category", listening, s => { s.restart = { kind: "spent", category: "connection" }; }],
    ["restart-kind", listening, s => { s.restart = { kind: "used" }; }],
    ["failure-key", listening, s => { s.failures = ["brain-failed:connection:extra"]; }],
    ["failure-repeat", listening, s => { s.failures = ["brain-failed:connection", "brain-failed:connection"]; }]
];
for (const [name, seed, mutate] of shapeCases) table.push(["wire-" + name, logic => {
    const s = seed(logic);
    assert.equal(logic.validate(s), true, name + " positive");
    mutate(s);
    assert.equal(logic.validate(s), false, name + " negative");
}]);
for (const [name, check] of table) check(Session);

// The published events discover the pair inputs. Required members prevent a
// broken enumeration from silently removing the admission/callback probes.
const events = copy(Session.EVENTS);
for (const required of ["talk-down", "talk-up", "stop", "capture-opened", "capture-closed", "final", "confirm", "deadline", "input-silent", "speech-input-ended", "speech-input-discarded"])
    assert.equal(events.includes(required), true, required);
const owners = {
    "capture-opened": "capture", "capture-closed": "capture", "capture-failed": "capture", "input-silent": "capture", "input-sound": "capture", "input-unbroken": "capture", "input-sending": "capture",
    partial: "turn", final: "turn", "collect-heard": "turn", "collect-failed": "turn", "brain-done": "turn", "brain-failed": "turn", "conversation-reset": "turn", cancelled: "turn", play: "turn", feedback: "turn",
    "playback-failed": "playback", played: "playback", flushed: "playback", tool: "turn", "tool-done": "action", approval: "turn", shown: "approval", confirm: "approval", "approval-cancel": "approval", "approval-input-failed": "approval",
    speak: "speech", "speech-due": "speech", transcript: "speech", "speech-idle": "speech", "speech-failed": "speech", delegation: "speech", "speech-input-ended": "speech", "speech-input-discarded": "speech",
    "voice-checked": "check", "voice-check-failed": "check", deadline: "quiet"
};
function fixture(type, s, at) {
    const owner = s[owners[type]] || {};
    return event(type, at, { gen: owner.gen ?? s.gen, op: owner.op ?? 99999,
        locked: false, configured: true, engine: s.engine.kind, echoCancel: s.duplex.kind === "full", settings: s.settings, shown: true, bar: "gone",
        text: "fixture", reason: type === "conversation-reset" ? "turn-limit" : "fixture", restart: RESTART, outcome: "completed", tool: "fixture", timeoutMs: 100, cancellable: true,
        interruptible: true, id: s.approval.id || "fixture", digest: s.approval.digest || "a".repeat(64), physical: true,
        source: "key", cue: "line", always: true, grantable: true, label: "Fixture kind", role: "user", stage: "partial", rev: 1, ask: null, due: true, waiting: true, on: true,
        result: "ready", device: "fixture.mic", capture: s.input.source || s.capture.op || 1, empty: false, speech: true, voice: "VoiceA" });
}
function invariants(before, e, r) {
    const s = r.state;
    assert.equal(Session.validate(s), true, e.type + " state shape");
    assert.ok(s.gen >= before.gen && s.stale >= before.stale && s.nextOp >= before.nextOp);
    if (!e.type.startsWith("voice-mute")) assert.deepEqual(s.voiceMute, before.voiceMute);
    if (!["hide", "show", "hidden"].includes(e.type) && before.visibility.kind !== "showing")
        assert.deepEqual(s.visibility, before.visibility);
    if (!["hide", "show", "hidden"].includes(e.type) && before.visibility.kind === "showing")
        assert.equal(s.visibility.kind, !Session.captureWanted(s)
            || e.type === "indicator" && e.shown === true && e.gen === s.gen ? "shown" : "showing");
    if (["opening", "open"].includes(s.capture.kind)) {
        assert.equal(s.visibility.kind === "shown" ? s.indicator.kind === "shown" : s.barIndicator.kind === "listening", true);
        if (s.visibility.kind !== "shown") assert.equal(s.barIndicator.gen, s.gen);
        assert.equal(s.playback.kind === "idle" || s.duplex.kind === "full" && s.engine.kind === "duplex"
            && ["playing", "flushing"].includes(s.playback.kind) && s.input.kind !== "check", true);
        assert.notEqual(s.fault.kind, "error");
        assert.notEqual(s.turn.kind, "cancelling");
        assert.equal(s.gate.kind === "up" || s.input.kind === "check" && s.gate.reason === "unconfigured", true);
        if (s.engine.kind === "duplex") assert.equal(s.speech.kind, "open");
    }
    for (const effect of r.effects) {
        assert.ok(Number.isSafeInteger(effect.op) && effect.op > 0);
        if (effect.kind === "playback-start") assert.equal(s.capture.kind === "closed"
            || s.duplex.kind === "full" && s.engine.kind === "duplex" && s.playback.kind === "playing"
                && ["opening", "open"].includes(s.capture.kind) && s.input.kind !== "check", true);
        if (effect.kind === "collect") assert.notEqual(s.engine.kind, "duplex");
        if (effect.kind === "speech-open") assert.equal(s.engine.kind, "duplex");
        if (effect.kind === "tool-start") assert.equal(s.conversation.kind, "active");
    }
}
const seeds = [ready(Session), listening(Session), listening(Session, false), thinking(Session), speaking(Session), acting(Session), held(Session),
    between(Session), duplexListening(Session), duplexReleased(Session), duplexThinking(Session), duplexSpeaking(Session), echoListening(Session), pendingReply(Session),
    step(Session, listening(Session), event("talk-up", 100)).state,
    ...[echoListening(Session), listening(Session, false)].map(s => step(Session, s, callback("input-unbroken", s.capture, 100)).state),
    step(Session, step(Session, echoListening(Session), callback("input-unbroken", echoListening(Session).capture, 100)).state, event("send", 101)).state,
    step(Session, acting(Session), event("stop", 50)).state,
    step(Session, hiddenListening(Session), event("show", 24)).state, Session.initial()];
let pairs = 0;
for (const seed of seeds) for (const a of events) for (const b of events) {
    let s = copy(seed);
    for (const [index, type] of [a, b].entries()) {
        const e = fixture(type, s, 1000 + index);
        const oldState = copy(s), oldEvent = copy(e);
        const r = step(Session, s, e);
        assert.deepEqual(s, oldState, "state input is immutable");
        assert.deepEqual(e, oldEvent, "event input is immutable");
        invariants(s, e, r);
        s = r.state;
    }
    pairs++;
}
assert.ok(pairs > 0, "event pair discovery completed");

// Each control changes a disposable production copy and runs its owning
// contract. It does not replace the function under test or a dependency.
const parent = os.tmpdir();
fs.mkdirSync(parent, { recursive: true });
const root = fs.mkdtempSync(path.join(parent, "jarvis-session-"));
const source = fs.readFileSync(file, "utf8");
let controls = 0;
try {
    const mutants = [
        ["speech-final", "{ text: e.text, spoken: true }", "{ text: e.text }", "spoken-authority"],
        ["speech-delegation", "delegation: e.id, spoken: true", "delegation: e.id", "spoken-authority"],
        ["speech-typed", "{ text: e.text }, e.at, 1", "{ text: e.text, spoken: true }, e.at, 1", "spoken-authority"],
        ["retired-capture-faults-successor", 'if (retiredCapture) { stale(s); break; }', 'if (false) { stale(s); break; }', "retired-capture-failure"],
        ["fault-keeps-category", 's.fault = Object.assign({}, fault, { category: e.restart.category });',
            's.fault = Object.assign({}, fault, { category: "other" });', "restart-none-keeps-fault"],
        ["fault-category-wire", 'if (region === "fault" && r.kind !== "none" && FAULT_CATEGORIES.indexOf(r.category) === -1) return false;',
            '', "wire-fault-category"],
        ["failure-key-wire", 'key.split(":").length !== 2 || ', '', "wire-failure-key"],
        ["failure-repeat-wire", 's.failures.length !== new Set(s.failures).size', 'false', "wire-failure-repeat"],
        ["local-failure-classification", 'e = Object.assign({}, e, { restart: restartFor(e.reason) });',
            'e = Object.assign({}, e, { restart: { kind: "none", category: "other" } });', "all-failure-routes", 3],
        ["timeout-classification", 'restart: restartFor("thinking-timeout")',
            'restart: { kind: "none", category: "other" }', "all-failure-routes"],
        ["failure-kind-allowance", 's.failures.indexOf(key) === -1', 's.restart.kind === "none"', "restart-per-kind"],

        ["voice-restart-route", 'failConversation(s, effects, e, { kind: "voice-connection", reason: e.reason });',
            's.fault = { kind: "voice-connection", reason: e.reason }; end(s, effects, e.at, "speech-failed", false);', "voice-restart-once"],
        ["voice-restart-permanent", 'e.restart.kind === "restart" && s.failures.indexOf(key) === -1',
            's.failures.indexOf(key) === -1', "voice-restart-once"],
        ["default-toggle", 'if (s.settings.holdToTalk !== true) return toggle(s, effects, at);', 'if (false) return toggle(s, effects, at);', "default-talk"],
        ["press-sends", '    closeCall(s, effects, at, "close");\n    return { outcome: "closed" };',
            '    finishInput(s, effects, at);\n    return { outcome: "finished" };', "press-closes-the-call"],
        ["send-failure-ends-the-call", ' || s.input.kind === "finishing-input" && s.settings.holdToTalk !== true;', ';', "send-in-noise"],
        ["send-flickers", 'if (s.sound.kind === "unbroken" && (s.engine.kind !== "duplex" || wordsWait(s))) break;', 'if (false) break;', "unbroken-sound"],
        ["empty-noise-keeps-send", 's.sound.kind === "unbroken" && (s.engine.kind !== "duplex" || wordsWait(s))', 's.sound.kind === "unbroken"', "unbroken-input"],
        ["send-reopens-in-noise", 's.sent = { kind: "waiting", source: source, began: s.turn.kind === "thinking" };', 'void source;', "send-in-noise"],
        ["interrupt-reopens", 'if (s.sent.kind === "waiting") s.sent.began = false;', '', "send-over-a-running-turn"],
        ["waiting-words-time-out", 'if (wordsWait(s)) s.turn.deadline = null;', 'if (false) s.turn.deadline = null;', "thinking-limit-starts-at-the-send"],
        ["send-after-the-words", 'if (s.turn.kind === "thinking" && !wordsWait(s)) break;', '', "thinking-limit-starts-at-the-send"],
        ["hold-repeat", 'if (s.input.kind === "held") return { outcome: "refused", reason: "held" };', 'if (false) return { outcome: "refused", reason: "held" };', "hold-release"],
        ["silent-tap-empty", 'if (e.empty) emptyInput(s, effects, e.at);', 'if (false) emptyInput(s, effects, e.at);', "silent-tap-cloud"],
        ["tap-capture-identity", ' || s.input.source !== e.capture', '', "silent-tap-cloud"],
        ["automatic-native-finish", 'if (s.input.heard) {', 'if (false) {', "automatic-native-result"],
        ["early-native-short-release", 'if (s.input.heard) {', 'if (false) {', "cloud-native-result-order"],
        ["preview-native-idle", 'if (previewConversation(s)) {\n            end(s, effects, e.at, "preview", false);', 'if (false) {\n            end(s, effects, e.at, "preview", false);', "preview-native-completion"],
        ["preview-stop-lifetime", 'if (previewConversation(s)) {\n            end(s, effects, e.at, "preview", true);', 'if (false) {\n            end(s, effects, e.at, "preview", true);', "preview-stop"],
        ["preview-no-close-cue", ' && !previewConversation(s) && s.settings.sounds === true', ' && s.settings.sounds === true', "preview-stop"],
        ["quiet-close", 'else closeCall(s, effects, at, "idle");', 'else void at;', "quiet-close"],
        ["quiet-partial", 'if (String(e.text).trim() !== "") activity(s, e.at);', 'if (false) activity(s, e.at);', "quiet-activity", 2],
        ["observation-fault", 's.sound = e.type === "input-silent" ? { kind: "silent", device: e.device } : { kind: "none" };',
            's.sound = e.type === "input-silent" ? { kind: "silent", device: e.device } : { kind: "none" }; s.fault = { kind: "error", reason: "silent", category: "other" };', "digital-silence"],
        ["unbroken-reading", 's.sound = { kind: "unbroken", deadline: e.at + UNBROKEN_CLOSE_MS };', 'void e;', "unbroken-input"],
        ["collection-false-deadline", 'if (s.turn.kind === "collecting") s.turn.deadline = null;', 'if (s.turn.kind === "collecting") s.turn.deadline = e.at + COLLECTION_TIMEOUT_MS;', "collection-delay"],
        ["indicator", ': s.indicator.kind === "shown");', ': (true || s.indicator.kind === "shown"));', "indicator-admission"],
        ["show-handoff", 's.indicator.kind === "shown" || !canCapture(s) ? "shown" : "showing"', '"shown"', "show-handoff"],
        ["show-unadmitted", 's.indicator.kind === "shown" || !canCapture(s) ? "shown" : "showing"',
            's.indicator.kind === "shown" || !captureWanted(s) ? "shown" : "showing"', "show-handoff"],
        ["show-cleanup-generation", 'effect(s, effects, "capture-close", { gen: s.capture.gen, target: s.capture.op })',
            'effect(s, effects, "capture-close", { target: s.capture.op })', "show-handoff"],
        ["hidden-indicator", 'barPresented(s) && s.barIndicator.kind === "listening" :', '(true || barPresented(s) && s.barIndicator.kind === "listening") :', "hidden-admission"],
        ["hidden-generation", ' && s.barIndicator.gen === s.gen', '', "hidden-admission"],
        ["hidden-store", 'effect(s, effects, "hidden-store", { hidden: true });', 'void effects;', "hidden-choice"],
        ["hidden-restore", 'case "hidden":\n        s.visibility = { kind: "hidden" };', 'case "hidden":\n        s.visibility = { kind: "shown" };', "hidden-choice"],
        ["play-before-close", '&& (s.capture.kind === "closed" || overlapping(s)', '&& (true || overlapping(s)', "half-duplex"],
        ["correction-turn-order", 'cancellation = { kind: "changed", text: e.text, delegation: e.delegation };',
            'cancellation = { kind: "requested" }; think(s, effects, { text: e.text, spoken: true, changed: true }, e.at);', "correction-further"],
        ["correction-readings", 'if (correctable(s)) break;', '', "correction-capture"],
        ["correction-release", 's.fault.kind === "none" && (s.input.heard || !correctable(s))', 's.fault.kind === "none"', "correction-hold"],
        ["show-reopens-capture", '&& !(s.action.kind === "running" && s.action.tool === "screen.show")', '', "show-capture"],
        ["echo-route-required", 'e.engine === "duplex" && e.echoCancel === true', 'e.engine === "duplex"', "echo-route-admission"],
        ["approval-id", 'e.id !== approval.id', '(false && e.id !== approval.id)', "approval-identity"],
        ["release-behind-line", "if (behindLine) announceRelease(s, e.at);", "void behindLine;", "card-waits-for-line"],
        ["approval-draw", 'e.at - approval.shownAt < APPROVAL_DRAW_MS', 'false', "approval-identity"],
        ["question-early-speech", 'at - hold.shownAt >= APPROVAL_DRAW_MS', 'true', "question-presentation"],
        ["question-expiry", 'hold.deadline - at < APPROVAL_TIMEOUT_MS', 'false', "question-presentation"],
        ["question-stop", 'if (!question) s.input = releasedInput(s);', 's.input = releasedInput(s);', "question-presentation"],
        ["question-talk-before-quiet", 'at - s.approval.playedAt < VOICE_QUIET_MS', 'false', "question-recording"],
        ["question-talk-repeat", '|| s.approval.since !== null', '', "question-recording"],
        ["question-before-close", '|| s.capture.kind !== "closed"\n                || (approval.since', '\n                || (approval.since', "question-recording"],
        ["question-core-closure", 'hold.recordingClosed && at - hold.shownAt', 'at - hold.shownAt', "question-presentation"],
        ["question-key", '["key", "button", "voice"].indexOf(e.source)', '["button", "voice"].indexOf(e.source)', "question-press"],
        ["question-no", 'e.type === "confirm" ? "yes" : "no"', '"yes"', "question-press"],
        ["question-withdrawal", 'if (s.playback.source === s.approval.op) flushPlayback(s, effects);', 'void effects;', "question-withdrawal"],
        ["stop-tool-cancel", 's.action.cancellation.kind !== "available"', 'false', "tool-lifetime"],
        ["brain-retain", 'if (s.brain.kind === "closed") s.brain =', 'if (true) s.brain =', "brain-lifetime"],
        ["history-reset-epoch", 'epoch: s.history.epoch + 1, reason: reason', 'epoch: s.history.epoch, reason: reason', "new-conversation"],
        ["history-attempted-message", 'userTranscript(s, effects, e.text, 1, s.turn.origin, "context-reset");', 'void e.text;', "turn-limit-reset"],
        ["relay-protects-uncaptioned-input", '!s.turn.heard && s.turn.partial.trim() === ""', 's.turn.partial.trim() === ""', "answer-preserves-detected-speech"],
        ["stale-op", 'e.op === owner.op', 'true', "stale-callbacks"],
        ["close-idle", 'if (!canClose(s)) return;', 'if (!canStop(s)) return;', "control-states"],
        ["phase-priority", 'if (s.approval.kind === "held") return "confirming";', 'if (false) return "confirming";', "phase-priority"],
        ["voice-mute-store", 'effect(s, effects, "voice-mute-store", { muted: s.voiceMute.kind === "on" });', 'void effects;', "voice-mute-and-cues"],
        ["cue-stop", 's.cue = soundedClose ? { kind: "pending", cue: "stop" } : { kind: "none" };', 's.cue = { kind: "none" };', "voice-mute-and-cues"],
        ["pending-reply", 'reply.kind === "waiting" && reply.gen === s.gen', 'false && reply.kind === "waiting" && reply.gen === s.gen', "feedback-reply-ownership"],
        ["restart-every-time", 'e.restart.kind === "restart" && s.failures.indexOf(key) === -1', 'e.restart.kind === "restart"', "restart-once"],
        ["restart-without-engine", 'e.restart.kind === "restart" && s.failures.indexOf(key) === -1', 's.failures.indexOf(key) === -1', "restart-none-keeps-fault"],
        ["restart-no-reopen", 'if (open) start(s, effects, "conversation", e.at);', 'void open;', "restart-once"],
        ["restart-reopens-closed", 'var open = s.input.kind === "conversation" || s.input.kind === "finishing-input" && s.settings.holdToTalk !== true;', 'var open = true;', "restart-closed-inputs"],
        ["restart-unspent", 'if (s.restart.kind === "restarted") s.restart = { kind: "spent" };', 'void s;', "restart-once"],
        ["restart-unrenewed", 'userConversation(s);\n        if (soundStart && s.settings.sounds === true)', 'if (soundStart && s.settings.sounds === true)', "restart-user-start"],
        ["restart-typed-unrenewed", 'userConversation(s);\n    }\n    spendRestart(s);', '}\n    spendRestart(s);', "restart-user-start"],
        ["restart-preview-unrenewed", '\n    userConversation(s);\n', '\n', "restart-user-start"],
        ["restart-renewed-after-restart", 's.restart.kind === "restarted" ? { kind: "spent" } : { kind: "none" }', '{ kind: "none" }', "restart-closed-inputs"],
        ["restart-record-action", 'action: restarting ? "restarted" : "stopped"', 'action: "stopped"', "restart-once"],
        ["restart-preview", ' && !previewConversation(s) && canEngage(s);', ' && canEngage(s);', "restart-gates"],
        ["restart-ungated", ' && canEngage(s);\n    var open', ';\n    var open', "restart-refused-reopen"],
        ["restart-any-category", '\n        && FAULT_CATEGORIES.indexOf(restart.category) !== -1;', ';', "restart-refused-shape"],
        ["restart-region-category", 'if (region === "restart" && r.kind === "restarted" && FAULT_CATEGORIES.indexOf(r.category) === -1) return false;', '', "wire-restart-category"]
    ];
    for (const [name, needle, replacement, row, matches = 1] of mutants) {
        assert.equal(source.split(needle).length - 1, matches, name + " mutation match");
        const changed = source.split(needle).join(replacement);
        assert.notEqual(changed, source);
        const target = path.join(root, name + ".js");
        fs.writeFileSync(target, changed);
        assert.throws(() => table.find(([key]) => key === row)[1](load(target)), assert.AssertionError, name + " must turn its contract red");
        controls++;
    }
} finally { fs.rmSync(root, { recursive: true, force: true }); }
console.log("test-jarvis-session: ok contracts=" + table.length + " pairs=" + pairs + " controls=" + controls);
