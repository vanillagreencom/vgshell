#!/usr/bin/env node
// Jarvis's status-only bar projection runs the
// shipped WidgetView.js over Session records. The same input checks status,
// recovery links, system microphone observation and independent voice mute.
// Tooltip wording is product output: VGS-2312 requires the state-only title
// and forbids shortcut, selected-model and selected-voice details.
// The service callbacks below protect notice and approval-frame identity.
// No process, network, audio or real clock is used.
// --voice-fault-control runs only the duplex fault-presentation must-fail controls.
// loads: shell/plugins/vgs.jarvis/* -- the controls copy the plugin files they list
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");
const { load: loadLibrary } = require("../bin/lib/qml-library.js");
const pageReference = loadLibrary(path.join(__dirname, "..", "shell/Commons/PageReference.js"));
const load = file => loadLibrary(file, { "qs.Commons 1.0": { PageReference: pageReference } });
const dir = path.join(__dirname, "..", "shell/plugins/vgs.jarvis");
const Session = load(path.join(dir, "Session.js"));
const SetupGate = load(path.join(dir, "SetupGate.js"));
const KeyNavLogic = load(path.join(__dirname, "..", "shell/Ui/foundation/KeyNavLogic.js"));
const LineBreak = load(path.join(__dirname, "..", "shell/Ui/foundation/LineBreak.js"));
const PluginLogic = load(path.join(__dirname, "..", "shell/Core/PluginLogic.js"));
const keyNames = Object.assign(KeyNavLogic.symbolNames(PluginLogic.CAPTURE_KEY_NAMES), { "CODE:44": { keysym: "j", codepoint: 106 } });
const ShortcutLabels = { shortcutText: key => KeyNavLogic.shortcutText(key, keyNames) };
const Lucide = load(path.join(__dirname, "..", "shell/Ui/icons/Lucide.js"));
const manifest = JSON.parse(fs.readFileSync(path.join(dir, "manifest.json"), "utf8"));
const Engine = require("../shell/plugins/vgs.jarvis/backend/ChainedEngine.js");
const copy = value => JSON.parse(JSON.stringify(value));
const KEYS = { talk: "Super+J", "voice-mute": "Super+Ctrl+M", stop: "Super+Ctrl+X", close: null, confirm: "Super+Ctrl+Y", deny: null, console: "Super+Alt+C" };
const UNBOUND = Object.fromEntries(Object.keys(KEYS).map(key => [key, null]));
const OPEN = { capture: { kind: "open", gen: 1, op: 2, mode: "conversation" }, conversation: { kind: "active", purpose: "conversation" } };
const THINKING = { turn: { kind: "thinking", gen: 1, op: 4, origin: 4, deadline: 70 } };
function detail(regions = {}) {
    const state = Object.assign(copy(Session.initial()), { gate: { kind: "up" } }, copy(regions));
    assert.equal(Session.validate(state), true, "the fixture follows the current Session record");
    return { phase: Session.phaseOf(state), seq: 1, state };
}
const up = (regions = {}, extra = {}) => ({ daemon: { tone: "info", text: "Ready" }, audio: { tone: "ok", text: "Devices" }, detail: detail(regions), ...extra });
const links = lines => lines.flatMap(line => Array.from(pageReference.references(line).links));
// The producer's bare/wrapped cause passes through the engine classifier,
// the shared Session owner and the real widget action. No prose is pinned.
function verifySpeechFaults(view) {
    for (const category of [undefined, "unknown"])
        assert.throws(() => view.faultText({ kind: "error", reason: "speech=elevenlabs-timeout", category }, "chained", null),
            /jarvis widget: fault=/, "an absent or unchecked category cannot choose advice");
    for (const prefix of ["", "playback-source: jarvis: "]) {
        for (const [cause, category, tab] of [
            ["http status=503", "voice", "Settings"], ["timeout", "voice", "Settings"],
            ["http status=401", "account", "Settings/voiceAccount"],
            ["http status=429", "account", "Settings/voiceAccount"],
            ["http status=400", "setup", "Settings/voice"], ["no-key", "setup", "Settings/voice"],
            ["voice", "setup", "Settings/voice"], ["partial-sample", "other", "Settings"]
        ]) {
            const reason = prefix + "speech=elevenlabs-" + cause;
            const restart = Engine.restartOf(reason, { acted: false, answered: false, remote: true });
            assert.equal(restart.category, category, reason);
            let state = Session.reduce(Session.initial(), { type: "snapshot", at: 0, configured: true,
                locked: false, engine: "chained", settings: {} }).state;
            let at = 1;
            for (let failure = 0; failure < (restart.kind === "restart" ? 2 : 1); failure++) {
                state = Session.reduce(state, { type: "say", text: "Fixture request", at: at++ }).state;
                assert.equal(state.turn.kind, "thinking");
                state = Session.reduce(state, { type: "brain-failed", reason, restart,
                    gen: state.turn.gen, op: state.turn.op, at: at++ }).state;
            }
            assert.equal(Session.validate(state), true);
            assert.equal(state.fault.kind, "error");
            assert.equal(state.fault.category, category, "the failure retains the engine judgement");
            assert.equal(view.faultKind(state.fault), "elevenlabs", reason);
            const words = view.faultText(state.fault, state.engine.kind, null);
            const targets = links([words.action]);
            assert.equal(targets.length, 1);
            assert.equal(targets[0].page, "vgs.jarvis");
            assert.equal(targets[0].tab, tab, reason + ": only the required user repair is offered");
            if (restart.kind !== "restart") assert.equal(state.restart.kind, "none", "account/setup/permanent never retries");
        }
    }
}
// The task title and Stop label are the bar's product output. A retained
// Stop must keep its owner across status updates, even for a repeat by name.
function verifySkydive(view) {
    const task = { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" };
    const action = { kind: "running", gen: 1, op: 7, tool: "screen.task", brain: 4,
        limit: { kind: "pending", deadline: 90 }, cancellation: { kind: "available" } };
    const regions = { ...THINKING, conversation: OPEN.conversation, action };
    const status = (overrides, screenTask) => up({ ...regions, ...overrides }, { screenTask });
    const menu = (values, bar) => view.menuEntries(false, false, values.detail.state, bar.skydive);
    const intent = (entry, values) => view.menuIntent(entry, values.detail.state, view.view(values, null).skydive);
    for (const capture of [undefined, OPEN.capture]) {
        const values = status(capture ? { capture } : {}, task);
        const bar = view.view(values, null);
        assert.equal(bar.icon, "mouse-pointer");
        assert.ok(Object.hasOwn(Lucide.ICONS, bar.icon));
        assert.equal(bar.tooltip, "Skydive is using your mouse and keyboard");
        assert.deepEqual(copy(bar.tooltipDetails), [task.name]);
        assert.deepEqual([bar.meter.key, bar.meter.tone, bar.meter.dot, bar.meter.form, bar.meter.motion],
            ["acting", "info", ...(capture ? ["success", "full", "none"] : ["info", "arc", "turning"])]);
        const entries = menu(values, bar);
        const stop = entries[0];
        assert.equal(stop.label, "Stop Skydive");
        assert.equal(entries.filter(entry => entry.intent === "stop").length, 1);
        assert.equal(intent(stop, values), "stop");
        assert.equal(intent(stop, status({ capture: OPEN.capture }, task)), "stop", "a new reading of the same task");
        for (const ended of [
            status({}, null), status({}, { ...task, phase: "ending" }), status({}, { ...task, phase: "starting" }),
            status({ action: { kind: "none" } }, task), status({ action: { ...action, tool: "screen.show" } }, task)
        ]) {
            const next = view.view(ended, null);
            assert.equal(next.icon, "vgs-letter-j");
            assert.equal(next.tooltipDetails.includes(task.name), false);
            assert.equal(menu(ended, next)[2].label, "Stop Jarvis");
            assert.equal(intent(stop, ended), "");
        }
        for (const replacement of [{ ...action, op: 8 }, { ...action, gen: 2 }])
            assert.equal(intent(stop, status({ action: replacement }, task)), "", "a new owner cannot inherit Stop");
    }
}

function verify(view) {
    const rows = [
        ["starting", {}, "loading", "info", "info", "Starting", 0],
        ["closed", up(), "ready", "calm", "", "Ready", 0],
        ["open at rest", up({ conversation: { kind: "active", purpose: "conversation" } }), "ready", "calm", "", "Ready", 0],
        ["listening", up(OPEN), "listening", "accent", "success", "Listening", 0],
        ["capture opening", up({ capture: { kind: "opening", gen: 1, op: 2, mode: "conversation" } }), "listening", "accent", "success", "Listening", 0],
        ["capture closing", up({ capture: { kind: "closing", gen: 1, op: 2 } }), "listening", "accent", "success", "Listening", 0],
        ["thinking", up(THINKING), "working", "info", "info", "Thinking", 0],
        ["cancelling", up({ turn: { kind: "cancelling", gen: 1, op: 4, deadline: 70 } }), "working", "info", "info", "Thinking", 0],
        ["speaking", up({ playback: { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } }), "speaking", "accent", "success", "Speaking", 0],
        ["confirming", up({ approval: { kind: "held", purpose: "action", gen: 1, op: 6, id: "a1", digest: "d1", deadline: 90, shownAt: null,
            physical: true, verb: "Confirm", destructive: false, text: "Fixture action", tool: "fixture", timeoutMs: 1000, cancellable: false, brain: 4, grantable: false, always: false, pressNeeded: false, label: "", details: "" } }), "working", "info", "info", "Waiting for confirmation", 0],
        ["acting", up({ action: { kind: "running", gen: 1, op: 7, tool: "shell", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } }), "working", "info", "info", "Running a task", 0],
        ["fault", up({ fault: { kind: "error", reason: "brain=stream-error", category: "other" } }), "problem", "danger", "danger", "Problem", 1],
        ["audio fault", up({}, { audio: { tone: "danger", text: "capture-overflow" } }), "problem", "danger", "danger", "Problem", 1],
        ["daemon retry", up({}, { daemon: { tone: "warning", text: "Restarting", hint: "Jarvis tries again by itself" } }), "problem", "danger", "danger", "Problem", 1],
        ["locked", up({ gate: { kind: "down", reason: "locked" } }), "off", "neutral", "warning", "Screen locked", 0],
        ["lock unknown", up({ gate: { kind: "down", reason: "lock-unknown" } }), "off", "neutral", "warning", "Checking screen lock", 0],
        ["node missing", up({ gate: { kind: "down", reason: "node" } }), "off", "neutral", "warning", "Not set up", 1],
        ["unconfigured", up({ gate: { kind: "down", reason: "unconfigured" } }), "off", "neutral", "warning", "Not set up", 1],
        ["system microphone muted", up({}, { microphoneMute: { kind: "ready", muted: true } }), "muted", "neutral", "warning", "Microphone muted", 0],
        ["system microphone muted while listening", up(OPEN, { microphoneMute: { kind: "ready", muted: true } }), "muted", "neutral", "warning", "Microphone muted", 0]
    ];
    for (const [label, values, state, tone, stateDot, title, actionLines] of rows) {
        const bar = view.view(values, null);
        assert.deepEqual([bar.state, bar.icon, bar.tone, bar.stateDot], [state, "vgs-letter-j", tone, stateDot], label);
        assert.ok(Object.hasOwn(Lucide.ICONS, bar.icon), label + ": shipped icon");
        assert.equal(bar.tooltip, "Jarvis: " + title, label + ": state-only product title");
        assert.equal(bar.tooltipDetails.length, actionLines, label + ": only the required action line");
        assert.equal(links(bar.tooltipDetails).length, actionLines, label + ": one link per action");
        assert.equal(links([bar.tooltip]).length, 0, label + ": status title has no link");
        assert.equal([bar.tooltip].concat(bar.tooltipDetails).some(line => /AI model:|Voice:|Press |Click |Tap or hold |Super\+/.test(line)), false, label + ": status only on the bar");
        if (values.detail !== undefined) {
            const hiddenValues = copy(values);
            hiddenValues.detail.state.visibility = { kind: "hidden" };
            const hidden = view.view(hiddenValues, null);
            assert.deepEqual([hidden.icon, hidden.stateDot, hidden.tooltip],
                ["vgs-letter-j-hidden", stateDot, bar.tooltip + " (hidden)"], label + ": held icon is independent of live state");
        }
    }
    // The overlay's line for the open capture's sound: each reading's page
    // references, never its wording. No sound reading draws no line.
    for (const [label, sound, targets] of [
        ["no reading", { kind: "none" }, []],
        ["digital silence", { kind: "silent", device: "fixture microphone" }, [["vgs.jarvis", "Settings/microphone"]]],
        ["no pause", { kind: "unbroken", deadline: 1 }, [["vgs.jarvis", "Settings/holdToTalk"]]]
    ]) {
        const line = view.inputLine(sound);
        assert.equal(line === "", targets.length === 0, label + ": a line only for a reading");
        assert.deepEqual(links([line]).map(link => [link.page, link.tab]), targets, label + ": the pages that change it");
    }
    assert.ok(view.inputLine({ kind: "silent", device: "fixture microphone" }).includes("fixture microphone"), "the silent line names its microphone");
    const defaultMic = view.inputLine({ kind: "silent", device: "fixture microphone" }, true);
    assert.deepEqual(links([defaultMic]).map(link => [link.page, link.tab]), [["vgs.sound", ""]],
        "dictation links to the Sound page that owns its microphone");
    assert.throws(() => view.inputLine({ kind: "loud" }), "an unknown reading refuses");
    const demand = Session.reduce(Session.reduce(Session.initial(), { type: "snapshot", at: 0,
        locked: false, configured: true, settings: {}, engine: "chained" }).state, { type: "hidden", at: 1 }).state;
    const waiting = Session.reduce(demand, { type: "talk-down", at: 2 }).state;
    assert.equal(waiting.capture.kind, "closed");
    const badge = view.view(up(waiting), null);
    assert.deepEqual([badge.state, badge.icon, badge.stateDot], ["listening", "vgs-letter-j-hidden", "success"],
        "real capture demand draws the listening badge before the host may admit it");
    assert.equal(view.view(up({ conversation: { kind: "interrupted", purpose: "conversation" } }), null).tooltip, "Jarvis: Ready");
    const values = up({}, { voiceRoute: { tone: "ok", text: "Fixture voice" } });
    values.detail.brain = "Fixture model";
    assert.deepEqual(copy(view.view(values, null).tooltipDetails), [], "status does not expose model or voice details");
    for (const mic of [undefined, { kind: "unavailable" }, { kind: "ready", muted: false }, { kind: "ready", muted: true }])
        for (const voice of [false, true]) {
            const values = up({ voiceMute: { kind: voice ? "on" : "off" } }, mic === undefined ? {} : { microphoneMute: mic });
            const bar = view.view(values, null);
            assert.equal(bar.tooltip, mic?.muted === true ? "Jarvis: Microphone muted" : "Jarvis: Ready");
            assert.deepEqual(copy(bar.tooltipDetails), [], "voice mute adds no tooltip detail");
            assert.equal(view.microphoneMuted(mic), mic?.kind === "ready" ? mic.muted : null, "unknown source stays unavailable");
            assert.equal(view.muteEntries(view.microphoneMuted(mic), voice)[0].intent, "voice-mute", "voice mute remains a menu action");
        }
    for (const cause of ["home=link", "brain=unselected", "brain=signed-out", "speech=local-not-set-up"]) {
        const setup = SetupGate.readiness({ kind: "answered", causes: [cause] }, { kind: "ready", path: "/fixture" });
        const values = up({ gate: { kind: "down", reason: "unconfigured" } }, setup);
        const bar = view.view(values, null);
        assert.equal(bar.state, "off");
        assert.equal(links(bar.tooltipDetails).length, 1, cause + ": one usable recovery link");
        const target = links(bar.tooltipDetails)[0];
        if (cause === "home=link")
            assert.equal(pageReference.file(target.page), "/fixture/", cause + ": recovery opens the chosen Home folder");
        else assert.equal(target.page, "vgs.jarvis", cause + ": recovery stays on the plugin page");
        if (cause === "brain=signed-out") {
            const consoleStatus = view.stateView(values, null);
            assert.equal(consoleStatus.statusTitle, "AI account signed out");
            assert.equal(bar.tooltip, "Jarvis: " + consoleStatus.statusTitle);
            assert.deepEqual(copy(bar.tooltipDetails), [setup.setupModel.hint], "the bar carries the Setup hint and link");
            assert.deepEqual(copy(consoleStatus.tooltipDetails), copy(bar.tooltipDetails), "the console carries the same hint and link");
        } else if (cause === "brain=unselected") {
            assert.equal(bar.tooltip, "Jarvis: Not set up");
            assert.equal(view.stateView(values, null).statusTitle, undefined, "the console uses its existing status title");
            assert.equal(target.tab, "Settings/brain");
        }
    }
    const files = up({ gate: { kind: "down", reason: "unconfigured" } }, {
        setupHome: { tone: "warning", text: "Cannot use folder", hint: "Check " + pageReference.fileReference("AGENTS.md", "/fixture/AGENTS.md")
            + " and " + pageReference.fileReference("skills folder", "/fixture/skills/") }
    });
    const home = view.view(files, null);
    assert.deepEqual(copy(links(home.tooltipDetails).map(link => pageReference.file(link.page))), ["/fixture/AGENTS.md"]);
    assert.ok(pageReference.plain(home.tooltipDetails.join(" ")).includes("skills folder"), "the second target retains its words");
    const summary = SetupGate.sessionSummary({ tone: "ok", text: "Ready" }, { tone: "warning", text: "Cannot start" });
    assert.equal(view.view(up({}, { setup: summary }), null).state, "ready", "optional session never blocks Talk");
    const defaults = Object.fromEntries(manifest.hyprland.binds.map(bind => [bind.shortcut, bind.key]));
    assert.deepEqual(copy(view.spelledKeys(defaults, ShortcutLabels.shortcutText)), KEYS);
    assert.deepEqual(copy(view.spelledKeys(null, ShortcutLabels.shortcutText)), UNBOUND);
    assert.deepEqual(copy(view.spelledKeys({}, ShortcutLabels.shortcutText)), UNBOUND);
    for (const mic of [null, false, true])
        for (const voice of [false, true]) {
            const closed = view.menuEntries(mic, voice, detail().state);
            assert.deepEqual(copy(closed.map(row => row.intent || row.page)), ["voice-mute", "microphone-mute", "new-conversation", "hide", "vgs.jarvis"]);
            assert.equal(closed[1].disabledReason !== "", mic === null);
            assert.equal(closed[0].label.startsWith("Unmute"), voice);
            assert.equal(closed[1].label.startsWith("Unmute"), mic === true);
        }
    const active = detail(OPEN).state;
    const busy = detail({ ...OPEN, ...THINKING }).state;
    for (const [state, intents] of [[active, ["close"]], [busy, ["stop", "close"]]]) {
        const menu = view.menuEntries(false, false, state);
        assert.deepEqual(copy(menu.map(row => row.intent || row.page)),
            ["voice-mute", "microphone-mute", ...intents, "new-conversation", "hide", "vgs.jarvis"]);
        assert.ok(menu.every(row => Object.hasOwn(Lucide.ICONS, row.icon)));
    }
    for (const hidden of [false, true]) for (const bar of ["gone", "present"]) {
        const state = { ...active, visibility: { kind: hidden ? "hidden" : "shown" }, barIndicator: { kind: bar, gen: active.gen } };
        const row = view.presentationEntries(state).find(entry => entry.intent === "show" || entry.intent === "hide");
        assert.equal(row.intent, hidden ? "show" : "hide");
        assert.equal(row.disabledReason !== "", !hidden && bar === "gone");
    }
    verifySpeechFaults(view);
    const faultKinds = [
        ["thinking-timeout", "slow"], ["device-lost target=fixture", "device"],
        ["brain=stream-error", "brain"], ["net=timeout", "brain"],
        ["brain=unauthorized status=401", "account", "account"], ["brain=http status=429", "account", "account"],
        ["brain=harness-account-refused provider=claude position=0", "account", "account", "brain", /primary Claude Code account is no longer available/],
        ["brain=harness-account-refused provider=claude position=3", "account", "account", "brain", /Claude Code backup 3 is no longer available/],
        ["brain=not-found status=404", "brain", "model", "model", /model is unavailable for this request/],
        ["brain=no-key", "setup", "setup"], ["net=key-origin", "setup", "setup"], ["jarvis-keys: secret-tool=locked", "setup", "setup"],
        ["speech=local-ready-timeout", "localVoice"], ["speech=dictation-busy", "dictationBusy"],
        // Each dictation fault names its own cause: a recording that ended
        // at its limit, a missing microphone, dictation not running.
        ["speech=dictation-failed", "dictationFailed"], ["speech=dictation-idle", "dictationEnded"],
        ["speech=dictation-audio-unavailable", "defaultDevice"], ["speech=dictation-daemon-failed", "dictation"],
        ["speech=local-not-ready", "voice"],
        ["playback-source: jarvis: speech=elevenlabs-http status=401", "elevenlabs", "account"],
        ["capture-overflow", "audio"], ["home=link", "home"], ["guidance=home-skills-too-large", "home"],
        ["brain=harness-model-refused model=fixture-model", "model"], ["live=key-refused", "keyRefused"],
        ["engine=unexpected", "other"]
    ];
    for (const [reason, kind, category = "other", field, title] of faultKinds) {
        const fault = { kind: "error", reason, category };
        assert.equal(view.faultKind(fault), kind, reason + ": the current producer's category");
        const out = view.view(up({ fault }), null);
        assert.equal(out.state, "problem");
        assert.equal(out.tooltip, "Jarvis: Problem", "the state title exposes no model, voice or provider detail");
        assert.equal(out.tooltipDetails.length, 1, reason + ": exactly one action line");
        assert.equal(links(out.tooltipDetails).length, 1, reason + ": exactly one recovery link");
        if (field) {
            assert.equal(links(out.tooltipDetails)[0].tab, "Settings/" + field);
            assert.match(view.faultText(fault, "chained", null).title, title);
        }
        assert.equal(/(?:jarvis: )?[a-z-]+=[a-z0-9-]/.test(out.tooltip + " " + out.tooltipDetails.join(" ")), false);
    }
    const bent = (change) => { const values = up(); change(values.detail); return values; };
    for (const [values, category] of [
        [bent(d => { d.state.capture = { kind: "ajar" }; }), "capture"],
        [bent(d => { d.state.gate = { kind: "sideways" }; }), "gate"],
        [bent(d => { d.state.gate = { kind: "down", reason: "asleep" }; }), "gate"],
        [bent(d => { d.phase = "dreaming"; }), "phase"],
        [bent(d => { d.phase = "listening"; }), "phase"],
        [bent(d => { d.phase = "error"; }), "fault"]
    ]) assert.throws(() => view.view(values, null), error => error.message.startsWith("jarvis widget: " + category + "="));
    assert.equal(view.approvalPrompt(null), null);
    for (const [tool, purpose, file] of [["files.write", "action", true], ["memory.replace", "action", true], ["apps.open", "action", true], ["harness.files", "action", true], ["files.write", "release", false], ["fixture", "action", false]]) {
        const prompt = view.approvalPrompt({ tool, purpose, text: "question\npath\npayload" });
        assert.deepEqual([prompt.filePrompt, prompt.detail, prompt.question, prompt.path, prompt.payload], file
            ? [true, true, "question", "path", "payload"] : [false, false, "question\npath\npayload", "", ""]);
        // The whole path stands under a file's shortened name; a note's name stands in its title alone.
        assert.equal(prompt.nameShort, file && tool !== "memory.replace", tool + ": nameShort");
    }
    const launcher = view.approvalPrompt({ tool: "apps.open", purpose: "action", text: "Open org.example.Editor.desktop?" });
    assert.deepEqual([launcher.filePrompt, launcher.question, launcher.path], [false, "Open org.example.Editor.desktop?", ""],
        "a one-line file request is its question");
    for (const [label, values, pattern] of [
        ["daemon", { daemon: { tone: "ok", text: "Ready" } }, /daemon=/],
        ["hint", { daemon: { tone: "info", text: "Starting", hint: [] } }, /daemon=/],
        ["audio", { audio: { tone: "warning", text: "Devices" } }, /audio=/],
        ["detail", { detail: "idle" }, /detail=/],
        ["microphone", up({}, { microphoneMute: { kind: "ready" } }), /microphoneMute=/]
    ]) assert.throws(() => view.view(values, null), error => pattern.test(error.message), label);
    verifyVoiceFaults(Session, view);
    verifyReplyCard(view);
    verifyOverlayCard(view);
    verifyBalancedWidth(view);
}
// The reply card under the J (VGS-2339): while Jarvis Voice is muted or the
// orb is hidden, a fault in its plain words, or the newest row of the
// current conversation when it is Jarvis's, as the words Jarvis speaks while
// the voice speaks them; a new answer is a new key; the answer settles only
// once the turn has finished, a running tool and a held request included.
// A card's wrapped text ends no line with one word alone where a
// narrower width keeps its line count, through the label's own break
// (LineBreak.rows), measured here as ten pixels a character.
function verifyBalancedWidth(view) {
    const metrics = { text: "", get advanceWidth() { return this.text.length * 10; } };
    const rows = (words, width) => LineBreak.rows(words, width, metrics);
    const measure = text => text.length * 10;
    const lines = (text, width) => text.split("\n").map(line => LineBreak.atSpaces(line, width, metrics).split("\n"));
    const balanced = (text, width, maxRows = 0) => view.balancedWidth(text, width, maxRows, rows, measure);
    for (const [label, text, width] of [
        ["two lines", "one two three four five six", 240],
        ["three lines", "the review is at ten, lunch is at noon and the dentist is at half past four", 360],
        ["each paragraph", "short line\nthe dentist is at half past four", 270]
    ]) {
        const at = balanced(text, width);
        assert.ok(at < width, label + ": a lone last word narrows the text");
        const before = lines(text, width), after = lines(text, at);
        assert.ok(before.some(paragraph => paragraph.length > 1 && paragraph.at(-1).split(" ").length === 1), label + ": the fixture ends a line on one word");
        assert.deepEqual(after.map(paragraph => paragraph.length), before.map(paragraph => paragraph.length), label + ": as many lines");
        assert.ok(after.every(paragraph => paragraph.length === 1 || paragraph.at(-1).split(" ").length > 1), label + ": no last line holds one word");
    }
    // His words past three lines keep their last lines, led by an ellipsis:
    // the most words that fit, the newest word last.
    const words = Array.from({ length: 30 }, (_, n) => "word" + n).join(" ");
    const tail = view.tailText(words, 200, 3, rows);
    assert.ok(tail.startsWith("\u2026 ") && tail.endsWith("word29"), "the newest words stay, led by an ellipsis: " + tail);
    assert.ok(LineBreak.atSpaces(tail, 200, metrics).split("\n").length <= 3, "the tail fits three lines");
    const kept = tail.slice(2).split(" ");
    const longer = "\u2026 " + words.split(" ").slice(30 - kept.length - 1).join(" ");
    assert.ok(LineBreak.atSpaces(longer, 200, metrics).split("\n").length > 3, "one more word would not fit");
    for (const [label, text] of [["fits", "word0 word1 word2"], ["empty", ""]])
        assert.equal(view.tailText(text, 200, 3, rows), text, label + ": the words stay whole");
    for (const [label, text, width, maxRows] of [
        ["empty", "", 200, 0], ["one line", "one two", 200, 0], ["even lines", "one two three four", 100, 0],
        ["elided", "the dentist is at half past four", 260, 1], ["a wide word", "go /home/sam/Documents/report.txt", 120, 0]
    ]) assert.equal(balanced(text, width, maxRows), width, label + ": the text keeps its width");
}

// The orb's card: one tagged choice per state, the bubble only drawing and
// pacing it. Each row is one situation of the owner's table (VGS-2949).
function verifyOverlayCard(view) {
    const tool = { ...THINKING, action: { kind: "running", gen: 1, op: 7, tool: "shell", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
    const speaking = { playback: { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } };
    const hidden = { visibility: { kind: "hidden" } };
    const stepped = { title: "Jarvis cannot reach the AI model", action: "Check [AI model](page:vgs.jarvis/Settings/brain)." };
    const retried = { title: "The AI model did not answer", action: "Say your request again." };
    const skydive = { name: "Fill in the expense form", phase: "working", sharedWith: "OpenAI" };
    const base = { held: false, fault: null, inputLine: "", screenTask: null, heard: "", answer: "", still: false, pointed: false, micMuted: false, consoleOpen: false };
    const run = (regions, input = {}) => {
        const card = copy(view.overlayCard({ ...base, state: detail(regions).state, ...input }));
        return [card.kind, card.status, card.mark, card.body.kind, card.body.text];
    };
    const NONE = ["none", "", "", "none", ""];
    const rows = [
        ["idle: the orb alone", {}, {}, NONE],
        ["listening: the orb alone", OPEN, {}, NONE],
        ["thinking: the orb alone", { ...OPEN, ...THINKING }, {}, NONE],
        ["a task: the orb alone", { ...OPEN, ...tool }, {}, NONE],
        ["the answer spoken: the orb alone", { ...OPEN, ...speaking }, {}, NONE],
        ["his words while listening", OPEN, { heard: "what is on today" }, ["state", "", "", "heard", "what is on today"]],
        ["his words while thinking", { ...OPEN, ...THINKING }, { heard: "what is on today" }, ["state", "", "", "heard", "what is on today"]],
        ["the answer muted", { ...OPEN, ...speaking }, { answer: "You have two meetings." }, ["state", "", "", "answer", "You have two meetings."]],
        ["the answer replaces his words", { ...OPEN, ...speaking }, { answer: "Two.", heard: "how many" }, ["state", "", "", "answer", "Two."]],
        ["the permission question", OPEN, { held: true }, ["hold", "", "", "question", ""]],
        ["the permission question over the console", OPEN, { held: true, consoleOpen: true }, ["hold", "", "", "question", ""]],
        ["a request while Skydive works says its task in its own text", OPEN, { screenTask: skydive, held: true }, ["hold", "", "", "question", ""]],
        ["Skydive at work", { ...OPEN, ...tool }, { screenTask: skydive, heard: "fill it" }, ["screen", "Fill in the expense form", "OpenAI", "none", ""]],
        ["Skydive over the console", OPEN, { screenTask: skydive, consoleOpen: true }, ["screen", "Fill in the expense form", "OpenAI", "none", ""]],
        ["Skydive with the orb hidden", { ...OPEN, ...hidden }, { screenTask: skydive }, ["screen", "Fill in the expense form", "OpenAI", "none", ""]],
        ["Skydive in an unknown phase shows no mark", OPEN, { screenTask: { ...skydive, phase: "paused" } }, ["screen", "Fill in the expense form", "", "none", ""]],
        ["Skydive naming no receiver shows no mark", OPEN, { screenTask: { ...skydive, sharedWith: "" } }, ["screen", "Fill in the expense form", "", "none", ""]],
        ["a fault with a step", OPEN, { fault: stepped }, ["fault", "", "", "action", stepped.action]],
        ["a fault with a step and the orb hidden", { ...OPEN, ...hidden }, { fault: stepped }, ["fault", "", "", "action", stepped.action]],
        ["a fault a retry repairs: the orb alone", OPEN, { fault: retried }, NONE],
        ["a fault whose step is asking again: the orb alone", OPEN, { fault: { title: "The AI model did not answer", action: view.faultText({ kind: "error", reason: "brain=stream-error", category: "other" }, "chained", null).action } }, NONE],
        ["the console shows a fault", OPEN, { fault: stepped, consoleOpen: true }, NONE],
        ["the console shows the conversation", OPEN, { consoleOpen: true, heard: "hello" }, NONE],
        ["a hidden orb shows no words", { ...OPEN, ...hidden }, { heard: "hello" }, NONE],
        ["the microphone hears nothing", OPEN, { inputLine: "No sound from the microphone." }, ["state", "", "", "input", "No sound from the microphone."]],
        ["a still orb names listening", OPEN, { still: true }, ["state", "Listening", "", "none", ""]],
        ["a still orb names thinking over his words", { ...OPEN, ...THINKING }, { still: true, heard: "hi" }, ["state", "Thinking", "", "heard", "hi"]],
        ["a still orb names a task", { ...OPEN, ...tool }, { still: true }, ["state", "Working", "", "none", ""]],
        ["a still orb names speaking", { ...OPEN, ...speaking }, { still: true }, ["state", "Speaking", "", "none", ""]],
        ["a still idle orb names nothing", {}, { still: true }, NONE],
        // A pointer resting on the orb names its state in the same box,
        // with the orb's own name, and stays away from every other box.
        ["a pointed orb names listening", OPEN, { pointed: true }, ["state", "Listening", "", "none", ""]],
        ["a pointed orb names thinking", { ...OPEN, ...THINKING }, { pointed: true }, ["state", "Thinking", "", "none", ""]],
        ["a pointed orb names a task", { ...OPEN, ...tool }, { pointed: true }, ["state", "Working", "", "none", ""]],
        ["a pointed orb names speaking", { ...OPEN, ...speaking }, { pointed: true }, ["state", "Speaking", "", "none", ""]],
        ["a pointed idle orb names Ready", {}, { pointed: true }, ["state", "Ready", "", "none", ""]],
        ["a pointed red orb names its fault", OPEN, { pointed: true, fault: retried }, ["state", retried.title, "", "none", ""]],
        ["a pointed muted orb names the mute", OPEN, { pointed: true, micMuted: true }, ["state", "Microphone muted", "", "none", ""]],
        ["a pointed orb keeps away from his words", OPEN, { pointed: true, heard: "hi" }, ["state", "", "", "heard", "hi"]],
        ["a pointed orb keeps away from a muted answer", OPEN, { pointed: true, answer: "Yes." }, ["state", "", "", "answer", "Yes."]],
        ["a pointed orb keeps away from a question", OPEN, { pointed: true, held: true }, ["hold", "", "", "question", ""]],
        ["a pointed orb keeps away from a problem line", OPEN, { pointed: true, fault: stepped }, ["fault", "", "", "action", stepped.action]],
        ["a pointed orb keeps away from the Skydive line", OPEN, { pointed: true, screenTask: skydive }, ["screen", skydive.name, "OpenAI", "none", ""]],
    ];
    for (const [label, regions, input, expected] of rows) assert.deepEqual(run(regions, input), expected, label);
    assert.equal(view.overlayCard({ ...base, state: null }).kind, "none", "no state: no card");
    const turn = copy(view.overlayCard({ ...base, state: detail(OPEN).state, heard: "a" }));
    const thinking = copy(view.overlayCard({ ...base, state: detail({ ...OPEN, ...THINKING }).state, heard: "a" }));
    assert.equal(turn.key, thinking.key, "one turn keeps one key across its states");
    assert.deepEqual([turn.settled, thinking.settled], [true, false], "a thinking turn is not settled");
    // The orb's name: each state's, a fault's title, the wait and the mute.
    const name = (regions, fault = null, muted = false) => view.orbName(detail(regions).state, fault, muted);
    assert.equal(name({ ...OPEN, ...THINKING }), "Thinking");
    assert.equal(name({ ...OPEN, ...tool }), "Working");
    assert.equal(name(OPEN, retried), retried.title, "a fault's title names the red orb");
    assert.equal(name(OPEN, null, true), "Microphone muted");
    assert.equal(name({ ...OPEN, forwardWait: { kind: "waiting" } }), view.FORWARD_WAIT_TEXT);
}

function verifyReplyCard(view) {
    const row = (role, at, session = "1:0") => ({ gen: 1, role, text: role + " " + at, stage: "final", at, session });
    const log = [row("user", 10), row("assistant", 20)];
    const muted = { voiceMute: { kind: "on" } };
    const hidden = { visibility: { kind: "hidden" } };
    const speaking = { playback: { kind: "playing", gen: 1, op: 5, source: 4, interruptible: true, admission: { kind: "started" }, deadline: null } };
    const tool = { ...THINKING, action: { kind: "running", gen: 1, op: 7, tool: "shell", brain: 4, limit: { kind: "expired" }, cancellation: { kind: "available" } } };
    const held = { ...THINKING, approval: { kind: "held", purpose: "action", gen: 1, op: 6, id: "a1", digest: "d1", deadline: 90, shownAt: null,
        physical: true, verb: "Confirm", destructive: false, text: "Fixture action", tool: "fixture", timeoutMs: 1000, cancellable: false, brain: 4, grantable: false, always: false, pressNeeded: false, label: "", details: "" } };
    const fault = { fault: { kind: "error", reason: "brain=stream-error", category: "other" } };
    const spoken = { gen: 1, role: "assistant", text: "assistant 20" };
    // The judge runs in its library's own context; compare plain copies.
    const card = (regions, rows = log, session = "1:0", caption = null) => copy(view.replyCard(rows, detail(regions).state, session, caption, null));
    const answer = (settled = true, mode = "answer") => ({ key: "1:20", answer: { gen: 1, at: 20 }, mode, fault: null, settled });
    // The orb's own card shows Jarvis's words while the orb shows, so the
    // card under the J shows only while the orb is hidden.
    const quiet = { ...muted, ...hidden };
    assert.equal(card({}), null, "voice on and orb shown: no card");
    assert.equal(card(muted), null, "muted with the orb shown: the orb's card holds the words");
    assert.deepEqual(card(hidden), answer(), "orb hidden: the newest answer");
    assert.deepEqual(card(quiet), card(hidden), "muted and hidden: the same card");
    assert.equal(card(quiet, [row("assistant", 5), row("user", 30)]), null, "the user's words after an answer show no card");
    assert.equal(card(quiet, log, "2:0"), null, "another conversation's rows show no card");
    assert.equal(card(quiet, null), null, "no conversation log shows no card");
    assert.equal(card(quiet, log.concat([row("assistant", 40)])).key, "1:40", "a newer answer replaces the card");
    assert.deepEqual(card({ ...hidden, ...speaking }, log, "1:0", spoken), answer(false, "follow"),
        "the orb hidden and the voice speaking: the words as Jarvis speaks them, not settled");
    assert.deepEqual(card({ ...quiet, ...speaking }, log, "1:0", spoken), answer(false),
        "a muted voice speaks no words to follow: the answer, not settled");
    assert.deepEqual(card({ ...hidden, ...speaking }, log, "1:0", { ...spoken, gen: 2 }), answer(false),
        "another generation's caption is not this answer's words");
    // A partial answer, then a tool or a held request that outlasts the
    // hold, then the final words of the same row: the card is never settled
    // until the turn ends, so its hold never starts and the final words show.
    for (const [label, waiting] of [["a running tool", tool], ["a held request", held], ["thinking again", THINKING]]) {
        assert.deepEqual(card({ ...quiet, ...waiting }), answer(false), label + " keeps the partial answer unsettled");
        assert.deepEqual(card(quiet), answer(), label + " ended: the same row settles and shows");
    }
    const prompt = "Delete draft.txt?\n/home/fixture/draft.txt";
    const pending = { ...quiet, ...held, approval: { ...held.approval, text: prompt } };
    assert.equal(card(pending, [row("user", 10), { ...row("assistant", 20), text: prompt.replace("\n", " ") }]), null,
        "the caption of the exact held question is shown only on its actionable card");
    assert.deepEqual(card(pending), answer(false), "unrelated muted words remain visible during a hold");
    assert.deepEqual(card({ ...hidden, ...fault }), { key: "fault:0:brain=stream-error", answer: null, mode: "fault",
        fault: { title: "The AI model did not answer", action: view.faultText(fault.fault, detail(fault).state.engine.kind, null).action }, settled: true },
        "a fault reads on the card in its plain words with no answer to open at");
    assert.equal(card(fault), null, "a fault with the voice on and the orb shown is the overlay's");
    const lost = 'device-lost target="fixture.mic" from=default microphones=0[]';
    const failed = card({ ...hidden, fault: { kind: "error", reason: lost, category: "other" } });
    assert.equal(failed.mode, "fault");
    assert.equal(view.faultKind({ kind: "error", reason: lost, category: "other" }), "device");
    verifyReplyPublication(card({ ...hidden, ...fault }), failed);
    // One answer identity, which the card and the console both read.
    assert.equal(view.isAnswer(row("assistant", 20), { gen: 1, at: 20 }), true);
    assert.equal(view.isAnswer(row("user", 20), { gen: 1, at: 20 }), false, "the user's words are no answer");
    assert.equal(view.isAnswer(row("assistant", 21), { gen: 1, at: 20 }), false, "another row is not the answer");
    assert.equal(view.isAnswer({ ...row("assistant", 20), gen: 2 }, { gen: 1, at: 20 }), false, "another generation's row is not the answer");
    assert.equal(view.isAnswer(row("assistant", 20), null), false, "no answer names no row");
}
// The service publishes the card again whenever its decision changes, its
// words included (Service.qml replyKey), not only when its key does.
function verifyReplyPublication(before, after) {
    const service = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    const found = service.match(/^    readonly property string replyKey: (.*)$/m);
    assert.notEqual(found, null, "one shipped publication key");
    const key = shown => vm.runInContext(found[1], vm.createContext({ replyShown: shown }));
    assert.notEqual(key(before), key(after), "a change of the card's words republishes it");
    assert.equal(key(before), key(JSON.parse(JSON.stringify(before))), "an equal decision publishes nothing new");
    assert.equal(key(null), "", "no card publishes the empty key");
}

// SessionRunner's speech port emits speech-failed; its brain port emits
// brain-failed even for a delegation under duplex. The engine's category
// selects the stopped action across the bubble, bar and reply card.
function verifyVoiceFaults(logic, view) {
    const step = (state, event) => copy(logic.reduce(state, event));
    const callback = (type, owner, at, extra = {}) => ({ type, gen: owner.gen, op: owner.op, at, ...extra });
    const ready = engine => {
        let s = step(logic.initial(), { type: "snapshot", at: 0, locked: false, configured: true, settings: {}, engine }).state;
        s = step(s, { type: "indicator", gen: s.gen, shown: true, bar: "gone", at: 1 }).state;
        return s;
    };
    const listening = () => {
        let s = step(ready("duplex"), { type: "talk-down", at: 10 }).state;
        return step(s, callback("capture-opened", s.capture, 20)).state;
    };
    const voice = { company: "OpenAI" };
    const sharedOrigins = ["speech", "brain-chained", "brain-duplex"];
    for (const [reason, category, speechKind, tab, origins] of [
        ["net=closed", "other", "voiceConnection", "Settings", sharedOrigins],
        ["net=socket-not-open", "connection", "voiceNetwork", "Settings", ["speech"]],
        ["net=recipient", "other", "voiceConnection", "Settings", sharedOrigins],
        ["live=key-refused", "account", "keyRefused", "Settings/voiceAccount", ["speech"]],
        // Realtime.eventOf keeps the provider's typed error on both event forms.
        ["live=server-error type=server_error code=insufficient_quota", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        ["live=server-error type=rate_limit_error code=rate_limit_exceeded", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        ["live=server-error type=invalid_request_error code=invalid_api_key", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        ["live=response status=failed type=server_error code=insufficient_quota", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        ["live=response status=failed type=rate_limit_error code=rate_limit_exceeded", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        ["live=response status=failed type=invalid_request_error code=invalid_api_key", "account", "voiceAccount", "Settings/voiceAccount", ["speech"]],
        // Both cloud adapters can refuse the provider's returned audio format.
        ["live=format", "setup", "voiceSetup", "Settings/voice", ["speech"]],
        ["live=server-error type=invalid_request_error code=unknown_parameter", "other", "voiceConnection", "Settings", ["speech"]],
        ["live=response status=failed type=server_error code=inference_error", "service", "voiceConnection", "Settings", ["speech"]],
        ["live=input-overflow", "connection", "voiceInput", "Settings", ["speech"]],
        ["live=send-backlog", "connection", "voiceInput", "Settings", ["speech"]],
        ["live=disconnected code=1006", "connection", "voiceNetwork", "Settings", ["speech"]],
        ["live=start-timeout", "connection", "voiceConnection", "Settings", ["speech"]],
        ["live=response status=incomplete reason=max_output_tokens", "reply-cut", "voiceReply", "Settings", ["speech"]]
    ]) {
        const restart = Engine.restartOf(reason, { acted: false, answered: false, remote: true });
        const transient = ["connection", "reply-cut", "service"].includes(category);
        assert.deepEqual(restart, { kind: transient ? "restart" : "none", category }, reason + ": engine judgement");
        for (const origin of origins) {
            let s;
            if (origin === "brain-chained")
                s = step(ready("chained"), { type: "say", text: "fixture request", at: 20 }).state;
            else {
                s = listening();
                if (origin === "brain-duplex")
                    s = step(s, callback("delegation", s.speech, 21, { id: "fixture", text: "fixture request" })).state;
            }
            const speech = origin === "speech";
            if (transient) {
                const first = step(s, callback("speech-failed", s.speech, 29, { reason, restart }));
                assert.deepEqual([first.state.fault.kind, first.state.restart], ["none", { kind: "restarted", category }],
                    reason + ": the first transient failure recovers");
                s = first.state;
            }
            const event = callback(speech ? "speech-failed" : "brain-failed", speech ? s.speech : s.turn, 30,
                { reason, restart });
            const failed = step(s, event);
            assert.deepEqual(failed.state.fault, speech ? { kind: "voice-connection", reason, category } : { kind: "error", reason, category },
                origin + " " + reason + ": retain the admitted fault origin and reason");
            assert.equal(logic.validate(failed.state), true, "the fault is an exact state-wire variant");
            if (speech) {
                for (const fault of [{ ...failed.state.fault, retry: 0 }, { ...failed.state.fault, reason: null }])
                    assert.equal(logic.validate({ ...failed.state, fault }), false, "no extra or unchecked voice fault fields");
            }
            assert.deepEqual([failed.state.speech.kind, failed.state.conversation.kind, failed.state.restart],
                ["closed", "ended", transient ? { kind: "restarted", category } : { kind: "none" }],
                "a stopped fault does not gain a restart allowance");
            assert.equal(logic.canEngage(failed.state), false, "the fault blocks capture until a user recovery");
            assert.equal(failed.effects.some(e => ["capture-open", "speech-open"].includes(e.kind)), false, "no automatic voice restart");
            let settled = failed.state;
            if (settled.capture.kind === "closing")
                settled = step(settled, callback("capture-closed", settled.capture, 31)).state;
            const expectedKind = speech ? speechKind : "brain";
            const expected = copy(view.faultText(failed.state.fault, failed.state.engine.kind, voice));
            assert.equal(view.faultKind(failed.state.fault), expectedKind);
            assert.deepEqual(links([expected.action]).map(target => [target.page, target.tab]), [["vgs.jarvis", tab]],
                origin + " " + reason + ": one action at the failed owner's Settings field");
            assert.deepEqual(copy(view.faultText(settled.fault, settled.engine.kind, voice)), expected,
                origin + " " + reason + ": the bubble names the failed owner");
            const bar = view.view(up(settled), voice);
            assert.deepEqual(copy(bar.tooltipDetails), [expected.action], "the state-only bar keeps the same fault recovery");
            const card = view.replyCard([], { ...settled, visibility: { kind: "hidden" } }, "fixture", null, voice);
            assert.deepEqual(copy(card.fault), { title: expected.title, action: expected.action }, "the widget reply card shares the bubble's title and action");
            const orbStep = view.faultStep(expected);
            assert.ok(links([orbStep]).length <= 1, origin + " " + reason + ": the orb's step line holds one link at most");
            if (speech) {
                const late = step(settled, { ...event, at: 32 });
                assert.deepEqual(late.state.fault, settled.fault, "retired speech cannot replace the fault");
                assert.equal(late.state.stale, settled.stale + 1);
                const recovered = step(settled, { type: "talk-down", at: 400 });
                assert.deepEqual([recovered.state.fault.kind, recovered.state.conversation.kind, recovered.state.speech.kind],
                    ["none", "active", "open"], "a user Talk press still recovers the voice fault");
            }
        }
    }

}

function voiceFaultControls() {
    const temp = fs.mkdtempSync(path.join(os.tmpdir(), "jarvis-voice-fault-control-"));
    try {
        for (const file of ["SetupGate.js", "Session.js", "WidgetView.js"])
            fs.copyFileSync(path.join(dir, file), path.join(temp, file));
        const controls = [
            ["Session loses the speech origin", "Session.js", 'failConversation(s, effects, e, { kind: "voice-connection", reason: e.reason });',
                'failConversation(s, effects, e, { kind: "error", reason: e.reason });'],
            ["Session loses the engine category", "Session.js", 's.fault = Object.assign({}, fault, { category: e.restart.category });',
                's.fault = Object.assign({}, fault, { category: "other" });'],
            ["the view guesses from the reason", "WidgetView.js", 'if (fault.kind === "voice-connection")',
                'if (false)'],
            ["Voice loses the account action", "WidgetView.js", 'if (fault.category === "account") return "voiceAccount";',
                'if (false) return "voiceAccount";'],
            ["Voice loses the setup action", "WidgetView.js", 'if (fault.category === "setup") return "voiceSetup";',
                'if (false) return "voiceSetup";'],
            ["Voice assigns account repair to transient faults", "WidgetView.js", 'if (fault.category === "account") return "voiceAccount";',
                'if (true) return "voiceAccount";'],
            ["Voice account action points at the AI account", "WidgetView.js", 'Check your key under [API key](page:vgs.jarvis/Settings/voiceAccount).',
                'Check your key under [API key](page:vgs.jarvis/Settings/brain).']
        ];
        for (const [label, file, needle, replacement] of controls) {
            const original = fs.readFileSync(path.join(dir, file), "utf8");
            assert.equal(original.split(needle).length, 2, label + ": one mutation target");
            const changed = original.replace(needle, replacement);
            assert.notEqual(changed, original);
            fs.writeFileSync(path.join(temp, file), changed);
            assert.throws(() => verifyVoiceFaults(load(path.join(temp, "Session.js")), load(path.join(temp, "WidgetView.js"))),
                assert.AssertionError, label + ": the real origin contract must fail");
            fs.writeFileSync(path.join(temp, file), original);
        }
        console.log("test-jarvis-widget: voice-fault-controls=" + controls.length + " control=detected");
    } finally { fs.rmSync(temp, { recursive: true, force: true }); }
}

if (process.argv.includes("--voice-fault-control")) {
    voiceFaultControls();
    process.exit(0);
}
const source = fs.readFileSync(path.join(dir, "WidgetView.js"), "utf8");
verifySkydive(load(path.join(dir, "WidgetView.js")));
verify(load(path.join(dir, "WidgetView.js")));
voiceFaultControls();
// Execute the service's reset notification owner. Repeated state snapshots
// cannot repeat the explanation, while a later reset has its own identity.
{
    const service = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    const matches = [...service.matchAll(/^    function conversationChanged\(previous, current\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(matches.length, 1);
    const notices = [];
    let now = 1000;
    const ctx = vm.createContext({ View: load(path.join(dir, "WidgetView.js")), notice: value => notices.push(value),
        conversationStarted: 0, Date: { now: () => now++ } });
    const deliver = vm.runInContext("(" + matches[0][0] + ")", ctx);
    let previous = { gen: 1, conversation: { kind: "active", purpose: "conversation" }, history: { kind: "current", epoch: 1 } };
    deliver(null, previous);
    assert.equal(ctx.conversationStarted, 1000, "Talk's opening time precedes its first caption");
    deliver(previous, previous);
    assert.equal(ctx.conversationStarted, 1000);
    assert.equal(notices.length, 0, "startup is not a reset");
    for (const [epoch, reason] of [[2, "requested"], [3, "turn-limit"]]) {
        const current = { ...previous, history: { kind: "reset", epoch, reason } };
        deliver(previous, current);
        const expected = notices.length;
        deliver(current, current);
        assert.equal(notices.length, expected, "a repeated state keeps one explanation");
        previous = current;
    }
    assert.equal(notices.length, 2);
    for (const notice of notices) {
        assert.equal(notice.tone, "info");
        assert.ok(notice.message.length > 0);
        assert.ok(Object.hasOwn(Lucide.ICONS, notice.icon));
    }
    assert.notEqual(notices[0].message, notices[1].message, "automatic reset explains its different cause");
}

// A continuation belongs to the call that used the earlier words. Its
// button must never reset a replacement call or an already reset history.
{
    const service = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    const notices = [];
    const intents = [];
    const ctx = vm.createContext({
        View: load(path.join(dir, "WidgetView.js")),
        shell: { notify: { send: (options, done) => {
            notices.push({ options: copy(options), done });
            return "ok";
        } } },
        childSerial: 1, child: { running: true }, lifetime: { kind: "ready" }, cause: "",
        locked: false, lockObservation: () => ctx.locked,
        sessionState: { gen: 4, conversation: { kind: "active", purpose: "conversation" }, history: { epoch: 2 } },
        sendIntent: name => intents.push(name)
    });
    for (const name of ["notice", "newConversation", "callNotice"]) {
        const method = service.match(new RegExp("^    function " + name + "\\(.*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(method, name + " is a service method");
        vm.runInContext(method[0], ctx);
    }
    const continued = { reason: "continued", gen: 4 };
    ctx.callNotice({ reason: "unbroken", gen: 5 });
    assert.deepEqual(notices.pop().options, copy(ctx.View.callClosedNotice()), "the sound limit still explains the close");
    ctx.callNotice({ ...continued, gen: 3 });
    ctx.sessionState.conversation.kind = "ended";
    ctx.callNotice(continued);
    ctx.sessionState.conversation.kind = "active";
    ctx.locked = true;
    ctx.callNotice(continued);
    ctx.locked = false;
    assert.equal(notices.length, 0, "a retired call or locked session shows no continuation");

    ctx.callNotice(continued);
    assert.equal(notices.length, 1);
    const { options, done } = notices.pop();
    assert.equal(options.transient, true);
    assert.equal(options.tone, "info");
    assert.ok(Object.hasOwn(Lucide.ICONS, options.icon));
    assert.equal(options.actions.length, 1);
    const [action] = options.actions;
    assert.equal(action.label, "New conversation");
    done("", "delivered");
    done("other", "delivered");
    done(action.id, "failed");
    ctx.locked = true;
    done(action.id, "delivered");
    ctx.locked = false;
    ctx.childSerial++;
    done(action.id, "delivered");
    ctx.childSerial--;
    ctx.sessionState.gen++;
    done(action.id, "delivered");
    ctx.sessionState.gen--;
    ctx.sessionState.conversation.kind = "ended";
    done(action.id, "delivered");
    ctx.sessionState.conversation.kind = "active";
    ctx.sessionState.history.epoch++;
    done(action.id, "delivered");
    assert.deepEqual(intents, [], "only the current unlocked call can act on its notice");
    ctx.callNotice(continued);
    const press = notices.pop().done;
    press(action.id, "delivered");
    press(action.id, "delivered");
    assert.deepEqual(intents, ["new-conversation"], "one press uses the existing reset intent");
}

// Restart presentation keeps the typed category/action, linked recovery and
// transient notification lifetime. Wording belongs to copy review.
const KEYED = /(?:brain|net)=|[a-z-]+=[a-z0-9-]/;
function verifyRestart(view, history) {
    for (const category of copy(Session.FAULT_CATEGORIES)) {
        const restart = { kind: "restarted", category };
        const lines = [true, false].map(listening => copy(view.restartLine(restart, listening)));
        for (const line of lines) {
            assert.equal(typeof line.title, "string");
            assert.equal(typeof line.action, "string");
            assert.equal(KEYED.test(line.title + " " + line.action), false, category);
        }
        assert.notEqual(lines[0].action, lines[1].action, "open and closed input have distinct guidance");
        const messages = [];
        for (const listening of [true, false]) {
            const notice = copy(view.restartNotice(category, listening));
            assert.deepEqual([notice.tone, notice.transient, notice.actions.map(action => action.id)],
                ["warning", true, [view.PROBLEMS_ACTION]], category + " notice");
            assert.ok(Object.hasOwn(Lucide.ICONS, notice.icon));
            assert.equal(typeof notice.message, "string");
            assert.equal(KEYED.test(notice.title + " " + notice.message), false, category + ": no keyed cause");
            messages.push(notice.message);
        }
        assert.notEqual(messages[0], messages[1], "the notice distinguishes input admission");
        const bodies = [];
        for (const action of ["restarted", "stopped"]) {
            const row = { time: "2026-11-09T08:00:00.000Z", kind: "fault", cause: "net=request", status: null, category, action };
            const offer = copy(history.problem(row));
            assert.equal(typeof offer.title, "string");
            assert.equal(typeof offer.body, "string");
            assert.equal(KEYED.test(offer.title + " " + offer.body), false);
            bodies.push(offer.body);
            assert.deepEqual(copy(history.problems([row], "")), [offer]);
            assert.equal(history.problems([row], "net=request").length, 0, "the keyed cause is not in the row");
        }
        assert.notEqual(bodies[0], bodies[1], "the Problems row distinguishes the recovery action");
    }
    // A refused Codex feature's or catalog key's row names it, so a search finds it.
    for (const [cause, name] of [["brain=codex-feature name=fixture_tool", "fixture_tool"], ["brain=codex-catalog name=fixture_key", "fixture_key"]]) {
        const refused = { time: "2026-11-09T08:00:00.000Z", kind: "fault", cause, status: null, category: "other", action: "stopped" };
        assert.equal(history.problems([refused], name).length, 1, cause + " names the refused setting");
        assert.equal(KEYED.test(history.problem(refused).body), false, cause + " shows no keyed cause");
    }
    for (const kind of ["none", "spent"]) assert.equal(view.restartLine({ kind }, true), null, kind);
    for (const restart of [null, { kind: "used" }, { kind: "restarted", category: "unknown" }])
        assert.throws(() => view.restartLine(restart, true), /jarvis widget: (restart|category)=/, JSON.stringify(restart));
    assert.throws(() => history.problem({ time: "2026-11-09T08:00:00.000Z", kind: "fault", cause: "net=request", status: null, category: "service", action: "retried" }),
        /jarvis history: action=/);
    // The bar keeps its state look and adds the restart line under it.
    const restarted = { restart: { kind: "restarted", category: "service" } };
    for (const [label, regions, state, hasRestart] of [
        ["listening again", { ...OPEN, ...restarted }, "listening", true],
        ["conversation ended", restarted, "ready", true],
        ["spent", { ...OPEN, restart: { kind: "spent" } }, "listening", false]
    ]) {
        const bar = view.view(up(regions), null);
        assert.equal(bar.state, state, label);
        assert.equal(bar.tooltipDetails.length, hasRestart ? 1 : 0, label);
        assert.equal(KEYED.test(bar.tooltipDetails.join(" ")), false);
    }
    // A second failure in the restarted conversation shows today's fault.
    const second = { ...restarted, fault: { kind: "error", reason: "brain=stream-failed", category: "other" } };
    const bar = view.view(up(second), null);
    assert.deepEqual([bar.state, bar.tooltipDetails.length], ["problem", 1]);
    assert.equal(view.faultKind(second.fault), "brain");
}
const historyFile = path.join(dir, "History.js");
verifyRestart(load(path.join(dir, "WidgetView.js")), load(historyFile));
// The service posts one notice as a restart starts, and its action, and
// only its action, opens the console's Problems list.
function verifyRestartNotice(service, view) {
    const matches = [...service.matchAll(/^    function restartChanged\(previous, current\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(matches.length, 1, "one shipped restart notice owner");
    const notices = [], warnings = [];
    let summoned = 0;
    const ctx = vm.createContext({ View: view, notice: (value, done) => notices.push({ value, done }),
        summonProblems: () => summoned++, console: { warn: line => warnings.push(line) } });
    const deliver = vm.runInContext("(" + matches[0][0] + ")", ctx);
    const state = (restart, conversation = "ended", failures = restart.kind === "restarted" ? ["brain-failed:" + restart.category] : []) => ({ restart, failures, conversation: conversation === "ended" ? { kind: "ended" } : { kind: "active", purpose: "conversation" } });
    const none = state({ kind: "none" }), open = state({ kind: "restarted", category: "app-stopped" }, "active");
    deliver(null, none);
    deliver(none, none);
    assert.equal(notices.length, 0, "no restart, no notice");
    deliver(none, open);
    deliver(open, open);
    deliver(open, state({ kind: "spent" }, "active"));
    assert.equal(notices.length, 1, "one notice per restart");
    assert.deepEqual(copy(notices[0].value), copy(view.restartNotice("app-stopped", true)));
    assert.deepEqual(warnings, ["jarvis: restart=app-stopped"]);
    notices[0].done("");
    assert.equal(summoned, 0, "a dismissed notice opens nothing");
    notices[0].done(view.PROBLEMS_ACTION);
    assert.equal(summoned, 1, "the action opens the Problems list");
    deliver(state({ kind: "spent" }), state({ kind: "restarted", category: "connection" }));
    assert.equal(notices.length, 2, "a later conversation's restart has its own notice");
    assert.deepEqual(copy(notices[1].value), copy(view.restartNotice("connection", false)));
}
const serviceSource = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
verifyRestartNotice(serviceSource, load(path.join(dir, "WidgetView.js")));
// The console arms a single role read. The service can finish the check
// when the offer ends with no open window and does nothing on later edges.
function verifyTailscaleRecheck(service, view) {
    const start = service.match(/shell\.ipc\.handle\("recheck-main-after-tailscale", (\(\) => \{\n[\s\S]*?^            \})\);/m);
    const watched = service.match(/^    readonly property bool tailscaleConnectAvailable: (.+)$/m);
    const changed = service.match(/^    onTailscaleConnectAvailableChanged: (.+)$/m);
    assert.ok(start && watched && changed, "the service owns the recheck registration and target watch");
    const intents = [];
    const ctx = vm.createContext({ View: view, shell: { handoff: { targets: [] } }, destroying: false,
        recheckAfterTailscale: false, mainReach: { cause: "main-unreachable" }, lifetime: { kind: "ready" }, cause: "",
        child: { running: true }, sendIntent: name => intents.push(name) });
    for (const name of ["finishTailscaleRecheck", "readRole"]) {
        const found = service.match(new RegExp("^    function " + name + "\\(\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name);
        ctx[name] = vm.runInContext("(" + found[0] + ")", ctx);
    }
    Object.defineProperty(ctx, "tailscaleConnectAvailable", { get: vm.runInContext("() => (" + watched[1] + ")", ctx) });
    const arm = vm.runInContext(start[1], ctx);
    const connect = { key: "handoff:vgs.tailscale/connect", kind: "action", available: true };
    const offer = targets => {
        const previous = ctx.tailscaleConnectAvailable;
        ctx.shell.handoff.targets = targets;
        if (previous !== ctx.tailscaleConnectAvailable) vm.runInContext(changed[1], ctx);
    };
    const withdrawn = [{ ...connect, available: false }];
    offer([connect]);
    offer(withdrawn);
    assert.deepEqual(intents, [], "a target change alone does not read the main");
    offer([connect]);
    assert.equal(arm(), "ok");
    assert.deepEqual(intents, [], "wait while Connect remains offered");
    offer(withdrawn);
    assert.deepEqual(intents, ["main-host-read"], "read the main when Connect is withdrawn");
    offer([connect]);
    offer(withdrawn);
    assert.deepEqual(intents, ["main-host-read"], "each press has one read");
    assert.equal(arm(), "ok");
    assert.deepEqual(intents, ["main-host-read", "main-host-read"], "handle a withdrawal that preceded the arm call");
    ctx.mainReach = { cause: "" };
    assert.equal(arm(), "ok");
    assert.equal(intents.length, 2, "other reachability readings do not arm the recheck");
}
verifyTailscaleRecheck(serviceSource, load(path.join(dir, "WidgetView.js")));
// The production decoder and service assemble a private answer. A protected
// answer can open immediately on an unlocked desktop.
{
    const notices = [], windows = [], acknowledgements = [];
    const revision = "a".repeat(64), key = "forward-" + "b".repeat(64);
    let noticeReply = "ok", locked = false, windowReply = "ok";
    const ctx = vm.createContext({ Protocol: load(path.join(dir, "JarvisProtocol.js")), outputTail: "", cause: "", lifetime: { kind: "ready" },
        childSerial: 1, child: { running: true }, answerChunks: null, lockObservation: () => locked, broken: value => assert.fail(value),
        send: fields => acknowledgements.push(copy(fields)),
        shell: { manifest: { __revision: revision }, notify: { send(options, done) { notices.push({ options: copy(options), done }); return noticeReply; } },
            surfaces: { summon(kind, payload) { windows.push([kind, JSON.parse(payload)]); return windowReply; } } } });
    for (const name of ["receive", "forwardAnswer", "notice"]) {
        const found = serviceSource.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        assert.ok(found, name);
        ctx[name] = vm.runInContext("(" + found[0] + ")", ctx);
    }
    const part = (key, text, more, screen_only) =>
        ctx.receive(JSON.stringify({ v: 1, type: "forward-answer", revision, gen: 4, key, text, more, screen_only }) + "\n");
    part(key, "Private first paragraph", true);
    assert.equal(notices.length, 0);
    assert.deepEqual(acknowledgements, [], "a partial answer leaves the receipt pending");
    part(key, "\nPrivate last paragraph", false);
    const [notice] = notices;
    assert.equal(notices.length, 1);
    assert.deepEqual(acknowledgements, [], "a started notice leaves the receipt pending");
    assert.ok(!JSON.stringify(notice.options).includes("Private"));
    assert.equal(notice.options.actions.length, 1);
    notice.done(notice.options.actions[0].id, "delivered");
    assert.deepEqual(windows, [["window", { forwardedAnswer: "Private first paragraph\nPrivate last paragraph" }]]);
    const acknowledgement = (key, delivery) => ({ type: "forward-notice", key, delivery });
    const opened = acknowledgement(key, "delivered");
    assert.deepEqual(acknowledgements, [opened], "the completed notice acknowledges its answer once");

    const dismissedKey = "forward-" + "c".repeat(64);
    part(dismissedKey, "Private answer on a dismissed notice", false);
    notices[1].done("", "delivered");
    assert.equal(windows.length, 1, "dismiss leaves the answer private");
    const dismissed = acknowledgement(dismissedKey, "delivered");
    assert.deepEqual(acknowledgements, [opened, dismissed]);

    const failedKey = "forward-" + "d".repeat(64);
    part(failedKey, "Private answer on a failed notice", false);
    assert.deepEqual(acknowledgements, [opened, dismissed]);
    notices[2].done("", "failed");
    const failed = acknowledgement(failedKey, "failed");
    assert.deepEqual(acknowledgements, [opened, dismissed, failed], "a failed completion reports failure");

    noticeReply = "refused: notify=fixture";
    const refusedKey = "forward-" + "e".repeat(64);
    part(refusedKey, "Private answer on a refused notice", false);
    const refused = acknowledgement(refusedKey, "failed");
    assert.deepEqual(acknowledgements, [opened, dismissed, failed, refused], "a refusal reports failure without a callback");

    noticeReply = "ok";
    const retiredKey = "forward-" + "f".repeat(64);
    const retiredAnswer = "Private answer from a replaced daemon";
    part(retiredKey, retiredAnswer, false);
    ctx.childSerial++;
    notices[4].done(notices[4].options.actions[0].id, "delivered");
    assert.deepEqual(windows.slice(1), [["window", { forwardedAnswer: retiredAnswer }]], "Open still displays the answer after daemon replacement");
    assert.deepEqual(acknowledgements, [opened, dismissed, failed, refused], "a retired callback cannot acknowledge the replacement daemon");

    part(retiredKey, retiredAnswer, false);
    ctx.childSerial++;
    locked = true;
    notices[5].done(notices[5].options.actions[0].id, "delivered");
    assert.equal(windows.length, 2, "a replaced daemon's notice cannot open while locked");
    assert.deepEqual(acknowledgements, [opened, dismissed, failed, refused]);

    const protectedKey = "forward-" + "1".repeat(64);
    part(protectedKey, "Private answer", false, true);
    assert.equal(windows.length, 2, "a locked desktop gets the ordinary notice");
    assert.ok(!JSON.stringify(notices[6].options).includes("Private"));
    locked = false;
    notices[6].done("open", "delivered");
    assert.deepEqual(windows.at(-1), ["window", { forwardedAnswer: "Private answer" }]);
    assert.deepEqual(acknowledgements.at(-1), acknowledgement(protectedKey, "delivered"));

    const immediateKey = "forward-" + "2".repeat(64);
    part(immediateKey, "First ", true, true);
    assert.equal(windows.length, 3, "a partial protected answer stays private");
    assert.throws(() => ctx.forwardAnswer({ key: immediateKey, text: "second", more: false }), /forward-answer-order/);
    part(immediateKey, "second", false, true);
    assert.deepEqual(windows.at(-1), ["window", { forwardedAnswer: "First second" }]);
    assert.equal(notices.length, 7, "immediate display posts no notice");
    assert.deepEqual(acknowledgements.at(-1), acknowledgement(immediateKey, "shown"));
    windowReply = "failed";
    const unavailableKey = "forward-" + "3".repeat(64);
    part(unavailableKey, "Private answer", false, true);
    assert.deepEqual(acknowledgements.at(-1), acknowledgement(unavailableKey, "failed"));
}
{
    const temp = fs.mkdtempSync(path.join(os.tmpdir(), "jarvis-restart-control-"));
    try {
        for (const name of ["SetupGate.js", "Session.js", "WidgetView.js", "History.js"])
            fs.copyFileSync(path.join(dir, name), path.join(temp, name));
        const historySource = fs.readFileSync(historyFile, "utf8");
        for (const [label, file, needle, replacement] of [
            ["new category exposes a diagnostic", "WidgetView.js", '"audio": "', '"audio": "audio=fixture '],
            ["bar drops the restart line", "WidgetView.js", 'if (restarted !== null) out.tooltipDetails = ', 'if (false) out.tooltipDetails = '],
            ["restart line over a problem", "WidgetView.js", 'out.state !== "problem" && out.state !== "off"', 'out.state !== "off"'],
            ["restart line ignores listening", "WidgetView.js", 'action: listening ? "VGS restarted Jarvis. Say your request again." :', 'action: false ? "" :'],
            ["notice ignores listening", "WidgetView.js", '(listening ? "This is a new conversation, so say your request again." : "Your next request starts a new conversation.")', '"Your next request starts a new conversation."'],
            ["notice offers no action", "WidgetView.js", 'actions: [{ id: PROBLEMS_ACTION, label: "Show problems" }]', 'actions: []'],
            ["notice holds its run after the card", "WidgetView.js", 'tone: "warning", icon: "vgs-letter-j", transient: true,', 'tone: "warning", icon: "vgs-letter-j",'],
            ["problems ignore fault rows", "History.js", 'if (row.kind === "fault") return faultProblem(row);', ''],
            ["fault rows say restarted always", "History.js", 'body: row.action === "restarted" ? ', 'body: true ? ']
        ]) {
            const original = file === "History.js" ? historySource : source;
            assert.equal(original.split(needle).length, 2, label + ": one mutation target");
            fs.writeFileSync(path.join(temp, file), original.replace(needle, replacement));
            assert.throws(() => verifyRestart(load(path.join(temp, "WidgetView.js")), load(path.join(temp, "History.js"))), assert.AssertionError, label);
            fs.writeFileSync(path.join(temp, file), original);
        }
        for (const [label, needle, replacement] of [
            ["notice on every state", ' || previous !== null && previous.failures.length === current.failures.length', ''],
            ["dismissal opens the console", 'if (action === View.PROBLEMS_ACTION) summonProblems();', 'summonProblems();']
        ]) {
            assert.equal(serviceSource.split(needle).length, 2, label + ": one mutation target");
            assert.throws(() => verifyRestartNotice(serviceSource.replace(needle, replacement), load(path.join(dir, "WidgetView.js"))), assert.AssertionError, label);
        }
    } finally { fs.rmSync(temp, { recursive: true, force: true }); }
}
const controls = [
    ["fault category is unchecked", ' || Session.FAULT_CATEGORIES.indexOf(fault.category) === -1', ''],
    ["typed account/setup keeps its real action", 'return fault.category;', 'return "brain";'],
    ["ElevenLabs drops the bare producer form", '(?:playback-source: jarvis: )?speech=elevenlabs-', 'playback-source: jarvis: speech=elevenlabs-'],
    ["ElevenLabs assigns account repair to transient faults", 'kind === "elevenlabs" && fault.category === "account"', 'kind === "elevenlabs"'],
    ["ElevenLabs loses setup repair", 'kind === "elevenlabs" && fault.category === "setup"', 'false'],
    ["bar loses recovery", '(state === "problem" || state === "off")', 'false'],
    ["no line for an input with no pause", 'case "unbroken":', 'case "unbroken": return "";'],
    ["bar changes the J while listening", '"listening": { icon: "vgs-letter-j"', '"listening": { icon: "audio-lines"'],
    ["bar loses state dots", 'stateDot: style.stateDot', 'stateDot: ""'],
    ["hidden icon lost", 'out.icon = "vgs-letter-j-hidden";', 'out.icon = "vgs-letter-j";'],
    ["badge waits for capture", 'Session.captureWanted(state)', 'false'],
    ["hide without an indicator", 'hideBlock === "indicator"', 'false'],
    ["bar restores shortcut guidance", 'tooltipDetails: recovery', 'tooltipDetails: recovery.concat(["Tap or hold Super+J to talk."])'],
    ["bar loses its state prefix", 'tooltip: "Jarvis: " + ', 'tooltip: "" + '],
    ["microphone guessed unmuted", 'function microphoneMuted(value) {\n    if (value === undefined) return null;', 'function microphoneMuted(value) {\n    if (value === undefined) return false;'],
    ["menu accepts missing source", 'micMuted === null ? "Connect a microphone or choose one in Sound" : ""', '""'],
    ["prompt loses file path", 'path: filePrompt && lines.length > 1 ? lines[1] : ""', 'path: ""'],
    ["report hint shape unchecked", 'if (value.hint !== undefined && typeof value.hint !== "string") refuse(name, value);', ''],
    ["reply card while the orb shows", 'if (state.visibility.kind !== "hidden") return null;', ''],
    ["reply card for another conversation", 'return row.session === session;', 'return true;'],
    ["reply card for the user's words", 'if (last === null || last.role !== "assistant") return null;', 'if (last === null) return null;'],
    ["reply card keeps the first answer", 'return { key: last.gen + ":" + last.at,', 'return { key: String(last.gen),'],
    ["reply card settles inside a thinking turn", 'return state.turn.kind !== "thinking" && state.turn.kind !== "cancelling" && ', 'return '],
    ["reply card settles while Jarvis speaks", ' && Session.phaseOf(state) !== "speaking";', ';'],
    ["reply card follows a muted voice", 'var speaking = !muted && phase === "speaking"', 'var speaking = phase === "speaking"'],
    ["reply card never follows the voice", 'mode: speaking ? "follow" : "answer"', 'mode: "answer"'],
    ["reply card opens a fault's console", 'answer: null, mode: "fault"', 'answer: { gen: state.gen, at: 0 }, mode: "fault"'],
    ["reply card answers the user's words", 'return answer !== null && row.role === "assistant" && ', 'return answer !== null && '],
    ["reply card answers another generation", 'row.gen === answer.gen && row.at === answer.at', 'row.at === answer.at'],
];
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "jarvis-widget-control-"));
try {
    fs.copyFileSync(path.join(dir, "SetupGate.js"), path.join(temp, "SetupGate.js"));
    fs.copyFileSync(path.join(dir, "Session.js"), path.join(temp, "Session.js"));
    for (const [label, needle, replacement] of controls) {
        assert.equal(source.split(needle).length, 2, label + ": one mutation target");
        const changed = source.replace(needle, replacement);
        assert.notEqual(changed, source);
        const file = path.join(temp, "WidgetView.js");
        fs.writeFileSync(file, changed);
        assert.throws(() => verify(load(file)), assert.AssertionError, label);
    }
} finally { fs.rmSync(temp, { recursive: true, force: true }); }

// The service owns notice deduplication across daemon and conversation
// lifetimes. Run its shipped callback, with the same settings held read-only.
{
    const source = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    const matches = [...source.matchAll(/^    function modelFallback\(message\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(matches.length, 1);
    const backup = Object.freeze({ model: "claude-opus-5-5" });
    const notices = [], settings = Object.freeze({ model: "claude-opus-5.5", fallbacks: Object.freeze([backup]) });
    const saved = JSON.stringify(settings);
    const ctx = vm.createContext({ shell: { settings }, sessionState: { gen: 7 }, modelNotices: new Set(),
        View: load(path.join(dir, "WidgetView.js")), notice: value => notices.push(value) });
    const deliver = vm.runInContext("(" + matches[0][0] + ")", ctx);
    const choice = { saved: settings.model, used: "claude-fable-5-1" };
    for (const gen of [7, 8, 9]) {
        ctx.sessionState = { gen };
        deliver({ ...choice, gen });
    }
    deliver({ ...choice, gen: 8, saved: backup.model });
    assert.equal(notices.length, 1, "one notice for a saved value across conversations and daemon messages");
    for (const gen of [10, 11, 12]) {
        ctx.sessionState = { gen };
        deliver({ ...choice, gen, saved: backup.model });
    }
    assert.equal(notices.length, 2, "a refused last backup also gets one notice");
    assert.equal(JSON.stringify(settings), saved, "primary and backup settings stay as written");
    ctx.shell.settings = Object.freeze({ model: "", fallbacks: Object.freeze([]) });
    deliver({ ...choice, gen: 12, saved: "claude-fable-5-1", used: "" });
    assert.equal(notices.length, 2, "an inferred model with no stored choice raises no saved-choice notice");
    ctx.shell.settings = Object.freeze({ model: "claude-fable-5-1", fallbacks: Object.freeze([]) });
    deliver({ ...choice, gen: 12, saved: "claude-fable-5-1", used: "" });
    assert.equal(notices.length, 3, "saving that same value later still gets its notice");
    for (const [index, model, field] of [[0, choice.saved, "model"], [1, backup.model, "fallbacks"]]) {
        for (const value of [model, choice.used]) assert.ok(notices[index].message.includes(value));
        assert.equal(notices[index].tone, "info");
        const links = pageReference.references(notices[index].message).links;
        assert.equal(links.length, 1);
        assert.deepEqual([links[0].page, links[0].tab], ["vgs.jarvis", "Settings/" + field]);
    }
    assert.equal(pageReference.references(ctx.View.modelFallbackNotice({ saved: choice.saved, used: "" }).message).links.length, 1);
}

// Execute Bubble's shipped callbacks with controlled GUI/render ordering.
// The nested bubble row proves rendering; this case proves which compositor
// answer may acknowledge a real Session hold, without a second frame owner.
// The harness binds every handler Bubble's Connections declare on its
// window and its host by signal name, and a frame fires them in the order
// Qt and the engine queue them: afterAnimating on the GUI thread, then
// afterSynchronizing, the engine's feedbackSubmitted(serial) (only while
// presentation is available) and frameSwapped from the render thread, and
// later the compositor's feedbackPresented or feedbackDiscarded.
function approvalFrames(source, service = serviceSource) {
    let state = detail({ conversation: { kind: "active", purpose: "conversation" }, gen: 1, ...THINKING }).state;
    let at = 0;
    const dispatch = e => {
        const result = Session.reduce(state, { ...e, at });
        state = result.state;
        return result.effects;
    };
    // An open, placed overlay on a layer whose compositor offers
    // presentation: `wanted` is Bubble's open state.
    const plateHost = { presentationAvailable: true, presented: true };
    const root = { wanted: true, visible: true, shown: true, overlayFits: true, placed: true, displayedHold: null,
        currentPlacement: { x: 16, width: 400 }, polishedPlacement: null, synchronizedPlacement: null, lastPlacement: null,
        approvalFrames: [], synchronizedHold: null, submittedFrames: [], plateHost,
        service: { shownApproval: (bubble, hold) => dispatch({ type: "shown", gen: hold.gen, op: hold.op, id: hold.id }) } };
    Object.defineProperty(root, "hold", { get: () => state.approval.kind === "held" ? state.approval : null });
    // QQuickWindow::update: a request for one more frame, made only while a
    // queued snapshot of the current hold waits and nothing is acknowledged.
    let frameRequested = false;
    const unusedCurrent = () => root.displayedHold === null && root.hold !== null && root.approvalFrames.some(frame =>
        frame !== null && frame.id === root.hold.id && frame.gen === root.hold.gen
            && frame.op === root.hold.op && frame.digest === root.hold.digest);
    // The plates' own window, which the host lends: frames are asked of it
    // alone.
    root.plateWindow = { update: () => {
        assert.ok(unusedCurrent(), "a frame is requested only for an unused snapshot of the unacknowledged hold");
        frameRequested = true;
    } };
    root.width = 800;
    root.height = 600;
    root.overlay = { x: 16, y: 16, width: 400, height: 300 };
    const approvalText = { x: 0, y: 0, width: 360, height: 40, implicitHeight: 40 };
    Object.defineProperty(approvalText, "text", { get: () => root.hold?.text ?? "" });
    // The box draws whole while a request holds (Bubble's OverlayCard), at
    // the overlay's origin, its drawn request the column's.
    const textCard = { opacity: 1, x: 0, y: 0 };
    Object.defineProperty(textCard, "consentText", { get: () => approvalText.text });
    const ctx = vm.createContext({ root, approvalText, textCard });
    const evaluate = text => vm.runInContext("(function() { with(root) { return (" + text + "); } })", ctx);
    // The shipped bindings, evaluated like the callbacks, so a frame gates
    // on the column Bubble itself calls whole and the request's
    // availability reads the plate host as Bubble reads it.
    for (const name of ["approvalWhole", "platesPresented", "presentationAvailable", "approvalUnavailable"]) {
        const binding = [...source.matchAll(new RegExp("^    readonly property bool " + name + ": ([\\s\\S]*?)\\n(?=    \\S)", "gm"))];
        assert.equal(binding.length, 1, "one shipped Bubble binding: " + name);
        Object.defineProperty(root, name, { get: evaluate(binding[0][1]) });
    }
    const callbacks = [...source.matchAll(/^    function (approval\w+|rememberDrawnPlacement)\(([^)\n]*)\) \{\n[\s\S]*?^    \}/gm)];
    for (const [text, name] of callbacks) root[name] = vm.runInContext("(function() { with(root) { return (" + text + "); } })", ctx)();
    for (const name of ["approvalPolished", "approvalSynchronized"])
        assert.equal(typeof root[name], "function", "the callback reader finds the shipped " + name);
    // Each Connections block's handlers, by its target.
    const handlers = {};
    const blocks = [...source.matchAll(/^    Connections \{\n        target: root\.(Window\.window|host|plateWindow|plateHost)\n([\s\S]*?)^    \}/gm)];
    for (const [, target, body] of blocks) {
        const table = handlers[target] = {};
        const found = [...body.matchAll(/^        function (on\w+)\(([^)\n]*)\) \{ (.*) \}$/gm)];
        assert.equal(found.length, body.split("function on").length - 1, "the handler reader reads every " + target + " handler");
        for (const [, name, params, code] of found)
            table[name] = vm.runInContext("(function(" + params + ") { with(root) { " + code + " } })", ctx);
    }
    for (const name of ["onAfterAnimating", "onAfterSynchronizing"])
        assert.equal(typeof handlers.plateWindow?.[name], "function", "the handler reader finds the shipped plate window " + name);
    const emit = (target, signal, ...args) => {
        const handler = handlers[target]?.["on" + signal[0].toUpperCase() + signal.slice(1)];
        if (handler !== undefined) handler(...args);
    };
    let serial = 0;
    const polish = () => emit("plateWindow", "afterAnimating");
    // One frame's render-thread signals; it answers the frame's serial, or
    // null when the engine numbered none because presentation is unavailable.
    const render = () => {
        emit("plateWindow", "afterSynchronizing");
        const frame = plateHost.presentationAvailable ? ++serial : null;
        if (frame !== null) emit("plateHost", "feedbackSubmitted", frame);
        emit("plateWindow", "frameSwapped");
        return frame;
    };
    const present = frame => emit("plateHost", "feedbackPresented", frame);
    const discard = frame => emit("plateHost", "feedbackDiscarded", frame);
    const propose = id => dispatch({ type: "approval", gen: 1, op: 4, id, digest: id, purpose: "action",
        text: "Fixture action", physical: false, verb: "Confirm", destructive: false, tool: "fixture", timeoutMs: 1000, cancellable: false });
    const confirm = h => dispatch({ type: "confirm", gen: h.gen, id: h.id, digest: h.digest, source: "button" });
    const refusal = h => confirm(h).find(e => e.kind === "confirm-refused")?.reason;

    polish();
    propose("first");
    const h = root.hold;
    polish();
    present(render());
    assert.equal(state.approval.shownAt, null, "a presented frame that drew an earlier state cannot acknowledge a newer request");
    let frame = render();
    assert.equal(state.approval.shownAt, null, "a submitted and swapped frame the compositor has not answered cannot acknowledge");
    at = 1000;
    assert.equal(refusal(h), "early", "confirmation stays refused until the compositor presents the request's frame");
    discard(frame);
    assert.equal(state.approval.shownAt, null, "a discarded frame cannot acknowledge");
    polish();
    frame = render();
    emit("host", "feedbackPresented", frame);
    assert.equal(state.approval.shownAt, null, "feedback from the orb host cannot acknowledge the plate's request");
    present(frame);
    assert.equal(state.approval.shownAt, 1000, "the presented frame that drew the request acknowledges it");
    at += Session.APPROVAL_DRAW_MS - 1;
    assert.equal(refusal(h), "early", "the draw interval counts from the presented frame");
    at += 1;
    assert.ok(confirm(h).some(e => e.kind === "tool-start"), "the presented frame starts the full draw interval");

    state.action = { kind: "none" };
    propose("second");
    root.displayedHold = null;
    polish();
    frame = render();
    dispatch({ type: "approval-cancel", gen: 1, id: "second" });
    propose("third");
    present(frame);
    assert.equal(state.approval.shownAt, null, "a presented frame of a replaced request cannot acknowledge its successor");
    plateHost.presented = false;
    polish();
    present(render());
    assert.equal(state.approval.shownAt, null, "a plate host that has not presented cannot acknowledge");
    plateHost.presented = true;
    // Service resolves one call, then the compositor fails while placing the
    // replacement card. Use its real reader and Bubble's real placement gate.
    let reply;
    const owner = vm.createContext({ callKey: "call", placementKey: "second", consoleBox: null, consoleKey: "",
        consoleCall: "", consoleFailure: "", consoleReading: false, consoleReadAgain: false,
        shell: { manifest: { name: "Jarvis" }, compositor: { readWindows: done => { reply = done; }, onScreen: () => true } } });
    const reader = [...service.matchAll(/^    function readConsoleBox\(\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(reader.length, 1, "one shipped console geometry reader");
    const read = vm.runInContext("(" + reader[0][0] + ")", owner);
    const placement = [...source.matchAll(/^    readonly property bool placed: (.+)$/gm)];
    assert.equal(placement.length, 1, "one shipped card placement gate");
    const placed = Object.getOwnPropertyDescriptor(root, "placed");
    Object.defineProperty(root, "placed", { configurable: true,
        get: vm.runInNewContext("() => (" + placement[0][1] + ")", { service: owner }) });
    const windows = { ok: true, monitors: [{ id: 1, name: "fixture", x: 800, y: 0, reserved: [0, 30, 0, 0] }],
        clients: [{ class: "org.vgs.shell", title: "Jarvis", mapped: true, monitor: 1, at: [920, 90], size: [500, 400] }] };
    read();
    reply(windows);
    const previous = owner.consoleBox;
    assert.deepEqual(copy(previous), { output: "fixture", x: 120, y: 60, width: 500, height: 400 });
    owner.placementKey = state.approval.id;
    read();
    reply({ ok: false, error: "fixture window query failed" });
    assert.equal(owner.consoleBox, previous, "a failed console query retains the measured rectangle");
    assert.equal(owner.consoleKey, "second", "a failed query cannot publish the replacement card's key");
    assert.equal(root.placed, false);
    polish();
    present(render());
    assert.equal(state.approval.shownAt, null, "a frame drawn before the placement is known cannot acknowledge");
    read();
    reply({ ...windows, clients: [] });
    assert.equal(owner.consoleBox, null, "a successful retry can report that the console closed");
    assert.equal(owner.consoleKey, state.approval.id);
    assert.equal(root.placed, true);
    Object.defineProperty(root, "placed", placed);
    approvalText.height = approvalText.implicitHeight - 1;
    polish();
    present(render());
    assert.equal(state.approval.shownAt, null, "a frame that clips the request's column cannot acknowledge");
    approvalText.height = approvalText.implicitHeight;
    polish();
    present(render());
    assert.notEqual(state.approval.shownAt, null, "the placed whole frame acknowledges its request");

    // Qt commits the next frame before the compositor answers the one
    // before it: the earlier frame, which did not draw the request, is
    // presented while the later frame that drew it waits unanswered.
    dispatch({ type: "approval-cancel", gen: 1, id: "third" });
    root.displayedHold = null;
    polish();
    propose("pipelined");
    polish();
    const early = render();
    const drawing = render();
    present(early);
    assert.equal(state.approval.shownAt, null, "a presented frame that did not draw the request cannot acknowledge a later submitted one");
    present(drawing);
    assert.notEqual(state.approval.shownAt, null, "the later frame's own presented answer acknowledges the request");

    // A later frame that did not draw the request supersedes the earlier
    // frame that drew it: the later one is presented, the earlier one is
    // discarded, and nothing on the screen shows the request.
    dispatch({ type: "approval-cancel", gen: 1, id: "pipelined" });
    root.displayedHold = null;
    polish();
    propose("superseded");
    polish();
    present(render());
    const drew = render();
    root.placed = false;
    polish();
    const covering = render();
    root.placed = true;
    present(covering);
    discard(drew);
    assert.equal(state.approval.shownAt, null, "a later presented frame that did not draw the request cannot acknowledge an earlier one");
    polish();
    present(render());
    assert.notEqual(state.approval.shownAt, null, "the next presented frame that draws the request acknowledges it");

    // A layer without presentation: no frame is numbered, so none can
    // acknowledge, and the request reads unavailable for confirmation.
    dispatch({ type: "approval-cancel", gen: 1, id: "superseded" });
    root.displayedHold = null;
    assert.equal(root.approvalUnavailable, false, "no request, nothing to mark unavailable");
    plateHost.presentationAvailable = false;
    assert.equal(root.approvalUnavailable, false, "no request, nothing to mark unavailable without presentation");
    propose("fourth");
    assert.equal(root.approvalUnavailable, true, "a request without presentation reads unavailable for confirmation");
    polish();
    assert.equal(render(), null, "the engine numbers no frame without presentation");
    at += 1000;
    assert.equal(refusal(root.hold), "early", "a request without presentation stays unconfirmable");
    plateHost.presentationAvailable = true;
    assert.equal(root.approvalUnavailable, false, "presentation returns the request to confirmation");

    // A static hidden bubble: Qt polished a frame it never synced, so the
    // hold's own frame draws an older snapshot, and nothing else draws.
    dispatch({ type: "approval-cancel", gen: 1, id: "fourth" });
    root.displayedHold = null;
    frameRequested = false;
    polish();
    propose("fifth");
    polish();
    present(render());
    for (let frames = 0; frameRequested; frames++) {
        assert.ok(frames < 3, "a static window's frame requests end");
        frameRequested = false;
        polish();
        present(render());
    }
    assert.notEqual(state.approval.shownAt, null, "a static window's hidden hold still receives its acknowledgment");
    assert.equal(root.displayedHold?.id, "fifth", "the acknowledged frame drew the current hold");
}
const bubble = fs.readFileSync(path.join(dir, "Bubble.qml"), "utf8");
approvalFrames(bubble);
const failedRead = "if (!state.ok) return failed(state.error);";
assert.equal(serviceSource.split(failedRead).length, 2, "one failed console read");
assert.throws(() => approvalFrames(bubble, serviceSource.replace(failedRead, "if (!state.ok) return answer(null);")),
    error => error instanceof assert.AssertionError && error.message.includes("retains the measured rectangle"),
    "treating a failed read as a successful empty result must fail the placement assertion");
// The core's existing presentation owner observes real BarItems. Execute its
// shipped geometry and frame callbacks with explicit Qt boundary stand-ins;
// QML fixtures and the nested row still owe the real render/wire proof.
const barHostFile = path.join(__dirname, "../shell/Hosts/BarHost.qml");
const barHost = fs.readFileSync(barHostFile, "utf8");
// The bar host publishes each bar widget's declared cover, the box its
// popup takes in the bar's window, as Jarvis's reply card declares its
// PassivePopup's placed box: on the output, `x` across it and `top` and
// `bottom` counted down from the bar's bottom edge; an empty cover, another
// kind, another origin or an unmapped bar publishes none.
function barCovers(source) {
    // Only Qt type identity is a stand-in; the shipped host still judges covers.
    class BarWidget {
        constructor(cover) { this.cover = cover; }
    }
    const ctx = vm.createContext({ BarWidget, visible: true, backingWindowVisible: true, height: 28 });
    for (const name of ["widgetRows", "mappedWidgetRows", "observeCovers"]) {
        const found = [...source.matchAll(new RegExp("^            function " + name + "\\(\\) \\{\\n[\\s\\S]*?^            \\}", "gm"))];
        assert.equal(found.length, 1, name + ": one shipped host reader");
        ctx[name] = vm.runInContext("(" + found[0][0] + ")", ctx);
    }
    const screen = { name: "DP-1" };
    const card = { x: 1180, y: 32, width: 360, height: 120 };
    const empty = { x: 0, y: 0, width: 0, height: 0 };
    Object.assign(ctx, { screen, host: { screenPresent: true, screen, hostKey: "bar:DP-1" },
        Plugins: { built: { "bar:DP-1": [
            { origin: "core", kind: "bar-widget", instance: {} },
            { origin: "core", kind: "bar-widget", instance: new BarWidget(card) },
            { origin: "core", kind: "bar-widget", instance: new BarWidget(empty) },
            { origin: "plugin", kind: "bar-widget", instance: new BarWidget(card) },
            { origin: "core", kind: "panel", instance: new BarWidget(card) }
        ] } } });
    assert.deepEqual(copy(ctx.observeCovers()), [{ output: "DP-1", x: 1180, width: 360, top: 4, bottom: 124 }]);
    ctx.visible = false;
    assert.deepEqual(copy(ctx.observeCovers()), [], "an unmapped bar publishes no cover");
}
barCovers(barHost);
for (const [label, needle, replacement, error = assert.AssertionError] of [
    ["covers of a malformed widget", "if (!(row.instance instanceof BarWidget)) continue;", "", { name: "TypeError" }],
    ["covers counted from the bar's top", "top: cover.y - height, bottom: cover.y + cover.height - height", "top: cover.y, bottom: cover.y + cover.height"],
    ["covers of an unmapped bar", "if (!visible || !backingWindowVisible || !host.screenPresent || screen !== host.screen) return [];\n                return widgetRows();", "return widgetRows();"],
    ["covers of every widget kind", 'filter(row => row.origin === "core" && row.kind === "bar-widget")', "filter(row => true)"]
]) {
    assert.equal(barHost.split(needle).length, 2, label + ": one cover control target");
    assert.throws(() => barCovers(barHost.replace(needle, replacement)), error, label);
}
function barFrames(source) {
    const later = [], publications = [];
    let frameRequests = 0;
    const ctx = vm.createContext({ frameEpoch: 0, pendingPolishes: 0, eligiblePolishes: 0,
        polishedFrame: null, synchronizedFrame: null, submittedFrames: new Map(),
        framePublished: false, feedbackAvailable: true, candidates: [], observationHost: "bar:focused",
        frameWindow: { update() { frameRequests++; } },
        Layers: { setBarFrame: (host, rows) => publications.push(copy(rows)) },
        Qt: { callLater: fn => later.push(fn) } });
    ctx.barWindow = ctx;
    for (const name of ["invalidateFrame", "requestFrame", "whole", "framePolished", "frameSynchronized", "frameSubmitted", "framePresented"]) {
        const found = [...source.matchAll(new RegExp("^            function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^            \\}", "gm"))];
        assert.equal(found.length, 1, name + ": one shipped host callback");
        ctx[name] = vm.runInContext("(" + found[0][0] + ")", ctx);
    }
    const pending = source.match(/^            readonly property bool framePending: (.*)$/m);
    assert.ok(pending, "the reader found the presentation request binding");
    Object.defineProperty(ctx, "framePending", { get: vm.runInContext("() => (" + pending[1] + ")", ctx) });
    const window = {}, feedback = {};
    for (const [, name, body] of source.matchAll(/^                function on(AfterAnimating|AfterSynchronizing|FrameSwapped)\(\) \{ (.*) \}$/gm))
        window[name] = vm.runInContext("() => { " + body + " }", ctx);
    for (const [, name, expression] of source.matchAll(/^            PresentationFeedback\.on(Submitted|Presented|Discarded): (.*)$/gm))
        feedback[name] = vm.runInContext("(" + expression + ")", ctx);
    const flush = () => { while (later.length) later.shift()(); };
    const swap = () => { window.FrameSwapped?.(); flush(); };
    const submit = serial => {
        window.AfterAnimating();
        window.AfterSynchronizing();
        feedback.Submitted(serial);
        swap();
    };
    const changeCandidates = rows => {
        ctx.candidates = rows;
        ctx.invalidateFrame();
        flush();
    };
    const row = { plugin: "fixture.indicator", revision: "a", output: "focused", key: "1", dot: "success" };
    ctx.candidates = [row];
    window.AfterAnimating();
    assert.deepEqual(publications, [], "existence and polish grant no presentation");
    window.AfterSynchronizing();
    assert.deepEqual(publications, [], "synchronization grants no presentation");
    feedback.Submitted(1);
    assert.deepEqual(publications, [], "submission grants no presentation");
    swap();
    assert.deepEqual(publications, [], "a swapped frame without feedback grants no presentation");
    feedback.Presented(99);
    assert.deepEqual(publications, [], "a presentation for an unknown serial grants nothing");
    feedback.Discarded(1);
    assert.deepEqual(publications, [], "discarded feedback grants nothing");
    feedback.Presented(1);
    assert.deepEqual(publications, [], "a discarded serial cannot later be acknowledged");
    assert.equal(frameRequests, 0, "waiting or discarded feedback schedules no additional render");
    submit(2);
    feedback.Presented(2);
    assert.deepEqual(publications.at(-1), [row]);
    let serial = 2;
    for (const change of ["widget removed", "bar unmapped", "badge disappeared", "new generation", "wrong output"]) {
        changeCandidates([row]);
        const stale = ++serial;
        submit(stale);
        if (change === "bar unmapped") ctx.feedbackAvailable = false;
        changeCandidates([]);
        feedback.Presented(stale);
        assert.deepEqual(publications.at(-1), [], change + ": an old submitted frame cannot re-grant");
        ctx.feedbackAvailable = true;
        changeCandidates([{ ...row, key: change }]);
        submit(++serial);
        feedback.Presented(stale);
        assert.deepEqual(publications.at(-1), [], change + ": the old serial stays withdrawn after a fresh submission");
        feedback.Presented(serial);
        assert.deepEqual(publications.at(-1), copy(ctx.candidates));
    }
    // Qt can skip sync after polish, for example when beginFrame fails.
    // A queued old sync still consumes an older slot after invalidation.
    changeCandidates([row]);
    window.AfterAnimating();
    changeCandidates([{ ...row, key: "after skipped sync" }]);
    const requestsBeforeSync = frameRequests;
    submit(++serial);
    feedback.Presented(serial);
    assert.deepEqual(publications.at(-1), [], "a new polish cannot stand in for an older sync");
    assert.equal(frameRequests, requestsBeforeSync + 1, "an older sync requests a frame for the unused current polish");
    submit(++serial);
    feedback.Presented(serial);
    assert.deepEqual(publications.at(-1), copy(ctx.candidates), "the current snapshot can admit after the old slot drains");
    // Qt's mapToItem is the dependency here, not another geometry judge.
    // These synthetic, untransformed items map by their parent offsets.
    const item = (parent, extra = {}) => ({ parent, x: 0, y: 0, width: 40, height: 24,
        visible: true, opacity: 1, scale: 1, rotation: 0, transform: [], clip: false,
        mapToItem(ancestor, x, y) {
            for (let node = this; node !== ancestor; node = node.parent) {
                assert.notEqual(node, null, "mapping reaches its known ancestor");
                x += node.x; y += node.y;
            }
            return { x, y };
        }, ...extra });
    ctx.contentItem = item(null, { width: 400, height: 40 });
    const widget = item(ctx.contentItem);
    const target = item(widget);
    assert.equal(ctx.whole(target, widget), true);
    for (const [node, key, value] of [
        [target, "visible", false], [widget, "visible", false], [widget, "opacity", 0],
        [widget, "x", -1], [widget, "x", 380], [widget, "scale", 0.5], [widget, "rotation", 10],
        [target, "width", 0]
    ]) {
        const old = node[key]; node[key] = value;
        assert.equal(ctx.whole(target, widget), false, key + ": only a whole visible indicator counts");
        node[key] = old;
    }
    widget.clip = true;
    widget.width = target.width - 1;
    assert.equal(ctx.whole(target, widget), false, "section clipping revokes presentation");
    widget.width = target.width;
    widget.shownX = 1;
    widget.shownWidth = widget.width - 1;
    assert.equal(ctx.whole(target, widget), false, "scroller and fade cover is not a presented widget");
    delete widget.shownX;
    delete widget.shownWidth;
    assert.equal(ctx.whole(target, item(null)), false, "foreign item is not this widget's indicator");
}
barFrames(barHost);
const syncHandler = "function onAfterSynchronizing() { barWindow.frameSynchronized(); }";
for (const [needle, replacement] of [
    [syncHandler, syncHandler + "\n                function onFrameSwapped() { barWindow.framePresented(barWindow.submittedFrames.keys().next().value); }"],
    ["pendingPolishes === eligiblePolishes", "eligiblePolishes > 0"],
    ["!at.visible || ", ""]
]) {
    assert.equal(barHost.split(needle).length, 2, "one host presentation control target");
    assert.throws(() => barFrames(barHost.replace(needle, replacement)), assert.AssertionError,
        "the host guard's removal must falsify its fixture");
}
{
    const source = fs.readFileSync(path.join(__dirname, "../shell/Core/Layers.qml"), "utf8");
    const found = [...source.matchAll(/^    function barIndicators\(ctx\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(found.length, 1, "one core publication reader");
    const records = {
        first: [{ plugin: "fixture.indicator", revision: "a", output: "one", key: "7:listening", dot: "success" }],
        second: [{ plugin: "other.indicator", revision: "a", output: "two", key: "7:listening", dot: "success" },
            { plugin: "fixture.indicator", revision: "old", output: "two", key: "7:listening", dot: "success" },
            { plugin: "fixture.indicator", revision: "a", output: "two", key: "7:present", dot: "" }],
        empty: []
    };
    const helper = [...source.matchAll(/^    function allRows\(table\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(helper.length, 1, "one host-table reader");
    const ctx = vm.createContext({ barFrames: records });
    // The nested QML run has no Array.flat. Exercise the shipped reader with
    // that API absent rather than borrowing Node's larger array API.
    vm.runInContext("Array.prototype.flat = undefined;", ctx);
    ctx.allRows = vm.runInContext("(" + helper[0][0] + ")", ctx);
    const read = vm.runInContext("(" + found[0][0] + ")", ctx);
    const consumer = { active: true, id: "fixture.indicator", manifest: { __revision: "a" } };
    const rows = read(consumer);
    assert.deepEqual(copy(rows), [{ output: "one", key: "7:listening", dot: "success" },
        { output: "two", key: "7:present", dot: "" }],
        "only this plugin and source revision can consume the host's frames");
    assert.ok(Object.isFrozen(rows) && rows.every(Object.isFrozen), "the consumer cannot mutate core presentation records");
    assert.deepEqual(copy(read({ ...consumer, active: false })), [], "retired provider grants nothing");
}
// Forced renewal recovery uses the real Service wire receiver and its existing
// notification owner. Ordinary captions never stand in for delivery.
function renewalNotices(source) {
    const protocol = load(path.join(dir, "JarvisProtocol.js"));
    for (const [label, state, generation, expected] of [
        ...["shown", "hidden"].flatMap(visibility => ["off", "on"].map(voiceMute => [
            visibility + "/" + voiceMute,
            { gen: 7, conversation: { kind: "active", purpose: "conversation" },
                visibility: { kind: visibility }, voiceMute: { kind: voiceMute } }, 7, 1
        ])),
        ["ended", { gen: 7, conversation: { kind: "ended" } }, 7, 0],
        ["stale", { gen: 8, conversation: { kind: "active", purpose: "conversation" } }, 7, 0],
        ["no-state", null, 7, 0]
    ]) {
        const notices = [];
        const ctx = vm.createContext({ Protocol: protocol, sessionState: state, cause: "", lifetime: { kind: "ready" }, outputTail: "",
            shell: { manifest: { __revision: "a".repeat(64) }, notify: { send: value => { notices.push(copy(value)); return "ok"; } },
                status: { set: () => assert.fail("renewal recovery is not a caption or a model turn") } },
            broken: value => assert.fail(value), console: { error: value => assert.fail(value) } });
        for (const name of ["receive", "voiceRenewal", "notice"]) {
            const found = source.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
            assert.ok(found, name + ": shipped notification route");
            ctx[name] = vm.runInContext("(" + found[0] + ")", ctx);
        }
        ctx.receive(JSON.stringify({ v: 1, type: "voice-renewal", revision: "a".repeat(64), gen: generation }) + "\n");
        assert.equal(notices.length, expected, label + ": forced renewal reaches the user independently of hidden/voice state");
        if (expected) {
            assert.equal(notices[0].tone, "warning");
            assert.equal(notices[0].icon, "vgs-letter-j");
            assert.ok(notices[0].message.length > 0);
        }
    }
}
{
    const service = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    renewalNotices(service);
    for (const [needle, replacement] of [
        ['message.gen !== sessionState.gen || sessionState.conversation.kind === "ended"',
            'sessionState.conversation.kind === "ended"'],
        ['        notice({ title: "Jarvis needs you to repeat that",', '        return; notice({ title: "Jarvis needs you to repeat that",']
    ]) {
        assert.equal(service.split(needle).length, 2, "one renewal notice control target");
        assert.throws(() => renewalNotices(service.replace(needle, replacement)), assert.AssertionError,
            "renewal notice control must falsify delivery or identity");
    }
}
// Service selection consumes host evidence for this generation and focused
// output. Its ordered wire retains loss edges, even if a badge returns before
// the queued callback runs. No widget callback produces this input.
function verifyIndicatorDelivery(service) {
    const found = [...service.matchAll(/^    readonly property string barIndicator: \{\n([\s\S]*?)^    \}/gm)];
    assert.equal(found.length, 1, "one service bar observation");
    const ctx = vm.createContext({ locked: false, lifetime: { kind: "ready" }, cause: "", focusedOutput: "focused",
        sessionState: { gen: 7 }, barPresentations: [] });
    const observe = vm.runInContext("(function() {" + found[0][1] + "})", ctx);
    const frame = { output: "focused", key: "7:listening", dot: "success" };
    for (const [rows, expected] of [
        [[], "gone"], [[frame], "listening"], [[{ ...frame, dot: "" }], "present"],
        [[{ ...frame, dot: "warning" }], "present"], [[{ ...frame, output: "other" }], "gone"],
        [[{ ...frame, key: "6:listening" }], "gone"], [[{ ...frame, key: "7:present" }], "present"]
    ]) {
        ctx.barPresentations = rows;
        assert.equal(observe(), expected);
    }
    ctx.barPresentations = [frame];
    ctx.locked = true;
    assert.equal(observe(), "gone", "screen lock never leaves an indicator grant");
    ctx.locked = false;
    const wires = [];
    Object.assign(ctx, { destroying: false, shell: { manifest: { __revision: "a".repeat(64) } }, indicatorDelivery: { kind: "unknown" },
        indicatorPresented: false, barIndicator: "listening", Protocol: load(path.join(dir, "JarvisProtocol.js")),
        child: { running: true, write: wire => wires.push(JSON.parse(wire)) }, broken: reason => assert.fail(reason) });
    const callback = [...service.matchAll(/^    function sendIndicator\(observation\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(callback.length, 1);
    const deliver = vm.runInContext("(" + callback[0][0] + ")", ctx);
    deliver({ shown: false, bar: "gone" });
    assert.equal(wires.at(-1).bar, "gone", "queued loss survives a returned badge");
    deliver({ shown: false, bar: "listening" });
    assert.equal(wires.at(-1).bar, "listening");
    ctx.barIndicator = "gone";
    deliver({ shown: true, bar: "listening" });
    assert.deepEqual([wires.at(-1).shown, wires.at(-1).bar], [false, "gone"], "queued positive cannot override current loss");
    ctx.barIndicator = "listening";
    ctx.sessionState = { gen: 8 };
    deliver({ shown: false, bar: "listening" });
    assert.equal(wires.at(-1).gen, 8, "unchanged presentation resends for the new generation");
    ctx.sendIndicator = deliver;
    ctx.indicatorObservations = [];
    ctx.root = ctx;
    const scheduled = new Set();
    ctx.Qt = { callLater: fn => scheduled.add(fn) };
    for (const name of ["queueIndicator", "flushIndicators"]) {
        const method = [...service.matchAll(new RegExp("^    function " + name + "\\(\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))];
        assert.equal(method.length, 1, name + ": one existing service owner");
        ctx[name] = vm.runInContext("(" + method[0][0] + ")", ctx);
    }
    ctx.barIndicator = "gone";
    ctx.queueIndicator();
    ctx.barIndicator = "listening";
    ctx.queueIndicator();
    assert.equal(scheduled.size, 1, "the QObject-owned drain is coalesced");
    const beforeDrain = wires.length;
    for (const fn of scheduled) fn();
    scheduled.clear();
    assert.deepEqual(wires.slice(beforeDrain).map(wire => wire.bar), ["gone", "listening"], "coalescing retains the loss-return sequence");
    ctx.destroying = true;
    ctx.queueIndicator();
    deliver({ shown: true, bar: "listening" });
    assert.equal(scheduled.size, 0, "teardown schedules no new callback");
    assert.equal(wires.length, beforeDrain + 2, "teardown writes no new grant");
    ctx.destroying = false;
    const visibility = [...service.matchAll(/^    function setVisibility\(name\) \{\n[\s\S]*?^    \}/gm)];
    assert.equal(visibility.length, 1);
    const order = [];
    Object.assign(ctx, { sendIndicator: value => order.push(["indicator", value.bar]),
        sendIntent: name => order.push(["intent", name]) });
    const choose = vm.runInContext("(" + visibility[0][0] + ")", ctx);
    ctx.barIndicator = "gone";
    assert.equal(choose("hide"), "refused: hide=indicator");
    assert.deepEqual(order, []);
    assert.equal(choose("show"), "ok", "Show is the recovery route without a bar widget");
    assert.deepEqual(order, [["indicator", "gone"], ["intent", "show"]]);
    order.length = 0;
    ctx.barIndicator = "present";
    assert.equal(choose("hide"), "ok");
    assert.deepEqual(order, [["indicator", "present"], ["intent", "hide"]], "fresh host evidence precedes Hide");
}
{
    const service = fs.readFileSync(path.join(dir, "Service.qml"), "utf8");
    verifyIndicatorDelivery(service);
    for (const [label, needle, replacement] of [
        ["loss-overwritten", "indicatorObservations.push({ shown: indicatorPresented, bar: barIndicator });",
            "indicatorObservations = [{ shown: indicatorPresented, bar: barIndicator }];"],
        ["queue-after-release", "if (destroying) return;", "if (false) return;"]
    ]) {
        assert.equal(service.split(needle).length, 2, label + ": one owner control target");
        assert.throws(() => verifyIndicatorDelivery(service.replace(needle, replacement)), assert.AssertionError,
            label + ": the real owner must fail its existing sequence assertion");
    }
}
const frameNeedle = "const drawn = synchronizedHold;";
assert.equal(bubble.split(frameNeedle).length, 2, "one frame identity control match");
assert.throws(() => approvalFrames(bubble.replace(frameNeedle, "const drawn = root.hold;")), assert.AssertionError,
    "delivery from the current hold must fail the earlier-frame assertion");
const placedNeedle = "visible && placed && approvalWhole";
assert.equal(bubble.split(placedNeedle).length, 2, "one placement control match");
assert.throws(() => approvalFrames(bubble.replace(placedNeedle, "visible && approvalWhole")), assert.AssertionError,
    "a frame drawn before the placement must fail the placement assertion");
const wholeNeedle = "\n        && approvalText.height >= approvalText.implicitHeight";
assert.equal(bubble.split(wholeNeedle).length, 2, "one whole-column control match");
assert.throws(() => approvalFrames(bubble.replace(wholeNeedle, "")), assert.AssertionError,
    "a frame that clips the request's column must fail the whole-column assertion");
const requestNeedle = "if (!isCurrent(drawn) && approvalFrames.some(isCurrent) && plateWindow !== null) plateWindow.update();";
assert.equal(bubble.split(requestNeedle).length, 2, "one frame request control match");
assert.throws(() => approvalFrames(bubble.replace(requestNeedle, "")), assert.AssertionError,
    "a swap that asks for no frame must fail the static hidden hold's acknowledgment");
assert.throws(() => approvalFrames(bubble.replace(requestNeedle, "plateWindow.update();")), assert.AssertionError,
    "a frame asked for on every swap must fail the frame request bound");
const discardNeedle = "function onFeedbackDiscarded(serial) { root.approvalDiscarded(serial); }";
assert.equal(bubble.split(discardNeedle).length, 2, "one discard control match");
assert.throws(() => approvalFrames(bubble.replace(discardNeedle, "function onFeedbackDiscarded(serial) { root.approvalShown(serial); }")),
    assert.AssertionError, "a discard read as a presentation must fail the discarded-frame assertion");
const serialNeedle = "const frame = submittedFrames.find(record => record.serial === serial);";
assert.equal(bubble.split(serialNeedle).length, 2, "one serial binding control match");
assert.throws(() => approvalFrames(bubble.replace(serialNeedle, "const frame = submittedFrames.find(record => record.serial >= serial);")),
    assert.AssertionError, "an earlier frame's presented answer read for a later frame must fail the pipelined assertion");
assert.throws(() => approvalFrames(bubble.replace(serialNeedle, "const frame = submittedFrames.find(record => record.serial <= serial);")),
    assert.AssertionError, "a later frame's presented answer read for an earlier frame must fail the superseded assertion");
const unavailableNeedle = "readonly property bool approvalUnavailable: hold !== null && !presentationAvailable";
assert.equal(bubble.split(unavailableNeedle).length, 2, "one unavailable control match");
assert.throws(() => approvalFrames(bubble.replace(unavailableNeedle, "readonly property bool approvalUnavailable: false")),
    assert.AssertionError, "a request that never reads unavailable must fail the unavailable assertion");
console.log(`test-jarvis-widget: ok frame-controls=9 frame-control=detected`);
