// Own reducer effects and deadlines in the daemon. Ports own their resources;
// each receives a completion function stamped with its original gen/op.
// Audio, the action router and the chained engine supply production ports.
// unavailable() covers a port no owner has installed yet.
// A speech port's callbacks are stamped with the speech-open effect's identity.
"use strict";

// Effects whose value must already survive a daemon restart when published.
const STORES = ["voice-mute-store", "hidden-store"];
// Recovery bound for a missing indicator. VGS-2961-rows-1798530522-31280
// measured 33–53 ms to the orb's first frame (jarvis_orb_open).
const TALK_WAIT_MS = 3000;

class SessionRunner {
    constructor(session, ports, clock, publish) {
        this.session = session;
        this.ports = ports;
        this.clock = clock;
        this.publish = publish;
        this.state = session.initial();
        this.timer = null;
        this.talkDeadline = null;
        this.queue = [];
        this.draining = false;
        this.lifetime = { kind: "open" };
    }

    dispatch(event) {
        this.queue.push({ ...event, at: this.clock.now() });
        if (this.draining) return;
        this.draining = true;
        try {
            while (this.queue.length) {
                const next = this.queue.shift();
                const result = this.session.reduce(this.state, next, this.ports.restart);
                if (result.talk?.outcome === "started")
                    this.talkDeadline = { deadline: next.at + TALK_WAIT_MS };
                else if (result.state.gen !== this.state.gen)
                    this.talkDeadline = null;
                this.state = result.state;
                if (this.talkDeadline !== null && this.session.talkWait(this.state) === null)
                    this.talkDeadline = null;
                this.ports.tools.sync(this.state);
                let persistence = { kind: "stored" };
                try {
                    for (const effect of result.effects)
                        if (STORES.includes(effect.kind)) this.consume(effect);
                } catch (error) { persistence = { kind: "failed", error }; }
                if (persistence.kind === "stored")
                    this.publish(this.state, this.session.phaseOf(this.state), result.talk);
                for (const effect of result.effects)
                    if (!STORES.includes(effect.kind)) this.consume(effect);
                if (persistence.kind === "failed") throw persistence.error;
            }
            this.schedule();
        } finally { this.draining = false; }
    }

    consume(e) {
        const done = (type, values = {}) => this.dispatch({ ...values, type, gen: e.gen, op: e.op });
        switch (e.kind) {
        case "capture-open": this.ports.capture.open(e, () => done("capture-opened"),
            reason => done("capture-failed", { reason })); break;
        case "capture-close": this.ports.capture.close(e, values => done("capture-closed", values),
            reason => done("capture-failed", { reason: reason.message ?? reason })); break;
        case "collect": this.ports.capture.collect(e, (type, text) => done(type, { text }),
            reason => done("collect-failed", { reason })); break;
        case "brain-send": this.ports.brain.send(e, (type, values) => done(type, values)); break;
        case "brain-cancel":
            this.ports.brain.cancel(e, () => this.dispatch({ type: "cancelled", gen: e.gen, op: e.target }));
            break;
        case "brain-close": this.ports.brain.close(e); break;
        case "brain-reset": this.ports.brain.reset(e); break;
        case "playback-start": this.ports.playback.start(e, () => done("played"),
            reason => done("playback-failed", { reason })); break;
        case "playback-flush": this.ports.playback.flush(e, () => done("flushed")); break;
        case "tool-start": this.ports.tools.start(e, outcome => done("tool-done", { outcome })); break;
        case "tool-cancel": this.ports.tools.cancel(e); break;
        case "tool-outcome": this.ports.tools.outcome(e); break;
        case "release-confirmed": this.ports.release.confirmed(e); break;
        case "approval-show": this.ports.approval.show(e); break;
        case "approval-ended": this.ports.approval.end(e); break;
        case "confirm-refused": this.ports.approval.refused(e); break;
        case "voice-mute-store": this.ports.voiceMute.store(e.muted); break;
        case "hidden-store": this.ports.hidden.store(e.hidden); break;
        case "speech-open": this.ports.speech.open(e, {
            speak: () => done("speak"),
            due: (due, retired) => done("speech-due", { due, ...(retired === undefined ? {} : { retired }) }),
            canDelegate: () => this.session.canDelegate(this.state, e),
            delegation: task => done("delegation", task),
            transcript: record => done("transcript", record),
            inputEnded: result => done("speech-input-ended", result),
            inputDiscarded: capture => done("speech-input-discarded", { capture }),
            idle: () => done("speech-idle"),
            failed: (reason, restart) => done("speech-failed", { reason, restart })
        }); break;
        case "speech-close": this.ports.speech.close(e); break;
        case "speech-flush": this.ports.speech.flush(e); break;
        case "transcript": this.ports.transcript(e); break;
        case "call-notice": this.ports.callNotice(e.reason); break;
        // A fault's record never holds the session: the port reports its own refusal.
        case "fault-record": this.ports.audit.fault(e); break;
        default: throw new Error("jarvis: session=effect kind=" + e.kind);
        }
    }

    schedule() {
        if (this.timer !== null) this.clock.clear(this.timer);
        this.timer = null;
        if (this.lifetime.kind === "closed") return;
        const action = this.state.action;
        const toolDeadline = action.kind === "running" && action.limit.kind === "pending"
            ? { gen: action.gen, op: action.op, deadline: action.limit.deadline } : {};
        const hold = this.state.approval;
        // A static card can receive no further frames during the review interval.
        const review = hold.purpose === "question" && hold.shownAt !== null && !hold.played
            && hold.recordingClosed && this.state.playback.kind === "idle"
            ? { gen: hold.gen, op: hold.op, deadline: hold.shownAt + this.session.APPROVAL_DRAW_MS } : null;
        // The report of sound without a pause belongs to its recorder.
        const unbroken = this.state.sound.kind === "unbroken"
            ? { gen: this.state.capture.gen, op: this.state.capture.op, deadline: this.state.sound.deadline } : null;
        const owners = [this.state.turn, this.state.playback, this.state.approval, this.state.check, this.state.quiet, toolDeadline,
            review, unbroken, this.talkDeadline].filter(owner => owner !== null && Number.isFinite(owner.deadline));
        if (owners.length === 0) return;
        const owner = owners.reduce((a, b) => a.deadline <= b.deadline ? a : b);
        this.timer = this.clock.set(() => {
            this.timer = null;
            if (owner === this.talkDeadline) {
                this.talkDeadline = null;
                const reason = this.session.talkWait(this.state);
                this.ports.talkWaiting?.(reason);
                if (reason === "orb" || reason === "bar")
                    this.dispatch({ type: "talk-timeout", gen: this.state.gen });
                else this.schedule();
                return;
            }
            this.dispatch({ type: "deadline", gen: owner.gen, op: owner.op });
        }, Math.max(0, owner.deadline - this.clock.now()));
    }

    // Lease loss also releases a deadline which could otherwise retain Node,
    // and every speech session: lease-ended aborts only the open one, and
    // sessions already closing still hold a socket and a timer.
    close() {
        if (this.lifetime.kind !== "open") return;
        this.lifetime = { kind: "closed" };
        this.dispatch({ type: "lease-ended" });
        this.ports.tools.close();
        this.ports.speech.release();
    }
}

// No stub reports that audio or a tool ran. The skeleton never raises its
// unconfigured gate, so an acquisition here is an invariant violation.
function unavailable() {
    function refuse() { throw new Error("jarvis: session=adapter-unavailable"); }
    return {
        capture: { open: refuse, close: (e, done) => done(), collect: refuse },
        brain: { send: refuse, cancel: (e, done) => done(), close: () => {}, reset: () => {}, outcome: refuse },
        // No engine owns a conversation here, so no failure may restart it.
        restart: () => ({ kind: "none", category: "other" }),
        playback: { start: refuse, flush: (e, done) => done() },
        tools: { start: refuse, cancel: refuse, outcome: refuse, sync: () => {}, close: () => {} },
        approval: { show: refuse, end: () => {}, refused: refuse },
        release: { confirmed: refuse },
        speech: { open: refuse, close: () => {}, flush: () => {}, release: () => {} },
        // With no audit owner a fault has nowhere to be kept, and keeping it
        // is never a condition of the session's next step.
        callNotice: () => {},
        audit: { fault: () => {} },
        transcript: refuse
    };
}

module.exports = { SessionRunner, unavailable };
