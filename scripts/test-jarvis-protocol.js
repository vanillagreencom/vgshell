#!/usr/bin/env node
// Synthetic cases from JarvisProtocol.js, 2026-09-30. No provider wire.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const vm = require("node:vm");
const { load } = require("../bin/lib/qml-library.js");
const { freshSuite } = require("./fixtures/jarvis/prepare.js");
const file = path.join(__dirname, "../shell/plugins/vgs.jarvis/JarvisProtocol.js");
const Protocol = load(file);
const hello = { v: 1, type: "hello", gen: 0, settings: { home: "", sounds: false, holdToTalk: false, microphone: "", speaker: "", brain: "", model: "", effort: "", fallbacks: [], taskTerminal: "auto", voiceProvider: "local", voiceAccount: "", voice: "", clonedVoice: false, dictation: "",
    safetyLevel: "standard", cloudVision: "ask", memoryNotes: "ask",
        skydive: true, skydiveDisplays: "focused",
        privateWindows: "bitwarden, incognito", weeklyOpenaiCap: 25, alwaysAllow: [] }, directories: {
    state: "/private/state", data: "/private/data", runtime: "/private/runtime"
}, revision: "a".repeat(64), locked: false,
keys: { talk: "SUPER+code:44", deny: null, "confirm-always": null, stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y", console: "SUPER+ALT+C", "voice-mute": "SUPER+CTRL+M" } };
const intent = { v: 1, type: "intent", gen: 0, revision: hello.revision, intent: "talk-down" };
const id = "11111111-1111-4111-8111-111111111111";
const confirm = { ...intent, intent: "confirm", id, digest: "a".repeat(64), source: "key" };
const cancel = { ...intent, intent: "cancel", id };
const no = { ...cancel, digest: confirm.digest, source: "button" };
const always = { ...intent, intent: "always", id, digest: "a".repeat(64), always: true };
const allow = { v: 1, type: "allow", gen: 0, revision: hello.revision, grant: "shell.line:exec:/home/user/project", label: "Run commands in /home/user/project" };
const saved = [{ grant: allow.grant, label: allow.label }];
// A forward's saved row also keeps the Yes that saved it, which the Jarvis
// package compares with each standing record (D148).
const forwardConfirmation = { ref: "vgs-audit:2026-10-01T00:00:00.000Z#1:2", at: "2026-10-01T00:00:00.000Z", method: "voice" };
const forwardAllow = { ...allow, grant: "fleet.forward:" + "a".repeat(64), label: "Forward any request to Jarvis main at cachy:/home/u/Jarvis",
    confirmation: forwardConfirmation };
const forwardSaved = { grant: forwardAllow.grant, label: forwardAllow.label, confirmation: forwardConfirmation };
const shown = { v: 1, type: "shown", gen: 0, revision: hello.revision, id };
const indicator = { v: 1, type: "indicator", gen: 0, revision: hello.revision, shown: true, bar: "gone" };
const status = { v: 1, type: "status", gen: 0, revision: hello.revision, daemon: "ready", causes: [], cautions: [] };
const shellStatus = { v: 1, type: "shell-status", gen: 0, revision: hello.revision, availability: { kind: "available" } };
const memory = { v: 1, type: "memory", gen: 0, revision: hello.revision, cause: "memory=sqlite" };
const memoryEntry = { id, target: "facts/new.md", kind: "propose", title: "New memory", labels: ["home", "web"], text: "Remember this.", hash: "b".repeat(64), problem: "" };
const memoryInbox = { v: 1, type: "memory-inbox", gen: 0, revision: hello.revision, entries: [memoryEntry] };
const memoryConfirm = { ...intent, intent: "memory-confirm", id, hash: memoryEntry.hash };
const memoryDiscard = { ...intent, intent: "memory-discard", id, hash: memoryEntry.hash };
const state = { v: 1, type: "state", gen: 0, revision: hello.revision, seq: 1,
    state: JSON.parse(JSON.stringify(Protocol.Session.initial())), phase: "down", brain: "Claude Code Fable" };
const manifest = JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"), "utf8"));
// The hello's settings are the manifest's and `sounds`, which the service
// reads from the manifest's one sound event, `feedback`, but `localTier`:
// the Local voice choice is a download request the service keeps
// (LocalTier.qml), and the daemon loads the tier setup left ready. The
// service also keeps the two Start Jarvis at boot settings
// (SessionStart.qml): the daemon reads no session. The overlay alone reads
// the orb's style and place.
const kept = ["localTier", "startAtBoot", "bootSession", "orbStyle", "orbPlace"];
const skydive = ["skydive", "skydiveDisplays"];
assert.deepEqual(skydive.map(key => manifest.settings[key]), [true, "focused"]);
assert.deepEqual(Object.keys(manifest.schema).filter(key => manifest.schema[key].group === "Skydive"), skydive);
assert.deepEqual(manifest.schema.skydiveDisplays.options.map(option => option.value), ["focused", "all"]);
assert.equal(Protocol.accept(JSON.stringify({ ...hello, settings: { ...hello.settings, skydiveDisplays: "all" } }), "shell").settings.skydiveDisplays, "all");
assert.equal(manifest.status.screenSetup.setting, "skydive");
for (const weeklyOpenaiCap of [0, 25, 10000])
    assert.equal(Protocol.accept(JSON.stringify({ ...hello, settings: { ...hello.settings, weeklyOpenaiCap } }), "shell").settings.weeklyOpenaiCap, weeklyOpenaiCap);
for (const weeklyOpenaiCap of [-1, 10001, "25", null])
    assert.throws(() => Protocol.accept(JSON.stringify({ ...hello, settings: { ...hello.settings, weeklyOpenaiCap } }), "shell"), /protocol=setting-weeklyOpenaiCap$/);
assert.deepEqual(Object.keys(manifest.settings).filter(key => !kept.includes(key)).concat(["sounds", "dictation"]).sort(), Object.keys(hello.settings).sort());
assert.deepEqual([Object.keys(manifest.sounds), manifest.sounds.feedback.own !== undefined], [["feedback"], true]);
assert.deepEqual([manifest.settings.safetyLevel, manifest.schema.safetyLevel.group,
    manifest.schema.safetyLevel.options.map(option => option.value)], ["standard", "Safety", ["cautious", "standard", "trusted"]]);
assert.throws(() => Protocol.accept(JSON.stringify({ ...hello, settings: { ...hello.settings, safetyLevel: "unknown" } }), "shell"),
    /protocol=setting-safetyLevel$/);
// The hello's backup-model item is an item of the manifest's `fallbacks`
// list: the list's item fields and the `name` the core's list type gives
// every item (Pads.listValueError). A field added or dropped on either side, the
// manifest or the hello judge, fails here.
const listEntry = manifest.schema.fallbacks;
const fallbackItem = { name: "1", ...listEntry.defaults };
assert.deepEqual(Object.keys(fallbackItem).sort(), Object.keys(listEntry.items).concat(["name"]).sort(), "the item holds every list field");
const withFallbacks = fallbacks => JSON.stringify({ ...hello, settings: { ...hello.settings, fallbacks } });
assert.equal(JSON.stringify(Protocol.accept(withFallbacks([fallbackItem]), "shell").settings.fallbacks), JSON.stringify([fallbackItem]), "the hello takes the item");
for (const field of Object.keys(fallbackItem)) {
    const without = { ...fallbackItem };
    delete without[field];
    assert.throws(() => Protocol.accept(withFallbacks([without]), "shell"), { message: "jarvis: protocol=setting-fallbacks" }, field + ": an item without it");
}
assert.throws(() => Protocol.accept(withFallbacks([{ ...fallbackItem, effort: "" }]), "shell"), { message: "jarvis: protocol=setting-fallbacks" }, "an item with another field");
assert.deepEqual([manifest.settings.cloudVision, manifest.schema.cloudVision.options.map(option => option.value)], ["ask", ["ask", "allow", "never"]]);
assert.deepEqual([manifest.settings.memoryNotes, manifest.schema.memoryNotes.type, manifest.schema.memoryNotes.group,
    manifest.schema.memoryNotes.options.map(option => option.value)], ["ask", "enum", "Safety", ["ask", "save"]]);
assert.equal(typeof manifest.settings.privateWindows, "string");
assert.equal(manifest.settings.holdToTalk, false);
assert.equal(manifest.schema.holdToTalk.type, "boolean");
assert.equal(Object.hasOwn(manifest.settings, "mode"), false);
assert.equal(Object.hasOwn(manifest.schema, "mode"), false);
assert.deepEqual(manifest.schema.taskTerminal.options.map(option => option.value), ["auto", "tmux", "floating"]);
assert.deepEqual(manifest.tui.task, { script: "tui/task.sh", title: "Jarvis coding task", presentation: "plain", requires: ["python3", "node"] });
assert.deepEqual(manifest.status.tasks.type, "count");
assert.deepEqual(manifest.hyprland.binds.filter(bind => bind.info !== undefined).map(bind => bind.shortcut), ["talk", "voice-mute", "stop", "close", "console"]);
assert.deepEqual(manifest.hyprland.binds.map(({ info, ...bind }) => bind), [
    { shortcut: "talk", key: "SUPER+code:44", hold: true },
    { shortcut: "voice-mute", key: "SUPER+CTRL+M" },
    { shortcut: "stop", key: "SUPER+CTRL+X" },
    { shortcut: "close", key: null },
    { shortcut: "confirm", key: "SUPER+CTRL+Y" },
    { shortcut: "confirm-always", key: "SUPER+CTRL+SHIFT+Y" },
    { shortcut: "deny", key: null },
    { shortcut: "console", key: "SUPER+ALT+C" }
]);
assert.equal(manifest.capabilities.includes("shortcut") && manifest.capabilities.includes("surfaces"), true);
assert.equal(manifest.requirements.find(row => row.command === "pw-cli").optional, true);
const devices = { v: 1, type: "devices", gen: 0, revision: hello.revision,
    microphones: [{ label: "Microphone", value: "fixture.mic" }], speakers: [] };
const echoCancel = { v: 1, type: "echo-cancel", gen: 0, revision: hello.revision,
    state: "active", reason: "" };
const homes = { v: 1, type: "homes", gen: 0, revision: hello.revision,
    homes: [{ id: "h012345abcdef", label: "~/Jarvis", value: "~/Jarvis" }], current: "~/Jarvis" };
const voices = { v: 1, type: "voices", gen: 0, revision: hello.revision, voices: [{ label: "Heart, American English, female", value: "af_heart" }] };
const instructions = { v: 1, type: "instructions", gen: 0, revision: hello.revision, instructions: { kind: "set", overBudget: false } };
const homeDrift = { v: 1, type: "home-drift", gen: 0, revision: hello.revision, home: "~/Jarvis", drift: { kind: "behind" } };
const replies = { v: 1, type: "replies", gen: 0, revision: hello.revision, home: "~/Jarvis", replies: { kind: "read", technical: "off", style: "concise" } };
// The start text's estimate: two home layers of the five, as an empty home
// sends them.
const startText = { v: 1, type: "start-text", gen: 0, revision: hello.revision,
    size: { kind: "read", tokens: 1430, layers: [{ layer: "home/skills", tokens: 20 }, { layer: "home/state", tokens: 60 }] } };
const startLayers = layers => changed(startText, { size: { ...startText.size, layers } });
const level = { v: 1, type: "level", gen: 0, revision: hello.revision, level: { capture: 0.5, playback: 0 } };
const audioFault = { v: 1, type: "audio-fault", gen: 0, revision: hello.revision, reason: "discovery-exit" };
const request = { v: 1, type: "request", gen: 0, revision: hello.revision, id: 1, kind: "compositor.moveWindow", args: ["0xa1", -10, 20] };
const reply = { v: 1, type: "reply", gen: 0, revision: hello.revision, id: 1, kind: "compositor.moveWindow", answer: "ok", data: null };
const entry = { id: "org.example.App", name: "Example", startupClass: "example" };
const listReply = { ...reply, kind: "desktop.list", data: { entries: [entry], complete: true } };
const entryReply = { ...reply, kind: "desktop.launch", data: { ...entry, terminal: false } };
// The local voice's final words, as the service hands back voxtype's text.
const stopReply = { ...reply, kind: "dictation.stop", data: { text: "Open the browser." } };
assert.equal(manifest.capabilities.includes("compositor") && manifest.capabilities.includes("run"), true);
const taskStop = { ...intent, intent: "task-stop", task: "0f7c6a2e-5d1b-4c3a-9e8f-1a2b3c4d5e6f" };
const taskOpen = { ...taskStop, intent: "task-open" };
const taskOpened = { v: 1, type: "task-open", gen: 0, revision: hello.revision, task: taskStop.task, answer: "tmux" };
const taskRow = { id: taskStop.task, goal: "Goal", agent: "fixture", state: "working", failure: null, createdAt: 0, endedAt: null };
const taskList = { v: 1, type: "task-list", gen: 0, revision: hello.revision, rows: [taskRow] };
const auditRow = { time: "2026-09-30T12:00:00.000Z", tool: "files.write", effect: "persistent", decision: "allow", outcome: "failed", refusal: null, cause: null };
const auditFailures = { ...taskList, type: "audit-failures", rows: [auditRow] };
const faultRow = { time: "2026-09-30T12:00:00.000Z", kind: "fault", cause: "brain=harness-ended", status: null, category: "app-stopped", action: "restarted" };
const say = { ...intent, intent: "say", text: "typed message" };
const requirementsScan = { v: 1, type: "requirements-scan", gen: 0, revision: hello.revision, scan: 1 };
const tuiState = { v: 1, type: "tui-state", gen: 0, revision: hello.revision, name: "task", running: true };
const localSetup = { v: 1, type: "local-setup", gen: 0, revision: hello.revision, running: true };
const localReleased = { v: 1, type: "local-setup", gen: 0, revision: hello.revision };
const taskReply = { ...reply, kind: "tui.run", answer: "refused: tui=task reason=busy" };
const taskRequest = { v: 1, type: "request", gen: 0, revision: hello.revision, id: 1, kind: "tui.run",
    args: ["/run/user/1000/vgshell/jarvis/tasks/" + taskStop.task + ".json"] };
const tasks = { v: 1, type: "tasks", gen: 0, revision: hello.revision, count: 2 };
const taskAnswer = { v: 1, type: "task-answer", gen: 0, revision: hello.revision, task: taskStop.task, answer: "stop-incomplete" };
const taskRespond = { ...intent, intent: "task-respond", task: taskStop.task, prompt: id, answer: { v: 1, kind: "allow" } };
const taskResponse = { ...taskAnswer, type: "task-response", prompt: id, answer: "answered" };
const promptRecord = { v: 1, id, task: taskStop.task, kind: "permission", tool: "Bash", text: "Bash {}", at: 1000, deadline: 601000 };
const taskPrompts = { ...tasks, type: "task-prompts", prompts: [promptRecord] };
delete taskPrompts.count;
const transcript = { v: 1, type: "transcript", gen: 0, revision: hello.revision, role: "user", text: " the time?", stage: "partial", rev: 1,
    source: "conversation", origin: null };
const display = { v: 1, type: "display", gen: 0, revision: hello.revision, op: 1, first: 0, text: "One. Two." };
const forwardAnswer = { v: 1, type: "forward-answer", gen: 1, revision: hello.revision, key: "forward-" + "a".repeat(64), text: "first\nsecond", more: false };
const forwardNotice = { v: 1, type: "forward-notice", gen: 1, revision: hello.revision, key: forwardAnswer.key, delivery: "delivered" };
const changed = (message, extra) => JSON.stringify({ ...message, ...extra });
for (const press of [cancel, no, { ...no, source: "key" }, { ...confirm, source: "button" }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(press), "shell")), JSON.stringify(press));
for (const delivery of ["delivered", "failed", "shown"])
    assert.equal(Protocol.accept(changed(forwardNotice, { delivery }), "shell").delivery, delivery);
assert.equal(Protocol.accept(changed(forwardAnswer, { screen_only: true }), "daemon").screen_only, true);
for (const screen_only of [false, null, "true", 1])
    assert.throws(() => Protocol.accept(changed(forwardAnswer, { screen_only }), "daemon"), /forward-answer/);

const inputReply = { ...reply, kind: "input.observe", data: { ok: true, target: { kind: "application", id: "fixture", window: "0xa1" }, cursor: { x: 1, y: 2 } } };
const keysReply = { ...reply, kind: "input.keys", data: { ok: true, keys: [{ modifiers: ["SUPER"], keycode: 38, keysym: "a", codepoint: 97 }], translation: [{ modifiers: ["SUPER"], keycode: 38, keysym: "a", codepoint: 97 }], effective: [] } };
const inputReady = { ...status, type: "input-ready", commands: ["wtype", "wlrctl"] };
delete inputReady.daemon;
delete inputReady.causes;
delete inputReady.cautions;
const fallback = { v: 1, type: "model-fallback", gen: 0, revision: hello.revision, saved: "claude-opus-5.5", used: "claude-fable-5-1" };
for (const used of ["", fallback.used]) assert.equal(JSON.stringify(Protocol.accept(changed(fallback, { used }), "daemon")), JSON.stringify({ ...fallback, used }));
// The daemon's reading of the role and the main Jarvis, each shape the Now
// line and the Jarvis main row draw.
const mainReach = { v: 1, type: "main-reach", gen: 0, revision: hello.revision, home: "/fixture/Jarvis", reach: { kind: "satellite", host: "cachy", reachable: null, cause: "", checkedAt: null } };
for (const reach of [{ kind: "main" }, mainReach.reach, { kind: "satellite", host: "cachy", reachable: false, cause: "main-unreachable", checkedAt: "2026-11-26T09:41:00Z" },
    { kind: "satellite", host: "not a host", reachable: null, cause: "setting-invalid", checkedAt: null },
    ...["package-old", "forward-confirm-invalid"].map(cause => ({ kind: "satellite", host: "cachy", reachable: true, cause, checkedAt: null })),
    ...["no-home", "package", "not-set-up", "home-link", "home-kind", "home-unreadable", "package-old", "package-unread"].map(cause => ({ kind: "unavailable", host: "", cause }))])
    assert.equal(JSON.stringify(Protocol.accept(changed(mainReach, { reach }), "daemon").reach), JSON.stringify(reach));
const callNotice = { v: 1, type: "call-notice", gen: 0, revision: hello.revision, reason: "unbroken" };
assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(callNotice), "daemon")), JSON.stringify(callNotice));
const continued = { ...callNotice, reason: "continued" };
assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(continued), "daemon")), JSON.stringify(continued));
const cases = [
    ["call-notice-direction", JSON.stringify(callNotice), "shell", "direction-call-notice"],
    ["call-notice-reason", changed(callNotice, { reason: "other" }), "daemon", "call-notice"],
    ["main-reach-direction", JSON.stringify(mainReach), "shell", "direction-main-reach"],
    ["main-reach-home-missing", changed(mainReach, { home: undefined }), "daemon", "shape-main-reach"],
    ["main-reach-home", changed(mainReach, { home: "~/Jarvis\n" }), "daemon", "main-reach-home"],
    ["main-reach-kind", changed(mainReach, { reach: { kind: "other" } }), "daemon", "main-reach"],
    ["main-reach-host", changed(mainReach, { reach: { ...mainReach.reach, host: "a\nb" } }), "daemon", "main-reach"],
    ["main-reach-unavailable-host", changed(mainReach, { reach: { kind: "unavailable", cause: "package" } }), "daemon", "main-reach"],
    ["main-reach-cause", changed(mainReach, { reach: { kind: "unavailable", host: "cachy", cause: "other" } }), "daemon", "main-reach"],
    ["main-reach-retired-cause", changed(mainReach, { reach: { kind: "unavailable", host: "cachy", cause: "setting-unhanded" } }), "daemon", "main-reach"],
    ["main-reach-checked-at", changed(mainReach, { reach: { ...mainReach.reach, checkedAt: "yesterday" } }), "daemon", "main-reach"],
    ["main-reach-checked-at-missing", changed(mainReach, { reach: { kind: "satellite", host: "cachy", reachable: null, cause: "" } }), "daemon", "main-reach"],
    ["main-host-retired-setting", changed(hello, { settings: { ...hello.settings, mainHost: "" } }), "shell", "shape-settings"],
    ["model-fallback-direction", JSON.stringify(fallback), "shell", "direction-model-fallback"],
    ...[{ saved: "" }, { used: null }, { saved: 1 }].map(fields =>
        ["model-fallback-shape", changed(fallback, fields), "daemon", "model-fallback"]),
    ["task-list-direction", JSON.stringify(taskList), "shell", "direction-task-list"],
    ["task-list-count", changed(taskList, { rows: Array(17).fill(taskRow) }), "daemon", "task-list"],
    ["task-list-goal", changed(taskList, { rows: [{ ...taskRow, goal: "g".repeat(201) }] }), "daemon", "task-row"],
    ["task-list-agent", changed(taskList, { rows: [{ ...taskRow, agent: "a".repeat(129) }] }), "daemon", "task-row"],
    ["task-list-state", changed(taskList, { rows: [{ ...taskRow, state: "complete" }] }), "daemon", "task-row"],
    ["task-list-failure", changed(taskList, { rows: [{ ...taskRow, failure: "f".repeat(129) }] }), "daemon", "task-row"],
    ["task-list-zero", changed(taskList, { rows: [{ ...taskRow, failure: 0 }] }), "daemon", "task-row"],
    ["task-list-created", changed(taskList, { rows: [{ ...taskRow, createdAt: -1 }] }), "daemon", "task-row"],
    ["task-list-ended", changed(taskList, { rows: [{ ...taskRow, endedAt: -1 }] }), "daemon", "task-row"],
    ["audit-direction", JSON.stringify(auditFailures), "shell", "direction-audit-failures"],
    ["audit-count", changed(auditFailures, { rows: Array(21).fill(auditRow) }), "daemon", "audit-failures"],
    ["audit-args", changed(auditFailures, { rows: [{ ...auditRow, args: {} }] }), "daemon", "shape-audit-row"],
    ["audit-time", changed(auditFailures, { rows: [{ ...auditRow, time: auditRow.time + "x" }] }), "daemon", "audit-row"],
    ["audit-tool", changed(auditFailures, { rows: [{ ...auditRow, tool: "t".repeat(129) }] }), "daemon", "audit-row"],
    ["audit-effect", changed(auditFailures, { rows: [{ ...auditRow, effect: "other" }] }), "daemon", "audit-row"],
    ["audit-decision", changed(auditFailures, { rows: [{ ...auditRow, decision: "other" }] }), "daemon", "audit-row"],
    ["audit-outcome", changed(auditFailures, { rows: [{ ...auditRow, decision: "refuse", outcome: "other" }] }), "daemon", "audit-row"],
    ["audit-completed", changed(auditFailures, { rows: [{ ...auditRow, outcome: "completed" }] }), "daemon", "audit-row"],
    ["audit-refusal", changed(auditFailures, { rows: [{ ...auditRow, refusal: "other" }] }), "daemon", "audit-row"],
    ["audit-cause", changed(auditFailures, { rows: [{ ...auditRow, cause: "live=unheard" }] }), "daemon", "audit-row"],
    ["audit-key-cause", changed(auditFailures, { rows: [{ ...auditRow, cause: "live=key-refused" }] }), "daemon", "audit-row"],
    ["audit-fault-text", changed(auditFailures, { rows: [{ ...faultRow, cause: "brain=harness-model-refused model=fable" }] }), "daemon", "audit-fault"],
    ["audit-fault-prefix", changed(auditFailures, { rows: [{ ...faultRow, cause: "jarvis-keys: secret-tool=locked" }] }), "daemon", "audit-fault"],
    ["audit-fault-status", changed(auditFailures, { rows: [{ ...faultRow, status: 0 }] }), "daemon", "audit-fault"],
    ["audit-fault-category", changed(auditFailures, { rows: [{ ...faultRow, category: "transient" }] }), "daemon", "audit-fault"],
    ["audit-fault-action", changed(auditFailures, { rows: [{ ...faultRow, action: "retried" }] }), "daemon", "audit-fault"],
    ["audit-fault-gen", changed(auditFailures, { rows: [{ ...faultRow, gen: 1 }] }), "daemon", "shape-audit-fault"],
    ["task-open-id", changed(taskOpen, { task: "a".repeat(65) }), "shell", "task-id"],
    ["task-open-direction", JSON.stringify(taskOpened), "shell", "direction-task-open"],
    ["task-open-answer-id", changed(taskOpened, { task: "a".repeat(65) }), "daemon", "open-task-id"],
    ["task-open-answer", changed(taskOpened, { answer: "a".repeat(41) }), "daemon", "task-open"],
    ["task-respond-direction", JSON.stringify(taskRespond), "daemon", "direction-intent"],
    ["task-respond-id", changed(taskRespond, { prompt: "bad" }), "shell", "task-prompt-id"],
    ["task-respond-shape", changed(taskRespond, { answer: { v: 1, kind: "allow", extra: true } }), "shell", "shape-task-response"],
    ["task-respond-kind", changed(taskRespond, { answer: { v: 1, kind: "finish" } }), "shell", "task-response"],
    ["task-respond-empty", changed(taskRespond, { answer: { v: 1, kind: "reply", text: " " } }), "shell", "task-response"],
    ["task-response-direction", JSON.stringify(taskResponse), "shell", "direction-task-response"],
    ["task-prompts-direction", JSON.stringify(taskPrompts), "shell", "direction-task-prompts"],
    ["task-prompts-shape", changed(taskPrompts, { prompts: [{ ...promptRecord, extra: 1 }] }), "daemon", "shape-task-prompt"],
    ["task-prompts-kind", changed(taskPrompts, { prompts: [{ ...promptRecord, kind: "finished", tool: null }] }), "daemon", "task-prompt"],
    ["display-direction", JSON.stringify(display), "shell", "direction-display"],
    ["display-first", changed(display, { first: -1 }), "daemon", "display-first"],
    ["display-op", changed(display, { op: 0 }), "daemon", "display-op"],
    ["display-control", changed(display, { text: "a\nb" }), "daemon", "display-text"],
    ["display-long", changed(display, { text: "a".repeat(4097) }), "daemon", "display-text"],
    ["transcript-direction", JSON.stringify(transcript), "shell", "direction-transcript"],
    ["transcript-source", changed(transcript, { source: "unchecked" }), "daemon", "transcript-source"],
    ["transcript-origin", changed(transcript, { origin: 0 }), "daemon", "transcript-origin"],
    ["forward-notice-direction", JSON.stringify(forwardNotice), "daemon", "direction-forward-notice"],
    ["forward-notice-key", changed(forwardNotice, { key: "other" }), "shell", "forward-notice"],
    ["forward-notice-no-delivery", changed(forwardNotice, { delivery: undefined }), "shell", "shape-forward-notice"],
    ["forward-notice-unknown-delivery", changed(forwardNotice, { delivery: "accepted" }), "shell", "forward-notice"],
    ["forward-answer-key", changed(forwardAnswer, { key: "other" }), "daemon", "forward-answer"],
    ["forward-answer-long", changed(forwardAnswer, { text: "a".repeat(32769) }), "daemon", "forward-answer"],
    ["transcript-shape", changed(transcript, { partial: true }), "daemon", "shape-transcript"],
    ["transcript-role", changed(transcript, { role: "system" }), "daemon", "transcript-role"],
    ["transcript-stage", changed(transcript, { stage: "done" }), "daemon", "transcript-stage"],
    ["transcript-empty", changed(transcript, { text: "" }), "daemon", "transcript-text"],
    ["transcript-empty-final-without-origin", changed(transcript, { stage: "final", text: "" }), "daemon", "transcript-text"],
    ["assistant-empty-partial", changed(transcript, { role: "assistant", origin: "3:reply-5", text: "" }), "daemon", "transcript-text"],
    ["transcript-invalid-origin", changed(transcript, { origin: "" }), "daemon", "transcript-origin"],
    ["transcript-long", changed(transcript, { text: "a".repeat(4097) }), "daemon", "transcript-text"],
    ["transcript-control", changed(transcript, { text: "a\nb" }), "daemon", "transcript-text"],
    ["transcript-rev", changed(transcript, { rev: 0 }), "daemon", "transcript-rev"],
    ["indicator-direction", JSON.stringify(indicator), "daemon", "direction-indicator"],
    ["indicator-shape", changed(indicator, { extra: true }), "shell", "shape-indicator"],
    ["indicator-shown", changed(indicator, { shown: 1 }), "shell", "indicator"],
    ["indicator-bar", changed(indicator, { bar: true }), "shell", "bar-indicator"],
    ["indicator-bar-proxy", changed(indicator, { bar: "configured" }), "shell", "bar-indicator"],
    ["indicator-bar-missing", JSON.stringify({ v: 1, type: "indicator", gen: 0, revision: hello.revision, shown: true }), "shell", "shape-indicator"],
    ["input-point", changed(request, { kind: "input.observe", args: [1] }), "daemon", "request-args"],
    ["input-point-selector", changed(request, { kind: "input.observe", args: ["pointer"] }), "daemon", "request-args"],
    ["input-text-missing-name", changed(request, { kind: "input.observe", args: ["text"] }), "daemon", "request-args"],
    ["input-text-bad-name", changed(request, { kind: "input.observe", args: ["text", 1] }), "daemon", "request-args"],
    ["input-point-selector-with-coordinate", changed(request, { kind: "input.observe", args: ["cursor", 1] }), "daemon", "request-args"],
    ["input-target", changed(inputReply, { data: { ...inputReply.data, target: { kind: "unknown", id: "fixture" } } }), "shell", "input-reply"],
    ["input-key", changed(keysReply, { data: { ...keysReply.data, keys: [{ modifiers: ["SUPER"], keycode: 0, keysym: "a", codepoint: 97 }] } }), "shell", "input-reply"],
    ...[null, -1, 0.5, 0x110000, 0xd800, 0xdfff].map(codepoint =>
        ["input-codepoint-" + codepoint, changed(keysReply, { data: { ...keysReply.data,
            keys: [{ ...keysReply.data.keys[0], codepoint }] } }), "shell", "input-reply"]),
    ["input-ready-direction", JSON.stringify(inputReady), "shell", "direction-input-ready"],
    ["input-ready-command", changed(inputReady, { commands: ["sudo"] }), "daemon", "input-commands"],
    ["requirements-direction", JSON.stringify(requirementsScan), "daemon", "direction-requirements-scan"],
    ["requirements-shape", changed(requirementsScan, { extra: true }), "shell", "shape-requirements-scan"],
    ["requirements-scan", changed(requirementsScan, { scan: -1 }), "shell", "requirements-scan"],
    ["requirements-fraction", changed(requirementsScan, { scan: 0.5 }), "shell", "requirements-scan"],
    ["requirements-overflow", changed(requirementsScan, { scan: Number.MAX_SAFE_INTEGER + 1 }), "shell", "requirements-scan"],
    ["shell-status-direction", JSON.stringify(shellStatus), "shell", "direction-shell-status"],
    ["shell-status-shape", changed(shellStatus, { extra: true }), "daemon", "shape-shell-status"],
    ["shell-availability", changed(shellStatus, { availability: { kind: "ready" } }), "daemon", "shell-availability"],
    ["shell-availability-shape", changed(shellStatus, { availability: { kind: "available", reason: "extra" } }), "daemon", "shape-shell-availability"],
    ["shell-reason", changed(shellStatus, { availability: { kind: "unavailable", reason: "" } }), "daemon", "shell-reason"],
    ["memory-direction", JSON.stringify(memory), "shell", "direction-memory"],
    ["memory-shape", changed(memory, { extra: true }), "daemon", "shape-memory"],
    ["memory-cause", changed(memory, { cause: "sqlite" }), "daemon", "memory-cause"],
    ["memory-inbox-direction", JSON.stringify(memoryInbox), "shell", "direction-memory-inbox"],
    ["memory-inbox-shape", changed(memoryInbox, { extra: true }), "daemon", "shape-memory-inbox"],
    ["memory-inbox-list", changed(memoryInbox, { entries: {} }), "daemon", "memory-inbox"],
    ["memory-inbox-bound", changed(memoryInbox, { entries: Array(65).fill(memoryEntry) }), "daemon", "memory-inbox"],
    ["memory-entry-shape", changed(memoryInbox, { entries: [{ ...memoryEntry, extra: true }] }), "daemon", "shape-memory-entry"],
    ["memory-entry-id", changed(memoryInbox, { entries: [{ ...memoryEntry, id: "bad" }] }), "daemon", "memory-entry"],
    ["memory-entry-target", changed(memoryInbox, { entries: [{ ...memoryEntry, target: "inbox/pending.md" }] }), "daemon", "memory-entry"],
    ["memory-entry-kind", changed(memoryInbox, { entries: [{ ...memoryEntry, kind: "edit" }] }), "daemon", "memory-entry"],
    ["memory-entry-labels", changed(memoryInbox, { entries: [{ ...memoryEntry, labels: ["home", "home"] }] }), "daemon", "memory-entry"],
    ["memory-entry-text", changed(memoryInbox, { entries: [{ ...memoryEntry, text: "x".repeat(16 * 1024 + 1) }] }), "daemon", "memory-entry"],
    ["memory-entry-hash", changed(memoryInbox, { entries: [{ ...memoryEntry, hash: "B".repeat(64) }] }), "daemon", "memory-entry"],
    ["memory-entry-problem", changed(memoryInbox, { entries: [{ ...memoryEntry, problem: "other" }] }), "daemon", "memory-entry"],
    ["memory-inbox-byte-bound", changed(memoryInbox, { entries: Array(9).fill({ ...memoryEntry, text: "x".repeat(16 * 1024) }) }), "daemon", "memory-inbox"],
    ["audio-fault-direction", JSON.stringify(audioFault), "shell", "direction-audio-fault"],
    ["audio-fault", changed(audioFault, { reason: "" }), "daemon", "audio-fault"],
    ["device-setting", changed(hello, { settings: { ...hello.settings, microphone: 1 } }), "shell", "setting-microphone"],
    ["skydive-setting", changed(hello, { settings: { ...hello.settings, skydive: "on" } }), "shell", "setting-skydive"],
    ["skydive-displays", changed(hello, { settings: { ...hello.settings, skydiveDisplays: "other" } }), "shell", "setting-skydiveDisplays"],
    ["devices-direction", JSON.stringify(devices), "shell", "direction-devices"],
    ["echo-direction", JSON.stringify(echoCancel), "shell", "direction-echo-cancel"],
    ["echo-refresh-retired", changed(intent, { type: "echo-cancel-refresh", intent: undefined }), "shell", "type"],
    ["echo-state", changed(echoCancel, { state: "installed" }), "daemon", "echo-cancel"],
    ["echo-active-path", changed(echoCancel, { path: "/private/config" }), "daemon", "shape-echo-cancel"],
    ["echo-active-reason", changed(echoCancel, { reason: "module-missing" }), "daemon", "echo-cancel"],
    ["echo-pending-reason", changed(echoCancel, { state: "pending" }), "daemon", "echo-cancel"],
    ["echo-idle-reason", changed(echoCancel, { state: "idle", reason: "connecting" }), "daemon", "echo-cancel"],
    ["echo-unavailable-reason", changed(echoCancel, { state: "unavailable", reason: "unknown" }), "daemon", "echo-cancel"],
    ["echo-extra", changed(echoCancel, { ready: true }), "daemon", "shape-echo-cancel"],
    ["choices", changed(devices, { microphones: {} }), "daemon", "choices"],
    ["choice", changed(devices, { microphones: [{ label: "Microphone", value: "" }] }), "daemon", "choice"],
    ["choice-duplicate", changed(devices, { microphones: devices.microphones.concat(devices.microphones) }), "daemon", "choice-duplicate"],
    ["homes-direction", JSON.stringify(homes), "shell", "direction-homes"],
    ["homes-current", changed(homes, { current: 7 }), "daemon", "home-current"],
    ["voice-setting", changed(hello, { settings: { ...hello.settings, voice: "af_heart\n" } }), "shell", "setting-voice"],
    ["voices-direction", JSON.stringify(voices), "shell", "direction-voices"],
    ["voices-bound", changed(voices, { voices: Array.from({ length: 65 }, (_, n) => ({ label: "V" + n, value: "v" + n })) }), "daemon", "voices"],
    ["voices-label", changed(voices, { voices: [{ label: "", value: "af_heart" }] }), "daemon", "voice"],
    ["voices-duplicate", changed(voices, { voices: voices.voices.concat(voices.voices) }), "daemon", "voice-duplicate"],
    ["instructions-direction", JSON.stringify(instructions), "shell", "direction-instructions"],
    ["instructions-kind", changed(instructions, { instructions: { kind: "granted" } }), "daemon", "instructions-kind"],
    // An AGENTS.md of any size shows: no kind says it is too long.
    ["instructions-too-large", changed(instructions, { instructions: { kind: "too-large" } }), "daemon", "instructions-kind"],
    ["instructions-lines", changed(instructions, { instructions: { kind: "set", overBudget: false, lines: ["Fixture text."] } }), "daemon", "shape-instructions"],
    ["instructions-budget", changed(instructions, { instructions: { kind: "set", overBudget: "yes" } }), "daemon", "instructions-budget"],
    ["voice-separator", changed(voices, { voices: [{ label: "Calm.\u2028Brief.", value: "fixture" }] }), "daemon", "voice"],
    ["voice-c1", changed(voices, { voices: [{ label: "Calm.\u0085", value: "fixture" }] }), "daemon", "voice"],
    // The package drift reading of one home, by kind alone.
    ["home-drift-direction", JSON.stringify(homeDrift), "shell", "direction-home-drift"],
    ["home-drift-kind", changed(homeDrift, { drift: { kind: "jarvis-behind" } }), "daemon", "home-drift-kind"],
    ["home-drift-package", changed(homeDrift, { drift: { kind: "behind", package: "jarvis" } }), "daemon", "shape-home-drift"],
    ["home-drift-home", changed(homeDrift, { home: "~/Jarvis\n" }), "daemon", "home-drift-home"],
    // The home's reply choices as the package reads them, one value of
    // each set or a reading with no value.
    ["replies-direction", JSON.stringify(replies), "shell", "direction-replies"],
    ["replies-home", changed(replies, { home: "/home/user/Jarvis" }), "daemon", "replies-home"],
    ["replies-technical", changed(replies, { replies: { kind: "read", technical: "engineer", style: "concise" } }), "daemon", "replies"],
    ["replies-style", changed(replies, { replies: { kind: "read", technical: "off", style: "Fun" } }), "daemon", "replies"],
    ["replies-missing-style", changed(replies, { replies: { kind: "read", technical: "off" } }), "daemon", "replies"],
    ["replies-unread-values", changed(replies, { replies: { kind: "unread", technical: "off", style: "concise" } }), "daemon", "replies"],
    ["replies-kind", changed(replies, { replies: { kind: "failed" } }), "daemon", "replies"],
    ["replies-field", changed(replies, { cause: "exit=1" }), "daemon", "shape-replies"],
    ["home-drift-intent-field", changed(intent, { intent: "home-drift", home: "~/Jarvis" }), "shell", "shape-intent"],
    ["start-text-direction", JSON.stringify(startText), "shell", "direction-start-text"],
    ["start-text-shape", changed(startText, { bytes: 5720 }), "daemon", "shape-start-text"],
    ["start-text-size-shape", changed(startText, { size: { ...startText.size, bytes: 5720 } }), "daemon", "shape-start-text"],
    ["start-text-unreadable-shape", changed(startText, { size: { kind: "unreadable", tokens: 0 } }), "daemon", "shape-start-text"],
    ["start-text-kind", changed(startText, { size: { kind: "none" } }), "daemon", "start-text-kind"],
    ["start-text-size", changed(startText, { size: null }), "daemon", "start-text"],
    ["start-text-total", changed(startText, { size: { ...startText.size, tokens: -10 } }), "daemon", "start-text-tokens"],
    ["start-text-fraction", changed(startText, { size: { ...startText.size, tokens: 1.5 } }), "daemon", "start-text-tokens"],
    ["start-text-layers", changed(startText, { size: { ...startText.size, layers: {} } }), "daemon", "start-text-tokens"],
    ["start-text-layer-name", startLayers([{ layer: "home/other", tokens: 20 }]), "daemon", "start-text-tokens"],
    ["start-text-layer-order", startLayers([{ layer: "home/state", tokens: 60 }, { layer: "home/skills", tokens: 20 }]), "daemon", "start-text-tokens"],
    ["start-text-layer-twice", startLayers([{ layer: "home/state", tokens: 60 }, { layer: "home/state", tokens: 60 }]), "daemon", "start-text-tokens"],
    ["start-text-layer-tokens", startLayers([{ layer: "home/state", tokens: -1 }]), "daemon", "start-text-tokens"],
    ["start-text-layer-shape", startLayers([{ layer: "home/state", tokens: 60, bytes: 240 }]), "daemon", "start-text-tokens"],
    ["voices-separator", changed(voices, { voices: [{ label: "Heart\u2029", value: "af_heart" }] }), "daemon", "voice"],
    ["homes-current-path", changed(homes, { current: "/user/One" }), "daemon", "home-current"],
    ["homes-id", changed(homes, { homes: [{ ...homes.homes[0], id: "../../outside" }] }), "daemon", "home-id"],
    ["homes-id-duplicate", changed(homes, { homes: [homes.homes[0], { ...homes.homes[0], value: "~/Other" }] }), "daemon", "home-id-duplicate"],
    ["homes-bound", changed(homes, { homes: Array(11).fill(homes.homes[0]) }), "daemon", "home-choices"],
    ["homes-duplicate", changed(homes, { homes: homes.homes.concat(homes.homes) }), "daemon", "home-duplicate"],
    ["level-direction", JSON.stringify(level), "shell", "direction-level"],
    ["level-bound", changed(level, { level: { capture: 1.01, playback: 0 } }), "daemon", "level"],
    ["playback-level-bound", changed(level, { level: { capture: 0, playback: -0.01 } }), "daemon", "level"],
    ["json", "{", "shell", "json"],
    ["object", "[]", "shell", "object"],
    ["version", changed(hello, { v: 2 }), "shell", "version"],
    ["generation", changed(hello, { gen: -1 }), "shell", "generation"],
    ["generation-fraction", changed(hello, { gen: 0.5 }), "shell", "generation"],
    ["generation-overflow", changed(hello, { gen: 9007199254740992 }), "shell", "generation"],
    ["direction", JSON.stringify(hello), "other", "direction"],
    ["hello-direction", JSON.stringify(hello), "daemon", "direction-hello"],
    ["status-direction", JSON.stringify(status), "shell", "direction-status"],
    ["type", changed(hello, { type: "unknown" }), "shell", "type"],
    ["hello-shape", changed(hello, { surprise: true }), "shell", "shape-hello"],
    ["status-shape", changed(status, { surprise: true }), "daemon", "shape-status"],
    ["settings", changed(hello, { settings: {} }), "shell", "shape-settings"],
    ...[false, true].map(echoCancel => ["echo-setting-" + echoCancel,
        changed(hello, { settings: { ...hello.settings, echoCancel } }), "shell", "shape-settings"]),
    ...[null, "true", 0].map(holdToTalk =>
        ["hold-to-talk-" + holdToTalk, changed(hello, { settings: { ...hello.settings, holdToTalk } }), "shell", "setting-holdToTalk"]),
    ...["hold", "toggle", "always"].map(mode =>
        ["retired-mode-" + mode, changed(hello, { settings: { ...hello.settings, mode } }), "shell", "shape-settings"]),
    ["retired-mute-key", changed(hello, { keys: { ...hello.keys, mute: null } }), "shell", "shape-keys"],
    ...["mute", "unmute", "mute-toggle", "wake"].map(name =>
        ["retired-intent-" + name, changed(intent, { intent: name }), "shell", "intent"]),
    ...["input-silent", "unheard"].map(cause =>
        ["retired-audit-cause-" + cause, changed(auditFailures, { rows: [{ ...auditRow, cause }] }), "daemon", "audit-row"]),
    ["extra-setting", changed(hello, { settings: { ...hello.settings, extra: "" } }), "shell", "shape-settings"],
    ["missing-brain", changed(hello, { settings: { ...hello.settings, brain: undefined } }), "shell", "shape-settings"],
    ["brain-setting", changed(hello, { settings: { ...hello.settings, brain: 1 } }), "shell", "setting-brain"],
    ["keys", changed(hello, { keys: { talk: "SUPER+A" } }), "shell", "shape-keys"],
    ["key-type", changed(hello, { keys: { ...hello.keys, talk: false } }), "shell", "key-talk"],
    ["key-empty", changed(hello, { keys: { ...hello.keys, talk: "" } }), "shell", "key-talk"],
    ["intent-direction", JSON.stringify(intent), "daemon", "direction-intent"],
    ["intent-shape", changed(intent, { extra: true }), "shell", "shape-intent"],
    ["voice-mute-shape", changed(intent, { intent: "voice-mute", muted: true }), "shell", "shape-intent"],
    ["intent-name", changed(intent, { intent: "approve" }), "shell", "intent"],
    ["main-host-retired-intent", changed(intent, { intent: "main-host", chosen: "mainHost" }), "shell", "shape-intent"],
    ["preview-without-voice", changed(intent, { intent: "preview" }), "shell", "shape-preview"],
    ["preview-empty-voice", changed(intent, { intent: "preview", voice: "" }), "shell", "preview-voice"],
    ["say-shape", changed(say, { extra: true }), "shell", "shape-say"],
    ["say-empty", changed(say, { text: "" }), "shell", "say-text"],
    ["say-blank", changed(say, { text: "   " }), "shell", "say-text"],
    ["say-long", changed(say, { text: "a".repeat(4097) }), "shell", "say-text"],
    ["say-control", changed(say, { text: "a\u0000b" }), "shell", "say-text"],
    ["say-carriage-return", changed(say, { text: "a\rb" }), "shell", "say-text"],
    ["confirm-shape", changed(confirm, { extra: true }), "shell", "shape-confirm"],
    ["confirm-id", changed(confirm, { id: "made-up" }), "shell", "approval-id"],
    ["confirm-digest", changed(confirm, { digest: "A".repeat(64) }), "shell", "approval-digest"],
    ["confirm-voice", changed(confirm, { source: "voice" }), "shell", "approval-source"],
    ["confirm-model", changed(confirm, { source: "model" }), "shell", "approval-source"],
    ["always-flag", changed(always, { always: "yes" }), "shell", "always"],
    ["always-id", changed(always, { id: "made-up" }), "shell", "approval-id"],
    ["always-source", changed(always, { source: "key" }), "shell", "shape-always"],
    ["allow-shell", changed(allow, {}), "shell", "direction-allow"],
    ["allow-label-long", changed(allow, { label: "a".repeat(61) }), "daemon", "allow"],
    ["allow-grant-control", changed(allow, { grant: "a\nb" }), "daemon", "allow"],
    ["allow-label-separator", changed(allow, { label: "a\u2028b" }), "daemon", "allow"],
    ["allow-grant-c1", changed(allow, { grant: "a\u0085b" }), "daemon", "allow"],
    ["allow-confirmation-unforwarded", changed(allow, { confirmation: forwardConfirmation }), "daemon", "allow"],
    ["allow-forward-unconfirmed", changed(forwardAllow, { confirmation: undefined }), "daemon", "allow"],
    ["allow-forward-method", changed(forwardAllow, { confirmation: { ...forwardConfirmation, method: "words" } }), "daemon", "allow"],
    ["allow-forward-caller", changed(forwardAllow, { confirmation: { ...forwardConfirmation, caller: "unproved" } }), "daemon", "allow"],
    ["allow-forward-ref", changed(forwardAllow, { confirmation: { ...forwardConfirmation, ref: "transcript:1" } }), "daemon", "allow"],
    ["allow-forward-at", changed(forwardAllow, { confirmation: { ...forwardConfirmation, at: "2026-10-01T00:00:00+00:00" } }), "daemon", "allow"],
    ["always-allow-forward-unconfirmed", changed(hello, { settings: { ...hello.settings, alwaysAllow: [{ grant: forwardSaved.grant, label: forwardSaved.label }] } }), "shell", "setting-alwaysAllow"],
    ["always-allow-item", changed(hello, { settings: { ...hello.settings, alwaysAllow: [{ grant: "a" }] } }), "shell", "setting-alwaysAllow"],
    ["always-allow-repeat", changed(hello, { settings: { ...hello.settings, alwaysAllow: saved.concat(saved) } }), "shell", "setting-alwaysAllow"],
    ["cancel-shape", changed(cancel, { digest: confirm.digest }), "shell", "shape-cancel"],
    ["cancel-no-digest", changed(no, { digest: undefined }), "shell", "shape-cancel"],
    ["cancel-wrong-digest", changed(no, { digest: "bad" }), "shell", "approval-digest"],
    ["cancel-model", changed(no, { source: "model" }), "shell", "approval-source"],
    ["cancel-voice", changed(no, { source: "voice" }), "shell", "approval-source"],
    ["memory-confirm-shape", changed(memoryConfirm, { extra: true }), "shell", "shape-memory-intent"],
    ["memory-confirm-id", changed(memoryConfirm, { id: "bad" }), "shell", "memory-intent"],
    ["memory-confirm-hash", changed(memoryConfirm, { hash: "B".repeat(64) }), "shell", "memory-intent"],
    ["shown-direction", JSON.stringify(shown), "daemon", "direction-shown"],
    ["shown-shape", changed(shown, { source: "button" }), "shell", "shape-shown"],
    ["shown-id", changed(shown, { id: "" }), "shell", "approval-id"],
    ["directories-shape", changed(hello, { directories: {} }), "shell", "shape-directories"],
    ["directory", changed(hello, { directories: { ...hello.directories, data: "relative" } }), "shell", "directory-data"],
    ["directory-control", changed(hello, { directories: { ...hello.directories, data: "/path\n" } }), "shell", "directory-data"],
    ["lock", changed(hello, { locked: null }), "shell", "lock"],
    ["revision", changed(hello, { revision: "" }), "shell", "revision"],
    ["daemon", changed(status, { daemon: "listening" }), "daemon", "daemon"],
    // ChainedEngine select: one keyed cause per failing step, speech first.
    ["status-causes-missing", changed(status, { causes: undefined }), "daemon", "shape-status"],
    ["status-causes-list", changed(status, { causes: {} }), "daemon", "causes"],
    ["status-causes-order", changed(status, { causes: ["brain=unselected", "speech=local-not-set-up"] }), "daemon", "causes"],
    ["status-causes-twice", changed(status, { causes: ["brain=unselected", "brain=account-unavailable"] }), "daemon", "causes"],
    ["status-causes-step", changed(status, { causes: ["voice=local-not-set-up"] }), "daemon", "causes"],
    ["status-causes-home-order", changed(status, { causes: ["speech=local-not-set-up", "home=link"] }), "daemon", "causes"],
    ["status-causes-home-twice", changed(status, { causes: ["home=link", "guidance=home-skills-too-large"] }), "daemon", "causes"],
    ["status-causes-key", changed(status, { causes: ["speech=Not set up"] }), "daemon", "causes"],
    ["status-causes-text", changed(status, { causes: [7] }), "daemon", "causes"],
    // Guidance.compose's overBudget: the home texts over their budget, in
    // layer order, each once, none of them a step's cause.
    ["status-cautions-missing", changed(status, { cautions: undefined }), "daemon", "shape-status"],
    ["status-cautions-list", changed(status, { cautions: {} }), "daemon", "cautions"],
    ["status-cautions-order", changed(status, { cautions: ["guidance=memory-over-budget", "guidance=agents-over-budget"] }), "daemon", "cautions"],
    ["status-cautions-twice", changed(status, { cautions: ["guidance=agents-over-budget", "guidance=agents-over-budget"] }), "daemon", "cautions"],
    ["status-cautions-cause", changed(status, { cautions: ["guidance=home-skills-too-large"] }), "daemon", "cautions"],
    ["state-direction", JSON.stringify(state), "shell", "direction-state"],
    ["state-shape", changed(state, { extra: 1 }), "daemon", "shape-state"],
    ["state-seq", changed(state, { seq: 0 }), "daemon", "sequence"],
    ["state-orb-size", changed(state, { state: { ...state.state, orbSize: { kind: "small" } } }), "daemon", "state"],
    ["state-regions", changed(state, { state: {} }), "daemon", "state"],
    ["state-gen", changed(state, { gen: 1 }), "daemon", "state-generation"],
    ["state-phase", changed(state, { phase: "listening" }), "daemon", "phase"],
    ["state-brain", changed(state, { brain: "bad\nbrain" }), "daemon", "brain"],
    ["request-direction", JSON.stringify(request), "shell", "direction-request"],
    ["request-shape", changed(request, { extra: 1 }), "daemon", "shape-request"],
    ["request-id", changed(request, { id: 0 }), "daemon", "request-id"],
    ["request-id-fraction", changed(request, { id: 1.5 }), "daemon", "request-id"],
    ["request-kind", changed(request, { kind: "compositor.sendKeys" }), "daemon", "request-kind"],
    ["request-tui-invalid", changed(request, { kind: "tui.run" }), "daemon", "request-args"],
    ["request-kind-proto", changed(request, { kind: "__proto__" }), "daemon", "request-kind"],
    ["request-count", changed(request, { args: ["0xa1", 1] }), "daemon", "request-args"],
    ["request-type", changed(request, { args: ["0xa1", "1", 2] }), "daemon", "request-args"],
    ["request-integer", changed(request, { args: ["0xa1", 1.5, 2] }), "daemon", "request-args"],
    ["request-text-empty", changed(request, { kind: "compositor.focusWindow", args: [""] }), "daemon", "request-args"],
    ["request-text-nul", changed(request, { kind: "desktop.launch", args: ["a\u0000b"] }), "daemon", "request-args"],
    ["request-text-size", changed(request, { kind: "desktop.launch", args: ["x".repeat(4097)] }), "daemon", "request-args"],
    ["request-argv-empty", changed(request, { kind: "run.detached", args: [] }), "daemon", "request-args"],
    ["request-argv-size", changed(request, { kind: "run.detached", args: Array(65).fill("a") }), "daemon", "request-args"],
    ["request-argv-word", changed(request, { kind: "run.detached", args: ["gio", ""] }), "daemon", "request-args"],
    ["request-args-object", changed(request, { kind: "desktop.list", args: {} }), "daemon", "request-args"],
    ["reply-direction", JSON.stringify(reply), "daemon", "direction-reply"],
    ["reply-shape", changed(reply, { extra: 1 }), "shell", "shape-reply"],
    ["reply-id", changed(reply, { id: -1 }), "shell", "request-id"],
    ["reply-kind", changed(reply, { kind: "launch" }), "shell", "request-kind"],
    ["reply-answer-empty", changed(reply, { answer: "" }), "shell", "reply-answer"],
    ["reply-answer-line", changed(reply, { answer: "refused:\nsecond" }), "shell", "reply-answer"],
    ["reply-answer-size", changed(reply, { answer: "x".repeat(301) }), "shell", "reply-answer"],
    ["reply-data-none", changed(reply, { data: {} }), "shell", "reply-data"],
    ["reply-data-refused", changed(entryReply, { answer: "refused: desktop=unknown" }), "shell", "reply-data"],
    ["reply-entries-shape", changed(listReply, { data: { entries: [] } }), "shell", "shape-entries"],
    ["reply-entries-list", changed(listReply, { data: { entries: {}, complete: true } }), "shell", "reply-data"],
    ["reply-entries-size", changed(listReply, { data: { entries: Array(513).fill(entry), complete: false } }), "shell", "reply-data"],
    ["reply-entry-shape", changed(listReply, { data: { entries: [{ ...entry, terminal: false }], complete: true } }), "shell", "shape-entry"],
    ["reply-launch-command", changed(entryReply, { data: { ...entryReply.data, command: ["example"] } }), "shell", "shape-entry"],
    ["request-kind-entry", changed(request, { kind: "desktop.entry", args: ["org.example.App"] }), "daemon", "request-kind"],
    ["reply-entry-id", changed(listReply, { data: { entries: [{ ...entry, id: "" }], complete: true } }), "shell", "entry"],
    ["reply-entry-name", changed(listReply, { data: { entries: [{ ...entry, name: "a\nb" }], complete: true } }), "shell", "entry"],
    ["reply-entry-duplicate", changed(listReply, { data: { entries: [entry, entry], complete: true } }), "shell", "entry-duplicate"],
    ["reply-entry-terminal", changed(entryReply, { data: { ...entryReply.data, terminal: "no" } }), "shell", "entry"],
    ["dictation-text-long", changed(stopReply, { data: { text: "a".repeat(4097) } }), "shell", "dictation-text"],
    ["dictation-text-extra", changed(stopReply, { data: { text: "words", status: "ok" } }), "shell", "shape-dictation-text"],
    ["dictation-text-nul", changed(stopReply, { data: { text: "a\u0000b" } }), "shell", "dictation-text"],
    ["dictation-start-args", changed(request, { kind: "dictation.start", args: ["text"] }), "daemon", "request-args"],
    ["dictation-state-args", changed(request, { kind: "dictation.state", args: ["starting"] }), "daemon", "request-args"],
    ["dictation-state-data", changed(reply, { kind: "dictation.state", data: { state: "idle" } }), "shell", "reply-data"],
    ["dictation-start-data", changed(reply, { kind: "dictation.start", data: { text: "words" } }), "shell", "reply-data"],
    ["task-terminal", changed(hello, { settings: { ...hello.settings, taskTerminal: "kitty" } }), "shell", "setting-taskTerminal"],
    ["sounds-type", changed(hello, { settings: { ...hello.settings, sounds: "true" } }), "shell", "sounds"],
    ["dictation-setting-type", changed(hello, { settings: { ...hello.settings, dictation: [""] } }), "shell", "dictation-setting"],
    ["dictation-setting-step", changed(hello, { settings: { ...hello.settings, dictation: "brain=dictation-device" } }), "shell", "dictation-setting"],
    ["cloud-vision", changed(hello, { settings: { ...hello.settings, cloudVision: "sometimes" } }), "shell", "setting-cloudVision"],
    ...["sometimes", null, true, 1].map(memoryNotes => ["memory-notes-" + memoryNotes,
        changed(hello, { settings: { ...hello.settings, memoryNotes } }), "shell", "setting-memoryNotes"]),
    ["missing-memory-notes", changed(hello, { settings: { ...hello.settings, memoryNotes: undefined } }), "shell", "shape-settings"],
    ["voice-provider", changed(hello, { settings: { ...hello.settings, voiceProvider: "other" } }), "shell", "setting-voiceProvider"],
    ["live-account-type", changed(hello, { settings: { ...hello.settings, voiceAccount: true } }), "shell", "setting-voiceAccount"],
    ["live-account-control", changed(hello, { settings: { ...hello.settings, voiceAccount: "key\n" } }), "shell", "setting-voiceAccount"],
    ["live-account-size", changed(hello, { settings: { ...hello.settings, voiceAccount: "x".repeat(201) } }), "shell", "setting-voiceAccount"],
    ["home-type", changed(hello, { settings: { ...hello.settings, home: 7 } }), "shell", "setting-home"],
    ["home-control", changed(hello, { settings: { ...hello.settings, home: "~/Jarvis\n" } }), "shell", "setting-home"],
    ["home-size", changed(hello, { settings: { ...hello.settings, home: "x".repeat(4097) } }), "shell", "setting-home"],
    ["model-type", changed(hello, { settings: { ...hello.settings, model: 7 } }), "shell", "setting-model"],
    ["effort-type", changed(hello, { settings: { ...hello.settings, effort: true } }), "shell", "setting-effort"],
    ["fallbacks-type", changed(hello, { settings: { ...hello.settings, fallbacks: {} } }), "shell", "setting-fallbacks"],
    ["fallbacks-shape", changed(hello, { settings: { ...hello.settings, fallbacks: [{ name: "one", brain: "b" }] } }), "shell", "setting-fallbacks"],
    ["fallbacks-model-type", changed(hello, { settings: { ...hello.settings, fallbacks: [{ name: "one", brain: "b", model: 7 }] } }), "shell", "setting-fallbacks"],
    ["missing-cloud-vision", changed(hello, { settings: { ...hello.settings, cloudVision: undefined } }), "shell", "shape-settings"],
    ["private-windows-type", changed(hello, { settings: { ...hello.settings, privateWindows: ["bitwarden"] } }), "shell", "setting-privateWindows"],
    ["private-windows-control", changed(hello, { settings: { ...hello.settings, privateWindows: "bitwarden\nvault" } }), "shell", "setting-privateWindows"],
    ["private-windows-size", changed(hello, { settings: { ...hello.settings, privateWindows: "a".repeat(1025) } }), "shell", "setting-privateWindows"],
    ["missing-task-terminal", changed(hello, { settings: { ...hello.settings, taskTerminal: undefined } }), "shell", "shape-settings"],
    ["cloned-voice-type", changed(hello, { settings: { ...hello.settings, clonedVoice: "on" } }), "shell", "setting-clonedVoice"],
    ["task-stop-shape", changed(taskStop, { task: undefined }), "shell", "shape-task-stop"],
    ["task-stop-id", changed(taskStop, { task: "../home" }), "shell", "task-id"],
    ["tui-state-direction", JSON.stringify(tuiState), "daemon", "direction-tui-state"],
    ["tui-state-shape", changed(tuiState, { code: 0 }), "shell", "shape-tui-state"],
    ["tui-state-name", changed(tuiState, { name: "accounts" }), "shell", "tui-name"],
    ["tui-state-running", changed(tuiState, { running: "yes" }), "shell", "tui-running"],
    ["local-setup-running", changed(localSetup, { running: "yes" }), "shell", "local-setup-running"],
    ["local-setup-missing", changed(localSetup, { running: undefined }), "shell", "shape-local-setup"],
    ["local-setup-shell-shape", changed(localSetup, { released: true }), "shell", "shape-local-setup"],
    ["local-setup-daemon-shape", JSON.stringify(localSetup), "daemon", "shape-local-setup"],
    ["task-request-name", changed(taskRequest, { name: "accounts" }), "daemon", "shape-request"],
    ["task-request-args", changed(taskRequest, { args: [taskRequest.args[0], "--other"] }), "daemon", "request-args"],
    ["task-request-spec", changed(taskRequest, { args: ["tasks/one.json"] }), "daemon", "request-args"],
    ["tasks-direction", JSON.stringify(tasks), "shell", "direction-tasks"],
    ["tasks-shape", changed(tasks, { live: 1 }), "daemon", "shape-tasks"],
    ["task-count", changed(tasks, { count: -1 }), "daemon", "task-count"],
    ["task-count-fraction", changed(tasks, { count: 0.5 }), "daemon", "task-count"],
    ["task-answer-direction", JSON.stringify(taskAnswer), "shell", "direction-task-answer"],
    ["task-answer-shape", changed(taskAnswer, { reason: "" }), "daemon", "shape-task-answer"],
    ["task-answer-task", changed(taskAnswer, { task: "" }), "daemon", "answer-task-id"],
    ["task-answer-value", changed(taskAnswer, { answer: "Stopped!" }), "daemon", "task-answer"]
];
function rejected(logic, row) {
    assert.throws(() => logic.accept(row[1], row[2]), { message: "jarvis: protocol=" + row[3] }, row[0]);
}
for (const row of cases) rejected(Protocol, row);
// A hello refused for one plugin setting's value names that setting: the one
// key the row changed from the accepted hello's settings. The service names
// it to the user. A refusal of the hello's shape names no setting.
const namedSettings = new Set();
for (const [label, line, direction, reason] of cases) {
    let message = null;
    try { message = JSON.parse(line); } catch (error) { continue; }
    if (message === null || message.type !== "hello" || direction !== "shell") continue;
    const settings = message.settings === null || typeof message.settings !== "object" ? {} : message.settings;
    const changedKeys = Object.keys({ ...hello.settings, ...settings })
        .filter(key => JSON.stringify(hello.settings[key]) !== JSON.stringify(settings[key]));
    let refusal = null;
    try { Protocol.accept(line, direction); } catch (error) { refusal = error; }
    const named = Protocol.refusedSetting(refusal.message);
    assert.deepEqual(named === "" ? [] : [named], reason.startsWith("setting-") ? changedKeys : [], label + ": the refused setting");
    if (named !== "") namedSettings.add(named);
}
for (const setting of ["fallbacks", "voiceProvider", "voiceAccount", "microphone"])
    assert.ok(namedSettings.has(setting), setting + ": a refusal row names it");
// Fault rows publish beside the existing rows, any keyed area's head word among them.
function faultRows(logic) {
    const faultList = { ...auditFailures, rows: [auditRow, faultRow, { ...faultRow, cause: "brain=provider-error", status: 500, category: "service", action: "stopped" },
        { ...faultRow, cause: "home=absent", category: "other", action: "stopped" },
        { ...faultRow, cause: "brain=codex-feature name=fixture_tool", category: "other", action: "stopped" },
        { ...faultRow, cause: "brain=codex-catalog name=fixture_key", category: "other", action: "stopped" }] };
    let accepted;
    try {
        accepted = logic.accept(JSON.stringify(faultList), "daemon");
    } catch (error) {
        assert.fail("fault rows refused: " + error.message);
    }
    assert.equal(JSON.stringify(accepted), JSON.stringify(faultList));
}
faultRows(Protocol);
assert.throws(() => Protocol.accept(null, "shell"), { message: "jarvis: protocol=line-not-string" });
for (const locked of [false, true]) {
    const message = { ...hello, locked };
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "shell")), JSON.stringify(message));
}
for (const brain of ["", "cli:saved-unavailable-id"])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, brain } }), "shell").settings.brain, brain);
// The voices the daemon runs: the local one, the two duplex cloud voices and
// ElevenLabs, which speaks over the local one.
function voiceProviders(logic) {
    for (const voiceProvider of ["local", "realtime", "gemini", "elevenlabs"]) {
        let accepted;
        assert.doesNotThrow(() => { accepted = logic.accept(changed(hello, { settings: { ...hello.settings, voiceProvider } }), "shell"); }, voiceProvider);
        assert.equal(accepted.settings.voiceProvider, voiceProvider);
    }
}
voiceProviders(Protocol);
for (const daemon of ["ready", "locked"])
    assert.equal(Protocol.accept(changed(status, { daemon }), "daemon").daemon, daemon);
for (const causes of [[], ["speech=local-not-set-up"], ["brain=unselected"], ["speech=local-not-ready", "brain=account-unavailable"],
    ["home=link", "speech=local-not-set-up", "brain=unselected"], ["guidance=home-skills-too-large", "brain=unselected"]])
    assert.equal(JSON.stringify(Protocol.accept(changed(status, { causes }), "daemon").causes), JSON.stringify(causes));
for (const cautions of [["guidance=agents-over-budget"], ["guidance=persona-over-budget", "guidance=agents-over-budget",
    "guidance=skills-over-budget", "guidance=memory-over-budget", "guidance=start-over-budget"]])
    assert.equal(JSON.stringify(Protocol.accept(changed(status, { cautions, causes: ["brain=unselected"] }), "daemon").cautions), JSON.stringify(cautions));
assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(state), "daemon")), JSON.stringify(state));
for (const reason of ["check-timeout", "speech=local-wake-failed"]) {
    const failed = { ...state, state: { ...state.state, check: { kind: "failed", reason, device: "alsa_input.fixture" } } };
    assert.deepEqual(JSON.parse(JSON.stringify(Protocol.accept(JSON.stringify(failed), "daemon"))), failed,
        "a microphone check failure carries its cause over the wire");
}
// A duplex reply whose words wait at the voice for their first audio.
const dueState = (() => {
    const Session = Protocol.Session;
    let s = Session.initial();
    for (const e of [{ type: "snapshot", locked: false, engine: "duplex", configured: true, settings: {} },
        { type: "indicator", shown: true, bar: "gone" }, { type: "talk-down" }])
        s = Session.reduce(s, { at: 1, ...e }).state;
    s = Session.reduce(s, { type: "speech-due", at: 2, gen: s.speech.gen, op: s.speech.op, due: true }).state;
    assert.equal(s.speech.reply.kind, "due");
    return { ...state, gen: s.gen, state: JSON.parse(JSON.stringify(s)), phase: Session.phaseOf(s) };
})();
assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(dueState), "daemon")), JSON.stringify(dueState), "a due reply is a wire state");
rejected(Protocol, ["state-speech-reply", JSON.stringify({ ...dueState, state: { ...dueState.state, speech: { ...dueState.state.speech, reply: { kind: "coming" } } } }),
    "daemon", "state"]);
// New Session regions cross through the same state judge at both endpoints.
{
    const Session = Protocol.Session;
    let s = dueState.state;
    s = Session.reduce(s, { type: "capture-opened", at: 3, gen: s.capture.gen, op: s.capture.op }).state;
    s = Session.reduce(s, { type: "input-silent", at: 4, gen: s.capture.gen, op: s.capture.op,
        device: "fixture.mic" }).state;
    assert.equal(s.sound.kind, "silent");
    const silent = { ...state, gen: s.gen, state: JSON.parse(JSON.stringify(s)), phase: Session.phaseOf(s) };
    assert.deepEqual(JSON.parse(JSON.stringify(Protocol.accept(JSON.stringify(silent), "daemon"))), silent);
    for (const [name, patch] of [["retired-mute", { mute: { kind: "off" } }], ["retired-follow-up", { followUp: { kind: "none" } }],
        ["silent-device", { sound: { kind: "silent", device: "" } }], ["quiet-time", { quiet: { ...s.quiet, deadline: -1 } }]])
        rejected(Protocol, [name, JSON.stringify({ ...silent, state: { ...silent.state, ...patch } }), "daemon", "state"]);
}
for (const name of ["talk-down", "talk-up", "voice-mute", "stop", "new-conversation", "voice-check", "console-shown", "console-hidden"])
    assert.equal(Protocol.accept(changed(intent, { intent: name }), "shell").intent, name);
rejected(Protocol, ["new-conversation-extra", changed(intent, { intent: "new-conversation", text: "discarded" }), "shell", "shape-intent"]);
for (const history of [{ kind: "current", epoch: 7 }, { kind: "reset", epoch: 8, reason: "requested" }, { kind: "reset", epoch: 9, reason: "turn-limit" }]) {
    const wire = { ...state, state: { ...state.state, history } };
    assert.deepEqual(JSON.parse(JSON.stringify(Protocol.accept(JSON.stringify(wire), "daemon"))).state.history, history);
}
for (const history of [{ kind: "current", epoch: -1 }, { kind: "reset", epoch: 1 }, { kind: "reset", epoch: 1, reason: "unknown" }])
    rejected(Protocol, ["history-shape", JSON.stringify({ ...state, state: { ...state.state, history } }), "daemon", "state"]);
// The conversation owns preview purpose. The speech owner carries no
// second preview discriminator on the daemon-to-shell wire.
{
    const Session = Protocol.Session;
    for (const engine of ["chained", "duplex"]) {
        let s = Session.reduce(Session.initial(), { type: "snapshot", at: 1, locked: false, configured: true,
            engine, settings: {} }).state;
        s = Session.reduce(s, { type: "preview", at: 2, voice: "marin" }).state;
        assert.deepEqual(JSON.parse(JSON.stringify(s.conversation)), { kind: "active", purpose: "preview" });
        for (const interrupted of [false, true]) {
            const current = interrupted ? Session.reduce(s, { type: "interrupt", at: 3 }).state : s;
            const wire = { ...state, gen: current.gen, state: JSON.parse(JSON.stringify(current)), phase: Session.phaseOf(current) };
            assert.deepEqual(JSON.parse(JSON.stringify(Protocol.accept(JSON.stringify(wire), "daemon"))), wire);
            for (const conversation of [{ kind: current.conversation.kind }, { kind: current.conversation.kind, purpose: "unknown" }])
                rejected(Protocol, ["conversation-purpose", JSON.stringify({ ...wire, state: { ...wire.state, conversation } }), "daemon", "state"]);
            if (engine === "duplex") rejected(Protocol, ["speech-preview-field", JSON.stringify({ ...wire,
                state: { ...wire.state, speech: { ...wire.state.speech, preview: true } } }), "daemon", "state"]);
        }
    }
}
// A preview always names the voice it plays (Service.previewVoice).
assert.equal(Protocol.accept(changed(intent, { intent: "preview", voice: "marin" }), "shell").voice, "marin");
assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(say), "shell")), JSON.stringify(say));
const multilineSay = changed(say, { text: "first line\nsecond line" });
assert.equal(JSON.stringify(Protocol.accept(multilineSay, "shell")), multilineSay);
for (const shown of [
    ...["set", "empty"].flatMap(kind => [false, true].map(overBudget => ({ ...instructions, instructions: { kind, overBudget } }))),
    ...["none", "missing", "unreadable"].map(kind => ({ ...instructions, instructions: { kind } })),
    voices, { ...voices, voices: [] },
    ...["none", "checking", "current", "behind", "drift", "pending", "unknown", "kendex-missing", "malformed", "timeout", "failed"].map(kind => ({ ...homeDrift, drift: { kind } })),
    { ...homeDrift, home: "", drift: { kind: "none" } },
    replies, { ...replies, home: "", replies: { kind: "none" } }, { ...replies, replies: { kind: "reading" } }, { ...replies, replies: { kind: "unread" } },
    ...["off", "on"].flatMap(technical => ["concise", "friendly", "fun"].map(style => ({ ...replies, replies: { kind: "read", technical, style } }))),
    // A home whose ~/ form is longer than a status line, as Home.resolve
    // admits and homes.current carries.
    { ...homeDrift, home: "~/" + "h".repeat(240) + "/Jarvis\u2028home" },
    startText, { ...startText, size: { kind: "unreadable" } }, { ...startText, size: { kind: "read", tokens: 1350, layers: [] } },
    { ...startText, size: { kind: "read", tokens: 9000, layers: ["home/persona", "home/AGENTS.md", "home/skills", "home/MEMORY.md", "home/state"].map(layer => ({ layer, tokens: 100 })) } }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(shown), "daemon")), JSON.stringify(shown));
// Opening Settings requests the home's package drift without a separate field.
assert.equal(Protocol.accept(changed(intent, { intent: "home-drift" }), "shell").intent, "home-drift");
assert.equal(Protocol.accept(changed(intent, { intent: "main-host-read" }), "shell").intent, "main-host-read");
{
    // The copy of the status judge's rule is the judge's own.
    const SettingValues = load(path.join(__dirname, "../shell/Commons/SettingValues.js"));
    assert.equal(Protocol.STATUS_UNPRINTABLE.source, SettingValues.CONTROL_OR_SEPARATOR.source, "the wire refuses what the status judge refuses");
    const TuiArguments = load(path.join(__dirname, "../shell/Commons/TuiArguments.js"));
    assert.equal(Protocol.ROW_ID_UNPRINTABLE.source, TuiArguments.CONTROL_CHARACTER.source, "a grant key meets the row id judge");
}
for (const [message, direction] of [
    [allow, "daemon"], [forwardAllow, "daemon"],
    [taskOpen, "shell"], [{ ...taskOpen, task: "a".repeat(64) }, "shell"],
    [taskOpened, "daemon"], [{ ...taskOpened, task: "a".repeat(64), answer: "a".repeat(40) }, "daemon"],
    [{ ...taskList, rows: [] }, "daemon"], [{ ...auditFailures, rows: [] }, "daemon"],
    [{ ...taskList, rows: Array(16).fill({ ...taskRow, id: "a".repeat(64), goal: "g".repeat(200), agent: "a".repeat(128),
        failure: "f".repeat(128), createdAt: Number.MAX_SAFE_INTEGER, endedAt: Number.MAX_SAFE_INTEGER }) }, "daemon"],
    [{ ...auditFailures, rows: Array(20).fill({ ...auditRow, tool: "t".repeat(128) }) }, "daemon"],
    [{ ...auditFailures, rows: ["key-refused", "voice-stopped"].map(cause => ({ ...auditRow, tool: "release", decision: "send", cause })) }, "daemon"]
]) assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), direction)), JSON.stringify(message));
for (const failure of [null, 1, -1, Number.MAX_SAFE_INTEGER, "lost", "reported-failed"])
    assert.equal(Protocol.accept(changed(taskList, { rows: [{ ...taskRow, failure }] }), "daemon").rows[0].failure, failure);
// The hello carries the saved list's well-formed, unrepeated items, so a
// hand-edited row the judge would refuse never stops the daemon.
assert.equal(JSON.stringify(Protocol.grantList([saved[0], { grant: "a" }, saved[0], { ...saved[0], label: "" }, "x"])), JSON.stringify(saved));
assert.equal(JSON.stringify(Protocol.grantList(null)), "[]");
// Only a forward's row holds a confirmation, and it must hold one.
assert.equal(JSON.stringify(Protocol.grantList([forwardSaved, { grant: forwardSaved.grant.replace(/a$/, "b"), label: forwardSaved.label },
    { ...saved[0], confirmation: forwardConfirmation }, saved[0]])), JSON.stringify([forwardSaved, saved[0]]));
// A row the status rows judge refuses never reaches the hello or Settings:
// a folder named with a line separator or a C1 control.
assert.equal(JSON.stringify(Protocol.grantList([{ grant: "shell.line:exec:/home/u/a\u2028b", label: "Run commands in /home/u/a\u2028b" },
    { grant: "shell.line:exec:/home/u/c\u0085", label: "Run commands in /home/u/c" }, saved[0]])), JSON.stringify(saved));
for (const message of [confirm, { ...confirm, source: "button" }, cancel, always, { ...always, always: false }, memoryConfirm, memoryDiscard, shown,
    { ...hello, settings: { ...hello.settings, alwaysAllow: saved } }, { ...hello, settings: { ...hello.settings, alwaysAllow: [forwardSaved].concat(saved) } }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "shell")), JSON.stringify(message));
for (const shown of [false, true])
    assert.equal(Protocol.accept(changed(indicator, { shown }), "shell").shown, shown);
for (const bar of ["gone", "present", "listening"])
    assert.equal(Protocol.accept(changed(indicator, { bar }), "shell").bar, bar);
for (const name of ["hide", "show", "close"])
    assert.equal(Protocol.accept(changed(intent, { intent: name }), "shell").intent, name);
for (const name of ["hidden", "minimize", "restore"])
    rejected(Protocol, [name + "-not-an-intent", changed(intent, { intent: name }), "shell", "intent"]);
for (const visibility of [{ kind: "shown" }, { kind: "hidden" }]) for (const bar of ["gone", "present", "listening"]) {
    const record = { ...state, state: { ...state.state, visibility, barIndicator: bar === "gone" ? { kind: bar } : { kind: bar, gen: state.gen } } };
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(record), "daemon")), JSON.stringify(record));
}
for (const holdToTalk of [false, true])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, holdToTalk },
        keys: { talk: null, deny: null, "confirm-always": null, stop: null, confirm: null, console: null, "voice-mute": null } }), "shell").settings.holdToTalk, holdToTalk);
// Deny uses the existing identity-bound cancellation. A key name alone is
// not a cancellation command, and a stale request cannot name a new hold.
rejected(Protocol, ["deny-intent", changed(intent, { intent: "deny" }), "shell", "intent"]);
rejected(Protocol, ["cancel-without-id", changed(intent, { intent: "cancel" }), "shell", "shape-cancel"]);
for (const message of [devices, echoCancel, { ...echoCancel, state: "idle" }, { ...echoCancel, state: "pending", reason: "connecting" },
    { ...echoCancel, state: "unavailable", reason: "targets-missing" }, { ...echoCancel, state: "unavailable", reason: "targets-changed" },
    { ...echoCancel, state: "unavailable", reason: "route-failed" },
    homes, level, audioFault, memory, memoryInbox, { ...memoryInbox, entries: [{ ...memoryEntry, kind: "replace" }] },
    { ...memoryInbox, entries: [{ ...memoryEntry, problem: "write" }] },
    taskRequest, tasks, taskAnswer, taskPrompts, taskResponse, { ...tasks, count: 0 }, localReleased,
    display, { ...display, text: "" },
    transcript, { ...transcript, stage: "final", text: "", origin: "3:item" },
    { ...transcript, role: "assistant", stage: "final", text: "", origin: "3:reply-5" },
    { ...transcript, role: "assistant", stage: "final", text: "a".repeat(4096), rev: 2 },
    forwardAnswer,
    shellStatus, { ...shellStatus, availability: { kind: "checking" } },
    { ...shellStatus, availability: { kind: "unavailable", reason: "bwrap-missing" } }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "daemon")), JSON.stringify(message));
for (const message of [taskRespond, { ...taskRespond, answer: { v: 1, kind: "reply", text: "main" } }, requirementsScan, { ...requirementsScan, scan: 0 }, { ...requirementsScan, scan: Number.MAX_SAFE_INTEGER }, taskStop, tuiState, { ...tuiState, running: false }, localSetup, { ...localSetup, running: false }, taskReply, { ...taskReply, answer: "ok" },
    { ...taskReply, answer: "x".repeat(300) }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "shell")), JSON.stringify(message));
for (const cloudVision of ["ask", "allow", "never"])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, cloudVision } }), "shell").settings.cloudVision, cloudVision);
for (const memoryNotes of ["ask", "save"])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, memoryNotes } }), "shell").settings.memoryNotes, memoryNotes);
for (const privateWindows of ["", "a".repeat(1024), manifest.settings.privateWindows])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, privateWindows } }), "shell").settings.privateWindows, privateWindows);
for (const dictation of ["", "speech=dictation-device", "speech=dictation-starting"])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, dictation } }), "shell").settings.dictation, dictation);
for (const taskTerminal of ["auto", "tmux", "floating"])
    assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, taskTerminal } }), "shell").settings.taskTerminal, taskTerminal);
assert.equal(Protocol.MAX_PENDING_REQUESTS, 16);
assert.equal(Protocol.MEMORY_INBOX_BYTES, 128 * 1024);
assert.equal(Protocol.memoryInboxEntries([{ ...memoryEntry, problem: "other" }, memoryEntry]).length, 1);
assert.equal(Protocol.memoryInboxEntries(Array(9).fill({ ...memoryEntry, text: "x".repeat(16 * 1024) })).length, 7);
assert.equal(Protocol.accept(JSON.stringify(inputReady), "daemon").commands.length, 2);
for (const value of [0, 1])
    assert.equal(Protocol.accept(changed(level, { level: { capture: value, playback: value } }), "daemon").level.capture, value);
assert.equal(Protocol.accept(changed(hello, { settings: { ...hello.settings, microphone: "missing.mic" } }), "shell").settings.microphone, "missing.mic");
for (const message of [request, { ...request, kind: "run.detached", args: ["gio", "open", "/path with space"] },
    { ...request, kind: "desktop.launch", args: ["Line\nnext"] }, { ...request, kind: "desktop.list", args: [] },
    { ...request, kind: "input.observe", args: ["text", "vgs-jarvis-typing"] },
    { ...request, kind: "input.observe", args: [] }, { ...request, kind: "input.observe", args: ["cursor"] },
    { ...request, kind: "compositor.fullscreenWindow", args: ["fullscreen", "set"] }, { ...request, id: Number.MAX_SAFE_INTEGER }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "daemon")), JSON.stringify(message));
for (const kind of Object.keys(Protocol.REQUESTS)) {
    const rule = Protocol.REQUESTS[kind].args;
    const args = kind === "dictation.state" ? ["idle"] : rule === "argv" ? ["program"] : rule === "task-spec" ? ["/private/task.json"] : rule === "input-point" ? [1, 2]
        : rule === "capture-rules" ? ["set", "a".repeat(32), "vault"] : rule.map(type => type === "text" ? "value" : 1);
    assert.equal(Protocol.accept(changed(request, { kind, args }), "daemon").kind, kind);
}
assert.equal(Protocol.accept(changed(request, { kind: "dictation.state", args: ["recording"] }), "daemon").kind, "dictation.state");
for (const message of [inputReply, keysReply, reply, listReply, entryReply, { ...reply, answer: "refused: dispatcher=moveWindow argument=1" },
    { ...entryReply, answer: "refused: desktop=unknown", data: null }, { ...listReply, data: { entries: [], complete: false } },
    stopReply, { ...stopReply, data: { text: "" } }, { ...stopReply, data: { text: "a".repeat(4096) } },
    { ...stopReply, answer: "refused: dictation=failed reason=stop code=1", data: null },
    { ...reply, kind: "dictation.start" }, { ...reply, kind: "dictation.start", answer: "refused: dictation=busy holder=vgs.voice" },
    { ...reply, kind: "dictation.cancel" }, { ...reply, kind: "dictation.state" }])
    assert.equal(JSON.stringify(Protocol.accept(JSON.stringify(message), "shell")), JSON.stringify(message));
// The service's builders produce what the judge accepts, from Quickshell's
// DesktopEntry fields as Service.qml copies them.
const shellEntry = (id, values = {}) => ({ id, name: "Name " + id, startupClass: "", noDisplay: false, terminal: false, ...values });
const built = Protocol.desktopEntries([shellEntry("zeta"), shellEntry("alpha", { name: "Tab\tname", startupClass: "Alpha" }),
    shellEntry("hidden", { noDisplay: true }), shellEntry("bad\nid"), shellEntry("x".repeat(129))]);
assert.equal(JSON.stringify(built), JSON.stringify({ entries: [{ id: "alpha", name: "Tab name", startupClass: "Alpha" },
    { id: "zeta", name: "Name zeta", startupClass: "" }], complete: true }));
assert.equal(Protocol.accept(changed(listReply, { data: built }), "shell").data.entries.length, 2);
const many = Protocol.desktopEntries(Array.from({ length: 600 }, (_, n) => shellEntry("app" + String(n).padStart(3, "0"))));
assert.equal(many.entries.length, 512);
assert.equal(many.complete, false);
const wide = Protocol.desktopEntries(Array.from({ length: 512 }, (_, n) => shellEntry(String(n).padStart(3, "0") + "é".repeat(120), { name: "語".repeat(128), startupClass: "語".repeat(128) })));
assert.equal(wide.complete, false, "the byte bound cuts before the line limit");
assert.ok(Protocol.bytes(changed(listReply, { data: wide })) < Protocol.MAX_LINE_BYTES);
Protocol.accept(changed(listReply, { data: wide }), "shell");
assert.equal(JSON.stringify(Protocol.desktopEntry(shellEntry("tool", { terminal: true }), true)),
    JSON.stringify({ id: "tool", name: "Name tool", startupClass: "", terminal: true }));
assert.equal(Protocol.desktopEntry(shellEntry("tool"), true).terminal, false);
// The service refuses a desktop change while the session is locked, and
// nothing else. Expected kinds are written by hand.
const acting = ["compositor.focusWorkspace", "compositor.focusWindow", "compositor.moveWindowToWorkspace",
    "compositor.toggleSpecialWorkspace", "compositor.closeWindow", "compositor.fullscreenWindow", "compositor.floatWindow",
    "compositor.moveWindow", "compositor.moveCursor", "compositor.resizeWindow", "compositor.focusMonitor", "compositor.hideFromCapture", "compositor.reveal", "run.detached", "desktop.launch", "tui.run",
    "screen.ready", "screen.blank", "screen.restore", "screen.rules"];
function lockedRows(logic) {
    assert.deepEqual(Object.keys(logic.REQUESTS).sort(), [...acting, "desktop.list", "input.observe", "input.keys",
        "dictation.start", "dictation.stop", "dictation.cancel", "dictation.state"].sort(), "the request kinds");
    for (const kind of Object.keys(logic.REQUESTS)) {
        assert.equal(logic.lockedRefusal(kind, true), acting.includes(kind) ? "refused: locked" : "", kind + " while locked");
        assert.equal(logic.lockedRefusal(kind, false), "", kind + " while unlocked");
    }
}
lockedRows(Protocol);
// ScreenTask sends one output name with each request. Its report can carry
// two boxes but no text from the client or geometry outside the display.
const show = { name: "Show width", phase: "working", sharedWith: "OpenAI", monitor: "DP-1", op: 7 };
const box = { x: 80, y: 30, w: 20, h: 10 };
const report = { ...show, phase: "ending", size: [100, 40], inset: [0, 10], marks: [box] };
function screenRows(logic) {
    const kind = "screen.rules";
    const identity = "a".repeat(32);
    for (const args of [["set", identity], ["set", identity, "one", "two"], ["unset"]])
        assert.equal(logic.accept(changed(request, { kind, args }), "daemon").kind, kind);
    for (const args of [[], ["unset", identity], ["set"], ["set", "vault"], ["set", 1], ["set", identity.toUpperCase()],
        ["set", identity + "\n"], ["set", identity, ""], ["set", identity, "a,b"], ["set", identity, "a\n"], ["set", identity, "a".repeat(1025)]])
        assert.throws(() => logic.accept(changed(request, { kind, args }), "daemon"), /protocol=request-args/);
    assert.equal(logic.lockedRefusal(kind, true, ["unset"]), "");
    const reload = { v: 1, type: "screen-reloaded", gen: 3, revision: hello.revision };
    assert.equal(logic.accept(JSON.stringify(reload), "shell").type, reload.type);
    assert.throws(() => logic.accept(JSON.stringify(reload), "daemon"), /protocol=direction-screen-reloaded/);
    const read = screenTask => logic.accept(JSON.stringify({ v: 1, type: "screen-task", gen: 3,
        revision: hello.revision, screenTask }), "daemon").screenTask;
    for (const value of [null, show, report, { ...report, marks: [box, box] }])
        assert.equal(JSON.stringify(read(value)), JSON.stringify(value));
    for (const value of [{ ...show, op: 0 }, { ...show, monitor: "" }, { ...report, phase: "working" },
        { ...report, marks: [] }, { ...report, marks: [box, box, box] }, { ...report, inset: [-1, 0] },
        { ...report, size: [99, 40] }, { ...report, size: [100, 39] }])
        assert.throws(() => read(value), /protocol=screen-/);
    for (const change of [{ x: -1 }, { y: 1.5 }, { w: 0 }, { h: 11 }, { label: "raw" }])
        assert.throws(() => read({ ...report, marks: [{ ...box, ...change }] }), /protocol=.*screen-mark/);
    for (const kind of ["screen.ready", "screen.blank", "screen.restore"]) {
        assert.equal(logic.accept(changed(request, { kind, args: [show.monitor] }), "daemon").kind, kind);
        assert.equal(logic.accept(changed(reply, { kind }), "shell").answer, "ok");
        assert.throws(() => logic.accept(changed(request, { kind, args: [] }), "daemon"), /protocol=request-args/);
        assert.throws(() => logic.accept(changed(reply, { kind, data: {} }), "shell"), /protocol=reply-data/);
    }
}
screenRows(Protocol);
assert.equal(Protocol.desktopEntry(shellEntry("hidden", { noDisplay: true }), true), null);
assert.equal(Protocol.answer("refused: a\nb"), "refused: a b");
assert.equal(Protocol.answer(""), "refused: answer=empty");
assert.equal(Protocol.answer("x".repeat(400)).length, 300);
for (const text of ["", "a", "é", "語", "😀", "\ud800"])
    assert.equal(Protocol.bytes(text), Buffer.byteLength(text), text);
const wire = JSON.stringify(status);
assert.equal(Protocol.accept(wire + " ".repeat(262144 - wire.length), "daemon").daemon, "ready");
assert.throws(() => Protocol.accept(wire + " ".repeat(262145 - wire.length), "daemon"),
    { message: "jarvis: protocol=line-too-long" });
assert.equal(Protocol.feed("", "a".repeat(262144)).tail.length, 262144);
assert.throws(() => Protocol.feed("a".repeat(262144), "a"), { message: "jarvis: protocol=line-too-long" });
assert.throws(() => Protocol.feed("", "é".repeat(131073)), { message: "jarvis: protocol=line-too-long" });
assert.equal(JSON.stringify(Protocol.feed("one", "\ntwo\nthree")), '{"lines":["one","two"],"tail":"three"}');

const parent = os.tmpdir();
fs.mkdirSync(parent, { recursive: true });
const root = fs.mkdtempSync(path.join(parent, "jp-"));
const source = fs.readFileSync(file, "utf8");
let controls = 0;
try {
    if (process.argv[2] !== "--fresh") freshSuite(path.resolve(__dirname, ".."), "protocol", root);
    fs.copyFileSync(path.join(path.dirname(file), "Session.js"), path.join(root, "Session.js"));
    function control(name, needle, replacement, check, matches = 1) {
        assert.equal(source.split(needle).length - 1, matches, name + " mutation match");
        const mutated = source.split(needle).join(replacement);
        assert.notEqual(mutated, source);
        const copy = path.join(root, name + ".js");
        fs.writeFileSync(copy, mutated);
        assert.throws(() => check(load(copy)), assert.AssertionError, name + " must turn red");
        controls++;
    }
    const settingsKeys = "keys(message.settings, [";
    control("screen-mark-limit", "task.marks.length > 2", "task.marks.length > 3", screenRows);
    const guards = [
        ["task-list-direction", 'if (direction !== "daemon") fail("direction-task-list");', "", "task-list-direction"],
        ["task-list-count", "message.rows.length > 16", "message.rows.length > 17", "task-list-count"],
        ["task-list-goal", "printable(row.goal, 1, 200)", "printable(row.goal, 1, 201)", "task-list-goal"],
        ["task-list-agent", "printable(row.agent, 1, FIELD_MAX)", "printable(row.agent, 1, FIELD_MAX + 1)", "task-list-agent"],
        ["task-list-state", '["noisy", "stopped", "lost", "failed", "reported-failed", "reported-ok", "exited", "starting", "waiting", "working"].indexOf(row.state) === -1', '["noisy", "stopped", "lost", "failed", "reported-failed", "reported-ok", "exited", "starting", "waiting", "working"].indexOf(row.state) < -1', "task-list-state"],
        ["task-list-failure", "printable(row.failure, 1, FIELD_MAX)", "printable(row.failure, 1, FIELD_MAX + 1)", "task-list-failure"],
        ["task-list-zero", " && row.failure !== 0", "", "task-list-zero"],
        ["task-list-created", "row.createdAt < 0", "row.createdAt < -1", "task-list-created"],
        ["task-list-ended", "row.endedAt >= 0", "row.endedAt >= -1", "task-list-ended"],
        ["audit-direction", 'if (direction !== "daemon") fail("direction-audit-failures");', "", "audit-direction"],
        ["audit-count", "message.rows.length > 20", "message.rows.length > 21", "audit-count"],
        ["audit-args", '["time", "tool", "effect", "decision", "outcome", "refusal", "cause"], "audit-row"', '["time", "tool", "effect", "decision", "outcome", "refusal", "cause", "args"], "audit-row"', "audit-args"],
        ["audit-time", '!/^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$/.test(row.time)\n                    || !printable(row.tool',
            'false\n                    || !printable(row.tool', "audit-time"],
        ["audit-tool", "printable(row.tool, 1, FIELD_MAX)", "printable(row.tool, 1, FIELD_MAX + 1)", "audit-tool"],
        ["audit-effect", "].indexOf(row.effect) !== -1", "].indexOf(row.effect) >= -1", "audit-effect"],
        ["audit-decision", "].indexOf(row.decision) === -1\n", "].indexOf(row.decision) < -1\n", "audit-decision"],
        ["audit-outcome", "].indexOf(row.outcome) === -1\n", "].indexOf(row.outcome) < -1\n", "audit-outcome"],
        ["audit-completed", '(["refuse", "withhold"].indexOf(row.decision) === -1 && ["failed", "unknown"].indexOf(row.outcome) === -1)', "false", "audit-completed"],
        ["audit-refusal", 'row.tool !== "release" && row.decision === "refuse" && typeof row.refusal',
            'row.tool !== "release" && (true || row.decision === "refuse") && typeof row.refusal', "audit-refusal"],
        ["audit-cause", "].indexOf(row.cause) !== -1", "].indexOf(row.cause) >= -1", "audit-cause"],
        ...["audit-fault-text", "audit-fault-prefix"].map(example => [example,
            ' || typeof row.cause !== "string" || !/^[a-z-]+=[a-z0-9-]{1,60}$/.test(row.cause)', "", example]),
        ["task-open-direction", 'if (direction !== "daemon") fail("direction-task-open");', "", "task-open-direction"],
        ["task-open-answer-id", 'if (!taskId(message.task)) fail("open-task-id");', "", "task-open-answer-id"],
        ["task-open-answer", 'fail("task-open");', ";", "task-open-answer"],
        ["task-response-direction", 'if (direction !== "daemon") fail("direction-task-response");', 'if (false) fail("direction-task-response");', "task-response-direction"],
        ["task-prompt-kind", '["permission", "question"].indexOf(prompt.kind) === -1', 'false', "task-prompts-kind"],
        ["task-answer-kind", '["allow", "deny"].indexOf(response.kind) === -1', 'false', "task-respond-kind"],
        ["input-symbol-type", '!Number.isSafeInteger(key.codepoint)', 'false', "input-codepoint-0.5"],
        ["input-symbol-floor", ' || key.codepoint < 0', '', "input-codepoint--1"],
        ["input-symbol-ceiling", ' || key.codepoint > 0x10ffff', '', "input-codepoint-1114112"],
        ["input-symbol-scalar", ' || key.codepoint >= 0xd800 && key.codepoint <= 0xdfff', '', "input-codepoint-55296"],
        ["requirements-direction", 'if (direction !== "shell") fail("direction-requirements-scan");', 'if (false) fail("direction-requirements-scan");', "requirements-direction"],
        ["requirements-shape", 'keys(message, ["v", "type", "gen", "revision", "scan"], "requirements-scan");', 'if (false) keys(message, [], "requirements-scan");', "requirements-shape"],
        ["requirements-negative", 'message.scan < 0', 'false', "requirements-scan"],
        ["requirements-integer", '!Number.isSafeInteger(message.scan)', 'false', "requirements-fraction"],
        ["shell-status-direction", 'if (direction !== "daemon") fail("direction-shell-status");',
            'if (false) fail("direction-shell-status");', "shell-status-direction"],
        ["shell-availability", 'fail("shell-availability");', ';', "shell-availability"],
        ["shell-availability-shape", 'keys(availability, availability.kind === "unavailable" ? ["kind", "reason"] : ["kind"], "shell-availability");',
            'if (false) keys(availability, ["kind"], "shell-availability");', "shell-availability-shape"],
        ["shell-reason", 'fail("shell-reason");', ';', "shell-reason"],
        ["memory-direction", 'if (direction !== "daemon") fail("direction-memory");', 'if (false) fail("direction-memory");', "memory-direction"],
        ["memory-shape", 'keys(message, ["v", "type", "gen", "revision", "cause"], "memory");',
            'if (false) keys(message, [], "memory");', "memory-shape"],
        ["memory-cause", 'if (message.cause !== "memory=sqlite") fail("memory-cause");',
            'if (false) fail("memory-cause");', "memory-cause"],
        ["memory-inbox-direction", 'if (direction !== "daemon") fail("direction-memory-inbox");',
            'if (false) fail("direction-memory-inbox");', "memory-inbox-direction"],
        ["memory-inbox-shape", 'keys(message, ["v", "type", "gen", "revision", "entries"], "memory-inbox");',
            'if (false) keys(message, [], "memory-inbox");', "memory-inbox-shape"],
        ["memory-inbox-bound", 'message.entries.length > MEMORY_INBOX_MAX', 'false', "memory-inbox-bound"],
        ["memory-inbox-byte-bound", 'bytes(JSON.stringify(message.entries)) > MEMORY_INBOX_BYTES', 'false', "memory-inbox-byte-bound"],
        ["memory-entry-shape", 'keys(value, ["id", "target", "kind", "title", "labels", "text", "hash", "problem"], "memory-entry");',
            'if (false) keys(value, [], "memory-entry");', "memory-entry-shape"],
        ["memory-entry-target", '!memoryTarget(value.target)', 'false', "memory-entry-target"],
        ["memory-entry-text", '!memoryText(value.text)', 'false', "memory-entry-text"],
        ["memory-entry-labels", '!memoryLabels(value.labels)', 'false', "memory-entry-labels"],
        ["memory-entry-problem", '!/^(|exists|conflict|link|secret|hash|bootstrap|write)$/.test(value.problem)', 'false', "memory-entry-problem"],
        ["memory-intent-shape", 'keys(message, fields.concat(["id", "hash"]), "memory-intent");',
            'if (false) keys(message, [], "memory-intent");', "memory-confirm-shape"],
        ["memory-intent-hash", '!hash(message.hash)', 'false', "memory-confirm-hash"],
        ["approval-id", 'if (!approvalId(message.id)) fail("approval-id");',
            'if (false) fail("approval-id");', "confirm-id", 3],
        ["approval-digest", 'if (!hash(message.digest)) fail("approval-digest");',
            'if (false) fail("approval-digest");', "confirm-digest"],
        ["approval-source", 'if (message.source !== "button" && message.source !== "key") fail("approval-source");',
            'if (false) fail("approval-source");', "confirm-voice"],
        ["dictation-state", 'args[0] === "idle" || args[0] === "recording"', 'true', "dictation-state-args"],
        ["shown-direction", 'if (direction !== "shell") fail("direction-shown");',
            'if (false) fail("direction-shown");', "shown-direction"],
        ["indicator-direction", 'if (direction !== "shell") fail("direction-indicator");',
            'if (false) fail("direction-indicator");', "indicator-direction"],
        ["indicator-shown", 'if (typeof message.shown !== "boolean") fail("indicator");',
            'if (false) fail("indicator");', "indicator-shown"],
        ["indicator-shape", 'keys(message, ["v", "type", "gen", "revision", "shown", "bar"], "indicator");',
            'void message;', "indicator-shape"],
        ["indicator-bar", 'if (["gone", "present", "listening"].indexOf(message.bar) === -1) fail("bar-indicator");',
            'if (false) fail("bar-indicator");', "indicator-bar"],
        ["hold-to-talk", 'if (typeof message.settings.holdToTalk !== "boolean") settingFail("holdToTalk");',
            'if (false) settingFail("holdToTalk");', "hold-to-talk-null"],
        ["key-type", 'fail("key-" + shortcut);', ';', "key-type"],
        ["intent-direction", 'if (direction !== "shell") fail("direction-intent");',
            'if (false) fail("direction-intent");', "intent-direction"],
        ["intent-name", 'if (["talk-down", "talk-up", "voice-mute", "hide", "show", "send", "stop", "close", "new-conversation", "voice-check", "owner-asks-refresh", "home-drift", "main-host-read", "console-shown", "console-hidden"].indexOf(message.intent) === -1) fail("intent");',
            'if (false) fail("intent");', "intent-name"],
        ["main-reach-checked-at", '&& (value.checkedAt === null || typeof value.checkedAt === "string" && /^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$/.test(value.checkedAt));',
            ';', "main-reach-checked-at"],
        ["preview-voice-required", '} else if (message.intent === "preview") {',
            '} else if (message.intent === "preview" && message.voice !== undefined) {', "preview-without-voice"],
        ["preview-voice-text", 'if (!printable(message.voice, 1, 128)) fail("preview-voice");', "", "preview-empty-voice"],
        ["say-shape", 'keys(message, fields.concat(["text"]), "say");', 'if (false) keys(message, fields.concat(["text"]), "say");', "say-shape"],
        ["say-text", 'if (typeof message.text !== "string" || !printable(message.text.replace(/\\n/g, " "), 1, TRANSCRIPT_CHARS) || message.text.trim() === "") fail("say-text");',
            'if (false) fail("say-text");', "say-empty"],
        ["audio-fault-direction", 'if (direction !== "daemon") fail("direction-audio-fault");',
            'if (false) fail("direction-audio-fault");', "audio-fault-direction"],
        ["audio-fault", 'fail("audio-fault");', ';', "audio-fault"],
        ["transcript-direction", 'if (direction !== "daemon") fail("direction-transcript");', 'if (false) fail("direction-transcript");', "transcript-direction"],
        ["transcript-role", 'fail("transcript-role");', ";", "transcript-role"],
        ["transcript-stage", 'fail("transcript-stage");', ";", "transcript-stage"],
        ["transcript-empty", "(!retract && message.text.length === 0) || ", "", "transcript-empty"],
        ["transcript-long", "message.text.length > TRANSCRIPT_CHARS", "false", "transcript-long"],
        ["transcript-control", "|| /[\\x00-\\x1f\\x7f]/.test(message.text)) fail", ") fail", "transcript-control"],
        ["transcript-rev", 'fail("transcript-rev");', ";", "transcript-rev"],
        ["device-setting", 'settingFail(setting);', ';', "device-setting"],
        ["devices-direction", 'if (direction !== "daemon") fail("direction-devices");', 'if (false) fail("direction-devices");', "devices-direction"],
        ["choices", 'if (!Array.isArray(values) || values.length > 32) fail("choices");',
            'if (false) fail("choices");', "choices"],
        ["choice", 'fail("choice");', ';', "choice"],
        ["choice-duplicate", 'if (Object.prototype.hasOwnProperty.call(seen, choice.value)) fail("choice-duplicate");',
            'if (false) fail("choice-duplicate");', "choice-duplicate"],
        ["homes-direction", 'if (direction !== "daemon") fail("direction-homes");', 'if (false) fail("direction-homes");', "homes-direction"],
        ["voice-setting", 'settingFail("voice");', ';', "voice-setting"],
        ["voices-direction", 'if (direction !== "daemon") fail("direction-voices");', 'if (false) fail("direction-voices");', "voices-direction"],
        ["voices-bound", 'message.voices.length > VOICES_MAX) fail("voices");', 'false) fail("voices");', "voices-bound"],
        ["voices-label", 'fail("voice");', ';', "voices-label"],
        ["voices-duplicate", 'if (Object.prototype.hasOwnProperty.call(voiced, voice.value)) fail("voice-duplicate");', ';', "voices-duplicate"],
        ["instructions-direction", 'if (direction !== "daemon") fail("direction-instructions");', ';', "instructions-direction"],
        ["instructions-kind", 'fail("instructions-kind");', ';', "instructions-kind"],
        ["instructions-lines", 'keys(shown, ["kind", "overBudget"], "instructions");', ';', "instructions-lines"],
        ["instructions-budget", 'fail("instructions-budget");', ';', "instructions-budget"],
        ["status-separators", "\\u007f-\\u009f\\u2028\\u2029]/;", "\\u007f]/;", "voice-separator"],
        ["status-c1", "\\u007f-\\u009f\\u2028\\u2029]/;", "\\u007f\\u2028\\u2029]/;", "voice-c1"],
        ["voice-empty-label", "value.length >= 1 && value.length <= max && !STATUS_UNPRINTABLE", "value.length <= max && !STATUS_UNPRINTABLE", "voices-label"],
        ["home-drift-direction", 'if (direction !== "daemon") fail("direction-home-drift");', ';', "home-drift-direction"],
        ["home-drift-kind", 'if (HOME_DRIFT.indexOf(message.drift.kind) === -1) fail("home-drift-kind");', ';', "home-drift-kind"],
        ["home-drift-shape", 'keys(message.drift, ["kind"], "home-drift");', ';', "home-drift-package"],
        ["homes-current", 'fail("home-current");', ';', "homes-current"],
        ["homes-id", 'fail("home-id");', ';', "homes-id"],
        ["homes-id-duplicate", 'if (Object.prototype.hasOwnProperty.call(seen, choice.id)) fail("home-id-duplicate");',
            'if (false) fail("home-id-duplicate");', "homes-id-duplicate"],
        ["homes-bound", 'if (!Array.isArray(values) || values.length > 10) fail("home-choices");',
            'if (false) fail("home-choices");', "homes-bound"],
        ["homes-duplicate", 'if (Object.prototype.hasOwnProperty.call(seen, choice.value)) fail("home-duplicate");',
            'if (false) fail("home-duplicate");', "homes-duplicate"],
        ["level-direction", 'if (direction !== "daemon") fail("direction-level");', 'if (false) fail("direction-level");', "level-direction"],
        ["level-bound", 'if (!Number.isFinite(message.level[channel]) || message.level[channel] < 0 || message.level[channel] > 1) fail("level");',
            'if (false) fail("level");', "level-bound"],
        ["object", 'if (!object(message)) fail("object");', 'if (false) fail("object");', "object"],
        ["version", 'if (message.v !== 1) fail("version");', 'if (false) fail("version");', "version"],
        ["generation", 'fail("generation");', ';', "generation"],
        ["direction", 'if (direction !== "shell" && direction !== "daemon") fail("direction");', 'if (false) fail("direction");', "direction"],
        ["hello-direction", 'if (direction !== "shell") fail("direction-hello");', 'if (false) fail("direction-hello");', "hello-direction"],
        ["status-direction", 'if (direction !== "daemon") fail("direction-status");', 'if (false) fail("direction-status");', "status-direction"],
        ["shape", 'fail("shape-" + name);', ';', "hello-shape"],
        ["settings-name", settingsKeys,
            "if (false) " + settingsKeys, "extra-setting"],
        ["brain-type", 'typeof message.settings.brain !== "string"', 'false', "brain-setting"],
        ["model-type", 'if (typeof message.settings.model !== "string") settingFail("model");', '', "model-type"],
        ["effort-type", 'if (typeof message.settings.effort !== "string") settingFail("effort");', '', "effort-type"],
        ["sounds-type", 'if (typeof message.settings.sounds !== "boolean") fail("sounds");', 'void message;', "sounds-type"],
        ["dictation-setting-type", 'if (typeof message.settings.dictation !== "string"', 'if (false', "dictation-setting-type"],
        ["dictation-setting-step", "/^(|speech=dictation-[a-z-]{1,40})$/", "/^(|[a-z]+=dictation-[a-z-]{1,40})$/", "dictation-setting-step"],
        ["directory", 'if (!directory(message.directories[name])) fail("directory-" + name);', 'if (false) fail("directory-" + name);', "directory"],
        ["lock", 'if (typeof message.locked !== "boolean") fail("lock");', 'if (false) fail("lock");', "lock"],
        ["revision", 'if (typeof message.revision !== "string" || !/^[0-9a-f]{64}$/.test(message.revision)) fail("revision");', 'if (false) fail("revision");', "revision"],
        ["daemon", 'if (message.daemon !== "ready" && message.daemon !== "locked") fail("daemon");', 'if (false) fail("daemon");', "daemon"],
        ["status-causes", 'if (!setupCauses(message.causes)) fail("causes");', 'if (false) fail("causes");', "status-causes-list"],
        ["causes-list", "if (!Array.isArray(value)) return false;", "", "status-causes-list"],
        ["causes-order", "if (step <= last) return false;", "if (step < 0) return false;", "status-causes-order"],
        ["causes-twice", "if (step <= last) return false;", "if (step < last || step < 0) return false;", "status-causes-twice"],
        ["causes-step", "if (step <= last) return false;", "if (step < last) return false;", "status-causes-step"],
        ["causes-key", "/^([a-z]+)=[a-z0-9-]{1,60}$/", "/^([a-z]+)=.{1,60}$/", "status-causes-key"],
        ["causes-home-order", 'var SETUP_STEPS = ["home", "speech", "brain"];', 'var SETUP_STEPS = ["speech", "home", "brain"];', "status-causes-home-order"],
        ["causes-home-text", 'guidance: "home", speech', 'guidance: "speech", speech', "status-causes-home-twice"],
        ["status-cautions", 'if (!setupCautions(message.cautions)) fail("cautions");', 'if (false) fail("cautions");', "status-cautions-list"],
        ["cautions-list", "if (!Array.isArray(cautions)) return false;", "", "status-cautions-list"],
        ["cautions-order", "if (at <= last) return false;", "if (at < 0) return false;", "status-cautions-order"],
        ["cautions-twice", "if (at <= last) return false;", "if (at < last || at < 0) return false;", "status-cautions-twice"],
        ["cautions-known", "if (at <= last) return false;", "if (at < last) return false;", "status-cautions-cause"],
        ["home-type", 'typeof message.settings.home !== "string"', "false", "home-type"],
        ["home-control", "/^[^\\x00-\\x1f\\x7f]{0,4096}$/", "/^[^]{0,4096}$/", "home-control"],
        ["home-size", "/^[^\\x00-\\x1f\\x7f]{0,4096}$/", "/^[^\\x00-\\x1f\\x7f]*$/", "home-size"],
        ["type", 'fail("type");', 'break;', "type"],
        ["state-direction", 'if (direction !== "daemon") fail("direction-state");', 'if (false) fail("direction-state");', "state-direction"],
        ["state-seq", 'if (!Number.isSafeInteger(message.seq) || message.seq < 1) fail("sequence");', 'if (false) fail("sequence");', "state-seq"],
        ["state-regions", 'if (!Session.validate(message.state)) fail("state");', 'if (false) fail("state");', "state-regions"],
        ["state-gen", 'if (message.state.gen !== message.gen) fail("state-generation");', 'if (false) fail("state-generation");', "state-gen"],
        ["state-phase", 'if (message.phase !== Session.phaseOf(message.state)) fail("phase");', 'if (false) fail("phase");', "state-phase"],
        ["request-direction", 'if (direction !== "daemon") fail("direction-request");', 'if (false) fail("direction-request");', "request-direction"],
        ["reply-direction", 'if (direction !== "shell") fail("direction-reply");', 'if (false) fail("direction-reply");', "reply-direction"],
        ["request-id", 'if (!Number.isSafeInteger(message.id) || message.id < 1) fail("request-id");', 'if (false) fail("request-id");', "request-id", 2],
        ["input-ready-direction", 'if (direction !== "daemon") fail("direction-input-ready");', 'if (false) fail("direction-input-ready");', "input-ready-direction"],
        ["input-ready-command", 'fail("input-commands");', ' ;', "input-ready-command"],
        ["request-kind", 'fail("request-kind");', ';', "request-kind", 2],
        ["request-args", 'if (!requestArgs(message.kind, message.args)) fail("request-args");', 'if (false) fail("request-args");', "request-count"],
        ["request-arg-type", 'if (rule[i] === "text" ? !text(args[i]) : !Number.isSafeInteger(args[i])) return false;', ';', "request-integer"],
        ["request-text", 'value.length <= TEXT_MAX && value.indexOf("\\u0000") === -1', 'true', "request-text-size"],
        ["request-argv", 'value.length >= 1 && value.length <= ARGV_MAX && value.every(text)', 'true', "request-argv-size"],
        ["reply-answer", 'if (!printable(message.answer, 1, ANSWER_MAX)) fail("reply-answer");', 'if (false) fail("reply-answer");', "reply-answer-line"],
        ["reply-data", 'if (message.data !== null) fail("reply-data");', ';', "reply-data-refused"],
        ["entries-bound", 'message.data.entries.length > ENTRIES_MAX', 'false', "reply-entries-size"],
        ["entry-fields", 'if (!printable(value.id, 1, FIELD_MAX) || !printable(value.name, 0, FIELD_MAX)', 'if (false', "reply-entry-name"],
        ["entry-terminal", 'if (withTerminal && typeof value.terminal !== "boolean") fail("entry");', ';', "reply-entry-terminal"],
        ["entry-duplicate", 'if (Object.prototype.hasOwnProperty.call(seen, entry.id)) fail("entry-duplicate");', ';', "reply-entry-duplicate"],
        ["task-terminal", 'if (TASK_TERMINALS.indexOf(message.settings.taskTerminal) === -1) settingFail("taskTerminal");',
            'if (false) settingFail("taskTerminal");', "task-terminal"],
        ["cloud-vision", 'if (CLOUD_VISION.indexOf(message.settings.cloudVision) === -1) settingFail("cloudVision");',
            'if (false) settingFail("cloudVision");', "cloud-vision"],
        ["memory-notes", 'if (MEMORY_NOTES.indexOf(message.settings.memoryNotes) === -1) settingFail("memoryNotes");',
            'if (false) settingFail("memoryNotes");', "memory-notes-sometimes"],
        ["cloned-voice", 'if (typeof message.settings.clonedVoice !== "boolean") settingFail("clonedVoice");',
            'if (false) settingFail("clonedVoice");', "cloned-voice-type"],
        ["voice-provider", '!["local", "realtime", "gemini", "elevenlabs"].includes(message.settings.voiceProvider)', "false", "voice-provider"],
        ["live-account-type", 'typeof message.settings.voiceAccount !== "string"', "false", "live-account-type"],
        ["live-account-control", "/^[^\\x00-\\x1f\\x7f]{0,200}$/", "/^[^]{0,200}$/", "live-account-control", 2],
        ["live-account-size", "/^[^\\x00-\\x1f\\x7f]{0,200}$/", "/^[^\\x00-\\x1f\\x7f]*$/", "live-account-size", 2],
        ["private-windows-type", 'if (typeof message.settings.privateWindows !== "string"\n                || ', 'if (', "private-windows-type"],
        ["private-windows-control", "/^[^\\x00-\\x1f\\x7f]{0,1024}$/", "/^[^]{0,1024}$/", "private-windows-control"],
        ["private-windows-size", "/^[^\\x00-\\x1f\\x7f]{0,1024}$/", "/^[^\\x00-\\x1f\\x7f]*$/", "private-windows-size"],
        ["task-stop-id", 'if (!taskId(message.task)) fail("task-id");', 'if (false) fail("task-id");', "task-stop-id"],
        ["task-id-rule", "/^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$/.test(value)", "true", "task-stop-id"],
        ["tui-state-direction", 'if (direction !== "shell") fail("direction-tui-state");', 'if (false) fail("direction-tui-state");', "tui-state-direction"],
        ["tui-state-name", 'if (message.name !== "task") fail("tui-name");', 'if (false) fail("tui-name");', "tui-state-name"],
        ["tui-state-running", 'if (typeof message.running !== "boolean") fail("tui-running");', 'if (false) fail("tui-running");', "tui-state-running"],
        ["task-request-count", 'args.length === 1 && directory(args[0])', 'directory(args[0])', "task-request-args"],
        ["task-request-spec", 'args.length === 1 && directory(args[0])', 'args.length === 1', "task-request-spec"],
        ["tasks-direction", 'if (direction !== "daemon") fail("direction-tasks");', 'if (false) fail("direction-tasks");', "tasks-direction"],
        ["task-count", 'if (!Number.isSafeInteger(message.count) || message.count < 0) fail("task-count");', 'if (false) fail("task-count");', "task-count"],
        ["task-answer-direction", 'if (direction !== "daemon") fail("direction-task-answer");', 'if (false) fail("direction-task-answer");', "task-answer-direction"],
        ["task-answer-task", 'if (!taskId(message.task)) fail("answer-task-id");', 'if (false) fail("answer-task-id");', "task-answer-task"],
        ["task-answer-value", 'fail("task-answer");', ';', "task-answer-value"],
        ["dictation-text-max", "message.data.text.length > TEXT_MAX", "message.data.text.length > TEXT_MAX + 1", "dictation-text-long"],
        ["dictation-text-shape", 'keys(message.data, ["text"], "dictation-text");', "", "dictation-text-extra"],
        ["dictation-text-nul", 'message.data.text.indexOf("\\u0000") !== -1) fail("dictation-text");', 'false) fail("dictation-text");', "dictation-text-nul"],
        ["start-text-direction", 'if (direction !== "daemon") fail("direction-start-text");', "", "start-text-direction"],
        ["start-text-shape", 'keys(message, ["v", "type", "gen", "revision", "size"], "start-text");', "", "start-text-shape"],
        ["start-text-size-shape", 'keys(size, ["kind", "tokens", "layers"], "start-text");', "", "start-text-size-shape"],
        ["start-text-kind", 'if (size.kind !== "unreadable") fail("start-text-kind");', "", "start-text-kind"],
        ["start-text-total", "size.tokens < 0 || ", "", "start-text-total"],
        ["start-text-layer-order", "if (at <= last || ", "if (at < last || ", "start-text-layer-twice"],
        ["start-text-layer-name", "if (at <= last || ", "if (", "start-text-layer-name"],
        ["start-text-layer-tokens", " || layers[i].tokens < 0) return false;", ") return false;", "start-text-layer-tokens"],
        ["start-text-layer-shape", '|| Object.keys(layers[i]).sort().join(",") !== "layer,tokens"', "", "start-text-layer-shape"],
        ["replies-direction", 'if (direction !== "daemon") fail("direction-replies");', ";", "replies-direction"],
        ["replies-technical", "REPLY_TECHNICAL.indexOf(value.technical) !== -1 && ", "", "replies-technical"],
        ["replies-style", " && REPLY_STYLES.indexOf(value.style) !== -1", "", "replies-style"],
        ["replies-unread-values", 'return Object.keys(value).length === 1 && ["none", "reading", "unread"]', 'return ["none", "reading", "unread"]', "replies-unread-values"]
    ];
    for (const cause of ["input-silent", "unheard"])
        control("retired-audit-" + cause, '["key-refused", "voice-stopped"].indexOf(row.cause)',
            '["key-refused", "voice-stopped", "' + cause + '"].indexOf(row.cause)',
            logic => rejected(logic, cases.find(row => row[0] === "retired-audit-cause-" + cause)));
    for (const [name, needle, replacement, example, matches] of guards)
        control(name, needle, replacement, logic => rejected(logic, cases.find(row => row[0] === example)), matches);
    control("audit-fault-area", "!/^[a-z-]+=[a-z0-9-]{1,60}$/.test(row.cause)", "!/^(?:brain|net)=[a-z0-9-]{1,60}$/.test(row.cause)", faultRows);
    control("home-drift-long-home", '!homeIdentity(message.home)) fail("home-drift-home")', '!statusLine(message.home, 200)) fail("home-drift-home")', logic =>
        assert.doesNotThrow(() => logic.accept(JSON.stringify({ ...homeDrift, home: "~/" + "h".repeat(240) }), "daemon"), "a long home's drift reading"));
    control("voice-provider-gemini", '["local", "realtime", "gemini", "elevenlabs"]', '["local", "realtime", "elevenlabs"]', voiceProviders);
    control("voice-provider-elevenlabs", '["local", "realtime", "gemini", "elevenlabs"]', '["local", "realtime", "gemini"]', voiceProviders);
    control("memory-inbox-filter-bound", "size + next > MEMORY_INBOX_BYTES", "false", logic =>
        assert.equal(logic.memoryInboxEntries(Array(9).fill({ ...memoryEntry, text: "x".repeat(16 * 1024) })).length, 7));
    control("memory-inbox-filter-invalid", "if (!memoryEntryAccepted(entry)) continue;", "", logic =>
        assert.equal(logic.memoryInboxEntries([{ ...memoryEntry, problem: "other" }, memoryEntry]).length, 1));
    control("unsupported-echo", settingsKeys,
        "if (false) " + settingsKeys,
        logic => {
            for (const row of cases.filter(row => row[0].startsWith("echo-setting-"))) rejected(logic, row);
        });
    for (const kind of ["compositor.reveal", "run.detached", "desktop.launch", "tui.run"]) {
        const line = source.split("\n").find(row => row.includes('"' + kind + '": {'));
        control("locked-" + kind, line, line.replace("acts: true", "acts: false"), lockedRows);
    }
    control("locked-observed", 'return locked !== false && REQUESTS[kind].acts ? "refused: locked" : "";',
        'return REQUESTS[kind].acts && false ? "refused: locked" : "";', lockedRows);
    control("unlocked-allowed", 'return locked !== false && REQUESTS[kind].acts ? "refused: locked" : "";',
        'return REQUESTS[kind].acts ? "refused: locked" : "";', lockedRows);
    control("entries-hidden", 'entry.noDisplay === true) return null;', 'false) return null;',
        logic => assert.equal(logic.desktopEntries([shellEntry("hidden", { noDisplay: true })]).entries.length, 0));
    control("entries-bytes", 'if (size > ENTRIES_BYTES) break;', ';',
        logic => assert.equal(logic.desktopEntries(Array.from({ length: 512 }, (_, n) => shellEntry(String(n).padStart(3, "0") + "é".repeat(120),
            { name: "語".repeat(128), startupClass: "語".repeat(128) }))).complete, false));
    control("answer-line", 'var line = String(value).replace(/[\\x00-\\x1f\\x7f]/g, " ").slice(0, ANSWER_MAX);', 'var line = String(value);',
        logic => assert.equal(logic.answer("refused: a\nb"), "refused: a b"));
    control("ceiling", 'if (bytes(line) > MAX_LINE_BYTES) fail("line-too-long");', 'if (false) fail("line-too-long");',
        logic => assert.throws(() => logic.feed("", "a".repeat(262145)), { message: "jarvis: protocol=line-too-long" }));
    control("utf8", "count += 4;", "count += 1;",
        logic => assert.equal(logic.bytes("😀"), 4));
    control("framing", 'var parts = (tail + chunk).split("\\n");', 'var parts = chunk.split("\\n");',
        logic => assert.equal(logic.feed("one", "\n").lines[0], "one"));
    // The shell end of local-setup: Service.localSetup, the setup window's
    // ask. A daemon still starting may start its sidecar, so its ask waits
    // and reaches the daemon once it is ready; one that does not run is
    // refused, as it holds no sidecar.
    // The fresh copy holds the protocol's imports alone, no Service.qml.
    if (process.argv[2] !== "--fresh") {
        const serviceSource = fs.readFileSync(path.join(path.dirname(file), "Service.qml"), "utf8");
        // Run the service callbacks against the Session records the daemon
        // publishes. A duplex speech owner spans turns, unlike a chained
        // brain, so only the bound player can keep its marks after handoff.
        const handlers = ["screenStatus", "checkShow", "screenRequest"].map(name => {
            const found = serviceSource.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{[\\s\\S]*?^    \\}", "m"));
            assert.ok(found, name);
            return found[0];
        });
        const action = { kind: "running", gen: 3, tool: "screen.show", brain: show.op, cancellation: { kind: "available" } };
        const session = { gen: 3, stops: 0, gate: { kind: "up" }, fault: { kind: "none" }, approval: { kind: "none" },
            conversation: { kind: "active" }, visibility: { kind: "shown" }, capture: { kind: "closed" },
            engine: { kind: "chained" }, speech: { kind: "closed" }, turn: { kind: "thinking", gen: 3, op: show.op },
            action, playback: { kind: "idle" } };
        function service(state = session) {
            const replies = [];
            const view = { screen: { name: show.monitor }, screenFrame: (kind, done) => done("ok") };
            const root = { sessionState: state, showTask: null, showOwner: null, focusedOutput: show.monitor,
                bubbleWanted: true, childSerial: 1, lifetime: { kind: "ready" }, child: { running: true }, destroying: false,
                shell: { settings: { skydive: true, privateWindows: "" } }, lockObservation: () => false,
                bubbles: [view], replies, reply: (message, result) => replies.push(result.answer) };
            vm.runInNewContext("(function() { with(root) { " + handlers.join("\n")
                + "\nObject.assign(root, { screenStatus, checkShow, screenRequest }); } })()", { root });
            const card = root.screenStatus({ gen: 3, screenTask: show });
            assert.equal(JSON.stringify(card), JSON.stringify({ name: show.name, phase: show.phase, sharedWith: show.sharedWith }));
            assert.equal(root.showTask, show);
            return root;
        }
        for (const kind of ["screen.ready", "screen.blank", "screen.restore"]) {
            const root = service();
            const ask = { gen: 3, kind, args: [show.monitor] };
            root.screenRequest(ask);
            root.screenRequest({ ...ask, gen: 2 });
            root.screenRequest({ ...ask, args: ["DP-2"] });
            root.sessionState = { ...session, capture: { kind: "open" } };
            root.screenRequest(ask);
            assert.deepEqual(root.replies, ["ok", ...Array(3).fill("refused: screen=inactive")]);
        }
        for (const duplex of [false, true]) {
            const state = duplex ? { ...session, engine: { kind: "duplex" }, speech: { kind: "open", op: 5, reply: { kind: "none" } } } : session;
            const source = duplex ? state.speech.op : show.op;
            const root = service(state);
            root.screenStatus({ gen: 3, screenTask: report });
            const waiting = { kind: "waiting", source };
            root.sessionState = { ...state, turn: { kind: "none" }, action: { kind: "none" },
                ...(duplex ? { speech: { ...state.speech, reply: waiting } } : { playback: { kind: "flushing", reply: waiting } }) };
            root.checkShow();
            assert.equal(root.showTask, report);
            const player = { kind: "playing", source, op: 12 };
            root.sessionState = { ...state, playback: player };
            root.checkShow();
            assert.equal(root.showTask, report);
            root.sessionState = { ...state, playback: { ...player, op: 13 } };
            root.checkShow();
            assert.equal(root.showTask, null, "a new player cannot inherit the drawing");
        }
        for (const change of [{ stops: 1 }, { gen: 4 }, { conversation: { kind: "ended" } },
            { visibility: { kind: "hidden" } }, { gate: { kind: "down", reason: "locked" } }]) {
            const root = service();
            root.screenStatus({ gen: 3, screenTask: report });
            root.sessionState = { ...session, ...change };
            root.checkShow();
            assert.equal(root.showTask, null);
            root.screenStatus({ gen: 3, screenTask: report });
            assert.equal(root.showTask, null, "a late report cannot revive the marks");
        }
        function localSetupAsk(source) {
            const ask = source.match(/^    function localSetup\(step\) \{\n[\s\S]*?^    \}/m);
            const ready = source.match(/^    onLifetimeChanged: (.*)$/m);
            assert.ok(ask && ready, "the service's local-setup ask");
            for (const [label, lifetime, running, answer, told] of [
                ["ready", "ready", true, "waiting", [true]],
                ["starting", "starting", true, "waiting", []],
                ["stopped", "stopped", false, "refused: jarvis=not-running", []]
            ]) {
                const root = { localSetupRunning: true, localSetupRelease: "none", localSetupChild: -1, childSerial: 1, cause: "",
                    lifetime: { kind: lifetime }, child: { running }, sent: [] };
                root.sendLocalSetup = value => { root.sent.push(value); root.localSetupChild = root.childSerial; return true; };
                const run = code => vm.runInNewContext("(function() { with(root) { " + code + " } }).call(root)", { root });
                assert.equal(run("return (" + ask[0] + ")('begin');"), answer, label);
                assert.deepEqual(root.sent, told, label + ": told at once");
                if (lifetime === "starting") {
                    root.lifetime = { kind: "ready" };
                    run(ready[1]);
                    assert.deepEqual(root.sent, [true], label + ": told once ready");
                }
            }
        }
        localSetupAsk(serviceSource);
        {
            const needle = '        if (lifetime.kind === "ready") sendLocalSetup(true);\n        return "waiting";';
            assert.equal(serviceSource.split(needle).length - 1, 1, "local-setup ask control match");
            const refusing = serviceSource.replace(needle, '        if (lifetime.kind === "ready") sendLocalSetup(true);\n        else return "refused: jarvis=not-running";\n        return "waiting";');
            assert.throws(() => localSetupAsk(refusing), assert.AssertionError, "a refused starting daemon must turn red");
            controls++;
        }
    }
} finally { fs.rmSync(root, { recursive: true, force: true }); }

// Replies accepts only the setting's choices and binds an effective value
// to the reading it accompanies. Neither command output nor paths cross.
{
    const press = { ...intent, intent: "reply-set", home: replies.home };
    for (const [key, choices] of [["technical", ["off", "on"]], ["style", ["concise", "friendly", "fun"]]])
        for (const value of choices)
            assert.equal(Protocol.accept(changed(press, { key, value }), "shell").value, value);
    for (const fields of [{ key: "technical", value: "fun" }, { key: "style", value: "on" },
        { key: "PATH", value: "off" }, { key: "technical", value: "on", home: "" }])
        assert.throws(() => Protocol.accept(changed(press, fields), "shell"), /protocol=reply-set/);

    const saved = { kind: "saved", key: "style", written: "fun", value: "concise", layer: "private-file" };
    for (const write of [saved, { kind: "saving", key: "technical" }, { kind: "refused", key: "style", cause: "unread-after-write" }])
        assert.deepEqual(JSON.parse(JSON.stringify(Protocol.accept(changed(replies, { write }), "daemon").write)), write);
    for (const write of [{ ...saved, layer: "environment" }, { ...saved, value: "friendly" }, { ...saved, written: "on" },
        { ...saved, file: "private-path" }, { kind: "refused", key: "style", cause: "private-path" }])
        assert.throws(() => Protocol.accept(changed(replies, { write }), "daemon"), /protocol=reply-write/);
}
console.log("test-jarvis-protocol: ok cases=" + cases.length + " controls=" + controls);
