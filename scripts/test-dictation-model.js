#!/usr/bin/env node
// Event sequences for the `dictation` capability's decisions,
// shell/Core/DictationModel.js, the code the core runs over its
// `voxtype daemon` child. One table: each row is a list of events, a `|`
// that marks where the row starts to read effects, and what the model and
// the effects after the mark must be. An event is its function's name and
// arguments; start, stop, cancel and restart carry the answer they must
// give last. Expected values are written by hand. Controls edit a copy of
// the module, one rule each, and require this suite to fail.
"use strict";
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "Core", "DictationModel.js");
const DIR = "/run/user/1000/vgshell/dictation";
const MODEL_NAME = "parakeet-tdt-0.6b-v3-Q8_0.gguf";
const VERSION = ["ran", "probe", 0, "voxtype 2.0.0\n"];
// Only the startup read includes model and backend.
const line = alt => JSON.stringify({ alt });
const extended = changes => ["ran", "readiness", 0, JSON.stringify({ alt: "idle", model: MODEL_NAME, backend: "Native CPU (AVX2)", dictation: { ready: true }, ...changes })];
const LIVE = [["status", line("idle")], extended({})];
// Inventory.daemon_pid is independent of the readiness word and variant.
const inventory = pid => JSON.stringify({ daemon_pid: pid, running_variant: null }) + "\n";
const PROBE = [VERSION, ["ran", "inventory", 0, inventory(null)]];
const FOREIGN = [VERSION, ["ran", "inventory", 0, inventory(42)]];
const PROBE_RUN = "run:voxtype --version";
const CONFIG = [
    ["ran", "audio.max_duration_secs", 0, "210\n"],
    ["ran", "engine", 0, "parakeet\n"],
    ["ran", "output.mode", 0, "paste\n"],
    ["ran", "output.auto_submit", 0, "true\n"],
    ["ran", "text.smart_auto_submit", 0, "false\n"],
    ["ran", "audio.feedback.enabled", 0, "true\n"]
];
const MODEL = ["ran", "model", 0, MODEL_NAME + "\n"];
const MODELS = JSON.stringify({ engines: { parakeet: { models: [{ name: MODEL_NAME, installed: true }] } } });
const ENGINES = '[{"name":"parakeet","compiled":true}]';
const REPORT = {
    schema: 1, current: { engine: "parakeet", model: MODEL_NAME, format: "gguf" },
    offers: [{ id: "parakeet-ultra", kind: "model", engine: "parakeet", model: "parakeet-ultra-Q8_0.gguf" }],
    removal_notice: null,
    profile_offers: [{ profile: "old", removal_notice: { version: "2.0" } }]
};
const migrate = report => ["ran", "migrate", 0, JSON.stringify(report)];
const SETUP = [MODEL, migrate(REPORT), ["ran", "models", 0, MODELS], ["ran", "engines", 0, ENGINES]];
const DIRECTORY = ["ran", "directory", 0, ""];
const OLD_NAME = "parakeet-tdt-0.6b-v3";
const FORMAT = { id: "format-gguf", kind: "format", engine: "parakeet", model: MODEL_NAME, download_bytes: 739508576 };
const REMOVED = {
    schema: 1, current: { engine: "parakeet", model: OLD_NAME, format: "onnx" },
    offers: [REPORT.offers[0], FORMAT],
    removal_notice: { version: "2.0", message: "removed", pin_command: "hold" }
};
const blocked = report => [
    ["lease", "a"], ...PROBE, ...CONFIG, ["ran", "model", 0, report.current.model], migrate(report),
    ["ran", "models", 0, JSON.stringify({ engines: { parakeet: { models: [{ name: report.current.model, installed: true }] } } })]
];
// The start steps pass and the follower prints idle; holder `a` leases
// first for READY.
const STARTED = [...PROBE, ...CONFIG, ...SETUP, DIRECTORY, ...LIVE];
const READY = [["lease", "a"], ...STARTED];
// A ready daemon that ends on its own, waits out its retry and reads ready.
const CRASH = [["exited", 1], ["deadline"], ...STARTED];
const BOTH = [...READY, ["lease", "b"]];
const TEXT_START = "run:voxtype record start --file=" + DIR + "/1.txt --no-auto-submit --no-smart-auto-submit --no-osd --no-feedback";
const TYPE_START = "run:voxtype record start --auto-submit --no-smart-auto-submit --paste";
const REMOVE = "run:rm -f -- " + DIR + "/1.txt " + DIR + "/1.txt.done";
const WAIT = "run:voxtype record stop --wait --json --timeout 60";
const CANCEL = "run:voxtype record cancel";
// The one read of the daemon after a recording's last command, and its end.
const READ = "run:voxtype status --format json";
const read = alt => ["ran", "state", 0, line(alt) + "\n"];
const END = ["abort", "unfollow", "term", "timer=2000"];
// A text recording by `a` that the daemon took, and one it cancelled.
const TAKEN = [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""]];
const CANCELLED = [...TAKEN, ["cancel", "a", "ok"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""]];
const answer = (status, text) => JSON.stringify({ chars: text.length, message: null, status: status, text: text }) + "\n";
const TRANSCRIBING = [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"],
    ["ran", "stop", 0, ""], read("transcribing")];

const CASES = [
    ...[["server", false, false], ["sink", false, true], ["source", true, false]].map(([part, output, input]) =>
        ["a missing PipeWire " + part + " delays daemon launch",
            [["audio", output, input], ...READY.slice(0, -2)],
            { daemon: "starting", child: "none", timer: "audio" }, null]),
    ["PipeWire readiness resumes the waiting startup once",
        [["audio", false, false], ...READY.slice(0, -2), "|", ["audio", true, true], ["audio", true, true]],
        { daemon: "starting", child: "running", timer: "none" }, ["timer=0", "daemon", "follow"]],
    ["a missing audio server fails at the startup deadline without a child",
        [["audio", false, false], ...READY.slice(0, -2), "|", ["deadline"], ["audio", true, true]],
        { daemon: "failed", child: "none", timer: "none" }, ["log", "abort"]],
    ["the last holder release disarms the audio startup deadline",
        [["audio", false, false], ...READY.slice(0, -2), "|", ["release", "a"], ["audio", true, true]],
        { daemon: "absent", child: "none", timer: "none" }, ["abort", "timer=0"]],
    ["restart while waiting disarms that deadline before probing again",
        [["audio", false, false], ...READY.slice(0, -2), "|", ["restart", "ok"]],
        { daemon: "starting", child: "none", timer: "none" }, ["abort", "timer=0", PROBE_RUN]],
    ["a sink change during shutdown cannot overwrite the stop grace",
        [...READY, ["restart", "ok"], "|", ["audio", false, false], ["exited", 0]],
        { daemon: "starting", child: "none", timer: "none" }, ["timer=0", PROBE_RUN]],
    ["a ready daemon survives a transient null default without a restart",
        [...READY, "|", ["audio", false, false], ["audio", true, true]],
        { daemon: "ready", child: "running" }, []],
    ["recording refuses an absent default source without queuing commands",
        [...READY, ["audio", true, false], "|", ["start", "a", "type", "refused: dictation=audio-unavailable"]],
        { daemon: "ready", holder: "" }, []],
    ["a capture-only setup starts without a sink when feedback is off",
        [["audio", false, true], ["lease", "a"], ...PROBE, ...CONFIG.slice(0, -1), ["ran", "audio.feedback.enabled", 0, "false\n"], ...SETUP, "|", DIRECTORY],
        { daemon: "starting", child: "running" }, ["daemon", "follow"]],
    ["a daemon flood leaves one failed state without retrying",
        [...READY, "|", ["exited", 74], ["unfollowed", 74]],
        { daemon: "failed", child: "none" }, ["unfollow", "log", "abort"]],
    ["a follower flood fails once and stops the owned daemon",
        [...READY, "|", ["unfollowed", 74], ["unfollowed", 74]],
        { daemon: "failed", child: "stopping" }, ["log", ...END]],
    ["a command flood fails the daemon and retires pending commands",
        [...READY, ["start", "a", "type", "ok"], "|", ["ran", "start", 74, ""]],
        { daemon: "failed", child: "stopping" }, ["log", ...END]],
    ["a text stop flood cancels before teardown and never returns a transcript",
        [...TAKEN, ["stop", "a", "ok"], "|", ["ran", "stop", 74, ""]],
        { daemon: "failed", child: "stopping", holder: "" }, ["log", "abort", CANCEL, "done:" + JSON.stringify({ kind: "failed", reason: "daemon-stream-overflow role=command" }), REMOVE, "timer=2000"]],
    ["a refused non-idle start queues a fresh status read",
        [...TRANSCRIBING, "|", ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"]],
        { holder: "", phase: "unread" }, [READ]],
    ["a refused stale start reads the engine and resets idle without starting",
        [...TRANSCRIBING, ["status", line("")], "|", ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], read("idle")],
        { holder: "", phase: "idle" }, [READ]],
    ["the next press after stale recovery records normally",
        [...TRANSCRIBING, ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], read("idle"), "|", ["start", "a", "type", "ok"]],
        { holder: "a", mode: "type" }, [TYPE_START]],
    ...["transcribing", "recording", "streaming"].map(alt =>
        ["a fresh progressing engine remains refused: " + alt,
            [...TRANSCRIBING, "|", ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], read(alt)],
            { holder: "", phase: alt === "streaming" ? "recording" : alt }, [READ]]),
    ["repeated recovery presses share the pending read and start nothing",
        [...TRANSCRIBING, "|", ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"],
            ["start", "a", "type", "refused: dictation=engine-busy state=unread"], read("idle")],
        { holder: "", phase: "idle" }, [READ]],
    ["recovery read failure fails the daemon and clears the stale display phase",
        [...TRANSCRIBING, ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], "|", ["ran", "state", 1, ""]],
        { daemon: "failed", holder: "", phase: "idle" }, ["log", ...END]],
    ...["", "stopped"].map(alt =>
        ["recovery cannot use an unread or absent engine state: " + alt,
            [...TRANSCRIBING, ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], "|", read(alt)],
            { daemon: "failed", holder: "", phase: "idle" }, ["log", ...END]]),
    ["recovery cannot touch another plugin's recording",
        [...BOTH, ["start", "b", "text", "ok"], ["ran", "start", 0, ""], ["status", line("transcribing")], "|",
            ["start", "a", "type", "refused: dictation=busy holder=b"]],
        { holder: "b", mode: "text", phase: "transcribing" }, []],
    ["a cancelled stop's late result is discarded before a fresh attempt can start",
        [...BOTH, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], ["release", "a"], "|",
            ["start", "b", "text", "refused: dictation=engine-busy state=unread"], ["ran", "stop", 0, answer("ok", "cancelled words")],
            ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("idle"), ["start", "b", "text", "ok"]],
        { holder: "b", mode: "text" }, [READ, "timer=209000", TEXT_START.replace("/1.txt", "/2.txt")]],
    ["a lease checks the version before any other command",
        ["|", ["lease", "a"]],
        { daemon: "starting", child: "none" }, [PROBE_RUN]],
    ["an outdated tool offers Update before inventory or config",
        [["lease", "a"], "|", ["ran", "probe", 0, "voxtype 1.4.5\n"], ["start", "a", "type", "refused: dictation=daemon-absent"]],
        { daemon: "absent", child: "none", setup: { engine: "", model: "", version: "voxtype 1.4.5", compiled: false, installed: false, update: true } }, []],
    ["an unreadable version admits no child",
        [["lease", "a"], "|", ["ran", "probe", 0, "voxtype\n"]],
        { daemon: "failed", child: "none", setup: null }, ["log", "abort"]],
    ...[
        ["exact format offer", REMOVED, "migration"],
        ["cached target", { ...REMOVED, offers: [{ ...FORMAT, download_bytes: 0 }] }, "migration"],
        ["other source", { ...REMOVED, current: { ...REMOVED.current, model: "parakeet-tdt-0.6b-v2" } }, "retired"],
        ["other target", { ...REMOVED, offers: [{ ...FORMAT, model: "parakeet-ultra-Q8_0.gguf" }] }, "retired"],
        ["larger download", { ...REMOVED, offers: [{ ...FORMAT, download_bytes: 740363168 }] }, "retired"],
        ["ordinary offer only", { ...REMOVED, offers: REPORT.offers }, "retired"]
    ].map(([label, report, flag]) => [
        label + " blocks even an installed model",
        [...blocked(report), "|", SETUP[3], ["start", "a", "text", "refused: dictation=daemon-absent"]],
        { daemon: "absent", child: "none", setup: { engine: "parakeet", model: report.current.model, version: "voxtype 2.0.0", compiled: true, installed: true, [flag]: true } }, []
    ]),
    ["a successful migration rereads setup and starts the new model",
        [...blocked(REMOVED), SETUP[3], ["restart", "ok"], ...STARTED],
        { daemon: "ready", child: "running", model: MODEL_NAME, setup: { engine: "parakeet", model: MODEL_NAME, version: "voxtype 2.0.0", compiled: true, installed: true } }, null],
    ["an edit while blocked retires the old offer",
        [...blocked(REMOVED), SETUP[3], "|", ["changed"]],
        { daemon: "starting", child: "none", setup: null }, ["abort", PROBE_RUN]],
    ...[
        ["ran", "migrate", 1, ""], ["ran", "migrate", 0, "bad-json"], migrate({}),
        migrate({ ...REPORT, removal_notice: undefined }), migrate({ ...REPORT, removal_notice: {} }),
        migrate({ ...REPORT, offers: [null] }), migrate(REMOVED)
    ].map(event => [
        "unreadable or stale migration report blocks startup",
        [["lease", "a"], ...PROBE, ...CONFIG, MODEL, "|", event],
        { daemon: "failed", child: "none", setup: null }, ["log", "abort"]
    ]),
    ["an edit during the migration read restarts before publishing the old result",
        [["lease", "a"], ...PROBE, ...CONFIG, MODEL, ["changed"], "|", migrate(REMOVED)],
        { daemon: "starting", child: "none", setup: null }, [PROBE_RUN]],
    ["the probe's explicit null reads the config, one key at a time",
        [["lease", "a"], VERSION, "|", PROBE[1], CONFIG[0]],
        { daemon: "starting", child: "none" }, ["run:voxtype config get audio.max_duration_secs", "run:voxtype config get engine"]],
    ["the directory step starts the daemon and its follower",
        [["lease", "a"], ...PROBE, ...CONFIG, ...SETUP, "|", DIRECTORY],
        { daemon: "starting", child: "running" }, ["daemon", "follow"]],
    ["the follower alone cannot admit a recording",
        [...READY.slice(0, -2), "|", ["status", line("idle")], ["start", "a", "type", "refused: dictation=daemon-starting"]],
        { daemon: "starting", backend: "" }, ["run:voxtype status --extended --format json"]],
    ...[
        ["not ready", extended({ dictation: { ready: false } }), true],
        ["missing readiness", extended({ dictation: undefined }), true],
        ["failed preload", extended({ tooltip: "Voxtype is running, but the model failed to load. Run: voxtype doctor" }), true],
        ["stopped", extended({ alt: "stopped" }), false],
        ["different model", extended({ model: OLD_NAME }), false],
        ["failed status command", ["ran", "readiness", 1, ""], false]
    ].map(([label, event, loadFailed]) => [
        label + " after idle stops the child",
        [...READY.slice(0, -1), "|", event],
        { daemon: "failed", child: "stopping", backend: "", setup: {
            engine: "parakeet", model: MODEL_NAME, version: "voxtype 2.0.0", compiled: true, installed: true,
            ...(loadFailed ? { loadFailed: true } : {})
        } }, ["log", ...END]
    ]),
    ["retry clears the failed load before reading the new model",
        [...READY.slice(0, -1), extended({ dictation: { ready: false } }), ["exited", 0], "|", ["start", "a", "type", "refused: dictation=daemon-starting"]],
        { daemon: "starting", setup: null, holder: "" }, ["abort", PROBE_RUN]],
    ["a newer follower word survives the startup read",
        [...READY.slice(0, -1), "|", ["status", line("transcribing")], extended({})],
        { daemon: "ready", phase: "transcribing", backend: "Native CPU (AVX2)" }, []],
    ["an edit during preload restarts on the child's exit even if the old model failed",
        [...READY.slice(0, -1), ["changed"], "|", extended({ dictation: { ready: false } }), ["exited", 0]],
        { daemon: "starting", child: "none", setup: null }, [...END, "timer=0", PROBE_RUN]],
    ["the extended read supplies the backend after the follower reports idle",
        [...READY],
        { daemon: "ready", phase: "idle", holder: "", engine: "parakeet", model: MODEL_NAME, device: "default", backend: "Native CPU (AVX2)" }, null],
    ["the follower's stopped, printed before the daemon holds its lock, is not ready",
        [["lease", "a"], ...PROBE, ...CONFIG, ...SETUP, DIRECTORY, ["status", line("stopped")]],
        { daemon: "starting" }, null],
    ["a second lease starts nothing",
        [...READY, "|", ["lease", "b"]],
        { daemon: "ready", holders: ["a", "b"] }, []],
    ["a release that leaves a holder keeps the daemon",
        [...BOTH, "|", ["release", "a"]],
        { daemon: "ready", child: "running", holders: ["b"] }, []],
    ["the last release stops the daemon and its follower",
        [...BOTH, ["release", "a"], "|", ["release", "b"]],
        { daemon: "absent", child: "stopping", holders: [] }, END],
    ["a daemon that outlives its grace is killed",
        [...READY, ["release", "a"], "|", ["deadline"]],
        { daemon: "absent", child: "stopping" }, ["kill"]],
    ["with no holder the ended daemon starts nothing",
        [...READY, ["release", "a"], "|", ["exited", 0]],
        { daemon: "absent", child: "none" }, ["timer=0"]],
    ["a lease taken while the daemon ends probes again from its exit",
        [...READY, ["release", "a"], ["lease", "b"], "|", ["exited", 0]],
        { daemon: "starting", child: "none" }, ["timer=0", PROBE_RUN]],
    ["a daemon that answers the probe reads elsewhere and starts nothing",
        [["lease", "a"], ...FOREIGN, ...CONFIG, ...SETUP.slice(0, -1), "|", SETUP[3], ["start", "a", "type", "refused: dictation=daemon-elsewhere"]],
        { daemon: "elsewhere", child: "none" }, []],
    ["foreign liveness survives stopped readiness and prevents cleanup and launch",
        [["lease", "a"], ...FOREIGN, ["status", line("stopped")], ...CONFIG, ...SETUP.slice(0, -1), "|", SETUP[3]],
        { daemon: "elsewhere", child: "none", setup: { engine: "parakeet", model: MODEL_NAME, version: "voxtype 2.0.0", compiled: true, installed: true } }, []],
    ["a foreign daemon followed by unreadable setup returns failure without cleanup or launch",
        [["lease", "a"], ...FOREIGN, "|", ["ran", "audio.max_duration_secs", 1, ""]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ...["", "bad-json", "null", "[]", "{}", '{"daemon_pid":"42"}', '{"daemon_pid":false}', '{"daemon_pid":0}', '{"daemon_pid":1}', '{"daemon_pid":-2}', '{"daemon_pid":2.5}', '{"daemon_pid":2147483648}'].map(out =>
        ["unreadable public liveness fails without cleanup or launch: " + out,
            [["lease", "a"], VERSION, "|", ["ran", "inventory", 0, out]],
            { daemon: "failed", child: "none" }, ["log", "abort"]]),
    ["a liveness process that did not start fails without cleanup or launch",
        [["lease", "a"], VERSION, "|", ["ran", "inventory", null, ""]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["a probe that fails reads failed and starts nothing",
        [["lease", "a"], "|", ["ran", "probe", 1, ""]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["a cap the config does not state fails the start",
        [["lease", "a"], ...PROBE, ["ran", "audio.max_duration_secs", 0, "null\n"], CONFIG[1], CONFIG[2], CONFIG[3], CONFIG[4], "|", CONFIG[5]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["an output mode outside voxtype's set fails the start",
        [["lease", "a"], ...PROBE, CONFIG[0], CONFIG[1], ["ran", "output.mode", 0, "weird\n"], CONFIG[3], CONFIG[4], "|", CONFIG[5]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["an auto-submit value outside true and false fails the start",
        [["lease", "a"], ...PROBE, CONFIG[0], CONFIG[1], CONFIG[2], ["ran", "output.auto_submit", 0, "maybe\n"], CONFIG[4], "|", CONFIG[5]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["a smart auto-submit value outside true and false fails the start",
        [["lease", "a"], ...PROBE, CONFIG[0], CONFIG[1], CONFIG[2], CONFIG[3], ["ran", "text.smart_auto_submit", 0, "maybe\n"], "|", CONFIG[5]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["a daemon that ends on its own while ready reads failed and arms the first retry",
        [...READY, "|", ["exited", 1]],
        { daemon: "failed", child: "none", timer: "retry" }, ["unfollow", "log", "abort", "timer=2000"]],
    ["a user start while the retry waits restarts at once and disarms it",
        [...READY, ["exited", 1], "|", ["start", "a", "type", "refused: dictation=daemon-starting"]],
        { daemon: "starting", child: "none", holder: "", timer: "none" }, ["abort", "timer=0", PROBE_RUN]],
    ["a repaired tool reaches ready without accepting the refused recording",
        [...READY, ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], ...PROBE, ...CONFIG, ...SETUP,
            DIRECTORY, LIVE[0], "|", LIVE[1]],
        { daemon: "ready", child: "running", holder: "", mode: "" }, []],
    ["a fresh type start after repair keeps its requested mode",
        [...READY, ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], ...PROBE, ...CONFIG, ...SETUP,
            DIRECTORY, ...LIVE, "|", ["start", "a", "type", "ok"]],
        { daemon: "ready", holder: "a", mode: "type" }, [TYPE_START]],
    ["pending user starts preserve holders without duplicate startup or recording effects",
        [...READY, ["lease", "b"], ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], "|",
            ["start", "b", "type", "refused: dictation=daemon-starting"], ["start", "a", "text", "refused: dictation=daemon-starting"]],
        { daemon: "starting", child: "none", holders: ["a", "b"], holder: "", mode: "" }, []],
    ["release of the retrying holder leaves no recording intent for another holder",
        [...READY, ["lease", "b"], ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], ["release", "a"],
            ...PROBE, ...CONFIG, ...SETUP, DIRECTORY, LIVE[0], "|", LIVE[1]],
        { daemon: "ready", holders: ["b"], holder: "", mode: "" }, []],
    ["continuing tool failure stays typed and launches nothing",
        [...READY, ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], "|", ["ran", "probe", 1, ""],
            ["start", "a", "text", "refused: dictation=daemon-starting"], ["ran", "probe", 1, ""]],
        { daemon: "failed", child: "none", holder: "" }, ["log", "abort", "abort", PROBE_RUN, "log", "abort"]],
    ["continuing missing engine keeps its typed setup refusal on recovery",
        [...READY, ["exited", 1], ["start", "a", "text", "refused: dictation=daemon-starting"], ...PROBE, ...CONFIG, ...SETUP.slice(0, -1), "|",
            ["ran", "engines", 0, '[{"name":"parakeet","compiled":false}]'], ["start", "a", "text", "refused: dictation=daemon-absent"]],
        { daemon: "absent", child: "none", holder: "" }, []],
    ["an invalid mode cannot restart a failed daemon",
        [...READY, ["exited", 1], "|", ["start", "a", "paste", 'refused: dictation=mode value="paste"']],
        { daemon: "failed", child: "none" }, []],
    ["a start before the daemon is ready is refused",
        [["lease", "a"], "|", ["start", "a", "text", "refused: dictation=daemon-starting"]],
        { daemon: "starting", holder: "" }, []],
    ["a mode that is neither type nor text is refused",
        [...READY, "|", ["start", "a", "paste", "refused: dictation=mode value=\"paste\""]],
        { holder: "" }, []],
    ["mode type keeps voxtype's configured output and feedback",
        [...READY, "|", ["start", "a", "type", "ok"]],
        { holder: "a", mode: "type" }, [TYPE_START]],
    ["a start after a killed daemon reads starting until the new daemon's own word",
        [["lease", "a"], ...PROBE, ...CONFIG, ...SETUP, DIRECTORY, ["status", line("stopped")], "|",
            ["start", "a", "type", "refused: dictation=daemon-starting"], ...LIVE],
        { daemon: "ready", phase: "idle", holder: "" }, ["run:voxtype status --extended --format json"]],
    ["a type start after a killed text recording passes the configured output",
        [...TAKEN, ["exited", null], ["restart", "ok"], ...PROBE, ...CONFIG, ...SETUP, DIRECTORY, ...LIVE, "|", ["start", "a", "type", "ok"]],
        { holder: "a", mode: "type" }, [TYPE_START]],
    ["a type start names the other configured values: file output, no auto-submit, smart auto-submit",
        [["lease", "a"], ...PROBE, CONFIG[0], CONFIG[1], ["ran", "output.mode", 0, "file\n"], ["ran", "output.auto_submit", 0, "false\n"],
            ["ran", "text.smart_auto_submit", 0, "true\n"], CONFIG[5], ...SETUP, DIRECTORY, ...LIVE, "|", ["start", "a", "type", "ok"]],
        { holder: "a", mode: "type" }, ["run:voxtype record start --no-auto-submit --smart-auto-submit --file"]],
    ["mode text suppresses feedback, records to a file and arms the cancel a second before the cap",
        [...READY, "|", ["start", "a", "text", "ok"]],
        { holder: "a", mode: "text" }, ["timer=209000", TEXT_START]],
    ["a second holder's start answers busy and names the holder",
        [...BOTH, ["start", "a", "text", "ok"], "|", ["start", "b", "type", "refused: dictation=busy holder=a"]],
        { holder: "a", mode: "text" }, []],
    ["a stop or a cancel by another holder is refused",
        [...BOTH, ["start", "a", "text", "ok"], "|", ["stop", "b", "refused: dictation=not-holder holder=a"], ["cancel", "b", "refused: dictation=not-holder holder=a"]],
        { holder: "a" }, []],
    ["a stop with no recording is refused",
        [...READY, "|", ["stop", "a", "refused: dictation=idle"]],
        { holder: "" }, []],
    ["a text stop waits for the transcript, hands it over and removes the file",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["status", line("recording")], "|", ["stop", "a", "ok"], ["ran", "stop", 0, answer("ok", "hello there")]],
        { holder: "", phase: "unread" }, ["timer=0", WAIT, "done:" + JSON.stringify({ kind: "text", text: "hello there" }), REMOVE, READ]],
    ["a second recording starts immediately after the first transcript's idle read",
        [...TAKEN, ["status", line("recording")], ["stop", "a", "ok"], ["status", line("transcribing")], "|",
            ["ran", "stop", 0, answer("ok", "first")], ["ran", "remove", 0, ""], read("idle"),
            ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["status", line("recording")],
            ["stop", "a", "ok"], ["ran", "stop", 0, answer("ok", "second")], ["ran", "remove", 0, ""], read("idle")],
        { holder: "", phase: "idle", model: MODEL_NAME, device: "default", backend: "Native CPU (AVX2)" },
        ["done:" + JSON.stringify({ kind: "text", text: "first" }), REMOVE, READ,
            "timer=209000", TEXT_START.replace("/1.txt", "/2.txt"), "check", "uncheck", "timer=0", WAIT,
            "done:" + JSON.stringify({ kind: "text", text: "second" }), REMOVE.replaceAll("/1.txt", "/2.txt"), READ]],
    ["an empty transcript is handed over as empty",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["ran", "stop", 3, answer("empty", "")]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "empty" }), REMOVE, READ]],
    ["an ok answer with no words is handed over as empty",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["ran", "stop", 0, answer("ok", " ")]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "empty" }), REMOVE, READ]],
    ["a stop that prints no answer is handed over as failed",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["ran", "stop", 1, ""]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "failed", reason: "stop code=1" }), CANCEL, REMOVE]],
    ["a stop that gave up is handed over as failed, and its transcription is cancelled before the file goes",
        [...TAKEN, ["stop", "a", "ok"], "|", ["ran", "stop", 4, answer("timeout", "")], ["ran", "cancel", 0, ""]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "failed", reason: "stop status=timeout" }), CANCEL, REMOVE, READ]],
    ["a type stop hands over typed once the stop ran",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], "|", ["stop", "a", "ok"], ["ran", "stop", 0, ""]],
        { holder: "" }, ["uncheck", "run:voxtype record stop", "done:" + JSON.stringify({ kind: "typed" }), READ]],
    ["a type stop that failed is handed over as failed",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["ran", "stop", 1, ""]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "failed", reason: "stop code=1" }), READ]],
    ["a transcript the daemon finished before the stop command ended is still handed over",
        [...TAKEN, ["stop", "a", "ok"], ["status", line("transcribing")], ["status", line("idle")], "|", ["ran", "stop", 0, answer("ok", "hello there")]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "text", text: "hello there" }), REMOVE, READ]],
    ["a stop asked before the start command ended is still answered",
        [...READY, ["start", "a", "text", "ok"], ["stop", "a", "ok"], ["ran", "start", 0, ""], "|", ["ran", "stop", 0, answer("ok", "hello there")]],
        { holder: "" }, ["done:" + JSON.stringify({ kind: "text", text: "hello there" }), REMOVE, READ]],
    ["a second stop while one waits is refused",
        [...READY, ["start", "a", "text", "ok"], ["stop", "a", "ok"], "|", ["stop", "a", "refused: dictation=stopping"]],
        { holder: "a" }, []],
    ["the next holder takes its turn once the daemon was read and the follower prints idle",
        [...BOTH, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], ["ran", "stop", 0, ""],
            ["start", "b", "text", "refused: dictation=engine-busy state=unread"], read("transcribing"),
            ["start", "b", "text", "refused: dictation=engine-busy state=transcribing"], ["status", line("idle")], read("idle"), "|", ["start", "b", "text", "ok"]],
        { holder: "b", phase: "idle" }, ["timer=209000", TEXT_START]],
    ["a start after a cancel waits for the cancelled recording's commands",
        [...READY, ["start", "a", "text", "ok"], ["cancel", "a", "ok"], "|", ["start", "a", "text", "refused: dictation=engine-busy state=unread"],
            ["ran", "start", 0, ""], ["status", line("recording")], ["ran", "cancel", 0, ""], ["status", line("idle")]],
        { holder: "", timer: "none", phase: "unread" }, [READ]],
    ["the start after that cancel is taken once the daemon was read idle",
        [...CANCELLED, read("idle"), "|", ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["status", line("recording")]],
        { holder: "a", timer: "cap", phase: "recording" }, ["timer=209000", TEXT_START.replace("/1.txt", "/2.txt"), "check", "uncheck"]],
    ["the cancelled recording's lines, late, leave a recording whose start command has not ended",
        [...CANCELLED, read("idle"), ["start", "a", "text", "ok"], "|", ["status", line("recording")], ["status", line("idle")]],
        { holder: "a", timer: "cap" }, []],
    ["a start the first recording's failed command belongs to is not the second's",
        [...READY, ["start", "a", "text", "ok"], ["cancel", "a", "ok"], "|", ["ran", "start", 1, ""]],
        { holder: "" }, []],
    ["a start command that ended 0 arms the start check",
        [...READY, ["start", "a", "text", "ok"], "|", ["ran", "start", 0, ""]],
        { holder: "a", phase: "idle" }, ["check"]],
    ["a stop disarms the check of a start the follower has not confirmed",
        [...READY, ["start", "a", "type", "ok"], "|", ["ran", "start", 0, ""], ["stop", "a", "ok"]],
        { holder: "a" }, ["check", "uncheck", "run:voxtype record stop"]],
    ["a follower recording before the start command ends needs no check",
        [...READY, ["start", "a", "type", "ok"], ["status", line("recording")], "|", ["ran", "start", 0, ""]],
        { holder: "a", phase: "recording" }, []],
    ["a start the daemon said nothing for is read once at the check, and its idle releases the holder for the next start",
        [...TAKEN, "|", ["checked"], read("idle"), ["start", "a", "text", "ok"]],
        { holder: "a", phase: "idle", timer: "cap" }, [READ, "timer=0", REMOVE, "timer=209000", TEXT_START.replace("/1.txt", "/2.txt")]],
    ["restart is taken once that read released the holder",
        [...TAKEN, ["checked"], read("idle"), "|", ["restart", "ok"]],
        { daemon: "starting", holder: "" }, END],
    ["the follower's recording disarms the check once and no check reads",
        [...TAKEN, "|", ["status", line("recording")], ["status", line("recording")], ["checked"]],
        { holder: "a", phase: "recording" }, ["uncheck"]],
    ["the check reads nothing under a stop",
        [...TAKEN, ["stop", "a", "ok"], "|", ["checked"]],
        { holder: "a" }, []],
    ["the check's idle read keeps a recording stopped while it ran",
        [...TAKEN, ["checked"], ["stop", "a", "ok"], "|", read("idle")],
        { holder: "a" }, []],
    ["a recording the check dropped that begins late is cancelled",
        [...TAKEN, ["checked"], read("idle"), "|", ["status", line("recording")]],
        { holder: "", phase: "unread" }, ["log", CANCEL]],
    ["the check's idle read keeps a recording word the follower printed while it ran",
        [...TAKEN, ["checked"], ["status", line("recording")], "|", read("idle")],
        { holder: "a", phase: "recording" }, []],
    ["a start taken after the check's drop ends its mark: a later recording by a caller outside the shell is not cancelled",
        [...TAKEN, ["checked"], read("idle"), ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["status", line("recording")], ["status", line("idle")],
            "|", ["status", line("recording")]],
        { holder: "", phase: "recording" }, []],
    ["a recording of the next daemon after the check's drop is not cancelled",
        [...TAKEN, ["checked"], read("idle"), ["restart", "ok"], ["exited", 0], ...PROBE, ...CONFIG, ...SETUP, DIRECTORY,
            ...LIVE, "|", ["status", line("recording")]],
        { daemon: "ready", holder: "", phase: "recording" }, []],
    ["the check's recording read keeps the recording",
        [...TAKEN, ["checked"], "|", read("recording")],
        { holder: "a", phase: "recording" }, []],
    ["a daemon that took the start signal and never recorded reads idle after the stop",
        [...TAKEN, ["stop", "a", "ok"], ["ran", "stop", 3, answer("empty", "")], ["ran", "remove", 0, ""], read("idle"), "|", ["start", "a", "type", "ok"]],
        { holder: "a", phase: "idle" }, [TYPE_START]],
    ["a stop the follower printed nothing for leaves the daemon's own word",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], ["ran", "stop", 0, ""], "|", read("transcribing"),
            ["start", "a", "type", "refused: dictation=engine-busy state=transcribing"], read("transcribing")],
        { holder: "", phase: "transcribing" }, [READ]],
    ["a state read that fails leaves no reader of the daemon, which fails",
        [...CANCELLED, "|", ["ran", "state", 1, ""]],
        { daemon: "failed", child: "stopping" }, ["log", ...END]],
    ["a state read that prints no status fails the daemon",
        [...CANCELLED, "|", ["ran", "state", 0, "not json\n"]],
        { daemon: "failed", child: "stopping" }, ["log", ...END]],
    ["a cancel discards the recording and its file",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], "|", ["cancel", "a", "ok"]],
        { holder: "" }, [CANCEL, "uncheck", "timer=0", REMOVE]],
    ["a release cancels that holder's recording and keeps the daemon",
        [...BOTH, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], "|", ["release", "a"]],
        { daemon: "ready", child: "running", holder: "", holders: ["b"] }, [CANCEL, "uncheck", "timer=0", REMOVE]],
    ["a release of the other holder leaves the recording",
        [...BOTH, ["start", "a", "text", "ok"], "|", ["release", "b"]],
        { holder: "a", holders: ["a"] }, []],
    ["a release while the stop waits drops its callback uncalled",
        [...BOTH, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["release", "a"], ["ran", "stop", 0, answer("ok", "late")]],
        { holder: "" }, [CANCEL, "forget", REMOVE]],
    ["the last release with a text recording cancels it ahead of the queue and keeps the daemon for the cancel",
        [...TAKEN, ["stop", "a", "ok"], "|", ["release", "a"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""]],
        { daemon: "absent", child: "stopping", holder: "", holders: [], timer: "drain" }, ["abort", CANCEL, "forget", REMOVE, "timer=2000", READ]],
    ["the daemon ends once it is read idle after that cancel",
        [...TAKEN, ["release", "a"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], "|", read("idle")],
        { daemon: "absent", child: "stopping", timer: "grace" }, END],
    ["a daemon read before it took that cancel ends at the follower's idle",
        [...TAKEN, ["release", "a"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("recording"), "|", ["status", line("idle")]],
        { daemon: "absent", child: "stopping", timer: "grace" }, END],
    ["the follower's idle before the cancel command ended does not end the daemon",
        [...TAKEN, ["status", line("recording")], ["release", "a"], "|", ["status", line("idle")]],
        { daemon: "absent", timer: "drain" }, []],
    ["a daemon that takes no cancel within the grace is ended",
        [...TAKEN, ["release", "a"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("recording"), "|", ["deadline"]],
        { daemon: "absent", child: "stopping", timer: "grace" }, ["log", ...END]],
    ["a daemon that ends while it takes the cancel leaves nothing to end",
        [...TAKEN, ["release", "a"], "|", ["exited", 0]],
        { daemon: "absent", child: "none", timer: "none" }, ["timer=0", "unfollow", "abort"]],
    ["a lease taken while the daemon takes the cancel probes again from its exit",
        [...TAKEN, ["release", "a"], ["lease", "b"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("idle"), "|", ["exited", 0]],
        { daemon: "starting", child: "none" }, ["timer=0", PROBE_RUN]],
    ["the last release with a type recording ends the daemon at once",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], "|", ["release", "a"]],
        { daemon: "absent", child: "stopping", holder: "", timer: "grace" }, [...END, "uncheck"]],
    ["a failed daemon that still runs takes the text recording's cancel before it ends",
        [...TAKEN, ["stop", "a", "ok"], "|", ["unfollowed"]],
        { daemon: "failed", child: "stopping", holder: "", timer: "drain" }, ["log", "abort", CANCEL, "done:" + JSON.stringify({ kind: "failed", reason: "daemon-follower-ended" }), REMOVE, "timer=2000"]],
    ["a restart while the failed daemon takes the cancel probes again from its exit",
        [...TAKEN, ["unfollowed"], ["restart", "ok"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("idle"), "|", ["exited", 0]],
        { daemon: "starting", child: "none" }, ["timer=0", PROBE_RUN]],
    ["a failed-state user start waits for the owned child's cancel and exit before liveness",
        [...TAKEN, ["unfollowed"], "|", ["start", "a", "text", "refused: dictation=daemon-starting"],
            ["start", "a", "type", "refused: dictation=daemon-starting"], ["ran", "cancel", 0, ""], ["ran", "remove", 0, ""], read("idle"), ["exited", 0]],
        { daemon: "starting", child: "none", holder: "" }, [READ, ...END, "timer=0", PROBE_RUN]],
    ["a failed-state user start waits for an owned child already stopping",
        [...READY, ["unfollowed"], "|", ["start", "a", "type", "refused: dictation=daemon-starting"],
            ["start", "a", "text", "refused: dictation=daemon-starting"], ["exited", 0]],
        { daemon: "starting", child: "none", holder: "" }, ["abort", "timer=0", PROBE_RUN]],
    ["the deadline cancels a text recording",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], "|", ["deadline"]],
        { holder: "" }, ["log", CANCEL, "uncheck", REMOVE]],
    ["a type recording arms no deadline",
        [...READY, "|", ["start", "a", "type", "ok"], ["ran", "start", 0, ""]],
        { holder: "a", timer: "none" }, [TYPE_START, "check"]],
    ["a recording the daemon ended on its own is over",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["status", line("recording")], ["status", line("transcribing")], "|", ["status", line("idle")]],
        { holder: "", phase: "idle" }, []],
    ["a start the daemon did not take is over",
        [...READY, ["start", "a", "text", "ok"], "|", ["ran", "start", 1, ""]],
        { holder: "", phase: "unread" }, ["timer=0", REMOVE, READ]],
    ["a config value that cannot be read fails the start",
        [["lease", "a"], ...PROBE, CONFIG[0], "|", ["ran", "engine", 1, ""]],
        { daemon: "failed", child: "none" }, ["log", "abort"]],
    ["an outside config change restarts a ready idle daemon once",
        [...READY, "|", ["changed"], ["changed"]],
        { daemon: "starting", child: "stopping" }, END],
    ["the daemon a config change restarted reads ready with no second restart",
        [...READY, ["changed"], ["changed"], ["exited", 0], ...STARTED.slice(0, -1), "|", extended({})],
        { daemon: "ready", child: "running" }, []],
    ["with no config change a recording's end restarts nothing",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["ran", "stop", 0, ""], read("idle")],
        { daemon: "ready", child: "running" }, ["done:" + JSON.stringify({ kind: "typed" }), READ]],
    ["a config change during a recording restarts once the daemon is read idle after it",
        [...READY, ["start", "a", "type", "ok"], ["ran", "start", 0, ""], "|", ["changed"], ["stop", "a", "ok"], ["ran", "stop", 0, ""],
            ["status", line("transcribing")], ["status", line("idle")], read("idle")],
        { daemon: "starting", child: "stopping", holder: "" }, ["uncheck", "run:voxtype record stop", "done:" + JSON.stringify({ kind: "typed" }), READ, ...END]],
    ["a config change during a text recording the daemon ended leaves its file removed before the restart",
        [...TAKEN, ["status", line("recording")], "|", ["changed"], ["status", line("idle")], ["ran", "remove", 0, ""]],
        { daemon: "starting", child: "stopping", holder: "" }, ["timer=0", REMOVE, ...END]],
    ["a config change during a text recording the start check dropped leaves its file removed before the restart",
        [...TAKEN, "|", ["changed"], ["checked"], read("idle"), ["ran", "remove", 0, ""]],
        { daemon: "starting", child: "stopping", holder: "" }, [READ, "timer=0", REMOVE, ...END]],
    ["a config change while a file removal is queued restarts once the removal ended",
        [...TAKEN, ["status", line("recording")], ["status", line("idle")], "|", ["changed"], ["ran", "remove", 0, ""]],
        { daemon: "starting", child: "stopping" }, END],
    ["a file removal an abort dropped holds no later config restart",
        [...TAKEN, ["status", line("recording")], ["status", line("idle")], ["restart", "ok"], ["exited", 0], ...STARTED, "|", ["changed"]],
        { daemon: "starting", child: "stopping" }, END],
    ["a config change while the start reads the config invalidates the old readings",
        [["lease", "a"], ...PROBE, CONFIG[0], ["changed"], "|", CONFIG[1]],
        { daemon: "starting", child: "none" }, [PROBE_RUN]],
    ["a config change before the start's probe ended is read by that start",
        [["lease", "a"], ["changed"], ...STARTED.slice(0, -1), "|", extended({})],
        { daemon: "ready", child: "running" }, []],
    ["the retry restarts the failed daemon from its probe",
        [...READY, ["exited", 1], "|", ["deadline"]],
        { daemon: "starting", child: "none", timer: "none" }, ["abort", PROBE_RUN]],
    ["a second end after a retry reached ready backs off longer",
        [...READY, ...CRASH, "|", ["exited", 1]],
        { daemon: "failed", child: "none", timer: "retry" }, ["unfollow", "log", "abort", "timer=4000"]],
    ["repeated ends stop at the bound and leave the daemon failed",
        [...READY, ...CRASH, ...CRASH, ...CRASH, "|", ["exited", 1]],
        { daemon: "failed", child: "none", timer: "none" }, ["unfollow", "log", "abort"]],
    ["after the bound a user start still restarts the failed daemon",
        [...READY, ...CRASH, ...CRASH, ...CRASH, ["exited", 1], "|", ["start", "a", "type", "refused: dictation=daemon-starting"]],
        { daemon: "starting", child: "none", holder: "" }, ["abort", PROBE_RUN]],
    ["a taken recording resets the backoff",
        [...READY, ...CRASH, ["start", "a", "type", "ok"], "|", ["exited", 1]],
        { daemon: "failed", child: "none", timer: "retry" }, ["unfollow", "log", "abort", "timer=2000"]],
    ["a daemon that ends before it reads ready fails without a retry",
        [["lease", "a"], ...STARTED.slice(0, -1), "|", ["exited", 1]],
        { daemon: "failed", child: "none", timer: "none" }, ["unfollow", "log", "abort"]],
    ["the last release disarms the retry",
        [...READY, ["exited", 1], "|", ["release", "a"]],
        { daemon: "absent", child: "none", timer: "none" }, ["abort", "timer=0"]],
    ["restart is refused while a recording runs",
        [...READY, ["start", "a", "type", "ok"], "|", ["restart", "refused: dictation=busy holder=a"]],
        { daemon: "ready", child: "running" }, []],
    ["restart ends the daemon and probes again from its exit",
        [...READY, "|", ["restart", "ok"], ["exited", 0]],
        { daemon: "starting", child: "none" }, [...END, "timer=0", PROBE_RUN]],
    ["restart reads a daemon elsewhere again",
        [["lease", "a"], ...FOREIGN, "|", ["restart", "ok"], ...PROBE],
        { daemon: "starting", child: "none" }, ["abort", PROBE_RUN, "run:voxtype info variants --json", "run:voxtype config get audio.max_duration_secs"]],
    ["a daemon that ends under a waiting stop hands over failed",
        [...READY, ["start", "a", "text", "ok"], ["ran", "start", 0, ""], ["stop", "a", "ok"], "|", ["exited", 1]],
        { daemon: "failed", holder: "" }, ["unfollow", "log", "abort", "done:" + JSON.stringify({ kind: "failed", reason: "daemon-ended code=1" }), REMOVE, "timer=2000"]],
    ["a follower that ends on its own fails the daemon",
        [...READY, "|", ["unfollowed"]],
        { daemon: "failed", child: "stopping" }, ["log", "abort", "unfollow", "term", "timer=2000"]],
    ["a line that is no status object is logged and changes nothing",
        [...READY, "|", ["status", "not json"]],
        { daemon: "ready", phase: "idle" }, ["log"]],
    ["voxtype's streaming is published as recording",
        [...READY, ["status", line("streaming")]],
        { phase: "recording" }, null],
    ["a line whose state is no word voxtype prints is logged and changes nothing",
        [...READY, ["status", line("recording")], "|", ["status", line("weird")]],
        { daemon: "ready", phase: "recording" }, ["log"]]
];

const word = e => e.kind === "run" ? "run:" + e.argv.join(" ") : e.kind === "timer" ? "timer=" + e.ms : e.kind === "done" ? "done:" + JSON.stringify(e.result) : e.kind;

// Runs EVENTS from the initial model: the last model, and the effects
// after the `|` mark.
function play(M, label, events) {
    let model = M.initial(DIR, true, true), seen = null;
    for (const event of events) {
        if (event === "|") {
            seen = [];
            continue;
        }
        const [name, ...args] = event;
        const answered = ["start", "stop", "cancel", "restart"].indexOf(name) !== -1;
        const step = M[name](model, ...(answered ? args.slice(0, -1) : args));
        if (answered) assert.equal(step.answer, args[args.length - 1], `${label}: ${name} answers`);
        model = step.model;
        if (seen !== null) seen.push(...step.effects);
    }
    return { model, seen };
}

function verify(M) {
    const { model: transcribing } = play(M, "completed stop", TRANSCRIBING);
    assert.equal(transcribing.recording, null);
    assert.equal(transcribing.pending, 0);
    assert.equal(M.state(transcribing).phase, "transcribing");
    const expiredCheck = M.checked(transcribing);
    assert.equal(expiredCheck.model, transcribing, "the start check preserves the model after a completed stop");
    assert.equal(expiredCheck.effects.length, 0, "the start check has no effects after a completed stop");

    // A quiet source can take voxtype's entire warmup (2.0.0
    // src/daemon.rs:800,2585-2594). Deliver the earlier event first.
    const warm = ["status", line("recording")];
    const check = [["checked"], read("idle")];
    const events = M.CHECK_MS <= 1500 ? [...check, warm] : [warm, ["checked"]];
    const { model: warmed, seen } = play(M, "quiet source", [...TAKEN, "|", ...events]);
    assert.equal(M.state(warmed).holder, "a", "the start check keeps a recording after device warmup");
    assert.equal(M.state(warmed).phase, "recording");
    assert.deepEqual(seen.map(word), ["uncheck"], "confirmed recording stops the check without reading or cancelling");
    for (const [value, expected] of [[null, "absent"], [2, "elsewhere"], [2147483647, "elsewhere"]])
        assert.equal(M.ownershipOf(inventory(value)), expected, "public liveness PID domain: " + value);
    for (const [label, events, want, effects] of CASES) {
        const played = play(M, label, events), model = played.model, seen = played.seen === null ? null : played.seen.map(word);
        const got = Object.assign({ timer: model.timer }, M.record(model), M.state(model));
        for (const key of Object.keys(want)) assert.deepEqual(JSON.parse(JSON.stringify(got[key])), want[key], `${label}: ${key}`);
        if (effects !== null) assert.deepEqual(seen, effects, `${label}: effects`);
    }
    for (const [label, models, engines, compiled, installed] of [
        ["missing engine", MODELS, '[{"name":"parakeet","compiled":false}]', false, true],
        ["missing model", MODELS.replace('"installed":true', '"installed":false'), ENGINES, true, false],
        ["both missing", MODELS.replace('"installed":true', '"installed":false'), '[{"name":"parakeet","compiled":false}]', false, false],
        ["unread models", "bad-json", ENGINES, true, false],
        ["unread engines", MODELS, "bad-json", false, true]
    ]) {
        let model = M.initial(DIR, true, true);
        const effects = [];
        for (const [name, ...args] of [["lease", "a"], ...PROBE, ...CONFIG, ...SETUP.slice(0, 2), ["ran", "models", 0, models], ["ran", "engines", 0, engines]]) {
            const step = M[name](model, ...args);
            model = step.model;
            effects.push(...step.effects);
        }
        assert.equal(effects.some(e => e.kind === "daemon" || e.kind === "follow" || e.tag === "directory"), false, label + ": no daemon, follower or directory write");
        assert.equal(model.child, "none", label + ": no child");
        assert.equal(model.daemon, "absent", label + ": absent daemon");
        const setup = JSON.parse(JSON.stringify(M.state(model).setup));
        assert.deepEqual(setup, { engine: "parakeet", model: MODEL_NAME, version: "voxtype 2.0.0", compiled, installed }, label + ": holders read the missing part");
        const held = M.state(model).setup;
        assert.notEqual(held, model.setup, label + ": setup is a copy");
        assert.equal(Object.isFrozen(held), true, label + ": setup is immutable");
        assert.equal(M.start(model, "a", "type").answer, "refused: dictation=daemon-absent", label + ": recording refused");
    }
    // The smoke rows read this keyed line from the shell's log.
    const bound = play(M, "the bound's reason", [...READY, ...CRASH, ...CRASH, ...CRASH, "|", ["exited", 1]]).seen.filter(e => e.kind === "log");
    assert.deepEqual(bound.map(e => e.line), ["dictation: daemon=failed reason=ended code=1"], "the daemon left failed at the bound logs its reason");
    assert.throws(() => M.release(M.initial(DIR, true, true), "a"), /release by a which holds none/, "a release with no lease is an error");
    assert.throws(() => M.start(M.initial(DIR, true, true), "a", "type"), /start by a which holds no lease/, "a start with no lease is an error");
    assert.deepEqual(Object.keys(JSON.parse(JSON.stringify(M.record(M.initial(DIR, true, true))))).sort(), ["child", "daemon", "holder", "holders", "mode"], "the lending record holds no path and no text");
}

// The extended follower can deliver transcribing after the post-stop
// idle read (VGS-2988 Home comparison). Exercise the shipped transport
// once against a finite child that reports the actual arguments it got.
function verifyFollower(scratch) {
    for (const name of ["pw-play", "voxtype"])
        fs.writeFileSync(path.join(scratch, name), '#!/bin/sh\nprintf "%s\\n" "$*"\n', { mode: 0o700 });
    const helper = path.join(__dirname, "..", "bin", "vgshell-dictation");
    // loads: bin/lib/voxtype.sh bin/lib/voxtype.py -- the follower transport invokes the supervisor through its shell library
    const argv = execFileSync(helper, ["follow"], {
        env: { PATH: scratch + path.delimiter + process.env.PATH, HOME: scratch },
        encoding: "utf8", timeout: 15000
    });
    assert.equal(argv.trim(), "status --follow --format json", "the follower reads only the live phase");
}

// [label, the text to replace, its replacement]: each must turn the suite red.
const CONTROLS = [
    ["failed user start retries through the existing owner", '    else if (t.daemon === "failed") {', '    else if (false) {'],
    ["missing liveness differs from explicit null", '    if (data.daemon_pid === null) return "absent";', '    if (data.daemon_pid == null) return "absent";'],
    ["invalid public PID cannot become foreign ownership", '    if (!Number.isInteger(data.daemon_pid) || data.daemon_pid <= 1 || data.daemon_pid > 2147483647) return "unread";', '    if (false) return "unread";'],
    ["a start while another recording runs is refused as busy", '    else if (t.recording !== null) answer = "refused: dictation=busy holder=" + t.recording.holder;\n', ""],
    ["no daemon starts with no holder", '    if (t.daemon === "starting" && t.step === "exit") step(t, effects, PROBE);', "    step(t, effects, PROBE);"],
    ["the last release stops the daemon", "    if (t.holders.length === 0) {\n        end(t, effects, \"\");", "    if (t.holders.length === 0) {"],
    ["a release cancels that holder's recording", "    } else if (t.recording !== null && t.recording.holder === id) {\n        cancelRecording(t, effects, \"\");\n    }", "    }"],
    ["restart is refused while a recording runs", '    if (t.recording !== null) answer = "refused: dictation=busy holder=" + t.recording.holder;\n    else if (t.holders.length === 0)', "    if (t.holders.length === 0)"],
    ["a daemon elsewhere starts nothing", 's.elsewhere = ownership === "elsewhere";', "s.elsewhere = false;"],
    ["an unavailable engine starts no daemon", '!s.setup.compiled || !s.setup.installed', 'false || !s.setup.installed'],
    ["a missing model starts no daemon", '!s.setup.compiled || !s.setup.installed', '!s.setup.compiled || false'],
    ["engine compiled reading is required", 'return row.compiled === true;', 'return true;'],
    ["model installed reading is required", 'row.name === wanted && row.installed === true', 'row.name === wanted'],
    ["holders cannot change the core setup record", 'Object.freeze(Object.assign({}, s.setup))', 's.setup'],
    ["the deadline cancels a text recording", '        cancelRecording(t, effects, "");\n    } else if (timer === "grace"', '    } else if (timer === "grace"'],
    ["a text recording arms the deadline", '        setTimer(t, effects, "cap", (t.maxSecs - CAP_MARGIN_S) * 1000);\n', ""],
    ["the deadline is a second before the cap", "var CAP_MARGIN_S = 1;", "var CAP_MARGIN_S = 0;"],
    ["a text recording is written to a file", 'argv.push("--file=" + t.recording.path, ', "argv.push("],
    ["today's carried override is replaced by type-start flags", "        argv = argv.concat(t.typeFlags);\n", ""],
    ["the configured output mode selects the output flag", '        "--" + mode\n', '        "--type"\n'],
    ["the configured auto-submit selects its flag", '        autoSubmit === "true" ? "--auto-submit" : "--no-auto-submit",\n', '        "--auto-submit",\n'],
    ["the configured smart auto-submit selects its flag", '        smartAutoSubmit === "true" ? "--smart-auto-submit" : "--no-smart-auto-submit",\n', '        "--no-smart-auto-submit",\n'],
    ["a bad auto-submit config fails the start", '    if (autoSubmit !== "true" && autoSubmit !== "false") return', '    if (false) return'],
    ["a bad smart auto-submit config fails the start", '    if (smartAutoSubmit !== "true" && smartAutoSubmit !== "false") return', '    if (false) return'],
    ["a bad output mode config fails the start", '    if (OUTPUT_MODES.indexOf(mode) === -1) return "config output.mode=" + JSON.stringify(mode);\n', '    if (false) return "config output.mode=" + JSON.stringify(mode);\n'],
    ["a stop by another holder is refused", '    if (s.recording.holder !== id) return "refused: dictation=not-holder holder=" + s.recording.holder;\n', ""],
    ["the transcript's file is removed", '            if (r.mode === "text") removeFile(t, effects, r.path);\n', ""],
    ["the config restart waits for a queued file removal", ' || phase(s) !== "idle" || s.removing > 0) return', ' || phase(s) !== "idle") return'],
    ["an abort leaves no file removal outstanding", "    s.pending = 0;\n    s.removing = 0;\n", "    s.pending = 0;\n"],
    ["an ok answer with no words is empty", ' || (data.status === "ok" && data.text.trim() === "")', ""],
    ["no start is taken while a record command pends", 'function phase(s) { return s.pending > 0 && s.recording === null ? "unread" : s.status; }', "function phase(s) { return s.status; }"],
    ["no start is taken while the daemon transcribes", '    else if (phase(t) !== "idle") {', '    else if (false) {'],
    ["a refused stale start reads the engine", '        if (t.pending === 0) command(t, effects, STATE, STATUS_ARGV);', '        if (false) command(t, effects, STATE, STATUS_ARGV);'],
    ["the daemon is read after a recording's last command", "    if (s.pending === 0 && s.recording === null) command(s, effects, STATE, STATUS_ARGV);", ""],
    ["the read's word is the daemon's state", '        else if (read !== "stopped" && (r === null || t.status === "idle")) t.status = read;\n', ""],
    ["the check's read keeps a word the follower printed since", ' && (r === null || t.status === "idle")) t.status = read;', ") t.status = read;"],
    ["a state read that fails fails the daemon", '        if (read === null) fail(t, effects, "state " + (code === 0 ? "status=unread" : "code=" + (code === null ? "none" : code)));\n        // `stopped`: the child\'s exit reports a daemon that ended. Only\n        // checked reads the daemon under a held recording, while the\n        // follower\'s word is idle; a word the follower printed since is\n        // newer than the read.\n        else if', "        if"],
    ["a stop that waits is not dropped by the follower's idle", ' && t.recording.phase === "recording") drop(t, effects, "");', ') drop(t, effects, "");'],
    ["a line before the start command ended drops no recording", 't.recording.phase === "recording") drop(t, effects, "");', 't.recording.phase !== "stopping") drop(t, effects, "");'],
    ["a stop asked before the start command ended keeps its phase", 'else if (r !== null && r.phase === "starting") {', 'else if (r !== null) {'],
    ["a stop that gave up is not a transcript", '    if (data.status === "ok") return { kind: "text", text: data.text };\n', '    if (data.status !== "empty") return { kind: "text", text: data.text };\n'],
    ["a type stop that failed is not typed", 'code === 0 ? { kind: "typed" } :', 'true ? { kind: "typed" } :'],
    ["streaming is published as recording", '    return read.word === "streaming" ? "recording" : read.word;', "    return read.word;"],
    ["a state that is no word voxtype prints is not taken", '    if (read === null || (LIVE.indexOf(read.word) === -1 && read.word !== "stopped")) return null;', "    if (read === null) return null;"],
    ["a config read that fails fails the start", "    if (code !== 0) {\n        fail(s, effects, tag + ", "    if (code !== 0 && tag === PROBE) {\n        fail(s, effects, tag + "],
    ["a taken start arms the check", '                effects.push({ kind: "check" });', ""],
    ["the check allows for device warmup", "var CHECK_MS = 1500 + 1000;", "var CHECK_MS = 1000;"],
    ["the check reads a daemon that said nothing", '\n    command(t, effects, STATE, STATUS_ARGV);', ""],
    ["the check reads nothing once the daemon said recording", '    if (word !== "idle") disarmStartCheck(t, effects);', ""],
    ["today's ran keeps a start the daemon read idle under", '            drop(t, effects, "");\n            t.late = true;\n', '            t.late = true;\n'],
    ["an idle read keeps a recording being stopped", 'if (read === "idle" && r !== null && r.phase === "recording" && t.status === "idle") {', 'if (read === "idle" && r !== null && t.status === "idle") {'],
    ["a recording the check dropped that begins late is cancelled", '    if (t.status === "recording" && t.recording === null && t.late) {', "    if (false) {"],
    ["a start taken clears the late mark", '    t.recording = { holder: id, mode: mode, phase: "starting", path: "" };\n    t.late = false;\n', '    t.recording = { holder: id, mode: mode, phase: "starting", path: "" };\n'],
    ["a daemon's end clears the late mark", '    t.status = "idle";\n    t.late = false;\n', '    t.status = "idle";\n'],
    ["a stop that gave up is cancelled", '            if (r.mode === "text" && result.kind === "failed") command(t, effects, "cancel", ["voxtype", "record", "cancel"]);\n', ""],
    ["a text recording is cancelled before the daemon ends", '    if (s.child === "running" && r !== null && r.mode === "text") {', "    if (false) {"],
    ["the daemon ends only once the cancel command ended", '    if (s.child === "draining" && s.pending === 0 && s.status === "idle") endChild(s, effects);', '    if (s.child === "draining" && s.status === "idle") endChild(s, effects);'],
    ["a daemon that takes no cancel is ended at the grace", '        effects.push({ kind: "log", line: "dictation: cancel=unread state=" + t.status });\n        endChild(t, effects);', '        effects.push({ kind: "log", line: "dictation: cancel=unread state=" + t.status });'],
    ["a daemon that ends on its own fails", '        fail(t, effects, daemonReason);\n', ""],
    ["a bounded command overflow fails the owner", '    if (code === 74) {\n', '    if (false) {\n'],
    ["audio readiness gates daemon launch", '        if (audioAvailable(s)) launch(s, effects);', '        if (true) launch(s, effects);'],
    ["source readiness gates capture", '    else if (!t.inputReady) answer = "refused: dictation=audio-unavailable";\n', ''],
    ["the follower's stopped is not ready", '    if (word === "stopped") return { model: t, effects: effects };\n', ""],
    ["an unreadable cap fails the start", '    if (!Number.isInteger(secs) || secs <= CAP_MARGIN_S) return "config max_duration_secs=" + JSON.stringify(s.config["audio.max_duration_secs"]);\n', ""],
    ["an outside config change is stale for a ready daemon", 'if (t.daemon === "ready" || (t.daemon === "starting" && t.step !== "exit" && t.step !== PROBE && t.step !== "inventory")) t.stale = true;', 'if (t.daemon === "starting" && t.step !== "exit" && t.step !== PROBE) t.stale = true;'],
    ["a change during the start's reads is stale", 'if (t.daemon === "ready" || (t.daemon === "starting" && t.step !== "exit" && t.step !== PROBE && t.step !== "inventory")) t.stale = true;', 'if (t.daemon === "ready") t.stale = true;'],
    ["a start that has read nothing yet takes the change itself", ' && t.step !== "exit" && t.step !== PROBE && t.step !== "inventory")) t.stale = true;', ')) t.stale = true;'],
    ["each start reads the config afresh", '    s.daemon = "starting";\n    s.stale = false;\n', '    s.daemon = "starting";\n'],
    ["the config restart waits for an idle daemon", ' || phase(s) !== "idle" || s.removing > 0) return', ' || s.removing > 0) return'],
    ["a daemon read idle after its recording takes the config restart", '        stepped(t, effects, tag, code, out);\n    }\n    return refresh(t, effects);', '        stepped(t, effects, tag, code, out);\n    }\n    return { model: t, effects: effects };'],
    ["a retired model starts no daemon", 's.elsewhere || s.config.migration !== "current" ||', 's.elsewhere ||'],
    ["the preload marker overrides setup readiness", '!read.ready || read.unavailable', '!read.ready'],
    ["a ready daemon's end arms the retry", '            setTimer(t, effects, "retry", RETRY_MS[t.retries]);\n', ""],
    ["only a ready daemon's end retries", 'var retry = t.daemon === "ready" && code', "var retry = code"],
    ["a flood is not retried", ' && code !== 74 && t.retries', " && t.retries"],
    ["the retries stop at the bound", " && t.retries < RETRY_MS.length;", ";"],
    ["the backoff grows", "var RETRY_MS = [2000, 4000, 8000];", "var RETRY_MS = [2000, 2000, 2000];"],
    ["a taken recording resets the backoff", "    t.retries = 0;\n", ""],
    ["the retry restarts the failed daemon", '    } else if (timer === "retry" && t.daemon === "failed") {', "    } else if (false) {"],
    ["a release or a start disarms the retry", 'if (s.timer === "audio" || s.timer === "retry")', 'if (s.timer === "audio")'],
    ["the lending record names no path", "function record(s) {\n    return {\n", "function record(s) {\n    return {\n        path: s.recording === null ? \"\" : s.recording.path,\n"]
];
const scratch = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "test-dictation-model-")));
try {
    verifyFollower(scratch);
    verify(load(file));
    const source = fs.readFileSync(file, "utf8");
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length - 1, 1, `control pattern occurs once: ${label}`);
        const mutant = path.join(scratch, "DictationModel.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // A mutant that does not load proves no rule, so its load error ends the suite.
        const mutated = load(mutant);
        let red = false;
        try { verify(mutated); } catch (e) { red = true; }
        assert.equal(red, true, `control passed the suite: ${label}`);
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}

console.log(`test-dictation-model: ok cases=${CASES.length} controls=${CONTROLS.length}`);
