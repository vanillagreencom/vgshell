#!/usr/bin/env node
// In-memory adapters and clock exercise the production effect owner. No
// child, socket, network or audio exists, so this needs no process namespace.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");
const Session = load(path.resolve(__dirname, "../shell/plugins/vgs.jarvis/Session.js"));
const file = path.resolve(__dirname, "../shell/plugins/vgs.jarvis/backend/session-runner.js");
const Owner = require(file);

function world(implementation = Owner, synchronous = false, session = Session) {
    let at = 0;
    const timers = new Map(), calls = [], published = [], trace = [];
    const pending = {}, connections = new Map();
    const port = name => (e, done, failed) => {
        calls.push({ name, e });
        trace.push(name);
        if (done) pending[name] = done;
        if (failed) pending[name + "-failed"] = failed;
        if (synchronous && done && ["open", "close"].includes(name)) done();
    };
    const runner = new implementation.SessionRunner(session, {
        talkWaiting: reason => calls.push({ name: "talk-wait", reason }),
        voiceMute: { store: value => calls.push({ name: "voice-mute-store", value }) },
        hidden: { store: value => calls.push({ name: "hidden-store", value }) },
        transcript: port("transcript"),
        capture: { open: port("open"), close: port("close"), collect: port("collect") },
        brain: {
            send: (e, done) => {
                if (!connections.has(e.owner)) connections.set(e.owner, { kind: "open", gen: e.gen });
                assert.equal(connections.get(e.owner).kind, "open");
                assert.equal(connections.get(e.owner).gen, e.gen);
                port("send")(e, done);
            },
            cancel: port("cancel"),
            close: e => {
                const connection = connections.get(e.target);
                assert.ok(connection, "close addresses a connection actually acquired by send");
                assert.equal(connection.kind, "open");
                assert.equal(connection.gen, e.gen);
                connection.kind = "closed";
                port("brain-close")(e);
            },
            outcome: port("outcome"),
            reset: port("brain-reset")
        },
        playback: { start: port("play"), flush: port("flush") },
        restart: () => ({ kind: "none", category: "other" }),
        audit: { fault: port("fault-record") },
        tools: { start: port("tool"), cancel: port("tool-cancel"), outcome: port("outcome"), sync: () => {}, close: () => {} },
        approval: { show: port("approval"), end: port("approval-end"), refused: port("confirm-refused") },
        speech: { open: (e, events) => { calls.push({ name: "speech-open", e }); pending.speech = events; },
            close: port("speech-close"), flush: port("speech-flush"), release: port("speech-release") }
    }, {
        now: () => at,
        set: (fn, ms) => {
            const timer = {};
            timers.set(timer, { fn, deadline: at + ms });
            return timer;
        },
        clear: timer => timers.delete(timer)
    }, (s, phase, talk) => {
        published.push({ s: JSON.parse(JSON.stringify(s)), phase, talk });
        trace.push("publish:" + s.capture.kind);
    });
    const dispatch = (type, values = {}) => runner.dispatch({ type, ...values });
    const tick = time => {
        at = time;
        for (let limit = 0; limit < 10; limit++) {
            const due = [...timers].find(([, v]) => v.deadline <= at);
            if (!due) return;
            timers.delete(due[0]);
            due[1].fn();
        }
        assert.fail("deadline owner rescheduled an expired deadline");
    };
    dispatch("snapshot", { locked: false, engine: "chained", configured: true, settings: { holdToTalk: true } });
    dispatch("indicator", { gen: runner.state.gen, shown: true, bar: "gone" });
    return { runner, dispatch, tick, timers, pending, calls, published, trace, connections };
}

function thinking(w) {
    w.dispatch("talk-down");
    w.pending.open();
    w.pending.collect("partial", "partial");
    assert.equal(w.runner.state.turn.partial, "partial");
    w.pending.collect("final", "final");
    w.pending.close();
    assert.equal(w.runner.state.turn.kind, "thinking");
}
const tests = [
    ["closed-history-reset", impl => {
        const w = world(impl);
        const epoch = w.runner.state.history.epoch;
        w.dispatch("new-conversation");
        assert.equal(w.runner.state.conversation.kind, "ended");
        assert.equal(w.runner.state.history.epoch, epoch + 1);
        const reset = w.calls.find(call => call.name === "brain-reset");
        assert.ok(reset, "reset reaches the backend while no brain connection is active");
        assert.equal(reset.e.gen, w.runner.state.gen);
        assert.equal(w.calls.some(call => call.name === "open" || call.name === "send" || call.name === "play"), false);
        w.runner.close();
    }],
    ...["start", "line"].map(cue => ["feedback-deadline-" + cue, (impl, session = Session) => {
        const w = world(impl, false, session);
        if (cue === "line") thinking(w);
        w.dispatch("snapshot", { locked: false, engine: "chained", configured: true, settings: { holdToTalk: cue !== "start", sounds: true } });
        if (cue === "start") w.dispatch("talk-down");
        else {
            w.dispatch("feedback", { gen: w.runner.state.turn.gen, op: w.runner.state.turn.op, cue: "line" });
            w.pending.send("brain-done");
        }
        assert.equal(w.runner.state.playback.kind, "feedback");
        assert.equal(w.runner.state.playback.cue, cue);
        w.tick(w.runner.state.playback.deadline);
        assert.equal(w.runner.state.fault.reason, "playback-timeout");
        assert.equal(w.runner.state.playback.kind, "flushing");
        assert.equal(w.calls.at(-1).name, "flush");
        assert.equal(w.timers.size, 0, "the expired feedback timer is removed");
        w.pending.flush();
        w.pending.play();
        assert.equal(w.runner.state.playback.kind, "idle");
        assert.equal(w.runner.state.capture.kind, "closed");
        w.runner.close();
    }]),
    ["delegation-identity", impl => {
        const w = world(impl);
        w.dispatch("snapshot", { locked: false, engine: "duplex", configured: true, settings: {} });
        w.dispatch("talk-down");
        w.pending.open();
        w.pending.speech.delegation({ id: "fixture", text: "transcript context" });
        assert.equal(w.runner.state.turn.kind, "thinking");
        assert.equal(w.calls.find(value => value.name === "send").e.delegation, "fixture");
        assert.equal(w.calls.find(value => value.name === "send").e.text, "transcript context");
        w.runner.close();
        const stale = w.runner.state.stale;
        w.pending.speech.delegation({ id: "old", text: "old context" });
        assert.equal(w.runner.state.stale, stale + 1);
        assert.equal(w.calls.filter(value => value.name === "send").length, 1);
    }],
    ["speech-due-identity", impl => {
        const w = world(impl);
        w.dispatch("snapshot", { locked: false, engine: "duplex", configured: true, settings: {} });
        w.dispatch("talk-down");
        w.pending.open();
        w.pending.speech.delegation({ id: "fixture", text: "transcript context" });
        w.pending.speech.due(true);
        assert.equal(w.runner.state.speech.reply.kind, "due", "the voice's due words reach the session");
        assert.equal(w.published.at(-1).phase, "speaking");
        w.pending.speech.due(false);
        assert.deepEqual([w.runner.state.speech.reply.kind, w.published.at(-1).phase], ["none", "thinking"], "dropped words leave no reply due");
        w.pending.speech.due(true);
        w.runner.close();
        const stale = w.runner.state.stale;
        w.pending.speech.due(true);
        assert.equal(w.runner.state.stale, stale + 1, "a closed session's due words are stale");
    }],
    ["speech-deadlines", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        const quiet = w.runner.state.quiet.deadline;
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [quiet]);
        w.tick(100000);
        assert.equal(w.runner.state.turn.kind, "collecting");
        w.dispatch("talk-up");
        w.pending.close();
        w.tick(160000);
        assert.equal(w.runner.state.turn.kind, "collecting", "missing captions do not decide silence or a fault");
        assert.equal(w.runner.state.fault.kind, "none");
        w.pending.collect("final", "fixture");
        assert.equal(w.runner.state.turn.kind, "thinking");
        w.runner.close();
        const p = world(impl);
        thinking(p);
        p.pending.send("play", { interruptible: true });
        p.pending.send("brain-done");
        assert.equal([...p.timers.values()][0]?.deadline, 300000);
        p.tick(300000);
        assert.equal(p.runner.state.fault.reason, "playback-timeout");
        assert.equal(p.calls.at(-1).name, "flush");
        p.pending.flush();
        p.pending.play();
        assert.equal(p.runner.state.playback.kind, "idle");
        assert.equal(p.timers.size, 0);
        p.runner.close();
    }],
    // A published voice mute is already stored; a failed store publishes
    // nothing and reaches the daemon.
    ["durable-voice-mute", impl => {
        const w = world(impl);
        let stored = false;
        w.runner.ports.voiceMute.store = value => { stored = value; };
        const publish = w.runner.publish;
        w.runner.publish = (state, phase) => {
            assert.equal(stored, state.voiceMute.kind === "on");
            publish(state, phase);
        };
        w.dispatch("voice-mute-toggle");
        assert.equal(stored, true);
        w.dispatch("voice-mute-toggle");
        assert.equal(stored, false);
        const failure = new Error("jarvis: voice-mute=fixture-write-failed");
        w.runner.ports.voiceMute.store = () => { throw failure; };
        const publications = w.published.length;
        assert.throws(() => w.dispatch("voice-mute-toggle"), error => error === failure);
        assert.equal(w.published.length, publications, "failed storage cannot publish changed voice mute");
    }],
    ["durable-hidden", impl => {
        const w = world(impl);
        let stored = false;
        const stores = [];
        w.runner.ports.hidden.store = value => { stores.push(value); stored = value; };
        const publish = w.runner.publish;
        w.runner.publish = (state, phase) => {
            assert.equal(stored, state.visibility.kind === "hidden", "publication follows durable choice");
            publish(state, phase);
        };
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "present" });
        w.dispatch("hide");
        assert.equal(stored, true);
        w.dispatch("hide");
        w.dispatch("show");
        assert.equal(stored, false);
        w.dispatch("show");
        assert.deepEqual(stores, [true, false], "only changed choices store");
        w.runner.close();
    }],
    ["hidden-store-failure", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "present" });
        const failure = new Error("jarvis: hidden=write-failed");
        w.runner.ports.hidden.store = () => { throw failure; };
        const publications = w.published.length;
        assert.throws(() => w.dispatch("hide"), error => error === failure);
        assert.equal(w.published.length, publications, "failed storage cannot publish the changed hidden choice");
        assert.equal(w.calls.at(-1).name, "close", "failed storage still consumes privacy cleanup");
        assert.equal(w.runner.state.capture.kind, "closing");
        w.pending.close();
        w.runner.close();
    }],
    ["router-ports", impl => {
        const w = world(impl);
        const syncs = [];
        let closed = 0;
        w.runner.ports.tools.sync = state => syncs.push(state);
        w.runner.ports.tools.close = () => { closed++; };
        w.dispatch("confirm", { gen: w.runner.state.gen, id: "unknown", digest: "a".repeat(64), source: "key" });
        assert.equal(w.calls.at(-1)?.name, "confirm-refused");
        assert.equal(w.calls.at(-1)?.e.reason, "no-hold");
        assert.equal(syncs.at(-1), w.runner.state);
        thinking(w);
        w.pending.send("approval", { id: "test", digest: "a".repeat(64), physical: false,
            text: "Fixture", tool: "fixture", timeoutMs: 1000, cancellable: true });
        assert.equal(w.pending.approval, undefined, "the show port cannot acknowledge drawing");
        w.dispatch("shown", { gen: w.runner.state.gen, op: w.runner.state.approval.op, id: "test" });
        w.tick(700);
        w.dispatch("confirm", { gen: w.runner.state.gen, id: "test", digest: "a".repeat(64), source: "button" });
        assert.equal(w.calls.at(-1).name, "tool");
        assert.equal(w.calls.at(-1).e.confirmed, "button");
        w.pending.tool("completed");
        assert.equal(w.calls.at(-1).name, "outcome");
        w.runner.close();
        w.runner.close();
        assert.equal(closed, 1);
    }],
    ["audio-failure", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending["open-failed"]("provider-disconnected");
        assert.equal(w.runner.state.fault.reason, "provider-disconnected");
        assert.equal(w.runner.state.capture.kind, "closing");
        w.pending.close();
        assert.equal(w.runner.state.capture.kind, "closed");
    }],
    ["capture-close-outcome", impl => {
        for (const speech of [false, true]) {
            const w = world(impl);
            w.dispatch("snapshot", { locked: false, engine: "duplex", configured: true, settings: { holdToTalk: true } });
            w.dispatch("talk-down");
            w.pending.open();
            const capture = w.runner.state.capture.op;
            w.dispatch("talk-up");
            assert.equal(w.runner.state.input.kind, "finishing-input");
            w.pending.close({ speech });
            assert.equal(w.runner.state.conversation.kind, speech ? "active" : "ended",
                "Audio's explicit capture outcome reaches the closing identity");
            if (speech) {
                w.pending.speech.inputEnded({ capture, empty: false });
                assert.equal(w.runner.state.input.kind, "released");
                assert.equal(w.runner.state.conversation.kind, "active");
            }
            w.runner.close();
        }
    }],
    ["capture-close-failure", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        w.dispatch("talk-up");
        w.pending["close-failed"](new Error("capture-fixture"));
        assert.equal(w.runner.state.fault.reason, "capture-fixture");
        assert.equal(w.runner.state.capture.kind, "closed");
        assert.equal(w.runner.state.conversation.kind, "ended");
        w.runner.close();
    }],
    ["collect-failure", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        const turn = w.runner.state.turn;
        w.pending["collect-failed"]("speech=fixture");
        assert.equal(w.runner.state.turn.kind, "none", "the failure reaches the collection's turn");
        assert.equal(w.runner.state.fault.reason, "speech=fixture");
        assert.equal(turn.kind, "collecting");
    }],
    ["completed-connection", (impl, session = Session) => {
        for (const boundary of ["lease", "close", "settings"]) {
            const w = world(impl, false, session);
            thinking(w);
            const sent = w.calls.find(c => c.name === "send").e;
            w.pending.send("brain-done");
            assert.equal(w.runner.state.turn.kind, "none");
            assert.equal(w.connections.get(sent.owner).kind, "open", "done leaves the connection acquired");
            if (boundary === "lease") w.runner.close();
            else if (boundary === "close") w.dispatch("close");
            else w.dispatch("snapshot", { locked: false, engine: "chained", configured: true, settings: { model: "new" } });
            assert.equal(w.connections.get(sent.owner).kind, "closed", boundary + " releases the completed owner");
            const closes = w.calls.filter(c => c.name === "brain-close");
            assert.equal(closes.length, 1);
            assert.equal(closes[0].e.target, sent.owner);
            assert.equal(closes[0].e.gen, sent.gen);
            w.runner.close();
            assert.equal(w.calls.filter(c => c.name === "brain-close").length, 1, "close is idempotent");
            assert.equal(w.timers.size, 0);
        }
    }],
    ["completed-tool-outcome", impl => {
        const w = world(impl);
        thinking(w);
        const sent = w.calls.find(c => c.name === "send").e;
        w.pending.send("tool", { tool: "fixture", timeoutMs: 100, cancellable: true });
        const tool = w.calls.find(c => c.name === "tool").e;
        w.pending.send("brain-done");
        w.dispatch("stop");
        assert.equal(w.connections.get(sent.owner).kind, "open", "Stop retains the conversation adapter");
        w.pending.tool("completed");
        const outcome = w.calls.at(-1);
        assert.equal(outcome.name, "outcome");
        assert.equal(outcome.e.target, sent.op);
        assert.equal(outcome.e.gen, sent.gen);
        assert.equal(outcome.e.source, tool.op);
        assert.equal(outcome.e.outcome, "completed");
        assert.equal(w.connections.get(sent.owner).kind, "open", "the outcome keeps the conversation adapter");
        w.runner.close();
        assert.equal(w.connections.get(sent.owner).kind, "closed", "lease end releases the retained adapter");
    }],
    ["synchronous-queue", impl => {
        const w = world(impl, true);
        w.dispatch("talk-down");
        assert.equal(w.runner.state.capture.kind, "open");
        assert.equal(w.runner.state.turn.kind, "collecting");
        assert.deepEqual(w.calls.map(c => c.name), ["open", "collect"]);
        assert.deepEqual(w.published.slice(-2).map(p => p.s.capture.kind), ["opening", "open"]);
        assert.deepEqual(w.trace.slice(-3), ["open", "collect", "publish:open"]);
    }],
    ["identity", impl => {
        const w = world(impl);
        thinking(w);
        const old = w.pending.send;
        w.dispatch("stop");
        old("brain-done");
        assert.equal(w.runner.state.turn.kind, "cancelling");
        assert.equal(w.runner.state.stale, 1);
        w.pending.cancel();
        assert.equal(w.runner.state.turn.kind, "none");
        assert.equal(w.runner.state.brain.kind, "acquired");
        assert.equal(w.runner.state.conversation.kind, "active");
        assert.equal(w.runner.state.quiet.kind, "waiting");
        w.runner.close();
        assert.equal(w.timers.size, 0);
    }],
    ["talk-wait", impl => {
        const w = world(impl);
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: false, bar: "gone" });
        w.dispatch("talk-down");
        const waits = () => w.calls.filter(c => c.name === "talk-wait").map(c => c.reason);
        w.tick(2999);
        assert.deepEqual(waits(), []);
        w.tick(3000);
        assert.deepEqual(waits(), ["orb"]);
        assert.equal(w.runner.state.fault.reason, "capture-indicator-timeout");
        assert.equal(w.runner.state.conversation.kind, "ended");
        assert.equal(w.calls.some(c => c.name === "open"), false);
        w.tick(6000);
        w.dispatch("talk-down");
        w.dispatch("indicator", { gen: w.runner.state.gen, shown: true, bar: "gone" });
        w.pending.open();
        w.tick(9000);
        assert.equal(w.runner.state.capture.kind, "open");
        assert.deepEqual(waits(), ["orb"]);
        assert.deepEqual(w.published.filter(p => p.talk).map(p => p.talk.outcome), ["started", "started"]);
        w.runner.close();
    }],
    ["talk-wait-retired", impl => {
        for (const event of ["snapshot", "talk-up", "new-conversation"]) {
            const w = world(impl);
            w.dispatch("indicator", { gen: w.runner.state.gen, shown: false, bar: "gone" });
            w.dispatch("talk-down");
            w.dispatch(event, { locked: true, engine: "chained", configured: true, settings: w.runner.state.settings });
            w.tick(3000);
            assert.equal(w.calls.some(c => c.name === "talk-wait"), false, event);
            assert.equal(w.runner.state.fault.kind, "none", event);
            w.runner.close();
        }
    }],
    ["talk-wait-recorder", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        w.dispatch("talk-up");
        w.tick(300);
        w.dispatch("talk-down");
        w.tick(3300);
        w.tick(6300);
        assert.deepEqual(w.calls.filter(c => c.name === "talk-wait").map(c => c.reason), ["capture-closing"]);
        assert.equal(w.runner.state.fault.kind, "none");
        assert.equal(w.runner.state.capture.kind, "closing");
        w.pending.close();
        w.pending.open();
        assert.equal(w.runner.state.capture.kind, "open");
        w.runner.close();
    }],
    ["deadlines", impl => {
        const w = world(impl);
        thinking(w);
        assert.equal(w.timers.size, 1);
        w.tick(59999);
        assert.equal(w.runner.state.turn.kind, "thinking");
        w.tick(60000);
        assert.equal(w.runner.state.turn.kind, "cancelling");
        assert.equal(w.runner.state.fault.reason, "thinking-timeout");
        w.tick(61999);
        assert.equal(w.calls.some(c => c.name === "brain-close"), false);
        w.tick(62000);
        assert.equal(w.runner.state.turn.kind, "none");
        assert.equal(w.calls.at(-1).name, "brain-close");
        w.runner.close();
        assert.equal(w.timers.size, 0);
    }],
    ["approval-schedules-full-interval", impl => {
        const w = world(impl); thinking(w); w.tick(10000);
        w.pending.send("approval", { id: "late", digest: "a".repeat(64), physical: true,
            text: "Fixture", tool: "fixture", timeoutMs: 1000, cancellable: false });
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [70000]);
        w.tick(60000);
        assert.equal(w.runner.state.approval.kind, "held");
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [70000]);
        w.tick(65000);
        w.dispatch("approval-cancel", { gen: w.runner.state.gen, id: "late" });
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [125000]);
        w.tick(125000);
        assert.equal(w.runner.state.fault.reason, "thinking-timeout");
    }],
    ["approval-and-tool", impl => {
        const w = world(impl);
        thinking(w);
        w.pending.send("approval", { id: "test", digest: "a".repeat(64),
            physical: true, text: "Fixture", tool: "fixture", timeoutMs: 50, cancellable: true });
        w.runner.dispatch({ type: "shown", gen: w.runner.state.gen,
            op: w.runner.state.approval.op, id: "test" });
        assert.equal(w.runner.state.approval.shownAt, 0);
        w.pending.send("tool", { tool: "blocked", timeoutMs: 10, cancellable: true });
        assert.equal(w.calls.some(c => c.name === "tool"), false);
        w.dispatch("approval-cancel", { id: "test", gen: w.runner.state.gen });
        assert.equal(w.calls.at(-1).name, "approval-end");
        w.pending.send("tool", { tool: "fixture", timeoutMs: 50, cancellable: true });
        w.tick(50);
        assert.equal(w.runner.state.action.limit.kind, "expired");
        assert.equal(w.calls.at(-2).name, "tool-cancel");
        assert.equal(w.calls.at(-1).name, "outcome");
        assert.equal(w.calls.at(-1).e.outcome, "unknown");
        w.dispatch("stop");
        w.pending.tool("completed");
        assert.equal(w.runner.state.action.kind, "none");
        assert.equal(w.calls.at(-1).name, "outcome");
        assert.equal(w.calls.at(-1).e.outcome, "completed");
    }],
    ["flush", impl => {
        const w = world(impl);
        thinking(w);
        w.pending.send("play", { interruptible: true });
        assert.equal(w.calls.at(-1).name, "play");
        w.dispatch("interrupt");
        assert.equal(w.calls.at(-1).name, "flush");
        w.pending.flush();
        assert.equal(w.runner.state.playback.kind, "idle");
    }],
    ["check-timer", impl => {
        const w = world(impl);
        w.dispatch("snapshot", { locked: false, configured: false, engine: "chained", checkReady: true, settings: {} });
        w.dispatch("voice-check");
        w.pending.open();
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [3000]);
        w.tick(2999);
        assert.equal(w.runner.state.capture.kind, "open");
        w.tick(3000);
        assert.equal(w.runner.state.capture.kind, "closing");
        assert.equal(w.calls.at(-1).name, "close");
        w.pending.close();
        w.runner.close();
        assert.equal(w.timers.size, 0);
    }],
    // The runner schedules Session's quiet lifetime without another event.
    ["quiet-timer", impl => {
        const w = world(impl);
        w.dispatch("talk-down");
        w.pending.open();
        const quiet = w.runner.state.quiet;
        assert.equal(quiet.kind, "waiting");
        assert.equal(quiet.deadline, 30 * 60 * 1000);
        assert.deepEqual([...w.timers.values()].map(timer => timer.deadline), [quiet.deadline]);
        w.tick(quiet.deadline - 1);
        assert.equal(w.runner.state.conversation.kind, "active");
        w.tick(quiet.deadline);
        assert.equal(w.runner.state.conversation.kind, "ended");
        assert.equal(w.runner.state.fault.kind, "none");
        w.pending.close();
        assert.equal(w.runner.state.capture.kind, "closed");
        assert.equal(w.timers.size, 0);
        w.runner.close();
    }],
    ["timer-release", impl => {
        const w = world(impl);
        thinking(w);
        w.dispatch("cancel");
        assert.equal(w.timers.size, 1, "replaced thinking deadline has one owner");
        w.runner.close();
        assert.equal(w.timers.size, 0, "EOF cannot retain a deadline");
        assert.equal(w.runner.state.conversation.kind, "ended");
        assert.deepEqual(w.calls.slice(-2).map(call => call.name), ["brain-close", "speech-release"],
            "EOF cannot await an adapter acknowledgment, and releases every speech session");
    }],
    ["closed-clock", impl => {
        const w = world(impl);
        thinking(w);
        w.pending.send("tool", { tool: "fixture", timeoutMs: 50, cancellable: true });
        w.runner.close();
        assert.equal(w.timers.size, 0);
        w.pending.send("brain-done");
        assert.equal(w.runner.state.stale, 1);
        assert.equal(w.timers.size, 0, "a late callback cannot rearm a closed owner");
        w.pending.tool("completed");
        assert.equal(w.calls.at(-1).name, "outcome");
        assert.equal(w.calls.at(-1).e.outcome, "completed");
    }],
    ["unavailable", impl => {
        const ports = impl.unavailable();
        ports.transcript = () => {};
        for (const operation of [ports.capture.open, ports.capture.collect, ports.brain.send,
            ports.playback.start, ports.tools.start, ports.tools.cancel, ports.brain.outcome])
            assert.throws(() => operation({}), { message: "jarvis: session=adapter-unavailable" });
        const runner = new impl.SessionRunner(Session, ports, { now: () => 0, set: () => assert.fail("no timer"), clear: () => {} }, () => {});
        runner.dispatch({ type: "snapshot", locked: false, engine: "chained", configured: false, settings: {} });
        runner.dispatch({ type: "talk-down" });
        assert.equal(runner.state.capture.kind, "closed");
        assert.equal(runner.state.action.kind, "none");
        assert.throws(() => runner.consume({ kind: "unknown" }), { message: "jarvis: session=effect kind=unknown" });
        runner.close();
    }]
];
for (const [, check] of tests) check(Owner);
const parent = os.tmpdir();
fs.mkdirSync(parent, { recursive: true });
const root = fs.mkdtempSync(path.join(parent, "jr-"));
const source = fs.readFileSync(file, "utf8");
let controls = 0;
try {
    const mutants = [
        ["closed history reset", "this.ports.brain.reset(e);", "void e;", "closed-history-reset"],
        ["check timer scheduled", 'this.state.approval, this.state.check, this.state.quiet, toolDeadline', 'this.state.approval, this.state.quiet, toolDeadline', "check-timer"],
        ["quiet timer scheduled", "this.state.check, this.state.quiet, toolDeadline", "this.state.check, toolDeadline", "quiet-timer"],
        ["delegation-identity", 'delegation: task => done("delegation", task),', 'delegation: task => done("delegation", { ...task, id: "changed" }),', "delegation-identity"],
        ["speech-due", 'due: (due, retired) => done("speech-due", { due, ...(retired === undefined ? {} : { retired }) }),',
            "due: () => {},", "speech-due-identity"],
        ["speech-due-value", 'due: (due, retired) => done("speech-due", { due, ...(retired === undefined ? {} : { retired }) }),',
            'due: () => done("speech-due", { due: true }),', "speech-due-identity"],
        ["speech-deadline-scheduling", 'this.state.playback, ', '', "speech-deadlines"],
        ["durable-voice-mute", 'const STORES = ["voice-mute-store", "hidden-store"];',
            'const STORES = ["hidden-store"];', "durable-voice-mute"],
        ["voice-mute-persistence", 'this.ports.voiceMute.store(e.muted);', 'void e.muted;', "durable-voice-mute"],
        ["durable-hidden", 'const STORES = ["voice-mute-store", "hidden-store"];',
            'const STORES = ["voice-mute-store"];', "durable-hidden"],
        ["hidden-persistence", 'this.ports.hidden.store(e.hidden);', 'void e.hidden;', "durable-hidden"],
        ["hidden-store-cleanup", 'if (!STORES.includes(effect.kind)) this.consume(effect);',
            'if (persistence.kind === "stored" && !STORES.includes(effect.kind)) this.consume(effect);', "hidden-store-failure"],
        ["router-sync", 'this.ports.tools.sync(this.state);', 'void this.state;', "router-ports"],
        ["confirmation-refusal", 'this.ports.approval.refused(e);', 'void e;', "router-ports"],
        ["router-close", 'this.ports.tools.close();', 'void this.ports.tools;', "router-ports"],
        ["queue", 'if (this.draining) return;', 'if (false && this.draining) return;', "synchronous-queue"],
        ["identity", 'gen: e.gen, op: e.op', 'gen: e.gen, op: e.op + 1', "identity"],
        ["deadline", 'owner.deadline - this.clock.now()', 'owner.deadline - this.clock.now() + 1', "deadlines"],
        ["deadline-cancel", 'op: e.target', 'op: e.op', "identity"],
        ["timer-replace", 'if (this.timer !== null) this.clock.clear(this.timer);', 'if (false && this.timer !== null) this.clock.clear(this.timer);', "timer-release"],
        ["closed-clock", 'if (this.lifetime.kind === "closed") return;', 'if (false && this.lifetime.kind === "closed") return;', "closed-clock"],
        ["outcome", 'this.ports.tools.outcome(e);', 'void this.ports.tools.outcome;', "approval-and-tool"],
        ["capture-close-outcome", 'values => done("capture-closed", values)', '() => done("capture-closed", { speech: true })', "capture-close-outcome"],
        ["speech-input-outcome", 'inputEnded: result => done("speech-input-ended", result),', 'inputEnded: () => {},', "capture-close-outcome"],
        ["capture-close-failure", 'reason => done("capture-failed", { reason: reason.message ?? reason })', 'reason => void reason', "capture-close-failure"],
        ["collect-failure", 'reason => done("collect-failed", { reason })', 'reason => void reason', "collect-failure"],
        ["completed-connection", 'this.ports.brain.close(e);', 'if (false) this.ports.brain.close(e);', "completed-connection"],
        ["speech-release", 'this.ports.speech.release();', 'void this.ports.speech;', "timer-release"],
        ["unavailable", 'function refuse() { throw new Error("jarvis: session=adapter-unavailable"); }',
            'function refuse() { if (false) throw new Error("jarvis: session=adapter-unavailable"); }', "unavailable"]
    ];
    for (const [name, needle, replacement, row, matches = 1] of mutants) {
        assert.equal(source.split(needle).length - 1, matches, name + " mutation match");
        const changed = source.split(needle).join(replacement);
        assert.notEqual(changed, source);
        const mutant = path.join(root, name + ".js");
        fs.writeFileSync(mutant, changed);
        assert.throws(() => tests.find(item => item[0] === row)[1](require(mutant)), assert.AssertionError, name + " must turn red");
        controls++;
    }
    const sessionFile = path.resolve(__dirname, "../shell/plugins/vgs.jarvis/Session.js");
    const sessionSource = fs.readFileSync(sessionFile, "utf8");
    const needle = 's.turn = { kind: "none" };\n        if (e.type === "brain-done") activity(s, e.at);\n        if (e.type === "brain-done" && ["playing", "feedback"].indexOf(s.playback.kind) !== -1)';
    assert.equal(sessionSource.split(needle).length - 1, 1, "completed-owner mutation match");
    const changed = sessionSource.replace(needle,
        's.turn = { kind: "none" };\n        s.brain = { kind: "closed" };\n        if (e.type === "brain-done") activity(s, e.at);\n        if (e.type === "brain-done" && ["playing", "feedback"].indexOf(s.playback.kind) !== -1)');
    assert.notEqual(changed, sessionSource);
    const mutant = path.join(root, "completed-owner.js");
    fs.writeFileSync(mutant, changed);
    assert.throws(() => tests.find(item => item[0] === "completed-connection")[1](Owner, load(mutant)),
        assert.AssertionError, "discarding a completed resource owner must turn the teardown test red");
    controls++;
    const feedbackNeedle = '|| live(s, e, "playback", ["playing", "feedback"])';
    assert.equal(sessionSource.split(feedbackNeedle).length - 1, 1, "feedback deadline control match");
    const feedbackMutant = path.join(root, "feedback-deadline.js");
    fs.writeFileSync(feedbackMutant, sessionSource.replace(feedbackNeedle, '|| live(s, e, "playback", ["playing"])'));
    for (const cue of ["start", "line"])
        assert.throws(() => tests.find(item => item[0] === "feedback-deadline-" + cue)[1](Owner, load(feedbackMutant)),
            assert.AssertionError, cue + " must reject the feedback deadline defect");
    controls++;
} finally { fs.rmSync(root, { recursive: true, force: true }); }
console.log("test-jarvis-session-runner: ok cases=" + tests.length + " controls=" + controls);
